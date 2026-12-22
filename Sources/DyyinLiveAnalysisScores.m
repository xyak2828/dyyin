// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveAnalysisScores.h"
#import "DyyinLiveAnalysisModel.h"
#import <math.h>
#import <pthread.h>
#import <errno.h>
#import <stdlib.h>

NSString *DyyinLAGroupedNumber(NSString *digits) {
    if (![digits isKindOfClass:NSString.class]) return digits;
    NSUInteger start=[digits hasPrefix:@"-"] ? 1 : 0;
    if (digits.length<=start) return digits;
    for (NSUInteger i=start;i<digits.length;i++) if ([digits characterAtIndex:i]<'0' || [digits characterAtIndex:i]>'9') return digits;
    NSMutableString *text=[digits mutableCopy];
    for (NSInteger i=(NSInteger)text.length-3;i>(NSInteger)start;i-=3) [text insertString:@"," atIndex:i];
    return text;
}
static uint64_t LAUnsigned(NSString *s) { return strtoull(s.UTF8String, NULL, 10); }
static NSDictionary *LAReading(NSString *kind, NSString *value, NSString *label, NSString *prefix) {
    return @{@"kind":kind, @"value":value, @"label":label, @"text":[prefix stringByAppendingString:DyyinLAGroupedNumber(value)]};
}
static NSRegularExpression *pattern;
static pthread_once_t LALabelOnce=PTHREAD_ONCE_INIT;
static void LAInitLabelPattern(void) { pattern=[NSRegularExpression regularExpressionWithPattern:@"^(≥)?([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:[.]([0-9]+))?([万亿]?)([+＋]|以上)?$" options:0 error:NULL]; }

static NSDictionary *LAPublicLabel(NSString *raw) {
    NSString *s=[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!s.length || s.length>48) return nil;
    pthread_once(&LALabelOnce,LAInitLabelPattern);
    NSTextCheckingResult *match=[pattern firstMatchInString:s options:0 range:NSMakeRange(0,s.length)];
    if (!match) return nil;
    NSString *(^part)(NSUInteger)=^NSString *(NSUInteger i) { NSRange r=[match rangeAtIndex:i]; return r.location==NSNotFound ? @"" : [s substringWithRange:r]; };
    NSUInteger unit=[part(4) isEqual:@"万"] ? 4 : [part(4) isEqual:@"亿"] ? 8 : 0;
    NSString *fraction=part(3); if (fraction.length>unit) return nil;
    NSUInteger places=unit-fraction.length;
    NSString *zeros=[@"00000000" substringToIndex:places];
    NSString *digits=[NSString stringWithFormat:@"%@%@%@",[part(2) stringByReplacingOccurrencesOfString:@"," withString:@""],fraction,zeros];
    if (!DyyinLAInteger(digits).length) return nil;
    NSString *v=[@(LAUnsigned(digits)) stringValue];
    if (part(1).length || part(5).length) return LAReading(@"floor",v,@"人气 · 下限",@"≥");
    if (!places) return LAReading(@"exact",v,@"人气",@"");
    NSMutableDictionary *r=[LAReading(@"rounded",v,@"人气 · 约数",@"≈") mutableCopy];
    r[@"step"]=@([[@"1" stringByAppendingString:zeros] integerValue]); return r;
}
NSDictionary *DyyinLAPopularityReading(NSDictionary *rank) {
    NSString *source=DyyinLAText(rank[@"dyyin_source"]); if (!source.length) source=DyyinLAText(rank[@"source"]);
    if (source.length && ![@[@"popularity",@"popularity_rank",@"hour_detail",@"hot"] containsObject:source]) return nil;
    if ([DyyinLAText(rank[@"is_hidden"]) boolValue]) return nil;
    NSDictionary *scoreString=LAPublicLabel(DyyinLAText(rank[@"score_str"]));
    NSDictionary *public=scoreString ?: LAPublicLabel(DyyinLAText(rank[@"gap_description"]));

    NSDictionary *label=LAPublicLabel(DyyinLAText(rank[@"score_desc"]));
    if (!public || ([public[@"kind"] isEqual:@"floor"] && label &&
        ![label[@"kind"] isEqual:@"floor"] && LAUnsigned(label[@"value"])>=LAUnsigned(public[@"value"]))) public=label ?: public;
    BOOL hot=[source isEqual:@"hot"];
    for (NSString *key in (hot ? @[@"score"] : @[@"exactly_score",@"score"])) {
        NSString *digits=DyyinLAInteger(rank[key]); if (!digits.length) continue;
        uint64_t num=LAUnsigned(digits);
        if (!hot && [key isEqual:@"score"] && num<=1) continue;
        if (public && !hot) {
            uint64_t ref=LAUnsigned(public[@"value"]);
            if ([public[@"kind"] isEqual:@"floor"] && num<ref) continue;
            if ([public[@"kind"] isEqual:@"rounded"] && (num>ref ? num-ref : ref-num)>[public[@"step"] unsignedIntegerValue]/2) continue;
        }
        return LAReading(@"exact",[@(num) stringValue],@"人气",@"");
    }
    return public;
}

static NSString *LAInWan(NSString *digits, BOOL lowerPrecision, BOOL roundUp) {
    if (!DyyinLAInteger(digits).length || digits.length<5) return DyyinLAGroupedNumber(digits);
    uint64_t n=LAUnsigned(digits), hundredths=n/100;
    if (roundUp ? n%100!=0 : (lowerPrecision && n%100>=50)) hundredths++;
    NSString *decimal=[NSString stringWithFormat:@"%02u",(unsigned)(hundredths%100)];
    while ([decimal hasSuffix:@"0"]) decimal=[decimal substringToIndex:decimal.length-1];
    return [NSString stringWithFormat:@"%llu%@%@万",(unsigned long long)(hundredths/100),decimal.length ? @"." : @"",decimal];
}
NSString *DyyinLAPopularityDisplay(NSDictionary *reading) {
    NSString *kind=reading[@"kind"], *value=reading[@"value"];
    if ([kind isEqual:@"range"]) return [NSString stringWithFormat:@"%@–%@",LAInWan(reading[@"lowerBound"],NO,NO),LAInWan(reading[@"upperBound"],NO,YES)];
    if (!value.length) return nil;
    if ([kind isEqual:@"floor"]) return [LAInWan(value,NO,NO) stringByAppendingString:@"+"];

    if ([kind isEqual:@"exact"]) {
        if (!DyyinLAInteger(value).length) return nil;
        uint64_t n=LAUnsigned(value);
        if (n<10000) return DyyinLAGroupedNumber([@(n) stringValue]);
        uint64_t hundredths=n/100+(n%100>=50);
        return [NSString stringWithFormat:@"%llu.%02u万",(unsigned long long)(hundredths/100),(unsigned)(hundredths%100)];
    }
    BOOL rounded=[kind isEqual:@"rounded"];
    return [(rounded ? @"≈" : @"") stringByAppendingString:LAInWan(value,YES,NO)];
}

static NSDictionary *LAPriorUIDOrder(NSArray *uids) {
    NSMutableDictionary *previous=[NSMutableDictionary new];
    for (id value in DyyinLAArray(uids)) {
        NSString *uid=DyyinLAIdentifier(value); if (uid && !previous[uid]) previous[uid]=@(previous.count);
    }
    return previous;
}
static NSComparisonResult LACompareUIDOrder(NSString *a,NSString *b,NSDictionary *previous) {
    NSNumber *pa=previous[a],*pb=previous[b];
    if (pa && pb && ![pa isEqual:pb]) return [pa compare:pb];
    if (pa && !pb) return NSOrderedAscending;
    if (pb && !pa) return NSOrderedDescending;
    uint64_t ua=LAUnsigned(a),ub=LAUnsigned(b);
    return ua<ub ? NSOrderedAscending : ua>ub ? NSOrderedDescending : [a compare:b];
}
NSArray<NSDictionary *> *DyyinLAPKRankedSeats(NSArray *seats, NSArray<NSString *> *previousUIDs) {
    NSDictionary *previous=LAPriorUIDOrder(previousUIDs);
    NSMutableArray *rows=[NSMutableArray new]; NSMutableSet *seen=[NSMutableSet new];
    for (id item in DyyinLAArray(seats)) {
        NSDictionary *source=DyyinLAObject(item); NSString *uid=DyyinLAIdentifier(source[@"uid"]);
        if (!uid || [seen containsObject:uid]) continue;
        NSMutableDictionary *row=[source mutableCopy]; row[@"uid"]=uid;
        [seen addObject:uid]; [rows addObject:row];
    }
    [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSString *sa=DyyinLASignedInteger(a[@"score"]),*sb=DyyinLASignedInteger(b[@"score"]);
        if (sa.length && !sb.length) return NSOrderedAscending;
        if (sb.length && !sa.length) return NSOrderedDescending;
        if (sa.length && sb.length) {
            int64_t va=strtoll(sa.UTF8String,NULL,10),vb=strtoll(sb.UTF8String,NULL,10);
            if (va!=vb) return va>vb ? NSOrderedAscending : NSOrderedDescending;
        }
        return LACompareUIDOrder(a[@"uid"],b[@"uid"],previous);
    }];
    NSMutableArray *ranked=[NSMutableArray new];
    for (NSUInteger i=0;i<rows.count;i++) {
        NSMutableDictionary *row=[rows[i] mutableCopy];
        row[@"displayRank"]=DyyinLASignedInteger(row[@"score"]).length ? [@(i+1) stringValue] : @"";
        [ranked addObject:row];
    }
    return ranked;
}
NSArray<NSDictionary *> *DyyinLAPKStableTeams(NSArray *teams, NSArray<NSString *> *previousUIDs) {
    NSDictionary *previous=LAPriorUIDOrder(previousUIDs);
    NSMutableArray *rows=[NSMutableArray new], *unbound=[NSMutableArray new]; NSMutableSet *seen=[NSMutableSet new];
    for (id item in DyyinLAArray(teams)) {
        NSDictionary *source=DyyinLAObject(item); NSString *uid=DyyinLAIdentifier(source[@"id"]);
        if (!source.count) continue;
        if (!uid) { NSMutableDictionary *row=[source mutableCopy]; row[@"id"]=@""; [unbound addObject:row]; continue; }
        if ([seen containsObject:uid]) continue;
        NSMutableDictionary *row=[source mutableCopy]; row[@"id"]=uid;
        [seen addObject:uid]; [rows addObject:row];
    }
    [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        return LACompareUIDOrder(a[@"id"],b[@"id"],previous);
    }];

    [rows addObjectsFromArray:unbound]; return rows;
}

static NSString *LAGapDisplay(uint64_t value) {
    if (value<1000) return [@(value) stringValue];
    if (value<9950) {
        uint64_t tenths=value/100+(value%100>=50);
        return [NSString stringWithFormat:@"%llu.%u千",(unsigned long long)(tenths/10),(unsigned)(tenths%10)];
    }
    uint64_t divisor=value>=100000000 ? 1000000 : 100;
    uint64_t hundredths=value/divisor+(value%divisor>=divisor/2);
    return [NSString stringWithFormat:@"%llu.%02u%@",(unsigned long long)(hundredths/100),(unsigned)(hundredths%100),value>=100000000 ? @"亿" : @"万"];
}
NSDictionary *DyyinLAPKGap(NSArray *seats, NSArray *teamScores) {
    NSArray *pair=nil; NSString *label=@"相差", *scope=@"两位主播";
    if (DyyinLAArray(teamScores).count) {

        if (teamScores.count!=2) return nil;
        NSString *a=DyyinLAIdentifier(teamScores[0][@"side"]), *b=DyyinLAIdentifier(teamScores[1][@"side"]);
        if (!a || !b || [a isEqual:b]) return nil;
        pair=teamScores; scope=@"两队总分";
    } else {
        NSArray *ranked=DyyinLAPKRankedSeats(seats,nil);
        if (ranked.count<2) return nil;
        for (NSDictionary *seat in ranked) if (!DyyinLASignedInteger(seat[@"score"]).length) return nil;
        pair=[ranked subarrayWithRange:NSMakeRange(0,2)];
        if (ranked.count>2) { label=@"前二相差"; scope=@"前两名主播"; }
    }
    NSString *left=DyyinLASignedInteger(pair[0][@"score"]), *right=DyyinLASignedInteger(pair[1][@"score"]);
    if (!left.length || !right.length) return nil;
    int64_t a=strtoll(left.UTF8String,NULL,10), b=strtoll(right.UTF8String,NULL,10);

    uint64_t difference=a>=b ? (uint64_t)a-(uint64_t)b : (uint64_t)b-(uint64_t)a;
    return @{@"value":[@(difference) stringValue], @"scope":scope,
             @"text":[NSString stringWithFormat:@"%@ %@",label,LAGapDisplay(difference)],
             @"accessibility":[NSString stringWithFormat:@"%@相差 %@ 分",scope,DyyinLAGroupedNumber([@(difference) stringValue])]};
}

NSDictionary *DyyinLAPKBarScores(NSString *battle, NSString *anchor, NSArray *seats, NSArray *teamScores) {
    battle=DyyinLAIdentifier(battle); anchor=DyyinLAIdentifier(anchor);
    if (!battle || !anchor || DyyinLAArray(seats).count<2 || seats.count>16) return nil;
    if (teamScores && ![teamScores isKindOfClass:NSArray.class]) return nil;
    BOOL teams=teamScores.count!=0;
    if (teams ? teamScores.count!=2 : seats.count!=2) return nil;
    NSMutableDictionary<NSString *,NSString *> *scores=[NSMutableDictionary new];
    for (id raw in teamScores) {
        NSDictionary *row=DyyinLAObject(raw);
        NSString *side=DyyinLAIdentifier(row[@"side"]), *score=DyyinLASignedInteger(row[@"score"]);
        if (!side || !score.length || scores[side]) return nil;
        scores[side]=score;
    }
    NSMutableSet *uids=[NSMutableSet new], *sides=[NSMutableSet new];
    NSString *mine=nil;
    for (id raw in seats) {
        NSDictionary *row=DyyinLAObject(raw);
        NSString *uid=DyyinLAIdentifier(row[@"uid"]), *side=DyyinLAIdentifier(row[@"side"]);
        if (!uid || [uids containsObject:uid] || [row[@"final"] boolValue]) return nil;
        [uids addObject:uid];
        if (teams) {
            if (!side || !scores[side]) return nil;
            if (DyyinLAText(row[@"teamScore"]).length && ![scores[side] isEqual:DyyinLASignedInteger(row[@"teamScore"])]) return nil;
        } else {

            if (DyyinLAText(row[@"side"]).length || DyyinLAText(row[@"teamScore"]).length) return nil;
            side=uid;
            NSString *score=DyyinLASignedInteger(row[@"score"]);
            if (!score.length) return nil;
            scores[side]=score;
        }
        [sides addObject:side];
        if ([anchor isEqual:uid]) mine=side;
    }
    if (!mine || sides.count!=2) return nil;
    [sides removeObject:mine]; NSString *other=sides.anyObject;
    NSString *gap=DyyinLAPKGap(seats,teamScores)[@"value"];
    if (!gap.length) return nil;
    return @{@"binding":@[battle,teams ? @"team" : @"solo",mine,other],@"left":scores[mine],@"right":scores[other],@"gap":gap};
}

NSArray *DyyinLAPKTeamsIncludingSeats(NSArray *teams, NSArray *seats) {
    NSMutableArray *result=[DyyinLAArray(teams) mutableCopy]; NSMutableSet *known=[NSMutableSet new];
    for (NSDictionary *team in result) { NSString *uid=DyyinLAIdentifier(team[@"id"]); if (uid) [known addObject:uid]; }
    for (NSDictionary *seat in DyyinLAPKRankedSeats(seats,nil)) {
        NSString *uid=seat[@"uid"]; if ([known containsObject:uid]) continue;
        [known addObject:uid]; [result addObject:@{@"id":uid,@"members":@[]}];
    }
    return result;
}
