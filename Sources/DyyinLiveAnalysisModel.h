// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NSString *DyyinLAText(id value);
NSString *DyyinLAInteger(id value);

NSString *DyyinLASignedInteger(id value);
NSString *DyyinLAIdentifier(id value);
NSDictionary *DyyinLAObject(id value);
NSArray *DyyinLAArray(id value);
NSDictionary *DyyinLAUser(id value);
NSArray *DyyinLARanks(id response);

NSDictionary *DyyinLARoom(id response);

NSDictionary *DyyinLAClubInfo(id response, NSString *room, NSString *anchor);
NSArray *DyyinLAContributors(id response);

NSDictionary *DyyinLAAudienceBinding(NSArray *rowDictionaries);
NSString *DyyinLAAudienceItemUID(id itemKey, NSDictionary *authorizedIndex, BOOL allowLabeledUID);
BOOL DyyinLAAudienceResponseMatches(NSDictionary *response, NSString *room);
NSDictionary *DyyinLAAudienceScoreIndex(id response);
NSDictionary *DyyinLARoomContributionFrame(NSData *payload, NSString *room, uint64_t *lastClock);
NSDictionary *DyyinLARoomContributionFrameForSchema(NSData *payload, NSString *room, uint64_t *lastClock, BOOL appSchema);
NSDictionary *DyyinLARankFrameEvidence(NSData *payload);
NSArray *DyyinLAAudienceDisplayRows(NSArray *snapshot, NSDictionary *pushRows);
NSDictionary<NSNumber *,NSArray *> *DyyinLAProto(NSData *data);
NSData *DyyinLAProtoBytes(NSDictionary *map, NSUInteger field);
NSString *DyyinLAProtoText(NSDictionary *map, NSUInteger field);
NSString *DyyinLAProtoInteger(NSDictionary *map, NSUInteger field);
NSString *DyyinLAProtoSignedInteger(NSDictionary *map, NSUInteger field);
NSData *DyyinLAFrame(NSString *type, NSNumber *logID, NSData *payload);
NSData *DyyinLAInflate(NSData *data);
NSArray *DyyinLAImageURLs(NSData *image);
NSDictionary *DyyinLAProtoUser(NSData *user);
NSArray *DyyinLATeams(NSData *payload);
NSString *DyyinLADecimalSum(NSArray<NSString *> *values);
