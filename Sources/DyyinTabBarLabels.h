// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT void DyyinPrepareTabBarLabelsForLaunch(void);
FOUNDATION_EXPORT void DyyinInstallTabBarLabels(void);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinTabBarLabelItems(void);
FOUNDATION_EXPORT NSString *DyyinTabBarLabelNormalizeTitle(id value);
FOUNDATION_EXPORT void DyyinTabBarLabelSetRule(NSString *key, NSString *mode, NSString *title, NSString *originalTitle);
