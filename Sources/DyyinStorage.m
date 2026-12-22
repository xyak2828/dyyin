// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinStorage.h"
#import <objc/runtime.h>
#import <string.h>

static id DyyinStorageValue(id object, NSString *key) {
    @try { return [object valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}
static BOOL DyyinStorageContains(NSArray *sections, NSString *identifier) {
    for (id section in sections) {
        id items=DyyinStorageValue(section,@"itemArray");
        if (![items isKindOfClass:NSArray.class]) continue;
        for (id item in items)
            if ([DyyinStorageValue(item,@"identifier") isEqual:identifier]) return YES;
    }
    return NO;
}
static char DyyinStorageType(const char *type) {
    while (type && *type && strchr("rnNoORV",*type)) type++;
    return type ? *type : 0;
}
static IMP DyyinStorageMethod(Class cls, SEL selector, char result, const char *arguments) {
    Method method=class_getClassMethod(cls,selector);
    if (!method) return NULL;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    char actual=DyyinStorageType(signature.methodReturnType);
    if (result=='B' ? (actual!='B' && actual!='c') : actual!=result) return NULL;
    if (signature.numberOfArguments!=strlen(arguments)+2) return NULL;
    for (NSUInteger i=0;arguments[i];i++) {
        actual=DyyinStorageType([signature getArgumentTypeAtIndex:i+2]);
        if (arguments[i]=='B' ? (actual!='B' && actual!='c') : actual!=arguments[i]) return NULL;
    }
    return method_getImplementation(method);
}
NSArray *DyyinStorageSections(id viewModel, NSArray *sections) {
    if (!NSThread.isMainThread || !viewModel || ![sections isKindOfClass:NSArray.class]) return sections;
    Class harvester=NSClassFromString(@"DPOHarvester");
    if (!harvester || !DyyinStorageContains(sections,@"dyyin.Settings")) return sections;
    SEL handle=NSSelectorFromString(@"handleMainViewModel:sections:");
    SEL collected=NSSelectorFromString(@"isCollectedIdentifier:");
    SEL force=NSSelectorFromString(@"setForceNextHarvest:");
    IMP process=DyyinStorageMethod(harvester,handle,'@',"@@");
    IMP known=DyyinStorageMethod(harvester,collected,'B',"@");
    IMP request=DyyinStorageMethod(harvester,force,'v',"B");
    if (!process || !known || !request) return sections;
    static BOOL processing;
    if (processing) return sections;
    processing=YES;

    id ownSection=nil; NSArray *ownItems=nil;
    for (id section in sections) {
        if (DyyinStorageContains(@[section],@"dyyin.Settings")) {
            ownSection=section; ownItems=[DyyinStorageValue(section,@"itemArray") copy]; break;
        }
    }
    BOOL forced=NO;
    @try {

        if (!((BOOL (*)(id,SEL,id))known)(harvester,collected,@"dyyin.Settings")) {
            forced=YES;
            ((void (*)(id,SEL,BOOL))request)(harvester,force,YES);
        }
        id result=((id (*)(id,SEL,id,id))process)(harvester,handle,viewModel,sections);
        if ([result isKindOfClass:NSArray.class] &&
            DyyinStorageContains(result,@"com.dpo.pluginnest.entry") &&
            !DyyinStorageContains(result,@"dyyin.Settings") &&
            ((BOOL (*)(id,SEL,id))known)(harvester,collected,@"dyyin.Settings")) return result;
    } @catch (__unused NSException *exception) {

    } @finally {
        if (forced) { @try { ((void (*)(id,SEL,BOOL))request)(harvester,force,NO); } @catch (__unused NSException *exception) {} }
        processing=NO;
    }
    if (ownSection && ownItems) {
        @try { [ownSection setValue:ownItems forKey:@"itemArray"]; } @catch (__unused NSException *exception) {}
    }
    return sections;
}
