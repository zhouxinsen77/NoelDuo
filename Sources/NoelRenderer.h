#import <MetalKit/MetalKit.h>

typedef NS_ENUM(NSInteger, NoelHit) {
    NoelBell = 0, NoelTopper = 1, NoelBox = 2, NoelCrystal = 3, NoelNone = 4
};

@interface NoelRenderer : NSObject <MTKViewDelegate>
- (instancetype)initWithView:(MTKView *)view;

@property(nonatomic) float x, y;
@property(nonatomic) float hingeAngle, foldPosition;
@property(nonatomic) BOOL horizontalFold, galaxy, snow, reduceMotion;
// An array of upright CGImageRefs. Texture slices are local to this renderer.
- (BOOL)installPhotos:(NSArray *)images;
- (NSInteger)photoAtPoint:(CGPoint)p inSize:(CGSize)size;
@property(nonatomic) BOOL photosHidden;
// Touch points use the current view's local coordinate system, just like photoAtPoint:.
@property(nonatomic, readonly) NSUInteger giftCount, crystalCount;
@property(nonatomic, readonly) NSInteger selectedGift, lastCrystal;
@property(nonatomic) float spin, spinVelocity, playBottom;
- (NoelHit)touch:(CGPoint)point inSize:(CGSize)size sweeping:(BOOL)sweep;
- (void)trail:(CGPoint)point inSize:(CGSize)size;
- (NSInteger)giftAt:(CGPoint)p inSize:(CGSize)size;
- (void)flashGift:(NSInteger)index;
// Normalized screen coordinates. -1 gathers, +1 opens and 0 restores.
- (void)shape:(float)amount at:(CGPoint)uv;
- (void)wishAt:(CGPoint)uv;
- (void)fingertips:(const CGPoint *)points count:(NSUInteger)count;
- (void)encore;
- (void)resetRound;
@end
