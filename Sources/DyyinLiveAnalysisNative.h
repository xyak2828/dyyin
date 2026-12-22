// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
extern NSNotificationName const DyyinLANativeMessageNotification;
NSString *DyyinLANativeAPIOrigin(void);
NSString *DyyinLANativeSecUserID(void);
BOOL DyyinLANativeGet(NSString *path, NSDictionary *params, NSTimeInterval timeout, void (^reply)(id,NSError *), id *task);
void DyyinLANativeCancel(id task);
void DyyinLANativeObserve(BOOL start);
// 原生请求捕获（1.1-24）：记录 App 自己发的 ranklist/audience/contribution 相关请求，
// 供前20诊断展示；捕获到真实分值时 realScores 为 uid->score。参数只留白名单键，不记敏感头/Cookie。
void DyyinLANativeCaptureInstall(void);
NSArray<NSDictionary *> *DyyinLANativeCapturedRequests(void);
BOOL DyyinLANativeCaptureInstalled(void);
void DyyinLANativeCaptureSetTargetUID(NSString *uid); // 1.1-26 探针登记查询对象，捕获标注目标是否出现
