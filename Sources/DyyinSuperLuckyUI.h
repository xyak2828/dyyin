// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import "DyyinSuperLuckyRecords.h"
FOUNDATION_EXPORT DyyinSLRecordsV103 *DyyinSLRecordStore(void);
@interface DyyinSLPanelV103 : UIViewController
@property(nonatomic,copy) NSDictionary *(^snapshotProvider)(void);
@property(nonatomic,copy) dispatch_block_t dismissed;
- (void)refresh;
@end
