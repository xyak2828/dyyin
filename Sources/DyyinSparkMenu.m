// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinSpark.h"
#import <string.h>

static NSString *const DyyinSparkRestoreMenuIdentifier = @"dyyin.spark.restore-display";
static char DyyinSparkRestoreMenuMarker;
static void (*DyyinSparkMenuOriginalShow)(id, SEL, id);

static BOOL DyyinSparkMenuSignature(Method method, char result, const char *arguments) {
    if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.methodReturnType[0] != result || signature.numberOfArguments != strlen(arguments) + 2) return NO;
    for (NSUInteger i = 0; arguments[i]; i++) {
        if ([signature getArgumentTypeAtIndex:i + 2][0] != arguments[i]) return NO;
    }
    return YES;
}

static BOOL DyyinSparkMenuSetObject(id object, NSString *name, id value) {
    SEL selector = NSSelectorFromString(name);
    if (!DyyinSparkMenuSignature(class_getInstanceMethod(object_getClass(object), selector), 'v', "@")) return NO;
    ((void (*)(id, SEL, id))objc_msgSend)(object, selector, value);
    return YES;
}

static UIViewController *DyyinSparkMenuSource(id component) {
    id source = DyyinRead(DyyinRead(component, @"context"), @"hostViewController");
    if (![source isKindOfClass:UIViewController.class]) return nil;
    UIViewController *controller = source;
    return controller.isViewLoaded && controller.view.window ? controller : nil;
}

static UIColor *DyyinSparkMenuTitleColor(id component) {
    SEL selector = NSSelectorFromString(@"__buttonTitleColor");
    if (!DyyinSparkMenuSignature(class_getInstanceMethod(object_getClass(component), selector), '@', "")) return nil;
    id color = ((id (*)(id, SEL))objc_msgSend)(component, selector);
    return [color isKindOfClass:UIColor.class] ? color : nil;
}

static UIImage *DyyinSparkMenuImage(NSArray *items) {
    for (id item in items) {
        id title = DyyinRead(item, @"title");
        if (![title isKindOfClass:NSString.class] || ![title containsString:@"火花"]) continue;
        id image = DyyinRead(item, @"image");
        if ([image isKindOfClass:UIImage.class]) return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }

    Class imageClass = UIImage.class;
    SEL selector = NSSelectorFromString(@"dux_iconNamed:size:color:");
    Method method = class_getClassMethod(imageClass, selector);
    if (method) {
        NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        BOOL valid = signature.methodReturnType[0] == '@' && signature.numberOfArguments == 5;
        valid = valid && [signature getArgumentTypeAtIndex:2][0] == '@' &&
            strcmp([signature getArgumentTypeAtIndex:3], @encode(CGSize)) == 0 &&
            [signature getArgumentTypeAtIndex:4][0] == '@';
        if (valid) {
            id image = ((id (*)(id, SEL, id, CGSize, id))objc_msgSend)(imageClass, selector,
                @"ic_fire_outlined_20", CGSizeMake(24, 24), @"TextReverse");
            if ([image isKindOfClass:UIImage.class]) return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        }
    }
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightRegular];
    return [[UIImage systemImageNamed:@"arrow.counterclockwise" withConfiguration:configuration]
        imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static void DyyinSparkMenuRestore(UIViewController *source, NSString *account) {
    if (!NSThread.isMainThread || !account.length || ![account isEqual:DyyinCurrentAccountID()]) {
        DyyinToast(@"账号已切换，请重新打开菜单");
        return;
    }
    if (!source || !source.isViewLoaded || !source.view.window) return;
    if (!DyyinSparkHasCustomizationsForAccount(account)) {
        DyyinRestoreSparkForAccount(account);
        return;
    }
    DyyinConfirm(source, @"恢复火花显示？",
        @"清除当前账号所有聊天的火花自定义，恢复抖音原始显示；不会更改真实火花或其他账号配置。",
        @"恢复显示", YES, ^{
            if (![account isEqual:DyyinCurrentAccountID()]) {
                DyyinToast(@"账号已切换，请重新打开菜单");
                return;
            }
            if (!DyyinSparkHasCustomizationsForAccount(account)) {
                DyyinToast(@"当前账号暂无自定义火花，无需恢复");
                return;
            }
            DyyinRestoreSparkForAccount(account);
        });
}

static NSArray *DyyinSparkMenuItems(id component, NSArray *items) {
    NSString *account = DyyinCurrentAccountID();
    UIViewController *source = DyyinSparkMenuSource(component);
    if (!account.length || !source ||
        (!DyyinBool(@"spark.enabled") && !DyyinSparkHasCustomizationsForAccount(account))) return items;

    Class modelClass = NSClassFromString(@"AWEIMMessageTabNaviPlusButtonModel");
    if (!modelClass) return items;
    UIImage *image = DyyinSparkMenuImage(items);
    if (!image) return items;
    id model = [[modelClass alloc] init];
    if (!model) return items;
    __weak UIViewController *weakSource = source;
    dispatch_block_t handler = ^{
        DyyinSparkMenuRestore(weakSource, account);
    };
    if (!DyyinSparkMenuSetObject(model, @"setTitle:", @"恢复火花显示") ||
        !DyyinSparkMenuSetObject(model, @"setImage:", image) ||
        !DyyinSparkMenuSetObject(model, @"setTitleColor:", DyyinSparkMenuTitleColor(component)) ||
        !DyyinSparkMenuSetObject(model, @"setHandler:", handler) ||
        !DyyinSparkMenuSetObject(model, @"setIdentifier:", DyyinSparkRestoreMenuIdentifier)) return items;
    objc_setAssociatedObject(model, &DyyinSparkRestoreMenuMarker, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    NSMutableArray *result = [NSMutableArray arrayWithCapacity:items.count + 1];
    for (id item in items) {
        if (!objc_getAssociatedObject(item, &DyyinSparkRestoreMenuMarker)) [result addObject:item];
    }
    [result addObject:model];
    return [result copy];
}

static void DyyinSparkMenuShow(id component, SEL selector, id items) {
    if (!DyyinSparkMenuOriginalShow) return;
    id displayedItems = items;
    if (NSThread.isMainThread && [items isKindOfClass:NSArray.class] && [items count] > 0) {
        @try { displayedItems = DyyinSparkMenuItems(component, items); }
        @catch (__unused NSException *exception) { displayedItems = items; }
    }
    DyyinSparkMenuOriginalShow(component, selector, displayedItems);
}

void DyyinInstallSparkMenu(void) {
    static BOOL installed;
    if (installed) return;
    Class component = NSClassFromString(@"AWEIMMessageTabPlusButtonComponent");
    SEL selector = NSSelectorFromString(@"p_showBarPlusList:");
    if (DyyinSparkMenuSignature(class_getInstanceMethod(component, selector), 'v', "@")) {
        installed = DyyinHook(component, selector, (IMP)DyyinSparkMenuShow, (IMP *)&DyyinSparkMenuOriginalShow);
    }
    DyyinRecordHook(@"spark.message-menu", installed);
}
