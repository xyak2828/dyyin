// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSURL *DyyinArchiveDirectory(NSString *component);
FOUNDATION_EXPORT NSURL *DyyinPrepareArchiveDirectory(NSURL *support, NSString *component, NSError **error);
FOUNDATION_EXPORT NSString *DyyinArchiveMediaPath(NSString *path);
FOUNDATION_EXPORT NSUserDefaults *DyyinCreatePreferences(void);
