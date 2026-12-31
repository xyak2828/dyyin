// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NSArray *DyyinShareFilterMenuRows(NSArray *rows, NSArray<NSString *> *hiddenTitles, BOOL customEnabled);

NSArray *DyyinShareArrangeMenuRows(NSArray *rows, NSArray<NSString *> *order, NSArray *customItems);

BOOL DyyinShareSameItems(NSArray *left,NSArray *right);
BOOL DyyinShareSameRows(NSArray *left,NSArray *right);

NSArray *DyyinShareBaseMenuRows(NSArray *incoming, NSArray *previous, NSArray *original, NSArray *customItems);

NSArray *DyyinShareLegacyMenuRows(NSArray *rows, NSArray<NSString *> *hidden, NSArray<NSString *> *order, NSArray *customItems);
