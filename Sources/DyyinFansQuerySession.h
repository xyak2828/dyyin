// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class DyyinFansResultV103;
FOUNDATION_EXPORT NSNotificationName const DyyinFansQuerySessionChanged;
NSString *DyyinFansBeijingTime(NSDate *date);
@interface DyyinFansQuerySessionV103 : NSObject
@property(nonatomic,copy) NSString *identifier,*account,*status;
@property(nonatomic,copy) NSDictionary *person,*anchor;
@property(nonatomic,copy) NSArray<NSDictionary *> *entries;
@property(nonatomic,strong) DyyinFansResultV103 *result;
@property(nonatomic,strong) NSDate *startedAt,*updatedAt;
@property(nonatomic) BOOL busy,complete;
+ (instancetype)sessionForPerson:(NSDictionary *)person anchor:(NSDictionary *)anchor;
+ (instancetype)newSessionForPerson:(NSDictionary *)person anchor:(NSDictionary *)anchor;
+ (NSArray<NSDictionary *> *)historyForPerson:(NSDictionary *)person;
+ (instancetype)sessionWithRecord:(NSDictionary *)record;
- (void)resume;
- (void)pause;
- (void)saveResult;
// 已加入但团名为空的行入队补查，与主查询同时进行（打开已保存结果时也可调用；同会话失败过的不重复查）。
- (void)backfillClubNamesIfNeeded;
- (NSDictionary *)record;
@end
