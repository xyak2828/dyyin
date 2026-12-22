// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT NSNotificationName const DyyinLAWillInvalidateCredentialsNotification;
extern NSString *const DyyinLAUA;
NSUInteger DyyinLACredentialRevision(void);
BOOL DyyinLAAccountReady(void);
BOOL DyyinLAPublicAudienceReady(void);
void DyyinLAAccountTransition(BOOL switching);
void DyyinLARetryVisitorOnNextRequest(void);
void DyyinLAPrepareSession(void (^ready)(void));
NSString *DyyinLAVisitorID(void);

BOOL DyyinLAConfigureSession(NSURLSessionConfiguration *config, NSURL *destination, BOOL *hasLogin);
void DyyinLAAcceptSiteCookies(NSHTTPURLResponse *response, NSString *owner);
NSString *DyyinLACredentialSummary(BOOL authenticated);
void DyyinLAAcquireCredential(UIViewController *source, BOOL authenticated);
void DyyinLAClearCredential(BOOL authenticated);
