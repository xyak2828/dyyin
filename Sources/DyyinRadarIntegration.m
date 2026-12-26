// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinEnhancements.h"
#import "DyyinRadarUI.h"
#import "DyyinAccountScope.h"

static NSMutableArray<NSDictionary *> *DyyinRadarDeferredNoticeEvents;
static BOOL DyyinRadarNoticeScheduled;
static NSUInteger DyyinRadarNoticeGeneration;
static NSString *DyyinRadarNoticeAccount;

static void DyyinRadarClearPendingNotice(void) {
    DyyinRadarNoticeGeneration++; DyyinRadarNoticeScheduled = NO;
    [DyyinRadarDeferredNoticeEvents removeAllObjects]; DyyinRadarNoticeAccount = nil;
    DyyinRadarDismissNotice();
}
static BOOL DyyinRadarNoticeEnabled(void) {
    return DyyinRadarStoreV103.shared.accountID.length && [DyyinRadarStoreV103.shared.options[@"enabled"] boolValue] &&
        [DyyinRadarStoreV103.shared.options[@"alerts"] boolValue] &&
        [DyyinRadarNoticeAccount isEqual:DyyinRadarStoreV103.shared.accountID] &&
        [DyyinRadarNoticeAccount isEqual:DyyinAccountScopeCurrentID()];
}

static void DyyinRadarScheduleNotice(void) {
    if (DyyinRadarNoticeScheduled || !DyyinRadarDeferredNoticeEvents.count) return;
    if (!DyyinRadarNoticeEnabled()) { DyyinRadarClearPendingNotice(); return; }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    DyyinRadarNoticeScheduled = YES;

    NSUInteger generation = DyyinRadarNoticeGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != DyyinRadarNoticeGeneration) return;
        DyyinRadarNoticeScheduled = NO;
        if (!DyyinRadarNoticeEnabled()) { DyyinRadarClearPendingNotice(); return; }
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        if (!DyyinRadarActiveWindow()) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (generation == DyyinRadarNoticeGeneration) DyyinRadarScheduleNotice(); });
            return;
        }
        NSArray *events = [DyyinRadarDeferredNoticeEvents copy];
        [DyyinRadarDeferredNoticeEvents removeAllObjects];
        DyyinRadarShowNotice(events);
    });
}

@protocol DyyinRadarChatItemV103 <NSObject>
- (instancetype)initWithIdentifier:(NSString *)identifier;
@end

static NSDictionary *DyyinRadarChatPerson(id provider) {
    id context = DyyinRead(provider, @"context");
    id conversation = DyyinRead(context, @"conversation") ?: DyyinRead(context, @"con");
    if ([DyyinRead(conversation, @"isGroupChat") boolValue] || [DyyinRead(conversation, @"isGroup") boolValue]) return nil;
    NSDictionary *person = DyyinRadarProfile(DyyinRead(context, @"peerUser"));
    return [person[@"uid"] isEqual:DyyinCurrentAccountID()] ? nil : person;
}
void DyyinRadarAppendChatItem(id provider, NSMutableArray *items) {
    [DyyinRadarMonitorV103.shared synchronizeAccount];
    NSDictionary *person = DyyinRadarChatPerson(provider);
    NSString *uid = person[@"uid"], *account = DyyinRadarStoreV103.shared.accountID;
    if (!uid.length || !account.length) return;
    Class cls = NSClassFromString(@"IESIMChatSettingsItemSwitchViewModel");
    Method initializer = class_getInstanceMethod(cls, @selector(initWithIdentifier:));
    if (!initializer || method_getNumberOfArguments(initializer) != 3) return;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(initializer)];
    if (signature.methodReturnType[0] != '@' || [signature getArgumentTypeAtIndex:2][0] != '@') return;
    id toggle = [(id<DyyinRadarChatItemV103>)[cls alloc] initWithIdentifier:@"com.dyyin.radar-switch"];
    NSDictionary *target = [DyyinRadarStoreV103.shared target:uid];
    BOOL master = [DyyinRadarStoreV103.shared.options[@"enabled"] boolValue];
    DyyinWrite(toggle, @"title", @"对此人特别关注");
    DyyinWrite(toggle, @"describe", master ? @"前台检测可见数据变化，记录新发现的喜欢作品" : @"先在 抖音功能优化 → 特别关注开启总开关");
    DyyinWrite(toggle, @"isOn", @(master && target && ![target[@"paused"] boolValue]));
    __weak id weakProvider = provider, weakToggle = toggle;
    void (^changed)(BOOL) = ^(BOOL on) {
        [DyyinRadarMonitorV103.shared synchronizeAccount];
        if (![account isEqual:DyyinRadarStoreV103.shared.accountID] || ![uid isEqual:DyyinRadarChatPerson(weakProvider)[@"uid"]]) return;
        if (![DyyinRadarStoreV103.shared.options[@"enabled"] boolValue]) {
            DyyinWrite(weakToggle, @"isOn", @NO);
            DyyinToast(@"请先在 抖音功能优化 → 特别关注开启总开关"); return;
        }
        NSError *error = nil;
        if (on && ![DyyinRadarStoreV103.shared target:uid] && ![DyyinRadarStoreV103.shared addProfiles:@[person] error:&error]) {
            DyyinWrite(weakToggle, @"isOn", @NO); DyyinToast(error.localizedDescription ?: @"暂时无法添加此人"); return;
        }
        [DyyinRadarStoreV103.shared updateTarget:uid values:@{@"paused": @(!on)}];
        DyyinWrite(weakToggle, @"isOn", @(on));
        DyyinToast(on ? @"已开启对此人的特别关注" : @"已暂停对此人的特别关注");
    };
    if (toggle && DyyinWrite(toggle, @"manualSwitchChanged", changed)) [items addObject:toggle];
}
void DyyinInstallRadar(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallRadar(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinRadarDeferredNoticeEvents = [NSMutableArray array];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinRadarMonitorAlert object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *account = DyyinRadarStoreV103.shared.accountID;
            NSUInteger generation = DyyinRadarNoticeGeneration;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != DyyinRadarNoticeGeneration || ![account isEqual:DyyinRadarStoreV103.shared.accountID] || ![account isEqual:DyyinAccountScopeCurrentID()]) return;
                DyyinRadarNoticeAccount = account;
                if ([note.object isKindOfClass:NSArray.class]) [DyyinRadarDeferredNoticeEvents addObjectsFromArray:note.object];
                if (DyyinRadarDeferredNoticeEvents.count > 100) [DyyinRadarDeferredNoticeEvents removeObjectsInRange:NSMakeRange(0, DyyinRadarDeferredNoticeEvents.count - 100)];
                DyyinRadarScheduleNotice();
            });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ DyyinRadarScheduleNotice(); });
        }];
        for (NSString *name in @[DyyinAccountScopeChangedNotification, UIApplicationWillResignActiveNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                DyyinRadarClearPendingNotice();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinRadarStoreChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if (![DyyinRadarStoreV103.shared.options[@"enabled"] boolValue] || ![DyyinRadarStoreV103.shared.options[@"alerts"] boolValue]) DyyinRadarClearPendingNotice();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            [NSNotificationCenter.defaultCenter postNotificationName:DyyinRadarThemeChanged object:nil];
        }];
    });
    [DyyinRadarMonitorV103.shared start];
}
void DyyinResetEnhancementSettings(void) {
    [DyyinRadarMonitorV103.shared synchronizeAccount];
    for (NSString *key in @[@"enabled", @"alerts", @"interval", @"retentionDays", @"recordLimit"]) {
        NSDictionary *defaults = @{@"enabled": @NO, @"alerts": @YES, @"interval": @300, @"retentionDays": @7, @"recordLimit": @500};
        [DyyinRadarStoreV103.shared setOption:key value:defaults[key]];
    }
    DyyinRadarDismissNotice();
    DyyinResetLiveClockPosition();
}
