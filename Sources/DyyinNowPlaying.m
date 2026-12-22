// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinNowPlaying.h"
#import "DyyinCore.h"
#import <dlfcn.h>
#import <string.h>

static NSString *const DyyinNowPlayingPreferenceKey = @"playback.hideNowPlaying";
static BOOL DyyinNowPlayingHidden;
static _Thread_local BOOL DyyinNowPlayingClearing;
static NSRecursiveLock *DyyinNowPlayingLock;
static NSHashTable *DyyinNowPlayingCenters;
static IMP DyyinNowPlayingOriginalSetter;
static BOOL DyyinNowPlayingHookInstalled;

static const char *DyyinNowPlayingSkipTypeQualifiers(const char *type) {
    while (*type && strchr("rnNoORV", *type)) type++;
    return type;
}

static BOOL DyyinNowPlayingTypeIs(Method method, char resultType, const char *argumentTypes) {
    if (!method || method_getNumberOfArguments(method) != strlen(argumentTypes) + 2) return NO;

    char type[32] = {0};
    method_getReturnType(method, type, sizeof(type));
    char actualResult = DyyinNowPlayingSkipTypeQualifiers(type)[0];
    if (resultType == 'B' ? (actualResult != 'B' && actualResult != 'c') : actualResult != resultType) return NO;

    for (unsigned int index = 0; argumentTypes[index]; index++) {
        memset(type, 0, sizeof(type));
        method_getArgumentType(method, index + 2, type, sizeof(type));
        char actualArgument = DyyinNowPlayingSkipTypeQualifiers(type)[0];
        if (argumentTypes[index] == 'B' ? (actualArgument != 'B' && actualArgument != 'c') : actualArgument != argumentTypes[index]) return NO;
    }
    return YES;
}

static BOOL DyyinNowPlayingObjectFactoryIsValid(Class cls, SEL selector) {
    Method method = class_getClassMethod(cls, selector);
    return DyyinNowPlayingTypeIs(method, '@', "");
}

static id DyyinNowPlayingFactoryInstance(Class cls) {
    for (NSString *name in @[@"sharedManager", @"sharedInstance", @"defaultCenter", @"shared", @"defaultManager"]) {
        SEL selector = NSSelectorFromString(name);
        if (!DyyinNowPlayingObjectFactoryIsValid(cls, selector)) continue;

        @try {
            id instance = ((id (*)(id, SEL))objc_msgSend)(cls, selector);
            if (instance) return instance;
        } @catch (__unused NSException *exception) {
        }
    }
    return nil;
}

static BOOL DyyinNowPlayingInvokeRefresh(id instance, NSString *name, BOOL force) {
    if (!instance) return NO;
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(instance), selector);
    if (!method) method = class_getInstanceMethod([instance class], selector);

    BOOL takesForce = [name isEqualToString:@"refreshNowPlayingInfoIsForce:"];
    if (takesForce ? !DyyinNowPlayingTypeIs(method, 'v', "B") : !DyyinNowPlayingTypeIs(method, 'v', "")) {
        return NO;
    }

    @try {
        if (takesForce) ((void (*)(id, SEL, BOOL))objc_msgSend)(instance, selector, force);
        else ((void (*)(id, SEL))objc_msgSend)(instance, selector);
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static void DyyinNowPlayingRefreshHost(void) {
    NSArray<NSArray<NSString *> *> *refreshMethods = @[
        @[@"AWENowPlayingInfoCenter", @"refreshNowPlayingInfo"],
        @[@"AWEFeedBackgroundPlayManager", @"refreshNowPlayingInfoIsForce:", @"refreshNowPlayingInfo", @"updateNowPlayingInfoPlayback"],
        @[@"AWEAwemeBackgroundPlayModule", @"refreshNowPlayingInfoIfNeeded", @"updateNowPlayingInfoPlayback"]
    ];

    for (NSArray<NSString *> *provider in refreshMethods) {
        Class cls = NSClassFromString(provider.firstObject);
        id instance = DyyinNowPlayingFactoryInstance(cls);
        for (NSUInteger index = 1; index < provider.count; index++) {
            if (DyyinNowPlayingInvokeRefresh(instance, provider[index], YES)) return;
        }
    }
}

static void DyyinNowPlayingClearSystemInfo(void) {
    if (!DyyinNowPlayingOriginalSetter || DyyinNowPlayingClearing) return;

    Class centerClass = NSClassFromString(@"MPNowPlayingInfoCenter");
    SEL factory = @selector(defaultCenter);
    if (!centerClass || !DyyinNowPlayingObjectFactoryIsValid(centerClass, factory)) return;

    @try {
        id center = ((id (*)(id, SEL))objc_msgSend)(centerClass, factory);
        if (center) [DyyinNowPlayingCenters addObject:center];

        DyyinNowPlayingClearing = YES;
        @try {
            for (id activeCenter in DyyinNowPlayingCenters.allObjects) {
                ((void (*)(id, SEL, id))DyyinNowPlayingOriginalSetter)(activeCenter, @selector(setNowPlayingInfo:), nil);
            }
        } @finally {
            DyyinNowPlayingClearing = NO;
        }
    } @catch (__unused NSException *exception) {
        DyyinNowPlayingClearing = NO;
    }
}

static void DyyinNowPlayingApplyCurrentPreference(void) {
    [DyyinNowPlayingLock lock];
    BOOL hidden = DyyinBool(DyyinNowPlayingPreferenceKey);
    BOOL wasHidden = DyyinNowPlayingHidden;
    DyyinNowPlayingHidden = hidden;
    if (hidden) DyyinNowPlayingClearSystemInfo();
    [DyyinNowPlayingLock unlock];
    if (wasHidden && !hidden) DyyinNowPlayingRefreshHost();
}

void DyyinRefreshNowPlaying(void) {
    if (NSThread.isMainThread) {
        DyyinNowPlayingApplyCurrentPreference();
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinNowPlayingApplyCurrentPreference(); });
    }
}

void DyyinInstallNowPlayingHooks(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallNowPlayingHooks(); });
        return;
    }

    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinNowPlayingLock = [NSRecursiveLock new];
        DyyinNowPlayingCenters = [NSHashTable weakObjectsHashTable];

        (void)dlopen("/System/Library/Frameworks/MediaPlayer.framework/MediaPlayer", RTLD_LAZY | RTLD_LOCAL);

        Class centerClass = NSClassFromString(@"MPNowPlayingInfoCenter");
        SEL selector = @selector(setNowPlayingInfo:);
        Method method = class_getInstanceMethod(centerClass, selector);
        BOOL validSignature = DyyinNowPlayingTypeIs(method, 'v', "@");
        if (validSignature) {
            __block IMP original = NULL;
            IMP replacement = imp_implementationWithBlock(^void(id center, NSDictionary *info) {
                [DyyinNowPlayingLock lock];
                @try {
                    [DyyinNowPlayingCenters addObject:center];
                    if (DyyinNowPlayingClearing) return;
                    if (!DyyinNowPlayingHidden) {
                        ((void (*)(id, SEL, id))original)(center, selector, info);
                        return;
                    }

                    BOOL wasClearing = DyyinNowPlayingClearing;
                    DyyinNowPlayingClearing = YES;
                    @try {
                        ((void (*)(id, SEL, id))original)(center, selector, nil);
                    } @finally {
                        DyyinNowPlayingClearing = wasClearing;
                    }
                } @finally {
                    [DyyinNowPlayingLock unlock];
                }
            });

            DyyinNowPlayingHookInstalled = DyyinHook(centerClass, selector, replacement, &original);
            if (DyyinNowPlayingHookInstalled) DyyinNowPlayingOriginalSetter = original;
            else imp_removeBlock(replacement);
        }
        DyyinRecordHook(@"抖音功能优化 播放 / 隐藏系统播放信息", DyyinNowPlayingHookInstalled);

        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key = note.userInfo[@"key"];
                if (!key.length || [key isEqualToString:DyyinNowPlayingPreferenceKey]) {
                    DyyinNowPlayingApplyCurrentPreference();
                }
            }];

        DyyinNowPlayingApplyCurrentPreference();
    });
}
