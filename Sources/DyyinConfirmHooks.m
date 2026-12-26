// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinConfirmCore.h"

#import "DyyinConfirmPrompt.h"
#import "DyyinLiveTools.h"
#import "DyyinSuperLuckyFollowScope.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <stdatomic.h>
#import <string.h>

typedef NS_ENUM(NSUInteger, DyyinConfirmShape) {
    DyyinConfirmShapeV, DyyinConfirmShapeO, DyyinConfirmShapeOO, DyyinConfirmShapeOOO, DyyinConfirmShapeOOOO, DyyinConfirmShapeOOOOO, DyyinConfirmShapeOOOOOOO,
    DyyinConfirmShapeB, DyyinConfirmShapeQ, DyyinConfirmShapeS, DyyinConfirmShapeP, DyyinConfirmShapeBO, DyyinConfirmShapeBOBO, DyyinConfirmShapeOOBO,
    DyyinConfirmShapeOBO, DyyinConfirmShapeOOQO, DyyinConfirmShapeOQQO, DyyinConfirmShapeF7, DyyinConfirmShapeF9, DyyinConfirmShapeF11,
    DyyinConfirmShapeOOOIOO, DyyinConfirmShapeOOOIBOO, DyyinConfirmShapeOOOIOOOO, DyyinConfirmShapeOOOOOIBOOO
};
typedef struct {
    const char *className;
    const char *selectorName;
    DyyinConfirmShape shape;
    DyyinConfirmActionType action;
    DyyinConfirmIntent intent;
    NSInteger subject;
    NSInteger completion;
} DyyinConfirmHook;

static const DyyinConfirmHook DyyinConfirmHooks[] = {
#define DyyinConfirm_HOOK(cls, sel, shape, action, intent, subject, completion) \
    {cls, sel, DyyinConfirmShape##shape, DyyinConfirmAction##action, DyyinConfirmIntent##intent, subject, completion},
#include "DyyinConfirmHookList.h"
#undef DyyinConfirm_HOOK
};

static const char *DyyinConfirmShapeTypes(DyyinConfirmShape shape) {
    switch (shape) {
        case DyyinConfirmShapeV: return "";
        case DyyinConfirmShapeO: return "@";
        case DyyinConfirmShapeOO: return "@@";
        case DyyinConfirmShapeOOO: return "@@@";
        case DyyinConfirmShapeOOOO: return "@@@@";
        case DyyinConfirmShapeOOOOO: return "@@@@@";
        case DyyinConfirmShapeOOOOOOO: return "@@@@@@@";
        case DyyinConfirmShapeB: return "B";
        case DyyinConfirmShapeQ: return "Q";
        case DyyinConfirmShapeS: return "q";
        case DyyinConfirmShapeP: return "P";
        case DyyinConfirmShapeBO: return "B@";
        case DyyinConfirmShapeBOBO: return "B@B@";
        case DyyinConfirmShapeOOBO: return "@@B@";
        case DyyinConfirmShapeOBO: return "@B@";
        case DyyinConfirmShapeOOQO: return "@@Q@";
        case DyyinConfirmShapeOQQO: return "@QQ@";
        case DyyinConfirmShapeF7: return "@@@@@@d";
        case DyyinConfirmShapeF9: return "@@@@@@dB@";
        case DyyinConfirmShapeF11: return "@@@@@@@dB@B";
        case DyyinConfirmShapeOOOIOO: return "@@@i@@";
        case DyyinConfirmShapeOOOIBOO: return "@@@iB@@";
        case DyyinConfirmShapeOOOIOOOO: return "@@@i@@@@";
        case DyyinConfirmShapeOOOOOIBOOO: return "@@@@@iB@@@";
    }
    return NULL;
}
static BOOL DyyinConfirmMatches(Method method, DyyinConfirmShape shape) {
    if (!method) return NO;
    const char *types = DyyinConfirmShapeTypes(shape);
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (!types || signature.methodReturnType[0] != 'v' || signature.numberOfArguments != strlen(types) + 2) return NO;
    for (NSUInteger i = 0; types[i]; i++) {
        const char *actual = [signature getArgumentTypeAtIndex:i + 2];
        if (types[i] == 'P') {
            if (strcmp(actual, @encode(CGPoint)) != 0) return NO;
        } else if (actual[0] != types[i]) return NO;
    }
    return YES;
}

static BOOL DyyinConfirmIsBlock(id object) {
    Class cls = NSClassFromString(@"NSBlock");
    return cls && [object isKindOfClass:cls];
}

static id DyyinConfirmBox(id object) {
    return DyyinConfirmIsBlock(object) ? [object copy] : object ?: NSNull.null;
}
static id DyyinConfirmArg(NSArray *arguments, NSInteger index) {
    if (index < 0 || index >= (NSInteger)arguments.count) return nil;
    return arguments[index] == NSNull.null ? nil : arguments[index];
}

static BOOL DyyinConfirmObjectIsLiveAudience(id object) {
    Class audienceClass = NSClassFromString(@"AWELiveAudienceViewController");
    if (!audienceClass || !object) return NO;
    id current = object;
    for (NSUInteger depth = 0; current && depth < 24; depth++) {
        if ([current isKindOfClass:audienceClass]) return YES;
        id next = nil;
        if ([current isKindOfClass:UIView.class]) {
            UIView *view = current;
            next = view.superview ?: view.nextResponder;
        } else if ([current isKindOfClass:UIViewController.class]) {
            UIViewController *controller = current;
            next = controller.parentViewController ?: controller.presentingViewController;
        } else if ([current respondsToSelector:@selector(nextResponder)]) {
            next = [current nextResponder];
        }
        if (next == current) break;
        current = next;
    }
    return NO;
}

static BOOL DyyinConfirmIsLiveHook(const DyyinConfirmHook *hook, id owner) {
    if (!hook || !hook->className) return NO;
    if (strncmp(hook->className, "IESLive", 7) == 0 ||
        strncmp(hook->className, "HTSLive", 7) == 0 ||
        strncmp(hook->className, "AWELive", 7) == 0) return YES;
    id ownerView = DyyinConfirmRead(owner, @"view");
    return DyyinConfirmObjectIsLiveAudience(owner) || DyyinConfirmObjectIsLiveAudience(ownerView);
}

struct DyyinConfirmBlockLayout {
    void *isa;
    int flags;
    int reserved;
    void (*invoke)(void *, ...);
    void *descriptor;
};
static NSMethodSignature *DyyinConfirmBlockSignature(id block) {
    if (!DyyinConfirmIsBlock(block)) return nil;
    struct DyyinConfirmBlockLayout *layout = (__bridge void *)block;
    if (!(layout->flags & (1 << 30))) return nil;
    uint8_t *descriptor = (uint8_t *)layout->descriptor + 2 * sizeof(unsigned long);
    if (layout->flags & (1 << 25)) descriptor += 2 * sizeof(void *);
    const char *signature = *(const char **)descriptor;
    return signature ? [NSMethodSignature signatureWithObjCTypes:signature] : nil;
}

static dispatch_block_t DyyinConfirmCancelHandler(id callback, const DyyinConfirmHook *hook, id subject) {
    NSMethodSignature *signature = DyyinConfirmBlockSignature(callback);
    if (!signature || signature.methodReturnType[0] != 'v') return nil;
    NSError *error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled
        userInfo:@{NSLocalizedDescriptionKey: @"已取消本次操作"}];
    if (signature.numberOfArguments == 3 && [signature getArgumentTypeAtIndex:2][0] == '@') {
        if ([signature getArgumentTypeAtIndex:1][0] == '@') {
            return ^{ ((void (^)(id, NSError *))callback)(nil, error); };
        }
        if ([signature getArgumentTypeAtIndex:1][0] == 'B') {
            return ^{ ((void (^)(BOOL, NSError *))callback)(NO, error); };
        }
        if (hook->action == DyyinConfirmActionFollow) {
            NSNumber *status = DyyinConfirmRead(subject, @"followStatus") ?: DyyinConfirmRead(DyyinConfirmRead(subject, @"followInfo"), @"followStatus");
            long long previous = [status isKindOfClass:NSNumber.class] ? status.longLongValue :
                (hook->intent == DyyinConfirmIntentRemove ? 1 : 0);
            switch ([signature getArgumentTypeAtIndex:1][0]) {
                case 'q': return ^{ ((void (^)(long long, NSError *))callback)(previous, error); };
                case 'Q': return ^{ ((void (^)(unsigned long long, NSError *))callback)((unsigned long long)previous, error); };
                case 'i': return ^{ ((void (^)(int, NSError *))callback)((int)previous, error); };
                case 'I': return ^{ ((void (^)(unsigned int, NSError *))callback)((unsigned int)previous, error); };
            }
        }
    }
    return nil;
}

static dispatch_block_t DyyinConfirmUnfollowOperation(const DyyinConfirmHook *hook, id owner, NSArray *arguments) {
    if (hook->action != DyyinConfirmActionFollow || hook->intent == DyyinConfirmIntentAdd) return nil;
    if (strcmp(hook->className, "AWEProfileFollowAreaFollowComponent") == 0 &&
        strcmp(hook->selectorName, "handleFollowEventWithHeaderContext:enterMethod:fromTopButton:completion:") == 0) {
        SEL selector = NSSelectorFromString(@"handleUnfollowEventWithHeaderContext:fromRemoveMate:completion:");
        if (!DyyinConfirmMatches(class_getInstanceMethod([owner class], selector), DyyinConfirmShapeOBO)) return nil;
        id context = DyyinConfirmArg(arguments, 0);
        id completion = DyyinConfirmArg(arguments, 3);
        return ^{
            ((void (*)(id, SEL, id, BOOL, id))objc_msgSend)(owner, selector, context, NO, completion);
        };
    }
    if (strcmp(hook->className, "AWEProfileFollowAreaFollowActionCoordinator") == 0 &&
        strcmp(hook->selectorName, "p_unfollowFromRemoveMate:completion:") == 0) {
        SEL selector = NSSelectorFromString(@"p_startUnfollowFromRemoveMate:completion:");
        if (!DyyinConfirmMatches(class_getInstanceMethod([owner class], selector), DyyinConfirmShapeBO)) return nil;
        BOOL fromRemoveMate = [DyyinConfirmArg(arguments, 0) boolValue];
        id completion = DyyinConfirmArg(arguments, 1);
        return ^{
            ((void (*)(id, SEL, BOOL, id))objc_msgSend)(owner, selector, fromRemoveMate, completion);
        };
    }
    if (strcmp(hook->className, "AWEProfileHeaderFollowAreaCell") == 0 &&
        strcmp(hook->selectorName, "relationBtnClicked:") == 0) {
        id relation = DyyinConfirmRead(owner, @"relationView");
        id machine = DyyinConfirmRead(relation, @"relationBtnStateMachine");
        id state = DyyinConfirmRead(machine, @"currentState");
        id context = DyyinConfirmRead(state, @"context");
        NSString *userID = DyyinConfirmRead(DyyinConfirmRead(DyyinConfirmRead(owner, @"context"), @"userModel"), @"userID");
        if (![userID isKindOfClass:NSString.class] || !userID.length ||
            ![userID isEqual:DyyinConfirmRead(DyyinConfirmRead(DyyinConfirmRead(context, @"followContext"), @"user"), @"userID")]) return nil;
        SEL unfollow = NSSelectorFromString(@"unfollowUser");
        SEL doubleCheck = NSSelectorFromString(@"setEnableDoubleCheckAlert:");
        if (!DyyinConfirmMatches(class_getInstanceMethod([state class], unfollow), DyyinConfirmShapeV) ||
            !DyyinConfirmMatches(class_getInstanceMethod([context class], doubleCheck), DyyinConfirmShapeB)) return nil;
        return ^{
            if (DyyinConfirmRead(owner, @"relationView") != relation || DyyinConfirmRead(machine, @"currentState") != state ||
                DyyinConfirmRead(state, @"context") != context ||
                ![userID isEqual:DyyinConfirmRead(DyyinConfirmRead(DyyinConfirmRead(context, @"followContext"), @"user"), @"userID")]) {
                [DyyinConfirmPromptV103 showStaleNotice];
                return;
            }
            BOOL originalDoubleCheck = [DyyinConfirmRead(context, @"enableDoubleCheckAlert") boolValue];
            ((void (*)(id, SEL, BOOL))objc_msgSend)(context, doubleCheck, NO);
            @try {
                ((void (*)(id, SEL))objc_msgSend)(state, unfollow);
            } @finally {
                ((void (*)(id, SEL, BOOL))objc_msgSend)(context, doubleCheck, originalDoubleCheck);
            }
        };
    }
    if (strcmp(hook->className, "IESLiveUserCardStore") == 0 &&
        strcmp(hook->selectorName, "actionUnFollow:") == 0) {
        SEL selector = NSSelectorFromString(@"unfollowUser");
        if (!DyyinConfirmMatches(class_getInstanceMethod([owner class], selector), DyyinConfirmShapeV)) return nil;
        return ^{ ((void (*)(id, SEL))objc_msgSend)(owner, selector); };
    }
    if (strcmp(hook->className, "IESLiveUserCardFollowButton") == 0 &&
        strcmp(hook->selectorName, "cancelFollow") == 0) {
        id store = DyyinConfirmRead(owner, @"store");
        SEL selector = NSSelectorFromString(@"unfollowUser");
        if (!DyyinConfirmMatches(class_getInstanceMethod([store class], selector), DyyinConfirmShapeV)) return nil;
        return ^{
            if (DyyinConfirmRead(owner, @"store") != store) {
                [DyyinConfirmPromptV103 showStaleNotice];
                return;
            }
            ((void (*)(id, SEL))objc_msgSend)(store, selector);
        };
    }
    return nil;
}

static void DyyinConfirmGate(const DyyinConfirmHook *hook, id owner, NSArray *arguments, dispatch_block_t operation) {
    id subject = DyyinConfirmArg(arguments, hook->subject);
    if (DyyinLiveToolsStealthActive() && DyyinConfirmIsLiveHook(hook, owner)) {
        DyyinLiveToolsGuardAuthenticatedAction(@"互动");
        return;
    }
    if (!DyyinConfirmEnabled(hook->action)) {
        operation();
        return;
    }
    dispatch_block_t confirmedUnfollow = DyyinConfirmUnfollowOperation(hook, owner, arguments);
    if (DyyinConfirmIsReplaying(hook->action)) {
        DyyinConfirmGuard(hook->action, hook->intent, owner, subject, operation, nil, confirmedUnfollow);
        return;
    }
    id callback = hook->completion == -2 ? DyyinConfirmRead(subject, @"completionBlock") : DyyinConfirmArg(arguments, hook->completion);
    dispatch_block_t cancellation = callback ? DyyinConfirmCancelHandler(callback, hook, subject) : nil;
    if (callback && !cancellation) {
        NSLog(@"[dyyin] Unsupported completion: %s %s", hook->className, hook->selectorName);
    }
    DyyinConfirmGuard(hook->action, hook->intent, owner, subject, operation, cancellation, confirmedUnfollow);
}

static IMP DyyinConfirmReplacement(const DyyinConfirmHook *hook, SEL selector, IMP original) {
#define ARG(n) DyyinConfirmArg(args, n)
#define GATE(...) DyyinConfirmGate(hook, owner, args, ^{ __VA_ARGS__; })
    switch (hook->shape) {
        case DyyinConfirmShapeV: return imp_implementationWithBlock(^(id owner) {
            NSArray *args = @[];
            GATE(((void (*)(id, SEL))original)(owner, selector));
        });
        case DyyinConfirmShapeO: return imp_implementationWithBlock(^(id owner, id a) {
            NSArray *args = @[DyyinConfirmBox(a)];
            GATE(((void (*)(id, SEL, id))original)(owner, selector, ARG(0)));
        });
        case DyyinConfirmShapeOO: return imp_implementationWithBlock(^(id owner, id a, id b) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b)];
            GATE(((void (*)(id, SEL, id, id))original)(owner, selector, ARG(0), ARG(1)));
        });
        case DyyinConfirmShapeOOO: return imp_implementationWithBlock(^(id owner, id a, id b, id c) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c)];
            GATE(((void (*)(id, SEL, id, id, id))original)(owner, selector, ARG(0), ARG(1), ARG(2)));
        });
        case DyyinConfirmShapeOOOO: return imp_implementationWithBlock(^(id owner, id a, id b, id c, id d) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c), DyyinConfirmBox(d)];
            GATE(((void (*)(id, SEL, id, id, id, id))original)(owner, selector, ARG(0), ARG(1), ARG(2), ARG(3)));
        });
        case DyyinConfirmShapeOOOOO: return imp_implementationWithBlock(^(id owner, id a, id b, id c, id d, id e) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c), DyyinConfirmBox(d), DyyinConfirmBox(e)];
            GATE(((void (*)(id, SEL, id, id, id, id, id))original)(owner, selector, ARG(0), ARG(1), ARG(2), ARG(3), ARG(4)));
        });
        case DyyinConfirmShapeOOOOOOO: return imp_implementationWithBlock(^(id owner, id a, id b, id c, id d, id e, id f, id g) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c), DyyinConfirmBox(d), DyyinConfirmBox(e), DyyinConfirmBox(f), DyyinConfirmBox(g)];
            GATE(((void (*)(id, SEL, id, id, id, id, id, id, id))original)(owner, selector, ARG(0), ARG(1), ARG(2), ARG(3), ARG(4), ARG(5), ARG(6)));
        });
        case DyyinConfirmShapeOOOIOO: return imp_implementationWithBlock(^(id owner, id a, id b, id c, int secret, id e, id f) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c), @(secret), DyyinConfirmBox(e), DyyinConfirmBox(f)];
            GATE(((void (*)(id, SEL, id, id, id, int, id, id))original)(owner, selector, ARG(0), ARG(1), ARG(2), secret, ARG(4), ARG(5)));
        });
        case DyyinConfirmShapeOOOIBOO: return imp_implementationWithBlock(^(id owner, id a, id b, id c, int secret, BOOL fifa, id f, id g) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c), @(secret), @(fifa), DyyinConfirmBox(f), DyyinConfirmBox(g)];
            GATE(((void (*)(id, SEL, id, id, id, int, BOOL, id, id))original)(owner, selector, ARG(0), ARG(1), ARG(2), secret, fifa, ARG(5), ARG(6)));
        });
        case DyyinConfirmShapeOOOIOOOO: return imp_implementationWithBlock(^(id owner, id a, id b, id c, int secret, id e, id f, id g, id h) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c), @(secret), DyyinConfirmBox(e), DyyinConfirmBox(f), DyyinConfirmBox(g), DyyinConfirmBox(h)];
            GATE(((void (*)(id, SEL, id, id, id, int, id, id, id, id))original)(owner, selector, ARG(0), ARG(1), ARG(2), secret, ARG(4), ARG(5), ARG(6), ARG(7)));
        });
        case DyyinConfirmShapeOOOOOIBOOO: return imp_implementationWithBlock(^(id owner, id a, id b, id c, id d, id e, int secret, BOOL fifa, id h, id i, id j) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c), DyyinConfirmBox(d), DyyinConfirmBox(e), @(secret), @(fifa), DyyinConfirmBox(h), DyyinConfirmBox(i), DyyinConfirmBox(j)];
            GATE(((void (*)(id, SEL, id, id, id, id, id, int, BOOL, id, id, id))original)(owner, selector, ARG(0), ARG(1), ARG(2), ARG(3), ARG(4), secret, fifa, ARG(7), ARG(8), ARG(9)));
        });
        case DyyinConfirmShapeB: return imp_implementationWithBlock(^(id owner, BOOL a) {
            NSArray *args = @[@(a)];
            GATE(((void (*)(id, SEL, BOOL))original)(owner, selector, a));
        });
        case DyyinConfirmShapeQ: return imp_implementationWithBlock(^(id owner, unsigned long long a) {
            NSArray *args = @[@(a)];
            GATE(((void (*)(id, SEL, unsigned long long))original)(owner, selector, a));
        });
        case DyyinConfirmShapeS: return imp_implementationWithBlock(^(id owner, long long a) {
            NSArray *args = @[@(a)];
            GATE(((void (*)(id, SEL, long long))original)(owner, selector, a));
        });
        case DyyinConfirmShapeP: return imp_implementationWithBlock(^(id owner, CGPoint a) {
            NSArray *args = @[];
            GATE(((void (*)(id, SEL, CGPoint))original)(owner, selector, a));
        });
        case DyyinConfirmShapeBO: return imp_implementationWithBlock(^(id owner, BOOL a, id b) {
            NSArray *args = @[@(a), DyyinConfirmBox(b)];
            GATE(((void (*)(id, SEL, BOOL, id))original)(owner, selector, a, ARG(1)));
        });
        case DyyinConfirmShapeBOBO: return imp_implementationWithBlock(^(id owner, BOOL a, id b, BOOL c, id d) {
            NSArray *args = @[@(a), DyyinConfirmBox(b), @(c), DyyinConfirmBox(d)];
            GATE(((void (*)(id, SEL, BOOL, id, BOOL, id))original)(owner, selector, a, ARG(1), c, ARG(3)));
        });
        case DyyinConfirmShapeOOBO: return imp_implementationWithBlock(^(id owner, id a, id b, BOOL c, id d) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), @(c), DyyinConfirmBox(d)];
            GATE(((void (*)(id, SEL, id, id, BOOL, id))original)(owner, selector, ARG(0), ARG(1), c, ARG(3)));
        });
        case DyyinConfirmShapeOBO: return imp_implementationWithBlock(^(id owner, id a, BOOL b, id c) {
            NSArray *args = @[DyyinConfirmBox(a), @(b), DyyinConfirmBox(c)];
            GATE(((void (*)(id, SEL, id, BOOL, id))original)(owner, selector, ARG(0), b, ARG(2)));
        });
        case DyyinConfirmShapeOOQO: return imp_implementationWithBlock(^(id owner, id a, id b, unsigned long long c, id d) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), @(c), DyyinConfirmBox(d)];
            GATE(((void (*)(id, SEL, id, id, unsigned long long, id))original)(owner, selector, ARG(0), ARG(1), c, ARG(3)));
        });
        case DyyinConfirmShapeOQQO: return imp_implementationWithBlock(^(id owner, id a, unsigned long long b, unsigned long long c, id d) {
            NSArray *args = @[DyyinConfirmBox(a), @(b), @(c), DyyinConfirmBox(d)];
            GATE(((void (*)(id, SEL, id, unsigned long long, unsigned long long, id))original)(owner, selector, ARG(0), b, c, ARG(3)));
        });
        case DyyinConfirmShapeF7: return imp_implementationWithBlock(^(id owner, id a, id b, id c, id d, id e, id f, double padding) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c), DyyinConfirmBox(d), DyyinConfirmBox(e), DyyinConfirmBox(f), @(padding)];
            GATE(((void (*)(id, SEL, id, id, id, id, id, id, double))original)(owner, selector, ARG(0), ARG(1), ARG(2), ARG(3), ARG(4), ARG(5), padding));
        });
        case DyyinConfirmShapeF9: return imp_implementationWithBlock(^(id owner, id a, id b, id c, id d, id e, id f, double padding, BOOL force, id view) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c), DyyinConfirmBox(d), DyyinConfirmBox(e), DyyinConfirmBox(f), @(padding), @(force), DyyinConfirmBox(view)];
            GATE(((void (*)(id, SEL, id, id, id, id, id, id, double, BOOL, id))original)(owner, selector, ARG(0), ARG(1), ARG(2), ARG(3), ARG(4), ARG(5), padding, force, ARG(8)));
        });
        case DyyinConfirmShapeF11: return imp_implementationWithBlock(^(id owner, id a, id b, id c, id d, id e, id f, id g, double padding, BOOL force, id view, BOOL block) {
            NSArray *args = @[DyyinConfirmBox(a), DyyinConfirmBox(b), DyyinConfirmBox(c), DyyinConfirmBox(d), DyyinConfirmBox(e), DyyinConfirmBox(f), DyyinConfirmBox(g), @(padding), @(force), DyyinConfirmBox(view), @(block)];
            GATE(((void (*)(id, SEL, id, id, id, id, id, id, id, double, BOOL, id, BOOL))original)(owner, selector, ARG(0), ARG(1), ARG(2), ARG(3), ARG(4), ARG(5), ARG(6), padding, force, ARG(9), block));
        });
    }
#undef GATE
#undef ARG
    return NULL;
}

static BOOL DyyinConfirmFeedAction(id button, DyyinConfirmActionType *action) {
    for (NSString *key in @[@"accessibilityLabel", @"accessibilityIdentifier", @"imageNameString"]) {
        id text = DyyinConfirmRead(button, key);
        if (![text isKindOfClass:NSString.class]) continue;
        NSString *lower = [text lowercaseString];
        if ([text containsString:@"收藏"] || [lower containsString:@"favorite"] || [lower containsString:@"collect"]) {
            *action = DyyinConfirmActionFavorite; return YES;
        }
        if ([text containsString:@"点赞"] || [lower containsString:@"digg"] || [lower containsString:@"icon_like"]) {
            *action = DyyinConfirmActionLike; return YES;
        }
    }
    return NO;
}

static void DyyinConfirmInstallFeedButtonHook(void) {
    static BOOL installed[2];
    NSArray *classes = @[@"AWEFeedVideoButton", @"AWEFeedRelatedVideoCardInteractionButton"];
    for (NSUInteger index = 0; index < classes.count; index++) {
        if (installed[index]) continue;
        Class cls = NSClassFromString(classes[index]);
        SEL selector = NSSelectorFromString(@"touchUpInsideBlock");
        Method method = class_getInstanceMethod(cls, selector);
        if (!method) continue;
        NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (signature.methodReturnType[0] != '@' || signature.numberOfArguments != 2) continue;
        IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^id(id owner) {
            id callback = ((id (*)(id, SEL))original)(owner, selector);
            NSMethodSignature *blockSignature = DyyinConfirmBlockSignature(callback);
            if (!blockSignature || blockSignature.methodReturnType[0] != 'v' || blockSignature.numberOfArguments != 1) return callback;
            dispatch_block_t block = [callback copy];
            __weak id weakOwner = owner;
            return [^{
                id button = weakOwner;
                if (!button) return;
                DyyinConfirmActionType action;
                if (!DyyinConfirmFeedAction(button, &action) || !DyyinConfirmEnabled(action)) { block(); return; }
                DyyinConfirmGuard(action, DyyinConfirmIntentToggle, button, nil, ^{
                    if (((id (*)(id, SEL))original)(button, selector) != block) {
                        [DyyinConfirmPromptV103 showStaleNotice];
                        return;
                    }
                    block();
                }, nil, nil);
            } copy];
        });
        class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method));
        installed[index] = YES;
    }
}

void DyyinInstallConfirmationHooks(void) {
    static BOOL installed[sizeof(DyyinConfirmHooks) / sizeof(DyyinConfirmHooks[0])];
    NSUInteger added = 0;
    for (NSUInteger i = 0; i < sizeof(DyyinConfirmHooks) / sizeof(DyyinConfirmHooks[0]); i++) {
        if (installed[i]) continue;
        const DyyinConfirmHook *hook = &DyyinConfirmHooks[i];
        Class cls = NSClassFromString(@(hook->className));
        if (!cls) continue;
        BOOL isClassMethod = hook->selectorName[0] == '+';
        if (isClassMethod) cls = object_getClass(cls);
        SEL selector = sel_registerName(hook->selectorName + (isClassMethod ? 1 : 0));
        Method method = class_getInstanceMethod(cls, selector);
        if (!method) continue;
        if (!DyyinConfirmMatches(method, hook->shape)) {
            installed[i] = YES;
            NSLog(@"[dyyin] Signature mismatch: %s %s", hook->className, hook->selectorName);
            continue;
        }
        IMP replacement = DyyinConfirmReplacement(hook, selector, method_getImplementation(method));
        if (!replacement) continue;
        class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method));
        installed[i] = YES;
        added++;
    }
    DyyinConfirmInstallFeedButtonHook();
    if (added) NSLog(@"[dyyin] Installed %lu action hooks", (unsigned long)added);
}
