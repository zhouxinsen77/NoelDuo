#import <UIKit/UIKit.h>

@interface NoelViewer : UIViewController
- (instancetype)initWithPhotos:(NSArray<UIImage *> *)photos index:(NSUInteger)index;
@property(nonatomic,copy) void (^onRemove)(NSUInteger index);
@end
