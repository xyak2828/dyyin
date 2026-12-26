// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinQuickSettings.h"
#import "DyyinCore.h"
#import "DyyinAccountSwitch.h"
#import <QuartzCore/QuartzCore.h>

NSString *const DyyinQuickSettingsLongPressKey = @"quickSettings.longPressMe";
NSString *const DyyinQuickSettingsThreeFingerKey = @"quickSettings.threeFingerDoubleTap";
static char DyyinQuickTapKey, DyyinQuickTapTargetKey;
static char DyyinQuickPressKey, DyyinQuickPressTargetKey;
static NSHashTable<UIView *> *DyyinQuickBars;

NSDictionary<NSString *, NSNumber *> *DyyinQuickSettingsDefaultValues(void) {
    return @{DyyinQuickSettingsLongPressKey: @YES, DyyinQuickSettingsThreeFingerKey: @YES};
}
static BOOL DyyinQuickEnabled(NSString *key) {
    id value = [DyyinPreferences() objectForKey:key];
    return [value isKindOfClass:NSNumber.class] ? [value boolValue] : YES;
}
static BOOL DyyinQuickWindowEligible(UIWindow *window) {
    return window && !DyyinQuickCardIsOpen(window) && window.rootViewController && !window.hidden && window.alpha >= .01 &&
        window.windowLevel >= UIWindowLevelNormal && window.windowLevel < UIWindowLevelAlert &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        (!window.windowScene || window.windowScene.activationState == UISceneActivationStateForegroundActive);
}
static UIViewController *DyyinQuickFront(UIViewController *controller) {

    for (NSUInteger i = 0; controller && i < 32; i++) {
        UIViewController *next = controller.presentedViewController;
        if (!next && [controller isKindOfClass:UINavigationController.class]) next = ((UINavigationController *)controller).visibleViewController;
        if (!next && [controller isKindOfClass:UITabBarController.class]) next = ((UITabBarController *)controller).selectedViewController;
        if (!next || next == controller) break;
        controller = next;
    }
    return controller;
}
void DyyinPresentQuickSettings(UIViewController *source) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinPresentQuickSettings(source); }); return;
    }
    UIWindow *window = source ? source.viewIfLoaded.window : DyyinActiveWindow();
    if (!DyyinQuickWindowEligible(window)) return;
    UIViewController *top = DyyinQuickFront(window.rootViewController);
    if (!top || top.isBeingPresented || top.isBeingDismissed || top.transitionCoordinator ||
        [top isKindOfClass:UIAlertController.class] || DyyinQuickOwnsController(top)) return;
    DyyinOpenQuickCard(window,top,nil);
}

#pragma mark - Unified dyyin settings page
UIViewController *DyyinQuickSettingsPreferencesController(void) {
    return DyyinSettingsPageController(@"quickSettings.preferences");
}

#pragma mark - Gesture ownership
static BOOL DyyinQuickMineButton(UIView *button, UIView *bar) {
    Class cls = NSClassFromString(@"AWENormalModeTabBarGeneralButton");
    if (!cls || ![button isKindOfClass:cls] || ![button isDescendantOfView:bar]) return NO;
    NSString *label = [button.accessibilityLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [@[@"我", @"Me", @"Profile"] containsObject:label ?: @""];
}
static BOOL DyyinQuickVisible(UIView *view) {
    if (!view || !DyyinQuickWindowEligible(view.window)) return NO;
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview)
        if (ancestor.hidden || ancestor.alpha < .01 || !ancestor.userInteractionEnabled) return NO;
    return YES;
}

@interface DyyinQuickThreeFingerTapV103 : UITapGestureRecognizer
@end
@implementation DyyinQuickThreeFingerTapV103
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
@end
static UIWindow *DyyinQuickGestureWindow(UIGestureRecognizer *gesture) {
    UIView *view=gesture.view;
    return [view isKindOfClass:UIWindow.class] ? (UIWindow *)view : view.window;
}
@interface DyyinQuickGestureTargetV103 : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic, weak) UIView *bar;
@end
@implementation DyyinQuickGestureTargetV103
- (void)tapped:(UITapGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateRecognized && DyyinQuickEnabled(DyyinQuickSettingsThreeFingerKey) &&
        !UIAccessibilityIsVoiceOverRunning() && gesture.view == self.window && DyyinQuickWindowEligible(self.window))
        DyyinPresentQuickSettings(DyyinQuickFront(self.window.rootViewController));
}
- (void)pressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan && DyyinQuickEnabled(DyyinQuickSettingsLongPressKey) &&
        !DyyinBool(@"account.quickSwitch") && DyyinQuickMineButton(gesture.view, self.bar) && DyyinQuickVisible(gesture.view))
        DyyinPresentQuickSettings(DyyinQuickFront(gesture.view.window.rootViewController));
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    UIWindow *window=DyyinQuickGestureWindow(gesture);
    if (!DyyinQuickWindowEligible(window) || (touch.window && touch.window!=window)) return NO;
    UIViewController *top = DyyinQuickFront(window.rootViewController);
    return ![top isKindOfClass:UIAlertController.class] && !DyyinQuickOwnsController(top);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return [gesture isKindOfClass:UITapGestureRecognizer.class];
}
@end
void DyyinConfigureQuickSettingsTabBar(UIView *bar) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinConfigureQuickSettingsTabBar(bar); }); return; }
    Class cls = NSClassFromString(@"AWENormalModeTabBar");
    if (!cls || ![bar isKindOfClass:cls]) return;
    if (!DyyinQuickBars) DyyinQuickBars = [NSHashTable weakObjectsHashTable];
    [DyyinQuickBars addObject:bar];
    NSMutableArray *buttons = [bar.subviews mutableCopy];
    id native = DyyinRead(bar, @"tabBarButtons");
    if ([native isKindOfClass:NSArray.class] && [native count] <= 16)
        for (id button in native) if ([button isKindOfClass:UIView.class] && ![buttons containsObject:button]) [buttons addObject:button];
    for (UIView *button in buttons) {
        UILongPressGestureRecognizer *gesture = objc_getAssociatedObject(button, &DyyinQuickPressKey);
        BOOL wanted = DyyinQuickEnabled(DyyinQuickSettingsLongPressKey) && !DyyinBool(@"account.quickSwitch") && DyyinQuickMineButton(button, bar);
        if (!wanted) {
            if (gesture) [button removeGestureRecognizer:gesture];
            objc_setAssociatedObject(button, &DyyinQuickPressKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(button, &DyyinQuickPressTargetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            continue;
        }
        if (gesture) continue;
        DyyinQuickGestureTargetV103 *target = [DyyinQuickGestureTargetV103 new]; target.bar = bar;
        gesture = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(pressed:)];
        gesture.minimumPressDuration = .5; gesture.numberOfTouchesRequired = 1;
        gesture.cancelsTouchesInView = YES; gesture.delegate = target;
        objc_setAssociatedObject(button, &DyyinQuickPressTargetKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, &DyyinQuickPressKey, gesture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [button addGestureRecognizer:gesture];
    }
}
BOOL DyyinHandleQuickSettingsAccountLongPress(UILongPressGestureRecognizer *gesture) {
    if (!NSThread.isMainThread || !DyyinQuickEnabled(DyyinQuickSettingsLongPressKey)) return NO;
    if (gesture.state != UIGestureRecognizerStateBegan || !DyyinQuickVisible(gesture.view)) return YES;
    UIWindow *window = gesture.view.window;
    UIViewController *source = DyyinQuickFront(window.rootViewController);
    if (!source || source.isBeingPresented || source.isBeingDismissed || source.transitionCoordinator || [source isKindOfClass:UIAlertController.class]) return YES;
    if (!DyyinBool(@"account.quickSwitch")) { DyyinPresentQuickSettings(source); return YES; }
    DyyinOpenQuickCard(window,source,gesture.view);
    return YES;
}
static void DyyinQuickDiscoverBar(UIWindow *window) {
    if (!DyyinQuickWindowEligible(window)) return;
    Class cls = NSClassFromString(@"AWENormalModeTabBar");
    if (!cls) return;
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:window];
    for (NSUInteger visited = 0; pending.count && visited < 1024; visited++) {
        UIView *view = pending.lastObject; [pending removeLastObject];
        if ([view isKindOfClass:cls]) { DyyinConfigureQuickSettingsTabBar(view); continue; }
        if (!view.hidden && view.alpha >= .01 && pending.count + view.subviews.count <= 1024)
            [pending addObjectsFromArray:view.subviews];
    }
}
static void DyyinQuickConfigureWindow(UIWindow *window) {
    if (!window.rootViewController || window.windowLevel < UIWindowLevelNormal || window.windowLevel >= UIWindowLevelAlert) return;
    DyyinQuickDiscoverBar(window);
    UITapGestureRecognizer *gesture = objc_getAssociatedObject(window, &DyyinQuickTapKey);
    BOOL wanted = DyyinQuickEnabled(DyyinQuickSettingsThreeFingerKey) && !UIAccessibilityIsVoiceOverRunning();
    if (!wanted) {
        if (gesture) [window removeGestureRecognizer:gesture];
        objc_setAssociatedObject(window, &DyyinQuickTapKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(window, &DyyinQuickTapTargetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (gesture && gesture.view == window) { gesture.enabled=YES; return; }
    if (gesture) [gesture.view removeGestureRecognizer:gesture];
    objc_setAssociatedObject(window, &DyyinQuickTapKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(window, &DyyinQuickTapTargetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DyyinQuickGestureTargetV103 *target = [DyyinQuickGestureTargetV103 new]; target.window = window;
    gesture = [[DyyinQuickThreeFingerTapV103 alloc] initWithTarget:target action:@selector(tapped:)];
    gesture.numberOfTouchesRequired = 3; gesture.numberOfTapsRequired = 2;
    gesture.cancelsTouchesInView = NO; gesture.delaysTouchesBegan = NO; gesture.delaysTouchesEnded = NO; gesture.delegate = target;
    objc_setAssociatedObject(window, &DyyinQuickTapKey, gesture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(window, &DyyinQuickTapTargetKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [window addGestureRecognizer:gesture];
}
void DyyinInstallQuickSettings(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallQuickSettings(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSNotificationName name in @[UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeKeyNotification,
              UIApplicationDidBecomeActiveNotification, UIAccessibilityVoiceOverStatusDidChangeNotification, DyyinPreferencesChangedNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key = note.userInfo[@"key"];
                if ([note.name isEqual:DyyinPreferencesChangedNotification] && key && ![key isEqual:DyyinQuickSettingsLongPressKey] && ![key isEqual:DyyinQuickSettingsThreeFingerKey] && ![key isEqual:@"account.quickSwitch"]) return;
                DyyinInstallQuickSettings();
            }];
        }
    });
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:UIWindowScene.class])
            for (UIWindow *window in ((UIWindowScene *)scene).windows) DyyinQuickConfigureWindow(window);

    for (UIWindow *window in UIApplication.sharedApplication.windows) DyyinQuickConfigureWindow(window);
    for (UIView *bar in DyyinQuickBars.allObjects) DyyinConfigureQuickSettingsTabBar(bar);
}
