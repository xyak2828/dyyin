// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveAnalysisModel.h"
#import "DyyinLiveAnalysisScores.h"
#import <zlib.h>
#import <limits.h>
#include <math.h>
NSString *DyyinLAText(id v) { return [v isKindOfClass:NSString.class] ? v : [v isKindOfClass:NSNumber.class] ? [v stringValue] : @""; }
NSDictionary *DyyinLAObject(id v) { return [v isKindOfClass:NSDictionary.class] ? v : @{}; }
NSArray *DyyinLAArray(id v) { return [v isKindOfClass:NSArray.class] ? v : @[]; }
NSString *DyyinLAInteger(id v) {
    if ([v isKindOfClass:NSNumber.class] && ([v class]==[@(YES) class] || strchr("fd",[v objCType][0]))) return @"";
    NSString *s=DyyinLAText(v); if (!s.length || s.length>20) return @"";
    for (NSUInteger i=0;i<s.length;i++) if ([s characterAtIndex:i]<'0' || [s characterAtIndex:i]>'9') return @"";
    if (s.length==20 && [s compare:@"18446744073709551615"]==NSOrderedDescending) return @"";
    return s;
}
NSString *DyyinLASignedInteger(id value) {
    if ([value isKindOfClass:NSNumber.class] && ([value class]==[@(YES) class] || strchr("fd",[value objCType][0]))) return @"";
    NSString *text=DyyinLAText(value);
    BOOL negative=[text hasPrefix:@"-"];
    NSString *digits=DyyinLAInteger(negative ? [text substringFromIndex:1] : text);
    NSString *limit=negative ? @"9223372036854775808" : @"9223372036854775807";
    if (!digits.length || digits.length>limit.length || (digits.length==limit.length && [digits compare:limit]==NSOrderedDescending)) return @"";
    return [@(strtoll(text.UTF8String,NULL,10)) stringValue];
}
NSString *DyyinLAIdentifier(id value) {
    NSString *s=DyyinLAInteger(value);
    for (NSUInteger i=0;i<s.length;i++) if ([s characterAtIndex:i]!='0') return s;
    return nil;
}
static NSArray *LAPublicAvatarURLs(NSDictionary *u) {
    NSMutableOrderedSet *avatars=[NSMutableOrderedSet orderedSet];
    for (NSString *field in @[@"avatar_thumb",@"avatar_medium",@"avatar_large"]) {
        for (id candidate in DyyinLAArray(DyyinLAObject(u[field])[@"url_list"])) {
            if (![candidate isKindOfClass:NSString.class] || [candidate length]>4096 || avatars.count>=12) continue;
            NSURL *url=[NSURL URLWithString:candidate];
            if ([url.scheme.lowercaseString isEqual:@"https"] && url.host.length && !url.user && !url.password) [avatars addObject:candidate];
        }
    }
    return avatars.array;
}
NSDictionary *DyyinLAUser(id value) {
    NSDictionary *u=DyyinLAObject(value);
    NSString *uid=DyyinLAIdentifier(u[@"id_str"]) ?: DyyinLAIdentifier(u[@"id"]) ?: DyyinLAIdentifier(u[@"uid"]) ?: @"";
    NSArray *rooms=DyyinLAArray(DyyinLAObject(u[@"own_room"])[@"room_ids_str"]);
    return @{@"uid":uid,@"sec":DyyinLAText(u[@"sec_uid"] ?: u[@"sec_user_id"] ?: u[@"secUid"]),@"name":DyyinLAText(u[@"nickname"] ?: u[@"name"] ?: u[@"user_name"] ?: u[@"userName"]),
        @"handle":DyyinLAText(u[@"display_id"] ?: u[@"unique_id"] ?: u[@"uniqueId"]),@"room":DyyinLAIdentifier(rooms.firstObject) ?: @"",@"avatarURLs":LAPublicAvatarURLs(u),
        @"club":DyyinLAText(DyyinLAObject(DyyinLAObject(u[@"fans_club"])[@"data"])[@"club_name"])};
}
static NSString *LAHelpText(NSDictionary *rank) {
    NSString *exact=DyyinLAInteger(rank[@"contributor_count"]); if (exact.length) return exact;
    NSString *text=DyyinLAText(rank[@"contributor_text"]); if (text.length) return text;
    NSRegularExpression *pattern=[NSRegularExpression regularExpressionWithPattern:@"^(?:已有)?[0-9]+(?:[.][0-9]+)?[万亿]?[+＋]?人(?:助力|已助力)$" options:0 error:NULL];
    for (id tag in DyyinLAArray(rank[@"tags"])) {
        NSString *value=DyyinLAText(tag); if (value.length && [pattern firstMatchInString:value options:0 range:NSMakeRange(0,value.length)]) return value;
    } return @"";
}
static void LARoomPK(NSMutableDictionary *row, NSDictionary *room) {
    NSDictionary *settings=DyyinLAObject(DyyinLAObject(room[@"link_mic"])[@"battle_settings"]);
    NSString *finished=DyyinLAText(settings[@"finished"]);
    if (!DyyinLAIdentifier(settings[@"battle_id"]) || ![@[@"0",@"1"] containsObject:finished]) return;
    uint64_t start=strtoull(DyyinLAInteger(settings[@"start_time_ms"]).UTF8String,NULL,10);
    uint64_t duration=strtoull(DyyinLAInteger(settings[@"duration"]).UTF8String,NULL,10);
    BOOL expired=start && duration && duration<=86400 && start+duration*1000<=(uint64_t)(NSDate.date.timeIntervalSince1970*1000);
    row[@"pkActive"]=@([finished isEqual:@"0"] && !expired && (!row[@"live"] || [row[@"live"] boolValue]));
    row[@"pkChecked"]=@(NSDate.date.timeIntervalSince1970);
}
NSArray *DyyinLARanks(id response) {
    NSDictionary *meta=DyyinLAObject(response); NSString *kind=DyyinLAInteger(meta[@"dyyin_rank_type"]);
    NSString *source=DyyinLAText(meta[@"dyyin_source"]);
    if ((kind.length && ![kind isEqual:@"3"]) || (source.length && ![@[@"popularity",@"popularity_rank",@"hour_detail",@"hot"] containsObject:source])) return @[];
    NSMutableArray *out=[NSMutableArray new]; NSMutableSet *seen=[NSMutableSet new];
    for (id raw in DyyinLAArray(DyyinLAObject(DyyinLAObject(response)[@"data"])[@"ranks"])) {
        NSDictionary *r=DyyinLAObject(raw); NSMutableDictionary *v=[DyyinLAUser(r[@"user"] ?: r[@"simple_user"]) mutableCopy];
        NSString *key=[v[@"uid"] length] ? v[@"uid"] : v[@"sec"];
        if (!key.length || [seen containsObject:key]) continue;
        v[@"key"]=key; v[@"rank"]=DyyinLAInteger(r[@"rank"] ?: r[@"index"]); v[@"popularity"]=DyyinLAText(r[@"score_str"] ?: r[@"gap_description"]);
        NSMutableDictionary *readingInput=[r mutableCopy];
        readingInput[@"dyyin_source"]=source.length ? source : (DyyinLAText(r[@"source"]).length ? r[@"source"] : @"popularity");
        v[@"popularityReading"]=DyyinLAPopularityReading(readingInput) ?: @{};
        NSDictionary *rankRoom=DyyinLAObject(r[@"room"]);
        NSDictionary *rankStats=DyyinLAObject(r[@"stats"]);
        if (!rankStats.count) rankStats=DyyinLAObject(rankRoom[@"stats"]);
        NSString *newFollowers=DyyinLAInteger(rankStats[@"follow_count"] ?: rankStats[@"followCount"]);
        if (newFollowers.length) v[@"newFollowers"]=newFollowers;
        if ([source isEqual:@"hot"]) {
            NSDictionary *rawUser=DyyinLAObject(r[@"user"] ?: r[@"simple_user"]);
            NSString *numericUID=DyyinLAIdentifier(rawUser[@"id"]), *textUID=DyyinLAIdentifier(rawUser[@"id_str"]);
            if (numericUID && textUID && ![numericUID isEqual:textUID]) continue;
            NSDictionary *room=rankRoom;
            NSString *rid=DyyinLAIdentifier(room[@"id_str"]) ?: DyyinLAIdentifier(room[@"id"]);
            NSString *numeric=DyyinLAIdentifier(room[@"id"]), *text=DyyinLAIdentifier(room[@"id_str"]);
            if (!rid || (numeric && text && ![numeric isEqual:text]) || ![v[@"uid"] length]) continue;
            NSDictionary *owner=DyyinLAUser(room[@"owner"]);
            if ([owner[@"uid"] length] && ![owner[@"uid"] isEqual:v[@"uid"]]) continue;
            v[@"room"]=rid; v[@"online"]=DyyinLAInteger(room[@"user_count"]);
            NSDictionary *stats=DyyinLAObject(room[@"stats"]);
            v[@"total"]=DyyinLAInteger(stats[@"total_user"]); v[@"likes"]=DyyinLAInteger(room[@"like_count"]);
            v[@"roomOwnerUID"]=v[@"uid"]; v[@"roomOwnerSec"]=v[@"sec"];
            v[@"title"]=DyyinLAText(room[@"title"]); v[@"source"]=@"hot";
            v[@"updated_at"]=DyyinLAInteger(DyyinLAObject(meta[@"data"])[@"updated_at"]);
            v[@"live"]=room[@"status"] ? @([DyyinLAInteger(room[@"status"]) isEqual:@"2"]) : @YES;
            LARoomPK(v,room);
            if (v[@"pkChecked"] && [v[@"updated_at"] length]) v[@"pkChecked"]=@([v[@"updated_at"] doubleValue]);
        }
        [seen addObject:key]; v[@"help"]=LAHelpText(r); [out addObject:v]; if (out.count==100) break;
    }
    return out;
}
NSDictionary *DyyinLAClubInfo(id response, NSString *room, NSString *anchor) {
    NSDictionary *outer=DyyinLAObject(response), *data=DyyinLAObject(outer[@"data"]), *club=DyyinLAObject(data[@"club_info"]);
    if (![DyyinLAInteger(outer[@"status_code"]) isEqual:@"0"] || !DyyinLAIdentifier(room) || !DyyinLAIdentifier(anchor) || !club.count) return nil;
    for (NSDictionary *object in @[data,club]) {
        for (NSString *key in @[@"room_id_str",@"room_id"]) if (object[key] && ![DyyinLAIdentifier(object[key]) isEqual:room]) return nil;
        for (NSString *key in @[@"anchor_id_str",@"anchor_id"]) if (object[key] && ![DyyinLAIdentifier(object[key]) isEqual:anchor]) return nil;
    }
    NSString *count=DyyinLAInteger(club[@"total_fans_count"]);
    if (!count.length) return nil;
    return @{@"room":room,@"uid":anchor,@"clubChecked":@(NSDate.date.timeIntervalSince1970),@"fanClubTotal":count};
}
NSDictionary *DyyinLARoom(id response) {
    NSDictionary *d=DyyinLAObject(DyyinLAObject(response)[@"data"]);
    if ([d[@"data"] isKindOfClass:NSArray.class]) d=DyyinLAObject([d[@"data"] firstObject]);
    else if ([d[@"room"] isKindOfClass:NSDictionary.class]) d=d[@"room"];
    if (!d.count) return @{@"live":@NO,@"room":@"",@"checked":@(NSDate.date.timeIntervalSince1970)};
    BOOL live=[DyyinLAInteger(d[@"status"]) isEqual:@"2"];
    NSMutableDictionary *r=[DyyinLAUser(d[@"owner"]) mutableCopy];
    r[@"roomOwnerUID"]=r[@"uid"]; r[@"roomOwnerSec"]=r[@"sec"];
    r[@"room"]=DyyinLAIdentifier(d[@"id_str"]) ?: DyyinLAIdentifier(d[@"id"]) ?: @""; r[@"live"]=@(live);
    NSString *online=DyyinLAInteger(d[@"user_count"]); NSDictionary *stats=DyyinLAObject(d[@"stats"]);
    r[@"online"]=online.length ? online : DyyinLAInteger(DyyinLAObject(d[@"stats"])[@"user_count"]); r[@"total"]=DyyinLAInteger(DyyinLAObject(d[@"stats"])[@"total_user"]);
    NSString *newFollowers=DyyinLAInteger(stats[@"follow_count"]);
    if (newFollowers.length) r[@"newFollowers"]=newFollowers;
    r[@"likes"]=DyyinLAInteger(d[@"like_count"]); r[@"title"]=DyyinLAText(d[@"title"]); r[@"started"]=DyyinLAInteger(d[@"create_time"]);
    r[@"checked"]=@(NSDate.date.timeIntervalSince1970); LARoomPK(r,d); return r;
}
static BOOL LAHidden(NSDictionary *row);
static void LAMaskAudienceRow(NSMutableDictionary *row) {
    row[@"hidden"]=@YES; row[@"name"]=@"隐身用户"; row[@"avatarURLs"]=@[]; row[@"sec"]=@"";
    row[@"handle"]=@""; row[@"club"]=@""; row[@"contribution"]=@"未公开";
}
NSArray *DyyinLAContributors(id response) {
    NSMutableArray *out=[NSMutableArray new];
    NSDictionary *index=DyyinLAAudienceScoreIndex(response);
    for (id raw in DyyinLAArray(DyyinLAObject(DyyinLAObject(response)[@"data"])[@"ranks"])) {
        NSDictionary *r=DyyinLAObject(raw); NSMutableDictionary *v=[DyyinLAUser(r[@"user"] ?: r[@"simple_user"]) mutableCopy];
        NSDictionary *binding=index[v[@"uid"]];
        NSString *score=DyyinLAInteger(binding[@"score"]);
        NSDictionary *user=DyyinLAObject(r[@"user"] ?: r[@"simple_user"]);
        BOOL hidden=LAHidden(r) || LAHidden(user) || [binding[@"hidden"] boolValue];
        v[@"hidden"]=@(hidden);
        v[@"rank"]=DyyinLAInteger(r[@"rank"]);
        v[@"contribution"]=!hidden && score.length ? score : @"未公开";
        v[@"source"]=@"room_contribution"; v[@"sourceLabel"]=@"房间贡献";
        v[@"description"]=DyyinLAText(r[@"score_description"]); if (hidden) LAMaskAudienceRow(v); [out addObject:v]; if(out.count==100)break;
    }
    return out;
}
static BOOL LAHidden(NSDictionary *row) {
    for (NSString *flag in @[@"is_hidden",@"isHidden",@"profile_hidden",@"profileHidden",@"score_hidden",@"hide_score",@"is_anonymous"])
        if ([DyyinLAText(row[flag]) boolValue]) return YES;
    return NO;
}
static BOOL LAOrdinalScores(NSArray *rows, NSString *key) {
    NSUInteger compared=0;
    for (NSDictionary *row in rows) {
        if (![row isKindOfClass:NSDictionary.class] || LAHidden(row) || LAHidden(DyyinLAObject(row[@"user"] ?: row[@"simple_user"]))) continue;
        NSString *value=DyyinLAInteger(row[key]), *rank=DyyinLAIdentifier(row[@"rank"]);
        if (!value.length) continue;
        if (!rank || ![value isEqual:rank]) return NO;
        compared++;
    }
    return compared>=2;
}
static NSString *LAFormattedScore(id value) {
    NSString *text=[DyyinLAText(value) stringByReplacingOccurrencesOfString:@"," withString:@""];
    text=[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *plain=DyyinLAInteger(text); if (plain.length) return plain;
    double factor=1; NSString *number=text;
    if ([text hasSuffix:@"亿"]) { factor=100000000; number=[text substringToIndex:text.length-1]; }
    else if ([text hasSuffix:@"万"]) { factor=10000; number=[text substringToIndex:text.length-1]; }
    else if ([text hasSuffix:@"千"]) { factor=1000; number=[text substringToIndex:text.length-1]; }
    else return @"";
    NSScanner *scanner=[NSScanner scannerWithString:number]; double parsed=0;
    if (![scanner scanDouble:&parsed] || !scanner.isAtEnd || parsed<0) return @"";
    return [@((long long)llround(parsed*factor)) stringValue];
}
static NSString *LARowScore(NSDictionary *row) {
    BOOL pk=[row[@"source"] isEqual:@"pk_contribution"];
    BOOL placeholder=[DyyinLAText(row[@"dyyin_audience_placeholder"]) boolValue];
    NSString *visible=LAFormattedScore(row[@"score_description"] ?: row[@"score_desc"] ?: row[@"scoreDescription"]);
    for (NSString *name in @[@"exactly_score",@"exactlyScore",@"score_str",@"scoreStr",@"contribution_score",@"contributionScore",@"contribution_value",@"contributionValue",@"contribution",@"gift_score",@"giftScore",@"diamond_count",@"diamondCount",@"score_value",@"scoreValue",@"points",@"point",@"value"]) {
        NSString *v=pk ? DyyinLASignedInteger(row[name]) : DyyinLAInteger(row[name]);
        if (v.length && (!placeholder || strtoull(v.UTF8String,NULL,10)>1 || [v isEqual:visible])) return v;
    }
    NSString *v=pk ? DyyinLASignedInteger(row[@"score"]) : DyyinLAInteger(row[@"score"]);
    if (placeholder && v.length && strtoull(v.UTF8String,NULL,10)<=1 && ![v isEqual:visible]) v=nil;
    BOOL sourced=[@[@"pk_contribution",@"room_contribution"] containsObject:DyyinLAText(row[@"source"])];
    if (v.length && (sourced || strtoull(v.UTF8String,NULL,10)>1 || [v isEqual:visible])) return v;
    // score 缺失/占位时，用 score_description 的格式化数值（如 1.2万）兜底。
    if (visible.length && strtoull(visible.UTF8String,NULL,10)>1) return visible;
    return nil;
}
NSDictionary *DyyinLAAudienceBinding(NSArray *sources) {
    NSMutableSet *uids=[NSMutableSet new], *scores=[NSMutableSet new]; BOOL hidden=NO;
    NSString *metric=@"native_contribution", *label=@"贡献";
    for (id source in sources) {
        NSDictionary *row=DyyinLAObject(source), *user=DyyinLAObject(row[@"user"] ?: row[@"simple_user"]);
        hidden |= LAHidden(row) || LAHidden(user);
        for (NSString *key in @[@"user_id_str",@"userIdStr",@"userID",@"user_id",@"userId",@"uid",@"data-uid",@"data-user-id"]) {
            NSString *uid=DyyinLAIdentifier(row[key]); if (uid) [uids addObject:uid];
        }
        for (NSString *key in @[@"id_str",@"id",@"uid"]) {
            NSString *uid=DyyinLAIdentifier(user[key]); if (uid) [uids addObject:uid];
        }
        NSString *score=LARowScore(row); if (score) { [scores addObject:score];
            if ([DyyinLAText(row[@"source"]) length]) { metric=DyyinLAText(row[@"source"]); label=DyyinLAText(row[@"sourceLabel"]); }
        }
    }
    if (uids.count!=1) return nil;
    return @{@"uid":uids.anyObject,@"hidden":@(hidden || scores.count>1),@"score":!hidden && scores.count==1 ? scores.anyObject : @"",@"source":metric,@"sourceLabel":label};
}
NSString *DyyinLAAudienceItemUID(id itemKey, NSDictionary *authorizedIndex, BOOL allowLabeledUID) {
    NSString *key=DyyinLAText(itemKey); BOOL labeled=NO;
    for (NSString *prefix in @[@"uid:",@"user_id:",@"user-"]) {
        if ([key hasPrefix:prefix]) { key=[key substringFromIndex:prefix.length]; labeled=YES; break; }
    }
    NSString *uid=DyyinLAIdentifier(key);
    if (!uid || ![uid isEqual:key]) return nil;
    if (authorizedIndex[uid]) return uid;
    return labeled && allowLabeledUID && uid.length>=6 ? uid : nil;
}
BOOL DyyinLAAudienceResponseMatches(NSDictionary *response, NSString *room) {
    NSDictionary *data=DyyinLAObject(response[@"data"]);
    if (![DyyinLAInteger(response[@"status_code"]) isEqual:@"0"] || ![data[@"ranks"] isKindOfClass:NSArray.class] || !room.length) return NO;
    for (NSString *key in @[@"room_id",@"room_id_str"]) {
        if (data[key] && ![DyyinLAIdentifier(data[key]) isEqual:room]) return NO;
    }
    // rank_type 改版兼容：只要房间对得上且有 ranks，不因类型值变化整表丢弃。
    return YES;
}
NSDictionary *DyyinLAAudienceScoreIndex(id response) {
    NSDictionary *meta=DyyinLAObject(response), *data=DyyinLAObject(meta[@"data"]);
    NSArray *ranks=DyyinLAArray(data[@"ranks"]);
    BOOL placeholder=[@[@"18",@"22",@"30",@"34"] containsObject:DyyinLAInteger(data[@"rank_type"] ?: meta[@"dyyin_rank_type"]) ?: @""] || [DyyinLAText(meta[@"dyyin_source"]) isEqual:@"audience_rank"];
    BOOL ordinal=placeholder && LAOrdinalScores(ranks,@"score");
    NSMutableDictionary *index=[NSMutableDictionary new];
    for (NSDictionary *row in ranks) {
        if (![row isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *trusted=[row mutableCopy];
        [trusted removeObjectForKey:@"source"]; [trusted removeObjectForKey:@"sourceLabel"];
        if (ordinal) [trusted removeObjectForKey:@"score"];
        trusted[@"dyyin_audience_placeholder"]=@(placeholder);
        trusted[@"dyyin_authenticated"]=@NO;
        NSDictionary *binding=DyyinLAAudienceBinding(@[trusted]); NSString *uid=binding[@"uid"];
        if (uid) index[uid]=index[uid] ? @{@"hidden":@YES} : binding;
    }
    return index;
}
static BOOL LAVarint(const uint8_t *b,NSUInteger n,NSUInteger *i,uint64_t *out) {
    uint64_t x=0; for (unsigned s=0;s<70;s+=7) { if(*i>=n)return NO; uint8_t c=b[(*i)++]; if(s==63 && (c&254))return NO; x|=(uint64_t)(c&127)<<s; if(!(c&128)){*out=x;return YES;} } return NO;
}
NSDictionary *DyyinLAProto(NSData *data) {
    if(![data isKindOfClass:NSData.class] || data.length>4*1024*1024)return nil;
    const uint8_t *b=data.bytes; NSUInteger i=0,count=0; NSMutableDictionary *m=[NSMutableDictionary new];
    while(i<data.length) {
        uint64_t tag=0,v=0; if(++count>20000 || !LAVarint(b,data.length,&i,&tag) || !(tag>>3) || (tag>>3)>0x1fffffff)return nil;
        id item; unsigned wire=tag&7;
        if(wire==0){if(!LAVarint(b,data.length,&i,&v))return nil;item=@(v);}
        else if(wire==2){if(!LAVarint(b,data.length,&i,&v) || v>data.length-i)return nil;item=[data subdataWithRange:NSMakeRange(i,(NSUInteger)v)];i+=(NSUInteger)v;}
        else if(wire==1 || wire==5){NSUInteger len=wire==1?8:4;if(len>data.length-i)return nil;i+=len;continue;}
        else return nil;
        NSNumber *key=@(tag>>3); if(!m[key])m[key]=[NSMutableArray new]; [m[key] addObject:item];
    }return m;
}
NSData *DyyinLAProtoBytes(NSDictionary *m,NSUInteger f){id v=[m[@(f)] firstObject];return [v isKindOfClass:NSData.class]?v:nil;}
NSString *DyyinLAProtoText(NSDictionary *m,NSUInteger f){NSData *d=DyyinLAProtoBytes(m,f);return d?[[NSString alloc]initWithData:d encoding:NSUTF8StringEncoding]?:@"":@"";}
NSString *DyyinLAProtoInteger(NSDictionary *m,NSUInteger f){id v=[m[@(f)] firstObject];return DyyinLAInteger([v isKindOfClass:NSData.class]?DyyinLAProtoText(m,f):v);}
NSString *DyyinLAProtoSignedInteger(NSDictionary *fields, NSUInteger number) {
    id value=[fields[@(number)] firstObject];
    if ([value isKindOfClass:NSData.class]) return DyyinLASignedInteger(DyyinLAProtoText(fields,number));
    NSString *bits=DyyinLAInteger(value);
    if (!bits.length) return @"";
    uint64_t raw=strtoull(bits.UTF8String,NULL,10);

    int64_t score=raw>INT64_MAX ? -1-(int64_t)(UINT64_MAX-raw) : (int64_t)raw;
    return [@(score) stringValue];
}
NSDictionary *DyyinLARoomContributionFrame(NSData *payload, NSString *room, uint64_t *lastClock) {
    return DyyinLARoomContributionFrameForSchema(payload,room,lastClock,NO);
}

static NSDictionary *LARankGroup(NSArray *items,BOOL compact,uint64_t clock,NSMutableDictionary *evidence) {
    if (!items.count || items.count>2000) return nil;
    NSMutableDictionary *rows=[NSMutableDictionary new];
    NSMutableArray *parsedEntries=[NSMutableArray new], *parsedRanks=[NSMutableArray new], *parsedUIDs=[NSMutableArray new], *parsedHidden=[NSMutableArray new];
    NSUInteger withValue=0, large=0, ordinal=0, hiddenCount=0, missing=0, strings=0, integers=0, explicitScores=0, rounded=0;
    for (NSUInteger i=0;i<items.count;i++) {
        NSDictionary *entry=DyyinLAProto(items[i]);
        NSDictionary *user=DyyinLAProtoUser(DyyinLAProtoBytes(entry,1));
        NSString *uid=user[@"uid"];
        id second=[entry[@2] firstObject], third=[entry[@3] firstObject];
        if ([second isKindOfClass:NSData.class]) strings++;
        if ([second isKindOfClass:NSNumber.class]) integers++;
        id hiddenFlag=compact ? third : [entry[@7] firstObject];
        id exactField=[entry[@9] firstObject];
        if (!uid || rows[uid] || [entry[@1] count]!=1 || [entry[@2] count]>1 || [entry[@3] count]>1 ||
            (second && ![second isKindOfClass:compact ? NSData.class : NSNumber.class]) ||
            (third && ![third isKindOfClass:NSNumber.class]) ||
            (hiddenFlag && (![hiddenFlag isKindOfClass:NSNumber.class] || [hiddenFlag unsignedLongLongValue]>1)) ||
            (!compact && ([entry[@7] count]>1 || [entry[@9] count]>1 || (exactField && ![exactField isKindOfClass:NSData.class])))) return nil;
        NSString *rank=compact ? [@(i+1) stringValue] : DyyinLAIdentifier(third);
        if (!rank || rank.length>4 || rank.integerValue>2000) return nil;
        BOOL hidden=[hiddenFlag boolValue];
        NSString *explicit=hidden || compact ? @"" : DyyinLAInteger(DyyinLAProtoText(entry,9));
        NSString *text=compact && !hidden ? DyyinLAProtoText(entry,2) : @"";
        NSString *score=hidden ? @"" : compact ? DyyinLAInteger(text) : DyyinLAInteger(second);
        if (hidden) hiddenCount++;
        else {
            if (explicit.length) explicitScores++;
            if (!second) missing++;
            if (compact && text.length && !score.length && [text rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"万亿千+＋"]].location!=NSNotFound) rounded++;
            if (score.length) { withValue++; if (strtoull(score.UTF8String,NULL,10)>1) large++; if ([score isEqual:rank]) ordinal++; }
        }
        rows[uid]=[@{@"uid":uid,@"rank":rank,@"rawScore":score,@"explicitScore":explicit,@"hidden":@(hidden),
            @"observedAt":@(clock),@"source":@"room_contribution",@"sourceLabel":@"房间贡献",
            @"name":hidden ? @"" : user[@"name"],@"avatarURLs":hidden ? @[] : user[@"avatarURLs"]} mutableCopy];
        [parsedEntries addObject:entry ?: @{}]; [parsedRanks addObject:@(rank.integerValue)];
        [parsedUIDs addObject:uid]; [parsedHidden addObject:@(hidden)];
    }
    BOOL ordered=withValue>=2 && ordinal==withValue;
    NSUInteger accepted=0;
    for (NSMutableDictionary *row in rows.allValues) {
        NSString *score=row[@"rawScore"], *explicit=row[@"explicitScore"];
        if (explicit.length)
            row[@"score"]=strtoull(explicit.UTF8String,NULL,10)>1 || (large && !ordered && [score isEqual:explicit]) ? explicit : @"";
        else row[@"score"]=large && !ordered ? score : @"";
        if ([row[@"score"] length]) accepted++;
        [row removeObjectForKey:@"rawScore"]; [row removeObjectForKey:@"explicitScore"];
    }
    // 分值字段自动探测（2026-12-22 真机证据：f2 已变 0/1 标志、f9 为空，分值字段号变了）：
    // f9 exactly_score / f2 原分值可用时不探测；否则扫每行全部 varint 字段，找满足
    // “前几名有值>1、随名次单调不增、非 uid/时间戳量级、非名次本身”的字段。
    NSNumber *detectedField=nil;
    if (!compact && !accepted && parsedEntries.count>=2) {
        NSMutableArray<NSNumber *> *order=[NSMutableArray new];
        for (NSUInteger i=0;i<parsedEntries.count;i++) [order addObject:@(i)];
        [order sortUsingComparator:^NSComparisonResult(NSNumber *a,NSNumber *b){
            return [parsedRanks[a.unsignedIntegerValue] compare:parsedRanks[b.unsignedIntegerValue]]; }];
        NSMutableSet<NSNumber *> *candidateFields=[NSMutableSet new];
        for (NSDictionary *entry in parsedEntries) for (NSNumber *field in entry) {
            NSInteger f=field.integerValue;
            if (f==1 || f==3 || f==7) continue; // user / rank / hidden
            if ([[entry[field] firstObject] isKindOfClass:NSNumber.class]) [candidateFields addObject:field];
        }
        NSUInteger bestPresent=0; uint64_t bestTop=0;
        for (NSNumber *field in candidateFields) {
            NSUInteger present=0, frontPresent=0, frontChecked=0; uint64_t previous=UINT64_MAX, top=0;
            BOOL monotonic=YES, constant=YES; uint64_t firstValue=0;
            for (NSNumber *index in order) {
                NSUInteger i=index.unsignedIntegerValue;
                if ([parsedHidden[i] boolValue]) continue;
                id raw=[parsedEntries[i][field] firstObject];
                if (![raw isKindOfClass:NSNumber.class]) { if (frontChecked<3) frontChecked++; continue; }
                uint64_t value=[raw unsignedLongLongValue];
                if (value>=1000000000ULL) { monotonic=NO; break; } // uid/时间戳量级排除
                if (frontChecked<3) { frontChecked++; if (value>1) frontPresent++; }
                if (value>previous) { monotonic=NO; break; }
                if (!present) { top=value; firstValue=value; }
                else if (value!=firstValue) constant=NO;
                previous=value; present++;
            }
            if (!monotonic || present<3 || frontPresent<MIN((NSUInteger)3,frontChecked) || top<=1 || constant) continue;
            if (present>bestPresent || (present==bestPresent && top>bestTop)) {
                bestPresent=present; bestTop=top; detectedField=field;
            }
        }
        if (detectedField) {
            for (NSUInteger i=0;i<parsedEntries.count;i++) {
                if ([parsedHidden[i] boolValue]) continue;
                id raw=[parsedEntries[i][detectedField] firstObject];
                if (![raw isKindOfClass:NSNumber.class]) continue;
                NSMutableDictionary *row=rows[parsedUIDs[i]];
                if (row && ![row[@"score"] length]) { row[@"score"]=[raw stringValue]; accepted++; }
            }
            if (!accepted) detectedField=nil;
        }
    }
    if (evidence) {
        if (detectedField) evidence[@"detected_score_field"]=detectedField;
        // 每行字段号→varint 值清单（uid 脱敏：长度+末2位），便于下次直接定版。
        NSMutableArray *fieldRows=[NSMutableArray new];
        for (NSUInteger i=0;i<parsedEntries.count && fieldRows.count<9;i++) {
            NSString *uid=parsedUIDs[i];
            NSMutableString *line=[NSMutableString stringWithFormat:@"rank=%@ uid=len%lu..%@",
                parsedRanks[i],(unsigned long)uid.length,uid.length>=2 ? [uid substringFromIndex:uid.length-2] : uid];
            NSArray<NSNumber *> *fields=[[(NSDictionary *)parsedEntries[i] allKeys] sortedArrayUsingSelector:@selector(compare:)];
            for (NSNumber *field in fields) {
                id raw=[parsedEntries[i][field] firstObject];
                if ([raw isKindOfClass:NSNumber.class]) [line appendFormat:@" f%ld=%@",(long)field.integerValue,raw];
                else if ([raw isKindOfClass:NSData.class]) [line appendFormat:@" f%ld=bytes%lu",(long)field.integerValue,(unsigned long)[raw length]];
            }
            [fieldRows addObject:line];
        }
        evidence[@"rows_fields"]=fieldRows;
    }
    if (evidence) [evidence addEntriesFromDictionary:@{@"rows":@(items.count),@"hidden":@(hiddenCount),@"f2_bytes":@(strings),
        @"f2_varint":@(integers),@"f2_missing":@(missing),@"f9_numeric_strings":@(explicitScores),@"rounded_labels":@(rounded),
        @"zero_one_only":@(withValue && !large),@"ordinal_only":@(ordered),@"usable_numeric_rows":@(accepted)}];
    return rows;
}
NSDictionary *DyyinLARankFrameEvidence(NSData *payload) {
    NSDictionary *fields=DyyinLAProto(payload); if (!fields) return nil;
    NSMutableDictionary *details=[NSMutableDictionary new];
    for (NSNumber *field in @[@2,@3]) {
        NSArray *items=DyyinLAArray(fields[field]); NSMutableDictionary *group=[@{@"rows":@(items.count)} mutableCopy];
        group[@"recognized"]=@(LARankGroup(items,field.integerValue==2,0,group)!=nil);
        details[field.integerValue==2 ? @"ranks_f2" : @"audience_ranks_f3"]=group;
    }
    return details;
}
NSDictionary *DyyinLARoomContributionFrameForSchema(NSData *payload, NSString *room, uint64_t *lastClock, BOOL appSchema) {
    NSDictionary *fields=DyyinLAProto(payload), *common=DyyinLAProto(DyyinLAProtoBytes(fields,1));
    if (!lastClock || ![DyyinLAIdentifier(DyyinLAProtoInteger(common,3)) isEqual:room]) return nil;
    NSString *time=DyyinLAIdentifier(DyyinLAProtoInteger(common,4)); if (!time) return nil;
    uint64_t clock=strtoull(time.UTF8String,NULL,10); if (clock<100000000000ULL) clock*=1000;
    if (clock<*lastClock) return nil;
    NSDictionary *audience=LARankGroup(DyyinLAArray(fields[@3]),NO,clock,nil);
    NSDictionary *compact=appSchema ? LARankGroup(DyyinLAArray(fields[@2]),YES,clock,nil) : nil;
    if (!audience && !compact) return nil;
    NSMutableDictionary *scores=[audience mutableCopy] ?: [NSMutableDictionary new];
    for (NSString *uid in compact) {
        NSDictionary *row=compact[uid], *other=audience[uid];
        if (!other) { if (!audience) scores[uid]=row; continue; }
        if ([other[@"hidden"] boolValue]) continue;
        if ([row[@"hidden"] boolValue]) {
            NSMutableDictionary *masked=[row mutableCopy]; masked[@"rank"]=other[@"rank"]; scores[uid]=masked;
        } else if ([row[@"score"] length]) {
            NSMutableDictionary *merged=[other mutableCopy];
            merged[@"score"]=![other[@"score"] length] || [other[@"score"] isEqual:row[@"score"]] ? row[@"score"] : @"";
            scores[uid]=merged;
        }
    }
    *lastClock=clock; return scores;
}
NSArray *DyyinLAAudienceDisplayRows(NSArray *snapshot, NSDictionary *pushRows) {
    NSMutableDictionary<NSString *,NSMutableDictionary *> *byUID=[NSMutableDictionary new];
    for (NSDictionary *source in DyyinLAArray(snapshot)) {
        NSString *uid=DyyinLAIdentifier(source[@"uid"]); if (!uid) continue;
        if (byUID[uid]) { LAMaskAudienceRow(byUID[uid]); continue; }
        NSMutableDictionary *row=[source mutableCopy]; row[@"uid"]=uid;
        if ([row[@"hidden"] boolValue] || LAHidden(row)) LAMaskAudienceRow(row); byUID[uid]=row;
    }
    for (NSString *uid in pushRows) {
        NSDictionary *update=DyyinLAObject(pushRows[uid]); NSString *score=DyyinLAInteger(update[@"score"]);
        if (!DyyinLAIdentifier(uid)) continue;
        NSMutableDictionary *row=byUID[uid];

        if (!row || [row[@"hidden"] boolValue] || (update[@"uid"] && ![update[@"uid"] isEqual:uid])) continue;
        if ([update[@"hidden"] boolValue] || LAHidden(update)) { LAMaskAudienceRow(row); continue; }
        if (!score.length) continue;
        row[@"contribution"]=score;
        if ((!DyyinLAText(row[@"name"]).length || [row[@"name"] isEqual:@"昵称未公开"]) && [DyyinLAText(update[@"name"]) length]) row[@"name"]=update[@"name"];
        if (![DyyinLAArray(row[@"avatarURLs"]) count] && [DyyinLAArray(update[@"avatarURLs"]) count]) row[@"avatarURLs"]=update[@"avatarURLs"];
        for (NSString *key in @[@"source",@"sourceLabel",@"battle",@"anchor",@"finished"]) if (update[key]) row[key]=update[key];
        if (!DyyinLAInteger(row[@"rank"]).length) row[@"rank"]=DyyinLAInteger(update[@"rank"]);
    }
    return [byUID.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        unsigned long long x=strtoull(DyyinLAInteger(a[@"rank"]).UTF8String,NULL,10), y=strtoull(DyyinLAInteger(b[@"rank"]).UTF8String,NULL,10);
        if (x && y && x!=y) return x<y ? NSOrderedAscending : NSOrderedDescending;
        if (x!=y) return x ? NSOrderedAscending : NSOrderedDescending;
        return [DyyinLAIdentifier(a[@"uid"]) compare:DyyinLAIdentifier(b[@"uid"])];
    }];
}
static void LAWriteVar(NSMutableData *d,uint64_t x){do{uint8_t c=x&127;x>>=7;if(x)c|=128;[d appendBytes:&c length:1];}while(x);}
static void LAWriteBytes(NSMutableData *d,unsigned f,NSData *v){LAWriteVar(d,(f<<3)|2);LAWriteVar(d,v.length);[d appendData:v];}
NSData *DyyinLAFrame(NSString *type,NSNumber *logID,NSData *payload){NSMutableData *d=[NSMutableData new];if(logID){LAWriteVar(d,16);LAWriteVar(d,logID.unsignedLongLongValue);}LAWriteBytes(d,7,[type dataUsingEncoding:NSUTF8StringEncoding]);if(payload)LAWriteBytes(d,8,payload);return d;}
NSData *DyyinLAInflate(NSData *data) {
    if(!data.length || data.length>4*1024*1024)return nil; const uint8_t *p=data.bytes;
    if(data.length<2 || p[0]!=31 || p[1]!=139)return data;
    z_stream z={0};z.next_in=(Bytef *)data.bytes;z.avail_in=(uInt)data.length;if(inflateInit2(&z,31)!=Z_OK)return nil;
    NSMutableData *out=[NSMutableData new];int rc=Z_OK;
    while(rc==Z_OK){uint8_t b[16384];z.next_out=b;z.avail_out=sizeof(b);rc=inflate(&z,Z_NO_FLUSH);[out appendBytes:b length:sizeof(b)-z.avail_out];if(out.length>4*1024*1024){rc=Z_MEM_ERROR;break;}}
    BOOL ok=rc==Z_STREAM_END && !z.avail_in;inflateEnd(&z);return ok?out:nil;
}
static NSString *LAAddMagnitude(NSString *left, NSString *right) {
    NSInteger i=(NSInteger)left.length-1,j=(NSInteger)right.length-1;
    unsigned carry=0; NSMutableString *result=[NSMutableString new];
    while (i>=0 || j>=0 || carry) {
        unsigned a=i>=0 ? [left characterAtIndex:i--]-'0' : 0;
        unsigned b=j>=0 ? [right characterAtIndex:j--]-'0' : 0;
        unsigned digit=a+b+carry;
        [result insertString:[NSString stringWithFormat:@"%u",digit%10] atIndex:0]; carry=digit/10;
    }
    while (result.length>1 && [result hasPrefix:@"0"]) [result deleteCharactersInRange:NSMakeRange(0,1)];
    return result;
}
NSString *DyyinLADecimalSum(NSArray *values) {
    NSString *positive=@"0",*negative=@"0";
    for (id value in values) {
        NSString *digits=DyyinLAInteger(value);
        if (digits.length) { positive=LAAddMagnitude(positive,digits); continue; }
        NSString *signedValue=DyyinLASignedInteger(value);
        if ([signedValue hasPrefix:@"-"]) negative=LAAddMagnitude(negative,[signedValue substringFromIndex:1]);
    }

    NSComparisonResult order=positive.length==negative.length ? [positive compare:negative] :
        positive.length>negative.length ? NSOrderedDescending : NSOrderedAscending;
    NSString *larger=order==NSOrderedAscending ? negative : positive;
    NSString *smaller=order==NSOrderedAscending ? positive : negative;
    NSInteger i=(NSInteger)larger.length-1,j=(NSInteger)smaller.length-1;
    int borrow=0; NSMutableString *result=[NSMutableString new];
    while (i>=0) {
        int digit=[larger characterAtIndex:i--]-'0'-borrow-(j>=0 ? [smaller characterAtIndex:j--]-'0' : 0);
        borrow=digit<0;
        [result insertString:[NSString stringWithFormat:@"%d",digit+borrow*10] atIndex:0];
    }
    while (result.length>1 && [result hasPrefix:@"0"]) [result deleteCharactersInRange:NSMakeRange(0,1)];
    return order==NSOrderedAscending && ![result isEqual:@"0"] ? [@"-" stringByAppendingString:result] : result;
}
NSArray *DyyinLAImageURLs(NSData *image) {
    NSDictionary *fields=DyyinLAProto(image);
    NSMutableArray *urls=[NSMutableArray new];
    for (id data in DyyinLAArray(fields[@1])) {
        if (![data isKindOfClass:NSData.class] || [data length]>4096) continue;
        NSString *url=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (url.length) [urls addObject:url];
        if (urls.count==12) break;
    }
    return DyyinLAUser(@{@"avatar_thumb":@{@"url_list":urls}})[@"avatarURLs"];
}
static NSDictionary *LATeam(NSData *data,NSString *identifier) {
    NSDictionary *team=DyyinLAProto(data);
    NSMutableArray *members=[NSMutableArray new], *scores=[NSMutableArray new];
    NSMutableSet *seen=[NSMutableSet new];
    for (id entry in DyyinLAArray(team[@1])) {
        NSDictionary *member=DyyinLAProto(entry);
        NSString *uid=DyyinLAIdentifier(DyyinLAProtoInteger(member,1));
        if (!uid || [seen containsObject:uid]) continue;
        [seen addObject:uid];
        NSString *score=DyyinLAProtoSignedInteger(member,2);
        if (score.length) [scores addObject:score];
        [members addObject:@{@"uid":uid,@"name":DyyinLAProtoText(member,3),@"contribution":score.length ? score : @"未公开",
            @"avatarURLs":DyyinLAImageURLs(DyyinLAProtoBytes(member,4))}];
        if (members.count==200) break;
    }
    if (!members.count) return nil;
    return @{@"id":identifier ?: @"",@"members":members,@"visibleSum":scores.count ? DyyinLADecimalSum(scores) : @"未取得",@"count":DyyinLAProtoInteger(team,2)};
}
NSDictionary *DyyinLAProtoUser(NSData *bytes) {
    NSDictionary *user=DyyinLAProto(bytes);
    NSString *old=DyyinLAIdentifier(DyyinLAProtoInteger(user,1)), *modern=DyyinLAIdentifier(DyyinLAProtoInteger(user,1028));
    if (old && modern && ![old isEqual:modern]) return nil;
    NSString *uid=modern ?: old; if (!uid) return nil;
    return @{@"uid":uid,@"name":DyyinLAProtoText(user,3),@"avatarURLs":DyyinLAImageURLs(DyyinLAProtoBytes(user,9))};
}

static NSDictionary *LAWebArmy(NSData *bytes, BOOL keyedCopy, BOOL *recognized) {
    NSDictionary *entry=DyyinLAProto(bytes); NSString *owner=DyyinLAIdentifier(DyyinLAProtoInteger(entry,1));
    if (!owner) return nil;
    NSArray *records=DyyinLAArray(entry[@2]);

    BOOL webShape=records.count>1 || (keyedCopy && records.count>0);
    for (id raw in records) {
        NSDictionary *record=DyyinLAProto(raw), *user=DyyinLAProto(DyyinLAProtoBytes(record,1));
        if (user[@1028] || user[@9]) webShape=YES;
    }
    if (!webShape) return nil; *recognized=YES;
    NSMutableArray *rows=[NSMutableArray new], *scores=[NSMutableArray new]; NSMutableDictionary *seen=[NSMutableDictionary new];
    for (id raw in records) {
        NSDictionary *record=DyyinLAProto(raw);
        if ([record[@1] count]!=1) return nil;
        NSDictionary *user=DyyinLAProtoUser(DyyinLAProtoBytes(record,1));
        NSString *uid=user[@"uid"], *score=record[@2] ? DyyinLAProtoSignedInteger(record,2) : @"0";
        if (!uid || !score.length) return nil;
        if (seen[uid]) { if (![seen[uid] isEqual:score]) return nil; continue; } seen[uid]=score;
        NSMutableDictionary *row=[user mutableCopy]; row[@"contribution"]=score; row[@"source"]=@"pk_contribution";
        [rows addObject:row]; [scores addObject:score]; if (rows.count>=200) break;
    }
    return rows.count ? @{@"id":owner,@"members":rows,@"visibleSum":DyyinLADecimalSum(scores),@"schema":@"web_armies",@"source":@"pk_contribution"} : nil;
}
static NSArray *LAWebArmies(NSDictionary *fields) {
    NSMutableArray *teams=[NSMutableArray new]; NSMutableDictionary *byOwner=[NSMutableDictionary new]; BOOL recognized=NO,invalid=NO;
    for (NSNumber *number in @[@2,@3]) for (id raw in DyyinLAArray(fields[number])) {
        BOOL webShape=NO; NSDictionary *team=LAWebArmy(raw,number.unsignedIntValue==3,&webShape); recognized |= webShape;
        if (!team) { invalid |= webShape; continue; }
        NSString *uid=team[@"id"]; NSDictionary *previous=byOwner[uid];
        if (previous) {
            NSMutableDictionary *scores=[NSMutableDictionary new];
            for (NSDictionary *member in previous[@"members"]) scores[member[@"uid"]]=member[@"contribution"];
            for (NSDictionary *member in team[@"members"]) if (scores[member[@"uid"]] && ![scores[member[@"uid"]] isEqual:member[@"contribution"]]) invalid=YES;
            continue;
        }
        byOwner[uid]=team; if (teams.count<16) [teams addObject:team];
    }

    return recognized ? (invalid ? @[] : teams) : nil;
}
NSArray *DyyinLATeams(NSData *payload) {
    NSDictionary *fields=DyyinLAProto(payload);
    NSArray *web=LAWebArmies(fields); if (web) return web;
    NSMutableArray *teams=[NSMutableArray new];
    for (id bytes in DyyinLAArray(fields[@2])) {
        NSDictionary *entry=DyyinLAProto(bytes); NSString *key=DyyinLAIdentifier(DyyinLAProtoInteger(entry,1));
        NSDictionary *team=key ? LATeam(DyyinLAProtoBytes(entry,2),key) : nil;
        if (team) [teams addObject:team];
        if (teams.count==8) return teams;
    }

    NSUInteger keyedCount=teams.count;
    NSMutableIndexSet *matched=[NSMutableIndexSet indexSet];
    for (id bytes in DyyinLAArray(fields[@3])) {
        NSDictionary *list=LATeam(bytes,nil); if (!list) continue;
        NSArray *members=list[@"members"]; NSSet *ids=[NSSet setWithArray:[members valueForKey:@"uid"]];
        NSUInteger match=NSNotFound,hits=0;
        for (NSUInteger i=0;i<keyedCount;i++) {
            NSArray *keyedMembers=teams[i][@"members"];
            if (members.count==keyedMembers.count && [ids isEqualToSet:[NSSet setWithArray:[keyedMembers valueForKey:@"uid"]]]) { hits++; match=i; }
        }
        if (hits==1 && ![matched containsIndex:match]) {
            NSDictionary *keyed=teams[match]; NSMutableDictionary *byUID=[NSMutableDictionary new];
            for (NSDictionary *member in members) byUID[member[@"uid"]]=member;
            NSMutableArray *merged=[NSMutableArray new], *scores=[NSMutableArray new]; BOOL agrees=YES;
            for (NSDictionary *entry in keyed[@"members"]) {
                NSDictionary *other=byUID[entry[@"uid"]]; NSMutableDictionary *member=[entry mutableCopy];
                NSString *a=DyyinLASignedInteger(entry[@"contribution"]), *b=DyyinLASignedInteger(other[@"contribution"]);
                if (a.length && b.length && ![a isEqual:b]) { agrees=NO; break; }
                if (!a.length && b.length) member[@"contribution"]=b;
                if (![member[@"avatarURLs"] count]) member[@"avatarURLs"]=other[@"avatarURLs"];
                if (![member[@"name"] length]) member[@"name"]=other[@"name"];
                if (a.length || b.length) [scores addObject:a.length ? a : b]; [merged addObject:member];
            }
            if (agrees) {
                NSMutableDictionary *team=[keyed mutableCopy]; team[@"members"]=merged;
                team[@"visibleSum"]=scores.count ? DyyinLADecimalSum(scores) : @"未取得";
                teams[match]=team; [matched addIndex:match]; continue;
            }
        }
        if (teams.count<8) [teams addObject:list];
    }
    return teams;
}
