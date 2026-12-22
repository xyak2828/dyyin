// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"
#import "DyyinLiveEntryDock.h"

FOUNDATION_EXPORT BOOL DyyinLiveEntryHidden(UIControl *entry, BOOL requestedHidden, NSString *identifier, UIImage *icon, NSString *detail);
FOUNDATION_EXPORT void DyyinLiveEntryRefresh(UIControl *entry);
FOUNDATION_EXPORT void DyyinLiveEntriesRefresh(UIViewController *host, NSString *roomID);
FOUNDATION_EXPORT BOOL DyyinLiveClockIsCollected(void);
FOUNDATION_EXPORT void DyyinLiveEntriesClockReady(void);
FOUNDATION_EXPORT void DyyinLiveEntriesUpdateClock(UIViewController *host, NSString *roomID, NSString *digits);
FOUNDATION_EXPORT BOOL DyyinLiveEntriesMenuVisible(UIViewController *host);
FOUNDATION_EXPORT void DyyinLiveEntriesDeactivate(UIViewController *host);
FOUNDATION_EXPORT CGFloat DyyinLiveEntryOpacity(void);
FOUNDATION_EXPORT CGFloat DyyinLiveEntryIconScale(NSString *identifier);
FOUNDATION_EXPORT NSString *DyyinLiveEntryIconKey(NSString *identifier);
FOUNDATION_EXPORT NSString *DyyinLiveEntryTransparentKey(NSString *identifier);
FOUNDATION_EXPORT UIImage *DyyinLiveEntryCustomizedIcon(NSString *identifier, UIImage *fallback);
FOUNDATION_EXPORT BOOL DyyinLiveEntryTransparent(NSString *identifier);
FOUNDATION_EXPORT NSString *DyyinLiveEntryHideTextKey(NSString *identifier);
FOUNDATION_EXPORT BOOL DyyinLiveEntryTextHidden(NSString *identifier);
FOUNDATION_EXPORT BOOL DyyinLiveEntryApplyAppearance(UIView *entry, NSString *identifier);
FOUNDATION_EXPORT void DyyinLiveEntryLayoutIcon(UIImageView *symbol, UIImage *customIcon, CGRect frame, BOOL hidden);
FOUNDATION_EXPORT void DyyinLiveEntryRefreshPlayback(UIImageView *symbol);
FOUNDATION_EXPORT CGRect DyyinLiveEntrySnap(CGRect frame, CGRect available);
FOUNDATION_EXPORT void DyyinResetLiveEntryPositions(void);
