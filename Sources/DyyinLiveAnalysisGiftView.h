// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

@interface DyyinLAGiftDetailView : UIView
@property(nonatomic,copy) dispatch_block_t close;
- (void)updateDetails:(NSDictionary *)details;
@end
