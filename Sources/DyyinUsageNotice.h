// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT BOOL DyyinUsageNoticeAccepted(void);
FOUNDATION_EXPORT BOOL DyyinPresentUsageNotice(UIViewController *source, void (^completion)(BOOL accepted));
