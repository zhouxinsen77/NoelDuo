#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, NoelCaptureState) {
    NoelStopped, NoelStarting, NoelSeeking, NoelTracking, NoelDenied, NoelFailed
};

@interface HeadCamera : NSObject
@property(nonatomic, copy) void (^onState)(NoelCaptureState);
@property(nonatomic, copy) void (^onView)(float x, float y);
@property(atomic) BOOL faceEnabled;
// Main queue, mirrored selfie coordinates (origin at top left). Count 0
// resets to neutral. A held V produces just one positive victory event.
@property(atomic) BOOL handsEnabled;
@property(nonatomic, copy) void (^onHands)(NSInteger count, float spread, float x, float y, BOOL victory);
@property(nonatomic, readonly) BOOL active;
- (void)start;
- (void)stop;
- (void)recenter;
- (void)orient:(UIInterfaceOrientation)orientation;
@end
