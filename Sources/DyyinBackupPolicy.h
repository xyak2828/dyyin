// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
BOOL DyyinBackupAccountID(id value);
BOOL DyyinBackupPreferenceAllowed(NSString *key);
NSDictionary *DyyinBackupFilteredPreferences(NSDictionary *values);
BOOL DyyinBackupValidatePreferences(id values,NSError **error);
BOOL DyyinBackupEntryAllowed(NSString *name);
BOOL DyyinBackupValidateIconFiles(NSDictionary *preferences,NSDictionary *fileSizes,NSError **error);
NSDictionary *DyyinBackupMergePreferences(NSDictionary *current,NSDictionary *incoming);
BOOL DyyinBackupDatabaseSnapshot(NSURL *source,NSURL *destination,NSError **error);
BOOL DyyinBackupDatabaseMerge(NSURL *current,NSURL *incoming,NSURL *destination,BOOL recall,NSSet *replaceAccounts,NSError **error);
NSArray *DyyinBackupDatabaseAccounts(NSURL *source,BOOL recall,NSError **error);

NSDictionary *DyyinBackupValidateManifest(NSDictionary *items,NSDictionary *defaults,NSError **error);
