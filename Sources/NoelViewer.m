#import "NoelViewer.h"

static UIColor *gold(void) {
    return [UIColor colorWithRed:1 green:.87 blue:.63 alpha:1];
}

// UIKit tracks reserved-region queries made during constraint updates.
@interface NoelViewerSurface : UIView
@property(nonatomic,strong) UIViewReservedRegion *division;
@end
@implementation NoelViewerSurface
- (void)updateConstraints {
    self.division = [self reservedRegionsOfKind:UIViewReservedRegionKind.divisionRegionKind].firstObject;
    [super updateConstraints];
}
@end

@interface NoelViewer () <UIGestureRecognizerDelegate>
@end

@implementation NoelViewer {
    NSArray<UIImage *> *_photos;
    NSUInteger _index;
    UIView *_frame;
    UIImageView *_photo;
    UILabel *_counter;
    UIButton *_close, *_remove, *_previous, *_next;
    UIScrollView *_strip;
    NSMutableArray<UIButton *> *_thumbs;
}

- (instancetype)initWithPhotos:(NSArray<UIImage *> *)photos index:(NSUInteger)index {
    if (!photos.count) return nil;
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _photos = [photos copy];
        _index = MIN(index,photos.count-1);
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    }
    return self;
}

- (void)loadView { self.view = [NoelViewerSurface new]; }
- (BOOL)prefersStatusBarHidden { return YES; }

- (UIButton *)button:(NSString *)symbol label:(NSString *)label action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *style = [UIButtonConfiguration filledButtonConfiguration];
    style.image = [UIImage systemImageNamed:symbol];
    style.baseBackgroundColor = [UIColor colorWithWhite:1 alpha:.11];
    style.baseForegroundColor = gold();
    style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    style.contentInsets = NSDirectionalEdgeInsetsMake(0,0,0,0);
    button.configuration = style;
    button.accessibilityLabel = label;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:button];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.accessibilityViewIsModal = YES;
    [self.view setNeedsUpdateConstraints];
    self.view.backgroundColor = [UIColor colorWithRed:.009 green:.024 blue:.065 alpha:.42];
    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    blur.frame = self.view.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    blur.userInteractionEnabled = NO;
    [self.view addSubview:blur];

    _frame = [UIView new];
    _frame.backgroundColor = [UIColor colorWithRed:.06 green:.075 blue:.10 alpha:.84];
    _frame.layer.cornerRadius = 20;
    _frame.layer.borderWidth = 1;
    _frame.layer.borderColor = [gold() colorWithAlphaComponent:.84].CGColor;
    _frame.layer.shadowColor = gold().CGColor;
    _frame.layer.shadowOffset = CGSizeZero;
    _frame.layer.shadowOpacity = .17;
    _frame.layer.shadowRadius = 22;
    [self.view addSubview:_frame];
    _photo = [UIImageView new];
    _photo.layer.cornerRadius = 15;
    _photo.clipsToBounds = YES;
    _photo.contentMode = UIViewContentModeScaleAspectFit;
    _photo.isAccessibilityElement = YES;
    _photo.accessibilityHint = @"轻点关闭，左右滑动切换照片";
    [_frame addSubview:_photo];

    _counter = [UILabel new];
    _counter.textColor = gold();
    _counter.textAlignment = NSTextAlignmentCenter;
    _counter.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightMedium];
    _counter.adjustsFontSizeToFitWidth = YES;
    [self.view addSubview:_counter];
    _close = [self button:@"xmark" label:@"返回圣诞树" action:@selector(closeViewer)];
    _remove = [self button:@"minus.circle" label:@"从树上取下" action:@selector(confirmRemoval)];
    _previous = [self button:@"chevron.left" label:@"上一张" action:@selector(previousPhoto)];
    _next = [self button:@"chevron.right" label:@"下一张" action:@selector(nextPhoto)];

    _strip = [UIScrollView new];
    _strip.showsHorizontalScrollIndicator = NO;
    _strip.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _strip.delaysContentTouches = NO;
    [self.view addSubview:_strip];
    _thumbs = [NSMutableArray array];
    for (NSUInteger i=0; i<_photos.count; ++i) {
        UIButton *thumb = [UIButton buttonWithType:UIButtonTypeCustom];
        thumb.tag = i;
        thumb.frame = CGRectMake(i*54,0,48,48);
        thumb.layer.cornerRadius = 13;
        thumb.layer.borderWidth = 2;
        thumb.layer.borderColor = gold().CGColor;
        thumb.clipsToBounds = YES;
        [thumb setImage:_photos[i] forState:UIControlStateNormal];
        thumb.contentHorizontalAlignment = UIControlContentHorizontalAlignmentFill;
        thumb.contentVerticalAlignment = UIControlContentVerticalAlignmentFill;
        thumb.imageView.contentMode = UIViewContentModeScaleAspectFill;
        thumb.accessibilityLabel = [NSString stringWithFormat:@"照片 %lu",(unsigned long)i+1];
        [thumb addTarget:self action:@selector(selectPhoto:) forControlEvents:UIControlEventTouchUpInside];
        [_strip addSubview:thumb];
        [_thumbs addObject:thumb];
    }
    _strip.contentSize = CGSizeMake(_photos.count*54-6,48);
    _strip.hidden = _previous.hidden = _next.hidden = _photos.count<2;

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeViewer)];
    tap.delegate = self;
    [self.view addGestureRecognizer:tap];
    for (NSUInteger i=0; i<2; ++i) {
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self
                                          action:i ? @selector(nextPhoto) : @selector(previousPhoto)];
        swipe.direction = i ? UISwipeGestureRecognizerDirectionLeft : UISwipeGestureRecognizerDirectionRight;
        swipe.delegate = self;
        [self.view addGestureRecognizer:swipe];
    }
    [self showIndex:_index];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    for (UIView *v=touch.view; v; v=v.superview)
        if (v==_strip || [v isKindOfClass:UIControl.class]) return NO;
    return YES;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.view.bounds,self.view.safeAreaInsets);
    if (CGRectIsEmpty(safe)) return;
    CGRect panel = safe, controls = safe;
    UIViewReservedRegion *fold = [(NoelViewerSurface *)self.view division];
    if (!fold) fold = [self.view reservedRegionsOfKind:UIViewReservedRegionKind.divisionRegionKind].firstObject;
    BOOL split = NO;
    if (fold.isActive) {
        CGRect seam = fold.frame;
        BOOL horizontal = seam.size.width > seam.size.height;
        if (horizontal) {
            panel.size.height = CGRectGetMinY(seam)-CGRectGetMinY(safe)-6;
            controls.origin.y = CGRectGetMaxY(seam)+6;
            controls.size.height = CGRectGetMaxY(safe)-controls.origin.y;
        } else {
            panel.size.width = CGRectGetMinX(seam)-CGRectGetMinX(safe)-6;
            controls.origin.x = CGRectGetMaxX(seam)+6;
            controls.size.width = CGRectGetMaxX(safe)-controls.origin.x;
        }
        split = MIN(panel.size.width,panel.size.height)>=120 && controls.size.width>=184 && controls.size.height>=134;
        if (!split) panel = controls = safe;
    }
    CGFloat mid = CGRectGetMidX(controls), width = controls.size.width;
    CGFloat top = split ? CGRectGetMidY(controls)-(_strip.hidden ? 22 : 60) : CGRectGetMinY(controls)+6;
    CGFloat bottom = split ? top+70 : CGRectGetMaxY(controls)-56;
    _close.frame = CGRectMake(CGRectGetMinX(controls)+10,top,44,44);
    _remove.frame = CGRectMake(CGRectGetMaxX(controls)-54,top,44,44);
    _counter.frame = CGRectMake(CGRectGetMinX(controls)+56,top,MAX(1,width-112),44);
    CGFloat stripWidth = MIN(_strip.contentSize.width, MAX(48,width-128));
    _strip.frame = CGRectMake(mid-stripWidth*.5,bottom,stripWidth,48);
    _previous.frame = CGRectMake(CGRectGetMinX(_strip.frame)-54,bottom+2,44,44);
    _next.frame = CGRectMake(CGRectGetMaxX(_strip.frame)+10,bottom+2,44,44);
    [_strip scrollRectToVisible:_thumbs[_index].frame animated:NO];
    if (!split) {
        panel.origin.y = top + 48;
        panel.size.height = (_strip.hidden ? CGRectGetMaxY(safe) : bottom-4) - panel.origin.y;
    }
    CGSize img = _photos[_index].size;
    CGFloat ratio = MAX(.001, MIN((panel.size.width-40)/MAX(1,img.width),(panel.size.height-28)/MAX(1,img.height)));
    CGFloat w = img.width*ratio, h = img.height*ratio;
    _frame.frame = CGRectMake(CGRectGetMidX(panel)-w*.5-5,CGRectGetMidY(panel)-h*.5-5,w+10,h+10);
    _photo.frame = CGRectMake(5,5,w,h);
}

- (void)showIndex:(NSUInteger)index {
    if (!self.isViewLoaded || index>=_photos.count) return;
    BOOL animate = _photo.image && _index!=index && !UIAccessibilityIsReduceMotionEnabled();
    _index = index;
    _counter.text = [NSString stringWithFormat:@"✦  %lu / %lu  ✦",(unsigned long)index+1,(unsigned long)_photos.count];
    _photo.accessibilityLabel = [NSString stringWithFormat:@"圣诞树上的第 %lu 张照片",(unsigned long)index+1];
    for (UIButton *item in _thumbs) {
        BOOL current = item.tag == (NSInteger)index;
        item.alpha = current ? 1 : .63;
        item.layer.borderWidth = current ? 2 : 0;
        item.accessibilityTraits = UIAccessibilityTraitButton | (current ? UIAccessibilityTraitSelected : 0);
    }
    void (^update)(void) = ^{
        self->_photo.image = self->_photos[index];
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
    };
    if (animate) [UIView transitionWithView:_frame duration:.24
        options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowAnimatedContent
        animations:update completion:nil];
    else update();
}

- (void)selectPhoto:(UIButton *)button { [self showIndex:button.tag]; }
- (void)previousPhoto { [self showIndex:(_index+_photos.count-1)%_photos.count]; }
- (void)nextPhoto { [self showIndex:(_index+1)%_photos.count]; }
- (void)closeViewer { [self dismissViewControllerAnimated:YES completion:nil]; }
- (BOOL)accessibilityPerformEscape { [self closeViewer]; return YES; }

- (void)confirmRemoval {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"从圣诞树上取下这张照片？"
        message:@"只移除树上的副本，手机相册里的原图会保留。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak NoelViewer *weak = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取下" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        NoelViewer *viewer = weak;
        if (!viewer) return;
        NSUInteger index = viewer->_index;
        void (^remove)(NSUInteger) = viewer.onRemove;
        [viewer.presentingViewController dismissViewControllerAnimated:YES completion:^{
            if (remove) remove(index);
        }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end
