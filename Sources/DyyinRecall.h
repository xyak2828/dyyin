// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"

FOUNDATION_EXPORT void DyyinInstallRecallHooks(void);
FOUNDATION_EXPORT void DyyinRecallWithBackupRead(void (^action)(void));
FOUNDATION_EXPORT void DyyinObserveMessage(id message);
FOUNDATION_EXPORT BOOL DyyinMessageWasRecalled(id message);
FOUNDATION_EXPORT NSDictionary *DyyinRecallRecordForMessage(id message);
FOUNDATION_EXPORT void DyyinPresentRecallArchive(UIViewController *source, NSString *conversationID);
FOUNDATION_EXPORT BOOL DyyinRestoreRecallPresentation(id viewModel, id message);
FOUNDATION_EXPORT void DyyinClearRecallArchive(void);
FOUNDATION_EXPORT NSUInteger DyyinRecallCount(void);
FOUNDATION_EXPORT void DyyinRecallMaintenance(void);
FOUNDATION_EXPORT NSString *DyyinRecallStorageStatus(void);
FOUNDATION_EXPORT BOOL DyyinRecallEnabledForMessage(id message);
FOUNDATION_EXPORT BOOL DyyinRecallEnabledForConversation(NSString *conversationID);
FOUNDATION_EXPORT void DyyinSetConversationRecallEnabled(NSString *conversationID, BOOL enabled);
FOUNDATION_EXPORT void DyyinObserveMessageContext(id viewModel);
FOUNDATION_EXPORT void DyyinClearConversationRecallArchive(NSString *conversationID);
FOUNDATION_EXPORT void DyyinRecallStorageStatistics(void (^completion)(NSDictionary *statistics));

FOUNDATION_EXPORT NSDictionary *DyyinMessageIdentity(id message);
FOUNDATION_EXPORT NSTimeInterval DyyinMessageTimestamp(id value);
