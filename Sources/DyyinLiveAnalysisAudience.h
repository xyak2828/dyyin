// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
@class DyyinLAGiftLedger;
DyyinLAGiftLedger *DyyinLARoomGifts(UIView *sheet, NSString *room);
void DyyinLAInstallAudienceHooks(void);

NSDictionary *DyyinLAAudienceContext(UIView *sheet, NSString *expectedRoom);

NSDictionary *DyyinLAAudienceContextForWindow(UIWindow *window, NSString *expectedRoom);
