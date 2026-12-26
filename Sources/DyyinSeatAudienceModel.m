// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinSeatAudienceModel.h"
#import "DyyinLivePreviewModel.h"
#import "DyyinLiveRoomContext.h"
#include <string.h>

BOOL DyyinSeatSupportsVersion(NSString *version, NSString *build) {
    return ([version isEqual:@"39.9.0"] && [build isEqual:@"399017"]) || [version isEqual:@"41.4.0"];
}

static NSString *SeatID(id value) {
    if ([value isKindOfClass:NSNumber.class] && strchr("fd", [value objCType][0])) return nil;
    NSNumber *number = DyyinPreviewOnlineCount(value);
    return number.longLongValue > 0 ? number.stringValue : nil;
}

static NSString *SeatUserID(id user) {
    for (NSString *key in @[@"userID", @"idStr", @"id_p", @"id_str", @"id"]) {
        NSString *uid = SeatID(DyyinLiveRoomValue(user, key));
        if (uid) return uid;
    }
    return nil;
}

NSString *DyyinSeatRoomID(id room) {
    for (NSString *key in @[@"roomID", @"roomIdStr", @"roomId", @"room_id_str", @"room_id", @"idStr", @"id_p", @"id_str", @"id"]) {
        NSString *rid = SeatID(DyyinLiveRoomValue(room, key));
        if (rid) return rid;
    }
    return nil;
}

static BOOL SeatRoomLeaf(id model) {
    return [model isKindOfClass:NSClassFromString(@"HTSLiveRoom")] ||
        ([model isKindOfClass:NSDictionary.class] && (model[@"status"] || model[@"owner"] || model[@"ownerUserId"] ||
            model[@"ownerUserID"] || model[@"owner_user_id"] || model[@"isFinished"]));
}

static id SeatRoomWalk(id source, NSString *roomID, NSUInteger depth, NSHashTable *seen, NSUInteger *budget) {
    if (!source || depth>5 || !*budget || [seen containsObject:source]) return nil;
    --*budget;
    [seen addObject:source];
    if ([source isKindOfClass:NSArray.class]) {
        if (!roomID.length || [source count]>24) return nil;
        for (id element in source) {
            id match=SeatRoomWalk(element,roomID,depth+1,seen,budget);
            if (match) return match;
        }
        return nil;
    }
    if ([source isKindOfClass:NSNumber.class] || [source isKindOfClass:NSString.class] || source==NSNull.null) return nil;
    NSString *rid=DyyinSeatRoomID(source);
    if (rid && roomID.length && ![rid isEqual:roomID]) return nil;
    if (rid && SeatRoomLeaf(source)) return source;
    for (NSString *key in @[@"roomModel",@"roomGuarder",@"room",@"currentRoom",@"roomConfig",@"rawHTSLiveRoomModel",
                            @"rawDataRoomModel",@"rawRoom",@"liveRoom",@"liveRoomModel",@"roomInfo",@"room_info",@"data",@"rooms"]) {
        if (!*budget) break;
        id child=DyyinLiveRoomValue(source,key);
        id match=child && child!=source ? SeatRoomWalk(child,roomID ?: rid,depth+1,seen,budget) : nil;
        if (match) return match;
    }
    return nil;
}

static id SeatUnwrapRoom(id source, NSString *roomID) {
    if (!source) return nil;
    if (SeatRoomLeaf(source)) {
        NSString *rid=DyyinSeatRoomID(source);
        if (rid) return !roomID || [rid isEqual:roomID] ? source : nil;
    }
    NSUInteger budget=32;
    return SeatRoomWalk(source,roomID,0,[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality],&budget);
}

id DyyinSeatResolveRoomModel(id source, NSString *roomID) {
    return roomID.length ? SeatUnwrapRoom(source,roomID) : nil;
}

static NSString *SeatRoomOwner(id room, BOOL *conflict) {
    NSString *fromUser = SeatUserID(DyyinLiveRoomValue(room, @"owner"));
    NSString *fromRoom = SeatID(DyyinLiveRoomValue(room, @"ownerUserId")) ?:
        SeatID(DyyinLiveRoomValue(room, @"ownerUserID")) ?: SeatID(DyyinLiveRoomValue(room, @"owner_user_id"));
    *conflict = fromUser && fromRoom && ![fromUser isEqual:fromRoom];
    return *conflict ? nil : fromUser ?: fromRoom;
}

NSString *DyyinSeatOwnerID(id room) {
    BOOL conflict;
    return SeatRoomOwner(room, &conflict);
}

NSString *DyyinSeatParticipantID(id participant) {
    NSString *declared = SeatID(DyyinLiveRoomValue(participant, @"userID"));
    NSString *embedded = SeatUserID(DyyinLiveRoomValue(participant, @"user"));
    if (declared && embedded && ![declared isEqual:embedded]) return nil;
    return declared ?: embedded;
}

id DyyinSeatProviderContainer(id seatProviderView) {
    id container = DyyinLiveRoomValue(seatProviderView, @"seatContainer");
    return container ?: DyyinLiveRoomValue(seatProviderView, @"seatContaienr");
}

static NSString *SeatReject(NSString **reason, NSString *value) {
    if (reason) *reason = value;
    return nil;
}

NSString *DyyinSeatCandidateRoomReason(id participant, id viewingRoom, NSString *viewingRoomID, NSString **reason) {
    if (reason) *reason = nil;
    NSString *uid = DyyinSeatParticipantID(participant);
    if (!uid) return SeatReject(reason, @"participant_uid_missing_or_conflict");
    if (![DyyinSeatRoomID(viewingRoom) isEqual:viewingRoomID]) return SeatReject(reason, @"viewing_room_mismatch");
    if ([DyyinLiveRoomValue(participant, @"preLink") boolValue]) return SeatReject(reason, @"pre_link");
    if ([DyyinLiveRoomValue(participant, @"inWaitingList") boolValue]) return SeatReject(reason, @"in_waiting_list");
    id room = DyyinLiveRoomValue(participant, @"room");
    NSString *declared = SeatID(DyyinLiveRoomValue(participant, @"roomID"));
    NSString *outer = DyyinSeatRoomID(room);
    if (outer && declared && ![outer isEqual:declared]) return SeatReject(reason, @"declared_and_embedded_room_conflict");
    room = SeatUnwrapRoom(room,nil) ?: room;
    NSString *embedded = DyyinSeatRoomID(room);
    if (embedded && declared && ![embedded isEqual:declared]) return SeatReject(reason, @"declared_and_embedded_room_conflict");
    NSString *claimed = declared ?: embedded;
    NSString *viewingOwner = DyyinSeatOwnerID(viewingRoom);
    if ([uid isEqual:viewingOwner]) return SeatReject(reason, @"is_viewing_room_owner");
    BOOL usedOwnRoom = NO;
    if (!claimed || [claimed isEqual:viewingRoomID]) {
        NSString *own = SeatID(DyyinLiveRoomValue(DyyinLiveRoomValue(participant, @"user"), @"currentRoomID"));
        if ([DyyinLiveRoomValue(participant, @"isAnchor") boolValue] && own && ![own isEqual:viewingRoomID]) { claimed=own; usedOwnRoom = YES; }
    }
    if (!claimed) return SeatReject(reason, @"no_room_claimed");
    if ([claimed isEqual:viewingRoomID]) return SeatReject(reason, @"claimed_room_is_viewing_room");
    if (DyyinSeatRoomEnded(room)) return SeatReject(reason, @"participant_room_ended");
    BOOL conflict;
    NSString *owner = SeatRoomOwner(room, &conflict);
    if (conflict) return SeatReject(reason, @"participant_room_owner_conflict");
    if (owner && ![owner isEqual:uid]) return SeatReject(reason, @"participant_room_owner_differs");
    if (reason) *reason = usedOwnRoom ? @"accepted_via_user_current_room" : @"accepted";

    return claimed;
}

NSString *DyyinSeatCandidateRoom(id participant, id viewingRoom, NSString *viewingRoomID) {
    return DyyinSeatCandidateRoomReason(participant, viewingRoom, viewingRoomID, NULL);
}

BOOL DyyinSeatRoomEnded(id room) {
    return [DyyinLiveRoomValue(room, @"isFinished") boolValue] || [DyyinLiveRoomValue(room, @"status") integerValue] >= 3;
}

BOOL DyyinSeatRoomIsLive(id room, BOOL visibleOwner) {
    NSInteger status = [DyyinLiveRoomValue(room, @"status") integerValue];
    return room && !DyyinSeatRoomEnded(room) && (status == 2 || (status == 0 && visibleOwner));
}

static NSString *SeatDisplayNumber(id value) {
    if ([value isKindOfClass:NSString.class] && [value length]<=32 && [value containsString:@","] &&
        [value rangeOfString:@"^[0-9]{1,3}(,[0-9]{3})+$" options:NSRegularExpressionSearch].location!=NSNotFound)
        value=[value stringByReplacingOccurrencesOfString:@"," withString:@""];
    NSNumber *number = DyyinPreviewOnlineCount(value);
    if (number) return number.stringValue;
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 32) return nil;

    static NSRegularExpression *approximate;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        approximate = [NSRegularExpression regularExpressionWithPattern:
            @"^(?:[0-9]+(?:[.][0-9]+)?[万亿千萬億kKwW][+]?|[0-9]+[+])$" options:0 error:NULL];
    });
    NSRange all = NSMakeRange(0, [value length]);
    return NSEqualRanges([approximate rangeOfFirstMatchInString:value options:0 range:all], all) ? value : nil;
}

NSString *DyyinSeatOnlineText(id room) {
    NSString *im = SeatDisplayNumber(DyyinLiveRoomValue(room, @"onlineCountByIM"));
    if (DyyinPreviewOnlineCount(im)) return im;
    id stats = DyyinLiveRoomValue(room, @"stats");
    NSString *label = SeatDisplayNumber(DyyinLiveRoomValue(stats, @"userCountStr") ?: DyyinLiveRoomValue(stats, @"user_count_str"));
    if (DyyinPreviewOnlineCount(label)) return label;
    id raw = DyyinLiveRoomValue(room, @"userCount") ?: DyyinLiveRoomValue(room, @"user_count");
    NSNumber *number = DyyinPreviewOnlineCount(raw);
    if (number && (number.longLongValue>0 || [room isKindOfClass:NSDictionary.class] ||
        [DyyinLiveRoomValue(room, @"hasUserCount") boolValue])) return number.stringValue;
    return im ?: label;
}

NSString *DyyinSeatFormatCount(NSString *value, BOOL compact) {
    NSNumber *count=DyyinPreviewOnlineCount(value);
    if (!count) return value;
    long long n=count.longLongValue;
    if (compact && n>=100000000) return [NSString stringWithFormat:@"%lld亿+",n/100000000];
    if (compact && n>=10000) return [NSString stringWithFormat:@"%lld万+",n/10000];
    if (compact || value.length<=3) return value;
    NSMutableString *grouped=[value mutableCopy];
    for (NSInteger i=(NSInteger)grouped.length-3;i>0;i-=3) [grouped insertString:@"," atIndex:(NSUInteger)i];
    return grouped;
}

@implementation DyyinSeatAudienceReadingV103 {
    __weak id _observedModel;
    NSString *_observedText;
    NSString *_countText;
    NSTimeInterval _validUntil, _nextRead, _deadline, _lastSuccess;
    NSUInteger _misses;
    BOOL _rejected;
    BOOL _ended;
}

- (instancetype)initWithUser:(NSString *)uid room:(NSString *)roomID {
    if ((self = [super init])) { _uid = [uid copy]; _roomID = [roomID copy]; _refreshInterval = 5; }
    return self;
}

- (void)observeRoom:(id)model visibleOwner:(BOOL)own at:(NSTimeInterval)now {
    if (_ended || !model) return;
    if (!SeatRoomLeaf(model)) model=DyyinSeatResolveRoomModel(model,_roomID) ?: model;
    if (![DyyinSeatRoomID(model) isEqual:_roomID]) return;
    if (DyyinSeatRoomEnded(model)) {
        _countText = nil; _verifiedLive = NO; _ended = YES; _request = nil;

        return;
    }
    if (_rejected || ![DyyinSeatOwnerID(model) isEqual:_uid] || !DyyinSeatRoomIsLive(model, own)) {

        return;
    }
    NSString *text = DyyinSeatOnlineText(model);
    if (_observedModel == model && (text == _observedText || [text isEqual:_observedText])) return;
    _observedModel = model;
    _observedText = text;
    _verifiedLive = YES;
    if (text) { _countText = text; _validUntil = now + 28; }

}

- (NSString *)textAt:(NSTimeInterval)now { return _verifiedLive && now < _validUntil ? _countText : nil; }

- (void)setRefreshInterval:(NSTimeInterval)seconds {
    NSTimeInterval interval=isfinite(seconds) && seconds>=2 && seconds<=10 ? round(seconds) : 5;
    if (_refreshInterval==interval) return;
    _refreshInterval=interval;
    if (!_misses && _validUntil && _nextRead) _nextRead=_lastSuccess+interval;
}

- (BOOL)readyAt:(NSTimeInterval)now {
    if (_request && now >= _deadline) {

        [self finish:_request room:nil error:nil at:now];
    }
    return !_ended && !_request && now >= _nextRead;
}

- (void)begin:(id)request at:(NSTimeInterval)now { _request = request; _deadline = now + 7; }

- (BOOL)finish:(id)request room:(id)model error:(id)error at:(NSTimeInterval)now {
    if (!request || request != _request) return NO;
    _request = nil;
    if (!error && model && !SeatRoomLeaf(model)) model=DyyinSeatResolveRoomModel(model,_roomID) ?: model;
    BOOL matches = !error && [DyyinSeatRoomID(model) isEqual:_roomID];
    if (matches) {
        BOOL conflict;
        NSString *owner = SeatRoomOwner(model, &conflict);
        _ended = DyyinSeatRoomEnded(model);
        if (_ended || conflict || (owner && ![owner isEqual:_uid])) {
            _verifiedLive = NO;
            _rejected = YES;
            _countText = nil;
        } else if ([owner isEqual:_uid] && DyyinSeatRoomIsLive(model, NO)) {
            _verifiedLive = YES;
            _rejected = NO;
            _countText = DyyinSeatOnlineText(model);
            _validUntil = _countText ? now + 28 : 0;
        } else {
            matches = NO;
        }
    }
    if (matches && _countText) { _misses = 0; _lastSuccess = now; _nextRead = now + _refreshInterval; }
    else { _misses = MIN(_misses + 1, (NSUInteger)4); _nextRead = now + (4u << _misses); }

    return YES;
}
@end
