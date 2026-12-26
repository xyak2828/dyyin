// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansLibraryUI.h"
#import "DyyinFansLibrary.h"
#import "DyyinFansService.h"
#import "DyyinFansRowCell.h"
#import "DyyinFansPresentationModel.h"
#import "DyyinRadarUI.h"
#import "DyyinRadarApi.h"
#import "DyyinAccountScope.h"

@interface DyyinFansBatchEditorV103 : UIViewController
@property(nonatomic,strong) UITextView *input;
@property(nonatomic,strong) UISegmentedControl *inputMode;
@property(nonatomic,copy) void (^submit)(NSArray *);
@end
@implementation DyyinFansBatchEditorV103
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"批量添加主播"; DyyinStyleController(self);
    self.view.backgroundColor=DyyinBackground();
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"添加" style:UIBarButtonItemStyleDone target:self action:@selector(add)];
    self.inputMode=[[UISegmentedControl alloc] initWithItems:@[@"抖音号 / 链接",@"用户 UID"]];
    self.inputMode.selectedSegmentIndex=0; self.inputMode.translatesAutoresizingMaskIntoConstraints=NO;
    self.inputMode.accessibilityLabel=@"批量添加的输入类型";
    UILabel *hint=DyyinRadarLabel(@"一行一个，支持抖音号、用户 UID 或主页链接。纯数字请先选对应类型；混合输入可写 UID:123。\n查询并核对到资料后添加，返回主播库预览并保存。",14,UIFontWeightRegular);
    hint.textColor=UIColor.secondaryLabelColor; hint.translatesAutoresizingMaskIntoConstraints=NO;
    self.input=[UITextView new]; self.input.translatesAutoresizingMaskIntoConstraints=NO;
    self.input.backgroundColor=DyyinCardBackground(); self.input.textColor=UIColor.labelColor;
    self.input.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; self.input.adjustsFontForContentSizeCategory=YES;
    self.input.autocorrectionType=UITextAutocorrectionTypeNo; self.input.autocapitalizationType=UITextAutocapitalizationTypeNone;
    self.input.textContainerInset=UIEdgeInsetsMake(16,12,16,12); self.input.layer.cornerRadius=16;
    self.input.accessibilityLabel=@"主播抖音号、用户 UID 或主页链接，一行一个";
    [self.view addSubview:self.inputMode]; [self.view addSubview:hint]; [self.view addSubview:self.input];
    [NSLayoutConstraint activateConstraints:@[
        [hint.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:20],
        [hint.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [self.inputMode.leadingAnchor constraintEqualToAnchor:hint.leadingAnchor],
        [self.inputMode.trailingAnchor constraintEqualToAnchor:hint.trailingAnchor],
        [self.inputMode.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:18],
        [self.inputMode.heightAnchor constraintGreaterThanOrEqualToConstant:32],
        [hint.topAnchor constraintEqualToAnchor:self.inputMode.bottomAnchor constant:14],
        [self.input.topAnchor constraintEqualToAnchor:hint.bottomAnchor constant:16],
        [self.input.leadingAnchor constraintEqualToAnchor:hint.leadingAnchor],
        [self.input.trailingAnchor constraintEqualToAnchor:hint.trailingAnchor],
        [self.input.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-20]]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillChangeFrameNotification object:nil];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)keyboard:(NSNotification *)notification {
    CGRect frame=[self.view convertRect:[notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] fromView:nil];
    CGFloat overlap=MAX(0,CGRectGetMaxY(self.input.frame)-CGRectGetMinY(frame));
    self.input.contentInset=UIEdgeInsetsMake(0,0,overlap,0); self.input.scrollIndicatorInsets=self.input.contentInset;
}
- (void)add {
    NSError *error=nil; NSArray *items=DyyinFansBatchInputsWithMode(self.input.text,self.inputMode.selectedSegmentIndex,&error);
    if (!items) { DyyinToast(error.localizedDescription); return; }
    [self.view endEditing:YES]; if (self.submit) self.submit(items);
    [self.navigationController popViewControllerAnimated:YES];
}
@end

@interface DyyinFansLibraryEditorV103 : UITableViewController <UISearchResultsUpdating>
@property(nonatomic,copy) NSString *account,*networkOwner,*busyKind,*progressToken,*status;
@property(nonatomic) NSUInteger accountGeneration,generation,index,added,duplicates,failed;
@property(nonatomic) NSUInteger batchNext,batchInFlight,batchDone;
@property(nonatomic) BOOL batchDegraded;
@property(nonatomic,strong) NSMutableDictionary *batchRetries;
@property(nonatomic) BOOL invalidated,appeared,dirty,selecting,reordering;
@property(nonatomic) NSInteger sortMode;
@property(nonatomic,strong) NSMutableSet<NSString *> *selectedIDs;
@property(nonatomic,copy) NSArray<NSString *> *originalOrder;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *draft;
@property(nonatomic,copy) NSArray<NSDictionary *> *visible,*queue;
@property(nonatomic,strong) NSMutableSet *seenInputs;
@property(nonatomic,strong) NSMutableArray<NSString *> *failures;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *failedItems;
@property(nonatomic,strong) DyyinFansServiceV103 *service;
@property(nonatomic,strong) UISearchController *search;
@end
@implementation DyyinFansLibraryEditorV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"主播库"; DyyinStyleController(self);
    self.account=DyyinCurrentAccountID() ?: @""; self.accountGeneration=DyyinAccountScopeGeneration();
    self.networkOwner=[@"fans-library-" stringByAppendingString:NSUUID.UUID.UUIDString];
    self.service=[DyyinFansServiceV103 new]; self.draft=[DyyinFansLibraryEntries(self.account) mutableCopy];
    self.selectedIDs=[NSMutableSet set]; self.originalOrder=[self.draft valueForKey:@"id"] ?: @[];
    self.tableView.rowHeight=UITableViewAutomaticDimension; self.tableView.estimatedRowHeight=90;
    self.tableView.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.backgroundColor=DyyinBackground(); self.tableView.separatorInset=UIEdgeInsetsMake(0,76,0,16);
    [self.tableView registerClass:DyyinFansRowCellV103.class forCellReuseIdentifier:@"anchor"];
    self.tableView.allowsMultipleSelectionDuringEditing=YES;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    self.search=[[UISearchController alloc] initWithSearchResultsController:nil]; self.search.searchResultsUpdater=self;
    self.search.obscuresBackgroundDuringPresentation=NO; self.search.searchBar.placeholder=@"搜索库内昵称、抖音号或 UID";

    self.search.hidesNavigationBarDuringPresentation=NO;
    self.search.searchBar.searchBarStyle=UISearchBarStyleMinimal;
    self.search.searchBar.frame=CGRectMake(0,0,CGRectGetWidth(self.tableView.bounds),56);
    self.search.searchBar.autoresizingMask=UIViewAutoresizingFlexibleWidth;
    self.tableView.tableHeaderView=self.search.searchBar; self.definesPresentationContext=YES;
    self.status=@"修改后点击保存；返回放弃本次修改";
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged) name:DyyinAccountScopeChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pause) name:UIApplicationWillResignActiveNotification object:nil];
    [self rebuild];
}
- (void)dealloc {
    [self.service cancel]; [[DyyinRadarNetworkV103 shared] cancelOwner:self.networkOwner];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (BOOL)current {
    return !self.invalidated && [self.account isEqual:DyyinCurrentAccountID() ?: @""] && self.accountGeneration==DyyinAccountScopeGeneration();
}
- (void)accountChanged {
    if ([self current]) return;
    self.invalidated=YES; [self stop]; self.draft=[NSMutableArray new]; self.selecting=NO; self.reordering=NO; [self.selectedIDs removeAllObjects]; [self.tableView setEditing:NO animated:NO];
    self.status=@"账号已变化，请返回后重新打开主播库"; self.navigationItem.rightBarButtonItem.enabled=NO; [self rebuild];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated]; if (self.appeared) return; self.appeared=YES;
    if ([self current] && self.account.length) [self refreshProfiles];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isMovingFromParentViewController || self.navigationController.isBeingDismissed) [self stop];
}
- (NSString *)batchOwner { return [@"fans-library-batch-" stringByAppendingString:self.networkOwner ?: @""]; }
- (void)stop {
    self.generation++; [self.service cancel]; [[DyyinRadarNetworkV103 shared] cancelOwner:self.networkOwner];
    [[DyyinRadarNetworkV103 shared] cancelOwner:[self batchOwner]]; self.batchInFlight=0;
    if (self.progressToken) DyyinDismissProgressToast(@"fans-library",self.progressToken);
    self.progressToken=nil; self.busyKind=nil; self.queue=nil;
}
- (void)pause {
    if (!self.busyKind) return;
    BOOL batch=[self.busyKind isEqual:@"batch"]; [self stop];
    self.status=batch ? [NSString stringWithFormat:@"已暂停，已添加 %lu 位；可继续编辑并保存",(unsigned long)self.added] : @"资料更新已暂停，已有资料继续保留";
    [self rebuild]; [self updateStatus];
}
- (void)rebuild {
    self.visible=DyyinFansFilterLibrary(self.draft,self.search.searchBar.text);
    [UIView performWithoutAnimation:^{ [self.tableView reloadData]; }];
    if (self.selecting) [self applyNativeSelection];
}
- (void)applyNativeSelection {
    for (NSUInteger i=0;i<self.visible.count;i++) {
        NSIndexPath *path=[NSIndexPath indexPathForRow:(NSInteger)i inSection:1];
        if ([self.selectedIDs containsObject:self.visible[i][@"id"]]) [self.tableView selectRowAtIndexPath:path animated:NO scrollPosition:UITableViewScrollPositionNone];
        else [self.tableView deselectRowAtIndexPath:path animated:NO];
    }
}
- (NSString *)sortModeName {
    return @[@"默认顺序",@"昵称 A→Z",@"消费等级高→低",@"抖音号 A→Z",@"自定义顺序"][MIN(MAX(self.sortMode,(NSInteger)0),(NSInteger)4)];
}
- (void)refreshManageSection {
    [UIView performWithoutAnimation:^{ [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone]; }];
    if (self.selecting) [self applyNativeSelection];
}
- (void)enterSelecting {
    if (!self.draft.count) { DyyinToast(@"主播库为空，没有可删除的主播"); return; }
    if (self.busyKind) [self pause];
    self.reordering=NO; self.selecting=YES; [self.selectedIDs removeAllObjects];
    self.tableView.allowsMultipleSelectionDuringEditing=YES;
    [self.tableView setEditing:YES animated:YES]; [self rebuild];
}
- (void)exitSelecting {
    self.selecting=NO; [self.selectedIDs removeAllObjects];
    [self.tableView setEditing:NO animated:YES]; [self rebuild];
}
- (void)enterReordering {
    if (self.draft.count<2) { DyyinToast(@"主播不足两位，无需排序"); return; }
    if (self.search.searchBar.text.length) { DyyinToast(@"搜索状态下不能拖动排序，请先清空搜索"); return; }
    if (self.busyKind) [self pause];
    self.selecting=NO; [self.selectedIDs removeAllObjects]; self.reordering=YES;
    self.tableView.allowsMultipleSelectionDuringEditing=NO;
    [self.tableView setEditing:YES animated:YES]; [self rebuild];
    DyyinToast(@"长按右侧把手拖动主播调整顺序，保存后生效");
}
- (void)exitReordering {
    self.reordering=NO; [self.tableView setEditing:NO animated:YES]; [self rebuild];
}
- (void)confirmDeleteSelected {
    NSUInteger count=self.selectedIDs.count;
    if (!count) { DyyinToast(@"先点选要删除的主播"); return; }
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"删除所选 %lu 位主播？",(unsigned long)count] message:@"只从编辑列表中移除，点击右上角保存后才生效；保存前返回可放弃本次修改。" preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle=DyyinInterfaceStyle(); alert.view.tintColor=DyyinAccent(); __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"删除 %lu 位",(unsigned long)count] style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        DyyinFansLibraryEditorV103 *self=weakSelf; if (!self || ![self current]) return;
        NSSet *ids=[self.selectedIDs copy];
        [self.draft filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *entry,NSDictionary *bindings) { return ![ids containsObject:entry[@"id"]]; }]];
        self.dirty=YES; [self exitSelecting];
        DyyinToast([NSString stringWithFormat:@"已移除 %lu 位，保存后生效",(unsigned long)count]);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)confirmRestoreDefault {
    NSArray *defaults=DyyinFansLibraryDefaultEntries(self.account);
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"恢复默认主播库？" message:[NSString stringWithFormat:@"将用内置默认主播库（%lu 位）替换当前编辑列表，点击右上角保存后才生效；保存前返回可放弃本次修改。",(unsigned long)defaults.count] preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle=DyyinInterfaceStyle(); alert.view.tintColor=DyyinAccent(); __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认库" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        DyyinFansLibraryEditorV103 *self=weakSelf; if (!self || ![self current]) return;
        if (self.busyKind) [self pause];
        self.draft=[defaults mutableCopy]; self.originalOrder=[self.draft valueForKey:@"id"] ?: @[]; self.sortMode=0; self.dirty=YES;
        [self rebuild]; DyyinToast(@"已恢复默认库，保存后生效");
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)applySortMode:(NSInteger)mode {
    NSMutableDictionary *position=[NSMutableDictionary dictionary];
    for (NSUInteger i=0;i<self.draft.count;i++) position[self.draft[i][@"id"] ?: @""]=@(i);
    NSDictionary *original=nil;
    if (mode==0) { NSMutableDictionary *map=[NSMutableDictionary dictionary]; for (NSUInteger i=0;i<self.originalOrder.count;i++) map[self.originalOrder[i]]=@(i); original=map; }
    NSArray *sorted=[self.draft sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSComparisonResult result=NSOrderedSame;
        if (mode==0) {
            NSInteger pa=original[a[@"id"]] ? [original[a[@"id"]] integerValue] : (NSInteger)self.originalOrder.count+[position[a[@"id"]] integerValue];
            NSInteger pb=original[b[@"id"]] ? [original[b[@"id"]] integerValue] : (NSInteger)self.originalOrder.count+[position[b[@"id"]] integerValue];
            result=pa<pb ? NSOrderedAscending : pa>pb ? NSOrderedDescending : NSOrderedSame;
        } else if (mode==1) {
            result=[(a[@"name"] ?: @"") localizedStandardCompare:(b[@"name"] ?: @"")];
        } else if (mode==2) {
            NSInteger la=[a[@"payLevel"] isKindOfClass:NSNumber.class] ? [a[@"payLevel"] integerValue] : -1;
            NSInteger lb=[b[@"payLevel"] isKindOfClass:NSNumber.class] ? [b[@"payLevel"] integerValue] : -1;
            if (la!=lb) result=la>lb ? NSOrderedAscending : NSOrderedDescending;
            else result=[(a[@"name"] ?: @"") localizedStandardCompare:(b[@"name"] ?: @"")];
        } else if (mode==3) {
            NSString *ha=[(a[@"handle"] ?: @"") lowercaseString], *hb=[(b[@"handle"] ?: @"") lowercaseString];
            if (!ha.length || !hb.length) result=ha.length==hb.length ? NSOrderedSame : ha.length ? NSOrderedAscending : NSOrderedDescending;
            else result=[ha localizedStandardCompare:hb];
        }
        if (result==NSOrderedSame) {
            NSInteger pa=[position[a[@"id"]] integerValue], pb=[position[b[@"id"]] integerValue];
            result=pa<pb ? NSOrderedAscending : pa>pb ? NSOrderedDescending : NSOrderedSame;
        }
        return result;
    }];
    self.draft=[sorted mutableCopy]; self.sortMode=mode; self.dirty=YES; [self rebuild];
    DyyinToast([NSString stringWithFormat:@"已按%@排列，保存后生效",[self sortModeName]]);
}
- (void)showSortOptions:(UIView *)source {
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"主播排序" message:@"也可以点「自定义排序」拖动主播行手动调整顺序。排序只改编辑列表，保存后生效。" preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.overrideUserInterfaceStyle=DyyinInterfaceStyle(); sheet.view.tintColor=DyyinAccent(); __weak typeof(self) weakSelf=self;
    NSArray *names=@[@"默认顺序",@"昵称 A→Z",@"消费等级高→低",@"抖音号 A→Z"];
    for (NSInteger mode=0;mode<4;mode++) {
        NSString *title=self.sortMode==mode ? [names[mode] stringByAppendingString:@" ✓"] : names[mode];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { [weakSelf applySortMode:mode]; }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView=source; sheet.popoverPresentationController.sourceRect=source.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    if (self.reordering && self.search.searchBar.text.length) { self.reordering=NO; [self.tableView setEditing:NO animated:NO]; DyyinToast(@"搜索状态下不能拖动排序，已退出自定义排序"); }
    [self rebuild];
}
- (void)updateStatus {
    if (self.selecting || self.reordering) return;
    UITableViewCell *cell=[self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    if (cell) {
        UIListContentConfiguration *content=[UIListContentConfiguration subtitleCellConfiguration];
        content.text=self.busyKind ? @"停止当前任务" : @"更新主播资料";
        content.secondaryText=self.busyKind ? self.status : @"复用缓存，按顺序补充头像与昵称";
        content.textProperties.color=DyyinAccent(); content.secondaryTextProperties.numberOfLines=0; cell.contentConfiguration=content;
    }
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section==0 ? (self.selecting ? 4 : self.reordering ? 2 : 6) : MAX((NSUInteger)1,self.visible.count); }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section==0 ? (self.selecting ? [NSString stringWithFormat:@"批量删除 · 已选 %lu 位",(unsigned long)self.selectedIDs.count] : self.reordering ? @"自定义排序" : @"编辑与预览") : [NSString stringWithFormat:@"主播列表 · %lu 位",(unsigned long)self.draft.count];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section==0) {
        if (self.selecting) return @"点按主播行勾选或取消；全选只选当前搜索可见的主播。删除只改编辑列表，保存后生效，返回放弃修改。";
        if (self.reordering) return @"拖动主播行右侧把手调整顺序；搜索状态下不能拖动。顺序保存后生效，返回放弃修改。";
        return @"批量添加支持抖音号、用户 UID 或主页链接，一行一个。点按主播可暂停查询或移除，向左滑也可移除；也可批量删除、恢复默认库、拖动自定义排序。保存后生效，返回放弃修改。";
    }
    return @"首次补齐资料后复用缓存；滚动与搜索不会重新查询主播资料。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section==0) {
        if (self.selecting) {
            switch (path.row) {
                case 0: return DyyinRadarCell(@"全选",[NSString stringWithFormat:@"选中当前可见的 %lu 位主播",(unsigned long)self.visible.count],@"checkmark.circle",NO);
                case 1: return DyyinRadarCell(@"反选",@"当前可见主播的选中状态取反",@"arrow.left.arrow.right.circle",NO);
                case 2: return DyyinRadarCell([NSString stringWithFormat:@"删除所选（%lu）",(unsigned long)self.selectedIDs.count],@"删除前会再次确认，保存后生效",@"trash",NO);
                default: return DyyinRadarCell(@"完成",@"退出批量删除，不删除已勾选主播",@"checkmark.circle.fill",NO);
            }
        }
        if (self.reordering) return path.row==0 ? DyyinRadarCell(@"完成排序",@"退出拖动排序，顺序保存后生效",@"checkmark.circle.fill",NO) : DyyinRadarCell(@"排序方式",[NSString stringWithFormat:@"当前：%@",[self sortModeName]],@"arrow.up.arrow.down.circle",YES);
        switch (path.row) {
            case 0: return DyyinRadarCell(@"批量添加主播",@"抖音号、用户 UID 或链接 · 一行一个",@"person.badge.plus",YES);
            case 1: return DyyinRadarCell(self.busyKind ? @"停止当前任务" : @"更新主播资料",self.busyKind ? self.status : @"复用缓存，补充头像、抖音昵称与抖音号",@"arrow.clockwise",NO);
            case 2: return DyyinRadarCell(@"批量删除",@"多选主播后一次删除，保存后生效",@"checkmark.circle",YES);
            case 3: return DyyinRadarCell(@"恢复默认库",@"用内置默认主播库替换当前列表",@"arrow.uturn.backward.circle",YES);
            case 4: return DyyinRadarCell(@"自定义排序",@"拖动主播行手动调整顺序，保存后生效",@"line.3.horizontal",YES);
            default: return DyyinRadarCell(@"排序方式",[NSString stringWithFormat:@"当前：%@",[self sortModeName]],@"arrow.up.arrow.down.circle",YES);
        }
    }
    if (!self.visible.count) return DyyinRadarCell(self.draft.count ? @"没有匹配的主播" : @"主播库为空",self.draft.count ? @"可按昵称、抖音号或 UID 搜索" : @"点击上方批量添加，保存后开始使用",@"person.3",NO);
    DyyinFansRowCellV103 *cell=[tableView dequeueReusableCellWithIdentifier:@"anchor" forIndexPath:path];
    NSDictionary *entry=self.visible[(NSUInteger)path.row];
    NSString *detail=self.selecting ? ([self.selectedIDs containsObject:entry[@"id"]] ? @"已选中 · 点按取消" : @"点按选中") : [entry[@"enabled"] boolValue] ? @"参与星牌查询" : @"已暂停查询";
    [cell configureEntry:entry detail:detail];
    if (self.selecting || self.reordering) cell.accessoryType=UITableViewCellAccessoryNone;
    return cell;
}
- (void)replaceEntry:(NSDictionary *)entry {
    NSUInteger index=[self.draft indexOfObjectPassingTest:^BOOL(NSDictionary *old,NSUInteger i,BOOL *stop) { return [old[@"id"] isEqual:entry[@"id"]]; }];
    if (index==NSNotFound) return; self.draft[index]=entry;
    NSArray *filtered=DyyinFansFilterLibrary(self.draft,self.search.searchBar.text);
    if (![[filtered valueForKey:@"id"] isEqual:[self.visible valueForKey:@"id"]]) { [self rebuild]; return; }
    self.visible=filtered;
    NSUInteger visibleIndex=[self.visible indexOfObjectPassingTest:^BOOL(NSDictionary *row,NSUInteger i,BOOL *stop) { return [row[@"id"] isEqual:entry[@"id"]]; }];
    if (visibleIndex==NSNotFound) return;
    DyyinFansRowCellV103 *cell=[self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:visibleIndex inSection:1]];
    if ([cell isKindOfClass:DyyinFansRowCellV103.class]) {
        NSString *detail=self.selecting ? ([self.selectedIDs containsObject:entry[@"id"]] ? @"已选中 · 点按取消" : @"点按选中") : [entry[@"enabled"] boolValue] ? @"参与星牌查询" : @"已暂停查询";
        [cell configureEntry:entry detail:detail];
        if (self.selecting || self.reordering) cell.accessoryType=UITableViewCellAccessoryNone;
    }
}
- (void)removeEntry:(NSDictionary *)entry {
    if (![self current]) return;
    NSIndexSet *indices=[self.draft indexesOfObjectsPassingTest:^BOOL(NSDictionary *old,NSUInteger i,BOOL *stop) { return [old[@"id"] isEqual:entry[@"id"]]; }];
    [self.draft removeObjectsAtIndexes:indices]; self.dirty=YES; [self rebuild];
}
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)path { return path.section==1 && self.visible.count && [self current]; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)path {
    return (self.selecting || self.reordering) ? UITableViewCellEditingStyleNone : UITableViewCellEditingStyleDelete;
}
- (BOOL)tableView:(UITableView *)tableView shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)path { return self.selecting; }
- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)path {
    return self.reordering && path.section==1 && !self.search.searchBar.text.length && (NSUInteger)path.row<self.visible.count;
}
- (NSIndexPath *)tableView:(UITableView *)tableView targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)source toProposedIndexPath:(NSIndexPath *)proposed {
    if (proposed.section!=1) return [NSIndexPath indexPathForRow:proposed.section==0 ? 0 : (NSInteger)self.visible.count-1 inSection:1];
    return proposed;
}
- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)source toIndexPath:(NSIndexPath *)destination {
    if (!self.reordering || self.search.searchBar.text.length) return;
    if ((NSUInteger)source.row>=self.draft.count || (NSUInteger)destination.row>=self.draft.count) return;
    NSDictionary *entry=self.draft[(NSUInteger)source.row];
    [self.draft removeObjectAtIndex:(NSUInteger)source.row];
    [self.draft insertObject:entry atIndex:(NSUInteger)destination.row];
    self.visible=DyyinFansFilterLibrary(self.draft,self.search.searchBar.text);
    self.sortMode=4; self.dirty=YES; [self refreshManageSection];
}
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style==UITableViewCellEditingStyleDelete && (NSUInteger)path.row<self.visible.count) [self removeEntry:self.visible[(NSUInteger)path.row]];
}
- (void)tableView:(UITableView *)tableView didDeselectRowAtIndexPath:(NSIndexPath *)path {
    if (!self.selecting || path.section!=1 || (NSUInteger)path.row>=self.visible.count) return;
    [self.selectedIDs removeObject:self.visible[(NSUInteger)path.row][@"id"]];
    DyyinFansRowCellV103 *cell=[tableView cellForRowAtIndexPath:path];
    if ([cell isKindOfClass:DyyinFansRowCellV103.class]) { [cell configureEntry:self.visible[(NSUInteger)path.row] detail:@"点按选中"]; cell.accessoryType=UITableViewCellAccessoryNone; }
    [self refreshManageSection];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    if (![self current]) { [tableView deselectRowAtIndexPath:path animated:YES]; DyyinToast(@"账号已变化，请重新打开主播库"); return; }
    if (self.selecting) {
        if (path.section==1) {
            if ((NSUInteger)path.row>=self.visible.count) { [tableView deselectRowAtIndexPath:path animated:NO]; return; }
            [self.selectedIDs addObject:self.visible[(NSUInteger)path.row][@"id"]];
            DyyinFansRowCellV103 *cell=[tableView cellForRowAtIndexPath:path];
            if ([cell isKindOfClass:DyyinFansRowCellV103.class]) { [cell configureEntry:self.visible[(NSUInteger)path.row] detail:@"已选中 · 点按取消"]; cell.accessoryType=UITableViewCellAccessoryNone; }
            [self refreshManageSection]; return;
        }
        [tableView deselectRowAtIndexPath:path animated:YES];
        if (path.row==0) { for (NSDictionary *entry in self.visible) [self.selectedIDs addObject:entry[@"id"]]; [self rebuild]; }
        else if (path.row==1) {
            for (NSDictionary *entry in self.visible) {
                if ([self.selectedIDs containsObject:entry[@"id"]]) [self.selectedIDs removeObject:entry[@"id"]];
                else [self.selectedIDs addObject:entry[@"id"]];
            }
            [self rebuild];
        }
        else if (path.row==2) [self confirmDeleteSelected];
        else [self exitSelecting];
        return;
    }
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (self.reordering) {
        if (path.section==0 && path.row==0) [self exitReordering];
        else if (path.section==0) [self showSortOptions:[tableView cellForRowAtIndexPath:path]];
        return;
    }
    if (path.section==0 && path.row==2) { [self enterSelecting]; return; }
    if (path.section==0 && path.row==3) { [self confirmRestoreDefault]; return; }
    if (path.section==0 && path.row==4) { [self enterReordering]; return; }
    if (path.section==0 && path.row==5) { [self showSortOptions:[tableView cellForRowAtIndexPath:path]]; return; }
    if (path.section==0 && path.row==0) {
        if (!self.account.length) { DyyinToast(@"请先登录抖音，再添加主播"); return; }
        if (self.busyKind) [self pause];
        DyyinFansBatchEditorV103 *editor=[DyyinFansBatchEditorV103 new]; __weak typeof(self) weakSelf=self;
        editor.submit=^(NSArray *items) { [weakSelf beginBatch:items]; };
        self.search.active=NO; DyyinPresentController(self,editor); return;
    }
    if (path.section==0) {
        if (self.busyKind) { [self pause]; return; }
        [self refreshProfiles]; return;
    }
    if ((NSUInteger)path.row>=self.visible.count) return;
    NSDictionary *entry=self.visible[(NSUInteger)path.row];
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:entry[@"name"] message:[NSString stringWithFormat:@"抖音号：%@",[entry[@"handle"] length] ? entry[@"handle"] : @"暂未提供"] preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.overrideUserInterfaceStyle=DyyinInterfaceStyle(); sheet.view.tintColor=DyyinAccent(); __weak typeof(self) weakSelf=self;
    [sheet addAction:[UIAlertAction actionWithTitle:[entry[@"enabled"] boolValue] ? @"暂停查询这位主播" : @"恢复查询这位主播" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if (![weakSelf current]) return; NSMutableDictionary *changed=[entry mutableCopy]; changed[@"enabled"]=@(![entry[@"enabled"] boolValue]); weakSelf.dirty=YES; [weakSelf replaceEntry:changed];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"从主播库移除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { [weakSelf removeEntry:entry]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView=[tableView cellForRowAtIndexPath:path]; sheet.popoverPresentationController.sourceRect=sheet.popoverPresentationController.sourceView.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)refreshProfiles {
    if (![self current] || self.busyKind || !self.account.length) return;
    NSMutableArray *pending=[NSMutableArray new];
    for (NSDictionary *entry in self.draft) {
        NSError *cooldown=nil;
        if (!DyyinFansLibraryCachedProfile(entry,self.account,&cooldown) && !cooldown) [pending addObject:entry];
    }
    self.busyKind=@"profiles"; self.queue=pending; self.index=0; NSUInteger generation=++self.generation;
    [self nextProfile:generation];
}
- (void)nextProfile:(NSUInteger)generation {
    if (generation!=self.generation || ![self current] || ![self.busyKind isEqual:@"profiles"]) return;
    if (self.index>=self.queue.count) { self.busyKind=nil; self.queue=nil; self.status=@"资料已更新；修改主播列表后请保存"; [self updateStatus]; return; }
    NSDictionary *entry=self.queue[self.index];
    self.status=[NSString stringWithFormat:@"更新资料 %lu/%lu",(unsigned long)self.index,(unsigned long)self.queue.count]; [self updateStatus];
    __weak typeof(self) weakSelf=self;
    NSUInteger itemIndex=self.index;
    [self.service resolveLibraryEntry:entry enabled:^BOOL { return generation==weakSelf.generation && [weakSelf current]; } completion:^(id value,NSError *error) {
        DyyinFansLibraryEditorV103 *self=weakSelf; if (!self || generation!=self.generation || self.index!=itemIndex || ![self current] || ![self.busyKind isEqual:@"profiles"]) return;
        NSInteger blockingCode=DyyinRadarLookupBlockingErrorCode(error);
        if (blockingCode) {
            [self stop];
            self.status=blockingCode==429 ? @"请求较频繁，资料更新已暂停；已有资料继续保留" : blockingCode==-999 ? @"资料更新已暂停，已有资料继续保留" : @"登录状态暂不可用，资料更新已暂停；已有资料继续保留";
            [self updateStatus]; return;
        }
        if ([value isKindOfClass:NSDictionary.class] && !error) {
            NSMutableDictionary *merged=[value mutableCopy];
            for (NSDictionary *old in self.draft) if ([old[@"id"] isEqual:entry[@"id"]]) { merged[@"enabled"]=old[@"enabled"] ?: @YES; break; }
            [self replaceEntry:merged];
        }
        self.index++; dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.9*NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [weakSelf nextProfile:generation]; });
    }];
}
- (void)beginBatch:(NSArray *)items {
    if (![self current] || !self.account.length || !items.count) return; [self stop]; self.busyKind=@"batch"; self.queue=items;
    self.index=0; self.added=0; self.duplicates=0; self.failed=0; self.batchNext=0; self.batchInFlight=0; self.batchDone=0; self.batchDegraded=NO; self.batchRetries=[NSMutableDictionary dictionary]; self.seenInputs=[NSMutableSet new]; self.failures=[NSMutableArray new]; self.failedItems=[NSMutableArray new];
    self.progressToken=NSUUID.UUID.UUIDString; NSUInteger generation=++self.generation; __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.35*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (generation!=weakSelf.generation || ![weakSelf current]) return;
        DyyinBeginProgressToast(@"fans-library",weakSelf.progressToken,[NSString stringWithFormat:@"添加中 0/%lu",(unsigned long)items.count],^{ [weakSelf pause]; });
        [weakSelf nextBatch:generation];
    });
}
- (void)batchProgress {
    self.index=self.batchDone;
    self.status=[NSString stringWithFormat:@"添加中 %lu/%lu",(unsigned long)self.batchDone,(unsigned long)self.queue.count];
    __weak typeof(self) weakSelf=self;
    DyyinShowProgressToast(@"fans-library",self.progressToken,self.status,^{ [weakSelf pause]; }); [self updateStatus];
}
- (void)finishBatch:(NSUInteger)generation {
    self.index=self.batchDone; [self batchProgress];
    self.status=[NSString stringWithFormat:@"添加完成：新增 %lu · 重复 %lu · 失败 %lu",(unsigned long)self.added,(unsigned long)self.duplicates,(unsigned long)self.failed];
    self.busyKind=nil; self.queue=nil;
    DyyinFinishProgressToast(@"fans-library",self.progressToken,self.status,self.added>0 || self.failed==0); self.progressToken=nil;
    [self rebuild]; [self updateStatus];
    if (self.failures.count) {
        NSString *detail=[[self.failures subarrayWithRange:NSMakeRange(0,MIN((NSUInteger)12,self.failures.count))] componentsJoinedByString:@"\n"];
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"部分主播未添加" message:[detail stringByAppendingString:@"\n已添加的主播保留在草稿，点击保存后生效。可重试未添加项，或使用 UID、主页链接重新添加。"] preferredStyle:UIAlertControllerStyleAlert];
        alert.overrideUserInterfaceStyle=DyyinInterfaceStyle(); alert.view.tintColor=DyyinAccent();
        NSArray *retry=[self.failedItems copy]; __weak typeof(self) weakSelf=self;
        [alert addAction:[UIAlertAction actionWithTitle:@"重试未添加项" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { [weakSelf beginBatch:retry]; }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"复制未添加项" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            NSMutableArray *lines=[NSMutableArray new];
            for (NSDictionary *item in retry) [lines addObject:[item[@"mode"] integerValue]==1 ? [@"UID:" stringByAppendingString:item[@"input"]] : item[@"input"]];
            UIPasteboard.generalPasteboard.string=[lines componentsJoinedByString:@"\n"]; DyyinSuccessToast(@"未添加项已复制");
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"继续编辑" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    }
}
// 批量添加有限并发调度：默认3路，遇429/风控降为串行并退避重试（不整批失败）。
- (void)nextBatch:(NSUInteger)generation {
    if (generation!=self.generation || ![self current] || ![self.busyKind isEqual:@"batch"]) return;
    [self batchProgress];
    NSUInteger limit=self.batchDegraded ? 1 : 3;
    while (self.batchInFlight<limit && self.batchNext<self.queue.count) {
        NSUInteger itemIndex=self.batchNext++;
        NSDictionary *item=self.queue[itemIndex]; NSString *input=item[@"input"];
        BOOL duplicate=[self.seenInputs containsObject:item[@"key"]];
        [self.seenInputs addObject:item[@"key"]];
        if (!duplicate && [item[@"mode"] integerValue]==0) {
            NSString *handle=[input hasPrefix:@"@"] ? [input substringFromIndex:1] : input;
            duplicate=DyyinFansEntryDuplicate(self.draft,@{@"handle":handle});
        }
        if (duplicate || self.draft.count+self.batchInFlight>=300) {
            if (duplicate) self.duplicates++;
            else { self.failed++; [self.failedItems addObject:item]; [self.failures addObject:[NSString stringWithFormat:@"第 %lu 行：主播库已达 300 位",(unsigned long)itemIndex+1]]; }
            self.batchDone++; [self batchProgress]; continue;
        }
        self.batchInFlight++;
        __weak typeof(self) weakSelf=self;
        [DyyinRadarApiV103 resolveInput:input mode:(DyyinRadarLookupMode)[item[@"mode"] integerValue] owner:[self batchOwner] completion:^(id value,NSError *error) {
            DyyinFansLibraryEditorV103 *self=weakSelf;
            if (!self || generation!=self.generation || ![self current] || ![self.busyKind isEqual:@"batch"]) return;
            self.batchInFlight--;
            NSInteger blocking=DyyinRadarLookupBlockingErrorCode(error);
            if (blocking==429 && [self.batchRetries[@(itemIndex)] unsignedIntegerValue]<2) {
                // 429/风控：降为串行，退避后重试本项，其余继续，不整批失败。
                self.batchDegraded=YES;
                self.batchRetries[@(itemIndex)]=@([self.batchRetries[@(itemIndex)] unsignedIntegerValue]+1);
                [self.seenInputs removeObject:item[@"key"]];
                self.batchNext=MIN(self.batchNext,itemIndex);
                // 重新排队：把本项放回待处理（seenInputs 保留防重复查，其余项顺延由调度器处理）。
                NSMutableArray *requeued=[self.queue mutableCopy];
                [requeued removeObjectAtIndex:itemIndex];
                [requeued insertObject:item atIndex:MIN(self.batchNext,requeued.count)];
                self.queue=requeued;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{ [weakSelf nextBatch:generation]; });
                return;
            }
            if ([value isKindOfClass:NSDictionary.class] && !error) {
                NSMutableDictionary *entry=[value mutableCopy]; entry[@"id"]=[@"uid:" stringByAppendingString:entry[@"uid"] ?: @""];
                entry[@"avatarURL"]=entry[@"avatar"] ?: entry[@"avatarURL"] ?: @""; entry[@"roomID"]=entry[@"roomID"] ?: @"0"; entry[@"enabled"]=@YES;
                NSArray *clean=DyyinFansLibraryNormalize(@[entry],&error);
                if (!clean.count && !error) error=DyyinFansError(404,@"主播资料不完整，请稍后重试");
                if (clean.count && !error) {
                    entry=[clean.firstObject mutableCopy];
                    if (DyyinFansEntryDuplicate(self.draft,entry)) self.duplicates++;
                    else { [self.draft addObject:entry]; self.added++; self.dirty=YES; DyyinFansLibraryCacheProfile(entry,self.account,entry,nil); }
                }
            } else if (!error) error=DyyinFansError(404,@"暂未找到有效的主播资料");
            if (error) { self.failed++; [self.failedItems addObject:item]; [self.failures addObject:[NSString stringWithFormat:@"第 %lu 行：%@",(unsigned long)itemIndex+1,error.localizedDescription ?: @"未能解析"]]; }
            self.batchDone++;
            if (blocking && blocking!=429) {
                // 登录失效等硬阻塞：剩余未尝试项记失败（与原行为一致）。
                while (self.batchNext<self.queue.count) {
                    NSUInteger rest=self.batchNext++;
                    self.failed++; [self.failedItems addObject:self.queue[rest]];
                    [self.failures addObject:[NSString stringWithFormat:@"第 %lu 行：查询已暂停，尚未尝试",(unsigned long)rest+1]];
                    self.batchDone++;
                }
            }
            [self batchProgress];
            [self nextBatch:generation];
        }];
    }
    if (!self.batchInFlight && self.batchNext>=self.queue.count && self.batchDone>=self.queue.count)
        [self finishBatch:generation];
}
- (void)save {
    if (![self current]) { DyyinToast(@"账号已变化，请返回后重新打开主播库"); return; }
    self.selecting=NO; self.reordering=NO; [self.selectedIDs removeAllObjects]; [self.tableView setEditing:NO animated:NO];
    [self stop]; [self rebuild]; [self updateStatus]; NSError *error=nil;
    if (!DyyinFansLibrarySave(self.draft,self.account,&error)) { self.status=error.localizedDescription ?: @"暂时无法保存主播库"; [self updateStatus]; DyyinToast(self.status); return; }
    DyyinSuccessToast(@"主播库已保存");
    if (self.navigationController.viewControllers.count>1) [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}
@end
UIViewController *DyyinFansLibraryController(void) { return [DyyinFansLibraryEditorV103 new]; }
