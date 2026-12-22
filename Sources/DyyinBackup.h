// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
void DyyinBackupExport(UIViewController *source);
void DyyinBackupImport(UIViewController *source);
void DyyinBackupClear(UIViewController *source);

BOOL DyyinBackupHasPendingOperation(void);

BOOL DyyinBackupApplyPending(void);
NSString *DyyinBackupStatus(void);

NSString *DyyinBackupTakeCompletion(void);
