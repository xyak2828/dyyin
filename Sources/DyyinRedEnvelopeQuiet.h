// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

@interface DyyinREQuietSessionV103 : NSObject
@property(nonatomic, readonly, strong) UIViewController *controller;
@property(nonatomic, readonly, strong) UIView *rootView;
@property(nonatomic, readonly) BOOL stopped;
@property(nonatomic, readonly, copy) NSSet<NSString *> *seedBoxIDs;

@property(nonatomic, copy) BOOL(^manualValidation)(void);
+ (instancetype)beginWithHost:(UIViewController *)host room:(NSString *)room valid:(BOOL(^)(void))valid;
- (void)perform:(dispatch_block_t)open;

- (BOOL)openModernWithManager:(id)manager;

- (BOOL)openModernWithManager:(id)manager models:(NSArray *)models remaining:(NSDictionary<NSString *,NSNumber *> *)remaining;
- (BOOL)ownsView:(UIView *)view;
- (void)cancel;
@end
FOUNDATION_EXPORT void DyyinREInstallQuietHooks(void);
FOUNDATION_EXPORT void DyyinREQuietManualTakeover(void);

FOUNDATION_EXPORT BOOL DyyinREQuietBusinessOpening(id manager);

FOUNDATION_EXPORT void DyyinREQuietPerformManual(dispatch_block_t open);

FOUNDATION_EXPORT BOOL DyyinREQuietModernRouteReady(void);

FOUNDATION_EXPORT void DyyinREObserveOfficialContainer(id controller);
