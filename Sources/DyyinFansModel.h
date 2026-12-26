// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansRuntime.h"

typedef NS_ENUM(NSInteger, DyyinFansInputMode) { DyyinFansInputAutomatic, DyyinFansInputHandle, DyyinFansInputUID };
NSDictionary *DyyinFansParseInput(NSString *input, DyyinFansInputMode mode, NSError **error);
BOOL DyyinFansShareURL(NSURL *url);
NSString *DyyinFansImageURL(id object);
NSDictionary *DyyinFansPerson(id object);
BOOL DyyinFansSamePerson(NSDictionary *expected, NSDictionary *actual);
NSString *DyyinFansPersonName(NSDictionary *person);
// 团名多字段提取：fans_name/club_name 等逐个取第一个非通用名（熄灭时 club_name 常为「粉丝」或空，真实团名在 fans_name）。
NSString *DyyinFansClubNameFromInfo(id info);
// 粉丝团接口响应（homepage/club_user_list）团名提取：data.club_info 多字段 + 成员行 user_fansclub_info.club_name。
NSString *DyyinFansClubNameFromClubResponse(id response);
BOOL DyyinFansValidClubName(NSString *name);
NSString *DyyinFansCachedClubName(NSString *anchorUID);
void DyyinFansCacheClubName(NSString *anchorUID, NSString *name);
NSString *DyyinFansDiamondRangeText(NSNumber *minimum, NSNumber *maximum);
NSString *DyyinFansDiamondAmountText(NSNumber *exact, NSNumber *minimum, NSNumber *maximum);
BOOL DyyinFansHandleMatches(id object, NSString *handle);
NSArray<NSDictionary *> *DyyinFansSearchPeople(id response);

NSDictionary *DyyinFansLibraryRow(NSDictionary *entry, NSString *state, NSString *reason);
NSDictionary *DyyinFansRelationRow(id response, NSDictionary *target, NSDictionary *entry, BOOL authenticated);
// 官方粉丝团名单（user_auto_light_up_list）单项 -> 关系行；parsed 为 DyyinFCManagementPage 的条目。
NSDictionary *DyyinFansOfficialListRow(NSDictionary *item, NSDictionary *parsed, NSDictionary *entry);
// 字段诊断：递归键树（只含键名与短标量值，敏感键只显示类型），供校准解析。
NSString *DyyinFansDiagnosticKeyTree(id object, NSString *title);
// 备用数据源探针证据：扫描任意响应字典里的星守护/专属会员正证据与目标uid是否出现。
// 返回 guardianFlag/guardianLevel/guardianDays/guardianExpire/memberFlag/memberLevel/memberExpire/targetFound/ranksCount/targetInRanks。
NSDictionary *DyyinFansProbeEvidence(id response, NSString *targetUID);

@interface DyyinFansResultV103 : NSObject
@property(nonatomic, copy) NSDictionary *person;
@property(nonatomic, copy) NSDictionary *anchor;
@property(nonatomic, strong) NSNumber *level;
@property(nonatomic, strong) NSNumber *minimum;
@property(nonatomic, strong) NSNumber *maximum;
@property(nonatomic, strong) NSNumber *diamond;
@property(nonatomic, copy) NSArray<NSDictionary *> *clubs;
@property(nonatomic, strong) NSDate *date;
@property(nonatomic, copy) NSString *notice;
@property(nonatomic, copy) NSString *diagnostic;
@property(nonatomic, copy) NSString *source;
@property(nonatomic, copy) NSArray<NSDictionary *> *libraryRows;
@property(nonatomic) NSUInteger libraryTotal;
@property(nonatomic) NSUInteger libraryCompleted;
@property(nonatomic) NSUInteger libraryUnknown;
@property(nonatomic) BOOL libraryComplete;
+ (instancetype)fromUser:(id)user target:(NSDictionary *)target error:(NSError **)error;
+ (instancetype)fromUser:(id)user target:(NSDictionary *)target anchor:(NSDictionary *)anchor error:(NSError **)error;
+ (instancetype)fromProfileResponse:(id)response target:(NSDictionary *)target anchor:(NSDictionary *)anchor error:(NSError **)error;
- (void)mergeGradeFromResult:(DyyinFansResultV103 *)result;
- (NSString *)shareText;
@end
