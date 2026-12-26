// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class UIViewController, DyyinLiveRoomRouteV103;

FOUNDATION_EXPORT BOOL DyyinLiveToolsStealthActive(void);
FOUNDATION_EXPORT BOOL DyyinLiveToolsGuardAuthenticatedAction(NSString *action);

FOUNDATION_EXPORT BOOL DyyinLiveToolsHasOpenRoom(void);
FOUNDATION_EXPORT BOOL DyyinLiveToolsIsRoomVisible(NSString *roomID);
FOUNDATION_EXPORT BOOL DyyinLiveToolsOwnerIsCurrent(UIViewController *owner, NSString *roomID);

FOUNDATION_EXPORT void DyyinLiveToolsIdentityDidEnter(UIViewController *owner, BOOL guest);

FOUNDATION_EXPORT BOOL DyyinLiveToolsCanCloseRoom(UIViewController *owner);
FOUNDATION_EXPORT BOOL DyyinLiveToolsCanJumpToRoom(UIViewController *owner);
FOUNDATION_EXPORT DyyinLiveRoomRouteV103 *DyyinLiveToolsJumpToRoom(UIViewController *owner, NSDictionary *target);
