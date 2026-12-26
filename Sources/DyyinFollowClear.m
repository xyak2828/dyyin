// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFollowClear.h"
#import "DyyinListNative.h"
#import "DyyinFollowClearPolicy.h"
#import "DyyinRadarStore.h"
#import <QuartzCore/QuartzCore.h>

static NSString *DyyinFollowText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSString *DyyinFollowUID(id user) { return DyyinListID(DyyinRead(user,@"userID")); }
static NSString *DyyinFollowRemark(id user) { NSString *alias=DyyinFollowText(DyyinRead(user,@"alias")); return alias.length ? alias : DyyinFollowText(DyyinRead(user,@"remarkName")); }
static BOOL DyyinFollowPluginSpecial(id user) {
    DyyinRadarStoreV103 *store=DyyinRadarStoreV103.shared;
    NSString *uid=DyyinFollowUID(user);
    return uid.length && [store.accountID isEqual:DyyinCurrentAccountID()] && [store target:uid]!=nil;
}
static BOOL DyyinFollowSpecial(id user) {
    return [DyyinRead(user,@"specialFollowStatus") longLongValue]>0 || DyyinFollowPluginSpecial(user);
}
@interface DyyinFollowJobV103 : NSObject
@property(nonatomic, copy) NSString *account, *message, *toastToken;
@property(nonatomic, strong) NSMutableArray *users;
@property(nonatomic, strong) NSMutableSet *seen, *cursors, *selected, *excluded, *uncertain;
@property(nonatomic, strong) NSArray *queue;
@property(nonatomic, strong) id manager;
@property(nonatomic, strong) DyyinListNativeRequestV103 *request;
@property(nonatomic, strong) NSDictionary *checkpoint;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, copy) dispatch_block_t changed;
@property(nonatomic) BOOL reading, removing, waiting, failed, more, excludeMutual, excludeSpecial, excludeRemark;
@property(nonatomic) NSUInteger generation, pages, completed;
@property(nonatomic) NSTimeInterval nextAt, waitingAt, removeStartedAt;
+ (instancetype)shared;
- (void)reset;
- (void)background;
- (void)settingsChanged;
- (void)releaseTransient;
- (void)render;
- (void)tick;
- (void)stop;
- (void)resume;
- (BOOL)protectedUser:(id)user;
- (void)startRemoval;
@end
@implementation DyyinFollowJobV103
+ (instancetype)shared { static DyyinFollowJobV103 *job; static dispatch_once_t once; dispatch_once(&once,^{ job=[self new];
    [NSNotificationCenter.defaultCenter addObserver:job selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:job selector:@selector(settingsChanged) name:DyyinPreferencesChangedNotification object:nil];
}); return job; }
- (NSString *)exclusionKey { return [@"listClear.followExcluded." stringByAppendingString:self.account ?: @""]; }
- (NSString *)uncertainKey { return [@"listClear.followUncertain." stringByAppendingString:self.account ?: @""]; }
- (void)saveExcluded {
    if ([self.account isEqual:DyyinCurrentAccountID()] && self.excluded.count<=10000) DyyinSet([self exclusionKey],self.excluded.allObjects);
}
- (void)saveUncertain {
    if (self.account.length && self.uncertain.count<=10000) DyyinSet([self uncertainKey],self.uncertain.allObjects);
}
- (void)background { if (self.reading || self.removing || self.waiting) [self stop]; }
- (void)settingsChanged {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self settingsChanged]; }); return; }
    if (self.removing && !DyyinBool(@"listClear.enabled")) [self stop];
}
- (void)releaseTransient {
    [self.timer invalidate]; self.timer=nil; self.queue=nil; self.manager=nil; self.checkpoint=nil;
    self.users=nil; self.seen=nil; self.cursors=nil; self.selected=nil; self.uncertain=nil; self.excluded=nil;
}
- (void)reset {
    [self stop]; [self releaseTransient]; self.account=DyyinCurrentAccountID(); self.users=[NSMutableArray new]; self.seen=[NSMutableSet new]; self.cursors=[NSMutableSet new]; self.selected=[NSMutableSet new]; self.uncertain=[NSMutableSet new];
    id stored=[DyyinPreferences() objectForKey:[self exclusionKey]]; self.excluded=[NSMutableSet new];
    id uncertain=[DyyinPreferences() objectForKey:[self uncertainKey]];
    if ([uncertain isKindOfClass:NSArray.class]) for (id value in uncertain) if (DyyinListID(value) && self.uncertain.count<10000) [self.uncertain addObject:value];
    if ([stored isKindOfClass:NSArray.class]) for (id value in stored) if (DyyinListID(value) && self.excluded.count<10000) [self.excluded addObject:value];
    self.excludeMutual=YES; self.excludeSpecial=YES; self.excludeRemark=NO;
    self.completed=0; self.pages=0; self.failed=NO; self.more=YES; self.reading=YES; self.waiting=NO; self.checkpoint=nil;
    self.manager=[NSClassFromString(@"AWEUserFollowingManager") new]; self.message=@"正在读取当前账号的关注…";
    if (!self.account.length || !DyyinListMethod(self.manager,@"fetchUserFollowingWithCompletion:","v","@")) { self.reading=NO; self.failed=YES; self.message=@"当前账号或关注读取接口不可用"; }
    self.nextAt=CACurrentMediaTime(); __weak typeof(self) weakSelf=self;
    self.timer=[NSTimer timerWithTimeInterval:DYYIN_FOLLOW_CLEAR_POLL_INTERVAL repeats:YES block:^(__unused NSTimer *t){ [weakSelf tick]; }];
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes]; [self render]; [self tick];
}
- (void)render {
    if (self.removing && self.toastToken) {
        __weak typeof(self) weakSelf=self;
        DyyinShowProgressToast(@"listClear",self.toastToken,[NSString stringWithFormat:@"取消关注 %lu/%lu · %@",(unsigned long)self.completed,(unsigned long)self.queue.count,self.message ?: @""],^{ [weakSelf stop]; });
    }
    if (self.changed) self.changed();
}
- (BOOL)protectedUser:(id)user {
    NSString *uid=DyyinFollowUID(user);
    return !uid || [self.uncertain containsObject:uid] || DyyinFollowProtected([DyyinRead(user,@"followStatus") longLongValue],[DyyinRead(user,@"followerStatus") longLongValue],
        DyyinFollowSpecial(user),[DyyinRead(user,@"closeFriendsStatus") longLongValue],DyyinFollowRemark(user).length>0,
        self.excludeMutual,self.excludeSpecial,self.excludeRemark,[self.excluded containsObject:uid]);
}
- (void)stop {
    if (self.removing && self.waiting && self.request && self.completed<self.queue.count) { [self.uncertain addObject:DyyinFollowUID(self.queue[self.completed])]; [self saveUncertain]; }
    self.generation++; [self.request cancel]; self.request=nil; self.reading=NO; self.removing=NO; self.waiting=NO;
    [self.timer invalidate]; self.timer=nil; DyyinListRelease(self);
    if (self.toastToken) DyyinFinishProgressToast(@"listClear",self.toastToken,[NSString stringWithFormat:@"已停止 · 已确认取消关注 %lu 人%@",(unsigned long)self.completed,self.uncertain.count ? @"，在途结果请刷新核对" : @""],NO);
    self.toastToken=nil; self.queue=nil; self.message=@"已停止，已完成的操作保留"; [self render];
    if (!self.changed) [self releaseTransient];
}
- (void)tick {
    if (![self.account isEqual:DyyinCurrentAccountID()]) {
        [self stop]; [self.users removeAllObjects]; [self.selected removeAllObjects]; self.failed=YES; self.message=@"账号已切换，请重新进入"; [self render]; return;
    }
    if (UIApplication.sharedApplication.applicationState==UIApplicationStateBackground || (self.removing && !DyyinBool(@"listClear.enabled"))) { [self stop]; return; }
    if (DyyinListVerificationVisible()) { self.message=@"请完成抖音验证，进度已保留"; self.nextAt=CACurrentMediaTime()+3; self.waitingAt=CACurrentMediaTime(); [self render]; return; }
    if (self.waiting) { if (CACurrentMediaTime()-self.waitingAt>=30) { self.message=@"仍在等待官方回执，不会重复提交"; [self render]; } return; }
    if (self.failed || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || CACurrentMediaTime()<self.nextAt) return;
    if (self.removing) [self removeNext]; else if (self.reading && self.more) [self readPage];
}
- (void)resume {
    if (self.waiting || self.removing || !self.more || ![self.account isEqual:DyyinCurrentAccountID()]) return;
    if (self.checkpoint) self.manager=[NSClassFromString(@"AWEUserFollowingManager") new];
    for (NSString *key in self.checkpoint) { id value=self.checkpoint[key];
        if (!DyyinWrite(self.manager,key,value==NSNull.null ? nil : value)) { self.message=@"读取位置无法恢复，请重新读取"; [self render]; return; }
    }
    self.failed=NO; self.reading=YES; self.nextAt=CACurrentMediaTime()+3;
    if (!self.timer) { __weak typeof(self) weakSelf=self; self.timer=[NSTimer timerWithTimeInterval:DYYIN_FOLLOW_CLEAR_POLL_INTERVAL repeats:YES block:^(__unused NSTimer *t){ [weakSelf tick]; }]; [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes]; }
    self.message=@"准备继续读取"; [self render];
}
- (void)readPage {
    self.waiting=YES; self.waitingAt=CACurrentMediaTime(); NSUInteger generation=++self.generation;
    NSMutableDictionary *checkpoint=[NSMutableDictionary new];
    for (NSString *key in @[@"minTime",@"maxTime",@"hasMore"]) { id value=DyyinRead(self.manager,key); checkpoint[key]=value ?: NSNull.null; } self.checkpoint=checkpoint;
    __weak typeof(self) weakSelf=self; id manager=self.manager;
    self.request=[DyyinListNativeRequestV103 account:self.account target:nil model:NSClassFromString(@"AWEUserFollowingResponse") invoke:^{
        ((void (*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"fetchUserFollowingWithCompletion:"),^{ });
    } completion:^(id response,NSError *error) {
        DyyinFollowJobV103 *job=weakSelf; if (!job || job.generation!=generation) return;
        job.waiting=NO; job.request=nil;
        NSArray *users=DyyinRead(response,@"userList"); id more=DyyinRead(response,@"hasMore");
        NSString *responseUser=DyyinListID(DyyinRead(response,@"userID"));
        if (error || ![users isKindOfClass:NSArray.class] || ![more isKindOfClass:NSNumber.class] || (responseUser && ![responseUser isEqual:job.account])) {
            job.failed=YES; job.reading=NO; job.message=DyyinListVerificationVisible() ? @"检测到抖音验证，读取已暂停；完成验证后可继续，已读用户保留" : @"关注列表读取请求未成功，已读用户保留；请检查网络后重试"; [job render]; return;
        }
        for (id user in users) {
            NSString *uid=DyyinFollowUID(user);
            if (!uid || [uid isEqual:job.account] || [job.seen containsObject:uid] || job.users.count>=10000) continue;
            if (![user isKindOfClass:NSClassFromString(@"AWEUserModel")]) continue;
            [job.seen addObject:uid]; [job.users addObject:user];
        }
        NSString *cursor=[NSString stringWithFormat:@"%@/%@",DyyinIdentifier(DyyinRead(response,@"minTime")) ?: @"",DyyinIdentifier(DyyinRead(response,@"maxTime")) ?: @""];
        job.more=[more boolValue]; job.pages++;
        if (job.more && ([cursor isEqual:@"/"] || [job.cursors containsObject:cursor] || job.pages>=500 || job.users.count>=10000)) {
            job.failed=YES; job.reading=NO; job.message=@"后续分页暂未完成，可筛选已读取用户";
        } else {
            [job.cursors addObject:cursor]; job.checkpoint=nil; job.reading=job.more;
            if (!job.more) { for (NSString *uid in job.uncertain.allObjects) if (![job.seen containsObject:uid]) [job.uncertain removeObject:uid]; [job saveUncertain]; }
            job.message=job.more ? [NSString stringWithFormat:@"已读取 %lu 人，继续读取中…",(unsigned long)job.users.count] : [NSString stringWithFormat:@"已读取 %lu 人，默认保留互关、特别关注及密友",(unsigned long)job.users.count];
        }
        job.nextAt=CACurrentMediaTime()+(job.pages%10==0 ? 8 : 1.5); [job render];
    }]; [self render];
}
- (void)startRemoval {
    if (self.waiting || self.reading || self.removing || ![self.account isEqual:DyyinCurrentAccountID()]) return;
    NSMutableArray *queue=[NSMutableArray new]; for (id user in self.users) if ([self.selected containsObject:DyyinFollowUID(user)] && ![self protectedUser:user]) [queue addObject:user];
    if (!queue.count) return;
    if (!DyyinListAcquire(self)) { DyyinToast(@"已有其他清理任务，请先完成或停止"); return; }
    self.queue=queue; self.more=NO; self.checkpoint=nil; self.completed=0; self.removing=YES; self.failed=NO; self.nextAt=CACurrentMediaTime(); self.toastToken=NSUUID.UUID.UUIDString;
    DyyinSet(@"listClear.enabled",@YES);
    __weak typeof(self) weakSelf=self;
    DyyinBeginProgressToast(@"listClear",self.toastToken,@"准备取消选中用户的关注",^{ [weakSelf stop]; });
    if (!self.timer) { self.timer=[NSTimer timerWithTimeInterval:DYYIN_FOLLOW_CLEAR_POLL_INTERVAL repeats:YES block:^(__unused NSTimer *t){ [weakSelf tick]; }]; [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes]; }
    [self tick];
}
- (void)removeNext {
    if (self.completed>=self.queue.count) {
        self.removing=NO; DyyinListRelease(self); self.message=[NSString stringWithFormat:@"已确认取消关注 %lu 人",(unsigned long)self.completed];
        DyyinFinishProgressToast(@"listClear",self.toastToken,self.message,YES); self.toastToken=nil;
        [self.timer invalidate]; self.timer=nil; self.queue=nil; self.manager=nil; self.checkpoint=nil; [self render];
        if (!self.changed) [self releaseTransient]; return;
    }
    id user=self.queue[self.completed]; NSString *uid=DyyinFollowUID(user);
    if ([self protectedUser:user]) { [self stop]; self.message=@"选择或排除条件已变化，请重新确认"; [self render]; return; }
    Class service=NSClassFromString(@"AWEConcernRelation"); id context=[NSClassFromString(@"AWEUserRelationContext") new];
    if (!DyyinListMethod(service,@"unfollow:completion:","v","@@") || !DyyinWrite(context,@"user",user)) { [self stop]; self.message=@"当前版本取消关注接口不可用"; [self render]; return; }
    DyyinWrite(context,@"needFakeFollow",@NO);
    self.removeStartedAt=CACurrentMediaTime(); self.waiting=YES; self.waitingAt=self.removeStartedAt; NSUInteger generation=++self.generation; __weak typeof(self) weakSelf=self;
    self.message=@"等待官方确认";
    self.request=[DyyinListNativeRequestV103 account:self.account target:uid model:NSClassFromString(@"AWEUserFollowResponseModel") invoke:^{
        ((void (*)(id,SEL,id,id))objc_msgSend)(service,NSSelectorFromString(@"unfollow:completion:"),context,^{ });
    } completion:^(id response,NSError *error) {
        DyyinFollowJobV103 *job=weakSelf; if (!job || job.generation!=generation) return;
        job.waiting=NO; job.request=nil;
        id status=DyyinRead(response,@"statusCode"), relation=DyyinRead(response,@"followStatus");
        BOOL verified=DyyinFollowReceipt(error!=nil,[status isKindOfClass:NSNumber.class],[status longLongValue],[relation isKindOfClass:NSNumber.class],[relation longLongValue]);
        if (!verified) { [job.uncertain addObject:uid]; [job saveUncertain]; [job stop]; job.message=@"本次结果未确认，已停止；请刷新关注列表核对"; [job render]; return; }
        [job.selected removeObject:uid]; [job.users removeObjectIdenticalTo:user]; [job.uncertain removeObject:uid]; [job saveUncertain]; job.completed++;
        NSTimeInterval completedAt=CACurrentMediaTime();
        job.message=@"已确认，按节奏继续";
        job.nextAt=completedAt+DyyinFollowClearDelay(job.completed,completedAt-job.removeStartedAt); [job render];
    }]; [self render];
}
@end

@interface DyyinFollowViewControllerV103 : UIViewController <UITableViewDataSource,UITableViewDelegate,UISearchResultsUpdating>
@property(nonatomic, strong) DyyinFollowJobV103 *job;
@property(nonatomic, strong) UITableView *table;
@property(nonatomic, strong) UISearchController *search;
@property(nonatomic, strong) UISegmentedControl *scope;
@property(nonatomic, strong) UIActivityIndicatorView *spinner;
@property(nonatomic, strong) UILabel *status, *count;
@property(nonatomic, strong) UIButton *clearButton;
@property(nonatomic, strong) NSArray *visible;
@end
@implementation DyyinFollowViewControllerV103
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"关注用户清理"; DyyinStyleController(self); self.job=DyyinFollowJobV103.shared;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"筛选" style:UIBarButtonItemStylePlain target:self action:@selector(options)];
    self.search=[[UISearchController alloc] initWithSearchResultsController:nil]; self.search.searchResultsUpdater=self; self.search.obscuresBackgroundDuringPresentation=NO;
    self.search.searchBar.placeholder=@"搜索已读取用户的昵称、备注或抖音号"; self.navigationItem.searchController=self.search; self.navigationItem.hidesSearchBarWhenScrolling=NO; self.definesPresentationContext=YES;
    self.scope=[[UISegmentedControl alloc] initWithItems:@[@"全部",@"待清理",@"已排除",@"特别关注"]]; self.scope.selectedSegmentIndex=0; [self.scope addTarget:self action:@selector(render) forControlEvents:UIControlEventValueChanged];
    self.status=[UILabel new]; self.status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]; self.status.textColor=UIColor.secondaryLabelColor; self.status.numberOfLines=0;
    self.table=[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain]; self.table.backgroundColor=DyyinBackground(); self.table.dataSource=self; self.table.delegate=self;
    self.table.rowHeight=UITableViewAutomaticDimension; self.table.estimatedRowHeight=76; self.table.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;
    self.count=[UILabel new]; self.count.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]; self.count.textAlignment=NSTextAlignmentCenter; self.count.textColor=UIColor.secondaryLabelColor;
    self.clearButton=[UIButton buttonWithType:UIButtonTypeSystem]; self.clearButton.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; self.clearButton.backgroundColor=DyyinAccent(); [self.clearButton setTitleColor:DyyinAccentForeground() forState:UIControlStateNormal]; self.clearButton.layer.cornerRadius=14; [self.clearButton addTarget:self action:@selector(confirmClear) forControlEvents:UIControlEventTouchUpInside];
    self.spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge]; self.spinner.color=DyyinAccent();
    for (UIView *view in @[self.scope,self.status,self.table,self.count,self.clearButton,self.spinner]) { view.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:view]; }
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.scope.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],[self.scope.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],[self.scope.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [self.status.topAnchor constraintEqualToAnchor:self.scope.bottomAnchor constant:10],[self.status.leadingAnchor constraintEqualToAnchor:self.scope.leadingAnchor],[self.status.trailingAnchor constraintEqualToAnchor:self.scope.trailingAnchor],
        [self.table.topAnchor constraintEqualToAnchor:self.status.bottomAnchor constant:8],[self.table.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],[self.table.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [self.clearButton.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],[self.clearButton.leadingAnchor constraintEqualToAnchor:self.scope.leadingAnchor],[self.clearButton.trailingAnchor constraintEqualToAnchor:self.scope.trailingAnchor],[self.clearButton.heightAnchor constraintGreaterThanOrEqualToConstant:50],
        [self.count.bottomAnchor constraintEqualToAnchor:self.clearButton.topAnchor constant:-8],[self.count.leadingAnchor constraintEqualToAnchor:self.scope.leadingAnchor],[self.count.trailingAnchor constraintEqualToAnchor:self.scope.trailingAnchor], [self.table.bottomAnchor constraintEqualToAnchor:self.count.topAnchor constant:-8],
        [self.spinner.centerXAnchor constraintEqualToAnchor:self.table.centerXAnchor],[self.spinner.centerYAnchor constraintEqualToAnchor:self.table.centerYAnchor]]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(render) name:DyyinRadarStoreChanged object:nil];
    __weak typeof(self) weakSelf=self; self.job.changed=^{ [weakSelf render]; };
    if (self.job.account && ![self.job.account isEqual:DyyinCurrentAccountID()]) { [self.job stop]; [self.job releaseTransient]; }
    if (!self.job.removing && !self.job.users.count) [self.job reset]; else [self render];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isMovingFromParentViewController || self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        self.job.changed=nil;
        if (!self.job.removing) { [self.job stop]; [self.job releaseTransient]; }
    }
}
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController { [self render]; }
- (void)render {
    if (!self.isViewLoaded) return;
    NSString *query=[self.search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *visible=[NSMutableArray new]; NSUInteger selected=0,excluded=0;
    for (id user in self.job.users) {
        NSString *uid=DyyinFollowUID(user); BOOL protected=[self.job protectedUser:user],chosen=[self.job.selected containsObject:uid] && !protected;
        if (chosen) selected++; if (protected) excluded++;
        if (!DyyinFollowVisible((unsigned)self.scope.selectedSegmentIndex,chosen,protected,DyyinFollowSpecial(user))) continue;
        NSString *text=[NSString stringWithFormat:@"%@ %@ %@ %@",DyyinFollowText(DyyinRead(user,@"nickname")),DyyinFollowRemark(user),DyyinFollowText(DyyinRead(user,@"uniqueIDForShow")),DyyinFollowText(DyyinRead(user,@"shortID"))];
        if (query.length && [text rangeOfString:query options:NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch].location==NSNotFound) continue;
        [visible addObject:user];
    }
    self.visible=visible; self.status.text=self.job.message;
    self.navigationItem.rightBarButtonItem.title=self.job.removing ? @"停止" : @"筛选";
    self.count.text=[NSString stringWithFormat:@"已读 %lu · 排除 %lu · 选中 %lu",(unsigned long)self.job.users.count,(unsigned long)excluded,(unsigned long)selected];
    [self.clearButton setTitle:self.job.removing ? @"停止本次清理" : [NSString stringWithFormat:@"取消关注 %lu 人",(unsigned long)selected] forState:UIControlStateNormal];
    self.clearButton.enabled=self.job.removing || (selected>0 && !self.job.reading && !self.job.waiting);
    self.clearButton.alpha=self.clearButton.enabled ? 1 : .45;
    if (!self.job.users.count && self.job.reading) [self.spinner startAnimating]; else [self.spinner stopAnimating];
    if (!self.visible.count && !self.job.reading) {
        UILabel *empty=[UILabel new]; empty.text=self.job.users.count ? @"没有符合筛选条件的用户" : @"暂无可显示的关注用户";
        empty.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; empty.textColor=UIColor.secondaryLabelColor; empty.textAlignment=NSTextAlignmentCenter; empty.numberOfLines=0;
        self.table.backgroundView=empty;
    } else self.table.backgroundView=nil;
    [self.table reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.visible.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:@"follow"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"follow"];
    id user=self.visible[indexPath.row]; NSString *uid=DyyinFollowUID(user),*nickname=DyyinFollowText(DyyinRead(user,@"nickname")),*remark=DyyinFollowRemark(user);
    cell.backgroundColor=DyyinCardBackground(); cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; cell.textLabel.numberOfLines=2; cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]; cell.detailTextLabel.numberOfLines=0;
    cell.textLabel.text=remark.length ? [NSString stringWithFormat:@"%@ · %@",remark,nickname] : (nickname.length ? nickname : @"未命名用户");
    NSString *handle=DyyinFollowText(DyyinRead(user,@"uniqueIDForShow")); if (!handle.length) handle=DyyinFollowText(DyyinRead(user,@"shortID"));
    BOOL protected=[self.job protectedUser:user]; BOOL chosen=[self.job.selected containsObject:uid] && !protected;
    long long follow=[DyyinRead(user,@"followStatus") longLongValue], follower=[DyyinRead(user,@"followerStatus") longLongValue];
    NSString *relation=follow==2 && follower==1 ? @"互关好友" : follow==2 ? @"关系待核对" : @"已关注";
    if (DyyinFollowSpecial(user)) relation=[relation stringByAppendingString:DyyinFollowPluginSpecial(user) ? @" · 抖音功能优化特别关注" : @" · 特别关注"];
    if ([DyyinRead(user,@"closeFriendsStatus") longLongValue]>0) relation=[relation stringByAppendingString:@" · 密友"];
    cell.detailTextLabel.text=[NSString stringWithFormat:@"%@%@ · %@ · %@",handle.length ? @"抖音号 " : @"",handle,relation,[self.job.uncertain containsObject:uid] ? @"结果待核对" : protected ? @"已排除" : chosen ? @"待清理" : @"未选择"];
    cell.detailTextLabel.textColor=UIColor.secondaryLabelColor; cell.textLabel.textColor=UIColor.labelColor;
    cell.imageView.image=DyyinMenuIcon(protected ? @"shield.lefthalf.filled" : chosen ? @"checkmark.circle.fill" : @"circle"); cell.imageView.tintColor=protected ? UIColor.secondaryLabelColor : DyyinAccent();
    cell.accessoryType=UITableViewCellAccessoryNone; cell.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",cell.textLabel.text,cell.detailTextLabel.text];
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES]; if (self.job.removing) return;
    id user=self.visible[indexPath.row]; NSString *uid=DyyinFollowUID(user);
    if ([self.job protectedUser:user]) { DyyinToast(@"此用户已排除，可左滑移出排除列表或在筛选中调整规则"); return; }
    if ([self.job.selected containsObject:uid]) [self.job.selected removeObject:uid]; else [self.job.selected addObject:uid]; [self render];
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.job.removing) return nil; id user=self.visible[indexPath.row]; NSString *uid=DyyinFollowUID(user); BOOL excluded=[self.job.excluded containsObject:uid];
    __weak typeof(self) weakSelf=self;
    UIContextualAction *action=[UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:excluded ? @"移出排除" : @"加入排除" handler:^(__unused UIContextualAction *a,__unused UIView *v,void (^done)(BOOL)) {
        DyyinFollowViewControllerV103 *c=weakSelf;
        if (c && !c.job.removing && [c.job.account isEqual:DyyinCurrentAccountID()]) {
            if (excluded) [c.job.excluded removeObject:uid]; else { [c.job.excluded addObject:uid]; [c.job.selected removeObject:uid]; }
            [c.job saveExcluded]; [c render];
        }
        done(YES);
    }]; action.backgroundColor=DyyinAccent(); UISwipeActionsConfiguration *config=[UISwipeActionsConfiguration configurationWithActions:@[action]]; config.performsFirstActionWithFullSwipe=NO; return config;
}
- (void)options {
    if (self.job.removing) { [self.job stop]; return; }
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"筛选与选择" message:@"批量选择只作用于当前筛选和搜索结果。特别关注含抖音及抖音功能优化名单，默认保留；仅查看筛选不会解除排除保护。手动排除按账号保存。" preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *titles=@[@"排除互关好友",@"排除特别关注及密友",@"排除有备注用户"];
    NSArray *keys=@[@"excludeMutual",@"excludeSpecial",@"excludeRemark"];
    for (NSUInteger i=0;i<keys.count;i++) {
        NSString *key=keys[i]; BOOL on=[[self.job valueForKey:key] boolValue];
        [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@ %@",on ? @"✓" : @"○",titles[i]] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a){ [self.job setValue:@(!on) forKey:key]; [self render]; }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"选中当前结果（排除项除外）" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a){ for (id user in self.visible) if (![self.job protectedUser:user]) [self.job.selected addObject:DyyinFollowUID(user)]; [self render]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消选择当前结果" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a){ for (id user in self.visible) [self.job.selected removeObject:DyyinFollowUID(user)]; [self render]; }]];
    if (self.job.reading) [sheet addAction:[UIAlertAction actionWithTitle:@"停止读取，使用已读用户" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a){ [self.job stop]; }]];
    else if (self.job.more && !self.job.waiting) [sheet addAction:[UIAlertAction actionWithTitle:@"继续读取" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a){ [self.job resume]; }]];
    if (self.job.uncertain.count && !self.job.reading) [sheet addAction:[UIAlertAction actionWithTitle:@"已在抖音核对后解除结果保护" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a){
        DyyinConfirm(self,@"解除待核对保护？",@"请先在抖音刷新关注列表，确认这些用户的关注状态。解除保护后可重新选择操作。",@"解除保护",YES,^{ [self.job.uncertain removeAllObjects]; [self.job saveUncertain]; [self render]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.barButtonItem=self.navigationItem.rightBarButtonItem; DyyinStyleController(sheet); [self presentViewController:sheet animated:YES completion:nil];
}
- (void)confirmClear {
    if (self.job.removing) { [self.job stop]; return; }
    NSUInteger count=0; for (id user in self.job.users) if ([self.job.selected containsObject:DyyinFollowUID(user)] && ![self.job protectedUser:user]) count++;
    if (!count || self.job.reading || self.job.waiting) return;
    NSString *account=self.job.account; NSUInteger generation=self.job.generation;
    DyyinConfirm(self,@"取消选中用户的关注？",[NSString stringWithFormat:@"将取消关注 %lu 人，排除列表中的用户保留。此操作不能一键撤销。只处理本次已读取并选中的用户。\n\n可以在抖音内切换页面；退后台、切账号会停止。遇到验证请先完成官方验证，未确认的结果不会重复提交。",(unsigned long)count],@"确认取消关注",YES,^{
        if ([account isEqual:DyyinCurrentAccountID()] && generation==self.job.generation) [self.job startRemoval];
    });
}
@end
UIViewController *DyyinFollowClearController(void) { return [DyyinFollowViewControllerV103 new]; }
BOOL DyyinFollowClearActive(void) { return DyyinFollowJobV103.shared.removing; }
void DyyinFollowClearStop(void) { [DyyinFollowJobV103.shared stop]; }
