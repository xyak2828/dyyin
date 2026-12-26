// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveTaskTiming.h"
#import "DyyinDrawReminder.h"
#import "DyyinLuckyBag.h"
#import "DyyinDrawResultPolicy.h"
#import "DyyinLuckyPolicy.h"
#import "DyyinLuckyClock.h"
#import "DyyinCore.h"
#import "DyyinLiveFloatingButton.h"
#import "DyyinLiveEntries.h"
#import "DyyinLiveTools.h"
#import "DyyinLiveIdentity.h"
#import "DyyinLiveOverlays.h"
#import "DyyinLiveOverlayPolicy.h"
#import "DyyinAvatar.h"
#import <WebKit/WebKit.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static NSNotificationName const DyyinLuckyStateChanged = @"DyyinLuckyStateChanged";
static char DyyinLuckyComponentAccountKey;
static char DyyinLuckyComponentMountKey;
static char DyyinLuckyComponentRetiredKey;
static char DyyinLuckyClockSampleKey;
static char DyyinLuckyComponentRoomKey;
static char DyyinLuckyQuietRequestKey;
static char DyyinLuckyAuthorizationKey;
static BOOL DyyinLuckyQuietHooksReady;
static NSString *DyyinLuckyRouteToken;
static void DyyinMarkLiveComponent(id component) {
    objc_setAssociatedObject(component, &DyyinLuckyComponentRetiredKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(component, &DyyinLuckyComponentAccountKey, DyyinCurrentAccountID() ?: @"", OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(component, &DyyinLuckyComponentMountKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@protocol DyyinLuckyTouchInitializingV103 <NSObject>
- (instancetype)initWithName:(NSString *)name targetTag:(long long)tag;
@end
@protocol DyyinLuckyContextInitializingV103 <NSObject>
- (instancetype)initWithState:(long long)state enterSource:(long long)source type:(long long)type;
@end
static NSString *DyyinLiveString(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return @"";
}
static NSString *DyyinLiveID(id value) {
    NSString *s = DyyinLiveString(value);
    return s.length && ![s isEqualToString:@"0"] ? s : nil;
}
static void DyyinLiveMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block(); else dispatch_async(dispatch_get_main_queue(), block);
}
static char DyyinLuckyWebReadyKey, DyyinLuckyWebAttachedKey;
static void DyyinLuckyToast(NSString *text) {
    if (DyyinBool(@"lucky.enabled")) DyyinShowToast(@"lucky", text, NO, NO);
}
static const char *DyyinType(const char *type) {
    while (type && *type && strchr("rnNoORV", *type)) type++;
    return type ?: "";
}
static BOOL DyyinLiveSignature(Class cls, SEL sel, const char *result, const char *arguments) {
    Method method = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char buffer[32] = {0}; method_getReturnType(method, buffer, sizeof(buffer));
    if (!strchr(result, *DyyinType(buffer))) return NO;
    for (NSUInteger i = 0; i < strlen(arguments); i++) {
        method_getArgumentType(method, (unsigned int)i + 2, buffer, sizeof(buffer));
        char actual = *DyyinType(buffer), expected = arguments[i];
        if (expected == 'B' ? !(actual == 'B' || actual == 'c') :
            expected == 'q' ? !(actual == 'q' || actual == 'Q') : actual != expected) return NO;
    }
    return YES;
}
static BOOL DyyinLiveCanCall(id object, NSString *selector, const char *result, const char *arguments) {
    if (!object) return NO;
    SEL sel = NSSelectorFromString(selector);
    if (DyyinLiveSignature(object_getClass(object), sel, result, arguments)) return YES;
    @try {
        NSMethodSignature *signature = [object methodSignatureForSelector:sel];
        if (!signature || signature.numberOfArguments != strlen(arguments) + 2 ||
            !strchr(result, *DyyinType(signature.methodReturnType))) return NO;
        for (NSUInteger i = 0; i < strlen(arguments); i++) {
            char actual = *DyyinType([signature getArgumentTypeAtIndex:i + 2]), expected = arguments[i];
            if (expected == 'B' ? !(actual == 'B' || actual == 'c') :
                expected == 'q' ? !(actual == 'q' || actual == 'Q') : actual != expected) return NO;
        }
        return YES;
    } @catch (__unused NSException *exception) { return NO; }
}
static id DyyinLiveObject(id object, NSString *key) {
    id value = DyyinRead(object,key); if (value) return value;
    if (!DyyinLiveCanCall(object,key,"@","")) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(key)); }
    @catch (__unused NSException *exception) { return nil; }
}
static void DyyinLiveCallVoid(id object, NSString *selector) {
    if (DyyinLiveCanCall(object, selector, "v", ""))
        ((void (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selector));
}
static BOOL DyyinLiveCallBool(id object, NSString *selector) {
    if (!DyyinLiveCanCall(object, selector, "Bc", "")) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(object, NSSelectorFromString(selector));
}
static NSString *DyyinLiveRoomID(id object) {
    NSString *identifier = DyyinLiveID(DyyinLiveObject(object, @"roomID")) ?: DyyinLiveID(DyyinLiveObject(object, @"roomIdStr")) ?:
           DyyinLiveID(DyyinRead(object, @"roomId"));
    id model = DyyinLiveObject(object, @"roomModel");
    if (!identifier && model != object) identifier = DyyinLiveID(DyyinRead(model,@"roomID")) ?:
        DyyinLiveID(DyyinRead(model,@"roomIdStr")) ?: DyyinLiveID(DyyinRead(model,@"roomId"));
    return identifier;
}
static NSString *DyyinFragmentRoomID(id component) {
    return DyyinLiveRoomID(DyyinLiveObject(component, @"room")) ?: DyyinLiveRoomID(DyyinLiveObject(component, @"roomService")) ?:
           DyyinLiveRoomID(DyyinLiveObject(DyyinLiveObject(component, @"store"), @"roomModel")) ?:
           DyyinLiveRoomID(DyyinLiveObject(DyyinLiveObject(component, @"store"), @"currentLottery")) ?:
           DyyinLiveRoomID(DyyinLiveObject(component, @"roomModel")) ?:
           objc_getAssociatedObject(component, &DyyinLuckyComponentRoomKey);
}
static BOOL DyyinLiveBindCommentRoom(id object, NSString *roomID) {
    if (!object || !roomID.length || [objc_getAssociatedObject(object,&DyyinLuckyComponentRetiredKey) boolValue]) return NO;
    NSString *room = DyyinFragmentRoomID(object);
    NSString *account = objc_getAssociatedObject(object,&DyyinLuckyComponentAccountKey);
    if ((room.length && ![room isEqual:roomID]) || (account && ![account isEqual:(DyyinCurrentAccountID() ?: @"")])) return NO;
    objc_setAssociatedObject(object,&DyyinLuckyComponentRoomKey,roomID,OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (!account) DyyinMarkLiveComponent(object);
    return YES;
}
static NSString *DyyinLotteryID(id lottery) {
    return DyyinLiveID(DyyinRead(lottery, @"lotteryIdStr")) ?: DyyinLiveID(DyyinRead(lottery, @"lotteryId"));
}
static NSArray *DyyinLuckyConditionSnapshot(id lottery) {
    id conditions = DyyinRead(lottery,@"conditionsArray");
    if (![conditions isKindOfClass:NSArray.class] || [conditions count] > 32) return nil;
    NSMutableArray *snapshot = [NSMutableArray new];
    for (id condition in conditions) {
        NSMutableDictionary *fields = [NSMutableDictionary new];
        for (NSString *key in @[@"type",@"content",@"description_p",@"remarks",@"giftId",@"giftCount",@"needDiamondCount",@"minFansLevel",@"giftName",@"bizInfo"])
            fields[key] = DyyinRead(condition,key) ?: NSNull.null;
        [snapshot addObject:fields];
    }
    return snapshot;
}

static BOOL DyyinLuckyNoOtherGift(id rule) {
    for (NSString *key in @[@"giftName",@"bizInfo"]) {
        id raw=DyyinRead(rule,key);
        if (!raw || raw==NSNull.null) continue;
        if (![raw isKindOfClass:NSString.class]) return NO;
        NSString *text=[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length && !([key isEqual:@"bizInfo"] && [text isEqual:@"{}"])) return NO;
    }
    return YES;
}
static BOOL DyyinLuckyFanRule8(id condition) {
    if (!DyyinLuckyNoOtherGift(condition) || ![DyyinRead(condition,@"type") isEqual:@8] || ![DyyinRead(condition,@"needDiamondCount") isEqual:@1]) return NO;
    for (NSString *key in @[@"giftCount",@"giftId",@"minFansLevel"]) {
        id value=DyyinRead(condition,key);
        if (value && value!=NSNull.null && ![value isEqual:@0]) return NO;
    }
    BOOL fan=NO;
    for (NSString *key in @[@"description_p",@"remarks",@"content"]) {
        NSString *value=DyyinLiveString(DyyinRead(condition,key));
        NSString *label=[[value componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
        if ([label hasPrefix:@"参与条件："] || [label hasPrefix:@"参与条件:"]) label=[label substringFromIndex:5];
        if (!label.length || [@[@"参与条件",@"已完成",@"未完成",@"已达成",@"未达成"] containsObject:label]) continue;
        if (![@[@"粉丝团",@"粉丝团点亮",@"点亮粉丝团",@"主播粉丝团",@"粉丝团成员",@"粉丝团用户",@"本主播粉丝团成员",@"加入粉丝团",@"加入主播粉丝团",@"加入主播的粉丝团",@"加入粉丝团（需1钻）",@"加入粉丝团(需1钻)",@"1钻加入粉丝团"] containsObject:label]) return NO;
        fan=YES;
    }
    return fan;
}
static BOOL DyyinLuckyFanCompanion(NSArray *conditions) {
    if (conditions.count!=3) return NO;
    BOOL fan=NO, command=NO, companion=NO;
    for (id condition in conditions) {
        id type=DyyinRead(condition,@"type");
        if ([type isEqual:@8]) { fan=DyyinLuckyFanRule8(condition); continue; }
        if ([type isEqual:@3]) {
            if (!DyyinLuckyNoOtherGift(condition)) return NO;
            NSUInteger size=DyyinLiveString(DyyinRead(condition,@"content")).length;
            command=size>0 && size<=500;
        } else if ([type isEqual:@6]) {
            if (!DyyinLuckyNoOtherGift(condition)) return NO;
            for (NSString *key in @[@"description_p",@"remarks",@"content"]) {
                NSString *text=[DyyinLiveString(DyyinRead(condition,key)) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (!text.length) continue;
                if (![@[@"点击参与",@"手动参与",@"开奖时在直播间",@"开奖时需在直播间",@"开奖时需在直播间内"] containsObject:text]) return NO;
            }
            companion=YES;
        } else return NO;
        for (NSString *key in @[@"giftCount",@"giftId",@"needDiamondCount",@"minFansLevel"]) {
            id value=DyyinRead(condition,key);
            if (value && value!=NSNull.null && ![value isEqual:@0]) return NO;
        }
    }
    return fan && command && companion;
}

static BOOL DyyinLuckyCommandCompanion(NSArray *conditions) {
    if (conditions.count!=2) return NO;
    BOOL hasCommand=NO, hasStatus=NO;
    for (id rule in conditions) {
        if (!DyyinLuckyNoOtherGift(rule)) return NO;
        for (NSString *key in @[@"giftCount",@"giftId",@"needDiamondCount",@"minFansLevel"]) {
            id value=DyyinRead(rule,key);
            if (value && value!=NSNull.null && ![value isEqual:@0]) return NO;
        }
        if ([DyyinRead(rule,@"type") isEqual:@3]) {
            NSUInteger size=DyyinLiveString(DyyinRead(rule,@"content")).length;
            hasCommand=size && size<=500;
        } else if ([DyyinRead(rule,@"type") isEqual:@6]) {
            for (NSString *key in @[@"description_p",@"remarks",@"content"]) {
                NSString *text=[DyyinLiveString(DyyinRead(rule,key)) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (text.length && ![@[@"参与条件",@"已达成",@"未达成",@"已完成",@"未完成",@"点击参与",@"手动参与",@"开奖时在直播间",@"开奖时需在直播间",@"开奖时需在直播间内"] containsObject:text]) return NO;
            }
            hasStatus=YES;
        }
    }
    return hasCommand && hasStatus;
}
static BOOL DyyinLuckyConditionsIncomplete(id lottery) {
    NSArray *conditions = DyyinLuckyConditionSnapshot(lottery);
    if (!conditions) return YES;
    if (DyyinLuckyFanCompanion(conditions) || DyyinLuckyCommandCompanion(conditions)) return NO;
    for (NSDictionary *condition in conditions) {
        id type = condition[@"type"];
        if (![type isKindOfClass:NSNumber.class]) return YES;
        NSString *content = DyyinLiveString(condition[@"content"]);
        if ([type integerValue] == 3 && (!content.length || content.length > 500)) return YES;
        BOOL text = content.length || DyyinLiveString(condition[@"description_p"]).length || DyyinLiveString(condition[@"remarks"]).length;
        BOOL constraint = NO;
        for (NSString *key in @[@"giftId",@"giftCount",@"needDiamondCount",@"minFansLevel"])
            if ([condition[key] isKindOfClass:NSNumber.class] && [condition[key] longLongValue] > 0) constraint = YES;
        if ([type integerValue] != 0 && !text && !constraint) return YES;
    }
    return NO;
}
static BOOL DyyinLuckyDetailsCoverSummary(id lottery, NSArray *summary) {
    NSArray *details = DyyinLuckyConditionSnapshot(lottery);
    BOOL companion=DyyinLuckyFanCompanion(summary) || DyyinLuckyCommandCompanion(summary);
    for (NSDictionary *item in summary) {
        id type = item[@"type"];
        if (![type isKindOfClass:NSNumber.class]) return NO;
        if (![type integerValue] || (companion && [type isEqual:@6])) continue;
        BOOL found = NO;
        for (NSDictionary *candidate in details) {
            if (![candidate[@"type"] isEqual:type]) continue;
            if ([type isEqual:@8] && (!DyyinLuckyFanRule8(candidate) ||
                ([item[@"needDiamondCount"] isKindOfClass:NSNumber.class] && [item[@"needDiamondCount"] doubleValue]>0 && !DyyinLuckyFanRule8(item)))) continue;
            id minimum = item[@"minFansLevel"], actual = candidate[@"minFansLevel"];
            if ([minimum isKindOfClass:NSNumber.class] && [minimum longLongValue] > 0 &&
                (![actual isKindOfClass:NSNumber.class] || [actual longLongValue] < [minimum longLongValue])) continue;
            found = YES; break;
        }
        if (!found) return NO;
    }
    return YES;
}
static NSString *DyyinLuckyConditionCaption(NSString *text) {
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([text hasPrefix:@"参与条件"]) text = [[text substringFromIndex:4] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"：: \n"]];
    return text ?: @"";
}
static BOOL DyyinLuckyContains(NSString *text, NSArray<NSString *> *words) {
    for (NSString *word in words) if ([text containsString:word]) return YES;
    return NO;
}
static long long DyyinLuckyCaptionLevel(NSString *text) {
    static NSRegularExpression *pattern; static dispatch_once_t once;
    dispatch_once(&once, ^{ pattern = [NSRegularExpression regularExpressionWithPattern:@"(?:([0-9]+)\\s*级|(?:等级|级别|Lv\\.?)\\s*[:：]?\\s*([0-9]+))" options:NSRegularExpressionCaseInsensitive error:nil]; });
    long long level=0;
    for (NSTextCheckingResult *match in [pattern matchesInString:text options:0 range:NSMakeRange(0,text.length)]) {
        for (NSUInteger i=1; i<match.numberOfRanges; i++) {
            NSRange range=[match rangeAtIndex:i];
            if (range.location!=NSNotFound) level=MAX(level,[[text substringWithRange:range] longLongValue]);
        }
    }
    return level;
}
static UIViewController *DyyinLiveControllerForView(UIView *view) {
    if (![view isKindOfClass:UIView.class] || !view.window) return nil;
    for (UIResponder *responder = view; responder; responder = responder.nextResponder)
        if ([responder isKindOfClass:UIViewController.class]) return (UIViewController *)responder;
    return nil;
}
static UIView *DyyinLiveVisibleView(id fragment) {
    id shortcut = DyyinRead(fragment, @"shortTouchitem");
    NSArray *candidates = @[DyyinRead(fragment, @"lotteryFloatingView") ?: NSNull.null,
        DyyinRead(shortcut, @"view") ?: NSNull.null, DyyinRead(shortcut, @"entranceView") ?: NSNull.null,
        DyyinRead(shortcut, @"control") ?: NSNull.null];
    for (UIView *view in candidates) {
        if (![view isKindOfClass:UIView.class] || !view.window || view.hidden || view.alpha < 0.01) continue;
        BOOL hidden = NO; for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview)
            if (ancestor.hidden || ancestor.alpha < 0.01) { hidden = YES; break; }
        if (hidden) continue;
        CGRect rect = [view convertRect:view.bounds toView:view.window];
        if (!CGRectIsEmpty(CGRectIntersection(rect, view.window.bounds))) return view;
    }
    return nil;
}
static NSString *DyyinLiveHostRoomID(id host) {
    return DyyinLiveRoomID(DyyinRead(host, @"roomModel")) ?:
        DyyinLiveRoomID(DyyinRead(DyyinRead(host, @"roomConfig"), @"roomModel"));
}
static BOOL DyyinLiveSameHierarchy(UIViewController *a, UIViewController *b) {
    if (!a || !b) return NO;
    for (UIViewController *controller = a; controller; controller = controller.parentViewController)
        if (controller == b) return YES;
    for (UIViewController *controller = b; controller; controller = controller.parentViewController)
        if (controller == a) return YES;
    return NO;
}
static double DyyinLiveDisplayedSeconds(id value) {
    NSString *text = DyyinLiveString(value);
    if (!text.length) return -1;
    static NSRegularExpression *clock, *seconds; static dispatch_once_t once;
    dispatch_once(&once, ^{
        clock = [NSRegularExpression regularExpressionWithPattern:@"(?<![0-9])(?:(\\d{1,2}):)?(\\d{1,2}):(\\d{2})(?![0-9])" options:0 error:nil];
        seconds = [NSRegularExpression regularExpressionWithPattern:@"(?<![0-9])(\\d{1,3})\\s*(?:秒|s)(?![A-Za-z])" options:NSRegularExpressionCaseInsensitive error:nil];
    });
    NSTextCheckingResult *match = [clock firstMatchInString:text options:0 range:NSMakeRange(0,text.length)];
    if (match) {
        NSInteger hours = [match rangeAtIndex:1].location == NSNotFound ? 0 : [[text substringWithRange:[match rangeAtIndex:1]] integerValue];
        NSInteger minutes = [[text substringWithRange:[match rangeAtIndex:2]] integerValue];
        NSInteger second = [[text substringWithRange:[match rangeAtIndex:3]] integerValue];
        return minutes < 60 && second < 60 ? hours * 3600 + minutes * 60 + second : -1;
    }
    match = [seconds firstMatchInString:text options:0 range:NSMakeRange(0,text.length)];
    return match ? [[text substringWithRange:[match rangeAtIndex:1]] doubleValue] : -1;
}
static double DyyinLiveFloatingSeconds(id view) {
    for (NSString *key in @[@"countLabel", @"descLabel", @"titleLabel"]) {
        double seconds = DyyinLiveDisplayedSeconds(DyyinRead(DyyinRead(view, key), @"text"));
        if (seconds >= 0) return seconds;
    }
    return -1;
}
static double DyyinLiveServerSeconds(id lottery) {
    return DyyinLuckyServerRemaining([DyyinRead(lottery, @"drawTime") doubleValue], [DyyinRead(lottery, @"currentTime") doubleValue]);
}
static void DyyinCaptureNativeClock(id floating, double raw) {
    id store = DyyinRead(floating, @"store"); id lottery = DyyinRead(store, @"currentLottery");
    NSString *identifier = DyyinLotteryID(lottery); if (!identifier.length) return;
    double display = DyyinLiveFloatingSeconds(floating);
    double reference = display >= 0 ? display : DyyinLiveServerSeconds(lottery);
    BOOL hasStoreClock = DyyinLiveCanCall(store, @"getCurrentLotteryRemainTime", "qQ", "");
    double liveRaw = hasStoreClock ? ((long long (*)(id,SEL))objc_msgSend)(store,NSSelectorFromString(@"getCurrentLotteryRemainTime")) : raw;
    double seconds = display >= 0 ? display : hasStoreClock ? DyyinLuckyStoreDurationSeconds(liveRaw) : DyyinLuckyDurationSeconds(raw,reference);
    if (seconds < 0 || seconds > 86400) return;
    objc_setAssociatedObject(store, &DyyinLuckyClockSampleKey, @{@"lottery":identifier,@"seconds":@(seconds),@"at":@(CACurrentMediaTime())}, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static BOOL DyyinLiveCommentCanSend(id candidate) {
    return DyyinLiveCanCall(candidate, @"sendComment:commentContext:completion:", "v", "@@@") ||
        DyyinLiveCanCall(candidate, @"sendComment:enterSource:requestSource:trackParams:completion:", "v", "@q@@@") ||
        DyyinLiveCanCall(candidate, @"sendCommentWithCommentContext:completion:", "v", "@@");
}
static id DyyinLiveRoomDI(id attacher) {
    id context = DyyinLiveObject(attacher,@"attachingDIContext"); if (!context) return nil;
    Class cls = NSClassFromString(@"IESLiveDIManager");
    if (!DyyinLiveCanCall(cls,@"shared","@","")) return nil;
    id manager = ((id (*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"shared"));
    if (!DyyinLiveCanCall(manager,@"aDIForContext:","@","@")) return nil;
    @try { return ((id (*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"aDIForContext:"),context); }
    @catch (__unused NSException *exception) { return nil; }
}
static BOOL DyyinLiveDIOwnsRoom(id di, NSString *roomID) {
    id room = DyyinLiveObject(di,@"roomService") ?: DyyinLiveObject(di,@"getRoomService");
    return roomID.length && [DyyinLiveRoomID(room) isEqual:roomID];
}
static id DyyinLiveCommentFromAttacher(id attacher) {
    Class cls = NSClassFromString(@"IESLiveDIManager");
    Protocol *protocol = NSProtocolFromString(@"IESLiveCommentService");
    if (!attacher || !protocol || !DyyinLiveCanCall(cls,@"objectforProtocol:withContextAtttacher:","@","@@")) return nil;
    @try { return ((id (*)(id,SEL,id,id))objc_msgSend)(cls,NSSelectorFromString(@"objectforProtocol:withContextAtttacher:"),protocol,attacher); }
    @catch (__unused NSException *exception) { return nil; }
}
static BOOL DyyinLiveHasEditingDraft(UIView *view, NSUInteger *budget) {
    if (!view || !*budget || view.hidden) return NO; (*budget)--;
    if ([view isKindOfClass:UITextView.class] && [(UITextView *)view isFirstResponder] && [(UITextView *)view text].length) return YES;
    if ([view isKindOfClass:UITextField.class] && [(UITextField *)view isFirstResponder] && [(UITextField *)view text].length) return YES;
    for (UIView *child in view.subviews) if (DyyinLiveHasEditingDraft(child,budget)) return YES;
    return NO;
}
static id DyyinLiveDICommentService(id di) {
    Protocol *protocol = NSProtocolFromString(@"IESLiveCommentService"); if (!protocol || !di) return nil;
    for (NSString *selector in @[@"cacheObjectWithProtocol:", @"objectWithProtocol:"]) {
        if (!DyyinLiveCanCall(di, selector, "@", "@")) continue;
        @try {
            id service = ((id (*)(id,SEL,id))objc_msgSend)(di, NSSelectorFromString(selector), protocol);
            if (service) return service;
        } @catch (__unused NSException *exception) {}
    }
    return nil;
}
static UIView *DyyinLuckyPanelView(id panel) {
    id kit = DyyinLiveObject(panel, @"kitView");
    if ([kit isKindOfClass:UIView.class]) return kit;
    id view = DyyinLiveObject(kit, @"view");
    if ([view isKindOfClass:UIView.class]) return view;
    if ([panel isKindOfClass:UIView.class]) return panel;
    if ([panel isKindOfClass:UIViewController.class]) return [(UIViewController *)panel viewIfLoaded];
    view = DyyinLiveObject(panel, @"view");
    return [view isKindOfClass:UIView.class] ? view : nil;
}
static void DyyinLuckyCollectWebViews(UIView *view, NSUInteger depth, NSUInteger *budget, NSMutableArray *result) {
    if (!view || depth > 24 || !*budget || view.hidden || view.alpha < .01) return;
    (*budget)--;
    if ([view isKindOfClass:WKWebView.class]) { if (![result containsObject:view]) [result addObject:view]; return; }
    for (UIView *child in view.subviews.reverseObjectEnumerator) DyyinLuckyCollectWebViews(child, depth + 1, budget, result);
}
static BOOL DyyinLuckyWebVisible(WKWebView *web) {
    if (!web.window || CGRectIsEmpty(web.bounds)) return NO;
    for (UIView *view = web; view; view = view.superview) if (view.hidden || view.alpha < .01) return NO;
    return YES;
}
static NSString *DyyinLuckyButtonText(id value) {
    NSString *text = [value isKindOfClass:NSAttributedString.class] ? [value string] : DyyinLiveString(value);
    return [[text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}

static BOOL DyyinLuckyNewMemberTask(NSString *raw) {
    NSString *task=DyyinLuckyButtonText(DyyinLuckyConditionCaption(raw));
    task=[task stringByReplacingOccurrencesOfString:@"^(?:条件)?[12][.、:：)]" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0,task.length)];
    for (NSString *state in @[@"未达成",@"已达成",@"未完成",@"已完成",@"去完成",@"去加入",@"未加入"]) {
        if ([task hasSuffix:state]) { task=[task substringToIndex:task.length-state.length]; break; }
    }
    if ([@[@"加入粉丝团(需1钻)",@"加入粉丝团（需1钻）",@"加入粉丝团需1钻",@"加入主播的粉丝团",@"需加入主播粉丝团",@"加入粉丝团后参与",@"加入粉丝团并参与",@"发表评论并加入粉丝团",@"发送评论并加入粉丝团"] containsObject:task]) return YES;
    return [@[@"加入粉丝团",@"需加入粉丝团",@"去加入粉丝团",@"加入主播粉丝团",@"加入粉丝团并评论",@"加入粉丝团和评论",
              @"1钻加入粉丝团",@"加入粉丝团1钻",@"加入粉丝团(1钻)",@"加入粉丝团（1钻）",
              @"加入粉丝团(需支付1钻)",@"加入粉丝团（需支付1钻）"] containsObject:task];
}
static BOOL DyyinLuckyConflictingPrice(NSString *text) {
    NSString *pattern=@"(?:[0-9.一二三四五六七八九十]{2,}|[02-9一二三四五六七八九十])钻|[0-9]元|抖币";
    return [DyyinLuckyButtonText(text) rangeOfString:pattern options:NSRegularExpressionSearch].location!=NSNotFound;
}
static BOOL DyyinLuckyVisibleInPanel(UIView *view, UIView *panel) {
    if (![view isKindOfClass:UIView.class] || !view.window || ![view isDescendantOfView:panel] || CGRectIsEmpty(view.bounds)) return NO;
    for (UIView *parent = view; parent; parent = parent.superview) {
        if (parent.hidden || parent.alpha < 0.05) return NO;
        if (parent == panel) break;
    }
    CGRect rect = [view convertRect:view.bounds toView:panel];
    CGRect visible = CGRectIntersection(rect,panel.bounds);
    return !CGRectIsNull(visible) && visible.size.width >= 8 && visible.size.height >= 8;
}
static NSString *DyyinLuckyViewText(UIView *view) {
    if ([view isKindOfClass:UIButton.class]) return [(UIButton *)view currentTitle] ?: [(UIButton *)view currentAttributedTitle].string ?: view.accessibilityLabel;
    if ([view isKindOfClass:UILabel.class]) return [(UILabel *)view text];
    NSString *label = view.accessibilityLabel; if (label.length) return label;
    id renderer = DyyinLiveObject(view,@"textRenderer");
    return DyyinLuckyButtonText(DyyinLiveObject(renderer,@"attrStr") ?: DyyinLiveObject(renderer,@"textStorage"));
}
static NSString *DyyinLuckyLynxText(id ui) {
    id text = DyyinLiveObject(ui,@"accessibilityText");
    if (![DyyinLuckyButtonText(text) length]) text = DyyinLiveObject(ui,@"lynxAccessibilityLabel");
    if (![DyyinLuckyButtonText(text) length]) {
        id renderer = DyyinLiveObject(ui,@"renderer");
        text = DyyinLiveObject(renderer,@"attrStr") ?: DyyinLiveObject(renderer,@"textStorage");
    }
    if (![DyyinLuckyButtonText(text) length]) {
        id view = DyyinLiveObject(ui,@"view"); if ([view isKindOfClass:UIView.class]) text = DyyinLuckyViewText(view);
    }
    return DyyinLuckyButtonText(text);
}
static NSString *DyyinLuckyLynxEvent(id ui) {
    id events = DyyinLiveObject(ui,@"eventSet"); if (![events isKindOfClass:NSDictionary.class]) return nil;
    for (NSString *name in @[@"tap",@"click"]) if (events[name]) return name;
    return nil;
}
static BOOL DyyinLuckyLynxEnabled(id ui) {
    id props = DyyinLiveObject(ui,@"lynxProps");
    if ([props isKindOfClass:NSDictionary.class]) {
        for (NSString *key in @[@"disabled",@"aria-disabled",@"ariaDisabled"]) {
            id value = props[key];
            if ([value isKindOfClass:NSNumber.class] && [value boolValue]) return NO;
            if ([value isKindOfClass:NSString.class] && [@[@"true",@"1",@"disabled"] containsObject:[value lowercaseString]]) return NO;
        }
        NSString *status = DyyinLiveString(props[@"accessibility-status"]);
        if ([status isEqualToString:@"disabled"]) return NO;
    }
    NSString *status = DyyinLiveString(DyyinLiveObject(ui,@"lynxAccessibilityStatus"));
    if ([status isEqualToString:@"disabled"]) return NO;
    UIView *view = DyyinLiveObject(ui,@"view");
    return ![view isKindOfClass:UIControl.class] || [(UIControl *)view isEnabled];
}
@interface DyyinLuckyJoinTargetV103 : NSObject
@property(nonatomic, strong) UIControl *control;
@property(nonatomic, strong) id lynxUI;
@property(nonatomic, strong) UIView *view;
@property(nonatomic, copy) NSString *eventName;
@property(nonatomic) UIControlEvents controlEvent;
@property(nonatomic) BOOL enabled;
@property(nonatomic,copy) NSString *step;
@property(nonatomic) BOOL explicitFanButton;
@end
@implementation DyyinLuckyJoinTargetV103
@end

static NSString *DyyinLuckyAction(NSString *text, BOOL fan, BOOL follow) {
    if (fan) {
        text=[text stringByReplacingOccurrencesOfString:@"1钻石" withString:@"1钻"];
        if ([text hasPrefix:@"加入主播粉丝团"]) text=[text stringByReplacingOccurrencesOfString:@"加入主播粉丝团" withString:@"加入粉丝团"];
    }
    if (!(fan && follow) && DyyinLuckyClassifyButton(text.UTF8String)==DyyinLuckyButtonJoin) return @"join";
    if (follow && [@[@"关注主播",@"去关注",@"关注"] containsObject:text]) return @"follow";
    if (follow && !fan && [@[@"关注并参与",@"关注主播并参与",@"关注主播立即参与",@"关注并参与福袋"] containsObject:text]) return @"join";
    if (fan && !follow && [@[@"加入粉丝团",@"去加入粉丝团",@"加入主播粉丝团",@"加入粉丝团1钻",@"加入粉丝团（1钻）",@"加入粉丝团(1钻)",@"加入粉丝团(需1钻)",@"加入粉丝团（需1钻）",@"加入粉丝团需1钻",@"加入粉丝团(需支付1钻)",@"加入粉丝团（需支付1钻）",@"1钻加入粉丝团"] containsObject:text]) return @"fan";
    if (fan && !follow && [@[@"加入粉丝团并参与",@"加入粉丝团立即参与",@"加入粉丝团并参与福袋",@"1钻加入粉丝团并参与",@"加入粉丝团并参与（1钻）",@"加入粉丝团并参与(1钻)",@"加入粉丝团并参与（需1钻）",@"加入粉丝团并参与(需1钻)",@"加入粉丝团并参与1钻"] containsObject:text]) return @"join";
    return nil;
}
static BOOL DyyinLuckyPaymentText(NSString *text, BOOL fan, BOOL follow, BOOL *priced, BOOL *fanLabel) {
    if (!text.length) return NO;
    if ([text hasPrefix:@"发送评论："] || [text hasPrefix:@"评论口令："]) return NO;
    if ([text containsString:@"加入粉丝团"] || [text containsString:@"加入主播粉丝团"]) *fanLabel=YES;
    static NSRegularExpression *pattern; static dispatch_once_t once;
    dispatch_once(&once, ^{
        pattern=[NSRegularExpression regularExpressionWithPattern:@"(?:需(?:要)?|本次|本场|支付|扣除|消耗|花费|消费|付费|使用|加入(?:主播)?粉丝团(?:并参与)?[（(]?|^)([0-9.一二三四五六七八九十]+)(钻石?|抖币|元)|([0-9.一二三四五六七八九十]+)(钻石?|抖币|元)(?=加入|参与)" options:0 error:nil];
    });
    if (DyyinLuckyContains(text,@[@"送礼后",@"需送礼",@"赠送礼物",@"需充值",@"需购买",@"续灯",@"需升级",@"需开通"])) return YES;
    if (fan && DyyinLuckyContains(text,@[@"免费参与",@"续费",@"升级灯牌"])) return YES;
    if (!follow && DyyinLuckyContains(text,@[@"需关注主播",@"去关注",@"关注并参与",@"关注主播并参与",@"关注主播立即参与"])) return YES;
    if (!fan && DyyinLuckyContains(text,@[@"需加入粉丝团",@"去加入粉丝团",@"加入粉丝团并参与",@"加入粉丝团立即参与"])) return YES;
    for (NSTextCheckingResult *match in [pattern matchesInString:text options:0 range:NSMakeRange(0,text.length)]) {
        NSUInteger index=[match rangeAtIndex:1].location==NSNotFound ? 3 : 1;
        if (!fan || ![[text substringWithRange:[match rangeAtIndex:index]] isEqual:@"1"] ||
            ![[text substringWithRange:[match rangeAtIndex:index+1]] hasPrefix:@"钻"]) return YES;
        *priced=YES;
    }
    return NO;
}
static BOOL DyyinLuckyFanDialogBody(NSString *text) {
    NSString *body=@"主播设置仅粉丝团成员参与本次福袋，确认一键支付1钻石加入粉丝团吗";
    if ([text hasSuffix:@"？"] || [text hasSuffix:@"?"]) text=[text substringToIndex:text.length-1];
    return [[text stringByReplacingOccurrencesOfString:@"," withString:@"，"] isEqual:body];
}
static BOOL DyyinLuckyFanCostLabel(NSString *text) {
    if (!text.length || !DyyinLuckyContains(text,@[@"钻",@"币",@"元"])) return NO;
    if ([text hasPrefix:@"发送评论："] || [text hasPrefix:@"评论口令："]) return NO;
    return [text rangeOfString:@"^(?:共|总)计?[0-9,]+钻石?$" options:NSRegularExpressionSearch].location==NSNotFound;
}
static NSArray<DyyinLuckyJoinTargetV103 *> *DyyinLuckyNativeTargets(UIView *panel, BOOL *pageSubmitted, BOOL *paymentRequired, BOOL fan, BOOL follow, BOOL verifiedFanPrice, BOOL confirming) {
    __block UIView *title=nil,*message=nil,*cancel=nil;
    __block BOOL ambiguous=NO;
    NSString *(^dialogStep)(NSString *,UIView *)=^NSString *(NSString *text,UIView *view) {
        if ([text isEqual:@"确认支付"]) { if (title && title!=view) ambiguous=YES; title=view; }
        if (DyyinLuckyFanDialogBody(text)) { if (message && message!=view) ambiguous=YES; message=view; }
        if ([text isEqual:@"取消"]) cancel=view;
        return [text isEqual:@"确认并不再提醒"] ? @"fanConfirm" : nil;
    };
    BOOL priced=NO, fanLabel=NO, costText=NO;
    NSMutableArray *targets = [NSMutableArray new], *views = [NSMutableArray arrayWithObject:panel];
    NSMutableArray *lynxViews = [NSMutableArray new]; NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    Class lynxClass = NSClassFromString(@"LynxView"); NSUInteger count = 0;
    while (views.count && count++ < 650) {
        UIView *view = views.lastObject; [views removeLastObject];
        if (!DyyinLuckyVisibleInPanel(view,panel)) continue;
        if ([view isKindOfClass:WKWebView.class]) continue;
        if (lynxClass && [view isKindOfClass:lynxClass]) { [lynxViews addObject:view]; continue; }
        [views addObjectsFromArray:view.subviews];
        NSString *text = DyyinLuckyButtonText(DyyinLuckyViewText(view));
        if (fan && DyyinLuckyFanCostLabel(text)) costText=YES;
        if (DyyinLuckyPaymentText(text,fan,follow,&priced,&fanLabel)) *paymentRequired = YES;
        DyyinLuckyButtonKind kind = DyyinLuckyClassifyButton(text.UTF8String);
        if (kind == DyyinLuckyButtonSubmitted) *pageSubmitted = YES;
        NSString *step=confirming ? dialogStep(text,view) : DyyinLuckyAction(text,fan,follow);
        if (!step) continue;
        UIView *ancestor = view;
        for (NSUInteger depth = 0; ancestor && ancestor != panel && depth < 4; depth++, ancestor = ancestor.superview) {
            if (![ancestor isKindOfClass:UIControl.class]) continue;
            UIControl *control = (UIControl *)ancestor; UIControlEvents events = control.allControlEvents;
            UIControlEvents action = events & UIControlEventTouchUpInside ? UIControlEventTouchUpInside : events & UIControlEventPrimaryActionTriggered ? UIControlEventPrimaryActionTriggered : 0;
            if (!action || [seen containsObject:control]) break;
            [seen addObject:control]; DyyinLuckyJoinTargetV103 *target = [DyyinLuckyJoinTargetV103 new]; target.step=step; target.explicitFanButton=[text containsString:@"加入粉丝团"] || [text containsString:@"加入主播粉丝团"]; target.control = control;
            target.view = control; target.controlEvent = action; target.enabled = control.enabled && control.userInteractionEnabled;
            [targets addObject:target]; break;
        }
    }
    if (views.count) return @[];
    for (UIView *lynx in lynxViews) {
        id owner = DyyinLiveObject(DyyinLiveObject(lynx,@"templateRender"),@"uiOwner");
        id root = DyyinLiveObject(owner,@"rootUI") ?: DyyinLiveObject(DyyinLiveObject(DyyinLiveObject(lynx,@"rendererContext"),@"uiContext"),@"rootUI");
        if (!root) return @[];
        NSMutableArray *pending = [NSMutableArray arrayWithObject:root]; count = 0;
        while (pending.count && count++ < 1000) {
            id ui = pending.lastObject; [pending removeLastObject];
            id children = DyyinLiveObject(ui,@"children"); if ([children isKindOfClass:NSArray.class]) [pending addObjectsFromArray:children];
            NSString *text = DyyinLuckyLynxText(ui);
            UIView *textView=DyyinLiveObject(ui,@"view");
            id parent=ui;
            for (NSUInteger depth=0; !textView && parent && depth<5; depth++) {
                parent=DyyinLiveObject(parent,@"parent");
                textView=DyyinLiveObject(parent,@"view");
            }
            if (!DyyinLuckyVisibleInPanel(textView,panel)) continue;
            if (fan && DyyinLuckyFanCostLabel(text)) costText=YES;
            if (DyyinLuckyPaymentText(text,fan,follow,&priced,&fanLabel)) *paymentRequired=YES;
            DyyinLuckyButtonKind kind = DyyinLuckyClassifyButton(text.UTF8String);
            if (kind == DyyinLuckyButtonSubmitted) *pageSubmitted = YES;
            NSString *step=confirming ? dialogStep(text,textView) : DyyinLuckyAction(text,fan,follow);
            if (!step) continue;
            id candidate = ui;
            for (NSUInteger depth = 0; candidate && candidate != root && depth < 5; depth++, candidate = DyyinLiveObject(candidate,@"parent")) {
                NSString *event = DyyinLuckyLynxEvent(candidate); if (!event.length) continue;
                UIView *view = DyyinLiveObject(candidate,@"view");
                if (!DyyinLuckyVisibleInPanel(view,panel) || [seen containsObject:candidate]) break;
                [seen addObject:candidate]; DyyinLuckyJoinTargetV103 *target = [DyyinLuckyJoinTargetV103 new]; target.step=step; target.explicitFanButton=[text containsString:@"加入粉丝团"] || [text containsString:@"加入主播粉丝团"];
                target.lynxUI = candidate; target.view = view; target.eventName = event; target.enabled = DyyinLuckyLynxEnabled(candidate);
                [targets addObject:target]; break;
            }
        }
        if (pending.count) return @[];
    }
    if (confirming) {
        if (!fan || follow || !title || !message || !cancel || ambiguous || *pageSubmitted || targets.count!=1) return @[];
        UIView *button=[(DyyinLuckyJoinTargetV103 *)targets.firstObject view];
        for (UIView *box=button.superview;box && box!=panel;box=box.superview) {
            if ([title isDescendantOfView:box] && [message isDescendantOfView:box] && [cancel isDescendantOfView:box]) return targets;
        }
        return @[];
    }

    if (targets.count && fan && (!fanLabel || (!priced && (!verifiedFanPrice || costText)))) *paymentRequired=YES;
    if (*pageSubmitted) return @[];
    if (fan || follow) {
        NSMutableArray *tasks=[NSMutableArray new];
        for (DyyinLuckyJoinTargetV103 *target in targets) if (![target.step isEqual:@"join"]) [tasks addObject:target];
        if (tasks.count) return tasks;
        if (fan && !priced && (targets.count!=1 || ![(DyyinLuckyJoinTargetV103 *)targets.firstObject explicitFanButton])) return @[];
    }
    return targets;
}

static BOOL DyyinLuckyActivateTarget(DyyinLuckyJoinTargetV103 *target, UIView *panel, dispatch_block_t submitted) {
    if (!DyyinLuckyVisibleInPanel(target.view,panel) || !target.enabled) return NO;
    if (target.control) {
        if (!target.control.enabled || !target.control.userInteractionEnabled) return NO;
        submitted(); [target.control sendActionsForControlEvents:target.controlEvent]; return YES;
    }
    id ui = target.lynxUI, context = DyyinLiveObject(ui,@"context");
    id emitter = DyyinLiveObject(context,@"eventEmitter") ?: DyyinLiveObject(DyyinLiveObject(context,@"eventHandler"),@"eventEmitter");
    Class eventClass = NSClassFromString(@"LynxTouchEvent");
    if (!DyyinLuckyLynxEnabled(ui) || ![DyyinLuckyLynxEvent(ui) isEqual:target.eventName] ||
        !DyyinLiveSignature(eventClass,NSSelectorFromString(@"initWithName:targetTag:"),"@","@q") ||
        !DyyinLiveCanCall(ui,@"signature","qQ","") || !DyyinLiveCanCall(emitter,@"dispatchTouchEvent:","Bc","@")) return NO;
    long long sign = ((long long (*)(id,SEL))objc_msgSend)(ui,NSSelectorFromString(@"signature"));
    id event = [(id<DyyinLuckyTouchInitializingV103>)[eventClass alloc] initWithName:target.eventName targetTag:sign];
    if (!event || !DyyinWrite(event,@"eventTarget",ui) || !DyyinWrite(event,@"timestamp",@(NSDate.date.timeIntervalSince1970 * 1000))) return NO;
    submitted();
    ((BOOL (*)(id,SEL,id))objc_msgSend)(emitter,NSSelectorFromString(@"dispatchTouchEvent:"),event);
    return YES;
}

BOOL DyyinLuckyDismissLynxMiss(UIView *panel,NSString *room,unsigned mask) {
    NSString *url=DyyinLiveString(DyyinLiveObject(panel,@"url"));
    NSURLComponents *parts=[NSURLComponents componentsWithString:url ?: @""];
    for (NSURLQueryItem *item in parts.queryItems)
        if ([@[@"room_id",@"roomId",@"roomID",@"room_id_str"] containsObject:item.name] && ![room isEqual:item.value]) return NO;
    BOOL superPanel=[[parts.path stringByAppendingString:@"/"] containsString:@"/fe_lynx_ecommerce_lottery/result_panel/"];
    id owner=DyyinLiveObject(DyyinLiveObject(panel,@"templateRender"),@"uiOwner");
    id root=DyyinLiveObject(owner,@"rootUI") ?: DyyinLiveObject(DyyinLiveObject(DyyinLiveObject(panel,@"rendererContext"),@"uiContext"),@"rootUI");
    if (!root) return NO;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:root];
    NSMutableString *text=[NSMutableString new];
    DyyinLuckyJoinTargetV103 *best=nil;
    int rank=0; BOOL ambiguous=NO;
    for (NSUInteger count=0;pending.count && count<900;count++) {
        id ui=pending.lastObject; [pending removeLastObject];
        id children=DyyinLiveObject(ui,@"children");
        if ([children isKindOfClass:NSArray.class]) [pending addObjectsFromArray:children];
        NSString *label=DyyinLuckyLynxText(ui);
        if (!label.length) continue;
        UIView *view=nil; id node=ui;
        for (unsigned i=0;node && i<5 && !view;i++,node=DyyinLiveObject(node,@"parent")) view=DyyinLiveObject(node,@"view");
        if (!DyyinLuckyVisibleInPanel(view,panel)) continue;
        [text appendString:label];
        int priority=DyyinDrawButtonRank(label);
        if (!priority || priority<rank) continue;
        // 文本可能是虚拟节点，只在相邻父节点中找对应的点击事件。
        node=ui;
        for (unsigned i=0;node && node!=root && i<5;i++,node=DyyinLiveObject(node,@"parent")) {
            if (!DyyinLuckyLynxEnabled(node)) break;
            NSString *event=DyyinLuckyLynxEvent(node);
            if (!event.length) continue;
            UIView *button=DyyinLiveObject(node,@"view");
            if (!DyyinLuckyVisibleInPanel(button,panel) || button.bounds.size.height>160 || !DyyinDrawHit(button)) break;
            if (rank==priority) { if (best.lynxUI!=node) ambiguous=YES; break; }
            rank=priority; ambiguous=NO;
            best=[DyyinLuckyJoinTargetV103 new]; best.lynxUI=node; best.view=button; best.enabled=YES; best.eventName=event;
            break;
        }
    }
    if (pending.count || !best || ambiguous || !(mask&DyyinDrawCategory(text,superPanel))) return NO;
    return DyyinLuckyActivateTarget(best,panel,^{});
}

static NSString *const DyyinLuckyJoinFunction =
@"function(spec){"
@"'use strict';"
@"if(Date.now()>spec.deadline||document.hidden)return 'inactive';"
@"if(window.__cgnLuckyCancelled&&window.__cgnLuckyCancelled[spec.token])return 'cancelled';"
@"function visibleText(el){return typeof el.innerText==='string'?el.innerText:(el.textContent||'');}"
@"function visible(b){if(!b.getClientRects)return true;var s=getComputedStyle(b);return b.getClientRects().length&&s.display!=='none'&&s.visibility!=='hidden'&&s.opacity!=='0';}"
@"var body=document.body,root=document.querySelector('.lottery-join-panel-btn');"
@"if(root&&!visible(root))root=null;"
@"if(!root&&spec.ownerBound&&body&&(/福袋|抽奖/.test(visibleText(body))||(spec.fanPrice&&/加入(?:主播)?粉丝团/.test(visibleText(body)))))root=body;"
@"if(!root)return 'page-missing';"
@"var address=String(location.href),url;try{url=new URL(address);}catch(e){}"
@"function get(names){if(!url)return '';var hash=url.hash||'';var h=new URLSearchParams(hash.indexOf('?')>=0?hash.slice(hash.indexOf('?')+1):hash.replace(/^#/,''));for(var i=0;i<names.length;i++){var v=url.searchParams.get(names[i])||h.get(names[i]);if(v)return v;}return '';}"
@"var room=get(['room_id','roomId','room_id_str','roomIdStr']),lottery=get(['lottery_id','lotteryId','lottery_id_str','lotteryIdStr']);"
@"function conflicts(el){if(!el||!el.getAttribute)return false;var r=el.getAttribute('data-room-id'),l=el.getAttribute('data-lottery-id');return !!((r&&r!==spec.room)||(l&&l!==spec.lottery));}"
@"if(conflicts(root)||conflicts(body))return 'context';"
@"room=room||root.getAttribute('data-room-id');lottery=lottery||root.getAttribute('data-lottery-id');"
@"if((room&&String(room)!==spec.room)||(lottery&&String(lottery)!==spec.lottery))return 'context';"
@"if((!room||!lottery)&&!spec.ownerBound&&!spec.requestBound)return 'context';"
@"function label(b){return (b.textContent||'').replace(/\\s+/g,'');}"
@"function join(t){return /^(免费)?(立即|一键|点击)?(参与|报名)(抽奖|福袋)?$/.test(t);}"
@"function done(t){return /^(已参与|参与成功|已参与福袋|等待开奖|报名成功)$/.test(t);}"
@"var selector='.lottery-button,button,[role=button]';"
@"var commandOnly=spec.ownerBound&&spec.phraseSubmitted&&!spec.fan&&!spec.follow;"
@"if((spec.fan||spec.afterFan||commandOnly)&&spec.ownerBound)selector+=',.lottery-join-panel-btn,[class*=btn],[class*=button],[class*=Btn],[class*=Button],[onclick]';"
@"var buttons=Array.prototype.slice.call(root.querySelectorAll(selector)).filter(visible);"
@"if((spec.fan||spec.afterFan||commandOnly)&&root!==body&&root.matches&&root.matches(selector)&&visible(root))buttons.push(root);"
@"var fan=!!spec.fan,follow=!!spec.follow;"
@"if((fan||follow)&&!spec.ownerBound)return 'context';"
@"function action(t){"
@" if(spec.confirmFan)return t==='确认并不再提醒'?'fanConfirm':'';"
@" if(fan)t=t.replace(/1钻石/g,'1钻').replace(/^加入主播粉丝团/,'加入粉丝团');"
@" if(follow&&/^(关注主播|去关注|关注)$/.test(t))return 'follow';"
@" if(follow&&!fan&&/^(关注并参与|关注主播并参与|关注主播立即参与|关注并参与福袋)$/.test(t))return 'join';"
@" if(fan&&!follow&&/^(去加入粉丝团|加入主播粉丝团|加入粉丝团|1钻加入粉丝团|加入粉丝团(需?1钻|（(?:需(?:支付)?)?1钻）|\\((?:需(?:支付)?)?1钻\\)))$/.test(t))return 'fan';"
@" if(fan&&!follow&&/^(加入粉丝团立即参与|1钻加入粉丝团并参与|加入粉丝团并参与(福袋|1钻|（需?1钻）|\\(需?1钻\\))?)$/.test(t))return 'join';"
@" return !(fan&&follow)&&join(t)?'join':'';"
@"}"
@"function confirmButton(){"
@" if(!fan||follow||!spec.ownerBound||!body)return null;"
@" var options=Array.prototype.slice.call(body.querySelectorAll(selector+',div,span')).filter(function(b){return label(b)==='确认并不再提醒'&&visible(b);});"
@" var result=[];"
@" options.forEach(function(b){"
@"  if(options.some(function(c){return c!==b&&b.contains&&b.contains(c);}))return;"
@"  var target=b;"
@"  for(var node=b,d=0;node&&d<10;node=node.parentElement,d++){"
@"   if(conflicts(node)||!visible(node))return;"
@"   var t=visibleText(node).replace(/\\s+/g,'');"
@"   if(t==='确认并不再提醒'&&node.matches&&node.matches(selector))target=node;"
@"   if(/^确认支付主播设置仅粉丝团成员参与本次福袋[，,]确认一键支付1钻石加入粉丝团吗[？?]?取消确认并不再提醒$/.test(t)){result.push(target);return;}"
@"  }"
@" });"
@" return result.length===1?result[0]:null;"
@"}"
@"if(spec.confirmFan){var confirm=confirmButton();if(!confirm)return 'confirm-wait';buttons=[confirm];}"
@"else if(buttons.some(function(b){return done(label(b));}))return 'already';"
@"var matches=buttons.filter(function(b){return action(label(b));}).filter(function(b,i,all){return !all.some(function(c){return b!==c&&b.contains&&b.contains(c);});});"
@"if(!spec.confirmFan&&fan&&spec.fanPrice&&spec.ownerBound&&!matches.some(function(b){return action(label(b))==='fan';})){"
@" var exact=Array.prototype.slice.call(root.querySelectorAll('div,span')).filter(function(b){return /^加入(?:主播)?粉丝团[（(]1钻石?[）)]$/.test(label(b))&&visible(b);});"
@" var inners=exact.filter(function(b){return !exact.some(function(c){return b!==c&&b.contains&&b.contains(c);});});"
@" if(inners.length)matches=inners;"
@"}"
@"var tasks=matches.filter(function(b){return action(label(b))!=='join';});"
@"if(tasks.length)matches=tasks;"
@"if(!spec.confirmFan&&fan&&spec.hasPhrase&&buttons.some(function(b){return /^(去发表评论|去评论|发送评论)$/.test(label(b));}))return 'waiting';"
@"if(commandOnly&&buttons.some(function(b){return /^(去发表评论|去评论|发送评论|评论并参与|发送口令并参与)$/.test(label(b));}))return 'waiting';"
@"if(!matches.length)return buttons.length?'manual':'waiting';"
@"if(matches.length!==1)return 'waiting';"
@"var btn=matches[0],step=action(label(btn));"
@"for(var p=btn;p;p=p.parentElement)if(conflicts(p))return 'context';"
@"if(btn.disabled||btn.getAttribute('aria-disabled')==='true'||btn.isConnected===false)return 'waiting';"
@"if((fan||commandOnly)&&btn.closest&&btn.closest('[disabled],[aria-disabled=true]'))return 'waiting';"
@"if(!spec.confirmFan){"
@"var text=visibleText(commandOnly&&body?body:root).replace(/\\s+/g,'').replace(/(?:共|总)(?:计)?[0-9,]+钻石?/g,'').replace(/(?:发送评论|评论口令)[：:][^\\n]*?(?:已达成|未达成)/g,''),priced=false;"
@"if(/送礼后|需送礼|赠送礼物|需充值|需购买|续灯|续费|升级灯牌|需升级|需开通/.test(text))return 'manual';"
@"if(!follow&&/需关注主播|关注(?:主播)?(?:并|立即)参与|去关注/.test(text))return 'manual';"
@"if(!fan&&/需加入粉丝团|去加入粉丝团|加入粉丝团(?:并|立即)参与/.test(text))return 'manual';"
@"var costs=/(?:需(?:要)?|本次|本场|支付|扣除|消耗|花费|消费|付费|使用|加入(?:主播)?粉丝团(?:并参与)?[（(]?|^)([0-9.一二三四五六七八九十]+)(钻石?|抖币|元)|([0-9.一二三四五六七八九十]+)(钻石?|抖币|元)(?=加入|参与)/g,match;"
@"while((match=costs.exec(text))){"
@" if(!fan||(match[1]||match[3])!=='1'||!/^钻/.test(match[2]||match[4]))return 'manual';"
@" priced=true;"
@"}"
@"var modelPrice=spec.fanPrice&&/加入(?:主播)?粉丝团/.test(label(btn))&&!/[钻币元]/.test(text);"
@"if(fan&&((!priced&&!modelPrice)||!/加入(?:主播)?粉丝团/.test(text)||/免费参与/.test(text)))return 'manual';"
@"}"
@"if(spec.hasPhrase&&!spec.phraseSubmitted)return 'waiting';"
@"if(spec.joinSubmitted&&!spec.confirmFan)return 'submitted';"
@"var seen=window.__cgnLuckyClicked||(window.__cgnLuckyClicked=Object.create(null));"
@"var key=step==='join'?spec.token:spec.token+'/'+step;"
@"if(seen[key])return step==='join'?'submitted':'waiting';"
@"if(fan||follow){"
@" if(!spec.commit){window.__dyyinLuckyReady={key:key,btn:btn,label:label(btn),address:address};return 'ready:'+step;}"
@" var ready=window.__dyyinLuckyReady;"
@" if(spec.commit!==step||!ready||ready.key!==key||ready.btn!==btn||ready.label!==label(btn)||ready.address!==address)return 'manual';"
@" delete window.__dyyinLuckyReady;"
@"}"
@"seen[key]=true;"
@"try{"
@" btn.click();"
@" if(!commandOnly&&!fan&&!follow&&!document.hidden&&Date.now()<=spec.deadline&&String(location.href)===address&&!(window.__cgnLuckyCancelled&&window.__cgnLuckyCancelled[spec.token]))btn.dispatchEvent(new Event('touchend',{bubbles:true}));"
@" return 'clicked';"
@"}catch(e){return 'click-error';}"
@"}";

@class DyyinLuckyCoordinatorV103, DyyinLuckyPanelControllerV103;
@interface DyyinLuckyCardV103 : UIControl
@property(nonatomic, weak) DyyinLuckyCoordinatorV103 *coordinator;
@property(nonatomic, strong) UILabel *nameLabel;
@property(nonatomic, strong) UILabel *detailLabel;
@property(nonatomic, strong) UIImageView *symbol;
- (void)refresh;
@end

typedef NS_ENUM(NSUInteger, DyyinLuckyPhase) {
    DyyinLuckyIdle, DyyinLuckyAvailable, DyyinLuckyScheduled, DyyinLuckyOpening,
    DyyinLuckySubmitted, DyyinLuckyJoined, DyyinLuckyManual, DyyinLuckyEnded
};
@interface DyyinLuckyQuietHostControllerV103 : UIViewController
@end
@implementation DyyinLuckyQuietHostControllerV103
- (BOOL)shouldAutomaticallyForwardAppearanceMethods { return NO; }
- (void)loadView {
    UIView *view = [UIView new];
    view.backgroundColor = UIColor.clearColor;
    view.userInteractionEnabled = NO; view.accessibilityElementsHidden = YES; view.clipsToBounds = YES;
    CALayer *mask = [CALayer layer]; mask.backgroundColor = UIColor.clearColor.CGColor;
    view.layer.mask = mask;
    self.view = view;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.view.layer.mask.frame = self.view.bounds;
    [CATransaction commit];
}
@end
@interface DyyinLuckyCoordinatorV103 : NSObject
@property(nonatomic, weak) UIViewController *host;
@property(nonatomic, weak) id fragment;
@property(nonatomic, weak) id comment;
@property(nonatomic, weak) id commentService;
@property(nonatomic, strong) NSMapTable<NSString *, id> *commentServices;
@property(nonatomic, strong) NSHashTable *seenComments;
@property(nonatomic, weak) UIView *anchorView;
@property(nonatomic, strong) NSHashTable *seenFragments;
@property(nonatomic, strong) NSMutableSet *toastKeys;
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *records;
@property(nonatomic, copy) NSArray<NSString *> *conditionLines;
@property(nonatomic, copy) NSDictionary<NSString *, NSNumber *> *conditionHighlights;
@property(nonatomic, copy) NSString *eligibilityKey;
@property(nonatomic, strong) id userCondition;
@property(nonatomic) NSTimeInterval eligibilityCheckedAt;
@property(nonatomic) BOOL eligibilityPending;
@property(nonatomic) BOOL requiresFans;
@property(nonatomic) BOOL requiresFollow;
@property(nonatomic) BOOL needsFollow;
@property(nonatomic) BOOL needsFanJoin;
@property(nonatomic) BOOL fanPriceInConditions;
@property(nonatomic) NSUInteger taskRechecks;
@property(nonatomic) BOOL fanEligibilityKnown;
@property(nonatomic) BOOL eligibilityBlocked;
@property(nonatomic) DyyinLuckyEligibilityNotice eligibilityNotice;
@property(nonatomic) NSUInteger eligibilityGeneration;
@property(nonatomic) NSUInteger eligibilitySession;
@property(nonatomic, strong) id detailLottery;
@property(nonatomic, weak) id detailStore;
@property(nonatomic, weak) id detailFragment;
@property(nonatomic, strong) id detailSource;
@property(nonatomic, copy) NSArray *detailSourceConditions;
@property(nonatomic, copy) NSString *detailKey;
@property(nonatomic) NSUInteger detailSession;
@property(nonatomic) NSUInteger detailGeneration;
@property(nonatomic) NSUInteger detailAttempts;
@property(nonatomic) NSTimeInterval detailRequestedAt;
@property(nonatomic) BOOL detailPending;
@property(nonatomic) BOOL conditionsPending;
@property(nonatomic, strong) UIViewController *quietController;
@property(nonatomic, strong) DyyinLuckyQuietHostControllerV103 *quietParent;
@property(nonatomic, strong) id quietPanel;
@property(nonatomic, strong) UIView *quietContainer;
@property(nonatomic, weak) id quietFragment;
@property(nonatomic, copy) NSString *quietToken;
@property(nonatomic) BOOL quietCreating;
@property(nonatomic, copy) NSString *prizeTitle;
@property(nonatomic, copy) NSString *roomTitle;
@property(nonatomic, copy) NSString *ownerAvatarURL;
@property(nonatomic, copy) NSString *ownerID;
@property(nonatomic, copy) NSString *prizeQuantity;
@property(nonatomic, copy) NSString *explicitPhraseKey;
@property(nonatomic) NSUInteger explicitPhraseSession;
@property(nonatomic) BOOL discovering;
@property(nonatomic) BOOL needsManualConditions;
@property(nonatomic) BOOL pendingManual;
@property(nonatomic, strong) NSMapTable<NSString *, id> *fragments;
@property(nonatomic, strong) NSMapTable<NSString *, id> *comments;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic, copy) NSString *accountID;
@property(nonatomic, copy) NSString *lotteryID;
@property(nonatomic, copy) NSString *status;
@property(nonatomic, copy) NSString *detail;
@property(nonatomic, copy) NSString *phrase;
@property(nonatomic, copy) NSString *restriction;
@property(nonatomic, copy) NSString *announcedKey;
@property(nonatomic) BOOL discoveryDismissedInRoom;
@property(nonatomic, copy) NSString *attemptedKey;
@property(nonatomic) NSUInteger attemptedSession;
@property(nonatomic, weak) WKWebView *activeWebView;
@property(nonatomic, weak) WKWebView *evaluatingWebView;
@property(nonatomic, strong) NSHashTable<WKWebView *> *webCandidates;
@property(nonatomic, weak) UIWindowScene *requestScene;
@property(nonatomic) NSUInteger probeIndex;
@property(nonatomic, strong) NSMapTable<WKWebView *, NSNumber *> *probeOrder;
@property(nonatomic) NSUInteger evaluationSerial;
@property(nonatomic) BOOL pageReloaded;
@property(nonatomic, copy) NSString *lastProbeStatus;
@property(nonatomic, copy) NSString *activeWebToken;
@property(nonatomic, copy) NSString *fanAttemptToken;
@property(nonatomic, weak) UIView *fanAttemptPanel;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) DyyinLuckyCardV103 *card;
@property(nonatomic, weak) DyyinLuckyPanelControllerV103 *panel;
@property(nonatomic, strong) NSMutableDictionary *history;
@property(nonatomic) DyyinLuckyPhase phase;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger session;
@property(nonatomic) NSUInteger pollGeneration;
@property(nonatomic) BOOL openedPanelByAssistant;

@property(nonatomic, strong) id openedPanel;
@property(nonatomic) NSTimeInterval presentationDeadline;
@property(nonatomic) BOOL roomInactive;
@property(nonatomic) NSTimeInterval enteredAt;
@property(nonatomic) NSUInteger commentRetries;
@property(nonatomic) BOOL commentReceiptPending;
@property(nonatomic, weak) id ownedCommentOwner;
@property(nonatomic, weak) UIView *ownedCommentPanel;
@property(nonatomic, weak) id ownedCommentContext;
@property(nonatomic) NSUInteger ownedCommentGeneration;
@property(nonatomic) NSUInteger ownedCommentSession;
@property(nonatomic) BOOL officialContinuation;
@property(nonatomic) NSUInteger confirmationRefreshes;
@property(nonatomic) NSTimeInterval confirmationRefreshedAt;
@property(nonatomic) NSTimeInterval deadline;
@property(nonatomic) NSTimeInterval scheduledAt;
@property(nonatomic) NSTimeInterval openedAt;
@property(nonatomic) BOOL paused;
@property(nonatomic) BOOL backgrounded;
@property(nonatomic) BOOL evaluating;
@property(nonatomic) BOOL joinActionSent;
@property(nonatomic) NSTimeInterval taskRecheckAt;
@property(nonatomic) BOOL openingAuthorized;
+ (instancetype)shared;
- (void)enterHost:(UIViewController *)host;
- (void)enterHost:(UIViewController *)host roomID:(NSString *)roomID;
- (void)discoverVisibleRoom;
- (void)observeCommentService:(id)service;
- (void)observeCommentFromLoader:(id)loader;
- (id)resolveCommentSender;
- (void)synchronizeCountdown;
- (void)nativeClockUpdated:(id)store;
- (BOOL)phraseAuthorized;
- (id)commentPanelOwner;
- (void)captureCommentPanelFrom:(id)owner previous:(id)previous;
- (void)closeConfirmedCommentPanel;
- (void)observeComponent:(id)component comment:(BOOL)isComment service:(BOOL)service;
- (void)announce:(NSString *)stage message:(NSString *)message;
- (void)recordStage:(NSString *)stage message:(NSString *)message;
- (void)showDiscoveryPrompt;
- (BOOL)attempted;
- (NSString *)conditionSummary;
- (void)leaveHost:(UIViewController *)host;
- (void)suspendHost:(UIViewController *)host;
- (BOOL)ownsVisiblePanel;
- (BOOL)officialPanelVisible;
- (void)considerAutoJoin;
- (void)bindFragment:(id)fragment comment:(BOOL)isComment;
- (void)unbindFragment:(id)fragment comment:(BOOL)isComment;
- (void)lotteryChanged:(id)fragment;
- (void)lotteryEnded:(id)fragment;
- (void)participationChanged:(id)fragment;
- (void)webReady:(WKWebView *)web;
- (void)webAppeared:(WKWebView *)web;
- (BOOL)requestValid;
- (void)recordProbe:(NSString *)status;
- (void)closeOwnedOfficialPanel;
- (void)resetEligibility;
- (void)refreshFanEligibility;
- (BOOL)eligibilityAllowsJoin;
- (void)resetDetails;
- (id)conditionLottery;
- (void)refreshConditions;
- (BOOL)quietRequestValid;
- (BOOL)attachQuietController:(UIViewController *)controller router:(id)router schema:(id)schema context:(id)context completion:(id)completion;
- (void)captureQuietPanel:(id)panel;
- (void)removeQuietPanel;
- (void)userOpenedLottery:(id)fragment;
- (void)preferencesChanged;
- (void)tick;
- (void)emit;
- (void)cancelPending;
- (void)joinRequested;
- (void)openOfficial;
- (void)togglePause;
- (BOOL)contextValid;
- (NSString *)countdown;
- (NSString *)key;
- (void)presentFrom:(UIViewController *)source;
- (void)presentFrom:(UIViewController *)source prompt:(BOOL)prompt;
@end

@interface DyyinLuckyPanelControllerV103 : UIViewController
@property(nonatomic, weak) DyyinLuckyCoordinatorV103 *coordinator;
@property(nonatomic) NSUInteger boundSession;
@property(nonatomic) BOOL liveBound;
@property(nonatomic) BOOL discoveryPrompt;
@property(nonatomic, strong) UIButton *laterButton;
@property(nonatomic, strong) UIButton *muteButton;
@property(nonatomic, strong) UILabel *countdownLabel;
@property(nonatomic, strong) UILabel *detailLabel;
@property(nonatomic, strong) UILabel *modeLabel;
@property(nonatomic, strong) UILabel *prizeLabel;
@property(nonatomic, strong) UILabel *quantityLabel;
@property(nonatomic, strong) UILabel *hostLabel;
@property(nonatomic, strong) UIImageView *avatarView;
@property(nonatomic, strong) UIView *centerCard;
@property(nonatomic, strong) UIButton *joinButton;
- (void)refresh;
@end
static UIColor *DyyinLuckyLiveAccent(void) {
    return [DyyinAccent() resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
}
static UIColor *DyyinLuckyButtonTitleColor(void) {
    UIColor *accent = DyyinAccent();
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        CGFloat red = 0, green = 0, blue = 0, alpha = 1;
        [[accent resolvedColorWithTraitCollection:traits] getRed:&red green:&green blue:&blue alpha:&alpha];
        double r = red <= 0.04045 ? red / 12.92 : pow((red + 0.055) / 1.055, 2.4);
        double g = green <= 0.04045 ? green / 12.92 : pow((green + 0.055) / 1.055, 2.4);
        double b = blue <= 0.04045 ? blue / 12.92 : pow((blue + 0.055) / 1.055, 2.4);
        return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.179 ? UIColor.blackColor : UIColor.whiteColor;
    }];
}
@implementation DyyinLuckyCardV103
- (void)setHidden:(BOOL)hidden {
    [super setHidden:DyyinLiveEntryHidden(self,hidden,@"lucky.entry",self.symbol.image,self.detailLabel.text)];
    DyyinLiveEntryRefreshPlayback(self.symbol);
    DyyinLiveEntryDockRefresh(self);
}
- (void)didMoveToSuperview { [super didMoveToSuperview]; DyyinLiveEntryRefresh(self); }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor colorWithWhite:0.07 alpha:0.94];
        self.layer.cornerRadius = 20;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 1;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.15].CGColor;
        self.layer.shadowColor = UIColor.blackColor.CGColor;
        self.layer.shadowOpacity = 0.18; self.layer.shadowRadius = 9; self.layer.shadowOffset = CGSizeMake(0, 4);
        self.symbol = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"gift.fill"]];
        self.symbol.tintColor = DyyinLuckyLiveAccent(); self.symbol.contentMode = UIViewContentModeScaleAspectFit;
        self.nameLabel = [UILabel new]; self.nameLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; self.nameLabel.textColor = UIColor.whiteColor;
        self.detailLabel = [UILabel new]; self.detailLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightMedium];
        self.detailLabel.textColor = [UIColor colorWithWhite:0.86 alpha:1];
        self.nameLabel.adjustsFontSizeToFitWidth = YES; self.nameLabel.minimumScaleFactor = 0.85;
        self.detailLabel.adjustsFontSizeToFitWidth = YES; self.detailLabel.minimumScaleFactor = 0.85;
        for (UIView *view in @[self.symbol, self.nameLabel, self.detailLabel]) { view.userInteractionEnabled = NO; [self addSubview:view]; }
        [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
        UIPanGestureRecognizer *drag=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(panned:)];
        drag.maximumNumberOfTouches=1; [self addGestureRecognizer:drag];
        [self addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]];
        self.isAccessibilityElement = YES; self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityHint = @"点按打开福袋，长按展开或收起，也可拖动位置";
    }
    return self;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    DyyinLiveEntryDockRefresh(self);
    UIGestureRecognizer *drag=self.gestureRecognizers.firstObject;
    if (!drag) return;
    for (UIView *parent=self.superview;parent;parent=parent.superview)
        for (UIGestureRecognizer *gesture in parent.gestureRecognizers)
            if ([gesture isKindOfClass:UIPanGestureRecognizer.class] && ((UIPanGestureRecognizer *)gesture).minimumNumberOfTouches==1)
                [gesture requireGestureRecognizerToFail:drag];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    DyyinApplyLiveEntryGlass(self,20);
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    BOOL compact = DyyinBool(@"lucky.compact");
    DyyinLiveEntryApplyAppearance(self,@"lucky.entry");
    UIImage *custom=DyyinLiveEntryCustomizedIcon(@"lucky.entry",nil);
    BOOL iconOnly=DyyinLiveEntryTextHidden(@"lucky.entry");
    CGFloat scale=DyyinLiveEntryIconScale(@"lucky.entry");
    CGFloat side=(iconOnly ? (compact ? 40 : 34) : compact ? 19 : 20)*scale;
    CGFloat x=iconOnly || compact ? (w-side)/2 : 10;
    CGFloat y=!iconOnly && compact ? (h-15-side)/2 : (h-side)/2;
    CGRect iconFrame=CGRectMake(x,y,side,side);
    DyyinLiveEntryLayoutIcon(self.symbol,custom,iconFrame,NO);
    self.nameLabel.hidden = YES;
    self.detailLabel.hidden = iconOnly;
    self.detailLabel.frame = compact ? CGRectMake(2,h-18,w-4,13) : CGRectMake(17+side,(h-18)/2,MAX(0,w-23-side),18);
    self.detailLabel.textAlignment = compact ? NSTextAlignmentCenter : NSTextAlignmentLeft;
    self.detailLabel.font = [UIFont monospacedDigitSystemFontOfSize:compact ? 9 : 12 weight:UIFontWeightSemibold];
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:20].CGPath;
}
- (void)refresh {
    DyyinLuckyCoordinatorV103 *c = self.coordinator;
    self.symbol.tintColor = DyyinLuckyLiveAccent();
    [self setNeedsLayout];
    NSInteger seconds = MAX(0,(NSInteger)ceil(c.deadline-CACurrentMediaTime()));
    self.detailLabel.text = c.paused ? @"已暂停" : c.lotteryID.length && c.deadline > 0 && c.phase != DyyinLuckyEnded ?
        [NSString stringWithFormat:@"%02ld:%02ld",(long)(seconds/60),(long)(seconds%60)] : @"福袋";
    self.accessibilityLabel = [NSString stringWithFormat:@"抖音功能优化福袋，%@，%@", c.status ?: @"等待福袋", [c countdown]];
    DyyinLiveEntryRefresh(self);
}
- (void)held:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    [DyyinPreferences() setBool:!DyyinBool(@"lucky.compact") forKey:@"lucky.compact"];
    [self.coordinator emit]; [self setNeedsLayout];
}
- (void)tapped { [self.coordinator presentFrom:self.coordinator.host]; }
- (void)panned:(UIPanGestureRecognizer *)gesture {
    UIView *parent = self.superview; if (!parent) return;
    if (gesture.state==UIGestureRecognizerStateBegan) DyyinLiveEntryInteract(self,YES);
    CGPoint delta = [gesture translationInView:parent];
    CGRect available = UIEdgeInsetsInsetRect(parent.bounds, parent.safeAreaInsets);
    available = CGRectInset(available, 10, 10);
    CGRect frame = CGRectOffset(self.frame, delta.x, delta.y);
    frame.origin.x = fmax(CGRectGetMinX(available), fmin(frame.origin.x, CGRectGetMaxX(available) - frame.size.width));
    frame.origin.y = fmax(CGRectGetMinY(available), fmin(frame.origin.y, CGRectGetMaxY(available) - frame.size.height));
    self.frame = frame; [gesture setTranslation:CGPointZero inView:parent];
    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled || gesture.state == UIGestureRecognizerStateFailed) {
        DyyinLiveEntryInteract(self,NO);
        frame=DyyinLiveEntrySnap(frame,available);
        frame=DyyinLiveOverlayAvoidOverlap(self,frame);
        if (CGRectIsEmpty(frame)) { self.hidden=YES; return; }
        DyyinLiveEntryPlace(self,frame,YES);
        [DyyinPreferences() setDouble:frame.origin.x / fmax(1, parent.bounds.size.width) forKey:@"lucky.cardX"];
        [DyyinPreferences() setDouble:frame.origin.y / fmax(1, parent.bounds.size.height) forKey:@"lucky.cardY"];
    }
}
@end

static UILabel *DyyinLuckyLabel(UIFontTextStyle style, UIColor *color) {
    UILabel *label = [UILabel new]; label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES; label.textColor = color; label.numberOfLines = 0;
    return label;
}
static UIButton *DyyinLuckyButton(NSString *title, BOOL filled, id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal]; button.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold] maximumPointSize:24];
    button.titleLabel.adjustsFontForContentSizeCategory = YES; button.titleLabel.numberOfLines = 0;
    button.titleLabel.textAlignment = NSTextAlignmentCenter;
    button.contentEdgeInsets = UIEdgeInsetsMake(14, 14, 14, 14);
    button.layer.cornerRadius = 16; button.layer.cornerCurve = kCACornerCurveContinuous;
    button.backgroundColor = filled ? DyyinAccent() : DyyinCardBackground();
    [button setTitleColor:filled ? DyyinLuckyButtonTitleColor() : UIColor.labelColor forState:UIControlStateNormal];
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:50].active = YES;
    return button;
}
static UIColor *DyyinLuckyTint(UIColor *color) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return [[color resolvedColorWithTraitCollection:traits] colorWithAlphaComponent:traits.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.18 : 0.10];
    }];
}
static UIView *DyyinLuckyInfoBlock(UILabel *label, NSString *symbol, UIColor *color) {
    UIView *block = [UIView new]; block.backgroundColor = DyyinLuckyTint(color);
    block.layer.cornerRadius = 16; block.layer.cornerCurve = kCACornerCurveContinuous;
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    icon.tintColor = color; icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.translatesAutoresizingMaskIntoConstraints = NO; label.translatesAutoresizingMaskIntoConstraints = NO;
    [block addSubview:icon]; [block addSubview:label];
    [NSLayoutConstraint activateConstraints:@[[icon.widthAnchor constraintEqualToConstant:22], [icon.heightAnchor constraintEqualToConstant:24],
        [icon.leadingAnchor constraintEqualToAnchor:block.leadingAnchor constant:14], [icon.topAnchor constraintEqualToAnchor:block.topAnchor constant:15],
        [label.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:11], [label.trailingAnchor constraintEqualToAnchor:block.trailingAnchor constant:-15],
        [label.topAnchor constraintEqualToAnchor:block.topAnchor constant:14], [label.bottomAnchor constraintEqualToAnchor:block.bottomAnchor constant:-14],
        [block.heightAnchor constraintGreaterThanOrEqualToConstant:52]]];
    return block;
}
@implementation DyyinLuckyPanelControllerV103
- (void)viewDidLoad {
    [super viewDidLoad]; self.overrideUserInterfaceStyle = DyyinInterfaceStyle();
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.42]; self.view.accessibilityViewIsModal = YES;
    UIView *card = [UIView new]; self.centerCard = card; card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = DyyinCardBackground(); card.layer.cornerRadius = 24; card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.shadowColor = UIColor.blackColor.CGColor; card.layer.shadowOpacity = 0.2; card.layer.shadowRadius = 24;
    card.layer.shadowOffset = CGSizeMake(0,10); [self.view addSubview:card];
    UIScrollView *scroll = [UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = NO; scroll.showsVerticalScrollIndicator = YES; [card addSubview:scroll];
    UIStackView *body = [UIStackView new]; body.axis = UILayoutConstraintAxisVertical; body.spacing = 8;
    body.translatesAutoresizingMaskIntoConstraints = NO; [scroll addSubview:body];
    UIView *avatarRow = [UIView new]; self.avatarView = [UIImageView new]; self.avatarView.translatesAutoresizingMaskIntoConstraints = NO;
    self.avatarView.backgroundColor = DyyinLuckyTint(DyyinAccent()); self.avatarView.contentMode = UIViewContentModeScaleAspectFill;
    self.avatarView.clipsToBounds = YES; self.avatarView.layer.cornerRadius = 28;
    self.avatarView.isAccessibilityElement = NO; [avatarRow addSubview:self.avatarView]; [body addArrangedSubview:avatarRow];
    [NSLayoutConstraint activateConstraints:@[[avatarRow.heightAnchor constraintEqualToConstant:56],
        [self.avatarView.widthAnchor constraintEqualToConstant:56], [self.avatarView.heightAnchor constraintEqualToConstant:56],
        [self.avatarView.centerXAnchor constraintEqualToAnchor:avatarRow.centerXAnchor], [self.avatarView.topAnchor constraintEqualToAnchor:avatarRow.topAnchor]]];
    self.hostLabel = DyyinLuckyLabel(UIFontTextStyleSubheadline,UIColor.labelColor); self.hostLabel.textAlignment = NSTextAlignmentCenter;
    self.hostLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold] maximumPointSize:20];
    [body addArrangedSubview:self.hostLabel]; [body setCustomSpacing:12 afterView:self.hostLabel];
    self.prizeLabel = DyyinLuckyLabel(UIFontTextStyleHeadline,UIColor.labelColor); self.prizeLabel.textAlignment = NSTextAlignmentCenter;
    self.prizeLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[UIFont systemFontOfSize:19 weight:UIFontWeightSemibold] maximumPointSize:25];
    [body addArrangedSubview:self.prizeLabel];
    self.quantityLabel = DyyinLuckyLabel(UIFontTextStyleSubheadline,UIColor.systemOrangeColor); self.quantityLabel.textAlignment = NSTextAlignmentCenter;
    [body addArrangedSubview:self.quantityLabel];
    self.countdownLabel = DyyinLuckyLabel(UIFontTextStyleHeadline,DyyinAccent()); self.countdownLabel.textAlignment = NSTextAlignmentCenter;
    self.countdownLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:21 weight:UIFontWeightSemibold] maximumPointSize:28];
    [body addArrangedSubview:self.countdownLabel]; [body setCustomSpacing:12 afterView:self.countdownLabel];
    self.detailLabel = DyyinLuckyLabel(UIFontTextStyleSubheadline,UIColor.labelColor);
    self.detailLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[UIFont systemFontOfSize:14] maximumPointSize:21];
    UILabel *conditionHeading = DyyinLuckyLabel(UIFontTextStyleCaption1,UIColor.secondaryLabelColor);
    conditionHeading.text = @"参与条件"; conditionHeading.accessibilityTraits |= UIAccessibilityTraitHeader;
    [body addArrangedSubview:conditionHeading];
    [body addArrangedSubview:DyyinLuckyInfoBlock(self.detailLabel,@"text.bubble",UIColor.systemBlueColor)];
    self.modeLabel = DyyinLuckyLabel(UIFontTextStyleCaption1,UIColor.secondaryLabelColor); self.modeLabel.textAlignment = NSTextAlignmentCenter;
    [body addArrangedSubview:self.modeLabel];
    self.joinButton = DyyinLuckyButton(@"一键参与",YES,self,@selector(join));
    self.joinButton.contentEdgeInsets = UIEdgeInsetsMake(10,12,10,12);
    self.laterButton = [UIButton buttonWithType:UIButtonTypeSystem]; [self.laterButton setTitle:@"稍后再说" forState:UIControlStateNormal];
    self.muteButton = [UIButton buttonWithType:UIButtonTypeSystem]; [self.muteButton setTitle:@"不再提示" forState:UIControlStateNormal];
    for (UIButton *button in @[self.laterButton,self.muteButton]) {
        button.tintColor = UIColor.secondaryLabelColor; button.titleLabel.font = [UIFont systemFontOfSize:13];
        button.contentEdgeInsets = UIEdgeInsetsMake(9,4,9,4);
        [button.heightAnchor constraintGreaterThanOrEqualToConstant:36].active = YES;
    }
    self.muteButton.accessibilityHint = @"本场福袋不再提醒，下一场仍会按设置提示";
    [self.laterButton addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.muteButton addTarget:self action:@selector(muteCurrent) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *secondary = [[UIStackView alloc] initWithArrangedSubviews:@[self.laterButton,self.muteButton]];
    secondary.axis = UILayoutConstraintAxisHorizontal; secondary.distribution = UIStackViewDistributionFillEqually; secondary.spacing = 8;
    UIStackView *actions = [[UIStackView alloc] initWithArrangedSubviews:@[self.joinButton,secondary]];
    actions.axis = UILayoutConstraintAxisVertical; actions.spacing = 4; actions.translatesAutoresizingMaskIntoConstraints = NO; [card addSubview:actions];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem]; close.translatesAutoresizingMaskIntoConstraints = NO;
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal]; close.tintColor = UIColor.secondaryLabelColor;
    close.accessibilityLabel = @"关闭福袋弹窗";

    [close addTarget:self action:@selector(dismissDiscoveryPrompt) forControlEvents:UIControlEventTouchUpInside]; [card addSubview:close];
    NSLayoutConstraint *width = [card.widthAnchor constraintEqualToConstant:304]; width.priority = 999;
    NSLayoutConstraint *bodyHeight = [scroll.heightAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.heightAnchor]; bodyHeight.priority = 749;
    [NSLayoutConstraint activateConstraints:@[width,bodyHeight,
        [card.widthAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.widthAnchor constant:-40],
        [card.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        [card.topAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [card.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
        [scroll.topAnchor constraintEqualToAnchor:card.topAnchor constant:20],
        [scroll.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],
        [scroll.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],
        [scroll.heightAnchor constraintLessThanOrEqualToConstant:330],
        [scroll.heightAnchor constraintGreaterThanOrEqualToConstant:65],
        [body.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [body.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [body.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [body.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [body.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [actions.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:12],
        [actions.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],
        [actions.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],
        [actions.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10],
        [close.topAnchor constraintEqualToAnchor:card.topAnchor constant:2],
        [close.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:2],
        [close.widthAnchor constraintEqualToConstant:44], [close.heightAnchor constraintEqualToConstant:44]
    ]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:DyyinLuckyStateChanged object:nil]; [self refresh];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated]; self.overrideUserInterfaceStyle = DyyinInterfaceStyle(); self.coordinator.card.hidden = YES; [self refresh];
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification,self.hostLabel); }
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated]; DyyinLuckyCoordinatorV103 *c = self.coordinator;
    if (c.panel == self) c.panel = nil; [c emit];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)refresh {
    if (!self.isViewLoaded) return;
    DyyinLuckyCoordinatorV103 *c = self.coordinator;
    BOOL bound = self.liveBound && self.boundSession == c.session;
    BOOL available = bound && [c contextValid] && c.lotteryID.length && c.phase != DyyinLuckyEnded;
    self.hostLabel.text = c.roomTitle.length ? c.roomTitle : @"当前主播";
    DyyinLoadAvatar(self.avatarView,c.ownerAvatarURL,c.ownerID.length ? c.ownerID : c.roomID);
    self.prizeLabel.text = c.prizeTitle ?: @"本场福袋";
    self.quantityLabel.text = c.prizeQuantity; self.quantityLabel.hidden = !c.prizeQuantity.length;
    self.countdownLabel.text = [c countdown];
    NSMutableArray *numberedConditions = [NSMutableArray new];
    [c.conditionLines enumerateObjectsUsingBlock:^(NSString *line,NSUInteger index,BOOL *stop) {
        [numberedConditions addObject:c.conditionLines.count > 1 ? [NSString stringWithFormat:@"%lu. %@",(unsigned long)index+1,line] : line];
    }];
    NSMutableAttributedString *details = [[NSMutableAttributedString alloc] initWithString:@""];
    [numberedConditions enumerateObjectsUsingBlock:^(NSString *line, NSUInteger index, BOOL *stop) {
        NSInteger highlight = [c.conditionHighlights[c.conditionLines[index]] integerValue];
        UIColor *color = highlight == 3 ? UIColor.systemRedColor : highlight == 2 ? UIColor.systemGreenColor : highlight == 1 ? UIColor.systemOrangeColor : UIColor.labelColor;
        UIFont *font = highlight ? [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold] maximumPointSize:21] : self.detailLabel.font;
        [details appendAttributedString:[[NSAttributedString alloc] initWithString:[(index ? @"\n" : @"") stringByAppendingString:line] attributes:@{NSForegroundColorAttributeName:color,NSFontAttributeName:font}]];
    }];
    if (!details.length) [details appendAttributedString:[[NSAttributedString alloc] initWithString:@"无需额外条件" attributes:@{NSForegroundColorAttributeName:UIColor.labelColor,NSFontAttributeName:self.detailLabel.font}]];
    self.detailLabel.attributedText = details;
    BOOL pending = c.phase == DyyinLuckyScheduled || c.phase == DyyinLuckyOpening || c.phase == DyyinLuckySubmitted;
    NSString *note = !DyyinBool(@"lucky.enabled") ? @"福袋助手未开启" : !bound ? @"本场会话已结束" :
        c.phase == DyyinLuckyJoined ? @"抖音已确认参与，等待开奖" : c.phase == DyyinLuckyManual ? c.detail :
        pending ? c.status : c.needsManualConditions ? c.restriction : c.phrase.length ? @"参与时发送上方口令一次" : @"";
    self.modeLabel.text = note; self.modeLabel.hidden = !note.length;
    NSString *title = c.paused ? @"继续本场助手" : c.phase == DyyinLuckyJoined ? @"已参与 · 等待开奖" :
        pending ? @"正在参与…" : c.needsManualConditions ? (c.eligibilityPending || c.conditionsPending ? @"正在核对条件…" : @"本场不自动参与") : @"一键参与";
    [self.joinButton setTitle:title forState:UIControlStateNormal];
    self.joinButton.enabled = available && DyyinBool(@"lucky.enabled") && !pending && !c.needsManualConditions && c.phase != DyyinLuckyJoined;
    self.joinButton.alpha = self.joinButton.enabled ? 1 : 0.55;
    self.muteButton.enabled = available; self.joinButton.backgroundColor = DyyinAccent();
    [self.joinButton setTitleColor:DyyinLuckyButtonTitleColor() forState:UIControlStateNormal];
}
- (void)muteCurrent {
    DyyinLuckyCoordinatorV103 *c = self.coordinator;
    if (!self.liveBound || c.session != self.boundSession || ![c key].length) return;
    NSString *key = [c key]; NSMutableDictionary *entry = [c.history[key] mutableCopy] ?: [NSMutableDictionary new];
    entry[@"muted"] = @YES; entry[@"time"] = @(NSDate.date.timeIntervalSince1970); c.history[key] = entry;
    [DyyinPreferences() setObject:c.history forKey:@"lucky.handled"]; [self close];
}
- (void)dismissDiscoveryPrompt {
    DyyinLuckyCoordinatorV103 *c = self.coordinator;
    if (self.discoveryPrompt && self.liveBound && c.session == self.boundSession) {
        c.discoveryDismissedInRoom = YES;
        DyyinShowToast(@"lucky", @"当前直播间不再弹出福袋提醒", NO, NO);
    }
    [self close];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)join {
    DyyinLuckyCoordinatorV103 *c = self.coordinator; if (!self.liveBound || self.boundSession != c.session) return;
    if (c.paused) { [c togglePause]; return; }
    NSUInteger session = c.session; NSString *key = [c key];
    [self dismissViewControllerAnimated:YES completion:^{
        if (c.session == session && key.length && [key isEqual:[c key]]) [c joinRequested];
        else DyyinLuckyToast(@"本场福袋已变化，请重新确认。");
    }];
}
@end
@implementation DyyinLuckyCoordinatorV103
+ (instancetype)shared {
    static DyyinLuckyCoordinatorV103 *coordinator; static dispatch_once_t once;
    dispatch_once(&once, ^{ coordinator = [DyyinLuckyCoordinatorV103 new]; }); return coordinator;
}
- (instancetype)init {
    if ((self = [super init])) {

        if ([DyyinPreferences() boolForKey:@"lucky.promptDismissed"]) {
            [DyyinPreferences() setBool:YES forKey:@"lucky.prompt"];
            [DyyinPreferences() removeObjectForKey:@"lucky.promptDismissed"];
        }
        _fragments = [NSMapTable strongToWeakObjectsMapTable]; _comments = [NSMapTable strongToWeakObjectsMapTable];
        _seenFragments = [NSHashTable weakObjectsHashTable]; _seenComments = [NSHashTable weakObjectsHashTable];
        _commentServices = [NSMapTable strongToWeakObjectsMapTable]; _toastKeys = [NSMutableSet new];
        id records = [DyyinPreferences() objectForKey:@"lucky.records"];
        _records = [NSMutableArray new];
        if ([records isKindOfClass:NSArray.class]) for (id record in records)
            if ([record isKindOfClass:NSDictionary.class] && [record[@"updated"] respondsToSelector:@selector(doubleValue)] &&
                [record[@"updated"] doubleValue] > NSDate.date.timeIntervalSince1970 - 30 * 86400) [_records addObject:record];
        id history = [DyyinPreferences() objectForKey:@"lucky.handled"];
        _history = [history isKindOfClass:NSDictionary.class] ? [history mutableCopy] : [NSMutableDictionary new];
        _status = @"等待进入直播间"; _detail = @"进入直播间后，抖音功能优化会为你留意当前福袋。";
        _backgrounded = UIApplication.sharedApplication.applicationState != UIApplicationStateActive;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(background) name:UIApplicationWillResignActiveNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(foreground) name:UIApplicationDidBecomeActiveNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overlaysChanged:) name:DyyinLiveOverlaysVisibilityDidChangeNotification object:nil];
        [self pruneHistory];
    } return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (NSString *)key {
    if (!self.roomID.length || !self.lotteryID.length) return nil;
    return [NSString stringWithFormat:@"%@/%@/%@", self.accountID.length ? self.accountID : @"local", self.roomID, self.lotteryID];
}
- (void)pruneHistory {
    NSTimeInterval cutoff = NSDate.date.timeIntervalSince1970 - 48 * 3600;
    for (NSString *key in self.history.allKeys) {
        id value = self.history[key];
        if (![value isKindOfClass:NSDictionary.class] || [value[@"time"] doubleValue] < cutoff) [self.history removeObjectForKey:key];
    }
    if (self.history.count > 128) {
        NSArray *ordered = [self.history.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            return [self.history[a][@"time"] compare:self.history[b][@"time"]];
        }];
        [self.history removeObjectsForKeys:[ordered subarrayWithRange:NSMakeRange(0, self.history.count - 128)]];
    }
}
- (void)remember:(NSString *)stage phrase:(BOOL)phrase {
    NSString *key = [self key]; if (!key) return;
    NSMutableDictionary *entry = [self.history[key] mutableCopy] ?: [NSMutableDictionary new];
    entry[@"time"] = @(NSDate.date.timeIntervalSince1970);
    if (stage) entry[@"stage"] = stage;
    if ([@[@"submitted", @"joined"] containsObject:stage]) entry[@"submitted"] = @YES;
    if ([stage isEqual:@"fan"] || [stage isEqual:@"fanConfirm"] || [stage isEqual:@"follow"]) entry[stage]=@YES;
    if (phrase) entry[@"phrase"] = @YES;
    if ([stage isEqual:@"phrase-confirmed"]) entry[@"phraseConfirmed"] = @YES;
    self.history[key] = entry; [self pruneHistory];
    [DyyinPreferences() setObject:self.history forKey:@"lucky.handled"];
}
- (BOOL)attempted {
    NSString *stage = self.history[[self key] ?: @""][@"stage"];
    return [stage isEqual:@"joined"] || (self.attemptedSession == self.session && [self.attemptedKey isEqual:[self key]]);
}
- (NSString *)conditionSummary {
    return self.conditionLines.count ? [self.conditionLines componentsJoinedByString:@"\n"] : @"无需额外条件，以官方页面为准。";
}
- (void)recordStage:(NSString *)stage message:(NSString *)message {
    NSString *key = [self key]; if (!key.length || !stage.length) return;
    NSTimeInterval cutoff = NSDate.date.timeIntervalSince1970 - 30 * 86400;
    NSIndexSet *expired = [self.records indexesOfObjectsPassingTest:^BOOL(NSDictionary *obj, NSUInteger idx, BOOL *stop) { return [obj[@"updated"] doubleValue] < cutoff; }];
    [self.records removeObjectsAtIndexes:expired];
    NSUInteger index = [self.records indexOfObjectPassingTest:^BOOL(NSDictionary *obj, NSUInteger idx, BOOL *stop) { return [obj[@"key"] isEqual:key]; }];
    NSMutableDictionary *record = index != NSNotFound ? [self.records[index] mutableCopy] : [NSMutableDictionary new];
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    if (!record[@"created"]) record[@"created"] = @(now);
    record[@"key"] = key; record[@"account"] = self.accountID ?: @"";
    record[@"room"] = self.roomID ?: @""; record[@"lottery"] = self.lotteryID ?: @"";
    record[@"roomTitle"] = self.roomTitle ?: @"直播间"; record[@"prize"] = self.prizeTitle ?: @"福袋";
    record[@"conditions"] = self.conditionLines ?: @[]; record[@"updated"] = @(now);
    NSMutableArray *events = [record[@"events"] mutableCopy] ?: [NSMutableArray new];
    NSDictionary *last = events.lastObject;
    if (![last[@"message"] isEqual:message] || now - [last[@"time"] doubleValue] >= 30) {
        [events addObject:@{@"stage": stage, @"message": message ?: @"", @"time": @(now)}];
        while (events.count > 20) [events removeObjectAtIndex:0];
    }
    if ([stage isEqual:@"joined"]) {
        record[@"confirmed"] = @YES;
        if (DyyinBool(@"lucky.drawReminder")) {
            id room=DyyinRead(self.fragment,@"room") ?: DyyinRead(DyyinRead(self.fragment,@"store"),@"roomModel");
            id owner=DyyinRead(room,@"owner") ?: DyyinRead(DyyinRead(room,@"roomModel"),@"owner");
            NSMutableDictionary *person=[DyyinDrawReminderOwner(owner) mutableCopy];
            if (![person[@"name"] length]) person[@"name"]=self.roomTitle ?: @"";
            if (![person[@"avatar"] length]) person[@"avatar"]=self.ownerAvatarURL ?: @"";
            DyyinRememberDraw(@"lucky",self.accountID,self.roomID,self.lotteryID,self.prizeTitle,person,self.deadline-CACurrentMediaTime());
        }
    }
    if ([stage isEqual:@"phrase-awaiting"]) record[@"phraseSubmitted"] = @YES;
    if ([stage isEqual:@"submitted"]) record[@"joinSubmitted"] = @YES;
    if ([stage isEqual:@"left"]) record[@"roomLeft"] = @YES;
    record[@"stage"] = stage; record[@"message"] = message ?: @""; record[@"events"] = events;
    if (index != NSNotFound) [self.records removeObjectAtIndex:index];
    [self.records insertObject:record atIndex:0];
    while (self.records.count > 200) [self.records removeLastObject];
    [DyyinPreferences() setObject:self.records forKey:@"lucky.records"];
}
- (void)announce:(NSString *)stage message:(NSString *)message {
    if (!DyyinBool(@"lucky.enabled") || !message.length) return;
    BOOL joined = [stage isEqual:@"joined"];
    BOOL skipped = [@[@"fans-unmet", @"eligibility-unknown", @"eligibility-restricted"] containsObject:stage];
    if (joined) {
        BOOL paidFanJoin=[self.history[[self key] ?: @""][@"fan"] boolValue];
        message=paidFanJoin ? @"本场福袋已参与\n报名已确认 · 入团标价 1 钻，实际扣费请以官方记录为准" : @"本场福袋已参与\n报名已确认，请留在直播间等待开奖";
    }
    [self recordStage:stage message:message];
    if (!joined && (!skipped || ![DyyinString(@"lucky.mode") isEqual:@"auto"])) return;
    if (skipped && [self.history[[self key] ?: @""][@"skipNotice"] boolValue]) return;
    NSString *token = [NSString stringWithFormat:@"%lu/%@/%@", (unsigned long)self.session, [self key] ?: self.roomID ?: @"", skipped ? @"eligibility-skip" : stage];
    if ([self.toastKeys containsObject:token]) return;
    [self.toastKeys addObject:token];
    NSUInteger session = self.session; NSString *lotteryKey = [self key];
    DyyinLuckyEligibilityNotice notice = self.eligibilityNotice;
    __weak typeof(self) weakSelf = self;
    DyyinEnqueueLiveToast(token,@"lucky",message,joined,self.host.viewIfLoaded.window,^BOOL {
        DyyinLuckyCoordinatorV103 *c=weakSelf;
        BOOL valid=c && c.session==session && [lotteryKey isEqual:[c key]] && !c.backgrounded &&
            DyyinBool(@"lucky.enabled") && [c contextValid];
        if (skipped) valid=valid && [DyyinString(@"lucky.mode") isEqual:@"auto"] && !c.paused &&
            !c.eligibilityPending && c.phase==DyyinLuckyAvailable && notice==c.eligibilityNotice && notice!=DyyinLuckyEligibilityNoticeNone;
        if (!valid && skipped && c.session==session) [c.toastKeys removeObject:token];
        return valid;
    },^{
        DyyinLuckyCoordinatorV103 *c=weakSelf;
        if (skipped && c.session==session && [lotteryKey isEqual:[c key]]) {
            NSMutableDictionary *entry=[c.history[lotteryKey] mutableCopy] ?: [NSMutableDictionary new];
            entry[@"skipNotice"]=@YES; entry[@"time"]=@(NSDate.date.timeIntervalSince1970);
            c.history[lotteryKey]=entry; [c pruneHistory];
            [DyyinPreferences() setObject:c.history forKey:@"lucky.handled"];
        }
    });
}
- (void)announceEligibilitySkip {
    if (self.eligibilityPending || ![DyyinString(@"lucky.mode") isEqual:@"auto"] ||
        [self.history[[self key] ?: @""][@"skipNotice"] boolValue]) return;
    switch (self.eligibilityNotice) {
        case DyyinLuckyEligibilityNoticeFans:
            [self announce:@"fans-unmet" message:@"灯牌条件未满足，已跳过本场福袋"]; break;
        case DyyinLuckyEligibilityNoticeUnknown:
            [self announce:@"eligibility-unknown" message:@"暂未确认参与资格，已跳过本场福袋"]; break;
        case DyyinLuckyEligibilityNoticeRestricted:
            [self announce:@"eligibility-restricted" message:@"本场参与资格受限，已跳过自动参与"]; break;
        default: break;
    }
}
- (void)observeComponent:(id)component comment:(BOOL)isComment service:(BOOL)service {
    if (!component) return;
    if (service) DyyinMarkLiveComponent(component);
    else {
        if ([objc_getAssociatedObject(component, &DyyinLuckyComponentRetiredKey) boolValue]) return;
        if (!objc_getAssociatedObject(component, &DyyinLuckyComponentAccountKey)) DyyinMarkLiveComponent(component);
    }
    if (!isComment) [self.seenFragments addObject:component]; else [self.seenComments addObject:component];
    DyyinRecordHook(isComment ? @"福袋运行 / 已观察评论组件" : @"福袋运行 / 已观察福袋组件", YES);
    [self bindFragment:component comment:isComment];
    if (!isComment && DyyinBool(@"lucky.enabled")) [self discoverVisibleRoom];
}
- (void)discoverVisibleRoom {
    if (self.discovering || self.backgrounded || !DyyinBool(@"lucky.enabled")) return;
    self.discovering = YES;
    NSArray *candidates = [self.seenFragments.allObjects sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        return [objc_getAssociatedObject(b, &DyyinLuckyComponentMountKey) compare:objc_getAssociatedObject(a, &DyyinLuckyComponentMountKey)];
    }];
    for (id fragment in candidates) {
        if ([objc_getAssociatedObject(fragment, &DyyinLuckyComponentRetiredKey) boolValue] ||
            ![(objc_getAssociatedObject(fragment, &DyyinLuckyComponentAccountKey) ?: @"") isEqual:(DyyinCurrentAccountID() ?: @"")]) continue;
        UIView *view = DyyinLiveVisibleView(fragment);
        UIViewController *controller = DyyinLiveControllerForView(view);
        NSString *roomID = DyyinFragmentRoomID(fragment);
        if (!controller || !roomID.length) continue;
        NSString *controllerRoom = DyyinLiveHostRoomID(controller);
        if (controllerRoom.length && ![controllerRoom isEqual:roomID]) continue;
        self.anchorView = view; DyyinRecordHook(@"福袋运行 / 已关联可见房间", YES);
        [self.fragments setObject:fragment forKey:roomID];
        [self enterHost:controller roomID:roomID];
        self.fragment = fragment; [self lotteryChanged:fragment];
        break;
    }
    self.discovering = NO;
}
- (void)observeCommentService:(id)service {
    if (!service || !DyyinLiveCommentCanSend(service)) return;
    NSString *roomID = DyyinFragmentRoomID(service); id injector = DyyinLiveObject(service, @"injector");
    if (!roomID.length) roomID = DyyinFragmentRoomID(injector);
    if (!roomID.length) return;
    DyyinMarkLiveComponent(service); [self.commentServices setObject:service forKey:roomID];
    DyyinRecordHook(@"福袋运行 / 已观察评论服务", YES);
    if ([self.roomID isEqual:roomID]) self.commentService = service;
    NSString *injectorAccount = objc_getAssociatedObject(injector,&DyyinLuckyComponentAccountKey);
    if (DyyinLiveCommentCanSend(injector) && [roomID isEqual:DyyinFragmentRoomID(injector)] &&
        (!injectorAccount || [injectorAccount isEqual:(DyyinCurrentAccountID() ?: @"")]) &&
        ![objc_getAssociatedObject(injector,&DyyinLuckyComponentRetiredKey) boolValue])
        [self observeComponent:injector comment:YES service:NO];
}
- (void)observeCommentFromLoader:(id)loader {
    if (!loader || !self.roomID.length) return;
    NSString *room = DyyinFragmentRoomID(loader);
    if (room.length && ![room isEqual:self.roomID]) return;
    DyyinRecordHook(@"福袋运行 / 已读取本房组件加载器",YES);
    NSMutableArray *pending = [NSMutableArray new];
    for (NSString *key in @[@"components",@"componentMaps"]) {
        id value = DyyinRead(loader,key); if (value) [pending addObject:value];
    }
    NSUInteger visited = 0;
    while (pending.count && visited++ < 512) {
        id candidate = pending.lastObject; [pending removeLastObject];
        if ([candidate isKindOfClass:NSDictionary.class]) { [pending addObjectsFromArray:[candidate allValues]]; continue; }
        if ([candidate isKindOfClass:NSArray.class]) { [pending addObjectsFromArray:candidate]; continue; }
        if (!DyyinLiveCommentCanSend(candidate)) continue;
        NSString *ownRoom = DyyinFragmentRoomID(candidate);
        if (![ownRoom isEqual:self.roomID] && ![room isEqual:self.roomID]) continue;
        if (DyyinLiveBindCommentRoom(candidate,self.roomID)) [self observeComponent:candidate comment:YES service:NO];
    }
}
- (id)resolveCommentSender {
    if (!self.roomID.length || ![self contextValid]) return nil;
    NSMutableArray *candidates = [NSMutableArray new];
    if (self.comment) [candidates addObject:self.comment];
    id cached = [self.comments objectForKey:self.roomID]; if (cached && cached != self.comment) [candidates addObject:cached];
    for (id comment in self.seenComments.allObjects) if (![candidates containsObject:comment]) [candidates addObject:comment];
    NSMutableArray *services = [NSMutableArray new];
    if (self.commentService) [services addObject:self.commentService];
    id service = [self.commentServices objectForKey:self.roomID]; if (service && ![services containsObject:service]) [services addObject:service];
    NSMutableArray *attachers = [NSMutableArray new];
    for (id object in @[self.fragment ?: NSNull.null, DyyinLiveObject(self.fragment,@"room") ?: NSNull.null,
        DyyinLiveObject(self.fragment,@"roomService") ?: NSNull.null, DyyinLiveObject(self.fragment,@"store") ?: NSNull.null])
        if (object != NSNull.null) [attachers addObject:object];
    NSMutableArray *roomDIs = [NSMutableArray new];
    for (id attacher in attachers) {
        id di = DyyinLiveRoomDI(attacher); if (di && ![roomDIs containsObject:di]) [roomDIs addObject:di];
        id resolved = DyyinLiveCommentFromAttacher(attacher);
        if (resolved && ![services containsObject:resolved]) {
            NSString *sourceRoom = DyyinFragmentRoomID(attacher) ?: DyyinLiveRoomID(attacher);
            BOOL contextBound = DyyinLiveObject(attacher,@"attachingDIContext") != nil && [sourceRoom isEqual:self.roomID];
            if ([DyyinFragmentRoomID(resolved) isEqual:self.roomID] || DyyinLiveDIOwnsRoom(di,self.roomID) || contextBound) {
                if (DyyinLiveBindCommentRoom(resolved,self.roomID)) [services addObject:resolved];
            }
        }
    }
    UIViewController *controller = self.host;
    for (NSUInteger depth = 0; controller && depth < 6; depth++, controller = controller.parentViewController) {
        id di = DyyinLiveObject(controller, @"roomDI") ?: DyyinLiveObject(DyyinLiveObject(controller, @"roomConfig"), @"roomDI") ?:
            DyyinLiveObject(DyyinLiveObject(controller, @"containerContext"), @"roomDI");
        if (di && ![roomDIs containsObject:di]) [roomDIs addObject:di];
        [self observeCommentFromLoader:DyyinRead(DyyinRead(controller,@"componentLoader"),@"realLoader")];
        [self observeCommentFromLoader:DyyinRead(DyyinRead(controller,@"componentProcess"),@"componentLoader")];
    }
    for (id di in roomDIs) {
        id resolved = DyyinLiveDICommentService(di);
        if (resolved && ![services containsObject:resolved]) {
            if (DyyinLiveDIOwnsRoom(di,self.roomID)) DyyinLiveBindCommentRoom(resolved,self.roomID);
            [services addObject:resolved];
        }
    }
    DyyinRecordHook(@"福袋运行 / 已找到房间依赖容器",roomDIs.count > 0);
    for (id comment in self.seenComments.allObjects) if (![candidates containsObject:comment]) [candidates addObject:comment];
    for (id current in services) {
        NSString *boundAccount = objc_getAssociatedObject(current, &DyyinLuckyComponentAccountKey);
        if (boundAccount && ![boundAccount isEqual:(DyyinCurrentAccountID() ?: @"")]) continue;
        if ([objc_getAssociatedObject(current,&DyyinLuckyComponentRetiredKey) boolValue]) continue;
        NSString *room = DyyinFragmentRoomID(current);
        if (room.length && ![room isEqual:self.roomID]) continue;
        [self observeCommentService:current];
        id injector = DyyinLiveObject(current, @"injector");
        if ([DyyinFragmentRoomID(current) isEqual:self.roomID]) DyyinLiveBindCommentRoom(injector,self.roomID);
        if (injector && ![candidates containsObject:injector]) [candidates addObject:injector];
        if (![candidates containsObject:current]) [candidates addObject:current];
    }
    [candidates sortUsingComparator:^NSComparisonResult(id a,id b) {
        NSInteger (^rank)(id) = ^NSInteger(id value) {
            if (DyyinLiveCanCall(value,@"sendComment:commentContext:completion:","v","@@@")) return 0;
            if (DyyinLiveCanCall(value,@"sendComment:enterSource:requestSource:trackParams:completion:","v","@q@@@")) return 1;
            return 2;
        };
        NSInteger left = rank(a), right = rank(b); return left < right ? NSOrderedAscending : left > right ? NSOrderedDescending : NSOrderedSame;
    }];
    for (id candidate in candidates) {
        if (!DyyinLiveCommentCanSend(candidate) || ![self.roomID isEqual:DyyinFragmentRoomID(candidate)] ||
            [objc_getAssociatedObject(candidate, &DyyinLuckyComponentRetiredKey) boolValue]) continue;
        NSString *account = objc_getAssociatedObject(candidate, &DyyinLuckyComponentAccountKey);
        if (account && ![account isEqual:(DyyinCurrentAccountID() ?: @"")]) continue;
        if (!account) DyyinMarkLiveComponent(candidate);
        if (DyyinLiveCanCall(candidate, @"sendComment:commentContext:completion:", "v", "@@@")) self.comment = candidate;
        else if (DyyinLiveCanCall(candidate,@"sendComment:enterSource:requestSource:trackParams:completion:","v","@q@@@")) self.commentService = candidate;
        DyyinRecordHook(@"福袋运行 / 本房口令发送路径已就绪", YES);
        DyyinRecordHook(@"福袋运行 / 普通评论组件发送",DyyinLiveCanCall(candidate,@"sendComment:commentContext:completion:","v","@@@"));
        DyyinRecordHook(@"福袋运行 / 普通评论服务发送",DyyinLiveCanCall(candidate,@"sendComment:enterSource:requestSource:trackParams:completion:","v","@q@@@"));
        DyyinRecordHook(@"福袋运行 / 普通评论存储发送",DyyinLiveCanCall(candidate,@"sendCommentWithCommentContext:completion:","v","@@"));
        return candidate;
    }
    DyyinRecordHook(@"福袋运行 / 本房口令发送路径已就绪",NO);
    return nil;
}
- (BOOL)officialPanelVisible {
    id panel = DyyinRead(self.fragment, @"hybridLotteryPanel");
    UIView *panelView = DyyinLuckyPanelView(panel);
    return !self.quietToken.length && (panelView.window != nil || DyyinLuckyWebVisible(self.activeWebView) ||
        DyyinLiveCallBool(self.fragment, @"lotteryPannelViewShowing"));
}
- (BOOL)ownsVisiblePanel {
    for (UIViewController *owner = self.host; owner; owner = owner.parentViewController)
        if (DyyinLiveAssistantPanelMatches(owner.presentedViewController,self.host)) return YES;
    return [self officialPanelVisible];
}
- (BOOL)requestValid {
    id lotteryStore=DyyinRead(self.fragment,@"store");

    if (DyyinBool(@"superLucky.enabled") && DyyinLiveCanCall(lotteryStore,@"currentLotteryType","qQ","") &&
        ((long long (*)(id,SEL))objc_msgSend)(lotteryStore,NSSelectorFromString(@"currentLotteryType"))==2) return NO;
    if (!self.host || !self.fragment || !self.roomID.length || self.backgrounded ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    if ([objc_getAssociatedObject(self.fragment, &DyyinLuckyComponentMountKey) doubleValue] <= 0 ||
        ![(objc_getAssociatedObject(self.fragment, &DyyinLuckyComponentAccountKey) ?: @"__unbound__") isEqual:self.accountID] ||
        (DyyinLiveHostRoomID(self.host).length && ![self.roomID isEqual:DyyinLiveHostRoomID(self.host)]) ||
        ![self.roomID isEqual:DyyinFragmentRoomID(self.fragment)] ||
        ![(self.accountID ?: @"") isEqual:(DyyinCurrentAccountID() ?: @"")]) return NO;
    if (self.lotteryID.length) {
        id lottery = DyyinRead(DyyinRead(self.fragment, @"store"), @"currentLottery");
        NSString *lotteryRoom = DyyinLiveRoomID(lottery);
        if (![self.lotteryID isEqual:DyyinLotteryID(lottery)] || (lotteryRoom.length && ![self.roomID isEqual:lotteryRoom])) return NO;
    }
    return YES;
}
- (BOOL)contextValid {
    if (![self requestValid]) return NO;
    BOOL panel = [self ownsVisiblePanel];
    BOOL transition = self.presentationDeadline > CACurrentMediaTime();
    BOOL foreignModal = DyyinLiveAssistantPresentationBlocksAutomation(self.host);
    if (foreignModal && ![self officialPanelVisible]) return NO;
    if ((self.roomInactive || foreignModal) && !panel && !transition) return NO;
    BOOL hostVisible = self.host.isViewLoaded && self.host.view.window != nil;
    if (!DyyinLiveHostRoomID(self.host).length) hostVisible = hostVisible && DyyinLiveVisibleView(self.fragment) != nil;
    return hostVisible || panel || transition;
}
- (void)suspendHost:(UIViewController *)host {
    if (host != self.host) return;
    if (self.quietCreating && self.quietContainer.window && [self quietRequestValid]) return;
    if ([self ownsVisiblePanel] || self.presentationDeadline > CACurrentMediaTime()) return;
    self.roomInactive = YES; [self cancelPending];
    self.card.hidden = YES;
    if (self.phase == DyyinLuckyScheduled || self.phase == DyyinLuckyOpening || self.phase == DyyinLuckySubmitted) {
        self.phase = DyyinLuckyManual; self.status = @"等待回到直播间";
        self.detail = @"直播页面暂时不可见，待执行操作已取消。";
        [self recordProbe:@"直播页面不可见，操作已停止"];
    }
    [self.panel refresh];
}
- (void)enterHost:(UIViewController *)host {
    NSString *roomID = DyyinLiveHostRoomID(host);
    if (!roomID.length && DyyinLiveSameHierarchy(host, DyyinLiveControllerForView(self.anchorView))) roomID = DyyinFragmentRoomID(self.fragment);
    if (host && roomID.length) [self enterHost:host roomID:roomID];
    else [self discoverVisibleRoom];
}
- (void)enterHost:(UIViewController *)host roomID:(NSString *)roomID {
    if (!host || !roomID.length) return;
    NSString *account = DyyinCurrentAccountID() ?: @"";
    BOOL accountChanged = self.accountID != nil && ![account isEqual:self.accountID];
    BOOL changed = ![roomID isEqual:self.roomID] || accountChanged || (self.host != host && !DyyinLiveSameHierarchy(self.host, host));
    if (![roomID isEqual:self.roomID] || accountChanged) self.discoveryDismissedInRoom = NO;
    if (changed) {
        self.session++; self.enteredAt=CACurrentMediaTime(); [self.toastKeys removeAllObjects];
        if (accountChanged) { [self.fragments removeAllObjects]; [self.comments removeAllObjects]; [self.seenFragments removeAllObjects]; [self.seenComments removeAllObjects]; [self.commentServices removeAllObjects]; }
        [self cancelPending]; [self resetEligibility]; [self resetDetails]; [self.timer invalidate]; self.timer = nil;
        [self.card removeFromSuperview]; self.card = nil;
        if (self.panel.liveBound && (self.panel.presentingViewController || self.panel.navigationController.presentingViewController))
            [self.panel dismissViewControllerAnimated:NO completion:nil];
        self.roomID = roomID; self.accountID = account; self.lotteryID = nil;
        self.phase = DyyinLuckyIdle; self.paused = NO; self.deadline = 0; self.restriction = nil; self.phrase = nil;
        self.announcedKey = nil; self.status = @"等待福袋";
        self.detail = @"助手已就绪。发现福袋后，会显示倒计时和本场参与方式。";
    }
    self.roomInactive = NO;
    self.host = host; self.fragment = [self.fragments objectForKey:roomID]; self.comment = [self.comments objectForKey:roomID]; self.commentService = [self.commentServices objectForKey:roomID];
    self.backgrounded = UIApplication.sharedApplication.applicationState != UIApplicationStateActive;
    if (DyyinBool(@"lucky.enabled")) {
        [self ensureTimer]; [self lotteryChanged:self.fragment]; [self emit];
        if (changed) {
            self.card.accessibilityHint = @"助手已就绪，点按查看本场福袋，拖动可调整位置";
        }
    }
}
- (void)leaveHost:(UIViewController *)host {
    if (self.host != host) return;
    if (self.lotteryID.length) [self recordStage:@"left" message:@"已离开直播间，待执行操作已停止。"];
    self.session++; self.roomInactive = YES; self.discoveryDismissedInRoom = NO;
    [self cancelPending]; [self resetEligibility]; [self resetDetails]; [self.timer invalidate]; self.timer = nil;
    [self.card removeFromSuperview]; self.card = nil;
    if (self.panel.liveBound) [self.panel dismissViewControllerAnimated:NO completion:nil];
    self.host = nil; self.fragment = nil; self.comment = nil; self.commentService = nil; self.roomID = nil; self.lotteryID = nil;
    self.phase = DyyinLuckyIdle; self.deadline = 0; self.status = @"等待进入直播间";
    self.detail = @"已离开直播间，待执行的福袋操作已取消。"; self.anchorView = nil; [self emit];
}
- (void)bindFragment:(id)fragment comment:(BOOL)isComment {
    NSString *boundAccount = objc_getAssociatedObject(fragment, &DyyinLuckyComponentAccountKey);
    if (!boundAccount || ![boundAccount isEqual:(DyyinCurrentAccountID() ?: @"")] ||
        [objc_getAssociatedObject(fragment, &DyyinLuckyComponentMountKey) doubleValue] <= 0) return;
    NSString *roomID = DyyinFragmentRoomID(fragment); if (!roomID.length) return;
    if (self.host && ![self.accountID isEqual:boundAccount]) [self enterHost:self.host];
    NSMapTable *map = isComment ? self.comments : self.fragments;
    id existing = [map objectForKey:roomID];
    if (existing != fragment && [objc_getAssociatedObject(existing, &DyyinLuckyComponentMountKey) doubleValue] >
        [objc_getAssociatedObject(fragment, &DyyinLuckyComponentMountKey) doubleValue]) return;
    [map setObject:fragment forKey:roomID];
    if (map.count > 16) for (NSString *key in map.keyEnumerator.allObjects)
        if (![map objectForKey:key]) [map removeObjectForKey:key];
    if (![self.roomID isEqual:roomID]) return;
    if (isComment) self.comment = fragment;
    else { self.fragment = fragment; [self lotteryChanged:fragment]; }
}
- (void)unbindFragment:(id)fragment comment:(BOOL)isComment {
    objc_setAssociatedObject(fragment, &DyyinLuckyComponentRetiredKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(fragment, &DyyinLuckyComponentMountKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSMapTable *map = isComment ? self.comments : self.fragments;
    NSString *roomID = DyyinFragmentRoomID(fragment);
    if (roomID && [map objectForKey:roomID] == fragment) [map removeObjectForKey:roomID];
    if (isComment && self.comment == fragment) self.comment = nil;
    if (!isComment && self.fragment == fragment) {
        self.session++;
        if (self.panel.liveBound) [self.panel dismissViewControllerAnimated:NO completion:nil];
        [self cancelPending]; [self resetEligibility]; [self resetDetails]; self.fragment = nil; self.lotteryID = nil; self.deadline = 0;
        self.phase = DyyinLuckyIdle; self.status = @"等待福袋";
        self.detail = @"当前福袋组件已离开，待执行操作已取消。"; [self emit];
    }
}
- (NSTimeInterval)remainingForLottery:(id)lottery {
    id store = DyyinRead(self.fragment, @"store");
    NSDictionary *sample = objc_getAssociatedObject(store, &DyyinLuckyClockSampleKey);
    if ([sample[@"lottery"] isEqual:DyyinLotteryID(lottery)] && CACurrentMediaTime() - [sample[@"at"] doubleValue] < 3)
        return DyyinLuckyClockRemaining([sample[@"seconds"] doubleValue], [sample[@"at"] doubleValue], CACurrentMediaTime());
    double display = DyyinLiveFloatingSeconds(DyyinRead(self.fragment, @"lotteryFloatingView"));
    if (display >= 0) return display;
    double server = DyyinLiveServerSeconds(lottery);
    if (DyyinLiveCanCall(store, @"getCurrentLotteryRemainTime", "qQ", ""))
        return DyyinLuckyStoreDurationSeconds(((long long (*)(id, SEL))objc_msgSend)(store, NSSelectorFromString(@"getCurrentLotteryRemainTime")));
    double raw = [DyyinRead(lottery, @"remainTime") doubleValue];
    return raw > 0 ? DyyinLuckyDurationSeconds(raw, server) : server;
}
- (void)nativeClockUpdated:(id)store {
    if (store != DyyinRead(self.fragment, @"store") || !self.lotteryID.length) return;
    [self synchronizeCountdown]; [self emit];
}
- (void)synchronizeCountdown {
    id store = DyyinRead(self.fragment, @"store");
    NSDictionary *sample = objc_getAssociatedObject(store, &DyyinLuckyClockSampleKey);
    if (![sample[@"lottery"] isEqual:self.lotteryID] || CACurrentMediaTime() - [sample[@"at"] doubleValue] > 3) return;
    double remaining = DyyinLuckyClockRemaining([sample[@"seconds"] doubleValue], [sample[@"at"] doubleValue], CACurrentMediaTime());
    if (remaining >= 0) self.deadline = CACurrentMediaTime() + remaining;
}
- (void)resetDetails {
    self.detailGeneration++; self.detailPending = NO; self.conditionsPending = NO;
    self.detailLottery = nil; self.detailStore = nil; self.detailFragment = nil;
    self.detailSource = nil; self.detailSourceConditions = nil; self.detailKey = nil;
    self.detailAttempts = 0; self.detailRequestedAt = 0;
}
- (id)conditionLottery {
    id store = DyyinRead(self.fragment,@"store"), lottery = DyyinRead(store,@"currentLottery");
    NSArray *snapshot = DyyinLuckyConditionSnapshot(lottery);
    NSString *key = [self key];
    BOOL sameConditions = self.detailSourceConditions == snapshot || [self.detailSourceConditions isEqual:snapshot];
    if (self.detailSession != self.session || ![self.detailKey isEqual:key] || self.detailFragment != self.fragment ||
        self.detailStore != store || !sameConditions) {
        [self resetDetails]; self.detailKey = key; self.detailSession = self.session;
        self.detailFragment = self.fragment; self.detailStore = store; self.detailSource = lottery;
        self.detailSourceConditions = snapshot;
    }
    self.detailSource = lottery;
    return self.detailLottery ?: lottery;
}
- (void)refreshConditions {
    if (!DyyinBool(@"lucky.enabled") || self.paused || ![self contextValid] || !self.accountID.length ||
        DyyinLiveIdentityAutomaticActionsPaused()) return;
    [self readConditions:DyyinRead(DyyinRead(self.fragment,@"store"),@"currentLottery")];
    if (!self.conditionsPending || !DyyinLuckyShouldRefreshConditions((unsigned)self.detailAttempts,
        self.detailPending,self.detailRequestedAt,CACurrentMediaTime())) return;
    if (self.phase == DyyinLuckyEnded || (self.deadline > 0 && self.deadline <= CACurrentMediaTime())) return;
    id store = self.detailStore, api = DyyinRead(store,@"lotteryApi");
    NSString *selector = @"getLotteryInfoWithRoomID:queryFrom:retry:completion:";
    self.detailAttempts++; self.detailRequestedAt = CACurrentMediaTime();
    if (!DyyinLiveCanCall(api,selector,"v","@qq@")) return;
    self.detailPending = YES;
    NSUInteger serial = ++self.detailGeneration, session = self.session;
    NSString *key = self.detailKey, *room = self.roomID, *lotteryID = self.lotteryID, *owner = self.ownerID;
    __weak id fragment = self.fragment; __weak typeof(self) weakSelf = self;
    [self recordProbe:@"正在同步新福袋的完整参与条件"];
    void (^complete)(id,id) = ^(id data,id error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinLuckyCoordinatorV103 *c = weakSelf;
            if (!c || serial != c.detailGeneration || session != c.session || !c.detailPending ||
                ![key isEqual:[c key]] || fragment != c.fragment || store != DyyinRead(c.fragment,@"store") ||
                ![c requestValid] || !DyyinBool(@"lucky.enabled")) return;
            [c conditionLottery];
            if (serial != c.detailGeneration) return;
            c.detailPending = NO;
            id info = DyyinRead(data,@"lotteryInfo");
            NSString *responseID = DyyinLotteryID(info), *responseRoom = DyyinLiveRoomID(info), *anchor = DyyinLiveID(DyyinRead(info,@"anchorId"));
            id sourceStatus = DyyinRead(c.detailSource,@"status"), responseStatus = DyyinRead(info,@"status");
            BOOL matched = [responseID isEqual:lotteryID] && (!responseRoom.length || [responseRoom isEqual:room]) &&
                (!anchor.length || !owner.length || [anchor isEqual:owner]) &&
                (![sourceStatus isKindOfClass:NSNumber.class] || ![responseStatus isKindOfClass:NSNumber.class] || [sourceStatus isEqual:responseStatus]);
            if (!error && [DyyinRead(data,@"hasLotteryInfo") boolValue] && matched && !DyyinLuckyConditionsIncomplete(info) &&
                DyyinLuckyDetailsCoverSummary(info,c.detailSourceConditions)) {
                c.detailLottery = info;
                [c recordProbe:@"本场完整参与条件已同步"];
            } else [c recordProbe:@"本场参与条件尚未同步，等待有限重试"];
            [c readConditions:DyyinRead(store,@"currentLottery")];
            [c emit]; [c considerAutoJoin];
        });
    };
    @try { ((void (*)(id,SEL,id,unsigned long long,long long,id))objc_msgSend)(api,NSSelectorFromString(selector),room,1,0,complete); }
    @catch (__unused NSException *exception) { self.detailPending = NO; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DyyinLuckyCoordinatorV103 *c = weakSelf;
        if (!c || serial != c.detailGeneration || !c.detailPending) return;
        c.detailPending = NO; c.detailGeneration++;
        [c readConditions:DyyinRead(DyyinRead(c.fragment,@"store"),@"currentLottery")]; [c emit];
    });
}
- (void)readConditions:(id)lottery {
    lottery = [self conditionLottery];
    id messageSource = DyyinLiveObject(self.detailStore,@"isModelFromMessage");
    self.conditionsPending = !self.detailLottery && (([messageSource respondsToSelector:@selector(boolValue)] && [messageSource boolValue]) ||
        DyyinLuckyConditionsIncomplete(lottery));
    self.phrase = nil; self.restriction = nil; self.needsManualConditions = NO; self.requiresFans = NO;
    self.requiresFollow=NO; self.needsFollow=NO; self.needsFanJoin=NO; self.fanPriceInConditions=NO;
    id prize = DyyinRead(lottery, @"prizeInfo");
    self.prizeTitle = DyyinLiveString(DyyinRead(prize, @"name"));
    if (!self.prizeTitle.length) self.prizeTitle = DyyinLiveString(DyyinRead(prize, @"prizeDescription"));
    if (!self.prizeTitle.length) self.prizeTitle = @"本场福袋";
    id room = DyyinRead(self.fragment, @"room") ?: DyyinRead(DyyinRead(self.fragment, @"store"), @"roomModel");
    id owner = DyyinRead(room, @"owner") ?: DyyinRead(DyyinRead(room, @"roomModel"), @"owner");
    self.roomTitle = DyyinLiveString(DyyinRead(owner, @"nickname"));
    if (!self.roomTitle.length) self.roomTitle = DyyinLiveString(DyyinRead(room, @"title"));
    if (!self.roomTitle.length) self.roomTitle = @"当前主播";
    self.ownerID = DyyinLiveID(DyyinRead(owner,@"userID")) ?: DyyinLiveID(DyyinRead(lottery,@"anchorId")) ?: @"";
    NSString *eligibilityKey = [NSString stringWithFormat:@"%@/%@", [self key] ?: @"", self.ownerID];
    if (![self.eligibilityKey isEqual:eligibilityKey] || self.eligibilitySession != self.session) {
        [self resetEligibility]; self.eligibilityKey = eligibilityKey; self.eligibilitySession = self.session;
    }
    BOOL fresh = DyyinLuckyEligibilityFresh(YES,self.eligibilityCheckedAt,CACurrentMediaTime());
    self.ownerAvatarURL = DyyinAvatarURL(DyyinRead(owner,@"avatarMedium"));
    if (!self.ownerAvatarURL.length) self.ownerAvatarURL = DyyinAvatarURL(DyyinRead(owner,@"avatarThumb"));
    long long luckyCount = [DyyinRead(lottery,@"luckyCount") longLongValue];
    long long prizeCount = [DyyinRead(lottery,@"prizeCount") longLongValue];
    NSMutableArray *quantity = [NSMutableArray new];
    if (luckyCount > 0) [quantity addObject:[NSString stringWithFormat:@"%lld 个福袋",luckyCount]];
    NSString *unit = [self.prizeTitle containsString:@"钻石"] ? @"钻石" : [self.prizeTitle containsString:@"抖币"] ? @"抖币" : nil;
    if (prizeCount > 0) [quantity addObject:unit ? [NSString stringWithFormat:@"共 %lld %@",prizeCount,unit] : [NSString stringWithFormat:@"共 %lld 份奖励",prizeCount]];
    self.prizeQuantity = [quantity componentsJoinedByString:@" · "];
    id conditions = DyyinRead(lottery, @"conditionsArray");
    NSMutableArray *lines = [NSMutableArray new];
    NSMutableDictionary *highlights = [NSMutableDictionary new];
    BOOL extraConditions = NO, fansUnmet = NO, unknownLevel = NO;
    BOOL followUnmet=NO, commentRequired=NO, joinNotAllowed=NO;
    BOOL companion=[conditions isKindOfClass:NSArray.class] && DyyinLuckyFanCompanion(conditions);
    BOOL commandDone=fresh && !self.eligibilityBlocked && [DyyinRead(self.userCondition,@"hasCommand") isEqual:@YES];
    if (![conditions isKindOfClass:NSArray.class]) {
        [lines addObject:@"参与条件尚未同步"]; extraConditions = YES;
    } else for (id condition in conditions) {
        id rawType=DyyinRead(condition,@"type");
        if (![rawType isKindOfClass:NSNumber.class]) { extraConditions=YES; continue; }
        NSInteger type=[rawType integerValue];
        if ([rawType isEqual:@6] && (companion || DyyinLuckyCommandCompanion(conditions))) continue;
        BOOL fan8=type==8 && DyyinLuckyFanRule8(condition);
        if (type==6 || (type==8 && !fan8)) extraConditions=YES;
        NSString *content = DyyinLiveString(DyyinRead(condition, @"content"));
        NSString *description = DyyinLiveString(DyyinRead(condition, @"description_p"));
        NSString *remarks = DyyinLiveString(DyyinRead(condition, @"remarks"));
        id price=DyyinRead(condition,@"needDiamondCount"), count=DyyinRead(condition,@"giftCount");
        id gift=DyyinRead(condition,@"giftId"), minimum=DyyinRead(condition,@"minFansLevel");
        for (id value in @[price ?: @0,count ?: @0,gift ?: @0,minimum ?: @0])
            if (![value isKindOfClass:NSNumber.class] || [value doubleValue]<0) extraConditions=YES;
        BOOL paid=(price && ![price isEqual:@0]) || (count && ![count isEqual:@0]) || (gift && ![gift isEqual:@0]);
        BOOL singleGift=(!count || [count isEqual:@0] || [count isEqual:@1]) &&
            (!gift || [gift isEqual:@0] || [gift isEqual:@99]);
        BOOL oneDiamond=[price isEqual:@1] && singleGift;
        BOOL unpriced=(!price || [price isEqual:@0]) && singleGift;
        long long level=[minimum isKindOfClass:NSNumber.class] ? MAX(0,[minimum longLongValue]) : 0;
        if (self.detailLottery) for (NSDictionary *summary in self.detailSourceConditions) {
            if (![summary[@"type"] isEqual:rawType]) continue;
            if (type==1 || type==2 || type==8) {
                NSString *earlier=[NSString stringWithFormat:@"%@ %@ %@",DyyinLiveString(summary[@"description_p"]),
                                    DyyinLiveString(summary[@"remarks"]),DyyinLiveString(summary[@"content"])];
                if (DyyinLuckyContains(earlier,@[@"送礼",@"送出",@"赠送",@"分享",@"购买",@"订阅",@"续灯",@"升级"]) ||
                    ((type==1 || type==8) && [earlier containsString:@"关注"]) || (type==2 && [earlier containsString:@"粉丝团"])) extraConditions=YES;
                level=MAX(level,DyyinLuckyCaptionLevel(earlier));
                if (DyyinLuckyConflictingPrice(earlier)) extraConditions=YES;
            }
            if (type==1 && [summary[@"giftId"] isKindOfClass:NSNumber.class] && [summary[@"giftId"] longLongValue]>0 &&
                ![summary[@"giftId"] isEqual:gift]) oneDiamond=unpriced=NO;
            for (NSString *key in @[@"giftCount",@"needDiamondCount",@"minFansLevel"]) {
                id value=summary[key];
                if ([value isKindOfClass:NSNumber.class] && [value doubleValue]>0 && ![value isEqual:@1]) oneDiamond=unpriced=NO;
            }
            for (NSString *key in @[@"giftId",@"giftCount",@"needDiamondCount"])
                if ([summary[key] isKindOfClass:NSNumber.class] && [summary[key] longLongValue] > 0) paid = YES;
        }
        NSString *caption = DyyinLuckyConditionCaption(description.length ? description : remarks.length ? remarks : content);
        if (DyyinLuckyConditionIsInstruction(caption.UTF8String)) for (NSString *candidate in @[remarks,content]) {
            NSString *clean = DyyinLuckyConditionCaption(candidate);
            if (clean.length && !DyyinLuckyConditionIsInstruction(clean.UTF8String)) { caption = clean; break; }
        }
        NSString *metadata = [NSString stringWithFormat:@"%@ %@ %@",description,remarks,type == 3 ? @"" : content];
        BOOL fans = level > 0 || (type != 3 && DyyinLuckyContains(metadata,@[@"粉丝团",@"灯牌",@"粉丝牌",@"粉丝等级"]));
        if (fans) level=MAX(level,DyyinLuckyCaptionLevel(metadata));
        NSString *task=DyyinLuckyButtonText(caption);
        BOOL follow=type==2 && !paid && !fans && [@[@"关注主播",@"需关注主播",@"关注",@"关注主播后参与",@"关注主播并评论",@"关注主播和评论"] containsObject:task];
        BOOL explicitJoin=(type==1 && (DyyinLuckyNewMemberTask(description) || DyyinLuckyNewMemberTask(remarks) ||
                                       DyyinLuckyNewMemberTask(content)));
        BOOL lightTask=type==1 && [@[@"点亮粉丝团",@"粉丝团点亮",@"点亮粉丝灯牌",@"点亮粉丝团灯牌",@"点亮粉丝灯牌后参与"] containsObject:task];
        if ((follow || explicitJoin) && [metadata containsString:@"评论"]) commentRequired=YES;
        BOOL extraAction = type != 3 && DyyinLuckyContains(metadata,@[@"关注",@"送礼",@"赠送",@"送出",@"支付",@"购买",@"订阅",@"分享直播",@"心愿",@"激活任务"]);
        DyyinLuckyConditionKind kind = DyyinLuckyClassifyCondition((int)type,content.length > 0 && content.length <= 500,
            caption.length > 0,paid,fans,extraAction,DyyinLuckyConditionIsInstruction(caption.UTF8String));
        if (kind == DyyinLuckyConditionIgnore) continue;
        NSString *line = caption; NSInteger highlight = 0;
        if (follow) {
            self.requiresFollow=YES;
            id followed=DyyinRead(self.userCondition,@"hasFollow");
            BOOL known=fresh && [followed isKindOfClass:NSNumber.class] && !self.eligibilityBlocked;
            BOOL satisfied=known && [followed boolValue];
            self.needsFollow=known && !satisfied && DyyinBool(@"lucky.allowFollow");
            followUnmet |= !satisfied && !self.needsFollow;
            extraConditions |= DyyinLuckyContains(metadata,@[@"送礼",@"赠送",@"消费",@"开通",@"钻",@"分享",@"订阅",@"购买",@"付费",@"任务"]);
            line=satisfied ? @"关注主播 · 已满足" : self.needsFollow ? @"参与时关注主播" : known ? @"需要关注主播 · 未授权" : @"关注状态 · 待核对";
            highlight=satisfied ? 2 : 1;
        } else if (kind == DyyinLuckyConditionFans) {
            self.requiresFans = YES;
            BOOL known = self.fanEligibilityKnown && fresh && !self.eligibilityBlocked;
            BOOL eligible = DyyinLuckyFanEligible(known,[DyyinRead(self.userCondition,@"isFansclubMember") boolValue],
                [DyyinRead(self.userCondition,@"fansclubStatusActive") boolValue],[DyyinRead(self.userCondition,@"fansLevel") longLongValue],level);
            if (!level && DyyinLuckyContains(metadata,@[@"等级",@"级别"])) { eligible = NO; unknownLevel = YES; }
            if (!caption.length || DyyinLuckyConditionIsInstruction(caption.UTF8String))
                line = level > 0 ? [NSString stringWithFormat:@"有效粉丝灯牌达到 %lld 级",level] : @"已点亮本主播粉丝灯牌";
            line = [line stringByAppendingString:eligible ? @" · 已满足" : known ? @" · 未满足" : @" · 待核对"];
            BOOL newMember=known && ![DyyinRead(self.userCondition,@"isFansclubMember") boolValue] &&
                ![DyyinRead(self.userCondition,@"fansclubStatusActive") boolValue];
            BOOL wrongCost=DyyinLuckyConflictingPrice(metadata);

            BOOL joinCandidate=explicitJoin && level<=1 && !DyyinLuckyCaptionLevel(metadata) &&
                !DyyinLuckyContains(metadata,@[@"等级",@"级别",@"灯牌",@"点亮"]) && (oneDiamond || unpriced);

            BOOL supported=joinCandidate || ((lightTask || fan8) && !level && oneDiamond);
            BOOL canCheck=newMember && !eligible && !unknownLevel && supported && !wrongCost &&
                !DyyinLuckyContains(metadata,@[@"升级",@"续灯",@"续费",@"充值",@"抖币",@"开通",@"分享",@"付费",@"免费"]);
            BOOL purchase=canCheck && DyyinBool(@"lucky.allowFanJoin");
            joinNotAllowed |= canCheck && !purchase;
            if (purchase) {
                if (self.needsFanJoin) extraConditions=YES;
                self.needsFanJoin=YES;
                self.fanPriceInConditions=fan8 && companion && !self.conditionsPending;
                line=self.fanPriceInConditions ? @"加入主播粉丝团 · 本场标价 1 钻" : @"加入主播粉丝团 · 仅在官方页面确认 1 钻后执行";
            }
            highlight = purchase ? 3 : eligible ? 2 : 1; fansUnmet |= !eligible && !purchase;
            NSString *other=[DyyinLuckyButtonText(metadata) stringByReplacingOccurrencesOfString:@"需支付1钻" withString:@""];
            BOOL independent = DyyinLuckyContains(other,@[@"关注",@"送礼",@"送出",@"赠送",@"购买",@"支付",@"消费",@"订阅",@"分享",@"心愿",@"激活任务"]);
            extraConditions |= independent || (type!=1 && !fan8 && !level) || (paid && !oneDiamond && !joinCandidate && !level) || wrongCost;
        } else if (kind == DyyinLuckyConditionPhrase) {
            if (self.phrase.length && ![self.phrase isEqual:content]) extraConditions = YES;
            self.phrase = content; line = [NSString stringWithFormat:@"评论：%@",content];
        } else {
            if (!line.length) line = paid ? @"包含礼物或付费条件" : @"当前条件暂不支持自动处理";
            extraConditions = YES;
        }
        if (line.length && ![lines containsObject:line]) [lines addObject:line];
        if (highlight && line.length) highlights[line] = @(highlight);
    }
    if (commentRequired && !self.phrase.length) extraConditions=YES;
    if (commandDone && self.phrase.length) self.phrase=nil;
    if (extraConditions) self.needsFanJoin=self.fanPriceInConditions=NO;
    self.needsManualConditions = self.conditionsPending || extraConditions || fansUnmet || followUnmet ||
        ((self.requiresFans || self.requiresFollow) && self.eligibilityBlocked);
    self.eligibilityNotice = DyyinLuckyFanNotice(self.requiresFans, self.eligibilityPending || self.conditionsPending || joinNotAllowed, fresh,
        self.fanEligibilityKnown, self.eligibilityBlocked, fansUnmet, unknownLevel);
    if (self.conditionsPending) {
        self.restriction = self.detailAttempts < 3 || self.detailPending ? @"正在同步本场福袋的完整条件，确认后会继续处理。" : @"本场参与条件暂未同步，可打开官方福袋查看。";
        [lines removeAllObjects]; [lines addObject:self.restriction];
    } else if (extraConditions) self.restriction = @"本场有未核实或未支持的参与条件，已跳过。";
    else if (self.eligibilityBlocked && (self.requiresFans || self.requiresFollow)) self.restriction = @"平台暂未允许当前账号参与，助手会跳过本场。";
    else if (followUnmet) self.restriction=self.eligibilityPending ? @"正在核对关注状态" : @"未核实已关注或未允许关注主播，已跳过。";
    else if (joinNotAllowed) self.restriction=@"本场需要加入主播粉丝团，未开启 1 钻入团，已跳过。";
    else if (fansUnmet) self.restriction = self.eligibilityPending ? @"正在核对本主播的灯牌与等级，确认达标后继续。" :
        self.fanEligibilityKnown && fresh ? @"本主播的灯牌或等级尚未满足，助手不会代为点亮或升级。" : @"尚未确认本主播的灯牌资格，确认前不发送评论或报名。";
    self.conditionLines = lines; self.conditionHighlights = highlights;
}
- (void)resetEligibility {
    self.eligibilityGeneration++; self.eligibilityPending = NO; self.fanEligibilityKnown = NO;
    self.eligibilityCheckedAt = 0; self.userCondition = nil; self.eligibilityKey = nil; self.eligibilityBlocked = NO;
    self.eligibilityNotice = DyyinLuckyEligibilityNoticeNone;
}
- (void)refreshFanEligibility {
    if ((!self.requiresFans && !self.requiresFollow) || self.eligibilityPending || !DyyinBool(@"lucky.enabled") || self.paused || ![self contextValid] || !self.accountID.length) return;
    if (DyyinLuckyEligibilityFresh(YES,self.eligibilityCheckedAt,CACurrentMediaTime())) return;
    self.eligibilityCheckedAt = CACurrentMediaTime(); self.fanEligibilityKnown = NO; self.userCondition = nil;
    id api = DyyinLiveObject(DyyinLiveObject(self.fragment,@"store"),@"lotteryApi");
    NSString *selector = @"checkLotteryUserRightWithLotteryID:roomID:retry:completion:";
    if (!DyyinLiveCanCall(api,selector,"v","@@q@")) return;
    self.eligibilityPending = YES;
    NSString *key = self.eligibilityKey, *room = self.roomID, *lotteryID = self.lotteryID, *owner = self.ownerID;
    NSUInteger serial = ++self.eligibilityGeneration, session = self.session;
    __weak id fragment = self.fragment; __weak typeof(self) weakSelf = self;
    void (^complete)(id,id) = ^(id data,id error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinLuckyCoordinatorV103 *c = weakSelf;
            if (!c || serial != c.eligibilityGeneration || session != c.session || !c.eligibilityPending ||
                ![key isEqual:c.eligibilityKey] || fragment != c.fragment || ![c requestValid] || !DyyinBool(@"lucky.enabled")) return;
            c.eligibilityPending = NO; c.eligibilityCheckedAt = CACurrentMediaTime();
            id info = DyyinRead(data,@"lotteryInfo"), condition = DyyinRead(data,@"userCondition");
            NSString *responseID = DyyinLotteryID(info), *responseRoom = DyyinLiveRoomID(info), *anchor = DyyinLiveID(DyyinRead(info,@"anchorId"));
            BOOL matched = (!responseID.length || [responseID isEqual:lotteryID]) &&
                (!responseRoom.length || [responseRoom isEqual:room]) && (!anchor.length || !owner.length || [anchor isEqual:owner]);
            id member = DyyinRead(condition,@"isFansclubMember"), active = DyyinRead(condition,@"fansclubStatusActive"), level = DyyinRead(condition,@"fansLevel");
            c.eligibilityBlocked = !error && matched && [DyyinRead(data,@"hitBlackList") boolValue];
            c.fanEligibilityKnown = !error && matched && [DyyinRead(data,@"hasUserCondition") boolValue] &&
                [member isKindOfClass:NSNumber.class] && [active isKindOfClass:NSNumber.class] && [level isKindOfClass:NSNumber.class];
            id followed=DyyinRead(condition,@"hasFollow");
            BOOL followKnown=!error && matched && [DyyinRead(data,@"hasUserCondition") boolValue] && [followed isKindOfClass:NSNumber.class];
            id command=DyyinRead(condition,@"hasCommand");
            BOOL commandDone=!error && matched && [responseID isEqual:lotteryID] && [DyyinRead(data,@"hasUserCondition") boolValue] &&
                [command isKindOfClass:NSNumber.class] && [command isEqual:@YES];
            c.userCondition = @{@"hasCommand":@(commandDone),@"isFansclubMember":c.fanEligibilityKnown ? member : @NO,
                                @"fansclubStatusActive":c.fanEligibilityKnown ? active : @NO,
                                @"fansLevel":c.fanEligibilityKnown ? level : @0,
                                @"hasFollow":followKnown ? followed : NSNull.null};
            [c readConditions:DyyinRead(DyyinRead(c.fragment,@"store"),@"currentLottery")];
            [c emit]; [c considerAutoJoin];
        });
    };
    @try { ((void (*)(id,SEL,id,id,long long,id))objc_msgSend)(api,NSSelectorFromString(selector),lotteryID,room,0,complete); }
    @catch (__unused NSException *exception) { self.eligibilityPending = NO; }
    [self readConditions:DyyinRead(DyyinRead(self.fragment,@"store"),@"currentLottery")];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DyyinLuckyCoordinatorV103 *c = weakSelf;
        if (!c || serial != c.eligibilityGeneration || !c.eligibilityPending) return;
        c.eligibilityPending = NO; c.eligibilityGeneration++; c.eligibilityCheckedAt = CACurrentMediaTime();
        [c readConditions:DyyinRead(DyyinRead(c.fragment,@"store"),@"currentLottery")]; [c emit]; [c considerAutoJoin];
    });
}
- (BOOL)eligibilityAllowsJoin {
    [self readConditions:DyyinRead(DyyinRead(self.fragment,@"store"),@"currentLottery")];
    if (!self.accountID.length) {
        self.needsManualConditions = YES; self.restriction = @"登录抖音后再参与本场福袋。"; return NO;
    }
    [self refreshConditions]; [self refreshFanEligibility];
    return !self.needsManualConditions && !self.eligibilityPending;
}
- (void)lotteryChanged:(id)fragment {
    if (!DyyinBool(@"lucky.enabled")) return;
    if (!fragment || ![self.roomID isEqual:DyyinFragmentRoomID(fragment)] ||
        ![(objc_getAssociatedObject(fragment, &DyyinLuckyComponentAccountKey) ?: @"__unbound__") isEqual:self.accountID]) return;
    self.fragment = fragment;
    id lottery = DyyinRead(DyyinRead(fragment, @"store"), @"currentLottery");
    NSString *identifier = DyyinLotteryID(lottery);
    NSString *lotteryRoom = DyyinLiveRoomID(lottery);
    if (!identifier.length || (lotteryRoom.length && ![self.roomID isEqual:lotteryRoom])) return;
    if ([self.lotteryID isEqual:identifier]) { [self readConditions:lottery]; [self participationChanged:fragment]; [self emit]; [self considerAutoJoin]; [self showDiscoveryPrompt]; return; }
    [self cancelPending]; [self resetEligibility]; [self resetDetails]; self.lotteryID = identifier;
    self.officialContinuation=NO; self.commentReceiptPending=NO; self.joinActionSent=NO;
    self.attemptedKey=nil; self.attemptedSession=0;
    self.phase = DyyinLuckyAvailable;
    NSTimeInterval remain = [self remainingForLottery:lottery]; self.deadline = remain > 0 ? CACurrentMediaTime() + remain : 0;
    [self readConditions:lottery];
    self.status = self.paused ? @"本场已暂停" : @"发现福袋";
    self.detail = @"一键参与会提交本场口令并完成报名，结果以抖音确认为准。";
    [self participationChanged:fragment];
    if ([self attempted] && self.phase != DyyinLuckyJoined) {
        self.phase = DyyinLuckyManual; self.status = @"本场已处理";
        self.detail = @"这场福袋已处理过。可打开官方页面核对进度，助手不会重复提交。";
    }
    [self emit];
    if (!DyyinBool(@"lucky.enabled") || self.paused || ![self contextValid] || self.phase == DyyinLuckyJoined) return;
    [self announce:@"found" message:[NSString stringWithFormat:@"发现福袋 · %@", self.prizeTitle]];
    [self considerAutoJoin]; [self showDiscoveryPrompt];
}
- (BOOL)automaticWindowOpen {
    double now=CACurrentMediaTime();
    return DyyinTaskWait(DyyinTimingFor(@"lucky"),self.deadline>now ? self.deadline-now : -1,
                         self.enteredAt>0 ? now-self.enteredAt : -1)==0;
}
- (void)considerAutoJoin {
    if (DyyinLiveIdentityAutomaticActionsPaused()) {
        [self cancelPending];
        return;
    }
    if (!DyyinBool(@"lucky.enabled")) return;
    [self refreshConditions]; [self refreshFanEligibility];
    if ([DyyinString(@"lucky.mode") isEqual:@"auto"] && self.phase == DyyinLuckyAvailable &&
        ![self attempted] && ![self officialPanelVisible] && !DyyinLiveAssistantPresentationBlocksAutomation(self.host)) {
        if (![self automaticWindowOpen]) {
            self.status=@"等待参与时机";
            self.detail=@"达到设置的时间后，助手将核对资格并参与本场福袋。";
            return;
        }
        [self scheduleJoin];
    }
}
- (void)showDiscoveryPrompt {
    if (!DyyinBool(@"lucky.enabled")) return;
    NSString *key = [self key];
    if (!DyyinBool(@"lucky.prompt") || self.discoveryDismissedInRoom || [DyyinString(@"lucky.mode") isEqual:@"auto"] || self.paused ||
        self.phase != DyyinLuckyAvailable || ![self contextValid] || !key.length ||
        [self.announcedKey isEqual:key] || [self.history[key][@"muted"] boolValue] || [self attempted]) return;
    if ([self ownsVisiblePanel] || self.host.presentedViewController) return;
    self.announcedKey = key;
    [self announce:@"awaiting-confirmation" message:@"福袋已准备好 · 请确认本场参与条件"];
    if (DyyinBool(@"lucky.haptics")) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [self presentFrom:self.host prompt:YES];
}
- (void)lotteryEnded:(id)fragment {
    if (fragment != self.fragment) return;
    NSString *current=DyyinLotteryID(DyyinRead(DyyinRead(fragment,@"store"),@"currentLottery"));
    if (current.length && ![current isEqual:self.lotteryID]) return;
    [self cancelPending]; self.phase = DyyinLuckyEnded; self.status = @"本场已结束";
    self.detail = @"开奖已结束，结果请查看官方福袋页面。下一场开始后会继续留意。"; self.deadline = 0;
    [self announce:@"ended" message:@"本场福袋已结束 · 请查看官方开奖结果"]; [self emit];
}
- (void)participationChanged:(id)fragment {
    if (!DyyinBool(@"lucky.enabled") || fragment != self.fragment || !self.lotteryID.length || self.phase == DyyinLuckyEnded) return;
    NSString *current=DyyinLotteryID(DyyinRead(DyyinRead(fragment,@"store"),@"currentLottery"));
    if (![current isEqual:self.lotteryID]) return;
    if (DyyinLiveCallBool(fragment, @"userHasParticipatedCurrentVote")) {
        BOOL wasJoined = self.phase == DyyinLuckyJoined;
        id owned = self.openedPanelByAssistant && !self.quietToken.length ? self.openedPanel : nil;
        [self cancelPending]; self.phase = DyyinLuckyJoined; self.status = @"已参与福袋";
        BOOL paidFanJoin=[self.history[[self key] ?: @""][@"fan"] boolValue];
        self.detail = paidFanJoin ? @"抖音已确认本场参与状态。入团操作标价 1 钻；实际扣费以官方记录为准。" : @"抖音已确认本场参与状态。安心等待开奖，结果会在官方页面显示。";
        if (!wasJoined) {
            [self remember:@"joined" phrase:NO];
            [self announce:@"joined" message:@"报名已确认 · 等待平台开奖"];
            [self recordProbe:@"平台已确认参与状态"];
            if (DyyinBool(@"lucky.enabled") && DyyinBool(@"lucky.haptics")) [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeSuccess];
        }
        [self emit];
        if (owned && !wasJoined) {
            self.openedPanel = owned; self.openedPanelByAssistant = YES;
            [self closeOwnedOfficialPanel];
        }
    }
}
- (void)closeOwnedOfficialPanel {
    if (self.quietToken.length) { [self cancelPending]; return; }
    id panel = self.openedPanel;
    BOOL own = self.openedPanelByAssistant && panel && panel == DyyinRead(self.fragment, @"hybridLotteryPanel");
    self.openedPanel = nil; self.openedPanelByAssistant = NO;
    if (own && DyyinLiveCanCall(panel, @"dismissWithAnimated:completion:", "v", "B@")) {
        @try { ((void (*)(id, SEL, BOOL, id))objc_msgSend)(panel, NSSelectorFromString(@"dismissWithAnimated:completion:"), !UIAccessibilityIsReduceMotionEnabled(), nil); }
        @catch (__unused NSException *exception) {}
    }
}
- (BOOL)quietRequestValid {
    return self.quietToken.length && [self.quietToken isEqual:self.activeWebToken] &&
        DyyinBool(@"lucky.enabled") && [DyyinString(@"lucky.mode") isEqual:@"auto"] && !self.paused &&
        !DyyinLiveIdentityAutomaticActionsPaused() &&
        [self requestValid] && (self.phase == DyyinLuckyOpening || self.phase == DyyinLuckySubmitted);
}
- (BOOL)attachQuietController:(UIViewController *)controller router:(id)router schema:(id)schema context:(id)context completion:(id)completion {
    if (![self quietRequestValid] || !self.quietCreating || self.quietController ||
        ![controller isKindOfClass:UIViewController.class]) return NO;
    NSString *selector = @"_addChildViewController:fromVC:targetView:animated:context:completion:";
    if (!DyyinLiveCanCall(router, selector, "v", "@@@B@@") ||
        !DyyinLiveCanCall(router, @"getQueryItemsWithSchema:", "@", "@")) return NO;
    UIViewController *host = self.host;
    if (controller == host || controller.parentViewController || controller.presentingViewController ||
        !host.view.window || CGRectIsEmpty(host.view.bounds)) return NO;
    NSString *token = self.quietToken; NSUInteger generation = self.generation;
    DyyinLuckyQuietHostControllerV103 *parent = [DyyinLuckyQuietHostControllerV103 new];
    UIView *container = parent.view; container.frame = host.view.bounds;
    container.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.quietPanel = controller; self.quietController = controller; self.quietParent = parent;
    self.quietFragment = self.fragment; self.quietContainer = container;
    [host addChildViewController:parent];
    [parent beginAppearanceTransition:YES animated:NO];
    [host.view insertSubview:container atIndex:0];
    [parent didMoveToParentViewController:host]; [parent endAppearanceTransition];
    id parameters = ((id (*)(id,SEL,id))objc_msgSend)(router,NSSelectorFromString(@"getQueryItemsWithSchema:"),schema);
    if (parameters) DyyinWrite(router,@"routerParams",parameters);
    ((void (*)(id,SEL,id,id,id,BOOL,id,id))objc_msgSend)(router,NSSelectorFromString(selector),controller,parent,container,NO,context,completion);
    if (generation != self.generation || ![token isEqual:self.quietToken]) return NO;
    controller.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [container setNeedsLayout]; [container layoutIfNeeded];
    if (controller.parentViewController != parent || controller.view.window != host.view.window) return NO;
    [self recordProbe:@"本场报名容器已挂载，已保留官方页面展示生命周期"];
    [self queuePoll:self.generation]; return YES;
}
- (void)captureQuietPanel:(id)panel {
    if (![self quietRequestValid] || !self.quietController || !panel) return;
    id controller = panel == self.quietController ? panel : DyyinLiveObject(panel,@"viewControllerOfContainer");
    if (!controller) controller = DyyinLiveObject(panel,@"bdxBase");
    if (controller == self.quietController) self.quietPanel = panel;
}
- (void)removeQuietPanel {
    UIViewController *controller = self.quietController;
    UIViewController *parent = self.quietParent;
    UIView *container = self.quietContainer; id fragment = self.quietFragment, panel = self.quietPanel;
    BOOL ownsRequest = self.quietToken.length && [self.quietToken isEqual:objc_getAssociatedObject(fragment,&DyyinLuckyQuietRequestKey)];
    id currentPanel=DyyinRead(fragment,@"hybridLotteryPanel");
    UIView *currentView=DyyinLuckyPanelView(currentPanel);
    BOOL ownsPanel=currentPanel==panel || currentPanel==controller ||
        (container && currentView && [currentView isDescendantOfView:container]);
    self.quietPanel = nil;
    self.quietController = nil; self.quietParent = nil; self.quietContainer = nil; self.quietFragment = nil;
    self.quietCreating = NO; self.quietToken = nil;
    if (ownsRequest && (!currentPanel || ownsPanel)) {
        DyyinWrite(fragment,@"hybridLotteryPanel",nil); DyyinWrite(fragment,@"lotteryPannelViewShowing",@NO);
        DyyinLiveCallVoid(DyyinRead(fragment,@"store"),@"endLotteryPageRealTimeRefresh");
    }
    if (parent && controller.parentViewController == parent) {
        [controller beginAppearanceTransition:NO animated:NO];
        [controller willMoveToParentViewController:nil];
        [controller.viewIfLoaded removeFromSuperview]; [controller removeFromParentViewController];
        [controller endAppearanceTransition];
    }
    if (parent.parentViewController) {
        [parent beginAppearanceTransition:NO animated:NO];
        [parent willMoveToParentViewController:nil];
        [parent.viewIfLoaded removeFromSuperview]; [parent removeFromParentViewController];
        [parent endAppearanceTransition];
    }
    [container removeFromSuperview];
}
- (void)userOpenedLottery:(id)fragment {
    BOOL resume=fragment==self.fragment && DyyinBool(@"lucky.enabled") &&
        [DyyinString(@"lucky.mode") isEqual:@"auto"] && !self.paused && [self requestValid] && [self attempted] &&
        (self.phase==DyyinLuckyScheduled || self.phase==DyyinLuckyOpening || self.phase==DyyinLuckySubmitted);
    if (resume) {
        BOOL restart=self.quietToken.length>0;
        if (restart) { [self cancelPending]; self.phase=DyyinLuckyScheduled; }
        self.officialContinuation=YES; self.openedPanelByAssistant=NO;
        self.status=@"继续本场报名";
        self.detail=@"已打开本场官方页面，助手会继续核对口令和报名，不会重复发送。";
        objc_setAssociatedObject(fragment,&DyyinLuckyQuietRequestKey,nil,OBJC_ASSOCIATION_COPY_NONATOMIC);
        [self recordProbe:@"官方页面继续本场已授权报名"]; [self emit];
        if (restart) {
            NSUInteger generation=self.generation; __weak typeof(self) weakSelf=self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,300*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                if (weakSelf.generation==generation && weakSelf.officialContinuation) [weakSelf performJoinForGeneration:generation];
            });
        }
        return;
    }
    if (fragment == self.fragment && (self.quietToken.length || self.phase == DyyinLuckyScheduled)) {
        [self cancelPending]; self.phase = DyyinLuckyManual; self.status = @"已打开官方福袋";
        self.detail = @"本场已交给官方页面处理，助手不再重复提交。"; [self emit];
    }
    objc_setAssociatedObject(fragment,&DyyinLuckyQuietRequestKey,nil,OBJC_ASSOCIATION_COPY_NONATOMIC);
}
- (void)recordProbe:(NSString *)status {
    if (!status.length || [status isEqual:self.lastProbeStatus]) return;
    self.lastProbeStatus = status;
    [self recordStage:@"participation-check" message:status];
}
- (void)webAppeared:(WKWebView *)web {
    if (![web isKindOfClass:WKWebView.class] || !web.window) return;
    objc_setAssociatedObject(web, &DyyinLuckyWebAttachedKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!DyyinBool(@"lucky.enabled") || ![self requestValid] || !self.activeWebToken.length ||
        (self.phase != DyyinLuckyOpening && self.phase != DyyinLuckySubmitted)) return;
    if (self.requestScene && web.window.windowScene != self.requestScene) return;
    [self.webCandidates addObject:web]; [self queuePoll:self.generation];
}
- (void)webReady:(WKWebView *)web {
    if (![web isKindOfClass:WKWebView.class]) return;
    objc_setAssociatedObject(web, &DyyinLuckyWebReadyKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!DyyinBool(@"lucky.enabled") || ![self requestValid] || !self.activeWebToken.length ||
        (self.phase != DyyinLuckyOpening && self.phase != DyyinLuckySubmitted)) return;
    if (web.window && self.requestScene && web.window.windowScene != self.requestScene) return;
    [self.webCandidates addObject:web];
    [self recordProbe:@"已收到官方网页加载回调，正在匹配本场参与按钮"];
    [self queuePoll:self.generation];
}
- (void)cancelPending {
    self.commentReceiptPending=NO; self.officialContinuation=NO;

    self.ownedCommentOwner=nil; self.ownedCommentPanel=nil; self.ownedCommentContext=nil;
    self.openedPanel = nil; self.openedPanelByAssistant = NO;
    self.generation++; self.pollGeneration = NSNotFound; self.presentationDeadline = 0; self.scheduledAt = 0; self.openedAt = 0; self.evaluating = NO; self.openingAuthorized = NO; self.pendingManual = NO;
    NSMutableArray<WKWebView *> *webs = [NSMutableArray array];
    if (self.activeWebView) [webs addObject:self.activeWebView];
    if (self.evaluatingWebView && ![webs containsObject:self.evaluatingWebView]) [webs addObject:self.evaluatingWebView];
    NSString *token = self.activeWebToken; self.evaluatingWebView = nil;
    self.fanAttemptToken=nil; self.fanAttemptPanel=nil;
    self.activeWebView = nil; self.activeWebToken = nil; [self.webCandidates removeAllObjects]; self.requestScene = nil;
    if (webs.count && token.length) {
        NSData *data = [NSJSONSerialization dataWithJSONObject:@[token] options:0 error:nil];
        NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        NSString *js = [NSString stringWithFormat:@"(function(k){(window.__cgnLuckyCancelled||(window.__cgnLuckyCancelled=Object.create(null)))[k]=true;})(%@ [0]);", json];
        for (WKWebView *web in webs) [web evaluateJavaScript:js inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
    }
    [self removeQuietPanel];
}
- (void)ensureTimer {
    if (self.timer || !DyyinBool(@"lucky.enabled") || !self.host || self.backgrounded) return;
    __weak typeof(self) weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { [weakSelf tick]; }];
    self.timer.tolerance = 0.15; [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
}
- (void)background {
    self.backgrounded = YES; [self cancelPending]; [self resetEligibility]; [self resetDetails]; [self.timer invalidate]; self.timer = nil;
    if (self.phase == DyyinLuckyOpening || self.phase == DyyinLuckyScheduled || self.phase == DyyinLuckySubmitted) {
        self.phase = DyyinLuckyManual; self.status = @"操作已暂停";
        self.detail = @"应用进入后台，待执行操作已取消。返回后可打开官方页面核对。";
        [self recordProbe:@"应用进入后台，操作已停止"];
    }
    [self.card removeFromSuperview]; [self emit];
}
- (void)foreground {
    self.backgrounded = NO; [self ensureTimer];
    if (self.host) [self enterHost:self.host]; else [self discoverVisibleRoom];
}
- (void)preferencesChanged {
    BOOL stealth = DyyinLiveIdentityAutomaticActionsPaused();
    if (!DyyinBool(@"lucky.enabled") || stealth) [self closeOwnedOfficialPanel];
    [self cancelPending]; [self resetEligibility];
    if (!DyyinBool(@"lucky.enabled") || stealth) {
        self.session++; self.announcedKey = nil;
        DyyinDismissToast(@"lucky");
        [self.panel dismissViewControllerAnimated:NO completion:nil]; self.panel = nil;
        [self.timer invalidate]; self.timer = nil; [self.card removeFromSuperview]; self.card = nil;
        self.phase = DyyinLuckyIdle;
        self.status = stealth ? @"自动参与已暂停" : @"福袋助手未开启";
        self.detail = stealth ? @"游客身份或身份切换期间不会自动参与福袋。" : @"可在 抖音功能优化 设置中开启福袋助手。";
    } else {
        id lottery = DyyinRead(DyyinRead(self.fragment, @"store"), @"currentLottery");
        [self readConditions:lottery];
        if (self.phase == DyyinLuckyScheduled || self.phase == DyyinLuckyOpening || self.phase == DyyinLuckySubmitted) {
            self.phase = DyyinLuckyManual; self.status = @"设置已更新"; self.detail = @"待执行操作已取消，请确认本场状态后继续。";
        } else if (self.phase == DyyinLuckyIdle && self.lotteryID.length) {
            self.phase = DyyinLuckyAvailable; self.status = @"发现福袋"; self.detail = @"设置已更新，可以参与当前福袋。";
        }
        [self ensureTimer]; [self discoverVisibleRoom];
    }
    [self emit];
}
- (void)overlaysChanged:(NSNotification *)notification {
    if (notification.object==self.host.viewIfLoaded) [self emit];
}
- (void)togglePause {
    self.paused = !self.paused; [self cancelPending];
    if (self.paused) { self.status = @"本场已暂停"; self.detail = @"助手已暂停，本场不会再自动提交口令或点击参与。"; }
    else {
        self.phase = [self attempted] ? DyyinLuckyManual : DyyinLuckyAvailable;
        self.status = @"本场已继续"; self.detail = @"助手已恢复。你可以点击参与，或打开官方页面查看状态。";
        [self participationChanged:self.fragment];
    }
    [self emit];
}
- (NSString *)countdown {
    if (!self.roomID.length) return @"等待直播";
    if (!self.lotteryID.length) return @"留意下一场福袋";
    if (self.paused) return @"点按可继续";
    if (self.phase == DyyinLuckyEnded) return @"等待下一场";
    if (self.scheduledAt > CACurrentMediaTime()) return [NSString stringWithFormat:@"%.0f 秒后开始", ceil(self.scheduledAt - CACurrentMediaTime())];
    if (self.deadline <= 0) return @"等待平台开奖";
    NSInteger seconds = MAX(0, (NSInteger)ceil(self.deadline - CACurrentMediaTime()));
    return [NSString stringWithFormat:@"%02ld:%02ld 后开奖", (long)(seconds / 60), (long)(seconds % 60)];
}
- (void)tick {
    if (!DyyinBool(@"lucky.enabled") || self.backgrounded) return;
    if (!self.host) { [self discoverVisibleRoom]; if (!self.host) { [self leaveHost:nil]; return; } }
    if (self.host && DyyinLiveHostRoomID(self.host).length && ![self.roomID isEqual:DyyinLiveHostRoomID(self.host)]) { [self enterHost:self.host]; return; }
    if (self.host && ![self.accountID isEqual:(DyyinCurrentAccountID() ?: @"")]) { [self enterHost:self.host]; return; }
    if (self.fragment && ![self.lotteryID isEqual:DyyinLotteryID(DyyinRead(DyyinRead(self.fragment, @"store"), @"currentLottery"))])
        [self lotteryChanged:self.fragment];
    if (![self contextValid]) {
        if (self.phase == DyyinLuckyScheduled || self.phase == DyyinLuckyOpening || self.phase == DyyinLuckySubmitted) {
            [self cancelPending]; self.phase = DyyinLuckyManual; self.status = @"等待回到直播间";
            self.detail = @"当前直播间不可见，待执行操作已取消。";
        }
        self.card.hidden = YES; [self.panel refresh]; return;
    }
    [self synchronizeCountdown];
    if (self.deadline > 0 && CACurrentMediaTime() >= self.deadline && self.phase != DyyinLuckyEnded) [self lotteryEnded:self.fragment];
    else [self participationChanged:self.fragment];
    if (self.phase == DyyinLuckyAvailable) {
        [self readConditions:DyyinRead(DyyinRead(self.fragment,@"store"),@"currentLottery")]; [self considerAutoJoin];
    }
    [self emit]; [self showDiscoveryPrompt];
}
- (void)emit {
    BOOL guest=DyyinLiveIdentityGuestForRoom(self.roomID);
    BOOL modal=NO;
    for (UIViewController *owner=self.host; owner; owner=owner.parentViewController)
        if (owner.presentedViewController && !owner.presentedViewController.isBeingDismissed) { modal=YES; break; }
    BOOL hidden=DyyinLiveOverlaysHidden(self.host);
    BOOL show = DyyinOverlayLuckyEligible(DyyinBool(@"lucky.enabled"),DyyinBool(@"lucky.showStatus"),DyyinLiveIdentityBlocksAutomationForRoom(self.roomID),guest) && !self.backgrounded &&
        self.host.isViewLoaded && self.host.view.window && [self contextValid] && ![self ownsVisiblePanel] &&
        self.lotteryID.length;
    if (!DyyinOverlayHidden(hidden,show,modal)) {
        if (!self.card) { self.card = [[DyyinLuckyCardV103 alloc] initWithFrame:CGRectZero]; self.card.coordinator = self; }
        if (self.card.superview != self.host.view) [self.host.view addSubview:self.card];
        UIView *container = self.host.view; CGRect safe = UIEdgeInsetsInsetRect(container.bounds, container.safeAreaInsets);
        BOOL compact=DyyinBool(@"lucky.compact");
        CGFloat growth=MAX(1,DyyinLiveEntryIconScale(@"lucky.entry"))-1;
        CGFloat extra=ceil((compact ? 40 : 34)*growth);
        CGFloat width=(compact ? 48 : 106)+extra, height=(compact ? 46 : 40)+extra;
        id savedXValue=[DyyinPreferences() objectForKey:@"lucky.cardX"], savedYValue=[DyyinPreferences() objectForKey:@"lucky.cardY"];
        BOOL hasSaved=[savedXValue isKindOfClass:NSNumber.class] && [savedYValue isKindOfClass:NSNumber.class] &&
            isfinite([savedXValue doubleValue]) && isfinite([savedYValue doubleValue]);
        double savedX=hasSaved ? [savedXValue doubleValue] : 0, savedY=hasSaved ? [savedYValue doubleValue] : 0;
        CGRect defaultFrame=DyyinLiveOverlayDefaultFrame(DyyinLiveOverlayRoleLuckyBag,container,CGSizeMake(width,height));
        CGFloat x=hasSaved ? savedX * container.bounds.size.width : defaultFrame.origin.x;
        CGFloat y=hasSaved ? savedY * container.bounds.size.height : defaultFrame.origin.y;
        x = fmax(CGRectGetMinX(safe) + 10, fmin(x, CGRectGetMaxX(safe) - width - 10));
        y = fmax(CGRectGetMinY(safe) + 10, fmin(y, CGRectGetMaxY(safe) - height - 10));
        if ((hasSaved || !CGRectIsEmpty(defaultFrame)) && (!self.card.gestureRecognizers.firstObject ||
            (self.card.gestureRecognizers.firstObject.state != UIGestureRecognizerStateChanged && self.card.gestureRecognizers.firstObject.state != UIGestureRecognizerStateBegan)))
            DyyinLiveEntryPlace(self.card,DyyinLiveOverlayAvoidOverlap(self.card,DyyinLiveEntrySnap(CGRectMake(x,y,width,height),CGRectInset(safe,10,10))),NO);
        self.card.hidden = !DyyinBool(@"liveEntries.collect") && (CGRectIsEmpty(self.card.frame) || safe.size.width<width+20 || safe.size.height<height+20 || (!hasSaved && CGRectIsEmpty(defaultFrame)));
        [self.card refresh];
    } else if (guest) {
        [self.card removeFromSuperview]; self.card=nil;
    } else if (self.card) self.card.hidden = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:DyyinLuckyStateChanged object:self];
}
- (void)presentFrom:(UIViewController *)source { [self presentFrom:source prompt:NO]; }
- (void)presentFrom:(UIViewController *)source prompt:(BOOL)prompt {
    if (!DyyinBool(@"lucky.enabled") || self.backgrounded) return;
    if (prompt && (!DyyinBool(@"lucky.prompt") || self.discoveryDismissedInRoom)) return;
    [self discoverVisibleRoom];
    if (prompt && (!DyyinBool(@"lucky.prompt") || self.discoveryDismissedInRoom)) return;
    if (self.panel.presentingViewController || self.panel.navigationController.presentingViewController) return;
    UIViewController *presenter = source ?: DyyinTopController();
    if (!presenter || presenter.presentedViewController) return;
    DyyinLuckyPanelControllerV103 *panel = [DyyinLuckyPanelControllerV103 new]; panel.coordinator = self; panel.discoveryPrompt = prompt;
    panel.liveBound = source == self.host && self.host != nil;
    if (panel.liveBound) DyyinLiveAssistantPanelRegister(panel,self.host);
    panel.boundSession = self.session; self.panel = panel;
    self.card.hidden = YES;
    if (panel.liveBound) self.presentationDeadline = CACurrentMediaTime() + 2;
    panel.modalPresentationStyle = UIModalPresentationOverFullScreen;
    panel.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [presenter presentViewController:panel animated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];}
- (void)joinRequested {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"福袋")) {
        [self cancelPending];
        return;
    }
    if (!DyyinBool(@"lucky.enabled") || self.paused || ![self contextValid] || !self.lotteryID.length) {
        DyyinLuckyToast(@"当前福袋已变化，请回到直播间查看。"); return;
    }
    if (DyyinLiveCallBool(self.fragment, @"userHasParticipatedCurrentVote")) {
        [self participationChanged:self.fragment]; [self openOfficial]; return;
    }
    self.explicitPhraseKey = [self key]; self.explicitPhraseSession = self.session;
    [self scheduleJoin];
}
- (BOOL)phraseAuthorized {
    return [DyyinString(@"lucky.mode") isEqual:@"auto"] || (self.explicitPhraseSession == self.session &&
        self.explicitPhraseKey.length && [self.explicitPhraseKey isEqual:[self key]]);
}
- (void)scheduleJoin {
    if (DyyinLiveIdentityAutomaticActionsPaused()) {
        [self cancelPending];
        return;
    }
    if (self.paused || !DyyinBool(@"lucky.enabled") || ![self contextValid] ||
        self.phase == DyyinLuckyJoined || self.phase == DyyinLuckyScheduled || self.phase == DyyinLuckyOpening || self.phase == DyyinLuckySubmitted) return;
    if (![self eligibilityAllowsJoin]) {
        NSString *status = self.eligibilityPending || self.conditionsPending ? @"正在核对参与条件" : @"本场已跳过";
        BOOL changed = ![self.status isEqual:status]; self.status = status; self.detail = self.restriction;
        if (changed) [self announce:self.eligibilityPending ? @"eligibility-pending" : @"ineligible" message:self.restriction];
        [self announceEligibilitySkip];
        [self emit]; return;
    }
    if ([DyyinRead(self.fragment, @"shouldForbidInteract") boolValue]) {
        self.phase = DyyinLuckyManual; self.status = @"当前暂不可参与";
        self.detail = DyyinLiveString(DyyinRead(self.fragment, @"fobidInteractToast"));
        if (!self.detail.length) self.detail = @"直播间暂时限制了互动，请在官方页面查看。";
        [self announce:@"interaction-limited" message:self.detail]; [self emit]; return;
    }
    [self cancelPending];
    self.attemptedKey = [self key]; self.attemptedSession = self.session;
    double delay = DyyinNumber(@"lucky.delay"); if (!isfinite(delay)) delay = 1.2;
    delay = fmax(0.3, fmin(5, delay));
    self.commentRetries = 0; self.confirmationRefreshes = 0; self.confirmationRefreshedAt = 0;
    self.phase = DyyinLuckyScheduled; self.status = @"准备参与"; self.scheduledAt = CACurrentMediaTime() + delay;
    self.detail = self.phrase.length && [self phraseAuthorized] ? [NSString stringWithFormat:@"稍后发送一次评论：%@\n随后提交本场报名。", self.phrase] : @"即将提交本场报名。";
    [self announce:@"scheduled" message:@"已确认本场 · 正在准备参与"];
    NSUInteger generation = self.generation; [self emit];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DyyinLuckyCoordinatorV103 *c = weakSelf;
        if (!c || c.generation != generation || c.paused || !DyyinBool(@"lucky.enabled") || ![c contextValid]) return;
        [c performJoinForGeneration:generation];
    });
}

- (id)commentPanelOwner {
    id sender = [self resolveCommentSender];
    return DyyinLiveObject(sender,@"injector") ?: sender;
}
- (void)captureCommentPanelFrom:(id)owner previous:(id)previous {
    if (!owner || ![self requestValid] || ![self phraseAuthorized] || !self.phrase.length) return;
    UIView *panel = DyyinLiveObject(owner,@"commentV3PanelView");
    id context = DyyinLiveObject(panel,@"commentContext");
    if (![panel isKindOfClass:UIView.class] || panel==previous || !panel.window || panel.window!=self.host.view.window ||
        context!=DyyinLiveObject(owner,@"commentContext") || ![DyyinRead(context,@"plainText") isEqual:self.phrase]) return;
    self.ownedCommentOwner=owner; self.ownedCommentPanel=panel; self.ownedCommentContext=context;
    self.ownedCommentGeneration=self.generation; self.ownedCommentSession=self.session;
}
- (void)closeConfirmedCommentPanel {
    UIView *panel=self.ownedCommentPanel; id owner=self.ownedCommentOwner, context=self.ownedCommentContext;
    if (!panel || !context || self.ownedCommentGeneration!=self.generation || self.ownedCommentSession!=self.session ||
        ![self requestValid] || ![self phraseAuthorized] || self.commentReceiptPending ||
        ![self.history[[self key] ?: @""][@"phraseConfirmed"] boolValue]) return;
    BOOL same=panel==DyyinRead(owner,@"commentV3PanelView") && context==DyyinRead(owner,@"commentContext") &&
        context==DyyinRead(panel,@"commentContext") && [DyyinRead(context,@"plainText") isEqual:self.phrase] &&
        panel.window && panel.window==self.host.view.window;
    self.ownedCommentPanel=nil; self.ownedCommentOwner=nil; self.ownedCommentContext=nil;
    if (same && DyyinLiveCanCall(panel,@"dismissPanel","v","")) {
        DyyinLiveCallVoid(panel,@"dismissPanel");
        [self recordProbe:@"评论发送已确认，已收起本次操作创建的评论面板"];
    }
}
- (BOOL)submitPhraseIfNeeded {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"福袋")) return NO;
    if (![self eligibilityAllowsJoin]) return NO;
    if (!self.phrase.length) return YES;
    if (![self phraseAuthorized]) return YES;
    if ([self.history[[self key] ?: @""][@"phrase"] boolValue]) return YES;
    id comment = [self resolveCommentSender];
    if (!comment || [objc_getAssociatedObject(comment, &DyyinLuckyComponentMountKey) doubleValue] <= 0 ||
        ![DyyinFragmentRoomID(comment) isEqual:self.roomID] ||
        ![(objc_getAssociatedObject(comment, &DyyinLuckyComponentAccountKey) ?: @"__unbound__") isEqual:self.accountID]) {
        self.detail = @"当前直播间的评论组件尚未就绪，请在官方页面发送口令。"; return NO;
    }
    id injector = DyyinLiveObject(comment, @"injector");
    id draftOwner = injector ?: comment;
    if (self.comment && [self.roomID isEqual:DyyinFragmentRoomID(self.comment)] && !injector) draftOwner = self.comment;
    id store = DyyinRead(draftOwner, @"store");
    if (!store && DyyinLiveCanCall(comment,@"sendCommentWithCommentContext:completion:","v","@@")) store = comment;
    if (DyyinLiveCallBool(comment, @"commentForbidden") || [DyyinRead(store, @"isBanned") boolValue] || [DyyinRead(store, @"isForbidden") boolValue] ||
        [DyyinRead(store, @"disableComment") boolValue] || [DyyinRead(store, @"disableInputComment") boolValue]) {
        self.detail = @"当前直播间限制了评论，无法自动提交口令。"; return NO;
    }
    NSUInteger draftBudget = 250;
    if (DyyinLiveHasEditingDraft(self.host.view, &draftBudget) || [DyyinRead(draftOwner, @"keyboardShown") boolValue] || DyyinLiveCallBool(comment, @"isFirstResponder") ||
        DyyinLiveCallBool(draftOwner, @"isFirstResponder") || DyyinLiveString(DyyinRead(DyyinRead(draftOwner, @"commentContext"), @"plainText")).length) {
        self.detail = @"你正在编辑评论，助手保留了草稿。请完成编辑后在官方页面参与。"; return NO;
    }
    BOOL direct = DyyinLiveCanCall(comment, @"sendComment:commentContext:completion:", "v", "@@@");
    BOOL servicePath = DyyinLiveCanCall(comment, @"sendComment:enterSource:requestSource:trackParams:completion:", "v", "@q@@@");
    BOOL storePath = DyyinLiveCanCall(comment,@"sendCommentWithCommentContext:completion:","v","@@");
    if (!direct && !servicePath && !storePath) { self.detail = @"当前评论发送接口不可用，请在官方页面发送口令。"; return NO; }
    @try {
        id context = nil;
        if (direct || storePath) {
            Class contextClass = NSClassFromString(@"IESLiveCommentContext"); SEL initSelector = NSSelectorFromString(@"initWithState:enterSource:type:");
            if (!DyyinLiveSignature(contextClass, initSelector, "@", "qqq")) { self.detail = @"口令发送上下文尚未就绪。"; return NO; }
            id<DyyinLuckyContextInitializingV103> allocated = [contextClass alloc];
            context = [allocated initWithState:0 enterSource:0 type:0];
            BOOL valid = DyyinWrite(context, @"publicScreenID", @(-1));
            valid = DyyinWrite(context, @"publicScreenType", @0) && valid;
            valid = DyyinWrite(context, @"currentState", @1) && valid;
            valid = DyyinWrite(context, @"plainText", self.phrase) && valid;
            valid = DyyinWrite(context, @"displayedText", [[NSAttributedString alloc] initWithString:self.phrase]) && valid;
            if (!valid) { self.detail = @"口令发送上下文尚未就绪。"; return NO; }
        }
        if (![self contextValid] || ![self phraseAuthorized]) return NO;
        [self remember:@"phrase-submitted" phrase:YES];
        self.commentReceiptPending=YES;
        NSUInteger generation=self.generation, session=self.session; NSString *key=[self key]; id fragment=self.fragment;
        __weak typeof(self) weakSelf=self;

        void (^receipt)(BOOL)=^(BOOL success) {
            dispatch_async(dispatch_get_main_queue(),^{
                DyyinLuckyCoordinatorV103 *c=weakSelf;
                if (!c || c.generation!=generation || c.session!=session || c.fragment!=fragment ||
                    ![key isEqual:[c key]] || !c.commentReceiptPending || ![c requestValid]) return;
                c.commentReceiptPending=NO;
                if (!success) {
                    [c cancelPending]; c.phase=DyyinLuckyManual; c.status=@"口令未发送成功";
                    c.detail=@"抖音未确认本场口令发送成功，助手已停止；请在官方福袋页面核对条件。";
                    [c recordProbe:@"口令业务回执失败，未提交报名"]; [c emit]; return;
                }
                [c remember:@"phrase-confirmed" phrase:YES]; [c closeConfirmedCommentPanel];

                DyyinLiveCallVoid(DyyinLiveObject(c.fragment,@"store"),@"p_fetchLotteryInfo");
                [c recordProbe:@"抖音已确认本场口令发送成功"];
                c.status=@"口令已发送"; c.detail=@"口令发送已确认，正在继续本场报名。"; [c emit];
                [c performJoinForGeneration:generation];
            });
        };
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,15*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            DyyinLuckyCoordinatorV103 *c=weakSelf;
            if (!c || c.generation!=generation || c.session!=session || c.fragment!=fragment || ![key isEqual:[c key]] ||
                !c.commentReceiptPending || ![c requestValid]) return;
            [c cancelPending]; c.phase=DyyinLuckyManual; c.status=@"口令发送尚未确认";
            c.detail=@"未收到抖音的口令发送回执，助手已停止。不会重复发送，请在官方页面核对。";
            [c recordProbe:@"口令回执超时，未提交报名"]; [c emit];
        });
        [self recordProbe:@"正在提交本场口令"];
        [self announce:@"phrase-submitted" message:@"正在提交本场口令"];
        id previousCommentPanel=DyyinRead(draftOwner,@"commentV3PanelView");
        if (direct) ((void (*)(id, SEL, id, id, id))objc_msgSend)(comment, NSSelectorFromString(@"sendComment:commentContext:completion:"), self.phrase, context, receipt);
        else if (storePath) ((void (*)(id,SEL,id,id))objc_msgSend)(comment,NSSelectorFromString(@"sendCommentWithCommentContext:completion:"),context,receipt);
        else ((void (*)(id, SEL, id, long long, id, id, id))objc_msgSend)(comment,
            NSSelectorFromString(@"sendComment:enterSource:requestSource:trackParams:completion:"), self.phrase, 0, nil, @{}, receipt);
        [self captureCommentPanelFrom:draftOwner previous:previousCommentPanel];
        [self recordProbe:@"口令已提交，等待抖音发送回执"];
        [self announce:@"phrase-awaiting" message:@"口令已提交 · 等待发送确认"];
        return YES;
    } @catch (__unused NSException *exception) {
        self.detail = @"口令提交未完成，请在官方页面核对。";
        [self recordProbe:@"口令提交异常"];
        return NO;
    }
}
- (void)performJoinForGeneration:(NSUInteger)generation {
    if (DyyinLiveIdentityAutomaticActionsPaused()) {
        [self cancelPending];
        return;
    }
    if (![self contextValid] || self.generation != generation || self.paused || !DyyinBool(@"lucky.enabled")) return;
    if (self.commentReceiptPending) return;
    if ([DyyinString(@"lucky.mode") isEqual:@"auto"] && !self.officialContinuation &&
        ![self.history[[self key] ?: @""][@"phrase"] boolValue] && ![self automaticWindowOpen]) {
        [self cancelPending]; self.attemptedKey=nil; self.phase=DyyinLuckyAvailable;
        self.status=@"等待参与时机"; [self emit]; return;
    }
    if (![self eligibilityAllowsJoin]) {
        [self cancelPending]; self.phase = DyyinLuckyAvailable;
        self.attemptedKey = nil; self.status = @"等待参与资格确认"; [self emit]; return;
    }
    if (self.phrase.length && ![self phraseAuthorized]) return;
    NSDictionary *receipt=self.history[[self key] ?: @""];
    if (self.phrase.length && [receipt[@"phrase"] boolValue] && ![receipt[@"phraseConfirmed"] boolValue]) {
        [self cancelPending]; self.phase=DyyinLuckyManual; self.status=@"口令发送尚未确认";
        self.detail=@"本场口令已经提交但没有成功回执；请在官方页面核对，不会重复发送。"; [self emit]; return;
    }
    BOOL automatic = [DyyinString(@"lucky.mode") isEqual:@"auto"];
    BOOL officialVisible=[self officialPanelVisible];
    if (automatic && ((officialVisible && !self.officialContinuation) ||
        (DyyinLiveAssistantPresentationBlocksAutomation(self.host) && !(officialVisible && self.officialContinuation)))) {
        [self cancelPending]; self.phase = DyyinLuckyManual; self.status = @"已打开福袋面板";
        self.detail = @"本场已有打开的面板，助手不会接管你的操作。"; [self emit]; return;
    }
    if (automatic && !self.officialContinuation && !DyyinLuckyQuietHooksReady) {
        [self cancelPending]; self.phase = DyyinLuckyManual; self.status = @"静默报名暂不可用";
        self.detail = @"当前版本未提供可用的静默容器，本场已跳过。"; [self emit]; return;
    }
    self.scheduledAt = 0;
    if (!DyyinLiveCanCall(self.fragment, @"openLotteryPage", "v", "")) {
        self.phase = DyyinLuckyManual; self.status = @"请手动打开福袋";
        self.detail = @"当前版本没有可用的福袋打开接口，请点击直播间原有福袋图标。";
        [self announce:@"open-unavailable" message:self.detail]; [self emit]; return;
    }
    unsigned plan = DyyinLuckyParticipationPlan(DyyinBool(@"lucky.enabled"), [self contextValid], self.paused,
        self.phrase.length > 0, [self phraseAuthorized], [self.history[[self key] ?: @""][@"phrase"] boolValue],
        self.needsManualConditions, YES);
    if (!(plan & DyyinLuckyPlanOpen)) return;
    if ((plan & DyyinLuckyPlanPhrase) && ![self resolveCommentSender] && self.commentRetries++ < 6) {
        self.status = @"正在连接本场评论"; self.detail = @"正在等待当前直播间的评论服务就绪。";
        [self announce:@"comment-resolving" message:@"正在连接本场评论 · 请稍候"]; [self emit];
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DyyinLuckyCoordinatorV103 *c = weakSelf;
            if (c && c.generation == generation && [c contextValid]) [c performJoinForGeneration:generation];
        });
        return;
    }
    if ((plan & DyyinLuckyPlanPhrase) && ![self submitPhraseIfNeeded]) {
        self.phase = DyyinLuckyManual; self.status = @"口令需要手动处理";
        [self announce:@"phrase-manual" message:self.detail];
        if (!automatic) [self openOfficial];
        else [self cancelPending];
        [self emit]; return;
    }
    if (plan & DyyinLuckyPlanPhrase) {
        self.status = @"等待口令发送确认"; self.detail = @"抖音确认口令发送成功后，将继续本场报名。"; [self emit];
        return;
    }
    self.phase = DyyinLuckyOpening; self.status = @"正在提交报名";
    [self announce:@"opening" message:automatic ? @"正在静默处理本场报名" : @"正在打开本场官方福袋页面"];
    self.detail = @"正在提交本场报名，参与结果等待抖音确认。";
    self.confirmationRefreshes = 0; self.confirmationRefreshedAt = 0;
    self.taskRecheckAt=0; self.taskRechecks=0;
    self.joinActionSent=[self.history[[self key] ?: @""][@"submitted"] boolValue]; self.openedAt = CACurrentMediaTime();
    self.probeOrder=[NSMapTable weakToStrongObjectsMapTable];
    self.webCandidates = [NSHashTable weakObjectsHashTable]; self.probeIndex = 0; self.lastProbeStatus = nil; self.pageReloaded = NO;
    self.requestScene = self.host.view.window.windowScene;
    self.activeWebToken = [NSString stringWithFormat:@"%@/%lu", [self key], (unsigned long)generation];
    BOOL quiet=automatic && !self.officialContinuation;
    self.quietToken = quiet ? self.activeWebToken : nil;
    self.quietFragment = quiet ? self.fragment : nil;
    objc_setAssociatedObject(self.fragment,&DyyinLuckyQuietRequestKey,self.quietToken,OBJC_ASSOCIATION_COPY_NONATOMIC);
    self.openedPanelByAssistant = !self.officialContinuation && ![DyyinRead(self.fragment, @"lotteryPannelViewShowing") boolValue] && ![self ownsVisiblePanel];
    self.openedPanel = self.officialContinuation ? DyyinRead(self.fragment,@"hybridLotteryPanel") : nil;
    self.openingAuthorized = YES; self.presentationDeadline = quiet ? 0 : CACurrentMediaTime() + 42;
    [self remember:@"opened" phrase:NO];
    id commentOwner=[self commentPanelOwner], previousCommentPanel=DyyinRead(commentOwner,@"commentV3PanelView");
    @try { if (!self.officialContinuation && ![DyyinRead(self.fragment, @"lotteryPannelViewShowing") boolValue]) {
        DyyinLiveCallVoid(self.fragment, @"openLotteryPage");
        [self captureCommentPanelFrom:commentOwner previous:previousCommentPanel];
        [self closeConfirmedCommentPanel];
    } }
    @catch (__unused NSException *exception) {
        self.openingAuthorized = NO; [self cancelPending]; self.phase = DyyinLuckyManual;
        self.status = @"福袋页面未打开"; self.detail = @"请点击直播间原有福袋图标重试。";
        [self announce:@"open-failed" message:self.detail]; [self emit]; return;
    }
    self.openingAuthorized = NO;
    if (self.openedPanelByAssistant) self.openedPanel = DyyinRead(self.fragment, @"hybridLotteryPanel");
    if (self.generation != generation) return;
    self.pendingManual = (plan & DyyinLuckyPlanManual) != 0;
    [self emit]; [self queuePoll:generation];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 44 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        DyyinLuckyCoordinatorV103 *c = weakSelf;
        if (c.generation == generation && (c.phase == DyyinLuckyOpening || c.phase == DyyinLuckySubmitted)) [c finishUnconfirmed];
    });
}
- (void)queuePoll:(NSUInteger)generation {
    if (generation != self.generation || (self.phase != DyyinLuckyOpening && self.phase != DyyinLuckySubmitted)) return;
    if (self.pollGeneration == generation) return;
    self.pollGeneration = generation;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DyyinLuckyCoordinatorV103 *c = weakSelf;
        if (!c || c.generation != generation) return;
        if (c.pollGeneration == generation) c.pollGeneration = NSNotFound;
        if (c.paused || !DyyinBool(@"lucky.enabled") || ![c requestValid]) return;
        [c poll:generation];
    });
}
- (void)finishUnconfirmed {
    BOOL submitted = self.phase == DyyinLuckySubmitted;
    BOOL quiet = self.quietToken.length > 0;
    [self cancelPending]; self.phase = DyyinLuckyManual;
    self.status = quiet ? @"本场未确认参与" : submitted ? @"等待平台确认" : @"请在页面内参与";
    self.detail = quiet ? @"本场尚未取得抖音的参与确认，助手已停止。可自行打开官方福袋核对状态。" : submitted ? @"参与操作已提交，但尚未取得抖音的参与确认。请以官方页面显示为准，助手不会重复点击。" :
        @"当前福袋页面未出现可确认的参与按钮。可直接在官方页面操作，助手已停止尝试。";
    [self announce:submitted ? @"unconfirmed" : @"manual" message:submitted ? @"尚未确认报名 · 请查看福袋" : @"未完成报名 · 请查看剩余条件"]; [self emit];
}
- (BOOL)awaitingFanConfirmation {
    if (!self.needsFanJoin || self.needsFollow || !self.fanAttemptToken.length ||
        ![self.fanAttemptToken isEqual:self.activeWebToken] || !DyyinBool(@"lucky.allowFanJoin") ||
        ![DyyinString(@"lucky.mode") isEqual:@"auto"] || DyyinLiveIdentityAutomaticActionsPaused()) return NO;
    UIView *panel=self.quietToken.length ? self.quietContainer : DyyinLuckyPanelView(DyyinLiveObject(self.fragment,@"hybridLotteryPanel"));
    NSDictionary *actions=self.history[[self key] ?: @""];
    return panel.window && panel==self.fanAttemptPanel && [actions[@"fan"] boolValue] && ![actions[@"fanConfirm"] boolValue];
}
- (void)reserveStep:(NSString *)step {
    if ([step isEqual:@"fanConfirm"]) {
        [self remember:step phrase:NO];
        self.taskRechecks=0; self.taskRecheckAt=CACurrentMediaTime()+1.5;
        self.status=@"已确认 1 钻入团，正在核对资格";
        [self recordProbe:@"已选择「确认并不再提醒」，等待本场入团回执"];
        return;
    }
    if (self.needsFanJoin && !self.needsFollow && ![step isEqual:@"follow"]) {
        self.fanAttemptToken=self.activeWebToken;
        self.fanAttemptPanel=self.quietToken.length ? self.quietContainer : DyyinLuckyPanelView(DyyinLiveObject(self.fragment,@"hybridLotteryPanel"));
    }
    if ([step isEqual:@"follow"] || [step isEqual:@"fan"]) {
        [self remember:step phrase:NO];
        self.taskRechecks=0; self.taskRecheckAt=CACurrentMediaTime()+1.5;
        self.status=[step isEqual:@"fan"] ? @"正在核对入团结果" : @"正在核对关注结果";
    } else {
        if (self.needsFanJoin) [self remember:@"fan" phrase:NO];
        self.joinActionSent=YES; self.phase=DyyinLuckySubmitted;
        [self remember:@"submitted" phrase:NO];
    }
}
- (void)poll:(NSUInteger)generation {
    if (!DyyinBool(@"lucky.enabled") || self.paused || self.evaluating || self.generation != generation || ![self requestValid]) return;
    if (self.quietToken.length && ![self contextValid]) { [self cancelPending]; return; }
    BOOL confirming=[self awaitingFanConfirmation];
    if (self.fanAttemptToken && !DyyinBool(@"lucky.allowFanJoin")) { [self finishUnconfirmed]; return; }
    if ((!self.joinActionSent || confirming) && (self.requiresFans || self.requiresFollow)) {
        if (self.eligibilityPending) { [self queuePoll:generation]; return; }
        if (self.taskRecheckAt>0) {
            if (CACurrentMediaTime()>=self.taskRecheckAt) {
                self.taskRecheckAt=0; self.taskRechecks++; self.eligibilityCheckedAt=0;
            } else if (!confirming) { [self queuePoll:generation]; return; }
        }
        if (![self eligibilityAllowsJoin]) {
            if (self.eligibilityPending) [self queuePoll:generation]; else [self finishUnconfirmed];
            return;
        }
        NSDictionary *actions=self.history[[self key] ?: @""];
        confirming=[self awaitingFanConfirmation];
        if ((self.needsFollow && [actions[@"follow"] boolValue]) || (self.needsFanJoin && [actions[@"fan"] boolValue])) {

            NSUInteger limit=self.needsFanJoin ? 5 : 2;
            if (self.taskRechecks>=limit || DyyinLuckyRequestExpired(self.openedAt,CACurrentMediaTime())) { [self finishUnconfirmed]; return; }
            if (!self.taskRecheckAt) self.taskRecheckAt=CACurrentMediaTime()+1.5;
            if (!confirming) { [self queuePoll:generation]; return; }
        }
    }
    if (generation!=self.generation || ![self requestValid]) return;
    if (self.needsManualConditions) { [self finishUnconfirmed]; return; }
    [self participationChanged:self.fragment]; if (self.generation != generation || self.phase == DyyinLuckyJoined) return;
    if (DyyinLuckyRequestExpired(self.openedAt, CACurrentMediaTime())) { [self finishUnconfirmed]; return; }
    if (CACurrentMediaTime() - self.openedAt >= 2 && DyyinLuckyShouldRefreshParticipation(self.confirmationRefreshes,
        self.confirmationRefreshedAt, CACurrentMediaTime())) {
        self.confirmationRefreshes++; self.confirmationRefreshedAt = CACurrentMediaTime();
        DyyinLiveCallVoid(DyyinLiveObject(self.fragment,@"store"),@"p_fetchLotteryInfo");
        if (generation != self.generation || ![self requestValid]) return;
    }
    id panel = DyyinLiveObject(self.fragment, @"hybridLotteryPanel");
    UIView *view = self.quietToken.length ? self.quietContainer : DyyinLuckyPanelView(panel);
    if ((self.openedPanelByAssistant || self.officialContinuation) && !self.openedPanel) self.openedPanel = panel;
    if (self.pendingManual) { [self finishUnconfirmed]; return; }

    BOOL ownedPanel=self.quietToken.length ? view==self.quietContainer :
        (self.openedPanelByAssistant || self.officialContinuation) && panel && panel==self.openedPanel && view==DyyinLuckyPanelView(panel);
    BOOL taskOnly=self.needsFanJoin || self.needsFollow || self.fanAttemptToken.length>0;
    if (taskOnly && (!ownedPanel || !view.window)) { [self queuePoll:generation]; return; }
    NSMutableArray<WKWebView *> *candidates = [NSMutableArray array];
    if (DyyinLuckyWebVisible(self.activeWebView)) [candidates addObject:self.activeWebView];
    NSMutableArray *validCandidates = [NSMutableArray array];
    for (WKWebView *web in self.webCandidates.allObjects)
        if (DyyinLuckyWebVisible(web) && ![candidates containsObject:web]) [validCandidates addObject:web];
    [candidates addObjectsFromArray:validCandidates];
    NSUInteger budget = 1200;
    DyyinLuckyCollectWebViews(view, 0, &budget, candidates);
    if (!self.quietToken.length && !DyyinLuckyWebVisible(self.activeWebView) && !taskOnly) {
        UIView *topView = DyyinTopController().viewIfLoaded;
        if (!self.requestScene || topView.window.windowScene == self.requestScene) DyyinLuckyCollectWebViews(topView, 0, &budget, candidates);
        NSArray *windows = self.requestScene.windows ?: (self.host.view.window ? @[self.host.view.window] : @[]);
        for (UIWindow *window in windows.reverseObjectEnumerator) {
            if (window.hidden || window.alpha < .01 || window.windowLevel > UIWindowLevelNormal) continue;
            DyyinLuckyCollectWebViews(window, 0, &budget, candidates);
            if (!budget) break;
        }
    }
    NSMutableArray<WKWebView *> *visible = [NSMutableArray array];
    for (WKWebView *web in candidates)
        if (DyyinLuckyWebVisible(web) && (!self.requestScene || web.window.windowScene == self.requestScene) &&
            (!self.quietToken.length || [web isDescendantOfView:self.quietContainer]) &&
            (!taskOnly || web==view || [web isDescendantOfView:view])) [visible addObject:web];

    if (self.activeWebView && ![visible containsObject:self.activeWebView]) self.activeWebView=nil;
    WKWebView *web=self.activeWebView;
    if (!web || web.isLoading) {
        NSUInteger oldest=NSUIntegerMax;
        for (WKWebView *candidate in visible) {
            if (candidate.isLoading) continue;
            NSUInteger order=[[self.probeOrder objectForKey:candidate] unsignedIntegerValue];
            if (order<oldest) { oldest=order; web=candidate; }
        }
    }
    if (web) [self.probeOrder setObject:@(++self.probeIndex) forKey:web];

    if (!web || taskOnly) {
        BOOL pageSubmitted = NO, paymentRequired = NO;
        NSArray<DyyinLuckyJoinTargetV103 *> *targets = ownedPanel && view.window ? DyyinLuckyNativeTargets(view,&pageSubmitted,&paymentRequired,self.needsFanJoin,self.needsFollow,self.fanPriceInConditions,confirming) : @[];
        DyyinLuckyJoinTargetV103 *target = targets.count == 1 ? targets.firstObject : nil;
        if (target && (confirming ? ([target.step isEqual:@"fanConfirm"] && [self awaitingFanConfirmation]) : !self.joinActionSent) &&
            (!self.needsFanJoin || DyyinBool(@"lucky.allowFanJoin")) && [self contextValid] && DyyinLuckyCanActivate([self requestValid], DyyinLuckyVisibleInPanel(target.view,view), target.enabled,
            (unsigned)targets.count, NO, paymentRequired, DyyinLuckyButtonJoin)) {
            id commentOwner=[self commentPanelOwner], previousCommentPanel=DyyinRead(commentOwner,@"commentV3PanelView");
            @try { DyyinLuckyActivateTarget(target,view,^{
                [self reserveStep:target.step];
                if (!confirming) [self recordProbe:@"已执行官方按钮，等待平台确认"];
            });
                [self captureCommentPanelFrom:commentOwner previous:previousCommentPanel];
                [self closeConfirmedCommentPanel];
            } @catch (__unused NSException *exception) { [self recordProbe:@"原生参与操作未完成，正在继续匹配页面"]; }
        } else if (pageSubmitted) {
            self.phase = DyyinLuckySubmitted; self.joinActionSent = YES;
            [self recordProbe:@"官方页面显示已参与，正在核对平台状态"];
        }
        else if (!web) [self recordProbe:confirming ? @"正在等待本场 1 钻确认或入团回执" : @"等待官方参与页面完成挂载"];
        if (!web || target || pageSubmitted || paymentRequired) { [self queuePoll:generation]; return; }
    }
    if (!web) { [self queuePoll:generation]; return; }
    if (web.isLoading) { [self queuePoll:generation]; return; }
    NSNumber *ready = objc_getAssociatedObject(web, &DyyinLuckyWebReadyKey);
    NSNumber *attached = objc_getAssociatedObject(web, &DyyinLuckyWebAttachedKey);
    if (!ready) { ready = @(CACurrentMediaTime()); objc_setAssociatedObject(web, &DyyinLuckyWebReadyKey, ready, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if (CACurrentMediaTime() - ready.doubleValue < 0.3) { [self queuePoll:generation]; return; }
    BOOL ownerBound = view && (web == view || [web isDescendantOfView:view]);
    BOOL requestBound = ready.doubleValue >= self.openedAt || attached.doubleValue >= self.openedAt;
    NSDictionary *parameters = @{@"room":self.roomID, @"lottery":self.lotteryID, @"token":self.activeWebToken,
        @"confirmFan":@(confirming), @"afterFan":@(self.fanAttemptToken.length>0), @"fanPrice":@(self.fanPriceInConditions), @"joinSubmitted":@(self.joinActionSent), @"fan":@(self.needsFanJoin), @"follow":@(self.needsFollow),
        @"hasPhrase":@(self.phrase.length > 0), @"phraseSubmitted":@([self.history[[self key] ?: @""][@"phraseConfirmed"] boolValue]),
        @"ownerBound":@(ownerBound), @"requestBound":@(requestBound), @"deadline":@((NSDate.date.timeIntervalSince1970 + 3) * 1000)};
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:parameters options:0 error:nil];
    if (!jsonData) { [self finishUnconfirmed]; return; }
    NSString *script = [NSString stringWithFormat:@"(%@)(%@)",DyyinLuckyJoinFunction,[[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding]];
    self.evaluating = YES; self.evaluatingWebView = web;
    NSUInteger evaluation = ++self.evaluationSerial;
    __weak typeof(self) weakSelf = self;
    [web evaluateJavaScript:script inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id result,NSError *error) {
        DyyinLuckyCoordinatorV103 *c = weakSelf;
        if (!c || c.generation != generation || c.evaluationSerial != evaluation) return;
        c.evaluationSerial++; c.evaluating = NO; c.evaluatingWebView = nil;
        if (![c requestValid] || c.paused || !DyyinBool(@"lucky.enabled")) { [c cancelPending]; return; }
        NSString *status = DyyinLiveString(result);
        if (error) {
            if (c.activeWebView==web) c.activeWebView=nil;
            [c recordProbe:[NSString stringWithFormat:@"网页执行返回错误 %ld，正在重试",(long)error.code]];
        } else if ([@[@"ready:fan",@"ready:fanConfirm",@"ready:follow",@"ready:join"] containsObject:status]) {

            NSString *step=[status substringFromIndex:6];
            UIView *currentPanel=c.quietToken.length ? c.quietContainer : DyyinLuckyPanelView(DyyinLiveObject(c.fragment,@"hybridLotteryPanel"));
            if (!view || !ownerBound || currentPanel!=view || !DyyinLuckyWebVisible(web) || (web!=view && ![web isDescendantOfView:view]) ||
                ![c contextValid] || (!confirming && c.joinActionSent) || ![c eligibilityAllowsJoin] || c.generation!=generation ||
                ([step isEqual:@"fanConfirm"]!=confirming) || (confirming && ![c awaitingFanConfirmation]) ||
                (c.needsFanJoin && !DyyinBool(@"lucky.allowFanJoin")) ||
                (!c.needsFanJoin && !c.needsFollow) || c.needsFanJoin!=[parameters[@"fan"] boolValue] ||
                c.fanPriceInConditions!=[parameters[@"fanPrice"] boolValue] || c.needsFollow!=[parameters[@"follow"] boolValue] || ([step isEqual:@"fan"] && !c.needsFanJoin) ||
                ([step isEqual:@"follow"] && !c.needsFollow)) {
                if (c.generation==generation) [c finishUnconfirmed];
                return;
            }
            NSMutableDictionary *commit=[parameters mutableCopy];
            commit[@"commit"]=step;
            commit[@"deadline"]=@((NSDate.date.timeIntervalSince1970+1)*1000);
            NSData *payload=[NSJSONSerialization dataWithJSONObject:commit options:0 error:nil];
            if (!payload) { [c finishUnconfirmed]; return; }
            NSString *json=[[NSString alloc] initWithData:payload encoding:NSUTF8StringEncoding];
            c.activeWebView=web;
            [c reserveStep:step];
            [web evaluateJavaScript:[NSString stringWithFormat:@"(%@)(%@)",DyyinLuckyJoinFunction,json]
                            inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
            [c emit];
        } else if ([status isEqual:@"confirm-wait"]) {
            if (visible.count>1) c.activeWebView=nil;
            [c recordProbe:@"正在等待本场 1 钻确认或入团回执"];
        } else if ([@[@"clicked",@"submitted",@"already",@"waiting",@"manual"] containsObject:status]) {
            c.activeWebView = web;
            if ([@[@"clicked",@"submitted",@"already"] containsObject:status]) {
                c.joinActionSent = YES; c.phase = DyyinLuckySubmitted;
                c.status = [status isEqual:@"already"] ? @"页面显示已参与" : @"正在确认参与结果";
                c.detail = @"参与操作已提交，正在核对抖音的报名回执，不会重复点击。";
                if ([status isEqual:@"clicked"]) [c remember:@"submitted" phrase:NO];
                [c recordProbe:[status isEqual:@"already"] ? @"官方网页显示参与成功，等待原生确认" :
                    [status isEqual:@"clicked"] ? @"已完整触发官方参与按钮的点击与触摸事件" : @"参与操作已发送，等待页面状态更新"];
                [c emit];
            } else {
                [c recordProbe:[status isEqual:@"manual"] ? @"已找到福袋页面，等待可直接参与的按钮" : @"已找到福袋页面，等待按钮就绪"];
                if (visible.count>1) c.activeWebView=nil;
                if (ownerBound && visible.count==1 && !c.fanAttemptToken && c.phrase.length && !c.joinActionSent && !c.pageReloaded && CACurrentMediaTime() - c.openedAt >= 10) {
                    c.pageReloaded = YES; c.activeWebView = nil;
                    [c recordProbe:@"评论已提交，正在刷新官方页面的参与条件"];
                    [web reload];
                }
            }
        } else {
            if (c.activeWebView == web) c.activeWebView = nil;
            if (visible.count>1 && taskOnly) [c recordProbe:@"正在本场福袋内匹配参与控件"];
            else [c recordProbe:[status isEqual:@"context"] ? @"页面场次不匹配，正在查找当前福袋" :
                [status isEqual:@"page-missing"] ? @"页面未找到参与容器" : @"此网页尚未出现福袋按钮，继续检查其他页面"];
        }
        [c queuePoll:generation];
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DyyinLuckyCoordinatorV103 *c = weakSelf;
        if (!c || c.generation != generation || c.evaluationSerial != evaluation || !c.evaluating) return;
        c.evaluationSerial++; c.evaluating = NO; c.evaluatingWebView = nil;
        if (c.activeWebView == web) c.activeWebView = nil;
        [c recordProbe:@"官方页面暂未响应，正在重新核对报名状态"]; [c queuePoll:generation];
    });
}
- (void)openOfficial {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"福袋")) {
        [self cancelPending];
        return;
    }
    if (![self contextValid] || !self.lotteryID.length) {
        DyyinLuckyToast(@"当前福袋已变化，请回到直播间查看。"); return;
    }
    [self cancelPending];
    objc_setAssociatedObject(self.fragment,&DyyinLuckyQuietRequestKey,nil,OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (DyyinLiveCanCall(self.fragment, @"openLotteryPage", "v", "")) {
        self.phase = DyyinLuckyManual; self.status = @"请在官方页面参与";
        self.detail = @"已请求打开本场福袋。完成参与条件后，以官方页面状态为准。";
        self.presentationDeadline = CACurrentMediaTime() + 2;
        @try { DyyinLiveCallVoid(self.fragment, @"openLotteryPage"); }
        @catch (__unused NSException *exception) { self.detail = @"打开失败，请点击直播间原有福袋图标。"; }
        [self emit];
    } else DyyinLuckyToast(@"请点击直播间原有福袋图标。");
}
@end
@interface DyyinLuckyHistoryControllerV103 : UITableViewController
@property(nonatomic, copy) NSArray<NSDictionary *> *items;
@end
@implementation DyyinLuckyHistoryControllerV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"最近参与记录"; DyyinStyleController(self);
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 100;
    self.tableView.backgroundColor = DyyinBackground(); self.tableView.showsVerticalScrollIndicator = NO;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain target:self action:@selector(clear)];
    self.navigationItem.rightBarButtonItem.tintColor = DyyinAccent();
    [self reload];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; DyyinStyleController(self); [self reload]; }
- (void)reload {
    NSString *account = DyyinCurrentAccountID() ?: @""; NSMutableArray *records = [NSMutableArray new];
    for (NSDictionary *record in [DyyinLuckyCoordinatorV103 shared].records)
        if ([record[@"account"] isEqual:account]) [records addObject:record];
    self.items = records;
    UILabel *empty = DyyinLuckyLabel(UIFontTextStyleBody, UIColor.secondaryLabelColor);
    empty.textAlignment = NSTextAlignmentCenter; empty.text = @"还没有福袋记录\n\n开启助手并进入直播间后，\n会在这里留下发现、提交和确认进度。";
    self.tableView.backgroundView = self.items.count ? nil : empty; self.navigationItem.rightBarButtonItem.enabled = self.items.count > 0;
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.items.count; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"只显示当前账号最近30天的记录，最多200场。已提交口令或点击参与不代表报名成功；中奖结果请查看官方页面。";
}
- (NSString *)dateText:(NSNumber *)time {
    NSDateFormatter *formatter = [NSDateFormatter new]; formatter.dateFormat = @"MM-dd HH:mm:ss";
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:time.doubleValue]];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *record = self.items[indexPath.row];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = DyyinCardBackground(); cell.textLabel.text = record[@"prize"] ?: @"福袋";
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; cell.textLabel.textColor = UIColor.labelColor;
    cell.textLabel.numberOfLines = 0; cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@\n%@", [self dateText:record[@"updated"]], record[@"roomTitle"] ?: @"直播间", [record[@"confirmed"] boolValue] ? [@"已确认报名 · " stringByAppendingString:record[@"message"] ?: @""] : record[@"message"] ?: @"已记录"];
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.detailTextLabel.numberOfLines = 0; cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.imageView.image = DyyinMenuIcon([record[@"confirmed"] boolValue] ? @"checkmark.seal.fill" : @"gift.fill");
    cell.imageView.tintColor = [record[@"confirmed"] boolValue] ? UIColor.systemGreenColor : DyyinAccent();
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator; return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES]; NSDictionary *record = self.items[indexPath.row];
    UIViewController *detail = [UIViewController new]; detail.title = @"福袋记录"; DyyinStyleController(detail);
    UITextView *text = [UITextView new]; text.translatesAutoresizingMaskIntoConstraints = NO; text.editable = NO;
    text.selectable = YES; text.backgroundColor = DyyinBackground(); text.textColor = UIColor.labelColor;
    text.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody]; text.adjustsFontForContentSizeCategory = YES;
    text.textContainerInset = UIEdgeInsetsMake(22, 18, 28, 18); [detail.view addSubview:text];
    NSMutableString *body = [NSMutableString stringWithFormat:@"%@\n%@\n\n参与条件\n%@\n\n处理进度\n", record[@"prize"] ?: @"福袋", record[@"roomTitle"] ?: @"直播间", [record[@"conditions"] componentsJoinedByString:@"\n"] ?: @"未记录"];
    for (NSDictionary *event in record[@"events"]) [body appendFormat:@"%@  %@\n\n", [self dateText:event[@"time"]], event[@"message"] ?: @""];
    [body appendFormat:@"房间：%@\n福袋：%@\n\n这是历史记录，不会再次发送口令或提交参与。", record[@"room"] ?: @"", record[@"lottery"] ?: @""];
    text.text = body;
    [NSLayoutConstraint activateConstraints:@[[text.topAnchor constraintEqualToAnchor:detail.view.safeAreaLayoutGuide.topAnchor],
        [text.bottomAnchor constraintEqualToAnchor:detail.view.bottomAnchor], [text.leadingAnchor constraintEqualToAnchor:detail.view.leadingAnchor],
        [text.trailingAnchor constraintEqualToAnchor:detail.view.trailingAnchor]]];
    [self.navigationController pushViewController:detail animated:YES];
}
- (void)clear {
    __weak typeof(self) weakSelf = self;
    DyyinConfirm(self, @"清空最近参与记录", @"清空当前账号的福袋记录。正在进行的直播操作和本场去重状态不会改变。", @"清空记录", YES, ^{
        DyyinLuckyCoordinatorV103 *c = [DyyinLuckyCoordinatorV103 shared]; NSString *account = DyyinCurrentAccountID() ?: @"";
        NSIndexSet *indexes = [c.records indexesOfObjectsPassingTest:^BOOL(NSDictionary *obj, NSUInteger idx, BOOL *stop) { return [obj[@"account"] isEqual:account]; }];
        [c.records removeObjectsAtIndexes:indexes]; [DyyinPreferences() setObject:c.records forKey:@"lucky.records"]; [weakSelf reload];
    });
}
@end
static char DyyinLuckyObservationPendingKey;
static char DyyinLuckyObservationTimeKey;
static void DyyinQueueLiveObservation(id component, BOOL isComment, BOOL service) {
    if (!component) return;
    DyyinLiveMain(^{
        if (service) DyyinMarkLiveComponent(component);
        if ([objc_getAssociatedObject(component, &DyyinLuckyObservationPendingKey) boolValue]) return;
        double previous = [objc_getAssociatedObject(component, &DyyinLuckyObservationTimeKey) doubleValue];
        if (!service && CACurrentMediaTime() - previous < 0.2) return;
        objc_setAssociatedObject(component, &DyyinLuckyObservationTimeKey, @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(component, &DyyinLuckyObservationPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak id weakComponent = component;
        dispatch_async(dispatch_get_main_queue(), ^{
            id current = weakComponent; if (!current) return;
            [[DyyinLuckyCoordinatorV103 shared] observeComponent:current comment:isComment service:NO];
            objc_setAssociatedObject(current, &DyyinLuckyObservationPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        });
    });
}
static void DyyinObserveLotteryStore(id store) {
    id fragment = DyyinRead(store, @"reaction");
    if ([fragment isKindOfClass:NSClassFromString(@"IESLiveLotteryFragment")]) DyyinQueueLiveObservation(fragment, NO, NO);
}
static IMP DyyinOrigCommentServiceBind, DyyinOrigCommentServiceSetInjector, DyyinOrigCommentServiceLaunch;
static IMP DyyinOrigCommentServiceRebind, DyyinOrigCommentServiceRoom, DyyinOrigCommentServiceSetRoom, DyyinOrigCommentServiceEnd;
static IMP DyyinOrigCommentSetStore, DyyinOrigCommentStoreReaction, DyyinOrigCommentStoreRoom;
static IMP DyyinOrigCommentStoreSetup, DyyinOrigCommentStoreUpdate, DyyinOrigCommentServiceReady;
static IMP DyyinOrigLoaderMount, DyyinOrigLoaderUnmount;
static void DyyinObserveCommentStore(id store) {
    id fragment = DyyinRead(store, @"reactions");
    if (DyyinLiveCommentCanSend(fragment)) DyyinQueueLiveObservation(fragment, YES, YES);
    if (DyyinLiveCommentCanSend(store)) DyyinQueueLiveObservation(store,YES,YES);
}
static void DyyinCommentStoreSetup(id self, SEL cmd) {
    ((void (*)(id,SEL))DyyinOrigCommentStoreSetup)(self,cmd);
    DyyinLiveMain(^{ DyyinObserveCommentStore(self); });
}
static void DyyinCommentStoreUpdate(id self, SEL cmd, id room) {
    ((void (*)(id,SEL,id))DyyinOrigCommentStoreUpdate)(self,cmd,room);
    DyyinLiveMain(^{ DyyinObserveCommentStore(self); });
}
static void DyyinCommentServiceReady(id self, SEL cmd) {
    ((void (*)(id,SEL))DyyinOrigCommentServiceReady)(self,cmd);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] observeCommentService:self]; });
}
static void DyyinLoaderMount(id self, SEL cmd, id component, long long level) {
    ((void (*)(id,SEL,id,long long))DyyinOrigLoaderMount)(self,cmd,component,level);
    if (!DyyinLiveCommentCanSend(component)) return;
    DyyinLiveMain(^{
        objc_setAssociatedObject(component,&DyyinLuckyComponentRoomKey,nil,OBJC_ASSOCIATION_COPY_NONATOMIC);
        NSString *room = DyyinFragmentRoomID(component) ?: DyyinFragmentRoomID(self);
        if (room.length) objc_setAssociatedObject(component,&DyyinLuckyComponentRoomKey,room,OBJC_ASSOCIATION_COPY_NONATOMIC);
        DyyinQueueLiveObservation(component,YES,YES);
    });
}
static void DyyinLoaderUnmount(id self, SEL cmd, id component, long long level) {
    if (DyyinLiveCommentCanSend(component)) DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] unbindFragment:component comment:YES]; });
    ((void (*)(id,SEL,id,long long))DyyinOrigLoaderUnmount)(self,cmd,component,level);
}
static void DyyinCommentServiceBind(id self, SEL cmd, id injector) {
    ((void (*)(id,SEL,id))DyyinOrigCommentServiceBind)(self,cmd,injector);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] observeCommentService:self]; });
}
static void DyyinCommentServiceSetInjector(id self, SEL cmd, id injector) {
    ((void (*)(id,SEL,id))DyyinOrigCommentServiceSetInjector)(self,cmd,injector);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] observeCommentService:self]; });
}
static void DyyinCommentServiceLaunch(id self, SEL cmd) {
    ((void (*)(id,SEL))DyyinOrigCommentServiceLaunch)(self,cmd);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] observeCommentService:self]; });
}
static void DyyinCommentServiceRebind(id self, SEL cmd) {
    ((void (*)(id,SEL))DyyinOrigCommentServiceRebind)(self,cmd);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] observeCommentService:self]; });
}
static void DyyinCommentServiceRoom(id self, SEL cmd, id room) {
    ((void (*)(id,SEL,id))DyyinOrigCommentServiceRoom)(self,cmd,room);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] observeCommentService:self]; });
}
static void DyyinCommentServiceSetRoom(id self, SEL cmd, id room) {
    ((void (*)(id,SEL,id))DyyinOrigCommentServiceSetRoom)(self,cmd,room);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] observeCommentService:self]; });
}
static void DyyinCommentServiceEnd(id self, SEL cmd) {
    DyyinLiveMain(^{
        DyyinLuckyCoordinatorV103 *c = [DyyinLuckyCoordinatorV103 shared]; NSString *room = DyyinFragmentRoomID(self);
        if (room.length && [c.commentServices objectForKey:room] == self) [c.commentServices removeObjectForKey:room];
        if (c.commentService == self) c.commentService = nil;
        objc_setAssociatedObject(self,&DyyinLuckyComponentRetiredKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
    ((void (*)(id,SEL))DyyinOrigCommentServiceEnd)(self,cmd);
}
static void DyyinCommentSetStore(id self, SEL cmd, id store) {
    ((void (*)(id,SEL,id))DyyinOrigCommentSetStore)(self,cmd,store); DyyinQueueLiveObservation(self, YES, YES);
}
static void DyyinCommentStoreReaction(id self, SEL cmd, id reaction) {
    ((void (*)(id,SEL,id))DyyinOrigCommentStoreReaction)(self,cmd,reaction); DyyinLiveMain(^{ DyyinObserveCommentStore(self); });
}
static void DyyinCommentStoreRoom(id self, SEL cmd, id room) {
    ((void (*)(id,SEL,id))DyyinOrigCommentStoreRoom)(self,cmd,room); DyyinLiveMain(^{ DyyinObserveCommentStore(self); });
}
static IMP DyyinOrigLotteryBind, DyyinOrigCommentBind, DyyinOrigLotteryGet, DyyinOrigLotterySetStore;
static IMP DyyinOrigLotterySetRoom, DyyinOrigCommentSetRoom;
static IMP DyyinOrigStoreSetLottery, DyyinOrigStoreSetReaction, DyyinOrigStoreReceive;
static IMP DyyinOrigFloatingWindow, DyyinOrigFloatingTime, DyyinOrigWrapperSet, DyyinOrigContainerShow, DyyinOrigShortcutAppear;
static void DyyinLotterySetRoom(id self, SEL cmd, id room, id context, id track) {
    ((void (*)(id, SEL, id, id, id))DyyinOrigLotterySetRoom)(self, cmd, room, context, track);
    DyyinQueueLiveObservation(self, NO, YES);
}
static void DyyinCommentSetRoom(id self, SEL cmd, id room, id context, id track) {
    ((void (*)(id, SEL, id, id, id))DyyinOrigCommentSetRoom)(self, cmd, room, context, track);
    DyyinQueueLiveObservation(self, YES, YES);
}
static void DyyinLotteryBind(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinOrigLotteryBind)(self, cmd); DyyinQueueLiveObservation(self, NO, YES);
}
static void DyyinCommentBind(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinOrigCommentBind)(self, cmd); DyyinQueueLiveObservation(self, YES, YES);
}
static id DyyinLotteryGet(id self, SEL cmd) {
    id value = ((id (*)(id, SEL))DyyinOrigLotteryGet)(self, cmd); DyyinQueueLiveObservation(self, NO, NO); return value;
}
static void DyyinLotterySetStore(id self, SEL cmd, id store) {
    ((void (*)(id, SEL, id))DyyinOrigLotterySetStore)(self, cmd, store); DyyinQueueLiveObservation(self, NO, NO);
}
static void DyyinStoreSetLottery(id self, SEL cmd, id lottery) {
    ((void (*)(id, SEL, id))DyyinOrigStoreSetLottery)(self, cmd, lottery); DyyinLiveMain(^{ DyyinObserveLotteryStore(self); });
}
static void DyyinStoreSetReaction(id self, SEL cmd, id reaction) {
    ((void (*)(id, SEL, id))DyyinOrigStoreSetReaction)(self, cmd, reaction); DyyinLiveMain(^{ DyyinObserveLotteryStore(self); });
}
static void DyyinStoreReceive(id self, SEL cmd, id lottery) {
    ((void (*)(id, SEL, id))DyyinOrigStoreReceive)(self, cmd, lottery); DyyinLiveMain(^{ DyyinObserveLotteryStore(self); });
}
static void DyyinShortcutAppear(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinOrigShortcutAppear)(self, cmd);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] discoverVisibleRoom]; });
}
static void DyyinFloatingWindow(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinOrigFloatingWindow)(self, cmd);
    DyyinLiveMain(^{ DyyinObserveLotteryStore(DyyinRead(self, @"store")); });
}
static void DyyinFloatingTime(id self, SEL cmd, long long remaining) {
    ((void (*)(id, SEL, long long))DyyinOrigFloatingTime)(self, cmd, remaining);
    DyyinLiveMain(^{ DyyinCaptureNativeClock(self, remaining); DyyinObserveLotteryStore(DyyinRead(self, @"store")); [[DyyinLuckyCoordinatorV103 shared] nativeClockUpdated:DyyinRead(self, @"store")]; });
}
static void DyyinWrapperSet(id self, SEL cmd, id controller) {
    ((void (*)(id, SEL, id))DyyinOrigWrapperSet)(self, cmd, controller);
    DyyinLiveMain(^{
        if ([controller isKindOfClass:UIViewController.class]) {
            NSString *room = DyyinLiveRoomID(DyyinRead(self, @"roomModel"));
            if (room.length) [[DyyinLuckyCoordinatorV103 shared] enterHost:controller roomID:room];
        }
    });
}
static void DyyinContainerShow(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinOrigContainerShow)(self, cmd);
    DyyinLiveMain(^{
        id controller = DyyinRead(self, @"audienceVC") ?: DyyinRead(self, @"audienceViewController");
        NSString *room = DyyinLiveRoomID(DyyinRead(self, @"roomModel"));
        if ([controller isKindOfClass:UIViewController.class] && room.length) [[DyyinLuckyCoordinatorV103 shared] enterHost:controller roomID:room];
        [[DyyinLuckyCoordinatorV103 shared] discoverVisibleRoom];
    });
}
#pragma mark - Runtime integration
static IMP DyyinOrigLotteryOpen, DyyinOrigLotteryURL, DyyinOrigLotteryRealOpen, DyyinOrigLotteryPanel, DyyinOrigAnnieTransition, DyyinOrigLotteryPortrait;
static IMP DyyinOrigLotteryAuthorization;
static IMP DyyinOrigLotteryItemClick, DyyinOrigLotteryItemDidClick, DyyinOrigLotteryFloatingClick;
static void DyyinLuckyUserAction(id fragment) {
    if (!NSThread.isMainThread) return;
    DyyinLuckyCoordinatorV103 *c = [DyyinLuckyCoordinatorV103 shared];
    if (fragment != c.fragment || !c.openingAuthorized) [c userOpenedLottery:fragment];
}
static void DyyinLotteryOpen(id fragment, SEL cmd) {
    DyyinLuckyUserAction(fragment);
    ((void (*)(id,SEL))DyyinOrigLotteryOpen)(fragment,cmd);
}
static void DyyinLotteryItemClick(id fragment, SEL cmd) {
    DyyinLuckyUserAction(fragment); ((void (*)(id,SEL))DyyinOrigLotteryItemClick)(fragment,cmd);
}
static void DyyinLotteryItemDidClick(id fragment, SEL cmd) {
    DyyinLuckyUserAction(fragment); ((void (*)(id,SEL))DyyinOrigLotteryItemDidClick)(fragment,cmd);
}
static void DyyinLotteryFloatingClick(id fragment, SEL cmd, id sender) {
    DyyinLuckyUserAction(fragment); ((void (*)(id,SEL,id))DyyinOrigLotteryFloatingClick)(fragment,cmd,sender);
}
static void DyyinLotteryAuthorization(id fragment, SEL cmd, id params) {
    id request = [params isKindOfClass:NSDictionary.class] ? [params mutableCopy] : params;
    if ([request isKindOfClass:NSDictionary.class])
        objc_setAssociatedObject(request,&DyyinLuckyAuthorizationKey,
            objc_getAssociatedObject(fragment,&DyyinLuckyQuietRequestKey) ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
    ((void (*)(id,SEL,id))DyyinOrigLotteryAuthorization)(fragment,cmd,request);
}
static void DyyinLuckyRoute(id fragment, SEL cmd, id argument, IMP original) {
    NSString *authorization = cmd == NSSelectorFromString(@"p_realOpenLotteryPanelWithParams:") ?
        objc_getAssociatedObject(argument,&DyyinLuckyAuthorizationKey) : nil;
    NSString *token = authorization ?: objc_getAssociatedObject(fragment,&DyyinLuckyQuietRequestKey);
    if (!token.length) { ((void (*)(id,SEL,id))original)(fragment,cmd,argument); return; }
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([token isEqual:objc_getAssociatedObject(fragment,&DyyinLuckyQuietRequestKey)]) DyyinLuckyRoute(fragment,cmd,argument,original);
        }); return;
    }
    DyyinLuckyCoordinatorV103 *c = [DyyinLuckyCoordinatorV103 shared];
    if (DyyinLuckyRoutePolicy(YES, fragment == c.fragment && [token isEqual:c.quietToken],
        [c quietRequestValid], c.quietController != nil) != DyyinLuckyRouteQuiet) return;
    BOOL creating = c.quietCreating; NSString *previous = DyyinLuckyRouteToken;
    c.quietCreating = YES; DyyinLuckyRouteToken = token;
    @try { ((void (*)(id,SEL,id))original)(fragment,cmd,argument); }
    @finally { c.quietCreating = creating; DyyinLuckyRouteToken = previous; }
}
static void DyyinLotteryRealOpen(id fragment, SEL cmd, id params) {
    DyyinLuckyRoute(fragment,cmd,params,DyyinOrigLotteryRealOpen);
}
static void DyyinLotteryURL(id fragment, SEL cmd, id url) {
    DyyinLuckyRoute(fragment,cmd,url,DyyinOrigLotteryURL);
}
static void DyyinLotteryPortrait(id router, SEL cmd, void (^completion)(BOOL)) {
    NSString *token = NSThread.isMainThread ? DyyinLuckyRouteToken : nil;
    if (!token.length || !completion) {
        ((void (*)(id,SEL,id))DyyinOrigLotteryPortrait)(router,cmd,completion); return;
    }
    void (^scoped)(BOOL) = ^(BOOL finished) {
        DyyinLiveMain(^{
            DyyinLuckyCoordinatorV103 *c = [DyyinLuckyCoordinatorV103 shared];
            if (DyyinLuckyRoutePolicy(YES,[token isEqual:c.quietToken],[c quietRequestValid],c.quietController != nil) != DyyinLuckyRouteQuiet) return;
            BOOL creating = c.quietCreating; NSString *previous = DyyinLuckyRouteToken;
            c.quietCreating = YES; DyyinLuckyRouteToken = token;
            @try { completion(finished); }
            @finally { c.quietCreating = creating; DyyinLuckyRouteToken = previous; }
        });
    };
    ((void (*)(id,SEL,id))DyyinOrigLotteryPortrait)(router,cmd,scoped);
}
static void DyyinAnnieTransition(id router, SEL cmd, id schema, id controller, id fromVC, id context, id completion, id __autoreleasing *error) {
    if (!NSThread.isMainThread || !DyyinLuckyRouteToken.length) {
        ((void (*)(id,SEL,id,id,id,id,id,id __autoreleasing *))DyyinOrigAnnieTransition)(router,cmd,schema,controller,fromVC,context,completion,error);
        return;
    }
    DyyinLuckyCoordinatorV103 *c = [DyyinLuckyCoordinatorV103 shared];
    NSString *token = DyyinLuckyRouteToken; NSUInteger generation = c.generation;
    BOOL attached = NO;
    if (DyyinLuckyRoutePolicy(YES, [token isEqual:c.quietToken], [c quietRequestValid],
        c.quietController != nil) == DyyinLuckyRouteQuiet) {
        @try { attached = [c attachQuietController:controller router:router schema:schema context:context completion:completion]; }
        @catch (__unused NSException *exception) { attached = NO; }
    }
    if (!attached) {
        if (error) *error = [NSError errorWithDomain:@"com.dyyin.lottery" code:1
            userInfo:@{NSLocalizedDescriptionKey:@"本场静默报名容器未就绪"}];
        if (generation == c.generation && [token isEqual:c.quietToken]) {
            [c recordProbe:@"本场静默容器未完成挂载，已停止报名"];
            [c finishUnconfirmed];
        }
    }
}
static void DyyinLotteryPanel(id fragment, SEL cmd, id panel) {
    NSString *token = objc_getAssociatedObject(fragment,&DyyinLuckyQuietRequestKey);
    if (NSThread.isMainThread && token.length && panel) {
        DyyinLuckyCoordinatorV103 *c = [DyyinLuckyCoordinatorV103 shared];
        if (fragment != c.fragment || ![token isEqual:c.quietToken] || ![c quietRequestValid]) return;
    }
    ((void (*)(id,SEL,id))DyyinOrigLotteryPanel)(fragment,cmd,panel);
    if (!NSThread.isMainThread || !panel) return;
    DyyinLuckyCoordinatorV103 *c = [DyyinLuckyCoordinatorV103 shared];
    if (fragment == c.fragment && c.quietToken.length) [c captureQuietPanel:panel];
}
static IMP DyyinOrigWebFinished, DyyinOrigWebStarted, DyyinOrigWebAttached;
static void DyyinLuckyWebAttached(id web, SEL cmd) {
    ((void (*)(id,SEL))DyyinOrigWebAttached)(web,cmd);
    if (DyyinBool(@"lucky.enabled")) DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] webAppeared:web]; });
}
static void DyyinLuckyWebFinished(id owner, SEL cmd, WKWebView *web, id navigation) {
    ((void (*)(id, SEL, id, id))DyyinOrigWebFinished)(owner, cmd, web, navigation);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] webReady:web]; });
}
static void DyyinLuckyWebStarted(id owner, SEL cmd, WKWebView *web, id navigation) {
    ((void (*)(id, SEL, id, id))DyyinOrigWebStarted)(owner, cmd, web, navigation);
    if ([web isKindOfClass:WKWebView.class]) objc_setAssociatedObject(web, &DyyinLuckyWebReadyKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static IMP DyyinOrigLotteryMount, DyyinOrigLotteryAppear, DyyinOrigLotteryUnmount, DyyinOrigLotteryDisappear;
static IMP DyyinOrigCommentMount, DyyinOrigCommentUnmount;
static IMP DyyinOrigLotteryStart, DyyinOrigLotteryEnd, DyyinOrigParticipation;
static IMP DyyinOrigAudienceAppear, DyyinOrigAudienceEnter, DyyinOrigAudienceLeave, DyyinOrigAudienceResign, DyyinOrigAudienceActive;

static void DyyinLotteryMount(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinOrigLotteryMount)(self, cmd);
    DyyinQueueLiveObservation(self, NO, YES);
}
static void DyyinLotteryAppear(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinOrigLotteryAppear)(self, cmd);
    DyyinQueueLiveObservation(self, NO, NO);
}
static void DyyinLotteryUnmount(id self, SEL cmd) {
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] unbindFragment:self comment:NO]; });
    ((void (*)(id, SEL))DyyinOrigLotteryUnmount)(self, cmd);
}
static void DyyinLotteryDisappear(id self, SEL cmd) {
    DyyinLiveMain(^{ DyyinLuckyCoordinatorV103 *c = [DyyinLuckyCoordinatorV103 shared]; if (c.fragment == self) [c suspendHost:c.host]; });
    ((void (*)(id, SEL))DyyinOrigLotteryDisappear)(self, cmd);
}
static void DyyinCommentMount(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinOrigCommentMount)(self, cmd);
    DyyinQueueLiveObservation(self, YES, YES);
}
static void DyyinCommentUnmount(id self, SEL cmd) {
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] unbindFragment:self comment:YES]; });
    ((void (*)(id, SEL))DyyinOrigCommentUnmount)(self, cmd);
}
static void DyyinLotteryStart(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinOrigLotteryStart)(self, cmd);
    DyyinQueueLiveObservation(self, NO, NO);
}
static void DyyinLotteryEnd(id self, SEL cmd, long long result) {
    NSString *ended=DyyinLotteryID(DyyinRead(DyyinRead(self,@"store"),@"currentLottery"));
    ((void (*)(id, SEL, long long))DyyinOrigLotteryEnd)(self, cmd, result);
    DyyinLiveMain(^{
        DyyinLuckyCoordinatorV103 *c=[DyyinLuckyCoordinatorV103 shared];
        if (ended.length && [ended isEqual:c.lotteryID]) [c lotteryEnded:self];
    });
}
static void DyyinParticipation(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinOrigParticipation)(self, cmd);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] participationChanged:self]; });
}

static void DyyinAudienceAppear(id self, SEL cmd, BOOL animated) {
    ((void (*)(id, SEL, BOOL))DyyinOrigAudienceAppear)(self, cmd, animated);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] enterHost:self]; });
}
static void DyyinAudienceEnter(id self, SEL cmd, id room) {
    ((void (*)(id, SEL, id))DyyinOrigAudienceEnter)(self, cmd, room);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] enterHost:self]; });
}
static void DyyinAudienceLeave(id self, SEL cmd) {
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] leaveHost:self]; });
    ((void (*)(id, SEL))DyyinOrigAudienceLeave)(self, cmd);
}
static void DyyinAudienceResign(id self, SEL cmd, id room) {
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] suspendHost:self]; });
    ((void (*)(id, SEL, id))DyyinOrigAudienceResign)(self, cmd, room);
}
static void DyyinAudienceActive(id self, SEL cmd, id room) {
    ((void (*)(id, SEL, id))DyyinOrigAudienceActive)(self, cmd, room);
    DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] enterHost:self]; });
}
static void DyyinLiveInstall(NSString *className, NSString *selector, const char *arguments, IMP replacement, IMP *original) {
    if (*original) return;
    Class cls = NSClassFromString(className); SEL sel = NSSelectorFromString(selector);
    BOOL valid = DyyinLiveSignature(cls, sel, "v", arguments);
    BOOL installed = valid && DyyinHook(cls, sel, replacement, original);
    DyyinRecordHook([NSString stringWithFormat:@"福袋 / %@.%@", className, selector], installed);
}
void DyyinInstallLuckyBagHooks(void) {
    DyyinLiveMain(^{
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"openLotteryPage", "", (IMP)DyyinLotteryOpen, &DyyinOrigLotteryOpen);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"p_checkAuthorizationAndShowLotteryPanelWithParams:", "@", (IMP)DyyinLotteryAuthorization, &DyyinOrigLotteryAuthorization);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"p_realOpenLotteryPanelWithParams:", "@", (IMP)DyyinLotteryRealOpen, &DyyinOrigLotteryRealOpen);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"p_openWebViewWithUrl:", "@", (IMP)DyyinLotteryURL, &DyyinOrigLotteryURL);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"setHybridLotteryPanel:", "@", (IMP)DyyinLotteryPanel, &DyyinOrigLotteryPanel);
        DyyinLiveInstall(@"AnnieLiveBizRouter", @"makeTransitionForSchema:controller:fromVC:context:completion:error:", "@@@@@^", (IMP)DyyinAnnieTransition, &DyyinOrigAnnieTransition);
        DyyinLiveInstall(@"IESLiveInternalRouterImpl", @"forceUpdateToPortraitWithCompletion:", "@", (IMP)DyyinLotteryPortrait, &DyyinOrigLotteryPortrait);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"lotteryItemClick", "", (IMP)DyyinLotteryItemClick, &DyyinOrigLotteryItemClick);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"lotteryItemDidClick", "", (IMP)DyyinLotteryItemDidClick, &DyyinOrigLotteryItemDidClick);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"lotteryFloatingViewClicked:", "@", (IMP)DyyinLotteryFloatingClick, &DyyinOrigLotteryFloatingClick);
        DyyinLuckyQuietHooksReady = DyyinOrigLotteryOpen && DyyinOrigLotteryAuthorization && DyyinOrigLotteryRealOpen && DyyinOrigLotteryURL && DyyinOrigLotteryPanel && DyyinOrigAnnieTransition && DyyinOrigLotteryPortrait &&
            DyyinOrigLotteryItemClick && DyyinOrigLotteryItemDidClick && DyyinOrigLotteryFloatingClick &&
            DyyinLiveSignature(NSClassFromString(@"AnnieLiveBizRouter"),NSSelectorFromString(@"_addChildViewController:fromVC:targetView:animated:context:completion:"),"v","@@@B@@") &&
            DyyinLiveSignature(NSClassFromString(@"AnnieLiveBizRouter"),NSSelectorFromString(@"getQueryItemsWithSchema:"),"@","@");
        DyyinLiveInstall(@"IESWKWebView", @"didMoveToWindow", "", (IMP)DyyinLuckyWebAttached, &DyyinOrigWebAttached);
        DyyinLiveInstall(@"IESWKWebView", @"webView:didFinishNavigation:", "@@", (IMP)DyyinLuckyWebFinished, &DyyinOrigWebFinished);
        DyyinLiveInstall(@"IESWKWebView", @"webView:didStartProvisionalNavigation:", "@@", (IMP)DyyinLuckyWebStarted, &DyyinOrigWebStarted);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"componentMount", "", (IMP)DyyinLotteryMount, &DyyinOrigLotteryMount);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"componentDidAppear", "", (IMP)DyyinLotteryAppear, &DyyinOrigLotteryAppear);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"componentUnmount", "", (IMP)DyyinLotteryUnmount, &DyyinOrigLotteryUnmount);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"componentDidDisappear", "", (IMP)DyyinLotteryDisappear, &DyyinOrigLotteryDisappear);
        DyyinLiveInstall(@"HTSLiveCommentFragment", @"componentMount", "", (IMP)DyyinCommentMount, &DyyinOrigCommentMount);
        DyyinLiveInstall(@"HTSLiveCommentFragment", @"componentUnmount", "", (IMP)DyyinCommentUnmount, &DyyinOrigCommentUnmount);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"receivedLotteryStart", "", (IMP)DyyinLotteryStart, &DyyinOrigLotteryStart);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"receivedLotteryEndForResult:", "q", (IMP)DyyinLotteryEnd, &DyyinOrigLotteryEnd);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"userParticipateStateChange", "", (IMP)DyyinParticipation, &DyyinOrigParticipation);
        DyyinLiveInstall(@"IESLiveAudienceViewController", @"viewDidAppear:", "B", (IMP)DyyinAudienceAppear, &DyyinOrigAudienceAppear);
        DyyinLiveInstall(@"IESLiveAudienceViewController", @"didEnterRoom:", "@", (IMP)DyyinAudienceEnter, &DyyinOrigAudienceEnter);
        DyyinLiveInstall(@"IESLiveAudienceViewController", @"onStartLeaveRoomAnimation", "", (IMP)DyyinAudienceLeave, &DyyinOrigAudienceLeave);
        DyyinLiveInstall(@"IESLiveAudienceViewController", @"roomWillResignActive:", "@", (IMP)DyyinAudienceResign, &DyyinOrigAudienceResign);
        DyyinLiveInstall(@"IESLiveAudienceViewController", @"roomDidBecomeActive:", "@", (IMP)DyyinAudienceActive, &DyyinOrigAudienceActive);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"setRoom:componentContext:trackContext:", "@@@", (IMP)DyyinLotterySetRoom, &DyyinOrigLotterySetRoom);
        DyyinLiveInstall(@"HTSLiveCommentFragment", @"setRoom:componentContext:trackContext:", "@@@", (IMP)DyyinCommentSetRoom, &DyyinOrigCommentSetRoom);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"componentBindService", "", (IMP)DyyinLotteryBind, &DyyinOrigLotteryBind);
        DyyinLiveInstall(@"HTSLiveCommentFragment", @"componentBindService", "", (IMP)DyyinCommentBind, &DyyinOrigCommentBind);
        DyyinLiveInstall(@"IESLiveLotteryFragment", @"setStore:", "@", (IMP)DyyinLotterySetStore, &DyyinOrigLotterySetStore);
        DyyinLiveInstall(@"IESLiveLotteryStore", @"setCurrentLottery:", "@", (IMP)DyyinStoreSetLottery, &DyyinOrigStoreSetLottery);
        DyyinLiveInstall(@"IESLiveLotteryStore", @"setReaction:", "@", (IMP)DyyinStoreSetReaction, &DyyinOrigStoreSetReaction);
        DyyinLiveInstall(@"IESLiveLotteryStore", @"p_receiveLotteryModel:", "@", (IMP)DyyinStoreReceive, &DyyinOrigStoreReceive);
        DyyinLiveInstall(@"IESLiveShortTouchItem", @"didAppear", "", (IMP)DyyinShortcutAppear, &DyyinOrigShortcutAppear);
        DyyinLiveInstall(@"IESLiveLotteryFloatingView", @"didMoveToWindow", "", (IMP)DyyinFloatingWindow, &DyyinOrigFloatingWindow);
        DyyinLiveInstall(@"IESLiveLotteryFloatingView", @"updateTime:", "q", (IMP)DyyinFloatingTime, &DyyinOrigFloatingTime);
        DyyinLiveInstall(@"AWELiveAudienceViewController", @"setAudienceViewController:", "@", (IMP)DyyinWrapperSet, &DyyinOrigWrapperSet);
        DyyinLiveInstall(@"AWELiveAudienceContainerController", @"alreadyShowAudience", "", (IMP)DyyinContainerShow, &DyyinOrigContainerShow);
        if (!DyyinOrigLotteryGet) {
            Class cls = NSClassFromString(@"IESLiveLotteryFragment"); SEL selector = NSSelectorFromString(@"getCurrentLottery");
            BOOL installed = DyyinLiveSignature(cls, selector, "@", "") && DyyinHook(cls, selector, (IMP)DyyinLotteryGet, &DyyinOrigLotteryGet);
            DyyinRecordHook(@"福袋 / IESLiveLotteryFragment.getCurrentLottery", installed);
        }
        DyyinLiveInstall(@"IESLiveCommentServiceImpl", @"bindInjector:", "@", (IMP)DyyinCommentServiceBind, &DyyinOrigCommentServiceBind);
        DyyinLiveInstall(@"IESLiveCommentServiceImpl", @"setInjector:", "@", (IMP)DyyinCommentServiceSetInjector, &DyyinOrigCommentServiceSetInjector);
        DyyinLiveInstall(@"IESLiveCommentServiceImpl", @"serviceDidLaunch", "", (IMP)DyyinCommentServiceLaunch, &DyyinOrigCommentServiceLaunch);
        DyyinLiveInstall(@"IESLiveCommentServiceImpl", @"injectorReady", "", (IMP)DyyinCommentServiceReady, &DyyinOrigCommentServiceReady);
        DyyinLiveInstall(@"IESLiveCommentServiceImpl", @"serviceDidReBind", "", (IMP)DyyinCommentServiceRebind, &DyyinOrigCommentServiceRebind);
        DyyinLiveInstall(@"IESLiveCommentServiceImpl", @"serviceRoomDataReady:", "@", (IMP)DyyinCommentServiceRoom, &DyyinOrigCommentServiceRoom);
        DyyinLiveInstall(@"IESLiveCommentServiceImpl", @"setRoom:", "@", (IMP)DyyinCommentServiceSetRoom, &DyyinOrigCommentServiceSetRoom);
        DyyinLiveInstall(@"IESLiveCommentServiceImpl", @"serviceUninstall", "", (IMP)DyyinCommentServiceEnd, &DyyinOrigCommentServiceEnd);
        DyyinLiveInstall(@"HTSLiveCommentFragment", @"setStore:", "@", (IMP)DyyinCommentSetStore, &DyyinOrigCommentSetStore);
        DyyinLiveInstall(@"HTSLiveCommentStore", @"setReactions:", "@", (IMP)DyyinCommentStoreReaction, &DyyinOrigCommentStoreReaction);
        DyyinLiveInstall(@"HTSLiveCommentStore", @"setRoomModel:", "@", (IMP)DyyinCommentStoreRoom, &DyyinOrigCommentStoreRoom);
        DyyinLiveInstall(@"HTSLiveCommentStore", @"setup", "", (IMP)DyyinCommentStoreSetup, &DyyinOrigCommentStoreSetup);
        DyyinLiveInstall(@"HTSLiveCommentStore", @"didUpdateRoom:", "@", (IMP)DyyinCommentStoreUpdate, &DyyinOrigCommentStoreUpdate);
        DyyinLiveInstall(@"IESLiveComponentBootLoader", @"callComponentMount:level:", "@q", (IMP)DyyinLoaderMount, &DyyinOrigLoaderMount);
        DyyinLiveInstall(@"IESLiveComponentBootLoader", @"callComponentUnmount:level:", "@q", (IMP)DyyinLoaderUnmount, &DyyinOrigLoaderUnmount);
        (void)[DyyinLuckyCoordinatorV103 shared];
    });
}
void DyyinLuckyPreferencesChanged(void) { DyyinLiveMain(^{ [[DyyinLuckyCoordinatorV103 shared] preferencesChanged]; }); }
NSString *DyyinLuckyStatusSummary(void) {
    if (!DyyinBool(@"lucky.enabled")) return @"未开启";
    __block NSString *value;
    if (NSThread.isMainThread) value = [DyyinLuckyCoordinatorV103 shared].status;
    else dispatch_sync(dispatch_get_main_queue(), ^{ value = [DyyinLuckyCoordinatorV103 shared].status; });
    return value ?: @"等待进入直播间";
}
void DyyinPresentLuckyPanel(UIViewController *source) {
    DyyinLiveMain(^{ DyyinLuckyCoordinatorV103 *c = [DyyinLuckyCoordinatorV103 shared]; [c discoverVisibleRoom];
        if ([c contextValid] && DyyinLiveSameHierarchy(source, c.host)) [c presentFrom:c.host];
        else DyyinLuckyToast(@"请在直播间打开福袋助手"); });
}
void DyyinPresentLuckyHistory(UIViewController *source) {
    DyyinLiveMain(^{ DyyinPresentController(source, [DyyinLuckyHistoryControllerV103 new]); });
}
