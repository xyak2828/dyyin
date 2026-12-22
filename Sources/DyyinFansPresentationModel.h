// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NSArray<NSDictionary *> *DyyinFansVisibleRelations(NSArray *rows);
NSArray<NSDictionary *> *DyyinFansFilterLibrary(NSArray *entries, NSString *query);
NSString *DyyinFansRelationBadgeText(NSDictionary *row);
NSString *DyyinFansRelationMemberText(NSDictionary *row);
NSString *DyyinFansRelationMemberCopyText(NSDictionary *row);
NSString *DyyinFansRelationGuardianText(NSDictionary *row);
NSString *DyyinFansRelationIdentity(NSDictionary *row);
NSArray<NSDictionary *> *DyyinFansBatchInputs(NSString *text, NSError **error);
BOOL DyyinFansEntryDuplicate(NSArray *entries, NSDictionary *candidate);

FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinFansLibrarySelection(NSArray *entries);

NSArray<NSDictionary *> *DyyinFansBatchInputsWithMode(NSString *text, NSInteger mode, NSError **error);
