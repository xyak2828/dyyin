// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinAccountSwitch.h"
#import "DyyinAccountScope.h"
#import "DyyinCore.h"
#import "DyyinQuickSettings.h"

void DyyinInstallAccountSwitchUI(void);
static NSHashTable<UIView *> *DyyinAccountBars;
static char DyyinAccountGestureKey, DyyinAccountTargetKey;
static BOOL DyyinAccountLayoutInstalled;
static void (*DyyinAccountOriginalLayout)(id, SEL);
static BOOL DyyinAccountPresenting;
static BOOL DyyinAccountMethod(id object, SEL selector, const char *result, const char *arguments) {
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char type[64]; method_getReturnType(method, type, sizeof(type));
    if (strcmp(type, result)) return NO;
    for (NSUInteger i = 0; arguments[i]; i++) {
        method_getArgumentType(method, (unsigned)i + 2, type, sizeof(type));
        if (type[0] != arguments[i] || (type[0] == '@' && type[1] == '?')) return NO;
    }
    return YES;
}
static BOOL DyyinAccountSwitcherVisible(UIViewController *controller) {
    for (NSUInteger depth = 0; controller && depth < 16; depth++, controller = controller.parentViewController) {
        NSString *name = NSStringFromClass(controller.class);
        if ([name containsString:@"AccountSwitch"] || [name containsString:@"SwitchMultiAccount"] ||
            [name containsString:@"AccountManagement"]) return YES;
    }
    return NO;
}
void DyyinPresentAccountSwitcher(UIViewController *source) {
    if (!NSThread.isMainThread) {
        __weak UIViewController *weakSource = source;
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinPresentAccountSwitcher(weakSource); }); return;
    }
    UIViewController *top = source ?: DyyinTopController();
    if (!top.viewIfLoaded.window || top.isBeingDismissed || top.isBeingPresented ||
        top.presentedViewController || DyyinAccountPresenting || DyyinAccountSwitcherVisible(top)) return;
    Class cls = NSClassFromString(@"AWEUserService"); SEL shared = NSSelectorFromString(@"sharedService");
    if (!DyyinAccountMethod(cls, shared, "@", "")) { DyyinToast(@"当前版本的账号切换入口不可用"); return; }
    DyyinInstallAccountSwitchUI();
    DyyinAccountPresenting = YES;
    @try {
        id service = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
        SEL quick = NSSelectorFromString(@"showQuickSwitchViewControllerWithExtraDict:");
        SEL full = NSSelectorFromString(@"showAccountSwitchPage:enterFrom:");
        if (DyyinAccountMethod(service, quick, "v", "@")) {

            ((void (*)(id, SEL, id))objc_msgSend)(service, quick, @{@"enter_from": @"homepage_me", @"enter_method": @"long_press", @"dyyin_compact": @YES});
        } else if (DyyinAccountMethod(service, full, "v", "@@")) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(service, full, top, @"homepage_me");
        } else DyyinToast(@"当前版本的账号切换入口不可用");
    } @catch (__unused NSException *exception) { DyyinToast(@"账号列表暂时无法打开，请稍后重试"); }
    @finally {

        dispatch_async(dispatch_get_main_queue(), ^{ DyyinAccountPresenting = NO; });
    }
}
@interface DyyinAccountLongPressTargetV103 : NSObject
@property(nonatomic, weak) UIView *bar;
- (void)pressed:(UILongPressGestureRecognizer *)gesture;
@end
@implementation DyyinAccountLongPressTargetV103
- (void)pressed:(UILongPressGestureRecognizer *)gesture {
    UIView *button = gesture.view, *bar = self.bar;
    if (gesture.state != UIGestureRecognizerStateBegan || !DyyinBool(@"account.quickSwitch") ||
        !bar.window || button.window != bar.window || ![button isDescendantOfView:bar] ||
        bar.hidden || button.hidden || bar.alpha < .01 || button.alpha < .01) return;
    if (DyyinHandleQuickSettingsAccountLongPress(gesture)) return;
    DyyinPresentAccountSwitcher(nil);
}
@end
static BOOL DyyinAccountMineButton(UIView *button, UIView *bar) {
    Class cls = NSClassFromString(@"AWENormalModeTabBarGeneralButton");
    if (!cls || ![button isKindOfClass:cls] || ![button isDescendantOfView:bar]) return NO;
    NSString *label = [button.accessibilityLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];

    return [@[@"我", @"Me", @"Profile"] containsObject:label ?: @""];
}
static void DyyinAccountConfigureBar(UIView *bar) {
    if (![bar isKindOfClass:UIView.class]) return;
    [DyyinAccountBars addObject:bar];
    NSMutableArray *buttons = [NSMutableArray arrayWithArray:bar.subviews];
    id native = DyyinRead(bar, @"tabBarButtons");
    if ([native isKindOfClass:NSArray.class] && [native count] <= 16)
        for (id button in native) if ([button isKindOfClass:UIView.class] && ![buttons containsObject:button]) [buttons addObject:button];
    for (UIView *button in buttons) {
        if (![button isKindOfClass:UIView.class]) continue;
        UILongPressGestureRecognizer *gesture = objc_getAssociatedObject(button, &DyyinAccountGestureKey);
        BOOL wanted = DyyinBool(@"account.quickSwitch") && DyyinAccountMineButton(button, bar);
        if (!wanted) {
            if (gesture) [button removeGestureRecognizer:gesture];
            objc_setAssociatedObject(button, &DyyinAccountGestureKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(button, &DyyinAccountTargetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            continue;
        }
        if (gesture) continue;
        DyyinAccountLongPressTargetV103 *target = [DyyinAccountLongPressTargetV103 new]; target.bar = bar;
        gesture = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(pressed:)];
        gesture.minimumPressDuration = .5; gesture.cancelsTouchesInView = YES;
        objc_setAssociatedObject(button, &DyyinAccountTargetKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, &DyyinAccountGestureKey, gesture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [button addGestureRecognizer:gesture];
    }
    DyyinConfigureQuickSettingsTabBar(bar);
}
static void DyyinAccountLayout(id self, SEL selector) {
    DyyinAccountOriginalLayout(self, selector); DyyinAccountConfigureBar(self);
}
static void DyyinAccountInstallLayout(void) {
    if (DyyinAccountLayoutInstalled) return;
    Class cls = NSClassFromString(@"AWENormalModeTabBar");
    Method method = class_getInstanceMethod(cls, @selector(layoutSubviews));
    if (!method || method_getNumberOfArguments(method) != 2) return;
    char type[16]; method_getReturnType(method, type, sizeof(type)); if (strcmp(type, "v")) return;
    DyyinAccountLayoutInstalled = DyyinHook(cls, @selector(layoutSubviews), (IMP)DyyinAccountLayout, (IMP *)&DyyinAccountOriginalLayout);
    DyyinRecordHook(@"AccountSwitch.layoutSubviews", DyyinAccountLayoutInstalled);
}
void DyyinInstallAccountSwitch(void) {
    DyyinInstallAccountScope();
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallAccountSwitch(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinAccountBars = [NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                DyyinAccountInstallLayout();
                for (UIView *bar in DyyinAccountBars.allObjects) DyyinAccountConfigureBar(bar);
            });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if ([note.userInfo[NSLoadedClasses] containsObject:@"AWENormalModeTabBar"])
                dispatch_async(dispatch_get_main_queue(), ^{ DyyinAccountInstallLayout(); });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            (void)DyyinAccountScopeCurrentID();
        }];
    });
    DyyinInstallQuickSettings();
    DyyinAccountInstallLayout();
}
