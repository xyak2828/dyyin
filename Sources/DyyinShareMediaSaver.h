// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^DyyinShareMediaProgress)(NSUInteger completed, NSUInteger total, NSString *phase, double fraction);
typedef void (^DyyinShareMediaCompletion)(NSDictionary *summary);

@interface DyyinShareMediaSaverV103 : NSObject
+ (instancetype)saveResult:(NSDictionary *)result
                  indexes:(nullable NSIndexSet *)indexes
                 progress:(nullable DyyinShareMediaProgress)progress
               completion:(DyyinShareMediaCompletion)completion;
- (void)cancel;
@end

NS_ASSUME_NONNULL_END
