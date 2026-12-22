// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCaptionSearch.h"
#import "DyyinCore.h"
#import <string.h>

static NSMutableSet<NSString *> *DyyinCaptionSearchHooks;

static BOOL DyyinCaptionIsSearchRoute(id value) {
    NSString *string=nil;
    @try {
        if ([value isKindOfClass:NSURL.class]) string=[value absoluteString];
        else if ([value isKindOfClass:NSString.class]) string=value;
        if (!string.length) return NO;

        NSRange tail=[string rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"?#"]];
        NSString *route=tail.location==NSNotFound ? string : [string substringToIndex:tail.location];
        NSURLComponents *parts=[NSURLComponents componentsWithString:route];
        if (![[parts.scheme lowercaseString] isEqualToString:@"aweme"] || parts.user || parts.password || parts.port) return NO;
        NSString *host=[parts.host lowercaseString],*path=parts.path ?: @"";
        if ([host isEqualToString:@"search"]) return !path.length || [path isEqualToString:@"/"];
        if ([host isEqualToString:@"challenge"] || [host isEqualToString:@"hotspot"])
            return [path isEqualToString:@"/detail"] || [path hasPrefix:@"/detail/"];
    } @catch (__unused NSException *exception) {}
    return NO;
}
static BOOL DyyinCaptionBlocksRoute(id value) {
    return DyyinBool(@"caption.disableSearchJump") && DyyinCaptionIsSearchRoute(value);
}
static BOOL DyyinCaptionMethodMatches(Method method,NSUInteger arguments,BOOL range) {
    if (!method || method_getNumberOfArguments(method)!=arguments+2) return NO;
    char type[128]={0}; method_getReturnType(method,type,sizeof(type));
    if (strcmp(type+strspn(type,"rnNoORV"),"v")) return NO;
    for (NSUInteger i=0;i<arguments;i++) {
        method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
        const char *actual=type+strspn(type,"rnNoORV");
        if (range && i==arguments-1) {
            if (strcmp(actual,@encode(NSRange))) return NO;
        } else if (strcmp(actual,"@")) return NO;
    }
    return YES;
}
static void DyyinCaptionInstall(NSString *className,NSString *name,NSUInteger arguments,NSUInteger urlIndex,BOOL range) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    if ([DyyinCaptionSearchHooks containsObject:key]) return;
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(name);
    if (!DyyinCaptionMethodMatches(class_getInstanceMethod(cls,selector),arguments,range)) return;
    __block IMP original=NULL; IMP replacement=NULL;
    if (arguments==1) {
        replacement=imp_implementationWithBlock(^(id owner,id url) {
            if (!DyyinCaptionBlocksRoute(url)) ((void (*)(id,SEL,id))original)(owner,selector,url);
        });
    } else if (arguments==3 && range) {
        replacement=imp_implementationWithBlock(^(id owner,id text,id url,NSRange textRange) {
            if (!DyyinCaptionBlocksRoute(url)) ((void (*)(id,SEL,id,id,NSRange))original)(owner,selector,text,url,textRange);
        });
    } else if (arguments==3) {
        replacement=imp_implementationWithBlock(^(id owner,id first,id second,id third) {
            if (!DyyinCaptionBlocksRoute(urlIndex==0 ? first : second))
                ((void (*)(id,SEL,id,id,id))original)(owner,selector,first,second,third);
        });
    }
    if (!replacement) return;
    BOOL installed=DyyinHook(cls,selector,replacement,&original);
    if (installed) [DyyinCaptionSearchHooks addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"CaptionSearch." stringByAppendingString:key],installed);
}
static void DyyinCaptionInstallKnownHooks(void) {
    if (!DyyinBool(@"caption.disableSearchJump")) return;
    NSString *vm=@"AWEPlayInteractionDescriptionElementViewModel";

    for (NSString *name in @[@"onDescriptionLabelClicked:url:extraInfo:",
        @"interactor_onDescriptionLabelClicked:url:extraInfo:",@"router_onDescriptionLabelClicked:url:extraInfo:"])
        DyyinCaptionInstall(vm,name,3,1,NO);
    DyyinCaptionInstall(vm,@"touchBeganForSearchViewControllerURL:",1,0,NO);
    DyyinCaptionInstall(vm,@"onAdDescriptionClicked:url:range:",3,1,YES);
    DyyinCaptionInstall(vm,@"onAdDescriptionClickedWithAttributeString:url:range:",3,1,YES);
    DyyinCaptionInstall(@"AWEPlayInteractionDescriptionEntityWordController",
        @"preInitRequestForDescriptionLabelWithURL:parserContext:descriptionExtraModel:",3,0,NO);
}
void DyyinInstallCaptionSearch(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallCaptionSearch(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DyyinCaptionSearchHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if (!key.length || [key isEqualToString:@"caption.disableSearchJump"]) DyyinCaptionInstallKnownHooks();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([name isEqualToString:@"AWEPlayInteractionDescriptionElementViewModel"] ||
                    [name isEqualToString:@"AWEPlayInteractionDescriptionEntityWordController"]) {
                    dispatch_async(dispatch_get_main_queue(),^{ DyyinCaptionInstallKnownHooks(); }); break;
                }
            }
        }];
    });
    DyyinCaptionInstallKnownHooks();
}
