// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
void DyyinLiveAnalysisRefresh(UIViewController *host, NSString *roomID);
void DyyinLiveAnalysisDeactivate(UIViewController *host);
void DyyinLiveAnalysisClearCredentials(void);

NSString *DyyinLiveAnalysisClosingRoom(UIViewController *owner, id room);
void DyyinLiveAnalysisDidCloseRoom(UIViewController *owner, NSString *roomID);
