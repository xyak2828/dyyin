// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT void DyyinInstallListClear(void);
FOUNDATION_EXPORT UIViewController *DyyinListClearSettingsController(void);
FOUNDATION_EXPORT void DyyinResetListClear(void);

FOUNDATION_EXPORT NSNotificationName const DyyinListClearChangedNotification;
FOUNDATION_EXPORT NSDictionary *DyyinListCollectionTaskState(void);
typedef NS_ENUM(NSUInteger, DyyinListCollectionScope) {
    DyyinListCollectionAll, DyyinListCollectionUnclassified, DyyinListCollectionFolders
};
FOUNDATION_EXPORT BOOL DyyinListStartCollectionClear(NSArray *folders, DyyinListCollectionScope scope, UIViewController *source);
FOUNDATION_EXPORT void DyyinListShowClearTask(UIViewController *source);
FOUNDATION_EXPORT void DyyinListStopCollectionClear(void);
