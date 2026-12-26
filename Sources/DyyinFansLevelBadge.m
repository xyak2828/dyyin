// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansLevelBadge.h"
#import "DyyinFansService.h"

@interface DyyinFansLevelBindingV103 : NSObject
@property(nonatomic, weak) UIView *host;
@property(nonatomic, weak) UILabel *titleLabel;
@property(nonatomic, strong) DyyinFansLevelLabelV103 *badge;
@property(nonatomic, copy) NSDictionary *person;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, strong) NSNumber *level;
@property(nonatomic, strong) DyyinFansServiceV103 *service;
@property(nonatomic) BOOL queryScheduled;
@property(nonatomic) BOOL loading;
@property(nonatomic) BOOL unavailable;
@property(nonatomic, copy) NSDictionary *displayedStyle;
@property(nonatomic, strong) NSNumber *displayedLevel;
@property(nonatomic) BOOL placing;
@end
@implementation DyyinFansLevelBindingV103
- (void)dealloc { [_service cancel]; [_badge removeFromSuperview]; }
@end

@interface DyyinFansProfileLevelTargetV103 : NSObject
@property(nonatomic, weak) UIView *host;
@property(nonatomic, weak) UILabel *titleLabel;
@property(nonatomic, copy) NSString *identity;
@property(nonatomic) NSTimeInterval lastScan;
@end
@implementation DyyinFansProfileLevelTargetV103 @end

static char DyyinLevelBindingKey;
static char DyyinProfileLevelTargetKey;
static NSHashTable<UIView *> *DyyinProfileStatisticViews;
static NSCache<NSArray *, NSDictionary *> *DyyinLevelCache;
static BOOL DyyinLevelEnabled;
static NSMutableDictionary<NSArray *,DyyinFansServiceV103 *> *DyyinLevelRequests;
static NSMapTable<UILabel *,DyyinFansLevelBindingV103 *> *DyyinLevelTitleBindings;
void DyyinFansReuseDisplayedLevel(NSDictionary *person) {
    NSString *account=DyyinFansAccount();
    for (UIView *host in DyyinProfileStatisticViews.allObjects) {
        DyyinFansLevelBindingV103 *binding=objc_getAssociatedObject(host,&DyyinLevelBindingKey);
        if (host.window && binding.level && binding.level.integerValue>=0 && [binding.account isEqual:account] && DyyinFansSamePerson(binding.person,person)) {
            DyyinFansCacheLevel(binding.person,binding.level); return;
        }
    }
}

static void DyyinClearLevel(UIView *host);

static NSArray *DyyinLevelCacheKey(NSString *account, NSDictionary *person) {
    return @[account ?: @"", [person[@"uid"] length] ? person[@"uid"] : person[@"secUID"] ?: @""];
}

static BOOL DyyinFansIsCountTitle(UILabel *label) {
    NSString *text=[(label.text ?: label.attributedText.string) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([text isEqualToString:@"粉丝"]) return YES;
    if (text.length>=32 || ![text hasSuffix:@"粉丝"]) return NO;
    NSString *count=[text substringToIndex:text.length-2];
    NSCharacterSet *digits=[NSCharacterSet characterSetWithCharactersInString:@"0123456789.,万亿千wW+ \u00a0"];
    return count.length && [count rangeOfCharacterFromSet:digits.invertedSet].location==NSNotFound;
}
static UILabel *DyyinFansTitleLabel(UIView *host) {
    NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:host];
    for (NSUInteger index=0;index<pending.count && index<512;index++) {
        UIView *view=pending[index];
        if (view.hidden || view.alpha<.01 || [view isKindOfClass:DyyinFansLevelLabelV103.class]) continue;
        if ([view isKindOfClass:UILabel.class] && DyyinFansIsCountTitle((UILabel *)view)) return (UILabel *)view;
        NSUInteger room=512-pending.count;
        if (room) [pending addObjectsFromArray:view.subviews.count>room ? [view.subviews subarrayWithRange:NSMakeRange(0,room)] : view.subviews];
    }
    return nil;
}
static CGRect DyyinFansTextFrame(UILabel *label,UIView *host) {
    CGRect text=[label textRectForBounds:label.bounds limitedToNumberOfLines:1];
    return [label convertRect:CGRectIsEmpty(text) ? label.bounds : text toView:host];
}
static BOOL DyyinFansNumericLabel(UILabel *label) {
    NSString *s=[(label.text ?: label.attributedText.string) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return s.length && s.length<24 && [s rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location!=NSNotFound &&
        [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789.,万亿千wW+ \u00a0"].invertedSet].location==NSNotFound;
}
static CGRect DyyinFansStatisticAnchor(UILabel *title,UIView *host) {
    CGRect anchor=DyyinFansTextFrame(title,host);
    UIView *parent=title.superview;
    for (NSUInteger depth=0;parent && depth<3;depth++,parent=parent.superview) {
        NSMutableArray *pending=[NSMutableArray arrayWithObject:parent];
        UILabel *best=nil; CGFloat bestDistance=CGFLOAT_MAX;
        for (NSUInteger i=0;i<pending.count && i<64;i++) {
            UIView *view=pending[i];
            if (view.hidden || view.alpha<.01 || [view isKindOfClass:DyyinFansLevelLabelV103.class]) continue;
            if ([view isKindOfClass:UILabel.class] && view!=title && DyyinFansNumericLabel((UILabel *)view)) {
                CGRect count=DyyinFansTextFrame((UILabel *)view,host);
                CGFloat dx=fabs(CGRectGetMidX(count)-CGRectGetMidX(anchor));
                CGFloat dy=fabs(CGRectGetMidY(count)-CGRectGetMidY(anchor));
                BOOL vertical=dx<=MAX(8,MIN(count.size.width,anchor.size.width)*.5) &&
                    CGRectGetMaxY(count)<=CGRectGetMinY(anchor)+3 && CGRectGetMinY(anchor)-CGRectGetMaxY(count)<=24;
                BOOL horizontal=dy<=MAX(count.size.height,anchor.size.height)*.4 &&
                    CGRectGetMaxX(count)<=CGRectGetMinX(anchor)+2 && CGRectGetMinX(anchor)-CGRectGetMaxX(count)<=18;
                CGFloat distance=dx+dy;
                if ((vertical || horizontal) && distance<bestDistance) { best=(UILabel *)view; bestDistance=distance; }
            }
            if (pending.count<64) {
                NSUInteger room=64-pending.count;
                [pending addObjectsFromArray:view.subviews.count>room ? [view.subviews subarrayWithRange:NSMakeRange(0,room)] : view.subviews];
            }
        }
        if (best) return CGRectUnion(anchor,DyyinFansTextFrame(best,host));
        if (parent==host) break;
    }
    return anchor;
}
static UIView *DyyinFansLevelHostForTitle(UILabel *title) {

    UIView *view=title.superview;
    for (NSUInteger depth=0;view && depth<12;depth++,view=view.superview) {
        if ([view isKindOfClass:UIWindow.class]) break;
        CGRect anchor=DyyinFansStatisticAnchor(title,view);
        DyyinFansLevelBindingV103 *known=[DyyinLevelTitleBindings objectForKey:title];
        CGSize size=known.badge ? known.badge.intrinsicContentSize : CGSizeMake(66,24);
        CGRect required=CGRectMake(CGRectGetMaxX(anchor)+6,CGRectGetMidY(anchor)-size.height/2,size.width,size.height);
        if (view.bounds.size.width>=240 && CGRectContainsRect(view.bounds,required)) return view;
    }
    return nil;
}
static void DyyinFansClaimLevelTitle(DyyinFansLevelBindingV103 *binding,UILabel *title) {
    if (!DyyinLevelTitleBindings) DyyinLevelTitleBindings=[NSMapTable weakToWeakObjectsMapTable];
    DyyinFansLevelBindingV103 *previous=[DyyinLevelTitleBindings objectForKey:title];
    if (previous && previous!=binding) {
        UIView *host=previous.host;
        if (objc_getAssociatedObject(host,&DyyinLevelBindingKey)==previous) DyyinClearLevel(host);
        else { [previous.service cancel]; [previous.badge removeFromSuperview]; }
    }
    if (binding.titleLabel && binding.titleLabel!=title && [DyyinLevelTitleBindings objectForKey:binding.titleLabel]==binding)
        [DyyinLevelTitleBindings removeObjectForKey:binding.titleLabel];
    binding.titleLabel=title;
    [DyyinLevelTitleBindings setObject:binding forKey:title];
}
static BOOL DyyinFansLevelUsableRect(CGRect rect) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) && isfinite(rect.size.width) && isfinite(rect.size.height) &&
        rect.size.width>0 && rect.size.height>0;
}
static void DyyinPlaceLevel(DyyinFansLevelBindingV103 *binding) {
    if (binding.placing) return;
    binding.placing=YES;
    @try {
        [UIView performWithoutAnimation:^{
        UIView *host=binding.host;

        if (binding.loading || !binding.level || binding.level.integerValue<0 || !host.window || host.hidden || host.alpha<.01) {
            if (!binding.badge.hidden) binding.badge.hidden=YES;
            return;
        }
        UILabel *title=binding.titleLabel;
        if (!title || title.hidden || ![title isDescendantOfView:host] || !DyyinFansIsCountTitle(title)) {
            title=DyyinFansTitleLabel(host);
        }
        if (!title || !title.window) { binding.badge.hidden=YES; return; }
        for (UIView *view=title;view && view!=host;view=view.superview)
            if (view.hidden || view.alpha<.01) { binding.badge.hidden=YES; return; }
        DyyinFansClaimLevelTitle(binding,title);
        if (!binding.badge) {
            binding.badge=[DyyinFansLevelLabelV103 new]; binding.badge.hidden=YES;
            binding.displayedStyle=nil; binding.displayedLevel=nil;
        }
        NSDictionary *style=DyyinFansLevelStyle();
        BOOL sameLevel=binding.displayedLevel==binding.level || [binding.displayedLevel isEqual:binding.level];
        if (![binding.displayedStyle isEqual:style] || !sameLevel) {
            if (!binding.badge.hidden) binding.badge.hidden=YES;
            [binding.badge configureLevel:binding.level style:style];
            binding.displayedStyle=style; binding.displayedLevel=binding.level;
        }
        CGRect anchor=DyyinFansStatisticAnchor(title,host);
        CGSize size=binding.badge.intrinsicContentSize;
        CGRect frame=CGRectMake(ceil(CGRectGetMaxX(anchor)+6),floor(CGRectGetMidY(anchor)-size.height/2),size.width,size.height);
        if (!DyyinFansLevelUsableRect(anchor) || !DyyinFansLevelUsableRect(frame)) { binding.badge.hidden=YES; return; }
        if (!CGRectContainsRect(host.bounds,frame)) {
            UIView *next=DyyinFansLevelHostForTitle(title);
            if (!next || next==host) { binding.badge.hidden=YES; return; }
            DyyinClearLevel(next);
            objc_setAssociatedObject(host,&DyyinLevelBindingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [DyyinProfileStatisticViews removeObject:host];
            binding.host=next; host=next;
            objc_setAssociatedObject(host,&DyyinLevelBindingKey,binding,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [DyyinProfileStatisticViews addObject:host];
            anchor=DyyinFansStatisticAnchor(title,host);
            frame=CGRectMake(ceil(CGRectGetMaxX(anchor)+6),floor(CGRectGetMidY(anchor)-size.height/2),size.width,size.height);
        }
        if (!DyyinFansLevelUsableRect(anchor) || !DyyinFansLevelUsableRect(frame) || !CGRectContainsRect(host.bounds,frame)) {
            binding.badge.hidden=YES; return;
        }

        if (binding.badge.superview!=host && !binding.badge.hidden) binding.badge.hidden=YES;
        if (!CGRectEqualToRect(binding.badge.frame,frame)) binding.badge.frame=frame;
        [binding.badge layoutIfNeeded];
        if (binding.badge.superview!=host) [host addSubview:binding.badge];
        if (binding.badge.hidden) binding.badge.hidden=NO;
        }];
    } @finally { binding.placing=NO; }
}

void DyyinFansRememberLevel(NSDictionary *person, NSNumber *level) {
    if (!level || level.integerValue<0) return;
    DyyinFansCacheLevel(person,level);
    if (!person || !DyyinLevelEnabled) return;
    NSString *account = DyyinFansAccount();
    if (!account.length) return;
    [DyyinLevelCache setObject:@{@"value": level, @"expires": @(NSDate.date.timeIntervalSince1970 + 120)}
                        forKey:DyyinLevelCacheKey(account, person)];
    for (UIView *host in DyyinProfileStatisticViews.allObjects) {
        DyyinFansLevelBindingV103 *binding = objc_getAssociatedObject(host, &DyyinLevelBindingKey);
        if ([binding.account isEqual:account] && DyyinFansSamePerson(binding.person, person)) {
            binding.level = level;
            binding.loading = NO; binding.unavailable=NO;
            DyyinPlaceLevel(binding);
        }
    }
}

static void DyyinClearLevel(UIView *host) {
    DyyinFansLevelBindingV103 *binding = objc_getAssociatedObject(host, &DyyinLevelBindingKey);
    if (binding.titleLabel && [DyyinLevelTitleBindings objectForKey:binding.titleLabel]==binding)
        [DyyinLevelTitleBindings removeObjectForKey:binding.titleLabel];
    [binding.service cancel];
    [binding.badge removeFromSuperview];
    objc_setAssociatedObject(host, &DyyinLevelBindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DyyinBindLevelToPerson(UIView *host, NSDictionary *person) {
    if (!host.window) { DyyinClearLevel(host); [DyyinProfileStatisticViews removeObject:host]; return; }
    [DyyinProfileStatisticViews addObject:host];
    if (!DyyinLevelEnabled || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { DyyinClearLevel(host); return; }
    NSString *account = DyyinFansAccount();
    if (!person || !DyyinFansUID(account)) { DyyinClearLevel(host); return; }
    DyyinFansLevelBindingV103 *binding = objc_getAssociatedObject(host, &DyyinLevelBindingKey);
    BOOL sameBinding = [binding.account isEqual:account] && DyyinFansSamePerson(binding.person, person);
    if (!sameBinding) {
        DyyinClearLevel(host);
        binding = [DyyinFansLevelBindingV103 new];
        binding.host = host;
        binding.person = person;
        binding.account = account;
        objc_setAssociatedObject(host, &DyyinLevelBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (binding.level && binding.level.integerValue>=0) {
        DyyinPlaceLevel(binding);
        return;
    }
    if (binding.service || binding.queryScheduled) {
        DyyinPlaceLevel(binding); return;
    }
    NSArray *key = DyyinLevelCacheKey(account, person);
    NSDictionary *record = [DyyinLevelCache objectForKey:key];
    if ([record[@"expires"] doubleValue] > NSDate.date.timeIntervalSince1970 && record[@"value"] && [record[@"value"] integerValue]>=0) {
        binding.level = record[@"value"]; binding.loading=NO; binding.unavailable=NO;
        DyyinPlaceLevel(binding);
        return;
    }
    if (!DyyinLevelRequests) DyyinLevelRequests=[NSMutableDictionary new];
    binding.loading=YES; binding.unavailable=NO;
    DyyinPlaceLevel(binding);
    if (DyyinLevelRequests[key]) return;
    DyyinFansServiceV103 *service=[DyyinFansServiceV103 new]; DyyinLevelRequests[key]=service;
    __weak DyyinFansServiceV103 *weakService=service;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (DyyinLevelRequests[key]!=service) return;
        if (!DyyinLevelEnabled || ![account isEqual:DyyinFansAccount()] || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {
            [DyyinLevelRequests removeObjectForKey:key]; return;
        }
        [service queryProfileLevel:person completion:^(NSNumber *level) {
            DyyinFansServiceV103 *completed=weakService;
            if (!completed || DyyinLevelRequests[key]!=completed) return;
            [DyyinLevelRequests removeObjectForKey:key];
            if (![account isEqual:DyyinFansAccount()] || !DyyinLevelEnabled ||
                UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
            if (level && level.integerValue>=0) DyyinFansRememberLevel(person,level);
            else {
                [DyyinLevelCache setObject:@{@"expires":@(NSDate.date.timeIntervalSince1970+30)} forKey:key];
                for (UIView *view in DyyinProfileStatisticViews.allObjects) {
                    DyyinFansLevelBindingV103 *active=objc_getAssociatedObject(view,&DyyinLevelBindingKey);
                    if (![active.account isEqual:account] || !DyyinFansSamePerson(active.person,person) || (active.level && active.level.integerValue>=0)) continue;
                    active.loading=NO; active.unavailable=YES; active.displayedStyle=nil;
                    DyyinPlaceLevel(active);
                }
            }
        }];
    });
}

void DyyinFansResetProfileLevel(id owner) {
    DyyinFansProfileLevelTargetV103 *target=objc_getAssociatedObject(owner,&DyyinProfileLevelTargetKey);
    DyyinFansLevelBindingV103 *binding=objc_getAssociatedObject(target.host,&DyyinLevelBindingKey);
    if (binding && binding.titleLabel==target.titleLabel && !target.titleLabel.window) DyyinClearLevel(target.host);
    objc_setAssociatedObject(owner,&DyyinProfileLevelTargetKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void DyyinFansBindProfileLevel(id owner, NSDictionary *person) {
    if (!owner || !person || !DyyinLevelEnabled || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *identity=[NSString stringWithFormat:@"%@|%@",person[@"uid"] ?: @"",person[@"secUID"] ?: @""];
    DyyinFansProfileLevelTargetV103 *target=objc_getAssociatedObject(owner,&DyyinProfileLevelTargetKey);
    UILabel *title=target.titleLabel;
    if (target && [target.identity isEqual:identity] && title.window &&
        [title isDescendantOfView:target.host] && DyyinFansIsCountTitle(title)) {
        UIView *host=DyyinFansLevelHostForTitle(title);
        if (host==target.host) { DyyinBindLevelToPerson(host,person); return; }
    }
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    if (target && !target.titleLabel && [target.identity isEqual:identity] && now-target.lastScan<.75) return;
    id candidate=[owner isKindOfClass:UIView.class] ? owner :
        (DyyinFansRead(owner,@"userRootContainerView") ?: DyyinFansRead(owner,@"headerView") ?: DyyinFansRead(owner,@"viewIfLoaded"));
    UIView *root=[candidate isKindOfClass:UIView.class] ? candidate : DyyinFansRead(owner,@"navigationContainerView");
    if (![root isKindOfClass:UIView.class]) root=DyyinFansRead(DyyinFansRead(owner,@"containerCoordinator"),@"view");
    if (![root isKindOfClass:UIView.class] || !root.window) { DyyinFansResetProfileLevel(owner); return; }
    title=nil;
    for (NSUInteger depth=0;root && depth<8;depth++,root=root.superview) {
        if ([root isKindOfClass:UIWindow.class]) break;
        title=DyyinFansTitleLabel(root);
        if (title) break;
    }
    UIView *host=title ? DyyinFansLevelHostForTitle(title) : nil;
    if (target.host && (target.host!=host || target.titleLabel!=title || ![target.identity isEqual:identity])) {
        DyyinFansLevelBindingV103 *old=objc_getAssociatedObject(target.host,&DyyinLevelBindingKey);
        if (old.titleLabel==target.titleLabel) DyyinClearLevel(target.host);
    }
    if (!target) {
        target=[DyyinFansProfileLevelTargetV103 new];
        objc_setAssociatedObject(owner,&DyyinProfileLevelTargetKey,target,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    target.identity=identity; target.lastScan=now; target.host=host; target.titleLabel=title;
    if (!host) return;
    DyyinBindLevelToPerson(host,person);
    DyyinFansLevelBindingV103 *binding=objc_getAssociatedObject(host,&DyyinLevelBindingKey);
    if (binding) { DyyinFansClaimLevelTitle(binding,title); DyyinPlaceLevel(binding); }
}

static IMP DyyinStatisticLayoutOriginal;
static void DyyinStatisticLayout(UIView *host, SEL cmd) {
    ((void (*)(id, SEL))DyyinStatisticLayoutOriginal)(host, cmd);
    if (DyyinLevelEnabled) {
        DyyinFansLevelBindingV103 *binding = objc_getAssociatedObject(host, &DyyinLevelBindingKey);
        if ((binding.level && binding.level.integerValue>=0) || binding.loading || binding.unavailable) DyyinPlaceLevel(binding);
        if (!binding) {
            for (UIView *ancestor=host.superview;ancestor && ![ancestor isKindOfClass:UIWindow.class];ancestor=ancestor.superview) {
                DyyinFansLevelBindingV103 *outer=objc_getAssociatedObject(ancestor,&DyyinLevelBindingKey);
                if (outer.person) { DyyinFansBindProfileLevel(host,outer.person); break; }
            }
        }
    }
}
static void DyyinReloadLevelSettings(void) {
    DyyinLevelEnabled = DyyinBool(@"fans.enabled") && DyyinBool(@"fans.profileLevel");
    if (!DyyinLevelEnabled) { for (DyyinFansServiceV103 *service in DyyinLevelRequests.allValues) [service cancel]; [DyyinLevelRequests removeAllObjects]; }
    for (UIView *host in DyyinProfileStatisticViews.allObjects) {
        DyyinFansLevelBindingV103 *binding = objc_getAssociatedObject(host, &DyyinLevelBindingKey);
        if (!DyyinLevelEnabled) DyyinClearLevel(host);
        else if (binding && ![binding.account isEqual:DyyinFansAccount()]) DyyinClearLevel(host);
        else if (binding && ((binding.level && binding.level.integerValue>=0) || binding.loading || binding.unavailable)) DyyinPlaceLevel(binding);
    }
}
void DyyinInstallFansLevelBadge(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinProfileStatisticViews = [NSHashTable weakObjectsHashTable];
        DyyinLevelCache = [NSCache new]; DyyinLevelCache.countLimit = 96;
        DyyinReloadLevelSettings();
        for (NSString *name in @[DyyinPreferencesChangedNotification, UIApplicationDidBecomeActiveNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DyyinReloadLevelSettings(); }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            for (DyyinFansServiceV103 *service in DyyinLevelRequests.allValues) [service cancel]; [DyyinLevelRequests removeAllObjects];
            for (UIView *host in DyyinProfileStatisticViews.allObjects) DyyinClearLevel(host);
        }];
    });
    Class cls = NSClassFromString(@"AWEProfileSocialStatisticViewV2");
    if (!cls) return;
    if (!DyyinStatisticLayoutOriginal) DyyinHook(cls, @selector(layoutSubviews), (IMP)DyyinStatisticLayout, &DyyinStatisticLayoutOriginal);
}
