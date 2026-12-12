#import <UIKit/UIKit.h>

/// Up to eight user-picked photos, in selection order. Use on the main thread.
@interface NoelAlbum : NSObject
@property(nonatomic, readonly, copy) NSArray<UIImage *> *photos;
@property(nonatomic, copy) void (^onChange)(void);
@property(nonatomic, copy) void (^onMessage)(NSString *);
- (void)restore;
- (void)addFrom:(UIViewController *)host;
- (void)removeAtIndex:(NSUInteger)index;
- (void)clear;
@end
