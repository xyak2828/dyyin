// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinButtonAsset.h"
#import "DyyinCore.h"
#import "DyyinLiveEntryAppearance.h"
#import "DyyinLiveEntryAsset.h"

static char ImageKey,TokenKey;
NSString *DyyinSortButtonAssetKey(UIUserInterfaceStyle style) {
    return style==UIUserInterfaceStyleDark ? @"comments.sortAsset.dark" : @"comments.sortAsset.light";
}
void DyyinSetButtonAsset(NSString *key,NSString *token) {
    NSString *old=DyyinString(key);
    DyyinSet(key,token);
    if (![old isEqual:token]) DyyinDiscardLiveEntryAsset(old);
}
void DyyinApplyButtonAsset(UIButton *button,NSString *key) {
    NSString *token=DyyinString(key);
    NSString *previous=objc_getAssociatedObject(button,&TokenKey);
    DyyinLiveEntryImageViewV103 *view=objc_getAssociatedObject(button,&ImageKey);
    if ([previous isEqual:token]) {
        [view refreshPlayback];
        return;
    }
    objc_setAssociatedObject(button,&TokenKey,token,OBJC_ASSOCIATION_COPY_NONATOMIC);
    view.image=nil;
    view.hidden=YES;
    button.imageView.hidden=NO;
    button.titleLabel.hidden=NO;
    if (!DyyinIsLiveEntryAsset(token)) return;
    if (!view) {
        view=[[DyyinLiveEntryImageViewV103 alloc] initWithFrame:button.bounds];
        view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        [button addSubview:view];
        objc_setAssociatedObject(button,&ImageKey,view,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    __weak UIButton *weakButton=button;
    DyyinLoadLiveEntryAsset(token,^(UIImage *poster) {
        UIButton *current=weakButton;
        if (!current || !poster || ![objc_getAssociatedObject(current,&TokenKey) isEqual:token]) return;
        current.imageView.hidden=YES;
        current.titleLabel.hidden=YES;
        view.hidden=NO;
        view.image=poster;
    });
}
void DyyinChooseButtonAsset(UIViewController *source,NSString *key,BOOL fromFiles,dispatch_block_t changed) {
    __weak UIViewController *weak=source;
    NSString *before=DyyinString(key);
    DyyinPickLiveEntryIcon(source,fromFiles,^(NSString *token,NSString *message) {
        if (message.length) { DyyinToast(message); return; }
        if (!token) return;
        if (!weak.viewIfLoaded.window || ![(DyyinString(key) ?: @"") isEqual:(before ?: @"")]) {
            DyyinDiscardLiveEntryAsset(token); return;
        }
        DyyinSetButtonAsset(key,token);
        if (changed) changed();
    });
}
