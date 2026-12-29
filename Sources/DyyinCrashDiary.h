// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
FOUNDATION_EXPORT void DyyinCrashDiaryInstall(void);
FOUNDATION_EXPORT void DyyinCrashDiaryMark(NSString *stage, NSString *page);
FOUNDATION_EXPORT void DyyinCrashDiaryRecordCaught(NSException *exception, NSString *stage);
FOUNDATION_EXPORT NSString *DyyinCrashDiaryText(void);
FOUNDATION_EXPORT NSString *DyyinCrashDiarySummary(void);
FOUNDATION_EXPORT void DyyinCrashDiaryClear(void);
