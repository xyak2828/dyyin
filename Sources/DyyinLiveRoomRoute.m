// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveRoomRoute.h"
#import "DyyinLiveRoomPlayerProbe.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinLiveRoomHistoryView.h"
#import "DyyinLiveAnalysisSession.h"
#import "DyyinCore.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <limits.h>
#import <string.h>

static char DyyinRoomReturnKey;
static char DyyinRoomRetireIncompleteKey;

static BOOL DyyinRouteSignature(Class cls, SEL selector, const char *result, const char *arguments) {
    Method method=cls ? class_getInstanceMethod(cls,selector) : NULL;
    if (!method || method_getNumberOfArguments(method)!=strlen(arguments)+2) return NO;
    char type[32]={0}; method_getReturnType(method,type,sizeof(type));
    if (!strchr(result,type[0])) return NO;
    for (NSUInteger i=0;i<strlen(arguments);i++) {
        method_getArgumentType(method,(unsigned int)i+2,type,sizeof(type));
        if (arguments[i]=='B' ? !strchr("Bc",type[0]) : arguments[i]=='Q' ? !strchr("Qq",type[0]) : type[0]!=arguments[i]) return NO;
    }
    return YES;
}
static BOOL DyyinRouteCanCall(id object,NSString *selector,const char *result,const char *arguments) {
    return object && DyyinRouteSignature(object_getClass(object),NSSelectorFromString(selector),result,arguments);
}
static UIViewController *DyyinRouteStackMember(UIViewController *controller,UINavigationController *navigation) {
    for (UIViewController *candidate=controller;candidate && candidate!=navigation;candidate=candidate.parentViewController)
        if ([navigation.viewControllers containsObject:candidate]) return candidate;
    return nil;
}
static id DyyinRouteObject(id object,NSString *key) {
    if (![object isKindOfClass:NSDictionary.class] && !DyyinRouteCanCall(object,key,"@","")) return nil;
    return DyyinLiveRoomValue(object,key);
}

static UIViewController *DyyinRouteCurrentAudience(UIViewController *controller) {
    for (NSString *key in @[@"currentShowAudienceViewController",@"currentAudienceViewController",@"currentCenterChildViewController"]) {
        id value=DyyinRouteObject(controller,key);
        if ([value isKindOfClass:UIViewController.class]) return value;
    }
    return nil;
}
static BOOL DyyinRouteOwnsController(UIViewController *controller,id aisle) {
    return aisle && (DyyinRouteObject(controller,@"roomAisle")==aisle ||
        DyyinRouteObject(DyyinRouteObject(controller,@"roomGuarder"),@"roomAisle")==aisle ||
        DyyinRouteObject(DyyinRouteObject(controller,@"context"),@"originRoomAisle")==aisle);
}
static NSString *DyyinRouteVisibleRoom(UIViewController *controller) {
    NSString *room=DyyinLiveContextRoomID(DyyinRouteObject(DyyinRouteObject(controller,@"roomGuarder"),@"roomModel"));
    if (!room) room=DyyinLiveContextRoomID(DyyinRouteObject(controller,@"roomModel"));
    if (!room) room=DyyinLiveContextRoomID(DyyinRouteObject(controller,@"roomID"));
    return room;
}
static NSNumber *DyyinRouteRoomNumber(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length]>19) return nil;
    unsigned long long number=0;
    for (NSUInteger i=0;i<[value length];i++) {
        unichar c=[value characterAtIndex:i]; if (c<'0' || c>'9') return nil;
        if (number>((unsigned long long)LLONG_MAX-(c-'0'))/10) return nil;
        number=number*10+(c-'0');
    }
    return number ? @(number) : nil;
}
static NSString *DyyinRouteText(id object,NSArray *keys,BOOL numeric) {
    for (NSString *key in keys) {
        id value=DyyinLiveRoomValue(object,key);
        NSString *text=[value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
        if (text.length && (!numeric || DyyinRouteRoomNumber(text))) return text;
    }
    return @"";
}
static id DyyinRouteUnwrapModel(id model,NSString *room) {

    for (NSUInteger depth=0;model && depth<5;depth++) {
        if (![room isEqual:DyyinLiveContextRoomID(model)]) return nil;
        id nested=DyyinLiveRoomValue(model,@"roomModel") ?: DyyinLiveRoomValue(model,@"rawRoom") ?: DyyinLiveRoomValue(model,@"rawHTSLiveRoomModel");
        if (!nested || nested==model) return model;
        model=nested;
    }
    return nil;
}
static NSDictionary *DyyinRouteMetadata(UIViewController *source) {
    NSString *room=DyyinRouteVisibleRoom(source); if (!DyyinRouteRoomNumber(room)) return nil;
    id model=DyyinRouteUnwrapModel(DyyinRouteObject(DyyinRouteObject(source,@"roomGuarder"),@"roomModel"),room) ?:
        DyyinRouteUnwrapModel(DyyinRouteObject(source,@"roomModel"),room);
    id owner=DyyinLiveRoomValue(model,@"owner") ?: DyyinLiveRoomValue(model,@"ownerUser");
    id aisle=DyyinRouteObject(source,@"roomAisle");
    if (![room isEqual:DyyinLiveContextRoomID(aisle)]) aisle=nil;
    NSString *uid=DyyinRouteText(owner,@[@"userID",@"userId",@"idStr",@"id_str",@"id_p",@"uid",@"id",@"identifier"],YES);
    if (!uid.length) uid=DyyinRouteText(model,@[@"ownerUserID",@"ownerUserId",@"owner_user_id"],YES);
    if (!uid.length) uid=DyyinRouteText(aisle,@[@"anchorID"],YES);
    NSString *sec=DyyinRouteText(owner,@[@"secUserID",@"sec_uid",@"secUid",@"secUID"],NO);
    if (!sec.length) sec=DyyinRouteText(aisle,@[@"secAnchorID"],NO);
    return uid.length ? @{@"room":room,@"ownerID":uid,@"secOwnerID":sec} : nil;
}
static NSDictionary *DyyinRouteTarget(NSDictionary *target) {
    NSNumber *room=DyyinRouteRoomNumber(target[@"room"]),*owner=DyyinRouteRoomNumber(target[@"ownerID"]);
    if (!room || !owner) return nil;
    return @{@"room":room.stringValue,@"ownerID":owner.stringValue,
        @"secOwnerID":[target[@"secOwnerID"] isKindOfClass:NSString.class] ? [target[@"secOwnerID"] copy] : @""};
}
static id DyyinRouteTransactor(void) {
    Class cls=NSClassFromString(@"IESLiveEnterAudienceRoomTransactor");
    if (!DyyinRouteCanCall(cls,@"sharedTransactor","@","")) return nil;
    id router=((id (*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"sharedTransactor"));
    return DyyinRouteCanCall(router,@"enterAudienceRoomWithRoomAisle:","@","@") ? router : nil;
}
static BOOL DyyinRouteCanRetire(UIViewController *owner) {
    id process=DyyinRouteObject(owner,@"exitProcess");
    return ![objc_getAssociatedObject(process,&DyyinRoomRetireIncompleteKey) boolValue] &&
        DyyinRouteCanCall(process,@"closeAllRoomWithAllowSmoothLeave:allowPostLiveDidCloseService:preferOptions:callTrace:","v","BB@@") &&
        DyyinRouteCanCall(process,@"prepareForClose:reuseFlag:","v","QB") && DyyinRouteCanCall(process,@"closed","Bc","");
}
static NSError *DyyinRouteError(NSInteger code) {
    return [NSError errorWithDomain:@"DyyinLiveRoomRouteV103" code:code userInfo:nil];
}

@interface DyyinRoomRetirementV103 : NSObject
@property(nonatomic,weak) id process;
@property(nonatomic,strong) DyyinLiveRoomPlayerProbeV103 *player;
@property(nonatomic) BOOL requested;
@property(nonatomic,readonly) BOOL complete;
@end
@implementation DyyinRoomRetirementV103
- (BOOL)complete {
    id process=self.process; DyyinLiveRoomPlayerProbeV103 *player=self.player;
    return self.requested && (!process || [DyyinLiveRoomValue(process,@"closed") boolValue]) &&
        (!player || player.stopped);
}
@end
static NSArray *DyyinRouteAudiences(UIViewController *owner,UIViewController *member) {
    NSMutableArray *audiences=[NSMutableArray arrayWithObject:owner],*pending=[NSMutableArray array];
    if (member && member!=owner) [pending addObject:member];

    for (NSUInteger i=0;i<pending.count && i<64;i++) {
        UIViewController *candidate=pending[i];
        if (candidate!=owner && DyyinRouteObject(candidate,@"exitProcess")) [audiences addObject:candidate];
        for (UIViewController *child in candidate.childViewControllers)
            if (![pending containsObject:child] && child!=candidate) [pending addObject:child];
    }
    return audiences;
}
static NSDictionary *DyyinRouteCloseOptions(id process) {
    @try {
        if (DyyinRouteCanCall(process,@"generateCloseAllRoomPreferenceOptionsWithParams:","@","@")) {
            id options=((id (*)(id,SEL,id))objc_msgSend)(process,NSSelectorFromString(@"generateCloseAllRoomPreferenceOptionsWithParams:"),nil);
            if ([options isKindOfClass:NSDictionary.class]) return options;
        }
    } @catch (__unused NSException *exception) {}
    return @{};
}
static NSArray *DyyinRouteRetire(UIViewController *owner,UIViewController *member) {
    NSArray *audiences=DyyinRouteAudiences(owner,member);
    id process=nil,aisle=nil,entryContext=nil;
    DyyinRoomRetirementV103 *probe=nil;
    NSMutableArray *retired=[NSMutableArray array];
    for (UIViewController *audience in audiences) {
        if (!DyyinRouteCanRetire(audience)) {
             return nil;
        }
        process=DyyinRouteObject(audience,@"exitProcess");
        probe=[DyyinRoomRetirementV103 new]; probe.process=process;

        NSString *sourceRoom=DyyinRouteVisibleRoom(audience) ?: DyyinLiveContextRoomID(audience);
        probe.player=[DyyinLiveRoomPlayerProbeV103 captureForRetirementFromOwner:audience room:sourceRoom];
        if (!probe.player) return nil;
        [retired addObject:probe];
    }

    for (NSUInteger index=0;index<audiences.count;index++) {
        UIViewController *audience=audiences[index]; probe=retired[index];
        @try {
            process=DyyinRouteObject(audience,@"exitProcess");
            if (process!=probe.process) return nil;
            if (![DyyinLiveRoomValue(process,@"closed") boolValue]) {
                if (![probe.player matchesOwner:audience room:probe.player.roomID]) return nil;

                ((void (*)(id,SEL,BOOL,BOOL,id,id))objc_msgSend)(process,NSSelectorFromString(@"closeAllRoomWithAllowSmoothLeave:allowPostLiveDidCloseService:preferOptions:callTrace:"),NO,YES,DyyinRouteCloseOptions(process),@"dyyin_room_switch");

                objc_setAssociatedObject(process,&DyyinRoomRetireIncompleteKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                ((void (*)(id,SEL,unsigned long long,BOOL))objc_msgSend)(process,NSSelectorFromString(@"prepareForClose:reuseFlag:"),0,NO);
                objc_setAssociatedObject(process,&DyyinRoomRetireIncompleteKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            probe.requested=YES;

            aisle=DyyinRouteObject(audience,@"roomAisle");
            entryContext=DyyinRouteObject(aisle,@"roomContext");
            if (DyyinRouteCanCall(entryContext,@"setForbidEnter:","v","B")) [entryContext setValue:@YES forKey:@"forbidEnter"];
            if (DyyinRouteCanCall(aisle,@"cancelRoomAisle","v","")) ((void (*)(id,SEL))objc_msgSend)(aisle,NSSelectorFromString(@"cancelRoomAisle"));

        } @catch (NSException *exception) {

            return nil;
        }
    }
    @try {
        if (DyyinRouteCanCall(member,@"unmountInnerFeed","v",""))
            ((void (*)(id,SEL))objc_msgSend)(member,NSSelectorFromString(@"unmountInnerFeed"));
    } @catch (NSException *exception) {
         return nil;
    }
    return retired;
}

@class DyyinRoomHistoryV103;
@interface DyyinLiveRoomRouteV103 ()
@property(nonatomic,strong) id aisle,result;
@property(nonatomic,weak) DyyinRoomHistoryV103 *history;
@property(nonatomic,copy) NSDictionary *target;
@property(nonatomic,strong) NSError *failure;
@property(nonatomic) BOOL stopped,didArrive,userClosed,sourceExited,started;
@property(nonatomic) NSTimeInterval deadline;
@property(nonatomic) NSTimeInterval visibleSince;
- (void)check;
- (void)fail:(NSError *)error;
@end
@interface DyyinRoomHistoryV103 : DyyinLiveRoomHistoryViewV103
@property(nonatomic,weak) UINavigationController *navigation;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic,weak) UIViewController *currentOwner,*currentMember;
@property(nonatomic,copy) NSString *account;
@property(nonatomic) NSUInteger credentialRevision;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *rooms;
@property(nonatomic,strong) NSArray<DyyinRoomRetirementV103 *> *retired;
@property(nonatomic,copy) NSDictionary *currentTarget,*retryTarget;
@property(nonatomic,strong) DyyinLiveRoomRouteV103 *pending;
@property(nonatomic) BOOL changing,invalidated;
@property(nonatomic,readonly) BOOL valid;
- (DyyinLiveRoomRouteV103 *)prepareTarget:(NSDictionary *)target;
- (BOOL)closeOwner:(UIViewController *)owner;
- (void)returnPrevious;
- (void)removeLiveMember;
@end
static DyyinRoomHistoryV103 *DyyinRouteHistory(UIViewController *owner) {
    if (!owner) return nil;
    id aisle=DyyinRouteObject(owner,@"roomAisle");
    id link=aisle ? objc_getAssociatedObject(aisle,&DyyinRoomReturnKey) : nil;
    if ([link isKindOfClass:DyyinRoomHistoryV103.class]) return link;
    DyyinRoomHistoryV103 *attached=objc_getAssociatedObject(owner,&DyyinRoomReturnKey);
    if ([attached isKindOfClass:DyyinRoomHistoryV103.class] && (attached.changing || attached.currentOwner==owner ||
        [owner.navigationController.viewControllers containsObject:attached])) return attached;
    for (UIViewController *controller in owner.navigationController.viewControllers)
        if ([controller isKindOfClass:DyyinRoomHistoryV103.class]) return (id)controller;
    return nil;
}
@implementation DyyinRoomHistoryV103
- (instancetype)init {
    if ((self=[super init])) {
        self.hidesBottomBarWhenPushed=YES;
        _rooms=[NSMutableArray array]; _account=DyyinCurrentAccountID() ?: @""; _credentialRevision=DyyinLACredentialRevision();
        __weak typeof(self) weak=self;
        self.retryAction=^{ DyyinRoomHistoryV103 *history=weak; if (history.valid && !history.pending && history.retryTarget) {

            DyyinLiveRoomRouteV103 *route=[history prepareTarget:history.retryTarget];
            if (route) [route check]; else [history showStatus:@"暂时无法准备直播间，请重试或返回上一房间" loading:NO canRetry:YES];
        } };
        self.backAction=^{ [weak returnPrevious]; };
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interrupt) name:UIApplicationWillResignActiveNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(invalidate) name:DyyinLAWillInvalidateCredentialsNotification object:nil];
    }
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (BOOL)valid {
    return !self.invalidated && self.window && [self.navigation.viewControllers containsObject:self] &&
        [self.account isEqual:DyyinCurrentAccountID() ?: @""] && self.credentialRevision==DyyinLACredentialRevision() && DyyinBool(@"liveAnalysis.enabled");
}
- (void)interrupt { [self.pending cancel]; [self finishTransitionAnimated:NO]; }
- (void)invalidate { self.invalidated=YES; [self.rooms removeAllObjects]; self.retryTarget=nil; [self.pending cancel]; [self finishTransitionAnimated:NO]; }
- (void)removeLiveMember {
    UINavigationController *nav=self.navigation;
    NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:self];
    if (index!=NSNotFound) [nav setViewControllers:[nav.viewControllers subarrayWithRange:NSMakeRange(0,index+1)] animated:NO];
    self.currentOwner=nil; self.currentMember=nil;
}
- (DyyinLiveRoomRouteV103 *)prepareTarget:(NSDictionary *)target {
    if (self.pending || !DyyinRouteTarget(target)) return nil;
    DyyinLiveRoomRouteV103 *route=[DyyinLiveRoomRouteV103 new]; route.history=self; route.target=DyyinRouteTarget(target);
    route.sourceExited=YES; route.deadline=NSProcessInfo.processInfo.systemUptime+12; route.visibleSince=-1;
    @try {
        route.aisle=[NSClassFromString(@"IESLiveEnterRoomAisle") new];
        id aisle=route.aisle,context=DyyinRouteObject(aisle,@"roomContext"); if (!context) return nil;
        [aisle setValue:self forKey:@"sourceController"]; [aisle setValue:DyyinRouteRoomNumber(route.target[@"room"]) forKey:@"roomID"];
        [aisle setValue:route.target[@"ownerID"] forKey:@"anchorID"]; [aisle setValue:route.target[@"secOwnerID"] forKey:@"secAnchorID"];
        [aisle setValue:@"live_merge" forKey:@"enterFrom"]; [aisle setValue:@"live_cover" forKey:@"enterMethod"];
        [context setValue:@YES forKey:@"singleRoom"]; [context setValue:@YES forKey:@"forceSingleRoom"];
        [context setValue:@2 forKey:@"showVCStyle"]; [context setValue:@YES forKey:@"disableReplace"];
        objc_setAssociatedObject(aisle,&DyyinRoomReturnKey,self,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (NSException *exception) {
         return nil;
    }
    self.pending=route; self.retryTarget=route.target;

    [self showStatus:@"正在进入直播间…" loading:YES canRetry:NO]; return route;
}
- (BOOL)closeOwner:(UIViewController *)owner {
    if (self.changing) return YES;
    UINavigationController *nav=self.navigation; UIViewController *member=DyyinRouteStackMember(owner,nav);
    if (!member || member==self || nav.topViewController!=member || ![nav.viewControllers containsObject:self]) return NO;
    self.changing=YES;
    DyyinLiveRoomRouteV103 *route=self.pending;
    route.userClosed=YES; [route cancel];
    [self captureTransitionFromView:owner.viewIfLoaded];
    self.retired=DyyinRouteRetire(owner,member);
    if (!self.retired) { [self finishTransitionAnimated:NO]; self.changing=NO; DyyinToast(@"直播间尚未完成退出，请再试一次"); return YES; }
    [self removeLiveMember]; self.currentTarget=nil; self.retryTarget=nil;
    self.changing=NO; [self returnPrevious]; return YES;
}
- (void)returnPrevious {
    if (self.changing) return;
    if (self.currentOwner && self.navigation.topViewController!=self) { [self closeOwner:self.currentOwner]; return; }
    DyyinLiveRoomRouteV103 *route=self.pending; route.userClosed=YES; [route cancel];
    if (!self.valid || !self.rooms.count) {
        [self finishTransitionAnimated:NO];
        [self.rooms removeAllObjects]; self.retryTarget=nil;
        UINavigationController *nav=self.navigation; NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:self];
        if (index!=NSNotFound && index>0) [nav setViewControllers:[nav.viewControllers subarrayWithRange:NSMakeRange(0,index)] animated:!UIAccessibilityIsReduceMotionEnabled()];
        else if (index==0) [nav dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
        return;
    }
    NSDictionary *target=self.rooms.lastObject; [self.rooms removeLastObject];
    DyyinLiveRoomRouteV103 *next=[self prepareTarget:target];
    if (next) [next check]; else {
        self.retryTarget=target;
        [self showStatus:@"暂时无法重新进入直播间，可重试或返回上一房间" loading:NO canRetry:YES];
    }
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.changing || self.pending || self.retryTarget || self.navigation.topViewController!=self) return;

    UIViewController *old=self.currentOwner,*member=self.currentMember;
    [self showPreparedReturnTransition];
    if (old) self.retired=DyyinRouteRetire(old,member);
    self.currentOwner=nil; self.currentMember=nil; self.currentTarget=nil;
    if (old && !self.retired) { [self showStatus:@"上一直播间尚未退出，请返回后重试" loading:NO canRetry:NO]; return; }
    [self returnPrevious];
}
@end

@implementation DyyinLiveRoomRouteV103
+ (NSString *)startIssueFrom:(UIViewController *)source {
    UINavigationController *navigation=source.navigationController;
    UIViewController *member=DyyinRouteStackMember(source,navigation);
    DyyinRoomHistoryV103 *history=DyyinRouteHistory(source);
    if (!NSThread.isMainThread || !member || navigation.topViewController!=member || !source.viewIfLoaded.window ||
        source.isBeingDismissed || source.isMovingFromParentViewController) return @"当前直播界面正在切换，请稍后重试";
    if (history && (!history.valid || history.pending || history.changing)) return @"上一次直播间切换尚未结束，请稍后重试";
    if (!DyyinRouteMetadata(source)) return @"当前直播间信息尚未就绪，请刷新后重试";
    for (UIViewController *audience in DyyinRouteAudiences(source,member))
        if (!DyyinRouteCanRetire(audience)) return @"当前直播间尚未准备好退出，请稍后重试";
    NSString *unsupported=@"当前版本暂无法完成直播间切换";
    if (!DyyinRouteTransactor()) return unsupported;
    Class aisle=NSClassFromString(@"IESLiveEnterRoomAisle"),context=NSClassFromString(@"IESLiveEnterRoomContext");
    for (NSString *setter in @[@"setSourceController:",@"setRoomID:",@"setAnchorID:",@"setSecAnchorID:",@"setEnterFrom:",@"setEnterMethod:"])
        if (!DyyinRouteSignature(aisle,NSSelectorFromString(setter),"v","@")) return unsupported;
    for (NSString *setter in @[@"setSingleRoom:",@"setForceSingleRoom:",@"setDisableReplace:",@"setForbidEnter:"])
        if (!DyyinRouteSignature(context,NSSelectorFromString(setter),"v","B")) return unsupported;
    if (!DyyinRouteSignature(aisle,NSSelectorFromString(@"cancelRoomAisle"),"v","") ||
        !DyyinRouteSignature(aisle,NSSelectorFromString(@"roomContext"),"@","") ||
        !DyyinRouteSignature(context,NSSelectorFromString(@"setShowVCStyle:"),"v","Q")) return unsupported;
    return nil;
}
+ (BOOL)canStartFrom:(UIViewController *)source { return [self startIssueFrom:source]==nil; }
+ (instancetype)startFrom:(UIViewController *)source target:(NSDictionary *)target {
    NSDictionary *destination=DyyinRouteTarget(target),*origin=DyyinRouteTarget(DyyinRouteMetadata(source));
    if (!destination || !origin || [origin[@"room"] isEqual:destination[@"room"]] || ![self canStartFrom:source]) return nil;
    UINavigationController *nav=source.navigationController; UIViewController *member=DyyinRouteStackMember(source,nav);
    DyyinRoomHistoryV103 *history=DyyinRouteHistory(source);
    BOOL initial=!history;
    if (!history) { history=[DyyinRoomHistoryV103 new]; history.navigation=nav; history.window=source.viewIfLoaded.window; }
    NSDictionary *previousRetry=history.retryTarget;
    DyyinLiveRoomRouteV103 *route=[history prepareTarget:destination]; if (!route) return nil;
    route.sourceExited=NO; history.changing=YES;
    [history captureTransitionFromView:source.viewIfLoaded];
    id previousLink=objc_getAssociatedObject(source,&DyyinRoomReturnKey);
    objc_setAssociatedObject(source,&DyyinRoomReturnKey,history,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSArray *retired=DyyinRouteRetire(source,member);
    if (!retired) {
        [route fail:DyyinRouteError(3)];
        history.retryTarget=previousRetry;
        objc_setAssociatedObject(source,&DyyinRoomReturnKey,previousLink,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        history.changing=NO;

        return nil;
    }
    route.sourceExited=YES; history.retired=retired;
    [history.rooms addObject:origin];
    if (initial) {
        NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:member];
        NSMutableArray *stack=[[nav.viewControllers subarrayWithRange:NSMakeRange(0,index)] mutableCopy];
        [stack addObject:history]; [nav setViewControllers:stack animated:NO];
    } else [history removeLiveMember];
    history.currentTarget=nil; history.changing=NO;

    [route check];
    return route;
}
- (BOOL)sourceAvailable { return self.history.valid; }
- (BOOL)finished { return self.didArrive || self.userClosed; }
- (BOOL)arrived {
    if (self.didArrive) return YES;
    if (!NSThread.isMainThread || !self.aisle || !self.started) return NO;
    DyyinRoomHistoryV103 *history=self.history; UINavigationController *nav=history.navigation;
    UIViewController *member=nav.topViewController;
    NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:history];
    if (!member || member==history || index==NSNotFound || index+1>=nav.viewControllers.count || !member.viewIfLoaded.window) return NO;
    id transientTarget=DyyinRouteObject(self.aisle,@"targetController");
    BOOL owns=NO; UIViewController *destination=member;
    for (NSUInteger depth=0;destination && depth<8;depth++) {
        if (destination.isBeingDismissed || destination.isMovingFromParentViewController || DyyinRouteStackMember(destination,nav)!=member ||
            destination.viewIfLoaded.window!=member.viewIfLoaded.window) return NO;
        owns=owns || destination==transientTarget || DyyinRouteOwnsController(destination,self.aisle);
        UIViewController *selected=DyyinRouteCurrentAudience(destination);
        if (selected) { if (selected==destination) return NO; destination=selected; continue; }
        if (!owns || (DyyinRouteCanCall(destination,@"hasReleaseAudience","Bc","") && [DyyinLiveRoomValue(destination,@"hasReleaseAudience") boolValue]) ||
            ![self.target[@"room"] isEqual:DyyinRouteVisibleRoom(destination)]) return NO;

        NSNumber *rendered=[DyyinLiveRoomPlayerProbeV103 captureFromOwner:destination room:self.target[@"room"]].rendered;
        id model=DyyinRouteUnwrapModel(DyyinRouteObject(DyyinRouteObject(destination,@"roomGuarder"),@"roomModel"),self.target[@"room"]) ?:
            DyyinRouteUnwrapModel(DyyinRouteObject(destination,@"roomModel"),self.target[@"room"]);
        BOOL audioRoom=[DyyinLiveRoomValue(model,@"liveTypeAudio") boolValue];
        if (!audioRoom && rendered && !rendered.boolValue) {
            if (self.visibleSince<0) self.visibleSince=NSProcessInfo.processInfo.systemUptime;
            if (NSProcessInfo.processInfo.systemUptime-self.visibleSince<1.5) return NO;
        }
        self.didArrive=YES; history.currentOwner=destination; history.currentMember=member; history.currentTarget=self.target;
        history.retryTarget=nil; history.pending=nil; history.retired=nil;
        objc_setAssociatedObject(destination,&DyyinRoomReturnKey,history,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [history finishTransitionAnimated:YES];

        self.result=nil; return YES;
    }
    return NO;
}
- (NSError *)error {
    if (self.failure) return self.failure;
    id error=DyyinRouteObject(self.result ?: DyyinRouteObject(self.aisle,@"result"),@"error");
    return [error isKindOfClass:NSError.class] ? error : nil;
}
- (void)check {
    if (self.stopped || self.finished) return;
    DyyinRoomHistoryV103 *history=self.history;
    if (!history.valid || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) { [self cancel]; return; }
    if (self.arrived) return;
    if (self.error) { [self fail:self.error]; return; }
    if (NSProcessInfo.processInfo.systemUptime>=self.deadline) { [self fail:DyyinRouteError(2)]; return; }
    if (!self.started && !history.retired) { [self fail:DyyinRouteError(3)]; return; }
    BOOL stopped=YES; for (DyyinRoomRetirementV103 *probe in history.retired) if (!probe.complete) stopped=NO;
    if (!self.started && stopped && history.navigation.topViewController==history && history.viewIfLoaded.window && !history.navigation.transitionCoordinator) {
        self.started=YES;
        @try {
            id router=DyyinRouteTransactor();
            if (!router) { [self fail:DyyinRouteError(1)]; return; }

            self.result=((id (*)(id,SEL,id))objc_msgSend)(router,NSSelectorFromString(@"enterAudienceRoomWithRoomAisle:"),self.aisle);
        } @catch (NSException *exception) {

            [self fail:DyyinRouteError(1)]; return;
        }
    }
    __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ [weak check]; });
}
- (void)fail:(NSError *)error {
    if (self.stopped || self.didArrive) return;

    self.failure=error; [self cancel];
}
- (void)cancel {
    if (self.stopped) return;
    if ([self arrived]) { self.stopped=YES; self.aisle=nil; self.result=nil; return; }
    self.stopped=YES; DyyinRoomHistoryV103 *history=self.history;

    @try {
        id context=DyyinRouteObject(self.aisle,@"roomContext");
        if (DyyinRouteCanCall(context,@"setForbidEnter:","v","B")) [context setValue:@YES forKey:@"forbidEnter"];
        if (DyyinRouteCanCall(self.aisle,@"cancelRoomAisle","v","")) ((void (*)(id,SEL))objc_msgSend)(self.aisle,NSSelectorFromString(@"cancelRoomAisle"));
    } @catch (__unused NSException *exception) {}
    UIViewController *member=history.navigation.topViewController,*owner=member;
    for (NSUInteger depth=0;owner && depth<8;depth++) { UIViewController *selected=DyyinRouteCurrentAudience(owner); if (!selected || selected==owner) break; owner=selected; }
    if (!history.changing && member!=history && (DyyinRouteOwnsController(member,self.aisle) || DyyinRouteOwnsController(owner,self.aisle))) {
        history.changing=YES; NSArray *retired=DyyinRouteRetire(owner,member);
        if (retired) { history.retired=retired; [history removeLiveMember]; }
        history.changing=NO;
    }
    if (history.pending==self) history.pending=nil;
    [history finishTransitionAnimated:NO];
    if (!self.userClosed) [history showStatus:self.failure ? @"暂时无法进入直播间，可重试或返回上一房间" : @"切换已取消，可重新进入或返回上一房间" loading:NO canRetry:history.valid && history.retired!=nil];
    self.result=nil; self.aisle=nil;
}
@end

static UIViewController *DyyinRouteDismissableMember(UIViewController *owner) {
    UINavigationController *nav=owner.navigationController;
    UIViewController *member=DyyinRouteStackMember(owner,nav);
    if (member && nav.topViewController==member) {
        NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:member];
        if (index>0 && index!=NSNotFound) return member;
        if (index==0 && nav.presentingViewController) return nav;
    }
    for (UIViewController *candidate=owner;candidate;candidate=candidate.parentViewController)
        if (candidate.presentingViewController) return candidate;
    return nil;
}
static BOOL DyyinRouteMemberSelectsOwner(UIViewController *member,UIViewController *owner) {
    if (member==owner) return YES;
    UIViewController *selected=member;
    if ([selected isKindOfClass:UINavigationController.class]) selected=((UINavigationController *)selected).topViewController;
    for (NSUInteger depth=0;selected && depth<12;depth++) {
        if (selected==owner) return YES;
        UIViewController *next=DyyinRouteCurrentAudience(selected);
        if (!next) {
            NSArray *children=selected.childViewControllers;
            if (children.count==1 && [children.firstObject isKindOfClass:UIViewController.class]) next=children.firstObject;
        }
        if (next==selected) return NO;
        selected=next;
    }
    return NO;
}
BOOL DyyinLiveRoomRouteCanLeaveCurrentRoom(UIViewController *owner) {
    if (!NSThread.isMainThread || !owner.viewIfLoaded.window || owner.isBeingDismissed ||
        owner.isMovingFromParentViewController || owner.presentedViewController || owner.transitionCoordinator) return NO;
    DyyinRoomHistoryV103 *history=DyyinRouteHistory(owner);
    if (history && (history.changing || history.pending || history.currentOwner!=owner)) return NO;
    UIViewController *member=DyyinRouteDismissableMember(owner);
    if (!member || !DyyinRouteMemberSelectsOwner(member,owner)) return NO;
    for (UIViewController *audience in DyyinRouteAudiences(owner,member))
        if (!DyyinRouteCanRetire(audience)) return NO;
    return YES;
}
static BOOL DyyinRouteDismissRetired(UIViewController *owner,UIViewController *member) {
    UINavigationController *nav=owner.navigationController;
    NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:member];
    if (nav && index!=NSNotFound && index>0 && nav.topViewController==member) {
        [nav setViewControllers:[nav.viewControllers subarrayWithRange:NSMakeRange(0,index)] animated:NO];
        return YES;
    }
    if (member.presentingViewController.presentedViewController==member) {
        [member dismissViewControllerAnimated:NO completion:nil]; return YES;
    }
    return NO;
}
BOOL DyyinLiveRoomRouteCloseCurrentRoom(UIViewController *owner) {
    if (!DyyinLiveRoomRouteCanLeaveCurrentRoom(owner)) return NO;
    DyyinRoomHistoryV103 *history=DyyinRouteHistory(owner);
    if (history) {
        NSArray *previous=[history.rooms copy];
        [history.rooms removeAllObjects];
        BOOL handled=[history closeOwner:owner];

        if (!handled || history.currentOwner==owner) { [history.rooms addObjectsFromArray:previous]; return NO; }
        return YES;
    }
    UIViewController *member=DyyinRouteDismissableMember(owner);
    if (!DyyinRouteRetire(owner,member)) return NO;
    return DyyinRouteDismissRetired(owner,member);
}
BOOL DyyinLiveRoomRouteDismissCancelledEntry(UIViewController *owner,id aisle) {
    if (!NSThread.isMainThread || !owner || !DyyinRouteOwnsController(owner,aisle) ||
        ![DyyinLiveRoomValue(DyyinRouteObject(aisle,@"roomContext"),@"forbidEnter") boolValue]) return NO;
    UIViewController *member=DyyinRouteDismissableMember(owner);
    if (!member || !DyyinRouteMemberSelectsOwner(member,owner) || owner.transitionCoordinator || owner.isBeingDismissed || owner.isMovingFromParentViewController) return NO;
    id current=DyyinRouteObject(owner,@"roomAisle") ?:
        DyyinRouteObject(DyyinRouteObject(owner,@"roomGuarder"),@"roomAisle") ?:
        DyyinRouteObject(DyyinRouteObject(owner,@"context"),@"originRoomAisle");
    if (current!=aisle || !DyyinRouteRetire(owner,member)) return NO;
    return DyyinRouteDismissRetired(owner,member);
}

BOOL DyyinLiveRoomRouteHandleClose(UIViewController *owner) {
    if (!NSThread.isMainThread) return NO;
    DyyinRoomHistoryV103 *history=DyyinRouteHistory(owner);
    if (!history) return NO;
    if ([history closeOwner:owner]) return YES;

    if (!DyyinRouteStackMember(owner,history.navigation)) {
        DyyinLiveRoomRouteOwnerDidDisappear(owner);
        return [DyyinLiveRoomValue(DyyinRouteObject(owner,@"exitProcess"),@"closed") boolValue];
    }
    return NO;
}
void DyyinLiveRoomRouteOwnerWillDisappear(UIViewController *owner) {
    if (!NSThread.isMainThread) return;
    DyyinRoomHistoryV103 *history=DyyinRouteHistory(owner);
    if (!history || history.changing || history.pending || history.currentOwner!=owner) return;
    UIViewController *member=history.currentMember;
    if (owner.isMovingFromParentViewController || member.isMovingFromParentViewController)
        [history prepareReturnTransitionFromView:owner.viewIfLoaded];
}
void DyyinLiveRoomRouteOwnerDidDisappear(UIViewController *owner) {
    if (!NSThread.isMainThread) return;
    DyyinRoomHistoryV103 *history=DyyinRouteHistory(owner);
    if (!history || history.changing || !history.currentOwner || history.currentOwner!=owner) return;
    if (![history.navigation.viewControllers containsObject:history.currentMember]) {
        [history showPreparedReturnTransition];
        history.retired=DyyinRouteRetire(owner,history.currentMember);
        history.currentOwner=nil; history.currentMember=nil;
        if (history.navigation.topViewController==history && history.retired) [history returnPrevious];
    }
}

void DyyinLiveRoomRouteOwnerDidAppear(UIViewController *owner) {
    if (!NSThread.isMainThread || !owner) return;
    id aisle=DyyinRouteObject(owner,@"roomAisle");
    DyyinRoomHistoryV103 *history=aisle ? objc_getAssociatedObject(aisle,&DyyinRoomReturnKey) : nil;
    if (![history isKindOfClass:DyyinRoomHistoryV103.class] || history.changing) return;
    BOOL forbidden=[DyyinLiveRoomValue(DyyinRouteObject(aisle,@"roomContext"),@"forbidEnter") boolValue];
    if (!forbidden) {
        if (!history.pending && history.currentOwner==owner) [history finishTransitionAnimated:NO];
        [history.pending check]; return;
    }

    UINavigationController *nav=owner.navigationController;
    UIViewController *member=DyyinRouteStackMember(owner,nav);
    if (!member || nav.topViewController!=member) return;
    history.changing=YES;
    NSArray *retired=DyyinRouteRetire(owner,member);
    NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:member];
    if (retired && index!=NSNotFound && index>0)
        [nav setViewControllers:[nav.viewControllers subarrayWithRange:NSMakeRange(0,index)] animated:NO];
    history.changing=NO;
}
