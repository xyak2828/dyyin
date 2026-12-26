// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCommentExpand.h"
#import "DyyinCommentExpandPolicy.h"
#import "DyyinCore.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

@interface DyyinCommentExpansionV103 : NSObject {
@public DyyinCommentExpandState state;
}
@end
@implementation DyyinCommentExpansionV103
@end

@interface DyyinCommentExpansionSessionV103 : NSObject
@property(nonatomic, strong) NSMutableDictionary<NSString *, DyyinCommentExpansionV103 *> *records;
@property(nonatomic) NSUInteger dispatchDepth;
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, weak) UICollectionView *list;
@property(nonatomic) BOOL busy, scanning, scanPending, suspended, closed;
@property(nonatomic) NSTimeInterval resumeAfter;
@end
@implementation DyyinCommentExpansionSessionV103
- (instancetype)init {
    if ((self = [super init])) _records = [NSMutableDictionary dictionary];
    return self;
}
@end

@interface DyyinCommentExpansionBindingV103 : NSObject
@property(nonatomic, copy) NSString *identity;
@property(nonatomic) uint64_t generation;
@property(nonatomic) uint64_t pendingTicket;
@property(nonatomic, weak) DyyinCommentExpansionSessionV103 *session;
@property(nonatomic, weak) DyyinCommentExpansionV103 *record;
@property(nonatomic, weak) id model;
@property(nonatomic, weak) id section;
@end
@implementation DyyinCommentExpansionBindingV103
@end

static void DyyinCESchedule(DyyinCommentExpansionSessionV103 *session);
static void DyyinCEUserAction(UIControl *sender);

@interface DyyinCommentExpansionTouchV103 : NSObject
@property(nonatomic, weak) DyyinCommentExpansionSessionV103 *session;
@property(nonatomic, weak) DyyinCommentExpansionV103 *record;
@property(nonatomic, weak) UIView *cell;
@property(nonatomic, weak) DyyinCommentExpansionBindingV103 *binding;
@property(nonatomic) uint64_t generation;
- (void)userAction:(UIControl *)sender;
@end
@implementation DyyinCommentExpansionTouchV103
- (void)userAction:(UIControl *)sender { DyyinCEUserAction(sender); }
@end

static char DyyinCEBindingKey, DyyinCESessionKey, DyyinCEIdentityKey, DyyinCETouchKey, DyyinCEModelTokenKey;
static NSHashTable<UIView *> *DyyinCECells;
static char DyyinCEContentPreparedKey;
static NSUInteger DyyinCEUserDispatchDepth;
static __weak DyyinCommentExpansionBindingV103 *DyyinCERenderBinding;
static NSMutableSet<NSString *> *DyyinCEHooks;
static void DyyinCEInspect(UIView *cell);
static void DyyinCERefreshBinding(UIView *cell);

static Class DyyinCEClass(NSString *name) {
    NSString *module = @"AWECommentPanelListSwiftImpl";
    return NSClassFromString([module stringByAppendingFormat:@".%@", name]) ?:
        NSClassFromString([NSString stringWithFormat:@"_TtC%lu%@%lu%@", (unsigned long)module.length, module, (unsigned long)name.length, name]);
}
static id DyyinCEObject(id object, NSString *key) {
    if (!object) return nil;
    SEL sel = NSSelectorFromString(key);
    Method method = class_getInstanceMethod(object_getClass(object), sel);
    char type[32] = {0};
    if (method && method_getNumberOfArguments(method) == 2) {
        method_getReturnType(method, type, sizeof(type));
        if (type[0] == '@') return ((id (*)(id, SEL))objc_msgSend)(object, sel);
    }
    for (NSString *name in @[key, [@"_" stringByAppendingString:key]]) {
        Ivar slot = class_getInstanceVariable(object_getClass(object), name.UTF8String);
        const char *encoding = slot ? ivar_getTypeEncoding(slot) : NULL;
        if (encoding && encoding[0] == '@' && encoding[1] != '?') return object_getIvar(object, slot);
    }
    return nil;
}
static NSString *DyyinCEModelIdentity(id model, NSUInteger depth) {
    if (!model || depth > 3) return nil;
    NSString *bound = objc_getAssociatedObject(model, &DyyinCEIdentityKey);
    if (bound.length) return bound;
    Class commentClass = NSClassFromString(@"AWECommentModel");
    if (commentClass && [model isKindOfClass:commentClass]) {
        NSString *commentID = DyyinIdentifier(DyyinCEObject(model, @"commentID"));
        NSString *awemeID = DyyinIdentifier(DyyinCEObject(model, @"awemeID"));
        if (commentID.length && commentID.length <= 128 && awemeID.length <= 128)
            return [NSString stringWithFormat:@"%@/%@", awemeID ?: @"", commentID];
        return nil;
    }
    if ([model isKindOfClass:NSArray.class]) {
        if ([model count] > 32) return nil;
        NSString *unique = nil;
        for (id item in model) {
            NSString *identity = DyyinCEModelIdentity(item, depth + 1);
            if (!identity) continue;
            if (unique && ![unique isEqualToString:identity]) return nil;
            unique = identity;
        }
        return unique;
    }
    for (NSString *key in @[@"commentModel", @"model", @"data", @"viewModel", @"viewmodel", @"modelsArray"]) {
        id child = DyyinCEObject(model, key);
        NSString *identity = child != model ? DyyinCEModelIdentity(child, depth + 1) : nil;
        if (identity.length) return identity;
    }
    return nil;
}
static NSString *DyyinCEBindingIdentity(id model, id section) {
    if (!model) return nil;
    NSString *identity = DyyinCEModelIdentity(model, 0);
    if (identity.length) return identity;
    id sectionModel = DyyinCEObject(section, @"viewModel");
    id models = DyyinCEObject(sectionModel, @"modelsArray");
    if ([models isKindOfClass:NSArray.class] && [models count] == 1 && [models firstObject] == model) {
        identity = DyyinCEModelIdentity(sectionModel, 0);
        if (identity.length) {
            objc_setAssociatedObject(model, &DyyinCEIdentityKey, identity, OBJC_ASSOCIATION_COPY_NONATOMIC);
            return identity;
        }
    }
    Class cls = NSClassFromString(@"AWECommentCellViewModel");
    if (!cls || ![model isKindOfClass:cls]) return nil;
    // Swift 字段不可读时，身份只跟随本次传入的评论模型，不使用 cell 或正文匹配。
    NSString *token = objc_getAssociatedObject(model, &DyyinCEModelTokenKey);
    if (!token) {
        token = [@"model/" stringByAppendingString:NSUUID.UUID.UUIDString];
        objc_setAssociatedObject(model, &DyyinCEModelTokenKey, token, OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    return token;
}
static UIViewController *DyyinCEOwner(UIView *view) {
    Class expected = DyyinCEClass(@"CommentViewController");
    for (UIResponder *item = view; item; item = item.nextResponder) {
        if ([item isKindOfClass:UIViewController.class]) {
            UIViewController *controller = (UIViewController *)item;
            for (UIViewController *parent = controller; parent; parent = parent.parentViewController)
                if (expected && [parent isKindOfClass:expected]) return parent;
        }
    }
    return nil;
}
static BOOL DyyinCEVisible(UIView *view, UIView *cell) {
    if (!view.window || !cell.window) return NO;
    for (UIView *v = view; v; v = v.superview) if (v.hidden || v.alpha < 0.01) return NO;
    if (view.window != cell.window) return NO;
    CGRect frame = CGRectIntersection([cell convertRect:cell.bounds toView:cell.window], cell.window.bounds);
    for (UIView *v = cell.superview; v && !CGRectIsEmpty(frame); v = v.superview)
        if (v.clipsToBounds) frame = CGRectIntersection(frame, [v convertRect:v.bounds toView:cell.window]);
    return !CGRectIsEmpty(frame) && !CGRectIsNull(frame);
}
static NSArray<UIView *> *DyyinCENodes(UIView *root, NSUInteger limit) {
    if (!root) return @[];
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && queue.count < limit; i++) {
        for (UIView *child in queue[i].subviews) {
            if (queue.count >= limit) break;
            [queue addObject:child];
        }
    }
    return queue;
}
static NSString *DyyinCEButtonText(UIButton *button) {
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    if (button.currentTitle.length) [labels addObject:button.currentTitle];
    if (button.titleLabel.text.length) [labels addObject:button.titleLabel.text];
    for (UIView *child in DyyinCENodes(button, 12))
        if ([child isKindOfClass:UILabel.class] && ((UILabel *)child).text.length) [labels addObject:((UILabel *)child).text];
    NSString *result = nil;
    for (NSString *label in labels) {
        NSString *text = [label stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (![@[@"展开", @"收起"] containsObject:text]) continue;
        if (result && ![result isEqualToString:text]) return nil;
        result = text;
    }
    return result;
}
static UIButton *DyyinCEButton(UIView *cell, NSString **text) {
    Class labelClass = DyyinCEClass(@"BaseCellCommentLabel");
    UIButton *match = nil;
    for (UIView *label in DyyinCENodes(cell, 160)) {
        if (!labelClass || ![label isKindOfClass:labelClass] || ![label.accessibilityIdentifier isEqualToString:@"CommentNewCellContentView"]) continue;
        NSMutableOrderedSet<UIButton *> *controls = [NSMutableOrderedSet orderedSet];
        for (UIView *child in label.subviews) if ([child isKindOfClass:UIButton.class]) [controls addObject:(UIButton *)child];
        for (UIView *child in DyyinCENodes(label, 64)) if ([child isKindOfClass:UIButton.class]) [controls addObject:(UIButton *)child];
        for (UIButton *button in controls) {
            if (!DyyinCEVisible(button, cell)) continue;
            NSString *title = DyyinCEButtonText(button);
            if (!title || !button.enabled) continue;
            BOOL nativeAction = NO;
            for (id target in button.allTargets) {
                if ([target isKindOfClass:DyyinCommentExpansionTouchV103.class]) continue;
                if ([button actionsForTarget:target forControlEvent:UIControlEventTouchUpInside].count) nativeAction = YES;
            }
            if (!nativeAction) continue;
            if (match && match != button) return nil;
            match = button;
            if (text) *text = title;
        }
    }
    return match;
}
static void DyyinCETrack(UIButton *button, UIView *cell, DyyinCommentExpansionBindingV103 *binding) {
    DyyinCommentExpansionTouchV103 *touch = objc_getAssociatedObject(button, &DyyinCETouchKey);
    if (!touch) {
        touch = [DyyinCommentExpansionTouchV103 new];
        objc_setAssociatedObject(button, &DyyinCETouchKey, touch, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [button addTarget:touch action:@selector(userAction:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchUpInside | UIControlEventPrimaryActionTriggered];
    }
    touch.record = binding.record;
    touch.session = binding.session;
    touch.cell = cell;
    touch.binding = binding;
    touch.generation = binding.generation;
}
static void DyyinCEBind(UIView *cell, NSString *identity) {
    Class cls = DyyinCEClass(@"CommentNewCell");
    if (!NSThread.isMainThread || !cls || ![cell isKindOfClass:cls]) return;
    DyyinCommentExpansionBindingV103 *binding = objc_getAssociatedObject(cell, &DyyinCEBindingKey);
    if (!binding) {
        binding = [DyyinCommentExpansionBindingV103 new];
        objc_setAssociatedObject(cell, &DyyinCEBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DyyinCECells addObject:cell];
    }
    if (!identity || ![binding.identity isEqualToString:identity]) {
        DyyinCommentExpansionV103 *old = binding.record;
        if (old && DyyinCommentExpandCurrent(&old->state, binding.pendingTicket)) DyyinCommentExpandCancel(&old->state);
        binding.pendingTicket = 0;
        binding.generation++;
        binding.identity = identity;
        binding.record = nil;
        binding.session = nil;
    }
}
static void DyyinCERefreshBinding(UIView *cell) {
    if (!cell || !NSThread.isMainThread) return;
    DyyinCommentExpansionBindingV103 *binding = objc_getAssociatedObject(cell, &DyyinCEBindingKey);
    NSString *identity = DyyinCEBindingIdentity(binding.model, binding.section) ?: DyyinCEModelIdentity(cell, 0);
    if (!binding || identity.length) {
        DyyinCommentExpansionV103 *previous = binding.record;
        NSString *oldIdentity = binding.identity;
        if (previous && binding.model && [oldIdentity hasPrefix:@"model/"] && identity.length && ![identity hasPrefix:@"model/"]) {
            DyyinCommentExpansionSessionV103 *session = binding.session;
            DyyinCommentExpansionV103 *known = [session.records objectForKey:identity];
            if (session && (!known || known == previous)) {
                [session.records removeObjectForKey:oldIdentity];
                [session.records setObject:previous forKey:identity];
                binding.identity = identity;
                return;
            }
        }
        DyyinCEBind(cell, identity);
        if (previous && [oldIdentity hasPrefix:@"model/"] && identity && ![oldIdentity isEqualToString:identity]) {
            binding = objc_getAssociatedObject(cell, &DyyinCEBindingKey);
            if (previous->state.userSelected || previous->state.resolved) {
                DyyinCommentExpansionSessionV103 *session = objc_getAssociatedObject(DyyinCEOwner(cell), &DyyinCESessionKey);
                DyyinCommentExpansionV103 *record = [session.records objectForKey:identity];
                if (session && !record && session.records.count < 2048) {
                    record = [DyyinCommentExpansionV103 new];
                    [session.records setObject:record forKey:identity];
                }
                if (record) {
                    record->state.userSelected |= previous->state.userSelected;
                    record->state.resolved |= previous->state.resolved;
                    binding.record = record;
                    binding.session = session;
                }
            }
        }
    }
}
static void DyyinCEBindSource(UIView *cell, id model, id section) {
    if (!NSThread.isMainThread) return;
    DyyinCommentExpansionBindingV103 *binding = objc_getAssociatedObject(cell, &DyyinCEBindingKey);
    if (model && binding.model == model) {
        if (section) binding.section = section;
        DyyinCERefreshBinding(cell);
        return;
    }
    DyyinCommentExpansionV103 *previous = binding.record;
    if (model && binding.model && binding.model != model && previous) {
        if (DyyinCommentExpandCurrent(&previous->state, binding.pendingTicket)) DyyinCommentExpandCancel(&previous->state);
        binding.pendingTicket = 0;
        binding.generation++;
        if (previous->state.resolved && !previous->state.userSelected) {
            previous->state.resolved = false;
            previous->state.attempts = 0;
        }
    }
    DyyinCEBind(cell, DyyinCEBindingIdentity(model, section));
    binding = objc_getAssociatedObject(cell, &DyyinCEBindingKey);
    binding.model = model;
    binding.section = section;
}
static DyyinCommentExpansionSessionV103 *DyyinCESession(UIViewController *owner) {
    if (!owner) return nil;
    DyyinCommentExpansionSessionV103 *session = objc_getAssociatedObject(owner, &DyyinCESessionKey);
    if (!session) {
        session = [DyyinCommentExpansionSessionV103 new];
        session.owner = owner;
        objc_setAssociatedObject(owner, &DyyinCESessionKey, session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return session;
}
static BOOL DyyinCEReady(DyyinCommentExpansionSessionV103 *session) {
    UIViewController *owner = session.owner;
    UICollectionView *list = session.list;
    return DyyinBool(@"comments.enabled") && !session.closed && !session.suspended && owner.isViewLoaded &&
        owner.view.window && !owner.isBeingDismissed && !owner.presentedViewController && list.window &&
        !list.tracking && !list.dragging && !list.decelerating && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}
static void DyyinCEUserAction(UIControl *sender) {
    DyyinCommentExpansionTouchV103 *touch = objc_getAssociatedObject(sender, &DyyinCETouchKey);
    DyyinCommentExpansionSessionV103 *session = touch.session;
    DyyinCommentExpansionBindingV103 *binding = touch.binding;
    if (!session || session.dispatchDepth || !binding || binding.generation != touch.generation ||
        objc_getAssociatedObject(touch.cell, &DyyinCEBindingKey) != binding) return;
    DyyinCommentExpansionV103 *record = touch.record;
    if (record) DyyinCommentExpandUser(&record->state);
    DyyinCERefreshBinding(touch.cell);
    record = binding.record;
    if (record) DyyinCommentExpandUser(&record->state);
    session.resumeAfter = NSProcessInfo.processInfo.systemUptime + 0.45;
    DyyinCESchedule(session);
}
static void DyyinCEControlAction(UIControl *control, SEL action, id target, UIEvent *event, IMP original) {
    DyyinCommentExpansionTouchV103 *touch = objc_getAssociatedObject(control, &DyyinCETouchKey);
    BOOL userAction = touch && !touch.session.dispatchDepth;
    if (touch) DyyinCEUserAction(control);
    if (userAction) DyyinCEUserDispatchDepth++;
    @try { ((void (*)(id, SEL, SEL, id, id))original)(control, @selector(sendAction:to:forEvent:), action, target, event); }
    @finally { if (userAction) DyyinCEUserDispatchDepth--; }
}
static void DyyinCERelease(DyyinCommentExpansionSessionV103 *session) {
    session.busy = NO;
    session.resumeAfter = MAX(session.resumeAfter, NSProcessInfo.processInfo.systemUptime + 0.16);
    DyyinCESchedule(session);
}
static void DyyinCEConfirm(UIView *cell, DyyinCommentExpansionBindingV103 *binding, DyyinCommentExpansionSessionV103 *session,
                          DyyinCommentExpansionV103 *record, uint64_t generation, uint64_t ticket, NSUInteger probe) {
    DyyinCERefreshBinding(cell);
    if (!DyyinCommentExpandCurrent(&record->state, ticket)) { DyyinCERelease(session); return; }
    DyyinCommentExpansionBindingV103 *current = objc_getAssociatedObject(cell, &DyyinCEBindingKey);
    if (!DyyinBool(@"comments.enabled") || session.closed || session.suspended || current != binding ||
        current.generation != generation || current.session != session || !DyyinCEVisible(cell, cell)) {
        DyyinCommentExpandCancel(&record->state); DyyinCERelease(session); return;
    }
    NSString *title = nil;
    DyyinCEButton(cell, &title);
    if ([title isEqualToString:@"收起"] || probe >= 5) {
        DyyinCommentExpandFinish(&record->state, ticket, [title isEqualToString:@"收起"]);
        DyyinCERelease(session);
        return;
    }
    __weak UIView *weakCell = cell;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DyyinCEConfirm(weakCell, binding, session, record, generation, ticket, probe + 1);
    });
}
static void DyyinCESchedule(DyyinCommentExpansionSessionV103 *session) {
    if (!session || session.scanPending || session.closed || session.suspended || !DyyinBool(@"comments.enabled")) return;
    session.scanPending = YES;
    NSTimeInterval delay = MAX(0.06, session.resumeAfter - NSProcessInfo.processInfo.systemUptime);
    __weak DyyinCommentExpansionSessionV103 *weakSession = session;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DyyinCommentExpansionSessionV103 *current = weakSession;
        if (!current) return;
        current.scanPending = NO;
        if (!DyyinCEReady(current) || current.busy) return;
        if (NSProcessInfo.processInfo.systemUptime < current.resumeAfter) { DyyinCESchedule(current); return; }
        Class cellClass = DyyinCEClass(@"CommentNewCell");
        NSArray<UICollectionViewCell *> *cells = [current.list.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            if (CGRectGetMinY(a.frame) < CGRectGetMinY(b.frame)) return NSOrderedAscending;
            if (CGRectGetMinY(a.frame) > CGRectGetMinY(b.frame)) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        current.scanning = YES;
        @try {
            for (UIView *cell in cells)
                if (cellClass && [cell isKindOfClass:cellClass] && DyyinCEOwner(cell) == current.owner) DyyinCEInspect(cell);
        } @finally { current.scanning = NO; }
    });
}
static void DyyinCEInspect(UIView *cell) {
    if (!NSThread.isMainThread || !DyyinBool(@"comments.enabled")) return;
    DyyinCERefreshBinding(cell);
    DyyinCommentExpansionBindingV103 *binding = objc_getAssociatedObject(cell, &DyyinCEBindingKey);
    if (!binding.identity.length || !DyyinCEVisible(cell, cell)) return;
    DyyinCommentExpansionSessionV103 *session = DyyinCESession(DyyinCEOwner(cell));
    if (!session || session.closed) return;
    for (UIView *parent = cell.superview; parent; parent = parent.superview)
        if ([parent isKindOfClass:UICollectionView.class]) { session.list = (UICollectionView *)parent; break; }
    NSString *title = nil;
    UIButton *button = DyyinCEButton(cell, &title);
    if (!button) return;
    DyyinCommentExpansionV103 *record = [session.records objectForKey:binding.identity];
    if (!record && session.records.count < 2048) {
        record = [DyyinCommentExpansionV103 new];
        [session.records setObject:record forKey:binding.identity];
    }
    if (!record) return;
    binding.session = session;
    binding.record = record;
    DyyinCETrack(button, cell, binding);
    if ([title isEqualToString:@"收起"]) {
        if (!record->state.pending) record->state.resolved = true;
        return;
    }
    if (record->state.resolved && !record->state.userSelected && !record->state.pending) record->state.resolved = false;
    if (record->state.userSelected || record->state.attempts >= 3) return;
    if (!session.scanning) { DyyinCESchedule(session); return; }
    if (session.busy || !DyyinCEReady(session) || NSProcessInfo.processInfo.systemUptime < session.resumeAfter) return;
    uint64_t ticket = DyyinCommentExpandBegin(&record->state, YES, YES);
    if (!ticket) return;
    session.busy = YES;
    binding.pendingTicket = ticket;
    uint64_t generation = binding.generation;
    __weak UIView *weakCell = cell;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *current = weakCell;
        DyyinCERefreshBinding(current);
        DyyinCommentExpansionBindingV103 *bound = objc_getAssociatedObject(current, &DyyinCEBindingKey);
        if (!DyyinCommentExpandCurrent(&record->state, ticket)) { DyyinCERelease(session); return; }
        if (!DyyinCEReady(session) || bound != binding || bound.generation != generation || bound.session != session ||
            DyyinCEOwner(current) != session.owner || !DyyinCEVisible(current, current) ||
            NSProcessInfo.processInfo.systemUptime < session.resumeAfter) {
            DyyinCommentExpandCancel(&record->state); DyyinCERelease(session); return;
        }
        NSString *title = nil;
        UIButton *action = DyyinCEButton(current, &title);
        if (!action || ![title isEqualToString:@"展开"]) {
            DyyinCommentExpandFinish(&record->state, ticket, [title isEqualToString:@"收起"]);
            DyyinCERelease(session); return;
        }
        DyyinCETrack(action, current, bound);
        if (!DyyinCommentExpandDispatch(&record->state, ticket)) { DyyinCERelease(session); return; }
        session.dispatchDepth++;
        @try { [action sendActionsForControlEvents:UIControlEventTouchUpInside]; }
        @finally { session.dispatchDepth--; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DyyinCEConfirm(weakCell, binding, session, record, generation, ticket, 0);
        });
    });
}
static BOOL DyyinCESignature(Method method, const char *types) {
    if (!method || method_getNumberOfArguments(method) != strlen(types) + 1) return NO;
    char buffer[128] = {0};
    method_getReturnType(method, buffer, sizeof(buffer));
    if (buffer[0] != types[0]) return NO;
    for (NSUInteger i = 1; types[i]; i++) {
        method_getArgumentType(method, (unsigned)i + 1, buffer, sizeof(buffer));
        if (types[i] == 'q' ? (buffer[0] != 'q' && buffer[0] != 'Q') :
            types[i] == 'B' ? (buffer[0] != 'B' && buffer[0] != 'c') : buffer[0] != types[i]) return NO;
    }
    return YES;
}
static void DyyinCEPrimeContent(id content) {
    if (!content) return;
    @synchronized (content) {
        if (objc_getAssociatedObject(content, &DyyinCEContentPreparedKey)) return;
        objc_setAssociatedObject(content, &DyyinCEContentPreparedKey, @(YES), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!DyyinBool(@"comments.enabled")) return;
        if (NSThread.isMainThread) {
            DyyinCommentExpansionV103 *record = DyyinCERenderBinding.record;
            if (DyyinCEUserDispatchDepth || (record && record->state.userSelected)) return;
        }
        Method getter = class_getInstanceMethod(object_getClass(content), @selector(expanded));
        Method setter = class_getInstanceMethod(object_getClass(content), @selector(setExpanded:));
        if (!DyyinCESignature(getter, "B") || !DyyinCESignature(setter, "vB")) return;
        if (!((BOOL (*)(id, SEL))method_getImplementation(getter))(content, @selector(expanded)))
            ((void (*)(id, SEL, BOOL))method_getImplementation(setter))(content, @selector(setExpanded:), YES);
    }
}
static void DyyinCEWithRenderBinding(UIView *cell, void (^render)(void)) {
    if (!NSThread.isMainThread) { render(); return; }
    DyyinCommentExpansionBindingV103 *previous = DyyinCERenderBinding;
    DyyinCERenderBinding = objc_getAssociatedObject(cell, &DyyinCEBindingKey);
    @try { render(); } @finally { DyyinCERenderBinding = previous; }
}
static void DyyinCEHook(Class cls, NSString *selector, const char *signature, id (^make)(IMP)) {
    if (!cls) return;
    NSString *key = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(cls), selector];
    if ([DyyinCEHooks containsObject:key]) return;
    SEL sel = NSSelectorFromString(selector);
    Method method = class_getInstanceMethod(cls, sel);
    if (!DyyinCESignature(method, signature)) return;
    IMP hook = imp_implementationWithBlock(make(method_getImplementation(method)));
    IMP installedOriginal = NULL;
    BOOL installed = DyyinHook(cls, sel, hook, &installedOriginal);
    DyyinRecordHook([@"comment.expand." stringByAppendingString:key], installed);
    if (installed) {
        [DyyinCEHooks addObject:key];
    } else imp_removeBlock(hook);
}
void DyyinInstallCommentExpand(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallCommentExpand(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinCECells = [NSHashTable weakObjectsHashTable];
        DyyinCEHooks = [NSMutableSet set];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key = note.userInfo[@"key"];
            if (key.length && ![key isEqualToString:@"comments.enabled"]) return;
            for (UIView *cell in DyyinCECells.allObjects) {
                DyyinCommentExpansionBindingV103 *binding = objc_getAssociatedObject(cell, &DyyinCEBindingKey);
                DyyinCommentExpansionV103 *record = binding.record;
                if (record && record->state.pending) DyyinCommentExpandCancel(&record->state);
                DyyinCEInspect(cell);
            }
        }];
    });
    Class contentClass = DyyinCEClass(@"CommentContentViewModel");
    DyyinCEHook(contentClass, @"calculateHeight", "d", ^id(IMP original) {
        return ^double(id content) {
            DyyinCEPrimeContent(content);
            return ((double (*)(id, SEL))original)(content, @selector(calculateHeight));
        };
    });
    DyyinCEHook(contentClass, @"build", "@", ^id(IMP original) {
        return ^id(id content) {
            DyyinCEPrimeContent(content);
            return ((id (*)(id, SEL))original)(content, @selector(build));
        };
    });
    DyyinCEHook(contentClass, @"buildIfNeeded:", "@B", ^id(IMP original) {
        return ^id(id content, BOOL force) {
            DyyinCEPrimeContent(content);
            return ((id (*)(id, SEL, BOOL))original)(content, @selector(buildIfNeeded:), force);
        };
    });
    DyyinCEHook(UIControl.class, @"sendAction:to:forEvent:", "v:@@", ^id(IMP original) {
        return ^(UIControl *control, SEL action, id target, UIEvent *event) {
            DyyinCEControlAction(control, action, target, event, original);
        };
    });
    Class controllerClass = DyyinCEClass(@"CommentViewController");
    DyyinCEHook(controllerClass, @"viewDidLayoutSubviews", "v", ^id(IMP original) {
        return ^(UIViewController *controller) {
            ((void (*)(id, SEL))original)(controller, @selector(viewDidLayoutSubviews));
            DyyinCESchedule(objc_getAssociatedObject(controller, &DyyinCESessionKey));
        };
    });
    DyyinCEHook(controllerClass, @"viewDidAppear:", "vB", ^id(IMP original) {
        return ^(UIViewController *controller, BOOL animated) {
            ((void (*)(id, SEL, BOOL))original)(controller, @selector(viewDidAppear:), animated);
            DyyinCommentExpansionSessionV103 *session = objc_getAssociatedObject(controller, &DyyinCESessionKey);
            session.suspended = NO;
            for (UIView *cell in DyyinCECells.allObjects) if (DyyinCEOwner(cell) == controller) DyyinCEInspect(cell);
            DyyinCESchedule(session);
        };
    });
    DyyinCEHook(controllerClass, @"viewWillDisappear:", "vB", ^id(IMP original) {
        return ^(UIViewController *controller, BOOL animated) {
            DyyinCommentExpansionSessionV103 *session = objc_getAssociatedObject(controller, &DyyinCESessionKey);
            session.suspended = YES;
            for (DyyinCommentExpansionV103 *record in session.records.allValues) DyyinCommentExpandCancel(&record->state);
            ((void (*)(id, SEL, BOOL))original)(controller, @selector(viewWillDisappear:), animated);
        };
    });
    for (NSString *selector in @[@"scrollViewDidScroll:", @"scrollViewDidEndDecelerating:", @"scrollViewDidEndScrollingAnimation:",
                                 @"listDidPerformBatchUpdatesWithCollectionView:", @"listDidReloadDataWithCollectionView:"]) {
        DyyinCEHook(controllerClass, selector, "v@", ^id(IMP original) {
            SEL sel = NSSelectorFromString(selector);
            return ^(UIViewController *controller, id list) {
                ((void (*)(id, SEL, id))original)(controller, sel, list);
                if (!DyyinBool(@"comments.enabled")) return;
                DyyinCommentExpansionSessionV103 *session = DyyinCESession(controller);
                if ([list isKindOfClass:UICollectionView.class] && DyyinCEOwner(list) == controller) session.list = list;
                DyyinCESchedule(session);
            };
        });
    }
    DyyinCEHook(controllerClass, @"scrollViewDidEndDragging:willDecelerate:", "v@B", ^id(IMP original) {
        SEL sel = NSSelectorFromString(@"scrollViewDidEndDragging:willDecelerate:");
        return ^(UIViewController *controller, id list, BOOL decelerate) {
            ((void (*)(id, SEL, id, BOOL))original)(controller, sel, list, decelerate);
            DyyinCESchedule(objc_getAssociatedObject(controller, &DyyinCESessionKey));
        };
    });
    Class cellClass = DyyinCEClass(@"CommentNewCell");
    for (NSString *selector in @[@"layoutSubviews", @"didMoveToWindow"]) {
        DyyinCEHook(cellClass, selector, "v", ^id(IMP original) {
            SEL sel = NSSelectorFromString(selector);
            return ^(UIView *cell) {
                ((void (*)(id, SEL))original)(cell, sel);
                if (!objc_getAssociatedObject(cell, &DyyinCEBindingKey)) DyyinCEBind(cell, nil);
                DyyinCEInspect(cell);
            };
        });
    }
    Class labelClass = DyyinCEClass(@"BaseCellCommentLabel");
    for (NSString *selector in @[@"layoutSubviews", @"didMoveToWindow"]) {
        DyyinCEHook(labelClass, selector, "v", ^id(IMP original) {
            SEL sel = NSSelectorFromString(selector);
            return ^(UIView *label) {
                ((void (*)(id, SEL))original)(label, sel);
                UIView *parent = label.superview;
                for (NSUInteger depth = 0; parent && depth < 12; depth++, parent = parent.superview) {
                    if (cellClass && [parent isKindOfClass:cellClass]) { DyyinCEInspect(parent); break; }
                }
            };
        });
    }
    DyyinCEHook(labelClass, @"didAddSubview:", "v@", ^id(IMP original) {
        return ^(UIView *label, UIView *child) {
            ((void (*)(id, SEL, id))original)(label, @selector(didAddSubview:), child);
            UIView *parent = label.superview;
            for (NSUInteger depth = 0; parent && depth < 12; depth++, parent = parent.superview)
                if (cellClass && [parent isKindOfClass:cellClass]) { DyyinCEInspect(parent); break; }
        };
    });
    DyyinCEHook(cellClass, @"prepareForReuse", "v", ^id(IMP original) {
        return ^(UIView *cell) {
            DyyinCEBind(cell, nil);
            DyyinCommentExpansionBindingV103 *binding = objc_getAssociatedObject(cell, &DyyinCEBindingKey);
            binding.model = nil;
            binding.section = nil;
            ((void (*)(id, SEL))original)(cell, @selector(prepareForReuse));
        };
    });
    Class section = DyyinCEClass(@"CommentSectionController");
    for (NSString *selector in @[@"configCell:index:model:", @"sectionWillDisplayCell:index:model:"]) {
        DyyinCEHook(section, selector, "v@q@", ^id(IMP original) {
            SEL sel = NSSelectorFromString(selector);
            return ^(id object, UIView *cell, long long index, id model) {
                DyyinCEBindSource(cell, model, object);
                DyyinCEWithRenderBinding(cell, ^{ ((void (*)(id, SEL, id, long long, id))original)(object, sel, cell, index, model); });
                if (DyyinCEBindingIdentity(model, object)) DyyinCEBindSource(cell, model, object);
                DyyinCERefreshBinding(cell);
                DyyinCEInspect(cell);
            };
        });
    }
    DyyinCEHook(NSClassFromString(@"AWECommentCellViewModel"), @"renderOn:", "v@", ^id(IMP original) {
        return ^(id object, UIView *cell) {
            DyyinCEBindSource(cell, object, nil);
            DyyinCEWithRenderBinding(cell, ^{ ((void (*)(id, SEL, id))original)(object, NSSelectorFromString(@"renderOn:"), cell); });
            DyyinCERefreshBinding(cell);
            DyyinCEInspect(cell);
        };
    });
    DyyinCEHook(DyyinCEClass(@"CommentSectionViewModelService"), @"makeCommentSectionViewModelWithModel:context:", "@@@", ^id(IMP original) {
        SEL sel = NSSelectorFromString(@"makeCommentSectionViewModelWithModel:context:");
        return ^id(id object, id model, id context) {
            id result = ((id (*)(id, SEL, id, id))original)(object, sel, model, context);
            NSString *identity = DyyinCEModelIdentity(model, 0);
            if (result) objc_setAssociatedObject(result, &DyyinCEIdentityKey, identity, OBJC_ASSOCIATION_COPY_NONATOMIC);
            return result;
        };
    });
    DyyinCEHook(controllerClass, @"viewDidDisappear:", "vB", ^id(IMP original) {
        return ^(UIViewController *controller, BOOL animated) {
            BOOL closing = controller.isBeingDismissed || controller.isMovingFromParentViewController || controller.navigationController.isBeingDismissed;
            ((void (*)(id, SEL, BOOL))original)(controller, @selector(viewDidDisappear:), animated);
            if (closing) {
                DyyinCommentExpansionSessionV103 *session = objc_getAssociatedObject(controller, &DyyinCESessionKey);
                session.closed = YES;
                for (DyyinCommentExpansionV103 *record in session.records.allValues) DyyinCommentExpandCancel(&record->state);
                objc_setAssociatedObject(controller, &DyyinCESessionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        };
    });
}
