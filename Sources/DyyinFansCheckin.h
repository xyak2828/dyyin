// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT NSNotificationName const DyyinFansCheckinChanged;
void DyyinStartFansCheckin(void);
NSDictionary *DyyinFansCheckinSnapshot(void);
BOOL DyyinFansCheckinRemoveMember(NSString *account,NSUInteger generation,NSString *uid);
BOOL DyyinFansCheckinSave(NSString *account,NSUInteger generation,NSArray *selected,NSInteger minutes,BOOL enabled);

void DyyinPresentFansCheckin(UIViewController *source);
NSString *DyyinFansCheckinGuide(void);
NSArray<NSArray<NSString *> *> *DyyinFansCheckinStages(void);

void DyyinFansCheckinObserveContext(id schema);

void DyyinFansRosterInstall(void);
void DyyinFansCheckinLearnRoster(NSString *account,NSUInteger generation,id url,id body);

void DyyinFansCheckinRefreshRoster(NSString *account,NSUInteger generation,void (^completion)(BOOL complete,NSString *message));
void DyyinFansCheckinCatchUp(NSString *account, NSUInteger generation);
