// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

NSArray<NSString *> *DyyinCommentToolbarOrder(void);
NSArray<NSString *> *DyyinCommentToolbarHidden(void);
NSString *DyyinCommentToolbarTitle(NSString *identifier);
void DyyinLayoutAICommentToolbar(UIView *middle, UIButton *aiButton);
void DyyinRestoreAICommentToolbar(UIView *middle);
BOOL DyyinCommentToolbarHidesAvailableSend(UIControl *send);
