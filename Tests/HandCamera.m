// Feed fake Vision results into the actual queue and callback machinery.
// The test never calls -start or asks for camera permission.
#import "HeadCamera.m"
#import <assert.h>
@interface PointSample : NSObject
@property(nonatomic) CGPoint location;
@property(nonatomic) float confidence;
@end
@implementation PointSample
@end
static PointSample *point(float x, float y) {
    PointSample *p=[PointSample new];
    p.confidence=.80f;
    p.location=CGPointMake(.25+.12*x,.42+.09*y);
    return p;
}
@interface Sample : NSObject
@property(nonatomic) BOOL visible;
@property(nonatomic) NSInteger calls;
@end
@implementation Sample
- (BOOL)performRequests:(NSArray *)requests error:(NSError **)error { self.calls++;return YES; }
- (NSArray *)results { return self.visible?@[self]:@[]; }
- (NSDictionary *)recognizedPointsForJointsGroupName:(NSString *)group error:(NSError **)error {
#define P(name,x,y) VNHumanHandPoseObservationJointName##name:point(x,y)
    return @{ P(Wrist,0,0), P(ThumbTip,-.3,.75),
       P(IndexMCP,-.39,.89),P(IndexTip,-.73,1.82),
       P(MiddleMCP,-.12,.99),P(MiddleTip,-.11,2.01),
       P(RingMCP,.18,.96),P(RingTip,.18,.7),
       P(LittleMCP,.43,.81),P(LittleTip,.43,.7) };
#undef P
}
@end

@implementation HeadCamera (Probe)
- (void)sample:(Sample *)sample at:(float)time {
    dispatch_sync(_queue,^{
        self->_handRequest=(id)sample;
        [self readHands:(id)sample aspect:.75 now:time token:self.generation];
    });
}
@end

static void pump(void){ [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.032]]; }
int main(void){ @autoreleasepool {
    HeadCamera *c=[HeadCamera new]; Sample *s=[Sample new];s.visible=YES;
    __block int hands=0,victories=0,lost=0;
    c.onHands=^(NSInteger count,float spread,float x,float y,BOOL victory){
        assert([NSThread isMainThread]);
        if(!count){ assert(spread==.5f && x==.5f && y==.5f && !victory);lost++; }
        else { assert(count==1 && fabs(x-.75)<.01 && fabs(y-.53)<.01);hands++; }
        if(victory)victories++;
    };
    c.onState=^(NoelCaptureState state){};
    [c sample:s at:0];assert(s.calls==0);
    c.handsEnabled=YES;
    for(int i=0;i<7;i++) [c sample:s at:1+.125*i];
    pump();
    assert(hands==6 && victories==1 && lost==0);
    [c sample:s at:1.76];assert(s.calls==7);
    s.visible=NO; [c sample:s at:1.9];[c sample:s at:2.07];pump();
    assert(lost==1);
    s.visible=YES;
    [c sample:s at:3];[c sample:s at:3.13];pump();
    assert(hands==7);
    [c sample:s at:3.26];c.handsEnabled=NO;pump();
    assert(hands==7 && lost==2 && victories==1);
    c.handsEnabled=YES;
    [c sample:s at:4];[c sample:s at:4.13];pump();
    assert(hands==8);
    [c orient:UIInterfaceOrientationLandscapeLeft];pump();
    assert(lost==3);
    [c sample:s at:5];[c sample:s at:5.13];pump();assert(hands==9);
    c.active=YES;[c recenter];pump();assert(lost==4);
    [c sample:s at:6];[c sample:s at:6.13];pump();[c stop];pump();
    assert(hands==10 && lost==5 && victories==1);
    puts("PASS no face, throttling, main-only delivery, V onset, loss, stale callback, disable, re-enable, orientation, recenter, stop");
}}
