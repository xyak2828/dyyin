// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRecallNotifications.h"
#import "DyyinRecall.h"
#import "DyyinEditHistory.h"
#import "DyyinLiveAnalysisSession.h"
#import <UserNotifications/UserNotifications.h>
#import <CommonCrypto/CommonDigest.h>
#import <QuartzCore/QuartzCore.h>
#import "DyyinLiveFloatingButton.h"

static BOOL DyyinNoticeAccountTransition;
static NSString *const DyyinRecallRequestPrefix = @"dyyin.Recall.";
static NSString *const DyyinEditRequestPrefix = @"dyyin.Edit.";
static BOOL DyyinNoticeIsEdit(NSDictionary *record) { return [record[@"noticeKind"] isEqual:@"edit"]; }
static NSString *DyyinNoticeKind(NSDictionary *record) { return DyyinNoticeIsEdit(record) ? @"edit" : @"recall"; }
static NSString *DyyinNoticePrefix(NSDictionary *record) { return DyyinNoticeIsEdit(record) ? DyyinEditRequestPrefix : DyyinRecallRequestPrefix; }
static NSString *DyyinNoticeDigest(NSString *value) {
    NSData *data = [value dataUsingEncoding:NSUTF8StringEncoding]; unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest); NSMutableString *text = [NSMutableString string];
    for (NSUInteger i = 0; i < sizeof(digest); i++) [text appendFormat:@"%02x", digest[i]];
    return text;
}
static NSString *DyyinNoticeString(NSDictionary *record, NSString *key) {
    return [record[key] isKindOfClass:NSString.class] ? record[key] : @"";
}
static NSString *DyyinMessageNoticeTitle(NSDictionary *record) {
    NSString *name = DyyinNoticeString(record, @"senderName");
    if (!name.length) name = DyyinNoticeString(record, @"conversationName");
    if (!name.length) name = @"对方";
    if (name.length > 40) name = [[name substringToIndex:40] stringByAppendingString:@"…"];
    return [name stringByAppendingString:DyyinNoticeIsEdit(record) ? @" 编辑了一条消息" : @" 撤回了一条消息"];
}
static NSString *DyyinMessageNoticeBody(NSDictionary *record) {
    BOOL edit = DyyinNoticeIsEdit(record);
    if (!edit && ![record[@"available"] boolValue]) return @"已记录撤回事件，未取得原始内容。";
    NSString *summary = DyyinNoticeString(record, @"summary");
    if (!DyyinBool(edit ? @"edit.notificationPreview" : @"recall.notificationPreview") || !summary.length) return edit ? @"新的编辑版本已留存，点按查看该条消息的历史。" : @"消息内容已留存，点按查看。";
    return summary.length > 180 ? [[summary substringToIndex:180] stringByAppendingString:@"…"] : summary;
}
static BOOL DyyinMessageNoticeAllowed(NSDictionary *record) {
    NSString *account = DyyinNoticeString(record, @"account"), *conversation = DyyinNoticeString(record, @"conversation");
    BOOL edit = DyyinNoticeIsEdit(record);
    return !DyyinNoticeAccountTransition && DyyinBool(edit ? @"edit.notifications" : @"recall.notifications") && account.length && [account isEqual:DyyinCurrentAccountID()] &&
        conversation.length && (edit ? DyyinEditEnabledForConversation(conversation) : DyyinRecallEnabledForConversation(conversation));
}
static void DyyinOpenMessageNoticeWhenReady(NSDictionary *record, NSUInteger attempts) {
    if (attempts && (DyyinNoticeAccountTransition || UIApplication.sharedApplication.applicationState != UIApplicationStateActive || !DyyinTopController() || !DyyinCurrentAccountID().length)) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ DyyinOpenMessageNoticeWhenReady(record, attempts - 1); });
        return;
    }
    if (DyyinNoticeAccountTransition || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (![DyyinNoticeString(record, @"account") isEqual:DyyinCurrentAccountID()]) {
        DyyinToast(@"这条提醒属于另一个账号，请切换后查看"); return;
    }
    NSString *conversation = DyyinNoticeString(record, @"conversation");
    if (!conversation.length) return;
    if (DyyinNoticeIsEdit(record)) DyyinPresentEditHistory(DyyinTopController(), conversation, DyyinNoticeString(record, @"key"));
    else DyyinPresentRecallArchive(DyyinTopController(), conversation);
}
static void DyyinOpenMessageNotice(NSDictionary *record) { DyyinOpenMessageNoticeWhenReady(record, 10); }

@interface DyyinNoticeDeliveryLeaseV103 : NSObject
@property(nonatomic) UIBackgroundTaskIdentifier identifier;
- (void)finish;
@end
@implementation DyyinNoticeDeliveryLeaseV103
- (instancetype)init {
    if ((self = [super init])) {
        _identifier = UIBackgroundTaskInvalid;
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
            __weak typeof(self) weakSelf = self;
            _identifier = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"dyyin.RecallNotice" expirationHandler:^{ [weakSelf finish]; }];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [weakSelf finish]; });
        }
    }
    return self;
}
- (void)finish {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self finish]; }); return; }
    UIBackgroundTaskIdentifier identifier = self.identifier; self.identifier = UIBackgroundTaskInvalid;
    if (identifier != UIBackgroundTaskInvalid) [UIApplication.sharedApplication endBackgroundTask:identifier];
}
- (void)dealloc {
    UIBackgroundTaskIdentifier identifier = _identifier;
    if (identifier != UIBackgroundTaskInvalid) dispatch_async(dispatch_get_main_queue(), ^{ [UIApplication.sharedApplication endBackgroundTask:identifier]; });
}
@end

@interface DyyinMessageBannerV103 : UIControl <UIGestureRecognizerDelegate>
@property(nonatomic, copy) NSDictionary *record;
@property(nonatomic, strong) NSURLSessionDataTask *avatarTask;
@property(nonatomic, strong) UIImageView *portrait;
- (instancetype)initWithRecord:(NSDictionary *)record;
- (void)close;
@end
@implementation DyyinMessageBannerV103
- (instancetype)initWithRecord:(NSDictionary *)record {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.record = record; self.overrideUserInterfaceStyle = DyyinInterfaceStyle();
        self.translatesAutoresizingMaskIntoConstraints = NO; self.backgroundColor = DyyinCardBackground();
        self.layer.cornerRadius = 21; self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.shadowColor = UIColor.blackColor.CGColor; self.layer.shadowOpacity = .2;
        self.layer.shadowRadius = 18; self.layer.shadowOffset = CGSizeMake(0, 5);
        self.layer.borderWidth = .75; self.layer.borderColor = [DyyinAccent() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
        self.accessibilityIdentifier = DyyinNoticeIsEdit(record) ? @"dyyin.EditBanner" : @"dyyin.RecallBanner";
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(open)];
        tap.delegate = self; tap.cancelsTouchesInView = NO; [self addGestureRecognizer:tap];
        _portrait = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:DyyinNoticeIsEdit(record) ? @"pencil.circle.fill" : @"arrow.uturn.backward.circle.fill"]];
        _portrait.tintColor = DyyinAccent(); _portrait.contentMode = UIViewContentModeScaleAspectFill;
        _portrait.backgroundColor = [DyyinAccent() colorWithAlphaComponent:.1]; _portrait.layer.cornerRadius = 23; _portrait.clipsToBounds = YES;
        [_portrait.widthAnchor constraintEqualToConstant:46].active = YES; [_portrait.heightAnchor constraintEqualToConstant:46].active = YES;
        UILabel *eyebrow = [UILabel new]; eyebrow.text = DyyinNoticeIsEdit(record) ? @"抖音功能优化 · 编辑提醒" : @"抖音功能优化 · 撤回提醒"; eyebrow.textColor = DyyinAccent();
        eyebrow.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption2]; eyebrow.adjustsFontForContentSizeCategory = YES;
        UILabel *title = [UILabel new]; title.text = DyyinMessageNoticeTitle(record); title.numberOfLines = 2;
        title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; title.adjustsFontForContentSizeCategory = YES; title.textColor = UIColor.labelColor;
        UILabel *body = [UILabel new]; body.text = DyyinMessageNoticeBody(record); body.numberOfLines = 2;
        body.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; body.adjustsFontForContentSizeCategory = YES; body.textColor = UIColor.secondaryLabelColor;
        UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[eyebrow, title, body]]; text.axis = UILayoutConstraintAxisVertical; text.spacing = 4; text.userInteractionEnabled = NO;
        UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem]; [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
        close.tintColor = UIColor.tertiaryLabelColor; close.accessibilityLabel = @"关闭消息提醒";
        [close.widthAnchor constraintEqualToConstant:36].active = YES; [close.heightAnchor constraintEqualToConstant:44].active = YES;
        [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_portrait, text, close]];
        row.spacing = 12; row.alignment = UIStackViewAlignmentCenter; row.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:15],
            [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-7],
            [row.topAnchor constraintEqualToAnchor:self.topAnchor constant:14],
            [row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-14]
        ]];
        self.accessibilityLabel = [NSString stringWithFormat:@"%@，%@", title.text, body.text]; self.accessibilityHint = DyyinNoticeIsEdit(record) ? @"查看该条消息的编辑历史" : @"查看此会话的撤回记录";
        self.accessibilityTraits = UIAccessibilityTraitButton;
        NSString *avatar = DyyinNoticeString(record, @"senderAvatar"); if (!avatar.length) avatar = DyyinNoticeString(record, @"conversationAvatar");
        NSURL *url = [NSURL URLWithString:avatar];
        if ([@[@"https", @"http"] containsObject:url.scheme.lowercaseString] && url.host.length) {
            __weak typeof(self) weakSelf = self;
            NSURLRequest *request = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReturnCacheDataElseLoad timeoutInterval:5];
            self.avatarTask = [NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                if (error || data.length > 2 * 1024 * 1024 || !data.length) return;
                UIImage *image = [UIImage imageWithData:data]; if (!image) return;
                dispatch_async(dispatch_get_main_queue(), ^{ weakSelf.portrait.image = image; });
            }]; [self.avatarTask resume];
        }
    }
    return self;
}
- (void)layoutSubviews { [super layoutSubviews]; DyyinApplyLiveEntryGlass(self,21); }
- (void)dealloc { [self.avatarTask cancel]; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    for (UIView *view = touch.view; view && view != self; view = view.superview) if ([view isKindOfClass:UIControl.class]) return NO;
    return YES;
}
- (BOOL)accessibilityActivate { [self open]; return YES; }
- (void)open { NSDictionary *record = self.record; [self close]; DyyinOpenMessageNotice(record); }
- (void)close {
    [self.avatarTask cancel];
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : .18 animations:^{ self.alpha = 0; }
        completion:^(__unused BOOL finished) { [self removeFromSuperview]; }];
}
@end

static __weak DyyinMessageBannerV103 *DyyinVisibleMessageBanner;
static void DyyinShowMessageBanner(NSDictionary *record) {
    if (!DyyinMessageNoticeAllowed(record) || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIWindow *window = DyyinActiveWindow(); if (!window) return;
    [DyyinVisibleMessageBanner removeFromSuperview];
    DyyinMessageBannerV103 *banner = [[DyyinMessageBannerV103 alloc] initWithRecord:record]; DyyinVisibleMessageBanner = banner;
    [window addSubview:banner]; NSLayoutConstraint *width = [banner.widthAnchor constraintEqualToConstant:460]; width.priority = 750;
    [NSLayoutConstraint activateConstraints:@[width,
        [banner.centerXAnchor constraintEqualToAnchor:window.centerXAnchor],
        [banner.leadingAnchor constraintGreaterThanOrEqualToAnchor:window.safeAreaLayoutGuide.leadingAnchor constant:12],
        [banner.trailingAnchor constraintLessThanOrEqualToAnchor:window.safeAreaLayoutGuide.trailingAnchor constant:-12],
        [banner.topAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.topAnchor constant:9]
    ]];
    banner.alpha = 0; banner.transform = UIAccessibilityIsReduceMotionEnabled() ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0, -12);
    [UIView animateWithDuration:.22 animations:^{ banner.alpha = 1; banner.transform = CGAffineTransformIdentity; }];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, banner.accessibilityLabel);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (UIAccessibilityIsVoiceOverRunning() ? 10 : 6) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [banner close]; });
}
static BOOL DyyinIsMessageRequest(UNNotificationRequest *request) {
    return [request.identifier hasPrefix:DyyinRecallRequestPrefix] || [request.identifier hasPrefix:DyyinEditRequestPrefix];
}
static BOOL DyyinIsMessageNotification(UNNotification *notification) { return DyyinIsMessageRequest(notification.request); }
static NSDictionary *DyyinRecordFromRequest(UNNotificationRequest *request) {
    NSDictionary *info = request.content.userInfo;
    return @{@"account": DyyinNoticeString(info, @"DyyinAccount"), @"conversation": DyyinNoticeString(info, @"DyyinConversation"),
        @"key": DyyinNoticeString(info, @"DyyinKey"), @"noticeKind": [request.identifier hasPrefix:DyyinEditRequestPrefix] ? @"edit" : @"recall"};
}
static NSDictionary *DyyinRecordFromNotification(UNNotification *notification) { return DyyinRecordFromRequest(notification.request); }
static void DyyinInstallNotificationDelegateHooks(id delegate) {
    if (!delegate || object_getClass(delegate) == NSObject.class) return;
    static NSMutableSet *installed; static dispatch_once_t once; dispatch_once(&once, ^{ installed = [NSMutableSet set]; });
    @synchronized (installed) {
        Class cls = object_getClass(delegate);
        NSArray *selectors = @[@"userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:", @"userNotificationCenter:willPresentNotification:withCompletionHandler:"];
        for (NSUInteger index = 0; index < selectors.count; index++) {
            NSString *identity = [NSStringFromClass(cls) stringByAppendingString:selectors[index]]; if ([installed containsObject:identity]) continue;
            SEL selector = NSSelectorFromString(selectors[index]); Method method = class_getInstanceMethod(cls, selector); IMP original = NULL;
            if (!method && [delegate respondsToSelector:selector]) continue;
            if (method) {
                NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
                if (signature.numberOfArguments != 5 || signature.methodReturnType[0] != 'v' ||
                    [signature getArgumentTypeAtIndex:2][0] != '@' || [signature getArgumentTypeAtIndex:3][0] != '@' ||
                    strcmp([signature getArgumentTypeAtIndex:4], "@?") != 0) continue;
                original = method_getImplementation(method);
            }
            IMP replacement;
            if (index == 0) replacement = imp_implementationWithBlock(^(id owner, UNUserNotificationCenter *center, UNNotificationResponse *response, void (^completion)(void)) {
                if (DyyinIsMessageNotification(response.notification)) {
                    if ([response.actionIdentifier isEqual:UNNotificationDefaultActionIdentifier]) {
                        NSDictionary *record = DyyinRecordFromNotification(response.notification);
                        dispatch_async(dispatch_get_main_queue(), ^{
                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ DyyinOpenMessageNotice(record); });
                        });
                    }
                    if (completion) completion(); return;
                }
                if (original) ((void (*)(id, SEL, id, id, void (^)(void)))original)(owner, selector, center, response, completion);
                else if (completion) completion();
            });
            else replacement = imp_implementationWithBlock(^(id owner, UNUserNotificationCenter *center, UNNotification *notification, void (^completion)(UNNotificationPresentationOptions)) {
                if (DyyinIsMessageNotification(notification)) {
                    NSDictionary *record = DyyinRecordFromNotification(notification);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        BOOL allowed = DyyinMessageNoticeAllowed(record);
                        if (completion) completion(allowed ? (UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList | UNNotificationPresentationOptionSound) : 0);
                    }); return;
                }
                if (original) ((void (*)(id, SEL, id, id, void (^)(UNNotificationPresentationOptions)))original)(owner, selector, center, notification, completion);
                else if (completion) completion(0);
            });
            IMP previous = NULL;
            BOOL success = method ? DyyinHook(cls, selector, replacement, &previous) : class_addMethod(cls, selector, replacement, "v@:@@@?");
            if (success) [installed addObject:identity]; else imp_removeBlock(replacement);
        }
    }
}
static void DyyinHandleMessageEvent(NSDictionary *record) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinHandleMessageEvent(record); }); return; }
    if (![record isKindOfClass:NSDictionary.class] || !DyyinMessageNoticeAllowed(record)) return;
    NSString *messageKey = DyyinNoticeString(record, @"key"); if (!messageKey.length) return;
    NSString *version = DyyinNoticeIsEdit(record) ? DyyinNoticeString(record, @"noticeVersion") : @"";
    if (DyyinNoticeIsEdit(record) && !version.length) return;
    NSData *identity = [NSJSONSerialization dataWithJSONObject:@[DyyinNoticeKind(record), record[@"account"], record[@"conversation"], messageKey, version] options:0 error:nil];
    NSString *key = [[NSString alloc] initWithData:identity encoding:NSUTF8StringEncoding];
    if (!key.length) return;
    static NSMutableOrderedSet *recent; if (!recent) recent = [NSMutableOrderedSet orderedSet];
    if ([recent containsObject:key]) return; [recent addObject:key]; if (recent.count > 512) [recent removeObjectAtIndex:0];
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) { DyyinShowMessageBanner(record); return; }
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    DyyinInstallNotificationDelegateHooks(center.delegate);
    DyyinNoticeDeliveryLeaseV103 *lease = [DyyinNoticeDeliveryLeaseV103 new];
    [center getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        if (settings.authorizationStatus != UNAuthorizationStatusAuthorized && settings.authorizationStatus != UNAuthorizationStatusProvisional && settings.authorizationStatus != UNAuthorizationStatusEphemeral) { [lease finish]; return; }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!DyyinMessageNoticeAllowed(record)) { [lease finish]; return; }
            if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) { DyyinShowMessageBanner(record); [lease finish]; return; }
            UNMutableNotificationContent *content = [UNMutableNotificationContent new];
            content.title = DyyinMessageNoticeTitle(record); content.body = DyyinMessageNoticeBody(record);
            NSString *name = DyyinNoticeString(record, @"conversationName"); content.subtitle = name.length ? [@"dyyin · " stringByAppendingString:name] : (DyyinNoticeIsEdit(record) ? @"抖音功能优化 · 编辑提醒" : @"抖音功能优化 · 撤回提醒");
            content.sound = UNNotificationSound.defaultSound;
            content.threadIdentifier = [DyyinNoticePrefix(record) stringByAppendingString:DyyinNoticeDigest([NSString stringWithFormat:@"%@|%@", record[@"account"], record[@"conversation"]])];
            content.userInfo = @{@"DyyinAccount": record[@"account"], @"DyyinConversation": record[@"conversation"], @"DyyinKey": messageKey};
            NSString *identifier = [DyyinNoticePrefix(record) stringByAppendingString:DyyinNoticeDigest(key)];
            [center addNotificationRequest:[UNNotificationRequest requestWithIdentifier:identifier content:content trigger:nil] withCompletionHandler:^(__unused NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!DyyinMessageNoticeAllowed(record)) {
                        [UNUserNotificationCenter.currentNotificationCenter removePendingNotificationRequestsWithIdentifiers:@[identifier]];
                        [UNUserNotificationCenter.currentNotificationCenter removeDeliveredNotificationsWithIdentifiers:@[identifier]];
                    }
                    [lease finish];
                });
            }];
        });
    }];
}
static void DyyinClearMessageNotifications(BOOL removeAll, NSString *onlyKind) {
    if (DyyinVisibleMessageBanner && (!onlyKind || [onlyKind isEqual:DyyinNoticeKind(DyyinVisibleMessageBanner.record)]) && (removeAll || !DyyinMessageNoticeAllowed(DyyinVisibleMessageBanner.record))) [DyyinVisibleMessageBanner close];
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    [center getPendingNotificationRequestsWithCompletionHandler:^(NSArray<UNNotificationRequest *> *requests) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSMutableArray *ids = [NSMutableArray array];
            for (UNNotificationRequest *request in requests) {
                if (!DyyinIsMessageRequest(request)) continue;
                NSDictionary *record = DyyinRecordFromRequest(request);
                if ((!onlyKind || [onlyKind isEqual:DyyinNoticeKind(record)]) && (removeAll || !DyyinMessageNoticeAllowed(record))) [ids addObject:request.identifier];
            }
            if (ids.count) [center removePendingNotificationRequestsWithIdentifiers:ids];
        });
    }];
    [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> *notifications) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSMutableArray *ids = [NSMutableArray array];
            for (UNNotification *item in notifications) {
                NSDictionary *record = DyyinRecordFromNotification(item);
                if (DyyinIsMessageNotification(item) && (!onlyKind || [onlyKind isEqual:DyyinNoticeKind(record)]) && (removeAll || !DyyinMessageNoticeAllowed(record))) [ids addObject:item.request.identifier];
            }
            if (ids.count) [center removeDeliveredNotificationsWithIdentifiers:ids];
        });
    }];
}
static void DyyinInstallRecallAccountHook(void) {
    static BOOL installed; if (installed) return;
    Class cls = NSClassFromString(@"AWEUserService"); SEL selector = NSSelectorFromString(@"updateIsSwitchingAccount:");
    Method method = class_getInstanceMethod(cls, selector); if (!method) return;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 3 || signature.methodReturnType[0] != 'v' || !strchr("Bc", [signature getArgumentTypeAtIndex:2][0])) return;
    IMP original = method_getImplementation(method), previous = NULL;
    IMP replacement = imp_implementationWithBlock(^(id owner, BOOL switching) {
        if (switching) DyyinLAAccountTransition(YES);
        ((void (*)(id, SEL, BOOL))original)(owner, selector, switching);
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinNoticeAccountTransition = switching; DyyinClearMessageNotifications(switching, nil);
            if (!switching) DyyinLAAccountTransition(NO);
        });
    });
    installed = DyyinHook(cls, selector, replacement, &previous); if (!installed) imp_removeBlock(replacement);
}
void DyyinInstallRecallNotifications(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinRecallDetectedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) { DyyinHandleMessageEvent(notification.userInfo[@"record"]); }];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinEditDetectedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) { DyyinHandleMessageEvent(notification.userInfo[@"record"]); }];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            NSString *key = notification.userInfo[@"key"];
            if ([@[@"recall.notificationPreview", @"edit.notificationPreview"] containsObject:key] && !DyyinBool(key)) DyyinClearMessageNotifications(YES, [key hasPrefix:@"edit."] ? @"edit" : @"recall");
            else if (!key.length || [@[@"recall.enabled", @"recall.notifications", @"recall.disabledConversations", @"edit.enabled", @"edit.notifications", @"edit.disabledConversations"] containsObject:key]) DyyinClearMessageNotifications(NO, nil);
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification) { [DyyinVisibleMessageBanner close]; }];
        Class cls = UNUserNotificationCenter.class; SEL selector = @selector(setDelegate:); Method method = class_getInstanceMethod(cls, selector);
        if (method) {
            IMP original = method_getImplementation(method), previous = NULL;
            IMP replacement = imp_implementationWithBlock(^(UNUserNotificationCenter *center, id delegate) {
                DyyinInstallNotificationDelegateHooks(delegate);
                ((void (*)(id, SEL, id))original)(center, selector, delegate);
            });
            if (!DyyinHook(cls, selector, replacement, &previous)) imp_removeBlock(replacement);
        }
    });
    DyyinInstallNotificationDelegateHooks(UNUserNotificationCenter.currentNotificationCenter.delegate);
    DyyinInstallRecallAccountHook();
    DyyinClearMessageNotifications(NO, nil);
}
static void DyyinRequestMessageNotificationPermission(UIViewController *source, BOOL edit) {
    __weak UIViewController *weakSource = source;
    UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
    [center getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        if (settings.authorizationStatus == UNAuthorizationStatusNotDetermined) {
            [center requestAuthorizationWithOptions:UNAuthorizationOptionAlert | UNAuthorizationOptionSound completionHandler:^(BOOL granted, NSError *error) {
                DyyinToast(granted && !error ? (edit ? @"编辑提醒已开启，后台通知已允许" : @"撤回提醒已开启，后台通知已允许") : @"前台提醒已开启，后台通知需允许系统通知");
            }];
        } else if (settings.authorizationStatus == UNAuthorizationStatusDenied) {
            DyyinShowNotice(weakSource, @"前台提醒已开启", @"后台系统通知尚未获准。你可以到 iOS 设置 → 通知 → 抖音，允许通知。\n\n抖音被挂起或关闭后，插件无法独立收取消息。已接收的消息快照会继续保存在本机。");
        } else DyyinToast(edit ? @"编辑提醒已开启，仅对启用编辑历史的会话生效" : @"撤回提醒已开启，仅对启用防撤回的会话生效");
    }];
}
void DyyinRequestRecallNotificationPermission(UIViewController *source) { DyyinRequestMessageNotificationPermission(source, NO); }
void DyyinRequestEditNotificationPermission(UIViewController *source) { DyyinRequestMessageNotificationPermission(source, YES); }
void DyyinShowRecallNotificationStatus(UIViewController *source) {
    __weak UIViewController *weakSource = source;
    [UNUserNotificationCenter.currentNotificationCenter getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        NSString *status = @"尚未申请";
        if (settings.authorizationStatus == UNAuthorizationStatusDenied) status = @"未允许";
        else if (settings.authorizationStatus == UNAuthorizationStatusProvisional) status = @"静默通知";
        else if (settings.authorizationStatus == UNAuthorizationStatusAuthorized || settings.authorizationStatus == UNAuthorizationStatusEphemeral) status = @"已允许";
        NSString *text = [NSString stringWithFormat:@"系统通知：%@\n\n前台：收到撤回或新的编辑版本后显示提醒卡片。撤回卡片打开会话记录，编辑卡片打开对应消息的历史。\n\n后台：只有抖音仍在运行并实际收到撤回或编辑事件时，才能保存内容并发出本地通知。声音、锁屏预览和专注模式遵循 iOS 设置。\n\n被挂起或关闭：插件不能独立接收远程推送，也不能无限延长后台运行。再次进入时，会在消息重新加载后核对之前保存的内容。", status];
        DyyinShowNotice(weakSource, @"消息提醒与后台运行", text);
    }];
}
