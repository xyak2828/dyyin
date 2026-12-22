// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSString *DyyinLiveGuestNormalizeTTWID(NSString *input);

FOUNDATION_EXPORT NSString *DyyinGuestCookieCandidate(NSArray<NSHTTPCookie *> *cookies, NSDate *now, BOOL *rejected);
FOUNDATION_EXPORT NSURL *DyyinGuestURL(id value);
FOUNDATION_EXPORT BOOL DyyinGuestEndpoint(id value);
NSString *DyyinGuestRequestRoomID(id value, id params);
FOUNDATION_EXPORT NSDictionary *DyyinGuestHeaders(id headers, NSString *cookie);
FOUNDATION_EXPORT id DyyinGuestParams(id params);
FOUNDATION_EXPORT id DyyinGuestCleanURL(id value);
FOUNDATION_EXPORT id DyyinGuestCleanBody(id body, id headers);

FOUNDATION_EXPORT id DyyinGuestRequestParams(id params, id url);
FOUNDATION_EXPORT id DyyinGuestRequestBody(id body, id headers, id url);
