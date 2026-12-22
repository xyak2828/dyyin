// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT void DyyinInstallRedEnvelopeHooks(void);
FOUNDATION_EXPORT void DyyinRefreshRedEnvelopes(void);
FOUNDATION_EXPORT void DyyinStopRedEnvelopes(void);
FOUNDATION_EXPORT NSString *DyyinRedEnvelopeStatusSummary(void);
FOUNDATION_EXPORT void DyyinPresentRedEnvelopeHistory(UIViewController *source);
NS_ASSUME_NONNULL_END
