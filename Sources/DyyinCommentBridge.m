// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCommentBridge.h"
#import "DyyinCommentBridgePolicy.h"
#import <objc/runtime.h>

static Class DyyinCommentBaseClass(id component) {
    Class base = NSClassFromString(@"_TtCV28AWECommentPanelListSwiftImpl6NEWAPI24CommentCellBaseComponent");
    if (!base || ![component isKindOfClass:base]) return Nil;
    for (NSString *name in @[@"_TtCV28AWECommentPanelListSwiftImpl6NEWAPI24CommentCellLikeComponent",
                             @"_TtCV28AWECommentPanelListSwiftImpl6NEWAPI27CommentCellOldLikeComponent",
                             @"_TtCV28AWECommentPanelListSwiftImpl6NEWAPI27CommentCellDislikeComponent"]) {
        Class cls = NSClassFromString(name);
        if (cls && [component isKindOfClass:cls]) return base;
    }
    return Nil;
}

static Ivar DyyinCommentVerifiedSlot(id object, Class declaring, const char *name,
                                     BOOL reference, size_t size, size_t alignment) {
    if (!object || !declaring || ![object isKindOfClass:declaring]) return NULL;
    Ivar ivar = class_getInstanceVariable(declaring, name);
    if (!ivar || !DyyinCommentSlotValid(ivar_getOffset(ivar), class_getInstanceSize(object_getClass(object)), size, alignment)) return NULL;
    const char *encoding = ivar_getTypeEncoding(ivar);
    if (encoding && *encoding) {
        if (reference ? encoding[0] != '@' : (encoding[0] != 'B' && encoding[0] != 'c')) return NULL;
    } else {
        NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
        if (![version isKindOfClass:NSString.class] || !DyyinCommentVerifiedVersion(version.UTF8String)) return NULL;
    }
    return ivar;
}

static id DyyinCommentObject(id object, Class declaring, const char *name, Class expected) {
    if (!expected) return nil;
    Ivar ivar = DyyinCommentVerifiedSlot(object, declaring, name, YES, sizeof(id), _Alignof(id));
    if (!ivar) return nil;
    id value = object_getIvar(object, ivar);
    return [value isKindOfClass:expected] ? value : nil;
}

id DyyinCommentBindingToken(id component) {
    Class base = DyyinCommentBaseClass(component);
    Class contextClass = NSClassFromString(@"_TtC28AWECommentPanelListSwiftImpl27CommentCellComponentContext");
    return base ? DyyinCommentObject(component, base, "context", contextClass) : nil;
}

id DyyinCommentBoundModel(id component) {
    Class base = DyyinCommentBaseClass(component);
    if (!base) return nil;
    Class modelClass = NSClassFromString(@"AWECommentModel");
    id context = DyyinCommentBindingToken(component);
    Class contextClass = NSClassFromString(@"_TtC28AWECommentPanelListSwiftImpl27CommentCellComponentContext");
    id model = DyyinCommentObject(context, contextClass, "commentModel", modelClass);
    return model ?: DyyinCommentObject(component, base, "data", modelClass);
}

NSNumber *DyyinCommentBindingVisible(id component) {
    id context = DyyinCommentBindingToken(component);
    Class cls = NSClassFromString(@"_TtC28AWECommentPanelListSwiftImpl27CommentCellComponentContext");
    Ivar ivar = DyyinCommentVerifiedSlot(context, cls, "visible", NO, 1, 1);
    if (!ivar) return nil;
    unsigned char flag = 0;
    memcpy(&flag, (const unsigned char *)(__bridge const void *)context + ivar_getOffset(ivar), 1);
    return flag <= 1 ? @(flag != 0) : nil;
}
