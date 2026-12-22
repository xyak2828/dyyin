// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
@interface DyyinShareAvatarLoad : NSObject
+ (instancetype)preview:(NSDictionary *)result imageView:(UIImageView *)imageView;
- (void)cancel;
@end
FOUNDATION_EXPORT void DyyinShareAvatarSave(NSDictionary *result);
