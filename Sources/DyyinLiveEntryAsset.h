// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

NSString *DyyinImportLiveEntryAsset(NSURL *source, NSString **errorMessage);
BOOL DyyinIsLiveEntryAsset(NSString *token);
void DyyinLoadLiveEntryAsset(NSString *token, void (^completion)(UIImage *poster));
void DyyinDiscardLiveEntryAsset(NSString *token);

@interface DyyinLiveEntryImageViewV103 : UIImageView
- (void)refreshPlayback;
@end
