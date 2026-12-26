// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansModel.h"
#import "DyyinFansPolicy.h"
#import "DyyinFansPresentationModel.h"
#import "DyyinCore.h"
#import <objc/runtime.h>
#include <string.h>
#include <math.h>

static NSString *DyyinFansTrim(NSString *text) { return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; }
static BOOL DyyinFansDiagSensitive(NSString *key) {
    NSString *lower = key.lowercaseString;
    // 星守护数值字段要看实际值，不脱敏（is_sign_up_guard 含 sign 标记会被误伤）。
    if ([@[@"is_sign_up_guard",@"sign_up_guard",@"guard_online_time",@"userguardstatus",@"user_guard_status",@"guardexpiredtime",@"guard_expired_time"] containsObject:lower]) return NO;
    for (NSString *marker in @[@"token",@"uid",@"sec",@"url",@"avatar",@"sign",@"cookie",@"session",@"password",@"phone",@"mail",@"unique",@"handle",@"nickname",@"signature",@"bio",@"id_str",@"anchor_id",@"room_id",@"user_id",@"open_id",@"union_id"])
        if ([lower containsString:marker]) return YES;
    return NO;
}
static void DyyinFansDiagWalk(id value, NSString *path, NSString *key, NSUInteger depth, NSMutableArray *lines, NSMutableSet *seen) {
    if (lines.count >= 200) return;
    NSString *line = nil;
    if (!value || value == NSNull.null) line = [path stringByAppendingString:@" = null"];
    else if ([value isKindOfClass:NSDictionary.class]) {
        line = [NSString stringWithFormat:@"%@ = {dict %lu}",path,(unsigned long)[value count]];
        if (![seen containsObject:line]) { [seen addObject:line]; [lines addObject:line]; }
        if (depth >= 4) return;
        NSMutableArray *stringKeys = [NSMutableArray array];
        for (id k in [value allKeys]) if ([k isKindOfClass:NSString.class]) [stringKeys addObject:k];
        NSArray *keys = [stringKeys sortedArrayUsingSelector:@selector(compare:)];
        for (id childKey in keys) {
            if (![childKey isKindOfClass:NSString.class]) continue;
            DyyinFansDiagWalk(value[childKey],[NSString stringWithFormat:@"%@.%@",path,childKey],childKey,depth+1,lines,seen);
            if (lines.count >= 200) return;
        }
        return;
    } else if ([value isKindOfClass:NSArray.class]) {
        line = [NSString stringWithFormat:@"%@ = [array %lu]",path,(unsigned long)[value count]];
        if (![seen containsObject:line]) { [seen addObject:line]; [lines addObject:line]; }
        if (depth < 4) for (NSUInteger i = 0; i < MIN((NSUInteger)3,[value count]); i++) {
            DyyinFansDiagWalk(value[i],[NSString stringWithFormat:@"%@[%lu]",path,(unsigned long)i],key,depth+1,lines,seen);
            if (lines.count >= 200) return;
        }
        return;
    } else if ([value isKindOfClass:NSNumber.class]) {
        const char *type = [value objCType];
        BOOL isBool = type && (!strcmp(type,"c") || !strcmp(type,"C") || !strcmp(type,"B"));
        line = DyyinFansDiagSensitive(key) ? [path stringByAppendingString:@" = <number>"]
            : [NSString stringWithFormat:@"%@ = %@",path,isBool ? ([value boolValue] ? @"true" : @"false") : value];
    } else if ([value isKindOfClass:NSString.class]) {
        // 1.1-34 会员探针：URL/schema 只留 scheme+host+path+参数名（参数值可能含uid/token，不显示）。
        if ([value containsString:@"://"] || [key.lowercaseString isEqual:@"schema"] || [key.lowercaseString isEqual:@"url"]) {
            NSURLComponents *parts = [NSURLComponents componentsWithString:value];
            NSMutableArray *names = [NSMutableArray array];
            for (NSURLQueryItem *item in parts.queryItems) if (![names containsObject:item.name]) [names addObject:item.name];
            line = [NSString stringWithFormat:@"%@ = <%@://%@%@ 参数名[%@]>",path,
                parts.scheme ?: @"?",parts.host ?: @"?",parts.path.length ? parts.path : @"/",
                [names componentsJoinedByString:@","]];
        } else if ([value length] >= 8 && [value rangeOfCharacterFromSet:
                [NSCharacterSet.decimalDigitCharacterSet invertedSet]].location == NSNotFound) {
            // 纯数字长串疑似uid：只留长度+末2位。
            line = [NSString stringWithFormat:@"%@ = <数字串 len=%lu 末2位%@>",path,
                (unsigned long)[value length],[value substringFromIndex:[value length]-2]];
        } else if ([key isEqual:@"uri"] && [value length] > 20) {
            NSString *tail = [value substringFromIndex:[value length] > 48 ? [value length] - 48 : 0];
            line = [NSString stringWithFormat:@"%@ = <uri …%@>",path,tail];
        } else line = (DyyinFansDiagSensitive(key) || [value length] > 20)
            ? [NSString stringWithFormat:@"%@ = <string len=%lu>",path,(unsigned long)[value length]]
            : [NSString stringWithFormat:@"%@ = \"%@\"",path,value];
    } else if ([value isKindOfClass:NSData.class]) {
        line = [NSString stringWithFormat:@"%@ = <NSData len=%lu>",path,(unsigned long)[value length]];
    } else {
        // 模型对象：先列属性名（只列名，供定位 guardian 等未知字段），再探候选键递归。
        line = [NSString stringWithFormat:@"%@ = <%@>",path,NSStringFromClass([value class])];
        if (![seen containsObject:line]) { [seen addObject:line]; [lines addObject:line]; }
        if (depth >= 4) return;
        NSMutableArray *propNames = [NSMutableArray array];
        for (Class cls = [value class]; cls && cls != NSObject.class && propNames.count < 160; cls = class_getSuperclass(cls)) {
            unsigned int propCount = 0; objc_property_t *props = class_copyPropertyList(cls,&propCount);
            for (unsigned int i = 0; i < propCount && propNames.count < 160; i++) {
                NSString *name = [NSString stringWithUTF8String:property_getName(props[i])];
                if (name.length && ![propNames containsObject:name]) [propNames addObject:name];
            }
            if (props) free(props);
        }
        if (propNames.count) {
            NSString *propLine = [NSString stringWithFormat:@"%@.属性名 = [%@]",path,[propNames componentsJoinedByString:@","]];
            if (![seen containsObject:propLine]) { [seen addObject:propLine]; [lines addObject:propLine]; }
        }
        // prefer_data 等字典型属性：键名单独列出（badge 字典键可能含守护标识）。
        for (NSString *dictKey in @[@"prefer_data",@"preferData",@"preferDataMap",@"data_map",@"dataMap"]) {
            id dictValue = DyyinFansRead(value,dictKey);
            if ([dictValue isKindOfClass:NSDictionary.class] && [dictValue count]) {
                NSMutableArray *names = [NSMutableArray array];
                for (id k in [dictValue allKeys]) { [names addObject:[NSString stringWithFormat:@"%@",k]]; if (names.count >= 60) break; }
                NSString *keyLine = [NSString stringWithFormat:@"%@.%@.键名 = [%@]",path,dictKey,[names componentsJoinedByString:@","]];
                if (![seen containsObject:keyLine]) { [seen addObject:keyLine]; [lines addObject:keyLine]; }
            }
        }
        // 星守护候选容器优先展开（medal/勋章/头像框/会员入口/观众关系等），data(NSData)最后且不展开属性，避免截断吃掉候选。
        for (NSString *candidate in @[@"medal",@"badgeImageListArray",@"badgeImageListV2Array",@"mediaBadgeImageListArray",@"border",@"avatarBorder",@"memberEntranceInfo",@"publicAreaBadgeInfo",@"userDressInfo",@"fansGroupInfo",@"anchorAudienceRelationInfo",@"subscribeInfo",@"preferData",@"displayData",@"currentRoomData",@"presonalProfile",@"otherRoom",@"data_p",@"user_data",@"userData",@"user_profile",@"userProfile",@"base_info",@"baseInfo",@"fans_club",@"fansClub",@"subscribe",@"subscription",@"pay_grade",@"payGrade",@"member_info",@"guardian",@"star_guardian",@"badges",@"medals",@"privileges",@"level",@"status",@"is_member",@"isMember",@"member_level",@"club_name",@"anchor_id",@"room_id",@"userGuardStatus",@"guardExpiredTime",@"userFansClubStatus",@"badgeType",@"user_guard_status",@"guard_expired_time",@"user_fans_club_status",@"badge_type",@"honorWall",@"honorWallV2",@"honorWallElementArray",@"publicAreaBadgeInfo",@"userVipInfo",@"nobleInfo",@"extraInfo",@"schema",@"singleEntranceIcon",@"doubleEntranceIcon",@"trackingParams",@"URL",@"memberCountStr",@"activityBadges",@"contributor",@"grade",@"uri",@"URLListArray",@"type",@"showEntrance",@"memberCount",@"identityType",@"identity_type",@"buyType",@"buy_type",@"subscribeType",@"subscribe_type",@"periodType",@"period_type",@"memberType",@"member_type",@"expireTime",@"expire_time",@"endTime",@"end_time",@"startTime",@"start_time",@"durationDays",@"duration_days",@"validDays",@"isMember",@"is_member",@"open",@"clubName",@"userFansClubStatus",@"totalRechargeDiamondCount",@"diamond",@"diamond_count",@"this_grade_min_diamond",@"thisGradeMinDiamond",@"this_grade_max_diamond",@"thisGradeMaxDiamond",@"payScore",@"ticketCount",@"consumeDiamondLevel"]) {
            id child = DyyinFansRead(value,candidate);
            if (child) DyyinFansDiagWalk(child,[NSString stringWithFormat:@"%@.%@",path,candidate],candidate,depth+1,lines,seen);
            if (lines.count >= 200) return;
        }
        return;
    }
    if (line && ![seen containsObject:line]) { [seen addObject:line]; [lines addObject:line]; }
}
NSString *DyyinFansDiagnosticKeyTree(id object, NSString *title) {
    if (!object) return nil;
    NSMutableArray *lines = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"【字段诊断·%@】",title]];
    @try { DyyinFansDiagWalk(object,@"$",@"" ,0,lines,[NSMutableSet set]); }
    @catch (NSException *exception) { [lines addObject:[NSString stringWithFormat:@"…（诊断展开异常已拦截：%@）",exception.name ?: @"unknown"]]; }
    if (lines.count >= 200) [lines addObject:@"…（已截断至200行）"];
    return [lines componentsJoinedByString:@"\n"];
}

BOOL DyyinFansShareURL(NSURL *url) {
    if (![url.scheme.lowercaseString isEqual:@"https"] || url.user.length || url.password.length || (url.port && url.port.integerValue != 443)) return NO;
    NSString *host = url.host.lowercaseString;
    for (NSString *domain in @[@"douyin.com", @"iesdouyin.com", @"amemv.com"]) {
        if ([host isEqual:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]]) return YES;
    }
    return NO;
}
static NSDictionary *DyyinFansURLTarget(NSURL *url) {
    NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    NSMutableDictionary *query = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in parts.queryItems) if (item.value.length) query[item.name] = item.value;
    NSArray *path = [parts.path componentsSeparatedByString:@"/"];
    NSString *host = parts.host.lowercaseString ?: @"";
    // 查询参数里的明确标识优先：sec_uid > 抖音号 > uid > web_rid/room_id。
    for (NSString *key in @[@"sec_uid", @"sec_user_id", @"sec_anchor_id"]) if (DyyinFansSecUID(query[key])) return @{@"kind": @"secUID", @"value": query[key]};
    for (NSString *key in @[@"unique_id", @"display_id", @"short_id"]) {
        NSString *value = DyyinFansTrim(query[key] ?: @"");
        if ([value hasPrefix:@"@"]) value = [value substringFromIndex:1];
        if (DyyinFansASCIIHandle(value.UTF8String, [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding])) return @{@"kind": @"handle", @"value": value};
    }
    for (NSUInteger i = 0; i + 1 < path.count; i++) {
        NSString *kind = [path[i] stringByRemovingPercentEncoding] ?: path[i];
        NSString *value = [path[i + 1] stringByRemovingPercentEncoding] ?: path[i + 1];
        if (([kind isEqual:@"video"] || [kind isEqual:@"note"] || [kind isEqual:@"slides"]) && DyyinFansUID(value)) return @{@"kind": @"video", @"value": value};
        if ([kind isEqual:@"user"]) {
            if (DyyinFansSecUID(value)) return @{@"kind": @"secUID", @"value": value};
            if ([value hasPrefix:@"@"]) value = [value substringFromIndex:1];
            if (DyyinFansASCIIHandle(value.UTF8String, [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) && !DyyinFansUID(value)) return @{@"kind": @"handle", @"value": value};
            if (DyyinFansUID(value)) return @{@"kind": @"uid", @"value": value};
        }
        if (([kind isEqual:@"live"] || [kind isEqual:@"room"] || [kind isEqual:@"webcast"]) && value.length && value.length <= 64)
            return @{@"kind": @"webRID", @"value": value};
    }
    // 主页链接 douyin.com/@抖音号（及 /@抖音号/... 子路径）。
    for (NSString *segment in path) {
        NSString *value = [segment stringByRemovingPercentEncoding] ?: segment;
        if ([value hasPrefix:@"@"] && value.length > 1) {
            value = [value substringFromIndex:1];
            if (DyyinFansASCIIHandle(value.UTF8String, [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding])) return @{@"kind": @"handle", @"value": value};
        }
    }
    for (NSString *key in @[@"modal_id", @"aweme_id", @"item_id"]) if (DyyinFansUID(query[key])) return @{@"kind": @"video", @"value": query[key]};
    for (NSString *key in @[@"user_id", @"anchor_id", @"owner_id", @"host_id"]) if (DyyinFansUID(query[key])) return @{@"kind": @"uid", @"value": query[key]};
    for (NSString *key in @[@"web_rid", @"webRid", @"live_rid"]) if ([query[key] length] && [query[key] length] <= 64) return @{@"kind": @"webRID", @"value": query[key]};
    if (DyyinFansUID(query[@"room_id"])) return @{@"kind": @"roomID", @"value": query[@"room_id"]};
    // 直播间链接 live.douyin.com/<web_rid>：首段即房间号（常与抖音号相同或纯数字）。
    if ([host isEqual:@"live.douyin.com"] || [host hasPrefix:@"live."]) {
        for (NSString *segment in path) {
            NSString *value = [segment stringByRemovingPercentEncoding] ?: segment;
            if (value.length && value.length <= 64 && ![value isEqual:@"live"]) return @{@"kind": @"webRID", @"value": value};
        }
    }
    return @{@"kind": @"url", @"value": url.absoluteString};
}
NSDictionary *DyyinFansParseInput(NSString *input, DyyinFansInputMode mode, NSError **error) {
    NSString *text = [input isKindOfClass:NSString.class] ? DyyinFansTrim(input) : @"";
    if (!text.length || text.length > 8192) { if (error) *error = DyyinFansError(400, @"请输入分享链接、抖音号或 UID。"); return nil; }
    if (mode == DyyinFansInputUID || [text.lowercaseString hasPrefix:@"uid:"]) {
        NSString *uid = [text.lowercaseString hasPrefix:@"uid:"] ? DyyinFansTrim([text substringFromIndex:4]) : text;
        if (DyyinFansUID(uid)) return @{@"kind": @"uid", @"value": uid};
        if (error) *error = DyyinFansError(400, @"UID 应为纯数字；主页显示的抖音号请使用“抖音号”模式。"); return nil;
    }
    if ([text.lowercaseString hasPrefix:@"sec_uid:"]) text = DyyinFansTrim([text substringFromIndex:8]);
    if (DyyinFansSecUID(text)) return @{@"kind": @"secUID", @"value": text};
    if (mode != DyyinFansInputHandle) {
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"https?://[^\\s<>\\\"，。]+" options:NSRegularExpressionCaseInsensitive error:nil];
        NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
        if (match) {
            NSString *link = [[text substringWithRange:match.range] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@".,;!?)）】〕}]"]];
            NSURLComponents *parts = [NSURLComponents componentsWithString:link];
            if ([parts.scheme.lowercaseString isEqual:@"http"]) parts.scheme = @"https";
            if (DyyinFansShareURL(parts.URL)) return DyyinFansURLTarget(parts.URL);
            if (error) *error = DyyinFansError(400, @"请使用抖音作品或用户主页的分享链接。"); return nil;
        }
        // 分享文案里嵌的 sec_uid / 抖音号：xxx / @抖音号，提取出来走精确解析。
        NSRegularExpression *secRegex = [NSRegularExpression regularExpressionWithPattern:@"MS4wLjAB[A-Za-z0-9_\\-=]{12,}" options:0 error:nil];
        NSTextCheckingResult *secMatch = [secRegex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
        if (secMatch) {
            NSString *sec = [text substringWithRange:secMatch.range];
            if (DyyinFansSecUID(sec)) return @{@"kind": @"secUID", @"value": sec};
        }
        NSRegularExpression *handleRegex = [NSRegularExpression regularExpressionWithPattern:@"(?:抖音号|unique_id|display_id)\\s*[:：]\\s*@?([A-Za-z0-9_.\\-]{2,64})" options:NSRegularExpressionCaseInsensitive error:nil];
        NSTextCheckingResult *handleMatch = [handleRegex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
        if (handleMatch && handleMatch.numberOfRanges > 1) {
            NSString *handle = [text substringWithRange:[handleMatch rangeAtIndex:1]];
            if (DyyinFansASCIIHandle(handle.UTF8String, [handle lengthOfBytesUsingEncoding:NSUTF8StringEncoding]))
                return @{@"kind": DyyinFansUID(handle) ? @"numeric" : @"handle", @"value": handle};
        }
    }
    if ([text hasPrefix:@"抖音号："] || [text hasPrefix:@"抖音号:"]) text = DyyinFansTrim([text substringFromIndex:4]);
    if ([text hasPrefix:@"@"]) text = [text substringFromIndex:1];
    // 纯数字既可能是抖音号也可能是 uid：交解析链先精确抖音号、再 uid 兜底。
    if (mode == DyyinFansInputAutomatic && DyyinFansUID(text)) return @{@"kind": @"numeric", @"value": text};
    if (DyyinFansASCIIHandle(text.UTF8String, [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding])) return @{@"kind": @"handle", @"value": text};
    // 昵称（含中文/空格/符号）走用户搜索，精确同名直接用、同名多个让用户选。
    if (mode == DyyinFansInputAutomatic && text.length <= 64) return @{@"kind": @"nickname", @"value": text};
    if (error) *error = DyyinFansError(400, @"无法识别输入，请粘贴完整分享内容，或输入准确的抖音号。");
    return nil;
}
NSString *DyyinFansImageURL(id object) {
    if ([object isKindOfClass:NSURL.class]) object = [object absoluteString];
    if ([object isKindOfClass:NSString.class]) {
        NSURL *url = [NSURL URLWithString:object];
        return [url.scheme.lowercaseString isEqual:@"https"] && url.host.length && [object length] <= 4096 ? object : @"";
    }
    id list = [object isKindOfClass:NSArray.class] ? object : DyyinFansFirst(object, @[@"url_list", @"urlListArray", @"originURLList", @"URLList", @"urlList"]);
    if ([list isKindOfClass:NSArray.class]) for (id item in list) {
        if (![item isKindOfClass:NSString.class]) continue;
        NSString *url = DyyinFansImageURL(item); if (url.length) return url;
    }
    return @"";
}
NSDictionary *DyyinFansPerson(id object) {
    if (!object) return nil;
    // 用户资料深层提取（有限深度4层）：profile/other 等响应资料可能埋在
    // data/result/profile/user_profile 多层容器里，逐层沿明确容器键解包。
    for (int depth = 0; depth < 4; depth++) {
        id nested = DyyinFansFirst(object, @[@"user", @"user_info", @"userInfo", @"member_info", @"user_profile", @"profile", @"author", @"data", @"result"]);
        if (!nested || nested == object || [nested isKindOfClass:NSString.class] ||
            [nested isKindOfClass:NSNumber.class] || [nested isKindOfClass:NSData.class] ||
            [nested isKindOfClass:NSArray.class]) break;
        // 已是带标识的用户本体就不再下钻，防 data 子字典把真人换掉串号。
        if (DyyinFansString(DyyinFansFirst(object, @[@"sec_uid", @"sec_user_id", @"secUID", @"id_str", @"unique_id", @"nickname"])).length) break;
        object = nested;
    }
    if ([DyyinFansString(DyyinFansFirst(object,@[@"secUID",@"sec_uid",@"sec_user_id",@"secUserID",@"secUid"])) isEqual:@"111111"]) return nil;
    NSString *uid = @"", *sec = @"";
    for (NSString *key in @[@"uid", @"uid_str", @"user_id", @"user_id_str", @"userId", @"userID", @"anchor_id", @"owner_id", @"webcast_uid", @"id_str", @"idStr", @"id_p", @"id"]) {
        NSString *value = DyyinFansString(DyyinFansRead(object, key)); if (DyyinFansUID(value)) { uid = value; break; }
    }
    for (NSString *key in @[@"secUID", @"sec_uid", @"sec_user_id", @"secUserID", @"secUserId", @"secUid", @"sec_id"]) {
        NSString *value = DyyinFansString(DyyinFansRead(object, key)); if (DyyinFansSecUID(value)) { sec = value; break; }
    }
    // 深层兜底：uid/sec 可能埋在 user_info/profile/data 子字典里（web user/info 常见），限深4沿明确容器找。
    if (!uid.length || !sec.length) {
        NSMutableArray *queue = [NSMutableArray arrayWithObject:object ?: NSNull.null];
        for (int depth = 0; depth < 4 && queue.count && (!uid.length || !sec.length); depth++) {
            NSMutableArray *next = [NSMutableArray array];
            for (id node in queue) {
                for (NSString *ck in @[@"user", @"user_info", @"userInfo", @"member_info", @"user_profile", @"profile", @"author", @"data", @"result", @"owner"]) {
                    id child = DyyinFansRead(node, ck);
                    if (!child || child == node || [child isKindOfClass:NSString.class] || [child isKindOfClass:NSNumber.class]) continue;
                    if ([child isKindOfClass:NSArray.class]) { if ([child count]) [next addObject:child[0]]; continue; }
                    [next addObject:child];
                    if (!uid.length) for (NSString *key in @[@"uid", @"uid_str", @"user_id", @"userId", @"anchor_id", @"owner_id", @"webcast_uid", @"id_str", @"id"]) {
                        NSString *value = DyyinFansString(DyyinFansRead(child, key)); if (DyyinFansUID(value)) { uid = value; break; }
                    }
                    if (!sec.length) for (NSString *key in @[@"sec_uid", @"sec_user_id", @"secUID", @"secUid"]) {
                        NSString *value = DyyinFansString(DyyinFansRead(child, key)); if (DyyinFansSecUID(value)) { sec = value; break; }
                    }
                }
            }
            queue = next;
        }
    }
    if ((!uid.length && !sec.length) || [uid isEqual:@"111111"] || [sec isEqual:@"111111"] || [DyyinFansRead(object,@"is_anonymous") boolValue]) return nil;
    NSString *handle = @"";
    for (NSString *key in @[@"handle", @"unique_id", @"uniqueId", @"uniqueIDForShow", @"uniqueID", @"display_id", @"displayId", @"special_id", @"specialId", @"douyin_id", @"customID", @"short_id", @"shortID", @"shortId"]) {
        NSString *value = DyyinFansTrim(DyyinFansString(DyyinFansRead(object, key)));
        if (value.length && ![value isEqual:@"0"]) { handle = value; break; }
    }
    if (!handle.length) {
        NSString *display = DyyinFansTrim(DyyinFansString(DyyinFansCall(object, @"uniqueIDForShow", @[])));
        if (display.length && ![display isEqual:@"0"]) handle = display;
    }
    NSString *avatar = DyyinFansImageURL(DyyinFansFirst(object, @[@"avatarURL", @"avatar_medium", @"avatarMedium", @"avatar_thumb", @"avatarThumb"]));
    NSString *room = DyyinFansString(DyyinFansFirst(object, @[@"roomID", @"room_id", @"roomId"]));
    if (!DyyinFansUID(room)) {
        id details = DyyinFansFirst(object, @[@"roomDict", @"room_data", @"roomData", @"roomDataInfo"]);
        if ([details isKindOfClass:NSString.class] && [details length] < 131072) details = [NSJSONSerialization JSONObjectWithData:[details dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        room = DyyinFansString(DyyinFansFirst(details, @[@"id_str", @"id", @"id_p", @"room_id", @"roomID"]));
    }
    NSMutableDictionary *person = [@{@"uid": uid, @"secUID": sec, @"name": DyyinFansString(DyyinFansFirst(object, @[@"name", @"nickname", @"nickName"])), @"handle": handle, @"avatarURL": avatar, @"roomID": DyyinFansUID(room) ? room : @"0", @"signature": DyyinFansString(DyyinFansFirst(object,@[@"signature",@"bio"])), @"ipLocation": DyyinFansString(DyyinFansFirst(object,@[@"ip_location",@"ipLocation"]))} mutableCopy];
    id aliases = DyyinFansRead(object,@"lookupHandles");
    if ([aliases isKindOfClass:NSArray.class] && [aliases count] <= 16) {
        NSMutableArray *valid=[NSMutableArray array];
        for (id value in aliases) if ([value isKindOfClass:NSString.class] && DyyinFansASCIIHandle([value UTF8String],[value lengthOfBytesUsingEncoding:NSUTF8StringEncoding])) [valid addObject:value];
        if (valid.count) person[@"lookupHandles"]=[valid copy];
    }
    NSDictionary *keys = @{@"followers":@[@"followers",@"follower_count",@"followerCount"], @"following":@[@"following",@"following_count",@"followingCount"], @"likes":@[@"likes",@"total_favorited",@"totalFavorited"], @"works":@[@"works",@"aweme_count",@"awemeCount"]};
    for (NSString *key in keys) { NSNumber *value = DyyinFansInteger(DyyinFansFirst(object,keys[key])); if (value) person[key] = value; }
    id grade = DyyinFansFirst(object, @[@"pay_grade", @"payGrade"]);
    if (DyyinFansRead(object,@"hasPayGrade") && ![DyyinFansRead(object,@"hasPayGrade") boolValue]) grade = nil;
    NSNumber *payLevel = DyyinFansInteger(DyyinFansFirst(grade, @[@"level", @"pay_level", @"payLevel"]));
    if (!payLevel) payLevel = DyyinFansInteger(DyyinFansFirst(object, @[@"payLevel", @"pay_level", @"pay_grade_level", @"payGradeLevel"]));
    if (payLevel && payLevel.integerValue >= 0 && payLevel.integerValue <= 1000) person[@"payLevel"] = payLevel;
    // 1.1-38 消费金额真实字段：payGrade钻石数/totalRechargeDiamondCount等，>0才记，无数据不编造。
    NSNumber *payDiamond = DyyinFansInteger(DyyinFansFirst(grade, @[@"totalDiamondCount",@"total_diamond_count",@"nowDiamond",@"now_diamond",@"diamond",@"diamond_count",@"diamondCount",@"diamonds",@"total_diamond",@"totalDiamond",@"consume_diamond",@"consumeDiamond",@"this_grade_diamond",@"thisGradeDiamond",@"current_diamond",@"currentDiamond"]));
    if (!payDiamond) payDiamond = DyyinFansInteger(DyyinFansFirst(object, @[@"totalRechargeDiamondCount",@"total_recharge_diamond_count",@"totalDiamondCount",@"total_diamond_count",@"payDiamond",@"consumeDiamondCount"]));
    if (payDiamond && payDiamond.longLongValue > 0 && payDiamond.longLongValue < 1000000000000LL) person[@"payDiamond"] = payDiamond;
    // 1.1-44 消费金额区间：payGrade.thisGradeMin/MaxDiamond（如等级39：620000~760000）。
    NSNumber *payMin = DyyinFansInteger(DyyinFansFirst(grade, @[@"this_grade_min_diamond",@"thisGradeMinDiamond",@"payDiamondMin"]));
    NSNumber *payMax = DyyinFansInteger(DyyinFansFirst(grade, @[@"this_grade_max_diamond",@"thisGradeMaxDiamond",@"payDiamondMax"]));
    if (!payMin) payMin = DyyinFansInteger(object[@"payDiamondMin"]);
    if (!payMax) payMax = DyyinFansInteger(object[@"payDiamondMax"]);
    if (payMin && payMin.longLongValue >= 0 && payMin.longLongValue < 1000000000000LL) person[@"payDiamondMin"] = payMin;
    if (payMax && payMax.longLongValue > 0 && payMax.longLongValue < 1000000000000LL && (!payMin || payMax.longLongValue > payMin.longLongValue)) person[@"payDiamondMax"] = payMax;
    return person;
}
static BOOL DyyinFansHandleMatchesDepth(id object, NSString *handle, NSUInteger depth) {
    if (!handle.length || depth > 4) return NO;
    NSDictionary *person = DyyinFansPerson(object);
    if (!person) return NO;
    if ([DyyinFansString(person[@"handle"]) caseInsensitiveCompare:handle] == NSOrderedSame) return YES;
    for (NSString *value in person[@"lookupHandles"]) if ([value caseInsensitiveCompare:handle] == NSOrderedSame) return YES;
    for (NSString *key in @[@"short_id", @"shortID", @"shortId", @"customID", @"unique_id", @"uniqueId", @"uniqueIDForShow", @"uniqueID", @"display_id", @"displayId", @"special_id", @"specialId", @"douyin_id"]) {
        NSString *value = DyyinFansTrim(DyyinFansString(DyyinFansRead(object, key)));
        if (value.length && ![value isEqual:@"0"] && [value caseInsensitiveCompare:handle] == NSOrderedSame) return YES;
    }
    // 深层号字段：任一子容器里的号与输入精确相等即命中。
    for (NSString *ck in @[@"user", @"user_info", @"userInfo", @"member_info", @"user_profile", @"profile", @"author", @"data", @"result"]) {
        id child = DyyinFansRead(object, ck);
        if (child && child != object && ![child isKindOfClass:NSString.class] && ![child isKindOfClass:NSNumber.class] && DyyinFansHandleMatchesDepth(child, handle, depth + 1)) return YES;
    }
    return NO;
}
BOOL DyyinFansHandleMatches(id object, NSString *handle) { return DyyinFansHandleMatchesDepth(object, handle, 0); }
static void DyyinFansCollectSearchPeople(id value, NSMutableDictionary *people, NSUInteger depth, NSUInteger *budget) {
    if (!value || depth > 6 || !*budget) return;
    (*budget)--;
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) { if (!*budget) break; DyyinFansCollectSearchPeople(item, people, depth + 1, budget); }
        return;
    }
    NSDictionary *person = DyyinFansPerson(value);
    if (person) {
        NSString *key = [person[@"uid"] length] ? person[@"uid"] : person[@"secUID"];
        if (key.length) people[key] = @{ @"person": person, @"raw": DyyinFansFirst(value, @[@"userInfo", @"user_info", @"user"]) ?: value };
    }
    for (NSString *key in @[@"user_list", @"users", @"userArray", @"usersArray", @"userList", @"list", @"data", @"items", @"user_info", @"userInfo", @"user"]) {
        if (!*budget) break; DyyinFansCollectSearchPeople(DyyinFansRead(value, key), people, depth + 1, budget);
    }
}
NSArray<NSDictionary *> *DyyinFansSearchPeople(id response) {
    NSMutableDictionary *people = [NSMutableDictionary dictionary]; NSUInteger budget = 800;
    DyyinFansCollectSearchPeople(response, people, 0, &budget); return people.allValues;
}
BOOL DyyinFansSamePerson(NSDictionary *expected, NSDictionary *actual) {
    if (!expected || !actual) return NO;
    if ([actual[@"uid"] isEqual:@"111111"] || [actual[@"secUID"] isEqual:@"111111"]) return NO;
    BOOL uid = DyyinFansUID(expected[@"uid"]) && DyyinFansUID(actual[@"uid"]);
    BOOL sec = DyyinFansSecUID(expected[@"secUID"]) && DyyinFansSecUID(actual[@"secUID"]);
    if (uid && ![expected[@"uid"] isEqual:actual[@"uid"]]) return NO;
    if (sec && ![expected[@"secUID"] isEqual:actual[@"secUID"]]) return NO;
    return uid || sec;
}
NSString *DyyinFansPersonName(NSDictionary *person) {
    for (NSString *key in @[@"name", @"handle", @"uid", @"secUID"]) if (DyyinFansString(person[key]).length) return person[key];
    return @"用户";
}
BOOL DyyinFansValidClubName(NSString *n);
NSString *DyyinFansClubNameFromInfo(id info) {
    if (!info || info == NSNull.null) return @"";
    // 熄灭时 club_name 常是通用名「粉丝」或空串，真实团名在 fans_name；逐字段取第一个有效团名，
    // 通用名不算数、继续往后找，避免堵住后面的真实来源。
    for (NSString *key in @[@"fans_name",@"club_name",@"clubName",@"fansclub_name",@"fans_club_name",@"medal_name",@"badge_name",@"name",@"title"]) {
        NSString *name = DyyinFansString(DyyinFansRead(info, key));
        if (DyyinFansValidClubName(name)) return name;
    }
    id nested = DyyinFansFirst(info, @[@"club_info",@"clubInfo"]);
    if (nested && nested != info) return DyyinFansClubNameFromInfo(nested);
    return @"";
}
NSString *DyyinFansClubNameFromClubResponse(id response) {
    // homepage/club_user_list 响应：团名在 data.club_info（fans_name 可能是通用名「粉丝」，
    // 此时真名在 name，提取器逐字段过滤通用名）；club_info 缺失时再看成员行 club_name。
    if (!response || response == NSNull.null) return @"";
    id data = DyyinFansRead(response, @"data");
    if (!data || data == NSNull.null) data = response;
    NSString *name = DyyinFansClubNameFromInfo(DyyinFansFirst(data, @[@"club_info",@"clubInfo"]));
    if (name.length) return name;
    id rows = DyyinFansFirst(data, @[@"club_user_list",@"user_list",@"members"]);
    if ([rows isKindOfClass:NSArray.class]) {
        for (id row in rows) {
            id info = DyyinFansFirst(row, @[@"user_fansclub_info",@"user_fans_club_info",@"fansclub_info",@"fans_club"]);
            NSString *candidate = DyyinFansString(DyyinFansFirst(info, @[@"club_name",@"fans_name",@"fansclub_name",@"fans_club_name"]));
            if (DyyinFansValidClubName(candidate)) return candidate;
        }
    }
    return @"";
}
static NSDictionary *DyyinFansClub(id raw) {
    if (!raw) return nil;
    NSNumber *level = DyyinFansInteger(DyyinFansRead(raw, @"level"));
    NSNumber *membership = DyyinFansInteger(DyyinFansFirst(raw, @[@"user_fans_club_status", @"userFansClubStatus"]));
    if (membership && membership.integerValue == 0) return nil;
    if (DyyinFansRead(raw,@"hasLevel") && ![DyyinFansRead(raw,@"hasLevel") boolValue]) level=nil;
    NSString *anchor = DyyinFansString(DyyinFansFirst(raw, @[@"anchor_id", @"anchorId", @"anchorID"]));
    NSString *name = DyyinFansClubNameFromInfo(raw);
    if ((!DyyinFansUID(anchor) && !name.length) || (level && level.integerValue > 1000)) return nil;
    if ((!level || !level.integerValue) && !name.length) return nil;
    NSMutableDictionary *club = [@{@"anchorUID": DyyinFansUID(anchor) ? anchor : @"", @"clubName": name, @"anchorName": @"", @"avatarURL": @""} mutableCopy];
    if (level) club[@"level"] = level;
    NSNumber *status = DyyinFansInteger(DyyinFansFirst(raw, @[@"user_fans_club_status", @"userFansClubStatus"]));
    if (status) club[@"status"] = status;
    return club;
}

// 1.1-60 熄灭粉丝团名字补全：熄灭时 card 常不返回 clubName，查到过就持久缓存，
// 下次熄灭也显示「名字 · 已熄灭」；徽章 alternativeText（如「5200粉丝团等级16级勋章」）也能提取团名。
BOOL DyyinFansValidClubName(NSString *n){
    return n.length&&n.length<=64&&![@[@"粉丝",@"粉丝团",@"粉丝灯牌",@"灯牌",@"团",@"粉丝牌",@"fans",@"fan",@"club"] containsObject:n.lowercaseString];
}
NSString *DyyinFansCachedClubName(NSString *anchor) {
    if (!anchor.length) return @"";
    @try {
        id cache=[DyyinPreferences() dictionaryForKey:@"dyyin.clubNameCache.v1"];
        id name=[cache isKindOfClass:NSDictionary.class] ? cache[anchor] : nil;
        return [name isKindOfClass:NSString.class]&&DyyinFansValidClubName(name) ? name : @"";
    } @catch (__unused NSException *e) { return @""; }
}
void DyyinFansCacheClubName(NSString *anchor, NSString *name) {
    if (!anchor.length || !DyyinFansValidClubName(name)) return;
    @try {
        id saved=[DyyinPreferences() dictionaryForKey:@"dyyin.clubNameCache.v1"];
        NSMutableDictionary *cache=[saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary dictionary];
        if ([cache[anchor] isEqual:name]) return;
        cache[anchor]=name;
        if (cache.count>600) [cache removeObjectsForKeys:[cache.allKeys subarrayWithRange:NSMakeRange(0,cache.count-600)]];
        [DyyinPreferences() setObject:cache forKey:@"dyyin.clubNameCache.v1"];
    } @catch (__unused NSException *e) {}
}
static NSString *DyyinFansClubNameFromAltText(NSString *alt) {
    if (!alt.length) return @"";
    NSRange r=[alt rangeOfString:@"粉丝团"];
    if (r.location==NSNotFound) r=[alt rangeOfString:@"粉丝灯牌"];
    if (r.location==NSNotFound || r.location==0 || r.location>32) return @"";
    NSString *name=[[alt substringToIndex:r.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return DyyinFansValidClubName(name) && name.length<=32 ? name : @"";
}
static void DyyinFansFillClubName(NSMutableDictionary *row, NSString *anchor) {
    // 来源标记供复制诊断：行内已有（card/名单响应）不覆盖来源；条目/缓存补入标 cache；都没有标无。
    NSString *name=[row[@"clubName"] isKindOfClass:NSString.class] ? row[@"clubName"] : @"";
    if (!DyyinFansValidClubName(name)) name=@"";
    if (name.length) {
        if (![row[@"clubNameSource"] isKindOfClass:NSString.class] || ![row[@"clubNameSource"] length] || [row[@"clubNameSource"] isEqual:@"无"]) row[@"clubNameSource"]=@"card";
        DyyinFansCacheClubName(anchor,name);
        return;
    }
    NSDictionary *entry=[row[@"entry"] isKindOfClass:NSDictionary.class] ? row[@"entry"] : @{};
    name=[entry[@"clubName"] isKindOfClass:NSString.class] ? entry[@"clubName"] : @"";
    if (!DyyinFansValidClubName(name)) name=@"";
    if (!name.length) name=DyyinFansCachedClubName(anchor);
    if (name.length) { row[@"clubName"]=name; row[@"clubNameSource"]=@"cache"; DyyinFansCacheClubName(anchor,name); }
    else row[@"clubNameSource"]=@"无";
}
NSDictionary *DyyinFansLibraryRow(NSDictionary *entry, NSString *state, NSString *reason) {
    NSMutableDictionary *row=[@{@"entry":entry ?: @{},@"id":DyyinFansString(entry[@"id"]),@"state":state ?: @"unknown",@"clubState":@"unknown",@"light":@"unknown",@"memberState":@"unknown",@"guardianState":@"unknown",@"reason":reason ?: @"",@"source":@""} mutableCopy];
    DyyinFansFillClubName(row,DyyinFansString(entry[@"uid"]));
    return [row copy];
}
static id DyyinFansPresent(id object, NSArray *keys, NSString *presence) {
    id present = presence.length ? DyyinFansRead(object,presence) : nil;
    return present && ![present boolValue] ? nil : DyyinFansFirst(object,keys);
}
static id DyyinFansResponseData(id response) {
    if ([response isKindOfClass:NSDictionary.class]) return DyyinFansRead(response,@"data") ?: response;
    id present = DyyinFansRead(response,@"hasData_p");
    return present ? ([present boolValue] ? DyyinFansRead(response,@"data_p") : nil) : response;
}
static NSNumber *DyyinFansBoolean(id value) {
    if ([value isKindOfClass:NSNumber.class] && ([value doubleValue] == 0 || [value doubleValue] == 1)) return @([value boolValue]);
    if ([value isKindOfClass:NSString.class]) {
        if ([value isEqual:@"true"] || [value isEqual:@"1"]) return @YES;
        if ([value isEqual:@"false"] || [value isEqual:@"0"]) return @NO;
    }
    return nil;
}

static BOOL DyyinFansGuardianKey(NSString *key) {
    NSString *lower = [key lowercaseString];
    return [lower containsString:@"guardian"] || [lower containsString:@"star_guard"] || [lower containsString:@"fans_guard"] || [lower isEqual:@"guard"] || [lower hasPrefix:@"guard_"] || [lower hasSuffix:@"_guard"];
}
static NSNumber *DyyinFansGuardianNumber(id value, NSInteger maximum) {
    NSNumber *number = DyyinFansInteger(value);
    return number && number.integerValue >= 0 && number.integerValue <= maximum ? number : nil;
}
// guardExpiredTime 量级兼容：毫秒(>1e12)除1000，秒(>1e9)原样，其余视为无到期时间。
static NSTimeInterval DyyinFansGuardExpireSeconds(id value) {
    NSNumber *number = DyyinFansInteger(value);
    double raw = number ? number.doubleValue : 0;
    if (raw > 1e12) return raw / 1000;
    if (raw > 1e9) return raw;
    return 0;
}
// 在字典/数组里限深查找星守护字段；模型对象只探已知候选键，避免 KVC 乱读。
static void DyyinFansScanGuardianIn(id value, NSMutableDictionary *found, NSUInteger depth, NSUInteger *budget, BOOL inGuardian) {
    if (!value || value == NSNull.null || depth > 5 || !*budget) return;
    (*budget)--;
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) { if (!*budget) break; DyyinFansScanGuardianIn(item, found, depth + 1, budget, inGuardian); }
        return;
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *text = value;
        if ([text containsString:@"星守护"] || [[text lowercaseString] containsString:@"guardian"]) found[@"badge"] = @YES;
        return;
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        for (id keyObject in value) {
            if (!*budget) break;
            if (![keyObject isKindOfClass:NSString.class]) continue;
            NSString *key = keyObject;
            id item = value[key];
            if (DyyinFansGuardianKey(key)) {
                found[@"seen"] = @YES;
                NSNumber *flag = DyyinFansBoolean(item);
                if (flag) found[@"flag"] = flag;
                else if ([item isKindOfClass:NSDictionary.class] || [item isKindOfClass:NSArray.class]) DyyinFansScanGuardianIn(item, found, depth + 1, budget, YES);
                else {
                    NSNumber *number = DyyinFansGuardianNumber(item, 100000);
                    if (number && number.integerValue > 1) found[@"level"] = number;
                }
                continue;
            }
            NSString *lower = [key lowercaseString];
            if ([lower isEqual:@"is_sign_up_guard"] || [lower isEqual:@"sign_up_guard"] || [lower isEqual:@"issignupguard"]) {
                found[@"seen"] = @YES;
                NSNumber *signUp = DyyinFansInteger(item);
                if (signUp) { found[@"signUpGuard"] = signUp; found[@"flag"] = @(signUp.integerValue > 0); }
                continue;
            }
            if ([lower isEqual:@"guard_online_time"] || [lower isEqual:@"guardonlinetime"]) {
                NSNumber *online = DyyinFansInteger(item);
                if (online) { found[@"seen"] = @YES; found[@"guardOnlineTime"] = online; }
                continue;
            }
            if ([lower isEqual:@"user_guard_status"] || [lower isEqual:@"userguardstatus"]) {
                found[@"seen"] = @YES;
                NSNumber *status = DyyinFansGuardianNumber(item, 100);
                if (status) found[@"flag"] = @(status.integerValue > 0);
                continue;
            }
            if ([lower isEqual:@"guard_expired_time"] || [lower isEqual:@"guardexpiredtime"] ||
                [lower isEqual:@"guard_expire_time"] || [lower isEqual:@"guardexpiretime"]) {
                NSTimeInterval expire = DyyinFansGuardExpireSeconds(item);
                if (expire > 0) { found[@"seen"] = @YES; found[@"expire"] = @(expire); }
                continue;
            }
            if ([lower isEqual:@"is_guardian"] || [lower isEqual:@"isguardian"] || [lower isEqual:@"guardian_status"] || [lower isEqual:@"guard_status"]) {
                found[@"seen"] = @YES;
                NSNumber *flag = DyyinFansBoolean(item);
                if (!flag) { NSNumber *status = DyyinFansGuardianNumber(item, 100); if (status) flag = @(status.integerValue > 0); }
                if (flag) found[@"flag"] = flag;
                continue;
            }
            if ([lower containsString:@"guard"] && ([lower containsString:@"day"] || [lower containsString:@"duration"])) {
                NSNumber *days = DyyinFansGuardianNumber(item, 100000);
                if (days) { found[@"seen"] = @YES; found[@"days"] = days; }
                continue;
            }
            if ([lower containsString:@"guard"] && [lower containsString:@"level"]) {
                NSNumber *level = DyyinFansGuardianNumber(item, 1000);
                if (level) { found[@"seen"] = @YES; found[@"level"] = level; }
                continue;
            }
            if (inGuardian && ([lower isEqual:@"level"] || [lower isEqual:@"guard_level"])) {
                NSNumber *level = DyyinFansGuardianNumber(item, 1000); if (level) found[@"level"] = level; continue;
            }
            if (inGuardian && ([lower isEqual:@"days"] || [lower isEqual:@"day"] || [lower isEqual:@"duration"] || [lower isEqual:@"guard_duration"])) {
                NSNumber *days = DyyinFansGuardianNumber(item, 100000); if (days) found[@"days"] = days; continue;
            }
            if (inGuardian && ([lower isEqual:@"start_time"] || [lower isEqual:@"starttime"] || [lower isEqual:@"guard_start_time"] || [lower isEqual:@"open_time"] || [lower isEqual:@"join_time"])) {
                NSTimeInterval start = DyyinFansGuardExpireSeconds(item);
                if (start > 0) { found[@"seen"] = @YES; found[@"start"] = @(start); }
                continue;
            }
            if (inGuardian && ([lower isEqual:@"expire_time"] || [lower isEqual:@"expiretime"] || [lower isEqual:@"end_time"])) {
                NSTimeInterval expire = DyyinFansGuardExpireSeconds(item);
                if (expire > 0) { found[@"seen"] = @YES; found[@"expire"] = @(expire); }
                continue;
            }
            if (inGuardian && ([lower isEqual:@"total_guard_day"] || [lower isEqual:@"total_days"] || [lower isEqual:@"active_guard_day"] || [lower isEqual:@"guard_total_day"])) {
                NSNumber *days = DyyinFansGuardianNumber(item, 100000);
                if (days && days.integerValue > 0) { found[@"seen"] = @YES; found[@"totalDays"] = days; if (!found[@"days"]) found[@"days"] = days; }
                continue;
            }
            if (inGuardian && ([lower isEqual:@"status"] || [lower isEqual:@"enabled"] || [lower isEqual:@"is_open"] || [lower isEqual:@"open"])) {
                NSNumber *flag = DyyinFansBoolean(item);
                if (!flag) { NSNumber *status = DyyinFansGuardianNumber(item, 100); if (status) flag = @(status.integerValue > 0); }
                if (flag) found[@"flag"] = flag;
                continue;
            }
            if ([item isKindOfClass:NSDictionary.class] || [item isKindOfClass:NSArray.class] || [item isKindOfClass:NSString.class])
                DyyinFansScanGuardianIn(item, found, depth + 1, budget, inGuardian);
        }
        return;
    }
    // 非字典模型对象：只读候选键。
    for (NSString *key in @[@"guardian", @"star_guardian", @"starGuardian", @"fans_guardian", @"fansGuardian", @"guard", @"guard_info", @"guardian_info", @"star_guard", @"badges", @"badge", @"medals", @"medal", @"privileges", @"privilege"]) {
        if (!*budget) break;
        id item = DyyinFansRead(value, key);
        if (!item) continue;
        if ([key isEqual:@"badges"] || [key isEqual:@"badge"] || [key isEqual:@"medals"] || [key isEqual:@"medal"] || [key isEqual:@"privileges"] || [key isEqual:@"privilege"]) {
            DyyinFansScanGuardianIn(item, found, depth + 1, budget, inGuardian);
        } else {
            found[@"seen"] = @YES;
            NSNumber *flag = DyyinFansBoolean(item);
            if (flag) found[@"flag"] = flag;
            else DyyinFansScanGuardianIn(item, found, depth + 1, budget, YES);
        }
    }
    for (NSString *key in @[@"is_guardian", @"isGuardian", @"guardian_level", @"guardianLevel", @"guard_days", @"guardDays", @"guardian_days", @"guardianDays"]) {
        id item = DyyinFansRead(value, key);
        if (!item) continue;
        found[@"seen"] = @YES;
        NSString *lower = [key lowercaseString];
        if ([lower containsString:@"day"]) { NSNumber *days = DyyinFansGuardianNumber(item, 100000); if (days) found[@"days"] = days; }
        else if ([lower containsString:@"level"]) { NSNumber *level = DyyinFansGuardianNumber(item, 1000); if (level) found[@"level"] = level; }
        else { NSNumber *flag = DyyinFansBoolean(item); if (flag) found[@"flag"] = flag; }
    }
    if (inGuardian) {
        NSNumber *level = DyyinFansGuardianNumber(DyyinFansFirst(value, @[@"level", @"guard_level", @"guardLevel"]), 1000);
        if (level) found[@"level"] = level;
        NSNumber *days = DyyinFansGuardianNumber(DyyinFansFirst(value, @[@"days", @"duration", @"guard_duration", @"guardDuration"]), 100000);
        if (days) found[@"days"] = days;
        NSNumber *flag = DyyinFansBoolean(DyyinFansFirst(value, @[@"status", @"enabled", @"is_open", @"isOpen"]));
        if (flag) found[@"flag"] = flag;
    }
    // 勋章类模型对象上的文本字段。
    for (NSString *key in @[@"name", @"title", @"text", @"icon", @"image_url", @"imageUrl", @"url"]) {
        id item = DyyinFansRead(value, key);
        if ([item isKindOfClass:NSString.class]) DyyinFansScanGuardianIn(item, found, depth + 1, budget, inGuardian);
    }
}
static void DyyinFansScanGuardian(id value, NSMutableDictionary *found, NSUInteger depth, NSUInteger *budget) { DyyinFansScanGuardianIn(value, found, depth, budget, NO); }
// 会员证据探针：subscribe/subscribeInfo/memberEntranceInfo 模型对象或字典，找 isMember/level/status/expire 等正证据。
static void DyyinFansMemberEvidence(id container, NSMutableDictionary *found, NSUInteger depth) {
    if (!container || container == NSNull.null || depth > 3) return;
    if ([container isKindOfClass:NSString.class]) {
        if ([container containsString:@"专属会员"] || [[container lowercaseString] containsString:@"subscribe_new"]) found[@"badge"] = @YES;
        return;
    }
    if ([container isKindOfClass:NSArray.class]) {
        for (id item in container) DyyinFansMemberEvidence(item, found, depth + 1);
        return;
    }
    for (NSString *key in @[@"is_member",@"isMember",@"member_status",@"memberStatus",@"subscribe_status",@"subscribeStatus",@"is_subscribe",@"isSubscribe",@"is_subscribed",@"isSubscribed",@"open",@"is_open",@"isOpen",@"active",@"is_active",@"enabled"]) {
        NSNumber *flag = DyyinFansBoolean(DyyinFansRead(container,key));
        if (flag) { found[@"seen"] = @YES; if (flag.boolValue) found[@"flag"] = @YES; else if (!found[@"flag"]) found[@"flag"] = @NO; }
    }
    for (NSString *key in @[@"level",@"member_level",@"memberLevel",@"subscribe_level",@"subscribeLevel",@"identity_type",@"identityType",@"buy_type",@"buyType"]) {
        NSNumber *level = DyyinFansInteger(DyyinFansRead(container,key));
        if (level && level.integerValue > 0 && level.integerValue <= 1000) {
            found[@"seen"] = @YES;
            if (!found[@"level"] || level.integerValue > [found[@"level"] integerValue]) found[@"level"] = level;
        }
    }
    for (NSString *key in @[@"expire_time",@"expireTime",@"end_time",@"endTime",@"valid_until",@"validUntil",@"expire_at",@"expireAt"]) {
        double stamp = [DyyinFansString(DyyinFansRead(container,key)) doubleValue];
        if (stamp >= 1e12) stamp /= 1000.0;
        if (stamp > 1e9) { found[@"seen"] = @YES; found[@"expire"] = @(stamp); if (stamp > NSDate.date.timeIntervalSince1970) found[@"expireFlag"] = @YES; }
    }
    // 1.1-31 会员详情：开通时间/购买类型/类型文案（月会/年会等）。
    for (NSString *key in @[@"start_time",@"startTime",@"subscribe_time",@"subscribeTime",@"open_time",@"openTime",@"join_time",@"joinTime",@"create_time",@"createTime",@"begin_time",@"beginTime"]) {
        double stamp = [DyyinFansString(DyyinFansRead(container,key)) doubleValue];
        if (stamp >= 1e12) stamp /= 1000.0;
        if (stamp > 1e9 && stamp < NSDate.date.timeIntervalSince1970 + 86400) { found[@"seen"] = @YES; if (!found[@"start"]) found[@"start"] = @(stamp); }
    }
    for (NSString *key in @[@"buy_type",@"buyType",@"subscribe_type",@"subscribeType",@"period_type",@"periodType",@"duration_days",@"durationDays",@"valid_days",@"validDays"]) {
        NSNumber *value = DyyinFansInteger(DyyinFansRead(container,key));
        if (value && value.integerValue > 0 && value.integerValue <= 100000) { found[@"seen"] = @YES; if (!found[@"buyType"]) found[@"buyType"] = value; }
    }
    for (NSString *key in @[@"subscribe_type_name",@"subscribeTypeName",@"type_name",@"typeName",@"period_name",@"periodName",@"package_name",@"packageName",@"buy_type_name",@"buyTypeName",@"duration_name",@"durationName"]) {
        NSString *text = DyyinFansString(DyyinFansRead(container,key));
        if (text.length && text.length <= 32) { found[@"seen"] = @YES; if (!found[@"typeText"]) found[@"typeText"] = text; }
    }
    if ([container isKindOfClass:NSDictionary.class]) {
        for (id keyObject in container) {
            if (![keyObject isKindOfClass:NSString.class]) continue;
            NSString *key = keyObject;
            NSString *lower = key.lowercaseString;
            if ([lower containsString:@"subscribe"] || [lower containsString:@"member"])
                DyyinFansMemberEvidence(container[key], found, depth + 1);
        }
    } else {
        for (NSString *key in @[@"subscribe",@"subscribeInfo",@"memberEntranceInfo",@"member_info",@"memberInfo"]) {
            id child = DyyinFansRead(container,key);
            if (child && child != container) DyyinFansMemberEvidence(child, found, depth + 1);
        }
    }
}
// 1.1-30 星守护徽章证据：card 的 badgeImageListArray/V2 里 uri 含 star_guard 的徽章图
// （实测 star_guard_advanced_badge_14_xmp.png）即已开通正证据，guard 字段全0时也成立。
// 灰色徽章（gray）不算；等级取 content.level，缺失时取 uri 里 star_guard 后的数字。
static NSNumber *DyyinFansStarGuardBadgeLevel(id user) {
    if (!user || user == NSNull.null) return nil;
    NSNumber *best = nil;
    for (NSString *listKey in @[@"badgeImageListArray",@"badgeImageListV2Array",@"badge_image_list",@"badge_image_list_v2",@"mediaBadgeImageListArray"]) {
        id list = DyyinFansRead(user, listKey);
        if (![list isKindOfClass:NSArray.class]) continue;
        for (id badge in list) {
            NSMutableArray *texts = [NSMutableArray array];
            NSString *uri = DyyinFansString(DyyinFansRead(badge, @"uri"));
            if (uri.length) [texts addObject:uri];
            id urls = DyyinFansFirst(badge, @[@"URLListArray",@"url_list",@"urlListArray"]);
            if ([urls isKindOfClass:NSArray.class]) for (id u in urls) { NSString *t = DyyinFansString(u); if (t.length) [texts addObject:t]; }
            for (NSString *text in texts) {
                NSString *lower = text.lowercaseString;
                if (![lower containsString:@"star_guard"] || [lower containsString:@"gray"]) continue;
                NSNumber *level = DyyinFansInteger(DyyinFansRead(DyyinFansRead(badge, @"content"), @"level"));
                if (!level || level.integerValue <= 0 || level.integerValue > 1000) {
                    level = nil;
                    NSRange r = [lower rangeOfString:@"star_guard"];
                    NSString *rest = [lower substringFromIndex:r.location + r.length];
                    NSScanner *scan = [NSScanner scannerWithString:rest];
                    [scan scanUpToCharactersFromSet:NSCharacterSet.decimalDigitCharacterSet intoString:nil];
                    NSInteger n = 0;
                    if ([scan scanInteger:&n] && n > 0 && n <= 1000) level = @(n);
                }
                if (!best || (level && level.integerValue > best.integerValue)) best = level ?: @0;
            }
        }
    }
    return best;
}

// 1.1-32 真实徽章图标URL：fansclub_level=粉丝团 subscribe=会员 star_guard=星守护（gray不算）
// 1.1-38 年会判定：会员徽章图标带「年」字，uri/url/content 含 year/annual/nian/年会，
// 或为 subscribe 变体（非普通 subscribe_new）即年会；普通徽章不标月会（规律未确认不误导）。
static NSDictionary *DyyinFansBadgeURLs(id user) {
    NSMutableDictionary *out=[NSMutableDictionary dictionary];
    if (!user || user==NSNull.null) return out;
    @try {
    // 1.1-48 图标原色：V2 列表优先（新版徽章原色），高级/年会变体优先于普通变体。
    // 人气榜红色粉丝团：粉丝团徽章认 fansclub/fans_club 全形态（红色爱心徽章 uri 未必含
    // fansclub_level/fansclub_new），接口图只作红色判断证据/本地图不可用时兜底，行内本地橙胶囊优先；
    // uri 含明确红色/人气榜词段判红，普通橙胶囊 uri 判普通，灰图不参与颜色判断。
    NSMutableDictionary *score=[NSMutableDictionary dictionary];
    NSString *grayClubURL=nil, *grayClubURI=nil;
    for (NSString *listKey in @[@"badgeImageListV2Array",@"badge_image_list_v2",@"badgeImageListArray",@"badge_image_list",@"mediaBadgeImageListArray",@"media_badge_image_list",@"new_real_time_icons",@"real_time_icons"]) {
        id list=DyyinFansRead(user,listKey);
        if (![list isKindOfClass:NSArray.class]) continue;
        for (id badge in list) {
            id urls=DyyinFansFirst(badge,@[@"URLListArray",@"url_list",@"urlListArray"]);
            NSString *url=nil;
            if ([urls isKindOfClass:NSArray.class]) for (id u in urls) { NSString *t=DyyinFansString(u); if ([t hasPrefix:@"http"]) { url=t; break; } }
            NSString *uri=DyyinFansString(DyyinFansRead(badge,@"uri"));
            if (!uri.length || !url) { // 嵌套 image/icon 字典形态 {image:{uri,url_list},content:{...}}
                for (NSString *nk in @[@"image",@"icon",@"badge_image",@"badgeImage"]) {
                    id nested=DyyinFansRead(badge,nk);
                    if (![nested isKindOfClass:NSDictionary.class]) continue;
                    if (!uri.length) uri=DyyinFansString(DyyinFansRead(nested,@"uri"));
                    if (!url) {
                        id nurls=DyyinFansFirst(nested,@[@"URLListArray",@"url_list",@"urlListArray"]);
                        if ([nurls isKindOfClass:NSArray.class]) for (id u in nurls) { NSString *t=DyyinFansString(u); if ([t hasPrefix:@"http"]) { url=t; break; } }
                        if (!url) { NSString *nu=DyyinFansString(DyyinFansFirst(nested,@[@"url",@"image_url"])); if ([nu hasPrefix:@"http"]) url=nu; }
                    }
                    if (uri.length && url) break;
                }
            }
            id content=DyyinFansRead(badge,@"content");
            NSString *alt=DyyinFansString(DyyinFansFirst(content,@[@"alternativeText",@"alternative_text",@"name"]));
            NSString *probe=[NSString stringWithFormat:@"%@ %@ %@",uri,url?:@"",alt];
            NSString *lower=probe.lowercaseString;
            BOOL isClubBadge=([lower containsString:@"fansclub"] || [lower containsString:@"fans_club"])
                && ![lower containsString:@"star_guard"] && ![lower containsString:@"subscribe"]
                && ![lower containsString:@"user_grade"];
            // 淡色/熄灭变体（lightdown/gray/grey/dark/unlit）不是点亮彩色版：只进灰色兜底桶，
            // 已点亮优先 advanced 彩色变体，避免灯牌变浅黄/淡色。
            BOOL dimBadge=[lower containsString:@"lightdown"]||[lower containsString:@"light_down"]
                ||[lower containsString:@"gray"]||[lower containsString:@"grey"]
                ||[lower containsString:@"dark"]||[lower containsString:@"unlit"];
            if (dimBadge) {
                if (isClubBadge) {
                    NSString *cn=DyyinFansClubNameFromAltText(alt);
                    if (cn.length && !out[@"clubName"]) out[@"clubName"]=cn;
                    if (url && !grayClubURL) { grayClubURL=url; grayClubURI=uri.length?uri:url; }
                    if (url && !out[@"clubBadgeVariant"]) out[@"clubBadgeVariant"]=@"淡色/熄灭变体";
                }
                continue;
            }
            NSInteger variant=([lower containsString:@"advanced"]?2:0)+(([lower containsString:@"year"]||[lower containsString:@"annual"]||[probe containsString:@"年"])?2:0);
            if (!url && uri.length && [uri containsString:@"/"] && ([uri hasSuffix:@".png"] || [uri containsString:@".png~"]))
                url=[NSString stringWithFormat:@"https://p3-webcast.douyinpic.com/img/%@~tplv-obj.image",[uri hasPrefix:@"/"]?[uri substringFromIndex:1]:uri];
            void (^pick)(NSString *)=^(NSString *key){
                if (url && variant>=[score[key] integerValue]) { out[key]=url; score[key]=@(variant+1); }
            };
            BOOL guardBadge=[lower containsString:@"star_guard"]||[lower containsString:@"starguard"]
                ||[lower containsString:@"guard_badge"]||[lower containsString:@"guardian_badge"]
                ||[lower containsString:@"fans_guard"]||[lower containsString:@"guard_advanced"]
                ||[probe containsString:@"星守护"];
            if (guardBadge) { pick(@"guardianBadgeURL"); if (out[@"guardianBadgeURL"]) out[@"guardianBadgeSource"]=@"接口图"; }
            else if (isClubBadge) {
                NSString *basis=nil;
                BOOL red=DyyinFansClubRedEvidenceText(probe,&basis);
                NSInteger clubVariant=variant+(red?10:0);
                if (url && clubVariant>=[score[@"clubBadgeURL"] integerValue]) {
                    out[@"clubBadgeURL"]=url;
                    out[@"clubBadgeURI"]=uri.length?uri:url;
                    out[@"clubBadgeSource"]=@"接口图";
                    out[@"clubBadgeVariant"]=[lower containsString:@"advanced"]?@"advanced彩色变体":@"彩色变体";
                    score[@"clubBadgeURL"]=@(clubVariant+1);
                    if (red) {
                        out[@"clubRed"]=@YES; out[@"clubColorState"]=@"red";
                        out[@"clubRedBasis"]=basis?:@"徽章uri红色词段";
                    } else if (DyyinFansClubOrdinaryBadgeText(probe)) {
                        [out removeObjectForKey:@"clubRed"];
                        out[@"clubColorState"]=@"normal";
                        out[@"clubRedBasis"]=@"徽章uri为普通橙胶囊";
                    } else if (![out[@"clubColorState"] isEqual:@"red"]) {
                        out[@"clubColorState"]=@"unknown";
                        out[@"clubRedBasis"]=@"徽章uri无颜色词段，待主色分析";
                    }
                }
                NSString *clubName=DyyinFansClubNameFromAltText(alt);
                if (clubName.length && !out[@"clubName"]) out[@"clubName"]=clubName;
            }
            else if ([lower containsString:@"subscribe"] || [probe containsString:@"专属会员"]) {
                pick(@"memberBadgeURL");
                NSString *tailSource=uri.length ? uri : (url ?: @"");
                if (tailSource.length && !out[@"memberBadgeURI"])
                    out[@"memberBadgeURI"]=tailSource.length>70 ? [tailSource substringFromIndex:tailSource.length-70] : tailSource;
                BOOL annual=[lower containsString:@"year"] || [lower containsString:@"annual"] ||
                    [lower containsString:@"nian"] || [probe containsString:@"年会"] ||
                    ([lower containsString:@"subscribe"] && ![lower containsString:@"subscribe_new"]);
                if (annual) out[@"memberAnnual"]=@YES;
            }
        }
    }
    // 只有灰色徽章图时用接口灰图（未点亮真实形态），颜色未确认不判红/普通
    if (!out[@"clubBadgeURL"] && grayClubURL) {
        out[@"clubBadgeURL"]=grayClubURL;
        out[@"clubBadgeURI"]=grayClubURI?:grayClubURL;
        out[@"clubBadgeSource"]=@"接口图（灰）";
        if (!out[@"clubColorState"]) { out[@"clubColorState"]=@"unknown"; out[@"clubRedBasis"]=@"只有灰色徽章图，不参与颜色判断"; }
    }
    } @catch (__unused NSException *ignored) {}
    return out;
}
// 1.1-33 未点亮行补粉丝团图标：card 不给徽章时按已知 CDN 规律拼图（灰色版优先，彩色兜底）。
// 仅粉丝团等级已知时拼；会员/星守护未确认不拼，避免误导。URL 长度与实测徽章地址一致。
static void DyyinFansFillClubBadgeURL(NSMutableDictionary *row) {
    // 已点亮却只有淡色/熄灭变体接口图：不用它（会变浅黄），走下方 advanced 彩色拼图/本地橙胶囊
    NSString *existURI=[NSString stringWithFormat:@"%@ %@",row[@"clubBadgeURI"]?:@"",row[@"clubBadgeURL"]?:@""].lowercaseString;
    BOOL existDim=[existURI containsString:@"lightdown"]||[existURI containsString:@"light_down"]
        ||[existURI containsString:@"gray"]||[existURI containsString:@"grey"]
        ||[existURI containsString:@"dark"]||[existURI containsString:@"unlit"];
    if (row[@"clubBadgeURL"] && !([row[@"light"] isEqual:@"lit"] && existDim)) return; // 接口彩色徽章图优先
    if (existDim) { [row removeObjectForKey:@"clubBadgeURL"]; row[@"clubBadgeSource"]=@"只有淡色变体，改用彩色拼图/本地橙胶囊"; }
    NSInteger level=[row[@"clubLevel"] integerValue];
    if (![row[@"clubState"] isEqual:@"joined"] || level<1 || level>20) return;
    NSString *base=@"https://p3-webcast.douyinpic.com/img/webcast/";
    if ([row[@"light"] isEqual:@"unlit"]) {
        row[@"clubBadgeURL"]=[NSString stringWithFormat:@"%@fansclub_new_advanced_gray_badge_%ld_xmp.png~tplv-obj.image",base,(long)level];
        row[@"clubBadgeFallbackURL"]=[NSString stringWithFormat:@"%@fansclub_level_v6_%ld.png~tplv-obj.image",base,(long)level];
    } else {
        // 1.1-39 点亮拼图按等级配色：11级起高级版 advanced 变体，10级以下普通 v6 版；未点亮才灰色。
        if (level >= 11) {
            row[@"clubBadgeURL"]=[NSString stringWithFormat:@"%@fansclub_new_advanced_badge_%ld_xmp.png~tplv-obj.image",base,(long)level];
            row[@"clubBadgeFallbackURL"]=[NSString stringWithFormat:@"%@fansclub_level_v6_%ld.png~tplv-obj.image",base,(long)level];
        } else {
            row[@"clubBadgeURL"]=[NSString stringWithFormat:@"%@fansclub_level_v6_%ld.png~tplv-obj.image",base,(long)level];
        }
    }
    if (row[@"clubBadgeURL"] && !row[@"clubBadgeSource"]) row[@"clubBadgeSource"]=@"拼图兜底";
}
NSDictionary *DyyinFansRelationRow(id response, NSDictionary *target, NSDictionary *entry, BOOL authenticated) {
    NSMutableDictionary *row = [DyyinFansLibraryRow(entry,@"unknown",@"") mutableCopy];
    NSNumber *statusCode = DyyinFansInteger(DyyinFansFirst(response,@[@"status_code",@"statusCode"]));
    if (statusCode.longLongValue) { row[@"reason"] = @"直播服务未返回有效资料。"; return row; }
    id data = DyyinFansResponseData(response);
    if ([DyyinFansFirst(data,@[@"is_cache",@"isCache"]) boolValue]) { row[@"reason"] = @"返回的是旧缓存，暂不确认当前关系。"; return row; }
    id raw = DyyinFansPresent(data,@[@"user_data",@"userData",@"user"],@"hasUserData");
    if (!raw && DyyinFansSamePerson(target,DyyinFansPerson(data))) raw=data;
    id profile = DyyinFansPresent(data,@[@"user_profile",@"userProfile"],@"hasUserProfile");
    id base = DyyinFansPresent(profile,@[@"base_info",@"baseInfo"],@"hasBaseInfo");
    BOOL rawMatches = raw && DyyinFansSamePerson(target,DyyinFansPerson(raw));
    BOOL profileMatches = base && DyyinFansSamePerson(target,DyyinFansPerson(base));
    if ((raw && !rawMatches) || (base && !profileMatches) || (!rawMatches && !profileMatches)) {
        row[@"reason"] = @"未取得对应目标用户的资料。"; return row;
    }
    NSString *anchor = DyyinFansString(entry[@"uid"]);
    if (!DyyinFansUID(anchor)) { row[@"reason"] = @"未确认主播标识。"; return row; }
    BOOL roomBound = DyyinFansUID(entry[@"roomID"]);
    NSMutableArray *badges = [NSMutableArray array];
    id rawCurrentBadge = nil; // userData.fansClub.data_p，星守护字段 userGuardStatus/guardExpiredTime 在此
    for (id user in @[rawMatches ? raw : NSNull.null,profileMatches ? profile : NSNull.null]) {
        if (user == NSNull.null) continue;
        id fans = DyyinFansPresent(user,@[@"fans_club",@"fansClub"],@"hasFansClub");
        id current = [fans isKindOfClass:NSDictionary.class] ? DyyinFansRead(fans,@"data") : DyyinFansPresent(fans,@[@"data_p"],@"hasData_p");
        if (current && user == raw) rawCurrentBadge = current;
        if (current) [badges addObject:@{@"raw":current,@"current":@YES}];
        id preferred = DyyinFansFirst(fans,@[@"prefer_data",@"preferData"]);
        if ([preferred isKindOfClass:NSDictionary.class]) for (id value in [preferred allValues]) { if (badges.count >= 300) break; [badges addObject:@{@"raw":value,@"current":@NO}]; }
        else if (DyyinFansHas(preferred,@"enumerateKeysAndObjectsUsingBlock:","v","@")) {
            void (^each)(int32_t,id,BOOL *) = ^(int32_t key,id value,BOOL *stop) { if (value) [badges addObject:@{@"raw":value,@"current":@NO}]; if (badges.count >= 300) *stop=YES; };
            DyyinFansCall(preferred,@"enumerateKeysAndObjectsUsingBlock:",@[each]);
        }
    }
    BOOL sawNegative = NO, conflict = NO, badgeExplicitlyBound = NO; NSNumber *chosenStatus = nil;
    for (NSDictionary *candidate in badges) {
        id badge = candidate[@"raw"];
        NSString *owner = DyyinFansString(DyyinFansFirst(badge,@[@"anchor_id",@"anchorId",@"anchorID"]));
        BOOL explicitOwner = DyyinFansUID(owner), current = [candidate[@"current"] boolValue];
        if ((explicitOwner && ![owner isEqual:anchor]) || (!explicitOwner && !current)) continue;
        NSNumber *level = DyyinFansInteger(DyyinFansRead(badge,@"level"));
        NSNumber *status = DyyinFansInteger(DyyinFansFirst(badge,@[@"user_fans_club_status",@"userFansClubStatus"]));
        if ((level && level.integerValue > 1000) || (status && status.integerValue > 2)) continue;
        if (status && status.integerValue == 0 && level.integerValue > 0) { conflict = YES; continue; }
        BOOL joined = (status && status.integerValue == 1) || (level.integerValue > 0 && (!status || status.integerValue == 2));
        if (joined && explicitOwner && [owner isEqual:anchor]) badgeExplicitlyBound = YES;
        if (joined) {
            BOOL replace = ![row[@"clubState"] isEqual:@"joined"] || level.integerValue > [row[@"clubLevel"] integerValue];
            if (replace) {
                row[@"clubState"] = @"joined"; if (level.integerValue > 0) row[@"clubLevel"] = level;
                NSString *candidateName = DyyinFansClubNameFromInfo(badge);
                if (candidateName.length) { row[@"clubName"] = candidateName; row[@"clubNameSource"] = @"card"; }
                chosenStatus = status;
            } else {
                NSString *candidateName = DyyinFansClubNameFromInfo(badge);
                if (candidateName.length && !DyyinFansValidClubName(row[@"clubName"])) { row[@"clubName"] = candidateName; row[@"clubNameSource"] = @"card"; }
                if (status && chosenStatus && ![status isEqual:chosenStatus]) chosenStatus=nil;
            }
        } else if (status && status.integerValue == 0 && level && level.integerValue == 0 && authenticated) sawNegative=YES;
    }
    if ([row[@"clubState"] isEqual:@"joined"]) {

        if (chosenStatus) row[@"light"] = chosenStatus.integerValue == 1 ? @"lit" : @"unlit";
    } else if (sawNegative && !conflict) row[@"clubState"] = @"not_joined";
    id subscription = rawMatches ? DyyinFansPresent(raw,@[@"subscribe"],@"hasSubscribe") : nil;
    NSString *memberOwner = DyyinFansString(DyyinFansFirst(subscription,@[@"anchor_id",@"anchorId",@"anchorID"]));
    BOOL memberBound = subscription && (!DyyinFansUID(memberOwner) || [memberOwner isEqual:anchor]);
    NSNumber *member = DyyinFansBoolean(DyyinFansFirst(subscription,@[@"is_member",@"isMember"]));
    NSNumber *memberLevelValue = DyyinFansInteger(DyyinFansRead(subscription,@"level"));
    // subscribeInfo/memberEntranceInfo 与 subscribe 对照：任一处有正证据以其为准。
    NSMutableDictionary *memberEvidence = [NSMutableDictionary dictionary];
    if (subscription) DyyinFansMemberEvidence(subscription, memberEvidence, 0);
    if (rawMatches) {
        DyyinFansMemberEvidence(DyyinFansRead(raw,@"memberEntranceInfo"), memberEvidence, 0);
        DyyinFansMemberEvidence(DyyinFansRead(raw,@"subscribeInfo"), memberEvidence, 0);
    }
    if (profileMatches) {
        DyyinFansMemberEvidence(DyyinFansRead(profile,@"subscribeInfo"), memberEvidence, 0);
        DyyinFansMemberEvidence(DyyinFansRead(profile,@"memberEntranceInfo"), memberEvidence, 0);
    }
    BOOL memberPositive = member.boolValue || memberLevelValue.integerValue > 0 ||
        [memberEvidence[@"flag"] boolValue] || [memberEvidence[@"level"] integerValue] > 0 ||
        [memberEvidence[@"badge"] boolValue] || [memberEvidence[@"expireFlag"] boolValue];
    if (memberBound && memberPositive) {
        row[@"memberState"] = @"member";
        NSNumber *level = memberLevelValue.integerValue > 0 ? memberLevelValue : memberEvidence[@"level"];
        if ([level integerValue] > 0 && [level integerValue] <= 1000) row[@"memberLevel"] = level;
        if ([memberEvidence[@"start"] doubleValue] > 1e9) row[@"memberStart"] = memberEvidence[@"start"];
        if ([memberEvidence[@"expire"] doubleValue] > 1e9) row[@"memberExpire"] = memberEvidence[@"expire"];
        if ([memberEvidence[@"buyType"] integerValue] > 0) row[@"memberBuyType"] = memberEvidence[@"buyType"];
        if ([memberEvidence[@"typeText"] length]) row[@"memberTypeText"] = memberEvidence[@"typeText"];
    } else if (memberBound && member && !member.boolValue && (authenticated || roomBound)) {
        // 查自己或主播开播（有房间上下文）时 isMember=false 可信；查别人且主播未开播时
        // 该字段可能是房间上下文缺失的默认值（真机已证开过会员也返回 false），保持待确认避免假阴性。
        row[@"memberState"] = @"not_member";
    }
    NSMutableDictionary *guardian = [NSMutableDictionary dictionary]; NSUInteger guardianBudget = 600;
    if (rawMatches) DyyinFansScanGuardian(raw, guardian, 0, &guardianBudget);
    if (profileMatches) DyyinFansScanGuardian(profile, guardian, 0, &guardianBudget);
    if (subscription) DyyinFansScanGuardian(subscription, guardian, 0, &guardianBudget);
    for (NSDictionary *candidate in badges) DyyinFansScanGuardian(candidate[@"raw"], guardian, 0, &guardianBudget);
    BOOL guardianBound = roomBound || badgeExplicitlyBound || (DyyinFansUID(memberOwner) && [memberOwner isEqual:anchor]);
    BOOL guardianSeen = [guardian[@"seen"] boolValue] || [guardian[@"badge"] boolValue];
    NSNumber *guardianFlag = guardian[@"flag"];
    // 星守护确证字段（1.1-13 诊断定位）：userData.fansClub.data_p.userGuardStatus / guardExpiredTime。
    // userProfile.fansClub.data_p 无此字段，只读 rawCurrentBadge。card 为 target+anchor 定向查询，
    // anchorId 自带且不符时才否决绑定（同会员逻辑）。
    NSNumber *guardStatus = rawCurrentBadge ? DyyinFansInteger(DyyinFansFirst(rawCurrentBadge, @[@"userGuardStatus", @"user_guard_status"])) : nil;
    NSTimeInterval guardExpire = rawCurrentBadge ? DyyinFansGuardExpireSeconds(DyyinFansFirst(rawCurrentBadge, @[@"guardExpiredTime", @"guard_expired_time"])) : 0;
    NSString *guardOwner = rawCurrentBadge ? DyyinFansString(DyyinFansFirst(rawCurrentBadge, @[@"anchor_id", @"anchorId", @"anchorID"])) : @"";
    BOOL guardBound = rawMatches && rawCurrentBadge && (!DyyinFansUID(guardOwner) || [guardOwner isEqual:anchor]);
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (guardBound && (guardStatus || guardExpire > 0)) {
        // 正证据可信：状态>0 或未过期即已开通。两者皆0/过期且粉丝团已加入才判未开通；
        // 未加入/无数据（level=0）保持待确认，避免离线假阴性。
        if (guardStatus.integerValue > 0 || guardExpire > now) {
            row[@"guardianState"] = @"guardian";
            if (guardExpire > 0) {
                row[@"guardianExpire"] = @(guardExpire);
                if (guardExpire > now) row[@"guardianDays"] = @((NSInteger)ceil((guardExpire - now) / 86400));
            }
            if (guardian[@"level"]) row[@"guardianLevel"] = guardian[@"level"];
        } else if ((authenticated || roomBound) && ([row[@"clubState"] isEqual:@"joined"] || [DyyinFansInteger(DyyinFansRead(rawCurrentBadge, @"level")) integerValue] > 0)) {
            // 负证据仅查自己/主播开播可信；查别人未开播 status=0 是离线默认值（真机已证），保持待确认。
            row[@"guardianState"] = @"not_guardian";
        } else if (!authenticated && !roomBound) row[@"guardianOffline"] = @YES;
    } else if (guardianBound && guardianSeen) {
        BOOL active = guardianFlag ? guardianFlag.boolValue : ([guardian[@"badge"] boolValue] || [guardian[@"level"] integerValue] > 0 || [guardian[@"days"] integerValue] > 0);
        if (active || authenticated || roomBound) {
            row[@"guardianState"] = active ? @"guardian" : @"not_guardian";
            if (active && guardian[@"level"]) row[@"guardianLevel"] = guardian[@"level"];
            if (active && guardian[@"days"]) row[@"guardianDays"] = guardian[@"days"];
        }
    } else if (authenticated && [row[@"clubState"] isEqual:@"joined"] && !guardianSeen) {
        // 查自己且粉丝团已确认、响应完整却无任何守护字段，推断未开通。
        row[@"guardianState"] = @"not_guardian";
    }
    // 徽章正证据覆盖 guard 字段假阴性（开播/离线 card 均适用）；无徽章不下负结论。
    NSNumber *guardBadgeLevel = rawMatches ? DyyinFansStarGuardBadgeLevel(raw) : nil;
    if (!guardBadgeLevel && profileMatches) guardBadgeLevel = DyyinFansStarGuardBadgeLevel(profile);
    if (guardBadgeLevel) {
        row[@"guardianState"] = @"guardian";
        [row removeObjectForKey:@"guardianOffline"];
        if (guardBadgeLevel.integerValue > 0) row[@"guardianLevel"] = guardBadgeLevel;
    }
    if ([row[@"guardianState"] isEqual:@"guardian"]) {
        if ([guardian[@"start"] doubleValue] > 1e9) row[@"guardianStart"] = guardian[@"start"];
        if ([guardian[@"totalDays"] integerValue] > 0) row[@"guardianTotalDays"] = guardian[@"totalDays"];
        else if ([guardian[@"days"] integerValue] > 0 && !row[@"guardianDays"]) row[@"guardianDays"] = guardian[@"days"];
        if ([guardian[@"expire"] doubleValue] > 1e9 && !row[@"guardianExpire"]) row[@"guardianExpire"] = guardian[@"expire"];
    }
    for (id u in @[rawMatches ? raw : NSNull.null, profileMatches ? profile : NSNull.null]) {
        if (u==NSNull.null) continue;
        NSDictionary *bu=DyyinFansBadgeURLs(u);
        for (NSString *k in bu) if (!row[k] || ([row[k] isKindOfClass:NSString.class] && ![row[k] length])) row[k]=bu[k];
    }
    DyyinFansFillClubBadgeURL(row);
    DyyinFansFillClubName(row,anchor);
    // 会员徽章图本身即正证据（年会变体 subscribe 字段常全0，徽章不隐藏）。
    if ((row[@"memberBadgeURL"] || row[@"memberBadgeURI"]) && ![row[@"memberState"] isEqual:@"member"])
        row[@"memberState"] = @"member";
    BOOL confirmed = [row[@"clubState"] isEqual:@"joined"] || [row[@"memberState"] isEqual:@"member"];
    BOOL absent = [row[@"clubState"] isEqual:@"not_joined"] && [row[@"memberState"] isEqual:@"not_member"];
    row[@"state"] = confirmed ? @"confirmed" : absent ? @"absent" : @"unknown";
    NSMutableArray *reasons = [NSMutableArray array];
    if ([row[@"clubState"] isEqual:@"unknown"]) [reasons addObject:conflict ? @"灯牌字段不一致" : @"灯牌关系未确认"];
    else if ([row[@"clubState"] isEqual:@"joined"] && [row[@"light"] isEqual:@"unknown"]) [reasons addObject:@"亮灭状态未返回"];
    if ([row[@"memberState"] isEqual:@"unknown"]) [reasons addObject:!subscription ? @"专属会员关系未返回" : (!authenticated && !roomBound) ? @"主播未开播，离线会员返回值不可信，待开播核对" : @"专属会员字段未确认"];
    row[@"reason"] = [reasons componentsJoinedByString:@"；"]; row[@"source"] = @"抖音原生直播资料";
    return [row copy];
}


// 官方名单项里的专属会员广谱扫描：只认 subscribe/member 相关键，粉丝团自身的 level/status 不算会员。
static BOOL DyyinFansMemberContainerKey(NSString *lower) {
    return [lower containsString:@"subscribe"] || [lower containsString:@"subscription"] ||
        [@[@"member_info",@"memberinfo",@"member_data",@"memberdata",@"member_detail",@"memberdetail"] containsObject:lower];
}
static void DyyinFansScanMemberIn(id value, NSMutableDictionary *found, NSUInteger depth, NSUInteger *budget, BOOL inMember, BOOL inClub) {
    if (!value || value == NSNull.null || depth > 5 || !*budget) return;
    (*budget)--;
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) { if (!*budget) break; DyyinFansScanMemberIn(item, found, depth + 1, budget, inMember, inClub); }
        return;
    }
    if ([value isKindOfClass:NSString.class]) {
        if ([value containsString:@"专属会员"] || [[value lowercaseString] containsString:@"subscribe_new"]) { found[@"seen"] = @YES; found[@"badge"] = @YES; }
        return;
    }
    if (![value isKindOfClass:NSDictionary.class]) return;
    for (id keyObject in value) {
        if (!*budget) break;
        if (![keyObject isKindOfClass:NSString.class]) continue;
        NSString *key = keyObject;
        id item = value[key];
        NSString *lower = [key lowercaseString];
        BOOL clubKey = [@[@"user_fansclub_info",@"userfansclubinfo",@"fansclub_info",@"fans_club",@"fansclub"] containsObject:lower];
        if (!inMember && DyyinFansMemberContainerKey(lower)) {
            found[@"seen"] = @YES;
            if ([item isKindOfClass:NSDictionary.class] || [item isKindOfClass:NSArray.class])
                DyyinFansScanMemberIn(item, found, depth + 1, budget, YES, NO);
            else {
                NSNumber *flag = DyyinFansBoolean(item);
                if (!flag) { NSNumber *number = DyyinFansGuardianNumber(item, 100000); if (number) flag = @(number.integerValue > 0); }
                if (flag && !found[@"flag"]) found[@"flag"] = flag;
            }
            continue;
        }
        if ([@[@"is_member",@"ismember",@"member_status",@"memberstatus",@"subscribe_status",@"subscribestatus",@"is_subscribe",@"issubscribe",@"is_subscribed",@"issubscribed"] containsObject:lower]) {
            found[@"seen"] = @YES;
            NSNumber *flag = DyyinFansBoolean(item);
            if (!flag) { NSNumber *status = DyyinFansGuardianNumber(item, 100); if (status) flag = @(status.integerValue > 0); }
            if (flag && !found[@"flag"]) found[@"flag"] = flag;
            continue;
        }
        if (!inClub && [@[@"member_level",@"memberlevel",@"subscribe_level",@"subscribelevel",@"subscription_level",@"subscriptionlevel"] containsObject:lower]) {
            NSNumber *level = DyyinFansGuardianNumber(item, 1000);
            if (level) { found[@"seen"] = @YES; if (!found[@"level"] || level.integerValue > [found[@"level"] integerValue]) found[@"level"] = level; }
            continue;
        }
        BOOL expireKey = [lower containsString:@"expire"] || [lower containsString:@"end_time"] || [lower containsString:@"valid_until"];
        if (expireKey && (inMember || [lower containsString:@"subscribe"] || [lower containsString:@"member"])) {
            double stamp = [DyyinFansString(item) doubleValue];
            if (stamp >= 1e12) stamp /= 1000.0;
            if (stamp > 0) { found[@"seen"] = @YES; found[@"expireFlag"] = @(stamp > NSDate.date.timeIntervalSince1970); if (stamp > 1e9) found[@"expire"] = @(stamp); }
            continue;
        }
        // 1.1-31 会员详情字段（仅会员容器内，避免误读主播/粉丝团时间）。
        if (inMember && [@[@"start_time",@"starttime",@"subscribe_time",@"subscribetime",@"open_time",@"opentime",@"join_time",@"jointime",@"create_time",@"createtime",@"begin_time",@"begintime"] containsObject:lower]) {
            double stamp = [DyyinFansString(item) doubleValue];
            if (stamp >= 1e12) stamp /= 1000.0;
            if (stamp > 1e9 && stamp < NSDate.date.timeIntervalSince1970 + 86400) { found[@"seen"] = @YES; if (!found[@"start"]) found[@"start"] = @(stamp); }
            continue;
        }
        if (inMember && [@[@"buy_type",@"buytype",@"subscribe_type",@"subscribetype",@"period_type",@"periodtype",@"duration_days",@"durationdays",@"valid_days",@"validdays",@"identity_type",@"identitytype"] containsObject:lower]) {
            NSNumber *value = DyyinFansGuardianNumber(item, 100000);
            if (value && value.integerValue > 0) { found[@"seen"] = @YES; if (!found[@"buyType"]) found[@"buyType"] = value; }
            continue;
        }
        if (inMember && [@[@"subscribe_type_name",@"type_name",@"period_name",@"package_name",@"buy_type_name",@"duration_name"] containsObject:lower]) {
            NSString *text = DyyinFansString(item);
            if (text.length && text.length <= 32) { found[@"seen"] = @YES; if (!found[@"typeText"]) found[@"typeText"] = text; }
            continue;
        }
        if (inMember && [lower isEqual:@"level"]) {
            NSNumber *level = DyyinFansGuardianNumber(item, 1000);
            if (level && (!found[@"level"] || level.integerValue > [found[@"level"] integerValue])) found[@"level"] = level;
            continue;
        }
        if (inMember && [@[@"status",@"enabled",@"is_open",@"open",@"active",@"is_active"] containsObject:lower]) {
            NSNumber *flag = DyyinFansBoolean(item);
            if (!flag) { NSNumber *status = DyyinFansGuardianNumber(item, 100); if (status) flag = @(status.integerValue > 0); }
            if (flag && !found[@"flag"]) found[@"flag"] = flag;
            continue;
        }
        if ([item isKindOfClass:NSDictionary.class] || [item isKindOfClass:NSArray.class] || [item isKindOfClass:NSString.class])
            DyyinFansScanMemberIn(item, found, depth + 1, budget, inMember, inClub || clubKey);
    }
}
NSDictionary *DyyinFansOfficialListRow(NSDictionary *item, NSDictionary *parsed, NSDictionary *entry) {
    NSMutableDictionary *row = [DyyinFansLibraryRow(entry,@"confirmed",@"") mutableCopy];
    NSDictionary *anchor = [item[@"anchor_info"] isKindOfClass:NSDictionary.class] ? item[@"anchor_info"] :
        [item[@"anchorInfo"] isKindOfClass:NSDictionary.class] ? item[@"anchorInfo"] : @{};
    NSDictionary *club = [item[@"user_fansclub_info"] isKindOfClass:NSDictionary.class] ? item[@"user_fansclub_info"] :
        [item[@"userFansclubInfo"] isKindOfClass:NSDictionary.class] ? item[@"userFansclubInfo"] : @{};
    // 主播消费等级只从 anchor_info 解析，绝不拿查询对象自己的等级冒充。
    NSDictionary *anchorPerson = DyyinFansPerson(anchor);
    NSMutableDictionary *enriched = [entry mutableCopy];
    if (DyyinFansUID(parsed[@"uid"])) enriched[@"uid"] = parsed[@"uid"];
    if (!DyyinFansString(enriched[@"avatarURL"]).length && [parsed[@"avatarURLs"] isKindOfClass:NSArray.class] && [parsed[@"avatarURLs"] count])
        enriched[@"avatarURL"] = parsed[@"avatarURLs"][0];
    if (!DyyinFansString(enriched[@"handle"]).length && DyyinFansString(anchorPerson[@"handle"]).length) enriched[@"handle"] = anchorPerson[@"handle"];
    if (!DyyinFansString(enriched[@"name"]).length && DyyinFansString(anchorPerson[@"name"]).length) enriched[@"name"] = anchorPerson[@"name"];
    if ([anchorPerson[@"payLevel"] isKindOfClass:NSNumber.class]) enriched[@"payLevel"] = anchorPerson[@"payLevel"];
    if ([anchorPerson[@"payDiamond"] isKindOfClass:NSNumber.class]) enriched[@"payDiamond"] = anchorPerson[@"payDiamond"];
    if ([anchorPerson[@"payDiamondMin"] isKindOfClass:NSNumber.class]) enriched[@"payDiamondMin"] = anchorPerson[@"payDiamondMin"];
    if ([anchorPerson[@"payDiamondMax"] isKindOfClass:NSNumber.class]) enriched[@"payDiamondMax"] = anchorPerson[@"payDiamondMax"];
    row[@"entry"] = [enriched copy];
    row[@"clubState"] = @"joined";
    if ([parsed[@"level"] isKindOfClass:NSNumber.class] && [parsed[@"level"] integerValue] > 0) row[@"clubLevel"] = parsed[@"level"];
    NSString *lamp = DyyinFansString(parsed[@"lamp_status"]);
    row[@"light"] = [lamp isEqual:@"1"] ? @"lit" : [lamp isEqual:@"2"] ? @"unlit" : @"unknown";
    NSString *officialClubName = DyyinFansClubNameFromInfo(club);
    if (!officialClubName.length) officialClubName = DyyinFansClubNameFromInfo(item[@"club_info"] ?: item[@"clubInfo"]);
    if (officialClubName.length) { row[@"clubName"] = officialClubName; row[@"clubNameSource"] = @"card"; }
    // 会员/守护字段在名单项的关系部分里找，anchor_info 是主播本人资料，排除以免张冠李戴。
    NSMutableDictionary *relation = [item mutableCopy];
    [relation removeObjectForKey:@"anchor_info"]; [relation removeObjectForKey:@"anchorInfo"];
    NSMutableDictionary *member = [NSMutableDictionary dictionary]; NSUInteger memberBudget = 600;
    DyyinFansScanMemberIn(relation, member, 0, &memberBudget, NO, NO);
    if (![member[@"seen"] boolValue]) {
        // 查自己、名单完整且该项无任何会员字段，推断未加入专属会员（字段未知，存在误判风险）。
        row[@"memberState"] = @"not_member";
    } else {
        NSNumber *flag = member[@"flag"];
        BOOL active = flag ? flag.boolValue : ([member[@"badge"] boolValue] || [member[@"level"] integerValue] > 0 ||
            (member[@"expireFlag"] && [member[@"expireFlag"] boolValue]));
        BOOL inactive = (flag && !flag.boolValue) || (member[@"expireFlag"] && ![member[@"expireFlag"] boolValue] && ![member[@"level"] integerValue]);
        if (active) {
            row[@"memberState"] = @"member";
            if ([member[@"level"] integerValue] > 0) row[@"memberLevel"] = member[@"level"];
            if ([member[@"start"] doubleValue] > 1e9) row[@"memberStart"] = member[@"start"];
            if ([member[@"expire"] doubleValue] > 1e9) row[@"memberExpire"] = member[@"expire"];
            if ([member[@"buyType"] integerValue] > 0) row[@"memberBuyType"] = member[@"buyType"];
            if ([member[@"typeText"] length]) row[@"memberTypeText"] = member[@"typeText"];
        } else if (inactive) row[@"memberState"] = @"not_member";
        else row[@"reason"] = @"专属会员字段未确认";
    }
    NSMutableDictionary *guardian = [NSMutableDictionary dictionary]; NSUInteger guardianBudget = 600;
    DyyinFansScanGuardian(relation, guardian, 0, &guardianBudget);
    BOOL guardianSeen = [guardian[@"seen"] boolValue] || [guardian[@"badge"] boolValue];
    if (!guardianSeen) {
        // 同上推断：无任何守护字段视为未开通星守护。
        row[@"guardianState"] = @"not_guardian";
    } else {
        NSNumber *flag = guardian[@"flag"];
        NSTimeInterval expire = [guardian[@"expire"] doubleValue];
        NSTimeInterval now = NSDate.date.timeIntervalSince1970;
        BOOL active = (flag && flag.boolValue) || expire > now ||
            (!flag && ([guardian[@"badge"] boolValue] || [guardian[@"level"] integerValue] > 0 || [guardian[@"days"] integerValue] > 0));
        row[@"guardianState"] = active ? @"guardian" : @"not_guardian";
        if (active && guardian[@"level"]) row[@"guardianLevel"] = guardian[@"level"];
        if (active && expire > 0) {
            row[@"guardianExpire"] = @(expire);
            if (expire > now) row[@"guardianDays"] = @((NSInteger)ceil((expire - now) / 86400));
        } else if (active && guardian[@"days"]) row[@"guardianDays"] = guardian[@"days"];
        if (active && [guardian[@"start"] doubleValue] > 1e9) row[@"guardianStart"] = guardian[@"start"];
        if (active && [guardian[@"totalDays"] integerValue] > 0) row[@"guardianTotalDays"] = guardian[@"totalDays"];
    }
    // 灯牌徽章证据提取（含人气榜红色徽章判定）；行内显示本地橙胶囊优先，拼图只作本地图不可用时兜底
    for (id u in @[relation, DyyinFansFirst(relation,@[@"user_info",@"userInfo",@"user"]) ?: NSNull.null, club]) {
        if (u==NSNull.null) continue;
        NSDictionary *bu=DyyinFansBadgeURLs(u);
        for (NSString *k in bu) if (!row[k] || ([row[k] isKindOfClass:NSString.class] && ![row[k] length])) row[k]=bu[k];
        if (row[@"clubBadgeURL"]) break;
    }
    DyyinFansFillClubBadgeURL(row);
    DyyinFansFillClubName(row,DyyinFansString(enriched[@"uid"]));
    row[@"source"] = @"官方粉丝团名单";
    return [row copy];
}

static NSDictionary *DyyinFansDiamondBounds(id rawMinimum,id rawMaximum) {
    NSNumber *minimum=DyyinFansInteger(rawMinimum),*maximum=DyyinFansInteger(rawMaximum);
    if (minimum && maximum && maximum.longLongValue>minimum.longLongValue) return @{@"minimum":minimum,@"maximum":maximum};
    if (minimum.longLongValue>0 && (!maximum || maximum.longLongValue==0)) return @{@"minimum":minimum};
    if (!minimum && maximum.longLongValue>0) return @{@"maximum":maximum};
    return @{};
}
static NSString *DyyinFansDiamondNumber(NSNumber *number) {
    NSMutableString *digits=[number.stringValue mutableCopy];
    for (NSInteger index=(NSInteger)digits.length-3;index>0;index-=3) [digits insertString:@"," atIndex:(NSUInteger)index];
    return [digits stringByAppendingString:@" 钻石"];
}
NSString *DyyinFansDiamondRangeText(NSNumber *minimum,NSNumber *maximum) {
    NSDictionary *bounds=DyyinFansDiamondBounds(minimum,maximum);
    if (!bounds.count) return @"等级钻石区间暂未返回\n非实际消费金额";

    return [NSString stringWithFormat:@"等级钻石区间\n下限：%@\n上限：%@\n非实际消费金额",
        bounds[@"minimum"] ? DyyinFansDiamondNumber(bounds[@"minimum"]) : @"暂未返回",
        bounds[@"maximum"] ? DyyinFansDiamondNumber(bounds[@"maximum"]) : @"暂未返回"];
}

static NSString *DyyinFansDiamondShort(long long value) {
    if (value < 10000) return [NSString stringWithFormat:@"%lld",value];
    NSString *text=[NSString stringWithFormat:@"%.1f万",value/10000.0];
    return [text stringByReplacingOccurrencesOfString:@".0万" withString:@"万"];
}
static NSString *DyyinFansYuanShort(long long diamonds) { // 10钻=1元
    return DyyinFansDiamondShort(diamonds/10);
}
NSString *DyyinFansDiamondAmountText(NSNumber *exact, NSNumber *minimum, NSNumber *maximum) {
    if (exact.longLongValue > 0) return [NSString stringWithFormat:@"约%@钻（约%@元）",DyyinFansDiamondShort(exact.longLongValue),DyyinFansYuanShort(exact.longLongValue)];
    NSDictionary *bounds=DyyinFansDiamondBounds(minimum,maximum);
    NSNumber *lo=bounds[@"minimum"],*hi=bounds[@"maximum"];
    if (lo && hi) return [NSString stringWithFormat:@"约%@~%@钻（约%@~%@元）",DyyinFansDiamondShort(lo.longLongValue),DyyinFansDiamondShort(hi.longLongValue),DyyinFansYuanShort(lo.longLongValue),DyyinFansYuanShort(hi.longLongValue)];
    if (lo) return [NSString stringWithFormat:@"约%@钻以上（约%@元以上）",DyyinFansDiamondShort(lo.longLongValue),DyyinFansYuanShort(lo.longLongValue)];
    if (hi) return [NSString stringWithFormat:@"约%@钻以内（约%@元以内）",DyyinFansDiamondShort(hi.longLongValue),DyyinFansYuanShort(hi.longLongValue)];
    return @"";
}

@implementation DyyinFansResultV103
- (void)mergeGradeFromResult:(DyyinFansResultV103 *)result {
    NSNumber *level=DyyinFansInteger(result.level);
    if (!level || level.integerValue>1000 || !DyyinFansSamePerson(self.person,result.person)) return;
    BOOL same=[DyyinFansInteger(self.level) isEqual:level];
    NSNumber *newMinimum=DyyinFansInteger(result.minimum),*newMaximum=DyyinFansInteger(result.maximum);
    NSNumber *minimum=newMinimum ?: (same ? DyyinFansInteger(self.minimum) : nil),*maximum=newMaximum ?: (same ? DyyinFansInteger(self.maximum) : nil);
    if (minimum && maximum && maximum.longLongValue<=minimum.longLongValue) { minimum=newMinimum; maximum=newMaximum; }
    NSDictionary *bounds=DyyinFansDiamondBounds(minimum,maximum);
    self.level=level; self.minimum=bounds[@"minimum"]; self.maximum=bounds[@"maximum"];
}
+ (instancetype)fromUser:(id)user target:(NSDictionary *)target error:(NSError **)error {
    return [self fromUser:user target:target anchor:nil error:error];
}
+ (instancetype)fromUser:(id)user target:(NSDictionary *)target anchor:(NSDictionary *)anchor error:(NSError **)error {
    NSDictionary *identity = DyyinFansPerson(user);
    if (!DyyinFansSamePerson(target, identity)) { if (error) *error = DyyinFansError(409, @"返回的用户与查询对象不一致，已忽略这次结果。"); return nil; }
    DyyinFansResultV103 *result = [self new];
    NSMutableDictionary *person = [target mutableCopy];
    for (NSString *key in identity) if (DyyinFansString(identity[key]).length) person[key] = identity[key];
    result.person = person; result.anchor = anchor; result.date = NSDate.date;
    id grade = DyyinFansFirst(user, @[@"pay_grade", @"payGrade"]);
    if (DyyinFansRead(user, @"hasPayGrade") && ![DyyinFansRead(user, @"hasPayGrade") boolValue]) grade = nil;
    NSNumber *level = DyyinFansInteger(DyyinFansRead(grade, @"level"));
    if (level && level.integerValue <= 1000) result.level = level;
    NSDictionary *bounds=DyyinFansDiamondBounds(DyyinFansFirst(grade,@[@"this_grade_min_diamond",@"thisGradeMinDiamond"]),DyyinFansFirst(grade,@[@"this_grade_max_diamond",@"thisGradeMaxDiamond"]));
    if (result.level) { result.minimum=bounds[@"minimum"]; result.maximum=bounds[@"maximum"]; }
    if ([identity[@"payDiamond"] isKindOfClass:NSNumber.class]) result.diamond=identity[@"payDiamond"];
    id fans = DyyinFansFirst(user, @[@"fans_club", @"fansClub"]);
    if (DyyinFansRead(user, @"hasFansClub") && ![DyyinFansRead(user, @"hasFansClub") boolValue]) fans = nil;
    NSMutableArray *rawClubs = [NSMutableArray array];
    BOOL currentPresent = !DyyinFansRead(fans, @"hasData_p") || [DyyinFansRead(fans, @"hasData_p") boolValue];
    id current = currentPresent ? ([fans isKindOfClass:NSDictionary.class] ? DyyinFansRead(fans, @"data") : DyyinFansRead(fans, @"data_p")) : nil;
    if (current) [rawClubs addObject:current];
    id preferred = DyyinFansFirst(fans, @[@"prefer_data", @"preferData"]);
    if ([preferred isKindOfClass:NSDictionary.class]) [rawClubs addObjectsFromArray:[preferred allValues]];
    else if (DyyinFansHas(preferred, @"enumerateKeysAndObjectsUsingBlock:", "v", "@")) {
        void (^each)(int32_t, id, BOOL *) = ^(int32_t key, id value, BOOL *stop) {
            if (value) [rawClubs addObject:value]; if (rawClubs.count >= 300) *stop = YES;
        };
        DyyinFansCall(preferred, @"enumerateKeysAndObjectsUsingBlock:", @[each]);
    }
    NSMutableDictionary *clubs = [NSMutableDictionary dictionary];
    for (id raw in rawClubs) {
        NSDictionary *club = DyyinFansClub(raw); if (!club) continue;
        if (raw == current && anchor && DyyinFansUID(anchor[@"uid"]) && DyyinFansUID(anchor[@"roomID"]) && ![club[@"anchorUID"] length] && [club[@"level"] integerValue] > 0) {
            NSMutableDictionary *contextual = [club mutableCopy]; contextual[@"anchorUID"] = anchor[@"uid"]; contextual[@"anchorName"] = DyyinFansPersonName(anchor); contextual[@"avatarURL"] = anchor[@"avatarURL"] ?: @""; club = contextual;
        }
        NSString *key = [club[@"anchorUID"] length] ? club[@"anchorUID"] : [@"name:" stringByAppendingString:club[@"clubName"]];
        NSDictionary *old = clubs[key];
        if (!old || [club[@"level"] integerValue] > [old[@"level"] integerValue]) clubs[key] = club;
    }
    result.clubs = [clubs.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult order = [@( [b[@"level"] integerValue]) compare:@([a[@"level"] integerValue])];
        return order == NSOrderedSame ? [a[@"clubName"] compare:b[@"clubName"]] : order;
    }];
    result.source = @"抖音直播服务";
    result.notice = result.clubs.count ? @"已取得本次可查询的灯牌。" : @"暂未取得可确认的灯牌，不代表未加入。";
    return result;
}
+ (instancetype)fromProfileResponse:(id)response target:(NSDictionary *)target anchor:(NSDictionary *)anchor error:(NSError **)error {
    id data = DyyinFansResponseData(response);
    id raw = DyyinFansPresent(data,@[@"user_data",@"userData",@"user"],@"hasUserData");
    if (!raw && DyyinFansSamePerson(target,DyyinFansPerson(data))) raw=data;
    DyyinFansResultV103 *result = raw ? [self fromUser:raw target:target anchor:anchor error:nil] : nil;
    id profile = DyyinFansPresent(data,@[@"user_profile",@"userProfile"],@"hasUserProfile");
    id base = DyyinFansPresent(profile,@[@"base_info",@"baseInfo"],@"hasBaseInfo") ?: profile;
    NSDictionary *identity = DyyinFansPerson(base);
    if (DyyinFansSamePerson(target,identity)) {
        NSMutableDictionary *combined = [identity mutableCopy];
        id fans = DyyinFansFirst(profile,@[@"fans_club",@"fansClub"]); if (fans) combined[@"fans_club"] = fans;
        id grade = DyyinFansFirst(profile,@[@"pay_grade",@"payGrade"]); if (grade) combined[@"pay_grade"] = grade;
        DyyinFansResultV103 *card = [self fromUser:combined target:target anchor:anchor error:nil];
        if (!result) result = card;
        else {
            if (!result.level || [result.level isEqual:card.level]) [result mergeGradeFromResult:card];
            NSMutableDictionary *clubs = [NSMutableDictionary dictionary];
            for (NSDictionary *club in [result.clubs arrayByAddingObjectsFromArray:card.clubs ?: @[]]) {
                NSString *key = [club[@"anchorUID"] length] ? club[@"anchorUID"] : [@"name:" stringByAppendingString:club[@"clubName"]];
                clubs[key] = club;
            }
            result.clubs = clubs.allValues;
        }
    }
    if (!result && error) *error = DyyinFansError(409,@"暂未取得对应用户的资料，请稍后重试。");
    return result;
}
- (NSString *)shareText {
    NSMutableArray *lines = [NSMutableArray arrayWithObjects:DyyinFansPersonName(self.person), [@"UID：" stringByAppendingString:DyyinFansString(self.person[@"uid"])], nil];
    if ([self.person[@"handle"] length]) [lines addObject:[@"抖音号：" stringByAppendingString:self.person[@"handle"]]];
    [lines addObject:self.level ? [NSString stringWithFormat:@"消费等级：Lv.%@", self.level] : @"消费等级：未返回"];
    if (self.level) [lines addObject:DyyinFansDiamondRangeText(self.minimum,self.maximum)];
    for (NSDictionary *club in self.clubs) {
        NSString *name = [club[@"anchorName"] length] ? club[@"anchorName"] : [club[@"clubName"] length] ? club[@"clubName"] : club[@"anchorUID"];
        [lines addObject:[NSString stringWithFormat:@"%@ · 灯牌 %@", name, club[@"level"] ? [@"Lv." stringByAppendingString:[club[@"level"] stringValue]] : @"未返回"]];
    }
    NSArray *relations = [self.libraryRows sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSComparisonResult order = [@([b[@"clubLevel"] integerValue]) compare:@([a[@"clubLevel"] integerValue])];
        return order == NSOrderedSame ? [DyyinFansString(a[@"id"]) compare:DyyinFansString(b[@"id"])] : order;
    }];
    for (NSDictionary *row in relations) {
        if (![row[@"state"] isEqual:@"confirmed"]) continue;
        NSMutableArray *details = [NSMutableArray arrayWithObject:DyyinFansPersonName(row[@"entry"])];
        if ([row[@"clubState"] isEqual:@"joined"]) {
            [details addObject:row[@"clubLevel"] ? [NSString stringWithFormat:@"灯牌 Lv.%@",row[@"clubLevel"]] : @"已加入粉丝团"];
            [details addObject:[row[@"light"] isEqual:@"lit"] ? @"已点亮" : [row[@"light"] isEqual:@"unlit"] ? @"未点亮" : @"亮灭未确认"];
        }
        if ([row[@"memberState"] isEqual:@"member"]) [details addObject:row[@"memberLevel"] ? [NSString stringWithFormat:@"专属会员 Lv.%@",row[@"memberLevel"]] : @"专属会员"];
        [lines addObject:[details componentsJoinedByString:@" · "]];
    }
    if (self.notice.length) [lines addObject:self.notice];

    NSDateFormatter *format = [NSDateFormatter new]; format.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    if (self.date) [lines addObject:[@"查询时间：" stringByAppendingString:[format stringFromDate:self.date]]];
    return [lines componentsJoinedByString:@"\n"];
}
@end

// 备用数据源探针证据扫描（1.1-19）：homepage/subscribe-info/fansclub-me/ranklist 响应统一过这里。
// 只收集正证据与目标出现情况；是否可信由调用方按 targetFound/authenticated 决定，负证据不下结论。
static void DyyinFansProbeFindTarget(id value, NSString *targetUID, NSMutableDictionary *found, NSUInteger depth, NSUInteger *budget) {
    if (!value || value == NSNull.null || depth > 6 || !*budget || [found[@"targetFound"] boolValue]) return;
    (*budget)--;
    if ([value isKindOfClass:NSString.class]) {
        if ([value isEqual:targetUID]) found[@"targetFound"] = @YES;
        return;
    }
    if ([value isKindOfClass:NSNumber.class]) {
        if ([[value stringValue] isEqual:targetUID]) found[@"targetFound"] = @YES;
        return;
    }
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) { if (!*budget) break; DyyinFansProbeFindTarget(item, targetUID, found, depth + 1, budget); }
        return;
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        for (NSString *key in value) {
            if (!*budget) break;
            // 主播本人资料里的 uid 不是目标证据，跳过 anchor_info 子树避免误判。
            NSString *lower = [key lowercaseString];
            if ([lower isEqual:@"anchor_info"] || [lower isEqual:@"anchorinfo"] || [lower isEqual:@"anchor"]) continue;
            DyyinFansProbeFindTarget(value[key], targetUID, found, depth + 1, budget);
        }
    }
}
NSDictionary *DyyinFansProbeEvidence(id response, NSString *targetUID) {
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    if (![response isKindOfClass:NSDictionary.class]) return found;
    NSMutableDictionary *guardian = [NSMutableDictionary dictionary]; NSUInteger guardianBudget = 800;
    DyyinFansScanGuardian(response, guardian, 0, &guardianBudget);
    NSMutableDictionary *member = [NSMutableDictionary dictionary]; NSUInteger memberBudget = 800;
    DyyinFansScanMemberIn(response, member, 0, &memberBudget, NO, NO);
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if ([guardian[@"flag"] boolValue] || [guardian[@"badge"] boolValue] ||
        [guardian[@"level"] integerValue] > 0 || [guardian[@"days"] integerValue] > 0 ||
        [guardian[@"expire"] doubleValue] > now) {
        found[@"guardianFlag"] = @YES;
        if ([guardian[@"level"] integerValue] > 0) found[@"guardianLevel"] = guardian[@"level"];
        if ([guardian[@"days"] integerValue] > 0) found[@"guardianDays"] = guardian[@"days"];
        if ([guardian[@"expire"] doubleValue] > 0) found[@"guardianExpire"] = guardian[@"expire"];
        if ([guardian[@"start"] doubleValue] > 1e9) found[@"guardianStart"] = guardian[@"start"];
        if ([guardian[@"totalDays"] integerValue] > 0) found[@"guardianTotalDays"] = guardian[@"totalDays"];
    }
    if ([guardian[@"start"] doubleValue] > 1e9 && !found[@"guardianStart"]) found[@"guardianStart"] = guardian[@"start"];
    if ([guardian[@"totalDays"] integerValue] > 0 && !found[@"guardianTotalDays"]) found[@"guardianTotalDays"] = guardian[@"totalDays"];
    if (guardian[@"signUpGuard"]) found[@"signUpGuard"] = guardian[@"signUpGuard"];
    if (guardian[@"guardOnlineTime"]) found[@"guardOnlineTime"] = guardian[@"guardOnlineTime"];
    if ([member[@"flag"] boolValue] || [member[@"badge"] boolValue] ||
        [member[@"level"] integerValue] > 0 || [member[@"expireFlag"] boolValue]) {
        found[@"memberFlag"] = @YES;
        if ([member[@"level"] integerValue] > 0) found[@"memberLevel"] = member[@"level"];
    }
    if ([member[@"start"] doubleValue] > 1e9) found[@"memberStart"] = member[@"start"];
    if ([member[@"expire"] doubleValue] > 1e9) found[@"memberExpire"] = member[@"expire"];
    if ([member[@"buyType"] integerValue] > 0) found[@"memberBuyType"] = member[@"buyType"];
    if ([member[@"typeText"] isKindOfClass:NSString.class] && [member[@"typeText"] length]) found[@"memberTypeText"] = member[@"typeText"];
    if (DyyinFansUID(targetUID)) {
        NSUInteger budget = 1200;
        DyyinFansProbeFindTarget(response, targetUID, found, 0, &budget);
    }
    // ranklist 结构：data.ranks 名单里是否有目标（星守护榜判定用）。
    id data = DyyinFansRead(response, @"data");
    id ranks = [data isKindOfClass:NSDictionary.class] ? DyyinFansRead(data, @"ranks") : nil;
    // 1.1-29 守护名单候选接口的名单字段不一：list/users/members/guard_list 等都认。
    if (![ranks isKindOfClass:NSArray.class] && [data isKindOfClass:NSDictionary.class])
        ranks = DyyinFansFirst(data, @[@"list",@"users",@"members",@"guard_list",@"guardList",@"guardians",@"items",@"data_list"]);
    if (![ranks isKindOfClass:NSArray.class] && [data isKindOfClass:NSArray.class]) ranks = data;
    if ([ranks isKindOfClass:NSArray.class]) {
        found[@"ranksCount"] = @([ranks count]);
        NSString *label = DyyinFansString(DyyinFansFirst(data, @[@"label", @"title", @"rank_name", @"name"]));
        if ([label containsString:@"守护"]) found[@"guardLabel"] = @YES;
        for (id row in ranks) {
            if (![row isKindOfClass:NSDictionary.class]) continue;
            id user = DyyinFansFirst(row, @[@"user", @"user_info", @"userInfo"]) ?: row;
            NSString *uid = DyyinFansString(DyyinFansFirst(user, @[@"id_str", @"idStr", @"uid", @"user_id", @"id"]));
            if (DyyinFansUID(targetUID) && [uid isEqual:targetUID]) {
                found[@"targetInRanks"] = @YES;
                NSMutableDictionary *rowGuardian = [NSMutableDictionary dictionary]; NSUInteger rowBudget = 300;
                DyyinFansScanGuardian(row, rowGuardian, 0, &rowBudget);
                if ([rowGuardian[@"flag"] boolValue] || [rowGuardian[@"level"] integerValue] > 0 ||
                    [rowGuardian[@"expire"] doubleValue] > now) {
                    found[@"guardianFlag"] = @YES;
                    if ([rowGuardian[@"level"] integerValue] > 0) found[@"guardianLevel"] = rowGuardian[@"level"];
                    if ([rowGuardian[@"expire"] doubleValue] > 0) found[@"guardianExpire"] = rowGuardian[@"expire"];
                }
                // 守护天数：service_days/guard_days/days（名单行或user子对象）。
                NSNumber *days = DyyinFansInteger(DyyinFansFirst(row,
                    @[@"service_days",@"guard_days",@"guardian_days",@"days",@"guard_day"]));
                if (!days) days = DyyinFansInteger(DyyinFansFirst(user,
                    @[@"service_days",@"guard_days",@"guardian_days",@"days"]));
                if ([days integerValue] > 0) found[@"guardianDays"] = days;
                if ([rowGuardian[@"start"] doubleValue] > 1e9) found[@"guardianStart"] = rowGuardian[@"start"];
                if ([rowGuardian[@"totalDays"] integerValue] > 0) found[@"guardianTotalDays"] = rowGuardian[@"totalDays"];
                break;
            }
        }
    }
    return [found copy];
}
