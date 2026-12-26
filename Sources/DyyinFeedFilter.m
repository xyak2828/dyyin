// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFeedFilter.h"
#import "DyyinCore.h"
#import "DyyinAccountScope.h"
#import "DyyinFeedFilterPolicy.h"
#import "DyyinPlaybackPolicy.h"

static BOOL DyyinFeedEnabled;
static NSMutableSet *DyyinFeedHooks;
static NSMutableOrderedSet *DyyinFeedSeen;
@class DyyinFeedFilterStateV103;
static NSString *DyyinFeedText(id value);
static BOOL DyyinFeedContext(UIViewController *controller);
static void DyyinSeenHistoryScheduleMark(UIViewController *owner, DyyinFeedFilterStateV103 *state,
                                        NSUInteger generation, id model, NSString *identifier,
                                        NSString *account);
static NSHashTable *DyyinFeedOwners;
static NSHashTable *DyyinFeedAdTags;
static NSTimeInterval DyyinFeedLastSkip;
static unsigned DyyinFeedRecentSkips;
static char DyyinFeedStateKey;
static _Thread_local DyyinPlaybackFrame *DyyinFeedStack;

static NSString *DyyinSeenHistoryKey(NSString *account) {
    return [@"feed.seen.history." stringByAppendingString:account.length ? account : @"guest"];
}

static NSString *DyyinFeedAccountScope(void) {
    return DyyinCurrentAccountID() ?: @"";
}

@interface DyyinSeenRecordV103 : NSObject
@property(nonatomic,strong) NSMutableOrderedSet *items;
@property(nonatomic,copy) NSSet *snapshot;
@property(nonatomic) BOOL ready,savePending;
@end
@implementation DyyinSeenRecordV103 @end
static NSObject *DyyinSeenLock(void) {
    static NSObject *lock; static dispatch_once_t once; dispatch_once(&once,^{ lock=[NSObject new]; }); return lock;
}
static dispatch_queue_t DyyinSeenQueue(void) {
    static dispatch_queue_t queue; static dispatch_once_t once;
    dispatch_once(&once,^{ queue=dispatch_queue_create("com.dyyin.seen-history",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0)); }); return queue;
}
static DyyinSeenRecordV103 *DyyinSeenRecordForAccount(NSString *account) {
    if (!account.length) return nil;
    static NSMutableDictionary *records;
    @synchronized (DyyinSeenLock()) {
        if (!records) records=[NSMutableDictionary new];
        DyyinSeenRecordV103 *record=records[account];
        if (record) return record;
        if (records.count>=8) [records removeObjectForKey:records.allKeys.firstObject];
        record=[DyyinSeenRecordV103 new]; record.items=[NSMutableOrderedSet new]; record.snapshot=[NSSet set]; records[account]=record;
        dispatch_async(DyyinSeenQueue(),^{
            id saved=[DyyinPreferences() objectForKey:DyyinSeenHistoryKey(account)];
            NSMutableOrderedSet *loaded=[NSMutableOrderedSet new];
            if ([saved isKindOfClass:NSArray.class]) {
                NSUInteger first=[saved count]>5000 ? [saved count]-5000 : 0;
                for (NSUInteger i=first;i<[saved count];i++) {
                    id value=saved[i]; if ([value isKindOfClass:NSString.class] && [value length] && [value length]<=128) [loaded addObject:value];
                }
            }
            @synchronized (DyyinSeenLock()) {
                [loaded addObjectsFromArray:record.items.array];
                while (loaded.count>5000) [loaded removeObjectAtIndex:0];
                record.items=loaded; record.snapshot=[NSSet setWithArray:loaded.array]; record.ready=YES;
            }
        });
        return record;
    }
}
static void DyyinSeenHistoryMark(NSString *identifier,NSString *account) {
    if (!identifier.length || identifier.length>128 || !account.length) return;
    DyyinSeenRecordV103 *record=DyyinSeenRecordForAccount(account);
    dispatch_async(DyyinSeenQueue(),^{
        @synchronized (DyyinSeenLock()) {
            if ([record.items containsObject:identifier]) return;
            [record.items addObject:identifier];
            if (record.items.count>5000) [record.items removeObjectAtIndex:0];
            record.snapshot=[NSSet setWithArray:record.items.array];
            if (record.savePending) return;
            record.savePending=YES;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),DyyinSeenQueue(),^{
            NSArray *items;
            @synchronized (DyyinSeenLock()) { items=record.items.array; record.savePending=NO; }
            [DyyinPreferences() setObject:items forKey:DyyinSeenHistoryKey(account)];
        });
    });
}
static id DyyinSeenHistoryFilter(id value) {
    if (!DyyinBool(@"feed.seen.enabled") || ![value isKindOfClass:NSArray.class] || [value count]>512) return value;
    DyyinSeenRecordV103 *record=DyyinSeenRecordForAccount(DyyinFeedAccountScope());
    if (!record) return value;
    NSSet *seen;
    @synchronized (DyyinSeenLock()) { if (!record.ready) return value; seen=record.snapshot; }
    if (!seen.count) return value;

        NSMutableArray *result=[NSMutableArray arrayWithCapacity:[value count]];
        for (id model in value) {
            NSString *identifier=DyyinFeedText(DyyinRead(model,@"itemID"));
            if (!identifier.length || ![seen containsObject:identifier]) [result addObject:model];
        }

        if (!result.count || result.count==[value count]) return value;
        return result;

}

@interface DyyinFeedFilterStateV103 : NSObject
@property(nonatomic) NSUInteger generation;
@end
@implementation DyyinFeedFilterStateV103 @end

static void DyyinSeenHistoryScheduleMark(UIViewController *owner, DyyinFeedFilterStateV103 *state,
                                        NSUInteger generation, id model, NSString *identifier,
                                        NSString *account) {
    if (!model || !identifier.length || !account.length) return;
    NSUInteger accountGeneration=DyyinAccountScopeGeneration();
    __weak UIViewController *weakOwner=owner;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,700*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        UIViewController *controller=weakOwner;
        if (!DyyinBool(@"feed.seen.enabled") || !controller || state.generation!=generation ||
            !DyyinAccountScopeMatches(account,accountGeneration) || DyyinRead(controller,@"currentAweme")!=model ||
            !DyyinFeedContext(controller)) return;
        NSString *scene=DyyinFeedText(DyyinRead(controller,@"currentReferString"));
        if (!scene.length) scene=DyyinFeedText(DyyinRead(controller,@"referString"));
        if ([scene isEqual:@"homepage_hot"]) DyyinSeenHistoryMark(identifier,account);
    });
}

static NSString *DyyinFeedText(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static BOOL DyyinFeedBool(id object, NSString *key) {
    id value = DyyinRead(object,key);
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}
static BOOL DyyinFeedPositive(id object, NSString *key) {
    id value = DyyinRead(object,key);
    return [value respondsToSelector:@selector(longLongValue)] && [value longLongValue] > 0;
}
static BOOL DyyinFeedSignature(Class cls, SEL selector, const char *arguments) {
    Method method = class_getInstanceMethod(cls,selector);
    if (!method || method_getNumberOfArguments(method) != strlen(arguments)+2) return NO;
    char type[64]; method_getReturnType(method,type,sizeof(type)); if (type[0] != 'v') return NO;
    for (unsigned i=0; arguments[i]; i++) {
        method_getArgumentType(method,i+2,type,sizeof(type));
        if (arguments[i]=='B' ? (type[0]!='B' && type[0]!='c') : type[0]!=arguments[i]) return NO;
    }
    return YES;
}
static BOOL DyyinFeedInstallSeenHistoryHook(NSString *selectorName, BOOL refresh) {
    NSString *className=@"AWEHotListDataController";
    NSString *key=[NSString stringWithFormat:@"%@/%@",className,selectorName];
    if ([DyyinFeedHooks containsObject:key]) return YES;
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(selectorName);
    Method method=class_getInstanceMethod(cls,selector);
    NSUInteger expected=refresh ? 5 : 4;
    if (!method || method_getNumberOfArguments(method)!=expected) return NO;
    char type[64]; method_getReturnType(method,type,sizeof(type)); if (type[0]!='@') return NO;
    method_getArgumentType(method,2,type,sizeof(type)); if (type[0]!='@') return NO;
    if (refresh) {
        method_getArgumentType(method,3,type,sizeof(type)); if (type[0]!='B' && type[0]!='c') return NO;
        method_getArgumentType(method,4,type,sizeof(type)); if (type[0]!='@') return NO;
    } else {
        method_getArgumentType(method,3,type,sizeof(type)); if (type[0]!='@') return NO;
    }
    __block IMP original=NULL;
    IMP replacement=refresh ? imp_implementationWithBlock(^id(id owner,id array,BOOL clean,id requestID) {
        return ((id (*)(id,SEL,id,BOOL,id))original)(owner,selector,DyyinSeenHistoryFilter(array),clean,requestID);
    }) : imp_implementationWithBlock(^id(id owner,id array,id requestID) {
        return ((id (*)(id,SEL,id,id))original)(owner,selector,DyyinSeenHistoryFilter(array),requestID);
    });
    BOOL installed=DyyinHook(cls,selector,replacement,&original);
    if (installed) [DyyinFeedHooks addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"抖音功能优化 看过作品记录 / " stringByAppendingString:key],installed);
    return installed;
}
static BOOL DyyinFeedSameModel(id left, id right) {
    if (!left || !right) return NO;
    if (left == right) return YES;
    NSString *identifier = DyyinFeedText(DyyinRead(left,@"itemID"));
    return identifier.length && [identifier isEqual:DyyinFeedText(DyyinRead(right,@"itemID"))];
}
static BOOL DyyinFeedViewVisible(UIView *view, UIView *root) {
    if (![view isKindOfClass:UIView.class] || !view.window || view.window != root.window || ![view isDescendantOfView:root]) return NO;
    CGRect visible = CGRectIntersection([view convertRect:view.bounds toView:view.window],view.window.bounds);
    visible = CGRectIntersection(visible,[root convertRect:root.bounds toView:view.window]);
    if (CGRectIsEmpty(visible) || CGRectIsNull(visible)) return NO;
    CGFloat opacity = 1;
    for (UIView *parent=view; parent; parent=parent.superview) {
        opacity *= parent.alpha;
        if (parent.hidden || opacity < 0.02) return NO;
        if (parent.clipsToBounds) visible = CGRectIntersection(visible,[parent convertRect:parent.bounds toView:view.window]);
        if (CGRectIsEmpty(visible) || CGRectIsNull(visible)) return NO;
    }
    return YES;
}
static BOOL DyyinFeedVisibleAdTag(UIViewController *controller, id model) {
    for (id component in DyyinFeedAdTags.allObjects) {
        if (!DyyinFeedSameModel(DyyinRead(component,@"model"),model)) continue;
        UIImageView *image = DyyinRead(component,@"adTagImageView");
        if ([image isKindOfClass:UIImageView.class] && image.image && DyyinFeedViewVisible(image,controller.view)) return YES;
    }
    Class tagClass = NSClassFromString(@"AWEAdTagView");
    if (!tagClass) return NO;
    NSMutableArray<UIView *> *pending = [NSMutableArray array];
    UIView *cell = DyyinRead(controller,@"currentCell");
    if ([cell isKindOfClass:UITableViewCell.class] && DyyinFeedViewVisible(cell,controller.view)) [pending addObject:cell];
    UIViewController *interaction = DyyinRead(controller,@"currentInteractionController");
    if ([interaction isKindOfClass:UIViewController.class] && interaction.isViewLoaded &&
        DyyinFeedSameModel(DyyinRead(interaction,@"model"),model) && DyyinFeedViewVisible(interaction.view,controller.view) &&
        (!pending.count || ![interaction.view isDescendantOfView:cell])) [pending addObject:interaction.view];
    for (unsigned scanned=0; pending.count && scanned<256; scanned++) {
        UIView *view = pending.lastObject; [pending removeLastObject];
        if (view.hidden || view.alpha < 0.02) continue;
        if ([view isKindOfClass:tagClass] && [view isKindOfClass:UILabel.class] && DyyinFeedViewVisible(view,controller.view)) {
            NSString *label = ((UILabel *)view).text ?: ((UILabel *)view).attributedText.string;
            if (label.length && label.length <= 16 && ([label containsString:@"广告"] || [label containsString:@"推广"] || [label containsString:@"赞助"])) return YES;
        }
        for (UIView *child in view.subviews) { if (pending.count >= 256) break; [pending addObject:child]; }
    }
    return NO;
}
static BOOL DyyinFeedCommerceAnchor(id anchor) {
    return DyyinFeedBool(anchor,@"isCommerceIntention") || DyyinFeedBool(anchor,@"isAdLifePromote");
}
static NSString *DyyinFeedDescription(id model) {
    NSString *text = DyyinFeedText(DyyinRead(model,@"descriptionString"));
    if (!text.length) text = DyyinFeedText(DyyinRead(model,@"optimizeTitleDescriptionString"));
    if (text.length > 4096) return @"";
    text = [text stringByFoldingWithOptions:NSWidthInsensitiveSearch locale:nil];
    return [[text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
static int DyyinFeedReason(UIViewController *controller, id model) {
    Class cls = NSClassFromString(@"AWEAwemeModel");
    if (!cls || ![model isKindOfClass:cls] || DyyinRead(model,@"liveStreamURL")) return DyyinFeedKeep;
    id author = DyyinRead(model,@"author"); NSString *userID = DyyinFeedText(DyyinRead(author,@"userID"));
    BOOL protectedPost = DyyinFeedPositive(author,@"followStatus") || DyyinFeedPositive(author,@"cacheFollowStatus") ||
        DyyinFeedBool(model,@"userDigged") || DyyinFeedPositive(model,@"collectStatus") ||
        (userID.length && [userID isEqual:DyyinCurrentAccountID()]);
    if (protectedPost) return DyyinFeedKeep;
    BOOL official = NO;
    for (NSString *key in @[@"isAds",@"checkIsAd",@"isHardAdModel",@"isHardAd",@"isDouPlusSoftAdVideo",@"isDouPlusGD",@"isDouPlusVideoConcernHardAd"])
        if (DyyinFeedBool(model,key)) { official = YES; break; }
    id ad = DyyinRead(model,@"adInfo");
    official = official || DyyinFeedBool(DyyinRead(model,@"originAdInfo"),@"showAdLabel") ||
        (DyyinFeedPositive(ad,@"adID") && DyyinFeedPositive(ad,@"creativeID")) || DyyinFeedVisibleAdTag(controller,model);
    if (official) return DyyinFeedOfficialAd;
    if (!userID.length) return DyyinFeedKeep;
    BOOL commerce = DyyinFeedBool(model,@"hasGoodsStrictly") || DyyinFeedPositive(model,@"starAtlasOrderID") ||
        DyyinFeedBool(model,@"isStarAtlasVideo") || DyyinFeedCommerceAnchor(DyyinRead(model,@"anchorInfo"));
    id anchors = DyyinRead(DyyinRead(model,@"anchorList"),@"anchorsInfo");
    if (!commerce && [anchors isKindOfClass:NSArray.class]) {
        for (NSUInteger i=0; i<MIN((NSUInteger)32,[anchors count]); i++) if (DyyinFeedCommerceAnchor(anchors[i])) { commerce = YES; break; }
    }
    NSString *text=DyyinFeedDescription(model);
    NSString *nickname=[DyyinFeedText(DyyinRead(author,@"nickname")) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    BOOL merchant=DyyinFeedBool(author,@"withShopEntry") || DyyinFeedBool(author,@"withTaobaoShopEntry") ||
        DyyinFeedBool(author,@"withFusionShopEntry") || DyyinFeedBool(author,@"showCommerceEntry") || DyyinFeedBool(author,@"isEcomShopGuide");
    for (NSString *label in @[@"旗舰店",@"专卖店",@"专营店",@"官方店"])
        if ([nickname containsString:label]) { merchant=YES; break; }
    BOOL ownBrand=NO;
    if (nickname.length>=2 && nickname.length<=80) {
        NSRange tag=[text rangeOfString:[@"#" stringByAppendingString:nickname]];
        if (tag.location!=NSNotFound) {
            NSUInteger end=NSMaxRange(tag);
            ownBrand=end==text.length || [[NSCharacterSet punctuationCharacterSet] characterIsMember:[text characterAtIndex:end]] ||
                [text characterAtIndex:end]=='#';
        }
    }
    return DyyinFeedMerchantPromotionReason(text.UTF8String,commerce,merchant,DyyinFeedBool(author,@"liveCommerce"),ownBrand,protectedPost);
}
static BOOL DyyinFeedContext(UIViewController *controller) {
    if (!controller.isViewLoaded || !controller.view.window || controller.isBeingDismissed ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    if (!DyyinFeedBool(controller,@"currentVCIsActive")) return NO;
    id interaction = DyyinRead(controller,@"currentInteractionController");
    if (DyyinFeedBool(interaction,@"isInteracting") || DyyinFeedBool(interaction,@"isCommerceInteracting") ||
        DyyinFeedBool(interaction,@"isLongPressPanelShowing") || DyyinFeedBool(DyyinRead(controller,@"currentVideoController"),@"isPausedByUserClick")) return NO;
    for (UIViewController *parent=controller; parent; parent=parent.parentViewController) if (parent.presentedViewController) return NO;
    for (NSString *key in @[@"isCommentPanelShowing",@"isLikeUserPanelShowing",@"isRelatedVideoPanelShowing",@"isVideoRelatedPanelShowing",@"isAITextPanelShowing"])
        if (DyyinFeedBool(controller,key)) return NO;
    return YES;
}
static void DyyinFeedCheckLater(UIViewController *owner, DyyinFeedFilterStateV103 *state, NSUInteger generation,
                               id model, NSString *account, NSString *identifier, unsigned attempt) {
    static const unsigned delays[] = {300,500,700};
    if (attempt >= sizeof(delays)/sizeof(*delays)) return;
    if (!account.length) return;
    NSUInteger accountGeneration=DyyinAccountScopeGeneration();
    __weak UIViewController *weakOwner = owner;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,delays[attempt]*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        UIViewController *controller = weakOwner;
        if (!DyyinFeedEnabled || !controller || state.generation != generation ||
            !DyyinAccountScopeMatches(account,accountGeneration) || DyyinRead(controller,@"currentAweme") != model) return;
        NSString *scene = DyyinFeedText(DyyinRead(controller,@"currentReferString"));
        if (!scene.length) scene = DyyinFeedText(DyyinRead(controller,@"referString"));
        UIScrollView *scroll = DyyinRead(controller,@"tableView");
        BOOL interacting = ![scroll isKindOfClass:UIScrollView.class] || scroll.dragging || scroll.decelerating || scroll.tracking || DyyinFeedBool(controller,@"isDragging");
        id indexValue = DyyinRead(controller,@"currentIndex"), countValue = DyyinRead(controller,@"dataSourceCount");
        BOOL hasNext = [indexValue isKindOfClass:NSNumber.class] && [countValue isKindOfClass:NSNumber.class] &&
            [indexValue longLongValue] >= 0 && [indexValue longLongValue] < [countValue longLongValue]-1;
        NSString *key = [NSString stringWithFormat:@"%@/%@",account,identifier];
        NSTimeInterval now = CACurrentMediaTime();
        if (now-DyyinFeedLastSkip > 12) DyyinFeedRecentSkips = 0;
        if (!DyyinFeedCanSkip(DyyinFeedEnabled,[scene isEqual:@"homepage_hot"],DyyinFeedContext(controller),interacting,hasNext,[DyyinFeedSeen containsObject:key],DyyinFeedRecentSkips)) return;
        int reason = DyyinFeedReason(controller,model);
        if (!reason) { DyyinFeedCheckLater(controller,state,generation,model,account,identifier,attempt+1); return; }
        SEL next = NSSelectorFromString(@"scrollToNextVideo");
        if (!DyyinFeedSignature(controller.class,next,"")) return;
        [DyyinFeedSeen addObject:key]; if (DyyinFeedSeen.count > 512) [DyyinFeedSeen removeObjectAtIndex:0];
        DyyinFeedRecentSkips++; DyyinFeedLastSkip = now;
        @try { ((void (*)(id,SEL))objc_msgSend)(controller,next); } @catch (__unused NSException *exception) { return; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            UIViewController *current = weakOwner;
            if (!DyyinFeedEnabled || !current || !DyyinAccountScopeMatches(account,accountGeneration) || !DyyinFeedContext(current)) return;
            NSString *currentID = DyyinFeedText(DyyinRead(DyyinRead(current,@"currentAweme"),@"itemID"));
            if (currentID.length && ![currentID isEqual:identifier]) DyyinShowToast(@"feed-filter",reason == DyyinFeedOfficialAd ? @"已跳过广告 · 下滑可返回" : @"已跳过疑似推广 · 下滑可返回",NO,YES);
        });
    });
}
static void DyyinFeedSchedule(id owner) {
    if (!NSThread.isMainThread || ![owner isKindOfClass:UIViewController.class]) return;
    [DyyinFeedOwners addObject:owner];
    DyyinFeedFilterStateV103 *state = objc_getAssociatedObject(owner,&DyyinFeedStateKey);
    if (!state) { state = [DyyinFeedFilterStateV103 new]; objc_setAssociatedObject(owner,&DyyinFeedStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    NSUInteger generation = ++state.generation;
    id model = DyyinRead(owner,@"currentAweme"); NSString *identifier = DyyinFeedText(DyyinRead(model,@"itemID"));
    if (DyyinBool(@"feed.seen.enabled") && identifier.length)
        DyyinSeenHistoryScheduleMark(owner,state,generation,model,identifier,DyyinFeedAccountScope());
    if (!DyyinFeedEnabled) return;
    if (identifier.length) DyyinFeedCheckLater(owner,state,generation,model,DyyinCurrentAccountID() ?: @"",identifier,0);
}
static void DyyinFeedTrackTag(id component) {
    if (!component) return;
    if (!NSThread.isMainThread) {
        __weak id weakComponent = component;
        dispatch_async(dispatch_get_main_queue(),^{ id current = weakComponent; if (current) DyyinFeedTrackTag(current); });
        return;
    }
    [DyyinFeedAdTags addObject:component];
    if (!DyyinFeedEnabled) return;
    id model = DyyinRead(component,@"model");
    for (id owner in DyyinFeedOwners.allObjects) if (DyyinFeedSameModel(DyyinRead(owner,@"currentAweme"),model)) DyyinFeedSchedule(owner);
}
static void DyyinFeedInstall(NSString *className, NSString *name, NSString *arguments, void (^after)(id)) {
    Class cls = NSClassFromString(className); SEL selector = NSSelectorFromString(name);
    NSString *hookName = [NSString stringWithFormat:@"%@/%@",className,name];
    if ([DyyinFeedHooks containsObject:hookName] || !DyyinFeedSignature(cls,selector,arguments.UTF8String)) return;
    __block IMP original = NULL;
    void (^perform)(id,id,id,id,BOOL) = ^(id owner,id a,id b,id c,BOOL flag) {
        const void *hook = (__bridge const void *)hookName;
        if (DyyinPlaybackFrameContains(DyyinFeedStack,(__bridge const void *)owner,hook)) return;
        DyyinPlaybackFrame frame = {(__bridge const void *)owner,hook,DyyinFeedStack}; DyyinFeedStack = &frame;
        @try {
            if ([arguments isEqual:@"@@@"]) ((void (*)(id,SEL,id,id,id))original)(owner,selector,a,b,c);
            else if ([arguments isEqual:@"@B"]) ((void (*)(id,SEL,id,BOOL))original)(owner,selector,a,flag);
            else if ([arguments isEqual:@"B"]) ((void (*)(id,SEL,BOOL))original)(owner,selector,flag);
            else ((void (*)(id,SEL,id))original)(owner,selector,a);
        } @finally { DyyinFeedStack = frame.previous; }
        if (![arguments isEqual:@"@B"] || !flag) after(owner);
    };
    IMP replacement;
    if ([arguments isEqual:@"@@@"]) replacement=imp_implementationWithBlock(^(id owner,id a,id b,id c){ perform(owner,a,b,c,NO); });
    else if ([arguments isEqual:@"@B"]) replacement=imp_implementationWithBlock(^(id owner,id a,BOOL flag){ perform(owner,a,nil,nil,flag); });
    else if ([arguments isEqual:@"B"]) replacement=imp_implementationWithBlock(^(id owner,BOOL flag){ perform(owner,nil,nil,nil,flag); });
    else replacement=imp_implementationWithBlock(^(id owner,id a){ perform(owner,a,nil,nil,NO); });
    BOOL installed=DyyinHook(cls,selector,replacement,&original);
    if (installed) [DyyinFeedHooks addObject:hookName]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"抖音功能优化 测试过滤 / " stringByAppendingString:hookName],installed);
}
void DyyinInstallFeedFilterHooks(void) {
    if (DyyinBool(@"feed.seen.enabled")) (void)DyyinSeenRecordForAccount(DyyinFeedAccountScope());
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallFeedFilterHooks(); }); return; }
    static dispatch_once_t once; dispatch_once(&once,^{
        DyyinFeedHooks=[NSMutableSet set]; DyyinFeedSeen=[NSMutableOrderedSet orderedSet]; DyyinFeedOwners=[NSHashTable weakObjectsHashTable];
        DyyinFeedAdTags=[NSHashTable weakObjectsHashTable];
        DyyinFeedEnabled=DyyinBool(@"experimental.skipAds");
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinAccountScopeChangedNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note){
            for (id owner in DyyinFeedOwners.allObjects) {
                DyyinFeedFilterStateV103 *state=objc_getAssociatedObject(owner,&DyyinFeedStateKey); state.generation++;
            }
            DyyinFeedRecentSkips=0; DyyinFeedLastSkip=0;
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
            NSString *key=note.userInfo[@"key"];
            if (!key.length || [key isEqual:@"experimental.skipAds"]) {
                DyyinFeedEnabled=DyyinBool(@"experimental.skipAds");
                for (id owner in DyyinFeedOwners.allObjects) DyyinFeedSchedule(owner);
            }
            if (!key.length || [key isEqual:@"feed.seen.enabled"])
                for (id owner in DyyinFeedOwners.allObjects) DyyinFeedSchedule(owner);
        }];

        dispatch_source_t changes=dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_OR,0,0,dispatch_get_main_queue());
        __block BOOL retryScheduled=NO;
        dispatch_source_set_event_handler(changes,^{
            if (retryScheduled) return;
            retryScheduled=YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                retryScheduled=NO;
                if (DyyinBool(@"experimental.skipAds") || DyyinBool(@"feed.seen.enabled")) DyyinInstallFeedFilterHooks();
            });
        });
        dispatch_resume(changes);
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSArray *classes=note.userInfo[NSLoadedClasses];
            for (NSString *name in classes) if ([@[@"AWEFeedTableViewController",@"AWEAdTagComponent",@"AWEHotListDataController"] containsObject:name]) {
                dispatch_source_merge_data(changes,1); break;
            }
        }];
    });
    void (^schedule)(id) = ^(id owner){ DyyinFeedSchedule(owner); };
    DyyinFeedInstall(@"AWEFeedTableViewController",@"viewDidAppear:",@"B",schedule);
    DyyinFeedInstall(@"AWEFeedTableViewController",@"tableView:didDisplayCell:forRowAtIndexPath:",@"@@@",schedule);
    DyyinFeedInstall(@"AWEFeedTableViewController",@"scrollViewDidEndDecelerating:",@"@",schedule);
    DyyinFeedInstall(@"AWEFeedTableViewController",@"scrollViewDidEndScrollingAnimation:",@"@",schedule);
    DyyinFeedInstall(@"AWEFeedTableViewController",@"scrollViewDidEndDragging:willDecelerate:",@"@B",schedule);
    DyyinFeedInstall(@"AWEAdTagComponent",@"updateWithModel:",@"@",^(id component){ DyyinFeedTrackTag(component); });
    DyyinFeedInstallSeenHistoryHook(@"_refreshDataSourceWithArray:cleanRefresh:requestId:",YES);
    DyyinFeedInstallSeenHistoryHook(@"_loadmoreDataSourceWithArray:requestId:",NO);
}
