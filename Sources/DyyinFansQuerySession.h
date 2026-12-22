// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class DyyinFansResult;
FOUNDATION_EXPORT NSNotificationName const DyyinFansQuerySessionChanged;
NSString *DyyinFansBeijingTime(NSDate *date);
@interface DyyinFansQuerySession : NSObject
@property(nonatomic,copy) NSString *identifier,*account,*status;
@property(nonatomic,copy) NSDictionary *person,*anchor;
@property(nonatomic,copy) NSArray<NSDictionary *> *entries;
@property(nonatomic,strong) DyyinFansResult *result;
@property(nonatomic,strong) NSDate *startedAt,*updatedAt;
@property(nonatomic) BOOL busy,complete;
+ (instancetype)sessionForPerson:(NSDictionary *)person anchor:(NSDictionary *)anchor;
+ (instancetype)newSessionForPerson:(NSDictionary *)person anchor:(NSDictionary *)anchor;
+ (NSArray<NSDictionary *> *)historyForPerson:(NSDictionary *)person;
+ (instancetype)sessionWithRecord:(NSDictionary *)record;
- (void)resume;
- (void)pause;
- (void)saveResult;
- (NSDictionary *)record;
@end
