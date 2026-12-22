// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT void DyyinInstallDrawReminders(void);
FOUNDATION_EXPORT NSDictionary *DyyinDrawReminderOwner(id owner);
FOUNDATION_EXPORT void DyyinRememberDraw(NSString *kind, NSString *account, NSString *room, NSString *activity, NSString *prize, NSDictionary *owner, NSTimeInterval remaining);

FOUNDATION_EXPORT NSString *DyyinNavigateToLiveRoom(NSDictionary *target);
FOUNDATION_EXPORT BOOL DyyinLiveRoomRouteAvailable(NSDictionary *target);
