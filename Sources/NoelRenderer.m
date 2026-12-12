#import "NoelRenderer.h"
#import <QuartzCore/CAMetalLayer.h>
#import <math.h>

// Same order and stride as Frame in Noel.metal.
typedef struct {
    float width, height, eyeX, eyeY;
    float scale, foot, tilt, eyeDistance;
    float bend, horizontal, seam, depthOffset;
    float seconds, flow, x, y;
    float folded, lift, radius, rotation;
    float magic, party, spin, motion;
    float tx, ty, theme, sleigh;
    float gather, expand, palmX, palmY;
} NoelFrame;

static float limit(float x, float a, float b) {
    return fminf(b, fmaxf(a, x));
}

static float blend(float a, float b, float t) {
    return a + (b - a) * t;
}

typedef struct {
    float cx,cy,radius,alpha;
    float index,tilt,time,orbit;
} Pendant;

typedef struct { float x,y,radius,kind,age,seed,lit,opacity; } Present;
typedef struct { float x,y,t,kind; } Ember;
typedef struct { float ax,ay,bx,by,lit,time,opacity,pad; } Cord;
enum { MaxBursts=56 };

@implementation NoelRenderer {
    id<MTLRenderPipelineState> _nebula, _finery, _presents, _sparks, _cord, _flight, _glitter;
    id<MTLTexture> _sleighArt;
    id<MTLRenderPipelineState> _vortex, _threads;
    float _form, _goalForm, _fingers[5][2];
    NSUInteger _fingerCount;
    CGPoint _palm, _goalPalm;
    Present _targets[5];
    Ember _ink[MaxBursts];
    float _opened[8], _lastTap, _partyAt, _flightAt, _lastInk;
    NSUInteger _cursor, _giftMask, _skyMask, _targetCount;
    NSInteger _selectedGift, _lastCrystal, _litBox;
    float _pulseAt;
    CGSize _playSize;
    CGPoint _topper, _touch;
    BOOL _playingSky;
    id<MTLRenderPipelineState> _charms;
    id<MTLTexture> _photos;
    NSUInteger _pictureCount,_onScreen,_firstNew;
    float _photoTime;
    CGSize _canvas;
    Pendant _charmsOnScreen[8];
    id<MTLCommandQueue> _queue;
    id<MTLBuffer> _points;
    id<MTLRenderPipelineState> _tree, _lights, _star, _weather, _space, _fireflies;
    id<MTLDepthStencilState> _depth, _overlay;
    uint32_t _solidCount, _glowCount;
    NSTimeInterval _lastTime;
    float _seconds, _flow, _viewX, _viewY, _angle;
}

- (id<MTLRenderPipelineState>)pipeline:(id<MTLLibrary>)library
                               vertex:(NSString *)vertex
                             fragment:(NSString *)fragment
                             additive:(BOOL)additive {
    MTLRenderPipelineDescriptor *descriptor = [MTLRenderPipelineDescriptor new];
    descriptor.vertexFunction = [library newFunctionWithName:vertex];
    descriptor.fragmentFunction = [library newFunctionWithName:fragment];
    descriptor.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
    MTLRenderPipelineColorAttachmentDescriptor *color = descriptor.colorAttachments[0];
    color.pixelFormat = MTLPixelFormatBGRA8Unorm;
    color.blendingEnabled = YES;
    color.sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    color.destinationRGBBlendFactor = additive ? MTLBlendFactorOne : MTLBlendFactorOneMinusSourceAlpha;
    color.sourceAlphaBlendFactor = MTLBlendFactorOne;
    color.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    NSError *error = nil;
    id<MTLRenderPipelineState> state = [library.device newRenderPipelineStateWithDescriptor:descriptor error:&error];
    if (!state) NSLog(@"Noël Metal pipeline %@: %@", vertex, error);
    return state;
}

- (instancetype)initWithView:(MTKView *)view {
    self = [super init];
    if (!self) return nil;
    if (!view.device) view.device = MTLCreateSystemDefaultDevice();
    id<MTLDevice> device = view.device;
    _queue = [device newCommandQueue];
    if (!_queue) return nil;

    NSBundle *bundle = NSBundle.mainBundle;
    NSURL *modelURL = [bundle URLForResource:@"pine" withExtension:@"bin"];
    NSData *data = modelURL ? [NSData dataWithContentsOfURL:modelURL] : nil;
    if (data.length < 8) return nil;
    const uint32_t *counts = data.bytes;
    _solidCount = counts[0];
    _glowCount = counts[1];
    if (data.length != 8 + 48 * ((NSUInteger)_solidCount + _glowCount) || !_solidCount) return nil;
    _points = [device newBufferWithBytes:counts + 2 length:data.length - 8 options:MTLResourceStorageModeShared];
    if (!_points) return nil;

    NSError *error = nil;
    NSURL *shaderURL = [bundle URLForResource:@"Noel" withExtension:@"metal"];
    if (!shaderURL) return nil;
    NSString *shader = [NSString stringWithContentsOfURL:shaderURL encoding:NSUTF8StringEncoding error:&error];
    for (NSString *part in @[@"Cosmos",@"Finery",@"Locket",@"Presents",@"Magic"]) {
        NSURL *url=[bundle URLForResource:part withExtension:@"metal"];
        NSString *src=url?[NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:&error]:nil;
        if(!src.length){ NSLog(@"Missing Metal resource %@",part);return nil; }
        if([part isEqualToString:@"Cosmos"]) shader=[shader stringByReplacingOccurrencesOfString:@"// @cosmos" withString:src];
        else shader=[shader stringByAppendingFormat:@"\n%@\n",src];
    }
    id<MTLLibrary> library = shader ? [device newLibraryWithSource:shader options:nil error:&error] : nil;
    if (!library) {
        NSLog(@"Noël Metal: %@", error);
        return nil;
    }

    _tree = [self pipeline:library vertex:@"pineVertex" fragment:@"pineFragment" additive:NO];
    _lights = [self pipeline:library vertex:@"pineVertex" fragment:@"pineFragment" additive:YES];
    _star = [self pipeline:library vertex:@"starVertex" fragment:@"starFragment" additive:NO];
    _weather = [self pipeline:library vertex:@"airVertex" fragment:@"airFragment" additive:YES];
    _charms = [self pipeline:library vertex:@"charmVertex" fragment:@"charmFragment" additive:NO];
    _space = [self pipeline:library vertex:@"spaceVertex" fragment:@"spaceFragment" additive:NO];
    _fireflies = [self pipeline:library vertex:@"motesVertex" fragment:@"motesFragment" additive:YES];
    _palm=_goalPalm=CGPointMake(.5,.5);
    _vortex=[self pipeline:library vertex:@"vortexVertex" fragment:@"vortexFragment" additive:YES];
    _threads=[self pipeline:library vertex:@"filamentVertex" fragment:@"sparkFragment" additive:YES];
    _nebula = [self pipeline:library vertex:@"nebulaVertex" fragment:@"nebulaFragment" additive:YES];
    _finery = [self pipeline:library vertex:@"fineryVertex" fragment:@"fineryFragment" additive:NO];
    _presents = [self pipeline:library vertex:@"presentVertex" fragment:@"presentFragment" additive:NO];
    _cord = [self pipeline:library vertex:@"cordVertex" fragment:@"cordFragment" additive:YES];
    _sparks = [self pipeline:library vertex:@"sparkVertex" fragment:@"sparkFragment" additive:YES];
    _flight = [self pipeline:library vertex:@"flightVertex" fragment:@"flightFragment" additive:NO];
    _glitter = [self pipeline:library vertex:@"glitterVertex" fragment:@"sparkFragment" additive:YES];
    if (!_vortex || !_threads || !_nebula || !_finery || !_presents || !_sparks || !_cord || !_flight || !_glitter || !_charms) return nil;
    NSURL *art=[bundle URLForResource:@"sleigh" withExtension:@"rgba"];
    NSData *bytes=art?[NSData dataWithContentsOfURL:art]:nil;
    if(bytes.length==512*256*4) {
        MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:512 height:256 mipmapped:NO];
        td.usage=MTLTextureUsageShaderRead; td.storageMode=MTLStorageModeShared;
        _sleighArt=[device newTextureWithDescriptor:td];
        [_sleighArt replaceRegion:MTLRegionMake2D(0,0,512,256) mipmapLevel:0 withBytes:bytes.bytes bytesPerRow:512*4];
    }
    _pulseAt=_lastTap=_partyAt=_flightAt=_lastInk=-100;
    _selectedGift=_lastCrystal=-1;
    _playBottom=.87f;
    for (int i=0;i<MaxBursts;i++) _ink[i].t=-100;
    if (!_tree || !_lights || !_star || !_weather || !_space || !_fireflies) return nil;
    MTLDepthStencilDescriptor *depth = [MTLDepthStencilDescriptor new];
    depth.depthCompareFunction = MTLCompareFunctionLessEqual;
    depth.depthWriteEnabled = YES;
    _depth = [device newDepthStencilStateWithDescriptor:depth];
    depth.depthCompareFunction = MTLCompareFunctionAlways;
    depth.depthWriteEnabled = NO;
    _overlay = [device newDepthStencilStateWithDescriptor:depth];

    _hingeAngle = _angle = (float)M_PI;
    _foldPosition = .5f;
    _snow = YES;
    view.colorPixelFormat = MTLPixelFormatBGRA8Unorm;
    view.depthStencilPixelFormat = MTLPixelFormatDepth32Float;
    view.clearColor = MTLClearColorMake(0, 0, 0, 0);
    view.clearDepth = 1;
#if TARGET_OS_IOS || TARGET_OS_MACCATALYST
    view.opaque = NO;
#endif
    view.layer.opaque = NO;
    view.preferredFramesPerSecond = 60;
    view.delegate = self;
    return self;
}

- (void)shape:(float)amount at:(CGPoint)uv {
    _goalForm=isfinite(amount)?limit(amount,-1,1):0;
    if (isfinite(uv.x) && isfinite(uv.y)) _goalPalm=CGPointMake(limit(uv.x,0,1),limit(uv.y,0,1));
}
- (void)fingertips:(const CGPoint *)points count:(NSUInteger)count {
    _fingerCount=points?MIN(5,count):0;
    for(NSUInteger i=0;i<_fingerCount;i++){
        _fingers[i][0]=limit(points[i].x,0,1);
        _fingers[i][1]=limit(points[i].y,0,1);
    }
}
- (void)wishAt:(CGPoint)uv {
    _touch=CGPointMake(limit(uv.x,.09f,.91f),limit(uv.y,.13f,.79f));
    _lastTap=_seconds;
    [self sendBurst:_touch kind:11 delay:0];
    [self sendBurst:CGPointMake(.21f,.26f) kind:13 delay:.25f];
    [self sendBurst:CGPointMake(.78f,.23f) kind:12 delay:.52f];
    if(!_reduceMotion) [self sendBurst:CGPointMake(.5f,.20f) kind:14 delay:.80f];
}

- (NoelFrame)frameForSize:(CGSize)size atTime:(NSTimeInterval)now {
    const float dt = _lastTime ? limit((float)(now - _lastTime), 0, .08f) : 1.f/60;
    _lastTime = now;
    _seconds += dt;
    const float response = 1.f - expf(-19.f * dt);
    float rate=_goalForm==0 ? 6.9f : 12.4f;
    _form=blend(_form,_goalForm,1-expf(-rate*dt));
    if(fabsf(_form-_goalForm)<.002f)_form=_goalForm;
    _palm.x=blend(_palm.x,_goalPalm.x,response);
    _palm.y=blend(_palm.y,_goalPalm.y,response);
    _viewX = blend(_viewX, limit(_x, -1, 1), response);
    _viewY = blend(_viewY, limit(_y, -1, 1), response);
    _flow = limit(_flow + (_galaxy ? dt : -dt)/1.34f, 0, 1);
    _angle = blend(_angle, limit(_hingeAngle, .91f, (float)M_PI), response);

    const float w = size.width, h = size.height;
    const float fold = limit(_foldPosition, .2f, .8f);
    // Each panel rotates by half the departure from flat. Beyond a very
    // narrow opening, the user looks at the other screen instead.
    const float bend = ((float)M_PI - _angle) * .5f;
    const float s = sinf(bend), c = cosf(bend);
    const float a = limit((bend-.025f) / .42f, 0, 1);
    const float folded = a * a * (3 - 2 * a);
    const float distance = fmaxf(h * 1.72f, fminf(w, h) * 2.45f);
    const float ex = _viewX * blend(.73f, _horizontalFold ? .34f : .235f, folded);
    const float ey = blend(.094f, _horizontalFold ? 0.f : .066f, folded) + _viewY * .145f;
    const float profile = sqrtf(1.f + ex * ex) + (.14f + .34f * folded) * fabsf(ex);
    const float availableWidth = w / (1.82f * profile);
    const float bob = _reduceMotion ? 0 : .014f * sinf(_seconds * 1.57f);
    _spinVelocity *= expf(-3.4f*dt);
    _spin += dt*_spinVelocity;
    const float rotation = .12f + _spin + (_reduceMotion ? 0 : (.21f+folded*.17f)*sinf(.34f*_seconds));
    float scale, foot, tilt, seam, depthOffset, lift, radius;
    if (_horizontalFold) {
        seam = (.5f - fold) * h * folded;
        const float upper = .344f*h - seam;
        // A ring sits on the lower display. The tree's origin is raised along
        // its normal. Solve the star ray separately so the tip stays in frame.
        tilt = folded * limit((float)M_PI_2 - bend - .12f, .30f, .83f);
        const float base = .404f * (.5f*h + seam);
        const float clearance = .112f*h;
        const float slope = (upper*c)/(distance-upper*s);
        const float span = (slope*(distance-base*s-clearance*c) + base*c-clearance*s) /
                           (cosf(tilt)+slope*sinf(tilt));
        const float fit = fminf(w/(2.28f*profile),span/2.29f);
        scale = blend(fminf(h/3.55f,availableWidth),fit,folded);
        foot = blend(1.09f*scale-.045f*h,base,folded);
        lift = folded * (clearance + h*bob);
        radius = fminf(.152f*h,scale*1.03f);
        depthOffset = 0;
    } else {
        seam = (fold - .5f) * w * folded;
        // Keep the book-mode tree in front of both panels. Leave a visible
        // gap between its lowest ornaments and the pool of light below.
        float span = fminf(h*.212f, w*c*(1.f-2*fabsf(seam)/w)/2.45f);
        depthOffset = folded * fminf(.36f*h, .42f*w*s);
        float correction = (distance-depthOffset) / distance;
        scale = blend(fminf(h/3.55f,availableWidth),span*correction,folded);
        foot = blend(1.09f*scale-.045f*h, .269f*h*correction, folded);
        tilt = 0;
        lift = folded*(foot - 1.09f*scale + (.064f+bob)*h*correction);
        radius = scale*.92f;
    }
    return (NoelFrame){
        w, h, distance * ex, distance * ey,
        scale, foot, tilt, distance,
        bend, _horizontalFold ? 1.f : 0.f, seam, depthOffset,
        _seconds, _flow, _viewX, _viewY,
        folded, lift, radius, rotation,
        _seconds-_lastTap, limit(1.f-(_seconds-_partyAt)/5.f,0,1), _spin, _reduceMotion?0:1,
        _touch.x,_touch.y,(float)(_selectedGift+1),_seconds-_flightAt,
        fmaxf(0,-_form),fmaxf(0,_form),_palm.x,_palm.y
    };
}

// The same small CPU-side buffer is used to draw and tap the ornaments.
// Input images have already been downsampled and orientation-corrected.
- (BOOL)installPhotos:(NSArray *)images {
    NSUInteger n = MIN(8,images.count);
    _onScreen = 0;
    if (!n) { _pictureCount = 0; _photos = nil; return YES; }
    if (!_charms) return NO;
    const NSUInteger edge=256;
    MTLTextureDescriptor *desc=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:edge height:edge mipmapped:NO];
    desc.textureType=MTLTextureType2DArray;
    desc.arrayLength=n;
    desc.usage=MTLTextureUsageShaderRead;
    desc.storageMode=MTLStorageModeShared;
    id<MTLTexture> stack=[_queue.device newTextureWithDescriptor:desc];
    if (!stack) return NO;
    CGColorSpaceRef rgb=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx=CGBitmapContextCreate(NULL,edge,edge,8,edge*4,rgb,kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst);
    CGColorSpaceRelease(rgb);
    if (!ctx) return NO;
    CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
    for (NSUInteger i=0; i<n; i++) {
        CGImageRef pic=(__bridge CGImageRef)images[i];
        CGFloat w=CGImageGetWidth(pic),h=CGImageGetHeight(pic);
        if (MIN(w,h)<1) {CGContextRelease(ctx); return NO;}
        CGFloat mul=edge/MIN(w,h);
        CGContextSetRGBFillColor(ctx,.016,.046,.11,1);
        CGContextFillRect(ctx,CGRectMake(0,0,edge,edge));
        CGContextDrawImage(ctx,CGRectMake((edge-w*mul)*.5,(edge-h*mul)*.57,w*mul,h*mul),pic);
        CGContextFlush(ctx);
        [stack replaceRegion:MTLRegionMake2D(0,0,edge,edge) mipmapLevel:0 slice:i
                   withBytes:CGBitmapContextGetData(ctx) bytesPerRow:edge*4 bytesPerImage:edge*edge*4];
    }
    CGContextRelease(ctx);
    _photos=stack;
    _firstNew=n>_pictureCount ? _pictureCount : n;
    _pictureCount=n;
    _photoTime=_seconds;
    return YES;
}

static Pendant locatePhoto(NoelFrame f,float x,float y,float z) {
    // Match projectWorld/project in Noel.metal: the same two physical panes,
    // eye, scale, hinge, height and lower panel normal as the tree.
    const float c=cosf(f.bend), s=sinf(f.bend), d=f.eyeDistance;
    float yp=(cosf(f.tilt)*y-sinf(f.tilt)*z)*f.scale;
    float zp=(sinf(f.tilt)*y+cosf(f.tilt)*z)*f.scale;
    x*=f.scale;
    BOOL table=f.horizontal>.5f;
    if (table) {
        yp+=-c*f.foot+s*f.lift;
        zp+=s*f.foot+c*f.lift;
    } else {
        yp+=f.lift-f.foot;
        zp+=f.depthOffset;
    }
    float a=table?yp:x, e=table?f.eyeY:f.eyeX;
    float side=a*d>=e*zp ? 1 : -1;
    float t=(d*c-side*s*e)/fmaxf(.05f*d,c*(d-zp)+side*s*(a-e));
    float px=f.eyeX+t*(x-f.eyeX),py=f.eyeY+t*(yp-f.eyeY);
    if (table) py=f.seam+py/c; else px=f.seam+px/c;
    return (Pendant){.cx=f.width*.5f+px,.cy=f.height*.5f-py,.radius=t*f.scale,.alpha=1.f};
}

- (NSInteger)photoAtPoint:(CGPoint)p inSize:(CGSize)size {
    if (size.width<=0 || size.height<=0 || _photosHidden || !_onScreen) return NSNotFound;
    NSInteger hit=NSNotFound;
    CGFloat closest=CGFLOAT_MAX;
    for (NSUInteger i=0;i<_onScreen;i++) {
        Pendant ch=_charmsOnScreen[i];
        float unit=_canvas.width/size.width;
        CGFloat distance=hypot(p.x-ch.cx/unit,p.y-ch.cy*size.height/_canvas.height);
        if (ch.alpha>.38f && distance < MAX(22,ch.radius/unit*1.12f) && distance<closest) {
            hit=(NSInteger)ch.index;
            closest=distance;
        }
    }
    return hit;
}

- (void)drawPhotos:(id<MTLRenderCommandEncoder>)encoder frame:(NoelFrame)f {
    _onScreen=0;
    if (_photosHidden || !_photos || !_pictureCount) return;
    _canvas=CGSizeMake(f.width,f.height);
    // Slots alternate sides and heights, with the first selection prominent.
    const float slots[8][3]={
        { .025f,1.145f,.425f}, {-.36f,.725f,.412f}, { .36f,.65f,.427f},
        {-.09f,1.595f,.236f}, { .005f,.315f,.683f}, { .275f,1.295f,.235f},
        {-.57f,.317f,.365f}, { .573f,.28f,.32f}
    };
    const float orbit=f.flow*f.flow*(3.f-2.f*f.flow);
    const float t=_reduceMotion?0:f.seconds;
    float sizePx=(_pictureCount==1?.211f:(_pictureCount<=4?.166f:.134f));
    for (int i=0; i<(int)_pictureCount; i++) {
        float x=slots[i][0], y=slots[i][1], z=slots[i][2];
        if (_pictureCount==2) { x=i==0?-.185f:.265f; y=i==0?1.217f:.617f; z=i==0?.36f:.52f; }
        float phi=f.rotation-.12f;
        float ax=x*cosf(phi)-z*sinf(phi);
        float az=z*cosf(phi)+x*sinf(phi);
        float sway=sinf(t*1.82f+i*3.36f);
        Pendant item=locatePhoto(f,ax+.012f*sway,y,az);
        float radius=item.radius*sizePx;
        float a=(float)(2.*M_PI*i/_pictureCount) - 1.2f + .11f*t;
        float cy=locatePhoto(f,0,1.09f,0).cy;
        float cx=locatePhoto(f,0,1.09f,0).cx;
        float rx=fminf(f.width*.354f,f.height*.39f), ry=fminf(f.height*.225f,rx*.74f);
        // The photos fan out with the star field and drift around its centre.
        float px=cx + rx*cosf(a);
        float py=cy + ry*sinf(a)-.17f*rx*cosf(a);
        float rad=blend(radius,fminf(f.height*.065f,rx*(_pictureCount>6?.185f:.25f))*(1.f+.14f*sinf(a)),orbit);
        item.cx=blend(item.cx,px,orbit);
        item.cy=blend(item.cy,py,orbit);
        item.radius=limit(rad,.031f*fminf(f.height,f.width),.10f*fminf(f.width,f.height));
        item.index=i;
        item.tilt=.049f*sway-.045f*f.x;
        item.time=t;
        item.orbit=orbit;
        if (!_reduceMotion && i>=(int)_firstNew) {
            float fade=limit((f.seconds-_photoTime-(i-_firstNew)*.075f)/.48f,0.f,1.f);
            item.alpha=fade;
            item.radius*=.15f+.85f*fade+.24f*sinf(fade*(float)M_PI);
            item.cy-=.085f*f.height*(1.f-fade)*(1.f-fade);
        }
        if(f.gather>0 || f.expand>0) {
            // Let photos travel with the spiral, then tuck them into the light.
            Pendant core=locatePhoto(f,(f.palmX-.5f)*.38f,1.09f+(.5f-f.palmY)*.30f,0);
            float phi=f.gather*1.2f - f.expand*.36f;
            float dx=item.cx-core.cx,dy=item.cy-core.cy;
            float span=(1.f-.92f*f.gather)*(1.f+.39f*f.expand);
            item.cx=core.cx+(dx*cosf(phi)-dy*sinf(phi))*span;
            item.cy=core.cy+(dx*sinf(phi)+dy*cosf(phi))*span;
            item.radius*=(1.f-.85f*f.gather)*(1.f+.09f*f.expand);
            item.alpha*=limit(1.38f-1.98f*f.gather,0,1);
            item.tilt+=phi*.32f;
            if(item.alpha<.004f)continue;
        }
        _charmsOnScreen[_onScreen++]=item;
    }
    // At oblique angles two real branches can project onto the same pixel.
    // Give the hanging strings a little slack, and keep faces inside the glass.
    for(int pass=0;pass<6;pass++) {
        for(int i=0;i<(int)_onScreen;i++) {
            Pendant *a=&_charmsOnScreen[i];
            for(int j=0;j<i;j++) {
                Pendant *b=&_charmsOnScreen[j];
                float dx=a->cx-b->cx,dy=a->cy-b->cy,dist=hypotf(dx,dy);
                float target=1.095f*(a->radius+b->radius);
                if (dist<target) {
                    if(dist<.01f) {dx=.01f;dist=.01f;}
                    float push=.5f*(target-dist)/dist;
                    a->cx+=dx*push; a->cy+=dy*push;
                    b->cx-=dx*push; b->cy-=dy*push;
                }
            }
        }
        for(int i=0;i<(int)_onScreen;i++) {
            Pendant *a=&_charmsOnScreen[i];
            a->cx=limit(a->cx,1.15f*a->radius,f.width-1.15f*a->radius);
            float ceiling=MIN(.84f*f.height,(_playBottom*f.height-.158f*fminf(f.width,f.height)));
            a->cy=limit(a->cy,.12f*f.height+a->radius,blend(ceiling,.82f*f.height,orbit)-a->radius);
        }
    }
    if(!_onScreen)return;
    [encoder setRenderPipelineState:_charms];
    [encoder setDepthStencilState:_overlay];
    [encoder setVertexBytes:_charmsOnScreen length:_onScreen*sizeof(Pendant) atIndex:2];
    [encoder setFragmentTexture:_photos atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6 instanceCount:_onScreen];
}


- (NSUInteger)giftCount { return __builtin_popcount((unsigned)_giftMask); }
- (NSUInteger)crystalCount { return __builtin_popcount((unsigned)_skyMask); }
- (NSInteger)selectedGift { return _selectedGift; }
- (NSInteger)lastCrystal { return _lastCrystal; }

- (void)sendBurst:(CGPoint)uv kind:(int)kind delay:(float)delay {
    _ink[(_cursor++)%MaxBursts]=(Ember){uv.x,uv.y,_seconds+delay,kind};
}
- (void)encore {
    _partyAt=_seconds;
    _flightAt=_seconds;
    for(int i=0;i<8;i++) {
        float x=.16f+.68f*((i*5+2)%9)/8.f;
        float y=.163f+.30f*((i*3)%7)/6.f;
        [self sendBurst:CGPointMake(x,y) kind:10+i delay:.22f+.47f*i];
    }
}
- (void)resetRound {
    if (_galaxy) { _skyMask=0; _lastCrystal=-1; }
    else { _giftMask=0; _selectedGift=-1; }
    _partyAt=-100; _flightAt=-100; _pulseAt=-100;
    for (int i=0;i<MaxBursts;i++) _ink[i].t=-100;
}
- (void)trail:(CGPoint)p inSize:(CGSize)s {
    if(s.width<=0 || s.height<=0 || _seconds-_lastInk < .018f) return;
    _lastInk=_seconds;
    [self sendBurst:CGPointMake(p.x/s.width,p.y/s.height) kind:8 delay:0];
}

- (NSInteger)giftAt:(CGPoint)p inSize:(CGSize)s {
    if(_playingSky || _galaxy || _targetCount!=3) return -1;
    float nearest=1e7;
    int found=-1;
    for(int i=0;i<3;i++){
        Present a=_targets[i];
        float d=hypotf(p.x-a.x*s.width/_playSize.width,p.y-a.y*s.height/_playSize.height);
        if(d<MAX(24,a.radius*1.47f*s.width/_playSize.width) && d<nearest) {nearest=d; found=i;}
    }
    return found;
}
- (void)flashGift:(NSInteger)index {
    if (_playingSky || index<0 || index>=3 || _targetCount!=3) return;
    _pulseAt=_seconds;
    _litBox=index;
    Present a=_targets[index];
    _touch=CGPointMake(a.x/_playSize.width,a.y/_playSize.height);
    _lastTap=_seconds;
    [self sendBurst:_touch kind:(int)index+2 delay:0];
}
- (NoelHit)touch:(CGPoint)p inSize:(CGSize)s sweeping:(BOOL)sweep {
    if (s.width<=0 || s.height<=0) return NoelNone;
    CGPoint uv=CGPointMake(p.x/s.width,p.y/s.height);
    int hit=-1;
    float closest=1e7;
    if (_playingSky==_galaxy && !(_playingSky==NO && sweep)) {
        for (int i=0;i<(int)_targetCount;i++) {
            Present target=_targets[i];
            if(target.opacity<.36f || (sweep && (_skyMask&(1<<i))))continue;
            float d=hypotf(p.x-target.x*s.width/_playSize.width,p.y-target.y*s.height/_playSize.height);
            if(d<closest && d<MAX(24,target.radius*1.42f*s.width/_playSize.width)){
                closest=d;hit=i;
            }
        }
    }
    if (sweep && hit<0) return NoelNone;
    _lastTap=_seconds;
    _touch=uv;
    if(hit>=0){
        BOOL sky=_playingSky;
        NSUInteger bit=1u<<hit;
        BOOL first=!((sky?_skyMask:_giftMask)&bit);
        _opened[hit+(sky?3:0)]=_seconds;
        if(sky) { _skyMask|=bit; _lastCrystal=hit; }
        else { _giftMask|=bit; _selectedGift=hit; }
        [self sendBurst:uv kind:sky?hit+1:hit+4 delay:0];
        if (first && (sky ? _skyMask==31 : _giftMask==7)) [self encore];
        return sky?NoelCrystal:NoelBox;
    }
    if(!_galaxy && _playSize.width>0 &&
       hypot((_topper.x-uv.x)*s.width,(_topper.y-uv.y)*s.height)<MAX(30,.068f*MIN(s.width,s.height))) {
        [self sendBurst:uv kind:10 delay:0];
        [self sendBurst:CGPointMake(.23,.29) kind:11 delay:.36f];
        [self sendBurst:CGPointMake(.77,.25) kind:13 delay:.72f];
        return NoelTopper;
    }
    [self sendBurst:uv kind:(int)limit(uv.x*8,0,7) delay:0];
    return NoelBell;
}

- (void)drawChristmas:(id<MTLRenderCommandEncoder>)enc frame:(NoelFrame)f {
    float w=f.width,h=f.height,u=fminf(w,h),t=f.seconds*f.motion;
    Pendant tip=locatePhoto(f,0,2.155f,0);
    _playSize=CGSizeMake(w,h);
    _topper=CGPointMake(tip.cx/w,tip.cy/h);
    _playingSky=f.flow>.54f;
    _targetCount=_playingSky?5:3;
    float bottom=limit(_playBottom,.68f,.94f)*h;
    if (!_playingSky) {
        // Keep the presents on the snow, clear of the photo pendants and controls.
        float base=fminf(bottom-.076f*u,.805f*h);
        for(int i=0;i<3;i++) {
            float x=.5f*w+(i-1)*u*(.168f+.045f*f.folded)-.023f*f.x*u;
            float y=base-(i==1?0:.022f*u);
            int slot=(i==0?1:i==1?0:2);
            BOOL lit=(_giftMask & (1u<<slot))!=0;
            float rad=(i==1?.068f:i==0?.056f:.053f)*u;
            if (f.horizontal<.5f && f.folded>.5f && i==1) x+=.025f*u;
            float flash=limit(1.f-(_seconds-_pulseAt)/.52f,0.f,1.f);
            float pulse=_litBox==slot?flash:0.f;
            y-=pulse*.057f*u;
            rad*=1.f+.35f*pulse;
            float alpha=limit(1-f.flow*2.3f,0,1)*(1.f-.70f*(flash-pulse));
            _targets[slot]=(Present){x,y,rad,slot,lit?f.seconds-_opened[slot]:-1,.21f+.28f*slot,lit,alpha};
        }
    } else {
        float radius=fminf(.342f*w,.298f*h);
        float cx=.5f*w-.026f*f.x*u;
        float cy=fminf(.487f*h,bottom-radius*.87f-.051f*u);
        cy=MAX(cy,.14f*h+radius+.025f*u);
        for(int i=0;i<5;i++) {
            float angle=(float)M_PI*(.4f*i-.5f)+.027f*sinf(t*.35f);
            float x=cx+radius*cosf(angle);
            float y=cy+radius*sinf(angle)+.006f*u*sinf(t*1.21f+i);
            BOOL lit=(_skyMask & (1u<<i))!=0;
            _targets[i]=(Present){x,y,.039f*u,3,lit?f.seconds-_opened[3+i]:-1,.19f*i,lit,limit((f.flow-.57f)*2.4f,0,1)};
        }
    }
    for (int k=0;k<3;k++) for(int i=0;i<(int)_targetCount;i++) {
        Present *a=&_targets[i];
        for(int j=0;j<(int)_onScreen;j++) {
            Pendant b=_charmsOnScreen[j];
            float dx=a->x-b.cx,dy=a->y-b.cy,dist=fmaxf(.01f,hypotf(dx,dy));
            float need=(a->radius+b.radius)*1.21f;
            if(dist<need){
                if(_playingSky) {
                    a->x+=dx*(need-dist)/dist; a->y+=dy*(need-dist)/dist;
                } else {
                    a->x+=(dx>=0?1:-1)*(sqrtf(fmaxf(0,need*need-dy*dy))-fabsf(dx));
                }
            }
        }
        a->x=limit(a->x,1.2f*a->radius,w-1.2f*a->radius);
        a->y=limit(a->y,.12f*h+a->radius,bottom-a->radius);
    }
    for (NSUInteger i=0;i<_targetCount;i++) {
        float hide=limit(1.16f-1.85f*f.gather,0,1);
        _targets[i].opacity*=hide*(1.f-.61f*f.expand);
    }
    if (_playingSky) {
        Cord lines[5];
        for (int i=0;i<5;i++){
            Present a=_targets[i],b=_targets[(i+2)%5];
            float lit=fminf(a.lit,b.lit);
            lines[i]=(Cord){a.x,a.y,b.x,b.y,lit,t,a.opacity,0};
        }
        [enc setVertexBytes:lines length:sizeof(lines) atIndex:2];
        [enc setRenderPipelineState:_cord];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6 instanceCount:5];
    }
    [enc setVertexBytes:_targets length:_targetCount*sizeof(Present) atIndex:2];
    [enc setRenderPipelineState:_presents];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6 instanceCount:_targetCount];
    Ember alive[MaxBursts];
    int count=0;
    for(int i=0;i<MaxBursts;i++) {
        Ember b=_ink[i];
        if(f.seconds>=b.t && f.seconds-b.t<(b.kind==8?.9f:2.f)) alive[count++]=b;
    }
    if(count){
        [enc setVertexBytes:alive length:sizeof(Ember)*count atIndex:3];
        [enc setRenderPipelineState:_sparks];
        [enc drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:210 instanceCount:count];
    }
    if(_sleighArt && f.sleigh>=0 && f.sleigh<7.6f) {
        [enc setRenderPipelineState:_glitter];
        [enc drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:270];
        [enc setRenderPipelineState:_flight];
        [enc setFragmentTexture:_sleighArt atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6 instanceCount:7];
    }
}


- (void)encode:(id<MTLRenderCommandEncoder>)encoder frame:(NoelFrame)frame {
    [encoder setVertexBuffer:_points offset:0 atIndex:0];
    [encoder setVertexBytes:&frame length:sizeof(frame) atIndex:1];
    [encoder setDepthStencilState:_overlay];
    [encoder setRenderPipelineState:_space];
    [encoder setFragmentBytes:&frame length:sizeof(frame) atIndex:1];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    if (frame.folded > .001f) {
        [encoder setRenderPipelineState:_fireflies];
        [encoder drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:1450];
    }
    if(frame.flow>.001f) {
        [encoder setRenderPipelineState:_nebula];
        [encoder drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:8192];
    }
    [encoder setDepthStencilState:_depth];
    [encoder setRenderPipelineState:_tree];
    [encoder drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:_solidCount];
    [encoder setDepthStencilState:_overlay];
    [encoder setRenderPipelineState:_lights];
    [encoder drawPrimitives:MTLPrimitiveTypePoint vertexStart:_solidCount vertexCount:_glowCount];
    if(frame.gather>0 || frame.expand>0) {
        [encoder setRenderPipelineState:_vortex];
        [encoder drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:6144];
    }
    if(frame.flow < .6f) {
        [encoder setRenderPipelineState:_finery];
        [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6 instanceCount:480];
    }
    [self drawPhotos:encoder frame:frame];
    [encoder setRenderPipelineState:_weather];
    [encoder drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:(_snow ? 195 : 3)];
    if (frame.flow < 1.f) {
        [encoder setRenderPipelineState:_star];
        [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:30];
    }
    [self drawChristmas:encoder frame:frame];
    if(_fingerCount) {
        [encoder setRenderPipelineState:_threads];
        [encoder setVertexBytes:_fingers length:sizeof(_fingers) atIndex:4];
        [encoder drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:150 instanceCount:_fingerCount];
    }
}

- (void)drawInMTKView:(MTKView *)view {
    CGSize size = view.drawableSize;
    if (size.width < 2 || size.height < 2) return;
    MTLRenderPassDescriptor *pass = view.currentRenderPassDescriptor;
    id<CAMetalDrawable> drawable = view.currentDrawable;
    if (!pass || !drawable) return;
    NoelFrame frame = [self frameForSize:size atTime:NSProcessInfo.processInfo.systemUptime];
    id<MTLCommandBuffer> buffer = [_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder = [buffer renderCommandEncoderWithDescriptor:pass];
    [self encode:encoder frame:frame];
    [encoder endEncoding];
    [buffer presentDrawable:drawable];
    [buffer commit];
}

- (void)mtkView:(MTKView *)view drawableSizeWillChange:(CGSize)size {
    _lastTime = 0;
}
@end
