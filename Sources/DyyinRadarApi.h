// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRadarNetwork.h"
#import "DyyinRadarLookup.h"
NS_ASSUME_NONNULL_BEGIN
@interface DyyinRadarApiV103 : NSObject
+ (void)profile:(NSDictionary *)target owner:(NSString *)owner completion:(DyyinRadarReply)completion;
+ (void)resolveHandle:(NSString *)handle owner:(NSString *)owner completion:(DyyinRadarReply)completion;
+ (void)resolveInput:(NSString *)input mode:(DyyinRadarLookupMode)mode owner:(NSString *)owner completion:(DyyinRadarReply)completion;
+ (void)friendsForOwner:(NSString *)owner completion:(DyyinRadarReply)completion;
+ (void)likes:(NSDictionary *)target cursor:(NSNumber *)cursor owner:(NSString *)owner completion:(DyyinRadarReply)completion;
@end
NS_ASSUME_NONNULL_END
