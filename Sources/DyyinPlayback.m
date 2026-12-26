// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinPlayback.h"
#import "DyyinCore.h"
#import "DyyinPlaybackPolicy.h"
#import "DyyinSpeedLockPolicy.h"
#import <stdatomic.h>

static atomic_bool DyyinStopAtEnd, DyyinLongPressEnabled;
static _Atomic(double) DyyinLongPressRate = 2;
static NSMutableSet<NSString *> *DyyinPlaybackInstalled;
static NSHashTable *DyyinPressOwners;
static char DyyinPressStateKey, DyyinEndTokenKey, DyyinEndHiddenKey, DyyinSpeedBindingKey, DyyinSpeedGestureKey;
static _Thread_local DyyinPlaybackFrame *DyyinPlaybackStack;
static _Thread_local DyyinPlaybackFrame *DyyinReplayStack;
static _Thread_local DyyinPlaybackFrame *DyyinEndStack;
static atomic_ulong DyyinEndEpoch;
static void DyyinRestoreBottomSpeedHint(id state);

@interface DyyinPressStateV103 : NSObject
@property(nonatomic) DyyinPressSession session;
@property(nonatomic) DyyinSpeedLockState lock;
@property(nonatomic, weak) id owner;
@property(nonatomic, weak) id target;
@property(nonatomic, weak) id model;
@property(nonatomic, weak) id manager;
@property(nonatomic) SEL setter;
@property(nonatomic) char setterType;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL accepted, armed, geometryValid, settling, markerOwned;
@property(nonatomic) double pressRate, settledRate;
@property(nonatomic) CGPoint startPoint;
@property(nonatomic) CGSize windowSize;
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic, weak) UIGestureRecognizer *gesture;
@property(nonatomic, weak) UIView *speedView;
@property(nonatomic) BOOL speedViewWasHidden, speedViewHiddenByUs;
@property(nonatomic, strong) UILabel *fallbackHint;
@property(nonatomic, copy) NSString *toastToken;
@end
@implementation DyyinPressStateV103
- (void)dealloc {
    DyyinDismissSpeedToast(_toastToken);
    [_fallbackHint removeFromSuperview];
    DyyinRestoreBottomSpeedHint(self);
}
@end
@interface DyyinSpeedBindingV103 : NSObject
@property(nonatomic, weak) DyyinPressStateV103 *state;
@end
@implementation DyyinSpeedBindingV103 @end
@interface DyyinPlaybackEndStateV103 : NSObject
@property(nonatomic, weak) id model;
@property(nonatomic, weak) id player;
@property(nonatomic) unsigned long epoch;
@property(atomic) BOOL cancelled;
@property(nonatomic, weak) id pausedOwner;
@property(nonatomic) BOOL ownsUserPause;
@property(nonatomic) BOOL ownsClickPause;
@end
@implementation DyyinPlaybackEndStateV103 @end

typedef struct DyyinPressGestureFrame {
    const void *state;
    struct DyyinPressGestureFrame *previous;
} DyyinPressGestureFrame;
static _Thread_local DyyinPressGestureFrame *DyyinPressGestureStack;

static BOOL DyyinPlaybackSignature(Class cls, SEL selector, char result, const char *arguments) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char type[64] = {0}; method_getReturnType(method, type, sizeof(type));
    if (result == 'B' ? (type[0] != 'B' && type[0] != 'c') : type[0] != result) return NO;
    for (unsigned i = 0; arguments[i]; i++) { method_getArgumentType(method, i + 2, type, sizeof(type)); if (type[0] != arguments[i]) return NO; }
    return YES;
}
static BOOL DyyinPlaybackInstall(Class cls, SEL selector, IMP replacement, IMP *original, NSString *key) {
    if ([DyyinPlaybackInstalled containsObject:key]) { imp_removeBlock(replacement); return NO; }
    BOOL installed = DyyinHook(cls, selector, replacement, original);
    if (installed) [DyyinPlaybackInstalled addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"抖音功能优化 播放 / " stringByAppendingString:key], installed); return installed;
}
static double DyyinReadRate(id object, NSString *key) {
    SEL selector = NSSelectorFromString(key);
    if (DyyinPlaybackSignature([object class], selector, 'd', "")) return ((double (*)(id, SEL))objc_msgSend)(object, selector);
    if (DyyinPlaybackSignature([object class], selector, 'f', "")) return ((float (*)(id, SEL))objc_msgSend)(object, selector);
    return NAN;
}
static id DyyinSpeedTarget(id owner) {
    id provider = DyyinRead(owner, @"playerProvider");
    if (provider) return provider;
    id video = DyyinRead(owner, @"playVideoViewController");
    if (video) return DyyinRead(video, @"playerController") ?: video;
    return DyyinRead(owner, @"playerController") ?: owner;
}
static id DyyinSpeedModel(id owner) { return DyyinRead(owner, @"model") ?: DyyinRead(owner, @"awemeModel"); }
static id DyyinSpeedManager(id owner) {
    return DyyinRead(owner, @"speedManager") ?: DyyinRead(DyyinRead(owner, @"context"), @"speedManager");
}
static DyyinPressStateV103 *DyyinPressStateForOwner(id owner, BOOL create) {
    if (!owner) return nil;
    DyyinPressStateV103 *state = objc_getAssociatedObject(owner, &DyyinPressStateKey);
    if (!state && create) { state = [DyyinPressStateV103 new]; state.owner = owner; objc_setAssociatedObject(owner, &DyyinPressStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return state;
}
static BOOL DyyinSpeedStateCurrent(DyyinPressStateV103 *state) {
    return NSThread.isMainThread && state.owner && state.model && state.model == DyyinSpeedModel(state.owner);
}
BOOL DyyinPlaybackHasNativeLock(id owner) {
    if (!NSThread.isMainThread || !owner) return NO;
    owner = DyyinRead(owner, @"speedContainer") ?: owner;
    DyyinPressStateV103 *state = DyyinPressStateForOwner(owner, NO);
    if (DyyinSpeedStateCurrent(state) && state.lock.locked) return YES;
    NSString *itemID = DyyinIdentifier(DyyinRead(DyyinSpeedModel(owner), @"itemID"));
    if (!itemID.length) return NO;
    id manager = DyyinSpeedManager(owner);
    if ([manager respondsToSelector:NSSelectorFromString(@"isLockedSpeedAwemeID")])
        return [DyyinIdentifier(DyyinRead(manager, @"isLockedSpeedAwemeID")) isEqualToString:itemID];
    id lock = DyyinRead(owner, @"lockSpeedContainer") ?: owner;
    return [DyyinIdentifier(DyyinRead(DyyinSpeedModel(lock), @"itemID")) isEqualToString:itemID] && [DyyinRead(lock, @"isLockSpeed") boolValue];
}
static DyyinPressStateV103 *DyyinBoundSpeedState(id object) {
    DyyinSpeedBindingV103 *binding = objc_getAssociatedObject(object, &DyyinSpeedBindingKey);
    DyyinPressStateV103 *state = binding.state;
    if (!DyyinSpeedStateCurrent(state)) return nil;
    id model = DyyinSpeedModel(object);
    return !model || model == state.model ? state : nil;
}
static void DyyinBindSpeedState(id object, DyyinPressStateV103 *state) {
    if (!object) return;
    DyyinSpeedBindingV103 *binding = [DyyinSpeedBindingV103 new]; binding.state = state;
    objc_setAssociatedObject(object, &DyyinSpeedBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static double DyyinPreferredSpeed(id object, double requested) {
    DyyinPressStateV103 *state = DyyinBoundSpeedState(object);
    if (!state) return requested;
    // 短暂的释放作用域也覆盖在我们处理返回后才写入的外层 hook。
    return DyyinSpeedLockPriority(state.lock, state.accepted && state.session.active, state.pressRate,
                                  state.settling, state.settledRate, requested);
}
static void DyyinInstallSpeedSink(id object, NSString *name) {
    Class cls = [object class]; SEL selector = NSSelectorFromString(name);
    BOOL single = DyyinPlaybackSignature(cls, selector, 'v', "f");
    if (!single && !DyyinPlaybackSignature(cls, selector, 'v', "d")) return;
    NSString *key = [NSStringFromClass(cls) stringByAppendingFormat:@".speedPriority.%@", name];
    if ([DyyinPlaybackInstalled containsObject:key]) return;
    __block IMP original = NULL; IMP replacement;
    void (^apply)(id, double) = ^(id target, double rate) {
        const void *hook = (__bridge const void *)key;
        if (DyyinPlaybackFrameContains(DyyinPlaybackStack, (__bridge const void *)target, hook)) return;
        DyyinPlaybackFrame frame = {(__bridge const void *)target, hook, DyyinPlaybackStack}; DyyinPlaybackStack = &frame;
        @try {
            rate = DyyinPreferredSpeed(target, rate);
            if (single) ((void (*)(id, SEL, float))original)(target, selector, (float)rate);
            else ((void (*)(id, SEL, double))original)(target, selector, rate);
        } @finally { DyyinPlaybackStack = frame.previous; }
    };
    if (single) replacement = imp_implementationWithBlock(^(id target, float rate) { apply(target, rate); });
    else replacement = imp_implementationWithBlock(^(id target, double rate) { apply(target, rate); });
    DyyinPlaybackInstall(cls, selector, replacement, &original, key);
}
static void DyyinBindSpeedTargets(DyyinPressStateV103 *state) {
    // 只绑定当前视频的具体播放器图，包括最终的速率出口。
    NSMutableArray *objects = [NSMutableArray arrayWithObject:state.owner];
    for (NSUInteger i = 0; i < objects.count && i < 24; i++) {
        id object = objects[i]; DyyinBindSpeedState(object, state);
        for (NSString *name in @[@"changeSpeed:", @"setPlaybackRate:", @"updatePlaybackRate:", @"setVideoControllerPlaybackRate:"])
            DyyinInstallSpeedSink(object, name);
        for (NSString *key in @[@"playerProvider", @"playerController", @"playerViewController", @"playVideoViewController", @"speedManager", @"dPlayerSpeed"] ) {
            id child = DyyinRead(object, key);
            if (child && [objects indexOfObjectIdenticalTo:child] == NSNotFound && objects.count < 24) [objects addObject:child];
        }
    }
    DyyinBindSpeedState(DyyinRead(state.owner, @"portraitContainer"), state);
    DyyinBindSpeedState(DyyinRead(state.owner, @"lockSpeedContainer"), state);
}
static void DyyinWritePressSpeed(DyyinPressStateV103 *state, double rate) {
    if (!DyyinSpeedStateCurrent(state) || !state.target || !state.setter || !DyyinSpeedValid(rate)) return;
    if (state.setterType == 'f') ((void (*)(id, SEL, float))objc_msgSend)(state.target, state.setter, (float)rate);
    else ((void (*)(id, SEL, double))objc_msgSend)(state.target, state.setter, rate);
    id manager = state.manager; SEL setter = NSSelectorFromString(@"setCurrentSpeed:");
    // 该管理器可能与预加载视频共用。在此同步，
    // 但绝不在那个全局对象上装持久的速率守卫。
    if (DyyinPlaybackSignature([manager class], setter, 'v', "d")) ((void (*)(id, SEL, double))objc_msgSend)(manager, setter, rate);
}
static void DyyinSyncLockMarker(DyyinPressStateV103 *state) {
    NSString *itemID = DyyinIdentifier(DyyinRead(state.model, @"itemID"));
    id manager = state.manager; SEL setter = NSSelectorFromString(@"setIsLockedSpeedAwemeID:");
    if (state.lock.locked && DyyinSpeedStateCurrent(state)) {
        if (itemID.length && DyyinPlaybackSignature([manager class], setter, 'v', "@"))
            ((void (*)(id, SEL, id))objc_msgSend)(manager, setter, itemID);
        state.markerOwned = YES;
    } else if (state.markerOwned) {
        if (itemID.length && [DyyinRead(manager, @"isLockedSpeedAwemeID") isEqual:itemID] &&
            DyyinPlaybackSignature([manager class], setter, 'v', "@")) ((void (*)(id, SEL, id))objc_msgSend)(manager, setter, nil);
        state.markerOwned = NO;
    } else return;
    id lock = DyyinRead(state.owner, @"lockSpeedContainer") ?: state.owner;
    setter = NSSelectorFromString(@"setIsLockSpeed:");
    if (DyyinSpeedStateCurrent(state) && (DyyinPlaybackSignature([lock class], setter, 'v', "B") || DyyinPlaybackSignature([lock class], setter, 'v', "c")))
        ((void (*)(id, SEL, BOOL))objc_msgSend)(lock, setter, state.lock.locked != 0);
}
static NSString *DyyinPressHint(DyyinPressStateV103 *state) {
    if (state.lock.locked) return state.armed ? @"松手恢复原倍速" : @"移动到此处恢复原倍速";
    return [NSString stringWithFormat:state.armed ? @"松手固定 %g 倍速" : @"移动到此处固定 %g 倍速", state.pressRate];
}
static void DyyinRestoreBottomSpeedHint(id object) {
    DyyinPressStateV103 *state = object;
    UIView *view = state.speedView;
    if (view && state.speedViewHiddenByUs && view.hidden) view.hidden = state.speedViewWasHidden;
    state.speedViewHiddenByUs = NO;
}
static void DyyinHideBottomSpeedHint(UIView *view, DyyinPressStateV103 *state) {
    if (state.speedView != view) {
        DyyinRestoreBottomSpeedHint(state);
        state.speedView = view;
        state.speedViewWasHidden = view.hidden;
        state.speedViewHiddenByUs = NO;
    }

    if (!view.hidden) {
        view.hidden = YES;
        state.speedViewHiddenByUs = YES;
    }
}
static void DyyinCorrectSpeedHint(UIView *view, DyyinPressStateV103 *state) {
    if (!DyyinSpeedStateCurrent(state) || !state.accepted || !state.session.active || state.settling) return;
    if (DyyinBool(@"playback.homeFullscreen")) {
        DyyinHideBottomSpeedHint(view, state);
        return;
    }
    DyyinRestoreBottomSpeedHint(state);
    UILabel *label = DyyinRead(view, @"bottomTextView");
    if (![label isKindOfClass:UILabel.class]) return;
    NSString *text = DyyinPressHint(state); if (![label.text isEqual:text]) label.text = text;
    label.hidden = NO;
    for (NSString *key in @[@"bottomArrowView", @"speedImageView", @"bottomSpeedTextView"]) {
        UIView *part = DyyinRead(view, key); if ([part isKindOfClass:UIView.class]) part.hidden = YES;
    }
    UIView *arrow = DyyinRead(view, @"downLockArrowView"); if ([arrow isKindOfClass:UIView.class]) arrow.hidden = NO;
}
static void DyyinRefreshSpeedHint(DyyinPressStateV103 *state) {
    if (!DyyinSpeedStateCurrent(state) || !state.accepted || !state.session.active || state.settling) return;
    id portrait = DyyinRead(state.owner, @"portraitContainer") ?: state.owner;
    UIView *view = DyyinRead(portrait, @"longPressFastSpeedView");
    BOOL hiddenByState=view==state.speedView && state.speedViewHiddenByUs;
    if ([view isKindOfClass:UIView.class] && view.window && (!view.hidden || hiddenByState)) {
        state.speedView = view; DyyinBindSpeedState(view, state);
        if (DyyinBool(@"playback.homeFullscreen")) {
            DyyinHideBottomSpeedHint(view, state);
            [state.fallbackHint removeFromSuperview]; state.fallbackHint = nil;
            return;
        }
        DyyinRestoreBottomSpeedHint(state);
        SEL update = NSSelectorFromString(@"updateSpeedLockBottomWithText:Type:");
        if (DyyinPlaybackSignature([view class], update, 'v', "@q"))
            ((void (*)(id, SEL, id, long long))objc_msgSend)(view, update, DyyinPressHint(state), state.armed ? 1 : 0);
        DyyinCorrectSpeedHint(view, state);
        if ([DyyinRead(view, @"bottomTextView") isKindOfClass:UILabel.class]) { [state.fallbackHint removeFromSuperview]; state.fallbackHint = nil; return; }
    }
    if (DyyinBool(@"playback.homeFullscreen")) {
        [state.fallbackHint removeFromSuperview]; state.fallbackHint = nil;
        return;
    }
    // 部分原生配置没有锁定 UI；保持同样的下滑手势可用。
    UIWindow *window = state.window; if (!window) return;
    if (!state.fallbackHint) {
        UILabel *hint = [UILabel new]; hint.userInteractionEnabled = NO; hint.textAlignment = NSTextAlignmentCenter;
        hint.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium]; hint.textColor = UIColor.whiteColor;
        hint.backgroundColor = [UIColor colorWithWhite:0 alpha:.65]; hint.layer.cornerRadius = 17; hint.clipsToBounds = YES;
        state.fallbackHint = hint; [window addSubview:hint];
    }
    UILabel *hint = state.fallbackHint; hint.text = DyyinPressHint(state);
    CGSize size = [hint sizeThatFits:CGSizeMake(CGRectGetWidth(window.bounds)-48, 36)];
    CGFloat width = MIN(CGRectGetWidth(window.bounds)-48, size.width+32);
    CGFloat bottom = window.safeAreaInsets.bottom + (CGRectGetHeight(window.bounds) > CGRectGetWidth(window.bounds) ? 100 : 32);
    hint.frame = CGRectMake((CGRectGetWidth(window.bounds)-width)/2, CGRectGetHeight(window.bounds)-bottom-36, width, 36);
}
static void DyyinEndPressUI(DyyinPressStateV103 *state) {
    DyyinDismissSpeedToast(state.toastToken); state.toastToken = nil;
    [state.fallbackHint removeFromSuperview]; state.fallbackHint = nil;
    DyyinRestoreBottomSpeedHint(state); state.speedView = nil;
}
static void DyyinDiscardPress(id owner) {
    DyyinPressStateV103 *state = DyyinPressStateForOwner(owner, NO); if (!state) return;
    state.generation++; state.accepted = NO; state.armed = NO; state.settling = NO;
    DyyinPressSession session = state.session; session.active = 0; state.session = session;
    DyyinEndPressUI(state);
    if (!state.lock.locked) { state.target = nil; state.setter = NULL; state.model = nil; state.manager = nil; }
}
static void DyyinRestorePress(id owner) {
    DyyinPressStateV103 *state = DyyinPressStateForOwner(owner, NO); if (!state) return;
    if (!NSThread.isMainThread) {
        NSUInteger generation = state.generation; __weak id weakOwner = owner;
        dispatch_async(dispatch_get_main_queue(), ^{ if (weakOwner && state.generation == generation) DyyinRestorePress(weakOwner); }); return;
    }
    BOOL restore = state.lock.locked || (state.accepted && state.session.active);
    double rate = state.lock.locked ? state.lock.before : state.session.before;
    DyyinSpeedLockState lock = state.lock; lock.locked = 0; state.lock = lock;
    state.accepted = NO; state.settling = NO; DyyinSyncLockMarker(state);
    if (restore && DyyinSpeedStateCurrent(state)) DyyinWritePressSpeed(state, DyyinDefaultRestoreSpeed(state.owner, rate));
    DyyinDiscardPress(owner);
}
static void DyyinBeginPress(id owner, UIGestureRecognizer *gesture) {
    if (!atomic_load_explicit(&DyyinLongPressEnabled, memory_order_relaxed)) return;
    DyyinPressStateV103 *state = DyyinPressStateForOwner(owner, YES);
    if (state.session.active) return;
    if (state.model && !DyyinSpeedStateCurrent(state)) DyyinRestorePress(owner);
    id model = DyyinSpeedModel(owner);
    if (!model || !DyyinRead(model, @"video") || DyyinRead(model, @"liveStreamURL")) return;
    id target = DyyinSpeedTarget(owner);
    double rate = DyyinReadRate(target, @"playbackRate");
    if (!DyyinSpeedValid(rate)) rate = DyyinReadRate(DyyinSpeedManager(owner), @"currentSpeed");
    if (!state.lock.locked) rate = DyyinDefaultRestoreSpeed(owner, rate);
    SEL setter = NSSelectorFromString(@"changeSpeed:"); char type = 'd';
    if (DyyinPlaybackSignature([owner class], setter, 'v', "d")) target = owner;
    else {
        setter = NSSelectorFromString(@"setPlaybackRate:");
        if (DyyinPlaybackSignature([target class], setter, 'v', "f")) type = 'f';
        else if (!DyyinPlaybackSignature([target class], setter, 'v', "d")) return;
    }
    DyyinPressSession session = state.session;
    if (!DyyinPressBegin(&session, YES, rate)) return;
    state.session = session; state.target = target; state.setter = setter; state.setterType = type; state.model = model;
    state.manager = DyyinSpeedManager(owner); state.generation++; state.accepted = NO; state.settling = NO; state.armed = NO;
    state.pressRate = atomic_load_explicit(&DyyinLongPressRate, memory_order_relaxed);
    state.window = gesture.view.window; state.windowSize = state.window.bounds.size;
    state.startPoint = [gesture locationInView:state.window]; state.geometryValid = state.window != nil; state.gesture = gesture;
    [DyyinPressOwners addObject:owner];
}
static BOOL DyyinNativePressActive(id owner) {
    SEL active = NSSelectorFromString(@"isInLongPressFastSpeed");
    if (DyyinPlaybackSignature([owner class], active, 'B', "")) return ((BOOL (*)(id, SEL))objc_msgSend)(owner, active);
    UIView *view = DyyinRead(owner, @"longPressFastSpeedView");
    if ([view isKindOfClass:UIView.class] && view.window && !view.hidden && view.alpha > .01) return YES;
    DyyinPressStateV103 *state = DyyinPressStateForOwner(owner, NO);
    double current = DyyinReadRate(DyyinSpeedTarget(owner), @"playbackRate");
    return state.session.active && DyyinSpeedValid(current) && fabs(current-state.session.before) > .001;
}
static void DyyinUpdatePressSlide(DyyinPressStateV103 *state, UIGestureRecognizer *gesture) {
    UIWindow *window = state.window;
    if (!DyyinSpeedLockGeometry(window && gesture.view.window == window, window.bounds.size.width, window.bounds.size.height,
                               state.windowSize.width, state.windowSize.height)) state.geometryValid = NO;
    if (!state.geometryValid || !DyyinSpeedStateCurrent(state)) { state.armed = NO; return; }
    CGPoint point = [gesture locationInView:window];
    UIView *label = DyyinRead(state.speedView, @"bottomTextView") ?: state.fallbackHint;
    BOOL inArea = [label isKindOfClass:UIView.class] && label.window == window && !label.hidden &&
        CGRectContainsPoint(CGRectInset([label convertRect:label.bounds toView:window], -20, -16), point);
    id lock = DyyinRead(state.owner, @"lockSpeedContainer") ?: state.owner;
    double threshold = DyyinReadRate(lock, @"getTriggerLockDistance");
    state.armed = CGRectContainsPoint(window.bounds, point) && DyyinSpeedLockSlide(point.x-state.startPoint.x, point.y-state.startPoint.y,
            threshold, CGRectGetHeight(window.bounds)-state.startPoint.y, inArea);
}
static void DyyinMaybeShowPressToast(id owner, double rate, NSUInteger generation, unsigned retries) {
    DyyinPressStateV103 *state = DyyinPressStateForOwner(owner,NO);
    if (!state || state.generation != generation || !state.session.active || !state.accepted || state.settling || state.toastToken.length ||
        !atomic_load_explicit(&DyyinLongPressEnabled,memory_order_relaxed)) return;
    double actual = DyyinReadRate(DyyinSpeedTarget(owner),@"playbackRate");
    if (isfinite(actual) && fabs(actual-rate) > .01) {
        if (retries) {
            __weak id weakOwner = owner;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.08*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                id currentOwner = weakOwner; if (currentOwner) DyyinMaybeShowPressToast(currentOwner,rate,generation,retries-1);
            });
        }
        return;
    }
    state.toastToken = NSUUID.UUID.UUIDString; DyyinShowSpeedToast(state.toastToken,rate);
}
static void DyyinApplyPressRate(id owner) {
    DyyinPressStateV103 *state = DyyinPressStateForOwner(owner, NO);
    if (!state.session.active || !state.accepted || !atomic_load_explicit(&DyyinLongPressEnabled, memory_order_relaxed)) return;
    DyyinWritePressSpeed(state, state.pressRate);
    DyyinRefreshSpeedHint(state); DyyinMaybeShowPressToast(owner,state.pressRate,state.generation,2);
}
static int DyyinPreparePressEnd(DyyinPressStateV103 *state, UIGestureRecognizer *gesture) {
    if (!state.accepted || !state.session.active || !DyyinSpeedStateCurrent(state)) return 0;
    DyyinUpdatePressSlide(state, gesture);
    DyyinSpeedLockState lock = state.lock; double rate = state.session.before;
    int action = DyyinSpeedLockComplete(&lock, gesture.state == UIGestureRecognizerStateEnded, state.armed,
                                       state.session.before, state.pressRate, &rate);
    if (!lock.locked) rate = DyyinDefaultRestoreSpeed(state.owner, rate);
    state.lock = lock; state.settling = YES; state.settledRate = rate;
    return action;
}
static void DyyinFinishPress(id owner, int action) {
    DyyinPressStateV103 *state = DyyinPressStateForOwner(owner, NO);
    if (!state.accepted || !state.session.active || !DyyinSpeedStateCurrent(state)) { DyyinRestorePress(owner); return; }
    DyyinPressSession session = state.session; session.active = 0; state.session = session; state.accepted = NO;
    DyyinEndPressUI(state); DyyinSyncLockMarker(state); DyyinWritePressSpeed(state, state.settledRate);
    if (action) DyyinShowSpeedResultToast(action > 0, state.settledRate);
    NSUInteger generation = ++state.generation; __weak id weakOwner = owner;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (!weakOwner || !DyyinSpeedLockDeferred(state.generation, generation, state.session.active)) return;
        if (!DyyinSpeedStateCurrent(state)) { DyyinRestorePress(weakOwner); return; }
        state.settling = NO;
        if (!state.lock.locked) DyyinDiscardPress(weakOwner);
    });
}
static void DyyinInstallRateGetter(NSString *name, NSString *method, BOOL classMethod) {
    Class cls = NSClassFromString(name); if (classMethod) cls = object_getClass(cls);
    SEL selector = NSSelectorFromString(method); NSString *key = [NSString stringWithFormat:@"%@%@.%@", classMethod ? @"+" : @"-", name, method];
    if ([DyyinPlaybackInstalled containsObject:key] || !DyyinPlaybackSignature(cls, selector, 'd', "")) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^double(id owner) {
        if (atomic_load_explicit(&DyyinLongPressEnabled, memory_order_relaxed)) return atomic_load_explicit(&DyyinLongPressRate, memory_order_relaxed);
        const void *hook = (__bridge const void *)key;
        if (DyyinPlaybackFrameContains(DyyinPlaybackStack, (__bridge const void *)owner, hook)) return 2;
        DyyinPlaybackFrame frame = {(__bridge const void *)owner, hook, DyyinPlaybackStack}; DyyinPlaybackStack = &frame;
        @try { return ((double (*)(id, SEL))original)(owner, selector); }
        @finally { DyyinPlaybackStack = frame.previous; }
    });
    DyyinPlaybackInstall(cls, selector, replacement, &original, key);
}

static id DyyinPressOwner(id owner) {
    id core = DyyinRead(owner, @"speedContainer") ?: DyyinRead(DyyinRead(owner, @"dPlayerSpeed"), @"speedContainer");
    return core ?: owner;
}
static void DyyinInstallGesture(NSString *name, NSString *method) {
    Class cls = NSClassFromString(name); SEL selector = NSSelectorFromString(method); NSString *key = [name stringByAppendingFormat:@".%@", method];
    if ([DyyinPlaybackInstalled containsObject:key] || !DyyinPlaybackSignature(cls, selector, 'v', "@")) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id source, UIGestureRecognizer *gesture) {
        const void *hook = (__bridge const void *)key;
        if (DyyinPlaybackFrameContains(DyyinPlaybackStack, (__bridge const void *)source, hook)) return;
        DyyinPlaybackFrame frame = {(__bridge const void *)source, hook, DyyinPlaybackStack}; DyyinPlaybackStack = &frame;
        BOOL enabled = atomic_load_explicit(&DyyinLongPressEnabled, memory_order_relaxed);
        if (!NSThread.isMainThread || !enabled || ![gesture isKindOfClass:UIGestureRecognizer.class]) {
            @try { ((void (*)(id, SEL, id))original)(source, selector, gesture); } @finally { DyyinPlaybackStack = frame.previous; } return;
        }
        // 旧版控制器可能把同一个识别器转发给核心容器。
        // 一个识别器对应一次会话，转发来的 End 不会把它切换两次。
        DyyinSpeedBindingV103 *binding = objc_getAssociatedObject(gesture, &DyyinSpeedGestureKey);
        DyyinPressStateV103 *state = binding.state;
        BOOL nested = NO;
        for (DyyinPressGestureFrame *parent = DyyinPressGestureStack; parent; parent = parent->previous) {
            DyyinPressStateV103 *active = (__bridge DyyinPressStateV103 *)parent->state;
            if (active.gesture == gesture) { nested = YES; break; }
        }
        if (nested) {
            @try { ((void (*)(id, SEL, id))original)(source, selector, gesture); } @finally { DyyinPlaybackStack = frame.previous; } return;
        }
        id owner = DyyinPressOwner(source);
        if (gesture.state == UIGestureRecognizerStateBegan) {
            DyyinBeginPress(owner, gesture); state = DyyinPressStateForOwner(owner, NO);
            binding = [DyyinSpeedBindingV103 new]; binding.state = state;
            objc_setAssociatedObject(gesture, &DyyinSpeedGestureKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (state.owner) owner = state.owner;
        BOOL ending = gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled || gesture.state == UIGestureRecognizerStateFailed;
        int action = ending ? DyyinPreparePressEnd(state, gesture) : 0;
        DyyinPressGestureFrame gestureFrame = {(__bridge const void *)state, DyyinPressGestureStack}; DyyinPressGestureStack = &gestureFrame;
        @try { ((void (*)(id, SEL, id))original)(source, selector, gesture); }
        @finally {
            DyyinPlaybackStack = frame.previous; DyyinPressGestureStack = gestureFrame.previous;
            if (gesture.state == UIGestureRecognizerStateBegan) {
                if (state.session.active && DyyinNativePressActive(owner)) {
                    state.accepted = YES; DyyinBindSpeedTargets(state); DyyinApplyPressRate(owner);
                    // 原生竖屏 UI 可能在下一次主队列轮转时才挂上。
                    NSUInteger generation = state.generation; __weak id weakOwner = owner;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (weakOwner && state.generation == generation) DyyinRefreshSpeedHint(state);
                    });
                } else DyyinDiscardPress(owner);
            } else if (gesture.state == UIGestureRecognizerStateChanged && state.accepted) {
                DyyinUpdatePressSlide(state, gesture); DyyinApplyPressRate(owner);
            } else if (ending && state.session.active) DyyinFinishPress(owner, action);
        }
    });
    DyyinPlaybackInstall(cls, selector, replacement, &original, key);
}
static void DyyinInstallRestore(NSString *name, NSString *method, BOOL argument) {
    Class cls = NSClassFromString(name); SEL selector = NSSelectorFromString(method); NSString *key = [name stringByAppendingFormat:@".%@", method];
    if ([DyyinPlaybackInstalled containsObject:key] || !DyyinPlaybackSignature(cls, selector, 'v', argument ? "@" : "")) return;
    __block IMP original = NULL; IMP replacement;
    void (^restore)(id) = ^(id owner) { DyyinRestorePress(DyyinPressOwner(owner)); };
    if (argument) replacement = imp_implementationWithBlock(^(id owner, id data) { restore(owner); ((void (*)(id, SEL, id))original)(owner, selector, data); });
    else replacement = imp_implementationWithBlock(^(id owner) { restore(owner); ((void (*)(id, SEL))original)(owner, selector); });
    DyyinPlaybackInstall(cls, selector, replacement, &original, key);
}
static BOOL DyyinOwnsLockCompletion(id owner) {
    for (DyyinPressGestureFrame *frame = DyyinPressGestureStack; frame; frame = frame->previous) {
        DyyinPressStateV103 *state = (__bridge DyyinPressStateV103 *)frame->state;
        if (state.accepted && state.session.active && DyyinSpeedStateCurrent(state) &&
            (state.owner == owner || DyyinRead(state.owner, @"lockSpeedContainer") == owner || DyyinPressOwner(owner) == state.owner)) return YES;
    }
    return NO;
}
static void DyyinInstallLockEnd(NSString *name, BOOL withGesture) {
    Class cls = NSClassFromString(name);
    SEL selector = NSSelectorFromString(withGesture ? @"handleLongPressLockedDoubleSpeedEnded:gesture:" : @"handleLongPressLockedDoubleSpeedEnded:");
    NSString *key = [name stringByAppendingFormat:@".%@", NSStringFromSelector(selector)];
    if ([DyyinPlaybackInstalled containsObject:key] || !DyyinPlaybackSignature(cls, selector, 'v', withGesture ? "{@" : "{")) return;
    char pointType[64] = {0}; method_getArgumentType(class_getInstanceMethod(cls, selector), 2, pointType, sizeof(pointType));
    if (strcmp(pointType, @encode(CGPoint))) return;
    __block IMP original = NULL; IMP replacement;
    // 外层原生手势仍会收尾；只替换它写死的 2x/1x 提交。
    if (withGesture) replacement = imp_implementationWithBlock(^(id owner, CGPoint point, id gesture) {
        if (!DyyinOwnsLockCompletion(owner)) ((void (*)(id, SEL, CGPoint, id))original)(owner, selector, point, gesture);
    });
    else replacement = imp_implementationWithBlock(^(id owner, CGPoint point) {
        if (!DyyinOwnsLockCompletion(owner)) ((void (*)(id, SEL, CGPoint))original)(owner, selector, point);
    });
    DyyinPlaybackInstall(cls, selector, replacement, &original, key);
}
static BOOL DyyinIsLockFeedback(id text) {
    return [text isKindOfClass:NSString.class] && ([text containsString:@"倍速"] || [text containsString:@"速度"]) &&
        ([text containsString:@"取消"] || [text containsString:@"恢复"] || [text containsString:@"固定"] || [text containsString:@"锁定"]);
}
static void DyyinInstallSpeedHintHooks(void) {
    Class cls = NSClassFromString(@"AFDFastSpeedView");
    SEL update = NSSelectorFromString(@"updateSpeedLockBottomWithText:Type:");
    NSString *key = @"AFDFastSpeedView.speedLockHint";
    if (![DyyinPlaybackInstalled containsObject:key] && DyyinPlaybackSignature(cls, update, 'v', "@q")) {
        __block IMP original = NULL;
        IMP replacement = imp_implementationWithBlock(^(UIView *view, NSString *text, long long type) {
            ((void (*)(id, SEL, id, long long))original)(view, update, text, type);
            DyyinCorrectSpeedHint(view, DyyinBoundSpeedState(view));
        }); DyyinPlaybackInstall(cls, update, replacement, &original, key);
    }
    SEL layout = @selector(layoutSubviews); key = @"AFDFastSpeedView.speedLockLayout";
    if (![DyyinPlaybackInstalled containsObject:key] && DyyinPlaybackSignature(cls, layout, 'v', "")) {
        __block IMP original = NULL;
        IMP replacement = imp_implementationWithBlock(^(UIView *view) {
            ((void (*)(id, SEL))original)(view, layout);
            DyyinCorrectSpeedHint(view, DyyinBoundSpeedState(view));
        }); DyyinPlaybackInstall(cls, layout, replacement, &original, key);
    }
    for (NSString *name in @[@"AWEDSpeedPortraitContainer", @"AWEPlayInteractionSpeedController", @"AFDPureModePageLongPressFastSpeedController"]) {
        cls = NSClassFromString(name); SEL selector = NSSelectorFromString(@"showToastWithText:"); key = [name stringByAppendingString:@".speedLockFeedback"];
        if (![DyyinPlaybackInstalled containsObject:key] && DyyinPlaybackSignature(cls, selector, 'v', "@")) {
            __block IMP original = NULL;
            IMP replacement = imp_implementationWithBlock(^(id owner, NSString *text) {
                DyyinPressStateV103 *state = DyyinBoundSpeedState(owner);
                if (state && (state.accepted || state.settling) && DyyinIsLockFeedback(text)) return;
                ((void (*)(id, SEL, id))original)(owner, selector, text);
            }); DyyinPlaybackInstall(cls, selector, replacement, &original, key);
        }
    }
    cls = NSClassFromString(@"AWEDSpeedPortraitContainer");
    SEL refresh = NSSelectorFromString(@"updateFastSpeedView:"); key = @"AWEDSpeedPortraitContainer.speedLockRefresh";
    if (![DyyinPlaybackInstalled containsObject:key] && DyyinPlaybackSignature(cls, refresh, 'v', "d")) {
        __block IMP original = NULL;
        IMP replacement = imp_implementationWithBlock(^(id owner, double rate) {
            DyyinPressStateV103 *state = DyyinBoundSpeedState(owner);
            ((void (*)(id, SEL, double))original)(owner, refresh, DyyinPreferredSpeed(owner, rate));
            DyyinRefreshSpeedHint(state);
        }); DyyinPlaybackInstall(cls, refresh, replacement, &original, key);
    }
}

static id DyyinPlaybackModel(id owner) {
    return DyyinRead(owner, @"model") ?: DyyinRead(owner, @"awemeModel");
}
static id DyyinPlaybackPlayer(id owner) {
    return DyyinRead(owner, @"playerController") ?: DyyinRead(owner, @"playerViewController");
}
static BOOL DyyinPlaybackEndVideo(id model) {
    return model && DyyinRead(model, @"video") && !DyyinRead(model, @"liveStreamURL") && ![DyyinRead(model, @"isLive") boolValue];
}
// 同一底层播放器的多层控制器共享一次结束状态。先建立状态再调用原方法，
// 才能识别原方法内部的自动 play/replay，并让 reset / 用户继续使整个旧状态失效。
static DyyinPlaybackEndStateV103 *DyyinEndState(id owner, BOOL create) {
    id model = DyyinPlaybackModel(owner), player = DyyinPlaybackPlayer(owner);
    if (!model) return nil;
    id anchor = player ?: owner;
    @synchronized (DyyinPlaybackEndStateV103.class) {
        DyyinPlaybackEndStateV103 *token = objc_getAssociatedObject(anchor, &DyyinEndTokenKey);
        unsigned long epoch = atomic_load_explicit(&DyyinEndEpoch, memory_order_relaxed);
        if (token && (token.cancelled || token.model != model || token.player != player || token.epoch != epoch)) {
            if (create) token.cancelled = YES;
            token = nil;
        }
        if (!token && create) {
            token = [DyyinPlaybackEndStateV103 new]; token.model = model; token.player = player; token.epoch = epoch;
            objc_setAssociatedObject(anchor, &DyyinEndTokenKey, token, OBJC_ASSOCIATION_RETAIN);
        }
        if (token && create) objc_setAssociatedObject(owner, &DyyinEndTokenKey, token, OBJC_ASSOCIATION_RETAIN);
        return token;
    }
}
static void DyyinInvalidateEnd(id owner, BOOL continuing) {
    @synchronized (DyyinPlaybackEndStateV103.class) {
        DyyinPlaybackEndStateV103 *local = objc_getAssociatedObject(owner, &DyyinEndTokenKey);
        DyyinPlaybackEndStateV103 *shared = DyyinEndState(owner, NO);
        if (local && (!continuing || !DyyinPlaybackFrameContainsObject(DyyinEndStack, (__bridge const void *)local))) local.cancelled = YES;
        if (shared && shared != local && (!continuing || !DyyinPlaybackFrameContainsObject(DyyinEndStack, (__bridge const void *)shared))) shared.cancelled = YES;
    }
}
static BOOL DyyinPlaybackVisible(id owner) {
    if (!NSThread.isMainThread || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        [objc_getAssociatedObject(owner,&DyyinEndHiddenKey) boolValue]) return NO;
    UIViewController *controller=[owner isKindOfClass:UIViewController.class] ? owner :
        (DyyinRead(owner,@"viewController") ?: DyyinRead(owner,@"playerViewController"));
    if (![controller isKindOfClass:UIViewController.class] || !controller.isViewLoaded ||
        !controller.viewIfLoaded.window || controller.viewIfLoaded.window!=DyyinActiveWindow() ||
        controller.isBeingDismissed || controller.isMovingFromParentViewController ||
        [objc_getAssociatedObject(controller,&DyyinEndHiddenKey) boolValue]) return NO;
    UIViewController *top=DyyinTopController();
    if (!top || ![controller.viewIfLoaded isDescendantOfView:top.viewIfLoaded]) return NO;
    for (UIView *view=controller.viewIfLoaded;view;view=view.superview) if (view.hidden || view.alpha<.01) return NO;
    for (UIViewController *page=controller;page;page=page.parentViewController) {
        if (page.presentedViewController || [objc_getAssociatedObject(page,&DyyinEndHiddenKey) boolValue]) return NO;
        id current=DyyinRead(page,@"currentAweme") ?: DyyinRead(page,@"currentModel");
        if (current && current!=DyyinPlaybackModel(owner)) return NO;
    }
    return YES;
}
static void DyyinReleaseEndUserPause(id owner) {
    DyyinPlaybackEndStateV103 *token=objc_getAssociatedObject(owner,&DyyinEndTokenKey);
    if (!token) token=DyyinEndState(owner,NO);
    id paused=token.pausedOwner;
    if (!NSThread.isMainThread || !token || token.cancelled || (!token.ownsUserPause && !token.ownsClickPause) || !paused ||
        DyyinPlaybackModel(paused)!=token.model || DyyinPlaybackPlayer(paused)!=token.player) return;

    SEL setter=NSSelectorFromString(@"setIsPausedByUserClick:");
    if (token.ownsUserPause && (DyyinPlaybackSignature([paused class],setter,'v',"B") || DyyinPlaybackSignature([paused class],setter,'v',"c")))
        ((void(*)(id,SEL,BOOL))objc_msgSend)(paused,setter,NO);
    setter=NSSelectorFromString(@"setPauseBySingleClick:");
    if (token.ownsClickPause && (DyyinPlaybackSignature([paused class],setter,'v',"B") || DyyinPlaybackSignature([paused class],setter,'v',"c")))
        ((void(*)(id,SEL,BOOL))objc_msgSend)(paused,setter,NO);
    token.ownsUserPause=NO;token.ownsClickPause=NO;
}
static void DyyinPauseAtEnd(id owner,DyyinPlaybackEndStateV103 *token) {
    // 组件入口只有 pause；暂停图标和用户点按状态由同作品的可见 VC 管理。
    if (!DyyinPlaybackSignature([owner class], NSSelectorFromString(@"pauseWithAnimation"), 'v', "")) {
        id controller = DyyinRead(owner, @"playerViewController");
        if (controller && DyyinPlaybackModel(controller) == DyyinPlaybackModel(owner) &&
            DyyinPlaybackPlayer(controller) == DyyinPlaybackPlayer(owner) && DyyinPlaybackVisible(controller)) owner = controller;
    }
    id clickBefore=DyyinRead(owner,@"pauseBySingleClick");
    SEL paused = NSSelectorFromString(@"setIsPausedByUserClick:");
    Method setter = class_getInstanceMethod([owner class], paused);
    if (setter) {
        NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(setter)];
        if (signature.numberOfArguments == 3 && signature.methodReturnType[0] == 'v' && strchr("Bc", [signature getArgumentTypeAtIndex:2][0])) {
            id wasPaused=DyyinRead(owner,@"isPausedByUserClick");
            if (wasPaused && ![wasPaused boolValue]) { token.pausedOwner=owner;token.ownsUserPause=YES; }
            ((void (*)(id, SEL, BOOL))objc_msgSend)(owner, paused, YES);
        }
    }
    SEL pause = NSSelectorFromString(@"pause");
    if (DyyinPlaybackSignature([owner class], pause, 'B', "")) ((BOOL (*)(id, SEL))objc_msgSend)(owner, pause);
    else if (DyyinPlaybackSignature([owner class], pause, 'v', "")) ((void (*)(id, SEL))objc_msgSend)(owner, pause);
    SEL animation = NSSelectorFromString(@"pauseWithAnimation");
    if (![DyyinRead(owner, @"pauseBySingleClick") boolValue] && DyyinPlaybackSignature([owner class], animation, 'v', ""))
        ((void (*)(id, SEL))objc_msgSend)(owner, animation);
    if (clickBefore && ![clickBefore boolValue] && [DyyinRead(owner,@"pauseBySingleClick") boolValue]) {
        token.pausedOwner=owner;token.ownsClickPause=YES;
        objc_setAssociatedObject(owner,&DyyinEndTokenKey,token,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static void DyyinQueueEndPause(id owner, DyyinPlaybackEndStateV103 *token) {
    if (!token || token.cancelled) return;
    __weak id weakOwner = owner;
    dispatch_block_t pause = ^{
        id current = weakOwner;
        if (!current || token.cancelled || !atomic_load_explicit(&DyyinStopAtEnd, memory_order_relaxed) ||
            token.epoch != atomic_load_explicit(&DyyinEndEpoch, memory_order_relaxed) ||
            objc_getAssociatedObject(current, &DyyinEndTokenKey) != token || !DyyinPlaybackEndVideo(token.model) ||
            DyyinPlaybackModel(current) != token.model || DyyinPlaybackPlayer(current) != token.player || !DyyinPlaybackVisible(current)) return;
        DyyinPauseAtEnd(current,token);
    };
    if (NSThread.isMainThread) pause();
    dispatch_async(dispatch_get_main_queue(), pause);
}
static void DyyinInstallEndInvalidation(NSString *name, NSString *method) {
    Class cls = NSClassFromString(name); SEL selector = NSSelectorFromString(method); NSString *key = [name stringByAppendingFormat:@".%@", method];
    BOOL boolArgument = [method isEqual:@"play:"], playing = [method isEqual:@"play"] || boolArgument;
    BOOL objectArgument = [method hasPrefix:@"set"], continuing = playing || [method isEqual:@"playWithAnimation"] || [method isEqual:@"resumePlayVideo"];
    const char *arguments = objectArgument ? "@" : boolArgument ? (DyyinPlaybackSignature(cls, selector, 'B', "B") ? "B" : "c") : "";
    if ([DyyinPlaybackInstalled containsObject:key] || !DyyinPlaybackSignature(cls, selector, playing ? 'B' : 'v', arguments)) return;
    __block IMP original = NULL; IMP replacement;
    if (boolArgument) replacement = imp_implementationWithBlock(^BOOL(id owner, BOOL value) {
        const void *hook = (__bridge const void *)key;
        if (DyyinPlaybackFrameContains(DyyinPlaybackStack, (__bridge const void *)owner, hook)) return NO;
        DyyinPlaybackFrame frame = {(__bridge const void *)owner, hook, DyyinPlaybackStack}; DyyinPlaybackStack = &frame;
        DyyinInvalidateEnd(owner, YES);
        @try { return ((BOOL (*)(id,SEL,BOOL))original)(owner,selector,value); }
        @finally { DyyinPlaybackStack = frame.previous; }
    });
    else if (playing) replacement = imp_implementationWithBlock(^BOOL(id owner) {
        const void *hook = (__bridge const void *)key;
        if (DyyinPlaybackFrameContains(DyyinPlaybackStack, (__bridge const void *)owner, hook)) return NO;
        DyyinPlaybackFrame frame = {(__bridge const void *)owner, hook, DyyinPlaybackStack}; DyyinPlaybackStack = &frame;
        DyyinInvalidateEnd(owner, YES);
        @try { return ((BOOL (*)(id,SEL))original)(owner,selector); }
        @finally { DyyinPlaybackStack = frame.previous; }
    });
    else if (objectArgument) replacement = imp_implementationWithBlock(^(id owner, id model) {
        const void *hook = (__bridge const void *)key;
        if (DyyinPlaybackFrameContains(DyyinPlaybackStack, (__bridge const void *)owner, hook)) return;
        DyyinPlaybackFrame frame = {(__bridge const void *)owner, hook, DyyinPlaybackStack}; DyyinPlaybackStack = &frame;
        DyyinReleaseEndUserPause(owner);
        DyyinInvalidateEnd(owner, NO);
        @try { ((void (*)(id,SEL,id))original)(owner,selector,model); }
        @finally { DyyinPlaybackStack = frame.previous; }
    });
    else replacement = imp_implementationWithBlock(^(id owner) {
        const void *hook = (__bridge const void *)key;
        if (DyyinPlaybackFrameContains(DyyinPlaybackStack, (__bridge const void *)owner, hook)) return;
        DyyinPlaybackFrame frame = {(__bridge const void *)owner, hook, DyyinPlaybackStack}; DyyinPlaybackStack = &frame;
        if (!continuing) DyyinReleaseEndUserPause(owner);
        DyyinInvalidateEnd(owner, continuing);
        @try { ((void (*)(id,SEL))original)(owner,selector); }
        @finally { DyyinPlaybackStack = frame.previous; }
    });
    DyyinPlaybackInstall(cls, selector, replacement, &original, key);
}
static void DyyinInstallEndLifecycle(NSString *name,NSString *method,BOOL hidden) {
    Class cls=NSClassFromString(name);SEL selector=NSSelectorFromString(method);
    NSString *key=[name stringByAppendingFormat:@".%@",method];
    BOOL argument=[method hasSuffix:@":"];
    if ([DyyinPlaybackInstalled containsObject:key] ||
        !(DyyinPlaybackSignature(cls,selector,'v',argument ? "B" : "") ||
          (argument && DyyinPlaybackSignature(cls,selector,'v',"c")))) return;
    void (^invalidate)(id)=^(id owner) {
        DyyinReleaseEndUserPause(owner);
        DyyinInvalidateEnd(owner,NO);
        objc_setAssociatedObject(owner,&DyyinEndHiddenKey,@(hidden),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    };
    __block IMP original=NULL;IMP replacement;
    if (argument) replacement=imp_implementationWithBlock(^(id owner,BOOL animated) {
        invalidate(owner);
        ((void(*)(id,SEL,BOOL))original)(owner,selector,animated);
    });
    else replacement=imp_implementationWithBlock(^(id owner) {
        invalidate(owner);
        ((void(*)(id,SEL))original)(owner,selector);
    });
    DyyinPlaybackInstall(cls,selector,replacement,&original,key);
}
static void DyyinInstallReplayGuard(NSString *name) {
    Class cls = NSClassFromString(name); SEL selector = NSSelectorFromString(@"replay"); NSString *key = [name stringByAppendingString:@".replay"];
    if ([DyyinPlaybackInstalled containsObject:key] || !DyyinPlaybackSignature(cls, selector, 'v', "")) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id owner) {
        const void *hook = (__bridge const void *)key;
        if (DyyinPlaybackFrameContains(DyyinPlaybackStack, (__bridge const void *)owner, hook)) return;
        DyyinPlaybackFrame frame = {(__bridge const void *)owner, hook, DyyinPlaybackStack}; DyyinPlaybackStack = &frame;
        DyyinPlaybackEndStateV103 *token = DyyinEndState(owner, NO);
        BOOL automatic = DyyinPlaybackFrameContainsObject(DyyinEndStack, (__bridge const void *)token);
        id anchor = DyyinPlaybackPlayer(owner) ?: owner;
        DyyinPlaybackFrame replay = {automatic ? NULL : (__bridge const void *)anchor, hook, DyyinReplayStack}; DyyinReplayStack = &replay;
        DyyinInvalidateEnd(owner, automatic);
        @try { ((void (*)(id, SEL))original)(owner, selector); }
        @finally { DyyinReplayStack = replay.previous; DyyinPlaybackStack = frame.previous; }
    });
    DyyinPlaybackInstall(cls, selector, replacement, &original, key);
}
static void DyyinInstallEndHook(NSString *name, NSString *method) {
    Class cls = NSClassFromString(name); SEL selector = NSSelectorFromString(method); NSString *key = [name stringByAppendingFormat:@".%@", method];
    if ([DyyinPlaybackInstalled containsObject:key] || !DyyinPlaybackSignature(cls, selector, 'v', "@")) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id owner, id callbackPlayer) {
        const void *hook = (__bridge const void *)key;
        if (DyyinPlaybackFrameContains(DyyinPlaybackStack, (__bridge const void *)owner, hook)) return;
        DyyinPlaybackFrame frame = {(__bridge const void *)owner, hook, DyyinPlaybackStack}; DyyinPlaybackStack = &frame;
        id anchor = DyyinPlaybackPlayer(owner) ?: owner;
        BOOL currentPlayer=callbackPlayer && callbackPlayer==DyyinPlaybackPlayer(owner);
        BOOL requested = currentPlayer && atomic_load_explicit(&DyyinStopAtEnd, memory_order_relaxed) &&
            (!NSThread.isMainThread || DyyinPlaybackVisible(owner)) &&
            !DyyinPlaybackFrameContainsObject(DyyinReplayStack, (__bridge const void *)anchor) && DyyinPlaybackEndVideo(DyyinPlaybackModel(owner));
        DyyinPlaybackEndStateV103 *token = requested ? DyyinEndState(owner, ![method isEqual:@"playerWillStartNextLoopFinished:"]) : nil;
        // Finished 只是已有结束事务的补偿，不能把用户 replay 重新解释为结束。
        if (token) objc_setAssociatedObject(owner, &DyyinEndTokenKey, token, OBJC_ASSOCIATION_RETAIN);
        DyyinPlaybackFrame end = {(__bridge const void *)token, hook, DyyinEndStack}; DyyinEndStack = &end;
        @try { ((void (*)(id, SEL, id))original)(owner, selector, callbackPlayer); }
        @finally {
            DyyinEndStack = end.previous; DyyinPlaybackStack = frame.previous;
            DyyinQueueEndPause(owner, token);
        }
    });
    DyyinPlaybackInstall(cls, selector, replacement, &original, key);
}
static void DyyinPlaybackReload(void) {
    BOOL stop = DyyinBool(@"playback.stopAtEnd") && !DyyinBool(@"autoPlay.enabled");
    if (atomic_exchange_explicit(&DyyinStopAtEnd, stop, memory_order_relaxed) != stop)
        atomic_fetch_add_explicit(&DyyinEndEpoch, 1, memory_order_relaxed);
    double stored = DyyinNumber(@"playback.longPressRate"), rate = DyyinPlaybackRate(stored);
    if (!isfinite(stored) || stored != rate) [DyyinPreferences() setDouble:rate forKey:@"playback.longPressRate"];
    double previousRate = atomic_exchange_explicit(&DyyinLongPressRate, rate, memory_order_relaxed);
    BOOL enabled = DyyinBool(@"playback.longPressEnabled"); atomic_store_explicit(&DyyinLongPressEnabled, enabled, memory_order_relaxed);
    if (!enabled || fabs(previousRate-rate) > .001) {
        for (id owner in DyyinPressOwners.allObjects) DyyinRestorePress(owner);
        DyyinDismissToast(@"playback");
    }
}
void DyyinInstallPlaybackHooks(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallPlaybackHooks(); }); return; }
    static dispatch_once_t once; dispatch_once(&once, ^{
        DyyinPlaybackInstalled = [NSMutableSet set]; DyyinPressOwners = [NSHashTable weakObjectsHashTable]; DyyinPlaybackReload();
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key = note.userInfo[@"key"]; if (!key.length || [key hasPrefix:@"playback."] || [key isEqual:@"autoPlay.enabled"]) DyyinPlaybackReload();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            atomic_fetch_add_explicit(&DyyinEndEpoch,1,memory_order_relaxed);
            for (id owner in DyyinPressOwners.allObjects) DyyinRestorePress(owner);
        }];
    });
    if (DyyinBool(@"playback.longPressEnabled")) {
        DyyinInstallRateGetter(@"AWEDSpeedBasicConfig", @"longPressSpeed", NO);
        DyyinInstallRateGetter(@"AFDLongPressFastSpeedHelper", @"longPressFastSpeedValue", YES);
        DyyinInstallRateGetter(@"AWEDSpeedPortraitContainer", @"longPressSpeedValue", NO);
        DyyinInstallRateGetter(@"AWEDSpeedLockSpeedContainer", @"longPressSpeedValue", NO);
        for (NSString *name in @[@"AWEDSpeedCoreContainer", @"AWEPlayInteractionSpeedController", @"AFDPureModePageLongPressFastSpeedController"]) {
            DyyinInstallRateGetter(name, @"longPressFastSpeedValue", NO);
            DyyinInstallGesture(name, [name isEqual:@"AWEDSpeedCoreContainer"] ? @"handleFastSpeed:" : @"handleLongPressFastSpeed:");
            DyyinInstallRestore(name, @"setData:", YES); DyyinInstallRestore(name, @"reset", NO); DyyinInstallRestore(name, @"viewWillDisappear", NO);
        }
        for (NSString *name in @[@"AWEDSpeedLockSpeedContainer", @"AWEPlayInteractionSpeedController", @"AFDPureModePageLongPressFastSpeedController"])
            DyyinInstallLockEnd(name, ![name isEqualToString:@"AFDPureModePageLongPressFastSpeedController"]);
        DyyinInstallSpeedHintHooks();
        DyyinInstallRestore(@"AWEDPlayerSpeedController", @"setData:", YES);
        DyyinInstallRestore(@"AWEDPlayerSpeedController", @"reset", NO);
        DyyinInstallRestore(@"AWEDPlayerSpeedController", @"viewWillDisappear", NO);
    }
    if (DyyinBool(@"playback.stopAtEnd")) {
        for (NSString *name in @[@"AWEDPlayerVideoController", @"AWEDPlayerVideoController_Merge", @"AWEDPlayerViewController", @"AWEDPlayerViewController_Merge", @"AWEDPlayerFeedPlayerViewController", @"AWEAwemePlayVideoViewController", @"AWEPlayVideoViewController", @"AWEDPlayerComponentVideoPlayer"]) {
            DyyinInstallReplayGuard(name);
            for (NSString *method in @[@"viewWillDisappear:",@"viewDidDisappear:",@"viewWillDisappear"])
                DyyinInstallEndLifecycle(name,method,YES);
            for (NSString *method in @[@"viewWillAppear:",@"viewDidAppear:",@"willDisplay"])
                DyyinInstallEndLifecycle(name,method,NO);
            for (NSString *method in @[@"play", @"play:", @"playWithAnimation", @"resumePlayVideo", @"setModel:", @"setPlayerController:", @"setPlayerViewController:", @"reset", @"resetForReuse", @"resetForTransition"]) DyyinInstallEndInvalidation(name,method);
            for (NSString *method in @[@"playerWillLoopPlaying:", @"playerWillStartNextLoop:", @"playerWillStartNextLoopFinished:"]) DyyinInstallEndHook(name, method);
        }
    }
}
