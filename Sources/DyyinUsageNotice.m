// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinUsageNotice.h"
#import "DyyinUsageNoticePolicy.h"
#import "DyyinCore.h"
#import <QuartzCore/QuartzCore.h>

static NSString *const DyyinUsageRevision = @"1.0-6.usage.v1";
static NSString *const DyyinUsageAcceptedOnceKey = @"usage.acceptedOnce";
static NSString *const DyyinUsageAcceptedKey = @"usage.acceptedRevision";

BOOL DyyinUsageNoticeAccepted(void) {
    NSUserDefaults *prefs = DyyinPreferences();
    BOOL accepted = DyyinUsagePreviouslyAccepted([prefs boolForKey:DyyinUsageAcceptedOnceKey], [prefs stringForKey:DyyinUsageAcceptedKey].UTF8String);
    if (accepted && ![prefs boolForKey:DyyinUsageAcceptedOnceKey]) [prefs setBool:YES forKey:DyyinUsageAcceptedOnceKey];
    return accepted;
}

@interface DyyinUsageNoticeControllerV103 : UIViewController {
    DyyinUsageReadingClock _readingClock;
}
@property(nonatomic) BOOL requiresAcknowledgement;
@property(nonatomic) BOOL visible;
@property(nonatomic) BOOL finishing;
@property(nonatomic, copy) void (^completion)(BOOL accepted);
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) UIButton *confirmButton;
@property(nonatomic, strong) UITextView *bodyView;
@property(nonatomic, strong) NSLayoutConstraint *bodyHeight;
@end

@implementation DyyinUsageNoticeControllerV103
- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = DyyinInterfaceStyle();
    self.view.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:.46];
    self.view.accessibilityViewIsModal = YES;
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = DyyinCardBackground();
    card.layer.cornerRadius = 26;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    [self.view addSubview:card];

    UILabel *title = [UILabel new];
    title.text = @"使用须知";
    title.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle2] scaledFontForFont:[UIFont boldSystemFontOfSize:22] maximumPointSize:30];
    title.adjustsFontForContentSizeCategory = YES;
    title.textColor = UIColor.labelColor;
    title.textAlignment = NSTextAlignmentCenter;
    title.numberOfLines = 0;
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    UILabel *subtitle = [UILabel new];
    subtitle.text = @"抖音功能优化 · 免费使用";
    subtitle.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    subtitle.adjustsFontForContentSizeCategory = YES;
    subtitle.textColor = DyyinAccent();
    subtitle.textAlignment = NSTextAlignmentCenter;
    subtitle.numberOfLines = 0;

    UITextView *body = [UITextView new];
    self.bodyView = body;
    body.editable = NO;
    body.selectable = YES;
    body.backgroundColor = UIColor.clearColor;
    body.textContainerInset = UIEdgeInsetsZero;
    body.textContainer.lineFragmentPadding = 0;
    body.scrollEnabled = NO;
    [body setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisVertical];
    [self updateBody];

    UIButton *confirm = [UIButton buttonWithType:UIButtonTypeSystem];
    self.confirmButton = confirm;
    confirm.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[UIFont boldSystemFontOfSize:17] maximumPointSize:26];
    confirm.titleLabel.adjustsFontForContentSizeCategory = YES;
    confirm.titleLabel.numberOfLines = 0;
    confirm.titleLabel.textAlignment = NSTextAlignmentCenter;
    confirm.contentEdgeInsets = UIEdgeInsetsMake(13, 10, 13, 10);
    confirm.layer.cornerRadius = 15;
    [confirm addTarget:self action:@selector(confirm) forControlEvents:UIControlEventTouchUpInside];
    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    [cancel setTitle:self.requiresAcknowledgement ? @"暂不进入" : @"返回设置" forState:UIControlStateNormal];
    cancel.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[UIFont systemFontOfSize:15] maximumPointSize:22];
    cancel.titleLabel.adjustsFontForContentSizeCategory = YES;
    cancel.tintColor = UIColor.secondaryLabelColor;
    [cancel addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];

    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = NO;
    scroll.showsVerticalScrollIndicator = YES;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[title, subtitle, body]];
    content.axis = UILayoutConstraintAxisVertical;
    content.spacing = 18;
    [content setCustomSpacing:5 afterView:title];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:content];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[scroll, confirm, cancel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    [stack setCustomSpacing:2 afterView:confirm];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];
    NSLayoutConstraint *width = [card.widthAnchor constraintEqualToConstant:460];
    width.priority = UILayoutPriorityDefaultHigh;
    self.bodyHeight = [body.heightAnchor constraintEqualToConstant:360];
    NSLayoutConstraint *scrollHeight = [scroll.heightAnchor constraintEqualToAnchor:content.heightAnchor];
    scrollHeight.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        width,
        [card.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        [card.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:16],
        [card.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [card.topAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [card.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:22],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-22],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:20],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        self.bodyHeight, scrollHeight,
        [content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [scroll.heightAnchor constraintGreaterThanOrEqualToConstant:40],
        [confirm.heightAnchor constraintGreaterThanOrEqualToConstant:50],
        [cancel.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(pauseReading) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(updateReading) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(contentSizeChanged) name:UIContentSizeCategoryDidChangeNotification object:nil];
    [self updateReading];
}
- (void)updateBody {
    UIFont *font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[UIFont systemFontOfSize:15] maximumPointSize:28];
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.lineSpacing = 5;
    paragraph.paragraphSpacing = 14;
    NSString *warning = @"本插件仅用于个人学习与交流，不得用于商业用途。";
    NSString *consent = @"点击“我已知晓”并继续使用，即表示本人已阅读并知悉以上内容。";
    NSString *text = [NSString stringWithFormat:@"%@\n本插件免费提供，请勿购买或付费获取。请遵守平台规则，按需开启功能；自动互动等功能的使用结果以平台实际处理为准。\n版本说明\n适配抖音 39.9.0 与 41.4.0（41.4.0 签名注入实测主要功能正常，未逐一验证全部功能），其他版本可能存在兼容性差异。如遇异常，请先关闭相关功能，并可在关于插件页复制兼容性自检报告。\n%@", warning, consent];
    NSMutableAttributedString *body = [[NSMutableAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: font, NSForegroundColorAttributeName: UIColor.secondaryLabelColor,
        NSParagraphStyleAttributeName: paragraph
    }];
    UIFont *emphasis = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[UIFont boldSystemFontOfSize:17] maximumPointSize:30];
    [body addAttributes:@{NSFontAttributeName: emphasis, NSForegroundColorAttributeName: UIColor.systemRedColor} range:[text rangeOfString:warning]];
    [body addAttributes:@{NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], NSForegroundColorAttributeName: UIColor.labelColor} range:[text rangeOfString:@"版本说明"]];
    [body addAttribute:NSForegroundColorAttributeName value:UIColor.labelColor range:[text rangeOfString:consent]];
    self.bodyView.attributedText = body;
}
- (void)contentSizeChanged {
    [self updateBody];
    [self.view setNeedsLayout];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.bodyView.bounds);
    if (width <= 0) return;
    CGFloat desired = ceil([self.bodyView sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    if (fabs(self.bodyHeight.constant - desired) > .5) self.bodyHeight.constant = desired;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.visible = YES;
    [self updateReading];
    if (self.requiresAcknowledgement && !self.timer) {
        __weak typeof(self) weakSelf = self;
        self.timer = [NSTimer timerWithTimeInterval:.1 repeats:YES block:^(__unused NSTimer *timer) { [weakSelf updateReading]; }];
        [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    }
}
- (void)viewWillDisappear:(BOOL)animated {
    [self pauseReading];
    self.visible = NO;
    [self.timer invalidate];
    self.timer = nil;
    [super viewWillDisappear:animated];
}
- (void)pauseReading {
    DyyinUsageReadingUpdate(&_readingClock, CACurrentMediaTime(), false);
    [self updateButton];
}
- (void)updateReading {
    BOOL reading = self.visible && !self.finishing && self.view.window && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    DyyinUsageReadingUpdate(&_readingClock, CACurrentMediaTime(), reading);
    [self updateButton];
}
- (void)updateButton {
    unsigned remaining = self.requiresAcknowledgement ? DyyinUsageReadingRemaining(&_readingClock) : 0;
    BOOL enabled = !self.finishing && (!self.requiresAcknowledgement || DyyinUsageReadingCanConfirm(&_readingClock));
    self.confirmButton.enabled = enabled;
    [self.confirmButton setTitle:remaining ? [NSString stringWithFormat:@"请阅读（%u 秒）", remaining] : @"我已知晓" forState:UIControlStateNormal];
    self.confirmButton.backgroundColor = enabled ? DyyinAccent() : UIColor.tertiarySystemFillColor;
    [self.confirmButton setTitleColor:DyyinAccentForeground() forState:UIControlStateNormal];
    [self.confirmButton setTitleColor:UIColor.secondaryLabelColor forState:UIControlStateDisabled];
    self.confirmButton.accessibilityHint = remaining ? @"请在前台阅读满五秒后确认" : @"确认已阅读并继续使用";
}
- (void)confirm {
    if (self.finishing) return;
    [self updateReading];
    if (self.requiresAcknowledgement && !DyyinUsageReadingCanConfirm(&_readingClock)) return;
    [DyyinPreferences() setObject:DyyinUsageRevision forKey:DyyinUsageAcceptedKey];
    [DyyinPreferences() setBool:YES forKey:DyyinUsageAcceptedOnceKey];
    [self finish:YES];
}
- (void)cancel { [self finish:!self.requiresAcknowledgement]; }
- (void)finish:(BOOL)accepted {
    if (self.finishing) return;
    self.finishing = YES;
    [self pauseReading];
    [self.timer invalidate];
    self.timer = nil;
    void (^completion)(BOOL) = self.completion;
    self.completion = nil;
    [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:^{ if (completion) completion(accepted); }];
}
- (UIStatusBarStyle)preferredStatusBarStyle { return DyyinInterfaceStyle() == UIUserInterfaceStyleDark ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent; }
- (void)dealloc { [self.timer invalidate]; [NSNotificationCenter.defaultCenter removeObserver:self]; }
@end

BOOL DyyinPresentUsageNotice(UIViewController *source, void (^completion)(BOOL accepted)) {
    if (!NSThread.isMainThread || !source.view.window || source.presentedViewController || source.isBeingDismissed || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    DyyinUsageNoticeControllerV103 *notice = [DyyinUsageNoticeControllerV103 new];
    notice.requiresAcknowledgement = !DyyinUsageNoticeAccepted();
    notice.completion = completion;
    notice.modalPresentationStyle = UIModalPresentationOverFullScreen;
    notice.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    notice.modalInPresentation = YES;
    [source presentViewController:notice animated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
    return YES;
}
