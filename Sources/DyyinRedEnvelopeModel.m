// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRedEnvelopeModel.h"
#import "DyyinRedEnvelopePolicy.h"
#include <math.h>
id DyyinREModelValue(id object, NSString *key) {
    if (!object || object==NSNull.null || !key.length) return nil;
    @try {

        id value=[object valueForKey:key]; return value==NSNull.null ? nil : value;
    } @catch (__unused NSException *error) { return nil; }
}
NSNumber *DyyinREModelFlag(id object, NSString *key) {
    id value=DyyinREModelValue(object,key);
    return [value isKindOfClass:NSNumber.class] ? value : nil;
}
static NSString *DyyinREModelIdentifier(id value) {
    NSString *s=[value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
    return DyyinREValidID(s.UTF8String) ? s : nil;
}
NSString *DyyinREModelID(id model) {
    NSString *text=DyyinREModelIdentifier(DyyinREModelValue(model,@"boxIdStr"));
    NSString *number=DyyinREModelIdentifier(DyyinREModelValue(model,@"boxId"));
    if (text && number && ![text isEqualToString:number]) return nil;
    return text ?: number;
}
NSArray *DyyinREListModels(id response) {
    @try {
        id values=[response isKindOfClass:NSArray.class] ? response : DyyinREModelValue(response,@"dataArray");
        if (![values isKindOfClass:NSArray.class] || [values count]>DyyinRE_CAPACITY) return nil;
        NSMutableArray *models=[NSMutableArray array];
        for (id model in values) if (DyyinREModelID(model)) [models addObject:model];
        if ([values count] && !models.count) return nil;
        return [NSArray arrayWithArray:models];
    } @catch (__unused NSException *error) { return nil; }
}
static BOOL DyyinRETimeInteger(id value, long long *result) {
    @try {
        if (![value isKindOfClass:NSNumber.class] || [value isKindOfClass:[@(YES) class]] ||
            strcmp([value objCType],@encode(BOOL))==0) return NO;
        double number=[value doubleValue];

        if (!isfinite(number) || number<0 || number>9007199254740991.0 || trunc(number)!=number) return NO;
        *result=[value longLongValue];
        if (*result<0 || (double)*result!=number) return NO;

        if ([value isKindOfClass:NSDecimalNumber.class]) {
            NSDecimal exact=[value decimalValue];
            NSDecimal integer=[[NSDecimalNumber decimalNumberWithString:
                [NSString stringWithFormat:@"%lld",*result]] decimalValue];
            if (NSDecimalCompare(&exact,&integer)!=NSOrderedSame) return NO;
        }
        return YES;
    } @catch (__unused NSException *error) { return NO; }
}
double DyyinREListRemaining(id model, NSNumber *serverNowMilliseconds) {
    long long sent=0, delay=0, now=0;
    id clock=serverNowMilliseconds ?: DyyinREModelValue(model,@"serverTimeStamp");
    if (!DyyinRETimeInteger(DyyinREModelValue(model,@"sendTime"),&sent) || sent==0 ||
        !DyyinRETimeInteger(DyyinREModelValue(model,@"delayTime"),&delay) || delay==0 ||
        !DyyinRETimeInteger(clock,&now) || now==0) return NAN;

    if (sent-now>60000) return NAN;
    long long remaining=delay-(now-sent)/1000;
    if (remaining>86400) return NAN;
    return remaining>0 ? (double)remaining : 0;
}
NSDictionary *DyyinREMergeModels(NSArray *models) {
    NSMutableDictionary *result=[NSMutableDictionary dictionary];
    if (![models isKindOfClass:NSArray.class] || models.count>DyyinRE_CAPACITY*2+4) return result;
    NSMutableArray *order=[NSMutableArray array];
    for (id model in models) {
        NSString *box=DyyinREModelID(model); if (!box) continue;
        [order removeObject:box]; [order addObject:box];
        [result setObject:model forKey:box];
        if (order.count>DyyinRE_CAPACITY) { [result removeObjectForKey:order.firstObject]; [order removeObjectAtIndex:0]; }
    }
    return result;
}

static NSString *DyyinREModelString(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return @"";
}
static NSString *DyyinREModelText(id value) {
    if ([value isKindOfClass:NSAttributedString.class]) value=[value string];
    return [[DyyinREModelString(value) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
static void DyyinRECollectConditionText(id value, NSMutableArray *texts, NSUInteger depth, NSUInteger *budget) {
    if (!value || !*budget || depth>7) return; --*budget;
    if ([value isKindOfClass:NSDictionary.class]) {
        if ([value count]>*budget) return;
        for (id key in value) {
            if (![key isKindOfClass:NSString.class]) continue;
            id item=[value objectForKey:key];
            if ([item isKindOfClass:NSArray.class] || [item isKindOfClass:NSDictionary.class]) {
                DyyinRECollectConditionText(item,texts,depth+1,budget); continue;
            }
            NSString *field=[[[key lowercaseString] stringByReplacingOccurrencesOfString:@"_" withString:@""] stringByReplacingOccurrencesOfString:@"-" withString:@""];
            if (![field containsString:@"condition"] && ![field containsString:@"require"] &&
                ![@[@"text",@"desc",@"description",@"tips",@"label",@"title",@"content",@"subtitle",@"beforeunpackdesc",@"accessibilitylabel",@"arialabel",@"alt"] containsObject:field]) continue;
            NSString *text=DyyinREModelText(item);
            if (text.length<=512 && DyyinRELooksLikeCondition(text.UTF8String) && ![texts containsObject:text]) [texts addObject:text];
        }
    } else if ([value isKindOfClass:NSArray.class] && [value count]<=64) {
        for (id child in value) DyyinRECollectConditionText(child,texts,depth+1,budget);
    }
}
NSString *DyyinREModelConditionText(id model) {
    NSMutableArray *texts=[NSMutableArray array];
    for (id object in @[model ?: NSNull.null, DyyinREModelValue(model,@"info") ?: NSNull.null,
                        DyyinREModelValue(model,@"meta") ?: NSNull.null]) {

        for (NSString *key in @[@"title",@"text",@"titleDesc",@"beforeUnpackDesc"]) {
            NSString *text=DyyinREModelText(DyyinREModelValue(object,key));
            if (DyyinRELooksLikeCondition(text.UTF8String) && ![texts containsObject:text]) [texts addObject:text];
        }
    }
    id descriptions=DyyinREModelValue(model,@"descriptionListArray");
    if ([descriptions isKindOfClass:NSArray.class] && [descriptions count]<=64) for (id item in descriptions) {
        NSString *text=DyyinREModelText([item isKindOfClass:NSString.class] ? item : DyyinREModelValue(item,@"text"));
        if (DyyinRELooksLikeCondition(text.UTF8String) && ![texts containsObject:text]) [texts addObject:text];
    }
    id extra=DyyinREModelValue(model,@"bizExtra");
    if ([extra isKindOfClass:NSString.class] && [extra length]<=65536) {
        extra=[NSJSONSerialization JSONObjectWithData:[extra dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    }
    NSUInteger budget=512; DyyinRECollectConditionText(extra,texts,0,&budget);

    if ([model isKindOfClass:NSDictionary.class]) {
        budget=512; DyyinRECollectConditionText(model,texts,0,&budget);
    }
    if (texts.count) {
        BOOL pricesOnly=YES;
        for (NSString *text in texts) if (!DyyinREOnePrice(text.UTF8String)) { pricesOnly=NO; break; }
        if (pricesOnly) return @"需1钻";
    }
    return texts.count ? [texts componentsJoinedByString:@"；"] : nil;
}
DyyinREProof DyyinREModelProof(id model) {
    DyyinREProof p={0}; id info=DyyinREModelValue(model,@"info");
    for (NSString *key in @[@"isSurpriseGift",@"isCaijingVoucher"]) {
        NSNumber *flag=DyyinREModelFlag(info,key); BOOL known=flag!=nil, special=flag.boolValue;
        if (!known && !p.veto) p.veto=DyyinREReasonUnknown;
        if (special) p.veto=DyyinREReasonNonOrdinary;
    }
    if (DyyinREModelValue(info,@"giftGuide") || DyyinREModelString(DyyinREModelValue(info,@"giftName")).length ||
        DyyinREModelString(DyyinREModelValue(info,@"voucherName")).length) p.veto=DyyinREReasonNonOrdinary;

    NSNumber *condition=DyyinREModelFlag(model,@"rushCondition");
    p=DyyinREMergeProof(p,DyyinREReadText(DyyinREModelText(DyyinREModelValue(model,@"title")).UTF8String,false));
    p=DyyinREMergeProof(p,DyyinREReadText(DyyinREModelText(DyyinREModelValue(info,@"text")).UTF8String,false));
    id meta=DyyinREModelValue(model,@"meta");
    for (NSString *key in @[@"titleDesc",@"beforeUnpackDesc"])
        p=DyyinREMergeProof(p,DyyinREReadText(DyyinREModelText(DyyinREModelValue(meta,key)).UTF8String,false));
    p=DyyinREMergeProof(p,DyyinREReadText(DyyinREModelConditionText(model).UTF8String,true));
    id descriptions=DyyinREModelValue(model,@"descriptionListArray");
    if (![descriptions isKindOfClass:NSArray.class] || [descriptions count]>64) {
        if (!p.veto) p.veto=DyyinREReasonUnknown; return p;
    }
    for (id d in descriptions) {
        NSString *text=DyyinREModelText([d isKindOfClass:NSString.class] ? d : DyyinREModelValue(d,@"text"));
        if (!text.length) { if (!p.veto) p.veto=DyyinREReasonUnknown; continue; }
        p=DyyinREMergeProof(p,DyyinREReadText(text.UTF8String,true));
    }
    if ((!condition || condition.doubleValue!=0) && !p.veto) {
        p.veto=DyyinREReasonUnknown;
        p.opaqueRequirement=condition && condition.doubleValue>0;
    }
    if (condition && condition.doubleValue==0 && p.veto==DyyinREReasonNone)
        p.unconditionalExplicit=true;
    return p;
}

static NSDictionary *DyyinREReadConsumedFee(id result, NSString *box) {
    NSNumber *hasBonus=DyyinREModelFlag(result,@"hasBonus");
    id bonus=DyyinREModelValue(result,@"bonus");
    NSString *bonusBox=DyyinREModelIdentifier(DyyinREModelValue(bonus,@"boxIdStr"));
    NSNumber *hasGift=DyyinREModelFlag(bonus,@"hasConsumedGift");
    id gift=DyyinREModelValue(bonus,@"consumedGift");
    NSNumber *diamondCount=DyyinREModelFlag(gift,@"diamondCount");
    NSNumber *count=DyyinREModelFlag(gift,@"count");
    NSNumber *giftID=DyyinREModelFlag(gift,@"id_p");
    NSString *name=DyyinREModelString(DyyinREModelValue(gift,@"name"));

    if (!hasBonus.boolValue || ![bonusBox isEqual:box] || !hasGift.boolValue ||
        !diamondCount || diamondCount.longLongValue!=1 || !count || count.longLongValue!=1 ||
        !giftID || giftID.longLongValue<=0 || !name.length || name.length>128) return nil;
    return @{@"consumedDiamondCount":@1,@"consumedGiftCount":@1,
             @"consumedGiftId":giftID,@"consumedGiftName":name};
}
NSDictionary *DyyinREReadResult(id result) {
    NSString *box=DyyinREModelID(result);
    NSNumber *success=DyyinREModelFlag(result,@"succeed");
    if (!box || !success) return nil;
    NSMutableDictionary *receipt=[NSMutableDictionary dictionaryWithDictionary:@{@"box":box,@"succeed":@(success.boolValue)}];
    NSDictionary *cost=DyyinREReadConsumedFee(result,box);
    if (cost) [receipt addEntriesFromDictionary:cost];
    for (NSString *key in @[@"diamondCount",@"giftId",@"cashCount"]) {
        NSNumber *value=DyyinREModelFlag(result,key);
        if (success.boolValue && value.longLongValue>0) [receipt setObject:value forKey:key];
    }
    for (NSString *key in @[@"giftName",@"text"]) {
        NSString *value=DyyinREModelString(DyyinREModelValue(result,key));
        if (value.length && value.length<=512) [receipt setObject:value forKey:key];
    }
    return receipt;
}

static NSInteger DyyinRERecordRank(NSString *status) {
    NSArray *states=@[@"waiting",@"skipped",@"condition",@"submitted",@"pageWaiting",@"ended",@"missed",@"result",@"won"];
    NSUInteger index=[states indexOfObject:status ?: @""]; return index==NSNotFound ? -1 : (NSInteger)index;
}
NSDictionary *DyyinREMergeRecord(NSDictionary *previous, NSDictionary *candidate, NSTimeInterval now) {
    if (![candidate isKindOfClass:NSDictionary.class] || !isfinite(now) || now<=0) return nil;
    for (NSString *key in @[@"account",@"room",@"box"]) {
        id value=[candidate objectForKey:key];
        if (![value isKindOfClass:NSString.class] || !DyyinREValidID([value UTF8String])) return nil;
        if (previous && ![[previous objectForKey:key] isEqual:value]) return nil;
    }
    NSInteger rank=DyyinRERecordRank([candidate objectForKey:@"status"]);
    if (rank<0) return nil;
    NSMutableDictionary *next=previous ? [previous mutableCopy] : [NSMutableDictionary dictionary];
    BOOL advance=rank>=DyyinRERecordRank([previous objectForKey:@"status"]);
    for (NSString *key in @[@"account",@"room",@"box",@"title",@"roomTitle",@"condition",@"status",@"statusText",@"text",@"giftName"]) {
        if (!advance && [@[@"status",@"statusText",@"text",@"giftName"] containsObject:key]) continue;
        id value=[candidate objectForKey:key];
        if ([value isKindOfClass:NSString.class] && [value length] && [value length]<=1024) [next setObject:value forKey:key];
    }
    if (advance) for (NSString *key in @[@"succeed",@"diamondCount",@"giftId",@"cashCount",@"reason"]) {
        id value=[candidate objectForKey:key];
        if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) [next setObject:value forKey:key];
    }
    NSNumber *spent=[candidate objectForKey:@"consumedDiamondCount"];
    NSNumber *giftCount=[candidate objectForKey:@"consumedGiftCount"];
    NSNumber *consumedGiftID=[candidate objectForKey:@"consumedGiftId"];
    NSString *consumedGiftName=[candidate objectForKey:@"consumedGiftName"];
    if ([spent isKindOfClass:NSNumber.class] && spent.longLongValue==1 &&
        [giftCount isKindOfClass:NSNumber.class] && giftCount.longLongValue==1 &&
        [consumedGiftID isKindOfClass:NSNumber.class] && consumedGiftID.longLongValue>0 &&
        [consumedGiftName isKindOfClass:NSString.class] && consumedGiftName.length>0 && consumedGiftName.length<=128) {
        [next setObject:@1 forKey:@"consumedDiamondCount"];
        [next setObject:@1 forKey:@"consumedGiftCount"];
        [next setObject:consumedGiftID forKey:@"consumedGiftId"];
        [next setObject:consumedGiftName forKey:@"consumedGiftName"];
    }
    if (previous && [next isEqualToDictionary:previous]) return previous;
    if (![next objectForKey:@"created"]) {
        NSNumber *created=[candidate objectForKey:@"created"];
        [next setObject:([created isKindOfClass:NSNumber.class] && isfinite(created.doubleValue) && created.doubleValue>0 && created.doubleValue<=now ? created : @(now)) forKey:@"created"];
    }
    [next setObject:@(now) forKey:@"updated"]; return next;
}
NSArray *DyyinRERecentRecords(id records, NSTimeInterval now) {
    if (![records isKindOfClass:NSArray.class] || [records count]>1000 || !isfinite(now)) return @[];
    NSMutableArray *valid=[NSMutableArray array]; NSMutableSet *seen=[NSMutableSet set];
    for (id item in records) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSNumber *time=[item objectForKey:@"updated"];
        if (![time isKindOfClass:NSNumber.class] || !isfinite(time.doubleValue) || time.doubleValue<now-30*86400 || time.doubleValue>now+60) continue;
        NSDictionary *clean=DyyinREMergeRecord(nil,item,time.doubleValue); if (!clean) continue;
        NSString *key=[NSString stringWithFormat:@"%@/%@/%@",[clean objectForKey:@"account"],[clean objectForKey:@"room"],[clean objectForKey:@"box"]];
        if ([seen containsObject:key]) continue; [seen addObject:key]; [valid addObject:clean];
    }

    for (NSUInteger i=1;i<valid.count;i++) {
        NSUInteger j=i;
        while (j && [[[valid objectAtIndex:j] objectForKey:@"updated"] doubleValue] > [[[valid objectAtIndex:j-1] objectForKey:@"updated"] doubleValue]) {
            [valid exchangeObjectAtIndex:j withObjectAtIndex:j-1]; --j;
        }
    }
    if (valid.count>200) [valid removeObjectsInRange:NSMakeRange(200,valid.count-200)]; return valid;
}
