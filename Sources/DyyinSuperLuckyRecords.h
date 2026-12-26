// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSDictionary *DyyinSLSummary(NSDictionary *snapshot);
@interface DyyinSLRecordsV103 : NSObject {
    NSUserDefaults *_defaults;
    NSMutableArray *_records;
    NSMutableDictionary *_lastSnapshots;
}
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
- (BOOL)observe:(NSDictionary *)snapshot roomTitle:(NSString *)roomTitle time:(NSTimeInterval)now;
- (NSArray *)recordsForAccount:(NSString *)account;
- (void)clearAccount:(NSString *)account;
@end
