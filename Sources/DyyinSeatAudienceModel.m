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
    NSString *embedded = SeatUserID(DyyinLiveRoomValue(participant, @"user")) ?:
        SeatUserID(DyyinLiveRoomValue(participant, @"guest")) ?:
        SeatUserID(DyyinLiveRoomValue(participant, @"anchor"));
    if (declared && embedded && ![declared isEqual:embedded]) return nil;
    return declared ?: embedded;
}

// 1.0.52 每格各房间：参与者自己的房间不只 user.currentRoomID+isAnchor
// 一条路。跨房主播的房间还挂在 fromRoomID/liveRoomID/anchorRoomID 等键上，
// 且 isAnchor 常缺失。逐键找，显式来源键（from/anchor/host）本身就是跨房证据；
// current/live 键需配合主播证据，避免同房嘉宾的休眠房间被误认。
static NSString *SeatOwnRoomID(id participant, BOOL *explicitSource) {
    if (explicitSource) *explicitSource = NO;
    NSArray<NSString *> *explicitKeys = @[@"fromRoomID", @"anchorRoomID", @"hostRoomID",
                                          @"ownRoomID", @"sourceRoomID"];
    NSArray<NSString *> *currentKeys = @[@"currentRoomID", @"liveRoomID", @"live_room_id"];
    NSMutableArray *holders = [NSMutableArray array];
    if (participant) [holders addObject:participant];
    for (NSString *key in @[@"user", @"guest", @"anchor"]) {
        id holder = DyyinLiveRoomValue(participant, key);
        if (holder) [holders addObject:holder];
    }
    for (id holder in holders)
        for (NSString *key in explicitKeys) {
            NSString *rid = SeatID(DyyinLiveRoomValue(holder, key));
            if (rid) { if (explicitSource) *explicitSource = YES; return rid; }
        }
    for (id holder in holders)
        for (NSString *key in currentKeys) {
            NSString *rid = SeatID(DyyinLiveRoomValue(holder, key));
            if (rid) return rid;
        }
    return nil;
}

static BOOL SeatAnchorEvidence(id participant) {
    if ([DyyinLiveRoomValue(participant, @"isAnchor") boolValue] ||
        [DyyinLiveRoomValue(participant, @"isHost") boolValue]) return YES;
    if ([DyyinLiveRoomValue(participant, @"linkStatus") integerValue] == 2) return YES;
    for (NSString *key in @[@"anchorType", @"linkType", @"roleType"]) {
        id value = DyyinLiveRoomValue(participant, key);
        if ([value isKindOfClass:NSNumber.class] && [value integerValue] > 0) return YES;
        if ([value isKindOfClass:NSString.class] && [value length] &&
            ![value isEqual:@"0"] && ![[(NSString *)value lowercaseString] containsString:@"guest"]) return YES;
    }
    id room = DyyinLiveRoomValue(participant, @"room");
    NSString *uid = DyyinSeatParticipantID(participant);
    return uid && [DyyinSeatOwnerID(SeatUnwrapRoom(room, nil) ?: room) isEqual:uid];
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
        // 1.0.52 不再只认 isAnchor：显式来源键或主播证据任一成立，
        // 就按参与者自己的房间查人数；读数层还会校验房主=本人+正在直播，
        // 误认的休眠房间过不了校验，不会把别房人数贴到这格。
        BOOL explicitSource = NO;
        NSString *own = SeatOwnRoomID(participant, &explicitSource);
        if (own && ![own isEqual:viewingRoomID] &&
            (explicitSource || SeatAnchorEvidence(participant))) { claimed=own; usedOwnRoom = YES; }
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

// 1.0.47 多人连线/聊天室同房席位：主播本人与同房嘉宾没有各自房间，
// 旧候选逻辑一律拒绝（is_viewing_room_owner/claimed_room_is_viewing_room），
// 导致多人格每格都没人数。这里只判「确实坐在本房」：有 uid、非预连线/
// 非等待、声明房间就是本房或没声明别的房间；跨房主播仍走候选逻辑各算各房。
// 是否显示由调用方按席位数量门控（>=3 格才显示，避免改动双人/普通连麦旧行为）。
BOOL DyyinSeatParticipantIsSameRoom(id participant, id viewingRoom, NSString *viewingRoomID) {
    NSString *uid = DyyinSeatParticipantID(participant);
    if (!uid || !viewingRoomID.length) return NO;
    if (![DyyinSeatRoomID(viewingRoom) isEqual:viewingRoomID]) return NO;
    if ([DyyinLiveRoomValue(participant, @"preLink") boolValue]) return NO;
    if ([DyyinLiveRoomValue(participant, @"inWaitingList") boolValue]) return NO;
    if ([uid isEqual:DyyinSeatOwnerID(viewingRoom)]) return YES;
    id room = DyyinLiveRoomValue(participant, @"room");
    NSString *declared = SeatID(DyyinLiveRoomValue(participant, @"roomID"));
    NSString *embedded = DyyinSeatRoomID(SeatUnwrapRoom(room, nil) ?: room);
    if (declared && embedded && ![declared isEqual:embedded]) return NO;
    NSString *claimed = declared ?: embedded;
    // 1.0.52 有自己房间的跨房主播不是同房嘉宾，不能共用本房人数。
    BOOL explicitSource = NO;
    NSString *own = SeatOwnRoomID(participant, &explicitSource);
    if (own && ![own isEqual:viewingRoomID] &&
        (explicitSource || SeatAnchorEvidence(participant))) return NO;
    if (claimed) return [claimed isEqual:viewingRoomID];
    return YES;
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

// 1.0.54 口径对齐右上角：IM 真数（onlineCountByIM/trueValue，右上角
// 同源）> online 口径 > stats.userCountStr > userCount 快照。rank 供读数
// 仲裁：低口径旧快照不许盖掉高口径/请求新数（234 vs 右上 182 的根因）。
static NSString *SeatOnlineTextRanked(id room, NSInteger *rank, NSString **source) {
    if (rank) *rank = -1;
    if (source) *source = nil;
    for (NSString *key in @[@"onlineCountByIM", @"online_count_by_im", @"trueValue",
                             @"true_value", @"realOnlineCount", @"real_online_count"]) {
        NSString *text = SeatDisplayNumber(DyyinLiveRoomValue(room, key));
        if (DyyinPreviewOnlineCount(text)) {
            if (rank) *rank = 3;
            if (source) *source = key;
            return text;
        }
    }
    for (NSString *key in @[@"onlineCount", @"online_count", @"onlineUserCount",
                             @"online_user_count"]) {
        NSString *text = SeatDisplayNumber(DyyinLiveRoomValue(room, key));
        if (DyyinPreviewOnlineCount(text)) {
            if (rank) *rank = 2;
            if (source) *source = key;
            return text;
        }
    }
    NSString *abbrev = nil;
    for (NSString *statsKey in @[@"stats", @"roomViewStats", @"room_view_stats",
                                  @"liveStats", @"live_stats", @"viewStats", @"view_stats"]) {
        id stats = DyyinLiveRoomValue(room, statsKey);
        if (!stats) continue;
        for (NSString *key in @[@"onlineCountByIM", @"trueValue", @"onlineCount",
                                 @"userCountStr", @"user_count_str"]) {
            NSString *text = SeatDisplayNumber(DyyinLiveRoomValue(stats, key));
            if (DyyinPreviewOnlineCount(text)) {
                if (rank) *rank = [key isEqual:@"userCountStr"] || [key isEqual:@"user_count_str"] ? 1 : 2;
                if (source) *source = [NSString stringWithFormat:@"%@.%@", statsKey, key];
                return text;
            }
            if (!abbrev && text) abbrev = text;
        }
    }
    id raw = DyyinLiveRoomValue(room, @"userCount") ?: DyyinLiveRoomValue(room, @"user_count");
    NSNumber *number = DyyinPreviewOnlineCount(raw);
    if (number && (number.longLongValue>0 || [room isKindOfClass:NSDictionary.class] ||
        [DyyinLiveRoomValue(room, @"hasUserCount") boolValue])) {
        if (rank) *rank = 0;
        if (source) *source = @"userCount";
        return number.stringValue;
    }
    if (abbrev) { if (rank) *rank = 0; if (source) *source = @"stats.abbrev"; }
    return abbrev;
}

NSString *DyyinSeatOnlineText(id room) {
    return SeatOnlineTextRanked(room, NULL, NULL);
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

@implementation DyyinSeatAudienceReading {
    __weak id _observedModel;
    NSString *_observedText;
    NSString *_countText;
    NSString *_countSource;
    NSInteger _countRank;
    NSTimeInterval _countAt;
    NSTimeInterval _validUntil, _nextRead, _deadline, _lastSuccess;
    NSUInteger _misses;
    BOOL _rejected;
    BOOL _ended;
}

- (instancetype)initWithUser:(NSString *)uid room:(NSString *)roomID {
    if ((self = [super init])) { _uid = [uid copy]; _roomID = [roomID copy]; _refreshInterval = 1; _countRank = -1; }
    return self;
}

- (void)observeRoom:(id)model visibleOwner:(BOOL)own at:(NSTimeInterval)now {
    if (_ended || !model) return;
    if (!SeatRoomLeaf(model)) model=DyyinSeatResolveRoomModel(model,_roomID) ?: model;
    if (![DyyinSeatRoomID(model) isEqual:_roomID]) return;
    if (DyyinSeatRoomEnded(model)) {
        _countText = nil; _countSource = nil; _countRank = -1; _verifiedLive = NO; _ended = YES; _request = nil;

        return;
    }
    if (_rejected || ![DyyinSeatOwnerID(model) isEqual:_uid] || !DyyinSeatRoomIsLive(model, own)) {

        return;
    }
    NSInteger rank = -1;
    NSString *source = nil;
    NSString *text = SeatOnlineTextRanked(model, &rank, &source);
    _observedModel = model;
    _observedText = text;
    _verifiedLive = YES;
    if (!text) {
        if (_countText) _validUntil = now + 28;
        return;
    }
    if ([text isEqual:_countText]) {
        // 1.0.51 同人数续期不消失；1.0.54 不刷新 _countAt，龄照实走。
        _validUntil = now + 28;
        if (rank > _countRank) { _countRank = rank; _countSource = source; }
        return;
    }
    // 1.0.54 仲裁：本房原生 IM/online（rank>=2）是右上角同源实时数，
    // 立即采用；stats/userCount 多为进房/连线时快照，旧逻辑每轮拿它
    // 盖掉请求刚拉回的新数，人数永远停在旧值。低口径只在没数、口径
    // 更高、或现有数已旧（>8 秒，请求多半失败）时才采用。
    BOOL accept = !_countText || rank > _countRank || now - _countAt > 8 ||
                  (own && rank >= 2);
    if (accept) {
        _countText = text; _countRank = rank; _countSource = source;
        _countAt = now; _validUntil = now + 28;
    } else if (_countText) {
        _validUntil = now + 28;
    }

}

- (NSString *)countSource { return _countSource; }
- (NSTimeInterval)countAgeAt:(NSTimeInterval)now {
    return _countText && _countAt ? MAX(0, now - _countAt) : -1;
}

- (NSString *)textAt:(NSTimeInterval)now {
    // 1.0.51 过期后宽限 30 秒沿用旧数，请求退避期间胶囊不消失；直播结束仍立即隐藏。
    return _verifiedLive && _countText && now < _validUntil + 30 ? _countText : nil;
}

- (void)setRefreshInterval:(NSTimeInterval)seconds {
    // 1.0.54 实时：间隔下限压到 0.7 秒（广场 AIMD 实证下限），上限 10。
    NSTimeInterval interval=isfinite(seconds) && seconds>=0.7 && seconds<=10 ? seconds : 1;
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
            _countText = nil; _countSource = nil; _countRank = -1;
        } else if ([owner isEqual:_uid] && DyyinSeatRoomIsLive(model, NO)) {
            _verifiedLive = YES;
            _rejected = NO;
            NSInteger rank = -1;
            NSString *source = nil;
            NSString *freshText = SeatOnlineTextRanked(model, &rank, &source);
            // 请求新数不盖本房刚到的 IM 真数（rank 3 且龄 <3 秒）；
            // 其余一律采用，跨房靠它实时。
            if (freshText && !(_countRank >= 3 && rank < 3 && now - _countAt < 3)) {
                _countText = freshText; _countRank = rank;
                _countSource = source; _countAt = now;
            }
            _validUntil = _countText ? now + 28 : 0;
        } else {
            matches = NO;
        }
    }
    if (matches && _countText) { _misses = 0; _lastSuccess = now; _nextRead = now + _refreshInterval; }
    else { _misses = MIN(_misses + 1, (NSUInteger)3); _nextRead = now + (2u << _misses); }

    return YES;
}
@end
