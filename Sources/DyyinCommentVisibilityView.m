// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCommentVisibilityView.h"
#import "DyyinCore.h"
#import "DyyinToastPreferences.h"

static BOOL (^DyyinLastCommentToastCurrent)(void);
void DyyinDismissStaleCommentVisibilityToast(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (DyyinLastCommentToastCurrent && !DyyinLastCommentToastCurrent()) {
            DyyinLastCommentToastCurrent = nil;
            DyyinDismissToast(@"commentVisibility");
        }
    });
}
void DyyinShowCommentVisibilityToast(NSString *message, UIWindow *window, BOOL (^isCurrent)(void), dispatch_block_t didShow) {
    if (!window || !message.length || !isCurrent || !isCurrent()) return;
    DyyinLastCommentToastCurrent = [isCurrent copy];
    DyyinShowToastInWindow(@"commentVisibility", message, window, isCurrent, ^{
        if (didShow && isCurrent() && DyyinToastEnabledForChannel(@"commentVisibility", message)) didShow();
    });
}
