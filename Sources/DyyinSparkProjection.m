// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinSparkProjection.h"
#import "DyyinSparkPolicy.h"

static id DyyinSparkModelRead(id model, NSString *key) {
    @try { return [model valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}
static BOOL DyyinSparkModelWrite(id model, NSString *key, id value) {
    NSString *setter = [NSString stringWithFormat:@"set%@%@:", [[key substringToIndex:1] uppercaseString], [key substringFromIndex:1]];
    if (![model respondsToSelector:NSSelectorFromString(setter)]) return NO;
    @try { [model setValue:value forKey:key]; return YES; } @catch (__unused NSException *exception) { return NO; }
}
static BOOL DyyinSparkProjectionOptions(NSDictionary *options) {
    if (![options isKindOfClass:[NSDictionary class]]) return NO;
    id days = [options objectForKey:@"days"], lit = [options objectForKey:@"lit"];
    unsigned parsed = 0;
    return [lit isKindOfClass:[NSNumber class]] && [days isKindOfClass:[NSNumber class]] &&
        DyyinSparkParseDays([[days stringValue] UTF8String], &parsed);
}
static id DyyinSparkDetachedModel(id model, NSString *className) {
    Class cls = NSClassFromString(className);
    if (!cls || (model && ![model isKindOfClass:cls])) return nil;
    @try {
        if (!model) return [cls new];
        if (![model respondsToSelector:@selector(copyWithZone:)]) return nil;
        id copy = [model copy];
        return copy != model && [copy isKindOfClass:cls] ? copy : nil;
    } @catch (__unused NSException *exception) { return nil; }
}
static BOOL DyyinSparkColoredLevel(id value) {
    if (![value isKindOfClass:[NSString class]] || ![value length]) return NO;
    for (NSString *dim in @[@"disable", @"gray", @"recover_normal", @"to_recover", @"guide"])
        if ([value isEqual:dim]) return NO;
    return YES;
}
NSString *DyyinSparkProjectionLevel(id flame, id chatData) {
    id value = DyyinSparkModelRead(flame, @"level");
    if (DyyinSparkColoredLevel(value)) return value;
    id infos = DyyinSparkModelRead(chatData, @"flameInfosModelArray");
    if ([infos isKindOfClass:[NSArray class]]) for (id info in infos) {
        value = DyyinSparkModelRead(info, @"level");
        if (DyyinSparkColoredLevel(value)) return value;
    }
    return @"normal";
}
id DyyinSparkProjectFlameModel(id flame, NSDictionary *options, NSString *level) {
    if (!DyyinSparkProjectionOptions(options)) return flame;
    id copy = DyyinSparkDetachedModel(flame, @"AWEIMCodeGenStreakInfoModel");
    if (!copy) return flame;
    NSNumber *days = [options objectForKey:@"days"];
    BOOL lit = [[options objectForKey:@"lit"] boolValue];
    NSDictionary *fields = @{@"days":days, @"realDays":days, @"text":[days stringValue],
        @"simplifyText":[days stringValue], @"state":@(DyyinSparkNativeDisplayState(lit)),
        @"level":lit ? (DyyinSparkColoredLevel(level) ? level : @"normal") : @"gray",
        @"bizState":@0,
        @"recoverDays":@0, @"recoverNeedDays":@0, @"recoverDdl":@0, @"textStylesArray":@[]};
    for (NSString *key in fields) if (!DyyinSparkModelWrite(copy, key, [fields objectForKey:key])) return flame;
    if (!flame) {
        if (!DyyinSparkModelWrite(copy, @"start", @0) || !DyyinSparkModelWrite(copy, @"end", @4102444800LL)) return flame;
    }
    return copy;
}
id DyyinSparkProjectChatModel(id chatData, id nativeFlame, NSDictionary *options, NSString *level) {
    if (!DyyinSparkProjectionOptions(options)) return chatData;
    id copy = DyyinSparkDetachedModel(chatData, @"AWEIMCodeGenStreakInfoChatDataModel");
    if (!copy) return chatData;
    if (!chatData && !DyyinSparkModelWrite(copy, @"expireTime", @4102444800LL)) return chatData;
    if (!DyyinSparkColoredLevel(level)) level = DyyinSparkProjectionLevel(nativeFlame, chatData);
    id source = DyyinSparkModelRead(chatData, @"flameInfosModelArray");
    if (source && ![source isKindOfClass:[NSArray class]]) return chatData;
    NSMutableArray *infos = [NSMutableArray array];
    for (id info in source) {
        id projected = DyyinSparkProjectFlameModel(info, options, level);
        if (projected == info) return chatData;
        [infos addObject:projected];
    }
    id fallback = DyyinSparkProjectFlameModel(nativeFlame, options, level);
    if (!fallback || (nativeFlame && fallback == nativeFlame)) return chatData;
    [infos addObject:fallback];
    id nativeCount = DyyinSparkModelRead(chatData, @"consecutiveCountInfoModel");
    id count = DyyinSparkDetachedModel(nativeCount, @"AWEIMCodeGenConsecutiveCountInfoModel");
    if (!count || !DyyinSparkModelWrite(count, @"consecutiveCount", [options objectForKey:@"days"])) return chatData;
    if (!nativeCount && !DyyinSparkModelWrite(count, @"expireTime", @4102444800LL)) return chatData;
    if (!DyyinSparkModelWrite(copy, @"flameInfosModelArray", infos) ||
        !DyyinSparkModelWrite(copy, @"consecutiveCountInfoModel", count) ||
        !DyyinSparkModelWrite(copy, @"disableConsecutiveChat", @(NO))) return chatData;
    return copy;
}
NSDictionary *DyyinSparkProjectDetail(NSDictionary *data, NSDictionary *options) {
    if (![data isKindOfClass:[NSDictionary class]] || !DyyinSparkProjectionOptions(options)) return data;
    id flame = [data objectForKey:@"flame"];
    if (![flame isKindOfClass:[NSDictionary class]]) return data;
    NSMutableDictionary *visible = [flame mutableCopy];
    [visible setObject:@(DyyinSparkDetailDisplayState([[options objectForKey:@"lit"] boolValue])) forKey:@"state"];
    [visible setObject:[options objectForKey:@"days"] forKey:@"consecutive_days"];
    [visible removeObjectForKey:@"relight_days"];
    NSMutableDictionary *result = [data mutableCopy];
    [result setObject:visible forKey:@"flame"];
    return result;
}
static NSDictionary *DyyinSparkMergeFlameFields(NSDictionary *flame, NSDictionary *source) {
    if (![flame isKindOfClass:[NSDictionary class]] || ![source isKindOfClass:[NSDictionary class]] ||
        ![[source objectForKey:@"state"] isKindOfClass:[NSNumber class]] ||
        ![[source objectForKey:@"consecutive_days"] isKindOfClass:[NSNumber class]]) return flame;
    NSMutableDictionary *copy = nil;
    for (NSString *key in @[@"state", @"consecutive_days", @"relight_days"]) {
        id old = [flame objectForKey:key], value = [source objectForKey:key];
        if ((!old && !value) || [old isEqual:value]) continue;
        if (!copy) copy = [flame mutableCopy];
        if (value) [copy setObject:value forKey:key]; else [copy removeObjectForKey:key];
    }
    return copy ?: flame;
}
static NSDictionary *DyyinSparkMergeKnownFields(NSDictionary *data, NSDictionary *source, NSArray *keys) {
    if (![data isKindOfClass:[NSDictionary class]] || ![source isKindOfClass:[NSDictionary class]]) return data;
    NSMutableDictionary *copy = nil;
    for (NSString *key in keys) {
        id old = [data objectForKey:key], value = [source objectForKey:key];
        if ([key isEqual:@"flame"]) value = DyyinSparkMergeFlameFields(old, value);
        if ([key isEqual:@"a:pet_elf_parenting"]) {
            id color = [value isKindOfClass:[NSDictionary class]] ? [value objectForKey:@"color"] : nil;
            if (![old isKindOfClass:[NSDictionary class]] || ![value isKindOfClass:[NSDictionary class]] ||
                (color && ![color isKindOfClass:[NSString class]]) || [[old objectForKey:@"color"] isEqual:color] ||
                (!color && ![old objectForKey:@"color"])) continue;
            NSMutableDictionary *parenting = [old mutableCopy];
            if (color) [parenting setObject:color forKey:@"color"]; else [parenting removeObjectForKey:@"color"];
            value = parenting;
        }
        if (!old || [old isEqual:value]) continue;
        if (!copy) copy = [data mutableCopy];
        if (value) [copy setObject:value forKey:key]; else [copy removeObjectForKey:key];
    }
    return copy ?: data;
}
static NSString *DyyinSparkLegacyDays(NSString *value, NSNumber *days) {
    if (![value isKindOfClass:[NSString class]] || ![days isKindOfClass:[NSNumber class]] || [days longLongValue] < 0) return value;
    NSMutableArray *segments = [[value componentsSeparatedByString:@"|"] mutableCopy];
    if ([segments count] < 1 || [segments count] > 3) return value;
    NSMutableArray *parts = [[[segments objectAtIndex:0] componentsSeparatedByString:@":"] mutableCopy];
    if ([parts count] != 3 && [parts count] != 5) return value;
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet];
    for (NSString *part in parts) if (![part length] || [part rangeOfCharacterFromSet:invalid].location != NSNotFound) return value;
    [parts replaceObjectAtIndex:0 withObject:[days stringValue]];
    [segments replaceObjectAtIndex:0 withObject:[parts componentsJoinedByString:@":"]];
    return [segments componentsJoinedByString:@"|"];
}
static NSDictionary *DyyinSparkMergeClientFields(NSDictionary *data, NSDictionary *source, NSNumber *days) {
    if (![data isKindOfClass:[NSDictionary class]]) return data;
    NSArray *keys = @[@"a:consecutive_chat_data", @"streak_status", @"a:pet_elf_parenting"];
    NSDictionary *visible = DyyinSparkMergeKnownFields(data, source, keys);
    id biz = [data objectForKey:@"biz_ext"];
    id visibleBiz = DyyinSparkMergeKnownFields(biz, source, keys);
    if (visibleBiz != biz) { NSMutableDictionary *copy = [visible mutableCopy]; [copy setObject:visibleBiz forKey:@"biz_ext"]; visible = copy; }
    id info = [data objectForKey:@"conversation_info"];
    if ([info isKindOfClass:[NSDictionary class]]) {
        id ext = [info objectForKey:@"conversation_core_ext"];
        id visibleExt = DyyinSparkMergeKnownFields(ext, source, @[@"a:consecutive_chat_data"]);
        if ([visibleExt isKindOfClass:[NSDictionary class]]) {
            id legacy = [visibleExt objectForKey:@"a:consecutive_chat"], visibleLegacy = DyyinSparkLegacyDays(legacy, days);
            if (visibleLegacy != legacy && ![visibleLegacy isEqual:legacy]) {
                NSMutableDictionary *extCopy = [visibleExt mutableCopy]; [extCopy setObject:visibleLegacy forKey:@"a:consecutive_chat"]; visibleExt = extCopy;
            }
        }
        if (visibleExt != ext) {
            NSMutableDictionary *infoCopy = [info mutableCopy]; [infoCopy setObject:visibleExt forKey:@"conversation_core_ext"];
            NSMutableDictionary *copy = [visible mutableCopy]; [copy setObject:infoCopy forKey:@"conversation_info"]; visible = copy;
        }
    }
    return visible;
}
NSDictionary *DyyinSparkMergeDetailEnvelope(NSDictionary *data, NSDictionary *server, NSDictionary *client) {
    if (![data isKindOfClass:[NSDictionary class]]) return data;
    NSMutableDictionary *copy = nil;
    id flame = [server isKindOfClass:[NSDictionary class]] ? [server objectForKey:@"flame"] : nil;
    NSNumber *days = [flame isKindOfClass:[NSDictionary class]] ? [flame objectForKey:@"consecutive_days"] : nil;
    for (NSString *key in @[@"__serverData", @"__serverDataExtra", @"__clientData"]) {
        id value = [data objectForKey:key];
        id visible = [key isEqual:@"__clientData"] ? DyyinSparkMergeClientFields(value, client, days) : DyyinSparkMergeKnownFields(value, server, @[@"flame"]);
        if (visible != value) { if (!copy) copy = [data mutableCopy]; [copy setObject:visible forKey:key]; }
    }
    return DyyinSparkMergeClientFields(DyyinSparkMergeKnownFields(copy ?: data, server, @[@"flame"]), client, days);
}
