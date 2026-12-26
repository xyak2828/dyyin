// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRadarNetwork.h"
#import "DyyinAccountScope.h"
@interface DyyinRadarRequestV103 : NSObject
@property(nonatomic, copy) NSString *url;
@property(nonatomic, copy) NSDictionary *params;
@property(nonatomic, copy) NSString *owner;
@property(nonatomic, copy) NSString *account;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic, copy) DyyinRadarReply completion;
@property(nonatomic, strong) id task;
@property(nonatomic, copy) DyyinRadarStartOperation start;
@property(nonatomic, copy) dispatch_block_t cancellation;
@property(nonatomic, strong) NSTimer *deadline;
@property(nonatomic) BOOL finished;
@end
@implementation DyyinRadarRequestV103
@end
@interface DyyinRadarNetworkV103 ()
@property(nonatomic, strong) NSMutableArray<DyyinRadarRequestV103 *> *queue;
@property(nonatomic, strong) NSMutableSet<DyyinRadarRequestV103 *> *activeSet;
@property(nonatomic, strong) NSTimer *pumpTimer;
@property(nonatomic) NSTimeInterval lastStarted,lastBatchStarted;
@property(nonatomic) BOOL batchDegraded;
@end
NSString *DyyinRadarCurrentAccount(void) {
    return DyyinAccountScopeCurrentID();
}

@implementation DyyinRadarNetworkV103
+ (instancetype)shared {
    static DyyinRadarNetworkV103 *network; static dispatch_once_t once;
    dispatch_once(&once, ^{ network = [self new]; }); return network;
}
- (instancetype)init {
    if ((self = [super init])) {
        _queue = [NSMutableArray array]; _activeSet = [NSMutableSet set];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(cancelAll) name:UIApplicationWillResignActiveNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged) name:DyyinAccountScopeChangedNotification object:nil];
    }
    return self;
}
- (void)get:(NSString *)url parameters:(NSDictionary *)parameters owner:(NSString *)owner completion:(DyyinRadarReply)completion {
    DyyinRadarRequestV103 *r = [DyyinRadarRequestV103 new]; r.url = url; r.params = parameters; r.owner = owner; r.completion = completion;
    [self enqueue:r];
}
- (void)perform:(NSString *)stage owner:(NSString *)owner start:(DyyinRadarStartOperation)start completion:(DyyinRadarReply)completion {
    DyyinRadarRequestV103 *r = [DyyinRadarRequestV103 new]; r.url = stage; r.owner = owner; r.start = start; r.completion = completion;
    [self enqueue:r];
}
- (void)cancelRequest:(DyyinRadarRequestV103 *)request {
    dispatch_block_t cancel = request.cancellation; request.cancellation = nil;
    if (cancel) cancel();
    DyyinRadarCall(request.task, @"cancel", @[]);
}
- (void)enqueue:(DyyinRadarRequestV103 *)request {
    NSAssert(NSThread.isMainThread, @"Network broker is confined to main thread");
    request.account = DyyinRadarCurrentAccount();
    request.accountGeneration = DyyinAccountScopeGeneration();
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive || !request.account.length) {
        request.completion(nil, DyyinRadarError(401, @"请保持抖音在前台，并先登录账号。")); return;
    }
    [self.queue addObject:request]; [self pump];
}
- (BOOL)isBatch:(DyyinRadarRequestV103 *)request { return [request.owner hasPrefix:@"fans-library-batch"]; }
- (NSUInteger)batchActiveCount {
    NSUInteger count=0; for (DyyinRadarRequestV103 *r in self.activeSet) if ([self isBatch:r]) count++;
    return count;
}
- (void)pump {
    if (self.pumpTimer || !self.queue.count) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { [self cancelAll]; return; }
    // 批量添加快车道：最多3路并发、启动间隔0.25秒；遇429降为串行+2秒间隔（队列排空后恢复）。
    // 普通请求保持原串行+2秒间隔，且不与批量请求同时跑。
    DyyinRadarRequestV103 *next=self.queue.firstObject;
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime, wait=0;
    if ([self isBatch:next]) {
        NSUInteger limit=self.batchDegraded ? 1 : 3;
        if ([self batchActiveCount]>=limit || (self.activeSet.count && ![self batchActiveCount])) return;
        wait=MAX(0,self.lastBatchStarted+(self.batchDegraded ? 2.0 : 0.25)-now);
    } else {
        if (self.activeSet.count) return;
        wait=MAX(0,self.lastStarted+2.0-now);
    }
    __weak typeof(self) weakSelf = self;
    self.pumpTimer = [NSTimer timerWithTimeInterval:MAX(wait, 0.01) repeats:NO block:^(NSTimer *timer) {
        weakSelf.pumpTimer = nil; [weakSelf beginNext];
    }];
    self.pumpTimer.tolerance = 0.15;
    [NSRunLoop.mainRunLoop addTimer:self.pumpTimer forMode:NSRunLoopCommonModes];
}
- (void)beginNext {
    if (!self.queue.count) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { [self cancelAll]; return; }
    DyyinRadarRequestV103 *r = self.queue.firstObject;
    if ([self isBatch:r]) {
        NSUInteger limit=self.batchDegraded ? 1 : 3;
        if ([self batchActiveCount]>=limit || (self.activeSet.count && ![self batchActiveCount])) return;
    } else if (self.activeSet.count) return;
    [self.queue removeObjectAtIndex:0]; [self.activeSet addObject:r];
    if (!DyyinAccountScopeMatches(r.account,r.accountGeneration)) { [self finish:r value:nil error:DyyinRadarError(-999, @"账号已切换，请重新操作。")]; return; }
    if ([self isBatch:r]) self.lastBatchStarted = NSProcessInfo.processInfo.systemUptime;
    else self.lastStarted = NSProcessInfo.processInfo.systemUptime;
    __weak typeof(self) weakSelf = self; __weak DyyinRadarRequestV103 *weakRequest = r;
    r.deadline = [NSTimer timerWithTimeInterval:15 repeats:NO block:^(NSTimer *timer) {
        DyyinRadarRequestV103 *request = weakRequest;
        if (request && !request.finished) {
            [weakSelf cancelRequest:request];
            [weakSelf finish:request value:nil error:DyyinRadarError(408, @"请求超时，稍后会自动重试。")];
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:r.deadline forMode:NSRunLoopCommonModes];
    if (r.start) {
        DyyinRadarReply reply = ^(id value, NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                DyyinRadarRequestV103 *request = weakRequest;
                if (request && !request.finished) [weakSelf finish:request value:value error:error];
            });
        };
        DyyinRadarIsCurrent current = ^BOOL {
            DyyinRadarRequestV103 *request = weakRequest;
            return request && !request.finished && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
                DyyinAccountScopeMatches(request.account,request.accountGeneration);
        };
        @try { r.cancellation = r.start(reply, current); }
        @catch (__unused NSException *exception) { reply(nil, DyyinRadarError(502, @"抖音数据服务未能完成操作，请稍后重试。")); }
        r.start = nil;
        [self pump];
        return;
    }
    // 原始 AWENetwork 完成回调传两个对象；两种 error 顺序都接受。
    id callback = [^(id first, id second) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinRadarRequestV103 *request = weakRequest; if (!request || request.finished) return;
            NSError *error = [first isKindOfClass:NSError.class] ? first : [second isKindOfClass:NSError.class] ? second : nil;
            id value = first && first != NSNull.null && ![first isKindOfClass:NSError.class] ? first : second;
            if ([value isKindOfClass:NSError.class] || value == NSNull.null) value = nil;
            for (id envelope in @[value ?: @{}, DyyinRadarRead(value, @"data") ?: @{}]) {
                id rawStatus = DyyinRadarFirst(envelope, @[@"status_code", @"statusCode"]);
                NSNumber *status = [rawStatus isKindOfClass:NSNumber.class] ? rawStatus : DyyinRadarCount(rawStatus);
                if (!error && rawStatus && !status) error = DyyinRadarError(502, @"响应状态不可识别，本次结果已忽略。");
                if (!error && status.longLongValue != 0) error = DyyinRadarError(status.integerValue,
                    DyyinRadarString(DyyinRadarFirst(envelope, @[@"status_msg", @"statusMsg"])).length ? DyyinRadarString(DyyinRadarFirst(envelope, @[@"status_msg", @"statusMsg"])) : @"抖音暂时未返回数据。");
            }
            if (!error && !value) error = DyyinRadarError(502, @"请求返回了空数据。");
            [weakSelf finish:request value:value error:error];
        });
    } copy];
    // 宿主 GET 提供登录上下文与公共参数；TTNet 需要绝对 URL。
    NSURL *url = [NSURL URLWithString:r.url];
    if (![url.scheme isEqualToString:@"https"] || !url.host.length) {
        [self finish:r value:nil error:DyyinRadarError(400, @"请求地址不完整，请重新打开页面。")]; return;
    }
    Class service = NSClassFromString(@"AWENetworkService");
    if (DyyinRadarHasMethod(service, @"getWithURLString:params:timeout:completion:", "@", "@@d@")) {
        r.task = DyyinRadarCall(service, @"getWithURLString:params:timeout:completion:", @[r.url, r.params, @12.0, callback]);
    } else if (DyyinRadarHasMethod(service, @"getWithURLString:params:completion:", "@", "@@@")) {
        r.task = DyyinRadarCall(service, @"getWithURLString:params:completion:", @[r.url, r.params, callback]);
    } else {
        [self finish:r value:nil error:DyyinRadarError(503, @"当前抖音版本的网络入口不可用。")]; return;
    }
    if (r.finished) { DyyinRadarCall(r.task, @"cancel", @[]); r.task = nil; }
    [self pump];
    // 任务为 nil 时仍可能同步完成；缺失回调交给看门狗处理。
}
- (void)finish:(DyyinRadarRequestV103 *)request value:(id)value error:(NSError *)error {
    if (request.finished) return;
    request.finished = YES; [request.deadline invalidate]; request.deadline = nil; request.task = nil;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive || !DyyinAccountScopeMatches(request.account,request.accountGeneration)) {
        value = nil; error = DyyinRadarError(-999, @"已暂停请求。");
    }
    if (error) {
        NSMutableDictionary *info = [error.userInfo mutableCopy];
        NSString *message = error.localizedDescription;
        if ([error.domain isEqual:NSURLErrorDomain]) {
            if (error.code == NSURLErrorCancelled) message = @"请求已暂停。";
            else if (error.code == NSURLErrorTimedOut) message = @"连接超时，请稍后重试。";
            else if (error.code == NSURLErrorNotConnectedToInternet) message = @"网络未连接，请检查抖音联网后重试。";
        }
        // 宿主业务错误（如 code 5）不一定是网络错误。
        if (![error.domain isEqual:@"DyyinRadar"]) {
            info[NSUnderlyingErrorKey] = error;
            message = [NSString stringWithFormat:@"%@（%@ / %ld）", message, error.domain, (long)error.code];
        }
        info[NSLocalizedDescriptionKey] = message;
        info[@"DyyinRadarEndpoint"] = [request.url hasPrefix:@"https://"] ? ([NSURL URLWithString:request.url].path ?: @"") : request.url;
        error = [NSError errorWithDomain:error.domain code:error.code userInfo:info];
    }
    request.cancellation = nil; request.start = nil;
    DyyinRadarReply completion = request.completion; request.completion = nil;
    [self.activeSet removeObject:request];
    if ([self isBatch:request] && error.code==429) self.batchDegraded=YES;
    if (!self.queue.count && !self.activeSet.count) self.batchDegraded=NO;
    if (completion) completion(value, error);
    [self pump];
}
- (void)cancelOwner:(NSString *)owner {
    NSMutableArray *cancelled = [NSMutableArray array];
    for (DyyinRadarRequestV103 *r in self.queue.copy) if ([r.owner isEqual:owner]) { [self.queue removeObject:r]; [cancelled addObject:r]; }
    for (DyyinRadarRequestV103 *r in self.activeSet.copy) if ([r.owner isEqual:owner]) { [self cancelRequest:r]; [cancelled addObject:r]; }
    for (DyyinRadarRequestV103 *r in cancelled) [self finish:r value:nil error:DyyinRadarError(-999, @"请求已取消。")];
    if (!self.queue.count) { [self.pumpTimer invalidate]; self.pumpTimer = nil; }
}
- (void)cancelAll {
    [self.pumpTimer invalidate]; self.pumpTimer = nil;
    NSArray *queued = self.queue.copy; [self.queue removeAllObjects];
    NSArray *actives = self.activeSet.allObjects;
    for (DyyinRadarRequestV103 *active in actives) [self cancelRequest:active];
    for (DyyinRadarRequestV103 *active in actives) [self finish:active value:nil error:DyyinRadarError(-999, @"已暂停请求。")];
    for (DyyinRadarRequestV103 *r in queued) [self finish:r value:nil error:DyyinRadarError(-999, @"已暂停请求。")];
}
- (void)accountChanged {

    NSMutableArray *stale = [NSMutableArray array];
    for (DyyinRadarRequestV103 *request in self.queue.copy)
        if (!DyyinAccountScopeMatches(request.account,request.accountGeneration)) {
            [self.queue removeObject:request]; [stale addObject:request];
        }
    for (DyyinRadarRequestV103 *active in self.activeSet.copy) {
        if (!DyyinAccountScopeMatches(active.account,active.accountGeneration)) {
            [self cancelRequest:active]; [stale addObject:active];
        }
    }
    for (DyyinRadarRequestV103 *request in stale) [self finish:request value:nil error:DyyinRadarError(-999, @"账号已切换，已暂停请求。")];
    if (!self.queue.count && !self.activeSet.count) { [self.pumpTimer invalidate]; self.pumpTimer = nil; }
}
@end
