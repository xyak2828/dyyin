// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinProfilePrivacy.h"
#import "DyyinViewHistory.h"
#import "DyyinCore.h"
#import <string.h>

static NSMutableSet<NSString *> *DyyinProfileHooks;

static const char *DyyinProfileUnqualified(const char *type) {
    return type ? type + strspn(type,"rnNoORV") : "";
}
static BOOL DyyinProfileMethodMatches(Method method, char result, NSUInteger arguments, BOOL completion) {
    if (!method || method_getNumberOfArguments(method)!=arguments+2) return NO;
    char type[96]={0};
    method_getReturnType(method,type,sizeof(type));

    if (*DyyinProfileUnqualified(type)!=result) return NO;
    for (NSUInteger i=0;i<arguments;i++) {
        method_getArgumentType(method,(unsigned int)i+2,type,sizeof(type));
        const char *actual=DyyinProfileUnqualified(type);
        if (*actual!='@' || (completion && i==arguments-1 && actual[1]!='?')) return NO;
    }
    return YES;
}
static BOOL DyyinProfileIsBlock(id object) {
    for (Class cls=object_getClass(object);cls;cls=class_getSuperclass(cls)) {
        const char *name=class_getName(cls);
        if (!strcmp(name,"NSBlock") || !strcmp(name,"GSBlock") ||
            !strcmp(name,"__NSGlobalBlock__") || !strcmp(name,"__NSMallocBlock__") || !strcmp(name,"__NSStackBlock__") ||
            !strcmp(name,"_NSConcreteGlobalBlock") || !strcmp(name,"_NSConcreteMallocBlock") || !strcmp(name,"_NSConcreteStackBlock")) return YES;
    }
    return NO;
}
static BOOL DyyinProfileBooleanCompletion(id completion) {
    if (!completion) return YES;
    if (!DyyinProfileIsBlock(completion)) return NO;

    struct BlockLayout { void *isa; int flags,reserved; void *invoke; void *descriptor; };
    const struct BlockLayout *block=(__bridge const void *)completion;
    if (!(block->flags&(1U<<30)) || !block->descriptor) return NO;
    const unsigned char *descriptor=block->descriptor;
    descriptor+=sizeof(unsigned long)*2;
    if (block->flags&(1U<<25)) descriptor+=sizeof(void *)*2;
    const char *type=*(const char *const *)descriptor;
    if (!type || strnlen(type,128)==128) return NO;
    type=DyyinProfileUnqualified(type);
    if (*type++!='v') return NO;
    type+=strspn(type,"0123456789");
    if (*type!='@' || type[1]!='?') return NO;
    type+=2; type+=strspn(type,"0123456789");
    type=DyyinProfileUnqualified(type);
    if (*type!='B' && *type!='c') return NO;
    type++; type+=strspn(type,"0123456789");
    return !*type;
}
static BOOL DyyinProfileCancelUpload(id completion) {
    if (!DyyinBool(@"privacy.disableVisitUpload")) return NO;

    if (completion && DyyinProfileBooleanCompletion(completion)) {

        void (^finished)(BOOL)=[completion copy];
        dispatch_async(dispatch_get_main_queue(),^{ finished(NO); });
    }
    return YES;
}
static void DyyinProfileInstallLanding(NSString *className, NSString *methodName) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,methodName];
    if ([DyyinProfileHooks containsObject:key]) return;
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(methodName);
    if (!DyyinProfileMethodMatches(class_getInstanceMethod(cls,selector),'q',0,NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^long long(id owner) {
        if (DyyinBool(@"profile.defaultWorks")) return 0;
        return ((long long (*)(id,SEL))original)(owner,selector);
    });
    BOOL installed=DyyinHook(cls,selector,replacement,&original);
    if (installed) [DyyinProfileHooks addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"ProfilePrivacy." stringByAppendingString:key],installed);
}
static void DyyinProfileInstallUpload(NSString *className, NSString *methodName, BOOL classMethod, NSUInteger arguments, BOOL completion) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,methodName];
    if ([DyyinProfileHooks containsObject:key]) return;
    Class cls=NSClassFromString(className); if (classMethod) cls=object_getClass(cls);
    SEL selector=NSSelectorFromString(methodName);
    if (!DyyinProfileMethodMatches(class_getInstanceMethod(cls,selector),'v',arguments,completion)) return;
    __block IMP original=NULL; IMP replacement=NULL;
    if (arguments==1) {
        replacement=imp_implementationWithBlock(^(id owner,id value) {
            if (DyyinProfileCancelUpload(nil)) return;
            ((void (*)(id,SEL,id))original)(owner,selector,value);
        });
    } else if (arguments==2) {
        replacement=imp_implementationWithBlock(^(id owner,id first,id second) {
            if (DyyinProfileCancelUpload(completion ? second : nil)) return;
            ((void (*)(id,SEL,id,id))original)(owner,selector,first,second);
        });
    } else if (arguments==3 && completion) {
        replacement=imp_implementationWithBlock(^(id owner,id first,id second,id finished) {
            if (DyyinProfileCancelUpload(finished)) return;
            ((void (*)(id,SEL,id,id,id))original)(owner,selector,first,second,finished);
        });
    }
    if (!replacement) return;
    BOOL installed=DyyinHook(cls,selector,replacement,&original);
    if (installed) [DyyinProfileHooks addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"ProfilePrivacy." stringByAppendingString:key],installed);
}
static void DyyinProfileInstallKnownHooks(void) {
    if (DyyinBool(@"profile.defaultWorks")) {
        DyyinProfileInstallLanding(@"AWEUserTabListModel",@"profileLandingTab");

        DyyinProfileInstallLanding(@"AWEUserProfileTabHelper",@"landingTabType");
    }
    if (!DyyinBool(@"privacy.disableVisitUpload")) return;

    static BOOL transportInstalled=NO;
    if (!transportInstalled) { DyyinInstallViewHistory(); transportInstalled=YES; }

    DyyinProfileInstallUpload(@"AWEProfileUserDetailComponent",@"reportUserDetailVisitIfNeeded:",NO,1,NO);
    DyyinProfileInstallUpload(@"AWEProfileRecordHelper",@"postProfileRecordWithParams:",YES,1,NO);
    DyyinProfileInstallUpload(@"AWEProfileRecordHelper",@"postProfileRecordWithParams:completionBlock:",YES,2,YES);
    DyyinProfileInstallUpload(@"AWEProfileRecordHelper",@"postProfileRecordWithKey:valueDic:",YES,2,NO);
    DyyinProfileInstallUpload(@"AWEProfileRecordHelper",@"postProfileRecordWithKey:valueDic:completionBlock:",YES,3,YES);
}
void DyyinInstallProfilePrivacy(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallProfilePrivacy(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DyyinProfileHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if (!key.length || [key isEqual:@"profile.defaultWorks"] || [key isEqual:@"privacy.disableVisitUpload"])
                    DyyinProfileInstallKnownHooks();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([name isEqual:@"AWEUserTabListModel"] || [name isEqual:@"AWEUserProfileTabHelper"] ||
                    [name isEqual:@"AWEProfileRecordHelper"] || [name isEqual:@"AWEProfileUserDetailComponent"]) {
                    dispatch_async(dispatch_get_main_queue(),^{ DyyinProfileInstallKnownHooks(); }); break;
                }
            }
        }];
    });
    DyyinProfileInstallKnownHooks();
}
