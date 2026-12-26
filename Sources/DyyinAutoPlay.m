// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinAutoPlay.h"
#import "DyyinCore.h"
#import <stdatomic.h>

static BOOL DyyinAutoEnabled;
static BOOL DyyinAutoRecommend;
static BOOL DyyinAutoSearch;
static BOOL DyyinAutoProfile;
static NSInteger DyyinAutoLiveSeconds;
static NSMutableSet<NSString *> *DyyinAutoHooks;
static char DyyinAutoScrollSerialKey,DyyinAutoLastWorkKey,DyyinAutoHiddenKey;
static char DyyinAutoFinishScopeKey,DyyinAutoPendingKey,DyyinAutoProgressKey;
static atomic_ulong DyyinAutoEpoch;
static BOOL DyyinAutoHasService, DyyinAutoSyncing;
static __weak id DyyinAutoLastService, DyyinAutoLastComponent;
static NSString *const DyyinAutoOwnedKey=@"autoPlay.nativeOwned";

static NSInteger DyyinAutoSurfaceForRefer(id refer) {
    if (![refer isKindOfClass:NSString.class] || ![refer length]) return 0;
    NSString *source = [refer lowercaseString];
    if ([source containsString:@"search"]) return 2;
    if ([source containsString:@"profile"] || [source isEqual:@"personal_homepage"] ||
        [source isEqual:@"others_homepage"]) return 3;
    if ([source isEqual:@"homepage_hot"] || [source isEqual:@"homepage_hot_container"]) return 1;
    return 0;
}

static BOOL DyyinAutoSurfaceEnabled(NSInteger surface) {
    if (!DyyinAutoEnabled) return NO;
    if (surface == 1) return DyyinAutoRecommend;
    if (surface == 2) return DyyinAutoSearch;
    if (surface == 3) return DyyinAutoProfile;
    return NO;
}

static NSString *DyyinAutoControllerRefer(id owner) {
    for (NSString *key in @[@"realReferString", @"currentReferString", @"referString", @"enterFrom"]) {
        id value = DyyinRead(owner, key);
        if ([value isKindOfClass:NSString.class] && [value length]) return value;
    }
    for (NSString *parentKey in @[@"container", @"feedTrackController", @"viewController", @"pageInfo", @"detailPageInfo", @"context"]) {
        id parent = DyyinRead(owner, parentKey);
        for (NSString *key in @[@"realReferString", @"currentReferString", @"referString", @"enterFrom"]) {
            id value = DyyinRead(parent, key);
            if ([value isKindOfClass:NSString.class] && [value length]) return value;
        }
    }
    id model = DyyinRead(owner, @"currentAweme") ?: DyyinRead(owner, @"currentModel");
    id value = DyyinRead(model, @"referString") ?: DyyinRead(model, @"enterFrom");
    return [value isKindOfClass:NSString.class] ? value : @"";
}

static BOOL DyyinAutoSignature(Class cls, SEL selector, char result, const char *arguments) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char type[64];
    method_getReturnType(method, type, sizeof(type));
    if (result == 'B' ? (type[0] != 'B' && type[0] != 'c') : type[0] != result) return NO;
    for (unsigned i = 0; arguments[i]; ++i) {
        method_getArgumentType(method, i + 2, type, sizeof(type));
        if (arguments[i] == 'B' ? (type[0] != 'B' && type[0] != 'c') : type[0] != arguments[i]) return NO;
    }
    return YES;
}

static BOOL DyyinAutoCommentPanelVisible(id panel) {
    return [panel isKindOfClass:UIView.class] && [(UIView *)panel window] &&
        ![DyyinRead(panel,@"hidden") boolValue] && [(UIView *)panel alpha] > .01;
}
static BOOL DyyinAutoCommentOpen(id roots) {
    NSMutableArray *pending=[NSMutableArray array];
    if ([roots isKindOfClass:NSArray.class]) [pending addObjectsFromArray:roots];
    else if (roots) [pending addObject:roots];
    NSHashTable *visited=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSArray *relations=@[@"parentViewController",@"presentedViewController",@"viewController",
        @"playerViewController",@"playerController",@"container",@"currentVideoController",
        @"currentCellViewController",@"currentCellController",@"commentController",@"commentComponent",
        @"children",@"childViewControllers"];
    NSArray *panels=@[@"commentV3PanelView",@"commentPanelView",@"commentListView"];
    for (NSUInteger index=0;index<pending.count && index<48;index++) {
        id object=pending[index];
        if (!object || object==NSNull.null || [visited containsObject:object]) continue;
        [visited addObject:object];
        if ([DyyinRead(object,@"isPausedByComment") boolValue]) return YES;
        for (NSString *name in @[@"isCommentPanelShowing", @"isCommentListShowing"]) {
            SEL showing=NSSelectorFromString(name);
            if (DyyinAutoSignature(object_getClass(object),showing,'B',"") &&
                ((BOOL(*)(id,SEL))objc_msgSend)(object,showing)) return YES;
        }
        for (NSString *key in panels) if (DyyinAutoCommentPanelVisible(DyyinRead(object,key))) return YES;
        for (NSString *key in relations) {
            id related=DyyinRead(object,key);
            if ([related isKindOfClass:NSArray.class] || [related isKindOfClass:NSSet.class]) {
                for (id child in related) if (child && pending.count<48) [pending addObject:child];
            } else if (related && related!=object && pending.count<48) [pending addObject:related];
        }
    }
    return NO;
}
static BOOL DyyinAutoInstall(Class cls, NSString *methodName, char result, const char *arguments,
                             id (^replacementBlock)(IMP original, SEL selector)) {
    if (!cls) return NO;
    SEL selector = NSSelectorFromString(methodName);
    NSString *key = [NSString stringWithFormat:@"%@/%@", NSStringFromClass(cls), methodName];
    if ([DyyinAutoHooks containsObject:key] ||
        !DyyinAutoSignature(cls, selector, result, arguments)) return NO;
    Method method = class_getInstanceMethod(cls, selector);
    IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(replacementBlock(original, selector));
    if (!DyyinHook(cls, selector, replacement, &original)) {
        imp_removeBlock(replacement);
        return NO;
    }
    [DyyinAutoHooks addObject:key];
    DyyinRecordHook([@"抖音功能优化 自动播放 / " stringByAppendingString:key], YES);
    return YES;
}

static NSString *DyyinAutoWorkID(id model) {
    id value=DyyinRead(model,@"awemeID") ?: DyyinRead(model,@"awemeId") ?: DyyinRead(model,@"itemID");
    if ([value isKindOfClass:NSNumber.class]) value=[value stringValue];
    return [value isKindOfClass:NSString.class] && [value length] && ![value isEqual:@"0"] ? value : nil;
}
static id DyyinAutoCurrentModel(id page) { return DyyinRead(page,@"currentAweme") ?: DyyinRead(page,@"currentModel"); }
static id DyyinAutoSourceModel(id source) {
    return DyyinRead(source,@"model") ?: DyyinRead(source,@"aweme") ?: DyyinRead(source,@"awemeModel") ?: DyyinRead(source,@"data");
}
static UIViewController *DyyinAutoSourceController(id source) {
    if ([source isKindOfClass:UIViewController.class]) return source;
    for (NSString *key in @[@"playerViewController",@"viewController",@"parentViewController"]) {
        id controller=DyyinRead(source,key);
        if ([controller isKindOfClass:UIViewController.class] && [(UIViewController *)controller viewIfLoaded].window) return controller;
    }
    return nil;
}
static UIViewController *DyyinAutoPage(id source) {
    if (!source) return nil;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:source];
    NSHashTable *visited=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (NSUInteger index=0;index<pending.count && index<24;index++) {
        id object=pending[index];if ([visited containsObject:object]) continue;[visited addObject:object];
        if ([object isKindOfClass:UIViewController.class] &&
            ([object isKindOfClass:NSClassFromString(@"AWEFeedTableViewController")] ||
             [object isKindOfClass:NSClassFromString(@"AWEAwemeDetailTableViewController")])) return object;
        for (NSString *key in @[@"parentViewController",@"container",@"viewController",@"playerViewController"] ) {
            id parent=DyyinRead(object,key);if (parent && parent!=object && pending.count<48) [pending addObject:parent];
        }
    }
    return nil;
}
static BOOL DyyinAutoUserHold(id player) {
    return [DyyinRead(player,@"pauseBySingleClick") boolValue] || [DyyinRead(player,@"isPausedVideoByHand") boolValue];
}
static BOOL DyyinAutoCanAdvance(UIViewController *page,id emitter,NSString *work) {
    UIViewController *source=DyyinAutoSourceController(emitter);
    UIViewController *top=DyyinTopController();
    if (!page || !source || [objc_getAssociatedObject(source,&DyyinAutoHiddenKey) boolValue] ||
        [objc_getAssociatedObject(page,&DyyinAutoHiddenKey) boolValue] || !DyyinAutoSurfaceEnabled(DyyinAutoSurfaceForRefer(DyyinAutoControllerRefer(page))) ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        ![DyyinAutoWorkID(DyyinAutoCurrentModel(page)) isEqual:work] ||
        !source.viewIfLoaded.window || source.viewIfLoaded.window!=DyyinActiveWindow() ||
        !page.viewIfLoaded.window || page.isBeingDismissed || page.isMovingFromParentViewController) return NO;
    if (!top || ![source.viewIfLoaded isDescendantOfView:top.viewIfLoaded] ||
        DyyinAutoUserHold(page) || DyyinAutoUserHold(source) || DyyinAutoUserHold(DyyinRead(page,@"currentVideoController"))) return NO;
    for (UIView *view=source.viewIfLoaded;view;view=view.superview) if (view.hidden || view.alpha<.01) return NO;
    for (UIViewController *owner=page;owner;owner=owner.parentViewController) if (owner.presentedViewController) return NO;
    id table=DyyinRead(page,@"tableView");
    if ([DyyinRead(table,@"dragging") boolValue] || [DyyinRead(table,@"decelerating") boolValue] ||
        [DyyinRead(table,@"tracking") boolValue] || [DyyinRead(page,@"keyboardShow") boolValue] ||
        (DyyinRead(page,@"isActive") && ![DyyinRead(page,@"isActive") boolValue])) return NO;
    return !DyyinAutoCommentOpen(@[page,emitter,source,top]);
}
static void DyyinAutoCompleted(id source,UIViewController *page,NSString *work,NSUInteger serial,BOOL album) {
    if (!work.length || !page) return;
    NSDictionary *last=objc_getAssociatedObject(page,&DyyinAutoLastWorkKey);
    NSUInteger epoch=atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed);
    BOOL sameAttempt=[last[@"work"] isEqual:work] && [last[@"epoch"] unsignedIntegerValue]==epoch;
    if (sameAttempt && (![last[@"retry"] boolValue] || [last[@"attempts"] unsignedIntegerValue]>=2)) return;
    NSDictionary *pending=objc_getAssociatedObject(page,&DyyinAutoPendingKey);
    if ([pending[@"work"] isEqual:work] && [pending[@"epoch"] unsignedIntegerValue]==epoch) return;
    id model=DyyinAutoSourceModel(source);

    id images=DyyinRead(model,@"images");
    BOOL photoAlbum=([images isKindOfClass:NSArray.class] && [images count]) ||
        [DyyinRead(model,@"awemeType") integerValue]==68;
    if (album!=photoAlbum || ![DyyinAutoWorkID(model) isEqual:work] || !DyyinAutoCanAdvance(page,source,work)) return;
    if ([objc_getAssociatedObject(page,&DyyinAutoScrollSerialKey) unsignedIntegerValue]!=serial) {

        NSDictionary *attempt=@{@"work":work,@"epoch":@(epoch)};
        objc_setAssociatedObject(page,&DyyinAutoPendingKey,attempt,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak id weakSource=source;
        __weak UIViewController *weakPage=page;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.45*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            UIViewController *current=weakPage;
            if (!current || objc_getAssociatedObject(current,&DyyinAutoPendingKey)!=attempt) return;
            objc_setAssociatedObject(current,&DyyinAutoPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (epoch!=atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed)) return;
            DyyinAutoCompleted(weakSource,current,work,
                [objc_getAssociatedObject(current,&DyyinAutoScrollSerialKey) unsignedIntegerValue],album);
        });
        return;
    }
    SEL next=NSSelectorFromString(@"scrollToNextVideo");
    SEL animated=NSSelectorFromString(@"scrollToNextVideo:");
    BOOL useAnimated=(sameAttempt || !DyyinAutoSignature(object_getClass(page),next,'v',"")) &&
        DyyinAutoSignature(object_getClass(page),animated,'v',"B");
    if (!useAnimated && !DyyinAutoSignature(object_getClass(page),next,'v',"")) return;

    NSUInteger attempts=sameAttempt ? [last[@"attempts"] unsignedIntegerValue]+1 : 1;
    NSDictionary *issued=@{@"work":work,@"epoch":@(epoch),@"attempts":@(attempts)};
    objc_setAssociatedObject(page,&DyyinAutoLastWorkKey,issued,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (useAnimated) ((void(*)(id,SEL,BOOL))objc_msgSend)(page,animated,YES);
    else ((void(*)(id,SEL))objc_msgSend)(page,next);
    if (attempts>=2 || ![DyyinAutoWorkID(DyyinAutoCurrentModel(page)) isEqual:work]) return;
    __weak id weakSource=source;
    __weak UIViewController *weakPage=page;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.32*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIViewController *current=weakPage;
        NSDictionary *attempt=objc_getAssociatedObject(current,&DyyinAutoLastWorkKey);
        if (attempt!=issued || epoch!=atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed) ||
            ![DyyinAutoWorkID(DyyinAutoCurrentModel(current)) isEqual:work]) return;
        objc_setAssociatedObject(current,&DyyinAutoLastWorkKey,@{@"work":work,@"epoch":@(epoch),@"attempts":@(attempts),@"retry":@YES},OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        DyyinAutoCompleted(weakSource,current,work,[objc_getAssociatedObject(current,&DyyinAutoScrollSerialKey) unsignedIntegerValue],album);
    });
}

static BOOL DyyinAutoPlayerMatches(id source,id player) {
    if (!player) return YES;
    return source==player || DyyinRead(source,@"playerController")==player ||
        DyyinRead(source,@"playerViewController")==player || DyyinRead(source,@"videoController")==player;
}
static id DyyinAutoPageEmitter(id page,id callback) {
    if (DyyinAutoSourceModel(callback) && DyyinAutoPage(callback)==page) return callback;
    for (NSString *key in @[@"currentVideoController",@"currentCellViewController",@"currentCellController"]) {
        id current=DyyinRead(page,key);
        if (DyyinAutoSourceModel(current) && DyyinAutoPlayerMatches(current,callback)) return current;
        id player=DyyinRead(current,@"playerViewController");
        if (DyyinAutoSourceModel(player) && DyyinAutoPlayerMatches(player,callback)) return player;
    }
    return nil;
}
static void DyyinAutoRunNativeCompletion(UIViewController *page,id source,id model,void (^callback)(void)) {
    NSString *work=page ? DyyinAutoWorkID(model) : nil;
    if (!work.length ||
        !DyyinAutoSurfaceEnabled(DyyinAutoSurfaceForRefer(DyyinAutoControllerRefer(page)))) {
        callback();
        return;
    }
    NSDictionary *previous=objc_getAssociatedObject(page,&DyyinAutoFinishScopeKey);
    NSNumber *epoch=@(atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed));
    NSDictionary *scope=@{@"work":work,@"epoch":epoch};
    objc_setAssociatedObject(page,&DyyinAutoFinishScopeKey,@{@"item":scope,@"source":source},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        callback();
        if (![DyyinAutoWorkID(DyyinAutoCurrentModel(page)) isEqual:work])
            objc_setAssociatedObject(page,&DyyinAutoLastWorkKey,scope,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @finally {
        objc_setAssociatedObject(page,&DyyinAutoFinishScopeKey,previous,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static BOOL DyyinAutoHoldNativeScroll(id page) {
    NSDictionary *scope=objc_getAssociatedObject(page,&DyyinAutoFinishScopeKey);
    NSDictionary *item=scope[@"item"], *last=objc_getAssociatedObject(page,&DyyinAutoLastWorkKey);
    BOOL completed=[item[@"work"] isEqual:last[@"work"]] && [item[@"epoch"] isEqual:last[@"epoch"]] &&
        (![last[@"retry"] boolValue] || [last[@"attempts"] unsignedIntegerValue]>=2);
    return scope && (![scope[@"item"][@"work"] isEqual:DyyinAutoWorkID(DyyinAutoCurrentModel(page))] ||
        completed ||
        [scope[@"item"] isEqual:objc_getAssociatedObject(page,&DyyinAutoPendingKey)] ||
        DyyinAutoCommentOpen(@[page,scope[@"source"]]));
}
static void DyyinAutoInstallFinish(Class cls,NSString *name,BOOL pageEvent,BOOL album) {
    BOOL noArgument=![name hasSuffix:@":"];
    DyyinAutoInstall(cls,name,'v',noArgument ? "" : "@",^id(IMP original,SEL selector) {
        if (noArgument) return ^(id source) {
            id model=DyyinAutoSourceModel(source);
            UIViewController *page=NSThread.isMainThread && DyyinAutoEnabled ? DyyinAutoPage(source) : nil;
            NSUInteger serial=page ? [objc_getAssociatedObject(page,&DyyinAutoScrollSerialKey) unsignedIntegerValue] : 0;
            DyyinAutoRunNativeCompletion(page,source,model,^{ ((void(*)(id,SEL))original)(source,selector); });
            if (!page || DyyinAutoSourceModel(source)!=model) return;
            if (album) DyyinAutoCompleted(source,page,DyyinAutoWorkID(model),serial,YES);
            else {

                NSUInteger epoch=atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed);
                __weak id weakSource=source;
                __weak UIViewController *weakPage=page;
                dispatch_async(dispatch_get_main_queue(),^{
                    if (epoch==atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed) && DyyinAutoSourceModel(weakSource)==model)
                        DyyinAutoCompleted(weakSource,weakPage,DyyinAutoWorkID(model),serial,NO);
                });
            }
        };
        return ^(id owner,id callback) {
            id source=pageEvent ? DyyinAutoPageEmitter(owner,callback) : owner;
            id model=DyyinAutoSourceModel(source);
            BOOL matches=pageEvent || DyyinAutoPlayerMatches(source,callback);
            NSUInteger epoch=atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed);
            BOOL main=NSThread.isMainThread;
            UIViewController *page=main && DyyinAutoEnabled && matches ? (pageEvent ? owner : DyyinAutoPage(source)) : nil;
            NSUInteger serial=page ? [objc_getAssociatedObject(page,&DyyinAutoScrollSerialKey) unsignedIntegerValue] : 0;
            DyyinAutoRunNativeCompletion(page,source,model,^{ ((void(*)(id,SEL,id))original)(owner,selector,callback); });
            if (!matches || !model || !source || epoch!=atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed)) return;
            if (main) {
                if (page && DyyinAutoSourceModel(source)==model)
                    DyyinAutoCompleted(source,page,DyyinAutoWorkID(model),serial,NO);
            } else {
                __weak id weakSource=source;
                dispatch_async(dispatch_get_main_queue(),^{
                    id current=weakSource;
                    if (epoch!=atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed) ||
                        !DyyinAutoEnabled || DyyinAutoSourceModel(current)!=model || !DyyinAutoPlayerMatches(current,callback)) return;
                    UIViewController *currentPage=DyyinAutoPage(current);
                    NSUInteger currentSerial=currentPage ? [objc_getAssociatedObject(currentPage,&DyyinAutoScrollSerialKey) unsignedIntegerValue] : 0;
                    DyyinAutoCompleted(current,currentPage,DyyinAutoWorkID(model),currentSerial,NO);
                });
            }
        };
    });
}
static void DyyinAutoInstallLifecycle(Class cls) {
    for (NSString *name in @[@"viewWillDisappear:",@"viewDidAppear:"]) {
        BOOL hiding=[name isEqual:@"viewWillDisappear:"];
        DyyinAutoInstall(cls,name,'v',"B",^id(IMP original,SEL selector) {
            return ^(id owner,BOOL animated) {
                if (NSThread.isMainThread) {
                    objc_setAssociatedObject(owner,&DyyinAutoHiddenKey,@(hiding),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    if (hiding) atomic_fetch_add_explicit(&DyyinAutoEpoch,1,memory_order_relaxed);
                }
                ((void(*)(id,SEL,BOOL))original)(owner,selector,animated);
            };
        });
    }
}
@interface DyyinAutoTailV103 : NSObject
@property(nonatomic,weak) id model,player;
@property(nonatomic) NSUInteger epoch,generation,serial,progressChanges;
@property(nonatomic) double time,duration;
@property(nonatomic) BOOL sampled,enteredNaturally,checking,preciseClock;
@end
@implementation DyyinAutoTailV103 @end

static BOOL DyyinAutoInteractionBusy(id owner,id player) {
    id context=DyyinRead(owner,@"context");
    return ![DyyinRead(owner,@"isDisplaying") boolValue] || [DyyinRead(owner,@"isPreload") boolValue] ||
        [DyyinRead(owner,@"isSlidingPorgressSlider") boolValue] || [DyyinRead(context,@"isSlideingProgressbar") boolValue] ||
        [DyyinRead(context,@"isSlidingVertically") boolValue] || [DyyinRead(context,@"isScreenCasting") boolValue] ||
        DyyinAutoUserHold(player) || [DyyinRead(player,@"isPlayerInStall") boolValue];
}
static void DyyinAutoCancelTail(DyyinAutoTailV103 *tail) {
    if (tail) { tail.generation++; tail.checking=NO; tail.enteredNaturally=NO; tail.sampled=NO; }
}

static NSNumber *DyyinAutoDecoderTime(id player,double *duration) {
    id engine=DyyinRead(player,@"playerController");
    NSNumber *clock=DyyinRead(engine,@"currentPlaybackTime"), *length=DyyinRead(engine,@"duration");

    NSValue *media=DyyinRead(engine,@"currentMediaTime");
    if ([media isKindOfClass:NSValue.class] && media.objCType && media.objCType[0]=='{' && strchr(media.objCType,'=') && !strcmp(strchr(media.objCType,'='),"=qiIq}")) {
        struct { int64_t value; int32_t scale; uint32_t flags; int64_t epoch; } stamp={0};
        [media getValue:&stamp];
        if (stamp.scale>0 && stamp.value>=0 && (stamp.flags&1) && !(stamp.flags&28) && !stamp.epoch)
            clock=@((double)stamp.value/stamp.scale);
    }
    if (![clock isKindOfClass:NSNumber.class] || ![length isKindOfClass:NSNumber.class] ||
        !isfinite(length.doubleValue) || length.doubleValue<=0 || fabs(length.doubleValue-*duration)>1.01 ||
        !isfinite(clock.doubleValue) || clock.doubleValue<=0 || clock.doubleValue>length.doubleValue+.10) return nil;
    *duration=length.doubleValue;
    return clock;
}
static void DyyinAutoConfirmTail(id owner,DyyinAutoTailV103 *tail,double previous,NSUInteger stillSamples,NSUInteger remaining,double delay) {
    __weak id weakOwner=owner;
    NSUInteger generation=tail.generation, changes=tail.progressChanges;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        id view=weakOwner, player=tail.player, model=tail.model;
        if (tail.generation!=generation) return;
        tail.checking=NO;
        if (!view || !player || !model || tail.epoch!=atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed) ||
            DyyinAutoSourceModel(view)!=model || DyyinAutoSourceModel(player)!=model || DyyinRead(view,@"videoDelegate")!=player ||
            DyyinAutoInteractionBusy(view,player)) return;
        double duration=tail.duration;
        NSNumber *decoder=DyyinAutoDecoderTime(player,&duration);
        NSNumber *clock=decoder ?: DyyinRead(player,@"currentPlaybackTime");
        double time=clock.doubleValue;
        double window=MIN(1.0,tail.duration*.25);
        if (![clock isKindOfClass:NSNumber.class] || !isfinite(time) || time<duration-window || time>duration+.25) return;
        UIViewController *page=DyyinAutoPage(player) ?: DyyinAutoPage(view);
        NSString *work=DyyinAutoWorkID(model);
        if (!DyyinAutoCanAdvance(page,player,work)) return;

        NSNumber *buffered=DyyinRead(player,@"getCurrPlayableDuration");
        BOOL bufferedEnd=[buffered isKindOfClass:NSNumber.class] && isfinite(buffered.doubleValue) && buffered.doubleValue>=duration-.05;
        BOOL reached=time>=duration-.001 || (decoder && bufferedEnd && duration-time<=1.0/30);
        NSUInteger still=(changes==tail.progressChanges && isfinite(previous) && fabs(time-previous)<.0001) ? stillSamples+1 : 0;

        NSUInteger required=!tail.preciseClock && fabs(time-round(time))<.0001 ? 14 : 3;
        if (decoder && fabs(time-round(time))>.0001) tail.preciseClock=YES;
        NSNumber *playing=decoder ? DyyinRead(DyyinRead(player,@"playerController"),@"isPlaying") : nil;
        BOOL decoderStopped=[playing isKindOfClass:NSNumber.class] && !playing.boolValue && still>=2;
        BOOL stationary=(still>=required || decoderStopped) && bufferedEnd;
        if (reached || stationary) {
            tail.enteredNaturally=NO;
            DyyinAutoCompleted(player,page,work,tail.serial,NO);
        } else if (remaining) {
            tail.checking=YES;
            DyyinAutoConfirmTail(view,tail,time,still,remaining-1,.08);
        }
    });
}
static void DyyinAutoProgress(id owner,double time,double duration) {
    if (!DyyinAutoEnabled || !NSThread.isMainThread || !isfinite(time) || !isfinite(duration) ||
        duration<=0 || time<0 || time>duration+.25) return;
    DyyinAutoTailV103 *tail=objc_getAssociatedObject(owner,&DyyinAutoProgressKey);
    double window=MIN(1.0,duration*.25);
    if (time<duration-window-2) {
        if (tail && tail.sampled) DyyinAutoCancelTail(tail);
        return;
    }
    id model=DyyinAutoSourceModel(owner), player=DyyinRead(owner,@"videoDelegate");
    if (!model || !player || DyyinAutoSourceModel(player)!=model || DyyinAutoInteractionBusy(owner,player)) { DyyinAutoCancelTail(tail); return; }
    NSUInteger epoch=atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed);
    if (!tail || tail.model!=model || tail.player!=player || tail.duration!=duration || tail.epoch!=epoch) {
        DyyinAutoCancelTail(tail);
        tail=[DyyinAutoTailV103 new]; tail.model=model; tail.player=player; tail.duration=duration; tail.epoch=epoch;
        objc_setAssociatedObject(owner,&DyyinAutoProgressKey,tail,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(player,&DyyinAutoProgressKey,tail,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        id context=DyyinRead(owner,@"context");
        if (context) objc_setAssociatedObject(context,&DyyinAutoProgressKey,tail,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!tail.preciseClock) {
        NSNumber *clock=DyyinRead(player,@"currentPlaybackTime");
        if ([clock isKindOfClass:NSNumber.class] && isfinite(clock.doubleValue) && fabs(clock.doubleValue-round(clock.doubleValue))>.0001)
            tail.preciseClock=YES;
    }
    if (tail.sampled && (time<tail.time-.025 || time-tail.time>1.5)) DyyinAutoCancelTail(tail);
    if (tail.sampled && tail.time<duration-window && time>tail.time) tail.enteredNaturally=YES;
    if (!tail.sampled || fabs(time-tail.time)>.0001) tail.progressChanges++;
    tail.time=time; tail.sampled=YES;
    if (time<duration-window || !tail.enteredNaturally) return;
    if (tail.checking) {
        if (time<duration-.001) return;

        tail.generation++;
    }
    UIViewController *page=DyyinAutoPage(player) ?: DyyinAutoPage(owner);
    if (!page || !DyyinAutoSurfaceEnabled(DyyinAutoSurfaceForRefer(DyyinAutoControllerRefer(page)))) return;
    tail.checking=YES;
    tail.serial=[objc_getAssociatedObject(page,&DyyinAutoScrollSerialKey) unsignedIntegerValue];
    DyyinAutoConfirmTail(owner,tail,time,0,32,time>=duration-.001 ? 0 : .08);
}
static void DyyinAutoUserChangedPlayback(id object) {
    DyyinAutoTailV103 *tail=objc_getAssociatedObject(object,&DyyinAutoProgressKey);
    DyyinAutoCancelTail(tail);
    id source=tail.player ?: object;
    UIViewController *page=DyyinAutoPage(source);
    NSString *work=DyyinAutoWorkID(DyyinAutoSourceModel(source));
    if (!page || !work.length || ![DyyinAutoWorkID(DyyinAutoCurrentModel(page)) isEqual:work]) return;
    objc_setAssociatedObject(page,&DyyinAutoLastWorkKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(page,&DyyinAutoPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void DyyinAutoInstallCompletionHooks(void) {
    DyyinAutoInstall(NSClassFromString(@"AWEPlayInteractionViewController"),@"videoPlayPeriodObserver:duration:",'v',"dd",^id(IMP original,SEL selector) {
        return ^(id owner,double time,double duration) {
            ((void(*)(id,SEL,double,double))original)(owner,selector,time,duration);
            DyyinAutoProgress(owner,time,duration);
        };
    });

    for (NSString *name in @[@"updatePlayProgressWithTime:totalDuration:model:",@"setPlayProgressWithTime:totalDuration:model:"])
        DyyinAutoInstall(NSClassFromString(@"AWEPlayInteractionViewController"),name,'v',"dd@",^id(IMP original,SEL selector) {
            return ^(id owner,double time,double duration,id model) {
                ((void(*)(id,SEL,double,double,id))original)(owner,selector,time,duration,model);
                if (DyyinAutoEnabled && NSThread.isMainThread && model && DyyinAutoSourceModel(owner)==model)
                    DyyinAutoProgress(owner,time,duration);
            };
        });
    for (NSArray *binding in @[@[@"AWEPlayVideoViewController",@"setPauseBySingleClick:"],
                              @[@"AWEPlayVideoViewController",@"setIsPausedVideoByHand:"],
                              @[@"AWEPlayInteractionContext",@"setIsSlideingProgressbar:"]]) {
        DyyinAutoInstall(NSClassFromString(binding[0]),binding[1],'v',"B",^id(IMP original,SEL selector) {
            return ^(id object,BOOL active) {
                if (active && DyyinAutoEnabled && NSThread.isMainThread) DyyinAutoUserChangedPlayback(object);
                ((void(*)(id,SEL,BOOL))original)(object,selector,active);
            };
        });
    }
    DyyinAutoInstall(NSClassFromString(@"AWEPlayVideoViewController"),@"setPlayerSeekTime:completion:",'v',"d@",^id(IMP original,SEL selector) {
        return ^(id player,double position,id completion) {
            if (DyyinAutoEnabled && NSThread.isMainThread) DyyinAutoUserChangedPlayback(player);
            ((void(*)(id,SEL,double,id))original)(player,selector,position,completion);
        };
    });
    for (NSString *name in @[@"AWEFeedTableViewController",@"AWEAwemeDetailTableViewController"]) {
        Class cls=NSClassFromString(name);
        DyyinAutoInstallLifecycle(cls);
        for (NSString *method in @[@"videoControllerWillStartNextLoop:",@"playerWillStartNextLoop:"])
            DyyinAutoInstallFinish(cls,method,YES,NO);
        DyyinAutoInstall(cls,@"scrollToNextVideo",'v',"",^id(IMP original,SEL selector) {
            return ^(id owner) {
                if (DyyinAutoHoldNativeScroll(owner)) return;
                NSUInteger serial=[objc_getAssociatedObject(owner,&DyyinAutoScrollSerialKey) unsignedIntegerValue]+1;
                objc_setAssociatedObject(owner,&DyyinAutoScrollSerialKey,@(serial),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                ((void(*)(id,SEL))original)(owner,selector);
            };
        });
        DyyinAutoInstall(cls,@"scrollToNextVideo:",'v',"B",^id(IMP original,SEL selector) {
            return ^(id owner,BOOL animated) {
                if (DyyinAutoHoldNativeScroll(owner)) return;
                NSUInteger serial=[objc_getAssociatedObject(owner,&DyyinAutoScrollSerialKey) unsignedIntegerValue]+1;
                objc_setAssociatedObject(owner,&DyyinAutoScrollSerialKey,@(serial),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                ((void(*)(id,SEL,BOOL))original)(owner,selector,animated);
            };
        });
    }
    for (NSString *name in @[@"AWEDPlayerVideoController",@"AWEDPlayerVideoController_Merge",@"AWEDPlayerViewController",
            @"AWEDPlayerViewController_Merge",@"AWEDPlayerFeedPlayerViewController",@"AWEPlayVideoViewController",
            @"AWEAwemePlayVideoViewController",@"AWEDPlayerComponentVideoPlayer"]) {
        Class cls=NSClassFromString(name);
        DyyinAutoInstallLifecycle(cls);

        for (NSString *tick in @[@"player:updatePlayTime:canPlayTime:totalTime:",@"playerController:updatePlayTime:canPlayTime:totalTime:"])
            DyyinAutoInstall(cls,tick,'v',"@ddd",^id(IMP original,SEL sel) {
                return ^(id owner,id engine,double time,double playable,double length) {
                    BOOL finalFrame=DyyinAutoEnabled && engine && length>0 && time>0 && time<=length+.05 &&
                        time>=length-MIN(.032,length*.02) && playable>=length-.05 &&
                        isfinite(length) && isfinite(time) && isfinite(playable) && NSThread.isMainThread;
                    id model=finalFrame ? DyyinAutoSourceModel(owner) : nil;
                    ((void(*)(id,SEL,id,double,double,double))original)(owner,sel,engine,time,playable,length);
                    if (!model || model!=DyyinAutoSourceModel(owner) || engine!=DyyinRead(owner,@"playerController") ||
                        [DyyinRead(owner,@"isPlayerInStall") boolValue]) return;
                    id source=DyyinRead(owner,@"playerViewController") ?: owner;
                    DyyinAutoTailV103 *tail=objc_getAssociatedObject(source,&DyyinAutoProgressKey) ?: objc_getAssociatedObject(owner,&DyyinAutoProgressKey);
                    if (!tail.enteredNaturally || tail.model!=model || tail.epoch!=atomic_load_explicit(&DyyinAutoEpoch,memory_order_relaxed)) return;
                    DyyinAutoCompleted(source,DyyinAutoPage(source),DyyinAutoWorkID(model),tail.serial,NO);
                };
            });

        DyyinAutoInstall(cls,@"willDisplay",'v',"",^id(IMP original,SEL selector) {
            return ^(id owner) {
                ((void(*)(id,SEL))original)(owner,selector);
                if (DyyinAutoEnabled && NSThread.isMainThread) {
                    objc_setAssociatedObject(owner,&DyyinAutoHiddenKey,@NO,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    UIViewController *page=DyyinAutoPage(owner);
                    if (page) objc_setAssociatedObject(page,&DyyinAutoLastWorkKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            };
        });
        for (NSString *method in @[@"playerWillLoopPlaying:",@"playerWillStartNextLoop:"])
            DyyinAutoInstallFinish(cls,method,NO,NO);
        DyyinAutoInstallFinish(cls,@"trackAlbumPlayFinishEvent",NO,YES);
        DyyinAutoInstallFinish(cls,@"trackVideoPlayFinishEvent",NO,NO);
    }
}

static id DyyinAutoFeedService(void) {
    if (UIDevice.currentDevice.userInterfaceIdiom==UIUserInterfaceIdiomPad) return nil;
    Class centerClass=NSClassFromString(@"HTSServiceCenter"), serviceClass=NSClassFromString(@"AWEFeedModuleService");
    SEL shared=NSSelectorFromString(@"defaultCenter"), get=NSSelectorFromString(@"getService:");
    if (!serviceClass || !DyyinAutoSignature(object_getClass(centerClass),shared,'@',"")) return nil;
    id center=((id(*)(id,SEL))objc_msgSend)(centerClass,shared);
    if (!DyyinAutoSignature(object_getClass(center),get,'@',"#") && !DyyinAutoSignature(object_getClass(center),get,'@',"@")) return nil;
    id service=((id(*)(id,SEL,Class))objc_msgSend)(center,get,serviceClass);
    return DyyinAutoSignature(object_getClass(service),NSSelectorFromString(@"getFeedIphoneAutoPlayState"),'B',"") &&
        DyyinAutoSignature(object_getClass(service),NSSelectorFromString(@"setFeedIphoneAutoPlayState:"),'v',"B") ? service : nil;
}
static void DyyinAutoSyncNative(id component) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinAutoSyncNative(component); }); return; }
    if (DyyinAutoSyncing) return;
    BOOL wanted=DyyinAutoEnabled && DyyinAutoRecommend;
    BOOL owned=[[DyyinPreferences() objectForKey:DyyinAutoOwnedKey] boolValue];
    if (!wanted && !owned) { DyyinAutoLastService=nil; DyyinAutoLastComponent=nil; return; }
    DyyinAutoSyncing=YES;
    @try {
        id service=DyyinAutoFeedService(); DyyinAutoHasService=service!=nil;
        if (!service) return;
        SEL get=NSSelectorFromString(@"getFeedIphoneAutoPlayState"), set=NSSelectorFromString(@"setFeedIphoneAutoPlayState:");
        BOOL on=((BOOL(*)(id,SEL))objc_msgSend)(service,get);
        if (wanted) {
            if (on && DyyinAutoLastService==service && (!component || component==DyyinAutoLastComponent)) return;
            ((void(*)(id,SEL,BOOL))objc_msgSend)(service,set,YES);
            if (((BOOL(*)(id,SEL))objc_msgSend)(service,get)) {
                if (!on) [DyyinPreferences() setObject:@YES forKey:DyyinAutoOwnedKey];
                DyyinAutoLastService=service;
                if (component) DyyinAutoLastComponent=component;
            }
        } else {
            if (on) ((void(*)(id,SEL,BOOL))objc_msgSend)(service,set,NO);
            if (!((BOOL(*)(id,SEL))objc_msgSend)(service,get)) [DyyinPreferences() removeObjectForKey:DyyinAutoOwnedKey];
            DyyinAutoLastService=nil; DyyinAutoLastComponent=nil;
        }
    } @finally { DyyinAutoSyncing=NO; }
}
static void DyyinAutoInstallHooks(void) {
    DyyinAutoInstallCompletionHooks();
    DyyinAutoInstall(NSClassFromString(@"AWEFeedKMPAutoPlayComponent"),@"containerDidLoad",'v',"",^id(IMP original,SEL sel) {
        return ^(id owner) {
            ((void(*)(id,SEL))original)(owner,sel);
            DyyinAutoSyncNative(owner);
        };
    });
    DyyinAutoInstall(NSClassFromString(@"AWEKMPHostSettingsServiceImpl"),@"getSettingsDictionaryJSONKey:isAB:default:",'@',"@B@",^id(IMP original,SEL sel) {
        return ^id(id owner,id key,BOOL ab,id fallback) {
            id raw=((id(*)(id,SEL,id,BOOL,id))original)(owner,sel,key,ab,fallback);
            if (!DyyinAutoEnabled || !DyyinAutoRecommend || ![key isEqual:@"feed_auto_play_config"] ||
                ![raw isKindOfClass:NSString.class] || [raw length]>65536) return raw;
            id config=[NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            if (![config isKindOfClass:NSDictionary.class]) return raw;
            NSMutableDictionary *patched=[config mutableCopy];
            patched[@"main_switch"]=@YES; patched[@"live_idle_second"]=@(DyyinAutoLiveSeconds);
            NSData *json=[NSJSONSerialization dataWithJSONObject:patched options:0 error:NULL];
            return json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : raw;
        };
    });
    DyyinAutoInstall(NSClassFromString(@"AWELongPressPaneliPhoneAutoPlayViewModel"),@"switchDidChange:",'v',"@",^id(IMP original,SEL sel) {
        return ^(id owner,id sender) {
            SEL isOn=NSSelectorFromString(@"isOn");
            BOOL off=DyyinAutoEnabled && DyyinAutoRecommend && DyyinAutoSignature(object_getClass(sender),isOn,'B',"") &&
                !((BOOL(*)(id,SEL))objc_msgSend)(sender,isOn);
            ((void(*)(id,SEL,id))original)(owner,sel,sender);
            if (off && !DyyinAutoSyncing) {
                [DyyinPreferences() removeObjectForKey:DyyinAutoOwnedKey];
                DyyinSet(@"autoPlay.enabled",@NO);
            }
        };
    });
    Class manager = NSClassFromString(@"AWEFeedIPhoneAutoPlayManager");
    DyyinAutoInstall(manager, @"isAutoPlayOpen", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DyyinAutoEnabled && !DyyinAutoHasService && !DyyinAutoSyncing) return YES;
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });
    DyyinAutoInstall(manager, @"getFeedIphoneAutoPlayState", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DyyinAutoEnabled && !DyyinAutoHasService && !DyyinAutoSyncing) return DyyinAutoRecommend || DyyinAutoSearch || DyyinAutoProfile;
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });
    DyyinAutoInstall(manager, @"autoPlayEnableWithReferString:", 'B', "@", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner, id refer) {
            NSInteger surface = DyyinAutoSurfaceForRefer(refer);
            if (DyyinAutoEnabled && surface) return DyyinAutoSurfaceEnabled(surface);
            return ((BOOL (*)(id, SEL, id))original)(owner, selector, refer);
        };
    });

    Class service = NSClassFromString(@"AWEFeedModuleService");
    DyyinAutoInstall(service, @"getFeedIphoneAutoPlayState", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DyyinAutoEnabled && !DyyinAutoHasService && !DyyinAutoSyncing) return DyyinAutoRecommend || DyyinAutoSearch || DyyinAutoProfile;
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });

    Class detail = NSClassFromString(@"AWEAwemeDetailTableViewController");
    DyyinAutoInstall(detail, @"hasIphoneAutoPlaySwitch", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DyyinAutoEnabled) return DyyinAutoSurfaceEnabled(DyyinAutoSurfaceForRefer(DyyinAutoControllerRefer(owner)));
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });
    DyyinAutoInstall(detail, @"enableAutoPlayNextVideo", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DyyinAutoEnabled) return DyyinAutoSurfaceEnabled(DyyinAutoSurfaceForRefer(DyyinAutoControllerRefer(owner)));
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });
    Class detailContainer=NSClassFromString(@"AWEDetailFeedAutoNextContainer");
    for (NSString *name in @[@"hasIphoneAutoPlaySwitch",@"isIphoneAutoPlayEnable",@"enableAutoPlayNextVideo",@"enableUserProfilePostAutoPlay"])
        DyyinAutoInstall(detailContainer,name,'B',"",^id(IMP original,SEL selector) {
            return ^BOOL(id owner) {
                if (DyyinAutoEnabled) return DyyinAutoSurfaceEnabled(DyyinAutoSurfaceForRefer(DyyinAutoControllerRefer(owner)));
                return ((BOOL(*)(id,SEL))original)(owner,selector);
            };
        });

    Class playConfig = NSClassFromString(@"AWEAwemeDetailContainerPlayControlConfig");
    DyyinAutoInstall(playConfig, @"enableUserProfilePostAutoPlay", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DyyinAutoEnabled) return DyyinAutoProfile;
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });

    Class phoneController = NSClassFromString(@"AWEFeedIPhoneAutoPlayController");
    DyyinAutoInstall(phoneController, @"getLiveStandingTime", 'i', "", ^id(IMP original, SEL selector) {
        return ^int(id owner) {
            NSInteger surface = DyyinAutoSurfaceForRefer(DyyinAutoControllerRefer(owner));
            if (DyyinAutoSurfaceEnabled(surface))
                return (int)DyyinAutoLiveSeconds;
            return ((int (*)(id, SEL))original)(owner, selector);
        };
    });
    Class feedController = NSClassFromString(@"AWEFeedAutoPlayController");
    DyyinAutoInstall(feedController, @"getLiveStandingTime", 'i', "", ^id(IMP original, SEL selector) {
        return ^int(id owner) {
            NSInteger surface = DyyinAutoSurfaceForRefer(DyyinAutoControllerRefer(owner));
            if (DyyinAutoSurfaceEnabled(surface))
                return (int)DyyinAutoLiveSeconds;
            return ((int (*)(id, SEL))original)(owner, selector);
        };
    });
}

static void DyyinAutoInstallHooks(void);

static void DyyinAutoReload(void) {
    DyyinAutoEpoch++;
    DyyinAutoEnabled = DyyinBool(@"autoPlay.enabled");
    DyyinAutoRecommend = DyyinBool(@"autoPlay.recommend");
    DyyinAutoSearch = DyyinBool(@"autoPlay.search");
    DyyinAutoProfile = DyyinBool(@"autoPlay.profile");
    double seconds = DyyinNumber(@"autoPlay.liveSeconds");
    DyyinAutoLiveSeconds = isfinite(seconds) ? (NSInteger)MAX(3, MIN(15, round(seconds))) : 5;
    if (DyyinAutoEnabled) DyyinAutoInstallHooks();
    DyyinAutoSyncNative(nil);
}

void DyyinInstallAutoPlay(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinAutoHooks = [NSMutableSet set];
        DyyinAutoReload();
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DyyinAutoSyncNative(nil); }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DyyinAutoEpoch++; }];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key = note.userInfo[@"key"];
                if (!key.length || [key hasPrefix:@"autoPlay."] || [key isEqual:@"playback.stopAtEnd"]) DyyinAutoReload();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(),^{
                static BOOL retryScheduled;
                if (retryScheduled) return;
                retryScheduled=YES;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                    retryScheduled=NO;
                    if (DyyinAutoEnabled) DyyinAutoInstallHooks();
                    DyyinAutoSyncNative(nil);
                });
            });
        }];
    });
}
