// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

@interface DyyinCommentSortOrderV103 : NSObject
@property(nonatomic,copy) NSArray<NSString *> *baseline;
- (NSArray<NSDictionary *> *)arrange:(NSArray<NSDictionary *> *)entries mode:(NSString *)mode reset:(BOOL)reset;
@end
FOUNDATION_EXPORT BOOL DyyinCommentSortModeValid(NSString *mode);
