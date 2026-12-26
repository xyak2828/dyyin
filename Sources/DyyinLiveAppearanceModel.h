// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSString *const DyyinLiveAppearancePreferencesKey;
FOUNDATION_EXPORT NSString *const DyyinLiveAppearanceAlignmentKey;
FOUNDATION_EXPORT NSString *const DyyinLiveAppearanceOrderKey;
FOUNDATION_EXPORT NSString *const DyyinLiveAppearanceScaleKey;
FOUNDATION_EXPORT const double DyyinLiveAppearanceMinimumScale;
FOUNDATION_EXPORT const double DyyinLiveAppearanceMaximumScale;

typedef NS_ENUM(NSInteger, DyyinLiveAppearanceAlignment) {
    DyyinLiveAppearanceAlignmentLeft,
    DyyinLiveAppearanceAlignmentCenter,
    DyyinLiveAppearanceAlignmentRight
};
typedef NS_ENUM(NSInteger, DyyinLiveAppearanceOrder) {
    DyyinLiveAppearanceViewersFirst,
    DyyinLiveAppearanceDurationFirst
};
typedef struct {
    DyyinLiveAppearanceAlignment alignment;
    DyyinLiveAppearanceOrder order;
    double scale;
} DyyinLiveAppearance;
typedef struct { double width, height; } DyyinLiveAppearanceSize;
typedef struct { double x, y, width, height; } DyyinLiveAppearanceRect;
typedef struct {
    BOOL fits, showsViewers, showsDuration;
    DyyinLiveAppearanceSize size;
    DyyinLiveAppearanceRect viewers, duration;
} DyyinLiveAppearanceLayout;

FOUNDATION_EXPORT DyyinLiveAppearance DyyinLiveAppearanceDefault(void);
FOUNDATION_EXPORT double DyyinLiveAppearanceClampScale(double scale);
FOUNDATION_EXPORT DyyinLiveAppearance DyyinLiveAppearanceNormalize(DyyinLiveAppearance appearance);
FOUNDATION_EXPORT DyyinLiveAppearance DyyinLiveAppearanceFromStoredValue(id _Nullable value);
FOUNDATION_EXPORT NSDictionary<NSString *, id> *DyyinLiveAppearanceStoredValue(DyyinLiveAppearance appearance);
FOUNDATION_EXPORT DyyinLiveAppearanceSize DyyinLiveAppearanceCapsuleSize(double measuredTextWidth, double scale);

FOUNDATION_EXPORT DyyinLiveAppearanceLayout DyyinLiveAppearanceComputeLayout(
    DyyinLiveAppearance appearance, DyyinLiveAppearanceSize viewers, DyyinLiveAppearanceSize duration,
    BOOL showsViewers, BOOL showsDuration, DyyinLiveAppearanceSize available);

@interface DyyinLiveAppearanceDraftV103 : NSObject {
    DyyinLiveAppearance _appearance;
    BOOL _finished;
}
@property(nonatomic) DyyinLiveAppearance appearance;
@property(nonatomic, readonly, getter=isFinished) BOOL finished;
- (instancetype)initWithStoredValue:(id _Nullable)value;
- (nullable NSDictionary<NSString *, id> *)commit;
- (void)cancel;
@end

NS_ASSUME_NONNULL_END
