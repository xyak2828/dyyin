// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

@interface DyyinAdChapterRange : NSObject
@property(nonatomic) double start, end;
@property(nonatomic) NSUInteger chapterCount;
@end

FOUNDATION_EXPORT NSArray<DyyinAdChapterRange *> *DyyinAdChapterBuildRanges(NSArray *chapters, NSArray *adIndices, double duration);
FOUNDATION_EXPORT DyyinAdChapterRange *DyyinAdChapterRangeAtTime(NSArray<DyyinAdChapterRange *> *ranges, double time);
