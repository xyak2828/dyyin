// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN
@interface DyyinREWebPage : NSObject
@property(nonatomic, weak, readonly, nullable) WKWebView *webView;
@property(nonatomic, copy, readonly) NSString *box, *room, *text, *conditionText;
@property(nonatomic, copy, readonly) NSString *fingerprint, *documentToken, *reason, *errorText;
@property(nonatomic, copy, readonly) NSArray<NSString *> *texts;
@property(nonatomic, readonly) BOOL identified, complete, blocked;
@property(nonatomic, readonly) NSUInteger targets;
@end

FOUNDATION_EXPORT WKWebView * _Nullable DyyinREFindWebView(UIView * _Nullable root);

FOUNDATION_EXPORT void DyyinREReadWebPage(WKWebView * _Nullable webView,
    NSString *box, NSString *room, void (^completion)(DyyinREWebPage *page));

FOUNDATION_EXPORT void DyyinREClaimWebPage(DyyinREWebPage *page, void (^completion)(BOOL delivered));

FOUNDATION_EXPORT void DyyinREConfirmTicket(DyyinREWebPage *page, void (^completion)(BOOL delivered));

FOUNDATION_EXPORT void DyyinRECancelWebPage(DyyinREWebPage *page);
NS_ASSUME_NONNULL_END
