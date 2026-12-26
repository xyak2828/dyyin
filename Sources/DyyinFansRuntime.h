// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"
#import <Foundation/Foundation.h>

extern NSString * const DyyinFansName;
extern NSString * const DyyinFansVersionV103;
extern NSString * const DyyinFansPreferencesChanged;

id DyyinFansRead(id object, NSString *key);
id DyyinFansFirst(id object, NSArray<NSString *> *keys);
BOOL DyyinFansSet(id object, NSString *key, id value);
BOOL DyyinFansHas(id object, NSString *selector, const char *returns, const char *arguments);
id DyyinFansCall(id object, NSString *selector, NSArray *arguments);
NSString *DyyinFansString(id value);
NSNumber *DyyinFansInteger(id value);
BOOL DyyinFansUID(NSString *text);
BOOL DyyinFansSecUID(NSString *text);
BOOL DyyinFansEnabled(NSString *key);
NSError *DyyinFansError(NSInteger code, NSString *message);
NSString *DyyinFansAccount(void);
