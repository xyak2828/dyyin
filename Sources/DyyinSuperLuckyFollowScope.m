// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinSuperLuckyFollowScope.h"
#include <ctype.h>
#include <math.h>
static NSString *const DyyinSLTaskContextKey=@"dyyin.superLucky.taskContext";
NSDictionary *DyyinSLTaskContext(void) {
    return [NSThread.currentThread.threadDictionary objectForKey:DyyinSLTaskContextKey];
}
id DyyinSLPushTaskContext(NSDictionary *context) {
    id previous=DyyinSLTaskContext();
#if !__has_feature(objc_arc)
    previous=[[previous retain] autorelease];
#endif
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    if (context) [thread setObject:context forKey:DyyinSLTaskContextKey];
    else [thread removeObjectForKey:DyyinSLTaskContextKey];
    return previous;
}
void DyyinSLRestoreTaskContext(id previous) { DyyinSLPushTaskContext(previous); }
