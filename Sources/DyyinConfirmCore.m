// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinConfirmCore.h"
#import "DyyinConfirmPrompt.h"
#import "DyyinCommentBridge.h"
#import <objc/runtime.h>
#import <objc/message.h>

NSString *const DyyinConfirmLikeEnabledKey = @"confirm.like";
NSString *const DyyinConfirmFavoriteEnabledKey = @"confirm.favorite";
NSString *const DyyinConfirmFollowEnabledKey = @"confirm.follow";
NSString *const DyyinConfirmCommentLikeEnabledKey = @"confirm.commentLike";
NSString *const DyyinConfirmCommentDislikeEnabledKey = @"confirm.commentDislike";
NSNotificationName const DyyinConfirmThemeDidChangeNotification = @"DyyinConfirmThemeDidChange";

static __thread NSUInteger DyyinConfirmReplayDepth[DyyinConfirmActionCount];
static __thread DyyinConfirmIntent DyyinConfirmReplayIntent[DyyinConfirmActionCount];

void DyyinConfirmEnsureDefaults(void) {
    [DyyinPreferences() registerDefaults:@{
        DyyinConfirmLikeEnabledKey: @NO, DyyinConfirmFavoriteEnabledKey: @NO, DyyinConfirmFollowEnabledKey: @NO,
        DyyinConfirmCommentLikeEnabledKey: @NO, DyyinConfirmCommentDislikeEnabledKey: @NO
    }];
}

BOOL DyyinConfirmEnabled(DyyinConfirmActionType action) {
    NSString *key;
    switch (action) {
        case DyyinConfirmActionLike: key = DyyinConfirmLikeEnabledKey; break;
        case DyyinConfirmActionFavorite: key = DyyinConfirmFavoriteEnabledKey; break;
        case DyyinConfirmActionFollow: key = DyyinConfirmFollowEnabledKey; break;
        case DyyinConfirmActionCommentLike: key = DyyinConfirmCommentLikeEnabledKey; break;
        case DyyinConfirmActionCommentDislike: key = DyyinConfirmCommentDislikeEnabledKey; break;
        default: return NO;
    }
    return [DyyinPreferences() boolForKey:key];
}

BOOL DyyinConfirmIsReplaying(DyyinConfirmActionType action) {
    return action < DyyinConfirmActionCount && DyyinConfirmReplayDepth[action] > 0;
}

id DyyinConfirmRead(id object, NSString *key) {
    if (!object || ![object respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try {
        return [object valueForKey:key];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

UIWindow *DyyinConfirmActiveWindow(void) { return DyyinActiveWindow(); }
UIColor *DyyinConfirmAccent(DyyinConfirmActionType action) { return DyyinAccent(); }
UIUserInterfaceStyle DyyinConfirmUserInterfaceStyle(void) { return DyyinInterfaceStyle(); }
static NSString *DyyinConfirmString(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return nil;
}

static BOOL DyyinConfirmIsCommentAction(DyyinConfirmActionType action) {
    return action == DyyinConfirmActionCommentLike || action == DyyinConfirmActionCommentDislike;
}

static UIView *DyyinConfirmSourceView(id owner) {
    if ([owner isKindOfClass:UIView.class]) return owner;
    id view = DyyinConfirmRead(owner, @"view");
    if ([view isKindOfClass:UIView.class]) return view;
    for (NSUInteger i = 0; owner && i < 16; i++) {
        view = DyyinConfirmRead(DyyinConfirmRead(owner, @"rl_cachedVirtualView"), @"renderedView");
        if ([view isKindOfClass:UIView.class]) return view;
        view = DyyinConfirmRead(DyyinConfirmRead(owner, @"delegate"), @"mountedView");
        if ([view isKindOfClass:UIView.class]) return view;
        owner = DyyinConfirmRead(owner, @"rl_superComponent");
    }
    return nil;
}

static id DyyinConfirmFindModel(id root, DyyinConfirmActionType action, NSUInteger depth, NSHashTable *visited) {
    if (!root || depth > 4 || [visited containsObject:root]) return nil;
    [visited addObject:root];
    if (action == DyyinConfirmActionFollow) {
        Class profileCell = NSClassFromString(@"AWEProfileHeaderFollowAreaCell");
        if (profileCell && [root isKindOfClass:profileCell]) {
            id context = DyyinConfirmRead(root, @"context");
            return DyyinConfirmRead(context, @"userModel") ?: DyyinConfirmRead(DyyinConfirmRead(root, @"relationView"), @"userModel") ?: context;
        }
        id userModel = DyyinConfirmRead(root, @"userModel");
        if (userModel && (DyyinConfirmRead(userModel, @"userID") || DyyinConfirmRead(userModel, @"userId") ||
                          DyyinConfirmRead(userModel, @"secUserID") || DyyinConfirmRead(userModel, @"uid"))) {
            return userModel;
        }
        if (DyyinConfirmRead(root, @"userID") || DyyinConfirmRead(root, @"userIDStr") || DyyinConfirmRead(root, @"userId") ||
            DyyinConfirmRead(root, @"secUserID") || DyyinConfirmRead(root, @"secUserId") || DyyinConfirmRead(root, @"uid")) return root;
    } else if (DyyinConfirmIsCommentAction(action)) {
        if (DyyinConfirmRead(root, @"commentID")) return root;
    } else if (DyyinConfirmRead(root, @"userDigged") || DyyinConfirmRead(root, @"userFavorited") || DyyinConfirmRead(root, @"isCollected") ||
               DyyinConfirmRead(root, @"commentID") || DyyinConfirmRead(root, @"roomID")) {
        return root;
    }
    NSArray *keys = action == DyyinConfirmActionFollow ?
        @[@"userModel", @"followContext", @"headerContext", @"context", @"relationView",
          @"currentOwner", @"currentUser", @"user", @"userProfile", @"viewModel", @"store",
          @"realShowAuthor", @"author", @"owner", @"model", @"aweme", @"awemeModel", @"room", @"data"] :
        DyyinConfirmIsCommentAction(action) ?
        @[@"commentModel", @"comment", @"detailModel", @"model", @"viewModel", @"cellModel", @"data", @"context"] :
        @[@"aweme", @"awemeModel", @"model", @"viewModel", @"interactor", @"context",
          @"cellModel", @"room", @"store", @"data", @"comment"];
    for (NSString *key in keys) {
        id model = DyyinConfirmFindModel(DyyinConfirmRead(root, key), action, depth + 1, visited);
        if (model) return model;
    }
    return nil;
}

static id DyyinConfirmModel(id root, DyyinConfirmActionType action) {
    id bound = DyyinConfirmIsCommentAction(action) ? DyyinCommentBoundModel(root) : nil;
    if (bound) return bound;
    id model = DyyinConfirmFindModel(root, action, 0, [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality]);
    if (model) return model;
    if (DyyinConfirmIsCommentAction(action)) {
        id component = root;
        for (NSUInteger i = 0; component && i < 16; i++) {
            UIView *view = DyyinConfirmSourceView(component);
            for (NSUInteger j = 0; view && j < 24; j++, view = view.superview) {
                model = DyyinConfirmFindModel(view, action, 0, [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality]);
                if (model) return model;
                if ([view isKindOfClass:UITableViewCell.class] || [view isKindOfClass:UICollectionViewCell.class]) break;
            }
            component = DyyinConfirmRead(component, @"rl_superComponent");
        }
    }
    UIResponder *responder = DyyinConfirmIsCommentAction(action) ? DyyinConfirmSourceView(root) : nil;
    if (!responder && [root isKindOfClass:UIResponder.class]) responder = [root nextResponder];
    for (NSUInteger i = 0; responder && i < 24; i++, responder = responder.nextResponder) {
        model = DyyinConfirmFindModel(responder, action, 0, [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality]);
        if (model) return model;
    }
    return nil;
}

static NSString *DyyinConfirmIdentity(id model) {
    for (NSString *key in @[@"commentID", @"userID", @"userIDStr", @"userId", @"secUserID", @"secUserId", @"uid", @"itemID", @"roomID", @"aid"]) {
        NSString *value = DyyinConfirmString(DyyinConfirmRead(model, key));
        if (value.length) return [key stringByAppendingFormat:@":%@", value];
    }
    if ([model isKindOfClass:NSString.class] || [model isKindOfClass:NSNumber.class]) return DyyinConfirmString(model);
    return model ? [NSString stringWithFormat:@"%p", model] : nil;
}

static NSNumber *DyyinConfirmFollowState(long long status) {
    switch (status) {
        case 0: return @NO;
        case 1: case 2: case 4: return @YES;
        default: return nil;
    }
}

static NSNumber *DyyinConfirmState(id model, DyyinConfirmActionType action) {
    if (action == DyyinConfirmActionFollow) {
        id shouldFollow = DyyinConfirmRead(model, @"shouldFollowWhenTappedFollowButton");
        if ([shouldFollow isKindOfClass:NSNumber.class]) return @(![shouldFollow boolValue]);
        id following = DyyinConfirmRead(model, @"following");
        if ([following isKindOfClass:NSNumber.class]) return @([following boolValue]);
        id followInfo = DyyinConfirmRead(model, @"followInfo");
        id status = DyyinConfirmRead(model, @"followStatus") ?: DyyinConfirmRead(followInfo, @"followStatus");
        if ([status isKindOfClass:NSNumber.class]) {
            return DyyinConfirmFollowState([status longLongValue]);
        }
        return nil;
    }
    NSArray *keys = action == DyyinConfirmActionCommentDislike ? @[@"userBuried"] :
                    action == DyyinConfirmActionCommentLike ? @[@"userDigged", @"isLiked", @"isDigged", @"liked"] :
                    action == DyyinConfirmActionLike ? @[@"userDigged", @"isLiked"] :
                    @[@"userFavorited", @"isCollected", @"collectStatus", @"isFavorite"];
    for (NSString *key in keys) {
        id value = DyyinConfirmRead(model, key);
        if ([value isKindOfClass:NSNumber.class]) return value;
    }
    return nil;
}

static NSNumber *DyyinConfirmActionState(id owner, id model, DyyinConfirmActionType action) {
    if (action == DyyinConfirmActionFollow) {
        Class component = NSClassFromString(@"AWEProfileFollowAreaFollowComponent");
        id context = DyyinConfirmRead(owner, @"headerContext");
        SEL effectiveStatus = NSSelectorFromString(@"effectiveFollowStatusWithHeaderContext:");
        Method method = class_getClassMethod(component, effectiveStatus);
        if (context && method && [owner isKindOfClass:component]) {
            NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
            if (signature.numberOfArguments == 3 && signature.methodReturnType[0] == 'q' &&
                [signature getArgumentTypeAtIndex:2][0] == '@') {
                NSNumber *state = DyyinConfirmFollowState(((long long (*)(id, SEL, id))objc_msgSend)(component, effectiveStatus, context));
                if (state) return state;
            }
        }
        NSNumber *visibleState = DyyinConfirmState(DyyinConfirmRead(owner, @"relationView"), action);
        if (visibleState) return visibleState;
        return DyyinConfirmState(model, action) ?: DyyinConfirmState(owner, action);
    }
    return DyyinConfirmState(model, action) ?: DyyinConfirmState(owner, action);
}

static BOOL DyyinConfirmEqual(id a, id b) { return a == b || [a isEqual:b]; }

@interface DyyinConfirmRequestTicketV103 : NSObject
@property(nonatomic) DyyinConfirmActionType action;
@property(nonatomic) DyyinConfirmIntent intent;
@property(nonatomic) NSTimeInterval deadline;
@property(nonatomic) BOOL consumed;
@property(nonatomic, copy) NSString *identity;
@end
@implementation DyyinConfirmRequestTicketV103
@end

static char DyyinConfirmTicketKey;
static void DyyinConfirmMarkRequest(id request, id owner, DyyinConfirmActionType action, DyyinConfirmIntent intent, BOOL replace) {
    if (!request) return;
    NSString *cls = NSStringFromClass([request class]);
    if (![@[@"AWEInteractionDiggConfig", @"AWEInteractionToggleFavoriteAwemeConfig", @"AWEUserRelationContext", @"IESLiveUserFollowModel"] containsObject:cls]) return;
    if (!replace && objc_getAssociatedObject(request, &DyyinConfirmTicketKey)) return;
    NSString *identity = DyyinConfirmIdentity(DyyinConfirmModel(request, action) ?: DyyinConfirmModel(owner, action));
    if (!identity) return;
    DyyinConfirmRequestTicketV103 *ticket = [DyyinConfirmRequestTicketV103 new];
    ticket.action = action;
    ticket.intent = intent;
    ticket.deadline = NSProcessInfo.processInfo.systemUptime + 30;
    ticket.identity = identity;
    objc_setAssociatedObject(request, &DyyinConfirmTicketKey, ticket, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DyyinConfirmRunApproved(DyyinConfirmActionType action, DyyinConfirmIntent intent,
                               dispatch_block_t operation, dispatch_block_t confirmedUnfollow) {
    BOOL unfollow = action == DyyinConfirmActionFollow && intent == DyyinConfirmIntentRemove;
    DyyinConfirmIntent previousIntent = DyyinConfirmReplayIntent[action];
    DyyinConfirmReplayDepth[action]++;
    DyyinConfirmReplayIntent[action] = intent;
    @try {
        if (unfollow && confirmedUnfollow) confirmedUnfollow();
        else operation();
    } @finally {
        DyyinConfirmReplayIntent[action] = previousIntent;
        DyyinConfirmReplayDepth[action]--;
    }
}

void DyyinConfirmGuard(DyyinConfirmActionType action, DyyinConfirmIntent intent, id owner, id subject,
                 dispatch_block_t operation, dispatch_block_t cancellation, dispatch_block_t confirmedUnfollow) {
    if (!operation) return;
    if (!DyyinConfirmEnabled(action)) {
        operation();
        return;
    }
    if (DyyinConfirmIsReplaying(action)) {
        DyyinConfirmIntent approvedIntent = intent == DyyinConfirmIntentToggle ? DyyinConfirmReplayIntent[action] : intent;
        DyyinConfirmMarkRequest(subject, owner, action, approvedIntent, NO);
        operation();
        return;
    }
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinConfirmGuard(action, intent, owner, subject, operation, cancellation, confirmedUnfollow);
        });
        return;
    }
    DyyinConfirmRequestTicketV103 *ticket = subject ? objc_getAssociatedObject(subject, &DyyinConfirmTicketKey) : nil;
    if (ticket && !ticket.consumed && ticket.action == action &&
        (action != DyyinConfirmActionFollow || ticket.intent == intent || intent == DyyinConfirmIntentToggle) &&
        ticket.deadline >= NSProcessInfo.processInfo.systemUptime &&
        DyyinConfirmEqual(ticket.identity, DyyinConfirmIdentity(DyyinConfirmModel(subject, action) ?: DyyinConfirmModel(owner, action)))) {
        ticket.consumed = YES;
        DyyinConfirmRunApproved(action, ticket.intent, operation, confirmedUnfollow);
        return;
    }
    id root = subject ?: owner;
    BOOL scalarSubject = [subject isKindOfClass:NSString.class] || [subject isKindOfClass:NSNumber.class];
    id model = scalarSubject ? subject : DyyinConfirmModel(root, action) ?: DyyinConfirmModel(owner, action);
    NSString *identity = DyyinConfirmIdentity(model);
    NSString *ownerIdentity = DyyinConfirmIdentity(DyyinConfirmModel(owner, action));
    NSNumber *state = DyyinConfirmActionState(owner, model, action);
    BOOL commentAction = DyyinConfirmIsCommentAction(action);
    if (commentAction && (!identity.length || (intent == DyyinConfirmIntentToggle && !state))) {
        if (cancellation) cancellation();
        DyyinRecordHook(@"评论赞踩状态", NO);
        NSLog(@"[dyyin] Comment binding unavailable: %@ (identity=%d, state=%d)", NSStringFromClass([owner class]), identity.length > 0, state != nil);
        DyyinToast(@"暂未读取到评论状态，请稍后重试");
        return;
    }
    if (commentAction) DyyinRecordHook(@"评论赞踩状态", YES);
    id binding = commentAction ? DyyinCommentBindingToken(owner) : nil;
    NSNumber *bindingVisible = binding ? DyyinCommentBindingVisible(owner) : nil;
    NSString *account = DyyinCurrentAccountID();
    DyyinConfirmActionType oppositeAction = action == DyyinConfirmActionCommentLike ? DyyinConfirmActionCommentDislike : DyyinConfirmActionCommentLike;
    NSNumber *oppositeState = commentAction ? DyyinConfirmState(model, oppositeAction) : nil;
    UIView *sourceView = DyyinConfirmSourceView(owner);
    UIWindow *sourceWindow = sourceView.window;
    DyyinConfirmIntent effectiveIntent = intent;
    if (intent == DyyinConfirmIntentToggle && state) {
        effectiveIntent = state.boolValue ? DyyinConfirmIntentRemove : DyyinConfirmIntentAdd;
    }
    NSString *name = action == DyyinConfirmActionFollow ?
        DyyinConfirmString(DyyinConfirmRead(model, @"nickname") ?: DyyinConfirmRead(model, @"nickName")) : nil;
    BOOL isComment = commentAction || DyyinConfirmRead(model, @"commentID") != nil;
    [DyyinConfirmPromptV103 presentForAction:action intent:effectiveIntent name:name isComment:isComment
                         decision:^(BOOL confirmed) {
        if (!confirmed) {
            if (cancellation) cancellation();
            return;
        }
        id current = scalarSubject ? subject : DyyinConfirmModel(root, action) ?: DyyinConfirmModel(owner, action);
        BOOL valid = UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
                     DyyinConfirmEqual(account, DyyinCurrentAccountID()) &&
                     (!binding || DyyinCommentBindingToken(owner) == binding) &&
                     (!bindingVisible.boolValue || [DyyinCommentBindingVisible(owner) boolValue]) &&
                     DyyinConfirmEqual(identity, DyyinConfirmIdentity(current)) &&
                     DyyinConfirmEqual(ownerIdentity, DyyinConfirmIdentity(DyyinConfirmModel(owner, action))) &&
                     DyyinConfirmEqual(state, DyyinConfirmActionState(owner, current, action)) &&
                     (!commentAction || DyyinConfirmEqual(oppositeState, DyyinConfirmState(current, oppositeAction))) &&
                     (!sourceWindow || (DyyinConfirmSourceView(owner) == sourceView && sourceView.window == sourceWindow));
        if (!valid) {
            if (cancellation) cancellation();
            [DyyinConfirmPromptV103 showStaleNotice];
            return;
        }
        DyyinConfirmMarkRequest(subject, owner, action, effectiveIntent, YES);
        DyyinConfirmRunApproved(action, effectiveIntent, operation, confirmedUnfollow);
    }];
}
