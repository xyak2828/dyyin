// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSNotificationName const DyyinAccountScopeChangedNotification;

FOUNDATION_EXPORT NSString *DyyinAccountScopeCurrentID(void);

FOUNDATION_EXPORT NSString *DyyinAccountScopeKnownID(void);

FOUNDATION_EXPORT NSString *DyyinAccountScopeCaptureKnownID(NSUInteger *generation);
FOUNDATION_EXPORT NSUInteger DyyinAccountScopeGeneration(void);
FOUNDATION_EXPORT BOOL DyyinAccountScopeMatches(NSString *account, NSUInteger generation);
FOUNDATION_EXPORT void DyyinInstallAccountScope(void);
