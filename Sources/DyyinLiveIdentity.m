// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveIdentity.h"
#import "DyyinLiveIdentityPolicy.h"
#import "DyyinLiveIdentityScope.h"
#import "DyyinLiveIdentityPresentation.h"
#import "DyyinAccountScope.h"
#import "DyyinLiveTools.h"
#import "DyyinLiveInfo.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinLiveGuest.h"
#import "DyyinLivePreviewSession.h"
#import "DyyinCore.h"
#import "DyyinLiveFloatingButton.h"
#import "DyyinLiveOverlays.h"
#import <QuartzCore/QuartzCore.h>
#import <stdatomic.h>
#import <string.h>

@protocol DyyinIdentityClientV103 <NSObject>
- (instancetype)initWithConfig:(id)config netConfig:(id)net decoder:(id)decoder;
- (instancetype)initWithConfig:(id)config receiver:(id)receiver diContext:(id)context;
@end

typedef void (^DyyinIdentityEntryFinish)(id room, id error);
typedef void (^DyyinIdentityExitFinish)(BOOL success);
static char DyyinIdentityStateKey, DyyinIdentityDecoderKey, DyyinIdentitySuspendedKey, DyyinIdentityRequestKey, DyyinIdentityObjectSessionKey, DyyinIdentityEntryAllowedKey, DyyinIdentityServiceIdentityKey, DyyinIdentityRoomScopeKey;
static char DyyinIdentityEntryContextKey;
static NSString *const DyyinIdentityEntryThreadKey=@"dyyin.liveIdentity.entry";
static NSHashTable *DyyinIdentityStates;
static NSMutableSet *DyyinIdentityInstalled;
static atomic_bool DyyinIdentityAutomationBlocked;
static NSSet<NSString *> *DyyinIdentityBlockedRooms;
static DyyinLiveIdentityScopeV103 *DyyinIdentityScope(void) {
    static DyyinLiveIdentityScopeV103 *scope; static dispatch_once_t once;
    dispatch_once(&once, ^{ scope=[DyyinLiveIdentityScopeV103 new]; });
    return scope;
}
void DyyinLiveIdentityPerformForRoom(NSString *roomID, BOOL guest, dispatch_block_t action) {
    if (!action) return;
    id previous=[DyyinIdentityScope() pushRequestGuest:guest roomID:roomID];
    @try { action(); }
    @finally { [DyyinIdentityScope() restoreRequestContext:previous]; }
}
static NSString *DyyinIdentityRoom(id obj);
static BOOL DyyinIdentityDefaultGuest(void) {
    return DyyinBool(@"liveTools.stealth") &&
        [DyyinString(@"liveTools.defaultIdentity") isEqualToString:@"guest"];
}
BOOL DyyinLiveIdentityGuestForRoom(NSString *roomID) {
    return [DyyinIdentityScope() guestForRoomID:roomID defaultGuest:DyyinIdentityDefaultGuest()];
}
void DyyinLiveIdentityForgetRoomID(NSString *roomID) {
    [DyyinIdentityScope() forgetRoomID:roomID];
}
void DyyinLiveIdentityAssociateRoom(id object, NSString *roomID) {
    if (!object || !roomID.length) return;
    objc_setAssociatedObject(object,&DyyinIdentityRoomScopeKey,roomID,OBJC_ASSOCIATION_COPY_NONATOMIC);
    for (NSString *key in @[@"appInfo",@"imAppInfo",@"applicationInfo",@"imConfig",@"bizConfig",@"messageConfig",@"config"]) {
        id nested=DyyinLiveRoomValue(object,key);
        NSString *className=nested ? NSStringFromClass([nested class]) : @"";
        if (nested && ([className containsString:@"IESLiveIMAppInfo"] ||
            [className containsString:@"IESLiveIMConfig"] || [className containsString:@"IESLiveIMMessageConfig"]))
            objc_setAssociatedObject(nested,&DyyinIdentityRoomScopeKey,roomID,OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
}
static NSString *DyyinIdentityRoomScope(id object) {
    if (!object) return nil;
    id scoped=objc_getAssociatedObject(object,&DyyinIdentityRoomScopeKey);
    if ([scoped isKindOfClass:NSString.class] && [scoped length]) return scoped;
    NSString *room=DyyinIdentityRoom(object);
    if (room.length) return room;
    for (NSString *key in @[@"roomModel",@"room",@"context"]) {
        room=DyyinIdentityRoom(DyyinLiveRoomValue(object,key));
        if (room.length) return room;
    }
    return nil;
}
BOOL DyyinLiveIdentityGuestForObjects(id object, id context) {
    NSString *room=DyyinIdentityRoomScope(object) ?: DyyinIdentityRoomScope(context);

    if (!room.length) {
        NSString *name=object ? NSStringFromClass(object_getClass(object)) : @"";
        if ([name hasPrefix:@"IESLiveIM"] || [name hasPrefix:@"HTSLiveMessageActionCreator"])
            room=[DyyinIdentityScope() currentRoomID];
    }
    return room.length && DyyinLiveIdentityGuestForRoom(room);
}
BOOL DyyinLiveIdentitySetNextRoomGuest(NSString *roomID, BOOL guest) {
    return [DyyinIdentityScope() setNextRoomGuest:guest roomID:roomID];
}
id DyyinLiveIdentityPrepareNextRoom(NSString *roomID, BOOL guest) {
    return [DyyinIdentityScope() prepareNextRoomGuest:guest roomID:roomID];
}
void DyyinLiveIdentityCancelNextRoom(NSString *roomID, id token) {
    [DyyinIdentityScope() cancelNextRoomID:roomID token:token];
}
void DyyinLiveIdentityAbandonNextRoom(NSString *roomID, id token) {
    [DyyinIdentityScope() abandonNextRoomID:roomID token:token];
}
id DyyinLiveIdentityRetainPlaybackRoom(NSString *roomID, BOOL guest) {
    return [DyyinIdentityScope() retainPlaybackRoomID:roomID guest:guest];
}
void DyyinLiveIdentityReleasePlaybackRoom(id token) { [DyyinIdentityScope() releasePlaybackToken:token]; }
BOOL DyyinLiveIdentityHasRoom(NSString *roomID) { return [DyyinIdentityScope() hasRoom:roomID]; }
static BOOL DyyinIdentitySignature(Class cls, SEL sel, const char *result, const char *args) {
    Method method=cls ? class_getInstanceMethod(cls,sel) : NULL;
    if (!method || method_getNumberOfArguments(method)!=strlen(args)+2) return NO;
    char type[64]; method_getReturnType(method,type,sizeof(type));
    if (!strchr(result,type[0])) return NO;
    for (size_t i=0;i<strlen(args);i++) {
        method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
        if (args[i]=='B' ? (type[0]!='B' && type[0]!='c') : type[0]!=args[i]) return NO;
    }
    return YES;
}
static BOOL DyyinIdentityCan(id obj, NSString *selector, const char *result, const char *args) {
    if (!obj) return NO;
    SEL sel=NSSelectorFromString(selector);

    @try {
        if (![obj respondsToSelector:sel]) return NO;
        NSMethodSignature *sig=[obj methodSignatureForSelector:sel];
        if (!sig || sig.numberOfArguments!=strlen(args)+2 || !strchr(result,sig.methodReturnType[0])) return NO;
        for (size_t i=0;i<strlen(args);i++) {
            char t=[sig getArgumentTypeAtIndex:i+2][0];
            if (args[i]=='B' ? t!='B' && t!='c' : t!=args[i]) return NO;
        }
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
static void DyyinIdentityCall(id obj, NSString *selector) {
    if (DyyinIdentityCan(obj,selector,"v","")) ((void (*)(id,SEL))objc_msgSend)(obj,NSSelectorFromString(selector));
}

static void DyyinIdentityStartMessages(id creator) {
    DyyinIdentityCall(creator,@"start");
    DyyinIdentityCall(creator,@"startMessageDispatch");
    DyyinIdentityCall(creator,@"startMessageDispatchSync");
}
static void DyyinIdentitySet(id obj, NSString *selector, id value) {
    if (DyyinIdentityCan(obj,selector,"v","@")) ((void (*)(id,SEL,id))objc_msgSend)(obj,NSSelectorFromString(selector),value);
}
static void DyyinIdentityMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block(); else dispatch_async(dispatch_get_main_queue(),block);
}
static BOOL DyyinIdentityAccountMatches(NSString *account, NSUInteger generation) {
    (void)DyyinCurrentAccountID();
    NSUInteger current=0;
    NSString *identifier=DyyinAccountScopeCaptureKnownID(&current);
    return current==generation && [(account ?: @"") isEqual:(identifier ?: @"")];
}
static NSString *DyyinIdentityRoom(id obj) { return DyyinLiveContextRoomID(obj); }

static BOOL DyyinIdentityClaimSuspension(id object, id __autoreleasing *session) {
    @synchronized (object) {
        if ([objc_getAssociatedObject(object,&DyyinIdentitySuspendedKey) boolValue]) return NO;
        if (session) *session=objc_getAssociatedObject(object,&DyyinIdentityObjectSessionKey);
        objc_setAssociatedObject(object,&DyyinIdentitySuspendedKey,@YES,OBJC_ASSOCIATION_RETAIN);
        return YES;
    }
}
static BOOL DyyinIdentitySuspensionMatches(id object, id session) {
    return objc_getAssociatedObject(object,&DyyinIdentityObjectSessionKey)==session &&
        [objc_getAssociatedObject(object,&DyyinIdentitySuspendedKey) boolValue];
}
@interface DyyinIdentityStateV103 : NSObject {
@public DyyinIdentityTransaction _transaction;
}
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,copy) NSString *roomID;
@property(nonatomic,strong) NSObject *identityToken;
@property(nonatomic,strong) DyyinLiveFloatingButtonV103 *button;
@property(nonatomic,strong) NSTimer *deadlineTimer;
@property(nonatomic,strong) id creator;
@property(nonatomic,strong) id service;
@property(nonatomic,strong) id decoder;
@property(nonatomic,strong) id config;
@property(nonatomic,strong) id receiver, previousClient, diContext;
@property(nonatomic) BOOL usesMessageClient;
@property(nonatomic,copy) NSString *accountID;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic) BOOL targetGuest;
@property(nonatomic) BOOL entryCaptured;
@property(nonatomic) BOOL riskNotified;
@property(nonatomic) BOOL failureHandled;
- (void)refresh;
- (void)switchIdentity;
- (void)stopConnections;
- (void)setConnectionsSuspended:(BOOL)suspended;
- (void)fail:(NSString *)message;
- (BOOL)isCurrent;
- (void)receivedEntry:(id)room error:(id)error ticket:(uint64_t)ticket;
- (void)invalidate;
@end
static void DyyinIdentityPublish(void) {
    NSMutableSet<NSString *> *rooms=[NSMutableSet set];
    for (DyyinIdentityStateV103 *s in DyyinIdentityStates.allObjects)
        if (s.owner && s.roomID.length && (DyyinIdentityBusy(s->_transaction) || s->_transaction.phase==DyyinIdentityBlocked))
            [rooms addObject:s.roomID];
    BOOL roomsChanged;
    @synchronized(DyyinIdentityScope()) {
        roomsChanged=![DyyinIdentityBlockedRooms isEqualToSet:rooms];
        DyyinIdentityBlockedRooms=[rooms copy];
    }
    BOOL blocked=rooms.count!=0;
    BOOL changed=atomic_exchange(&DyyinIdentityAutomationBlocked,blocked)!=blocked;
    if (!changed && !roomsChanged) return;
    [NSNotificationCenter.defaultCenter postNotificationName:DyyinPreferencesChangedNotification object:nil userInfo:@{@"key":@"liveTools.identityState"}];
}
BOOL DyyinLiveIdentityBlocksAutomation(void) { return atomic_load(&DyyinIdentityAutomationBlocked); }
BOOL DyyinLiveIdentityBlocksAutomationForRoom(NSString *roomID) {
    if (!roomID.length) return DyyinLiveIdentityBlocksAutomation();
    if (DyyinLiveIdentityGuestForRoom(roomID)) return YES;

    @synchronized(DyyinIdentityScope()) {
        return [DyyinIdentityBlockedRooms containsObject:roomID];
    }
}
BOOL DyyinLiveIdentityAutomaticActionsPaused(void) {

    return atomic_load(&DyyinIdentityAutomationBlocked) || DyyinLiveToolsStealthActive();
}
@implementation DyyinIdentityStateV103
- (instancetype)init {
    if ((self=[super init])) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overlaysChanged:) name:DyyinLiveOverlaysVisibilityDidChangeNotification object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [DyyinIdentityScope() clearToken:self.identityToken];
    [self.deadlineTimer invalidate]; [self.button removeFromSuperview];
}
- (void)overlaysChanged:(NSNotification *)notification {
    if (notification.object==self.owner.viewIfLoaded) [self refresh];
}
- (BOOL)isCurrent { return DyyinLiveToolsOwnerIsCurrent(self.owner,self.roomID); }
- (void)refresh {
    if (!DyyinIdentityBusy(_transaction) && _transaction.phase!=DyyinIdentityBlocked)
        DyyinLiveIdentityPresentationBind(self.owner,self.roomID,self.identityToken,DyyinLiveIdentityGuestForRoom(self.roomID));
    UIView *view=self.owner.viewIfLoaded;

    BOOL show=DyyinBool(@"liveTools.identityButton") && self.roomID.length && view.window &&
        !self.owner.isBeingDismissed && UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    if (!show) { [self.button removeFromSuperview]; return; }
    if (!self.button) {
        self.button=[[DyyinLiveFloatingButtonV103 alloc] initWithFrame:CGRectZero];
        self.button.positionKey=@"liveTools.identityPosition"; self.button.overlayRole=DyyinLiveOverlayRoleIdentity;
        self.button.accessibilityHint=@"点按切换当前直播间身份，可拖动位置";
        [self.button addTarget:self action:@selector(switchIdentity) forControlEvents:UIControlEventTouchUpInside];
    }
    BOOL guest=DyyinLiveIdentityGuestForRoom(self.roomID);
    self.button.symbol.image=[UIImage systemImageNamed:guest ? @"eye.slash" : @"person.crop.circle"];
    self.button.detail.text=guest ? @"游客" : @"账号";
    self.button.symbol.tintColor=guest ? [DyyinAccent() resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]] : UIColor.whiteColor;
    self.button.accessibilityLabel=guest ? @"当前游客身份，切换为账号" : @"当前账号身份，切换为游客";
    self.button.busy=DyyinIdentityBusy(_transaction);
    BOOL modal=NO;
    for (UIViewController *owner=self.owner; owner; owner=owner.parentViewController)
        if (owner.presentedViewController && !owner.presentedViewController.isBeingDismissed) { modal=YES; break; }
    self.button.hidden=![self isCurrent] || modal || DyyinLiveOverlaysHidden(self.owner);
    if (_transaction.phase==DyyinIdentityBlocked) {
        self.button.symbol.image=[UIImage systemImageNamed:@"exclamationmark.circle"];
        self.button.detail.text=@"暂停";
        self.button.accessibilityLabel=@"直播连接已暂停";
    }
    if (self.button.superview!=view) [view addSubview:self.button];
    [self.button fitInParent]; [view bringSubviewToFront:self.button];
}

- (void)setConnectionsSuspended:(BOOL)suspended {
    id creator=self.creator ?: DyyinLiveRoomValue(self.owner,@"messageActionCreator");
    id process=DyyinLiveRoomValue(self.owner,@"enterProcess"), guarder=DyyinLiveRoomValue(process,@"roomGuarder");
    for (id object in @[creator ?: NSNull.null, process ?: NSNull.null, guarder ?: NSNull.null,
                        DyyinLiveRoomValue(guarder,@"audiencePing") ?: NSNull.null,
                        DyyinLiveRoomValue(creator,@"imClient") ?: NSNull.null]) {
        if (object==NSNull.null) continue;
        objc_setAssociatedObject(object,&DyyinIdentitySuspendedKey,suspended ? @YES : nil,OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(object,&DyyinIdentityObjectSessionKey,self.identityToken,OBJC_ASSOCIATION_RETAIN);
    }
    if (process) objc_setAssociatedObject(process,&DyyinIdentityEntryAllowedKey,nil,OBJC_ASSOCIATION_RETAIN);
}
- (void)stopConnections {
    id creator=self.creator ?: DyyinLiveRoomValue(self.owner,@"messageActionCreator");
    DyyinIdentityCall(creator,@"stop");
    id guarder=DyyinLiveRoomValue(DyyinLiveRoomValue(self.owner,@"enterProcess"),@"roomGuarder");
    DyyinIdentityCall(guarder,@"cancelPermissionTimer");
    DyyinIdentityCall(DyyinLiveRoomValue(guarder,@"audiencePing"),@"stopAudiencePing");
}
- (void)fail:(NSString *)message {
    if (!self.roomID.length || self.failureHandled ||
        ![self.roomID isEqualToString:DyyinIdentityRoom(self.owner)]) return;
    self.failureHandled=YES;
    DyyinLiveIdentityPresentationSuspend(self.owner);
    [self setConnectionsSuspended:YES];
    _transaction.phase=DyyinIdentityBlocked; ++_transaction.generation;
    [self.deadlineTimer invalidate]; self.deadlineTimer=nil;
    [self stopConnections];
    [self refresh]; DyyinIdentityPublish();
    if (!self.riskNotified) {
        self.riskNotified=YES;
        DyyinShowToast(@"liveIdentity",message,NO,NO);
        [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeWarning];
    }
}
- (void)switchIdentity {
    if (!DyyinBool(@"liveTools.identityButton")) { [self refresh]; return; }
    if (_transaction.phase==DyyinIdentityBlocked) { DyyinToast(@"当前连接已暂停，请退出直播间后重新进入"); return; }
    if (DyyinIdentityBusy(_transaction)) { DyyinToast(@"正在切换身份，请稍候"); return; }
    if (![self isCurrent]) { DyyinToast(@"直播间尚未就绪，请稍后再试"); return; }
    if (self.owner.presentedViewController) { DyyinToast(@"请先关闭当前弹窗"); return; }
    [DyyinIdentityScope() bindRoomID:self.roomID token:self.identityToken defaultGuest:DyyinIdentityDefaultGuest()];
    BOOL target=!DyyinLiveIdentityGuestForRoom(self.roomID);
    NSString *problem=target ? DyyinLiveGuestConfigurationProblem() : nil;
    if (problem.length) { DyyinToast(problem); return; }
    if (!target && !DyyinCurrentAccountID().length) { DyyinToast(@"请先返回首页登录账号"); return; }
    id process=DyyinLiveRoomValue(self.owner,@"enterProcess");
    id creator=DyyinLiveRoomValue(self.owner,@"messageActionCreator");
    id service=DyyinLiveRoomValue(self.owner,@"roomModel");
    id oldClient=DyyinLiveRoomValue(creator,@"imClient");
    id decoder=objc_getAssociatedObject(creator,&DyyinIdentityDecoderKey) ?: objc_getAssociatedObject(oldClient,&DyyinIdentityDecoderKey);
    if (!decoder) decoder=DyyinLiveRoomValue(DyyinLiveRoomValue(oldClient,@"imConfig"),@"decoder");
    id config=DyyinLiveRoomValue(creator,@"messageConfig") ?: DyyinLiveRoomValue(oldClient,@"bizConfig");
    Class messageClass=NSClassFromString(@"IESLiveIMMessageClient");
    BOOL messageClient=messageClass && [oldClient isKindOfClass:messageClass];
    id receiver=messageClient ? DyyinLiveRoomValue(oldClient,@"receiver") : creator;
    id context=DyyinLiveRoomValue(oldClient,@"attachingDIContext") ?: DyyinLiveRoomValue(creator,@"attachingDIContext");
    Class clientClass=messageClient ? messageClass : NSClassFromString(@"IESLiveIMBaseClient");
    BOOL clientReady=messageClient ?
        DyyinIdentitySignature(clientClass,NSSelectorFromString(@"initWithConfig:receiver:diContext:"),"@","@@@") :
        (DyyinIdentityCan(creator,@"setUseUnifiedClient:","v","B") &&
         DyyinIdentitySignature(clientClass,NSSelectorFromString(@"initWithConfig:netConfig:decoder:"),"@","@@@") &&
         DyyinIdentitySignature(clientClass,NSSelectorFromString(@"setDataReceiver:"),"v","@"));
    BOOL ready=clientReady && DyyinIdentityCan(service,@"exitRoom:","v","@") &&
        DyyinIdentityCan(process,@"enterRoomWithoutDispatch","v","") &&
        DyyinIdentityCan(creator,@"stop","v","") && DyyinIdentityCan(creator,@"start","v","") &&
        DyyinIdentityCan(creator,@"startMessageDispatch","v","") &&
        DyyinIdentityCan(creator,@"setImClient:","v","@") &&
        [DyyinIdentityInstalled containsObject:@"IESLiveRoomService.enterRoomWithRequestModel:finish:"];
    BOOL decoderReady=messageClient ? context!=nil : decoder!=nil;
    DyyinRecordHook(@"LiveIdentity.currentRoomSwitch",ready && decoderReady && config && receiver);
    if (!ready || !decoderReady || !config || !receiver || ![DyyinIdentityRoom(service) isEqualToString:self.roomID]) {
        DyyinToast(@"当前直播连接尚未就绪，请稍后重试"); return;
    }
    self.creator=creator; self.service=service; self.decoder=decoder; self.config=config;
    self.receiver=receiver; self.previousClient=oldClient; self.diContext=context; self.usesMessageClient=messageClient;
    for (id object in @[creator ?: NSNull.null,oldClient ?: NSNull.null,config ?: NSNull.null,
                        process ?: NSNull.null,service ?: NSNull.null,receiver ?: NSNull.null])
        if (object!=NSNull.null) DyyinLiveIdentityAssociateRoom(object,self.roomID);
    (void)DyyinCurrentAccountID();
    NSUInteger accountGeneration=0;
    self.accountID=DyyinAccountScopeCaptureKnownID(&accountGeneration); self.accountGeneration=accountGeneration;
    self.targetGuest=target; self.entryCaptured=NO;
    self.failureHandled=NO; self.riskNotified=NO;
    uint64_t ticket=DyyinIdentityBegin(&_transaction,CACurrentMediaTime()); if (!ticket) return;
    DyyinLiveIdentityPresentationSuspend(self.owner);

    [self setConnectionsSuspended:YES];
    [self stopConnections]; DyyinIdentityPublish(); [self refresh];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    DyyinShowToast(@"liveIdentity",@"正在结束旧连接并切换身份…",YES,NO);
    __weak typeof(self) weakSelf=self;
    self.deadlineTimer=[NSTimer scheduledTimerWithTimeInterval:.5 repeats:YES block:^(NSTimer *timer) {
        DyyinIdentityStateV103 *s=weakSelf;
        if (!s) { [timer invalidate]; return; }
        if (DyyinIdentityExpire(&s->_transaction,CACurrentMediaTime())) [s fail:@"切换超时，已暂停自动请求。请退出直播间后重试"];
    }];
    ((void (*)(id,SEL,DyyinIdentityExitFinish))objc_msgSend)(service,NSSelectorFromString(@"exitRoom:"),[^(BOOL success) {
        DyyinIdentityMain(^{
            DyyinIdentityStateV103 *s=weakSelf;
            if (!s || s->_transaction.generation!=ticket || s->_transaction.phase!=DyyinIdentityLeaving) return;
            if (![s isCurrent] || !DyyinIdentityAccountMatches(s.accountID,s.accountGeneration)) {
                [s fail:@"房间或账号已变化，本次切换已停止"]; return;
            }
            if (!DyyinIdentityLeft(&s->_transaction,ticket,success,CACurrentMediaTime())) {
                [s fail:@"旧连接退出未确认，已停止切换。请退出直播间后重试"]; return;
            }

            if (![DyyinIdentityScope() setGuest:s.targetGuest token:s.identityToken]) {
                [s fail:@"房间已变化，本次切换已停止"]; return;
            }
            id previous=[DyyinIdentityScope() pushRequestGuest:s.targetGuest roomID:s.roomID];
            @try {

            id<DyyinIdentityClientV103> client=s.usesMessageClient ?
                [(id<DyyinIdentityClientV103>)[clientClass alloc] initWithConfig:s.config receiver:s.receiver diContext:s.diContext] :
                [(id<DyyinIdentityClientV103>)[clientClass alloc] initWithConfig:s.config netConfig:s.creator decoder:s.decoder];
            if (!client) { [s fail:@"直播连接未能重建，请退出直播间后重新进入"]; return; }
            DyyinLiveIdentityAssociateRoom(client,s.roomID);
            DyyinLiveIdentityAssociateRoom(s.config,s.roomID);
            objc_setAssociatedObject(client,&DyyinIdentityObjectSessionKey,s.identityToken,OBJC_ASSOCIATION_RETAIN);
            objc_setAssociatedObject(client,&DyyinIdentitySuspendedKey,@YES,OBJC_ASSOCIATION_RETAIN);
            if (s.usesMessageClient) {

                for (NSString *key in @[@"httpFetchParamsCallback",@"wsFetchParamsCallback",@"heartbeatData",
                    @"firstFetchProcess",@"wrdsPreloadRoomIdArray",@"wrdsPreloadRangeN",@"enableStartEarlier",
                    @"memberEnterFilter",@"memberEnterDiscard",@"messageFrequency"]) {
                    id value=DyyinLiveRoomValue(s.previousClient,key); if (value) DyyinWrite(client,key,value);
                }
                if (!s.targetGuest && DyyinLiveRoomValue(s.previousClient,@"decisionService"))
                    DyyinIdentityCall(client,@"setupDecisionService");
            } else {
                ((void (*)(id,SEL,BOOL))objc_msgSend)(s.creator,NSSelectorFromString(@"setUseUnifiedClient:"),NO);
                DyyinIdentitySet(client,@"setDataReceiver:",s.creator);
            }
            DyyinIdentitySet(s.creator,@"setImClient:",client);

            s.previousClient=nil;
            objc_setAssociatedObject(process,&DyyinIdentityEntryAllowedKey,@YES,OBJC_ASSOCIATION_RETAIN);
            DyyinIdentityCall(process,@"enterRoomWithoutDispatch");
            } @catch (__unused NSException *error) {
                [s fail:@"直播连接刷新失败，请退出直播间后重新进入"];
            } @finally { [DyyinIdentityScope() restoreRequestContext:previous]; }

        });
    } copy]);
}
- (void)receivedEntry:(id)room error:(id)error ticket:(uint64_t)ticket {
    if (_transaction.generation!=ticket || _transaction.phase!=DyyinIdentityEntering) return;
    if (![self isCurrent] || !DyyinIdentityAccountMatches(self.accountID,self.accountGeneration)) {
        [self fail:@"房间或账号已变化，本次切换已停止"]; return;
    }
    NSString *returned=DyyinIdentityRoom(room);
    BOOL success=room && !error && (!returned.length || [returned isEqualToString:self.roomID]);
    if (!DyyinIdentityEntered(&_transaction,ticket,success,CACurrentMediaTime())) {
        [self fail:(self.targetGuest && DyyinPreviewVerificationFailure(error)) ? @"游客连接需要验证，自动请求已暂停。请更新游客会话后重新进入" : @"新身份进房未成功，请退出直播间后重试"]; return;
    }
    [self setConnectionsSuspended:NO];
    DyyinIdentityStartMessages(self.creator);
    id ping=DyyinLiveRoomValue(DyyinLiveRoomValue(DyyinLiveRoomValue(self.owner,@"enterProcess"),@"roomGuarder"),@"audiencePing");
    if (DyyinIdentityCan(ping,@"startAudiencePingImmediately:","v","B"))
        ((void (*)(id,SEL,BOOL))objc_msgSend)(ping,NSSelectorFromString(@"startAudiencePingImmediately:"),NO);
    [self.deadlineTimer invalidate]; self.deadlineTimer=nil;
    DyyinLiveToolsIdentityDidEnter(self.owner,self.targetGuest);

    DyyinLiveIdentityPresentationRefresh(self.owner,self.roomID,self.identityToken,self.targetGuest);
    [self refresh]; DyyinIdentityPublish();
    DyyinDismissToast(@"liveGuestEntry");
    __weak typeof(self) weakSelf=self;
    DyyinShowToastInWindow(@"liveIdentity",self.targetGuest ? @"已切换为游客身份 · 部分互动暂不可用" : @"已切换为账号身份进入直播间",
        self.owner.viewIfLoaded.window,^BOOL { return [weakSelf isCurrent]; },nil);
    [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeSuccess];
    self.creator=nil; self.service=nil; self.decoder=nil; self.config=nil; self.receiver=nil; self.previousClient=nil; self.diContext=nil;
}
- (void)invalidate {
    DyyinLiveIdentityPresentationSuspend(self.owner);
    if (DyyinIdentityBusy(_transaction) || _transaction.phase==DyyinIdentityBlocked) {
        [self setConnectionsSuspended:YES]; [self stopConnections];
    }

    [DyyinIdentityScope() clearToken:self.identityToken];
    DyyinIdentityCancel(&_transaction);
    [self.deadlineTimer invalidate]; self.deadlineTimer=nil; [self.button removeFromSuperview];
    self.roomID=nil; self.creator=nil; self.service=nil; self.decoder=nil; self.config=nil; self.receiver=nil; self.previousClient=nil; self.diContext=nil;
}
@end
static DyyinIdentityStateV103 *DyyinIdentityFind(id object, NSString *key) {
    for (DyyinIdentityStateV103 *s in DyyinIdentityStates.allObjects) {
        id candidate=[key isEqualToString:@"guarder"] ? DyyinLiveRoomValue(DyyinLiveRoomValue(s.owner,@"enterProcess"),@"roomGuarder") : DyyinLiveRoomValue(s.owner,key);
        if (candidate==object && s.roomID.length) return s;
    }
    return nil;
}
@interface DyyinIdentityEntryContextV103 : NSObject
@property(nonatomic,weak) id service;
@property(nonatomic,weak) DyyinIdentityStateV103 *state;
@property(nonatomic,strong) id session, requestToken;
@property(nonatomic,copy) NSString *roomID, *accountID;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic) uint64_t ticket, stateGeneration;
@property(nonatomic) BOOL guest, hadState;
@end
@implementation DyyinIdentityEntryContextV103 @end
static BOOL DyyinIdentityEntryContextValid(DyyinIdentityEntryContextV103 *context, id room) {
    if (!context || !context.service ||
        objc_getAssociatedObject(context.service,&DyyinIdentityRequestKey)!=context.requestToken ||
        !DyyinIdentityAccountMatches(context.accountID,context.accountGeneration)) return NO;
    NSString *returned=DyyinIdentityRoom(room);
    if (returned.length && context.roomID.length && ![returned isEqual:context.roomID]) return NO;
    DyyinIdentityStateV103 *state=context.state ?: DyyinIdentityFind(context.service,@"roomModel");
    if (context.hadState && (!state || state.identityToken!=context.session ||
        state->_transaction.generation!=context.stateGeneration)) return NO;
    if (context.ticket && (!state || state->_transaction.generation!=context.ticket ||
        state->_transaction.phase!=DyyinIdentityEntering || ![state isCurrent])) return NO;
    if (state && (![state.roomID isEqual:context.roomID] ||
        DyyinLiveRoomValue(state.owner,@"roomModel")!=context.service ||
        state->_transaction.phase==DyyinIdentityLeaving || state->_transaction.phase==DyyinIdentityBlocked)) return NO;

    return !context.roomID.length || DyyinLiveIdentityGuestForRoom(context.roomID)==context.guest;
}
void DyyinLiveIdentityRefresh(UIViewController *owner, NSString *roomID) {
    if (!owner || !roomID.length) return;
    DyyinIdentityStateV103 *s=objc_getAssociatedObject(owner,&DyyinIdentityStateKey);
    if (s && ![s.roomID isEqualToString:roomID]) {
        [DyyinIdentityScope() clearRoomGuest:s.roomID token:s.identityToken];
        [s invalidate]; s=nil;
    }
    if (!s) {
        s=[DyyinIdentityStateV103 new]; s.owner=owner; s.roomID=roomID; s.identityToken=[NSObject new];
        objc_setAssociatedObject(owner,&DyyinIdentityStateKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DyyinIdentityStates addObject:s];
        id process=DyyinLiveRoomValue(owner,@"enterProcess"), creator=DyyinLiveRoomValue(owner,@"messageActionCreator");
        id guarder=DyyinLiveRoomValue(process,@"roomGuarder");
        BOOL pendingFailure=NO;
        for (id object in @[creator ?: NSNull.null,process ?: NSNull.null,guarder ?: NSNull.null,
                            DyyinLiveRoomValue(guarder,@"audiencePing") ?: NSNull.null,
                            DyyinLiveRoomValue(creator,@"imClient") ?: NSNull.null]) {
            if (object==NSNull.null) continue;
            id previous=objc_getAssociatedObject(object,&DyyinIdentityObjectSessionKey);
            if (!previous && [objc_getAssociatedObject(object,&DyyinIdentitySuspendedKey) boolValue]) pendingFailure=YES;
            if (previous && previous!=s.identityToken)
                objc_setAssociatedObject(object,&DyyinIdentitySuspendedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(object,&DyyinIdentityObjectSessionKey,s.identityToken,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            DyyinLiveIdentityAssociateRoom(object,roomID);
        }
        DyyinLiveIdentityAssociateRoom(owner,roomID);
        DyyinLiveIdentityAssociateRoom(DyyinLiveRoomValue(creator,@"imClient"),roomID);
        if (pendingFailure) [s fail:@"游客连接需要验证，已暂停自动请求。请更新游客会话后重新进入"];
    }
    if ([s isCurrent]) [DyyinIdentityScope() bindRoomID:roomID token:s.identityToken defaultGuest:DyyinIdentityDefaultGuest()];
    [s refresh];
    DyyinIdentityPublish();
}
void DyyinLiveIdentityDeactivate(UIViewController *owner) {
    DyyinIdentityStateV103 *s=objc_getAssociatedObject(owner,&DyyinIdentityStateKey);
    NSString *roomID=s.roomID ?: DyyinIdentityRoom(owner);
    [DyyinIdentityScope() clearRoomGuest:roomID token:s.identityToken];
    [s invalidate]; objc_setAssociatedObject(owner,&DyyinIdentityStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (s) DyyinIdentityPublish();
}
void DyyinLiveIdentityDeactivateTemporarily(UIViewController *owner) {
    DyyinIdentityStateV103 *s=objc_getAssociatedObject(owner,&DyyinIdentityStateKey);

    [s.button removeFromSuperview];
    if (s) DyyinIdentityPublish();
}
void DyyinLiveIdentityPause(UIViewController *owner) {
    DyyinIdentityStateV103 *s=objc_getAssociatedObject(owner,&DyyinIdentityStateKey);
    if (s && DyyinIdentityBusy(s->_transaction)) [s fail:@"切换已暂停，请返回直播间后退出重进"];
    [s refresh];
}
static void DyyinIdentityInstall(NSString *className, NSString *name, const char *result, const char *args, id block, IMP *original) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    Class cls=NSClassFromString(className); SEL sel=NSSelectorFromString(name);
    if ([DyyinIdentityInstalled containsObject:key] || !DyyinIdentitySignature(cls,sel,result,args)) return;
    IMP replacement=imp_implementationWithBlock(block);
    BOOL ok=DyyinHook(cls,sel,replacement,original);
    if (ok) [DyyinIdentityInstalled addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"LiveIdentity." stringByAppendingString:key],ok);
}
void DyyinInstallLiveIdentityHooks(void) {
    if (!DyyinIdentityInstalled) { DyyinIdentityInstalled=[NSMutableSet set]; DyyinIdentityStates=[NSHashTable weakObjectsHashTable]; }
    DyyinInstallLiveIdentityPresentationHooks();
    for (NSArray *pair in @[@[@"HTSLiveMessageActionCreator",@"start"],
                           @[@"HTSLiveMessageActionCreator",@"startMessageDispatch"], @[@"HTSLiveMessageActionCreator",@"startMessageDispatchSync"],
                           @[@"IESLiveIMBaseActionCreator",@"startMessageDispatch"],
                           @[@"IESLiveIMMessageClient",@"start"], @[@"IESLiveIMMessageClient",@"reconnect"],
                           @[@"IESLiveIMBaseActionCreator",@"start"], @[@"IESLiveIMBaseActionCreator",@"reconnect"],
                           @[@"IESLiveIMClientWrapper",@"start"], @[@"IESLiveIMClientWrapper",@"reconnect"],
                           @[@"IESLiveAudienceRoomStateGuarder",@"checkLiveRoomAlive"],
                           @[@"HTSLiveAudiencePingApi",@"checkLiveRoomAlive"],
                           @[@"IESLiveAudienceRoomEnterProcess",@"enterRoomWithoutDispatch"]]) {
        NSString *selector=pair[1]; __block IMP original=NULL;
        DyyinIdentityInstall(pair[0],selector,"v","",^(id obj) {
            BOOL entryAllowed=[selector isEqualToString:@"enterRoomWithoutDispatch"] &&
                [objc_getAssociatedObject(obj,&DyyinIdentityEntryAllowedKey) boolValue];
            if ([objc_getAssociatedObject(obj,&DyyinIdentitySuspendedKey) boolValue] && !entryAllowed) return;
            NSString *room=DyyinIdentityRoom(obj) ?: DyyinIdentityRoomScope(obj) ?: [DyyinIdentityScope() currentRoomID];
            DyyinLiveIdentityAssociateRoom(obj,room);
            DyyinLiveIdentityAssociateRoom(DyyinLiveRoomValue(obj,@"imClient"),room);
            id previous=[DyyinIdentityScope() pushRequestGuest:DyyinLiveIdentityGuestForRoom(room) roomID:room];
            @try { ((void (*)(id,SEL))original)(obj,NSSelectorFromString(selector)); }
            @finally { [DyyinIdentityScope() restoreRequestContext:previous]; }
        },&original);
    }
    static IMP retry,permission,pingRequest;
    DyyinIdentityInstall(@"IESLiveAudienceRoomEnterProcess",@"tryEnterRoom:retryIndex:","v","qQ",^(id obj,long long kind,unsigned long long index) {
        BOOL firstEntry=index==0 && [objc_getAssociatedObject(obj,&DyyinIdentityEntryAllowedKey) boolValue];
        if ([objc_getAssociatedObject(obj,&DyyinIdentitySuspendedKey) boolValue] && !firstEntry) return;
        ((void (*)(id,SEL,long long,unsigned long long))retry)(obj,NSSelectorFromString(@"tryEnterRoom:retryIndex:"),kind,index);
    },&retry);
    DyyinIdentityInstall(@"IESLiveAudienceRoomStateGuarder",@"fetchPermissionaWithSyncData:","v","@",^(id obj,id data) {
        if ([objc_getAssociatedObject(obj,&DyyinIdentitySuspendedKey) boolValue]) return;
        ((void (*)(id,SEL,id))permission)(obj,NSSelectorFromString(@"fetchPermissionaWithSyncData:"),data);
    },&permission);
    DyyinIdentityInstall(@"HTSLiveAudiencePingApi",@"requestWithOnlyStatus:","v","B",^(id obj,BOOL onlyStatus) {
        if ([objc_getAssociatedObject(obj,&DyyinIdentitySuspendedKey) boolValue]) return;
        ((void (*)(id,SEL,BOOL))pingRequest)(obj,NSSelectorFromString(@"requestWithOnlyStatus:"),onlyStatus);
    },&pingRequest);
    static IMP setup,noRetry,remoteError;
    DyyinIdentityInstall(@"IESLiveIMBaseActionCreator",@"setupWithMessageConfig:decoder:","v","@@",^(id obj,id config,id decoder) {
        NSString *room=DyyinIdentityRoomScope(config) ?: DyyinIdentityRoomScope(obj) ?: [DyyinIdentityScope() currentRoomID];
        DyyinLiveIdentityAssociateRoom(obj,room);
        DyyinLiveIdentityAssociateRoom(config,room);
        DyyinLiveIdentityAssociateRoom(decoder,room);
        objc_setAssociatedObject(obj,&DyyinIdentityDecoderKey,decoder,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void (*)(id,SEL,id,id))setup)(obj,NSSelectorFromString(@"setupWithMessageConfig:decoder:"),config,decoder);
    },&setup);
    for (NSString *className in @[@"IESLiveRoomService",@"HTSLiveRoomAPI"]) {
        __block IMP entry=NULL,exit=NULL;
        BOOL serviceBoundary=[className isEqualToString:@"IESLiveRoomService"];
        DyyinIdentityInstall(className,@"enterRoomWithRequestModel:finish:","v","@@",^(id obj,id request,DyyinIdentityEntryFinish finish) {
            DyyinIdentityEntryFinish nativeFinish=[finish copy];
            NSString *requestRoom=DyyinIdentityRoom(request) ?: DyyinIdentityRoom(obj);
            DyyinPrepareLiveCardIdentity(requestRoom);
            BOOL guest=[DyyinIdentityScope() prepareRoomID:requestRoom defaultGuest:DyyinIdentityDefaultGuest()];
            DyyinLiveIdentityAssociateRoom(obj,requestRoom);
            DyyinLiveIdentityAssociateRoom(request,requestRoom);
            NSDictionary *snapshot=@{@"room":requestRoom ?: @"",@"guest":@(guest)};
            objc_setAssociatedObject(obj,&DyyinIdentityServiceIdentityKey,snapshot,OBJC_ASSOCIATION_RETAIN);
            DyyinIdentityStateV103 *s=serviceBoundary && NSThread.isMainThread ? DyyinIdentityFind(obj,@"roomModel") : nil;
            uint64_t ticket=0;
            if (s && s->_transaction.phase==DyyinIdentityEntering && !s.entryCaptured) {
                s.entryCaptured=YES; ticket=s->_transaction.generation;
                objc_setAssociatedObject(DyyinLiveRoomValue(s.owner,@"enterProcess"),&DyyinIdentityEntryAllowedKey,nil,OBJC_ASSOCIATION_RETAIN);
            }
            NSObject *requestToken=[NSObject new];
            objc_setAssociatedObject(obj,&DyyinIdentityRequestKey,requestToken,OBJC_ASSOCIATION_RETAIN);
            DyyinIdentityEntryContextV103 *context=nil;
            if (serviceBoundary) {
                context=[DyyinIdentityEntryContextV103 new]; context.service=obj; context.state=s;
                context.session=s.identityToken; context.hadState=s!=nil;
                context.stateGeneration=s ? s->_transaction.generation : 0;
                context.requestToken=requestToken; context.roomID=requestRoom; context.guest=guest; context.ticket=ticket;
                (void)DyyinCurrentAccountID(); NSUInteger generation=0;
                context.accountID=DyyinAccountScopeCaptureKnownID(&generation); context.accountGeneration=generation;
                if (request) objc_setAssociatedObject(request,&DyyinIdentityEntryContextKey,context,OBJC_ASSOCIATION_RETAIN);
            } else {
                context=objc_getAssociatedObject(request,&DyyinIdentityEntryContextKey) ?:
                    NSThread.currentThread.threadDictionary[DyyinIdentityEntryThreadKey];
                if (context && context.roomID.length && requestRoom.length && ![context.roomID isEqual:requestRoom]) context=nil;
            }
            __block BOOL completionDelivered=NO;
            DyyinIdentityEntryFinish completion=nativeFinish;

            if (serviceBoundary || context) completion=[^(id room,id error) {
                @synchronized (requestToken) {
                    if (completionDelivered) return;
                    completionDelivered=YES;
                }
                DyyinIdentityMain(^{
                    if (objc_getAssociatedObject(obj,&DyyinIdentityRequestKey)!=requestToken) return;
                    if (!DyyinIdentityEntryContextValid(context,room)) return;
                    DyyinIdentityStateV103 *state=context.state ?: DyyinIdentityFind(context.service,@"roomModel");

                    id previous=[DyyinIdentityScope() pushRequestGuest:guest roomID:requestRoom];
                    @try {
                        if (nativeFinish) nativeFinish(room,error);
                        if (serviceBoundary && ticket) [state receivedEntry:room error:error ticket:ticket];
                        else if (serviceBoundary && guest && DyyinLiveIdentityGuestForRoom(requestRoom) && DyyinPreviewVerificationFailure(error))
                            [state fail:@"游客连接需要验证，已暂停自动请求。请更新游客会话后重新进入"];
                    }
                    @finally { [DyyinIdentityScope() restoreRequestContext:previous]; }
                });
            } copy];
            id previous=[DyyinIdentityScope() pushRequestGuest:guest roomID:requestRoom];
            NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
            id previousEntry=thread[DyyinIdentityEntryThreadKey];
            if (context) thread[DyyinIdentityEntryThreadKey]=context;
            @try { ((void (*)(id,SEL,id,DyyinIdentityEntryFinish))entry)(obj,NSSelectorFromString(@"enterRoomWithRequestModel:finish:"),request,completion); }
            @finally {
                if (previousEntry) thread[DyyinIdentityEntryThreadKey]=previousEntry; else [thread removeObjectForKey:DyyinIdentityEntryThreadKey];
                [DyyinIdentityScope() restoreRequestContext:previous];
            }
        },&entry);
        DyyinIdentityInstall(className,@"exitRoom:","v","@",^(id obj,DyyinIdentityExitFinish finish) {
            DyyinIdentityExitFinish nativeFinish=[finish copy];
            NSDictionary *snapshot=objc_getAssociatedObject(obj,&DyyinIdentityServiceIdentityKey);
            NSString *room=snapshot[@"room"] ?: DyyinIdentityRoom(obj);
            BOOL guest=snapshot ? [snapshot[@"guest"] boolValue] : DyyinLiveIdentityGuestForRoom(room);

            id previous=[DyyinIdentityScope() pushRequestGuest:guest roomID:room];
            @try { ((void (*)(id,SEL,DyyinIdentityExitFinish))exit)(obj,NSSelectorFromString(@"exitRoom:"),nativeFinish); }
            @finally { [DyyinIdentityScope() restoreRequestContext:previous]; }
        },&exit);
    }
    DyyinIdentityInstall(@"IESLiveAudienceRoomEnterProcess",@"noNeedRetryEnterRoom:","Bc","@",^BOOL(id obj,id error) {
        if ([objc_getAssociatedObject(obj,&DyyinIdentitySuspendedKey) boolValue]) return YES;
        if (DyyinLiveToolsStealthActive() && DyyinPreviewVerificationFailure(error)) {
            DyyinIdentityClaimSuspension(obj,NULL);
            return YES;
        }
        return ((BOOL (*)(id,SEL,id))noRetry)(obj,NSSelectorFromString(@"noNeedRetryEnterRoom:"),error);
    },&noRetry);
    DyyinIdentityInstall(@"IESLiveAudienceRoomStateGuarder",@"handleRemoteError:","v","@",^(id obj,id error) {
        if ([objc_getAssociatedObject(obj,&DyyinIdentitySuspendedKey) boolValue]) return;
        if (DyyinLiveToolsStealthActive() && DyyinPreviewVerificationFailure(error)) {
            id session=nil;
            if (!DyyinIdentityClaimSuspension(obj,&session)) return;
            DyyinIdentityMain(^{
                if (!DyyinIdentitySuspensionMatches(obj,session)) return;
                DyyinIdentityCall(obj,@"cancelPermissionTimer");
                DyyinIdentityCall(DyyinLiveRoomValue(obj,@"audiencePing"),@"stopAudiencePing");
                DyyinIdentityStateV103 *state=DyyinIdentityFind(obj,@"guarder");
                if (session && state.identityToken!=session) return;
                [state fail:@"游客连接需要验证，已暂停自动请求。请更新游客会话后重新进入"];
            });
        }
        ((void (*)(id,SEL,id))remoteError)(obj,NSSelectorFromString(@"handleRemoteError:"),error);
    },&remoteError);
    for (NSString *clientName in @[@"IESLiveIMClientWrapper",@"IESLiveIMMessageClient"]) {
        __block IMP channelClosed=NULL;
        DyyinIdentityInstall(clientName,@"channel:closed:","v","@@",^(id obj,id channel,id error) {
        if ([objc_getAssociatedObject(obj,&DyyinIdentitySuspendedKey) boolValue]) return;
        BOOL rejected=DyyinLiveToolsStealthActive() && DyyinPreviewVerificationFailure(error);
        id session=nil;
        if (rejected && !DyyinIdentityClaimSuspension(obj,&session)) return;
        ((void (*)(id,SEL,id,id))channelClosed)(obj,NSSelectorFromString(@"channel:closed:"),channel,error);
        if (rejected) DyyinIdentityMain(^{
            if (!DyyinIdentitySuspensionMatches(obj,session)) return;
            DyyinIdentityCall(obj,@"stop");
            for (DyyinIdentityStateV103 *s in DyyinIdentityStates.allObjects)
                if ((!session || s.identityToken==session) && DyyinLiveRoomValue(DyyinLiveRoomValue(s.owner,@"messageActionCreator"),@"imClient")==obj)
                    [s fail:@"游客消息连接需要验证，已暂停自动请求。请更新游客会话后重新进入"];
        });
    },&channelClosed);
    }

    for (NSArray *pair in @[@[@"IESLiveIMClientWrapper",@"channel:opened:"],
                           @[@"IESLiveIMClientWrapper",@"channel:received:"],
                           @[@"IESLiveIMBaseClient",@"channel:opened:"],
                           @[@"IESLiveIMMessageClient",@"channel:received:"]]) {
        __block IMP callback=NULL; SEL selector=NSSelectorFromString(pair[1]);
        DyyinIdentityInstall(pair[0],pair[1],"v","@@",^(id obj,id channel,id payload) {
            if ([objc_getAssociatedObject(obj,&DyyinIdentitySuspendedKey) boolValue]) return;
            ((void (*)(id,SEL,id,id))callback)(obj,selector,channel,payload);
        },&callback);
    }
}
