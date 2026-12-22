// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *DyyinLiveEntryScaleKey(NSString *identifier);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinLiveEntryAppearanceItems(void);
FOUNDATION_EXPORT BOOL DyyinPickLiveEntryIcon(UIViewController *source, BOOL fromFiles,
    void (^ _Nullable completion)(NSString * _Nullable encodedIcon, NSString * _Nullable message));

NS_ASSUME_NONNULL_END
