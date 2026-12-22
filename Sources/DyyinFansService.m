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
    NSInteger blocking = 0;
    NSError *failure = error;

    id data = DyyinFansRead(response,@"data");
    for (id envelope in @[response ?: NSNull.null, data ?: NSNull.null]) {
        if (![envelope isKindOfClass:NSDictionary.class]) continue;
        NSInteger status = DyyinFansSearchStatus(DyyinFansFirst(envelope,@[@"status_code",@"statusCode",@"httpStatus"]));
        if (!status) continue;
        if (!failure) failure = DyyinFansError(status,@"搜索暂未完成，请稍后重试。");
        if (status == 429) limited = YES;
        if (status == 401 || status == 403 || status == 20003 || status == -999) blocking = status;
        for (NSString *key in @[@"status_msg",@"statusMsg",@"message",@"error_msg",@"description"])
            if (DyyinFansSearchRiskMessage(envelope[key])) limited = YES;
    }
    NSError *nested = error;
    for (NSUInteger depth = 0; nested && depth < 4; depth++) {
        for (id raw in @[@(nested.code), nested.userInfo[@"status_code"] ?: @0, nested.userInfo[@"statusCode"] ?: @0, nested.userInfo[@"httpStatus"] ?: @0]) {
            NSInteger code = DyyinFansSearchStatus(raw);
            if (code == 429) limited = YES;
            if (code == 401 || code == 403 || code == 20003 || code == -999) blocking = code;
        }
        for (NSString *key in @[NSLocalizedDescriptionKey,NSLocalizedFailureReasonErrorKey,@"status_msg",@"statusMsg",@"message",@"error_msg"])
            if (DyyinFansSearchRiskMessage(nested.userInfo[key])) limited = YES;
        id underlying = nested.userInfo[NSUnderlyingErrorKey];
        nested = [underlying isKindOfClass:NSError.class] ? underlying : nil;
    }
    if (limited || blocking) {
        NSInteger code = limited ? 429 : blocking;
        NSMutableDictionary *info = [@{NSLocalizedDescriptionKey:limited ? @"搜索频率受限，请等待 30 秒后重试，或使用 UID / 主页链接。" : @"搜索未获通过，请确认登录状态后重试。"} mutableCopy];
        if (limited) info[@"DyyinFansSearchBackoff"] = @YES;
        if (error) info[NSUnderlyingErrorKey] = error;
        return [NSError errorWithDomain:@"DyyinFans" code:code userInfo:info];
    }
    return failure;
}
static NSString *DyyinFansSearchBackoffAccount;
static NSUInteger DyyinFansSearchBackoffGeneration;
static NSTimeInterval DyyinFansSearchBackoffUntil;
static NSError *DyyinFansSearchBackoff(NSString *account, NSUInteger generation, NSError *error) {
    @synchronized (DyyinFansService.class) {
        if (![account isEqual:DyyinFansSearchBackoffAccount] || generation != DyyinFansSearchBackoffGeneration) {
            DyyinFansSearchBackoffAccount = [account copy];
            DyyinFansSearchBackoffGeneration = generation;
            DyyinFansSearchBackoffUntil = 0;
        }
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (error.code == 429) DyyinFansSearchBackoffUntil = now + 30.0;
        if (error.code == -999 || error.code == 401 || error.code == 403 || error.code == 20003) return error;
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
static void DyyinFansCacheGrade(DyyinFansResult *result) { DyyinFansStoreGrade(result.person,result.level,result.minimum,result.maximum,YES); }

@interface DyyinFansRedirector : NSObject <NSURLSessionDataDelegate>
@property(nonatomic, copy) DyyinFansReply completion;
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, strong) NSURLSessionDataTask *task;
@property(nonatomic) NSUInteger redirects;
- (void)open:(NSURL *)url completion:(DyyinFansReply)completion;
- (void)cancel;
@end
@implementation DyyinFansRedirector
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

@interface DyyinFansService ()
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) DyyinFansReply terminal;
@property(nonatomic, strong) id task;
@property(nonatomic, strong) id native;
@property(nonatomic, strong) id search;
@property(nonatomic, strong) NSMutableDictionary *searchCandidates;
@property(nonatomic, strong) NSTimer *deadline;
@property(nonatomic, strong) DyyinFansRedirector *redirector;
@property(nonatomic, strong) DyyinFansWebClient *web;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger operation;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic, strong) DyyinFansResult *libraryResult;
@property(nonatomic, copy) NSArray<NSDictionary *> *libraryEntries;
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *libraryRows;
@property(nonatomic, copy) NSString *libraryNotice;
@property(nonatomic, copy) NSString *libraryListOwner;
@property(nonatomic, copy) NSString *diagList,*diagCard,*diagProfile,*diagCardContext;
@property(nonatomic) NSUInteger probeGeneration;
@property(nonatomic, strong) id probeTask;
@property(nonatomic) NSUInteger clubBackfillGeneration;
@property(nonatomic, strong) NSMutableSet *clubBackfillTasks;
@property(nonatomic, strong) NSMutableSet<NSURLSessionDataTask *> *clubBackfillWebTasks;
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
@end

@implementation DyyinFansService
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
    [self.deadline invalidate]; self.deadline = nil; [self.redirector cancel]; self.redirector = nil;
    DyyinFansCall(self.task, @"cancel", @[]); self.task = nil;
    DyyinFansCall(DyyinFansRead(self.search, @"task"), @"cancel", @[]); self.search = nil; self.searchCandidates = nil;
    DyyinFansCancelNative(self.native);
    self.native = nil; self.terminal = nil; self.enabledCheck = nil;
    if (self.libraryListOwner) [[DyyinRadarNetwork shared] cancelOwner:self.libraryListOwner];
    self.libraryListOwner = nil; self.libraryNotice = nil;
    self.libraryResult = nil; self.libraryEntries = nil; self.libraryRows = nil;
    self.diagList = nil; self.diagCard = nil; self.diagProfile = nil; self.diagCardContext = nil;
}
- (void)finish:(id)value error:(NSError *)error {
    DyyinFansReply completion = self.terminal;
    [self cancel];
    if (completion) completion(value, error);
}
- (BOOL)prepare:(DyyinFansReply)completion { return [self prepare:completion enabled:^{ return DyyinFansEnabled(@"DyyinFansC.Enabled"); }]; }
- (BOOL)prepare:(DyyinFansReply)completion enabled:(BOOL (^)(void))enabled {
    if (!self.backgroundWork) [NSNotificationCenter.defaultCenter postNotificationName:@"DyyinFansInteractiveWork" object:self];
    [self cancel]; self.terminal = completion; self.account = DyyinFansAccount(); self.enabledCheck = enabled;
    self.accountGeneration = DyyinAccountScopeGeneration();
    if (!enabled || !enabled()) { [self finish:nil error:DyyinFansError(403, @"请先在 抖音功能优化 设置中开启星牌查询。")]; return NO; }
    if (!DyyinFansUID(self.account)) { [self finish:nil error:DyyinFansError(401, @"请先登录抖音，再进行查询。")]; return NO; }
    if (!DyyinAccountScopeMatches(self.account,self.accountGeneration)) { [self finish:nil error:DyyinFansError(401,@"请等待账号登录完成后重试。")]; return NO; }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { [self background]; return NO; }
    return YES;
}
- (void)stage:(NSString *)name start:(void (^)(DyyinFansReply))start reply:(DyyinFansReply)reply {
    if (!self.terminal) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { [self background]; return; }
    if (!DyyinAccountScopeMatches(self.account,self.accountGeneration) || !self.enabledCheck || !self.enabledCheck()) { [self finish:nil error:DyyinFansError(-999,@"账号或设置已变化，请重新查询。")]; return; }
    NSUInteger generation = self.generation, operation = ++self.operation;
    [self.deadline invalidate]; self.deadline = nil;
    if (self.progress) self.progress(name);
    if (!DyyinFansCallbackCurrent(generation,self.generation,operation,self.operation,self.terminal != nil)) return;
    __weak typeof(self) weakSelf = self;
    DyyinFansReply receive = ^(id value, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinFansService *self = weakSelf;
            if (!self || !DyyinFansCallbackCurrent(generation, self.generation, operation, self.operation, self.terminal != nil)) return;
            self.operation++; [self.deadline invalidate]; self.deadline = nil; self.task = nil; self.native = nil;
            if (!DyyinAccountScopeMatches(self.account,self.accountGeneration) || ![self.account isEqual:DyyinFansAccount()] || !self.enabledCheck || !self.enabledCheck()) { [self finish:nil error:DyyinFansError(-999, @"账号或设置已变化，请重新查询。")]; return; }
            reply(value, error);
        });
    };
    self.deadline = [NSTimer timerWithTimeInterval:self.libraryResult ? 8 : 18 repeats:NO block:^(NSTimer *timer) {
        DyyinFansService *self = weakSelf;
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
        self.task = DyyinFansCall(network, @"getWithURLString:params:timeout:completion:", @[url, params, @14.0, callback]);
    } reply:reply];
}
- (void)resolveParsed:(NSDictionary *)parsed completion:(DyyinFansReply)completion {
    NSString *kind = parsed[@"kind"], *value = parsed[@"value"];
    if ([kind isEqual:@"url"]) {
        [self stage:@"正在展开分享链接…" start:^(DyyinFansReply receive) {
            self.redirector = [DyyinFansRedirector new]; [self.redirector open:[NSURL URLWithString:value] completion:receive];
        } reply:^(NSURL *url, NSError *error) {
            self.redirector = nil;
            NSDictionary *next = url ? DyyinFansParseInput(url.absoluteString, DyyinFansInputAutomatic, nil) : nil;
            if (error || !next || [next[@"kind"] isEqual:@"url"]) { completion(nil, error ?: DyyinFansError(404, @"链接中没有可识别的作者或作品，请重新复制分享链接。")); return; }
            [self resolveParsed:next completion:completion];
        }]; return;
    }
    if ([kind isEqual:@"handle"]) {
        if ([self stopSearchForError:nil completion:completion]) return;
        self.searchCandidates = [NSMutableDictionary dictionary];
        [self web:@"lookup" params:@{@"unique_id":value} reply:^(id response,NSError *error) {
            error = DyyinFansSearchFailure(response,error);
            if ([self stopSearchForError:error completion:completion]) return;
            if (!error && [self acceptSearch:response handle:value completion:completion]) return;
            self.search = [NSClassFromString(@"AWESearchUserManager") new];
            if (!DyyinFansHas(self.search, @"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:", "v", "@@B@")) { [self searchWeb:value route:0 cursor:@0 page:0 completion:completion]; return; }
            DyyinFansSet(self.search,@"count",@30); DyyinFansSet(self.search,@"cursor",@0); DyyinFansSet(self.search,@"searchSource",@"normal_search"); DyyinFansSet(self.search,@"initialSearchSource",@"normal_search");
            [self searchHandle:value cursor:@0 page:0 completion:completion];
        }]; return;
    }
    if ([kind isEqual:@"video"]) {
        [self get:DyyinFansPrivate(DyyinFansVideoPath) params:@{@"aweme_id": value} reply:^(id response, NSError *error) {
            id video = DyyinFansFirst(response, @[@"aweme_detail", @"awemeDetail"]);
            NSDictionary *person = DyyinFansPerson(DyyinFansRead(video, @"author"));
            completion(person, error ?: (person ? nil : DyyinFansError(404, @"作品不可用或未返回作者信息。")));
        }]; return;
    }
    NSDictionary *expected = @{[kind isEqual:@"uid"] ? @"uid" : @"secUID":value};
    [self loadAnchor:expected completion:completion];
}
- (BOOL)stopSearchForError:(NSError *)error completion:(DyyinFansReply)completion {
    if (self.backgroundWork) {
        completion(nil,DyyinFansError(409,@"自动任务不会搜索抖音号，请在星牌查询中手动确认账号。"));
        return YES;
    }
    NSError *blocked = DyyinFansSearchBackoff(self.account,self.accountGeneration,error);
    if (!blocked) return NO;

    completion(nil,blocked);
    return YES;
}
- (BOOL)acceptSearch:(id)value handle:(NSString *)handle completion:(DyyinFansReply)completion {
    NSMutableDictionary *matches = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in DyyinFansSearchPeople(value)) {
        NSDictionary *person = entry[@"person"]; NSString *key = [person[@"uid"] length] ? person[@"uid"] : person[@"secUID"];
        if (!key.length) continue;
        if (self.searchCandidates.count < 60 || self.searchCandidates[key]) self.searchCandidates[key] = person;
        if (DyyinFansHandleMatches(entry[@"raw"],handle)) matches[key] = person;
    }
    if (matches.count == 1) { [self loadAnchor:matches.allValues.firstObject completion:completion]; return YES; }
    if (matches.count > 1) { completion(nil,[NSError errorWithDomain:@"DyyinFans" code:300 userInfo:@{NSLocalizedDescriptionKey:@"请选择要查询的账号。",@"DyyinFansCandidates":matches.allValues}]); return YES; }
    return NO;
}
- (void)finishSearch:(DyyinFansReply)completion error:(NSError *)error {
    if (self.searchCandidates.count) {
        NSArray *people = [self.searchCandidates.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) { return [DyyinFansPersonName(a) compare:DyyinFansPersonName(b)]; }];
        completion(nil,[NSError errorWithDomain:@"DyyinFans" code:300 userInfo:@{NSLocalizedDescriptionKey:@"请选择对应账号，确认头像与抖音号后继续。",@"DyyinFansCandidates":people}]);
    } else completion(nil,error ?: DyyinFansError(404,@"未匹配到该抖音号，请核对后重试；数字 UID 请使用 UID 模式。"));
}
- (void)searchHandle:(NSString *)handle cursor:(id)cursor page:(NSUInteger)page completion:(DyyinFansReply)completion {
    if ([self stopSearchForError:nil completion:completion]) return;
    [self stage:@"正在匹配抖音号…" start:^(DyyinFansReply receive) {
        void (^callback)(id,NSError *) = ^(id users,NSError *error) { receive(users,error); };
        DyyinFansCall(self.search,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:",@[handle,cursor,@(page == 0),callback]);
    } reply:^(id value,NSError *error) {
        error = DyyinFansSearchFailure(value,error);
        if ([self stopSearchForError:error completion:completion]) return;
        if (!error && [self acceptSearch:value handle:handle completion:completion]) return;
        id data = DyyinFansRead(value,@"data");
        id next = DyyinFansRead(value,@"cursor") ?: DyyinFansRead(data,@"cursor") ?: DyyinFansRead(self.search,@"cursor");
        id more = DyyinFansRead(value,@"has_more") ?: DyyinFansRead(data,@"has_more") ?: DyyinFansRead(self.search,@"hasMore");
        if (!error && page < 2 && [more boolValue] && [DyyinFansInteger(next) longLongValue] > [DyyinFansInteger(cursor) longLongValue]) {
            NSUInteger generation = self.generation;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (self.terminal && self.generation == generation) [self searchHandle:handle cursor:next page:page+1 completion:completion];
            }); return;
        }
        [self searchWeb:handle route:0 cursor:@0 page:0 completion:completion];
    }];
}
- (void)searchWeb:(NSString *)handle route:(NSUInteger)route cursor:(NSNumber *)cursor page:(NSUInteger)page completion:(DyyinFansReply)completion {
    if ([self stopSearchForError:nil completion:completion]) return;
    if (route >= 2) { [self finishSearch:completion error:nil]; return; }
    NSDictionary *params = @{@"keyword":handle,@"search_id":[NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""],@"search_channel":route == 0 ? @"aweme_user" : @"aweme_user_web",@"search_type":@"1",@"offset":cursor.stringValue,@"count":@"20",@"sort_type":@"0",@"publish_time":@"0",@"search_source":@"normal_search",@"query_correct_type":@"1",@"is_filter_search":@"0",@"pc_search_type":@"1",@"from_group_id":@"",@"need_filter_settings":@"1",@"list_type":@"single"};
    [self web:route == 0 ? @"search" : @"discover" params:params reply:^(id value,NSError *error) {
        error = DyyinFansSearchFailure(value,error);
        if ([self stopSearchForError:error completion:completion]) return;
        if (!error && [self acceptSearch:value handle:handle completion:completion]) return;
        id data = DyyinFansRead(value,@"data"); NSNumber *next = DyyinFansInteger(DyyinFansRead(value,@"cursor") ?: DyyinFansRead(data,@"cursor"));
        BOOL more = [(DyyinFansRead(value,@"has_more") ?: DyyinFansRead(data,@"has_more")) boolValue];
        if (!error && page < 2 && more && next.longLongValue > cursor.longLongValue) {
            NSUInteger generation = self.generation;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (self.terminal && self.generation == generation) [self searchWeb:handle route:route cursor:next page:page+1 completion:completion];
            }); return;
        }
        if (route == 1) { [self finishSearch:completion error:error]; return; }
        [self searchWeb:handle route:route+1 cursor:@0 page:0 completion:completion];
    }];
}
- (void)resolveInput:(NSString *)input mode:(DyyinFansInputMode)mode completion:(DyyinFansReply)completion {
    if (![self prepare:completion]) return;
    NSError *error; NSDictionary *parsed = DyyinFansParseInput(input, mode, &error);
    if (!parsed) { [self finish:nil error:error]; return; }
    [self resolveParsed:parsed completion:^(id person,NSError *failure) { if (failure) [self finish:nil error:failure]; else [self loadAnchor:person completion:^(id complete,NSError *error) { [self finish:complete error:error]; }]; }];
}
- (void)resolveProfileInput:(NSString *)input enabled:(BOOL (^)(void))enabled completion:(DyyinFansReply)completion {
    if (![self prepare:completion enabled:enabled]) return;
    NSError *error = nil; NSDictionary *parsed = DyyinFansParseInput(input,DyyinFansInputAutomatic,&error);
    if (!parsed) { [self finish:nil error:error]; return; }
    [self resolveParsed:parsed completion:^(id person,NSError *failure) { if (failure) [self finish:nil error:failure]; else [self loadAnchor:person completion:^(id complete,NSError *error) { [self finish:complete error:error]; }]; }];
}
- (void)queryInput:(NSString *)input mode:(DyyinFansInputMode)mode target:(NSDictionary *)target anchor:(NSDictionary *)anchor completion:(void (^)(DyyinFansResult *, NSError *))completion {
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
        [self resolveParsed:parsed completion:^(NSDictionary *person,NSError *failure) { if (failure) resolved(nil,failure); else [self loadAnchor:person completion:resolved]; }];
    }
}
- (void)refreshPerson:(NSDictionary *)person completion:(DyyinFansReply)completion {
    if (![self prepare:completion]) return;
    [self loadAnchor:person force:YES completion:^(id value,NSError *error) { [self finish:value error:error]; }];
}
- (void)loadAnchor:(NSDictionary *)anchor completion:(DyyinFansReply)completion { [self loadAnchor:anchor force:NO completion:completion]; }
- (void)loadAnchor:(NSDictionary *)anchor force:(BOOL)force completion:(DyyinFansReply)completion {
    NSDictionary *cached = force ? nil : DyyinFansCachedProfile(anchor); if (cached) { completion(cached,nil); return; }
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    if (DyyinFansUID(anchor[@"uid"])) params[@"user_id"] = anchor[@"uid"];
    if (DyyinFansSecUID(anchor[@"secUID"])) params[@"sec_user_id"] = anchor[@"secUID"];
    if (!params.count) { completion(nil,DyyinFansError(400,@"账号标识无效，请重新复制主页链接。")); return; }
    DyyinFansReply accept = ^(id response,NSError *error) {
        NSDictionary *profile = DyyinFansPerson(DyyinFansRead(response,@"user") ?: DyyinFansRead(DyyinFansRead(response,@"data"),@"user") ?: response);
        if (error || !DyyinFansSamePerson(anchor,profile)) { completion(nil,error ?: DyyinFansError(409,@"返回资料与账号不一致，请重新选择。")); return; }
        NSMutableDictionary *complete = [anchor mutableCopy];
        for (NSString *key in profile) if ((![key isEqual:@"uid"] && ![key isEqual:@"secUID"]) || [profile[key] length]) complete[key] = profile[key];
        DyyinFansCacheProfile(complete); completion(complete,nil);
    };
    [self get:DyyinFansPrivate(DyyinFansNativeProfilePath) params:params reply:^(id response,NSError *error) {
        NSDictionary *profile = DyyinFansPerson(DyyinFansRead(response,@"user") ?: response);
        if (!error && DyyinFansSamePerson(anchor,profile)) { accept(response,nil); return; }
        NSMutableDictionary *webParams = [params mutableCopy]; webParams[@"publish_video_strategy_type"] = @"2";
        [self web:@"profile" params:webParams reply:accept];
    }];
}
- (DyyinFansResult *)emptyResult:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    DyyinFansResult *result = [DyyinFansResult new]; result.person = person; result.anchor = anchor; result.clubs = @[]; result.date = NSDate.date; return result;
}
- (BOOL)hasBadge:(DyyinFansResult *)result anchor:(NSDictionary *)anchor {
    if (!anchor) return result.clubs.count > 0;
    for (NSDictionary *club in result.clubs) if ([club[@"anchorUID"] isEqual:anchor[@"uid"]] && [club[@"level"] integerValue] > 0) return YES;
    return NO;
}
- (BOOL)hasStrongBadge:(DyyinFansResult *)result anchor:(NSDictionary *)anchor {
    if (!anchor) return [self hasBadge:result anchor:nil];
    for (NSDictionary *club in result.clubs) if ([club[@"anchorUID"] isEqual:anchor[@"uid"]] && [club[@"level"] integerValue]>1) return YES;
    return NO;
}
- (void)merge:(DyyinFansResult *)extra into:(DyyinFansResult *)result {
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
    BOOL profile = [@[@"lookup",@"profile",@"search",@"discover"] containsObject:route];
    [self stage:profile ? @"正在查找账号资料…" : @"正在查询灯牌资料…" start:^(DyyinFansReply receive) {
        self.web = [DyyinFansWebClient new]; [self.web get:route params:params completion:receive];
    } reply:reply];
}
- (NSDictionary *)cardParams:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    NSString *room=DyyinFansString(anchor[@"roomID"]);
    if (!room.length || !DyyinFansUID(room)) room=@"0";
    return @{@"target_uid":person[@"uid"] ?: @"0",@"sec_target_uid":person[@"secUID"] ?: @"",@"anchor_id":anchor[@"uid"] ?: @"0",@"sec_anchor_id":anchor[@"secUID"] ?: @"",@"current_room_id":room};
}
- (void)fetchLive:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    DyyinFansResult *result = [self emptyResult:person anchor:anchor];
    if (anchor && DyyinFansWebConnected()) {
        [self web:anchor ? @"card" : @"user" params:[self cardParams:person anchor:anchor] reply:^(id response,NSError *error) {
            DyyinFansResult *card = !error ? [DyyinFansResult fromProfileResponse:response target:person anchor:anchor error:nil] : nil;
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
        DyyinFansResult *result=[value isKindOfClass:DyyinFansResult.class] ? value : nil;

        if (!error && result.level) DyyinFansCacheGrade(result);
        if (completion) completion(error ? nil : result.level);
    }]) return;
    if (DyyinFansUID(person[@"uid"])) [self fetchLive:person anchor:nil];
    else [self loadAnchor:person completion:^(id resolved,NSError *error) {
        if (error || !resolved) [self finish:nil error:error ?: DyyinFansError(404,@"未取得用户标识")];
        else [self fetchLive:resolved anchor:nil];
    }];
}
- (void)nativeUser:(NSDictionary *)person anchor:(NSDictionary *)anchor result:(DyyinFansResult *)result triedWeb:(BOOL)triedWeb {
    [self readNativeUser:person anchor:anchor reply:^(id user,NSError *error) {
        DyyinFansResult *extra = !error ? [DyyinFansResult fromUser:user target:person anchor:anchor error:nil] : nil;
        if (!extra && !error) extra=[DyyinFansResult fromProfileResponse:user target:person anchor:anchor error:nil];
        [self merge:extra into:result];
        if (!anchor && self.partialResult && result.level) self.partialResult(result);
        if ([self hasStrongBadge:result anchor:anchor] || (!anchor && result.level)) { [self completeBadge:result anchor:anchor]; return; }
        if (!triedWeb && DyyinFansWebConnected()) {
            [self web:anchor ? @"card" : @"user" params:[self cardParams:person anchor:anchor] reply:^(id response,NSError *failure) {
                DyyinFansResult *card = !failure ? (anchor ? [DyyinFansResult fromProfileResponse:response target:person anchor:anchor error:nil] : [DyyinFansResult fromUser:DyyinFansRead(response,@"data") target:person error:nil]) : nil;
                [self merge:card into:result];
                if ([self hasStrongBadge:result anchor:anchor] || (!anchor && result.level)) [self completeBadge:result anchor:anchor];
                else [self nativeCard:person anchor:anchor result:result];
            }];
        } else [self nativeCard:person anchor:anchor result:result];
    }];
}
- (void)nativeCard:(NSDictionary *)person anchor:(NSDictionary *)anchor result:(DyyinFansResult *)result {
    id request = [NSClassFromString(@"HTSLiveApiRequest") new]; id api = [NSClassFromString(@"HTSLiveApi") new];
    DyyinFansSet(request,@"path",@"/user/profile/");
    NSString *url = DyyinFansString(DyyinFansCall(api,@"urlWithRequest:",request ? @[request] : @[]));
    if (!url.length || ![[NSURL URLWithString:url].path isEqual:DyyinFansPrivate(DyyinFansCardPath)]) url = [DyyinFansPrivate(DyyinFansNativeOrigin) stringByAppendingString:DyyinFansPrivate(DyyinFansCardPath)];
    NSMutableDictionary *params = [[self cardParams:person anchor:anchor] mutableCopy]; [params addEntriesFromDictionary:@{@"packed_level":@2,@"scene":@0,@"request_from":@""}];
    [self getURL:url params:params progress:@"正在查询主播灯牌…" reply:^(id response,NSError *error) {
        DyyinFansResult *card = !error ? [DyyinFansResult fromProfileResponse:response target:person anchor:anchor error:nil] : nil;
        [self merge:card into:result];
        if ([self hasStrongBadge:result anchor:anchor] || !anchor) [self completeBadge:result anchor:anchor];
        else [self members:result anchor:anchor offset:0 page:0 previous:@""];
    }];
}
- (void)members:(DyyinFansResult *)result anchor:(NSDictionary *)anchor offset:(NSUInteger)offset page:(NSUInteger)page previous:(NSString *)previous {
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
            DyyinFansResult *match = [DyyinFansResult fromUser:@{@"uid":person[@"uid"],@"secUID":person[@"secUID"],@"fans_club":@{@"data":badge}} target:result.person anchor:anchor error:nil];
            [self merge:match into:result];
            if ([self hasBadge:result anchor:anchor]) { [self completeBadge:result anchor:anchor]; return; }
        }
        NSString *fingerprint = [fingerprints componentsJoinedByString:@"|"];
        id more = DyyinFansFirst(data,@[@"has_more",@"hasMore"]); NSNumber *cursor = DyyinFansInteger(DyyinFansFirst(data,@[@"next_offset",@"offset",@"cursor"]));
        NSUInteger next = cursor ? cursor.unsignedIntegerValue : offset + [rows count];
        if (!readable || ![rows count] || [fingerprint isEqual:previous] || (more && ![more boolValue]) || next <= offset || page >= 2) { [self completeBadge:result anchor:anchor]; return; }
        NSUInteger generation = self.generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.65*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            if (self.terminal && self.generation == generation) [self members:result anchor:anchor offset:next page:page+1 previous:fingerprint];
        });
    };
    if (DyyinFansWebConnected()) [self web:@"members" params:params reply:reply];
    else [self getURL:[DyyinFansPrivate(DyyinFansNativeOrigin) stringByAppendingString:DyyinFansPrivate(DyyinFansMembersPath)]
        params:params progress:@"正在核对主播灯牌…" reply:reply];
}
- (void)completeBadge:(DyyinFansResult *)result anchor:(NSDictionary *)anchor {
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
- (void)finishLiveResult:(DyyinFansResult *)result anchor:(NSDictionary *)anchor {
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
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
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
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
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
- (DyyinFansResult *)librarySnapshot:(BOOL)complete {
    DyyinFansResult *source=self.libraryResult, *snapshot=[DyyinFansResult new];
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
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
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
                                DyyinFansResult *anchorLevel=!levelError ? [DyyinFansResult fromUser:user target:anchorEntry error:nil] : nil;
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
                    DyyinFansResult *extra=[DyyinFansResult fromProfileResponse:response target:self.libraryResult.person anchor:anchor error:nil];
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
    if (self.libraryListOwner) [[DyyinRadarNetwork shared] cancelOwner:self.libraryListOwner];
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
                DyyinFansService *self = weakSelf;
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
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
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
    if (self.libraryListOwner) [[DyyinRadarNetwork shared] cancelOwner:self.libraryListOwner];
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
    for (NSURLSessionDataTask *task in self.clubBackfillWebTasks) [task cancel];
    [self.clubBackfillWebTasks removeAllObjects];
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
        // web 回退参数与查粉丝团一致（live.douyin.com）；原生登录态失败时才走这里。
        NSDictionary *params = @{@"anchor_id":uid,@"aid":@"6383",@"app_name":@"douyin_web",
            @"live_id":@"1",@"device_platform":@"web",@"language":@"zh",@"source":@"1"};
        NSURLComponents *components = [NSURLComponents componentsWithString:@"https://live.douyin.com/webcast/fansclub/homepage/"];
        NSMutableArray *items = [NSMutableArray new];
        for (NSString *key in params) [items addObject:[NSURLQueryItem queryItemWithName:key value:DyyinFansString(params[key])]];
        components.queryItems = items;
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:components.URL];
        request.timeoutInterval = 10;
        [request setValue:@"https://live.douyin.com/" forHTTPHeaderField:@"Referer"];
        DyyinFansService *self = weakSelf;
        if (!self) { finish(@""); return; }
        __block NSURLSessionDataTask *webTask = nil;
        webTask = [NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            id body = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf.clubBackfillWebTasks removeObject:webTask];
                [detail addObject:[NSString stringWithFormat:@"web:%@",DyyinFansClubFetchStatus(body,error)]];
                finish(error ? @"" : DyyinFansClubNameFromClubResponse(body));
            });
        }];
        if (!self.clubBackfillWebTasks) self.clubBackfillWebTasks = [NSMutableSet set];
        [self.clubBackfillWebTasks addObject:webTask];
        [webTask resume];
    };
    void (^memberList)(void) = ^{
        DyyinFansService *self = weakSelf;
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
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            DyyinFansService *self = weakSelf;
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
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((startAt - now)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            DyyinFansService *self = weakSelf;
            if (!self || self.clubBackfillGeneration != generation) return;
            NSString *uid = job[@"uid"];
            NSDictionary *entry = job[@"entry"];
            NSString *anchorName = DyyinFansPersonName(entry);
            [self fetchClubNameForAnchorUID:uid completion:^(NSString *name, NSString *detail) {
                DyyinFansService *self = weakSelf;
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
- (void)probeRelationForResult:(DyyinFansResult *)result progress:(void (^)(NSString *))progress
                    completion:(void (^)(NSString *, NSArray<NSDictionary *> *))completion {
    // 1.1-39 探针全链路主线程：progress/completion 统一切主线程，文本过滤非字符串。
    void (^rawProgress)(NSString *) = progress;
    void (^rawCompletion)(NSString *, NSArray<NSDictionary *> *) = completion;
    progress = ^(NSString *text){ if (!rawProgress) return; NSString *safe=[text isKindOfClass:NSString.class]?text:@""; if (NSThread.isMainThread) { @try{rawProgress(safe);} @catch(__unused NSException *e){} } else dispatch_async(dispatch_get_main_queue(),^{ @try{rawProgress(safe);} @catch(__unused NSException *e){} }); };
    completion = ^(NSString *text, NSArray<NSDictionary *> *rows){ if (!rawCompletion) return; NSString *safe=[text isKindOfClass:NSString.class]?text:@""; NSArray *safeRows=[rows isKindOfClass:NSArray.class]?rows:@[]; if (NSThread.isMainThread) { @try{rawCompletion(safe,safeRows);} @catch(__unused NSException *e){} } else dispatch_async(dispatch_get_main_queue(),^{ @try{rawCompletion(safe,safeRows);} @catch(__unused NSException *e){} }); };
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
        DyyinFansService *self = weakSelf;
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
        dispatch_async(dispatch_get_main_queue(),^{ step = nil; }); // 延后断开自持有环，避免释放正在执行的block
    };
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-retain-cycles" // step 自持有防释放，finish 置 nil 断开
    step = ^(NSUInteger index) {
        if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ if (step) step(index); }); return; }
        DyyinFansService *self = weakSelf;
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
            if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ settle(response,error); }); return; }
            if (settled || finished) return; settled = YES;
            @try {
            DyyinFansService *inner = weakSelf;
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
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (step) step(index + 1);
            });
        };
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            if (settled || finished) return;
            DyyinFansService *inner = weakSelf;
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
        DyyinLAClient *client = [DyyinLAClient new];
        client.probeMode = YES; client.probeRawResponse = YES;
        self.probeTask = client;
        [client get:route params:group[@"params"] completion:^(NSDictionary *value, NSError *error) {
            settle(value, error);
        }];
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(45*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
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
        if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ if (pick) pick(ci); }); return; }
        DyyinFansService *self = pickWeakSelf;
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
            if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ settle(response,error); }); return; }
            if (settled) return; settled = YES;
            @try {
            DyyinFansService *inner = pickWeakSelf;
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
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            if (settled) return;
            DyyinFansService *inner = pickWeakSelf;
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

- (void)queryLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries completion:(void (^)(DyyinFansResult *, NSError *))completion {
    [self resumeLibraryForTarget:target entries:entries result:nil completion:completion];
}
- (void)resumeLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries result:(DyyinFansResult *)previous completion:(void (^)(DyyinFansResult *, NSError *))completion {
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
    self.libraryResult=[DyyinFansResult new]; self.libraryResult.person=target; self.libraryResult.clubs=@[];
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
            DyyinFansResult *level=!levelError ? [DyyinFansResult fromUser:response target:person error:nil] : nil;
            if (!level && !levelError) level=[DyyinFansResult fromProfileResponse:response target:person anchor:nil error:nil];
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
