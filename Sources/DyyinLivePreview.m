// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveInfo.h"
#import "DyyinLiveAppearance.h"
#import "DyyinLivePreviewModel.h"
#import "DyyinLivePreviewSession.h"
#import "DyyinLiveIdentity.h"
#import "DyyinLiveGuest.h"
#import "DyyinLiveFloatingButton.h"
#import <QuartzCore/QuartzCore.h>
#import <errno.h>
#import <limits.h>
#import <stdlib.h>
#import <string.h>
static char DyyinPreviewMountedBadgeKey, DyyinPreviewHostStateKey;
static DyyinPreviewMountRegistryV103 *DyyinPreviewMounts;
typedef NS_ENUM(NSInteger, DyyinPreviewDisplayMode) { DyyinPreviewDisplayModeDisabled, DyyinPreviewDisplayModeFormatted, DyyinPreviewDisplayModePrecise };
@interface DyyinPreviewFormatterV103 : NSObject
+ (NSString *)formatViewerCount:(long long)count;
+ (NSString *)preciseViewerCount:(long long)count;
@end
@implementation DyyinPreviewFormatterV103

+ (NSString *)formatViewerCount:(long long)count {
    char text[40]; DyyinLiveViewerCountLabel(text,sizeof(text),count,true);
    return [NSString stringWithUTF8String:text];
}

+ (NSString *)preciseViewerCount:(long long)count {
    char text[40]; DyyinLiveViewerCountLabel(text,sizeof(text),count,false);
    return [NSString stringWithUTF8String:text];
}

@end

@interface DyyinPreviewPassThroughContainerV103 : UIView
@property(nonatomic) BOOL passesBackgroundTouches;
@end
@implementation DyyinPreviewPassThroughContainerV103
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *target=[super hitTest:point withEvent:event];
    return target==self && self.passesBackgroundTouches ? nil : target;
}
@end

static NSArray<Class> *DyyinPreviewCardClasses;
static UIView *DyyinPreviewRootView(id owner) {
    if ([owner isKindOfClass:UIViewController.class]) return [owner viewIfLoaded];
    if ([owner isKindOfClass:UITableViewCell.class]) return [owner contentView];
    if ([owner isKindOfClass:UICollectionViewCell.class]) return [owner contentView];
    return [owner isKindOfClass:UIView.class] ? owner : nil;
}
static UIViewController *DyyinPreviewOwningController(id owner) {
    if ([owner isKindOfClass:UIViewController.class]) return owner;
    for (UIResponder *responder = DyyinPreviewRootView(owner); responder; responder = responder.nextResponder)
        if ([responder isKindOfClass:UIViewController.class]) return (UIViewController *)responder;
    return nil;
}
static BOOL DyyinPreviewIsCardView(UIView *view) {
    for (Class cls in DyyinPreviewCardClasses) if ([view isKindOfClass:cls]) return YES;
    return NO;
}

@interface UIView (DyyinPreviewHostV103) <DyyinPreviewHostNodeV103>
@end
@implementation UIView (DyyinPreviewHostV103)
- (id<DyyinPreviewHostNodeV103>)dyyin_previewParent { return self.superview; }
- (id<DyyinPreviewHostNodeV103>)dyyin_previewContent {
    if ([self isKindOfClass:UITableViewCell.class]) return ((UITableViewCell *)self).contentView;
    if ([self isKindOfClass:UICollectionViewCell.class]) return ((UICollectionViewCell *)self).contentView;
    return self;
}
- (BOOL)dyyin_previewIsCard { return DyyinPreviewIsCardView(self); }
- (BOOL)dyyin_previewIsCell { return [self isKindOfClass:UITableViewCell.class] || [self isKindOfClass:UICollectionViewCell.class]; }
- (BOOL)dyyin_previewIsScroll { return [self isKindOfClass:UIScrollView.class]; }
- (BOOL)dyyin_previewIsVisible { return !self.hidden && self.alpha > .01; }
- (id)dyyin_previewMount { return objc_getAssociatedObject(self, &DyyinPreviewHostStateKey); }
- (void)dyyin_setPreviewMount:(id)mount { objc_setAssociatedObject(self, &DyyinPreviewHostStateKey, mount, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
@end

static BOOL DyyinPreviewSourceVisibleInHost(id owner, UIView *host) {
    UIView *view = DyyinPreviewRootView(owner);
    return DyyinPreviewCanonicalHost(view) == host && DyyinPreviewNodeVisibleInHost(view, host);
}

static DyyinPreviewDisplayMode DyyinPreviewCurrentDisplayMode(void) {
    return !DyyinBool(@"liveInfo.viewers") ? DyyinPreviewDisplayModeDisabled : [DyyinString(@"liveInfo.countFormat") isEqual:@"exact"] ? DyyinPreviewDisplayModePrecise : DyyinPreviewDisplayModeFormatted;
}

#pragma mark - 预览徽章生命周期

static UIViewController *DyyinPreviewPreviewControllerForView(UIView *view) {
    Class previewClass = NSClassFromString(@"AWELiveNewPreStreamViewController");
    if (!previewClass) {
        return nil;
    }
    for (UIResponder *responder = view; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:[UIViewController class]]) {
            continue;
        }
        for (UIViewController *controller = (UIViewController *)responder;
             controller; controller = controller.parentViewController) {
            if ([controller isKindOfClass:previewClass]) {
                return controller;
            }
        }
    }
    return nil;
}

static UIView *DyyinPreviewFindStatusLabel(UIView *root, NSUInteger depth) {
    if (!root || depth > 20 || root.hidden || root.alpha <= .01) {
        return nil;
    }
    Class labelClass = NSClassFromString(@"AWELiveFeedStatusLabel");
    if (labelClass && [root isKindOfClass:labelClass]) {
        return root;
    }
    for (UIView *subview in root.subviews) {
        UIView *label = DyyinPreviewFindStatusLabel(subview, depth + 1);
        if (label) {
            return label;
        }
    }
    return nil;
}

static BOOL DyyinPreviewUsableRect(CGRect rect) {
    return !CGRectIsNull(rect) && !CGRectIsInfinite(rect) && !CGRectIsEmpty(rect) &&
           isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
           isfinite(rect.size.width) && isfinite(rect.size.height);
}

static CGRect DyyinPreviewSeparateFrame(CGRect frame,CGRect obstacle,CGRect available) {
    CGRect candidates[]={CGRectMake(frame.origin.x,CGRectGetMaxY(obstacle)+6,frame.size.width,frame.size.height),
        CGRectMake(frame.origin.x,CGRectGetMinY(obstacle)-frame.size.height-6,frame.size.width,frame.size.height),
        CGRectMake(CGRectGetMinX(obstacle)-frame.size.width-6,frame.origin.y,frame.size.width,frame.size.height),
        CGRectMake(CGRectGetMaxX(obstacle)+6,frame.origin.y,frame.size.width,frame.size.height)};
    CGRect best=CGRectZero; double distance=INFINITY;
    for (NSUInteger i=0;i<sizeof(candidates)/sizeof(candidates[0]);i++) {
        CGRect candidate=candidates[i];
        if (!DyyinPreviewUsableRect(candidate) || !CGRectContainsRect(available,candidate) ||
            CGRectIntersectsRect(CGRectInset(obstacle,-3,-3),candidate)) continue;
        double dx=candidate.origin.x-frame.origin.x,dy=candidate.origin.y-frame.origin.y;
        if (dx*dx+dy*dy<distance) { best=candidate; distance=dx*dx+dy*dy; }
    }
    return best;
}

static CGRect DyyinPreviewCompactBounds(UIView *root) {
    CGRect bounds=UIEdgeInsetsInsetRect(root.bounds,root.safeAreaInsets);
    id owner=DyyinPreviewIsCardView(root.superview) ? root.superview : root;
    id avatar=nil;

    if ([owner isKindOfClass:NSClassFromString(@"AWESkylightLiveCell")])
        avatar=DyyinPreviewValueForKey(DyyinPreviewValueForKey(owner,@"entranceView"),@"topImageView");
    else if ([owner isKindOfClass:NSClassFromString(@"AWEFeedLiveTabHistoryCollectionViewCell")])
        avatar=DyyinPreviewValueForKey(owner,@"icon");
    if ([avatar isKindOfClass:UIView.class] && [avatar isDescendantOfView:root]) {
        CGRect frame=CGRectIntersection(bounds,[avatar convertRect:[avatar bounds] toView:root]);
        if (DyyinPreviewUsableRect(frame) && DyyinLivePreviewCompactHost(frame.size.width,frame.size.height)) return frame;
    }
    return DyyinLivePreviewCompactHost(bounds.size.width,bounds.size.height) ? bounds : CGRectNull;
}

// 滑动转场的回调可能早于手势最终结果。
// 结合裁剪区域和容器控制器状态确认卡片是否真正离开。
static BOOL DyyinPreviewPreviewIsMostlyVisible(id owner, UIView *root) {
    UIViewController *controller = DyyinPreviewOwningController(owner);
    UIWindow *window = root.window;
    if (!window) {
        return NO;
    }
    for (UIViewController *child = controller; child; child = child.parentViewController) {
        UIViewController *parent = child.parentViewController;
        if ([parent isKindOfClass:UINavigationController.class] &&
            ((UINavigationController *)parent).visibleViewController != child) {
            return NO;
        }
        if ([parent isKindOfClass:UITabBarController.class] &&
            ((UITabBarController *)parent).selectedViewController != child) {
            return NO;
        }
        UIViewController *presented = child.presentedViewController;
        if (presented.viewIfLoaded.window && !presented.isBeingDismissed) {
            return NO;
        }
    }
    CGRect frame = [root convertRect:root.bounds toView:window];
    if (!DyyinPreviewUsableRect(frame)) {
        return NO;
    }
    CGRect visible = CGRectIntersection(frame, window.bounds);
    for (UIView *view = root; view; view = view.superview) {
        if (view.hidden || view.alpha <= 0.01) {
            return NO;
        }
        if (view.clipsToBounds) {
            CGRect clip = [view convertRect:view.bounds toView:window];
            if (!DyyinPreviewUsableRect(clip)) {
                return NO;
            }
            visible = CGRectIntersection(visible, clip);
        }
    }
    return DyyinPreviewUsableRect(visible) &&
        visible.size.width >= frame.size.width * 0.5 &&
        visible.size.height >= frame.size.height * 0.5;
}

static BOOL DyyinPreviewPlacementAnimating(UIView *root) {
    for (UIView *view = root; view && ![view isKindOfClass:UIWindow.class]; view = view.superview) {
        CALayer *presentation = view.layer.presentationLayer;
        if (!presentation) continue;
        CGRect shown = presentation.frame, target = view.layer.frame;
        if (!DyyinLivePreviewGeometrySettled(shown.origin.x - target.origin.x, shown.origin.y - target.origin.y,
                                             shown.size.width - target.size.width, shown.size.height - target.size.height)) return YES;
    }
    return NO;
}

static BOOL DyyinPreviewScrollIsMoving(UIScrollView *scrollView) {
    return scrollView.tracking || scrollView.dragging || scrollView.decelerating;
}

static UIScrollView *DyyinPreviewPreviewScrollView(UIView *root) {
    UIScrollView *nearest = nil;
    for (UIView *view = root.superview; view; view = view.superview) {
        if ([view isKindOfClass:UIScrollView.class]) {
            UIScrollView *scrollView = (UIScrollView *)view;
            if (DyyinPreviewScrollIsMoving(scrollView)) {
                return scrollView;
            }
            if (!nearest) nearest = scrollView;
        }
    }
    return nearest;
}

@interface DyyinPreviewPreviewStateV103 : NSObject <DyyinPreviewMountV103, UIGestureRecognizerDelegate>
@property (nonatomic, weak) id controller;
@property (nonatomic, weak) UIView *hostView;
@property (nonatomic, strong) NSHashTable *sourceOwners;
@property (nonatomic, strong) DyyinPreviewRoomSessionV103 *session;
@property (nonatomic) BOOL retired;
@property (nonatomic, weak) UIView *statusLabel;
@property (nonatomic, strong) DyyinLiveCapsuleV103 *badge;
@property(nonatomic, strong) DyyinLiveCapsuleV103 *durationBadge;
@property(nonatomic) double stableAt;
@property(nonatomic) UIEdgeInsets stableInsets;
@property(nonatomic) CGRect stableRect;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) NSTimer *visibilityTimer;
@property (nonatomic, strong) NSTimer *layoutRetryTimer;
@property (nonatomic, weak) UIScrollView *disappearingScrollView;
@property (nonatomic, assign) BOOL disappearancePending;
@property (nonatomic, assign) BOOL transitionInProgress;
@property (nonatomic, assign) NSUInteger disappearanceGeneration;
@property (nonatomic, assign) NSUInteger settledVisibilityPasses;
@property (nonatomic, assign) NSUInteger layoutRetriesRemaining;
@property (nonatomic, assign) CGRect lastVisibilityRect;
@property (nonatomic, strong) UIView *badgeContainer;
@property (nonatomic, strong) UIView *identityChoiceControl;
@property (nonatomic, strong) UITapGestureRecognizer *overlayToggle;
@property (nonatomic) BOOL overlaysCollapsed;
@property (nonatomic, strong) NSNumber *cardGuestChoice;
@property (nonatomic, copy) NSString *cardGuestChoiceRoomID;
@property (nonatomic, strong) UIButton *guestIdentityButton;
@property (nonatomic, strong) UIButton *accountIdentityButton;
@property (nonatomic, strong) UIPanGestureRecognizer *badgePan;
@property (nonatomic, strong) UILongPressGestureRecognizer *badgeHold;
@property (nonatomic, strong) UIPanGestureRecognizer *identityPan;
@property (nonatomic, strong) UILongPressGestureRecognizer *identityHold;
@property (nonatomic, assign) CGPoint identityDragOrigin;
@property (nonatomic, assign) CGSize identityDragBounds;
@property (nonatomic, assign) BOOL identityDragging;
@property (nonatomic, assign) CGPoint badgeDragOrigin;
@property (nonatomic, assign) CGSize badgeDragBounds;
@property (nonatomic, assign) BOOL badgeDragging;
@property (nonatomic, strong) id defaultsObserver;
@property (nonatomic, strong) id backgroundObserver;
@property (nonatomic, strong) id foregroundObserver;
@property (nonatomic, strong) id roomAPI;
@property (nonatomic, strong) NSTimer *requestTimeoutTimer;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) BOOL refreshScheduled;
- (instancetype)initWithController:(id)controller host:(UIView *)host;
- (void)scheduleRefresh;
- (void)refresh;
- (void)activate;
- (void)beginDisappearance;
- (void)deactivate;
- (void)clearContent;
- (void)resetViewerCount;
- (void)hideBadges;
- (void)updateBadgeInteraction;
- (void)updateIdentityChoiceSelection:(BOOL)guest;
@end

static DyyinPreviewPreviewStateV103 *DyyinPreviewStateForController(id controller, BOOL create);

@implementation DyyinPreviewPreviewStateV103

- (instancetype)initWithController:(id)controller host:(UIView *)host {
    self = [super init];
    if (self) {
        _controller = controller;
        _hostView = host;
        _sourceOwners = [NSHashTable weakObjectsHashTable];
        [_sourceOwners addObject:controller];
        _session = [DyyinPreviewRoomSessionV103 new];
        _layoutRetriesRemaining = 45;
        __weak DyyinPreviewPreviewStateV103 *weakSelf = self;
        _defaultsObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:DyyinPreferencesChangedNotification
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *notification) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [weakSelf updateBadgeInteraction];
                            [weakSelf scheduleRefresh];
                        });
                    }];
        _backgroundObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationWillResignActiveNotification
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *notification) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [weakSelf pauseForApplicationState];
                        });
                    }];
        _foregroundObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *notification) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [weakSelf resumeForApplicationState];
                        });
                    }];
    }
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    [_visibilityTimer invalidate];
    [_layoutRetryTimer invalidate];
    [_requestTimeoutTimer invalidate];
    if (_defaultsObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:_defaultsObserver];
    }
    if (_backgroundObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:_backgroundObserver];
    }
    if (_foregroundObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:_foregroundObserver];
    }
    [_badge removeFromSuperview]; [_durationBadge removeFromSuperview];
    [_badgeHold.view removeGestureRecognizer:_badgeHold];
    [_identityHold.view removeGestureRecognizer:_identityHold];
    [_overlayToggle.view removeGestureRecognizer:_overlayToggle];
    [_identityChoiceControl removeFromSuperview];
    [_badgeContainer removeFromSuperview];
}

- (void)stopLayoutRetry {
    [self.layoutRetryTimer invalidate];
    self.layoutRetryTimer = nil;
}

- (id<DyyinPreviewHostNodeV103>)previewHost { return self.hostView; }

- (void)retirePreviewMount {
    self.retired = YES;
    [self deactivate];
}

- (void)hideBadges {
    self.badgeContainer.hidden = YES;
    self.identityChoiceControl.hidden = YES;
    self.badge.hidden = YES;
    self.durationBadge.hidden = YES;
}

- (void)removeBadge {
    [self stopLayoutRetry];
    if (objc_getAssociatedObject(self.hostView, &DyyinPreviewMountedBadgeKey) == self.badgeContainer)
        objc_setAssociatedObject(self.hostView, &DyyinPreviewMountedBadgeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self.badge removeFromSuperview];
    self.badge = nil; [self.durationBadge removeFromSuperview]; self.durationBadge = nil;
    [self.identityChoiceControl removeFromSuperview]; self.identityChoiceControl=nil;
    self.guestIdentityButton=nil; self.accountIdentityButton=nil;
    [self.badgeHold.view removeGestureRecognizer:self.badgeHold]; self.badgeHold=nil;
    [self.identityHold.view removeGestureRecognizer:self.identityHold]; self.identityHold=nil; self.identityPan=nil;
    [self.badgeContainer removeFromSuperview]; self.badgeContainer = nil; self.badgePan = nil;
    self.badgeDragging = NO; self.identityDragging=NO;
}

- (void)stopTimer {
    [self.timer invalidate];
    self.timer = nil;
}

- (void)cancelDisappearance {
    [self.visibilityTimer invalidate];
    self.visibilityTimer = nil;
    self.disappearancePending = NO;
    self.transitionInProgress = NO;
    self.disappearingScrollView = nil;
    self.settledVisibilityPasses = 0;
    self.disappearanceGeneration += 1;
}

- (void)activate {
    if (self.retired) return;
    [self cancelDisappearance];
    self.active = YES;
    [self scheduleRefresh];
}

- (void)checkVisibilityAfterTransition {
    if (!self.active || !self.disappearancePending) {
        return;
    }
    UIView *root = self.hostView;
    UIScrollView *scrollView = DyyinPreviewPreviewScrollView(root);
    if (self.transitionInProgress || DyyinPreviewScrollIsMoving(scrollView) ||
        DyyinPreviewScrollIsMoving(self.disappearingScrollView)) {
        self.settledVisibilityPasses = 0;
        return;
    }
    CGRect frame = root.window ? [root convertRect:root.bounds toView:root.window] : CGRectNull;
    self.settledVisibilityPasses = CGRectEqualToRect(frame, self.lastVisibilityRect)
        ? self.settledVisibilityPasses + 1 : 1;
    self.lastVisibilityRect = frame;
    // 等待两个稳定布局周期，给取消的拖动或转场留出回调时间。
    if (self.settledVisibilityPasses < 2) {
        return;
    }
    if (DyyinPreviewPreviewIsMostlyVisible(self.controller, self.hostView)) {
        [self cancelDisappearance];
        [self scheduleRefresh];
    } else {
        [self deactivate];
    }
}

- (void)beginDisappearance {
    if (!self.active) {
        return;
    }
    if (!self.disappearancePending) {
        self.disappearancePending = YES;
        self.disappearanceGeneration += 1;
        self.settledVisibilityPasses = 0;
        self.lastVisibilityRect = CGRectNull;
    }
    self.disappearingScrollView = DyyinPreviewPreviewScrollView(self.hostView)
        ?: self.disappearingScrollView;
    if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
        return;
    }
    __weak DyyinPreviewPreviewStateV103 *weakSelf = self;
    if (!self.visibilityTimer) {
        self.visibilityTimer = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
            DyyinPreviewPreviewStateV103 *state = weakSelf;
            if (!state) {
                [timer invalidate];
                return;
            }
            [state checkVisibilityAfterTransition];
        }];
        [[NSRunLoop mainRunLoop] addTimer:self.visibilityTimer forMode:NSRunLoopCommonModes];
    }
    id<UIViewControllerTransitionCoordinator> coordinator = DyyinPreviewOwningController(self.controller).transitionCoordinator;
    if (coordinator.isAnimated && !self.transitionInProgress) {
        self.transitionInProgress = YES;
        NSUInteger generation = self.disappearanceGeneration;
        BOOL registered = [coordinator animateAlongsideTransition:nil
            completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                DyyinPreviewPreviewStateV103 *state = weakSelf;
                if (!state.active || state.disappearanceGeneration != generation) return;
                state.transitionInProgress = NO;
                if (context.isCancelled) {
                    [state cancelDisappearance];
                    [state scheduleRefresh];
                } else {
                    [state checkVisibilityAfterTransition];
                }
            }];
        if (!registered) self.transitionInProgress = NO;
    }
}

- (void)deactivate {
    self.active = NO;
    [self cancelDisappearance];
    [self stopTimer];
    [self clearContent];
}

- (void)resetViewerCount {
    [self.requestTimeoutTimer invalidate];
    self.requestTimeoutTimer = nil;
    [self.session invalidateRequest];
    [self.session bindRoomID:nil];
    self.roomAPI = nil;
}

- (void)clearContent {
    self.cardGuestChoice=nil; self.cardGuestChoiceRoomID=nil;
    self.overlaysCollapsed=NO;
    [self resetViewerCount];
    self.stableAt = 0;
    [self removeBadge];
    self.statusLabel = nil;
    self.layoutRetriesRemaining = 45;
}

- (void)scheduleRefresh {
    if (!self.active || self.retired || self.refreshScheduled) {
        return;
    }
    self.refreshScheduled = YES;
    __weak DyyinPreviewPreviewStateV103 *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinPreviewPreviewStateV103 *state = weakSelf;

        @try { if (state.active) [state refresh]; }
        @finally { state.refreshScheduled = NO; }
    });
}

- (void)startTimer {
    NSTimeInterval interval = 1;
    if (self.timer.isValid && fabs(self.timer.timeInterval - interval) < 0.01) {
        return;
    }
    [self stopTimer];
    __weak DyyinPreviewPreviewStateV103 *weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:interval repeats:YES block:^(NSTimer *timer) {
        DyyinPreviewPreviewStateV103 *state = weakSelf;
        if (!state) {
            [timer invalidate];
            return;
        }
        [state scheduleRefresh];
    }];
    self.timer.tolerance = 0.25;
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
}

- (void)pauseForApplicationState {
    [self stopTimer];
    [self.visibilityTimer invalidate];
    self.visibilityTimer = nil;
    self.transitionInProgress = NO;
    self.disappearanceGeneration += 1;
    [self.requestTimeoutTimer invalidate];
    self.requestTimeoutTimer = nil;
    [self.session invalidateRequest];
    self.roomAPI = nil;
    self.stableAt = 0;
    [self removeBadge];
}

- (void)resumeForApplicationState {
    if (self.active && !self.retired) {
        if (self.disappearancePending) [self beginDisappearance];
        [self scheduleRefresh];
    }
}

- (void)requestViewerCountForRoomID:(NSString *)roomID {
    if (!self.active || self.retired || self.session.requestInFlight || !roomID.length) return;
    NSNumber *roomNumber = DyyinPreviewOnlineCount(roomID);
    Class apiClass = NSClassFromString(@"HTSLiveRoomAPI");
    if (roomNumber.longLongValue <= 0 || !DyyinLiveRoomAPIAvailable(apiClass)) return;
    NSUInteger generation = [self.session beginRequestAt:CACurrentMediaTime()
                                               interval:DyyinLiveRefreshInterval(DyyinNumber(@"liveInfo.refresh"))];
    if (!generation) return;
    id<DyyinNativeRoomAPIV103> api = [(id<DyyinNativeRoomAPIV103>)[apiClass alloc] initWithRoomID:roomNumber];
    if (!api) {
        [self.session finishRequest:generation roomID:roomID count:nil start:0 at:CACurrentMediaTime()];
        return;
    }
    self.roomAPI = api;
    __weak DyyinPreviewPreviewStateV103 *weakSelf = self;
    self.requestTimeoutTimer = [NSTimer timerWithTimeInterval:6 repeats:NO block:^(__unused NSTimer *timer) {
        DyyinPreviewPreviewStateV103 *state = weakSelf;
        if ([state.session finishRequest:generation roomID:roomID count:nil start:0 at:CACurrentMediaTime()]) {
            state.roomAPI = nil;
            state.requestTimeoutTimer = nil;
            [state scheduleRefresh];
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.requestTimeoutTimer forMode:NSRunLoopCommonModes];
    DyyinRoomInfoCompletion completion = ^(id room, __unused id serverTime, id error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinPreviewPreviewStateV103 *state = weakSelf;
            if (!state.active || state.retired || ![DyyinPreviewMounts ownsMount:state] ||
                !state.session.requestInFlight || state.session.generation != generation ||
                ![state.session.roomID isEqualToString:roomID]) return;
            if (DyyinPreviewVerificationFailure(error) || DyyinPreviewVerificationFailure(room)) {
                [state.session suspendRequestsForVerificationAt:CACurrentMediaTime()];
                [state.requestTimeoutTimer invalidate]; state.requestTimeoutTimer=nil; state.roomAPI=nil;
                [state scheduleRefresh];
                return;
            }
            NSNumber *count = error ? nil : DyyinPreviewNetworkViewerCount(room, roomID);
            double now = NSDate.date.timeIntervalSince1970;
            double start = error ? 0 : DyyinPreviewNetworkRoomStart(room, roomID, now);
            if ([state.session finishRequest:generation roomID:roomID count:count start:start at:CACurrentMediaTime()]) {
                [state.requestTimeoutTimer invalidate];
                state.requestTimeoutTimer = nil;
                state.roomAPI = nil;
                [state scheduleRefresh];
            }
        });
    };
    [api fetchRoomInfoWithRoomID:roomNumber completion:completion];
}

- (void)retryInitialLayout {
    if (self.layoutRetryTimer || self.layoutRetriesRemaining == 0) {
        return;
    }
    __weak DyyinPreviewPreviewStateV103 *weakSelf = self;
    // 初始位置缺失时短暂重试，后续由正常布局回调更新。
    self.layoutRetryTimer = [NSTimer timerWithTimeInterval:1.0 / 30.0 repeats:YES block:^(NSTimer *timer) {
        DyyinPreviewPreviewStateV103 *state = weakSelf;
        if (!state) {
            [timer invalidate];
            return;
        }
        if (!state.active || !state.hostView.window ||
            [UIApplication sharedApplication].applicationState != UIApplicationStateActive ||
            state.layoutRetriesRemaining == 0) {
            [state stopLayoutRetry];
            return;
        }
        state.layoutRetriesRemaining -= 1;
        [state scheduleRefresh];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.layoutRetryTimer forMode:NSRunLoopCommonModes];
}

- (UIView *)ensureBadgeContainerInView:(UIView *)root {
    if (!self.badgeContainer) {
        self.badgeContainer = [DyyinPreviewPassThroughContainerV103 new];
        self.badgeContainer.backgroundColor = UIColor.clearColor;
        self.badgeContainer.userInteractionEnabled = YES;
        self.badgeContainer.hidden = YES;
        self.badgePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragBadges:)];
        self.badgePan.maximumNumberOfTouches = 1;
        self.badgePan.cancelsTouchesInView = YES;
        self.badgePan.delegate = self;
        [self.badgeContainer addGestureRecognizer:self.badgePan];
        self.badgeHold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(toggleBadgePin:)];
        self.badgeHold.minimumPressDuration = .38;
        self.badgeHold.allowableMovement = 10;
        self.badgeHold.cancelsTouchesInView = YES;
        self.badgeHold.delaysTouchesBegan = NO;
        self.badgeHold.delaysTouchesEnded = NO;
        self.badgeHold.delegate = self;
        [self updateBadgeInteraction];
    }

    UIView *arena=[self gestureArenaForRoot:root];
    if (self.badgeHold.view!=arena) {
        [self.badgeHold.view removeGestureRecognizer:self.badgeHold];
        [arena addGestureRecognizer:self.badgeHold];
    }
    [self prioritizeDrag:self.badgePan inRoot:root];
    return self.badgeContainer;
}
- (void)prioritizeDrag:(UIPanGestureRecognizer *)pan inRoot:(UIView *)root {
    for (UIView *parent=root;parent;parent=parent.superview)
        for (UIGestureRecognizer *gesture in parent.gestureRecognizers)
            if (gesture!=pan && [gesture isKindOfClass:UIPanGestureRecognizer.class] &&
                ((UIPanGestureRecognizer *)gesture).minimumNumberOfTouches==1)
                [gesture requireGestureRecognizerToFail:pan];
}
- (UIView *)gestureArenaForRoot:(UIView *)root {
    UIView *arena=root.superview && root.superview!=root.window ? root.superview : root;
    for (UIView *parent=root;parent && parent!=root.window;parent=parent.superview) {
        if ([parent isKindOfClass:UITableViewCell.class] || [parent isKindOfClass:UICollectionViewCell.class]) {
            arena=parent; break;
        }
        if ([parent isKindOfClass:UIScrollView.class]) break;
    }
    return arena;
}
- (void)ensureIdentityGestures {
    if (!self.identityChoiceControl) return;
    if (!self.identityPan) {
        self.identityPan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragIdentity:)];
        self.identityPan.maximumNumberOfTouches=1; self.identityPan.cancelsTouchesInView=YES; self.identityPan.delegate=self;
        self.identityHold=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(toggleIdentityPin:)];
        self.identityHold.minimumPressDuration=.38; self.identityHold.allowableMovement=10;
        self.identityHold.cancelsTouchesInView=YES; self.identityHold.delaysTouchesBegan=NO;
        self.identityHold.delaysTouchesEnded=NO; self.identityHold.delegate=self;
    }
    if (self.identityPan.view!=self.identityChoiceControl) [self.identityChoiceControl addGestureRecognizer:self.identityPan];
    UIView *arena=[self gestureArenaForRoot:self.hostView];
    if (self.identityHold.view!=arena) {
        [self.identityHold.view removeGestureRecognizer:self.identityHold]; [arena addGestureRecognizer:self.identityHold];
    }
    [self prioritizeDrag:self.identityPan inRoot:self.hostView];
    [self updateBadgeInteraction];
}

- (NSString *)badgePositionPrefix {
    UIView *root = self.hostView;
    UIInterfaceOrientation orientation = root.window.windowScene.interfaceOrientation;
    BOOL landscape = UIInterfaceOrientationIsLandscape(orientation);
    if (orientation == UIInterfaceOrientationUnknown) {
        CGRect bounds = root.window ? root.window.bounds : root.bounds;
        landscape = CGRectGetWidth(bounds) > CGRectGetHeight(bounds);
    }
    if (!CGRectIsNull(DyyinPreviewCompactBounds(root)))
        return landscape ? @"liveInfo.avatarLandscape" : @"liveInfo.avatarPortrait";
    return landscape ? @"liveInfo.cardLandscape" : @"liveInfo.cardPortrait";
}

- (CGRect)badgeAvailableRectForRoot:(UIView *)root {
    CGRect compact=DyyinPreviewCompactBounds(root);
    if (!CGRectIsNull(compact)) return CGRectInset(compact,2,2);
    return CGRectInset(UIEdgeInsetsInsetRect(root.bounds, root.safeAreaInsets), 12, 8);
}

- (BOOL)badgePinned {
    return [DyyinPreferences() boolForKey:[[self badgePositionPrefix] stringByAppendingString:@".pinned"]];
}
- (NSString *)identityPositionPrefix {
    return [[self badgePositionPrefix] stringByReplacingOccurrencesOfString:@"liveInfo." withString:@"liveTools.cardIdentity."];
}
- (BOOL)identityPinned {
    return [DyyinPreferences() boolForKey:[[self identityPositionPrefix] stringByAppendingString:@".pinned"]];
}

- (void)updateBadgeInteraction {
    BOOL pinned=[self badgePinned];
    if (pinned) self.badgeDragging=NO;
    self.badgePan.enabled=!pinned;

    self.badgeContainer.userInteractionEnabled=!pinned;
    self.badgeContainer.accessibilityLabel=pinned ? @"直播卡片信息，位置已固定" : @"直播卡片信息，可拖动调整位置";
    self.badgeContainer.accessibilityHint=pinned ? @"长按取消固定" : @"长按固定位置";
    BOOL identityPinned=[self identityPinned];
    if (identityPinned) self.identityDragging=NO;
    self.identityPan.enabled=!identityPinned;
    ((DyyinPreviewPassThroughContainerV103 *)self.identityChoiceControl).passesBackgroundTouches=identityPinned;
    self.identityChoiceControl.userInteractionEnabled=YES;
    self.identityChoiceControl.accessibilityHint=identityPinned ? @"身份入口已固定，长按取消固定" : @"选择进入身份；拖动调整位置，长按固定";
}

- (void)updateIdentityChoiceSelection:(BOOL)guest {
    for (UIButton *button in @[self.guestIdentityButton ?: (id)NSNull.null,
                               self.accountIdentityButton ?: (id)NSNull.null]) {
        if (![button isKindOfClass:UIButton.class]) continue;
        BOOL selected=(button==self.guestIdentityButton)==guest;
        UIColor *selectedColor=DyyinColorFromHex(DyyinString(@"liveTools.cardIdentity.selectedColor"),DyyinAccent());
        double opacity=DyyinNumber(@"liveTools.cardIdentity.backgroundOpacity");
        if (!isfinite(opacity) || opacity<0 || opacity>1) opacity=.92;
        button.backgroundColor=selected ? [selectedColor colorWithAlphaComponent:opacity] : UIColor.clearColor;
        [button setTitleColor:DyyinColorFromHex(DyyinString(selected ? @"liveTools.cardIdentity.selectedTextColor" : @"liveTools.cardIdentity.textColor"),selected ? UIColor.whiteColor : UIColor.labelColor) forState:UIControlStateNormal];
        button.tintColor=selected ? UIColor.whiteColor : DyyinAccent();
        button.accessibilityTraits=UIAccessibilityTraitButton|(selected ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)identityChoiceChanged:(UIButton *)button {
    NSString *roomID=self.session.roomID;
    BOOL guest=button==self.guestIdentityButton;
    if (guest) {
        NSString *problem=DyyinLiveGuestConfigurationProblem();
        if (problem.length) { DyyinToast(problem); [self updateIdentityChoiceSelection:DyyinLiveIdentityGuestForRoom(roomID)]; return; }
    }
    if (!DyyinLiveIdentitySetNextRoomGuest(roomID,guest)) return;
    self.cardGuestChoice=@(guest); self.cardGuestChoiceRoomID=roomID;
    [self updateIdentityChoiceSelection:guest];
    [UISelectionFeedbackGenerator.new selectionChanged];
    DyyinToast(guest ? @"已选游客身份，轻点卡片进入" : @"已选当前账号，轻点卡片进入");
}

- (BOOL)savePositionForContainer:(UIView *)container prefix:(NSString *)prefix {
    UIView *root=self.hostView;
    if (!root || container.superview!=root || !DyyinPreviewUsableRect(container.frame)) return NO;
    CGRect available=[self badgeAvailableRectForRoot:root];
    if (!DyyinPreviewUsableRect(available)) return NO;
    CGFloat widthRange=MAX(1,available.size.width-container.bounds.size.width);
    CGFloat heightRange=MAX(1,available.size.height-container.bounds.size.height);
    [DyyinPreferences() setDouble:DyyinLivePosition((container.frame.origin.x-available.origin.x)/widthRange)
                          forKey:[prefix stringByAppendingString:@".x"]];
    [DyyinPreferences() setDouble:DyyinLivePosition((container.frame.origin.y-available.origin.y)/heightRange)
                          forKey:[prefix stringByAppendingString:@".y"]];
    return YES;
}
- (BOOL)saveBadgePosition { return [self savePositionForContainer:self.badgeContainer prefix:self.badgePositionPrefix]; }
- (BOOL)identityGesture:(UIGestureRecognizer *)gesture { return gesture==self.identityPan || gesture==self.identityHold; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    BOOL identity=[self identityGesture:gesture];
    UIView *container=identity ? self.identityChoiceControl : self.badgeContainer;
    if (!self.active || self.retired || !self.hostView.window || container.superview!=self.hostView ||
        container.hidden || container.alpha<=.01) return NO;
    if (gesture==self.badgePan || gesture==self.identityPan) return identity ? !self.identityPinned : !self.badgePinned;
    if (gesture!=self.badgeHold && gesture!=self.identityHold) return NO;
    UIView *other=identity ? self.badgeContainer : self.identityChoiceControl;
    if (other.superview==self.hostView && !other.hidden && CGRectContainsPoint(other.bounds,[touch locationInView:other])) return NO;
    CGFloat dx=MAX(3,(44-CGRectGetWidth(container.bounds))/2);
    CGFloat dy=MAX(3,(44-CGRectGetHeight(container.bounds))/2);
    return CGRectContainsPoint(CGRectInset(container.bounds,-dx,-dy),[touch locationInView:container]);
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    BOOL identity=[self identityGesture:gesture];
    UIView *container=identity ? self.identityChoiceControl : self.badgeContainer;
    if (!self.active || self.retired || !container || container.hidden || !self.hostView.window) return NO;
    if (gesture==self.badgePan || gesture==self.identityPan) return identity ? !self.identityPinned : !self.badgePinned;
    UIScrollView *scroll=DyyinPreviewPreviewScrollView(self.hostView);
    return (gesture==self.badgeHold || gesture==self.identityHold) && !self.badgeDragging && !self.identityDragging && !scroll.dragging && !scroll.decelerating;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return (gesture==self.badgeHold || gesture==self.identityHold) && other!=self.badgePan && other!=self.identityPan && [other isKindOfClass:UIPanGestureRecognizer.class];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    if ((gesture!=self.badgeHold && gesture!=self.identityHold) || other==gesture || ![other isKindOfClass:UILongPressGestureRecognizer.class]) return NO;
    UILongPressGestureRecognizer *hold=(UILongPressGestureRecognizer *)other;
    return hold.numberOfTouchesRequired==1 && !hold.numberOfTapsRequired &&
        ![hold.delegate isKindOfClass:DyyinPreviewPreviewStateV103.class];
}
- (void)togglePreviewPin:(UILongPressGestureRecognizer *)gesture identity:(BOOL)identity {
    UIView *container=identity ? self.identityChoiceControl : self.badgeContainer;
    if (gesture!=(identity ? self.identityHold : self.badgeHold) || gesture.state!=UIGestureRecognizerStateBegan ||
        !self.active || self.retired || !container || container.hidden || !self.hostView.window) return;
    NSString *prefix=identity ? self.identityPositionPrefix : self.badgePositionPrefix;
    BOOL pinned=!(identity ? self.identityPinned : self.badgePinned);
    if (pinned && ![self savePositionForContainer:container prefix:prefix]) return;
    [DyyinPreferences() setBool:pinned forKey:[prefix stringByAppendingString:@".pinned"]];
    [self updateBadgeInteraction];
    [NSNotificationCenter.defaultCenter postNotificationName:DyyinPreferencesChangedNotification object:nil
                                                   userInfo:@{@"key":identity ? @"liveTools.cardIdentity.position" : @"liveInfo.cardPosition"}];
    DyyinShowToast(@"liveCardPosition",pinned ? @"位置已固定，再次长按可取消" : @"已取消固定，可拖动调整位置",NO,YES);
}
- (void)toggleBadgePin:(UILongPressGestureRecognizer *)gesture { [self togglePreviewPin:gesture identity:NO]; }
- (void)toggleIdentityPin:(UILongPressGestureRecognizer *)gesture { [self togglePreviewPin:gesture identity:YES]; }
- (void)dragPreview:(UIPanGestureRecognizer *)pan identity:(BOOL)identity {
    if (identity ? self.identityPinned : self.badgePinned) {
        if (identity) self.identityDragging=NO; else self.badgeDragging=NO;
        return;
    }
    UIView *root=self.hostView, *container=identity ? self.identityChoiceControl : self.badgeContainer;
    if (!self.active || self.retired || !root.window || !container || container.hidden || container.superview!=root) return;
    CGRect available=[self badgeAvailableRectForRoot:root];
    if (!DyyinPreviewUsableRect(available) || container.bounds.size.width<=0 || container.bounds.size.height<=0) return;
    if (pan.state==UIGestureRecognizerStateBegan) {
        if (identity) { self.identityDragging=YES; self.identityDragOrigin=container.frame.origin; self.identityDragBounds=root.bounds.size; }
        else { self.badgeDragging=YES; self.badgeDragOrigin=container.frame.origin; self.badgeDragBounds=root.bounds.size; }
        [root bringSubviewToFront:container];
    }
    if (!CGSizeEqualToSize(identity ? self.identityDragBounds : self.badgeDragBounds,root.bounds.size)) {
        self.identityDragging=NO; self.badgeDragging=NO; [self layoutBadgeInView:root]; return;
    }
    CGPoint origin=identity ? self.identityDragOrigin : self.badgeDragOrigin;
    CGPoint translation=[pan translationInView:root]; CGSize size=container.bounds.size;
    CGFloat x=MAX(CGRectGetMinX(available),MIN(origin.x+translation.x,CGRectGetMaxX(available)-size.width));
    CGFloat y=MAX(CGRectGetMinY(available),MIN(origin.y+translation.y,CGRectGetMaxY(available)-size.height));
    CGRect movedFrame=CGRectMake(round(x),round(y),size.width,size.height);
    UIView *other=identity ? self.badgeContainer : self.identityChoiceControl;
    if (other.superview==root && !other.hidden && DyyinPreviewUsableRect(other.frame) &&
        CGRectIntersectsRect(CGRectInset(other.frame,-3,-3),movedFrame)) {
        CGRect separated=DyyinPreviewSeparateFrame(movedFrame,other.frame,available);
        movedFrame=DyyinPreviewUsableRect(separated) ? separated : container.frame;
    }
    container.frame=movedFrame;
    if (pan.state==UIGestureRecognizerStateEnded) {
        [self savePositionForContainer:container prefix:identity ? self.identityPositionPrefix : self.badgePositionPrefix];
        if (identity) self.identityDragging=NO; else self.badgeDragging=NO;
        [self layoutBadgeInView:root];
    } else if (pan.state==UIGestureRecognizerStateCancelled || pan.state==UIGestureRecognizerStateFailed) {
        if (identity) self.identityDragging=NO; else self.badgeDragging=NO;
        [self layoutBadgeInView:root];
    }
}
- (void)dragBadges:(UIPanGestureRecognizer *)pan { [self dragPreview:pan identity:NO]; }
- (void)dragIdentity:(UIPanGestureRecognizer *)pan { [self dragPreview:pan identity:YES]; }
- (CGRect)frameForSize:(CGSize)size prefix:(NSString *)prefix available:(CGRect)available defaultY:(CGFloat)defaultY {
    id x=[DyyinPreferences() objectForKey:[prefix stringByAppendingString:@".x"]];
    id y=[DyyinPreferences() objectForKey:[prefix stringByAppendingString:@".y"]];
    BOOL saved=[x isKindOfClass:NSNumber.class] && [y isKindOfClass:NSNumber.class] && isfinite([x doubleValue]) && isfinite([y doubleValue]);
    return CGRectMake(round(available.origin.x+DyyinLivePreviewPositionOffset(available.size.width,size.width,saved,saved?[x doubleValue]:0,.5)),
        round(available.origin.y+DyyinLivePreviewPositionOffset(available.size.height,size.height,saved,saved?[y doubleValue]:0,defaultY)),ceil(size.width),ceil(size.height));
}

- (void)layoutBadgeInView:(UIView *)root {
    if (![DyyinPreviewMounts ownsMount:self]) { [self retirePreviewMount]; return; }
    if (self.badgeDragging || self.identityDragging) return;
    CGRect available=[self badgeAvailableRectForRoot:root];
    if (!DyyinPreviewUsableRect(available)) { [self hideBadges]; [self retryInitialLayout]; return; }
    DyyinLiveAppearance appearance=DyyinCurrentLiveAppearance();
    BOOL compact=!CGRectIsNull(DyyinPreviewCompactBounds(root));
    BOOL quickHide=DyyinBool(@"liveTools.cardIdentity.quickHide") && !compact;
    if (quickHide && !self.overlayToggle) {
        self.overlayToggle=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleCardOverlays:)];
        self.overlayToggle.numberOfTapsRequired=2; self.overlayToggle.numberOfTouchesRequired=2;
        self.overlayToggle.cancelsTouchesInView=NO;
    }
    self.overlayToggle.enabled=quickHide;
    if (quickHide && self.overlayToggle.view!=root) [root addGestureRecognizer:self.overlayToggle];
    if (!quickHide) self.overlaysCollapsed=NO;
    self.badge.compact=compact; self.durationBadge.compact=compact;
    if (compact) appearance.scale=.75;
    BOOL hasBadges=self.badge || self.durationBadge;
    DyyinLiveAppearanceLayout layout={0};
    if (hasBadges) layout=DyyinMeasureLiveCapsules(appearance,self.badge,self.durationBadge,available.size);
    BOOL showBadges=hasBadges && layout.fits;
    BOOL showIdentityChoice=DyyinBool(@"liveTools.cardIdentity") && self.session.roomID.length && available.size.width>=88 && available.size.height>=28;
    CGFloat choiceWidth=MIN(132,available.size.width);
    if (showIdentityChoice) {
        if (!self.identityChoiceControl) {
            UIView *choice=[[DyyinPreviewPassThroughContainerV103 alloc] initWithFrame:CGRectZero];
            choice.layer.cornerRadius=15; choice.layer.cornerCurve=kCACornerCurveContinuous;
            choice.layer.borderWidth=.5; choice.layer.borderColor=[UIColor.separatorColor colorWithAlphaComponent:.7].CGColor;
            choice.clipsToBounds=YES; choice.accessibilityLabel=@"直播卡片进入身份";
            choice.accessibilityHint=@"选择游客或账号后，轻点直播卡片进入该直播间";
            self.identityChoiceControl=choice;
            self.guestIdentityButton=[UIButton buttonWithType:UIButtonTypeSystem];
            self.accountIdentityButton=[UIButton buttonWithType:UIButtonTypeSystem];
            for (UIButton *button in @[self.guestIdentityButton,self.accountIdentityButton]) {
                button.titleLabel.font=[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
                button.layer.cornerRadius=12; button.layer.cornerCurve=kCACornerCurveContinuous;
                button.clipsToBounds=YES;
                [button addTarget:self action:@selector(identityChoiceChanged:) forControlEvents:UIControlEventTouchUpInside];
                [choice addSubview:button];
            }
            [self.guestIdentityButton setImage:nil forState:UIControlStateNormal];
            [self.accountIdentityButton setImage:nil forState:UIControlStateNormal];
            [self.guestIdentityButton setTitle:@"游客" forState:UIControlStateNormal];
            [self.accountIdentityButton setTitle:@"账号" forState:UIControlStateNormal];
            self.guestIdentityButton.accessibilityLabel=@"选择游客身份进入直播间";
            self.accountIdentityButton.accessibilityLabel=@"选择当前账号进入直播间";
        }
        [self ensureIdentityGestures];
        BOOL hasChoice=self.cardGuestChoice && [self.cardGuestChoiceRoomID isEqualToString:self.session.roomID];
        [self updateIdentityChoiceSelection:hasChoice ? self.cardGuestChoice.boolValue : DyyinLiveIdentityGuestForRoom(self.session.roomID)];
    } else {
        [self.identityChoiceControl removeFromSuperview]; self.identityChoiceControl=nil;
        self.guestIdentityButton=nil; self.accountIdentityButton=nil;
    }
    CGRect infoFrame=showBadges ? [self frameForSize:CGSizeMake(layout.size.width,layout.size.height) prefix:self.badgePositionPrefix available:available defaultY:.65] : CGRectZero;

    CGRect identityFrame=showIdentityChoice ? [self frameForSize:CGSizeMake(choiceWidth,28) prefix:self.identityPositionPrefix available:available defaultY:.76] : CGRectZero;
    if (showBadges && showIdentityChoice && CGRectIntersectsRect(CGRectInset(infoFrame,-3,-3),identityFrame)) {
        if (self.identityPinned && !self.badgePinned) infoFrame=DyyinPreviewSeparateFrame(infoFrame,identityFrame,available);
        else identityFrame=DyyinPreviewSeparateFrame(identityFrame,infoFrame,available);
        showBadges=DyyinPreviewUsableRect(infoFrame); showIdentityChoice=DyyinPreviewUsableRect(identityFrame);
    }
    UIView *container=showBadges ? [self ensureBadgeContainerInView:root] : self.badgeContainer;
    [UIView performWithoutAnimation:^{
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        if (showBadges) {
            container.frame=infoFrame; DyyinApplyLiveCapsuleLayout(layout,self.badge,self.durationBadge);
            UIView *previous=objc_getAssociatedObject(root,&DyyinPreviewMountedBadgeKey);
            if (previous && previous!=container) [previous removeFromSuperview];
            objc_setAssociatedObject(root,&DyyinPreviewMountedBadgeKey,container,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (container.superview!=root) [root addSubview:container];
            [root bringSubviewToFront:container];
        }
        container.hidden=!showBadges || self.overlaysCollapsed;
        if (showIdentityChoice) {
            self.identityChoiceControl.frame=identityFrame;
            double opacity=DyyinNumber(@"liveTools.cardIdentity.backgroundOpacity");
            if (!isfinite(opacity) || opacity<0 || opacity>1) opacity=.92;
            self.identityChoiceControl.backgroundColor=[DyyinColorFromHex(DyyinString(@"liveTools.cardIdentity.backgroundColor"),DyyinCardBackground()) colorWithAlphaComponent:opacity];
            self.identityChoiceControl.layer.borderColor=[UIColor.separatorColor colorWithAlphaComponent:opacity*.7].CGColor;
            // 1.1-58 游客/账号胶囊液态玻璃（照悬浮入口风格档位，原版恢复原背景）
            if (DyyinApplyLiveEntryGlass(self.identityChoiceControl,14)) {
                BOOL light=[DyyinLiveEntryGlassStyle() isEqualToString:@"light"];
                for (UIButton *b in @[self.guestIdentityButton,self.accountIdentityButton]) {
                    BOOL sel=(b.accessibilityTraits & UIAccessibilityTraitSelected)!=0;
                    if (!sel) [b setTitleColor:light ? UIColor.labelColor : UIColor.whiteColor forState:UIControlStateNormal];
                }
            }
            CGFloat segmentWidth=(choiceWidth-6)/2;
            self.guestIdentityButton.frame=CGRectMake(2,2,segmentWidth,24);
            self.accountIdentityButton.frame=CGRectMake(segmentWidth+4,2,segmentWidth,24);
            if (self.identityChoiceControl.superview!=root) [root addSubview:self.identityChoiceControl];
            [root bringSubviewToFront:self.identityChoiceControl];
        }
        self.identityChoiceControl.hidden=!showIdentityChoice || self.overlaysCollapsed;
        [self updateBadgeInteraction]; [CATransaction commit];
    }];
    [self stopLayoutRetry];
}

- (void)toggleCardOverlays:(UITapGestureRecognizer *)gesture {
    if (gesture.state!=UIGestureRecognizerStateRecognized || !self.active || self.retired ||
        !DyyinBool(@"liveTools.cardIdentity.quickHide") || ![DyyinPreviewMounts ownsMount:self]) return;
    self.overlaysCollapsed=!self.overlaysCollapsed;
    [self layoutBadgeInView:self.hostView];
    DyyinShowToast(@"liveCardVisibility",self.overlaysCollapsed ? @"已隐藏卡片插件信息，双指双击可恢复" : @"已显示卡片插件信息",NO,NO);
}

- (NSArray *)currentSources {
    UIView *root = self.hostView;
    NSMutableArray *sources = [NSMutableArray array];
    id hostOwner = DyyinPreviewIsCardView(root.superview) ? root.superview : root;
    [sources addObject:hostOwner];
    for (NSString *key in @[@"preStreamController", @"currentController", @"viewController"]) {
        id child = DyyinPreviewValueForKey(hostOwner, key);
        UIView *view = DyyinPreviewRootView(child);
        if (view && DyyinPreviewSourceVisibleInHost(child, root)) [self.sourceOwners addObject:child];
    }
    if (self.controller && DyyinPreviewSourceVisibleInHost(self.controller, root) &&
        [sources indexOfObjectIdenticalTo:self.controller] == NSNotFound) [sources addObject:self.controller];
    for (id owner in self.sourceOwners.allObjects) {
        if (DyyinPreviewCanonicalHost(DyyinPreviewRootView(owner)) != root) { [self.sourceOwners removeObject:owner]; continue; }
        if (DyyinPreviewSourceVisibleInHost(owner, root) && [sources indexOfObjectIdenticalTo:owner] == NSNotFound) [sources addObject:owner];
    }
    return sources;
}

- (void)refresh {
    if (!self.active || self.retired) return;
    if (![DyyinPreviewMounts ownsMount:self]) {
        id owner = self.controller;
        [self retirePreviewMount];
        if (DyyinPreviewRootView(owner).window) [DyyinPreviewStateForController(owner, YES) activate];
        return;
    }
    UIView *root = self.hostView;
    if (!root.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        [self pauseForApplicationState];
        return;
    }
    DyyinPreviewDisplayMode mode = DyyinPreviewCurrentDisplayMode();
    BOOL showCount = mode != DyyinPreviewDisplayModeDisabled, showDuration = DyyinBool(@"liveInfo.cardDuration");
    BOOL showIdentityChoice = DyyinBool(@"liveTools.cardIdentity");
    if (!showCount && !showDuration && !showIdentityChoice) { [self stopTimer]; [self clearContent]; return; }
    if (showCount || showDuration) [self startTimer]; else [self stopTimer];
    NSArray *sources = [self currentSources];
    if (!DyyinPreviewSourceVisibleInHost(self.controller, root)) self.controller = sources.firstObject;
    if (!DyyinPreviewPreviewIsMostlyVisible(self.controller, root)) {
        self.stableAt = 0;
        [self hideBadges];
        [self stopLayoutRetry];
        return;
    }
    for (id owner in sources) {
        if ([DyyinPreviewValueForKey(owner, @"roomEntered") boolValue] ||
            [DyyinPreviewValueForKey(owner, @"willEnterLiveRoom") boolValue] ||
            [DyyinPreviewValueForKey(DyyinPreviewValueForKey(owner, @"viewModel"), @"didEndedLive") boolValue]) {
            [self clearContent]; return;
        }
    }
    if (!DyyinPreviewNodeVisibleInHost(self.statusLabel, root)) self.statusLabel = DyyinPreviewFindStatusLabel(root, 0);
    NSString *roomID = nil;
    NSArray *rooms = DyyinPreviewRoomsForSources(sources, self.statusLabel, &roomID);
    if (!roomID.length) { [self hideBadges]; [self retryInitialLayout]; return; }
    if (![self.session.roomID isEqualToString:roomID]) {
        [self clearContent];
        [self.session bindRoomID:roomID];
    }
    double start = 0, now = NSDate.date.timeIntervalSince1970;
    if (showDuration && !self.session.roomStart) for (id room in rooms) {
        start = DyyinPreviewNetworkRoomStart(room, roomID, now);
        if (start) break;
    }
    [self.session observeModelCount:DyyinPreviewViewerCount(rooms) start:start];
    if (showCount || showDuration) [self requestViewerCountForRoomID:roomID];
    NSNumber *count = self.session.viewerCount;
    NSString *elapsed = showDuration ? DyyinLiveElapsedDigits(self.session.roomStart) : nil;
    if ((showCount || showDuration) && !DyyinLivePreviewDataReady(showCount, count != nil, showDuration, elapsed.length > 0)) {
        [self.badge removeFromSuperview]; self.badge=nil;
        [self.durationBadge removeFromSuperview]; self.durationBadge=nil;
        self.badgeContainer.hidden=YES;
        showCount=NO; showDuration=NO;
    }

    CGRect windowRect = [root convertRect:root.bounds toView:root.window];
    UIScrollView *scroll=DyyinPreviewPreviewScrollView(root);
    BOOL holding=self.badgeHold.numberOfTouches==1 && self.badgeHold.state!=UIGestureRecognizerStateFailed &&
        self.badgeHold.state!=UIGestureRecognizerStateCancelled;
    holding=holding || (self.identityHold.numberOfTouches==1 && self.identityHold.state!=UIGestureRecognizerStateFailed && self.identityHold.state!=UIGestureRecognizerStateCancelled);
    BOOL moving=scroll.dragging || scroll.decelerating || (scroll.tracking && !holding && !self.badgeDragging && !self.identityDragging) || DyyinPreviewPlacementAnimating(root);
    double clock = CACurrentMediaTime();
    if (!DyyinPreviewUsableRect(windowRect) || moving || !self.stableAt ||
        !CGRectEqualToRect(self.stableRect, windowRect) || !UIEdgeInsetsEqualToEdgeInsets(self.stableInsets, root.safeAreaInsets)) {
        self.stableRect = windowRect;
        self.stableInsets = root.safeAreaInsets;
        self.stableAt = clock;
        [self hideBadges];
        [self retryInitialLayout];
        return;
    }
    if (clock - self.stableAt < .25) { [self hideBadges]; [self retryInitialLayout]; return; }
    if (showCount && count) {
        if (!self.badge) { self.badge = [[DyyinLiveCapsuleV103 alloc] initWithFrame:CGRectZero]; self.badge.hidden = YES; }
        [self ensureBadgeContainerInView:root];
        if (self.badge.superview != self.badgeContainer) [self.badgeContainer addSubview:self.badge];
        BOOL compact=!CGRectIsNull(DyyinPreviewCompactBounds(root));
        NSString *text = mode == DyyinPreviewDisplayModePrecise && !compact ? [DyyinPreviewFormatterV103 preciseViewerCount:count.longLongValue] : [DyyinPreviewFormatterV103 formatViewerCount:count.longLongValue];
        [self.badge setViewerCountString:text];
    } else { [self.badge removeFromSuperview]; self.badge = nil; }
    if (showDuration && elapsed.length) {
        if (!self.durationBadge) { self.durationBadge = [[DyyinLiveCapsuleV103 alloc] initWithFrame:CGRectZero]; self.durationBadge.hidden = YES; }
        [self ensureBadgeContainerInView:root];
        if (self.durationBadge.superview != self.badgeContainer) [self.badgeContainer addSubview:self.durationBadge];
        [self.durationBadge setElapsedString:elapsed];
    } else { [self.durationBadge removeFromSuperview]; self.durationBadge = nil; }
    [self layoutBadgeInView:root];
}

@end

static DyyinPreviewPreviewStateV103 *DyyinPreviewStateForController(id controller, BOOL create) {
    UIView *view = DyyinPreviewRootView(controller);
    if (!view) return nil;
    if (!DyyinPreviewMounts) DyyinPreviewMounts = [DyyinPreviewMountRegistryV103 new];
    DyyinPreviewPreviewStateV103 *state = (id)[DyyinPreviewMounts mountForNode:view];
    if (!state && create) {
        state = [[DyyinPreviewPreviewStateV103 alloc] initWithController:controller host:(UIView *)DyyinPreviewCanonicalHost(view)];
        [DyyinPreviewMounts attachMount:state];
    }
    if (state) {
        [state.sourceOwners addObject:controller];
        if (!state.controller || [controller isKindOfClass:UIViewController.class]) state.controller = controller;
    }
    return state;
}

void DyyinPrepareLiveCardIdentity(NSString *roomID) {
    if (!NSThread.isMainThread || !roomID.length || !DyyinBool(@"liveTools.cardIdentity")) return;
    for (DyyinPreviewPreviewStateV103 *state in DyyinPreviewMounts.allMounts) {
        if (state.retired || !state.hostView.window || !state.cardGuestChoice ||
            ![state.cardGuestChoiceRoomID isEqualToString:roomID] ||
            ![state.session.roomID isEqualToString:roomID] ||
            !DyyinPreviewPreviewIsMostlyVisible(state.controller,state.hostView)) continue;

        DyyinLiveIdentitySetNextRoomGuest(roomID,state.cardGuestChoice.boolValue);
        break;
    }
}
static void DyyinPreviewStatusLabelDidChange(UIView *label) {
    UIViewController *controller = DyyinPreviewPreviewControllerForView(label);
    DyyinPreviewPreviewStateV103 *state = DyyinPreviewStateForController(controller, YES);
    state.statusLabel = label;
    [state scheduleRefresh];
}

void DyyinResetLivePreviewPosition(void) {
    for (NSString *group in @[@"liveInfo",@"liveTools.cardIdentity"])
        for (NSString *prefix in @[@"cardPortrait",@"cardLandscape",@"avatarPortrait",@"avatarLandscape"])
            for (NSString *axis in @[@"x", @"y", @"pinned"])
                [DyyinPreferences() removeObjectForKey:[NSString stringWithFormat:@"%@.%@.%@",group,prefix,axis]];
    [NSNotificationCenter.defaultCenter postNotificationName:DyyinPreferencesChangedNotification
                                                        object:nil
                                                      userInfo:@{@"key": @"liveInfo.cardPosition"}];
}

static void DyyinPreviewActivatePreview(id controller) {
    DyyinPreviewPreviewStateV103 *state = DyyinPreviewStateForController(controller, YES);
    [state activate];
}

static void DyyinPreviewActivateCard(UIView *view) {
    DyyinPreviewPreviewStateV103 *existing = DyyinPreviewStateForController(view, NO);
    if (!view.window) {
        if (!existing.hostView.window) [existing deactivate];
        return;
    }
    BOOL showIdentityChoice=DyyinBool(@"liveTools.cardIdentity");
    if (DyyinPreviewCurrentDisplayMode() == DyyinPreviewDisplayModeDisabled && !DyyinBool(@"liveInfo.cardDuration") && !showIdentityChoice) {
        [existing deactivate]; return;
    }
    DyyinPreviewActivatePreview(view);
}

static NSMutableSet *DyyinPreviewInstalled;
static void DyyinPreviewHook(NSString *className, NSString *method, char argument, NSInteger mode) {
    Class cls = NSClassFromString(className); SEL selector = NSSelectorFromString(method);
    NSString *key = [className stringByAppendingFormat:@".%@",method]; Method m = class_getInstanceMethod(cls,selector);
    if (!m || [DyyinPreviewInstalled containsObject:key]) return;
    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
    if (sig.methodReturnType[0] != 'v' || sig.numberOfArguments != (argument ? 3u : 2u)) return;
    if (argument && [sig getArgumentTypeAtIndex:2][0] != argument) return;
    __block IMP original = NULL;
    void (^perform)(id,id,BOOL) = ^(id owner,id object,BOOL flag) {
        BOOL label = [className isEqual:@"AWELiveFeedStatusLabel"];
        if (NSThread.isMainThread && !label && mode == 4) {
            DyyinPreviewPreviewStateV103 *state = DyyinPreviewStateForController(owner, NO);
            if (DyyinPreviewSourceVisibleInHost(owner, state.hostView)) [state deactivate];
        }
        if (argument == '@') ((void (*)(id,SEL,id))original)(owner,selector,object);
        else if (argument == 'B') ((void (*)(id,SEL,BOOL))original)(owner,selector,flag);
        else ((void (*)(id,SEL))original)(owner,selector);
        if (!NSThread.isMainThread) return;
        if (!label && mode == 3) {
            DyyinPreviewPreviewStateV103 *state = DyyinPreviewStateForController(owner, NO);
            if (state && DyyinPreviewSourceVisibleInHost(owner, state.hostView)) {
                NSString *boundRoomID = nil;
                DyyinPreviewRoomsForSources([state currentSources], state.statusLabel, &boundRoomID);

                if (boundRoomID.length && ![boundRoomID isEqualToString:state.session.roomID]) [state clearContent];
                else if (!boundRoomID.length) [state hideBadges];
            }
        }
        if (label) DyyinPreviewStatusLabelDidChange(owner);
        else if ([owner isKindOfClass:UIView.class]) { if (mode != 4) DyyinPreviewActivateCard(owner); }
        else if (mode == 1 || mode == 3) DyyinPreviewActivatePreview(owner);
        else if (mode == 2) [DyyinPreviewStateForController(owner,NO) beginDisappearance];
        else if (mode != 4) [DyyinPreviewStateForController(owner,NO) scheduleRefresh];
    };
    IMP replacement;
    if (argument == '@') replacement = imp_implementationWithBlock(^(id owner,id object) { perform(owner,object,NO); });
    else if (argument == 'B') replacement = imp_implementationWithBlock(^(id owner,BOOL flag) { perform(owner,nil,flag); });
    else replacement = imp_implementationWithBlock(^(id owner) { perform(owner,nil,NO); });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinPreviewInstalled addObject:key]; else imp_removeBlock(replacement);
}
static BOOL DyyinPreviewViewClass(Class cls) {
    for (Class cursor=cls;cursor;cursor=class_getSuperclass(cursor)) if (cursor==UIView.class) return YES;
    return NO;
}
static dispatch_queue_t DyyinPreviewInstallQueue;
static NSMutableArray<dispatch_block_t> *DyyinPreviewInstallTasks;
static NSUInteger DyyinPreviewInstallIndex;
static BOOL DyyinPreviewInstalling,DyyinPreviewInstallAgain;
static void DyyinPreviewStartInstallPass(void);
static void DyyinPreviewEnqueueHook(NSString *className,NSString *method,char argument,NSInteger mode) {
    [DyyinPreviewInstallTasks addObject:^{ DyyinPreviewHook(className,method,argument,mode); }];
}
static NSArray<NSString *> *DyyinPreviewCardClassNames(void) {
    return @[
        @"AWEAwemeLiveTableViewCell", @"AWEAwemeLiveCollectionViewCell", @"AWEFeedLiveStreamTableViewCell",
        @"AWELivePreviewStreamCardView", @"AWELivePreviewStreamOptCardView", @"AWELivePreCardView",
        @"AWENearbyC2FeedLiveCardContainerView", @"AWENearbyCardLiveCell", @"AWEUserLiveCollectionViewCell",
        @"AWEProfileMixLiveListCell", @"AWEPostWorkCustomLiveStreamCollectionViewCell",
        @"AWELiveAcqCastSearchLiveStreamCell", @"AWELiveAcqCastLiveStreamCell",
        @"AWEFeedLiveTabHistoryCollectionViewCell", @"AWESkylightLiveCell", @"AWEIMShareLiveCardView",
        @"IESECMallLiveCardView", @"AWEAdChanllengeLiveCardCell", @"AWEPadPolymericChannelBannerLiveCellView",
        @"AWETheaterBannerLiveContentCell", @"IESLiveNewFinishAudienceRecommendCell"
    ];
}
static void DyyinPreviewBuildInstallPlan(void) {
    if (!DyyinPreviewInstalled) DyyinPreviewInstalled = [NSMutableSet set];
    NSString *name = @"AWELiveNewPreStreamViewController";
    for (NSString *method in @[@"configureWithModel:",@"setModel:",@"setViewModel:"]) DyyinPreviewEnqueueHook(name,method,'@',3);
    for (NSString *method in @[@"setRoomEntered:",@"setWillEnterLiveRoom:"]) DyyinPreviewEnqueueHook(name,method,'B',0);
    for (NSString *method in @[@"prepareForDisplay"]) DyyinPreviewEnqueueHook(name,method,0,1);
    for (NSString *method in @[@"pageWillAppear:",@"pageDidAppear:",@"viewWillAppear:",@"viewDidAppear:"]) DyyinPreviewEnqueueHook(name,method,'B',1);
    for (NSString *method in @[@"pageWillDisappear:",@"pageDidDisappear:",@"viewWillDisappear:",@"viewDidDisappear:"]) DyyinPreviewEnqueueHook(name,method,'B',2);
    DyyinPreviewEnqueueHook(name,@"didEndDisplaying",0,2); DyyinPreviewEnqueueHook(name,@"viewDidLayoutSubviews",0,0);
    for (NSString *method in @[@"prepareForReuse",@"reset"]) DyyinPreviewEnqueueHook(name,method,0,4);
    DyyinPreviewEnqueueHook(@"AWELiveFeedStatusLabel",@"setViewModel:",'@',0);
    for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow",@"didMoveToSuperview"]) DyyinPreviewEnqueueHook(@"AWELiveFeedStatusLabel",method,0,0);
    NSArray<NSString *> *cardNames=DyyinPreviewCardClassNames();
    NSMutableArray<Class> *cardClasses = [NSMutableArray array];
    for (NSString *cardName in cardNames) {
        Class cls = NSClassFromString(cardName);
        if (cls && DyyinPreviewViewClass(cls)) [cardClasses addObject:cls];
    }
    dispatch_async(dispatch_get_main_queue(), ^{ DyyinPreviewCardClasses=[cardClasses copy]; });
    for (NSString *cardName in cardNames) {
        Class cls = NSClassFromString(cardName);
        if (!cls || !DyyinPreviewViewClass(cls)) continue;
        for (NSString *method in @[@"layoutSubviews", @"didMoveToWindow", @"didMoveToSuperview"])
            DyyinPreviewEnqueueHook(cardName, method, 0, 0);
        for (NSString *method in @[@"setModel:", @"setViewModel:", @"setRoomModel:", @"setAwemeModel:", @"setCellModel:", @"configureWithModel:", @"updateWithModel:", @"updateWithViewModel:"])
            DyyinPreviewEnqueueHook(cardName, method, '@', 3);
        DyyinPreviewEnqueueHook(cardName, @"prepareForReuse", 0, 4);
    }

}

static void DyyinPreviewInstallNext(void) {
    @autoreleasepool {
        if (DyyinPreviewInstallIndex>=DyyinPreviewInstallTasks.count) {
            DyyinPreviewInstallTasks=nil; DyyinPreviewInstalling=NO;
            if (DyyinPreviewInstallAgain) { DyyinPreviewInstallAgain=NO; DyyinPreviewStartInstallPass(); }
            return;
        }
        DyyinPreviewInstallTasks[DyyinPreviewInstallIndex++]();
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_MSEC),DyyinPreviewInstallQueue,^{ DyyinPreviewInstallNext(); });
}
static void DyyinPreviewStartInstallPass(void) {
    if (DyyinPreviewInstalling) { DyyinPreviewInstallAgain=YES; return; }
    DyyinPreviewInstalling=YES; DyyinPreviewInstallIndex=0; DyyinPreviewInstallTasks=[NSMutableArray new];
    DyyinPreviewBuildInstallPlan(); DyyinPreviewInstallNext();
}
void DyyinInstallPreviewHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DyyinPreviewInstallQueue=dispatch_queue_create("com.dyyin.preview-install",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([name isEqual:@"AWELiveNewPreStreamViewController"] || [name isEqual:@"AWELiveFeedStatusLabel"] ||
                    [DyyinPreviewCardClassNames() containsObject:name]) { DyyinInstallPreviewHooks(); break; }
            }
        }];
    });
    dispatch_async(DyyinPreviewInstallQueue,^{ DyyinPreviewStartInstallPass(); });
}
