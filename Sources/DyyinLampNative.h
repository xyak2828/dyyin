// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT NSDictionary *DyyinLampNativeContext(UIViewController *owner,NSString *room);
FOUNDATION_EXPORT NSDictionary *DyyinLampNativePrepare(NSDictionary *context,NSDictionary *snapshot,NSDictionary *task);

FOUNDATION_EXPORT BOOL DyyinLampNativeSend(NSDictionary *context,NSDictionary *prepared,void (^completion)(BOOL,id,NSError *));
FOUNDATION_EXPORT BOOL DyyinLampNativeWallet(void (^completion)(id,NSError *));
FOUNDATION_EXPORT void DyyinLampNativeRefreshWallet(void);
FOUNDATION_EXPORT BOOL DyyinLampNativeObserve(void);
FOUNDATION_EXPORT BOOL DyyinLampNativeFollowed(NSDictionary *context);
FOUNDATION_EXPORT unsigned long DyyinLampNativeMutation(void);
FOUNDATION_EXPORT BOOL DyyinLampNativeBusy(void);
FOUNDATION_EXPORT NSDictionary *DyyinLampNativeCheck(NSDictionary *context,NSDictionary *snapshot,NSDictionary *task);
FOUNDATION_EXPORT NSString *DyyinLampNativeIssueText(NSString *reason);
FOUNDATION_EXPORT NSString *DyyinLampNativeLastIssue(void);
FOUNDATION_EXPORT NSDictionary *DyyinLampNativeLastPreparation(void);
