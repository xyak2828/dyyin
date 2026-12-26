// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinPlayback.h"
#import "DyyinCore.h"
#import "DyyinPlaybackPolicy.h"

static BOOL DyyinDefaultEnabled;
static double DyyinDefaultSpeed = 1.25;
static NSHashTable *DyyinDefaultOwners;
static NSMutableSet *DyyinDefaultHooks;
static char DyyinDefaultStateKey;
static _Thread_local DyyinPlaybackFrame *DyyinDefaultStack;

@interface DyyinDefaultSpeedStateV103 : NSObject
@property(nonatomic, weak) id model;
@property(nonatomic) double before;
@property(nonatomic) double applied;
@property(nonatomic) BOOL owned;
@property(nonatomic) NSUInteger generation;
@end
@implementation DyyinDefaultSpeedStateV103 @end

static BOOL DyyinDefaultSignature(Class cls, SEL selector, char result, const char *arguments) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char type[64]; method_getReturnType(method, type, sizeof(type));
    if (type[0] != result) return NO;
    for (unsigned i = 0; arguments[i]; i++) {
        method_getArgumentType(method, i + 2, type, sizeof(type));
        if (arguments[i] == 'B' ? (type[0] != 'B' && type[0] != 'c') : type[0] != arguments[i]) return NO;
    }
    return YES;
}
static BOOL DyyinDefaultPressActive(id owner) {
    return [DyyinRead(owner, @"isInLongPressSpeed") boolValue] ||
        [DyyinRead(DyyinRead(owner, @"speedContainer"), @"isInLongPressFastSpeed") boolValue] ||
        DyyinPlaybackHasNativeLock(owner);
}
static BOOL DyyinDefaultVideo(id model) {
    id images = DyyinRead(model, @"images"), albums = DyyinRead(model, @"albumImages");
    return model && DyyinRead(model, @"video") && !DyyinRead(model, @"liveStreamURL") &&
        !([images isKindOfClass:NSArray.class] && [images count]) && !([albums isKindOfClass:NSArray.class] && [albums count]);
}
static BOOL DyyinDefaultVisible(id owner) {
    UIView *view = DyyinRead(owner, @"view");
    return UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        [view isKindOfClass:UIView.class] && view.window && !view.hidden;
}
static double DyyinDefaultRead(id owner) {
    if (!DyyinDefaultSignature([owner class], @selector(playbackRate), 'f', "")) return NAN;
    return ((float (*)(id,SEL))objc_msgSend)(owner,@selector(playbackRate));
}
static void DyyinDefaultWrite(id owner, double speed) {
    if (DyyinDefaultSignature([owner class], NSSelectorFromString(@"setPlaybackRate:"), 'v', "f"))
        ((void (*)(id,SEL,float))objc_msgSend)(owner,NSSelectorFromString(@"setPlaybackRate:"),(float)speed);
}
static void DyyinDefaultRestore(id owner) {
    DyyinDefaultSpeedStateV103 *state = objc_getAssociatedObject(owner, &DyyinDefaultStateKey);
    if (!state.owned || DyyinDefaultPressActive(owner)) return;
    BOOL same = state.model && state.model == DyyinRead(owner, @"awemeModel");
    state.owned = NO;
    if (same && fabs(DyyinDefaultRead(owner) - state.applied) < .01) DyyinDefaultWrite(owner, state.before);
}
double DyyinDefaultRestoreSpeed(id owner, double speed) {
    if (!NSThread.isMainThread) return speed;
    id target = DyyinRead(owner, @"playerProvider") ?: owner;
    DyyinDefaultSpeedStateV103 *state = objc_getAssociatedObject(target, &DyyinDefaultStateKey);
    if (!state.owned || !state.model || state.model != DyyinRead(target, @"awemeModel") || fabs(speed-state.applied) >= .01) return speed;
    if (DyyinDefaultEnabled) { state.applied = DyyinDefaultSpeed; return DyyinDefaultSpeed; }
    state.owned = NO; return state.before;
}
static void DyyinDefaultApply(id owner, DyyinDefaultSpeedStateV103 *state, id model, NSUInteger generation, unsigned retries) {
    if (state.generation != generation || DyyinRead(owner, @"awemeModel") != model) return;
    if (!DyyinDefaultEnabled) { DyyinDefaultRestore(owner); return; }
    if (!DyyinDefaultRateAllowed(YES, DyyinDefaultVideo(model), DyyinDefaultVisible(owner), DyyinDefaultPressActive(owner))) return;
    double current = DyyinDefaultRead(owner);
    if (!isfinite(current) || current <= 0 || current > 8) return;
    if (state.model != model) { state.model = model; state.owned = NO; }
    if (fabs(current-DyyinDefaultSpeed) >= .001) {
        if (!state.owned) state.before = current;
        state.owned = YES; state.applied = DyyinDefaultSpeed;
        DyyinDefaultWrite(owner, DyyinDefaultSpeed);
    }
    if (retries) {
        __weak id weakOwner = owner;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            id currentOwner = weakOwner;
            if (currentOwner) DyyinDefaultApply(currentOwner, state, model, generation, retries-1);
        });
    }
}
static void DyyinDefaultSchedule(id owner) {
    if (!NSThread.isMainThread || !DyyinDefaultEnabled) return;
    DyyinDefaultSpeedStateV103 *state = objc_getAssociatedObject(owner, &DyyinDefaultStateKey);
    if (!state) { state = [DyyinDefaultSpeedStateV103 new]; objc_setAssociatedObject(owner, &DyyinDefaultStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    [DyyinDefaultOwners addObject:owner];
    id model = DyyinRead(owner, @"awemeModel"); NSUInteger generation = ++state.generation;
    if (!DyyinDefaultVideo(model)) return;
    __weak id weakOwner = owner;
    dispatch_async(dispatch_get_main_queue(), ^{
        id current = weakOwner; if (current) DyyinDefaultApply(current, state, model, generation, 1);
    });
}
static void DyyinDefaultReload(void) {
    DyyinDefaultEnabled = DyyinBool(@"playback.defaultEnabled"); DyyinDefaultSpeed = DyyinPlaybackRate(DyyinNumber(@"playback.defaultRate"));
    for (id owner in DyyinDefaultOwners.allObjects) {
        DyyinDefaultSpeedStateV103 *state = objc_getAssociatedObject(owner, &DyyinDefaultStateKey); state.generation++;
        if (DyyinDefaultEnabled) DyyinDefaultSchedule(owner); else DyyinDefaultRestore(owner);
    }
}
static void DyyinDefaultInstall(NSString *name, NSString *arguments) {
    Class cls = NSClassFromString(@"AWEDPlayerSpeedController"); SEL selector = NSSelectorFromString(name);
    if ([DyyinDefaultHooks containsObject:name] || !DyyinDefaultSignature(cls, selector, 'v', arguments.UTF8String)) return;
    __block IMP original = NULL;
    void (^perform)(id, id, BOOL) = ^(id owner, id argument, BOOL flag) {
        const void *hook = (__bridge const void *)name;
        if (DyyinPlaybackFrameContains(DyyinDefaultStack, (__bridge const void *)owner, hook)) return;
        DyyinPlaybackFrame frame = {(__bridge const void *)owner, hook, DyyinDefaultStack}; DyyinDefaultStack = &frame;
        @try {
            if ([arguments isEqual:@"@B"]) ((void (*)(id,SEL,id,BOOL))original)(owner,selector,argument,flag);
            else if (arguments.length) ((void (*)(id,SEL,id))original)(owner,selector,argument);
            else ((void (*)(id,SEL))original)(owner,selector);
        } @finally { DyyinDefaultStack = frame.previous; }
        if (!NSThread.isMainThread) return;
        if ([name isEqual:@"viewWillDisappear"] || [name isEqual:@"reset"]) {
            DyyinDefaultSpeedStateV103 *state = objc_getAssociatedObject(owner, &DyyinDefaultStateKey); state.generation++;
            DyyinDefaultRestore(owner); return;
        }
        if ([name isEqual:@"handleLongPressFastSpeed:"]) {
            if (![argument isKindOfClass:UIGestureRecognizer.class]) return;
            UIGestureRecognizerState value = [(UIGestureRecognizer *)argument state];
            if (value != UIGestureRecognizerStateEnded && value != UIGestureRecognizerStateCancelled && value != UIGestureRecognizerStateFailed) return;
            if (!DyyinDefaultEnabled) { DyyinDefaultRestore(owner); return; }
        }
        if (![arguments isEqual:@"@B"] || flag) DyyinDefaultSchedule(owner);
    };
    IMP replacement;
    if ([arguments isEqual:@"@B"]) replacement = imp_implementationWithBlock(^(id owner, id player, BOOL playing) { perform(owner,player,playing); });
    else if (arguments.length) replacement = imp_implementationWithBlock(^(id owner,id data) { perform(owner,data,NO); });
    else replacement = imp_implementationWithBlock(^(id owner) { perform(owner,nil,NO); });
    BOOL installed = DyyinHook(cls,selector,replacement,&original);
    if (installed) [DyyinDefaultHooks addObject:name]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"抖音功能优化 默认倍速 / " stringByAppendingString:name],installed);
}
void DyyinInstallDefaultPlaybackHooks(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallDefaultPlaybackHooks(); }); return; }
    static dispatch_once_t once; dispatch_once(&once, ^{
        DyyinDefaultOwners = [NSHashTable weakObjectsHashTable]; DyyinDefaultHooks = [NSMutableSet set]; DyyinDefaultReload();
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key = note.userInfo[@"key"]; if (!key.length || [key hasPrefix:@"playback.default"]) DyyinDefaultReload();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            for (id owner in DyyinDefaultOwners.allObjects) { DyyinDefaultSpeedStateV103 *state = objc_getAssociatedObject(owner, &DyyinDefaultStateKey); state.generation++; }
        }];
    });
    for (NSString *name in @[@"viewDidLoad", @"viewWillAppear", @"viewWillDisappear", @"reset"]) DyyinDefaultInstall(name, @"");
    DyyinDefaultInstall(@"setData:", @"@"); DyyinDefaultInstall(@"onPlayerPlay:ifPlay:", @"@B");
    DyyinDefaultInstall(@"handleLongPressFastSpeed:", @"@");
}
