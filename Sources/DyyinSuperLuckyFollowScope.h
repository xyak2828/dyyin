// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSDictionary *DyyinSLTaskContext(void);
FOUNDATION_EXPORT id DyyinSLPushTaskContext(NSDictionary *context);
FOUNDATION_EXPORT void DyyinSLRestoreTaskContext(id previous);
