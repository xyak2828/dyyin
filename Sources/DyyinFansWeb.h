// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansModel.h"

typedef void (^DyyinFansWebReplyV102)(id response, NSError *error);
BOOL DyyinFansWebConnectedV102(void);
// 预热账号 Cookie 现读（共享存储+WK存储合并，内存缓存不存盘）；查询入口先调，Web 请求发送前还会再现读确认。
void DyyinFansWebWarmCookiesV102(void);
// 现读账号 Cookie 完成回调（WK 异步读完/超时后回调），接口检测先等它再出结论。
void DyyinFansWebRefreshCookiesWithCompletionV102(void (^done)(void));
// 账号 Cookie 诊断元信息（来源个数/域/会话名/捕获有无，绝不含 Cookie 值）。
NSString *DyyinFansWebCookieSummaryV102(void);
// 兜底捕获：hook 本进程发往抖音域名的请求，捕获其 Cookie 请求头供 Web 查询复用（内存、现捕获现用）。
void DyyinFansWebCookieCaptureInstallV102(void);
// 登录冲突/风控冷却中返回停因（不含任何 token/Cookie），否则 nil；冷却中 web 请求直接拒绝不发网络。
NSString *DyyinFansWebRiskReasonV102(void);
// 风控冷却真实剩余秒数（无冷却 0），页面/诊断显示到秒，不再约10分钟一刀切。
NSInteger DyyinFansWebRiskRemainingSecondsV102(void);
// 风控冷却截止时间（秒级时间戳），无冷却为 0；冷却结束后只提示用户手动继续，不自动连撞。
NSTimeInterval DyyinFansWebRiskUntilV102(void);
// native/搜索等外部通道撞到风控状态码时同步停机（只记状态类别，不记 Cookie/token 值）。
void DyyinFansWebNoteExternalStatusV102(NSInteger status);
// status=8 软拒绝计数摘要（单次只记诊断，连续3次才120秒短冷却；只报次数不报值）。
NSString *DyyinFansWebSoftRejectSummaryV102(void);
// msToken 来源（只报来源类别，绝不报值）：稳定自生成 / 轮换后稳定自生成。
NSString *DyyinFansWebMSTokenSourceV102(void);
// t0 全打码时轮换一次稳定 msToken（30 分钟冷却，防每查换设备触发异地登录）；返回是否真轮换。
BOOL DyyinFansWebRotateMSTokenForMaskedV102(void);
// 全局优先队列概况（排队数/正在跑的标签，不含任何 token/Cookie），供诊断确认调度顺序。
NSString *DyyinFansWebQueueSummaryV102(void);
// web 请求优先级：真名/房管探针最高，名册深分页最低；全局仍串行+间隔1.2s防异地登录，只是排队顺序不同。
typedef NS_ENUM(NSInteger, DyyinFansWebPriorityV102) {
    DyyinFansWebPriorityLowV102 = 0,
    DyyinFansWebPriorityNormalV102 = 1,
    DyyinFansWebPriorityHighV102 = 2,
    DyyinFansWebPriorityCriticalV102 = 3,
};
@interface DyyinFansWebClientV103 : NSObject
@property(nonatomic) DyyinFansWebPriorityV102 priority;
@property(nonatomic, copy) NSString *queueLabel;
// 解析探活：冷却中只允许 lookup/search 单次直查探活（成功清冷却、风控码才续），名册/批量仍拦。
@property(nonatomic) BOOL allowRiskProbeOnce;
- (void)get:(NSString *)route params:(NSDictionary *)params completion:(DyyinFansWebReplyV102)completion;
// live.douyin.com 任意 path：与 get: 同款登录态 Cookie + msToken + a_bogus 签名通道。
// 与 get: 不同，status_code 非 0 时也原样返回解析后的 JSON（不转 error），由调用方判读状态码；
// 仅无登录态/签名失败/HTTP 异常/非 JSON 时才走 error。每个 client 同时只跑一个请求，
// 并发调用方需各自新建 client 并持有到回调。
- (void)getLivePath:(NSString *)path params:(NSDictionary *)params completion:(DyyinFansWebReplyV102)completion;
// www.douyin.com 任意 path（粉丝/关注列表等 aweme 接口）：同款登录态+msToken+a_bogus+桌面指纹，
// status_code 非 0 原样返回 JSON 由调用方判读；走同一全局串行限速优先队列。
- (void)getWebPath:(NSString *)path params:(NSDictionary *)params completion:(DyyinFansWebReplyV102)completion;
- (void)cancel;
@end
