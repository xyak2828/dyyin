// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"

FOUNDATION_EXPORT void DyyinLiveEntryDockConfigure(UIControl *entry, NSString *identifier);
FOUNDATION_EXPORT void DyyinLiveEntryDockRefresh(UIControl *entry);
FOUNDATION_EXPORT void DyyinLiveEntryPlace(UIControl *entry, CGRect frame, BOOL animated);
FOUNDATION_EXPORT void DyyinLiveEntryInteract(UIControl *entry, BOOL interacting);
FOUNDATION_EXPORT void DyyinLiveEntryKeepAwake(UIControl *entry, BOOL awake);
FOUNDATION_EXPORT CGRect DyyinLiveEntryRestingFrame(UIView *entry);
