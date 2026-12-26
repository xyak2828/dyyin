// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
extern NSString *const DyyinRadarVersionV103;
extern NSString *const DyyinRadarName;
extern NSNotificationName const DyyinRadarStoreChanged;
extern NSNotificationName const DyyinRadarThemeChanged;
id _Nullable DyyinRadarRead(id _Nullable object, NSString *key);
id _Nullable DyyinRadarFirst(id _Nullable object, NSArray<NSString *> *keys);
NSString *DyyinRadarString(id _Nullable value);
NSNumber * _Nullable DyyinRadarCount(id _Nullable value);
BOOL DyyinRadarIdentifier(id _Nullable value);
BOOL DyyinRadarSet(id _Nullable object, NSString *key, id _Nullable value);
BOOL DyyinRadarHasMethod(id _Nullable receiver, NSString *selector, const char *returns, const char *arguments);
id _Nullable DyyinRadarCall(id _Nullable receiver, NSString *selector, NSArray *arguments);
NSDictionary * _Nullable DyyinRadarProfile(id _Nullable value);
extern NSUInteger const DyyinRadarSignatureLimit;
NSString *DyyinRadarSignatureText(id _Nullable value);
NSDictionary * _Nullable DyyinRadarVideo(id _Nullable value);
NSArray<NSDictionary *> *DyyinRadarChanges(NSDictionary *previous, NSDictionary *current);
NSDictionary *DyyinRadarCompareLikes(NSDictionary * _Nullable previous, NSArray<NSDictionary *> *videos, BOOL complete);
NSString *DyyinRadarMetricName(NSString *key);
NSString *DyyinRadarDisplayName(NSDictionary *person);
NSString *DyyinRadarPersonSearchText(NSDictionary *person);
NSString *DyyinRadarDateText(NSTimeInterval timestamp);
NSError *DyyinRadarError(NSInteger code, NSString *message);
NS_ASSUME_NONNULL_END
