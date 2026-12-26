// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinDrawReminder.h"
#import "DyyinSuperLucky.h"
#import "DyyinCore.h"
#import "DyyinSuperLuckyNative.h"
#import "DyyinSuperLuckyGroup.h"
#import "DyyinSuperLuckyFollowScope.h"
#import "DyyinSuperLuckyAuto.h"
#import "DyyinSuperLuckyOfficial.h"
#import "DyyinSuperLuckyUI.h"
#import "DyyinLiveFloatingButton.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinLiveTools.h"
#import "DyyinLiveIdentity.h"
#include <string.h>
#include <math.h>

static NSString *DyyinSLClass(id object) { return object ? NSStringFromClass(object_getClass(object)) : @""; }
static NSArray<UIView *> *DyyinSLViews(UIView *root, NSUInteger maximum) {
    if (!root) return @[];
    NSMutableArray *views=[NSMutableArray arrayWithObject:root];
    for (NSUInteger i=0;i<views.count && views.count<maximum;i++) {
        UIView *view=views[i];
        for (UIView *child in view.subviews) { if (views.count>=maximum) break; [views addObject:child]; }
    }
    return views;
}
static NSArray<NSString *> *DyyinSLTexts(UIView *root) {
    NSMutableOrderedSet *texts=[NSMutableOrderedSet new]; NSUInteger budget=0;
    for (UIView *view in DyyinSLViews(root,550)) {
        if (view.hidden || view.alpha<.01) continue;
        id text=view.accessibilityLabel;
        if ([view isKindOfClass:UILabel.class]) {
            NSString *candidate=((UILabel *)view).text;
            if (candidate.length) text=candidate;
        } else if ([view isKindOfClass:UIButton.class]) {
            NSString *candidate=[(UIButton *)view titleForState:UIControlStateNormal];
            if (candidate.length) text=candidate;
        }
        else if ([DyyinSLClass(view) containsString:@"LynxText"]) {
            for (NSString *key in @[@"text",@"label"]) {
                id candidate=DyyinRead(view,key);
                if ([candidate isKindOfClass:NSAttributedString.class]) candidate=[candidate string];
                if ([candidate isKindOfClass:NSString.class] && [candidate length]) { text=candidate; break; }
            }
        }
        if (![text isKindOfClass:NSString.class] || ![text length]) continue;
        NSString *line=[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (line.length>600) line=[line substringToIndex:600];
        if (budget+line.length>7000 || texts.count>=64) break;
        if (line.length) { [texts addObject:line]; budget+=line.length; }
    }
    return texts.array;
}
static BOOL DyyinSLHas(NSArray *texts, NSString *needle) {
    for (NSString *text in texts) if ([text containsString:needle]) return YES;
    return NO;
}
static UIViewController *DyyinSLController(UIView *view) {
    for (UIResponder *r=view;r;r=r.nextResponder) if ([r isKindOfClass:UIViewController.class]) return (id)r;
    return nil;
}
static BOOL DyyinSLVisible(UIView *view) {
    if (!view.window || view.window.hidden) return NO;
    for (UIView *v=view;v;v=v.superview) if (v.hidden || v.alpha<.01) return NO;
    return YES;
}

static BOOL DyyinSLPageRoomEvidence(UIView *page,NSString *room,BOOL *known) {
    if (known) *known=NO;
    if (!page || !room.length) return NO;
    BOOL explicitRoom=NO;
    for (id value in @[DyyinRead(page,@"globalProps") ?: NSNull.null,DyyinRead(page,@"sourceData") ?: NSNull.null]) {
        if (![value isKindOfClass:NSDictionary.class]) continue;
        for (NSString *key in @[@"room_id",@"roomID",@"roomId",@"roomIdStr",@"room_id_str"]) {
            id raw=[value objectForKey:key]; if (!raw || raw==NSNull.null) continue;
            if (![room isEqual:DyyinLiveContextRoomID(raw)]) return NO;
            explicitRoom=YES;
        }
    }
    id url=DyyinRead(DyyinRead(page,@"params"),@"originURL");
    if ([url isKindOfClass:NSURL.class]) url=[url absoluteString];
    if ([url isKindOfClass:NSString.class] && [url length]<=32768) {
        NSURLComponents *parts=[NSURLComponents componentsWithString:url]; NSUInteger roomKeys=0;
        if (parts.queryItems.count>256) return NO;
        for (NSURLQueryItem *item in parts.queryItems) if ([item.name isEqual:@"room_id"]) {
            if (++roomKeys>1 || ![room isEqual:DyyinLiveContextRoomID(item.value)]) return NO;
            explicitRoom=YES;
        }
    }
    if (known) *known=explicitRoom;
    return YES;
}
static BOOL DyyinSLPageMatchesHost(UIView *page,UIViewController *host,NSString *room) {
    if (!host) return NO; BOOL explicitRoom=NO;
    if (!DyyinSLPageRoomEvidence(page,room,&explicitRoom)) return NO;
    if (explicitRoom) return YES;

    UIViewController *controller=DyyinSLController(page);
    NSMutableArray *controllers=controller ? [NSMutableArray arrayWithObject:controller] : [NSMutableArray new];
    for (NSUInteger i=0;i<controllers.count && i<16;i++) {
        id current=[controllers objectAtIndex:i]; if (current==host) return YES;
        for (NSString *key in @[@"parentViewController",@"presentingViewController"]) {
            id parent=DyyinRead(current,key);
            if ([parent isKindOfClass:UIViewController.class] && ![controllers containsObject:parent]) [controllers addObject:parent];
        }
    }
    return NO;
}

@interface DyyinSLCoordinatorV103 : NSObject
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,copy) NSString *room;
@property(nonatomic,copy) NSString *account;
@property(nonatomic) BOOL roomActive;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) NSTimer *actionTimer;
@property(nonatomic,strong) DyyinLiveFloatingButtonV103 *button;
@property(nonatomic,weak) DyyinSLPanelV103 *panel;
@property(nonatomic,weak) UIView *entry;
@property(nonatomic,weak) UIView *officialPage;
@property(nonatomic,strong) DyyinSLAutoV103 *automatic;
@property(nonatomic,copy) NSDictionary *groupState;
- (NSDictionary *)displayState;
@property(nonatomic,strong) NSMutableSet *automaticVisited;
@property(nonatomic,copy) NSArray<NSString *> *lastTexts;
@property(nonatomic,strong) NSMutableOrderedSet *notices;
@property(nonatomic,copy) NSString *roomTitle;
@property(nonatomic) NSUInteger visit;
@property(nonatomic) NSTimeInterval nextDiscoveryScan;
+ (instancetype)shared;
- (void)activate:(UIViewController *)host;
- (void)leave:(UIViewController *)host;
- (void)resign:(UIViewController *)host;
- (void)tick;
- (void)discoverEntry;
- (void)runAutomatic;
- (void)pauseAutomatic;
- (void)scheduleAutomatic;
- (void)clearState;
- (BOOL)canRun;
- (BOOL)isViewing;
- (void)publishStatus;
@end

@implementation DyyinSLCoordinatorV103
+ (instancetype)shared { static id value; static dispatch_once_t once; dispatch_once(&once,^{ value=[self new]; }); return value; }
- (instancetype)init {
    if ((self=[super init])) { _automatic=[DyyinSLAutoV103 new]; _automaticVisited=[NSMutableSet new]; _notices=[NSMutableOrderedSet new]; }
    return self;
}
- (NSDictionary *)displayState { return _groupState ?: _automatic.snapshot; }
- (void)clearState {  _groupState=nil; [_automatic observeViewingAccount:nil room:nil watching:NO now:NSProcessInfo.processInfo.systemUptime]; ++_visit; _lastTexts=nil; _entry=nil; _officialPage=nil; _roomTitle=nil; _nextDiscoveryScan=0; [_notices removeAllObjects]; }
- (void)activate:(UIViewController *)host {
    if (!NSThread.isMainThread || ![host isKindOfClass:UIViewController.class]) return;
    NSString *room=DyyinLiveContextRoomID(host), *account=DyyinCurrentAccountID() ?: @"";

    if ((room.length && ![_room isEqual:room]) || (account.length && ![_account isEqual:account]) || (!_host && _room.length)) {
        [self pauseAutomatic]; [self clearState];
    }
    _host=host; if (room.length) _room=room; if (account.length) _account=account; _roomActive=YES;
    [self tick];
    if (!_timer) { __weak typeof(self) weakSelf=self; _timer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *timer){ [weakSelf tick]; }];
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes]; }
}
- (void)resign:(UIViewController *)host {
    if (_host!=host) return;

    if (DyyinLiveAssistantPanelIsPresented(host) && !DyyinLiveAssistantPresentationBlocksAutomation(host)) { [_panel refresh]; return; }
    [self pauseAutomatic]; _roomActive=NO; _button.hidden=YES;
    [_panel refresh];
}
- (void)leave:(UIViewController *)host {
    if (_host!=host) return;
    [self pauseAutomatic]; [self clearState]; _roomActive=NO; _host=nil; _room=nil; _button.hidden=YES;
    [_timer invalidate]; _timer=nil; [_panel refresh];
}
- (BOOL)canRun { return DyyinBool(@"superLucky.enabled") && [self isViewing]; }
- (BOOL)isViewing {
    BOOL visible=DyyinSLVisible(_host.viewIfLoaded) ||
        (_panel.viewIfLoaded.window && DyyinLiveAssistantPanelMatches(_panel,_host));
    return _roomActive && _room.length &&
        UIApplication.sharedApplication.applicationState==UIApplicationStateActive && visible &&
        !_host.isBeingDismissed && !_host.isMovingFromParentViewController && !DyyinLiveIdentityGuestForRoom(_room) &&
        [_room isEqual:DyyinLiveContextRoomID(_host)] && [_account isEqual:DyyinCurrentAccountID() ?: @""];
}
- (void)open { DyyinPresentSuperLucky(DyyinTopController() ?: _host); }
- (void)pauseAutomatic {
    [_actionTimer invalidate]; _actionTimer=nil;
    [_automatic observeViewingAccount:_account room:_room watching:NO now:NSProcessInfo.processInfo.systemUptime];
    [_automatic synchronizeAccount:_account room:_room seed:nil active:NO now:NSProcessInfo.processInfo.systemUptime];
}
- (void)scheduleAutomatic {
    [_actionTimer invalidate]; _actionTimer=nil;
    double deadline=_automatic.nextWakeTime;
    if (![self canRun] || DyyinLiveIdentityAutomaticActionsPaused() || DyyinLiveIdentityBlocksAutomationForRoom(_room) || !isfinite(deadline) || deadline<=0) return;
    double delay=deadline-NSProcessInfo.processInfo.systemUptime;

    if (delay>=1) return;
    __weak typeof(self) weakSelf=self;
    _actionTimer=[NSTimer timerWithTimeInterval:MAX(0.01,delay) repeats:NO block:^(NSTimer *timer) {
        DyyinSLCoordinatorV103 *c=weakSelf;
        if (!c || c.actionTimer!=timer) return;
        c.actionTimer=nil; [c tick];
    }];
    [NSRunLoop.mainRunLoop addTimer:_actionTimer forMode:NSRunLoopCommonModes];
}
- (void)runAutomatic {
    UIViewController *host=_host;
    BOOL active=host && [self canRun] && !DyyinLiveIdentityAutomaticActionsPaused() && !DyyinLiveIdentityBlocksAutomationForRoom(_room); double now=NSProcessInfo.processInfo.systemUptime;
    NSDictionary *seed=nil;
    if (active && host) {
        NSArray *seeds=DyyinSLNativeSeeds(host,_entry,_room);
        seed=[_automatic seedFromCandidates:seeds account:_account room:_room now:now];

    }
    _automatic.operationDelay=DyyinNumber(@"superLucky.delay");
    _automatic.timing=DyyinTimingFor(@"superLucky");
    [_automatic synchronizeAccount:_account room:_room seed:seed active:active now:now];
    NSDictionary *command=[_automatic nextCommandAtTime:now];
    _groupState=DyyinSLGroupTick(host,_room,active,!command && !seed,_automatic.timing,[_automatic watchedAtTime:now]);
    if (seed) _groupState=nil;
    [self scheduleAutomatic];
    [self publishStatus];
    if (!command || !host || _host!=host || ![self canRun]) return;
    NSString *room=command[@"roomID"], *account=command[@"accountID"], *operation=command[@"operation"];
    if (![room isEqual:_room] || ![account isEqual:_account]) return;
    NSDictionary *followContext=DyyinSLNativeTaskContext(host,room,account);

    __weak typeof(self) weakSelf=self;
    void (^complete)(NSDictionary *,NSError *)=^(NSDictionary *response,NSError *error) {
        DyyinSLCoordinatorV103 *c=weakSelf; if (!c) return;

        BOOL current=[c canRun] && !DyyinLiveIdentityAutomaticActionsPaused() && !DyyinLiveIdentityBlocksAutomationForRoom(room) &&
            [room isEqual:c.room] && [account isEqual:c.account];
        if (!current) return;
        if ([c.automatic acceptResponse:response error:error command:command now:NSProcessInfo.processInfo.systemUptime]) {
            [c publishStatus];
            dispatch_async(dispatch_get_main_queue(),^{ [weakSelf tick]; });
        }
    };
    void (^execute)(void (^)(NSDictionary *,NSError *))=^(void (^reply)(NSDictionary *,NSError *)) {
        void (^received)(NSDictionary *,NSError *)=^(NSDictionary *response,NSError *error) {

            reply(response,error);
        };
        if ([operation isEqual:@"comment"]) DyyinSLNativeComment(host,room,command[@"body"][@"content"],^(BOOL success,NSError *error){ received(@{@"success":@(success)},error); });
        else if ([operation isEqual:@"watchHandoff"]) DyyinSLNativeWatchHandoff(host,room,command[@"seed"],command[@"body"],received);
        else if ([operation isEqual:@"shopFans"]) {
            NSString *label=command[@"body"][@"buttonLabel"];
            BOOL expected=[label isKindOfClass:NSString.class] && label.length<=128 && [label containsString:@"加入购物粉丝团"];
            if (!expected) {
                received(nil,[NSError errorWithDomain:@"dyyin.SuperLucky.Native" code:202
                    userInfo:@{NSLocalizedDescriptionKey:@"本轮购物粉丝团任务尚未确认",@"DyyinSLNativeRequestStarted":@NO}]);
                return;
            }

            NSMutableDictionary *body=[command[@"body"] mutableCopy]; [body removeObjectForKey:@"buttonLabel"];
            BOOL needsFollow=[label containsString:@"关注主播"] && [followContext[@"owner"] length]>0;

            __block BOOL completed=NO;
            DyyinSLNativeRequest(host,room,command[@"seed"],@"execute_task",body,^(NSDictionary *response,NSError *error) {
                if (completed) return; completed=YES;
                BOOL current=[account isEqual:DyyinCurrentAccountID()] && [room isEqual:DyyinLiveContextRoomID(host)];
                if (!current) {
                    received(nil,[NSError errorWithDomain:@"dyyin.SuperLucky.Native" code:2
                        userInfo:@{NSLocalizedDescriptionKey:@"直播间或账号已切换",@"DyyinSLNativeRequestStarted":@YES}]);
                    return;
                }
                id code=response[@"status_code"];
                BOOL acknowledged=!error && [code isKindOfClass:NSNumber.class] && [code doubleValue]==0;
                if (!acknowledged) { received(response,error); return; }
                DyyinSLRoomFollowResult followResult=DyyinSLRoomFollowUnavailable;
                if (needsFollow) {

                    followResult=DyyinSLFollowCurrentRoomOwner(host.viewIfLoaded,followContext[@"owner"]);

                }
                NSMutableDictionary *receipt=[response mutableCopy]; receipt[@"taskAcknowledged"]=@YES;
                receipt[@"followAction"]=followResult==DyyinSLRoomFollowDispatched ? @"dispatched" :
                    followResult==DyyinSLRoomFollowAlreadySatisfied ? @"already" : @"unavailable";
                received(receipt,nil);
            });
        }
        else DyyinSLNativeRequest(host,room,command[@"seed"],[operation isEqual:@"startWatch"] ? @"participate" : operation,command[@"body"],received);
    };
    execute(complete);
}
- (void)publishStatus {
    if (![self canRun]) return;
    if (!_roomTitle.length) _roomTitle=DyyinSLNativeRoomTitle(_host) ?: @"当前直播间";
    NSDictionary *state=[self displayState]; [DyyinSLRecordStore() observe:state roomTitle:_roomTitle time:NSDate.date.timeIntervalSince1970];

    NSString *activity=state[@"activityID"], *stage=state[@"status"];
    BOOL joined=[stage isEqual:@"joined"] && [state[@"hasParticipated"] boolValue];
    NSString *reminderRoom=[_room copy];
    if (joined && reminderRoom.length && DyyinBool(@"superLucky.drawReminder")) DyyinRememberDraw(@"superLucky",_account,reminderRoom,activity,
        DyyinSLSummary(state)[@"title"],DyyinSLNativeReminderOwner(_host,reminderRoom),[state[@"remainingSeconds"] doubleValue]);
    BOOL watching=[@[@"watching",@"verifyingWatch"] containsObject:stage ?: @""] &&
        [state[@"watchAdmitted"] boolValue] && [state[@"watchRequiredSeconds"] doubleValue]>0;
    if (!activity.length || (!joined && !watching && ![stage isEqual:@"skipped"])) return;
    NSString *noticeStage=watching ? [NSString stringWithFormat:@"watching/%@/%@",state[@"watchTaskKey"],state[@"watchRequiredSeconds"]] : stage;
    NSString *key=[NSString stringWithFormat:@"%@/%@/%@/%@",_account,_room,activity,noticeStage];
    if ([_notices containsObject:key]) return;
    [_notices addObject:key];
    while (_notices.count>512) [_notices removeObjectAtIndex:0];
    if ((joined || watching) && DyyinBool(@"superLucky.haptics")) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    NSString *kind=[state[@"kind"] isEqual:@"group"] ? @"团购福袋" : @"超级福袋";
    NSString *message=joined ? [kind stringByAppendingString:@"已参与\n报名已确认，请留在直播间等待开奖"] : watching ?
        [NSString stringWithFormat:@"当前超级福袋需观看直播%ld分钟",(long)([state[@"watchRequiredSeconds"] integerValue]/60)] : [NSString stringWithFormat:@"%@已跳过\n%@",kind,state[@"reasonText"] ?: @"参与条件暂未满足"];
    NSString *room=[_room copy], *account=[_account copy]; __weak typeof(self) weakSelf=self;
    NSUInteger visit=_visit;
    if (DyyinBool(@"superLucky.notifyResult")) DyyinEnqueueLiveToast([NSString stringWithFormat:@"%lu/%@",(unsigned long)visit,key],@"superLucky",message,joined,_host.viewIfLoaded.window,^BOOL{
        NSDictionary *current=weakSelf.automatic.snapshot;
        return weakSelf.visit==visit && [weakSelf canRun] && [weakSelf.room isEqual:room] && [weakSelf.account isEqual:account] && DyyinBool(@"superLucky.notifyResult") &&
            (!watching || ([current[@"activityID"] isEqual:activity] && [current[@"watchAdmitted"] boolValue] &&
                [current[@"watchTaskKey"] isEqual:state[@"watchTaskKey"]] && [current[@"watchRequiredSeconds"] isEqual:state[@"watchRequiredSeconds"]]));
    },nil);

}
- (void)tick {
    if (_host && _roomActive && DyyinBool(@"superLucky.enabled")) {
        NSString *room=DyyinLiveContextRoomID(_host), *account=DyyinCurrentAccountID() ?: @"";
        if ((room.length && ![_room isEqual:room]) || (account.length && ![_account isEqual:account])) {
            [self pauseAutomatic]; [self clearState];
            if (room.length) _room=room; if (account.length) _account=account;
        }
    }
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    [_automatic observeViewingAccount:_account room:_room watching:[self isViewing] now:now];
    if ([self canRun]) {
        BOOL entryValid=_entry && DyyinSLVisible(_entry) &&
            [_room isEqual:DyyinLiveContextRoomID(DyyinRead(_entry,@"room"))];
        BOOL pageValid=_officialPage && DyyinSLVisible(_officialPage) && DyyinSLPageMatchesHost(_officialPage,_host,_room);
        if (!entryValid) _entry=nil;
        if (!pageValid) _officialPage=nil;
        if (now>=_nextDiscoveryScan) {
            _nextDiscoveryScan=now+2.5;
            [self discoverEntry];
        }
    }
    else { _entry=nil; _officialPage=nil; }
    [self runAutomatic];
    UIView *parent=_host.viewIfLoaded;
    BOOL visible=[self canRun] && DyyinBool(@"superLucky.showEntry") && !DyyinLiveOverlaysHidden(_host) &&
        !DyyinLiveAssistantPresentationBlocksAutomation(_host) && !_panel.viewIfLoaded.window && (_entry || _officialPage || [[self displayState][@"detail"] isKindOfClass:NSDictionary.class]);
    if (!visible || !parent.window) { _button.hidden=YES; [_panel refresh]; return; }
    if (!_button) {
        _button=[[DyyinLiveFloatingButtonV103 alloc] initWithFrame:CGRectMake(0,0,44,44)];
        _button.positionKey=@"superLucky.entryPosition"; _button.overlayRole=DyyinLiveOverlayRoleSuperLucky;
        [_button addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
        _button.accessibilityHint=@"点按查看活动与参与条件；可拖动，直播空白处双指双击隐藏或显示";
    }
    if (_button.superview!=parent) [parent addSubview:_button];
    NSDictionary *state=[self displayState]; BOOL watching=[state[@"watchAdmitted"] boolValue];
    _button.hidden=NO; _button.symbol.image=[UIImage systemImageNamed:watching ? @"hourglass" : @"gift.fill"]; _button.symbol.tintColor=DyyinAccent();
    id remaining=state[watching ? @"watchRemainingSeconds" : @"remainingSeconds"];
    NSInteger seconds=[remaining isKindOfClass:NSNumber.class] ? (NSInteger)ceil(MAX(0,MIN(604800,[remaining doubleValue]))) : -1;
    _button.detail.text=watching ? (seconds>0 ? [NSString stringWithFormat:@"待%02ld:%02ld",(long)(seconds/60),(long)(seconds%60)] : @"核对中") :
        DyyinBool(@"superLucky.compact") ? @"" : seconds>=0 ? [NSString stringWithFormat:@"%02ld:%02ld",(long)(seconds/60),(long)(seconds%60)] : @"超级福袋";
    _button.accessibilityLabel=[NSString stringWithFormat:@"超级福袋，%@，%@",state[@"statusText"] ?: @"等待活动",DyyinSLSummary(state)[@"countdown"]];
    [_button setNeedsLayout]; [_button fitInParent]; [parent bringSubviewToFront:_button]; [_panel refresh];

}
- (void)discoverEntry {

    NSMutableArray<UIView *> *entries=[NSMutableArray new], *pages=[NSMutableArray new];
    _lastTexts=nil;
    for (UIWindow *window in _host.viewIfLoaded.window.windowScene.windows) {
        if (window.hidden) continue;
        for (UIView *view in DyyinSLViews(window,1800)) {
            if (!DyyinSLVisible(view)) continue;
            BOOL entry=[view isKindOfClass:NSClassFromString(@"IESLiveConfigurableShortTouchView")];
            BOOL popup=[view isKindOfClass:NSClassFromString(@"BDXLynxView")] &&
                [DyyinSLController(view) isKindOfClass:NSClassFromString(@"BDXPopupViewController")];
            if (!entry && !popup) continue;
            if (entry && ![_room isEqual:DyyinLiveContextRoomID(DyyinRead(view,@"room"))]) continue;
            if (popup && !DyyinSLPageMatchesHost(view,_host,_room)) continue;
            NSArray *texts=DyyinSLTexts(view);
            id name=DyyinRead(DyyinRead(DyyinRead(view,@"area"),@"shortTouchInfo"),@"accessibleName");
            BOOL named=DyyinSLHas(texts,@"超级福袋") || DyyinSLHas(texts,@"团购福袋") ||
                ([name isKindOfClass:NSString.class] && ([name containsString:@"超级福袋"] || [name containsString:@"团购福袋"]));
            if (!named && !(entry && DyyinSLNativeEntryHasActivity(view,_room))) continue;
            if ([name isKindOfClass:NSString.class] && [name length]) texts=[texts arrayByAddingObject:name];
            if (entry) [entries addObject:view];
            else [pages addObject:view];
            if ((popup || !_lastTexts.count) && ![_lastTexts isEqual:texts]) {
                _lastTexts=texts;
            }
        }
    }
    _entry=entries.firstObject; _officialPage=pages.firstObject;
}

@end

void DyyinPresentSuperLucky(UIViewController *source) {
    if (!NSThread.isMainThread || !source) return;
    DyyinSLCoordinatorV103 *c=DyyinSLCoordinatorV103.shared;
    if (c.panel.viewIfLoaded.window) return;
    DyyinSLPanelV103 *panel=[DyyinSLPanelV103 new]; c.panel=panel; __weak DyyinSLPanelV103 *weakPanel=panel;
    NSString *room=[c.room copy], *account=[c.account copy]; __weak DyyinSLCoordinatorV103 *weakCoordinator=c;
    panel.snapshotProvider=^NSDictionary *{
        DyyinSLCoordinatorV103 *current=weakCoordinator;
        BOOL bound=[room isEqual:current.room] && [account isEqual:current.account] &&
            [account isEqual:DyyinCurrentAccountID() ?: @""] && [room isEqual:DyyinLiveContextRoomID(current.host)];
        NSDictionary *state=bound ? [current displayState] : @{};
        if (bound && !state[@"detail"] && DyyinSLHas(current.lastTexts,@"团购福袋")) {
            NSMutableDictionary *display=[state mutableCopy]; display[@"title"]=@"团购福袋";
            display[@"statusText"]=@"已发现团购福袋，尚未取得可自动参与的活动数据；可从直播间原有福袋入口查看。";
            state=display;
        }

        return @{@"snapshot":state,@"roomTitle":bound ? current.roomTitle ?: @"当前直播间" : @"直播间已切换"};
    };
    panel.dismissed=^{ if (weakCoordinator.panel==weakPanel) weakCoordinator.panel=nil; [weakCoordinator tick]; };
    panel.modalPresentationStyle=UIModalPresentationOverFullScreen; panel.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    DyyinLiveAssistantPanelRegister(panel,c.host); [source presentViewController:panel animated:YES completion:nil]; [c tick];

}
static const char *SLType(const char *type) { while (type && *type && strchr("rnNoORV",*type)) type++; return type ?: ""; }
static BOOL SLTypeIs(const char *actual,NSString *expected) {
    actual=SLType(actual);
    if ([expected isEqual:@"@"]) return actual[0]=='@';
    if ([expected isEqual:@"B"]) return !strcmp(actual,"B") || !strcmp(actual,"c");
    if ([expected isEqual:@"CGSize"]) return !strcmp(actual,@encode(CGSize));
    if ([expected isEqual:@"CGRect"]) return !strcmp(actual,@encode(CGRect));
    return !strcmp(actual,expected.UTF8String);
}
static BOOL DyyinSLSignature(Class cls,SEL selector,NSString *result,NSArray<NSString *> *arguments) {
    Method method=cls ? class_getInstanceMethod(cls,selector) : NULL; if (!method) return NO;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (!SLTypeIs(sig.methodReturnType,result) || sig.numberOfArguments!=arguments.count+2) return NO;
        for (NSUInteger i=0;i<arguments.count;i++) if (!SLTypeIs([sig getArgumentTypeAtIndex:i+2],arguments[i])) return NO;
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
static IMP DyyinSLOrigAppear,DyyinSLOrigActive,DyyinSLOrigResign,DyyinSLOrigLeave;
static void DyyinSLAppeared(id host,SEL selector,BOOL animated) {
    ((void(*)(id,SEL,BOOL))DyyinSLOrigAppear)(host,selector,animated); [DyyinSLCoordinatorV103.shared activate:host];
}
static void DyyinSLActive(id host,SEL selector,id room) {
    ((void(*)(id,SEL,id))DyyinSLOrigActive)(host,selector,room); [DyyinSLCoordinatorV103.shared activate:host];
}
static void DyyinSLResign(id host,SEL selector,id room) {
    [DyyinSLCoordinatorV103.shared resign:host]; ((void(*)(id,SEL,id))DyyinSLOrigResign)(host,selector,room);
}
static void DyyinSLLeave(id host,SEL selector) { [DyyinSLCoordinatorV103.shared leave:host]; ((void(*)(id,SEL))DyyinSLOrigLeave)(host,selector); }
static void DyyinSLHook(NSString *clsName,NSString *method,NSString *result,NSArray *args,IMP hook,IMP *original) {
    if (*original) return;
    Class cls=NSClassFromString(clsName); SEL sel=NSSelectorFromString(method);
    BOOL ok=DyyinSLSignature(cls,sel,result,args) && DyyinHook(cls,sel,hook,original);
    DyyinRecordHook([NSString stringWithFormat:@"超级福袋 / %@.%@",clsName,method],ok);
}
void DyyinInstallSuperLuckyHooks(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallSuperLuckyHooks(); }); return; }
    DyyinInstallSLGroupHooks();
    DyyinSLHook(@"IESLiveAudienceViewController",@"viewDidAppear:",@"v",@[@"B"],(IMP)DyyinSLAppeared,&DyyinSLOrigAppear);
    DyyinSLHook(@"IESLiveAudienceViewController",@"roomDidBecomeActive:",@"v",@[@"@"],(IMP)DyyinSLActive,&DyyinSLOrigActive);
    DyyinSLHook(@"IESLiveAudienceViewController",@"roomWillResignActive:",@"v",@[@"@"],(IMP)DyyinSLResign,&DyyinSLOrigResign);
    DyyinSLHook(@"IESLiveAudienceViewController",@"onStartLeaveRoomAnimation",@"v",@[],(IMP)DyyinSLLeave,&DyyinSLOrigLeave);
    static dispatch_once_t once; dispatch_once(&once,^{
        NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
        [nc addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note){
            [DyyinSLCoordinatorV103.shared pauseAutomatic]; DyyinSLCoordinatorV103.shared.button.hidden=YES;
        }];
        for (NSNotificationName name in @[DyyinPreferencesChangedNotification,DyyinLiveOverlaysVisibilityDidChangeNotification,UIApplicationDidBecomeActiveNotification])
            [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note){ [DyyinSLCoordinatorV103.shared tick]; }];
    });
}
