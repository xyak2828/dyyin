// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NSArray<NSDictionary *> *DyyinFansVisibleRelations(NSArray *rows);
NSArray<NSDictionary *> *DyyinFansFilterLibrary(NSArray *entries, NSString *query);
NSString *DyyinFansRelationBadgeText(NSDictionary *row);
NSString *DyyinFansRelationMemberText(NSDictionary *row);
NSString *DyyinFansRelationMemberCopyText(NSDictionary *row);
NSString *DyyinFansRelationGuardianText(NSDictionary *row);
NSString *DyyinFansRelationAdminText(NSDictionary *row);
NSString *DyyinFansRelationIntimacyText(NSDictionary *row);
NSString *DyyinFansRelationIdentity(NSDictionary *row);
// 人气榜红色粉丝团：徽章 uri/字段文案里有明确红色/人气榜词段才判红（词段级匹配，防随机串误判）；
// 普通橙色胶囊徽章 uri（fansclub_new_advanced_badge/fansclub_level_v6 等）判普通。拿不准都不命中。
BOOL DyyinFansClubRedEvidenceText(NSString *text, NSString **basis);
BOOL DyyinFansClubOrdinaryBadgeText(NSString *text);
NSArray<NSDictionary *> *DyyinFansBatchInputs(NSString *text, NSError **error);
BOOL DyyinFansEntryDuplicate(NSArray *entries, NSDictionary *candidate);

FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinFansLibrarySelection(NSArray *entries);

NSArray<NSDictionary *> *DyyinFansBatchInputsWithMode(NSString *text, NSInteger mode, NSError **error);
