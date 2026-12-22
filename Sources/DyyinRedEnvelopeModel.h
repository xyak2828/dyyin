// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
#import "DyyinRedEnvelopePolicy.h"
FOUNDATION_EXPORT id DyyinREModelValue(id object, NSString *key);
FOUNDATION_EXPORT NSNumber *DyyinREModelFlag(id object, NSString *key);
FOUNDATION_EXPORT NSString *DyyinREModelID(id model);

FOUNDATION_EXPORT NSArray *DyyinREListModels(id response);

FOUNDATION_EXPORT double DyyinREListRemaining(id model, NSNumber *serverNowMilliseconds);

FOUNDATION_EXPORT NSDictionary *DyyinREMergeModels(NSArray *models);
FOUNDATION_EXPORT DyyinREProof DyyinREModelProof(id model);
FOUNDATION_EXPORT NSString *DyyinREModelConditionText(id model);

FOUNDATION_EXPORT NSDictionary *DyyinREMergeRecord(NSDictionary *previous, NSDictionary *candidate, NSTimeInterval now);
FOUNDATION_EXPORT NSArray *DyyinRERecentRecords(id records, NSTimeInterval now);

FOUNDATION_EXPORT NSDictionary *DyyinREReadResult(id result);
