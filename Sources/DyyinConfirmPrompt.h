// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinConfirmCore.h"

@interface DyyinConfirmPromptV103 : UIView
+ (void)presentForAction:(DyyinConfirmActionType)action intent:(DyyinConfirmIntent)intent
                    name:(NSString *)name isComment:(BOOL)isComment
                decision:(void (^)(BOOL confirmed))decision;
+ (void)showStaleNotice;
@end
