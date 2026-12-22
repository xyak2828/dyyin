// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class DyyinLAPush;

NSArray *DyyinLAMergeContributionRows(NSArray *exact, NSDictionary *roomScores, NSArray *giftRows);

@interface DyyinLAPKContributions : NSObject
@property(nonatomic,copy) void (^changed)(void);
- (instancetype)initWithPrimary:(DyyinLAPush *)primary;
- (NSArray *)teamsForAnchor:(NSDictionary *)anchor profiles:(NSDictionary *)profiles;
- (NSDictionary *)giftDetailsForAnchor:(NSString *)anchor user:(NSDictionary *)user;
- (void)retry;
- (void)stop;
@end
