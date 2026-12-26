// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinTabBarLabels.h"
#import "DyyinCore.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <string.h>

@interface DyyinTabLabelStateV103 : NSObject
@property(nonatomic,weak) UILabel *label,*strokeLabel;
@property(nonatomic,strong) UILabel *overlay;
@property(nonatomic,copy) NSString *key;
@property(nonatomic) float originalOpacity,strokeOriginalOpacity;
@end
@implementation DyyinTabLabelStateV103
@end
static char DyyinTabLabelStateKey;
static NSHashTable<UIView *> *DyyinTabLabelButtons;
static NSMutableSet<NSString *> *DyyinTabLabelHooks;
static NSDictionary *DyyinTabLabelRules;
static BOOL DyyinTabLabelEnabled, DyyinTabLabelHideAll;

NSString *DyyinTabBarLabelNormalizeTitle(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *clean=[[value componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@" "];
    clean=[clean stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableString *result=[NSMutableString new];
    NSUInteger position=0,count=0;
    while (position<clean.length && count++<12) {
        NSRange part=[clean rangeOfComposedCharacterSequenceAtIndex:position];
        [result appendString:[clean substringWithRange:part]];
        position=NSMaxRange(part);
    }
    return result;
}
static BOOL DyyinTabLabelKeyValid(id key) {
    if (![key isKindOfClass:NSString.class] || ![key hasPrefix:@"type:"] || [key length]>25) return NO;
    NSString *number=[key substringFromIndex:5];
    NSScanner *scanner=[NSScanner scannerWithString:number]; long long type=0;
    return number.length && [scanner scanLongLong:&type] && scanner.isAtEnd &&
        [[NSString stringWithFormat:@"%lld",type] isEqual:number];
}
static NSDictionary *DyyinTabLabelNormalizedRules(id raw) {
    if (![raw isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *rules=[NSMutableDictionary new];
    for (NSString *key in raw) {
        if (rules.count>=64) break;
        if (!DyyinTabLabelKeyValid(key)) continue;
        id rule=raw[key]; if (![rule isKindOfClass:NSDictionary.class]) continue;
        NSString *mode=rule[@"mode"];
        if (![@[@"native",@"hidden",@"custom"] containsObject:mode]) continue;
        NSString *title=DyyinTabBarLabelNormalizeTitle(rule[@"title"]);
        if ([mode isEqual:@"custom"] && !title.length) continue;
        rules[key]=@{@"mode":mode,@"title":title,@"original":DyyinTabBarLabelNormalizeTitle(rule[@"original"])};
    }
    return rules;
}
void DyyinTabBarLabelSetRule(NSString *key,NSString *mode,NSString *title,NSString *originalTitle) {
    if (!DyyinTabLabelKeyValid(key)) return;
    NSMutableDictionary *rules=[DyyinTabLabelNormalizedRules([DyyinPreferences() objectForKey:@"tabLabels.rules"]) mutableCopy];
    if ([mode isEqual:@"inherit"]) [rules removeObjectForKey:key];
    else {
        if (![@[@"native",@"hidden",@"custom"] containsObject:mode]) return;
        NSString *clean=DyyinTabBarLabelNormalizeTitle(title);
        if ([mode isEqual:@"custom"] && !clean.length) [rules removeObjectForKey:key];
        else rules[key]=@{@"mode":mode,@"title":clean,@"original":DyyinTabBarLabelNormalizeTitle(originalTitle)};
    }
    DyyinSet(@"tabLabels.rules",rules);
}
static void DyyinTabLabelLoadPreferences(void) {
    DyyinTabLabelEnabled=DyyinBool(@"tabLabels.enabled");

    id hideAll=[DyyinPreferences() objectForKey:@"tabLabels.hideAll"];
    DyyinTabLabelHideAll=[hideAll respondsToSelector:@selector(boolValue)] ? [hideAll boolValue] : YES;
    DyyinTabLabelRules=DyyinTabLabelNormalizedRules([DyyinPreferences() objectForKey:@"tabLabels.rules"]);
}
static UIView *DyyinTabLabelBar(UIView *view) {
    Class cls=NSClassFromString(@"AWENormalModeTabBar");
    for (NSUInteger depth=0;view && depth<12;depth++,view=view.superview)
        if ([view isKindOfClass:cls]) return view;
    return nil;
}
static UIView *DyyinTabLabelButton(UIView *view) {
    Class cls=NSClassFromString(@"AWENormalModeTabBarButton");
    for (NSUInteger depth=0;view && depth<8;depth++,view=view.superview)
        if ([view isKindOfClass:cls]) return view;
    return nil;
}
static NSString *DyyinTabLabelKey(UIView *button) {

    id type=DyyinRead(button,@"type");
    if (![type isKindOfClass:NSNumber.class]) return nil;
    return [NSString stringWithFormat:@"type:%lld",[type longLongValue]];
}
static UILabel *DyyinTabLabelOriginal(UIView *button) {
    id inner=DyyinRead(button,@"innerView");
    for (NSString *key in @[@"label",@"textLabel"]) {
        id label=DyyinRead(inner,key);
        if ([label isKindOfClass:UILabel.class] && [label isDescendantOfView:button]) return label;
    }
    id label=DyyinRead(button,@"titleLabel");
    if ([label isKindOfClass:UILabel.class] && [label isDescendantOfView:button] &&
        ([label text].length || [label attributedText].length)) return label;
    return nil;
}
static UILabel *DyyinTabLabelStroke(UIView *button,UILabel *primary) {
    id inner=DyyinRead(button,@"innerView");
    if (![inner isKindOfClass:NSClassFromString(@"AWENormalModeTabBarNearbyTextView")]) return nil;
    id stroke=DyyinRead(inner,@"strokeLabel");
    return stroke!=primary && [stroke isKindOfClass:UILabel.class] && [stroke isDescendantOfView:button] ? stroke : nil;
}
static void DyyinTabLabelOpacity(UILabel *label,float opacity) {
    CALayer *layer=label.layer;
    if (!layer) return;

    if (opacity==0 && [layer animationForKey:@"opacity"]) [layer removeAnimationForKey:@"opacity"];
    if (layer.opacity==opacity) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.opacity=opacity;
    [CATransaction commit];
}
static void DyyinTabLabelRestore(DyyinTabLabelStateV103 *state) {
    if (!state) return;

    if (state.label.layer.opacity==0) DyyinTabLabelOpacity(state.label,state.originalOpacity);
    if (state.strokeLabel.layer.opacity==0) DyyinTabLabelOpacity(state.strokeLabel,state.strokeOriginalOpacity);
    [state.overlay removeFromSuperview]; state.overlay=nil; state.label=nil; state.strokeLabel=nil; state.key=nil;
}
static void DyyinTabLabelApply(UIView *button) {
    if (!NSThread.isMainThread || !button) return;
    DyyinTabLabelStateV103 *state=objc_getAssociatedObject(button,&DyyinTabLabelStateKey);
    if (!DyyinTabLabelEnabled || !DyyinTabLabelBar(button)) { DyyinTabLabelRestore(state); return; }
    UILabel *label=DyyinTabLabelOriginal(button);
    NSString *key=DyyinTabLabelKey(button);
    if (!label || !key) { DyyinTabLabelRestore(state); return; }
    [DyyinTabLabelButtons addObject:button];
    NSDictionary *rule=DyyinTabLabelRules[key];
    NSString *mode=rule[@"mode"] ?: (DyyinTabLabelHideAll ? @"hidden" : @"native");
    if ([mode isEqual:@"native"]) { DyyinTabLabelRestore(state); return; }
    if (!state) {
        state=[DyyinTabLabelStateV103 new];
        objc_setAssociatedObject(button,&DyyinTabLabelStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state.label!=label || ![state.key isEqual:key]) {
        DyyinTabLabelRestore(state); state.label=label; state.key=key; state.originalOpacity=label.layer.opacity;
    } else if (label.layer.opacity!=0) state.originalOpacity=label.layer.opacity;
    DyyinTabLabelOpacity(label,0);
    UILabel *stroke=DyyinTabLabelStroke(button,label);
    if (state.strokeLabel!=stroke) {
        if (state.strokeLabel.layer.opacity==0) DyyinTabLabelOpacity(state.strokeLabel,state.strokeOriginalOpacity);
        state.strokeLabel=stroke; state.strokeOriginalOpacity=stroke.layer.opacity;
    } else if (stroke.layer.opacity!=0) state.strokeOriginalOpacity=stroke.layer.opacity;
    DyyinTabLabelOpacity(stroke,0);
    if (![mode isEqual:@"custom"]) { [state.overlay removeFromSuperview]; state.overlay=nil; return; }
    if (!state.overlay) {
        state.overlay=[UILabel new]; state.overlay.userInteractionEnabled=NO;
        state.overlay.isAccessibilityElement=NO; state.overlay.accessibilityElementsHidden=YES;
        state.overlay.textAlignment=NSTextAlignmentCenter; state.overlay.numberOfLines=1;
        state.overlay.adjustsFontSizeToFitWidth=YES; state.overlay.minimumScaleFactor=.6;
        state.overlay.lineBreakMode=NSLineBreakByTruncatingTail;
        [button addSubview:state.overlay];
    }
    UILabel *overlay=state.overlay;
    overlay.text=rule[@"title"]; overlay.font=label.font; overlay.textColor=label.textColor;
    overlay.shadowColor=label.shadowColor; overlay.shadowOffset=label.shadowOffset;
    CGRect native=[label convertRect:label.bounds toView:button];
    CGFloat width=MAX(0,CGRectGetWidth(button.bounds)-12),height=MAX(CGRectGetHeight(native),label.font.lineHeight);
    overlay.frame=CGRectMake(CGRectGetMidX(button.bounds)-width/2,CGRectGetMidY(native)-height/2,width,height);
    BOOL hidden=label.hidden || CGRectIsEmpty(native);
    CGFloat alpha=state.originalOpacity;
    for (UIView *ancestor=label.superview;ancestor && ancestor!=button;ancestor=ancestor.superview) {
        if (ancestor.hidden) hidden=YES;
        alpha*=ancestor.alpha;
    }
    overlay.hidden=hidden; overlay.alpha=alpha;
}
static void DyyinTabLabelVisit(UIView *view) {
    if (!DyyinTabLabelEnabled) return;
    UIView *button=DyyinTabLabelButton(view);
    if (!button) return;
    if (DyyinTabLabelBar(button)) [DyyinTabLabelButtons addObject:button];
    DyyinTabLabelApply(button);
}
static void DyyinTabLabelDiscover(UIWindow *window) {
    if (!window) return;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:window]; NSUInteger visited=0;
    Class buttonClass=NSClassFromString(@"AWENormalModeTabBarButton");
    while (pending.count && visited++<2400) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if ([view isKindOfClass:buttonClass]) {
            if (DyyinTabLabelBar(view)) [DyyinTabLabelButtons addObject:view];
            DyyinTabLabelApply(view); continue;
        }
        for (UIView *child in view.subviews) if (pending.count<2400) [pending addObject:child];
    }
}
NSArray<NSDictionary *> *DyyinTabBarLabelItems(void) {
    if (!NSThread.isMainThread) return @[];
    if (!DyyinTabLabelButtons) DyyinTabLabelButtons=[NSHashTable weakObjectsHashTable];
    DyyinTabLabelLoadPreferences(); DyyinTabLabelDiscover(DyyinActiveWindow());
    NSMutableDictionary *items=[NSMutableDictionary new];
    for (UIView *button in DyyinTabLabelButtons.allObjects) {
        if (!button.window || !DyyinTabLabelBar(button)) continue;
        NSString *key=DyyinTabLabelKey(button); UILabel *label=DyyinTabLabelOriginal(button);
        if (!key || !label) continue;
        NSString *title=DyyinTabBarLabelNormalizeTitle(label.text ?: label.attributedText.string);
        if (!title.length) title=DyyinTabBarLabelNormalizeTitle(DyyinRead(DyyinRead(DyyinRead(button,@"innerView"),@"config"),@"text"));
        items[key]=@{@"key":key,@"title":title.length ? title : @"未命名底栏项",
            @"index":DyyinRead(button,@"index") ?: @0,@"present":@YES};
    }
    for (NSString *key in DyyinTabLabelRules) if (!items[key]) {
        NSString *original=DyyinTabLabelRules[key][@"original"];
        items[key]=@{@"key":key,@"title":original.length ? original : @"已保存底栏项",@"index":@(NSIntegerMax),@"present":@NO};
    }
    return [items.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSComparisonResult result=[a[@"index"] compare:b[@"index"]];
        return result==NSOrderedSame ? [a[@"key"] compare:b[@"key"]] : result;
    }];
}
static void DyyinTabLabelHook(NSString *className,NSString *methodName) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,methodName];
    if ([DyyinTabLabelHooks containsObject:key]) return;
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(methodName);
    Method method=class_getInstanceMethod(cls,selector); if (!method || method_getNumberOfArguments(method)!=2) return;
    char type[32]={0}; method_getReturnType(method,type,sizeof(type));
    if (strcmp(type+strspn(type,"rnNoORV"),"v")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id,SEL))original)(view,selector);
        DyyinTabLabelVisit(view);
    });
    BOOL installed=DyyinHook(cls,selector,replacement,&original);
    if (installed) [DyyinTabLabelHooks addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"TabLabels." stringByAppendingString:key],installed);
}
static void DyyinTabLabelInstallKnown(void) {
    if (!DyyinTabLabelEnabled) return;
    DyyinTabLabelHook(@"AWENormalModeTabBarButton",@"didMoveToSuperview");
    for (NSString *name in @[@"AWENormalModeTabBarGeneralButton",@"AWENormalModeTabBarTextView",
        @"AWENormalModeTabBarFeedView",@"AWENormalModeTabBarIconTextView",@"AWENormalModeTabBarVerticalView",@"AWENormalModeTabBarNearbyTextView"]) {
        DyyinTabLabelHook(name,@"layoutSubviews");
        DyyinTabLabelHook(name,@"didMoveToWindow");
    }
    DyyinTabLabelHook(@"AWENormalModeTabBarGeneralButton",@"layoutContentView");
    DyyinTabLabelHook(@"AWENormalModeTabBarNearbyTextView",@"updateTextStyle");
}
void DyyinPrepareTabBarLabelsForLaunch(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinPrepareTabBarLabelsForLaunch(); }); return; }
    DyyinTabLabelLoadPreferences();
    if (!DyyinTabLabelEnabled) return;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        if (!DyyinTabLabelButtons) DyyinTabLabelButtons=[NSHashTable weakObjectsHashTable];
        DyyinTabLabelHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil
            queue:nil usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if (key.length && ![key hasPrefix:@"tabLabels."]) return;
                DyyinInstallTabBarLabels();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) if ([name hasPrefix:@"AWENormalModeTabBar"]) {
                if (NSThread.isMainThread) DyyinTabLabelInstallKnown();
                else dispatch_async(dispatch_get_main_queue(),^{ DyyinTabLabelInstallKnown(); });
                break;
            }
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeVisibleNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            UIWindow *window=note.object;
            if (!NSThread.isMainThread || !DyyinTabLabelEnabled || ![window isKindOfClass:UIWindow.class] || window.windowLevel!=UIWindowLevelNormal) return;
            DyyinTabLabelInstallKnown();
            DyyinTabLabelDiscover(window);
        }];
    });
    DyyinTabLabelInstallKnown();
}
void DyyinInstallTabBarLabels(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallTabBarLabels(); }); return; }
    DyyinPrepareTabBarLabelsForLaunch();
    for (UIView *button in DyyinTabLabelButtons.allObjects) DyyinTabLabelApply(button);
    if (DyyinTabLabelEnabled) DyyinTabLabelDiscover(DyyinActiveWindow());
}
