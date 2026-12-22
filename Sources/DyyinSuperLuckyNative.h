// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
typedef void (^DyyinSLNativeResponse)(NSDictionary * _Nullable response, NSError * _Nullable error);
typedef void (^DyyinSLNativeActionResponse)(BOOL success, NSError * _Nullable error);

FOUNDATION_EXPORT NSString * _Nullable DyyinSLNativeRoomTitle(UIViewController * _Nullable host);
FOUNDATION_EXPORT BOOL DyyinSLNativeOfficialPageURL(id value);
FOUNDATION_EXPORT NSDictionary * _Nullable DyyinSLNativeTaskContext(UIViewController *host, NSString *roomID, NSString *accountID);
FOUNDATION_EXPORT BOOL DyyinSLNativeEntryHasActivity(UIView *entry, NSString *roomID);
FOUNDATION_EXPORT id _Nullable DyyinSLNativeGroupFragment(UIViewController *host, NSString *roomID);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinSLNativeSeeds(UIViewController *host, UIView * _Nullable entry, NSString *roomID);
FOUNDATION_EXPORT BOOL DyyinSLNativeRequest(UIViewController *host, NSString *roomID, NSDictionary *seed,
    NSString *operation, NSDictionary * _Nullable body, DyyinSLNativeResponse completion);
FOUNDATION_EXPORT BOOL DyyinSLNativeWatchHandoff(UIViewController *host, NSString *roomID, NSDictionary *seed, NSDictionary *body, DyyinSLNativeResponse completion);
FOUNDATION_EXPORT BOOL DyyinSLNativeComment(UIViewController *host, NSString *roomID, NSString *text,
    DyyinSLNativeActionResponse completion);
FOUNDATION_EXPORT NSDictionary *DyyinSLNativeReminderOwner(UIViewController *host, NSString *room);
NS_ASSUME_NONNULL_END
