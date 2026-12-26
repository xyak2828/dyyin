// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansService.h"
#import "DyyinFansPolicy.h"
#import "DyyinFansWeb.h"
#import "DyyinFansPrivate.h"
#import "DyyinAccountScope.h"
#import "DyyinRadarLookup.h"
#import "DyyinFansCheckinPolicy.h"
#import "DyyinLiveRequest.h"
#import "DyyinLiveAnalysisTransport.h"
#import "DyyinLiveAnalysisNative.h"
#import <UIKit/UIKit.h>

static void DyyinFansCancelNative(id native) {
    id pool=DyyinFansRead(native,@"requestPool");
    if ([pool isKindOfClass:NSDictionary.class]) for (id request in [[pool allValues] copy]) {
        DyyinFansCall(request,@"cancel",@[]); DyyinFansCall(DyyinFansRead(request,@"task"),@"cancel",@[]);
    }
}

static NSString *DyyinFansAPIOrigin(void) {
    Class provider = NSClassFromString(@"NetworkProviderDomain");
    for (NSString *selector in @[@"apiDomain", @"apiHost"]) {
        id raw = DyyinFansCall(provider, selector, @[]);
        NSString *text = [raw isKindOfClass:NSURL.class] ? [raw absoluteString] : DyyinFansString(raw);
        if (!text.length) continue;
        if (![text containsString:@"://"]) text = [@"https://" stringByAppendingString:text];
        NSURLComponents *parts = [NSURLComponents componentsWithString:text];
        if (![parts.scheme.lowercaseString isEqual:@"https"] || !parts.host.length || parts.user.length || parts.password.length) continue;
        parts.path = @""; parts.query = nil; parts.fragment = nil; return parts.string;
    }
    return DyyinFansPrivate(DyyinFansAppOrigin);
}

static BOOL DyyinFansSearchRiskMessage(id raw) {
    if (![raw isKindOfClass:NSString.class]) return NO;
    NSString *text = [raw lowercaseString];
    for (NSString *marker in @[@"too many requests", @"rate limit", @"rate_limit", @"risk control", @"risk_control", @"操作频繁", @"操作过于频繁", @"请求频繁", @"请求过于频繁", @"搜索频繁", @"搜索过于频繁", @"访问频繁", @"访问过于频繁", @"触发风控", @"风控限制", @"请完成验证", @"需要验证码"]) {
        if ([text containsString:marker]) return YES;
    }
    return NO;
}
static NSInteger DyyinFansSearchStatus(id raw) {
    if ([raw isKindOfClass:NSNumber.class]) return [raw integerValue];
    if (![raw isKindOfClass:NSString.class]) return 0;
    NSScanner *scanner = [NSScanner scannerWithString:raw]; NSInteger code = 0;
    return [scanner scanInteger:&code] && scanner.isAtEnd ? code : 0;
}
static NSError *DyyinFansSearchFailure(id response, NSError *error) {
    BOOL limited = NO;
    NSInteger limitedCode = 0;
    NSInteger blocking = 0;
    NSError *failure = error;

    id data = DyyinFansRead(response,@"data");
    for (id envelope in @[response ?: NSNull.null, data ?: NSNull.null]) {
        if (![envelope isKindOfClass:NSDictionary.class]) continue;
        NSInteger status = DyyinFansSearchStatus(DyyinFansFirst(envelope,@[@"status_code",@"statusCode",@"httpStatus"]));
        if (!status) continue;
        if (!failure) failure = DyyinFansError(status,@"搜索暂未完成，请稍后重试。");
        if (status == 429 || status == 10001 || status == 10011 || status == 1001) // status=8 软拒绝不算限流 { limited = YES; limitedCode = status; }
        if (status == 401 || status == 403 || status == 20003) blocking = status;
        for (NSString *key in @[@"status_msg",@"statusMsg",@"message",@"error_msg",@"description"])
            if (DyyinFansSearchRiskMessage(envelope[key])) limited = YES;
    }
    NSError *nested = error;
    for (NSUInteger depth = 0; nested && depth < 4; depth++) {
        for (id raw in @[@(nested.code), nested.userInfo[@"status_code"] ?: @0, nested.userInfo[@"statusCode"] ?: @0, nested.userInfo[@"httpStatus"] ?: @0]) {
            NSInteger code = DyyinFansSearchStatus(raw);
            if (code == 429 || code == 10001 || code == 10011 || code == 1001) { limited = YES; limitedCode = code; }
            if (code == 401 || code == 403 || code == 20003) blocking = code;
        }
        for (NSString *key in @[NSLocalizedDescriptionKey,NSLocalizedFailureReasonErrorKey,@"status_msg",@"statusMsg",@"message",@"error_msg"])
            if (DyyinFansSearchRiskMessage(nested.userInfo[key])) limited = YES;
        id underlying = nested.userInfo[NSUnderlyingErrorKey];
        nested = [underlying isKindOfClass:NSError.class] ? underlying : nil;
    }
    if (limited || blocking) {
        NSInteger code = limited ? (limitedCode ?: 429) : blocking;
        NSMutableDictionary *info = [@{NSLocalizedDescriptionKey:limited ? @"接口限流，正在降速重试…" : @"搜索未获通过，请确认登录状态后重试。"} mutableCopy];
        if (limited && code == 429) info[@"DyyinFansSearchBackoff"] = @YES;
        if (error) info[NSUnderlyingErrorKey] = error;
        return [NSError errorWithDomain:@"DyyinFans" code:code userInfo:info];
    }
    return failure;
}
static NSString *DyyinFansSearchBackoffAccount;
static NSUInteger DyyinFansSearchBackoffGeneration;
static NSTimeInterval DyyinFansSearchBackoffUntil;
static NSError *DyyinFansSearchBackoff(NSString *account, NSUInteger generation, NSError *error) {
    @synchronized (DyyinFansServiceV103.class) {
        if (![account isEqual:DyyinFansSearchBackoffAccount] || generation != DyyinFansSearchBackoffGeneration) {
            DyyinFansSearchBackoffAccount = [account copy];
            DyyinFansSearchBackoffGeneration = generation;
            DyyinFansSearchBackoffUntil = 0;
        }
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (error.code == 429) DyyinFansSearchBackoffUntil = now + 30.0;
        if (error.code == 401 || error.code == 403 || error.code == 20003) return error;
        if (DyyinFansSearchBackoffUntil > now) return error.code == 429 ? error : [NSError errorWithDomain:@"DyyinFans" code:429 userInfo:@{NSLocalizedDescriptionKey:@"搜索正在短暂退避，请稍后重试，或使用 UID / 主页链接。",@"DyyinFansSearchBackoff":@YES}];
    }
    return nil;
}

static NSMutableDictionary *DyyinFansProfiles;
static NSString *DyyinFansProfilesAccount;
static NSMutableDictionary *DyyinFansProfileStore(void) {
    NSString *account = DyyinFansAccount() ?: @"";
    if (!DyyinFansProfiles || ![account isEqual:DyyinFansProfilesAccount]) { DyyinFansProfiles = [NSMutableDictionary dictionary]; DyyinFansProfilesAccount = account; }
    return DyyinFansProfiles;
}
static NSDictionary *DyyinFansCachedProfile(NSDictionary *person) {
    NSDictionary *cached = DyyinFansProfileStore()[DyyinFansString(person[@"uid"])] ?: DyyinFansProfileStore()[DyyinFansString(person[@"secUID"])];
    return cached && NSDate.date.timeIntervalSince1970 - [cached[@"time"] doubleValue] < 120 && DyyinFansSamePerson(person,cached[@"person"]) ? cached[@"person"] : nil;
}
static void DyyinFansCacheProfile(NSDictionary *person) {
    NSMutableDictionary *store = DyyinFansProfileStore(); if (store.count >= 160) [store removeAllObjects];
    NSDictionary *record = @{@"person":person,@"time":@(NSDate.date.timeIntervalSince1970)};
    if (DyyinFansUID(person[@"uid"])) store[person[@"uid"]] = record;
    if (DyyinFansSecUID(person[@"secUID"])) store[person[@"secUID"]] = record;
}

static NSMutableDictionary *DyyinFansLevels;
static NSString *DyyinFansLevelsAccount;
static NSUInteger DyyinFansLevelsGeneration;
static NSMutableDictionary *DyyinFansLevelStore(void) {
    NSString *account=DyyinFansAccount() ?: @"";
    NSUInteger generation=DyyinAccountScopeGeneration();
    if (!DyyinFansLevels || ![account isEqual:DyyinFansLevelsAccount] || generation!=DyyinFansLevelsGeneration) {
        DyyinFansLevels=[NSMutableDictionary new]; DyyinFansLevelsAccount=account; DyyinFansLevelsGeneration=generation;
    }
    return DyyinFansLevels;
}
NSDictionary *DyyinFansCachedGrade(NSDictionary *person) {
    NSDictionary *record=DyyinFansLevelStore()[DyyinFansString(person[@"uid"])] ?: DyyinFansLevelStore()[DyyinFansString(person[@"secUID"])];
    return [record[@"expires"] doubleValue]>NSDate.date.timeIntervalSince1970 && DyyinFansSamePerson(person,record[@"person"]) ? record : nil;
}
NSNumber *DyyinFansCachedLevel(NSDictionary *person) { return DyyinFansCachedGrade(person)[@"level"]; }
static void DyyinFansStoreGrade(NSDictionary *person,NSNumber *level,NSNumber *minimum,NSNumber *maximum,BOOL rangeRead) {
    level=DyyinFansInteger(level);
    minimum=DyyinFansInteger(minimum); maximum=DyyinFansInteger(maximum);
    if (!person || !level || level.integerValue>1000 || !DyyinFansUID(DyyinFansAccount())) return;
    if (minimum && maximum && maximum.longLongValue<=minimum.longLongValue) { minimum=nil; maximum=nil; }
    NSDictionary *previous=DyyinFansCachedGrade(person);
    NSMutableDictionary *store=DyyinFansLevelStore(); if (store.count>192) [store removeAllObjects];
    NSMutableDictionary *identity=[previous[@"person"] mutableCopy] ?: [NSMutableDictionary new];
    for (NSString *key in person) if (DyyinFansString(person[key]).length) identity[key]=person[key];
    NSMutableDictionary *record=[@{@"person":[identity copy],@"level":level,@"expires":@(NSDate.date.timeIntervalSince1970+120)} mutableCopy];
    if ([level isEqual:previous[@"level"]]) {
        for (NSString *key in @[@"minimum",@"maximum",@"rangeRead"]) if (previous[key]) record[key]=previous[key];
    }
    if (rangeRead) record[@"rangeRead"]=@YES;
    if (minimum || maximum) {
        NSNumber *combinedMinimum=minimum ?: record[@"minimum"],*combinedMaximum=maximum ?: record[@"maximum"];
        if (combinedMinimum && combinedMaximum && combinedMaximum.longLongValue<=combinedMinimum.longLongValue) {
            [record removeObjectForKey:@"minimum"]; [record removeObjectForKey:@"maximum"];
        }
        if (minimum) record[@"minimum"]=minimum;
        if (maximum) record[@"maximum"]=maximum;
    }
    NSDictionary *snapshot=[record copy];
    if (DyyinFansUID(identity[@"uid"])) store[identity[@"uid"]]=snapshot;
    if (DyyinFansSecUID(identity[@"secUID"])) store[identity[@"secUID"]]=snapshot;
}
void DyyinFansCacheLevel(NSDictionary *person,NSNumber *level) { DyyinFansStoreGrade(person,level,nil,nil,NO); }
static void DyyinFansCacheGrade(DyyinFansResultV103 *result) { DyyinFansStoreGrade(result.person,result.level,result.minimum,result.maximum,YES); }

@interface DyyinFansRedirectorV103 : NSObject <NSURLSessionDataDelegate>
@property(nonatomic, copy) DyyinFansReply completion;
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, strong) NSURLSessionDataTask *task;
@property(nonatomic) NSUInteger redirects;
- (void)open:(NSURL *)url completion:(DyyinFansReply)completion;
- (void)cancel;
@end
@implementation DyyinFansRedirectorV103
- (void)open:(NSURL *)url completion:(DyyinFansReply)completion {
    self.completion = completion;
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.timeoutIntervalForRequest = 12; config.timeoutIntervalForResource = 18;
    config.HTTPCookieStorage = nil; config.URLCache = nil;
    self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148" forHTTPHeaderField:@"User-Agent"];
    self.task = [self.session dataTaskWithRequest:request]; [self.task resume];
}
- (void)finish:(NSURL *)url error:(NSError *)error {
    DyyinFansReply callback = self.completion; self.completion = nil;
    [self.session invalidateAndCancel]; self.session = nil; self.task = nil;
    if (callback) callback(url, error);
}
- (void)cancel { self.completion = nil; [self.session invalidateAndCancel]; self.session = nil; self.task = nil; }
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    if (!DyyinFansShareURL(request.URL) || ++self.redirects > 8) {
        completionHandler(nil); [self finish:nil error:DyyinFansError(400, @"分享链接跳转异常，请重新复制链接。")]; return;
    }
    NSDictionary *parsed = DyyinFansParseInput(request.URL.absoluteString, DyyinFansInputAutomatic, nil);
    if (parsed && ![parsed[@"kind"] isEqual:@"url"]) { completionHandler(nil); [self finish:request.URL error:nil]; return; }
    completionHandler(request);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    completionHandler(NSURLSessionResponseCancel);
    NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
    if (code >= 400) [self finish:nil error:DyyinFansError(code, @"分享链接暂不可用，请检查链接后重试。")];
    else [self finish:response.URL error:nil];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (self.completion) [self finish:nil error:error ?: DyyinFansError(502, @"无法展开分享链接。")];
}
@end

@interface DyyinFansServiceV103 ()
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) DyyinFansReply terminal;
@property(nonatomic, strong) id task;
@property(nonatomic, strong) id native;
@property(nonatomic, strong) id search;
@property(nonatomic, strong) NSMutableDictionary *searchCandidates;
@property(nonatomic, strong) NSTimer *deadline;
@property(nonatomic, strong) DyyinFansRedirectorV103 *redirector;
@property(nonatomic, strong) DyyinFansWebClientV103 *web;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger operation;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic, strong) DyyinFansResultV103 *libraryResult;
@property(nonatomic, copy) NSArray<NSDictionary *> *libraryEntries;
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *libraryRows;
@property(nonatomic, copy) NSString *libraryNotice;
@property(nonatomic, copy) NSString *libraryListOwner;
@property(nonatomic, copy) NSString *diagList,*diagCard,*diagProfile,*diagCardContext;
@property(nonatomic) NSUInteger probeGeneration;
@property(nonatomic, strong) id probeTask;
@property(nonatomic) NSUInteger clubBackfillGeneration;
@property(nonatomic, strong) NSMutableSet *clubBackfillTasks;
@property(nonatomic, strong) NSMutableSet<DyyinFansWebClientV103 *> *clubBackfillWebClients;
// 团名补查队列引擎：与主查询并行，主查询每查到缺团名行即入队；并发上限 3、启动错峰。
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *clubBackfillQueue;
@property(nonatomic, strong) NSMutableSet<NSString *> *clubBackfillSeen;
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *clubBackfillRows;
@property(nonatomic, strong) NSMutableArray<NSString *> *clubBackfillLines;
@property(nonatomic, copy) NSString *clubBackfillAccount;
@property(nonatomic, copy) void (^clubBackfillUpdate)(NSArray<NSDictionary *> *, NSString *);
@property(nonatomic, copy) void (^clubBackfillCompletion)(NSArray<NSDictionary *> *, NSString *);
@property(nonatomic) NSUInteger clubBackfillActive, clubBackfillCycleStarted;
@property(nonatomic) NSTimeInterval clubBackfillNextStart;
@property(nonatomic) BOOL clubBackfillCycleCooling;
@property(nonatomic, copy) BOOL (^enabledCheck)(void);
@property(nonatomic, strong) NSMutableArray<NSString *> *resolveLog;
@property(nonatomic, copy) NSString *resolveRoute;
@property(nonatomic, copy) NSString *searchKind; // handle/nickname/numeric：决定搜索精确匹配口径
@property(nonatomic, strong) NSError *resolveFailure; // 各解析路最有代表性的失败（限流>登录态>超时>其他），全失败才报
@property(nonatomic) BOOL roomFallbackTried; // 抖音号进房兜底只跑一次，防与搜索互相递归
@property(nonatomic) BOOL resolveActive; // 解析阶段：单路≤8秒、总≤30秒，状态行报当前路
@property(nonatomic) NSTimeInterval resolveStartedAt;
@property(nonatomic, strong) NSTimer *resolveTimer;
@property(nonatomic) NSUInteger resolveToken;
@property(nonatomic, strong) NSMutableSet *resolveRaceTasks;
@property(nonatomic, strong) NSMutableSet<DyyinFansWebClientV103 *> *resolveRaceClients;
@property(nonatomic) BOOL resolveNativeTried;
@property(nonatomic) BOOL resolveSecSupplementTried; // sec补uid只补1次，解析总请求≤4
@end

@implementation DyyinFansServiceV103
- (instancetype)init {
    if ((self = [super init])) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged) name:DyyinAccountScopeChangedNotification object:nil];
    }
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [self cancelClubNameBackfill]; [self.web cancel]; [self.deadline invalidate]; [self.redirector cancel]; DyyinFansCall(self.task, @"cancel", @[]); DyyinFansCancelNative(self.native); DyyinFansCall(DyyinFansRead(self.search,@"task"),@"cancel",@[]); }
- (void)background { if (self.terminal) [self finish:nil error:DyyinFansError(-999, @"查询已暂停，返回后可重新查询。")]; }
- (void)accountChanged { if (self.terminal && !DyyinAccountScopeMatches(self.account,self.accountGeneration)) [self finish:nil error:DyyinFansError(-999,@"账号已变化，请重新查询。")]; }
- (void)cancel {
    // 主查询取消/完成不连带停团名补查：补查与主查询并行，暂停时已入队继续补完不丢结果；
    // 切号/关功能/进后台由会话显式 cancelClubNameBackfill。
    self.probeGeneration++; DyyinFansCall(self.probeTask, @"cancel", @[]); self.probeTask = nil;
    self.generation++; self.operation++; [self.web cancel]; self.web = nil;
    self.resolveToken++; self.resolveActive = NO; [self.resolveTimer invalidate]; self.resolveTimer = nil;
    for (id t in [self.resolveRaceTasks copy]) DyyinFansCall(t, @"cancel", @[]);
    [self.resolveRaceTasks removeAllObjects];
    for (DyyinFansWebClientV103 *c in [self.resolveRaceClients copy]) [c cancel];
    [self.resolveRaceClients removeAllObjects];
    [self.deadline invalidate]; self.deadline = nil; [self.redirector cancel]; self.redirector = nil;
    DyyinFansCall(self.task, @"cancel", @[]); self.task = nil;
    DyyinFansCall(DyyinFansRead(self.search, @"task"), @"cancel", @[]); self.search = nil; self.searchCandidates = nil;
    DyyinFansCancelNative(self.native);
    self.native = nil; self.terminal = nil; self.enabledCheck = nil;
    if (self.libraryListOwner) [[DyyinRadarNetworkV103 shared] cancelOwner:self.libraryListOwner];
    self.libraryListOwner = nil; self.libraryNotice = nil;
    self.libraryResult = nil; self.libraryEntries = nil; self.libraryRows = nil;
    self.diagList = nil; self.diagCard = nil; self.diagProfile = nil; self.diagCardContext = nil;
}
- (void)finish:(id)value error:(NSError *)error {
    if (error && self.resolveLog.count) error = [self enrichError:error];
    DyyinFansReply completion = self.terminal;
    [self cancel];
    if (completion) completion(value, error);
}
- (BOOL)prepare:(DyyinFansReply)completion { return [self prepare:completion enabled:^{ return DyyinFansEnabled(@"DyyinFansC.Enabled"); }]; }
- (BOOL)prepare:(DyyinFansReply)completion enabled:(BOOL (^)(void))enabled {
    if (!self.backgroundWork) [NSNotificationCenter.defaultCenter postNotificationName:@"DyyinFansInteractiveWork" object:self];
    [self cancel]; self.terminal = completion; self.account = DyyinFansAccount(); self.enabledCheck = enabled;
    self.resolveLog = [NSMutableArray new]; self.resolveRoute = @""; self.searchKind = @""; self.resolveFailure = nil; self.roomFallbackTried = NO; self.resolveNativeTried = NO; self.resolveSecSupplementTried = NO;
    self.accountGeneration = DyyinAccountScopeGeneration();
    if (!enabled || !enabled()) { [self finish:nil error:DyyinFansError(403, @"请先在 抖音功能优化 设置中开启星牌查询。")]; return NO; }
    if (!DyyinFansUID(self.account)) { [self finish:nil error:DyyinFansError(401, @"请先登录抖音，再进行查询。")]; return NO; }
    if (!DyyinAccountScopeMatches(self.account,self.accountGeneration)) { [self finish:nil error:DyyinFansError(401,@"请等待账号登录完成后重试。")]; return NO; }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { [self background]; return NO; }
    return YES;
}
- (void)logResolve:(NSString *)line {
    if (!self.resolveLog) self.resolveLog = [NSMutableArray new];
    if (line.length && self.resolveLog.count < 40) [self.resolveLog addObject:line];
}
- (void)resolveProgress:(NSString *)route {
    if (!self.resolveActive) return;
    NSTimeInterval left = MAX(0, 30.0 - (NSDate.date.timeIntervalSince1970 - self.resolveStartedAt));
    if (self.progress) self.progress([NSString stringWithFormat:@"正在解析主播 · %@（剩约%ld秒）", route, (long)ceil(left)]);
}
- (BOOL)resolveShouldRetry {
    // 解析阶段不串行叠加3秒重试：剩余预算不足12秒直接换路/报失败，总时长封顶30秒。
    return !self.resolveActive || (NSDate.date.timeIntervalSince1970 - self.resolveStartedAt) < 18.0;
}
- (void)beginResolveDeadline {
    self.resolveActive = YES; self.resolveStartedAt = NSDate.date.timeIntervalSince1970;
    NSUInteger token = ++self.resolveToken;
    __weak typeof(self) weakSelf = self;
    [self.resolveTimer invalidate];
    self.resolveTimer = [NSTimer timerWithTimeInterval:30.0 repeats:NO block:^(NSTimer *timer) {
        DyyinFansServiceV103 *self = weakSelf;
        if (!self || !self.resolveActive || self.resolveToken != token || !self.terminal) return;
        [self logResolve:@"主播解析: 总时长30秒超时，停止解析并恢复可重试"];
        [self finish:nil error:[self enrichError:DyyinFansError(408, @"主播解析超时（30秒），请点查询重试，或换主页链接。")]];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.resolveTimer forMode:NSRunLoopCommonModes];
    [self resolveProgress:@"开始"];
}
- (void)endResolveDeadline {
    self.resolveToken++; self.resolveActive = NO;
    [self.resolveTimer invalidate]; self.resolveTimer = nil;
}
- (NSString *)riskWaitText {
    NSInteger secs = DyyinFansWebRiskRemainingSecondsV102();
    if (secs <= 0) return nil;
    return [NSString stringWithFormat:@"web风控冷却中（剩%ld秒），解析单次web直查探活、名册/批量仍暂停；连续查询会延长封控", (long)secs];
}
- (NSString *)resolveCategory:(NSError *)error {
    NSString *risk = [self riskWaitText];
    if (risk) return risk;
    NSInteger code = error.code;
    if (code == 2) return @"err2 参数不支持：profile/other 资料接口要 sec_user_id 不是 unique_id（资料合集/手册/旧版一致），抖音号解析走 web user/info unique_id，拿到 sec 后再 profile/other sec_user_id 补 uid";
    if (code == 8) return @"status=8 软拒绝（单次不冷却，连续3次才120秒短冷却），可换一路/稍后重试";
    if (code == 429 || code == 10001 || code == 10011 || code == 1001) return @"风控/限流冷却中，请等恢复后再查（连续查询会延长封控）";
    if (code == 404) return @"查无此人：未匹配到该主播，请核对抖音号";
    if (code == 401 || code == 403 || code == 20003) return @"登录状态未通过，请确认登录后重试";
    if (code == -999) return @"请求被取消（切后台/切账号/页面变化），请重新查询";
    if (code == 408 || code < 0 || code == 502 || code == 503) return @"网络失败/请求超时，稍后重试";
    if (code == 300) return @"有多个同名/相似账号，请选择主播";
    return @"解析失败，换抖音号/主页链接试试";
}
- (BOOL)resolveLimited:(NSError *)error {
    return error.code == 429 || error.code == 10001 || error.code == 10011 || error.code == 1001; // status=8 软拒绝不立即停解析链
}
- (BOOL)resolveAuthBlocked:(NSError *)error {
    return error.code == 401 || error.code == 403 || error.code == 20003;
}
- (NSInteger)resolveFailureRank:(NSError *)error {
    if (!error) return 0;
    if ([self resolveLimited:error]) return 4;
    if ([self resolveAuthBlocked:error]) return 3;
    if (error.code == 408) return 2;
    if (error.code == 404) return 0;
    return 1;
}
- (void)noteResolveFailure:(NSError *)error {
    if (error && [self resolveFailureRank:error] > [self resolveFailureRank:self.resolveFailure])
        self.resolveFailure = error;
}
// 已查主播抖音号缓存（进程内）：解析成功落一份，重复查同一主播不依赖搜索登录态。
static NSMutableDictionary *DyyinFansHandleCache(void) {
    static NSMutableDictionary *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    return cache;
}
- (void)cacheResolvedHandle:(NSDictionary *)person {
    NSString *handle = DyyinFansString(person[@"handle"]);
    if (!handle.length || !DyyinFansUID(person[@"uid"])) return;
    @synchronized (DyyinFansServiceV103.class) {
        NSMutableDictionary *cache = DyyinFansHandleCache();
        if (cache.count >= 80) [cache removeAllObjects];
        cache[handle.lowercaseString] = person;
    }
}
- (NSDictionary *)enrichPerson:(NSDictionary *)person route:(NSString *)route {
    if (![person isKindOfClass:NSDictionary.class]) return person;
    if (route.length) self.resolveRoute = route;
    NSMutableDictionary *out = [person mutableCopy];
    out[@"resolveRoute"] = self.resolveRoute ?: @"";
    out[@"resolveDiag"] = [self.resolveLog copy] ?: @[];
    return out;
}
- (NSError *)enrichError:(NSError *)error {
    if (!error) return error;
    NSMutableDictionary *info = [error.userInfo mutableCopy] ?: [NSMutableDictionary new];
    info[@"DyyinFansResolveDiag"] = [self.resolveLog copy] ?: @[];
    info[@"DyyinFansResolveCategory"] = [self resolveCategory:error];
    info[@"DyyinFansResolveRoute"] = self.resolveRoute ?: @"";
    return [NSError errorWithDomain:error.domain code:error.code userInfo:info];
}
- (void)stage:(NSString *)name start:(void (^)(DyyinFansReply))start reply:(DyyinFansReply)reply {
    if (!self.terminal) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { [self background]; return; }
    if (!DyyinAccountScopeMatches(self.account,self.accountGeneration) || !self.enabledCheck || !self.enabledCheck()) { [self finish:nil error:DyyinFansError(-999,@"账号或设置已变化，请重新查询。")]; return; }
    NSUInteger generation = self.generation, operation = ++self.operation;
    [self.deadline invalidate]; self.deadline = nil;
    if (self.resolveActive) [self resolveProgress:name]; else if (self.progress) self.progress(name);
    if (!DyyinFansCallbackCurrent(generation,self.generation,operation,self.operation,self.terminal != nil)) return;
    __weak typeof(self) weakSelf = self;
    DyyinFansReply receive = ^(id value, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinFansServiceV103 *self = weakSelf;
            if (!self || !DyyinFansCallbackCurrent(generation, self.generation, operation, self.operation, self.terminal != nil)) return;
            self.operation++; [self.deadline invalidate]; self.deadline = nil; self.task = nil; self.native = nil;
            if (!DyyinAccountScopeMatches(self.account,self.accountGeneration) || ![self.account isEqual:DyyinFansAccount()] || !self.enabledCheck || !self.enabledCheck()) { [self finish:nil error:DyyinFansError(-999, @"账号或设置已变化，请重新查询。")]; return; }
            reply(value, error);
        });
    };
    self.deadline = [NSTimer timerWithTimeInterval:(self.resolveActive || self.libraryResult) ? 8 : 18 repeats:NO block:^(NSTimer *timer) {
        DyyinFansServiceV103 *self = weakSelf;
        if (!self || !DyyinFansCallbackCurrent(generation,self.generation,operation,self.operation,self.terminal!=nil)) return;
        DyyinFansCall(self.task, @"cancel", @[]); [self.redirector cancel]; [self.web cancel];
        DyyinFansCancelNative(self.native); DyyinFansCall(DyyinFansRead(self.search,@"task"),@"cancel",@[]);
        receive(nil, DyyinFansError(408, @"请求超时，请稍后重试。"));
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.deadline forMode:NSRunLoopCommonModes];
    @try { start(receive); }
    @catch (__unused NSException *exception) { receive(nil, DyyinFansError(503, @"当前版本的数据服务暂不可用。")); }
}
- (void)get:(NSString *)path params:(NSDictionary *)params reply:(DyyinFansReply)reply {
    [self getURL:[DyyinFansAPIOrigin() stringByAppendingString:path] params:params progress:@"正在读取用户资料…" reply:reply];
}
- (void)getURL:(NSString *)url params:(NSDictionary *)params progress:(NSString *)progress reply:(DyyinFansReply)reply {
    [self stage:progress start:^(DyyinFansReply receive) {
        Class network = NSClassFromString(@"AWENetworkService");
        if (!DyyinFansHas(network, @"getWithURLString:params:timeout:completion:", "@", "@@d@")) { receive(nil, DyyinFansError(503, @"当前抖音版本不支持资料查询。")); return; }
        void (^callback)(id, NSError *) = ^(id value, NSError *error) {
            if (!error) {
                NSNumber *status = DyyinFansInteger(DyyinFansFirst(value, @[@"status_code", @"statusCode"]));
                if (status.longLongValue != 0) error = DyyinFansError(status.integerValue, @"抖音暂未返回可用资料，请稍后重试。");
                if (!value || value == NSNull.null) error = DyyinFansError(502, @"抖音返回了空数据。");
            }
            receive(value, error);
        };
        self.task = DyyinFansCall(network, @"getWithURLString:params:timeout:completion:", @[url, params, self.resolveActive ? @8.0 : @14.0, callback]);
    } reply:reply];
}
// native搜索回调深挖：回调 users 常为空、结果在 manager.userArray（Radar链同款），
// 两处合并交 SearchPeople；顶层键[]即回调空数组，不代表真无结果。回调第二参非NSError也归一。
- (id)nativeSearchResponse:(id)users manager:(id)manager {
    NSMutableDictionary *merged = [NSMutableDictionary dictionary];
    if (users) merged[@"users"] = users;
    for (NSString *key in @[@"userArray", @"usersArray", @"userList", @"user_list"]) {
        id list = DyyinFansRead(manager, key);
        if ([list isKindOfClass:NSArray.class] && [list count]) merged[key] = list;
    }
    return merged.count ? merged : users;
}
- (NSError *)nativeSearchError:(id)rawError {
    if (!rawError) return nil;
    return [rawError isKindOfClass:NSError.class] ? rawError : DyyinFansError(502, @"抖音搜索回调格式不可识别。");
}
- (void)startUserSearch:(NSString *)value completion:(DyyinFansReply)completion {
    [self resolveProgress:@"原生用户搜索"];
    self.search = [NSClassFromString(@"AWESearchUserManager") new];
    if (!DyyinFansHas(self.search, @"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:", "v", "@@B@") &&
        !DyyinFansHas(self.search, @"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:", "v", "@@c@")) {
        [self logResolve:DyyinFansWebRiskReasonV102()
            ? @"原生用户搜索: 当前版本无此服务，冷却中走web搜索单次探活"
            : @"原生用户搜索: 当前版本无此服务，换网页搜索"];
        [self searchWeb:value route:0 cursor:@0 page:0 retry:0 completion:completion]; return;
    }
    DyyinFansSet(self.search,@"count",@30); DyyinFansSet(self.search,@"cursor",@0); DyyinFansSet(self.search,@"searchSource",@"normal_search"); DyyinFansSet(self.search,@"initialSearchSource",@"normal_search");
    [self searchHandle:value cursor:@0 page:0 retry:0 completion:completion];
}
// native 用户搜索一页：web 风控停机时搜索回填走此路（不经 web 通道、不触发 web 风控）。
// 只跑一页 count=30，原始响应交调用方按头像键匹配；超时/无服务走 error，绝不回退 web。
- (void)searchUsersNativeKeyword:(NSString *)keyword completion:(DyyinFansReply)completion {
    if (!completion) return;
    if (!keyword.length) { completion(nil, DyyinFansError(400, @"搜索关键词为空。")); return; }
    self.search = [NSClassFromString(@"AWESearchUserManager") new];
    if (!DyyinFansHas(self.search, @"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:", "v", "@@B@") &&
        !DyyinFansHas(self.search, @"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:", "v", "@@c@")) {
        completion(nil, DyyinFansError(503, @"当前版本无 native 用户搜索服务。")); return;
    }
    DyyinFansSet(self.search,@"count",@30); DyyinFansSet(self.search,@"cursor",@0);
    DyyinFansSet(self.search,@"searchSource",@"normal_search"); DyyinFansSet(self.search,@"initialSearchSource",@"normal_search");
    __block BOOL done = NO;
    void (^finish)(id,NSError *) = ^(id value, NSError *error) {
        if (done) return; done = YES;
        completion(value, DyyinFansSearchFailure(value, error));
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        finish(nil, DyyinFansError(408, @"native 用户搜索超时。"));
    });
    @try {
        id manager = self.search;
        __weak typeof(self) weakSelf = self;
        DyyinFansCall(manager,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:",
            @[keyword,@0,@YES,^(id users, id rawError){
                finish([weakSelf nativeSearchResponse:users manager:manager], [weakSelf nativeSearchError:rawError]);
            }]);
    } @catch (__unused NSException *e) {
        finish(nil, DyyinFansError(503, @"native 用户搜索不可用。"));
    }
}
// 抖音号直查兜底链（不依赖用户搜索）：签名lookup -> native资料(unique_id) -> web资料(unique_id)。
// 每路精确校验抖音号才接受；限流/登录态被拒等待3秒重试1次再换路，不重试风暴。
- (void)directProfileHandle:(NSString *)value kind:(NSString *)kind step:(NSUInteger)step retry:(NSUInteger)retry completion:(DyyinFansReply)completion {
    BOOL risk = DyyinFansWebRiskReasonV102() != nil;
    if (risk && step == 0) [self logResolve:[NSString stringWithFormat:@"%@，直查跳过web lookup/web资料，只走native资料+原生搜索", [self riskWaitText]]];
    NSArray *steps = risk ? @[
        @{@"label":@"native资料直查(unique_id)",@"route":@"nativeProfile"},
    ] : (self.resolveNativeTried ? @[
        @{@"label":@"抖音号直查(签名lookup)",@"route":@"lookupSigned"},
        @{@"label":@"web资料直查(unique_id)",@"route":@"webProfile"},
    ] : @[
        @{@"label":@"抖音号直查(签名lookup)",@"route":@"lookupSigned"},
        @{@"label":@"native资料直查(unique_id)",@"route":@"nativeProfile"},
        @{@"label":@"web资料直查(unique_id)",@"route":@"webProfile"},
    ]);
    if (step >= steps.count) {
        [self logResolve:@"抖音号直查链: 全部未命中，换用户搜索"];
        [self startUserSearch:value completion:completion]; return;
    }
    NSDictionary *variant = steps[step];
    [self resolveProgress:variant[@"label"]];
    (void)kind;
    DyyinFansReply reply = ^(id response,NSError *error) {
        error = DyyinFansSearchFailure(response,error);
        if (!error && [self acceptSearch:response handle:value completion:completion]) {
            self.resolveRoute = variant[@"label"];
            [self logResolve:[NSString stringWithFormat:@"%@: 精确命中",variant[@"label"]]]; return;
        }
        // 资料接口返回单个 user：抖音号精确一致才接受，防查错人。
        id rawUser = DyyinFansRead(response,@"user") ?: DyyinFansRead(DyyinFansRead(response,@"data"),@"user");
        NSDictionary *person = DyyinFansPerson(rawUser ?: response);
        if (!error && person && DyyinFansHandleMatches(rawUser ?: response,value)) {
            [self logResolve:[NSString stringWithFormat:@"%@: 精确命中",variant[@"label"]]];
            [self loadAnchor:person completion:completion]; return;
        }
        [self noteResolveFailure:error];
        [self logResolve:[NSString stringWithFormat:@"%@: %@，换下一路",variant[@"label"],
            error ? [NSString stringWithFormat:@"失败 err%ld",(long)error.code] : @"无精确命中"]];
        if (([self resolveLimited:error] || [self resolveAuthBlocked:error]) && retry < 1 && [self resolveShouldRetry]) {
            NSUInteger generation = self.generation;
            [self logResolve:[NSString stringWithFormat:@"%@: %@，3秒后重试1次",variant[@"label"],
                [self resolveLimited:error] ? @"限流" : @"登录态被拒"]];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((self.resolveActive?1.0:3.0)*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
                if (self.terminal && self.generation == generation)
                    [self directProfileHandle:value kind:kind step:step retry:retry+1 completion:completion];
            });
            return;
        }
        [self directProfileHandle:value kind:kind step:step+1 retry:0 completion:completion];
    };
    if ([variant[@"route"] isEqual:@"nativeProfile"])
        [self get:DyyinFansPrivate(DyyinFansNativeProfilePath) params:@{@"unique_id":value} reply:reply];
    else if ([variant[@"route"] isEqual:@"webProfile"])
        [self web:@"profile" params:@{@"unique_id":value,@"publish_video_strategy_type":@"2"} reply:reply];
    else
        [self web:@"lookupSigned" params:@{@"unique_id":value} reply:reply];
}

// 抖音号解析竞速：native资料与web lookup并行（不经stage串行叠加），先精确命中者胜，
// 其余取消；每路8秒超时。风控时不走此路（native优先串行，见resolveSearchKeyword）。
- (NSDictionary *)exactPersonFromResponse:(id)response handle:(NSString *)handle {
    for (NSDictionary *entry in DyyinFansSearchPeople(response)) {
        NSDictionary *person = entry[@"person"];
        BOOL exact = DyyinFansHandleMatches(entry[@"raw"],handle)
            || ([self.searchKind isEqual:@"numeric"] && [DyyinFansString(person[@"uid"]) isEqual:handle]);
        if (exact && DyyinFansUID(person[@"uid"])) return person;
    }
    id rawUser = DyyinFansRead(response,@"user") ?: DyyinFansRead(DyyinFansRead(response,@"data"),@"user");
    NSDictionary *person = DyyinFansPerson(rawUser ?: response);
    if (person && DyyinFansUID(person[@"uid"]) && DyyinFansHandleMatches(rawUser ?: response,handle)) return person;
    return nil;
}
- (void)raceResolveHandle:(NSString *)value kind:(NSString *)kind completion:(DyyinFansReply)completion {
    [self resolveProgress:@"抖音号直查竞速（native资料 / web lookup）"];
    [self logResolve:@"抖音号解析竞速: native资料与web lookup并行，先精确命中者胜，每路8秒超时"];
    self.resolveNativeTried = YES;
    if (!self.resolveRaceTasks) self.resolveRaceTasks = [NSMutableSet new];
    if (!self.resolveRaceClients) self.resolveRaceClients = [NSMutableSet new];
    NSUInteger generation = self.generation;
    __block BOOL done = NO;
    __block NSUInteger remaining = 2;
    __weak typeof(self) weakSelf = self;
    void (^raceWin)(NSDictionary *, NSString *) = ^(NSDictionary *person, NSString *label) {
        DyyinFansServiceV103 *self = weakSelf;
        if (!self || done || self.generation != generation || !self.terminal) return;
        done = YES;
        for (id t in [self.resolveRaceTasks copy]) DyyinFansCall(t, @"cancel", @[]);
        [self.resolveRaceTasks removeAllObjects];
        for (DyyinFansWebClientV103 *c in [self.resolveRaceClients copy]) [c cancel];
        [self.resolveRaceClients removeAllObjects];
        self.resolveRoute = label;
        [self logResolve:[NSString stringWithFormat:@"%@: 竞速精确命中",label]];
        [self loadAnchor:person completion:completion];
    };
    void (^raceFail)(NSError *, NSString *) = ^(NSError *error, NSString *label) {
        DyyinFansServiceV103 *self = weakSelf;
        if (!self || done || self.generation != generation || !self.terminal) return;
        [self noteResolveFailure:error];
        [self logResolve:[NSString stringWithFormat:@"%@: %@，等竞速另一路",label,
            error ? [NSString stringWithFormat:@"失败 err%ld",(long)error.code] : @"无精确命中"]];
        if (--remaining > 0) return;
        done = YES;
        [self logResolve:@"抖音号解析竞速: 两路未命中，换签名lookup/web资料/搜索"];
        [self directProfileHandle:value kind:kind step:0 retry:0 completion:completion];
    };
    // 路1 native资料（独立任务，不占stage）
    __block BOOL nativeRouteDone = NO;
    Class network = NSClassFromString(@"AWENetworkService");
    if (!DyyinFansHas(network, @"getWithURLString:params:timeout:completion:", "@", "@@d@")) {
        raceFail(DyyinFansError(503, @"当前抖音版本不支持资料查询。"), @"native资料直查(unique_id)");
    } else {
        NSString *url = [DyyinFansAPIOrigin() stringByAppendingString:DyyinFansPrivate(DyyinFansNativeProfilePath)];
        void (^nativeCallback)(id, NSError *) = ^(id response, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^void(void) {
                if (nativeRouteDone) return;
                nativeRouteDone = YES;
                NSError *failure = DyyinFansSearchFailure(response, error);
                NSDictionary *person = failure ? nil : [weakSelf exactPersonFromResponse:response handle:value];
                if (person) raceWin(person, @"native资料直查(unique_id)");
                else raceFail(failure, @"native资料直查(unique_id)");
            });
        };
        NSArray *nativeArgs = @[url, @{@"unique_id": value}, @8.0, nativeCallback];
        id nativeTask = DyyinFansCall(network, @"getWithURLString:params:timeout:completion:", nativeArgs);
        if (nativeTask) [self.resolveRaceTasks addObject:nativeTask];
        dispatch_block_t nativeTimeout = ^void(void) {
            if (nativeRouteDone) return;
            nativeRouteDone = YES;
            if (nativeTask) {
                DyyinFansCall(nativeTask, @"cancel", @[]);
                [weakSelf.resolveRaceTasks removeObject:nativeTask];
            }
            raceFail(DyyinFansError(408, @"native资料直查超时。"), @"native资料直查(unique_id)");
        };
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), nativeTimeout);
    }
    // 路2 web lookup（独立client，Critical优先级跳过名册/扩容排队）
    __block BOOL webRouteDone = NO;
    DyyinFansWebClientV103 *webClient = [DyyinFansWebClientV103 new];
    webClient.priority = DyyinFansWebPriorityCriticalV102;
    webClient.queueLabel = @"主播解析lookup";
    [self.resolveRaceClients addObject:webClient];
    [webClient get:@"lookup" params:@{@"unique_id": value} completion:^(id response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^void(void) {
            if (webRouteDone) return;
            webRouteDone = YES;
            [weakSelf.resolveRaceClients removeObject:webClient];
            NSError *failure = DyyinFansSearchFailure(response, error);
            NSDictionary *person = failure ? nil : [weakSelf exactPersonFromResponse:response handle:value];
            if (person) raceWin(person, @"抖音号直查(lookup)");
            else raceFail(failure, @"抖音号直查(lookup)");
        });
    }];
    dispatch_block_t webTimeout = ^void(void) {
        if (webRouteDone) return;
        webRouteDone = YES;
        [webClient cancel];
        [weakSelf.resolveRaceClients removeObject:webClient];
        raceFail(DyyinFansError(408, @"web lookup超时。"), @"抖音号直查(lookup)");
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), webTimeout);
}


// 解析行诊断：只记号字段名/uid有无(尾号)/sec有无，不记值。
- (NSString *)resolveRowDiag:(id)response {
    NSArray *entries = DyyinFansSearchPeople(response);
    if (!entries.count) {
        NSMutableArray *keys = [NSMutableArray array];
        for (id node in @[response ?: NSNull.null, DyyinFansRead(response,@"data") ?: NSNull.null])
            if ([node isKindOfClass:NSDictionary.class]) for (id k in [node allKeys]) if ([k isKindOfClass:NSString.class] && keys.count < 12 && ![keys containsObject:k]) [keys addObject:k];
        return [NSString stringWithFormat:@"行字段: 无可用行 顶层键[%@]", [keys componentsJoinedByString:@","]];
    }
    NSMutableArray *parts = [NSMutableArray array];
    for (NSDictionary *entry in entries) {
        if (parts.count >= 3) break;
        NSDictionary *person = entry[@"person"]; id raw = entry[@"raw"];
        NSMutableArray *hk = [NSMutableArray array];
        for (NSString *k in @[@"unique_id",@"uniqueId",@"display_id",@"displayId",@"short_id",@"special_id",@"douyin_id",@"handle"])
            if (DyyinFansString(DyyinFansRead(raw,k)).length) [hk addObject:k];
        NSString *uid = DyyinFansString(person[@"uid"]);
        [parts addObject:[NSString stringWithFormat:@"号字段[%@] uid:%@ sec:%@",
            hk.count ? [hk componentsJoinedByString:@","] : @"无",
            DyyinFansUID(uid) ? [NSString stringWithFormat:@"有(尾号%@)", [uid substringFromIndex:MAX((NSInteger)uid.length-4,0)]] : @"无",
            DyyinFansSecUID(person[@"secUID"]) ? @"有" : @"无"]];
    }
    return [NSString stringWithFormat:@"行字段: %@", [parts componentsJoinedByString:@" | "]];
}
// 号精确匹配的候选（可无数字uid，只要有sec可补查）。
- (NSDictionary *)exactCandidateFromResponse:(id)response handle:(NSString *)handle {
    for (NSDictionary *entry in DyyinFansSearchPeople(response)) {
        NSDictionary *person = entry[@"person"];
        if (DyyinFansHandleMatches(entry[@"raw"],handle) || [DyyinFansString(person[@"handle"]) caseInsensitiveCompare:handle] == NSOrderedSame)
            return person;
    }
    id rawUser = DyyinFansRead(response,@"user") ?: DyyinFansRead(DyyinFansRead(response,@"data"),@"user");
    NSDictionary *person = DyyinFansPerson(rawUser ?: response);
    if (person && DyyinFansHandleMatches(rawUser ?: response,handle)) return person;
    return nil;
}
// 候选有sec无uid：profile/other sec_user_id 补查1次拿数字uid（native优先，风控即停）。
- (void)supplementUIDForCandidate:(NSDictionary *)candidate handle:(NSString *)value nextStep:(NSUInteger)nextStep kind:(NSString *)kind completion:(DyyinFansReply)completion {
    self.resolveSecSupplementTried = YES;
    NSString *sec = candidate[@"secUID"];
    [self logResolve:@"解析补查: 候选号精确匹配但无数字uid，用 profile/other sec_user_id 补查1次(native)"];
    [self get:DyyinFansPrivate(DyyinFansNativeProfilePath) params:@{@"sec_user_id":sec} reply:^(id response, NSError *error) {
        error = DyyinFansSearchFailure(response, error);
        [self logResolve:[NSString stringWithFormat:@"解析补查 profile/other sec_user_id: 通道=native抖音栈 状态=%@ 行数=%lu %@",
            error ? [NSString stringWithFormat:@"err%ld",(long)error.code] : @"0",
            (unsigned long)DyyinFansSearchPeople(response).count, [self resolveRowDiag:response]]];
        NSDictionary *person = error ? nil : [self exactPersonFromResponse:response handle:value];
        if (!person && !error) {
            NSDictionary *cand = [self exactCandidateFromResponse:response handle:value];
            if (cand && DyyinFansUID(cand[@"uid"])) person = cand;
            if (!person) for (NSDictionary *entry in DyyinFansSearchPeople(response)) {
                NSDictionary *p = entry[@"person"];
                if (DyyinFansUID(p[@"uid"]) && [DyyinFansString(p[@"secUID"]) isEqual:sec]) { person = p; break; }
            }
        }
        if (person && DyyinFansUID(person[@"uid"])) {
            NSMutableDictionary *out = [candidate mutableCopy]; [out addEntriesFromDictionary:person];
            out[@"resolveComplete"] = @YES; self.resolveRoute = @"profile/other sec补uid";
            [self logResolve:@"解析补查: 拿到数字uid，直接采用"];
            [self cacheResolvedHandle:out]; completion(out,nil); return;
        }
        [self noteResolveFailure:error];
        if ([self resolveLimited:error]) { completion(nil,error); return; }
        [self logResolve:@"解析补查: 未拿到uid，继续原解析链"];
        [self resolveHandleSerial:value kind:kind step:nextStep completion:completion];
    }];
}
// 抖音号解析串行链（总≤3请求）：缓存(0) -> web user/info unique_id单次直查(冷却中探活，
// 成功清冷却/风控码才续) -> native用户搜索1页 -> sec补uid(与前两路合计≤3)。
// 已删 native profile/other unique_id 错参数路（err2白打一次，资料接口要sec_user_id）。
// err2等错误响应若顶层user号精确匹配仍深层提取采用/补查。风控码立即停，不连撞。
- (void)resolveHandleSerial:(NSString *)value kind:(NSString *)kind step:(NSUInteger)step completion:(DyyinFansReply)completion {
    if (step >= 2) {
        if ([kind isEqual:@"numeric"] && DyyinFansUID(value)) {
            [self logResolve:@"解析兜底: 两路未精确命中，纯数字按uid采用（不再发请求）"];
            NSMutableDictionary *person = [@{@"uid":value,@"resolveComplete":@YES} mutableCopy];
            self.resolveRoute = @"数字uid直用";
            completion(person,nil); return;
        }
        if (self.searchCandidates.count) {
            if (self.searchCandidates.count == 1) {
                NSDictionary *only = self.searchCandidates.allValues.firstObject;
                if ([DyyinFansString(only[@"handle"]) caseInsensitiveCompare:value] == NSOrderedSame) {
                    if (DyyinFansUID(only[@"uid"])) {
                        [self logResolve:@"解析兜底: 唯一候选号精确匹配且有uid，直接采用"];
                        NSMutableDictionary *out = [only mutableCopy]; out[@"resolveComplete"] = @YES;
                        self.resolveRoute = @"唯一候选精确采用"; [self cacheResolvedHandle:out]; completion(out,nil); return;
                    }
                    if (DyyinFansSecUID(only[@"secUID"]) && !self.resolveSecSupplementTried) {
                        [self supplementUIDForCandidate:only handle:value nextStep:2 kind:kind completion:completion]; return;
                    }
                }
            }
            NSArray *people = [self.searchCandidates.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *x,NSDictionary *y) { return [DyyinFansPersonName(x) compare:DyyinFansPersonName(y)]; }];
            [self logResolve:[NSString stringWithFormat:@"解析兜底: 无精确命中，给出 %lu 个候选请用户选择",(unsigned long)people.count]];
            completion(nil,[NSError errorWithDomain:@"DyyinFans" code:300 userInfo:@{NSLocalizedDescriptionKey:@"请选择对应账号，确认头像与抖音号后继续。",@"DyyinFansCandidates":people}]);
            return;
        }
        // 冷却/风控/登录挡住时明说被挡，绝不误判查无此人。
        if (self.resolveFailure && ([self resolveLimited:self.resolveFailure] || [self resolveAuthBlocked:self.resolveFailure] || DyyinFansWebRiskReasonV102())) {
            [self logResolve:[NSString stringWithFormat:@"解析兜底: 被冷却/风控/登录挡住（err%ld，冷却剩%ld秒），不是查无此人，等恢复后重试",
                (long)self.resolveFailure.code, (long)DyyinFansWebRiskRemainingSecondsV102()]];
            completion(nil, self.resolveFailure); return;
        }
        [self logResolve:@"解析兜底: 两路均未精确命中且无风控证据，判查无此人"];
        completion(nil, self.resolveFailure ?: DyyinFansError(404, @"查无此人：未匹配到该抖音号，请核对后重试。"));
        return;
    }
    NSArray *labels = @[@"web直查 web/api/v2/user/info unique_id",
                        @"native用户搜索 AWESearchUserManager"];
    NSArray *channels = @[@"web(www按域Cookie+捕获头优先，冷却中单次探活)", @"native抖音栈(天然登陆态)"];
    [self resolveProgress:labels[step]];
    DyyinFansReply reply = ^(id response, NSError *error) {
        error = DyyinFansSearchFailure(response, error);
        NSUInteger rows = DyyinFansSearchPeople(response).count;
        // err2顶层user深挖：错误响应里号精确匹配+有uid直接采用，有sec无uid走补查。
        NSDictionary *person = (!error || error.code == 2) ? [self exactPersonFromResponse:response handle:value] : nil;
        for (NSDictionary *entry in DyyinFansSearchPeople(response)) {
            NSDictionary *cand = entry[@"person"];
            NSString *key = [cand[@"uid"] length] ? cand[@"uid"] : cand[@"secUID"];
            if (key.length && self.searchCandidates.count < 60) self.searchCandidates[key] = cand;
        }
        [self logResolve:[NSString stringWithFormat:@"解析路%lu %@: 通道=%@ 状态=%@ 行数=%lu %@ %@",
            (unsigned long)step+1, labels[step], channels[step],
            error ? [NSString stringWithFormat:@"err%ld",(long)error.code] : @"0",
            (unsigned long)rows, person ? @"精确命中" : (error ? [self resolveCategory:error] : @"无精确命中"),
            [self resolveRowDiag:response]]];
        if (person) {
            self.resolveRoute = labels[step];
            NSMutableDictionary *out = [person mutableCopy]; out[@"resolveComplete"] = @YES;
            [self cacheResolvedHandle:out];
            completion(out,nil); return;
        }
        if ((!error || error.code == 2) && !self.resolveSecSupplementTried) {
            NSDictionary *exactCand = [self exactCandidateFromResponse:response handle:value];
            if (exactCand && !DyyinFansUID(exactCand[@"uid"]) && DyyinFansSecUID(exactCand[@"secUID"])) {
                [self supplementUIDForCandidate:exactCand handle:value nextStep:step+1 kind:kind completion:completion]; return;
            }
        }
        [self noteResolveFailure:error];
        if ([self resolveLimited:error]) {
            [self logResolve:@"解析兜底: 命中风控/限流码，立即停止，不再试下一路"];
            completion(nil, error); return;
        }
        if (step == 1 && error.code == 503) {
            // native搜索服务不存在：web搜索单次探活替代（冷却中也只探这一次，总请求仍≤3）。
            [self logResolve:@"解析路2替代: native搜索服务不存在，换web用户搜索单次探活(带登陆态)"];
            [self searchWeb:value route:0 cursor:@0 page:0 retry:0 completion:completion]; return;
        }
        [self resolveHandleSerial:value kind:kind step:step+1 completion:completion];
    };
    if (step == 0) {
        if (DyyinFansWebRiskReasonV102())
            [self logResolve:[NSString stringWithFormat:@"解析路1 web直查: 冷却剩%ld秒，单次探活发送（成功清冷却，风控码才续，不连撞）",
                (long)DyyinFansWebRiskRemainingSecondsV102()]];
        [self web:@"lookup" params:@{@"unique_id":value} reply:reply];
    } else {
        self.search = [NSClassFromString(@"AWESearchUserManager") new];
        if (!DyyinFansHas(self.search, @"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:", "v", "@@B@") &&
            !DyyinFansHas(self.search, @"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:", "v", "@@c@")) {
            reply(nil, DyyinFansError(503, @"当前版本无 native 用户搜索服务。")); return;
        }
        DyyinFansSet(self.search,@"count",@20); DyyinFansSet(self.search,@"cursor",@0);
        DyyinFansSet(self.search,@"searchSource",@"normal_search"); DyyinFansSet(self.search,@"initialSearchSource",@"normal_search");
        id manager = self.search;
        __weak typeof(self) weakSelf = self;
        [self stage:@"正在匹配账号…" start:^(DyyinFansReply receive) {
            void (^callback)(id,id) = ^(id users,id rawError) {
                receive([weakSelf nativeSearchResponse:users manager:manager], [weakSelf nativeSearchError:rawError]);
            };
            DyyinFansCall(manager,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:",@[value,@0,@YES,callback]);
        } reply:reply];
    }
}
- (void)resolveSearchKeyword:(NSString *)value kind:(NSString *)kind retry:(NSUInteger)retry completion:(DyyinFansReply)completion {
    self.searchKind = kind;
    if ([kind isEqual:@"nickname"]) {
        // 昵称直接走用户搜索（lookup 只认抖音号），精确同名在 acceptSearch 判定。
        [self logResolve:@"昵称搜索: 跳过抖音号直查，走原生/网页用户搜索"];
        self.searchCandidates = [NSMutableDictionary dictionary];
        [self startUserSearch:value completion:completion];
        return;
    }
    self.searchCandidates = [NSMutableDictionary dictionary];
    NSDictionary *cachedPerson = nil;
    @synchronized (DyyinFansServiceV103.class) { cachedPerson = DyyinFansHandleCache()[value.lowercaseString]; }
    if (cachedPerson && DyyinFansUID(cachedPerson[@"uid"])) {
        [self logResolve:@"解析路0 本地缓存/主播库: 命中(0请求)，不走搜索"];
        NSMutableDictionary *out = [cachedPerson mutableCopy]; out[@"resolveComplete"] = @YES;
        self.resolveRoute = @"本地缓存";
        completion(out,nil); return;
    }
    [self logResolve:@"解析路0 本地缓存/主播库: 未命中，走串行链(web直查探活→native搜索→sec补uid，总≤3请求)"];
    [self resolveHandleSerial:value kind:kind step:0 completion:completion];
}
- (void)resolveRoom:(NSString *)value kind:(NSString *)kind retry:(NSUInteger)retry completion:(DyyinFansReply)completion {
    if (DyyinFansWebRiskReasonV102() && [kind isEqual:@"webRID"] && value.length && !self.roomFallbackTried) {
        [self logResolve:[NSString stringWithFormat:@"%@，直播间解析跳过web进房，web_rid走native搜索/资料", [self riskWaitText]]];
        [self resolveSearchKeyword:value kind:DyyinFansUID(value) ? @"numeric" : @"handle" retry:0 completion:completion];
        return;
    }
    // 直播间链接：进房探针换主播 uid（owner_user_id_str），未开播也尽量拿 owner；失败再把 web_rid 当抖音号搜。
    NSDictionary *params = [kind isEqual:@"roomID"]
        ? @{@"room_id":value,@"enter_from":@"web_live",@"cookie_enabled":@"true",@"browser_language":@"zh-CN",@"browser_platform":@"Win32",@"browser_name":@"Chrome",@"browser_version":@"135.0.0.0",@"language":@"zh-CN"}
        : @{@"web_rid":value,@"enter_from":@"web_live",@"cookie_enabled":@"true",@"browser_language":@"zh-CN",@"browser_platform":@"Win32",@"browser_name":@"Chrome",@"browser_version":@"135.0.0.0",@"language":@"zh-CN"};
    [self stage:@"正在解析直播间…" start:^(DyyinFansReply receive) {
        self.web = [DyyinFansWebClientV103 new];
        [self.web getLivePath:@"/webcast/room/web/enter/" params:params completion:receive];
    } reply:^(id response,NSError *error) {
        NSInteger status = DyyinFansSearchStatus(DyyinFansFirst(response,@[@"status_code",@"statusCode"]));
        if (!error && status && status != 0) error = DyyinFansError(status,@"直播间解析暂未完成。");
        NSString *ownerUID = @"", *ownerSec = @"", *roomID = @"";
        id data = DyyinFansRead(response,@"data");
        NSMutableArray *rooms = [NSMutableArray new];
        if ([DyyinFansRead(data,@"data") isKindOfClass:NSArray.class] && [DyyinFansRead(data,@"data") count]) [rooms addObject:DyyinFansRead(data,@"data")[0]];
        if ([DyyinFansRead(data,@"room") isKindOfClass:NSDictionary.class]) [rooms addObject:DyyinFansRead(data,@"room")];
        if ([data isKindOfClass:NSDictionary.class]) [rooms addObject:data];
        for (id room in rooms) {
            if (!ownerUID.length) ownerUID = DyyinFansString(DyyinFansFirst(room,@[@"owner_user_id_str",@"owner_id_str",@"anchor_id_str",@"owner_user_id",@"anchor_id"]));
            if (!roomID.length) roomID = DyyinFansString(DyyinFansFirst(room,@[@"id_str",@"room_id",@"id"]));
            id owner = DyyinFansFirst(room,@[@"owner",@"anchor",@"host",@"owner_user",@"anchor_user"]);
            NSDictionary *person = DyyinFansPerson(owner);
            if (person) {
                if (!ownerUID.length) ownerUID = person[@"uid"];
                if (!ownerSec.length) ownerSec = person[@"secUID"];
                if (DyyinFansUID(ownerUID)) {
                    NSMutableDictionary *out = [person mutableCopy];
                    if (DyyinFansUID(roomID)) out[@"roomID"] = roomID;
                    if ([kind isEqual:@"webRID"]) out[@"webRID"] = value;
                    [self logResolve:@"直播间进房探针: 命中主播资料"];
                    [self loadAnchor:out completion:completion]; return;
                }
            }
        }
        if (DyyinFansUID(ownerUID)) {
            NSMutableDictionary *expected = [@{@"uid":ownerUID} mutableCopy];
            if (DyyinFansSecUID(ownerSec)) expected[@"secUID"] = ownerSec;
            if (DyyinFansUID(roomID)) expected[@"roomID"] = roomID;
            if ([kind isEqual:@"webRID"]) expected[@"webRID"] = value;
            [self logResolve:@"直播间进房探针: 拿到主播 uid，走资料补全"];
            [self loadAnchor:expected completion:completion]; return;
        }
        [self logResolve:[NSString stringWithFormat:@"直播间进房探针: %@，换抖音号搜索兜底",
            error ? [NSString stringWithFormat:@"失败 err%ld",(long)error.code] : @"未拿到主播 uid（可能未开播）"]];
        [self noteResolveFailure:error];
        if (([self resolveLimited:error] || [self resolveAuthBlocked:error]) && retry < 1 && [self resolveShouldRetry]) {
            NSUInteger generation = self.generation;
            [self logResolve:[NSString stringWithFormat:@"直播间进房探针: %@，3秒后重试1次",
                [self resolveLimited:error] ? @"限流" : @"登录态被拒"]];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((self.resolveActive?1.0:3.0)*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
                if (self.terminal && self.generation == generation)
                    [self resolveRoom:value kind:kind retry:retry+1 completion:completion];
            });
            return;
        }
        if (self.roomFallbackTried) {
            // 抖音号进房兜底失败：不再回头搜索（防递归），按各路最有代表性的失败分类报错。
            [self finishSearch:completion error:self.resolveFailure ?: error keyword:value];
            return;
        }
        if ([kind isEqual:@"webRID"] && value.length) {
            // web_rid 常与抖音号相同；纯数字时走 numeric（先抖音号后 uid），否则按抖音号搜。
            [self resolveSearchKeyword:value kind:DyyinFansUID(value) ? @"numeric" : @"handle" retry:0 completion:completion];
            return;
        }
        completion(nil, error ?: DyyinFansError(404,@"直播间未返回主播资料（可能未开播），换主页链接试试。"));
    }];
}
- (void)resolveParsed:(NSDictionary *)parsed completion:(DyyinFansReply)completion {
    NSString *kind = parsed[@"kind"], *value = parsed[@"value"];
    [self logResolve:[NSString stringWithFormat:@"输入解析: 类型=%@",kind ?: @"未知"]];
    if ([kind isEqual:@"url"]) {
        [self stage:@"正在展开分享链接…" start:^(DyyinFansReply receive) {
            self.redirector = [DyyinFansRedirectorV103 new]; [self.redirector open:[NSURL URLWithString:value] completion:receive];
        } reply:^(NSURL *url, NSError *error) {
            self.redirector = nil;
            NSDictionary *next = url ? DyyinFansParseInput(url.absoluteString, DyyinFansInputAutomatic, nil) : nil;
            if (error || !next || [next[@"kind"] isEqual:@"url"]) {
                [self logResolve:[NSString stringWithFormat:@"分享链接展开: %@",
                    error ? [NSString stringWithFormat:@"失败 err%ld",(long)error.code] : @"展开后仍无作者标识"]];
                completion(nil, error ?: DyyinFansError(404, @"链接中没有可识别的作者或作品，请重新复制分享链接。")); return;
            }
            [self logResolve:[NSString stringWithFormat:@"分享链接展开: 成功，类型=%@",next[@"kind"]]];
            [self resolveParsed:next completion:completion];
        }]; return;
    }
    if ([kind isEqual:@"handle"] || [kind isEqual:@"nickname"] || [kind isEqual:@"numeric"]) {
        if (self.backgroundWork) {
            completion(nil,DyyinFansError(409,@"自动任务不会搜索抖音号，请在星牌查询中手动确认账号。")); return;
        }
        [self resolveSearchKeyword:value kind:kind retry:0 completion:completion];
        return;
    }
    if ([kind isEqual:@"webRID"] || [kind isEqual:@"roomID"]) {
        [self resolveRoom:value kind:kind retry:0 completion:completion];
        return;
    }
    if ([kind isEqual:@"video"]) {
        [self get:DyyinFansPrivate(DyyinFansVideoPath) params:@{@"aweme_id": value} reply:^(id response, NSError *error) {
            id video = DyyinFansFirst(response, @[@"aweme_detail", @"awemeDetail"]);
            NSDictionary *person = DyyinFansPerson(DyyinFansRead(video, @"author"));
            [self logResolve:person ? @"作品链接: 拿到作者资料" :
                [NSString stringWithFormat:@"作品链接: %@，换 sec_uid/uid 兜底",
                    error ? [NSString stringWithFormat:@"失败 err%ld",(long)error.code] : @"未返回作者"]];
            if (person) { completion(person, nil); return; }
            // 作品接口没给 author 时，深挖响应里的 sec_uid/uid 再走资料补全。
            NSString *sec = DyyinFansString(DyyinFansFirst(response,@[@"sec_uid",@"sec_user_id"]));
            NSString *uid = DyyinFansString(DyyinFansFirst(DyyinFansRead(response,@"data"),@[@"author_user_id",@"owner_id",@"anchor_id"]));
            if (DyyinFansSecUID(sec)) { [self loadAnchor:@{@"secUID":sec} completion:completion]; return; }
            if (DyyinFansUID(uid)) { [self loadAnchor:@{@"uid":uid} completion:completion]; return; }
            completion(nil, error ?: DyyinFansError(404, @"作品不可用或未返回作者信息。"));
        }]; return;
    }
    NSDictionary *expected = @{[kind isEqual:@"uid"] ? @"uid" : @"secUID":value};
    [self logResolve:[kind isEqual:@"uid"] ? @"数字 uid: 直接走资料补全" : @"sec_uid: 直接走资料补全"];
    [self loadAnchor:expected completion:completion];
}
- (BOOL)stopSearchForError:(NSError *)error completion:(DyyinFansReply)completion {
    if (self.backgroundWork) {
        completion(nil,DyyinFansError(409,@"自动任务不会搜索抖音号，请在星牌查询中手动确认账号。"));
        return YES;
    }
    NSError *blocked = DyyinFansSearchBackoff(self.account,self.accountGeneration,error);
    if (!blocked) return NO;
    // 搜索退避不直接判死：纯数字输入还能走 uid 资料路（finishSearch 兜底），其余明确报限流分类。
    [self logResolve:[NSString stringWithFormat:@"用户搜索: 退避中 err%ld",(long)blocked.code]];
    completion(nil,blocked);
    return YES;
}
- (BOOL)acceptSearch:(id)value handle:(NSString *)handle completion:(DyyinFansReply)completion {
    NSMutableDictionary *matches = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in DyyinFansSearchPeople(value)) {
        NSDictionary *person = entry[@"person"]; NSString *key = [person[@"uid"] length] ? person[@"uid"] : person[@"secUID"];
        if (!key.length) continue;
        if (self.searchCandidates.count < 60 || self.searchCandidates[key]) self.searchCandidates[key] = person;
        BOOL exact = DyyinFansHandleMatches(entry[@"raw"],handle)
            || ([self.searchKind isEqual:@"nickname"] && [DyyinFansString(person[@"name"]) caseInsensitiveCompare:handle] == NSOrderedSame)
            || ([self.searchKind isEqual:@"numeric"] && [DyyinFansString(person[@"uid"]) isEqual:handle]);
        if (exact) matches[key] = person;
    }
    if (matches.count == 1) {
        [self logResolve:[NSString stringWithFormat:@"用户搜索: 精确命中（%@）",self.searchKind ?: @"handle"]];
        [self loadAnchor:matches.allValues.firstObject completion:completion]; return YES;
    }
    if (matches.count > 1) {
        [self logResolve:[NSString stringWithFormat:@"用户搜索: 精确命中 %lu 个，请用户选择",(unsigned long)matches.count]];
        completion(nil,[NSError errorWithDomain:@"DyyinFans" code:300 userInfo:@{NSLocalizedDescriptionKey:@"请选择要查询的账号。",@"DyyinFansCandidates":matches.allValues}]); return YES;
    }
    return NO;
}
- (void)finishSearch:(DyyinFansReply)completion error:(NSError *)error keyword:(NSString *)keyword {
    // 纯数字搜不到精确抖音号时，按 uid 再走资料补全（数字 uid 输入的正路）。
    if ([self.searchKind isEqual:@"numeric"] && DyyinFansUID(keyword)) {
        [self logResolve:@"用户搜索: 无精确抖音号，换数字 uid 资料补全"];
        [self loadAnchor:@{@"uid":keyword} completion:^(id person,NSError *failure) {
            if (person) { completion(person,nil); return; }
            [self logResolve:[NSString stringWithFormat:@"数字 uid 资料补全: 失败 err%ld",(long)failure.code]];
            if (self.searchCandidates.count) {
                NSArray *people = [self.searchCandidates.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) { return [DyyinFansPersonName(a) compare:DyyinFansPersonName(b)]; }];
                completion(nil,[NSError errorWithDomain:@"DyyinFans" code:300 userInfo:@{NSLocalizedDescriptionKey:@"请选择对应账号，确认头像与抖音号后继续。",@"DyyinFansCandidates":people}]);
            } else {
                [self noteResolveFailure:error]; [self noteResolveFailure:failure];
                completion(nil,self.resolveFailure
                    ?: DyyinFansError(404,@"账号不存在：该数字既不是已匹配的抖音号，也查不到对应 uid。"));
            }
        }];
        return;
    }
    [self noteResolveFailure:error];
    if (!self.resolveActive && !self.searchCandidates.count && !self.roomFallbackTried && keyword.length
        && ([self.searchKind isEqual:@"handle"] || [self.searchKind isEqual:@"numeric"])) {
        // 搜索一路登录失败不整体判死：抖音号常与 web_rid 相同，进房探针换主播 uid 再兜底。
        self.roomFallbackTried = YES;
        [self logResolve:@"用户搜索: 未获通过/无候选，换进房探针(web_rid=抖音号)兜底"];
        [self resolveRoom:keyword kind:@"webRID" retry:0 completion:completion];
        return;
    }
    if (self.searchCandidates.count) {
        NSArray *people = [self.searchCandidates.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) { return [DyyinFansPersonName(a) compare:DyyinFansPersonName(b)]; }];
        [self logResolve:[NSString stringWithFormat:@"用户搜索: 无精确命中，给出 %lu 个候选请用户选择",(unsigned long)people.count]];
        completion(nil,[NSError errorWithDomain:@"DyyinFans" code:300 userInfo:@{NSLocalizedDescriptionKey:@"请选择对应账号，确认头像与抖音号后继续。",@"DyyinFansCandidates":people}]);
    } else {
        [self logResolve:[NSString stringWithFormat:@"用户搜索: 无候选%@",error ? [NSString stringWithFormat:@" err%ld",(long)error.code] : @""]];
        NSString *risk = [self riskWaitText];
        if (risk) [self logResolve:@"用户搜索: 被web冷却挡住（单次探活未通），不是查无此人"];
        completion(nil,risk ? DyyinFansError(401,risk) : (self.resolveFailure ?: error ?: DyyinFansError(404,[self.searchKind isEqual:@"nickname"]
            ? @"账号不存在：没搜到这个昵称，核对昵称或换抖音号/主页链接。"
            : @"账号不存在：未匹配到该抖音号，请核对后重试。")));
    }
}
- (void)searchHandle:(NSString *)handle cursor:(id)cursor page:(NSUInteger)page retry:(NSUInteger)retry completion:(DyyinFansReply)completion {
    id manager = self.search;
    __weak typeof(self) weakSelf = self;
    [self stage:@"正在匹配账号…" start:^(DyyinFansReply receive) {
        void (^callback)(id,id) = ^(id users,id rawError) {
            receive([weakSelf nativeSearchResponse:users manager:manager], [weakSelf nativeSearchError:rawError]);
        };
        DyyinFansCall(manager,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:",@[handle,cursor,@(page == 0),callback]);
    } reply:^(id value,NSError *error) {
        error = DyyinFansSearchFailure(value,error);
        if (!error && [self acceptSearch:value handle:handle completion:completion]) return;
        [self noteResolveFailure:error];
        [self logResolve:[NSString stringWithFormat:@"原生用户搜索: 通道=native抖音栈(天然登陆态) 状态=%@ 行数=%lu",
            error ? [NSString stringWithFormat:@"err%ld",(long)error.code] : @"0",
            (unsigned long)DyyinFansSearchPeople(value).count]];
        if ([self resolveLimited:error]) {
            [self logResolve:@"原生用户搜索: 命中风控/限流码，立即停止，不换web搜索"];
            [self finishSearch:completion error:error keyword:handle]; return;
        }
        // 冷却中 web 搜索只单次探活一次（route0），不跑备路连撞。
        [self searchWeb:handle route:0 cursor:@0 page:0 retry:0 completion:completion];
    }];
}
- (void)searchWeb:(NSString *)handle route:(NSUInteger)route cursor:(NSNumber *)cursor page:(NSUInteger)page retry:(NSUInteger)retry completion:(DyyinFansReply)completion {
    if (route > 0 && DyyinFansWebRiskReasonV102()) { [self finishSearch:completion error:DyyinFansError(401, [self riskWaitText]) keyword:handle]; return; }
    if (route >= 2) { [self finishSearch:completion error:nil keyword:handle]; return; }
    [self resolveProgress:route == 0 ? @"网页用户搜索" : @"网页用户搜索(备路)"];
    NSDictionary *params = @{@"keyword":handle,@"search_id":[NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""],@"search_channel":route == 0 ? @"aweme_user" : @"aweme_user_web",@"search_type":@"1",@"offset":cursor.stringValue,@"count":@"20",@"sort_type":@"0",@"publish_time":@"0",@"search_source":@"normal_search",@"query_correct_type":@"1",@"is_filter_search":@"0",@"pc_search_type":@"1",@"from_group_id":@"",@"need_filter_settings":@"1",@"list_type":@"single"};
    [self web:route == 0 ? @"search" : @"discover" params:params reply:^(id value,NSError *error) {
        error = DyyinFansSearchFailure(value,error);
        if (!error && [self acceptSearch:value handle:handle completion:completion]) return;
        [self noteResolveFailure:error];
        [self logResolve:[NSString stringWithFormat:@"网页用户搜索: 通道=web(www按域Cookie+捕获头优先) 状态=%@ 行数=%lu",
            error ? [NSString stringWithFormat:@"err%ld",(long)error.code] : @"0",
            (unsigned long)DyyinFansSearchPeople(value).count]];
        [self finishSearch:completion error:error keyword:handle];
    }];
}
- (void)resolveInput:(NSString *)input mode:(DyyinFansInputMode)mode completion:(DyyinFansReply)completion {
    DyyinFansWebWarmCookiesV102();
    if (![self prepare:completion]) return;
    [self beginResolveDeadline];
    NSError *error; NSDictionary *parsed = DyyinFansParseInput(input, mode, &error);
    if (!parsed) { [self logResolve:@"输入解析: 无法识别"]; [self finish:nil error:[self enrichError:error]]; return; }
    [self resolveParsed:parsed completion:^(id person,NSError *failure) {
        if (!self.terminal) return; // 总超时已结束并恢复可重试，迟到回调丢弃
        if (failure) { [self finish:nil error:[self enrichError:failure]]; return; }
        if ([person isKindOfClass:NSDictionary.class] && [person[@"resolveComplete"] boolValue] && DyyinFansUID(person[@"uid"])) {
            [self finish:[self enrichPerson:person route:self.resolveRoute.length ? self.resolveRoute : parsed[@"kind"]] error:nil]; return;
        }
        [self loadAnchor:person completion:^(id complete,NSError *error) {
            if (!self.terminal) return;
            if (complete) [self finish:[self enrichPerson:complete route:self.resolveRoute.length ? self.resolveRoute : parsed[@"kind"]] error:nil];
            else [self finish:nil error:[self enrichError:error]];
        }];
    }];
}
- (void)resolveProfileInput:(NSString *)input enabled:(BOOL (^)(void))enabled completion:(DyyinFansReply)completion {
    if (![self prepare:completion enabled:enabled]) return;
    [self beginResolveDeadline];
    NSError *error = nil; NSDictionary *parsed = DyyinFansParseInput(input,DyyinFansInputAutomatic,&error);
    if (!parsed) { [self logResolve:@"输入解析: 无法识别"]; [self finish:nil error:[self enrichError:error]]; return; }
    [self resolveParsed:parsed completion:^(id person,NSError *failure) {
        if (!self.terminal) return; // 总超时已结束并恢复可重试，迟到回调丢弃
        if (failure) { [self finish:nil error:[self enrichError:failure]]; return; }
        if ([person isKindOfClass:NSDictionary.class] && [person[@"resolveComplete"] boolValue] && DyyinFansUID(person[@"uid"])) {
            [self finish:[self enrichPerson:person route:self.resolveRoute.length ? self.resolveRoute : parsed[@"kind"]] error:nil]; return;
        }
        [self loadAnchor:person completion:^(id complete,NSError *error) {
            if (!self.terminal) return;
            if (complete) [self finish:[self enrichPerson:complete route:self.resolveRoute.length ? self.resolveRoute : parsed[@"kind"]] error:nil];
            else [self finish:nil error:[self enrichError:error]];
        }];
    }];
}
- (void)queryInput:(NSString *)input mode:(DyyinFansInputMode)mode target:(NSDictionary *)target anchor:(NSDictionary *)anchor completion:(void (^)(DyyinFansResultV103 *, NSError *))completion {
    if (![self prepare:^(id value, NSError *error) { completion(value, error); }]) return;
    DyyinFansReply resolved = ^(NSDictionary *person, NSError *error) {
        if (error || !person) { [self finish:nil error:error ?: DyyinFansError(404, @"未找到作者。")]; return; }
        if (anchor) {
            [self loadAnchor:anchor completion:^(NSDictionary *resolvedAnchor, NSError *failure) {
                if (failure) { [self finish:nil error:failure]; return; }
                [self fetchLive:person anchor:resolvedAnchor];
            }];
        } else [self fetchLive:person anchor:nil];
    };
    if (target && DyyinFansUID(target[@"uid"])) [self loadAnchor:target completion:resolved];
    else {
        NSError *error; NSDictionary *parsed = target && DyyinFansSecUID(target[@"secUID"]) ? @{@"kind": @"secUID", @"value": target[@"secUID"]} : DyyinFansParseInput(input, mode, &error);
        if (!parsed) { [self finish:nil error:error]; return; }
        [self beginResolveDeadline];
        [self resolveParsed:parsed completion:^(NSDictionary *person,NSError *failure) {
            if (!self.terminal) return;
            [self endResolveDeadline];
            if (failure) resolved(nil,failure); else [self loadAnchor:person completion:resolved];
        }];
    }
}
- (void)refreshPerson:(NSDictionary *)person completion:(DyyinFansReply)completion {
    if (![self prepare:completion]) return;
    [self loadAnchor:person force:YES completion:^(id value,NSError *error) { [self finish:value error:error]; }];
}
- (void)loadAnchor:(NSDictionary *)anchor completion:(DyyinFansReply)completion { [self loadAnchor:anchor force:NO completion:completion]; }
- (void)loadAnchor:(NSDictionary *)anchor force:(BOOL)force completion:(DyyinFansReply)completion {
    NSDictionary *cached = force ? nil : DyyinFansCachedProfile(anchor);
    if (cached) {
        NSMutableDictionary *out = [cached mutableCopy];
        for (NSString *key in @[@"roomID",@"webRID"]) if ([anchor[key] length] && ![out[key] length]) out[key] = anchor[key];
        [self logResolve:@"资料补全: 命中缓存"];
        completion(out,nil); return;
    }
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    if (DyyinFansUID(anchor[@"uid"])) params[@"user_id"] = anchor[@"uid"];
    if (DyyinFansSecUID(anchor[@"secUID"])) params[@"sec_user_id"] = anchor[@"secUID"];
    if (!params.count) { completion(nil,DyyinFansError(400,@"账号标识无效，请重新复制主页链接。")); return; }
    __block BOOL finished = NO;
    void (^succeed)(NSDictionary *) = ^(NSDictionary *profile) {
        if (finished) return; finished = YES;
        NSMutableDictionary *complete = [anchor mutableCopy];
        for (NSString *key in profile) if ((![key isEqual:@"uid"] && ![key isEqual:@"secUID"]) || [profile[key] length]) complete[key] = profile[key];
        for (NSString *key in @[@"roomID",@"webRID"]) if ([anchor[key] length] && ![complete[key] length]) complete[key] = anchor[key];
        DyyinFansCacheProfile(complete); [self cacheResolvedHandle:complete]; completion(complete,nil);
    };
    void (^fail)(NSError *) = ^(NSError *error) {
        if (finished) return; finished = YES;
        // 已有数字 uid 时资料补全失败不判死：粉丝团名册只需要 uid，先查团再说。
        if (DyyinFansUID(anchor[@"uid"])) {
            [self logResolve:[NSString stringWithFormat:@"资料补全: 失败 err%ld，已有 uid 直接查粉丝团",(long)error.code]];
            completion(anchor,nil); return;
        }
        completion(nil,error ?: DyyinFansError(409,@"返回资料与账号不一致，请重新选择。"));
    };
    // 变体链：native(双标识) -> web(双标识) -> web(仅uid) -> web(仅sec)，限流降速重试一次。
    NSMutableArray *variants = [NSMutableArray new];
    [variants addObject:@{@"label":@"native资料",@"channel":@"native",@"params":params}];
    NSMutableDictionary *webParams = [params mutableCopy]; webParams[@"publish_video_strategy_type"] = @"2";
    [variants addObject:@{@"label":@"web资料(profile/other)",@"channel":@"web",@"params":webParams}];
    if (params[@"user_id"] && params[@"sec_user_id"]) {
        [variants addObject:@{@"label":@"web资料(仅uid)",@"channel":@"web",
            @"params":@{@"user_id":params[@"user_id"],@"publish_video_strategy_type":@"2"}}];
        [variants addObject:@{@"label":@"web资料(仅sec_uid)",@"channel":@"web",
            @"params":@{@"sec_user_id":params[@"sec_user_id"],@"publish_video_strategy_type":@"2"}}];
    }
    __block NSUInteger idx = 0;
    NSMutableArray *holder = [NSMutableArray new];
    void (^step)(void) = ^{
        if (finished) { [holder removeAllObjects]; return; }
        if (idx >= variants.count) { [holder removeAllObjects]; fail(nil); return; }
        NSDictionary *variant = variants[idx++];
        [self resolveProgress:[NSString stringWithFormat:@"资料补全(%@)",variant[@"label"]]];
        DyyinFansReply reply = ^(id response,NSError *error) {
            NSDictionary *profile = DyyinFansPerson(DyyinFansRead(response,@"user") ?: DyyinFansRead(DyyinFansRead(response,@"data"),@"user") ?: response);
            if (!error && DyyinFansSamePerson(anchor,profile)) {
                [self logResolve:[NSString stringWithFormat:@"%@: 成功",variant[@"label"]]];
                [holder removeAllObjects]; succeed(profile); return;
            }
            NSInteger status = DyyinFansSearchStatus(DyyinFansFirst(response,@[@"status_code",@"statusCode"]));
            if (!error && status && status != 0) error = DyyinFansError(status,@"资料接口暂未返回可用资料。");
            [self logResolve:[NSString stringWithFormat:@"%@: %@，换下一路",variant[@"label"],
                error ? [NSString stringWithFormat:@"失败 err%ld",(long)error.code] : @"返回资料不一致"]];
            if (self.resolveActive && DyyinFansUID(anchor[@"uid"])) {
                // 已有uid查团足够：解析阶段资料补全一路失败不再串行试web变体叠加超时。
                [self logResolve:@"资料补全: 解析阶段已有 uid，直接查粉丝团"];
                [holder removeAllObjects]; succeed(anchor); return;
            }
            if ([self resolveLimited:error] && idx < variants.count) {
                NSUInteger generation = self.generation;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((self.resolveActive?1.0:3.0)*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
                    if (self.terminal && self.generation == generation) ((void (^)(void))holder.firstObject)();
                });
                return;
            }
            if (idx >= variants.count) { [holder removeAllObjects]; fail(error); return; }
            ((void (^)(void))holder.firstObject)();
        };
        if ([variant[@"channel"] isEqual:@"native"])
            [self get:DyyinFansPrivate(DyyinFansNativeProfilePath) params:variant[@"params"] reply:reply];
        else
            [self web:@"profile" params:variant[@"params"] reply:reply];
    };
    [holder addObject:[step copy]];
    step();
}
- (DyyinFansResultV103 *)emptyResult:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    DyyinFansResultV103 *result = [DyyinFansResultV103 new]; result.person = person; result.anchor = anchor; result.clubs = @[]; result.date = NSDate.date; return result;
}
- (BOOL)hasBadge:(DyyinFansResultV103 *)result anchor:(NSDictionary *)anchor {
    if (!anchor) return result.clubs.count > 0;
    for (NSDictionary *club in result.clubs) if ([club[@"anchorUID"] isEqual:anchor[@"uid"]] && [club[@"level"] integerValue] > 0) return YES;
    return NO;
}
- (BOOL)hasStrongBadge:(DyyinFansResultV103 *)result anchor:(NSDictionary *)anchor {
    if (!anchor) return [self hasBadge:result anchor:nil];
    for (NSDictionary *club in result.clubs) if ([club[@"anchorUID"] isEqual:anchor[@"uid"]] && [club[@"level"] integerValue]>1) return YES;
    return NO;
}
- (void)merge:(DyyinFansResultV103 *)extra into:(DyyinFansResultV103 *)result {
    if (!extra || !DyyinFansSamePerson(result.person,extra.person)) return;
    [result mergeGradeFromResult:extra];
    NSMutableDictionary *person = [result.person mutableCopy];
    for (NSString *key in extra.person) if (DyyinFansString(extra.person[key]).length) person[key] = extra.person[key];
    result.person = person;
    NSMutableDictionary *clubs = [NSMutableDictionary dictionary];
    for (NSDictionary *club in [result.clubs arrayByAddingObjectsFromArray:extra.clubs ?: @[]]) {
        NSString *key = [club[@"anchorUID"] length] ? club[@"anchorUID"] : [@"name:" stringByAppendingString:club[@"clubName"]];
        NSDictionary *old=clubs[key];
        if (!old || [club[@"level"] integerValue]>=[old[@"level"] integerValue]) clubs[key] = club;
    }
    result.clubs = clubs.allValues;
}
- (void)web:(NSString *)route params:(NSDictionary *)params reply:(DyyinFansReply)reply {
    BOOL profile = [@[@"lookup",@"lookupSigned",@"profile",@"search",@"discover"] containsObject:route];
    [self stage:profile ? @"正在查找账号资料…" : @"正在查询灯牌资料…" start:^(DyyinFansReply receive) {
        self.web = [DyyinFansWebClientV103 new];
        if (self.resolveActive && profile) { self.web.priority = DyyinFansWebPriorityCriticalV102; self.web.queueLabel = @"主播解析"; }
        // 解析单次直查/搜索探活：冷却中允许这一次，名册/批量不走此路仍被拦。
        if (self.resolveActive && ([route isEqual:@"lookup"] || [route isEqual:@"search"]))
            self.web.allowRiskProbeOnce = YES;
        [self.web get:route params:params completion:receive];
    } reply:reply];
}
- (NSDictionary *)cardParams:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    NSString *room=DyyinFansString(anchor[@"roomID"]);
    if (!room.length || !DyyinFansUID(room)) room=@"0";
    return @{@"target_uid":person[@"uid"] ?: @"0",@"sec_target_uid":person[@"secUID"] ?: @"",@"anchor_id":anchor[@"uid"] ?: @"0",@"sec_anchor_id":anchor[@"secUID"] ?: @"",@"current_room_id":room};
}
- (void)fetchLive:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    DyyinFansResultV103 *result = [self emptyResult:person anchor:anchor];
    if (anchor && DyyinFansWebConnectedV102()) {
        [self web:anchor ? @"card" : @"user" params:[self cardParams:person anchor:anchor] reply:^(id response,NSError *error) {
            DyyinFansResultV103 *card = !error ? [DyyinFansResultV103 fromProfileResponse:response target:person anchor:anchor error:nil] : nil;
            [self merge:card into:result];

            if ([self hasStrongBadge:result anchor:anchor]) [self completeBadge:result anchor:anchor];
            else [self nativeUser:person anchor:anchor result:result triedWeb:YES];
        }];
    } else [self nativeUser:person anchor:anchor result:result triedWeb:NO];
}
- (void)readNativeUser:(NSDictionary *)person anchor:(NSDictionary *)anchor reply:(DyyinFansReply)reply {
    [self stage:@"正在读取消费等级…" start:^(DyyinFansReply receive) {
        self.native = [NSClassFromString(@"HTSLiveUserAPI") new];
        if (!DyyinFansHas(self.native,@"fetchUserInfoWithParams:tintTags:finished:","v","@@@")) { receive(nil,DyyinFansError(503,@"暂时无法读取资料。")); return; }
        NSMutableDictionary *params = [[self cardParams:person anchor:anchor] mutableCopy];
        [params addEntriesFromDictionary:@{@"room_id":params[@"current_room_id"],@"packed_level":@2,@"with_host_info":@1,@"source":@0,@"request_from":@"",@"target_display_role":@0}];
        void (^callback)(id,NSError *) = ^(id value,NSError *error) { receive(value,error); };
        DyyinFansCall(self.native,@"fetchUserInfoWithParams:tintTags:finished:",@[params,@{},callback]);
    } reply:reply];
}
- (void)queryProfileLevel:(NSDictionary *)person completion:(void (^)(NSNumber *))completion {

    if (![self prepare:^(id value,NSError *error) {
        DyyinFansResultV103 *result=[value isKindOfClass:DyyinFansResultV103.class] ? value : nil;

        if (!error && result.level) DyyinFansCacheGrade(result);
        if (completion) completion(error ? nil : result.level);
    }]) return;
    if (DyyinFansUID(person[@"uid"])) [self fetchLive:person anchor:nil];
    else [self loadAnchor:person completion:^(id resolved,NSError *error) {
        if (error || !resolved) [self finish:nil error:error ?: DyyinFansError(404,@"未取得用户标识")];
        else [self fetchLive:resolved anchor:nil];
    }];
}
- (void)nativeUser:(NSDictionary *)person anchor:(NSDictionary *)anchor result:(DyyinFansResultV103 *)result triedWeb:(BOOL)triedWeb {
    [self readNativeUser:person anchor:anchor reply:^(id user,NSError *error) {
        DyyinFansResultV103 *extra = !error ? [DyyinFansResultV103 fromUser:user target:person anchor:anchor error:nil] : nil;
        if (!extra && !error) extra=[DyyinFansResultV103 fromProfileResponse:user target:person anchor:anchor error:nil];
        [self merge:extra into:result];
        if (!anchor && self.partialResult && result.level) self.partialResult(result);
        if ([self hasStrongBadge:result anchor:anchor] || (!anchor && result.level)) { [self completeBadge:result anchor:anchor]; return; }
        if (!triedWeb && DyyinFansWebConnectedV102()) {
            [self web:anchor ? @"card" : @"user" params:[self cardParams:person anchor:anchor] reply:^(id response,NSError *failure) {
                DyyinFansResultV103 *card = !failure ? (anchor ? [DyyinFansResultV103 fromProfileResponse:response target:person anchor:anchor error:nil] : [DyyinFansResultV103 fromUser:DyyinFansRead(response,@"data") target:person error:nil]) : nil;
                [self merge:card into:result];
                if ([self hasStrongBadge:result anchor:anchor] || (!anchor && result.level)) [self completeBadge:result anchor:anchor];
                else [self nativeCard:person anchor:anchor result:result];
            }];
        } else [self nativeCard:person anchor:anchor result:result];
    }];
}
- (void)nativeCard:(NSDictionary *)person anchor:(NSDictionary *)anchor result:(DyyinFansResultV103 *)result {
    id request = [NSClassFromString(@"HTSLiveApiRequest") new]; id api = [NSClassFromString(@"HTSLiveApi") new];
    DyyinFansSet(request,@"path",@"/user/profile/");
    NSString *url = DyyinFansString(DyyinFansCall(api,@"urlWithRequest:",request ? @[request] : @[]));
    if (!url.length || ![[NSURL URLWithString:url].path isEqual:DyyinFansPrivate(DyyinFansCardPath)]) url = [DyyinFansPrivate(DyyinFansNativeOrigin) stringByAppendingString:DyyinFansPrivate(DyyinFansCardPath)];
    NSMutableDictionary *params = [[self cardParams:person anchor:anchor] mutableCopy]; [params addEntriesFromDictionary:@{@"packed_level":@2,@"scene":@0,@"request_from":@""}];
    [self getURL:url params:params progress:@"正在查询主播灯牌…" reply:^(id response,NSError *error) {
        DyyinFansResultV103 *card = !error ? [DyyinFansResultV103 fromProfileResponse:response target:person anchor:anchor error:nil] : nil;
        [self merge:card into:result];
        if ([self hasStrongBadge:result anchor:anchor] || !anchor) [self completeBadge:result anchor:anchor];
        else [self members:result anchor:anchor offset:0 page:0 previous:@""];
    }];
}
- (void)members:(DyyinFansResultV103 *)result anchor:(NSDictionary *)anchor offset:(NSUInteger)offset page:(NSUInteger)page previous:(NSString *)previous {
    NSDictionary *params = @{@"anchor_id":anchor[@"uid"],@"sec_anchor_id":anchor[@"secUID"] ?: @"",@"source":@"1",@"type":@"1",@"offset":@(offset),@"count":@20};
    DyyinFansReply reply=^(id response,NSError *error) {
        id data = DyyinFansRead(response,@"data"); id rows = DyyinFansFirst(data,@[@"club_user_list",@"user_list",@"members"]);
        if (error || ![rows isKindOfClass:NSArray.class]) { [self completeBadge:result anchor:anchor]; return; }
        NSMutableArray *fingerprints = [NSMutableArray array]; NSUInteger readable = 0, visited = 0;
        for (id row in rows) {
            if (++visited > 100) break;
            id raw = DyyinFansFirst(row,@[@"user_info",@"user"] ) ?: row; NSDictionary *person = DyyinFansPerson(raw);
            if (!person) continue; readable++; [fingerprints addObject:person[@"uid"] ?: person[@"secUID"]];
            if (!DyyinFansSamePerson(result.person,person)) continue;
            id info = DyyinFansFirst(row,@[@"user_fansclub_info",@"user_fans_club_info",@"fans_club"]) ?: DyyinFansRead(raw,@"fans_club") ?: row;
            id inner = DyyinFansRead(info,@"data"); if ([inner isKindOfClass:NSDictionary.class]) info = inner;
            if (![info isKindOfClass:NSDictionary.class]) continue;
            NSMutableDictionary *badge = [info mutableCopy]; NSString *owner = DyyinFansString(DyyinFansFirst(info,@[@"anchor_id",@"anchor_uid"]));
            if (DyyinFansUID(owner) && ![owner isEqual:anchor[@"uid"]]) continue;
            badge[@"anchor_id"] = anchor[@"uid"];
            if (!DyyinFansClubNameFromInfo(badge).length) { NSString *cn = DyyinFansClubNameFromInfo(DyyinFansRead(data,@"club_info")); if (cn.length) badge[@"club_name"] = cn; }
            DyyinFansResultV103 *match = [DyyinFansResultV103 fromUser:@{@"uid":person[@"uid"],@"secUID":person[@"secUID"],@"fans_club":@{@"data":badge}} target:result.person anchor:anchor error:nil];
            [self merge:match into:result];
            if ([self hasBadge:result anchor:anchor]) { [self completeBadge:result anchor:anchor]; return; }
        }
        NSString *fingerprint = [fingerprints componentsJoinedByString:@"|"];
        id more = DyyinFansFirst(data,@[@"has_more",@"hasMore"]); NSNumber *cursor = DyyinFansInteger(DyyinFansFirst(data,@[@"next_offset",@"offset",@"cursor"]));
        NSUInteger next = cursor ? cursor.unsignedIntegerValue : offset + [rows count];
        if (!readable || ![rows count] || [fingerprint isEqual:previous] || (more && ![more boolValue]) || next <= offset || page >= 2) { [self completeBadge:result anchor:anchor]; return; }
        NSUInteger generation = self.generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.65*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
            if (self.terminal && self.generation == generation) [self members:result anchor:anchor offset:next page:page+1 previous:fingerprint];
        });
    };
    if (DyyinFansWebConnectedV102()) [self web:@"members" params:params reply:reply];
    else [self getURL:[DyyinFansPrivate(DyyinFansNativeOrigin) stringByAppendingString:DyyinFansPrivate(DyyinFansMembersPath)]
        params:params progress:@"正在核对主播灯牌…" reply:reply];
}
- (void)completeBadge:(DyyinFansResultV103 *)result anchor:(NSDictionary *)anchor {
    if (anchor) {
        NSMutableArray *clubs = [NSMutableArray array];
        for (NSDictionary *club in result.clubs) if ([club[@"anchorUID"] isEqual:anchor[@"uid"]] && [club[@"level"] integerValue] > 0) {
            NSMutableDictionary *copy = [club mutableCopy]; copy[@"anchorName"] = DyyinFansPersonName(anchor); copy[@"avatarURL"] = anchor[@"avatarURL"] ?: @""; copy[@"profile"] = anchor; [clubs addObject:copy];
        }
        result.clubs = clubs; result.anchor = anchor;
        if (clubs.count && !DyyinFansClubNameFromInfo(clubs.firstObject).length) {
            // card/关系响应通常不带真实团名：走查粉丝团同款链路补查
            // （原生 homepage→club_user_list→web 回退），查到写团名缓存。
            NSUInteger generation = self.generation;
            [self fetchClubNameForAnchorUID:anchor[@"uid"] completion:^(NSString *name, NSString *detail) {
                if (!self.terminal || self.generation != generation) return;
                if (name.length) {
                    NSMutableDictionary *updated = [result.clubs.firstObject mutableCopy];
                    updated[@"clubName"] = name; updated[@"clubNameSource"] = @"backfill";
                    result.clubs = @[updated];
                    DyyinFansCacheClubName(anchor[@"uid"], name);
                }
                [self finishLiveResult:result anchor:anchor];
            }];
            return;
        }
    }
    [self finishLiveResult:result anchor:anchor];
}
- (void)finishLiveResult:(DyyinFansResultV103 *)result anchor:(NSDictionary *)anchor {
    result.date = NSDate.date;
    result.notice = anchor ? (result.clubs.count ? @"已查到指定主播的灯牌。" : @"暂未取得可确认的灯牌，不代表未加入。") : @"选择主播后，可以查询对应的粉丝灯牌。";
    if (!result.level && !result.clubs.count && !anchor) { [self finish:nil error:DyyinFansError(424,@"暂未取得可确认的资料，请稍后重试。")]; return; }
    [self finish:result error:nil];
}
- (void)loadLibraryProfile:(NSDictionary *)expected completion:(DyyinFansReply)completion {
    [self loadLibraryProfile:expected handle:nil completion:completion];
}
- (void)loadLibraryProfile:(NSDictionary *)expected handle:(NSString *)handle completion:(DyyinFansReply)completion {
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    if (DyyinFansUID(expected[@"uid"])) params[@"user_id"] = expected[@"uid"];
    if (DyyinFansSecUID(expected[@"secUID"])) params[@"sec_user_id"] = expected[@"secUID"];
    if (!params.count) { completion(nil,DyyinFansError(400,@"缺少可核对的主播标识。")); return; }
    [self get:DyyinFansPrivate(DyyinFansNativeProfilePath) params:params reply:^(id response,NSError *error) {
        id raw = DyyinFansRead(response,@"user") ?: DyyinFansRead(response,@"data") ?: response;
        if (raw && !error) self.diagProfile = DyyinFansDiagnosticKeyTree(raw,@"主播profile");
        NSDictionary *person = !error ? DyyinFansPerson(raw) : nil;
        if (!person || !DyyinFansSamePerson(expected,person) || !DyyinFansUID(person[@"uid"])) { completion(nil,error ?: DyyinFansError(409,@"主播资料与查询对象不一致。")); return; }
        NSDictionary *verified = handle.length ? DyyinRadarLookupVerify(response,expected,handle,&error) : nil;
        if (handle.length && !verified) { completion(nil,error); return; }
        NSMutableDictionary *merged = [expected mutableCopy];
        for (NSString *key in person) if (DyyinFansString(person[key]).length) merged[key]=person[key];
        if ([person[@"payLevel"] isKindOfClass:NSNumber.class]) merged[@"payLevel"]=person[@"payLevel"];
        if ([person[@"payDiamond"] isKindOfClass:NSNumber.class]) merged[@"payDiamond"]=person[@"payDiamond"];
        if ([person[@"payDiamondMin"] isKindOfClass:NSNumber.class]) merged[@"payDiamondMin"]=person[@"payDiamondMin"];
        if ([person[@"payDiamondMax"] isKindOfClass:NSNumber.class]) merged[@"payDiamondMax"]=person[@"payDiamondMax"];
        if (verified[@"lookupHandles"]) merged[@"lookupHandles"] = verified[@"lookupHandles"];
        completion(merged,nil);
    }];
}
- (void)searchLibraryRaw:(NSString *)handle cursor:(NSNumber *)cursor searchID:(NSString *)searchID page:(NSUInteger)page completion:(DyyinFansReply)completion {
    if ([self stopSearchForError:nil completion:completion]) return;
    NSDictionary *params = DyyinRadarLookupCachalotParameters(handle,cursor,searchID);
    [self get:DyyinRadarLookupCachalotPath params:params reply:^(id response,NSError *error) {
        error = DyyinFansSearchFailure(response,error);
        if ([self stopSearchForError:error completion:completion]) return;
        NSDictionary *parsed = error ? nil : DyyinRadarLookupSearchPage(response,handle,&error);
        if (error) { completion(nil,error); return; }
        NSDictionary *profile = parsed[@"profile"];
        if (DyyinFansUID(profile[@"uid"])) { [self loadLibraryProfile:profile handle:handle completion:completion]; return; }
        NSDictionary *pagination = DyyinRadarLookupPagination(response); NSNumber *next = pagination[@"cursor"];
        if (page < 2 && [pagination[@"more"] boolValue] && next.longLongValue > cursor.longLongValue) {
            NSUInteger generation=self.generation;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((self.resolveActive?0.5:2.0)*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
                if (self.terminal && self.generation==generation) [self searchLibraryRaw:handle cursor:next searchID:pagination[@"searchID"] page:page+1 completion:completion];
            }); return;
        }
        completion(nil,DyyinFansError(404,@"未精确匹配到该抖音号，可改用用户 UID 或主页分享链接。"));
    }];
}
- (void)searchLibraryHandle:(NSString *)handle cursor:(NSNumber *)cursor page:(NSUInteger)page completion:(DyyinFansReply)completion {
    if ([self stopSearchForError:nil completion:completion]) return;
    [self stage:@"正在核对主播抖音号…" start:^(DyyinFansReply receive) {
        void (^callback)(id,id) = ^(id value,id rawError) {
            NSError *error = [rawError isKindOfClass:NSError.class] ? rawError : rawError ? DyyinRadarError(502,@"抖音搜索回调格式不可识别。") : nil;
            receive(value,error);
        };
        DyyinFansCall(self.search,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:",@[handle,cursor,@(page==0),callback]);
    } reply:^(id response,NSError *error) {
        error = DyyinFansSearchFailure(response,error);
        if ([self stopSearchForError:error completion:completion]) return;
        if (error) {
            if (DyyinRadarLookupNativeFailureRecoverable(error)) [self searchLibraryRaw:handle cursor:@0 searchID:nil page:0 completion:completion];
            else completion(nil,error);
            return;
        }
        NSDictionary *parsed = DyyinRadarLookupSearchPage(@{@"users":response ?: @[],@"userArray":DyyinFansRead(self.search,@"userArray") ?: @[]},handle,&error);
        if (error) { completion(nil,error); return; }
        NSDictionary *profile = parsed[@"profile"];
        if (DyyinFansUID(profile[@"uid"])) { [self loadLibraryProfile:profile handle:handle completion:completion]; return; }
        id data=DyyinFansRead(response,@"data");
        NSNumber *next=DyyinFansInteger(DyyinFansRead(response,@"cursor") ?: DyyinFansRead(data,@"cursor") ?: DyyinFansRead(self.search,@"cursor"));
        id more=DyyinFansRead(response,@"has_more") ?: DyyinFansRead(data,@"has_more") ?: DyyinFansRead(self.search,@"hasMore");
        if (page < 2 && [more boolValue] && next.longLongValue > cursor.longLongValue) {
            NSUInteger generation=self.generation;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((self.resolveActive?0.5:2.0)*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
                if (self.terminal && self.generation==generation) [self searchLibraryHandle:handle cursor:next page:page+1 completion:completion];
            }); return;
        }
        [self searchLibraryRaw:handle cursor:@0 searchID:nil page:0 completion:completion];
    }];
}
- (void)resolveLibrary:(NSDictionary *)entry completion:(DyyinFansReply)completion {
    NSError *normalError; NSArray *normalized=DyyinFansLibraryNormalize(@[entry ?: @{}],&normalError);
    if (!normalized.count) { completion(nil,normalError); return; }
    entry=normalized.firstObject; NSError *cooldown; NSDictionary *cached=DyyinFansLibraryCachedProfile(entry,self.account,&cooldown);
    if (cached || cooldown) { completion(cached,cooldown); return; }
    NSString *account=self.account; NSUInteger accountGeneration=self.accountGeneration;
    DyyinFansReply resolved=^(NSDictionary *person,NSError *error) {
        if (!DyyinAccountScopeMatches(account,accountGeneration)) { [self finish:nil error:DyyinFansError(-999,@"账号已变化，请重新查询。")]; return; }
        if (!error && !DyyinFansUID(person[@"uid"])) error=DyyinFansError(404,@"未取得主播数字标识。" );
        if (!error && (DyyinFansUID(entry[@"uid"]) || DyyinFansSecUID(entry[@"secUID"])) && !DyyinFansSamePerson(entry,person)) error=DyyinFansError(409,@"主播标识与缓存不一致。");
        if (!error && !DyyinFansUID(entry[@"uid"]) && !DyyinFansSecUID(entry[@"secUID"]) && !DyyinFansHandleMatches(person,entry[@"handle"])) error=DyyinFansError(409,@"抖音号与返回资料不一致。");

        if (![error.userInfo[@"DyyinFansSearchBackoff"] boolValue]) DyyinFansLibraryCacheProfile(entry,account,error ? nil : person,error);
        completion(error ? nil : DyyinFansLibraryEnrichedEntry(entry,account),error);
    };
    if (DyyinFansUID(entry[@"uid"]) || DyyinFansSecUID(entry[@"secUID"])) { [self loadLibraryProfile:entry completion:resolved]; return; }
    if(self.backgroundWork){completion(nil,DyyinFansError(409,@"未缓存的抖音号需要手动查询，自动任务不会调用搜索。"));return;}
    if ([self stopSearchForError:nil completion:completion]) return;
    self.search=[NSClassFromString(@"AWESearchUserManager") new];
    if (!DyyinFansHas(self.search,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:","v","@@B@") && !DyyinFansHas(self.search,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:","v","@@c@")) { [self searchLibraryRaw:entry[@"handle"] cursor:@0 searchID:nil page:0 completion:resolved]; return; }
    DyyinFansSet(self.search,@"count",@30); DyyinFansSet(self.search,@"cursor",@0); DyyinFansSet(self.search,@"searchSource",@"normal_search"); DyyinFansSet(self.search,@"initialSearchSource",@"normal_search");
    [self searchLibraryHandle:entry[@"handle"] cursor:@0 page:0 completion:resolved];
}
- (void)resolveLibraryEntry:(NSDictionary *)entry enabled:(BOOL (^)(void))enabled completion:(DyyinFansReply)completion {
    if (![self prepare:completion enabled:enabled]) return;
    [self resolveLibrary:entry completion:^(id value,NSError *error) { [self finish:value error:error]; }];
}
- (void)readLibraryCard:(NSDictionary *)person entry:(NSDictionary *)entry reply:(DyyinFansReply)reply {
    // 诊断记录card房间上下文：roomID有无、资料缓存年龄（>120秒roomID已被清零，开播也带0）。
    NSString *cardRoom = DyyinFansString(entry[@"roomID"]);
    NSTimeInterval cachedAt = [entry[@"cachedAt"] doubleValue];
    NSString *ageText = cachedAt > 0 ? [NSString stringWithFormat:@"资料缓存年龄%.0f秒",NSDate.date.timeIntervalSince1970 - cachedAt] : @"资料刚刷新/无缓存时间";
    NSString *roomTail = cardRoom.length >= 2 ? [cardRoom substringFromIndex:cardRoom.length - 2] : cardRoom;
    self.diagCardContext = [NSString stringWithFormat:@"【字段诊断·card房间上下文】主播%@ card请求room_id=%@ %@ profileState=%@",
        DyyinFansPersonName(entry),
        DyyinFansUID(cardRoom) ? [NSString stringWithFormat:@"有·末2位%@",roomTail] : @"无（0）",
        ageText, DyyinFansString(entry[@"profileState"]).length ? entry[@"profileState"] : @"未知"];
    [self stage:[NSString stringWithFormat:@"正在查询 %@ 的灯牌与专属会员…",DyyinFansPersonName(entry)] start:^(DyyinFansReply receive) {
        self.native=[NSClassFromString(@"HTSLiveUserAPI") new];
        id params=DyyinFansCall([NSClassFromString(@"IESLiveProfileParamsModel") alloc],@"initWithTargetUid:anchorID:",@[person[@"uid"],entry[@"uid"]]);
        if (!params || !DyyinFansHas(self.native,@"fetchUserProfileWithParamsModel:completion:","v","@@")) { receive(nil,DyyinFansError(503,@"当前版本暂不支持主播关系查询。")); return; }
        BOOL configured=DyyinFansSet(params,@"secTargetUid",person[@"secUID"] ?: @"") &&
            DyyinFansSet(params,@"roomID",@([entry[@"roomID"] longLongValue])) &&
            DyyinFansSet(params,@"secAnchorID",entry[@"secUID"] ?: @"") &&
            DyyinFansSet(params,@"requestFromStr",@"") && DyyinFansSet(params,@"isPreload",@NO);
        if (!configured) { receive(nil,DyyinFansError(503,@"当前版本的主播关系参数不兼容。")); return; }
        void (^callback)(id,NSError *)=^(id value,NSError *error) { receive(value,error); };
        DyyinFansCall(self.native,@"fetchUserProfileWithParamsModel:completion:",@[params,callback]);
    } reply:^(id response,NSError *error) {
        if (response && !error) self.diagCard = DyyinFansDiagnosticKeyTree(response,@"card资料卡");
        reply(response,error);
    }];
}
- (DyyinFansResultV103 *)librarySnapshot:(BOOL)complete {
    DyyinFansResultV103 *source=self.libraryResult, *snapshot=[DyyinFansResultV103 new];
    snapshot.person=source.person; snapshot.level=source.level; snapshot.minimum=source.minimum; snapshot.maximum=source.maximum;
    snapshot.clubs=@[]; snapshot.date=NSDate.date; snapshot.source=@"抖音原生直播资料"; snapshot.libraryRows=[self.libraryRows copy];
    snapshot.libraryTotal=self.libraryRows.count; snapshot.libraryComplete=complete;
    NSUInteger confirmed=0;
    for (NSDictionary *row in snapshot.libraryRows) {
        if (![row[@"state"] isEqual:@"pending"]) snapshot.libraryCompleted++;
        if ([row[@"state"] isEqual:@"unknown"]) snapshot.libraryUnknown++;
        if ([row[@"state"] isEqual:@"confirmed"]) confirmed++;
    }
    NSMutableArray *diag=[NSMutableArray new];
    NSString *targetUID=DyyinFansString(source.person[@"uid"]), *accountUID=self.account ?: @"";
    NSString *targetTail=targetUID.length>=2 ? [targetUID substringFromIndex:targetUID.length-2] : targetUID;
    NSString *accountTail=accountUID.length>=2 ? [accountUID substringFromIndex:accountUID.length-2] : accountUID;
    [diag addObject:[NSString stringWithFormat:@"【字段诊断·身份对照】查询对象uid与登录账号uid%@（查询对象长度%lu末2位%@，登录账号长度%lu末2位%@），查询对象抖音号：%@",
        [targetUID isEqual:accountUID] ? @"相等" : @"不相等",
        (unsigned long)targetUID.length,targetTail,(unsigned long)accountUID.length,accountTail,
        [DyyinFansString(source.person[@"handle"]) length] ? source.person[@"handle"] : @"暂未提供"]];
    // 团名来源（查询时）：card=响应带团名 cache=条目/缓存补入 backfill=补查查到 无=待补查/未查到。
    NSMutableArray *clubLines=[NSMutableArray new];
    for (NSDictionary *row in snapshot.libraryRows) {
        if (![row[@"clubState"] isEqual:@"joined"]) continue;
        NSString *source=DyyinFansString(row[@"clubNameSource"]);
        if (!source.length) source=DyyinFansValidClubName(row[@"clubName"]) ? @"card" : @"无";
        [clubLines addObject:[NSString stringWithFormat:@"%@：来源 %@%@",DyyinFansPersonName(row[@"entry"]),source,
            DyyinFansValidClubName(row[@"clubName"]) ? [NSString stringWithFormat:@"（%@）",row[@"clubName"]] : @""]];
    }
    if (clubLines.count) [diag addObject:[@"【团名来源·查询时】\n" stringByAppendingString:[clubLines componentsJoinedByString:@"\n"]]];
    if (self.diagCardContext.length) [diag addObject:self.diagCardContext];
    if (self.diagList.length) [diag addObject:self.diagList];
    if (self.diagCard.length) [diag addObject:self.diagCard];
    if (self.diagProfile.length) [diag addObject:self.diagProfile];
    if (diag.count) snapshot.diagnostic=[diag componentsJoinedByString:@"\n\n"];
    snapshot.notice=self.libraryNotice.length ? self.libraryNotice :
        [NSString stringWithFormat:@"已查询 %lu/%lu 位主播，确认 %lu 位，暂未确认 %lu 位。未确认不代表未加入。",(unsigned long)snapshot.libraryCompleted,(unsigned long)snapshot.libraryTotal,(unsigned long)confirmed,(unsigned long)snapshot.libraryUnknown];
    return snapshot;
}
- (void)emitLibrary {
    if (self.partialResult && self.terminal) self.partialResult([self librarySnapshot:NO]);
}
- (BOOL)stopLibraryForFailure:(NSError *)error {
    NSInteger code=DyyinRadarLookupBlockingErrorCode(error);
    if (!code || [error.userInfo[@"DyyinFansCachedFailure"] boolValue]) return NO;
    if (!self.libraryResult || !self.terminal) return NO;
    if (code==-999) { [self finish:nil error:DyyinFansError(-999,@"查询已取消，可稍后重新查询。")]; return YES; }
    NSString *reason=code==429 ? @"查询频率受限，本次剩余主播暂未查询。" : @"登录状态失效，本次剩余主播暂未查询。";
    for (NSUInteger i=0;i<self.libraryRows.count;i++) if ([self.libraryRows[i][@"state"] isEqual:@"pending"]) self.libraryRows[i]=DyyinFansLibraryRow(self.libraryEntries[i],@"unknown",reason);
    NSUInteger generation=self.generation;
    [self emitLibrary]; if (self.terminal && self.generation==generation) [self finish:[self librarySnapshot:YES] error:nil]; return YES;
}
- (void)completeLibraryEntry:(NSDictionary *)row index:(NSUInteger)index {
    if (!self.terminal || index >= self.libraryRows.count) return;
    NSUInteger generation=self.generation;
    self.libraryRows[index]=row; [self emitLibrary];
    if (!self.terminal || self.generation!=generation) return;
    BOOL pending = NO;
    for (NSDictionary *candidate in self.libraryRows) if ([candidate[@"state"] isEqual:@"pending"]) { pending = YES; break; }
    if (!pending) { [self finish:[self librarySnapshot:YES] error:nil]; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
        if (self.terminal && self.generation==generation) [self queryLibraryIndex:0];
    });
}
- (void)queryLibraryIndex:(NSUInteger)index {
    if (!self.terminal) return;
    while (index<self.libraryRows.count && ![self.libraryRows[index][@"state"] isEqual:@"pending"]) index++;
    if (index>=self.libraryEntries.count) { [self finish:[self librarySnapshot:YES] error:nil]; return; }
    if (!DyyinAccountScopeMatches(self.account,self.accountGeneration) || !self.enabledCheck || !self.enabledCheck()) { [self finish:nil error:DyyinFansError(-999,@"账号或设置已变化，请重新查询。")]; return; }
    NSDictionary *entry=self.libraryEntries[index];
    NSUInteger generation=self.generation;
    if (self.progress) self.progress([NSString stringWithFormat:@"正在查询 %lu/%lu · %@",(unsigned long)(index+1),(unsigned long)self.libraryEntries.count,DyyinFansPersonName(entry)]);
    if (!self.terminal || self.generation!=generation) return;
    [self resolveLibrary:entry completion:^(NSDictionary *resolved,NSError *error) {
        if (!self.terminal) return;
        if ([self stopLibraryForFailure:error]) return;
        if (error || !resolved) { [self completeLibraryEntry:DyyinFansLibraryRow(entry,@"unknown",error.localizedDescription ?: @"未取得主播资料。") index:index]; return; }
        DyyinFansReply query=^(NSDictionary *anchor,NSError *profileError) {

            if (!anchor) { NSMutableDictionary *withoutRoom=[resolved mutableCopy]; withoutRoom[@"roomID"]=@"0"; anchor=withoutRoom; }
            [self readLibraryCard:self.libraryResult.person entry:anchor reply:^(id response,NSError *failure) {
                if ([self stopLibraryForFailure:failure]) return;
                NSDictionary *row;
                if (failure) row=DyyinFansLibraryRow(anchor,@"unknown",failure.localizedDescription);
                else {

                    BOOL authenticated=[DyyinFansString(self.libraryResult.person[@"uid"]) isEqual:self.account];
                    row=DyyinFansRelationRow(response,self.libraryResult.person,anchor,authenticated);
                    // 主播消费等级补查：仅对已确认加入/会员（会显示）且 entry 无 payLevel 的主播，
                    // 以主播为 target 查一次 payGrade，结果写 profile 缓存（24h 内复用，不重复查）。
                    if (!failure && (![anchor[@"payLevel"] isKindOfClass:NSNumber.class] || (![anchor[@"payDiamond"] isKindOfClass:NSNumber.class] && ![anchor[@"payDiamondMin"] isKindOfClass:NSNumber.class] && ![anchor[@"payDiamondMax"] isKindOfClass:NSNumber.class])) &&
                        ([row[@"clubState"] isEqual:@"joined"] || [row[@"memberState"] isEqual:@"member"]) &&
                        DyyinFansUID(anchor[@"uid"])) {
                        NSDictionary *pendingRow=row; NSDictionary *anchorEntry=anchor;
                        [self readNativeUser:anchorEntry anchor:nil reply:^(id user,NSError *levelError) {
                            if (![self stopLibraryForFailure:levelError]) {
                                DyyinFansResultV103 *anchorLevel=!levelError ? [DyyinFansResultV103 fromUser:user target:anchorEntry error:nil] : nil;
                                if (anchorLevel.level) {
                                    NSMutableDictionary *enriched=[anchorEntry mutableCopy];
                                    enriched[@"payLevel"]=anchorLevel.level;
                                    if (anchorLevel.diamond) enriched[@"payDiamond"]=anchorLevel.diamond;
                                    if (anchorLevel.minimum) enriched[@"payDiamondMin"]=anchorLevel.minimum;
                                    if (anchorLevel.maximum) enriched[@"payDiamondMax"]=anchorLevel.maximum;
                                    DyyinFansLibraryCacheProfile(entry,self.account,enriched,nil);
                                    NSMutableDictionary *updated=[pendingRow mutableCopy];
                                    updated[@"entry"]=DyyinFansLibraryEnrichedEntry(entry,self.account);
                                    [self completeLibraryEntry:[updated copy] index:index];
                                    return;
                                }
                            }
                            [self completeLibraryEntry:pendingRow index:index];
                        }];
                        return;
                    }
                    DyyinFansResultV103 *extra=[DyyinFansResultV103 fromProfileResponse:response target:self.libraryResult.person anchor:anchor error:nil];
                    if (extra.level && (!self.libraryResult.level || [self.libraryResult.level isEqual:extra.level])) {
                        [self merge:extra into:self.libraryResult]; DyyinFansCacheGrade(self.libraryResult);
                    }
                }
                [self completeLibraryEntry:row index:index];
            }];
        };
        // 不再逐位重拉主播资料（1.1-8 为拿 roomID 恢复重拉导致双请求变慢）；缓存资料直接查 card。
        query(resolved,nil);
    }];
}

// 名单优先：查自己时先分页拉官方粉丝团名单，一次核对全部主播，不依赖主播开播；
// 名单失败/不完整或查别人时回退逐个 card 查询（单请求，间隔 0.35 秒）。
- (void)startLibraryQuery {
    if (!self.terminal) return;
    NSUInteger pending = 0;
    for (NSDictionary *row in self.libraryRows) if ([row[@"state"] isEqual:@"pending"]) pending++;
    if (!pending) { [self finish:[self librarySnapshot:YES] error:nil]; return; }
    if (![DyyinFansString(self.libraryResult.person[@"uid"]) isEqual:self.account]) {
        self.libraryNotice = @"查询对象不是登录账号本人，已逐个查询主播关系。";
        [self emitLibrary];
        [self queryLibraryIndex:0];
        return;
    }
    self.libraryListOwner = [@"fans-library-list." stringByAppendingString:NSUUID.UUID.UUIDString];
    NSMutableDictionary *state = [@{@"parsed":[NSMutableDictionary dictionary],@"raw":[NSMutableDictionary dictionary],
        @"revoked":[NSMutableSet set],@"seenPages":[NSMutableSet set],@"pages":@0,@"unresolved":@NO} mutableCopy];
    [self fetchOfficialList:state offset:0];
}
- (void)fallbackOfficialList:(NSString *)notice {
    if (!self.terminal) return;
    if (self.libraryListOwner) [[DyyinRadarNetworkV103 shared] cancelOwner:self.libraryListOwner];
    self.libraryListOwner = nil;
    self.libraryNotice = notice;
    [self emitLibrary];
    if (self.terminal) [self queryLibraryIndex:0];
}
- (void)fetchOfficialList:(NSMutableDictionary *)state offset:(NSUInteger)offset {
    if (!self.terminal) return;
    NSUInteger generation = self.generation;
    NSString *owner = self.libraryListOwner;
    NSString *progress = offset ? [NSString stringWithFormat:@"正在读取官方粉丝团名单（第 %lu 页）…",(unsigned long)(offset / 50 + 1)] : @"正在读取官方粉丝团名单…";
    __weak typeof(self) weakSelf = self;
    [self stage:progress start:^(DyyinFansReply receive) {
        DyyinLiveRequestChecked(@"https://webcast.amemv.com/webcast/fansclub/user_auto_light_up_list/",@"GET",
            @{@"offset":@(offset),@"count":@50,@"tab_type":@"all"},owner,^BOOL{
                DyyinFansServiceV103 *self = weakSelf;
                return self && self.terminal && self.generation == generation &&
                    DyyinAccountScopeMatches(self.account,self.accountGeneration) && self.enabledCheck && self.enabledCheck();
            },receive);
    } reply:^(id body,NSError *error) {
        if (!self.terminal || self.generation != generation) return;
        if (!offset && body && !self.diagList) {
            NSDictionary *diagRoot = DyyinFCBusinessBody(body);
            id diagDataRaw = diagRoot[@"data"] ?: diagRoot[@"data_p"];
            NSDictionary *diagData = [diagDataRaw isKindOfClass:NSDictionary.class] ? diagDataRaw : diagRoot;
            id diagListRaw = diagData[@"user_auto_light_up_list"] ?: diagData[@"userAutoLightUpList"] ?: diagData[@"userAutoLightUpListArray"];
            NSMutableArray *sections = [NSMutableArray new];
            if ([diagListRaw isKindOfClass:NSArray.class] && [diagListRaw count]) {
                [sections addObject:DyyinFansDiagnosticKeyTree(diagListRaw[0],@"官方名单第1项")];
                if ([diagListRaw count] > 1) [sections addObject:DyyinFansDiagnosticKeyTree(diagListRaw[1],@"官方名单第2项")];
            } else {
                [sections addObject:DyyinFansDiagnosticKeyTree(body,@"官方名单响应(无列表)")];
            }
            self.diagList = [sections componentsJoinedByString:@"\n\n"];
        }
        NSDictionary *page = error ? nil : DyyinFCManagementPage(body);
        NSUInteger received = [page[@"received_count"] unsignedIntegerValue];
        if (!page || received > 50) { [self fallbackOfficialList:@"官方粉丝团名单读取失败或格式未知，已回退逐个查询主播关系。"]; return; }
        // 保留每项原始字典供会员/星守护/消费等级解析；结构校验复用签到功能的 DyyinFCManagementPage。
        NSDictionary *root = DyyinFCBusinessBody(body);
        id dataRaw = root[@"data"] ?: root[@"data_p"];
        NSDictionary *data = [dataRaw isKindOfClass:NSDictionary.class] ? dataRaw : root;
        id list = data[@"user_auto_light_up_list"] ?: data[@"userAutoLightUpList"] ?: data[@"userAutoLightUpListArray"];
        if (![list isKindOfClass:NSArray.class] || [list count] != received) {
            [self fallbackOfficialList:@"官方粉丝团名单结构不完整，已回退逐个查询主播关系。"]; return;
        }
        NSMutableDictionary *parsed = state[@"parsed"], *raw = state[@"raw"];
        NSMutableSet *revoked = state[@"revoked"], *seenPages = state[@"seenPages"];
        BOOL unresolved = [state[@"unresolved"] boolValue] || ![page[@"membership_complete"] boolValue];
        for (NSDictionary *entry in page[@"entries"]) {
            if (parsed[entry[@"uid"]] && ![parsed[entry[@"uid"]] isEqual:entry]) unresolved = YES;
            parsed[entry[@"uid"]] = entry;
            if ([revoked containsObject:entry[@"uid"]]) unresolved = YES;
        }
        for (NSString *uid in page[@"revoked"]) {
            [revoked addObject:uid];
            if (parsed[uid]) unresolved = YES;
        }
        for (id item in list) {
            if (![item isKindOfClass:NSDictionary.class]) { unresolved = YES; continue; }
            NSDictionary *anchor = [item[@"anchor_info"] isKindOfClass:NSDictionary.class] ? item[@"anchor_info"] :
                [item[@"anchorInfo"] isKindOfClass:NSDictionary.class] ? item[@"anchorInfo"] : nil;
            NSString *uid = DyyinFansString(anchor[@"id_str"] ?: anchor[@"idStr"]);
            if (!DyyinFansUID(uid)) { unresolved = YES; continue; }
            if (raw[uid] && ![raw[uid] isEqual:item]) unresolved = YES;
            raw[uid] = item;
        }
        state[@"unresolved"] = @(unresolved);
        state[@"pages"] = @([state[@"pages"] unsignedIntegerValue] + 1);
        BOOL more = [page[@"has_more"] boolValue];
        NSArray *ids = [[page[@"entries"] valueForKey:@"uid"] sortedArrayUsingSelector:@selector(compare:)];
        NSArray *negative = [page[@"revoked"] sortedArrayUsingSelector:@selector(compare:)];
        NSString *fingerprint = [NSString stringWithFormat:@"%@|%@",[ids componentsJoinedByString:@","],[negative componentsJoinedByString:@","]];
        if ((more && !received) || ((ids.count || negative.count) && [seenPages containsObject:fingerprint])) {
            [self fallbackOfficialList:@"官方粉丝团名单分页未前进，已回退逐个查询主播关系。"]; return;
        }
        if (ids.count || negative.count) [seenPages addObject:fingerprint];
        if (more) {
            if ([state[@"pages"] unsignedIntegerValue] >= 20) {
                [self fallbackOfficialList:@"官方粉丝团名单超过 1000 条读取上限，已回退逐个查询主播关系。"]; return;
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
                if (self.terminal && self.generation == generation) [self fetchOfficialList:state offset:offset + 50];
            });
            return;
        }
        if (unresolved) { [self fallbackOfficialList:@"官方粉丝团名单部分结构未知，已回退逐个查询主播关系。"]; return; }
        [self applyOfficialList:state];
    }];
}
- (void)applyOfficialList:(NSMutableDictionary *)state {
    NSDictionary *parsed = state[@"parsed"], *raw = state[@"raw"];
    // 主播库条目可能只有抖音号：用名单 anchor_info 里的抖音号字段辅助匹配（重名/冲突则不匹配）。
    NSMutableDictionary *handleMap = [NSMutableDictionary dictionary];
    NSMutableSet *ambiguous = [NSMutableSet set];
    for (NSString *uid in raw) {
        NSDictionary *item = raw[uid];
        NSDictionary *anchor = [item[@"anchor_info"] isKindOfClass:NSDictionary.class] ? item[@"anchor_info"] :
            [item[@"anchorInfo"] isKindOfClass:NSDictionary.class] ? item[@"anchorInfo"] : @{};
        for (NSString *key in @[@"unique_id",@"uniqueID",@"display_id",@"short_id",@"custom_id",@"uniqueIDForShow"]) {
            NSString *handle = [DyyinFansString(anchor[key]) lowercaseString];
            if (!handle.length || [handle isEqual:@"0"]) continue;
            if (handleMap[handle] && ![handleMap[handle] isEqual:uid]) [ambiguous addObject:handle];
            else handleMap[handle] = uid;
        }
    }
    for (NSString *handle in ambiguous) [handleMap removeObjectForKey:handle];
    NSUInteger checked = 0, remaining = 0, joined = 0, joinedWithPay = 0;
    for (NSUInteger i = 0; i < self.libraryRows.count; i++) {
        if (![self.libraryRows[i][@"state"] isEqual:@"pending"]) continue;
        NSDictionary *entry = self.libraryEntries[i];
        NSString *uid = DyyinFansUID(entry[@"uid"]) ? entry[@"uid"] : handleMap[[DyyinFansString(entry[@"handle"]) lowercaseString]];
        if (!DyyinFansUID(uid)) { remaining++; continue; }
        checked++;
        if (parsed[uid] && raw[uid]) {
            NSDictionary *row = DyyinFansOfficialListRow(raw[uid], parsed[uid], entry);
            self.libraryRows[i] = row;
            joined++;
            if ([row[@"entry"][@"payLevel"] isKindOfClass:NSNumber.class]) joinedWithPay++;
        } else {
            // 名单完整且不在名单：未加入粉丝团/专属会员/星守护，不再逐个 card 查询。
            NSMutableDictionary *enriched = [entry mutableCopy]; enriched[@"uid"] = uid;
            NSMutableDictionary *row = [DyyinFansLibraryRow([enriched copy],@"absent",@"") mutableCopy];
            row[@"clubState"] = @"not_joined"; row[@"memberState"] = @"not_member"; row[@"guardianState"] = @"not_guardian";
            row[@"source"] = @"官方粉丝团名单";
            self.libraryRows[i] = [row copy];
        }
    }
    NSMutableString *notice = [NSMutableString stringWithFormat:@"已用官方粉丝团名单核对 %lu 位主播（名单共 %lu 位，%lu 页请求）。",
        (unsigned long)checked,(unsigned long)[parsed count],(unsigned long)[state[@"pages"] unsignedIntegerValue]];
    if (remaining) [notice appendFormat:@"%lu 位主播标识未缓存，已逐个查询。",(unsigned long)remaining];
    if (joined && !joinedWithPay) [notice appendString:@"名单未返回主播消费等级，名字旁暂不显示。"];
    self.libraryNotice = [notice copy];
    if (self.libraryListOwner) [[DyyinRadarNetworkV103 shared] cancelOwner:self.libraryListOwner];
    self.libraryListOwner = nil;
    [self emitLibrary];
    if (!self.terminal) return;
    if (remaining) [self queryLibraryIndex:0];
    else [self finish:[self librarySnapshot:YES] error:nil];
}


// ---- 团名补查 ----
// card/官方名单响应通常不带真实团名（真机 6 行仅 1 行有），字段兜底不够，必须主动补查。
// 链路复用查主播粉丝团已实测的通道：原生 homepage（club_info.fans_name/name）
// → 原生 club_user_list（club_info + 成员行 club_name）→ live.douyin.com web homepage 回退。
- (void)cancelClubNameBackfill {
    self.clubBackfillGeneration++;
    self.clubBackfillQueue = nil; self.clubBackfillSeen = nil;
    self.clubBackfillRows = nil; self.clubBackfillLines = nil;
    self.clubBackfillAccount = nil;
    self.clubBackfillUpdate = nil; self.clubBackfillCompletion = nil;
    self.clubBackfillActive = 0; self.clubBackfillCycleStarted = 0;
    self.clubBackfillNextStart = 0; self.clubBackfillCycleCooling = NO;
    for (id task in self.clubBackfillTasks) DyyinLANativeCancel(task);
    [self.clubBackfillTasks removeAllObjects];
    for (DyyinFansWebClientV103 *client in self.clubBackfillWebClients) [client cancel];
    [self.clubBackfillWebClients removeAllObjects];
}
static NSString *DyyinFansClubFetchStatus(id body, NSError *error) {
    if (error) return [NSString stringWithFormat:@"err%ld",(long)error.code];
    NSNumber *status = DyyinFansInteger(DyyinFansFirst(body, @[@"status_code",@"statusCode",@"code"]));
    return status ? status.stringValue : (body ? @"ok" : @"空");
}
// 单个主播团名补查链路：homepage→club_user_list→web。并发安全：任务登记进集合，
// 取消时整组取消；completion 始终回调（调用方自行按 generation 判断是否采用）。
- (void)fetchClubNameForAnchorUID:(NSString *)uid completion:(void (^)(NSString *name, NSString *detail))completion {
    NSMutableArray *detail = [NSMutableArray new];
    __weak typeof(self) weakSelf = self;
    __block BOOL finished = NO;
    void (^finish)(NSString *) = ^(NSString *name) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (finished) return; finished = YES;
            if (completion) completion(name ?: @"", [detail componentsJoinedByString:@" "]);
        });
    };
    void (^webFallback)(void) = ^{
        // web 回退统一走签名通道 + 全局串行限速闸门，不再裸请求并行打 live.douyin.com 触发异地登录风控。
        DyyinFansServiceV103 *self = weakSelf;
        if (!self) { finish(@""); return; }
        if (!self.clubBackfillWebClients) self.clubBackfillWebClients = [NSMutableSet set];
        DyyinFansWebClientV103 *client = [DyyinFansWebClientV103 new];
        [self.clubBackfillWebClients addObject:client];
        [client getLivePath:@"/webcast/fansclub/homepage/" params:@{@"anchor_id":uid,@"source":@"1"} completion:^(id body, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf.clubBackfillWebClients removeObject:client];
                [detail addObject:[NSString stringWithFormat:@"web:%@",DyyinFansClubFetchStatus(body,error)]];
                finish(error ? @"" : DyyinFansClubNameFromClubResponse(body));
            });
        }];
    };
    void (^memberList)(void) = ^{
        DyyinFansServiceV103 *self = weakSelf;
        if (!self) { finish(@""); return; }
        id task = nil;
        BOOL sent = DyyinLANativeGet(@"/webcast/fansclub/club_user_list/",
            @{@"anchor_id":uid,@"type":@"1",@"source":@"1",@"offset":@0,@"count":@1}, 8,
            ^(id body, NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [detail addObject:[NSString stringWithFormat:@"club_user_list:%@",DyyinFansClubFetchStatus(body,error)]];
                    NSString *name = error ? @"" : DyyinFansClubNameFromClubResponse(body);
                    if (name.length) finish(name); else webFallback();
                });
            }, &task);
        if (task) {
            if (!self.clubBackfillTasks) self.clubBackfillTasks = [NSMutableSet set];
            [self.clubBackfillTasks addObject:task];
        }
        if (!sent) { [detail addObject:@"club_user_list:未发出"]; webFallback(); }
    };
    id task = nil;
    BOOL sent = DyyinLANativeGet(@"/webcast/fansclub/homepage/",
        @{@"anchor_id":uid,@"source":@"1"}, 8,
        ^(id body, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [detail addObject:[NSString stringWithFormat:@"homepage:%@",DyyinFansClubFetchStatus(body,error)]];
                NSString *name = error ? @"" : DyyinFansClubNameFromClubResponse(body);
                if (name.length) finish(name); else memberList();
            });
        }, &task);
    if (task) {
        if (!self.clubBackfillTasks) self.clubBackfillTasks = [NSMutableSet set];
        [self.clubBackfillTasks addObject:task];
    }
    if (!sent) { [detail addObject:@"homepage:未发出"]; memberList(); }
}
- (NSString *)clubBackfillDiagnostic {
    return self.clubBackfillLines.count ?
        [@"【团名补查】\n" stringByAppendingString:[self.clubBackfillLines componentsJoinedByString:@"\n"]] : @"";
}
- (void)clubBackfillEmit:(BOOL)done {
    if (done) { if (self.clubBackfillCompletion) self.clubBackfillCompletion([self.clubBackfillRows copy] ?: @[], [self clubBackfillDiagnostic]); }
    else if (self.clubBackfillUpdate) self.clubBackfillUpdate([self.clubBackfillRows copy] ?: @[], [self clubBackfillDiagnostic]);
}
// 队列泵：并发上限 3，任务启动错峰 0.25 秒；每轮启动满 50 位后冷却 2 秒再继续下一轮
// （超出不丢弃、自动排队下轮，与主查询同时进行不阻塞主流程）。
- (void)clubBackfillPump {
    NSUInteger generation = self.clubBackfillGeneration;
    if (!self.clubBackfillQueue.count) {
        if (!self.clubBackfillActive && !self.clubBackfillCycleCooling) [self clubBackfillEmit:YES];
        return;
    }
    if (![self.clubBackfillAccount isEqual:DyyinFansAccount()] || !DyyinBool(@"fans.enabled") ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        [self.clubBackfillLines addObject:@"补查已停止（账号/设置/后台变化）"];
        [self.clubBackfillQueue removeAllObjects];
        if (!self.clubBackfillActive) [self clubBackfillEmit:YES];
        return;
    }
    if (self.clubBackfillCycleStarted >= 50 && !self.clubBackfillCycleCooling) {
        self.clubBackfillCycleCooling = YES;
        [self.clubBackfillLines addObject:[NSString stringWithFormat:@"本轮补查已启动 50 位，剩余 %lu 位冷却后自动继续",(unsigned long)self.clubBackfillQueue.count]];
        [self clubBackfillEmit:NO];
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((self.resolveActive?0.5:2.0)*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
            DyyinFansServiceV103 *self = weakSelf;
            if (!self || self.clubBackfillGeneration != generation) return;
            self.clubBackfillCycleCooling = NO; self.clubBackfillCycleStarted = 0;
            [self clubBackfillPump];
        });
        return;
    }
    if (self.clubBackfillCycleCooling) return;
    __weak typeof(self) weakSelf = self;
    while (self.clubBackfillActive < 3 && self.clubBackfillQueue.count && self.clubBackfillCycleStarted < 50) {
        NSDictionary *job = self.clubBackfillQueue.firstObject;
        [self.clubBackfillQueue removeObjectAtIndex:0];
        self.clubBackfillActive++; self.clubBackfillCycleStarted++;
        NSTimeInterval now = NSDate.date.timeIntervalSince1970;
        NSTimeInterval startAt = MAX(now, self.clubBackfillNextStart);
        self.clubBackfillNextStart = startAt + 0.25; // 启动错峰，防风控
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((startAt - now)*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
            DyyinFansServiceV103 *self = weakSelf;
            if (!self || self.clubBackfillGeneration != generation) return;
            NSString *uid = job[@"uid"];
            NSDictionary *entry = job[@"entry"];
            NSString *anchorName = DyyinFansPersonName(entry);
            [self fetchClubNameForAnchorUID:uid completion:^(NSString *name, NSString *detail) {
                DyyinFansServiceV103 *self = weakSelf;
                if (!self || self.clubBackfillGeneration != generation) return;
                self.clubBackfillActive = self.clubBackfillActive ? self.clubBackfillActive - 1 : 0;
                if (name.length) {
                    DyyinFansCacheClubName(uid, name);
                    DyyinFansLibrarySetClubName(entry, self.clubBackfillAccount, name);
                    for (NSUInteger i = 0; i < self.clubBackfillRows.count; i++) {
                        NSDictionary *row = self.clubBackfillRows[i];
                        if (![DyyinFansString(row[@"entry"][@"uid"]) isEqual:uid]) continue;
                        if (DyyinFansValidClubName(row[@"clubName"])) continue;
                        NSMutableDictionary *filled = [row mutableCopy];
                        filled[@"clubName"] = name; filled[@"clubNameSource"] = @"backfill";
                        NSMutableDictionary *rowEntry = [([filled[@"entry"] isKindOfClass:NSDictionary.class] ? filled[@"entry"] : @{}) mutableCopy];
                        rowEntry[@"clubName"] = name; filled[@"entry"] = [rowEntry copy];
                        self.clubBackfillRows[i] = [filled copy];
                    }
                    [self.clubBackfillLines addObject:[NSString stringWithFormat:@"%@：来源 backfill（%@）%@",anchorName,name,detail.length ? [@" " stringByAppendingString:detail] : @""]];
                    [self clubBackfillEmit:NO];
                } else {
                    [self.clubBackfillLines addObject:[NSString stringWithFormat:@"%@：来源 无（补查未取到 %@）",anchorName,detail]];
                }
                [self clubBackfillPump];
            }];
        });
    }
}
// 入队式补查：可与主查询同时多次调用，新查到的缺团名行追加进队列（同主播去重），
// 不取消已在跑的任务；update/completion 以最新一次传入为准，诊断为累计明细。
- (void)backfillClubNamesForRows:(NSArray<NSDictionary *> *)rows account:(NSString *)account
                          update:(void (^)(NSArray<NSDictionary *> *, NSString *))update
                      completion:(void (^)(NSArray<NSDictionary *> *, NSString *))completion {
    if (!self.clubBackfillQueue) {
        self.clubBackfillQueue = [NSMutableArray new];
        self.clubBackfillSeen = [NSMutableSet set];
        self.clubBackfillRows = [NSMutableArray new];
        self.clubBackfillLines = [NSMutableArray new];
    }
    self.clubBackfillAccount = account;
    if (update) self.clubBackfillUpdate = update;
    if (completion) self.clubBackfillCompletion = completion;
    BOOL cacheFilled = NO;
    for (NSDictionary *rawRow in rows) {
        NSDictionary *row = [rawRow isKindOfClass:NSDictionary.class] ? rawRow : @{};
        // 累计行表按 entry.id 去重合并（新快照覆盖旧行，但保留已补到的团名）。
        NSString *rowID = DyyinFansString(row[@"entry"][@"id"]);
        NSUInteger existing = NSNotFound;
        if (rowID.length) for (NSUInteger i = 0; i < self.clubBackfillRows.count; i++)
            if ([DyyinFansString(self.clubBackfillRows[i][@"entry"][@"id"]) isEqual:rowID]) { existing = i; break; }
        if (existing != NSNotFound) {
            if (DyyinFansValidClubName(self.clubBackfillRows[existing][@"clubName"]) &&
                !DyyinFansValidClubName(row[@"clubName"])) continue;
            self.clubBackfillRows[existing] = row;
        } else [self.clubBackfillRows addObject:row];
        if (![row[@"clubState"] isEqual:@"joined"] || [row[@"clubLevel"] integerValue] <= 0) continue;
        if (DyyinFansValidClubName(row[@"clubName"])) continue;
        NSDictionary *entry = [row[@"entry"] isKindOfClass:NSDictionary.class] ? row[@"entry"] : @{};
        NSString *uid = DyyinFansString(entry[@"uid"]);
        if (!DyyinFansUID(uid) || [self.clubBackfillSeen containsObject:uid]) continue;
        NSString *cached = DyyinFansValidClubName(entry[@"clubName"]) ? entry[@"clubName"] : DyyinFansCachedClubName(uid);
        [self.clubBackfillSeen addObject:uid];
        if (cached.length) {
            for (NSUInteger i = 0; i < self.clubBackfillRows.count; i++) {
                NSDictionary *candidate = self.clubBackfillRows[i];
                if (![DyyinFansString(candidate[@"entry"][@"uid"]) isEqual:uid]) continue;
                if (DyyinFansValidClubName(candidate[@"clubName"])) continue;
                NSMutableDictionary *filled = [candidate mutableCopy];
                filled[@"clubName"] = cached; filled[@"clubNameSource"] = @"cache";
                self.clubBackfillRows[i] = [filled copy];
            }
            cacheFilled = YES; continue;
        }
        [self.clubBackfillQueue addObject:@{@"uid":uid,@"entry":entry}];
    }
    if (cacheFilled) [self clubBackfillEmit:NO];
    [self clubBackfillPump];
}

// 星守护探针（1.1-20）：只探1位主播（优先开播），顺序=刷新profile拿当前room→带房间card→
// homepage/me目标参数变体→守护榜单→homepage基础。单组≤3秒、间隔0.35秒、总≤20秒。
// 正证据应用规则不变：响应含目标uid或查自己才可信；ranklist目标在名单且带守护证据才判。
// 负证据不下结论，离线不可信规则不变。每组记录耗时与 is_sign_up_guard/guard_online_time 原始值。
- (void)probeRelationForResult:(DyyinFansResultV103 *)result progress:(void (^)(NSString *))progress
                    completion:(void (^)(NSString *, NSArray<NSDictionary *> *))completion {
    // 1.1-39 探针全链路主线程：progress/completion 统一切主线程，文本过滤非字符串。
    void (^rawProgress)(NSString *) = progress;
    void (^rawCompletion)(NSString *, NSArray<NSDictionary *> *) = completion;
    progress = ^(NSString *text){ if (!rawProgress) return; NSString *safe=[text isKindOfClass:NSString.class]?text:@""; if (NSThread.isMainThread) { @try{rawProgress(safe);} @catch(__unused NSException *e){} } else dispatch_async(dispatch_get_main_queue(), ^{ @try{rawProgress(safe);} @catch(__unused NSException *e){} }); };
    completion = ^(NSString *text, NSArray<NSDictionary *> *rows){ if (!rawCompletion) return; NSString *safe=[text isKindOfClass:NSString.class]?text:@""; NSArray *safeRows=[rows isKindOfClass:NSArray.class]?rows:@[]; if (NSThread.isMainThread) { @try{rawCompletion(safe,safeRows);} @catch(__unused NSException *e){} } else dispatch_async(dispatch_get_main_queue(), ^{ @try{rawCompletion(safe,safeRows);} @catch(__unused NSException *e){} }); };
    NSDictionary *target = [result.person isKindOfClass:NSDictionary.class] ? result.person : @{};
    NSString *targetUID = DyyinFansString(target[@"uid"]);
    DyyinLANativeCaptureSetTargetUID(targetUID); // 1.1-26 后续原生捕获标注目标uid是否出现
    DyyinLANativeCaptureInstall();
    NSString *account = DyyinFansAccount() ?: @"";
    BOOL authenticated = [targetUID isEqual:account];
    NSMutableArray<NSDictionary *> *rows = [result.libraryRows mutableCopy] ?: [NSMutableArray array];
    NSMutableArray *lines = [NSMutableArray arrayWithObject:@"【星守护/会员详情探针】刷新profile+房间card全量dump/homepage/me/ranklist/会员详情候选接口 串行试探（单组≤3秒，总≤45秒，只探1位主播，先刷新前5位候选优先选在播）"];
    // 探针对象（1.1-25）：已查到（joined/member）且守护未确认的前5位候选，
    // 逐个刷新profile找当前room_id，优先选在播主播；都未开播才选第一位。
    NSMutableArray<NSNumber *> *candidates = [NSMutableArray array];
    for (NSUInteger i = 0; i < rows.count && candidates.count < 5; i++) {
        NSDictionary *row = [rows[i] isKindOfClass:NSDictionary.class] ? rows[i] : @{};
        BOOL found = [row[@"clubState"] isEqual:@"joined"] || [row[@"memberState"] isEqual:@"member"] || [row[@"guardianState"] isEqual:@"guardian"];
        // 1.1-31 详情探针：守护未确认、或会员缺开通时间/类型、或星守护缺天数，都值得探。
        BOOL need = ![row[@"guardianState"] isEqual:@"guardian"] ||
            ([row[@"memberState"] isEqual:@"member"] && !row[@"memberStart"] && !row[@"memberTypeText"]) ||
            ([row[@"guardianState"] isEqual:@"guardian"] && !row[@"guardianTotalDays"] && !row[@"guardianStart"]);
        if (found && need && DyyinFansUID(row[@"entry"][@"uid"])) [candidates addObject:@(i)];
    }
    __block NSInteger anchorIndex = candidates.count ? candidates[0].integerValue : -1;
    if (anchorIndex < 0 || !DyyinFansUID(targetUID)) {
        [lines addObject:@"无可探针主播（未查到已加入/会员主播，或目标标识缺失）"];
        if (completion) completion([lines componentsJoinedByString:@"\n"], [rows copy]);
        return;
    }
    __block NSDictionary *entry = [rows[anchorIndex][@"entry"] isKindOfClass:NSDictionary.class] ? rows[anchorIndex][@"entry"] : @{};
    __block NSString *anchorUID = DyyinFansString(entry[@"uid"]), *anchorSec = DyyinFansString(entry[@"secUID"]);
    __block NSString *anchorName = DyyinFansPersonName(entry);
    __block NSString *freshRoom = DyyinFansUID(entry[@"roomID"]) ? entry[@"roomID"] : @"0";
    __block NSDictionary *freshEntry = entry;
    void (^startProbe)(void) = ^{
    NSMutableArray *plan = [NSMutableArray array]; // {kind,label,path,params,tree}
    [plan addObject:@{@"kind":@"profile",@"label":@"刷新主播profile",@"tree":@NO}];
    [plan addObject:@{@"kind":@"card",@"label":@"带房间card",@"tree":@YES}];
    NSDictionary *base = @{@"room_id":freshRoom,@"anchor_id":anchorUID,@"sec_anchor_id":anchorSec};
    NSMutableDictionary *withUser = [base mutableCopy];
    withUser[@"user_id"] = targetUID; withUser[@"sec_user_id"] = DyyinFansString(target[@"secUID"]);
    NSMutableDictionary *withTarget = [base mutableCopy];
    withTarget[@"target_uid"] = targetUID; withTarget[@"sec_target_uid"] = DyyinFansString(target[@"secUID"]);
    NSMutableDictionary *homeUser = [withUser mutableCopy]; homeUser[@"open"] = @1; homeUser[@"source"] = @1;
    NSMutableDictionary *homeTarget = [withTarget mutableCopy]; homeTarget[@"open"] = @1; homeTarget[@"source"] = @1;
    NSMutableDictionary *home = [base mutableCopy]; home[@"open"] = @1; home[@"source"] = @1;
    [plan addObject:@{@"kind":@"http",@"path":@"/webcast/fansclub/homepage/",@"label":@"homepage+user_id",@"params":homeUser,@"tree":@YES}];
    [plan addObject:@{@"kind":@"http",@"path":@"/webcast/fansclub/homepage/",@"label":@"homepage+target_uid",@"params":homeTarget,@"tree":@NO}];
    [plan addObject:@{@"kind":@"http",@"path":@"/webcast/fansclub/me/",@"label":@"fansclub-me+user_id",@"params":withUser,@"tree":@YES}];
    for (NSString *type in @[@"31",@"36",@"18",@"22",@"34"]) {
        [plan addObject:@{@"kind":@"rank",@"path":@"/webcast/ranklist/audience/",
            @"label":[NSString stringWithFormat:@"ranklist rank_type=%@",type],
            @"params":@{@"room_id":freshRoom,@"anchor_id":anchorUID,@"sec_anchor_id":anchorSec,
                @"rank_type":type,@"count":@"100",@"offset":@"0",@"req_from":@"2"},@"tree":@NO}];
    }
    // 1.1-29 星守护名单接口直探：原生捕获抓不到页签请求（疑protobuf/TTNetwork通道），
    // 候选名单接口逐个直探；名单含目标uid即正证据回写（含守护天数如有）。
    NSDictionary *guardParams = @{@"room_id":freshRoom,@"anchor_id":anchorUID,@"sec_anchor_id":anchorSec,
        @"count":@"50",@"offset":@"0"};
    for (NSArray *cand in @[@[@"guard-list",@"/webcast/fansclub/guard/list/"],
                            @[@"guard-list2",@"/webcast/fansclub/guard_list/"],
                            @[@"star-guard-list",@"/webcast/fansclub/star_guard/list/"],
                            @[@"guard-list3",@"/webcast/guard/list/"],
                            @[@"rank-guard",@"/webcast/ranklist/guard/"],
                            @[@"guard-rank",@"/webcast/fansclub/guard/ranklist/"]]) {
        [plan addObject:@{@"kind":@"http",@"route":cand[0],@"path":cand[1],
            @"label":[NSString stringWithFormat:@"守护名单 %@",cand[1]],
            @"params":guardParams,@"tree":@NO,@"guardList":@YES}];
    }
    for (NSInteger t = 44; t <= 60; t++) {
        [plan addObject:@{@"kind":@"rank",@"path":@"/webcast/ranklist/audience/",
            @"label":[NSString stringWithFormat:@"ranklist rank_type=%ld",(long)t],
            @"params":@{@"room_id":freshRoom,@"anchor_id":anchorUID,@"sec_anchor_id":anchorSec,
                @"rank_type":@(t).stringValue,@"count":@"50",@"offset":@"0",@"req_from":@"2"},@"tree":@NO}];
    }
    // 1.1-31 会员开通时间/类型+星守护天数候选接口直探（原生登录态，带target变体）。
    for (NSString *path in @[@"/webcast/privilege/subscribe/info/",@"/webcast/subscribe/info/",
                             @"/webcast/member/info/",@"/webcast/privilege/member/info/",
                             @"/webcast/fansclub/guard/info/"]) {
        [plan addObject:@{@"kind":@"http",@"path":path,
            @"label":[NSString stringWithFormat:@"会员详情 %@",path],
            @"params":withUser,@"tree":@NO,@"memberDetail":@YES}];
    }
    [plan addObject:@{@"kind":@"http",@"path":@"/webcast/fansclub/homepage/",@"label":@"homepage基础",@"params":home,@"tree":@NO}];
    NSUInteger generation = ++self.probeGeneration;
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 45;
    __weak typeof(self) weakSelf = self;
    __block BOOL finished = NO;
    __block void (^finish)(NSString *);
    __block void (^step)(NSUInteger);
    finish = ^(NSString *note) {
        DyyinFansServiceV103 *self = weakSelf;
        if (finished) return; finished = YES;
        if (note) [lines addObject:note];
        // 1.1-34 原生会员请求捕获汇总：打开专属会员页时App自己发的subscribe/member请求。
        @try {
            NSMutableArray *memberLines = [NSMutableArray array];
            for (NSDictionary *record in DyyinLANativeCapturedRequests()) {
                NSString *path = [record[@"path"] lowercaseString];
                BOOL memberRoute = [path containsString:@"subscribe"] || [path containsString:@"member"] ||
                    [path containsString:@"privilege"] || [path containsString:@"vip"] || [path containsString:@"noble"];
                if (!memberRoute && ![record[@"memberMarks"] length]) continue;
                [memberLines addObject:[NSString stringWithFormat:@"%@[%@] %@ 参数名[%@] status=%@%@",
                    [record[@"own"] boolValue] ? @"[插件]" : @"[原生]",record[@"source"] ?: @"",record[@"path"],
                    record[@"paramNames"] ?: @"",record[@"status"],
                    [record[@"memberMarks"] length] ? [NSString stringWithFormat:@" 会员字段:%@",record[@"memberMarks"]] : @""]];
            }
            [lines addObject:memberLines.count
                ? [NSString stringWithFormat:@"【原生会员请求捕获】%lu条\n%@",(unsigned long)memberLines.count,
                    [memberLines componentsJoinedByString:@"\n"]]
                : @"【原生会员请求捕获】暂无（先在直播间打开专属会员入口/会员页，再回来点复制字段诊断）"];
        } @catch (__unused NSException *ignored) {}
        if (self && self.probeGeneration == generation) { DyyinFansCall(self.probeTask, @"cancel", @[]); self.probeTask = nil; }
        @try {
            NSMutableArray *safe=[NSMutableArray array];
            for (id line in lines) if ([line isKindOfClass:NSString.class]) [safe addObject:line];
            if (completion) completion([safe componentsJoinedByString:@"\n"], [rows copy]);
        } @catch (__unused NSException *exception) {
            @try { if (completion) completion(@"探针诊断生成异常，以上为已完成部分", [rows copy]); } @catch (__unused NSException *ignored) {}
        }
        dispatch_async(dispatch_get_main_queue(), ^{ step = nil; }); // 延后断开自持有环，避免释放正在执行的block
    };
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-retain-cycles" // step 自持有防释放，finish 置 nil 断开
    step = ^(NSUInteger index) {
        if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ if (step) step(index); }); return; }
        DyyinFansServiceV103 *self = weakSelf;
        if (finished) return;
        if (!self || self.probeGeneration != generation) { finish(@"探针已取消（页面关闭或账号变化），以上为已完成部分"); return; }
        if (index >= plan.count) { finish(nil); return; }
        if (NSProcessInfo.processInfo.systemUptime >= deadline) {
            finish([NSString stringWithFormat:@"探针总时长超45秒，已完成%lu/%lu组，其余跳过",
                (unsigned long)index,(unsigned long)plan.count]); return;
        }
        NSDictionary *group = plan[index];
        NSString *kind = group[@"kind"];
        // 无房间时跳过带房间card与ranklist（无房间上下文跑了也无意义）。
        if (([kind isEqual:@"card"] || [kind isEqual:@"rank"] || [group[@"guardList"] boolValue]) && !DyyinFansUID(freshRoom)) {
            [lines addObject:[NSString stringWithFormat:@"%@ · %@ 跳过（主播未开播/无当前room_id）",anchorName,group[@"label"]]];
            if (step) step(index + 1);
            return;
        }
        if (progress) progress([NSString stringWithFormat:@"探针运行中 %lu/%lu · %@",
            (unsigned long)(index + 1),(unsigned long)plan.count,anchorName]);
        NSTimeInterval started = NSProcessInfo.processInfo.systemUptime;
        [lines addObject:[NSString stringWithFormat:@"%@ · %@ 开始",anchorName,group[@"label"]]];
        __block BOOL settled = NO;
        __block void (^settle)(id, NSError *) = ^(id response, NSError *error) {
            if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ settle(response,error); }); return; }
            if (settled || finished) return; settled = YES;
            @try {
            DyyinFansServiceV103 *inner = weakSelf;
            if (!inner || inner.probeGeneration != generation) { finish(@"探针已取消（页面关闭或账号变化），以上为已完成部分"); return; }
            NSInteger elapsed = (NSInteger)llround((NSProcessInfo.processInfo.systemUptime - started) * 1000);
            if ([kind isEqual:@"profile"]) {
                NSDictionary *person = !error ? DyyinFansPerson(DyyinFansRead(response,@"user") ?: DyyinFansRead(response,@"data") ?: response) : nil;
                if (person && DyyinFansSamePerson(entry,person)) {
                    NSMutableDictionary *merged = [entry mutableCopy];
                    for (NSString *key in person) if (DyyinFansString(person[key]).length) merged[key] = person[key];
                    freshEntry = [merged copy];
                    freshRoom = DyyinFansUID(person[@"roomID"]) ? person[@"roomID"] : @"0";
                    // 后续组参数同步当前room_id。
                    for (NSUInteger i = index + 1; i < plan.count; i++) {
                        NSMutableDictionary *next = [plan[i] mutableCopy];
                        if ([next[@"params"] isKindOfClass:NSDictionary.class]) {
                            NSMutableDictionary *params = [next[@"params"] mutableCopy];
                            params[@"room_id"] = freshRoom; next[@"params"] = params; plan[i] = next;
                        }
                    }
                }
                NSString *tail = freshRoom.length >= 2 ? [freshRoom substringFromIndex:freshRoom.length - 2] : freshRoom;
                [lines addObject:[NSString stringWithFormat:@"%@ · 刷新主播profile %@ 耗时%ldms 当前room_id=%@（%@）",
                    anchorName, error ? [NSString stringWithFormat:@"err%ld%@",(long)error.code,error.code==408?@"(超时3秒)":@""] : @"ok",
                    (long)elapsed, DyyinFansUID(freshRoom) ? [NSString stringWithFormat:@"有·末2位%@",tail] : @"无",
                    DyyinFansUID(freshRoom) ? @"主播开播中" : @"主播未开播或profile未返回房间"]];
            } else if ([kind isEqual:@"card"]) {
                NSDictionary *row = !error ? DyyinFansRelationRow(response,target,freshEntry,authenticated) : nil;
                NSDictionary *evidence = error ? @{} : DyyinFansProbeEvidence(response,targetUID);
                [lines addObject:[NSString stringWithFormat:@"%@ · 带房间card %@ 耗时%ldms guardianState=%@%@%@",
                    anchorName, error ? [NSString stringWithFormat:@"err%ld",(long)error.code] : @"ok",(long)elapsed,
                    row[@"guardianState"] ?: @"无",
                    evidence[@"guardianFlag"] ? @" 守护正证据" : @"",
                    row[@"guardianExpire"] ? [NSString stringWithFormat:@" 到期%@",row[@"guardianExpire"]] : @""]];
                if (!error) {
                    // 1.1-31 详情回写：会员等级/开通/到期/类型、星守护天数/开通（card为定向查询可信）。
                    NSMutableDictionary *updated = (anchorIndex>=0 && anchorIndex<(NSInteger)rows.count && [rows[anchorIndex] isKindOfClass:NSDictionary.class]) ? [rows[anchorIndex] mutableCopy] : [NSMutableDictionary dictionary];
                    BOOL detailChanged = NO;
                    if ([row[@"guardianState"] isEqual:@"guardian"]) {
                        updated[@"guardianState"] = @"guardian"; detailChanged = YES;
                        for (NSString *key in @[@"guardianLevel",@"guardianDays",@"guardianExpire",@"guardianStart",@"guardianTotalDays"])
                            if (row[key]) updated[key] = row[key];
                        [updated removeObjectForKey:@"guardianOffline"];
                    }
                    if ([row[@"memberState"] isEqual:@"member"]) {
                        updated[@"memberState"] = @"member"; detailChanged = YES;
                        for (NSString *key in @[@"memberLevel",@"memberStart",@"memberExpire",@"memberBuyType",@"memberTypeText",@"memberAnnual",@"memberBadgeURI",@"memberBadgeURL"])
                            if (row[key]) updated[key] = row[key];
                    }
                    if (detailChanged) {
                        updated[@"source"] = @"详情探针·房间card";
                        if (anchorIndex>=0 && anchorIndex<(NSInteger)rows.count) rows[anchorIndex] = [updated copy];
                        [lines addObject:[NSString stringWithFormat:@"%@ 已应用正证据：guardian=%@ member=%@（房间card）",
                            anchorName, updated[@"guardianState"] ?: @"无", updated[@"memberState"] ?: @"无"]];
                    }
                    NSMutableArray *detail = [NSMutableArray array];
                    for (NSString *key in @[@"memberLevel",@"memberStart",@"memberExpire",@"memberBuyType",@"memberTypeText",@"memberAnnual",@"memberBadgeURI",
                                            @"guardianLevel",@"guardianDays",@"guardianTotalDays",@"guardianStart",@"guardianExpire"])
                        if (row[key]) [detail addObject:[NSString stringWithFormat:@"%@=%@",key,row[key]]];
                    [lines addObject:[NSString stringWithFormat:@"【会员/守护详情·card】%@",
                        detail.count ? [detail componentsJoinedByString:@" "] : @"无详情字段（全0/未返回）"]];
                    [lines addObject:[NSString stringWithFormat:@"【消费】payLevel=%@ payDiamond=%@ payDiamondMin=%@ payDiamondMax=%@（无数据不显示金额）",
                        row[@"entry"][@"payLevel"] ?: @"无", row[@"entry"][@"payDiamond"] ?: @"无", row[@"entry"][@"payDiamondMin"] ?: @"无", row[@"entry"][@"payDiamondMax"] ?: @"无"]];
                    [lines addObject:[NSString stringWithFormat:@"【会员徽章】uri尾段=%@ 年会判定=%@",
                        row[@"memberBadgeURI"] ?: @"(无会员徽章)",
                        [row[@"memberAnnual"] boolValue] ? @"年会" : @"未标年会（普通徽章不标月会）"]];
                }
                if (!error) {
                    NSString *tree = DyyinFansDiagnosticKeyTree(response,
                        [NSString stringWithFormat:@"探针·%@·带房间card",anchorName]);
                    if (tree.length) [lines addObject:tree];
                    // 1.1-26 徽章图诊断：badgeImageListArray/V2 各图 uri 尾段+content，可能含星守护徽章。
                    id userData = DyyinFansRead(response,@"userData") ?: DyyinFansRead(DyyinFansRead(response,@"data"),@"userData");
                    for (NSString *listKey in @[@"badgeImageListArray",@"badgeImageListV2Array"]) {
                        id list = DyyinFansRead(userData,listKey);
                        if (![list isKindOfClass:NSArray.class]) continue;
                        for (NSUInteger bi=0; bi<[list count] && bi<8; bi++) {
                            id badge=list[bi];
                            NSString *uri=DyyinFansString(DyyinFansRead(badge,@"uri"));
                            NSString *tail=uri.length>70 ? [uri substringFromIndex:uri.length-70] : uri;
                            id content=DyyinFansRead(badge,@"content");
                            NSMutableArray *cparts=[NSMutableArray array];
                            for (NSString *ck in @[@"alternativeText",@"alternative_text",@"name",@"level",@"fontColor"])
                                { NSString *cv=DyyinFansString(DyyinFansRead(content,ck)); if (cv.length) [cparts addObject:[NSString stringWithFormat:@"%@=%@",ck,cv]]; }
                            [lines addObject:[NSString stringWithFormat:@"徽章图 %@[%lu] uri尾段=%@ content:%@",
                                listKey,(unsigned long)bi,tail.length?tail:@"(空)",
                                cparts.count?[cparts componentsJoinedByString:@" "]:@"无"]];
                            // 1.1-31 badge content 全字段（找守护天数/会员时间藏匿处）。
                            NSString *ctree = content ? DyyinFansDiagnosticKeyTree(content,
                                [NSString stringWithFormat:@"徽章content %@[%lu]",listKey,(unsigned long)bi]) : nil;
                            if (ctree.length) [lines addObject:ctree];
                        }
                    }
                    // 1.1-31 card全量dump补充：subscribe/memberEntranceInfo/honorWallV2/contributor/activityBadges。
                    id profile = DyyinFansRead(response,@"userProfile") ?: DyyinFansRead(DyyinFansRead(response,@"data"),@"userProfile");
                    NSArray *dumpTargets = @[
                        @[@"subscribe", DyyinFansRead(userData,@"subscribe") ?: NSNull.null],
                        @[@"memberEntranceInfo", DyyinFansRead(userData,@"memberEntranceInfo") ?: NSNull.null],
                        @[@"subscribeInfo", DyyinFansRead(profile,@"subscribeInfo") ?: NSNull.null],
                        @[@"honorWallV2", DyyinFansRead(profile,@"honorWallV2") ?: NSNull.null],
                        @[@"contributor", DyyinFansRead(profile,@"contributor") ?: NSNull.null],
                        @[@"activityBadges", DyyinFansRead(profile,@"activityBadges") ?: NSNull.null],
                        // 1.1-34 年会/月会探针：未展开容器全量dump（值脱敏见诊断walk）。
                        @[@"publicAreaBadgeInfo", DyyinFansRead(userData,@"publicAreaBadgeInfo") ?: DyyinFansRead(profile,@"publicAreaBadgeInfo") ?: NSNull.null],
                        @[@"userVipInfo", DyyinFansRead(userData,@"userVipInfo") ?: DyyinFansRead(profile,@"userVipInfo") ?: NSNull.null],
                        @[@"nobleInfo", DyyinFansRead(userData,@"nobleInfo") ?: DyyinFansRead(profile,@"nobleInfo") ?: NSNull.null],
                        @[@"extraInfo", DyyinFansRead(userData,@"extraInfo") ?: DyyinFansRead(profile,@"extraInfo") ?: NSNull.null],
                        @[@"honorWallElementArray", DyyinFansRead(DyyinFansRead(profile,@"honorWallV2"),@"honorWallElementArray") ?: NSNull.null]];
                    for (NSArray *pair in dumpTargets) {
                        if (pair[1] == NSNull.null) { [lines addObject:[NSString stringWithFormat:@"【card全量·%@】无",pair[0]]]; continue; }
                        NSString *dtree = DyyinFansDiagnosticKeyTree(pair[1],
                            [NSString stringWithFormat:@"card全量·%@",pair[0]]);
                        if (dtree.length) [lines addObject:dtree];
                    }
                }
            } else {
                NSNumber *status = DyyinFansInteger(DyyinFansFirst(response, @[@"status_code",@"statusCode"]));
                NSDictionary *evidence = error ? @{} : DyyinFansProbeEvidence(response, targetUID);
                BOOL targetFound = [evidence[@"targetFound"] boolValue];
                BOOL trusted = authenticated || targetFound;
                NSMutableArray *marks = [NSMutableArray array];
                if ([evidence[@"guardianFlag"] boolValue]) [marks addObject:@"守护正证据"];
                if ([evidence[@"memberFlag"] boolValue]) [marks addObject:@"会员正证据"];
                for (NSString *key in @[@"memberLevel",@"memberStart",@"memberExpire",@"memberBuyType",@"memberTypeText",
                                        @"guardianLevel",@"guardianDays",@"guardianTotalDays",@"guardianStart",@"guardianExpire"])
                    if (evidence[key]) [marks addObject:[NSString stringWithFormat:@"%@=%@",key,evidence[key]]];
                if (evidence[@"signUpGuard"]) [marks addObject:[NSString stringWithFormat:@"is_sign_up_guard=%@",evidence[@"signUpGuard"]]];
                if (evidence[@"guardOnlineTime"]) [marks addObject:[NSString stringWithFormat:@"guard_online_time=%@",evidence[@"guardOnlineTime"]]];
                if (evidence[@"ranksCount"]) [marks addObject:[NSString stringWithFormat:@"名单%@行%@",evidence[@"ranksCount"],
                    [evidence[@"targetInRanks"] boolValue] ? @"·含目标" : @""]];
                [lines addObject:[NSString stringWithFormat:@"%@ · %@ status=%@ 耗时%ldms 目标uid%@ %@",
                    anchorName, group[@"label"],
                    error ? [NSString stringWithFormat:@"err%ld",(long)error.code] : (status ? status.stringValue : @"无"),
                    (long)elapsed, targetFound ? @"出现" : @"未出现",
                    marks.count ? [marks componentsJoinedByString:@" "] : @"无正证据"]];
                if (!error && ([group[@"tree"] boolValue] || [evidence[@"guardianFlag"] boolValue] ||
                               ([group[@"memberDetail"] boolValue] && status && status.integerValue == 0))) {
                    NSString *tree = DyyinFansDiagnosticKeyTree(response,
                        [NSString stringWithFormat:@"探针·%@·%@",anchorName,group[@"label"]]);
                    if (tree.length) [lines addObject:tree];
                }
                NSMutableDictionary *row = (anchorIndex>=0 && anchorIndex<(NSInteger)rows.count && [rows[anchorIndex] isKindOfClass:NSDictionary.class]) ? [rows[anchorIndex] mutableCopy] : [NSMutableDictionary dictionary];
                BOOL changed = NO;
                if (trusted && [evidence[@"guardianFlag"] boolValue] && ![row[@"guardianState"] isEqual:@"guardian"]) {
                    row[@"guardianState"] = @"guardian"; changed = YES;
                    if (evidence[@"guardianLevel"]) row[@"guardianLevel"] = evidence[@"guardianLevel"];
                    if (evidence[@"guardianDays"]) row[@"guardianDays"] = evidence[@"guardianDays"];
                    if ([evidence[@"guardianExpire"] doubleValue] > 0) row[@"guardianExpire"] = evidence[@"guardianExpire"];
                }
                if ([evidence[@"targetInRanks"] boolValue] && [evidence[@"guardLabel"] boolValue] &&
                    ![row[@"guardianState"] isEqual:@"guardian"]) {
                    row[@"guardianState"] = @"guardian"; changed = YES;
                }
                // 1.1-29 守护名单候选接口：名单含目标uid即正证据（含天数如有）。
                if ([group[@"guardList"] boolValue] && [evidence[@"targetInRanks"] boolValue] &&
                    ![row[@"guardianState"] isEqual:@"guardian"]) {
                    row[@"guardianState"] = @"guardian"; changed = YES;
                    if (evidence[@"guardianDays"]) row[@"guardianDays"] = evidence[@"guardianDays"];
                    if (evidence[@"guardianLevel"]) row[@"guardianLevel"] = evidence[@"guardianLevel"];
                    if ([evidence[@"guardianExpire"] doubleValue] > 0) row[@"guardianExpire"] = evidence[@"guardianExpire"];
                }
                // 1.1-31 详情回写（可信才写）：会员时间/类型、星守护天数/开通，已确认行也补详情。
                if (trusted) {
                    if ([evidence[@"memberFlag"] boolValue] || evidence[@"memberStart"] || evidence[@"memberTypeText"]) {
                        if (![row[@"memberState"] isEqual:@"member"]) { row[@"memberState"] = @"member"; changed = YES; }
                        for (NSString *key in @[@"memberLevel",@"memberStart",@"memberExpire",@"memberBuyType",@"memberTypeText"])
                            if (evidence[key] && ![row[key] isEqual:evidence[key]]) { row[key] = evidence[key]; changed = YES; }
                    }
                    if ([row[@"guardianState"] isEqual:@"guardian"] || [evidence[@"guardianFlag"] boolValue]) {
                        for (NSString *key in @[@"guardianDays",@"guardianTotalDays",@"guardianStart",@"guardianExpire",@"guardianLevel"])
                            if (evidence[key] && ![row[key] isEqual:evidence[key]]) { row[key] = evidence[key]; changed = YES; }
                    }
                }
                if (changed) {
                    row[@"source"] = @"详情探针";
                    if (anchorIndex>=0 && anchorIndex<(NSInteger)rows.count) rows[anchorIndex] = [row copy];
                    [lines addObject:[NSString stringWithFormat:@"%@ 已应用正证据：guardian=%@ member=%@",
                        anchorName, row[@"guardianState"] ?: @"无", row[@"memberState"] ?: @"无"]];
                }
            }
            } @catch (NSException *exception) {
                [lines addObject:[NSString stringWithFormat:@"%@ · %@ 异常已拦截：%@（继续下一组）",
                    anchorName, group[@"label"], exception.name ?: @"unknown"]];
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
                if (step) step(index + 1);
            });
        };
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
            if (settled || finished) return;
            DyyinFansServiceV103 *inner = weakSelf;
            if (inner && inner.probeGeneration == generation) { DyyinFansCall(inner.probeTask, @"cancel", @[]); inner.probeTask = nil; }
            settle(nil, DyyinFansError(408, @"探针单组超时3秒"));
        });
        if ([kind isEqual:@"card"]) {
            // 直接走原生card（不经stage，探针在查询结束后运行）：target+anchor+当前room_id。
            id native = [NSClassFromString(@"HTSLiveUserAPI") new];
            id params = DyyinFansCall([NSClassFromString(@"IESLiveProfileParamsModel") alloc],
                @"initWithTargetUid:anchorID:",@[targetUID,anchorUID]);
            BOOL configured = params && DyyinFansHas(native,@"fetchUserProfileWithParamsModel:completion:","v","@@") &&
                DyyinFansSet(params,@"secTargetUid",DyyinFansString(target[@"secUID"])) &&
                DyyinFansSet(params,@"roomID",@([freshRoom longLongValue])) &&
                DyyinFansSet(params,@"secAnchorID",anchorSec) &&
                DyyinFansSet(params,@"requestFromStr",@"") && DyyinFansSet(params,@"isPreload",@NO);
            if (!configured) { settle(nil, DyyinFansError(503, @"card参数不兼容")); return; }
            self.probeTask = native;
            void (^callback)(id,NSError *) = ^(id value,NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{ settle(value,error); });
            };
            @try { DyyinFansCall(native,@"fetchUserProfileWithParamsModel:completion:",@[params,callback]); }
            @catch (__unused NSException *exception) { settle(nil, DyyinFansError(503, @"card请求异常")); }
            return;
        }
        if ([kind isEqual:@"profile"]) {
            // profile 刷新走原生通道（实测351ms返回）；其余探针组同走原生登录态，见下。
            NSString *url = [DyyinFansAPIOrigin() stringByAppendingString:DyyinFansPrivate(DyyinFansNativeProfilePath)];
            NSMutableDictionary *profileParams = [NSMutableDictionary dictionary];
            if (DyyinFansUID(anchorUID)) profileParams[@"user_id"] = anchorUID;
            if (DyyinFansSecUID(anchorSec)) profileParams[@"sec_user_id"] = anchorSec;
            Class network = NSClassFromString(@"AWENetworkService");
            if (!DyyinFansHas(network, @"getWithURLString:params:timeout:completion:", "@", "@@d@")) {
                settle(nil, DyyinFansError(503, @"当前抖音版本不支持探针请求")); return;
            }
            void (^callback)(id, NSError *) = ^(id value, NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{ settle(value,error); });
            };
            @try {
                self.probeTask = DyyinFansCall(network, @"getWithURLString:params:timeout:completion:",
                    @[url, profileParams, @3.0, callback]);
            } @catch (__unused NSException *exception) {
                settle(nil, DyyinFansError(503, @"探针请求异常"));
            }
            return;
        }
        // 探针原生登录态（1.1-23）：走 AWENetworkService 带 App 登录态。直连网页只有访客 Cookie，
        // homepage/me 全部 20003 未登录；单组3秒 settle 硬超时负责取消底层任务，不回落网页。
        NSString *route = group[@"route"] ?: ([kind isEqual:@"rank"] ? @"audience" :
            ([group[@"path"] isEqual:@"/webcast/fansclub/me/"] ? @"club-me" : @"club"));
        DyyinLAClientV103 *client = [DyyinLAClientV103 new];
        client.probeMode = YES; client.probeRawResponse = YES;
        self.probeTask = client;
        [client get:route params:group[@"params"] completion:^(NSDictionary *value, NSError *error) {
            settle(value, error);
        }];
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(45*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
        finish(@"探针总时长超45秒，以上为已完成部分");
    });
#pragma clang diagnostic pop
    step(0); // step 经 __block 强引用自持有（finish 时置 nil 断开），否则方法返回后被释放、链条断在第一步
    };
    // 选主播阶段（1.1-25）：逐个刷新候选profile，优先在播；诊断记录每位刷新结果。
    NSUInteger pickGeneration = ++self.probeGeneration;
    __weak typeof(self) pickWeakSelf = self;
    __block void (^pick)(NSUInteger);
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-retain-cycles" // pick 自持有，选定后置 nil 断开
    pick = ^(NSUInteger ci) {
        if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ if (pick) pick(ci); }); return; }
        DyyinFansServiceV103 *self = pickWeakSelf;
        if (!self || self.probeGeneration != pickGeneration) {
            [lines addObject:@"探针已取消（页面关闭或账号变化）"];
            if (completion) completion([lines componentsJoinedByString:@"\n"], [rows copy]);
            pick = nil; return;
        }
        if (ci >= candidates.count) {
            [lines addObject:[NSString stringWithFormat:@"选主播：候选均未开播，选第一位 %@",anchorName]];
            pick = nil; startProbe(); return;
        }
        NSInteger idx = candidates[ci].integerValue;
        NSDictionary *candEntry = rows[idx][@"entry"];
        NSString *candName = DyyinFansPersonName(candEntry);
        if (progress) progress([NSString stringWithFormat:@"探针选主播 %lu/%lu · %@",
            (unsigned long)(ci + 1),(unsigned long)candidates.count,candName]);
        NSString *url = [DyyinFansAPIOrigin() stringByAppendingString:DyyinFansPrivate(DyyinFansNativeProfilePath)];
        NSMutableDictionary *params = [NSMutableDictionary dictionary];
        if (DyyinFansUID(candEntry[@"uid"])) params[@"user_id"] = candEntry[@"uid"];
        if (DyyinFansSecUID(DyyinFansString(candEntry[@"secUID"]))) params[@"sec_user_id"] = candEntry[@"secUID"];
        Class network = NSClassFromString(@"AWENetworkService");
        __block BOOL settled = NO;
        __block void (^settle)(id, NSError *) = ^(id response, NSError *error) {
            if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ settle(response,error); }); return; }
            if (settled) return; settled = YES;
            @try {
            DyyinFansServiceV103 *inner = pickWeakSelf;
            if (!inner || inner.probeGeneration != pickGeneration) {
                [lines addObject:@"探针已取消（页面关闭或账号变化）"];
                if (completion) completion([lines componentsJoinedByString:@"\n"], [rows copy]);
                pick = nil; return;
            }
            NSDictionary *person = !error ? DyyinFansPerson(DyyinFansRead(response,@"user") ?: DyyinFansRead(response,@"data") ?: response) : nil;
            NSString *room = (person && DyyinFansSamePerson(candEntry,person) && DyyinFansUID(person[@"roomID"])) ? person[@"roomID"] : nil;
            [lines addObject:[NSString stringWithFormat:@"选主播刷新：%@ room=%@%@",
                candName, room ? [NSString stringWithFormat:@"有·末2位%@",room.length >= 2 ? [room substringFromIndex:room.length - 2] : room] : @"无",
                error ? [NSString stringWithFormat:@" err%ld",(long)error.code] : @""]];
            if (room) {
                anchorIndex = idx; entry = candEntry;
                anchorUID = entry[@"uid"]; anchorSec = DyyinFansString(entry[@"secUID"]);
                anchorName = candName; freshRoom = room; freshEntry = entry;
                [lines addObject:[NSString stringWithFormat:@"选主播：%@ 开播中，带房间探针",anchorName]];
                pick = nil; startProbe(); return;
            }
            if (pick) pick(ci + 1);
            } @catch (NSException *exception) {
                [lines addObject:[NSString stringWithFormat:@"选主播刷新异常已拦截：%@",exception.name ?: @"unknown"]];
                if (pick) pick(ci + 1);
            }
        };
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
            if (settled) return;
            DyyinFansServiceV103 *inner = pickWeakSelf;
            if (inner && inner.probeGeneration == pickGeneration) { DyyinFansCall(inner.probeTask, @"cancel", @[]); inner.probeTask = nil; }
            settle(nil, DyyinFansError(408, @"选主播刷新超时3秒"));
        });
        if (!DyyinFansHas(network, @"getWithURLString:params:timeout:completion:", "@", "@@d@")) {
            settle(nil, DyyinFansError(503, @"当前抖音版本不支持探针请求")); return;
        }
        void (^callback)(id, NSError *) = ^(id value, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{ settle(value,error); });
        };
        @try {
            self.probeTask = DyyinFansCall(network, @"getWithURLString:params:timeout:completion:",
                @[url, params, @3.0, callback]);
        } @catch (__unused NSException *exception) {
            settle(nil, DyyinFansError(503, @"探针请求异常"));
        }
    };
#pragma clang diagnostic pop
    pick(0);
}

- (void)queryLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries completion:(void (^)(DyyinFansResultV103 *, NSError *))completion {
    [self resumeLibraryForTarget:target entries:entries result:nil completion:completion];
}
- (void)resumeLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries result:(DyyinFansResultV103 *)previous completion:(void (^)(DyyinFansResultV103 *, NSError *))completion {
    if (![self prepare:^(id value,NSError *error) { if (completion) completion(value,error); }]) return;
    NSError *error; NSArray *normalized=DyyinFansLibraryNormalize(entries ?: DyyinFansLibraryEntries(self.account),&error);
    if (!normalized) { [self finish:nil error:error]; return; }
    NSMutableArray *enabled=[NSMutableArray array];
    for (NSDictionary *entry in normalized) if ([entry[@"enabled"] boolValue]) [enabled addObject:entry];
    self.libraryEntries=[enabled copy]; self.libraryRows=[NSMutableArray array];
    NSMutableDictionary *completed=[NSMutableDictionary new];
    if (previous && DyyinFansSamePerson(target,previous.person))
        for (NSDictionary *row in previous.libraryRows) if (![row[@"state"] isEqual:@"pending"] && ![row[@"memberState"] isEqual:@"unknown"] && [row[@"entry"][@"id"] length]) completed[row[@"entry"][@"id"]]=row; // 续查丢弃旧版会员待确认行，强制重查
    for (NSDictionary *entry in enabled) [self.libraryRows addObject:completed[entry[@"id"]] ?: DyyinFansLibraryRow(entry,@"pending",@"")];
    self.libraryResult=[DyyinFansResultV103 new]; self.libraryResult.person=target; self.libraryResult.clubs=@[];
    NSDictionary *cached=DyyinFansCachedGrade(target);
    BOOL samePrevious=DyyinFansSamePerson(target,previous.person);
    self.libraryResult.level=cached[@"level"] ?: (samePrevious ? previous.level : nil);
    self.libraryResult.minimum=cached[@"minimum"]; self.libraryResult.maximum=cached[@"maximum"];
    if (!self.libraryResult.minimum && !self.libraryResult.maximum && samePrevious && [self.libraryResult.level isEqual:previous.level]) {
        self.libraryResult.minimum=previous.minimum; self.libraryResult.maximum=previous.maximum;
    }
    NSUInteger generation=self.generation;
    DyyinFansReply resolved=^(NSDictionary *person,NSError *failure) {
        if (failure || !DyyinFansUID(person[@"uid"])) { [self finish:nil error:failure ?: DyyinFansError(400,@"请先确认查询用户。")]; return; }
        self.libraryResult.person=person;
        NSDictionary *grade=DyyinFansCachedGrade(person);
        if (!self.libraryResult.level) {
            self.libraryResult.level=grade[@"level"]; self.libraryResult.minimum=grade[@"minimum"]; self.libraryResult.maximum=grade[@"maximum"];
        }
        [self emitLibrary];
        if (!self.terminal || self.generation!=generation) return;

        BOOL readGrade=[self.libraryResult.level isEqual:grade[@"level"]] && [grade[@"rangeRead"] boolValue];
        if (self.libraryResult.level && (readGrade || (self.libraryResult.minimum && self.libraryResult.maximum))) {
            if (self.libraryEntries.count) [self startLibraryQuery];
            else [self finish:[self librarySnapshot:YES] error:nil];
            return;
        }
        [self readNativeUser:person anchor:nil reply:^(id response,NSError *levelError) {
            if ([self stopLibraryForFailure:levelError]) return;
            DyyinFansResultV103 *level=!levelError ? [DyyinFansResultV103 fromUser:response target:person error:nil] : nil;
            if (!level && !levelError) level=[DyyinFansResultV103 fromProfileResponse:response target:person anchor:nil error:nil];
            if (level.level) { [self merge:level into:self.libraryResult]; DyyinFansCacheGrade(self.libraryResult); [self emitLibrary]; }
            if (!self.terminal || self.generation!=generation) return;
            if (!self.libraryEntries.count) { [self finish:[self librarySnapshot:YES] error:nil]; return; }
            [self startLibraryQuery];
        }];
    };
    NSDictionary *person=DyyinFansPerson(target);
    if (!person) resolved(nil,DyyinFansError(400,@"请先确认查询用户。"));
    else if (DyyinFansUID(person[@"uid"])) resolved(person,nil);
    else [self loadLibraryProfile:person completion:resolved];
}

@end
