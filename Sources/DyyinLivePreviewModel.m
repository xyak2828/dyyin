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
    for (NSString *key in @[@"roomID", @"roomId", @"room_id"]) {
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
                            @"liveRoomRawData", @"roomData", @"cellRoom"]) {
        id nested = DyyinPreviewDecodeRoomData(DyyinPreviewValueForKey(model, key));
        if (nested && nested != NSNull.null) {
            DyyinPreviewAppendRoom(rooms, nested);
            DyyinPreviewCollectRooms(rooms, visited, nested, depth + 1);
        }
    }
    if (DyyinPreviewExplicitRoomID(model)) DyyinPreviewAppendRoom(rooms, model);
    for (NSString *key in @[@"model", @"viewModel", @"awemeModel", @"aweModel", @"cellModel", @"customCellModel", @"liveInfo", @"content", @"data"])
        DyyinPreviewCollectRooms(rooms, visited, DyyinPreviewValueForKey(model, key), depth + 1);
}

NSArray *DyyinPreviewPreviewRooms(id owner, id statusLabel, NSString *__autoreleasing *currentRoomID) {
    *currentRoomID = nil;
    NSMutableArray *rooms = [NSMutableArray array];
    NSMutableArray *visited = [NSMutableArray array];

    for (NSString *key in @[@"model", @"awemeModel", @"cellModel", @"viewModel"])
        DyyinPreviewCollectRooms(rooms, visited, DyyinPreviewValueForKey(owner, key), 0);
    DyyinPreviewCollectRooms(rooms, visited, owner, 0);

    BOOL hasBoundModel = NO;
    for (NSString *key in @[@"model", @"awemeModel", @"cellModel"])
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

NSNumber *DyyinPreviewViewerCount(NSArray *rooms) {
    NSArray<NSString *> *keys = @[
        @"onlineCountByIM", @"userCount", @"user_count"
    ];
    for (NSString *key in keys) {
        for (id room in rooms) {
            NSNumber *count = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(room, key));
            // 预览模型可能先返回零，在线人数填充后再使用有效值。
            if (count.longLongValue > 0) {
                return count;
            }
        }
    }
    return nil;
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
    for (NSString *key in @[@"onlineCountByIM", @"userCount", @"user_count", @"startTime", @"start_time"])
        if (DyyinPreviewValueForKey(object, key)) hasRoomFields = YES;
    NSString *identifier = DyyinPreviewExplicitRoomID(object);
    if (!identifier && (roomEdge || (!envelope && hasRoomFields))) identifier = DyyinPreviewRoomID(object);
    if (identifier && ![identifier isEqualToString:roomID]) return;
    NSString *contextID = identifier ?: inheritedID;

    if ([contextID isEqualToString:roomID]) DyyinPreviewAppendRoom(matches, object);
    for (NSString *key in @[@"room", @"roomModel", @"room_info", @"roomInfo", @"liveRoom", @"live_room",
                            @"rawRoom", @"rawHTSLiveRoomModel", @"rawDataRoomModel"])
        DyyinPreviewCollectResponse(matches, visited, DyyinPreviewValueForKey(object, key), roomID, contextID, YES, depth + 1);
    for (NSString *key in @[@"data", @"response", @"result", @"data_list", @"rooms", @"stats", @"roomViewStats"])
        DyyinPreviewCollectResponse(matches, visited, DyyinPreviewValueForKey(object, key), roomID, contextID, NO, depth + 1);
}

static NSArray *DyyinPreviewResponseRooms(id object, NSString *roomID) {
    if (!roomID.length) return @[];
    NSMutableArray *rooms = [NSMutableArray array];
    DyyinPreviewCollectResponse(rooms, [NSMutableArray array], object, roomID, nil, NO, 0);
    return rooms;
}

NSNumber *DyyinPreviewNetworkViewerCount(id object, NSString *roomID) {
    NSArray *rooms = DyyinPreviewResponseRooms(object, roomID);
    NSNumber *positive = DyyinPreviewViewerCount(rooms);
    if (positive) return positive;

    for (id room in rooms) if ([room isKindOfClass:NSDictionary.class]) {
        for (NSString *key in @[@"onlineCountByIM", @"userCount", @"user_count"]) {
            NSNumber *count = DyyinPreviewOnlineCount(DyyinPreviewValueForKey(room, key));
            if (count) return count;
        }
    }
    return nil;
}

double DyyinPreviewNetworkRoomStart(id object, NSString *roomID, double now) {
    for (id room in DyyinPreviewResponseRooms(object, roomID)) {
        for (NSString *key in @[@"startTime", @"start_time", @"liveStartTime", @"createTime", @"create_time"]) {
            id value = DyyinPreviewValueForKey(room, key);
            double start = [value respondsToSelector:@selector(doubleValue)] ? DyyinLiveTimestamp([value doubleValue]) : 0;
            if (DyyinLiveElapsed(start, now) >= 0) return start;
        }
    }
    return 0;
}
