// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

FOUNDATION_EXPORT NSString *const DyyinVersionV103;
// 不用 @available：其运行时符号 ___isOSVersionAtLeast 在部分工具链下只能 flat lookup，
// 首次调用（设置页 viewDidLoad）解析失败会直接闪退。改用 NSProcessInfo 判断。
FOUNDATION_EXPORT BOOL DyyinOSAtLeast(NSInteger major);
FOUNDATION_EXPORT NSString *const DyyinBuildTimeV103;
FOUNDATION_EXPORT NSNotificationName const DyyinPreferencesChangedNotification;
FOUNDATION_EXPORT NSNotificationName const DyyinRecallChangedNotification;
FOUNDATION_EXPORT NSNotificationName const DyyinRecallDetectedNotification;
FOUNDATION_EXPORT void DyyinRegisterDefaults(void);
FOUNDATION_EXPORT NSDictionary *DyyinDefaultValues(void);
FOUNDATION_EXPORT void DyyinResetSettings(void);
FOUNDATION_EXPORT NSUserDefaults *DyyinPreferences(void);
FOUNDATION_EXPORT BOOL DyyinBool(NSString *key);
FOUNDATION_EXPORT double DyyinNumber(NSString *key);
FOUNDATION_EXPORT NSString *DyyinString(NSString *key);
FOUNDATION_EXPORT NSString *DyyinRecallMarkerText(void);
FOUNDATION_EXPORT NSString *DyyinEditMarkerText(void);
FOUNDATION_EXPORT void DyyinSet(NSString *key, id value);
FOUNDATION_EXPORT id DyyinRead(id object, NSString *key);
FOUNDATION_EXPORT BOOL DyyinWrite(id object, NSString *key, id value);
FOUNDATION_EXPORT NSString *DyyinIdentifier(id value);
FOUNDATION_EXPORT NSString *DyyinCurrentAccountID(void);
FOUNDATION_EXPORT BOOL DyyinHook(Class cls, SEL selector, IMP replacement, IMP *original);
FOUNDATION_EXPORT void DyyinRecordHook(NSString *name, BOOL installed);
FOUNDATION_EXPORT NSDictionary<NSString *, NSNumber *> *DyyinHookReport(void);
FOUNDATION_EXPORT NSDictionary<NSString *, NSString *> *DyyinHookEncodingReport(void);
FOUNDATION_EXPORT NSString *DyyinCompatibilityReport(void);
FOUNDATION_EXPORT UIWindow *DyyinActiveWindow(void);
FOUNDATION_EXPORT UIViewController *DyyinTopController(void);
FOUNDATION_EXPORT UIUserInterfaceStyle DyyinInterfaceStyle(void);
FOUNDATION_EXPORT UIColor *DyyinAccent(void);
FOUNDATION_EXPORT UIColor *DyyinAccentForeground(void);
FOUNDATION_EXPORT UIColor *DyyinBackground(void);
FOUNDATION_EXPORT UIColor *DyyinCardBackground(void);
FOUNDATION_EXPORT UIImage *DyyinMenuIcon(NSString *symbol);
FOUNDATION_EXPORT UIColor *DyyinColorFromHex(NSString *hex, UIColor *fallback);
FOUNDATION_EXPORT void DyyinStyleController(UIViewController *controller);
FOUNDATION_EXPORT void DyyinAfterAlertDismissal(UIAlertController *alert, dispatch_block_t action);
FOUNDATION_EXPORT void DyyinPresentController(UIViewController *source, UIViewController *controller);
FOUNDATION_EXPORT void DyyinToast(NSString *message);
FOUNDATION_EXPORT void DyyinSuccessToast(NSString *message);
FOUNDATION_EXPORT void DyyinShowToast(NSString *channel, NSString *message, BOOL loading, BOOL success);
FOUNDATION_EXPORT void DyyinShowToastInWindow(NSString *channel, NSString *message, UIWindow *window, BOOL (^isCurrent)(void), dispatch_block_t didShow);
FOUNDATION_EXPORT void DyyinShowSuccessToastInWindow(NSString *channel, NSString *message, UIWindow *window, BOOL (^isCurrent)(void), dispatch_block_t didShow);

FOUNDATION_EXPORT void DyyinEnqueueLiveToast(NSString *key, NSString *channel, NSString *message, BOOL success,
    UIWindow *window, BOOL (^isCurrent)(void), dispatch_block_t didShow);
FOUNDATION_EXPORT void DyyinDismissToast(NSString *channel);
FOUNDATION_EXPORT void DyyinBeginProgressToast(NSString *channel, NSString *token, NSString *message, dispatch_block_t stopAction);
FOUNDATION_EXPORT void DyyinShowProgressToast(NSString *channel, NSString *token, NSString *message, dispatch_block_t stopAction);
FOUNDATION_EXPORT void DyyinUpdateProgressToast(NSString *channel, NSString *token, NSString *message, double fraction);
FOUNDATION_EXPORT void DyyinFinishProgressToast(NSString *channel, NSString *token, NSString *message, BOOL success);

FOUNDATION_EXPORT void DyyinBeginProgressToastInWindow(NSString *channel, NSString *token, NSString *message,
    dispatch_block_t stopAction, UIWindow *window, BOOL (^isCurrent)(void));
FOUNDATION_EXPORT void DyyinFinishProgressToastInWindow(NSString *channel, NSString *token, NSString *message,
    BOOL success, UIWindow *window, BOOL (^isCurrent)(void));
FOUNDATION_EXPORT void DyyinDismissProgressToast(NSString *channel, NSString *token);
FOUNDATION_EXPORT void DyyinShowSpeedToast(NSString *token, double rate);
FOUNDATION_EXPORT void DyyinDismissSpeedToast(NSString *token);
FOUNDATION_EXPORT void DyyinShowSpeedResultToast(BOOL locked, double rate);
FOUNDATION_EXPORT void DyyinConfirmEmphasized(UIViewController *source, NSString *title, NSString *message, NSString *confirmTitle, NSArray<NSString *> *warnings, dispatch_block_t action);
FOUNDATION_EXPORT void DyyinShowNotice(UIViewController *source, NSString *title, NSString *message);
FOUNDATION_EXPORT void DyyinConfirm(UIViewController *source, NSString *title, NSString *message,
                                  NSString *confirmTitle, BOOL destructive, dispatch_block_t action);
FOUNDATION_EXPORT void DyyinConfirmDelayed(UIViewController *source, NSString *title, NSString *message,
                                         NSTimeInterval delay, dispatch_block_t action);
FOUNDATION_EXPORT void DyyinConfirmDelayedEmphasized(UIViewController *source, NSString *title, NSString *message,
                                                   NSArray<NSString *> *warnings, NSTimeInterval delay, dispatch_block_t action);
FOUNDATION_EXPORT NSAttributedString *DyyinWarningText(NSString *text, UIFont *font, UIColor *color,
                                                     NSArray<NSString *> *warnings);
FOUNDATION_EXPORT void DyyinInstallCoreHooks(void);
FOUNDATION_EXPORT void DyyinInstallSettingsHook(void);
FOUNDATION_EXPORT UIViewController *DyyinSettingsController(void);
FOUNDATION_EXPORT UIViewController *DyyinSettingsPageController(NSString *page);

FOUNDATION_EXPORT void DyyinPresentLiveController(UIViewController *source, UIViewController *controller, UIViewController *host);
