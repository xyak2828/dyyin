// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansUI.h"
#import "DyyinFansLevelBadge.h"
#import "DyyinEnhancements.h"
static char DyyinFansProfileButtonKeyStorage;
static const void *DyyinFansProfileButtonKey = &DyyinFansProfileButtonKeyStorage;
static NSHashTable *DyyinFansProfileOwners;
static char DyyinFansConfiguredPersonKey;
static char DyyinFansProfileBindQueuedKey;
static char DyyinFansProfileBindTimeKey;
static NSDictionary *DyyinFansProfilePerson(id owner) {
    if (!owner) return nil;
    NSDictionary *configured=objc_getAssociatedObject(owner,&DyyinFansConfiguredPersonKey);
    NSDictionary *person=nil;
        id context=DyyinFansFirst(owner,@[@"context",@"profileContext"]);
        id header=DyyinFansRead(owner,@"headerView");
        id headerContext=DyyinFansFirst(header,@[@"context",@"profileContext"]);
        id model=DyyinFansRead(owner,@"profileUser") ?: DyyinFansFirst(context,@[@"userModel",@"user"]) ?: DyyinFansRead(owner,@"userModel") ?: DyyinFansFirst(headerContext,@[@"userModel",@"user"]);
        person=DyyinFansPerson(model);
        if (!person) {
            NSString *uid=DyyinFansString(DyyinFansFirst(context,@[@"userId",@"userID"]) ?: DyyinFansFirst(headerContext,@[@"userId",@"userID"]) ?: DyyinFansRead(owner,@"userId"));
            if (DyyinFansUID(uid)) person=DyyinFansPerson(@{@"uid":uid});
        }
    if (person && configured && DyyinFansSamePerson(person,configured)) {
        NSMutableDictionary *merged=[configured mutableCopy];
        for (NSString *key in person) if ([person[key] isKindOfClass:NSString.class] && [person[key] length]) merged[key]=person[key];
        return merged;
    }
    if ([owner respondsToSelector:NSSelectorFromString(@"profileUser")]) return person;
    return person ?: configured;
}
static BOOL DyyinFansMatch(Method method, const char *returns, const char *arguments) {
    if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.methodReturnType[0] != returns[0] || signature.numberOfArguments != strlen(arguments)+2) return NO;
    for (NSUInteger i=0; arguments[i]; i++) if ([signature getArgumentTypeAtIndex:i+2][0] != arguments[i]) return NO;
    return YES;
}
@interface DyyinFansProfileButtonV103 : UIButton
@property(nonatomic, weak) id owner;
@end
@implementation DyyinFansProfileButtonV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setImage:[UIImage systemImageNamed:@"star.circle"] forState:UIControlStateNormal];
        [self setTitle:@" 星牌" forState:UIControlStateNormal]; self.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        [self setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; self.tintColor = UIColor.whiteColor;
        self.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.28]; self.layer.cornerRadius = 18;
        self.accessibilityLabel = @"查询此用户的消费等级与粉丝灯牌";
        [self addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    } return self;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return CGRectContainsPoint(CGRectInset(self.bounds, 0, -4), point); }
- (void)open {
    if (!DyyinFansEnabled(@"DyyinFansC.Profile")) return;
    NSDictionary *person=DyyinFansProfilePerson(self.owner);
    if (person) DyyinFansOpenQueryV102(person);
}
@end

static void DyyinFansBindProfileController(id owner) {
    NSDictionary *person=DyyinFansProfilePerson(owner);
    if (person) {
        objc_setAssociatedObject(owner,&DyyinFansConfiguredPersonKey,person,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DyyinFansBindProfileLevel(owner,person);
    }
}
static void DyyinFansScheduleProfileBinding(id owner) {
    if (!DyyinBool(@"fans.enabled") || !DyyinBool(@"fans.profileLevel") ||
        [objc_getAssociatedObject(owner,&DyyinFansProfileBindQueuedKey) boolValue]) return;
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    NSTimeInterval previous=[objc_getAssociatedObject(owner,&DyyinFansProfileBindTimeKey) doubleValue];
    objc_setAssociatedObject(owner,&DyyinFansProfileBindQueuedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak id weakOwner=owner;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(MAX(0,.25-(now-previous))*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        id target=weakOwner; if (!target) return;
        @try { DyyinFansBindProfileController(target); }
        @finally {
            objc_setAssociatedObject(target,&DyyinFansProfileBindTimeKey,@(NSProcessInfo.processInfo.systemUptime),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(target,&DyyinFansProfileBindQueuedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    });
}

static UIViewController *DyyinFansProfileControllerForView(UIView *view) {
    NSUInteger visited=0;
    for (UIResponder *responder=view; responder && visited++<32; responder=responder.nextResponder) {
        if ([responder isKindOfClass:UIViewController.class] && DyyinFansProfilePerson(responder)) return (UIViewController *)responder;
    }
    return nil;
}

static void DyyinFansInstallProfileLevelHooks(void) {
    static BOOL installed[4];
    Class profile=NSClassFromString(@"AWEProfileHeaderMyProfileViewController");
    SEL appearSelector=@selector(viewDidAppear:);
    Method appear=class_getInstanceMethod(profile,appearSelector);
    if (!installed[0] && DyyinFansMatch(appear,"v","B")) {
        IMP original=method_getImplementation(appear);
        IMP replacement=imp_implementationWithBlock(^(id owner,BOOL animated) {
            ((void (*)(id,SEL,BOOL))original)(owner,appearSelector,animated);
            DyyinFansScheduleProfileBinding(owner);
        });
        class_replaceMethod(profile,appearSelector,replacement,method_getTypeEncoding(appear));
        installed[0]=YES;
    }

    SEL layoutSelector=@selector(viewDidLayoutSubviews);
    Method layout=class_getInstanceMethod(profile,layoutSelector);
    if (!installed[1] && DyyinFansMatch(layout,"v","")) {
        IMP original=method_getImplementation(layout);
        IMP replacement=imp_implementationWithBlock(^(id owner) {
            ((void (*)(id,SEL))original)(owner,layoutSelector);
            DyyinFansScheduleProfileBinding(owner);
        });
        class_replaceMethod(profile,layoutSelector,replacement,method_getTypeEncoding(layout));
        installed[1]=YES;
    }

    SEL contextSelector=NSSelectorFromString(@"setContext:");
    Method context=class_getInstanceMethod(profile,contextSelector);
    if (!installed[2] && DyyinFansMatch(context,"v","@")) {
        IMP original=method_getImplementation(context);
        IMP replacement=imp_implementationWithBlock(^(id owner,id value) {
            objc_setAssociatedObject(owner,&DyyinFansConfiguredPersonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            ((void (*)(id,SEL,id))original)(owner,contextSelector,value);
            DyyinFansScheduleProfileBinding(owner);
        });
        class_replaceMethod(profile,contextSelector,replacement,method_getTypeEncoding(context));
        installed[2]=YES;
    }

    SEL configSelector=NSSelectorFromString(@"configWithContext:user:useCache:");
    Method config=class_getInstanceMethod(profile,configSelector);
    if (!installed[3] && DyyinFansMatch(config,"v","@@B")) {
        IMP original=method_getImplementation(config);
        IMP replacement=imp_implementationWithBlock(^(id owner,id context,id user,BOOL useCache) {
            ((void (*)(id,SEL,id,id,BOOL))original)(owner,configSelector,context,user,useCache);
            NSDictionary *person=nil;
            person=DyyinFansPerson(user);
            objc_setAssociatedObject(owner,&DyyinFansConfiguredPersonKey,person,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            DyyinFansScheduleProfileBinding(owner);
        });
        class_replaceMethod(profile,configSelector,replacement,method_getTypeEncoding(config));
        installed[3]=YES;
    }

    Class cellClass=NSClassFromString(@"AWEProfileHeaderSocialStatisticCollectionViewCellV2");
    SEL cellLayoutSelector=@selector(layoutSubviews);
    Method cellLayout=class_getInstanceMethod(cellClass,cellLayoutSelector);
    if (!cellClass || !DyyinFansMatch(cellLayout,"v","")) return;
    static BOOL cellHookInstalled;
    if (cellHookInstalled) return;
    IMP cellOriginal=method_getImplementation(cellLayout);
    IMP cellReplacement=imp_implementationWithBlock(^(UICollectionViewCell *cell) {
        ((void (*)(id,SEL))cellOriginal)(cell,cellLayoutSelector);
        UIViewController *owner=DyyinFansProfileControllerForView(cell);
        NSDictionary *person=DyyinFansProfilePerson(owner);
        if (person) DyyinFansBindProfileLevel(cell,person);
    });
    class_replaceMethod(cellClass,cellLayoutSelector,cellReplacement,method_getTypeEncoding(cellLayout));
    for (NSString *name in @[@"prepareForReuse",@"didMoveToWindow"]) {
        SEL selector=NSSelectorFromString(name); Method method=class_getInstanceMethod(cellClass,selector);
        if (!DyyinFansMatch(method,"v","")) continue;
        __block IMP original=NULL;
        BOOL reuse=[name isEqual:@"prepareForReuse"];
        IMP replacement=imp_implementationWithBlock(^(UICollectionViewCell *cell) {
            if (reuse || !cell.window) DyyinFansResetProfileLevel(cell);
            ((void (*)(id,SEL))original)(cell,selector);
            if (!reuse && cell.window) {
                NSDictionary *person=DyyinFansProfilePerson(DyyinFansProfileControllerForView(cell));
                if (person) DyyinFansBindProfileLevel(cell,person);
            }
        });
        if (!DyyinHook(cellClass,selector,replacement,&original)) imp_removeBlock(replacement);
    }
    cellHookInstalled=YES;
}

static UIView *DyyinFansNavigationView(id owner) {
    id coordinator=DyyinFansRead(owner,@"containerCoordinator");
    UIView *view=DyyinFansRead(coordinator,@"view") ?: DyyinFansRead(owner,@"navigationContainerView");
    return [view isKindOfClass:UIView.class] ? view : nil;
}
static void DyyinFansUpdateProfile(id owner) {
    UIView *container=DyyinFansNavigationView(owner);
    DyyinFansProfileButtonV103 *previous=objc_getAssociatedObject(owner,DyyinFansProfileButtonKey);
    if (previous && previous.superview!=container) {
        UIView *old=previous.superview;
        if (old && objc_getAssociatedObject(old,DyyinFansProfileButtonKey)==previous)
            objc_setAssociatedObject(old,DyyinFansProfileButtonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [previous removeFromSuperview];
        objc_setAssociatedObject(owner,DyyinFansProfileButtonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!container) return;
    id coordinator=DyyinFansRead(owner,@"containerCoordinator");
    if (!DyyinFansProfileOwners) DyyinFansProfileOwners = [NSHashTable weakObjectsHashTable]; [DyyinFansProfileOwners addObject:owner];
    DyyinFansProfileButtonV103 *button = objc_getAssociatedObject(container, DyyinFansProfileButtonKey);
    NSDictionary *person=DyyinFansEnabled(@"DyyinFansC.Profile") ? DyyinFansProfilePerson(owner) : nil;
    BOOL star = person!=nil;
    if (star) DyyinFansScheduleProfileBinding(owner);
    if (!star && button) {
        [button removeFromSuperview];
        objc_setAssociatedObject(container,DyyinFansProfileButtonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        button=nil;
    }
    if (star && !button) {
        button=[DyyinFansProfileButtonV103 new];
        objc_setAssociatedObject(container,DyyinFansProfileButtonKey,button,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button && button.superview!=container) [container addSubview:button];
    objc_setAssociatedObject(owner,DyyinFansProfileButtonKey,button,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    button.owner = owner; button.hidden = !star;
    NSMutableArray<UIButton *> *buttons = [NSMutableArray new]; if (button) [buttons addObject:button];
    if (!buttons.count) return;
    CGFloat left=12,right=container.bounds.size.width-12,centerY=container.bounds.size.height/2;
    id leftViews = DyyinFansCall(owner,@"currentLeftShowViews",@[]),rightViews = DyyinFansCall(owner,@"currentRightShowViews",@[]);
    if (coordinator) {
        if (!leftViews) leftViews=DyyinFansCall(coordinator,@"currentLeftShowViews",@[]);
        if (!rightViews) rightViews=DyyinFansCall(coordinator,@"currentRightShowViews",@[]);
    }
    if (![leftViews isKindOfClass:NSArray.class] || ![rightViews isKindOfClass:NSArray.class]) { for (UIButton *item in buttons) item.hidden = YES; return; }
    for (NSArray *views in @[leftViews,rightViews]) for (UIView *view in views) {
        if (![view isKindOfClass:UIView.class] || view.hidden || view.alpha < .05 || ![view isDescendantOfView:container] || [buttons containsObject:(id)view]) continue;
        CGRect frame = [view convertRect:view.bounds toView:container];
        if (views == leftViews) { left=MAX(left,CGRectGetMaxX(frame)+8); centerY=CGRectGetMidY(frame); } else right=MIN(right,CGRectGetMinX(frame)-8);
    }
    if (coordinator && centerY==container.bounds.size.height/2) {
        for (UIView *view in rightViews) if ([view isKindOfClass:UIView.class] && !view.hidden && view.alpha>.05 && [view isDescendantOfView:container]) {
            centerY=CGRectGetMidY([view convertRect:view.bounds toView:container]); break;
        }
    }
    CGFloat gap=6,available=right-left, per=(available-gap*(buttons.count-1))/buttons.count;
    for (UIButton *item in buttons) {
        CGFloat width = per >= 76 ? 76 : per >= 36 ? 36 : 0;
        item.hidden = width == 0 || container.bounds.size.height < 36;
        [item setTitle:width>44 ? @" 星牌" : @"" forState:UIControlStateNormal];
        item.frame=CGRectMake(left,MAX(0,MIN(container.bounds.size.height-36,centerY-18)),width,36); left+=width+gap; if (container.subviews.lastObject!=item) [container bringSubviewToFront:item];
    }
}
void DyyinRefreshProfileButtons(void) {
    for (id owner in DyyinFansProfileOwners.allObjects) DyyinFansUpdateProfile(owner);
}
static void DyyinFansInstallNavigationHooks(Class cls, BOOL modern, BOOL installed[5]) {
    if (!cls) return;
    NSArray *selectors = @[@"viewDidLayoutSubviews", @"viewDidAppear", modern ? @"p_updateScrollPresentation" : @"reloadData", @"viewDidDisappear"];
    for (NSUInteger i=0;i<selectors.count;i++) {
        if (installed[i]) continue;
        SEL sel=NSSelectorFromString(selectors[i]); Method method=class_getInstanceMethod(cls,sel);
        if (!DyyinFansMatch(method,"v","")) continue;
        IMP original=method_getImplementation(method);
        IMP replacement=imp_implementationWithBlock(^(id owner) {
            ((void (*)(id,SEL))original)(owner,sel);
            if (i==3) {
                [DyyinFansProfileOwners removeObject:owner];
                DyyinFansProfileButtonV103 *button=objc_getAssociatedObject(owner,DyyinFansProfileButtonKey);
                button.hidden=YES;
            } else DyyinFansUpdateProfile(owner);
        });
        class_replaceMethod(cls,sel,replacement,method_getTypeEncoding(method)); installed[i]=YES;
    }
    if (!modern || installed[4]) return;
    SEL update=NSSelectorFromString(@"updateWithProfileUser:"); Method method=class_getInstanceMethod(cls,update);
    if (!DyyinFansMatch(method,"v","@")) return;
    IMP original=method_getImplementation(method);
    IMP replacement=imp_implementationWithBlock(^(id owner,id user) {
        ((void (*)(id,SEL,id))original)(owner,update,user);
        objc_setAssociatedObject(owner,&DyyinFansConfiguredPersonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DyyinFansUpdateProfile(owner);
    });
    class_replaceMethod(cls,update,replacement,method_getTypeEncoding(method)); installed[4]=YES;
}
static void DyyinFansInstallNavigationHit(Class container, BOOL *installed) {
    if (!container || *installed) return;
    SEL sel = @selector(hitTest:withEvent:); Method method = class_getInstanceMethod(container, sel);
    if (!method) return;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 4 || signature.methodReturnType[0] != '@' || strcmp([signature getArgumentTypeAtIndex:2], @encode(CGPoint)) != 0 || [signature getArgumentTypeAtIndex:3][0] != '@') return;
    IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^UIView *(UIView *owner, CGPoint point, UIEvent *event) {
        DyyinFansProfileButtonV103 *button = objc_getAssociatedObject(owner, DyyinFansProfileButtonKey);
        if (DyyinFansEnabled(@"DyyinFansC.Profile") && owner.userInteractionEnabled && !owner.hidden && owner.alpha > 0.05 && button && !button.hidden && button.alpha > 0.05) {
            CGPoint local = [button convertPoint:point fromView:owner];
            if ([button pointInside:local withEvent:event]) return button;
        }
        return ((UIView *(*)(id, SEL, CGPoint, id))original)(owner, sel, point, event);
    });
    class_replaceMethod(container,sel,replacement,method_getTypeEncoding(method)); *installed=YES;
}
void DyyinInstallProfileNavigation(void) {
    static BOOL legacy[5], modern[5], hit[3];
    DyyinFansInstallNavigationHooks(NSClassFromString(@"AWEProfileNavigationBaseComponent"),NO,legacy);
    DyyinFansInstallNavigationHooks(NSClassFromString(@"AWEProfileNavigationPlatformV2BaseComponent"),YES,modern);
    DyyinFansInstallNavigationHit(NSClassFromString(@"AWEProfileNavigationContainerView"),&hit[0]);
    DyyinFansInstallNavigationHit(NSClassFromString(@"AWEProfileNavigationPlatformV2DualContainerView"),&hit[1]);
    DyyinFansInstallNavigationHit(NSClassFromString(@"AWEProfileNavigationPlatformV2ContainerView"),&hit[2]);
}
void DyyinInstallFansHooks(void) {
    DyyinInstallProfileNavigation();
    DyyinFansInstallProfileLevelHooks();
    DyyinInstallFansLevelBadge();
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_source_t changes=dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_OR,0,0,dispatch_get_main_queue());
        dispatch_source_set_event_handler(changes,^{ DyyinInstallFansHooks(); DyyinRefreshProfileButtons(); });
        dispatch_resume(changes);
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) if ([name hasPrefix:@"AWEProfile"]) {
                dispatch_source_merge_data(changes,1); break;
            }
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DyyinRefreshProfileButtons(); }];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            for (id owner in DyyinFansProfileOwners.allObjects) DyyinFansUpdateProfile(owner);
        }];
    });
}
