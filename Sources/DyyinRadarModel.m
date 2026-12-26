// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRadarModel.h"
#import "DyyinRadarPolicy.h"
#import <objc/runtime.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>
NSString *const DyyinRadarVersionV103 = @"1.1.4";
NSString *const DyyinRadarName = @"特别关注";
NSNotificationName const DyyinRadarStoreChanged = @"DyyinRadar.StoreChanged";
NSNotificationName const DyyinRadarThemeChanged = @"DyyinRadar.ThemeChanged";
NSUInteger const DyyinRadarSignatureLimit = 2048;

NSString *DyyinRadarSignatureText(id value) {
    if (![value isKindOfClass:NSString.class]) return @"暂未读取";
    return [value length] ? value : @"（空简介）";
}

id DyyinRadarRead(id object, NSString *key) {
    if (!object || object == NSNull.null) return nil;
    if ([object isKindOfClass:NSDictionary.class]) {
        id value = object[key];
        return value == NSNull.null ? nil : value;
    }
    if (![object respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try { return [object valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}
id DyyinRadarFirst(id object, NSArray<NSString *> *keys) {
    for (NSString *key in keys) { id value = DyyinRadarRead(object, key); if (value) return value; }
    return nil;
}
NSString *DyyinRadarString(id value) {
    NSString *text = [value isKindOfClass:NSString.class] ? value :
        [value isKindOfClass:NSNumber.class] ? [value stringValue] : @"";
    return text.length > 8192 ? [text substringToIndex:8192] : text;
}
NSNumber *DyyinRadarCount(id value) {
    if (![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class]) return nil;
    NSString *text = DyyinRadarString(value);
    if (!text.length || text.length > 16 || [text rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location != NSNotFound) return nil;
    long long number = text.longLongValue;
    return number >= 0 && number <= 9007199254740991LL ? @(number) : nil;
}
BOOL DyyinRadarIdentifier(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 80) return NO;
    return [value rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location == NSNotFound;
}
BOOL DyyinRadarSet(id object, NSString *key, id value) {
    if (!object) return NO;
    @try { [object setValue:value forKey:key]; return YES; } @catch (__unused NSException *exception) { return NO; }
}
BOOL DyyinRadarHasMethod(id receiver, NSString *selector, const char *returns, const char *arguments) {
    NSMethodSignature *s = [receiver methodSignatureForSelector:NSSelectorFromString(selector)];
    if (!s || s.numberOfArguments != strlen(arguments) + 2 || !strchr(returns, s.methodReturnType[0])) return NO;
    for (NSUInteger i = 0; arguments[i]; i++) if ([s getArgumentTypeAtIndex:i + 2][0] != arguments[i]) return NO;
    return YES;
}
// 动态调用仅限已支持的 Objective-C ABI 类型。
id DyyinRadarCall(id receiver, NSString *selector, NSArray *arguments) {
    SEL sel = NSSelectorFromString(selector);
    if (!receiver || ![receiver respondsToSelector:sel]) return nil;
    NSMethodSignature *s = [receiver methodSignatureForSelector:sel];
    if (!s || s.numberOfArguments != arguments.count + 2) return nil;
    @try {
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:s];
        inv.target = receiver; inv.selector = sel;
        for (NSUInteger i = 0; i < arguments.count; i++) {
            id arg = arguments[i] == NSNull.null ? nil : arguments[i];
            const char *type = [s getArgumentTypeAtIndex:i + 2];
            switch (type[0]) {
                case '@': case '#': { id v = arg; [inv setArgument:&v atIndex:i + 2]; break; }
                case 'B': case 'c': { BOOL v = [arg boolValue]; [inv setArgument:&v atIndex:i + 2]; break; }
                case 'i': { int v = [arg intValue]; [inv setArgument:&v atIndex:i + 2]; break; }
                case 'I': { unsigned int v = [arg unsignedIntValue]; [inv setArgument:&v atIndex:i + 2]; break; }
                case 'q': { long long v = [arg longLongValue]; [inv setArgument:&v atIndex:i + 2]; break; }
                case 'Q': { unsigned long long v = [arg unsignedLongLongValue]; [inv setArgument:&v atIndex:i + 2]; break; }
                case 'd': { double v = [arg doubleValue]; [inv setArgument:&v atIndex:i + 2]; break; }
                default: return nil;
            }
        }
        [inv retainArguments];
        [inv invoke];
        switch (s.methodReturnType[0]) {
            case '@': case '#': { __unsafe_unretained id v = nil; [inv getReturnValue:&v]; return v; }
            case 'B': case 'c': { BOOL v = NO; [inv getReturnValue:&v]; return @(v); }
            case 'i': { int v = 0; [inv getReturnValue:&v]; return @(v); }
            case 'I': { unsigned int v = 0; [inv getReturnValue:&v]; return @(v); }
            case 'q': { long long v = 0; [inv getReturnValue:&v]; return @(v); }
            case 'Q': { unsigned long long v = 0; [inv getReturnValue:&v]; return @(v); }
            default: return nil;
        }
    } @catch (__unused NSException *exception) { return nil; }
}
static NSString *DyyinRadarURL(id model) {
    if ([model isKindOfClass:NSURL.class]) model = [model absoluteString];
    if ([model isKindOfClass:NSString.class]) {
        NSURL *url = [NSURL URLWithString:model];
        return [url.scheme isEqual:@"https"] && url.host.length && [model length] <= 2048 ? model : @"";
    }
    id list = [model isKindOfClass:NSArray.class] ? model : DyyinRadarFirst(model, @[@"url_list", @"URLList"]);
    if (![list isKindOfClass:NSArray.class]) return @"";
    for (id raw in list) { NSString *url = DyyinRadarURL(raw); if (url.length) return url; }
    return @"";
}
NSString *DyyinRadarDisplayName(NSDictionary *person) {
    for (NSString *key in @[@"note", @"remark", @"name", @"handle", @"uid"]) {
        NSString *text = [DyyinRadarString(person[key]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length) return text;
    }
    return @"关注对象";
}
NSString *DyyinRadarPersonSearchText(NSDictionary *person) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in @[@"note", @"remark", @"name", @"handle"]) if (DyyinRadarString(person[key]).length) [parts addObject:person[key]];
    return [parts componentsJoinedByString:@" "];
}
NSDictionary *DyyinRadarProfile(id value) {
    id nested = DyyinRadarFirst(value, @[@"user", @"user_info", @"userInfo"]);
    if (nested) value = nested;
    NSString *uid = DyyinRadarString(DyyinRadarFirst(value, @[@"uid", @"userID"]));
    if (!DyyinRadarIdentifier(uid) || [uid isEqualToString:@"0"]) return nil;
    NSString *handle = @"";
    for (NSString *key in @[@"unique_id", @"uniqueIDForShow", @"uniqueID", @"userUniqueId", @"customID", @"short_id", @"shortID"]) {
        NSString *candidate = DyyinRadarString(DyyinRadarRead(value, key));
        if (candidate.length && ![candidate isEqualToString:@"0"]) { handle = candidate; break; }
    }
    if (handle.length > 64) handle = [handle substringToIndex:64];
    NSString *name = DyyinRadarString(DyyinRadarFirst(value, @[@"nickname", @"name"]));
    if (name.length > 120) name = [name substringToIndex:120];
    NSMutableDictionary *result = [@{@"uid": uid, @"secUID": DyyinRadarString(DyyinRadarFirst(value, @[@"sec_uid", @"secUserID"])),
        @"handle": handle, @"name": name.length ? name : (handle.length ? handle : uid),
        @"avatar": DyyinRadarURL(DyyinRadarFirst(value, @[@"avatar_thumb", @"avatarThumb", @"avatarSmallStrUrl", @"avatarURLSmall"]))} mutableCopy];
    id remark = DyyinRadarFirst(value, @[@"alias", @"remark_name", @"remark"]);
    if ([remark isKindOfClass:NSString.class]) result[@"remark"] = [remark length] > 120 ? [remark substringToIndex:120] : remark;
    // 只有明确的空串才表示已清空；有效文本按原样比较。
    id signature = DyyinRadarRead(value, @"signature");
    if ([signature isKindOfClass:NSString.class] && [signature length] <= DyyinRadarSignatureLimit)
        result[@"signature"] = [signature copy];
    for (NSString *key in @[@"avatar_medium", @"avatarMedium", @"avatar_thumb", @"avatarThumb", @"avatarURLSmall", @"avatarSmallStrUrl", @"avatarStrUrls", @"avatarURLList", @"avatarURL", @"avatarLarger", @"avatar"])
        if (DyyinRadarURL(DyyinRadarRead(value, key)).length) { result[@"avatar"] = DyyinRadarURL(DyyinRadarRead(value, key)); break; }
    NSDictionary *mapping = @{@"received": @[@"total_favorited", @"favoritedCount"],
        @"following": @[@"following_count", @"followingCount"], @"followers": @[@"follower_count", @"followerCount"],
        @"likes": @[@"favoriting_count", @"favoritingCount"]};
    NSMutableDictionary *counts = [NSMutableDictionary dictionary];
    for (NSString *key in mapping) {
        for (NSString *field in mapping[key]) { NSNumber *n = DyyinRadarCount(DyyinRadarRead(value, field)); if (n) { counts[key] = n; break; } }
    }
    NSMutableArray *hidden = [NSMutableArray array];
    if ([DyyinRadarCount(DyyinRadarFirst(value, @[@"hide_total_favorited", @"hideTotalFavorited"])) boolValue]) { [counts removeObjectForKey:@"received"]; [hidden addObject:@"received"]; }
    result[@"counts"] = counts;
    id visible = DyyinRadarFirst(value, @[@"show_favorite_list", @"showFavoriteList"]);
    if ([visible isKindOfClass:NSNumber.class]) result[@"likesVisible"] = @([visible boolValue]);
    id tab = DyyinRadarFirst(value, @[@"tab_settings", @"tabSetting"]);
    if ([DyyinRadarCount(DyyinRadarFirst(tab, @[@"hide_like_tab", @"hideLikeTab"])) boolValue]) result[@"likesVisible"] = @NO;
    if (result[@"likesVisible"] && ![result[@"likesVisible"] boolValue] && [counts[@"likes"] longLongValue] == 0) { [counts removeObjectForKey:@"likes"]; [hidden addObject:@"likes"]; }
    result[@"hiddenMetrics"] = hidden;
    return result;
}
NSDictionary *DyyinRadarVideo(id value) {
    NSString *vid = DyyinRadarString(DyyinRadarFirst(value, @[@"aweme_id", @"itemID"]));
    if (!DyyinRadarIdentifier(vid)) return nil;
    NSDictionary *author = DyyinRadarProfile(DyyinRadarRead(value, @"author")) ?: @{};
    id video = DyyinRadarRead(value, @"video");
    NSString *caption = DyyinRadarString(DyyinRadarFirst(value, @[@"desc", @"descriptionString"]));
    if (caption.length > 2500) caption = [[caption substringToIndex:2500] stringByAppendingString:@"…"];
    return @{@"id": vid, @"text": caption,
        @"author": DyyinRadarString(author[@"name"]), @"authorAvatar": DyyinRadarString(author[@"avatar"]), @"authorHandle": DyyinRadarString(author[@"handle"]),
        @"authorUID": DyyinRadarString(author[@"uid"]), @"authorSecUID": DyyinRadarString(author[@"secUID"]),
        @"publishedAt": DyyinRadarCount(DyyinRadarFirst(value, @[@"create_time", @"createTime"])) ?: @0,
        @"url": [@"https://www.douyin.com/video/" stringByAppendingString:vid],
        @"cover": DyyinRadarURL(DyyinRadarFirst(video, @[@"cover", @"origin_cover"])),
        @"type": DyyinRadarCount(DyyinRadarFirst(value, @[@"aweme_type", @"awemeType"])) ?: @0};
}
NSString *DyyinRadarMetricName(NSString *key) {
    return (@{@"received": @"获赞", @"following": @"关注", @"followers": @"粉丝", @"likes": @"喜欢"})[key] ?: key;
}
NSArray<NSDictionary *> *DyyinRadarChanges(NSDictionary *previous, NSDictionary *current) {
    NSMutableArray *changes = [NSMutableArray array];
    for (NSString *key in @[@"received", @"following", @"followers", @"likes"]) {
        NSNumber *before = DyyinRadarCount(previous[key]), *after = DyyinRadarCount(current[key]);
        if (before && after && ![before isEqualToNumber:after])
            [changes addObject:@{@"key": key, @"before": before, @"after": after, @"delta": @(after.longLongValue - before.longLongValue)}];
    }
    return changes;
}
NSDictionary *DyyinRadarCompareLikes(NSDictionary *previous, NSArray<NSDictionary *> *videos, BOOL complete) {
    NSArray *old = [previous[@"head"] isKindOfClass:NSArray.class] ? previous[@"head"] : @[];
    NSArray *seen = [previous[@"seen"] isKindOfClass:NSArray.class] ? previous[@"seen"] : @[];
    NSArray *ids = [videos valueForKey:@"id"];
    NSUInteger count = ids.count;
    const char **cur = calloc(MAX(count, 1), sizeof(char *));
    const char **prior = calloc(MAX(old.count, 1), sizeof(char *));
    const char **known = calloc(MAX(seen.count, 1), sizeof(char *));
    bool *selected = calloc(MAX(count, 1), sizeof(bool));
    if (!cur || !prior || !known || !selected) { free(cur); free(prior); free(known); free(selected); return @{}; }
    for (NSUInteger i = 0; i < count; i++) cur[i] = DyyinRadarString(ids[i]).UTF8String;
    for (NSUInteger i = 0; i < old.count; i++) prior[i] = DyyinRadarString(old[i]).UTF8String;
    for (NSUInteger i = 0; i < seen.count; i++) known[i] = DyyinRadarString(seen[i]).UTF8String;
    bool gap = false;
    DyyinRadarNewItems(cur, count, prior, old.count, known, seen.count, [previous[@"valid"] boolValue], [previous[@"complete"] boolValue], selected, &gap);
    NSMutableArray *fresh = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++) if (selected[i]) [fresh addObject:videos[i]];
    free(cur); free(prior); free(known); free(selected);
    NSMutableOrderedSet *recent = [NSMutableOrderedSet orderedSetWithArray:ids];
    [recent addObjectsFromArray:seen];
    NSArray *recentIDs = recent.array;
    if (recentIDs.count > 300) recentIDs = [recentIDs subarrayWithRange:NSMakeRange(0, 300)];
    return @{@"new": fresh, @"gap": @(gap), @"snapshot": @{@"head": ids, @"seen": recentIDs, @"complete": @(complete), @"valid": @YES}};
}
NSString *DyyinRadarDateText(NSTimeInterval timestamp) {
    if (timestamp <= 0) return @"尚未检测";
    NSDateFormatter *f = [NSDateFormatter new]; f.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    f.dateFormat = @"yyyy-MM-dd HH:mm:ss"; return [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:timestamp]];
}
NSError *DyyinRadarError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"DyyinRadar" code:code userInfo:@{NSLocalizedDescriptionKey: message}];
}
