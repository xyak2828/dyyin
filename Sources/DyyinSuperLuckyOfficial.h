// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT BOOL DyyinSLOpenOfficialEntry(UIView *entry, UIViewController *host, NSString *room);

FOUNDATION_EXPORT BOOL DyyinSLOPerformBoundTask(UIView *page, UIViewController *host, NSString *room, NSString *label);

typedef NS_ENUM(NSInteger, DyyinSLRoomFollowResult) {
    DyyinSLRoomFollowUnavailable = 0,
    DyyinSLRoomFollowAlreadySatisfied = 1,
    DyyinSLRoomFollowDispatched = 2,
};

FOUNDATION_EXPORT DyyinSLRoomFollowResult DyyinSLFollowCurrentRoomOwner(UIView *roomView, NSString *ownerID);
NS_ASSUME_NONNULL_END
