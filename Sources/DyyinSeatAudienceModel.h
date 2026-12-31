// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT BOOL DyyinSeatSupportsVersion(NSString *version, NSString *build);
FOUNDATION_EXPORT NSString *DyyinSeatRoomID(id room);
FOUNDATION_EXPORT id DyyinSeatResolveRoomModel(id source, NSString *roomID);
FOUNDATION_EXPORT NSString *DyyinSeatOwnerID(id room);
FOUNDATION_EXPORT NSString *DyyinSeatParticipantID(id participant);
FOUNDATION_EXPORT id DyyinSeatProviderContainer(id seatProviderView);
FOUNDATION_EXPORT NSString *DyyinSeatCandidateRoom(id participant, id viewingRoom, NSString *viewingRoomID);
FOUNDATION_EXPORT NSString *DyyinSeatCandidateRoomReason(id participant, id viewingRoom, NSString *viewingRoomID, NSString **reason);
FOUNDATION_EXPORT BOOL DyyinSeatParticipantIsSameRoom(id participant, id viewingRoom, NSString *viewingRoomID);

FOUNDATION_EXPORT BOOL DyyinSeatRoomIsLive(id room, BOOL visibleOwner);
FOUNDATION_EXPORT BOOL DyyinSeatRoomEnded(id room);
FOUNDATION_EXPORT NSString *DyyinSeatOnlineText(id room);
FOUNDATION_EXPORT NSString *DyyinSeatFormatCount(NSString *value, BOOL compact);

@interface DyyinSeatAudienceReading : NSObject
@property(nonatomic, copy, readonly) NSString *uid;
@property(nonatomic, copy, readonly) NSString *roomID;
@property(nonatomic, strong, readonly) id request;
@property(nonatomic, readonly) BOOL verifiedLive;
- (instancetype)initWithUser:(NSString *)uid room:(NSString *)roomID;
- (void)observeRoom:(id)model visibleOwner:(BOOL)own at:(NSTimeInterval)now;
- (NSString *)textAt:(NSTimeInterval)now;
@property(nonatomic) NSTimeInterval refreshInterval;
@property(nonatomic, copy, readonly) NSString *countSource;
- (NSTimeInterval)countAgeAt:(NSTimeInterval)now;
- (BOOL)readyAt:(NSTimeInterval)now;
- (void)begin:(id)request at:(NSTimeInterval)now;
- (BOOL)finish:(id)request room:(id)room error:(id)error at:(NSTimeInterval)now;
@end
