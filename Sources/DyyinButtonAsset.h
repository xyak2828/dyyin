// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

NSString *DyyinSortButtonAssetKey(UIUserInterfaceStyle style);
void DyyinSetButtonAsset(NSString *key, NSString *token);
void DyyinApplyButtonAsset(UIButton *button, NSString *key);
void DyyinChooseButtonAsset(UIViewController *source, NSString *key, BOOL fromFiles, dispatch_block_t changed);
