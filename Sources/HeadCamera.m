#import "HeadCamera.h"
#import "HandPose.h"
#import <AVFoundation/AVCaptureDevice.h>
#import <AVFoundation/AVCaptureInput.h>
#import <AVFoundation/AVCaptureSession.h>
#import <AVFoundation/AVCaptureVideoDataOutput.h>
#import <AVFoundation/AVMediaFormat.h>
#import <CoreMedia/CoreMedia.h>
#import <Vision/Vision.h>
#import <QuartzCore/QuartzCore.h>

static CGFloat distance(CGPoint a, CGPoint b) {
    return hypot(a.x - b.x, a.y - b.y);
}

static CGFloat follow(CGFloat offset, CGFloat scale, CGFloat previous, CGFloat dt) {
    CGFloat target = copysign(MIN(1, MAX(0, fabs(offset) - .007) * scale), offset);
    CGFloat difference = target - previous;
    if (fabs(difference) < .011) return target == 0 ? 0 : previous;
    return previous + difference * (1 - exp(-dt * (7 + MIN(35, fabs(difference) * 150))));
}

@interface HeadCamera () <AVCaptureVideoDataOutputSampleBufferDelegate>
@property(atomic) NSUInteger generation;
@property(atomic) NSUInteger handGeneration;
@property(atomic) UIInterfaceOrientation orientation;
@property(nonatomic, readwrite) BOOL active;
@end

@implementation HeadCamera {
    // Session configuration and face detection share one serial queue. Nothing
    // reads a sample buffer after the capture callback returns.
    dispatch_queue_t _queue;
    AVCaptureSession *_session;
    NSUInteger _sessionToken;
    AVCaptureVideoDataOutput *_output;
    AVCaptureDeviceRotationCoordinator *_rotation;
    VNDetectFaceRectanglesRequest *_request;
    VNDetectHumanHandPoseRequest *_handRequest;
    NoelHandFilter _handFilter;
    BOOL _handsEnabled, _reportedHands;
    NSUInteger _handEpoch;
    CFTimeInterval _nextHands;
    NSTimeInterval _lastImage, _lastFace;
    CGPoint _center, _last, _target, _pending;
    NSInteger _samples;
    BOOL _hasPending;
    NoelCaptureState _state;
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("app.noelduo.faces", DISPATCH_QUEUE_SERIAL);
        _faceEnabled = YES;
        _orientation = UIInterfaceOrientationPortrait;
    }
    return self;
}

- (void)report:(NoelCaptureState)state {
    if (_state == state) return;
    _state = state;
    self.onState(state);
}

- (void)fail:(NoelCaptureState)state generation:(NSUInteger)token {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.generation != token) return;
        [self stop];
        [self report:state];
    });
}

- (void)start {
    if (self.active) return;
    self.active = YES;
    NSUInteger token = ++self.generation;
    [self report:NoelStarting];
    void (^ready)(BOOL) = ^(BOOL granted) {
        if (!granted) {
            [self fail:NoelDenied generation:token];
            return;
        }
        dispatch_async(self->_queue, ^{
            if (token == self.generation) [self startSession:token];
        });
    };
    AVAuthorizationStatus auth = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (auth == AVAuthorizationStatusNotDetermined) {
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:ready];
    } else ready(auth == AVAuthorizationStatusAuthorized);
}

- (void)startSession:(NSUInteger)token {
    NSArray *types = @[AVCaptureDeviceTypeBuiltInWideAngleCamera, AVCaptureDeviceTypeBuiltInUltraWideCamera];
    AVCaptureDeviceDiscoverySession *discovery = [AVCaptureDeviceDiscoverySession
        discoverySessionWithDeviceTypes:types mediaType:AVMediaTypeVideo position:AVCaptureDevicePositionFront];
    AVCaptureDevice *device = discovery.devices.firstObject;
    if (!device) { [self fail:NoelFailed generation:token]; return; }
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:nil];
    AVCaptureSession *session = [AVCaptureSession new];
    // Video only. Leave the carol's playback session untouched.
    session.automaticallyConfiguresApplicationAudioSession = NO;
    if (!input || ![session canAddInput:input]) { [self fail:NoelFailed generation:token]; return; }
    [session addInput:input];
    for (NSString *preset in @[AVCaptureSessionPreset640x480, AVCaptureSessionPreset1280x720]) {
        if ([session canSetSessionPreset:preset]) { session.sessionPreset = preset; break; }
    }
    AVCaptureVideoDataOutput *output = [AVCaptureVideoDataOutput new];
    output.alwaysDiscardsLateVideoFrames = YES;
    if (![session canAddOutput:output]) { [self fail:NoelFailed generation:token]; return; }
    [session addOutput:output];
    if (self.generation != token) return;
    _session = session;
    _sessionToken = token;
    _output = output;
    _rotation = [[AVCaptureDeviceRotationCoordinator alloc] initWithDevice:device previewLayer:nil];
    _request = [VNDetectFaceRectanglesRequest new];
    [self configureFrame];
    [output setSampleBufferDelegate:self queue:_queue];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(captureStopped:)
            name:AVCaptureSessionRuntimeErrorNotification object:session];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(captureStopped:)
            name:AVCaptureSessionWasInterruptedNotification object:session];
    [session startRunning];
    if (!session.isRunning) { [self fail:NoelFailed generation:token]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.generation == token) [self report:NoelSeeking];
    });
}

- (void)captureStopped:(NSNotification *)note {
    dispatch_async(_queue, ^{
        if (note.object == self->_session && self->_sessionToken == self.generation) {
            [self fail:NoelFailed generation:self->_sessionToken];
        }
    });
}

- (void)stop {
    self.generation++;
    [self invalidateHands];
    self.active = NO;
    [self report:NoelStopped];
    dispatch_async(_queue, ^{
        [[NSNotificationCenter defaultCenter] removeObserver:self];
        [self->_output setSampleBufferDelegate:nil queue:NULL];
        [self->_session stopRunning];
        self->_rotation = nil;
        self->_request = nil;
        self->_output = nil;
        self->_session = nil;
    });
}

- (void)orient:(UIInterfaceOrientation)orientation {
    if (orientation == UIInterfaceOrientationUnknown || orientation == self.orientation) return;
    self.orientation = orientation;
    [self invalidateHands];
    dispatch_async(_queue, ^{ if (self->_session) [self configureFrame]; });
}

- (void)configureFrame {
    AVCaptureConnection *connection = [_output connectionWithMediaType:AVMediaTypeVideo];
    if (connection.isVideoMirroringSupported) {
        connection.automaticallyAdjustsVideoMirroring = NO;
        connection.videoMirrored = NO;
    }
#if TARGET_OS_MACCATALYST
    CGFloat angle = _rotation.videoRotationAngleForHorizonLevelCapture;
#else
    // The square front sensors need the rotation for this particular display.
    CGFloat angle = [_rotation videoRotationAngleRelativeToDeviceOrientation:(AVCaptureVideoOrientation)self.orientation];
#endif
    if ([connection isVideoRotationAngleSupported:angle]) connection.videoRotationAngle = angle;
    [self clearCalibration];
}

- (void)clearCalibration {
    _samples = 0;
    _lastFace = _lastImage = 0;
    _target = CGPointZero;
    _hasPending = NO;
}

- (void)recenter {
    if (!self.active) return;
    [self invalidateHands];
    [self report:NoelSeeking];
    dispatch_async(_queue, ^{ [self clearCalibration]; });
}


static NoelJoint handJoint(VNRecognizedPoint *p) {
    if(!p)return (NoelJoint){0};
    return (NoelJoint){p.location.x,p.location.y,p.confidence};
}

static NoelSkeleton handSkeleton(VNHumanHandPoseObservation *hand) {
    NSDictionary *joints=[hand recognizedPointsForJointsGroupName:VNHumanHandPoseObservationJointsGroupNameAll error:nil];
#define JOINT(name) handJoint(joints[VNHumanHandPoseObservationJointName##name])
#define FINGER(name) { JOINT(name##MCP), JOINT(name##PIP), JOINT(name##DIP), JOINT(name##Tip) }
    return (NoelSkeleton){JOINT(Wrist),JOINT(ThumbTip),{
        FINGER(Index),FINGER(Middle),FINGER(Ring),FINGER(Little)
    }};
#undef FINGER
#undef JOINT
}

- (BOOL)handsEnabled {
    @synchronized(self) { return _handsEnabled; }
}

- (void)setHandsEnabled:(BOOL)enabled {
    @synchronized(self) {
        if(_handsEnabled==enabled)return;
        _handsEnabled=enabled;
        [self invalidateHands];
    }
}

// Invalidate results already posted to the main queue before scheduling the
// serial reset. No image buffer is retained and face calibration is untouched.
- (void)invalidateHands {
    @synchronized(self) {
        NSUInteger epoch=++self.handGeneration;
        dispatch_async(_queue,^{
            self->_handFilter=(NoelHandFilter){0};
            self->_handRequest=nil;
            self->_nextHands=0;
            self->_handEpoch=epoch;
        });
        dispatch_async(dispatch_get_main_queue(),^{
            if(self.handGeneration!=epoch || !self->_reportedHands)return;
            self->_reportedHands=NO;
            if(self.onHands)self.onHands(0,.5f,.5f,.5f,NO);
        });
    }
}

- (void)readHands:(VNImageRequestHandler *)handler aspect:(float)aspect
              now:(CFTimeInterval)now token:(NSUInteger)token {
    NSUInteger epoch=_handEpoch;
    if(now<_nextHands || epoch!=self.handGeneration || !self.handsEnabled)return;
    if(!_handRequest) {
        _handRequest=[VNDetectHumanHandPoseRequest new];
        _handRequest.maximumHandCount=2;
    }
    NoelSkeleton hands[2];
    int count=0;
    CFTimeInterval began=CACurrentMediaTime();
    if([handler performRequests:@[_handRequest] error:nil]) {
        for(VNHumanHandPoseObservation *hand in _handRequest.results) {
            hands[count++]=handSkeleton(hand);
            if(count==2)break;
        }
    }
    // Up to ten pose samples/sec. Back off when inference is expensive.
    _nextHands=now+MIN(.22,MAX(.098,3.5*(CACurrentMediaTime()-began)));
    NoelPose pose=measureHands(hands,count,aspect);
    if(!updateHands(&_handFilter,pose,now))return;
    NoelPose result=_handFilter.current;
    dispatch_async(dispatch_get_main_queue(),^{
        if(token!=self.generation || epoch!=self.handGeneration || !self.handsEnabled)return;
        self->_reportedHands=result.count>0;
        if(self.onHands)self.onHands(result.count,result.spread,result.x,result.y,result.victory);
    });
}

- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sample
       fromConnection:(AVCaptureConnection *)connection {
    @autoreleasepool {
        // Frames already queued when tracking was stopped belong to the old session.
        NSUInteger token = _sessionToken;
        if (output != _output || token != self.generation) return;
        CFTimeInterval now = CACurrentMediaTime();
        if (now - _lastImage < .041) return;
        _lastImage = now;
        BOOL wantsFace=self.faceEnabled;
        BOOL wantsHands=self.handsEnabled && now>=_nextHands;
        if (!wantsFace && !wantsHands) return;
        CVPixelBufferRef pixel = CMSampleBufferGetImageBuffer(sample);
        if (!pixel) return;
        VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCVPixelBuffer:pixel options:@{}];
        // A hand-only session skips face inference, even on frames with no hand.
        if (wantsFace) [self readFace:handler now:now token:token];
        if (wantsHands && token==self.generation) {
            CMVideoDimensions frame=CMVideoFormatDescriptionGetDimensions(CMSampleBufferGetFormatDescription(sample));
            if(frame.width>0 && frame.height>0)
                [self readHands:handler aspect:(float)frame.width/frame.height now:now token:token];
        }
    }
}

- (void)readFace:(VNImageRequestHandler *)handler now:(CFTimeInterval)now token:(NSUInteger)token {
    BOOL detected = [handler performRequests:@[_request] error:nil];
    if (_samples >= 4 && now - _lastFace > .65) {
        [self clearCalibration];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token != self.generation) return;
            [self report:NoelSeeking];
            self.onView(0,0);
        });
    }
    if (!detected || !_request.results.count) {
        if (_samples < 4) _samples = 0;
        return;
    }
    CGFloat best = 0;
    CGPoint face = CGPointZero;
    for (VNFaceObservation *observation in _request.results) {
        CGRect b = observation.boundingBox;
        // Vision starts at bottom left. Mirror x only, for the selfie view.
        CGPoint p = CGPointMake(1 - CGRectGetMidX(b), CGRectGetMidY(b));
        CGFloat score = b.size.width * b.size.height / (1 + (_samples ? 5*distance(p,_last) : 0));
        if (score > best) { face = p; best = score; }
    }
    if (best <= 0) return;
    if (_samples < 4) {
        if (_samples && distance(_center, face) > .04) _samples = 0;
        _center = CGPointMake((_samples*_center.x+face.x)/(_samples+1),
                              (_samples*_center.y+face.y)/(_samples+1));
        _samples++;
    } else {
        CGFloat jump = distance(_last,face);
        if (jump > .10 && (!_hasPending || distance(face,_pending) > .6*jump)) {
            _pending = face;
            _hasPending = YES;
            return;
        }
        _hasPending = NO;
        CGFloat dt = MIN(.12,now-_lastFace);
        _target.x = follow(face.x-_center.x,4.25,_target.x,dt);
        _target.y = follow(face.y-_center.y,3.1,_target.y,dt);
    }
    _last = face;
    _lastFace = now;
    if (_samples < 4) return;
    CGPoint target = _target;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.generation != token) return;
        [self report:NoelTracking];
        self.onView(target.x,target.y);
    });
}
@end
