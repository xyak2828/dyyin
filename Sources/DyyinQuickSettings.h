// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString *const DyyinQuickSettingsLongPressKey;
FOUNDATION_EXPORT NSString *const DyyinQuickSettingsThreeFingerKey;
FOUNDATION_EXPORT NSDictionary<NSString *, NSNumber *> *DyyinQuickSettingsDefaultValues(void);
FOUNDATION_EXPORT void DyyinInstallQuickSettings(void);
FOUNDATION_EXPORT void DyyinPresentQuickSettings(UIViewController *source);
FOUNDATION_EXPORT BOOL DyyinQuickCardIsOpen(UIWindow *window);
FOUNDATION_EXPORT BOOL DyyinCloseQuickCard(UIViewController *controller);
FOUNDATION_EXPORT void DyyinOpenQuickCard(UIWindow *host, UIViewController *parent, UIView *menuAnchor);
FOUNDATION_EXPORT UIViewController *DyyinQuickNavigationController(void);
FOUNDATION_EXPORT BOOL DyyinQuickOwnsController(UIViewController *controller);
FOUNDATION_EXPORT UIViewController *DyyinQuickSettingsPreferencesController(void);

FOUNDATION_EXPORT void DyyinConfigureQuickSettingsTabBar(UIView *bar);

FOUNDATION_EXPORT BOOL DyyinHandleQuickSettingsAccountLongPress(UILongPressGestureRecognizer *gesture);
