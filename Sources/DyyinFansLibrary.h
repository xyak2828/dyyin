// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NSArray<NSDictionary *> *DyyinFansLibraryEntries(NSString *account);
BOOL DyyinFansLibrarySave(NSArray<NSDictionary *> *entries, NSString *account, NSError **error);
NSDictionary *DyyinFansLibraryEnrichedEntry(NSDictionary *entry, NSString *account);
NSArray<NSDictionary *> *DyyinFansLibraryNormalize(NSArray<NSDictionary *> *entries, NSError **error);

NSDictionary *DyyinFansLibraryCachedProfile(NSDictionary *entry, NSString *account, NSError **error);
void DyyinFansLibraryCacheProfile(NSDictionary *entry, NSString *account, NSDictionary *person, NSError *error);
