// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansWeb.h"
#import "DyyinFansPrivate.h"
#import "DyyinFansSigner.h"
#import "DyyinWebSignature.h"
#import <JavaScriptCore/JavaScriptCore.h>
#import <WebKit/WebKit.h>

NSString *DyyinWebQuerySignature(NSString *query, NSString *userAgent) {
    JSContext *context = [JSContext new]; [context evaluateScript:DyyinFansSignerSource()];
    JSValue *value = [context[DyyinFansPrivate(DyyinFansSignatureFunction)] callWithArguments:@[query,userAgent]];
    return !context.exception && value.isString ? value.toString : nil;
}
static NSString *const DyyinFansWebUAV102 = @"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/135.0.0.0 Safari/537.36";
// 账号 Cookie 现读现用（插件注入抖音进程内）：合并本进程两处存储——
// NSHTTPCookieStorage.shared（App 原生网络同步的 Cookie）与
// WKWebsiteDataStore.defaultDataStore.httpCookieStore（App 内网页登录态）。
// 旧版只读 shared 且只认 live/www 域会话，App 登录 Cookie 若只在 WK 存储或
// snssdk/amemv 域下就判定无登录态、Web 通道全 err401。现合并抖音自家域
// （douyin.com/snssdk.com/amemv.com/iesdouyin.com），同名以目标 host 更
// 具体的域优先、其余域只补缺。只存内存缓存（20 秒、账号变化即失效），
// 不存盘、不记值；诊断只报来源个数/域/会话名等元信息。
static NSArray<NSHTTPCookie *> *DyyinFansWebCachedCookiesV102 = nil;
static NSDate *DyyinFansWebCachedAtV102 = nil;
static NSString *DyyinFansWebCachedAccountV102 = nil;
static BOOL DyyinFansWebCookieFetchingV102 = NO;
static NSMutableArray *DyyinFansWebCookieWaitersV102 = nil;
static NSString *DyyinFansWebCookieMetaV102 = nil;
static NSString *DyyinFansWebCookieDomainV102(NSHTTPCookie *cookie) {
    NSString *domain = cookie.domain.lowercaseString ?: @"";
    return [domain hasPrefix:@"."] ? [domain substringFromIndex:1] : domain;
}
static BOOL DyyinFansWebCookieAllowedV102(NSHTTPCookie *cookie) {
    if (!cookie.name.length || !cookie.value.length || cookie.value.length > 8192) return NO;
    if (cookie.expiresDate && cookie.expiresDate.timeIntervalSinceNow <= 0) return NO;
    if ([cookie.value rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@";\r\n"]].location != NSNotFound) return NO;
    NSString *domain = DyyinFansWebCookieDomainV102(cookie);
    for (NSString *base in @[@"douyin.com", @"snssdk.com", @"amemv.com", @"iesdouyin.com"])
        if ([domain isEqual:base] || [domain hasSuffix:[@"." stringByAppendingString:base]]) return YES;
    return NO;
}
// 会话键名清单与仓内 LiveGuestTransport 账号键一致：只认 sessionid/sessionid_ss
// 太窄，App 登录态可能只有 sid_tt/sid_guard 等变体。uid_tt 只标识账号不算会话。
static NSArray<NSString *> *DyyinFansWebSessionNamesV102(void) {
    return @[@"sessionid", @"sessionid_ss", @"sessionid_tt", @"sid_tt", @"sid_guard", @"sid_ucp_v1", @"ssid_ucp_v1", @"session_id"];
}
// 登陆态相关键（只报键名有无）：资料确认 sessionid/sid_guard/msToken 最关键，
// uid_tt 标识账号、tt_ticket/passport 类为票据键，缺失时诊断点名缺哪个。
static NSArray<NSString *> *DyyinFansWebLoginKeyNamesV102(void) {
    return @[@"sessionid", @"sessionid_ss", @"sessionid_tt", @"sid_tt", @"sid_guard",
             @"sid_ucp_v1", @"ssid_ucp_v1", @"uid_tt", @"tt_ticket", @"passport_auth_status", @"msToken", @"ttwid"];
}
static BOOL DyyinFansWebValuesHaveSessionV102(NSDictionary *values) {
    for (NSString *name in DyyinFansWebSessionNamesV102()) if ([values[name] length]) return YES;
    return NO;
}
static BOOL DyyinFansWebCookiesHaveSessionV102(NSArray<NSHTTPCookie *> *cookies) {
    for (NSHTTPCookie *cookie in cookies)
        if ([DyyinFansWebSessionNamesV102() containsObject:cookie.name] && cookie.value.length) return YES;
    return NO;
}
static NSArray<NSHTTPCookie *> *DyyinFansWebSharedCookiesV102(void) {
    NSMutableArray *cookies = [NSMutableArray array];
    for (NSHTTPCookie *cookie in NSHTTPCookieStorage.sharedHTTPCookieStorage.cookies ?: @[])
        if (DyyinFansWebCookieAllowedV102(cookie)) [cookies addObject:cookie];
    return cookies;
}
static void DyyinFansWebRefreshCookiesV102(void (^done)(void)) {
    NSString *account = DyyinCurrentAccountID() ?: @"";
    @synchronized (DyyinFansWebClientV103.class) {
        BOOL fresh = DyyinFansWebCachedAtV102 && [DyyinFansWebCachedAtV102 timeIntervalSinceNow] > -20 &&
            [DyyinFansWebCachedAccountV102 isEqual:account] && DyyinFansWebCookiesHaveSessionV102(DyyinFansWebCachedCookiesV102);
        if (fresh) { if (done) dispatch_async(dispatch_get_main_queue(), done); return; }
        if (!DyyinFansWebCookieWaitersV102) DyyinFansWebCookieWaitersV102 = [NSMutableArray array];
        if (done) [DyyinFansWebCookieWaitersV102 addObject:[done copy]];
        if (DyyinFansWebCookieFetchingV102) return;
        DyyinFansWebCookieFetchingV102 = YES;
    }
    NSArray<NSHTTPCookie *> *shared = DyyinFansWebSharedCookiesV102();
    __block BOOL finished = NO;
    void (^finish)(NSArray<NSHTTPCookie *> *) = ^(NSArray<NSHTTPCookie *> *wkCookies) {
        NSArray *waiters = nil;
        @synchronized (DyyinFansWebClientV103.class) {
            // 2.5 秒超时先放行等待者后，WK 迟到回调仍更新缓存/元信息，
            // 否则慢回调的会话被永久丢弃、每次查询都判无登录态。
            BOOL late = finished;
            finished = YES;
            NSMutableArray *merged = [NSMutableArray array];
            NSMutableSet *seen = [NSMutableSet set];
            for (NSHTTPCookie *cookie in [shared arrayByAddingObjectsFromArray:wkCookies]) { // shared 为 App 原生同步优先，WK 只补缺，防 WK 旧会话盖掉新会话
                NSString *key = [NSString stringWithFormat:@"%@|%@|%@", cookie.name, DyyinFansWebCookieDomainV102(cookie), cookie.path ?: @"/"];
                if ([seen containsObject:key]) continue;
                [seen addObject:key]; [merged addObject:cookie];
            }
            DyyinFansWebCachedCookiesV102 = [merged copy];
            DyyinFansWebCachedAtV102 = NSDate.date;
            DyyinFansWebCachedAccountV102 = account;
            NSMutableSet *domains = [NSMutableSet set], *sessions = [NSMutableSet set];
            for (NSHTTPCookie *cookie in merged) {
                [domains addObject:DyyinFansWebCookieDomainV102(cookie)];
                if ([DyyinFansWebSessionNamesV102() containsObject:cookie.name]) [sessions addObject:cookie.name];
            }
            DyyinFansWebCookieMetaV102 = [NSString stringWithFormat:@"账号Cookie:会话%@%@ 来源shared%lu/WK%lu 域%@",
                sessions.count ? @"有" : @"无",
                sessions.count ? [NSString stringWithFormat:@"(%@)", [[sessions.allObjects sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]] : @"",
                (unsigned long)shared.count, (unsigned long)wkCookies.count,
                domains.count ? [[domains.allObjects sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","] : @"无"];
            if (!late) {
                DyyinFansWebCookieFetchingV102 = NO;
                waiters = [DyyinFansWebCookieWaitersV102 copy];
                [DyyinFansWebCookieWaitersV102 removeAllObjects];
            }
        }
        for (void (^waiter)(void) in waiters) dispatch_async(dispatch_get_main_queue(), waiter);
    };
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            [WKWebsiteDataStore.defaultDataStore.httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
                NSMutableArray *allowed = [NSMutableArray array];
                for (NSHTTPCookie *cookie in cookies ?: @[])
                    if (DyyinFansWebCookieAllowedV102(cookie)) [allowed addObject:cookie];
                finish(allowed);
            }];
        } @catch (__unused NSException *exception) { finish(@[]); }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ finish(@[]); });
}
// 兜底第二条路：存储里读不到登录 Cookie 时，复用抖音自身请求发出的 Cookie
// 请求头。hook 本进程 NSURLSessionTask resume / NSMutableURLRequest 设头 /
// TTHttpRequest(Chromium) allHTTPHeaderFields，只看发往抖音自家域名的请求，
// 只留含 sessionid/sessionid_ss 的头，内存保存、账号变化即失效、不存盘不记值。
static NSString *DyyinFansWebCapturedHeaderV102 = nil;
static NSDate *DyyinFansWebCapturedAtV102 = nil;
static NSString *DyyinFansWebCapturedAccountV102 = nil;
static NSString *DyyinFansWebCapturedHostV102 = nil;
static BOOL DyyinFansWebHostAllowedV102(NSString *host) {
    host = host.lowercaseString ?: @"";
    for (NSString *base in @[@"douyin.com", @"snssdk.com", @"amemv.com", @"iesdouyin.com"])
        if ([host isEqual:base] || [host hasSuffix:[@"." stringByAppendingString:base]]) return YES;
    return NO;
}
static NSDictionary *DyyinFansWebParseCookieHeaderV102(NSString *header) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *pair in [header componentsSeparatedByString:@";"]) {
        NSRange eq = [pair rangeOfString:@"="];
        if (eq.location == NSNotFound || eq.location == 0) continue;
        NSString *name = [[pair substringToIndex:eq.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSString *value = [pair substringFromIndex:eq.location + 1];
        if (name.length && value.length && value.length <= 8192) values[name] = value;
    }
    return values;
}
static void DyyinFansWebCaptureHeaderV102(NSString *host, NSString *header) {
    // config 级附加头没有目标 host，单独标记；发送时只在存储无会话时补会话键，不整头跨域复用。
    if (!header.length || header.length > 16384 || (![host isEqual:@"config"] && !DyyinFansWebHostAllowedV102(host))) return;
    @synchronized (DyyinFansWebClientV103.class) {
        if ([header isEqual:DyyinFansWebCapturedHeaderV102]) {
            DyyinFansWebCapturedAtV102 = NSDate.date;
            if (!DyyinFansWebCapturedAccountV102.length) DyyinFansWebCapturedAccountV102 = DyyinCurrentAccountID() ?: @"";
            if (host.length) DyyinFansWebCapturedHostV102 = [host.lowercaseString copy];
            return;
        }
    }
    NSDictionary *values = DyyinFansWebParseCookieHeaderV102(header);
    if (!DyyinFansWebValuesHaveSessionV102(values)) return;
    @synchronized (DyyinFansWebClientV103.class) {
        DyyinFansWebCapturedHeaderV102 = [header copy];
        DyyinFansWebCapturedAtV102 = NSDate.date;
        DyyinFansWebCapturedAccountV102 = DyyinCurrentAccountID() ?: @"";
        DyyinFansWebCapturedHostV102 = [host.lowercaseString copy];
    }
}
static NSDictionary *DyyinFansWebCapturedValuesAgeV102(NSString **hostOut, NSTimeInterval *ageOut) {
    NSString *header = nil;
    @synchronized (DyyinFansWebClientV103.class) {
        // 捕获时账号 ID 可能还没读到（空）：不因此误清捕获，读到账号后认领。
        NSString *current = DyyinCurrentAccountID() ?: @"";
        BOOL fresh = DyyinFansWebCapturedAtV102 && [DyyinFansWebCapturedAtV102 timeIntervalSinceNow] > -1800 &&
            (!DyyinFansWebCapturedAccountV102.length || !current.length || [DyyinFansWebCapturedAccountV102 isEqual:current]);
        if (fresh) {
            header = DyyinFansWebCapturedHeaderV102;
            if (hostOut) *hostOut = DyyinFansWebCapturedHostV102;
            if (ageOut) *ageOut = -[DyyinFansWebCapturedAtV102 timeIntervalSinceNow];
            if (!DyyinFansWebCapturedAccountV102.length && current.length) DyyinFansWebCapturedAccountV102 = current;
        }
    }
    return header.length ? DyyinFansWebParseCookieHeaderV102(header) : @{};
}
static NSString *DyyinFansWebRegistrableBaseV102(NSString *host) {
    host = host.lowercaseString ?: @"";
    for (NSString *base in @[@"douyin.com", @"snssdk.com", @"amemv.com", @"iesdouyin.com"])
        if ([host isEqual:base] || [host hasSuffix:[@"." stringByAppendingString:base]]) return base;
    return @"";
}
static IMP DyyinFansWebOrigTaskResumeV102 = NULL;
static void DyyinFansWebTaskResumeV102(id task, SEL selector) {
    @try {
        NSURLRequest *request = [(NSURLSessionTask *)task currentRequest] ?: [(NSURLSessionTask *)task originalRequest];
        DyyinFansWebCaptureHeaderV102(request.URL.host, [request valueForHTTPHeaderField:@"Cookie"]);
    } @catch (__unused NSException *exception) {}
    ((void (*)(id, SEL))DyyinFansWebOrigTaskResumeV102)(task, selector);
}
static IMP DyyinFansWebOrigSetHeaderV102 = NULL;
static void DyyinFansWebSetHeaderV102(id request, SEL selector, id value, id field) {
    @try {
        if ([field isKindOfClass:NSString.class] && [(NSString *)field caseInsensitiveCompare:@"Cookie"] == NSOrderedSame &&
            [value isKindOfClass:NSString.class])
            DyyinFansWebCaptureHeaderV102([(NSURLRequest *)request URL].host, value);
    } @catch (__unused NSException *exception) {}
    ((void (*)(id, SEL, id, id))DyyinFansWebOrigSetHeaderV102)(request, selector, value, field);
}

static IMP DyyinFansWebOrigSetAllHeadersV102 = NULL;
static void DyyinFansWebSetAllHeadersV102(id request, SEL selector, id fields) {
    @try {
        if ([fields isKindOfClass:NSDictionary.class])
            DyyinFansWebCaptureHeaderV102([(NSURLRequest *)request URL].host,
                [(NSDictionary *)fields objectForKey:@"Cookie"] ?: [(NSDictionary *)fields objectForKey:@"cookie"]);
    } @catch (__unused NSException *exception) {}
    ((void (*)(id, SEL, id))DyyinFansWebOrigSetAllHeadersV102)(request, selector, fields);
}
static IMP DyyinFansWebOrigAddHeaderV102 = NULL;
static void DyyinFansWebAddHeaderV102(id request, SEL selector, id value, id field) {
    @try {
        if ([field isKindOfClass:NSString.class] && [(NSString *)field caseInsensitiveCompare:@"Cookie"] == NSOrderedSame &&
            [value isKindOfClass:NSString.class])
            DyyinFansWebCaptureHeaderV102([(NSURLRequest *)request URL].host, value);
    } @catch (__unused NSException *exception) {}
    ((void (*)(id, SEL, id, id))DyyinFansWebOrigAddHeaderV102)(request, selector, value, field);
}
static IMP DyyinFansWebOrigConfigHeadersV102 = NULL;
static void DyyinFansWebConfigHeadersV102(id config, SEL selector, id fields) {
    @try {
        // 配置级附加头无目标 host：只在含会话键时捕获，域标 config；
        // 后续只拼进发往抖音自家域名的插件请求。
        if ([fields isKindOfClass:NSDictionary.class]) {
            NSString *cookie = [(NSDictionary *)fields objectForKey:@"Cookie"] ?: [(NSDictionary *)fields objectForKey:@"cookie"];
            if ([cookie isKindOfClass:NSString.class] && DyyinFansWebValuesHaveSessionV102(DyyinFansWebParseCookieHeaderV102(cookie)))
                DyyinFansWebCaptureHeaderV102(@"config", cookie);
        }
    } @catch (__unused NSException *exception) {}
    ((void (*)(id, SEL, id))DyyinFansWebOrigConfigHeadersV102)(config, selector, fields);
}
static void DyyinFansWebCaptureFromHeadersV102(id url, id headers) {
    @try {
        if (![headers isKindOfClass:NSDictionary.class]) return;
        NSString *host = [url isKindOfClass:NSURL.class] ? [(NSURL *)url host] :
            [url isKindOfClass:NSString.class] ? [NSURL URLWithString:url].host : nil;
        DyyinFansWebCaptureHeaderV102(host, [(NSDictionary *)headers objectForKey:@"Cookie"] ?:
            [(NSDictionary *)headers objectForKey:@"cookie"]);
    } @catch (__unused NSException *exception) {}
}
void DyyinFansWebCookieCaptureInstallV102(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        BOOL ok = DyyinHook(NSURLSessionTask.class, @selector(resume), (IMP)DyyinFansWebTaskResumeV102, &DyyinFansWebOrigTaskResumeV102);
        DyyinRecordHook(@"FansWeb.CookieCapture.NSURLSessionTask.resume", ok);
        ok = DyyinHook(NSMutableURLRequest.class, @selector(setValue:forHTTPHeaderField:), (IMP)DyyinFansWebSetHeaderV102, &DyyinFansWebOrigSetHeaderV102);
        DyyinRecordHook(@"FansWeb.CookieCapture.NSMutableURLRequest.setValue", ok);

        ok = DyyinHook(NSMutableURLRequest.class, @selector(setAllHTTPHeaderFields:), (IMP)DyyinFansWebSetAllHeadersV102, &DyyinFansWebOrigSetAllHeadersV102);
        DyyinRecordHook(@"FansWeb.CookieCapture.NSMutableURLRequest.setAllHTTPHeaderFields", ok);
        ok = DyyinHook(NSMutableURLRequest.class, @selector(addValue:forHTTPHeaderField:), (IMP)DyyinFansWebAddHeaderV102, &DyyinFansWebOrigAddHeaderV102);
        DyyinRecordHook(@"FansWeb.CookieCapture.NSMutableURLRequest.addValue", ok);
        ok = DyyinHook(NSURLSessionConfiguration.class, @selector(setHTTPAdditionalHeaders:), (IMP)DyyinFansWebConfigHeadersV102, &DyyinFansWebOrigConfigHeadersV102);
        DyyinRecordHook(@"FansWeb.CookieCapture.NSURLSessionConfiguration.HTTPAdditionalHeaders", ok);
        // 抖音自家网络栈：TTNetworkManagerChromium 建任务时 headerField 参数
        // 可能带 Cookie（仓内 FansCheckin/LiveGuest 已验证这两个签名存在）。
        {
            Class manager = NSClassFromString(@"TTNetworkManagerChromium");
            SEL sel1 = NSSelectorFromString(@"buildJSONHttpTask:params:method:needCommonParams:headerField:requestSerializer:responseSerializer:autoResume:verifyRequest:isCustomizedCookie:callback:callbackWithResponse:dispatch_queue:entrySelector:");
            Method m1 = manager ? class_getInstanceMethod(manager, sel1) : NULL;
            if (m1 && method_getNumberOfArguments(m1) == 16) {
                __block IMP orig1 = NULL;
                IMP repl1 = imp_implementationWithBlock(^id(id o, id url, id params, id method, BOOL common, id headers, Class ser, Class resp, BOOL resume, BOOL verify, BOOL cookie, id cb, id cbResp, id queue, SEL entry) {
                    DyyinFansWebCaptureFromHeadersV102(url, headers);
                    return ((id (*)(id, SEL, id, id, id, BOOL, id, Class, Class, BOOL, BOOL, BOOL, id, id, id, SEL))orig1)(o, sel1, url, params, method, common, headers, ser, resp, resume, verify, cookie, cb, cbResp, queue, entry);
                });
                BOOL installed = DyyinHook(manager, sel1, repl1, &orig1);
                if (!installed) imp_removeBlock(repl1);
                DyyinRecordHook(@"FansWeb.CookieCapture.TTNetworkManagerChromium.buildJSONHttpTask", installed);
            }
            SEL sel2 = NSSelectorFromString(@"buildJSONHttpTask:params:method:needCommonParams:commonParamLevel:headerField:requestSerializer:responseSerializer:autoResume:verifyRequest:isCustomizedCookie:callback:callbackWithResponse:dispatch_queue:entrySelector:");
            Method m2 = manager ? class_getInstanceMethod(manager, sel2) : NULL;
            if (m2 && method_getNumberOfArguments(m2) == 17) {
                __block IMP orig2 = NULL;
                IMP repl2 = imp_implementationWithBlock(^id(id o, id url, id params, id method, BOOL common, int level, id headers, Class ser, Class resp, BOOL resume, BOOL verify, BOOL cookie, id cb, id cbResp, id queue, SEL entry) {
                    DyyinFansWebCaptureFromHeadersV102(url, headers);
                    return ((id (*)(id, SEL, id, id, id, BOOL, int, id, Class, Class, BOOL, BOOL, BOOL, id, id, id, SEL))orig2)(o, sel2, url, params, method, common, level, headers, ser, resp, resume, verify, cookie, cb, cbResp, queue, entry);
                });
                BOOL installed = DyyinHook(manager, sel2, repl2, &orig2);
                if (!installed) imp_removeBlock(repl2);
                DyyinRecordHook(@"FansWeb.CookieCapture.TTNetworkManagerChromium.buildJSONHttpTaskLevel", installed);
            }
        }
        for (NSString *name in @[@"TTHttpRequest", @"TTHttpRequestChromium"]) {
            Class cls = NSClassFromString(name);
            SEL selector = NSSelectorFromString(@"allHTTPHeaderFields");
            Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
            if (!method || method_getNumberOfArguments(method) != 2) continue;
            __block IMP original = NULL;
            IMP replacement = imp_implementationWithBlock(^id(id object) {
                id value = ((id (*)(id, SEL))original)(object, selector);
                @try {
                    if ([value isKindOfClass:NSDictionary.class]) {
                        id url = DyyinFansRead(object, @"URL");
                        NSString *host = [url isKindOfClass:NSURL.class] ? [(NSURL *)url host] :
                            [NSURL URLWithString:DyyinFansString(DyyinFansRead(object, @"urlString"))].host;
                        DyyinFansWebCaptureHeaderV102(host, value[@"Cookie"] ?: value[@"cookie"]);
                    }
                } @catch (__unused NSException *exception) {}
                return value;
            });
            BOOL installed = DyyinHook(cls, selector, replacement, &original);
            if (!installed) imp_removeBlock(replacement);
            DyyinRecordHook([NSString stringWithFormat:@"FansWeb.CookieCapture.%@.allHTTPHeaderFields", name], installed);
        }
    });
}
void DyyinFansWebWarmCookiesV102(void) { DyyinFansWebRefreshCookiesV102(nil); }
void DyyinFansWebRefreshCookiesWithCompletionV102(void (^done)(void)) { DyyinFansWebRefreshCookiesV102(done); }
static BOOL DyyinFansWebCookieDomainMatchesHostV102(NSString *domain, NSString *host) {
    domain = domain.lowercaseString ?: @""; host = host.lowercaseString ?: @"";
    if ([domain hasPrefix:@"."]) domain = [domain substringFromIndex:1];
    return domain.length && ([host isEqual:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]]);
}
static BOOL DyyinFansWebCookiePathMatchesV102(NSString *cookiePath, NSString *requestPath) {
    NSString *path = cookiePath.length ? cookiePath : @"/";
    NSString *target = requestPath.length ? requestPath : @"/";
    if ([path isEqual:@"/"]) return YES;
    if ([target isEqual:path]) return YES;
    if (![target hasPrefix:path]) return NO;
    return [path hasSuffix:@"/"] || (target.length > path.length && [target characterAtIndex:path.length] == '/');
}
// 浏览器式 Cookie 选择：只发 domain 与目标 host 匹配、path 匹配的 Cookie。
// 旧版把 amemv/snssdk/douyin 及各子域全部合并成一个头混发，同名靠 rank 折叠、
// 无关域的非会话键也全带上，易触发会话混淆/风控。现按目标 host 过滤，
// 同名取最具体域（exact host > 长父域）+ 最长 path，shared 先于 WK 兜底。
static NSDictionary *DyyinFansWebCookieValuesForHostPathV102(NSString *host, NSString *requestPath) {
    host = host.lowercaseString ?: @"";
    if (!DyyinFansWebHostAllowedV102(host)) return @{};
    NSArray<NSHTTPCookie *> *cookies = nil;
    @synchronized (DyyinFansWebClientV103.class) { cookies = DyyinFansWebCachedCookiesV102; }
    if (!cookies.count) cookies = DyyinFansWebSharedCookiesV102();
    NSMutableArray *candidates = [NSMutableArray array];
    NSUInteger index = 0;
    for (NSHTTPCookie *cookie in cookies) {
        NSString *domain = DyyinFansWebCookieDomainV102(cookie);
        if (DyyinFansWebCookieDomainMatchesHostV102(domain, host) &&
            DyyinFansWebCookiePathMatchesV102(cookie.path, requestPath)) {
            NSInteger rank = ([domain isEqual:host] ? 300000 : 200000) +
                (NSInteger)domain.length * 100 + (NSInteger)(cookie.path.length ?: 0);
            [candidates addObject:@{@"cookie": cookie, @"rank": @(rank), @"index": @(index)}];
        }
        index++;
    }
    [candidates sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSInteger ra = [a[@"rank"] integerValue], rb = [b[@"rank"] integerValue];
        if (ra != rb) return ra > rb ? NSOrderedAscending : NSOrderedDescending;
        NSUInteger ia = [a[@"index"] unsignedIntegerValue], ib = [b[@"index"] unsignedIntegerValue];
        return ia < ib ? NSOrderedAscending : (ia > ib ? NSOrderedDescending : NSOrderedSame);
    }];
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in candidates) {
        NSHTTPCookie *cookie = entry[@"cookie"];
        if (!values[cookie.name]) values[cookie.name] = cookie.value;
    }
    // 捕获头兜底收紧：同 host 才可补缺且会话键以最新请求为准；
    // 同注册域不同 host（如 live 捕获 -> www）只在过滤后无会话时补会话键；
    // 不同注册域（amemv/snssdk -> douyin）与 config 未知 host 不整头跨域复用。
    // 1.0.5 登陆态用满：抖音自身请求捕获头是最新登陆态，新鲜（10分钟内）时优先于
    // 存储 Cookie（存储可能滞后/旧会话）；过期（10-30分钟）只补缺回退存储。
    // 同 host 新鲜捕获全键优先；同注册域（如 live 捕获 -> www）新鲜时登陆键优先；
    // 不同注册域不整头跨域，只在无会话时补会话键。只发抖音自家域名。
    NSString *capturedHost = nil; NSTimeInterval capturedAge = 0;
    NSDictionary *captured = DyyinFansWebCapturedValuesAgeV102(&capturedHost, &capturedAge);
    if (captured.count) {
        BOOL sameHost = [capturedHost.lowercaseString isEqual:host];
        BOOL sameBase = DyyinFansWebRegistrableBaseV102(capturedHost).length &&
            [DyyinFansWebRegistrableBaseV102(capturedHost) isEqual:DyyinFansWebRegistrableBaseV102(host)];
        BOOL storageHasSession = DyyinFansWebValuesHaveSessionV102(values);
        BOOL capturedFresh = capturedAge >= 0 && capturedAge <= 600;
        if (sameHost && capturedFresh) {
            for (NSString *name in captured) if ([captured[name] length]) values[name] = captured[name];
        } else if (sameHost) {
            for (NSString *name in captured) if (!values[name]) values[name] = captured[name];
            for (NSString *name in DyyinFansWebSessionNamesV102())
                if ([captured[name] length]) values[name] = captured[name];
        } else if (sameBase && capturedFresh) {
            for (NSString *name in DyyinFansWebLoginKeyNamesV102())
                if ([captured[name] length]) values[name] = captured[name];
            for (NSString *name in captured) if (!values[name]) values[name] = captured[name];
        } else if ((sameBase || [capturedHost isEqual:@"config"]) && !storageHasSession) {
            for (NSString *name in DyyinFansWebSessionNamesV102())
                if ([captured[name] length] && !values[name]) values[name] = captured[name];
        }
    }
    return values;
}
static NSString *DyyinFansWebCookieForOriginPathV102(NSString *origin, NSString *path) {
    NSString *host = [NSURL URLWithString:origin].host.lowercaseString ?: @"";
    NSDictionary *values = DyyinFansWebCookieValuesForHostPathV102(host, path);
    if (!DyyinFansWebValuesHaveSessionV102(values)) return @"";
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSString *name in [values.allKeys sortedArrayUsingSelector:@selector(compare:)])
        [pairs addObject:[NSString stringWithFormat:@"%@=%@", name, values[name]]];
    return [pairs componentsJoinedByString:@"; "];
}
NSString *DyyinFansWebCookieSummaryV102(void) {
    DyyinFansWebRefreshCookiesV102(nil);
    NSString *meta = nil, *capture = nil;
    @synchronized (DyyinFansWebClientV103.class) {
        meta = DyyinFansWebCookieMetaV102;
        NSString *current = DyyinCurrentAccountID() ?: @"";
        BOOL fresh = DyyinFansWebCapturedAtV102 && [DyyinFansWebCapturedAtV102 timeIntervalSinceNow] > -1800 &&
            (!DyyinFansWebCapturedAccountV102.length || !current.length || [DyyinFansWebCapturedAccountV102 isEqual:current]);
        NSTimeInterval age = DyyinFansWebCapturedAtV102 ? -[DyyinFansWebCapturedAtV102 timeIntervalSinceNow] : 0;
        capture = fresh ? [NSString stringWithFormat:@" 请求头捕获有(%@,%@%.0f分钟)",
            DyyinFansWebCapturedHostV102 ?: @"", age <= 600 ? @"新鲜优先" : @"过期回退存储", age / 60.0] : @" 请求头捕获无";
    }
    // 按域过滤后的 live/www 会话有无分开报（只报个数/有无，不报值）：
    // www 本地未发到底是无匹配域会话还是风控停机，诊断一眼分清。
    NSDictionary *liveValues = DyyinFansWebCookieValuesForHostPathV102(@"live.douyin.com", @"/webcast/fansclub/club_user_list/");
    NSDictionary *wwwValues = DyyinFansWebCookieValuesForHostPathV102(@"www.douyin.com", @"/aweme/v1/web/user/profile/self/");
    NSMutableArray *present = [NSMutableArray array], *missing = [NSMutableArray array];
    for (NSString *name in DyyinFansWebLoginKeyNamesV102()) {
        if ([liveValues[name] length] || [wwwValues[name] length]) [present addObject:name];
        else [missing addObject:name];
    }
    NSString *filtered = [NSString stringWithFormat:@" 按域过滤live会话%@(%lu个) www会话%@(%lu个) 登陆键有:%@ 缺:%@",
        DyyinFansWebValuesHaveSessionV102(liveValues) ? @"有" : @"无", (unsigned long)liveValues.count,
        DyyinFansWebValuesHaveSessionV102(wwwValues) ? @"有" : @"无", (unsigned long)wwwValues.count,
        present.count ? [present componentsJoinedByString:@","] : @"无",
        missing.count ? [missing componentsJoinedByString:@","] : @"无"];
    return [[(meta ?: @"账号Cookie:读取中（查询时现读）") stringByAppendingString:filtered] stringByAppendingString:capture];
}
BOOL DyyinFansWebConnectedV102(void) {
    DyyinFansWebRefreshCookiesV102(nil);
    return DyyinFansWebValuesHaveSessionV102(DyyinFansWebCookieValuesForHostPathV102(@"live.douyin.com", @"/")) ||
           DyyinFansWebValuesHaveSessionV102(DyyinFansWebCookieValuesForHostPathV102(@"www.douyin.com", @"/"));
}
static NSString *DyyinFansEncode(NSString *text) {
    return [[text stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789*-._"]] stringByReplacingOccurrencesOfString:@"%20" withString:@"+"];
}
// msToken 稳定化：每请求随机新 token 等于每请求换一台新电脑，是异地登录风控主因之一；
// 但优先用 Cookie 自带 msToken 后真机 t0 全打码（上一版随机 token 时 t0 未打码100/100），
// 疑似 App 的 msToken 与桌面网页指纹不匹配被降级脱敏。取舍：稳定自生成一个 token 持久化复用
// （同一台"电脑"、不换设备防异地），不用 Cookie 里的；t0 全打码时冷却轮换一次（见下）。
static NSString *DyyinFansWebGenerateMSTokenV102(void) {
    NSString *alphabet = @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789="; NSMutableString *token = [NSMutableString string];
    for (NSUInteger i=0;i<107;i++) [token appendFormat:@"%C",[alphabet characterAtIndex:arc4random_uniform((uint32_t)alphabet.length)]];
    return token;
}
static NSString *const DyyinFansWebMSTokenKeyV102 = @"dyyin.webMSToken.v1";
static NSString *const DyyinFansWebMSTokenOverrideKeyV102 = @"dyyin.webMSTokenOverride.v1";
static NSString *const DyyinFansWebMSTokenRotatedAtKeyV102 = @"dyyin.webMSTokenRotatedAt.v1";
static NSString *DyyinFansWebMSTokenSourceValueV102 = @"稳定自生成";
NSString *DyyinFansWebMSTokenSourceV102(void) {
    @synchronized (DyyinFansWebClientV103.class) {
        if ([DyyinPreferences() boolForKey:DyyinFansWebMSTokenOverrideKeyV102]) return @"轮换后稳定自生成";
        return DyyinFansWebMSTokenSourceValueV102;
    }
}
static NSString *DyyinFansWebMSTokenV102(void) {
    @synchronized (DyyinFansWebClientV103.class) {
        NSUserDefaults *prefs = DyyinPreferences();
        NSString *saved = [prefs stringForKey:DyyinFansWebMSTokenKeyV102];
        if (saved.length >= 80) return saved;
        NSString *token = DyyinFansWebGenerateMSTokenV102();
        [prefs setObject:token forKey:DyyinFansWebMSTokenKeyV102];
        return token;
    }
}
static void DyyinFansWebRotateMSTokenV102(void) {
    @synchronized (DyyinFansWebClientV103.class) {
        NSUserDefaults *prefs = DyyinPreferences();
        [prefs setObject:DyyinFansWebGenerateMSTokenV102() forKey:DyyinFansWebMSTokenKeyV102];
        [prefs setBool:YES forKey:DyyinFansWebMSTokenOverrideKeyV102];
        [prefs setDouble:NSDate.date.timeIntervalSince1970 forKey:DyyinFansWebMSTokenRotatedAtKeyV102];
    }
}
BOOL DyyinFansWebRotateMSTokenForMaskedV102(void) {
    if (DyyinFansWebRiskReasonV102()) return NO; // 风控/验证码期不轮换 token、不重试打码探针
    @synchronized (DyyinFansWebClientV103.class) {
        NSTimeInterval last = [DyyinPreferences() doubleForKey:DyyinFansWebMSTokenRotatedAtKeyV102];
        if (last > 0 && NSDate.date.timeIntervalSince1970 - last < 1800) return NO;
    }
    DyyinFansWebRotateMSTokenV102();
    return YES;
}
// 登录冲突/风控停机：撞上就停本轮 web 请求一段冷却时间，不重试风暴。只存停因与截止时间，不存任何 token/Cookie。
static NSString *const DyyinFansWebRiskUntilKeyV102 = @"dyyin.webRiskUntil.v1";
static NSString *const DyyinFansWebRiskReasonKeyV102 = @"dyyin.webRiskReason.v1";
static NSInteger DyyinFansWebConsecutiveAuthV102 = 0;
static NSInteger DyyinFansWebConsecutiveRateV102 = 0;
static NSInteger DyyinFansWebConsecutiveSoft8V102 = 0; // status=8 软拒绝连续计数（旧版不风控打法）
NSString *DyyinFansWebRiskReasonV102(void) {
    @synchronized (DyyinFansWebClientV103.class) {
        NSUserDefaults *prefs = DyyinPreferences();
        NSTimeInterval until = [prefs doubleForKey:DyyinFansWebRiskUntilKeyV102];
        if (until <= NSDate.date.timeIntervalSince1970) {
            if (until > 0) { [prefs removeObjectForKey:DyyinFansWebRiskUntilKeyV102]; [prefs removeObjectForKey:DyyinFansWebRiskReasonKeyV102]; }
            return nil;
        }
        // 旧残留冷却上限钳制：任何来源写入的冷却最长600秒，超长残留按600秒封顶，避免跨查询久堵。
        if (until - NSDate.date.timeIntervalSince1970 > 600) {
            until = NSDate.date.timeIntervalSince1970 + 600;
            [prefs setDouble:until forKey:DyyinFansWebRiskUntilKeyV102];
        }
        NSString *reason = [prefs stringForKey:DyyinFansWebRiskReasonKeyV102];
        // 旧版误判冷却迁移清除：401 与单次 status=8（旧文案无「连续3次」）都不该全局停机。
        if ([reason containsString:@"状态码 401"] ||
            ([reason containsString:@"状态码 8"] && ![reason containsString:@"连续3次"])) {
            [prefs removeObjectForKey:DyyinFansWebRiskUntilKeyV102];
            [prefs removeObjectForKey:DyyinFansWebRiskReasonKeyV102];
            return nil;
        }
        return reason.length ? reason : @"登录冲突/风控";
    }
}
NSTimeInterval DyyinFansWebRiskUntilV102(void) {
    @synchronized (DyyinFansWebClientV103.class) {
        NSTimeInterval until = [DyyinPreferences() doubleForKey:DyyinFansWebRiskUntilKeyV102];
        return until > NSDate.date.timeIntervalSince1970 ? until : 0;
    }
}
NSInteger DyyinFansWebRiskRemainingSecondsV102(void) {
    NSTimeInterval until = DyyinFansWebRiskUntilV102();
    return until > 0 ? MAX((NSInteger)ceil(until - NSDate.date.timeIntervalSince1970), 1) : 0;
}
static void DyyinFansWebStopForRiskV102(NSString *reason, NSTimeInterval cooldown) {
    @synchronized (DyyinFansWebClientV103.class) {
        NSUserDefaults *prefs = DyyinPreferences();
        NSTimeInterval existing = [prefs doubleForKey:DyyinFansWebRiskUntilKeyV102];
        NSTimeInterval target = NSDate.date.timeIntervalSince1970 + MIN(cooldown, 600);
        // 只延长不缩短：已在冷却中时新风控证据可续到 target，但不因重复查询把截止越推越远封顶600秒/次。
        if (target > existing) [prefs setDouble:target forKey:DyyinFansWebRiskUntilKeyV102];
        [prefs setObject:reason forKey:DyyinFansWebRiskReasonKeyV102];
    }
}
static BOOL DyyinFansWebNoteExternalOnlyV102 = NO;
static void DyyinFansWebNoteStatusV102(NSInteger status) {
    @synchronized (DyyinFansWebClientV103.class) {
        if (status == 0) { // 任一 web 请求真成功即证明冷却已过/误判残留，清持久化冷却（探活成功清冷却）。
            DyyinFansWebConsecutiveAuthV102 = 0; DyyinFansWebConsecutiveRateV102 = 0; DyyinFansWebConsecutiveSoft8V102 = 0;
            NSUserDefaults *prefs = DyyinPreferences();
            [prefs removeObjectForKey:DyyinFansWebRiskUntilKeyV102];
            [prefs removeObjectForKey:DyyinFansWebRiskReasonKeyV102];
            return;
        }
        // 外部通道(native)状态同步：已在冷却中只记不停、不刷新延长截止，避免每次查询把10分钟越推越远。
        if (DyyinFansWebNoteExternalOnlyV102 &&
            [DyyinPreferences() doubleForKey:DyyinFansWebRiskUntilKeyV102] > NSDate.date.timeIntervalSince1970) return;
        // status=8 软拒绝（旧版脱敏修复包打法）：单次只记诊断计数、不冷却、不停机；
        // 连续3次才120秒短冷却。10001/10011/429/验证码/401/403 仍立即停（见下）。
        if (status == 8) {
            DyyinFansWebConsecutiveSoft8V102++;
            if (DyyinFansWebConsecutiveSoft8V102 >= 3) {
                DyyinFansWebConsecutiveSoft8V102 = 0;
                DyyinFansWebStopForRiskV102(@"status=8 软拒绝连续3次（状态码 8）", 120);
            }
            return;
        }
        if (status == 20003) {
            DyyinFansWebStopForRiskV102(@"登录冲突/签名被拒（20003）", 600);
            return;
        }
        if (status == 1001 || status == -1011 || status == -1012) {
            DyyinFansWebStopForRiskV102([NSString stringWithFormat:@"登录冲突/风控验证码（状态码 %ld）", (long)status], 600);
            return;
        }
        if (status == 10001 || status == 10011 || status == 429) {
            DyyinFansWebStopForRiskV102([NSString stringWithFormat:@"接口风控限流（状态码 %ld）", (long)status], 300);
            return;
        }
        if (status == 401 || status == 403) {
            DyyinFansWebStopForRiskV102([NSString stringWithFormat:@"Web 请求被拒/风控验证码（HTTP %ld）", (long)status], 600);
            return;
        }
    }
}
void DyyinFansWebNoteExternalStatusV102(NSInteger status) {
    // native 成员 -11001 是接口权限/参数拒绝，不直接停 web；其余风控码与 web 同停机，
    // 但已在冷却中时外部状态不刷新延长（防每次查询续命10分钟）。
    if (status == -11001) return;
    @synchronized (DyyinFansWebClientV103.class) {
        DyyinFansWebNoteExternalOnlyV102 = YES;
        DyyinFansWebNoteStatusV102(status);
        DyyinFansWebNoteExternalOnlyV102 = NO;
    }
}
NSString *DyyinFansWebSoftRejectSummaryV102(void) {
    @synchronized (DyyinFansWebClientV103.class) {
        return [NSString stringWithFormat:@"status8软拒绝连续%ld/3（单次只记诊断不冷却，连续3次才120秒短冷却）",
            (long)DyyinFansWebConsecutiveSoft8V102];
    }
}
static BOOL DyyinFansWebBodyLooksCaptchaV102(id body) {
    if (![body isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in @[@"status_msg", @"message", @"msg", @"prompts", @"title", @"verify_msg", @"captcha_msg"]) {
        id value = body[key];
        NSString *text = [value isKindOfClass:NSString.class] ? value :
            ([value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) ?
                [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:value options:0 error:nil] ?: [NSData data]
                                      encoding:NSUTF8StringEncoding] : @"";
        NSString *lower = text.lowercaseString ?: @"";
        if ([text containsString:@"验证码"] || [text containsString:@"滑块"] ||
            [text containsString:@"完成验证"] || [lower containsString:@"captcha"] ||
            [lower containsString:@"verify_center"] || [lower containsString:@"risk_control"])
            return YES;
    }
    return NO;
}
static void DyyinFansWebGateReleaseV102(NSUInteger token);
@interface DyyinFansWebClientV103 () <NSURLSessionDataDelegate>
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, strong) NSURLSessionDataTask *task;
@property(nonatomic, strong) NSMutableData *data;
@property(nonatomic, copy) DyyinFansWebReplyV102 completion;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL rawResponse; // getLivePath: status_code 非 0 也原样返回 JSON
@property(nonatomic) NSUInteger maxBytes;
@property(nonatomic) NSUInteger gateToken;
@end
@implementation DyyinFansWebClientV103
- (instancetype)init {
    if ((self = [super init])) _priority = DyyinFansWebPriorityNormalV102;
    return self;
}
- (void)releaseGate {
    NSUInteger token = 0;
    @synchronized (self) { token = self.gateToken; self.gateToken = 0; }
    if (token) DyyinFansWebGateReleaseV102(token);
}
- (void)cancel {
    self.generation++; self.completion = nil; self.rawResponse = NO; self.maxBytes = 0; [self.session invalidateAndCancel]; self.session = nil; self.task = nil; self.data = nil; [self releaseGate];
}
- (void)finish:(id)value error:(NSError *)error {
    DyyinFansWebReplyV102 completion = self.completion; [self cancel]; if (completion) completion(value,error);
}
- (void)requestURLInternal:(NSString *)url origin:(NSString *)origin cookie:(NSString *)cookie quick:(BOOL)quick {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.HTTPCookieStorage = nil; config.URLCache = nil; config.timeoutIntervalForRequest = quick ? 6 : 12; config.timeoutIntervalForResource = quick ? 8 : 15;
    self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    if (cookie.length) [request setValue:cookie forHTTPHeaderField:@"Cookie"];
    [request setValue:DyyinFansWebUAV102 forHTTPHeaderField:@"User-Agent"]; [request setValue:[origin stringByAppendingString:@"/"] forHTTPHeaderField:@"Referer"];
    [request setValue:origin forHTTPHeaderField:@"Origin"];
    [request setValue:@"same-site" forHTTPHeaderField:@"Sec-Fetch-Site"];
    [request setValue:@"cors" forHTTPHeaderField:@"Sec-Fetch-Mode"];
    [request setValue:@"empty" forHTTPHeaderField:@"Sec-Fetch-Dest"];
    // 原理资料：指纹头须与 UA 版本自洽，缺失可能静默降级（200 但昵称全空）。
    [request setValue:@"\"Google Chrome\";v=\"135\", \"Chromium\";v=\"135\", \"Not.A/Brand\";v=\"24\"" forHTTPHeaderField:@"sec-ch-ua"];
    [request setValue:@"?0" forHTTPHeaderField:@"sec-ch-ua-mobile"];
    [request setValue:@"\"Windows\"" forHTTPHeaderField:@"sec-ch-ua-platform"];
    [request setValue:@"application/json, text/plain, */*" forHTTPHeaderField:@"Accept"]; [request setValue:@"zh-CN,zh;q=0.9" forHTTPHeaderField:@"Accept-Language"];
    self.data = [NSMutableData data]; self.task = [self.session dataTaskWithRequest:request]; [self.task resume];
}
// 全局串行限速优先队列：所有 web 请求共用，同时只跑一个、两次开始间隔至少约 1.2 秒，
// 禁止多链并行打 web 触发异地登录风控。排队按优先级（真名/房管探针 > 扩容深分页 > 名册分页），
// 同级先到先跑；名册几十页不会把进房/t0 探针堵在后面。只是变慢/换序，不丢请求。
static dispatch_queue_t DyyinFansWebGateQueueV102(void) {
    static dispatch_queue_t queue = nil; static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("dyyin.fansweb.gate", DISPATCH_QUEUE_SERIAL); });
    return queue;
}
static NSMutableArray *DyyinFansWebGatePendingV102 = nil;
static BOOL DyyinFansWebGateRunningV102 = NO;
static BOOL DyyinFansWebGateSchedulePendingV102 = NO;
static NSUInteger DyyinFansWebGateRunningTokenV102 = 0;
static NSString *DyyinFansWebGateRunningLabelV102 = nil;
static NSDate *DyyinFansWebGateLastStartV102 = nil;
static NSUInteger DyyinFansWebGateSeqV102 = 0;
static void DyyinFansWebGateScheduleV102(void); // 前置声明
static void DyyinFansWebGateReleaseV102(NSUInteger token) {
    dispatch_async(DyyinFansWebGateQueueV102(), ^{
        if (!DyyinFansWebGateRunningV102 || DyyinFansWebGateRunningTokenV102 != token) return;
        DyyinFansWebGateRunningV102 = NO; DyyinFansWebGateRunningTokenV102 = 0; DyyinFansWebGateRunningLabelV102 = nil;
        DyyinFansWebGateScheduleV102();
    });
}
NSString *DyyinFansWebQueueSummaryV102(void) {
    __block NSString *summary = @"";
    dispatch_sync(DyyinFansWebGateQueueV102(), ^{
        NSInteger crit = 0, high = 0, normal = 0, low = 0;
        for (NSDictionary *e in DyyinFansWebGatePendingV102 ?: @[]) {
            switch ([e[@"priority"] integerValue]) {
                case DyyinFansWebPriorityCriticalV102: crit++; break;
                case DyyinFansWebPriorityHighV102: high++; break;
                case DyyinFansWebPriorityLowV102: low++; break;
                default: normal++; break;
            }
        }
        summary = [NSString stringWithFormat:@"正在跑:%@ 排队 探针%ld 扩容%ld 普通%ld 名册%ld",
            DyyinFansWebGateRunningV102 ? (DyyinFansWebGateRunningLabelV102.length ? DyyinFansWebGateRunningLabelV102 : @"web请求") : @"无",
            (long)crit, (long)high, (long)normal, (long)low];
    });
    return summary;
}
static void DyyinFansWebGateScheduleV102(void) {
    // 只能在 gate 队列上调用
    if (DyyinFansWebGateRunningV102 || !DyyinFansWebGatePendingV102.count) return;
    NSTimeInterval wait = DyyinFansWebGateLastStartV102 ? 1.2 - [NSDate.date timeIntervalSinceDate:DyyinFansWebGateLastStartV102] : 0;
    if (wait > 0) {
        if (DyyinFansWebGateSchedulePendingV102) return;
        DyyinFansWebGateSchedulePendingV102 = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), DyyinFansWebGateQueueV102(), ^{
            DyyinFansWebGateSchedulePendingV102 = NO;
            DyyinFansWebGateScheduleV102();
        });
        return;
    }
    NSDictionary *best = nil;
    for (NSDictionary *e in DyyinFansWebGatePendingV102) {
        if (!best || [e[@"priority"] integerValue] > [best[@"priority"] integerValue]
            || ([e[@"priority"] integerValue] == [best[@"priority"] integerValue]
                && [e[@"seq"] unsignedIntegerValue] < [best[@"seq"] unsignedIntegerValue]))
            best = e;
    }
    [DyyinFansWebGatePendingV102 removeObject:best];
    NSUInteger token = [best[@"seq"] unsignedIntegerValue];
    DyyinFansWebGateRunningV102 = YES; DyyinFansWebGateRunningTokenV102 = token;
    DyyinFansWebGateRunningLabelV102 = best[@"label"];
    DyyinFansWebGateLastStartV102 = NSDate.date;
    BOOL (^start)(void) = best[@"start"];
    // 兜底超时放行，避免某个回调丢失把队列永久堵死；正常完成/取消会提前 release。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25 * NSEC_PER_SEC)), DyyinFansWebGateQueueV102(), ^{
        if (DyyinFansWebGateRunningV102 && DyyinFansWebGateRunningTokenV102 == token) {
            DyyinFansWebGateRunningV102 = NO; DyyinFansWebGateRunningTokenV102 = 0; DyyinFansWebGateRunningLabelV102 = nil;
            DyyinFansWebGateScheduleV102();
        }
    });
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!start()) DyyinFansWebGateReleaseV102(token); // 已取消/过期，不占槽
    });
}
- (void)requestURL:(NSString *)url origin:(NSString *)origin cookie:(NSString *)cookie quick:(BOOL)quick generation:(NSUInteger)generation {
    __weak typeof(self) weak = self;
    dispatch_async(DyyinFansWebGateQueueV102(), ^{
        if (!DyyinFansWebGatePendingV102) DyyinFansWebGatePendingV102 = [NSMutableArray new];
        NSUInteger seq = ++DyyinFansWebGateSeqV102;
        NSString *label = self.queueLabel.length ? self.queueLabel : @"web请求";
        BOOL (^start)(void) = ^{
            __strong typeof(weak) strong = weak;
            if (!strong || strong.generation != generation || !strong.completion) return NO;
            @synchronized (strong) { strong.gateToken = seq; }
            [strong requestURLInternal:url origin:origin cookie:cookie quick:quick];
            return YES;
        };
        [DyyinFansWebGatePendingV102 addObject:@{@"priority": @(self.priority), @"seq": @(seq),
                                              @"label": label, @"start": [start copy]}];
        DyyinFansWebGateScheduleV102();
    });
}
- (void)get:(NSString *)route params:(NSDictionary *)params completion:(DyyinFansWebReplyV102)completion {
    BOOL probe = self.allowRiskProbeOnce && ([route isEqual:@"lookup"] || [route isEqual:@"search"]);
    self.allowRiskProbeOnce = NO; // 单次探活，用完即收回，名册/批量请求仍被冷却拦
    [self cancel];
    NSString *risk = DyyinFansWebRiskReasonV102();
    if (risk && !probe) { completion(nil, DyyinFansError(401, [NSString stringWithFormat:@"本地未发请求：%@，风控/验证码冷却中（剩%ld秒），已暂停自动请求，请完成抖音验证后手动继续。", risk, (long)DyyinFansWebRiskRemainingSecondsV102()])); return; }
    BOOL live = [@[@"card",@"members",@"user"] containsObject:route], lookup = [route isEqual:@"lookup"];
    NSDictionary *routes = @{@"card":DyyinFansPrivate(DyyinFansCardPath),@"members":DyyinFansPrivate(DyyinFansMembersPath),@"user":DyyinFansPrivate(DyyinFansLiveUserPath),@"lookup":DyyinFansPrivate(DyyinFansLookupPath),@"lookupSigned":DyyinFansPrivate(DyyinFansLookupPath),@"profile":DyyinFansPrivate(DyyinFansProfilePath),@"search":DyyinFansPrivate(DyyinFansSearchPath),@"discover":DyyinFansPrivate(DyyinFansDiscoverPath)};
    NSString *path = routes[route], *origin = live ? DyyinFansPrivate(DyyinFansLiveOrigin) : DyyinFansPrivate(DyyinFansWebOriginV102);
    if (!path) { completion(nil,DyyinFansError(400,@"不支持的查询。")); return; }
    if (!self.queueLabel.length) self.queueLabel = route;
    self.completion = completion; NSUInteger generation = self.generation;
    __weak typeof(self) weak = self;
    DyyinFansWebRefreshCookiesV102(^{
        __strong typeof(weak) self = weak;
        if (!self || self.generation != generation || !self.completion) return;
        NSString *cookie = DyyinFansWebCookieForOriginPathV102(origin, path);
        // 无匹配域会话 Cookie 不发必失败请求（本地 err401，不计限流）；lookup 解析路可游客。
        if (!lookup && !cookie.length) { [self finish:nil error:DyyinFansError(401,[NSString stringWithFormat:@"本地未发请求：%@ 无匹配域会话Cookie，请确认抖音登录状态后重试。", [NSURL URLWithString:origin].host ?: @""])]; return; }
    NSMutableDictionary *query = [@{@"aid":@"6383",@"app_name":@"douyin_web",@"live_id":@"1",@"device_platform":@"web",@"language":@"zh-CN",@"enter_source":@"",@"cookie_enabled":@"true"} mutableCopy];
    if (!live) [query removeAllObjects];
    if ([route isEqual:@"card"] || (!live && !lookup)) [query addEntriesFromDictionary:@{@"channel":@"channel_pc_web",@"pc_client_type":@"1",@"pc_libra_divert":@"Windows",@"update_version_code":@"170400",@"version_code":@"170400",@"version_name":@"17.4.0",@"cookie_enabled":@"true",@"screen_width":@"1920",@"screen_height":@"1080",@"browser_language":@"zh-CN",@"browser_platform":@"Win32",@"browser_name":@"Chrome",@"browser_version":@"135.0.0.0",@"browser_online":@"true",@"engine_name":@"Blink",@"engine_version":@"135.0.0.0",@"os_name":@"Windows",@"os_version":@"10",@"cpu_core_num":@"8",@"device_memory":@"8",@"platform":@"PC",@"downlink":@"10",@"effective_type":@"4g",@"round_trip_time":@"50"}];
    if ([route isEqual:@"card"]) [query addEntriesFromDictionary:@{@"click_source":@"pc_audience_list",@"width":@"394",@"height":@"853"}];
    if (!live && !lookup) [query addEntriesFromDictionary:@{@"device_platform":@"webapp",@"aid":@"6383"}];
    if ([route isEqual:@"user"]) [query addEntriesFromDictionary:@{@"room_id":@"0",@"packed_level":@"2",@"with_host_info":@"1",@"source":@"0",@"request_from":@"",@"target_display_role":@"0"}];
    [query addEntriesFromDictionary:params];
    if (!lookup) query[@"msToken"] = DyyinFansWebMSTokenV102();
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in [query.allKeys sortedArrayUsingSelector:@selector(compare:)]) [parts addObject:[NSString stringWithFormat:@"%@=%@",DyyinFansEncode(key),DyyinFansEncode(DyyinFansString(query[key]))]];
    NSString *unsignedQuery = [parts componentsJoinedByString:@"&"];
    if (lookup) { [self requestURL:[NSString stringWithFormat:@"%@%@?%@",origin,path,unsignedQuery] origin:origin cookie:cookie quick:YES generation:generation]; return; }
    [self sendSignedQuery:unsignedQuery origin:origin path:path cookie:cookie generation:generation];
    });
}
// a_bogus 签名后发送：get: 与 getLivePath: 共用同一签名逻辑，不复制两份。
- (void)sendSignedQuery:(NSString *)unsignedQuery origin:(NSString *)origin path:(NSString *)path cookie:(NSString *)cookie generation:(NSUInteger)generation {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        @autoreleasepool {
            JSContext *context = [JSContext new]; [context evaluateScript:DyyinFansSignerSource()];
            JSValue *value = [context[DyyinFansPrivate(DyyinFansSignatureFunction)] callWithArguments:@[unsignedQuery,DyyinFansWebUAV102]];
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
- (void)getLivePath:(NSString *)path params:(NSDictionary *)params completion:(DyyinFansWebReplyV102)completion {
    [self cancel];
    NSString *risk = DyyinFansWebRiskReasonV102();
    if (risk) { completion(nil, DyyinFansError(401, [NSString stringWithFormat:@"本地未发请求：%@，风控/验证码冷却中（剩%ld秒），已暂停自动请求，请完成抖音验证后手动继续。", risk, (long)DyyinFansWebRiskRemainingSecondsV102()])); return; }
    if (!path.length) { completion(nil,DyyinFansError(400,@"不支持的查询。")); return; }
    if (!self.queueLabel.length) self.queueLabel = path;
    self.completion = completion; self.rawResponse = YES; self.maxBytes = 8000000; // 成员 count=100 行体量大，放宽上限
    NSUInteger generation = self.generation;
    __weak typeof(self) weak = self;
    DyyinFansWebRefreshCookiesV102(^{
        __strong typeof(weak) self = weak;
        if (!self || self.generation != generation || !self.completion) return;
        NSString *cookie = DyyinFansWebCookieForOriginPathV102(DyyinFansPrivate(DyyinFansLiveOrigin), path);
        // 粉丝团成员等 live 接口必须登录态：按域过滤后仍无会话就不发请求（本地 err401，不计限流）。
        if (!cookie.length) { [self finish:nil error:DyyinFansError(401,@"本地未发请求：live.douyin.com 无匹配域会话Cookie，请确认抖音登录状态后重试。")]; return; }
    NSMutableDictionary *query = [@{@"aid":@"6383",@"app_name":@"douyin_web",@"live_id":@"1",@"device_platform":@"web",@"language":@"zh-CN",@"enter_source":@"",@"cookie_enabled":@"true"} mutableCopy];
    [query addEntriesFromDictionary:params]; // 调用方同名参数覆盖默认
    // 空字符串值=删掉该默认参数（enter_source 空值是资料 LIVE_COMMON 原样，保留）
    for (NSString *key in [query.allKeys copy]) if (![key isEqual:@"enter_source"] && [query[key] isKindOfClass:NSString.class] && ![query[key] length]) [query removeObjectForKey:key];
    query[@"msToken"] = DyyinFansWebMSTokenV102();
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in [query.allKeys sortedArrayUsingSelector:@selector(compare:)]) [parts addObject:[NSString stringWithFormat:@"%@=%@",DyyinFansEncode(key),DyyinFansEncode(DyyinFansString(query[key]))]];
    [self sendSignedQuery:[parts componentsJoinedByString:@"&"] origin:DyyinFansPrivate(DyyinFansLiveOrigin) path:path cookie:cookie generation:generation];
    });
}
- (void)getWebPath:(NSString *)path params:(NSDictionary *)params completion:(DyyinFansWebReplyV102)completion {
    [self cancel];
    NSString *risk = DyyinFansWebRiskReasonV102();
    if (risk) { completion(nil, DyyinFansError(401, [NSString stringWithFormat:@"本地未发请求：%@，风控/验证码冷却中（剩%ld秒），已暂停自动请求，请完成抖音验证后手动继续。", risk, (long)DyyinFansWebRiskRemainingSecondsV102()])); return; }
    if (!path.length) { completion(nil,DyyinFansError(400,@"不支持的查询。")); return; }
    if (!self.queueLabel.length) self.queueLabel = path;
    self.completion = completion; self.rawResponse = YES; self.maxBytes = 8000000;
    NSUInteger generation = self.generation;
    __weak typeof(self) weak = self;
    DyyinFansWebRefreshCookiesV102(^{
        __strong typeof(weak) self = weak;
        if (!self || self.generation != generation || !self.completion) return;
        NSString *cookie = DyyinFansWebCookieForOriginPathV102(DyyinFansPrivate(DyyinFansWebOriginV102), path);
        if (!cookie.length) { [self finish:nil error:DyyinFansError(401,@"本地未发请求：www.douyin.com 无匹配域会话Cookie，请确认抖音登录状态后重试。")]; return; }
    NSMutableDictionary *query = [@{@"device_platform":@"webapp",@"aid":@"6383",@"channel":@"channel_pc_web",@"pc_client_type":@"1",@"pc_libra_divert":@"Windows",@"update_version_code":@"170400",@"version_code":@"170400",@"version_name":@"17.4.0",@"cookie_enabled":@"true",@"screen_width":@"1920",@"screen_height":@"1080",@"browser_language":@"zh-CN",@"browser_platform":@"Win32",@"browser_name":@"Chrome",@"browser_version":@"135.0.0.0",@"browser_online":@"true",@"engine_name":@"Blink",@"engine_version":@"135.0.0.0",@"os_name":@"Windows",@"os_version":@"10",@"cpu_core_num":@"8",@"device_memory":@"8",@"platform":@"PC",@"downlink":@"10",@"effective_type":@"4g",@"round_trip_time":@"50"} mutableCopy];
    [query addEntriesFromDictionary:params];
    for (NSString *key in [query.allKeys copy]) if ([query[key] isKindOfClass:NSString.class] && ![query[key] length]) [query removeObjectForKey:key];
    query[@"msToken"] = DyyinFansWebMSTokenV102();
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in [query.allKeys sortedArrayUsingSelector:@selector(compare:)]) [parts addObject:[NSString stringWithFormat:@"%@=%@",DyyinFansEncode(key),DyyinFansEncode(DyyinFansString(query[key]))]];
    [self sendSignedQuery:[parts componentsJoinedByString:@"&"] origin:DyyinFansPrivate(DyyinFansWebOriginV102) path:path cookie:cookie generation:generation];
    });
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil); if (session == self.session) { DyyinFansWebNoteStatusV102(403); [self finish:nil error:DyyinFansError(403,@"HTTP 403：Web 请求被拒/风控验证码，已暂停自动请求，请完成抖音验证后手动继续。")]; }
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
    BOOL valid = session == self.session && code == 200 && response.expectedContentLength <= (long long)(self.maxBytes ?: 2000000);
    completionHandler(valid ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
    if (session == self.session && !valid) {
        if (code == 401 || code == 403 || code == 429) DyyinFansWebNoteStatusV102(code);
        NSString *message = (code == 401 || code == 403 || code == 429) ?
            [NSString stringWithFormat:@"HTTP %ld：服务器拒绝/风控验证码，已暂停自动请求，请完成抖音验证后手动继续。", (long)code] :
            @"暂时无法查询，请稍后重试。";
        [self finish:nil error:DyyinFansError(code, message)];
    }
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
    if (status) DyyinFansWebNoteStatusV102(status.integerValue);
    if (DyyinFansWebBodyLooksCaptchaV102(value)) {
        DyyinFansWebStopForRiskV102(@"风控验证码（滑块验证）", 600);
        if (!self.rawResponse) { [self finish:nil error:DyyinFansError(401,@"风控验证码：请完成抖音滑块验证后手动继续，已暂停自动请求。")]; return; }
    }
    if (self.rawResponse) { [self finish:value error:nil]; return; } // 调用方自行判读 status_code
    if ([value[@"status_code"] isEqual:@8]) { [self finish:nil error:DyyinFansError(8,@"status=8 软拒绝（单次不冷却，连续3次才短冷却）。")]; return; }
    if ([value[@"status_code"] isEqual:@20003] || [value[@"status_code"] isEqual:@1001]) { [self finish:nil error:DyyinFansError(401,@"当前查询未获通过，请确认抖音登录状态后重试。")]; return; }
    // 保留接口真实状态码（10001/10011 限流等），不要压成 502，否则上层无法分类/降速重试/换路。
    if (!status) { [self finish:nil error:DyyinFansError(502,@"查询未完成，请稍后重试。")]; return; }
    if (status.integerValue != 0) { [self finish:nil error:DyyinFansError(status.integerValue,@"查询未完成，请稍后重试。")]; return; }
    [self finish:value error:nil];
}
@end
