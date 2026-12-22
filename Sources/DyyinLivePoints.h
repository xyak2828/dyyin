// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
void DyyinLivePointsBind(UIViewController *host,NSString *room);
void DyyinLivePointsUnbind(UIViewController *host);
void DyyinLivePointsRegisterPanel(UIViewController *source, UIViewController *panel);
void DyyinLivePointsPauseOrUnbind(UIViewController *host);

NSString *DyyinLivePointsStatus(void);
