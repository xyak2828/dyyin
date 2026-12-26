// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveInfo.h"

FOUNDATION_EXPORT NSDictionary *DyyinCurrentLiveClockStyle(void);
FOUNDATION_EXPORT NSDictionary *DyyinNormalizeLiveClockStyle(id value);
FOUNDATION_EXPORT void DyyinPresentLiveClockStyle(UIViewController *source);

@interface DyyinLiveClockBadgeV103 : UIView
- (void)applyStyle:(NSDictionary *)style digits:(NSString *)digits;
@end