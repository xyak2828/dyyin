// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansPresentationModel.h"
#import "DyyinCore.h"
#include <math.h>
#include <string.h>
static NSString *FText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSInteger FLevel(id value) {
    if (![value isKindOfClass:NSNumber.class]) return -1;
    const char *type=[value objCType];
    if (!type || !strcmp(type,"c") || !strcmp(type,"C") || !strcmp(type,"B")) return -1;
    double number=[value doubleValue];
    return isfinite(number) && number>=0 && number<=10000 && trunc(number)==number ? (NSInteger)number : -1;
}
NSString *DyyinFansRelationIdentity(NSDictionary *row) {
    NSString *identity=FText(row[@"id"]); if (identity.length) return identity;
    NSDictionary *entry=[row[@"entry"] isKindOfClass:NSDictionary.class] ? row[@"entry"] : @{};
    return FText(entry[@"id"]);
}
NSArray<NSDictionary *> *DyyinFansVisibleRelations(NSArray *rows) {
    NSMutableArray *visible=[NSMutableArray new]; NSMutableSet *seen=[NSMutableSet new];
    for (id value in rows) {
        if (![value isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *row=value;
        if (![row[@"clubState"] isEqual:@"joined"] && ![row[@"memberState"] isEqual:@"member"]) continue;
        NSString *identity=DyyinFansRelationIdentity(row);
        if (!identity.length || [seen containsObject:identity]) continue;
        [seen addObject:identity]; [visible addObject:row];
    }
    [visible sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSInteger left=[a[@"clubState"] isEqual:@"joined"] ? FLevel(a[@"clubLevel"]) : -2;
        NSInteger right=[b[@"clubState"] isEqual:@"joined"] ? FLevel(b[@"clubLevel"]) : -2;
        if (left!=right) return left>right ? NSOrderedAscending : NSOrderedDescending;
        return [DyyinFansRelationIdentity(a) compare:DyyinFansRelationIdentity(b) options:NSLiteralSearch];
    }];
    return [visible copy];
}
NSArray<NSDictionary *> *DyyinFansFilterLibrary(NSArray *entries, NSString *query) {
    NSString *term=[FText(query) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *result=[NSMutableArray new];
    for (id value in entries) {
        if (![value isKindOfClass:NSDictionary.class]) continue;
        if (!term.length) { [result addObject:value]; continue; }
        for (NSString *key in @[@"name",@"handle",@"uid",@"secUID"]) {
            if ([FText(value[key]) rangeOfString:term options:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch].location!=NSNotFound) {
                [result addObject:value]; break;
            }
        }
    }
    return [result copy];
}
NSString *DyyinFansRelationBadgeText(NSDictionary *row) {
    if ([row[@"clubState"] isEqual:@"not_joined"]) return @"未加入粉丝团";
    if (![row[@"clubState"] isEqual:@"joined"]) return @"灯牌状态待确认";
    NSString *name=FText(row[@"clubName"]);
    if ([@[@"粉丝",@"粉丝团",@"粉丝灯牌",@"灯牌",@"团",@"粉丝牌",@"fans",@"fan",@"club"] containsObject:name.lowercaseString]) name=@""; // 1.0 通用名过滤
    NSDictionary *entry=[row[@"entry"] isKindOfClass:NSDictionary.class]?row[@"entry"]:@{};
    if (!name.length) { name=FText(entry[@"clubName"]);
        if ([@[@"粉丝",@"粉丝团",@"粉丝灯牌",@"灯牌",@"团",@"粉丝牌",@"fans",@"fan",@"club"] containsObject:name.lowercaseString]) name=@""; }
    if (!name.length) { // 历史/缓存行可能没带团名：按主播 uid 查团名缓存（熄灭也要显示团名）
        @try { id cache=[DyyinPreferences() dictionaryForKey:@"dyyin.clubNameCache.v1"];
            NSString *cached=[cache isKindOfClass:NSDictionary.class] ? FText(cache[FText(entry[@"uid"])]) : @"";
            if (![@[@"粉丝",@"粉丝团",@"粉丝灯牌",@"灯牌",@"团",@"粉丝牌",@"fans",@"fan",@"club"] containsObject:cached.lowercaseString]) name=cached;
        } @catch (__unused NSException *e) {}
    }
    NSString *badge=name.length ? [NSString stringWithFormat:@"粉丝灯牌 · %@",name] : @"粉丝灯牌";
    NSString *light=[row[@"light"] isEqual:@"lit"] ? @"已点亮" : [row[@"light"] isEqual:@"unlit"] ? @"已熄灭" : @"亮灭待确认";
    // 1.1-41 文字固定显示状态；等级文字开关默认关（等级在图标上），开时带 Lv.等级
    NSInteger level=FLevel(row[@"clubLevel"]);
    if (DyyinBool(@"fans.levelTextEnabled") && level>=0)
        return [NSString stringWithFormat:@"%@ Lv.%ld · %@",badge,(long)level,light];
    return [NSString stringWithFormat:@"%@ · %@",badge,light];
}
NSString *DyyinFansRelationGuardianText(NSDictionary *row) {
    if ([row[@"guardianState"] isEqual:@"not_guardian"]) return @"未开通星守护";
    if (![row[@"guardianState"] isEqual:@"guardian"]) return @"星守护 · 待确认"; // 无证据不默认没开通
    NSInteger level = FLevel(row[@"guardianLevel"]), days = FLevel(row[@"guardianDays"]);
    NSInteger totalDays = FLevel(row[@"guardianTotalDays"]);
    // 1.1-41 文字固定显示状态；等级文字开关默认关，开时带 Lv.等级
    NSMutableArray *parts = [NSMutableArray arrayWithObject:@"星守护 · 已开通"];
    if ((DyyinBool(@"fans.levelTextEnabled") || [row[@"levelTextAlways"] boolValue]) && level > 0) [parts addObject:[NSString stringWithFormat:@"Lv.%ld", (long)level]];
    NSDateFormatter *format = [NSDateFormatter new];
    format.dateFormat = @"yyyy-MM-dd";
    format.timeZone = [NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    double start = [row[@"guardianStart"] isKindOfClass:NSNumber.class] ? [row[@"guardianStart"] doubleValue] : 0;
    if (totalDays > 0) [parts addObject:[NSString stringWithFormat:@"已守护%ld天", (long)totalDays]];
    else if (start > 1e9) {
        NSInteger elapsed = (NSInteger)((NSDate.date.timeIntervalSince1970 - start) / 86400);
        if (elapsed >= 0) [parts addObject:[NSString stringWithFormat:@"已守护%ld天", (long)elapsed]];
        [parts addObject:[NSString stringWithFormat:@"开通 %@", [format stringFromDate:[NSDate dateWithTimeIntervalSince1970:start]]]];
    }
    double expire = [row[@"guardianExpire"] isKindOfClass:NSNumber.class] ? [row[@"guardianExpire"] doubleValue] : 0;
    if (expire > 1e9) [parts addObject:[NSString stringWithFormat:@"到期 %@", [format stringFromDate:[NSDate dateWithTimeIntervalSince1970:expire]]]];
    else if (totalDays <= 0 && start <= 1e9 && days > 0) [parts addObject:[NSString stringWithFormat:@"守护%ld天", (long)days]];
    return [parts componentsJoinedByString:@" · "];
}
static NSString *DyyinFansRelationMemberTextInternal(NSDictionary *row, BOOL includeAnnual) {
    if ([row[@"memberState"] isEqual:@"not_member"]) return @"未加入专属会员";
    if (![row[@"memberState"] isEqual:@"member"]) return @"专属会员 · 待确认"; // 无证据不默认未加入
    NSInteger level=FLevel(row[@"memberLevel"]);
    NSMutableArray *parts=[NSMutableArray arrayWithObject:((DyyinBool(@"fans.levelTextEnabled") || [row[@"levelTextAlways"] boolValue]) && level>0) ? [NSString stringWithFormat:@"已加入专属会员 Lv.%ld",(long)level] : @"已加入专属会员"];
    NSString *typeText=FText(row[@"memberTypeText"]);
    double start=[row[@"memberStart"] isKindOfClass:NSNumber.class] ? [row[@"memberStart"] doubleValue] : 0;
    double expire=[row[@"memberExpire"] isKindOfClass:NSNumber.class] ? [row[@"memberExpire"] doubleValue] : 0;
    // 1.1-50 会员图标已有「年」字，行内不再显示「· 年会」；复制结果保留年会标注。
    BOOL annualText = [typeText containsString:@"年会"];
    if (typeText.length && (includeAnnual || !annualText)) [parts addObject:typeText];
    else if (includeAnnual && [row[@"memberAnnual"] boolValue]) [parts addObject:@"年会"];
    else if (start>1e9 && expire>start) {
        double spanDays=(expire-start)/86400;
        NSString *guess=spanDays>=300 ? @"年会" : spanDays>=80 ? @"季会" : spanDays>=20 ? @"月会" : spanDays>=5 ? @"周会" : nil;
        if (guess && (includeAnnual || ![guess isEqual:@"年会"])) [parts addObject:[guess stringByAppendingString:@"·推算"]];
    }
    NSDateFormatter *format=[NSDateFormatter new];
    format.dateFormat=@"yyyy-MM-dd";
    format.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"];
    if (start>1e9) [parts addObject:[NSString stringWithFormat:@"开通 %@",[format stringFromDate:[NSDate dateWithTimeIntervalSince1970:start]]]];
    if (expire>1e9) [parts addObject:[NSString stringWithFormat:@"到期 %@",[format stringFromDate:[NSDate dateWithTimeIntervalSince1970:expire]]]];
    return [parts componentsJoinedByString:@" · "];
}
NSString *DyyinFansRelationMemberText(NSDictionary *row) { return DyyinFansRelationMemberTextInternal(row, NO); }
NSString *DyyinFansRelationMemberCopyText(NSDictionary *row) { return DyyinFansRelationMemberTextInternal(row, YES); }

NSArray<NSDictionary *> *DyyinFansBatchInputsWithMode(NSString *text, NSInteger mode, NSError **error) {
    NSMutableArray *items=[NSMutableArray new];
    if (![text isKindOfClass:NSString.class] || text.length>262144) {
        if (error) *error=[NSError errorWithDomain:@"DyyinFansBatch" code:400 userInfo:@{NSLocalizedDescriptionKey:@"粘贴内容过长，请分批添加。"}]; return nil;
    }
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *input=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!input.length) continue;
        BOOL link=[input rangeOfString:@"https://" options:NSCaseInsensitiveSearch].location!=NSNotFound || [input rangeOfString:@"http://" options:NSCaseInsensitiveSearch].location!=NSNotFound;
        NSInteger resolvedMode=link ? 2 : mode==1 ? 1 : 0;
        if (!link) {
            NSRange prefix=[input rangeOfString:@"(?i)^(?:uid|udid)[:：]\\s*" options:NSRegularExpressionSearch];
            if (prefix.location==0 && prefix.length) { resolvedMode=1; input=[input substringFromIndex:prefix.length]; }
        }
        NSString *keyInput=resolvedMode==0 ? input.lowercaseString : input;
        if (resolvedMode==0 && [keyInput hasPrefix:@"@"]) keyInput=[keyInput substringFromIndex:1];
        [items addObject:@{@"input":input,@"mode":@(resolvedMode),@"key":[NSString stringWithFormat:@"%ld:%@",(long)resolvedMode,keyInput]}];
        if (items.count>300) break;
    }
    if (!items.count || items.count>300) {
        if (error) *error=[NSError errorWithDomain:@"DyyinFansBatch" code:400 userInfo:@{NSLocalizedDescriptionKey:items.count ? @"每批最多添加 300 行，请分批粘贴。" : @"请输入抖音号或主页链接，一行一个。"}];
        return nil;
    }
    return [items copy];
}
BOOL DyyinFansEntryDuplicate(NSArray *entries, NSDictionary *candidate) {
    for (id item in entries) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        for (NSString *key in @[@"id",@"uid",@"secUID",@"handle"]) {
            NSString *left=FText(item[key]), *right=FText(candidate[key]);
            if (!left.length || !right.length) continue;
            if ([key isEqual:@"handle"]) { if ([left caseInsensitiveCompare:right]==NSOrderedSame) return YES; }
            else if ([left isEqual:right]) return YES;
        }
    }
    return NO;
}

NSArray<NSDictionary *> *DyyinFansLibrarySelection(NSArray *entries) {
    NSMutableArray *result=[NSMutableArray new];
    for (id entry in entries) if ([entry isKindOfClass:NSDictionary.class] && FText(entry[@"id"]).length)
        [result addObject:@{@"id":entry[@"id"],@"enabled":@([entry[@"enabled"] boolValue])}];
    return [result copy];
}

NSArray<NSDictionary *> *DyyinFansBatchInputs(NSString *text, NSError **error) {
    return DyyinFansBatchInputsWithMode(text,0,error);
}
