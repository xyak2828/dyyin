// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT void DyyinInstallLiveIdentityHooks(void);
FOUNDATION_EXPORT void DyyinLiveIdentityRefresh(UIViewController *owner, NSString *roomID);
FOUNDATION_EXPORT void DyyinLiveIdentityDeactivate(UIViewController *owner);
FOUNDATION_EXPORT void DyyinLiveIdentityDeactivateTemporarily(UIViewController *owner);
FOUNDATION_EXPORT void DyyinLiveIdentityPause(UIViewController *owner);
FOUNDATION_EXPORT BOOL DyyinLiveIdentityBlocksAutomation(void);
FOUNDATION_EXPORT BOOL DyyinLiveIdentityAutomaticActionsPaused(void);

FOUNDATION_EXPORT BOOL DyyinLiveIdentityBlocksAutomationForRoom(NSString *roomID);

FOUNDATION_EXPORT BOOL DyyinLiveIdentityGuestForRoom(NSString *roomID);
FOUNDATION_EXPORT BOOL DyyinLiveIdentitySetNextRoomGuest(NSString *roomID, BOOL guest);

FOUNDATION_EXPORT id DyyinLiveIdentityPrepareNextRoom(NSString *roomID, BOOL guest);
FOUNDATION_EXPORT void DyyinLiveIdentityCancelNextRoom(NSString *roomID, id token);

FOUNDATION_EXPORT void DyyinLiveIdentityAbandonNextRoom(NSString *roomID, id token);

FOUNDATION_EXPORT id DyyinLiveIdentityRetainPlaybackRoom(NSString *roomID, BOOL guest);
FOUNDATION_EXPORT void DyyinLiveIdentityReleasePlaybackRoom(id token);
FOUNDATION_EXPORT BOOL DyyinLiveIdentityHasRoom(NSString *roomID);
FOUNDATION_EXPORT void DyyinLiveIdentityForgetRoomID(NSString *roomID);
FOUNDATION_EXPORT void DyyinLiveIdentityAssociateRoom(id object, NSString *roomID);
FOUNDATION_EXPORT BOOL DyyinLiveIdentityGuestForObjects(id object, id context);

FOUNDATION_EXPORT void DyyinLiveIdentityPerformForRoom(NSString *roomID, BOOL guest, dispatch_block_t action);
