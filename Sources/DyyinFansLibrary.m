// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansLibrary.h"
#import "DyyinFansModel.h"
#import "DyyinFansPolicy.h"
#include <math.h>

static NSString *const DyyinFansLibraryStoreKey = @"dyyin.fans.library.v1";
static NSString *const DyyinFansLibraryCacheKey = @"dyyin.fans.library.profiles.v1";
static NSTimeInterval const DyyinFansLibraryProfileTTL = 86400;
static NSTimeInterval const DyyinFansLibraryFailureTTL = 900;
static NSObject *DyyinFansLibraryLock(void) {
    static NSObject *lock; static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; }); return lock;
}
static NSString *DyyinFansLibraryAccount(NSString *account) { return DyyinFansUID(account) ? account : @"signed-out"; }
static NSString *DyyinFansLibraryText(id value, NSUInteger limit) {
    NSString *text = [DyyinFansString(value) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return text.length <= limit ? text : @"";
}
static NSTimeInterval DyyinFansLibraryTime(id value) {
    if (![value isKindOfClass:NSNumber.class]) return 0;
    NSTimeInterval time=[value doubleValue]; return isfinite(time) && time>0 ? time : 0;
}
static id DyyinFansLibrarySnapshot(id value) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nil error:nil] : nil;
}
NSArray<NSDictionary *> *DyyinFansLibraryNormalize(NSArray<NSDictionary *> *entries, NSError **error) {
    if (![entries isKindOfClass:NSArray.class] || entries.count > 300) {
        if (error) *error = DyyinFansError(400, @"主播库最多可保存 300 位主播。"); return nil;
    }
    NSMutableArray *normalized = [NSMutableArray array]; NSMutableSet *keys = [NSMutableSet set];
    for (id entry in entries) {
        if (![entry isKindOfClass:NSDictionary.class]) { if (error) *error = DyyinFansError(400,@"主播资料格式无效。"); return nil; }
        if (entry[@"enabled"] && ![entry[@"enabled"] isKindOfClass:NSNumber.class]) { if (error) *error = DyyinFansError(400,@"主播启用状态无效。"); return nil; }
        NSDictionary *limits=@{@"id":@300,@"handle":@64,@"uid":@80,@"secUID":@256,@"name":@128};
        for (NSString *key in limits) if (DyyinFansString(entry[key]).length > [limits[key] unsignedIntegerValue]) { if (error) *error=DyyinFansError(400,@"主播资料字段过长，请检查输入。"); return nil; }
        NSString *handle = DyyinFansLibraryText(entry[@"handle"], 64), *uid = DyyinFansLibraryText(entry[@"uid"], 80), *sec = DyyinFansLibraryText(entry[@"secUID"], 256);
        BOOL handleValid = DyyinFansASCIIHandle(handle.UTF8String, [handle lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
        if ((handle.length && !handleValid) || (uid.length && !DyyinFansUID(uid)) || (sec.length && !DyyinFansSecUID(sec)) || (!handle.length && !uid.length && !sec.length)) {
            if (error) *error = DyyinFansError(400,@"请填写准确的抖音号或有效的用户标识，数字抖音号不会自动当作 UID。"); return nil;
        }
        NSString *identifier = DyyinFansLibraryText(entry[@"id"], 300);
        if (!identifier.length) identifier = handle.length ? [@"handle:" stringByAppendingString:handle.lowercaseString] : uid.length ? [@"uid:" stringByAppendingString:uid] : [@"sec:" stringByAppendingString:sec];
        NSMutableArray *identityKeys = [NSMutableArray arrayWithObject:[@"id:" stringByAppendingString:identifier]];
        if (handle.length) [identityKeys addObject:[@"handle:" stringByAppendingString:handle.lowercaseString]];
        if (uid.length) [identityKeys addObject:[@"uid:" stringByAppendingString:uid]];
        if (sec.length) [identityKeys addObject:[@"sec:" stringByAppendingString:sec]];
        for (NSString *key in identityKeys) if ([keys containsObject:key]) { if (error) *error = DyyinFansError(409,@"主播库中有重复主播，请删除重复条目后保存。"); return nil; }
        [keys addObjectsFromArray:identityKeys];
        NSString *name = DyyinFansLibraryText(entry[@"name"],128), *room = DyyinFansLibraryText(entry[@"roomID"],80);
        NSString *clubName = DyyinFansLibraryText(entry[@"clubName"],64);
        if (!DyyinFansValidClubName(clubName)) clubName = @"";
        [normalized addObject:@{@"id":identifier,@"name":name.length ? name : handle.length ? handle : uid.length ? uid : @"主播",@"handle":handle,@"uid":uid,@"secUID":sec,@"avatarURL":DyyinFansImageURL(entry[@"avatarURL"]),@"roomID":DyyinFansUID(room) ? room : @"0",@"clubName":clubName,@"enabled":@(!entry[@"enabled"] || [entry[@"enabled"] boolValue])}];
    }
    return DyyinFansLibrarySnapshot(normalized);
}
static NSArray<NSDictionary *> *DyyinFansLibraryBuiltins(void) {
    static NSArray *entries; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *text =
        @"陈泽 9896719.\n"
        @"活着不玩不如死 76084627741\n"
        @"陈泽陈泽 woaihualai666\n"
        @"旭旭宝宝 renyixu1989\n"
        @"陈伯全能王 keyis153\n"
        @"陈伯小号 FF9985521\n"
        @"刘回 848686939\n"
        @"迪士尼在逃公主 60829777\n"
        @"斩虍 5152963\n"
        @"吕德华 dehua66888\n"
        @"阿哲 y522893\n"
        @"林思琪 852703780\n"
        @"三斤 o333\n"
        @"皮皮朱 yiyizhu1031\n"
        @"孙恩盛 xc72300\n"
        @"小软日记 xiaoruanriji\n"
        @"斤宝317 Tx0317888\n"
        @"余泽 323byb\n"
        @"迅猛龙 Yoursisterrp\n"
        @"王不染 5453940\n"
        @"贝儿 ntt989898\n"
        @"来福 68745005332\n"
        @"花小龙 huaxiaoze530\n"
        @"大哥远 zd1833232711\n"
        @"何秋亊 hzspyy\n"
        @"开心元元 KXyy12345678\n"
        @"喵小莎 meishasha0525\n"
        @"姜添 40198586290\n"
        @"coke老师 Ccoke\n"
        @"户外发 huwaifa168\n"
        @"云福晋 5200nono\n"
        @"惠子 sh61610827\n"
        @"龙浩天 hotan2029\n"
        @"王浩宇 Whys010821\n"
        @"索图 GaoGongZi888\n"
        @"HangHang HHang02\n"
        @"昊天 32707556121qu\n"
        @"金铲铲小叶 yeziyYX\n"
        @"克烈 kelie329157\n"
        @"红豆 502hongdou\n"
        @"白泽 66611144541\n"
        @"沙子哥 ylxsz2001\n"
        @"骚男 196343414\n"
        @"张大仙 Big688xian\n"
        @"PDD pdd_liumou101\n"
        @"UZI uzijzh970405\n"
        @"姿态 1311600154\n"
        @"一条小团团 tuantuanxhchibb\n"
        @"呆妹儿小霸王 d92000\n"
        @"沫子 Mozz36D\n"
        @"茄子 Bigqiezi\n"
        @"天赐 tianci775\n"
        @"大司马 NICE6666NS\n"
        @"疯狂小杨哥 6182390\n"
        @"李佳琦 people\n"
        @"董宇辉 1076554100\n"
        @"广东夫妇 AresCheng\n"
        @"papi酱 27213480170\n"
        @"张百乔 zbq960921\n"
        @"刘畊宏 lghfeiyoukakadia\n"
        @"涂磊 189251310\n"
        @"猴哥说车 hougeshuoche\n"
        @"郭有才 51192723700\n"
        @"唐艺 Baobao102\n"
        @"听泉赏宝 1676336575\n"
        @"木森 MS1407\n";
        NSMutableArray *rows = [NSMutableArray array];
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
            NSRange split = [line rangeOfString:@" " options:NSBackwardsSearch]; if (split.location == NSNotFound) continue;
            NSString *name = [line substringToIndex:split.location], *handle = [line substringFromIndex:NSMaxRange(split)];
            [rows addObject:@{@"id":[@"builtin:" stringByAppendingString:handle.lowercaseString],@"name":name,@"handle":handle,@"enabled":@YES}];
        }
        entries = DyyinFansLibraryNormalize(rows,nil);
    }); return entries ?: @[];
}
static NSString *DyyinFansLibraryProfileKey(NSDictionary *entry) {
    NSString *handle = DyyinFansLibraryText(entry[@"handle"],64);
    if (handle.length) return [@"handle:" stringByAppendingString:handle.lowercaseString];
    if (DyyinFansUID(entry[@"uid"])) return [@"uid:" stringByAppendingString:entry[@"uid"]];
    if (DyyinFansSecUID(entry[@"secUID"])) return [@"sec:" stringByAppendingString:entry[@"secUID"]];
    return @"";
}
static BOOL DyyinFansLibraryProfileMatches(NSDictionary *entry, NSDictionary *person) {
    if (![person isKindOfClass:NSDictionary.class]) return NO;
    if (!DyyinFansUID(person[@"uid"])) return NO;
    if (DyyinFansUID(entry[@"uid"]) || DyyinFansSecUID(entry[@"secUID"])) return DyyinFansSamePerson(entry,person);
    return DyyinFansHandleMatches(person,DyyinFansString(entry[@"handle"]));
}
static NSDictionary *DyyinFansLibraryCachedRecord(NSDictionary *entry, NSString *account) {
    @synchronized (DyyinFansLibraryLock()) {
        id accounts = [DyyinPreferences() dictionaryForKey:DyyinFansLibraryCacheKey];
        id records = [accounts isKindOfClass:NSDictionary.class] ? accounts[DyyinFansLibraryAccount(account)] : nil;
        id record = [records isKindOfClass:NSDictionary.class] ? records[DyyinFansLibraryProfileKey(entry)] : nil;
        return [record isKindOfClass:NSDictionary.class] ? DyyinFansLibrarySnapshot(record) : nil;
    }
}
NSDictionary *DyyinFansLibraryEnrichedEntry(NSDictionary *entry, NSString *account) {
    NSArray *normalized = DyyinFansLibraryNormalize(@[entry ?: @{}], nil); if (!normalized.count) return nil;
    NSMutableDictionary *result = [normalized.firstObject mutableCopy]; NSDictionary *record = DyyinFansLibraryCachedRecord(result,account);
    NSDictionary *person = [record[@"person"] isKindOfClass:NSDictionary.class] ? DyyinFansPerson(record[@"person"]) : nil;
    if ([person isKindOfClass:NSDictionary.class] && DyyinFansLibraryProfileMatches(result,person)) {
        for (NSString *key in @[@"uid",@"secUID",@"name",@"avatarURL",@"roomID"]) if (DyyinFansString(person[key]).length) result[key] = person[key];
        if ([person[@"payLevel"] isKindOfClass:NSNumber.class]) result[@"payLevel"] = person[@"payLevel"];
        if ([person[@"payDiamond"] isKindOfClass:NSNumber.class]) result[@"payDiamond"] = person[@"payDiamond"];
        if ([person[@"payDiamondMin"] isKindOfClass:NSNumber.class]) result[@"payDiamondMin"] = person[@"payDiamondMin"];
        if ([person[@"payDiamondMax"] isKindOfClass:NSNumber.class]) result[@"payDiamondMax"] = person[@"payDiamondMax"];
        if (!DyyinFansString(result[@"handle"]).length && DyyinFansString(person[@"handle"]).length) result[@"handle"] = person[@"handle"];
        // DyyinFansPerson 会剥掉 clubName，直接读缓存记录里的原始值。
        NSString *cachedClubName = [record[@"person"] isKindOfClass:NSDictionary.class] ? record[@"person"][@"clubName"] : nil;
        if (!DyyinFansValidClubName(result[@"clubName"]) && DyyinFansValidClubName(cachedClubName)) result[@"clubName"] = cachedClubName;
        NSTimeInterval stored=DyyinFansLibraryTime(record[@"time"]), age=NSDate.date.timeIntervalSince1970-stored;
        result[@"profileState"] = @"resolved"; result[@"cachedAt"] = @(stored);
        if (age < 0 || age > 120) result[@"roomID"] = @"0";
    } else result[@"profileState"] = @"unresolved";
    if ([record[@"failure"] isKindOfClass:NSString.class]) { result[@"resolutionReason"] = record[@"failure"]; result[@"resolutionRetryAfter"] = @(DyyinFansLibraryTime(record[@"failureTime"]) + DyyinFansLibraryFailureTTL); }
    return DyyinFansLibrarySnapshot(result);
}
NSArray<NSDictionary *> *DyyinFansLibraryEntries(NSString *account) {
    NSArray *entries;
    @synchronized (DyyinFansLibraryLock()) {
        id accounts = [DyyinPreferences() dictionaryForKey:DyyinFansLibraryStoreKey];
        id saved = [accounts isKindOfClass:NSDictionary.class] ? accounts[DyyinFansLibraryAccount(account)] : nil;
        entries = [saved isKindOfClass:NSArray.class] ? DyyinFansLibraryNormalize(saved,nil) : nil;
    }
    if (!entries) entries = DyyinFansLibraryBuiltins();
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:entries.count];
    for (NSDictionary *entry in entries) { NSDictionary *enriched = DyyinFansLibraryEnrichedEntry(entry,account); if (enriched) [result addObject:enriched]; }
    return [result copy];
}
NSArray<NSDictionary *> *DyyinFansLibraryDefaultEntries(NSString *account) {
    NSArray *entries = DyyinFansLibraryBuiltins();
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:entries.count];
    for (NSDictionary *entry in entries) { NSDictionary *enriched = DyyinFansLibraryEnrichedEntry(entry,account); if (enriched) [result addObject:enriched]; }
    return [result copy];
}
BOOL DyyinFansLibrarySave(NSArray<NSDictionary *> *entries, NSString *account, NSError **error) {
    NSArray *normalized = DyyinFansLibraryNormalize(entries,error); if (!normalized) return NO;
    @synchronized (DyyinFansLibraryLock()) {
        id saved = [DyyinPreferences() dictionaryForKey:DyyinFansLibraryStoreKey];
        NSMutableDictionary *accounts = [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary dictionary];
        accounts[DyyinFansLibraryAccount(account)] = normalized;
        [DyyinPreferences() setObject:accounts forKey:DyyinFansLibraryStoreKey];
    }
    return YES;
}
NSDictionary *DyyinFansLibraryCachedProfile(NSDictionary *entry, NSString *account, NSError **error) {
    NSDictionary *record = DyyinFansLibraryCachedRecord(entry,account); NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSTimeInterval failureAge = now - DyyinFansLibraryTime(record[@"failureTime"]);
    if ([record[@"failure"] isKindOfClass:NSString.class] && failureAge >= 0 && failureAge < DyyinFansLibraryFailureTTL) {
        if (error) *error = [NSError errorWithDomain:@"DyyinFans" code:429 userInfo:@{NSLocalizedDescriptionKey:record[@"failure"],@"DyyinFansCachedFailure":@YES}]; return nil;
    }
    NSTimeInterval age = now - DyyinFansLibraryTime(record[@"time"]);
    if (age < 0 || age >= DyyinFansLibraryProfileTTL || ![record[@"person"] isKindOfClass:NSDictionary.class] || !DyyinFansLibraryProfileMatches(entry,record[@"person"])) return nil;
    return DyyinFansLibraryEnrichedEntry(entry,account);
}
void DyyinFansLibraryCacheProfile(NSDictionary *entry, NSString *account, NSDictionary *person, NSError *error) {
    if (![entry isKindOfClass:NSDictionary.class] || (person && ![person isKindOfClass:NSDictionary.class])) return;
    NSString *clubName = person && DyyinFansValidClubName(person[@"clubName"]) ? person[@"clubName"] : nil;
    if (person) { person=DyyinFansPerson(person); if (!person) return; }
    NSString *key = DyyinFansLibraryProfileKey(entry); if (!key.length || (error && error.code == -999)) return;
    if (person && !DyyinFansLibraryProfileMatches(entry,person)) return;
    if (!person && !error) return;
    @synchronized (DyyinFansLibraryLock()) {
        id saved = [DyyinPreferences() dictionaryForKey:DyyinFansLibraryCacheKey];
        NSMutableDictionary *accounts = [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary dictionary];
        NSString *accountKey = DyyinFansLibraryAccount(account);
        id previous = accounts[accountKey]; NSMutableDictionary *records = [previous isKindOfClass:NSDictionary.class] ? [previous mutableCopy] : [NSMutableDictionary dictionary];
        NSMutableDictionary *record = [records[key] isKindOfClass:NSDictionary.class] ? [records[key] mutableCopy] : [NSMutableDictionary dictionary];
        if (person) {
            NSMutableDictionary *stored = [person mutableCopy];
            // 资料刷新不冲掉已补查到的团名：新资料没带就沿用旧记录的。
            NSString *kept = clubName ?: ([record[@"person"] isKindOfClass:NSDictionary.class] && DyyinFansValidClubName(record[@"person"][@"clubName"]) ? record[@"person"][@"clubName"] : nil);
            if (kept) stored[@"clubName"] = kept;
            record[@"person"] = DyyinFansLibrarySnapshot(stored); record[@"time"] = @(NSDate.date.timeIntervalSince1970); [record removeObjectForKey:@"failure"]; [record removeObjectForKey:@"failureTime"];
        }
        else { record[@"failure"] = error.localizedDescription ?: @"暂未取得主播资料，稍后再试。"; record[@"failureTime"] = @(NSDate.date.timeIntervalSince1970); }
        records[key] = record;
        if (records.count > 400) {
            NSArray *ordered = [records.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b) {
                double ta = MAX(DyyinFansLibraryTime(DyyinFansRead(records[a],@"time")),DyyinFansLibraryTime(DyyinFansRead(records[a],@"failureTime")));
                double tb = MAX(DyyinFansLibraryTime(DyyinFansRead(records[b],@"time")),DyyinFansLibraryTime(DyyinFansRead(records[b],@"failureTime"))); return [@(ta) compare:@(tb)];
            }];
            for (NSUInteger i=0; records.count > 400; i++) [records removeObjectForKey:ordered[i]];
        }
        accounts[accountKey] = records;
        if (accounts.count > 8) for (NSString *old in [accounts.allKeys copy]) if (![old isEqual:accountKey] && accounts.count > 8) [accounts removeObjectForKey:old];
        [DyyinPreferences() setObject:accounts forKey:DyyinFansLibraryCacheKey];
    }
}

void DyyinFansLibrarySetClubName(NSDictionary *entry, NSString *account, NSString *clubName) {
    if (![entry isKindOfClass:NSDictionary.class] || !DyyinFansValidClubName(clubName)) return;
    NSString *accountKey = DyyinFansLibraryAccount(account);
    NSString *entryID = DyyinFansString(entry[@"id"]), *uid = DyyinFansString(entry[@"uid"]);
    NSString *handle = [DyyinFansString(entry[@"handle"]) lowercaseString];
    @synchronized (DyyinFansLibraryLock()) {
        // 1) 已保存的主播库条目：按 id/uid/抖音号匹配写 clubName（Normalize 已保留该字段）。
        id saved = [DyyinPreferences() dictionaryForKey:DyyinFansLibraryStoreKey];
        id list = [saved isKindOfClass:NSDictionary.class] ? saved[accountKey] : nil;
        if ([list isKindOfClass:NSArray.class]) {
            NSMutableArray *updated = [NSMutableArray arrayWithCapacity:[list count]]; BOOL changed = NO;
            for (id item in list) {
                if (![item isKindOfClass:NSDictionary.class]) { [updated addObject:item]; continue; }
                BOOL match = (entryID.length && [DyyinFansString(item[@"id"]) isEqual:entryID]) ||
                    (DyyinFansUID(uid) && [DyyinFansString(item[@"uid"]) isEqual:uid]) ||
                    (handle.length && [[DyyinFansString(item[@"handle"]) lowercaseString] isEqual:handle]);
                if (match && ![DyyinFansString(item[@"clubName"]) isEqual:clubName]) {
                    NSMutableDictionary *copy = [item mutableCopy]; copy[@"clubName"] = clubName;
                    [updated addObject:copy]; changed = YES;
                } else [updated addObject:item];
            }
            if (changed) {
                NSArray *normalized = DyyinFansLibraryNormalize(updated, nil);
                if (normalized) {
                    NSMutableDictionary *accounts = [saved mutableCopy];
                    accounts[accountKey] = normalized;
                    [DyyinPreferences() setObject:accounts forKey:DyyinFansLibraryStoreKey];
                }
            }
        }
        // 2) 资料缓存 person.clubName：EnrichedEntry 会带回条目，内置库未保存时也靠它下次显示。
        NSString *key = DyyinFansLibraryProfileKey(entry);
        if (!key.length) return;
        id savedCache = [DyyinPreferences() dictionaryForKey:DyyinFansLibraryCacheKey];
        id records = [savedCache isKindOfClass:NSDictionary.class] ? savedCache[accountKey] : nil;
        id record = [records isKindOfClass:NSDictionary.class] ? records[key] : nil;
        if (![record isKindOfClass:NSDictionary.class] || ![record[@"person"] isKindOfClass:NSDictionary.class]) return;
        if ([DyyinFansString(record[@"person"][@"clubName"]) isEqual:clubName]) return;
        NSMutableDictionary *accounts = [savedCache mutableCopy];
        NSMutableDictionary *mutableRecords = [records mutableCopy];
        NSMutableDictionary *mutableRecord = [record mutableCopy];
        NSMutableDictionary *person = [record[@"person"] mutableCopy];
        person[@"clubName"] = clubName;
        mutableRecord[@"person"] = DyyinFansLibrarySnapshot(person);
        mutableRecords[key] = mutableRecord;
        accounts[accountKey] = mutableRecords;
        [DyyinPreferences() setObject:accounts forKey:DyyinFansLibraryCacheKey];
    }
}
