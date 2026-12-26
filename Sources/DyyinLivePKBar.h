// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

@interface DyyinLivePKBarV103 : NSObject
- (instancetype)initWithHost:(UIViewController *)host room:(NSString *)room anchor:(NSString *)anchor;
- (void)updateAnchor:(NSString *)anchor;
- (void)refresh;
- (void)stop;
@end

FOUNDATION_EXPORT UIView *DyyinSeatPKTrack(UIViewController *host, NSString *room);
FOUNDATION_EXPORT BOOL DyyinSeatIsSplitTrack(UIView *view, UIView *root);
FOUNDATION_EXPORT NSDictionary *DyyinLivePKBarDiagnosticSnapshot(NSString *room);
FOUNDATION_EXPORT NSDictionary *DyyinLivePKRoomHint(UIViewController *host, NSString *room, NSDictionary *row);
