// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRadarStore.h"
NS_ASSUME_NONNULL_BEGIN
extern NSNotificationName const DyyinRadarMonitorStatusChanged;
extern NSNotificationName const DyyinRadarMonitorAlert;
@interface DyyinRadarMonitorV103 : NSObject
+ (instancetype)shared;
@property(nonatomic, readonly) BOOL busy;
@property(nonatomic, readonly, copy) NSString *status;
- (void)start;
- (void)synchronizeAccount;
- (void)checkNow;
- (void)invalidateTarget:(NSString *)uid;
@end
NS_ASSUME_NONNULL_END
