#import "NoelAlbum.h"
#import <PhotosUI/PHPicker.h>
#import <ImageIO/ImageIO.h>

static const NSUInteger NoelPhotoLimit = 8;

// Read the temporary provider URL in its callback. ImageIO resolves EXIF rotation
// during downsampling. The new JPEG never includes an asset ID, GPS or source EXIF.
static NSData *NoelPhotoCopy(NSURL *url) {
    if (!url) return nil;
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceShouldCache : @NO,
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform : @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize : @1200
    };
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, (__bridge CFDictionaryRef)options);
    if (!src) return nil;
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)options);
    CFRelease(src);
    if (!image) return nil;
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef dst = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,
                                                                 CFSTR("public.jpeg"), 1, NULL);
    BOOL ok = NO;
    if (dst) {
        NSDictionary *settings = @{(__bridge NSString *)kCGImageDestinationLossyCompressionQuality : @.88};
        CGImageDestinationAddImage(dst, image, (__bridge CFDictionaryRef)settings);
        ok = CGImageDestinationFinalize(dst);
        CFRelease(dst);
    }
    CGImageRelease(image);
    return ok ? data : nil;
}

@interface NoelAlbum () <PHPickerViewControllerDelegate>
@end

@implementation NoelAlbum {
    NSArray<NSData *> *_copies;
    dispatch_queue_t _queue;
    BOOL _busy;
}

- (instancetype)init {
    if ((self = [super init])) {
        _copies = @[];
        _photos = @[];
        _queue = dispatch_queue_create("app.noelduo.album", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (NSURL *)fileURL {
    NSURL *base = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                      inDomains:NSUserDomainMask].firstObject;
    return [[base URLByAppendingPathComponent:@"NoelAlbum" isDirectory:YES]
            URLByAppendingPathComponent:@"ornaments.plist"];
}

- (void)message:(NSString *)text {
    if (text && self.onMessage) self.onMessage(text);
}

- (void)publish:(NSArray<NSData *> *)copies images:(NSArray<UIImage *> *)images {
    _busy = NO;
    _copies = [copies copy];
    _photos = [images copy];
    if (self.onChange) self.onChange();
}

- (void)restore {
    if (_busy) return;
    _busy = YES;
    dispatch_async(_queue, ^{
        NSURL *url = self.fileURL;
        NSArray *saved = [NSArray arrayWithContentsOfURL:url error:nil];
        NSMutableArray *copies = [NSMutableArray array], *images = [NSMutableArray array];
        for (NSData *data in saved) {
            if (images.count == NoelPhotoLimit) break;
            if (![data isKindOfClass:NSData.class]) continue;
            UIImage *image = [UIImage imageWithData:data];
            if (!image) continue;
            [copies addObject:data];
            [images addObject:image];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self publish:copies images:images];
        });
    });
}

// One atomic file keeps order and content in sync even across interruptions.
- (void)save:(NSArray<NSData *> *)copies images:(NSArray<UIImage *> *)images message:(NSString *)message {
    _busy = YES;
    dispatch_async(_queue, ^{
        NSURL *url = self.fileURL, *dir = url.URLByDeletingLastPathComponent;
        NSFileManager *files = NSFileManager.defaultManager;
        BOOL ok;
        if (!copies.count) {
            ok = ![files fileExistsAtPath:url.path] || [files removeItemAtURL:url error:nil];
        } else {
            NSData *data = [NSPropertyListSerialization dataWithPropertyList:copies
                             format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
            ok = [files createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil] &&
                 [dir setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil] &&
                 [data writeToURL:url options:NSDataWritingAtomic | NSDataWritingFileProtectionComplete error:nil];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_busy = NO;
            if (ok) [self publish:copies images:images];
            [self message:ok ? message : @"未能保存照片更改，请检查本机可用空间后重试"];
        });
    });
}

- (BOOL)ready {
    if (_busy) [self message:@"正在处理照片，请稍候"];
    return !_busy;
}

- (void)addFrom:(UIViewController *)host {
    if (![self ready] || host.presentedViewController) return;
    if (_photos.count >= NoelPhotoLimit) {
        [self message:@"最多挂 8 张照片，请先取下一张"];
        return;
    }
    // The system picker supplies only the items explicitly chosen by the user.
    PHPickerConfiguration *config = [PHPickerConfiguration new];
    config.filter = PHPickerFilter.imagesFilter;
    config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCompatible;
    config.selectionLimit = NoelPhotoLimit - _photos.count;
    if (config.selectionLimit > 1) config.selection = PHPickerConfigurationSelectionOrdered;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = self;
    [host presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count || ![self ready]) return;
    _busy = YES;
    [self message:@"正在准备照片…"];
    [self import:results index:0 copies:[_copies mutableCopy] images:[_photos mutableCopy]];
}

// Request files sequentially so iCloud downloads cannot change selection order or
// cause multiple large photo decoders to run simultaneously.
- (void)import:(NSArray<PHPickerResult *> *)results index:(NSUInteger)index
        copies:(NSMutableArray *)copies images:(NSMutableArray *)images {
    if (index == results.count || images.count == NoelPhotoLimit) {
        NSUInteger added = images.count - _photos.count;
        if (!added) {
            _busy = NO;
            [self message:@"无法读取所选照片，请检查网络或换张照片重试"];
            return;
        }
        NSString *note = added == results.count ? nil :
            [NSString stringWithFormat:@"已添加 %lu 张，部分照片读取失败", (unsigned long)added];
        [self save:copies images:images message:note];
        return;
    }
    NSItemProvider *provider = results[index].itemProvider;
    [provider loadFileRepresentationForTypeIdentifier:@"public.image"
                                     completionHandler:^(NSURL *file, NSError *error) {
        @autoreleasepool {
            NSData *data = error ? nil : NoelPhotoCopy(file);
            UIImage *photo = data ? [UIImage imageWithData:data] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (photo) {
                    [copies addObject:data];
                    [images addObject:photo];
                }
                [self import:results index:index+1 copies:copies images:images];
            });
        }
    }];
}

- (void)removeAtIndex:(NSUInteger)index {
    if (![self ready] || index >= _photos.count) return;
    NSMutableArray *copies = [_copies mutableCopy], *images = [_photos mutableCopy];
    [copies removeObjectAtIndex:index];
    [images removeObjectAtIndex:index];
    [self save:copies images:images message:@"已取下照片，原图仍在相册中"];
}

- (void)clear {
    if ([self ready] && _photos.count)
        [self save:@[] images:@[] message:@"已取下全部照片，原图仍在相册中"];
}
@end
