// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRadarModel.h"
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
typedef void (^DyyinRadarReply)(id _Nullable value, NSError * _Nullable error);
typedef BOOL (^DyyinRadarIsCurrent)(void);
// 在主线程启动；返回的取消只作用于本次操作（绝非宿主共享服务）。
typedef dispatch_block_t _Nullable (^DyyinRadarStartOperation)(DyyinRadarReply reply, DyyinRadarIsCurrent isCurrent);
NSString *DyyinRadarCurrentAccount(void);
@interface DyyinRadarNetworkV103 : NSObject
+ (instancetype)shared;
- (void)get:(NSString *)url parameters:(NSDictionary *)parameters owner:(NSString *)owner completion:(DyyinRadarReply)completion;
- (void)perform:(NSString *)stage owner:(NSString *)owner start:(DyyinRadarStartOperation)start completion:(DyyinRadarReply)completion;
- (void)cancelOwner:(NSString *)owner;
- (void)cancelAll;
@end
NS_ASSUME_NONNULL_END
