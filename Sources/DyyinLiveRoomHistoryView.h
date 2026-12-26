// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

@interface DyyinLiveRoomHistoryViewV103 : UIViewController
@property(nonatomic,copy) void (^retryAction)(void);
@property(nonatomic,copy) void (^backAction)(void);
- (void)showStatus:(NSString *)message loading:(BOOL)loading canRetry:(BOOL)canRetry;
- (void)captureTransitionFromView:(UIView *)view;
- (void)prepareReturnTransitionFromView:(UIView *)view;
- (void)showPreparedReturnTransition;
- (void)finishTransitionAnimated:(BOOL)animated;
@end
