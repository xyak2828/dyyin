// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansUI.h"
#import "DyyinCore.h"
#import "DyyinAnchorClub.h"
#import "DyyinFansLevelBadge.h"
#import "DyyinRadarUI.h"
#import "DyyinFansLibrary.h"
#import "DyyinFansLibraryUI.h"
#import "DyyinFansRowCell.h"
#import "DyyinFansPresentationModel.h"
#import "DyyinAccountScope.h"
#import "DyyinFansQuerySession.h"
#import "DyyinLevelBadgeIcon.h"

@interface DyyinFansQueryControllerV103 : UITableViewController
@property(nonatomic,copy) NSDictionary *person,*anchor;
@property(nonatomic,copy) NSString *account,*status;
@property(nonatomic,strong) DyyinFansResultV103 *result;
@property(nonatomic,strong) DyyinFansServiceV103 *service;
@property(nonatomic,strong) DyyinFansQuerySessionV103 *session;
@property(nonatomic,strong) UITableViewDiffableDataSource<NSNumber *,NSString *> *rows;
@property(nonatomic,copy) NSArray<NSDictionary *> *visibleRelations,*librarySnapshot;
@property(nonatomic,strong) NSDictionary<NSString *,NSDictionary *> *relationByID;
@property(nonatomic) BOOL busy,renderPending,invalidated,needsLibraryRefresh,appeared,probing;
@property(nonatomic,copy) NSString *probeStatus;
@property(nonatomic) NSUInteger generation,accountGeneration;
@property(nonatomic,strong) UIBarButtonItem *refreshButton,*clubButton;
@end
@implementation DyyinFansQueryControllerV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"星牌查询";
    self.account=DyyinCurrentAccountID() ?: @"";
    self.clubButton=[[UIBarButtonItem alloc] initWithTitle:@"查粉丝团" style:UIBarButtonItemStylePlain target:self action:@selector(openAnchorClub)];
    self.refreshButton=[[UIBarButtonItem alloc] initWithTitle:@"继续" style:UIBarButtonItemStylePlain target:self action:@selector(refreshPressed)];
    self.navigationItem.rightBarButtonItems=@[self.refreshButton,self.clubButton];
    self.accountGeneration=DyyinAccountScopeGeneration(); self.service=[DyyinFansServiceV103 new];
    self.tableView.rowHeight=UITableViewAutomaticDimension; self.tableView.estimatedRowHeight=94;
    self.tableView.sectionHeaderHeight=UITableViewAutomaticDimension; self.tableView.sectionFooterHeight=UITableViewAutomaticDimension;
    DyyinStyleController(self); self.tableView.backgroundColor=DyyinBackground(); self.tableView.separatorInset=UIEdgeInsetsMake(0,20,0,20);
    [self.tableView registerClass:DyyinFansRowCellV103.class forCellReuseIdentifier:@"relation"];
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"info"];
    if (DyyinOSAtLeast(15)) self.tableView.sectionHeaderTopPadding=6;
    __weak typeof(self) weakSelf=self;
    self.rows=[[UITableViewDiffableDataSource alloc] initWithTableView:self.tableView cellProvider:^UITableViewCell *(UITableView *table,NSIndexPath *path,NSString *identity) {
        if ([identity hasPrefix:@"relation/"]) {
            DyyinFansRowCellV103 *cell=[table dequeueReusableCellWithIdentifier:@"relation" forIndexPath:path];
            [cell configureRelation:weakSelf.relationByID[identity] ?: @{}]; return cell;
        }
        UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:@"info" forIndexPath:path]; [weakSelf configureInfo:cell identity:identity]; return cell;
    }];
    self.rows.defaultRowAnimation=UITableViewRowAnimationNone;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(preferencesChanged) name:DyyinPreferencesChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(preferencesChanged) name:DyyinAccountScopeChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(preferencesChanged) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sessionChanged:) name:DyyinFansQuerySessionChanged object:nil];
    UILongPressGestureRecognizer *probePress=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(diagnosticLongPressed:)];
    probePress.minimumPressDuration=0.6; [self.tableView addGestureRecognizer:probePress];
    [self attachSession:[DyyinFansQuerySessionV103 sessionForPerson:self.person anchor:self.anchor]];
    [self render];
}
- (void)openAnchorClub { UIViewController *c=DyyinAnchorClubControllerV102(); if(self.navigationController)[self.navigationController pushViewController:c animated:YES]; else [self presentViewController:[[UINavigationController alloc]initWithRootViewController:c] animated:YES completion:nil]; }
- (void)dealloc { [self.service cancel]; [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (BOOL)current {
    return !self.invalidated && DyyinBool(@"fans.enabled") && [self.account isEqual:DyyinCurrentAccountID() ?: @""] && self.accountGeneration==DyyinAccountScopeGeneration();
}
- (void)attachSession:(DyyinFansQuerySessionV103 *)session {
    self.session=session; self.anchor=session.anchor; self.librarySnapshot=session.entries;
    [self sessionChanged:nil];
}
- (void)sessionChanged:(NSNotification *)notification {
    if (!NSThread.isMainThread) { __weak typeof(self) w=self; dispatch_async(dispatch_get_main_queue(),^{ [w sessionChanged:notification]; }); return; }
    if (notification && notification.object!=self.session) return;
    if (![self current]) return;
    self.busy=self.session.busy; self.result=self.session.result; self.status=self.session.status;
    if (self.result) DyyinFansRememberLevel(self.result.person,self.result.level);
    [self updateQueryControls]; [self queueRender];
}
- (void)pause {
    if (!self.busy) return; self.generation++; [self.service cancel];
    [self.session pause]; [self sessionChanged:nil];
    DyyinDismissToast(@"fans"); [self render];
}
- (void)preferencesChanged {
    if (!NSThread.isMainThread) { __weak typeof(self) w=self; dispatch_async(dispatch_get_main_queue(),^{ [w preferencesChanged]; }); return; }
    @try { DyyinStyleController(self); } @catch (__unused NSException *ignored) {}
    if (![self current]) {
        self.invalidated=YES; self.generation++; [self.service cancel]; self.busy=NO; self.result=nil;
        self.status=@"账号或设置已变化，请返回主页重新查询"; DyyinDismissToast(@"fans"); [self render]; return;
    }
    if (!self.anchor && self.librarySnapshot && ![DyyinFansLibrarySelection(self.librarySnapshot) isEqual:DyyinFansLibrarySelection(DyyinFansLibraryEntries(self.account))]) self.needsLibraryRefresh=YES;
    [self render]; // 图标/文字开关切换立即生效
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated]; [self preferencesChanged]; [self render];
    if (!self.appeared) { self.appeared=YES; if (!self.session.startedAt) [self.session resume]; }
    [self sessionChanged:nil];
    [self.session backfillClubNamesIfNeeded]; // 已保存结果缺团名时打开即补查
}
- (void)queueRender {
    if (self.renderPending) return; self.renderPending=YES;
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{ weakSelf.renderPending=NO; [weakSelf render]; });
}
- (void)query {
    if (self.busy || ![self current]) return;
    self.needsLibraryRefresh=NO;
    [self attachSession:[DyyinFansQuerySessionV103 newSessionForPerson:self.person anchor:self.anchor]];
    [self.session resume]; [self sessionChanged:nil]; [self render];
}
- (void)refreshPressed {
    if (self.busy) [self pause];
    else if (self.session && !self.session.complete) { [self.session resume]; [self sessionChanged:nil]; [self render]; }
    else [self query];
}
- (void)showHistory {
    NSArray *history=[DyyinFansQuerySessionV103 historyForPerson:self.person];
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"查询记录" message:@"按查询开始时间保存，以下时间均为北京时间。" preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.overrideUserInterfaceStyle=DyyinInterfaceStyle(); __weak typeof(self) weakSelf=self;
    for (NSDictionary *record in history) {
        NSString *title=[NSString stringWithFormat:@"%@ · %@",DyyinFansBeijingTime(record[@"started"]),[record[@"complete"] boolValue] ? @"完成" : @"未完成"];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            if (![weakSelf current]) return;
            DyyinFansQuerySessionV103 *session=[DyyinFansQuerySessionV103 sessionWithRecord:record];
            if (session) { [weakSelf attachSession:session]; [weakSelf render]; }
        }]];
        if (sheet.actions.count>=30) break;
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView=self.view; sheet.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);
    [self presentViewController:sheet animated:YES completion:nil];
}
- (NSString *)summaryText {
    @try {
    if (!self.result) return self.status ?: @"等待查询";
    NSMutableArray *lines=[NSMutableArray new];
    [lines addObject:[NSString stringWithFormat:@"已查询 %lu/%lu · 查到 %lu 位主播",(unsigned long)self.result.libraryCompleted,(unsigned long)self.result.libraryTotal,(unsigned long)self.visibleRelations.count]];
    if (self.result.libraryUnknown) [lines addObject:[NSString stringWithFormat:@"%lu 位资料暂未确认，不代表未加入",(unsigned long)self.result.libraryUnknown]];
    if (self.result.notice.length) [lines addObject:self.result.notice];
    if (self.session.startedAt) [lines addObject:[NSString stringWithFormat:@"查询时间：%@",DyyinFansBeijingTime(self.session.startedAt)]];
    if (self.session.updatedAt) [lines addObject:[NSString stringWithFormat:@"结果更新：%@",DyyinFansBeijingTime(self.session.updatedAt)]];
    return [lines componentsJoinedByString:@"\n"];
    } @catch (__unused NSException *ignored) { return self.status ?: @""; }
}
- (NSDictionary *)displayGrade {
    NSDictionary *cached=DyyinFansCachedGrade(self.result.person ?: self.person);
    NSNumber *level=self.result.level ?: cached[@"level"],*minimum=self.result.minimum,*maximum=self.result.maximum;
    if (!minimum && !maximum && [level isEqual:cached[@"level"]]) { minimum=cached[@"minimum"]; maximum=cached[@"maximum"]; }
    NSMutableDictionary *grade=[NSMutableDictionary new];
    if (level) grade[@"level"]=level;
    if (minimum) grade[@"minimum"]=minimum;
    if (maximum) grade[@"maximum"]=maximum;
    NSNumber *diamond=self.result.diamond;
    if (!diamond && [self.result.person[@"payDiamond"] isKindOfClass:NSNumber.class]) diamond=self.result.person[@"payDiamond"];
    if (!diamond && [self.person[@"payDiamond"] isKindOfClass:NSNumber.class]) diamond=self.person[@"payDiamond"];
    if (diamond) grade[@"diamond"]=diamond;
    return grade;
}
- (void)configureInfo:(UITableViewCell *)cell identity:(NSString *)identity {
    @try {
    NSDictionary *person=self.result.person ?: self.person; NSString *title=@"",*detail=@"",*symbol=@"info.circle";
    BOOL disclosure=NO;
    if ([identity isEqual:@"user"]) { title=DyyinFansPersonName(person); detail=[NSString stringWithFormat:@"抖音号：%@",[person[@"handle"] length] ? person[@"handle"] : @"暂未提供"]; symbol=@"person.crop.circle"; }
    else if ([identity isEqual:@"level"]) {
        NSDictionary *grade=[self displayGrade]; NSNumber *level=grade[@"level"];
        title=level ? [NSString stringWithFormat:@"消费等级 Lv.%@",level] : @"消费等级暂未返回";
        NSString *amount=DyyinFansDiamondAmountText(grade[@"diamond"],grade[@"minimum"],grade[@"maximum"]);
        detail=amount.length ? amount : DyyinFansDiamondRangeText(grade[@"minimum"],grade[@"maximum"]); symbol=@"diamond";
    } else if ([identity isEqual:@"bio"]) { title=@"个人简介"; detail=[person[@"signature"] length] ? person[@"signature"] : @"暂无可展示的简介"; symbol=@"text.alignleft"; }
    else if ([identity isEqual:@"scope"]) { title=self.anchor ? DyyinFansPersonName(self.anchor) : @"主播库全部主播"; detail=@"默认按主播库查询，也可单独选择主播"; symbol=@"person.3.fill"; disclosure=YES; }
    else if ([identity isEqual:@"library"]) { title=@"管理主播库"; detail=@"头像与昵称 · 批量添加 · 搜索与删除"; symbol=@"person.crop.rectangle.stack"; disclosure=YES; }
    else if ([identity isEqual:@"empty"]) {
        title=self.busy ? @"正在核对灯牌与会员" : @"暂未查到可展示的主播";
        detail=self.busy ? @"查到后逐步显示，按灯牌等级从高到低排列" : @"仅展示已确认的粉丝灯牌或专属会员；未返回的资料不代表未加入。"; symbol=@"star.circle";
    } else if ([identity isEqual:@"summary"]) { title=self.busy ? @"查询进行中" : self.status ?: @"本次结果"; detail=[self summaryText]; symbol=@"checklist"; }
    else if ([identity isEqual:@"history"]) { title=@"历史查询记录"; detail=@"独立保存 · 北京时间 · 点击查看"; symbol=@"clock.arrow.circlepath"; disclosure=YES; }
    else if ([identity isEqual:@"copy"]) { title=@"复制查询结果"; detail=self.busy ? @"可复制已确认的结果" : @"包含已显示主播与查询完成情况"; symbol=@"doc.on.doc"; }
    else if ([identity isEqual:@"diagnostic"]) { title=self.probing ? @"探针运行中…" : @"复制字段诊断"; detail=self.probeStatus.length ? self.probeStatus : @"点按复制基础诊断 · 长按运行探针"; symbol=@"stethoscope"; }
    UIListContentConfiguration *content=[UIListContentConfiguration subtitleCellConfiguration];
    content.text=title; content.secondaryText=detail; content.textProperties.numberOfLines=0; content.secondaryTextProperties.numberOfLines=0;
    content.textProperties.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[UIFont systemFontOfSize:16 weight:UIFontWeightMedium]]; content.textProperties.color=UIColor.labelColor;
    content.secondaryTextProperties.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleFootnote] scaledFontForFont:[UIFont systemFontOfSize:12.5]]; content.secondaryTextProperties.color=UIColor.secondaryLabelColor;
    content.textProperties.adjustsFontForContentSizeCategory=YES; content.secondaryTextProperties.adjustsFontForContentSizeCategory=YES;
    if ([identity isEqual:@"level"]) {
        content.textProperties.lineBreakMode=NSLineBreakByCharWrapping; content.secondaryTextProperties.lineBreakMode=NSLineBreakByCharWrapping;
        content.prefersSideBySideTextAndSecondaryText=NO;
    }
    content.textToSecondaryTextVerticalPadding=6; content.image=DyyinMenuIcon(symbol); content.imageProperties.tintColor=DyyinAccent(); content.imageProperties.maximumSize=CGSizeMake(26,26);

    if ([identity isEqual:@"level"]) {
        content.image=nil;
        NSNumber *level=[self displayGrade][@"level"];
        if (level.integerValue >= 1)
            content.attributedText=DyyinLevelBadgeAttributedText(title, level.integerValue, content.textProperties.font, UIColor.labelColor);
    }
    content.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(13,16,13,14); cell.tintColor=UIColor.tertiaryLabelColor; cell.contentConfiguration=content;
    cell.backgroundColor=DyyinCardBackground(); cell.accessoryType=disclosure ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    } @catch (__unused NSException *ignored) {}
}
- (void)updateQueryControls {
    NSString *title=self.busy ? @"停止" : self.session.complete ? @"重新查询" : @"继续";
    if (!self.refreshButton) self.refreshButton=[[UIBarButtonItem alloc] initWithTitle:title style:UIBarButtonItemStylePlain target:self action:@selector(refreshPressed)];
    if (!self.clubButton) self.clubButton=[[UIBarButtonItem alloc] initWithTitle:@"查粉丝团" style:UIBarButtonItemStylePlain target:self action:@selector(openAnchorClub)];
    self.refreshButton.title=title; self.refreshButton.enabled=[self current];
    self.navigationItem.rightBarButtonItems=@[self.refreshButton,self.clubButton];

    self.navigationItem.prompt=nil;
}
- (void)updateVisibleRows {
    if (!NSThread.isMainThread) { __weak typeof(self) w=self; dispatch_async(dispatch_get_main_queue(),^{ [w updateVisibleRows]; }); return; }
    @try {
    if (!self.viewIfLoaded.window || self.navigationController.transitionCoordinator) return;
    [UIView performWithoutAnimation:^{
        for (NSIndexPath *path in self.tableView.indexPathsForVisibleRows) {
            NSString *key=[self.rows itemIdentifierForIndexPath:path]; UITableViewCell *cell=[self.tableView cellForRowAtIndexPath:path];
            if (!key || !cell) continue;
            if ([cell isKindOfClass:DyyinFansRowCellV103.class]) [(DyyinFansRowCellV103 *)cell configureRelation:self.relationByID[key] ?: @{}];
            else [self configureInfo:cell identity:key];
        }

        if (!self.tableView.hasUncommittedUpdates && !self.tableView.dragging && !self.tableView.decelerating) {
            [self.tableView beginUpdates]; [self.tableView endUpdates];
        }
    }];
    } @catch (__unused NSException *ignored) {}
}
- (void)render {
    if (!NSThread.isMainThread) { __weak typeof(self) w=self; dispatch_async(dispatch_get_main_queue(),^{ [w render]; }); return; }
    @try {
    [self updateQueryControls];
    if (!self.rows) return;
    self.visibleRelations=DyyinFansVisibleRelations(self.result.libraryRows ?: @[]);
    NSMutableDictionary *mapping=[NSMutableDictionary new]; NSMutableArray *identifiers=[NSMutableArray new];
    for (NSDictionary *row in self.visibleRelations) { NSString *identity=DyyinFansRelationIdentity(row); if (!identity.length) continue; NSString *key=[@"relation/" stringByAppendingString:identity]; if (mapping[key]) continue; mapping[key]=row; [identifiers addObject:key]; }
    self.relationByID=mapping;
    NSDiffableDataSourceSnapshot *snapshot=[NSDiffableDataSourceSnapshot new]; [snapshot appendSectionsWithIdentifiers:@[@0,@1,@2,@3]];
    NSMutableSet *seenIDs=[NSMutableSet set];
    NSArray *(^uniqueIDs)(NSArray *)=^NSArray *(NSArray *ids){ NSMutableArray *out=[NSMutableArray array]; for (id i in ids) if ([i isKindOfClass:NSString.class] && ![seenIDs containsObject:i]) { [seenIDs addObject:i]; [out addObject:i]; } return out; };
    [snapshot appendItemsWithIdentifiers:uniqueIDs(@[@"user",@"level",@"bio"]) intoSectionWithIdentifier:@0];
    [snapshot appendItemsWithIdentifiers:uniqueIDs(@[@"scope",@"library"]) intoSectionWithIdentifier:@1];
    [snapshot appendItemsWithIdentifiers:uniqueIDs(identifiers.count ? identifiers : @[@"empty"]) intoSectionWithIdentifier:@2];
    [snapshot appendItemsWithIdentifiers:uniqueIDs(self.result.diagnostic.length ? @[@"summary",@"history",@"copy",@"diagnostic"] : @[@"summary",@"history",@"copy"]) intoSectionWithIdentifier:@3];
    NSDiffableDataSourceSnapshot *previous=self.rows.snapshot;
    if (![previous.itemIdentifiers isEqual:snapshot.itemIdentifiers] || ![previous.sectionIdentifiers isEqual:snapshot.sectionIdentifiers]) {
        __weak typeof(self) weakSelf=self;
        [UIView performWithoutAnimation:^{
            [self.rows applySnapshot:snapshot animatingDifferences:NO completion:^{ [weakSelf updateVisibleRows]; }];
        }];
    }
    [self updateVisibleRows];
    } @catch (__unused NSException *ignored) {}
}
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section { return 38; }
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    NSArray *headers=@[@"当前用户",@"查询范围",@"灯牌与专属会员 · 等级降序",@"查询汇总"];
    UIView *view=[UIView new]; UILabel *label=DyyinRadarLabel(section>=0 && section<(NSInteger)headers.count ? headers[(NSUInteger)section] : @"",13,UIFontWeightSemibold);
    label.textColor=UIColor.secondaryLabelColor; label.translatesAutoresizingMaskIntoConstraints=NO; [view addSubview:label];
    [NSLayoutConstraint activateConstraints:@[[label.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:20],[label.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-20],[label.centerYAnchor constraintEqualToAnchor:view.centerYAnchor]]]; return view;
}

- (NSString *)safeDiagnosticText:(NSString *)extra {
    @try {
        NSMutableString *text=[NSMutableString stringWithFormat:@"%@\n\n%@",[self summaryText] ?: @"",self.result.diagnostic ?: @""];
        if (extra.length) [text appendFormat:@"\n\n%@",extra];
        if (text.length>60000) return [[text substringToIndex:60000] stringByAppendingString:@"\n…（诊断过长已截断至60000字）"];
        return text;
    } @catch (__unused NSException *ignored) { return self.result.diagnostic ?: @""; }
}
- (void)copyDiagnosticText:(NSString *)extra toast:(NSString *)toast {
    @try { UIPasteboard.generalPasteboard.string=[self safeDiagnosticText:extra]; DyyinSuccessToast(toast); }
    @catch (__unused NSException *ignored) { @try { UIPasteboard.generalPasteboard.string=self.result.diagnostic ?: @""; DyyinSuccessToast(@"诊断已复制"); } @catch (__unused NSException *ignored2) { DyyinToast(@"复制失败"); } }
}
- (void)diagnosticLongPressed:(UILongPressGestureRecognizer *)press {
    if (press.state!=UIGestureRecognizerStateBegan || ![self current]) return;
    @try {
        NSIndexPath *path=[self.tableView indexPathForRowAtPoint:[press locationInView:self.tableView]];
        NSString *key=path ? [self.rows itemIdentifierForIndexPath:path] : nil;
        if ([key isEqual:@"diagnostic"] && self.result.diagnostic.length) [self startDiagnosticProbe];
    } @catch (__unused NSException *ignored) {}
}
- (void)startDiagnosticProbe {
    if (self.probing) { DyyinToast(self.probeStatus.length ? self.probeStatus : @"探针运行中"); return; }
    if (self.busy) { [self copyDiagnosticText:nil toast:@"字段诊断已复制（查询中，未跑探针）"]; return; }
    self.probing=YES; self.probeStatus=@"探针运行中 0 组"; [self render];
    __weak typeof(self) watchdogSelf=self; NSUInteger watchdogGeneration=self.generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(50*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (watchdogSelf.probing && watchdogSelf.generation==watchdogGeneration) {
            watchdogSelf.probing=NO; watchdogSelf.probeStatus=@"探针超时 · 基础诊断已复制";
            [watchdogSelf copyDiagnosticText:@"【探针】超时强制结束，以上为基础诊断" toast:@"探针超时 · 诊断已复制"];
            [watchdogSelf render];
        }
    });
    @try {
    NSUInteger generation=self.generation; __weak typeof(self) weakSelf=self;
    DyyinFansResultV103 *result=self.result;
    [self.service probeRelationForResult:result progress:^(NSString *text) {
        dispatch_async(dispatch_get_main_queue(),^{
        @try {
        if (![weakSelf current] || weakSelf.generation!=generation) return;
        weakSelf.probeStatus=[text isKindOfClass:NSString.class]?text:@""; DyyinToast(weakSelf.probeStatus); [weakSelf render];
        } @catch (__unused NSException *ignored) {}
        });
    } completion:^(NSString *text, NSArray<NSDictionary *> *rows) {
      dispatch_async(dispatch_get_main_queue(),^{
        DyyinFansQueryControllerV103 *self=weakSelf;
        if (!self) return;
        self.probing=NO;
        @try {
        NSUInteger applied=0;
        for (NSDictionary *row in rows) if ([row[@"source"] isKindOfClass:NSString.class] && [row[@"source"] containsString:@"探针"]) applied++;
        self.probeStatus=[NSString stringWithFormat:@"探针完成 · %@ · 诊断已复制",
            applied ? [NSString stringWithFormat:@"%lu 位主播应用核对结果",(unsigned long)applied] : @"未探到可信正证据"];
        if ([self current] && self.generation==generation) {
            result.libraryRows=rows;
            [self.session saveResult]; // 探针核对结果持久化到历史记录
            [self copyDiagnosticText:text toast:@"诊断已复制（探针完成）"];
        }
        } @catch (__unused NSException *exception) {
            // 探针完成回调异常不闪退：诊断照常复制。
            [self copyDiagnosticText:text toast:@"诊断已复制"];
            self.probeStatus=@"探针完成 · 诊断已复制";
        }
        [self render];
      });
    }];
    } @catch (__unused NSException *ignored) {
        self.probing=NO; self.probeStatus=@"探针异常 · 诊断已复制";
        [self copyDiagnosticText:nil toast:@"探针异常 · 诊断已复制"];
        [self render];
    }
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {

    [tableView deselectRowAtIndexPath:path animated:YES]; if (![self current]) return;
    NSString *key=[self.rows itemIdentifierForIndexPath:path];
    if ([key isEqual:@"library"]) { DyyinPresentController(self,DyyinFansLibraryController()); }
    else if ([key isEqual:@"history"]) [self showHistory];
    else if ([key isEqual:@"scope"] && !self.busy) [self selectAnchor];
    else if ([key isEqual:@"copy"] && self.result) {
        NSMutableArray *lines=[NSMutableArray arrayWithObject:DyyinFansPersonName(self.result.person)];
        NSDictionary *grade=[self displayGrade];
        if (grade[@"level"]) { NSString *amount=DyyinFansDiamondAmountText(grade[@"diamond"],grade[@"minimum"],grade[@"maximum"]); [lines addObject:[NSString stringWithFormat:@"消费等级 Lv.%@%@",grade[@"level"],amount.length ? [@" · " stringByAppendingString:amount] : @""]]; }
        for (NSDictionary *row in self.visibleRelations) [lines addObject:[NSString stringWithFormat:@"%@\n%@\n%@",DyyinFansPersonName(row[@"entry"]),DyyinFansRelationBadgeText(row),DyyinFansRelationMemberCopyText(row)]];
        [lines addObject:[self summaryText]]; UIPasteboard.generalPasteboard.string=[lines componentsJoinedByString:@"\n\n"]; DyyinSuccessToast(@"查询结果已复制");
    } else if ([key isEqual:@"diagnostic"] && self.result.diagnostic.length) {
        // 安全模式：点按只复制基础诊断不跑探针；长按才探针。
        [self copyDiagnosticText:nil toast:@"字段诊断已复制"];
    } else if ([key isEqual:@"bio"] && [self.result.person[@"signature"] length]) { UIPasteboard.generalPasteboard.string=self.result.person[@"signature"]; DyyinSuccessToast(@"个人简介已复制"); }
}
- (NSString *)anchorKey { return [@"fans.anchors." stringByAppendingString:self.account ?: @""]; }
- (void)useAnchor:(NSDictionary *)person {
    if (![self current] || !person) return;
    self.anchor = person;
    id stored = [DyyinPreferences() objectForKey:self.anchorKey]; NSMutableArray *recent = [NSMutableArray array];
    [recent addObject:person];
    if ([stored isKindOfClass:NSArray.class]) for (NSDictionary *old in stored) if ([old isKindOfClass:NSDictionary.class] && !DyyinFansSamePerson(person,old) && recent.count < 8) [recent addObject:old];
    [DyyinPreferences() setObject:recent forKey:self.anchorKey]; [self query];
}
- (void)selectAnchor {
    id value = [DyyinPreferences() objectForKey:self.anchorKey]; NSArray *recent = [value isKindOfClass:NSArray.class] ? value : @[];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"选择主播" message:@"核对粉丝灯牌、亮灭状态和专属会员。" preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.overrideUserInterfaceStyle = DyyinInterfaceStyle(); sheet.view.tintColor = DyyinAccent();
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"主播库全部主播" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { if (![weakSelf current]) return; weakSelf.anchor=nil; [weakSelf query]; }]];
    for (NSDictionary *person in recent) if ([person isKindOfClass:NSDictionary.class] && DyyinFansUID(person[@"uid"]))
        [sheet addAction:[UIAlertAction actionWithTitle:DyyinFansPersonName(person) style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf useAnchor:person]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"通过抖音号选择主播" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf enterAnchor]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view; sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)enterAnchor {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"选择主播" message:@"输入主播的完整抖音号，查询后核对身份。" preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = DyyinInterfaceStyle(); alert.view.tintColor = DyyinAccent();
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder = @"主播抖音号"; field.autocorrectionType = UITextAutocorrectionTypeNo; field.autocapitalizationType = UITextAutocapitalizationTypeNone; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self; __weak UIAlertController *weakAlert=alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"查询主播" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        DyyinFansQueryControllerV103 *self = weakSelf; if (![self current]) return;
        self.busy = YES; NSUInteger generation = ++self.generation; DyyinShowToast(@"fans",@"正在查找主播",YES,NO);
        [self.service resolveInput:weakAlert.textFields.firstObject.text mode:DyyinFansInputHandle completion:^(id person,NSError *error) {
            if (![weakSelf current] || weakSelf.generation != generation) return;
            weakSelf.busy = NO; DyyinDismissToast(@"fans");
            NSArray *candidates = error.userInfo[@"DyyinFansCandidates"];
            if ([candidates isKindOfClass:NSArray.class] && candidates.count) { [weakSelf chooseCandidate:candidates]; return; }
            if (!person || error) { DyyinToast(error.localizedDescription ?: @"暂未找到该主播"); return; }
            [weakSelf chooseCandidate:@[person]];
        }];
    }]]; [self presentViewController:alert animated:YES completion:nil];
}
- (void)chooseCandidate:(NSArray *)people {
    if (![self current]) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"核对主播身份" message:@"请选择正确的主播。" preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.overrideUserInterfaceStyle = DyyinInterfaceStyle(); sheet.view.tintColor = DyyinAccent(); __weak typeof(self) weakSelf = self;
    for (NSDictionary *person in people) [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@ · %@",DyyinFansPersonName(person),person[@"handle"] ?: @""] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf useAnchor:person]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view; sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];

}
@end
void DyyinFansOpenQueryV102(NSDictionary *person) {
    if (!DyyinBool(@"fans.enabled") || !person) return;
    DyyinFansReuseDisplayedLevel(person);
    DyyinFansQueryControllerV103 *controller=[DyyinFansQueryControllerV103 new]; controller.person=person;
    DyyinPresentController(DyyinTopController(),controller);
}
