// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"

FOUNDATION_EXPORT void DyyinInstallSpark(void);
FOUNDATION_EXPORT void DyyinSparkAppendChatItem(id provider, NSMutableArray *items);
FOUNDATION_EXPORT void DyyinResetSpark(void);
FOUNDATION_EXPORT UIViewController *DyyinSparkSettingsController(void);
FOUNDATION_EXPORT BOOL DyyinSparkHasCustomizationsForAccount(NSString *account);
FOUNDATION_EXPORT void DyyinRestoreSparkForAccount(NSString *account);
FOUNDATION_EXPORT void DyyinInstallSparkMenu(void);
