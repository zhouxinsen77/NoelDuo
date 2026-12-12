#import "NoelRenderer.m"
#import <AppKit/AppKit.h>
#import <CoreVideo/CoreVideo.h>
#import <ImageIO/ImageIO.h>

static BOOL saveFrame(CVPixelBufferRef out,NSString *dir,NSString *name) {
    size_t w=CVPixelBufferGetWidth(out),h=CVPixelBufferGetHeight(out);
    CVPixelBufferLockBaseAddress(out,kCVPixelBufferLock_ReadOnly);
    uint8_t *bytes=CVPixelBufferGetBaseAddress(out);
    CGColorSpaceRef cs=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c=CGBitmapContextCreate(bytes,w,h,8,CVPixelBufferGetBytesPerRow(out),cs,kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst);
    CGImageRef pic=CGBitmapContextCreateImage(c);
    NSURL *url=[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"png"]]];
    CGImageDestinationRef writer=CGImageDestinationCreateWithURL((__bridge CFURLRef)url,CFSTR("public.png"),1,NULL);
    CGImageDestinationAddImage(writer,pic,NULL);
    BOOL ok=CGImageDestinationFinalize(writer);
    CFRelease(writer); CGImageRelease(pic); CGContextRelease(c);CGColorSpaceRelease(cs);
    CVPixelBufferUnlockBaseAddress(out,kCVPixelBufferLock_ReadOnly);
    return ok;
}

// All of the records sent to the GPU below contain only 32-bit floats.
static BOOL finiteFloats(const void *source, size_t bytes) {
    for (size_t offset=0;offset<bytes;offset+=sizeof(float)) {
        float value;
        memcpy(&value,(const uint8_t *)source+offset,sizeof(value));
        if (!isfinite(value)) return NO;
    }
    return YES;
}

// Count genuinely changed pixels, ignoring quantization and alpha.
static double difference(NSData *a,NSData *b) {
    if(!a.length || a.length!=b.length) return 0;
    const uint8_t *x=a.bytes,*y=b.bytes;
    size_t changes=0;
    for(size_t i=0;i<a.length;i+=4) {
        int delta=abs(x[i]-y[i])+abs(x[i+1]-y[i+1])+abs(x[i+2]-y[i+2]);
        if(delta>60)changes++;
    }
    return 4.*changes/a.length;
}

static CGPoint brightCenter(NSData *image,CGSize size) {
    const uint8_t *p=image.bytes;
    double x=0,y=0,count=0;
    for(int row=0;row<size.height;row++)for(int col=0;col<size.width;col++,p+=4) {
        if(p[0]+p[1]+p[2]>525) {x+=col;y+=row;count++;}
    }
    if(count<.001*size.width*size.height)return CGPointMake(NAN,NAN);
    return CGPointMake(x/count,y/count);
}

@implementation NoelRenderer (Probe)
- (NSMutableData *)pixelsForFrame:(NoelFrame)f {
    if(!finiteFloats(&f,sizeof(f)))return nil;
    NSUInteger w=f.width,h=f.height;
    id<MTLDevice> dev = _queue.device;
    MTLTextureDescriptor *target=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:w height:h mipmapped:NO];
    target.usage=MTLTextureUsageRenderTarget;
    target.storageMode=MTLStorageModeShared;
    id<MTLTexture> tex = [dev newTextureWithDescriptor:target];
    target.pixelFormat=MTLPixelFormatDepth32Float;
    target.storageMode=MTLStorageModePrivate;
    id<MTLTexture> depth=[dev newTextureWithDescriptor:target];
    MTLRenderPassDescriptor *pass=[MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture=tex;
    pass.colorAttachments[0].loadAction=MTLLoadActionClear;
    pass.colorAttachments[0].storeAction=MTLStoreActionStore;
    pass.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0);
    pass.depthAttachment.texture=depth;
    pass.depthAttachment.clearDepth=1;
    pass.depthAttachment.loadAction=MTLLoadActionClear;
    pass.depthAttachment.storeAction=MTLStoreActionDontCare;

    id<MTLCommandBuffer> cb=[_queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder=[cb renderCommandEncoderWithDescriptor:pass];
    [self encode:encoder frame:f];
    [encoder endEncoding];[cb commit];[cb waitUntilCompleted];
    if(cb.error){ NSLog(@"GPU failure: %@",cb.error);return nil; }
    if(_onScreen>_pictureCount || _targetCount>5 || _fingerCount>5 ||
       !finiteFloats(_charmsOnScreen,_onScreen*sizeof(Pendant)) ||
       !finiteFloats(_targets,_targetCount*sizeof(Present)) ||
       !finiteFloats(_ink,sizeof(_ink)) || !finiteFloats(_fingers,_fingerCount*sizeof(_fingers[0])))return nil;
    NSMutableData *pixels=[NSMutableData dataWithLength:w*h*4];
    [tex getBytes:pixels.mutableBytes bytesPerRow:w*4 fromRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0];
    return pixels;
}

- (BOOL)render:(CVPixelBufferRef)out background:(CGImageRef)bg width:(NSUInteger)w height:(NSUInteger)h {
    NoelFrame f=[self frameForSize:CGSizeMake(w,h) atTime:_lastTime+1./30.];
    __attribute__((objc_precise_lifetime)) NSMutableData *pixels=[self pixelsForFrame:f];
    if(!pixels)return NO;
    if(_onScreen!=(self.photosHidden ? 0 : _pictureCount))return NO;
    for (int j=0;j<_onScreen;j++){
        NSInteger tapped=[self photoAtPoint:CGPointMake(_charmsOnScreen[j].cx,_charmsOnScreen[j].cy) inSize:CGSizeMake(w,h)];
        Pendant item = _charmsOnScreen[j];
        if (!isfinite(item.cx+item.cy+item.radius) || item.cx-item.radius<0 || item.cy-item.radius<0 ||
             item.cx+item.radius>=w || item.cy+item.radius>=h) return NO;
        if(tapped!=j){NSLog(@"Tap error %d %ld",j,(long)tapped);return NO;}
    }
    // Include the off-axis head positions from the original fold matrix.
    for(NSUInteger i=0;i<_targetCount;i++) {
        Present t=_targets[i];
        CGPoint point=CGPointMake(t.x*.5,t.y*.5);
        NSInteger photo=[self photoAtPoint:point inSize:CGSizeMake(w*.5,h*.5)];
        if(photo!=NSNotFound) {
            NSLog(@"Target %zu at %.0f,%.0f covered by photo %ld",(size_t)i,t.x,t.y,(long)photo);
            return NO;
        }
    }
    void *p=pixels.mutableBytes;
    for (int side=0;side<2;side++){
        int seen=0,clear=0;
        for(int y=2;y<h;y+=5)for(int x=2;x<w;x+=5) {
            if((self.horizontalFold ? y>=h/2 : x>=w/2)!=side) continue;
            seen++;
            if (((uint8_t*)p)[4*(x+w*y)+3] < 155)clear++;
        }
        if (clear < 0.48 * seen) { NSLog(@"Background blocked %d %d",clear,seen); return NO; }
    }
    CGColorSpaceRef colors=CGColorSpaceCreateDeviceRGB();
    CGContextRef cg=CGBitmapContextCreate(p,w,h,8,w*4,colors,kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst);
    CGImageRef im=CGBitmapContextCreateImage(cg);

    CVPixelBufferLockBaseAddress(out,0);
    CGContextRef ctx=CGBitmapContextCreate(CVPixelBufferGetBaseAddress(out),w,h,8,CVPixelBufferGetBytesPerRow(out),colors,kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst);
    CGContextDrawImage(ctx,CGRectMake((-.02 + self.x*.012)*w,(-.02 + self.y*.008)*h,1.04*w,1.04*h),bg);
    CGContextDrawImage(ctx,CGRectMake(0,0,w,h),im);
    CGContextRelease(ctx); CVPixelBufferUnlockBaseAddress(out,0);
    CGImageRelease(im);CGContextRelease(cg);CGColorSpaceRelease(colors);
    return YES;
}

// Exercise input in points against a 2x render target. Photos consume taps
// before the scene does, so a direct renderer hit alone isn't sufficient.
- (BOOL)checkRound:(CVPixelBufferRef)out background:(CGImageRef)bg directory:(NSString *)dir {
    size_t w=CVPixelBufferGetWidth(out),h=CVPixelBufferGetHeight(out);
    CGSize pixels=CGSizeMake(w,h),size=CGSizeMake(w*.5,h*.5);
    NSString *prefix=[NSString stringWithFormat:@"%@-%d-%zu",self.horizontalFold?@"table":@"book",
                      (int)round(self.hingeAngle*180/M_PI),(size_t)_pictureCount];
    BOOL (^capture)(int,NSString *)=^BOOL(int ticks,NSString *name) {
        for(int j=0;j<ticks;j++) [self frameForSize:pixels atTime:self->_lastTime+1./30.];
        if(![self render:out background:bg width:w height:h])return NO;
        return !name || saveFrame(out,dir,[NSString stringWithFormat:@"%@-%@",prefix,name]);
    };
#define CHECK(cond) do { if(!(cond)) {NSLog(@"%@ sky=%d failed line %d: %s",prefix,self.galaxy,__LINE__,#cond);return NO;} } while(0)
    CHECK(_sleighArt!=nil);
    self.x=self.y=0; self.photosHidden=NO;
    self.galaxy=YES; [self resetRound];
    self.galaxy=NO; [self resetRound];
    for (int sky=0;sky<2;sky++) {
        self.galaxy=sky;
        NSUInteger n=sky?5:3;
        CHECK(capture(48,sky?@"galaxy":@"tree"));
        CHECK(_targetCount==n && _playingSky==sky);
        CHECK(self.giftCount==(sky?3:0) && !self.crystalCount);
        CGPoint dust=CGPointMake(.09*size.width,.32*size.height);
        NSUInteger before=_cursor;
        [self trail:dust inSize:size];
        Ember trail=_ink[before%MaxBursts];
        CHECK(_cursor==before+1 && trail.kind==8 && fabs(trail.x-.09)<.001 && fabs(trail.y-.32)<.001);
        CHECK([self touch:dust inSize:size sweeping:YES]==NoelNone);
        CHECK([self touch:dust inSize:size sweeping:NO]==NoelBell);
        CHECK(self.giftCount==(sky?3:0) && !self.crystalCount);
        for(NSUInteger i=0;i<n;i++) {
            Present t=_targets[i];
            CGPoint point=CGPointMake(t.x*.5,t.y*.5);
            CHECK(t.opacity>.99 && t.lit==0 && t.radius>0 && CGRectContainsPoint((CGRect){CGPointZero,size},point));
            if(!sky) CHECK([self touch:point inSize:size sweeping:YES]==NoelNone);
            NoelHit expected=sky?NoelCrystal:NoelBox;
            CHECK([self touch:point inSize:size sweeping:sky && i%2]==expected);
            CHECK((sky?self.lastCrystal:self.selectedGift)==(NSInteger)i);
            CHECK((sky?self.crystalCount:self.giftCount)==i+1);
            if(sky) CHECK([self touch:point inSize:size sweeping:YES]==NoelNone);
            float party=_partyAt,flight=_flightAt;
            if(i+1==n) CHECK(party==_seconds && flight==_seconds);
            else CHECK(_seconds-party>5.f);
            [self frameForSize:pixels atTime:_lastTime+1./30.];
            CHECK([self touch:point inSize:size sweeping:NO]==expected);
            CHECK((sky?self.crystalCount:self.giftCount)==i+1 && party==_partyAt && flight==_flightAt);
        }
        CHECK(capture(13,sky?@"constellation":@"fireworks"));
        for(NSUInteger i=0;i<n;i++) CHECK(_targets[i].lit==1 && _targets[i].age>0);
        CHECK(capture(92,sky?@"sky-sleigh":@"sleigh"));
        CHECK(_seconds-_flightAt>3 && _seconds-_flightAt<4);
    }
    CHECK(self.giftCount==3 && self.crystalCount==5);
    [self resetRound];
    CHECK(self.giftCount==3 && self.crystalCount==0 && self.lastCrystal==-1);
    CHECK(capture(1,nil));
    for(int i=0;i<5;i++) CHECK(_targets[i].lit==0);
    self.galaxy=NO;
    CHECK(capture(48,nil));
    CHECK(self.giftCount==3 && self.selectedGift==2 && _targetCount==3);
    for(int i=0;i<3;i++) CHECK(_targets[i].lit==1);
    [self resetRound];
    CHECK(!self.giftCount && self.selectedGift==-1 && _partyAt<0 && _flightAt<0);
    CHECK(capture(1,nil));
    for(int i=0;i<3;i++) CHECK(_targets[i].lit==0);
    return YES;
#undef CHECK
}

- (BOOL)checkGestures:(CVPixelBufferRef)out background:(CGImageRef)bg {
    CGSize pixels=CGSizeMake(CVPixelBufferGetWidth(out),CVPixelBufferGetHeight(out));
    CGPoint middle=CGPointMake(.5,.5);
    self.photosHidden=NO;
    self.x=self.y=0;
    self.galaxy=NO; [self resetRound];
    self.galaxy=YES; [self resetRound];
    const float sequence[]={-.5f,-1,-1,0,.5f,1,0};
    for(int sky=0;sky<2;sky++) @autoreleasepool {
        self.galaxy=sky;
        NSUInteger cursor=_cursor;
        for(int i=0;i<24;i++)[self frameForSize:pixels atTime:_lastTime+1./15.];
        int step=-1;
#define VERIFY(cond) do { if(!(cond)) {NSLog(@"Gesture %@ %d° photos=%zu sky=%d step=%d failed line %d: %s",self.horizontalFold?@"table":@"book",(int)round(self.hingeAngle*180/M_PI),(size_t)_pictureCount,sky,step,__LINE__,#cond);return NO;} } while(0)
        VERIFY([self render:out background:bg width:pixels.width height:pixels.height]);
        CGPoint firstPalm=CGPointZero;
        for(step=0;step<sizeof(sequence)/sizeof(sequence[0]);step++) @autoreleasepool {
            float amount=sequence[step];
            CGPoint uv=step==1?CGPointMake(.22,.24):step==2?CGPointMake(.78,.76):middle;
            CGPoint tips[5];
            for(int j=0;j<5;j++) {
                float angle=(j-2)*1.16f,r=.19f+.10f*amount;
                tips[j]=CGPointMake(uv.x+r*sinf(angle),uv.y-r*cosf(angle));
            }
            [self fingertips:amount?tips:NULL count:amount?5:0];
            [self shape:amount at:uv];
            VERIFY(_fingerCount==(amount?5:0));
            for(int j=0;j<_fingerCount;j++) {
                VERIFY(fabs(_fingers[j][0]-tips[j].x)<.001 && fabs(_fingers[j][1]-tips[j].y)<.001);
            }
            NoelFrame f;
            float error=fabsf(_form-amount);
            for(int tick=0;tick<32;tick++) {
                f=[self frameForSize:pixels atTime:_lastTime+1./30.];
                VERIFY(finiteFloats(&f,sizeof(f)) && f.flow==sky);
                VERIFY(f.gather>=0 && f.expand>=0 && f.gather*f.expand==0);
                float next=fabsf(f.expand-f.gather-amount);
                VERIFY(next<=error+.0001f && (tick || !error || next>0));
                error=next;
            }
            VERIFY(error<.001f && fabs(f.palmX-uv.x)<.001 && fabs(f.palmY-uv.y)<.001);
            if(!amount) {
                // Both releases must restore all eight hit regions and free the game targets.
                VERIFY(!f.gather && !f.expand);
                VERIFY([self render:out background:bg width:pixels.width height:pixels.height]);
            } else {
                // Hold the clock still so normal orbit, snowfall and twinkle cannot pass
                // the two visual checks for the fingertip trails and for the shape itself.
                NSData *threads=[self pixelsForFrame:f];
                [self fingertips:NULL count:0];
                NSData *shape=[self pixelsForFrame:f];
                VERIFY(difference(threads,shape)>.00015);
                VERIFY(_playingSky==sky && _targetCount==(sky?5:3));
                if(amount==-1) {
                    for(int j=0;j<_onScreen;j++)VERIFY(_charmsOnScreen[j].alpha<=.38f);
                    for(int j=0;j<_targetCount;j++)VERIFY(_targets[j].opacity<.36f);
                    if(step==1)firstPalm=CGPointMake(f.palmX,f.palmY);
                    else {
                        // Reuse the very same lighting and particle phase at both palm positions.
                        NoelFrame previous=f;
                        previous.palmX=firstPalm.x; previous.palmY=firstPalm.y;
                        NSData *before=[self pixelsForFrame:previous];
                        VERIFY(before);
                        CGPoint first=brightCenter(before,pixels),center=brightCenter(shape,pixels);
                        VERIFY(center.x-first.x>.025*pixels.width);
                        VERIFY(center.y-first.y>.012*pixels.height);
                    }
                }
                NoelFrame still=f;
                still.gather=still.expand=0;
                VERIFY(difference(shape,[self pixelsForFrame:still])>.01);
                [self fingertips:tips count:5];
            }
            VERIFY(self.galaxy==sky && _playingSky==sky && _cursor==cursor);
            VERIFY(!self.giftCount && !self.crystalCount && _partyAt<0 && _flightAt<0);
        }
        // A V gesture over an actual game target must make fireworks without claiming it.
        CGPoint wish=CGPointMake(_targets[0].x/pixels.width,_targets[0].y/pixels.height);
        [self wishAt:wish];
        VERIFY(_cursor==cursor+4);
        for(int j=0;j<4;j++) {
            Ember b=_ink[(cursor+j)%MaxBursts];
            VERIFY(b.kind>=10 && b.t>=_seconds && b.t<_seconds+1);
            if(!j)VERIFY(fabs(b.x-limit(wish.x,.09f,.91f))<.001 &&
                         fabs(b.y-limit(wish.y,.13f,.79f))<.001 && b.t==_seconds);
        }
        NoelFrame f;
        for(int i=0;i<30;i++)f=[self frameForSize:pixels atTime:_lastTime+1./30.];
        NSData *bursts=[self pixelsForFrame:f];
        VERIFY(self.galaxy==sky && _playingSky==sky && !self.giftCount && !self.crystalCount);
        VERIFY(_partyAt<0 && _flightAt<0);
        [self resetRound];
        VERIFY(difference(bursts,[self pixelsForFrame:f])>.002);
#undef VERIFY
    }
    return YES;
}
@end

#import <CoreText/CoreText.h>
static id sample(int n){
    CGColorSpaceRef cs=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx=CGBitmapContextCreate(NULL,256,256,8,1024,cs,kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst);
    CGFloat palette[][8]={
      {.50,.92,.80,1, .017,.27,.31,1},
      {.51,.85,1.,1, .15,.24,.55,1},
      {1,.86,.68,1, .76,.18,.16,1},
      {1.,.83,.35,1, .42,.047,.21,1}
    };
    CGGradientRef grad=CGGradientCreateWithColorComponents(cs,palette[n%4],NULL,2);
    CGContextDrawRadialGradient(ctx,grad,CGPointMake(120,152),10,CGPointMake(128,128),155,kCGGradientDrawsBeforeStartLocation|kCGGradientDrawsAfterEndLocation);
    for(int j=0;j<60;j++) {
       CGFloat r=j%4+2;
       CGContextSetRGBFillColor(ctx,1.,1.,.9,.19+.53*(j%7)/7.);
       CGContextFillEllipseInRect(ctx,CGRectMake((j*137+n*37)%252, (j*j*317+5*n*17)%251,r,r));
    }
    CTFontRef font=CTFontCreateWithName(CFSTR("AppleColorEmoji"),148,NULL);
    NSString *s=@[@"🎅🏻",@"☃️",@"🦌",@"🎁",@"🎄",@"🔔",@"🍪",@"🧸"][n];
    NSAttributedString *str=[[NSAttributedString alloc] initWithString:s attributes:@{(__bridge NSString*)kCTFontAttributeName:(__bridge id)font}];
    CTLineRef line=CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)str);
    CGRect b=CTLineGetImageBounds(line,ctx);
    CGContextSetShadowWithColor(ctx,CGSizeMake(1,-4),9,CGColorGetConstantColor(kCGColorBlack));
    CGContextSetTextPosition(ctx,128-CGRectGetMidX(b),128-CGRectGetMidY(b));
    CTLineDraw(line,ctx);
    CGImageRef pic=CGBitmapContextCreateImage(ctx);
    CFRelease(line);CFRelease(font);CGGradientRelease(grad);CGContextRelease(ctx);CGColorSpaceRelease(cs);
    return CFBridgingRelease(pic);
}


int main(int argc,char**argv) { @autoreleasepool {
    if (argc != 2) return 1;
    NSString *dir=[NSString stringWithUTF8String:argv[1]];
    MTKView *view=[[MTKView alloc] initWithFrame:CGRectMake(0,0,670,952) device:MTLCreateSystemDefaultDevice()];
    view.paused=YES;
    NoelRenderer *r = [[NoelRenderer alloc]initWithView:view];
    if (!r)return 3;
    double tm=10; int n=0,taps=0;
    NSMutableArray *pics=[NSMutableArray array];
    for(int i=0;i<8;i++) [pics addObject:sample(i)];
    for(int axis=0;axis<2;axis++){
        r.horizontalFold=axis==0; r.foldPosition=.5;
        int w=axis==0?670:952,h=axis==0?952:670;
        CGImageSourceRef source=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:(h>w*1.25?@"Resources/valley-tall.jpg":@"Resources/valley.jpg")],NULL);
        CGImageRef bg=CGImageSourceCreateImageAtIndex(source,0,NULL);
        if(!bg)return 4;
        CVPixelBufferRef out=NULL;
        if(CVPixelBufferCreate(NULL,w,h,kCVPixelFormatType_32BGRA,NULL,&out)) return 5;
        for(NSNumber *total in @[@0,@1,@4,@8]){
            if(![r installPhotos:[pics subarrayWithRange:NSMakeRange(0,total.intValue)]])return 6;
            for (NSNumber *angle in @[@55,@75,@90,@110,@145,@180])
            for (int mode=0;mode<(total.intValue?3:1);mode++)
            for (int side=-1;side<=1;side++) @autoreleasepool {
                r.hingeAngle=angle.floatValue*M_PI/180.f; r.x=side*.95f; r.y=side*-.28f;
                r.galaxy=mode==1; r.photosHidden=mode==2;
                for(int i=0;i<25;++i) [r frameForSize:CGSizeMake(w,h) atTime:(tm+=1./15.)];
                if(![r render:out background:bg width:w height:h]){
                    NSLog(@"Failed %d %d %@ %@ %d",axis,mode,angle,total,side);return 7;
                }
                if(total.intValue==8 && angle.intValue==90 && mode==0 && side==0) {
                    if(!saveFrame(out,dir,[@(axis) stringValue]))return 8;
                }
                n++;if(!r.photosHidden)taps+=total.intValue;
            }
        }
        for(NSNumber *total in @[@0,@8]) {
            if(![r installPhotos:[pics subarrayWithRange:NSMakeRange(0,total.intValue)]])return 6;
            for(NSNumber *angle in @[@180,@90]) @autoreleasepool {
                r.hingeAngle=angle.floatValue*M_PI/180.f;
                if(![r checkRound:out background:bg directory:dir])return 9;
                if(![r checkGestures:out background:bg])return 10;
            }
        }
        CVPixelBufferRelease(out);CGImageRelease(bg);CFRelease(source);
    }
    printf("PASS %d rendered combinations, %d pendant hit tests, background transmissive in both panels.\n",n,taps);
    printf("PASS 8 playthroughs, 24 gifts and 40 crystals, trails, sweeps, repeat hits, encores and resets.\n");
    printf("PASS 16 gesture sequences, five fingertips, gather and move, expand, release, pendant hits and V fireworks.\n");
    return 0;
}}

