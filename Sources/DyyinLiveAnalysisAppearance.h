// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"
#import "DyyinLiveAnalysisAppearancePolicy.h"
FOUNDATION_EXPORT NSString *const DyyinLAPanelPreferenceKey;
FOUNDATION_EXPORT DyyinLAPanelStyle DyyinLAPanelReadStyle(id value);
FOUNDATION_EXPORT NSDictionary *DyyinLAPanelStoreStyle(DyyinLAPanelStyle style);
FOUNDATION_EXPORT CGFloat DyyinLAPanelContentScale(UIView *view);
FOUNDATION_EXPORT UIViewController *DyyinLiveAnalysisAppearanceController(void);

@interface DyyinLAPanelCanvasV103 : UIView
- (instancetype)initWithContent:(UIView *)content;
@property(nonatomic) DyyinLAPanelStyle style;
@property(nonatomic) CGPoint normalizedPosition;
@property(nonatomic,copy) dispatch_block_t outsideAction;
@property(nonatomic,copy) void (^positionChanged)(CGPoint position);
@end
