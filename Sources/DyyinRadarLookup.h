// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRadarModel.h"
NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSInteger, DyyinRadarLookupMode) {
    DyyinRadarLookupHandle = 0,
    DyyinRadarLookupUID = 1,
    DyyinRadarLookupProfileLink = 2
};
BOOL DyyinRadarLookupUIDValid(id _Nullable value);
BOOL DyyinRadarLookupSecUIDValid(id _Nullable value);
BOOL DyyinRadarLookupURLAllowed(NSURL * _Nullable url);
extern NSString *const DyyinRadarLookupCachalotPath;
NSInteger DyyinRadarLookupBlockingErrorCode(NSError * _Nullable error);
BOOL DyyinRadarLookupNativeFailureRecoverable(NSError *error);
NSDictionary *DyyinRadarLookupCachalotParameters(NSString *handle, NSNumber *cursor, NSString * _Nullable searchID);
NSDictionary *DyyinRadarLookupPagination(id _Nullable value);
BOOL DyyinRadarLookupHandleMatches(NSDictionary * _Nullable profile, NSString *handle);

NSDictionary * _Nullable DyyinRadarLookupParse(NSString *input, DyyinRadarLookupMode mode, NSError * _Nullable * _Nullable error);

NSDictionary * _Nullable DyyinRadarLookupURLTarget(NSURL * _Nullable url, NSError * _Nullable * _Nullable error);
NSDictionary * _Nullable DyyinRadarLookupSearchPage(id _Nullable value, NSString *handle, NSError * _Nullable * _Nullable error);
NSDictionary * _Nullable DyyinRadarLookupVerify(id _Nullable value, NSDictionary *target, NSString * _Nullable handle, NSError * _Nullable * _Nullable error);
NS_ASSUME_NONNULL_END
