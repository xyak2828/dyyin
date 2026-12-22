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
static NSString *DyyinFansWebCookie(void) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];

    for (NSString *origin in @[[DyyinFansPrivate(DyyinFansNativeOrigin) stringByAppendingString:@"/"], [DyyinFansPrivate(DyyinFansAppOrigin) stringByAppendingString:@"/"], [DyyinFansPrivate(DyyinFansWebOrigin) stringByAppendingString:@"/"], [DyyinFansPrivate(DyyinFansLiveOrigin) stringByAppendingString:@"/"]]) {
        for (NSHTTPCookie *cookie in [NSHTTPCookieStorage.sharedHTTPCookieStorage cookiesForURL:[NSURL URLWithString:origin]]) {
            if (cookie.expiresDate && [cookie.expiresDate timeIntervalSinceNow] <= 0) continue;
            values[cookie.name] = cookie.value;
        }
    }
    if (![values[@"sessionid"] length] && ![values[@"sessionid_ss"] length]) return @"";
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSString *name in [values.allKeys sortedArrayUsingSelector:@selector(compare:)]) [pairs addObject:[NSString stringWithFormat:@"%@=%@",name,values[name]]];
    return [pairs componentsJoinedByString:@"; "];
}
BOOL DyyinFansWebConnected(void) { return DyyinFansWebCookie().length > 0; }
static NSString *DyyinFansEncode(NSString *text) {
    return [[text stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789*-._"]] stringByReplacingOccurrencesOfString:@"%20" withString:@"+"];
}
static NSString *DyyinFansWebMSToken(void) {
    NSString *alphabet = @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789="; NSMutableString *token = [NSMutableString string];
    for (NSUInteger i=0;i<107;i++) [token appendFormat:@"%C",[alphabet characterAtIndex:arc4random_uniform((uint32_t)alphabet.length)]];
    return token;
}
@interface DyyinFansWebClient () <NSURLSessionDataDelegate>
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, strong) NSURLSessionDataTask *task;
@property(nonatomic, strong) NSMutableData *data;
@property(nonatomic, copy) DyyinFansWebReply completion;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL rawResponse; // getLivePath: status_code 非 0 也原样返回 JSON
@property(nonatomic) NSUInteger maxBytes;
@end
@implementation DyyinFansWebClient
- (void)cancel {
    self.generation++; self.completion = nil; self.rawResponse = NO; self.maxBytes = 0; [self.session invalidateAndCancel]; self.session = nil; self.task = nil; self.data = nil;
}
- (void)finish:(id)value error:(NSError *)error {
    DyyinFansWebReply completion = self.completion; [self cancel]; if (completion) completion(value,error);
}
- (void)requestURL:(NSString *)url origin:(NSString *)origin cookie:(NSString *)cookie quick:(BOOL)quick {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.HTTPCookieStorage = nil; config.URLCache = nil; config.timeoutIntervalForRequest = quick ? 6 : 12; config.timeoutIntervalForResource = quick ? 8 : 15;
    self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    if (cookie.length) [request setValue:cookie forHTTPHeaderField:@"Cookie"];
    [request setValue:DyyinFansWebUA forHTTPHeaderField:@"User-Agent"]; [request setValue:[origin stringByAppendingString:@"/"] forHTTPHeaderField:@"Referer"];
    [request setValue:@"application/json, text/plain, */*" forHTTPHeaderField:@"Accept"]; [request setValue:@"zh-CN,zh;q=0.9" forHTTPHeaderField:@"Accept-Language"];
    self.data = [NSMutableData data]; self.task = [self.session dataTaskWithRequest:request]; [self.task resume];
}
- (void)get:(NSString *)route params:(NSDictionary *)params completion:(DyyinFansWebReply)completion {
    [self cancel]; NSString *cookie = DyyinFansWebCookie();
    BOOL live = [@[@"card",@"members",@"user"] containsObject:route], lookup = [route isEqual:@"lookup"];
    if (live && !cookie.length) { completion(nil,DyyinFansError(401,@"当前登录状态暂未返回可查询的数据，请稍后重试。")); return; }
    NSDictionary *routes = @{@"card":DyyinFansPrivate(DyyinFansCardPath),@"members":DyyinFansPrivate(DyyinFansMembersPath),@"user":DyyinFansPrivate(DyyinFansLiveUserPath),@"lookup":DyyinFansPrivate(DyyinFansLookupPath),@"profile":DyyinFansPrivate(DyyinFansProfilePath),@"search":DyyinFansPrivate(DyyinFansSearchPath),@"discover":DyyinFansPrivate(DyyinFansDiscoverPath)};
    NSString *path = routes[route], *origin = live ? DyyinFansPrivate(DyyinFansLiveOrigin) : DyyinFansPrivate(DyyinFansWebOrigin);
    if (!path) { completion(nil,DyyinFansError(400,@"不支持的查询。")); return; }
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
    if (lookup) { [self requestURL:[NSString stringWithFormat:@"%@%@?%@",origin,path,unsignedQuery] origin:origin cookie:cookie quick:YES]; return; }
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
                [self requestURL:url origin:origin cookie:cookie quick:NO];
            });
        }
    });
}
- (void)getLivePath:(NSString *)path params:(NSDictionary *)params completion:(DyyinFansWebReply)completion {
    [self cancel]; NSString *cookie = DyyinFansWebCookie();
    if (!path.length) { completion(nil,DyyinFansError(400,@"不支持的查询。")); return; }
    // 粉丝团成员等 live 接口必须登录态：无 sessionid 直接报未登录，不裸请求（裸请求回 20003）。
    if (!cookie.length) { completion(nil,DyyinFansError(401,@"当前登录状态暂未返回可查询的数据，请稍后重试。")); return; }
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
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil); if (session == self.session) [self finish:nil error:DyyinFansError(403,@"当前登录暂未取得可查询资料，请稍后重试。")];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
    BOOL valid = session == self.session && code == 200 && response.expectedContentLength <= (long long)(self.maxBytes ?: 2000000);
    completionHandler(valid ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
    if (session == self.session && !valid) [self finish:nil error:DyyinFansError(code,@"暂时无法查询，请稍后重试。")];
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
    if (self.rawResponse) { [self finish:value error:nil]; return; } // 调用方自行判读 status_code
    NSNumber *status = DyyinFansInteger(value[@"status_code"]);
    if ([value[@"status_code"] isEqual:@20003] || [value[@"status_code"] isEqual:@8] || [value[@"status_code"] isEqual:@1001]) { [self finish:nil error:DyyinFansError(401,@"当前查询未获通过，请确认抖音登录状态后重试。")]; return; }
    if (!status || status.integerValue != 0) { [self finish:nil error:DyyinFansError(502,@"查询未完成，请稍后重试。")]; return; }
    [self finish:value error:nil];
}
@end
