// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansWeb.h"
#import "DyyinFansPrivate.h"
#import "DyyinFansSigner.h"
#import "DyyinWebSignature.h"
#import <JavaScriptCore/JavaScriptCore.h>

NSString *DyyinWebQuerySignature(NSString *query, NSString *userAgent) {
    JSContext *context = [JSContext new]; [context evaluateScript:DyyinFansSignerSource()];
    JSValue *value = [context[DyyinFansPrivate(DyyinFansSignatureFunction)] callWithArguments:@[query,userAgent]];
    return !context.exception && value.isString ? value.toString : nil;
}
static NSString *const DyyinFansWebUA = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/135.0.0.0 Safari/537.36";
static NSDictionary *DyyinFansWebCookieValues(void) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];

    for (NSString *origin in @[[DyyinFansPrivate(DyyinFansNativeOrigin) stringByAppendingString:@"/"], [DyyinFansPrivate(DyyinFansAppOrigin) stringByAppendingString:@"/"], [DyyinFansPrivate(DyyinFansWebOrigin) stringByAppendingString:@"/"], [DyyinFansPrivate(DyyinFansLiveOrigin) stringByAppendingString:@"/"]]) {
        for (NSHTTPCookie *cookie in [NSHTTPCookieStorage.sharedHTTPCookieStorage cookiesForURL:[NSURL URLWithString:origin]]) {
            if (cookie.expiresDate && [cookie.expiresDate timeIntervalSinceNow] <= 0) continue;
            values[cookie.name] = cookie.value;
        }
    }
    if (![values[@"sessionid"] length] && ![values[@"sessionid_ss"] length]) return @{};
    return values;
}
static NSString *DyyinFansWebCookie(void) {
    NSDictionary *values = DyyinFansWebCookieValues();
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSString *name in [values.allKeys sortedArrayUsingSelector:@selector(compare:)]) [pairs addObject:[NSString stringWithFormat:@"%@=%@",name,values[name]]];
    return [pairs componentsJoinedByString:@"; "];
}
BOOL DyyinFansWebConnected(void) { return DyyinFansWebCookie().length > 0; }
static NSString *DyyinFansEncode(NSString *text) {
    return [[text stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789*-._"]] stringByReplacingOccurrencesOfString:@"%20" withString:@"+"];
}
// msToken 稳定化：每请求随机新 token 等于每请求换一台新电脑，是异地登录风控主因之一；
// 但优先用 Cookie 自带 msToken 后真机 t0 全打码（上一版随机 token 时 t0 未打码100/100），
// 疑似 App 的 msToken 与桌面网页指纹不匹配被降级脱敏。取舍：稳定自生成一个 token 持久化复用
// （同一台"电脑"、不换设备防异地），不用 Cookie 里的；t0 全打码时冷却轮换一次（见下）。
static NSString *DyyinFansWebGenerateMSToken(void) {
    NSString *alphabet = @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789="; NSMutableString *token = [NSMutableString string];
    for (NSUInteger i=0;i<107;i++) [token appendFormat:@"%C",[alphabet characterAtIndex:arc4random_uniform((uint32_t)alphabet.length)]];
    return token;
}
static NSString *const DyyinFansWebMSTokenKey = @"dyyin.webMSToken.v1";
static NSString *const DyyinFansWebMSTokenOverrideKey = @"dyyin.webMSTokenOverride.v1";
static NSString *const DyyinFansWebMSTokenRotatedAtKey = @"dyyin.webMSTokenRotatedAt.v1";
static NSString *DyyinFansWebMSTokenSourceValue = @"稳定自生成";
NSString *DyyinFansWebMSTokenSource(void) {
    @synchronized (DyyinFansWebClient.class) {
        if ([DyyinPreferences() boolForKey:DyyinFansWebMSTokenOverrideKey]) return @"轮换后稳定自生成";
        return DyyinFansWebMSTokenSourceValue;
    }
}
static NSString *DyyinFansWebMSToken(void) {
    @synchronized (DyyinFansWebClient.class) {
        NSUserDefaults *prefs = DyyinPreferences();
        NSString *saved = [prefs stringForKey:DyyinFansWebMSTokenKey];
        if (saved.length >= 80) return saved;
        NSString *token = DyyinFansWebGenerateMSToken();
        [prefs setObject:token forKey:DyyinFansWebMSTokenKey];
        return token;
    }
}
static void DyyinFansWebRotateMSToken(void) {
    @synchronized (DyyinFansWebClient.class) {
        NSUserDefaults *prefs = DyyinPreferences();
        [prefs setObject:DyyinFansWebGenerateMSToken() forKey:DyyinFansWebMSTokenKey];
        [prefs setBool:YES forKey:DyyinFansWebMSTokenOverrideKey];
        [prefs setDouble:NSDate.date.timeIntervalSince1970 forKey:DyyinFansWebMSTokenRotatedAtKey];
    }
}
BOOL DyyinFansWebRotateMSTokenForMasked(void) {
    @synchronized (DyyinFansWebClient.class) {
        NSTimeInterval last = [DyyinPreferences() doubleForKey:DyyinFansWebMSTokenRotatedAtKey];
        if (last > 0 && NSDate.date.timeIntervalSince1970 - last < 1800) return NO;
    }
    DyyinFansWebRotateMSToken();
    return YES;
}
// 登录冲突/风控停机：撞上就停本轮 web 请求一段冷却时间，不重试风暴。只存停因与截止时间，不存任何 token/Cookie。
static NSString *const DyyinFansWebRiskUntilKey = @"dyyin.webRiskUntil.v1";
static NSString *const DyyinFansWebRiskReasonKey = @"dyyin.webRiskReason.v1";
static NSInteger DyyinFansWebConsecutiveAuth = 0;
static NSInteger DyyinFansWebConsecutiveRate = 0;
NSString *DyyinFansWebRiskReason(void) {
    @synchronized (DyyinFansWebClient.class) {
        NSUserDefaults *prefs = DyyinPreferences();
        NSTimeInterval until = [prefs doubleForKey:DyyinFansWebRiskUntilKey];
        if (until <= NSDate.date.timeIntervalSince1970) {
            if (until > 0) { [prefs removeObjectForKey:DyyinFansWebRiskUntilKey]; [prefs removeObjectForKey:DyyinFansWebRiskReasonKey]; }
            return nil;
        }
        NSString *reason = [prefs stringForKey:DyyinFansWebRiskReasonKey];
        return reason.length ? reason : @"登录冲突/风控";
    }
}
NSTimeInterval DyyinFansWebRiskUntil(void) {
    @synchronized (DyyinFansWebClient.class) {
        NSTimeInterval until = [DyyinPreferences() doubleForKey:DyyinFansWebRiskUntilKey];
        return until > NSDate.date.timeIntervalSince1970 ? until : 0;
    }
}
static void DyyinFansWebStopForRisk(NSString *reason, NSTimeInterval cooldown) {
    @synchronized (DyyinFansWebClient.class) {
        NSUserDefaults *prefs = DyyinPreferences();
        [prefs setDouble:NSDate.date.timeIntervalSince1970 + cooldown forKey:DyyinFansWebRiskUntilKey];
        [prefs setObject:reason forKey:DyyinFansWebRiskReasonKey];
    }
}
static void DyyinFansWebNoteStatus(NSInteger status) {
    @synchronized (DyyinFansWebClient.class) {
        if (status == 0) { DyyinFansWebConsecutiveAuth = 0; DyyinFansWebConsecutiveRate = 0; return; }
        if (status == 20003) {
            // 第一次 20003 先轮换一次 msToken 让调用方重试；连续第二次判定登录冲突/风控，停机冷却。
            if (++DyyinFansWebConsecutiveAuth == 1) DyyinFansWebRotateMSToken();
            else DyyinFansWebStopForRisk(@"登录冲突/签名被拒（20003 连续）", 600);
            return;
        }
        if (status == 8 || status == 1001 || status == -1011 || status == -1012 || status == 401) {
            DyyinFansWebStopForRisk([NSString stringWithFormat:@"登录冲突（状态码 %ld）", (long)status], 600);
            return;
        }
        if (status == 10001 || status == 10011 || status == 429) {
            if (++DyyinFansWebConsecutiveRate >= 3) DyyinFansWebStopForRisk(@"接口风控限流（连续限流）", 300);
            return;
        }
    }
}
static void DyyinFansWebGateRelease(NSUInteger token);
@interface DyyinFansWebClient () <NSURLSessionDataDelegate>
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, strong) NSURLSessionDataTask *task;
@property(nonatomic, strong) NSMutableData *data;
@property(nonatomic, copy) DyyinFansWebReply completion;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL rawResponse; // getLivePath: status_code 非 0 也原样返回 JSON
@property(nonatomic) NSUInteger maxBytes;
@property(nonatomic) NSUInteger gateToken;
@end
@implementation DyyinFansWebClient
- (instancetype)init {
    if ((self = [super init])) _priority = DyyinFansWebPriorityNormal;
    return self;
}
- (void)releaseGate {
    NSUInteger token = 0;
    @synchronized (self) { token = self.gateToken; self.gateToken = 0; }
    if (token) DyyinFansWebGateRelease(token);
}
- (void)cancel {
    self.generation++; self.completion = nil; self.rawResponse = NO; self.maxBytes = 0; [self.session invalidateAndCancel]; self.session = nil; self.task = nil; self.data = nil; [self releaseGate];
}
- (void)finish:(id)value error:(NSError *)error {
    DyyinFansWebReply completion = self.completion; [self cancel]; if (completion) completion(value,error);
}
- (void)requestURLInternal:(NSString *)url origin:(NSString *)origin cookie:(NSString *)cookie quick:(BOOL)quick {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.HTTPCookieStorage = nil; config.URLCache = nil; config.timeoutIntervalForRequest = quick ? 6 : 12; config.timeoutIntervalForResource = quick ? 8 : 15;
    self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    if (cookie.length) [request setValue:cookie forHTTPHeaderField:@"Cookie"];
    [request setValue:DyyinFansWebUA forHTTPHeaderField:@"User-Agent"]; [request setValue:[origin stringByAppendingString:@"/"] forHTTPHeaderField:@"Referer"];
    [request setValue:@"application/json, text/plain, */*" forHTTPHeaderField:@"Accept"]; [request setValue:@"zh-CN,zh;q=0.9" forHTTPHeaderField:@"Accept-Language"];
    self.data = [NSMutableData data]; self.task = [self.session dataTaskWithRequest:request]; [self.task resume];
}
// 全局串行限速优先队列：所有 web 请求共用，同时只跑一个、两次开始间隔至少约 1.2 秒，
// 禁止多链并行打 web 触发异地登录风控。排队按优先级（真名/房管探针 > 扩容深分页 > 名册分页），
// 同级先到先跑；名册几十页不会把进房/t0 探针堵在后面。只是变慢/换序，不丢请求。
static dispatch_queue_t DyyinFansWebGateQueue(void) {
    static dispatch_queue_t queue = nil; static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("dyyin.fansweb.gate", DISPATCH_QUEUE_SERIAL); });
    return queue;
}
static NSMutableArray *DyyinFansWebGatePending = nil;
static BOOL DyyinFansWebGateRunning = NO;
static BOOL DyyinFansWebGateSchedulePending = NO;
static NSUInteger DyyinFansWebGateRunningToken = 0;
static NSString *DyyinFansWebGateRunningLabel = nil;
static NSDate *DyyinFansWebGateLastStart = nil;
static NSUInteger DyyinFansWebGateSeq = 0;
static void DyyinFansWebGateSchedule(void); // 前置声明
static void DyyinFansWebGateRelease(NSUInteger token) {
    dispatch_async(DyyinFansWebGateQueue(), ^{
        if (!DyyinFansWebGateRunning || DyyinFansWebGateRunningToken != token) return;
        DyyinFansWebGateRunning = NO; DyyinFansWebGateRunningToken = 0; DyyinFansWebGateRunningLabel = nil;
        DyyinFansWebGateSchedule();
    });
}
NSString *DyyinFansWebQueueSummary(void) {
    __block NSString *summary = @"";
    dispatch_sync(DyyinFansWebGateQueue(), ^{
        NSInteger crit = 0, high = 0, normal = 0, low = 0;
        for (NSDictionary *e in DyyinFansWebGatePending ?: @[]) {
            switch ([e[@"priority"] integerValue]) {
                case DyyinFansWebPriorityCritical: crit++; break;
                case DyyinFansWebPriorityHigh: high++; break;
                case DyyinFansWebPriorityLow: low++; break;
                default: normal++; break;
            }
        }
        summary = [NSString stringWithFormat:@"正在跑:%@ 排队 探针%ld 扩容%ld 普通%ld 名册%ld",
            DyyinFansWebGateRunning ? (DyyinFansWebGateRunningLabel.length ? DyyinFansWebGateRunningLabel : @"web请求") : @"无",
            (long)crit, (long)high, (long)normal, (long)low];
    });
    return summary;
}
static void DyyinFansWebGateSchedule(void) {
    // 只能在 gate 队列上调用
    if (DyyinFansWebGateRunning || !DyyinFansWebGatePending.count) return;
    NSTimeInterval wait = DyyinFansWebGateLastStart ? 1.2 - [NSDate.date timeIntervalSinceDate:DyyinFansWebGateLastStart] : 0;
    if (wait > 0) {
        if (DyyinFansWebGateSchedulePending) return;
        DyyinFansWebGateSchedulePending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), DyyinFansWebGateQueue(), ^{
            DyyinFansWebGateSchedulePending = NO;
            DyyinFansWebGateSchedule();
        });
        return;
    }
    NSDictionary *best = nil;
    for (NSDictionary *e in DyyinFansWebGatePending) {
        if (!best || [e[@"priority"] integerValue] > [best[@"priority"] integerValue]
            || ([e[@"priority"] integerValue] == [best[@"priority"] integerValue]
                && [e[@"seq"] unsignedIntegerValue] < [best[@"seq"] unsignedIntegerValue]))
            best = e;
    }
    [DyyinFansWebGatePending removeObject:best];
    NSUInteger token = [best[@"seq"] unsignedIntegerValue];
    DyyinFansWebGateRunning = YES; DyyinFansWebGateRunningToken = token;
    DyyinFansWebGateRunningLabel = best[@"label"];
    DyyinFansWebGateLastStart = NSDate.date;
    BOOL (^start)(void) = best[@"start"];
    // 兜底超时放行，避免某个回调丢失把队列永久堵死；正常完成/取消会提前 release。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25 * NSEC_PER_SEC)), DyyinFansWebGateQueue(), ^{
        if (DyyinFansWebGateRunning && DyyinFansWebGateRunningToken == token) {
            DyyinFansWebGateRunning = NO; DyyinFansWebGateRunningToken = 0; DyyinFansWebGateRunningLabel = nil;
            DyyinFansWebGateSchedule();
        }
    });
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!start()) DyyinFansWebGateRelease(token); // 已取消/过期，不占槽
    });
}
- (void)requestURL:(NSString *)url origin:(NSString *)origin cookie:(NSString *)cookie quick:(BOOL)quick generation:(NSUInteger)generation {
    __weak typeof(self) weak = self;
    dispatch_async(DyyinFansWebGateQueue(), ^{
        if (!DyyinFansWebGatePending) DyyinFansWebGatePending = [NSMutableArray new];
        NSUInteger seq = ++DyyinFansWebGateSeq;
        NSString *label = self.queueLabel.length ? self.queueLabel : @"web请求";
        BOOL (^start)(void) = ^{
            __strong typeof(weak) strong = weak;
            if (!strong || strong.generation != generation || !strong.completion) return NO;
            @synchronized (strong) { strong.gateToken = seq; }
            [strong requestURLInternal:url origin:origin cookie:cookie quick:quick];
            return YES;
        };
        [DyyinFansWebGatePending addObject:@{@"priority": @(self.priority), @"seq": @(seq),
                                              @"label": label, @"start": [start copy]}];
        DyyinFansWebGateSchedule();
    });
}
- (void)get:(NSString *)route params:(NSDictionary *)params completion:(DyyinFansWebReply)completion {
    [self cancel];
    NSString *risk = DyyinFansWebRiskReason();
    if (risk) { completion(nil, DyyinFansError(401, [NSString stringWithFormat:@"%@，已暂停查询，请稍后再查。", risk])); return; }
    NSString *cookie = DyyinFansWebCookie();
    BOOL live = [@[@"card",@"members",@"user"] containsObject:route], lookup = [route isEqual:@"lookup"];
    if (live && !cookie.length) { completion(nil,DyyinFansError(401,@"当前登录状态暂未返回可查询的数据，请稍后重试。")); return; }
    NSDictionary *routes = @{@"card":DyyinFansPrivate(DyyinFansCardPath),@"members":DyyinFansPrivate(DyyinFansMembersPath),@"user":DyyinFansPrivate(DyyinFansLiveUserPath),@"lookup":DyyinFansPrivate(DyyinFansLookupPath),@"lookupSigned":DyyinFansPrivate(DyyinFansLookupPath),@"profile":DyyinFansPrivate(DyyinFansProfilePath),@"search":DyyinFansPrivate(DyyinFansSearchPath),@"discover":DyyinFansPrivate(DyyinFansDiscoverPath)};
    NSString *path = routes[route], *origin = live ? DyyinFansPrivate(DyyinFansLiveOrigin) : DyyinFansPrivate(DyyinFansWebOrigin);
    if (!path) { completion(nil,DyyinFansError(400,@"不支持的查询。")); return; }
    if (!self.queueLabel.length) self.queueLabel = route;
    self.completion = completion; NSUInteger generation = self.generation;
    NSMutableDictionary *query = [@{@"aid":@"6383",@"app_name":@"douyin_web",@"live_id":@"1",@"device_platform":@"web",@"language":@"zh"} mutableCopy];
    if (!live) [query removeAllObjects];
    if ([route isEqual:@"card"] || (!live && !lookup)) [query addEntriesFromDictionary:@{@"channel":@"channel_pc_web",@"pc_client_type":@"1",@"update_version_code":@"170400",@"version_code":@"170400",@"version_name":@"17.4.0",@"cookie_enabled":@"true",@"screen_width":@"1920",@"screen_height":@"1080",@"browser_language":@"zh-CN",@"browser_platform":@"Win32",@"browser_name":@"Chrome",@"browser_version":@"135.0.0.0",@"browser_online":@"true",@"engine_name":@"Blink",@"engine_version":@"135.0.0.0",@"os_name":@"Windows",@"os_version":@"10",@"cpu_core_num":@"8",@"device_memory":@"8",@"platform":@"PC",@"downlink":@"10",@"effective_type":@"4g",@"round_trip_time":@"50"}];
    if ([route isEqual:@"card"]) [query addEntriesFromDictionary:@{@"click_source":@"pc_audience_list",@"width":@"394",@"height":@"853"}];
    if (!live && !lookup) [query addEntriesFromDictionary:@{@"device_platform":@"webapp",@"aid":@"6383"}];
    if ([route isEqual:@"user"]) [query addEntriesFromDictionary:@{@"room_id":@"0",@"packed_level":@"2",@"with_host_info":@"1",@"source":@"0",@"request_from":@"",@"target_display_role":@"0"}];
    [query addEntriesFromDictionary:params];
    if (!lookup) query[@"msToken"] = DyyinFansWebMSToken();
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in [query.allKeys sortedArrayUsingSelector:@selector(compare:)]) [parts addObject:[NSString stringWithFormat:@"%@=%@",DyyinFansEncode(key),DyyinFansEncode(DyyinFansString(query[key]))]];
    NSString *unsignedQuery = [parts componentsJoinedByString:@"&"];
    if (lookup) { [self requestURL:[NSString stringWithFormat:@"%@%@?%@",origin,path,unsignedQuery] origin:origin cookie:cookie quick:YES generation:generation]; return; }
    [self sendSignedQuery:unsignedQuery origin:origin path:path cookie:cookie generation:generation];
}
// a_bogus 签名后发送：get: 与 getLivePath: 共用同一签名逻辑，不复制两份。
- (void)sendSignedQuery:(NSString *)unsignedQuery origin:(NSString *)origin path:(NSString *)path cookie:(NSString *)cookie generation:(NSUInteger)generation {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        @autoreleasepool {
            JSContext *context = [JSContext new]; [context evaluateScript:DyyinFansSignerSource()];
            JSValue *value = [context[DyyinFansPrivate(DyyinFansSignatureFunction)] callWithArguments:@[unsignedQuery,DyyinFansWebUA]];
            NSString *signature = !context.exception && value.isString ? value.toString : nil;
            dispatch_async(dispatch_get_main_queue(),^{
                if (self.generation != generation || !self.completion) return;
                if (!signature.length) { [self finish:nil error:DyyinFansError(503,@"查询准备失败，请重试。")]; return; }
                NSString *url = [NSString stringWithFormat:DyyinFansPrivate(DyyinFansSignedURLFormat),origin,path,unsignedQuery,DyyinFansEncode(signature)];
                [self requestURL:url origin:origin cookie:cookie quick:NO generation:generation];
            });
        }
    });
}
- (void)getLivePath:(NSString *)path params:(NSDictionary *)params completion:(DyyinFansWebReply)completion {
    [self cancel];
    NSString *risk = DyyinFansWebRiskReason();
    if (risk) { completion(nil, DyyinFansError(401, [NSString stringWithFormat:@"%@，已暂停查询，请稍后再查。", risk])); return; }
    NSString *cookie = DyyinFansWebCookie();
    if (!path.length) { completion(nil,DyyinFansError(400,@"不支持的查询。")); return; }
    // 粉丝团成员等 live 接口必须登录态：无 sessionid 直接报未登录，不裸请求（裸请求回 20003）。
    if (!cookie.length) { completion(nil,DyyinFansError(401,@"当前登录状态暂未返回可查询的数据，请稍后重试。")); return; }
    if (!self.queueLabel.length) self.queueLabel = path;
    self.completion = completion; self.rawResponse = YES; self.maxBytes = 8000000; // 成员 count=100 行体量大，放宽上限
    NSUInteger generation = self.generation;
    NSMutableDictionary *query = [@{@"aid":@"6383",@"app_name":@"douyin_web",@"live_id":@"1",@"device_platform":@"web",@"language":@"zh"} mutableCopy];
    [query addEntriesFromDictionary:params]; // 调用方同名参数覆盖默认（aid 变体探针）
    // 空字符串值=删掉该默认参数（device_platform 空对照探针），不发 device_platform=
    for (NSString *key in [query.allKeys copy]) if ([query[key] isKindOfClass:NSString.class] && ![query[key] length]) [query removeObjectForKey:key];
    query[@"msToken"] = DyyinFansWebMSToken();
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in [query.allKeys sortedArrayUsingSelector:@selector(compare:)]) [parts addObject:[NSString stringWithFormat:@"%@=%@",DyyinFansEncode(key),DyyinFansEncode(DyyinFansString(query[key]))]];
    [self sendSignedQuery:[parts componentsJoinedByString:@"&"] origin:DyyinFansPrivate(DyyinFansLiveOrigin) path:path cookie:cookie generation:generation];
}
- (void)getWebPath:(NSString *)path params:(NSDictionary *)params completion:(DyyinFansWebReply)completion {
    [self cancel];
    NSString *risk = DyyinFansWebRiskReason();
    if (risk) { completion(nil, DyyinFansError(401, [NSString stringWithFormat:@"%@，已暂停查询，请稍后再查。", risk])); return; }
    NSString *cookie = DyyinFansWebCookie();
    if (!path.length) { completion(nil,DyyinFansError(400,@"不支持的查询。")); return; }
    if (!cookie.length) { completion(nil,DyyinFansError(401,@"当前登录状态暂未返回可查询的数据，请稍后重试。")); return; }
    if (!self.queueLabel.length) self.queueLabel = path;
    self.completion = completion; self.rawResponse = YES; self.maxBytes = 8000000;
    NSUInteger generation = self.generation;
    NSMutableDictionary *query = [@{@"device_platform":@"webapp",@"aid":@"6383",@"channel":@"channel_pc_web",@"pc_client_type":@"1",@"update_version_code":@"170400",@"version_code":@"170400",@"version_name":@"17.4.0",@"cookie_enabled":@"true",@"screen_width":@"1920",@"screen_height":@"1080",@"browser_language":@"zh-CN",@"browser_platform":@"Win32",@"browser_name":@"Chrome",@"browser_version":@"135.0.0.0",@"browser_online":@"true",@"engine_name":@"Blink",@"engine_version":@"135.0.0.0",@"os_name":@"Windows",@"os_version":@"10",@"cpu_core_num":@"8",@"device_memory":@"8",@"platform":@"PC",@"downlink":@"10",@"effective_type":@"4g",@"round_trip_time":@"50"} mutableCopy];
    [query addEntriesFromDictionary:params];
    for (NSString *key in [query.allKeys copy]) if ([query[key] isKindOfClass:NSString.class] && ![query[key] length]) [query removeObjectForKey:key];
    query[@"msToken"] = DyyinFansWebMSToken();
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in [query.allKeys sortedArrayUsingSelector:@selector(compare:)]) [parts addObject:[NSString stringWithFormat:@"%@=%@",DyyinFansEncode(key),DyyinFansEncode(DyyinFansString(query[key]))]];
    [self sendSignedQuery:[parts componentsJoinedByString:@"&"] origin:DyyinFansPrivate(DyyinFansWebOrigin) path:path cookie:cookie generation:generation];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil); if (session == self.session) { DyyinFansWebNoteStatus(401); [self finish:nil error:DyyinFansError(403,@"当前登录暂未取得可查询资料，请稍后重试。")]; }
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
    BOOL valid = session == self.session && code == 200 && response.expectedContentLength <= (long long)(self.maxBytes ?: 2000000);
    completionHandler(valid ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
    if (session == self.session && !valid) { if (code == 401 || code == 403 || code == 429) DyyinFansWebNoteStatus(code == 403 ? 401 : code); [self finish:nil error:DyyinFansError(code,@"暂时无法查询，请稍后重试。")]; }
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (session != self.session) return;
    if (self.data.length + data.length > (self.maxBytes ?: 2000000)) { [self finish:nil error:DyyinFansError(413,@"资料过多，请缩小查询范围。")]; return; }
    [self.data appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (session != self.session) return;
    if (error) { [self finish:nil error:DyyinFansError(error.code == NSURLErrorTimedOut ? 408 : 502,@"连接暂不可用，请稍后重试。")]; return; }
    id value = self.data.length ? [NSJSONSerialization JSONObjectWithData:self.data options:0 error:&error] : nil;
    if (![value isKindOfClass:NSDictionary.class]) { [self finish:nil error:DyyinFansError(502,@"暂时无法取得资料，请稍后重试。")]; return; }
    NSNumber *status = DyyinFansInteger(value[@"status_code"]);
    if (status) DyyinFansWebNoteStatus(status.integerValue);
    if (self.rawResponse) { [self finish:value error:nil]; return; } // 调用方自行判读 status_code
    if ([value[@"status_code"] isEqual:@20003] || [value[@"status_code"] isEqual:@8] || [value[@"status_code"] isEqual:@1001]) { [self finish:nil error:DyyinFansError(401,@"当前查询未获通过，请确认抖音登录状态后重试。")]; return; }
    // 保留接口真实状态码（10001/10011 限流等），不要压成 502，否则上层无法分类/降速重试/换路。
    if (!status) { [self finish:nil error:DyyinFansError(502,@"查询未完成，请稍后重试。")]; return; }
    if (status.integerValue != 0) { [self finish:nil error:DyyinFansError(status.integerValue,@"查询未完成，请稍后重试。")]; return; }
    [self finish:value error:nil];
}
@end
