// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NSArray<NSDictionary *> *DyyinFansLibraryEntries(NSString *account);
NSArray<NSDictionary *> *DyyinFansLibraryDefaultEntries(NSString *account);
BOOL DyyinFansLibrarySave(NSArray<NSDictionary *> *entries, NSString *account, NSError **error);
NSDictionary *DyyinFansLibraryEnrichedEntry(NSDictionary *entry, NSString *account);
NSArray<NSDictionary *> *DyyinFansLibraryNormalize(NSArray<NSDictionary *> *entries, NSError **error);

NSDictionary *DyyinFansLibraryCachedProfile(NSDictionary *entry, NSString *account, NSError **error);
// 团名补查回填：写主播库条目 clubName 与资料缓存 person.clubName（下次查询直接显示，不再补查）。
void DyyinFansLibrarySetClubName(NSDictionary *entry, NSString *account, NSString *clubName);
void DyyinFansLibraryCacheProfile(NSDictionary *entry, NSString *account, NSDictionary *person, NSError *error);
