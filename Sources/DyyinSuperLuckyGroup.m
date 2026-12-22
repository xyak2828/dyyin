// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinSuperLuckyGroup.h"
#import "DyyinSuperLuckyNative.h"
#import "DyyinSuperLuckyOfficial.h"
#import "DyyinSuperLuckyFollowScope.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinLiveTools.h"
#import "DyyinLiveOverlays.h"
#import "DyyinLiveIdentity.h"
#import "DyyinCore.h"
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

static NSString *SLGComment(NSArray *conditions) {
    if (![conditions isKindOfClass:NSArray.class] || conditions.count!=1) return nil;
    NSDictionary *c=conditions.firstObject;
    if (![c isKindOfClass:NSDictionary.class] || ![[c objectForKey:@"type"] isEqual:@3]) return nil;
    NSString *text=[c objectForKey:@"content"];
    if (![text isKindOfClass:NSString.class] || !text.length || text.length>500 ||
        ![text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return nil;
    for (NSString *key in @[@"giftId",@"giftCount",@"needDiamondCount",@"minFansLevel"]) {
        id v=[c objectForKey:key]; if (![v isKindOfClass:NSNumber.class] || [v doubleValue]!=0) return nil;
    }
    for (NSString *key in @[@"description_p",@"remarks"]) {
        id raw=[c objectForKey:key]; if (raw && ![raw isKindOfClass:NSString.class]) return nil;
        NSString *metadata=[(raw ?: @"") stringByReplacingOccurrencesOfString:text withString:@""];

        for (NSString *word in @[@"购买",@"下单",@"支付",@"送礼",@"关注",@"粉丝",@"会员",@"消费",@"观看",@"订阅",@"等级",@"绑定",@"收藏",@"分享",@"入团"])
            if ([metadata containsString:word]) return nil;
    }
    return text;
}

static BOOL SLGCan(id object,NSString *name,const char *result,const char *args) {
    NSMethodSignature *s=[object methodSignatureForSelector:NSSelectorFromString(name)];
    if (!s || !strchr(result,*s.methodReturnType) || s.numberOfArguments!=strlen(args)+2) return NO;
    for (NSUInteger i=0;i<strlen(args);i++) if (*[s getArgumentTypeAtIndex:i+2]!=args[i]) return NO;
    return YES;
}
static NSString *SLGID(id value) {
    if ([value isKindOfClass:NSNumber.class]) {
        if (!strchr("sSiIlLqQ",*[value objCType])) return nil;
        value=[value stringValue];
    }
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length]>32) return nil;
    BOOL positive=NO;
    for (NSUInteger i=0;i<[value length];i++) { unichar c=[value characterAtIndex:i]; if(c<'0' || c>'9') return nil; positive|=c!='0'; }
    return positive ? value : nil;
}
static NSDictionary *SLGBinding(id fragment) {
    id lottery=DyyinRead(DyyinRead(fragment,@"store"),@"currentLottery");
    NSString *account=DyyinCurrentAccountID();
    NSString *room=SLGID(DyyinRead(lottery,@"roomIdStr")) ?: SLGID(DyyinRead(lottery,@"roomId"));
    NSString *activity=SLGID(DyyinRead(lottery,@"lotteryIdStr")) ?: SLGID(DyyinRead(lottery,@"lotteryId"));
    return account.length && room && activity ? @{@"account":account,@"room":room,@"activity":activity} : nil;
}
static char SLGPanelContextKey;
static IMP SLGOriginalPanel;
static void SLGPanelSet(id fragment,SEL cmd,id panel) {
    NSDictionary *binding=SLGBinding(fragment);
    ((void (*)(id,SEL,id))SLGOriginalPanel)(fragment,cmd,panel);
    if (panel) objc_setAssociatedObject(panel,&SLGPanelContextKey,binding,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static NSArray *SLGViews(UIView *root) {
    if (!root) return @[]; NSMutableArray *views=[NSMutableArray arrayWithObject:root];
    for (NSUInteger i=0;i<views.count && views.count<=512;i++) [views addObjectsFromArray:((UIView *)[views objectAtIndex:i]).subviews];
    return views.count<=512 ? views : @[];
}
static NSString *SLGText(UIView *root) {
    NSMutableArray *texts=[NSMutableArray new];
    for (UIView *v in SLGViews(root)) {
        BOOL visible=YES;
        for (UIView *p=v;p;p=p.superview) { if(p.hidden || p.alpha<.01) { visible=NO; break; } if(p==root) break; }
        if (!visible) continue;
        id value=DyyinRead(v,@"text") ?: DyyinRead(DyyinRead(v,@"textRenderer"),@"attrStr") ?: v.accessibilityLabel;
        if ([value isKindOfClass:NSAttributedString.class]) value=[value string];
        if ([value isKindOfClass:NSString.class] && [value length]<2048) [texts addObject:value];
    }
    return [[[texts componentsJoinedByString:@" "] componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
NSDictionary *DyyinSLGroupTick(UIViewController *host,NSString *room,BOOL active,BOOL mayAct,DyyinTaskTiming timing,double watched) {
    if (!active || !NSThread.isMainThread || !DyyinBool(@"superLucky.enabled") ||
        ![room isEqual:DyyinLiveContextRoomID(host)] || !DyyinLiveToolsOwnerIsCurrent(host,room) ||
        DyyinLiveIdentityBlocksAutomationForRoom(room)) return nil;
    NSString *account=DyyinCurrentAccountID(); if (!account.length) return nil;
    id fragment=DyyinSLNativeGroupFragment(host,room); if (!fragment) return nil;
    NSDictionary *binding=SLGBinding(fragment);
    if (![account isEqual:[binding objectForKey:@"account"]] || ![room isEqual:[binding objectForKey:@"room"]]) return nil;
    id lottery=DyyinRead(DyyinRead(fragment,@"store"),@"currentLottery");
    NSString *identifier=[binding objectForKey:@"activity"];
    static NSMutableDictionary *ledger; static NSMutableArray *order;
    if (!ledger) { ledger=[NSMutableDictionary new]; order=[NSMutableArray new]; }
    NSString *key=[NSString stringWithFormat:@"%@/%@/%@",account,room,identifier];
    NSMutableDictionary *record=[ledger objectForKey:key]; double now=NSProcessInfo.processInfo.systemUptime;
    if (!record) {
        record=[@{@"created":@(now)} mutableCopy]; [ledger setObject:record forKey:key]; [order addObject:key];
        while (order.count>128) { [ledger removeObjectForKey:order.firstObject]; [order removeObjectAtIndex:0]; }
    }
    NSMutableArray *conditions=[NSMutableArray new]; id raw=DyyinRead(lottery,@"conditionsArray");
    if ([raw isKindOfClass:NSArray.class] && [raw count]<=32) for (id condition in raw) {
        NSMutableDictionary *row=[NSMutableDictionary new];
        for (NSString *field in @[@"type",@"content",@"giftId",@"giftCount",@"needDiamondCount",@"minFansLevel"])
            [row setObject:DyyinRead(condition,field) ?: NSNull.null forKey:field];
        for (NSString *field in @[@"description_p",@"remarks"]) { id v=DyyinRead(condition,field); if(v) [row setObject:v forKey:field]; }
        [conditions addObject:row];
    }
    NSString *comment=SLGComment(conditions);
    id endValue=DyyinRead(lottery,@"drawTime"),serverValue=DyyinRead(lottery,@"currentTime");
    double end=[endValue isKindOfClass:NSNumber.class] ? [endValue doubleValue] : 0;
    double server=[serverValue isKindOfClass:NSNumber.class] ? [serverValue doubleValue] : 0;
    BOOL clock=isfinite(end) && isfinite(server) && server>1e9 && end>1e9 && end<1e11;
    if (clock && ![[record objectForKey:@"server"] isEqual:@(server)]) { [record setObject:@(server) forKey:@"server"]; [record setObject:@(now) forKey:@"sampleAt"]; }
    double remaining=clock ? MAX(0,end-server-MAX(0,now-[[record objectForKey:@"sampleAt"] doubleValue])) : 0;
    id panel=DyyinRead(fragment,@"hybridLotteryPanel");
    BOOL bound=[binding isEqual:objc_getAssociatedObject(panel,&SLGPanelContextKey)];
    UIView *page=bound ? ([panel isKindOfClass:UIView.class] ? panel : DyyinRead(panel,@"kitView") ?: DyyinRead(panel,@"viewIfLoaded")) : nil;
    if (![page isKindOfClass:UIView.class] || !page.window || !host.viewIfLoaded.window ||
        page.window.windowScene!=host.viewIfLoaded.window.windowScene) page=nil;
    NSString *text=SLGText(page);
    BOOL joined=[[record objectForKey:@"joined"] boolValue] || (SLGCan(fragment,@"userHasParticipatedCurrentVote","Bc","") &&
        ((BOOL (*)(id,SEL))objc_msgSend)(fragment,NSSelectorFromString(@"userHasParticipatedCurrentVote")));
    joined=joined || (page && [text containsString:@"参与成功等待开奖"]);
    NSString *status=joined ? @"joined" : @"waiting",*message=joined ? @"团购福袋已参与，请留在直播间等待开奖" : @"正在读取团购福袋条件";
    if (!joined && clock && remaining<=2) { status=@"skipped"; message=@"团购福袋抽奖剩余时间不足，请等待下一轮"; }
    else if (!joined && !comment) { status=conditions.count ? @"skipped" : @"waiting"; message=conditions.count ? @"团购福袋含未确认的附加条件，已跳过" : @"团购福袋完整条件尚未同步，等待官方数据"; }
    else if (!joined && !clock) message=@"等待官方同步团购开奖时间";

    if (!joined && ![status isEqual:@"skipped"] && ![[record objectForKey:@"sent"] boolValue] &&
        DyyinTaskWait(timing,clock ? remaining : -1,watched)>0) {
        mayAct=NO; message=@"等待设定的自动参与时间";
    }
    if (!joined && ![status isEqual:@"skipped"] && mayAct) {
        double delay=MAX(0,MIN(5,DyyinNumber(@"superLucky.delay")));
        BOOL verifyAgain=[[record objectForKey:@"sent"] boolValue] && ![record objectForKey:@"verifyOpened"] &&
            now-[[record objectForKey:@"sentAt"] doubleValue]>=1;
        if (!page && ((![[record objectForKey:@"sent"] boolValue] && ![record objectForKey:@"opened"]) || verifyAgain) && !host.presentedViewController &&
            !DyyinLiveAssistantPresentationBlocksAutomation(host) && SLGCan(fragment,@"lotteryItemClick","v","")) {
            [record setObject:@YES forKey:verifyAgain ? @"verifyOpened" : @"opened"];
            ((void (*)(id,SEL))objc_msgSend)(fragment,NSSelectorFromString(@"lotteryItemClick"));
            message=verifyAgain ? @"正在查看官方团购参与结果" : @"正在载入官方团购福袋任务";
        } else if (page && comment && clock && remaining>delay+2 && ![[record objectForKey:@"sent"] boolValue] &&
            now-[[record objectForKey:@"created"] doubleValue]>=delay) {
            NSString *clean=[[comment componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
            if ([text containsString:clean] && [text containsString:@"参与任务"] && [text containsString:@"发送评论参与抽奖"]) {
                [record setObject:@YES forKey:@"sent"];
                id previous=DyyinSLPushTaskContext(DyyinSLNativeTaskContext(host,room,account));

                BOOL delivered=NO;
                @try { delivered=DyyinSLOPerformBoundTask(page,host,room,@"发送评论 参与抽奖"); }
                @finally { DyyinSLRestoreTaskContext(previous); }
                if (!delivered) { [record removeObjectForKey:@"sent"]; message=@"团购参与按钮尚不可操作，等待页面就绪"; }
                else { [record setObject:@(now) forKey:@"sentAt"]; message=@"评论操作已提交，等待官方确认参与"; }
            }
        }
    }
    if (!joined && [[record objectForKey:@"sent"] boolValue] && ![status isEqual:@"skipped"])
        message=@"评论操作已提交，等待官方确认参与；不会重复发送";
    if (joined) [record setObject:@YES forKey:@"joined"];
    NSMutableDictionary *state=[@{@"accountID":account,@"roomID":room,@"activityID":[@"group:" stringByAppendingString:identifier],
        @"title":@"团购福袋",@"kind":@"group",@"status":status,@"statusText":message,@"reasonText":message,
        @"hasParticipated":@(joined),@"detail":@{},@"tasks":comment ? @[@{@"desc":[@"发送评论：" stringByAppendingString:comment],@"fulfilled":@(joined)}] : @[]} mutableCopy];
    if (clock) [state setObject:@(remaining) forKey:@"remainingSeconds"];
    return state;
}
void DyyinInstallSLGroupHooks(void) {
    if (SLGOriginalPanel) return;
    Class cls=NSClassFromString(@"IESLiveLotteryFragment"); SEL sel=NSSelectorFromString(@"setHybridLotteryPanel:");
    Method m=class_getInstanceMethod(cls,sel); BOOL ok=NO;
    if (m) {
        NSMethodSignature *s=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
        ok=*s.methodReturnType=='v' && s.numberOfArguments==3 && *[s getArgumentTypeAtIndex:2]=='@' &&
            DyyinHook(cls,sel,(IMP)SLGPanelSet,&SLGOriginalPanel);
    }
    DyyinRecordHook(@"超级福袋 / 团购官方页面绑定",ok);
}
