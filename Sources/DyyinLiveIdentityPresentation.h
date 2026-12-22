// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT void DyyinLiveIdentityPresentationBind(id owner, NSString *roomID, id session, BOOL guest);
FOUNDATION_EXPORT void DyyinLiveIdentityPresentationSuspend(id owner);
FOUNDATION_EXPORT void DyyinLiveIdentityPresentationRefresh(id owner, NSString *roomID, id session, BOOL guest);
FOUNDATION_EXPORT void DyyinInstallLiveIdentityPresentationHooks(void);
