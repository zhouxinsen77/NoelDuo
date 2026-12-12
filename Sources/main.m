#import <UIKit/UIKit.h>
#import <MetalKit/MetalKit.h>
#import <AVFAudio/AVFAudio.h>
#import "HeadCamera.h"
#import "NoelRenderer.h"
#import "NoelAlbum.h"
#import "NoelViewer.h"
#import "Chime.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <QuartzCore/QuartzCore.h>
#import "TouchShape.h"

static UIColor *champagne(void) {
    return [UIColor colorWithRed:1 green:.86 blue:.62 alpha:1];
}

// Query in updateConstraints so UIKit tracks new or disappearing regions.
@interface NoelSurface : UIView
@property(nonatomic,strong) UIViewReservedRegion *division;
@end
@implementation NoelSurface
- (void)updateConstraints {
    self.division = [self reservedRegionsOfKind:UIViewReservedRegionKind.divisionRegionKind
                                       options:UIViewReservedRegionQueryOptionsIncludeInactive].firstObject;
    [super updateConstraints];
}
@end

typedef NS_ENUM(NSInteger, NoelPose) { NoelAuto, NoelTable, NoelBook, NoelFlat };
typedef struct { BOOL across; CGFloat fraction; CGFloat angle; } FoldGeometry;

static FoldGeometry foldGeometry(CGSize size, CGRect seam, CGFloat measured, NoelPose pose, BOOL full) {
    BOOL hasAxis = !CGRectIsNull(seam) && MAX(seam.size.width,seam.size.height) > 0;
    BOOL across = hasAxis ? seam.size.width > seam.size.height : size.height > size.width;
    CGFloat fraction = !hasAxis ? .5 : (across ? CGRectGetMidY(seam)/size.height : CGRectGetMidX(seam)/size.width);
    if (!isfinite(fraction) || fraction < .16 || fraction > .84) {
        hasAxis = NO;
        fraction = .5;
    }
    CGFloat angle = (full || hasAxis) ? measured : M_PI;
    if (pose == NoelTable || pose == NoelBook) {
        if (across != (pose == NoelTable)) fraction = .5;
        across = pose == NoelTable;
        angle = M_PI_2;
    } else if (pose == NoelFlat) angle = M_PI;
    return (FoldGeometry){across,fraction,angle};
}

// Track identities across events, including staggered finger placement. UIKit's
// built-in pinch only measures two fingers. This one uses all five positions.
@interface NoelHandGesture : UIGestureRecognizer
@property(nonatomic,readonly) NoelTouchShape shape;
@end

@implementation NoelHandGesture {
    NSMutableArray<UITouch *> *_contacts;
}
- (void)reset {
    [super reset];
    [_contacts removeAllObjects];
    _shape=(NoelTouchShape){0};
}
- (void)sampleHand {
    unsigned n=(unsigned)_contacts.count;
    if(n<2)return;
    NoelTip pts[5];
    for(unsigned i=0;i<n;i++){
        CGPoint p=[_contacts[i] locationInView:self.view];
        pts[i]=(NoelTip){p.x,p.y};
    }
    CGSize bounds=self.view.bounds.size;
    measureNoelHand(&_shape,pts,n,MIN(bounds.width,bounds.height));
    self.state=self.state==UIGestureRecognizerStatePossible ?
        UIGestureRecognizerStateBegan:UIGestureRecognizerStateChanged;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if(!_contacts)_contacts=[NSMutableArray arrayWithCapacity:5];
    for(UITouch *touch in touches) {
        if(_contacts.count<5 && touch.type==UITouchTypeDirect) [_contacts addObject:touch];
        else [self ignoreTouch:touch forEvent:event];
    }
    [self sampleHand];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self sampleHand];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    // Freeze the last measured shape while the last fingers lift, rather than
    // treating their two-point span as a new pinch and accidentally changing scenes.
    BOOL active=self.state==UIGestureRecognizerStateBegan || self.state==UIGestureRecognizerStateChanged;
    for(UITouch *touch in touches) [_contacts removeObjectIdenticalTo:touch];
    if(!active || _contacts.count<2 || (_shape.peak>=3 && _contacts.count<3)) {
        self.state=active ? UIGestureRecognizerStateEnded:UIGestureRecognizerStateFailed;
    }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.state=self.state==UIGestureRecognizerStatePossible ? UIGestureRecognizerStateFailed:UIGestureRecognizerStateCancelled;
}
@end

@interface NoelController : UIViewController <UIGestureRecognizerDelegate>
- (void)beginTracking;
- (void)setInForeground:(BOOL)active;
@end

@implementation NoelController {
    UIButton *_hands;
    BOOL _multiActive;
    NSInteger _extreme, _handCount;
    CFTimeInterval _wishAt, _feedbackAt, _touchUntil;
    UIImageView *_valley;
    MTKView *_stage;
    NoelRenderer *_tree;
    HeadCamera *_camera;
    UILabel *_note;
    UIButton *_poseButton, *_music, *_photoButton, *_mission;
    AVAudioPlayer *_chimes[10];
    NSInteger _echo, _answer, _melody[5], _lastKey;
    NSUInteger _echoToken;
    BOOL _playingPattern, _earned, _drawingStars;
    float _startSpin;
    NoelAlbum *_album;
    NoelCaptureState _lastCapture;
    NSUInteger _messageToken, _displayedCount;
    BOOL _hasRestored;
    AVAudioPlayer *_player;
    BOOL _wantsMusic, _foreground;
    NoelPose _pose;
    NSInteger _shownAngle;
    UIButton *_cameraButton, *_snow, *_focus, *_center, *_stars;
    BOOL _immersive, _portrait, _didLoadBackground;
    CGFloat _angle;
    CGPoint _startView;
    CGSize _lastSize;
    UIInterfaceOrientation _lastOrientation;
    UIHingeStatus _hingeState;
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return _immersive; }

- (UIButton *)button:(NSString *)symbol label:(NSString *)label action:(SEL)selector {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *style = [UIButtonConfiguration filledButtonConfiguration];
    style.image = [UIImage systemImageNamed:symbol];
    style.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    style.imagePadding = 7;
    style.contentInsets = NSDirectionalEdgeInsetsMake(0,0,0,0);
    style.baseForegroundColor = champagne();
    style.baseBackgroundColor = [UIColor colorWithRed:.025 green:.08 blue:.17 alpha:.78];
    style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    style.background.strokeColor = [UIColor colorWithWhite:1 alpha:.25];
    style.background.strokeWidth = .65;
    button.configuration = style;
    button.accessibilityLabel = label;
    if (selector) [button addTarget:self action:selector forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:button];
    return button;
}

- (void)loadView { self.view = [NoelSurface new]; }

- (void)makePoseMenu {
    __weak NoelController *weak = self;
    NSMutableArray *items = [NSMutableArray array];
    NSArray *titles = @[@"自动跟随铰链", @"上下半折 · 90°", @"左右半折 · 90°", @"平面雪景"];
    NSArray *symbols = @[@"sensor", @"rectangle.split.1x2", @"rectangle.split.2x1", @"mountain.2"];
    for (NSInteger i=0; i<titles.count; i++) {
        UIAction *action = [UIAction actionWithTitle:titles[i] image:[UIImage systemImageNamed:symbols[i]]
            identifier:nil handler:^(__kindof UIAction *a){
                NoelController *controller = weak;
                if (!controller) return;
                controller->_pose = (NoelPose)i;
                controller->_shownAngle = -1;
                [controller makePoseMenu];
                [controller recenter];
                [controller.view setNeedsLayout];
            }];
        action.state = i == _pose ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:action];
    }
    _poseButton.menu = [UIMenu menuWithTitle:@"悬浮视角" children:items];
    _poseButton.showsMenuAsPrimaryAction = YES;
}

- (void)updateMusic {
    BOOL wantsPlayback = _foreground && _wantsMusic;
    if(!wantsPlayback) for(int i=0;i<10;i++) [_chimes[i] stop];
    if (wantsPlayback && !_player.isPlaying) {
        NSURL *url = [NSBundle.mainBundle URLForResource:@"Christmas" withExtension:@"m4a"];
        if (!_player && url) _player = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:nil];
        _player.numberOfLoops = -1;
        AVAudioSession *session = AVAudioSession.sharedInstance;
        [session setCategory:AVAudioSessionCategoryPlayback withOptions:AVAudioSessionCategoryOptionMixWithOthers error:nil];
        [session setActive:YES error:nil];
        _player.volume = 0;
        if ([_player play]) {
            [_player setVolume:.55 fadeDuration:.9];
        } else {
            _wantsMusic = NO;
            _note.text = @"音乐暂时不可用，轻点音符重试";
        }
    } else if (!wantsPlayback && _player.isPlaying) {
        [_player pause];
        [AVAudioSession.sharedInstance setActive:NO error:nil];
    }
    UIButtonConfiguration *style = _music.configuration;
    style.image = [UIImage systemImageNamed:_wantsMusic ? @"music.note" : @"speaker.slash"];
    style.baseForegroundColor = _wantsMusic ? [UIColor colorWithWhite:.09 alpha:1] : champagne();
    style.baseBackgroundColor = _wantsMusic ? champagne() : [UIColor colorWithRed:.025 green:.08 blue:.17 alpha:.78];
    _music.configuration = style;
    _music.accessibilityLabel = _wantsMusic ? @"暂停铃儿响叮当" : @"播放铃儿响叮当";
}
- (void)toggleMusic {
    _wantsMusic = !_wantsMusic;
    [NSUserDefaults.standardUserDefaults setBool:!_wantsMusic forKey:@"muteMusic"];
    [self updateMusic];
}

- (void)showAlbumMessage:(NSString *)message {
    NSUInteger token=++_messageToken;
    _note.text=message;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,message);
    __weak NoelController *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        NoelController *controller = weak;
        if (controller && token == controller->_messageToken) [controller showState:controller->_lastCapture];
    });
}

- (void)viewPhoto:(NSUInteger)index {
    if (self.presentedViewController || index >= _album.photos.count) return;
    NoelViewer *viewer=[[NoelViewer alloc] initWithPhotos:_album.photos index:index];
    __weak NoelAlbum *album=_album;
    viewer.onRemove=^(NSUInteger photo) { [album removeAtIndex:photo]; };
    [self presentViewController:viewer animated:YES completion:nil];
}

- (void)takeDownAll {
    UIAlertController *confirm=[UIAlertController alertControllerWithTitle:@"取下全部照片？"
        message:@"只会清除圣诞树中保存的副本，相册原图会保留。"
        preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak NoelAlbum *album=_album;
    [confirm addAction:[UIAlertAction actionWithTitle:@"全部取下" style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *a){ [album clear]; }]];
    [self presentViewController:confirm animated:YES completion:nil];
}

- (void)choosePhotos {
    if (!_album.photos.count) [_album addFrom:self];
}

- (void)updateAlbumControl {
    NSUInteger count = _album.photos.count;
    UIButtonConfiguration *style = _photoButton.configuration;
    style.image = [UIImage systemImageNamed:!count ? @"photo.badge.plus" :
                              (_tree.photosHidden ? @"eye.slash" : @"photo.on.rectangle.angled")];
    style.baseForegroundColor = count && !_tree.photosHidden ? [UIColor colorWithWhite:.09 alpha:1] : champagne();
    style.baseBackgroundColor = count && !_tree.photosHidden ? champagne() :
                                 [UIColor colorWithRed:.025 green:.08 blue:.17 alpha:.82];
    style.imagePadding=5;
    NSString *title=count ? [NSString stringWithFormat:@"%lu 张",(unsigned long)count] : @"照片";
    style.attributedTitle=[[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName:[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]}];
    _photoButton.configuration=style;
    _photoButton.accessibilityLabel=count ? [NSString stringWithFormat:@"管理 %lu 张照片",(unsigned long)count] : @"添加相册照片";
    if (!count) {
        _photoButton.menu=nil;
        _photoButton.showsMenuAsPrimaryAction=NO;
        return;
    }
    __weak NoelController *weak=self;
    NSMutableArray *options=[NSMutableArray new];
    if (count<8) {
        [options addObject:[UIAction actionWithTitle:@"从相册添加" image:[UIImage systemImageNamed:@"photo.badge.plus"] identifier:nil handler:^(UIAction *a){
            NoelController *owner=weak;
            if (owner) [owner->_album addFrom:owner];
        }]];
    }
    [options addObject:[UIAction actionWithTitle:@"浏览与取下" image:[UIImage systemImageNamed:@"rectangle.stack"] identifier:nil handler:^(UIAction *a){
        [weak viewPhoto:0];
    }]];
    [options addObject:[UIAction actionWithTitle:_tree.photosHidden ? @"显示照片挂饰" : @"隐藏照片挂饰"
        image:[UIImage systemImageNamed:_tree.photosHidden?@"eye":@"eye.slash"] identifier:nil handler:^(UIAction *a){
            NoelController *owner=weak;
            if (!owner) return;
            owner->_tree.photosHidden=!owner->_tree.photosHidden;
            [NSUserDefaults.standardUserDefaults setBool:owner->_tree.photosHidden forKey:@"photosHidden"];
            [owner updateAlbumControl];
            [owner showState:owner->_lastCapture];
        }]];
    UIAction *clear=[UIAction actionWithTitle:@"全部取下" image:[UIImage systemImageNamed:@"minus.circle"]
        identifier:nil handler:^(UIAction *a){ [weak takeDownAll]; }];
    clear.attributes=UIMenuElementAttributesDestructive;
    [options addObject:clear];
    _photoButton.menu=[UIMenu menuWithTitle:[NSString stringWithFormat:@"照片挂饰 · %lu / 8",(unsigned long)count] children:options];
    _photoButton.showsMenuAsPrimaryAction=YES;
}

- (void)reloadPhotos {
    NSArray<UIImage *> *images=_album.photos;
    BOOL added = _hasRestored && images.count > _displayedCount;
    if (!images.count) {
        _tree.photosHidden=NO;
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:@"photosHidden"];
    }
    _hasRestored=YES;
    _displayedCount=images.count;
    NSMutableArray *slices=[NSMutableArray arrayWithCapacity:images.count];
    for (UIImage *img in images) if (img.CGImage) [slices addObject:(__bridge id)img.CGImage];
    BOOL loaded=slices.count==images.count && [_tree installPhotos:slices];
    if (!loaded) [_tree installPhotos:@[]];
    [self updateAlbumControl];
    [self showState:_lastCapture];
    if (!loaded) [self showAlbumMessage:@"挂饰暂时无法显示，可点照片张数浏览"];
    else if (added) [self showAlbumMessage:_tree.photosHidden
        ? @"已添加，挂饰仍隐藏。点照片张数可显示"
        : @"轻点照片挂饰查看大图"];
}

- (void)playTone:(NSInteger)note {
    if (!_wantsMusic || !_foreground || note<0 || note>=10) return;
    AVAudioPlayer *tone=_chimes[note];
    tone.currentTime=0;
    tone.volume=note>=8?.76f:.61f;
    [tone play];
}

- (void)showGuide {
    NSString *body=@"五指放在树上，捏紧聚成雪花光球，张开让粒子向外舒展。转动手腕能旋转，抬手复原。\n\n点「手势」，掌心朝前摄，把五个指尖撮在一起再张开。双手拉开能扩大，比 V 放烟花，移开手复原。\n\n双指张开后松手进入星河，划过五颗雪星。双指捏合后松手回到树前。\n\n轻点树枝敲铃，长按画星尘，点树顶放烟花。拆三份礼物召唤雪橇，点礼物菜单挑战铃铛记忆。点照片看大图，右上角箭头切换沉浸模式。";
    UIAlertController *help=[UIAlertController alertControllerWithTitle:@"圣诞夜怎么玩" message:body preferredStyle:UIAlertControllerStyleAlert];
    [help addAction:[UIAlertAction actionWithTitle:@"去玩" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:help animated:YES completion:nil];
}

- (void)missionMenu {
    BOOL sky=_tree.galaxy;
    NSUInteger progress=sky?_tree.crystalCount:_tree.giftCount, goal=sky?5:3;
    NSString *title=_echo ? [NSString stringWithFormat:@"第 %ld 轮",(long)_echo-2] :
        [NSString stringWithFormat:@"%lu / %lu",(unsigned long)progress,(unsigned long)goal];
    UIButtonConfiguration *style=_mission.configuration;
    style.attributedTitle=[[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName:[UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold]}];
    style.image=[UIImage systemImageNamed:_echo?@"bell.fill":(sky?@"snowflake":@"gift.fill")];
    style.baseForegroundColor=progress==goal?[UIColor colorWithWhite:.1 alpha:1]:champagne();
    style.baseBackgroundColor=progress==goal?champagne():[UIColor colorWithRed:.13 green:.034 blue:.084 alpha:.80];
    style.imagePadding=5;
    _mission.configuration=style;
    _mission.accessibilityLabel=[NSString stringWithFormat:@"圣诞玩法，%@，%@",_echo?@"铃铛记忆":sky?@"雪星":@"礼物",title];
    __weak NoelController *weak=self;
    NSMutableArray *actions=[NSMutableArray array];
    if (_echo) {
        [actions addObject:[UIAction actionWithTitle:@"再听一次" image:[UIImage systemImageNamed:@"arrow.clockwise"] identifier:nil handler:^(UIAction *a){[weak repeatMelody:NO];}]];
        [actions addObject:[UIAction actionWithTitle:@"结束挑战" image:[UIImage systemImageNamed:@"flag.checkered"] identifier:nil handler:^(UIAction *a){[weak endMelody];}]];
    } else {
        [actions addObject:[UIAction actionWithTitle:@"铃铛记忆 · 三轮挑战" image:[UIImage systemImageNamed:@"bell.fill"] identifier:nil handler:^(UIAction *a){[weak startMelody];}]];
        if (progress==goal || _earned) {
            [actions addObject:[UIAction actionWithTitle:@"再看一次驯鹿雪橇" image:[UIImage systemImageNamed:@"sparkles"] identifier:nil handler:^(UIAction *a){
                NoelController *owner=weak; if(!owner)return;
                [owner->_tree encore]; [owner playTone:9];
            }]];
        }
        [actions addObject:[UIAction actionWithTitle:sky?@"重新连星":@"重新包好礼物" image:[UIImage systemImageNamed:@"arrow.counterclockwise"] identifier:nil handler:^(UIAction *a){
            NoelController *owner=weak; if(!owner)return;
            [owner->_tree resetRound]; [owner missionMenu]; [owner showState:owner->_lastCapture];
        }]];
        [actions addObject:[UIAction actionWithTitle:sky?@"回到圣诞树":@"去星河连星" image:[UIImage systemImageNamed:sky?@"tree.fill":@"sparkles"] identifier:nil handler:^(UIAction *a){[weak toggleGalaxy];}]];
        [actions addObject:[UIAction actionWithTitle:@"玩法说明" image:[UIImage systemImageNamed:@"questionmark.circle"] identifier:nil handler:^(UIAction *a){[weak showGuide];}]];
    }
    _mission.menu=[UIMenu menuWithTitle:_echo?@"铃铛记忆":@"圣诞夜" children:actions];
    _mission.showsMenuAsPrimaryAction=YES;
}

- (void)endMelody {
    _echo=0;
    _photoButton.enabled=YES;
    _playingPattern=NO;
    _echoToken++;
    [self missionMenu];
    [self showState:_lastCapture];
}
- (void)startMelody {
    _multiActive=NO;
    [self clearShape];
    [self yieldToTouch];
    if (_tree.galaxy) [self toggleGalaxy];
    [_tree resetRound];
    _echo=3;
    _photoButton.enabled=NO;
    if(_immersive) [self toggleFocus];
    for(int i=0;i<5;i++) {
        _melody[i]=arc4random_uniform(3);
        if (i>0 && _melody[i-1]==_melody[i]) _melody[i]=(_melody[i]+1+arc4random_uniform(2))%3;
    }
    [self repeatMelody:NO];
}
- (void)ringBox:(NSInteger)index {
    static const int tones[]={2,0,4};
    [_tree flashGift:index];
    [self playTone:tones[index]];
}
// A generation token cancels pending notes when leaving the game or switching scenes.
- (void)repeatMelody:(BOOL)retry {
    if (!_echo) return;
    NSUInteger token=++_echoToken;
    _answer=0;
    _playingPattern=YES;
    _messageToken++;
    [self missionMenu];
    _note.text=retry?@"差一点，再看一次亮起的顺序":[NSString stringWithFormat:@"记住 %ld 次亮起的顺序",(long)_echo];
    __weak NoelController *weak=self;
    for (NSInteger i=0; i<=_echo; i++) {
        NSTimeInterval lead=retry?1.18:(_echo==3?1.58:.94);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((lead+i*.76)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            NoelController *owner=weak;
            if (!owner || token!=owner->_echoToken) return;
            if (i<owner->_echo) [owner ringBox:owner->_melody[i]];
            else {
                owner->_playingPattern=NO;
                owner->_note.text=[NSString stringWithFormat:@"轮到你了，依次点礼物  0 / %ld",(long)owner->_echo];
            }
        });
    }
}
- (void)answerBox:(NSInteger)box {
    if (box<0 || box>2 || _playingPattern || !_echo) return;
    [self ringBox:box];
    if (_melody[_answer]!=box) {
        [self repeatMelody:YES]; return;
    }
    _answer++;
    if (_answer==_echo) {
        if(_echo==5){
            _earned=YES;
            [self endMelody]; [_tree encore]; [self playTone:9];
            [self showAlbumMessage:@"三轮全对！你的圣诞雪橇来了"];
        } else {
            _echo++; [self repeatMelody:NO];
            _note.text=@"答对了！下一轮多一个音";
        }
    } else _note.text=[NSString stringWithFormat:@"按顺序点礼物  %ld / %ld",(long)_answer,(long)_echo];
}
- (void)interact:(CGPoint)p sweeping:(BOOL)sweep {
    CGSize size=_stage.bounds.size;
    if (_echo) { if(!sweep)[self answerBox:[_tree giftAt:p inSize:size]]; return; }
    NSUInteger before=_tree.galaxy?_tree.crystalCount:_tree.giftCount;
    NoelHit hit=[_tree touch:p inSize:size sweeping:sweep];
    if (hit==NoelNone)return;
    if (hit==NoelBox || hit==NoelCrystal) {
        BOOL sky=hit==NoelCrystal;
        NSUInteger now=sky?_tree.crystalCount:_tree.giftCount;
        BOOL won=now>before && now==(sky?5:3);
        if(won) _earned=YES;
        if (now>before) {
            UIImpactFeedbackGenerator *haptic=[[UIImpactFeedbackGenerator alloc] initWithStyle:won?UIImpactFeedbackStyleMedium:UIImpactFeedbackStyleLight];
            [haptic impactOccurred];
        }
        [self playTone:won?9:sky?MIN(7,now+1):8];
        [self missionMenu];
        [self showState:_lastCapture];
        if(won) [self showAlbumMessage:sky?@"五颗雪星连起来了！圣诞快乐":@"礼物拆齐了，抬头看雪橇！"];
        else if (!sky) {
            NSString *name=@[@"冬青红",@"薄荷绿",@"玫瑰粉"][_tree.selectedGift];
            [self showAlbumMessage:[NSString stringWithFormat:@"灯光换成了%@  ·  已拆 %lu / 3",name,(unsigned long)now]];
        }
    } else if (hit==NoelTopper) {
        [self playTone:8];
    } else {
        [self playTone:MAX(0,MIN(7,(NSInteger)(p.x/size.width*8)))];
    }
}

- (void)tapStage:(UITapGestureRecognizer *)tap {
    if (_multiActive) return;
    [self yieldToTouch];
    CGPoint p=[tap locationInView:_stage];
    NSInteger hit=[_tree photoAtPoint:p inSize:_stage.bounds.size];
    if (!_echo && hit!=NSNotFound && hit>=0 && hit<(NSInteger)_album.photos.count) [self viewPhoto:(NSUInteger)hit];
    else [self interact:p sweeping:NO];
}
- (void)paint:(UILongPressGestureRecognizer *)gesture {
    if (_echo || _multiActive || gesture.state==UIGestureRecognizerStateCancelled) return;
    [self yieldToTouch];
    CGPoint p=[gesture locationInView:_stage];
    if(gesture.state==UIGestureRecognizerStateBegan) {
        _lastKey=-1;
        [self showAlbumMessage:@"滑动手指，给夜空画上星光"];
    }
    if(gesture.state==UIGestureRecognizerStateBegan || gesture.state==UIGestureRecognizerStateChanged) {
        [_tree trail:p inSize:_stage.bounds.size];
        NSInteger key=MAX(0,MIN(7,(NSInteger)(p.x/MAX(1,_stage.bounds.size.width)*8)));
        if (key!=_lastKey) { _lastKey=key; [self playTone:key]; }
        if (_tree.galaxy) [self interact:p sweeping:YES];
    }
}


- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:.016 green:.05 blue:.12 alpha:1];
    _valley = [UIImageView new];
    _valley.contentMode = UIViewContentModeScaleToFill;
    [self.view addSubview:_valley];
    _stage = [[MTKView alloc] initWithFrame:self.view.bounds device:MTLCreateSystemDefaultDevice()];
    [self.view addSubview:_stage];
    _tree = [[NoelRenderer alloc] initWithView:_stage];
    _tree.snow = !UIAccessibilityIsReduceMotionEnabled();
    _angle = M_PI;
    _shownAngle = -1;
    _poseButton = [self button:@"cube" label:@"悬浮视角" action:NULL];
    [self makePoseMenu];
    _mission=[self button:@"gift.fill" label:@"圣诞玩法" action:NULL];
    [self missionMenu];
    for(int i=0;i<10;i++) _chimes[i]=NoelChime(i);
    _wantsMusic = ![NSUserDefaults.standardUserDefaults boolForKey:@"muteMusic"];
    _music = [self button:@"music.note" label:@"圣诞音乐" action:@selector(toggleMusic)];
    _tree.reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    _snow = [self button:@"snowflake" label:@"飘雪" action:@selector(toggleSnow)];
    _focus = [self button:@"arrow.up.left.and.arrow.down.right" label:@"沉浸模式" action:@selector(toggleFocus)];
    _hands = [self button:@"hand.raised" label:@"隔空手势" action:@selector(toggleHands)];
    _stars = [self button:@"sparkles" label:@"化作星河" action:@selector(toggleGalaxy)];
    _cameraButton = [self button:@"viewfinder" label:@"开启头部追踪" action:@selector(toggleCamera)];
    _center = [self button:@"scope" label:@"视角归中" action:@selector(recenter)];
    _photoButton = [self button:@"photo.badge.plus" label:@"添加照片" action:@selector(choosePhotos)];
    _note = [UILabel new];
    _note.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    _note.textColor = UIColor.whiteColor;
    _note.textAlignment = NSTextAlignmentCenter;
    _note.shadowColor = [UIColor colorWithWhite:0 alpha:.75];
    _note.shadowOffset = CGSizeMake(0,1);
    _note.adjustsFontSizeToFitWidth = YES;
    _note.minimumScaleFactor = .78;
    [self.view addSubview:_note];
    [self updateSnow];
    _camera = [HeadCamera new];
    _camera.faceEnabled=NO;
    __weak NoelController *weakSelf = self;
    [self showHandButton];
    _camera.onHands = ^(NSInteger n, float spread, float x, float y, BOOL victory) {
        [weakSelf airHands:n spread:spread x:x y:y victory:victory];
    };
    _camera.onView = ^(float x, float y) {
        NoelController *owner=weakSelf;
        if (owner && owner->_camera.faceEnabled) [owner lookX:x y:y];
    };
    _camera.onState = ^(NoelCaptureState state) { [weakSelf showState:state]; };
    _album=[NoelAlbum new];
    _tree.photosHidden=[NSUserDefaults.standardUserDefaults boolForKey:@"photosHidden"];
    _album.onChange=^{ [weakSelf reloadPhotos]; };
    _album.onMessage=^(NSString *message){ [weakSelf showAlbumMessage:message]; };
    [self updateAlbumControl];
    [_album restore];
    [self showState:NoelStopped];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)];
    pan.maximumNumberOfTouches = 1;
    UILongPressGestureRecognizer *paint=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(paint:)];
    paint.minimumPressDuration=.28;
    paint.allowableMovement=11;
    [_stage addGestureRecognizer:paint];
    [pan requireGestureRecognizerToFail:paint];
    [_stage addGestureRecognizer:pan];
    _stage.multipleTouchEnabled=YES;
    NoelHandGesture *hand=[[NoelHandGesture alloc] initWithTarget:self action:@selector(sculpt:)];
    hand.delegate=self;
    [_stage addGestureRecognizer:hand];
    [_stage addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapStage:)]];
    UIHingeInteraction *hinge = [[UIHingeInteraction alloc] initWithUpdateHandler:
        ^(UIHingeInteraction *sender, UIHingeInteractionUpdate *update) {
            [weakSelf readHinge:update.hinge];
        }];
    hinge.enabled = YES;
    [self.view addInteraction:hinge];
}

- (void)readHinge:(UIHinge *)hinge {
    UIHingeStatus previous = _hingeState;
    _hingeState = hinge.status;
    CGFloat radians = hinge.angle;
    _angle = _hingeState == UIHingeStatusPartiallyOpen ?
        (isfinite(radians) && radians > 0 ? MIN(radians,M_PI) : M_PI_2) : M_PI;
    [self.view setNeedsUpdateConstraints];
    if (previous != _hingeState && _camera.active) [self recenter];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    CGFloat w = bounds.size.width, h = bounds.size.height;
    if (w < 1 || h < 1) return;
    _valley.bounds = CGRectInset(bounds,-.02*w,-.02*h);
    _valley.center = CGPointMake(w/2,h/2);
    if (!_didLoadBackground || _portrait != (h > w*1.25)) {
        _portrait = h > w*1.25;
        _valley.image = [UIImage imageNamed:_portrait ? @"valley-tall.jpg" : @"valley.jpg"];
        _didLoadBackground = YES;
    }
    _stage.frame = bounds;
    UIInterfaceOrientation current = self.view.window.windowScene.effectiveGeometry.interfaceOrientation;
    if (!CGSizeEqualToSize(bounds.size,_lastSize) || current != _lastOrientation) {
        _lastSize = bounds.size;
        _lastOrientation = current;
        [_camera orient:current];
        if (_camera.active) [self recenter];
    }

    UIViewReservedRegion *fold = [self.view reservedRegionsOfKind:UIViewReservedRegionKind.divisionRegionKind
                                                        options:UIViewReservedRegionQueryOptionsIncludeInactive].firstObject;
    CGRect seam = fold ? fold.frame : CGRectNull;
    UIWindow *window = self.view.window;
    if (!fold && window) {
        UIViewReservedRegion *inWindow = [window reservedRegionsOfKind:UIViewReservedRegionKind.divisionRegionKind
                                                            options:UIViewReservedRegionQueryOptionsIncludeInactive].firstObject;
        if (inWindow) seam = [self.view convertRect:inWindow.frame fromView:window];
    }
    CGSize screen = window.windowScene.screen.bounds.size;
    BOOL full = !screen.width || !screen.height || MIN(screen.width,screen.height) <= MIN(w,h)+2;
    FoldGeometry view = foldGeometry(bounds.size, seam, _angle, _pose, full);
    _tree.hingeAngle = view.angle;
    _tree.horizontalFold = view.across;
    _tree.foldPosition = view.fraction;
    BOOL bent = view.angle < M_PI - .06;
    NSInteger degrees = bent ? lround(view.angle*180/M_PI) : 180;
    NSInteger poseID = degrees + (view.across ? 200 : 0);
    if (_shownAngle != poseID) {
        _shownAngle = poseID;
        UIButtonConfiguration *config = _poseButton.configuration;
        NSString *title = bent ? [NSString stringWithFormat:@"悬浮 %ld°",(long)degrees] : (_pose == NoelFlat ? @"平面" : @"悬浮");
        config.attributedTitle = [[NSAttributedString alloc] initWithString:title
            attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]}];
        config.image = [UIImage systemImageNamed:bent ? (view.across ? @"rectangle.split.1x2" : @"rectangle.split.2x1") : @"cube"];
        config.baseForegroundColor = bent ? [UIColor colorWithWhite:.09 alpha:1] : champagne();
        config.baseBackgroundColor = bent ? champagne() : [UIColor colorWithRed:.025 green:.08 blue:.17 alpha:.78];
        _poseButton.configuration = config;
        _poseButton.accessibilityLabel = [@"切换视角，" stringByAppendingString:title];
    }

    CGRect safe = UIEdgeInsetsInsetRect(bounds,self.view.safeAreaInsets);
    CGFloat left = CGRectGetMinX(safe)+14, right = CGRectGetMaxX(safe)-14;
    CGFloat top = CGRectGetMinY(safe)+10;
    for (UIViewReservedRegion *camera in [self.view reservedRegionsOfKind:UIViewReservedRegionKind.occlusionRegionKind]) {
        CGRect avoid = camera.frame;
        if (CGRectGetMaxY(avoid) < top || CGRectGetMinY(avoid) > top+44) continue;
        if (CGRectGetMaxX(avoid) > right-150) right = CGRectGetMinX(avoid)-8;
        if (CGRectGetMinX(avoid) < left+114) left = CGRectGetMaxX(avoid)+8;
    }
    _poseButton.frame = CGRectMake(left,top,MIN(bent?117:92,MAX(78,right-left-152)),44);
    CGFloat available=right-CGRectGetMaxX(_poseButton.frame);
    BOOL roomForSnow=available>=243;
    _mission.frame=CGRectMake(CGRectGetMaxX(_poseButton.frame)+7,top,MIN(91,MAX(66,available-(roomForSnow?162:108))),44);
    if(available<175) _mission.frame=CGRectMake(left,top+49,84,40);
    _mission.hidden=_immersive;
    _music.frame = CGRectMake(right-148,top,44,44);
    _snow.hidden = _immersive || !roomForSnow;
    if (!roomForSnow) _music.frame = CGRectMake(right-96,top,44,44);
    _focus.frame = CGRectMake(right-44,top,44,44);
    _snow.frame = CGRectMake(right-96,top,44,44);
    CGFloat handX=CGRectGetMinX(_music.frame)-96;
    BOOL secondRow=handX<CGRectGetMaxX(_mission.frame)+7;
    for (UIViewReservedRegion *camera in [self.view reservedRegionsOfKind:UIViewReservedRegionKind.occlusionRegionKind])
        if (CGRectIntersectsRect(camera.frame,CGRectMake(handX,top,89,44))) secondRow=YES;
    _hands.frame=secondRow ? CGRectMake(right-89,top+49,89,42) : CGRectMake(handX,top,89,44);
    _hands.hidden=_immersive;

    CGFloat bottom = CGRectGetMaxY(safe)-7;
    CGFloat buttonY = bottom-69;
    _tree.playBottom=(buttonY-5)/h;
    CGFloat mid = CGRectGetMidX(safe);
    BOOL book = bent && !view.across && view.fraction*w-CGRectGetMinX(safe) >= 198 &&
                CGRectGetMaxX(safe)-view.fraction*w >= 201;
    if (book) {
        CGFloat a = view.fraction*w-18, b = view.fraction*w+18;
        CGFloat buttonWidth = MIN(172,a-CGRectGetMinX(safe)-6);
        _cameraButton.frame = CGRectMake(a-buttonWidth,buttonY,buttonWidth,45);
        CGFloat room=CGRectGetMaxX(safe)-b-4;
        CGFloat pw=MIN(94,MAX(70,room-104));
        _photoButton.frame = CGRectMake(b,buttonY,pw,44);
        _stars.frame = CGRectMake(b+pw+7,buttonY,44,44);
        _center.frame = CGRectMake(b+pw+58,buttonY,44,44);
        _note.frame = CGRectMake(CGRectGetMinX(safe)+6,bottom-21,a-CGRectGetMinX(safe)-6,20);
    } else {
        CGFloat room = safe.size.width-12;
        CGFloat gap = room>=360 ? 10 : 5;
        CGFloat pw = MIN(94,MAX(70,room-88-3*gap-160));
        CGFloat bw = MIN(178,room-88-3*gap-pw);
        CGFloat start = mid-(pw+88+bw+3*gap)*.5;
        _photoButton.frame = CGRectMake(start,buttonY+1,pw,44);
        _cameraButton.frame = CGRectMake(CGRectGetMaxX(_photoButton.frame)+gap,buttonY,bw,46);
        _stars.frame = CGRectMake(CGRectGetMaxX(_cameraButton.frame)+gap,buttonY+1,44,44);
        _center.frame = CGRectMake(CGRectGetMaxX(_stars.frame)+gap,buttonY+1,44,44);
        _note.frame = CGRectMake(CGRectGetMinX(safe)+10,bottom-20,safe.size.width-20,20);
    }
}

- (void)showState:(NoelCaptureState)state {
    _lastCapture=state;
    if (state==NoelDenied || state==NoelFailed || state==NoelStopped) {
        _camera.faceEnabled=NO;
        if (_camera.handsEnabled) {
            _camera.handsEnabled=NO;
            [self showHandButton];
            if (!_multiActive) [self clearShape];
        }
    }
    _messageToken++;
    NSString *text = @"开启头部追踪";
    NSString *hint = _tree.galaxy ? @"双指合拢，聚回树形" : @"拖动换视角 · 双指张开看星河";
    switch (state) {
        case NoelStarting: text=@"取消开启"; hint=@"正在开启前置相机"; break;
        case NoelSeeking: text=@"关闭头部追踪"; hint=@"正对相机，稍停片刻"; break;
        case NoelTracking: text=@"关闭头部追踪"; hint=@"左右移动头部 · 轻点画面沉浸观看"; break;
        case NoelDenied: hint=@"请在系统设置中允许使用相机"; break;
        case NoelFailed: hint=@"相机暂时不可用，轻点重试或拖动预览"; break;
        case NoelStopped: break;
    }
    if (state==NoelStopped && _album.photos.count && !_tree.photosHidden)
        hint=_tree.galaxy ? @"轻点星河里的照片 · 双指合拢回到树上" : @"轻点照片看大图 · 双指张开看星河";
    if (state==NoelStopped || state==NoelTracking) {
        if (_tree.galaxy)
            hint=_tree.crystalCount<5 ? @"划过五颗雪星，连成圣诞星" : @"星座已点亮 · 双指合拢回到树上";
        else if (!_tree.giftCount && state==NoelStopped)
            hint=@"五指捏紧或张开 · 点「手势」隔空玩";
        else if (_tree.giftCount<3)
            hint=@"拆开三件礼物，召唤雪橇 · 点树顶放烟花";
        else hint=@"点礼物菜单挑战铃铛记忆 · 长按画星尘";
    }
    if (!_camera.faceEnabled) text=@"开启头部追踪";
    if (_camera.handsEnabled && (state==NoelTracking || state==NoelSeeking))
        hint=@"掌心朝向前摄 · 五指撮合或张开 · 比 V 放烟花";
    if (!_tree) hint=@"渲染资源加载失败，请重新安装";
    if (_immersive && (state == NoelDenied || state == NoelFailed)) [self toggleFocus];
    UIButtonConfiguration *style = _cameraButton.configuration;
    style.title = text;
    style.image = [UIImage systemImageNamed:_camera.faceEnabled ? @"video.slash" : @"viewfinder"];
    style.baseBackgroundColor = _camera.faceEnabled ? [UIColor colorWithRed:.04 green:.11 blue:.19 alpha:.9] : champagne();
    style.baseForegroundColor = _camera.faceEnabled ? champagne() : [UIColor colorWithWhite:.09 alpha:1];
    style.attributedTitle = [[NSAttributedString alloc] initWithString:text
        attributes:@{NSFontAttributeName:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]}];
    _cameraButton.configuration = style;
    _cameraButton.accessibilityLabel = text;
    if (!_echo && !_multiActive && !_handCount) _note.text = hint;
}

- (void)beginTracking {
    [self loadViewIfNeeded];
    _camera.faceEnabled=YES;
    if (_camera.active) { [self recenter]; [self showState:_lastCapture]; return; }
    [_camera orient:self.view.window.windowScene.effectiveGeometry.interfaceOrientation];
    [self lookX:0 y:0];
    [_camera start];
}
- (void)toggleCamera {
    if (!_camera.faceEnabled) { [self beginTracking]; return; }
    _camera.faceEnabled=NO;
    [self lookX:0 y:0];
    if (_camera.handsEnabled) [self showState:_lastCapture];
    else [_camera stop];
}
- (void)setInForeground:(BOOL)active {
    [self loadViewIfNeeded];
    _foreground = active;
    [self updateMusic];
    _stage.paused = !active;
    if (!active) {
        _multiActive=NO;
        [self clearShape];
        [self lookX:0 y:0];
    }
    if(!active && _echo) [self endMelody];
    if (!active && _camera.active) [_camera stop];
}
- (void)lookX:(CGFloat)x y:(CGFloat)y {
    _tree.x = MAX(-1,MIN(1,x));
    _tree.y = MAX(-1,MIN(1,y));
    CGSize size = self.view.bounds.size;
    _valley.transform = CGAffineTransformMakeTranslation(_tree.x*size.width*.012,-_tree.y*size.height*.008);
}
- (void)recenter {
    _multiActive=NO;
    [self clearShape];
    [self yieldToTouch];
    [_camera recenter];
    if (!_echo) [self showState:_lastCapture];
    _tree.spin=0;_tree.spinVelocity=0;
    [self lookX:0 y:0];
}
- (void)pan:(UIPanGestureRecognizer *)gesture {
    if (_echo || _multiActive || gesture.state==UIGestureRecognizerStateCancelled) return;
    [self yieldToTouch];
    CGPoint p=[gesture locationInView:_stage];
    CGSize size=_stage.bounds.size;
    if (gesture.state == UIGestureRecognizerStateBegan) {
        _startView=CGPointMake(_tree.x,_tree.y);
        _startSpin=_tree.spin;
        _tree.spinVelocity=0;
        _drawingStars=NO;
    }
    [_tree trail:p inSize:size];
    if (_tree.galaxy) {
        NSUInteger before=_tree.crystalCount;
        [self interact:p sweeping:YES];
        if (_tree.crystalCount!=before) _drawingStars=YES;
        if (_drawingStars) return;
    }
    CGPoint delta = [gesture translationInView:_stage];
    CGFloat length=MAX(120,MIN(size.width,size.height)*.48);
    float gain=_tree.galaxy?2.8f:1.18f;
    _tree.spin=_startSpin+gain*delta.x/length;
    if (!_camera.faceEnabled) [self lookX:_startView.x+delta.x/(length*1.6f) y:_startView.y-delta.y/length];
    if(gesture.state==UIGestureRecognizerStateEnded && !_tree.reduceMotion) {
        CGFloat v=[gesture velocityInView:_stage].x;
        _tree.spinVelocity=MIN(5,MAX(-5,gain*v/length*.63));
    }
}
- (void)showHandButton {
    BOOL on=_camera.handsEnabled;
    UIButtonConfiguration *style=_hands.configuration;
    NSString *name=on?@"手势开":@"手势";
    style.attributedTitle=[[NSAttributedString alloc] initWithString:name attributes:@{
        NSFontAttributeName:[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]}];
    style.imagePadding=4;
    style.image=[UIImage systemImageNamed:on?@"hand.raised.fill":@"hand.raised"];
    style.baseForegroundColor=on?[UIColor colorWithWhite:.08 alpha:1]:[UIColor colorWithRed:.77 green:1 blue:.94 alpha:1];
    style.baseBackgroundColor=on?[UIColor colorWithRed:.48 green:.95 blue:.84 alpha:1]:[UIColor colorWithRed:.024 green:.14 blue:.18 alpha:.88];
    _hands.configuration=style;
    _hands.accessibilityLabel=on?@"关闭隔空手势":@"开启前置相机隔空手势";
}
- (void)clearShape {
    [_tree shape:0 at:CGPointMake(.5,.5)];
    [_tree fingertips:NULL count:0];
    _extreme=0;
    _handCount=0;
}
- (void)toggleHands {
    if (_echo) [self endMelody];
    BOOL enable=!_camera.handsEnabled;
    _camera.handsEnabled=enable;
    [self clearShape];
    [self showHandButton];
    if (enable && !_camera.active) {
        [_camera orient:self.view.window.windowScene.effectiveGeometry.interfaceOrientation];
        [_camera start];
    } else if (!enable && !_camera.faceEnabled && _camera.active) [_camera stop];
    [self showState:_lastCapture];
}
- (void)applyAmount:(float)amount point:(CGPoint)uv label:(NSString *)label {
    [_tree shape:amount at:uv];
    NSInteger edge=amount<-.83f?-1:amount>.83f?1:0;
    CFTimeInterval now=CACurrentMediaTime();
    if (edge && edge!=_extreme) {
        if (now-_feedbackAt>.38) {
            [self playTone:edge<0?0:7];
            if (_multiActive) {
                UIImpactFeedbackGenerator *tap=[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
                [tap impactOccurred];
            }
            _feedbackAt=now;
        }
        _extreme=edge;
    } else if (fabsf(amount)<.52f) _extreme=0;
    if (_immersive || _echo) return;
    NSString *result=amount<-.065f?@"聚拢":amount>.065f?@"扩大":@"原形";
    _note.text=fabsf(amount)<.065f?[NSString stringWithFormat:@"%@ · %@ · 收拢或张开手指",label,result]:
        [NSString stringWithFormat:@"%@ · %@ %d%%",label,result,(int)lroundf(fabsf(amount)*100)];
}
- (void)airHands:(NSInteger)count spread:(float)spread x:(float)x y:(float)y victory:(BOOL)victory {
    CFTimeInterval now=CACurrentMediaTime();
    if (!_camera.handsEnabled || !_camera.active || !_foreground || _multiActive || _echo ||
        self.presentedViewController || now<_touchUntil) return;
    if (count==0) {
        if (_handCount) {
            [self clearShape];
            [self showState:_lastCapture];
        }
        return;
    }
    if (!_handCount) _messageToken++;
    _handCount=count;
    CGPoint uv=CGPointMake(x,y);
    if (victory && now-_wishAt>1.5) {
        _wishAt=now;
        [_tree shape:0 at:uv]; [_tree wishAt:uv];
        [self playTone:8];
        _note.text=@"比 V · 圣诞烟花";
        return;
    }
    if(now-_wishAt<.90)return;
    float value=MAX(-1,MIN(1,(spread-.5f)*2.f));
    value=copysignf(MAX(0.f,fabsf(value)-.055f)/.945f,value);
    [self applyAmount:value point:uv label:count>1?@"双手":@"隔空五指"];
}
- (void)yieldToTouch {
    _touchUntil=CACurrentMediaTime()+.82;
    if (_handCount) {
        [self clearShape];
        [self showState:_lastCapture];
    }
}
- (void)sculpt:(NoelHandGesture *)hand {
    if (_echo)return;
    NoelTouchShape s=hand.shape;
    if(hand.state==UIGestureRecognizerStateBegan) {
        _multiActive=YES;
        _messageToken++;
        _handCount=0;
        _tree.spinVelocity=0;
        _startSpin=_tree.spin;
    }
    if(hand.state==UIGestureRecognizerStateEnded || hand.state==UIGestureRecognizerStateCancelled) {
        BOOL wasActive=_multiActive;
        _multiActive=NO;
        _touchUntil=CACurrentMediaTime()+.42;
        [self clearShape];
        int scene=noelSceneOnRelease(s,hand.state==UIGestureRecognizerStateCancelled);
        if(wasActive && ((scene>0 && !_tree.galaxy) || (scene<0 && _tree.galaxy))) [self toggleGalaxy];
        else [self showState:_lastCapture];
        return;
    }
    if(!_multiActive || s.contacts<2 || s.contacts>5)return;
    CGSize size=_stage.bounds.size;
    if(size.width<=0 || size.height<=0)return;
    CGPoint uv=CGPointMake(s.center.x/size.width,s.center.y/size.height);
    CGPoint tips[5];
    for(unsigned i=0;i<s.contacts;i++)
        tips[i]=CGPointMake(s.tips[i].x/size.width,s.tips[i].y/size.height);
    [_tree fingertips:tips count:s.contacts];
    _tree.spin=_startSpin + s.turn;
    [self applyAmount:s.amount point:uv label:[NSString stringWithFormat:@"%u 指",s.contacts]];
    if(s.contacts==2 && fabs(s.turn)<.36) {
        if (!_tree.galaxy && s.ratio>1.28) _note.text=@"双指松开进入星河 · 再添三指控制光球";
        if (_tree.galaxy && s.ratio<.74) _note.text=@"双指松开回到树形 · 再添三指控制光球";
    }
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)one
        shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)two {
    return one.view==_stage && two.view==_stage &&
        ([one isKindOfClass:NoelHandGesture.class] || [two isKindOfClass:NoelHandGesture.class]);
}

- (void)toggleGalaxy {
    _multiActive=NO;
    [self clearShape];
    [self yieldToTouch];
    if(_echo) [self endMelody];
    _tree.galaxy = !_tree.galaxy;
    _tree.spinVelocity=0;
    [self missionMenu];
    _stars.accessibilityLabel = _tree.galaxy ? @"聚回树形" : @"化作星河";
    UIButtonConfiguration *style = _stars.configuration;
    style.image = [UIImage systemImageNamed:_tree.galaxy ? @"tree.fill" : @"sparkles"];
    _stars.configuration = style;
    [self showState:_lastCapture];
}
- (void)updateSnow {
    _snow.alpha = _tree.snow ? 1 : .55;
    _snow.accessibilityValue = _tree.snow ? @"开" : @"关";
}
- (void)toggleSnow {
    _tree.snow = !_tree.snow;
    [self updateSnow];
}
- (void)toggleFocus {
    _immersive = !_immersive;
    for (UIView *v in @[_hands,_mission,_cameraButton,_note,_center,_stars,_snow,_poseButton,_music,_photoButton]) v.hidden = _immersive;
    _focus.accessibilityLabel = _immersive ? @"退出沉浸" : @"沉浸模式";
    _focus.alpha = _immersive ? .52 : 1;
    UIButtonConfiguration *style = _focus.configuration;
    style.image = [UIImage systemImageNamed:_immersive ? @"arrow.down.right.and.arrow.up.left" : @"arrow.up.left.and.arrow.down.right"];
    _focus.configuration = style;
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    [self.view setNeedsLayout];
}
@end

@interface NoelSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation NoelSceneDelegate {
    NoelController *_controller;
    BOOL _pending;
}
- (void)route:(NSSet<UIOpenURLContext *> *)urls inScene:(UIScene *)scene {
    for (UIOpenURLContext *context in urls) {
        NSURL *url = context.URL;
        if (![url.scheme.lowercaseString isEqualToString:@"noelparallax"] || ![url.host.lowercaseString isEqualToString:@"track"]) continue;
        if (scene.activationState == UISceneActivationStateForegroundActive) [_controller beginTracking];
        else _pending = YES;
        break;
    }
}
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    _controller = [NoelController new];
    self.window.rootViewController = _controller;
    [self.window makeKeyAndVisible];
    [self route:options.URLContexts inScene:scene];
}
- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)urls { [self route:urls inScene:scene]; }
- (void)sceneDidBecomeActive:(UIScene *)scene {
    [_controller setInForeground:YES];
    if (_pending) { _pending = NO; [_controller beginTracking]; }
}
- (void)sceneDidEnterBackground:(UIScene *)scene { [_controller setInForeground:NO]; }
- (void)sceneDidDisconnect:(UIScene *)scene { [_controller setInForeground:NO]; }
@end

@interface NoelAppDelegate : UIResponder <UIApplicationDelegate>
@end
@implementation NoelAppDelegate
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc,argv,nil,NSStringFromClass(NoelAppDelegate.class));
    }
}
