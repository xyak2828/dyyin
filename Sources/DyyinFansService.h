// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansModel.h"
#import "DyyinFansLibrary.h"

typedef void (^DyyinFansReply)(id value, NSError *error);
NSNumber *DyyinFansCachedLevel(NSDictionary *person);
NSDictionary *DyyinFansCachedGrade(NSDictionary *person);
void DyyinFansCacheLevel(NSDictionary *person, NSNumber *level);
void DyyinStartFansLibraryWarmup(void);
@interface DyyinFansService : NSObject
@property(nonatomic) BOOL backgroundWork;
@property(nonatomic, copy) void (^progress)(NSString *text);
@property(nonatomic, copy) void (^partialResult)(DyyinFansResult *result);
- (void)queryInput:(NSString *)input mode:(DyyinFansInputMode)mode target:(NSDictionary *)target anchor:(NSDictionary *)anchor completion:(void (^)(DyyinFansResult *, NSError *))completion;
- (void)resolveInput:(NSString *)input mode:(DyyinFansInputMode)mode completion:(DyyinFansReply)completion;
- (void)resolveProfileInput:(NSString *)input enabled:(BOOL (^)(void))enabled completion:(DyyinFansReply)completion;
- (void)refreshPerson:(NSDictionary *)person completion:(DyyinFansReply)completion;
- (void)queryProfileLevel:(NSDictionary *)person completion:(void (^)(NSNumber *level))completion;
- (void)resolveLibraryEntry:(NSDictionary *)entry enabled:(BOOL (^)(void))enabled completion:(DyyinFansReply)completion;
- (void)queryLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries completion:(void (^)(DyyinFansResult *, NSError *))completion;
- (void)resumeLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries result:(DyyinFansResult *)previous completion:(void (^)(DyyinFansResult *, NSError *))completion;
- (void)cancel;
// 星守护探针（1.1-20）：只探1位主播，刷新profile+房间card/homepage变体/me变体/ranklist，
// progress 报 x/N，completion 给探针诊断文本与应用正证据后的行（无正证据行不变）。
- (void)probeRelationForResult:(DyyinFansResult *)result progress:(void (^)(NSString *text))progress
                    completion:(void (^)(NSString *text, NSArray<NSDictionary *> *rows))completion;
@end
