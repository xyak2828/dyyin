// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *DyyinLampInteger(id value);
FOUNDATION_EXPORT id DyyinLampValue(id object, NSString *key);
FOUNDATION_EXPORT NSDictionary *DyyinLampSnapshot(id response, NSString *anchor);
FOUNDATION_EXPORT NSDictionary *DyyinLampTask(NSDictionary *snapshot, NSInteger type);
FOUNDATION_EXPORT BOOL DyyinLampTaskDone(NSDictionary *snapshot, NSInteger type);
FOUNDATION_EXPORT NSDictionary *DyyinLampGiftParameters(NSDictionary *snapshot, NSDictionary *task);
FOUNDATION_EXPORT NSNumber *DyyinLampWalletBalance(id response, NSString *account);
FOUNDATION_EXPORT NSNumber *DyyinLampReceiptBalance(id response, NSString *gift);
FOUNDATION_EXPORT NSNumber *DyyinLampActualCost(NSNumber *before, NSNumber *receipt, NSNumber *after, long long quote, BOOL uncontended);
FOUNDATION_EXPORT NSString *DyyinLampCostText(long long tenths);
