// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class UIViewController;

FOUNDATION_EXPORT void DyyinInstallSeatAudience(void);
FOUNDATION_EXPORT void DyyinSeatAudienceRefresh(UIViewController *owner, NSString *roomID);
FOUNDATION_EXPORT void DyyinSeatAudienceStop(UIViewController *owner);
FOUNDATION_EXPORT void DyyinSeatAudienceInvalidateLayout(void);
