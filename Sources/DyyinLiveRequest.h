// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRadarNetwork.h"

void DyyinLiveRequestChecked(NSString *url, NSString *method, NSDictionary *parameters, NSString *owner, DyyinRadarIsCurrent guard, DyyinRadarReply completion);

void DyyinLiveRequestWithSubmission(NSString *url, NSString *method, NSDictionary *parameters, NSString *owner, DyyinRadarIsCurrent guard, DyyinRadarIsCurrent beginSubmission, DyyinRadarReply completion);
void DyyinLiveRequest(NSString *url, NSString *method, NSDictionary *parameters, NSString *owner, DyyinRadarReply completion);
