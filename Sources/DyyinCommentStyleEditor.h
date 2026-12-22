// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSAttributedString *DyyinCommentStylePreview(NSString *sample, NSArray *rules, BOOL enabled);
FOUNDATION_EXPORT void DyyinPresentCommentSymbolEditor(UIViewController *source, NSUInteger index);
FOUNDATION_EXPORT NSAttributedString *DyyinCommentPresetStylePreview(NSString *sample, NSInteger type, NSString *pattern);
FOUNDATION_EXPORT void DyyinPresentCommentPresetTypePicker(UIViewController *source);

FOUNDATION_EXPORT void DyyinPresentCommentSortAppearanceEditor(UIViewController *source);
