// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NSArray *DyyinShareFilterMenuRows(NSArray *rows, NSArray<NSString *> *hiddenTitles, BOOL parserEnabled);

NSArray *DyyinShareArrangeMenuRows(NSArray *rows, NSArray<NSString *> *order, id parserItem);

BOOL DyyinShareSameItems(NSArray *left,NSArray *right);
BOOL DyyinShareSameRows(NSArray *left,NSArray *right);

NSArray *DyyinShareBaseMenuRows(NSArray *incoming, NSArray *previous, NSArray *original, id parserItem);

NSArray *DyyinShareLegacyMenuRows(NSArray *rows, NSArray<NSString *> *hidden, NSArray<NSString *> *order, id parserItem);
