// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFeedPresentation.h"
#import "DyyinTabBarStyle.h"
#import "DyyinCore.h"
#import <math.h>
#import <stdlib.h>
#import <string.h>
#import <stdatomic.h>

static char DyyinFeedGeometryKey;
static char DyyinFeedChromeKey;
static char DyyinFeedClippingKey;
static char DyyinFeedOwnedClippingKey;
static char DyyinFeedBarAppearanceKey;
static char DyyinFeedPendingLayoutKey;
static char DyyinFeedTransitionPendingKey;
static char DyyinFeedSettledRefreshKey;
static char DyyinFeedDecorationKey;
static char DyyinFeedProgressBackingKey;
static char DyyinFeedAccessoryOwnerKey;
static char DyyinFeedPageRootKey;
static char DyyinFeedSurfaceKey;
static char DyyinFeedTabSelectionKey;
static char DyyinFeedSnapshotKey;
static char DyyinFeedAlbumRootKey;
static char DyyinFeedLiveHandoffKey;
static NSHashTable<UIView *> *DyyinFeedChangedViews;
static NSHashTable<UIView *> *DyyinFeedTabBars;
static NSHashTable<UIView *> *DyyinFeedSnapshots;
static NSHashTable<UIViewController *> *DyyinFeedControllers;
static NSHashTable *DyyinFeedProgressObjects;
static NSHashTable *DyyinFeedDetailBottomCoordinators;
static NSHashTable<UIView *> *DyyinFeedBottomAccessories;
static BOOL DyyinFeedRefreshPending;
static BOOL DyyinFeedLifecycleRefreshPending;
static BOOL DyyinFeedTreeRefreshPending;
static BOOL DyyinFeedTreeRefreshNeedsRetry;
static NSUInteger DyyinFeedTreeRefreshGeneration;
static atomic_bool DyyinFeedFullscreenEnabled;
static IMP DyyinFeedOriginalPreference;
static _Thread_local BOOL DyyinFeedUpdatingBar;
static _Thread_local BOOL DyyinFeedWritingChrome;
static _Thread_local BOOL DyyinFeedWritingFrame;
static _Thread_local BOOL DyyinFeedWritingClipping;
static _Thread_local BOOL DyyinFeedUpdatingProgress;
static _Thread_local BOOL DyyinFeedUpdatingController;
static _Thread_local BOOL DyyinFeedSurfaceLayoutActive;

@interface DyyinFeedGeometryV103 : NSObject
@property(nonatomic, weak) UIView *parent;
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic) CGRect windowBounds;
@property(nonatomic) CGRect original;
@property(nonatomic) CGRect applied;
@end
@implementation DyyinFeedGeometryV103 @end

@interface DyyinFeedClippingV103 : NSObject
@property(nonatomic) BOOL original;
@property(nonatomic, strong) NSHashTable<UIView *> *owners;
@end
@implementation DyyinFeedClippingV103 @end

@interface DyyinFeedDecorationV103 : NSObject
@property(nonatomic, weak) UIView *tabBar;
@property(nonatomic, strong) CALayer *originalMask;
@property(nonatomic, strong) CALayer *mask;
@property(nonatomic, weak) UIView *view;
@property(nonatomic, weak) UIView *anchor;
@end
@implementation DyyinFeedDecorationV103 @end

@interface DyyinFeedSnapshotStateV103 : NSObject
@property(nonatomic, weak) UIViewController *controller;
@end
@implementation DyyinFeedSnapshotStateV103 @end

@interface DyyinFeedSurfaceV103 : NSObject
@property(nonatomic, weak) UIView *root;
@property(nonatomic, weak) UIView *liveStream;
@property(nonatomic) BOOL gradient;
@property(nonatomic) BOOL shifted;
@property(nonatomic) CGAffineTransform originalTransform;
@property(nonatomic) CGAffineTransform appliedTransform;
@end
@implementation DyyinFeedSurfaceV103 @end

@interface DyyinFeedRefreshBatchV103 : NSObject
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic, strong) NSMutableArray<UIView *> *pendingViews;
@property(nonatomic) NSUInteger visited;
@property(nonatomic) NSUInteger generation;
@end
@implementation DyyinFeedRefreshBatchV103 @end

static void DyyinFeedScheduleRefresh(void);
static void DyyinFeedLayoutController(UIViewController *controller);
static void DyyinFeedUpdateDetailBottom(id coordinator);
static void DyyinFeedUpdateBottomAccessory(UIView *view);
static void DyyinFeedHideDecoration(UIView *view);
static void DyyinFeedUpdatePlayerDecorations(UIViewController *controller);
static BOOL DyyinFeedChromeActive(UIView *view);
static void DyyinFeedUpdateSnapshot(UIViewController *controller);
static NSMutableSet<NSString *> *DyyinFeedInstalledHooks;
static NSHashTable *DyyinFeedGuideInstances;
static int DyyinFeedKnownClassCount;
static atomic_bool DyyinFeedClassInstallScheduled;
static BOOL DyyinFeedInstallScheduled;
static BOOL DyyinFeedInstallNeedsRetry;
static NSUInteger DyyinFeedInstallGeneration;
static NSUInteger DyyinFeedCompletedOptions;
static NSUInteger DyyinFeedInstallPlanOptions;
static BOOL DyyinFeedGuideScanPending;
static char DyyinFeedAutoEnableRequestsKey;
static NSHashTable *DyyinFeedAutoEnableInstances;
static BOOL DyyinFeedLastBlockAutoLive;
static BOOL DyyinFeedHideLiveTip;
static char DyyinFeedTipMaskKey, DyyinFeedGuidePartsKey;
static NSHashTable<UIView *> *DyyinFeedMaskedTips;
static _Thread_local __unsafe_unretained id DyyinFeedAutoEnableRefreshObject;
static _Thread_local SEL DyyinFeedAutoEnableRefreshSelector;
static void DyyinFeedScheduleAvailableClassInstall(void);
static void DyyinFeedInstallAvailableClasses(void);
static void DyyinFeedStartWindowRefresh(UIWindow *window, BOOL forceRetry);
static void DyyinFeedProcessWindowRefreshBatch(DyyinFeedRefreshBatchV103 *batch);
static void DyyinFeedRefreshVisibleControllers(UIWindow *window);
static dispatch_queue_t DyyinFeedHookInstallQueue(void);

static dispatch_queue_t DyyinFeedHookInstallQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.dyyin.feed-hook-install",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
    });
    return queue;
}

static NSMutableDictionary *DyyinFeedCapabilities;
static NSArray *DyyinFeedCachedGuideNames;
static NSString *DyyinFeedCapabilityIdentity;
static NSURL *DyyinFeedCapabilityURL;
static BOOL DyyinFeedCapabilityLoaded;
static BOOL DyyinFeedCapabilityDirty;
static NSUInteger DyyinFeedCapabilityHits;
static NSMutableArray<void (^)(void)> *DyyinFeedInstallWork;
static NSUInteger DyyinFeedInstallWorkIndex;
static NSUInteger DyyinFeedInstallWorkOptions;
static double DyyinFeedLongestInstallSlice;
static NSString *DyyinFeedCapabilityFingerprint(void) {
    NSBundle *app=NSBundle.mainBundle;
    return [NSString stringWithFormat:@"plan-6|%@|%@|%@|%@",app.bundleIdentifier ?: @"",
        [app objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"",
        [app objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"",NSProcessInfo.processInfo.operatingSystemVersionString];
}
static void DyyinFeedLoadCapabilities(void) {
    if (DyyinFeedCapabilityLoaded) return;
    DyyinFeedCapabilityLoaded=YES; DyyinFeedCapabilities=[NSMutableDictionary new];
    DyyinFeedCapabilityIdentity=DyyinFeedCapabilityFingerprint();
    NSURL *base=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    if (!DyyinFeedCapabilityURL) DyyinFeedCapabilityURL=[[base URLByAppendingPathComponent:@"dyyin/FeedAdaptation" isDirectory:YES] URLByAppendingPathComponent:@"manifest.plist"];
    NSNumber *size=nil; [DyyinFeedCapabilityURL getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    if (!size || size.unsignedLongLongValue>512*1024) return;
    NSDictionary *record=[NSDictionary dictionaryWithContentsOfURL:DyyinFeedCapabilityURL];
    if (![record isKindOfClass:NSDictionary.class] || ![record[@"identity"] isEqual:DyyinFeedCapabilityIdentity]) return;
    NSDictionary *classes=record[@"classes"];
    if (![classes isKindOfClass:NSDictionary.class] || classes.count>512) return;
    for (NSString *name in classes) {
        NSDictionary *methods=classes[name];
        if (![name isKindOfClass:NSString.class] || ![methods isKindOfClass:NSDictionary.class] || methods.count>256) continue;
        NSMutableDictionary *valid=[NSMutableDictionary new];
        for (NSString *selector in methods)
            if ([selector isKindOfClass:NSString.class] && [methods[selector] isKindOfClass:NSString.class]) valid[selector]=methods[selector];
        DyyinFeedCapabilities[name]=valid;
    }
    NSArray *guides=record[@"guide_classes"];
    if ([guides isKindOfClass:NSArray.class] && guides.count<512) {
        NSMutableArray *valid=[NSMutableArray new];
        for (id name in guides) if ([name isKindOfClass:NSString.class]) [valid addObject:name];
        DyyinFeedCachedGuideNames=valid;
    }
}
static void DyyinFeedSaveCapabilities(void) {
    if (!DyyinFeedCapabilityDirty || !DyyinFeedCapabilityURL) return;
    DyyinFeedCapabilityDirty=NO;
    [NSFileManager.defaultManager createDirectoryAtURL:DyyinFeedCapabilityURL.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableDictionary *record=[@{@"identity":DyyinFeedCapabilityIdentity,@"classes":DyyinFeedCapabilities,
        @"cache_hits":@(DyyinFeedCapabilityHits),@"max_install_slice_ms":@(DyyinFeedLongestInstallSlice*1000)} mutableCopy];
    if (DyyinFeedCachedGuideNames) record[@"guide_classes"]=DyyinFeedCachedGuideNames;
    [record writeToURL:DyyinFeedCapabilityURL atomically:YES];
}
static Method DyyinFeedCachedMethod(Class cls, SEL selector) {
    if (!cls || !selector) return NULL;
    DyyinFeedLoadCapabilities();
    NSString *name=NSStringFromClass(cls), *key=NSStringFromSelector(selector);
    NSMutableDictionary *methods=DyyinFeedCapabilities[name];
    if ([methods[key] isEqual:@""]) { DyyinFeedCapabilityHits++; return NULL; }
    Method method=class_getInstanceMethod(cls,selector);
    NSString *encoding=method ? [NSString stringWithUTF8String:method_getTypeEncoding(method)] : @"";
    if (!methods) { methods=[NSMutableDictionary new]; DyyinFeedCapabilities[name]=methods; }
    if (![methods[key] isEqual:encoding]) { methods[key]=encoding; DyyinFeedCapabilityDirty=YES; }
    return method;
}
static void DyyinFeedQueueInstall(void (^work)(void)) {
    if (DyyinFeedInstallWork) [DyyinFeedInstallWork addObject:[work copy]];
    else work();
}

static BOOL DyyinFeedMethodMatches(Method method, BOOL booleanResult) {
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char *type = method_copyReturnType(method);
    const char *result = type;
    while (result && *result && strchr("rnNoORV", *result)) result++;
    BOOL matches = result && (booleanResult ?
        (!strcmp(result, "B") || !strcmp(result, "c")) : !strcmp(result, "v"));
    free(type);
    return matches;
}

static void DyyinFeedStopAutoEntry(id element) {
    for (NSString *key in @[@"autoEnterTimer", @"autoEnterNewTimer"]) {
        id timer = DyyinRead(element, key);
        if ([timer isKindOfClass:NSTimer.class]) [timer invalidate];
    }
    for (NSString *name in @[@"p_stopNewAutoEnter", @"invalidNewEnterTimer", @"removeAutoEnterAnimationView"]) {
        SEL selector = NSSelectorFromString(name);
        if (DyyinFeedMethodMatches(class_getInstanceMethod(object_getClass(element), selector), NO))
            ((void (*)(id, SEL))objc_msgSend)(element, selector);
    }
}

static BOOL DyyinFeedIsClass(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return cls && [object isKindOfClass:cls];
}

static NSArray<NSString *> *DyyinFeedPageClasses(void) {
    static NSArray *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @[@"AWEDPlayerFeedPlayerViewController", @"AWEAwemePlayVideoViewController",
            @"AWEDPlayerViewController_Merge", @"AWEPlayVideoViewController", @"AWEImageAwemeDisplayViewController",
            @"AWEFeedTableViewController", @"AWEAwemeDetailTableViewController", @"AWEFeedCellViewController",
            @"AWEAwemeDetailCellViewController", @"AWEPlayInteractionViewController",
            @"AWELiveNewPreStreamViewController", @"AWEFeedLiveMultiTabPreviewStreamViewController",
            @"AWEStoryPlayerViewController", @"_TtC19AWEMultiContentImpl32RichContentNewListViewController"];
    });
    return names;
}

static BOOL DyyinFeedPageController(id controller) {
    for (NSString *name in DyyinFeedPageClasses())
        if (DyyinFeedIsClass(controller, name)) return YES;
    return NO;
}

static UIViewController *DyyinFeedControllerForView(UIView *view) {
    UIResponder *responder = view;
    for (NSUInteger depth = 0; responder && depth < 48; depth++, responder = responder.nextResponder)
        if ([responder isKindOfClass:UIViewController.class]) return (UIViewController *)responder;
    return nil;
}

static BOOL DyyinFeedLiveHandoffActive(UIViewController *controller) {
    if (!controller || !DyyinFeedIsClass(controller,@"AWELiveNewPreStreamViewController")) return NO;
    return objc_getAssociatedObject(controller,&DyyinFeedLiveHandoffKey)!=nil ||
        [DyyinRead(controller,@"willEnterLiveRoom") boolValue] || [DyyinRead(controller,@"roomEntered") boolValue] ||
        [DyyinRead(DyyinRead(controller,@"pageContext"),@"roomEntered") boolValue];
}

static BOOL DyyinFeedRichController(id controller) {
    return DyyinFeedIsClass(controller,@"_TtC19AWEMultiContentImpl32RichContentNewListViewController");
}

static BOOL DyyinFeedAlbumShrunk(UIViewController *controller) {

    for (NSUInteger depth=0;controller && depth<16;depth++,controller=controller.parentViewController) {
        if (!DyyinFeedRichController(controller)) continue;
        SEL selector=NSSelectorFromString(@"getShrinkState:");
        Method method=class_getInstanceMethod(object_getClass(controller),selector);
        if (!method) return NO;
        NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        const char *result=signature.methodReturnType;
        if (signature.numberOfArguments!=3 || (strcmp(result,"B") && strcmp(result,"c")) ||
            strcmp([signature getArgumentTypeAtIndex:2],@encode(UIEdgeInsets *))) return NO;
        UIEdgeInsets insets={0};
        return ((BOOL (*)(id,SEL,UIEdgeInsets *))objc_msgSend)(controller,selector,&insets);
    }
    return NO;
}

static NSArray<NSValue *> *DyyinFeedRouteStorage(Class cls) {
    static NSMapTable *cache;
    if (!cache) cache=[NSMapTable strongToStrongObjectsMapTable];
    NSArray *stored=[cache objectForKey:cls];
    if (stored) return stored;
    NSMutableArray *slots=[NSMutableArray new];
    for (NSString *key in @[@"referString",@"enterFrom",@"scene"]) {
        for (NSString *name in @[[@"_" stringByAppendingString:key],key]) {
            Ivar ivar=class_getInstanceVariable(cls,name.UTF8String);
            const char *type=ivar ? ivar_getTypeEncoding(ivar) : NULL;
            if (!type || type[0]!='@' || type[1]=='?') continue;
            [slots addObject:[NSValue valueWithPointer:ivar]];
            break;
        }
    }
    stored=slots.copy; [cache setObject:stored forKey:cls];
    return stored;
}

static BOOL DyyinFeedNormalContext(UIViewController *controller) {
    if (!controller) return NO;
    UIViewController *child = controller;
    for (NSUInteger depth = 0; controller && depth < 32; depth++, controller = controller.parentViewController) {
        NSString *name = NSStringFromClass(controller.class);
        for (NSString *part in @[@"Search", @"Comment", @"Panel", @"Mini", @"FloatWindow", @"RemoteFeed", @"LiveRoom", @"Audience", @"PureMode", @"ImageBrowser", @"PhotoBrowser", @"Landscape", @"VideoEdit"]) {
            if ([part isEqualToString:@"Panel"] && [name isEqualToString:@"AWEMixVideoPanelDetailTableViewController"] &&
                ![DyyinRead(controller, @"isShowingRelatedMixViewController") boolValue]) continue;
            if ([name rangeOfString:part options:NSCaseInsensitiveSearch].location != NSNotFound) return NO;
        }

        for (NSValue *slot in DyyinFeedRouteStorage(object_getClass(controller))) {
            id source=object_getIvar(controller,(Ivar)slot.pointerValue);
            if ([source isKindOfClass:NSString.class] &&
                ([source rangeOfString:@"search" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                 [source isEqualToString:@"co_play_watch"])) return NO;
        }
        if ([controller isKindOfClass:UINavigationController.class] &&
            ((UINavigationController *)controller).visibleViewController != child) return NO;
        if ([controller isKindOfClass:UITabBarController.class] &&
            ((UITabBarController *)controller).selectedViewController != child) return NO;
        child = controller;
    }
    return controller==nil;
}

static BOOL DyyinFeedTransitionContext(UIViewController *controller) {
    if (!controller) return NO;
    for (NSUInteger depth=0; controller && depth<32; depth++, controller=controller.parentViewController) {
        NSString *name=NSStringFromClass(controller.class);
        for (NSString *part in @[@"Search", @"CommentPanel", @"Mini", @"FloatWindow", @"RemoteFeed", @"LiveRoom", @"Audience"]) {
            if ([name rangeOfString:part options:NSCaseInsensitiveSearch].location!=NSNotFound) return NO;
        }
    }
    return YES;
}

static UIViewController *DyyinFeedDetailOwnerForView(UIView *view) {

    for (UIView *ancestor=view; ancestor && ancestor!=view.window; ancestor=ancestor.superview) {
        UIResponder *responder=ancestor.nextResponder;
        if (![responder isKindOfClass:UIViewController.class]) continue;
        UIViewController *controller=(UIViewController *)responder;
        for (NSUInteger depth=0; controller && depth<32; depth++, controller=controller.parentViewController) {
            if (DyyinFeedIsClass(controller,@"AWEAwemeDetailTableViewController") ||
                DyyinFeedIsClass(controller,@"AWEAwemeDetailCellViewController")) return controller;
            NSString *name=NSStringFromClass(controller.class);
            if ([name rangeOfString:@"CommentPanel" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
                [name rangeOfString:@"Search" options:NSCaseInsensitiveSearch].location!=NSNotFound) return nil;
        }
    }
    return nil;
}

static BOOL DyyinFeedVisible(UIView *view) {
    if (!view.window || view.window != DyyinActiveWindow()) return NO;
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview)
        if (ancestor.hidden || ancestor.alpha < .01) return NO;
    return YES;
}

static BOOL DyyinFeedCoveredByModal(UIViewController *controller) {
    UIWindow *window=DyyinActiveWindow();
    for (UIViewController *owner=controller; owner; owner=owner.parentViewController) {
        UIViewController *presented=owner.presentedViewController;
        for (NSUInteger depth=0; presented && depth<8; depth++,presented=presented.presentedViewController) {
            if (presented==controller || [presented isBeingDismissed] || ![presented isViewLoaded]) continue;
            if (presented.view.window==window && window) return YES;
        }
    }
    return NO;
}

static BOOL DyyinFeedCanExpand(UIView *view) {
    if (!DyyinFeedFullscreenEnabled || !NSThread.isMainThread ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || !view.window) return NO;
    UIWindow *window = view.window;
    for (UIView *ancestor=view;ancestor && ancestor!=window;ancestor=ancestor.superview) {
        if (DyyinFeedIsClass(ancestor,@"AFDSlidesView") &&
            ([DyyinRead(ancestor,@"isPinching") boolValue] || [DyyinRead(ancestor,@"albumContentShrink") boolValue])) return NO;
        CGAffineTransform t=ancestor.transform;

        if (!isfinite(t.tx) || fabs(t.a-1)>.001 || fabs(t.d-1)>.001 ||
            fabs(t.b)>.001 || fabs(t.c)>.001 || fabs(t.ty)>1) return NO;
    }
    UIViewController *owner=DyyinFeedControllerForView(view);
    if (DyyinFeedLiveHandoffActive(owner)) return NO;

    if (owner.transitionCoordinator || owner.navigationController.transitionCoordinator) return NO;
    return DyyinFeedVisible(view) && CGRectGetHeight(window.bounds) > CGRectGetWidth(window.bounds) &&
        DyyinFeedNormalContext(owner) && !DyyinFeedAlbumShrunk(owner);
}

static BOOL DyyinFeedHorizontalPage(UIView *view) {
    if (!DyyinFeedFullscreenEnabled || !NSThread.isMainThread || !DyyinFeedVisible(view)) return NO;
    UIWindow *window=view.window;
    if (CGRectGetWidth(window.bounds)>=CGRectGetHeight(window.bounds)) return NO;
    UIViewController *owner=DyyinFeedControllerForView(view);
    if (!DyyinFeedPageController(owner) || !DyyinFeedTransitionContext(owner)) return NO;
    UIView *root=owner.viewIfLoaded;
    if (!root.window) return NO;
    CGRect frame=[root convertRect:root.bounds toView:window];
    BOOL translated=fabs(CGRectGetMinX(frame)-CGRectGetMinX(window.bounds))>1;
    for (UIView *v=view; v && v!=window; v=v.superview) {
        CGAffineTransform t=v.transform;
        if (fabs(t.a-1)>.001 || fabs(t.d-1)>.001 || fabs(t.b)>.001 || fabs(t.c)>.001 || fabs(t.ty)>1) return NO;
        if (fabs(t.tx)>1) translated=YES;
    }
    if (!translated && !owner.transitionCoordinator) return NO;
    return fabs(CGRectGetWidth(frame)-CGRectGetWidth(window.bounds))<=2 &&
        CGRectGetMaxX(frame)>CGRectGetMinX(window.bounds) && CGRectGetMinX(frame)<CGRectGetMaxX(window.bounds);
}

static BOOL DyyinFeedResumingProgressPage(UIView *anchor) {
    if (!DyyinFeedFullscreenEnabled || !NSThread.isMainThread) return NO;
    UIWindow *window=anchor.window;
    if (!window || CGRectGetHeight(window.bounds)<=CGRectGetWidth(window.bounds)) return NO;
    UIWindow *active=DyyinActiveWindow();
    if (active && (active!=window || UIApplication.sharedApplication.applicationState==UIApplicationStateActive)) return NO;
    UIViewController *owner=DyyinFeedControllerForView(anchor);
    if (!DyyinFeedNormalContext(owner)) return NO;
    for (UIViewController *page=owner; page; page=page.parentViewController)
        if (DyyinFeedPageController(page)) return YES;
    return NO;
}

static BOOL DyyinFeedProgressActive(UIView *anchor) {
    return DyyinFeedCanExpand(anchor) || DyyinFeedHorizontalPage(anchor) || DyyinFeedResumingProgressPage(anchor);
}

static CGRect DyyinFeedNativeFrame(UIView *view) {
    DyyinFeedGeometryV103 *saved = objc_getAssociatedObject(view, &DyyinFeedGeometryKey);
    if (saved && saved.parent == view.superview && saved.window == view.window &&
        CGRectEqualToRect(saved.windowBounds, view.window.bounds) && CGRectEqualToRect(saved.applied, view.frame))
        return saved.original;
    return view.frame;
}

static void DyyinFeedRememberFrame(UIView *view, CGRect original, CGRect applied) {
    if (CGRectEqualToRect(original, applied)) return;
    DyyinFeedGeometryV103 *saved = [DyyinFeedGeometryV103 new];
    saved.parent = view.superview;
    saved.window = view.window;
    saved.windowBounds = view.window.bounds;
    saved.original = original;
    saved.applied = applied;
    objc_setAssociatedObject(view, &DyyinFeedGeometryKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [DyyinFeedChangedViews addObject:view];
}

static void DyyinFeedApplyFrame(UIView *view, CGRect frame) {
    if (!view || CGRectEqualToRect(view.frame, frame)) return;
    CGRect original = DyyinFeedNativeFrame(view);
    DyyinFeedRememberFrame(view, original, frame);
    BOOL writing=DyyinFeedWritingFrame;
    DyyinFeedWritingFrame=YES;
    @try { [UIView performWithoutAnimation:^{ view.frame=frame; [view setNeedsLayout]; }]; }
    @finally { DyyinFeedWritingFrame=writing; }
}

static void DyyinFeedRestoreFrame(UIView *view) {
    DyyinFeedGeometryV103 *saved = objc_getAssociatedObject(view, &DyyinFeedGeometryKey);
    if (!saved) return;
    CGRect original = DyyinFeedNativeFrame(view);
    objc_setAssociatedObject(view, &DyyinFeedGeometryKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (CGRectEqualToRect(original, view.frame)) return;
    BOOL writing=DyyinFeedWritingFrame;
    DyyinFeedWritingFrame=YES;
    @try { [UIView performWithoutAnimation:^{ view.frame=original; [view setNeedsLayout]; }]; }
    @finally { DyyinFeedWritingFrame=writing; }
}

static CGRect DyyinFeedPageCanvas(UIView *view) {
    UIWindow *window=view.window;
    CGRect canvas=window.bounds;
    UIView *page=nil;
    for (UIView *ancestor=view;ancestor && ancestor!=window;ancestor=ancestor.superview) {
        if (DyyinFeedIsClass(ancestor,@"AWEFeedTableView") || DyyinFeedIsClass(ancestor,@"AWEAwemeDetailTableView")) {
            CGRect viewport=[ancestor convertRect:ancestor.bounds toView:window];
            CGRect pageFrame=[page convertRect:page.bounds toView:window];
            CGFloat top=CGRectGetMinY(viewport)-CGRectGetMinY(window.bounds);
            if (!page || !DyyinFeedCanExpand(ancestor) ||
                fabs(CGRectGetWidth(viewport)-CGRectGetWidth(canvas))>1 ||
                top< -1 || top>window.safeAreaInsets.top+64 ||
                CGRectGetHeight(viewport)<CGRectGetHeight(canvas)*.65 ||
                CGRectGetHeight(pageFrame)<CGRectGetHeight(viewport)*.65) return canvas;
            canvas.origin.x=CGRectGetMinX(viewport);
            canvas.origin.y=CGRectGetMinY(pageFrame);
            canvas.size.height=CGRectGetMaxY(window.bounds)-CGRectGetMinY(viewport);
            return canvas;
        }
        UIResponder *owner=ancestor.nextResponder;
        if ([owner isKindOfClass:UIViewController.class] && DyyinFeedPageController(owner)) {
            page=ancestor;
            CGRect viewport=[ancestor convertRect:ancestor.bounds toView:window];
            if (fabs(CGRectGetWidth(viewport)-CGRectGetWidth(canvas))<=1) canvas.origin.x=CGRectGetMinX(viewport);
        }
    }
    return canvas;
}

static CGRect DyyinFeedViewportFrame(UIView *view, CGRect requested) {
    if (!view.superview || !DyyinFeedCanExpand(view)) return requested;
    UIWindow *window = view.window;
    CGRect inWindow = [view.superview convertRect:requested toView:window];
    CGRect canvas=DyyinFeedPageCanvas(view);
    CGFloat height = CGRectGetHeight(window.bounds), width = CGRectGetWidth(window.bounds);
    CGFloat top = CGRectGetMinY(inWindow) - CGRectGetMinY(canvas);
    CGFloat gap = CGRectGetMaxY(canvas) - CGRectGetMaxY(inWindow);
    if (!isfinite(gap) || gap < -1 || gap > 192 || top < -1 || top > window.safeAreaInsets.top + 64 ||
        fabs(CGRectGetMinX(inWindow) - CGRectGetMinX(canvas)) > 1 ||
        fabs(CGRectGetWidth(inWindow) - width) > 1 || CGRectGetHeight(inWindow) < height * .65) return requested;
    CGRect full = inWindow;
    full.size.height = CGRectGetMaxY(canvas) - CGRectGetMinY(full);
    return [view.superview convertRect:full fromView:window];
}

static void DyyinFeedReleaseClipping(UIView *root, UIView *view) {
    DyyinFeedClippingV103 *saved = objc_getAssociatedObject(view, &DyyinFeedClippingKey);
    if (!saved) return;
    [saved.owners removeObject:root];
    if (saved.owners.count) return;
    objc_setAssociatedObject(view, &DyyinFeedClippingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view.layer, &DyyinFeedClippingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!view.clipsToBounds) view.clipsToBounds = saved.original;
}

static void DyyinFeedRestoreClipping(UIView *root) {
    NSHashTable<UIView *> *owned = objc_getAssociatedObject(root, &DyyinFeedOwnedClippingKey);
    for (UIView *view in owned.allObjects) DyyinFeedReleaseClipping(root, view);
    objc_setAssociatedObject(root, &DyyinFeedOwnedClippingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DyyinFeedAllowMediaOverflow(UIView *root, CGRect canvas) {

    NSMutableArray<UIView *> *needed = [NSMutableArray new];
    UIView *ancestor = root;
    for (NSUInteger depth = 0; ancestor && ancestor != root.window && depth < 24; depth++, ancestor = ancestor.superview) {
        CGRect bounds = [ancestor convertRect:ancestor.bounds toView:root.window];
        if (CGRectGetMaxY(bounds) >= CGRectGetMaxY(canvas) - .5) continue;
        if (ancestor.clipsToBounds || objc_getAssociatedObject(ancestor, &DyyinFeedClippingKey)) [needed addObject:ancestor];
    }
    NSHashTable<UIView *> *owned = objc_getAssociatedObject(root, &DyyinFeedOwnedClippingKey);
    for (UIView *view in owned.allObjects) {
        if ([needed containsObject:view]) continue;
        DyyinFeedReleaseClipping(root, view);
        [owned removeObject:view];
    }
    if (!owned && needed.count) {
        owned = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(root, &DyyinFeedOwnedClippingKey, owned, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DyyinFeedChangedViews addObject:root];
    }
    for (UIView *view in needed) {
        DyyinFeedClippingV103 *saved = objc_getAssociatedObject(view, &DyyinFeedClippingKey);
        if (!saved) {
            saved = [DyyinFeedClippingV103 new];
            saved.original = view.clipsToBounds;
            saved.owners = [NSHashTable weakObjectsHashTable];
            objc_setAssociatedObject(view, &DyyinFeedClippingKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(view.layer, &DyyinFeedClippingKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [saved.owners addObject:root];
        [owned addObject:view];
        BOOL writing = DyyinFeedWritingClipping;
        DyyinFeedWritingClipping = YES;
        @try { view.clipsToBounds = NO; }
        @finally { DyyinFeedWritingClipping = writing; }
    }
}

static BOOL DyyinFeedIsVideoRenderer(UIView *view) {
    return DyyinFeedIsClass(view,@"TTPlayerView") || DyyinFeedIsClass(view,@"TTPlayerView2") || DyyinFeedIsClass(view,@"TVLPlayerView");
}

static UIView *DyyinFeedRenderRoot(UIView *view, UIView *root) {
    if (view!=root || !DyyinFeedIsVideoRenderer(view)) return root;
    for (UIView *v=view.superview; v && v!=view.window; v=v.superview) {
        if (DyyinFeedIsClass(v,@"AWEAwemeDetailTableViewCell")) return v;
        if ([v isKindOfClass:UITableView.class]) break;
    }
    return root;
}

static void DyyinFeedTrackSurface(UIView *view, UIView *root, BOOL gradient) {
    if (![view isKindOfClass:UIView.class] || !root || view==root) return;
    DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(view,&DyyinFeedSurfaceKey);
    if (!surface) {
        surface=[DyyinFeedSurfaceV103 new];
        objc_setAssociatedObject(view,&DyyinFeedSurfaceKey,surface,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (surface.root!=root) {

        DyyinFeedRestoreFrame(view);
        DyyinFeedRestoreClipping(view);
        surface.liveStream=nil;
    }
    surface.root=root;
    surface.gradient=gradient;
}

static BOOL DyyinFeedLiveControlHost(UIView *view) {
    if (![view isKindOfClass:UIView.class]) return NO;
    UIView *stream=((DyyinFeedSurfaceV103 *)objc_getAssociatedObject(view,&DyyinFeedSurfaceKey)).liveStream;
    if (!stream) return NO;
    if (view==stream) return YES;

    for (NSString *key in @[@"controlContainer",@"leftContainer",@"centerContainer",@"bottomContainer",@"contentContainer"]) {
        id part=DyyinRead(stream,key);
        if ([part isKindOfClass:UIView.class] && (part==view || [part isDescendantOfView:view])) return YES;
    }
    return NO;
}

static BOOL DyyinFeedRoomIsComposed(id room) {
    return room && ([DyyinRead(room,@"isMultiPKOnGoing") boolValue] ||
        [DyyinRead(room,@"isPKOnGoing") boolValue] || [DyyinRead(room,@"withLinkmic") boolValue] ||
        [DyyinRead(room,@"liveTypeLinkmic") boolValue] || [DyyinRead(room,@"linkerMap_Count") unsignedIntegerValue]>1);
}

static BOOL DyyinFeedLiveNativeLayout(UIView *stream, UIView *writingView, CGRect requested) {
    UIViewController *owner=DyyinFeedControllerForView(stream);
    while (owner && !DyyinFeedIsClass(owner,@"AWELiveNewPreStreamViewController"))
        owner=owner.parentViewController;
    if (DyyinFeedLiveHandoffActive(owner)) return YES;
    id model=DyyinRead(owner,@"viewModel");
    if ([DyyinRead(model,@"isPkOrMultiLink") boolValue] ||
        [DyyinRead(model,@"isPKOrMultilinkerScene") boolValue] ||
        [DyyinRead(model,@"isUserLinkMicRoom") boolValue]) return YES;
    id room=DyyinRead(model,@"room"), streamRoom=DyyinRead(stream,@"room");
    if (DyyinFeedRoomIsComposed(room) || (streamRoom!=room && DyyinFeedRoomIsComposed(streamRoom))) return YES;
    id users=DyyinRead(DyyinRead(model,@"interactListModel"),@"users");
    if ([users isKindOfClass:NSArray.class] && [users count]>1) return YES;
    UIView *player=DyyinRead(stream,@"streamPlayerView");
    if (![player isKindOfClass:UIView.class] || player==stream || ![player isDescendantOfView:stream]) return NO;
    CGRect native=player==writingView ? requested : DyyinFeedNativeFrame(player);
    if (CGRectGetHeight(native)<=0 || CGRectGetWidth(native)<=0) return NO;
    CGRect frame=[player.superview convertRect:native toView:stream];
    CGRect bounds=stream.bounds;

    return CGRectGetMinX(frame)>CGRectGetMinX(bounds)+1 || CGRectGetMaxX(frame)<CGRectGetMaxX(bounds)-1 ||
        CGRectGetMinY(frame)>CGRectGetMinY(bounds)+1 || CGRectGetMaxY(frame)<CGRectGetMaxY(bounds)-1;
}

static UIView *DyyinFeedLiveStreamForSurface(UIView *view) {
    UIView *namedStream=((DyyinFeedSurfaceV103 *)objc_getAssociatedObject(view,&DyyinFeedSurfaceKey)).liveStream;
    if (namedStream && [view isDescendantOfView:namedStream]) return namedStream;
    if (!DyyinFeedIsVideoRenderer(view)) return nil;
    for (UIView *stream=view.superview; stream; stream=stream.superview) {
        if (!DyyinFeedIsClass(stream,@"AWELivePreStreamView") &&
            !DyyinFeedIsClass(stream,@"AWELivePreStream4LayerContainerView")) continue;
        UIView *player=DyyinRead(stream,@"streamPlayerView");
        if ([player isKindOfClass:UIView.class] && [view isDescendantOfView:player]) return stream;
    }
    return nil;
}

static void DyyinFeedRestoreRendererDrawables(UIView *render) {
    if (!DyyinFeedIsVideoRenderer(render)) return;
    for (UIView *child in render.subviews)
        if (DyyinFeedIsClass(child,@"TTMetalViewVP")) DyyinFeedRestoreFrame(child);
}

static void DyyinFeedFillMediaPath(UIView *content, UIView *root) {

    if (![content isKindOfClass:UIView.class] || !root) return;
    root=DyyinFeedRenderRoot(content,root);
    if (content.superview && ![content isDescendantOfView:root]) return;
    DyyinFeedTrackSurface(content,root,NO);
    UIView *stream=DyyinFeedLiveStreamForSurface(content);
    if (stream) ((DyyinFeedSurfaceV103 *)objc_getAssociatedObject(content,&DyyinFeedSurfaceKey)).liveStream=stream;
    if (DyyinFeedLiveControlHost(content) || (stream && DyyinFeedLiveNativeLayout(stream,nil,(CGRect){0}))) {
        DyyinFeedRestoreRendererDrawables(content);
        DyyinFeedRestoreFrame(content); DyyinFeedRestoreClipping(content); return;
    }
    if (![content isKindOfClass:UIView.class] || content == root || ![content isDescendantOfView:root] ||
        !root.superview || !DyyinFeedCanExpand(root)) return;

    NSMutableArray<UIView *> *pending = [content.subviews mutableCopy];
    NSUInteger visited = 0;
    while (pending.count && visited++ < 256) {
        UIView *child = pending.lastObject;
        [pending removeLastObject];
        UIResponder *owner = child.nextResponder;
        if ([owner isKindOfClass:UIViewController.class] && ((UIViewController *)owner).viewIfLoaded == child &&
            (DyyinFeedIsClass(owner, @"AWEDPlayerFeedPlayerViewController") ||
             DyyinFeedIsClass(owner, @"AWEDPlayerViewController_Merge"))) {
            DyyinFeedRestoreFrame(content);
            DyyinFeedRestoreClipping(content);
            objc_setAssociatedObject(content,&DyyinFeedSurfaceKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }
        [pending addObjectsFromArray:child.subviews];
    }
    CGRect original = DyyinFeedNativeFrame(content);
    CGRect target = DyyinFeedViewportFrame(content, original);
    CGRect canvas = [content.superview convertRect:target toView:content.window];
    if (fabs(CGRectGetMaxY(canvas) - CGRectGetMaxY(DyyinFeedPageCanvas(content))) > 1) {
        DyyinFeedRestoreFrame(content);
        DyyinFeedRestoreClipping(content);
        return;
    }
    DyyinFeedApplyFrame(content, target);
    DyyinFeedAllowMediaOverflow(content, canvas);
}

static void DyyinFeedFillRenderer(UIView *render) {
    DyyinFeedGeometryV103 *geometry=objc_getAssociatedObject(render,&DyyinFeedGeometryKey);
    if (!geometry || !DyyinFeedCanExpand(render) || !DyyinFeedIsVideoRenderer(render)) {
        DyyinFeedRestoreRendererDrawables(render);
        return;
    }
    CGFloat originalHeight=CGRectGetHeight(geometry.original), height=CGRectGetHeight(render.bounds);
    if (originalHeight<=0 || height<=originalHeight+1) return;

    for (UIView *child in render.subviews) {
        if (!DyyinFeedIsClass(child,@"TTMetalViewVP") || !CGAffineTransformIsIdentity(child.transform)) continue;
        CGRect native=DyyinFeedNativeFrame(child);
        if (fabs(native.origin.y)>1 || fabs(native.size.height-originalHeight)>1 ||
            native.size.width+1<render.bounds.size.width ||
            fabs(CGRectGetMidX(native)-CGRectGetMidX(render.bounds))>1) continue;
        CGFloat width=native.size.width*height/originalHeight;
        DyyinFeedApplyFrame(child,CGRectMake(CGRectGetMidX(render.bounds)-width/2,0,width,height));
    }
}

static BOOL DyyinFeedAlbumSurface(UIView *view) {
    return DyyinFeedIsClass(view,@"AFDImageContentView") ||
        DyyinFeedIsClass(view,@"_TtC23BDMultiContentContainer16ImageContentView") ||
        DyyinFeedIsClass(view,@"_TtC23BDMultiContentContainer20LivePhotoContentView");
}

static void DyyinFeedFillAlbumMedia(UIView *container, UIView *root) {
    if (!container || !root || ![container isDescendantOfView:root]) return;

    NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:container];
    NSUInteger visited=0;
    while (pending.count && visited++<160) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if (DyyinFeedAlbumSurface(view)) {
            if (DyyinFeedCanExpand(view)) DyyinFeedFillMediaPath(view,root);
            else { DyyinFeedRestoreFrame(view); DyyinFeedRestoreClipping(view); }
            continue;
        }
        UIResponder *owner=view.nextResponder;
        if (view!=container && [owner isKindOfClass:UIViewController.class] &&
            ((UIViewController *)owner).viewIfLoaded==view && !DyyinFeedPageController(owner)) continue;
        [pending addObjectsFromArray:view.subviews];
    }
}

static void DyyinFeedRestoreGradient(UIView *view) {
    DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(view,&DyyinFeedSurfaceKey);
    if (!surface.shifted) return;
    BOOL writing=DyyinFeedWritingFrame;
    DyyinFeedWritingFrame=YES;
    @try {
        if (CGAffineTransformEqualToTransform(view.transform,surface.appliedTransform))
            [UIView performWithoutAnimation:^{ view.transform=surface.originalTransform; }];
    } @finally { DyyinFeedWritingFrame=writing; }
    surface.shifted=NO;
}

static void DyyinFeedAlignLiveGradient(UIView *gradient, UIView *root) {
    DyyinFeedTrackSurface(gradient,root,YES);
    if (![gradient isKindOfClass:UIView.class] || gradient==root) return;
    DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(gradient,&DyyinFeedSurfaceKey);
    UIView *stream=DyyinFeedLiveStreamForSurface(gradient);
    if (!DyyinFeedCanExpand(root) || ![gradient isDescendantOfView:root] || DyyinFeedLiveControlHost(gradient) ||
        (stream && DyyinFeedLiveNativeLayout(stream,nil,(CGRect){0}))) {
        DyyinFeedRestoreGradient(gradient);
        DyyinFeedRestoreClipping(gradient);
        return;
    }
    CGAffineTransform current=gradient.transform;
    CGAffineTransform native=surface.shifted && CGAffineTransformEqualToTransform(current,surface.appliedTransform)
        ? surface.originalTransform : current;
    CGRect frame=[gradient convertRect:gradient.bounds toView:root.window];
    frame.origin.y-=current.ty-native.ty;
    CGFloat delta=CGRectGetMaxY(root.window.bounds)-CGRectGetMaxY(frame);
    BOOL supported=native.a==1 && native.b==0 && native.c==0 && native.d==1 &&
        CGRectGetHeight(frame)>0 && CGRectGetHeight(frame)<=CGRectGetHeight(root.window.bounds) &&
        fabs(CGRectGetMinX(frame)-CGRectGetMinX(root.window.bounds))<=1 &&
        fabs(CGRectGetWidth(frame)-CGRectGetWidth(root.window.bounds))<=1 &&
        isfinite(delta) && delta>=-1 && delta<=192;
    if (!supported) {
        DyyinFeedRestoreGradient(gradient);
        DyyinFeedRestoreClipping(gradient);
        return;
    }

    CGAffineTransform target=native;
    target.ty+=delta;
    surface.originalTransform=native;
    surface.appliedTransform=target;
    surface.shifted=YES;
    [DyyinFeedChangedViews addObject:gradient];
    BOOL writing=DyyinFeedWritingFrame;
    DyyinFeedWritingFrame=YES;
    @try {
        if (!CGAffineTransformEqualToTransform(current,target))
            [UIView performWithoutAnimation:^{ gradient.transform=target; }];
    } @finally { DyyinFeedWritingFrame=writing; }
    frame.origin.y+=delta;
    DyyinFeedAllowMediaOverflow(gradient,frame);
}

static void DyyinFeedFillPlayer(UIViewController *controller) {
    UIView *root=controller.viewIfLoaded;
    id player=DyyinRead(controller,@"playerController"),inner=DyyinRead(controller,@"playerViewController");
    id video=DyyinRead(controller,@"videoController"),general=DyyinRead(controller,@"generalPlayer");
    id innerPlayer=DyyinRead(inner,@"playerController"),videoView=DyyinRead(video,@"playerViewController");
    id videoPlayer=DyyinRead(video,@"playerController"),generalView=DyyinRead(general,@"playerViewController");
    id generalPlayer=DyyinRead(general,@"playerController");

    NSMutableArray *owners=[NSMutableArray new],*surfaces=[NSMutableArray new];
    id content=DyyinRead(controller,@"contentView");
    if ([content isKindOfClass:UIView.class]) [surfaces addObject:content];
    for (id owner in @[controller,player ?: NSNull.null,inner ?: NSNull.null,innerPlayer ?: NSNull.null,
        video ?: NSNull.null,videoView ?: NSNull.null,videoPlayer ?: NSNull.null,
        general ?: NSNull.null,generalView ?: NSNull.null,generalPlayer ?: NSNull.null]) {
        if (owner==NSNull.null || [owners indexOfObjectIdenticalTo:owner]!=NSNotFound) continue;
        [owners addObject:owner];
    }

    for (id owner in @[player ?: NSNull.null,inner ?: NSNull.null,innerPlayer ?: NSNull.null,
        videoView ?: NSNull.null,videoPlayer ?: NSNull.null,generalView ?: NSNull.null,generalPlayer ?: NSNull.null]) {
        if (owner==NSNull.null) continue;
        id view=[owner isKindOfClass:UIViewController.class] ? ((UIViewController *)owner).viewIfLoaded : DyyinRead(owner,@"view");
        if ([view isKindOfClass:UIView.class] && [surfaces indexOfObjectIdenticalTo:view]==NSNotFound) [surfaces addObject:view];
    }
    for (UIView *surface in surfaces) DyyinFeedFillMediaPath(surface,root);
    NSArray *keys=@[@"coverImageView",@"playerBackgroundView",@"getPlayerBackgroundView",
        @"gradientBackgroundView",@"firstFrameBackgroundView",@"firstFrameImageView",
        @"staticCoverImageView",@"placeholderImageView"];
    for (id owner in owners) for (NSString *key in keys) {
        UIView *background=DyyinRead(owner,key);
        if (![background isKindOfClass:UIView.class] || background==root ||
            ![background isDescendantOfView:root]) continue;
        DyyinFeedHideDecoration(background);
        ((DyyinFeedDecorationV103 *)objc_getAssociatedObject(background,&DyyinFeedDecorationKey)).anchor=root;
    }
}

static void DyyinFeedRestoreChrome(UIView *view) {
    DyyinFeedDecorationV103 *decoration = objc_getAssociatedObject(view, &DyyinFeedDecorationKey);
    if (decoration) {
        objc_setAssociatedObject(view, &DyyinFeedDecorationKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view.layer, &DyyinFeedDecorationKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        if (view.layer.mask == decoration.mask) view.layer.mask = decoration.originalMask;
        [CATransaction commit];
    }
    NSDictionary *appearance=objc_getAssociatedObject(view,&DyyinFeedBarAppearanceKey);
    if (appearance && [view isKindOfClass:UITabBar.class]) {
        UITabBar *bar=(UITabBar *)view;
        if ([bar.standardAppearance isEqual:appearance[@"appliedStandard"]]) bar.standardAppearance=appearance[@"standard"];
        if (DyyinOSAtLeast(15)) {
            if ([bar.scrollEdgeAppearance isEqual:appearance[@"appliedScroll"]])
                bar.scrollEdgeAppearance=appearance[@"scroll"]==NSNull.null ? nil : appearance[@"scroll"];
        }
        objc_setAssociatedObject(view,&DyyinFeedBarAppearanceKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSDictionary *saved = objc_getAssociatedObject(view, &DyyinFeedChromeKey);
    objc_setAssociatedObject(view,&DyyinFeedAccessoryOwnerKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!saved) return;
    objc_setAssociatedObject(view, &DyyinFeedChromeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([saved[@"hide"] boolValue]) {
        if (view.hidden) view.hidden = [saved[@"hidden"] boolValue];
    } else if ([view.backgroundColor isEqual:UIColor.clearColor]) {
        id color = saved[@"background"];
        view.backgroundColor = color == NSNull.null ? nil : color;
    }
    objc_setAssociatedObject(view, &DyyinFeedChromeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DyyinFeedHideDecoration(UIView *view) {
    if (![view isKindOfClass:UIView.class]) return;
    DyyinFeedDecorationV103 *saved = objc_getAssociatedObject(view, &DyyinFeedDecorationKey);
    if (!saved) {
        saved = [DyyinFeedDecorationV103 new];
        saved.mask = [CALayer layer];
        saved.mask.opacity = 0;
        saved.view = view;
        objc_setAssociatedObject(view, &DyyinFeedDecorationKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view.layer, &DyyinFeedDecorationKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DyyinFeedChangedViews addObject:view];
    }

    if (view.layer.mask != saved.mask) {
        saved.originalMask = view.layer.mask;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        view.layer.mask = saved.mask;
        [CATransaction commit];
    }
}

static void DyyinFeedUpdatePlayerDecorations(UIViewController *controller) {
    UIView *root=controller.viewIfLoaded;
    if (!root || !root.window) return;
    BOOL active=DyyinFeedCanExpand(root);

    for (NSString *key in @[@"topGauissianBlurView", @"bottomGaussianBlurView"]) {
        id value=DyyinRead(controller,key);
        if (![value isKindOfClass:UIView.class] || ((UIView *)value).window!=root.window) continue;
        if (active) DyyinFeedHideDecoration((UIView *)value);
        else DyyinFeedRestoreChrome((UIView *)value);
    }
}

static void DyyinFeedClearBarAppearance(UITabBar *bar) {
    NSDictionary *saved=objc_getAssociatedObject(bar,&DyyinFeedBarAppearanceKey);
    UITabBarAppearance *standard=bar.standardAppearance;
    UITabBarAppearance *scroll=nil;
    if (DyyinOSAtLeast(15)) scroll=bar.scrollEdgeAppearance;
    id nativeStandard=saved && [standard isEqual:saved[@"appliedStandard"]] ? saved[@"standard"] : standard;
    id nativeScroll=saved && [scroll isEqual:saved[@"appliedScroll"]] ? saved[@"scroll"] : scroll ?: NSNull.null;
    if (saved && [standard isEqual:saved[@"appliedStandard"]] &&
        [(scroll ?: NSNull.null) isEqual:saved[@"appliedScroll"]]) return;
    UITabBarAppearance *clearStandard=[nativeStandard copy];
    clearStandard.backgroundColor=UIColor.clearColor; clearStandard.backgroundEffect=nil;
    clearStandard.backgroundImage=nil; clearStandard.shadowColor=UIColor.clearColor; clearStandard.shadowImage=nil;
    UITabBarAppearance *clearScroll=nativeScroll==NSNull.null ? [clearStandard copy] : [nativeScroll copy];
    clearScroll.backgroundColor=UIColor.clearColor; clearScroll.backgroundEffect=nil;
    clearScroll.backgroundImage=nil; clearScroll.shadowColor=UIColor.clearColor; clearScroll.shadowImage=nil;
    bar.standardAppearance=clearStandard;
    id appliedScroll=NSNull.null;
    if (DyyinOSAtLeast(15)) { bar.scrollEdgeAppearance=clearScroll; appliedScroll=bar.scrollEdgeAppearance; }
    objc_setAssociatedObject(bar,&DyyinFeedBarAppearanceKey,@{@"standard":nativeStandard,@"scroll":nativeScroll,
        @"appliedStandard":bar.standardAppearance,@"appliedScroll":appliedScroll},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [DyyinFeedChangedViews addObject:bar];
}

static void DyyinFeedTransparent(UIView *view, BOOL hide) {
    if (!view) return;
    NSDictionary *saved = objc_getAssociatedObject(view, &DyyinFeedChromeKey);
    BOOL stillApplied = hide ? view.hidden : [view.backgroundColor isEqual:UIColor.clearColor];
    if (!saved || !stillApplied) {
        objc_setAssociatedObject(view, &DyyinFeedChromeKey, @{
            @"hide": @(hide), @"hidden": @(view.hidden), @"background": view.backgroundColor ?: NSNull.null
        }, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DyyinFeedChangedViews addObject:view];
    }
    BOOL writing=DyyinFeedWritingChrome;
    DyyinFeedWritingChrome=YES;
    @try {
        [UIView performWithoutAnimation:^{
            if (hide) view.hidden=YES;
            else view.backgroundColor=UIColor.clearColor;
        }];
    } @finally { DyyinFeedWritingChrome=writing; }
}

static void DyyinFeedRestoreSubtree(UIView *root) {

    NSMutableArray<UIView *> *affected=[NSMutableArray new];
    for (UIView *view in DyyinFeedChangedViews.allObjects)
        if (!root || [view isDescendantOfView:root]) [affected addObject:view];
    NSArray<UIView *> *views = [affected sortedArrayUsingComparator:^NSComparisonResult(UIView *first, UIView *second) {
        NSUInteger firstDepth = 0, secondDepth = 0;
        for (UIView *view = first.superview; view; view = view.superview) firstDepth++;
        for (UIView *view = second.superview; view; view = view.superview) secondDepth++;
        if (firstDepth == secondDepth) return NSOrderedSame;
        return firstDepth > secondDepth ? NSOrderedAscending : NSOrderedDescending;
    }];
    for (UIView *view in views) {
        if (root && ![view isDescendantOfView:root]) continue;
        DyyinFeedRestoreFrame(view);
        DyyinFeedRestoreGradient(view);
        DyyinFeedRestoreChrome(view);
        DyyinFeedRestoreClipping(view);
        if ([view isKindOfClass:UITableView.class]) [view setNeedsLayout];
        [DyyinFeedChangedViews removeObject:view];
    }
}

static BOOL DyyinFeedHasVisiblePage(void) {
    for (UIViewController *controller in DyyinFeedControllers.allObjects) {
        UIView *root = controller.viewIfLoaded;
        if (!root || !DyyinFeedPageController(controller) || !root.window ||
            root.window != DyyinActiveWindow() || !DyyinFeedTransitionContext(controller)) continue;
        BOOL visible=YES;
        for (UIView *ancestor=root; ancestor; ancestor=ancestor.superview)
            if (ancestor.hidden || ancestor.alpha<.01) { visible=NO; break; }
        if (!visible) continue;
        CGRect frame = [root convertRect:root.bounds toView:root.window];
        CGRect windowBounds=root.window.bounds;
        BOOL intersects=CGRectGetMaxX(frame)>CGRectGetMinX(windowBounds) &&
            CGRectGetMinX(frame)<CGRectGetMaxX(windowBounds) &&
            CGRectGetMaxY(frame)>CGRectGetMinY(windowBounds) &&
            CGRectGetMinY(frame)<CGRectGetMaxY(windowBounds);
        if (CGRectGetWidth(frame)>0 && CGRectGetHeight(frame)>0 && intersects &&
            CGRectGetWidth(frame)>=CGRectGetWidth(windowBounds)*.65 &&
            CGRectGetHeight(frame)>=CGRectGetHeight(windowBounds)*.65) return YES;
    }
    return NO;
}

static BOOL DyyinFeedHasTransitionPage(void) {
    for (UIViewController *controller in DyyinFeedControllers.allObjects) {
        UIView *root=controller.viewIfLoaded;
        if (!root || !root.window || root.window!=DyyinActiveWindow() || !DyyinFeedPageController(controller) ||
            !DyyinFeedTransitionContext(controller)) continue;
        BOOL transformed=NO;
        for (UIView *ancestor=root; ancestor && ancestor!=root.window; ancestor=ancestor.superview)
            if (!CGAffineTransformIsIdentity(ancestor.transform) && fabs(ancestor.transform.tx)>1) { transformed=YES; break; }
        CGRect frame=[root convertRect:root.bounds toView:root.window];
        UIWindow *window=root.window;
        BOOL shifted=fabs(CGRectGetMinX(frame)-CGRectGetMinX(window.bounds))>1 &&
            fabs(CGRectGetWidth(frame)-CGRectGetWidth(window.bounds))<2;
        if (controller.transitionCoordinator) transformed=YES;
        UIViewController *navigation=controller.navigationController;
        if (navigation.transitionCoordinator) transformed=YES;
        if ((!transformed && !shifted) || CGRectGetWidth(frame)<=0 || CGRectGetHeight(frame)<=0) continue;
        if (CGRectGetMaxX(frame)>CGRectGetMinX(window.bounds) &&
            CGRectGetMinX(frame)<CGRectGetMaxX(window.bounds)) return YES;
    }
    return NO;
}

static BOOL DyyinFeedTabChromeActive(UIView *bar) {
    if (!NSThread.isMainThread) return NO;
    if (DyyinTabBarStyleMode()) return YES;
    if (!DyyinFeedFullscreenEnabled) return NO;
    NSMutableArray *pending=[NSMutableArray arrayWithArray:bar.subviews];
    id buttons=DyyinRead(bar,@"tabBarButtons");
    if ([buttons isKindOfClass:NSArray.class]) [pending addObjectsFromArray:buttons];
    NSUInteger visited=0;
    while (pending.count && visited++<96) {
        id button=pending.lastObject; [pending removeLastObject];
        if (DyyinFeedIsClass(button,@"AWENormalModeTabBarGeneralButton") &&
            [DyyinRead(button,@"status") integerValue]==2) {
            NSString *label=DyyinRead(button,@"accessibilityLabel");
            BOOL feed=[label isEqualToString:@"首页"] || [label isEqualToString:@"朋友"];

            BOOL active=feed || DyyinFeedHasTransitionPage();
            objc_setAssociatedObject(bar,&DyyinFeedTabSelectionKey,@(active ? 2 : -1),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return active;
        }
        if ([button isKindOfClass:UIView.class]) [pending addObjectsFromArray:[button subviews]];
    }
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || bar.hidden || bar.alpha<.01)
        return [objc_getAssociatedObject(bar,&DyyinFeedTabSelectionKey) integerValue]>0;
    BOOL active=DyyinFeedVisible(bar) && DyyinFeedHasVisiblePage();
    objc_setAssociatedObject(bar,&DyyinFeedTabSelectionKey,@(active),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return active;
}

static void DyyinFeedUpdateTabBar(UIView *bar) {
    if (!NSThread.isMainThread || DyyinFeedUpdatingBar) return;
    DyyinFeedUpdatingBar=YES;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    @try {
    BOOL active=DyyinFeedTabChromeActive(bar);
    NSMutableArray *backgrounds = [NSMutableArray new];
    for (NSString *key in @[@"backgroundView", @"skinContainerView", @"separatorLine", @"awe_blurView",
        @"darkBackgroundImageView", @"lightBackgroundImageView", @"compactModeBackgroundView"]) {

        Ivar ivar = class_getInstanceVariable(object_getClass(bar), [[@"_" stringByAppendingString:key] UTF8String]);
        const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
        id view = type && type[0] == '@' && type[1] != '?' ? object_getIvar(bar, ivar) : nil;
        if ([view isKindOfClass:UIView.class] && view != bar) [backgrounds addObject:view];
    }
    for (UIView *view in bar.subviews) {
        CGRect frame=view.frame;
        BOOL plainBackground=view.class==UIView.class && view.subviews.count==0 &&
            !view.gestureRecognizers.count && view!=DyyinRead(bar,@"customCoverView") &&
            CGRectGetHeight(bar.bounds)>0 && fabs(CGRectGetMinX(frame)-CGRectGetMinX(bar.bounds))<=1 &&
            fabs(CGRectGetWidth(frame)-CGRectGetWidth(bar.bounds))<=1 &&
            (fabs(CGRectGetHeight(frame)-CGRectGetHeight(bar.bounds))<=1 ||
             (CGRectGetHeight(frame)>0 && CGRectGetHeight(frame)<=1));
        if ((plainBackground || [NSStringFromClass(view.class) containsString:@"BarBackground"]) && ![backgrounds containsObject:view])
            [backgrounds addObject:view];
    }
    if (active) {
        if ([bar isKindOfClass:UITabBar.class]) DyyinFeedClearBarAppearance((UITabBar *)bar);
        DyyinFeedTransparent(bar, NO);
        for (UIView *view in backgrounds) {
            DyyinFeedHideDecoration(view);
            ((DyyinFeedDecorationV103 *)objc_getAssociatedObject(view,&DyyinFeedDecorationKey)).tabBar=bar;
        }
    } else {
        DyyinFeedRestoreChrome(bar);
        for (UIView *view in backgrounds) DyyinFeedRestoreChrome(view);
    }
    DyyinApplyTabBarStyle(bar,DyyinTabBarStyleMode());
    for (UIView *snapshot in DyyinFeedSnapshots.allObjects) {
        DyyinFeedSnapshotStateV103 *state=objc_getAssociatedObject(snapshot,&DyyinFeedSnapshotKey);
        if (snapshot.window==bar.window) DyyinFeedUpdateSnapshot(state.controller);
    }
    } @finally { [CATransaction commit]; DyyinFeedUpdatingBar=NO; }
}

static BOOL DyyinFeedSnapshotCovered(UIView *snapshot, UIView *root) {
    if (!snapshot.window || snapshot.window!=root.window || !DyyinFeedCanExpand(root)) return NO;
    CGRect frame=[snapshot convertRect:snapshot.bounds toView:snapshot.window];
    for (UIView *bar in DyyinFeedTabBars.allObjects) {
        if (bar.window!=snapshot.window || !DyyinFeedVisible(bar) || !DyyinFeedTabChromeActive(bar)) continue;
        CGRect barFrame=[bar convertRect:bar.bounds toView:bar.window];
        if (fabs(frame.origin.x-barFrame.origin.x)<=1 && fabs(frame.origin.y-barFrame.origin.y)<=1 &&
            fabs(frame.size.width-barFrame.size.width)<=1 && fabs(frame.size.height-barFrame.size.height)<=1) return YES;
    }
    return NO;
}

static void DyyinFeedUpdateSnapshot(UIViewController *controller) {
    UIView *snapshot=DyyinRead(controller,@"tabbarSnapshotView");
    UIView *root=controller.viewIfLoaded;
    if (![snapshot isKindOfClass:UIView.class] || snapshot==root) return;
    DyyinFeedSnapshotStateV103 *state=objc_getAssociatedObject(snapshot,&DyyinFeedSnapshotKey);
    if (!state && DyyinFeedFullscreenEnabled) {
        state=[DyyinFeedSnapshotStateV103 new]; state.controller=controller;
        objc_setAssociatedObject(snapshot,&DyyinFeedSnapshotKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DyyinFeedSnapshots addObject:snapshot];
    }

    if (DyyinFeedSnapshotCovered(snapshot,root)) {
        DyyinFeedHideDecoration(snapshot);
        ((DyyinFeedDecorationV103 *)objc_getAssociatedObject(snapshot,&DyyinFeedDecorationKey)).anchor=root;
    } else DyyinFeedRestoreChrome(snapshot);
}

static void DyyinFeedUpdateProgressBacking(id progress, UIView *backing) {
    if (![backing isKindOfClass:UIView.class] || !NSThread.isMainThread) return;
    objc_setAssociatedObject(backing, &DyyinFeedProgressBackingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (objc_getAssociatedObject(backing, &DyyinFeedChromeKey)) DyyinFeedRestoreChrome(backing);
    [DyyinFeedProgressObjects addObject:progress];

    id interaction = DyyinRead(progress, @"interactionController");
    UIView *anchor = [interaction isKindOfClass:UIViewController.class] ? [interaction viewIfLoaded] : nil;
    if (!anchor.window && backing.superview.window) anchor=backing.superview;
    if (!anchor) anchor=backing.superview ?: ((DyyinFeedDecorationV103 *)objc_getAssociatedObject(backing,&DyyinFeedDecorationKey)).anchor;
    BOOL active=DyyinFeedProgressActive(anchor);

    if (active) {
        DyyinFeedHideDecoration(backing);
        DyyinFeedDecorationV103 *state=objc_getAssociatedObject(backing,&DyyinFeedDecorationKey);
        state.anchor=anchor;
    }
    else DyyinFeedRestoreChrome(backing);

}

static void DyyinFeedUpdateProgress(id progress) {
    if (!progress || !NSThread.isMainThread || DyyinFeedUpdatingProgress) return;
    DyyinFeedUpdatingProgress = YES;
    @try {
    [DyyinFeedProgressObjects addObject:progress];
    UIView *backing=DyyinRead(progress,@"progressSliderUnderView");
    UIView *container=DyyinRead(progress,@"progressContainerView");
    UIView *anchor=[container isKindOfClass:UIView.class] ? container :
        ([backing isKindOfClass:UIView.class] ? backing.superview : nil);
    BOOL active=DyyinFeedProgressActive(anchor);

    if ([backing isKindOfClass:UIView.class]) {

        DyyinFeedUpdateProgressBacking(progress,backing);
    }
    for (NSString *key in @[@"progressContainerView",@"progressSlider",@"fakeProgressSlider",@"playBackSlider"]) {
        id view=DyyinRead(progress,key);
        if (![view isKindOfClass:UIView.class]) continue;
        if (active) DyyinFeedTransparent(view,NO);
        else DyyinFeedRestoreChrome(view);
    }
    } @finally { DyyinFeedUpdatingProgress = NO; }
}

static void DyyinFeedClearBoundaryViews(UIView *root) {
    for (UIView *view in root.subviews) {
        if (objc_getAssociatedObject(view, &DyyinFeedProgressBackingKey)) continue;
        CGRect frame=view.frame;
        CGFloat red=0,green=0,blue=0,alpha=0;
        BOOL dark=[view.backgroundColor getRed:&red green:&green blue:&blue alpha:&alpha] &&
            red<.15 && green<.15 && blue<.15 && alpha>.5;
        BOOL seam=view.class==UIView.class && CGRectGetWidth(frame)>=CGRectGetWidth(root.bounds)-2 &&
            CGRectGetHeight(frame)>0 && CGRectGetHeight(frame)<=8 &&
            fabs(CGRectGetMaxY(frame)-CGRectGetMaxY(root.bounds))<=8;
        if (seam && dark) DyyinFeedTransparent(view,NO);
    }
}

static void DyyinFeedLayoutController(UIViewController *controller) {
    if (!DyyinFeedFullscreenEnabled || !controller || !NSThread.isMainThread || DyyinFeedUpdatingController) return;
    objc_setAssociatedObject(controller,&DyyinFeedPendingLayoutKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DyyinFeedUpdatingController=YES;
    @try {
    [DyyinFeedControllers addObject:controller];
    UIView *root = controller.viewIfLoaded;
    if (![root isKindOfClass:UIView.class]) return;
    objc_setAssociatedObject(root, &DyyinFeedPageRootKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (DyyinFeedFullscreenEnabled && UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (!DyyinFeedCanExpand(root)) {

        BOOL keepTransitionPresentation=DyyinFeedPageController(controller) &&
            DyyinFeedTransitionContext(controller) && DyyinFeedHasTransitionPage();
        if (!keepTransitionPresentation) DyyinFeedRestoreSubtree(root);
    } else if (DyyinFeedIsClass(controller, @"AWEDPlayerFeedPlayerViewController") ||
               DyyinFeedIsClass(controller, @"AWEDPlayerViewController_Merge") ||
               DyyinFeedIsClass(controller, @"AWEAwemePlayVideoViewController") ||
               DyyinFeedIsClass(controller, @"AWEPlayVideoViewController") ||
               DyyinFeedIsClass(controller, @"AWEStoryPlayerViewController")) {
        DyyinFeedFillPlayer(controller);
        DyyinFeedUpdatePlayerDecorations(controller);
        if (DyyinFeedIsClass(controller,@"AWEStoryPlayerViewController")) DyyinFeedFillAlbumMedia(root,root);
    } else if (DyyinFeedRichController(controller)) {
        DyyinFeedFillAlbumMedia(root,root);
    } else if (DyyinFeedIsClass(controller,@"AWEImageAwemeDisplayViewController")) {
        DyyinFeedFillMediaPath(DyyinRead(controller,@"imageView"),root);
        DyyinFeedFillMediaPath(DyyinRead(controller,@"backgroundImageView"),root);
    } else if (DyyinFeedIsClass(controller, @"AWELiveNewPreStreamViewController") ||
               DyyinFeedIsClass(controller, @"AWEFeedLiveMultiTabPreviewStreamViewController")) {
        id stream = DyyinRead(controller, @"streamView");
        if ([stream isKindOfClass:UIView.class] && [stream isDescendantOfView:root]) {
            for (NSString *key in @[@"streamPlayerView",@"liveBackgroundView",@"liveCoverImageView",@"liveCoverBlurView",@"gaussMaskView",@"bottomGradientView"]) {
                UIView *surface=DyyinRead(stream,key);
                if (![surface isKindOfClass:UIView.class] || surface==root ||
                    (surface.superview && ![surface isDescendantOfView:root])) continue;
                DyyinFeedTrackSurface(surface,root,[key isEqual:@"bottomGradientView"]);
                ((DyyinFeedSurfaceV103 *)objc_getAssociatedObject(surface,&DyyinFeedSurfaceKey)).liveStream=stream;
                if ([key isEqual:@"bottomGradientView"]) DyyinFeedAlignLiveGradient(surface,root);
                else DyyinFeedFillMediaPath(surface,root);
            }
        }
    } else if (DyyinFeedIsClass(controller, @"AWEPlayInteractionViewController")) {
        DyyinFeedUpdateProgress(DyyinRead(controller,@"progressController"));
        DyyinFeedClearBoundaryViews(root);
    }
    if (DyyinFeedIsClass(controller,@"AWEAwemeDetailTableViewController")) {
        for (UIView *sibling in root.subviews)
            if (DyyinFeedIsClass(sibling,@"AWECommentInputBackgroundView") || DyyinFeedIsClass(sibling,@"AWECommentInputLynxBackgroundView"))
                DyyinFeedUpdateBottomAccessory(sibling);
        DyyinFeedUpdateDetailBottom(DyyinRead(controller,@"bottomBarCoordinator"));
    }
    if (DyyinFeedIsClass(controller,@"AWEFeedTableViewController")) DyyinFeedUpdateSnapshot(controller);
    } @finally {
        DyyinFeedUpdatingController=NO;

    }
}

static void DyyinFeedScheduleController(UIViewController *controller) {
    if (!DyyinFeedFullscreenEnabled || !controller || !NSThread.isMainThread ||
        objc_getAssociatedObject(controller,&DyyinFeedPendingLayoutKey)) return;
    NSObject *token=[NSObject new];
    objc_setAssociatedObject(controller,&DyyinFeedPendingLayoutKey,token,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *weakController=controller;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *current=weakController;
        if (!current || objc_getAssociatedObject(current,&DyyinFeedPendingLayoutKey)!=token) return;
        objc_setAssociatedObject(current,&DyyinFeedPendingLayoutKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if ([DyyinFeedControllers containsObject:current]) DyyinFeedLayoutController(current);
    });
}

static BOOL DyyinFeedReadPreference(id preferences, SEL selector, NSString *key) {
    if (DyyinFeedFullscreenEnabled && preferences == NSUserDefaults.standardUserDefaults &&
        [key isEqualToString:@"DYYYEnableFullScreen"]) return NO;
    return ((BOOL (*)(id, SEL, id))DyyinFeedOriginalPreference)(preferences, selector, key);
}

static void DyyinFeedInstallMethod(Class cls, SEL selector, BOOL booleanResult, BOOL playerLayout) {
    NSString *key = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(cls), NSStringFromSelector(selector)];
    if ([DyyinFeedInstalledHooks containsObject:key]) return;
    Method method = DyyinFeedCachedMethod(cls, selector);
    if (!DyyinFeedMethodMatches(method, booleanResult)) {
        DyyinRecordHook([@"视频播放 / " stringByAppendingString:key], NO);
        return;
    }
    __block IMP original = NULL;
    IMP replacement;
    if (booleanResult) {
        replacement = imp_implementationWithBlock(^BOOL(id element) {
            [DyyinFeedGuideInstances addObject:element];
            if (DyyinBool(@"playback.blockAutoLive")) return NO;
            return ((BOOL (*)(id, SEL))original)(element, selector);
        });
    } else if (playerLayout) {
        replacement = imp_implementationWithBlock(^(id controller) {
            if (sel_isEqual(selector, @selector(viewWillLayoutSubviews))) {
                ((void (*)(id, SEL))original)(controller, selector);
                return;
            }
            ((void (*)(id, SEL))original)(controller, selector);
            [DyyinFeedControllers addObject:controller];
            if (sel_isEqual(selector,@selector(viewDidLayoutSubviews)) || sel_isEqual(selector,NSSelectorFromString(@"willDisplay")) ||
                sel_isEqual(selector,NSSelectorFromString(@"prepareForDisplay"))) DyyinFeedLayoutController(controller);
            else DyyinFeedScheduleController(controller);
        });
    } else {
        replacement = imp_implementationWithBlock(^(id element) {
            [DyyinFeedGuideInstances addObject:element];
            if (DyyinBool(@"playback.blockAutoLive")) return;
            ((void (*)(id, SEL))original)(element, selector);
        });
    }
    BOOL installed = DyyinHook(cls, selector, replacement, &original);
    if (installed) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
    DyyinRecordHook([@"视频播放 / " stringByAppendingString:key], installed);
}

static BOOL DyyinFeedOwnMethod(Class cls, SEL selector) {
    unsigned count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    BOOL found = NO;
    for (unsigned index = 0; index < count; index++)
        if (sel_isEqual(method_getName(methods[index]), selector)) { found = YES; break; }
    free(methods);
    return found;
}

static BOOL DyyinFeedGuideClass(Class cls, Class guide) {
    if (!guide) return NO;
    for (Class current = cls; current; current = class_getSuperclass(current))
        if (current == guide) return YES;
    return NO;
}

static void DyyinFeedRefreshAutoEnableRequests(void) {
    BOOL blocked = DyyinBool(@"playback.blockAutoLive");
    if (blocked == DyyinFeedLastBlockAutoLive) return;
    DyyinFeedLastBlockAutoLive = blocked;
    NSArray *objects;
    @synchronized (DyyinFeedAutoEnableInstances) { objects = DyyinFeedAutoEnableInstances.allObjects; }
    for (id object in objects) {
        NSDictionary *requests;
        @synchronized (DyyinFeedAutoEnableInstances) {
            requests = [objc_getAssociatedObject(object, &DyyinFeedAutoEnableRequestsKey) copy];
        }
        for (NSString *name in requests) {
            SEL selector = NSSelectorFromString(name);
            NSMethodSignature *signature = [object methodSignatureForSelector:selector];
            if (!signature || signature.numberOfArguments != 3 || strcmp(signature.methodReturnType, "v")) continue;
            const char *argument = [signature getArgumentTypeAtIndex:2];
            if (strcmp(argument, "B") && strcmp(argument, "c")) continue;
            id previousObject = DyyinFeedAutoEnableRefreshObject;
            SEL previousSelector = DyyinFeedAutoEnableRefreshSelector;
            DyyinFeedAutoEnableRefreshObject = object;
            DyyinFeedAutoEnableRefreshSelector = selector;

            @try { ((void (*)(id, SEL, BOOL))objc_msgSend)(object, selector, [requests[name] boolValue]); }
            @finally {
                DyyinFeedAutoEnableRefreshObject = previousObject;
                DyyinFeedAutoEnableRefreshSelector = previousSelector;
            }
        }
    }
}

static void DyyinFeedInstallAutoControl(NSString *className, NSString *methodName,
                                       NSUInteger objectArguments, BOOL classMethod, BOOL booleanSetter) {
    Class cls = NSClassFromString(className);
    Class target = classMethod ? object_getClass(cls) : cls;
    if (!target) return;
    SEL selector = NSSelectorFromString(methodName);
    NSString *key = [NSString stringWithFormat:@"%@%@.%@", classMethod ? @"+" : @"-", className, methodName];
    if ([DyyinFeedInstalledHooks containsObject:key]) return;
    Method method = DyyinFeedCachedMethod(target, selector);
    NSMethodSignature *signature = method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    const char *result = signature.methodReturnType;
    NSUInteger arguments = booleanSetter ? 1 : objectArguments;
    BOOL compatible = signature && signature.numberOfArguments == arguments + 2 &&
        (booleanSetter ? !strcmp(result, "v") : (!strcmp(result, "B") || !strcmp(result, "c")));
    for (NSUInteger index = 0; compatible && index < arguments; index++) {
        const char *type = [signature getArgumentTypeAtIndex:index + 2];
        compatible = booleanSetter ? (!strcmp(type, "B") || !strcmp(type, "c")) : type[0] == '@';
    }
    if (!compatible || objectArguments > 3) {
        DyyinRecordHook([@"视频播放 / " stringByAppendingString:key], NO);
        return;
    }
    __block IMP original = NULL;
    IMP replacement;
    if (booleanSetter) {
        replacement = imp_implementationWithBlock(^(id object, BOOL enabled) {
            if (object != DyyinFeedAutoEnableRefreshObject || !sel_isEqual(selector, DyyinFeedAutoEnableRefreshSelector)) {
                @synchronized (DyyinFeedAutoEnableInstances) {
                    NSMutableDictionary *requests = [objc_getAssociatedObject(object, &DyyinFeedAutoEnableRequestsKey) mutableCopy] ?: [NSMutableDictionary new];
                    requests[methodName] = @(enabled);
                    objc_setAssociatedObject(object, &DyyinFeedAutoEnableRequestsKey, requests, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    [DyyinFeedAutoEnableInstances addObject:object];
                }
            }
            ((void (*)(id, SEL, BOOL))original)(object, selector,
                DyyinBool(@"playback.blockAutoLive") ? NO : enabled);
        });
    } else if (objectArguments == 1) {
        replacement = imp_implementationWithBlock(^BOOL(id object, id first) {
            if (DyyinBool(@"playback.blockAutoLive")) return NO;
            return ((BOOL (*)(id, SEL, id))original)(object, selector, first);
        });
    } else if (objectArguments == 2) {
        replacement = imp_implementationWithBlock(^BOOL(id object, id first, id second) {
            if (DyyinBool(@"playback.blockAutoLive")) return NO;
            return ((BOOL (*)(id, SEL, id, id))original)(object, selector, first, second);
        });
    } else if (objectArguments == 3) {
        replacement = imp_implementationWithBlock(^BOOL(id object, id first, id second, id third) {
            if (DyyinBool(@"playback.blockAutoLive")) return NO;
            return ((BOOL (*)(id, SEL, id, id, id))original)(object, selector, first, second, third);
        });
    } else {
        replacement = imp_implementationWithBlock(^BOOL(id object) {
            if (DyyinBool(@"playback.blockAutoLive")) return NO;
            return ((BOOL (*)(id, SEL))original)(object, selector);
        });
    }
    BOOL installed = DyyinHook(target, selector, replacement, &original);
    if (installed) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
    DyyinRecordHook([@"视频播放 / " stringByAppendingString:key], installed);
}

static BOOL DyyinFeedChromeActive(UIView *view) {
    if (!NSThread.isMainThread) return NO;
    for (UIView *ancestor=view;ancestor;ancestor=ancestor.superview)
        if (DyyinFeedIsClass(ancestor,@"AWENormalModeTabBar"))
            return DyyinFeedTabChromeActive(ancestor);
    DyyinFeedDecorationV103 *decoration=objc_getAssociatedObject(view,&DyyinFeedDecorationKey);

    UIView *bar=decoration.tabBar;
    if (bar && bar.window && bar.window==view.window) return DyyinFeedTabChromeActive(bar);
    if (!DyyinFeedFullscreenEnabled) return NO;
    DyyinFeedSnapshotStateV103 *snapshot=objc_getAssociatedObject(view,&DyyinFeedSnapshotKey);
    if (snapshot) return DyyinFeedSnapshotCovered(view,snapshot.controller.viewIfLoaded);
    if (objc_getAssociatedObject(view,&DyyinFeedProgressBackingKey) && decoration.anchor)
        return DyyinFeedProgressActive(decoration.anchor);
    if (objc_getAssociatedObject(view,&DyyinFeedAccessoryOwnerKey)) {
        UIViewController *detail=DyyinFeedDetailOwnerForView(view);
        return detail && DyyinFeedNormalContext(detail) && DyyinFeedVisible(view) &&
            ![DyyinRead(detail,@"keyboardShow") boolValue];
    }
    if (decoration.anchor) {
        UIView *anchor=decoration.anchor;
        UIViewController *detail=DyyinFeedDetailOwnerForView(anchor);
        return anchor.window && CGRectGetHeight(anchor.window.bounds)>CGRectGetWidth(anchor.window.bounds) &&
            ((detail && DyyinFeedTransitionContext(detail)) ||
             DyyinFeedNormalContext(DyyinFeedControllerForView(anchor)));
    }
    return DyyinFeedProgressActive(DyyinFeedControllerForView(view).viewIfLoaded);
}

static BOOL DyyinFeedNeedsOverflow(DyyinFeedClippingV103 *saved) {
    if (!DyyinFeedFullscreenEnabled || !NSThread.isMainThread) return NO;
    for (UIView *owner in saved.owners.allObjects) {
        DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(owner,&DyyinFeedSurfaceKey);
        UIView *stream=surface.liveStream;
        if (stream && DyyinFeedLiveNativeLayout(stream,nil,(CGRect){0})) continue;
        if (surface.gradient && surface.shifted && DyyinFeedCanExpand(surface.root) &&
            [owner isDescendantOfView:surface.root] &&
            fabs(CGRectGetMaxY([owner convertRect:owner.bounds toView:owner.window])-CGRectGetMaxY(owner.window.bounds))<=1)
            return YES;
        DyyinFeedGeometryV103 *geometry=objc_getAssociatedObject(owner,&DyyinFeedGeometryKey);
        if ((UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || DyyinFeedHorizontalPage(owner)) && geometry &&
            geometry.parent==owner.superview && geometry.window==owner.window &&
            CGRectEqualToRect(geometry.windowBounds,owner.window.bounds) &&
            CGRectEqualToRect(geometry.applied,owner.frame)) return YES;
        if (!DyyinFeedCanExpand(owner)) continue;
        CGRect native = DyyinFeedNativeFrame(owner);
        CGRect target = DyyinFeedViewportFrame(owner, native);
        CGRect canvas = [owner.superview convertRect:target toView:owner.window];
        if (CGRectEqualToRect(owner.frame, target) &&
            fabs(CGRectGetMaxY(canvas) - CGRectGetMaxY(DyyinFeedPageCanvas(owner))) <= 1 &&
            CGRectGetHeight(canvas) >= CGRectGetHeight(owner.window.bounds) * .65) return YES;
    }
    return NO;
}

static void DyyinFeedMaskTip(UIView *view, BOOL hide) {
    CALayer *layer=view.layer;
    DyyinFeedDecorationV103 *state=objc_getAssociatedObject(layer,&DyyinFeedTipMaskKey);
    if (!view || (hide == (state!=nil))) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (hide) {
        state=[DyyinFeedDecorationV103 new];
        state.originalMask=layer.mask;
        state.mask=[CALayer layer];
        state.mask.opacity=0;
        objc_setAssociatedObject(layer,&DyyinFeedTipMaskKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        layer.mask=state.mask;
        [DyyinFeedMaskedTips addObject:view];
    } else {
        objc_setAssociatedObject(layer,&DyyinFeedTipMaskKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (layer.mask==state.mask) layer.mask=state.originalMask;
        [DyyinFeedMaskedTips removeObject:view];
    }
    [CATransaction commit];
}

static void DyyinFeedUpdateTip(UIView *view, BOOL guide) {
    if (!NSThread.isMainThread) return;
    BOOL hide=DyyinFeedHideLiveTip && view.window!=nil;
    if (!guide) { DyyinFeedMaskTip(view,hide); return; }
    NSArray *old=objc_getAssociatedObject(view,&DyyinFeedGuidePartsKey);
    if (!hide && !old.count) return;
    NSMutableArray *parts=[NSMutableArray array];
    if (hide) {
        UIView *landscape=DyyinRead(view,@"landscapeContainer");
        for (NSString *key in @[@"lableContainer",@"leftLine",@"rightLine"]) {
            UIView *part=DyyinRead(view,key);
            if ([part isKindOfClass:UIView.class] && part!=view && [part isDescendantOfView:view] &&
                ![landscape isDescendantOfView:part]) [parts addObject:part];
        }
    }
    if ([old isEqualToArray:parts]) {
        for (UIView *part in parts) DyyinFeedMaskTip(part,YES);
        return;
    }
    for (UIView *part in old) if (![parts containsObject:part]) DyyinFeedMaskTip(part,NO);
    for (UIView *part in parts) DyyinFeedMaskTip(part,YES);
    objc_setAssociatedObject(view,&DyyinFeedGuidePartsKey,hide ? parts : nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DyyinFeedInstallTip(NSString *name, SEL selector, BOOL guide) {
    Class cls=NSClassFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.tip.%@",name,NSStringFromSelector(selector)];
    if (!cls || [DyyinFeedInstalledHooks containsObject:key] ||
        !DyyinFeedMethodMatches(DyyinFeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP hook=imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id,SEL))original)(view,selector);
        DyyinFeedUpdateTip(view,guide);
    });
    if (DyyinHook(cls,selector,hook,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(hook);
}

static void DyyinFeedInstallChromeWrites(void) {
    NSString *key=@"feedChromeWrites";
    if ([DyyinFeedInstalledHooks containsObject:key]) return;
    __block IMP colorOriginal=NULL, hiddenOriginal=NULL, clipsOriginal=NULL, masksOriginal=NULL;
    __block IMP transformOriginal=NULL, alphaOriginal=NULL, maskOriginal=NULL;
    SEL colorSelector=@selector(setBackgroundColor:), hiddenSelector=@selector(setHidden:);
    IMP colorHook=imp_implementationWithBlock(^(UIView *view,UIColor *color) {
        NSDictionary *saved=objc_getAssociatedObject(view,&DyyinFeedChromeKey);
        if (saved && ![saved[@"hide"] boolValue] && !DyyinFeedWritingChrome && DyyinFeedChromeActive(view)) {
            NSMutableDictionary *latest=[saved mutableCopy]; latest[@"background"]=color ?: NSNull.null;
            objc_setAssociatedObject(view,&DyyinFeedChromeKey,latest,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            color=UIColor.clearColor;
        }
        ((void (*)(id,SEL,id))colorOriginal)(view,colorSelector,color);
    });
    IMP hiddenHook=imp_implementationWithBlock(^(UIView *view,BOOL hidden) {
        BOOL pageRoot = objc_getAssociatedObject(view, &DyyinFeedPageRootKey) != nil;
        BOOL wasHidden = pageRoot && view.hidden;
        NSDictionary *saved=objc_getAssociatedObject(view,&DyyinFeedChromeKey);
        if (saved && [saved[@"hide"] boolValue] && !DyyinFeedWritingChrome && DyyinFeedChromeActive(view)) {
            NSMutableDictionary *latest=[saved mutableCopy]; latest[@"hidden"]=@(hidden);
            objc_setAssociatedObject(view,&DyyinFeedChromeKey,latest,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            hidden=YES;
        }
        ((void (*)(id,SEL,BOOL))hiddenOriginal)(view,hiddenSelector,hidden);
        if (wasHidden && !hidden) {
            DyyinFeedLayoutController(DyyinFeedControllerForView(view));
            DyyinFeedScheduleRefresh();
        }
    });
    IMP transformHook = imp_implementationWithBlock(^(UIView *view, CGAffineTransform transform) {
        BOOL pageRoot = objc_getAssociatedObject(view, &DyyinFeedPageRootKey) != nil;
        BOOL wasTransformed = pageRoot && !CGAffineTransformIsIdentity(view.transform);
        ((void (*)(id, SEL, CGAffineTransform))transformOriginal)(view, @selector(setTransform:), transform);
        DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(view,&DyyinFeedSurfaceKey);
        if (surface.gradient && !DyyinFeedWritingFrame && NSThread.isMainThread)
            DyyinFeedAlignLiveGradient(view,surface.root);
        if (wasTransformed && CGAffineTransformIsIdentity(transform)) {
            DyyinFeedLayoutController(DyyinFeedControllerForView(view));
            DyyinFeedScheduleRefresh();
        }
    });
    IMP alphaHook = imp_implementationWithBlock(^(UIView *view, CGFloat alpha) {
        BOOL pageRoot = objc_getAssociatedObject(view, &DyyinFeedPageRootKey) != nil;
        BOOL wasTransparent = pageRoot && view.alpha < .01;
        ((void (*)(id, SEL, CGFloat))alphaOriginal)(view, @selector(setAlpha:), alpha);
        if (wasTransparent && alpha >= .01) {
            DyyinFeedLayoutController(DyyinFeedControllerForView(view));
            DyyinFeedScheduleRefresh();
        }
    });
    IMP clipsHook = imp_implementationWithBlock(^(UIView *view, BOOL clips) {
        DyyinFeedClippingV103 *saved = objc_getAssociatedObject(view, &DyyinFeedClippingKey);
        if (saved && !DyyinFeedWritingClipping && NSThread.isMainThread) {
            saved.original = clips;
            if (DyyinFeedNeedsOverflow(saved)) clips = NO;
        }
        BOOL writing = DyyinFeedWritingClipping;
        DyyinFeedWritingClipping = YES;
        @try { ((void (*)(id, SEL, BOOL))clipsOriginal)(view, @selector(setClipsToBounds:), clips); }
        @finally { DyyinFeedWritingClipping = writing; }
    });
    IMP masksHook = imp_implementationWithBlock(^(CALayer *layer, BOOL clips) {
        DyyinFeedClippingV103 *saved = objc_getAssociatedObject(layer, &DyyinFeedClippingKey);
        if (saved && !DyyinFeedWritingClipping && NSThread.isMainThread) {
            saved.original = clips;
            if (DyyinFeedNeedsOverflow(saved)) clips = NO;
        }
        ((void (*)(id, SEL, BOOL))masksOriginal)(layer, @selector(setMasksToBounds:), clips);
    });
    IMP maskHook=imp_implementationWithBlock(^(CALayer *layer,CALayer *mask) {
        DyyinFeedDecorationV103 *tip=objc_getAssociatedObject(layer,&DyyinFeedTipMaskKey);
        if (tip && mask!=tip.mask) { tip.originalMask=mask; mask=tip.mask; }
        DyyinFeedDecorationV103 *saved=objc_getAssociatedObject(layer,&DyyinFeedDecorationKey);
        if (saved && mask!=saved.mask && DyyinFeedChromeActive(saved.view)) {
            saved.originalMask=mask;
            mask=saved.mask;
        }
        if (saved) { [CATransaction begin]; [CATransaction setDisableActions:YES]; }
        ((void (*)(id,SEL,id))maskOriginal)(layer,@selector(setMask:),mask);
        if (saved) [CATransaction commit];
    });
    BOOL colorInstalled=DyyinHook(UIView.class,colorSelector,colorHook,&colorOriginal);
    BOOL hiddenInstalled=DyyinHook(UIView.class,hiddenSelector,hiddenHook,&hiddenOriginal);
    if (!colorInstalled) imp_removeBlock(colorHook);
    if (!hiddenInstalled) imp_removeBlock(hiddenHook);
    if (!DyyinHook(UIView.class, @selector(setClipsToBounds:), clipsHook, &clipsOriginal)) imp_removeBlock(clipsHook);
    if (!DyyinHook(CALayer.class, @selector(setMasksToBounds:), masksHook, &masksOriginal)) imp_removeBlock(masksHook);
    if (!DyyinHook(CALayer.class, @selector(setMask:), maskHook, &maskOriginal)) imp_removeBlock(maskHook);
    if (!DyyinHook(UIView.class, @selector(setTransform:), transformHook, &transformOriginal)) imp_removeBlock(transformHook);
    if (!DyyinHook(UIView.class, @selector(setAlpha:), alphaHook, &alphaOriginal)) imp_removeBlock(alphaHook);
    [DyyinFeedInstalledHooks addObject:key];
}

static UIViewController *DyyinFeedMediaOwner(UIView *view) {
    UIViewController *owner=DyyinFeedControllerForView(view);
    for (NSUInteger depth=0;owner && depth<16;depth++,owner=owner.parentViewController) {
        if (DyyinFeedIsClass(owner,@"AWEPlayVideoViewController") ||
            DyyinFeedIsClass(owner,@"AWEDPlayerFeedPlayerViewController") ||
            DyyinFeedIsClass(owner,@"AWEDPlayerViewController_Merge") ||
            DyyinFeedIsClass(owner,@"AWEAwemePlayVideoViewController") ||
            DyyinFeedIsClass(owner,@"AWEStoryPlayerViewController") || DyyinFeedRichController(owner) ||
            DyyinFeedIsClass(owner,@"AWEImageAwemeDisplayViewController") ||
            DyyinFeedIsClass(owner,@"AWELiveNewPreStreamViewController") ||
            DyyinFeedIsClass(owner,@"AWEFeedLiveMultiTabPreviewStreamViewController")) return owner;
    }
    return nil;
}

static void DyyinFeedWriteMediaFrame(UIView *view, CGRect requested, UIView *root, void (^write)(CGRect)) {
    DyyinFeedGeometryV103 *saved=objc_getAssociatedObject(view,&DyyinFeedGeometryKey);
    if (saved && CGRectEqualToRect(requested,saved.applied) && CGRectEqualToRect(view.frame,saved.applied))
        requested=DyyinFeedNativeFrame(view);
    CGRect target=requested;
    UIView *stream=DyyinFeedLiveStreamForSurface(view);
    BOOL protected=DyyinFeedLiveControlHost(view) || (stream && DyyinFeedLiveNativeLayout(stream,view,requested));
    if (protected) DyyinFeedRestoreRendererDrawables(view);
    BOOL keepPresentation=!protected && DyyinFeedFullscreenEnabled && saved &&
        (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || DyyinFeedHorizontalPage(view)) &&
        saved.parent==view.superview && saved.window==view.window &&
        CGRectEqualToRect(saved.windowBounds,view.window.bounds) && CGRectEqualToRect(requested,saved.original);
    if (keepPresentation) target=saved.applied;
    else if (!protected && root && view!=root && [view isDescendantOfView:root] && DyyinFeedCanExpand(view))
        target=DyyinFeedViewportFrame(view,requested);
    objc_setAssociatedObject(view,&DyyinFeedGeometryKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DyyinFeedRememberFrame(view,requested,target);
    BOOL writing=DyyinFeedWritingFrame;
    DyyinFeedWritingFrame=YES;
    @try {
        if (CGRectEqualToRect(target,requested)) write(target);
        else [UIView performWithoutAnimation:^{ write(target); }];
    } @finally { DyyinFeedWritingFrame=writing; }
    if (!CGRectEqualToRect(requested,target))
        DyyinFeedAllowMediaOverflow(view,[view.superview convertRect:target toView:view.window]);
    else DyyinFeedRestoreClipping(view);
}

static void DyyinFeedInstallSurfaceWrites(void) {
    NSString *key=@"feedNamedSurfaceWrites";
    if ([DyyinFeedInstalledHooks containsObject:key]) return;
    __block IMP frameOriginal=NULL,boundsOriginal=NULL,centerOriginal=NULL,windowOriginal=NULL,parentOriginal=NULL,attachedOriginal=NULL;
    IMP frameHook=imp_implementationWithBlock(^(UIView *view,CGRect frame) {
        DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(view,&DyyinFeedSurfaceKey);
        if (!surface || DyyinFeedWritingFrame || !NSThread.isMainThread) {
            ((void (*)(id,SEL,CGRect))frameOriginal)(view,@selector(setFrame:),frame);
            if (NSThread.isMainThread && !DyyinFeedWritingFrame) {
                DyyinFeedSnapshotStateV103 *snapshot=objc_getAssociatedObject(view,&DyyinFeedSnapshotKey);
                if (snapshot) DyyinFeedUpdateSnapshot(snapshot.controller);
            }
            return;
        }
        if (surface.gradient) {
            if (surface.shifted && CGAffineTransformEqualToTransform(view.transform,surface.appliedTransform) &&
                CGRectEqualToRect(frame,view.frame)) frame.origin.y-=surface.appliedTransform.ty-surface.originalTransform.ty;
            DyyinFeedRestoreGradient(view);
            DyyinFeedWritingFrame=YES;
            @try { ((void (*)(id,SEL,CGRect))frameOriginal)(view,@selector(setFrame:),frame); }
            @finally { DyyinFeedWritingFrame=NO; }
            DyyinFeedAlignLiveGradient(view,surface.root);
            return;
        }
        DyyinFeedWriteMediaFrame(view,frame,surface.root,^(CGRect target) {
            ((void (*)(id,SEL,CGRect))frameOriginal)(view,@selector(setFrame:),target);
        });
    });
    IMP boundsHook=imp_implementationWithBlock(^(UIView *view,CGRect bounds) {
        DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(view,&DyyinFeedSurfaceKey);
        if (!surface || surface.gradient || DyyinFeedWritingFrame || !NSThread.isMainThread ||
            !CGAffineTransformIsIdentity(view.transform)) {
            ((void (*)(id,SEL,CGRect))boundsOriginal)(view,@selector(setBounds:),bounds);
            if (surface.gradient && !DyyinFeedWritingFrame && NSThread.isMainThread)
                DyyinFeedAlignLiveGradient(view,surface.root);
            return;
        }
        CGRect native=DyyinFeedNativeFrame(view),requested=native;
        DyyinFeedGeometryV103 *saved=objc_getAssociatedObject(view,&DyyinFeedGeometryKey);
        if (saved && CGRectEqualToRect(view.frame,saved.applied) &&
            CGSizeEqualToSize(bounds.size,saved.applied.size)) bounds.size=native.size;
        requested.origin.x+=(native.size.width-bounds.size.width)/2;
        requested.origin.y+=(native.size.height-bounds.size.height)/2;
        requested.size=bounds.size;
        DyyinFeedWriteMediaFrame(view,requested,surface.root,^(CGRect target) {
            CGRect adjusted=bounds; adjusted.size=target.size;
            ((void (*)(id,SEL,CGRect))boundsOriginal)(view,@selector(setBounds:),adjusted);
            view.center=CGPointMake(CGRectGetMidX(target),CGRectGetMidY(target));
        });
    });
    IMP centerHook=imp_implementationWithBlock(^(UIView *view,CGPoint center) {
        DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(view,&DyyinFeedSurfaceKey);
        if (!surface || surface.gradient || DyyinFeedWritingFrame || !NSThread.isMainThread ||
            !CGAffineTransformIsIdentity(view.transform)) {
            ((void (*)(id,SEL,CGPoint))centerOriginal)(view,@selector(setCenter:),center);
            if (surface.gradient && !DyyinFeedWritingFrame && NSThread.isMainThread)
                DyyinFeedAlignLiveGradient(view,surface.root);
            return;
        }
        CGRect requested=DyyinFeedNativeFrame(view);
        DyyinFeedGeometryV103 *saved=objc_getAssociatedObject(view,&DyyinFeedGeometryKey);
        if (saved && CGRectEqualToRect(view.frame,saved.applied) &&
            CGPointEqualToPoint(center,CGPointMake(CGRectGetMidX(saved.applied),CGRectGetMidY(saved.applied))))
            center=CGPointMake(CGRectGetMidX(requested),CGRectGetMidY(requested));
        requested.origin=CGPointMake(center.x-requested.size.width/2,center.y-requested.size.height/2);
        DyyinFeedWriteMediaFrame(view,requested,surface.root,^(CGRect target) {
            CGRect bounds=view.bounds; bounds.size=target.size; view.bounds=bounds;
            ((void (*)(id,SEL,CGPoint))centerOriginal)(view,@selector(setCenter:),
                CGPointMake(CGRectGetMidX(target),CGRectGetMidY(target)));
        });
    });
    IMP windowHook=imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id,SEL))windowOriginal)(view,@selector(didMoveToWindow));
        if (!NSThread.isMainThread) return;
        DyyinFeedSnapshotStateV103 *snapshot=objc_getAssociatedObject(view,&DyyinFeedSnapshotKey);
        if (snapshot) DyyinFeedUpdateSnapshot(snapshot.controller);
        DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(view,&DyyinFeedSurfaceKey);
        if (!view.window) {
            if (surface) DyyinFeedRestoreClipping(view);
            return;
        }
        if (!DyyinFeedFullscreenEnabled) return;
        if (surface) {
            if (surface.gradient) DyyinFeedAlignLiveGradient(view,surface.root);
            else DyyinFeedFillMediaPath(view,surface.root);
        }
        UIResponder *owner=view.nextResponder;
        if ([owner isKindOfClass:UIViewController.class] && DyyinFeedPageController(owner)) {
            DyyinFeedLayoutController((UIViewController *)owner);
            for (UIView *bar in DyyinFeedTabBars.allObjects)
                if (bar.window==view.window) DyyinFeedUpdateTabBar(bar);
        }
    });
    IMP parentHook=imp_implementationWithBlock(^(UIView *view,UIView *parent) {
        if (NSThread.isMainThread && view.superview && parent!=view.superview) {
            if (objc_getAssociatedObject(view,&DyyinFeedSnapshotKey)) DyyinFeedRestoreChrome(view);
            if (objc_getAssociatedObject(view,&DyyinFeedPageRootKey) || objc_getAssociatedObject(view,&DyyinFeedAlbumRootKey))
                DyyinFeedRestoreSubtree(view);
            else if (objc_getAssociatedObject(view,&DyyinFeedSurfaceKey)) {
                DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(view,&DyyinFeedSurfaceKey);
                DyyinFeedRestoreRendererDrawables(view);
                DyyinFeedRestoreFrame(view);
                DyyinFeedRestoreGradient(view);
                DyyinFeedRestoreClipping(view);
                if (surface.liveStream && parent && ![parent isDescendantOfView:surface.liveStream])
                    objc_setAssociatedObject(view,&DyyinFeedSurfaceKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        ((void (*)(id,SEL,id))parentOriginal)(view,@selector(willMoveToSuperview:),parent);
    });
    IMP attachedHook=imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id,SEL))attachedOriginal)(view,@selector(didMoveToSuperview));
        if (!NSThread.isMainThread) return;
        DyyinFeedSurfaceV103 *surface=objc_getAssociatedObject(view,&DyyinFeedSurfaceKey);
        if (surface.liveStream && view.superview && ![view isDescendantOfView:surface.liveStream])
            objc_setAssociatedObject(view,&DyyinFeedSurfaceKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!DyyinFeedFullscreenEnabled || !view.window || DyyinFeedUpdatingController) return;

        UIView *root=view;
        for (NSUInteger depth=0;root && depth<8;depth++,root=root.superview) {
            if (!objc_getAssociatedObject(root,&DyyinFeedPageRootKey) && !objc_getAssociatedObject(root,&DyyinFeedSurfaceKey)) continue;
            UIViewController *owner=DyyinFeedMediaOwner(root);
            if (owner) { [DyyinFeedControllers addObject:owner]; DyyinFeedScheduleController(owner); }
            break;
        }
    });
    if (!DyyinHook(UIView.class,@selector(didMoveToSuperview),attachedHook,&attachedOriginal)) imp_removeBlock(attachedHook);
    if (!DyyinHook(UIView.class,@selector(setFrame:),frameHook,&frameOriginal)) imp_removeBlock(frameHook);
    if (!DyyinHook(UIView.class,@selector(setBounds:),boundsHook,&boundsOriginal)) imp_removeBlock(boundsHook);
    if (!DyyinHook(UIView.class,@selector(setCenter:),centerHook,&centerOriginal)) imp_removeBlock(centerHook);
    if (!DyyinHook(UIView.class,@selector(didMoveToWindow),windowHook,&windowOriginal)) imp_removeBlock(windowHook);
    if (!DyyinHook(UIView.class,@selector(willMoveToSuperview:),parentHook,&parentOriginal)) imp_removeBlock(parentHook);
    [DyyinFeedInstalledHooks addObject:key];
}

static void DyyinFeedInstallMediaFrame(NSString *name) {
    Class cls=NSClassFromString(name);
    SEL selector=@selector(setFrame:);
    NSString *key=[name stringByAppendingString:@".mediaFrame"];
    Method method=DyyinFeedCachedMethod(cls,selector);
    if (!method || [DyyinFeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        strcmp([signature getArgumentTypeAtIndex:2],@encode(CGRect))) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *view,CGRect requested) {
        if (DyyinFeedWritingFrame || !NSThread.isMainThread) {
            ((void (*)(id,SEL,CGRect))original)(view,selector,requested); return;
        }
        UIViewController *owner=DyyinFeedMediaOwner(view);
        UIView *root=DyyinFeedRenderRoot(view,owner.viewIfLoaded);
        DyyinFeedTrackSurface(view,root,NO);
        DyyinFeedWriteMediaFrame(view,requested,root,^(CGRect target) {
            ((void (*)(id,SEL,CGRect))original)(view,selector,target);
        });
        if (owner) [DyyinFeedControllers addObject:owner];
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallBarLayout(NSString *name, SEL selector) {
    Class cls = NSClassFromString(name);
    NSString *key = [NSString stringWithFormat:@"%@.%@", name, NSStringFromSelector(selector)];
    if (!cls || [DyyinFeedInstalledHooks containsObject:key] ||
        !DyyinFeedMethodMatches(DyyinFeedCachedMethod(cls, selector), NO)) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(UIView *view) {
        [DyyinFeedTabBars addObject:view];
        DyyinFeedUpdateTabBar(view);
        ((void (*)(id, SEL))original)(view, selector);
        DyyinFeedUpdateTabBar(view);
    });
    if (DyyinHook(cls, selector, replacement, &original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallSurfaceLayout(NSString *name, SEL selector, BOOL barDecoration) {
    Class cls=NSClassFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.surface.%@",name,NSStringFromSelector(selector)];
    if (!cls || [DyyinFeedInstalledHooks containsObject:key] || !DyyinFeedMethodMatches(DyyinFeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *view) {

        if (!NSThread.isMainThread || DyyinFeedSurfaceLayoutActive) {
            ((void (*)(id,SEL))original)(view,selector); return;
        }
        DyyinFeedSurfaceLayoutActive=YES;
        @try {
        ((void (*)(id,SEL))original)(view,selector);
        if (!barDecoration) {
            UIViewController *owner=DyyinFeedMediaOwner(view);
            if (owner && DyyinFeedCanExpand(view)) {
                DyyinFeedFillMediaPath(view,owner.viewIfLoaded);
                DyyinFeedFillRenderer(view);
                if (sel_isEqual(selector,@selector(didMoveToWindow))) {
                    DyyinFeedLayoutController(owner);
                    DyyinFeedScheduleController(owner);
                }
            } else if (!DyyinFeedHorizontalPage(view)) {
                DyyinFeedRestoreFrame(view); DyyinFeedRestoreClipping(view);
            }
        }
        if (barDecoration) {
            BOOL found=NO;
            for (UIView *ancestor=view.superview;ancestor;ancestor=ancestor.superview)
                if (DyyinFeedIsClass(ancestor,@"AWENormalModeTabBar")) { DyyinFeedUpdateTabBar(ancestor); found=YES; break; }
            if (!found && DyyinFeedIsClass(view,@"AWENormalModeTabBarBlurView")) {
                UIView *bar=DyyinRead(view,@"delegate");
                if (DyyinFeedIsClass(bar,@"AWENormalModeTabBar") && bar.window && bar.window==view.window &&
                    DyyinRead(bar,@"awe_blurView")==view) {
                    [DyyinFeedTabBars addObject:bar]; DyyinFeedUpdateTabBar(bar);
                } else DyyinFeedRestoreChrome(view);
            }
        }
        } @finally { DyyinFeedSurfaceLayoutActive=NO; }
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallAlbumLayout(NSString *name, SEL selector) {
    Class cls=NSClassFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.album.%@",name,NSStringFromSelector(selector)];
    if (!cls || [DyyinFeedInstalledHooks containsObject:key] ||
        !DyyinFeedMethodMatches(DyyinFeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *view) {
        if (sel_isEqual(selector,NSSelectorFromString(@"prepareForReuse"))) DyyinFeedRestoreSubtree(view);
        ((void (*)(id,SEL))original)(view,selector);
        if (!NSThread.isMainThread || !DyyinFeedFullscreenEnabled) return;
        UIViewController *owner=DyyinFeedMediaOwner(view);
        if (!owner || !DyyinFeedCanExpand(view)) { DyyinFeedRestoreSubtree(view); return; }
        if (sel_isEqual(selector,NSSelectorFromString(@"prepareForReuse"))) return;
        [DyyinFeedControllers addObject:owner];
        objc_setAssociatedObject(view,&DyyinFeedAlbumRootKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DyyinFeedFillAlbumMedia(view,owner.viewIfLoaded);
        if (sel_isEqual(selector,@selector(didMoveToWindow)) || sel_isEqual(selector,NSSelectorFromString(@"willDisplay")))
            for (UIView *bar in DyyinFeedTabBars.allObjects) if (bar.window==view.window) DyyinFeedUpdateTabBar(bar);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallSnapshot(void) {
    Class cls=NSClassFromString(@"AWEFeedTableViewController");
    SEL selector=NSSelectorFromString(@"setTabbarSnapshotView:");
    NSString *key=@"AWEFeedTableViewController.tabbarSnapshot";
    Method method=DyyinFeedCachedMethod(cls,selector);
    if (!method || [DyyinFeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        [signature getArgumentTypeAtIndex:2][0]!='@') return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIViewController *controller,id snapshot) {
        id previous=DyyinRead(controller,@"tabbarSnapshotView");
        if (NSThread.isMainThread && previous!=snapshot && [previous isKindOfClass:UIView.class]) {
            DyyinFeedRestoreChrome(previous);
            objc_setAssociatedObject(previous,&DyyinFeedSnapshotKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [DyyinFeedSnapshots removeObject:previous];
        }
        ((void (*)(id,SEL,id))original)(controller,selector,snapshot);
        if (!NSThread.isMainThread) return;
        DyyinFeedUpdateSnapshot(controller);
        if (DyyinFeedFullscreenEnabled) {
            [DyyinFeedControllers addObject:controller];
            DyyinFeedScheduleController(controller);
        }
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallStreamLayout(NSString *className, NSString *name) {
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.liveStream.%@",className,name];
    if ([DyyinFeedInstalledHooks containsObject:key] || !DyyinFeedMethodMatches(DyyinFeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *stream) {
        ((void (*)(id,SEL))original)(stream,selector);
        UIViewController *owner=DyyinFeedMediaOwner(stream);
        if (owner && NSThread.isMainThread) DyyinFeedLayoutController(owner);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallLiveHandoff(NSString *name) {
    NSString *className=@"AWELiveNewPreStreamViewController";
    Class cls=NSClassFromString(className);
    SEL selector=NSSelectorFromString(name);
    NSString *key=[className stringByAppendingFormat:@".handoff.%@",name];
    if ([DyyinFeedInstalledHooks containsObject:key]) return;
    Method method=DyyinFeedCachedMethod(cls,selector);
    NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        strcmp([signature getArgumentTypeAtIndex:2],"@")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIViewController *controller,id context) {
        if (!NSThread.isMainThread || !DyyinFeedFullscreenEnabled ||
            objc_getAssociatedObject(controller,&DyyinFeedLiveHandoffKey)) {
            ((void (*)(id,SEL,id))original)(controller,selector,context);
            return;
        }

        objc_setAssociatedObject(controller,&DyyinFeedLiveHandoffKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *root=controller.viewIfLoaded;
        if (root) DyyinFeedRestoreSubtree(root);
        @try { ((void (*)(id,SEL,id))original)(controller,selector,context); }
        @finally { objc_setAssociatedObject(controller,&DyyinFeedLiveHandoffKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }

        DyyinFeedScheduleController(controller);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallMediaAttachment(NSString *className, NSString *methodName) {
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(methodName);
    NSString *key=[NSString stringWithFormat:@"%@.attachment.%@",className,methodName];
    Method method=DyyinFeedCachedMethod(cls,selector);
    if (!method || [DyyinFeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        strcmp([signature getArgumentTypeAtIndex:2],"@")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id object,id value) {
        ((void (*)(id,SEL,id))original)(object,selector,value);
        if (!NSThread.isMainThread) return;
        UIViewController *controller=[object isKindOfClass:UIViewController.class] ? object : DyyinFeedMediaOwner(object);
        if (!controller) return;
        DyyinFeedLayoutController(controller);
        DyyinFeedScheduleController(controller);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallTabSelection(void) {
    Class cls=NSClassFromString(@"AWENormalModeTabBarGeneralButton");
    SEL selector=NSSelectorFromString(@"setStatus:");
    NSString *key=@"tabSelection.status";
    Method method=DyyinFeedCachedMethod(cls,selector);
    if (!method || [DyyinFeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        strcmp([signature getArgumentTypeAtIndex:2],@encode(long long))) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *button,long long status) {
        ((void (*)(id,SEL,long long))original)(button,selector,status);
        for (UIView *ancestor=button.superview;ancestor;ancestor=ancestor.superview)
            if (DyyinFeedIsClass(ancestor,@"AWENormalModeTabBar")) { DyyinFeedUpdateTabBar(ancestor); break; }
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallBarStyleUpdate(NSString *name) {
    Class cls=NSClassFromString(@"AWENormalModeTabBar"); SEL selector=NSSelectorFromString(name);
    NSString *key=[@"tabStyle." stringByAppendingString:name];
    Method method=DyyinFeedCachedMethod(cls,selector);
    if (!method || [DyyinFeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (!signature || strcmp(signature.methodReturnType,"v")) return;
    if (signature.numberOfArguments==4 && [name isEqual:@"showBackgroundImagesByHambWithProgress:needReloadRenderer:"] &&
        !strcmp([signature getArgumentTypeAtIndex:2],"d") &&
        (!strcmp([signature getArgumentTypeAtIndex:3],"B") || !strcmp([signature getArgumentTypeAtIndex:3],"c"))) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(UIView *bar,double progress,BOOL reload) {
            ((void(*)(id,SEL,double,BOOL))original)(bar,selector,progress,reload);DyyinFeedUpdateTabBar(bar);
        });
        if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
        else imp_removeBlock(replacement);
        return;
    }
    if (signature.numberOfArguments!=3) return;
    const char *type=[signature getArgumentTypeAtIndex:2];
    BOOL boolean=!strcmp(type,"B") || !strcmp(type,"c");
    BOOL object=type[0]=='@';
    if (!boolean && !object && strcmp(type,"d")) return;
    __block IMP original=NULL;
    IMP replacement;
    if (object) replacement=imp_implementationWithBlock(^(UIView *bar,id value) {
        ((void (*)(id,SEL,id))original)(bar,selector,value); DyyinFeedUpdateTabBar(bar);
    });
    else if (boolean) replacement=imp_implementationWithBlock(^(UIView *bar,BOOL value) {
        ((void (*)(id,SEL,BOOL))original)(bar,selector,value); DyyinFeedUpdateTabBar(bar);
    });
    else replacement=imp_implementationWithBlock(^(UIView *bar,double value) {
        ((void (*)(id,SEL,double))original)(bar,selector,value); DyyinFeedUpdateTabBar(bar);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static BOOL DyyinFeedAccessoryBackgroundCandidate(UIView *view, UIView *root) {
    if (!view || view==root || [view isKindOfClass:NSClassFromString(@"UIControl")] ||
        [view isKindOfClass:NSClassFromString(@"UITextView")] || [view isKindOfClass:NSClassFromString(@"UIScrollView")]) return NO;
    CGRect frame=view.frame;
    CGFloat width=CGRectGetWidth(root.bounds), height=CGRectGetHeight(root.bounds);
    if (CGRectGetWidth(frame)<width-2 || CGRectGetHeight(frame)<=0 || CGRectGetHeight(frame)>MAX(height,128)) return NO;
    if (view.gestureRecognizers.count) return NO;
    NSString *name=NSStringFromClass(view.class);
    BOOL named=view.class==UIView.class || [name rangeOfString:@"Background" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
        [name rangeOfString:@"Blur" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
        [name rangeOfString:@"Separator" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
        [name rangeOfString:@"Shadow" options:NSCaseInsensitiveSearch].location!=NSNotFound;
    return named;
}

static void DyyinFeedUpdateAccessoryTree(UIView *root, UIView *view, BOOL active, NSUInteger depth) {
    if (!view || depth>8) return;
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:NSClassFromString(@"UIControl")] || [child isKindOfClass:NSClassFromString(@"UITextView")] ||
            [child isKindOfClass:NSClassFromString(@"UILabel")] || [child isKindOfClass:NSClassFromString(@"UIScrollView")]) continue;
        BOOL wrapper=DyyinFeedIsClass(child,@"AWECommentInputViewSwiftImpl.CommentInputContainerView") ||
            DyyinFeedIsClass(child,@"AWECommentInputViewSwiftImpl.CommentInputViewMiddleContainer");
        if (wrapper || DyyinFeedAccessoryBackgroundCandidate(child,root)) {
            if (active) {
                if (wrapper || child.subviews.count) DyyinFeedTransparent(child,NO);
                else DyyinFeedHideDecoration(child);
                objc_setAssociatedObject(child,&DyyinFeedAccessoryOwnerKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            } else DyyinFeedRestoreChrome(child);
        }
        if (child.subviews.count) DyyinFeedUpdateAccessoryTree(root,child,active,depth+1);
    }
}

static void DyyinFeedUpdateBottomAccessory(UIView *view) {
    if (![view isKindOfClass:UIView.class] || !NSThread.isMainThread) return;

    for (UIView *ancestor=view.superview; ancestor; ancestor=ancestor.superview) {
        if (DyyinFeedIsClass(ancestor,@"AWECommentInputBackgroundView") || DyyinFeedIsClass(ancestor,@"AWECommentInputLynxBackgroundView")) {
            view=ancestor; break;
        }
    }
    [DyyinFeedBottomAccessories addObject:view];
    UIViewController *detail=DyyinFeedDetailOwnerForView(view);
    if (detail) [DyyinFeedControllers addObject:detail];
    UIViewController *controller=detail ?: DyyinFeedControllerForView(view);
    UIView *input=DyyinRead(view,@"currentCommentInputView");
    BOOL editing=[DyyinRead(detail,@"keyboardShow") boolValue] || [DyyinRead(input,@"isShowingKeyboard") boolValue] ||
        [DyyinRead(input,@"isContainerFullScreen") boolValue];
    CGRect frame=view.window ? [view convertRect:view.bounds toView:view.window] : CGRectMake(0,0,0,0);
    CGFloat bottom=view.window ? CGRectGetMaxY(view.window.bounds) : 0;
    BOOL accessory=DyyinFeedIsClass(view,@"AWEMixVideoPanelMoreView");
    BOOL active=DyyinFeedFullscreenEnabled && !editing && DyyinFeedVisible(view) &&
        CGRectGetHeight(view.window.bounds)>CGRectGetWidth(view.window.bounds) &&
        (DyyinFeedNormalContext(controller) || (detail && DyyinFeedHorizontalPage(detail.viewIfLoaded))) &&
        CGRectGetHeight(frame)>0 && CGRectGetHeight(frame)<=128 &&
        CGRectGetMinY(frame)>=bottom-(accessory ? 330 : 150) && fabs(CGRectGetMaxY(frame)-bottom)<=(accessory ? 250 : 36) &&
        fabs(CGRectGetWidth(frame)-CGRectGetWidth(view.window.bounds))<=1;
    if (active) {
        DyyinFeedTransparent(view,NO);
        if (detail) objc_setAssociatedObject(view,&DyyinFeedAccessoryOwnerKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else DyyinFeedRestoreChrome(view);
    DyyinFeedUpdateAccessoryTree(view,view,active,0);

    BOOL story=DyyinFeedIsClass(view,@"AFDViewedBottomView");
    if (story) {
        for (NSString *key in @[@"effectView",@"lineView"]) {
            id decoration=DyyinRead(view,key);
            if (![decoration isKindOfClass:UIView.class] || ![decoration isDescendantOfView:view]) continue;
            if (active) DyyinFeedTransparent(decoration,YES);
            else DyyinFeedRestoreChrome(decoration);
        }
    }
}

static void DyyinFeedUpdateDetailBottom(id coordinator) {
    if (!coordinator || !NSThread.isMainThread) return;
    [DyyinFeedDetailBottomCoordinators addObject:coordinator];
    UIView *container=DyyinRead(coordinator,@"containerView");
    if (![container isKindOfClass:UIView.class]) return;
    Ivar ivar=class_getInstanceVariable(object_getClass(coordinator),"_bottomBarBackgroundView");
    const char *encoding=ivar ? ivar_getTypeEncoding(ivar) : NULL;
    UIView *background=encoding && encoding[0]=='@' && encoding[1]!='?' ? object_getIvar(coordinator,ivar) : nil;
    if (![background isKindOfClass:UIView.class]) return;
    UIViewController *detail=DyyinFeedDetailOwnerForView(container);
    if (detail) [DyyinFeedControllers addObject:detail];
    BOOL active=DyyinFeedFullscreenEnabled && container.window &&
        CGRectGetHeight(container.window.bounds)>CGRectGetWidth(container.window.bounds) &&
        (detail ? DyyinFeedTransitionContext(detail) : DyyinFeedNormalContext(DyyinFeedControllerForView(container)));
    if (active) {
        DyyinFeedHideDecoration(background);
        DyyinFeedDecorationV103 *decoration=objc_getAssociatedObject(background,&DyyinFeedDecorationKey);
        decoration.anchor=container;
    } else DyyinFeedRestoreChrome(background);
    id bar=DyyinRead(DyyinRead(coordinator,@"activeBottomBarController"),@"bottomBarView");
    if ([bar isKindOfClass:UIView.class]) DyyinFeedUpdateBottomAccessory(bar);
}

static void DyyinFeedInstallDetailBottom(void) {
    Class cls=NSClassFromString(@"AWEAwemeDetailBottomBarCoordinator");
    for (NSString *name in @[@"bottomBarBackgroundView",@"setBottomBarBackgroundView:",
        @"updateBottomBarBackgroundViewWithBottomBarView:",@"detailVCViewDidAppear",@"detailVCViewDidDisappear"]) {
        SEL selector=NSSelectorFromString(name);
        NSString *key=[@"detailBottom." stringByAppendingString:name];
        Method method=DyyinFeedCachedMethod(cls,selector);
        if (!method || [DyyinFeedInstalledHooks containsObject:key]) continue;
        NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        BOOL getter=signature.numberOfArguments==2 && signature.methodReturnType[0]=='@';
        BOOL noArgument=signature.numberOfArguments==2 && !strcmp(signature.methodReturnType,"v");
        BOOL objectArgument=signature.numberOfArguments==3 && !strcmp(signature.methodReturnType,"v") &&
            [signature getArgumentTypeAtIndex:2][0]=='@';
        if (!getter && !noArgument && !objectArgument) continue;
        __block IMP original=NULL;
        IMP replacement;
        if (getter) replacement=imp_implementationWithBlock(^id(id coordinator) {
            id view=((id (*)(id,SEL))original)(coordinator,selector);
            DyyinFeedUpdateDetailBottom(coordinator); return view;
        });
        else if (noArgument) replacement=imp_implementationWithBlock(^(id coordinator) {
            ((void (*)(id,SEL))original)(coordinator,selector); DyyinFeedUpdateDetailBottom(coordinator);
        });
        else replacement=imp_implementationWithBlock(^(id coordinator,id view) {
            ((void (*)(id,SEL,id))original)(coordinator,selector,view); DyyinFeedUpdateDetailBottom(coordinator);
        });
        if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
        else imp_removeBlock(replacement);
    }
}

static void DyyinFeedInstallBottomAccessory(NSString *name, SEL selector) {
    Class cls=NSClassFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.bottomAccessory.%@",name,NSStringFromSelector(selector)];
    if (!cls || [DyyinFeedInstalledHooks containsObject:key] || !DyyinFeedMethodMatches(DyyinFeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id,SEL))original)(view,selector);
        [DyyinFeedBottomAccessories addObject:view];
        DyyinFeedUpdateBottomAccessory(view);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedUpdateProgressContainer(UIView *container) {
        if (!NSThread.isMainThread || ![container isKindOfClass:UIView.class]) return;
        BOOL active=(DyyinFeedCanExpand(container) && DyyinFeedHasVisiblePage()) ||
            DyyinFeedHorizontalPage(container) || DyyinFeedResumingProgressPage(container);
        if (active) DyyinFeedTransparent(container,NO);
        else DyyinFeedRestoreChrome(container);

        for (UIView *view in container.subviews) {
            if (objc_getAssociatedObject(view, &DyyinFeedProgressBackingKey)) continue;
            CGFloat red=0,green=0,blue=0,alpha=0;
            BOOL dark=[view.backgroundColor getRed:&red green:&green blue:&blue alpha:&alpha] &&
                red<.2 && green<.2 && blue<.2 && alpha>.5;
            BOOL backing=view.class==UIView.class && CGRectGetWidth(view.bounds)>=CGRectGetWidth(container.window.bounds)-2 &&
                CGRectGetHeight(view.bounds)>0 && CGRectGetHeight(view.bounds)<=128;
            if (active && backing && dark) DyyinFeedTransparent(view,NO);
            else if (!active) DyyinFeedRestoreChrome(view);
        }
}

static void DyyinFeedInstallProgressContainer(NSString *name) {
    Class cls=NSClassFromString(name); SEL selector=@selector(layoutSubviews);
    NSString *key=[name stringByAppendingString:@".progressBacking"];
    if ([DyyinFeedInstalledHooks containsObject:key] || !DyyinFeedMethodMatches(DyyinFeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *container) {
        ((void (*)(id,SEL))original)(container,selector);
        DyyinFeedUpdateProgressContainer(container);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallProgressUpdate(NSString *className, NSString *name) {
    Class cls=NSClassFromString(className);
    SEL selector=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.progress.%@",className,name];
    Method method=DyyinFeedCachedMethod(cls,selector);
    if (!method || [DyyinFeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    BOOL getter=[name isEqualToString:@"progressSliderUnderView"] &&
        signature.numberOfArguments==2 && !strcmp(signature.methodReturnType,"@");
    BOOL boolean=DyyinFeedMethodMatches(method,YES);
    if (!getter && !boolean && !DyyinFeedMethodMatches(method,NO)) return;
    __block IMP original=NULL;
    IMP replacement;
    if (getter) replacement=imp_implementationWithBlock(^id(id progress) {
        id backing=((id (*)(id,SEL))original)(progress,selector);
        DyyinFeedUpdateProgressBacking(progress,backing);
        return backing;
    });
    else if (boolean) replacement=imp_implementationWithBlock(^BOOL(id progress) {
        BOOL result=((BOOL (*)(id,SEL))original)(progress,selector);
        DyyinFeedUpdateProgress(progress);
        return result;
    });
    else replacement=imp_implementationWithBlock(^(id progress) {
        ((void (*)(id,SEL))original)(progress,selector);
        DyyinFeedUpdateProgress(progress);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallTableLayout(NSString *name) {
    Class cls=NSClassFromString(name); SEL selector=@selector(layoutSubviews);
    NSString *key=[name stringByAppendingString:@".mediaLayout"];
    if ([DyyinFeedInstalledHooks containsObject:key] || !DyyinFeedMethodMatches(DyyinFeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *table) {
        ((void (*)(id,SEL))original)(table,selector);
        if (!DyyinFeedFullscreenEnabled || !NSThread.isMainThread) return;
        for (UIViewController *controller in DyyinFeedControllers.allObjects)
            if ([controller.viewIfLoaded isDescendantOfView:table]) DyyinFeedLayoutController(controller);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallVisibility(NSString *name, SEL selector) {
    Class cls = NSClassFromString(name);
    if (!cls) return;
    NSString *key = [NSString stringWithFormat:@"%@.%@", name, NSStringFromSelector(selector)];
    if ([DyyinFeedInstalledHooks containsObject:key]) return;
    Method method = DyyinFeedCachedMethod(cls, selector);
    NSMethodSignature *signature = method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    if (!signature || signature.numberOfArguments != 3 || strcmp(signature.methodReturnType, "v")) return;
    const char *type = [signature getArgumentTypeAtIndex:2];
    if (strcmp(type, "B") && strcmp(type, "c")) return;
    BOOL disappearing = sel_isEqual(selector, @selector(viewDidDisappear:));
    BOOL willDisappear = sel_isEqual(selector, @selector(viewWillDisappear:));
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(UIViewController *controller, BOOL animated) {
        ((void (*)(id, SEL, BOOL))original)(controller, selector, animated);
        if (willDisappear) {
            objc_setAssociatedObject(controller,&DyyinFeedSettledRefreshKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            id<UIViewControllerTransitionCoordinator> coordinator = controller.transitionCoordinator ?: controller.navigationController.transitionCoordinator;
            if (coordinator) {
                NSObject *transitionToken=[NSObject new];
                objc_setAssociatedObject(controller, &DyyinFeedTransitionPendingKey, transitionToken, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                BOOL registered=[coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {

                    BOOL transitionCancelled = context.isCancelled;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (objc_getAssociatedObject(controller, &DyyinFeedTransitionPendingKey)!=transitionToken) return;
                        objc_setAssociatedObject(controller, &DyyinFeedTransitionPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        UIView *root = controller.viewIfLoaded;
                        BOOL returned = transitionCancelled && root.window == DyyinActiveWindow();
                        BOOL keepFullscreenBehindModal=DyyinFeedCoveredByModal(controller) && root.window==DyyinActiveWindow();
                        if ((returned || keepFullscreenBehindModal) && DyyinFeedPageController(controller)) {
                            [DyyinFeedControllers addObject:controller];
                            DyyinFeedLayoutController(controller);
                        } else if (!DyyinFeedHorizontalPage(root)) {
                            [DyyinFeedControllers removeObject:controller];
                            DyyinFeedRestoreSubtree(root);
                        }
                        for (UIView *bar in DyyinFeedTabBars.allObjects) DyyinFeedUpdateTabBar(bar);
                        DyyinFeedRefreshVisibleControllers(DyyinActiveWindow());
                    });
                }];
                if (!registered) objc_setAssociatedObject(controller, &DyyinFeedTransitionPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            return;
        }
        if (disappearing) {
            if (objc_getAssociatedObject(controller, &DyyinFeedTransitionPendingKey)) return;
            BOOL keep=DyyinFeedFullscreenEnabled && controller.viewIfLoaded.window &&
                (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || DyyinFeedHorizontalPage(controller.viewIfLoaded) ||
                 DyyinFeedCoveredByModal(controller));
            for (UIView *bar in DyyinFeedTabBars.allObjects)
                if (controller.viewIfLoaded.window==bar.window && DyyinFeedTabChromeActive(bar) &&
                    [objc_getAssociatedObject(bar,&DyyinFeedTabSelectionKey) integerValue]==2) keep=YES;
            if (!keep) {
                [DyyinFeedControllers removeObject:controller];
                DyyinFeedRestoreSubtree(controller.viewIfLoaded);
            }
        } else {
            DyyinFeedLayoutController(controller);
            [controller.viewIfLoaded setNeedsLayout];
            DyyinFeedScheduleController(controller);
            if (sel_isEqual(selector,@selector(viewDidAppear:)) && DyyinFeedFullscreenEnabled && DyyinFeedPageController(controller)) {
                NSObject *token=[NSObject new];
                objc_setAssociatedObject(controller,&DyyinFeedSettledRefreshKey,token,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                __weak UIViewController *weakController=controller;
                for (NSNumber *delay in @[@0.08,@0.35,@0.75]) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                        UIViewController *current=weakController; UIView *root=current.viewIfLoaded;
                        if (!current || objc_getAssociatedObject(current,&DyyinFeedSettledRefreshKey)!=token ||
                            !DyyinFeedFullscreenEnabled || !DyyinFeedVisible(root) || !DyyinFeedNormalContext(current)) return;
                        DyyinFeedRefreshVisibleControllers(DyyinActiveWindow());
                        for (id progress in DyyinFeedProgressObjects.allObjects) DyyinFeedUpdateProgress(progress);
                        for (UIView *bar in DyyinFeedTabBars.allObjects) DyyinFeedUpdateTabBar(bar);
                    });
                }
            }
        }
        for (UIView *bar in DyyinFeedTabBars.allObjects) DyyinFeedUpdateTabBar(bar);
    });
    if (DyyinHook(cls, selector, replacement, &original)) [DyyinFeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinFeedInstallPreference(void) {
    if (DyyinFeedOriginalPreference) return;
    Class cls = object_getClass(NSUserDefaults.standardUserDefaults);
    SEL selector = @selector(boolForKey:);
    Method method = DyyinFeedCachedMethod(cls, selector);
    NSMethodSignature *signature = method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    if (!signature || signature.numberOfArguments != 3 || [signature getArgumentTypeAtIndex:2][0] != '@') return;
    const char *type = signature.methodReturnType;
    if (strcmp(type, "B") && strcmp(type, "c")) return;
    DyyinHook(cls, selector, (IMP)DyyinFeedReadPreference, &DyyinFeedOriginalPreference);
}

static void DyyinFeedInstallTabBarGroup(void) {
        DyyinFeedQueueInstall(^{ DyyinFeedInstallTabSelection(); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallBarLayout(@"AWENormalModeTabBar", @selector(layoutSubviews)); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallBarLayout(@"AWENormalModeTabBar", @selector(didMoveToWindow)); });
        for (NSString *name in @[@"didMoveToSuperview", @"p_setupUI", @"p_initBackgroundView", @"p_loadSkinContainerView", @"recoverDelayedUI"])
            DyyinFeedQueueInstall(^{ DyyinFeedInstallBarLayout(@"AWENormalModeTabBar", NSSelectorFromString(name)); });
        for (NSString *name in @[@"setBackgroundImagesHidden:",@"updateBackgroundImagesByHambLightModeWithProgress:",
            @"updateCompactModeViewToLightModeWithProgress:",@"setCompactBGColorFill:",@"setAwe_compactBGColorFill:",
            @"showBackgroundImagesByHambWithProgress:needReloadRenderer:",@"didAddSubview:",
            @"setBackgroundView:",@"setAwe_blurView:",@"setSkinContainerView:",@"setCompactModeBackgroundView:",
            @"setDarkBackgroundImageView:",@"setLightBackgroundImageView:",@"setSeparatorLine:",
            @"setStandardAppearance:",@"setScrollEdgeAppearance:",@"setBackgroundImage:",@"setShadowImage:",
            @"setBarTintColor:",@"setTabBarButtons:",@"setHidden:",@"setAlpha:"])
            DyyinFeedQueueInstall(^{ DyyinFeedInstallBarStyleUpdate(name); });
        for (NSString *name in @[@"AWENormalModeTabBarBlurView",@"AWETabBarSkinContainerView",@"_UIBarBackground"])
            DyyinFeedQueueInstall(^{ DyyinFeedInstallSurfaceLayout(name,@selector(layoutSubviews),YES); });
        for (NSString *name in @[@"didMoveToSuperview",@"didMoveToWindow"])
            DyyinFeedQueueInstall(^{ DyyinFeedInstallSurfaceLayout(@"AWENormalModeTabBarBlurView",NSSelectorFromString(name),YES); });
}

static void DyyinFeedInstallFullscreenGroup(NSUInteger group) {
    if (!(DyyinBool(@"playback.homeFullscreen") || DyyinTabBarStyleMode()==1)) return;
    if (group == 0) {
        DyyinFeedQueueInstall(^{ DyyinFeedInstallPreference(); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallChromeWrites(); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallSurfaceWrites(); });
        return;
    }
    if (group == 1) { DyyinFeedInstallTabBarGroup(); return; }
    if (group == 2) {
        for (NSString *name in @[@"TTPlayerView",@"TTPlayerView2",@"TVLPlayerView"]) {
            DyyinFeedQueueInstall(^{ DyyinFeedInstallMediaFrame(name); });
            for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow",@"didMoveToSuperview",@"updateVideoFrame"])
                DyyinFeedQueueInstall(^{ DyyinFeedInstallSurfaceLayout(name,NSSelectorFromString(method),NO); });
        }
        for (NSString *name in @[@"AFDImageContentView",@"_TtC23BDMultiContentContainer16ImageContentView",
            @"_TtC23BDMultiContentContainer20LivePhotoContentView"]) {
            DyyinFeedQueueInstall(^{ DyyinFeedInstallMediaFrame(name); });
            for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow",@"didMoveToSuperview"])
                DyyinFeedQueueInstall(^{ DyyinFeedInstallSurfaceLayout(name,NSSelectorFromString(method),NO); });
        }
        for (NSString *name in @[@"AFDSlidesView",@"AFDSlidesClipCell",
            @"_TtC19AWEMultiContentImpl27ImageContentAdapterCellView",@"AWELivePhotoContentAdapterCellView"])
            for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow",@"willDisplay",@"prepareForReuse"])
                DyyinFeedQueueInstall(^{ DyyinFeedInstallAlbumLayout(name,NSSelectorFromString(method)); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallSnapshot(); });
        for (NSString *name in @[@"AWEDPlayerFeedPlayerViewController",@"AWEDPlayerViewController_Merge",@"AWEAwemePlayVideoViewController",@"AWEPlayVideoViewController",@"AWEStoryPlayerViewController"])
            for (NSString *method in @[@"setPlayerController:",@"setPlayerViewController:",@"setGeneralPlayer:",@"setVideoController:",@"playerDidReadyForDisplay:",@"didMoveToParentViewController:"])
                DyyinFeedQueueInstall(^{ DyyinFeedInstallMediaAttachment(name,method); });
        for (NSString *className in @[@"AWELivePreStreamView",@"AWELivePreStream4LayerContainerView"]) {
            for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow",@"reusePlayerFromLiveRoom"])
                DyyinFeedQueueInstall(^{ DyyinFeedInstallStreamLayout(className,method); });
            for (NSString *method in @[@"setupReuseSubViews:",@"setStreamPlayerView:",@"setBottomGradientView:",@"setGaussMaskView:",@"streamPlayerPlay:"])
                DyyinFeedQueueInstall(^{ DyyinFeedInstallMediaAttachment(className,method); });
        }
        for (NSString *className in @[@"AWELiveNewPreStreamViewController",@"AWEFeedLiveMultiTabPreviewStreamViewController"])
            DyyinFeedQueueInstall(^{ DyyinFeedInstallMediaAttachment(className,@"setStreamView:"); });
        for (NSString *method in @[@"enterLiveRoom:",@"p_preProcessPlayerBeforeEnterLiveRoom:"])
            DyyinFeedQueueInstall(^{ DyyinFeedInstallLiveHandoff(method); });
        return;
    }
    if (group == 3) {
        DyyinFeedQueueInstall(^{ DyyinFeedInstallDetailBottom(); });
        for (NSString *name in @[@"AWECommentInputViewSwiftImpl.CommentInputContainerView",
            @"AWECommentInputBackgroundView",@"AWECommentInputLynxBackgroundView",
            @"AWECommentInputViewSwiftImpl.CommentInputViewMiddleContainer",
            @"AWEMixVideoPanelMoreView",@"AWEIMFeedBottomQuickEmojiInputBar",@"AFDViewedBottomView"])
            DyyinFeedQueueInstall(^{ DyyinFeedInstallBottomAccessory(name,@selector(layoutSubviews)); });
        for (NSString *name in @[@"AWECommentInputBackgroundView",@"AWECommentInputLynxBackgroundView"]) {
            DyyinFeedQueueInstall(^{ DyyinFeedInstallBottomAccessory(name,@selector(didMoveToWindow)); });
            DyyinFeedQueueInstall(^{ DyyinFeedInstallBottomAccessory(name,NSSelectorFromString(@"refreshLayout")); });
        }
        for (NSString *name in @[@"AWEDPlayerProgressContainerView",@"AWEPlayInteractionProgressContainerView"])
            DyyinFeedQueueInstall(^{ DyyinFeedInstallProgressContainer(name); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallTableLayout(@"AWEFeedTableView"); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallTableLayout(@"AWEAwemeDetailTableView"); });
        for (NSString *className in @[@"AWEPlayInteractionProgressController", @"AWEDProgressFeedContainer", @"AWEDProgressStateChangeContainer"])
            for (NSString *name in @[@"progressSliderUnderView", @"viewDidLayoutSubviews", @"viewDidAppear",
                @"setProgressUnderViewColor", @"updateProgressSliderUnderView", @"updateProgressSlider",
                @"updateProgressSliderPositionIfNeeded", @"updateProgressSliderToStableState", @"updateProgressSliderToNormal",
                @"updateProgressSliderToWakeup", @"updateProgressSliderToStrongState", @"reapplyCurrentStateAppearance"])
                DyyinFeedQueueInstall(^{ DyyinFeedInstallProgressUpdate(className,name); });
        return;
    }
    NSArray<NSString *> *pageClasses = DyyinFeedPageClasses();
    NSUInteger batchStart = (group - 4) * 3;
    NSUInteger batchEnd = MIN(batchStart + 3, pageClasses.count);
    for (NSUInteger index = batchStart; index < batchEnd; index++) {
        NSString *name = pageClasses[index];
        Class cls = NSClassFromString(name);
        if (!cls) continue;
        DyyinFeedQueueInstall(^{ DyyinFeedInstallMethod(cls, @selector(viewWillLayoutSubviews), NO, YES); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallMethod(cls, @selector(viewDidLayoutSubviews), NO, YES); });
        for (NSString *method in @[@"updatePlayerControllerFrame",@"updatePlayerViewLayout",@"prepareForDisplay",
            @"prepareForDisplayWithoutCoverImage",@"updatePlayerIfNeeded",@"playerUpdateLayout",@"deceleratingEndToDisplay",
            @"willDisplay",@"viewWillDisplay",@"initSlidesContentIfNeeded",@"feed_viewWillLayoutSubviews",@"insertPlayerViewDidSuccess",@"feed_insertPlayerViewDidSuccess",@"feed_afterViewDidLoad"])

                DyyinFeedQueueInstall(^{ DyyinFeedInstallMethod(cls,NSSelectorFromString(method),NO,YES); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallVisibility(name, @selector(viewWillAppear:)); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallVisibility(name, @selector(viewWillDisappear:)); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallVisibility(name, @selector(viewDidAppear:)); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallVisibility(name, NSSelectorFromString(@"feed_viewDidAppear:")); });
        DyyinFeedQueueInstall(^{ DyyinFeedInstallVisibility(name, @selector(viewDidDisappear:)); });
    }
}
static void DyyinFeedInstallTipHooks(void) {
    if (!DyyinBool(@"playback.hideLiveEntryTip")) return;
    for (NSString *name in @[@"AWELiveFeedStatusLabel",@"AWELivePrestreamGuideView"])
        for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow"])
            DyyinFeedInstallTip(name,NSSelectorFromString(method),[name isEqualToString:@"AWELivePrestreamGuideView"]);
}

static void DyyinFeedInstallGuideClassNames(NSArray<NSString *> *names, NSUInteger start) {
    if (!DyyinBool(@"playback.blockAutoLive")) return;
    NSUInteger end = MIN(start + 8, names.count);
    NSArray *decisions = @[@"enableAutoEnterRoom", @"enableNewAutoEnter", @"enableNewAutoEnterCountdownTimer"];
    NSArray *starts = @[@"p_startAutoEnter", @"p_startNewAutoEnter", @"startAutoEnterTimerIfNeed",
        @"startNewAutoEnterTimerIfNeed", @"startAutoEnterProgressIfNeed"];
    for (NSUInteger index = start; index < end; index++) {
        Class cls = NSClassFromString(names[index]);
        if (!cls) continue;
        for (NSString *name in decisions) {
            SEL selector = NSSelectorFromString(name);
            if (DyyinFeedOwnMethod(cls, selector)) DyyinFeedInstallMethod(cls, selector, YES, NO);
        }
        for (NSString *name in starts) {
            SEL selector = NSSelectorFromString(name);
            if (DyyinFeedOwnMethod(cls, selector)) DyyinFeedInstallMethod(cls, selector, NO, NO);
        }
    }
    if (end < names.count) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.025 * NSEC_PER_SEC)),
        DyyinFeedHookInstallQueue(), ^{ DyyinFeedInstallGuideClassNames(names, end); });
}

static NSDictionary *DyyinFeedBuildGuideClassSnapshot(BOOL force, int knownCount) {
    int count = objc_getClassList(NULL, 0);
    if (count <= 0 || (!force && count == knownCount)) return nil;
    Class *classes = (__unsafe_unretained Class *)calloc((size_t)count, sizeof(Class));
    if (!classes) return nil;
    int actual = MIN(count, objc_getClassList(classes, count));
    Class guide = objc_getClass("AWELiveGuideElement");
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (int index = 0; index < actual; index++)
        if (DyyinFeedGuideClass(classes[index], guide)) [names addObject:NSStringFromClass(classes[index])];
    free(classes);
    return @{@"count": @(actual), @"classes": [names copy]};
}

static void DyyinFeedScheduleGuideClassScan(BOOL force) {
    if (!DyyinBool(@"playback.blockAutoLive") || DyyinFeedGuideScanPending) return;
    DyyinFeedLoadCapabilities();
    if (DyyinFeedCachedGuideNames) { DyyinFeedInstallGuideClassNames(DyyinFeedCachedGuideNames,0); return; }
    DyyinFeedGuideScanPending = YES;
    int knownCount = DyyinFeedKnownClassCount;
    __block NSDictionary *snapshot = nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        snapshot = DyyinFeedBuildGuideClassSnapshot(force, knownCount);
        dispatch_async(DyyinFeedHookInstallQueue(), ^{
            DyyinFeedGuideScanPending = NO;
            if (!snapshot || !DyyinBool(@"playback.blockAutoLive")) return;
            DyyinFeedKnownClassCount = [snapshot[@"count"] intValue];
            DyyinFeedCachedGuideNames=snapshot[@"classes"]; DyyinFeedCapabilityDirty=YES;
            DyyinFeedSaveCapabilities();
            DyyinFeedInstallGuideClassNames(snapshot[@"classes"], 0);
        });
    });
}

static void DyyinFeedInstallAutomaticEntryHooks(void) {
    if (!DyyinBool(@"playback.blockAutoLive")) return;
    DyyinFeedScheduleGuideClassScan(DyyinFeedKnownClassCount == 0);

    DyyinFeedInstallAutoControl(@"AWELiveAutoEnterFrequencyControll", @"enableAutoEnter:", 1, YES, NO);
    DyyinFeedInstallAutoControl(@"AWELiveAutoEnterFrequencyControll", @"canStartAutoEnterByStrongControl:", 1, YES, NO);
    DyyinFeedInstallAutoControl(@"AWELiveAutoEnterFrequencyControll", @"canStartAutoEnter:with:", 2, YES, NO);
    DyyinFeedInstallAutoControl(@"AWELiveNewAutoEnterFrequencyControll", @"canStartAutoEnterWithRoom:enterFrom:configDict:", 3, YES, NO);
    DyyinFeedInstallAutoControl(@"AWELiveEntry", @"canPreviewLiveAutoEnter:", 1, NO, NO);
    DyyinFeedInstallAutoControl(@"AWELiveFeedStatusViewModel", @"enableAutoEnterLive", 0, NO, NO);
    DyyinFeedInstallAutoControl(@"AWEFeedLiveMultiTabPreviewStreamViewController", @"enableTriggerAutoEnter:", 0, NO, YES);
    DyyinFeedInstallAutoControl(@"AWELiveNewPreStreamViewController", @"setAutoEnterEnable:", 0, NO, YES);}

static void DyyinFeedFinishAvailableClassInstall(NSUInteger generation);
static void DyyinFeedInstallFullscreenStep(NSUInteger step, NSUInteger generation) {
    if (generation != DyyinFeedInstallGeneration) return;

    NSUInteger current=((DyyinBool(@"playback.homeFullscreen") || DyyinTabBarStyleMode()==1) ? 1 : 0) |
        (DyyinBool(@"playback.blockAutoLive") ? 2 : 0) | (DyyinBool(@"playback.hideLiveEntryTip") ? 4 : 0) |
        (DyyinTabBarStyleMode() ? 8 : 0);
    DyyinFeedInstallPlanOptions &= current;
    if (!DyyinFeedInstallWork) {
        DyyinFeedInstallWork=[NSMutableArray new]; DyyinFeedInstallWorkIndex=0;
        DyyinFeedInstallWorkOptions=step==0 ? DyyinFeedInstallPlanOptions&6 : 0;
        if (step==1 && (DyyinFeedInstallPlanOptions&1))
            DyyinFeedInstallWorkOptions |= DyyinFeedInstallPlanOptions&8;
        if (DyyinFeedInstallPlanOptions&1) DyyinFeedInstallFullscreenGroup(step);
        if (step==0) {
            if ((DyyinFeedInstallPlanOptions&8) && !(DyyinFeedInstallPlanOptions&1)) {
                DyyinFeedQueueInstall(^{ DyyinFeedInstallChromeWrites(); });
                DyyinFeedInstallTabBarGroup();
                DyyinFeedInstallWorkOptions |= 8;
            }
            if (DyyinFeedInstallPlanOptions&4) DyyinFeedQueueInstall(^{ DyyinFeedInstallTipHooks(); });
            if (DyyinFeedInstallPlanOptions&2) DyyinFeedQueueInstall(^{ DyyinFeedInstallAutomaticEntryHooks(); });
        }
    }
    NSTimeInterval start=NSProcessInfo.processInfo.systemUptime;
    NSUInteger completed=0;
    while (DyyinFeedInstallWorkIndex<DyyinFeedInstallWork.count && completed<4) {
        void (^work)(void)=DyyinFeedInstallWork[DyyinFeedInstallWorkIndex++]; work(); completed++;
        if (NSProcessInfo.processInfo.systemUptime-start>=.002) break;
    }
    NSTimeInterval slice=NSProcessInfo.processInfo.systemUptime-start;

    DyyinFeedLongestInstallSlice=MAX(DyyinFeedLongestInstallSlice,slice);
    if (DyyinFeedInstallWorkIndex<DyyinFeedInstallWork.count) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.016*NSEC_PER_SEC)),DyyinFeedHookInstallQueue(),
            ^{ DyyinFeedInstallFullscreenStep(step,generation); });
        return;
    }
    DyyinFeedInstallWork=nil;

    DyyinFeedCompletedOptions |= DyyinFeedInstallWorkOptions&DyyinFeedInstallPlanOptions;
    NSUInteger lastStep=3+(DyyinFeedPageClasses().count+2)/3;
    if (step==lastStep) DyyinFeedCompletedOptions |= DyyinFeedInstallPlanOptions&1;
    if (step < lastStep && (DyyinFeedInstallPlanOptions&1)) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), DyyinFeedHookInstallQueue(),
            ^{ DyyinFeedInstallFullscreenStep(step + 1, generation); });
        return;
    }
    DyyinFeedFinishAvailableClassInstall(generation);
}

static void DyyinFeedFinishAvailableClassInstall(NSUInteger generation) {
    if (generation != DyyinFeedInstallGeneration) return;
    DyyinFeedInstallScheduled = NO;
    DyyinFeedSaveCapabilities();
    dispatch_async(dispatch_get_main_queue(), ^{
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        if (DyyinTabBarStyleMode()) DyyinRefreshFeedPresentation();
        else if ((DyyinBool(@"playback.homeFullscreen") || DyyinTabBarStyleMode()==1)) DyyinFeedRefreshVisibleControllers(DyyinActiveWindow());
    });
    DyyinFeedInstallNeedsRetry = NO;
    DyyinFeedScheduleAvailableClassInstall();
}

static void DyyinFeedScheduleAvailableClassInstall(void) {
    dispatch_async(DyyinFeedHookInstallQueue(), ^{
        NSUInteger desired=((DyyinBool(@"playback.homeFullscreen") || DyyinTabBarStyleMode()==1) ? 1 : 0) |
            (DyyinBool(@"playback.blockAutoLive") ? 2 : 0) | (DyyinBool(@"playback.hideLiveEntryTip") ? 4 : 0) |
            (DyyinTabBarStyleMode() ? 8 : 0);
        if (!desired || (desired & DyyinFeedCompletedOptions)==desired) return;
        if (DyyinFeedInstallScheduled) { DyyinFeedInstallNeedsRetry = YES; return; }
        DyyinFeedInstallScheduled = YES;
        DyyinFeedInstallPlanOptions=desired;
        NSUInteger generation = ++DyyinFeedInstallGeneration;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), DyyinFeedHookInstallQueue(),
            ^{ DyyinFeedInstallFullscreenStep(0, generation); });
    });
}

static void DyyinFeedInstallAvailableClasses(void) {
    DyyinFeedScheduleAvailableClassInstall();
}

void DyyinRefreshFeedPresentation(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinRefreshFeedPresentation(); });
        return;
    }
    BOOL previousTip=DyyinFeedHideLiveTip;
    DyyinFeedHideLiveTip=DyyinBool(@"playback.hideLiveEntryTip");
    BOOL visualPreferenceChanged = previousTip != DyyinFeedHideLiveTip;
    if (previousTip && !DyyinFeedHideLiveTip)
        for (UIView *part in DyyinFeedMaskedTips.allObjects) DyyinFeedMaskTip(part,NO);
    BOOL wasFullscreen = DyyinFeedFullscreenEnabled;
    BOOL fullscreenPreference = (DyyinBool(@"playback.homeFullscreen") || DyyinTabBarStyleMode()==1);
    visualPreferenceChanged |= wasFullscreen != fullscreenPreference;
    DyyinFeedFullscreenEnabled = fullscreenPreference;
    if (wasFullscreen != DyyinFeedFullscreenEnabled) {
        [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification
            object:NSUserDefaults.standardUserDefaults];
        DyyinFeedRestoreSubtree(nil);
        for (UIViewController *controller in DyyinFeedControllers.allObjects) {
            [controller.viewIfLoaded setNeedsLayout];
        }
    }
    DyyinFeedInstallAvailableClasses();
    DyyinFeedRefreshAutoEnableRequests();
    if (DyyinBool(@"playback.blockAutoLive"))
        for (id element in DyyinFeedGuideInstances.allObjects) DyyinFeedStopAutoEntry(element);

    if (DyyinTabBarStyleMode()) {
        UIWindow *styleWindow=DyyinActiveWindow();
        NSMutableArray *pending=styleWindow ? [NSMutableArray arrayWithObject:styleWindow] : [NSMutableArray new];
        NSUInteger visited=0;
        while (pending.count && visited++<2048) {
            UIView *view=pending.lastObject; [pending removeLastObject];
            if (DyyinFeedIsClass(view,@"AWENormalModeTabBar")) [DyyinFeedTabBars addObject:view];
            else [pending addObjectsFromArray:view.subviews];
        }
    }
    for (UIView *bar in DyyinFeedTabBars.allObjects) DyyinFeedUpdateTabBar(bar);
    if (!DyyinFeedFullscreenEnabled && !DyyinFeedHideLiveTip) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIWindow *window = DyyinActiveWindow();
    if (!window) return;
    if (DyyinFeedFullscreenEnabled) DyyinFeedRefreshVisibleControllers(window);
    if (DyyinFeedHideLiveTip) DyyinFeedStartWindowRefresh(window, visualPreferenceChanged);
}

static BOOL DyyinFeedMountedController(UIViewController *controller, UIWindow *window) {
    UIView *root=controller.viewIfLoaded;
    if (!root || root.window!=window || !DyyinFeedVisible(root)) return NO;
    CGRect frame=[root convertRect:root.bounds toView:window], bounds=window.bounds;
    CGFloat width=MIN(CGRectGetMaxX(frame),CGRectGetMaxX(bounds))-MAX(CGRectGetMinX(frame),CGRectGetMinX(bounds));
    CGFloat height=MIN(CGRectGetMaxY(frame),CGRectGetMaxY(bounds))-MAX(CGRectGetMinY(frame),CGRectGetMinY(bounds));
    return width>=CGRectGetWidth(bounds)*.65 && height>=MIN(CGRectGetHeight(frame),CGRectGetHeight(bounds))*.5 && height>0;
}

static void DyyinFeedDiscoverMountedState(UIWindow *window, UIViewController *top) {
    NSMutableArray<UIViewController *> *pending=[NSMutableArray new];
    for (UIViewController *owner=top;owner && pending.count<32;owner=owner.parentViewController) [pending addObject:owner];
    id windowRoot=DyyinRead(window,@"rootViewController");
    if ([windowRoot isKindOfClass:UIViewController.class]) [pending addObject:windowRoot];
    NSHashTable *seen=[NSHashTable weakObjectsHashTable];
    NSMutableArray<UIView *> *pageViews=[NSMutableArray new];
    NSUInteger inspected=0;
    while (pending.count && inspected++<64) {
        UIViewController *controller=pending.firstObject; [pending removeObjectAtIndex:0];
        if ([seen containsObject:controller]) continue;
        [seen addObject:controller];
        if (!DyyinFeedMountedController(controller,window)) continue;
        BOOL page=DyyinFeedPageController(controller);
        if (page && !DyyinFeedNormalContext(controller)) continue;

        if (DyyinFeedIsClass(controller,@"AWENormalModeTabBarController")) {
            id bar=DyyinRead(controller,@"awe_tabBar");
            if ([bar isKindOfClass:UIView.class] && [bar window]==window) [DyyinFeedTabBars addObject:bar];
        }
        if (page) {
            DyyinFeedLayoutController(controller);
            [pageViews addObject:controller.viewIfLoaded];
            [controller.viewIfLoaded setNeedsLayout];

            id cell=DyyinRead(controller,@"currentCell");
            id cellController=DyyinRead(cell,@"viewController");
            if ([cellController isKindOfClass:UIViewController.class]) [pending addObject:cellController];
            for (NSString *key in @[@"playerViewController",@"videoController",@"interactionController",@"currentInteractionController",@"generalPlayer"]) {
                id child=DyyinRead(controller,key);
                if ([child isKindOfClass:UIViewController.class] && child!=controller) [pending addObject:child];
            }
        } else if (DyyinFeedIsClass(controller,@"AWEFeedCellViewController") || DyyinFeedIsClass(controller,@"AWEAwemeDetailCellViewController")) {
            id interaction=DyyinRead(controller,@"interactionController");
            if ([interaction isKindOfClass:UIViewController.class]) [pending addObject:interaction];
        }
        if ([controller isKindOfClass:UINavigationController.class]) {
            UIViewController *child=((UINavigationController *)controller).visibleViewController;
            if (child) [pending addObject:child];
        } else if ([controller isKindOfClass:UITabBarController.class]) {
            UIViewController *child=((UITabBarController *)controller).selectedViewController;
            if (child) [pending addObject:child];
        } else {
            id children=DyyinRead(controller,@"childViewControllers");
            if ([children isKindOfClass:NSArray.class])
                for (id child in children) if ([child isKindOfClass:UIViewController.class] && [pending count]<96) [pending addObject:child];
        }
        for (UIView *view in controller.viewIfLoaded.subviews)
            if (DyyinFeedIsClass(view,@"AWENormalModeTabBar")) [DyyinFeedTabBars addObject:view];
    }

    NSHashTable *seenViews=[NSHashTable weakObjectsHashTable];
    NSUInteger visited=0;
    while (pageViews.count && visited++<512) {
        UIView *view=pageViews.lastObject; [pageViews removeLastObject];
        if ([seenViews containsObject:view] || !DyyinFeedVisible(view)) continue;
        [seenViews addObject:view];
        if (DyyinFeedIsClass(view,@"AWEDPlayerProgressContainerView") || DyyinFeedIsClass(view,@"AWEPlayInteractionProgressContainerView"))
            DyyinFeedUpdateProgressContainer(view);
        [pageViews addObjectsFromArray:view.subviews];
    }
}

static void DyyinFeedRefreshVisibleControllers(UIWindow *window) {
    if (!NSThread.isMainThread || !DyyinFeedFullscreenEnabled || !window) return;
    UIViewController *controller = DyyinTopController();
    DyyinFeedDiscoverMountedState(window,controller);
    NSUInteger inspected = 0;
    NSUInteger refreshed = 0;
    while (controller && inspected < 32 && refreshed < 4) {
        inspected++;
        UIView *root = controller.viewIfLoaded;
        if (root && root.window == window && DyyinFeedPageController(controller)) {
            DyyinFeedLayoutController(controller);
            [root setNeedsLayout];
            refreshed++;
        }
        controller = controller.parentViewController;
    }

    for (id progress in DyyinFeedProgressObjects.allObjects) DyyinFeedUpdateProgress(progress);
    for (UIView *bar in DyyinFeedTabBars.allObjects) DyyinFeedUpdateTabBar(bar);
}

static void DyyinFeedStartWindowRefresh(UIWindow *window, BOOL forceRetry) {
    if (!window || !NSThread.isMainThread) return;
    if (DyyinFeedTreeRefreshPending) {
        DyyinFeedTreeRefreshNeedsRetry |= forceRetry;
        return;
    }
    DyyinFeedTreeRefreshPending = YES;
    DyyinFeedRefreshBatchV103 *batch = [DyyinFeedRefreshBatchV103 new];
    batch.window = window;
    batch.pendingViews = [NSMutableArray arrayWithObject:window];
    batch.generation = ++DyyinFeedTreeRefreshGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{ DyyinFeedProcessWindowRefreshBatch(batch); });
}

static void DyyinFeedProcessWindowRefreshBatch(DyyinFeedRefreshBatchV103 *batch) {
    if (batch.generation != DyyinFeedTreeRefreshGeneration) return;
    if (!DyyinFeedHideLiveTip) {
        DyyinFeedTreeRefreshPending = NO;
        DyyinFeedTreeRefreshNeedsRetry = NO;
        return;
    }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        !batch.window || batch.window != DyyinActiveWindow()) {
        DyyinFeedTreeRefreshPending = NO;
        DyyinFeedTreeRefreshNeedsRetry = NO;
        return;
    }
    NSUInteger processed = 0;
    while (batch.pendingViews.count && batch.visited < 2048 && processed++ < 128) {
        UIView *view = batch.pendingViews.lastObject;
        [batch.pendingViews removeLastObject];
        batch.visited++;
        if (DyyinFeedHideLiveTip) {
            if (DyyinFeedIsClass(view,@"AWELiveFeedStatusLabel")) DyyinFeedUpdateTip(view,NO);
            else if (DyyinFeedIsClass(view,@"AWELivePrestreamGuideView")) DyyinFeedUpdateTip(view,YES);
        }
        [batch.pendingViews addObjectsFromArray:view.subviews];
    }
    if (batch.pendingViews.count && batch.visited < 2048) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.01 * NSEC_PER_SEC)), dispatch_get_main_queue(),
            ^{ DyyinFeedProcessWindowRefreshBatch(batch); });
        return;
    }
    DyyinFeedTreeRefreshPending = NO;
    if (DyyinFeedTreeRefreshNeedsRetry) {
        DyyinFeedTreeRefreshNeedsRetry = NO;
        DyyinFeedStartWindowRefresh(DyyinActiveWindow(), YES);
    }
}

static void DyyinFeedScheduleRefresh(void) {
    if (!NSThread.isMainThread || !DyyinFeedFullscreenEnabled || DyyinFeedRefreshPending) return;
    DyyinFeedRefreshPending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinFeedRefreshPending = NO;
        DyyinRefreshFeedPresentation();
    });
}

static void DyyinFeedScheduleLifecycleRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinFeedScheduleLifecycleRefresh(); });
        return;
    }
    if (DyyinFeedLifecycleRefreshPending) return;
    DyyinFeedLifecycleRefreshPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DyyinFeedLifecycleRefreshPending = NO;
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        if ((DyyinBool(@"playback.homeFullscreen") || DyyinTabBarStyleMode()==1) || DyyinBool(@"playback.hideLiveEntryTip") || DyyinTabBarStyleMode())
            DyyinRefreshFeedPresentation();
        else
            DyyinFeedRefreshAutoEnableRequests();
    });
}

void DyyinInstallFeedPresentationHooks(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallFeedPresentationHooks(); });
        return;
    }
    DyyinFeedFullscreenEnabled = (DyyinBool(@"playback.homeFullscreen") || DyyinTabBarStyleMode()==1);
    DyyinFeedHideLiveTip = DyyinBool(@"playback.hideLiveEntryTip");
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinFeedChangedViews = [NSHashTable weakObjectsHashTable];
        DyyinFeedTabBars = [NSHashTable weakObjectsHashTable];
        DyyinFeedSnapshots = [NSHashTable weakObjectsHashTable];
        DyyinFeedControllers = [NSHashTable weakObjectsHashTable];
        DyyinFeedProgressObjects = [NSHashTable weakObjectsHashTable];
        DyyinFeedDetailBottomCoordinators = [NSHashTable weakObjectsHashTable];
        DyyinFeedBottomAccessories = [NSHashTable weakObjectsHashTable];
        DyyinFeedInstalledHooks = [NSMutableSet new];
        DyyinFeedGuideInstances = [NSHashTable weakObjectsHashTable];
        DyyinFeedMaskedTips = [NSHashTable weakObjectsHashTable];
        DyyinFeedAutoEnableInstances = [NSHashTable weakObjectsHashTable];
        DyyinFeedLastBlockAutoLive = DyyinBool(@"playback.blockAutoLive");
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key = note.userInfo[@"key"];
                if (!key.length || [key isEqualToString:@"playback.homeFullscreen"] || [key isEqualToString:@"playback.tabBarStyle"]) DyyinRefreshFeedPresentation();
                else if ([key isEqualToString:@"playback.blockAutoLive"]) {
                    DyyinFeedInstallAvailableClasses();
                    DyyinFeedRefreshAutoEnableRequests();
                    if (DyyinBool(@"playback.blockAutoLive"))
                        for (id element in DyyinFeedGuideInstances.allObjects) DyyinFeedStopAutoEntry(element);
                } else if ([key isEqualToString:@"playback.hideLiveEntryTip"]) DyyinRefreshFeedPresentation();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil
            queue:nil usingBlock:^(NSNotification *note) {
                NSArray *names=note.userInfo[NSLoadedClasses];
                BOOL relevant=names.count==0;
                for (NSString *name in names)
                    if ([name hasPrefix:@"AWE"] || [name hasPrefix:@"AWED"] || [name hasPrefix:@"TTPlayer"] || [name hasPrefix:@"TVLPlayer"] || [name hasPrefix:@"Feed"]) { relevant=YES; break; }

                if (!relevant) return;
                dispatch_async(DyyinFeedHookInstallQueue(), ^{
                    DyyinFeedLoadCapabilities();
                    if (!names.count) [DyyinFeedCapabilities removeAllObjects];
                    else for (NSString *name in names) [DyyinFeedCapabilities removeObjectForKey:name];
                    DyyinFeedCachedGuideNames=nil; DyyinFeedKnownClassCount=0;
                    DyyinFeedCompletedOptions=0;
                    DyyinFeedCapabilityDirty=YES;
                    if (atomic_exchange(&DyyinFeedClassInstallScheduled,true)) return;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.0*NSEC_PER_SEC)),DyyinFeedHookInstallQueue(), ^{
                        DyyinFeedClassInstallScheduled=NO;
                        DyyinFeedCompletedOptions=0;
                        DyyinFeedInstallAvailableClasses();
                    });
                });
            }];
        for (NSNotificationName name in @[UIApplicationWillEnterForegroundNotification, UISceneWillEnterForegroundNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) {
                    if (!DyyinFeedFullscreenEnabled) return;
                    for (id progress in DyyinFeedProgressObjects.allObjects) DyyinFeedUpdateProgress(progress);
                }];
        }
        for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UISceneDidActivateNotification,
            UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeKeyNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
                usingBlock:^(__unused NSNotification *note) {
                    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
                    DyyinFeedScheduleLifecycleRefresh();
                }];
        }
    });
    if (DyyinFeedFullscreenEnabled) {
        DyyinFeedInstallPreference();
        DyyinFeedInstallBarLayout(@"AWENormalModeTabBar",@selector(layoutSubviews));
        DyyinFeedInstallBarLayout(@"AWENormalModeTabBar",@selector(didMoveToWindow));
        DyyinFeedInstallSurfaceLayout(@"_UIBarBackground",@selector(layoutSubviews),YES);
        DyyinFeedInstallSnapshot();
        DyyinFeedInstallBottomAccessory(@"AWEMixVideoPanelMoreView",@selector(layoutSubviews));
    }
    DyyinFeedInstallAvailableClasses();
    DyyinFeedRefreshAutoEnableRequests();
    if ((DyyinBool(@"playback.homeFullscreen") || DyyinTabBarStyleMode()==1) || DyyinBool(@"playback.hideLiveEntryTip") || DyyinTabBarStyleMode())
        DyyinFeedScheduleLifecycleRefresh();
}
