// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

typedef void (^DyyinSeatPKVisitor)(UIView *seat, UIView *gift, UIView *name, id participant,
                                   CGRect seatBounds, NSArray<UIView *> *avoidViews);

FOUNDATION_EXPORT void DyyinSeatPKInstall(void);
FOUNDATION_EXPORT void DyyinSeatPKEnumerate(UIViewController *owner, NSString *viewingRoomID, DyyinSeatPKVisitor emit);
