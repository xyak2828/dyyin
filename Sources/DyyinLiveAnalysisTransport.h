// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
typedef void (^DyyinLAReply)(NSDictionary *value,NSError *error);
@interface DyyinLAClientV103 : NSObject
@property(nonatomic) BOOL probeMode; // 诊断探针：原生登录态通道、单组3秒、跳过限流队列与网页回落
@property(nonatomic) BOOL probeRawResponse; // 探针原始响应：不做业务归一化，status_code 原样返回供诊断（probeMode 下原生响应恒原始返回）
- (instancetype)initForPublicAudience;
- (void)get:(NSString *)route params:(NSDictionary *)params completion:(DyyinLAReply)reply;
- (void)cancel;
@end
@class DyyinLAGiftLedgerV103;
@interface DyyinLAPushV103 : NSObject
@property(nonatomic,copy) void (^changed)(void);
@property(nonatomic,readonly,copy) NSString *status;
@property(nonatomic,readonly,copy) NSString *battle;
@property(nonatomic,readonly,copy) NSArray *teams;
@property(nonatomic,readonly,copy) NSArray *seats, *teamScores;
@property(nonatomic,readonly) BOOL battleSettled;
@property(nonatomic,readonly,copy) NSDictionary *profiles;
@property(nonatomic,readonly) BOOL receiving;
@property(nonatomic,readonly) BOOL battleFinished;

@property(nonatomic,readonly,copy) NSNumber *pkActive;
@property(nonatomic,readonly,strong) NSDate *pkUpdated;
@property(nonatomic,readonly,copy) NSDictionary *audienceScores;
@property(nonatomic,readonly,strong) DyyinLAGiftLedgerV103 *giftLedger;
@property(nonatomic,readonly,copy) NSString *diagnosticSummary;
- (void)connectAudienceRoom:(NSString *)room;
- (void)connectAudienceRoom:(NSString *)room anchor:(NSString *)anchor;
@property(nonatomic,readonly,strong) NSDate *updated;
@property(nonatomic,readonly) BOOL connecting;
- (void)connectRoom:(NSString *)room;

- (void)close;
@end

@interface DyyinLAPKMonitorV103 : NSObject
@property(nonatomic,copy) void (^changed)(NSString *room, NSDictionary *state);
- (void)updateRooms:(NSArray<NSString *> *)rooms;
- (void)refresh;
- (void)stop;
@end
