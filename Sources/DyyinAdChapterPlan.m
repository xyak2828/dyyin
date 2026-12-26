// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinAdChapterPlan.h"
#import <math.h>
#import <string.h>

@implementation DyyinAdChapterRangeV103 @end

static double DyyinAdChapterNumber(id value) {
    return [value isKindOfClass:NSNumber.class] ? [value doubleValue] : NAN;
}
static NSNumber *DyyinAdChapterIndex(id value, NSUInteger count) {
    double index=NAN;
    if ([value isKindOfClass:NSNumber.class]) {
        const char *type=[value objCType];
        if (type && type[0] && strchr("BcC",type[0])) return nil;
        index=[value doubleValue];
    } else if ([value isKindOfClass:NSString.class] && [value length] && [value length]<=10) {
        index=0;
        for (NSUInteger i=0;i<[value length];i++) {
            unichar digit=[value characterAtIndex:i];
            if (digit<'0' || digit>'9') return nil;
            index=index*10+(digit-'0');
        }
    }
    if (!isfinite(index) || index<0 || floor(index)!=index || index>=(double)count) return nil;
    return @((NSUInteger)index);
}
NSArray<DyyinAdChapterRangeV103 *> *DyyinAdChapterBuildRanges(NSArray *chapters, NSArray *adIndices, double duration) {
    if (![chapters isKindOfClass:NSArray.class] || !chapters.count || chapters.count>8192 ||
        ![adIndices isKindOfClass:NSArray.class] || !adIndices.count || adIndices.count>8192 ||
        !isfinite(duration) || duration<=0) return @[];

    id first=chapters.firstObject;
    if (![first isKindOfClass:NSDictionary.class]) return @[];
    BOOL leadingFake=[first[@"isFake"] respondsToSelector:@selector(boolValue)] && [first[@"isFake"] boolValue];
    NSUInteger offset=leadingFake ? 1 : 0;
    NSMutableSet *ads=[NSMutableSet new];
    for (id value in adIndices) {
        NSNumber *index=DyyinAdChapterIndex(value,chapters.count-offset);
        if (index) [ads addObject:@(index.unsignedIntegerValue+offset)];
    }
    if (!ads.count) return @[];
    NSMutableArray *ordered=[NSMutableArray arrayWithCapacity:chapters.count];
    for (NSUInteger i=0;i<chapters.count;i++) {
        id chapter=chapters[i];
        if (![chapter isKindOfClass:NSDictionary.class]) return @[];
        double start=DyyinAdChapterNumber(chapter[@"timestamp"])/1000.0;

        if (!isfinite(start) || start<0 || start>duration) return @[];
        double end=DyyinAdChapterNumber(chapter[@"endTime"])/1000.0;
        if (chapter[@"endTime"] && (!isfinite(end) || end<0)) return @[];
        BOOL fake=[chapter[@"isFake"] respondsToSelector:@selector(boolValue)] && [chapter[@"isFake"] boolValue];
        if (fake && i!=0) return @[];
        [ordered addObject:@{@"start":@(start),@"end":@(end),@"ad":@(!fake && [ads containsObject:@(i)]),@"index":@(i)}];
    }
    [ordered sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSComparisonResult order=[a[@"start"] compare:b[@"start"]];
        return order==NSOrderedSame ? [a[@"index"] compare:b[@"index"]] : order;
    }];
    NSMutableArray *ranges=[NSMutableArray new];
    for (NSUInteger i=0;i<ordered.count;) {
        double start=[ordered[i][@"start"] doubleValue], end=duration;
        BOOL isAd=YES; NSUInteger j=i;
        for (;j<ordered.count && [ordered[j][@"start"] doubleValue]==start;j++) {
            if (![ordered[j][@"ad"] boolValue]) isAd=NO;
            double explicitEnd=[ordered[j][@"end"] doubleValue];
            if (isfinite(explicitEnd) && explicitEnd>0) {
                if (explicitEnd<=start) isAd=NO;
                else end=MIN(end,explicitEnd);
            }
        }
        if (j<ordered.count) end=MIN(end,[ordered[j][@"start"] doubleValue]);
        if (isAd && end>start) {
            DyyinAdChapterRangeV103 *previous=ranges.lastObject;
            if (previous && fabs(previous.end-start)<0.000001) {
                previous.end=end; previous.chapterCount+=j-i;
            } else {
                DyyinAdChapterRangeV103 *range=[DyyinAdChapterRangeV103 new];
                range.start=start; range.end=end; range.chapterCount=j-i; [ranges addObject:range];
            }
        }
        i=j;
    }
    return ranges.copy;
}
DyyinAdChapterRangeV103 *DyyinAdChapterRangeAtTime(NSArray<DyyinAdChapterRangeV103 *> *ranges, double time) {
    if (!isfinite(time) || time<0) return nil;

    NSUInteger low=0,high=ranges.count;
    while (low<high) {
        NSUInteger middle=low+(high-low)/2; DyyinAdChapterRangeV103 *range=ranges[middle];
        if (time<range.start) high=middle;
        else if (time>=range.end) low=middle+1;
        else return range;
    }
    return nil;
}
