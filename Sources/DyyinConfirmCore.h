// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSUInteger, DyyinConfirmActionType) {
    DyyinConfirmActionLike,
    DyyinConfirmActionFavorite,
    DyyinConfirmActionFollow,
    DyyinConfirmActionCommentLike,
    DyyinConfirmActionCommentDislike,
    DyyinConfirmActionCount,
};

typedef NS_ENUM(NSUInteger, DyyinConfirmIntent) {
    DyyinConfirmIntentToggle,
    DyyinConfirmIntentAdd,
    DyyinConfirmIntentRemove,
};

FOUNDATION_EXPORT NSString *const DyyinConfirmLikeEnabledKey;
FOUNDATION_EXPORT NSString *const DyyinConfirmFavoriteEnabledKey;
FOUNDATION_EXPORT NSString *const DyyinConfirmFollowEnabledKey;
FOUNDATION_EXPORT NSString *const DyyinConfirmCommentLikeEnabledKey;
FOUNDATION_EXPORT NSString *const DyyinConfirmCommentDislikeEnabledKey;
FOUNDATION_EXPORT NSNotificationName const DyyinConfirmThemeDidChangeNotification;

FOUNDATION_EXPORT void DyyinConfirmEnsureDefaults(void);
FOUNDATION_EXPORT BOOL DyyinConfirmEnabled(DyyinConfirmActionType action);
FOUNDATION_EXPORT BOOL DyyinConfirmIsReplaying(DyyinConfirmActionType action);
FOUNDATION_EXPORT id DyyinConfirmRead(id object, NSString *key);
FOUNDATION_EXPORT UIWindow *DyyinConfirmActiveWindow(void);
FOUNDATION_EXPORT UIColor *DyyinConfirmAccent(DyyinConfirmActionType action);
FOUNDATION_EXPORT UIUserInterfaceStyle DyyinConfirmUserInterfaceStyle(void);

FOUNDATION_EXPORT void DyyinConfirmGuard(DyyinConfirmActionType action, DyyinConfirmIntent intent,
                                  id owner, id subject, dispatch_block_t operation,
                                  dispatch_block_t cancellation, dispatch_block_t confirmedUnfollow);
