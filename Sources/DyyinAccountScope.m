// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinAccountScope.h"
#import <objc/runtime.h>
#import <objc/message.h>
#include <string.h>

NSNotificationName const DyyinAccountScopeChangedNotification = @"dyyin.AccountScopeChanged";
static NSString *DyyinScopeAccount;
static NSUInteger DyyinScopeEpoch = 1;
static NSUInteger DyyinScopeMutations;
static BOOL DyyinScopeNotificationPending;
static _Thread_local BOOL DyyinScopeReading;
static NSObject *DyyinScopeLock(void) {
    static NSObject *lock; static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; }); return lock;
}
static const char *DyyinScopeType(const char *type) {
    while (*type && strchr("rnNoORV", *type)) type++;
    return type;
}
static BOOL DyyinScopeMethod(id receiver, SEL selector, const char *result, const char *argument) {
    Method method = class_getInstanceMethod(object_getClass(receiver), selector);
    if (!method || method_getNumberOfArguments(method) != (argument ? 3u : 2u)) return NO;
    char type[64]; method_getReturnType(method, type, sizeof(type));
    if (strcmp(DyyinScopeType(type), result)) return NO;
    if (argument) { method_getArgumentType(method, 2, type, sizeof(type)); if (strcmp(DyyinScopeType(type), argument)) return NO; }
    return YES;
}
static BOOL DyyinScopeBool(id service, NSString *name, BOOL *value) {
    SEL selector = NSSelectorFromString(name);
    if (!DyyinScopeMethod(service, selector, "B", NULL) && !DyyinScopeMethod(service, selector, "c", NULL)) return NO;
    *value = ((BOOL (*)(id, SEL))objc_msgSend)(service, selector); return YES;
}
static BOOL DyyinScopeReady(id service) {
    BOOL login = NO, switching = YES, logout = YES, loginFlow = YES;
    return DyyinScopeBool(service, @"isLogin", &login) && login &&
        DyyinScopeBool(service, @"isSwitchingAccount", &switching) && !switching &&
        DyyinScopeBool(service, @"inLogoutProcedure", &logout) && !logout &&
        DyyinScopeBool(service, @"inLoginProcedureOpt", &loginFlow) && !loginFlow;
}
static NSString *DyyinScopeReadNative(void) {
    Class cls = NSClassFromString(@"AWEUserService"); SEL shared = NSSelectorFromString(@"sharedService");
    if (!DyyinScopeMethod(cls, shared, "@", NULL)) return @"";
    @try {
        id service = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
        SEL selector = NSSelectorFromString(@"userID");
        if (!DyyinScopeReady(service) || !DyyinScopeMethod(service, selector, "@", NULL)) return @"";
        id value = ((id (*)(id, SEL))objc_msgSend)(service, selector);
        NSString *uid = [value isKindOfClass:NSString.class] ? [value copy] :
            [value isKindOfClass:NSNumber.class] ? [value stringValue] : @"";
        if (!uid.length || uid.length > 80 || [uid isEqual:@"0"] ||
            [uid rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location != NSNotFound) return @"";

        id checked = ((id (*)(id, SEL))objc_msgSend)(service, selector);
        NSString *check = [checked isKindOfClass:NSString.class] ? checked :
            [checked isKindOfClass:NSNumber.class] ? [checked stringValue] : @"";
        return [uid isEqual:check] && DyyinScopeReady(service) ? uid : @"";
    } @catch (__unused NSException *exception) { return @""; }
}
static void DyyinScopeQueueNotification(void) {
    @synchronized (DyyinScopeLock()) {
        if (DyyinScopeNotificationPending) return;
        DyyinScopeNotificationPending = YES;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        @synchronized (DyyinScopeLock()) { DyyinScopeNotificationPending = NO; }
        [NSNotificationCenter.defaultCenter postNotificationName:DyyinAccountScopeChangedNotification object:nil];
    });
}
NSString *DyyinAccountScopeCurrentID(void) {
    if (DyyinScopeReading) return @"";
    DyyinScopeReading = YES;
    @try {
        NSUInteger epoch;
        @synchronized (DyyinScopeLock()) {
            if (DyyinScopeMutations) return @"";
            epoch = DyyinScopeEpoch;
        }

        NSString *account = DyyinScopeReadNative();
        BOOL changed = NO;
        @synchronized (DyyinScopeLock()) {
            if (DyyinScopeMutations || epoch != DyyinScopeEpoch) return @"";
            changed = ![(DyyinScopeAccount ?: @"") isEqual:account];
            if (changed) { DyyinScopeAccount = [account copy]; DyyinScopeEpoch++; }
        }
        if (changed) DyyinScopeQueueNotification();
        return account;
    } @finally { DyyinScopeReading = NO; }
}
NSString *DyyinAccountScopeKnownID(void) {
    return DyyinAccountScopeCaptureKnownID(NULL);
}
NSString *DyyinAccountScopeCaptureKnownID(NSUInteger *generation) {
    @synchronized (DyyinScopeLock()) {
        if (generation) *generation = DyyinScopeEpoch;
        return DyyinScopeAccount ?: @"";
    }
}
NSUInteger DyyinAccountScopeGeneration(void) {
    (void)DyyinAccountScopeCurrentID();
    @synchronized (DyyinScopeLock()) { return DyyinScopeEpoch; }
}
BOOL DyyinAccountScopeMatches(NSString *account, NSUInteger generation) {
    if (!account.length || ![account isEqual:DyyinAccountScopeCurrentID()]) return NO;
    @synchronized (DyyinScopeLock()) { return generation == DyyinScopeEpoch && [account isEqual:DyyinScopeAccount]; }
}
static NSMutableSet *DyyinScopeHooks;
static void DyyinScopeBeginMutation(void) {
    @synchronized (DyyinScopeLock()) {
        DyyinScopeMutations++; DyyinScopeAccount = @""; DyyinScopeEpoch++;
    }
    DyyinScopeQueueNotification();
}
static void DyyinScopeEndMutation(void) {
    @synchronized (DyyinScopeLock()) { if (DyyinScopeMutations) DyyinScopeMutations--; }
    (void)DyyinAccountScopeCurrentID();
}
static void DyyinScopeHook(NSString *className, NSString *selectorName, BOOL booleanArgument) {
    Class cls = NSClassFromString(className); SEL selector = NSSelectorFromString(selectorName);
    NSString *key = [className stringByAppendingFormat:@".%@", selectorName];
    if ([DyyinScopeHooks containsObject:key]) return;
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 3) return;
    char type[64]; method_getReturnType(method, type, sizeof(type));
    if (strcmp(DyyinScopeType(type), "v")) return;
    method_getArgumentType(method, 2, type, sizeof(type));
    if (booleanArgument ? strcmp(DyyinScopeType(type), "B") && strcmp(DyyinScopeType(type), "c") : strcmp(DyyinScopeType(type), "@")) return;
    IMP original = method_getImplementation(method), replacement;
    if (booleanArgument) replacement = imp_implementationWithBlock(^(id receiver, BOOL value) {
        DyyinScopeBeginMutation();
        @try { ((void (*)(id, SEL, BOOL))original)(receiver, selector, value); }
        @finally { DyyinScopeEndMutation(); }
    });
    else replacement = imp_implementationWithBlock(^(id receiver, id value) {
        DyyinScopeBeginMutation();
        @try { ((void (*)(id, SEL, id))original)(receiver, selector, value); }
        @finally { DyyinScopeEndMutation(); }
    });
    if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method)))
        method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
    [DyyinScopeHooks addObject:key];
}
static void DyyinScopeInstallHooks(void) {
    @synchronized (DyyinScopeLock()) {
        if (!DyyinScopeHooks) DyyinScopeHooks = [NSMutableSet new];
        DyyinScopeHook(@"DYUserServiceImp", @"setIsSwitchingAccount:", YES);
        DyyinScopeHook(@"AWEUserContextManager", @"setInLoginProcedure:", YES);
        DyyinScopeHook(@"AWEUserContextManager", @"setInLogoutProcedure:", YES);
        DyyinScopeHook(@"DYUserServiceImp", @"didFinishLoginWithUid:", NO);
        DyyinScopeHook(@"DYUserServiceImp", @"didFinishLogoutWithUid:", NO);
    }
    (void)DyyinAccountScopeCurrentID();
}
void DyyinInstallAccountScope(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses])
                if ([@[@"AWEUserService", @"DYUserServiceImp", @"AWEUserContextManager"] containsObject:name]) {
                    dispatch_async(dispatch_get_main_queue(), ^{ DyyinScopeInstallHooks(); }); break;
                }
        }];
    });
    DyyinScopeInstallHooks();
}
