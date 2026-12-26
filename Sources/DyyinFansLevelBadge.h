// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"

void DyyinInstallFansLevelBadge(void);
void DyyinPresentFansLevelStyle(UIViewController *source);
void DyyinFansRememberLevel(NSDictionary *person, NSNumber *level);
void DyyinFansResetProfileLevel(id owner);
void DyyinFansBindProfileLevel(id owner, NSDictionary *person);

@interface DyyinFansLevelLabelV103 : UILabel
- (void)configureLevel:(NSNumber *)level style:(NSDictionary *)style;
- (void)configureLevelPreview:(NSNumber *)level style:(NSDictionary *)style;
- (void)configureLoadingWithStyle:(NSDictionary *)style;
@end

NSDictionary *DyyinFansLevelStyle(void);

void DyyinFansReuseDisplayedLevel(NSDictionary *person);
