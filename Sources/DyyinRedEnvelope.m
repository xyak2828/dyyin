// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveTaskTiming.h"
#import "DyyinRedEnvelope.h"
#import "DyyinRedEnvelopePolicy.h"
#import "DyyinCore.h"
#import "DyyinLiveFloatingButton.h"
#import "DyyinRedEnvelopeModel.h"
#import "DyyinRedEnvelopeUIModel.h"
#import "DyyinRedEnvelopeQuiet.h"
#import "DyyinRedEnvelopeWeb.h"
#import "DyyinLiveOverlays.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "DyyinLiveTools.h"
#import "DyyinLiveIdentity.h"
#import "DyyinLiveRoomContext.h"
#import <QuartzCore/QuartzCore.h>
#import <stdatomic.h>

static atomic_bool DyyinREStopped;
static __weak id DyyinREOpeningFragment;
static char DyyinREListKey, DyyinREFetchKey, DyyinREStoreSessionKey;
static __thread void *DyyinREFetchStore, *DyyinREBackendManager;
static char DyyinREManagerSessionKey, DyyinREManagerListKey;
typedef void (^DyyinREBackendFinish)(BOOL success, id response, id bizResponse, long long now, double nativeTimeInterval);
static void DyyinREDispose(id disposable) {
    SEL sel=NSSelectorFromString(@"dispose");
    if (disposable && [disposable respondsToSelector:sel]) ((void (*)(id,SEL))objc_msgSend)(disposable,sel);
}
static char DyyinREAccountKey, DyyinRERetiredKey, DyyinRETicketKey, DyyinREMountKey, DyyinRERoomKey, DyyinREHostInactiveKey;
static void DyyinREMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block(); else dispatch_async(dispatch_get_main_queue(), block);
}
static const char *DyyinREType(const char *s) {
    while (s && *s && strchr("rnNoORV",*s)) s++;
    return s ?: "";
}
static BOOL DyyinRESignature(Class cls, SEL sel, const char *result, const char *args) {
    Method m = cls ? class_getInstanceMethod(cls,sel) : NULL;
    if (!m || method_getNumberOfArguments(m) != strlen(args)+2) return NO;
    char b[64] = {0}; method_getReturnType(m,b,sizeof(b));
    char actual = *DyyinREType(b);
    if (!actual || !strchr(result,actual)) return NO;
    for (unsigned i=0; i<strlen(args); i++) {
        method_getArgumentType(m,i+2,b,sizeof(b)); actual=*DyyinREType(b);
        if (args[i]=='B' ? !(actual=='B'||actual=='c') :
            args[i]=='q' ? !(actual=='q'||actual=='Q') : actual!=args[i]) return NO;
    }
    return YES;
}
static BOOL DyyinRECan(id obj, NSString *name, const char *result, const char *args) {
    if (!obj) return NO;
    @try {
        NSMethodSignature *sig=[obj methodSignatureForSelector:NSSelectorFromString(name)];
        if (!sig || sig.numberOfArguments!=strlen(args)+2 || !strchr(result,*DyyinREType(sig.methodReturnType))) return NO;
        for (NSUInteger i=0;i<strlen(args);i++) {
            char actual=*DyyinREType([sig getArgumentTypeAtIndex:i+2]);
            if (args[i]=='B' ? actual!='B' && actual!='c' : args[i]=='q' ? actual!='q' && actual!='Q' : actual!=args[i]) return NO;
        }
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
static NSString *DyyinREString(id obj) {
    if ([obj isKindOfClass:NSString.class]) return obj;
    if ([obj isKindOfClass:NSNumber.class]) return [obj stringValue];
    return @"";
}
static NSString *DyyinREID(id obj) {
    NSString *s=DyyinREString(obj);
    return DyyinREValidID(s.UTF8String) ? s : nil;
}
static NSString *DyyinREText(id obj) {
    if ([obj isKindOfClass:NSAttributedString.class]) obj=[obj string];
    return [[DyyinREString(obj) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
static BOOL DyyinREBoolValue(id obj, NSString *key, BOOL *known) {
    NSNumber *value=DyyinREModelFlag(obj,key);
    if (known) *known=value!=nil;
    return value.boolValue;
}
static BOOL DyyinREAutomatic(void) { return DyyinBool(@"redEnvelope.enabled"); }
static void DyyinREHaptic(void) {
    if (DyyinBool(@"redEnvelope.haptics")) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
}
static BOOL DyyinREAnonymous(void) {

    if (DyyinLiveToolsStealthActive()) return YES;
    Class cls=NSClassFromString(@"AWEUserService");
    if (!DyyinRECan(cls,@"sharedService","@","")) return YES;
    @try {
        id svc=((id(*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"sharedService"));
        BOOL known=NO, loggedIn=DyyinREBoolValue(svc,@"isLogin",&known);
        return !known || !loggedIn || !DyyinREID(DyyinCurrentAccountID());
    } @catch (__unused NSException *e) { return YES; }
}
static NSString *DyyinRERoomID(id obj) {
    return DyyinLiveContextRoomID(obj);
}
static NSString *DyyinREFragmentRoom(id fragment) {
    id room=DyyinREModelValue(fragment,@"room");
    return DyyinRERoomID(room) ?: DyyinRERoomID(DyyinREModelValue(room,@"roomModel")) ?:
        DyyinRERoomID(DyyinREModelValue(DyyinREModelValue(fragment,@"store"),@"roomModel"));
}
static NSString *DyyinREHostRoom(id host) {
    return DyyinLiveContextRoomID(host);
}
static NSString *DyyinREBoxID(id model) { return DyyinREModelID(model); }
static double DyyinRESeconds(id model) {
    id value=DyyinREModelValue(DyyinREModelValue(model,@"info"),@"remainTime");
    double seconds=[value isKindOfClass:NSNumber.class] ? [value doubleValue] : NAN;
    return isfinite(seconds) && seconds>=0 && seconds<=86400 ? seconds : NAN;
}
static NSString *DyyinREReasonText(DyyinREReason reason) {
    switch (reason) {
        case DyyinREReasonNone: return @"免费且无需条件";
        case DyyinREReasonProof: return @"等待确认红包领取条件";
        case DyyinREReasonFans: return @"粉丝团红包，已跳过";
        case DyyinREReasonFollow: return @"需要关注，已跳过";
        case DyyinREReasonPaid: return DyyinBool(@"redEnvelope.allowOneDiamond") ? @"未核实单次 1 钻或另有条件，已跳过" : @"未开启 1 钻参与，已跳过";
        case DyyinREReasonTask: return @"需要完成任务，已跳过";
        case DyyinREReasonUnknown: return @"条件无法确认，已跳过";
        case DyyinREReasonNonOrdinary: return @"非普通红包，已跳过";
        case DyyinREReasonExpired: return @"红包已结束";
        case DyyinREReasonAnonymous: return @"游客身份，自动参与已暂停";
        case DyyinREReasonIdentity: return @"身份切换或验证未完成，已暂停";
        case DyyinREReasonDisabled: return @"自动参与已关闭";
        case DyyinREReasonBackground: return @"进入后台，已取消";
        case DyyinREReasonContext: return @"正在连接当前房间的红包信息";
        case DyyinREReasonLimit: return @"记录容量已满，停止新尝试";
        case DyyinREReasonPanel: return @"红包页面暂未就绪，本次未能自动参与";
        case DyyinREReasonButton: return @"未能确认当前红包的领取按钮，已跳过";
        case DyyinREReasonPageError: return @"官方红包暂时加载失败，本次已停止";
        case DyyinREReasonStopped: return @"本房自动抢已暂停，可在助手内恢复";
        case DyyinREReasonManual: return @"正在查看官方红包，当前页面继续自动处理";
    }
    return @"已暂停";
}
static BOOL DyyinREVisible(UIView *view, UIView *root) {
    if (![view isKindOfClass:UIView.class] || !view.window || ![view isDescendantOfView:root] || CGRectIsEmpty(view.bounds)) return NO;
    for (UIView *v=view; v; v=v.superview) if (v.hidden || v.alpha<0.05) return NO;
    CGRect r=[view convertRect:view.bounds toView:root];
    CGRect visible=CGRectIntersection(r,root.bounds);
    if (CGRectIsNull(visible) || visible.size.width<4 || visible.size.height<4) return NO;
    for (UIView *v=view.superview; v && v!=root; v=v.superview) {
        if (v.clipsToBounds) {
            CGRect frame=[view convertRect:view.bounds toView:v]; CGRect intersection=CGRectIntersection(frame,v.bounds);
            if (CGRectIsNull(intersection) || intersection.size.width<frame.size.width*.85 || intersection.size.height<frame.size.height*.85) return NO;
        }
    }
    return YES;
}
static NSString *DyyinREViewText(UIView *view) {
    if ([view isKindOfClass:UIButton.class]) return [(UIButton *)view currentTitle] ?: [(UIButton *)view currentAttributedTitle].string ?: view.accessibilityLabel;
    if ([view isKindOfClass:UILabel.class]) return [(UILabel *)view text];
    return view.accessibilityLabel;
}
static NSArray<UIViewController *> *DyyinREControllers(UIWindow *window) {
    if (!window.rootViewController) return @[];
    NSMutableArray *pending=[NSMutableArray arrayWithObject:window.rootViewController], *result=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    while (pending.count && result.count<128) {
        UIViewController *vc=pending.lastObject; [pending removeLastObject];
        if ([seen containsObject:vc]) continue; [seen addObject:vc]; [result addObject:vc];
        [pending addObjectsFromArray:vc.childViewControllers];
        if (vc.presentedViewController) [pending addObject:vc.presentedViewController];
    }
    return pending.count ? @[] : result;
}

static NSArray<UIViewController *> *DyyinRESceneControllers(UIViewController *host) {
    UIWindow *hostWindow=host.viewIfLoaded.window;
    if (!hostWindow) return @[];
    NSArray *windows=hostWindow.windowScene.windows ?: @[hostWindow];
    if (windows.count>24) return @[];
    NSMutableArray *result=[NSMutableArray new];
    for (UIWindow *window in windows) {
        if (window.hidden || window.alpha<.05) continue;
        for (UIViewController *vc in DyyinREControllers(window))
            if (vc.viewIfLoaded.window==window && DyyinREVisible(vc.view,window) && ![result containsObject:vc]) [result addObject:vc];
    }
    return result;
}
static BOOL DyyinREModernPopupVisible(UIViewController *host, UIViewController *owned) {
    Class popup=NSClassFromString(@"BDXPopupViewController"); if (!popup) return NO;
    for (UIViewController *vc in DyyinRESceneControllers(host)) if (vc!=owned && [vc isKindOfClass:popup]) return YES;
    return NO;
}

static UIViewController *DyyinREContainerController(id container) {
    if ([container isKindOfClass:UIViewController.class]) return container;
    for (NSString *key in @[@"viewControllerOfContainer",@"bdxBase"]) {
        id controller=DyyinREModelValue(container,key);
        if ([controller isKindOfClass:UIViewController.class]) return controller;
    }
    return nil;
}
static UIView *DyyinREContainerView(id container) {
    id kit=DyyinREModelValue(container,@"kitView");
    if ([kit isKindOfClass:UIView.class]) return kit;
    for (NSString *key in @[@"rawView",@"view"]) {
        id view=DyyinREModelValue(kit,key);
        if ([view isKindOfClass:UIView.class]) return view;
    }
    if ([container isKindOfClass:UIView.class]) return container;
    UIViewController *controller=DyyinREContainerController(container);
    if (controller) return controller.viewIfLoaded;
    id view=DyyinREModelValue(container,@"view");
    return [view isKindOfClass:UIView.class] ? view : nil;
}
static BOOL DyyinREHostHasPanel(UIViewController *host) {

    for (UIViewController *vc=host;vc;vc=vc.parentViewController) if (vc.presentedViewController) return YES;
    return NO;
}
static BOOL DyyinREHostVisible(UIViewController *host) {
    UIView *view=host.viewIfLoaded;
    if (!view.window || CGRectIsEmpty(view.bounds) || host.isBeingDismissed || host.isMovingFromParentViewController) return NO;
    for (UIView *v=view;v;v=v.superview) if (v.hidden || v.alpha<.05) return NO;
    CGRect frame=[view convertRect:view.bounds toView:view.window];
    CGRect visible=CGRectIntersection(frame,view.window.bounds);
    return !CGRectIsNull(visible) && visible.size.width>=MIN(view.bounds.size.width,view.window.bounds.size.width)*.85 &&
        visible.size.height>=MIN(view.bounds.size.height,view.window.bounds.size.height)*.65;
}

@protocol DyyinRETouchInitializingV103 <NSObject>
- (instancetype)initWithName:(NSString *)name targetTag:(long long)tag;
- (instancetype)initWithName:(NSString *)name targetTag:(long long)tag clientPoint:(CGPoint)client pagePoint:(CGPoint)page viewPoint:(CGPoint)view;
@end
@interface DyyinRETargetV103 : NSObject
@property(nonatomic,strong) UIControl *control;
@property(nonatomic,strong) id lynxUI, eventTarget;
@property(nonatomic) CGPoint pointInView;
@property(nonatomic,copy) NSArray *cardNodes;
@property(nonatomic,strong) UIView *view;
@property(nonatomic,copy) NSString *eventName;
@property(nonatomic) UIControlEvents event;
@end
@implementation DyyinRETargetV103
@end
static NSString *DyyinRELynxEvent(id ui) {
    id set=DyyinREModelValue(ui,@"eventSet");
    if (![set isKindOfClass:NSDictionary.class]) return nil;
    for (NSString *name in @[@"tap",@"click"]) if (set[name]) return name;
    return nil;
}
static BOOL DyyinRELynxEnabled(id ui) {
    id props=DyyinREModelValue(ui,@"lynxProps");
    if (props && ![props isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in @[@"disabled",@"aria-disabled",@"ariaDisabled"]) {
        id value=props[key];
        if (value && value!=NSNull.null && ![value isEqual:@NO] &&
            ![value isEqual:@"false"] && ![value isEqual:@"0"]) return NO;
    }
    return ![DyyinREString(DyyinREModelValue(ui,@"lynxAccessibilityStatus")) isEqual:@"disabled"];
}
@interface DyyinREScanV103 : NSObject
@property(nonatomic) DyyinREProof proof;
@property(nonatomic) BOOL complete, failed;
@property(nonatomic) BOOL visiblePrice, rushLabel, incompatibleLabel, ticketSatisfied, explicitlyFree;
@property(nonatomic) NSUInteger labelCount, rawTargets, hitMisses;
@property(nonatomic,strong) NSMutableArray<DyyinRETargetV103 *> *targets;
@property(nonatomic,copy) NSString *conditionText;
@end
@implementation DyyinREScanV103
@end
static void DyyinREScanText(DyyinREScanV103 *scan, NSString *text) {
    if (!scan || !text.length) return;
    if (DyyinREReadPageState(text)==DyyinREPageError) scan.failed=YES;
    if (DyyinREOnePrice(text.UTF8String)) text=@"需1钻";

    if ([text containsString:@"；"]) {
        BOOL pricesOnly=YES;
        for (NSString *part in [text componentsSeparatedByString:@"；"]) if (!DyyinREOnePrice(part.UTF8String)) { pricesOnly=NO; break; }
        if (pricesOnly) text=@"需1钻";
    }
    const char *utf8=text.UTF8String;
    BOOL condition=DyyinRELooksLikeCondition(utf8);
    scan.proof=DyyinREMergeProof(scan.proof,DyyinREReadText(utf8,condition));
    if (condition && ![scan.conditionText containsString:text] && scan.conditionText.length+text.length<512)
        scan.conditionText=scan.conditionText.length ? [scan.conditionText stringByAppendingFormat:@"；%@",text] : text;
}
static void DyyinREVisibleLabel(DyyinREScanV103 *scan, NSString *text) {
    if ([@[@"人气票已送出",@"已送出人气票",@"已送出1个人气票",@"已送出1张人气票",@"已送出一张人气票",@"已送1张人气票",@"人气票已达成",@"人气票任务已完成"] containsObject:text]) {
        scan.ticketSatisfied=YES; return;
    }
    if ([@[@"免费领取",@"免费无条件领取"] containsObject:text]) scan.explicitlyFree=YES;
    DyyinREScanText(scan,text);
    BOOL combined=DyyinRERushPrice(text.UTF8String);
    if (DyyinREOnePrice(text.UTF8String)) scan.visiblePrice=YES;
    if (combined || [text isEqual:@"抢"] || [text isEqual:@"抢红包"] || [text isEqual:@"立即抢"]) scan.rushLabel=YES;
    else if (DyyinREClaimLabel(text.UTF8String) || [text containsString:@"免费"]) scan.incompatibleLabel=YES;
}
static BOOL DyyinRETicketFree(DyyinREScanV103 *scan) {
    return scan.complete && !scan.failed && scan.ticketSatisfied && scan.explicitlyFree &&
        scan.targets.count==1 && !scan.rushLabel && !scan.visiblePrice && !scan.proof.veto && !scan.proof.oneDiamond;
}
static DyyinREProof DyyinRELiveProof(DyyinREScanV103 *scan) {
    if (DyyinRETicketFree(scan)) return (DyyinREProof){.freeExplicit=true,.unconditionalExplicit=true,.ticketFree=true};
    BOOL unique=scan.complete && !scan.failed && scan.targets.count==1 && !scan.incompatibleLabel;
    return DyyinREAuthorizePrice(scan.proof,DyyinBool(@"redEnvelope.allowOneDiamond"),scan.visiblePrice,unique && scan.rushLabel);
}
static DyyinREProof DyyinRECurrentProof(DyyinREProof model, DyyinREScanV103 *scan) {
    BOOL allow=DyyinBool(@"redEnvelope.allowOneDiamond");
    DyyinREProof visible=DyyinRELiveProof(scan);

    if (allow && visible.oneDiamond && !visible.priceConfirmed && !scan.incompatibleLabel)
        visible=DyyinREInspectPrice(visible,YES);
    return DyyinREResolvePanelProof(DyyinREInspectPrice(model,allow),visible);
}
static void DyyinREFinalizeScan(DyyinREScanV103 *scan) {
    if (scan.complete && !scan.failed && scan.targets.count==1 && !scan.conditionText.length && !scan.proof.veto && !scan.proof.requiresPrice) {
        DyyinREProof proof=scan.proof; proof.freeExplicit=true; proof.unconditionalExplicit=true; scan.proof=proof;
    }
}
static NSArray *DyyinRELynxNodes(id root);
static void DyyinREResolveLynxTargets(DyyinREScanV103 *scan, UIView *panel, NSArray *nodes);
static DyyinREScanV103 *DyyinREScanPanel(UIView *panel) {
    DyyinREScanV103 *scan=[DyyinREScanV103 new]; scan.targets=[NSMutableArray new];
    if (![panel isKindOfClass:UIView.class] || !panel.window) return scan;
    scan.complete=YES;
    NSMutableArray *views=[NSMutableArray arrayWithObject:panel], *lynxes=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    Class lynxClass=NSClassFromString(@"LynxView"); NSUInteger count=0;
    while (views.count && count++<650) {
        UIView *view=views.lastObject; [views removeLastObject];
        if (!DyyinREVisible(view,panel)) continue;
        if (lynxClass && [view isKindOfClass:lynxClass]) { [lynxes addObject:view]; continue; }
        [views addObjectsFromArray:view.subviews];
        NSString *text=DyyinREText(DyyinREViewText(view));
        DyyinREVisibleLabel(scan,text);
        if (!DyyinREClaimLabel(text.UTF8String)) continue;
        DyyinREProof actionProof=scan.proof; actionProof.freeExplicit=true; scan.proof=actionProof;
        for (UIView *p=view; p; p=p.superview) {
            if ([p isKindOfClass:UIControl.class]) {
                UIControl *c=(UIControl *)p; UIControlEvents events=c.allControlEvents;
                UIControlEvents event=(events&UIControlEventTouchUpInside) ? UIControlEventTouchUpInside :
                    (events&UIControlEventPrimaryActionTriggered) ? UIControlEventPrimaryActionTriggered : 0;
                if (event && ![seen containsObject:c]) {
                    [seen addObject:c]; DyyinRETargetV103 *t=[DyyinRETargetV103 new]; t.control=c; t.view=c; t.event=event; [scan.targets addObject:t];
                }
                break;
            }
            if (p==panel) break;
        }
    }
    if (views.count) scan.complete=NO;
    NSMutableArray *allNodes=[NSMutableArray new];
    for (UIView *lynx in lynxes) {
        id owner=DyyinREModelValue(DyyinREModelValue(lynx,@"templateRender"),@"uiOwner");
        id root=DyyinREModelValue(owner,@"rootUI") ?: DyyinREModelValue(DyyinREModelValue(DyyinREModelValue(lynx,@"rendererContext"),@"uiContext"),@"rootUI");
        NSArray *nodes=DyyinRELynxNodes(root);
        if (!nodes || allNodes.count+nodes.count>1200) { scan.complete=NO; continue; }
        [allNodes addObjectsFromArray:nodes];
        NSMutableArray *pending=[NSMutableArray arrayWithObject:root];
        NSHashTable *visited=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality]; count=0;
        while (pending.count && count++<1000) {
            id ui=pending.lastObject; [pending removeLastObject];
            if ([visited containsObject:ui]) { scan.complete=NO; continue; } [visited addObject:ui];
            id children=DyyinREModelValue(ui,@"children");
            if ([children isKindOfClass:NSArray.class]) [pending addObjectsFromArray:children];
            UIView *view=DyyinREModelValue(ui,@"view"); if (!DyyinREVisible(view,panel)) continue;
            NSString *text=DyyinRELynxText(ui);
            DyyinREVisibleLabel(scan,text);
            if (!DyyinREClaimLabel(text.UTF8String)) continue;
            DyyinREProof actionProof=scan.proof; actionProof.freeExplicit=true; scan.proof=actionProof;
            id candidate=ui;
            for (NSUInteger depth=0; candidate && depth<6; depth++,candidate=DyyinREModelValue(candidate,@"parent")) {
                NSString *event=DyyinRELynxEvent(candidate);
                if (event.length) {
                    UIView *v=DyyinREModelValue(candidate,@"view");
                    if (DyyinREVisible(v,panel) && ![seen containsObject:candidate] && ![seen containsObject:v]) {
                        [seen addObject:candidate]; [seen addObject:v]; DyyinRETargetV103 *t=[DyyinRETargetV103 new];
                        t.lynxUI=candidate; t.view=v; t.eventName=event; [scan.targets addObject:t];
                    }
                    break;
                }
                if (candidate==root) break;
            }
        }
        if (pending.count) scan.complete=NO;
    }
    if (lynxes.count) DyyinREResolveLynxTargets(scan,panel,allNodes);
    DyyinREFinalizeScan(scan); return scan;
}

static id DyyinRELynxHit(id listener, UIView *view, CGPoint local, UIView *panel) {
    if (!DyyinREVisible(view,panel) || !isfinite(local.x) || !isfinite(local.y)) return nil;
    id context=DyyinREModelValue(listener,@"context"), handler=DyyinREModelValue(context,@"eventHandler");
    UIView *root=DyyinREModelValue(handler,@"rootView");
    if (![root isKindOfClass:UIView.class] || !DyyinREVisible(root,panel) || ![view isDescendantOfView:root] ||
        !DyyinRECan(handler,@"hitTestInner:withEvent:","@","{@")) return nil;
    CGPoint point=[view convertPoint:local toView:root];
    if (!CGRectContainsPoint(root.bounds,point)) return nil;
    @try { return ((id(*)(id,SEL,CGPoint,id))objc_msgSend)(handler,NSSelectorFromString(@"hitTestInner:withEvent:"),point,nil); }
    @catch (__unused NSException *e) { return nil; }
}
static BOOL DyyinRELynxStillTargets(DyyinRETargetV103 *target, UIView *panel) {
    id hit=DyyinRELynxHit(target.lynxUI,target.view,target.pointInView,panel);
    return hit && hit==target.eventTarget && DyyinRELynxClaimReceiver(hit,target.eventName,@[target.lynxUI],target.cardNodes)==target.lynxUI;
}
static void DyyinREResolveLynxTargets(DyyinREScanV103 *scan, UIView *panel, NSArray *nodes) {
    NSArray<DyyinRETargetV103 *> *raw=[scan.targets copy]; scan.rawTargets=raw.count;
    if (raw.count>64) { [scan.targets removeAllObjects]; scan.complete=NO; return; }
    NSMutableArray *listeners=[NSMutableArray new];
    for (DyyinRETargetV103 *candidate in raw) if (candidate.lynxUI) [listeners addObject:candidate.lynxUI];
    NSMutableArray<DyyinRETargetV103 *> *resolved=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (DyyinRETargetV103 *candidate in raw) {
        if (candidate.control) { [resolved addObject:candidate]; continue; }
        CGPoint local=CGPointMake(CGRectGetMidX(candidate.view.bounds),CGRectGetMidY(candidate.view.bounds));
        id hit=DyyinRELynxHit(candidate.lynxUI,candidate.view,local,panel);
        id receiver=DyyinRELynxClaimReceiver(hit,candidate.eventName,listeners,nodes);
        if (!receiver || !DyyinRELynxEnabled(hit) || !DyyinRELynxEnabled(receiver)) { scan.hitMisses++; continue; }
        if ([seen containsObject:receiver]) continue;
        UIView *view=DyyinREModelValue(receiver,@"view");
        if (!DyyinREVisible(view,panel)) { scan.hitMisses++; continue; }
        DyyinRETargetV103 *target=[DyyinRETargetV103 new]; target.lynxUI=receiver; target.eventTarget=hit;
        target.eventName=candidate.eventName; target.view=view; target.cardNodes=nodes;
        target.pointInView=[candidate.view convertPoint:local toView:view];
        if (!CGRectContainsPoint(view.bounds,target.pointInView) || !DyyinRELynxStillTargets(target,panel)) { scan.hitMisses++; continue; }
        [seen addObject:receiver]; [resolved addObject:target];
    }
    scan.targets=resolved;
}
static BOOL DyyinREActivate(DyyinRETargetV103 *target, UIView *panel, DyyinREQuietSessionV103 *quiet, BOOL(^commit)(void)) {
    if (!DyyinREVisible(target.view,panel)) return NO;
    CGPoint local=target.control ? CGPointMake(CGRectGetMidX(target.view.bounds),CGRectGetMidY(target.view.bounds)) : target.pointInView;
    CGPoint point=[target.view convertPoint:local toView:target.view.window];
    if (quiet) {

        if (![quiet ownsView:panel] || ![quiet ownsView:target.view]) return NO;
    } else {
        UIView *hit=[target.view.window hitTest:point withEvent:nil];
        if (hit!=target.view && ![hit isDescendantOfView:target.view]) return NO;
    }
    if (target.control) {
        if (!target.control.enabled || !target.control.userInteractionEnabled || !(target.control.allControlEvents&target.event)) return NO;
        if (!commit()) return NO;
        [target.control sendActionsForControlEvents:target.event]; return YES;
    }
    id ui=target.lynxUI, eventTarget=target.eventTarget, context=DyyinREModelValue(ui,@"context");
    id emitter=DyyinREModelValue(context,@"eventEmitter") ?: DyyinREModelValue(DyyinREModelValue(context,@"eventHandler"),@"eventEmitter");
    Class cls=NSClassFromString(@"LynxTouchEvent");
    if (!eventTarget || !DyyinRELynxStillTargets(target,panel) || !DyyinRELynxEnabled(ui) ||
        !DyyinRELynxEnabled(eventTarget) || ![DyyinRELynxEvent(ui) isEqual:target.eventName] ||
        !DyyinRESignature(cls,NSSelectorFromString(@"initWithName:targetTag:"),"@","@q") ||
        !DyyinRECan(eventTarget,@"signature","qQ","") || !DyyinRECan(emitter,@"dispatchTouchEvent:","Bc","@")) return NO;
    long long tag=((long long(*)(id,SEL))objc_msgSend)(eventTarget,NSSelectorFromString(@"signature"));
    id event=nil;
    SEL withPoints=NSSelectorFromString(@"initWithName:targetTag:clientPoint:pagePoint:viewPoint:");
    if (DyyinRESignature(cls,withPoints,"@","@q{{{")) {
        UIView *root=DyyinREModelValue(DyyinREModelValue(context,@"eventHandler"),@"rootView");
        if (![root isKindOfClass:UIView.class]) root=panel;
        CGPoint page=[target.view convertPoint:local toView:root];
        UIView *hitView=DyyinREModelValue(eventTarget,@"view");
        if (![hitView isKindOfClass:UIView.class] || !DyyinREVisible(hitView,panel)) return NO;
        CGPoint touch=[target.view convertPoint:local toView:hitView];
        event=[(id<DyyinRETouchInitializingV103>)[cls alloc] initWithName:target.eventName targetTag:tag clientPoint:point pagePoint:page viewPoint:touch];
    } else event=[(id<DyyinRETouchInitializingV103>)[cls alloc] initWithName:target.eventName targetTag:tag];

    if (!event || !DyyinWrite(event,@"eventTarget",eventTarget) || !DyyinWrite(event,@"timestamp",@(NSDate.date.timeIntervalSince1970))) return NO;
    if (!DyyinRELynxStillTargets(target,panel) || !commit()) return NO;
    ((BOOL(*)(id,SEL,id))objc_msgSend)(emitter,NSSelectorFromString(@"dispatchTouchEvent:"),event);
    return YES;
}

static NSArray *DyyinRELynxNodes(id root) {
    if (!root) return nil;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:root], *nodes=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    while (pending.count && nodes.count<1200) {
        id ui=pending.lastObject; [pending removeLastObject];
        if ([seen containsObject:ui]) return nil;
        [seen addObject:ui]; [nodes addObject:ui];
        id children=DyyinREModelValue(ui,@"children");
        if ([children isKindOfClass:NSArray.class]) {
            if ([children count]>1200) return nil;
            [pending addObjectsFromArray:children];
        }
    }
    return pending.count ? nil : nodes;
}
static NSArray<UIView *> *DyyinRELynxViews(UIView *panel) {
    if (!panel.window) return nil;
    Class cls=NSClassFromString(@"LynxView");
    NSMutableArray *pending=[NSMutableArray arrayWithObject:panel], *found=[NSMutableArray new]; NSUInteger count=0;
    while (pending.count && count++<650) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if (view.hidden || view.alpha<.05) continue;
        if (cls && [view isKindOfClass:cls]) { if (DyyinREVisible(view,panel)) [found addObject:view]; continue; }
        [pending addObjectsFromArray:view.subviews];
    }
    return pending.count ? nil : found;
}
static id DyyinRELynxRoot(UIView *view) {
    id owner=DyyinREModelValue(DyyinREModelValue(view,@"templateRender"),@"uiOwner");
    return DyyinREModelValue(owner,@"rootUI") ?: DyyinREModelValue(DyyinREModelValue(DyyinREModelValue(view,@"rendererContext"),@"uiContext"),@"rootUI");
}
static NSSet *DyyinRELynxNodeIDs(NSArray *nodes, NSString *room) {
    if (!nodes) return nil;
    NSMutableSet *all=[NSMutableSet new];
    for (id ui in nodes) {
        NSArray *payload=@[DyyinREModelValue(ui,@"dataset") ?: @{},DyyinREModelValue(ui,@"lynxProps") ?: @{}];
        NSSet *ids=DyyinRENodeBoxIDs(payload,room); if (!ids) return nil;
        [all unionSet:ids];
    }
    return all;
}
static NSString *DyyinRELynxNodeText(id ui) { return DyyinRELynxText(ui); }
static UIView *DyyinRELynxVisibleView(id ui, UIView *panel) {

    for (NSUInteger depth=0; ui && depth<12; depth++,ui=DyyinREModelValue(ui,@"parent")) {
        id view=DyyinREModelValue(ui,@"view");
        if ([view isKindOfClass:UIView.class]) return DyyinREVisible(view,panel) ? view : nil;
    }
    return nil;
}
static id DyyinRELynxPageData(UIView *lynx) {
    id data=DyyinREModelValue(lynx,@"getCurrentData");
    if ([data isKindOfClass:NSDictionary.class] && [data count]) return data;
    return DyyinREModelValue(DyyinREModelValue(lynx,@"getTemplateData"),@"dictionary");
}
@interface DyyinREModernPageV103 : NSObject
@property(nonatomic,strong) DyyinREScanV103 *scan;
@property(nonatomic,strong) id card, swiper;
@property(nonatomic,strong) DyyinREWebPageV103 *webPage;
@property(nonatomic) NSInteger index;
@property(nonatomic,copy) NSString *issue;
@property(nonatomic) NSUInteger nodeCount, cardCount, invalidCards, unmatchedCards;
@property(nonatomic) DyyinREPageState state;
@property(nonatomic) BOOL identified, visible, waitsForClaim;
@property(nonatomic) double countdown;
@end
@implementation DyyinREModernPageV103
@end
static DyyinREScanV103 *DyyinREScanCard(NSArray *nodes, UIView *panel, DyyinREModernPageV103 *page, BOOL resolveHits) {
    DyyinREScanV103 *scan=[DyyinREScanV103 new]; scan.targets=[NSMutableArray new]; scan.complete=nodes!=nil;
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSHashTable *scope=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id ui in nodes) [scope addObject:ui];
    NSMutableArray *texts=[NSMutableArray new];

    NSMutableArray *rendered=[NSMutableArray new];
    for (id ui in nodes) {
        if (!DyyinRELynxVisibleView(ui,panel)) continue;
        NSString *label=DyyinRELynxNodeText(ui);
        if (label.length) [rendered addObject:label];
    }
    NSString *joined=[rendered componentsJoinedByString:@""];
    BOOL splitTicket=[joined containsString:@"送人气票可抢红包"] || [joined containsString:@"可抢红包送人气票"];
    for (id ui in nodes) {
        UIView *view=DyyinRELynxVisibleView(ui,panel); if (!view) continue;
        NSString *text=DyyinRELynxNodeText(ui);
        if (text.length) [texts addObject:text];
        if (splitTicket && ([text isEqual:@"送人气票"] || [text isEqual:@"可抢红包"])) text=@"送人气票可抢红包";
        DyyinREVisibleLabel(scan,text);
        DyyinREScanText(scan,DyyinREModelConditionText(DyyinREModelValue(ui,@"lynxProps")));
        DyyinREScanText(scan,DyyinREModelConditionText(DyyinREModelValue(ui,@"dataset")));
        if (!DyyinREClaimLabel(text.UTF8String)) continue;
        scan.labelCount++;
        id candidate=ui;
        for (NSUInteger depth=0; candidate && depth<8 && [scope containsObject:candidate]; depth++,candidate=DyyinREModelValue(candidate,@"parent")) {
            NSString *event=DyyinRELynxEvent(candidate);
            if (!event.length) continue;
            UIView *targetView=DyyinREModelValue(candidate,@"view");
            if (DyyinREVisible(targetView,panel) && DyyinRELynxEnabled(candidate) && ![seen containsObject:candidate]) {
                [seen addObject:candidate]; DyyinRETargetV103 *target=[DyyinRETargetV103 new];
                target.view=targetView; target.lynxUI=candidate; target.eventName=event; [scan.targets addObject:target];
                DyyinREProof proof=scan.proof; proof.freeExplicit=true; scan.proof=proof;
            }
            break;
        }
    }
    if (resolveHits) DyyinREResolveLynxTargets(scan,panel,nodes);
    else scan.rawTargets=scan.targets.count;
    NSString *combined=[texts componentsJoinedByString:@""];
    if (page) {
        page.state=DyyinREReadPageState(combined);
        BOOL untilClaim=NO; page.countdown=DyyinREPageCountdown(combined,&untilClaim); page.waitsForClaim=untilClaim;
    }
    DyyinREFinalizeScan(scan);
    return scan;
}
static BOOL DyyinREBusinessPanel(id container, NSString *room, NSSet *knownIDs) {
    UIView *view=DyyinREContainerView(container);
    NSArray *lynxes=DyyinRELynxViews(view); WKWebView *web=DyyinREFindWebView(view);
    if (!lynxes.count && !web) return NO;
    NSMutableArray *urls=[NSMutableArray new];
    if (web.URL.absoluteString.length) [urls addObject:web.URL.absoluteString];
    id origin=DyyinREModelValue(container,@"originURL");
    if ([origin isKindOfClass:NSURL.class]) origin=[origin absoluteString];
    if ([origin isKindOfClass:NSString.class]) [urls addObject:origin];
    BOOL modelEvidence=NO;
    for (UIView *lynx in lynxes) {
        for (NSString *key in @[@"url",@"bdx_URL"]) {
            id url=DyyinREModelValue(lynx,key); if ([url isKindOfClass:NSURL.class]) url=[url absoluteString];
            if ([url isKindOfClass:NSString.class]) [urls addObject:url];
        }
        id data=DyyinRELynxPageData(lynx);
        NSSet *ids=DyyinREPageBoxIDs(data,room);
        if (!ids) return NO;
        if ([ids intersectsSet:knownIDs ?: [NSSet set]]) modelEvidence=YES;
        ids=DyyinRELynxNodeIDs(DyyinRELynxNodes(DyyinRELynxRoot(lynx)),room);

        if ([ids intersectsSet:knownIDs ?: [NSSet set]]) modelEvidence=YES;
    }

    for (NSString *url in urls) {
        NSString *normalized=(url.stringByRemovingPercentEncoding ?: url).lowercaseString;
        for (NSString *tag in @[@"luckybox",@"lucky_box",@"redenvelope",@"red_envelope",@"luckymoney"])
            if ([normalized containsString:tag]) return YES;
    }
    return modelEvidence;
}
static NSSet<NSString *> *DyyinRECardIDs(id card, NSSet *knownIDs) {
    NSMutableSet *ids=[NSMutableSet new];
    id props=DyyinREModelValue(card,@"lynxProps");
    if (![props isKindOfClass:NSDictionary.class]) props=@{};
    for (id value in @[DyyinREModelValue(card,@"idSelector") ?: @"",DyyinREModelValue(card,@"name") ?: @"",
                        [props objectForKey:@"item-key"] ?: @"",[props objectForKey:@"itemKey"] ?: @""]) {
        NSString *key=DyyinREUIIdentifier(value); if (key && [knownIDs containsObject:key]) [ids addObject:key];
    }
    return ids;
}
static NSString *DyyinREVisibleCardBox(UIView *panel, NSSet *knownIDs) {
    NSMutableSet *visible=[NSMutableSet new]; Class item=NSClassFromString(@"BDXLynxSwiperItem");
    for (UIView *lynx in DyyinRELynxViews(panel)) for (id ui in DyyinRELynxNodes(DyyinRELynxRoot(lynx))) {
        if (![ui isKindOfClass:item] || !DyyinRELynxVisibleView(ui,panel)) continue;
        NSSet *ids=DyyinRECardIDs(ui,knownIDs); if (ids.count!=1) return nil;
        [visible unionSet:ids];
    }
    return visible.count==1 ? visible.anyObject : nil;
}
static BOOL DyyinREPagerBusy(DyyinREModernPageV103 *page) {
    id pager=DyyinREModelValue(page.swiper,@"pagerView");
    return [DyyinREModelFlag(pager,@"tracking") boolValue] || [DyyinREModelFlag(pager,@"dragging") boolValue] ||
        [DyyinREModelFlag(pager,@"decelerating") boolValue];
}
static DyyinREModernPageV103 *DyyinREReadModernPage(UIView *panel, NSString *box, NSString *room, NSSet *knownIDs, BOOL resolveHits) {
    DyyinREModernPageV103 *result=[DyyinREModernPageV103 new]; result.countdown=NAN;
    result.issue=@"红包内容尚未加载，本次未自动参与";
    NSArray *lynxes=DyyinRELynxViews(panel); if (!lynxes.count) return result;
    for (UIView *lynx in lynxes) {
        id root=DyyinRELynxRoot(lynx); NSArray *nodes=DyyinRELynxNodes(root);
        if (!nodes) { result.issue=@"红包页面结构未就绪，本次未自动参与"; return result; }
        result.nodeCount+=nodes.count;
        NSMutableArray *cards=[NSMutableArray new];
        Class itemClass=NSClassFromString(@"BDXLynxSwiperItem");
        for (id ui in nodes) if (itemClass && [ui isKindOfClass:itemClass]) [cards addObject:ui];
        BOOL hasSwiper=cards.count>0;
        if (!hasSwiper) {
            DyyinREModernPageV103 *errorPage=[DyyinREModernPageV103 new];
            errorPage.scan=DyyinREScanCard(nodes,panel,errorPage,NO);
            if (errorPage.state==DyyinREPageError || errorPage.scan.failed) { errorPage.state=DyyinREPageError; return errorPage; }
            [cards addObject:root];
        }
        result.cardCount+=cards.count;
        for (id card in cards) {
            NSSet *direct=DyyinRECardIDs(card,knownIDs);
            if (direct.count>1) { result.invalidCards++; continue; }
            if (direct.count==1 && ![direct containsObject:box]) { result.unmatchedCards++; continue; }
            NSArray *children=DyyinRELynxNodes(card); NSSet *ids=DyyinRELynxNodeIDs(children,room);
            if (!ids) { result.invalidCards++; continue; }
            NSMutableSet *cardIDs=[ids mutableCopy];
            NSDictionary *props=DyyinREModelValue(card,@"lynxProps");
            if (![props isKindOfClass:NSDictionary.class]) props=@{};
            for (id value in @[DyyinREModelValue(card,@"idSelector") ?: @"",DyyinREModelValue(card,@"name") ?: @"",
                                props[@"item-key"] ?: @"",props[@"itemKey"] ?: @""]) {
                NSString *key=DyyinREUIIdentifier(value);
                if ([knownIDs containsObject:key ?: @""]) [cardIDs addObject:key];
            }
            ids=cardIDs;
            if (!ids.count && (!hasSwiper || cards.count==1)) {
                NSSet *dataIDs=DyyinREPageBoxIDs(DyyinRELynxPageData(lynx),room);
                if (!dataIDs) continue;
                NSMutableSet *combined=[ids mutableCopy]; [combined unionSet:dataIDs]; ids=combined;
            }
            if (ids.count!=1 || ![ids containsObject:box]) { result.unmatchedCards++; continue; }
            if (result.identified) { result.identified=NO; result.scan=nil; result.issue=@"红包卡片标识重复，本次未自动参与"; return result; }
            result.identified=YES; result.card=card;
            UIView *cardView=DyyinREModelValue(card,@"view"); result.visible=DyyinREVisible(cardView,panel);
            if (hasSwiper) {
                NSUInteger ancestryDepth=0;
                for (id parent=DyyinREModelValue(card,@"parent"), previous=card; parent && ancestryDepth++<32; previous=parent,parent=DyyinREModelValue(parent,@"parent")) {
                    id view=DyyinREModelValue(parent,@"view");
                    if (![view isKindOfClass:NSClassFromString(@"BDXLynxSwiperView")]) { if (parent==root) break; continue; }
                    NSArray *datas=DyyinREModelValue(view,@"datas");
                    if ([datas isKindOfClass:NSArray.class] && datas.count<=DyyinRE_CAPACITY) {
                        NSUInteger index=[datas indexOfObjectIdenticalTo:previous];
                        if (index==NSNotFound) index=[datas indexOfObjectIdenticalTo:DyyinREModelValue(previous,@"view")];
                        if (index!=NSNotFound) { result.swiper=view; result.index=(NSInteger)index; }
                    }
                    break;
                }
            }
            if (result.visible) {
                result.scan=DyyinREScanCard(children,panel,result,resolveHits);

                DyyinREScanText(result.scan,DyyinREPageConditionText(DyyinRELynxPageData(lynx),box,room));
                result.issue=!result.scan.complete ? @"红包条件未完整加载，本次未自动参与" :
                    result.scan.targets.count>1 ? @"当前红包的操作按钮不唯一，本次未自动参与" :
                    result.scan.labelCount && !result.scan.targets.count ? @"已找到抢字样，但未匹配到可用点击事件" :
                    !result.scan.targets.count ? @"未读取到可用的抢按钮，本次未自动参与" : nil;
            } else result.issue=@"未能切换到对应红包卡片，本次未自动参与";
        }
    }
    if (!result.identified) result.issue=result.invalidCards ? @"红包卡片标识不完整或冲突，本次未自动参与" :
        @"未能将页面卡片与当前红包关联，本次未自动参与";
    return result;
}

@interface DyyinRECardV103 : DyyinLiveFloatingButtonV103
@end
@implementation DyyinRECardV103
@end

@interface DyyinREPanelV103 : UIViewController
@property(nonatomic,strong) UIView *card;
@property(nonatomic,strong) UILabel *titleLabel, *amountLabel, *rewardLabel, *clockLabel, *stateLabel, *pageLabel, *progressLabel;
@property(nonatomic,strong) UIButton *previous, *next;
@property(nonatomic,strong) UISwitch *automatic;
@property(nonatomic,copy) void (^step)(int);
@property(nonatomic,copy) dispatch_block_t changed, closed;
- (void)close;
@end
@implementation DyyinREPanelV103
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; DyyinApplyLiveEntryGlass(self.card,24); }
- (UILabel *)label:(UIFontTextStyle)style color:(UIColor *)color {
    UILabel *v=[UILabel new]; v.font=[UIFont preferredFontForTextStyle:style];
    v.adjustsFontForContentSizeCategory=YES; v.textColor=color; v.numberOfLines=0; v.textAlignment=NSTextAlignmentCenter; return v;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.overrideUserInterfaceStyle=DyyinInterfaceStyle();
    self.view.backgroundColor=[UIColor colorWithWhite:0 alpha:.42]; self.view.accessibilityViewIsModal=YES; self.view.tintColor=DyyinAccent();
    UIView *card=[UIView new]; self.card=card; card.backgroundColor=DyyinCardBackground(); card.layer.cornerRadius=24;
    card.layer.cornerCurve=kCACornerCurveContinuous; card.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:card];
    UIScrollView *scroll=[UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints=NO; [card addSubview:scroll];
    UIStackView *body=[UIStackView new]; body.axis=UILayoutConstraintAxisVertical; body.spacing=14;
    body.translatesAutoresizingMaskIntoConstraints=NO; [scroll addSubview:body];
    UIImageView *icon=[[UIImageView alloc] initWithImage:DyyinMenuIcon(@"dyyin.redEnvelope")];
    icon.tintColor=DyyinAccent(); icon.contentMode=UIViewContentModeScaleAspectFit; [icon.heightAnchor constraintEqualToConstant:36].active=YES;
    [body addArrangedSubview:icon];
    _titleLabel=[self label:UIFontTextStyleHeadline color:UIColor.labelColor];
    _amountLabel=[self label:UIFontTextStyleSubheadline color:UIColor.secondaryLabelColor];
    _rewardLabel=[self label:UIFontTextStyleSubheadline color:UIColor.systemGreenColor];
    _clockLabel=[self label:UIFontTextStyleTitle2 color:DyyinAccent()];
    _clockLabel.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle2] scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:24 weight:UIFontWeightSemibold]];
    _stateLabel=[self label:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    _progressLabel=[self label:UIFontTextStyleSubheadline color:DyyinAccent()];
    _progressLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    for (UIView *v in @[_titleLabel,_amountLabel,_rewardLabel,_clockLabel,_stateLabel,_progressLabel]) [body addArrangedSubview:v];
    _previous=[UIButton buttonWithType:UIButtonTypeSystem]; _next=[UIButton buttonWithType:UIButtonTypeSystem];
    [_previous setImage:[UIImage systemImageNamed:@"chevron.left"] forState:UIControlStateNormal];
    [_next setImage:[UIImage systemImageNamed:@"chevron.right"] forState:UIControlStateNormal];
    _previous.accessibilityLabel=@"上一个红包"; _next.accessibilityLabel=@"下一个红包";
    [_previous addTarget:self action:@selector(previousPage) forControlEvents:UIControlEventTouchUpInside];
    [_next addTarget:self action:@selector(nextPage) forControlEvents:UIControlEventTouchUpInside];
    _pageLabel=[self label:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    UIStackView *pages=[[UIStackView alloc] initWithArrangedSubviews:@[_previous,_pageLabel,_next]];
    pages.axis=UILayoutConstraintAxisHorizontal; pages.distribution=UIStackViewDistributionFill;
    for (UIButton *b in @[_previous,_next]) { [b.widthAnchor constraintEqualToConstant:44].active=YES; [b.heightAnchor constraintEqualToConstant:44].active=YES; }
    [body addArrangedSubview:pages];
    for (NSNumber *d in @[@(UISwipeGestureRecognizerDirectionLeft),@(UISwipeGestureRecognizerDirectionRight)]) {
        UISwipeGestureRecognizer *g=[[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swipe:)];
        g.direction=d.unsignedIntegerValue; [pages addGestureRecognizer:g];
    }
    UILabel *autoLabel=[self label:UIFontTextStyleSubheadline color:UIColor.labelColor]; autoLabel.text=@"本房自动抢红包";
    autoLabel.textAlignment=NSTextAlignmentLeft; _automatic=[UISwitch new]; _automatic.onTintColor=DyyinAccent();
    [_automatic addTarget:self action:@selector(autoChanged) forControlEvents:UIControlEventValueChanged];
    UIStackView *toggle=[[UIStackView alloc] initWithArrangedSubviews:@[autoLabel,_automatic]];
    toggle.axis=UILayoutConstraintAxisHorizontal; toggle.alignment=UIStackViewAlignmentCenter; toggle.spacing=12; [body addArrangedSubview:toggle];
    UILabel *hint=[self label:UIFontTextStyleCaption1 color:UIColor.secondaryLabelColor];
    hint.text=DyyinBool(@"redEnvelope.allowOneDiamond") ? @"已允许需 1 钻的红包，每次参与扣 1 钻，中奖以开奖结果为准。" : @"仅自动抢免费且无额外条件的红包，中奖以开奖结果为准。"; [body addArrangedSubview:hint];
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem]; close.translatesAutoresizingMaskIntoConstraints=NO;
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal]; close.tintColor=UIColor.secondaryLabelColor;
    close.accessibilityLabel=@"关闭红包助手"; [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [card addSubview:close];
    NSLayoutConstraint *width=[card.widthAnchor constraintEqualToConstant:304]; width.priority=999;
    NSLayoutConstraint *height=[scroll.heightAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.heightAnchor]; height.priority=749;
    [NSLayoutConstraint activateConstraints:@[width,height,
        [card.widthAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.widthAnchor constant:-40],
        [card.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        [card.topAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [card.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
        [scroll.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],
        [scroll.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],
        [scroll.topAnchor constraintEqualToAnchor:card.topAnchor constant:28],
        [scroll.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-20],
        [body.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [body.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [body.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [body.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [body.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [close.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:2],
        [close.topAnchor constraintEqualToAnchor:card.topAnchor constant:2],
        [close.widthAnchor constraintEqualToConstant:44],[close.heightAnchor constraintEqualToConstant:44]]];
}
- (BOOL)accessibilityPerformEscape { [self close]; return YES; }
- (void)previousPage { if (self.step) self.step(-1); }
- (void)nextPage { if (self.step) self.step(1); }
- (void)swipe:(UISwipeGestureRecognizer *)g { if (self.step) self.step(g.direction==UISwipeGestureRecognizerDirectionLeft ? 1 : -1); }
- (void)autoChanged { if (self.changed) self.changed(); }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; if (self.closed) self.closed(); }
@end

@interface DyyinREPanelTouchObserverV103 : UIGestureRecognizer
@property(nonatomic,copy) dispatch_block_t touched;
@end
@implementation DyyinREPanelTouchObserverV103
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.touched) self.touched(); self.state=UIGestureRecognizerStateFailed;
}
@end

static DyyinRETargetV103 *DyyinRETicketTarget(UIView *panel) {
    NSMutableArray *pending=[NSMutableArray arrayWithObject:panel];
    NSMutableArray *labels=[NSMutableArray new]; NSUInteger budget=700;
    while (pending.count && budget--) {
        UIView *v=pending.lastObject; [pending removeLastObject];
        if (v.hidden || v.alpha<.05) continue;
        if (DyyinREVisible(v,panel)) {
            NSString *text=DyyinREText(DyyinREViewText(v));
            if (text.length) [labels addObject:@[v,text,NSNull.null]];
        }
        if (![v isKindOfClass:UIButton.class]) [pending addObjectsFromArray:v.subviews];
    }
    if (pending.count) return nil;
    NSArray *lynxes=DyyinRELynxViews(panel);
    for (UIView *lynx in lynxes) {
        NSArray *nodes=DyyinRELynxNodes(DyyinRELynxRoot(lynx));
        for (id ui in nodes) {
            NSString *text=DyyinRELynxNodeText(ui); UIView *v=DyyinRELynxVisibleView(ui,panel);
            if (text.length && v) [labels addObject:@[v,text,ui,nodes]];
        }
    }
    UIView *body=nil;
    for (NSArray *pair in labels) if (DyyinRETicketMessage([pair[1] UTF8String])) {
        if (body && body!=pair[0]) return nil;
        body=pair[0];
    }
    for (UIView *dialog=body.superview; dialog && dialog!=panel; dialog=dialog.superview) {
        BOOL title=NO,cancel=NO; UIView *confirm=nil; NSArray *action=nil;
        for (NSArray *pair in labels) {
            UIView *v=pair[0]; if (![v isDescendantOfView:dialog]) continue;
            NSString *text=pair[1];
            if ([text isEqual:@"送出礼物"]) title=YES;
            if ([text isEqual:@"取消"]) cancel=YES;
            if (![text isEqual:@"确认"]) continue;
            if (confirm && confirm!=v) return nil;
            confirm=v; action=pair;
        }
        if (!title || !cancel || !confirm) continue;
        DyyinRETargetV103 *t=[DyyinRETargetV103 new];
        for (UIView *v=confirm; v && v!=dialog; v=v.superview) if ([v isKindOfClass:UIControl.class]) {
            UIControl *c=(UIControl *)v;
            t.control=c; t.view=c; t.event=(c.allControlEvents&UIControlEventTouchUpInside) ? UIControlEventTouchUpInside : UIControlEventPrimaryActionTriggered;
            return t;
        }
        if (action.count!=4) return nil;
        NSArray *nodes=action[3];
        for (id ui=action[2]; ui && [nodes containsObject:ui]; ui=DyyinREModelValue(ui,@"parent")) {
            NSString *event=DyyinRELynxEvent(ui); if (!event.length) continue;
            UIView *view=DyyinREModelValue(ui,@"view");
            if (!DyyinREVisible(view,panel) || ![view isDescendantOfView:dialog] || !DyyinRELynxEnabled(ui)) return nil;
            t.view=view; t.lynxUI=ui; t.eventName=event;
            DyyinREScanV103 *scan=[DyyinREScanV103 new]; scan.targets=[NSMutableArray arrayWithObject:t];
            DyyinREResolveLynxTargets(scan,panel,nodes);
            return scan.targets.count==1 ? scan.targets.firstObject : nil;
        }
        return nil;
    }
    return nil;
}

@interface DyyinRELeaseV103 : NSObject
@property(nonatomic,weak) id paidCard;
@property(nonatomic,strong) DyyinREWebPageV103 *paidWeb;
@property(nonatomic) BOOL confirmedTicket, checkingTicket;
@property(nonatomic) DyyinREToken token;
@property(nonatomic,copy) NSString *account, *room, *box;
@property(nonatomic,weak) id fragment, manager, container;
@property(nonatomic,strong) id managerSession;
@property(nonatomic,strong) DyyinREQuietSessionV103 *quiet;
@property(nonatomic,strong) NSHashTable *beforeControllers;
@property(nonatomic) BOOL modern, switchedPage, resultOnly, webReadPending;
@property(nonatomic,strong) DyyinREWebPageV103 *webPage;
@property(nonatomic) CFTimeInterval webReadAt, webPageAt;
@property(nonatomic) CFTimeInterval submittedAt, candidateAt;
@property(nonatomic,copy) NSString *candidateFingerprint, *failureDetail;
@property(nonatomic,strong) DyyinREPanelTouchObserverV103 *touchObserver;
@property(nonatomic) BOOL cancelled, delivered;
@property(nonatomic) DyyinREReason exitReason;
@end
@implementation DyyinRELeaseV103
@end
static IMP DyyinREOrigAppear, DyyinREOrigEnter, DyyinREOrigLeave, DyyinREOrigResign, DyyinREOrigActive;
static IMP DyyinREOrigMount, DyyinREOrigBind, DyyinREOrigUnmount, DyyinREOrigSetStore, DyyinREOrigShow, DyyinREOrigShowDefault, DyyinREOrigLynx;

@interface DyyinRECoordinatorV103 : NSObject {
    DyyinRELedger _ledger;
}
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,weak) id fragment;
@property(nonatomic,strong) NSHashTable *fragments;
@property(nonatomic,strong) NSHashTable *stores, *managers;
@property(nonatomic,weak) id manager;
@property(nonatomic,strong) id discoverySession, listToken, listDisposable, listAPI;
@property(nonatomic,strong) NSDictionary *discoverySnapshot;
@property(nonatomic,strong) NSMutableDictionary *clockSamples;
@property(nonatomic,strong) NSSet *discoveredIDs;
@property(nonatomic) CFTimeInterval nextListFetch, listRequestedAt;
@property(nonatomic) NSUInteger listFailures;
@property(nonatomic) BOOL listLoaded, discoveryDirty;
@property(nonatomic,copy) NSString *listIssue;
@property(nonatomic,weak) id store;
@property(nonatomic,strong) NSMutableDictionary *history, *results, *pageStates;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSString *> *conditionTexts, *failureDetails;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *records;
@property(nonatomic,strong) NSMutableDictionary *recordObservations;
@property(nonatomic,copy) NSString *historyContext;
@property(nonatomic,strong) NSSet *liveIDs;
@property(nonatomic) BOOL refreshQueued;
@property(nonatomic) CFTimeInterval boundAt;
@property(nonatomic,strong) NSDictionary<NSString *,id> *models;
@property(nonatomic,copy) NSArray<NSString *> *order;
@property(nonatomic,copy) NSString *selectedID, *room, *account;
@property(nonatomic,copy) NSString *status, *snapshotIssue;
@property(nonatomic,strong) NSMutableSet<NSString *> *visitIDs;
@property(nonatomic) BOOL visitEnded;
@property(nonatomic) NSUInteger visitGeneration;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) NSMutableSet<NSString *> *notifiedSkips;
@property(nonatomic,copy) NSString *lastProgressNotice;
@property(nonatomic,strong) DyyinREPanelTouchObserverV103 *entranceTouchObserver;
@property(nonatomic,strong) DyyinRECardV103 *card;
@property(nonatomic,strong) DyyinREPanelV103 *panel;
@property(nonatomic,strong) DyyinRELeaseV103 *lease;
@property(nonatomic,strong) DyyinREQuietSessionV103 *roomQuiet;
@property(nonatomic,weak) UIViewController *officialController;
@property(nonatomic,copy) NSString *officialRoom, *officialAccount, *officialCandidate;
@property(nonatomic) double officialCandidateAt, officialTouchAt, quietIdleAt, manualOpenUntil;
@property(nonatomic) BOOL dispatchingClaim;

@property(nonatomic,strong) id ownedPanel;
@property(nonatomic) BOOL hostActive, appActive, ticking, callingOpen, retiringPanel, manualOpening;
+ (instancetype)shared;
- (void)presentDetails;
- (void)officialContainer:(id)container;
- (void)officialTouch:(id)event;
- (BOOL)driveOfficial;
- (BOOL)officialVisible;
- (BOOL)roomQuietReady;
- (void)closeRoomQuiet;
- (void)observePage:(DyyinREModernPageV103 *)page box:(NSString *)box;
- (void)observeQuietResult;

- (void)step:(int)direction;
- (void)tick;
- (void)refresh;
- (void)enter:(id)host;
- (void)leave:(id)host;
- (void)registerFragment:(id)fragment;
- (void)registerStore:(id)store;
- (void)registerManager:(id)manager reset:(BOOL)reset;
- (void)receiveBackend:(id)response manager:(id)manager room:(NSString *)room account:(NSString *)account session:(id)session now:(long long)now;
- (void)clearDiscovery;
- (void)refreshDiscovery;
- (void)acceptDiscovery:(NSArray *)models now:(NSNumber *)now sampledAt:(double)sampledAt;
- (BOOL)boxAvailable:(NSString *)box;
- (BOOL)currentBox:(NSString *)box;
- (BOOL)leaseBoxAvailable:(DyyinRELeaseV103 *)lease;
- (BOOL)nativeEntranceAttached;
- (BOOL)nativeEntranceAvailable;
- (void)entranceRemoved:(id)manager;
- (void)nativeBoxChanged:(id)manager;
- (void)updateEntranceTouchObserver;
- (void)queueRefresh;
- (void)receiveList:(id)values store:(id)store room:(NSString *)room account:(NSString *)account session:(id)session;
- (void)unregisterFragment:(id)fragment;
- (void)cancel:(DyyinREReason)reason;
- (void)manualOpen:(id)fragment;
- (BOOL)allowLynx:(id)fragment;
- (BOOL)modernSource;
- (BOOL)freshDiscovery;
- (NSArray *)quietSeedModelsForBox:(NSString *)box remaining:(NSDictionary **)remaining;
- (id)modernPanelFor:(DyyinRELeaseV103 *)lease;
- (void)driveModern;
- (void)modernOpenedManually:(id)manager;

- (void)rememberRecord:(NSString *)box status:(NSString *)status result:(NSDictionary *)result;
- (DyyinREEntry *)entryForBox:(NSString *)box;
- (void)notifyPaidParticipationForBox:(NSString *)box;

@end

@implementation DyyinRECoordinatorV103

- (BOOL)commitToken:(DyyinREToken)token proof:(DyyinREProof)proof {
    if (!NSThread.isMainThread || !DyyinRETokenValid(&_ledger,token)) return NO;
    if (!proof.priceConfirmed) return DyyinRECommitClaim(&_ledger,token,proof,YES,1,CACurrentMediaTime());
    if (!proof.oneDiamond || !DyyinBool(@"redEnvelope.allowOneDiamond") || !_room.length || !_account.length ||
        ![_account isEqual:DyyinCurrentAccountID()]) return NO;
    NSUserDefaults *prefs=DyyinPreferences();
    NSString *scope=[NSString stringWithFormat:@"%@/%@",_account,_room];
    NSString *key=@"redEnvelope.oneDiamondReservations.v1";
    NSDictionary *stored=[prefs dictionaryForKey:key];
    if (stored[scope]) {
        _lease.failureDetail=@"本场已尝试 1 钻参与，不重复送票";
        return NO;
    }
    if (!DyyinRECommitClaim(&_ledger,token,proof,YES,1,CACurrentMediaTime())) return NO;
    NSMutableDictionary *reservations=[stored mutableCopy] ?: [NSMutableDictionary new];
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    for (NSString *k in reservations.allKeys) if ([reservations[k] isKindOfClass:NSNumber.class] &&
        now-[reservations[k] doubleValue]>30*86400) [reservations removeObjectForKey:k];
    reservations[scope]=@(now);
    [prefs setObject:reservations forKey:key];
    return YES;
}
+ (instancetype)shared { static DyyinRECoordinatorV103 *c; static dispatch_once_t once; dispatch_once(&once,^{ c=[self new]; }); return c; }
- (instancetype)init {
    if (!(self=[super init])) return nil;
    _notifiedSkips=[NSMutableSet set]; _visitIDs=[NSMutableSet new]; _failureDetails=[NSMutableDictionary new];
    DyyinREInit(&_ledger); _fragments=[NSHashTable weakObjectsHashTable]; _models=@{}; _order=@[];
    _stores=[NSHashTable weakObjectsHashTable]; _managers=[NSHashTable weakObjectsHashTable];
    _clockSamples=[NSMutableDictionary new]; _history=[NSMutableDictionary new]; _results=[NSMutableDictionary new]; _pageStates=[NSMutableDictionary new]; _conditionTexts=[NSMutableDictionary new]; _records=[NSMutableArray new];
    _recordObservations=[NSMutableDictionary new];
    _records=[DyyinRERecentRecords([DyyinPreferences() objectForKey:@"redEnvelope.records"],NSDate.date.timeIntervalSince1970) mutableCopy];
    _appActive=UIApplication.sharedApplication.applicationState==UIApplicationStateActive; _status=@"等待进入直播间";
    NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(overlaysChanged:) name:DyyinLiveOverlaysVisibilityDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(preferences:) name:DyyinPreferencesChangedNotification object:nil];
    [nc addObserver:self selector:@selector(background:) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(background:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [nc addObserver:self selector:@selector(foreground:) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}

- (void)overlaysChanged:(NSNotification *)n {
    if (n.object==_host.viewIfLoaded) [self render];
}
- (void)preferences:(NSNotification *)n {
    DyyinREMain(^{
        if (!DyyinREAutomatic()) [self closeRoomQuiet];
        if (self.lease && !self.lease.submittedAt && !self.lease.resultOnly && ![self authorizedBox:self.lease.box]) {

            [self closeOwnedPanel]; self.lease.cancelled=YES; DyyinREReleaseActiveForRefresh(&self->_ledger,CACurrentMediaTime());
        }
        [self refresh];
    });
}
- (void)background:(NSNotification *)n {
    DyyinREMain(^{ self.appActive=NO; [self clearDiscovery]; [self cancel:DyyinREAnonymous() ? DyyinREReasonAnonymous : DyyinREReasonBackground];
        [self.timer invalidate]; self.timer=nil; [self.card removeFromSuperview]; });
}
- (void)foreground:(NSNotification *)n { DyyinREMain(^{ self.appActive=YES; [self refresh]; }); }
- (void)queueRefresh {
    if (!NSThread.isMainThread) { __weak typeof(self) weakSelf=self; DyyinREMain(^{ [weakSelf queueRefresh]; }); return; }
    if (_refreshQueued) return; _refreshQueued=YES;
    __weak typeof(self) weakSelf=self;
    dispatch_async(dispatch_get_main_queue(),^{ weakSelf.refreshQueued=NO; [weakSelf refresh]; });
}
- (void)registerStore:(id)store {
    if (!NSThread.isMainThread) { __weak id weakStore=store; DyyinREMain(^{ [self registerStore:weakStore]; }); return; }
    if (!store) return;
    [_stores addObject:store];
    if (!objc_getAssociatedObject(store,&DyyinREStoreSessionKey)) objc_setAssociatedObject(store,&DyyinREStoreSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
    NSString *room=DyyinRERoomID(DyyinREModelValue(store,@"roomModel"));
    NSString *bound=objc_getAssociatedObject(store,&DyyinRERoomKey);
    NSString *account=objc_getAssociatedObject(store,&DyyinREAccountKey);
    if (![bound isEqual:room] || !account.length) {
        objc_setAssociatedObject(store,&DyyinREAccountKey,DyyinCurrentAccountID() ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(store,&DyyinRERoomKey,room,OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(store,&DyyinREStoreSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(store,&DyyinREListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(store,&DyyinREFetchKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    id fragment=DyyinREModelValue(store,@"reaction");
    Class cls=NSClassFromString(@"IESLiveRedEnvelopeFragment");
    if (cls && [fragment isKindOfClass:cls] && ![objc_getAssociatedObject(fragment,&DyyinRERetiredKey) boolValue])
        [self registerFragment:fragment];
    [self queueRefresh];
}
- (void)receiveList:(id)values store:(id)store room:(NSString *)room account:(NSString *)account session:(id)session {
    if (![values isKindOfClass:NSArray.class] || [values count]>DyyinRE_CAPACITY || !store || !room.length || !account.length) return;
    NSArray *snapshot=[values copy]; __weak id weakStore=store;
    DyyinREMain(^{
        id current=weakStore;
        if (!current || !session || session!=objc_getAssociatedObject(current,&DyyinREStoreSessionKey) || ![room isEqual:DyyinRERoomID(DyyinREModelValue(current,@"roomModel"))] ||
            ![account isEqual:DyyinCurrentAccountID()] || ![account isEqual:objc_getAssociatedObject(current,&DyyinREAccountKey)]) return;
        objc_setAssociatedObject(current,&DyyinREListKey,@{@"room":room,@"account":account,@"models":snapshot,@"time":@(CACurrentMediaTime())},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self queueRefresh];
    });
}
- (void)clearDiscovery {
    _listToken=nil; _discoverySession=nil;
    DyyinREDispose(_listDisposable); _listDisposable=nil; _listAPI=nil;
    _discoverySnapshot=nil; _discoveredIDs=nil; [_clockSamples removeAllObjects];
    _listLoaded=NO; _listIssue=nil; _listFailures=0; _nextListFetch=0; _discoveryDirty=NO;
}
- (void)registerManager:(id)manager reset:(BOOL)reset {
    if (!NSThread.isMainThread) { __weak id weakManager=manager; DyyinREMain(^{ [self registerManager:weakManager reset:reset]; }); return; }
    if (!manager) return;
    [_managers addObject:manager];
    NSString *room=DyyinRERoomID(DyyinREModelValue(manager,@"roomModel"));
    NSString *bound=objc_getAssociatedObject(manager,&DyyinRERoomKey);
    if (reset || ![bound isEqual:room] || ![objc_getAssociatedObject(manager,&DyyinREAccountKey) length] ||
        !objc_getAssociatedObject(manager,&DyyinREManagerSessionKey)) {
        objc_setAssociatedObject(manager,&DyyinRERoomKey,room,OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(manager,&DyyinREAccountKey,DyyinCurrentAccountID() ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(manager,&DyyinREManagerSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(manager,&DyyinREManagerListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(manager,&DyyinREMountKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DyyinRecordHook(@"红包运行 / 新版房间服务",YES);
    [self queueRefresh];
}
- (void)receiveBackend:(id)response manager:(id)manager room:(NSString *)room account:(NSString *)account session:(id)session now:(long long)now {
    NSArray *models=DyyinREListModels(response); if (!models || !room.length || !account.length || !session) return;
    __weak id weakManager=manager;
    DyyinREMain(^{
        id current=weakManager;
        if (!current || session!=objc_getAssociatedObject(current,&DyyinREManagerSessionKey) ||
            ![room isEqual:DyyinRERoomID(DyyinREModelValue(current,@"roomModel"))] ||
            ![account isEqual:DyyinCurrentAccountID()] || ![account isEqual:objc_getAssociatedObject(current,&DyyinREAccountKey)]) return;
        objc_setAssociatedObject(current,&DyyinREManagerListKey,@{@"models":models,@"room":room,@"account":account,
            @"now":@(now),@"at":@(CACurrentMediaTime())},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DyyinRecordHook(@"红包运行 / 新版预加载列表",YES);
        [self queueRefresh];
    });
}
- (void)acceptDiscovery:(NSArray *)models now:(NSNumber *)now sampledAt:(double)sampledAt {
    if (!models) return;
    double at=CACurrentMediaTime();
    if (!isfinite(sampledAt) || sampledAt<0 || sampledAt>at || at-sampledAt>30) return;
    _discoverySnapshot=@{@"models":models,@"room":_room ?: @"",@"account":_account ?: @"",@"at":@(sampledAt)};
    _listLoaded=YES; _listIssue=nil; _listFailures=0;
    for (id model in models) {
        NSString *box=DyyinREBoxID(model); double seconds=DyyinREListRemaining(model,now);
        if (box && (_clockSamples[box] || _clockSamples.count<DyyinRE_CAPACITY)) {
            if ([_clockSamples[box][@"drawClock"] boolValue]) continue;
            if (isfinite(seconds)) {
                NSDictionary *previous=_clockSamples[box];
                if (previous) seconds=MIN(seconds,MAX(0,[previous[@"seconds"] doubleValue]-(at-[previous[@"at"] doubleValue])));
                double deadline=at+seconds;
                if (previous) deadline=MIN(deadline,previous[@"deadline"] ? [previous[@"deadline"] doubleValue] : [previous[@"at"] doubleValue]+[previous[@"seconds"] doubleValue]);
                _clockSamples[box]=@{@"seconds":@(seconds),@"at":@(at),@"deadline":@(deadline)};
            }

        }
    }
    DyyinRecordHook(@"红包运行 / 本房列表已接收",YES);
}
- (BOOL)canDiscover {
    return _hostActive && _appActive && DyyinREHostVisible(_host) && [_room isEqual:DyyinREHostRoom(_host)] &&
        _account.length && [_account isEqual:DyyinCurrentAccountID()] && !DyyinREAnonymous() &&
        !DyyinLiveIdentityBlocksAutomation() && DyyinBool(@"redEnvelope.enabled") && !atomic_load(&DyyinREStopped);
}
- (BOOL)acceptsListToken:(id)token session:(id)session room:(NSString *)room account:(NSString *)account {
    return token && token==_listToken && session==_discoverySession && [_room isEqual:room] &&
        [_account isEqual:account] && [self canDiscover];
}
- (void)finishList:(id)token failed:(BOOL)failed {
    if (_listToken!=token) return;
    _listToken=nil; DyyinREDispose(_listDisposable); _listDisposable=nil; _listAPI=nil;
    if (failed) { _listFailures=MIN(_listFailures+1,12u); _listIssue=@"红包列表暂未更新，正在等待重试"; }
    _nextListFetch=DyyinREDiscoveryNextFetch(CACurrentMediaTime(),_listRequestedAt,(unsigned)_listFailures,_discoveryDirty);
    [self queueRefresh];
}
- (void)refreshDiscovery {
    if (![self canDiscover]) {
        if (_discoverySession || _listToken) [self clearDiscovery];
        return;
    }
    if (!_discoverySession) _discoverySession=[NSObject new];
    id manager=nil; double newest=-1;
    for (id candidate in _managers.allObjects) {
        if (_account.length && ![objc_getAssociatedObject(candidate,&DyyinREAccountKey) length]) [self registerManager:candidate reset:NO];
        if (![_room isEqual:DyyinRERoomID(DyyinREModelValue(candidate,@"roomModel"))] ||
            ![_account isEqual:objc_getAssociatedObject(candidate,&DyyinREAccountKey)]) continue;
        double mounted=[objc_getAssociatedObject(candidate,&DyyinREMountKey) doubleValue];
        if (mounted>newest) { newest=mounted; manager=candidate; }
    }
    _manager=manager;
    NSDictionary *cached=manager ? objc_getAssociatedObject(manager,&DyyinREManagerListKey) : nil;
    double at=CACurrentMediaTime();
    if (cached && [_room isEqual:cached[@"room"]] && [_account isEqual:cached[@"account"]] &&
        at-[cached[@"at"] doubleValue]<15 && [cached[@"at"] doubleValue]>[_discoverySnapshot[@"at"] doubleValue]) {
        NSNumber *clock=[cached[@"now"] doubleValue]>0 ? @([cached[@"now"] doubleValue]+floor(MAX(0,at-[cached[@"at"] doubleValue])*1000)) : nil;
        [self acceptDiscovery:cached[@"models"] now:clock sampledAt:[cached[@"at"] doubleValue]];
        if (!_discoveryDirty) _nextListFetch=MAX(_nextListFetch,at+15);
    }
    if (_listToken) {
        if (at-_listRequestedAt>=10) [self finishList:_listToken failed:YES];
        return;
    }

    if ((_store && ![self modernSource]) || at<_nextListFetch || at-_boundAt<1.5) return;
    id api=nil; Class di=NSClassFromString(@"IESLiveDIManager");
    Protocol *protocol=NSProtocolFromString(@"IESLiveRevenuePlayRedEnvelopeAPI");
    if (manager && protocol && DyyinRECan(di,@"objectforProtocol:protocolName:withContextAtttacher:","@","@@@")) {
        @try { api=((id(*)(id,SEL,id,id,id))objc_msgSend)(di,
            NSSelectorFromString(@"objectforProtocol:protocolName:withContextAtttacher:"),protocol,@"IESLiveRevenuePlayRedEnvelopeAPI",manager); }
        @catch (__unused NSException *e) {}
    }

    if (!api) api=[NSClassFromString(@"IESLiveRevenuePlayRedEnvelopeAPIImpl") new];
    if (!DyyinRECan(api,@"fetchAllRedEnvelopesWithRoomId:","@","@")) { _listIssue=@"当前版本暂时无法读取红包列表"; _listFailures=MIN(_listFailures+1,12u); _nextListFetch=at+60; return; }
    id token=[NSObject new], session=_discoverySession;
    NSString *room=[_room copy], *account=[_account copy];
    _listToken=token; _listRequestedAt=at; _listAPI=api; _nextListFetch=at+15; _discoveryDirty=NO;
    __weak typeof(self) weakSelf=self;
    @try {
        id signal=((id(*)(id,SEL,id))objc_msgSend)(api,NSSelectorFromString(@"fetchAllRedEnvelopesWithRoomId:"),room);
        if (!DyyinRECan(signal,@"subscribeNext:error:completed:","@","@@@")) { [self finishList:token failed:YES]; return; }
        void (^next)(id)=[^(id value) {
            NSArray *models=DyyinREListModels(value);
            DyyinREMain(^{ DyyinRECoordinatorV103 *c=weakSelf;
                if (![c acceptsListToken:token session:session room:room account:account]) return;
                if (!models) { [c finishList:token failed:YES]; return; }
                [c acceptDiscovery:models now:nil sampledAt:CACurrentMediaTime()]; [c finishList:token failed:NO];
            });
        } copy];
        void (^error)(id)=[^(__unused id value) { DyyinREMain(^{
            DyyinRECoordinatorV103 *c=weakSelf;
            if ([c acceptsListToken:token session:session room:room account:account]) [c finishList:token failed:YES];
        }); } copy];
        dispatch_block_t completed=[^{ DyyinREMain(^{
            DyyinRECoordinatorV103 *c=weakSelf;
            if ([c acceptsListToken:token session:session room:room account:account]) [c finishList:token failed:YES];
        }); } copy];
        id disposable=((id(*)(id,SEL,id,id,id))objc_msgSend)(signal,NSSelectorFromString(@"subscribeNext:error:completed:"),next,error,completed);
        if (_listToken==token) _listDisposable=disposable; else DyyinREDispose(disposable);
    } @catch (__unused NSException *e) { [self finishList:token failed:YES]; }
}
- (double)remainingForModel:(id)model {
    NSString *box=DyyinREBoxID(model); NSDictionary *sample=_clockSamples[box ?: @""];
    if (sample && ![_liveIDs containsObject:box]) return MAX(0,[sample[@"seconds"] doubleValue]-(CACurrentMediaTime()-[sample[@"at"] doubleValue]));
    return DyyinRESeconds(model);
}
- (NSArray *)quietSeedModelsForBox:(NSString *)box remaining:(NSDictionary **)remaining {

    if (remaining) *remaining=@{};
    if (![self freshDiscovery] || ![_discoveredIDs containsObject:box]) return @[];
    NSArray *snapshot=_discoverySnapshot[@"models"];
    if (![snapshot isKindOfClass:NSArray.class] || snapshot.count>DyyinRE_CAPACITY) return @[];
    NSMutableDictionary *fresh=[NSMutableDictionary new];
    for (id model in snapshot) {
        NSString *identifier=DyyinREUIIdentifier(DyyinREBoxID(model));
        if (identifier && [_discoveredIDs containsObject:identifier]) fresh[identifier]=model;
    }
    if (!fresh[box]) return @[];
    NSMutableArray *ordered=[NSMutableArray arrayWithObject:box], *models=[NSMutableArray new];
    for (NSString *identifier in _order) {
        if (ordered.count>=10) break;
        if (fresh[identifier] && ![ordered containsObject:identifier]) [ordered addObject:identifier];
    }
    for (NSString *identifier in ordered) [models addObject:fresh[identifier]];
    return [models copy];
}
- (void)discoverHost {
    if (_hostActive) return;
    Class cls=NSClassFromString(@"IESLiveAudienceViewController"); if (!cls) return;
    UIViewController *found=nil;
    for (UIViewController *vc in DyyinREControllers(DyyinActiveWindow())) {
        if ([vc isKindOfClass:cls] && ![objc_getAssociatedObject(vc,&DyyinREHostInactiveKey) boolValue] && DyyinREHostVisible(vc) && DyyinREHostRoom(vc)) {
            if (found) return; found=vc;
        }
    }
    if (found) [self enter:found];
}
- (void)enter:(id)host {
    if (![host isKindOfClass:UIViewController.class] || !DyyinREHostVisible(host)) return;
    NSString *room=DyyinREHostRoom(host);
    if (!room.length || !DyyinLiveToolsOwnerIsCurrent(host,room)) return;
    if (_host!=host || ![_room isEqual:room] || _visitEnded) {
        _officialController=nil; _manualOpenUntil=0; [self closeRoomQuiet];
        ++_visitGeneration; _ledger.visitPause=DyyinREReasonNone; [_failureDetails removeAllObjects];
        [_visitIDs removeAllObjects]; _lastProgressNotice=nil;
        [self cancel:DyyinREReasonContext]; [self clearDiscovery]; _manager=nil; _fragment=nil; _store=nil; _models=@{}; _order=@[]; _selectedID=nil; [_conditionTexts removeAllObjects]; _boundAt=CACurrentMediaTime();
    }
    objc_setAssociatedObject(host,&DyyinREHostInactiveKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _host=host; _room=room; _hostActive=YES; _visitEnded=NO; [self refresh];
}
- (void)leave:(id)host {
    if (_host!=host) return;
    _officialController=nil; [self closeRoomQuiet];
    _visitEnded=YES;
    if (_manager) {
        objc_setAssociatedObject(_manager,&DyyinREManagerSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(_manager,&DyyinREManagerListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (_store) {
        objc_setAssociatedObject(_store,&DyyinREStoreSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(_store,&DyyinREListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(host,&DyyinREHostInactiveKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _hostActive=NO; [self clearDiscovery]; [self updateEntranceTouchObserver];
    [self.panel dismissViewControllerAnimated:NO completion:nil]; self.panel=nil;
    [self cancel:DyyinREAnonymous() ? DyyinREReasonAnonymous : DyyinREReasonContext];
    [self.timer invalidate]; _timer=nil; [_card removeFromSuperview]; _fragment=nil;
    _models=@{}; _order=@[]; _selectedID=nil; [_conditionTexts removeAllObjects];
}
- (void)suspend:(id)host {
    if (_host!=host) return;
    BOOL ended=_visitEnded; [self leave:host]; _visitEnded=ended;

}
- (void)registerFragment:(id)fragment {
    if (!NSThread.isMainThread) { __weak id weakFragment=fragment; DyyinREMain(^{ if (weakFragment) [self registerFragment:weakFragment]; }); return; }
    if (!fragment) return;
    [_fragments addObject:fragment]; objc_setAssociatedObject(fragment,&DyyinRERetiredKey,@NO,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (![objc_getAssociatedObject(fragment,&DyyinREAccountKey) length] ||
        ![objc_getAssociatedObject(fragment,&DyyinRERoomKey) isEqual:DyyinREFragmentRoom(fragment)])
        objc_setAssociatedObject(fragment,&DyyinREAccountKey,DyyinREID(DyyinCurrentAccountID()) ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(fragment,&DyyinRERoomKey,DyyinREFragmentRoom(fragment),OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (!objc_getAssociatedObject(fragment,&DyyinREMountKey))
        objc_setAssociatedObject(fragment,&DyyinREMountKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    id store=DyyinREModelValue(fragment,@"store");
    if (store) {
        [_stores addObject:store];
        NSString *room=DyyinREFragmentRoom(fragment);
        if (![objc_getAssociatedObject(store,&DyyinREAccountKey) length] || ![objc_getAssociatedObject(store,&DyyinRERoomKey) isEqual:room]) {
            objc_setAssociatedObject(store,&DyyinREAccountKey,objc_getAssociatedObject(fragment,&DyyinREAccountKey),OBJC_ASSOCIATION_COPY_NONATOMIC);
            objc_setAssociatedObject(store,&DyyinRERoomKey,room,OBJC_ASSOCIATION_COPY_NONATOMIC);
            objc_setAssociatedObject(store,&DyyinREStoreSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
            objc_setAssociatedObject(store,&DyyinREListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(store,&DyyinREFetchKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    if (!_hostActive) [self discoverHost]; [self queueRefresh];
}
- (void)unregisterFragment:(id)fragment {
    if (!NSThread.isMainThread) { DyyinREMain(^{ [self unregisterFragment:fragment]; }); return; }
    objc_setAssociatedObject(fragment,&DyyinRERetiredKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [_fragments removeObject:fragment];
    id store=DyyinREModelValue(fragment,@"store"); objc_setAssociatedObject(store,&DyyinREStoreSessionKey,nil,OBJC_ASSOCIATION_RETAIN);
    DyyinRELeaseV103 *ticket=objc_getAssociatedObject(fragment,&DyyinRETicketKey); ticket.cancelled=YES;
    if (_fragment==fragment) {
        if (![self modernSource]) { [self cancel:DyyinREReasonContext]; _models=@{}; _order=@[]; [_conditionTexts removeAllObjects]; }
        _fragment=nil; [self render];
    }
}
- (void)selectFragment {
    id found=nil; double newest=-1;
    for (id fragment in _fragments.allObjects) {
        if (![objc_getAssociatedObject(fragment,&DyyinREAccountKey) length] && _account.length &&
            [DyyinREFragmentRoom(fragment) isEqual:_room])
            objc_setAssociatedObject(fragment,&DyyinREAccountKey,_account,OBJC_ASSOCIATION_COPY_NONATOMIC);
        if ([objc_getAssociatedObject(fragment,&DyyinRERetiredKey) boolValue] || ![DyyinREFragmentRoom(fragment) isEqual:_room] ||
            ![objc_getAssociatedObject(fragment,&DyyinREAccountKey) isEqual:_account]) continue;
        double mounted=[objc_getAssociatedObject(fragment,&DyyinREMountKey) doubleValue];
        if (mounted>newest || (mounted==newest && fragment==_fragment)) { found=fragment; newest=mounted; }
    }
    if (_fragment!=found) {
        if (![self modernSource]) { [self cancel:DyyinREReasonContext]; _models=@{}; _order=@[]; _selectedID=nil; [_conditionTexts removeAllObjects]; }
        _fragment=found;
    }
    _store=DyyinREModelValue(found,@"store");
    if (!_store) for (id store in _stores.allObjects) {
        if (![objc_getAssociatedObject(DyyinREModelValue(store,@"reaction"),&DyyinRERetiredKey) boolValue] &&
            [DyyinRERoomID(DyyinREModelValue(store,@"roomModel")) isEqual:_room] &&
            [objc_getAssociatedObject(store,&DyyinREAccountKey) isEqual:_account]) { _store=store; break; }
    }
}
- (BOOL)freshDiscovery {
    double age=CACurrentMediaTime()-[_discoverySnapshot[@"at"] doubleValue];
    return _discoverySnapshot && [_discoverySnapshot[@"room"] isEqual:_room] &&
        [_discoverySnapshot[@"account"] isEqual:_account] && age>=0 && age<=30;
}
- (BOOL)modernSource {
    return _manager && [_room isEqual:DyyinRERoomID(DyyinREModelValue(_manager,@"roomModel"))] &&
        [_account isEqual:objc_getAssociatedObject(_manager,&DyyinREAccountKey)] &&
        objc_getAssociatedObject(_manager,&DyyinREManagerSessionKey)!=nil;
}
- (BOOL)nativeEntranceAttached {
    if (![self canDiscover]) return NO;
    id owner=[self modernSource] ? _manager : _fragment;
    UIView *view=DyyinREModelValue(owner,@"smallRedEnvelopeView");
    if (![view isKindOfClass:UIView.class] || view.window!=_host.viewIfLoaded.window ||
        ![view isDescendantOfView:_host.viewIfLoaded]) return NO;
    if ([self modernSource]) {

        id item=DyyinREModelValue(owner,@"shortTouchItem");
        if (DyyinREModelValue(item,@"view")!=view) return NO;

        Class cellClass=NSClassFromString(@"IESLiveShortTouchActionCell");
        for (UIView *v=view.superview; v && v!=_host.viewIfLoaded; v=v.superview) {
            if (cellClass && [v isKindOfClass:cellClass]) {
                if (![v isKindOfClass:UITableViewCell.class] || DyyinREModelValue(v,@"item")!=item ||
                    ![view isDescendantOfView:((UITableViewCell *)v).contentView]) return NO;
                break;
            }
        }
    }
    return YES;
}
- (BOOL)nativeEntranceAvailable {
    if (![self nativeEntranceAttached]) return NO;
    id owner=[self modernSource] ? _manager : _fragment;
    UIView *view=DyyinREModelValue(owner,@"smallRedEnvelopeView");
    if (!DyyinREVisible(view,_host.viewIfLoaded)) return NO;
    Class cellClass=NSClassFromString(@"IESLiveShortTouchActionCell");
    for (UIView *v=view.superview; v && v!=_host.viewIfLoaded; v=v.superview) {
        if (cellClass && [v isKindOfClass:cellClass]) {
            UITableView *table=nil;
            for (UIView *parent=v.superview; parent && parent!=_host.viewIfLoaded; parent=parent.superview)
                if ([parent isKindOfClass:UITableView.class]) { table=(UITableView *)parent; break; }
            if (!table || ![table.visibleCells containsObject:(UITableViewCell *)v]) return NO;
            break;
        }
    }
    Class lynx=NSClassFromString(@"IESLiveRedEnvelopeLynxBaseView");
    if (lynx && [view isKindOfClass:lynx]) {
        UIView *content=DyyinREModelValue(view,@"hybridContainer");

        if (![content isKindOfClass:UIView.class] || !DyyinREVisible(content,view)) return NO;
    }
    return YES;
}
- (void)updateEntranceTouchObserver {
    id owner=[self modernSource] ? _manager : _fragment;
    UIView *view=[self nativeEntranceAttached] ? DyyinREModelValue(owner,@"smallRedEnvelopeView") : nil;
    if (_entranceTouchObserver.view==view) return;
    [_entranceTouchObserver.view removeGestureRecognizer:_entranceTouchObserver]; _entranceTouchObserver=nil;
    if (!view) return;
    DyyinREPanelTouchObserverV103 *observer=[DyyinREPanelTouchObserverV103 new];
    observer.cancelsTouchesInView=NO; observer.delaysTouchesBegan=NO; observer.delaysTouchesEnded=NO;
    __weak typeof(self) weakSelf=self; __weak UIView *weakView=view;
    observer.touched=^{
        DyyinRECoordinatorV103 *c=weakSelf;
        if (!c || c.callingOpen || c.entranceTouchObserver.view!=weakView || ![c nativeEntranceAttached]) return;
        id current=[c modernSource] ? c.manager : c.fragment;
        if (DyyinREModelValue(current,@"smallRedEnvelopeView")!=weakView) return;
        if ([c modernSource]) [c modernOpenedManually:current]; else [c manualOpen:current];
    };
    _entranceTouchObserver=observer; [view addGestureRecognizer:observer];
}
- (BOOL)currentBox:(NSString *)box {
    if (!box.length || !_models[box]) return NO;
    BOOL modern=[self modernSource];
    DyyinREPageState page=[_pageStates[box] integerValue];
    id info=DyyinREModelValue(_models[box],@"info");
    double now=CACurrentMediaTime(); NSDictionary *clock=_clockSamples[box];
    BOOL deadlineKnown=clock[@"deadline"]!=nil; double deadline=[clock[@"deadline"] doubleValue];
    BOOL terminal=_results[box]!=nil || page==DyyinREPageWon || page==DyyinREPageMissed || page==DyyinREPageEmpty ||
        [DyyinREModelFlag(info,@"isTimeOut") boolValue] || [DyyinREModelFlag(info,@"isConsumed") boolValue];
    for (size_t i=0;i<_ledger.count;i++) {
        DyyinREEntry *e=&_ledger.entries[i];
        if (DyyinREInContext(&_ledger,e) && !strcmp(e->box,box.UTF8String)) {
            if (e->reason==DyyinREReasonExpired) terminal=YES;
            if (e->deadlineSet && (e->drawClockKnown || !deadlineKnown)) { deadlineKnown=YES; deadline=e->deadline; }
        }
    }
    DyyinREAvailability a={.currentSource=![self baseGate],
        .currentMember=modern ? [_discoveredIDs containsObject:box] : [_liveIDs containsObject:box], .terminal=terminal,
        .now=now, .sampledAt=modern ? [_discoverySnapshot[@"at"] doubleValue] : now,
        .deadlineKnown=deadlineKnown, .deadline=deadline};
    return (!modern || [self freshDiscovery]) && DyyinRECurrentBox(a);
}
- (BOOL)boxAvailable:(NSString *)box {
    return [self currentBox:box] && [self nativeEntranceAvailable];
}
- (BOOL)leaseBoxAvailable:(DyyinRELeaseV103 *)lease {
    if (![self matches:lease] || ![self currentBox:lease.box] || ![self nativeEntranceAttached]) return NO;
    if ([self nativeEntranceAvailable]) return YES;

    UIView *view=lease.quiet.controller.viewIfLoaded;
    return lease.delivered && [lease.quiet ownsView:view];
}
- (void)entranceRemoved:(id)manager {
    if (!NSThread.isMainThread) { __weak id weakManager=manager; DyyinREMain(^{ [self entranceRemoved:weakManager]; }); return; }
    objc_setAssociatedObject(manager,&DyyinREManagerListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (manager==_manager) {

        [self clearDiscovery]; _discoveredIDs=[NSSet set];
        if (_lease && !_lease.submittedAt) { [self closeOwnedPanel]; _lease.cancelled=YES; DyyinREReleaseActiveForRefresh(&_ledger,CACurrentMediaTime()); }
        [self render];
    }
    [self queueRefresh];
}
- (void)nativeBoxChanged:(id)manager {
    if (!NSThread.isMainThread) {
        __weak id weakManager=manager;
        id session=manager ? objc_getAssociatedObject(manager,&DyyinREManagerSessionKey) : nil;
        DyyinREMain(^{
            id current=weakManager;
            if (current && session && session==objc_getAssociatedObject(current,&DyyinREManagerSessionKey)) [self nativeBoxChanged:current];
        }); return;
    }
    if (!manager || manager!=_manager || ![_room isEqual:DyyinRERoomID(DyyinREModelValue(manager,@"roomModel"))] ||
        ![_account isEqual:objc_getAssociatedObject(manager,&DyyinREAccountKey)] || ![self canDiscover]) return;
    _discoveryDirty=YES; _listFailures=0;
    _nextListFetch=DyyinREDiscoveryNextFetch(CACurrentMediaTime(),_listRequestedAt,0,YES);
    [self queueRefresh];
}
- (BOOL)authorizedBox:(NSString *)box {
    if (!box.length || !DyyinREAutomatic()) return NO;
    DyyinTaskTiming timing=DyyinTimingFor(@"redEnvelope");
    if (timing.mode==DyyinTaskImmediate) return YES;
    DyyinREEntry *entry=[self entryForBox:box];
    if (!entry) return NO;
    double now=CACurrentMediaTime();
    return DyyinTaskWait(timing,DyyinRERemaining(entry,now),_boundAt>0 ? now-_boundAt : -1)==0;
}
- (int)nextActionIndex:(double)now {
    int chosen=-1;
    for (size_t i=0;i<_ledger.count;i++) {
        DyyinREEntry *e=&_ledger.entries[i]; NSString *box=[NSString stringWithUTF8String:e->box];
        if (!DyyinREInContext(&_ledger,e) || !e->present || DyyinRETerminal(e->state) ||
            !DyyinRETimeReady(e,now) || e->opens>=DyyinRE_MAX_OPENS || now<e->nextOpenAt ||
            DyyinREHardVeto(e->proof.veto) || ![self authorizedBox:box] || !([self boxAvailable:box] || ([self roomQuietReady] && [self nativeEntranceAttached] && [self currentBox:box]))) continue;
        if (chosen<0 || e->deadline<_ledger.entries[chosen].deadline) chosen=(int)i;
    }
    return chosen;
}
- (id)modernPanelFor:(DyyinRELeaseV103 *)lease {
    if (!lease.modern || ![self matches:lease] || !lease.delivered || !lease.quiet) return nil;
    UIViewController *controller=lease.quiet.controller;
    if (![lease.quiet ownsView:controller.viewIfLoaded] ||
        !DyyinREBusinessPanel(controller,lease.room,lease.resultOnly ? [NSSet setWithArray:_models.allKeys] : _discoveredIDs)) return nil;
    lease.container=controller; _ownedPanel=controller; return controller;
}
- (void)modernOpenedManually:(id)manager {
    if (_callingOpen || !manager || manager!=_manager || ![self modernSource]) return;
    [self closeRoomQuiet]; _officialCandidate=nil; _officialTouchAt=CACurrentMediaTime(); _manualOpenUntil=_officialTouchAt+8;

    [self closeOwnedPanel]; DyyinREYieldForDetails(&_ledger,CACurrentMediaTime()); DyyinREQuietManualTakeover(); _lease.cancelled=YES;

    if (_fragment) objc_setAssociatedObject(_fragment,&DyyinRETicketKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)notifyResultForBox:(NSString *)box status:(NSString *)status {
    NSString *message=[status isEqual:@"won"] ? @"本次红包已中奖，可在参与记录中查看" :
        [status isEqual:@"missed"] ? @"本次红包未中奖" : [status isEqual:@"ended"] ? @"红包已抢光或已结束" : nil;
    if (!message || ![self canDiscover] || !DyyinBool(@"redEnvelope.notifyResult")) return;
    NSString *key=[NSString stringWithFormat:@"result/%@/%@/%@",_account,_room,box];
    if ([_notifiedSkips containsObject:key] || _notifiedSkips.count>=DyyinRE_CAPACITY*4) return;
    [_notifiedSkips addObject:key];
    NSUInteger visit=_visitGeneration; NSString *room=[_room copy], *account=[_account copy]; __weak typeof(self) weakSelf=self;
    DyyinEnqueueLiveToast([NSString stringWithFormat:@"%lu/%@",(unsigned long)visit,key],@"redEnvelopeResult",message,[status isEqual:@"won"],_host.viewIfLoaded.window,^BOOL {
        return weakSelf.visitGeneration==visit && DyyinBool(@"redEnvelope.notifyResult") && [weakSelf canDiscover] && [weakSelf.room isEqual:room] && [weakSelf.account isEqual:account];
    },nil);
}
- (void)notifyPaidParticipationForBox:(NSString *)box {
    if (!box.length || ![self canDiscover] || !DyyinBool(@"redEnvelope.notifyResult")) return;
    DyyinREEntry *entry=[self entryForBox:box]; NSDictionary *receipt=_results[box];
    BOOL verified=NO;
    NSString *message=DyyinRECostNotice(entry,receipt,&verified);
    if (!message) return;
    NSString *paid=[NSString stringWithFormat:@"paid/%@/%@/%@",_account,_room,box];
    NSString *key=verified ? paid : [@"price/" stringByAppendingString:paid];
    if ([_notifiedSkips containsObject:paid] || [_notifiedSkips containsObject:key] || _notifiedSkips.count>=DyyinRE_CAPACITY*5) return;
    [_notifiedSkips addObject:key];

    if (entry->participationConfirmed) {
        NSDictionary *counts=[self progressCounts];
        _lastProgressNotice=[NSString stringWithFormat:@"%@/%@",counts[@"grabbed"],counts[@"conditional"]];
    }
    NSUInteger visit=_visitGeneration; NSString *room=[_room copy], *account=[_account copy];
    __weak typeof(self) weakSelf=self;
    DyyinEnqueueLiveToast([NSString stringWithFormat:@"%lu/%@",(unsigned long)visit,key],@"redEnvelopePaid",message,YES,_host.viewIfLoaded.window,^BOOL {
        return (verified || ![weakSelf.notifiedSkips containsObject:paid]) && DyyinBool(@"redEnvelope.notifyResult") && weakSelf.visitGeneration==visit && [weakSelf canDiscover] &&
            [weakSelf.room isEqual:room] && [weakSelf.account isEqual:account];
    },nil);
}
- (void)rememberRecord:(NSString *)box status:(NSString *)status result:(NSDictionary *)result {
    if (!box.length || !status.length || !_account.length || !_room.length) return;
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    NSString *recordKey=[NSString stringWithFormat:@"%@/%@/%@",_account,_room,box];
    NSUInteger found=NSNotFound;
    for (NSUInteger i=0;i<_records.count;i++) {
        NSDictionary *record=_records[i];
        if ([record[@"account"] isEqual:_account] && [record[@"room"] isEqual:_room] && [record[@"box"] isEqual:box]) { found=i; break; }
    }
    NSDictionary *previous=found==NSNotFound ? _recordObservations[recordKey] : _records[found];
    id model=_models[box];
    NSString *title=DyyinREString(DyyinREModelValue(model,@"title"));
    if (!title.length) title=DyyinREString(DyyinREModelValue(DyyinREModelValue(model,@"meta"),@"titleDesc"));
    id roomModel=DyyinLiveRoomValue(_host,@"room");
    roomModel=DyyinLiveRoomValue(roomModel,@"roomModel") ?: roomModel;
    if (![DyyinRERoomID(roomModel) isEqual:_room]) roomModel=DyyinLiveRoomValue(_manager ?: _store,@"roomModel");
    NSString *roomTitle=DyyinREString(DyyinREModelValue(roomModel,@"title"));
    NSMutableDictionary *candidate=[NSMutableDictionary dictionaryWithDictionary:result ?: @{}];
    candidate[@"account"]=_account; candidate[@"room"]=_room; candidate[@"box"]=box; candidate[@"status"]=status;
    candidate[@"title"]=title.length ? title : previous[@"title"] ?: @"红包";
    candidate[@"roomTitle"]=roomTitle.length ? roomTitle : previous[@"roomTitle"] ?: @"直播间";
    if (_conditionTexts[box]) candidate[@"condition"]=_conditionTexts[box];
    NSDictionary *updated=DyyinREMergeRecord(previous,candidate,now);
    if (!updated || [updated isEqualToDictionary:previous]) return;

    if (_recordObservations.count>=DyyinRE_CAPACITY && !_recordObservations[recordKey]) [_recordObservations removeAllObjects];
    _recordObservations[recordKey]=updated;
    if (found!=NSNotFound) [_records removeObjectAtIndex:found];
    [_records insertObject:updated atIndex:0];
    _records=[DyyinRERecentRecords(_records,now) mutableCopy];
    [DyyinPreferences() setObject:[_records copy] forKey:@"redEnvelope.records"];
    [self notifyResultForBox:box status:updated[@"status"]];
}
- (DyyinREEntry *)entryForBox:(NSString *)box {
    if (!box.length) return NULL;
    for (size_t i=0;i<_ledger.count;i++) if (DyyinREInContext(&_ledger,&_ledger.entries[i]) &&
        !strcmp(_ledger.entries[i].box,box.UTF8String)) return &_ledger.entries[i];
    return NULL;
}
- (void)observePage:(DyyinREModernPageV103 *)page box:(NSString *)box {
    if (!box.length || !page.identified || !page.visible || !page.scan.complete || [self baseGate]) return;
    if (page.scan.conditionText.length && ![_conditionTexts[box] containsString:page.scan.conditionText])
        _conditionTexts[box]=page.scan.conditionText;
    DyyinREEntry *entry=[self entryForBox:box];
    BOOL sent=entry && entry->eventSent;
    double now=CACurrentMediaTime();
    NSUInteger claimMarkers=MAX(page.scan.targets.count,page.scan.labelCount);
    BOOL newlyConfirmed=DyyinREConfirmParticipation(entry,page.state,claimMarkers,now);
    if (!DyyinREPageStateIsDecisive(page.state,claimMarkers,sent) ||
        (page.state==DyyinREPageWaiting && (!entry || !entry->participationConfirmed))) return;
    _pageStates[box]=@(page.state);
    NSString *status=page.state==DyyinREPageWon ? @"won" : page.state==DyyinREPageMissed ? @"missed" : page.state==DyyinREPageEmpty ? @"ended" : @"pageWaiting";
    NSString *text=DyyinREPageStatusText(page.state);
    [self rememberRecord:box status:status result:@{@"statusText":text}];
    if (entry) {
        if (page.state==DyyinREPageWaiting) {
            if (!page.waitsForClaim && isfinite(page.countdown) && page.countdown>=0 && page.countdown<=86400) {
                double deadline=now+page.countdown;
                if (!entry->drawClockKnown || deadline<entry->deadline) entry->deadline=deadline;
                entry->drawClockKnown=entry->clockKnown=entry->deadlineSet=true;
                _clockSamples[box]=@{@"seconds":@(MAX(0,entry->deadline-now)),@"at":@(now),@"deadline":@(entry->deadline),@"drawClock":@YES};
            }
            entry->pageWaiting=true; entry->state=DyyinRESubmitted;
        } else {
            entry->pageWaiting=false;
            if (!entry->claims) { entry->state=DyyinRESkipped; entry->reason=DyyinREReasonExpired; }
        }
    }
    if (newlyConfirmed) { DyyinREHaptic(); [self notifyPaidParticipationForBox:box]; [self notifyProgress]; }
}
- (void)recordPage:(DyyinREModernPageV103 *)page lease:(DyyinRELeaseV103 *)lease {
    if ([self matches:lease]) [self observePage:page box:lease.box];
}
- (void)navigateResultPage:(DyyinREModernPageV103 *)page lease:(DyyinRELeaseV103 *)lease {
    id pager=DyyinREModelValue(page.swiper,@"pagerView");
    if (!lease.switchedPage && page.swiper && ![DyyinREModelFlag(pager,@"tracking") boolValue] &&
        ![DyyinREModelFlag(pager,@"dragging") boolValue] && ![DyyinREModelFlag(pager,@"decelerating") boolValue] &&
        DyyinRECan(page.swiper,@"setCurrentIndexWithoutAnimation:","v","q")) {
        lease.switchedPage=YES;
        ((void(*)(id,SEL,long long))objc_msgSend)(page.swiper,NSSelectorFromString(@"setCurrentIndexWithoutAnimation:"),(long long)page.index);
    }
}
- (DyyinREModernPageV103 *)readPageForLease:(DyyinRELeaseV103 *)lease view:(UIView *)view knownIDs:(NSSet *)ids {
    WKWebView *web=DyyinREFindWebView(view);
    if (!web) return DyyinREReadModernPage(view,lease.box,lease.room,ids,YES);
    double now=CACurrentMediaTime();
    DyyinREWebPageV103 *cached=lease.webPage;
    BOOL needsRead=!cached || cached.webView!=web || !cached.identified || !cached.complete ||
        now-lease.webPageAt>1.5 || lease.submittedAt>0;

    if (needsRead && !lease.webReadPending && now-lease.webReadAt>=.4 && [lease.quiet ownsView:web]) {
        lease.webReadPending=YES; lease.webReadAt=now;
        __weak typeof(self) weakSelf=self; __weak DyyinRELeaseV103 *weakLease=lease;
        DyyinREReadWebPage(web,lease.box,lease.room,^(DyyinREWebPageV103 *snapshot) {
            DyyinRELeaseV103 *current=weakLease; current.webReadPending=NO;
            DyyinRECoordinatorV103 *c=weakSelf;
            if (!c || !current || c.lease!=current || ![c matches:current] ||
                ![current.quiet ownsView:snapshot.webView]) { DyyinRECancelWebPage(snapshot); return; }
            current.webPage=snapshot; current.webPageAt=CACurrentMediaTime();
        });
    }
    DyyinREModernPageV103 *page=[DyyinREModernPageV103 new]; page.countdown=NAN;
    DyyinREWebPageV103 *snapshot=lease.webPage;
    if (!snapshot || snapshot.webView!=web || now-lease.webPageAt>1.5 || ![snapshot.box isEqual:lease.box] ||
        ![snapshot.room isEqual:lease.room] || ![lease.quiet ownsView:web]) return page;
    page.webPage=snapshot; page.card=web; page.identified=snapshot.identified;
    page.visible=YES; page.state=DyyinREReadPageState(snapshot.text);
    if (snapshot.errorText.length) page.state=DyyinREPageError;
    BOOL untilClaim=NO; page.countdown=DyyinREPageCountdown(snapshot.text,&untilClaim); page.waitsForClaim=untilClaim;
    DyyinREScanV103 *scan=[DyyinREScanV103 new]; scan.targets=[NSMutableArray new]; scan.complete=snapshot.complete;
    for (NSString *text in snapshot.texts) DyyinREVisibleLabel(scan,DyyinREText(text));
    DyyinREScanText(scan,snapshot.conditionText);
    if (snapshot.blocked && !scan.proof.veto) { DyyinREProof p=scan.proof; p.veto=DyyinREReasonUnknown; scan.proof=p; }
    if (snapshot.targets==1 && !snapshot.blocked) {
        DyyinRETargetV103 *target=[DyyinRETargetV103 new]; target.view=web; [scan.targets addObject:target];
    }
    DyyinREFinalizeScan(scan); page.scan=scan; return page;
}
- (void)notifySubmitted:(DyyinRELeaseV103 *)lease {
    if (![self matches:lease] || ![self canDiscover]) return;
    if (_visitIDs.count<DyyinRE_CAPACITY) [_visitIDs addObject:lease.box];
    [self rememberRecord:lease.box status:@"submitted" result:@{@"statusText":@"正在确认红包参与状态"}];
}
- (void)claimWebPage:(DyyinREModernPageV103 *)page lease:(DyyinRELeaseV103 *)lease {
    if ([self actionGate] || ![self matches:lease] || ![self leaseBoxAvailable:lease] || ![self authorizedBox:lease.box] ||
        page.webPage!=lease.webPage || !page.identified || !page.visible || !page.scan.complete || page.scan.failed ||
        page.webPage.blocked || page.webPage.targets!=1 || CACurrentMediaTime()-lease.webPageAt>1.5 ||
        ![lease.quiet ownsView:page.webPage.webView]) return;
    NSNumber *requirement=DyyinREModelFlag(_models[lease.box],@"rushCondition");
    if (requirement && requirement.doubleValue!=0 && !DyyinRETicketFree(page.scan) && !DyyinRELiveProof(page.scan).priceConfirmed) return;
    if (!lease.modern && ![self nativeReady:_models[lease.box]]) return;
    DyyinREProof modelProof=lease.modern ? DyyinREModernModelProof(_models[lease.box]) : DyyinREModelProof(_models[lease.box]);
    DyyinREProof proof=DyyinRECurrentProof(modelProof,page.scan);
    if (![self commitToken:lease.token proof:proof]) return;
    if (proof.priceConfirmed) { lease.paidCard=page.card; lease.paidWeb=page.webPage; }
    lease.submittedAt=CACurrentMediaTime();
    __weak typeof(self) weakSelf=self; __weak DyyinRELeaseV103 *weakLease=lease;
    DyyinREClaimWebPage(page.webPage,^(BOOL delivered) {
        DyyinRECoordinatorV103 *c=weakSelf; DyyinRELeaseV103 *current=weakLease;
        if (!c || !current || c.lease!=current || ![c matches:current]) return;
        if (delivered) { c->_ledger.entries[current.token.index].eventSent=true; DyyinRecordHook(@"红包运行 / 网页参与事件已投递",YES); [c notifySubmitted:current]; }
        else {
            [c rememberRecord:current.box status:@"submitted" result:@{@"statusText":@"本次抢红包未确认，可查看官方红包"}];
            [c finish:DyyinREReasonButton retry:NO];
        }
    });
}
- (BOOL)roomQuietReady {
    return _roomQuiet && !_roomQuiet.stopped && [_roomQuiet ownsView:_roomQuiet.controller.viewIfLoaded];
}
- (void)closeRoomQuiet {
    DyyinREQuietSessionV103 *quiet=_roomQuiet; _roomQuiet=nil; [quiet cancel];
}
- (BOOL)officialVisible {
    UIView *view=_officialController.viewIfLoaded;
    return _officialController && [_officialRoom isEqual:_room] && [_officialAccount isEqual:_account] &&
        view.window && view.window.windowScene==_host.viewIfLoaded.window.windowScene &&
        !_officialController.isBeingDismissed && !_officialController.isMovingFromParentViewController && DyyinREVisible(view,view.window);
}
- (void)officialContainer:(id)container {
    if (!NSThread.isMainThread || ![self canDiscover]) return;
    UIViewController *controller=DyyinREContainerController(container);
    if (!controller || (controller==_roomQuiet.controller || controller==_lease.quiet.controller) || !controller.viewIfLoaded.window ||
        controller.viewIfLoaded.window.windowScene!=_host.viewIfLoaded.window.windowScene) return;
    if (_officialController!=controller) {
        [self closeOwnedPanel]; [self closeRoomQuiet]; DyyinREYieldForDetails(&_ledger,CACurrentMediaTime()); _lease.cancelled=YES;
        _officialController=controller; _officialRoom=[_room copy]; _officialAccount=[_account copy]; _manualOpenUntil=0;
        _officialCandidate=nil; _officialTouchAt=CACurrentMediaTime();
        if (_ledger.visitPause==DyyinREReasonPanel) DyyinREResumeVisit(&_ledger);
        [self queueRefresh];
    }
}
- (void)officialTouch:(id)event {
    if (_dispatchingClaim || !NSThread.isMainThread || ![self canDiscover]) return;
    NSString *name=DyyinREString(DyyinREModelValue(event,@"eventName"));
    if (![@[@"tap",@"click"] containsObject:name]) return;
    id target=DyyinREModelValue(event,@"eventTarget"); UIView *view=DyyinREModelValue(target,@"view");
    if (![view isKindOfClass:UIView.class] || !view.window) return;

    if (![self officialVisible]) {
        UIResponder *cursor=view;
        for (NSUInteger i=0; cursor && i<48; i++,cursor=cursor.nextResponder)
            if ([cursor isKindOfClass:NSClassFromString(@"BDXPopupViewController")] && DyyinREBusinessPanel(cursor,_room,_discoveredIDs)) {
                [self officialContainer:cursor]; break;
            }
    }
    if (![self officialVisible] || ![view isDescendantOfView:_officialController.viewIfLoaded]) return;
    _officialTouchAt=CACurrentMediaTime(); _officialCandidate=nil;
    NSString *box=DyyinREManualClaimBox(target,name,[NSSet setWithArray:_models.allKeys]);
    if (!box) return;
    DyyinREEntry *entry=[self entryForBox:box];
    if (!entry || [self actionGate] || strcmp(_ledger.account,_account.UTF8String) || strcmp(_ledger.room,_room.UTF8String)) return;

    if (!_ledger.running && !DyyinREBind(&_ledger,_account.UTF8String,_room.UTF8String,NO,NO,YES,YES)) return;

    if (!DyyinREObserveUserClaim(&_ledger,(int)(entry-_ledger.entries),CACurrentMediaTime())) return;
    [_visitIDs addObject:box]; entry->waitingEvidenceSet=false;
    [self rememberRecord:box status:@"submitted" result:@{@"statusText":@"正在确认红包参与状态"}];
}
- (BOOL)driveOfficial {
    if (![self officialVisible]) { _officialController=nil; _officialCandidate=nil; return NO; }
    if ([self actionGate] || ![self modernSource]) return YES;
    NSSet *ids=[NSSet setWithArray:_models.allKeys]; UIView *view=_officialController.viewIfLoaded;
    NSString *box=DyyinREVisibleCardBox(view,ids); if (!box) return YES;
    DyyinREModernPageV103 *page=DyyinREReadModernPage(view,box,_room,ids,YES);
    if (!page.identified || !page.visible || !page.scan.complete || page.scan.failed || DyyinREPagerBusy(page)) { _officialCandidate=nil; return YES; }
    [self observePage:page box:box];
    DyyinREEntry *entry=[self entryForBox:box];
    if (!entry || entry->claims || DyyinRETerminal(entry->state) || ![_discoveredIDs containsObject:box] || ![self freshDiscovery]) return YES;
    DyyinREProof proof=DyyinRECurrentProof(DyyinREModernModelProof(_models[box]),page.scan);
    if (DyyinREHardVeto(proof.veto)) {
        entry->state=DyyinRESkipped; entry->reason=proof.veto;
        [self rememberRecord:box status:@"condition" result:@{@"statusText":DyyinREReasonText(proof.veto),@"reason":@(proof.veto)}];
        [self notifyProgress]; return YES;
    }
    NSNumber *requirement=DyyinREModelFlag(_models[box],@"rushCondition");
    if ((requirement && requirement.doubleValue!=0 && !proof.ticketFree && !proof.priceConfirmed) || DyyinREEligibility(proof)!=DyyinREReasonNone || page.scan.targets.count!=1 || page.waitsForClaim) return YES;
    DyyinRETargetV103 *target=page.scan.targets.firstObject; double now=CACurrentMediaTime();
    NSString *fingerprint=[NSString stringWithFormat:@"%@/%@/%@/%@",box,DyyinREModelFlag(target.lynxUI,@"signature"),DyyinREModelFlag(target.eventTarget,@"signature"),page.scan.conditionText ?: @""];
    if (![_officialCandidate isEqual:fingerprint]) { _officialCandidate=fingerprint; _officialCandidateAt=now; return YES; }
    if (now-_officialCandidateAt<.4 || now-_officialTouchAt<.7) return YES;
    int index=(int)(entry-_ledger.entries); DyyinREToken token;
    if (!DyyinREAcquire(&_ledger,index,now,&token)) return YES;
    DyyinREMarkInspecting(&_ledger,token);
    __weak typeof(self) weakSelf=self; __weak UIViewController *controller=_officialController;
    _dispatchingClaim=YES; BOOL delivered=NO;
    @try {
        delivered=DyyinREActivate(target,view,nil,^BOOL {
            DyyinRECoordinatorV103 *c=weakSelf;
            if (!c || c.officialController!=controller || ![c officialVisible] || [c actionGate]) return NO;
            DyyinREModernPageV103 *latest=DyyinREReadModernPage(view,box,c.room,ids,YES);
            if (!latest.identified || !latest.visible || !latest.scan.complete || latest.scan.failed || DyyinREPagerBusy(latest) ||
                latest.scan.visiblePrice!=page.scan.visiblePrice || latest.scan.targets.count!=1 || latest.scan.targets.firstObject.lynxUI!=target.lynxUI ||
                latest.scan.targets.firstObject.eventTarget!=target.eventTarget) return NO;
            NSNumber *requirement=DyyinREModelFlag(c.models[box],@"rushCondition");
            if (requirement && requirement.doubleValue!=0 && !DyyinRETicketFree(latest.scan) && !DyyinRELiveProof(latest.scan).priceConfirmed) return NO;
            DyyinREProof current=DyyinRECurrentProof(DyyinREModernModelProof(c.models[box]),latest.scan);
            return [c commitToken:token proof:current];
        });
    } @finally { _dispatchingClaim=NO; }
    if (delivered) {
        entry->eventSent=true; [_visitIDs addObject:box]; entry->waitingEvidenceSet=false;
        [self rememberRecord:box status:@"submitted" result:@{@"statusText":@"正在确认红包参与状态"}];
    }
    DyyinREFinish(&_ledger,token,delivered ? DyyinREReasonNone : DyyinREReasonButton,CACurrentMediaTime(),NO);
    _officialCandidate=nil; return YES;
}
- (void)observeQuietResult {
    if (![self roomQuietReady]) return;
    NSSet *ids=[NSSet setWithArray:_models.allKeys]; UIView *view=_roomQuiet.controller.viewIfLoaded;
    NSString *visible=DyyinREVisibleCardBox(view,ids);
    if (visible) [self observePage:DyyinREReadModernPage(view,visible,_room,ids,NO) box:visible];
    BOOL pending=NO; double now=CACurrentMediaTime();
    for (size_t i=0;i<_ledger.count;i++) {
        DyyinREEntry *e=&_ledger.entries[i]; if (!DyyinREInContext(&_ledger,e) || !e->claims) continue;
        NSString *box=[NSString stringWithUTF8String:e->box]; DyyinREPageState state=[_pageStates[box] integerValue];
        if (_results[box] || state==DyyinREPageWon || state==DyyinREPageMissed || state==DyyinREPageEmpty) continue;
        if (e->deadlineSet && now<=e->deadline+60) pending=YES;
    }
    if (!pending && now-_quietIdleAt>30) [self closeRoomQuiet];
}
- (BOOL)checkTicketForLease:(DyyinRELeaseV103 *)lease view:(UIView *)view page:(DyyinREModernPageV103 *)page {
    if (!lease.paidCard || lease.confirmedTicket || !view || [self actionGate] || ![self matches:lease] ||
        !DyyinBool(@"redEnvelope.allowOneDiamond") || ![lease.quiet ownsView:view] || ![self authorizedBox:lease.box] ||
        CACurrentMediaTime()-lease.submittedAt>5 || !page.identified || !page.visible || page.card!=lease.paidCard) return NO;
    DyyinREEntry *entry=[self entryForBox:lease.box];
    if (!entry || !entry->eventSent || entry->participationConfirmed || entry->claims!=1) return NO;
    if (lease.checkingTicket) return YES;
    DyyinRETargetV103 *target=DyyinRETicketTarget(view);
    if (target) {
        _dispatchingClaim=YES;
        @try {
            DyyinREActivate(target,view,lease.quiet,^BOOL {
                if (![self matches:lease] || [self actionGate] || lease.confirmedTicket || !DyyinBool(@"redEnvelope.allowOneDiamond")) return NO;
                lease.confirmedTicket=YES; return YES;
            });
        } @finally { _dispatchingClaim=NO; }
        return YES;
    }
    if (lease.paidWeb && [lease.quiet ownsView:lease.paidWeb.webView] && [page.webPage.documentToken isEqual:lease.paidWeb.documentToken]) {
        lease.checkingTicket=YES;
        __weak DyyinRELeaseV103 *weakLease=lease;
        DyyinREConfirmTicket(lease.paidWeb,^(BOOL sent) {
            DyyinRELeaseV103 *active=weakLease; active.checkingTicket=NO;
            if (sent) active.confirmedTicket=YES;
        });
    }
    return NO;
}
- (void)driveModern {
    double now=CACurrentMediaTime();
    if ([self driveOfficial]) return;
    if (_ledger.active<0) [self observeQuietResult];
    if (_lease && (![self matches:_lease] || (!_lease.submittedAt && !_lease.resultOnly && ![self leaseBoxAvailable:_lease]))) {

        [self closeOwnedPanel]; _lease.cancelled=YES;
        DyyinREReleaseActiveForRefresh(&_ledger,now);
    }
    if (![self freshDiscovery] && ![self roomQuietReady] && !((_lease.submittedAt>0 || _lease.resultOnly) && [self matches:_lease])) {
        if (_ledger.active>=0) {

            [self closeOwnedPanel]; _lease.cancelled=YES;
            DyyinREReleaseActiveForRefresh(&_ledger,now);
        }
        return;
    }
    if (_ledger.active>=0 && [self matches:_lease]) {
        DyyinRELeaseV103 *lease=_lease; DyyinREEntry *entry=&_ledger.entries[lease.token.index];
        if (lease.quiet.stopped) {
            if (!lease.submittedAt) lease.failureDetail=@"静默容器已停止，未投递参与事件";
            [self finish:lease.submittedAt>0 ? DyyinREReasonNone : DyyinREReasonPanel retry:NO]; return;
        }
        id panel=[self panelFor:lease]; UIView *view=DyyinREContainerView(panel);
        if ([DyyinREModelFlag(lease.quiet.controller,@"isContainerLoadFailed") boolValue]) {
            [self finish:DyyinREReasonPageError retry:NO]; return;
        }
        if (lease.resultOnly) {
            if (now-_ledger.openedAt>DyyinRE_OPEN_TIMEOUT) { [self finish:DyyinREReasonNone retry:NO]; return; }
            DyyinREModernPageV103 *page=[self readPageForLease:lease view:view knownIDs:[NSSet setWithArray:_models.allKeys]];
            if (page.state==DyyinREPageError) { [self finish:DyyinREReasonPageError retry:NO]; return; }
        if (!page.identified) return;
            if (!page.visible) { [self navigateResultPage:page lease:lease]; return; }
            if (!page.scan.complete) return;
            [self recordPage:page lease:lease];

            if (page.scan.targets.count || DyyinREPageStateIsDecisive(page.state,0,YES)) [self finish:DyyinREReasonNone retry:NO];
            return;
        }
        if (lease.submittedAt>0) {
            DyyinREModernPageV103 *page=[self readPageForLease:lease view:view knownIDs:_discoveredIDs];
            if (![self checkTicketForLease:lease view:view page:page]) [self recordPage:page lease:lease];
            if ((DyyinREPageStateIsDecisive(page.state,page.scan.targets.count,YES) && entry->participationConfirmed) || !view.window || now-lease.submittedAt>=5.0) [self finish:DyyinREReasonNone retry:NO];
            return;
        }
        if (DyyinRETerminal(entry->state)) { [self finish:entry->reason retry:NO]; return; }
        if (now<_ledger.openedAt || now-_ledger.openedAt>DyyinRE_OPEN_TIMEOUT) {

            DyyinRecordHook(panel ? @"红包运行 / 页面或按钮未能匹配" : @"红包运行 / 静默页面未就绪",NO);
            [self finish:panel ? DyyinREReasonButton : DyyinREReasonPanel retry:(panel && !lease.submittedAt && [self currentBox:lease.box] && entry->opens<DyyinRE_MAX_OPENS)]; return;
        }
        if (!panel) {  return; }
        DyyinREModernPageV103 *page=[self readPageForLease:lease view:view knownIDs:_discoveredIDs];
        lease.failureDetail=page.issue;

        if (page.state==DyyinREPageError) { [self finish:DyyinREReasonPageError retry:NO]; return; }
        if (!page.identified) return;
        if (!page.visible) {
            id pager=DyyinREModelValue(page.swiper,@"pagerView");
            if (!lease.switchedPage && page.swiper && ![DyyinREModelFlag(pager,@"tracking") boolValue] &&
                ![DyyinREModelFlag(pager,@"dragging") boolValue] && ![DyyinREModelFlag(pager,@"decelerating") boolValue] &&
                DyyinRECan(page.swiper,@"setCurrentIndexWithoutAnimation:","v","q")) {
                lease.switchedPage=YES;
                ((void(*)(id,SEL,long long))objc_msgSend)(page.swiper,NSSelectorFromString(@"setCurrentIndexWithoutAnimation:"),(long long)page.index);
            }
            return;
        }
        if (page.state==DyyinREPageError) { [self finish:DyyinREReasonPageError retry:NO]; return; }
        [self recordPage:page lease:lease];
        if (DyyinREPageStateIsDecisive(page.state,page.scan.targets.count,NO)) { [self finish:DyyinREReasonNone retry:NO]; return; }
        if (!page.scan.complete) return;
        DyyinREReason denied=DyyinRECurrentProof(entry->proof,page.scan).veto;
        if (DyyinREHardVeto(denied)) { [self finish:denied retry:NO]; return; }
        if (page.waitsForClaim && !page.scan.targets.count && isfinite(page.countdown)) {
            if (DyyinREDeferUntilClaim(&_ledger,lease.token,page.countdown,now)) {
                _clockSamples[lease.box]=@{@"seconds":@(page.countdown),@"at":@(now),@"deadline":@(now+page.countdown)};

                [self closeOwnedPanel]; lease.cancelled=YES;
            }
            return;
        }
        NSNumber *requirement=DyyinREModelFlag(_models[lease.box],@"rushCondition");
        if (requirement && requirement.doubleValue!=0 && !DyyinRETicketFree(page.scan) && !page.scan.conditionText.length) {
            lease.failureDetail=@"红包参与条件尚未完整显示"; return;
        }
        if (denied && !lease.failureDetail.length) lease.failureDetail=DyyinREReasonText(denied);
        if (DyyinBool(@"redEnvelope.allowOneDiamond") &&
            (entry->proof.oneDiamond || page.scan.proof.oneDiamond || page.scan.proof.requiresPrice) && !DyyinRETicketFree(page.scan) && !DyyinRELiveProof(page.scan).priceConfirmed) {
            lease.failureDetail=page.scan.visiblePrice ? @"已识别 1 钻，未匹配唯一可用的抢按钮" : @"当前红包尚未显示可核实的 1 钻标价";
            return;
        }
        if (denied || page.scan.targets.count!=1) return;
        NSString *fingerprint=page.webPage ? page.webPage.fingerprint : [NSString stringWithFormat:@"%p/%p/%p/%@/%u",page.card,page.scan.targets.firstObject.lynxUI,page.scan.targets.firstObject.eventTarget,page.scan.conditionText ?: @"",(unsigned)page.scan.proof.veto];
        if (![lease.candidateFingerprint isEqual:fingerprint]) { lease.candidateFingerprint=fingerprint; lease.candidateAt=now; return; }
        if (now-lease.candidateAt<0.4) return;
        DyyinREMarkInspecting(&_ledger,lease.token);
        if (page.webPage) { [self claimWebPage:page lease:lease]; return; }
        DyyinRETargetV103 *target=page.scan.targets.firstObject;
        __weak typeof(self) weakSelf=self;
        BOOL activated=NO; _dispatchingClaim=YES;
        @try { activated=DyyinREActivate(target,view,lease.quiet,^BOOL {
            DyyinRECoordinatorV103 *c=weakSelf;
            if (!c || [c actionGate] || ![c matches:lease] || [c panelFor:lease]!=panel ||
                ![c leaseBoxAvailable:lease] || ![c authorizedBox:lease.box]) return NO;
            DyyinREModernPageV103 *latest=DyyinREReadModernPage(view,lease.box,lease.room,c.discoveredIDs,YES);
            if (!latest.identified || !latest.visible || !latest.scan.complete || latest.scan.failed || DyyinREPageStateIsDecisive(latest.state,latest.scan.targets.count,NO) ||
                latest.card!=page.card || latest.scan.visiblePrice!=page.scan.visiblePrice || latest.scan.targets.count!=1 || latest.scan.targets.firstObject.lynxUI!=target.lynxUI || latest.scan.targets.firstObject.eventTarget!=target.eventTarget ||
                latest.scan.targets.firstObject.view!=target.view) return NO;
            NSNumber *currentRequirement=DyyinREModelFlag(c.models[lease.box],@"rushCondition");
            if (currentRequirement && currentRequirement.doubleValue!=0 && !DyyinRETicketFree(latest.scan) && !DyyinRELiveProof(latest.scan).priceConfirmed) return NO;
            DyyinREProof proof=DyyinRECurrentProof(DyyinREModernModelProof(c.models[lease.box]),latest.scan);
            if (![c commitToken:lease.token proof:proof]) return NO;
            if (proof.priceConfirmed) lease.paidCard=latest.card;
            lease.submittedAt=CACurrentMediaTime(); return YES;
        }); } @finally { _dispatchingClaim=NO; }
        if (!activated && !lease.submittedAt) lease.failureDetail=@"抢按钮的点击事件未通过校验，本次未自动参与";
        if (activated) {

            entry->eventSent=true;
            DyyinRecordHook(@"红包运行 / 官方参与事件已投递",YES);
            [self notifySubmitted:lease];
        }
        return;
    }
    if (![self modernSource] || ![self noOtherPanel] || DyyinREQuietBusinessOpening(_manager)) return;
    int index=[self nextActionIndex:now]; BOOL resultOnly=NO;
    if (index<0 && ([self roomQuietReady] || [self nativeEntranceAvailable])) for (size_t i=0;i<_ledger.count;i++) {
        DyyinREEntry *candidate=&_ledger.entries[i]; NSString *box=[NSString stringWithUTF8String:candidate->box];
        DyyinREPageState state=[_pageStates[box] integerValue];
        if ((!([self roomQuietReady] || [self boxAvailable:box])) || !DyyinREInContext(&_ledger,candidate) || !candidate->claims || !candidate->deadlineSet ||
            candidate->resultChecks>=2 || now<candidate->deadline+2 || now<candidate->nextResultAt || _results[box] ||
            state==DyyinREPageWon || state==DyyinREPageMissed || state==DyyinREPageEmpty) continue;
        index=(int)i; resultOnly=YES; break;
    }
    if (index<0) return;
    DyyinREEntry *entry=&_ledger.entries[index];
    if (!entry->inspectAnyTime || (!([self roomQuietReady] || [self nativeEntranceAvailable])) || !DyyinRECan(_manager,@"openGrabLuckyBoxView","v","")) return;
    NSString *box=[NSString stringWithUTF8String:entry->box];
    NSDictionary *remaining=nil; NSArray *models=nil;
    if (!([self roomQuietReady] && [_roomQuiet.seedBoxIDs containsObject:box])) {
        models=[self quietSeedModelsForBox:box remaining:&remaining];
        if (!models.count) return;
    }
    if ([self roomQuietReady] && ![_roomQuiet.seedBoxIDs containsObject:box]) {
        [self closeRoomQuiet];

        if (DyyinREQuietBusinessOpening(_manager)) return;
    }
    DyyinREToken token;
    if (resultOnly ? !DyyinREAcquireResultCheck(&_ledger,index,now,&token) : !DyyinREAcquire(&_ledger,index,now,&token)) return;
    DyyinRELeaseV103 *lease=[DyyinRELeaseV103 new]; lease.modern=YES; lease.token=token; lease.resultOnly=resultOnly;
    lease.account=_account; lease.room=_room; lease.box=[NSString stringWithUTF8String:entry->box]; lease.manager=_manager;
    lease.managerSession=objc_getAssociatedObject(_manager,&DyyinREManagerSessionKey);
    _lease=lease; lease.delivered=YES;

    __weak typeof(self) weakSelf=self;
    if ([self roomQuietReady]) lease.quiet=_roomQuiet;
    else {
        [self closeRoomQuiet];
        NSString *room=[_room copy], *account=[_account copy]; NSUInteger visit=_visitGeneration;
        __weak id manager=_manager; id sourceSession=lease.managerSession;
        _roomQuiet=[DyyinREQuietSessionV103 beginWithHost:_host room:_room valid:^BOOL {
            DyyinRECoordinatorV103 *c=weakSelf;
            return c && DyyinREAutomatic() && ![c baseGate] && c.visitGeneration==visit &&
                [c.room isEqual:room] && [c.account isEqual:account] && c.manager==manager &&
                sourceSession==objc_getAssociatedObject(manager,&DyyinREManagerSessionKey);
        }];
        _roomQuiet.manualValidation=^BOOL {
            DyyinRECoordinatorV103 *c=weakSelf;
            return c && c.hostActive && c.appActive && c.visitGeneration==visit && DyyinREHostVisible(c.host) &&
                DyyinLiveToolsOwnerIsCurrent(c.host,room) && [c.room isEqual:room] && [c.account isEqual:account] &&
                [account isEqual:DyyinREID(DyyinCurrentAccountID())] && c.manager==manager &&
                sourceSession==objc_getAssociatedObject(manager,&DyyinREManagerSessionKey);
        };
        lease.quiet=_roomQuiet;
    }
    if (!lease.quiet || !DyyinREQuietModernRouteReady()) {
        lease.failureDetail=@"当前版本静默路由未就绪";
        [self finish:DyyinREReasonPanel retry:NO]; return;
    }
    if (lease.quiet.controller) return;
    _callingOpen=YES;
    @try {
        if (![self actionGate] && [self matches:lease]) {
            if (!models.count || ![lease.quiet openModernWithManager:lease.manager models:models remaining:remaining]) {
                lease.failureDetail=models.count ? @"当前红包静默页面暂不可用，可手动查看官方红包" : @"当前红包不在本房新鲜列表中";
                [self finish:DyyinREReasonPanel retry:NO];
            }
        }
    } @finally { _callingOpen=NO; }
}

- (DyyinREReason)baseGate {
    if (DyyinREAnonymous()) return DyyinREReasonAnonymous;
    if (DyyinLiveIdentityBlocksAutomation()) return DyyinREReasonIdentity;
    if (atomic_load(&DyyinREStopped)) return DyyinREReasonStopped;
    if (!DyyinBool(@"redEnvelope.enabled")) return DyyinREReasonDisabled;
    if (!_appActive || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return DyyinREReasonBackground;
    BOOL legacy=_fragment && [_room isEqual:DyyinREFragmentRoom(_fragment)] &&
        [_account isEqual:objc_getAssociatedObject(_fragment,&DyyinREAccountKey)] &&
        ![objc_getAssociatedObject(_fragment,&DyyinRERetiredKey) boolValue];
    if (!_hostActive || !DyyinREHostVisible(_host) || ![_room isEqual:DyyinREHostRoom(_host)] ||
        ![_account isEqual:DyyinREID(DyyinCurrentAccountID())] || (!legacy && ![self modernSource])) return DyyinREReasonContext;
    return DyyinREReasonNone;
}
- (DyyinREReason)actionGate {
    DyyinREReason reason=[self baseGate];
    return reason ?: _ledger.visitPause ?: ((DyyinREAutomatic()) ? DyyinREReasonNone : DyyinREReasonDisabled);
}
- (BOOL)matches:(DyyinRELeaseV103 *)lease {
    BOOL source=lease.modern ? lease.manager==_manager && [self modernSource] &&
        lease.managerSession==objc_getAssociatedObject(_manager,&DyyinREManagerSessionKey) : lease.fragment==_fragment;
    return lease && !lease.cancelled && source && [lease.account isEqual:_account] && [lease.room isEqual:_room] &&
        DyyinRETokenValid(&_ledger,lease.token);
}
- (id)panelFor:(DyyinRELeaseV103 *)lease {
    if (lease.modern) return [self modernPanelFor:lease];
    if (!lease.quiet || lease.quiet.stopped) return nil;
    id fragment=lease.fragment;
    if (!lease.delivered || !fragment || ![lease.room isEqual:DyyinREFragmentRoom(fragment)] ||
        ![lease.account isEqual:objc_getAssociatedObject(fragment,&DyyinREAccountKey)] ||
        ![lease.box isEqual:DyyinREBoxID(DyyinREModelValue(fragment,@"currentLynxShowingBoxData"))] ||
        ![lease.box isEqual:DyyinREBoxID(DyyinREModelValue(DyyinREModelValue(fragment,@"store"),@"currentShowingRedEnvelope"))]) return nil;
    UIWindow *window=_host.isViewLoaded ? _host.view.window : nil; if (!window) return nil;
    id captured=lease.container ?: lease.quiet.controller; UIView *view=DyyinREContainerView(captured);
    if (![lease.quiet ownsView:view]) return nil;
    if (DyyinREModelValue(captured,@"delegate")==fragment && view.window==window && DyyinREVisible(view,window)) return captured;
    UIViewController *found=nil;
    for (UIViewController *vc in DyyinREControllers(window)) {
        if (![lease.quiet ownsView:vc.viewIfLoaded] || DyyinREModelValue(vc,@"delegate")!=fragment || !vc.isViewLoaded || vc.view.window!=window || !DyyinREVisible(vc.view,window)) continue;
        if (found) return nil; found=vc;
    }
    return found;
}
- (void)closeOwnedPanel {
    if (_lease.paidWeb && _lease.paidWeb!=_lease.webPage) DyyinRECancelWebPage(_lease.paidWeb);

    DyyinRECancelWebPage(_lease.webPage); _lease.webPage=nil;
    if (_lease.quiet) {
        if (_lease.quiet==_roomQuiet) _roomQuiet=nil;
        [_lease.quiet cancel]; _lease.container=nil; _ownedPanel=nil;
        return;
    }
    [_lease.touchObserver.view removeGestureRecognizer:_lease.touchObserver]; _lease.touchObserver=nil;
    id panel=_ownedPanel ?: [self panelFor:_lease];
    if (!panel) return;
    UIView *view=DyyinREContainerView(panel);
    if (!view.window) { _ownedPanel=nil; return; }
    _ownedPanel=panel;
    UIViewController *controller=DyyinREContainerController(panel);
    if (controller.presentedViewController && _lease.modern) {
        _ownedPanel=nil; _lease.container=nil; return;
    }

    BOOL own=_lease.modern ? _lease.container==panel && _ownedPanel==panel : [self panelFor:_lease]==panel;
    if (_lease.modern && own && controller && !_retiringPanel &&
        DyyinRECan(controller,@"dismissWithAnimated:completion:","v","B@")) {
        _retiringPanel=YES;
        @try { ((void(*)(id,SEL,BOOL,id))objc_msgSend)(controller,NSSelectorFromString(@"dismissWithAnimated:completion:"),NO,nil); }
        @finally { _retiringPanel=NO; if (_ownedPanel==panel) _ownedPanel=nil; }
        return;
    }
    if (_retiringPanel || !own || !controller || controller.presentedViewController ||
        !controller.presentingViewController || controller.presentingViewController.presentedViewController!=controller) return;
    _retiringPanel=YES;
    [controller dismissViewControllerAnimated:NO completion:^{ self.retiringPanel=NO;
        if (self.ownedPanel==panel) self.ownedPanel=nil; }];
}
- (void)cancel:(DyyinREReason)reason {
    [self closeRoomQuiet];
    _lease.exitReason=reason;
    if (_ledger.running || _ledger.active>=0 || _ledger.stopReason!=reason) DyyinRECancel(&_ledger,reason);
    [self closeOwnedPanel]; _lease.cancelled=YES;
    _status=DyyinREReasonText(reason);
}
- (void)refresh {
    if (!NSThread.isMainThread) { DyyinREMain(^{ [self refresh]; }); return; }
    if (_appActive && !_hostActive && DyyinBool(@"redEnvelope.enabled") && !DyyinREAnonymous()) [self discoverHost];
    if (_appActive && _hostActive && DyyinBool(@"redEnvelope.enabled") && !DyyinREAnonymous() && !atomic_load(&DyyinREStopped)) {
        if (!_timer) { _timer=[NSTimer timerWithTimeInterval:0.5 target:self selector:@selector(timerFired:) userInfo:nil repeats:YES];
            [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes]; }
    } else { [_timer invalidate]; _timer=nil; }
    [self tick];
}
- (void)timerFired:(NSTimer *)timer { [self tick]; }
- (NSDictionary *)progressCounts {
    NSUInteger grabbed=0, conditional=0;
    for (NSString *box in _visitIDs) {
        DyyinREEntry *entry=NULL;
        for (size_t i=0;i<_ledger.count;i++) if (DyyinREInContext(&_ledger,&_ledger.entries[i]) &&
            !strcmp(_ledger.entries[i].box,box.UTF8String)) { entry=&_ledger.entries[i]; break; }
        if (entry && entry->eventSent && entry->participationConfirmed) { grabbed++; continue; }
        DyyinREProof proof=[self modernSource] ? DyyinREModernModelProof(_models[box]) : DyyinREModelProof(_models[box]);
        proof=DyyinREMergeProof(proof,DyyinREReadText([_conditionTexts[box] UTF8String],true));
        proof=DyyinREInspectPrice(proof,DyyinBool(@"redEnvelope.allowOneDiamond"));
        DyyinREReason reason=entry && DyyinREHardVeto(entry->reason) ? entry->reason : proof.veto;
        if (DyyinREHardVeto(reason)) conditional++;
    }
    return @{@"grabbed":@(grabbed),@"total":@(_visitIDs.count),@"conditional":@(conditional)};
}
- (NSString *)progressText {
    NSDictionary *counts=[self progressCounts];
    return DyyinREProgressText([counts[@"grabbed"] unsignedIntegerValue],[counts[@"total"] unsignedIntegerValue],[counts[@"conditional"] unsignedIntegerValue]);
}
- (void)notifyProgress {
    if (![self canDiscover] || !DyyinBool(@"redEnvelope.notifyResult")) return;
    NSDictionary *counts=[self progressCounts];
    if (![counts[@"grabbed"] unsignedIntegerValue] && ![counts[@"conditional"] unsignedIntegerValue]) return;
    NSString *fingerprint=[NSString stringWithFormat:@"%@/%@",counts[@"grabbed"],counts[@"conditional"]];
    if ([fingerprint isEqual:_lastProgressNotice]) return;
    NSString *room=[_room copy], *account=[_account copy], *message=[self progressText]; NSUInteger visit=_visitGeneration;
    _lastProgressNotice=fingerprint;
    __weak typeof(self) weakSelf=self;
    DyyinEnqueueLiveToast([NSString stringWithFormat:@"%lu/%@/%@/%@",(unsigned long)visit,account,room,fingerprint],@"redEnvelopeProgress",message,[counts[@"grabbed"] unsignedIntegerValue]>0,_host.viewIfLoaded.window,^BOOL {
        return DyyinBool(@"redEnvelope.notifyResult") && weakSelf.visitGeneration==visit && [weakSelf canDiscover] && [weakSelf.room isEqual:room] && [weakSelf.account isEqual:account];
    },nil);
}
- (void)readSnapshot:(BOOL)record {
    BOOL useModern=[self modernSource];
    _snapshotIssue=nil; id store=useModern ? nil : _store;
    id values=DyyinREModelValue(DyyinREModelValue(store,@"redEnvelopeQueue"),@"allValues");
    NSMutableArray *list=[NSMutableArray array];
    NSMutableSet *discovered=[NSMutableSet new];
    if ([self freshDiscovery]) {
        NSArray *discovery=_discoverySnapshot[@"models"];
        [list addObjectsFromArray:discovery];
        for (id model in discovery) { NSString *box=DyyinREBoxID(model); if (box) [discovered addObject:box]; }
    }
    _discoveredIDs=discovered;
    NSDictionary *snapshot=store ? objc_getAssociatedObject(store,&DyyinREListKey) : nil;
    BOOL fresh=[snapshot[@"room"] isEqual:_room] && [snapshot[@"account"] isEqual:_account] &&
        CACurrentMediaTime()-[snapshot[@"time"] doubleValue]<15;
    if (fresh) { [list removeAllObjects]; [list addObjectsFromArray:snapshot[@"models"]]; }
    NSMutableSet *nativeIDs=[NSMutableSet new];
    if ([values isKindOfClass:NSArray.class] && [values count]<=DyyinRE_CAPACITY) for (id model in values) {
        NSString *box=DyyinREBoxID(model); if (box) [nativeIDs addObject:box];
    }
    if ([values isKindOfClass:NSArray.class] && [values count]<=DyyinRE_CAPACITY) [list addObjectsFromArray:values];
    else if (!useModern) _snapshotIssue=@"正在读取红包列表";
    for (NSString *key in @[@"currentShowingSmallRedEnvelope",@"currentShowingRedEnvelope"]) {
        id model=DyyinREModelValue(store,key); if (model) { [list addObject:model]; NSString *box=DyyinREBoxID(model); if (box) [nativeIDs addObject:box]; }
    }
    id current=useModern ? nil : DyyinREModelValue(_fragment,@"currentLynxShowingBoxData"); if (current) { [list addObject:current]; NSString *box=DyyinREBoxID(current); if (box) [nativeIDs addObject:box]; }
    _liveIDs=nativeIDs;
    NSDictionary *models=DyyinREMergeModels(list);
    for (NSString *box in models) {
        NSString *condition=DyyinREModelConditionText(models[box]);
        if (condition.length && ![_conditionTexts[box] containsString:condition])
            _conditionTexts[box]=_conditionTexts[box].length ? [_conditionTexts[box] stringByAppendingFormat:@"；%@",condition] : condition;
    }
    for (NSString *box in models) if (_history[box] || _history.count<DyyinRE_CAPACITY) _history[box]=models[box];

    id nativeResults=DyyinREModelValue(store,@"resultArray");
    if ([nativeResults isKindOfClass:NSArray.class] && [nativeResults count]<=DyyinRE_CAPACITY) for (id result in nativeResults) {
        NSDictionary *receipt=DyyinREReadResult(result) ?: DyyinREReadResult(DyyinREModelValue(DyyinREModelValue(result,@"info"),@"resultData")); NSString *box=receipt[@"box"];
        if (box && (_results[box] || _results.count<DyyinRE_CAPACITY) &&
            (receipt[@"consumedDiamondCount"] || !_results[box][@"consumedDiamondCount"])) _results[box]=receipt;
    }
    for (NSString *box in models) {
        NSDictionary *receipt=DyyinREReadResult(DyyinREModelValue(DyyinREModelValue(models[box],@"info"),@"resultData"));
        if ([receipt[@"box"] isEqual:box] && (receipt[@"consumedDiamondCount"] || !_results[box][@"consumedDiamondCount"])) _results[box]=receipt;
    }
    models=[_history copy];

    if (models.count) _snapshotIssue=nil;
    if (useModern && ![self freshDiscovery]) _snapshotIssue=_listIssue ?: @"正在更新当前直播间的红包列表";
    NSMutableArray *order=[NSMutableArray new]; for (NSString *box in _order) if (models[box]) [order addObject:box];
    for (NSString *box in [[models allKeys] sortedArrayUsingSelector:@selector(compare:)]) if (![order containsObject:box]) [order addObject:box];
    _models=models; _order=order; if (!_selectedID || !models[_selectedID]) _selectedID=order.firstObject;
    if ([self nativeEntranceAvailable]) for (NSString *box in order) {
        if (_visitIDs.count<DyyinRE_CAPACITY && [self currentBox:box]) [_visitIDs addObject:box];
    }
    if (!record || (useModern && ![self freshDiscovery])) return;
    double now=CACurrentMediaTime(); DyyinREBeginSnapshot(&_ledger);
    for (NSString *box in order) {
        BOOL modern=useModern && [discovered containsObject:box];
        if (useModern ? !modern : ![nativeIDs containsObject:box]) continue;
        if (![self currentBox:box]) continue;
        id model=models[box], info=DyyinREModelValue(model,@"info");
        if (!modern && DyyinRECan(store,@"calculateRemainTime:","v","@"))
            ((void(*)(id,SEL,id))objc_msgSend)(store,NSSelectorFromString(@"calculateRemainTime:"),model);
        BOOL knownReceived=NO, knownTimeout=NO, knownConsumed=NO;
        BOOL received=DyyinREBoolValue(info,@"isGrabed",&knownReceived);
        BOOL expired=DyyinREBoolValue(info,@"isTimeOut",&knownTimeout);
        BOOL consumed=DyyinREBoolValue(info,@"isConsumed",&knownConsumed);
        DyyinREProof proof=modern ? DyyinREModernModelProof(model) : DyyinREModelProof(model);
        if (_conditionTexts[box].length) proof=DyyinREMergeProof(proof,DyyinREReadText([_conditionTexts[box] UTF8String],true));
        proof=DyyinREInspectPrice(proof,DyyinBool(@"redEnvelope.allowOneDiamond"));
        if (!modern && (!knownReceived || !knownTimeout || !knownConsumed) && !DyyinREHardVeto(proof.veto)) proof.veto=DyyinREReasonUnknown;
        int index=DyyinREObserve(&_ledger,box.UTF8String,modern ? [self remainingForModel:model] : DyyinRESeconds(model),now,proof,
            (!modern && received) || _results[box]!=nil,expired||consumed);
        if (index<0) _snapshotIssue=DyyinREReasonText(DyyinREReasonLimit);
        else { BOOL known=NO;
            if (!_ledger.entries[index].opens && _ledger.entries[index].nextOpenAt==0) {
                double delay=DyyinNumber(@"redEnvelope.delay");
                _ledger.entries[index].nextOpenAt=now+(isfinite(delay) ? MAX(0,MIN(5,delay)) : 1.2);
            }
            _ledger.entries[index].inspectAnyTime=modern;
            _ledger.entries[index].joinBeforeDraw=modern || (DyyinREBoolValue(info,@"isLucky",&known) && known); }
    }
    if (_lease.modern && _ledger.active>=0 && (_lease.submittedAt>0 || _lease.resultOnly)) _ledger.entries[_ledger.active].present=true;

    DyyinREEndSnapshot(&_ledger);
    if (DyyinREAutomatic() || _results.count) {
        for (NSString *box in order) {
            NSDictionary *receipt=_results[box];
            if (receipt) {
                NSString *status=[receipt[@"succeed"] boolValue] ? @"won" : @"result";
                NSString *text=receipt[@"text"];
                NSMutableDictionary *result=[receipt mutableCopy];
                result[@"statusText"]=[receipt[@"succeed"] boolValue] ? @"官方结果显示已中奖" :
                    (text.length ? text : @"官方结果显示本次未领取到");
                [self rememberRecord:box status:status result:result];
                continue;
            }
            DyyinREPageState page=[_pageStates[box] integerValue];
            if (page==DyyinREPageWon) { [self rememberRecord:box status:@"won" result:@{@"statusText":DyyinREPageStatusText(page)}]; continue; }
            if (page==DyyinREPageMissed) { [self rememberRecord:box status:@"missed" result:@{@"statusText":DyyinREPageStatusText(page)}]; continue; }
            if (page==DyyinREPageEmpty) { [self rememberRecord:box status:@"ended" result:@{@"statusText":DyyinREPageStatusText(page)}]; continue; }
            DyyinREEntry *entry=NULL;
            for (size_t i=0;i<_ledger.count;i++) if (!strcmp(_ledger.entries[i].box,box.UTF8String) &&
                !strcmp(_ledger.entries[i].account,_account.UTF8String) && !strcmp(_ledger.entries[i].room,_room.UTF8String)) { entry=&_ledger.entries[i]; break; }
            DyyinREProof proof=useModern ? DyyinREModernModelProof(models[box]) : DyyinREModelProof(models[box]);
            if (_conditionTexts[box].length) proof=DyyinREMergeProof(proof,DyyinREReadText([_conditionTexts[box] UTF8String],true));
            proof=DyyinREInspectPrice(proof,DyyinBool(@"redEnvelope.allowOneDiamond"));
            if (proof.veto==DyyinREReasonFans || proof.veto==DyyinREReasonPaid || proof.veto==DyyinREReasonFollow || proof.veto==DyyinREReasonTask) {
                [self rememberRecord:box status:@"condition" result:@{@"statusText":DyyinREReasonText(proof.veto),@"reason":@(proof.veto)}]; continue;
            }
            if (entry && (entry->claims || entry->state==DyyinRESubmitted || entry->state==DyyinREReceived)) {
                [self rememberRecord:box status:@"submitted" result:@{@"statusText":entry->participationConfirmed ? @"已抢 · 等待开奖" : @"参与状态未确认，可查看官方红包"}];
            } else if (entry && DyyinRETerminal(entry->state) && entry->reason!=DyyinREReasonNone) {
                [self rememberRecord:box status:@"skipped" result:@{@"statusText":_failureDetails[box] ?: DyyinREReasonText(entry->reason),@"reason":@(entry->reason)}];
            } else if (entry) {
                [self rememberRecord:box status:@"waiting" result:@{@"statusText":entry->joinBeforeDraw ? @"等待参与开奖" : @"等待官方领取时间"}];
            }
        }
    }
}
- (BOOL)nativeReady:(id)model {
    BOOL available=[self boxAvailable:_lease.box] || [self leaseBoxAvailable:_lease];
    if ([self actionGate] || ![self authorizedBox:_lease.box] || !model || !available || ![DyyinREBoxID(model) isEqual:_lease.box] ||
        DyyinREHardVeto(DyyinREInspectPrice(DyyinREModelProof(model),DyyinBool(@"redEnvelope.allowOneDiamond")).veto)) return NO;
    id store=DyyinREModelValue(_fragment,@"store");
    if (!DyyinRECan(store,@"calculateRemainTime:","v","@")) return NO;
    ((void(*)(id,SEL,id))objc_msgSend)(store,NSSelectorFromString(@"calculateRemainTime:"),model);
    double remaining=DyyinRESeconds(model);
    BOOL k1=NO,k2=NO,k3=NO; id info=DyyinREModelValue(model,@"info");
    BOOL received=DyyinREBoolValue(info,@"isGrabed",&k1), expired=DyyinREBoolValue(info,@"isTimeOut",&k2), consumed=DyyinREBoolValue(info,@"isConsumed",&k3);
    BOOL luckyKnown=NO, joinBeforeDraw=DyyinREBoolValue(info,@"isLucky",&luckyKnown);
    return k1 && k2 && k3 && luckyKnown && !received && !expired && !consumed && isfinite(remaining) &&
        (joinBeforeDraw ? remaining>0 : remaining==0);
}
- (BOOL)noOtherPanel {
    if (_manualOpening || CACurrentMediaTime()<_manualOpenUntil || _retiringPanel || [self officialVisible] || DyyinREContainerView(_ownedPanel).window) return NO;
    if ([self modernSource]) return !DyyinLiveAssistantPresentationBlocksAutomation(_host) && !DyyinREModernPopupVisible(_host,_roomQuiet.controller);
    BOOL known=NO; if (DyyinREBoolValue(_fragment,@"envelopeShowing",&known) || !known) return NO;
    return !DyyinLiveAssistantPresentationBlocksAutomation(_host);
}
- (void)finish:(DyyinREReason)reason retry:(BOOL)retry {

    if (reason==DyyinREReasonPanel && _lease && _ledger.active>=0 && (size_t)_ledger.active<_ledger.count) {
        DyyinREEntry *entry=&_ledger.entries[_ledger.active];
        retry=!entry->claims && entry->opens<DyyinRE_MAX_OPENS && ![self baseGate] &&
            [self currentBox:_lease.box] && [self nativeEntranceAvailable];
    }
    _lease.exitReason=reason;
    NSString *box=_lease.box;
    BOOL claimed=NO, sent=NO;
    if (_lease && _ledger.active>=0 && (size_t)_ledger.active<_ledger.count) {
        claimed=_ledger.entries[_ledger.active].claims>0; sent=_ledger.entries[_ledger.active].eventSent;
    }
    if (box.length && reason!=DyyinREReasonNone && !claimed) {
        NSString *status=reason==DyyinREReasonFans || reason==DyyinREReasonFollow || reason==DyyinREReasonPaid || reason==DyyinREReasonTask ? @"condition" :
            reason==DyyinREReasonExpired ? @"ended" : retry ? @"waiting" : @"skipped";
        [self rememberRecord:box status:status result:@{@"statusText":_lease.failureDetail ?: DyyinREReasonText(reason),@"reason":@(reason)}];
        if (_lease.failureDetail.length) _failureDetails[box]=_lease.failureDetail;
    }
    if (reason==DyyinREReasonPageError || reason==DyyinREReasonPanel) {
        if (claimed) [self rememberRecord:box status:@"submitted" result:@{@"statusText":sent ? @"开奖状态暂未更新，可查看官方红包" : @"参与状态未确认，可查看官方红包"}];
        NSString *key=[NSString stringWithFormat:@"pageError/%@/%@",_account,_room];
        if (DyyinBool(@"redEnvelope.notifyResult") && ![_notifiedSkips containsObject:key] && _notifiedSkips.count<DyyinRE_CAPACITY*4) {
            [_notifiedSkips addObject:key];
            NSUInteger visit=_visitGeneration; NSString *room=[_room copy], *account=[_account copy]; __weak typeof(self) weakSelf=self;
            NSString *notice=reason==DyyinREReasonPanel ? (retry ? @"红包暂未就绪，稍后自动重试" : @"当前红包未能自动参与，后续红包仍会继续检查") : @"红包页面暂时不可用，本次处理已停止";
            DyyinEnqueueLiveToast([NSString stringWithFormat:@"%lu/%@",(unsigned long)visit,key],@"redEnvelope",notice,NO,_host.viewIfLoaded.window,^BOOL {
                return weakSelf.visitGeneration==visit && DyyinBool(@"redEnvelope.notifyResult") && [weakSelf canDiscover] && [weakSelf.room isEqual:room] && [weakSelf.account isEqual:account];
            },nil);
        }
    }
    DyyinREFinish(&_ledger,_lease.token,reason,CACurrentMediaTime(),retry);
    BOOL retainPage=_lease.modern && _lease.quiet==_roomQuiet && [self roomQuietReady] &&
        reason!=DyyinREReasonPanel && reason!=DyyinREReasonPageError && !retry;
    if (retainPage) {

        DyyinRECancelWebPage(_lease.webPage); _lease.webPage=nil;
        _lease.quiet=nil; _lease.container=nil; _ownedPanel=nil; _quietIdleAt=CACurrentMediaTime();
    } else [self closeOwnedPanel];
    _lease.cancelled=YES;
    [self notifyProgress];
}
- (void)drive {
    DyyinREReason gate=[self actionGate]; if (gate) { [self cancel:gate]; return; }
    if ([self modernSource] || (_lease.modern && !_lease.cancelled && _ledger.active>=0)) { [self driveModern]; return; }
    if (_snapshotIssue) { [self cancel:DyyinREReasonUnknown]; _status=_snapshotIssue; return; }
    if (_lease && ![self matches:_lease]) { [self closeOwnedPanel]; _lease.cancelled=YES; DyyinREReleaseActiveForRefresh(&_ledger,CACurrentMediaTime()); }
    if (_ledger.active>=0 && [self matches:_lease]) {
        DyyinREEntry *entry=&_ledger.entries[_lease.token.index];
        if (DyyinRETerminal(entry->state) && !_lease.submittedAt) { [self finish:entry->reason retry:NO]; return; }
        double elapsed=CACurrentMediaTime()-_ledger.openedAt;
        id panel=[self panelFor:_lease]; if (panel) _ownedPanel=panel;
        UIView *panelView=DyyinREContainerView(panel);
        if (elapsed>DyyinRE_OPEN_TIMEOUT || elapsed<0) { [self finish:panel ? DyyinREReasonButton : DyyinREReasonPanel retry:NO]; return; }
        if (!panel) return;
        if ([DyyinREModelFlag(_lease.quiet.controller,@"isContainerLoadFailed") boolValue]) {
            [self finish:DyyinREReasonPageError retry:NO]; return;
        }
        if (DyyinREFindWebView(panelView)) {
            DyyinRELeaseV103 *lease=_lease;
            DyyinREModernPageV103 *page=[self readPageForLease:lease view:panelView knownIDs:_liveIDs];
            if (page.state==DyyinREPageError) { [self finish:DyyinREReasonPageError retry:NO]; return; }
            if (lease.submittedAt) {
                [self recordPage:page lease:lease];
                if (CACurrentMediaTime()-lease.submittedAt>=2.5 || DyyinREPageStateIsDecisive(page.state,page.scan.targets.count,YES))
                    [self finish:DyyinREReasonNone retry:NO];
                return;
            }
            if (!page.identified || !page.visible || !page.scan.complete) return;
            [self recordPage:page lease:lease];
            DyyinREReason denied=DyyinRECurrentProof(entry->proof,page.scan).veto;
            if (DyyinREHardVeto(denied)) { [self finish:denied retry:NO]; return; }
            if (denied || page.scan.targets.count!=1 || !page.webPage) return;
            if (![lease.candidateFingerprint isEqual:page.webPage.fingerprint]) {
                lease.candidateFingerprint=page.webPage.fingerprint; lease.candidateAt=CACurrentMediaTime(); return;
            }
            if (CACurrentMediaTime()-lease.candidateAt<.4) return;
            DyyinREMarkInspecting(&_ledger,lease.token); [self claimWebPage:page lease:lease]; return;
        }
        DyyinREMarkInspecting(&_ledger,_lease.token);
        DyyinREScanV103 *scan=DyyinREScanPanel(panelView);
        if (scan.conditionText.length) _conditionTexts[_lease.box]=scan.conditionText;
        if (scan.failed) { [self finish:DyyinREReasonPageError retry:NO]; return; }
        if (!scan.complete) return;
        DyyinREReason denied=DyyinRECurrentProof(entry->proof,scan).veto;
        if (denied) { [self finish:denied retry:NO]; return; }
        if (scan.targets.count!=1) return;
        __weak typeof(self) weakSelf=self; DyyinRELeaseV103 *lease=_lease;
        BOOL activated=NO; _dispatchingClaim=YES;
        @try { activated=DyyinREActivate(scan.targets.firstObject,panelView,lease.quiet,^BOOL {
            DyyinRECoordinatorV103 *c=weakSelf; if (!c) return NO;
            DyyinREReason reason=[c actionGate]; if (reason) { [c cancel:reason]; return NO; }
            if (![c matches:lease] || [c panelFor:lease]!=panel || ![c nativeReady:c.models[lease.box]]) return NO;

            DyyinREScanV103 *latest=DyyinREScanPanel(panelView);
            if (!latest.complete || latest.failed || latest.visiblePrice!=scan.visiblePrice || latest.targets.count!=1 || latest.targets.firstObject.view!=scan.targets.firstObject.view ||
                latest.targets.firstObject.lynxUI!=scan.targets.firstObject.lynxUI || latest.targets.firstObject.eventTarget!=scan.targets.firstObject.eventTarget ||
                latest.targets.firstObject.control!=scan.targets.firstObject.control) return NO;
            DyyinREProof finalProof=DyyinRECurrentProof(DyyinREModelProof(c.models[lease.box]),latest);
            return [c commitToken:lease.token proof:finalProof];
        }); } @finally { _dispatchingClaim=NO; }
        if (activated) {
            entry->eventSent=true;
            _status=@"已抢 · 等待开奖";
            [self notifySubmitted:lease];
        }
        return;
    }
    if (![self noOtherPanel]) { _status=@"请先关闭当前弹窗"; return; }
    int index=[self nextActionIndex:CACurrentMediaTime()]; if (index<0) return;
    if (!DyyinREOrigShow || !DyyinREOrigLynx || !DyyinRECan(_fragment,@"showRedEnvelopeViewWith:","v","@")) {
        _status=@"当前红包暂不支持自动参与"; return;
    }
    DyyinREEntry *entry=&_ledger.entries[index]; NSString *box=[NSString stringWithUTF8String:entry->box];
    DyyinRELeaseV103 *lease=[DyyinRELeaseV103 new]; lease.account=_account; lease.room=_room; lease.box=box; lease.fragment=_fragment;
    _lease=lease;
    if (![self nativeReady:_models[box]]) {

        entry->nextOpenAt=MAX(entry->nextOpenAt,CACurrentMediaTime()+1.0);
        _status=@"等待领取时间和状态更新"; return;
    }
    DyyinREToken token;
    if ([self actionGate] || ![self noOtherPanel] || !DyyinREAcquire(&_ledger,index,CACurrentMediaTime(),&token)) return;
    lease.token=token;
     objc_setAssociatedObject(_fragment,&DyyinRETicketKey,lease,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak typeof(self) weakSelf=self; __weak DyyinRELeaseV103 *weakLease=lease;
    lease.quiet=[DyyinREQuietSessionV103 beginWithHost:_host room:_room valid:^BOOL {
        return weakSelf && weakLease && ![weakSelf actionGate] && [weakSelf matches:weakLease] &&
            (weakLease.resultOnly || [weakSelf authorizedBox:weakLease.box]);
    }];
    if (!lease.quiet) { [self finish:DyyinREReasonPanel retry:NO]; return; }
    _callingOpen=YES;
    @try {
        if (![self actionGate] && [self matches:lease])
            [lease.quiet perform:^{
                ((void(*)(id,SEL,id))objc_msgSend)(lease.fragment,NSSelectorFromString(@"showRedEnvelopeViewWith:"),self.models[box]);
            }];
        else [self cancel:[self actionGate] ?: DyyinREReasonContext];
    } @finally { _callingOpen=NO; }
}
- (void)manualOpen:(id)fragment {
    if (_callingOpen || fragment!=_fragment) return;
    [self closeRoomQuiet]; _officialCandidate=nil; _officialTouchAt=CACurrentMediaTime(); _manualOpenUntil=_officialTouchAt+8;

    [self closeOwnedPanel]; DyyinREYieldForDetails(&_ledger,CACurrentMediaTime()); DyyinREQuietManualTakeover();
    if (_lease.modern && !_lease.cancelled) [self modernOpenedManually:_lease.manager];
    DyyinRELeaseV103 *ticket=objc_getAssociatedObject(fragment,&DyyinRETicketKey);
    objc_setAssociatedObject(fragment,&DyyinRETicketKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (ticket && ticket==_lease) {

        _ownedPanel=nil; DyyinRECancel(&_ledger,DyyinREReasonPanel); ticket.cancelled=YES; _lease=nil;
    }
}
- (BOOL)allowLynx:(id)fragment {
    DyyinRELeaseV103 *ticket=objc_getAssociatedObject(fragment,&DyyinRETicketKey);
    if (!ticket || ![ticket.box isEqual:DyyinREBoxID(DyyinREModelValue(DyyinREModelValue(fragment,@"store"),@"currentShowingRedEnvelope"))]) return YES;

    if (!NSThread.isMainThread || [self actionGate] || ![self matches:ticket] || ticket.delivered ||
        CACurrentMediaTime()-_ledger.openedAt>DyyinRE_OPEN_TIMEOUT || _retiringPanel || DyyinLiveAssistantPresentationBlocksAutomation(_host)) { ticket.cancelled=YES; return NO; }
    ticket.delivered=YES; return YES;
}
- (void)tick {
    if (_ticking) return; _ticking=YES;
    @try {
        NSString *account=DyyinREID(DyyinCurrentAccountID());
        if (![_account isEqual:account] && _historyContext.length) _boundAt=CACurrentMediaTime();
        _account=account;
        NSString *context=[NSString stringWithFormat:@"%@/%@",_account ?: @"",_room ?: @""];
        if (![_historyContext isEqual:context]) { _officialController=nil; _manualOpenUntil=0; [self closeRoomQuiet]; _ledger.visitPause=DyyinREReasonNone; [_failureDetails removeAllObjects]; [_visitIDs removeAllObjects]; _lastProgressNotice=nil; [self clearDiscovery]; [_history removeAllObjects]; [_results removeAllObjects]; [_pageStates removeAllObjects]; [_conditionTexts removeAllObjects]; _historyContext=context; }
        [self selectFragment];

        [self refreshDiscovery];

        if (_store && ![self modernSource] && _hostActive && DyyinREHostVisible(_host) && _appActive && !DyyinREAnonymous() &&
            !DyyinLiveIdentityBlocksAutomation() && DyyinBool(@"redEnvelope.enabled") &&
            CACurrentMediaTime()-_boundAt>1.5 && !objc_getAssociatedObject(_store,&DyyinREFetchKey) &&
            DyyinRECan(_store,@"fetchAllRedEnvelopesInRoom","v","")) {
            objc_setAssociatedObject(_store,&DyyinREFetchKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            ((void(*)(id,SEL))objc_msgSend)(_store,NSSelectorFromString(@"fetchAllRedEnvelopesInRoom"));
        }

        if ((_store || _discoverySnapshot) && _appActive && !DyyinREAnonymous() && DyyinBool(@"redEnvelope.enabled")) [self readSnapshot:NO];
        DyyinREReason gate=[self baseGate];
        if (gate) { [self cancel:gate]; } else {
            BOOL bound=DyyinREBind(&_ledger,_account.UTF8String,_room.UTF8String,NO,NO,YES,YES);
            if (bound) {
                [self readSnapshot:YES];
                for (NSString *box in _order) [self notifyPaidParticipationForBox:box];
                _status=_order.count ? @"仅展示；自动参与已关闭" : @"当前暂无红包";
                if (DyyinREAutomatic()) { _status=DyyinBool(@"redEnvelope.allowOneDiamond") ? @"参与免费和明确需 1 钻的红包" : @"仅自动参与明确免费且无条件的红包"; [self drive]; }
                else if (_ledger.active>=0 || _roomQuiet) [self cancel:DyyinREReasonDisabled];
            } else _status=DyyinREReasonText(_ledger.visitPause ?: _ledger.stopReason);
        }
        [self notifyProgress]; [self render];
    } @catch (__unused NSException *e) {

        [self cancel:DyyinREReasonUnknown]; [self render];
    }
    @finally { _ticking=NO; }
}
- (DyyinREEntry *)selectedEntry {
    if (!_selectedID || !_account || !_room) return NULL;
    for (size_t i=0;i<_ledger.count;i++) { DyyinREEntry *entry=&_ledger.entries[i];
        if (!strcmp(entry->box,_selectedID.UTF8String) && !strcmp(entry->account,_account.UTF8String) && !strcmp(entry->room,_room.UTF8String)) return entry; }
    return NULL;
}
- (NSString *)entryStatus:(DyyinREEntry *)entry {
    NSDictionary *receipt=_results[_selectedID ?: @""];
    if (receipt) {
        BOOL paid=NO;
        DyyinRECostNotice(entry,receipt,&paid);
        NSString *fee=paid ? @" · 已花费 1 钻石" : @"";
        if ([receipt[@"succeed"] boolValue]) return [@"已中奖，请在官方页面查看所得" stringByAppendingString:fee];
        NSString *text=receipt[@"text"];
        if ([text containsString:@"已抢光"]) return [@"红包已抢光" stringByAppendingString:fee];
        if ([text containsString:@"擦肩而过"] || [text containsString:@"未中奖"]) return [@"本次未中奖" stringByAppendingString:fee];
        return [@"未领取到红包，请查看官方结果" stringByAppendingString:fee];
    }
    DyyinREPageState page=[_pageStates[_selectedID ?: @""] integerValue];
    if (page==DyyinREPageWon) return @"官方页面显示已中奖，请查看所得奖励";
    if (page==DyyinREPageMissed) return @"页面显示本次未中奖";
    if (page==DyyinREPageEmpty) return @"页面显示红包已抢光";
    if (page==DyyinREPageWaiting || (entry && entry->pageWaiting)) return entry && entry->participationConfirmed ? @"已抢 · 等待开奖" : @"等待开奖 · 可查看官方红包确认参与状态";
    if (_ledger.visitPause && (!entry || !entry->claims)) return DyyinREReasonText(_ledger.visitPause);
    if (entry && entry->claims) return entry->participationConfirmed ? @"已抢 · 等待开奖" : @"本次抢红包未确认，可查看官方红包";
    if (entry && DyyinRETerminal(entry->state) && !entry->claims)
        return _failureDetails[_selectedID ?: @""] ?: DyyinREReasonText(entry->reason);
    NSString *conditionText=_conditionTexts[_selectedID ?: @""];
    if (conditionText.length) {
        DyyinREProof conditionProof=([self modernSource] ? DyyinREModernModelProof(_models[_selectedID ?: @""]) : DyyinREModelProof(_models[_selectedID ?: @""]));
        DyyinREProof selected=DyyinREMergeProof(conditionProof,DyyinREReadText(conditionText.UTF8String,true));
        if (selected.oneDiamond && DyyinBool(@"redEnvelope.allowOneDiamond") && (!entry || !entry->claims)) return @"需 1 钻 · 等待核对抢按钮";
        DyyinREReason condition=selected.veto;
        NSString *reason=(condition==DyyinREReasonFans || condition==DyyinREReasonPaid ||
                           condition==DyyinREReasonFollow || condition==DyyinREReasonTask) ? DyyinREReasonText(condition) : @"不会自动参与";
        return [NSString stringWithFormat:@"参与条件：%@ · %@", conditionText, reason];
    }
    id info=DyyinREModelValue(_models[_selectedID ?: @""],@"info");
    if ([DyyinREModelFlag(info,@"isTimeOut") boolValue]) return @"红包已结束";
    DyyinREProof modelProof=[self modernSource] ? DyyinREModernModelProof(_models[_selectedID ?: @""]) : DyyinREModelProof(_models[_selectedID ?: @""]);
    if (modelProof.oneDiamond && DyyinBool(@"redEnvelope.allowOneDiamond")) return @"需 1 钻 · 等待核对抢按钮";
    DyyinREReason knownCondition=modelProof.veto;
    if (knownCondition==DyyinREReasonPaid || knownCondition==DyyinREReasonFans || knownCondition==DyyinREReasonFollow || knownCondition==DyyinREReasonTask)
        return DyyinREReasonText(knownCondition);
    if ((!entry || (!entry->present && !entry->claims)) && ![_liveIDs containsObject:_selectedID ?: @""]) return [_discoveredIDs containsObject:_selectedID ?: @""] ?
        @"等待确认红包条件，可点按直播间原有红包入口查看" : @"红包已结束，可在最近参与记录中查看";
    if (!entry) return DyyinREReasonText(DyyinREEligibility(DyyinREModelProof(_models[_selectedID ?: @""])));
    if (DyyinRETerminal(entry->state) && _failureDetails[_selectedID ?: @""]) return _failureDetails[_selectedID ?: @""];
    switch (entry->state) {
        case DyyinREWaiting: return entry->joinBeforeDraw ? @"等待参与开奖" : entry->clockKnown ? @"等待领取时间" : @"倒计时待更新";
        case DyyinREOpening: return @"正在检查红包";
        case DyyinREInspecting: return @"正在确认领取条件";
        case DyyinRESubmitted: return entry->participationConfirmed ? @"已抢 · 等待开奖" : @"本次抢红包未确认，可查看官方红包";
        case DyyinREReceived: return @"原生状态已更新，请查看官方开奖结果";
        case DyyinREExhausted: return @"本次未能完成参与，已停止自动尝试";
        case DyyinRESkipped: case DyyinRECancelled: return DyyinREReasonText(entry->reason);
    }
    return @"状态无法确认";
}
- (void)step:(int)direction {
    NSArray *ids=[self visibleEnvelopeIDs];
    if (!ids.count) return; NSUInteger i=[ids indexOfObject:_selectedID ?: @""]; if (i==NSNotFound) i=0;
    _selectedID=ids[DyyinREDisplayStep(i,ids.count,direction)]; [self render];
}
- (void)presentDetails {
    if (!_hostActive || !_host.viewIfLoaded.window || DyyinREAnonymous() || !DyyinBool(@"redEnvelope.enabled") || self.panel.presentingViewController) return;
    if (DyyinREHostHasPanel(_host)) { DyyinToast(@"请先关闭当前弹窗"); return; }
    NSArray *available=[self visibleEnvelopeIDs];
    if (!available.count) { DyyinToast(@"当前暂无有效红包，等待新的红包发放"); return; }
    if (![available containsObject:_selectedID ?: @""]) _selectedID=available.firstObject;
    DyyinREPanelV103 *panel=[DyyinREPanelV103 new]; self.panel=panel;
    __weak typeof(self) weakSelf=self; __weak DyyinREPanelV103 *weakPanel=panel;
    panel.step=^(int direction) { [weakSelf step:direction]; };
    panel.changed=^{
        DyyinRECoordinatorV103 *c=weakSelf; DyyinREPanelV103 *p=weakPanel;
        if (!c || !p) return;
        if (p.automatic.on && (DyyinREAnonymous() || DyyinLiveIdentityAutomaticActionsPaused())) {
            DyyinToast(@"当前隐身或游客身份下自动参与暂时暂停，原设置会在恢复账号身份后继续");
            [c render]; return;
        }
        if (p.automatic.on) DyyinREResumeVisit(&c->_ledger);
        else { [c closeRoomQuiet]; [c closeOwnedPanel]; c.lease.cancelled=YES; DyyinREPauseVisit(&c->_ledger,DyyinREReasonStopped); }
        [c refresh];
    };
    panel.closed=^{ DyyinRECoordinatorV103 *c=weakSelf; if (c.panel==weakPanel) c.panel=nil; [c render]; };
    panel.modalPresentationStyle=UIModalPresentationOverFullScreen; panel.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    DyyinLiveAssistantPanelRegister(panel,_host);
    [panel loadViewIfNeeded]; [self render];
    [_host presentViewController:panel animated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
}
- (NSArray<NSString *> *)visibleEnvelopeIDs {
    NSMutableArray *ids=[NSMutableArray new];
    for (NSString *box in _order) if ([self boxAvailable:box]) [ids addObject:box];
    return ids;
}

- (void)render {
    [self updateEntranceTouchObserver];
    UIView *parent=_host.viewIfLoaded;
    if (!_hostActive || !_appActive || !DyyinREHostVisible(_host) || DyyinLiveIdentityGuestForRoom(_room) || !DyyinBool(@"redEnvelope.enabled") || atomic_load(&DyyinREStopped)) {
        [_card removeFromSuperview];
        [self.panel dismissViewControllerAnimated:NO completion:nil]; self.panel=nil; return;
    }
    NSArray<NSString *> *visibleIDs=[self visibleEnvelopeIDs];
    if (visibleIDs.count && ![visibleIDs containsObject:_selectedID ?: @""]) _selectedID=visibleIDs.firstObject;
    if (!visibleIDs.count) [_card removeFromSuperview];
    if (!_card && visibleIDs.count) {
        _card=[[DyyinRECardV103 alloc] initWithFrame:CGRectZero]; _card.positionKey=@"redEnvelope.entryPosition";
        _card.overlayRole=DyyinLiveOverlayRoleRedEnvelope; _card.symbol.image=DyyinMenuIcon(@"dyyin.redEnvelope");
        _card.symbol.tintColor=[DyyinAccent() resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
        _card.accessibilityHint=@"点按打开红包助手，可拖动位置";
        [_card addTarget:self action:@selector(presentDetails) forControlEvents:UIControlEventTouchUpInside];
    }
    _card.symbol.tintColor=[DyyinAccent() resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
    if (visibleIDs.count && _card.superview!=parent) [parent addSubview:_card];
    _card.hidden=!visibleIDs.count || DyyinLiveOverlaysHidden(_host) || !DyyinBool(@"redEnvelope.showEntry") || self.panel!=nil || DyyinREHostHasPanel(_host);
    if (_card.superview==parent) { [_card fitInParent]; [parent bringSubviewToFront:_card]; }
    NSUInteger index=[visibleIDs indexOfObject:_selectedID ?: @""]; if (index==NSNotFound) index=0;
    DyyinREEntry *entry=[self selectedEntry]; id model=_models[_selectedID ?: @""];
    double remaining=entry ? DyyinRERemaining(entry,CACurrentMediaTime()) : [self remainingForModel:model];
    NSString *clock=!_order.count ? @"暂无红包" : !isfinite(remaining) || remaining<0 ? @"时间待更新" : remaining>0 ?
        [NSString stringWithFormat:@"%02ld:%02ld",(long)ceil(remaining)/60,(long)ceil(remaining)%60] : @"等待领取结果";
    if (_results[_selectedID ?: @""]) clock=[_results[_selectedID][@"succeed"] boolValue] ? @"已中奖" : @"已结束";
    else if (_order.count && ![_liveIDs containsObject:_selectedID ?: @""] && ![_discoveredIDs containsObject:_selectedID ?: @""]) clock=@"历史红包";
    if (!_order.count && !_listLoaded && (!_store || [self modernSource])) clock=_listIssue.length ? @"暂未获取" : @"正在读取";
    DyyinREPageState pageState=[_pageStates[_selectedID ?: @""] integerValue];
    if (!_results[_selectedID ?: @""]) {
        if (pageState==DyyinREPageWon) clock=@"已中奖";
        else if (pageState==DyyinREPageMissed) clock=@"未中奖";
        else if (pageState==DyyinREPageEmpty) clock=@"已抢光";
        else if (pageState==DyyinREPageWaiting && (!isfinite(remaining) || remaining<=0)) clock=@"等待开奖";
    }
    _card.detail.text=DyyinBool(@"redEnvelope.compact") ? @"" : _order.count ? (remaining>=0 && isfinite(remaining) ? clock : [NSString stringWithFormat:@"%lu个",(unsigned long)visibleIDs.count]) : @"红包";
    _card.accessibilityLabel=[NSString stringWithFormat:@"红包助手，共%lu个，%@",(unsigned long)visibleIDs.count,clock]; [_card setNeedsLayout];
    DyyinREReason gate=[self baseGate];
    NSString *detail=gate ? DyyinREReasonText(gate) : _snapshotIssue ?: (_order.count ? [self entryStatus:entry] : @"等待当前直播间发放红包");
    if (!_fragment) detail=_order.count ? [self entryStatus:entry] : _listIssue ?: (_listLoaded ? @"当前直播间暂无可识别的红包" : @"正在读取当前直播间的红包列表");
    if (_results[_selectedID ?: @""]) detail=[self entryStatus:entry];
    _status=detail;
    if (self.panel) {
        NSString *title=DyyinREString(DyyinREModelValue(model,@"title"));
        if (!title.length) title=DyyinREString(DyyinREModelValue(DyyinREModelValue(model,@"meta"),@"titleDesc"));
        self.panel.titleLabel.text=title.length ? title : @"红包助手";
        NSNumber *amount=DyyinREModelFlag(model,@"diamondCount");
        self.panel.amountLabel.text=amount.longLongValue>0 ? [NSString stringWithFormat:@"红包总价值 %@ 抖钻",amount] : @"";
        DyyinREProof conditionProof=[self modernSource] ? DyyinREModernModelProof(model) : DyyinREModelProof(model);
        DyyinREReason condition=DyyinREMergeProof(conditionProof,DyyinREReadText([_conditionTexts[_selectedID ?: @""] UTF8String],true)).veto;
        self.panel.stateLabel.textColor=[detail containsString:@"需 1 钻"] ? UIColor.systemRedColor : DyyinREHardVeto(condition) ? UIColor.systemOrangeColor :
            (_results[_selectedID ?: @""] && [_results[_selectedID][@"succeed"] boolValue]) ? UIColor.systemGreenColor : UIColor.secondaryLabelColor;
        NSDictionary *receipt=_results[_selectedID ?: @""];
        NSString *reward=@"";
        if ([receipt[@"succeed"] boolValue]) {
            if ([receipt[@"giftName"] length]) reward=[@"本次获得：" stringByAppendingString:receipt[@"giftName"]];
            else if ([receipt[@"giftId"] longLongValue]>0) reward=@"已获得礼物，请查看背包";
            else if ([receipt[@"cashCount"] longLongValue]>0) reward=@"已获得现金奖励，金额请查看官方页面";
            else if ([receipt[@"diamondCount"] longLongValue]>0) reward=[NSString stringWithFormat:@"本次获得 %@ 抖钻",receipt[@"diamondCount"]];
        }
        self.panel.rewardLabel.text=reward; self.panel.rewardLabel.hidden=!reward.length;
        self.panel.clockLabel.text=clock;
        self.panel.progressLabel.text=[self progressText];
        self.panel.stateLabel.text=detail;
        self.panel.pageLabel.text=visibleIDs.count ? [NSString stringWithFormat:@"%lu / %lu · 左右切换",(unsigned long)index+1,(unsigned long)visibleIDs.count] : @"当前红包已结束";
        self.panel.previous.enabled=self.panel.next.enabled=visibleIDs.count>1;
        self.panel.automatic.on=DyyinREAutomatic() && !_ledger.visitPause;
        self.panel.automatic.enabled=YES;
    }
}

@end

void DyyinREObserveOfficialContainer(id container) {
    if (NSThread.isMainThread) {
        @try { [[DyyinRECoordinatorV103 shared] officialContainer:container]; }
        @catch (__unused NSException *e) {}
    }
}

@interface DyyinRedEnvelopeHistoryControllerV103 : UITableViewController
@property(nonatomic,copy) NSArray<NSDictionary *> *items;
@end
@implementation DyyinRedEnvelopeHistoryControllerV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"最近参与记录"; DyyinStyleController(self);
    self.tableView.rowHeight=UITableViewAutomaticDimension; self.tableView.estimatedRowHeight=88;
    self.tableView.backgroundColor=DyyinBackground(); self.tableView.showsVerticalScrollIndicator=NO;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain target:self action:@selector(clear)];
    self.navigationItem.rightBarButtonItem.tintColor=DyyinAccent(); [self reload];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; DyyinStyleController(self); [self reload]; }
- (void)reload {
    NSString *account=DyyinCurrentAccountID() ?: @""; NSMutableArray *items=[NSMutableArray new];
    for (NSDictionary *record in DyyinRERecentRecords([DyyinRECoordinatorV103 shared].records,NSDate.date.timeIntervalSince1970)) if ([record[@"account"] isEqual:account]) [items addObject:record];
    [items sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"updated"] compare:a[@"updated"]];
    }];
    self.items=items;
    UILabel *empty=[[UILabel alloc] initWithFrame:CGRectZero]; empty.numberOfLines=0; empty.textAlignment=NSTextAlignmentCenter;
    empty.textColor=UIColor.secondaryLabelColor; empty.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; empty.adjustsFontForContentSizeCategory=YES;
    empty.text=@"还没有红包记录\n\n开启红包助手并进入直播间后，\n自动参与和官方结果会保存在这里。";
    self.tableView.backgroundView=self.items.count ? nil : empty; self.navigationItem.rightBarButtonItem.enabled=self.items.count>0; [self.tableView reloadData];
}
- (NSString *)dateText:(NSNumber *)value {
    NSDateFormatter *formatter=[NSDateFormatter new]; formatter.dateFormat=@"MM-dd HH:mm:ss";
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:value.doubleValue]];
}
- (NSString *)statusText:(NSDictionary *)record {
    NSString *text=record[@"statusText"];
    if ([record[@"status"] isEqual:@"submitted"]) {
        if (![text isKindOfClass:NSString.class] || !text.length || [text containsString:@"未确认"])
            return @"本次抢红包未确认，可查看官方红包";
        if ([text containsString:@"已发送参与"] || [text containsString:@"已触发红包"])
            return @"已抢 · 等待开奖";
        if ([text containsString:@"提交"]) return @"抢红包结果待确认，可查看官方红包";
    }
    if ([text isKindOfClass:NSString.class] && text.length) return text;
    NSDictionary *names=@{@"won":@"已中奖",@"result":@"已收到官方结果",@"submitted":@"已抢 · 等待开奖",@"pageWaiting":@"页面显示等待开奖",@"waiting":@"等待倒计时或官方领取时间",@"condition":@"存在参与条件，未自动操作",@"missed":@"本次未中奖",@"ended":@"红包已结束",@"skipped":@"本次未自动操作"};
    return names[record[@"status"]] ?: @"状态待确认";
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.items.count; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"只显示当前账号最近 30 天的记录，最多 200 条。同一账号每场直播至多自动尝试一次 1 钻参与，费用与结果以官方记录为准。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *record=self.items[indexPath.row]; UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor=DyyinCardBackground(); cell.textLabel.text=record[@"title"] ?: @"红包"; cell.textLabel.numberOfLines=0;
    cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; cell.textLabel.adjustsFontForContentSizeCategory=YES;
    NSString *room=record[@"roomTitle"] ?: @"直播间"; cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@\n%@",[self dateText:record[@"updated"]],room,[self statusText:record]];
    cell.detailTextLabel.numberOfLines=0; cell.detailTextLabel.textColor=UIColor.secondaryLabelColor; cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; cell.detailTextLabel.adjustsFontForContentSizeCategory=YES;
    BOOL won=[record[@"succeed"] boolValue] || [record[@"status"] isEqual:@"won"];
    cell.imageView.image=DyyinMenuIcon(won ? @"checkmark.seal.fill" : @"dyyin.redEnvelope"); cell.imageView.tintColor=won ? UIColor.systemGreenColor : DyyinAccent();
    cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator; return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES]; NSDictionary *record=self.items[indexPath.row];
    UIViewController *detail=[UIViewController new]; detail.title=@"红包记录"; DyyinStyleController(detail);
    UITextView *text=[UITextView new]; text.translatesAutoresizingMaskIntoConstraints=NO; text.editable=NO; text.selectable=YES;
    text.backgroundColor=DyyinBackground(); text.textColor=UIColor.labelColor; text.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; text.adjustsFontForContentSizeCategory=YES; text.textContainerInset=UIEdgeInsetsMake(22,18,28,18); [detail.view addSubview:text];
    NSMutableString *body=[NSMutableString stringWithFormat:@"%@\n%@\n\n状态\n%@\n\n参与条件\n%@\n\n时间\n%@\n\n房间：%@\n红包 ID：%@",record[@"title"] ?: @"红包",record[@"roomTitle"] ?: @"直播间",[self statusText:record],record[@"condition"] ?: @"未记录",[self dateText:record[@"updated"]],record[@"room"] ?: @"",record[@"box"] ?: @""];
    if ([record[@"text"] length]) [body appendFormat:@"\n\n官方说明：%@",record[@"text"]];
    if ([record[@"succeed"] boolValue]) {
        if ([record[@"giftName"] length]) [body appendFormat:@"\n本次获得：%@",record[@"giftName"]];
        else if ([record[@"giftId"] longLongValue]>0) [body appendString:@"\n本次获得礼物，请查看背包"];
        else if ([record[@"cashCount"] longLongValue]>0) [body appendString:@"\n本次获得现金奖励，金额请查看官方页面"];
        else if ([record[@"diamondCount"] longLongValue]>0) [body appendFormat:@"\n本次获得：%@ 抖钻",record[@"diamondCount"]];
    }
    [NSLayoutConstraint activateConstraints:@[[text.topAnchor constraintEqualToAnchor:detail.view.safeAreaLayoutGuide.topAnchor],[text.bottomAnchor constraintEqualToAnchor:detail.view.bottomAnchor],[text.leadingAnchor constraintEqualToAnchor:detail.view.leadingAnchor],[text.trailingAnchor constraintEqualToAnchor:detail.view.trailingAnchor]]];
    text.text=body; [self.navigationController pushViewController:detail animated:YES];
}
- (void)clear {
    NSString *account=DyyinCurrentAccountID() ?: @"";
    __weak typeof(self) weakSelf=self; DyyinConfirm(self,@"清空最近参与记录",@"清空当前账号的红包记录。不会影响正在进行的直播间处理。",@"清空记录",YES,^{
        if (![account isEqual:DyyinCurrentAccountID() ?: @""]) { [weakSelf reload]; return; }
        DyyinRECoordinatorV103 *coordinator=[DyyinRECoordinatorV103 shared];
        NSIndexSet *indexes=[coordinator.records indexesOfObjectsPassingTest:^BOOL(NSDictionary *record,NSUInteger idx,BOOL *stop){ return [record[@"account"] isEqual:account]; }];
        [indexes enumerateIndexesUsingBlock:^(NSUInteger idx,BOOL *stop) {
            NSDictionary *record=coordinator.records[idx];
            coordinator.recordObservations[[NSString stringWithFormat:@"%@/%@/%@",record[@"account"],record[@"room"],record[@"box"]]]=record;
        }];
        [coordinator.records removeObjectsAtIndexes:indexes]; [DyyinPreferences() setObject:coordinator.records forKey:@"redEnvelope.records"]; [weakSelf reload];
    });
}
@end

static void DyyinREAppear(id object, SEL selector, BOOL animated) {
    ((void(*)(id,SEL,BOOL))DyyinREOrigAppear)(object,selector,animated);
    DyyinREMain(^{ [[DyyinRECoordinatorV103 shared] enter:object]; });
}
static void DyyinREEnter(id object, SEL selector, id room) {
    ((void(*)(id,SEL,id))DyyinREOrigEnter)(object,selector,room);
    DyyinREMain(^{ [[DyyinRECoordinatorV103 shared] enter:object]; });
}
static IMP DyyinREOrigClosed;
static void DyyinREClosed(id object,SEL selector,id room,unsigned long long type) {
    [[DyyinRECoordinatorV103 shared] leave:object];
    ((void(*)(id,SEL,id,unsigned long long))DyyinREOrigClosed)(object,selector,room,type);
}
static void DyyinRELeave(id object, SEL selector) {
    DyyinREMain(^{ [[DyyinRECoordinatorV103 shared] leave:object]; });
    ((void(*)(id,SEL))DyyinREOrigLeave)(object,selector);
}
static void DyyinREResign(id object, SEL selector, id room) {
    DyyinREMain(^{ [[DyyinRECoordinatorV103 shared] suspend:object]; });
    ((void(*)(id,SEL,id))DyyinREOrigResign)(object,selector,room);
}
static void DyyinREActive(id object, SEL selector, id room) {
    ((void(*)(id,SEL,id))DyyinREOrigActive)(object,selector,room);
    DyyinREMain(^{ [[DyyinRECoordinatorV103 shared] enter:object]; });
}
static void DyyinREMount(id object, SEL selector) {
    objc_setAssociatedObject(object,&DyyinREAccountKey,DyyinCurrentAccountID() ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(object,&DyyinREMountKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void(*)(id,SEL))DyyinREOrigMount)(object,selector); [[DyyinRECoordinatorV103 shared] registerFragment:object];
}
static void DyyinREBindFragment(id object, SEL selector) {
    ((void(*)(id,SEL))DyyinREOrigBind)(object,selector); [[DyyinRECoordinatorV103 shared] registerFragment:object];
}
static void DyyinREUnmount(id object, SEL selector) {
    [[DyyinRECoordinatorV103 shared] unregisterFragment:object]; ((void(*)(id,SEL))DyyinREOrigUnmount)(object,selector);
}
static void DyyinRESetStore(id object, SEL selector, id store) {
    ((void(*)(id,SEL,id))DyyinREOrigSetStore)(object,selector,store); [[DyyinRECoordinatorV103 shared] registerFragment:object];
}
static void DyyinREShow(id object, SEL selector, id box) {
    DyyinRECoordinatorV103 *c=[DyyinRECoordinatorV103 shared]; [c registerFragment:object];
    if (c.callingOpen || !NSThread.isMainThread) { ((void(*)(id,SEL,id))DyyinREOrigShow)(object,selector,box); return; }
    [c manualOpen:object];
    DyyinREQuietPerformManual(^{ ((void(*)(id,SEL,id))DyyinREOrigShow)(object,selector,box); });
}
static void DyyinREShowDefault(id object, SEL selector) {
    DyyinRECoordinatorV103 *c=[DyyinRECoordinatorV103 shared];
    if (c.callingOpen || !NSThread.isMainThread) { ((void(*)(id,SEL))DyyinREOrigShowDefault)(object,selector); return; }
    [c manualOpen:object];
    DyyinREQuietPerformManual(^{ ((void(*)(id,SEL))DyyinREOrigShowDefault)(object,selector); });
}
static void DyyinRELynx(id object, SEL selector, id url) {
    [[DyyinRECoordinatorV103 shared] registerFragment:object];
    if (![[DyyinRECoordinatorV103 shared] allowLynx:object]) return;
    id previous=DyyinREOpeningFragment;
    if (NSThread.isMainThread) DyyinREOpeningFragment=object;
    @try { ((void(*)(id,SEL,id))DyyinREOrigLynx)(object,selector,url); }
    @finally { if (NSThread.isMainThread) DyyinREOpeningFragment=previous; }
}
static IMP DyyinREOrigHybrid;
static id DyyinREOpenHybrid(id object,SEL selector,id schema,id params,id props,id completion) {
    id container=((id(*)(id,SEL,id,id,id,id))DyyinREOrigHybrid)(object,selector,schema,params,props,completion);
    if (NSThread.isMainThread && DyyinREOpeningFragment && container) {
        DyyinRELeaseV103 *ticket=objc_getAssociatedObject(DyyinREOpeningFragment,&DyyinRETicketKey);
        if (ticket.delivered && !ticket.cancelled && ticket.fragment==DyyinREOpeningFragment &&
            [[DyyinRECoordinatorV103 shared] matches:ticket]) ticket.container=container;
    }
    return container;
}
static IMP DyyinREOrigRoomBind, DyyinREOrigRemoteReady;
static void DyyinRERoomBind(id object,SEL selector,id room,id context,id track) {
    ((void(*)(id,SEL,id,id,id))DyyinREOrigRoomBind)(object,selector,room,context,track);
    [[DyyinRECoordinatorV103 shared] registerFragment:object];
}
static void DyyinRERemoteReady(id object,SEL selector,id room) {
    ((void(*)(id,SEL,id))DyyinREOrigRemoteReady)(object,selector,room);
    [[DyyinRECoordinatorV103 shared] registerFragment:object];
}
static IMP DyyinREOrigLynxParams, DyyinREOrigResultArray;
static IMP DyyinREOrigStoreMount, DyyinREOrigStoreRoom, DyyinREOrigStoreQueue, DyyinREOrigFetch, DyyinREOrigFetchAPI, DyyinREOrigLayout;
static id DyyinRELynxParams(id object,SEL selector,id models,BOOL result) {
    id params=((id(*)(id,SEL,id,BOOL))DyyinREOrigLynxParams)(object,selector,models,result);
    [[DyyinRECoordinatorV103 shared] registerFragment:object];
    id store=DyyinREModelValue(object,@"store");
    [[DyyinRECoordinatorV103 shared] receiveList:models store:store room:DyyinREFragmentRoom(object) account:objc_getAssociatedObject(object,&DyyinREAccountKey) session:objc_getAssociatedObject(store,&DyyinREStoreSessionKey)];
    return params;
}
static void DyyinREResultArray(id object,SEL selector,id result) {
    ((void(*)(id,SEL,id))DyyinREOrigResultArray)(object,selector,result);
    [[DyyinRECoordinatorV103 shared] registerStore:object];
}
static void DyyinREStoreMount(id object,SEL selector) {
    objc_setAssociatedObject(object,&DyyinREStoreSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
    objc_setAssociatedObject(object,&DyyinREListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(object,&DyyinREFetchKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void(*)(id,SEL))DyyinREOrigStoreMount)(object,selector);
    [[DyyinRECoordinatorV103 shared] registerStore:object];
}
static void DyyinREStoreRoom(id object,SEL selector,id room) {
    ((void(*)(id,SEL,id))DyyinREOrigStoreRoom)(object,selector,room);
    [[DyyinRECoordinatorV103 shared] registerStore:object];
}
static void DyyinREStoreQueue(id object,SEL selector,id queue) {
    ((void(*)(id,SEL,id))DyyinREOrigStoreQueue)(object,selector,queue);
    [[DyyinRECoordinatorV103 shared] registerStore:object];
}
static void DyyinREFetch(id object,SEL selector) {
    [[DyyinRECoordinatorV103 shared] registerStore:object];
    objc_setAssociatedObject(object,&DyyinREFetchKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    void *previous=DyyinREFetchStore; DyyinREFetchStore=(__bridge void *)object;
    @try { ((void(*)(id,SEL))DyyinREOrigFetch)(object,selector); }
    @finally { DyyinREFetchStore=previous; }
}
static id DyyinREFetchAPI(id object,SEL selector,id room) {
    id signal=((id(*)(id,SEL,id))DyyinREOrigFetchAPI)(object,selector,room);
    id store=(__bridge id)DyyinREFetchStore;
    Class signalClass=NSClassFromString(@"RACSignal");
    if (!store || !signalClass || ![signal isKindOfClass:signalClass] || !DyyinRECan(signal,@"doNext:","@","@")) return signal;
    NSString *roomID=DyyinLiveContextRoomID(room), *account=[DyyinCurrentAccountID() copy];
    if (!roomID.length || !account.length) return signal;
    __weak id weakStore=store; id session=objc_getAssociatedObject(store,&DyyinREStoreSessionKey);

    @try {
        id observed=((id(*)(id,SEL,id))objc_msgSend)(signal,NSSelectorFromString(@"doNext:"),^(id models) {
            [[DyyinRECoordinatorV103 shared] receiveList:models store:weakStore room:roomID account:account session:session];
        });
        return observed ?: signal;
    } @catch (__unused NSException *e) { return signal; }
}
static void DyyinRELayout(id object,SEL selector) {
    ((void(*)(id,SEL))DyyinREOrigLayout)(object,selector);
    if (![objc_getAssociatedObject(object,&DyyinREHostInactiveKey) boolValue] && DyyinREHostVisible(object))
        DyyinREMain(^{ [[DyyinRECoordinatorV103 shared] enter:object]; });
}
static IMP DyyinREOrigTouchEvent;
static BOOL DyyinREObserveTouchEvent(id emitter, SEL cmd, id event) {
    DyyinRECoordinatorV103 *c=NSThread.isMainThread ? [DyyinRECoordinatorV103 shared] : nil;
    if (c && DyyinBool(@"redEnvelope.enabled")) {
        @try { [c officialTouch:event]; } @catch (__unused NSException *error) {}
    }
    return ((BOOL(*)(id,SEL,id))DyyinREOrigTouchEvent)(emitter,cmd,event);
}
static IMP DyyinREOrigEntranceTap;
static void DyyinREEntranceTap(id object,SEL selector) {
    DyyinRECoordinatorV103 *c=[DyyinRECoordinatorV103 shared];
    id owner=[c modernSource] ? c.manager : c.fragment;
    if (!NSThread.isMainThread || c.callingOpen || DyyinREModelValue(owner,@"smallRedEnvelopeView")!=object ||
        ![c nativeEntranceAttached]) { ((void(*)(id,SEL))DyyinREOrigEntranceTap)(object,selector); return; }
    if ([c modernSource]) [c modernOpenedManually:owner]; else [c manualOpen:owner];
    DyyinREQuietPerformManual(^{ ((void(*)(id,SEL))DyyinREOrigEntranceTap)(object,selector); });
}
static IMP DyyinREOrigManagerCreate, DyyinREOrigManagerReady, DyyinREOrigManagerMessage;
static void DyyinREManagerMessage(id object,SEL selector,id message) {
    ((void(*)(id,SEL,id))DyyinREOrigManagerMessage)(object,selector,message);
    Class cls=NSClassFromString(@"HTSLiveLuckyBoxMessage");
    if (cls && [message isKindOfClass:cls]) [[DyyinRECoordinatorV103 shared] nativeBoxChanged:object];
}
static void DyyinREManagerCreate(id object,SEL selector,id data,id animation,BOOL show) {
    ((void(*)(id,SEL,id,id,BOOL))DyyinREOrigManagerCreate)(object,selector,data,animation,show);
    [[DyyinRECoordinatorV103 shared] nativeBoxChanged:object];
}
static void DyyinREManagerReady(id object,SEL selector) {
    ((void(*)(id,SEL))DyyinREOrigManagerReady)(object,selector);
    [[DyyinRECoordinatorV103 shared] nativeBoxChanged:object];
}
static IMP DyyinREOrigManagerOpen, DyyinREOrigManagerRemove;
static void DyyinREManagerRemove(id object,SEL selector) {
    BOOL existed=DyyinREModelValue(object,@"smallRedEnvelopeView")!=nil;
    ((void(*)(id,SEL))DyyinREOrigManagerRemove)(object,selector);
    if (existed && !DyyinREModelValue(object,@"smallRedEnvelopeView")) [[DyyinRECoordinatorV103 shared] entranceRemoved:object];
}
static void DyyinREManagerOpen(id object,SEL selector) {
    DyyinRECoordinatorV103 *c=[DyyinRECoordinatorV103 shared];
    if (c.callingOpen || !NSThread.isMainThread) { ((void(*)(id,SEL))DyyinREOrigManagerOpen)(object,selector); return; }
    [c modernOpenedManually:object];
    DyyinREQuietPerformManual(^{ ((void(*)(id,SEL))DyyinREOrigManagerOpen)(object,selector); });
}
static IMP DyyinREOrigManagerBind, DyyinREOrigManagerRoom, DyyinREOrigManagerSubscribe, DyyinREOrigBackend;
static void DyyinREManagerBind(id object, SEL selector) {
    ((void(*)(id,SEL))DyyinREOrigManagerBind)(object,selector);
    [[DyyinRECoordinatorV103 shared] registerManager:object reset:YES];
}
static void DyyinREManagerRoom(id object, SEL selector, id room) {
    ((void(*)(id,SEL,id))DyyinREOrigManagerRoom)(object,selector,room);
    [[DyyinRECoordinatorV103 shared] registerManager:object reset:NO];
}
static void DyyinREManagerSubscribe(id object, SEL selector) {
    [[DyyinRECoordinatorV103 shared] registerManager:object reset:NO];
    void *previous=DyyinREBackendManager; DyyinREBackendManager=(__bridge void *)object;
    @try { ((void(*)(id,SEL))DyyinREOrigManagerSubscribe)(object,selector); }
    @finally { DyyinREBackendManager=previous; }
}
static void DyyinREBackend(id object, SEL selector, DyyinREBackendFinish completion) {

    DyyinREBackendFinish nativeFinish=[completion copy];
    id manager=(__bridge id)DyyinREBackendManager;
    if (!manager) { ((void(*)(id,SEL,DyyinREBackendFinish))DyyinREOrigBackend)(object,selector,nativeFinish); return; }
    __weak id weakManager=manager;
    NSString *room=[DyyinRERoomID(DyyinREModelValue(manager,@"roomModel")) copy];
    NSString *account=[objc_getAssociatedObject(manager,&DyyinREAccountKey) copy];
    id session=objc_getAssociatedObject(manager,&DyyinREManagerSessionKey);
    BOOL wasGuest=DyyinLiveIdentityGuestForRoom(room);
    DyyinREBackendFinish observed=[^(BOOL success,id response,id bizResponse,long long now,double nativeTimeInterval) {
        if (nativeFinish) nativeFinish(success,response,bizResponse,now,nativeTimeInterval);
        if (success && !wasGuest) [[DyyinRECoordinatorV103 shared] receiveBackend:response manager:weakManager room:room account:account session:session now:now];
    } copy];
    ((void(*)(id,SEL,DyyinREBackendFinish))DyyinREOrigBackend)(object,selector,observed);
}
static void DyyinREInstall(NSString *name, NSString *method, const char *args, IMP replacement, IMP *original) {
    if (*original) return;
    Class cls=NSClassFromString(name); SEL selector=NSSelectorFromString(method);
    BOOL installed=DyyinRESignature(cls,selector,"v",args) && DyyinHook(cls,selector,replacement,original);
    DyyinRecordHook([NSString stringWithFormat:@"红包 / %@.%@",name,method],installed);
}
void DyyinInstallRedEnvelopeHooks(void) {
    DyyinREMain(^{
        DyyinREInstallQuietHooks();
        if (!DyyinREOrigTouchEvent) {
            Class emitter=NSClassFromString(@"LynxEventEmitter"); SEL event=NSSelectorFromString(@"dispatchTouchEvent:");
            BOOL ok=DyyinRESignature(emitter,event,"Bc","@") && DyyinHook(emitter,event,(IMP)DyyinREObserveTouchEvent,&DyyinREOrigTouchEvent);
            DyyinRecordHook(@"红包 / 手动点击观察",ok);
        }
        static dispatch_once_t once; dispatch_once(&once,^{
            [DyyinPreferences() registerDefaults:@{@"redEnvelope.enabled":@NO,@"redEnvelope.autoClaim":@NO,
                @"redEnvelope.showEntry":@YES,@"redEnvelope.cardX":@1.0,@"redEnvelope.cardY":@0.45}];
        });
        DyyinREInstall(@"IESLiveRedEnvelopeLynxBaseView",@"onTapped","",(IMP)DyyinREEntranceTap,&DyyinREOrigEntranceTap);
        DyyinREInstall(@"IESLiveLuckyBoxServiceManager",@"createLuckyBoxShortTouchItem:aniViewData:isShowEntranceAnimation:","@@B",(IMP)DyyinREManagerCreate,&DyyinREOrigManagerCreate);
        DyyinREInstall(@"IESLiveLuckyBoxServiceManager",@"shortTouchIsReady","",(IMP)DyyinREManagerReady,&DyyinREOrigManagerReady);
        DyyinREInstall(@"IESLiveLuckyBoxServiceManager",@"messageReceived:","@",(IMP)DyyinREManagerMessage,&DyyinREOrigManagerMessage);
        DyyinREInstall(@"IESLiveLuckyBoxServiceManager",@"openGrabLuckyBoxView","",(IMP)DyyinREManagerOpen,&DyyinREOrigManagerOpen);
        DyyinREInstall(@"IESLiveLuckyBoxServiceManager",@"removeLuckyBoxShortTouchItem","",(IMP)DyyinREManagerRemove,&DyyinREOrigManagerRemove);
        DyyinREInstall(@"IESLiveLuckyBoxServiceManager",@"bindService","",(IMP)DyyinREManagerBind,&DyyinREOrigManagerBind);
        DyyinREInstall(@"IESLiveLuckyBoxServiceManager",@"setRoomModel:","@",(IMP)DyyinREManagerRoom,&DyyinREOrigManagerRoom);
        DyyinREInstall(@"IESLiveLuckyBoxServiceManager",@"subscribeBackend","",(IMP)DyyinREManagerSubscribe,&DyyinREOrigManagerSubscribe);
        DyyinREInstall(@"IESLiveRedEnvelopeBackendServiceImpl",@"requestRedEnvelopeBackEndData:","@",(IMP)DyyinREBackend,&DyyinREOrigBackend);
        DyyinREInstall(@"IESLiveAudienceViewController",@"viewDidLayoutSubviews","",(IMP)DyyinRELayout,&DyyinREOrigLayout);
        DyyinREInstall(@"HTSRedEnvelopeStore",@"componentMount","",(IMP)DyyinREStoreMount,&DyyinREOrigStoreMount);
        DyyinREInstall(@"HTSRedEnvelopeStore",@"didUpdateRoom:","@",(IMP)DyyinREStoreRoom,&DyyinREOrigStoreRoom);
        DyyinREInstall(@"HTSRedEnvelopeStore",@"setRedEnvelopeQueue:","@",(IMP)DyyinREStoreQueue,&DyyinREOrigStoreQueue);
        DyyinREInstall(@"HTSRedEnvelopeStore",@"fetchAllRedEnvelopesInRoom","",(IMP)DyyinREFetch,&DyyinREOrigFetch);
        DyyinREInstall(@"HTSRedEnvelopeStore",@"setResultArray:","@",(IMP)DyyinREResultArray,&DyyinREOrigResultArray);
        if (!DyyinREOrigLynxParams) {
            Class cls=NSClassFromString(@"IESLiveRedEnvelopeFragment"); SEL sel=NSSelectorFromString(@"getLynxRedenvelopViwParms:isShowResult:");
            BOOL ok=DyyinRESignature(cls,sel,"@","@B") && DyyinHook(cls,sel,(IMP)DyyinRELynxParams,&DyyinREOrigLynxParams);
            DyyinRecordHook(@"红包 / Lynx分页列表",ok);
        }
        if (!DyyinREOrigFetchAPI) {
            Class cls=NSClassFromString(@"IESLiveRevenuePlayRedEnvelopeAPIImpl"); SEL sel=NSSelectorFromString(@"fetchAllRedEnvelopesWithRoomId:");
            BOOL ok=DyyinRESignature(cls,sel,"@","@") && DyyinHook(cls,sel,(IMP)DyyinREFetchAPI,&DyyinREOrigFetchAPI);
            DyyinRecordHook(@"红包 / 全量列表信号",ok);
        }
        DyyinREInstall(@"IESLiveAudienceViewController",@"viewDidAppear:","B",(IMP)DyyinREAppear,&DyyinREOrigAppear);
        DyyinREInstall(@"IESLiveAudienceViewController",@"didEnterRoom:","@",(IMP)DyyinREEnter,&DyyinREOrigEnter);
        DyyinREInstall(@"IESLiveAudienceViewController",@"didCloseRoom:closeType:","@q",(IMP)DyyinREClosed,&DyyinREOrigClosed);
        DyyinREInstall(@"IESLiveAudienceViewController",@"onStartLeaveRoomAnimation","",(IMP)DyyinRELeave,&DyyinREOrigLeave);
        DyyinREInstall(@"IESLiveAudienceViewController",@"roomWillResignActive:","@",(IMP)DyyinREResign,&DyyinREOrigResign);
        DyyinREInstall(@"IESLiveAudienceViewController",@"roomDidBecomeActive:","@",(IMP)DyyinREActive,&DyyinREOrigActive);
        DyyinREInstall(@"IESLiveRedEnvelopeFragment",@"setRoom:componentContext:trackContext:","@@@",(IMP)DyyinRERoomBind,&DyyinREOrigRoomBind);
        DyyinREInstall(@"IESLiveRedEnvelopeFragment",@"remoteRoomDataReady:","@",(IMP)DyyinRERemoteReady,&DyyinREOrigRemoteReady);
        DyyinREInstall(@"IESLiveRedEnvelopeFragment",@"componentMount","",(IMP)DyyinREMount,&DyyinREOrigMount);
        DyyinREInstall(@"IESLiveRedEnvelopeFragment",@"componentBindService","",(IMP)DyyinREBindFragment,&DyyinREOrigBind);
        DyyinREInstall(@"IESLiveRedEnvelopeFragment",@"componentUnmount","",(IMP)DyyinREUnmount,&DyyinREOrigUnmount);
        DyyinREInstall(@"IESLiveRedEnvelopeFragment",@"setStore:","@",(IMP)DyyinRESetStore,&DyyinREOrigSetStore);
        DyyinREInstall(@"IESLiveRedEnvelopeFragment",@"showRedEnvelopeViewWith:","@",(IMP)DyyinREShow,&DyyinREOrigShow);
        DyyinREInstall(@"IESLiveRedEnvelopeFragment",@"showRedEnvelopeView","",(IMP)DyyinREShowDefault,&DyyinREOrigShowDefault);
        DyyinREInstall(@"IESLiveRedEnvelopeFragment",@"showLynxRedEnvelopeView:","@",(IMP)DyyinRELynx,&DyyinREOrigLynx);
        if (!DyyinREOrigHybrid) {
            Class router=NSClassFromString(@"IESLiveInternalRouterImpl");
            SEL selector=NSSelectorFromString(@"openHybridWithScheme:eventParams:customGlobalProps:playCompleteWithStats:");
            BOOL ok=DyyinRESignature(router,selector,"@","@@@@") && DyyinHook(router,selector,(IMP)DyyinREOpenHybrid,&DyyinREOrigHybrid);
            DyyinRecordHook(@"红包 / 官方面板容器",ok);
        }
        DyyinRECoordinatorV103 *c=[DyyinRECoordinatorV103 shared]; if (!c.host) [c discoverHost]; [c refresh];
    });
}
void DyyinRefreshRedEnvelopes(void) {
    atomic_store(&DyyinREStopped,false);
    DyyinREMain(^{ DyyinRECoordinatorV103 *c=[DyyinRECoordinatorV103 shared]; if (!c.host) [c discoverHost]; [c refresh]; });
}
void DyyinStopRedEnvelopes(void) {
    atomic_store(&DyyinREStopped,true);
    DyyinREMain(^{ DyyinRECoordinatorV103 *c=[DyyinRECoordinatorV103 shared];
        [c cancel:DyyinREAnonymous() ? DyyinREReasonAnonymous : DyyinREReasonStopped]; [c refresh]; });
}
NSString *DyyinRedEnvelopeStatusSummary(void) {
    __block NSString *status;
    void (^read)(void)=^{
        if (!DyyinBool(@"redEnvelope.enabled")) status=@"未开启";
        else if (DyyinREAnonymous()) status=DyyinREReasonText(DyyinREReasonAnonymous);
        else if (DyyinLiveIdentityBlocksAutomation()) status=DyyinREReasonText(DyyinREReasonIdentity);
        else if (atomic_load(&DyyinREStopped)) status=DyyinREReasonText(DyyinREReasonStopped);
        else if (!DyyinBool(@"redEnvelope.enabled")) status=@"未开启";
        else status=[DyyinRECoordinatorV103 shared].status;
    };
    if (NSThread.isMainThread) read(); else dispatch_sync(dispatch_get_main_queue(),read);
    return status ?: @"等待进入直播间";
}
void DyyinPresentRedEnvelopeHistory(UIViewController *source) {
    DyyinREMain(^{ DyyinPresentController(source,[DyyinRedEnvelopeHistoryControllerV103 new]); });
}
