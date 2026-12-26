// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinListClear.h"
#import "DyyinListClearPolicy.h"
#import "DyyinCore.h"
#import "DyyinListNative.h"
#import "DyyinListFolders.h"
#import "DyyinFollowClear.h"
#import <QuartzCore/QuartzCore.h>

NSNotificationName const DyyinListClearChangedNotification = @"DyyinListClearChanged";

static NSString *const DyyinListClearEnabledKey = @"listClear.enabled";
static NSString *const DyyinListClearScopeKey = @"dyyin.ListClear.Receipt";
static const char DyyinListClearGestureKey;
static BOOL DyyinListClearGetReady, DyyinListClearPostReady, DyyinListClearCellReady, DyyinListClearLegacyReady, DyyinListClearReloadReady;
typedef NS_ENUM(NSUInteger, DyyinListKind) { DyyinListRecommendations, DyyinListCollections, DyyinListLikes };

@interface NSObject (DyyinListClearNativeInitializationV103)
- (instancetype)initWithUserID:(NSString *)userID;
- (instancetype)initWithSecUserID:(NSString *)secUserID;
- (instancetype)initWithCollectsId:(NSNumber *)identifier withCollectsName:(NSString *)name;
@end

static NSString *DyyinListClearName(DyyinListKind kind) { return @[@"推荐", @"收藏", @"喜欢"][kind]; }
static NSString *DyyinListClearResponseClass(DyyinListKind kind) {
    return @[@"AWEFamiliarRecommendBatchDeleteResponseModel", @"AWEFavoriteCancelMultiFavoriteResponseModel", @"AWEUserLikesCancelMultiLikeResponseModel"][kind];
}
static BOOL DyyinListClearMethod(id object, SEL selector, char result, NSUInteger arguments) {
    if (!object || !selector) return NO;
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != arguments) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    return signature && signature.methodReturnType[0] == result;
}
static BOOL DyyinListClearObjectArguments(id object, SEL selector, NSUInteger arguments) {
    if (!DyyinListClearMethod(object, selector, 'v', arguments)) return NO;
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (!signature) return NO;
    for (NSUInteger index = 2; index < arguments; index++) if ([signature getArgumentTypeAtIndex:index][0] != '@') return NO;
    return YES;
}
static void DyyinListClearCallVoid(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!DyyinListClearMethod(object, selector, 'v', 2)) return;
    @try { ((void (*)(id, SEL))objc_msgSend)(object, selector); } @catch (__unused NSException *exception) {}
}
static void DyyinListClearCancel(id object) {
    SEL selector = NSSelectorFromString(@"cancel");
    if (DyyinListClearMethod(object, selector, 'v', 2)) DyyinListClearCallVoid(object, @"cancel");
}
static NSString *DyyinListClearID(id value) {
    NSString *identifier = DyyinIdentifier(value);
    if (!identifier.length || [identifier isEqualToString:@"0"]) return nil;
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet];
    return [identifier rangeOfCharacterFromSet:invalid].location == NSNotFound ? identifier : nil;
}
static NSSet<NSString *> *DyyinListClearIDs(id value, BOOL allowDelimited) {
    if (allowDelimited && [value isKindOfClass:NSString.class]) {
        NSData *data = [value dataUsingEncoding:NSUTF8StringEncoding];
        id decoded = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        value = [decoded isKindOfClass:NSArray.class] ? decoded : [value componentsSeparatedByString:@","];
    }
    if (![value isKindOfClass:NSArray.class]) return nil;
    NSMutableSet *result = [NSMutableSet set];
    for (id element in value) {
        if (allowDelimited && [element isKindOfClass:NSString.class] && ![element length]) continue;
        NSString *identifier = DyyinListClearID(element);
        if (!identifier || [result containsObject:identifier]) return nil;
        [result addObject:identifier];
    }
    return result;
}

@interface DyyinListClearReceiptV103 : NSObject
@property(nonatomic) DyyinListKind kind;
@property(nonatomic, copy) NSSet<NSString *> *expectedIDs;
@property(nonatomic, copy) NSSet<NSString *> *failedIDs;
@property(nonatomic, copy) BOOL (^current)(void);
@property(nonatomic, strong) id task;
@property(nonatomic) BOOL intercepted, submitted, received, verified;
@property(nonatomic, copy) NSString *failureReason;
@end
@implementation DyyinListClearReceiptV103
@end

typedef id (*DyyinListClearNetworkIMP)(id, SEL, id, id, Class, id);
static DyyinListClearNetworkIMP DyyinListClearOriginalGet, DyyinListClearOriginalPost;
static id DyyinListClearNetwork(DyyinListClearNetworkIMP original, id object, SEL command,
                               id URL, id parameters, Class modelClass, id completion) {
    DyyinListClearReceiptV103 *receipt = NSThread.currentThread.threadDictionary[DyyinListClearScopeKey];
    if (![receipt isKindOfClass:DyyinListClearReceiptV103.class]) return original(object, command, URL, parameters, modelClass, completion);
    if (receipt.intercepted) return nil;
    receipt.intercepted = YES;
    if (!completion) { receipt.failureReason = @"取消回调不可用，尚未提交"; return nil; }
    NSString *urlText = [URL isKindOfClass:NSString.class] ? URL : ([URL isKindOfClass:NSURL.class] ? [URL absoluteString] : nil);
    NSString *path = urlText ? [NSURLComponents componentsWithString:urlText].percentEncodedPath : nil;
    BOOL methodMatches = command == NSSelectorFromString(receipt.kind == DyyinListRecommendations ?
        @"postWithURLString:params:modelClass:completion:" : @"getWithURLString:params:modelClass:completion:");
    BOOL routeMatches = DyyinListClearMatchesPath(path.UTF8String, (unsigned int)receipt.kind);
    BOOL modelMatches = modelClass && modelClass == NSClassFromString(DyyinListClearResponseClass(receipt.kind));
    NSString *idsKey = receipt.kind == DyyinListRecommendations ? @"item_id_list" : @"aweme_ids";
    NSSet *requestIDs = [parameters isKindOfClass:NSDictionary.class] ? DyyinListClearIDs(parameters[idsKey], YES) : nil;
    BOOL requestMatches = methodMatches && routeMatches && modelMatches && [requestIDs isEqualToSet:receipt.expectedIDs];
    void (^hostCompletion)(id, NSError *) = [completion copy];
    void (^wrapped)(id, NSError *) = ^(id response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (receipt.received || !receipt.current || !receipt.current()) return;
            receipt.received = YES; receipt.task = nil;
            NSString *failedKey = receipt.kind == DyyinListRecommendations ? @"failItemIds" : @"fatalIds";
            id status = DyyinRead(response, @"statusCode");
            id failed = DyyinRead(response, failedKey);
            BOOL schema = modelMatches && response && [response isKindOfClass:modelClass] &&
                [response respondsToSelector:NSSelectorFromString(failedKey)];
            NSSet *failedIDs = failed ? DyyinListClearIDs(failed, NO) : [NSSet set];
            receipt.verified = DyyinListClearVerifiedReceipt(receipt.submitted, requestMatches, schema,
                [status isKindOfClass:NSNumber.class], [status respondsToSelector:@selector(longLongValue)] ? [status longLongValue] : -1,
                error != nil, failedIDs != nil, [failedIDs isSubsetOfSet:receipt.expectedIDs]);
            receipt.failedIDs = failedIDs ?: [NSSet set];
            @try { hostCompletion(response, error); } @catch (__unused NSException *exception) {}
        });
    };
    if (!requestMatches || !receipt.current || !receipt.current()) {
        receipt.failureReason = @"请求核对未通过，尚未提交本批";
        wrapped(nil, [NSError errorWithDomain:@"dyyin.ListClear" code:1 userInfo:nil]); return nil;
    }
    receipt.submitted = YES;
    id task = original(object, command, URL, parameters, modelClass, wrapped);
    receipt.task = task; return task;
}
static id DyyinListClearGet(id object, SEL command, id URL, id parameters, Class modelClass, id completion) {
    return DyyinListClearNetwork(DyyinListClearOriginalGet, object, command, URL, parameters, modelClass, completion);
}
static id DyyinListClearPost(id object, SEL command, id URL, id parameters, Class modelClass, id completion) {
    return DyyinListClearNetwork(DyyinListClearOriginalPost, object, command, URL, parameters, modelClass, completion);
}

static BOOL DyyinListClearVerificationVisible(void) {
    Class cls = NSClassFromString(@"BDTuringVerifyView"); if (!cls) return NO;
    NSMutableArray *pending = [NSMutableArray new];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState == UISceneActivationStateBackground) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) if (!window.hidden && window.alpha > .01) [pending addObject:window];
    }
    NSUInteger budget = 1500;
    while (pending.count && budget--) {
        UIView *view = pending.lastObject; [pending removeLastObject];
        if (view.hidden || view.alpha < .01) continue;
        if ([view isKindOfClass:cls] && view.window && !CGRectIsEmpty(view.bounds) && [DyyinRead(view,@"isShow") boolValue]) return YES;
        [pending addObjectsFromArray:view.subviews];
    }
    return NO;
}

@interface DyyinListClearJobV103 : NSObject <UIGestureRecognizerDelegate> {
    DyyinListClearState _state;
}
@property(nonatomic, readonly) BOOL active;
@property(nonatomic) DyyinListKind kind;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, strong) id user;
@property(nonatomic, strong) id dataController;
@property(nonatomic, strong) NSMutableArray *snapshot;
@property(nonatomic, strong) NSMutableSet<NSString *> *seenIDs;
@property(nonatomic, strong) NSMutableSet<NSString *> *seenCursors;
@property(nonatomic, strong) DyyinListClearReceiptV103 *receipt;
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, weak) UIViewController *mergedContainer;
@property(nonatomic, copy) NSString *toastToken;
@property(nonatomic, strong) NSTimer *monitor;
@property(nonatomic) BOOL hasUnavailableItems;
@property(nonatomic) NSUInteger readLimit;
@property(nonatomic) BOOL reverseOrder, nextFirst, slowed, verificationVisible;
@property(nonatomic) NSTimeInterval nextStepAt, requestStartedAt, timeoutAt;
@property(nonatomic, copy) NSString *pauseReason;
@property(nonatomic, copy) NSDictionary *readCheckpoint;
@property(nonatomic, strong) id folder, folderReader;
@property(nonatomic, strong) DyyinListNativeRequestV103 *folderRequest;
@property(nonatomic) BOOL fromSettings, collectionSelection, classificationReady;
@property(nonatomic) DyyinListCollectionScope collectionScope;
@property(nonatomic, strong) NSMutableSet<NSString *> *classifiedIDs;
@property(nonatomic, copy) NSArray *folders, *selectedFolderIDs, *readModelsCheckpoint;
@property(nonatomic) NSUInteger folderIndex;
@property(nonatomic) NSUInteger readRetryCount;
@property(nonatomic, copy) NSString *taskID, *progressMessage;
- (BOOL)prepareFolderReader;
- (void)completeReadScope;
- (void)readClassificationItems:(NSArray *)items disabled:(id)disabled more:(NSNumber *)more cursor:(NSString *)cursor;
- (void)chooseKind:(DyyinListKind)kind user:(id)user owner:(UIViewController *)owner merged:(UIViewController *)merged settings:(BOOL)settings folder:(id)folder;
- (void)beginRemoval;
- (void)tick;
- (void)showTaskFrom:(UIViewController *)source;
- (void)confirmKind:(DyyinListKind)kind user:(id)user owner:(UIViewController *)owner merged:(UIViewController *)merged limit:(NSUInteger)limit;
- (void)resumeReading;
+ (instancetype)shared;
- (void)longPress:(UILongPressGestureRecognizer *)gesture;
- (void)startKind:(DyyinListKind)kind user:(id)user owner:(UIViewController *)owner mergedContainer:(UIViewController *)mergedContainer;
- (void)stop:(NSString *)reason;
- (void)updateProgress;
- (void)updateProgressBeginning:(BOOL)beginning;
- (void)settingsChanged;
@end

static BOOL DyyinListClearHostClass(id object, NSString *name) {
    Class cls = NSClassFromString(name); return object && cls && [object isKindOfClass:cls];
}
static BOOL DyyinListClearOwnProfile(UIViewController *owner, NSString *account, id *userOut) {
    if (!owner || !account.length) return NO;
    BOOL home = DyyinListClearHostClass(owner, @"AWEUserHomeViewControllerV2");
    BOOL detail = DyyinListClearHostClass(owner, @"AWEUserDetailViewControllerV2");
    if (!home && !detail) return NO;
    id user = DyyinRead(owner, @"userForTabVC") ?: DyyinRead(owner, @"userModel") ?: DyyinRead(owner, @"user");
    BOOL sameAccount = [DyyinIdentifier(DyyinRead(user, @"userID")) isEqualToString:account];
    if (!DyyinListClearEligibleProfile(home, detail, [DyyinRead(owner, @"isCurrentUserProfilePage") boolValue],
                                      [DyyinRead(owner, @"isCurrentUser") boolValue], sameAccount)) return NO;
    if (userOut) *userOut = user;
    return YES;
}
static BOOL DyyinListClearProfileVisible(UIViewController *owner) {
    if (!owner.isViewLoaded || !owner.view.window || owner.view.window != DyyinActiveWindow()) return NO;
    id appeared = DyyinRead(owner, @"isViewDidAppear");
    if ([appeared isKindOfClass:NSNumber.class] && ![appeared boolValue]) return NO;
    UIView *view = owner.view;
    for (NSUInteger depth = 0; view && depth < 48; depth++, view = view.superview)
        if (view.hidden || view.alpha < .01) return NO;
    UIViewController *parent = owner;
    for (NSUInteger depth = 0; parent && depth < 24; depth++, parent = parent.parentViewController) {
        if (parent.isBeingDismissed || parent.isMovingFromParentViewController) return NO;
        UIViewController *presented = parent.presentedViewController;
        if (presented && !presented.isBeingDismissed) return NO;
        if ([parent isKindOfClass:UINavigationController.class]) {
            UIViewController *visible = ((UINavigationController *)parent).visibleViewController;
            if (visible && visible != owner && ![owner.view isDescendantOfView:visible.view]) return NO;
        }
    }
    return YES;
}
static DyyinListClearMergedTab DyyinListClearMergedTabInfo(id model) {
    DyyinListClearMergedTab tab = {.childTabType = -1, .providerTabType = -1, .providerKind = -1};
    if (!DyyinListClearHostClass(model, @"AWEProfileMergedTabItemModel")) return tab;
    id title = DyyinRead(model, @"title"), childType = DyyinRead(model, @"childTabType");
    id provider = DyyinRead(model, @"provider"), providerType = DyyinRead(provider, @"tabType");
    if ([title isKindOfClass:NSString.class]) tab.title = [title UTF8String];
    if (![childType isKindOfClass:NSNumber.class] || ![providerType isKindOfClass:NSNumber.class]) return tab;
    tab.childTabType = [childType longLongValue]; tab.providerTabType = [providerType longLongValue];
    if (DyyinListClearHostClass(provider, @"AWELikeMergedTabProvider")) tab.providerKind = DyyinListLikes;
    else if (DyyinListClearHostClass(provider, @"AWEFamiliarRecommendMergedTabProvider")) tab.providerKind = DyyinListRecommendations;
    return tab;
}
static NSArray *DyyinListClearMergedItems(id container) {
    NSArray *items = DyyinRead(container, @"tabItems");
    if (![items isKindOfClass:NSArray.class] || !items.count) items = DyyinRead(container, @"modelsArray");
    return [items isKindOfClass:NSArray.class] && items.count && items.count <= DYYIN_LIST_CLEAR_MAX_MERGED_TABS ? [items copy] : nil;
}
static UIViewController *DyyinListClearProfileForObject(id source);
static void DyyinListClearRefreshProfile(UIViewController *owner, UIViewController *mergedContainer, DyyinListKind kind, NSString *account) {
    if (![account isEqualToString:DyyinCurrentAccountID()] || !DyyinListClearOwnProfile(owner, account, NULL) ||
        !DyyinListClearProfileVisible(owner) || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    DyyinListClearCallVoid(owner, DyyinListClearHostClass(owner, @"AWEUserHomeViewControllerV2") ? @"refreshData" : @"refreshUserData");
    SEL tabSelector = NSSelectorFromString(@"tabVCForType:");
    NSMutableArray<UIViewController *> *queue = [NSMutableArray array];
    if (DyyinListClearHostClass(mergedContainer, @"AWEProfileMergedTabContainerViewController") &&
        DyyinListClearProfileForObject(mergedContainer) == owner) [queue addObject:mergedContainer];
    if (DyyinListClearMethod(owner, tabSelector, '@', 3)) {
        NSMethodSignature *signature = [owner methodSignatureForSelector:tabSelector];
        if (signature && [signature getArgumentTypeAtIndex:2][0] == 'q') {
            NSArray *types = kind == DyyinListRecommendations ? @[@33, @2] : @[@((long long[]){33, 16, 2}[kind])];
            for (NSNumber *type in types) {
                @try {
                    id root = ((id (*)(id, SEL, long long))objc_msgSend)(owner, tabSelector, type.longLongValue);
                    if ([root isKindOfClass:UIViewController.class]) [queue addObject:root];
                } @catch (__unused NSException *exception) {}
            }
        }
    }
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSString *expectedClass = @[@"AWEFamiliarRecommendWorkViewController", @"AWEFavoriteViewController", @"AWELikeWorkViewController"][kind];
    for (NSUInteger index = 0; index < queue.count && index < 32; index++) {
        UIViewController *controller = queue[index];
        if ([seen containsObject:controller]) continue;
        [seen addObject:controller];
        BOOL expected = DyyinListClearHostClass(controller, expectedClass) ||
            (kind == DyyinListLikes && DyyinListClearHostClass(controller, @"AWELikeWorkViewControllerV2"));
        if (controller.isViewLoaded && expected)
            DyyinListClearCallVoid(controller, kind == DyyinListRecommendations ? @"refreshDataIfNeed" : @"refreshData");
        if (DyyinListClearHostClass(controller, @"AWEProfileMergedTabContainerViewController")) {
            for (id model in DyyinListClearMergedItems(controller)) {
                if (DyyinListClearKindForMergedTab(DyyinListClearMergedTabInfo(model)) != (int)kind) continue;
                id child = DyyinRead(DyyinRead(model, @"provider"), kind == DyyinListLikes ? @"likeVC" : @"recommendVC");
                if ([child isKindOfClass:UIViewController.class] && queue.count < 32) [queue addObject:child];
            }
        }
        if (DyyinListClearHostClass(controller, @"AWEProfileTabContainerViewController")) {
            id base = DyyinRead(controller, @"baseVC");
            if ([base isKindOfClass:UIViewController.class] && queue.count < 32) [queue addObject:base];
        }
        for (UIViewController *child in controller.childViewControllers) if (queue.count < 32) [queue addObject:child];
    }
}
static BOOL DyyinListClearProfileLink(id object) {
    return [object isKindOfClass:UIViewController.class] ||
        DyyinListClearHostClass(object, @"AWEUserHomeBaseComponent") ||
        DyyinListClearHostClass(object, @"AWEUserDetailBaseComponent") ||
        DyyinListClearHostClass(object, @"AWEProfileBaseHeaderSectionController") ||
        DyyinListClearHostClass(object, @"AWEProfileMergedTabProviderContext");
}
static NSArray *DyyinListClearProfileLinks(id source) {
    NSMutableArray *queue = [NSMutableArray array];
    if (DyyinListClearProfileLink(source)) [queue addObject:source];
    UIView *view = [source isKindOfClass:UIView.class] ? source : nil;
    UIResponder *responder = view;
    for (NSUInteger depth = 0; responder && depth < 40; depth++, responder = responder.nextResponder)
        if ([responder isKindOfClass:UIViewController.class]) [queue addObject:responder];
    UIView *ancestor = view;
    for (NSUInteger depth = 0; ancestor && depth < 20; depth++, ancestor = ancestor.superview) {
        if (!DyyinListClearHostClass(ancestor, @"AWEProfileBaseHeaderCell")) continue;
        id delegate = DyyinRead(ancestor, @"delegate"); if (DyyinListClearProfileLink(delegate)) [queue addObject:delegate]; break;
    }
    NSHashTable *visited = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSMutableArray *links = [NSMutableArray array];
    for (NSUInteger index = 0; index < queue.count && index < 48; index++) {
        id object = queue[index]; if ([visited containsObject:object]) continue; [visited addObject:object];
        [links addObject:object];
        for (NSString *key in @[@"parentViewController", @"delegate", @"dataSource", @"container", @"baseVC", @"viewController", @"providerContext"]) {
            id linked = DyyinRead(object, key);
            if (DyyinListClearProfileLink(linked) && ![visited containsObject:linked] &&
                [queue indexOfObjectIdenticalTo:linked] == NSNotFound && queue.count < 48) [queue addObject:linked];
        }
    }
    return links;
}
static UIViewController *DyyinListClearProfileForObject(id source) {
    NSString *account = DyyinCurrentAccountID();
    for (id object in DyyinListClearProfileLinks(source))
        if ([object isKindOfClass:UIViewController.class] && DyyinListClearOwnProfile(object, account, NULL)) return object;
    return nil;
}
static NSString *DyyinListClearSegmentTitle(id item, id model) {
    NSString *title = DyyinRead(model, @"title");
    NSString *displayed = [item isKindOfClass:UIButton.class] ? [(UIButton *)item titleForState:UIControlStateNormal] : DyyinRead(item, @"titleText");
    return [title isKindOfClass:NSString.class] && [displayed isKindOfClass:NSString.class] &&
        [title isEqualToString:displayed] && DyyinListClearKindForMergedTitle(title.UTF8String) >= 0 ? title : nil;
}
static UIViewController *DyyinListClearMergedContainerForHost(UIView *host) {
    BOOL header = DyyinListClearHostClass(host, @"AWEProfileBaseHeaderCell");
    if (!header && !DyyinListClearHostClass(host, @"AWERLSegmentView")) return nil;
    UIViewController *container = nil;
    for (id linked in DyyinListClearProfileLinks(host)) {
        if (!DyyinListClearHostClass(linked, @"AWEProfileMergedTabContainerViewController")) continue;
        UIViewController *candidate = linked;
        BOOL ownsHost = header ? DyyinRead(DyyinRead(DyyinRead(candidate, @"baseVC"), @"headerSectionController"), @"currentCell") == host :
            candidate.isViewLoaded && [host isDescendantOfView:candidate.view];
        if (!ownsHost) continue;
        if (container && container != candidate) return nil;
        container = candidate;
    }
    return container;
}
static BOOL DyyinListClearMergedLikeSegment(UIView *host, UIView *item, UIViewController *container,
                                          UIViewController *owner, DyyinListKind *kindOut) {
    BOOL legacy = DyyinListClearHostClass(host, @"AWERLSegmentView") && DyyinListClearHostClass(item, @"AWERLSegmentItemView");
    BOOL header = DyyinListClearHostClass(host, @"AWEProfileBaseHeaderCell") && DyyinListClearHostClass(item, @"AWEProfileBaseHeaderSegmentCell");
    if (!legacy && !header) return NO;
    if (!container || DyyinListClearProfileForObject(container) != owner) return NO;
    id model = nil;
    if (legacy) {
        NSArray *views = DyyinRead(host, @"itemViews"), *models = DyyinRead(host, @"itemModels");
        if (![views isKindOfClass:NSArray.class] || ![models isKindOfClass:NSArray.class] ||
            views.count != models.count || !views.count || views.count > DYYIN_LIST_CLEAR_MAX_MERGED_TABS) return NO;
        NSUInteger index = [views indexOfObjectIdenticalTo:item];
        NSNumber *nativeIndex = DyyinRead(item, @"data");
        if (index == NSNotFound || ![nativeIndex isKindOfClass:NSNumber.class] ||
            nativeIndex.longLongValue < 0 || nativeIndex.unsignedIntegerValue != index) return NO;
        model = models[index];
    } else {
        UICollectionView *collection = DyyinRead(host, @"collectionView");
        NSArray *models = DyyinRead(DyyinRead(host, @"context"), @"tabItemsArray");
        if (![collection isKindOfClass:UICollectionView.class] || ![models isKindOfClass:NSArray.class] ||
            !models.count || models.count > DYYIN_LIST_CLEAR_MAX_MERGED_TABS) return NO;
        NSIndexPath *path = [collection indexPathForCell:(UICollectionViewCell *)item];
        if (!path || path.section != 0 || path.item < 0 || (NSUInteger)path.item >= models.count ||
            [collection cellForItemAtIndexPath:path] != item) return NO;
        model = models[(NSUInteger)path.item];
    }
    NSString *title = DyyinListClearSegmentTitle(item, model);
    NSArray *mergedItems = DyyinListClearMergedItems(container);
    NSUInteger count = mergedItems.count;
    if (!title || !count || count > DYYIN_LIST_CLEAR_MAX_MERGED_TABS) return NO;
    DyyinListClearMergedTab tabs[DYYIN_LIST_CLEAR_MAX_MERGED_TABS] = {0};
    for (NSUInteger index = 0; index < count; index++) tabs[index] = DyyinListClearMergedTabInfo(mergedItems[index]);
    int match = DyyinListClearMergedTabIndex(title.UTF8String, tabs, count);
    if (match < 0 || (header && mergedItems[(NSUInteger)match] != model)) return NO;
    if (kindOut) *kindOut = (DyyinListKind)DyyinListClearKindForMergedTab(tabs[match]);
    return YES;
}
static BOOL DyyinListClearTargetForView(UIView *view, UIViewController **ownerOut, DyyinListKind *kindOut, id *userOut,
                                      UIViewController **mergedOut) {
    if (mergedOut) *mergedOut = nil;
    if (!view) return NO;
    UIViewController *owner = DyyinListClearProfileForObject(view); id user = nil;
    if (!DyyinListClearOwnProfile(owner, DyyinCurrentAccountID(), &user)) return NO;
    UIView *host = view.superview;
    for (NSUInteger depth = 0; host && depth < 20; depth++, host = host.superview)
        if (DyyinListClearHostClass(host, @"AWERLSegmentView") || DyyinListClearHostClass(host, @"AWEProfileBaseHeaderCell")) break;
    UIViewController *mergedContainer = DyyinListClearMergedContainerForHost(host);
    if (mergedContainer) {
        DyyinListKind mergedKind;
        if (!DyyinListClearMergedLikeSegment(host, view, mergedContainer, owner, &mergedKind)) return NO;
        if (ownerOut) *ownerOut = owner; if (kindOut) *kindOut = mergedKind; if (userOut) *userOut = user;
        if (mergedOut) *mergedOut = mergedContainer;
        return YES;
    }
    id mainContainer = DyyinRead(owner, @"tabListViewController") ?: DyyinRead(owner, @"tabListVC");
    id helper = DyyinRead(owner, @"tabHelper");
    NSArray *profileModels = DyyinRead(helper, @"tabArray");
    if (![profileModels isKindOfClass:NSArray.class] || !profileModels.count) return NO;
    NSUInteger index = NSNotFound, viewCount = 0; BOOL primary = NO;
    if (DyyinListClearHostClass(host, @"AWERLSegmentView")) {
        if (!DyyinListClearHostClass(view, @"AWERLSegmentItemView")) return NO;
        id primarySegment = DyyinRead(mainContainer, @"segmentView");
        id homeSegment = DyyinRead(DyyinRead(owner, @"segmentHomeComponent"), @"segmentView");
        id orchestratedSegment = DyyinRead(DyyinRead(owner, @"uiComponent"), @"segmentView");
        primary = host == primarySegment || host == homeSegment || host == orchestratedSegment;
        NSArray *views = DyyinRead(host, @"itemViews"); NSArray *models = DyyinRead(host, @"itemModels");
        id nativeIndex = DyyinRead(view, @"data");
        if (![views isKindOfClass:NSArray.class] || ![models isKindOfClass:NSArray.class] ||
            ![nativeIndex isKindOfClass:NSNumber.class] || [nativeIndex longLongValue] < 0) return NO;
        index = [nativeIndex unsignedIntegerValue]; viewCount = views.count;
        if (index >= views.count || index >= models.count || views[index] != view) return NO;
    } else if (DyyinListClearHostClass(host, @"AWEProfileBaseHeaderCell")) {
        if (![view isKindOfClass:UICollectionViewCell.class] || !DyyinListClearHostClass(mainContainer, @"AWEProfileTabContainerViewController")) return NO;
        id header = DyyinRead(DyyinRead(DyyinRead(mainContainer, @"baseVC"), @"headerSectionController"), @"currentCell");
        primary = header == host;
        UICollectionView *collection = DyyinRead(host, @"collectionView");
        if (![collection isKindOfClass:UICollectionView.class]) return NO;
        NSIndexPath *path = [collection indexPathForCell:(UICollectionViewCell *)view];
        NSArray *models = DyyinRead(DyyinRead(host, @"context"), @"tabItemsArray");
        if (!path || path.section != 0 || ![models isKindOfClass:NSArray.class]) return NO;
        index = (NSUInteger)path.item; viewCount = models.count;
    }
    if (!DyyinListClearPrimaryTabIndex(primary, index, viewCount, profileModels.count)) return NO;
    id type = DyyinRead(profileModels[index], @"profileTabType");
    if (![type isKindOfClass:NSNumber.class]) return NO;
    SEL typeSelector = NSSelectorFromString(@"tabTypeAtIndex:");
    if (!DyyinListClearMethod(helper, typeSelector, 'q', 3)) return NO;
    NSMethodSignature *signature = [helper methodSignatureForSelector:typeSelector];
    if (!signature || [signature getArgumentTypeAtIndex:2][0] != 'q') return NO;
    long long nativeType;
    @try { nativeType = ((long long (*)(id, SEL, long long))objc_msgSend)(helper, typeSelector, (long long)index); }
    @catch (__unused NSException *exception) { return NO; }
    if (nativeType != [type longLongValue]) return NO;
    int kind = DyyinListClearKindForProfileTab(nativeType); if (kind < 0) return NO;
    if (ownerOut) *ownerOut = owner; if (kindOut) *kindOut = (DyyinListKind)kind; if (userOut) *userOut = user;
    return YES;
}
@implementation DyyinListClearJobV103
+ (instancetype)shared {
    static DyyinListClearJobV103 *job; static dispatch_once_t once;
    dispatch_once(&once, ^{
        job = [DyyinListClearJobV103 new];
        [NSNotificationCenter.defaultCenter addObserver:job selector:@selector(settingsChanged) name:DyyinPreferencesChangedNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:job selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
    }); return job;
}
- (BOOL)active { return _state.active; }
- (void)background { [self stop:@"已切到后台，清理已停止"]; }
- (void)settingsChanged {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self settingsChanged]; }); return; }
    if (!DyyinBool(DyyinListClearEnabledKey)) [self stop:@"功能已关闭，清理已停止"];
}
- (BOOL)current {
    if (!_state.active) return NO;
    if (!DyyinBool(DyyinListClearEnabledKey)) { [self stop:@"功能已关闭，清理已停止"]; return NO; }
    if (![self.account isEqualToString:DyyinCurrentAccountID()] || ![DyyinIdentifier(DyyinRead(self.user,@"userID")) isEqualToString:self.account]) {
        [self stop:@"账号已变化，清理已停止"]; return NO;
    }
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) { [self background]; return NO; }
    return YES;
}
- (void)updateProgress {
    [self updateProgressBeginning:NO];
}
- (void)updateProgressBeginning:(BOOL)beginning {
    if (!_state.active || !self.toastToken.length) return;
    NSString *name = DyyinListClearName(self.kind);
    NSString *text = _state.removing ? [NSString stringWithFormat:@"取消%@中 %lu/%lu", name, (unsigned long)_state.confirmed, (unsigned long)_state.total] :
        [NSString stringWithFormat:@"读取%@中 · %lu 项", name, (unsigned long)_state.total];
    if (self.verificationVisible) text = [NSString stringWithFormat:@"请完成抖音验证 · 已读取 %lu 项，进度保留",(unsigned long)_state.total];
    else if (self.pauseReason.length) text = [NSString stringWithFormat:@"%@\n长按原列表或到列表清理设置查看",self.pauseReason];
    if (self.collectionSelection && self.folder && !_state.removing && !self.pauseReason.length && !self.verificationVisible)
        text = [NSString stringWithFormat:@"读取收藏夹 %lu/%lu · %@\n已读取 %lu 项作品",(unsigned long)self.folderIndex+1,(unsigned long)self.folders.count,
            DyyinRead(self.folder,@"favoriteFolderName") ?: @"未命名",(unsigned long)_state.total];
    if (self.collectionSelection && self.collectionScope==DyyinListCollectionUnclassified && !_state.removing && !self.pauseReason.length && !self.verificationVisible)
        text=self.classificationReady ? [NSString stringWithFormat:@"筛选未分类收藏中 · %lu 项",(unsigned long)self.snapshot.count] :
            [NSString stringWithFormat:@"核对分类归属 %lu/%lu · %@\n已核对 %lu 项，尚未执行清理",(unsigned long)self.folderIndex+1,(unsigned long)self.folders.count,DyyinRead(self.folder,@"favoriteFolderName") ?: @"未命名",(unsigned long)self.classifiedIDs.count];
    self.progressMessage = text;
    [NSNotificationCenter.defaultCenter postNotificationName:DyyinListClearChangedNotification object:self];
    NSString *token = self.toastToken; uint64_t generation = _state.generation;
    __weak typeof(self) weakSelf = self;
    dispatch_block_t stopAction = ^{
        DyyinListClearJobV103 *job = weakSelf;
        if (job && job->_state.active && job->_state.generation == generation && [job.toastToken isEqualToString:token])
            [job stop:@"已停止后续清理"];
    };
    if (beginning) DyyinBeginProgressToast(@"listClear", token, text, stopAction);
    else DyyinShowProgressToast(@"listClear", token, text, stopAction);
}
- (void)finish:(NSString *)message success:(BOOL)success uncertain:(BOOL)uncertain {
    if (!_state.active) return;
    BOOL shouldRefresh = _state.confirmed || self.receipt.submitted || uncertain;
    NSString *token = self.toastToken;
    DyyinListClearStop(&_state); DyyinListRelease(self);
    [self.folderRequest cancel]; self.folderRequest=nil; self.folderReader=nil; self.folder=nil; self.folders=nil; self.readModelsCheckpoint=nil; self.classifiedIDs=nil;
    [self.monitor invalidate]; self.monitor = nil;
    DyyinListClearCancel(self.receipt.task);
    SEL cancel = NSSelectorFromString(@"cancelCurrentRequest");
    if (DyyinListClearMethod(self.dataController, cancel, 'B', 2)) {
        @try { ((BOOL (*)(id, SEL))objc_msgSend)(self.dataController, cancel); } @catch (__unused NSException *exception) {}
    }
    self.receipt.current = nil; self.receipt = nil; self.dataController = nil;
    self.pauseReason = nil; self.readCheckpoint = nil; self.verificationVisible = NO;
    self.snapshot = nil; self.seenIDs = nil; self.seenCursors = nil;
    NSString *text = success ? message : [NSString stringWithFormat:@"%@\n已确认取消 %lu 项%@", message,
        (unsigned long)_state.confirmed, uncertain ? @"，请刷新核对" : @""];
    self.progressMessage = text;
    [NSNotificationCenter.defaultCenter postNotificationName:DyyinListClearChangedNotification object:self];
    DyyinFinishProgressToast(@"listClear", token, text, success);
    self.toastToken = nil; self.user = nil;
    if (shouldRefresh) {
        uint64_t generation = _state.generation; NSString *account = self.account; DyyinListKind kind = self.kind;
        __weak typeof(self) weakSelf = self; __weak UIViewController *owner = self.owner, *mergedContainer = self.mergedContainer;
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinListClearJobV103 *job = weakSelf;
            if (job && !job->_state.active && job->_state.generation == generation)
                DyyinListClearRefreshProfile(owner, mergedContainer, kind, account);
        });
    }
}
- (void)stop:(NSString *)reason {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self stop:reason]; }); return; }
    [self finish:reason success:NO uncertain:_state.removing && _state.waiting && self.receipt.submitted && !self.receipt.received];
}
- (void)tick {
    if (![self current]) return;
    BOOL foreground = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    BOOL verifying = DyyinListClearVerificationVisible();
    if (verifying || !foreground) {
        if (verifying) self.slowed = YES;
        self.verificationVisible = verifying;
        self.timeoutAt = CACurrentMediaTime() + 30;
        [self updateProgress]; return;
    }
    if (self.verificationVisible) {
        self.verificationVisible = NO; self.nextStepAt = CACurrentMediaTime() + 3;
        self.timeoutAt = CACurrentMediaTime() + 30; [self updateProgress];
    }
    if (_state.waiting && !self.pauseReason.length && CACurrentMediaTime() >= self.timeoutAt) {
        self.pauseReason = _state.removing ? @"本批结果尚未返回，等待官方回执；不会重复提交" : @"本页尚未返回，进度已保留；完成验证后等待返回";
        [self updateProgress];
    }
    if (!DyyinListClearMayAdvance(_state.active,_state.waiting,self.pauseReason.length,foreground,verifying,CACurrentMediaTime(),self.nextStepAt)) return;
    if (_state.removing) [self removeNextBatch]; else [self readPage:self.nextFirst];
}
- (void)resumeReading {
    if (![self current] || !self.pauseReason.length || _state.removing || _state.waiting) return;
    if (DyyinListClearVerificationVisible()) { DyyinToast(@"请先完成抖音验证，再继续读取"); return; }
    id reader=nil;
    if (self.folderReader) {
        [self.folderRequest cancel]; self.folderRequest=nil;
        if (![self prepareFolderReader]) return;
        reader=self.folderReader;
    } else {
        NSArray *classNames=@[@"AWEFamiliarRecommendWorkDataController",@"AWEFavoriteAwemeDataController",@"AWEUserLikesDataManager"];
        Class cls=NSClassFromString([classNames objectAtIndex:self.kind]);
        @try {
            if (self.kind==DyyinListRecommendations) {
                NSString *secID=DyyinIdentifier(DyyinRead(self.user,@"secUserID"));
                reader=secID.length && [cls instancesRespondToSelector:NSSelectorFromString(@"initWithSecUserID:")] ? [[cls alloc] initWithSecUserID:secID] : nil;
            } else if (self.kind==DyyinListCollections) reader=cls ? [[cls alloc] init] : nil;
            else reader=cls && [cls instancesRespondToSelector:NSSelectorFromString(@"initWithUserID:")] ? [[cls alloc] initWithUserID:self.account] : nil;
        } @catch (__unused NSException *exception) { reader=nil; }
        BOOL configured=reader && (self.kind==DyyinListCollections ? DyyinWrite(reader,@"user",self.user) : DyyinWrite(reader,@"isCurrentUser",@YES));
        if (!configured) { [self stop:@"列表无法重新初始化，请重新读取"]; return; }
    }
    for (NSString *key in self.readCheckpoint) {
        if (!DyyinWrite(reader,key,self.readCheckpoint[key])) { [self stop:@"分页位置无法恢复，请重新读取"]; return; }
    }
    if (!DyyinWrite(reader,@"dataSource",[self.readModelsCheckpoint mutableCopy] ?: [NSMutableArray new])) { [self stop:@"列表状态无法恢复，请重新读取"]; return; }
    if (!self.folderReader) self.dataController=reader;
    NSTimeInterval now=CACurrentMediaTime(); NSTimeInterval retryDelay=MAX(3.0,self.nextStepAt-now);
    self.pauseReason = nil; self.slowed = YES; self.nextStepAt = now+retryDelay; [self updateProgress];
}
- (void)showTaskFrom:(UIViewController *)source {
    if (!_state.active || !source || source.presentedViewController) return;
    NSString *status = self.pauseReason ?: (_state.removing ? @"正在按已读取范围取消记录" : @"正在读取本次选择的范围");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"%@清理进度",DyyinListClearName(self.kind)]
        message:[NSString stringWithFormat:@"%@\n已读取 %lu 项，已确认取消 %lu 项。\n可在抖音内切换页面；退到后台会停止。",status,(unsigned long)_state.total,(unsigned long)_state.confirmed] preferredStyle:UIAlertControllerStyleAlert];
    uint64_t generation = _state.generation;
    __weak UIAlertController *weakTaskAlert=alert;
    if (self.pauseReason.length && !_state.waiting && !_state.removing && self.snapshot.count<self.readLimit) [alert addAction:[UIAlertAction actionWithTitle:@"重试当前读取" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        if (self->_state.active && self->_state.generation == generation) [self resumeReading];
    }]];
    if (self.pauseReason.length && !_state.waiting && !_state.removing && self.snapshot.count && (!self.collectionSelection || self.collectionScope!=DyyinListCollectionUnclassified || self.classificationReady)) [alert addAction:[UIAlertAction actionWithTitle:@"仅清理已读取范围…" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        [weakTaskAlert dismissViewControllerAnimated:YES completion:^{
            DyyinConfirm(source,@"清理已读取的作品？",[NSString stringWithFormat:@"后续列表尚未读取。本次仅取消已读取的 %lu 项%@，其余作品保留。",(unsigned long)self.snapshot.count,DyyinListClearName(self.kind)],@"确认清理已读范围",YES,^{
                if (self->_state.active && self->_state.generation==generation && !self->_state.waiting && !self->_state.removing) [self beginRemoval];
            });
        }];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"停止本次任务" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        if (self->_state.active && self->_state.generation == generation) [self stop:@"已停止后续清理"];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"返回" style:UIAlertActionStyleCancel handler:nil]];
    DyyinStyleController(alert); alert.view.tintColor = DyyinAccent(); [source presentViewController:alert animated:YES completion:nil];
}
- (NSString *)cursor {
    id value = DyyinRead(self.folderReader ?: self.dataController, self.kind == DyyinListCollections ? @"cursor" : @"maxCursor");
    return DyyinIdentifier(value) ?: @"";
}
- (void)readPage:(BOOL)first {
    if (![self current]) return;
    self.nextFirst = first;
    id reader=self.folderReader ?: self.dataController;
    if ([DyyinRead(reader,@"isRequestOnAir") boolValue]) {
        self.pauseReason=@"列表请求仍在进行，暂不重复提交；可稍后重试"; [self updateProgress]; return;
    }
    NSMutableDictionary *checkpoint = [NSMutableDictionary new];
    NSMutableArray *checkpointKeys=[NSMutableArray arrayWithArray:@[@"cursor",@"maxCursor",@"minCursor",@"maxRequestCursor",@"minRequestCursor",@"initialMinRequestCursor",@"refreshHasMore",@"loadmoreHasMore",@"refreshHasPrevious",@"loadPreviousHasPrevious",@"hasMore"]];
    if (!self.folderReader && self.kind==DyyinListCollections) [checkpointKeys addObjectsFromArray:@[@"defaultFavoriteParams",@"classWord",@"enterFrom",@"pageSize"]];
    for (NSString *key in checkpointKeys) {
        if ([key isEqual:@"hasMore"] && ![reader respondsToSelector:NSSelectorFromString(@"setHasMore:")]) continue;
        id value = DyyinRead(reader,key);
        if ([value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class]) checkpoint[key] = value;
        else if ([key isEqual:@"defaultFavoriteParams"] && [value isKindOfClass:NSDictionary.class]) [checkpoint setObject:[value copy] forKey:key];
    }
    self.readCheckpoint = checkpoint;
    id existing = DyyinRead(reader,@"dataSource");
    self.readModelsCheckpoint = [existing isKindOfClass:NSArray.class] ? [existing copy] : @[];
    uint64_t ticket = DyyinListClearIssue(&_state), generation = _state.generation;
    if (!ticket) return;
    SEL selector = NSSelectorFromString(first ? @"refreshWithCompletion:" : @"loadMoreWithCompletion:");
    if (!DyyinListClearObjectArguments(reader, selector, 3)) { [self stop:@"当前版本的列表读取接口不可用，尚未执行取消"]; return; }
    self.requestStartedAt = CACurrentMediaTime(); self.timeoutAt = self.requestStartedAt + 30;
    __weak typeof(self) weakSelf = self;
    __block NSNumber *folderMore = nil;
    __block NSString *folderCursor = nil;
    __block id folderDisabled = nil;
    void (^completion)(NSArray *, NSError *) = ^(NSArray *items, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinListClearJobV103 *job = weakSelf;
            if (!job || !DyyinListClearIsCurrent(&job->_state, generation, ticket) ||
                ![job current] || !DyyinListClearConsume(&job->_state, generation, ticket)) return;
            if (error || ![items isKindOfClass:NSArray.class]) {
                job.readRetryCount=MIN(job.readRetryCount+1,(NSUInteger)3);
                job.nextStepAt=CACurrentMediaTime()+DyyinListClearReadRetryDelay(job.readRetryCount);
                job.pauseReason = DyyinListClearVerificationVisible() ? @"检测到抖音验证，读取已暂停；完成验证后可继续" : @"列表读取请求未成功，尚未执行取消；请检查网络后重试";
                job.slowed = YES; [job updateProgress]; return;
            }
            job.pauseReason = nil; job.readRetryCount=0;
            if (job.collectionSelection && job.collectionScope==DyyinListCollectionUnclassified && !job.classificationReady) {
                [job readClassificationItems:items disabled:folderDisabled more:folderMore cursor:folderCursor]; return;
            }
            NSUInteger before = job.snapshot.count; BOOL capped=NO;
            Class awemeClass = NSClassFromString(@"AWEAwemeModel");
            for (id model in items) {
                NSString *identifier = DyyinListClearID(DyyinRead(model, @"itemID"));
                if (!identifier || !awemeClass || ![model isKindOfClass:awemeClass]) { job.hasUnavailableItems = YES; continue; }
                if ([job.classifiedIDs containsObject:identifier] || [job.seenIDs containsObject:identifier]) continue;
                if (job.snapshot.count >= job.readLimit) { capped=YES; break; }
                [job.seenIDs addObject:identifier]; [job.snapshot addObject:model];
            }
            id moreValue = job.folderReader ? folderMore : DyyinListMore(job.dataController);
            if (![moreValue isKindOfClass:NSNumber.class]) { job->_state.total=job.snapshot.count; job.pauseReason=@"分页状态暂不可用，已保留读取结果"; [job updateProgress]; return; }
            BOOL more = [moreValue boolValue]; NSString *cursor = job.folderReader ? folderCursor : [job cursor];
            BOOL advanced = cursor.length && ![job.seenCursors containsObject:cursor];
            if (cursor.length) [job.seenCursors addObject:cursor];
            if (job.collectionSelection && (job.folderReader || job.collectionScope==DyyinListCollectionUnclassified) && items.count) job->_state.emptyPages=0;
            DyyinListClearDecision decision = DyyinListClearLimitedPage(&job->_state, job.snapshot.count - before, more, advanced, job.readLimit);
            [job updateProgress];
            if (decision == DyyinListClearLimit) { [job stop:@"已到本次读取上限，尚未执行取消，请减少读取数量"]; return; }
            if (decision == DyyinListClearNoProgress || decision == DyyinListClearInvalid) { job.pauseReason=@"本页未返回新的分页位置，已保留读取结果"; job.slowed=YES; [job updateProgress]; return; }
            if (decision == DyyinListClearComplete) {
                if (job.collectionSelection && job.snapshot.count>=job.readLimit && (capped || more || (job.folderReader && job.folderIndex+1<job.folders.count))) {
                    job.pauseReason=@"已达单次读取上限，尚未清理；可在进度中确认仅清理已读范围"; [job updateProgress]; return;
                }
                [job completeReadScope]; return;
            }
            job.nextFirst = NO; job.readCheckpoint = nil;
            job.nextStepAt = CACurrentMediaTime() + DyyinListClearDelay(NO,job->_state.pages,job.slowed);
        });
    };
    @try {
        if (self.folderReader) {
            self.folderRequest=[DyyinListNativeRequestV103 account:self.account target:nil model:NSClassFromString(@"AWEFavoriteFileVideoResponseModel") invoke:^{
                ((void (*)(id,SEL,id))objc_msgSend)(reader,selector,^{ });
            } completion:^(id response,NSError *error) {
                folderMore=DyyinListMore(response);
                folderCursor=DyyinIdentifier(DyyinRead(response,@"cursor"));
                folderDisabled=DyyinRead(response,@"disabledItemIds");
                id items=DyyinRead(response,@"awemeList");
                DyyinListClearJobV103 *job=weakSelf;
                if (job && DyyinListClearIsCurrent(&job->_state,generation,ticket)) {
                    id disabled=DyyinRead(response,@"disabledItemIds");
                    if ([disabled isKindOfClass:NSArray.class] && [disabled count]) job.hasUnavailableItems=YES;
                }
                completion(items,error);
            }];
        } else ((void (*)(id, SEL, id))objc_msgSend)(reader, selector, completion);
    }
    @catch (__unused NSException *exception) { [self stop:@"列表读取未能完成，尚未执行任何取消"]; }
}
- (void)readClassificationItems:(NSArray *)items disabled:(id)disabled more:(NSNumber *)more cursor:(NSString *)cursor {
    if (![more isKindOfClass:NSNumber.class]) { self.pauseReason=@"分类分页状态暂不可用，未执行清理；请继续读取"; [self updateProgress]; return; }
    NSMutableSet *pageIDs=[NSMutableSet new]; BOOL invalid=NO;
    Class awemeClass=NSClassFromString(@"AWEAwemeModel");
    for (id model in items) {
        NSString *identifier=DyyinListClearID(DyyinRead(model,@"itemID"));
        if (!identifier || !awemeClass || ![model isKindOfClass:awemeClass]) { invalid=YES; break; }
        [pageIDs addObject:identifier];
    }
    if (disabled && ![disabled isKindOfClass:NSArray.class]) invalid=YES;
    if ([disabled isKindOfClass:NSArray.class]) for (id value in disabled) {
        NSString *identifier=DyyinListClearID(value); if (!identifier) { invalid=YES; break; } [pageIDs addObject:identifier];
    }
    if (invalid) { self.pauseReason=@"部分作品的分类归属无法确认，未执行清理；请重试或选择明确的文件夹"; [self updateProgress]; return; }
    [pageIDs minusSet:self.classifiedIDs];
    if (self.classifiedIDs.count+pageIDs.count>DYYIN_LIST_CLEAR_MAX_ITEMS) {
        self.pauseReason=@"分类核对已达单次上限，未执行清理；请改为分批选择文件夹"; [self updateProgress]; return;
    }
    BOOL advanced=cursor.length && ![self.seenCursors containsObject:cursor];
    if (cursor.length) [self.seenCursors addObject:cursor];
    if (items.count || [disabled count]) _state.emptyPages=0;
    DyyinListClearDecision decision=DyyinListClearPage(&_state,pageIDs.count,more.boolValue,advanced);
    if (decision==DyyinListClearLimit || decision==DyyinListClearInvalid) { [self stop:@"分类核对未能完整完成，尚未执行清理"]; return; }
    [self.classifiedIDs unionSet:pageIDs];
    if (decision==DyyinListClearNoProgress) { self.pauseReason=@"分类分页未正常推进，未执行清理；可继续读取"; self.slowed=YES; [self updateProgress]; return; }
    if (decision==DyyinListClearComplete) { [self completeReadScope]; return; }
    self.nextFirst=NO; self.readCheckpoint=nil;
    self.nextStepAt=CACurrentMediaTime()+DyyinListClearDelay(NO,_state.pages,self.slowed); [self updateProgress];
}
- (BOOL)prepareFolderReader {
    self.folderReader=nil;
    if (!self.folder) return YES;
    id allocated=[NSClassFromString(@"AWEFavoriteFileVideoDataController") alloc];
    if (!DyyinListMethod(allocated,@"initWithCollectsId:withCollectsName:","@","@@")) { [self stop:@"当前版本的收藏分类接口不可用"]; return NO; }
    @try { self.folderReader=[allocated initWithCollectsId:DyyinRead(self.folder,@"favoriteFolderID") withCollectsName:DyyinRead(self.folder,@"favoriteFolderName")]; }
    @catch (__unused NSException *exception) { }
    if (!self.folderReader) { [self stop:@"收藏分类准备失败"]; return NO; }
    return YES;
}
- (void)completeReadScope {
    if (self.collectionSelection && self.folder && self.folderIndex+1<self.folders.count) {
        self.folderIndex++; self.folder=self.folders[self.folderIndex];
        if (![self prepareFolderReader]) return;
        [self.seenCursors removeAllObjects]; _state.emptyPages=0;
        self.nextFirst=YES; self.readCheckpoint=nil; self.readModelsCheckpoint=nil;
        self.nextStepAt=CACurrentMediaTime()+1.5; [self updateProgress]; return;
    }
    if (self.collectionSelection && self.collectionScope==DyyinListCollectionUnclassified && !self.classificationReady) {
        self.classificationReady=YES; self.folder=nil; self.folderReader=nil; self.folderRequest=nil;
        [self.seenCursors removeAllObjects]; _state.total=0; _state.emptyPages=0;
        self.nextFirst=YES; self.readCheckpoint=nil; self.readModelsCheckpoint=nil;
        self.nextStepAt=CACurrentMediaTime()+1.5; [self updateProgress]; return;
    }
    if (!self.snapshot.count) {
        [self finish:self.hasUnavailableItems ? @"部分作品无法读取，请手动核对" : @"当前没有可清理的作品" success:!self.hasUnavailableItems uncertain:NO]; return;
    }
    [self beginRemoval];
}
- (void)beginRemoval {
    if (![self current] || _state.waiting || _state.removing || !self.snapshot.count) return;
    if (self.collectionSelection && self.collectionScope==DyyinListCollectionUnclassified && !self.classificationReady) {
        self.pauseReason=@"分类归属尚未核对完成，不能开始清理"; [self updateProgress]; return;
    }
    if (self.reverseOrder) self.snapshot=[[[self.snapshot reverseObjectEnumerator] allObjects] mutableCopy];
    _state.total=self.snapshot.count; _state.removing=YES; self.readCheckpoint=nil; self.readModelsCheckpoint=nil; self.pauseReason=nil;
    self.nextStepAt=CACurrentMediaTime()+1; [self updateProgress];
}
- (void)removeNextBatch {
    if (![self current]) return;
    NSUInteger offset = _state.confirmed;
    if (offset >= self.snapshot.count) { [self stop:@"列表状态已变化，请返回原列表核对"]; return; }
    NSUInteger count = MIN((NSUInteger)DYYIN_LIST_CLEAR_BATCH, self.snapshot.count - offset);
    NSArray *models = [self.snapshot subarrayWithRange:NSMakeRange(offset, count)];
    NSMutableSet *ids = [NSMutableSet set]; NSMutableArray *paths = [NSMutableArray array];
    for (NSUInteger index = 0; index < models.count; index++) {
        NSString *identifier = DyyinListClearID(DyyinRead(models[index], @"itemID"));
        if (!identifier || [ids containsObject:identifier]) { [self stop:@"作品标识已变化，已停止后续处理"]; return; }
        [ids addObject:identifier]; [paths addObject:[NSIndexPath indexPathForItem:(NSInteger)index inSection:0]];
    }
    if (!DyyinWrite(self.dataController, @"dataSource", [models mutableCopy])) { [self stop:@"当前版本无法准备取消操作，已停止后续处理"]; return; }
    uint64_t ticket = DyyinListClearIssue(&_state), generation = _state.generation;
    if (!ticket) return;
    DyyinListClearReceiptV103 *receipt = [DyyinListClearReceiptV103 new]; receipt.kind = self.kind; receipt.expectedIDs = ids; self.receipt = receipt;
    __weak typeof(self) weakSelf = self;
    receipt.current = ^BOOL {
        DyyinListClearJobV103 *job = weakSelf;
        return job && DyyinListClearIsCurrent(&job->_state, generation, ticket) && [job current];
    };
    self.requestStartedAt = CACurrentMediaTime(); self.timeoutAt = self.requestStartedAt + 30;
    [self updateProgress];
    void (^completion)(BOOL) = ^(__unused BOOL nativeSuccess) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinListClearJobV103 *job = weakSelf;
            if (!job || !DyyinListClearIsCurrent(&job->_state, generation, ticket) ||
                ![job current] || !DyyinListClearConsume(&job->_state, generation, ticket)) return;
            job.pauseReason = nil;
            BOOL verified = receipt.intercepted && receipt.received && receipt.verified;
            DyyinListClearDecision result = DyyinListClearBatchResult(&job->_state, count, receipt.failedIDs.count, verified);
            receipt.current = nil;
            if (result == DyyinListClearInvalid) {
                [job finish:receipt.failureReason ?: @"本批结果未能确认，已停止" success:NO uncertain:receipt.submitted]; return;
            }
            if (result == DyyinListClearPartial) {
                [job finish:[NSString stringWithFormat:@"本批 %lu 项未能取消，已停止", (unsigned long)receipt.failedIDs.count] success:NO uncertain:NO]; return;
            }
            [job updateProgress];
            if (result == DyyinListClearComplete) {
                NSString *message = [NSString stringWithFormat:@"已取消%@ %lu 项%@", DyyinListClearName(job.kind), (unsigned long)job->_state.confirmed,
                    job.hasUnavailableItems ? @"\n部分条目需手动核对" : @""];
                [job finish:message success:YES uncertain:NO]; return;
            }
            job.receipt = nil;
            job.nextStepAt = CACurrentMediaTime() + DyyinListClearDelay(YES,job->_state.confirmed,job.slowed);
        });
    };
    NSMutableDictionary *threadState = NSThread.currentThread.threadDictionary;
    id previous = threadState[DyyinListClearScopeKey]; threadState[DyyinListClearScopeKey] = receipt;
    @try {
        ((void (*)(id, SEL, id, id))objc_msgSend)(self.dataController, NSSelectorFromString(@"removeItemsAtIndexPaths:completion:"), paths, completion);
    } @catch (__unused NSException *exception) { [self stop:@"取消操作未能正常完成，已停止后续处理"]; }
    @finally {
        if (previous) threadState[DyyinListClearScopeKey] = previous; else [threadState removeObjectForKey:DyyinListClearScopeKey];
    }
    if (_state.active && _state.generation == generation) {
        if (!receipt.intercepted) [self finish:@"未捕获本批请求，已停止" success:NO uncertain:YES];
        else if (!receipt.submitted && receipt.failureReason.length) [self stop:receipt.failureReason];
    }
}
- (void)startKind:(DyyinListKind)kind user:(id)user owner:(UIViewController *)owner mergedContainer:(UIViewController *)mergedContainer {
    if (_state.active || !DyyinListAcquire(self)) { DyyinToast(@"已有清理任务正在进行，请先完成或停止"); return; }
    self.kind = kind; self.account = DyyinCurrentAccountID(); self.user = user; self.owner = owner;
    self.mergedContainer = mergedContainer;
    self.classificationReady=!self.collectionSelection || self.collectionScope!=DyyinListCollectionUnclassified || !self.folders.count;
    self.classifiedIDs=self.collectionSelection && self.collectionScope==DyyinListCollectionUnclassified ? [NSMutableSet new] : nil;
    self.hasUnavailableItems = NO; self.toastToken = NSUUID.UUID.UUIDString; self.taskID=self.toastToken; self.progressMessage=nil;
    self.pauseReason = nil; self.readCheckpoint = nil; self.readRetryCount=0; self.slowed = NO; self.verificationVisible = NO;
    self.nextFirst = YES; self.nextStepAt = CACurrentMediaTime();
    if (!self.readLimit) self.readLimit = DYYIN_LIST_CLEAR_DEFAULT_ITEMS;
    DyyinListClearBegin(&_state); [self updateProgressBeginning:YES];
    if (![self current] || (!self.fromSettings && (!DyyinListClearOwnProfile(owner,self.account,NULL) || !DyyinListClearProfileVisible(owner))) || ![DyyinIdentifier(DyyinRead(user, @"userID")) isEqualToString:self.account]) { [self stop:@"账号资料已变化，请返回自己的主页重试"]; return; }
    if ((kind == DyyinListRecommendations && !DyyinListClearPostReady) || (kind != DyyinListRecommendations && !DyyinListClearGetReady)) {
        [self stop:@"当前版本的结果校验接口不可用，尚未执行取消"]; return;
    }
    NSString *className = @[@"AWEFamiliarRecommendWorkDataController", @"AWEFavoriteAwemeDataController", @"AWEUserLikesDataManager"][kind];
    Class cls = NSClassFromString(className);
    @try {
        if (kind == DyyinListRecommendations) {
            NSString *secID = DyyinIdentifier(DyyinRead(user, @"secUserID"));
            if (!secID.length || ![cls instancesRespondToSelector:@selector(initWithSecUserID:)]) { [self stop:@"未能读取当前账号的完整资料，尚未执行取消"]; return; }
            self.dataController = [[cls alloc] initWithSecUserID:secID];
        } else if (kind == DyyinListLikes) {
            if (![cls instancesRespondToSelector:@selector(initWithUserID:)]) { [self stop:@"当前版本的喜欢列表接口不可用"]; return; }
            self.dataController = [[cls alloc] initWithUserID:self.account];
        } else { self.dataController = [[cls alloc] init]; }
    } @catch (__unused NSException *exception) { [self stop:@"列表准备失败，尚未执行取消"]; return; }
    BOOL configured = kind == DyyinListCollections ? DyyinWrite(self.dataController, @"user", user) : DyyinWrite(self.dataController, @"isCurrentUser", @YES);
    if (!configured || !DyyinListClearObjectArguments(self.dataController, NSSelectorFromString(@"removeItemsAtIndexPaths:completion:"), 4)) {
        [self stop:@"当前版本的批量取消接口不可用，尚未执行取消"]; return;
    }
    if (![self prepareFolderReader]) return;
    self.snapshot = [NSMutableArray array]; self.seenIDs = [NSMutableSet set]; self.seenCursors = [NSMutableSet set];
    __weak typeof(self) weakSelf = self;
    self.monitor = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *timer) { [weakSelf tick]; }];
    [NSRunLoop.mainRunLoop addTimer:self.monitor forMode:NSRunLoopCommonModes];
    [self tick];
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    return DyyinBool(DyyinListClearEnabledKey) && DyyinListClearTargetForView(gesture.view, NULL, NULL, NULL, NULL);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }
- (void)confirmKind:(DyyinListKind)kind user:(id)user owner:(UIViewController *)owner merged:(UIViewController *)merged limit:(NSUInteger)limit {
    if (!owner || owner.presentedViewController || _state.active) return;
    NSString *name = DyyinListClearName(kind), *account = DyyinCurrentAccountID();
    BOOL settings=self.fromSettings; id folder=self.folder;
    NSString *scope = limit == DYYIN_LIST_CLEAR_MAX_ITEMS ? @"全部可读取作品（最多30000项）" : [NSString stringWithFormat:@"列表前 %lu 项可读取作品",(unsigned long)limit];
    NSString *message = [NSString stringWithFormat:@"将读取%@，然后取消对应%@。不会删除作品，无法一键撤销。%@\n\n按抖音返回的列表顺序读取，通常为最近记录在前；倒序只改变本次已读取范围内的清理顺序，不代表全列表最旧记录。\n\n可返回首页正常浏览。遇到验证时保留进度，请完成官方验证；退到后台、切换账号或关闭功能会停止。",scope,name,kind == DyyinListCollections ? @"仅处理作品收藏。" : @""];
    if (self.folder) message=[NSString stringWithFormat:@"收藏夹：%@\n将取消该夹内选定作品的收藏，作品也会从其他收藏位置移除；收藏夹本身保留。\n\n%@",DyyinRead(self.folder,@"favoriteFolderName") ?: @"未命名",message];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"确认清理%@",name] message:message preferredStyle:UIAlertControllerStyleAlert];
    __weak UIViewController *weakOwner = owner, *weakMerged = merged;
    __weak UIAlertController *weakConfirmation=alert;
    for (NSNumber *reverse in @[@NO,@YES]) {
        [alert addAction:[UIAlertAction actionWithTitle:reverse.boolValue ? @"倒序清理已读取范围" : @"按列表顺序清理" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
            [weakConfirmation dismissViewControllerAnimated:YES completion:^{
                if (!DyyinBool(DyyinListClearEnabledKey) || ![account isEqual:DyyinCurrentAccountID()] || (!settings && !DyyinListClearOwnProfile(weakOwner,account,NULL)) || self->_state.active) { DyyinToast(@"账号或任务已变化，请重新操作"); return; }
                self.fromSettings=settings; self.folder=folder; self.collectionSelection=NO; self.folders=nil; self.selectedFolderIDs=nil; self.collectionScope=folder ? DyyinListCollectionFolders : DyyinListCollectionAll;
                self.readLimit = limit; self.reverseOrder = reverse.boolValue;
                [self startKind:kind user:user owner:weakOwner mergedContainer:weakMerged];
            }];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"暂不操作" style:UIAlertActionStyleCancel handler:nil]];
    DyyinStyleController(alert); alert.view.tintColor = DyyinAccent(); [owner presentViewController:alert animated:YES completion:nil];
}
- (void)longPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan || !DyyinBool(DyyinListClearEnabledKey)) return;
    UIViewController *owner = nil, *mergedContainer = nil; id user = nil; DyyinListKind kind;
    if (!DyyinListClearTargetForView(gesture.view, &owner, &kind, &user, &mergedContainer)) return;
    [self chooseKind:kind user:user owner:owner merged:mergedContainer settings:NO folder:nil];
}
- (void)chooseKind:(DyyinListKind)kind user:(id)user owner:(UIViewController *)owner merged:(UIViewController *)mergedContainer settings:(BOOL)settings folder:(id)folder {
    if (_state.active) { [self showTaskFrom:owner]; return; }
    if (!owner || owner.presentedViewController || ![DyyinListID(DyyinRead(user,@"userID")) isEqual:DyyinCurrentAccountID()]) { DyyinToast(@"请先登录当前账号并刷新账号资料"); return; }
    NSString *account=DyyinCurrentAccountID();
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"本次读取多少%@？",DyyinListClearName(kind)]
        message:@"建议分批处理，默认200项。输入1–30000，或选择全部；先读取所选范围，再进行清理。减少单次读取量可减少连续请求，平台仍可能要求验证。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.text = @"200"; field.placeholder = @"本次读取数量"; field.keyboardType = UIKeyboardTypeNumberPad; field.accessibilityLabel = @"本次读取数量"; }];
    __weak UIAlertController *weakAlert = alert; __weak UIViewController *weakOwner = owner, *weakMerged = mergedContainer;
    void (^choose)(NSUInteger) = ^(NSUInteger count) {
        [weakAlert dismissViewControllerAnimated:YES completion:^{
            if (![account isEqual:DyyinCurrentAccountID()] || self->_state.active) return;
            self.fromSettings=settings; self.folder=folder;
            if (settings) DyyinSet(DyyinListClearEnabledKey,@YES);
            [self confirmKind:kind user:user owner:weakOwner merged:weakMerged limit:count];
        }];
    };
    [alert addAction:[UIAlertAction actionWithTitle:@"读取指定数量" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *text = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        size_t count = 0;
        if (!DyyinListClearParseLimit(text.UTF8String,&count)) { DyyinToast(@"请输入1–30000之间的整数"); return; }
        choose(count);
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"全部" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { choose(DYYIN_LIST_CLEAR_MAX_ITEMS); }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    DyyinStyleController(alert); alert.view.tintColor = DyyinAccent(); [owner presentViewController:alert animated:YES completion:nil];
}
- (NSDictionary *)collectionState {
    DyyinListClearJobV103 *job=self;
    if (job.kind!=DyyinListCollections || !job.taskID.length || ![job.account isEqual:DyyinCurrentAccountID()]) return nil;
    return @{@"active":@(job.active), @"taskID":job.taskID, @"account":job.account,
        @"message":job.progressMessage ?: @"", @"total":@(job.collectionSelection && job.collectionScope==DyyinListCollectionUnclassified && !job.classificationReady ? 0 : job->_state.total), @"confirmed":@(job->_state.confirmed),
        @"removing":@(job->_state.removing), @"waiting":@(job->_state.waiting), @"paused":@(job.pauseReason.length>0),
        @"folders":job.folders ?: @[], @"folderIDs":job.selectedFolderIDs ?: @[], @"allWorks":@(job.collectionScope==DyyinListCollectionAll), @"unclassified":@(job.collectionScope==DyyinListCollectionUnclassified)};
}
@end

NSDictionary *DyyinListCollectionTaskState(void) { return [DyyinListClearJobV103.shared collectionState]; }
BOOL DyyinListStartCollectionClear(NSArray *folders, DyyinListCollectionScope scope, UIViewController *source) {
    DyyinListClearJobV103 *job=DyyinListClearJobV103.shared; NSString *account=DyyinCurrentAccountID(); id user=DyyinListCurrentUser();
    if (!source || !account.length || !user) { DyyinToast(@"账号资料已变化，请重新进入"); return NO; }
    if (![folders isKindOfClass:NSArray.class] || folders.count>2000 || scope>DyyinListCollectionFolders || (scope==DyyinListCollectionFolders && !folders.count)) return NO;
    NSMutableArray *scopes=[NSMutableArray new], *ids=[NSMutableArray new];
    if (scope!=DyyinListCollectionAll) for (id folder in folders) {
        id countValue=DyyinRead(folder,@"totalItemsNumber"); BOOL countKnown=[countValue isKindOfClass:NSNumber.class];
        int64_t itemCount=countKnown ? [countValue longLongValue] : 0;
        if (!countKnown && [countValue isKindOfClass:NSString.class] && [[countValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] isEqual:@"0"]) { countKnown=YES; itemCount=0; }
        if (scope==DyyinListCollectionUnclassified && DyyinListClearSkipEmptyFolder(countKnown,itemCount)) continue;
        NSString *fid=DyyinListID(DyyinRead(folder,@"favoriteFolderID")), *author=DyyinListID(DyyinRead(folder,@"authorID"));
        if (!fid || (author && ![author isEqual:account])) { DyyinToast(@"收藏夹信息已变化，请重新读取"); return NO; }
        if ([ids containsObject:fid]) continue;
        id name=DyyinRead(folder,@"favoriteFolderName");
        [ids addObject:fid]; NSMutableDictionary *info=[@{@"favoriteFolderID":[NSDecimalNumber decimalNumberWithString:fid],
            @"favoriteFolderName":[name isKindOfClass:NSString.class] ? name : @"未命名收藏夹"} mutableCopy];
        id privacy=DyyinRead(folder,@"isSecret"), count=DyyinRead(folder,@"totalItemsNumber");
        if ([privacy isKindOfClass:NSNumber.class]) info[@"isSecret"]=privacy;
        if ([count isKindOfClass:NSNumber.class] || [count isKindOfClass:NSString.class]) info[@"totalItemsNumber"]=count;
        [scopes addObject:info];
    }
    if (job.active || !DyyinListAcquire(job)) { DyyinToast(@"已有清理任务正在进行，请先完成或停止"); return NO; }
    DyyinSet(DyyinListClearEnabledKey,@YES);
    job.fromSettings=YES; job.collectionSelection=YES; job.collectionScope=scope; job.folders=scopes; job.selectedFolderIDs=scope==DyyinListCollectionFolders ? ids : @[];
    job.folderIndex=0; job.folder=scopes.firstObject; job.readLimit=DYYIN_LIST_CLEAR_MAX_ITEMS; job.reverseOrder=NO;
    [job startKind:DyyinListCollections user:user owner:source mergedContainer:nil]; return job.active;
}
void DyyinListShowClearTask(UIViewController *source) { [DyyinListClearJobV103.shared showTaskFrom:source]; }
void DyyinListStopCollectionClear(void) {
    DyyinListClearJobV103 *job=DyyinListClearJobV103.shared;
    if (job.active && job.kind==DyyinListCollections) [job stop:@"已停止后续收藏清理"];
}

@interface DyyinListClearSettingsViewControllerV103 : UITableViewController
@end
@implementation DyyinListClearSettingsViewControllerV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"列表清理"; self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 72;
    self.tableView.sectionHeaderHeight = UITableViewAutomaticDimension; self.tableView.sectionFooterHeight = UITableViewAutomaticDimension;
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 20, 0, 20);
    if (DyyinOSAtLeast(15)) self.tableView.sectionHeaderTopPadding = 6;
    if (self.navigationController.viewControllers.firstObject == self)
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"返回" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:DyyinPreferencesChangedNotification object:nil]; [self refresh];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)close { [self.navigationController dismissViewControllerAnimated:YES completion:nil]; }
- (void)refresh { DyyinStyleController(self); self.tableView.backgroundColor = DyyinBackground(); [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 0 ? 2 : section == 1 ? 3 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return section == 0 ? @"清理设置" : section == 1 ? @"作品清理" : @"关注管理"; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"长按本人主页的“推荐”“收藏”“喜欢”，或“喜欢”里的“点赞”“推荐”小标题。可输入本次读取数量或选择全部，默认200项；先读完所选范围再清理。普通点击保持原用法。";
    if (section==2) return @"进入全屏关注列表后搜索、筛选和选择。“特别关注”包含抖音及抖音功能优化名单，默认保护；也可排除互关、密友及有备注用户。手动排除按账号保留，确认后才取消关注。";
    return @"会实际取消当前账号的推荐、作品收藏或喜欢，无法一键撤销；不删除作品。失效、不可见作品及音乐、商品等非作品收藏需手动处理。\n\n按官方列表顺序读取，可选择倒序清理已读取范围；倒序不等于选中全列表最旧作品。全部最多读取30000项，建议分批。\n\n可返回首页正常浏览，保持抖音前台。遇到官方验证先完成验证；请求仍在等待时保留进度，读取报错后可从当前任务继续。未知清理结果不会重复提交。切账号、退后台或关闭功能会停止。无法保证平台不弹验证。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = DyyinCardBackground(); cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12]; cell.detailTextLabel.textColor = UIColor.secondaryLabelColor; cell.detailTextLabel.numberOfLines = 0;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (path.section == 0 && path.row == 1) {
        cell.textLabel.text = @"当前清理任务"; cell.detailTextLabel.text = DyyinListClearJobV103.shared.active ? @"查看进度、继续暂停的读取或停止任务" : DyyinFollowClearActive() ? @"关注清理进行中，点击查看" : @"当前没有进行中的任务";
        cell.imageView.image = DyyinMenuIcon(@"list.bullet.rectangle"); cell.imageView.tintColor = DyyinAccent();
        cell.selectionStyle = UITableViewCellSelectionStyleDefault; cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (path.section == 0) {
        cell.textLabel.text = @"启用列表清理"; cell.detailTextLabel.text = @"支持设置页和主页长按入口，关闭会停止当前清理";
        cell.imageView.image = DyyinMenuIcon(@"hand.tap"); cell.imageView.tintColor = DyyinAccent();
        UISwitch *toggle = [UISwitch new]; toggle.on = DyyinBool(DyyinListClearEnabledKey); toggle.onTintColor = DyyinAccent();
        toggle.accessibilityLabel = cell.textLabel.text; [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = toggle;
    } else {
        cell.textLabel.text = path.section==2 ? @"清理关注用户" : @[@"清理推荐", @"清理收藏作品", @"清理喜欢"][path.row];
        cell.detailTextLabel.text = path.section==2 ? @"全屏列表 · 搜索筛选 · 排除互关 · 选择后清理" : @[@"直接选择读取数量，再清理作品推荐", @"多选收藏夹、全选文件夹或全部作品收藏", @"直接选择读取数量，再取消作品点赞"][path.row];
        cell.imageView.image = DyyinMenuIcon(path.section==2 ? @"person.2" : @[@"arrowshape.turn.up.right", @"bookmark", @"heart"][path.row]); cell.imageView.tintColor = DyyinAccent();
        cell.selectionStyle=UITableViewCellSelectionStyleDefault; cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section==2) { DyyinPresentController(self,DyyinFollowClearController()); return; }
    if (indexPath.section==1) {
        if (DyyinListClearJobV103.shared.active && (indexPath.row!=DyyinListCollections || DyyinListClearJobV103.shared.kind!=DyyinListCollections)) { [DyyinListClearJobV103.shared showTaskFrom:self]; return; }
        id user=DyyinListCurrentUser();
        if (!user) { DyyinToast(@"当前账号资料未就绪，请先回到主页刷新"); return; }
        if (indexPath.row==DyyinListCollections) {
            DyyinPresentController(self,DyyinListFoldersController());
        } else [DyyinListClearJobV103.shared chooseKind:(DyyinListKind)indexPath.row user:user owner:self merged:nil settings:YES folder:nil];
        return;
    }
    if (indexPath.section == 0 && indexPath.row == 1) {
        if (DyyinListClearJobV103.shared.active) [DyyinListClearJobV103.shared showTaskFrom:self];
        else if (DyyinFollowClearActive()) DyyinPresentController(self,DyyinFollowClearController());
        else DyyinToast(@"当前没有进行中的清理任务");
    }
}
- (void)toggle:(UISwitch *)toggle { DyyinSet(DyyinListClearEnabledKey, @(toggle.on)); if (!toggle.on) DyyinFollowClearStop(); }
@end

static void (*DyyinListClearOriginalRefresh)(id, SEL, id);
static void (*DyyinListClearOriginalTitle)(id, SEL, id, UIControlState);
static void (*DyyinListClearOriginalReload)(id, SEL);
static void DyyinListClearAttach(id cell) {
    if (![cell isKindOfClass:UIView.class]) return;
    if (objc_getAssociatedObject(cell, &DyyinListClearGestureKey)) return;
    UILongPressGestureRecognizer *gesture = [[UILongPressGestureRecognizer alloc] initWithTarget:DyyinListClearJobV103.shared action:@selector(longPress:)];
    gesture.minimumPressDuration = .65; gesture.allowableMovement = 12; gesture.cancelsTouchesInView = NO; gesture.delegate = DyyinListClearJobV103.shared;
    gesture.delaysTouchesBegan = NO; gesture.delaysTouchesEnded = NO;
    [(UIView *)cell addGestureRecognizer:gesture]; objc_setAssociatedObject(cell, &DyyinListClearGestureKey, gesture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void DyyinListClearRefresh(id cell, SEL command, id config) {
    DyyinListClearOriginalRefresh(cell, command, config);
    DyyinListClearAttach(cell);
}
static void DyyinListClearTitle(id item, SEL command, id title, UIControlState state) {
    DyyinListClearOriginalTitle(item, command, title, state);
    DyyinListClearAttach(item);
}
static void DyyinListClearReload(id segment, SEL command) {
    DyyinListClearOriginalReload(segment, command);
    NSArray *items = DyyinRead(segment, @"itemViews");
    if (![items isKindOfClass:NSArray.class] || items.count > 64) return;
    for (id item in items) if (DyyinListClearHostClass(item, @"AWERLSegmentItemView")) DyyinListClearAttach(item);
}
static BOOL DyyinListClearInstallNetwork(Class cls, SEL selector, IMP replacement, IMP *original) {
    Method method = class_getClassMethod(cls, selector); if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 6 || signature.methodReturnType[0] != '@' ||
        [signature getArgumentTypeAtIndex:2][0] != '@' || [signature getArgumentTypeAtIndex:3][0] != '@' ||
        [signature getArgumentTypeAtIndex:4][0] != '#' || [signature getArgumentTypeAtIndex:5][0] != '@') return NO;
    return DyyinHook(object_getClass(cls), selector, replacement, original);
}
void DyyinInstallListClear(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallListClear(); }); return; }
    (void)DyyinListClearJobV103.shared; DyyinInstallListNative();
    Class service = NSClassFromString(@"AWENetworkService");
    if (!DyyinListClearGetReady)
        DyyinListClearGetReady = DyyinListClearInstallNetwork(service, NSSelectorFromString(@"getWithURLString:params:modelClass:completion:"), (IMP)DyyinListClearGet, (IMP *)&DyyinListClearOriginalGet);
    if (!DyyinListClearPostReady)
        DyyinListClearPostReady = DyyinListClearInstallNetwork(service, NSSelectorFromString(@"postWithURLString:params:modelClass:completion:"), (IMP)DyyinListClearPost, (IMP *)&DyyinListClearOriginalPost);
    if (!DyyinListClearCellReady) {
        Class cellClass = NSClassFromString(@"AWEProfileBaseHeaderSegmentCell"); SEL refresh = NSSelectorFromString(@"refreshWithConfig:");
        Method method = class_getInstanceMethod(cellClass, refresh);
        if (method) {
            NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
            if (signature.numberOfArguments == 3 && signature.methodReturnType[0] == 'v' && [signature getArgumentTypeAtIndex:2][0] == '@')
                DyyinListClearCellReady = DyyinHook(cellClass, refresh, (IMP)DyyinListClearRefresh, (IMP *)&DyyinListClearOriginalRefresh);
        }
    }
    if (!DyyinListClearLegacyReady) {
        Class legacyClass = NSClassFromString(@"AWERLSegmentItemView"); SEL titleSelector = @selector(setTitle:forState:);
        Method titleMethod = class_getInstanceMethod(legacyClass, titleSelector);
        if (titleMethod) {
            NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(titleMethod)];
            if (signature.numberOfArguments == 4 && signature.methodReturnType[0] == 'v' &&
                [signature getArgumentTypeAtIndex:2][0] == '@' && [signature getArgumentTypeAtIndex:3][0] == 'Q')
                DyyinListClearLegacyReady = DyyinHook(legacyClass, titleSelector, (IMP)DyyinListClearTitle, (IMP *)&DyyinListClearOriginalTitle);
        }
    }
    if (!DyyinListClearReloadReady) {
        Class segmentClass = NSClassFromString(@"AWERLSegmentView"); SEL reload = NSSelectorFromString(@"__reloadData");
        Method method = class_getInstanceMethod(segmentClass, reload);
        if (method) {
            NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
            if (signature.numberOfArguments == 2 && signature.methodReturnType[0] == 'v')
                DyyinListClearReloadReady = DyyinHook(segmentClass, reload, (IMP)DyyinListClearReload, (IMP *)&DyyinListClearOriginalReload);
        }
    }
    DyyinRecordHook(@"列表清理 · 主页长按", DyyinListClearCellReady);
    DyyinRecordHook(@"列表清理 · 另一主页布局", DyyinListClearLegacyReady);
    DyyinRecordHook(@"列表清理 · 主标签刷新", DyyinListClearReloadReady);
    DyyinRecordHook(@"列表清理 · 喜欢与收藏回执", DyyinListClearGetReady);
    DyyinRecordHook(@"列表清理 · 推荐回执", DyyinListClearPostReady);
}
UIViewController *DyyinListClearSettingsController(void) { return [DyyinListClearSettingsViewControllerV103 new]; }
void DyyinResetListClear(void) {
    DyyinSet(DyyinListClearEnabledKey, @NO); DyyinFollowClearStop();
    [DyyinListClearJobV103.shared stop:@"已恢复默认设置，后续操作已停止"];
}
