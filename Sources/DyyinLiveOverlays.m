// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveOverlays.h"
#import "DyyinLiveOverlayPolicy.h"
#import "DyyinLiveTools.h"
#import "DyyinLiveEntries.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

NSNotificationName const DyyinLiveOverlaysVisibilityDidChangeNotification = @"DyyinLiveOverlaysVisibilityDidChange";
CGRect DyyinLiveOverlayAvoidOverlap(UIView *entry, CGRect proposed) {
    UIView *parent=entry.superview; if (!parent) return CGRectZero;
    CGRect safe=CGRectInset(UIEdgeInsetsInsetRect(parent.bounds,parent.safeAreaInsets),10,10);
    DyyinOverlayRect occupied[16]; unsigned count=0;
    for (UIView *other in parent.subviews) {
        if (other==entry || other.hidden || other.alpha<.01 || CGRectIsEmpty(other.frame)) continue;
        if (![other isKindOfClass:NSClassFromString(@"DyyinLiveFloatingButtonV103")] &&
            ![other isKindOfClass:NSClassFromString(@"DyyinLuckyCardV103")]) continue;
        if (count==16) return CGRectZero;
        CGRect f=DyyinLiveEntryRestingFrame(other); occupied[count++]=(DyyinOverlayRect){f.origin.x,f.origin.y,f.size.width,f.size.height};
    }
    DyyinOverlayRect preferred={proposed.origin.x,proposed.origin.y,proposed.size.width,proposed.size.height};
    DyyinOverlayRect available={safe.origin.x,safe.origin.y,safe.size.width,safe.size.height};
    DyyinOverlayRect result=DyyinBool(@"liveEntries.snapToEdge") ? DyyinOverlayAvoidAtEdges(preferred,available,occupied,count) :
        DyyinOverlayAvoid(preferred,available,occupied,count);
    return CGRectMake(result.x,result.y,result.width,result.height);
}
static char DyyinOverlaySessionKey;

static NSMapTable<UIViewController *,UIViewController *> *DyyinAssistantPanelHosts;
void DyyinLiveAssistantPanelRegister(UIViewController *panel, UIViewController *host) {
    if (!NSThread.isMainThread || !panel || !host || panel==host) return;
    if (!DyyinAssistantPanelHosts) DyyinAssistantPanelHosts=[NSMapTable weakToWeakObjectsMapTable];
    [DyyinAssistantPanelHosts setObject:host forKey:panel];
}
BOOL DyyinLiveAssistantPanelMatches(UIViewController *panel, UIViewController *host) {
    return NSThread.isMainThread && host && panel && [DyyinAssistantPanelHosts objectForKey:panel]==host;
}
BOOL DyyinLiveAssistantPanelIsPresented(UIViewController *host) {
    if (!NSThread.isMainThread || !host) return NO;
    for (UIViewController *panel in DyyinAssistantPanelHosts.keyEnumerator) {
        UIWindow *window=panel.viewIfLoaded.window;
        if ([DyyinAssistantPanelHosts objectForKey:panel]==host && window && !window.hidden) return YES;
    }
    NSUInteger ancestors=0;
    for (UIViewController *vc=host;vc && ancestors++<64;vc=vc.parentViewController) {
        NSUInteger depth=0;
        for (UIViewController *modal=vc.presentedViewController;modal && depth++<32;modal=modal.presentedViewController)
            if (DyyinLiveAssistantPanelMatches(modal,host)) return YES;
    }
    return NO;
}
BOOL DyyinLiveAssistantPresentationBlocksAutomation(UIViewController *host) {
    if (!NSThread.isMainThread || !host) return YES;
    NSUInteger ancestors=0;
    for (UIViewController *vc=host;vc;vc=vc.parentViewController) {
        if (++ancestors>64) return YES;
        NSUInteger depth=0;
        for (UIViewController *modal=vc.presentedViewController;modal;modal=modal.presentedViewController) {
            if (++depth>32 || !DyyinLiveAssistantPanelMatches(modal,host)) return YES;
        }
    }
    return NO;
}

CGRect DyyinLiveOverlayDefaultFrame(DyyinLiveOverlayRole role, UIView *parent, CGSize size) {
    if (!parent) return CGRectZero;
    CGRect safe = UIEdgeInsetsInsetRect(parent.bounds, parent.safeAreaInsets);
    DyyinOverlayRect f = DyyinOverlayFrame((int)role,
        (DyyinOverlayRect){safe.origin.x, safe.origin.y, safe.size.width, safe.size.height}, size.width, size.height);
    return CGRectMake(f.x, f.y, f.width, f.height);
}

@interface DyyinOverlayDoubleTapV103 : UIGestureRecognizer {
    DyyinOverlayTouchState _touchState;
    NSUInteger _timeoutGeneration;
}
@property(nonatomic,strong) NSMapTable<UITouch *, NSValue *> *origins;
@end
@implementation DyyinOverlayDoubleTapV103
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super initWithTarget:target action:action])) {
        _origins = [NSMapTable strongToStrongObjectsMapTable];
        self.cancelsTouchesInView = NO;
        self.delaysTouchesBegan = NO; self.delaysTouchesEnded = NO;
    }
    return self;
}
- (void)reset {
    [super reset]; _touchState = (DyyinOverlayTouchState){0};
    [self.origins removeAllObjects]; ++_timeoutGeneration;
}
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)step:(DyyinOverlayTouchEvent)event travel:(double)travel {
    DyyinOverlayTouchStep(&_touchState, event, (unsigned)self.origins.count, CACurrentMediaTime(), travel);
    if (_touchState.failed) { ++_timeoutGeneration; self.state = UIGestureRecognizerStateFailed; }
    else if (_touchState.recognized) { ++_timeoutGeneration; self.state = UIGestureRecognizerStateRecognized; }
}
- (void)armTimeout:(NSTimeInterval)delay {
    NSUInteger ticket = ++_timeoutGeneration; __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DyyinOverlayDoubleTapV103 *gesture = weakSelf;
        if (gesture && gesture->_timeoutGeneration == ticket) [gesture step:DyyinOverlayTouchTimeout travel:0];
    });
}
- (double)travel:(NSSet<UITouch *> *)touches {
    double distance = 0;
    for (UITouch *touch in touches) {
        NSValue *origin = [self.origins objectForKey:touch]; if (!origin) continue;
        CGPoint p = [touch locationInView:self.view], q = origin.CGPointValue;
        distance = fmax(distance, hypot(p.x - q.x, p.y - q.y));
    }
    return distance;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    BOOL first = self.origins.count == 0;
    for (UITouch *touch in touches) [self.origins setObject:[NSValue valueWithCGPoint:[touch locationInView:self.view]] forKey:touch];
    [self step:DyyinOverlayTouchDown travel:0];
    if (first && !_touchState.failed) [self armTimeout:.305];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self step:DyyinOverlayTouchMove travel:[self travel:touches]];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    double travel = [self travel:touches];
    for (UITouch *touch in touches) [self.origins removeObjectForKey:touch];
    [self step:DyyinOverlayTouchUp travel:travel];
    if (!_touchState.failed && !_touchState.recognized && !self.origins.count) [self armTimeout:.355];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self step:DyyinOverlayTouchCancel travel:0];
}
@end

@interface DyyinOverlaySessionV103 : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,weak) UIView *root;
@property(nonatomic,copy) NSString *roomID;
@property(nonatomic,strong) DyyinOverlayDoubleTapV103 *gesture;
@property(nonatomic) BOOL hidden;
@property(nonatomic) CGRect bounds;
@property(nonatomic) UIEdgeInsets insets;
- (void)toggle:(UIGestureRecognizer *)gesture;
@end

static BOOL DyyinOverlayEditing(UIView *view) {
    if (!view || view.hidden || view.alpha < .01) return NO;
    if (view.isFirstResponder && ([view conformsToProtocol:@protocol(UITextInput)] ||
        [view isKindOfClass:UITextField.class] || [view isKindOfClass:UITextView.class])) return YES;
    for (UIView *child in view.subviews) if (DyyinOverlayEditing(child)) return YES;
    return NO;
}
static BOOL DyyinOverlayModal(UIViewController *host) {
    for (UIViewController *controller = host; controller; controller = controller.parentViewController)
        if (controller.presentedViewController && !controller.presentedViewController.isBeingDismissed) return YES;
    return NO;
}
BOOL DyyinLiveOverlayTouchAllowed(UIViewController *host, UITouch *touch) {
    UIView *root = host.viewIfLoaded;
    BOOL control = NO;
    if (touch) {
        if (touch.type != UITouchTypeDirect || (touch.view != root && ![touch.view isDescendantOfView:root])) return NO;
        for (UIView *view = touch.view; view; view = view.superview) {
            NSString *name = NSStringFromClass(view.class).lowercaseString;
            if ([view isKindOfClass:UIControl.class] || [view conformsToProtocol:@protocol(UITextInput)] ||
                [name containsString:@"flex"] || [name containsString:@"popup"] || [name containsString:@"alert"] ||
                [name containsString:@"keyboard"] || [name containsString:@"sheet"]) { control = YES; break; }
            if (view == root) break;
        }
    }
    BOOL current = root.window && !host.isBeingDismissed && !host.isMovingFromParentViewController;
    return DyyinOverlayTouchAllowed(current, UIApplication.sharedApplication.applicationState == UIApplicationStateActive,
        DyyinOverlayModal(host), DyyinOverlayEditing(root), control);
}
@implementation DyyinOverlaySessionV103
- (void)toggle:(UIGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateRecognized ||
        !DyyinLiveToolsOwnerIsCurrent(self.host, self.roomID) || !DyyinLiveOverlayTouchAllowed(self.host, nil)) return;
    self.hidden = !self.hidden;
    [NSNotificationCenter.defaultCenter postNotificationName:DyyinLiveOverlaysVisibilityDidChangeNotification object:self.root];
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    return DyyinLiveToolsOwnerIsCurrent(self.host, self.roomID) && DyyinLiveOverlayTouchAllowed(self.host, nil);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    BOOL allowed = DyyinLiveToolsOwnerIsCurrent(self.host, self.roomID) && DyyinLiveOverlayTouchAllowed(self.host, touch);
    if (!allowed) gesture.state = UIGestureRecognizerStateFailed;
    return allowed;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }
@end

BOOL DyyinLiveOverlaysHidden(id hostOrParent) {
    UIView *view = [hostOrParent isKindOfClass:UIViewController.class] ? [hostOrParent viewIfLoaded] :
        ([hostOrParent isKindOfClass:UIView.class] ? hostOrParent : nil);
    for (; view; view = view.superview) {
        DyyinOverlaySessionV103 *session = objc_getAssociatedObject(view, &DyyinOverlaySessionKey);
        if (session) return session.hidden;
    }
    return NO;
}
void DyyinLiveOverlaysRefresh(UIViewController *host, NSString *roomID) {
    UIView *root = host.viewIfLoaded; if (!root || !roomID.length) return;
    DyyinOverlaySessionV103 *session = objc_getAssociatedObject(host, &DyyinOverlaySessionKey);
    if (session && (![session.roomID isEqualToString:roomID] || session.root != root)) {
        DyyinLiveOverlaysDeactivate(host); session = nil;
    }
    BOOL changed = !session;
    if (!session) {
        session = [DyyinOverlaySessionV103 new]; session.host = host; session.root = root; session.roomID = roomID;
        session.gesture = [[DyyinOverlayDoubleTapV103 alloc] initWithTarget:session action:@selector(toggle:)];
        session.gesture.delegate = session;
        session.gesture.accessibilityLabel = @"双指双击显隐浮窗";
        [root addGestureRecognizer:session.gesture];
        objc_setAssociatedObject(host, &DyyinOverlaySessionKey, session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(root, &DyyinOverlaySessionKey, session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (changed || !CGRectEqualToRect(session.bounds, root.bounds) || !UIEdgeInsetsEqualToEdgeInsets(session.insets, root.safeAreaInsets)) {
        session.bounds = root.bounds; session.insets = root.safeAreaInsets;
        [NSNotificationCenter.defaultCenter postNotificationName:DyyinLiveOverlaysVisibilityDidChangeNotification object:root];
    }
    DyyinLiveEntriesRefresh(host,roomID);
}
void DyyinLiveOverlaysDeactivate(UIViewController *host) {
    DyyinLiveEntriesDeactivate(host);
    DyyinOverlaySessionV103 *session = objc_getAssociatedObject(host, &DyyinOverlaySessionKey);

    session.hidden = YES;
    [session.gesture.view removeGestureRecognizer:session.gesture]; session.gesture = nil;
    objc_setAssociatedObject(host, &DyyinOverlaySessionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (session.root) [NSNotificationCenter.defaultCenter postNotificationName:DyyinLiveOverlaysVisibilityDidChangeNotification object:session.root];
}
