// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinShareMenuPolicy.h"
static id DyyinShareMenuRead(id object,NSString *key) {
    @try { return [object isKindOfClass:NSDictionary.class] ? object[key] : [object valueForKey:key]; }
    @catch (__unused NSException *exception) { return nil; }
}
static NSString *DyyinShareMenuText(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    return [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
}
static NSString *DyyinShareMenuLocalized(NSString *title) {
    id manager=DyyinShareMenuRead(NSClassFromString(@"ALPLocalizationsManager"),@"sharedInstance");
    SEL selector=NSSelectorFromString(@"translatedStringForString:");
    NSMethodSignature *signature=[manager methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments!=3 || signature.methodReturnType[0]!='@' || [signature getArgumentTypeAtIndex:2][0]!='@') return title;
    @try {
        NSInvocation *call=[NSInvocation invocationWithMethodSignature:signature]; call.target=manager; call.selector=selector;
        id argument=title; [call setArgument:&argument atIndex:2]; [call invoke];
        __unsafe_unretained id result=nil; [call getReturnValue:&result];
        NSString *text=DyyinShareMenuText(result); return text.length ? text : title;
    } @catch (__unused NSException *exception) { return title; }
}
static NSArray *DyyinShareMenuNames(id model) {
    NSMutableArray *names=[NSMutableArray new]; id function=DyyinShareMenuRead(model,@"function");
    NSString *type=DyyinShareMenuText(DyyinShareMenuRead(function,@"shareType"));
    if (!type.length) type=DyyinShareMenuText(DyyinShareMenuRead(model,@"shareType"));
    Class duet=NSClassFromString(@"AWEDuetShareChannel"),report=NSClassFromString(@"AWEReportShareChannel");
    if ([type isEqual:@"duet"] || (duet && [function isKindOfClass:duet])) [names addObject:@"合拍"];
    if (report && [function isKindOfClass:report]) [names addObject:@"举报"];
    for (id value in @[DyyinShareMenuRead(model,@"title") ?: @"",DyyinShareMenuRead(function,@"title") ?: @"",DyyinShareMenuRead(function,@"shareTitle") ?: @""]) {
        NSString *raw=DyyinShareMenuText(value); if (!raw.length) continue;
        NSString *localized=DyyinShareMenuLocalized(raw);
        if (![names containsObject:raw]) [names addObject:raw];
        if (localized.length && ![names containsObject:localized]) [names addObject:localized];
    }
    return names;
}
static BOOL DyyinShareMenuHidden(id model,NSSet *hidden) {
    for (NSString *name in DyyinShareMenuNames(model)) for (NSString *rule in hidden)
        if ([name containsString:rule]) return YES;
    return NO;
}
static BOOL DyyinShareMenuBounded(NSArray *rows) {
    if (![rows isKindOfClass:NSArray.class] || rows.count>16) return NO;
    NSUInteger total=0;
    for (id row in rows) if ([row isKindOfClass:NSArray.class]) { total+=[row count]; if (total>512) return NO; }
    return YES;
}
NSArray *DyyinShareFilterMenuRows(NSArray *rows,NSArray<NSString *> *hiddenTitles,BOOL customEnabled) {
    if (!DyyinShareMenuBounded(rows) || hiddenTitles.count>128) return rows;
    NSMutableSet *titles=[NSMutableSet new];
    for (id raw in hiddenTitles) { NSString *title=DyyinShareMenuText(raw); if (title.length) [titles addObject:title]; }
    NSMutableArray *filtered=[NSMutableArray new];
    for (id row in rows) {
        if (![row isKindOfClass:NSArray.class]) { [filtered addObject:row]; continue; }
        NSMutableArray *items=[NSMutableArray new];
        for (id item in row) if (!titles.count || !DyyinShareMenuHidden(item,titles)) [items addObject:item];
        if (items.count) [filtered addObject:[items copy]];
    }
    return customEnabled && !filtered.count ? @[@[]] : [filtered copy];
}

static NSUInteger DyyinShareMenuRank(id model,NSArray *order,NSArray *customItems) {
    if ([customItems containsObject:model]) {
        NSString *title=DyyinShareMenuRead(model,@"title");
        if ([title isKindOfClass:NSString.class]) return [order indexOfObject:title];
        return NSNotFound;
    }
    NSArray *names=DyyinShareMenuNames(model);
    for (NSUInteger i=0;i<order.count;i++) {
        NSString *title=DyyinShareMenuText(order[i]);
        if (title.length) for (NSString *name in names) if ([name containsString:title]) return i;
    }
    return NSNotFound;
}
NSArray *DyyinShareArrangeMenuRows(NSArray *rows,NSArray<NSString *> *order,NSArray *customItems) {
    if (!DyyinShareMenuBounded(rows) || order.count>128) return rows;
    NSMutableArray *items=[NSMutableArray new],*sizes=[NSMutableArray new];
    for (id row in rows) if ([row isKindOfClass:NSArray.class]) {
        NSMutableArray *clean=[NSMutableArray new];
        for (id item in row) if (![customItems containsObject:item]) [clean addObject:item];
        if (clean.count) { [items addObjectsFromArray:clean]; [sizes addObject:@(clean.count)]; }
    }
    if (customItems.count) {
        [items addObjectsFromArray:customItems];
        if (sizes.count) sizes[sizes.count-1]=@([sizes.lastObject unsignedIntegerValue]+customItems.count);
        else [sizes addObject:@(customItems.count)];
    }
    if (order.count) {

        NSMutableArray *ranked=[NSMutableArray new];
        for (NSUInteger i=0;i<items.count;i++) [ranked addObject:@{@"item":items[i],@"rank":@(DyyinShareMenuRank(items[i],order,customItems)),@"position":@(i)}];
        [ranked sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
            NSComparisonResult rank=[a[@"rank"] compare:b[@"rank"]];
            return rank==NSOrderedSame ? [a[@"position"] compare:b[@"position"]] : rank;
        }];
        [items removeAllObjects]; for (NSDictionary *entry in ranked) [items addObject:entry[@"item"]];
    }
    NSMutableArray *result=[NSMutableArray new]; NSUInteger offset=0;
    for (NSNumber *size in sizes) { NSUInteger count=size.unsignedIntegerValue; [result addObject:[items subarrayWithRange:NSMakeRange(offset,count)]]; offset+=count; }
    return [result copy];
}

BOOL DyyinShareSameItems(NSArray *left,NSArray *right) {
    if (![left isKindOfClass:NSArray.class] || ![right isKindOfClass:NSArray.class] || left.count!=right.count) return NO;
    for (NSUInteger i=0;i<left.count;i++) if (left[i]!=right[i]) return NO;
    return YES;
}
BOOL DyyinShareSameRows(NSArray *left,NSArray *right) {
    if (![left isKindOfClass:NSArray.class] || ![right isKindOfClass:NSArray.class] || left.count!=right.count) return NO;
    for (NSUInteger i=0;i<left.count;i++) if (!DyyinShareSameItems(left[i],right[i])) return NO;
    return YES;
}
NSArray *DyyinShareBaseMenuRows(NSArray *incoming,NSArray *previous,NSArray *original,NSArray *customItems) {
    NSArray *source=[incoming isKindOfClass:NSArray.class] ? incoming : @[];
    if ([original isKindOfClass:NSArray.class] && [previous isKindOfClass:NSArray.class] && DyyinShareSameRows(source,previous)) source=original;
    NSMutableArray *rows=[NSMutableArray new];
    for (id row in source) {
        if (![row isKindOfClass:NSArray.class]) continue;
        NSMutableArray *clean=[NSMutableArray new];
        for (id item in row) if (![customItems containsObject:item]) [clean addObject:item];
        [rows addObject:[clean copy]];
    }
    return [rows copy];
}
NSArray *DyyinShareLegacyMenuRows(NSArray *rows,NSArray<NSString *> *hidden,NSArray<NSString *> *order,NSArray *customItems) {
    NSArray *first=rows.count && [rows[0] isKindOfClass:NSArray.class] ? rows[0] : @[];
    NSArray *second=rows.count>1 && [rows[1] isKindOfClass:NSArray.class] ? rows[1] : @[];

    NSUInteger parserRow=second.count || !first.count ? 1 : 0;
    NSMutableArray *result=[NSMutableArray new];
    for (NSUInteger i=0;i<2;i++) {
        NSArray *filtered=DyyinShareFilterMenuRows(@[i ? second : first],hidden,NO);
        NSArray *arranged=DyyinShareArrangeMenuRows(filtered,order,i==parserRow ? customItems : @[]);
        [result addObject:arranged.firstObject ?: @[]];
    }
    return result;
}
