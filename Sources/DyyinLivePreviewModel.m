// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLivePreviewModel.h"
#import "DyyinLiveInfoPolicy.h"
#import <objc/runtime.h>
#include <errno.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>

id DyyinPreviewValueForKey(id object, NSString *key) {
    if (!object || object == [NSNull null]) {
        return nil;
    }
    if ([object isKindOfClass:[NSDictionary class]]) {
        id value = [object objectForKey:key];
        return value == [NSNull null] ? nil : value;
    }
    // 私有字段在不同版本中可能缺失，读取时避免抛出异常。
    Class objectClass = [object class];
    if (![object respondsToSelector:NSSelectorFromString(key)] &&
        !class_getInstanceVariable(objectClass, key.UTF8String) &&
        !class_getInstanceVariable(objectClass, [@"_" stringByAppendingString:key].UTF8String)) {
        return nil;
    }
    @try {
        id value = [object valueForKey:key];
        return value == [NSNull null] ? nil : value;
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

NSNumber *DyyinPreviewOnlineCount(id value) {
    if ([value isKindOfClass:[NSNumber class]]) {
        value = [value stringValue];
    }
    if (![value isKindOfClass:[NSString class]] || [value length] == 0) {
        return nil;
    }
    const char *digits = [value UTF8String];
    if (!digits || strlen(digits) != [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) {
        return nil;
    }
    for (const char *cursor = digits; *cursor; ++cursor) {
        if (*cursor < '0' || *cursor > '9') {
            return nil;
        }
    }
    errno = 0;
    char *end = NULL;
    unsigned long long count = strtoull(digits, &end, 10);
    if (errno == ERANGE || end == digits || *end || count > LLONG_MAX) {
        return nil;
    }
    return @((long long)count);
}

static id DyyinPreviewDecodeRoomData(id object) {
    NSData *data = nil;
    if ([object isKindOfClass:[NSString class]]) {
        data = [object dataUsingEncoding:NSUTF8StringEncoding];
    } else if ([object isKindOfClass:[NSData class]]) {
        data = object;
    } else {
        return object;
    }
    if (data.length == 0 || data.length > 1024 * 1024) {
        return nil;
    }
    id decoded = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    return [decoded isKindOfClass:[NSDictionary class]] ? decoded : nil;
}

NSString *DyyinPreviewRoomID(id room) {
    for (NSString *key in @[@"roomID", @"roomId", @"room_id", @"idStr", @"id_str", @"id"]) {
        NSNumber *number = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(room, key));
        if (number.longLongValue > 0) {
            return number.stringValue;
        }
    }
    return nil;
}

static void DyyinPreviewAppendRoom(NSMutableArray *rooms, id room) {
    if (room && room != [NSNull null] && [rooms indexOfObjectIdenticalTo:room] == NSNotFound) {
        [rooms addObject:room];
    }
}

static NSString *DyyinPreviewExplicitRoomID(id model) {
    for (NSString *key in @[@"roomID", @"roomId", @"room_id", @"currentRoomID",
                            @"liveRoomID", @"live_room_id", @"followTopRoomId",
                            @"follow_refresh_room_id"]) {
        NSNumber *value = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(model, key));
        if (value.longLongValue > 0) return value.stringValue;
    }
    return nil;
}

static void DyyinPreviewCollectRooms(NSMutableArray *rooms, NSMutableArray *visited, id model, NSUInteger depth) {
    model = DyyinPreviewDecodeRoomData(model);
    if (!model || model == NSNull.null || depth > 5 || visited.count >= 64 ||
        [visited indexOfObjectIdenticalTo:model] != NSNotFound) return;
    [visited addObject:model];

    for (NSString *key in @[@"rawHTSLiveRoomModel", @"rawDataRoomModel", @"rawRoom", @"roomModel", @"room",
                            @"liveRoom", @"live_room", @"liveModel", @"roomService", @"roomInfo", @"room_info", @"liveRoomInfo",
                            @"liveRoomRawData", @"roomData", @"cellRoom", @"liveRoomModel", @"roomInfoModel",
                            @"streamModel", @"liveCardModel", @"cardModel", @"anchorRoom", @"ownerRoom",
                            @"user", @"author", @"anchor", @"liveUser", @"followUser"]) {
        id nested = DyyinPreviewDecodeRoomData(DyyinPreviewValueForKey(model, key));
        if (nested && nested != NSNull.null) {
            DyyinPreviewAppendRoom(rooms, nested);
            DyyinPreviewCollectRooms(rooms, visited, nested, depth + 1);
        }
    }
    if (DyyinPreviewExplicitRoomID(model)) DyyinPreviewAppendRoom(rooms, model);
    for (NSString *key in @[@"model", @"viewModel", @"awemeModel", @"aweModel", @"cellModel", @"customCellModel", @"liveInfo", @"content", @"data",
                            @"dataModel", @"itemModel", @"cardModel", @"liveCardModel", @"streamModel",
                            @"skylightCellModel", @"liveCellModel", @"userModel", @"authorModel",
                            @"anchorModel", @"entranceView", @"entranceModel"])
        DyyinPreviewCollectRooms(rooms, visited, DyyinPreviewValueForKey(model, key), depth + 1);
}

NSArray *DyyinPreviewPreviewRooms(id owner, id statusLabel, NSString *__autoreleasing *currentRoomID) {
    *currentRoomID = nil;
    NSMutableArray *rooms = [NSMutableArray array];
    NSMutableArray *visited = [NSMutableArray array];

    for (NSString *key in @[@"model", @"awemeModel", @"cellModel", @"viewModel", @"dataModel", @"itemModel", @"cardModel", @"liveCardModel",
                            @"skylightCellModel", @"liveCellModel", @"userModel", @"authorModel", @"anchorModel", @"entranceView"])
        DyyinPreviewCollectRooms(rooms, visited, DyyinPreviewValueForKey(owner, key), 0);
    DyyinPreviewCollectRooms(rooms, visited, owner, 0);

    BOOL hasBoundModel = NO;
    for (NSString *key in @[@"model", @"awemeModel", @"cellModel", @"dataModel", @"itemModel", @"cardModel", @"liveCardModel"])
        if (DyyinPreviewValueForKey(owner, key)) hasBoundModel = YES;
    if (!rooms.count && !hasBoundModel)
        DyyinPreviewCollectRooms(rooms, visited, DyyinPreviewValueForKey(owner, @"streamView"), 0);
    NSString *roomID = nil;
    for (id room in rooms) if ((roomID = DyyinPreviewExplicitRoomID(room) ?: DyyinPreviewRoomID(room))) break;
    if (!roomID) return @[];
    *currentRoomID = roomID;
    DyyinPreviewCollectRooms(rooms, visited, DyyinPreviewValueForKey(statusLabel, @"viewModel"), 0);
    DyyinPreviewCollectRooms(rooms, visited, DyyinPreviewValueForKey(owner, @"streamView"), 0);
    NSMutableArray *matchingRooms = [NSMutableArray array];
    for (id room in rooms) {
        NSString *candidate = DyyinPreviewExplicitRoomID(room) ?: DyyinPreviewRoomID(room);
        if ([candidate isEqualToString:roomID]) [matchingRooms addObject:room];
    }
    return matchingRooms;
}

NSArray *DyyinPreviewRoomsForSources(NSArray *owners, id statusLabel, NSString *__autoreleasing *currentRoomID) {
    *currentRoomID = nil;
    NSMutableArray *rooms = [NSMutableArray array];
    for (id owner in owners) {
        NSString *candidateID = nil;
        NSArray *candidates = DyyinPreviewPreviewRooms(owner, statusLabel, &candidateID);
        if (!(*currentRoomID).length && candidateID.length) *currentRoomID = candidateID;
        if ((*currentRoomID).length && [candidateID isEqualToString:*currentRoomID])
            for (id room in candidates) DyyinPreviewAppendRoom(rooms, room);

        if (!(*currentRoomID).length) for (NSString *key in @[@"model", @"awemeModel", @"cellModel"])
            if (DyyinPreviewValueForKey(owner, key)) return @[];
    }
    return rooms;
}

// 1.0.37 人数优先级：真实在线优先，user_count 只作最后兜底。
// 进房显示走 IM 实时数（onlineCountByIM / trueValue），user_count 常为
// 房间累计/快照口径，与进房对不上；热度/累计观看（watch_count 等）不取。
// 只认纯数字（DyyinPreviewOnlineCount 拒绝「1.5万」缩写串，防假精确）。
NSNumber *DyyinPreviewViewerCountWithSource(NSArray *rooms, NSString *__autoreleasing *source) {
    if (source) *source = nil;
    // 一级：IM 真实在线。
    for (NSString *key in @[@"onlineCountByIM", @"online_count_by_im",
                            @"trueValue", @"true_value",
                            @"realOnlineCount", @"real_online_count"]) {
        for (id room in rooms) {
            NSNumber *count = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(room, key));
            if (count.longLongValue > 0) { if (source) *source = key; return count; }
        }
    }
    // 二级：明确 online 口径。
    for (NSString *key in @[@"onlineCount", @"online_count",
                            @"onlineUserCount", @"online_user_count"]) {
        for (id room in rooms) {
            NSNumber *count = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(room, key));
            if (count.longLongValue > 0) { if (source) *source = key; return count; }
        }
    }
    // 三级：stats 子对象（连线 seatAudience 同序：IM > userCountStr 纯数字 > userCount）。
    for (NSString *key in @[@"onlineCountByIM", @"online_count_by_im",
                            @"trueValue", @"true_value",
                            @"onlineCount", @"online_count",
                            @"userCountStr", @"user_count_str"]) {
        for (id room in rooms) {
            for (NSString *statsKey in @[@"stats", @"roomViewStats", @"room_view_stats", @"liveStats", @"live_stats", @"viewStats", @"view_stats"]) {
                id stats = DyyinPreviewValueForKey(room, statsKey);
                if (!stats) continue;
                NSNumber *count = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(stats, key));
                if (count.longLongValue > 0) {
                    if (source) *source = [NSString stringWithFormat:@"%@.%@", statsKey, key];
                    return count;
                }
            }
        }
    }
    // 四级兜底：userCount/user_count（快照口径，可能与进房差一截）。
    for (NSString *key in @[@"userCount", @"user_count",
                            @"userCountStr", @"user_count_str"]) {
        for (id room in rooms) {
            NSNumber *count = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(room, key));
            if (count.longLongValue > 0) { if (source) *source = key; return count; }
        }
    }
    for (NSString *key in @[@"userCount", @"user_count"]) {
        for (id room in rooms) {
            for (NSString *statsKey in @[@"stats", @"roomViewStats", @"room_view_stats", @"liveStats", @"live_stats", @"viewStats", @"view_stats"]) {
                id stats = DyyinPreviewValueForKey(room, statsKey);
                if (!stats) continue;
                NSNumber *count = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(stats, key));
                if (count.longLongValue > 0) {
                    if (source) *source = [NSString stringWithFormat:@"%@.%@", statsKey, key];
                    return count;
                }
            }
        }
    }
    return nil;
}

NSNumber *DyyinPreviewViewerCount(NSArray *rooms) {
    return DyyinPreviewViewerCountWithSource(rooms, NULL);
}

static void DyyinPreviewCollectResponse(NSMutableArray *matches, NSMutableArray *visited, id object,
                                       NSString *roomID, NSString *inheritedID, BOOL roomEdge, NSUInteger depth) {
    object = DyyinPreviewDecodeRoomData(object);
    if (!object || object == NSNull.null || [object isKindOfClass:NSError.class] || depth > 7 || visited.count >= 96 ||
        [visited indexOfObjectIdenticalTo:object] != NSNotFound) return;
    [visited addObject:object];
    id status = DyyinPreviewValueForKey(object, @"status_code");
    if ([status respondsToSelector:@selector(integerValue)] && [status integerValue] != 0) return;
    if ([object isKindOfClass:NSArray.class]) {
        for (id item in object) {
            if (visited.count >= 96) break;
            DyyinPreviewCollectResponse(matches, visited, item, roomID, inheritedID, roomEdge, depth + 1);
        }
        return;
    }
    BOOL envelope = NO;
    for (NSString *key in @[@"data", @"response", @"result", @"rooms", @"data_list"])
        if (DyyinPreviewValueForKey(object, key)) envelope = YES;
    BOOL hasRoomFields = NO;
    for (NSString *key in @[@"onlineCountByIM", @"online_count_by_im", @"trueValue", @"true_value",
                            @"userCount", @"user_count", @"onlineCount", @"online_count", @"userCountStr",
                            @"startTime", @"start_time", @"liveStartTime", @"createTime", @"create_time"])
        if (DyyinPreviewValueForKey(object, key)) hasRoomFields = YES;
    NSString *identifier = DyyinPreviewExplicitRoomID(object);
    if (!identifier && (roomEdge || (!envelope && hasRoomFields))) identifier = DyyinPreviewRoomID(object);
    if (identifier && ![identifier isEqualToString:roomID]) return;
    NSString *contextID = identifier ?: inheritedID;

    if ([contextID isEqualToString:roomID]) DyyinPreviewAppendRoom(matches, object);
    for (NSString *key in @[@"room", @"roomModel", @"room_info", @"roomInfo", @"liveRoom", @"live_room",
                            @"rawRoom", @"rawHTSLiveRoomModel", @"rawDataRoomModel"])
        DyyinPreviewCollectResponse(matches, visited, DyyinPreviewValueForKey(object, key), roomID, contextID, YES, depth + 1);
    for (NSString *key in @[@"data", @"response", @"result", @"data_list", @"rooms", @"stats", @"roomViewStats",
                            @"room_view_stats", @"viewStats", @"view_stats", @"liveStats", @"live_stats",
                            @"audienceStats", @"audience_stats", @"onlineStats", @"online_stats",
                            @"imInfo", @"im_info", @"extra", @"roomExtra", @"room_extra",
                            @"liveInfo", @"live_info", @"audience", @"online"])
        DyyinPreviewCollectResponse(matches, visited, DyyinPreviewValueForKey(object, key), roomID, contextID, NO, depth + 1);
}

static NSArray *DyyinPreviewResponseRooms(id object, NSString *roomID) {
    if (!roomID.length) return @[];
    NSMutableArray *rooms = [NSMutableArray array];
    DyyinPreviewCollectResponse(rooms, [NSMutableArray array], object, roomID, nil, NO, 0);
    return rooms;
}

NSNumber *DyyinPreviewNetworkViewerCountWithSource(id object, NSString *roomID,
                                                    NSString *__autoreleasing *source) {
    if (source) *source = nil;
    NSArray *rooms = DyyinPreviewResponseRooms(object, roomID);
    NSNumber *positive = DyyinPreviewViewerCountWithSource(rooms, source);
    if (positive) return positive;
    // 全零也认（空房）：仍按真实在线优先序。
    for (NSString *key in @[@"onlineCountByIM", @"trueValue", @"onlineCount",
                            @"userCount", @"user_count"]) {
        for (id room in rooms) if ([room isKindOfClass:NSDictionary.class]) {
            NSNumber *count = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(room, key));
            if (count) { if (source) *source = key; return count; }
        }
    }
    return nil;
}

NSNumber *DyyinPreviewNetworkViewerCount(id object, NSString *roomID) {
    return DyyinPreviewNetworkViewerCountWithSource(object, roomID, NULL);
}

// 1.0.39 IM-only 人数：广场卡只认进房同口径的 onlineCountByIM/trueValue。
// 诊断实证（1.0.38）：请求响应人数源=stats.userCountStr、值龄0.4s，实时
// 已到但口径与进房 IM 不一致。IPA strings 实证 onlineCountByIM 只有
// getter/setter、无 online_count_by_im 服务端键——它是进房后 IM 推送
// 写入房间模型的字段，room/info 类 HTTP 响应里大概率根本没有；
// trueValue 同理只在进房 fragment 回调里出现。故这里深挖响应全部
// 嵌套（room/stats 变体/extra/im 子对象 + 字典递归）找 IM 字段，
// 找不到就返回 nil（卡片不显示该数），probe 记录响应里实际出现的
// 人数字段名，下一轮诊断即可确认 IM 字段到底在不在响应里。
static NSArray<NSString *> *DyyinPreviewIMKeys(void) {
    return @[@"onlineCountByIM", @"online_count_by_im", @"trueValue", @"true_value"];
}
static NSArray<NSString *> *DyyinPreviewCountProbeKeys(void) {
    return @[@"onlineCountByIM", @"online_count_by_im", @"trueValue", @"true_value",
             @"onlineCount", @"online_count", @"onlineUserCount", @"online_user_count",
             @"userCountStr", @"user_count_str", @"userCount", @"user_count",
             @"totalUserCountStr", @"total_user_count"];
}
static NSArray<NSString *> *DyyinPreviewStatsKeys(void) {
    return @[@"stats", @"roomViewStats", @"room_view_stats", @"viewStats", @"view_stats",
             @"liveStats", @"live_stats", @"audienceStats", @"audience_stats",
             @"onlineStats", @"online_stats", @"imInfo", @"im_info", @"extra",
             @"roomExtra", @"room_extra", @"liveInfo", @"live_info", @"audience", @"online"];
}
// 字典递归找 IM 键（限深/限预算，嵌套房间号不符即停，防串房）。
static NSNumber *DyyinPreviewIMInDict(NSDictionary *dict, NSString *roomID,
                                      NSString *__autoreleasing *source,
                                      NSUInteger depth, NSUInteger *budget) {
    if (!dict || depth > 4 || !*budget) return nil;
    --*budget;
    NSString *nestedID = DyyinPreviewExplicitRoomID(dict);
    if (nestedID && ![nestedID isEqualToString:roomID]) return nil;
    for (NSString *key in DyyinPreviewIMKeys()) {
        NSNumber *count = DyyinPreviewOnlineCount(dict[key]);
        if (count.longLongValue > 0) { if (source) *source = key; return count; }
    }
    for (id value in ([dict.allValues copy] ?: @[])) {
        if (!*budget) break;
        if ([value isKindOfClass:NSDictionary.class]) {
            NSNumber *count = DyyinPreviewIMInDict(value, roomID, source, depth + 1, budget);
            if (count) return count;
        } else if ([value isKindOfClass:NSArray.class] && [(NSArray *)value count] <= 24) {
            for (id item in ([(NSArray *)value copy] ?: @[])) {
                if (![item isKindOfClass:NSDictionary.class]) continue;
                NSNumber *count = DyyinPreviewIMInDict(item, roomID, source, depth + 1, budget);
                if (count) return count;
            }
        }
    }
    return nil;
}
NSNumber *DyyinPreviewNetworkIMViewerCountWithSource(id object, NSString *roomID,
                                                     NSString *__autoreleasing *source,
                                                     NSString *__autoreleasing *probe) {
    if (source) *source = nil;
    if (probe) *probe = nil;
    NSArray *rooms = DyyinPreviewResponseRooms(object, roomID);
    NSMutableArray<NSString *> *seen = [NSMutableArray array];
    NSNumber *found = nil;
    for (id room in rooms) {
        // probe：记录本房间/stats 子对象里实际出现的人数字段名（只记键名）。
        NSMutableArray *holders = [NSMutableArray arrayWithObject:room];
        for (NSString *statsKey in DyyinPreviewStatsKeys()) {
            id stats = DyyinPreviewValueForKey(room, statsKey);
            if (stats && stats != NSNull.null) [holders addObject:stats];
        }
        for (id holder in holders) {
            BOOL isRoom = holder == room;
            for (NSString *key in DyyinPreviewCountProbeKeys()) {
                id value = DyyinPreviewValueForKey(holder, key);
                if (!value) continue;
                NSString *name = isRoom ? key :
                    [NSString stringWithFormat:@"stats.%@", key];
                if (![seen containsObject:name] && seen.count < 8) [seen addObject:name];
            }
        }
        if (found) continue;
        // 一级：房间本体 IM 字段（模型属性/字典键）。
        for (NSString *key in DyyinPreviewIMKeys()) {
            NSNumber *count = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(room, key));
            if (count.longLongValue > 0) {
                found = count; if (source) *source = key; break;
            }
        }
        if (found) continue;
        // 二级：stats/im/extra 等子对象里的 IM 字段。
        for (NSString *statsKey in DyyinPreviewStatsKeys()) {
            id stats = DyyinPreviewValueForKey(room, statsKey);
            if (!stats || stats == NSNull.null) continue;
            for (NSString *key in DyyinPreviewIMKeys()) {
                NSNumber *count = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(stats, key));
                if (count.longLongValue > 0) {
                    found = count;
                    if (source) *source = [NSString stringWithFormat:@"%@.%@", statsKey, key];
                    break;
                }
            }
            if (found) break;
        }
        if (found) continue;
        // 三级：字典形态响应全嵌套递归找 IM 键。
        if ([room isKindOfClass:NSDictionary.class]) {
            NSUInteger budget = 96;
            NSString *nestedSource = nil;
            NSNumber *count = DyyinPreviewIMInDict(room, roomID, &nestedSource, 0, &budget);
            if (count) {
                found = count;
                if (source) *source = [@"nested." stringByAppendingString:nestedSource ?: @"im"];
            }
        }
    }
    if (probe) *probe = seen.count ? [seen componentsJoinedByString:@","] : @"无";
    return found;
}

// 1.0.40：先深挖 IM（进房同口径，能接就接），响应里没有 IM 字段时
// （1.0.39 真机 IM探针=[userCount,stats.userCountStr,userCountStr] 实证）
// 回落 1.0.38 的 stats 口径优先级，0.5 秒请求照常实时刷新，胶囊回来。
NSNumber *DyyinPreviewNetworkLiveViewerCountWithSource(id object, NSString *roomID,
                                                       NSString *__autoreleasing *source,
                                                       NSString *__autoreleasing *probe) {
    NSNumber *im = DyyinPreviewNetworkIMViewerCountWithSource(object, roomID, source, probe);
    if (im.longLongValue > 0) return im;
    NSString *fallbackSource = nil;
    NSNumber *fallback = DyyinPreviewNetworkViewerCountWithSource(object, roomID, &fallbackSource);
    if (fallback && source) *source = fallbackSource;
    return fallback;
}

double DyyinPreviewNetworkRoomStart(id object, NSString *roomID, double now) {
    for (id room in DyyinPreviewResponseRooms(object, roomID)) {
        for (NSString *key in @[@"startTime", @"start_time", @"liveStartTime", @"liveStartTimestamp",
                                @"startTimestamp", @"roomStartTime", @"createTime", @"create_time", @"beginTime", @"begin_time"]) {
            id value = DyyinPreviewValueForKey(room, key);
            double start = [value respondsToSelector:@selector(doubleValue)] ? DyyinLiveTimestamp([value doubleValue]) : 0;
            if (DyyinLiveElapsed(start, now) >= 0) return start;
        }
    }
    return 0;
}
