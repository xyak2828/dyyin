// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveAppearanceModel.h"
#import <math.h>

NSString *const DyyinLiveAppearancePreferencesKey = @"liveInfo.cardAppearance";
NSString *const DyyinLiveAppearanceAlignmentKey = @"alignment";
NSString *const DyyinLiveAppearanceOrderKey = @"order";
NSString *const DyyinLiveAppearanceScaleKey = @"scale";
const double DyyinLiveAppearanceMinimumScale = .75;
const double DyyinLiveAppearanceMaximumScale = 1.5;

DyyinLiveAppearance DyyinLiveAppearanceDefault(void) {
    return (DyyinLiveAppearance){DyyinLiveAppearanceAlignmentCenter, DyyinLiveAppearanceViewersFirst, 1};
}
double DyyinLiveAppearanceClampScale(double scale) {
    return isfinite(scale) ? fmin(DyyinLiveAppearanceMaximumScale, fmax(DyyinLiveAppearanceMinimumScale, scale)) : 1;
}
DyyinLiveAppearance DyyinLiveAppearanceNormalize(DyyinLiveAppearance appearance) {
    if (appearance.alignment < DyyinLiveAppearanceAlignmentLeft || appearance.alignment > DyyinLiveAppearanceAlignmentRight)
        appearance.alignment = DyyinLiveAppearanceAlignmentCenter;
    if (appearance.order != DyyinLiveAppearanceViewersFirst && appearance.order != DyyinLiveAppearanceDurationFirst)
        appearance.order = DyyinLiveAppearanceViewersFirst;
    appearance.scale = DyyinLiveAppearanceClampScale(appearance.scale);
    return appearance;
}
DyyinLiveAppearance DyyinLiveAppearanceFromStoredValue(id value) {
    DyyinLiveAppearance appearance = DyyinLiveAppearanceDefault();
    if (![value isKindOfClass:NSDictionary.class]) return appearance;
    id alignment = [value objectForKey:DyyinLiveAppearanceAlignmentKey];
    if ([alignment isKindOfClass:NSString.class]) {
        if ([alignment isEqualToString:@"left"]) appearance.alignment = DyyinLiveAppearanceAlignmentLeft;
        else if ([alignment isEqualToString:@"right"]) appearance.alignment = DyyinLiveAppearanceAlignmentRight;
    }
    id order = [value objectForKey:DyyinLiveAppearanceOrderKey];
    if ([order isKindOfClass:NSString.class] && [order isEqualToString:@"durationFirst"])
        appearance.order = DyyinLiveAppearanceDurationFirst;
    id scale = [value objectForKey:DyyinLiveAppearanceScaleKey];
    if ([scale isKindOfClass:NSNumber.class]) appearance.scale = [scale doubleValue];
    return DyyinLiveAppearanceNormalize(appearance);
}
NSDictionary<NSString *, id> *DyyinLiveAppearanceStoredValue(DyyinLiveAppearance appearance) {
    appearance = DyyinLiveAppearanceNormalize(appearance);
    NSString *alignment = appearance.alignment == DyyinLiveAppearanceAlignmentLeft ? @"left" :
        appearance.alignment == DyyinLiveAppearanceAlignmentRight ? @"right" : @"center";
    return @{DyyinLiveAppearanceAlignmentKey: alignment,
             DyyinLiveAppearanceOrderKey: appearance.order == DyyinLiveAppearanceDurationFirst ? @"durationFirst" : @"viewersFirst",
             DyyinLiveAppearanceScaleKey: @(appearance.scale)};
}
DyyinLiveAppearanceSize DyyinLiveAppearanceCapsuleSize(double measuredTextWidth, double scale) {
    scale = DyyinLiveAppearanceClampScale(scale);
    if (!isfinite(measuredTextWidth) || measuredTextWidth < 0) measuredTextWidth = 0;
    return (DyyinLiveAppearanceSize){fmin(294 * scale, fmax(18 * scale, ceil(measuredTextWidth)) + 34 * scale), 28 * scale};
}
static BOOL DyyinLiveAppearanceValidSize(DyyinLiveAppearanceSize size) {
    return isfinite(size.width) && isfinite(size.height) && size.width > 0 && size.height > 0;
}
DyyinLiveAppearanceLayout DyyinLiveAppearanceComputeLayout(
    DyyinLiveAppearance appearance, DyyinLiveAppearanceSize viewers, DyyinLiveAppearanceSize duration,
    BOOL showsViewers, BOOL showsDuration, DyyinLiveAppearanceSize available) {
    DyyinLiveAppearanceLayout empty = {0};
    if ((!showsViewers && !showsDuration) || !DyyinLiveAppearanceValidSize(available) ||
        (showsViewers && !DyyinLiveAppearanceValidSize(viewers)) ||
        (showsDuration && !DyyinLiveAppearanceValidSize(duration))) return empty;
    appearance = DyyinLiveAppearanceNormalize(appearance);

    if (available.width < 52 * appearance.scale) return empty;
    if (!showsViewers) viewers = (DyyinLiveAppearanceSize){0, 0};
    if (!showsDuration) duration = (DyyinLiveAppearanceSize){0, 0};
    double gap = showsViewers && showsDuration ? 6 * appearance.scale : 0;
    double height = viewers.height + duration.height + gap;
    if (!isfinite(height) || height > available.height) return empty;
    double width = fmin(available.width, fmax(viewers.width, duration.width));
    viewers.width = fmin(viewers.width, width);
    duration.width = fmin(duration.width, width);
    double alignment = appearance.alignment == DyyinLiveAppearanceAlignmentLeft ? 0 :
        appearance.alignment == DyyinLiveAppearanceAlignmentRight ? 1 : .5;
    DyyinLiveAppearanceLayout layout = {0};
    layout.fits = YES;
    layout.showsViewers = showsViewers;
    layout.showsDuration = showsDuration;
    layout.size = (DyyinLiveAppearanceSize){width, height};
    if (showsViewers) layout.viewers = (DyyinLiveAppearanceRect){
        (width - viewers.width) * alignment,
        appearance.order == DyyinLiveAppearanceDurationFirst && showsDuration ? duration.height + gap : 0,
        viewers.width, viewers.height};
    if (showsDuration) layout.duration = (DyyinLiveAppearanceRect){
        (width - duration.width) * alignment,
        appearance.order == DyyinLiveAppearanceViewersFirst && showsViewers ? viewers.height + gap : 0,
        duration.width, duration.height};
    return layout;
}

@implementation DyyinLiveAppearanceDraftV103
- (instancetype)init { return [self initWithStoredValue:nil]; }
- (instancetype)initWithStoredValue:(id)value {
    if ((self = [super init])) _appearance = DyyinLiveAppearanceFromStoredValue(value);
    return self;
}
- (DyyinLiveAppearance)appearance { return _appearance; }
- (void)setAppearance:(DyyinLiveAppearance)appearance {
    if (!_finished) _appearance = DyyinLiveAppearanceNormalize(appearance);
}
- (BOOL)isFinished { return _finished; }
- (NSDictionary<NSString *, id> *)commit {
    if (_finished) return nil;
    _finished = YES;
    return DyyinLiveAppearanceStoredValue(_appearance);
}
- (void)cancel { _finished = YES; }
@end
