// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveLike.h"
#import "DyyinCore.h"
#import "DyyinLiveTools.h"
#import "DyyinLiveIdentity.h"
#import "DyyinLiveLikePolicy.h"
#import <QuartzCore/QuartzCore.h>

// 绑定当前直播间真实手势的原生调用；调用次数与上传回执分开。
// Swift 兼容路径只记录调用返回，不推断内部计数或服务器接受。
static NSString *const DyyinLikeChannel = @"liveLike";
static char DyyinLikeReceiptKey;

static bool DyyinLikeCanEmit(const DyyinLiveLikeProgress *p, bool nativeReplay, double now) {
    if (!nativeReplay) return DyyinLiveLikeCanEmit(p, now);
    return !p->failed && p->emitted < p->target && now >= p->nextAction;
}
static bool DyyinLikeRecordEmission(DyyinLiveLikeProgress *p, bool nativeReplay, double now) {
    if (!nativeReplay) return DyyinLiveLikeAccept(p, now);
    if (!DyyinLikeCanEmit(p, true, now)) return false;
    p->emitted++;
    double delay = DyyinLiveLikeInterval(p->interval);
    if (p->emitted % 20 == 0) delay = fmax(delay, DyyinLiveLikePause(p->pause));
    p->nextAction = now + delay;
    return true;
}
static bool DyyinLikeTimedOut(const DyyinLiveLikeProgress *p, bool nativeReplay, double now) {
    return !nativeReplay && DyyinLiveLikeTimedOut(p, now);
}
static bool DyyinLikeFinished(const DyyinLiveLikeProgress *p, bool nativeReplay) {
    return nativeReplay ? !p->failed && p->target > 0 && p->emitted == p->target : DyyinLiveLikeComplete(p);
}
static Class DyyinLikeSwiftStoreClass(void) {
    return NSClassFromString(@"IESLiveCommunitySwiftImpl.HTSLiveDiggStore") ?:
        NSClassFromString(@"_TtC25IESLiveCommunitySwiftImpl16HTSLiveDiggStore");
}
static BOOL DyyinLikeIsSwiftStore(id store) {
    Class cls = DyyinLikeSwiftStoreClass();
    return cls && [store isKindOfClass:cls];
}
typedef NS_ENUM(NSUInteger, DyyinLikeCallForm) {
    DyyinLikeCallCount, DyyinLikeCallShort, DyyinLikeCallPositionCount, DyyinLikeCallPositionShort, DyyinLikeCallPlain
};
static SEL DyyinLikeSelector(DyyinLikeCallForm form) {
    switch (form) {
        case DyyinLikeCallPlain: return NSSelectorFromString(@"diggClicked");
        case DyyinLikeCallCount: return NSSelectorFromString(@"diggClicked:touchPoint:gapTime:isCountDigg:");
        case DyyinLikeCallShort: return NSSelectorFromString(@"diggClicked:touchPoint:gapTime:");
        case DyyinLikeCallPositionCount: return NSSelectorFromString(@"diggClicked:touchPoint:gapTime:isCountDigg:normalizedPosition:");
        case DyyinLikeCallPositionShort: return NSSelectorFromString(@"diggClicked:touchPoint:gapTime:normalizedPosition:");
    }
    return NULL;
}
static SEL DyyinLikeCountSelector(BOOL normalized) {
    return DyyinLikeSelector(normalized ? DyyinLikeCallPositionCount : DyyinLikeCallCount);
}
static NSArray<NSString *> *DyyinLikeArguments(DyyinLikeCallForm form) {
    switch (form) {
        case DyyinLikeCallPlain: return @[];
        case DyyinLikeCallCount: return @[@"B", @"CGPoint", @"d", @"B"];
        case DyyinLikeCallShort: return @[@"B", @"CGPoint", @"d"];
        case DyyinLikeCallPositionCount: return @[@"B", @"CGPoint", @"d", @"B", @"@"];
        case DyyinLikeCallPositionShort: return @[@"B", @"CGPoint", @"d", @"@"];
    }
    return nil;
}
static const char *DyyinLikeType(const char *type) {
    while (type && *type && strchr("rnNoORV", *type)) type++;
    return type ?: "";
}
static BOOL DyyinLikeMatchesSignature(NSMethodSignature *s, const char *result, NSArray<NSString *> *arguments) {
    if (!s || strcmp(DyyinLikeType(s.methodReturnType), result) || s.numberOfArguments != arguments.count + 2) return NO;
    for (NSUInteger i = 0; i < arguments.count; i++) {
        const char *actual = DyyinLikeType([s getArgumentTypeAtIndex:i + 2]), *expected = arguments[i].UTF8String;
        if (!strcmp(expected, "B")) { if (strcmp(actual, "B") && strcmp(actual, "c")) return NO; }
        else if (!strcmp(expected, "@")) { if (actual[0] != '@') return NO; }
        else if (!strcmp(expected, "CGPoint")) { if (strcmp(actual, @encode(CGPoint))) return NO; }
        else if (strcmp(actual, expected)) return NO;
    }
    return YES;
}
static BOOL DyyinLikeSignature(Class cls, SEL selector, const char *result, NSArray<NSString *> *arguments) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    return method && DyyinLikeMatchesSignature([NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)], result, arguments);
}
static BOOL DyyinLikeCanCall(id object, SEL selector, const char *result, NSArray<NSString *> *arguments) {
    if (!object || !selector) return NO;
    if (DyyinLikeSignature(object_getClass(object), selector, result, arguments)) return YES;
    @try { return DyyinLikeMatchesSignature([object methodSignatureForSelector:selector], result, arguments); }
    @catch (__unused NSException *exception) { return NO; }
}

static BOOL DyyinLikeResolveCall(id store, DyyinLikeCallForm observed, DyyinLikeCallForm *selected) {

    if (DyyinLikeIsSwiftStore(store) || observed == DyyinLikeCallPlain) {
        if (!DyyinLikeCanCall(store, DyyinLikeSelector(observed), "v", DyyinLikeArguments(observed))) return NO;
        if (selected) *selected = observed;
        return YES;
    }
    DyyinLikeCallForm candidates[] = { observed, DyyinLikeCallPositionCount,
        DyyinLikeCallPositionShort, DyyinLikeCallCount, DyyinLikeCallShort };
    BOOL hasPosition = observed == DyyinLikeCallPositionCount || observed == DyyinLikeCallPositionShort;
    for (NSUInteger i=0; i<sizeof(candidates)/sizeof(candidates[0]); i++) {
        DyyinLikeCallForm form=candidates[i];
        if (!hasPosition && (form==DyyinLikeCallPositionCount || form==DyyinLikeCallPositionShort)) continue;
        if (!DyyinLikeCanCall(store,DyyinLikeSelector(form),"v",DyyinLikeArguments(form))) continue;
        if (selected) *selected=form;
        return YES;
    }
    return NO;
}
static BOOL DyyinLikeSend(id store, DyyinLikeCallForm form, BOOL start, CGPoint point, double gap, id position) {
    SEL selector=DyyinLikeSelector(form);
    if (!DyyinLikeCanCall(store,selector,"v",DyyinLikeArguments(form))) return NO;
    switch (form) {
        case DyyinLikeCallPlain:
            ((void (*)(id,SEL))objc_msgSend)(store,selector); break;
        case DyyinLikeCallCount:
            ((void (*)(id,SEL,BOOL,CGPoint,double,BOOL))objc_msgSend)(store,selector,start,point,gap,YES); break;
        case DyyinLikeCallShort:
            ((void (*)(id,SEL,BOOL,CGPoint,double))objc_msgSend)(store,selector,start,point,gap); break;
        case DyyinLikeCallPositionCount:
            ((void (*)(id,SEL,BOOL,CGPoint,double,BOOL,id))objc_msgSend)(store,selector,start,point,gap,YES,position); break;
        case DyyinLikeCallPositionShort:
            ((void (*)(id,SEL,BOOL,CGPoint,double,id))objc_msgSend)(store,selector,start,point,gap,position); break;
    }
    return YES;
}
static id DyyinLikeObject(id object, NSString *key) {
    id value = DyyinLikeIsSwiftStore(object) ? nil : DyyinRead(object, key); if (value) return value;
    SEL selector = NSSelectorFromString(key);
    if (!DyyinLikeCanCall(object, selector, "@", @[])) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return nil; }
}
static NSString *DyyinLikeDirectRoomID(id object) {
    for (NSString *key in @[@"roomID", @"roomIdStr", @"roomId"]) {
        NSString *identifier = DyyinIdentifier(DyyinLikeObject(object, key));
        if (identifier.length && ![identifier isEqualToString:@"0"]) return identifier;
    }
    return nil;
}
static NSString *DyyinLikeRoomID(id object) {
    return DyyinLikeDirectRoomID(object) ?: DyyinLikeDirectRoomID(DyyinLikeObject(object, @"roomModel"));
}
static BOOL DyyinLikeIdentityBlockedForObject(id object) {
    NSString *room = DyyinLikeRoomID(object) ?: DyyinLikeRoomID(DyyinLikeObject(object, @"room")) ?:
        DyyinLikeRoomID(DyyinLikeObject(object, @"roomService"));
    if (room.length) {
        if (!DyyinLiveIdentityHasRoom(room)) return NO;
        BOOL blocked = DyyinLiveIdentityGuestForRoom(room) ||
            DyyinLiveIdentityBlocksAutomationForRoom(room);
        if (blocked) DyyinLiveToolsGuardAuthenticatedAction(@"点赞");
        return blocked;
    }

    return DyyinLiveToolsGuardAuthenticatedAction(@"点赞");
}
static NSString *DyyinLikeContextRoom(id fragment, id store, UIViewController *host) {
    NSArray<NSString *> * __attribute__((objc_precise_lifetime)) rooms = @[
        DyyinLikeRoomID(DyyinLikeObject(fragment, @"room")) ?: @"",
        DyyinLikeRoomID(DyyinLikeObject(fragment, @"roomService")) ?: @"",
        DyyinLikeRoomID(DyyinLikeObject(fragment, @"roomModel")) ?: @"",
        DyyinLikeRoomID(DyyinLikeObject(store, @"roomModel")) ?: @"",
        DyyinLikeRoomID(DyyinLikeObject(host, @"roomModel")) ?: @"",
        DyyinLikeRoomID(DyyinLikeObject(DyyinLikeObject(host, @"roomConfig"), @"roomModel")) ?: @""];
    const char *candidates[6];
    for (NSUInteger i = 0; i < sizeof(candidates) / sizeof(candidates[0]); i++) candidates[i] = rooms[i].UTF8String;
    const char *room = DyyinLiveLikeResolveRoom(candidates, sizeof(candidates) / sizeof(candidates[0]));
    return room ? [NSString stringWithUTF8String:room] : nil;
}
static UIViewController *DyyinLikeHost(UIView *view) {
    Class audience = NSClassFromString(@"IESLiveAudienceViewController");
    for (UIResponder *r = view; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        UIViewController *c = (UIViewController *)r;
        for (NSUInteger i = 0; c && i < 20; i++, c = c.parentViewController)
            if ([c isKindOfClass:audience]) return c;
    }
    return nil;
}
static BOOL DyyinLikeVisible(UIView *view) {
    if (!view.window || view.window != DyyinActiveWindow()) return NO;
    for (UIView *v = view; v; v = v.superview) if (v.hidden || v.alpha < .01) return NO;
    return YES;
}

@interface DyyinLikeRunV103 : NSObject {
@public DyyinLiveLikeProgress progress;
}
@property(nonatomic, weak) id store;
@property(nonatomic, weak) id fragment;
@property(nonatomic, weak) UIViewController *host;
@property(nonatomic, weak) UIView *surface;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic, copy) NSString *accountID;
@property(nonatomic) CGPoint point;
@property(nonatomic) BOOL normalized;
@property(nonatomic) DyyinLikeCallForm form;
@property(nonatomic, strong) id normalizedPosition;
@property(nonatomic) NSUInteger misses;
@property(nonatomic) BOOL nativeReplay;
@property(nonatomic) BOOL start;
@property(nonatomic) double nativeGap;
@end
@implementation DyyinLikeRunV103
@end

@interface DyyinLikeCaptureV103 : NSObject
@property(nonatomic, strong) id store;
@property(nonatomic, strong) id fragment;
@property(nonatomic) CGPoint point;
@property(nonatomic) BOOL counting;
@property(nonatomic) BOOL generated;
@property(nonatomic) BOOL accepted;
@property(nonatomic) BOOL nativeReplay;
@property(nonatomic) BOOL start;
@property(nonatomic) BOOL reactionObserved;
@property(nonatomic) BOOL sawCountingCall;
@property(nonatomic) BOOL sawNonCountingCall;
@property(nonatomic) double nativeGap;
@property(nonatomic) NSUInteger callDepth;
@property(nonatomic) BOOL nativeCountReadable;
@property(nonatomic) long long nativeCountBefore;
@property(nonatomic) BOOL normalized;
@property(nonatomic) DyyinLikeCallForm form;
@property(nonatomic, strong) id normalizedPosition;
@end
@implementation DyyinLikeCaptureV103
@end
// 仅在主线程使用，对应同步的原生调用栈。
static DyyinLikeCaptureV103 *DyyinLikeCurrentCapture;
static _Thread_local NSUInteger DyyinLikeOwnedCallDepth;
static IMP DyyinLikeOriginalPreference;
static BOOL DyyinLikeReceiptReady;
static void DyyinLikeRefreshEffects(void);

static BOOL DyyinLikeHelperPreference(id preferences, SEL cmd, NSString *key) {
    if (DyyinLikeOwnedCallDepth && NSThread.isMainThread &&
        preferences == NSUserDefaults.standardUserDefaults && [key isEqualToString:@"XUUZAutoLike"]) return NO;
    return ((BOOL (*)(id, SEL, id))DyyinLikeOriginalPreference)(preferences, cmd, key);
}

@interface DyyinLikeReceiptV103 : NSObject
@property(nonatomic) unsigned credit;
@property(nonatomic) BOOL handled;
@end
@implementation DyyinLikeReceiptV103
@end

@interface DyyinLikeCoordinatorV103 : NSObject
@property(atomic, strong) DyyinLikeRunV103 *run;
@property(nonatomic, strong) NSTimer *timer;
+ (instancetype)shared;
- (void)stop:(NSString *)message;
- (void)start:(DyyinLikeCaptureV103 *)capture gesture:(UITapGestureRecognizer *)gesture;
- (void)tick;
- (void)showProgress;
- (void)received:(DyyinLikeReceiptV103 *)receipt run:(DyyinLikeRunV103 *)run success:(BOOL)success;
@end

@implementation DyyinLikeCoordinatorV103
+ (instancetype)shared {
    static DyyinLikeCoordinatorV103 *value; static dispatch_once_t once;
    dispatch_once(&once, ^{ value = [self new]; }); return value;
}
- (BOOL)valid:(DyyinLikeRunV103 *)run {
    return run && run.store && DyyinBool(@"liveLike.enabled") && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        DyyinLikeVisible(run.surface) && DyyinLikeVisible(run.host.viewIfLoaded) && !run.host.isBeingDismissed &&
        !run.host.isMovingFromParentViewController && !run.host.presentedViewController &&
        [DyyinLikeContextRoom(run.fragment, run.store, run.host) isEqualToString:run.roomID] &&
        DyyinLiveLikeSameAccount(run.accountID.UTF8String, DyyinCurrentAccountID().UTF8String);
}
- (void)stop:(NSString *)message {
    BOOL hadRun = self.run != nil;
    self.run = nil; [self.timer invalidate]; self.timer = nil;
    DyyinLikeRefreshEffects();
    DyyinDismissToast(DyyinLikeChannel);
    if (hadRun && message.length) DyyinShowToast(DyyinLikeChannel, message, NO, NO);
}
- (void)start:(DyyinLikeCaptureV103 *)capture gesture:(UITapGestureRecognizer *)gesture {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"点赞")) return;
    if (self.run) return;
    if (!capture.accepted || !capture.store) {
        DyyinShowToast(DyyinLikeChannel, @"本次未能开始自动点赞，请稍后重试", NO, NO); return;
    }
    UIViewController *host = DyyinLikeHost(gesture.view);
    NSString *room = DyyinLikeContextRoom(capture.fragment, capture.store, host);
    NSString *account = DyyinCurrentAccountID() ?: @"";
    if (!host || !room.length) {
        DyyinShowToast(DyyinLikeChannel, @"尚未取得当前直播间信息\n请重新进入直播后重试", NO, NO); return;
    }
    if (!capture.nativeReplay && !DyyinLikeReceiptReady) {
        DyyinShowToast(DyyinLikeChannel, @"当前版本的点赞回执接口暂不可用", NO, NO); return;
    }
    DyyinLikeCallForm form;
    if (!DyyinLikeResolveCall(capture.store, capture.form, &form)) {
        DyyinShowToast(DyyinLikeChannel, @"当前版本的点赞接口暂不可用", NO, NO); return;
    }
    DyyinLikeRunV103 *run = [DyyinLikeRunV103 new];
    run.store = capture.store; run.fragment = capture.fragment; run.host = host;
    run.surface = gesture.view; run.roomID = room; run.accountID = account; run.point = capture.point;
    run.form = form; run.normalized = capture.normalized; run.normalizedPosition = capture.normalizedPosition;
    run.nativeReplay = capture.nativeReplay; run.start = capture.start; run.nativeGap = capture.nativeGap;
    run->progress.target = DyyinLiveLikeTarget(DyyinNumber(@"liveLike.target"));
    run->progress.interval = DyyinLiveLikeInterval(DyyinNumber(@"liveLike.interval"));
    run->progress.pause = DyyinLiveLikePause(DyyinNumber(@"liveLike.pause"));

    run->progress.nextAction = CACurrentMediaTime() + (run.nativeReplay ? run->progress.interval :
        DyyinLiveLikeInitialDelay(run->progress.interval, capture.nativeGap));
    if (![self valid:run]) {
        DyyinShowToast(DyyinLikeChannel, @"请在直播画面双击开始\n如有弹出面板，请先收起", NO, NO); return;
    }
    self.run = run;
    DyyinLikeRefreshEffects();
    __weak typeof(self) weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:.1 repeats:YES block:^(__unused NSTimer *timer) { [weakSelf tick]; }];
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    [self showProgress];
}
- (void)showProgress {
    DyyinLikeRunV103 *run = self.run; if (!run) return;
    NSString *format = @"自动点赞中 %u/%u";
    DyyinShowToast(DyyinLikeChannel, [NSString stringWithFormat:format, run->progress.emitted, run->progress.target], YES, NO);
}
- (void)tick {
    if (DyyinLikeCurrentCapture) return;
    DyyinLikeRunV103 *run = self.run; if (!run) return;
    if (![self valid:run]) { [self stop:nil]; return; }
    double now = CACurrentMediaTime();
    if (DyyinLikeTimedOut(&run->progress, run.nativeReplay, now)) { [self stop:@"点赞提交暂未完成，已停止本轮"]; return; }
    if (!DyyinLikeCanEmit(&run->progress, run.nativeReplay, now)) return;
    DyyinLikeCaptureV103 *capture = [DyyinLikeCaptureV103 new]; capture.generated = YES;
    DyyinLikeCaptureV103 *previous = DyyinLikeCurrentCapture; DyyinLikeCurrentCapture = capture;
    DyyinLikeOwnedCallDepth++;
    @try {
        if (!DyyinLikeSend(run.store, run.form, run.start, run.point,
            run.nativeReplay ? run.nativeGap : DyyinLiveLikeNativeGap(run->progress.interval), run.normalizedPosition))
            [self stop:@"当前直播点赞接口已变化，已停止本轮"];
    } @catch (__unused NSException *exception) {
        [self stop:@"当前直播点赞暂不可用，已停止本轮"];
    } @finally { DyyinLikeOwnedCallDepth--; DyyinLikeCurrentCapture = previous; }
    if (self.run != run) return;
    if (!capture.accepted) {
        run->progress.nextAction = now + run->progress.interval;
        if (++run.misses >= 3) [self stop:@"当前直播未响应点赞，已停止本轮"];
        return;
    }
    run.misses = 0;
    if (run.nativeReplay && DyyinLikeFinished(&run->progress, YES)) {
        [self stop:[NSString stringWithFormat:@"本轮已完成 %u 次点赞操作\n实际计数以直播间显示为准", run->progress.emitted]];
        return;
    }
    [self showProgress];
}
- (void)received:(DyyinLikeReceiptV103 *)receipt run:(DyyinLikeRunV103 *)run success:(BOOL)success {
    if (self.run != run || run.nativeReplay || receipt.handled || !receipt.credit) return;
    receipt.handled = YES;
    if (![self valid:run]) { [self stop:nil]; return; }
    if (!DyyinLiveLikeConfirm(&run->progress, receipt.credit, success, CACurrentMediaTime())) {
        if (!success) [self stop:@"点赞提交未成功，已停止本轮"];
        return;
    }
    if (DyyinLiveLikeComplete(&run->progress)) {
        [self stop:nil];
    } else [self showProgress];
}
@end

static NSHashTable *DyyinLikeEffectViews;
static NSMapTable *DyyinLikeHiddenViews;
static IMP DyyinLikeOriginalIconImage;
static IMP DyyinLikeOriginalEffectMount[4], DyyinLikeOriginalEffectLayout[4], DyyinLikeOriginalEffectHidden[4];
static IMP DyyinLikeOriginalTouchEffect[2];
static BOOL DyyinLikeShouldHideEffects(void) {
    return NSThread.isMainThread && DyyinBool(@"liveLike.hideEffects");
}
static void DyyinLikeTrackEffect(UIView *view) {
    if (!DyyinLikeEffectViews) DyyinLikeEffectViews = [NSHashTable weakObjectsHashTable];
    if (!DyyinLikeHiddenViews) DyyinLikeHiddenViews = [NSMapTable weakToStrongObjectsMapTable];
    [DyyinLikeEffectViews addObject:view];
}
static NSUInteger DyyinLikeEffectFamily(id view) {
    Class split = NSClassFromString(@"IESLiveDiggSpiltAnimationView");
    if (split && [view isKindOfClass:split]) return 1;
    Class own = NSClassFromString(@"IESLiveDiggOwnAnimationView");
    if (own && [view isKindOfClass:own]) return 2;
    Class count = NSClassFromString(@"IESLiveDiggOwnCountView");
    return count && [view isKindOfClass:count] ? 3 : 0;
}
static void DyyinLikeSetEffectHidden(UIView *view, BOOL hidden, NSUInteger family) {
    IMP original = DyyinLikeOriginalEffectHidden[family];
    if (original) ((void (*)(id, SEL, BOOL))original)(view, @selector(setHidden:), hidden);
    else view.hidden = hidden;
}
static void DyyinLikeUpdateEffect(id view) {
    if (!NSThread.isMainThread || ![view isKindOfClass:UIView.class]) return;
    DyyinLikeTrackEffect(view);
    NSNumber *original = [DyyinLikeHiddenViews objectForKey:view];
    if (DyyinLikeShouldHideEffects()) {
        if (!original) [DyyinLikeHiddenViews setObject:@([view isHidden]) forKey:view];
        DyyinLikeSetEffectHidden(view, YES, DyyinLikeEffectFamily(view));
    } else if (original) {
        [DyyinLikeHiddenViews removeObjectForKey:view];
        DyyinLikeSetEffectHidden(view, original.boolValue, DyyinLikeEffectFamily(view));
    }
}
static void DyyinLikeRefreshEffects(void) {
    if (!NSThread.isMainThread) return;
    for (UIView *view in DyyinLikeEffectViews.allObjects) DyyinLikeUpdateEffect(view);
}
static void DyyinLikeIconImage(id view, SEL cmd, id image) {
    ((void (*)(id, SEL, id))DyyinLikeOriginalIconImage)(view, cmd, image);
    DyyinLikeUpdateEffect(view);
}
static void DyyinLikeEffectHiddenCall(id view, SEL cmd, BOOL hidden, NSUInteger family) {
    if (NSThread.isMainThread) {
        DyyinLikeTrackEffect(view);

        if (DyyinLikeShouldHideEffects()) { [DyyinLikeHiddenViews setObject:@(hidden) forKey:view]; hidden = YES; }
        else [DyyinLikeHiddenViews removeObjectForKey:view];
    }
    ((void (*)(id, SEL, BOOL))DyyinLikeOriginalEffectHidden[family])(view, cmd, hidden);
}
static void DyyinLikeTouchEffectCall(id fragment, SEL cmd, CGPoint point, BOOL combo, NSUInteger family) {
    ((void (*)(id, SEL, CGPoint, BOOL))DyyinLikeOriginalTouchEffect[family])(fragment, cmd, point, combo);
    DyyinLikeRefreshEffects();
}
#define DYYIN_LIKE_EFFECT_WRAPPERS(N) \
static void DyyinLikeEffectMount##N(id view, SEL cmd) { \
    ((void (*)(id, SEL))DyyinLikeOriginalEffectMount[N])(view, cmd); DyyinLikeUpdateEffect(view); \
} \
static void DyyinLikeEffectLayout##N(id view, SEL cmd) { \
    ((void (*)(id, SEL))DyyinLikeOriginalEffectLayout[N])(view, cmd); DyyinLikeUpdateEffect(view); \
} \
static void DyyinLikeEffectHidden##N(id view, SEL cmd, BOOL hidden) { DyyinLikeEffectHiddenCall(view, cmd, hidden, N); }
DYYIN_LIKE_EFFECT_WRAPPERS(0)
DYYIN_LIKE_EFFECT_WRAPPERS(1)
DYYIN_LIKE_EFFECT_WRAPPERS(2)
DYYIN_LIKE_EFFECT_WRAPPERS(3)
#undef DYYIN_LIKE_EFFECT_WRAPPERS
static void DyyinLikeTouchEffect0(id fragment, SEL cmd, CGPoint point, BOOL combo) { DyyinLikeTouchEffectCall(fragment, cmd, point, combo, 0); }
static void DyyinLikeTouchEffect1(id fragment, SEL cmd, CGPoint point, BOOL combo) { DyyinLikeTouchEffectCall(fragment, cmd, point, combo, 1); }
static IMP DyyinLikeOriginalGesture, DyyinLikeOriginalPost;
static IMP DyyinLikeOriginalCount[2], DyyinLikeOriginalClick[2], DyyinLikeOriginalReaction[2], DyyinLikeOriginalPlain[2];
static IMP DyyinLikeOriginalPositionCount[2], DyyinLikeOriginalPositionClick[2];
static IMP DyyinLikeOriginalUnmount[2], DyyinLikeOriginalDisappear[2];
static IMP DyyinLikeOriginalSetRoom[2];
static IMP DyyinLikeOriginalAudienceDisappear, DyyinLikeOriginalAudienceResign, DyyinLikeOriginalAudienceLeave;
static BOOL DyyinLikeReady;

static void DyyinLikeGesture(id service, SEL cmd, id argument) {
    if (!NSThread.isMainThread || !DyyinBool(@"liveLike.enabled") || DyyinLikeCurrentCapture ||
        ![argument isKindOfClass:UITapGestureRecognizer.class]) {
        ((void (*)(id, SEL, id))DyyinLikeOriginalGesture)(service, cmd, argument); return;
    }
    UITapGestureRecognizer *gesture = argument;
    if (gesture.numberOfTapsRequired != 2 || gesture.state != UIGestureRecognizerStateRecognized || !DyyinLikeHost(gesture.view)) {
        ((void (*)(id, SEL, id))DyyinLikeOriginalGesture)(service, cmd, argument); return;
    }
    if (DyyinLiveToolsGuardAuthenticatedAction(@"点赞")) return;
    if (!DyyinLikeReady) {
        ((void (*)(id, SEL, id))DyyinLikeOriginalGesture)(service, cmd, argument);
        DyyinShowToast(DyyinLikeChannel, @"当前版本暂不支持直播自动点赞", NO, NO); return;
    }
    DyyinLikeCoordinatorV103 *coordinator = DyyinLikeCoordinatorV103.shared;
    BOOL stopping = coordinator.run != nil;
    if (stopping) [coordinator stop:@"已停止自动点赞"];
    DyyinLikeCaptureV103 *capture = [DyyinLikeCaptureV103 new], *previous = DyyinLikeCurrentCapture;
    DyyinLikeCurrentCapture = capture;
    DyyinLikeOwnedCallDepth++;
    @try { ((void (*)(id, SEL, id))DyyinLikeOriginalGesture)(service, cmd, argument); }
    @finally { DyyinLikeOwnedCallDepth--; DyyinLikeCurrentCapture = previous; }
    if (!stopping) [coordinator start:capture gesture:gesture];
}

static BOOL DyyinLikeNativeCount(id store, long long *count) {
    if (!store || !count) return NO;
    SEL selector = NSSelectorFromString(@"diggCount");
    @try {
        if (DyyinLikeCanCall(store,selector,"q",@[])) {
            *count=((long long (*)(id,SEL))objc_msgSend)(store,selector); return *count>=0;
        }
        if (DyyinLikeIsSwiftStore(store)) return NO;

        Class cls=object_getClass(store);
        for (NSString *name in @[@"_diggCount",@"diggCount"]) {
            Ivar ivar=class_getInstanceVariable(cls,name.UTF8String);
            if (!ivar || strcmp(DyyinLikeType(ivar_getTypeEncoding(ivar)),"q")) continue;
            ptrdiff_t offset=ivar_getOffset(ivar);
            size_t size=class_getInstanceSize(cls);
            if (offset<0 || size<sizeof(*count) || (size_t)offset>size-sizeof(*count)) continue;
            memcpy(count,(const unsigned char *)(__bridge const void *)store+offset,sizeof(*count));
            return *count>=0;
        }
    } @catch (__unused NSException *exception) {}
    return NO;
}
static void DyyinLikeCaptureAccept(DyyinLikeCaptureV103 *capture) {
    if (!capture || capture.accepted) return;
    if (!capture.generated) { capture.accepted = YES; return; }
    DyyinLikeRunV103 *run = DyyinLikeCoordinatorV103.shared.run;
    if (run && run.store == capture.store && run.nativeReplay == capture.nativeReplay &&
        (!capture.fragment || !run.fragment || run.fragment == capture.fragment))
        capture.accepted = DyyinLikeRecordEmission(&run->progress, run.nativeReplay, CACurrentMediaTime());
}
static void DyyinLikeCountCall(id store, SEL cmd, BOOL start, CGPoint point, double gap, BOOL count,
                              id position, IMP original, DyyinLikeCallForm form) {
    DyyinLikeCaptureV103 *capture = NSThread.isMainThread ? DyyinLikeCurrentCapture : nil;
    if (DyyinLikeIdentityBlockedForObject(store)) return;
    BOOL previousCounting = capture.counting, outer = capture && capture.callDepth == 0;
    DyyinLikeCaptureV103 *savedCapture = capture;
    BOOL suppressCapture = outer && (capture.accepted || !count);
    if (suppressCapture) { DyyinLikeCurrentCapture=nil; capture=nil; outer=NO; }
    long long before = 0;
    if (capture) {
        capture.callDepth++; capture.counting = count;
        if (outer) {
            capture.store = store; capture.point = point; capture.nativeGap = gap; capture.form = form;
            capture.start = start; capture.nativeReplay = DyyinLikeIsSwiftStore(store);
            capture.reactionObserved = NO; capture.sawCountingCall = NO; capture.sawNonCountingCall = NO;
            capture.normalized = form == DyyinLikeCallPositionCount || form == DyyinLikeCallPositionShort;
            capture.normalizedPosition = capture.normalized ? position : nil;
            capture.fragment = DyyinLikeObject(store, @"reaction");
            capture.nativeCountReadable = DyyinLikeNativeCount(store, &before);
            capture.nativeCountBefore = before;
        }

        if (!outer && (store != capture.store || !previousCounting)) capture.counting = NO;
        if (store == capture.store && (outer || previousCounting) &&
            (form == DyyinLikeCallCount || form == DyyinLikeCallPositionCount)) {
            if (count) capture.sawCountingCall = YES; else capture.sawNonCountingCall = YES;
        }
    }
    BOOL returned = NO;
    @try {
        switch (form) {
            case DyyinLikeCallPlain: ((void (*)(id, SEL))original)(store, cmd); break;
            case DyyinLikeCallShort: ((void (*)(id, SEL, BOOL, CGPoint, double))original)(store, cmd, start, point, gap); break;
            case DyyinLikeCallCount: ((void (*)(id, SEL, BOOL, CGPoint, double, BOOL))original)(store, cmd, start, point, gap, count); break;
            case DyyinLikeCallPositionShort: ((void (*)(id, SEL, BOOL, CGPoint, double, id))original)(store, cmd, start, point, gap, position); break;
            case DyyinLikeCallPositionCount: ((void (*)(id, SEL, BOOL, CGPoint, double, BOOL, id))original)(store, cmd, start, point, gap, count, position); break;
        }
        returned = YES;
    } @finally {
        capture.counting = previousCounting; if (capture) capture.callDepth--;

        if (outer && count && returned) {
            long long after = 0;
            BOOL eligible = capture.sawCountingCall || !capture.sawNonCountingCall;
            if (capture.nativeCountReadable) {
                if (DyyinLikeNativeCount(store, &after) && after > before) DyyinLikeCaptureAccept(capture);
            } else if (eligible && (capture.nativeReplay || capture.reactionObserved)) {

                DyyinLikeCaptureAccept(capture);
            }
        }
        if (suppressCapture) DyyinLikeCurrentCapture=savedCapture;
    }
}
static void DyyinLikeReactionCall(id fragment, SEL cmd, CGPoint point, IMP original) {
    DyyinLikeCaptureV103 *capture = NSThread.isMainThread ? DyyinLikeCurrentCapture : nil;
    if (DyyinLikeIdentityBlockedForObject(fragment)) return;
    if (capture.callDepth && capture.counting && !capture.accepted) {
        capture.fragment = fragment;
        capture.reactionObserved = YES;
    }
    ((void (*)(id, SEL, CGPoint))original)(fragment, cmd, point);
}
static void DyyinLikeFragmentLeaving(id fragment) {
    if (!NSThread.isMainThread) return;
    if (DyyinLikeCoordinatorV103.shared.run.fragment == fragment) [DyyinLikeCoordinatorV103.shared stop:nil];
}
static void DyyinLikeFragmentSetRoom(id fragment, id room) {
    if (!NSThread.isMainThread) return;
    DyyinLikeRunV103 *run = DyyinLikeCoordinatorV103.shared.run;
    if (run.fragment == fragment && ![DyyinLikeRoomID(room) isEqualToString:run.roomID])
        [DyyinLikeCoordinatorV103.shared stop:nil];
}
#define DYYIN_LIKE_VARIANT(N) \
static void DyyinLikePlain##N(id s, SEL c) { DyyinLikeCountCall(s,c,NO,CGPointZero,0,YES,nil,DyyinLikeOriginalPlain[N],DyyinLikeCallPlain); } \
static void DyyinLikeCount##N(id s, SEL c, BOOL b, CGPoint p, double d, BOOL count) { DyyinLikeCountCall(s,c,b,p,d,count,nil,DyyinLikeOriginalCount[N],DyyinLikeCallCount); } \
static void DyyinLikeClick##N(id s, SEL c, BOOL b, CGPoint p, double d) { DyyinLikeCountCall(s,c,b,p,d,YES,nil,DyyinLikeOriginalClick[N],DyyinLikeCallShort); } \
static void DyyinLikePositionCount##N(id s, SEL c, BOOL b, CGPoint p, double d, BOOL count, id position) { DyyinLikeCountCall(s,c,b,p,d,count,position,DyyinLikeOriginalPositionCount[N],DyyinLikeCallPositionCount); } \
static void DyyinLikePositionClick##N(id s, SEL c, BOOL b, CGPoint p, double d, id position) { DyyinLikeCountCall(s,c,b,p,d,YES,position,DyyinLikeOriginalPositionClick[N],DyyinLikeCallPositionShort); } \
static void DyyinLikeReaction##N(id s, SEL c, CGPoint p) { DyyinLikeReactionCall(s,c,p,DyyinLikeOriginalReaction[N]); } \
static void DyyinLikeUnmount##N(id s, SEL c) { DyyinLikeFragmentLeaving(s); ((void (*)(id,SEL))DyyinLikeOriginalUnmount[N])(s,c); } \
static void DyyinLikeDisappear##N(id s, SEL c) { DyyinLikeFragmentLeaving(s); ((void (*)(id,SEL))DyyinLikeOriginalDisappear[N])(s,c); } \
static void DyyinLikeSetRoom##N(id s, SEL c, id r, id context, id track) { DyyinLikeFragmentSetRoom(s,r); ((void (*)(id,SEL,id,id,id))DyyinLikeOriginalSetRoom[N])(s,c,r,context,track); }
DYYIN_LIKE_VARIANT(0)
DYYIN_LIKE_VARIANT(1)
#undef DYYIN_LIKE_VARIANT

// HTSLiveApiRequest.callback 收到 (解析后的模型, NSError)。包装前先校验
// block 的 ABI；保留原始回调与请求数据。
typedef struct { void *isa; int flags, reserved; void *invoke; void *descriptor; } DyyinLikeBlockLayout;
static BOOL DyyinLikeCallbackCompatible(id callback) {
    if (!callback || ![callback isKindOfClass:NSClassFromString(@"NSBlock")]) return NO;
    const DyyinLikeBlockLayout *block = (__bridge const void *)callback;
    if (!(block->flags & (1 << 30)) || !block->descriptor) return NO;
    const uint8_t *descriptor = block->descriptor;
    descriptor += sizeof(unsigned long) * 2;
    if (block->flags & (1 << 25)) descriptor += sizeof(void *) * 2;
    const char *types = *(const char *const *)descriptor;
    if (!types) return NO;
    NSMethodSignature *s = [NSMethodSignature signatureWithObjCTypes:types];
    return !strcmp(s.methodReturnType, "v") && s.numberOfArguments == 3 &&
        [s getArgumentTypeAtIndex:1][0] == '@' && [s getArgumentTypeAtIndex:2][0] == '@';
}
static void DyyinLikeOnMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block(); else dispatch_async(dispatch_get_main_queue(), block);
}

static IMP DyyinLikeOriginalFakeDigg, DyyinLikeOriginalFakeLikeMessage;
static void DyyinLikeFakeDigg(id store, SEL cmd) {
    if (DyyinLikeIdentityBlockedForObject(store)) return;
    ((void (*)(id, SEL))DyyinLikeOriginalFakeDigg)(store, cmd);
}
static void DyyinLikeFakeLikeMessage(id store, SEL cmd) {
    if (DyyinLikeIdentityBlockedForObject(store)) return;
    ((void (*)(id, SEL))DyyinLikeOriginalFakeLikeMessage)(store, cmd);
}
static char DyyinLikeRejectedRequestKey;
static void DyyinLikeRejectGuestRequest(__unused id api, id request) {
    if (!request) return;
    @synchronized (request) {
        if (objc_getAssociatedObject(request, &DyyinLikeRejectedRequestKey)) return;
        objc_setAssociatedObject(request, &DyyinLikeRejectedRequestKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSError *error = [NSError errorWithDomain:@"dyyin.LiveIdentity" code:1
                                    userInfo:@{NSLocalizedDescriptionKey:@"游客身份不可点赞"}];

    id callback = DyyinRead(request, @"responseCallback") ?: DyyinRead(request, @"callback");
    if (!DyyinLikeCallbackCompatible(callback)) return;
    void (^finished)(id, id) = [callback copy];
    dispatch_async(dispatch_get_main_queue(), ^{ finished(nil, error); });
}
static id DyyinLikePost(id api, SEL cmd, id request) {
    NSString *path = DyyinRead(request, @"path");
    if ([path isKindOfClass:NSString.class] &&
        ([path isEqual:@"/room/like/"] || [path isEqual:@"/room/digg/"])) {
        NSDictionary *parameters = DyyinRead(request, @"parameters");
        NSString *room = [parameters isKindOfClass:NSDictionary.class] ? DyyinIdentifier(parameters[@"room_id"]) : nil;
        @synchronized (request) {
            if (objc_getAssociatedObject(request, &DyyinLikeRejectedRequestKey)) return nil;
        }

        if (room.length && DyyinLiveIdentityHasRoom(room)) {
            BOOL blocked = DyyinLiveIdentityGuestForRoom(room);

            blocked |= DyyinLiveIdentityBlocksAutomationForRoom(room);
            if (blocked) { DyyinLikeRejectGuestRequest(api, request); return nil; }
        }
    }
    if (!DyyinBool(@"liveLike.enabled")) return ((id (*)(id, SEL, id))DyyinLikeOriginalPost)(api, cmd, request);
    DyyinLikeRunV103 *run = DyyinLikeCoordinatorV103.shared.run;
    if (!run || run.nativeReplay) return ((id (*)(id, SEL, id))DyyinLikeOriginalPost)(api, cmd, request);
    if (run && !objc_getAssociatedObject(request, &DyyinLikeReceiptKey) && [path isKindOfClass:NSString.class] &&
        ([path isEqual:@"/room/like/"] || [path isEqual:@"/room/digg/"])) {
        NSDictionary *parameters = DyyinRead(request, @"parameters");
        NSString *room = [parameters isKindOfClass:NSDictionary.class] ? DyyinIdentifier(parameters[@"room_id"]) : nil;
        id count = [parameters isKindOfClass:NSDictionary.class] ? parameters[@"count"] : nil;
        id callback = DyyinRead(request, @"callback");
        if ([room isEqual:run.roomID] && [count respondsToSelector:@selector(longLongValue)] &&
            [count longLongValue] > 0 && DyyinLikeCallbackCompatible(callback)) {
            unsigned batch = (unsigned)MIN([count longLongValue], DyyinLiveLikeMaximumTarget);
            DyyinLikeReceiptV103 *receipt = [DyyinLikeReceiptV103 new];
            void (^original)(id, id) = [callback copy];
            void (^wrapped)(id, id) = ^(id model, id error) {
                @try { original(model, error); }
                @finally {
                    BOOL success = model != nil && error == nil;
                    DyyinLikeOnMain(^{ [DyyinLikeCoordinatorV103.shared received:receipt run:run success:success]; });
                }
            };
            if (DyyinWrite(request, @"callback", [wrapped copy])) {
                objc_setAssociatedObject(request, &DyyinLikeReceiptKey, receipt, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                DyyinLikeOnMain(^{
                    if (DyyinLikeCoordinatorV103.shared.run == run)
                        receipt.credit = DyyinLiveLikeAssign(&run->progress, batch);
                });
            }
        }
    }
    return ((id (*)(id, SEL, id))DyyinLikeOriginalPost)(api, cmd, request);
}
static void DyyinLikeAudienceLeaving(id host) {
    if (NSThread.isMainThread && DyyinLikeCoordinatorV103.shared.run.host == host) [DyyinLikeCoordinatorV103.shared stop:nil];
}
static void DyyinLikeAudienceDisappear(id host, SEL cmd, BOOL animated) {
    DyyinLikeAudienceLeaving(host);
    ((void (*)(id, SEL, BOOL))DyyinLikeOriginalAudienceDisappear)(host, cmd, animated);
}
static void DyyinLikeAudienceResign(id host, SEL cmd, id room) {
    DyyinLikeAudienceLeaving(host);
    ((void (*)(id, SEL, id))DyyinLikeOriginalAudienceResign)(host, cmd, room);
}
static void DyyinLikeAudienceLeave(id host, SEL cmd) {
    DyyinLikeAudienceLeaving(host);
    ((void (*)(id, SEL))DyyinLikeOriginalAudienceLeave)(host, cmd);
}
static void DyyinLikeInstall(NSString *name, NSString *selector, const char *result, NSArray *arguments, IMP replacement, IMP *original) {
    if (*original) return;
    Class cls = NSClassFromString(name); SEL sel = NSSelectorFromString(selector);
    BOOL installed = DyyinLikeSignature(cls, sel, result, arguments) && DyyinHook(cls, sel, replacement, original);
    DyyinRecordHook([NSString stringWithFormat:@"直播点赞 / %@.%@", name, selector], installed);
}
static BOOL DyyinLikeIdentityHooksMissing(void) {
    Class api = NSClassFromString(@"HTSLiveApi");
    if (!DyyinLikeOriginalPost && DyyinLikeSignature(api, NSSelectorFromString(@"post:"), "@", @[@"@"])) return YES;
    Class store = NSClassFromString(@"HTSLiveDiggStore");
    if (!DyyinLikeOriginalFakeDigg && DyyinLikeSignature(store, NSSelectorFromString(@"fakeDigg"), "v", @[])) return YES;
    if (!DyyinLikeOriginalFakeLikeMessage && DyyinLikeSignature(store, NSSelectorFromString(@"fakeLikeMessage"), "v", @[])) return YES;
    Class stores[] = {NSClassFromString(@"HTSLiveDiggStore"), DyyinLikeSwiftStoreClass()};
    NSArray *fragments = @[@"HTSLiveDiggFragment", @"HTSLiveDiggSwiftFragment"];
    DyyinLikeCallForm forms[] = {DyyinLikeCallPlain, DyyinLikeCallCount, DyyinLikeCallShort, DyyinLikeCallPositionCount, DyyinLikeCallPositionShort};
    IMP *originals[] = {DyyinLikeOriginalPlain, DyyinLikeOriginalCount, DyyinLikeOriginalClick, DyyinLikeOriginalPositionCount, DyyinLikeOriginalPositionClick};
    for (NSUInteger i = 0; i < 2; i++) {
        for (NSUInteger j = 0; j < 5; j++) {
            if (!originals[j][i] && DyyinLikeSignature(stores[i], DyyinLikeSelector(forms[j]), "v", DyyinLikeArguments(forms[j]))) return YES;
        }
        if (!DyyinLikeOriginalReaction[i] && DyyinLikeSignature(NSClassFromString(fragments[i]),
            NSSelectorFromString(@"dispatchOwnDiggMessageWithTouchPoint:"), "v", @[@"CGPoint"])) return YES;
    }
    return NO;
}
void DyyinInstallLiveLikeIdentityGuards(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallLiveLikeIdentityGuards(); }); return; }
    DyyinLikeInstall(@"HTSLiveApi", @"post:", "@", @[@"@"], (IMP)DyyinLikePost, &DyyinLikeOriginalPost);
    DyyinLikeInstall(@"HTSLiveDiggStore", @"fakeDigg", "v", @[], (IMP)DyyinLikeFakeDigg, &DyyinLikeOriginalFakeDigg);
    DyyinLikeInstall(@"HTSLiveDiggStore", @"fakeLikeMessage", "v", @[], (IMP)DyyinLikeFakeLikeMessage, &DyyinLikeOriginalFakeLikeMessage);
    NSArray *stores = @[@"HTSLiveDiggStore", NSStringFromClass(DyyinLikeSwiftStoreClass()) ?:
        @"IESLiveCommunitySwiftImpl.HTSLiveDiggStore"];
    NSArray *fragments = @[@"HTSLiveDiggFragment", @"HTSLiveDiggSwiftFragment"];
    IMP plains[] = {(IMP)DyyinLikePlain0, (IMP)DyyinLikePlain1};
    IMP counts[] = {(IMP)DyyinLikeCount0, (IMP)DyyinLikeCount1}, clicks[] = {(IMP)DyyinLikeClick0, (IMP)DyyinLikeClick1};
    IMP positionCounts[] = {(IMP)DyyinLikePositionCount0, (IMP)DyyinLikePositionCount1};
    IMP positionClicks[] = {(IMP)DyyinLikePositionClick0, (IMP)DyyinLikePositionClick1};
    IMP reactions[] = {(IMP)DyyinLikeReaction0, (IMP)DyyinLikeReaction1};
    for (NSUInteger i = 0; i < sizeof(counts) / sizeof(counts[0]); i++) {
        DyyinLikeInstall(stores[i], @"diggClicked", "v", @[], plains[i], &DyyinLikeOriginalPlain[i]);
        DyyinLikeInstall(stores[i], NSStringFromSelector(DyyinLikeCountSelector(NO)), "v", @[@"B", @"CGPoint", @"d", @"B"], counts[i], &DyyinLikeOriginalCount[i]);
        DyyinLikeInstall(stores[i], @"diggClicked:touchPoint:gapTime:", "v", @[@"B", @"CGPoint", @"d"], clicks[i], &DyyinLikeOriginalClick[i]);
        DyyinLikeInstall(stores[i], NSStringFromSelector(DyyinLikeCountSelector(YES)), "v", @[@"B", @"CGPoint", @"d", @"B", @"@"], positionCounts[i], &DyyinLikeOriginalPositionCount[i]);
        DyyinLikeInstall(stores[i], @"diggClicked:touchPoint:gapTime:normalizedPosition:", "v", @[@"B", @"CGPoint", @"d", @"@"], positionClicks[i], &DyyinLikeOriginalPositionClick[i]);
        DyyinLikeInstall(fragments[i], @"dispatchOwnDiggMessageWithTouchPoint:", "v", @[@"CGPoint"], reactions[i], &DyyinLikeOriginalReaction[i]);
    }
    static dispatch_once_t observeOnce;
    dispatch_once(&observeOnce, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(__unused NSNotification *note) {

                if (DyyinLikeIdentityHooksMissing()) DyyinInstallLiveLikeIdentityGuards();
            }];
    });
}
void DyyinInstallLiveLikeHooks(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallLiveLikeHooks(); }); return; }
    DyyinInstallLiveLikeIdentityGuards();
    if (!DyyinLikeOriginalPreference) {
        Class defaultsClass = object_getClass(NSUserDefaults.standardUserDefaults);
        SEL selector = @selector(boolForKey:);
        BOOL compatible = DyyinLikeSignature(defaultsClass, selector, "B", @[@"@"]) ||
            DyyinLikeSignature(defaultsClass, selector, "c", @[@"@"]);
        BOOL installed = compatible && DyyinHook(defaultsClass, selector,
            (IMP)DyyinLikeHelperPreference, &DyyinLikeOriginalPreference);
        DyyinRecordHook(@"直播点赞 / 自动任务调用隔离", installed);
    }
    DyyinLikeInstall(@"IESLiveRoomAllGestureService", @"respondAction:", "v", @[@"@"], (IMP)DyyinLikeGesture, &DyyinLikeOriginalGesture);
    DyyinLikeInstall(@"HTSLiveDiggView", @"setIconImageView:", "v", @[@"@"], (IMP)DyyinLikeIconImage, &DyyinLikeOriginalIconImage);
    NSArray *effectViews = @[@"HTSLiveDiggView", @"IESLiveDiggSpiltAnimationView", @"IESLiveDiggOwnAnimationView", @"IESLiveDiggOwnCountView"];
    IMP mounts[] = {(IMP)DyyinLikeEffectMount0, (IMP)DyyinLikeEffectMount1, (IMP)DyyinLikeEffectMount2, (IMP)DyyinLikeEffectMount3};
    IMP layouts[] = {(IMP)DyyinLikeEffectLayout0, (IMP)DyyinLikeEffectLayout1, (IMP)DyyinLikeEffectLayout2, (IMP)DyyinLikeEffectLayout3};
    IMP hidden[] = {(IMP)DyyinLikeEffectHidden0, (IMP)DyyinLikeEffectHidden1, (IMP)DyyinLikeEffectHidden2, (IMP)DyyinLikeEffectHidden3};
    IMP touches[] = {(IMP)DyyinLikeTouchEffect0, (IMP)DyyinLikeTouchEffect1};
    for (NSUInteger i = 0; i < sizeof(hidden) / sizeof(hidden[0]); i++) {
        DyyinLikeInstall(effectViews[i], @"setHidden:", "v", @[@"B"], hidden[i], &DyyinLikeOriginalEffectHidden[i]);
        DyyinLikeInstall(effectViews[i], @"didMoveToWindow", "v", @[], mounts[i], &DyyinLikeOriginalEffectMount[i]);
        DyyinLikeInstall(effectViews[i], @"layoutSubviews", "v", @[], layouts[i], &DyyinLikeOriginalEffectLayout[i]);
    }
    NSArray *fragments = @[@"HTSLiveDiggFragment", @"HTSLiveDiggSwiftFragment"];
    IMP unmounts[] = {(IMP)DyyinLikeUnmount0, (IMP)DyyinLikeUnmount1}, disappears[] = {(IMP)DyyinLikeDisappear0, (IMP)DyyinLikeDisappear1};
    IMP setRooms[] = {(IMP)DyyinLikeSetRoom0, (IMP)DyyinLikeSetRoom1};
    for (NSUInteger i = 0; i < 2; i++) {
        DyyinLikeInstall(fragments[i], @"componentUnmount", "v", @[], unmounts[i], &DyyinLikeOriginalUnmount[i]);
        DyyinLikeInstall(fragments[i], @"componentDidDisappear", "v", @[], disappears[i], &DyyinLikeOriginalDisappear[i]);
        DyyinLikeInstall(fragments[i], @"showDiggTouchViewFromStartPoint:comboDigg:", "v", @[@"CGPoint", @"B"], touches[i], &DyyinLikeOriginalTouchEffect[i]);
        DyyinLikeInstall(fragments[i], @"setRoom:componentContext:trackContext:", "v", @[@"@", @"@", @"@"], setRooms[i], &DyyinLikeOriginalSetRoom[i]);
    }
    DyyinLikeInstall(@"IESLiveAudienceViewController", @"viewWillDisappear:", "v", @[@"B"], (IMP)DyyinLikeAudienceDisappear, &DyyinLikeOriginalAudienceDisappear);
    DyyinLikeInstall(@"IESLiveAudienceViewController", @"roomWillResignActive:", "v", @[@"@"], (IMP)DyyinLikeAudienceResign, &DyyinLikeOriginalAudienceResign);
    DyyinLikeInstall(@"IESLiveAudienceViewController", @"onStartLeaveRoomAnimation", "v", @[], (IMP)DyyinLikeAudienceLeave, &DyyinLikeOriginalAudienceLeave);
    DyyinLikeReceiptReady = DyyinLikeOriginalPost != NULL;
    DyyinLikeReady = DyyinLikeOriginalGesture &&
        (DyyinLikeOriginalPlain[0] || DyyinLikeOriginalPlain[1] || DyyinLikeOriginalCount[0] || DyyinLikeOriginalPositionCount[0] || DyyinLikeOriginalClick[0] || DyyinLikeOriginalPositionClick[0] ||
         DyyinLikeOriginalCount[1] || DyyinLikeOriginalPositionCount[1] || DyyinLikeOriginalClick[1] || DyyinLikeOriginalPositionClick[1]);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:NSBundleDidLoadNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) {
                if (!DyyinBool(@"liveLike.enabled") && !DyyinBool(@"liveLike.hideEffects")) return;
                for (NSString *name in note.userInfo[NSLoadedClasses])
                    if ([@[@"HTSLiveDiggStore",@"IESLiveCommunitySwiftImpl.HTSLiveDiggStore",
                        @"_TtC25IESLiveCommunitySwiftImpl16HTSLiveDiggStore",@"IESLiveRoomAllGestureService",
                        @"HTSLiveDiggFragment",@"HTSLiveDiggSwiftFragment",@"IESLiveAudienceViewController"] containsObject:name]) {
                        DyyinInstallLiveLikeHooks();break;
                    }
            }];
        [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue
                       usingBlock:^(__unused NSNotification *note) { [DyyinLikeCoordinatorV103.shared stop:nil]; }];
        [center addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key = note.userInfo[@"key"];
            if ([key isEqual:@"liveLike.hideEffects"]) { DyyinLikeRefreshEffects(); return; }
            if (!key.length || [key hasPrefix:@"liveLike."] || [key hasPrefix:@"liveTools."]) {
                [DyyinLikeCoordinatorV103.shared stop:nil];
                DyyinLikeRefreshEffects();
            }
        }];
    });
}
