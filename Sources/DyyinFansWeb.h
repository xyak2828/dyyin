// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansModel.h"

typedef void (^DyyinFansWebReply)(id response, NSError *error);
BOOL DyyinFansWebConnected(void);
// 登录冲突/风控冷却中返回停因（不含任何 token/Cookie），否则 nil；冷却中 web 请求直接拒绝不发网络。
NSString *DyyinFansWebRiskReason(void);
// 风控冷却截止时间（秒级时间戳），无冷却为 0；供停机后等待恢复只重试关键探针。
NSTimeInterval DyyinFansWebRiskUntil(void);
// msToken 来源（只报来源类别，绝不报值）：稳定自生成 / 轮换后稳定自生成。
NSString *DyyinFansWebMSTokenSource(void);
// t0 全打码时轮换一次稳定 msToken（30 分钟冷却，防每查换设备触发异地登录）；返回是否真轮换。
BOOL DyyinFansWebRotateMSTokenForMasked(void);
// 全局优先队列概况（排队数/正在跑的标签，不含任何 token/Cookie），供诊断确认调度顺序。
NSString *DyyinFansWebQueueSummary(void);
// web 请求优先级：真名/房管探针最高，名册深分页最低；全局仍串行+间隔1.2s防异地登录，只是排队顺序不同。
typedef NS_ENUM(NSInteger, DyyinFansWebPriority) {
    DyyinFansWebPriorityLow = 0,
    DyyinFansWebPriorityNormal = 1,
    DyyinFansWebPriorityHigh = 2,
    DyyinFansWebPriorityCritical = 3,
};
@interface DyyinFansWebClient : NSObject
@property(nonatomic) DyyinFansWebPriority priority;
@property(nonatomic, copy) NSString *queueLabel;
- (void)get:(NSString *)route params:(NSDictionary *)params completion:(DyyinFansWebReply)completion;
// live.douyin.com 任意 path：与 get: 同款登录态 Cookie + msToken + a_bogus 签名通道。
// 与 get: 不同，status_code 非 0 时也原样返回解析后的 JSON（不转 error），由调用方判读状态码；
// 仅无登录态/签名失败/HTTP 异常/非 JSON 时才走 error。每个 client 同时只跑一个请求，
// 并发调用方需各自新建 client 并持有到回调。
- (void)getLivePath:(NSString *)path params:(NSDictionary *)params completion:(DyyinFansWebReply)completion;
// www.douyin.com 任意 path（粉丝/关注列表等 aweme 接口）：同款登录态+msToken+a_bogus+桌面指纹，
// status_code 非 0 原样返回 JSON 由调用方判读；走同一全局串行限速优先队列。
- (void)getWebPath:(NSString *)path params:(NSDictionary *)params completion:(DyyinFansWebReply)completion;
- (void)cancel;
@end
