// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinPinchGuard.h"
#import "DyyinCore.h"
#import <math.h>
#import <string.h>

static char DyyinPinchEntryKey;
static NSMutableSet<NSString *> *DyyinPinchHooks;

static BOOL DyyinPinchMethod(Method method,const char *result,NSArray<NSString *> *arguments) {
    if (!method || method_getNumberOfArguments(method)!=arguments.count+2) return NO;
    char type[128]={0}; method_getReturnType(method,type,sizeof(type));
    if (strcmp(type,result)) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
        if (![arguments[i] isEqualToString:[NSString stringWithUTF8String:type]]) return NO;
    }
    return YES;
}
static BOOL DyyinPinchPage(id page) {
    return [page isKindOfClass:NSClassFromString(@"AFDPureModePageContainerViewController")];
}
static UIViewController *DyyinPinchOwner(UICollectionView *collection) {
    Class listClass=NSClassFromString(@"AFDPureModePageListViewController");
    UIResponder *responder=collection;
    UIViewController *list=nil;
    for (NSUInteger depth=0;responder && depth<64;depth++,responder=responder.nextResponder) {
        if ([responder isKindOfClass:listClass]) { list=(id)responder; break; }
    }
    if (!list.viewIfLoaded || ![collection isDescendantOfView:list.viewIfLoaded]) return nil;
    UIViewController *page=list.parentViewController;
    for (NSUInteger depth=0;page && depth<32;depth++,page=page.parentViewController) {
        if (DyyinPinchPage(page)) return page;
    }
    return nil;
}
static BOOL DyyinPinchBlocksVertical(UICollectionView *collection,UIGestureRecognizer *gesture) {
    if (!NSThread.isMainThread || !DyyinBool(@"playback.pinchLock") ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || !collection.window ||
        collection.hidden || collection.alpha<=.01 || !collection.userInteractionEnabled || !collection.scrollEnabled) return NO;
    UIPanGestureRecognizer *pan=collection.panGestureRecognizer;
    if (gesture!=pan || gesture.view!=collection || !pan.enabled || pan.numberOfTouches!=1 ||
        (pan.state!=UIGestureRecognizerStatePossible && pan.state!=UIGestureRecognizerStateBegan)) return NO;

    CGPoint direction=[pan translationInView:collection];
    if (direction.x==0 && direction.y==0) direction=[pan velocityInView:collection];
    if (!isfinite(direction.x) || !isfinite(direction.y) || fabs(direction.y)<=fabs(direction.x)) return NO;
    UIViewController *page=DyyinPinchOwner(collection);
    if (!page || ![objc_getAssociatedObject(page,&DyyinPinchEntryKey) boolValue] ||
        page.viewIfLoaded.window!=collection.window || ![collection isDescendantOfView:page.viewIfLoaded] ||
        page.viewIfLoaded.hidden || page.viewIfLoaded.alpha<=.01 || page.isBeingDismissed || page.isBeingPresented ||
        page.isMovingFromParentViewController || page.presentedViewController) return NO;
    id context=DyyinRead(page,@"currentCellVCContext");
    if (![context isKindOfClass:NSClassFromString(@"AFDPureModePageContext")]) return NO;

    if ([DyyinRead(context,@"isInScaleMode") boolValue] || [DyyinRead(context,@"isInAlbumPreview") boolValue] ||
        [DyyinRead(context,@"isEnteringPureMode") boolValue] || [DyyinRead(context,@"isHorizontalScrolling") boolValue] ||
        [DyyinRead(DyyinRead(page,@"context"),@"isEnteringPureMode") boolValue]) return NO;
    return YES;
}
static void DyyinPinchInstallKnownHooks(void) {
    if (!DyyinBool(@"playback.pinchLock")) return;
    NSString *entryName=@"AFDPinchZoomEventTracker";
    Class tracker=NSClassFromString(entryName);
    SEL entry=NSSelectorFromString(@"configWithPureModeVC:isEnterPinchView:isPinchTransition:");
    if (![DyyinPinchHooks containsObject:entryName] &&
        DyyinPinchMethod(class_getInstanceMethod(tracker,entry),"v",@[@"@",@(@encode(BOOL)),@(@encode(BOOL))])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id owner,id page,BOOL entering,BOOL interactive) {
            ((void (*)(id,SEL,id,BOOL,BOOL))original)(owner,entry,page,entering,interactive);

            if (NSThread.isMainThread && entering && DyyinPinchPage(page))
                objc_setAssociatedObject(page,&DyyinPinchEntryKey,@(interactive),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        });
        BOOL installed=DyyinHook(tracker,entry,replacement,&original);
        if (installed) [DyyinPinchHooks addObject:entryName]; else imp_removeBlock(replacement);
        DyyinRecordHook(@"PinchGuard.NativeEntry",installed);
    }
    if (![DyyinPinchHooks containsObject:entryName]) return;
    for (NSString *name in @[@"AWEFeedPlayControlImpl.PureModePageCollectionView",@"_TtC22AWEFeedPlayControlImpl26PureModePageCollectionView"]) {
        Class cls=NSClassFromString(name); if (!cls || ![cls isSubclassOfClass:UICollectionView.class]) continue;
        NSString *key=NSStringFromClass(cls); if ([DyyinPinchHooks containsObject:key]) continue;
        SEL begin=@selector(gestureRecognizerShouldBegin:);
        if (!DyyinPinchMethod(class_getInstanceMethod(cls,begin),@encode(BOOL),@[@"@"])) continue;
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^BOOL(UICollectionView *owner,UIGestureRecognizer *gesture) {
            BOOL allowed=((BOOL (*)(id,SEL,id))original)(owner,begin,gesture);
            return allowed && !DyyinPinchBlocksVertical(owner,gesture);
        });
        BOOL installed=DyyinHook(cls,begin,replacement,&original);
        if (installed) [DyyinPinchHooks addObject:key]; else imp_removeBlock(replacement);
        DyyinRecordHook(@"PinchGuard.VerticalSwipe",installed);
    }
}
void DyyinInstallPinchGuard(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallPinchGuard(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DyyinPinchHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if (!key.length || [key isEqualToString:@"playback.pinchLock"]) DyyinPinchInstallKnownHooks();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([name isEqualToString:@"AFDPinchZoomEventTracker"] ||
                    [name isEqualToString:@"AWEFeedPlayControlImpl.PureModePageCollectionView"] ||
                    [name isEqualToString:@"_TtC22AWEFeedPlayControlImpl26PureModePageCollectionView"]) {
                    dispatch_async(dispatch_get_main_queue(),^{ DyyinPinchInstallKnownHooks(); }); break;
                }
            }
        }];
    });
    DyyinPinchInstallKnownHooks();
}
