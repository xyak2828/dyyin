// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSDictionary *DyyinLAAudienceProfileFields(NSDictionary *rank, NSDictionary *user);
FOUNDATION_EXPORT NSString *DyyinLAAudienceProfileRoute(NSDictionary *row);
FOUNDATION_EXPORT void DyyinLAAudienceOpenProfile(NSDictionary *row, UIView *sheet,
    BOOL (^isCurrent)(void), void (^completed)(BOOL));
