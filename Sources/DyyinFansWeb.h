// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansModel.h"

typedef void (^DyyinFansWebReply)(id response, NSError *error);
BOOL DyyinFansWebConnected(void);
@interface DyyinFansWebClient : NSObject
- (void)get:(NSString *)route params:(NSDictionary *)params completion:(DyyinFansWebReply)completion;
- (void)cancel;
@end
