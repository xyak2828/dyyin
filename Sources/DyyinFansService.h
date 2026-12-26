// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansModel.h"
#import "DyyinFansLibrary.h"

typedef void (^DyyinFansReply)(id value, NSError *error);
NSNumber *DyyinFansCachedLevel(NSDictionary *person);
NSDictionary *DyyinFansCachedGrade(NSDictionary *person);
void DyyinFansCacheLevel(NSDictionary *person, NSNumber *level);
void DyyinStartFansLibraryWarmup(void);
@interface DyyinFansServiceV103 : NSObject
@property(nonatomic) BOOL backgroundWork;
@property(nonatomic, copy) void (^progress)(NSString *text);
@property(nonatomic, copy) void (^partialResult)(DyyinFansResultV103 *result);
- (void)queryInput:(NSString *)input mode:(DyyinFansInputMode)mode target:(NSDictionary *)target anchor:(NSDictionary *)anchor completion:(void (^)(DyyinFansResultV103 *, NSError *))completion;
- (void)resolveInput:(NSString *)input mode:(DyyinFansInputMode)mode completion:(DyyinFansReply)completion;
- (void)resolveProfileInput:(NSString *)input enabled:(BOOL (^)(void))enabled completion:(DyyinFansReply)completion;
- (void)refreshPerson:(NSDictionary *)person completion:(DyyinFansReply)completion;
- (void)queryProfileLevel:(NSDictionary *)person completion:(void (^)(NSNumber *level))completion;
- (void)resolveLibraryEntry:(NSDictionary *)entry enabled:(BOOL (^)(void))enabled completion:(DyyinFansReply)completion;
- (void)queryLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries completion:(void (^)(DyyinFansResultV103 *, NSError *))completion;
- (void)resumeLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries result:(DyyinFansResultV103 *)previous completion:(void (^)(DyyinFansResultV103 *, NSError *))completion;
- (void)cancel;
// native 用户搜索一页（AWESearchUserManager，count=30）：web 风控停机时搜索回填走此路，
// 返回原始响应由调用方按头像键匹配；无此服务/失败走 error，不回退 web。
- (void)searchUsersNativeKeyword:(NSString *)keyword completion:(DyyinFansReply)completion;
// 团名补查：已加入粉丝团但团名为空的行入队与主查询并行补查（并发 3、启动错峰 0.25 秒、
// homepage→club_user_list→web 回退），可多次调用追加新行（同主播去重）；查到逐行 update
// 回调刷新并写团名缓存+主播库条目。diagnostic 为累计补查明细。主查询 cancel 不停补查，
// 切号/关功能/进后台须显式 cancelClubNameBackfill。
- (void)backfillClubNamesForRows:(NSArray<NSDictionary *> *)rows account:(NSString *)account
                          update:(void (^)(NSArray<NSDictionary *> *rows, NSString *diagnostic))update
                      completion:(void (^)(NSArray<NSDictionary *> *rows, NSString *diagnostic))completion;
- (void)cancelClubNameBackfill;
// 星守护探针（1.1-20）：只探1位主播，刷新profile+房间card/homepage变体/me变体/ranklist，
// progress 报 x/N，completion 给探针诊断文本与应用正证据后的行（无正证据行不变）。
- (void)probeRelationForResult:(DyyinFansResultV103 *)result progress:(void (^)(NSString *text))progress
                    completion:(void (^)(NSString *text, NSArray<NSDictionary *> *rows))completion;
@end
