// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCommentSort.h"
#import "DyyinCommentSortPolicy.h"
#import "DyyinCommentSortLayout.h"
#import "DyyinCore.h"
#import <math.h>
#import <string.h>

static char DyyinCommentSortSessionKey,DyyinCommentSortPanelKey,DYCSTokenKey;
static NSHashTable *DyyinCommentSortSessions;
static NSHashTable *DyyinCommentSortPanels;
static NSMutableSet *DYCSHooks;
static Class DYCSClass(NSString *module,NSString *name) {
    return NSClassFromString([module stringByAppendingFormat:@".%@",name]) ?:
        NSClassFromString([NSString stringWithFormat:@"_TtC%lu%@%lu%@",(unsigned long)module.length,module,(unsigned long)name.length,name]);
}
static BOOL DYCSSignature(Class cls,SEL selector,NSString *returns,NSArray<NSString *> *arguments) {
    Method method=class_getInstanceMethod(cls,selector); if (!method) return NO;
    NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (sig.numberOfArguments!=arguments.count+2 || sig.methodReturnType[0]!=returns.UTF8String[0]) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        char type=[sig getArgumentTypeAtIndex:i+2][0],expected=[arguments[i] UTF8String][0];
        if (expected=='B' ? (type!='B' && type!='c' && type!='C') : type!=expected) return NO;
    }
    return YES;
}
static NSString *DYCSToken(id object) {
    NSString *token=objc_getAssociatedObject(object,&DYCSTokenKey);
    if (!token) { token=NSUUID.UUID.UUIDString; objc_setAssociatedObject(object,&DYCSTokenKey,token,OBJC_ASSOCIATION_COPY_NONATOMIC); }
    return token;
}
static id DYCSComment(id value,NSUInteger depth) {
    Class cls=NSClassFromString(@"AWECommentModel");
    if (!value || depth>3) return nil;
    if (cls && [value isKindOfClass:cls]) return value;
    for (NSString *field in @[@"commentModel",@"model",@"data"]) {
        id child=DyyinRead(value,field);
        if (child && child!=value) { id result=DYCSComment(child,depth+1); if (result) return result; }
    }
    return nil;
}
static NSString *DYCSID(id value) {
    NSString *s=DyyinIdentifier(value);
    return s.length && s.length<=128 && ![@[@"0",@"-1"] containsObject:s] ? s : nil;
}
static NSString *DYCSParent(id model) {
    NSString *own=DYCSID(DyyinRead(model,@"commentID"));
    for (NSString *key in @[@"parentCommentID",@"replyID"]) {
        NSString *parent=DYCSID(DyyinRead(model,key));
        if (parent && ![parent isEqual:own]) return parent;
    }
    return nil;
}
static BOOL DYCSRoot(id model) { return ![DyyinRead(model,@"isSubComment") boolValue] && !DYCSParent(model); }
static BOOL DYCSSpecial(id model) {
    return [DyyinRead(model,@"isPin") boolValue] || [DyyinRead(model,@"isAdComment") boolValue] || [DyyinRead(model,@"isVideoTitle") boolValue];
}
static NSDictionary *DYCSDescriptor(id model,id value,NSString *fallback) {
    NSString *cid=DYCSID(DyyinRead(model,@"commentID"));
    NSString *work=DYCSID(DyyinRead(model,@"awemeID"));
    id images=DyyinRead(model,@"imageList");
    BOOL media=([images isKindOfClass:NSArray.class] && [images count]>0) ||
        [DyyinRead(model,@"isContainImage") boolValue] || [DyyinRead(model,@"isContainLivePhoto") boolValue];
    return @{@"key":cid && work ? [NSString stringWithFormat:@"%@/%@",work,cid] : fallback,
        @"value":value,@"movable":@(model && cid && work && !DYCSSpecial(model)),
        @"likes":DyyinRead(model,@"diggCount") ?: @(-1),@"time":DyyinRead(model,@"createTime") ?: @(-1),
        @"replies":DyyinRead(model,@"subCommentCount") ?: DyyinRead(model,@"subReplyCommentCount") ?: @(-1),@"media":@(media)};
}
@interface DyyinCommentSortSessionV103 : NSObject
@property(nonatomic,weak) id model;
@property(nonatomic,weak) UIViewController *controller;
@property(nonatomic,copy) NSString *work;
@property(nonatomic,strong) DyyinCommentSortOrderV103 *sections;
@property(nonatomic,strong) NSMapTable *rows;
@property(nonatomic) BOOL applying,pending,reset,active,busy,supported;
@property(nonatomic) NSUInteger eligible;
@end
@implementation DyyinCommentSortSessionV103
- (instancetype)init { if ((self=[super init])) { _sections=[DyyinCommentSortOrderV103 new]; _rows=[NSMapTable weakToStrongObjectsMapTable]; } return self; }
@end
static DyyinCommentSortSessionV103 *DyyinCommentSortSessionFor(id model) {
    if (!model) return nil;
    DyyinCommentSortSessionV103 *state=objc_getAssociatedObject(model,&DyyinCommentSortSessionKey);
    if (!state) { state=[DyyinCommentSortSessionV103 new]; state.model=model; objc_setAssociatedObject(model,&DyyinCommentSortSessionKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [DyyinCommentSortSessions addObject:state]; }
    return state;
}
static NSString *DYCSMode(NSString *work) {
    if (!DyyinBool(@"comments.sortEnabled") || !work.length) return @"default";
    id choices=[DyyinPreferences() objectForKey:@"comments.sortChoices"];
    id mode=[choices isKindOfClass:NSDictionary.class] ? choices[work] : nil;
    return DyyinCommentSortModeValid(mode) ? mode : @"default";
}
static void DYCSSaveMode(NSString *work,NSString *mode) {
    if (!work.length || !DyyinCommentSortModeValid(mode)) return;
    id raw=[DyyinPreferences() objectForKey:@"comments.sortChoices"];
    NSMutableDictionary *choices=[raw isKindOfClass:NSDictionary.class] ? [raw mutableCopy] : [NSMutableDictionary new];
    if ([mode isEqual:@"default"]) [choices removeObjectForKey:work]; else choices[work]=mode;
    while (choices.count>200) { NSString *key=choices.allKeys.firstObject; if ([key isEqual:work]) key=choices.allKeys.lastObject; [choices removeObjectForKey:key]; }
    DyyinSet(@"comments.sortChoices",choices);
}

static NSArray *DYCSArrangeRows(id section,NSArray *models,DyyinCommentSortSessionV103 *state,NSString *mode,BOOL reset) {
    NSMutableArray *groups=[NSMutableArray new]; NSMutableDictionary *group=nil;
    NSString *rootID=nil;
    for (id value in models) {
        id model=DYCSComment(value,0); if (!model) return models;
        if (DYCSRoot(model)) {
            rootID=DYCSID(DyyinRead(model,@"commentID")); if (!rootID) return models;
            group=[DYCSDescriptor(model,[NSMutableArray arrayWithObject:value],DYCSToken(value)) mutableCopy];
            [groups addObject:group];
        } else {
            if (!rootID || ![DYCSParent(model) isEqual:rootID]) return models;
            [group[@"value"] addObject:value];
        }
    }
    if (groups.count<2) return models;
    DyyinCommentSortOrderV103 *order=[state.rows objectForKey:section];
    if (!order) { order=[DyyinCommentSortOrderV103 new]; [state.rows setObject:order forKey:section]; }
    NSArray *sorted=[order arrange:groups mode:mode reset:reset];
    NSMutableArray *result=[NSMutableArray new];
    for (NSDictionary *entry in sorted) { [result addObjectsFromArray:entry[@"value"]]; if ([entry[@"movable"] boolValue]) state.eligible++; }
    return result;
}
static NSArray *DYCSArrange(NSArray *sections,DyyinCommentSortSessionV103 *state,BOOL delivery) {
    if (!state || state.applying) return sections;
    state.supported=NO; state.eligible=0;
    if (![sections isKindOfClass:NSArray.class] || sections.count>2048) return sections;
    if (!DyyinBool(@"comments.sortEnabled") && !state.active) return sections;
    NSMutableArray *info=[NSMutableArray new]; NSString *work=nil; NSUInteger modelCount=0;
    for (id section in sections) {
        id rows=DyyinRead(section,@"modelsArray");
        if (![rows isKindOfClass:NSArray.class]) rows=@[];
        modelCount+=[rows count]; if (modelCount>2048) return sections;
        id root=nil; NSUInteger roots=0; BOOL foreignReply=NO;
        for (id value in rows) {
            id model=DYCSComment(value,0); if (!model) continue;
            NSString *candidate=DYCSID(DyyinRead(model,@"awemeID"));
            if (candidate) { if (work && ![candidate isEqual:work]) return sections; work=candidate; }
            if (DYCSRoot(model)) { roots++; root=model; }
        }
        if (roots==1) for (id value in rows) {
            id model=DYCSComment(value,0);
            if (model && model!=root && !DYCSRoot(model) && ![DYCSParent(model) isEqual:DYCSID(DyyinRead(root,@"commentID"))]) foreignReply=YES;
        }
        [info addObject:@{@"section":section,@"rows":rows,@"root":root ?: NSNull.null,@"roots":@(roots),@"foreign":@(foreignReply)}];
    }
    if (!work.length) return sections;
    BOOL reset=(delivery && state.reset) || (state.work && ![state.work isEqual:work]);
    if (reset) { state.sections=[DyyinCommentSortOrderV103 new]; [state.rows removeAllObjects]; }
    state.work=work; if (delivery) state.reset=NO; state.supported=YES;
    NSString *mode=DYCSMode(work); BOOL wasActive=state.active; state.active=![mode isEqual:@"default"];
    BOOL baselineReset=reset || (!wasActive && !state.active);
    NSMutableArray *entries=[NSMutableArray new];
    state.applying=YES;
    @try {
        for (NSDictionary *item in info) {
            id section=item[@"section"],root=item[@"root"]==NSNull.null ? nil : item[@"root"];
            NSUInteger roots=[item[@"roots"] unsignedIntegerValue];
            if (roots==0 && [item[@"rows"] count]) {
                NSMutableDictionary *previous=entries.lastObject;
                NSString *parent=previous[@"rootID"]; BOOL allReplies=parent.length>0;
                for (id value in item[@"rows"]) {
                    id reply=DYCSComment(value,0);
                    if (!reply || ![DYCSParent(reply) isEqual:parent]) { allReplies=NO; break; }
                }
                if (allReplies) { [previous[@"value"] addObject:section]; continue; }

                previous[@"movable"]=@NO;
            }
            BOOL canMove=roots==1 && ![item[@"foreign"] boolValue];
            NSMutableDictionary *entry=[DYCSDescriptor(canMove ? root : nil,[NSMutableArray arrayWithObject:section],DYCSToken(section)) mutableCopy];
            if (canMove) entry[@"rootID"]=DYCSID(DyyinRead(root,@"commentID")) ?: @"";
            [entries addObject:entry];
        }
        NSMutableArray *result=[NSMutableArray new];
        for (NSDictionary *entry in [state.sections arrange:entries mode:mode reset:baselineReset]) {
            [result addObjectsFromArray:entry[@"value"]];
            if ([entry[@"movable"] boolValue]) state.eligible++;
        }
        return result;
    } @finally { state.applying=NO; }
}
static void DYCSApply(DyyinCommentSortSessionV103 *state) {
    if (!state || state.applying || state.busy || !NSThread.isMainThread) return;
    id model=state.model; NSArray *before=DyyinRead(model,@"sectionViewModelsArray");
    SEL update=NSSelectorFromString(@"updateBySectionViewModels:animated:sync:");
    if (![before isKindOfClass:NSArray.class] || !DYCSSignature(object_getClass(model),update,@"v",@[@"@",@"B",@"B"])) return;
    NSArray *after=DYCSArrange(before,state,NO);
    if (!state.supported || !state.work.length) return;
    NSString *mode=DYCSMode(state.work);
    state.applying=YES;
    @try {
        [UIView performWithoutAnimation:^{
            for (id section in after) {
                NSArray *rows=DyyinRead(section,@"modelsArray");
                SEL replace=NSSelectorFromString(@"replaceByModels:animated:sync:");
                if (![rows isKindOfClass:NSArray.class] || rows.count>2048 ||
                    !DYCSSignature(object_getClass(section),replace,@"v",@[@"@",@"B",@"B"])) continue;
                NSArray *arranged=DYCSArrangeRows(section,rows,state,mode,NO);
                if (![rows isEqualToArray:arranged])
                    ((void (*)(id,SEL,id,BOOL,BOOL))objc_msgSend)(section,replace,arranged,NO,YES);
            }
            if (![before isEqualToArray:after])
                ((void (*)(id,SEL,id,BOOL,BOOL))objc_msgSend)(model,update,after,NO,YES);
        }];
    } @finally { state.applying=NO; }
    if ([mode isEqual:@"default"]) [state.rows removeAllObjects];
}
static void DYCSSchedule(DyyinCommentSortSessionV103 *state) {
    if (!state || state.pending || state.applying || (!DyyinBool(@"comments.sortEnabled") && !state.active)) return;
    state.pending=YES; __weak DyyinCommentSortSessionV103 *weak=state;
    dispatch_async(dispatch_get_main_queue(),^{ DyyinCommentSortSessionV103 *current=weak; current.pending=NO; if (!current.busy) DYCSApply(current); });
}
static NSArray<UIView *> *DYCSViews(UIView *root) {
    if (!root) return @[];
    NSMutableArray<UIView *> *queue=[NSMutableArray arrayWithObject:root];
    for (NSUInteger i=0;i<queue.count && queue.count<240;i++) for (UIView *child in queue[i].subviews) { if (queue.count>=240) break; [queue addObject:child]; }
    return queue;
}
static UIViewController *DYCSListController(UIViewController *root) {
    Class cls=DYCSClass(@"AWECommentPanelListSwiftImpl",@"CommentViewController");
    NSMutableArray *queue=[NSMutableArray arrayWithObject:root];
    for (NSUInteger i=0;i<queue.count && queue.count<40;i++) {
        UIViewController *vc=queue[i]; if (cls && [vc isKindOfClass:cls]) return vc;
        for (UIViewController *child in vc.childViewControllers) { if (queue.count>=40) break; [queue addObject:child]; }
    }
    for (UIView *view in DYCSViews(root.viewIfLoaded)) for (UIResponder *next=view;next && next!=root;next=next.nextResponder)
        if (cls && [next isKindOfClass:cls]) return (UIViewController *)next;
    return nil;
}
#import "DyyinCommentSortAppearance.h"
#import "DyyinButtonAsset.h"
#import "DyyinCommentStyleEditor.h"

@interface DyyinCommentSortPanelV103 : NSObject
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,weak) UIView *anchor;
@property(nonatomic,weak) UIViewController *list;
@property(nonatomic,strong) UIButton *button;
@property(nonatomic,copy) NSString *menuKey,*displayedMode;
@property(nonatomic) BOOL scheduled,layingOut,offstage,holdingSlot,hadSlot;
@property(nonatomic) NSUInteger slotEpoch;
- (void)detach;
- (void)layoutAllowingHold:(BOOL)allowHold;
- (void)schedule;

- (void)layout;
@end
@implementation DyyinCommentSortPanelV103
- (void)schedule {
    if (self.scheduled) return;
    self.scheduled=YES; __weak DyyinCommentSortPanelV103 *weak=self;
    dispatch_async(dispatch_get_main_queue(),^{ weak.scheduled=NO; [weak layout]; });
}

- (void)detach {
    self.slotEpoch++; self.holdingSlot=NO; self.hadSlot=NO;
    if (self.button.superview) [self.button removeFromSuperview];
    self.anchor=nil; self.list=nil; self.menuKey=nil; self.displayedMode=nil;
}
- (void)layout { [self layoutAllowingHold:YES]; }
- (void)layoutAllowingHold:(BOOL)allowHold {
    if (self.layingOut) return;
    self.layingOut=YES;
    @try { [self layoutNowAllowingHold:allowHold]; } @finally { self.layingOut=NO; }
}
- (void)layoutNowAllowingHold:(BOOL)allowHold {
    UIViewController *owner=self.owner;
    UIView *root=owner.viewIfLoaded;
    if (!DyyinBool(@"comments.sortEnabled") || !owner || owner.isBeingDismissed || owner.isMovingFromParentViewController ||
        owner.navigationController.isBeingDismissed) { [self detach]; return; }
    if (!self.button && root) self.button=DyyinCreateCommentSortButton();
    if (self.offstage || !root.window || root.hidden || root.alpha<=.01 || owner.isBeingPresented || owner.presentedViewController) {
        self.slotEpoch++; self.holdingSlot=NO;
        DyyinPrepareCommentSortForTransition(root,self.button);
        if (self.button.superview) {
            self.hadSlot=YES;
            DyyinApplyCommentSortAppearance(self.button,self.displayedMode ?: @"default");
            DyyinApplyButtonAsset(self.button,DyyinSortButtonAssetKey(DyyinInterfaceStyle()));
        }
        return;
    }
    NSString *reason=nil; BOOL held=NO;
    UIView *anchor=DyyinLayoutCommentSortButton(owner.view,self.button,allowHold && self.hadSlot,&held,&reason);
    if (held) {

        if (!self.holdingSlot) {
            self.holdingSlot=YES; NSUInteger epoch=++self.slotEpoch;
            __weak DyyinCommentSortPanelV103 *weak=self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,160*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                DyyinCommentSortPanelV103 *panel=weak;
                if (!panel.holdingSlot || panel.slotEpoch!=epoch) return;
                panel.holdingSlot=NO;

                [panel layoutAllowingHold:DyyinCommentSortTrackingHeader(panel.owner.viewIfLoaded,panel.button)];
            });
        }
        return;
    }
    if (self.holdingSlot) self.slotEpoch++;
    self.holdingSlot=NO; self.hadSlot=anchor!=nil; self.anchor=anchor;
    if (!anchor) {  return; }

    UIViewController *list=self.list;
    if (!list || !list.viewIfLoaded.window || ![list.view isDescendantOfView:owner.view]) self.list=list=DYCSListController(owner);
    DyyinCommentSortSessionV103 *state=DyyinCommentSortSessionFor(DyyinRead(list,@"viewModel")); state.controller=list;
    if (!state.supported) DYCSArrange(DyyinRead(state.model,@"sectionViewModelsArray"),state,NO);

    NSString *work=state.supported ? state.work : @"";

    NSString *mode=state.work.length ? DYCSMode(state.work) : (self.displayedMode ?: @"default");
    self.displayedMode=mode;
    NSString *key=[NSString stringWithFormat:@"%@/%@/%@",work,mode,state ? DYCSToken(state.model) : @""];
    DyyinApplyCommentSortAppearance(self.button,mode);
    DyyinApplyButtonAsset(self.button,DyyinSortButtonAssetKey(DyyinInterfaceStyle()));
    if (![key isEqual:self.menuKey]) {
        self.button.accessibilityValue=[@{@"default":@"默认",@"popular":@"点赞最多",@"newest":@"时间最近",@"replies":@"回复最多",@"media":@"图片实况"} objectForKey:mode];
        self.menuKey=key; NSMutableArray *actions=[NSMutableArray new];
        NSArray *options=@[@[@"popular",@"点赞最多",@"hand.thumbsup"],@[@"replies",@"回复最多",@"bubble.left.and.bubble.right"],@[@"newest",@"时间最近",@"clock"],@[@"media",@"图片实况",@"photo.on.rectangle"],@[@"default",@"恢复默认",@"arrow.uturn.backward"]];
        __weak DyyinCommentSortPanelV103 *weak=self; __weak DyyinCommentSortSessionV103 *weakState=state;
        for (NSArray *option in options) {
            UIAction *action=[UIAction actionWithTitle:option[1] image:DyyinCommentSortSymbol(option[2]) identifier:nil handler:^(__unused UIAction *a) {
                DyyinCommentSortSessionV103 *current=weakState;
                if (!DyyinBool(@"comments.sortEnabled") || !weak.owner.viewIfLoaded.window || !work.length || !current.supported || ![current.work isEqual:work]) return;
                DYCSSaveMode(work,option[0]); DYCSApply(current); weak.menuKey=nil; [weak layout];
                if (!current.eligible) DyyinToast(@"当前列表暂无可排序的评论");
            }];
            action.state=[mode isEqual:option[0]] ? UIMenuElementStateOn : UIMenuElementStateOff;
            if (!work.length) action.attributes=UIMenuElementAttributesDisabled;
            [actions addObject:action];
        }
        [actions addObject:[UIAction actionWithTitle:@"排序按钮外观…" image:DyyinCommentSortSymbol(@"paintbrush") identifier:nil handler:^(__unused UIAction *action) {
            UIViewController *owner=weak.owner;
            if (owner.viewIfLoaded.window) DyyinPresentCommentSortAppearanceEditor(owner);
        }]];
        self.button.menu=[UIMenu menuWithTitle:@"已加载评论 · 图片与实况优先" children:actions];
    }
}
@end
static DyyinCommentSortPanelV103 *DYCSPanel(UIViewController *vc) {
    DyyinCommentSortPanelV103 *panel=objc_getAssociatedObject(vc,&DyyinCommentSortPanelKey);
    if (!panel && DyyinBool(@"comments.sortEnabled")) {
        panel=[DyyinCommentSortPanelV103 new]; panel.owner=vc; objc_setAssociatedObject(vc,&DyyinCommentSortPanelKey,panel,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [DyyinCommentSortPanels addObject:panel];
    }
    return panel;
}
static void DYCSLayout(UIViewController *vc) {
    [DYCSPanel(vc) layout];
}
static void DYCSNativeAnchorDidLayout(UIView *view) {
    if (!DyyinBool(@"comments.sortEnabled") || !view.superview ||
        ![@[@"CommentPanelMagnifyButton",@"CommentPanelShrinkButton",@"CommentPanelCloseButton"] containsObject:view.accessibilityIdentifier]) return;
    Class container=DYCSClass(@"AWECommentPanelContainerSwiftImpl",@"CommentContainerInnerViewController");
    UIResponder *next=view;
    for (NSUInteger depth=0;next && depth<40;depth++,next=next.nextResponder)
        if (container && [next isKindOfClass:container]) { DYCSLayout((UIViewController *)next); break; }
}
static void DYCSHookVoid(Class cls,NSString *name,void (^after)(id)) {
    SEL selector=NSSelectorFromString(name); NSString *key=[NSString stringWithFormat:@"%@/%@",NSStringFromClass(cls),name];
    if (!cls || [DYCSHooks containsObject:key] || !DYCSSignature(cls,selector,@"v",@[])) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id object) { ((void (*)(id,SEL))original)(object,selector); if (NSThread.isMainThread) after(object); });
    if (DyyinHook(cls,selector,replacement,&original)) [DYCSHooks addObject:key]; else imp_removeBlock(replacement);
}
void DyyinInstallCommentSort(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallCommentSort(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DYCSHooks=[NSMutableSet new]; DyyinCommentSortSessions=[NSHashTable weakObjectsHashTable]; DyyinCommentSortPanels=[NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (!key.length || [key hasPrefix:@"comments.sort"] || [key isEqual:@"appearance"]) {
                DyyinCommentSortInvalidateAppearance();
                for (DyyinCommentSortSessionV103 *state in DyyinCommentSortSessions.allObjects) DYCSSchedule(state);
                for (DyyinCommentSortPanelV103 *panel in DyyinCommentSortPanels.allObjects) { panel.menuKey=nil; [panel layout]; }
            }
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) if ([name containsString:@"CommentViewModel"] || [name containsString:@"CommentContainerInnerViewController"] || [name containsString:@"CommentInteractionBaseButton"]) {
                dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallCommentSort(); }); break;
            }
        }];
    });
    Class container=DYCSClass(@"AWECommentPanelContainerSwiftImpl",@"CommentContainerInnerViewController");
    DYCSHookVoid(container,@"viewDidLayoutSubviews",^(id object){ DYCSLayout(object); });

    Class anchorClass=DYCSClass(@"AWECommentSwiftBizUI",@"CommentInteractionBaseButton");
    for (NSString *name in @[@"didMoveToWindow",@"layoutSubviews"])
        DYCSHookVoid(anchorClass,name,^(id object){ DYCSNativeAnchorDidLayout(object); });
    for (NSString *name in @[@"viewWillDisappear:",@"viewDidDisappear:",@"viewWillAppear:",@"viewDidAppear:"]) {
        SEL selector=NSSelectorFromString(name); NSString *key=[@"panel/" stringByAppendingString:name];
        if (!container || [DYCSHooks containsObject:key] || !DYCSSignature(container,selector,@"v",@[@"B"])) continue;
        BOOL appeared=[name isEqual:@"viewDidAppear:"];
        BOOL willAppear=[name isEqual:@"viewWillAppear:"];
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(UIViewController *vc,BOOL animated) {
            DyyinCommentSortPanelV103 *panel=NSThread.isMainThread ? DYCSPanel(vc) : nil;
            if (panel && !appeared) {
                panel.offstage=YES;
                [panel layout];
            }
            ((void (*)(id,SEL,BOOL))original)(vc,selector,animated);
            if (!NSThread.isMainThread) return;
            if (appeared || willAppear) {
                panel.offstage=!appeared;
                [panel layout];
                if (appeared) [panel schedule];
            } else if (vc.isBeingDismissed || vc.isMovingFromParentViewController || vc.navigationController.isBeingDismissed) {
                [panel detach];
            }
        });
        if (DyyinHook(container,selector,replacement,&original)) [DYCSHooks addObject:key]; else imp_removeBlock(replacement);
    }
    Class model=DYCSClass(@"AWECommentPanelListSwiftImpl",@"CommentViewModel");

    for (NSString *name in @[@"replaceBySectionViewModels:",@"replaceBySectionViewModels:sync:",
        @"bdv_replaceBySectionViewModels:sync:",@"updateBySectionViewModels:",
        @"updateBySectionViewModels:animated:",@"updateBySectionViewModels:animated:sync:"]) {
        SEL selector=NSSelectorFromString(name);
        NSUInteger count=[[name componentsSeparatedByString:@":"] count]-1;
        NSArray *args=count==1 ? @[@"@"] : count==2 ? @[@"@",@"B"] : @[@"@",@"B",@"B"];
        if (!model || [DYCSHooks containsObject:name] || !DYCSSignature(model,selector,@"v",args)) continue;
        __block IMP original=NULL;
        id (^arrange)(id,id)=^id(id object,id incoming) {
            if (!NSThread.isMainThread) return incoming;
            @try { return DYCSArrange(incoming,DyyinCommentSortSessionFor(object),YES); } @catch (__unused NSException *e) { return incoming; }
        };
        IMP replacement;
        if (count==1) replacement=imp_implementationWithBlock(^(id object,id incoming) {
            ((void (*)(id,SEL,id))original)(object,selector,arrange(object,incoming));
            if (NSThread.isMainThread) DYCSSchedule(DyyinCommentSortSessionFor(object));
        });
        else if (count==2) replacement=imp_implementationWithBlock(^(id object,id incoming,BOOL flag) {
            ((void (*)(id,SEL,id,BOOL))original)(object,selector,arrange(object,incoming),flag);
            if (NSThread.isMainThread) DYCSSchedule(DyyinCommentSortSessionFor(object));
        });
        else replacement=imp_implementationWithBlock(^(id object,id incoming,BOOL animated,BOOL sync) {
            ((void (*)(id,SEL,id,BOOL,BOOL))original)(object,selector,arrange(object,incoming),animated,sync);
            if (NSThread.isMainThread) DYCSSchedule(DyyinCommentSortSessionFor(object));
        });
        if (DyyinHook(model,selector,replacement,&original)) [DYCSHooks addObject:name]; else imp_removeBlock(replacement);
    }
    SEL setter=NSSelectorFromString(@"setSectionViewModelsArray:");
    if (model && ![DYCSHooks containsObject:@"sections"] && DYCSSignature(model,setter,@"v",@[@"@"])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object,id incoming) {
            ((void (*)(id,SEL,id))original)(object,setter,incoming);
            if (NSThread.isMainThread) {
                DyyinCommentSortSessionV103 *state=DyyinCommentSortSessionFor(object);
                if (!state.applying && state.reset) @try { DYCSArrange(incoming,state,YES); } @catch (__unused NSException *e) {}
                DYCSSchedule(state);
            }
        });
        if (DyyinHook(model,setter,replacement,&original)) [DYCSHooks addObject:@"sections"]; else imp_removeBlock(replacement);
    }

    SEL fetch=NSSelectorFromString(@"fetchListData");
    if (model && ![DYCSHooks containsObject:@"fetch"] && DYCSSignature(model,fetch,@"v",@[])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object) { if (NSThread.isMainThread) DyyinCommentSortSessionFor(object).reset=YES; ((void (*)(id,SEL))original)(object,fetch); });
        if (DyyinHook(model,fetch,replacement,&original)) [DYCSHooks addObject:@"fetch"]; else imp_removeBlock(replacement);
    }
    Class list=DYCSClass(@"AWECommentPanelListSwiftImpl",@"CommentViewController");
    for (NSString *name in @[@"listWillPerformBatchUpdatesWithCollectionView:",@"listWillReloadDataWithCollectionView:",@"listDidPerformBatchUpdatesWithCollectionView:",@"listDidReloadDataWithCollectionView:"]) {
        SEL selector=NSSelectorFromString(name); if (!list || [DYCSHooks containsObject:name] || !DYCSSignature(list,selector,@"v",@[@"@"])) continue;
        BOOL begin=[name hasPrefix:@"listWill"];
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object,id view) {
            DyyinCommentSortSessionV103 *state=NSThread.isMainThread ? DyyinCommentSortSessionFor(DyyinRead(object,@"viewModel")) : nil;
            if (begin) state.busy=YES;
            ((void (*)(id,SEL,id))original)(object,selector,view);
            if (!begin && NSThread.isMainThread) {
                state.busy=NO; DYCSSchedule(state);
                for (DyyinCommentSortPanelV103 *panel in DyyinCommentSortPanels.allObjects)
                    if (!panel.list || panel.list==object) [panel schedule];
            }
        });
        if (DyyinHook(list,selector,replacement,&original)) [DYCSHooks addObject:name]; else imp_removeBlock(replacement);
    }

    DyyinRecordHook(@"评论排序 / 列表",[DYCSHooks containsObject:@"sections"]);
    DyyinRecordHook(@"评论排序 / 入口",container && [DYCSHooks containsObject:[NSString stringWithFormat:@"%@/viewDidLayoutSubviews",NSStringFromClass(container)]]);
}
