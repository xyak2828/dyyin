// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRedEnvelopeQuiet.h"
#import "DyyinCore.h"
#import "DyyinRedEnvelopeModel.h"
#import <QuartzCore/QuartzCore.h>

@interface DyyinREQuietHostV103 : UIViewController
@end
@implementation DyyinREQuietHostV103
- (BOOL)shouldAutomaticallyForwardAppearanceMethods { return NO; }
- (void)loadView {
    UIView *view=[UIView new]; view.backgroundColor=UIColor.clearColor;
    view.userInteractionEnabled=NO; view.accessibilityElementsHidden=YES; view.clipsToBounds=YES;
    CALayer *mask=[CALayer layer]; mask.backgroundColor=UIColor.clearColor.CGColor; view.layer.mask=mask;
    self.view=view;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES]; self.view.layer.mask.frame=self.view.bounds; [CATransaction commit];
}
@end

@class DyyinREQuietTicketV103, DyyinREQBusinessOpenV103;
@interface DyyinREQuietSessionV103 ()
@property(nonatomic, readwrite, strong) UIViewController *controller;
@property(nonatomic, strong) DyyinREQuietHostV103 *parent;
@property(nonatomic, weak) UIViewController *host;
@property(nonatomic, copy) BOOL(^validation)(void);
@property(nonatomic, strong) DyyinREQuietTicketV103 *ticket;
@property(nonatomic, readwrite) BOOL stopped;
@property(nonatomic, readwrite, copy) NSSet<NSString *> *seedBoxIDs;
@property(nonatomic) BOOL mounting, appeared;
- (BOOL)valid;
- (BOOL)attach:(UIViewController *)controller router:(id)router schema:(id)schema context:(id)context completion:(id)completion;
@end
@interface DyyinREQuietTicketV103 : NSObject
@property(nonatomic, weak) DyyinREQuietSessionV103 *session;
@property(nonatomic, copy) NSString *room;
@property(nonatomic) BOOL retired, manual, nativeStarted;
@property(nonatomic, copy) BOOL(^manualValidation)(void);
@property(nonatomic, weak) DyyinREQBusinessOpenV103 *businessOpen;
@end
@implementation DyyinREQuietTicketV103
@end

@interface DyyinREQBusinessOpenV103 : NSObject
@property(nonatomic, weak) id manager, router;
@property(nonatomic, strong) DyyinREQuietTicketV103 *ticket, *manual;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) BOOL(^validation)(void);
@property(nonatomic, copy) NSString *expectedSchema;
@property(nonatomic, strong) id nativeResult;
@property(nonatomic, weak) UIViewController *manualController;
@property(nonatomic) BOOL waiting, scheduled, failed, closed, mounted, closing;
@property(nonatomic) NSUInteger invocations;
@end
@implementation DyyinREQBusinessOpenV103
@end
static char DyyinREQuietKey;
static char DyyinREQBusinessOpenKey;
static char DyyinREQBusinessLastCallKey;
static DyyinREQuietTicketV103 *DyyinREQuietPending, *DyyinREQuietScope;
static IMP DyyinREQuietOrigOpen, DyyinREQuietOrigCreate, DyyinREQuietOrigShow, DyyinREQuietOrigShowVC;
static IMP DyyinREQuietOrigTransition, DyyinREQuietOrigDismiss;
static IMP DyyinREQuietOrigAioDialog, DyyinREQuietOrigRedirect;
static IMP DyyinREQuietOrigManagerOpen;
static BOOL DyyinREQuietReady, DyyinREQuietAioReady;

static BOOL DyyinREQOfficialBusiness(id value);

static const char *DyyinREQType(const char *s) { while (s && *s && strchr("rnNoORV",*s)) s++; return s ?: ""; }
static BOOL DyyinREQSignature(Class cls, SEL selector, const char *result, const char *args) {
    Method method=class_getInstanceMethod(cls,selector);
    if (!method || method_getNumberOfArguments(method)!=strlen(args)+2) return NO;
    char type[64]={0}; method_getReturnType(method,type,sizeof(type));
    if (!*DyyinREQType(type) || !strchr(result,*DyyinREQType(type))) return NO;
    for (unsigned i=0;i<strlen(args);i++) {
        method_getArgumentType(method,i+2,type,sizeof(type)); char actual=*DyyinREQType(type);
        if (args[i]=='B' ? actual!='B' && actual!='c' : args[i]=='q' ? actual!='q' && actual!='Q' : actual!=args[i]) return NO;
    }
    return YES;
}

static BOOL DyyinREQObjectBlock(id callback, NSUInteger arguments) {
    if (!callback) return YES;
    if (![NSStringFromClass([callback class]) containsString:@"Block"]) return NO;
    struct Layout { void *isa; int flags, reserved; void *invoke, *descriptor; };
    const struct Layout *block=(__bridge const void *)callback;
    if (!(block->flags&(1<<30)) || !block->descriptor) return NO;
    const uint8_t *descriptor=block->descriptor; descriptor+=sizeof(uintptr_t)*2;
    if (block->flags&(1<<25)) descriptor+=sizeof(void *)*2;
    const char *signature=*(const char * const *)descriptor; if (!signature) return NO;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:signature];
        if (sig.numberOfArguments!=arguments+1 || *DyyinREQType(sig.methodReturnType)!='v') return NO;
        for (NSUInteger i=0;i<=arguments;i++) if (*DyyinREQType([sig getArgumentTypeAtIndex:i])!='@') return NO;
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
static BOOL DyyinREQVoidBlock(id callback) { return DyyinREQObjectBlock(callback,0); }
static DyyinREQuietTicketV103 *DyyinREQTicket(id controller, id config, id context, id schema) {
    DyyinREQuietTicketV103 *controllerTicket=controller ? objc_getAssociatedObject(controller,&DyyinREQuietKey) : nil;
    DyyinREQuietTicketV103 *configTicket=config ? objc_getAssociatedObject(config,&DyyinREQuietKey) : nil;

    switch (DyyinREQuietExistingBinding((__bridge const void *)controllerTicket,(__bridge const void *)configTicket,NULL)) {
        case DyyinREQuietControllerBinding: return controllerTicket;
        case DyyinREQuietConfigBinding: return configTicket;
        case DyyinREQuietContextBinding: break;
        case DyyinREQuietConflictingBindings: {

            DyyinREQuietTicketV103 *rejected=[DyyinREQuietTicketV103 new]; rejected.retired=YES; return rejected;
        }
        case DyyinREQuietUnbound: break;
    }
    if (!NSThread.isMainThread) return nil;
    DyyinREQuietTicketV103 *ticket=DyyinREQuietScope;

    if (controller && ticket) objc_setAssociatedObject(controller,&DyyinREQuietKey,ticket,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return ticket;
}
static void DyyinREQTag(id object, DyyinREQuietTicketV103 *ticket) {
    if (object && ticket && !objc_getAssociatedObject(object,&DyyinREQuietKey))
        objc_setAssociatedObject(object,&DyyinREQuietKey,ticket,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static BOOL DyyinREQRouteValid(DyyinREQuietTicketV103 *ticket) {
    return NSThread.isMainThread && ticket && !ticket.retired &&
        (ticket.manual ? (!ticket.manualValidation || ticket.manualValidation()) : [ticket.session valid]);
}
static void DyyinREQInScope(DyyinREQuietTicketV103 *ticket, dispatch_block_t operation) {
    DyyinREQuietTicketV103 *previous=DyyinREQuietScope; DyyinREQuietScope=ticket;
    @try { operation(); }
    @finally { DyyinREQuietScope=previous; }
}
static id DyyinREQNativeObject(id object, NSString *name, DyyinREQuietTicketV103 *ticket) {
    SEL selector=NSSelectorFromString(name);
    @try {
        if (!object || ![object respondsToSelector:selector] || !DyyinREQSignature(object_getClass(object),selector,"@","")) {
             return nil;
        }
        id value=((id(*)(id,SEL))[object methodForSelector:selector])(object,selector);
         return value;
    } @catch (NSException *error) {
         @throw;
    }
}
static BOOL DyyinREQNativeFlag(id object, NSString *name, DyyinREQuietTicketV103 *ticket) {
    SEL selector=NSSelectorFromString(name);
    @try {
        if (!object || ![object respondsToSelector:selector] || !DyyinREQSignature(object_getClass(object),selector,"Bc","")) {
             return NO;
        }
        BOOL value=((BOOL(*)(id,SEL))[object methodForSelector:selector])(object,selector);
         return value;
    } @catch (NSException *error) {
         @throw;
    }
}
static id DyyinREQService(id attacher, NSString *name, DyyinREQuietTicketV103 *ticket) {
    Class di=NSClassFromString(@"IESLiveDIManager");
    Protocol *protocol=NSProtocolFromString(name);
    SEL selector=NSSelectorFromString(@"objectforProtocol:protocolName:withContextAtttacher:");
    if (!attacher || !protocol || !DyyinREQSignature(object_getClass(di),selector,"@","@@@")) {
         return nil;
    }
    @try {
        id value=((id(*)(id,SEL,id,id,id))[di methodForSelector:selector])(di,selector,protocol,name,attacher);
         return value;
    } @catch (NSException *error) {
         @throw;
    }
}
static NSString *DyyinREQRoomNumber(id value) {
    if ([value isKindOfClass:NSNumber.class]) {

        const char *type=DyyinREQType([value objCType]);
        if (!*type || !strchr("qQilILsScC",*type) || [value isKindOfClass:[@(YES) class]]) return nil;
        value=[value stringValue];
    }
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length]>20 ||
        [value characterAtIndex:0]=='0') return nil;
    for (NSUInteger i=0;i<[value length];i++) if ([value characterAtIndex:i]<'0' || [value characterAtIndex:i]>'9') return nil;
    return value;
}
static id DyyinREQCurrentRoom(id service, DyyinREQuietTicketV103 *ticket) {
    id room=service;
    NSMutableSet *seen=[NSMutableSet new];
    Class serviceClass=NSClassFromString(@"IESLiveRoomService");

    for (NSUInteger depth=0;serviceClass && [room isKindOfClass:serviceClass];depth++) {
        NSValue *pointer=[NSValue valueWithPointer:(__bridge const void *)room];
        if (!(depth<4 && ![seen containsObject:pointer])) return nil;
        [seen addObject:pointer];
        room=DyyinREQNativeObject(room,@"roomModel",ticket);
        if (!(room!=nil)) return nil;
    }
    NSString *identity=nil;
    for (NSString *key in @[@"roomID",@"idStr",@"id_p"]) {

        id raw=DyyinREModelValue(room,key);
        if (!raw || [raw isEqual:@""] || [raw isEqual:@0] || [raw isEqual:@"0"]) continue;
        NSString *number=DyyinREQRoomNumber(raw);

        if (!(number!=nil) ||
            !(!identity || [identity isEqual:number])) return nil;
        identity=number;
    }
    if (!(identity!=nil) ||
        !([identity isEqual:ticket.room])) return nil;

    return room;
}
static NSString *DyyinREQPopupRejection(id schema) {
    if (![schema isKindOfClass:NSString.class]) return @"popup-not-string";
    if (![schema length]) return @"popup-empty";
    if ([schema length]>32768) return @"popup-over-limit";
    NSURLComponents *route=[NSURLComponents componentsWithString:schema];
    if (![route.scheme isEqual:@"sslocal"]) return @"popup-scheme-unsupported";
    if (![@[@"webcast_lynxview",@"lynxview_popup"] containsObject:route.host]) return @"popup-host-unsupported";
    NSString *type=nil, *page=nil;
    for (NSURLQueryItem *item in route.queryItems) {
        if ([item.name isEqual:@"type"]) { if (type) return @"popup-duplicate-type"; type=item.value ?: @""; }
        if ([item.name isEqual:@"url"]) { if (page) return @"popup-duplicate-page"; page=item.value ?: @""; }
        if ([item.name isEqual:@"__webcast_host"]) return @"popup-host-override";
    }

    if ([route.host isEqual:@"webcast_lynxview"] ? ![type isEqual:@"popup"] : (type && ![type isEqual:@"popup"])) return @"popup-type-unsupported-or-missing";
    NSURLComponents *content=page.length ? [NSURLComponents componentsWithString:page] : nil;
    return [@[@"https",@"http"] containsObject:content.scheme] && content.host.length>0 ? nil : @"popup-page-unsupported";
}
static BOOL DyyinREQNativePopupSchema(id schema) { return DyyinREQPopupRejection(schema)==nil; }

static BOOL DyyinREQModernOpen(DyyinREQuietSessionV103 *session, id manager) {
    DyyinREQuietTicketV103 *ticket=session.ticket;

    if (![session valid]) {

        if (NSThread.isMainThread) [session cancel]; return NO;
    }
    if (session.ticket.nativeStarted) return YES;
    session.ticket.nativeStarted=YES;
    @try {

        if (!(DyyinREQuietModernRouteReady()) ||
            !([manager isKindOfClass:NSClassFromString(@"IESLiveLuckyBoxServiceManager")])) goto unavailable;

        id service=DyyinREQNativeObject(manager,@"roomModel",ticket);
        id room=DyyinREQCurrentRoom(service,ticket);
        if (!room) goto unavailable;

        id user=DyyinREQNativeObject(NSClassFromString(@"AWEUserService"),@"sharedService",ticket);
        if (!(DyyinREQNativeFlag(user,@"isLogin",ticket))) goto unavailable;
        BOOL authorized=DyyinREQNativeFlag(service,@"isAnchor",ticket) ||
            DyyinREQNativeFlag(DyyinREQNativeObject(room,@"owner",ticket),@"isContentAuthorizedToOppositeClient",ticket);
        if (!(authorized)) goto unavailable;

        id handler=DyyinREQService(manager,@"IESLiveAioLinkLuckyBoxRouterService",ticket);
        SEL open=NSSelectorFromString(@"openHybridFromNative:currentMethod:completion:");
        if (!([handler isKindOfClass:NSClassFromString(@"IESLiveAioLinkRouterServiceHandler")])) goto unavailable;
        BOOL signature=DyyinREQSignature(object_getClass(handler),open,"v","@@@");

        if (!(signature)) goto unavailable;

        id config=DyyinREQNativeObject(handler,@"config",ticket);
        if (!(config!=nil)) goto unavailable;
        if (!([DyyinREQNativeObject(config,@"protocolName",ticket) isEqual:@"webcast.revenue.biz.luckyBox.LuckyBoxRouterService"])) goto unavailable;
        id methods=DyyinREQNativeObject(config,@"methodList",ticket), selected=nil;
        if (!([methods isKindOfClass:NSArray.class]) ||
            !([methods count]<=128)) goto unavailable;
        for (id method in methods) {
            if (![DyyinREQNativeObject(method,@"selectorName",ticket) isEqual:@"openGrabLuckyBoxView"]) continue;
            if (!(selected==nil)) goto unavailable;
            selected=method;
        }
        if (!(selected!=nil) ||
            !([DyyinREQNativeObject(selected,@"methodName",ticket) isEqual:@"OpenGrabLuckyBoxView"]) ||
            !([DyyinREQNativeObject(selected,@"protocolName",ticket) isEqual:@"IESLiveAioLinkLuckyBoxRouterService"])) goto unavailable;
        id names=DyyinREQNativeObject(selected,@"paramsNames",ticket);
        if (!([names isKindOfClass:NSArray.class]) ||
            !([names count]==0)) goto unavailable;

        id schema=DyyinREQNativeObject(selected,@"fallBackURL",ticket);

        if (!([schema isKindOfClass:NSString.class]) ||
            !([schema length]>0) ||
            !([schema length]<=32768)) goto unavailable;
        NSURLComponents *route=[NSURLComponents componentsWithString:schema];

        if (!([route.scheme isEqual:@"sslocal"]) ||
            !(route.host.length>0)) goto unavailable;
        NSMutableDictionary *params=[NSMutableDictionary new];
        DyyinREQTag(params,session.ticket);
        __block BOOL submitted=NO;

        [session perform:^{
            ((void(*)(id,SEL,id,id,id))[handler methodForSelector:open])(handler,open,params,selected,nil);
            submitted=YES;
        }];
        if (submitted && [session valid]) return YES;

    } @catch (__unused NSException *error) {  }
unavailable:
    DyyinRecordHook(@"红包静默 / 原生独立路由不可用",NO);
    [session cancel]; return NO;
}
static id DyyinREQSettings(DyyinREQuietTicketV103 *ticket) {

    Class ab=NSClassFromString(@"NacosABManager"); SEL enabled=NSSelectorFromString(@"enableWithProtocolName:");
    id settings=nil;
    BOOL useNacos=DyyinREQSignature(object_getClass(ab),enabled,"Bc","@") &&
        ((BOOL(*)(id,SEL,id))[ab methodForSelector:enabled])(ab,enabled,@"IESLiveSettings");
    if (useNacos) {
        Class nacos=NSClassFromString(@"Nacos"); SEL provider=NSSelectorFromString(@"settings");
        if (DyyinREQSignature(object_getClass(nacos),provider,"@#",""))
            settings=((id(*)(id,SEL))[nacos methodForSelector:provider])(nacos,provider);
    } else {
        id di=DyyinREQNativeObject(NSClassFromString(@"IESLiveDIManager"),@"shared",ticket);
        id app=DyyinREQNativeObject(di,@"appDI",ticket);
        Protocol *protocol=NSProtocolFromString(@"IESLiveSettings");
        SEL lookup=NSSelectorFromString(@"objectWithProtocol:protocolName:");
        if (protocol && DyyinREQSignature(object_getClass(app),lookup,"@","@@"))
            settings=((id(*)(id,SEL,id,id))[app methodForSelector:lookup])(app,lookup,protocol,@"IESLiveSettings");
    }
    return settings;
}
static BOOL DyyinREQSilentAuthorization(id service, id owner, id user, id settings, DyyinREQuietTicketV103 *ticket) {
    if (DyyinREQNativeFlag(service,@"isAnchor",ticket)) return YES;
    SEL flag=NSSelectorFromString(@"isContentAuthorizedToOppositeClient");
    if (!DyyinREQSignature(object_getClass(owner),flag,"Bc","")) return NO;

    if (!DyyinREQNativeFlag(owner,NSStringFromSelector(flag),ticket)) return YES;
    SEL dictionary=NSSelectorFromString(@"dictionaryForKey:");
    if (DyyinREQSignature(object_getClass(settings),dictionary,"@","@")) {
        id config=((id(*)(id,SEL,id))[settings methodForSelector:dictionary])(settings,dictionary,@"live_open_authorize_config");
        id bypass=[config isKindOfClass:NSDictionary.class] ? [config objectForKey:@"lucky_box_open_auth"] : nil;
        if ([bypass isKindOfClass:NSNumber.class] && [bypass boolValue]) return YES;
    }
    id account=DyyinREQNativeObject(user,@"currentLoginUser",ticket);
    if (DyyinREQNativeFlag(account,NSStringFromSelector(flag),ticket)) return YES;
    SEL number=NSSelectorFromString(@"numberForKey:");
    if (DyyinREQSignature(object_getClass(settings),number,"@","@")) {
        id skip=((id(*)(id,SEL,id))[settings methodForSelector:number])(settings,number,@"live_enable_skip_authorization_guide");
        if ([skip isKindOfClass:NSNumber.class] && [skip boolValue]) return YES;
    }
    return NO;
}
static void DyyinREQEndBusinessOpen(DyyinREQBusinessOpenV103 *opening) {
    opening.waiting=NO; opening.scheduled=NO;
}
static BOOL DyyinREQCurrentBusinessOpen(DyyinREQBusinessOpenV103 *opening) {
    @try {
        if (!NSThread.isMainThread || !opening.manager || !opening.router ||
            !opening.validation || !opening.validation() ||
            ![opening.account isEqual:DyyinREQRoomNumber(DyyinCurrentAccountID())]) return NO;
        id service=DyyinREQNativeObject(opening.manager,@"roomModel",opening.ticket);
        return DyyinREQCurrentRoom(service,opening.ticket)!=nil;
    } @catch (__unused NSException *exception) {
         return NO;
    }
}
static BOOL DyyinREQBusinessPopup(id value) {

    return DyyinREQOfficialBusiness(value);
}
static BOOL DyyinREQMatchesBusinessOpen(DyyinREQBusinessOpenV103 *opening, id request) {
    id schema=DyyinREModelValue(request,@"schema");
    return DyyinREQBusinessPopup(schema) || (opening.expectedSchema.length && [opening.expectedSchema isEqual:schema]);
}
static void DyyinREQInvokeBusiness(DyyinREQBusinessOpenV103 *opening) {
    opening.scheduled=NO;
    if (opening.closing) return;
    DyyinREQuietTicketV103 *ticket=opening.manual ?: opening.ticket;
    if (!opening.waiting || !DyyinREQCurrentBusinessOpen(opening) || !DyyinREQRouteValid(ticket)) {
        [opening.ticket.session cancel];
        if (!opening.invocations) DyyinREQEndBusinessOpen(opening);
        return;
    }
    opening.invocations++; opening.failed=NO;
    objc_setAssociatedObject(opening.manager,&DyyinREQBusinessLastCallKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    DyyinREQuietTicketV103 *previous=DyyinREQuietScope; DyyinREQuietScope=nil;
    @try {
        ((void(*)(id,SEL))DyyinREQuietOrigManagerOpen)(opening.manager,NSSelectorFromString(@"openGrabLuckyBoxView"));
    } @catch (__unused NSException *exception) {
        opening.failed=YES;

        [opening.ticket.session cancel];
    } @finally { DyyinREQuietScope=previous; }
}
static void DyyinREQScheduleBusiness(DyyinREQBusinessOpenV103 *opening) {
    if (opening.scheduled || opening.closing) return;
    double previous=[objc_getAssociatedObject(opening.manager,&DyyinREQBusinessLastCallKey) doubleValue];
    double delay=MAX(0,.8-(CACurrentMediaTime()-previous));
    if (!previous || delay<=0) { DyyinREQInvokeBusiness(opening); return; }
    opening.scheduled=YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (!opening.scheduled || !opening.waiting ||
            objc_getAssociatedObject(opening.manager,&DyyinREQBusinessOpenKey)!=opening) return;
        DyyinREQInvokeBusiness(opening);
    });
}
static BOOL DyyinREQAdoptBusinessOpen(id manager) {
    DyyinREQBusinessOpenV103 *opening=objc_getAssociatedObject(manager,&DyyinREQBusinessOpenKey);
    if (!opening || opening.manager!=manager) return NO;
    if (!DyyinREQCurrentBusinessOpen(opening)) return NO;

    [opening.ticket.session cancel];
    if (!opening.manual || !opening.waiting) {
        if (!opening.waiting) opening.invocations=0;
        opening.manual=[DyyinREQuietTicketV103 new]; opening.manual.manual=YES; opening.manual.room=opening.ticket.room;
        opening.manual.manualValidation=opening.validation; opening.manual.businessOpen=opening;
        opening.nativeResult=nil; opening.manualController=nil; opening.closed=NO; opening.mounted=NO;

    }
    opening.waiting=YES;
    objc_setAssociatedObject(opening.router,&DyyinREQBusinessOpenKey,opening,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    DyyinREQScheduleBusiness(opening);
    return YES;
}
static BOOL DyyinREQConsumeBusinessOpen(id router, id request, DyyinREQuietTicketV103 **owner) {
    DyyinREQBusinessOpenV103 *opening=objc_getAssociatedObject(router,&DyyinREQBusinessOpenKey);
    if (!opening.waiting || opening.router!=router || !DyyinREQMatchesBusinessOpen(opening,request)) return NO;
    BOOL current=DyyinREQCurrentBusinessOpen(opening);
    DyyinREQuietTicketV103 *ticket=opening.manual ?: opening.ticket;
    DyyinREQEndBusinessOpen(opening);
    DyyinREQTag(request,ticket);
    if (!current || !DyyinREQRouteValid(ticket)) {
        ticket.retired=YES;

        [opening.ticket.session cancel]; *owner=nil; return YES;
    }
    *owner=ticket;

    return YES;
}
static BOOL DyyinREQRepeatedBusinessOpen(id router, id request, id *result) {
    DyyinREQBusinessOpenV103 *opening=objc_getAssociatedObject(router,&DyyinREQBusinessOpenKey);
    if (!NSThread.isMainThread || opening.router!=router || opening.waiting ||
        !opening.manual || opening.invocations<2 || !DyyinREQMatchesBusinessOpen(opening,request)) return NO;

    opening.invocations--;
    DyyinREQuietTicketV103 *duplicate=[DyyinREQuietTicketV103 new]; duplicate.retired=YES;
    DyyinREQTag(request,duplicate);
    UIViewController *vc=opening.manualController;
    if (opening.mounted && (!vc || !vc.viewIfLoaded.window ||
        !(vc.parentViewController || vc.presentingViewController) || vc.isBeingDismissed || vc.isMovingFromParentViewController))
        opening.closed=YES;
    BOOL valid=DyyinREQCurrentBusinessOpen(opening) && DyyinREQRouteValid(opening.manual) && !opening.closed;
    *result=valid ? opening.nativeResult : nil;

    return YES;
}
static BOOL DyyinREQBusinessStart(DyyinREQuietSessionV103 *session, id manager, NSArray *models) {
    DyyinREQuietTicketV103 *ticket=session.ticket;
    if (![session valid]) {  [session cancel]; return NO; }
    if (ticket.nativeStarted) return YES;
    ticket.nativeStarted=YES;
    @try {

        if (!(DyyinREQuietModernRouteReady()) ||
            !([manager isKindOfClass:NSClassFromString(@"IESLiveLuckyBoxServiceManager")])) goto unavailable;

        id service=DyyinREQNativeObject(manager,@"roomModel",ticket);
        id room=DyyinREQCurrentRoom(service,ticket); if (!room) goto unavailable;

        id user=DyyinREQNativeObject(NSClassFromString(@"AWEUserService"),@"sharedService",ticket);
        if (!(DyyinREQNativeFlag(user,@"isLogin",ticket))) goto unavailable;
        id owner=DyyinREModelValue(room,@"owner");
        id settings=DyyinREQSettings(ticket);
        if (!(DyyinREQSilentAuthorization(service,owner,user,settings,ticket))) goto unavailable;
        NSString *account=DyyinREQRoomNumber(DyyinCurrentAccountID());
        NSMutableSet *ids=[NSMutableSet new];
        if ([models isKindOfClass:NSArray.class] && models.count<=10) for (id model in models) {
            NSString *box=DyyinREModelID(model); if (!box || [ids containsObject:box]) goto unavailable;
            [ids addObject:box];
        }
        if (!(account && ids.count>0)) goto unavailable;
        id router=DyyinREQService(manager,@"IESLiveAioLinkRouter",ticket);
        SEL open=NSSelectorFromString(@"openHybridDialog:");
        BOOL canOpen=[router isKindOfClass:NSClassFromString(@"IESLiveAioLinkRouterImpl")] && DyyinREQSignature(object_getClass(router),open,"@","@");
        if (!(canOpen)) goto unavailable;
        DyyinREQBusinessOpenV103 *prior=objc_getAssociatedObject(router,&DyyinREQBusinessOpenKey);
        if (!(!prior.waiting && !prior.closing)) goto unavailable;
        if (!([session valid] && DyyinREQCurrentRoom(service,ticket)!=nil)) goto unavailable;
        session.seedBoxIDs=ids;
        DyyinREQBusinessOpenV103 *opening=[DyyinREQBusinessOpenV103 new];
        opening.ticket=ticket; ticket.businessOpen=opening;
        opening.validation=session.manualValidation ?: session.validation;
        opening.account=account; opening.manager=manager; opening.router=router; opening.waiting=YES;
        SEL setting=NSSelectorFromString(@"stringForKey:");
        if (DyyinREQSignature(object_getClass(settings),setting,"@","@")) {
            id schema=((id(*)(id,SEL,id))[settings methodForSelector:setting])(settings,setting,@"revenue_lucky_box_rush_schema");
            if ([schema isKindOfClass:NSString.class] && [schema length]<=32768) opening.expectedSchema=schema;
        }
        objc_setAssociatedObject(manager,&DyyinREQBusinessOpenKey,opening,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(router,&DyyinREQBusinessOpenKey,opening,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        DyyinREQScheduleBusiness(opening);
        return !session.stopped;
    } @catch (__unused NSException *exception) {

    }
unavailable:
    [session cancel]; return NO;
}

static char DyyinREQOfficialKey, DyyinREQOfficialNotifiedKey;
static __thread void *DyyinREQOfficialScope;
static BOOL DyyinREQOfficialBusiness(id value) {
    NSString *schema=[value isKindOfClass:NSURL.class] ? [value absoluteString] : value;
    if (![schema isKindOfClass:NSString.class] || !schema.length || schema.length>32768) return NO;
    NSURLComponents *route=[NSURLComponents componentsWithString:schema];
    if (![route.scheme.lowercaseString isEqual:@"sslocal"] ||
        ![@[@"webcast_lynxview",@"lynxview_popup",@"webcast_redirect",@"luckybox",@"red_envelope"] containsObject:route.host.lowercaseString]) return NO;
    NSArray *businesses=@[@"luckybox",@"lucky_box",@"red_envelope",@"redenvelope",@"luckymoney"];
    if ([businesses containsObject:route.host.lowercaseString]) return YES;
    for (NSURLQueryItem *item in route.queryItems) {
        NSString *key=item.name.lowercaseString, *text=item.value.lowercaseString;
        if ([@[@"entry",@"business",@"business_type"] containsObject:key] && [businesses containsObject:text]) return YES;
        if (![key isEqual:@"url"]) continue;
        NSURLComponents *page=[NSURLComponents componentsWithString:text];
        if (![@[@"https",@"http"] containsObject:page.scheme]) continue;
        if ([page.path hasSuffix:@"/revenue_short_touch_lynx_douyin/pages/red_packet_v3/template.js"]) return YES;

        for (NSString *part in page.path.pathComponents) {
            for (NSString *business in businesses) {
                NSString *bounded=[NSString stringWithFormat:@"_%@_",part];
                if ([bounded containsString:[NSString stringWithFormat:@"_%@_",business]]) return YES;
            }
        }
    }
    return NO;
}
static void DyyinREQOfficialBind(id object, id route) {
    if ([object isKindOfClass:NSString.class] || [object isKindOfClass:NSURL.class] ||
        [object isKindOfClass:NSNumber.class] || object==NSNull.null ||
        ([object isKindOfClass:NSDictionary.class] && ![object count])) return;
    if (object && route && !objc_getAssociatedObject(object,&DyyinREQOfficialKey))
        objc_setAssociatedObject(object,&DyyinREQOfficialKey,route,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static id DyyinREQOfficialRoute(id controller, id config, id schema) {
    DyyinREQuietTicketV103 *owner=(controller ? objc_getAssociatedObject(controller,&DyyinREQuietKey) : nil) ?:
        (config ? objc_getAssociatedObject(config,&DyyinREQuietKey) : nil) ?:
        (NSThread.isMainThread ? DyyinREQuietScope : nil);
    if (owner && (!owner.manual || owner.retired)) return nil;
    id route=(controller ? objc_getAssociatedObject(controller,&DyyinREQOfficialKey) : nil) ?:
        (config ? objc_getAssociatedObject(config,&DyyinREQOfficialKey) : nil) ?: (__bridge id)DyyinREQOfficialScope;
    if (!route && (owner.manual || DyyinREQOfficialBusiness(schema))) route=[NSObject new];
    DyyinREQOfficialBind(controller,route); DyyinREQOfficialBind(config,route); return route;
}
static void DyyinREQOfficialMounted(id controller, id route) {
    if (!NSThread.isMainThread || !route || ![controller isKindOfClass:UIViewController.class] ||
        objc_getAssociatedObject(controller,&DyyinREQOfficialKey)!=route) return;
    DyyinREQuietTicketV103 *owner=objc_getAssociatedObject(controller,&DyyinREQuietKey);
    if (owner && (!owner.manual || owner.retired)) return;
    UIViewController *vc=controller;
    if (!vc.viewIfLoaded.window || !(vc.parentViewController || vc.presentingViewController) ||
        vc.isBeingDismissed || vc.isMovingFromParentViewController ||
        objc_getAssociatedObject(vc,&DyyinREQOfficialNotifiedKey)==route) return;
    objc_setAssociatedObject(vc,&DyyinREQOfficialNotifiedKey,route,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DyyinREQBusinessOpenV103 *opening=owner.businessOpen;
    if (owner.manual && opening.manual==owner) { opening.manualController=vc; opening.mounted=YES; }
    DyyinREQuietTicketV103 *previous=DyyinREQuietScope; DyyinREQuietScope=nil;
    void *officialPrevious=DyyinREQOfficialScope; DyyinREQOfficialScope=NULL;
    @try { DyyinREObserveOfficialContainer(vc); }
    @catch (__unused NSException *error) { DyyinRecordHook(@"红包路由 / 官方容器观察",NO); }
    @finally { DyyinREQuietScope=previous; DyyinREQOfficialScope=officialPrevious; }
}
static id DyyinREQOfficialCompletion(id controller, id completion) {
    id route=controller ? objc_getAssociatedObject(controller,&DyyinREQOfficialKey) : nil;
    if (!route || !DyyinREQVoidBlock(completion)) return completion;
    void (^nativeFinish)(void)=[completion copy];
    return [^{
        if (nativeFinish) nativeFinish();
        DyyinREQOfficialMounted(controller,route);
    } copy];
}

static id DyyinREQRouteSchema(id schema, id config, id controller) {

    for (id object in @[schema ?: NSNull.null,config ?: NSNull.null,controller ?: NSNull.null]) {
        if ([object isKindOfClass:NSString.class] || [object isKindOfClass:NSURL.class]) return object;
        for (NSString *key in @[@"schema",@"__origin_annie_schema",@"originURL",@"resolvedURL",@"url"]) {
            id value=DyyinREModelValue(object,key);
            if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSURL.class]) return value;
        }
    }
    return nil;
}

@implementation DyyinREQuietSessionV103
+ (instancetype)beginWithHost:(UIViewController *)host room:(NSString *)room valid:(BOOL(^)(void))valid {
    NSString *rejection=!NSThread.isMainThread ? @"begin-off-main-thread" : !DyyinREQuietReady ? @"begin-hooks-unavailable" :
        !host.viewIfLoaded.window ? @"begin-host-not-visible" : !room.length ? @"begin-room-missing" : !valid ? @"begin-validation-missing" :
        !valid() ? @"begin-validation-false" : nil;
    if (rejection) return nil;
    [DyyinREQuietPending.session cancel];
    DyyinREQuietSessionV103 *session=[self new]; session.host=host; session.validation=valid;
    DyyinREQuietTicketV103 *ticket=[DyyinREQuietTicketV103 new]; ticket.session=session; ticket.room=room;
    session.ticket=ticket; DyyinREQuietPending=ticket; return session;
}
- (BOOL)valid {
    return NSThread.isMainThread && !_stopped && !_ticket.retired && _validation && _validation() &&
        _host.viewIfLoaded.window && !_host.isBeingDismissed && !_host.isMovingFromParentViewController;
}
- (UIView *)rootView { return _parent.viewIfLoaded; }

- (void)perform:(dispatch_block_t)open {
    if (![self valid] || !open) return;
    DyyinREQuietTicketV103 *previous=DyyinREQuietScope; DyyinREQuietScope=_ticket;
    @try { open(); } @catch (__unused NSException *e) {
         [self cancel];
    }
    @finally { DyyinREQuietScope=previous; }
}
- (BOOL)openModernWithManager:(id)manager { return DyyinREQModernOpen(self,manager); }
- (BOOL)openModernWithManager:(id)manager models:(NSArray *)models remaining:(NSDictionary<NSString *,NSNumber *> *)remaining {
    return DyyinREQBusinessStart(self,manager,models);
}
- (BOOL)ownsView:(UIView *)view {
    return [self valid] && !_mounting && _appeared && _controller.parentViewController==_parent &&
        view.window==_host.viewIfLoaded.window && [view isDescendantOfView:self.rootView];
}
- (BOOL)attach:(UIViewController *)controller router:(id)router schema:(id)schema context:(id)context completion:(id)completion {
    if (!([self valid]) ||
        !([controller isKindOfClass:UIViewController.class])) return NO;
    if (_controller) {
        if (!(_controller==controller)) return NO;

        return _mounting || _appeared;
    }
    if (!(controller!=_host) ||
        !(controller.parentViewController==nil) ||
        !(controller.presentingViewController==nil) ||
        !(!CGRectIsEmpty(_host.view.bounds))) return NO;
    SEL add=NSSelectorFromString(@"_addChildViewController:fromVC:targetView:animated:context:completion:");
    SEL query=NSSelectorFromString(@"getQueryItemsWithSchema:");
    if (router) {
        BOOL addOK=DyyinREQSignature(object_getClass(router),add,"v","@@@B@@");

        if (!(addOK)) return NO;
        BOOL queryOK=DyyinREQSignature(object_getClass(router),query,"@","@");

        if (!(queryOK)) return NO;
    } else {

        if (!(DyyinREQVoidBlock(completion))) return NO;
        for (NSString *name in @[@"show",@"popupShowAnimationFinished"]) {
            SEL sel=NSSelectorFromString(name); BOOL ok=DyyinREQSignature(object_getClass(controller),sel,"v","");

            if (!(ok)) return NO;
        }
    }
    _mounting=YES; _controller=controller; _parent=[DyyinREQuietHostV103 new]; DyyinREQTag(controller,_ticket);
    UIViewController *host=_host; UIView *container=_parent.view; container.frame=host.view.bounds;
    container.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [host addChildViewController:_parent]; [_parent beginAppearanceTransition:YES animated:NO];
    [host.view insertSubview:container atIndex:0]; [_parent didMoveToParentViewController:host]; [_parent endAppearanceTransition];
    if (router) {
        id params=((id(*)(id,SEL,id))objc_msgSend)(router,query,schema); if (params) DyyinWrite(router,@"routerParams",params);
        ((void(*)(id,SEL,id,id,id,BOOL,id,id))objc_msgSend)(router,add,controller,_parent,container,NO,context,completion);
    } else {

        [_parent addChildViewController:controller]; controller.view.frame=container.bounds;
        [controller beginAppearanceTransition:YES animated:NO]; [container addSubview:controller.view];
        [controller didMoveToParentViewController:_parent];

        ((void(*)(id,SEL))objc_msgSend)(controller,NSSelectorFromString(@"show"));
        ((void(*)(id,SEL))objc_msgSend)(controller,NSSelectorFromString(@"popupShowAnimationFinished"));
        [controller endAppearanceTransition];
    }
    controller.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [container setNeedsLayout]; [container layoutIfNeeded];
    _mounting=NO; _appeared=controller.parentViewController==_parent && controller.view.window==host.view.window;
    if (!([self valid] && _appeared)) { [self cancel]; return NO; }
    if (!router && completion) ((void(^)(void))completion)();

    DyyinRecordHook(@"红包运行 / 静默页面已挂载",YES); return YES;
}
- (void)cancel {
    if (_stopped) return;
    _stopped=YES; _ticket.retired=YES; _validation=nil;

    if (DyyinREQuietPending==_ticket) DyyinREQuietPending=nil;
    UIViewController *controller=_controller; DyyinREQuietHostV103 *parent=_parent;
    DyyinREQuietTicketV103 *ticket=_ticket;
    DyyinREQBusinessOpenV103 *opening=ticket.businessOpen;
    _controller=nil; _parent=nil;
    BOOL nativeClose=parent && controller.parentViewController==parent && DyyinREQuietOrigDismiss &&
        [controller isKindOfClass:NSClassFromString(@"BDXPopupViewController")] &&
        DyyinREQSignature(object_getClass(controller),NSSelectorFromString(@"dismissWithAnimated:completion:"),"v","B@");
    if (opening.ticket==ticket) {
        opening.closing=nativeClose;

        if (!opening.invocations && !opening.manual) DyyinREQEndBusinessOpen(opening);
    }
    __block BOOL cleaned=NO;
    dispatch_block_t cleanup=^{
        if (cleaned) return; cleaned=YES;
        if (parent && controller.parentViewController==parent) {
            [controller beginAppearanceTransition:NO animated:NO]; [controller willMoveToParentViewController:nil];
            [controller.viewIfLoaded removeFromSuperview];
            [controller endAppearanceTransition]; [controller removeFromParentViewController];
        }
        if (parent.parentViewController) {
            [parent beginAppearanceTransition:NO animated:NO]; [parent willMoveToParentViewController:nil];
            [parent.viewIfLoaded removeFromSuperview]; [parent removeFromParentViewController]; [parent endAppearanceTransition];
        }
        if (opening.ticket==ticket && opening.closing) {
            opening.closing=NO;
            if (opening.manager)
                objc_setAssociatedObject(opening.manager,&DyyinREQBusinessLastCallKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (opening.manual && opening.waiting) DyyinREQScheduleBusiness(opening);
        }
    };
    if (nativeClose) {

        void (^finished)(void)=^{
            if (NSThread.isMainThread) cleanup(); else dispatch_async(dispatch_get_main_queue(),cleanup);
        };
        @try {

            ((void(*)(id,SEL,BOOL,id))DyyinREQuietOrigDismiss)(controller,NSSelectorFromString(@"dismissWithAnimated:completion:"),NO,finished);
        } @catch (__unused NSException *exception) {
             cleanup();
        }
        if (!cleaned) {

            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{
                if (cleaned) return;

                cleanup();
            });
        }
    } else cleanup();

}
@end
void DyyinREQuietManualTakeover(void) {
    if (!NSThread.isMainThread) return;
    DyyinREQuietTicketV103 *ticket=DyyinREQuietPending;
    [ticket.session cancel];
    if (DyyinREQuietPending==ticket) DyyinREQuietPending=nil;
}
BOOL DyyinREQuietBusinessOpening(id manager) {
    if (!NSThread.isMainThread || !manager) return NO;
    DyyinREQBusinessOpenV103 *opening=objc_getAssociatedObject(manager,&DyyinREQBusinessOpenKey);
    return (opening.waiting || opening.closing) && opening.manager==manager;
}
void DyyinREQuietPerformManual(dispatch_block_t open) {
    if (!NSThread.isMainThread || !open) return;
    DyyinREQuietManualTakeover();
    DyyinREQuietTicketV103 *ticket=[DyyinREQuietTicketV103 new]; ticket.manual=YES;
    DyyinREQuietTicketV103 *previous=DyyinREQuietScope; DyyinREQuietScope=ticket;
    @try { open(); }
    @finally { DyyinREQuietScope=previous; }
}
static void DyyinREQManagerOpen(id manager, SEL cmd) {
    DyyinREQuietTicketV103 *ticket=NSThread.isMainThread ? DyyinREQuietScope : nil;
    if (NSThread.isMainThread && (!ticket || ticket.manual) && DyyinREQAdoptBusinessOpen(manager)) return;
    if (ticket && !ticket.manual) {
        if (DyyinREQRouteValid(ticket)) [ticket.session openModernWithManager:manager];
        return;
    }
    if (NSThread.isMainThread)
        objc_setAssociatedObject(manager,&DyyinREQBusinessLastCallKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void(*)(id,SEL))DyyinREQuietOrigManagerOpen)(manager,cmd);
}

static id DyyinREQAioDialogRoute(id router, SEL cmd, id request) {
    DyyinREQuietTicketV103 *ticket=DyyinREQTicket(nil,request,nil,DyyinREModelValue(request,@"schema"));
    if (!ticket) {
        if (NSThread.isMainThread && DyyinREQuietPending) DyyinRecordHook(@"红包静默 / AioLink请求归属",NO);
        return ((id(*)(id,SEL,id))DyyinREQuietOrigAioDialog)(router,cmd,request);
    }
    DyyinREQTag(request,ticket);
    if (!DyyinREQRouteValid(ticket)) {

        DyyinRecordHook(@"红包静默 / 过期AioLink请求已拦截",YES); return nil;
    }
    if (!ticket.manual && !DyyinREQuietAioReady) {

        DyyinRecordHook(@"红包静默 / AioLink路由能力",NO); [ticket.session cancel]; return nil;
    }
    if (!ticket.manual && ticket.nativeStarted && !DyyinREQNativePopupSchema(DyyinREModelValue(request,@"schema"))) {

        [ticket.session cancel]; return nil;
    }

    DyyinRecordHook(@"红包静默 / AioLink请求归属",YES);
    DyyinREQuietTicketV103 *previous=DyyinREQuietScope; DyyinREQuietScope=ticket;
    @try { return ((id(*)(id,SEL,id))DyyinREQuietOrigAioDialog)(router,cmd,request); }
    @finally { DyyinREQuietScope=previous; }
}

typedef void (^DyyinREQRedirectCompletion)(NSString *, NSDictionary *, NSError *);
static void DyyinREQRedirectRoute(id router, SEL cmd, id params, id completion) {
    DyyinREQuietTicketV103 *ticket=DyyinREQTicket(nil,params,nil,nil);
    id official=(__bridge id)DyyinREQOfficialScope;
    if (!ticket) {

        BOOL canObserve=NO;
        @try { canObserve=official && completion && DyyinREQObjectBlock(completion,3); }
        @catch (__unused NSException *error) {}
        if (!canObserve) { ((void(*)(id,SEL,id,id))DyyinREQuietOrigRedirect)(router,cmd,params,completion); return; }
        DyyinREQRedirectCompletion nativeFinish=[completion copy];
        DyyinREQRedirectCompletion observed=[^(NSString *schema, NSDictionary *queryItems, NSError *error) {
            void *officialPrevious=DyyinREQOfficialScope; DyyinREQOfficialScope=(__bridge void *)official;
            @try { nativeFinish(schema,queryItems,error); }
            @finally { DyyinREQOfficialScope=officialPrevious; }
        } copy];
        ((void(*)(id,SEL,id,id))DyyinREQuietOrigRedirect)(router,cmd,params,observed); return;
    }
    DyyinREQTag(params,ticket);
    if (!DyyinREQRouteValid(ticket)) { DyyinRecordHook(@"红包静默 / 过期重定向已拦截",YES); return; }
    if (!completion || !DyyinREQObjectBlock(completion,3)) {
        if (ticket.manual) {

            ((void(*)(id,SEL,id,id))DyyinREQuietOrigRedirect)(router,cmd,params,completion); return;
        }
        if (ticket.nativeStarted) {

        }
        DyyinRecordHook(@"红包静默 / 重定向回调ABI",NO); [ticket.session cancel]; return;
    }
    DyyinRecordHook(@"红包静默 / 重定向票据捕获",YES);
    DyyinREQRedirectCompletion nativeFinish=[completion copy];
    __block BOOL nativeDelivered=NO;
    DyyinREQRedirectCompletion scoped=[^(NSString *schema, NSDictionary *queryItems, NSError *error) {
        dispatch_block_t deliver=^{
            if (!DyyinREQRouteValid(ticket)) {

                DyyinRecordHook(@"红包静默 / 过期重定向回调已拦截",YES); return;
            }
            if (!ticket.manual && ticket.nativeStarted) {
                if (nativeDelivered) {  return; }
                nativeDelivered=YES;

                if (error || !DyyinREQNativePopupSchema(schema)) {

                    [ticket.session cancel]; return;
                }
            }
            DyyinRecordHook(@"红包静默 / 重定向回调恢复",YES);
            DyyinREQuietTicketV103 *previous=DyyinREQuietScope; DyyinREQuietScope=ticket;
            void *officialPrevious=DyyinREQOfficialScope; DyyinREQOfficialScope=(__bridge void *)official;
            @try { nativeFinish(schema,queryItems,error); }
            @catch (__unused NSException *exception) {

                DyyinRecordHook(@"红包静默 / 重定向回调执行",NO); [ticket.session cancel];
            }
            @finally { DyyinREQuietScope=previous; DyyinREQOfficialScope=officialPrevious; }
        };
        if (NSThread.isMainThread) deliver(); else dispatch_async(dispatch_get_main_queue(),deliver);
    } copy];
    ((void(*)(id,SEL,id,id))DyyinREQuietOrigRedirect)(router,cmd,params,scoped);
}
static id DyyinREQOpenRoute(id cls, SEL cmd, id config, id context, id completion) {
    DyyinREQuietTicketV103 *ticket=DyyinREQTicket(nil,config,context,nil);
    if (!ticket) return ((id(*)(id,SEL,id,id,id))DyyinREQuietOrigOpen)(cls,cmd,config,context,completion);
    DyyinREQTag(config,ticket);
    if (!DyyinREQRouteValid(ticket)) return nil;
    DyyinREQuietTicketV103 *previous=DyyinREQuietScope; if (ticket) DyyinREQuietScope=ticket;
    @try {
        id result=((id(*)(id,SEL,id,id,id))DyyinREQuietOrigOpen)(cls,cmd,config,context,completion);
        DyyinREQTag(result,ticket); return result;
    } @finally { DyyinREQuietScope=previous; }
}
static id DyyinREQCreateRoute(id cls, SEL cmd, id config, id context, id url, id completion) {
    DyyinREQuietTicketV103 *ticket=DyyinREQTicket(nil,config,context,url);
    if (!ticket) return ((id(*)(id,SEL,id,id,id,id))DyyinREQuietOrigCreate)(cls,cmd,config,context,url,completion);
    DyyinREQTag(config,ticket);
    if (!DyyinREQRouteValid(ticket)) return nil;
    DyyinREQuietTicketV103 *previous=DyyinREQuietScope; if (ticket) DyyinREQuietScope=ticket;
    @try {
        id result=((id(*)(id,SEL,id,id,id,id))DyyinREQuietOrigCreate)(cls,cmd,config,context,url,completion);
        DyyinREQTag(result,ticket); return result;
    } @finally { DyyinREQuietScope=previous; }
}
static void DyyinREQShowRoute(id cls, SEL cmd, id context, id config, id vc, id completion) {
    DyyinREQuietTicketV103 *ticket=DyyinREQTicket(vc,config,context,nil);
    if (!ticket) {
        if (NSThread.isMainThread && DyyinREQuietPending) DyyinRecordHook(@"红包静默 / BDX展示归属",NO);
        ((void(*)(id,SEL,id,id,id,id))DyyinREQuietOrigShow)(cls,cmd,context,config,vc,DyyinREQOfficialCompletion(vc,completion));
        DyyinREQOfficialMounted(vc,objc_getAssociatedObject(vc,&DyyinREQOfficialKey)); return;
    }
    DyyinRecordHook(@"红包静默 / BDX展示归属",YES);
    DyyinREQTag(vc,ticket);
    if (ticket.manual && DyyinREQRouteValid(ticket)) {
        DyyinREQInScope(ticket,^{ ((void(*)(id,SEL,id,id,id,id))DyyinREQuietOrigShow)(cls,cmd,context,config,vc,DyyinREQOfficialCompletion(vc,completion)); });
        DyyinREQOfficialMounted(vc,objc_getAssociatedObject(vc,&DyyinREQOfficialKey)); return;
    }
    DyyinREQuietSessionV103 *session=ticket.session;
    @try { if (!ticket.retired && [session attach:vc router:nil schema:nil context:context completion:completion]) { DyyinRecordHook(@"红包静默 / BDX静默挂载",YES); return; } }
    @catch (__unused NSException *e) {}
    DyyinRecordHook(@"红包静默 / BDX静默挂载",NO);

    [session cancel];
}
static void DyyinREQShowVCRoute(id vc, SEL cmd) {
    DyyinREQuietTicketV103 *ticket=DyyinREQTicket(vc,DyyinREModelValue(vc,@"config"),DyyinREModelValue(vc,@"context"),nil);
    if (!ticket) { ((void(*)(id,SEL))DyyinREQuietOrigShowVC)(vc,cmd); return; }
    if (!DyyinREQRouteValid(ticket)) return;
    DyyinREQuietTicketV103 *previous=DyyinREQuietScope; if (ticket) DyyinREQuietScope=ticket;
    @try { ((void(*)(id,SEL))DyyinREQuietOrigShowVC)(vc,cmd); }
    @finally { DyyinREQuietScope=previous; }
}
static void DyyinREQTransitionRoute(id router, SEL cmd, id schema, id vc, id from, id context, id completion, id *error) {
    DyyinREQuietTicketV103 *ticket=DyyinREQTicket(vc,nil,context,schema);
    if (!ticket) {
        if (NSThread.isMainThread && DyyinREQuietPending) DyyinRecordHook(@"红包静默 / Annie展示归属",NO);
        ((void(*)(id,SEL,id,id,id,id,id,id*))DyyinREQuietOrigTransition)(router,cmd,schema,vc,from,context,DyyinREQOfficialCompletion(vc,completion),error);
        DyyinREQOfficialMounted(vc,objc_getAssociatedObject(vc,&DyyinREQOfficialKey)); return;
    }
    DyyinRecordHook(@"红包静默 / Annie展示归属",YES);
    DyyinREQTag(vc,ticket);
    if (ticket.manual && DyyinREQRouteValid(ticket)) {
        DyyinREQuietTicketV103 *previous=DyyinREQuietScope; DyyinREQuietScope=ticket;
        @try { ((void(*)(id,SEL,id,id,id,id,id,id*))DyyinREQuietOrigTransition)(router,cmd,schema,vc,from,context,DyyinREQOfficialCompletion(vc,completion),error); }
        @finally { DyyinREQuietScope=previous; }
        DyyinREQOfficialMounted(vc,objc_getAssociatedObject(vc,&DyyinREQOfficialKey));
        return;
    }
    DyyinREQuietSessionV103 *session=ticket.session;
    @try { if (!ticket.retired && [session attach:vc router:router schema:schema context:context completion:completion]) { DyyinRecordHook(@"红包静默 / Annie静默挂载",YES); return; } }
    @catch (__unused NSException *e) {}
    DyyinRecordHook(@"红包静默 / Annie静默挂载",NO);

    [session cancel];
}
static void DyyinREQDismissRoute(id vc, SEL cmd, BOOL animated, id completion) {
    DyyinREQuietTicketV103 *ticket=objc_getAssociatedObject(vc,&DyyinREQuietKey);
    if (!ticket) {
        ((void(*)(id,SEL,BOOL,id))DyyinREQuietOrigDismiss)(vc,cmd,animated,completion);
        objc_setAssociatedObject(vc,&DyyinREQOfficialNotifiedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); return;
    }
    if (ticket.manual) {
        DyyinREQBusinessOpenV103 *opening=ticket.businessOpen;
        if (opening.manual==ticket) { opening.closed=YES; opening.nativeResult=nil; opening.manualController=nil; }
        DyyinREQInScope(ticket,^{ ((void(*)(id,SEL,BOOL,id))DyyinREQuietOrigDismiss)(vc,cmd,animated,completion); });
        objc_setAssociatedObject(vc,&DyyinREQOfficialNotifiedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); return;
    }
    [ticket.session cancel];
    if (completion && DyyinREQVoidBlock(completion)) ((void(^)(void))completion)();
}

static id DyyinREQAioDialog(id router, SEL cmd, id request) {
    DyyinREQuietTicketV103 *openingOwner=DyyinREQTicket(nil,request,nil,DyyinREModelValue(request,@"schema"));
    id repeatedResult=nil;
    if (!openingOwner && DyyinREQRepeatedBusinessOpen(router,request,&repeatedResult)) return repeatedResult;
    if (!openingOwner && DyyinREQConsumeBusinessOpen(router,request,&openingOwner) && !openingOwner) return nil;
    id official=DyyinREQOfficialRoute(nil,request,DyyinREQRouteSchema(nil,request,nil));
    void *previous=DyyinREQOfficialScope; DyyinREQOfficialScope=(__bridge void *)official;
    @try {
        id result=DyyinREQAioDialogRoute(router,cmd,request);
        DyyinREQBusinessOpenV103 *opening=openingOwner.businessOpen;
        if (openingOwner.manual && opening.manual==openingOwner && !opening.waiting && !opening.closed) opening.nativeResult=result;
        return result;
    } @finally { DyyinREQOfficialScope=previous; }
}
static void DyyinREQRedirect(id router, SEL cmd, id params, id completion) {
    id official=DyyinREQOfficialRoute(nil,params,DyyinREQRouteSchema(nil,params,nil));
    void *previous=DyyinREQOfficialScope; DyyinREQOfficialScope=(__bridge void *)official;
    @try { DyyinREQRedirectRoute(router,cmd,params,completion); }
    @finally { DyyinREQOfficialScope=previous; }
}
static id DyyinREQOpen(id cls, SEL cmd, id config, id context, id completion) {
    id official=DyyinREQOfficialRoute(nil,config,DyyinREQRouteSchema(nil,config,nil));
    void *previous=DyyinREQOfficialScope; DyyinREQOfficialScope=(__bridge void *)official;
    @try { id result=DyyinREQOpenRoute(cls,cmd,config,context,completion); DyyinREQOfficialBind(result,official); return result; }
    @finally { DyyinREQOfficialScope=previous; }
}
static id DyyinREQCreate(id cls, SEL cmd, id config, id context, id url, id completion) {
    id official=DyyinREQOfficialRoute(nil,config,DyyinREQRouteSchema(url,config,nil));
    void *previous=DyyinREQOfficialScope; DyyinREQOfficialScope=(__bridge void *)official;
    @try { id result=DyyinREQCreateRoute(cls,cmd,config,context,url,completion); DyyinREQOfficialBind(result,official); return result; }
    @finally { DyyinREQOfficialScope=previous; }
}
static void DyyinREQShow(id cls, SEL cmd, id context, id config, id vc, id completion) {
    id official=DyyinREQOfficialRoute(vc,config,DyyinREQRouteSchema(nil,config,vc));
    void *previous=DyyinREQOfficialScope; DyyinREQOfficialScope=(__bridge void *)official;
    @try { DyyinREQShowRoute(cls,cmd,context,config,vc,completion); }
    @finally { DyyinREQOfficialScope=previous; }
}
static void DyyinREQShowVC(id vc, SEL cmd) { DyyinREQShowVCRoute(vc,cmd); }
static void DyyinREQTransition(id router, SEL cmd, id schema, id vc, id from, id context, id completion, id *error) {
    id official=DyyinREQOfficialRoute(vc,nil,DyyinREQRouteSchema(schema,nil,vc));
    void *previous=DyyinREQOfficialScope; DyyinREQOfficialScope=(__bridge void *)official;
    @try { DyyinREQTransitionRoute(router,cmd,schema,vc,from,context,completion,error); }
    @finally { DyyinREQOfficialScope=previous; }
}
static void DyyinREQDismiss(id vc, SEL cmd, BOOL animated, id completion) { DyyinREQDismissRoute(vc,cmd,animated,completion); }
static void DyyinREQInstall(Class cls, NSString *method, const char *result, const char *args, IMP replacement, IMP *original) {
    if (*original) return;
    SEL sel=NSSelectorFromString(method);
    BOOL ok=DyyinREQSignature(cls,sel,result,args) && DyyinHook(cls,sel,replacement,original);
    DyyinRecordHook([@"红包静默 / " stringByAppendingString:method],ok);
}
void DyyinREInstallQuietHooks(void) {
    if (!NSThread.isMainThread) return;
    Class popup=NSClassFromString(@"BDXPopupViewController"), meta=object_getClass(popup);
    DyyinREQInstall(meta,@"openWithConfiguration:context:completion:","@","@@@",(IMP)DyyinREQOpen,&DyyinREQuietOrigOpen);
    DyyinREQInstall(meta,@"createWithConfiguration:context:url:completion:","@","@@@@",(IMP)DyyinREQCreate,&DyyinREQuietOrigCreate);
    DyyinREQInstall(meta,@"showContainerWithContext:config:vc:completion:","v","@@@@",(IMP)DyyinREQShow,&DyyinREQuietOrigShow);
    DyyinREQInstall(popup,@"showContainerVc","v","",(IMP)DyyinREQShowVC,&DyyinREQuietOrigShowVC);
    DyyinREQInstall(popup,@"dismissWithAnimated:completion:","v","B@",(IMP)DyyinREQDismiss,&DyyinREQuietOrigDismiss);
    DyyinREQInstall(NSClassFromString(@"AnnieLiveBizRouter"),@"makeTransitionForSchema:controller:fromVC:context:completion:error:",
                    "v","@@@@@^",(IMP)DyyinREQTransition,&DyyinREQuietOrigTransition);
    DyyinREQInstall(NSClassFromString(@"IESLiveAioLinkRouterImpl"),@"openHybridDialog:","@","@",(IMP)DyyinREQAioDialog,&DyyinREQuietOrigAioDialog);
    DyyinREQInstall(NSClassFromString(@"IESLiveSchemeRedirectManager"),@"resolveRedirectSchemeWith:completion:","v","@@",(IMP)DyyinREQRedirect,&DyyinREQuietOrigRedirect);
    DyyinREQInstall(NSClassFromString(@"IESLiveLuckyBoxServiceManager"),@"openGrabLuckyBoxView","v","",(IMP)DyyinREQManagerOpen,&DyyinREQuietOrigManagerOpen);
    DyyinREQuietReady=DyyinREQuietOrigOpen && DyyinREQuietOrigCreate && DyyinREQuietOrigShow &&
        DyyinREQuietOrigShowVC && DyyinREQuietOrigDismiss && DyyinREQuietOrigTransition;
    DyyinREQuietAioReady=DyyinREQuietOrigAioDialog && DyyinREQuietOrigRedirect;
}
BOOL DyyinREQuietModernRouteReady(void) {
    return NSThread.isMainThread && DyyinREQuietReady && DyyinREQuietAioReady && DyyinREQuietOrigManagerOpen;
}
