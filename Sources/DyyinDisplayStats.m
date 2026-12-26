// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinDisplayStats.h"
#import "DyyinDisplayStatsPolicy.h"
#import "DyyinCore.h"
#import "DyyinRadarUI.h"

static NSString *const DyyinStatsEnabledKey = @"displayStats.enabled";
static NSString *const DyyinStatsAccountsKey = @"displayStats.accounts";
static NSHashTable *DyyinStatsDisplays;
static BOOL DyyinStatsRefreshQueued;
static NSMutableDictionary *DyyinStatsKnownVideos;
static void DyyinStatsRefreshDisplays(void);
static void DyyinStatsBindProfile(id section, id cell);
static void DyyinStatsBindLegacyProfile(id view);
static void DyyinStatsObserveVideo(id model);
static UIViewController *DyyinStatsVideosController(void);
static void DyyinStatsEditField(UIViewController *presenter, NSString *account, NSString *section,
    NSString *videoID, NSString *field, NSString *title, BOOL (^guard)(void), dispatch_block_t changed);
static char DyyinStatsRelationTypesKey;
static const char *DyyinStatsCommentHeaderClass = "_TtC28AWECommentPanelListSwiftImpl36CommentVCHeaderCommentCountComponent";
static void DyyinStatsRefreshCommentHeader(UIView *header);
static void DyyinStatsRefreshCommentButton(id element);

static BOOL DyyinStatsFlag(id value) {
    return ([value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class]) && [value boolValue];
}

static NSDictionary *DyyinStatsAccountConfig(NSString *account) {
    id accounts = [DyyinPreferences() objectForKey:DyyinStatsAccountsKey];
    id config = account.length && [accounts isKindOfClass:NSDictionary.class] ? accounts[account] : nil;
    return [config isKindOfClass:NSDictionary.class] ? config : @{};
}

static NSString *DyyinStatsValueString(id value) {
    return [value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
}

static BOOL DyyinStatsSaveConfig(NSString *account, NSDictionary *config) {
    if (!DyyinDisplayStatsSameAccount(YES, account.UTF8String, DyyinCurrentAccountID().UTF8String)) return NO;
    id saved = [DyyinPreferences() objectForKey:DyyinStatsAccountsKey];
    NSMutableDictionary *accounts = [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary dictionary];
    if (config.count) accounts[account] = config; else [accounts removeObjectForKey:account];
    DyyinSet(DyyinStatsAccountsKey, accounts.count ? accounts : nil);
    DyyinStatsRefreshDisplays();
    return YES;
}

static BOOL DyyinStatsEnabledForOwner(NSString *owner) {
    return DyyinDisplayStatsSameAccount(DyyinBool(DyyinStatsEnabledKey), owner.UTF8String, DyyinCurrentAccountID().UTF8String);
}

static NSDictionary *DyyinStatsVideoEntry(NSString *account, NSString *videoID) {
    id entries = DyyinStatsAccountConfig(account)[@"videos"];
    id entry = [entries isKindOfClass:NSDictionary.class] && videoID.length ? entries[videoID] : nil;
    return [entry isKindOfClass:NSDictionary.class] ? entry : @{};
}

static NSNumber *DyyinStatsNumber(NSString *section, NSString *field, NSString *owner) {
    NSString *account = DyyinCurrentAccountID();
    if (!DyyinDisplayStatsSameAccount(DyyinBool(DyyinStatsEnabledKey), owner.UTF8String, account.UTF8String)) return nil;
    NSDictionary *config = DyyinStatsAccountConfig(account);
    id values = config[section];
    id value = [values isKindOfClass:NSDictionary.class] ? values[field] : nil;
    if (![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class]) return nil;
    NSString *text = [value isKindOfClass:NSString.class] ? value : [value stringValue];
    uint64_t number = 0;
    return DyyinDisplayStatsParse(text.UTF8String, &number) == DyyinDisplayStatsCustom ? @(number) : nil;
}

static BOOL DyyinStatsMethod(Class cls, SEL selector, char result, const char *arguments) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    size_t count = strlen(arguments);
    if (signature.numberOfArguments != count + 2 || signature.methodReturnType[0] != result) return NO;
    for (size_t i = 0; i < count; i++) {
        char actual = [signature getArgumentTypeAtIndex:i + 2][0];
        if (actual != arguments[i] && !(arguments[i] == 'B' && actual == 'c')) return NO;
    }
    return YES;
}

static void DyyinStatsTrack(id object) {
    if (object && NSThread.isMainThread) [DyyinStatsDisplays addObject:object];
}

static NSString *DyyinStatsContextOwner(id context) {
    if (![DyyinRead(context, @"isCurrentUser") boolValue]) return nil;
    NSString *owner = DyyinIdentifier(DyyinRead(DyyinRead(context, @"userModel"), @"userID"));
    if (!owner.length) owner = DyyinIdentifier(DyyinRead(context, @"userId"));
    return owner;
}

static NSString *DyyinStatsProfileField(id component, id item) {
    NSString *name = NSStringFromClass([component class]);
    if ([name isEqualToString:@"AWEProfileSocialStatisticPraiseComponent"]) return @"praise";
    if ([name isEqualToString:@"AWEProfileSocialStatisticFansComponent"]) return @"fans";
    if ([name isEqualToString:@"AWEProfileSocialStatisticFollowComponent"]) return @"follow";
    if ([name isEqualToString:@"AWEProfileSocialStatisticMutualComponent"]) return @"mutual";
    if ([name isEqualToString:@"AWEProfileSocialStatisticFriendComponent"]) {
        for (NSString *key in @[@"title", @"name", @"text"])
            if ([DyyinRead(item, key) isEqual:@"互关"]) return @"mutual";
    }
    return nil;
}

static id (*DyyinStatsOriginalProfileCount)(id, SEL, id);
static void (*DyyinStatsOriginalProfileApply)(id, SEL, id, long long, id, id);

static id DyyinStatsProfileComponent(id section, id item) {
    id identifier = DyyinRead(item, @"modelID");
    id components = DyyinRead(section, @"components");
    return [identifier isKindOfClass:NSNumber.class] && [components isKindOfClass:NSDictionary.class] ? components[identifier] : nil;
}

static id DyyinStatsProfileCount(id self, SEL selector, id item) {
    id raw = DyyinStatsOriginalProfileCount(self, selector, item);
    DyyinStatsTrack(self);
    id component = DyyinStatsProfileComponent(self, item);
    NSString *field = DyyinStatsProfileField(component, item);
    NSNumber *number = field ? DyyinStatsNumber(@"profile", field, DyyinStatsContextOwner(DyyinRead(component, @"context"))) : nil;
    return number ?: raw;
}

static void DyyinStatsProfileApply(id self, SEL selector, id text, long long itemID, id cell, id component) {
    DyyinStatsTrack(self);
    id item = nil;
    SEL itemSelector = NSSelectorFromString(@"p_itemForItemId:");
    if (DyyinStatsMethod([self class], itemSelector, '@', "q"))
        item = ((id (*)(id, SEL, long long))objc_msgSend)(self, itemSelector, itemID);
    NSString *field = DyyinStatsProfileField(component, item);
    NSNumber *number = field ? DyyinStatsNumber(@"profile", field, DyyinStatsContextOwner(DyyinRead(component, @"context"))) : nil;
    DyyinStatsOriginalProfileApply(self, selector, number ? number.stringValue : text, itemID, cell, component);
    DyyinStatsBindProfile(self, cell);
}

static void (*DyyinStatsOriginalProfileConfig)(id, SEL, id, long long, id);
static void DyyinStatsProfileConfig(id self, SEL selector, id cell, long long index, id model) {
    DyyinStatsOriginalProfileConfig(self, selector, cell, index, model);
    DyyinStatsTrack(self);
    DyyinStatsBindProfile(self, cell);
}

typedef struct {
    const char *selector;
    const char *field;
    const char *property;
    IMP original;
} DyyinStatsLegacyProfileHook;

static DyyinStatsLegacyProfileHook DyyinStatsLegacyProfiles[] = {
    {"updatePraiseLabel:isLoaded:", "praise", "praiseCount", NULL},
    {"updateFollowLabel:isLoaded:", "follow", "followingCount", NULL},
    {"updateFansLabel:isLoaded:", "fans", "fansCount", NULL},
    {"updateFriendsLabel:isLoaded:", "mutual", "friendCount", NULL}
};

static NSString *DyyinStatsLegacyOwner(id view) {
    id config = DyyinRead(view, @"config");
    if (![DyyinRead(config, @"isCurrentUser") boolValue]) return nil;
    NSString *owner = DyyinStatsContextOwner(DyyinRead(config, @"context"));
    return owner.length ? owner : DyyinIdentifier(DyyinRead(DyyinRead(config, @"currentUser"), @"userID"));
}

static void DyyinStatsLegacyLabel(id self, SEL selector, id count, BOOL loaded) {
    for (NSUInteger i = 0; i < sizeof(DyyinStatsLegacyProfiles) / sizeof(DyyinStatsLegacyProfiles[0]); i++) {
        DyyinStatsLegacyProfileHook *hook = &DyyinStatsLegacyProfiles[i];
        if (!hook->original || selector != sel_registerName(hook->selector)) continue;
        DyyinStatsTrack(self);
        NSString *field = @(hook->field);
        if ([field isEqualToString:@"mutual"] && ![DyyinRead(DyyinRead(self, @"config"), @"friendPrefixTitle") isEqual:@"互关"])
            field = nil;
        NSNumber *number = field ? DyyinStatsNumber(@"profile", field, DyyinStatsLegacyOwner(self)) : nil;
        @try { ((void (*)(id, SEL, id, BOOL))hook->original)(self, selector, number ?: count, number ? YES : loaded); }
        @finally {
            if (number) DyyinWrite(self, @(hook->property), count);
        }
        DyyinStatsBindLegacyProfile(self);
        return;
    }
}

static NSString *DyyinStatsVideoOwner(id model) {
    Class cls = NSClassFromString(@"AWEAwemeModel");
    if (!cls || ![model isKindOfClass:cls] || [DyyinRead(model, @"awemeType") integerValue] == 101) return nil;
    return DyyinIdentifier(DyyinRead(DyyinRead(model, @"author"), @"userID"));
}

static id DyyinStatsVideoModel(id object) {
    Class cls = NSClassFromString(@"AWEAwemeModel");
    if (cls && [object isKindOfClass:cls]) return object;
    for (NSString *key in @[@"model", @"awemeModel", @"data"]) {
        id model = DyyinRead(object, key);
        if (cls && [model isKindOfClass:cls]) return model;
    }
    for (NSString *key in @[@"viewModel", @"element"]) {
        id model = DyyinRead(DyyinRead(object, key), @"model");
        if (cls && [model isKindOfClass:cls]) return model;
    }
    return nil;
}

static NSNumber *DyyinStatsVideoNumber(id model, NSString *field) {
    NSString *owner = DyyinStatsVideoOwner(model), *account = DyyinCurrentAccountID();
    NSString *videoID = DyyinIdentifier(DyyinRead(model, @"itemID"));
    BOOL sameAccount = DyyinDisplayStatsSameAccount(YES, owner.UTF8String, account.UTF8String);
    NSDictionary *config = sameAccount ? DyyinStatsAccountConfig(account) : @{};
    NSDictionary *entry = DyyinStatsVideoEntry(account, videoID);
    id common = config[@"video"], specific = entry[@"values"];
    NSString *commonValue = [common isKindOfClass:NSDictionary.class] ? DyyinStatsValueString(common[field]) : nil;
    NSString *itemValue = [specific isKindOfClass:NSDictionary.class] ? DyyinStatsValueString(specific[field]) : nil;
    uint64_t value = 0;
    DyyinDisplayStatsInput resolved = DyyinDisplayStatsResolve(DyyinBool(DyyinStatsEnabledKey),
        sameAccount, DyyinStatsFlag(entry[@"original"]), itemValue.UTF8String, commonValue.UTF8String, &value);
    return resolved == DyyinDisplayStatsCustom ? @(value) : nil;
}

static id (*DyyinStatsOriginalStatistics)(id, SEL);
typedef struct DyyinStatsRenderFrame {
    void *model;
    void *statistics;
    struct DyyinStatsRenderFrame *previous;
} DyyinStatsRenderFrame;
static __thread DyyinStatsRenderFrame *DyyinStatsRenderScope;

static id DyyinStatsStatistics(id self, SEL selector) {
    DyyinStatsRenderFrame *frame = DyyinStatsRenderScope;
    if (frame && frame->model == (__bridge void *)self && frame->statistics)
        return (__bridge id)frame->statistics;
    return DyyinStatsOriginalStatistics(self, selector);
}

static id DyyinStatsVideoSnapshot(id model) {
    if (!DyyinStatsOriginalStatistics) return nil;
    NSString *owner = DyyinStatsVideoOwner(model);
    if (!owner.length) return nil;
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *field in @[@"diggCount", @"commentCount", @"favoriteCount", @"shareCount", @"playCount"]) {
        NSNumber *number = DyyinStatsVideoNumber(model, field);
        if (number) values[field] = number;
    }
    if (!values.count) return nil;
    id raw = DyyinStatsOriginalStatistics(model, @selector(statistics));
    if (![raw respondsToSelector:@selector(copyWithZone:)]) return nil;
    id snapshot = nil;
    @try {
        snapshot = [raw copy];
        if (!snapshot || snapshot == raw) return nil;
        for (NSString *field in values) if (!DyyinWrite(snapshot, field, values[field])) return nil;
    } @catch (__unused NSException *exception) { return nil; }
    return snapshot;
}

static void DyyinStatsRender(id model, dispatch_block_t render) {
    if (!NSThread.isMainThread || !model) { render(); return; }
    DyyinStatsObserveVideo(model);
    __attribute__((objc_precise_lifetime)) id heldModel = model;
    __attribute__((objc_precise_lifetime)) id snapshot = DyyinStatsVideoSnapshot(heldModel);
    DyyinStatsRenderFrame frame = {(__bridge void *)heldModel, (__bridge void *)snapshot, DyyinStatsRenderScope};
    DyyinStatsRenderScope = &frame;
    @try { render(); }
    @finally { DyyinStatsRenderScope = frame.previous; }
}

typedef struct {
    const char *className;
    const char *selector;
    const char *field;
    IMP original;
} DyyinStatsVideoHook;

static DyyinStatsVideoHook DyyinStatsVideoUpdates[] = {
    {"AWEPlayInteractionLikeViewSubElement", "updateDiggCount", "diggCount", NULL},
    {"AWEPlayInteractionFavoriteElement", "updateFavoriteCount", "favoriteCount", NULL},
    {"AWEPlayInteractionCommentElement", "updateCommentCount", "commentCount", NULL},
    {"AWEPlayInteractionStandardCommentElement", "updateCommentCount", "commentCount", NULL},
    {"AWEPlayInteractionShareElement", "updateShareButton", "shareCount", NULL},
    {"AWEMVCardDiggResource", "updateLikeString", NULL, NULL}
};
static DyyinStatsVideoHook DyyinStatsVideoFormatters[] = {
    {"AWEPlayInteractionFavoriteElement", "showStringFromNumber:", "favoriteCount", NULL},
    {"AWEPlayInteractionCommentElement", "showStringFromNumber:", "commentCount", NULL},
    {"AWEPlayInteractionStandardCommentElement", "showStringFromNumber:", "commentCount", NULL},
    {"AWEPlayInteractionShareElement", "showStringFromNumber:", "shareCount", NULL}
};

static DyyinStatsVideoHook *DyyinStatsFindVideoHook(id object, SEL selector, DyyinStatsVideoHook *hooks, NSUInteger count) {
    for (Class cls = [object class]; cls; cls = class_getSuperclass(cls))
        for (NSUInteger i = 0; i < count; i++)
            if (hooks[i].original && cls == objc_getClass(hooks[i].className) && selector == sel_registerName(hooks[i].selector)) return &hooks[i];
    return NULL;
}

static void DyyinStatsVideoUpdate(id self, SEL selector) {
    DyyinStatsVideoHook *hook = DyyinStatsFindVideoHook(self, selector, DyyinStatsVideoUpdates, sizeof(DyyinStatsVideoUpdates) / sizeof(DyyinStatsVideoUpdates[0]));
    if (!hook) return;
    DyyinStatsTrack(self);
    if (hook->field && !strcmp(hook->field, "commentCount")) {
        ((void (*)(id, SEL))hook->original)(self, selector);
        DyyinStatsObserveVideo(DyyinStatsVideoModel(self));
        DyyinStatsRefreshCommentButton(self);
        return;
    }
    DyyinStatsRender(DyyinStatsVideoModel(self), ^{ ((void (*)(id, SEL))hook->original)(self, selector); });
}

static id DyyinStatsVideoFormat(id self, SEL selector, id count) {
    DyyinStatsVideoHook *hook = DyyinStatsFindVideoHook(self, selector, DyyinStatsVideoFormatters, sizeof(DyyinStatsVideoFormatters) / sizeof(DyyinStatsVideoFormatters[0]));
    if (!hook) return count;
    DyyinStatsTrack(self);
    NSNumber *number = DyyinStatsVideoNumber(DyyinStatsVideoModel(self), @(hook->field));
    return ((id (*)(id, SEL, id))hook->original)(self, selector, number ?: count);
}

static void DyyinStatsRefreshCommentButton(id element) {
    if (!NSThread.isMainThread) return;
    NSNumber *number = DyyinStatsVideoNumber(DyyinStatsVideoModel(element), @"commentCount");
    id button = DyyinRead(element, @"commentButton");
    NSString *text = DyyinRead(button, @"labelString");
    if (!number || ![button isKindOfClass:UIControl.class] || ![text isKindOfClass:NSString.class] || !text.length || DyyinStatsFlag(DyyinRead(button, @"guideAnimating"))) return;
    static NSRegularExpression *numeric;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ numeric = [NSRegularExpression regularExpressionWithPattern:@"^[0-9][0-9,.]*(?:万|亿|[kKwW])?\\+?$" options:0 error:nil]; });
    BOOL isCount = [numeric firstMatchInString:text options:0 range:NSMakeRange(0, text.length)] != nil;
    id defaultTitle = DyyinRead(element, @"commentButtonLabelString");
    if (!isCount && ![text isEqual:defaultTitle]) return;
    SEL formatter = NSSelectorFromString(@"showStringFromNumber:"), setter = NSSelectorFromString(@"setLabelString:");
    if (!DyyinStatsMethod([element class], formatter, '@', "@") || !DyyinStatsMethod([button class], setter, 'v', "@")) return;
    id display = ((id (*)(id, SEL, id))objc_msgSend)(element, formatter, number);
    if ([display isKindOfClass:NSString.class]) ((void (*)(id, SEL, id))objc_msgSend)(button, setter, display);
}

typedef struct DyyinStatsWorkFrame {
    void *context;
    void *model;
    struct DyyinStatsWorkFrame *previous;
} DyyinStatsWorkFrame;
static __thread DyyinStatsWorkFrame *DyyinStatsWorkScope;
static id (*DyyinStatsOriginalWorkFormat)(id, SEL, long long);
static id DyyinStatsWorkFormat(id self, SEL selector, long long count) {
    DyyinStatsWorkFrame *frame = DyyinStatsWorkScope;
    if (NSThread.isMainThread && frame) {
        NSString *icon = DyyinRead((__bridge id)frame->context, @"imageName");
        if ([icon isKindOfClass:NSString.class] && DyyinDisplayStatsWorkShowsPlays(icon.UTF8String)) {
            NSNumber *number = DyyinStatsVideoNumber((__bridge id)frame->model, @"playCount");
            if (number) count = number.longLongValue;
        }
    }
    return DyyinStatsOriginalWorkFormat(self, selector, count);
}

static void (*DyyinStatsOriginalWorkContent)(id, SEL, id);
static void DyyinStatsWorkContent(id self, SEL selector, id model) {
    DyyinStatsTrack(self);
    DyyinStatsWorkFrame frame = {(__bridge void *)self, (__bridge void *)model, DyyinStatsWorkScope};
    DyyinStatsWorkScope = &frame;
    @try { DyyinStatsRender(model, ^{ DyyinStatsOriginalWorkContent(self, selector, model); }); }
    @finally { DyyinStatsWorkScope = frame.previous; }
}

static id (*DyyinStatsOriginalPlayDescription)(id, SEL, id, id);
static id DyyinStatsPlayDescription(id self, SEL selector, id count, id model) {
    DyyinStatsTrack(self); DyyinStatsObserveVideo(model);
    NSNumber *number = NSThread.isMainThread ? DyyinStatsVideoNumber(model, @"playCount") : nil;
    return DyyinStatsOriginalPlayDescription(self, selector, number ? number.stringValue : count, model);
}
static void DyyinStatsRefreshPlayView(id view) {
    if (!DyyinStatsOriginalPlayDescription) return;
    id model = DyyinStatsVideoModel(view), rawCount = DyyinRead(view, @"playCount"), label = DyyinRead(view, @"playCountLabel");
    if (!model || ![rawCount isKindOfClass:NSString.class] || ![label isKindOfClass:UILabel.class]) return;
    id text = DyyinStatsPlayDescription(view, NSSelectorFromString(@"playCountDescWithPlayCount:forModel:"), rawCount, model);
    if ([text isKindOfClass:NSString.class] && ![((UILabel *)label).text isEqual:text]) {
        ((UILabel *)label).text = text;
        if ([view isKindOfClass:UIView.class]) [(UIView *)view setNeedsLayout];
    }
}

static id (*DyyinStatsOriginalCardDiggString)(id, SEL, id);
static id DyyinStatsCardDiggString(id self, SEL selector, id model) {
    __block id value = nil;
    DyyinStatsTrack(self);
    DyyinStatsRender(model, ^{ value = DyyinStatsOriginalCardDiggString(self, selector, model); });
    return value;
}

static void (*DyyinStatsOriginalCellDigg)(id, SEL, long long);
static void DyyinStatsCellDigg(id self, SEL selector, long long count) {
    DyyinStatsTrack(self);
    id model = DyyinStatsVideoModel(self);
    DyyinStatsObserveVideo(model);
    NSNumber *number = DyyinStatsVideoNumber(model, @"diggCount");
    DyyinStatsOriginalCellDigg(self, selector, number ? number.longLongValue : count);
}

static void DyyinStatsRefreshProfile(id section) {
    if (!DyyinStatsOriginalProfileCount || !DyyinStatsOriginalProfileApply) return;
    id cell = DyyinRead(section, @"currentCell");
    id components = DyyinRead(section, @"components");
    SEL itemSelector = NSSelectorFromString(@"p_itemForItemId:");
    if (!cell || ![components isKindOfClass:NSDictionary.class] || !DyyinStatsMethod([section class], itemSelector, '@', "q")) return;
    for (id identifier in [components allKeys]) {
        if (![identifier isKindOfClass:NSNumber.class]) continue;
        id component = components[identifier];
        id item = ((id (*)(id, SEL, long long))objc_msgSend)(section, itemSelector, [identifier longLongValue]);
        if (!item || !DyyinStatsProfileField(component, item)) continue;
        id raw = DyyinStatsOriginalProfileCount(section, NSSelectorFromString(@"p_displayCountForItem:"), item);
        if (![raw respondsToSelector:@selector(stringValue)]) continue;
        DyyinStatsProfileApply(section, NSSelectorFromString(@"p_applyDisplayText:itemId:cell:component:"), [raw stringValue], [identifier longLongValue], cell, component);
    }
}

static void DyyinStatsRefreshDisplays(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinStatsRefreshDisplays(); }); return; }
    if (DyyinStatsRefreshQueued) return;
    DyyinStatsRefreshQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinStatsRefreshQueued = NO;
        for (id object in DyyinStatsDisplays.allObjects) {
            @try {
                NSString *name = NSStringFromClass([object class]);
                if ([name isEqualToString:@"AWEProfileHeaderSocialStatisticSectionControllerV2"]) {
                    DyyinStatsRefreshProfile(object); continue;
                }
                if ([object isKindOfClass:NSClassFromString(@"AWEFollowListContainerViewController")]) {
                    SEL selector = NSSelectorFromString(@"__updateCountWithType:");
                    NSSet *types = objc_getAssociatedObject(object, &DyyinStatsRelationTypesKey);
                    if (DyyinStatsMethod([object class], selector, 'v', "Q"))
                        for (NSNumber *type in types.allObjects) ((void (*)(id, SEL, unsigned long long))objc_msgSend)(object, selector, type.unsignedLongLongValue);
                    continue;
                }
                if ([object isKindOfClass:objc_getClass(DyyinStatsCommentHeaderClass)]) { DyyinStatsRefreshCommentHeader(object); continue; }
                if ([object isKindOfClass:NSClassFromString(@"AWEFeedBottomBarVideoAnalysisEntranceViewV2")]) { DyyinStatsRefreshPlayView(object); continue; }
                if ([object isKindOfClass:NSClassFromString(@"AWEProfileSocialStatisticView")]) {
                    SEL selector = NSSelectorFromString(@"p_updateSocialStatisticContent:");
                    if (DyyinStatsMethod([object class], selector, 'v', "B")) ((void (*)(id, SEL, BOOL))objc_msgSend)(object, selector, NO);
                    continue;
                }
                if ([object isKindOfClass:NSClassFromString(@"AWEUserWorkCellContext")]) {
                    id model = DyyinRead(object, @"data");
                    if (model && DyyinStatsOriginalWorkContent) DyyinStatsWorkContent(object, NSSelectorFromString(@"__updateAccessibilityLabelAndLeftBottomContent:"), model);
                    continue;
                }
                if ([object isKindOfClass:NSClassFromString(@"AWEDetailAwemeCollectionViewCell")]) {
                    id model = DyyinStatsVideoModel(object);
                    id statistics = model && DyyinStatsOriginalStatistics ? DyyinStatsOriginalStatistics(model, @selector(statistics)) : nil;
                    id count = DyyinRead(statistics, @"diggCount");
                    if ([count respondsToSelector:@selector(longLongValue)] && DyyinStatsOriginalCellDigg)
                        DyyinStatsCellDigg(object, NSSelectorFromString(@"updateDiggWithCount:"), [count longLongValue]);
                    continue;
                }
                for (NSUInteger i = 0; i < sizeof(DyyinStatsVideoUpdates) / sizeof(DyyinStatsVideoUpdates[0]); i++) {
                    DyyinStatsVideoHook *hook = &DyyinStatsVideoUpdates[i];
                    if (hook->original && [object isKindOfClass:objc_getClass(hook->className)]) {
                        DyyinStatsVideoUpdate(object, sel_registerName(hook->selector)); break;
                    }
                }
            } @catch (__unused NSException *exception) { }
        }
    });
}

typedef struct DyyinStatsPraiseFrame {
    const char *original;
    const char *display;
    struct DyyinStatsPraiseFrame *previous;
} DyyinStatsPraiseFrame;
static __thread DyyinStatsPraiseFrame *DyyinStatsPraiseScope;
static void (*DyyinStatsOriginalPraiseClick)(id, SEL, id);
static void (*DyyinStatsOriginalAlertMessage)(id, SEL, id);
static id (*DyyinStatsOriginalAlertDialog)(id, SEL, id, id, id, id);

static id DyyinStatsPraiseText(id text) {
    DyyinStatsPraiseFrame *frame = DyyinStatsPraiseScope;
    if (!frame || ![text isKindOfClass:NSString.class]) return text;
    const char *bytes = [text UTF8String];
    size_t offset = 0, length = 0;
    if (!DyyinDisplayStatsPraiseRange(bytes, frame->original, &offset, &length)) return text;
    NSString *prefix = [[NSString alloc] initWithBytes:bytes length:offset encoding:NSUTF8StringEncoding];
    NSString *suffix = [NSString stringWithUTF8String:bytes + offset + length];
    return prefix && suffix ? [NSString stringWithFormat:@"%@%s%@", prefix, frame->display, suffix] : text;
}

static void DyyinStatsPraiseClick(id self, SEL selector, id user) {
    NSString *owner = DyyinIdentifier(DyyinRead(user, @"userID"));
    NSNumber *number = DyyinStatsNumber(@"profile", @"praise", owner);
    __attribute__((objc_precise_lifetime)) NSString *original = DyyinStatsValueString(DyyinRead(user, @"favoritedCount"));
    __attribute__((objc_precise_lifetime)) NSString *display = number.stringValue;
    if (!NSThread.isMainThread || !number || !original.length) { DyyinStatsOriginalPraiseClick(self, selector, user); return; }
    DyyinStatsPraiseFrame frame = {original.UTF8String, display.UTF8String, DyyinStatsPraiseScope};
    DyyinStatsPraiseScope = &frame;
    @try { DyyinStatsOriginalPraiseClick(self, selector, user); }
    @finally { DyyinStatsPraiseScope = frame.previous; }
}

static void DyyinStatsAlertMessage(id self, SEL selector, id message) {
    DyyinStatsOriginalAlertMessage(self, selector, DyyinStatsPraiseText(message));
}

static id DyyinStatsAlertDialog(id self, SEL selector, id image, id heading, id body, id actions) {
    return DyyinStatsOriginalAlertDialog(self, selector, image, DyyinStatsPraiseText(heading), body, actions);
}

static id (*DyyinStatsOriginalRelationTitle)(id, SEL, unsigned long long);
static id DyyinStatsRelationTitle(id self, SEL selector, unsigned long long type) {
    id raw = DyyinStatsOriginalRelationTitle(self, selector, type);
    if (!NSThread.isMainThread || ![raw isKindOfClass:NSString.class]) return raw;
    NSString *prefix = nil, *field = nil;
    for (NSArray *item in @[@[@"关注 ", @"follow"], @[@"粉丝 ", @"fans"], @[@"互关 ", @"mutual"]]) {
        if ([raw hasPrefix:item[0]] && [raw length] > [item[0] length]) { prefix = item[0]; field = item[1]; break; }
    }
    if (!field) return raw;
    DyyinStatsTrack(self);
    NSMutableSet *types = objc_getAssociatedObject(self, &DyyinStatsRelationTypesKey);
    if (!types) { types = [NSMutableSet set]; objc_setAssociatedObject(self, &DyyinStatsRelationTypesKey, types, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    [types addObject:@(type)];
    id context = DyyinRead(DyyinRead(self, @"viewModel"), @"pageContext") ?: DyyinRead(self, @"pageContext");
    if (!DyyinStatsFlag(DyyinRead(context, @"isMine"))) return raw;
    NSNumber *number = DyyinStatsNumber(@"profile", field, DyyinIdentifier(DyyinRead(context, @"userID")));
    if (!number) return raw;
    SEL formatter = NSSelectorFromString([field isEqual:@"fans"] ? @"formatedLimitNumberString:" : @"__formatedNumberString:");
    if (!DyyinStatsMethod([self class], formatter, '@', "q")) return raw;
    id formatted = ((id (*)(id, SEL, long long))objc_msgSend)(self, formatter, number.longLongValue);
    return [formatted isKindOfClass:NSString.class] ? [prefix stringByAppendingString:formatted] : raw;
}

@interface DyyinStatsCommentLabelStateV103 : NSObject
@property(nonatomic, copy) NSString *owner;
@property(nonatomic, copy) NSString *videoID;
@property(nonatomic, copy) NSString *rawText;
@property(nonatomic, copy) NSAttributedString *rawAttributed;
@property(nonatomic, copy) NSString *appliedText;
@end
@implementation DyyinStatsCommentLabelStateV103
@end
static char DyyinStatsCommentLabelKey;
static char DyyinStatsCommentUpdatingKey;
static void (*DyyinStatsOriginalCommentHeaderLayout)(id, SEL);

static id DyyinStatsCommentHeaderModel(UIView *header) {
    Class containerClass = NSClassFromString(@"AWECommentContainerViewController");
    UIResponder *responder = header;
    for (NSUInteger depth = 0; responder && depth < 40; depth++, responder = responder.nextResponder) {
        if (![responder isKindOfClass:UIViewController.class]) continue;
        UIViewController *controller = (UIViewController *)responder;
        for (NSUInteger up = 0; controller && up < 12; up++, controller = controller.parentViewController)
            if (containerClass && [controller isKindOfClass:containerClass]) return DyyinStatsVideoModel(controller);
    }
    return nil;
}
static NSRange DyyinStatsCommentNumberRange(NSString *text) {
    static NSArray<NSRegularExpression *> *patterns;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        patterns = @[[NSRegularExpression regularExpressionWithPattern:@"^([0-9][0-9,.]*(?:万|亿|[kKwW])?)\\s*(?:条)?评论$" options:0 error:nil],
            [NSRegularExpression regularExpressionWithPattern:@"^(?:全部)?评论\\s*[（(]?\\s*([0-9][0-9,.]*(?:万|亿|[kKwW])?)\\s*[）)]?$" options:0 error:nil]];
    });
    for (NSRegularExpression *pattern in patterns) {
        NSTextCheckingResult *match = [pattern firstMatchInString:text ?: @"" options:0 range:NSMakeRange(0, text.length)];
        if (match.numberOfRanges > 1) return [match rangeAtIndex:1];
    }
    return NSMakeRange(NSNotFound, 0);
}
static void DyyinStatsRefreshCommentHeader(UIView *header) {
    if (!NSThread.isMainThread || [objc_getAssociatedObject(header, &DyyinStatsCommentUpdatingKey) boolValue]) return;
    objc_setAssociatedObject(header, &DyyinStatsCommentUpdatingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        id model = DyyinStatsCommentHeaderModel(header);
        NSString *owner = DyyinStatsVideoOwner(model), *videoID = DyyinIdentifier(DyyinRead(model, @"itemID"));
        NSNumber *number = DyyinStatsVideoNumber(model, @"commentCount");
        NSMutableArray<UIView *> *views = [NSMutableArray arrayWithArray:header.subviews];
        for (NSUInteger index = 0; index < views.count && index < 32; index++) {
            UIView *view = views[index];
            if (![view isKindOfClass:UILabel.class]) { if (views.count < 32) [views addObjectsFromArray:view.subviews]; continue; }
            UILabel *label = (UILabel *)view;
            DyyinStatsCommentLabelStateV103 *state = objc_getAssociatedObject(label, &DyyinStatsCommentLabelKey);
            BOOL isApplied = state && [label.text isEqualToString:state.appliedText];
            BOOL sameVideo = state && [state.owner isEqualToString:owner] && [state.videoID isEqualToString:videoID];
            if (!number || (isApplied && !sameVideo)) {
                NSString *currentOriginal = nil;
                NSRange currentRange = DyyinStatsCommentNumberRange(label.text);
                if (isApplied && !sameVideo && owner.length && videoID.length && DyyinStatsOriginalStatistics && currentRange.location != NSNotFound) {
                    id statistics = DyyinStatsOriginalStatistics(model, @selector(statistics));
                    NSString *candidate = DyyinStatsValueString(DyyinRead(statistics, @"commentCount"));
                    uint64_t count = 0;
                    if (DyyinDisplayStatsParse(candidate.UTF8String, &count) == DyyinDisplayStatsCustom) currentOriginal = @(count).stringValue;
                }
                DyyinDisplayStatsLabelRecovery recovery = DyyinDisplayStatsRecoverLabel(isApplied, sameVideo, currentOriginal != nil);
                if (recovery == DyyinDisplayStatsLabelAwaitNative) continue;
                if (recovery == DyyinDisplayStatsLabelRestoreSaved) {
                    if (state.rawAttributed) label.attributedText = state.rawAttributed; else label.text = state.rawText;
                } else if (recovery == DyyinDisplayStatsLabelRestoreCurrent) {
                    NSAttributedString *currentAttributed = label.attributedText;
                    if (currentAttributed && [currentAttributed.string isEqualToString:label.text]) {
                        NSMutableAttributedString *styled = [currentAttributed mutableCopy];
                        [styled replaceCharactersInRange:currentRange withString:currentOriginal]; label.attributedText = styled;
                    } else label.text = [label.text stringByReplacingCharactersInRange:currentRange withString:currentOriginal];
                }
                objc_setAssociatedObject(label, &DyyinStatsCommentLabelKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                state = nil; isApplied = NO; sameVideo = NO;
                if (!number) continue;
            }
            NSString *raw = isApplied && sameVideo ? state.rawText : label.text;
            NSAttributedString *attributed = isApplied && sameVideo ? state.rawAttributed : label.attributedText;
            NSRange range = DyyinStatsCommentNumberRange(raw);
            if (range.location == NSNotFound) continue;
            NSString *updated = [raw stringByReplacingCharactersInRange:range withString:number.stringValue];
            if (!state || !isApplied || !sameVideo) {
                state = [DyyinStatsCommentLabelStateV103 new]; state.owner = owner; state.videoID = videoID;
                state.rawText = raw; state.rawAttributed = attributed;
            }
            state.appliedText = updated;
            objc_setAssociatedObject(label, &DyyinStatsCommentLabelKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if ([label.text isEqualToString:updated]) continue;
            if (attributed && [attributed.string isEqualToString:raw]) {
                NSMutableAttributedString *styled = [attributed mutableCopy];
                [styled replaceCharactersInRange:range withString:number.stringValue]; label.attributedText = styled;
            } else label.text = updated;
        }
    } @finally { objc_setAssociatedObject(header, &DyyinStatsCommentUpdatingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static void DyyinStatsCommentHeaderLayout(id self, SEL selector) {
    DyyinStatsOriginalCommentHeaderLayout(self, selector);
    DyyinStatsTrack(self); DyyinStatsRefreshCommentHeader(self);
}

typedef struct DyyinStatsPullFrame {
    void *component;
    BOOL restored;
    struct DyyinStatsPullFrame *previous;
} DyyinStatsPullFrame;
static __thread DyyinStatsPullFrame *DyyinStatsPullScope;
static void (*DyyinStatsOriginalPullEnd)(id, SEL, id, CGPoint, CGPoint *);
static void (*DyyinStatsOriginalProfileRefresh)(id, SEL, unsigned long long, id);

static void DyyinStatsPullEnd(id self, SEL selector, id scrollView, CGPoint velocity, CGPoint *targetOffset) {
    BOOL userDrag = NSThread.isMainThread && [scrollView isKindOfClass:UIScrollView.class] &&
        (((UIScrollView *)scrollView).dragging || ((UIScrollView *)scrollView).panGestureRecognizer.state == UIGestureRecognizerStateEnded);
    if (!userDrag) { DyyinStatsOriginalPullEnd(self, selector, scrollView, velocity, targetOffset); return; }
    DyyinStatsPullFrame frame = {(__bridge void *)self, NO, DyyinStatsPullScope};
    DyyinStatsPullScope = &frame;
    @try { DyyinStatsOriginalPullEnd(self, selector, scrollView, velocity, targetOffset); }
    @finally { DyyinStatsPullScope = frame.previous; }
}
static void DyyinStatsProfileRefresh(id self, SEL selector, unsigned long long type, id completion) {
    DyyinStatsPullFrame *frame = DyyinStatsPullScope;
    if (NSThread.isMainThread && frame && !frame->restored && frame->component == (__bridge void *)self) {
        id context = DyyinRead(self, @"context");
        NSString *owner = DyyinIdentifier(DyyinRead(context, @"userID")), *account = DyyinCurrentAccountID();
        NSDictionary *config = DyyinStatsAccountConfig(account);
        BOOL ownHomepage = DyyinStatsFlag(DyyinRead(context, @"isCurrentUser")) && DyyinStatsFlag(DyyinRead(context, @"isFromHomePage"));
        if (DyyinDisplayStatsShouldResetOnPull(DyyinBool(DyyinStatsEnabledKey), YES, type, ownHomepage,
                DyyinDisplayStatsSameAccount(YES, owner.UTF8String, account.UTF8String), config.count) && DyyinStatsSaveConfig(account, @{})) {
            frame->restored = YES;
            DyyinSuccessToast(@"已恢复当前账号的全部数字");
        }
    }
    DyyinStatsOriginalProfileRefresh(self, selector, type, completion);
}

static void DyyinStatsInstallHook(const char *className, const char *name, char result, const char *arguments, IMP replacement, IMP *original) {
    if (*original) return;
    Class cls = objc_getClass(className);
    SEL selector = sel_registerName(name);
    BOOL installed = DyyinStatsMethod(cls, selector, result, arguments) && DyyinHook(cls, selector, replacement, original);
    DyyinRecordHook([NSString stringWithFormat:@"displayStats.%s.%s", className, name], installed);
}

void DyyinInstallDisplayStats(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallDisplayStats(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinStatsDisplays = [NSHashTable weakObjectsHashTable];
        DyyinStatsKnownVideos = [NSMutableDictionary dictionary];
        for (NSNotificationName name in @[DyyinPreferencesChangedNotification, UIApplicationDidBecomeActiveNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DyyinStatsRefreshDisplays(); }];
    });
    DyyinStatsInstallHook("AWEProfileHeaderSocialStatisticSectionControllerV2", "p_displayCountForItem:", '@', "@", (IMP)DyyinStatsProfileCount, (IMP *)&DyyinStatsOriginalProfileCount);
    DyyinStatsInstallHook("AWEProfileHeaderSocialStatisticSectionControllerV2", "p_applyDisplayText:itemId:cell:component:", 'v', "@q@@", (IMP)DyyinStatsProfileApply, (IMP *)&DyyinStatsOriginalProfileApply);
    DyyinStatsInstallHook("AWEProfileHeaderSocialStatisticSectionControllerV2", "configCell:index:model:", 'v', "@q@", (IMP)DyyinStatsProfileConfig, (IMP *)&DyyinStatsOriginalProfileConfig);
    DyyinStatsInstallHook("AWEProfileCommonComponent", "didTapPraiseButton:", 'v', "@", (IMP)DyyinStatsPraiseClick, (IMP *)&DyyinStatsOriginalPraiseClick);
    DyyinStatsInstallHook("AWEUIAlertView", "setMessage:", 'v', "@", (IMP)DyyinStatsAlertMessage, (IMP *)&DyyinStatsOriginalAlertMessage);
    DyyinStatsInstallHook("AWEFollowListContainerViewController", "__titleWithType:", '@', "Q", (IMP)DyyinStatsRelationTitle, (IMP *)&DyyinStatsOriginalRelationTitle);
    DyyinStatsInstallHook("AWEFeedBottomBarVideoAnalysisEntranceViewV2", "playCountDescWithPlayCount:forModel:", '@', "@@", (IMP)DyyinStatsPlayDescription, (IMP *)&DyyinStatsOriginalPlayDescription);
    DyyinStatsInstallHook("AWEProfilePullRefreshComponent", "scrollViewWillEndDraggingWithScrollView:withVelocity:targetContentOffset:", 'v', "@{N", (IMP)DyyinStatsPullEnd, (IMP *)&DyyinStatsOriginalPullEnd);
    DyyinStatsInstallHook("AWEProfilePullRefreshComponent", "refreshWithType:completion:", 'v', "Q@", (IMP)DyyinStatsProfileRefresh, (IMP *)&DyyinStatsOriginalProfileRefresh);
    DyyinStatsInstallHook(DyyinStatsCommentHeaderClass, "layoutSubviews", 'v', "", (IMP)DyyinStatsCommentHeaderLayout, (IMP *)&DyyinStatsOriginalCommentHeaderLayout);
    if (!DyyinStatsOriginalWorkFormat) {
        Class meta = object_getClass(objc_getClass("AWEProfileUtilities"));
        SEL selector = NSSelectorFromString(@"adaptedDUXShowStringWithFromNumber:");
        BOOL installed = DyyinStatsMethod(meta, selector, '@', "q") && DyyinHook(meta, selector, (IMP)DyyinStatsWorkFormat, (IMP *)&DyyinStatsOriginalWorkFormat);
        DyyinRecordHook(@"displayStats.AWEProfileUtilities.workPlayCount", installed);
    }
    if (!DyyinStatsOriginalAlertDialog) {
        Class meta = object_getClass(objc_getClass("DUXAlertDialog"));
        SEL selector = NSSelectorFromString(@"dialogWithImage:heading:body:actions:");
        BOOL installed = DyyinStatsMethod(meta, selector, '@', "@@@@") && DyyinHook(meta, selector, (IMP)DyyinStatsAlertDialog, (IMP *)&DyyinStatsOriginalAlertDialog);
        DyyinRecordHook(@"displayStats.DUXAlertDialog.praise", installed);
    }
    for (NSUInteger i = 0; i < sizeof(DyyinStatsLegacyProfiles) / sizeof(DyyinStatsLegacyProfiles[0]); i++) {
        DyyinStatsLegacyProfileHook *hook = &DyyinStatsLegacyProfiles[i];
        DyyinStatsInstallHook("AWEProfileSocialStatisticView", hook->selector, 'v', "@B", (IMP)DyyinStatsLegacyLabel, &hook->original);
    }
    DyyinStatsInstallHook("AWEAwemeModel", "statistics", '@', "", (IMP)DyyinStatsStatistics, (IMP *)&DyyinStatsOriginalStatistics);
    for (NSUInteger i = 0; i < sizeof(DyyinStatsVideoUpdates) / sizeof(DyyinStatsVideoUpdates[0]); i++) {
        DyyinStatsVideoHook *hook = &DyyinStatsVideoUpdates[i];
        DyyinStatsInstallHook(hook->className, hook->selector, 'v', "", (IMP)DyyinStatsVideoUpdate, &hook->original);
    }
    for (NSUInteger i = 0; i < sizeof(DyyinStatsVideoFormatters) / sizeof(DyyinStatsVideoFormatters[0]); i++) {
        DyyinStatsVideoHook *hook = &DyyinStatsVideoFormatters[i];
        DyyinStatsInstallHook(hook->className, hook->selector, '@', "@", (IMP)DyyinStatsVideoFormat, &hook->original);
    }
    DyyinStatsInstallHook("AWEUserWorkCellContext", "__updateAccessibilityLabelAndLeftBottomContent:", 'v', "@", (IMP)DyyinStatsWorkContent, (IMP *)&DyyinStatsOriginalWorkContent);
    DyyinStatsInstallHook("AWEMVCardDiggResource", "likeStringWithAwemeModel:", '@', "@", (IMP)DyyinStatsCardDiggString, (IMP *)&DyyinStatsOriginalCardDiggString);
    DyyinStatsInstallHook("AWEDetailAwemeCollectionViewCell", "updateDiggWithCount:", 'v', "q", (IMP)DyyinStatsCellDigg, (IMP *)&DyyinStatsOriginalCellDigg);
}

void DyyinResetDisplayStats(void) {
    DyyinSet(DyyinStatsEnabledKey, @NO);
    DyyinSet(DyyinStatsAccountsKey, nil);
    DyyinStatsRefreshDisplays();
}

static NSArray<NSString *> *DyyinStatsVideoFields(void) {
    return @[@"diggCount", @"commentCount", @"favoriteCount", @"shareCount", @"playCount"];
}
static NSString *DyyinStatsTitle(NSString *field) {
    return @{@"praise": @"获赞数", @"mutual": @"互关数", @"follow": @"关注数", @"fans": @"粉丝数",
        @"diggCount": @"点赞数", @"commentCount": @"评论数", @"favoriteCount": @"收藏数", @"shareCount": @"分享数", @"playCount": @"播放数"}[field] ?: @"显示数字";
}
static void DyyinStatsObserveVideo(id model) {
    if (!NSThread.isMainThread) return;
    NSString *account = DyyinCurrentAccountID(), *owner = DyyinStatsVideoOwner(model);
    NSString *videoID = DyyinIdentifier(DyyinRead(model, @"itemID"));
    if (!DyyinDisplayStatsSameAccount(YES, owner.UTF8String, account.UTF8String) || !videoID.length || [videoID isEqual:@"0"]) return;
    NSMutableDictionary *videos = DyyinStatsKnownVideos[account];
    if (!videos) { videos = [NSMutableDictionary dictionary]; DyyinStatsKnownVideos[account] = videos; }
    NSString *title = DyyinRead(model, @"descriptionString");
    if (![title isKindOfClass:NSString.class] || !title.length) title = @"未命名作品";
    if (title.length > 120) title = [title substringWithRange:[title rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 120)]];
    videos[videoID] = @{@"title": title, @"time": @(NSDate.date.timeIntervalSince1970)};
    if (videos.count > 500) {
        NSString *oldest = [[videos allKeys] sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            return [videos[a][@"time"] compare:videos[b][@"time"]];
        }].firstObject;
        if (oldest) [videos removeObjectForKey:oldest];
    }
}
static NSString *DyyinStatsVideoTitle(NSString *account, NSString *videoID) {
    NSString *title = DyyinStatsKnownVideos[account][videoID][@"title"];
    if (![title isKindOfClass:NSString.class] || !title.length) title = DyyinStatsVideoEntry(account, videoID)[@"title"];
    return [title isKindOfClass:NSString.class] && title.length ? title : @"本人作品";
}
static BOOL DyyinStatsSaveVideoEntry(NSString *account, NSString *videoID, NSDictionary *entry) {
    if (!videoID.length) return NO;
    NSMutableDictionary *config = [DyyinStatsAccountConfig(account) mutableCopy];
    id old = config[@"videos"];
    NSMutableDictionary *videos = [old isKindOfClass:NSDictionary.class] ? [old mutableCopy] : [NSMutableDictionary dictionary];
    if (entry.count) videos[videoID] = entry; else [videos removeObjectForKey:videoID];
    if (videos.count) config[@"videos"] = videos; else [config removeObjectForKey:@"videos"];
    return DyyinStatsSaveConfig(account, config);
}

@interface DyyinStatsVideoControllerV103 : DyyinRadarTableControllerV103
@property(nonatomic, copy) NSString *accountID;
@property(nonatomic, copy) NSString *videoID;
@property(nonatomic, copy) BOOL (^sourceGuard)(void);
@property(nonatomic) BOOL sessionInvalidated;
- (BOOL)accountIsCurrent;
@end

static BOOL DyyinStatsCheckEditor(UIViewController *presenter, NSString *account, BOOL (^guard)(void)) {
    if (DyyinDisplayStatsSameAccount(YES, account.UTF8String, DyyinCurrentAccountID().UTF8String) && (!guard || guard())) return YES;
    DyyinShowNotice(presenter, @"页面状态已变化", @"当前账号或作品已发生变化，请返回后重新打开要编辑的数字。");
    return NO;
}
static void DyyinStatsOpenVideoEditor(UIViewController *presenter, NSString *account, NSString *videoID, BOOL (^guard)(void)) {
    if (!DyyinStatsCheckEditor(presenter, account, guard)) return;
    DyyinStatsVideoControllerV103 *controller = [DyyinStatsVideoControllerV103 new];
    controller.accountID = account; controller.videoID = videoID; controller.sourceGuard = guard;
    DyyinPresentController(presenter, controller);
}
static void DyyinStatsEditField(UIViewController *presenter, NSString *account, NSString *section,
        NSString *videoID, NSString *field, NSString *title, BOOL (^guard)(void), dispatch_block_t changed) {
    if (!presenter || [presenter isKindOfClass:UIAlertController.class] || presenter.presentedViewController || !DyyinStatsCheckEditor(presenter, account, guard)) return;
    NSDictionary *config = DyyinStatsAccountConfig(account), *entry = DyyinStatsVideoEntry(account, videoID);
    id values = videoID.length ? entry[@"values"] : config[section];
    NSString *previous = [values isKindOfClass:NSDictionary.class] ? DyyinStatsValueString(values[field]) : nil;
    NSString *message = videoID.length ? @"输入 0–999999999 的整数。留空跟随通用设置；保存后启用此作品的自定义数字。" : @"输入 0–999999999 的整数；留空使用原值。";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = DyyinInterfaceStyle(); alert.view.tintColor = DyyinAccent();
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.keyboardType = UIKeyboardTypeNumberPad; textField.text = previous;
        textField.placeholder = videoID.length ? @"留空跟随通用设置" : @"留空使用原值";
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        if (!DyyinStatsCheckEditor(presenter, account, guard)) return;
        NSString *text = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
        uint64_t number = 0;
        DyyinDisplayStatsInput result = DyyinDisplayStatsParse(text.UTF8String, &number);
        if (result == DyyinDisplayStatsInvalid) { DyyinToast(@"请输入 0–999999999 的整数"); return; }
        BOOL saved = NO;
        if (videoID.length) {
            NSMutableDictionary *updated = [DyyinStatsVideoEntry(account, videoID) mutableCopy];
            id oldValues = updated[@"values"];
            NSMutableDictionary *newValues = [oldValues isKindOfClass:NSDictionary.class] ? [oldValues mutableCopy] : [NSMutableDictionary dictionary];
            if (result == DyyinDisplayStatsCustom) newValues[field] = @(number).stringValue; else [newValues removeObjectForKey:field];
            updated[@"values"] = newValues; updated[@"original"] = @NO; updated[@"title"] = DyyinStatsVideoTitle(account, videoID);
            saved = DyyinStatsSaveVideoEntry(account, videoID, updated);
        } else {
            NSMutableDictionary *updated = [DyyinStatsAccountConfig(account) mutableCopy];
            id oldValues = updated[section];
            NSMutableDictionary *newValues = [oldValues isKindOfClass:NSDictionary.class] ? [oldValues mutableCopy] : [NSMutableDictionary dictionary];
            if (result == DyyinDisplayStatsCustom) newValues[field] = @(number).stringValue; else [newValues removeObjectForKey:field];
            updated[section] = newValues; saved = DyyinStatsSaveConfig(account, updated);
        }
        if (!saved) return;
        if (changed) changed();
        DyyinSuccessToast(result == DyyinDisplayStatsCustom ? @"显示数字已更新" : videoID.length ? @"此项已跟随通用设置" : @"此项已恢复原值");
    }]];
    if (videoID.length && ![presenter isKindOfClass:DyyinStatsVideoControllerV103.class]) [alert addAction:[UIAlertAction actionWithTitle:@"编辑此作品全部数字" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        dispatch_async(dispatch_get_main_queue(), ^{
            dispatch_block_t open = ^{ DyyinStatsOpenVideoEditor(presenter, account, videoID, guard); };
            if (presenter.presentedViewController == weakAlert) [presenter dismissViewControllerAnimated:YES completion:open];
            else if (!presenter.presentedViewController) open();
        });
    }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

@interface DyyinStatsEditGestureTargetV103 : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) id source;
@property(nonatomic, weak) UIView *view;
@property(nonatomic, weak) UIView *numberView;
@property(nonatomic, weak) UIView *titleView;
@property(nonatomic, copy) NSString *field;
@property(nonatomic, strong) NSNumber *itemID;
@property(nonatomic) BOOL legacy;
- (NSString *)owner;
- (BOOL)isEligible;
- (void)longPress:(UILongPressGestureRecognizer *)gesture;
@end

static char DyyinStatsGestureKey;
static NSString *DyyinStatsGestureOwner(id source, UIView *view, NSString *field, NSNumber *itemID, BOOL legacy) {
    if (!source || !view) return nil;
    if (legacy) {
        NSString *containerKey = @{@"praise": @"praiseContainerView", @"follow": @"followContainerView", @"fans": @"fansContainerView", @"mutual": @"friendContainerView"}[field];
        if (DyyinRead(source, containerKey) != view) return nil;
        return DyyinStatsLegacyOwner(source);
    }
    id cell = DyyinRead(source, @"currentCell"), statisticView = DyyinRead(cell, @"socialStatisticView");
    id containers = DyyinRead(statisticView, @"itemContainers"), components = DyyinRead(source, @"components");
    if (![containers isKindOfClass:NSDictionary.class] || containers[itemID] != view || ![components isKindOfClass:NSDictionary.class]) return nil;
    id component = components[itemID], item = nil;
    SEL selector = NSSelectorFromString(@"p_itemForItemId:");
    if (DyyinStatsMethod([source class], selector, '@', "q")) item = ((id (*)(id, SEL, long long))objc_msgSend)(source, selector, itemID.longLongValue);
    if (![DyyinStatsProfileField(component, item) isEqual:field]) return nil;
    return DyyinStatsContextOwner(DyyinRead(component, @"context"));
}

@implementation DyyinStatsEditGestureTargetV103
- (NSString *)owner { return DyyinStatsGestureOwner(self.source, self.view, self.field, self.itemID, self.legacy); }
- (BOOL)isEligible {
    return self.view.window && !self.view.hidden && self.view.alpha > .01 && DyyinStatsEnabledForOwner(self.owner);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (![self isEligible]) return NO;
    UIView *container = self.view;
    CGRect region = self.numberView ? [self.numberView convertRect:self.numberView.bounds toView:container] : container.bounds;
    if (self.titleView && !self.titleView.hidden && self.titleView.alpha > .01)
        region = CGRectUnion(region, [self.titleView convertRect:self.titleView.bounds toView:container]);
    region = CGRectIntersection(CGRectInset(region, -4, -3), container.bounds);
    return !CGRectIsNull(region) && CGRectContainsPoint(region, [touch locationInView:container]);
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture { return [self isEligible]; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)longPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan || ![self isEligible]) return;
    NSString *account = self.owner, *field = self.field;
    NSNumber *itemID = self.itemID;
    BOOL legacy = self.legacy;
    __weak id weakSource = self.source;
    __weak UIView *weakView = self.view;
    BOOL (^guard)(void) = ^BOOL {
        id source = weakSource; UIView *view = weakView;
        NSString *owner = DyyinStatsGestureOwner(source, view, field, itemID, legacy);
        return DyyinDisplayStatsEditorMatches(owner.UTF8String, account.UTF8String, NULL, NULL) && DyyinStatsEnabledForOwner(owner);
    };
    UIViewController *presenter = DyyinTopController();
    DyyinStatsEditField(presenter, account, @"profile", nil, field, DyyinStatsTitle(field), guard, nil);
}
@end

static void DyyinStatsBindGesture(UIView *view, UIView *numberView, UIView *titleView, id source, NSString *field, NSNumber *itemID, BOOL legacy) {
    if (!NSThread.isMainThread || ![view isKindOfClass:UIView.class] || !view.userInteractionEnabled || !field.length) return;
    DyyinStatsEditGestureTargetV103 *target = objc_getAssociatedObject(view, &DyyinStatsGestureKey);
    if (!target) {
        target = [DyyinStatsEditGestureTargetV103 new];
        UILongPressGestureRecognizer *gesture = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(longPress:)];
        gesture.minimumPressDuration = .55; gesture.allowableMovement = 9; gesture.numberOfTouchesRequired = 1;
        gesture.cancelsTouchesInView = YES; gesture.delaysTouchesBegan = NO; gesture.delaysTouchesEnded = NO; gesture.delegate = target;
        [view addGestureRecognizer:gesture];
        objc_setAssociatedObject(view, &DyyinStatsGestureKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    target.source = source; target.view = view; target.numberView = numberView; target.titleView = titleView; target.field = field;
    target.itemID = itemID; target.legacy = legacy;
}
static void DyyinStatsBindProfile(id section, id cell) {
    if (!NSThread.isMainThread || !cell) return;
    id view = DyyinRead(cell, @"socialStatisticView"), containers = DyyinRead(view, @"itemContainers");
    id labels = DyyinRead(view, @"countLabels"), titles = DyyinRead(view, @"titleLabels"), components = DyyinRead(section, @"components");
    if (![containers isKindOfClass:NSDictionary.class] || ![labels isKindOfClass:NSDictionary.class] || ![components isKindOfClass:NSDictionary.class]) return;
    SEL selector = NSSelectorFromString(@"p_itemForItemId:");
    if (!DyyinStatsMethod([section class], selector, '@', "q")) return;
    for (id identifier in containers) {
        if (![identifier isKindOfClass:NSNumber.class]) continue;
        id item = ((id (*)(id, SEL, long long))objc_msgSend)(section, selector, [identifier longLongValue]);
        NSString *field = DyyinStatsProfileField(components[identifier], item);
        id label = labels[identifier];
        id title = [titles isKindOfClass:NSDictionary.class] ? titles[identifier] : nil;
        if ([label isKindOfClass:UIView.class]) DyyinStatsBindGesture(containers[identifier], label, [title isKindOfClass:UIView.class] ? title : nil, section, field, identifier, NO);
    }
}
static void DyyinStatsBindLegacyProfile(id view) {
    for (NSArray *item in @[@[@"praise", @"praiseContainerView", @"praiseLabel", @"praisePrefixBtn"], @[@"follow", @"followContainerView", @"followLabel", @"followPrefixBtn"],
            @[@"fans", @"fansContainerView", @"fansLabel", @"fansPrefixBtn"], @[@"mutual", @"friendContainerView", @"friendLabel", @"friendPrefixBtn"]]) {
        if ([item[0] isEqual:@"mutual"] && ![DyyinRead(DyyinRead(view, @"config"), @"friendPrefixTitle") isEqual:@"互关"]) continue;
        id label = DyyinRead(view, item[2]), title = DyyinRead(view, item[3]);
        if ([label isKindOfClass:UIView.class]) DyyinStatsBindGesture(DyyinRead(view, item[1]), label, [title isKindOfClass:UIView.class] ? title : nil, view, item[0], nil, YES);
    }
}

@implementation DyyinStatsVideoControllerV103
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"此作品的显示数字"; }
- (BOOL)accountIsCurrent {
    if (!DyyinDisplayStatsEditorSessionValid(self.sessionInvalidated, DyyinCurrentAccountID().UTF8String, self.accountID.UTF8String)) self.sessionInvalidated = YES;
    return !self.sessionInvalidated;
}
- (void)refresh {
    if (![self accountIsCurrent] && [self.presentedViewController isKindOfClass:UIAlertController.class]) {
        for (UITextField *field in ((UIAlertController *)self.presentedViewController).textFields) field.text = nil;
        [self dismissViewControllerAnimated:NO completion:nil];
    }
    [super refresh];
}
- (void)updateTheme { [super updateTheme]; if (self.isViewLoaded && ![self accountIsCurrent]) [self refresh]; }
- (BOOL)validate {
    if (![self accountIsCurrent]) {
        [self refresh];
        DyyinShowNotice(self, @"账号信息已变化", @"此编辑页已失效，请返回后重新打开当前账号的作品。");
        return NO;
    }
    return DyyinStatsCheckEditor(self, self.accountID, self.sourceGuard);
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return [self accountIsCurrent] ? 3 : 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return ![self accountIsCurrent] || section == 0 ? 1 : section == 1 ? 5 : 2; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return [self accountIsCurrent] && section == 1 ? DyyinStatsVideoTitle(self.accountID, self.videoID) : nil; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (![self accountIsCurrent]) return nil;
    if (section == 0) return @"开启后，此作品直接显示真实数字，忽略单独设置及通用值。其他作品不受影响。";
    if (section == 1) return @"单独设置优先于通用值。留空跟随通用设置；修改任一项会启用此作品的自定义数字。数字仅在原生已有的位置显示。";
    return @"“跟随通用设置”会删除此作品的单独配置；“恢复原始数字”还会让此作品忽略通用值。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    if (![self accountIsCurrent]) {
        UITableViewCell *cell = DyyinRadarCell(@"账号信息已变化", @"请返回后重新打开当前账号的作品。", @"person.crop.circle", NO);
        cell.selectionStyle = UITableViewCellSelectionStyleNone; return cell;
    }
    NSDictionary *entry = DyyinStatsVideoEntry(self.accountID, self.videoID);
    if (path.section == 0) {
        UITableViewCell *cell = DyyinRadarCell(@"此作品使用原始数字", nil, @"arrow.counterclockwise", NO);
        UISwitch *toggle = [UISwitch new]; toggle.onTintColor = DyyinAccent(); toggle.on = DyyinStatsFlag(entry[@"original"]);
        [toggle addTarget:self action:@selector(originalChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle; cell.selectionStyle = UITableViewCellSelectionStyleNone; return cell;
    }
    if (path.section == 2) return DyyinRadarCell(path.row == 0 ? @"跟随通用设置" : @"清除并恢复原始数字", nil, path.row == 0 ? @"arrow.uturn.backward" : @"arrow.counterclockwise", NO);
    NSString *field = DyyinStatsVideoFields()[path.row];
    id values = entry[@"values"];
    NSString *value = [values isKindOfClass:NSDictionary.class] ? DyyinStatsValueString(values[field]) : nil;
    NSString *subtitle = value.length ? value : @"跟随通用设置";
    if (DyyinStatsFlag(entry[@"original"])) subtitle = [subtitle stringByAppendingString:@" · 当前显示原值"];
    return DyyinRadarCell(DyyinStatsTitle(field), subtitle, nil, YES);
}
- (void)originalChanged:(UISwitch *)toggle {
    if (![self validate]) { [self refresh]; return; }
    NSMutableDictionary *entry = [DyyinStatsVideoEntry(self.accountID, self.videoID) mutableCopy];
    entry[@"original"] = @(toggle.on); entry[@"title"] = DyyinStatsVideoTitle(self.accountID, self.videoID);
    DyyinStatsSaveVideoEntry(self.accountID, self.videoID, entry); [self refresh];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0 || ![self validate]) return;
    if (path.section == 1) {
        NSString *field = DyyinStatsVideoFields()[path.row];
        __weak typeof(self) weakSelf = self;
        BOOL (^guard)(void) = ^BOOL {
            DyyinStatsVideoControllerV103 *editor = weakSelf;
            return [editor accountIsCurrent] && (!editor.sourceGuard || editor.sourceGuard());
        };
        DyyinStatsEditField(self, self.accountID, @"video", self.videoID, field, DyyinStatsTitle(field), guard, ^{ [weakSelf refresh]; });
        return;
    }
    BOOL original = path.row == 1;
    DyyinConfirm(self, original ? @"此作品恢复原始数字？" : @"此作品跟随通用设置？",
        original ? @"将清除此作品的单独数字，并忽略通用值，恢复真实显示。" : @"将删除此作品的单独配置，改用通用值；未设置通用值的项目显示原值。",
        original ? @"恢复原始数字" : @"跟随通用设置", YES, ^{
            if (![self validate]) return;
            NSDictionary *entry = original ? @{@"original": @YES, @"title": DyyinStatsVideoTitle(self.accountID, self.videoID)} : @{};
            DyyinStatsSaveVideoEntry(self.accountID, self.videoID, entry); [self refresh];
            DyyinSuccessToast(original ? @"此作品已恢复原始数字" : @"此作品已跟随通用设置");
        });
}
@end

@interface DyyinStatsVideoListControllerV103 : DyyinRadarTableControllerV103
@property(nonatomic, copy) NSString *accountID;
@property(nonatomic, copy) NSArray<NSString *> *videoIDs;
@end
@implementation DyyinStatsVideoListControllerV103
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"按作品单独设置"; }
- (BOOL)accountIsCurrent { return DyyinDisplayStatsSameAccount(YES, self.accountID.UTF8String, DyyinCurrentAccountID().UTF8String); }
- (void)updateTheme { [super updateTheme]; if (self.isViewLoaded && ![self accountIsCurrent]) [self refresh]; }
- (void)refresh {
    self.videoIDs = @[];
    self.accountID = DyyinCurrentAccountID();
    if (!self.accountID.length) { [super refresh]; return; }
    id saved = DyyinStatsAccountConfig(self.accountID)[@"videos"];
    NSMutableSet *ids = [NSMutableSet setWithArray:[saved isKindOfClass:NSDictionary.class] ? [saved allKeys] : @[]];
    [ids addObjectsFromArray:[DyyinStatsKnownVideos[self.accountID] allKeys] ?: @[]];
    NSMutableArray *valid = [NSMutableArray array];
    for (id key in ids) if ([key isKindOfClass:NSString.class] && [key length]) [valid addObject:key];
    self.videoIDs = [valid sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSNumber *first = DyyinStatsKnownVideos[self.accountID][a][@"time"] ?: @0;
        NSNumber *second = DyyinStatsKnownVideos[self.accountID][b][@"time"] ?: @0;
        NSComparisonResult time = [second compare:first]; return time == NSOrderedSame ? [a compare:b] : time;
    }];
    [super refresh];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return [self accountIsCurrent] ? MAX((NSUInteger)1, self.videoIDs.count) : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"这里列出本次打开过的本人作品和已保存配置的作品。点选作品即可设置其显示数字。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    if (![self accountIsCurrent]) {
        UITableViewCell *cell = DyyinRadarCell(@"账号信息已变化", @"请返回后重新进入，查看当前账号的作品。", @"person.crop.circle", NO);
        cell.selectionStyle = UITableViewCellSelectionStyleNone; return cell;
    }
    if (path.row >= (NSInteger)self.videoIDs.count) {
        UITableViewCell *cell = DyyinRadarCell(@"暂无可设置的作品", @"先打开自己的作品，再返回此处进行设置。", @"play.rectangle", NO);
        cell.selectionStyle = UITableViewCellSelectionStyleNone; return cell;
    }
    NSString *videoID = self.videoIDs[path.row];
    NSDictionary *entry = DyyinStatsVideoEntry(self.accountID, videoID);
    id values = entry[@"values"];
    NSString *state = DyyinStatsFlag(entry[@"original"]) ? @"使用原始数字" : [values isKindOfClass:NSDictionary.class] && [values count] ? @"已单独设置" : @"跟随通用设置";
    return DyyinRadarCell(DyyinStatsVideoTitle(self.accountID, videoID), [NSString stringWithFormat:@"%@ · %@", state, videoID], @"play.rectangle", YES);
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (![self accountIsCurrent]) { [self refresh]; return; }
    if (path.row >= (NSInteger)self.videoIDs.count) return;
    DyyinStatsOpenVideoEditor(self, self.accountID, self.videoIDs[path.row], nil);
}
@end
static UIViewController *DyyinStatsVideosController(void) {
    DyyinStatsVideoListControllerV103 *controller = [DyyinStatsVideoListControllerV103 new];
    controller.accountID = DyyinCurrentAccountID(); return controller;
}

@interface DyyinDisplayStatsSettingsControllerV103 : DyyinRadarTableControllerV103
@property(nonatomic, copy) NSString *accountID;
@end

@implementation DyyinDisplayStatsSettingsControllerV103
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"数字自定义";
    self.accountID = DyyinCurrentAccountID();
}
- (void)refresh {
    self.accountID = DyyinCurrentAccountID();
    [super refresh];
}
- (BOOL)validateAccount:(NSString *)account {
    if (account.length && [account isEqualToString:DyyinCurrentAccountID()]) return YES;
    DyyinShowNotice(self, @"账号信息已变化", @"请返回后重新进入，再设置当前账号的显示数字。");
    return NO;
}
- (void)saveConfig:(NSDictionary *)config account:(NSString *)account {
    if (![self validateAccount:account]) return;
    DyyinStatsSaveConfig(account, config);
    [self refresh];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 1 ? 4 : section == 2 ? 6 : 1;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 1 ? @"个人主页" : section == 2 ? @"本人作品" : nil;
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"开启后，已填写的主页和本人作品数字直接生效。仅改变本机显示，不修改真实数据；不同账号分别保存。";
    if (section == 1) return @"也可长按本人主页的数字或其下方文字编辑。留空沿用原值，支持 0–999999999 的整数，样式沿用抖音界面。";
    if (section == 2) return @"通用值用于本人作品；单作品设置优先。点进“按作品单独设置”可分别修改，留空跟随通用值。";
    return @"关闭总开关会恢复原值并保留设置。启用时，下拉刷新“我”页或点“恢复当前账号原状”，会清除当前账号的全部主页、作品通用及单作品数字设置，恢复真实显示；总开关保持原状态。";
}
- (NSArray<NSString *> *)fieldsForSection:(NSInteger)section {
    return section == 1 ? @[@"praise", @"mutual", @"follow", @"fans"] : @[@"diggCount", @"commentCount", @"favoriteCount", @"shareCount", @"playCount"];
}
- (NSArray<NSString *> *)titlesForSection:(NSInteger)section {
    return section == 1 ? @[@"获赞数", @"互关数", @"关注数", @"粉丝数"] : @[@"点赞数", @"评论数", @"收藏数", @"分享数", @"播放数"];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    NSDictionary *config = DyyinStatsAccountConfig(self.accountID);
    if (path.section == 3) return DyyinRadarCell(@"恢复当前账号原状", @"清除当前账号的数字设置并恢复真实显示", @"arrow.counterclockwise", NO);
    if (path.section == 0) {
        UITableViewCell *cell = DyyinRadarCell(@"启用数字自定义", nil, @"number.circle", NO);
        UISwitch *toggle = [UISwitch new]; toggle.onTintColor = DyyinAccent();
        toggle.on = DyyinBool(DyyinStatsEnabledKey);
        toggle.enabled = self.accountID.length > 0;
        [toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle; cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    if (path.section == 2 && path.row == 0) return DyyinRadarCell(@"按作品单独设置", @"为不同作品设置数字，或让某一作品恢复原始显示", @"rectangle.stack", YES);
    NSString *section = path.section == 1 ? @"profile" : @"video";
    NSInteger index = path.row - (path.section == 1 ? 0 : 1);
    NSString *field = [self fieldsForSection:path.section][index];
    id values = config[section];
    id value = [values isKindOfClass:NSDictionary.class] ? values[field] : nil;
    NSString *subtitle = [value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : @"跟随原值";
    NSString *title = [self titlesForSection:path.section][index];
    if (path.section == 2) title = [@"通用" stringByAppendingString:title];
    return DyyinRadarCell(title, subtitle, nil, YES);
}
- (void)toggleChanged:(UISwitch *)toggle {
    if (![self validateAccount:self.accountID]) { [self refresh]; return; }
    DyyinSet(DyyinStatsEnabledKey, @(toggle.on));
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) return;
    NSString *account = self.accountID;
    if (![self validateAccount:account]) return;
    if (path.section == 3) {
        DyyinConfirm(self, @"恢复当前账号原状？", @"将清除当前账号的主页及全部作品数字设置，恢复真实显示。总开关保持原状态，其他账号不受影响。", @"恢复原状", YES, ^{
            if (![self validateAccount:account]) return;
            [self saveConfig:@{} account:account];
            DyyinSuccessToast(@"已恢复当前账号的原始显示");
        });
        return;
    }
    if (path.section == 2 && path.row == 0) { DyyinPresentController(self, DyyinStatsVideosController()); return; }
    NSString *section = path.section == 1 ? @"profile" : @"video";
    NSInteger index = path.row - (path.section == 1 ? 0 : 1);
    NSString *field = [self fieldsForSection:path.section][index];
    NSString *title = [self titlesForSection:path.section][index];
    DyyinStatsEditField(self, account, section, nil, field, title, nil, ^{ [self refresh]; });
}
@end

UIViewController *DyyinDisplayStatsController(void) { return [DyyinDisplayStatsSettingsControllerV103 new]; }
