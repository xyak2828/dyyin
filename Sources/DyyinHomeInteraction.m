// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinHomeInteraction.h"
#import "DyyinCore.h"
#import "DyyinQuickSettings.h"
#import <string.h>

static NSString *const DyyinHomeRetap = @"playback.keepHomeOnRetap";
static NSString *const DyyinHomePullRefresh = @"playback.disableRecommendPullRefresh";
static NSString *const DyyinHomeSingleColumn = @"playback.disableHomeDoubleColumn";

typedef NS_ENUM(NSUInteger, DyyinHomeRule) {
    DyyinHomeTabSelection, DyyinHomeRefreshType, DyyinHomeEntryAllowed,
    DyyinHomeEntryIcon, DyyinHomePreviewClick, DyyinHomeSquareRoute,
    DyyinHomeRefreshIcons, DyyinHomeTeenTabs, DyyinHomeTeenRoute,
    DyyinHomeTeenSwitch, DyyinHomeTeenIcon, DyyinHomeRecommendPan
};

typedef struct {
    const char *className;
    const char *selectorName;
    DyyinHomeRule rule;
    BOOL classMethod;
    IMP original;
} DyyinHomeMethod;

static DyyinHomeMethod DyyinHomeRefreshGesture = {
    "AWEFeedContainerViewController", "shouldBeginVerticalPanGesture:reason:", DyyinHomeRecommendPan, NO, NULL
};
static DyyinHomeMethod DyyinHomeMethods[] = {
    {"AWEBizTabBarFeedItemConfig", "bottomChannel:didSelectItemFromPreviousSelectedType:isByTap:clickContext:", DyyinHomeTabSelection, NO, NULL},
    {"AWEHPSwitchPreviewController", "refreshCurrentChannelWithType:", DyyinHomeRefreshType, NO, NULL},
    {"AWEHPSwitchPreviewController", "hpHandleTabBarDidSingleClick", DyyinHomePreviewClick, NO, NULL},
    {"AWEHPSwitchPreviewController", "switchToHomepageSquareChannel:source:", DyyinHomeSquareRoute, NO, NULL},
    {"AWEFeedDoubleColumnService", "canShowC2IconAndEnterDoubleColumnChannel", DyyinHomeEntryAllowed, YES, NULL},
    {"AWEFeedDoubleColumnService", "canEnterDoubleColumnChannelByC2Entrance", DyyinHomeEntryAllowed, YES, NULL},
    {"AWEFeedDoubleColumnManager", "canShowC2IconAndEnterDoubleColumnChannel", DyyinHomeEntryAllowed, NO, NULL},
    {"AWEFeedDoubleColumnManager", "canEnterDoubleColumnChannelByC2Entrance", DyyinHomeEntryAllowed, NO, NULL},
    {"AWEDCFeedSwitchPreViewViewSettingManager", "isDoubleColumnEntrySwitchON", DyyinHomeEntryAllowed, NO, NULL},
    {"AWEAwemeBaseViewController", "shouldHandlePinchToDoubleColumn", DyyinHomeEntryAllowed, NO, NULL},
    {"AWEAwemeBaseViewController", "flexPinch_shouldHandlePinchToDoubleColumn", DyyinHomeEntryAllowed, NO, NULL},
    {"AWEFeedFlexPinchAnimator", "shouldEnterDoubleColumn", DyyinHomeEntryAllowed, NO, NULL},
    {"AWEFeedFlexPinchAnimator", "canEnterDoubleColumn", DyyinHomeEntryAllowed, NO, NULL},
    {"AWEFeedRecommendChannelController", "updateTabBarDoubleColumnWithHide:", DyyinHomeEntryIcon, NO, NULL},
    {"AWEFeedRecommendChannelController", "processTabBarDoubleColumnIconWithHide:", DyyinHomeEntryIcon, NO, NULL},
    {"AWEFeedRecommendChannelController", "updateTopTabDoubleColumnWithHide:", DyyinHomeEntryIcon, NO, NULL},
    {"AWEHPRecommendDoubleColumnChannelController", "updateTabBarDoubleColumnWithHide:", DyyinHomeEntryIcon, NO, NULL},
    {"AWEHPRecommendDoubleColumnChannelController", "processTabBarDoubleColumnIconWithHide:", DyyinHomeEntryIcon, NO, NULL},
    {"AWEHPRecommendDoubleColumnChannelController", "updateTopTabDoubleColumnWithHide:", DyyinHomeEntryIcon, NO, NULL},
    {"AWEFeedRecommendChannelController", "c2HomepageViewEntryChange:", DyyinHomeRefreshIcons, NO, NULL},
    {"AWEHPRecommendDoubleColumnChannelController", "c2HomepageViewEntryChange:", DyyinHomeRefreshIcons, NO, NULL},
    {"AWETeenFeedRootViewController", "subTabVCTypeList", DyyinHomeTeenTabs, NO, NULL},
    {"AWETeenFeedRootViewController", "switchHomepageContentVCType:", DyyinHomeTeenRoute, NO, NULL},
    {"AWETeenHomepageChannelContainerViewController", "p_switchTo:animated:completion:", DyyinHomeTeenSwitch, NO, NULL},
    {"AWEBizTabBarTeenFeedItemConfig", "doubleColumnSwitchIcon:", DyyinHomeTeenIcon, NO, NULL},
    {"AWETeenFeedDoubleColumnGuidePopoverManager", "canShow", DyyinHomeEntryAllowed, NO, NULL}
};

static BOOL DyyinHomeMatches(Method method, char result, const char *arguments) {
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char type[32];
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != (result == 'T' ? @encode(BOOL)[0] : result) || type[1]) return NO;
    for (unsigned i = 0; arguments[i]; i++) {
        method_getArgumentType(method, i + 2, type, sizeof(type));
        if (arguments[i] == '*') {
            if (strcmp(type, "@?")) return NO;
        } else if (arguments[i] == '^') {
            if (strcmp(type, "^@")) return NO;
        } else if (type[0] != (arguments[i] == 'T' ? @encode(BOOL)[0] : arguments[i]) || type[1]) return NO;
    }
    return YES;
}

static BOOL DyyinHomeFlag(id owner, const char *selectorName) {
    SEL selector = sel_registerName(selectorName);
    if (!owner || !DyyinHomeMatches(class_getInstanceMethod(object_getClass(owner), selector), 'T', "")) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(owner, selector);
}

static id DyyinHomeObject(id owner, const char *name) {
    SEL selector = sel_registerName(name);
    if (!owner || !DyyinHomeMatches(class_getInstanceMethod(object_getClass(owner), selector), '@', "")) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(owner, selector);
}

static BOOL DyyinHomeTeenDoublePage(id page) {
    SEL selector = sel_registerName("vcType");
    return page && DyyinHomeMatches(class_getInstanceMethod(object_getClass(page), selector), 'q', "") &&
        ((long long (*)(id, SEL))objc_msgSend)(page, selector) == 19;
}

static BOOL DyyinHomeShowingDoubleColumn(id owner) {
    if (DyyinHomeFlag(owner, "withinDoubleColumnChannel") || DyyinHomeFlag(owner, "isInTargetHomepageSquareChannel")) return YES;
    Class manager = objc_lookUpClass("AWEFeedDoubleColumnManager");
    SEL shared = sel_registerName("sharedInstance");
    if (!manager || !DyyinHomeMatches(class_getClassMethod(manager, shared), '@', "")) return NO;
    id instance = ((id (*)(id, SEL))objc_msgSend)(manager, shared);
    return DyyinHomeFlag(instance, "isInSwitchPreviewPage");
}

static char DyyinHomeNativeTopHide;
static NSObject *DyyinHomeIconUpdate;
static NSString *const DyyinHomeEntryChange = @"kAWEStoreC2HomepageViewEntryChangeNotification";

static BOOL DyyinHomeHasSpecialEntry(id owner) {
    return DyyinHomeFlag(DyyinHomeObject(owner, "p_tryGetBottomTabEntryPluginController"), "hasSpecialEntry");
}

static void DyyinHomeSetIcon(id owner, const char *name, BOOL hidden) {
    SEL selector = sel_registerName(name);
    if (DyyinHomeMatches(class_getInstanceMethod(object_getClass(owner), selector), 'v', "T"))
        ((void (*)(id, SEL, BOOL))objc_msgSend)(owner, selector, hidden);
}

static void DyyinHomeUpdateIcons(void) {
    static BOOL previousSingleColumn;
    BOOL single = DyyinBool(DyyinHomeSingleColumn);
    if (single == previousSingleColumn) return;
    previousSingleColumn = single;
    [NSNotificationCenter.defaultCenter postNotificationName:DyyinHomeEntryChange object:DyyinHomeIconUpdate];
    if (single) {
        id guide = DyyinHomeObject(objc_lookUpClass("AWETeenFeedDoubleColumnGuidePopoverManager"), "sharedManager");
        SEL dismiss = sel_registerName("dismissPopoverIfNeeded");
        if (DyyinHomeFlag(guide, "isPopoverShowing") &&
            DyyinHomeMatches(class_getInstanceMethod(object_getClass(guide), dismiss), 'v', ""))
            ((void (*)(id, SEL))objc_msgSend)(guide, dismiss);
    }
}

static IMP DyyinHomeReplacement(DyyinHomeMethod *spec, SEL selector, Method method) {
    switch (spec->rule) {
        case DyyinHomeTabSelection:
            if (!DyyinHomeMatches(method, 'v', "@qT@")) return NULL;
            return imp_implementationWithBlock(^(id owner, id channel, long long previous, BOOL byTap, id context) {

                if (previous == 0 && byTap && DyyinBool(DyyinHomeRetap)) byTap = NO;
                ((void (*)(id, SEL, id, long long, BOOL, id))spec->original)(owner, selector, channel, previous, byTap, context);
            });
        case DyyinHomeRecommendPan:
            if (!DyyinHomeMatches(method, 'T', "@^")) return NULL;
            return imp_implementationWithBlock(^BOOL(id owner, id pan, id __autoreleasing *reason) {
                UIWindow *window=((UIViewController *)owner).viewIfLoaded.window;
                if ((window && DyyinQuickCardIsOpen(window)) ||
                    (DyyinBool(DyyinHomePullRefresh) &&
                     [DyyinHomeObject(owner, "hpTopTabGetCurrentChannelID") isEqual:@"homepage_hot"])) {
                    if (reason) *reason = @"抖音功能优化 已暂停下拉刷新";
                    return NO;
                }
                return ((BOOL (*)(id, SEL, id, id __autoreleasing *))spec->original)(owner, selector, pan, reason);
            });
        case DyyinHomeRefreshType:
            if (!DyyinHomeMatches(method, 'v', "q")) return NULL;
            return imp_implementationWithBlock(^(id owner, long long type) {

                if (type == 1 && DyyinBool(DyyinHomeRetap)) return;
                ((void (*)(id, SEL, long long))spec->original)(owner, selector, type);
            });
        case DyyinHomeEntryAllowed:
            if (!DyyinHomeMatches(method, 'T', "")) return NULL;
            return imp_implementationWithBlock(^BOOL(id owner) {
                return !DyyinBool(DyyinHomeSingleColumn) && ((BOOL (*)(id, SEL))spec->original)(owner, selector);
            });
        case DyyinHomeEntryIcon:
            if (!DyyinHomeMatches(method, 'v', "T")) return NULL;
            return imp_implementationWithBlock(^(id owner, BOOL hide) {
                BOOL top = sel_isEqual(selector, sel_registerName("updateTopTabDoubleColumnWithHide:"));
                if (top) objc_setAssociatedObject(owner, &DyyinHomeNativeTopHide, @(hide), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (!hide && DyyinBool(DyyinHomeSingleColumn) && !DyyinHomeShowingDoubleColumn(owner)) {

                    if (!top && DyyinHomeHasSpecialEntry(owner)) {
                        ((void (*)(id, SEL, BOOL))spec->original)(owner, selector, hide);
                        return;
                    }
                    hide = YES;
                }
                ((void (*)(id, SEL, BOOL))spec->original)(owner, selector, hide);
            });
        case DyyinHomePreviewClick:
            if (!DyyinHomeMatches(method, 'T', "")) return NULL;
            return imp_implementationWithBlock(^BOOL(id owner) {
                if (DyyinBool(DyyinHomeSingleColumn) && DyyinHomeFlag(owner, "isInTargetHomepageHotChannel") &&
                    !DyyinHomeShowingDoubleColumn(owner)) return NO;
                return ((BOOL (*)(id, SEL))spec->original)(owner, selector);
            });
        case DyyinHomeRefreshIcons:
            if (!DyyinHomeMatches(method, 'v', "@")) return NULL;
            return imp_implementationWithBlock(^(id owner, NSNotification *note) {
                if (note.object != DyyinHomeIconUpdate) {
                    ((void (*)(id, SEL, id))spec->original)(owner, selector, note);
                    return;
                }
                if (!DyyinHomeFlag(owner, "isMainTabSelected") || !DyyinHomeFlag(owner, "isRecommendChannelSelected") ||
                    DyyinHomeShowingDoubleColumn(owner)) return;
                BOOL single = DyyinBool(DyyinHomeSingleColumn);
                if (!DyyinHomeHasSpecialEntry(owner)) {
                    if (single) DyyinHomeSetIcon(owner, "processTabBarDoubleColumnIconWithHide:", YES);
                    else DyyinHomeSetIcon(owner, "updateTabBarDoubleColumnWithHide:", NO);
                }

                BOOL nativeHide = [objc_getAssociatedObject(owner, &DyyinHomeNativeTopHide) boolValue];
                DyyinHomeSetIcon(owner, "updateTopTabDoubleColumnWithHide:", nativeHide);
            });
        case DyyinHomeTeenTabs:
            if (!DyyinHomeMatches(method, '@', "")) return NULL;
            return imp_implementationWithBlock(^id(id owner) {
                id tabs = ((id (*)(id, SEL))spec->original)(owner, selector);
                if (!DyyinBool(DyyinHomeSingleColumn) || ![tabs isKindOfClass:NSArray.class] ||
                    DyyinHomeTeenDoublePage(DyyinHomeObject(owner, "currentViewController"))) return tabs;
                NSUInteger index = [tabs indexOfObject:@19];
                if (index == NSNotFound) return tabs;

                NSMutableArray *singleTabs = [tabs mutableCopy];
                singleTabs[index] = @0;
                return singleTabs.copy;
            });
        case DyyinHomeTeenRoute:
            if (!DyyinHomeMatches(method, 'v', "q")) return NULL;
            return imp_implementationWithBlock(^(id owner, long long type) {
                if (type == 19 && DyyinBool(DyyinHomeSingleColumn)) return;
                ((void (*)(id, SEL, long long))spec->original)(owner, selector, type);
            });
        case DyyinHomeTeenSwitch:
            if (!DyyinHomeMatches(method, 'v', "@T*")) return NULL;
            return imp_implementationWithBlock(^(id owner, id target, BOOL animated, void (^completion)(void)) {
                if (DyyinBool(DyyinHomeSingleColumn) && DyyinHomeTeenDoublePage(target)) return;
                ((void (*)(id, SEL, id, BOOL, void (^)(void)))spec->original)(owner, selector, target, animated, completion);
            });
        case DyyinHomeTeenIcon:
            if (!DyyinHomeMatches(method, 'v', "T")) return NULL;
            return imp_implementationWithBlock(^(id owner, BOOL show) {
                if (show && DyyinBool(DyyinHomeSingleColumn)) {
                    id root = DyyinHomeObject(owner, "teenFeedController");
                    show = DyyinHomeTeenDoublePage(DyyinHomeObject(root, "currentViewController"));
                }
                ((void (*)(id, SEL, BOOL))spec->original)(owner, selector, show);
            });
        case DyyinHomeSquareRoute:
            if (!DyyinHomeMatches(method, 'v', "@@")) return NULL;
            return imp_implementationWithBlock(^(id owner, id channel, id source) {
                if (DyyinBool(DyyinHomeSingleColumn)) return;
                ((void (*)(id, SEL, id, id))spec->original)(owner, selector, channel, source);
            });
    }
    return NULL;
}

static void DyyinHomeInstallMethod(DyyinHomeMethod *spec) {
    if (spec->original) return;
    Class cls = objc_lookUpClass(spec->className);
    if (!cls) return;
    if (spec->classMethod) cls = object_getClass(cls);
    SEL selector = sel_registerName(spec->selectorName);
    IMP replacement = DyyinHomeReplacement(spec, selector, class_getInstanceMethod(cls, selector));
    if (!replacement) return;
    BOOL installed = DyyinHook(cls, selector, replacement, &spec->original);
    DyyinRecordHook([NSString stringWithFormat:@"HomeInteraction.%s.%s", spec->className, spec->selectorName], installed);
    if (!installed) imp_removeBlock(replacement);
}

void DyyinInstallHomeRefreshGesture(void) { DyyinHomeInstallMethod(&DyyinHomeRefreshGesture); }

static void DyyinHomeScan(void) {
    DyyinInstallHomeRefreshGesture();
    for (NSUInteger i = 0; i < sizeof(DyyinHomeMethods)/sizeof(DyyinHomeMethods[0]); i++)
        DyyinHomeInstallMethod(&DyyinHomeMethods[i]);
}

void DyyinInstallHomeInteraction(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallHomeInteraction(); });
        return;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinHomeIconUpdate = [NSObject new];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key = note.userInfo[@"key"];
                if (!key.length || [key isEqual:DyyinHomeSingleColumn]) DyyinHomeUpdateIcons();
            }];
        NSMutableSet *names = [NSMutableSet setWithObject:@(DyyinHomeRefreshGesture.className)];
        for (NSUInteger i = 0; i < sizeof(DyyinHomeMethods)/sizeof(DyyinHomeMethods[0]); i++) {
            [names addObject:@(DyyinHomeMethods[i].className)];
        }
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                for (NSString *name in note.userInfo[NSLoadedClasses]) {
                    if ([names containsObject:name]) {
                        dispatch_async(dispatch_get_main_queue(), ^{ DyyinHomeScan(); });
                        break;
                    }
                }
            }];
    });
    DyyinHomeScan();
    DyyinHomeUpdateIcons();
}
