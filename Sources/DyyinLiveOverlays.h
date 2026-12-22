// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, DyyinLiveOverlayRole) {
    DyyinLiveOverlayRoleNone = -1,
    DyyinLiveOverlayRoleIdentity = 0,
    DyyinLiveOverlayRoleLuckyBag = 1,
    DyyinLiveOverlayRoleRedEnvelope = 2,
    DyyinLiveOverlayRoleSuperLucky = 3,
    DyyinLiveOverlayRoleAnalysis = 4,
};

FOUNDATION_EXPORT CGRect DyyinLiveOverlayDefaultFrame(DyyinLiveOverlayRole role, UIView *parent, CGSize size);

FOUNDATION_EXPORT CGRect DyyinLiveOverlayAvoidOverlap(UIView *entry, CGRect proposed);

FOUNDATION_EXPORT BOOL DyyinLiveOverlaysHidden(id hostOrParent);

FOUNDATION_EXPORT NSNotificationName const DyyinLiveOverlaysVisibilityDidChangeNotification;

FOUNDATION_EXPORT void DyyinLiveOverlaysRefresh(UIViewController *host, NSString *roomID);
FOUNDATION_EXPORT void DyyinLiveOverlaysDeactivate(UIViewController *host);
FOUNDATION_EXPORT BOOL DyyinLiveOverlayTouchAllowed(UIViewController *host, UITouch *touch);

FOUNDATION_EXPORT void DyyinLiveAssistantPanelRegister(UIViewController *panel, UIViewController *host);
FOUNDATION_EXPORT BOOL DyyinLiveAssistantPanelMatches(UIViewController *panel, UIViewController *host);
FOUNDATION_EXPORT BOOL DyyinLiveAssistantPanelIsPresented(UIViewController *host);
FOUNDATION_EXPORT BOOL DyyinLiveAssistantPresentationBlocksAutomation(UIViewController *host);
