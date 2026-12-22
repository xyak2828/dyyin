// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT UIButton *DyyinCreateCommentSortButton(void);
FOUNDATION_EXPORT void DyyinApplyCommentSortAppearance(UIButton *button, NSString *mode);
FOUNDATION_EXPORT UIImage *DyyinCommentSortSymbol(NSString *name);
FOUNDATION_EXPORT UIImage *DyyinCommentSortIcon(void);
FOUNDATION_EXPORT BOOL DyyinCommentSortSaveIconData(NSData *data, NSError **error);
FOUNDATION_EXPORT void DyyinCommentSortResetIcon(void);
FOUNDATION_EXPORT void DyyinCommentSortInvalidateAppearance(void);

FOUNDATION_EXPORT UIImage *DyyinCommentSortIconForStyle(UIUserInterfaceStyle style);
FOUNDATION_EXPORT BOOL DyyinCommentSortHasCustomIconForStyle(UIUserInterfaceStyle style);
FOUNDATION_EXPORT UIImage *DyyinCommentSortDecodeCropSource(NSData *data);
FOUNDATION_EXPORT BOOL DyyinCommentSortSaveIconDataForStyle(NSData *data, UIUserInterfaceStyle style, NSError **error);
FOUNDATION_EXPORT BOOL DyyinCommentSortTransparentForStyle(UIUserInterfaceStyle style);
FOUNDATION_EXPORT void DyyinCommentSortSetTransparentForStyle(BOOL transparent, UIUserInterfaceStyle style);
FOUNDATION_EXPORT void DyyinCommentSortResetAppearanceForStyle(UIUserInterfaceStyle style);
FOUNDATION_EXPORT void DyyinCommentSortResetAllAppearance(void);
