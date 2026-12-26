// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveAnalysisBattle.h"
#import "DyyinLiveAnalysisTransport.h"
#import "DyyinLiveAnalysisGifts.h"
#import "DyyinLiveAnalysisModel.h"
#import "DyyinLiveAnalysisSession.h"
#import "DyyinLiveAnalysisNetworkModel.h"
#import "DyyinLiveAnalysisNative.h"
#import "DyyinLiveIdentity.h"
#import "DyyinLiveGuestTransport.h"
#import "DyyinWebSignature.h"
#import "DyyinCore.h"
#import <CommonCrypto/CommonDigest.h>
static NSTimeInterval LANextRead,LANextRank,LANextAudience,LANextHot;
static NSError *LAError(NSInteger code,NSString *text){return [NSError errorWithDomain:@"dyyin.LiveAnalysis" code:code userInfo:@{NSLocalizedDescriptionKey:text}];}
static NSString *LAEncode(NSString *s){return [s stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"]];}
static NSString *LAQueryString(NSDictionary *query){NSMutableArray *parts=[NSMutableArray new];for(NSString *k in [query.allKeys sortedArrayUsingSelector:@selector(compare:)])[parts addObject:[NSString stringWithFormat:@"%@=%@",LAEncode(k),LAEncode(DyyinLAText(query[k]))]];return [parts componentsJoinedByString:@"&"];}
static void LACookieHeader(NSMutableURLRequest *request,NSURLSessionConfiguration *config,NSURL *httpsScope) {
    NSArray *cookies=[config.HTTPCookieStorage cookiesForURL:httpsScope];
    NSString *header=[NSHTTPCookie requestHeaderFieldsWithCookies:cookies][@"Cookie"];
    if (header.length) [request setValue:header forHTTPHeaderField:@"Cookie"];

    request.HTTPShouldHandleCookies=NO;
}
static NSString *LAMSToken(NSURLSessionConfiguration *config,NSURL *endpoint) {
    for (NSHTTPCookie *cookie in [config.HTTPCookieStorage cookiesForURL:endpoint])
        if ([cookie.name isEqual:@"msToken"] && cookie.value.length>=80 && cookie.value.length<=256) return cookie.value;
    NSMutableString *token=[NSMutableString stringWithCapacity:108];
    static const char alphabet[]="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    for (NSUInteger i=0;i<107;i++) [token appendFormat:@"%c",alphabet[arc4random_uniform(64)]];
    [token appendString:@"="];
    NSHTTPCookie *cookie=[NSHTTPCookie cookieWithProperties:@{NSHTTPCookieName:@"msToken",NSHTTPCookieValue:token,NSHTTPCookieDomain:endpoint.host,NSHTTPCookiePath:@"/",NSHTTPCookieSecure:@"TRUE"}];
    if (cookie) [config.HTTPCookieStorage setCookie:cookie]; return token;
}
@interface DyyinLAClientV103 () <NSURLSessionDataDelegate>
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSMutableData *data;
@property(nonatomic,copy) DyyinLAReply reply;
@property(nonatomic,copy) NSString *owner,*route,*webPath;
@property(nonatomic,copy) NSDictionary *params;
@property(nonatomic) NSUInteger generation,credentialRevision,attempt;
@property(nonatomic) BOOL authenticated,webStarted,publicAudienceOnly,webRetried;
@property(nonatomic,strong) id nativeTask,credentialObserver;
@end
@implementation DyyinLAClientV103
- (instancetype)init {
    if ((self=[super init])) {
        __weak typeof(self) weak=self;
        self.credentialObserver=[NSNotificationCenter.defaultCenter addObserverForName:DyyinLAWillInvalidateCredentialsNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if (weak.reply) [weak finish:nil error:LAError(409,@"账号或凭据已变化，请重新打开面板")];
        }];
    } return self;
}
- (instancetype)initForPublicAudience {
    if ((self=[self init])) _publicAudienceOnly=YES;
    return self;
}
- (void)dealloc { if (_credentialObserver) [NSNotificationCenter.defaultCenter removeObserver:_credentialObserver]; DyyinLANativeCancel(_nativeTask); [_session invalidateAndCancel]; }
- (void)cancel {
    self.generation++; self.attempt++; self.reply=nil;
    DyyinLANativeCancel(self.nativeTask); self.nativeTask=nil;
    [self.session invalidateAndCancel]; self.session=nil; self.data=nil;
}
- (BOOL)current {
    BOOL enabled=self.publicAudienceOnly ? ([self.route isEqual:@"audience"] && DyyinLAPublicAudienceReady()) : DyyinLAAccountReady();
    return self.reply && enabled && [self.owner isEqual:DyyinCurrentAccountID() ?: @""] && self.credentialRevision==DyyinLACredentialRevision();
}
- (void)finish:(NSDictionary *)value error:(NSError *)error {
    DyyinLAReply reply=self.reply;
    if (![self current]) { value=nil; error=LAError(409,@"账号或凭据已变化，请重新打开面板"); }
    [self cancel]; if (reply) reply(value,error);
}
- (void)get:(NSString *)route params:(NSDictionary *)params completion:(DyyinLAReply)reply {
    [self cancel];
    NSDictionary *paths=@{@"hot":@"/webcast/ranklist/hot",@"rank":@"/webcast/ranklist/popularity/",@"room":@"/webcast/room/info_by_user/",@"room-detail":@"/webcast/room/web/enter/",@"audience":@"/webcast/ranklist/audience/",@"club":@"/webcast/fansclub/homepage/",@"club-me":@"/webcast/fansclub/me/",@"guard-list":@"/webcast/fansclub/guard/list/",@"guard-list2":@"/webcast/fansclub/guard_list/",@"star-guard-list":@"/webcast/fansclub/star_guard/list/",@"guard-list3":@"/webcast/guard/list/",@"rank-guard":@"/webcast/ranklist/guard/",@"guard-rank":@"/webcast/fansclub/guard/ranklist/",@"hour-ranklist":@"/webcast/linkmic_profit/hour_ranklist/",@"hour-detail":@"/webcast/ranklist/hour_detail/",@"popularity":@"/webcast/ranklist/popularity/"};
    if (!paths[route]) { if (reply) reply(nil,LAError(400,@"直播分析请求无效")); return; }
    self.reply=reply; self.route=route; self.params=[params copy] ?: @{}; self.webPath=paths[route]; self.webStarted=NO;
    self.owner=DyyinCurrentAccountID() ?: @""; self.credentialRevision=DyyinLACredentialRevision();
    if (![self current]) { [self finish:nil error:LAError(409,@"账号正在切换，请稍后刷新")]; return; }
    NSUInteger generation=self.generation; __weak typeof(self) weak=self;

    // 探针硬超时4秒：原生请求3秒超时之外再兜底，finish/cancel 会取消底层原生任务。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(self.probeMode?9:26)*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (weak.generation==generation && weak.reply) [weak finish:nil error:LAError(408,@"读取超时，请点击重试")];
    });

    if (self.probeMode) { // 探针原生登录态：不排全局限流队列，直接走 AWENetworkService（见startNative）
        dispatch_async(dispatch_get_main_queue(),^{
            if (weak.generation==generation && weak.reply) [weak startNative:generation];
        });
        return;
    }
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime, next=LANextRead;
    if ([route isEqual:@"rank"]) next=MAX(next,LANextRank);
    if ([route isEqual:@"hot"]) next=MAX(next,LANextHot);
    if ([route isEqual:@"audience"]) next=MAX(next,LANextAudience);
    NSTimeInterval delay=MAX(0,next-now); LANextRead=now+delay+0.4;
    if ([route isEqual:@"rank"]) LANextRank=now+delay+5;
    if ([route isEqual:@"hot"]) LANextHot=now+delay+5;
    if ([route isEqual:@"audience"]) LANextAudience=now+delay+(self.probeMode?0.4:3);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (weak.generation==generation && weak.reply) [weak startNative:generation];
    });
}
- (void)startNative:(NSUInteger)generation {
    if (![self current]) { [self finish:nil error:LAError(409,@"账号或凭据已变化")]; return; }
    // 探针（1.1-23）：走原生 AWENetworkService 登录态通道。直连网页只有访客 Cookie，
    // homepage/me 全部 status=20003 未登录；原生通道带 App 登录态（1.1-19 实测可返回 club_info）。
    // 单组3秒超时（调用方 settle + 本类4秒硬超时兜底并取消底层任务），不回落网页、不归一化。
    __weak typeof(self) weak=self;
    NSString *nativePath=[self.route isEqual:@"rank"] ? @"/webcast/ranklist/hour_detail/" : ([self.route isEqual:@"room-detail"] ? @"/webcast/room/info/" : self.webPath);
    NSMutableDictionary *nativeParams=[self.params mutableCopy];
    if ([self.route isEqual:@"rank"]) {
        [nativeParams removeObjectsForKeys:@[@"rank_type",@"count",@"offset"]]; nativeParams[@"ranklist_type"]=@"3";
    }
    if ([self.route isEqual:@"hot"]) {
        [nativeParams removeObjectsForKeys:@[@"room_id",@"anchor_id",@"sec_anchor_id",@"rank_type",@"ranklist_type",@"count",@"offset"]]; nativeParams[@"aid"]=@"6383";
    }
    NSString *nativeURL=[DyyinLANativeAPIOrigin() stringByAppendingString:nativePath];
    NSString *room=DyyinLAIdentifier(self.params[@"room_id"]);
    BOOL visitor=!self.probeMode && DyyinGuestEndpoint(nativeURL) && DyyinLiveIdentityGuestForRoom(room);
    self.authenticated=self.owner.length && !visitor;
    if (!self.authenticated) {
        if (self.probeMode) { [self finish:nil error:LAError(401,@"探针无登录账号")]; return; }
        [self startWeb]; return;
    }
    NSUInteger attempt=++self.attempt; __block id task=nil; __block BOOL launched=NO;
    void (^nativeReply)(id,NSError *)=^(id value,NSError *error) {
        dispatch_async(dispatch_get_main_queue(),^{
            DyyinLAClientV103 *client=weak;
            if (!client || client.generation!=generation || client.attempt!=attempt || !client.reply) return;
            client.attempt++; client.nativeTask=nil;
            if (![client current]) { [client finish:nil error:LAError(409,@"账号或凭据已变化")]; return; }
            if (client.probeMode) { // 原始响应原样交诊断：status_code/is_sign_up_guard 等不归一化
                id parsed=value;
                if ([parsed isKindOfClass:NSData.class])
                    parsed=[NSJSONSerialization JSONObjectWithData:parsed options:0 error:nil];
                if (!error && [parsed isKindOfClass:NSDictionary.class]) { [client finish:parsed error:nil]; return; }
                // 1.1-27 回归修复：原生通道 err-11001（NSData转NSDictionary失败，服务端回非JSON/
                // 身份侧问题，捕获hook在completion后运行不改响应）时回落网页通道一次，
                // 探针不再全灭；网页响应经 probeRawResponse 原样交诊断。
                if (!client.webStarted) {
                    client.probeRawResponse=YES;
                    [client startWeb];
                    return;
                }
                [client finish:nil error:error ?: LAError(502,@"探针原生响应非JSON对象")];
                return;
            }
            NSString *expected=DyyinLAIdentifier(client.params[@"room_id"]);
            NSDictionary *normalized=!error ? DyyinLANormalizeResponse(value,client.route,expected,client.authenticated) : nil;
            // rank_type 改版兼容：类型值对不上不再整表丢弃（房间已在 Normalize 里核对）。
            if (normalized) {
                NSMutableDictionary *marked=[normalized mutableCopy];
                if ([client.route isEqual:@"rank"]) marked[@"dyyin_source"]=@"hour_detail";
                if ([client.route isEqual:@"audience"]) marked[@"dyyin_rank_type"]=DyyinLAInteger(client.params[@"rank_type"]) ?: @"";
                [client finish:marked error:nil];
            }
            else [client startWeb];
        });
    };
    if (self.probeMode) {
        // 强制非访客身份发起请求：隐身/访客房间下也不剥登录态（与灯牌 homepage 同做法）。
        DyyinLiveIdentityPerformForRoom(room ?: @"",NO,^{
            launched=DyyinLANativeGet(nativePath,nativeParams,3,nativeReply,&task);
        });
    } else {
        launched=DyyinLANativeGet(nativePath,nativeParams,8,nativeReply,&task);
    }
    if (!launched) {
        if (self.probeMode) { [self finish:nil error:LAError(503,@"探针原生通道不可用")]; return; }
        [self startWeb]; return;
    }
    self.nativeTask=task;
    if (self.probeMode) return; // 探针不设9秒网页回落，3秒 settle/4秒硬超时负责取消
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,9*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DyyinLAClientV103 *client=weak;
        if (client.generation==generation && client.attempt==attempt && client.reply) {
            client.attempt++; DyyinLANativeCancel(client.nativeTask); client.nativeTask=nil; [client startWeb];
        }
    });
}
- (void)startWeb {
    if (self.webStarted || !self.reply) return;
    if (![self current]) { [self finish:nil error:LAError(409,@"账号或凭据已变化")]; return; }
    self.webStarted=YES; NSUInteger generation=self.generation; __weak typeof(self) weak=self;
    if (self.probeMode) { [self readWeb:generation]; return; } // 探针正常不走网页（原生登录态），此为兜底路径
    DyyinLAPrepareSession(^{
        DyyinLAClientV103 *client=weak; if (!client || client.generation!=generation || !client.reply) return;
        if (![client current]) { [client finish:nil error:LAError(409,@"账号或凭据已变化")]; return; }
        [client readWeb:generation];
    });
}
- (void)readWeb:(NSUInteger)generation {
    NSString *origin=[self.route isEqual:@"hot"] ? @"https://webcast.amemv.com" : @"https://live.douyin.com";
    NSURL *endpoint=[NSURL URLWithString:[origin stringByAppendingString:self.webPath]];
    NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCache=nil; config.URLCredentialStorage=nil; config.timeoutIntervalForRequest=self.probeMode?3:10; config.timeoutIntervalForResource=self.probeMode?3:12;
    BOOL login=NO; DyyinLAConfigureSession(config,endpoint,&login); self.authenticated=login;
    NSMutableDictionary *query=[@{@"aid":@"6383",@"app_name":@"douyin_web",@"live_id":@"1",@"device_platform":@"web",@"device_type":@"",@"language":@"zh-CN",@"enter_from":@"web_live",@"identity":@"audience",@"cookie_enabled":@"true",@"webcast_sdk_version":@"1.0.15",@"browser_language":@"zh-CN",@"browser_platform":@"Win32",@"browser_name":@"Mozilla",@"browser_version":@"5.0 (Windows)",@"browser_online":@"true",@"screen_width":@"1920",@"screen_height":@"1080",
        @"tz_name":@"Asia/Shanghai",@"device_id":@"",@"debug":@"false",@"ttwid":DyyinLAVisitorID() ?: @"",@"msToken":LAMSToken(config,endpoint)} mutableCopy];
    [query addEntriesFromDictionary:self.params];
    if ([self.route isEqual:@"hot"]) [query removeObjectsForKeys:@[@"room_id",@"anchor_id",@"sec_anchor_id",@"rank_type",@"ranklist_type",@"count",@"offset"]];
    if ([self.route isEqual:@"rank"]) {
        [query removeObjectsForKeys:@[@"ranklist_type",@"rank_type",@"count",@"offset"]];
        query[@"sec_user_id"]=DyyinLANativeSecUserID();
    }
    if ([self.route isEqual:@"audience"]) {
        [query addEntriesFromDictionary:@{@"rank_type":DyyinLAInteger(self.params[@"rank_type"]) ?: @"30",@"enter_from":@"link_share",@"webcast_sdk_version":@"2450",
            @"os_name":@"Windows",@"os_version":@"10",@"browser_version":@"5.0",@"ignoreToast":@"true",@"sec_anchor_id":DyyinLAText(self.params[@"sec_anchor_id"])}];
    }
    NSString *unsignedQuery=LAQueryString(query);
    __weak typeof(self) weak=self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{ @autoreleasepool {
        NSString *sign=DyyinWebQuerySignature(unsignedQuery,DyyinLAUA);
        dispatch_async(dispatch_get_main_queue(),^{
            DyyinLAClientV103 *client=weak; if (!client || client.generation!=generation || !client.reply) return;
            if (![client current]) { [client finish:nil error:LAError(409,@"账号或凭据已变化")]; return; }
            if (!sign.length) { [client finish:nil error:LAError(503,@"请求签名暂不可用，请稍后重试")]; return; }
            NSString *url=[NSString stringWithFormat:@"%@?%@&a_bogus=%@",endpoint.absoluteString,unsignedQuery,LAEncode(sign)];
            NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:url] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:client.probeMode?3:10];
            [request setValue:DyyinLAUA forHTTPHeaderField:@"User-Agent"]; [request setValue:@"https://live.douyin.com/" forHTTPHeaderField:@"Referer"];
            [request setValue:@"application/json" forHTTPHeaderField:@"Accept"]; LACookieHeader(request,config,endpoint);
            client.session=[NSURLSession sessionWithConfiguration:config delegate:client delegateQueue:NSOperationQueue.mainQueue]; client.data=[NSMutableData new];
            [[client.session dataTaskWithRequest:request] resume];
        });
    }});
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void(^)(NSURLRequest *))done {
    done(nil); if (session==self.session) [self finish:nil error:LAError(403,@"当前直播会话需要验证，请稍后刷新")];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void(^)(NSURLSessionResponseDisposition))done {
    NSInteger code=[response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
    BOOL ok=session==self.session && code==200 && response.expectedContentLength<=4*1024*1024; done(ok ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
    if (!ok && session==self.session) [self finish:nil error:LAError(code,code==401 ? @"当前账号会话已失效，请重新登录抖音" : [NSString stringWithFormat:@"HTTP %ld · 读取失败，点击重试",(long)code])];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (session!=self.session) return;
    if (self.data.length+data.length>4*1024*1024) { [self finish:nil error:LAError(413,@"响应过大，已停止读取")]; return; }
    [self.data appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (session!=self.session) return;
    if (error) { [self finish:nil error:LAError(error.code,error.code==NSURLErrorTimedOut ? @"读取超时，请点击重试" : @"连接未完成，请点击重试")]; return; }
    id value=self.data.length ? [NSJSONSerialization JSONObjectWithData:self.data options:0 error:nil] : nil;
    if (self.probeRawResponse) { // 探针直连原始响应：业务状态码原样交诊断记录，不归一化不重试
        if ([value isKindOfClass:NSDictionary.class]) [self finish:value error:nil];
        else [self finish:nil error:LAError(502,@"探针响应非JSON对象")];
        return;
    }
    // audience 网页版失败时换一套参数重试一次（count 放大、去掉 req_from）。
    if ([self.route isEqual:@"audience"] && !self.probeMode && !self.webRetried &&
        ![DyyinLAInteger(DyyinLAObject(value)[@"status_code"]) isEqual:@"0"]) {
        self.webRetried=YES; self.webStarted=NO;
        NSMutableDictionary *retryParams=[self.params mutableCopy];
        retryParams[@"count"]=@"100"; [retryParams removeObjectForKey:@"req_from"];
        retryParams[@"offset"]=@"0"; self.params=retryParams;
        [self.session invalidateAndCancel]; self.session=nil; self.data=nil;
        [self startWeb]; return;
    }
    NSError *refusal=DyyinLAResponseError(value);
    if (refusal) { [self finish:nil error:refusal]; return; }
    NSString *code=DyyinLAInteger(DyyinLAObject(value)[@"status_code"]);
    if ([code isEqual:@"10011"]) {
        [self finish:nil error:LAError(422,@"接口参数校验未通过（10011），请稍后重试")]; return;
    }
    if (![code isEqual:@"0"]) { [self finish:nil error:LAError(502,code.length ? [NSString stringWithFormat:@"直播接口暂不可用（%@），点击重试",code] : @"接口未返回有效数据，请稍后重试")]; return; }
    NSString *expected=DyyinLAIdentifier(self.params[@"room_id"]);
    NSDictionary *normalized=DyyinLANormalizeResponse(value,self.route,expected,self.authenticated);
    if (!normalized) { [self finish:nil error:LAError(502,@"接口未返回对应房间的数据，请重新刷新")]; return; }
    if ([task.response isKindOfClass:NSHTTPURLResponse.class] && [self current]) DyyinLAAcceptSiteCookies((NSHTTPURLResponse *)task.response,self.owner);
    NSMutableDictionary *marked=[normalized mutableCopy]; if ([self.route isEqual:@"audience"]) marked[@"dyyin_rank_type"]=DyyinLAInteger(self.params[@"rank_type"]) ?: @"30";
    [self finish:marked error:nil];
}
@end

static NSString *LASignSocket(NSString *room,NSString *webID){
    NSString *source=[NSString stringWithFormat:@"live_id=1,aid=6383,version_code=180800,webcast_sdk_version=1.0.15,room_id=%@,sub_room_id=,sub_channel_id=,did_rule=3,user_unique_id=%@,device_platform=web,device_type=,ac=,identity=audience",room,webID];
    NSData *s=[source dataUsingEncoding:NSUTF8StringEncoding];unsigned char h[16],d3[16],d4[16];CC_MD5(s.bytes,(CC_LONG)s.length,h);CC_MD5(h,16,d4);CC_MD5("",0,d3);
    static uint32_t count;uint32_t c=++count;uint8_t a[10]={(uint8_t)(c&63),(uint8_t)((c>>8)&255),137,12,d3[14],d3[15],d4[14],d4[15],(uint8_t)arc4random_uniform(256),0};for(unsigned i=0;i<9;i++)a[9]^=a[i];
    uint8_t key=arc4random_uniform(256),state[256];for(unsigned i=0;i<256;i++)state[i]=i;unsigned j=0;for(unsigned i=0;i<256;i++){j=(j+state[i]+key)&255;uint8_t t=state[i];state[i]=state[j];state[j]=t;}
    unsigned i=0;j=0;uint8_t out[12]={(uint8_t)(((arc4random_uniform(100)&1)<<4)|64),key};for(unsigned n=0;n<10;n++){i=(i+1)&255;j=(j+state[i])&255;uint8_t t=state[i];state[i]=state[j];state[j]=t;out[n+2]=a[n]^state[(state[i]+state[j])&255];}
    const char *alphabet="Dkdpgh4ZKsQB80/Mfvw36XI1R25+WUAlEi7NLboqYTOPuzmFjJnryx9HVGcaStCe";char result[17]={0};for(unsigned n=0,k=0;n<12;n+=3){uint32_t x=(out[n]<<16)|(out[n+1]<<8)|out[n+2];result[k++]=alphabet[x>>18];result[k++]=alphabet[(x>>12)&63];result[k++]=alphabet[(x>>6)&63];result[k++]=alphabet[x&63];}return [NSString stringWithUTF8String:result];
}
@interface DyyinLAStreamV103 : NSObject <NSURLSessionWebSocketDelegate,NSURLSessionDataDelegate>
@property(nonatomic,copy) void (^changed)(void);
@property(nonatomic,readonly,copy) NSString *battle;
@property(nonatomic,readonly,copy) NSArray *teams,*seats,*teamScores;
@property(nonatomic,readonly,copy) NSDictionary *profiles;
@property(nonatomic,readonly,strong) NSDate *updated;
@property(nonatomic,readonly) BOOL receiving,connecting,battleSettled,battleFinished;
@property(nonatomic,strong) NSHashTable *listeners;
- (void)connectRoom:(NSString *)room;
- (void)connectAudienceRoom:(NSString *)room;
- (void)connectAudienceRoom:(NSString *)room anchor:(NSString *)anchor;
- (void)close;
@property(nonatomic,strong) NSURLSession *session,*fetchSession;
@property(nonatomic,strong) NSURLSessionWebSocketTask *socket;
@property(nonatomic,strong) NSURLSessionDataTask *fetchTask;
@property(nonatomic,strong) NSMutableData *fetchData;
@property(nonatomic,strong) NSTimer *heartbeat;
@property(nonatomic,copy) NSString *room,*owner,*status,*webID,*cursor,*internalExt,*visitorID,*audienceAnchor;
@property(nonatomic,strong) NSURL *socketEndpoint;
@property(nonatomic,strong) DyyinLABattleV103 *snapshot;
@property(nonatomic,strong) DyyinLAGiftLedgerV103 *giftLedger;
@property(nonatomic,copy) NSDictionary *audienceScores,*roomScores;
@property(nonatomic) BOOL audienceMode,preparing,socketOpen,fallbackUsed,polling,warming;
@property(nonatomic) uint64_t audienceClock,pkClock;
@property(nonatomic,strong) NSMutableOrderedSet *roomScoreOrder;
@property(nonatomic,strong) NSMutableDictionary *roomScoreTimes;
@property(nonatomic,copy) NSNumber *pkActive;
@property(nonatomic,strong) NSDate *pkUpdated;
@property(nonatomic) NSUInteger generation,revision,socketAttempt,pollTicket,fetchFailures,cursorRevision,fetchCursorRevision,preparationTicket;
@property(nonatomic,strong) NSMutableOrderedSet *messageKeys;
@property(nonatomic,strong) NSMutableDictionary *diagMethodCounts;
@property(nonatomic,copy) NSDictionary *diagRankEvidence;
@property(nonatomic) NSUInteger diagRankFrames,diagGiftFrames,diagGiftRaw,diagGiftMismatch,diagGiftAccepted,diagHourFrames,diagHourScored,diagPKScored,diagGiftReplay;
@property(nonatomic,copy) NSString *diagGiftEvidence,*diagHourEvidence;
@property(nonatomic) BOOL notificationPending;
@property(nonatomic) NSTimeInterval heartbeatInterval,pollInterval,lastManualRetry;
@property(nonatomic,strong) NSDate *nativeUpdated,*httpUpdated;
@property(nonatomic,strong) id credentialObserver,nativeObserver,backgroundObserver;
- (void)consumeMethod:(NSString *)method payload:(NSData *)payload native:(BOOL)native appSchema:(BOOL)appSchema;
@end

// 1.1-54 整点榜/PK分数通用提取：递归扫描嵌套消息，找 user(uid)+同级 varint 分值(>9，非名次占位)。
static void LAExtractScores(NSData *data, NSUInteger depth, NSMutableDictionary *out, NSMutableSet *seen) {
    if (!data.length || depth>6 || out.count>=200) return;
    NSDictionary *fields=DyyinLAProto(data); if (!fields.count) return;
    // 本层：任一 bytes 字段是 user，另一个 varint 字段是分值
    NSString *uid=nil;
    for (NSNumber *f in fields) {
        NSData *b=DyyinLAProtoBytes(fields,f.unsignedIntegerValue);
        if (b.length>4 && b.length<4096) {
            NSDictionary *u=DyyinLAProtoUser(b);
            NSString *cand=DyyinLAIdentifier(u[@"uid"]);
            if (cand && ![cand isEqual:@"111111"]) { uid=cand; break; }
        }
    }
    if (uid) {
        uint64_t best=0;
        for (NSNumber *f in fields) {
            if (f.unsignedIntegerValue==1) continue;
            NSString *v=DyyinLAProtoInteger(fields,f.unsignedIntegerValue);
            uint64_t n=v.length?strtoull(v.UTF8String,NULL,10):0;
            if (n>9 && n<100000000000ULL && n>best) best=n;
        }
        if (best && (!out[uid] || best>strtoull([out[uid] UTF8String],NULL,10)))
            out[uid]=[@(best) stringValue];
    }
    for (NSNumber *f in fields) {
        for (id raw in DyyinLAArray(fields[f])) {
            if ([raw isKindOfClass:NSData.class] && [raw length]>4 && [raw length]<262144) {
                NSString *key=[NSString stringWithFormat:@"%lu:%lu",(unsigned long)depth,(unsigned long)[raw hash]];
                if ([seen containsObject:key]) continue; [seen addObject:key];
                LAExtractScores(raw,depth+1,out,seen);
            }
        }
    }
}
@implementation DyyinLAStreamV103
- (instancetype)init {
    if ((self=[super init])) {
        __weak typeof(self) weak=self;
        self.credentialObserver=[NSNotificationCenter.defaultCenter addObserverForName:DyyinLAWillInvalidateCredentialsNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            [weak close]; weak.status=@"账号或会话已变化，请重新打开详情"; [weak emit];
        }];
        self.backgroundObserver=[NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            [weak close]; weak.status=@"已暂停，返回后可重新连接"; [weak emit];
        }];
    } return self;
}
- (NSString *)battle { return self.snapshot.battle; }
- (NSArray *)teams { return self.snapshot.teams; }
- (NSArray *)seats { return self.snapshot.seats; }
- (NSArray *)teamScores { return self.snapshot.teamScores; }
- (BOOL)battleSettled { return self.snapshot.settled; }
- (BOOL)battleFinished { return self.snapshot.finished; }
- (NSDictionary *)profiles { return self.snapshot.profiles; }
- (NSDate *)updated { return self.snapshot.updated; }
- (BOOL)current {
    return self.room.length && DyyinLAAccountReady() && [self.owner isEqual:DyyinCurrentAccountID() ?: @""] &&
        self.revision==DyyinLACredentialRevision() && UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
}
- (BOOL)receiving { return [self current] && (self.socketOpen || (self.nativeUpdated && self.nativeUpdated.timeIntervalSinceNow>-30) || (self.httpUpdated && self.httpUpdated.timeIntervalSinceNow>-15)); }
- (BOOL)connecting { return self.preparing || (self.socket && !self.socketOpen) || (self.polling && self.fetchTask && !self.fetchFailures && !self.receiving); }
- (void)emit {
    if (self.notificationPending) return;
    self.notificationPending=YES; NSUInteger generation=self.generation; __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (!weak || weak.generation!=generation) return;
        weak.notificationPending=NO; if (weak.changed) weak.changed();
    });
}
- (void)endSocket {
    self.socketAttempt++; self.socketOpen=NO;
    [self.heartbeat invalidate]; self.heartbeat=nil;
    NSURLSessionWebSocketTask *socket=self.socket; self.socket=nil;
    [socket cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
    NSURLSession *session=self.session; self.session=nil; [session invalidateAndCancel];
}
- (void)endFetch {
    [self.fetchTask cancel]; self.fetchTask=nil; self.fetchData=nil;
    NSURLSession *session=self.fetchSession; self.fetchSession=nil; [session invalidateAndCancel];
}
- (void)close {
    self.generation++; self.preparationTicket++; self.pollTicket++; self.polling=NO; self.warming=NO; self.preparing=NO; self.notificationPending=NO;
    [self endFetch]; [self endSocket];
    if (self.nativeObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:self.nativeObserver]; self.nativeObserver=nil; DyyinLANativeObserve(NO);
    }
    self.pkActive=nil; self.pkUpdated=nil; self.pkClock=0; self.roomScoreOrder=nil; self.roomScoreTimes=nil;
    self.giftLedger=nil; self.snapshot=nil; self.messageKeys=nil; self.diagMethodCounts=nil; self.diagRankEvidence=nil; self.diagRankFrames=0; self.diagGiftFrames=0; self.diagGiftRaw=0; self.diagGiftMismatch=0; self.diagGiftAccepted=0; self.diagGiftEvidence=nil; self.audienceScores=nil; self.roomScores=nil; self.nativeUpdated=nil; self.httpUpdated=nil; self.room=nil; self.visitorID=nil; self.audienceAnchor=nil;
    self.status=@"连接已暂停，点击重新连接";
}
- (void)stop:(NSString *)status { [self close]; self.status=status; [self emit]; }
- (void)connectRoom:(NSString *)room { [self openRoom:room audience:NO]; }
- (void)connectAudienceRoom:(NSString *)room { [self connectAudienceRoom:room anchor:nil]; }
- (void)connectAudienceRoom:(NSString *)room anchor:(NSString *)anchor {
    [self openRoom:room audience:YES]; self.audienceAnchor=DyyinLAIdentifier(anchor); [self mergeAudienceScores];
}
- (void)openRoom:(NSString *)room audience:(BOOL)audience {
    BOOL same=[room isEqual:self.room] && [self current];
    if (same && (self.connecting || self.receiving || self.polling)) {
        NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
        if (self.polling && !self.fetchTask && !self.socket && !self.preparing && now-self.lastManualRetry>=2) {
            self.lastManualRetry=now; self.pollTicket++; [self startFetch];
        } return;
    }
    if (!same) {
        [self close]; self.room=DyyinLAIdentifier(room); self.audienceMode=audience; self.audienceClock=0;
        self.owner=DyyinCurrentAccountID() ?: @""; self.revision=DyyinLACredentialRevision();
        self.snapshot=[DyyinLABattleV103 new]; self.messageKeys=[NSMutableOrderedSet new];
        self.giftLedger=[[DyyinLAGiftLedgerV103 alloc] initWithRoom:self.room];
        self.fallbackUsed=NO; self.fetchFailures=0; self.pollInterval=2; self.cursor=@""; self.internalExt=@""; self.cursorRevision=0;
        self.heartbeatInterval=10;
        self.webID=[NSString stringWithFormat:@"73%017llu",(unsigned long long)(((uint64_t)arc4random()<<32|arc4random())%100000000000000000ULL)];
    }
    if (!self.room) { self.status=@"请确认主播正在直播"; [self emit]; return; }
    if (![self current]) { [self stop:@"直播会话暂不可用，请稍后重试"]; return; }
    NSUInteger generation=self.generation; __weak typeof(self) weak=self;
    if (!self.nativeObserver) {
    self.nativeObserver=[NSNotificationCenter.defaultCenter addObserverForName:DyyinLANativeMessageNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        DyyinLAStreamV103 *push=weak;
        if (!push || push.generation!=generation || ![push current]) return;
        [push consumeMethod:note.userInfo[@"method"] payload:note.userInfo[@"payload"] native:YES appSchema:[note.userInfo[@"appSchema"] boolValue]];
    }];
    DyyinLANativeObserve(YES);
    }
    NSUInteger preparation=++self.preparationTicket;
    self.preparing=YES; self.status=@"正在准备直播会话…"; [self emit];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,32*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (weak.generation==generation && weak.preparationTicket==preparation && weak.preparing) [weak socketFailed:@"连接超时，点击重新连接" retry:NO];
    });
    DyyinLAPrepareSession(^{
        DyyinLAStreamV103 *push=weak; if (!push || push.generation!=generation || push.preparationTicket!=preparation || !push.preparing) return;
        if (![push current]) { [push stop:@"会话已变化，请重新打开详情"]; return; }
        push.visitorID=DyyinLAVisitorID();
        if (!push.visitorID.length) { push.preparing=NO; push.status=@"直播消息暂未就绪，点击重新连接"; [push emit]; return; }
        [push startSocket:[NSURL URLWithString:@"wss://webcast100-ws-web-lf.douyin.com/webcast/im/push/v2/"]];
    });
}
- (NSDictionary *)baseQuery {
    return @{@"app_name":@"douyin_web",@"version_code":@"180800",@"webcast_sdk_version":@"1.0.15",@"update_version_code":@"1.0.15",
        @"compress":@"gzip",@"device_platform":@"web",@"cookie_enabled":@"true",@"browser_language":@"zh-CN",@"browser_platform":@"Win32",
        @"browser_name":@"Mozilla",@"browser_version":@"5.0 (Windows)",@"browser_online":@"true",@"screen_width":@"1920",@"screen_height":@"1080",
        @"tz_name":@"Asia/Shanghai",@"device_id":@"",@"debug":@"false",@"ttwid":self.visitorID ?: @"",
        @"aid":@"6383",@"live_id":@"1",@"did_rule":@"3",@"user_unique_id":self.webID,@"identity":@"audience",
        @"need_persist_msg_count":@"15",@"room_id":self.room,@"cursor":self.cursor ?: @"",@"internal_ext":self.internalExt ?: @""};
}
- (void)startFetch {
    if (self.fetchTask || (!self.polling && !self.warming) || ![self current]) return;
    self.fetchCursorRevision=self.cursorRevision;
    NSURL *endpoint=[NSURL URLWithString:@"https://live.douyin.com/webcast/im/fetch/"];
    NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCache=nil; config.URLCredentialStorage=nil; config.timeoutIntervalForRequest=6; config.timeoutIntervalForResource=8;
    DyyinLAConfigureSession(config,endpoint,NULL);
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"%@?%@",endpoint.absoluteString,LAQueryString([self fetchQuery])]]];
    [request setValue:DyyinLAUA forHTTPHeaderField:@"User-Agent"]; [request setValue:@"https://live.douyin.com/" forHTTPHeaderField:@"Referer"];
    [request setValue:@"application/x-protobuf, application/octet-stream, application/json" forHTTPHeaderField:@"Accept"]; LACookieHeader(request,config,endpoint);
    self.fetchSession=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    self.fetchData=[NSMutableData new]; self.fetchTask=[self.fetchSession dataTaskWithRequest:request];
    if (!self.receiving && !self.snapshot.updated) self.status=@"正在获取直播消息…";
    [self emit]; [self.fetchTask resume];
}
- (NSDictionary *)fetchQuery {
    NSMutableDictionary *query=[self.baseQuery mutableCopy];
    [query addEntriesFromDictionary:@{@"resp_content_type":@"protobuf",@"endpoint":@"live_pc",@"support_wrds":@"1",@"insert_task_id":@"",
        @"live_reason":@"",@"last_rtt":@"2000",@"fetch_rule":@"1",@"msToken":@""}]; return query;
}
- (void)fetchFinished:(NSDictionary *)response {
    BOOL warm=self.warming; self.warming=NO;
    if (response && self.socketOpen && self.fetchCursorRevision!=self.cursorRevision) {

        NSMutableDictionary *kept=[response mutableCopy]; [kept removeObjectsForKeys:@[@"cursor",@"internal_ext"]]; response=kept;
    }
    [self endFetch];
    if (![self current]) { [self stop:@"会话已变化，请重新打开详情"]; return; }
    if (!self.polling && !warm) return;
    if (response) {
        self.httpUpdated=NSDate.date; self.fetchFailures=0; [self consumeEnvelope:response acknowledge:NO];
        self.status=self.snapshot.updated ? self.snapshot.status : @"已接入直播消息，等待本场榜单";
    } else {
        self.fetchFailures++; if (!self.receiving) self.status=self.snapshot.updated ? @"连接暂未恢复，保留最后快照" : @"直播消息暂未返回，正在重试…";
    }
    [self emit];
    if (warm && !self.polling) return;

    NSTimeInterval delay=response ? self.pollInterval : MIN(30,2*(1u<<MIN((NSUInteger)4,self.fetchFailures-1)));
    BOOL reconnect=!response && self.fetchFailures>=3 && self.fetchFailures%3==0;
    NSUInteger generation=self.generation, ticket=++self.pollTicket; __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (weak.generation!=generation || weak.pollTicket!=ticket || !weak.polling) return;
        if (reconnect) [weak startSocket:weak.socketEndpoint ?: [NSURL URLWithString:@"wss://webcast100-ws-web-lf.douyin.com/webcast/im/push/v2/"]];
        else [weak startFetch];
    });
}
- (void)startSocket:(NSURL *)endpoint {
    [self endSocket];
    if (![self current]) { [self stop:@"会话已变化，请重新打开详情"]; return; }
    endpoint=DyyinLAWebSocketEndpoint(endpoint.absoluteString);
    if (!endpoint) { [self socketFailed:@"未取得可用的推送连接，请重试" retry:NO]; return; }
    self.preparing=NO; self.socketEndpoint=endpoint;
    NSURLComponents *scope=[NSURLComponents componentsWithURL:endpoint resolvingAgainstBaseURL:NO]; scope.scheme=@"https";
    NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCache=nil; config.URLCredentialStorage=nil; config.timeoutIntervalForRequest=9;
    DyyinLAConfigureSession(config,scope.URL,NULL);
    NSMutableDictionary *query=[self.baseQuery mutableCopy];
    [query addEntriesFromDictionary:@{@"host":@"https://live.douyin.com",@"endpoint":@"live_pc",@"support_wrds":@"1",@"im_path":@"/webcast/im/fetch/",
        @"insert_task_id":@"",@"live_req_id":@"",@"live_reason":@"",@"heartbeatDuration":@"0",@"signature":LASignSocket(self.room,self.webID)}];
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"%@?%@",endpoint.absoluteString,LAQueryString(query)]]];
    [request setValue:DyyinLAUA forHTTPHeaderField:@"User-Agent"]; [request setValue:@"https://live.douyin.com" forHTTPHeaderField:@"Origin"];
    [request setValue:@"https://live.douyin.com/" forHTTPHeaderField:@"Referer"];
    LACookieHeader(request,config,scope.URL);
    self.session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    self.socket=[self.session webSocketTaskWithRequest:request]; self.socket.maximumMessageSize=4*1024*1024;
    if (!self.snapshot.updated) self.status=self.audienceMode ? @"正在连接观众贡献推送…" : @"正在连接本场 PK 推送…";
    [self emit]; [self.socket resume]; [self receive:self.generation socket:self.socket];
    __weak typeof(self) weak=self; NSUInteger generation=self.generation, attempt=self.socketAttempt;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,9*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (weak.generation==generation && weak.socketAttempt==attempt && !weak.socketOpen && weak.socket)
            [weak socketFailed:@"推送连接超时，点击重新连接" retry:YES];
    });
}
- (void)socketFailed:(NSString *)status retry:(BOOL)retry {
    [self.giftLedger markGap];
    NSURL *previous=self.socketEndpoint;
    [self endFetch]; [self endSocket]; self.warming=NO; self.preparing=NO;
    if (![self current]) { [self stop:@"会话已暂停，请重新打开详情"]; return; }
    if (retry && !self.fallbackUsed) {
        self.fallbackUsed=YES;
        NSString *host=[previous.host isEqual:@"webcast100-ws-web-hl.douyin.com"] ? @"webcast100-ws-web-lf.douyin.com" : @"webcast100-ws-web-hl.douyin.com";
        [self startSocket:[NSURL URLWithString:[NSString stringWithFormat:@"wss://%@/webcast/im/push/v2/",host]]]; return;
    }
    if (!self.visitorID.length) { self.status=status; [self emit]; return; }
    self.polling=YES; self.status=@"正在切换直播消息通道…"; [self startFetch];
    [self emit];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void(^)(NSURLRequest *))done {
    done(nil);
    if (session==self.fetchSession) [self fetchFinished:nil];
    else if (session==self.session) [self socketFailed:@"推送会话未通过校验，点击重新连接" retry:YES];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void(^)(NSURLSessionResponseDisposition))done {
    NSInteger code=[response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
    BOOL ok=session==self.fetchSession && code==200 && response.expectedContentLength<=4*1024*1024;
    done(ok ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
    if (!ok && session==self.fetchSession) [self fetchFinished:nil];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (session!=self.fetchSession) return;
    if (self.fetchData.length+data.length>4*1024*1024) { [self fetchFinished:nil]; return; }
    [self.fetchData appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (session==self.fetchSession) {
        NSDictionary *envelope=!error ? DyyinLADecodeIMResponse(self.fetchData,NO) : nil;
        if (envelope && [self current] && [task.response isKindOfClass:NSHTTPURLResponse.class]) DyyinLAAcceptSiteCookies((id)task.response,self.owner);
        [self fetchFinished:envelope];
    } else if (session==self.session && error) [self socketFailed:@"推送连接未完成，点击重新连接" retry:YES];
}
- (void)startHeartbeat {
    [self.heartbeat invalidate]; __weak typeof(self) weak=self;
    self.heartbeat=[NSTimer timerWithTimeInterval:self.heartbeatInterval repeats:YES block:^(NSTimer *timer) {
        DyyinLAStreamV103 *push=weak;
        if (!push.socketOpen) { [timer invalidate]; return; }
        if (![push current]) { [push stop:@"会话已暂停，请重新连接"]; return; }
        [push send:DyyinLAFrame(@"hb",nil,nil)];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.heartbeat forMode:NSRunLoopCommonModes];
}
- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)task didOpenWithProtocol:(NSString *)protocol {
    if (task!=self.socket || session!=self.session) return;
    if (![self current]) { [self stop:@"会话已暂停，请重新连接"]; return; }
    self.socketOpen=YES; self.polling=NO; self.warming=NO; self.fetchFailures=0; self.fallbackUsed=NO; self.pollTicket++; [self endFetch];
    self.status=self.snapshot.updated ? self.snapshot.status : (self.audienceMode ? @"已连接，等待贡献榜更新" : @"已连接，等待本场 PK 数据");
    [self startHeartbeat]; [self send:DyyinLAFrame(@"hb",nil,nil)]; [self emit];

    if (!self.snapshot.updated && !self.roomScores.count) { self.warming=YES; [self startFetch]; }
}
- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)task didCloseWithCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    if (task==self.socket && session==self.session) [self socketFailed:@"推送已断开，点击重新连接" retry:YES];
}
- (void)send:(NSData *)data {
    if (!self.socket || !data.length) return;
    NSUInteger generation=self.generation; NSURLSessionWebSocketTask *socket=self.socket; __weak typeof(self) weak=self;
    [socket sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithData:data] completionHandler:^(NSError *error) {
        if (error) dispatch_async(dispatch_get_main_queue(),^{
            if (weak.generation==generation && weak.socket==socket) [weak socketFailed:@"推送连接中断，点击重新连接" retry:YES];
        });
    }];
}
- (void)receive:(NSUInteger)generation socket:(NSURLSessionWebSocketTask *)socket {
    __weak typeof(self) weak=self;
    [socket receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message,NSError *error) {
        dispatch_async(dispatch_get_main_queue(),^{
            DyyinLAStreamV103 *push=weak; if (!push || push.generation!=generation || push.socket!=socket) return;
            if (![push current]) { [push stop:@"账号或会话已变化，请重新打开详情"]; return; }
            if (error) { [push socketFailed:@"推送连接中断，点击重新连接" retry:YES]; return; }
            if (message.type==NSURLSessionWebSocketMessageTypeData) [push consume:message.data];
            if (push.generation==generation && push.socket==socket) [push receive:generation socket:socket];
        });
    }];
}
- (void)consume:(NSData *)data {
    NSDictionary *response=DyyinLADecodeIMResponse(data,YES);
    if (response) [self consumeEnvelope:response acknowledge:YES];
}
- (void)consumeEnvelope:(NSDictionary *)response acknowledge:(BOOL)acknowledge {
    if (![self current]) return;
    if ([response[@"cursor"] length] || [response[@"internal_ext"] length]) self.cursorRevision++;
    if ([response[@"cursor"] length]) self.cursor=response[@"cursor"];
    if ([response[@"internal_ext"] length]) self.internalExt=response[@"internal_ext"];
    if (acknowledge && [response[@"ack_log"] length]) {
        unsigned long long log=strtoull([response[@"ack_log"] UTF8String],NULL,10);
        [self send:DyyinLAFrame(@"ack",@(log),response[@"ack_payload"])];
    }
    double interval=[response[@"fetch_interval"] doubleValue]; if (interval>120) interval/=1000;
    if (interval>0) self.pollInterval=MAX(2,MIN(10,interval));
    double heartbeat=[response[@"heartbeat"] doubleValue]; if (heartbeat>120 && heartbeat<=120000) heartbeat/=1000;
    if (heartbeat>=5 && heartbeat<=30 && heartbeat!=self.heartbeatInterval) {
        self.heartbeatInterval=heartbeat; if (self.socketOpen) [self startHeartbeat];
    }
    for (NSDictionary *message in response[@"messages"]) [self consumeMethod:message[@"method"] payload:message[@"payload"] native:NO];
}
- (void)consumeMethod:(NSString *)method payload:(NSData *)payload native:(BOOL)native {
    [self consumeMethod:method payload:payload native:native appSchema:NO];
}
- (void)consumeMethod:(NSString *)method payload:(NSData *)payload native:(BOOL)native appSchema:(BOOL)appSchema {
    if (![self current] || ![method isKindOfClass:NSString.class]) return;
    payload=DyyinLAInflate(payload);
    NSDictionary *fields=DyyinLAProto(payload), *common=DyyinLAProto(DyyinLAProtoBytes(fields,1));
    BOOL giftLike=[method containsString:@"Gift"];
    if (giftLike) {
        // 原始计数在房间过滤之前：区分“没人送礼”与“礼物帧被过滤漏记”。
        self.diagGiftRaw++;
        NSString *giftRoom=DyyinLAIdentifier(DyyinLAProtoInteger(common,3));
        self.diagGiftEvidence=[NSString stringWithFormat:@"method=%@ native=%d payload=%lu commonRoom=%@ roomMatch=%d fields=%@",
            method,native,(unsigned long)payload.length,
            giftRoom.length?[NSString stringWithFormat:@"len%lu..%@",(unsigned long)giftRoom.length,giftRoom.length>=2?[giftRoom substringFromIndex:giftRoom.length-2]:giftRoom]:@"无",
            [giftRoom isEqual:self.room],
            [[fields.allKeys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]];
    }
    if (![DyyinLAIdentifier(DyyinLAProtoInteger(common,3)) isEqual:self.room]) { if (giftLike) self.diagGiftMismatch++; return; }
    if (!self.diagMethodCounts) self.diagMethodCounts=[NSMutableDictionary new];
    self.diagMethodCounts[method]=@([self.diagMethodCounts[method] unsignedIntegerValue]+1);
    BOOL hadNative=self.nativeUpdated!=nil, changed=NO;
    if (native) self.nativeUpdated=NSDate.date;
    NSString *messageID=DyyinLAIdentifier(DyyinLAProtoInteger(common,2));
    if (messageID) {
        unsigned char hash[16]; CC_MD5(payload.bytes,(CC_LONG)payload.length,hash);
        NSMutableString *key=[NSMutableString stringWithFormat:@"%@:%@:%d:",method,messageID,appSchema];
        for (unsigned i=0;i<16;i++) [key appendFormat:@"%02x",hash[i]];
        if ([self.messageKeys containsObject:key]) { if (native && !hadNative) [self emit]; return; }
        [self.messageKeys addObject:key]; if (self.messageKeys.count>1024) [self.messageKeys removeObjectAtIndex:0];
    }
    if ([method isEqual:@"WebcastBattleStatusMessage"]) {
        NSString *state=DyyinLAProtoInteger(fields,4);
        uint64_t clock=strtoull(DyyinLAProtoInteger(common,4).UTF8String,NULL,10);
        if (clock<100000000000ULL) clock*=1000;
        if (clock>self.pkClock && DyyinLAIdentifier(DyyinLAProtoInteger(fields,2)) && [@[@"1",@"2",@"3",@"4",@"5"] containsObject:state]) {
            uint64_t end=strtoull(DyyinLAProtoInteger(fields,9).UTF8String,NULL,10);
            uint64_t start=strtoull(DyyinLAProtoInteger(fields,8).UTF8String,NULL,10);
            uint64_t duration=strtoull(DyyinLAProtoInteger(fields,6).UTF8String,NULL,10);
            if (end && end<100000000000ULL) end*=1000;
            if (start && start<100000000000ULL) start*=1000;
            if (!end && start && duration && duration<=86400) end=start+duration*1000;
            BOOL expired=end && end<=(uint64_t)(NSDate.date.timeIntervalSince1970*1000);
            self.pkClock=clock; self.pkActive=@([state isEqual:@"1"] && !expired); self.pkUpdated=NSDate.date; changed=YES;
        }
    }
    if ([method isEqual:@"WebcastGiftMessage"]) {
        self.diagGiftFrames++;
        uint64_t giftClock=strtoull(DyyinLAProtoInteger(common,4).UTF8String,NULL,10);
        if (giftClock && giftClock<100000000000ULL) giftClock*=1000;
        if (giftClock && self.giftLedger.startedAt && giftClock<(uint64_t)(self.giftLedger.startedAt.timeIntervalSince1970*1000)-5000) self.diagGiftReplay++;
        changed=[self.giftLedger consumePayload:payload];
        if (changed) self.diagGiftAccepted++;
    } else if ([method isEqual:@"WebcastRoomRankMessage"]) {
        self.diagRankFrames++;
        self.diagRankEvidence=DyyinLARankFrameEvidence(payload);
        uint64_t frameClock=0;
        NSDictionary *scores=DyyinLARoomContributionFrameForSchema(payload,self.room,&frameClock,appSchema);
        if (scores) {
            self.audienceClock=MAX(self.audienceClock,frameClock);
            NSMutableDictionary *merged=[self.roomScores mutableCopy] ?: [NSMutableDictionary new];
            if (!self.roomScoreOrder) self.roomScoreOrder=[NSMutableOrderedSet new];
            if (!self.roomScoreTimes) self.roomScoreTimes=[NSMutableDictionary new];
            for (NSString *uid in scores) {
                if (self.roomScoreTimes[uid] && [self.roomScoreTimes[uid] unsignedLongLongValue]>=frameClock) continue;
                self.roomScoreTimes[uid]=@(frameClock);
                merged[uid]=scores[uid]; [self.roomScoreOrder removeObject:uid]; [self.roomScoreOrder addObject:uid];
            }
            while (self.roomScoreOrder.count>2000) { [merged removeObjectForKey:self.roomScoreOrder.firstObject]; [self.roomScoreTimes removeObjectForKey:self.roomScoreOrder.firstObject]; [self.roomScoreOrder removeObjectAtIndex:0]; }
            changed=![merged isEqual:self.roomScores]; self.roomScores=merged;
        }
        if (changed && self.audienceMode) self.status=[self roomRankStatus];
    } else if ([method containsString:@"RanklistHour"] || [method containsString:@"HourRank"] ||
               [method isEqual:@"WebcastLinkerContributeMessage"] || [method containsString:@"BattleScore"] || [method containsString:@"LinkMicScore"]) {
        BOOL hour=[method containsString:@"Hour"];
        if (hour) self.diagHourFrames++;
        NSMutableDictionary *found=[NSMutableDictionary new];
        LAExtractScores(payload,0,found,[NSMutableSet new]);
        self.diagHourEvidence=[NSString stringWithFormat:@"method=%@ payload=%lu 提取分值行=%lu",method,(unsigned long)payload.length,(unsigned long)found.count];
        if (found.count) {
            NSMutableDictionary *merged=[self.roomScores mutableCopy] ?: [NSMutableDictionary new];
            for (NSString *uid in found) {
                if ([merged[uid][@"hidden"] boolValue]) continue;
                merged[uid]=@{@"uid":uid,@"score":found[uid],@"hidden":@NO,
                    @"source":hour?@"hour_rank":@"pk_contribution",@"sourceLabel":hour?@"整点榜":@"本场PK"};
            }
            changed=![merged isEqual:self.roomScores]; self.roomScores=merged;
            if (hour) self.diagHourScored=found.count; else self.diagPKScored=found.count;
            if (changed && self.audienceMode) self.status=hour?@"整点榜真实贡献值已接入":@"PK真实贡献值已接入";
        }
    } else if ([self.snapshot consume:method payload:payload room:self.room]) {

        BOOL webSeats=[method isEqual:@"LinkMicMethod"] || [method isEqual:@"WebcastLinkMicMethod"];
        BOOL webFinish=[method isEqual:@"WebcastLinkMicBattleFinishMethod"] || [method isEqual:@"WebcastLinkMicBattleFinish"];
        BOOL armies=([method isEqual:@"WebcastLinkMicArmiesMethod"] || [method isEqual:@"WebcastLinkMicArmiesMessage"]) &&
             self.snapshot.seats.count && self.snapshot.updated && !self.snapshot.finished;
        if ([method isEqual:@"WebcastLinkmicTeamfightMessage"] || [method isEqual:@"WebcastLinkmicTeamfightScoreMessage"] ||
            armies || (webSeats && self.snapshot.battle.length && self.snapshot.seats.count>=2 && self.snapshot.updated && !self.snapshot.finished) ||
            (webFinish && self.snapshot.battle.length && self.snapshot.settled)) {
            uint64_t clock=strtoull(DyyinLAProtoInteger(common,4).UTF8String,NULL,10);
            if (clock<100000000000ULL) clock*=1000;
            if (clock && clock>=self.pkClock && self.snapshot.battle.length) {
                self.pkClock=clock; self.pkActive=@(!self.snapshot.finished && !self.snapshot.settled); self.pkUpdated=NSDate.date;
            }
        }
        self.status=self.snapshot.status; changed=YES;
    }
    if (changed) [self mergeAudienceScores];
    if (native && !hadNative && !changed && !self.socketOpen) self.status=@"已接入当前房间消息，等待本场榜单";
    if (changed || (native && !hadNative)) [self emit];
}
- (NSString *)roomRankStatus {
    for (NSDictionary *row in self.roomScores.allValues)
        if (![row[@"hidden"] boolValue] && [row[@"score"] length]) return @"正在接收本场精确贡献值";
    return @"已收到本场名次，贡献值未公开";
}
- (NSString *)diagnosticSummary {
    NSMutableArray *methods=[NSMutableArray new];
    NSArray *names=[self.diagMethodCounts.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){
        NSUInteger x=[self.diagMethodCounts[a] unsignedIntegerValue],y=[self.diagMethodCounts[b] unsignedIntegerValue];
        return x==y ? [a compare:b] : (x>y ? NSOrderedAscending : NSOrderedDescending); }];
    for (NSString *name in names) { [methods addObject:[NSString stringWithFormat:@"%@×%@",name,self.diagMethodCounts[name]]]; if (methods.count>=20) break; }
    NSUInteger scored=0; for (NSDictionary *row in self.roomScores.allValues) if ([row[@"score"] length]) scored++;
    return [[[NSString stringWithFormat:@"push receiving=%d connecting=%d socketOpen=%d nativeUpdated=%@\npush消息类型: %@\nWebcastRoomRankMessage帧=%lu 礼物帧=%lu roomScores=%lu 有分值=%lu\n最近rank帧证据: %@\n本地礼物账本行=%lu incomplete=%d",
        self.receiving,self.connecting,self.socketOpen,self.nativeUpdated ?: @"无",
        methods.count ? [methods componentsJoinedByString:@", "] : @"无",
        (unsigned long)self.diagRankFrames,(unsigned long)self.diagGiftFrames,(unsigned long)self.roomScores.count,(unsigned long)scored,
        self.diagRankEvidence ?: @"无",(unsigned long)self.giftLedger.rows.count,self.giftLedger.incomplete]
        stringByAppendingFormat:@"\n礼物原始帧=%lu 房间不匹配=%lu 入账=%lu 最近礼物证据: %@ 账本起始=%@",
        (unsigned long)self.diagGiftRaw,(unsigned long)self.diagGiftMismatch,(unsigned long)self.diagGiftAccepted,
        self.diagGiftEvidence ?: @"无（期间无礼物消息到达）",self.giftLedger.startedAt ?: @"无"]
        stringByAppendingFormat:@"\n【贡献值新路】整点榜帧=%lu 整点分值行=%lu PK分值行=%lu 礼物回放帧=%lu 最近整点/PK证据: %@",
        (unsigned long)self.diagHourFrames,(unsigned long)self.diagHourScored,(unsigned long)self.diagPKScored,(unsigned long)self.diagGiftReplay,
        self.diagHourEvidence ?: @"无（未收到整点榜/PK分数消息）"];
}
- (NSDictionary *)scoresForAudienceAnchor:(NSString *)anchor {
    NSDictionary *contributions=anchor.length ? [self.snapshot contributionIndexForAnchor:anchor] : nil;
    NSMutableDictionary *index=[contributions mutableCopy] ?: [NSMutableDictionary new];
    for (NSString *uid in self.roomScores) {
        NSDictionary *room=self.roomScores[uid];
        if ([room[@"hidden"] boolValue] || [room[@"score"] length] || ![index[uid][@"score"] length]) index[uid]=room;
    }
    return index.count ? index : nil;
}
- (void)mergeAudienceScores {
    self.audienceScores=[self scoresForAudienceAnchor:self.audienceAnchor];
}
- (void)dealloc {
    for (id observer in @[_credentialObserver ?: NSNull.null,_backgroundObserver ?: NSNull.null,_nativeObserver ?: NSNull.null])
        if (observer!=NSNull.null) [NSNotificationCenter.defaultCenter removeObserver:observer];
    if (_nativeObserver) DyyinLANativeObserve(NO);
    [_heartbeat invalidate]; [_fetchTask cancel]; [_fetchSession invalidateAndCancel];
    [_socket cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil]; [_session invalidateAndCancel];
}
@end

static NSMapTable<NSString *,DyyinLAStreamV103 *> *LAStreams;
@interface DyyinLAPushV103 ()
@property(nonatomic,strong) DyyinLAStreamV103 *stream;
@property(nonatomic,copy) NSString *audienceAnchor;
@property(nonatomic) BOOL audienceMode;
@end
@implementation DyyinLAPushV103
- (NSString *)status {
    if (self.audienceMode && self.stream.roomScores.count && self.stream.receiving) return [self.stream roomRankStatus];
    return self.stream.status ?: @"连接已暂停，点击重新连接";
}
- (NSString *)battle { return self.stream.battle; }
- (NSArray *)teams { return self.stream.teams; }
- (NSArray *)seats { return self.stream.seats; }
- (NSArray *)teamScores { return self.stream.teamScores; }
- (BOOL)battleSettled { return self.stream.battleSettled; }
- (BOOL)battleFinished { return self.stream.battleFinished; }
- (NSNumber *)pkActive { return self.stream.pkActive; }
- (NSDate *)pkUpdated { return self.stream.pkUpdated; }
- (NSDictionary *)profiles { return self.stream.profiles; }
- (DyyinLAGiftLedgerV103 *)giftLedger { return self.stream.giftLedger; }
- (NSString *)diagnosticSummary { return self.stream ? self.stream.diagnosticSummary : @"push未连接"; }
- (NSDate *)updated { return self.stream.updated; }
- (BOOL)receiving { return self.stream.receiving; }
- (BOOL)connecting { return self.stream.connecting; }
- (NSDictionary *)audienceScores {
    return [self.stream scoresForAudienceAnchor:self.audienceAnchor];
}
- (void)connectRoom:(NSString *)room { self.audienceMode=NO; self.audienceAnchor=nil; [self subscribeRoom:room]; }
- (void)connectAudienceRoom:(NSString *)room { [self connectAudienceRoom:room anchor:nil]; }
- (void)connectAudienceRoom:(NSString *)room anchor:(NSString *)anchor {
    self.audienceMode=YES; self.audienceAnchor=DyyinLAIdentifier(anchor); [self subscribeRoom:room];
}
- (void)subscribeRoom:(NSString *)room {
    NSString *rid=DyyinLAIdentifier(room);
    if (rid && [self.stream.room isEqual:rid] && [self.stream current]) {
        [self.stream openRoom:rid audience:self.audienceMode]; [self.stream emit]; return;
    }
    NSString *anchor=self.audienceAnchor; BOOL audience=self.audienceMode; [self close];
    self.audienceAnchor=anchor; self.audienceMode=audience;
    if (!rid) return;
    if (!LAStreams) LAStreams=[NSMapTable strongToWeakObjectsMapTable];
    NSString *key=[NSString stringWithFormat:@"%@:%lu:%@",DyyinCurrentAccountID() ?: @"",(unsigned long)DyyinLACredentialRevision(),rid];
    DyyinLAStreamV103 *stream=[LAStreams objectForKey:key];
    if (!stream || ![stream current]) {
        stream=[DyyinLAStreamV103 new]; stream.listeners=[NSHashTable weakObjectsHashTable];
        __weak DyyinLAStreamV103 *weak=stream;
        stream.changed=^{ for (DyyinLAPushV103 *listener in weak.listeners.allObjects) if (listener.changed) listener.changed(); };
        [LAStreams setObject:stream forKey:key];
    }
    self.stream=stream; [stream.listeners addObject:self];
    [stream openRoom:rid audience:audience]; [stream emit];
}
- (void)close {
    DyyinLAStreamV103 *stream=self.stream; self.stream=nil; self.audienceAnchor=nil;
    [stream.listeners removeObject:self]; if (stream && !stream.listeners.count) [stream close];
}
- (void)dealloc {
    [_stream.listeners removeObject:self]; if (_stream && !_stream.listeners.count) [_stream close];
}
@end

@interface DyyinLAPKMonitorV103 ()
@property(nonatomic,strong) NSMutableDictionary<NSString *,DyyinLAPushV103 *> *connections;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSNumber *> *startedAt,*receivingAt,*checkedAt;
@end
@implementation DyyinLAPKMonitorV103
- (instancetype)init {
    if ((self=[super init])) {
        _connections=[NSMutableDictionary new]; _startedAt=[NSMutableDictionary new];
        _receivingAt=[NSMutableDictionary new]; _checkedAt=[NSMutableDictionary new];
    } return self;
}
- (void)finishRoom:(NSString *)room active:(NSNumber *)active {
    DyyinLAPushV103 *push=self.connections[room]; if (!push) return;
    push.changed=nil; [push close]; [self.connections removeObjectForKey:room];
    [self.startedAt removeObjectForKey:room]; [self.receivingAt removeObjectForKey:room];
    self.checkedAt[room]=@(NSProcessInfo.processInfo.systemUptime);

    if (self.changed && active) self.changed(room,@{@"pkActive":active,@"pkChecked":@(NSDate.date.timeIntervalSince1970)});
}
- (void)inspectRoom:(NSString *)room {
    DyyinLAPushV103 *push=self.connections[room]; if (!push) return;
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if (push.pkActive && push.pkUpdated && push.pkUpdated.timeIntervalSinceNow>=-15) { [self finishRoom:room active:push.pkActive]; return; }
    if (push.receiving && !self.receivingAt[room]) self.receivingAt[room]=@(now);

    if ((self.receivingAt[room] && now-[self.receivingAt[room] doubleValue]>=5) || now-[self.startedAt[room] doubleValue]>=15)
        [self finishRoom:room active:nil];
}
- (void)updateRooms:(NSArray<NSString *> *)rooms {
    NSMutableOrderedSet *wanted=[NSMutableOrderedSet new];
    for (id value in rooms) { NSString *room=DyyinLAIdentifier(value); if (room) [wanted addObject:room]; if (wanted.count>=101) break; }
    for (NSString *room in self.connections.allKeys) {
        if (![wanted containsObject:room]) {
            DyyinLAPushV103 *push=self.connections[room]; push.changed=nil; [push close];
            [self.connections removeObjectForKey:room]; [self.startedAt removeObjectForKey:room]; [self.receivingAt removeObjectForKey:room];
        } else [self inspectRoom:room];
    }
    for (NSString *room in self.checkedAt.allKeys) if (![wanted containsObject:room]) [self.checkedAt removeObjectForKey:room];
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    for (NSString *room in wanted) {
        if (self.connections.count>=3) break;
        if (self.connections[room] || (self.checkedAt[room] && now-[self.checkedAt[room] doubleValue]<30)) continue;
        DyyinLAPushV103 *push=[DyyinLAPushV103 new]; self.connections[room]=push; self.startedAt[room]=@(now);
        __weak typeof(self) weak=self; __weak DyyinLAPushV103 *connection=push;
        push.changed=^{ if (weak.connections[room]==connection) [weak inspectRoom:room]; };
        [push connectRoom:room];
    }
}
- (void)refresh { [self.checkedAt removeAllObjects]; }
- (void)stop {
    for (DyyinLAPushV103 *push in self.connections.allValues) { push.changed=nil; [push close]; }
    [self.connections removeAllObjects]; [self.startedAt removeAllObjects]; [self.receivingAt removeAllObjects]; [self.checkedAt removeAllObjects];
}
- (void)dealloc { for (DyyinLAPushV103 *push in _connections.allValues) { push.changed=nil; [push close]; } }
@end
