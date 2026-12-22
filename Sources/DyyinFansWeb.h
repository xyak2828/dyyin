// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansModel.h"

typedef void (^DyyinFansWebReply)(id response, NSError *error);
BOOL DyyinFansWebConnected(void);
@interface DyyinFansWebClient : NSObject
- (void)get:(NSString *)route params:(NSDictionary *)params completion:(DyyinFansWebReply)completion;
// live.douyin.com 任意 path：与 get: 同款登录态 Cookie + msToken + a_bogus 签名通道。
// 与 get: 不同，status_code 非 0 时也原样返回解析后的 JSON（不转 error），由调用方判读状态码；
// 仅无登录态/签名失败/HTTP 异常/非 JSON 时才走 error。每个 client 同时只跑一个请求，
// 并发调用方需各自新建 client 并持有到回调。
- (void)getLivePath:(NSString *)path params:(NSDictionary *)params completion:(DyyinFansWebReply)completion;
- (void)cancel;
@end
