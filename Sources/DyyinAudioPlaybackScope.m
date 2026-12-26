// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinAudioPlaybackScope.h"
#import "DyyinCore.h"
#import "DyyinQuickSettings.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#import <time.h>

static atomic_uint_fast64_t DyyinAPGeneration=1, DyyinAPGrant, DyyinAPDeadline, DyyinAPResumeFloor;
static atomic_bool DyyinAPInterrupted, DyyinAPMediaLost, DyyinAPInactive, DyyinAPRegistration;
static NSHashTable *DyyinAPCreationPages;
static __weak id DyyinAPCurrent;
static NSString *DyyinAPReason=@"等待前台视频或非互动直播";
@interface DyyinAPOwnerV103 : NSObject { @public atomic_bool released; }
@property(nonatomic,weak) id owner;
@property(nonatomic) BOOL displayed;
@property(nonatomic) uint64_t evidence;
@end
@implementation DyyinAPOwnerV103
@end
static NSMutableArray<DyyinAPOwnerV103 *> *DyyinAPOwners;
static NSTimer *DyyinAPTimer;
static const NSUInteger DyyinAPOwnerLimit=32;
static BOOL DyyinAPOwnerOverflow;
static char DyyinAPOwnerLifetimeKey;
static atomic_bool DyyinAPCleanupPending;
static void DyyinAPRefresh(void);
static BOOL DyyinAPReconcileTimer(void);

@interface DyyinAPOwnerLifetimeV103 : NSObject
@property(nonatomic,weak) DyyinAPOwnerV103 *record;
@end
@implementation DyyinAPOwnerLifetimeV103
- (void)dealloc {
    DyyinAPOwnerV103 *record=_record;
    if (!record) return;
    atomic_store_explicit(&record->released,true,memory_order_release);
    DyyinAudioPlaybackScopeInvalidate();
    if (!atomic_exchange_explicit(&DyyinAPCleanupPending,true,memory_order_acq_rel))
        dispatch_async(dispatch_get_main_queue(),^{
            atomic_store_explicit(&DyyinAPCleanupPending,false,memory_order_release);
            DyyinAPReconcileTimer();
        });
}
@end
static void DyyinAPPruneOwners(void) {
    for (NSUInteger i=DyyinAPOwners.count;i>0;i--) {
        DyyinAPOwnerV103 *record=DyyinAPOwners[i-1];
        if (!record.owner || !record.displayed || atomic_load_explicit(&record->released,memory_order_acquire))
            [DyyinAPOwners removeObjectAtIndex:i-1];
    }
}
static BOOL DyyinAPReconcileTimer(void) {
    if (!NSThread.isMainThread) return NO;
    DyyinAPPruneOwners();
    double boost=DyyinNumber(@"playback.audioBoost");
    BOOL enabled=isfinite(boost) && boost>=30 && boost<=300 && floor(boost)==boost;
    BOOL active=UIApplication.sharedApplication.applicationState==UIApplicationStateActive &&
        !atomic_load_explicit(&DyyinAPInactive,memory_order_acquire);
    BOOL running=enabled && active && DyyinAPOwners.count && !DyyinAPOwnerOverflow &&
        !atomic_load_explicit(&DyyinAPInterrupted,memory_order_acquire) &&
        !atomic_load_explicit(&DyyinAPMediaLost,memory_order_acquire);
    if (!running) {
        [DyyinAPTimer invalidate];DyyinAPTimer=nil;
        atomic_store_explicit(&DyyinAPGrant,0,memory_order_release);
        DyyinAPCurrent=nil;
        DyyinAPReason=DyyinAPOwnerOverflow ? @"可见播放器过多，本次启动保持原声" :
            !enabled ? @"声音增强已关闭" : !active ? @"非前台，声音增强旁路" : @"等待前台视频或非互动直播";
        return NO;
    }
    if (!DyyinAPTimer) {
        DyyinAPTimer=[NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(__unused NSTimer *t){ DyyinAPRefresh(); }];
        [NSRunLoop.mainRunLoop addTimer:DyyinAPTimer forMode:NSRunLoopCommonModes];
    }
    return YES;
}
static uint64_t DyyinAPNow(void) {
    struct timespec t={0};
    if (clock_gettime(CLOCK_MONOTONIC,&t)!=0) return UINT64_MAX;
    return (uint64_t)t.tv_sec*1000000000ull+(uint64_t)t.tv_nsec;
}
void DyyinAudioPlaybackScopeInvalidate(void) {
    atomic_fetch_add_explicit(&DyyinAPGeneration,1,memory_order_acq_rel);
    atomic_store_explicit(&DyyinAPGrant,0,memory_order_release);
}
uint64_t DyyinAudioPlaybackScopeToken(void) {
    uint64_t token=atomic_load_explicit(&DyyinAPGrant,memory_order_acquire);
    if (!token || token!=atomic_load_explicit(&DyyinAPGeneration,memory_order_acquire) ||
        atomic_load_explicit(&DyyinAPInterrupted,memory_order_acquire) ||
        atomic_load_explicit(&DyyinAPMediaLost,memory_order_acquire) ||
        atomic_load_explicit(&DyyinAPInactive,memory_order_acquire) ||
        DyyinAPNow()>atomic_load_explicit(&DyyinAPDeadline,memory_order_acquire)) return 0;
    return token;
}
static id DyyinAPRead(id owner,NSString *key) {
    if (!owner || ![owner respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try { return [owner valueForKey:key]; } @catch (__unused NSException *e) { return nil; }
}
static BOOL DyyinAPTrue(id owner,NSString *key) {
    id value=DyyinAPRead(owner,key);
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}
static BOOL DyyinAPFalse(id owner,NSString *key) {
    id value=DyyinAPRead(owner,key);
    return [value isKindOfClass:NSNumber.class] && ![value boolValue];
}
static BOOL DyyinAPClass(id object,NSString *name) {
    Class cls=NSClassFromString(name); return cls && [object isKindOfClass:cls];
}
static BOOL DyyinAPVisible(UIView *view,UIWindow *window) {
    if (!view || view.window!=window || CGRectIsEmpty(view.bounds)) return NO;
    for (UIView *v=view;v;v=v.superview) if (v.hidden || v.alpha<0.99) return NO;
    CGRect rect=[view convertRect:view.bounds toView:window];
    CGRect visible=CGRectIntersection(rect,window.bounds);
    double area=rect.size.width*rect.size.height;
    return isfinite(area) && area>0 && !CGRectIsNull(visible) &&
        visible.size.width*visible.size.height>=area*0.60;
}
static BOOL DyyinAPExcludedPage(UIViewController *controller) {
    if (!controller) return NO;
    NSString *name=NSStringFromClass(controller.class);
    for (NSString *prefix in @[@"ACC",@"AWERecord",@"AWEEdit",@"AWEStudio",@"AWEIM",@"AWEVoIP",@"HTSVideo"])
        if ([name hasPrefix:prefix]) return YES;
    NSString *lower=name.lowercaseString;
    for (NSString *part in @[@"edit",@"record",@"voice",@"call",@"camera",@"capture",@"studio",@"compose",@"publish",@"draft",@"soundtrack",@"musicselect",@"musicpicker",@"shoot",@"karaoke"])
        if ([lower containsString:part]) return YES;
    return NO;
}
static BOOL DyyinAPForbidden(UIViewController *controller,UIWindow *window,unsigned depth,unsigned *remaining,BOOL *consumer) {
    if (!controller || !*remaining || depth>16) return YES;
    --*remaining;
    if (controller.presentedViewController || controller.isBeingDismissed || controller.isBeingPresented || DyyinAPExcludedPage(controller)) return YES;
    if (consumer && (DyyinAPClass(controller,@"AWEFeedCellViewController") || DyyinAPClass(controller,@"AWEFeedGeneralCellViewController") ||
        DyyinAPClass(controller,@"IESLiveAudienceViewController"))) *consumer=YES;
    for (UIViewController *child in controller.childViewControllers)
        if (child.isViewLoaded && child.view.window==window && !child.view.hidden && child.view.alpha>0.01 &&
            !CGRectIsEmpty(CGRectIntersection([child.view convertRect:child.view.bounds toView:window],window.bounds)) &&
            DyyinAPForbidden(child,window,depth+1,remaining,consumer)) return YES;
    return NO;
}
BOOL DyyinAudioPlaybackAllowsRegistration(void) {
    return atomic_load_explicit(&DyyinAPRegistration,memory_order_acquire) &&
        !atomic_load_explicit(&DyyinAPInactive,memory_order_acquire) &&
        !atomic_load_explicit(&DyyinAPInterrupted,memory_order_acquire) &&
        !atomic_load_explicit(&DyyinAPMediaLost,memory_order_acquire);
}
static BOOL DyyinAPPlaybackSession(AVAudioSession *session) {
    return [session.category isEqual:AVAudioSessionCategoryPlayback] && !session.otherAudioPlaying &&
        ([session.mode isEqual:AVAudioSessionModeDefault] || [session.mode isEqual:AVAudioSessionModeMoviePlayback]);
}
static void DyyinAPUpdateRegistration(void) {
    BOOL consumer=NO;
    UIApplication *app=UIApplication.sharedApplication;
    if (!DyyinAPCreationPages.allObjects.count && app.applicationState==UIApplicationStateActive && DyyinNumber(@"playback.audioBoost")>=30) {
        for (UIWindow *window in app.windows) if (window.isKeyWindow && !window.hidden && window.alpha>.01) {
            unsigned budget=128;
            // 输出可能先于画面创建。预接入不改变音量，增益仍需可见播放器。
            BOOL forbidden=DyyinAPForbidden(window.rootViewController,window,0,&budget,&consumer);
            consumer=!forbidden && (consumer || DyyinAPPlaybackSession(AVAudioSession.sharedInstance));
            break;
        }
    }
    atomic_store_explicit(&DyyinAPRegistration,consumer,memory_order_release);
}
static BOOL DyyinAPFeedAnchor(UIView *view) {

    unsigned budget=96;
    for (UIResponder *r=view;r && budget--;r=r.nextResponder)
        if (DyyinAPClass(r,@"AWEFeedCellViewController") || DyyinAPClass(r,@"AWEFeedGeneralCellViewController")) return YES;
    if ([view.nextResponder isKindOfClass:UIViewController.class]) {
        budget=32;
        for (UIViewController *c=(id)view.nextResponder;c && budget--;c=c.parentViewController)
            if (DyyinAPClass(c,@"AWEFeedCellViewController") || DyyinAPClass(c,@"AWEFeedGeneralCellViewController")) return YES;
    }
    return NO;
}
static void (^DyyinAPExit)(id);
void DyyinObserveMixPlayerExit(void (^handler)(id)) { DyyinAPExit=[handler copy]; }
static UIView *DyyinAPConsumerView(id owner,id __autoreleasing *identity) {
    *identity=nil;
    if (DyyinAPClass(owner,@"IESLivePlayerController")) {

        if (!DyyinAPTrue(owner,@"playStarted") || !DyyinAPFalse(owner,@"playPaused") ||
            !DyyinAPFalse(owner,@"isInteractRunning") || !DyyinAPFalse(owner,@"interrputed") ||
            !DyyinAPFalse(owner,@"muted") || !DyyinAPFalse(owner,@"shouldMuted") ||
            ![owner respondsToSelector:NSSelectorFromString(@"rtcPlayerController")] || DyyinAPRead(owner,@"rtcPlayerController")) return nil;
        id backend=DyyinAPRead(owner,@"tvlManager") ?: DyyinAPRead(owner,@"livePlayer");
        if (!DyyinAPTrue(backend,@"isPlaying")) return nil;
        id view=DyyinAPRead(owner,@"view");
        if (![view isKindOfClass:UIView.class]) return nil;
        *identity=backend;return view;
    }
    if (![owner isKindOfClass:UIViewController.class] || ![(UIViewController *)owner isViewLoaded]) return nil;
    id player=DyyinAPRead(owner,@"playerController");
    if (!player || DyyinAPTrue(owner,@"muted") || DyyinAPTrue(player,@"muted")) return nil;
    id playing=DyyinAPRead(owner,@"isPlaying") ?: DyyinAPRead(owner,@"audioIsPlaying") ?: DyyinAPRead(player,@"isPlaying");
    if (![playing isKindOfClass:NSNumber.class] || ![playing boolValue]) return nil;
    UIView *view=[(UIViewController *)owner view];
    if (!DyyinAPFeedAnchor(view)) return nil;
    *identity=player;return view;
}
id DyyinAudioMixCandidate(void) {
    if (!NSThread.isMainThread || DyyinAPOwnerOverflow || DyyinAPCreationPages.allObjects.count ||
        atomic_load(&DyyinAPInterrupted) || atomic_load(&DyyinAPMediaLost)) return nil;
    id candidate=nil;
    for (DyyinAPOwnerV103 *record in [DyyinAPOwners copy]) {
        id owner=record.owner, player=nil;
        if (!record.displayed || !owner) continue;
        UIView *view=DyyinAPConsumerView(owner,&player);
        UIWindow *window=view.window;
        if (!player || !record.evidence || record.evidence<atomic_load(&DyyinAPResumeFloor) || !window || !DyyinAPVisible(view,window)) continue;
        if (!window.isKeyWindow && UIApplication.sharedApplication.applicationState==UIApplicationStateActive) continue;
        unsigned budget=128;
        if (DyyinAPForbidden(window.rootViewController,window,0,&budget,NULL) || (candidate && player!=candidate)) return nil;
        candidate=player;
    }
    return candidate;
}
static void DyyinAPRefresh(void) {
    if (!NSThread.isMainThread) return;
    if (!DyyinAPReconcileTimer()) return;
    uint64_t generation=atomic_load_explicit(&DyyinAPGeneration,memory_order_acquire);
    AVAudioSession *session=AVAudioSession.sharedInstance;
    UIApplication *app=UIApplication.sharedApplication;
    NSString *reason=@"等待视频或直播恢复播放";
    BOOL safe=!DyyinAPCreationPages.allObjects.count && app.applicationState==UIApplicationStateActive &&
        !atomic_load_explicit(&DyyinAPInactive,memory_order_acquire) &&
        !atomic_load_explicit(&DyyinAPInterrupted,memory_order_acquire) &&
        !atomic_load_explicit(&DyyinAPMediaLost,memory_order_acquire) &&
        DyyinAPPlaybackSession(session);
    id selected=nil,selectedPlayback=nil;
    NSMapTable<UIWindow *,NSNumber *> *windowSafety=[NSMapTable strongToStrongObjectsMapTable];
    for (DyyinAPOwnerV103 *record in [DyyinAPOwners copy]) {
        id owner=record.owner;
        if (!owner) { [DyyinAPOwners removeObjectIdenticalTo:record]; continue; }

        if (!safe || !record.displayed || !record.evidence || record.evidence<atomic_load(&DyyinAPResumeFloor)) continue;
        id identity=nil;
        UIView *view=DyyinAPConsumerView(owner,&identity); UIWindow *window=view.window;

        if (!view) continue;
        reason=@"播放器所在窗口未激活或画面不可见";
        if (!window || !window.isKeyWindow || !DyyinAPVisible(view,window) ||
            ![app.windows containsObject:window] ||
            (window.windowScene && window.windowScene.activationState!=UISceneActivationStateForegroundActive)) continue;
        NSNumber *safeWindow=[windowSafety objectForKey:window];
        if (!safeWindow) {
            BOOL obscured=NO;
            for (UIWindow *other in app.windows)
                if (other!=window && !other.hidden && other.alpha>0.01 && other.windowLevel>=window.windowLevel &&
                    (other.userInteractionEnabled || DyyinAPExcludedPage(other.rootViewController)) &&
                    other.windowScene==window.windowScene) { obscured=YES; break; }
            unsigned budget=128;
            safeWindow=@(!obscured && !DyyinAPForbidden(window.rootViewController,window,0,&budget,NULL));
            [windowSafety setObject:safeWindow forKey:window];
        }
        if (!safeWindow.boolValue) { reason=@"其他窗口或页面遮挡，暂时保留原声"; continue; }
        record.evidence=generation;
        if (selected && selectedPlayback!=identity) { selected=nil;reason=@"多个消费播放器同时活动，保守旁路";break; }

        selected=owner;selectedPlayback=identity;
    }
    if (!selected) {
        atomic_store_explicit(&DyyinAPGrant,0,memory_order_release);
        DyyinAPCurrent=nil;
        DyyinAPReason=safe ? reason : DyyinAPCreationPages.allObjects.count ? @"拍摄、草稿或编辑中，保留原声" :
            session.otherAudioPlaying ? @"检测到其他音频，保留原声" : @"音频会话暂不适合增强";
        return;
    }
    if (generation!=atomic_load_explicit(&DyyinAPGeneration,memory_order_acquire)) return;
    if (DyyinAPCurrent!=selectedPlayback) {

        uint64_t next=generation+1;
        if (!atomic_compare_exchange_strong_explicit(&DyyinAPGeneration,&generation,next,memory_order_acq_rel,memory_order_acquire)) return;
        atomic_store_explicit(&DyyinAPGrant,0,memory_order_release);
        for (DyyinAPOwnerV103 *record in DyyinAPOwners) if (record.evidence==generation) record.evidence=next;
        generation=next;DyyinAPCurrent=selectedPlayback;
    }
    atomic_store_explicit(&DyyinAPRegistration,true,memory_order_release);
    DyyinAPReason=DyyinAPClass(selected,@"IESLivePlayerController") ? @"前台直播正在播放" : @"前台视频正在播放";
    atomic_store_explicit(&DyyinAPDeadline,DyyinAPNow()+250000000ull,memory_order_release);
    atomic_store_explicit(&DyyinAPGrant,generation,memory_order_release);
}

static void DyyinAPEvent(id owner,unsigned event) {
    if (!event || event==3) DyyinAudioPlaybackScopeInvalidate();
    if (!NSThread.isMainThread) return;
    DyyinAPPruneOwners();
    DyyinAPOwnerV103 *record=nil;
    for (DyyinAPOwnerV103 *r in DyyinAPOwners) if (r.owner==owner) { record=r;break; }
    if (DyyinAPExit && (!event || event==3) && record) {
        id backend=DyyinAPClass(owner,@"IESLivePlayerController") ?
            (DyyinAPRead(owner,@"tvlManager") ?: DyyinAPRead(owner,@"livePlayer")) : DyyinAPRead(owner,@"playerController");
        if (backend) DyyinAPExit(backend);
    }
    if (!event) {
        if (record) [DyyinAPOwners removeObjectIdenticalTo:record];
        DyyinAPOwnerLifetimeV103 *lifetime=objc_getAssociatedObject(owner,&DyyinAPOwnerLifetimeKey);
        lifetime.record=nil;
        objc_setAssociatedObject(owner,&DyyinAPOwnerLifetimeKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DyyinAPReconcileTimer();return;
    }
    if (!record) {

        if (event!=1) { DyyinAPReconcileTimer();return; }
        if (DyyinAPOwnerOverflow || DyyinAPOwners.count>=DyyinAPOwnerLimit) {

            DyyinAPOwnerOverflow=YES;DyyinAudioPlaybackScopeInvalidate();
            DyyinAPReconcileTimer();return;
        }
        record=[DyyinAPOwnerV103 new];record.owner=owner;atomic_init(&record->released,false);
        [DyyinAPOwners addObject:record];
        DyyinAPOwnerLifetimeV103 *lifetime=[DyyinAPOwnerLifetimeV103 new];lifetime.record=record;
        objc_setAssociatedObject(owner,&DyyinAPOwnerLifetimeKey,lifetime,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (event==1) record.displayed=YES;
    record.evidence=event==3 ? 0 : atomic_load_explicit(&DyyinAPGeneration,memory_order_acquire);
    if (event==1 || event==2) DyyinAPUpdateRegistration();
    if (event!=3) DyyinAPRefresh(); else DyyinAPReconcileTimer();
}
static void DyyinAPHook(Class cls,NSString *name,unsigned event) {
    SEL selector=NSSelectorFromString(name); Method method=class_getInstanceMethod(cls,selector);
    if (!method) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    const char *result=signature.methodReturnType;
    BOOL boolean=strcmp(result,@encode(BOOL))==0 || strcmp(result,"c")==0 || strcmp(result,"B")==0;
    BOOL noArgument=signature.numberOfArguments==2;
    BOOL flagArgument=signature.numberOfArguments==3 &&
        (strcmp([signature getArgumentTypeAtIndex:2],@encode(BOOL))==0 || strcmp([signature getArgumentTypeAtIndex:2],"c")==0);
    if ((!boolean && strcmp(result,"v")!=0) || (!noArgument && !flagArgument)) return;
    __block IMP original=NULL;IMP replacement;
    if (boolean && noArgument) replacement=imp_implementationWithBlock(^BOOL(id owner) {
        if (!event || event==3) DyyinAPEvent(owner,event);
        else if (NSThread.isMainThread) DyyinAPUpdateRegistration();
        BOOL value=((BOOL (*)(id,SEL))original)(owner,selector);
        if (event && event!=3) DyyinAPEvent(owner,event);return value;
    });
    else if (!boolean && noArgument) replacement=imp_implementationWithBlock(^(id owner) {
        if (!event || event==3) DyyinAPEvent(owner,event);
        else if (NSThread.isMainThread) DyyinAPUpdateRegistration();
        ((void (*)(id,SEL))original)(owner,selector);
        if (event && event!=3) DyyinAPEvent(owner,event);
    });
    else if (!boolean && flagArgument) replacement=imp_implementationWithBlock(^(id owner,BOOL flag) {
        if (!event || event==3) DyyinAPEvent(owner,event);
        else if (NSThread.isMainThread) DyyinAPUpdateRegistration();
        ((void (*)(id,SEL,BOOL))original)(owner,selector,flag);
        if (event && event!=3) DyyinAPEvent(owner,event);
    });
    else return;
    if (!DyyinHook(cls,selector,replacement,&original)) imp_removeBlock(replacement);
}
static void DyyinAPGuardLiveSetter(NSString *name,BOOL objectArgument) {
    Class cls=NSClassFromString(@"IESLivePlayerController");SEL selector=NSSelectorFromString(name);
    Method method=class_getInstanceMethod(cls,selector);if (!method) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (strcmp(signature.methodReturnType,"v") || signature.numberOfArguments!=3) return;
    const char *argument=[signature getArgumentTypeAtIndex:2];
    __block IMP original=NULL;IMP replacement;
    if (objectArgument && argument[0]=='@') replacement=imp_implementationWithBlock(^(id owner,id value) {
        if (value) DyyinAPEvent(owner,3);
        ((void (*)(id,SEL,id))original)(owner,selector,value);
        if (!value) DyyinAPEvent(owner,2);
    });
    else if (!objectArgument && (!strcmp(argument,@encode(BOOL)) || !strcmp(argument,"c"))) replacement=imp_implementationWithBlock(^(id owner,BOOL value) {
        if (value) DyyinAPEvent(owner,3);
        ((void (*)(id,SEL,BOOL))original)(owner,selector,value);
        if (!value) DyyinAPEvent(owner,2);
    });
    else return;
    if (!DyyinHook(cls,selector,replacement,&original)) imp_removeBlock(replacement);
}
static void DyyinAPObserveNavigation(SEL selector,BOOL entering,BOOL before) {
    Class cls=UIViewController.class;
    if (!class_getInstanceMethod(cls,selector)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIViewController *owner,BOOL animated) {
        if (NSThread.isMainThread && !DyyinAPExcludedPage(owner) && DyyinQuickOwnsController(owner)) {
            ((void (*)(id,SEL,BOOL))original)(owner,selector,animated);
            return;
        }
        if (before) {
            atomic_store_explicit(&DyyinAPRegistration,false,memory_order_release);
            if (entering && NSThread.isMainThread && DyyinAPExcludedPage(owner)) {
                [DyyinAPCreationPages addObject:owner];
                if (DyyinAPExit) DyyinAPExit(nil);
            }
            DyyinAPEvent(owner,0);
        }
        ((void (*)(id,SEL,BOOL))original)(owner,selector,animated);
        if (!before && NSThread.isMainThread) {
            if (!entering) [DyyinAPCreationPages removeObject:owner];
            DyyinAPUpdateRegistration();
        }
    });
    if (!DyyinHook(cls,selector,replacement,&original)) imp_removeBlock(replacement);
}
void DyyinInstallAudioPlaybackScope(void) {

    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallAudioPlaybackScope(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DyyinAPOwners=[NSMutableArray new];
        DyyinAPCreationPages=[NSHashTable weakObjectsHashTable];
        NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
        for (NSNotificationName name in @[AVAudioSessionInterruptionNotification,AVAudioSessionRouteChangeNotification,
            AVAudioSessionMediaServicesWereLostNotification,AVAudioSessionMediaServicesWereResetNotification,
            AVAudioSessionSilenceSecondaryAudioHintNotification,UIApplicationWillResignActiveNotification,UIApplicationDidEnterBackgroundNotification,UIApplicationDidBecomeActiveNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                if ([note.name isEqual:AVAudioSessionInterruptionNotification]) {
                    id type=note.userInfo[AVAudioSessionInterruptionTypeKey];
                    BOOL ended=[type isKindOfClass:NSNumber.class] && [type unsignedIntegerValue]==AVAudioSessionInterruptionTypeEnded;
                    atomic_store_explicit(&DyyinAPInterrupted,!ended,memory_order_release);
                }
                if ([note.name isEqual:AVAudioSessionMediaServicesWereLostNotification]) atomic_store(&DyyinAPMediaLost,true);
                if ([note.name isEqual:AVAudioSessionMediaServicesWereResetNotification]) atomic_store(&DyyinAPMediaLost,false);
                if ([note.name isEqual:UIApplicationWillResignActiveNotification] || [note.name isEqual:UIApplicationDidEnterBackgroundNotification]) atomic_store(&DyyinAPInactive,true);
                if ([note.name isEqual:UIApplicationDidBecomeActiveNotification]) atomic_store(&DyyinAPInactive,false);
                DyyinAudioPlaybackScopeInvalidate();
                if ([note.name isEqual:AVAudioSessionInterruptionNotification] ||
                    [note.name isEqual:AVAudioSessionMediaServicesWereLostNotification] ||
                    [note.name isEqual:AVAudioSessionMediaServicesWereResetNotification])
                    atomic_store(&DyyinAPResumeFloor,atomic_load(&DyyinAPGeneration));
                dispatch_async(dispatch_get_main_queue(),^{ DyyinAPUpdateRegistration(); DyyinAPRefresh(); });
            }];
        }
        [center addObserverForName:DyyinPreferencesChangedNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (key.length && ![key isEqual:@"playback.audioBoost"]) return;
            uint64_t previous=atomic_fetch_add_explicit(&DyyinAPGeneration,1,memory_order_acq_rel);
            atomic_store_explicit(&DyyinAPGrant,0,memory_order_release);
            void (^reconcile)(void)=^{

                if (atomic_load_explicit(&DyyinAPGeneration,memory_order_acquire)==previous+1)
                    for (DyyinAPOwnerV103 *record in DyyinAPOwners)
                        if (record.evidence==previous) record.evidence=previous+1;
                DyyinAPUpdateRegistration();
                DyyinAPRefresh();
            };
            if (NSThread.isMainThread) reconcile(); else dispatch_async(dispatch_get_main_queue(),reconcile);
        }];
        for (NSString *name in @[@"AWEDPlayerViewController",@"AWEDPlayerViewController_Merge",@"AWEDPlayerFeedPlayerViewController",@"AWEAwemePlayVideoViewController",@"IESLivePlayerController"]) {
            Class cls=NSClassFromString(name);if (!cls) continue;
            for (NSString *sel in @[@"willDisplay",@"didDisplay",@"viewDidAppear:",@"viewDidAppear"]) DyyinAPHook(cls,sel,1);
            for (NSString *sel in @[@"play",@"replay"]) DyyinAPHook(cls,sel,2);
            for (NSString *sel in @[@"pause",@"stop"]) DyyinAPHook(cls,sel,3);
            for (NSString *sel in @[@"viewWillDisappear:",@"viewWillDisappear",@"didEndDisplaying",@"reset",@"prepareForReuse",@"_clear"]) DyyinAPHook(cls,sel,0);
        }
        for (NSString *setter in @[@"setIsInteractRunning:",@"setPlayPaused:",@"setInterrputed:"]) DyyinAPGuardLiveSetter(setter,NO);
        DyyinAPGuardLiveSetter(@"setRtcPlayerController:",YES);

        DyyinAPObserveNavigation(@selector(viewWillAppear:),YES,YES);
        DyyinAPObserveNavigation(@selector(viewWillDisappear:),NO,YES);
        DyyinAPObserveNavigation(@selector(viewDidAppear:),YES,NO);
        DyyinAPObserveNavigation(@selector(viewDidDisappear:),NO,NO);
        DyyinAPUpdateRegistration();
        DyyinAPReconcileTimer();
    });
}
NSString *DyyinAudioPlaybackScopeStatus(void) {
    if (!NSThread.isMainThread) return DyyinAudioPlaybackScopeToken() ? @"消费播放已授权" : @"消费播放旁路";
    DyyinAPRefresh();return DyyinAPReason;
}
