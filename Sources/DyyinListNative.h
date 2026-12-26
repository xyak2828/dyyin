// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"

FOUNDATION_EXPORT BOOL DyyinListMethod(id object, NSString *name, const char *result, const char *arguments);
FOUNDATION_EXPORT id DyyinListCurrentUser(void);
FOUNDATION_EXPORT NSNumber *DyyinListMore(id controller);
FOUNDATION_EXPORT NSString *DyyinListID(id value);
FOUNDATION_EXPORT BOOL DyyinListVerificationVisible(void);
FOUNDATION_EXPORT BOOL DyyinListAcquire(id owner);
FOUNDATION_EXPORT void DyyinListRelease(id owner);
FOUNDATION_EXPORT void DyyinInstallListNative(void);

@interface DyyinListNativeRequestV103 : NSObject
@property(nonatomic, readonly) BOOL submitted;
+ (instancetype)account:(NSString *)account target:(NSString *)target model:(Class)model invoke:(dispatch_block_t)invoke completion:(void (^)(id, NSError *))completion;
- (void)cancel;
@end
