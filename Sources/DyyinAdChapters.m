// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinAdChapters.h"
#import "DyyinAdChapterPlan.h"
#import "DyyinCore.h"
#import <math.h>
#import <string.h>

static BOOL DyyinAdChapterEnabled;
static NSUInteger DyyinAdChapterEpoch;
static char DyyinAdChapterStateKey;
static NSMutableSet *DyyinAdChapterHooks;
static _Thread_local const void *DyyinAdChapterIssuingSeek;

@interface DyyinAdChapterSessionV103 : NSObject
@property(nonatomic, weak) id owner, model, player, context;
@property(nonatomic, copy) NSString *itemID;
@property(nonatomic, strong) NSArray *sourceChapters, *sourceAdIndices, *ranges, *chapterSnapshot, *indexSnapshot;
@property(nonatomic) NSUInteger chapterCount, indexCount, generation, epoch;
@property(nonatomic) double duration, target, beganAt, planCheckedAt;
@property(nonatomic, strong) DyyinAdChapterRangeV103 *suppressed, *pendingRange;
@property(nonatomic) BOOL pending, completed, danmakuSynced, resumeRequested;
@end
@implementation DyyinAdChapterSessionV103 @end

static BOOL DyyinChapterClassSignature(Class cls, SEL selector, char result, const char *arguments) {
    Method method=class_getInstanceMethod(cls,selector);
    if (!method || method_getNumberOfArguments(method)!=strlen(arguments)+2) return NO;
    char type[96]={0}; method_getReturnType(method,type,sizeof(type));
    const char *actual=type+strspn(type,"rnNoORV");
    if (!*actual || (result=='B' ? !strchr("BcC",*actual) : *actual!=result)) return NO;
    for (unsigned i=0;arguments[i];i++) {
        method_getArgumentType(method,i+2,type,sizeof(type)); actual=type+strspn(type,"rnNoORV");
        if (arguments[i]=='B') { if (!*actual || !strchr("BcC",*actual)) return NO; }
        else if (arguments[i]=='?') { if (actual[0]!='@' || actual[1]!='?') return NO; }
        else if (*actual!=arguments[i]) return NO;
    }
    return YES;
}
static BOOL DyyinChapterSignature(id object, SEL selector, char result, const char *arguments) {
    return DyyinChapterClassSignature(object_getClass(object),selector,result,arguments);
}
static id DyyinChapterObject(id object, NSString *name) {
    SEL selector=NSSelectorFromString(name);
    return DyyinChapterSignature(object,selector,'@',"") ? ((id (*)(id,SEL))objc_msgSend)(object,selector) : nil;
}
static BOOL DyyinChapterBool(id object, NSString *name, BOOL fallback) {
    SEL selector=NSSelectorFromString(name);
    return DyyinChapterSignature(object,selector,'B',"") ? ((BOOL (*)(id,SEL))objc_msgSend)(object,selector) : fallback;
}
static double DyyinChapterDouble(id object, NSString *name) {
    SEL selector=NSSelectorFromString(name);
    return DyyinChapterSignature(object,selector,'d',"") ? ((double (*)(id,SEL))objc_msgSend)(object,selector) : NAN;
}
static void DyyinAdChapterCancel(DyyinAdChapterSessionV103 *state) {
    state.generation++; state.pending=NO; state.completed=NO; state.pendingRange=nil;
    state.danmakuSynced=NO; state.resumeRequested=NO;
}
static BOOL DyyinAdChapterScope(DyyinAdChapterSessionV103 *state) {
    id owner=state.owner, model=state.model, player=state.player, context=state.context;
    if (!NSThread.isMainThread || !DyyinAdChapterEnabled || state.epoch!=DyyinAdChapterEpoch ||
        !owner || !model || !player || !context ||
        objc_getAssociatedObject(owner,&DyyinAdChapterStateKey)!=state ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return NO;
    if (DyyinChapterObject(owner,@"model")!=model || DyyinChapterObject(player,@"model")!=model ||
        DyyinChapterObject(owner,@"context")!=context || DyyinChapterObject(context,@"model")!=model ||
        DyyinChapterObject(owner,@"videoDelegate")!=player || DyyinChapterObject(context,@"videoDelegate")!=player ||
        ![DyyinIdentifier(DyyinChapterObject(model,@"itemID")) isEqualToString:state.itemID]) return NO;
    if (!DyyinChapterBool(owner,@"isDisplaying",NO) || DyyinChapterBool(owner,@"isPreload",YES) ||
        DyyinChapterBool(owner,@"isSlidingPorgressSlider",YES) || DyyinChapterBool(context,@"isSlidingVertically",NO) ||
        DyyinChapterBool(context,@"isSlideingProgressbar",NO) || DyyinChapterBool(context,@"isScreenCasting",NO) ||
        DyyinChapterBool(player,@"pauseBySingleClick",YES)) return NO;
    if (![owner isKindOfClass:UIViewController.class]) return NO;
    UIView *view=((UIViewController *)owner).viewIfLoaded;
    return view.window && !view.hidden && view.alpha>0.01;
}
static id DyyinAdChapterDanmaku(DyyinAdChapterSessionV103 *state) {
    id dispatcher=DyyinChapterObject(state.owner,@"dispatcherManager");
    SEL lookup=NSSelectorFromString(@"controllerByClassName:");
    if (!DyyinChapterSignature(dispatcher,lookup,'@',"@")) return nil;
    id feed=((id (*)(id,SEL,id))objc_msgSend)(dispatcher,lookup,@"AWEDanmakuFeedController");
    Class feedClass=NSClassFromString(@"AWEDanmakuFeedController");
    if (!feedClass || ![feed isKindOfClass:feedClass] ||
        DyyinChapterObject(feed,@"model")!=state.model || DyyinChapterObject(feed,@"context")!=state.context) return nil;
    id danmaku=DyyinChapterObject(feed,@"danmakuController");
    if (DyyinChapterObject(danmaku,@"model")!=state.model ||
        !DyyinChapterSignature(danmaku,NSSelectorFromString(@"onPlayerSeekProgressUpdate:"),'v',"@")) return nil;
    return danmaku;
}
static NSArray *DyyinAdChapterNormalize(NSArray *chapters) {
    if (![chapters isKindOfClass:NSArray.class] || chapters.count>8192) return @[];
    NSMutableArray *rows=[NSMutableArray arrayWithCapacity:chapters.count];
    for (id chapter in chapters) {
        id start=DyyinChapterObject(chapter,@"timestamp"), end=DyyinChapterObject(chapter,@"endTime");
        if (![start isKindOfClass:NSNumber.class]) return @[];
        NSMutableDictionary *row=[@{@"timestamp":start,@"isFake":@(DyyinChapterBool(chapter,@"isFake",YES))} mutableCopy];
        if (end) row[@"endTime"]=end;
        [rows addObject:row];
    }
    return rows;
}
static BOOL DyyinAdChapterRefresh(DyyinAdChapterSessionV103 *state, NSArray *chapters, NSArray *indices, double duration) {
    NSArray *normalized=DyyinAdChapterNormalize(chapters);
    NSArray *snapshot=[indices isKindOfClass:NSArray.class] ? [indices copy] : @[];
    BOOL changed=fabs(state.duration-duration)>0.05 ||
        ![state.chapterSnapshot isEqualToArray:normalized] || ![state.indexSnapshot isEqualToArray:snapshot];
    state.sourceChapters=chapters; state.sourceAdIndices=indices;
    state.chapterCount=chapters.count; state.indexCount=indices.count;
    state.planCheckedAt=NSProcessInfo.processInfo.systemUptime;
    if (changed) {
        DyyinAdChapterCancel(state); state.suppressed=nil; state.duration=duration;
        state.chapterSnapshot=normalized; state.indexSnapshot=snapshot;
        state.ranges=DyyinAdChapterBuildRanges(normalized,snapshot,duration);
    }
    return changed;
}
static BOOL DyyinAdChapterMetadataCurrent(DyyinAdChapterSessionV103 *state) {
    NSArray *chapters=DyyinChapterObject(state.model,@"chapterList");
    NSArray *indices=DyyinChapterObject(DyyinChapterObject(state.model,@"chapterData"),@"adChapterIndexArray");
    if (![chapters isKindOfClass:NSArray.class] || ![indices isKindOfClass:NSArray.class]) return NO;
    return [state.chapterSnapshot isEqualToArray:DyyinAdChapterNormalize(chapters)] &&
           [state.indexSnapshot isEqualToArray:indices];
}
static void DyyinAdChapterConfirm(DyyinAdChapterSessionV103 *state, NSUInteger generation) {
    if (!state.pending || state.generation!=generation || !state.completed) return;
    if (!DyyinAdChapterScope(state) || !DyyinAdChapterMetadataCurrent(state) || NSProcessInfo.processInfo.systemUptime-state.beganAt>4) {
        DyyinAdChapterCancel(state); return;
    }
    id player=state.player;
    double actual=DyyinChapterDouble(player,@"currentPlaybackTime");

    DyyinAdChapterRangeV103 *range=state.pendingRange;

    BOOL nativeLoop=range.end>=state.duration && state.target>1 && actual>=0 && actual<1 &&
        DyyinChapterBool(player,@"isPlaying",NO);
    if (!isfinite(actual) || (!nativeLoop && (actual<state.target-0.06 || actual>state.target+3.0))) return;
    if (!state.danmakuSynced) {
        id danmaku=DyyinAdChapterDanmaku(state);
        if (DyyinChapterBool(state.context,@"isShowingDanmakuView",NO) && !danmaku) {
            DyyinAdChapterCancel(state); return;
        }
        if (danmaku) ((void (*)(id,SEL,id))objc_msgSend)(danmaku,NSSelectorFromString(@"onPlayerSeekProgressUpdate:"),@(actual));
        state.danmakuSynced=YES;
    }

    if (!state.resumeRequested && !DyyinChapterBool(player,@"isPlaying",NO) &&
        DyyinChapterSignature(player,NSSelectorFromString(@"playState"),'q',"") &&
        ((long long (*)(id,SEL))objc_msgSend)(player,NSSelectorFromString(@"playState"))==2) {
        state.resumeRequested=YES;
        if (DyyinChapterSignature(state.owner,NSSelectorFromString(@"pause:"),'v',"B"))
            ((void (*)(id,SEL,BOOL))objc_msgSend)(state.owner,NSSelectorFromString(@"pause:"),NO);
        if (DyyinAdChapterScope(state) && DyyinChapterSignature(player,NSSelectorFromString(@"playWithAnimation"),'v',""))
            ((void (*)(id,SEL))objc_msgSend)(player,NSSelectorFromString(@"playWithAnimation"));
    }
    if (!DyyinAdChapterScope(state) || !state.pending || state.generation!=generation ||
        !DyyinChapterBool(player,@"isPlaying",NO)) return;
    state.pending=NO; state.completed=NO; state.pendingRange=nil;
    NSString *message=[NSString stringWithFormat:@"已跳过 %lu 个广告章节",(unsigned long)range.chapterCount];
    __weak DyyinAdChapterSessionV103 *weakState=state;
    UIWindow *window=((UIViewController *)state.owner).viewIfLoaded.window;
    DyyinShowSuccessToastInWindow(@"adChapter",message,window,^BOOL {
        DyyinAdChapterSessionV103 *current=weakState;
        return current && current.generation==generation && DyyinAdChapterScope(current);
    },nil);
}
static void DyyinAdChapterSeek(DyyinAdChapterSessionV103 *state, DyyinAdChapterRangeV103 *range) {
    if (!DyyinAdChapterScope(state) || !DyyinChapterBool(state.player,@"isPlaying",NO)) return;
    NSArray *chapters=DyyinChapterObject(state.model,@"chapterList");
    NSArray *indices=DyyinChapterObject(DyyinChapterObject(state.model,@"chapterData"),@"adChapterIndexArray");
    if (![chapters isKindOfClass:NSArray.class] || ![indices isKindOfClass:NSArray.class] ||
        DyyinAdChapterRefresh(state,chapters,indices,state.duration)) return;
    SEL seek=NSSelectorFromString(@"setPlayerSeekTime:completion:");
    if (!DyyinChapterSignature(state.player,seek,'v',"d?")) return;

    if (DyyinChapterBool(state.context,@"isShowingDanmakuView",NO) && !DyyinAdChapterDanmaku(state)) return;
    double actual=DyyinChapterDouble(state.player,@"currentPlaybackTime");
    if (!isfinite(actual) || actual<range.start || actual>=range.end) return;

    double target=MIN(range.end,MAX(0,state.duration-0.03));
    if (target-actual<0.15) return;
    state.target=target; state.beganAt=NSProcessInfo.processInfo.systemUptime;
    state.pending=YES; state.completed=NO; state.danmakuSynced=NO; state.resumeRequested=NO;
    state.pendingRange=range; state.suppressed=range;
    NSUInteger generation=++state.generation;
    __weak DyyinAdChapterSessionV103 *weakState=state;

    void (^completion)(BOOL)=^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(),^{
            DyyinAdChapterSessionV103 *current=weakState;
            if (!current.pending || current.generation!=generation) return;
            if (!finished || !DyyinAdChapterScope(current)) { DyyinAdChapterCancel(current); return; }
            current.completed=YES;
            @try { DyyinAdChapterConfirm(current,generation); } @catch (__unused NSException *e) { DyyinAdChapterCancel(current); }
            for (NSNumber *delay in @[@0.12,@0.4,@1.0]) {
                if (!current.pending) break;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                    DyyinAdChapterSessionV103 *later=weakState;
                    @try { DyyinAdChapterConfirm(later,generation); } @catch (__unused NSException *e) { DyyinAdChapterCancel(later); }
                });
            }
        });
    };
    const void *previous=DyyinAdChapterIssuingSeek;
    DyyinAdChapterIssuingSeek=(__bridge const void *)state;
    @try { ((void (*)(id,SEL,double,id))objc_msgSend)(state.player,seek,target,completion); }
    @catch (__unused NSException *e) { DyyinAdChapterCancel(state); return; }
    @finally { DyyinAdChapterIssuingSeek=previous; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DyyinAdChapterSessionV103 *current=weakState;
        if (current.pending && current.generation==generation) DyyinAdChapterCancel(current);
    });
}
static void DyyinAdChapterObserve(id owner, double time, double duration) {
    if (!NSThread.isMainThread || !DyyinAdChapterEnabled || !isfinite(time) || !isfinite(duration) || duration<=0) return;
    DyyinAdChapterSessionV103 *state=objc_getAssociatedObject(owner,&DyyinAdChapterStateKey);
    id model=DyyinChapterObject(owner,@"model"), player=DyyinChapterObject(owner,@"videoDelegate");
    id context=DyyinChapterObject(owner,@"context");
    NSString *itemID=DyyinIdentifier(DyyinChapterObject(model,@"itemID"));
    if (!model || !player || !context || !itemID.length) { DyyinAdChapterCancel(state); return; }
    if (!state || state.model!=model || state.player!=player || state.context!=context || ![state.itemID isEqualToString:itemID]) {
        DyyinAdChapterCancel(state); state=[DyyinAdChapterSessionV103 new];
        state.owner=owner; state.model=model; state.player=player; state.context=context; state.itemID=itemID;
        state.epoch=DyyinAdChapterEpoch;
        objc_setAssociatedObject(owner,&DyyinAdChapterStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(context,&DyyinAdChapterStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(player,&DyyinAdChapterStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state.epoch!=DyyinAdChapterEpoch) { DyyinAdChapterCancel(state); state.epoch=DyyinAdChapterEpoch; }
    if (!DyyinAdChapterScope(state)) { DyyinAdChapterCancel(state); return; }
    NSArray *chapters=DyyinChapterObject(model,@"chapterList");
    id data=DyyinChapterObject(model,@"chapterData");
    NSArray *indices=DyyinChapterObject(data,@"adChapterIndexArray");
    if (![chapters isKindOfClass:NSArray.class] || ![indices isKindOfClass:NSArray.class]) { DyyinAdChapterCancel(state); return; }
    if (state.sourceChapters!=chapters || state.sourceAdIndices!=indices || state.chapterCount!=chapters.count ||
        state.indexCount!=indices.count || fabs(state.duration-duration)>0.05 ||
        NSProcessInfo.processInfo.systemUptime-state.planCheckedAt>=1.0) {

        DyyinAdChapterRefresh(state,chapters,indices,duration);
    }
    if (state.pending) { DyyinAdChapterConfirm(state,state.generation); return; }
    DyyinAdChapterRangeV103 *range=DyyinAdChapterRangeAtTime(state.ranges,time);
    BOOL fullVideo=state.suppressed && state.suppressed.start==0 && state.suppressed.end>=state.duration;
    if (state.suppressed && !fullVideo && (time<state.suppressed.start || time>=state.suppressed.end)) state.suppressed=nil;
    if (!range || range==state.suppressed) return;
    DyyinAdChapterSeek(state,range);
}
static BOOL DyyinAdChapterHook(Class cls, SEL selector, IMP replacement, IMP *original) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),NSStringFromSelector(selector)];
    if ([DyyinAdChapterHooks containsObject:key]) { imp_removeBlock(replacement); return NO; }
    BOOL installed=DyyinHook(cls,selector,replacement,original);
    if (installed) [DyyinAdChapterHooks addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"AdChapters." stringByAppendingString:key],installed); return installed;
}
static void DyyinAdChapterInstallKnown(void) {
    if (!DyyinAdChapterEnabled) return;
    Class cls=NSClassFromString(@"AWEPlayInteractionViewController"); if (!cls) return;
    SEL periodic=NSSelectorFromString(@"videoPlayPeriodObserver:duration:");
    NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),NSStringFromSelector(periodic)];
    if (![DyyinAdChapterHooks containsObject:key] && DyyinChapterClassSignature(cls,periodic,'v',"dd")) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id owner,double time,double duration) {
            ((void (*)(id,SEL,double,double))original)(owner,periodic,time,duration);
            @try { DyyinAdChapterObserve(owner,time,duration); }
            @catch (__unused NSException *e) { DyyinAdChapterCancel(objc_getAssociatedObject(owner,&DyyinAdChapterStateKey)); }
        });
        DyyinAdChapterHook(cls,periodic,replacement,&original);
    }
    for (NSString *name in @[@"pause:",@"viewWillDisappear:",@"setIsDisplaying:"]) {
        SEL selector=NSSelectorFromString(name);
        key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),name];
        if ([DyyinAdChapterHooks containsObject:key] || !DyyinChapterClassSignature(cls,selector,'v',"B")) continue;
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id owner,BOOL value) {
            if ([name isEqualToString:@"setIsDisplaying:"] ? !value : ([name isEqualToString:@"viewWillDisappear:"] || value))
                DyyinAdChapterCancel(objc_getAssociatedObject(owner,&DyyinAdChapterStateKey));
            ((void (*)(id,SEL,BOOL))original)(owner,selector,value);
        });
        DyyinAdChapterHook(cls,selector,replacement,&original);
    }

    SEL setModel=NSSelectorFromString(@"setModel:");
    key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),NSStringFromSelector(setModel)];
    if (![DyyinAdChapterHooks containsObject:key] && DyyinChapterClassSignature(cls,setModel,'v',"@")) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id owner,id model) {
            DyyinAdChapterSessionV103 *state=objc_getAssociatedObject(owner,&DyyinAdChapterStateKey);
            if (state && state.model!=model) {
                DyyinAdChapterCancel(state);
                objc_setAssociatedObject(owner,&DyyinAdChapterStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            ((void (*)(id,SEL,id))original)(owner,setModel,model);
        });
        DyyinAdChapterHook(cls,setModel,replacement,&original);
    }
    Class playerClass=NSClassFromString(@"AWEPlayVideoViewController");
    SEL seek=NSSelectorFromString(@"setPlayerSeekTime:completion:");
    key=@"AWEPlayVideoViewController.setPlayerSeekTime:completion:";
    if (![DyyinAdChapterHooks containsObject:key] && DyyinChapterClassSignature(playerClass,seek,'v',"d?")) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id player,double time,id completion) {
            DyyinAdChapterSessionV103 *state=objc_getAssociatedObject(player,&DyyinAdChapterStateKey);

            if (state.pending && DyyinAdChapterIssuingSeek!=(__bridge const void *)state) DyyinAdChapterCancel(state);
            ((void (*)(id,SEL,double,id))original)(player,seek,time,completion);
        });
        DyyinAdChapterHook(playerClass,seek,replacement,&original);
    }
    for (NSArray *binding in @[@[@"AWEPlayInteractionContext",@"setIsSlideingProgressbar:"],
                               @[@"AWEPlayVideoViewController",@"setPauseBySingleClick:"]]) {
        Class target=NSClassFromString(binding[0]); SEL selector=NSSelectorFromString(binding[1]);
        key=[NSString stringWithFormat:@"%@.%@",binding[0],binding[1]];
        if ([DyyinAdChapterHooks containsObject:key] || !DyyinChapterClassSignature(target,selector,'v',"B")) continue;
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object,BOOL value) {
            if (value) DyyinAdChapterCancel(objc_getAssociatedObject(object,&DyyinAdChapterStateKey));
            ((void (*)(id,SEL,BOOL))original)(object,selector,value);
        });
        DyyinAdChapterHook(target,selector,replacement,&original);
    }
}
void DyyinInstallAdChapters(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallAdChapters(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DyyinAdChapterHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if (!key.length || [key isEqualToString:@"playback.skipAdChapters"]) {
                    DyyinAdChapterEnabled=DyyinBool(@"playback.skipAdChapters"); DyyinAdChapterEpoch++;
                    DyyinDismissToast(@"adChapter"); DyyinAdChapterInstallKnown();
                }
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                DyyinAdChapterEpoch++; DyyinDismissToast(@"adChapter");
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([@[@"AWEPlayInteractionViewController",@"AWEPlayInteractionContext",@"AWEPlayVideoViewController"] containsObject:name]) {
                    dispatch_async(dispatch_get_main_queue(),^{ DyyinAdChapterInstallKnown(); }); break;
                }
            }
        }];
    });
    DyyinAdChapterEnabled=DyyinBool(@"playback.skipAdChapters"); DyyinAdChapterInstallKnown();
}
