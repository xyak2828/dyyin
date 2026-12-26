// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinEditHistory.h"
#import "DyyinAccountScope.h"
#import "DyyinEditContent.h"
#import "DyyinArchiveStorage.h"
#import "DyyinEditPolicy.h"
#import "DyyinRecall.h"
#import "DyyinRecallContent.h"
#import "DyyinAvatar.h"
#import <sqlite3.h>
#import <stdatomic.h>

NSNotificationName const DyyinEditHistoryChangedNotification = @"DyyinEditHistoryChanged";
NSNotificationName const DyyinEditDetectedNotification = @"DyyinEditDetected";
static atomic_bool DyyinEditSwitch;
static char kDyyinEditState, kDyyinEditContext;
@interface DyyinEditBindingV103 : NSObject
@property(atomic, copy) NSDictionary *record;
@property(atomic, copy) NSDictionary *identity;
@end
@implementation DyyinEditBindingV103 @end
static DyyinEditBindingV103 *DyyinEditBindingFor(id message) {
    if (!message) return nil;
    @synchronized(message) {
        DyyinEditBindingV103 *state = objc_getAssociatedObject(message, &kDyyinEditState);
        if (!state) { state = [DyyinEditBindingV103 new]; objc_setAssociatedObject(message, &kDyyinEditState, state, OBJC_ASSOCIATION_RETAIN); }
        return state;
    }
}
BOOL DyyinEditCaptureEnabled(void) { return atomic_load_explicit(&DyyinEditSwitch, memory_order_relaxed); }
static NSString *DyyinEditScope(NSString *account, NSString *conversation) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@[account ?: @"", conversation ?: @""] options:0 error:nil];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}
static BOOL DyyinEditAllowed(NSString *account, NSString *conversation) {
    if (!DyyinEditCaptureEnabled() || !account.length || !conversation.length) return NO;
    id disabled = [DyyinPreferences() objectForKey:@"edit.disabledConversations"];
    return !([disabled isKindOfClass:NSDictionary.class] && [disabled[DyyinEditScope(account, conversation)] boolValue]);
}
BOOL DyyinEditEnabledForConversation(NSString *conversation) { return DyyinEditAllowed(DyyinCurrentAccountID(), conversation); }
void DyyinSetConversationEditEnabled(NSString *conversation, BOOL enabled) {
    NSString *account = DyyinCurrentAccountID(); if (!account.length || !conversation.length) return;
    @synchronized(DyyinPreferences()) {
        id old = [DyyinPreferences() objectForKey:@"edit.disabledConversations"];
        NSMutableDictionary *disabled = [old isKindOfClass:NSDictionary.class] ? [old mutableCopy] : [NSMutableDictionary dictionary];
        NSString *key = DyyinEditScope(account, conversation); if (enabled) [disabled removeObjectForKey:key]; else disabled[key] = @YES;
        DyyinSet(@"edit.disabledConversations", disabled);
    }
}
NSDictionary *DyyinEditInfoSnapshot(id info) {
    if (!info) return nil;
    return @{@"edited": @([DyyinRead(info, @"isEdited") boolValue] || [DyyinRead(info, @"content_is_edited") boolValue]),
        @"editTime": @(DyyinMessageTimestamp(DyyinRead(info, @"editTime") ?: DyyinRead(info, @"content_edit_time"))),
        @"editCount": DyyinRead(info, @"editCount") ?: DyyinRead(info, @"content_edit_count") ?: @0,
        @"editor": DyyinIdentifier(DyyinRead(info, @"editUid") ?: DyyinRead(info, @"content_editor")) ?: @""};
}
static NSDictionary *DyyinEditImmutable(id value) {
    if (![value isKindOfClass:NSDictionary.class] || ![NSJSONSerialization isValidJSONObject:value]) return nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
    if (data.length > 1024 * 1024) return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}
static void DyyinEditBind(sqlite3_stmt *statement, int index, NSString *value) { sqlite3_bind_text(statement, index, (value ?: @"").UTF8String, -1, SQLITE_TRANSIENT); }
static NSDictionary *DyyinEditDecode(sqlite3_stmt *statement, int index) {
    const void *bytes = sqlite3_column_blob(statement, index); int size = sqlite3_column_bytes(statement, index);
    if (!bytes || size <= 0) return nil;
    id result = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:bytes length:(NSUInteger)size] options:0 error:nil];
    return [result isKindOfClass:NSDictionary.class] ? result : nil;
}
static void DyyinEditNotify(void) {
    static BOOL queued;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (queued) return; queued = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            queued = NO; [NSNotificationCenter.defaultCenter postNotificationName:DyyinEditHistoryChangedNotification object:nil];
        });
    });
}
@interface DyyinEditStoreV103 : NSObject
@property(nonatomic) sqlite3 *database;
@property(nonatomic, strong) dispatch_queue_t queue;
@property(nonatomic, strong) NSHashTable<DyyinEditBindingV103 *> *bindings;
@property(atomic, copy) NSString *status;
@property(nonatomic) NSTimeInterval lastMaintenance;
+ (instancetype)shared;
- (void)observe:(id)message content:(NSDictionary *)content info:(NSDictionary *)info observedAt:(NSTimeInterval)observedAt account:(NSString *)eventAccount recalled:(BOOL)recalled;
- (NSDictionary *)recordForKey:(NSString *)key account:(NSString *)account;
- (void)remove:(NSString *)account conversation:(NSString *)conversation key:(NSString *)key;
- (void)maintenance;
@end
@implementation DyyinEditStoreV103
+ (instancetype)shared { static DyyinEditStoreV103 *store; static dispatch_once_t once; dispatch_once(&once, ^{ store = [self new]; }); return store; }
- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("com.dyyin.edit-history", DISPATCH_QUEUE_SERIAL); _bindings = [NSHashTable weakObjectsHashTable];
        _status = @"正在准备编辑历史"; dispatch_async(_queue, ^{ [self open]; });
    } return self;
}
- (void)open {
    NSURL *root = DyyinArchiveDirectory(@"EditHistory");
    if (!root) { self.status = @"编辑历史目录不可写"; return; }
    NSString *path = [root URLByAppendingPathComponent:@"history.sqlite"].path;
    sqlite3 *db = NULL;
    if (sqlite3_open_v2(path.UTF8String, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX, NULL) != SQLITE_OK) { if (db) sqlite3_close(db); self.status = @"编辑历史数据库暂不可用"; return; }
    sqlite3_busy_timeout(db, 1500);
    const char *schema = "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA secure_delete=ON;"
        "CREATE TABLE IF NOT EXISTS edits(key TEXT PRIMARY KEY,account TEXT NOT NULL,conversation TEXT NOT NULL,server_id TEXT NOT NULL,created REAL NOT NULL,seen REAL NOT NULL,edited_at REAL NOT NULL,changes INTEGER NOT NULL,payload BLOB NOT NULL);"
        "CREATE INDEX IF NOT EXISTS edit_conversation ON edits(account,conversation,edited_at);"
        "CREATE INDEX IF NOT EXISTS edit_server ON edits(account,conversation,server_id);"
        "CREATE TABLE IF NOT EXISTS forgotten(key TEXT PRIMARY KEY,account TEXT NOT NULL);"
        "CREATE TRIGGER IF NOT EXISTS reject_deleted_edit BEFORE INSERT ON edits WHEN EXISTS(SELECT 1 FROM forgotten WHERE key=NEW.key) BEGIN SELECT RAISE(IGNORE); END;";
    if (sqlite3_exec(db, schema, NULL, NULL, NULL) != SQLITE_OK) { sqlite3_close(db); self.status = @"编辑历史初始化失败"; return; }
    self.database = db;
    [NSFileManager.defaultManager setAttributes:@{NSFileProtectionKey: NSFileProtectionCompleteUntilFirstUserAuthentication} ofItemAtPath:path error:nil];
    self.status = @"本机保存 · 按账号与会话隔离"; [self maintenance];
}
- (NSDictionary *)recordForKey:(NSString *)key account:(NSString *)account {
    sqlite3_stmt *statement = NULL; NSDictionary *record = nil;
    if (self.database && key.length && sqlite3_prepare_v2(self.database, "SELECT payload FROM edits WHERE key=? AND account=?", -1, &statement, NULL) == SQLITE_OK) {
        DyyinEditBind(statement, 1, key); DyyinEditBind(statement, 2, account);
        if (sqlite3_step(statement) == SQLITE_ROW) record = DyyinEditDecode(statement, 0);
    }
    sqlite3_finalize(statement); return record;
}
- (void)publish:(NSDictionary *)record identity:(NSDictionary *)identity {
    for (DyyinEditBindingV103 *binding in self.bindings.allObjects) {
        NSDictionary *bound = binding.identity;
        if (![bound[@"account"] isEqual:identity[@"account"]] || ![bound[@"conversation"] isEqual:identity[@"conversation"]]) continue;
        if ([bound[@"key"] isEqual:identity[@"key"]] || ([bound[@"serverID"] length] && ![bound[@"serverID"] isEqual:@"0"] && [bound[@"serverID"] isEqual:identity[@"serverID"]])) binding.record = record;
    }
}
- (void)observe:(id)message content:(NSDictionary *)content info:(NSDictionary *)info observedAt:(NSTimeInterval)observedAt account:(NSString *)eventAccount recalled:(BOOL)recalled {
    if (!self.database || !DyyinEditCaptureEnabled()) return;
    BOOL capturedEvent = info != nil && content != nil;
    DyyinEditBindingV103 *binding = DyyinEditBindingFor(message);
    NSDictionary *identity = DyyinMessageIdentity(message); if (!identity) return;
    NSString *account = identity[@"account"], *conversation = identity[@"conversation"], *sender = identity[@"sender"];
    if ((eventAccount.length && ![eventAccount isEqual:account]) || ![account isEqual:DyyinCurrentAccountID()] || !DyyinEditAllowed(account, conversation) || !sender.length || [sender isEqual:@"0"] || [sender isEqual:account]) return;
    binding.identity = identity; [self.bindings addObject:binding];
    NSString *key = identity[@"key"];
    NSDictionary *prior = [self recordForKey:key account:account];
    sqlite3_stmt *statement = NULL;
    if (!prior && [identity[@"serverID"] length] && ![identity[@"serverID"] isEqual:@"0"] && sqlite3_prepare_v2(self.database, "SELECT payload FROM edits WHERE account=? AND conversation=? AND server_id=? LIMIT 1", -1, &statement, NULL) == SQLITE_OK) {
        DyyinEditBind(statement, 1, account); DyyinEditBind(statement, 2, conversation); DyyinEditBind(statement, 3, identity[@"serverID"]);
        if (sqlite3_step(statement) == SQLITE_ROW) prior = DyyinEditDecode(statement, 0);
    }
    sqlite3_finalize(statement); statement = NULL;
    if (prior) key = prior[@"key"];
    BOOL forgotten = NO;
    if (sqlite3_prepare_v2(self.database, "SELECT 1 FROM forgotten WHERE key=? AND account=?", -1, &statement, NULL) == SQLITE_OK) {
        DyyinEditBind(statement, 1, key); DyyinEditBind(statement, 2, account); forgotten = sqlite3_step(statement) == SQLITE_ROW;
    }
    sqlite3_finalize(statement); if (forgotten) { binding.record = nil; return; }
    BOOL newlyBound = !binding.record && [prior[@"changes"] unsignedIntegerValue] > 0;
    binding.record = prior;
    // 没有取到编辑元数据时，这是首次填充而非一次版本
    // 事件。正文与元数据一起读取；绝不把旧正文配上更晚的元数据。
    if (!info) {
        content = DyyinEditImmutable(DyyinRead(message, @"content"));
        info = DyyinEditInfoSnapshot(DyyinRead(message, @"editInfo"));
    } else if (!content) {
        if (newlyBound) DyyinEditNotify(); return;
    }
    if (!info) {
        id synced = DyyinRead(message, @"syncedExt");
        id encoded = [synced isKindOfClass:NSDictionary.class] ? synced[@"s:edit_info"] : nil;
        if ([encoded isKindOfClass:NSString.class]) encoded = [NSJSONSerialization JSONObjectWithData:[encoded dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        info = DyyinEditInfoSnapshot(encoded);
    }
    NSMutableDictionary *event = [identity mutableCopy]; event[@"key"] = key;
    [event addEntriesFromDictionary:info ?: @{}]; event[@"content"] = content ?: @{};
    event[@"observedAt"] = @(observedAt); event[@"recalled"] = @(recalled);
    [event addEntriesFromDictionary:objc_getAssociatedObject(message, &kDyyinEditContext) ?: @{}];
    NSDictionary *senderProfile = DyyinProfileFromUser(DyyinRead(message, @"senderProfile"));
    if ([senderProfile[@"uid"] length] && ![senderProfile[@"uid"] isEqual:sender]) senderProfile = @{};
    if (![event[@"senderName"] length] && [senderProfile[@"name"] length]) event[@"senderName"] = senderProfile[@"name"];
    if (![event[@"senderAvatar"] length] && [senderProfile[@"avatar"] length]) event[@"senderAvatar"] = senderProfile[@"avatar"];
    NSDictionary *merged = DyyinMergeEditRecord(prior, event);
    if (!merged || merged == prior || [merged isEqual:prior]) { if (newlyBound) DyyinEditNotify(); return; }
    NSData *data = [NSJSONSerialization dataWithJSONObject:merged options:0 error:nil]; if (!data) return;
    const char *save = "INSERT INTO edits(key,account,conversation,server_id,created,seen,edited_at,changes,payload) VALUES(?,?,?,?,?,?,?,?,?) ON CONFLICT(key) DO UPDATE SET server_id=excluded.server_id,seen=excluded.seen,edited_at=excluded.edited_at,changes=excluded.changes,payload=excluded.payload";
    statement = NULL; BOOL saved = NO;
    if (sqlite3_prepare_v2(self.database, save, -1, &statement, NULL) == SQLITE_OK) {
        DyyinEditBind(statement, 1, key); DyyinEditBind(statement, 2, account); DyyinEditBind(statement, 3, conversation); DyyinEditBind(statement, 4, identity[@"serverID"]);
        sqlite3_bind_double(statement, 5, [merged[@"createdAt"] doubleValue]); sqlite3_bind_double(statement, 6, [event[@"observedAt"] doubleValue]);
        sqlite3_bind_double(statement, 7, [merged[@"lastEditAt"] doubleValue]); sqlite3_bind_int64(statement, 8, [merged[@"changes"] longLongValue]);
        sqlite3_bind_blob(statement, 9, data.bytes, (int)data.length, SQLITE_TRANSIENT); saved = sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(self.database) > 0;
    }
    sqlite3_finalize(statement);
    if (!saved) { self.status = @"编辑历史保存失败，请检查剩余空间"; return; }
    [self publish:merged identity:identity]; binding.record = merged;
    if ([merged[@"changes"] unsignedIntegerValue]) DyyinEditNotify();
    if (DyyinEditShouldNotify(prior != nil, capturedEvent, [prior[@"changes"] longLongValue], [merged[@"changes"] longLongValue])) {
        NSMutableDictionary *notice = [NSMutableDictionary dictionary];
        for (NSString *field in @[@"key", @"account", @"conversation", @"senderName", @"senderAvatar", @"conversationName", @"summary", @"changes"]) if (merged[field]) notice[field] = merged[field];
        notice[@"noticeKind"] = @"edit";
        NSDictionary *version = [merged[@"versions"] lastObject];
        notice[@"noticeVersion"] = [NSString stringWithFormat:@"%@|%@|%@", merged[@"changes"], version[@"editTime"], version[@"observedAt"]];
        NSDictionary *savedNotice = [notice copy];
        dispatch_async(dispatch_get_main_queue(), ^{ [NSNotificationCenter.defaultCenter postNotificationName:DyyinEditDetectedNotification object:nil userInfo:@{@"record": savedNotice}]; });
    }
    if (NSDate.date.timeIntervalSince1970 - self.lastMaintenance > 60) [self maintenance];
}
- (void)remove:(NSString *)account conversation:(NSString *)conversation key:(NSString *)key {
    if (!account.length) return;
    dispatch_async(self.queue, ^{
        if (!self.database) return;
        const char *select = "SELECT key FROM edits WHERE account=? AND (?='' OR conversation=?) AND (?='' OR key=?)";
        sqlite3_stmt *statement = NULL; NSMutableSet *keys = [NSMutableSet set];
        BOOL ok = sqlite3_exec(self.database, "BEGIN IMMEDIATE", NULL, NULL, NULL) == SQLITE_OK;
        if (ok) ok = sqlite3_prepare_v2(self.database, select, -1, &statement, NULL) == SQLITE_OK;
        if (ok) {
            DyyinEditBind(statement, 1, account); DyyinEditBind(statement, 2, conversation); DyyinEditBind(statement, 3, conversation); DyyinEditBind(statement, 4, key); DyyinEditBind(statement, 5, key);
            int step; while ((step = sqlite3_step(statement)) == SQLITE_ROW) [keys addObject:[NSString stringWithUTF8String:(const char *)sqlite3_column_text(statement, 0)]];
            ok = step == SQLITE_DONE;
        }
        sqlite3_finalize(statement);
        for (NSString *recordKey in keys) {
            if (!ok) break; statement = NULL;
            ok = sqlite3_prepare_v2(self.database, "INSERT OR IGNORE INTO forgotten(key,account) VALUES(?,?)", -1, &statement, NULL) == SQLITE_OK;
            if (ok) { DyyinEditBind(statement, 1, recordKey); DyyinEditBind(statement, 2, account); ok = sqlite3_step(statement) == SQLITE_DONE; }
            sqlite3_finalize(statement); statement = NULL;
            if (ok) ok = sqlite3_prepare_v2(self.database, "DELETE FROM edits WHERE key=? AND account=?", -1, &statement, NULL) == SQLITE_OK;
            if (ok) { DyyinEditBind(statement, 1, recordKey); DyyinEditBind(statement, 2, account); ok = sqlite3_step(statement) == SQLITE_DONE; }
            sqlite3_finalize(statement);
        }
        if (ok) ok = sqlite3_exec(self.database, "COMMIT", NULL, NULL, NULL) == SQLITE_OK;
        if (!ok) sqlite3_exec(self.database, "ROLLBACK", NULL, NULL, NULL);
        if (ok) for (DyyinEditBindingV103 *binding in self.bindings.allObjects) if ([keys containsObject:binding.record[@"key"]]) binding.record = nil;
        DyyinEditNotify(); dispatch_async(dispatch_get_main_queue(), ^{ if (ok) DyyinSuccessToast(@"编辑历史已删除"); else DyyinToast(@"删除失败，请重试"); });
    });
}
- (void)maintenance {
    if (!self.database) return; self.lastMaintenance = NSDate.date.timeIntervalSince1970;
    double days = MAX(0, DyyinNumber(@"edit.retentionDays")); long long limit = MAX(0, DyyinNumber(@"edit.maxRecords"));
    sqlite3_stmt *statement = NULL; BOOL changed = NO;
    if (days > 0 && sqlite3_prepare_v2(self.database, "DELETE FROM edits WHERE CASE WHEN changes>0 THEN edited_at ELSE seen END<?", -1, &statement, NULL) == SQLITE_OK) {
        sqlite3_bind_double(statement, 1, self.lastMaintenance - days * 86400); changed = sqlite3_step(statement) == SQLITE_DONE && sqlite3_changes(self.database) > 0;
    }
    sqlite3_finalize(statement); statement = NULL;
    if (limit > 0 && sqlite3_prepare_v2(self.database, "DELETE FROM edits WHERE key IN (SELECT key FROM (SELECT key,ROW_NUMBER() OVER(PARTITION BY account ORDER BY changes>0 DESC,edited_at DESC,seen DESC) AS rn FROM edits) WHERE rn>?)", -1, &statement, NULL) == SQLITE_OK) {
        sqlite3_bind_int64(statement, 1, limit); if (sqlite3_step(statement) == SQLITE_DONE) changed |= sqlite3_changes(self.database) > 0;
    }
    sqlite3_finalize(statement);
    if (changed) {
        for (DyyinEditBindingV103 *binding in self.bindings.allObjects) binding.record = [self recordForKey:binding.record[@"key"] account:binding.identity[@"account"]];
        DyyinEditNotify();
    }
}
@end

void DyyinObserveEditedMessage(id message, NSDictionary *content, NSDictionary *editInfo) {
    if (!message || !DyyinEditCaptureEnabled()) return;
    NSDictionary *snapshot = DyyinEditImmutable(content), *info = [editInfo copy];
    DyyinEditStoreV103 *store = [DyyinEditStoreV103 shared];
    NSTimeInterval observedAt = NSDate.date.timeIntervalSince1970;
    NSUInteger accountGeneration = 0; NSString *currentAccount = DyyinAccountScopeCaptureKnownID(&accountGeneration);
    NSString *account = ((DyyinEditBindingV103 *)objc_getAssociatedObject(message, &kDyyinEditState)).identity[@"account"] ?: currentAccount;
    BOOL recalled = DyyinMessageWasRecalled(message);
    dispatch_async(store.queue, ^{ @autoreleasepool {
        if (DyyinAccountScopeMatches(account,accountGeneration)) [store observe:message content:snapshot info:info observedAt:observedAt account:account recalled:recalled];
    } });
}
void DyyinObserveEditContext(id viewModel) {
    if (!viewModel || !DyyinEditCaptureEnabled()) return;
    NSString *account = DyyinCurrentAccountID(); NSUInteger accountGeneration = DyyinAccountScopeGeneration();
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!DyyinAccountScopeMatches(account,accountGeneration)) return;
        id message = DyyinRead(viewModel, @"iesMessage"); if (!message) return;
        id presentation = DyyinRead(viewModel, @"message");
        NSDictionary *sender = DyyinProfileFromUser(DyyinRead(presentation, @"fromUser"));
        NSString *uid = DyyinIdentifier(DyyinRead(message, @"sender"));
        NSMutableDictionary *context = [NSMutableDictionary dictionary];
        if ([sender[@"uid"] isEqual:uid]) {
            if ([sender[@"name"] length]) context[@"senderName"] = sender[@"name"];
            if ([sender[@"avatar"] length]) context[@"senderAvatar"] = sender[@"avatar"];
        }
        id conversation = DyyinRead(viewModel, @"conversation");
        BOOL group = !DyyinRead(conversation, @"peerUser") && ![DyyinIdentifier(DyyinRead(conversation, @"peerUserID")) length];
        NSString *name = DyyinIdentifier(DyyinRead(conversation, @"name"));
        if (name.length) context[@"conversationName"] = name; context[@"group"] = @(group);
        objc_setAssociatedObject(message, &kDyyinEditContext, context, OBJC_ASSOCIATION_RETAIN);
        DyyinObserveEditedMessage(message, nil, nil);
    });
}
NSDictionary *DyyinEditRecordForMessage(id message) {
    DyyinEditBindingV103 *binding = objc_getAssociatedObject(message, &kDyyinEditState);
    NSDictionary *record = binding.record;
    return [record[@"account"] isEqual:DyyinCurrentAccountID()] && DyyinEditAllowed(record[@"account"], record[@"conversation"]) && [record[@"changes"] unsignedIntegerValue] ? record : nil;
}
void DyyinEditWithBackupRead(void (^action)(void)) { if(action) dispatch_sync([DyyinEditStoreV103 shared].queue,action); }
void DyyinClearEditHistory(void) { [[DyyinEditStoreV103 shared] remove:DyyinCurrentAccountID() conversation:nil key:nil]; }
void DyyinEditHistoryMaintenance(void) { DyyinEditStoreV103 *store = [DyyinEditStoreV103 shared]; dispatch_async(store.queue, ^{ [store maintenance]; }); }
NSString *DyyinEditHistoryStatus(void) { return [DyyinEditStoreV103 shared].status; }
void DyyinInstallEditHistory(void) {
    atomic_store_explicit(&DyyinEditSwitch, DyyinBool(@"edit.enabled"), memory_order_relaxed);
    [DyyinEditStoreV103 shared]; static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            atomic_store_explicit(&DyyinEditSwitch, DyyinBool(@"edit.enabled"), memory_order_relaxed);
            NSString *key = note.userInfo[@"key"];
            if (!key.length || [key hasPrefix:@"edit."]) { DyyinEditHistoryMaintenance(); DyyinEditNotify(); }
        }];
    });
}

static NSString *DyyinEditDate(double time) {
    if (time <= 0) return @"未知";
    NSDateFormatter *format = [NSDateFormatter new]; format.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    format.dateFormat = @"yyyy-MM-dd HH:mm:ss"; format.timeZone = NSTimeZone.localTimeZone;
    return [format stringFromDate:[NSDate dateWithTimeIntervalSince1970:time]];
}
static NSString *DyyinEditVersionText(NSDictionary *version) { return [version[@"text"] length] ? version[@"text"] : (version[@"summary"] ?: @"未取得可显示的内容"); }
@interface DyyinEditHistoryControllerV103 : UITableViewController <UISearchResultsUpdating>
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) NSString *conversation;
@property(nonatomic, copy) NSString *messageKey;
@property(nonatomic, copy) NSDictionary *detail;
@property(nonatomic, copy) NSArray *rows;
@property(nonatomic, copy) NSArray *filtered;
@property(nonatomic, strong) UISearchController *search;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL loading;
@property(nonatomic) BOOL more;
- (void)reload;
@end
@implementation DyyinEditHistoryControllerV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; DyyinStyleController(self);
    self.title = self.messageKey.length ? @"消息编辑历史" : (self.conversation.length ? @"此会话的编辑历史" : @"编辑历史 · 会话");
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 120; self.tableView.backgroundColor = DyyinBackground();
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    if (!self.messageKey.length) {
        self.search = [[UISearchController alloc] initWithSearchResultsController:nil]; self.search.obscuresBackgroundDuringPresentation = NO;
        self.search.searchResultsUpdater = self; self.search.searchBar.placeholder = self.conversation.length ? @"搜索已加载的原文与编辑版本" : @"搜索会话";
        self.navigationItem.searchController = self.search; self.definesPresentationContext = YES;
    }
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"trash"] style:UIBarButtonItemStylePlain target:self action:@selector(deleteCurrent)];
    self.refreshControl = [UIRefreshControl new]; [self.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    for (NSNotificationName name in @[DyyinEditHistoryChangedNotification, UIApplicationDidBecomeActiveNotification, DyyinAccountScopeChangedNotification]) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:name object:nil];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; DyyinStyleController(self); [self reload]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)reload {
    self.rows = @[]; self.detail = nil; self.more = NO; self.loading = NO; self.generation++;
    if (![self.account isEqual:DyyinCurrentAccountID()]) { [self applyFilter]; [self.refreshControl endRefreshing]; return; }
    [self loadMore];
}
- (void)loadMore {
    if (self.loading || ![self.account isEqual:DyyinCurrentAccountID()]) return;
    self.loading = YES; NSUInteger generation = ++self.generation, offset = self.rows.count;
    NSString *account = self.account, *conversation = self.conversation, *key = self.messageKey;
    DyyinEditStoreV103 *store = [DyyinEditStoreV103 shared]; __weak typeof(self) weakSelf = self;
    dispatch_async(store.queue, ^{
        NSMutableArray *rows = [NSMutableArray array]; NSDictionary *detail = nil; sqlite3_stmt *statement = NULL;
        if (key.length) {
            detail = [store recordForKey:key account:account];
            if ([detail[@"conversation"] isEqual:conversation]) [rows addObjectsFromArray:detail[@"versions"] ?: @[]]; else detail = nil;
        } else if (conversation.length) {
            const char *sql = "SELECT payload FROM edits WHERE account=? AND conversation=? AND changes>0 ORDER BY edited_at DESC,key DESC LIMIT 100 OFFSET ?";
            if (store.database && sqlite3_prepare_v2(store.database, sql, -1, &statement, NULL) == SQLITE_OK) {
                DyyinEditBind(statement, 1, account); DyyinEditBind(statement, 2, conversation); sqlite3_bind_int64(statement, 3, offset);
                while (sqlite3_step(statement) == SQLITE_ROW) { NSDictionary *record = DyyinEditDecode(statement, 0); if (record) [rows addObject:record]; }
            }
        } else {
            const char *sql = "SELECT conversation,COUNT(*),SUM(changes),MAX(edited_at),payload FROM edits WHERE account=? AND changes>0 GROUP BY conversation ORDER BY MAX(edited_at) DESC";
            if (store.database && sqlite3_prepare_v2(store.database, sql, -1, &statement, NULL) == SQLITE_OK) {
                DyyinEditBind(statement, 1, account);
                while (sqlite3_step(statement) == SQLITE_ROW) {
                    NSDictionary *record = DyyinEditDecode(statement, 4); if (!record) continue;
                    NSString *name = [record[@"conversationName"] length] ? record[@"conversationName"] : ([record[@"senderName"] length] ? record[@"senderName"] : @"未命名会话");
                    [rows addObject:@{@"conversation": [NSString stringWithUTF8String:(const char *)sqlite3_column_text(statement, 0)], @"name": name,
                        @"sender": record[@"sender"] ?: @"", @"group": record[@"group"] ?: @NO, @"messages": @(sqlite3_column_int64(statement, 1)), @"changes": @(sqlite3_column_int64(statement, 2)),
                        @"time": @(sqlite3_column_double(statement, 3)), @"summary": record[@"summary"] ?: @""}];
                }
            }
        }
        sqlite3_finalize(statement);
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) self = weakSelf; if (!self || generation != self.generation || ![account isEqual:DyyinCurrentAccountID()]) return;
            self.loading = NO; self.detail = detail; self.rows = [self.rows ?: @[] arrayByAddingObjectsFromArray:rows];
            self.more = !key.length && conversation.length && rows.count == 100;
            [self.refreshControl endRefreshing]; [self applyFilter];
        });
    });
}
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController { [self applyFilter]; }
- (void)applyFilter {
    NSString *query = [self.search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *filtered = [NSMutableArray array];
    for (NSDictionary *row in self.rows) {
        NSMutableString *text = [NSMutableString stringWithFormat:@"%@ %@ %@", row[@"name"] ?: @"", row[@"senderName"] ?: @"", row[@"summary"] ?: @""];
        for (NSDictionary *version in row[@"versions"]) [text appendFormat:@" %@", DyyinEditVersionText(version)];
        if (!query.length || [text localizedCaseInsensitiveContainsString:query]) [filtered addObject:row];
    }
    self.filtered = filtered;
    if (!filtered.count) {
        UILabel *empty = [UILabel new]; empty.numberOfLines = 0; empty.textAlignment = NSTextAlignmentCenter; empty.textColor = UIColor.secondaryLabelColor;
        empty.text = ![self.account isEqual:DyyinCurrentAccountID()] ? @"账号已切换，请返回后重新打开。" : (query.length ? @"没有匹配的记录" : (self.messageKey.length ? @"这条消息的编辑历史已删除" : @"暂无编辑历史\n开启后收到的编辑版本会显示在这里"));
        self.tableView.backgroundView = empty;
    } else self.tableView.backgroundView = nil;
    [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.messageKey.length && self.detail ? 2 : 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.messageKey.length && self.detail && section == 0) return 1;
    return self.filtered.count + (self.more ? 1 : 0);
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (self.messageKey.length) return section == 0 ? @"消息与时间" : @"按收到的版本顺序";
    return [NSString stringWithFormat:self.conversation.length ? @"已加载 %lu 条编辑过的消息" : @"%lu 个会话", (unsigned long)self.filtered.count];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (self.messageKey.length && section == 0) return [self.detail[@"originalMissing"] boolValue] ? @"首次接收时消息已经编辑，未取得编辑前原文。" : @"发送时间是原消息时间；首次留存时间是本机开始记录的时间。";
    return @"仅记录启用后本机实际收到的版本。离线或应用被挂起期间的中间版本可能缺失；没有服务端编辑时间时显示本机发现时间。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = DyyinCardBackground(); cell.textLabel.textColor = UIColor.labelColor; cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody]; cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    cell.textLabel.numberOfLines = 0; cell.detailTextLabel.numberOfLines = 0; cell.textLabel.adjustsFontForContentSizeCategory = YES; cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    if (self.messageKey.length && self.detail && path.section == 0) {
        cell.textLabel.text = [NSString stringWithFormat:@"%@ · 已留存 %@ 次编辑", [self.detail[@"senderName"] length] ? self.detail[@"senderName"] : @"对方", self.detail[@"changes"]];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"原消息发送：%@\n首次留存：%@\n最近编辑 / 发现：%@", DyyinEditDate([self.detail[@"createdAt"] doubleValue]), DyyinEditDate([self.detail[@"firstObservedAt"] doubleValue]), DyyinEditDate([self.detail[@"lastEditAt"] doubleValue])];
        cell.selectionStyle = UITableViewCellSelectionStyleNone; return cell;
    }
    if ((NSUInteger)path.row >= self.filtered.count) { cell.textLabel.text = self.loading ? @"正在加载…" : @"加载更早的记录"; return cell; }
    NSDictionary *row = self.filtered[path.row];
    if (self.messageKey.length) {
        cell.textLabel.text = DyyinEditVersionText(row);
        BOOL edited = [row[@"edited"] boolValue]; NSString *label = edited ? [NSString stringWithFormat:@"编辑版本 %lu", (unsigned long)path.row + ([self.detail[@"originalMissing"] boolValue] ? 1 : 0)] : @"原始消息";
        if ((NSUInteger)path.row == self.filtered.count - 1) label = [label stringByAppendingString:@" · 最新已留存版本"];
        NSString *time = edited ? ([row[@"editTime"] doubleValue] > 0 ? [@"编辑时间：" stringByAppendingString:DyyinEditDate([row[@"editTime"] doubleValue])] : [@"发现时间：" stringByAppendingString:DyyinEditDate([row[@"observedAt"] doubleValue])]) : [@"发送时间：" stringByAppendingString:DyyinEditDate([self.detail[@"createdAt"] doubleValue])];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@\n%@\n本机接收：%@", label, time, DyyinEditDate([row[@"observedAt"] doubleValue])];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (self.conversation.length) {
        cell.textLabel.text = [NSString stringWithFormat:@"%@ · 留存 %@ 次编辑", [row[@"senderName"] length] ? row[@"senderName"] : @"对方", row[@"changes"]];
        NSString *original = [row[@"originalMissing"] boolValue] ? @"原文未取得" : DyyinEditVersionText([row[@"versions"] firstObject]);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"发送：%@\n最近编辑 / 发现：%@\n原文：%@\n最新：%@", DyyinEditDate([row[@"createdAt"] doubleValue]), DyyinEditDate([row[@"lastEditAt"] doubleValue]), original, DyyinEditVersionText([row[@"versions"] lastObject])];
        cell.detailTextLabel.numberOfLines = 6; cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.textLabel.text = row[@"name"];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ 条消息 · 留存 %@ 次编辑\n最近：%@\n%@", row[@"messages"], row[@"changes"], DyyinEditDate([row[@"time"] doubleValue]), row[@"summary"]];
        cell.detailTextLabel.numberOfLines = 4; cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if (![row[@"group"] boolValue] && [row[@"name"] isEqual:@"未命名会话"]) {
            __weak UITableViewCell *weakCell = cell; NSString *account = self.account;
            DyyinGetLocalUserProfile(account, row[@"sender"], ^(NSDictionary *profile) { if ([account isEqual:DyyinCurrentAccountID()] && [profile[@"name"] length]) weakCell.textLabel.text = profile[@"name"]; });
        }
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES]; if (![self.account isEqual:DyyinCurrentAccountID()]) return;
    if (self.messageKey.length) return;
    if ((NSUInteger)path.row >= self.filtered.count) { [self loadMore]; return; }
    NSDictionary *row = self.filtered[path.row];
    DyyinPresentEditHistory(self, self.conversation.length ? self.conversation : row[@"conversation"], self.conversation.length ? row[@"key"] : nil);
}
- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)path point:(CGPoint)point {
    if (!self.messageKey.length || path.section != 1 || (NSUInteger)path.row >= self.filtered.count) return nil;
    NSDictionary *version = self.filtered[path.row];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *suggested) {
        return [UIMenu menuWithTitle:@"" children:@[[UIAction actionWithTitle:@"复制这个版本" image:[UIImage systemImageNamed:@"doc.on.doc"] identifier:nil handler:^(__unused UIAction *action) {
            if (![self.account isEqual:DyyinCurrentAccountID()]) return; UIPasteboard.generalPasteboard.string = DyyinEditVersionText(version); DyyinSuccessToast(@"已复制");
        }]]];
    }];
}
- (void)deleteConversation:(NSString *)conversation key:(NSString *)key {
    NSString *account = self.account; if (![account isEqual:DyyinCurrentAccountID()]) return;
    NSString *title = key.length ? @"删除这条消息的编辑历史？" : (conversation.length ? @"删除此会话的编辑历史？" : @"清空当前账号的编辑历史？");
    DyyinConfirm(self, title, @"仅删除所选范围的本地编辑版本，无法恢复。", @"删除", YES, ^{ if ([account isEqual:DyyinCurrentAccountID()]) [[DyyinEditStoreV103 shared] remove:account conversation:conversation key:key]; });
}
- (void)deleteCurrent { [self deleteConversation:self.conversation key:self.messageKey]; }
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    if (self.messageKey.length || (NSUInteger)path.row >= self.filtered.count) return nil;
    NSDictionary *row = self.filtered[path.row]; __weak typeof(self) weakSelf = self;
    UIContextualAction *action = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"删除" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        done(NO); [weakSelf deleteConversation:weakSelf.conversation.length ? weakSelf.conversation : row[@"conversation"] key:weakSelf.conversation.length ? row[@"key"] : nil];
    }];
    UISwipeActionsConfiguration *config = [UISwipeActionsConfiguration configurationWithActions:@[action]]; config.performsFirstActionWithFullSwipe = NO; return config;
}
@end
void DyyinPresentEditHistory(UIViewController *source, NSString *conversation, NSString *messageKey) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinPresentEditHistory(source, conversation, messageKey); }); return; }
    DyyinEditHistoryControllerV103 *controller = [DyyinEditHistoryControllerV103 new]; controller.account = DyyinCurrentAccountID(); controller.conversation = conversation; controller.messageKey = messageKey;
    DyyinPresentController(source ?: DyyinTopController(), controller);
}
