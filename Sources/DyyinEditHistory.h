// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"
FOUNDATION_EXPORT NSNotificationName const DyyinEditHistoryChangedNotification;
FOUNDATION_EXPORT NSNotificationName const DyyinEditDetectedNotification;
FOUNDATION_EXPORT void DyyinInstallEditHistory(void);
FOUNDATION_EXPORT void DyyinEditWithBackupRead(void (^action)(void));
FOUNDATION_EXPORT void DyyinObserveEditedMessage(id message, NSDictionary *content, NSDictionary *editInfo);
FOUNDATION_EXPORT void DyyinObserveEditContext(id viewModel);
FOUNDATION_EXPORT NSDictionary *DyyinEditInfoSnapshot(id info);
FOUNDATION_EXPORT NSDictionary *DyyinEditRecordForMessage(id message);
FOUNDATION_EXPORT BOOL DyyinEditEnabledForConversation(NSString *conversation);
FOUNDATION_EXPORT void DyyinSetConversationEditEnabled(NSString *conversation, BOOL enabled);
FOUNDATION_EXPORT void DyyinPresentEditHistory(UIViewController *source, NSString *conversation, NSString *messageKey);
FOUNDATION_EXPORT void DyyinClearEditHistory(void);
FOUNDATION_EXPORT void DyyinEditHistoryMaintenance(void);
FOUNDATION_EXPORT NSString *DyyinEditHistoryStatus(void);
FOUNDATION_EXPORT BOOL DyyinEditCaptureEnabled(void);
