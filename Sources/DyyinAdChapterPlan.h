// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

@interface DyyinAdChapterRangeV103 : NSObject
@property(nonatomic) double start, end;
@property(nonatomic) NSUInteger chapterCount;
@end

FOUNDATION_EXPORT NSArray<DyyinAdChapterRangeV103 *> *DyyinAdChapterBuildRanges(NSArray *chapters, NSArray *adIndices, double duration);
FOUNDATION_EXPORT DyyinAdChapterRangeV103 *DyyinAdChapterRangeAtTime(NSArray<DyyinAdChapterRangeV103 *> *ranges, double time);
