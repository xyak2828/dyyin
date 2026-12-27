// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import "DyyinLiveAppearanceModel.h"

@class DyyinLiveCapsule;
NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT DyyinLiveAppearance DyyinCurrentLiveAppearance(void);

FOUNDATION_EXPORT DyyinLiveAppearanceLayout DyyinMeasureLiveCapsules(
    DyyinLiveAppearance appearance, DyyinLiveCapsule * _Nullable viewers,
    DyyinLiveCapsule * _Nullable duration, CGSize availableSize);
FOUNDATION_EXPORT void DyyinApplyLiveCapsuleLayout(
    DyyinLiveAppearanceLayout layout, DyyinLiveCapsule * _Nullable viewers, DyyinLiveCapsule * _Nullable duration);

FOUNDATION_EXPORT UIViewController *DyyinLiveAppearanceController(void);

FOUNDATION_EXPORT void DyyinPresentLiveAppearanceEditor(UIViewController * _Nullable source);

NS_ASSUME_NONNULL_END
