// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansQuerySession.h"
#import "DyyinFansService.h"
#import "DyyinAccountScope.h"

NSNotificationName const DyyinFansQuerySessionChanged=@"DyyinFansQuerySessionChanged";
static NSMutableDictionary<NSString *,DyyinFansQuerySessionV103 *> *DyyinFansSessions;
static dispatch_queue_t DyyinFansHistoryQueue;
NSString *DyyinFansBeijingTime(NSDate *date) {
    if (!date) return @"尚未开始";
    NSDateFormatter *formatter=[NSDateFormatter new]; formatter.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:8*3600]; formatter.dateFormat=@"yyyy-MM-dd HH:mm:ss";
    return [[formatter stringFromDate:date] stringByAppendingString:@"（北京时间）"];
}
static NSString *DyyinFansHistoryDirectory(NSString *account) {
    if (!DyyinFansUID(account)) return nil;
    NSString *base=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
    return [[base stringByAppendingPathComponent:@"dyyin/FansQueries"] stringByAppendingPathComponent:account];
}
static BOOL DyyinFansSessionMatches(NSDictionary *person,NSDictionary *anchor,NSDictionary *otherPerson,NSDictionary *otherAnchor) {

    return DyyinFansSamePerson(person,otherPerson) && ((!anchor && !otherAnchor) || (anchor && otherAnchor && DyyinFansSamePerson(anchor,otherAnchor)));
}
static NSArray *DyyinFansResultKeys(void) {
    return @[@"person",@"anchor",@"level",@"minimum",@"maximum",@"diamond",@"clubs",@"date",@"notice",@"diagnostic",@"source",@"libraryRows",@"libraryTotal",@"libraryCompleted",@"libraryUnknown",@"libraryComplete"];
}
@interface DyyinFansQuerySessionV103 ()
@property(nonatomic,strong) DyyinFansServiceV103 *service;
@property(nonatomic) NSUInteger generation,accountGeneration;
@property(nonatomic) BOOL resumeWhenActive;
@property(nonatomic) BOOL clubBackfillRunning;
@property(nonatomic,strong) NSMutableSet<NSString *> *clubBackfillAttempted;
// 已补到的团名（entry.id → 行）：主查询新快照合并时回填，避免团名闪烁消失。
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSDictionary *> *clubBackfillFilled;
@end
@implementation DyyinFansQuerySessionV103
+ (void)initialize {
    if (self!=DyyinFansQuerySessionV103.class) return;
    DyyinFansSessions=[NSMutableDictionary new];
    DyyinFansHistoryQueue=dispatch_queue_create("com.dyyin.fans.history",DISPATCH_QUEUE_SERIAL);
}
- (instancetype)init {
    if (!(self=[super init])) return nil;
    self.service=[DyyinFansServiceV103 new]; self.status=@"等待查询";
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(scopeChanged) name:DyyinAccountScopeChangedNotification object:nil];
    [center addObserver:self selector:@selector(scopeChanged) name:DyyinPreferencesChangedNotification object:nil];
    [center addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(active) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [self.service cancel]; }
+ (instancetype)newSessionForPerson:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    NSString *account=DyyinAccountScopeCurrentID();
    for (DyyinFansQuerySessionV103 *running in DyyinFansSessions.allValues)
        if (running.busy && [running.account isEqual:account] && DyyinFansSessionMatches(person,anchor,running.person,running.anchor)) return running;
    DyyinFansQuerySessionV103 *session=[self new]; session.identifier=NSUUID.UUID.UUIDString;
    session.account=DyyinAccountScopeCurrentID(); session.person=person; session.anchor=anchor;
    session.accountGeneration=DyyinAccountScopeGeneration();
    if (anchor) { NSMutableDictionary *entry=[anchor mutableCopy]; entry[@"enabled"]=@YES; session.entries=DyyinFansLibraryNormalize(@[entry],nil) ?: @[]; }
    else session.entries=DyyinFansLibraryEntries(session.account);
    DyyinFansSessions[session.identifier]=session; return session;
}
+ (NSArray<NSDictionary *> *)historyForPerson:(NSDictionary *)person {
    NSString *account=DyyinAccountScopeCurrentID(),*directory=DyyinFansHistoryDirectory(account);
    if (!directory) return @[];

    dispatch_sync(DyyinFansHistoryQueue,^{});
    NSMutableDictionary *records=[NSMutableDictionary new];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:nil]) {
        if (![name.pathExtension isEqual:@"plist"]) continue;
        NSDictionary *record=[NSDictionary dictionaryWithContentsOfFile:[directory stringByAppendingPathComponent:name]];
        if ([record[@"account"] isEqual:account] && DyyinFansSamePerson(person,record[@"person"]) && [record[@"id"] isKindOfClass:NSString.class] && [record[@"started"] isKindOfClass:NSDate.class]) records[record[@"id"]]=record;
    }
    for (DyyinFansQuerySessionV103 *session in DyyinFansSessions.allValues)
        if ([session.account isEqual:account] && session.startedAt && DyyinFansSamePerson(person,session.person)) records[session.identifier]=session.record;
    return [records.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) { return [b[@"started"] compare:a[@"started"]]; }];
}
+ (instancetype)sessionWithRecord:(NSDictionary *)record {
    if (![record[@"account"] isEqual:DyyinAccountScopeCurrentID()] || ![record[@"id"] isKindOfClass:NSString.class]) return nil;
    DyyinFansQuerySessionV103 *session=DyyinFansSessions[record[@"id"]]; if (session) return session;
    if (![record[@"person"] isKindOfClass:NSDictionary.class] || ![record[@"entries"] isKindOfClass:NSArray.class]) return nil;
    session=[self new]; session.identifier=record[@"id"]; session.account=record[@"account"]; session.person=record[@"person"];
    session.anchor=[record[@"anchor"] isKindOfClass:NSDictionary.class] ? record[@"anchor"] : nil;
    session.entries=DyyinFansLibraryNormalize(record[@"entries"],nil); if (!session.entries) return nil;
    session.startedAt=record[@"started"]; session.updatedAt=record[@"updated"]; session.complete=[record[@"complete"] boolValue];
    session.status=session.complete ? @"已保存的查询结果" : @"查询已暂停，可继续上次进度";
    NSDictionary *result=record[@"result"];
    if ([result isKindOfClass:NSDictionary.class] && [result[@"person"] isKindOfClass:NSDictionary.class] && [result[@"libraryRows"] isKindOfClass:NSArray.class]) {
        session.result=[DyyinFansResultV103 new];
        for (NSString *key in DyyinFansResultKeys()) if (result[key]) [session.result setValue:result[key] forKey:key];
    }
    session.accountGeneration=DyyinAccountScopeGeneration(); DyyinFansSessions[session.identifier]=session;
    return session;
}
+ (instancetype)sessionForPerson:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    for (NSDictionary *record in [self historyForPerson:person])
        if (DyyinFansSessionMatches(person,anchor,record[@"person"],record[@"anchor"])) {
            DyyinFansQuerySessionV103 *session=[self sessionWithRecord:record]; if (session) return session;
        }
    return [self newSessionForPerson:person anchor:anchor];
}
- (NSDictionary *)record {
    NSMutableDictionary *record=[@{@"version":@1,@"id":self.identifier ?: @"",@"account":self.account ?: @"",@"person":self.person ?: @{},@"entries":self.entries ?: @[],@"complete":@(self.complete),@"status":self.status ?: @""} mutableCopy];
    if (self.anchor) record[@"anchor"]=self.anchor;
    if (self.startedAt) record[@"started"]=self.startedAt;
    if (self.updatedAt) record[@"updated"]=self.updatedAt;
    if (self.result) { NSMutableDictionary *result=[NSMutableDictionary new]; for (NSString *key in DyyinFansResultKeys()) { id value=[self.result valueForKey:key]; if (value) result[key]=value; } record[@"result"]=result; }
    return [record copy];
}
- (void)publish:(BOOL)save {
    if (save && self.startedAt) {
        self.updatedAt=NSDate.date;
        NSDictionary *record=self.record; NSString *directory=DyyinFansHistoryDirectory(self.account);
        NSString *filename=[self.identifier stringByAppendingPathExtension:@"plist"];
        if (directory && [filename.lastPathComponent isEqual:filename]) dispatch_async(DyyinFansHistoryQueue,^{
            [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
            NSData *data=nil;
            @try { data=[NSPropertyListSerialization dataWithPropertyList:record format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil]; }
            @catch (__unused NSException *exception) { data=nil; }
            if (data) [data writeToFile:[directory stringByAppendingPathComponent:filename] options:NSDataWritingAtomic error:nil];
        });
    }
    [NSNotificationCenter.defaultCenter postNotificationName:DyyinFansQuerySessionChanged object:self];
}
- (void)saveResult { [self publish:YES]; }
// 把已补到的团名合并进任意结果快照（按 entry.id），返回是否改动。
- (BOOL)mergeBackfilledClubNamesIntoResult:(DyyinFansResultV103 *)result {
    if (!result.libraryRows.count || !self.clubBackfillFilled.count) return NO;
    BOOL changed = NO;
    NSMutableArray *merged = [NSMutableArray arrayWithCapacity:result.libraryRows.count];
    for (NSDictionary *row in result.libraryRows) {
        NSDictionary *filled = self.clubBackfillFilled[DyyinFansString(row[@"entry"][@"id"])];
        if (filled && !DyyinFansValidClubName(row[@"clubName"])) {
            NSMutableDictionary *copy = [row mutableCopy];
            copy[@"clubName"] = filled[@"clubName"];
            copy[@"clubNameSource"] = filled[@"clubNameSource"] ?: @"backfill";
            NSMutableDictionary *entry = [([copy[@"entry"] isKindOfClass:NSDictionary.class] ? copy[@"entry"] : @{}) mutableCopy];
            entry[@"clubName"] = filled[@"clubName"]; copy[@"entry"] = [entry copy];
            [merged addObject:[copy copy]]; changed = YES;
        } else [merged addObject:row];
    }
    if (changed) result.libraryRows = [merged copy];
    return changed;
}
// 显式停补查（切号/关功能/进后台）：未补到的主播解除「已尝试」，回来可重试；已补到的保留。
- (void)stopClubBackfill {
    [self.service cancelClubNameBackfill];
    self.clubBackfillRunning = NO;
    if (self.clubBackfillAttempted.count) {
        NSMutableSet *keep = [NSMutableSet set];
        for (NSDictionary *filled in self.clubBackfillFilled.allValues) {
            NSString *uid = DyyinFansString(filled[@"entry"][@"uid"]);
            if (uid.length) [keep addObject:uid];
        }
        [self.clubBackfillAttempted intersectSet:keep];
    }
}
// 与主查询同时补查：查询中每来一批新结果就把缺团名行入队（引擎并发 3、去重），
// 查到即刷新该行；打开已保存结果/暂停后调用同样入队。暂停不丢已入队任务。
- (void)backfillClubNamesIfNeeded {
    if (!self.result.libraryRows.count) return;
    if (!DyyinBool(@"fans.enabled") || ![self.account isEqual:DyyinAccountScopeCurrentID()] ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (!self.clubBackfillAttempted) self.clubBackfillAttempted = [NSMutableSet set];
    if (!self.clubBackfillFilled) self.clubBackfillFilled = [NSMutableDictionary dictionary];
    NSMutableArray *rows = [NSMutableArray new];
    for (NSDictionary *row in self.result.libraryRows) {
        NSDictionary *entry = [row[@"entry"] isKindOfClass:NSDictionary.class] ? row[@"entry"] : @{};
        NSString *uid = DyyinFansString(entry[@"uid"]);
        BOOL missing = [row[@"clubState"] isEqual:@"joined"] && [row[@"clubLevel"] integerValue] > 0 &&
            !DyyinFansValidClubName(row[@"clubName"]) && DyyinFansUID(uid);
        if (!missing || [self.clubBackfillAttempted containsObject:uid]) continue;
        // 本会话只补查一次/主播：失败不反复发请求，新查询会话再重试。
        [self.clubBackfillAttempted addObject:uid];
        [rows addObject:row];
    }
    if (!rows.count) return;
    self.clubBackfillRunning = YES;
    __weak typeof(self) weakSelf = self;
    void (^apply)(NSArray<NSDictionary *> *, NSString *, BOOL) = ^(NSArray<NSDictionary *> *updated, NSString *diagnostic, BOOL done) {
        DyyinFansQuerySessionV103 *self = weakSelf;
        if (!self) return;
        if (done) self.clubBackfillRunning = NO;
        if (!self.clubBackfillFilled) self.clubBackfillFilled = [NSMutableDictionary dictionary];
        for (NSDictionary *row in updated)
            if (DyyinFansValidClubName(row[@"clubName"]) && [row[@"entry"][@"id"] length] &&
                ([row[@"clubNameSource"] isEqual:@"backfill"] || [row[@"clubNameSource"] isEqual:@"cache"]))
                self.clubBackfillFilled[row[@"entry"][@"id"]] = row;
        BOOL changed = [self mergeBackfilledClubNamesIntoResult:self.result];
        if (diagnostic.length && self.result) {
            // 诊断基底随主查询快照更新：剥掉旧补查段，拼上累计补查明细。
            NSString *base = self.result.diagnostic ?: @"";
            NSRange marker = [base rangeOfString:@"\n\n【团名补查】"];
            if (marker.location != NSNotFound) base = [base substringToIndex:marker.location];
            else if ([base hasPrefix:@"【团名补查】"]) base = @"";
            NSString *mergedDiagnostic = base.length ? [NSString stringWithFormat:@"%@\n\n%@",base,diagnostic] : diagnostic;
            if (![mergedDiagnostic isEqual:self.result.diagnostic]) { self.result.diagnostic = mergedDiagnostic; changed = YES; }
        }
        if (changed || done) [self publish:done];
    };
    [self.service backfillClubNamesForRows:rows account:self.account
        update:^(NSArray<NSDictionary *> *updated, NSString *diagnostic) { apply(updated, diagnostic, NO); }
        completion:^(NSArray<NSDictionary *> *updated, NSString *diagnostic) { apply(updated, diagnostic, YES); }];
}
- (void)pause { [self pauseWithBackfill:YES]; }
- (void)pauseWithBackfill:(BOOL)backfill {
    if (!self.busy) { if (!backfill) [self stopClubBackfill]; return; }
    self.resumeWhenActive=NO; self.generation++; [self.service cancel]; self.busy=NO;
    self.status=@"查询已暂停，点击继续从未完成的主播开始"; [self publish:YES];
    // 暂停随主查询停新入队，但已入队的补查继续补完不丢结果；再扫一遍当前缺团名行入队。
    if (backfill) [self backfillClubNamesIfNeeded]; else [self stopClubBackfill];
}
- (void)scopeChanged {
    if (self.busy && (!DyyinAccountScopeMatches(self.account,self.accountGeneration) || !DyyinBool(@"fans.enabled"))) {
        [self pauseWithBackfill:NO]; self.status=@"账号或设置已变化，进度已保存"; [self publish:YES];
    } else if (!DyyinBool(@"fans.enabled") || ![self.account isEqual:DyyinAccountScopeCurrentID()]) {
        [self stopClubBackfill];
    }
    if (!DyyinBool(@"fans.enabled") || ![self.account isEqual:DyyinAccountScopeCurrentID()]) self.resumeWhenActive=NO;
}
- (void)background {
    BOOL resume=self.busy || self.resumeWhenActive; [self pauseWithBackfill:NO]; self.resumeWhenActive=resume;
}
- (void)active {
    if (!self.resumeWhenActive) return; self.resumeWhenActive=NO;
    if (DyyinAccountScopeMatches(self.account,self.accountGeneration)) [self resume];
}
- (void)resume {
    if (self.busy || self.complete || !DyyinBool(@"fans.enabled") || ![self.account isEqual:DyyinAccountScopeCurrentID()] || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    // 续查不取消补查队列：已入队的继续跑，新查到的缺团名行在 partialResult 里追加入队。
    self.accountGeneration=DyyinAccountScopeGeneration(); NSUInteger token=++self.generation;
    self.busy=YES; self.status=self.startedAt ? @"正在继续上次查询…" : @"正在查询主播库…";
    if (!self.startedAt) self.startedAt=NSDate.date;
    __weak typeof(self) weakSelf=self;
    BOOL (^valid)(void)=^BOOL { return weakSelf && weakSelf.busy && weakSelf.generation==token && DyyinAccountScopeMatches(weakSelf.account,weakSelf.accountGeneration); };
    self.service.progress=^(NSString *text) { if (!valid()) return; weakSelf.status=text; [weakSelf publish:NO]; };
    self.service.partialResult=^(DyyinFansResultV103 *result) {
        if (!valid()) return;
        [weakSelf mergeBackfilledClubNamesIntoResult:result];
        weakSelf.result=result; [weakSelf publish:YES];
        [weakSelf backfillClubNamesIfNeeded]; // 与主查询同时：新行缺团名立即入队补查
    };
    [self publish:YES];
    [self.service resumeLibraryForTarget:self.person entries:self.entries result:self.result completion:^(DyyinFansResultV103 *result,NSError *error) {
        if (!valid()) return;
        DyyinFansQuerySessionV103 *self=weakSelf; self.busy=NO;
        if (result) { [self mergeBackfilledClubNamesIntoResult:result]; self.result=result; self.person=result.person ?: self.person; }
        self.complete=result.libraryComplete;
        self.status=error.localizedDescription ?: (self.complete ? @"查询完成" : @"查询已暂停，可继续");
        if (!self.complete && UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) self.resumeWhenActive=YES;
        [self publish:YES];
        // 查询结束再扫一遍缺团名行入队（与查询中已入队的合并去重，不阻塞完成）。
        if (result) [self backfillClubNamesIfNeeded];
    }];
}
@end
