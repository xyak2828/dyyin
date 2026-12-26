// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"
#import "DyyinLiveFloatingButton.h"
#import "DyyinToastQueue.h"
#import "DyyinToastPreferences.h"
#import "DyyinPlaybackPolicy.h"
#import <QuartzCore/QuartzCore.h>

@interface DyyinToastCapsuleV103 : UIView
@property(nonatomic, strong) UILabel *label;
@property(nonatomic, strong) UIActivityIndicatorView *spinner;
@property(nonatomic, strong) UIView *statusView;
@property(nonatomic, strong) CAShapeLayer *check;
@property(nonatomic) NSUInteger generation;
@property(nonatomic, copy) dispatch_block_t didDismiss;
@property(nonatomic, copy) NSString *activityToken;
@property(nonatomic, copy) NSString *preferenceChannel;
@property(nonatomic, copy) NSString *preferenceMessage;
@property(nonatomic, copy) NSString *progressToken;
@property(nonatomic, copy) dispatch_block_t stopAction;
@property(nonatomic, strong) UIButton *stopButton;
@property(nonatomic, strong) UIProgressView *progressView;
@property(nonatomic) BOOL progressFinished;
@property(nonatomic, strong) NSArray<CAShapeLayer *> *speedMarks;
@property(nonatomic) CFTimeInterval lastAnnouncement;
- (void)setSpeedActivity:(BOOL)active;
- (void)stopProgress;
@end
@implementation DyyinToastCapsuleV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.translatesAutoresizingMaskIntoConstraints = NO; self.userInteractionEnabled = NO;
        self.accessibilityIdentifier = @"dyyin.Toast";
        self.backgroundColor = [UIColor colorWithWhite:.08 alpha:.94]; self.layer.cornerRadius = 18;
        self.layer.cornerCurve = kCACornerCurveCircular;
        self.layer.shadowColor = UIColor.blackColor.CGColor; self.layer.shadowOpacity = .12;
        self.layer.shadowRadius = 7; self.layer.shadowOffset = CGSizeMake(0, 3);
        _label = [UILabel new]; _label.textColor = UIColor.whiteColor; _label.numberOfLines = 2;
        _label.textAlignment = NSTextAlignmentCenter; _label.lineBreakMode = NSLineBreakByTruncatingTail;
        _label.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption1] scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium] maximumPointSize:17];
        _label.adjustsFontForContentSizeCategory = YES;
        _statusView = [UIView new]; _statusView.translatesAutoresizingMaskIntoConstraints = NO;
        NSLayoutConstraint *statusWidth = [_statusView.widthAnchor constraintEqualToConstant:20];
        statusWidth.priority = UILayoutPriorityDefaultHigh; statusWidth.active = YES;
        [_statusView.heightAnchor constraintEqualToConstant:20].active = YES;
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color = UIColor.whiteColor; _spinner.transform = CGAffineTransformMakeScale(.8, .8);
        _spinner.translatesAutoresizingMaskIntoConstraints = NO;
        [_statusView addSubview:_spinner];
        [NSLayoutConstraint activateConstraints:@[
            [_spinner.centerXAnchor constraintEqualToAnchor:_statusView.centerXAnchor],
            [_spinner.centerYAnchor constraintEqualToAnchor:_statusView.centerYAnchor]]];
        UIBezierPath *path = [UIBezierPath bezierPath]; [path moveToPoint:CGPointMake(2.5, 10)];
        [path addLineToPoint:CGPointMake(7.5, 15)]; [path addLineToPoint:CGPointMake(17.5, 5)];
        _check = [CAShapeLayer layer]; _check.frame = CGRectMake(0, 0, 20, 20); _check.path = path.CGPath; _check.strokeColor = [UIColor colorWithRed:.4 green:.91 blue:.72 alpha:1].CGColor;
        _check.fillColor = UIColor.clearColor.CGColor; _check.lineWidth = 2.8;
        _check.lineCap = kCALineCapRound; _check.lineJoin = kCALineJoinRound; _check.hidden = YES;
        [_statusView.layer addSublayer:_check];
        _stopButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_stopButton setTitle:@"停止" forState:UIControlStateNormal];
        _stopButton.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        _stopButton.tintColor = UIColor.whiteColor; _stopButton.hidden = YES;
        _stopButton.accessibilityLabel = @"停止当前清理";
        [_stopButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_stopButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        NSLayoutConstraint *stopWidth = [_stopButton.widthAnchor constraintGreaterThanOrEqualToConstant:36];
        stopWidth.priority = UILayoutPriorityDefaultHigh; stopWidth.active = YES;
        [_stopButton.heightAnchor constraintGreaterThanOrEqualToConstant:28].active = YES;
        [_stopButton addTarget:self action:@selector(stopProgress) forControlEvents:UIControlEventTouchUpInside];
        UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[_statusView, _label, _stopButton]];
        content.axis = UILayoutConstraintAxisHorizontal;
        content.spacing = 7; content.alignment = UIStackViewAlignmentCenter; content.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:content];
        [NSLayoutConstraint activateConstraints:@[[content.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:12],
            [content.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12],
            [content.topAnchor constraintEqualToAnchor:self.topAnchor constant:8],
            [content.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10]]];
        _progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
        _progressView.translatesAutoresizingMaskIntoConstraints=NO;
        _progressView.trackTintColor=[UIColor colorWithWhite:1 alpha:.22];
        _progressView.progressTintColor=[UIColor colorWithRed:.95 green:.42 blue:.65 alpha:1];
        _progressView.hidden=YES; [self addSubview:_progressView];
        [NSLayoutConstraint activateConstraints:@[
            [_progressView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:13],
            [_progressView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-13],
            [_progressView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-5],
            [_progressView.heightAnchor constraintEqualToConstant:2.5]]];
    } return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (DyyinApplyLiveEntryGlass(self,18)) self.label.textColor=[DyyinLiveEntryGlassStyle() isEqualToString:@"light"] ? UIColor.labelColor : UIColor.whiteColor;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.cornerRadius=MIN(CGRectGetWidth(self.bounds),CGRectGetHeight(self.bounds))*.5;
    [CATransaction commit];
}
- (void)stopProgress {
    dispatch_block_t action = self.stopAction;
    if (!action || self.progressFinished) return;
    self.stopAction = nil; self.stopButton.enabled = NO;
    action();
}
- (void)setSpeedActivity:(BOOL)active {
    if (active && !self.speedMarks) {
        NSMutableArray *marks = [NSMutableArray new];
        for (NSUInteger i = 0; i < 2; i++) {
            CGFloat x = 4.5 + i * 7;
            UIBezierPath *path = [UIBezierPath bezierPath];
            [path moveToPoint:CGPointMake(x,6)]; [path addLineToPoint:CGPointMake(x+4,10)]; [path addLineToPoint:CGPointMake(x,14)];

            CAShapeLayer *mark = [CAShapeLayer layer]; mark.frame = CGRectMake(0, 0, 20, 20); mark.path = path.CGPath;
            mark.fillColor = UIColor.clearColor.CGColor; mark.strokeColor = UIColor.whiteColor.CGColor;
            mark.lineWidth = 1.8; mark.lineCap = kCALineCapRound; mark.lineJoin = kCALineJoinRound;
            [self.statusView.layer addSublayer:mark]; [marks addObject:mark];
        }
        self.speedMarks = marks;
    }
    [self.speedMarks enumerateObjectsUsingBlock:^(CAShapeLayer *mark, NSUInteger index, BOOL *stop) {
        mark.hidden = !active;
        if (!active || UIAccessibilityIsReduceMotionEnabled()) { [mark removeAllAnimations]; return; }
        if ([mark animationForKey:@"speed"]) return;
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
        pulse.fromValue = @.3; pulse.toValue = @1; pulse.duration = .42; pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF; pulse.beginTime = CACurrentMediaTime() + index * .14;
        pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [mark addAnimation:pulse forKey:@"speed"];
    }];
}
@end

// 所有通道（含播放）共用这个相对安全区的位置。
// 只有进行中的进度胶囊接收触摸；窗口其余部分穿透。
@interface DyyinToastOverlayV103 : UIView
@property(nonatomic, strong) UIStackView *stack;
@property(nonatomic, strong) NSLayoutConstraint *topConstraint;
@end
@implementation DyyinToastOverlayV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.userInteractionEnabled = YES;
        _stack = [UIStackView new]; _stack.axis = UILayoutConstraintAxisVertical;
        _stack.alignment = UIStackViewAlignmentCenter; _stack.spacing = 6;
        _stack.userInteractionEnabled = YES; _stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_stack];
        _topConstraint = [_stack.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:28];
        [NSLayoutConstraint activateConstraints:@[
            [_stack.centerXAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.centerXAnchor],
            _topConstraint,
            [_stack.widthAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.widthAnchor constant:-32]]];
    }
    return self;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    for (UIView *view = hit; view && view != self; view = view.superview) {
        if ([view isKindOfClass:DyyinToastCapsuleV103.class]) {
            DyyinToastCapsuleV103 *card = (DyyinToastCapsuleV103 *)view;
            return card.stopAction && !card.progressFinished ? hit : nil;
        }
    }
    return nil;
}
- (void)updateToastPosition {
    CGFloat offset = CGRectGetWidth(self.bounds) > CGRectGetHeight(self.bounds) ? 32 : 28;
    if (self.topConstraint.constant != offset) self.topConstraint.constant = offset;
}
- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange]; [self updateToastPosition];
}
- (void)layoutSubviews {
    [self updateToastPosition]; [super layoutSubviews];
}
@end

@interface DyyinLiveToastRequestV103 : NSObject
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic, copy) NSString *message;
@property(nonatomic, copy) BOOL (^isCurrent)(void);
@property(nonatomic, copy) dispatch_block_t didShow;
@property(nonatomic) BOOL success;
@end
@implementation DyyinLiveToastRequestV103
@end
static DyyinToastQueueV103 *DyyinLiveToastQueue;
static void DyyinPumpLiveToasts(void);
static void DyyinEnsureToastState(void);
static BOOL DyyinLiveToastValid(DyyinLiveToastRequestV103 *request) {
    UIWindow *window=request.window;
    return UIApplication.sharedApplication.applicationState==UIApplicationStateActive &&
        window && !window.hidden && window.alpha>=.01 && (!request.isCurrent || request.isCurrent());
}
static NSMutableDictionary<NSString *, DyyinToastCapsuleV103 *> *DyyinToasts;
static NSMutableDictionary<NSString *, NSString *> *DyyinProgressTokens;
static UIStackView *DyyinToastStack;
static DyyinToastOverlayV103 *DyyinToastHost;
static void DyyinRemoveToast(NSString *channel, DyyinToastCapsuleV103 *card) {
    if (!card || DyyinToasts[channel] != card) return;
    ++card.generation;
    [card setSpeedActivity:NO]; [card.spinner stopAnimating]; [card.layer removeAllAnimations];
    card.stopAction = nil;
    dispatch_block_t completion=card.didDismiss; card.didDismiss=nil;
    [DyyinToasts removeObjectForKey:channel];
    [DyyinToastStack removeArrangedSubview:card]; [card removeFromSuperview];
    if (!DyyinToasts.count) { [DyyinToastHost removeFromSuperview]; DyyinToastHost = nil; DyyinToastStack = nil; }
    if (completion) completion();
}
void DyyinRefreshToastVisibility(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinRefreshToastVisibility(); }); return;
    }
    DyyinEnsureToastState();
    for (NSString *channel in DyyinToasts.allKeys) {
        DyyinToastCapsuleV103 *card = DyyinToasts[channel];
        if (!DyyinToastEnabledForChannel(card.preferenceChannel ?: channel, card.preferenceMessage))
            DyyinRemoveToast(channel, card);
    }

    if (!DyyinLiveToastQueue.current) DyyinPumpLiveToasts();
}
static void DyyinEnsureToastState(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinToasts = [NSMutableDictionary dictionary];
        DyyinProgressTokens = [NSMutableDictionary dictionary];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key = note.userInfo[@"key"];
            if (!key || [key hasPrefix:@"toast."]) DyyinRefreshToastVisibility();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            [DyyinLiveToastQueue reset];
            [DyyinProgressTokens removeAllObjects];
            for (NSString *key in DyyinToasts.allKeys) DyyinRemoveToast(key, DyyinToasts[key]);
        }];
    });
}
void DyyinDismissToast(NSString *channel) {
    if (!channel.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [DyyinProgressTokens removeObjectForKey:channel];
        [DyyinLiveToastQueue removeChannel:channel];
        if ([DyyinLiveToastQueue.current[@"channel"] isEqual:channel]) {
            NSDictionary *current=DyyinLiveToastQueue.current;
            DyyinRemoveToast(@"liveAssistant",DyyinToasts[@"liveAssistant"]);

            if ([DyyinLiveToastQueue finish:current]) dispatch_async(dispatch_get_main_queue(), ^{ DyyinPumpLiveToasts(); });
        }
        DyyinRemoveToast(channel, DyyinToasts[channel]);
    });
}
static void DyyinPresentToast(NSString *channel, NSString *preferenceChannel, NSString *message, BOOL loading, BOOL success, NSString *activityToken, NSTimeInterval displayDuration,
                              NSString *progressToken, dispatch_block_t stopAction, BOOL beginProgress, BOOL finishProgress, UIWindow *preferredWindow, BOOL (^isCurrent)(void), dispatch_block_t didShow, dispatch_block_t didDismiss) {
    if (!channel.length || !message.length) { if (didDismiss) didDismiss(); return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinEnsureToastState();
        if (isCurrent && !isCurrent()) {
            if (finishProgress && progressToken.length) {
                if ([DyyinProgressTokens[channel] isEqual:progressToken]) [DyyinProgressTokens removeObjectForKey:channel];
                DyyinToastCapsuleV103 *stale=DyyinToasts[channel];
                if ([stale.progressToken isEqual:progressToken]) DyyinRemoveToast(channel,stale);
            }
            if (didDismiss) didDismiss(); return;
        }
        UIWindow *window = preferredWindow ?: DyyinActiveWindow();
        BOOL visibleWindow = window && !window.hidden && window.alpha >= .01;
        if (progressToken.length && (!visibleWindow || UIApplication.sharedApplication.applicationState != UIApplicationStateActive)) {
            if (finishProgress && [DyyinProgressTokens[channel] isEqual:progressToken]) {
                [DyyinProgressTokens removeObjectForKey:channel];
                DyyinToastCapsuleV103 *card = DyyinToasts[channel];
                if ([card.progressToken isEqual:progressToken]) DyyinRemoveToast(channel,card);
            }
            return;
        }
        if (!visibleWindow) { if (didDismiss) didDismiss(); return; }
        if (progressToken.length) {
            if (beginProgress) DyyinProgressTokens[channel] = progressToken;
            else if (![DyyinProgressTokens[channel] isEqual:progressToken]) return;
            if (finishProgress) {
                [DyyinProgressTokens removeObjectForKey:channel];
                DyyinToastCapsuleV103 *current = DyyinToasts[channel];
                if (current && (![current.progressToken isEqual:progressToken] || current.progressFinished)) return;
            }
        } else [DyyinProgressTokens removeObjectForKey:channel];
        if (!DyyinToastEnabledForChannel(preferenceChannel ?: channel, message)) {

            DyyinRemoveToast(channel, DyyinToasts[channel]);
            if (didShow) didShow();
            if (didDismiss) didDismiss();
            return;
        }
        if (DyyinToastHost.superview != window) {
            for (NSString *key in DyyinToasts.allKeys) DyyinRemoveToast(key, DyyinToasts[key]);
            DyyinToastHost = [[DyyinToastOverlayV103 alloc] initWithFrame:window.bounds];
            DyyinToastStack = DyyinToastHost.stack;
            [window addSubview:DyyinToastHost];
        }
        DyyinToastCapsuleV103 *card = DyyinToasts[channel]; BOOL fresh = card == nil;
        if (progressToken.length && [card.progressToken isEqual:progressToken] && card.progressFinished) return;
        if (!card) {
            card = [DyyinToastCapsuleV103 new]; DyyinToasts[channel] = card;
            [DyyinToastStack addArrangedSubview:card];
            [card.widthAnchor constraintLessThanOrEqualToAnchor:DyyinToastStack.widthAnchor].active = YES;
            [card.widthAnchor constraintLessThanOrEqualToConstant:320].active = YES;
        }

        if (!fresh && activityToken.length && [card.activityToken isEqual:activityToken] &&
            [card.label.text isEqual:message]) {
            [window bringSubviewToFront:DyyinToastHost];
            return;
        }
        [card.layer removeAllAnimations]; card.alpha = 1; card.transform = CGAffineTransformIdentity;
        card.didDismiss=didDismiss;
        card.preferenceChannel = preferenceChannel ?: channel;
        card.preferenceMessage = message;
        NSUInteger generation = ++card.generation;
        BOOL speed = activityToken.length > 0;
        card.activityToken = activityToken;
        card.progressToken = progressToken; card.progressFinished = finishProgress;
        card.progressView.hidden=!(progressToken.length && !finishProgress);
        if (beginProgress) [card.progressView setProgress:0 animated:NO];
        card.stopAction = finishProgress ? nil : stopAction;
        card.stopButton.hidden = !card.stopAction; card.stopButton.enabled = card.stopAction != nil;
        card.userInteractionEnabled = card.stopAction != nil;
        card.label.numberOfLines = progressToken.length && !finishProgress ? 1 : 2;
        BOOL crossfade = !fresh && (loading || finishProgress) && ([channel isEqualToString:@"liveLike"] || progressToken.length) &&
            ![card.label.text isEqualToString:message] && !UIAccessibilityIsReduceMotionEnabled();
        if (crossfade) {
            [UIView transitionWithView:card.label duration:.15
                               options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowAnimatedContent
                            animations:^{ card.label.text = message; } completion:nil];
        } else card.label.text = message;
        card.statusView.hidden = !(loading || success || speed);
        card.check.hidden = !success; [card.check removeAllAnimations];
        [card setSpeedActivity:speed];
        if (loading) { if (!card.spinner.isAnimating) [card.spinner startAnimating]; }
        else [card.spinner stopAnimating];
        BOOL roomRoute=[channel isEqualToString:@"liveRoomRoute"];
        [card.stopButton setTitle:roomRoute ? @"取消" : @"停止" forState:UIControlStateNormal];
        card.stopButton.accessibilityLabel=roomRoute ? @"取消本次直播间跳转" : @"停止当前操作";
        [window bringSubviewToFront:DyyinToastHost];
        if (didShow) didShow();
        if (DyyinToasts[channel] != card) return;
        if (!DyyinToastEnabledForChannel(card.preferenceChannel, message)) {
            DyyinRemoveToast(channel, card); return;
        }
        [UIView performWithoutAnimation:^{ [DyyinToastHost layoutIfNeeded]; }];
        if (fresh) {
            card.alpha = 0; card.transform = UIAccessibilityIsReduceMotionEnabled() ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0, -6);
            [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : .22 animations:^{ card.alpha = 1; card.transform = CGAffineTransformIdentity; }];
        }
        if (success && !UIAccessibilityIsReduceMotionEnabled()) {
            CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
            animation.fromValue = @0; animation.toValue = @1; animation.duration = .36;
            [card.check addAnimation:animation forKey:@"complete"];
        }
        if (success && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
            UINotificationFeedbackGenerator *feedback = [UINotificationFeedbackGenerator new];
            [feedback notificationOccurred:UINotificationFeedbackTypeSuccess];
        }
        CFTimeInterval now = CACurrentMediaTime();
        if (fresh || !loading || now - card.lastAnnouncement >= 5) {
            UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, message);
            card.lastAnnouncement = now;
        }
        if (speed || (progressToken.length && !finishProgress)) return;
        NSTimeInterval duration = displayDuration > 0 ? displayDuration : loading ? 65 : UIAccessibilityIsVoiceOverRunning() ? 6 : 2.8;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (DyyinToasts[channel] != card || card.generation != generation) return;
            BOOL live=[channel isEqualToString:@"liveAssistant"];
            [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? .12 : live ? .26 : .18 animations:^{
                card.alpha = 0;
                if (live && !UIAccessibilityIsReduceMotionEnabled()) card.transform=CGAffineTransformMakeTranslation(0,18);
            } completion:^(__unused BOOL finished) {
                if (card.generation == generation) DyyinRemoveToast(channel, card);
            }];
        });
    });
}
static void DyyinWatchLiveToast(NSDictionary *ticket) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.25*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (DyyinLiveToastQueue.current!=ticket) return;
        if (!DyyinLiveToastValid(ticket[@"request"])) {
            DyyinRemoveToast(@"liveAssistant",DyyinToasts[@"liveAssistant"]);
            if ([DyyinLiveToastQueue finish:ticket]) DyyinPumpLiveToasts();
        } else DyyinWatchLiveToast(ticket);
    });
}
static void DyyinPumpLiveToasts(void) {
    NSDictionary *ticket;
    while ((ticket=[DyyinLiveToastQueue takeNext])) {
        DyyinLiveToastRequestV103 *request=ticket[@"request"];
        if (!DyyinLiveToastValid(request)) { [DyyinLiveToastQueue finish:ticket]; continue; }
        DyyinPresentToast(@"liveAssistant",ticket[@"channel"],request.message,NO,request.success,nil,
            UIAccessibilityIsVoiceOverRunning() ? 6 : 3.2,nil,nil,NO,NO,request.window,^BOOL {
                return DyyinLiveToastQueue.current==ticket && DyyinLiveToastValid(request);
            },^{
                dispatch_block_t commit = request.didShow;
                request.didShow = nil;
                if (commit) commit();
            },^{
                if ([DyyinLiveToastQueue finish:ticket]) dispatch_async(dispatch_get_main_queue(),^{ DyyinPumpLiveToasts(); });
            });
        DyyinWatchLiveToast(ticket);
        return;
    }
}
void DyyinEnqueueLiveToast(NSString *key, NSString *channel, NSString *message, BOOL success,
                            UIWindow *window, BOOL (^isCurrent)(void), dispatch_block_t didShow) {
    if (!key.length || !channel.length || !message.length || !window) return;
    DyyinLiveToastRequestV103 *request=[DyyinLiveToastRequestV103 new]; request.window=window;
    request.message=message; request.success=success; request.isCurrent=isCurrent; request.didShow=didShow;
    dispatch_block_t enqueue=^{
        if (!DyyinLiveToastValid(request)) return;
        if (!DyyinLiveToastQueue) DyyinLiveToastQueue=[DyyinToastQueueV103 new];
        if ([DyyinLiveToastQueue enqueue:@{@"key":[channel stringByAppendingFormat:@"/%@",key],@"channel":channel,@"request":request}])
            DyyinPumpLiveToasts();
    };
    if (NSThread.isMainThread) enqueue(); else dispatch_async(dispatch_get_main_queue(),enqueue);
}
void DyyinShowToastInWindow(NSString *channel, NSString *message, UIWindow *window, BOOL (^isCurrent)(void), dispatch_block_t didShow) {
    if (!window) return;
    DyyinPresentToast(channel,channel,message,NO,NO,nil,4,nil,nil,NO,NO,window,isCurrent,didShow,nil);
}
void DyyinShowSuccessToastInWindow(NSString *channel, NSString *message, UIWindow *window, BOOL (^isCurrent)(void), dispatch_block_t didShow) {
    if (!window || !isCurrent) return;
    DyyinPresentToast(channel,channel,message,NO,YES,nil,0,nil,nil,NO,NO,window,isCurrent,didShow,nil);
}
void DyyinShowToast(NSString *channel, NSString *message, BOOL loading, BOOL success) {
    DyyinPresentToast(channel,channel,message,loading,success,nil,0,nil,nil,NO,NO,nil,nil,nil,nil);
}
void DyyinBeginProgressToast(NSString *channel, NSString *token, NSString *message, dispatch_block_t stopAction) {
    if (!token.length) return;
    DyyinPresentToast(channel,channel,message,YES,NO,nil,0,token,stopAction,YES,NO,nil,nil,nil,nil);
}
void DyyinShowProgressToast(NSString *channel, NSString *token, NSString *message, dispatch_block_t stopAction) {
    if (!token.length) return;
    DyyinPresentToast(channel,channel,message,YES,NO,nil,0,token,stopAction,NO,NO,nil,nil,nil,nil);
}
void DyyinUpdateProgressToast(NSString *channel, NSString *token, NSString *message, double fraction) {
    if (!channel.length || !token.length || !message.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinToastCapsuleV103 *card=DyyinToasts[channel];
        if (!card || ![DyyinProgressTokens[channel] isEqual:token] || ![card.progressToken isEqual:token] || card.progressFinished) return;
        if (!DyyinToastEnabledForChannel(card.preferenceChannel ?: channel, message)) {
            DyyinRemoveToast(channel, card); return;
        }
        card.preferenceMessage = message;
        card.label.text=message; card.progressView.hidden=NO;
        [card.progressView setProgress:(float)fmax(0,MIN(1,fraction)) animated:YES];
        [DyyinToastHost layoutIfNeeded];
    });
}
void DyyinFinishProgressToast(NSString *channel, NSString *token, NSString *message, BOOL success) {
    if (!token.length) return;
    DyyinPresentToast(channel,channel,message,NO,success,nil,0,token,nil,NO,YES,nil,nil,nil,nil);
}
void DyyinBeginProgressToastInWindow(NSString *channel, NSString *token, NSString *message,
                                     dispatch_block_t stopAction, UIWindow *window, BOOL (^isCurrent)(void)) {
    if (!token.length || !window || !isCurrent) return;
    DyyinPresentToast(channel,channel,message,YES,NO,nil,0,token,stopAction,YES,NO,window,isCurrent,nil,nil);
}
void DyyinFinishProgressToastInWindow(NSString *channel, NSString *token, NSString *message,
                                      BOOL success, UIWindow *window, BOOL (^isCurrent)(void)) {
    if (!token.length || !window || !isCurrent) return;
    DyyinPresentToast(channel,channel,message,NO,success,nil,0,token,nil,NO,YES,window,isCurrent,nil,nil);
}
void DyyinDismissProgressToast(NSString *channel, NSString *token) {
    if (!channel.length || !token.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([DyyinProgressTokens[channel] isEqual:token]) [DyyinProgressTokens removeObjectForKey:channel];
        DyyinToastCapsuleV103 *card = DyyinToasts[channel];
        if ([card.progressToken isEqual:token]) DyyinRemoveToast(channel,card);
    });
}
void DyyinShowSpeedToast(NSString *token, double rate) {
    if (!token.length) return;
    char label[16]; DyyinPlaybackRateLabel(label,sizeof(label),rate);
    DyyinPresentToast(@"playback",@"playback",[NSString stringWithFormat:@"%s 快进中",label],NO,NO,token,0,nil,nil,NO,NO,nil,nil,nil,nil);
}
void DyyinShowSpeedResultToast(BOOL locked, double rate) {
    NSString *message = locked ? [NSString stringWithFormat:@"已固定 %g 倍速", DyyinPlaybackRate(rate)] : @"已恢复原倍速";
    DyyinPresentToast(@"playback",@"playback",message,NO,NO,nil,2,nil,nil,NO,NO,nil,nil,nil,nil);
}
void DyyinDismissSpeedToast(NSString *token) {
    if (!token.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinToastCapsuleV103 *card = DyyinToasts[@"playback"];
        if (![card.activityToken isEqual:token]) return;
        NSUInteger generation = ++card.generation;
        [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : .15 animations:^{
            card.alpha = 0; card.transform = CGAffineTransformMakeTranslation(0,-3);
        } completion:^(__unused BOOL finished) {
            if (card.generation == generation && [card.activityToken isEqual:token]) DyyinRemoveToast(@"playback",card);
        }];
    });
}
void DyyinSuccessToast(NSString *message) { DyyinShowToast(@"general", message, NO, YES); }
void DyyinToast(NSString *message) { DyyinShowToast(@"general", message, NO, NO); }
