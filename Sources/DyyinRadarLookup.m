// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRadarLookup.h"

NSString *const DyyinRadarLookupCachalotPath = @"/aweme/v2/search/discover/";
NSInteger DyyinRadarLookupBlockingErrorCode(NSError *error) {
    if (![error isKindOfClass:NSError.class]) return 0;
    NSError *nested = error;
    for (NSUInteger depth = 0; nested && depth < 4; depth++) {
        for (id value in @[@(nested.code), nested.userInfo[@"status_code"] ?: @0, nested.userInfo[@"statusCode"] ?: @0, nested.userInfo[@"httpStatus"] ?: @0]) {
            NSInteger code = [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : 0;
            if (code == -999 || code == 401 || code == 403 || code == 429 || code == 20003) return code;
        }
        id underlying = nested.userInfo[NSUnderlyingErrorKey];
        nested = [underlying isKindOfClass:NSError.class] ? underlying : nil;
    }
    return 0;
}
BOOL DyyinRadarLookupNativeFailureRecoverable(NSError *error) {
    if (![error isKindOfClass:NSError.class] || DyyinRadarLookupBlockingErrorCode(error)) return NO;

    return ![error.domain isEqual:@"DyyinRadar"] || error.code == 408 || error.code == 503;
}
NSDictionary *DyyinRadarLookupCachalotParameters(NSString *handle, NSNumber *cursor, NSString *searchID) {
    id manager = DyyinRadarCall(NSClassFromString(@"AWESearchRequestManager"), @"shareInstance", @[]);
    id base = DyyinRadarCall(manager, @"searchPublicParams", @[]);
    NSMutableDictionary *params = [base isKindOfClass:NSDictionary.class] ? [base mutableCopy] : [NSMutableDictionary dictionary];
    [params removeObjectForKey:@"search_channel"]; [params removeObjectForKey:@"search_id"];

    [params addEntriesFromDictionary:@{@"keyword":handle, @"type":@1, @"source":@"user_search", @"cursor":cursor,
        @"offset":cursor, @"count":@20, @"hot_search":@0, @"search_source":@"normal_search", @"is_filter_search":@0,
        @"hit_cachalot":@1, @"video_tab_type":@"cachalot", @"is_refresh":@(cursor.longLongValue == 0), @"need_filter_settings":@1}];
    if (searchID.length && searchID.length <= 256) params[@"search_id"] = searchID;
    return params;
}
NSDictionary *DyyinRadarLookupPagination(id value) {
    id data = DyyinRadarRead(value, @"data");
    id payload = [data isKindOfClass:NSDictionary.class] ? data : value;
    id config = DyyinRadarRead(value, @"business_config") ?: DyyinRadarRead(payload, @"business_config") ?: payload;
    id next = DyyinRadarFirst(config, @[@"next_page", @"nextPage"]);
    NSNumber *cursor = DyyinRadarCount(DyyinRadarFirst(next, @[@"cursor", @"offset"])) ?: DyyinRadarCount(DyyinRadarFirst(config, @[@"cursor", @"offset"])) ?: @0;
    NSNumber *more = DyyinRadarCount(DyyinRadarFirst(config, @[@"has_more", @"hasMore"])) ?: @0;
    NSString *searchID = DyyinRadarString(DyyinRadarFirst(config, @[@"search_id", @"searchID"]) ?: DyyinRadarRead(DyyinRadarRead(value, @"log_pb"), @"impr_id"));
    return @{@"cursor":cursor, @"more":@(more.boolValue), @"searchID":searchID.length <= 256 ? searchID : @""};
}

static BOOL DyyinRadarLookupCharacters(NSString *text, NSString *allowed) {
    return [text rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:allowed] invertedSet]].location == NSNotFound;
}
BOOL DyyinRadarLookupUIDValid(id value) {
    return [value isKindOfClass:NSString.class] && [value length] >= 4 && [value length] <= 24 &&
        ![value hasPrefix:@"0"] && DyyinRadarLookupCharacters(value, @"0123456789");
}
BOOL DyyinRadarLookupSecUIDValid(id value) {
    return [value isKindOfClass:NSString.class] && [value length] >= 20 && [value length] <= 256 &&
        [[value lowercaseString] hasPrefix:@"ms4w"] && DyyinRadarLookupCharacters(value, @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-=");
}
BOOL DyyinRadarLookupURLAllowed(NSURL *url) {
    if (!url || url.absoluteString.length > 4096) return NO;
    NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    NSString *scheme = parts.scheme.lowercaseString, *host = parts.host.lowercaseString;
    if ((!([scheme isEqual:@"http"] || [scheme isEqual:@"https"])) || !host.length || parts.user || parts.password) return NO;
    if (parts.port && !([scheme isEqual:@"https"] ? [parts.port isEqual:@443] : [parts.port isEqual:@80])) return NO;
    for (NSString *root in @[@"douyin.com", @"iesdouyin.com", @"amemv.com"])
        if ([host isEqual:root] || [host hasSuffix:[@"." stringByAppendingString:root]]) return YES;
    return NO;
}
static BOOL DyyinRadarLookupAddID(NSMutableDictionary *target, NSString *key, NSString *value) {
    if ([key isEqual:@"uid"] ? !DyyinRadarLookupUIDValid(value) : !DyyinRadarLookupSecUIDValid(value)) return NO;
    if (target[key] && ![target[key] isEqual:value]) return NO;
    target[key] = value; return YES;
}
NSDictionary *DyyinRadarLookupURLTarget(NSURL *url, NSError **error) {
    if (!DyyinRadarLookupURLAllowed(url)) {
        if (error) *error = DyyinRadarError(400, @"请使用抖音主页的官方分享链接。"); return nil;
    }
    NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    NSMutableDictionary *target = [NSMutableDictionary dictionary];
    NSArray *path = [parts.path componentsSeparatedByString:@"/"];
    BOOL valid = YES;
    if ([path containsObject:@"video"] || [path containsObject:@"note"] || [path containsObject:@"share_item"]) valid = NO;
    for (NSUInteger i = 0; valid && i < path.count; i++) if ([path[i] isEqual:@"user"]) {
        NSString *identifier = i + 1 < path.count ? path[i + 1] : @"";
        valid = DyyinRadarLookupAddID(target, [identifier.lowercaseString hasPrefix:@"ms4w"] ? @"secUID" : @"uid", identifier);
    }
    for (NSURLQueryItem *item in parts.queryItems) {
        NSString *key = [@[@"uid", @"user_id"] containsObject:item.name] ? @"uid" :
            [@[@"sec_uid", @"sec_user_id", @"secUserId", @"secUid"] containsObject:item.name] ? @"secUID" : nil;
        if (key && !DyyinRadarLookupAddID(target, key, item.value ?: @"")) valid = NO;
    }
    if (!valid) { if (error) *error = DyyinRadarError(400, @"链接中的用户标识无效或不一致，请重新复制对方主页链接。"); return nil; }
    return target;
}
NSDictionary *DyyinRadarLookupParse(NSString *input, DyyinRadarLookupMode mode, NSError **error) {
    NSString *text = [DyyinRadarString(input) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (mode == DyyinRadarLookupHandle) {
        if ([text hasPrefix:@"@"]) text = [text substringFromIndex:1];
        if (text.length && text.length <= 64 && DyyinRadarLookupCharacters(text, @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")) return @{@"handle": text};
        if (error) *error = DyyinRadarError(400, @"请输入主页显示的完整抖音号，不是昵称。"); return nil;
    }
    if (mode == DyyinRadarLookupUID) {
        if (DyyinRadarLookupUIDValid(text)) return @{@"uid": text};
        if (error) *error = DyyinRadarError(400, @"请输入 4 至 24 位数字的用户 UID。"); return nil;
    }
    if (mode != DyyinRadarLookupProfileLink || !text.length || text.length > 8192) {
        if (error) *error = DyyinRadarError(400, @"请选择查找方式并输入对应内容。"); return nil;
    }
    NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:@"https?://[^\\s<>\"']+" options:NSRegularExpressionCaseInsensitive error:nil];
    NSArray<NSTextCheckingResult *> *links = [pattern matchesInString:text options:0 range:NSMakeRange(0, text.length)];
    if (links.count != 1) { if (error) *error = DyyinRadarError(400, @"请粘贴一条主页分享链接，或包含该链接的分享文案。"); return nil; }
    NSString *link = [text substringWithRange:links.firstObject.range];
    NSCharacterSet *trailing = [NSCharacterSet characterSetWithCharactersInString:@"。，、；！!？?）)】]}>；;”’"];
    while (link.length && [trailing characterIsMember:[link characterAtIndex:link.length - 1]]) link = [link substringToIndex:link.length - 1];
    NSURL *url = [NSURL URLWithString:link];
    NSDictionary *target = DyyinRadarLookupURLTarget(url, error);
    if (!target) return nil;
    NSMutableDictionary *result = [target mutableCopy]; result[@"url"] = url.absoluteString; return result;
}
BOOL DyyinRadarLookupHandleMatches(NSDictionary *profile, NSString *handle) {
    NSString *actual = DyyinRadarString(profile[@"handle"]);
    if (actual.length && [actual caseInsensitiveCompare:handle] == NSOrderedSame) return YES;
    id aliases = profile[@"lookupHandles"];
    if ([aliases isKindOfClass:NSArray.class] && [aliases count] <= 16) for (id value in aliases)
        if ([value isKindOfClass:NSString.class] && [value length] && [value length] <= 64 && [value caseInsensitiveCompare:handle] == NSOrderedSame) return YES;
    return NO;
}
static NSError *DyyinRadarLookupStatus(id value) {
    id users = DyyinRadarRead(value,@"users");
    for (id envelope in @[value ?: @{}, DyyinRadarRead(value, @"data") ?: @{}, users ?: @{}, DyyinRadarRead(users,@"data") ?: @{}]) {
        id raw = DyyinRadarFirst(envelope, @[@"status_code", @"statusCode"]);
        NSNumber *status = [raw isKindOfClass:NSNumber.class] ? raw : DyyinRadarCount(raw);
        if (raw && (!status || status.longLongValue != 0)) return DyyinRadarError(status ? status.integerValue : 502, @"搜索或资料接口未成功返回，本次结果已忽略。");
    }
    return nil;
}
static NSDictionary *DyyinRadarLookupProfile(id object) {
    id source = DyyinRadarFirst(object, @[@"user", @"user_info", @"userInfo"]) ?: object;
    NSMutableOrderedSet *handles = [NSMutableOrderedSet orderedSet];

    for (NSArray *keys in @[@[@"handle", @"unique_id", @"uniqueIDForShow", @"uniqueID", @"userUniqueId", @"customID", @"display_id"], @[@"short_id", @"shortID", @"shortId"]]) {
        for (NSString *key in keys) {
            NSString *actual = DyyinRadarString(DyyinRadarRead(source, key));
            if (!actual.length || [actual isEqual:@"0"]) continue;
            if (actual.length > 64 || !DyyinRadarLookupCharacters(actual, @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")) return nil;
            [handles addObject:actual];
        }
        if (handles.count) break;
    }
    NSMutableDictionary *profile = [DyyinRadarProfile(object) mutableCopy];
    if (handles.count) { profile[@"handle"] = handles.firstObject; profile[@"lookupHandles"] = handles.array; }
    return profile;
}
static void DyyinRadarLookupWalk(id object, NSString *handle, NSMutableDictionary *matches, NSMutableSet *recognized,
    NSUInteger depth, NSUInteger *budget, NSUInteger *bytes, BOOL *invalid) {
    if (!object || object == NSNull.null) return;
    if (depth > 12 || !*budget) { *invalid = YES; return; }
    (*budget)--;
    if ([object isKindOfClass:NSArray.class]) {
        for (id item in object) { DyyinRadarLookupWalk(item, handle, matches, recognized, depth + 1, budget, bytes, invalid); if (*invalid) break; }
        return;
    }
    NSDictionary *profile = DyyinRadarLookupProfile(object);
    if (profile) [recognized addObject:profile[@"uid"]];
    if (profile && DyyinRadarLookupHandleMatches(profile, handle)) {
        NSDictionary *old = matches[profile[@"uid"]];
        if (DyyinRadarString(old[@"secUID"]).length && DyyinRadarString(profile[@"secUID"]).length && ![old[@"secUID"] isEqual:profile[@"secUID"]]) *invalid = YES;
        matches[profile[@"uid"]] = profile;
    }
    // 39.9.0 AWESearchUser.userInfo / dynamicPatch，以及 Cachalot 卡片原始数据。
    for (NSString *key in @[@"user_list", @"userList", @"users", @"userArray", @"user_info", @"userInfo", @"user", @"data", @"items", @"leafModels", @"dynamicPatch", @"dynamic_patch", @"cardDataDic", @"card_data", @"rawData", @"sourceRawData", @"raw_data"]) {
        id child = DyyinRadarRead(object, key);
        if ([child isKindOfClass:NSString.class]) {
            if (![@[@"rawData", @"sourceRawData", @"raw_data"] containsObject:key]) continue;
            if ([child length] > 262144) { *invalid = YES; break; }
            NSData *data = [child dataUsingEncoding:NSUTF8StringEncoding];
            if (data.length > *bytes) { *invalid = YES; break; }
            *bytes -= data.length;
            child = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        }
        DyyinRadarLookupWalk(child, handle, matches, recognized, depth + 1, budget, bytes, invalid);
        if (*invalid) break;
    }
}
NSDictionary *DyyinRadarLookupSearchPage(id value, NSString *handle, NSError **error) {
    NSError *status = DyyinRadarLookupStatus(value);
    if (status) { if (error) *error = status; return nil; }
    NSMutableDictionary *matches = [NSMutableDictionary dictionary]; NSMutableSet *recognized = [NSMutableSet set];
    NSUInteger budget = 1600, bytes = 1048576; BOOL invalid = NO;
    DyyinRadarLookupWalk(value, handle, matches, recognized, 0, &budget, &bytes, &invalid);
    if (invalid || matches.count > 1) {
        if (error) *error = DyyinRadarError(matches.count > 1 ? 409 : 502, @"搜索资料不完整或存在冲突，请改用用户 UID 或主页分享链接核对。"); return nil;
    }
    return @{@"profile": matches.allValues.firstObject ?: @{}, @"count": @(recognized.count)};
}
NSDictionary *DyyinRadarLookupVerify(id value, NSDictionary *target, NSString *handle, NSError **error) {
    NSError *failure = DyyinRadarLookupStatus(value);
    id payload = DyyinRadarRead(value, @"data") ?: value;
    NSDictionary *profile = failure ? nil : DyyinRadarLookupProfile(payload);
    BOOL identity = (DyyinRadarString(target[@"uid"]).length || DyyinRadarString(target[@"secUID"]).length) && profile;
    if (DyyinRadarString(target[@"uid"]).length && ![target[@"uid"] isEqual:profile[@"uid"]]) identity = NO;
    if (DyyinRadarString(target[@"secUID"]).length && ![target[@"secUID"] isEqual:profile[@"secUID"]]) identity = NO;
    if (handle.length && !DyyinRadarLookupHandleMatches(profile, handle)) identity = NO;
    if (!identity && !failure) failure = DyyinRadarError(502, @"主页资料与输入的账号不一致，请核对后重试。");
    if (failure) { if (error) *error = failure; return nil; }
    return profile;
}
