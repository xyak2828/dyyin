// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString *DyyinAvatarURL(id value);
FOUNDATION_EXPORT void DyyinLoadAvatar(UIImageView *view, NSString *url, NSString *identity);
FOUNDATION_EXPORT void DyyinLoadCurrentAccountAvatar(UIImageView *view);
FOUNDATION_EXPORT void DyyinGetCurrentAccountProfile(void (^completion)(NSDictionary *profile));
FOUNDATION_EXPORT NSDictionary *DyyinProfileFromUser(id user);
FOUNDATION_EXPORT void DyyinGetLocalUserProfile(NSString *account, NSString *uid, void (^completion)(NSDictionary *profile));

FOUNDATION_EXPORT NSArray *DyyinAvatarURLs(id value);
FOUNDATION_EXPORT void DyyinLoadAvatarURLs(UIImageView *view, NSArray *urls, NSString *identity);
