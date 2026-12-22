// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class UIViewController;

FOUNDATION_EXPORT NSString *const DyyinToastEnabledKey;

FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinToastCategories(void);
FOUNDATION_EXPORT NSDictionary<NSString *, NSNumber *> *DyyinToastDefaultValues(void);
FOUNDATION_EXPORT NSString *DyyinToastCategoryForChannel(NSString *channel, NSString *message);
FOUNDATION_EXPORT NSString *DyyinToastPreferenceKeyForChannel(NSString *channel, NSString *message);

FOUNDATION_EXPORT BOOL DyyinToastAllowedByPreferences(NSDictionary *preferences, NSString *channel, NSString *message);
FOUNDATION_EXPORT BOOL DyyinToastEnabledForChannel(NSString *channel, NSString *message);
FOUNDATION_EXPORT UIViewController *DyyinToastSettingsController(void);

FOUNDATION_EXPORT void DyyinRefreshToastVisibility(void);
