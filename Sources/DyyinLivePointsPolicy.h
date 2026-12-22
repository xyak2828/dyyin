// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN

enum { DyyinLivePointsMaxMinutes = 1440 };
NSUInteger DyyinLivePointsMinutes(double value);
BOOL DyyinLivePointsParseMinutes(NSString *text, NSUInteger * _Nullable minutes);

id _Nullable DyyinLivePointsNormalizeResponse(id _Nullable response);

NSDictionary * _Nullable DyyinLivePointsParse(id _Nullable response);

NSNumber * _Nullable DyyinLivePointsReceipt(id _Nullable response, NSString * _Nullable boxID);
NSString *DyyinLivePointsDay(NSDate *date);
NS_ASSUME_NONNULL_END
