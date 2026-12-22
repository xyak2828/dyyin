// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

BOOL DyyinBackupZipWrite(NSDictionary<NSString *,NSURL *> *files,NSURL *output,NSError **error);
NSDictionary<NSString *,NSData *> *DyyinBackupZipRead(NSURL *file,NSError **error);
NSString *DyyinBackupDigest(NSData *data);
BOOL DyyinBackupRelativePath(NSString *path);
