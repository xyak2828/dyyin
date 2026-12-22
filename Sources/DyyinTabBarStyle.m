// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinTabBarStyle.h"
#import "DyyinCore.h"
#import <math.h>

static char DyyinTabBarFrostKey;
NSUInteger DyyinTabBarStyleMode(void) {
    double value=DyyinNumber(@"playback.tabBarStyle");
    return isfinite(value) && (value==1 || value==2) ? (NSUInteger)value : 0;
}
void DyyinApplyTabBarStyle(UIView *bar,NSUInteger mode) {
    if (!NSThread.isMainThread || ![bar isKindOfClass:NSClassFromString(@"AWENormalModeTabBar")]) return;
    UIVisualEffectView *frost=objc_getAssociatedObject(bar,&DyyinTabBarFrostKey);
    if (mode!=2) {
        [frost removeFromSuperview];
        objc_setAssociatedObject(bar,&DyyinTabBarFrostKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!frost) {
        frost=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        frost.userInteractionEnabled=NO; frost.isAccessibilityElement=NO;
        frost.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        frost.clipsToBounds=YES;
        objc_setAssociatedObject(bar,&DyyinTabBarFrostKey,frost,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    frost.frame=bar.bounds;
    if (frost.superview!=bar) [bar insertSubview:frost atIndex:0];
    else [bar sendSubviewToBack:frost];
}
