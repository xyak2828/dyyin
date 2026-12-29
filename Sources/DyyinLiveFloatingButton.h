// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"
#import "DyyinLiveOverlays.h"

@interface DyyinLiveFloatingButton : UIControl
@property(nonatomic,copy) NSString *positionKey;
@property(nonatomic) CGPoint defaultPosition;

@property(nonatomic) DyyinLiveOverlayRole overlayRole;
@property(nonatomic,strong,readonly) UIImageView *symbol;
@property(nonatomic,strong,readonly) UILabel *detail;
@property(nonatomic) BOOL busy;
- (void)fitInParent;
- (void)refreshGlassStyle;
@end

// 悬浮入口风格：original 原版 / liquid 液态玻璃 / clear 清透玻璃 / dark 深色玻璃 / light 浅色玻璃
FOUNDATION_EXPORT NSString *DyyinLiveEntryGlassStyle(void);
// 胶囊字体颜色：nil=跟随风格（现有逻辑），非 nil 时全部胶囊文字统一用此色。
FOUNDATION_EXPORT UIColor *DyyinCapsuleTextColor(void);
// 给任意胶囊/面板套玻璃材质，返回是否玻璃生效；original 时恢复原背景。
FOUNDATION_EXPORT BOOL DyyinApplyLiveEntryGlass(UIView *view, CGFloat cornerRadius);
