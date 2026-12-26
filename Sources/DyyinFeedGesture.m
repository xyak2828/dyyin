// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFeedGesture.h"
#import "DyyinFeedGesturePolicy.h"
#import "DyyinCore.h"
#import <string.h>

static IMP DyyinGestureOriginalAuthor,DyyinGestureOriginalRoute,DyyinGestureOriginalEdge,DyyinGestureOriginalWidthPolicy,DyyinGestureOriginalTouch;
static BOOL DyyinGestureReady;

@interface DyyinFeedTouchSessionV103 : NSObject
@property(nonatomic,weak) UITouch *touch;
@property(nonatomic,weak) UIViewController *owner,*page;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic,weak) UIView *hit;
@property(nonatomic) CGPoint origin;
@property(nonatomic) CGRect bounds;
@property(nonatomic) UIEdgeInsets safeArea;
@property(nonatomic) NSTimeInterval beganTimestamp;
@property(nonatomic) BOOL upperProfile,lowerProfile,blocked,locked;
@property(nonatomic) DyyinFeedGestureRegion region;
@end
@implementation DyyinFeedTouchSessionV103 @end
static char DyyinGestureSessionKey;

static __unsafe_unretained id DyyinGesturePermissionOwner,DyyinGesturePermissionPan;
static BOOL DyyinGestureClassCan(Class cls,NSString *name,const char *result,NSArray<NSString *> *arguments) {
    Method method=cls ? class_getInstanceMethod(cls,NSSelectorFromString(name)) : NULL;
    if (!method || method_getNumberOfArguments(method)!=arguments.count+2) return NO;
    char type[96]={0}; method_getReturnType(method,type,sizeof(type));
    if (!strchr(result,type[0])) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
        if (strcmp(type,arguments[i].UTF8String)) return NO;
    }
    return YES;
}
static BOOL DyyinGestureCan(id object,NSString *name,const char *result,NSArray<NSString *> *arguments) {
    return object && DyyinGestureClassCan(object_getClass(object),name,result,arguments);
}
static id DyyinGestureObject(id object,NSString *name) {
    if (!DyyinGestureCan(object,name,"@",@[])) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}
static BOOL DyyinGestureFlag(id object,NSString *name) {
    if (!DyyinGestureCan(object,name,"Bc",@[])) return NO;
    @try { return ((BOOL (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return NO; }
}
static BOOL DyyinGestureClass(id object,NSString *name) {
    Class target=NSClassFromString(name);
    for (Class cls=object ? object_getClass(object) : Nil;cls && target;cls=class_getSuperclass(cls)) if (cls==target) return YES;
    return NO;
}
static UIViewController *DyyinGestureUnwrapChannel(id current) {

    for (NSUInteger depth=0;[current isKindOfClass:UIViewController.class] && depth<4;depth++) {
        if (!DyyinGestureClass(current,@"AWEHPChannelContainerViewController") &&
            !DyyinGestureClass(current,@"AWEHPNormalChannelPageViewController")) return current;
        id next=DyyinGestureObject(current,@"getCurrentChannelController");
        if (!next || next==current) return nil;
        current=next;
    }
    return nil;
}
static BOOL DyyinGestureChannelPosition(id container,UIViewController *page,NSUInteger *position,NSUInteger *count) {
    if (!DyyinGestureCan(container,@"currentIndex","q",@[])) return NO;
    id ordered=DyyinGestureObject(container,@"orderedViewControllers");
    if (![ordered isKindOfClass:NSArray.class]) return NO;
    long long index=-1;
    @try { index=((long long (*)(id,SEL))objc_msgSend)(container,NSSelectorFromString(@"currentIndex")); }
    @catch (__unused NSException *exception) { return NO; }
    if (index<0 || (unsigned long long)index>=[ordered count] ||
        DyyinGestureUnwrapChannel(ordered[(NSUInteger)index])!=page) return NO;
    if (position) *position=(NSUInteger)index;
    if (count) *count=[ordered count];
    return YES;
}
static UIViewController *DyyinGestureTable(id container) {
    id current=DyyinGestureObject(container,@"currentViewController");

    for (NSUInteger depth=0;current && depth<5;depth++) {
        if (DyyinGestureClass(current,@"AWEFeedTableViewController")) return current;
        if (DyyinGestureClass(current,@"AWEFollowContainerViewController")) current=DyyinGestureObject(current,@"currentViewController");
        else if (DyyinGestureClass(current,@"AFDMultiTabBaseFeedViewController")) current=DyyinGestureObject(current,@"feedTableVC");
        else if (DyyinGestureClass(current,@"AWEHPChannelContainerViewController") ||
                 DyyinGestureClass(current,@"AWEHPNormalChannelPageViewController")) current=DyyinGestureUnwrapChannel(current);
        else current=DyyinGestureObject(current,@"getHandleLeftSlideToUserTableVC");
    }
    return nil;
}
static BOOL DyyinGestureBlockedTouch(UIView *hit,UIView *root) {
    if (!hit || ![hit isDescendantOfView:root]) return YES;
    NSUInteger depth=0;
    for (UIView *v=hit;v && v!=root;v=v.superview) {
        if (depth++>=64) return YES;
        if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UITextView.class]) return YES;
        if ([v isKindOfClass:UIScrollView.class] && !DyyinGestureClass(v,@"AWEFeedSlidingScrollView")) {
            UIScrollView *scroll=(UIScrollView *)v;

            if (scroll.scrollEnabled && scroll.contentSize.width>CGRectGetWidth(scroll.bounds)+1) return YES;
        }
        NSString *name=NSStringFromClass(v.class);
        for (NSString *part in @[@"Progress",@"Slider",@"Seek",@"Comment",@"TextView",@"Input",@"PhotoAlbum",@"ImageAlbum",@"SlidesView"])
            if ([name rangeOfString:part options:NSCaseInsensitiveSearch].location!=NSNotFound) return YES;
    }
    return NO;
}
static BOOL DyyinGestureTouchActive(UITouch *touch) {
    return touch && (touch.phase==UITouchPhaseBegan || touch.phase==UITouchPhaseMoved || touch.phase==UITouchPhaseStationary);
}
static BOOL DyyinGestureProfileOption(BOOL upper) {
    NSString *value=DyyinString(upper ? @"playback.upperLeftSwipe" : @"playback.lowerLeftSwipe");
    if ([value isEqual:@"profile"]) return YES;
    if ([value isEqual:@"tabs"]) return NO;
    return !upper;
}
static void DyyinGestureReceiveTouch(id owner,SEL selector,id gesture,id input) {
    if (DyyinGestureReady && DyyinBool(@"playback.splitHorizontalSwipe") && NSThread.isMainThread &&
        DyyinGestureClass(owner,@"AWEFeedContainerViewController") &&
        [gesture isKindOfClass:UIPanGestureRecognizer.class] && [input isKindOfClass:UITouch.class]) {
        UIPanGestureRecognizer *pan=gesture;UITouch *touch=input;
        DyyinFeedTouchSessionV103 *previous=objc_getAssociatedObject(owner,&DyyinGestureSessionKey);
        if (previous.touch==touch && previous.beganTimestamp==touch.timestamp && DyyinGestureTouchActive(touch)) {
            objc_setAssociatedObject(pan,&DyyinGestureSessionKey,previous,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else {
            UIViewController *controller=owner;UIView *root=controller.viewIfLoaded;UIWindow *window=root.window;
            DyyinFeedTouchSessionV103 *session=[DyyinFeedTouchSessionV103 new];
            session.touch=touch;session.owner=owner;session.page=DyyinGestureObject(owner,@"currentViewController");session.window=window;
            session.origin=[touch locationInView:window];session.bounds=window.bounds;session.safeArea=window.safeAreaInsets;session.hit=touch.view;session.beganTimestamp=touch.timestamp;
            session.upperProfile=DyyinGestureProfileOption(YES);session.lowerProfile=DyyinGestureProfileOption(NO);
            session.blocked=(previous.touch!=touch && DyyinGestureTouchActive(previous.touch)) || touch.phase!=UITouchPhaseBegan ||
                !window || touch.window!=window || pan.numberOfTouches>1 ||
                UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
                controller.transitionCoordinator || DyyinGestureFlag(owner,@"isSliding") ||
                DyyinGestureBlockedTouch(session.hit,root);
            NSUInteger depth=0;
            for (UIViewController *v=DyyinGestureTable(owner) ?: session.page;v && depth++<32;v=v.parentViewController)
                if (v.transitionCoordinator) session.blocked=YES;
            objc_setAssociatedObject(owner,&DyyinGestureSessionKey,session,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(pan,&DyyinGestureSessionKey,session,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    ((void (*)(id,SEL,id,id))DyyinGestureOriginalTouch)(owner,selector,gesture,input);
}
static DyyinFeedTouchSessionV103 *DyyinGestureSession(id owner,UIPanGestureRecognizer *pan) {
    DyyinFeedTouchSessionV103 *current=objc_getAssociatedObject(owner,&DyyinGestureSessionKey);
    DyyinFeedTouchSessionV103 *session=objc_getAssociatedObject(pan,&DyyinGestureSessionKey);
    if (session==current) return session;

    if (current && DyyinGestureTouchActive(current.touch) && pan.numberOfTouches==1 &&
        pan.view.window==current.window && pan.state<=UIGestureRecognizerStateChanged) {
        CGPoint finger=[current.touch locationInView:current.window],point=[pan locationInView:current.window];
        if (hypot(finger.x-point.x,finger.y-point.y)<=4) {
            objc_setAssociatedObject(pan,&DyyinGestureSessionKey,current,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return current;
        }
    }
    return nil;
}
static DyyinFeedGestureRegion DyyinGestureRegion(id container,id gesture) {
    if (!DyyinGestureReady || !DyyinBool(@"playback.splitHorizontalSwipe") || !NSThread.isMainThread ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        !DyyinGestureClass(container,@"AWEFeedContainerViewController") || ![gesture isKindOfClass:UIPanGestureRecognizer.class]) return DyyinFeedGestureNative;
    UIPanGestureRecognizer *pan=gesture;
    DyyinFeedTouchSessionV103 *session=DyyinGestureSession(container,pan);
    if (!session.locked) {

        CGPoint delta=[pan translationInView:pan.view.window];
        if (session && DyyinGestureTouchActive(session.touch)) {
            CGPoint point=[session.touch locationInView:session.window];
            delta=CGPointMake(point.x-session.origin.x,point.y-session.origin.y);
        }
        if (!isfinite(delta.x) || !isfinite(delta.y) || fabs(delta.x)<2 || fabs(delta.x)<fabs(delta.y)*1.5)
            return DyyinFeedGestureNative;
    }
    UIViewController *owner=container;
    UIViewController *page=DyyinGestureObject(container,@"currentViewController");
    UIView *root=owner.viewIfLoaded; UIWindow *window=root.window;
    if (session && (session.blocked || !DyyinGestureTouchActive(session.touch) || session.owner!=owner ||
        session.page!=page || session.window!=window)) return DyyinFeedGestureNative;
    NSUInteger position=0,count=0;

    if (!DyyinGestureChannelPosition(container,page,&position,&count) || position+1==count) return DyyinFeedGestureNative;
    if (![page isKindOfClass:UIViewController.class] || !window || window!=DyyinActiveWindow() || window.hidden || root.hidden || root.alpha<=.01 ||
        !root.userInteractionEnabled || pan.numberOfTouches>1 ||
        pan.state>(session ? UIGestureRecognizerStateChanged : UIGestureRecognizerStateBegan) ||
        !pan.enabled || !pan.view || pan.view.window!=window ||
        (![pan.view isDescendantOfView:root] && ![root isDescendantOfView:pan.view]) ||
        owner.isBeingDismissed || owner.isMovingFromParentViewController ||
        owner.presentedViewController || (!session && (owner.transitionCoordinator || DyyinGestureFlag(owner,@"isSliding"))) ||
        ![page.viewIfLoaded isDescendantOfView:root]) return DyyinFeedGestureNative;
    UIViewController *table=DyyinGestureTable(container);
    UIViewController *top=DyyinTopController(); BOOL found=NO,ownerReached=NO,pageReached=NO; NSUInteger ancestors=0;
    for (UIViewController *v=table ?: page,*child=nil;v && ancestors++<32;child=v,v=v.parentViewController) {
        if (v.presentedViewController || v.isBeingDismissed || v.isMovingFromParentViewController || (!session && v.transitionCoordinator) ||
            DyyinGestureFlag(v,@"isShowingFollowGroupSelectionPanel") || DyyinGestureFlag(v,@"isShowingFollowGroupPanel") ||
            DyyinGestureFlag(v,@"isCommentPanelShowing") || DyyinGestureFlag(v,@"isLikeUserPanelShowing") ||
            DyyinGestureFlag(v,@"isRelatedVideoPanelShowing")) return DyyinFeedGestureNative;
        if ([v isKindOfClass:UINavigationController.class] && child && ((UINavigationController *)v).visibleViewController!=child) return DyyinFeedGestureNative;
        if ([v isKindOfClass:UITabBarController.class] && child && ((UITabBarController *)v).selectedViewController!=child) return DyyinFeedGestureNative;
        if (v==page) pageReached=YES;
        if (v==owner) ownerReached=YES;
        if (v==top) found=YES;
    }
    if (!found || !ownerReached || !pageReached || DyyinGestureFlag(table,@"isCommentPanelShowing")) return DyyinFeedGestureNative;
    for (UIView *v=page.viewIfLoaded;v;v=v.superview) {
        if (v.hidden || v.alpha<=.01 || !v.userInteractionEnabled) return DyyinFeedGestureNative;
        if (v==root) break;
    }
    id interaction=DyyinGestureObject(table,@"currentInteractionController");
    if (DyyinGestureFlag(interaction,@"sharePanelShowed") || DyyinGestureFlag(interaction,@"isSlidingPorgressSlider")) return DyyinFeedGestureNative;
    if (DyyinGestureClass(page,@"AFDMultiTabBaseFeedViewController")) {

        id mask=DyyinGestureObject(DyyinGestureObject(table,@"currentCell"),@"feedTableViewCellMaskView");
        if ([mask isKindOfClass:UIView.class] && [(UIView *)mask superview]) return DyyinFeedGestureNative;
    }
    CGPoint translation=[pan translationInView:window],point=[pan locationInView:window];
    CGRect bounds=window.bounds;UIEdgeInsets safeArea=window.safeAreaInsets;
    if (session) {
        point=session.origin;CGPoint current=[session.touch locationInView:window];
        translation=CGPointMake(current.x-point.x,current.y-point.y);bounds=session.bounds;safeArea=session.safeArea;
    } else { point.x-=translation.x;point.y-=translation.y; }
    DyyinFeedGestureRegion region=session.locked ? session.region : DyyinFeedGestureClassify(CGRectGetWidth(bounds),CGRectGetHeight(bounds),
        safeArea.top,safeArea.bottom,point.x-bounds.origin.x,point.y-bounds.origin.y,translation.x,translation.y);
    if (!session.locked && region!=DyyinFeedGestureNative && translation.x<0) {
        BOOL upper=region==DyyinFeedGestureTopTabs;
        BOOL profile=session ? (upper ? session.upperProfile : session.lowerProfile) : DyyinGestureProfileOption(upper);
        region=profile ? DyyinFeedGestureAuthor : DyyinFeedGestureTopTabs;
    }
    if (region==DyyinFeedGestureTopTabs && translation.x>0 && position==0) return DyyinFeedGestureNative;
    UIView *hit=session ? session.hit : [root hitTest:[root convertPoint:point fromView:window] withEvent:nil];
    if (region==DyyinFeedGestureNative || DyyinGestureBlockedTouch(hit,root)) return DyyinFeedGestureNative;
    if (region==DyyinFeedGestureAuthor && (!table || ![table.viewIfLoaded isDescendantOfView:page.viewIfLoaded] ||
        table.viewIfLoaded.hidden || table.viewIfLoaded.alpha<=.01)) return DyyinFeedGestureNative;
    if (session && !session.locked) { session.region=region;session.locked=YES; }
    return region;
}
static NSUInteger DyyinGestureWidthPolicy(id policy,SEL selector,id gesture,id __autoreleasing *reason) {

    if (NSThread.isMainThread && DyyinGesturePermissionOwner && gesture==DyyinGesturePermissionPan &&
        object_getClass(policy)==NSClassFromString(@"AWEHPLeftSlideToUserController") &&
        DyyinGestureObject(policy,@"container")==DyyinGesturePermissionOwner &&
        DyyinGestureRegion(DyyinGesturePermissionOwner,gesture)==DyyinFeedGestureAuthor) {
        if (reason) *reason=nil;
        return 1;
    }
    return ((NSUInteger (*)(id,SEL,id,id __autoreleasing *))DyyinGestureOriginalWidthPolicy)(policy,selector,gesture,reason);
}
static BOOL DyyinGestureAuthorSupported(id container,id gesture) {
    UIViewController *table=DyyinGestureTable(container);
    if (!table || !DyyinGestureFlag(table,@"canLeftPanToUserProfile") ||
        !DyyinGestureCan(table,@"transition_destinatedViewControllerForSlideDirection:gestureRecognizer:","@",@[@"Q",@"@"])) return NO;
    id page=DyyinGestureObject(container,@"currentViewController");
    if (!DyyinGestureCan(page,@"transition_destinatedViewControllerForSlideDirection:gestureRecognizer:","@",@[@"Q",@"@"])) return NO;
    id model=DyyinGestureObject(table,@"currentAweme"),visible=DyyinGestureObject(page,@"currentAweme");
    id author=DyyinGestureObject(table,@"currentAwemeAuthorID");

    if (!model || (visible && model!=visible)) return NO;
    if (![author isKindOfClass:NSString.class] || ![author length]) {
        if (!DyyinGestureFlag(model,@"isLive")) return NO;
        id room=DyyinGestureObject(model,@"liveRoomModel");
        author=DyyinGestureObject(DyyinGestureObject(room,@"owner"),@"userID");
        if (!(([author isKindOfClass:NSString.class] && [author length]) ||
            ([author isKindOfClass:NSNumber.class] && [author longLongValue]>0))) return NO;
    }
    id manager=DyyinGestureObject(container,@"controllerManager");
    if (!DyyinGestureCan(manager,@"hpCanLeftSlideToUserPageWithPan:reason:","Q",@[@"@",@"^@"])) return NO;
    id reason=nil;
    NSUInteger decision=2;
    id previousOwner=DyyinGesturePermissionOwner,previousPan=DyyinGesturePermissionPan;
    DyyinGesturePermissionOwner=container;DyyinGesturePermissionPan=gesture;
    @try { decision=((NSUInteger (*)(id,SEL,id,id __autoreleasing *))objc_msgSend)(manager,
        NSSelectorFromString(@"hpCanLeftSlideToUserPageWithPan:reason:"),gesture,&reason); }
    @catch (__unused NSException *exception) { return NO; }
    @finally { DyyinGesturePermissionOwner=previousOwner;DyyinGesturePermissionPan=previousPan; }

    return decision<2;
}
static BOOL DyyinGestureCanAuthor(id owner,SEL selector,id gesture,id __autoreleasing *reason) {
    DyyinFeedGestureRegion region=DyyinGestureRegion(owner,gesture);
    if (region==DyyinFeedGestureTopTabs) return NO;
    BOOL original=((BOOL (*)(id,SEL,id,id __autoreleasing *))DyyinGestureOriginalAuthor)(owner,selector,gesture,reason);
    if (original || region!=DyyinFeedGestureAuthor || !DyyinGestureAuthorSupported(owner,gesture)) return original;
    if (reason) *reason=nil;
    return YES;
}
static id DyyinGestureRoute(id owner,SEL selector,NSUInteger direction,id gesture,id __autoreleasing *reason) {
    DyyinFeedGestureRegion region=DyyinGestureRegion(owner,gesture);
    if ((direction==4 || direction==8) && region==DyyinFeedGestureTopTabs) return nil;
    if (direction==4 && region==DyyinFeedGestureAuthor && DyyinGestureAuthorSupported(owner,gesture)) {
        id destination=nil;
        @try { destination=((id (*)(id,SEL,NSUInteger,id))objc_msgSend)(DyyinGestureObject(owner,@"currentViewController"),
            NSSelectorFromString(@"transition_destinatedViewControllerForSlideDirection:gestureRecognizer:"),direction,gesture); }
        @catch (__unused NSException *exception) {}
        if (destination) { if (reason) *reason=nil; return destination; }
    }
    return ((id (*)(id,SEL,NSUInteger,id,id __autoreleasing *))DyyinGestureOriginalRoute)(owner,selector,direction,gesture,reason);
}
static BOOL DyyinGestureRightEdge(id scroll,SEL selector,id gesture) {
    id owner=DyyinGestureObject(scroll,@"homepageDelegate");
    DyyinFeedGestureRegion region=DyyinGestureRegion(owner,gesture);
    if (region==DyyinFeedGestureTopTabs) return NO;

    if (region==DyyinFeedGestureAuthor && [scroll isKindOfClass:UIScrollView.class] &&
        gesture==[(UIScrollView *)scroll panGestureRecognizer] && DyyinGestureAuthorSupported(owner,gesture)) return YES;
    return ((BOOL (*)(id,SEL,id))DyyinGestureOriginalEdge)(scroll,selector,gesture);
}
static void DyyinGestureInstallAvailable(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinGestureInstallAvailable(); }); return; }
    if (!DyyinBool(@"playback.splitHorizontalSwipe") || DyyinGestureReady) return;
    Class container=NSClassFromString(@"AWEFeedContainerViewController"),scroll=NSClassFromString(@"AWEFeedSlidingScrollView");
    Class widthPolicy=NSClassFromString(@"AWEHPLeftSlideToUserController");
    SEL author=NSSelectorFromString(@"p_canLeftSlideToUserWithPan:reason:");
    SEL route=NSSelectorFromString(@"transition_destinatedViewControllerForSlideDirection:gestureRecognizer:reason:");
    SEL edge=NSSelectorFromString(@"rightEdgePan:");
    SEL permission=NSSelectorFromString(@"hpCanLeftSlideToUserPageWithPan:reason:");
    SEL touch=NSSelectorFromString(@"awe_slidingScrollViewWithPan:shouldReceiveTouch:");

    if (!container || !scroll) return;
    BOOL compatible=DyyinGestureClassCan(container,NSStringFromSelector(author),"Bc",@[@"@",@"^@"]) &&
        DyyinGestureClassCan(container,NSStringFromSelector(route),"@",@[@"Q",@"@",@"^@"]) &&
        DyyinGestureClassCan(scroll,NSStringFromSelector(edge),"Bc",@[@"@"]) &&
        DyyinGestureClassCan(widthPolicy,NSStringFromSelector(permission),"Q",@[@"@",@"^@"]) &&
        DyyinGestureClassCan(container,NSStringFromSelector(touch),"v",@[@"@",@"@"]);
    if (!compatible) return;
    if (!DyyinGestureOriginalAuthor) DyyinHook(container,author,(IMP)DyyinGestureCanAuthor,&DyyinGestureOriginalAuthor);
    if (!DyyinGestureOriginalRoute) DyyinHook(container,route,(IMP)DyyinGestureRoute,&DyyinGestureOriginalRoute);
    if (!DyyinGestureOriginalEdge) DyyinHook(scroll,edge,(IMP)DyyinGestureRightEdge,&DyyinGestureOriginalEdge);
    if (!DyyinGestureOriginalWidthPolicy) DyyinHook(widthPolicy,permission,(IMP)DyyinGestureWidthPolicy,&DyyinGestureOriginalWidthPolicy);
    if (!DyyinGestureOriginalTouch) DyyinHook(container,touch,(IMP)DyyinGestureReceiveTouch,&DyyinGestureOriginalTouch);
    DyyinGestureReady=DyyinGestureOriginalAuthor && DyyinGestureOriginalRoute && DyyinGestureOriginalEdge && DyyinGestureOriginalWidthPolicy && DyyinGestureOriginalTouch;
}
void DyyinInstallFeedGestureHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (!key.length || [key isEqual:@"playback.splitHorizontalSwipe"]) DyyinGestureInstallAvailable();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(),^{ DyyinGestureInstallAvailable(); });
        }];
    });
    DyyinGestureInstallAvailable();
}
