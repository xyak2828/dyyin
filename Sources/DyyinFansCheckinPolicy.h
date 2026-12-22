// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NSString *DyyinFCDay(NSDate *date);
BOOL DyyinFCObserveURL(id url);
BOOL DyyinFCSubmission(id url,NSString *method);
NSDictionary *DyyinFCParameters(id url,id raw);
NSDictionary *DyyinFCBody(id raw);
NSArray<NSDictionary *> *DyyinFCRoster(id body);
NSDictionary *DyyinFCState(id body);
BOOL DyyinFCSucceeded(id body);
NSDictionary *DyyinFCTemplate(id url,NSString *method,NSDictionary *parameters,id body,NSDate *date);
NSDictionary *DyyinFCRequest(NSDictionary *protocol,NSString *anchor,NSDate *date);
NSArray<NSString *> *DyyinFCDue(NSDictionary *plan,NSDate *date,BOOL active);

NSDictionary *DyyinFCBusinessBody(id body);
NSDictionary *DyyinFCOfficialProtocol(NSString *anchor);
NSDictionary *DyyinFCCalendarRequest(NSString *anchor,NSDate *date);
NSDictionary *DyyinFCCalendarState(id body,NSString *anchor,NSDate *date);
NSDictionary *DyyinFCFreeContext(id schema);

NSDictionary *DyyinFCManagementPage(id body);
NSArray *DyyinFCVisibleMembers(NSArray *entries,NSArray *selected,NSString *query);
NSString *DyyinFCMemberDisplayDetail(NSDictionary *entry);
BOOL DyyinFCRosterURL(id url);
