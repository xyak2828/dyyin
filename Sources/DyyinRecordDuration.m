// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRecordDuration.h"
#import "DyyinRecordDurationPolicy.h"
#import "DyyinCore.h"
#import <string.h>

static char DYRStateKey;
static NSMutableSet *DYRHooks;
static NSHashTable *DYRStates;
@interface DyyinRecordDurationStateV103 : NSObject
@property(nonatomic,weak) id service;
@property(nonatomic,weak) id repository;
@property(nonatomic,weak) id context;
@property(nonatomic) double original;
@property(nonatomic,copy) NSString *denial;
@property(nonatomic) BOOL owned,busy,assetLimited,restoring,suspended;
@end
@implementation DyyinRecordDurationStateV103
@end
static DyyinRecordDurationStateV103 *DYRState(id service) {
    if (!service) return nil;
    DyyinRecordDurationStateV103 *state=objc_getAssociatedObject(service,&DYRStateKey);
    if (!state) { state=[DyyinRecordDurationStateV103 new]; state.service=service;
        objc_setAssociatedObject(service,&DYRStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [DYRStates addObject:state]; }
    return state;
}
static BOOL DYRSignature(Class cls,NSString *name,NSString *returns,NSArray *arguments) {
    Method method=class_getInstanceMethod(cls,NSSelectorFromString(name)); if (!method) return NO;
    NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (sig.methodReturnType[0]!=returns.UTF8String[0] || sig.numberOfArguments!=arguments.count+2) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        char type=[sig getArgumentTypeAtIndex:i+2][0],expected=[arguments[i] UTF8String][0];
        if (expected=='B' ? (type!='B' && type!='c' && type!='C') : type!=expected) return NO;
    }
    return YES;
}
static BOOL DYRFlag(id object,NSString *field) { id value=DyyinRead(object,field); return [value isKindOfClass:NSNumber.class] && [value boolValue]; }
static BOOL DYRPresent(id object,NSString *field) {
    id value=DyyinRead(object,field);
    return [value isKindOfClass:NSString.class] ? [value length]>0 : value && value!=NSNull.null;
}
static BOOL DYRSoundtrackPresent(id music) {
    return DYRPresent(music,@"music") || DYRPresent(music,@"bgmAsset") || DYRPresent(music,@"bgmAssetURL") ||
        DYRPresent(music,@"musicModel") || DYRPresent(music,@"selectedMusic") || DYRPresent(music,@"musicAsset") ||
        DYRPresent(music,@"bgmURL") || DYRPresent(music,@"musicURL") || DYRPresent(music,@"rearApplyMusic") || DYRPresent(music,@"editPageNeedDelayLoadMusicId") || DYRFlag(music,@"hasClipMusic");
}
NSDictionary *DyyinRecordSoundtrackState(id repository) {
    id music=DyyinRead(repository,@"repoMusic");
    NSMutableDictionary *details=[@{@"repository_found":@(repository!=nil),@"music_repo_found":@(music!=nil),
        @"soundtrack_present":@(DYRSoundtrackPresent(music)),@"music_selected":@(DYRPresent(music,@"music")),
        @"asset_present":@(DYRPresent(music,@"bgmAsset") || DYRPresent(music,@"bgmAssetURL")),
        @"extended_duration_enabled":@(DyyinBool(@"record.extendedDuration"))} mutableCopy];
    for (NSString *key in @[@"musicVolume",@"shouldRemoveMusicBeforeEditPage",@"disableMusicModule"]) {
        id value=DyyinRead(music,key);
        if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) details[key]=value;
    }
    id duration=DyyinRead(DyyinRead(repository,@"repoContext"),@"maxDuration");
    if ([duration isKindOfClass:NSNumber.class] && isfinite([duration doubleValue])) details[@"max_duration"]=duration;
    return details;
}

static BOOL DYRAllowed(id service,DyyinRecordDurationStateV103 *state,double original) {
    if (state.suspended) { state.denial=@"outside_recorder"; return NO; }
    id repo=DyyinRead(service,@"publishModel"),context=DyyinRead(repo,@"repoContext");
    id modeService=DyyinRead(service,@"switchModeService");
    id mode=DyyinRead(modeService,@"changingToMode") ?: DyyinRead(modeService,@"currentRecordMode");
    if (!repo || !context || !mode) { state.denial=@"mode_not_ready"; return NO; }

    id music=DyyinRead(repo,@"repoMusic"), draft=DyyinRead(repo,@"repoDraft");
    if (DYRSoundtrackPresent(music) || DYRFlag(draft,@"isDraft") || DYRFlag(draft,@"isBackUp") ||
        DYRFlag(context,@"isDraft") || DYRFlag(context,@"isFromDraft") || DYRFlag(context,@"isReedit")) {
        state.denial=@"soundtrack_duration"; return NO;
    }
    BOOL special=NO;
    for (NSString *field in @[@"isMVVideo",@"isKaraokeAudio",@"isKaraokeOfficialBGVideo",@"isImageAlbumOnly",@"isReedit",@"isFromMomentFeed",@"isIMRecord",@"isLive",@"isLivePhoto",@"isSystemLivePhoto",@"isMomentLivePhoto"])
        special |= DYRFlag(context,field);
    special |= DYRFlag(DyyinRead(repo,@"repoDuet"),@"isDuet") || DYRFlag(DyyinRead(repo,@"repoDuet"),@"isDuetSing");
    special |= DYRFlag(DyyinRead(repo,@"repoCutSame"),@"isCutSame") || DYRFlag(DyyinRead(repo,@"repoCutSame"),@"isNLECutSame");
    special |= DYRFlag(DyyinRead(repo,@"repoTemplateVideo"),@"hasTemplateVideo");
    special |= DYRPresent(DyyinRead(repo,@"repoIM"),@"toConversationID") || DYRPresent(DyyinRead(repo,@"repoIM"),@"toUserID");
    special |= DYRPresent(DyyinRead(repo,@"repoLive"),@"liveRoomId") || DYRPresent(DyyinRead(repo,@"repoLive"),@"liveFragmentId");
    special |= DYRPresent(DyyinRead(repo,@"repoMV"),@"templateModelId") || DYRPresent(DyyinRead(repo,@"repoMV"),@"mvID");
    special |= [DyyinRead(DyyinRead(repo,@"repoGame"),@"gameType") integerValue]!=0;
    BOOL video=DYRFlag(mode,@"isVideo") || DYRFlag(mode,@"onlySupportRecordVideo");
    BOOL photo=DYRFlag(mode,@"isPhoto"),fixed=DYRFlag(service,@"isFixedMaxDuration") && !state.owned;
    state.denial=!DyyinBool(@"record.extendedDuration") ? @"disabled" : !video || photo ? @"non_video_mode" :
        special ? @"special_scene" : state.assetLimited ? @"asset_limit" : fixed ? @"native_fixed_limit" : @"invalid_native_duration";
    return DyyinRecordDurationEligible(DyyinBool(@"record.extendedDuration"),video,photo,special,state.assetLimited,fixed,original);
}
static BOOL DYRMatches(DyyinRecordDurationStateV103 *state) {
    return state.repository && state.context && DyyinRead(state.service,@"publishModel")==state.repository &&
        DyyinRead(state.repository,@"repoContext")==state.context;
}
static BOOL DYRHasLimit(id context) {
    id value=DyyinRead(context,@"maxDuration");
    return [value isKindOfClass:NSNumber.class] && fabs([value doubleValue]-DYYIN_RECORD_MAX_SECONDS)<.01;
}
static BOOL DYRWriteContext(DyyinRecordDurationStateV103 *state,double value) {
    id context=state.context; SEL setter=NSSelectorFromString(@"setMaxDuration:");
    if (!DYRSignature(object_getClass(context),@"setMaxDuration:",@"v",@[@"d"])) return NO;
    ((void (*)(id,SEL,double))objc_msgSend)(context,setter,value);
    return fabs([DyyinRead(context,@"maxDuration") doubleValue]-value)<.01;
}
static void DYRNotify(DyyinRecordDurationStateV103 *state) {
    id handlers=DyyinRead(state.service,@"durationHandlers");
    if (![handlers isKindOfClass:NSHashTable.class] && ![handlers isKindOfClass:NSArray.class] && ![handlers isKindOfClass:NSSet.class]) return;
    NSArray *snapshot=[handlers isKindOfClass:NSArray.class] ? [handlers copy] : [handlers allObjects];
    SEL selector=NSSelectorFromString(@"didSetMaxDuration:");
    for (id handler in snapshot) if (DYRSignature(object_getClass(handler),@"didSetMaxDuration:",@"v",@[@"d"]))
        ((void (*)(id,SEL,double))objc_msgSend)(handler,selector,DYYIN_RECORD_MAX_SECONDS);
}
static void DYRRestore(DyyinRecordDurationStateV103 *state) {
    if (!state.owned || state.busy || !NSThread.isMainThread) return;
    BOOL ours=DYRMatches(state) && DYRFlag(state.service,@"isFixedMaxDuration") && DYRHasLimit(state.context);
    state.owned=NO;
    if (!ours || !isfinite(state.original) || state.original<=0) return;
    state.busy=YES; state.restoring=YES;
    @try {
        ((void (*)(id,SEL,double))objc_msgSend)(state.service,NSSelectorFromString(@"startFixedMaxDurationMode:"),state.original);

        ((void (*)(id,SEL))objc_msgSend)(state.service,NSSelectorFromString(@"endFixedMaxDurationMode"));
    } @finally { state.restoring=NO; state.busy=NO; }

}
static void DYRApply(id service) {
    if (!NSThread.isMainThread || !service) return;
    if (!DyyinBool(@"record.extendedDuration")) { DYRRestore(objc_getAssociatedObject(service,&DYRStateKey)); return; }
    DyyinRecordDurationStateV103 *state=DYRState(service); if (state.busy) return;
    if (state.owned && (!DYRMatches(state) || !DYRFlag(service,@"isFixedMaxDuration"))) state.owned=NO;
    if (state.owned) {
        if (!DYRAllowed(service,state,state.original)) { DYRRestore(state);  return; }
        if (DYRHasLimit(state.context)) {  return; }
        state.busy=YES;
        @try { if (DYRWriteContext(state,DYYIN_RECORD_MAX_SECONDS)) DYRNotify(state); }
        @finally { state.busy=NO; }
        return;
    }
    id duration=DyyinRead(service,@"videoMaxDuration");
    if (![duration isKindOfClass:NSNumber.class] || !DYRAllowed(service,state,[duration doubleValue])) {  return; }
    id repo=DyyinRead(service,@"publishModel"),context=DyyinRead(repo,@"repoContext");
    if (!DYRSignature(object_getClass(context),@"maxDuration",@"d",@[]) ||
        !DYRSignature(object_getClass(context),@"setMaxDuration:",@"v",@[@"d"])) return;
    state.original=[duration doubleValue]; state.repository=repo; state.context=context;
    state.owned=YES; state.busy=YES;
    @try {

        ((void (*)(id,SEL,double))objc_msgSend)(service,NSSelectorFromString(@"startFixedMaxDurationMode:"),DYYIN_RECORD_MAX_SECONDS);
        if (!DYRMatches(state) || !DYRFlag(service,@"isFixedMaxDuration")) state.owned=NO;
        else if (DYRWriteContext(state,DYYIN_RECORD_MAX_SECONDS)) DYRNotify(state);
        else state.owned=NO;
    } @finally { state.busy=NO; }

}
static id DYRFlowConfig(id flow) {
    id config=DyyinRead(flow,@"recordConfigService");
    Class cls=NSClassFromString(@"ACCRecordConfigServiceImpl");
    return cls && [config isKindOfClass:cls] && DyyinRead(flow,@"repository") &&
        DyyinRead(flow,@"repository")==DyyinRead(config,@"publishModel") ? config : nil;
}
static void DYRPrepareFlow(id flow) {
    if (!NSThread.isMainThread) return;
    id config=DYRFlowConfig(flow); if (!config) return;
    DyyinRecordDurationStateV103 *state=DYRState(config);
    if (!state.busy) DYRApply(config);
    else if (state.owned && !state.restoring && DYRMatches(state) && DYRAllowed(config,state,state.original)) {

        DYRWriteContext(state,DYYIN_RECORD_MAX_SECONDS);
    }
}
static void DYRHookVoid(Class cls,NSString *name,void (^before)(id),void (^after)(id)) {
    NSString *key=[NSString stringWithFormat:@"%@/%@",NSStringFromClass(cls),name];
    if (!cls || [DYRHooks containsObject:key] || !DYRSignature(cls,name,@"v",@[])) return;
    SEL selector=NSSelectorFromString(name); __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id object) {
        if (NSThread.isMainThread && before) before(object);
        ((void (*)(id,SEL))original)(object,selector);
        if (NSThread.isMainThread && after) after(object);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DYRHooks addObject:key]; else imp_removeBlock(replacement);
}
void DyyinInstallRecordDuration(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallRecordDuration(); }); return; }
    if (!DyyinBool(@"record.extendedDuration")) return;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DYRHooks=[NSMutableSet new]; DYRStates=[NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (!key.length || [key isEqual:@"record.extendedDuration"]) for (DyyinRecordDurationStateV103 *state in DYRStates.allObjects) {
                if (!DyyinBool(@"record.extendedDuration")) DYRRestore(state);
            }
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) if ([name isEqual:@"ACCRecordConfigServiceImpl"] || [name isEqual:@"ACCRecordSwitchModeServiceImpl"] || [name isEqual:@"ACCRecordFlowServiceImpl"] || [name isEqual:@"ACCRecordFlowComponent"]) {
                dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallRecordDuration(); }); break;
            }
        }];
    });
    Class cls=NSClassFromString(@"ACCRecordConfigServiceImpl");
    if (!DYRSignature(cls,@"startFixedMaxDurationMode:",@"v",@[@"d"]) ||
        !DYRSignature(cls,@"endFixedMaxDurationMode",@"v",@[]) || !DYRSignature(cls,@"videoMaxDuration",@"d",@[])) return;
    NSString *name=@"configPublishModelMaxDurationWithAsset:showRecordLengthTipBlock:isFirstEmbed:";
    SEL selector=NSSelectorFromString(name);
    if (![DYRHooks containsObject:name] && DYRSignature(cls,name,@"v",@[@"@",@"B",@"B"])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id service,id asset,BOOL tip,BOOL first) {
            DyyinRecordDurationStateV103 *state=NSThread.isMainThread ? DYRState(service) : nil;
            if (!state.busy) DYRRestore(state);
            BOOL nested=state.busy;
            if (state && !state.restoring) state.assetLimited=asset!=nil;
            state.busy=YES;
            @try { ((void (*)(id,SEL,id,BOOL,BOOL))original)(service,selector,asset,tip,first); }
            @finally { state.busy=nested; }
            if (state && !state.busy) DYRApply(service);
        });
        if (DyyinHook(cls,selector,replacement,&original)) [DYRHooks addObject:name]; else imp_removeBlock(replacement);
    }
    for (NSString *method in @[@"setupInitialConfig",@"configPublishModelMaxDurationAfterCameraSetMusic"]) {
        SEL action=NSSelectorFromString(method);
        if ([DYRHooks containsObject:method] || !DYRSignature(cls,method,@"v",@[])) continue;
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id service) {
            DyyinRecordDurationStateV103 *state=NSThread.isMainThread ? DYRState(service) : nil;
            if (!state.busy) DYRRestore(state);
            BOOL nested=state.busy; state.busy=YES;
            @try { ((void (*)(id,SEL))original)(service,action); }
            @finally { state.busy=nested; }

            if (state && !state.busy && ![method isEqual:@"configPublishModelMaxDurationAfterCameraSetMusic"]) DYRApply(service);
        });
        if (DyyinHook(cls,action,replacement,&original)) [DYRHooks addObject:method]; else imp_removeBlock(replacement);
    }
    Class switchClass=NSClassFromString(@"ACCRecordSwitchModeServiceImpl");
    NSString *switchName=@"p_switchMode:oldMode:"; SEL switchSelector=NSSelectorFromString(switchName);
    if (![DYRHooks containsObject:switchName] && DYRSignature(switchClass,switchName,@"v",@[@"@",@"@"])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id service,id next,id previous) {
            id config=DyyinRead(service,@"configService");
            BOOL matched=NSThread.isMainThread && [config isKindOfClass:cls];
            DyyinRecordDurationStateV103 *state=matched ? DYRState(config) : nil;
            DYRRestore(state); BOOL nested=state.busy; state.busy=YES;
            @try { ((void (*)(id,SEL,id,id))original)(service,switchSelector,next,previous); }
            @finally { state.busy=nested; }
            if (matched && !state.busy) DYRApply(config);
        });
        if (DyyinHook(switchClass,switchSelector,replacement,&original)) [DYRHooks addObject:switchName]; else imp_removeBlock(replacement);
    }

    SEL fixed=NSSelectorFromString(@"startFixedMaxDurationMode:");
    if (![DYRHooks containsObject:@"fixed"]) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id service,double seconds) {
            DyyinRecordDurationStateV103 *state=NSThread.isMainThread ? DYRState(service) : nil;
            if (!state.busy) state.owned=NO;
            ((void (*)(id,SEL,double))original)(service,fixed,seconds);
        });
        if (DyyinHook(cls,fixed,replacement,&original)) [DYRHooks addObject:@"fixed"]; else imp_removeBlock(replacement);
    }
    DYRHookVoid(cls,@"endFixedMaxDurationMode",^(id service) {
        DyyinRecordDurationStateV103 *state=DYRState(service); if (!state.busy) state.owned=NO;
    },nil);
    SEL maximum=NSSelectorFromString(@"videoMaxDuration");
    if (![DYRHooks containsObject:@"maximum"]) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^double(id service) {
            double native=((double (*)(id,SEL))original)(service,maximum);
            DyyinRecordDurationStateV103 *state=objc_getAssociatedObject(service,&DYRStateKey);
            return NSThread.isMainThread && state.owned && !state.restoring && DYRMatches(state) &&
                DYRHasLimit(state.context) && DYRAllowed(service,state,state.original) ? DYYIN_RECORD_MAX_SECONDS : native;
        });
        if (DyyinHook(cls,maximum,replacement,&original)) [DYRHooks addObject:@"maximum"]; else imp_removeBlock(replacement);
    }
    Class flow=NSClassFromString(@"ACCRecordFlowServiceImpl");
    DYRHookVoid(flow,@"setupMaxLimitTime",^(id object){ DYRPrepareFlow(object); },nil);
    NSString *startName=@"startRecordWithDelayRecord:";
    if (![DYRHooks containsObject:startName] && DYRSignature(flow,startName,@"v",@[@"B"])) {
        SEL start=NSSelectorFromString(startName); __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object,BOOL delayed) {
            DYRPrepareFlow(object);
            ((void (*)(id,SEL,BOOL))original)(object,start,delayed);
        });
        if (DyyinHook(flow,start,replacement,&original)) [DYRHooks addObject:startName]; else imp_removeBlock(replacement);
    }
    Class component=NSClassFromString(@"ACCRecordFlowComponent");
    SEL didSet=NSSelectorFromString(@"didSetMaxDuration:");
    if (![DYRHooks containsObject:@"didSet"] && DYRSignature(component,@"didSetMaxDuration:",@"v",@[@"d"])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object,double seconds) {
            id flowService=DyyinRead(object,@"flowService");
            if (NSThread.isMainThread && DyyinRead(object,@"repository")==DyyinRead(flowService,@"repository")) {
                DYRPrepareFlow(flowService);
                id config=DYRFlowConfig(flowService);
                DyyinRecordDurationStateV103 *state=objc_getAssociatedObject(config,&DYRStateKey);
                if (state.owned && !state.restoring && DYRMatches(state) && DYRHasLimit(state.context) &&
                    DYRAllowed(config,state,state.original)) seconds=DYYIN_RECORD_MAX_SECONDS;
            }
            ((void (*)(id,SEL,double))original)(object,didSet,seconds);
        });
        if (DyyinHook(component,didSet,replacement,&original)) [DYRHooks addObject:@"didSet"]; else imp_removeBlock(replacement);
    }
    void (^leave)(id)=^(id object) {
        id config=DYRFlowConfig(DyyinRead(object,@"flowService"));
        DyyinRecordDurationStateV103 *state=config ? DYRState(config) : nil;
        DYRRestore(state); state.suspended=YES;
    };
    DYRHookVoid(component,@"componentWillUnmount",leave,nil);
    DYRHookVoid(component,@"componentDidAppear",nil,^(id object) {
        id config=DYRFlowConfig(DyyinRead(object,@"flowService"));
        if (config) { DYRState(config).suspended=NO; DYRApply(config); }
    });
    SEL nextPage=NSSelectorFromString(@"flowServiceWillEnterNextPageWithMode:");
    if (![DYRHooks containsObject:@"nextPage"] && DYRSignature(component,@"flowServiceWillEnterNextPageWithMode:",@"v",@[@"@"])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object,id mode) {
            if (NSThread.isMainThread) leave(object);
            ((void (*)(id,SEL,id))original)(object,nextPage,mode);
        });
        if (DyyinHook(component,nextPage,replacement,&original)) [DYRHooks addObject:@"nextPage"]; else imp_removeBlock(replacement);
    }

    DyyinRecordHook(@"拍摄时长 / 99999 秒",[DYRHooks containsObject:name] &&
        [DYRHooks containsObject:@"ACCRecordFlowServiceImpl/setupMaxLimitTime"]);
}
