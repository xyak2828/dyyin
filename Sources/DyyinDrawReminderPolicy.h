// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSDictionary *DyyinDrawReminderRecord(NSDictionary *record, NSTimeInterval now);
FOUNDATION_EXPORT NSString *DyyinDrawReminderKey(NSDictionary *record);
FOUNDATION_EXPORT BOOL DyyinDrawReminderDue(NSDictionary *record, NSString *account, NSTimeInterval now);
FOUNDATION_EXPORT BOOL DyyinDrawReminderParseSeconds(NSString *text, NSInteger *seconds);
FOUNDATION_EXPORT NSInteger DyyinDrawReminderSeconds(id value);
FOUNDATION_EXPORT BOOL DyyinDrawReminderDueWithLead(NSDictionary *record, NSString *account, NSTimeInterval now, id seconds);
FOUNDATION_EXPORT NSString *DyyinDrawReminderRoute(NSDictionary *record);
