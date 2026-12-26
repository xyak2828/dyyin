// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"
#import "DyyinLiveFloatingButton.h"
#import "DyyinAccountPopupLayout.h"
#import <objc/message.h>
#import <objc/runtime.h>

static char DyyinAccountCompactCellKey,DyyinAccountSelectedKey,DyyinAccountHeaderKey,DyyinAccountStatusKey;
static char DyyinAccountTransitionKey,DyyinAccountLayoutActiveKey;
typedef NS_ENUM(NSUInteger,DyyinAccountPhase) {
    DyyinAccountPreparing, DyyinAccountShowing, DyyinAccountVisible, DyyinAccountHiding, DyyinAccountHidden
};
@interface DyyinAccountTransitionV103:NSObject
@property(nonatomic) DyyinAccountPhase phase;
@property(nonatomic) NSUInteger generation,rows;
@property(nonatomic) CGFloat contentWidth;
@property(nonatomic) BOOL closingRequested;
@property(nonatomic,strong) UIViewPropertyAnimator *animator;
@property(nonatomic,strong) NSMutableArray *completions;
@end
@implementation DyyinAccountTransitionV103
- (instancetype)init { if ((self=[super init])) self.completions=[NSMutableArray new]; return self; }
@end
static DyyinAccountTransitionV103 *DyyinAccountTransitionFor(id owner) {
    DyyinAccountTransitionV103 *state=objc_getAssociatedObject(owner,&DyyinAccountTransitionKey);
    if (!state) { state=[DyyinAccountTransitionV103 new]; objc_setAssociatedObject(owner,&DyyinAccountTransitionKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return state;
}
static NSMutableSet *DyyinAccountUIHooks;
static BOOL DyyinAccountCompact(id controller) {
    id extra=DyyinRead(controller,@"extraDict");
    return [extra isKindOfClass:NSDictionary.class] && [extra[@"dyyin_compact"] boolValue];
}
static CGFloat DyyinAccountCompactRowHeight(void) {
    return MAX(56,ceil([UIFont preferredFontForTextStyle:UIFontTextStyleBody].lineHeight)+28);
}
static void DyyinAccountCompactLayoutCell(UITableViewCell *cell) {
    if (![objc_getAssociatedObject(cell,&DyyinAccountCompactCellKey) boolValue]) return;
    BOOL selected=[objc_getAssociatedObject(cell,&DyyinAccountSelectedKey) boolValue];
    UILabel *name=DyyinRead(cell,@"nicknameLabel");
    UIImageView *avatar=DyyinRead(cell,@"avatarImageView") ?: DyyinRead(cell,@"addAccountImageView");
    if (![name isKindOfClass:UILabel.class] || ![avatar isKindOfClass:UIImageView.class]) return;
    for (UIView *view in @[cell.contentView,name,avatar]) [NSLayoutConstraint deactivateConstraints:view.constraints];
    name.translatesAutoresizingMaskIntoConstraints=YES; avatar.translatesAutoresizingMaskIntoConstraints=YES;
    CGFloat width=CGRectGetWidth(cell.contentView.bounds),height=CGRectGetHeight(cell.contentView.bounds),side=36;
    avatar.frame=CGRectMake(14,(height-side)*.5,side,side); avatar.layer.cornerRadius=side*.5; avatar.clipsToBounds=YES;
    BOOL adding=!DyyinRead(cell,@"avatarImageView");
    if (adding) { avatar.image=[UIImage systemImageNamed:@"plus.circle.fill"]; avatar.tintColor=UIColor.systemBlueColor; avatar.contentMode=UIViewContentModeScaleAspectFit; }
    CGFloat statusWidth=ceil([@"当前账号" sizeWithAttributes:@{NSFontAttributeName:[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]}].width);
    name.frame=CGRectMake(60,0,MAX(20,width-60-(selected ? statusWidth+26 : 14)),height);
    name.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; name.adjustsFontForContentSizeCategory=YES;
    name.textColor=selected ? UIColor.systemBlueColor : UIColor.labelColor;
    name.numberOfLines=1; name.adjustsFontSizeToFitWidth=YES; name.minimumScaleFactor=.8;
    for (NSString *key in @[@"fansAndFriendsLabel",@"deleteButton",@"checkBoxButton",@"dividingLine",@"placeholderImageView",@"businessAccountTag",@"hotsoonTag",@"duoshanExclusiveTag",@"avatarStatusImageView",@"noticeUnreadDotView"]) {
        UIView *view=DyyinRead(cell,key); if ([view isKindOfClass:UIView.class]) view.hidden=YES;
    }
    UILabel *status=objc_getAssociatedObject(cell,&DyyinAccountStatusKey);
    if (!status) { status=[UILabel new]; status.text=@"当前账号"; status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]; status.textAlignment=NSTextAlignmentRight; status.textColor=UIColor.systemBlueColor; status.userInteractionEnabled=NO; [cell.contentView addSubview:status]; objc_setAssociatedObject(cell,&DyyinAccountStatusKey,status,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    status.hidden=!selected; status.frame=CGRectMake(MAX(0,width-statusWidth-14),0,statusWidth,height);
    status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]; status.adjustsFontForContentSizeCategory=YES;
    cell.backgroundColor=selected ? [UIColor.systemBlueColor colorWithAlphaComponent:.10] : UIColor.secondarySystemGroupedBackgroundColor;
    cell.contentView.backgroundColor=UIColor.clearColor;
    UIView *highlight=cell.selectedBackgroundView;
    if (!highlight) { highlight=[UIView new]; cell.selectedBackgroundView=highlight; }
    highlight.backgroundColor=[UIColor.systemBlueColor colorWithAlphaComponent:.16];
    cell.accessibilityLabel=[NSString stringWithFormat:@"%@%@",name.text ?: @"账号",selected ? @"，当前账号" : @""];
}
static DyyinAccountPopupFrame DyyinAccountCompactFrame(id controller) {
    UIView *root=[controller viewIfLoaded]; UITableView *table=DyyinRead(controller,@"tableView");
    DyyinAccountTransitionV103 *state=DyyinAccountTransitionFor(controller);
    NSUInteger rows=0; CGFloat contentWidth=248;
    if ([table isKindOfClass:UITableView.class])
        for (NSInteger section=0;section<table.numberOfSections;section++) rows+=(NSUInteger)[table numberOfRowsInSection:section];
    id models=DyyinRead(DyyinRead(controller,@"accountManager"),@"cellViewModels");
    if ([models isKindOfClass:NSArray.class]) {
        UIFont *font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        CGFloat status=ceil([@"当前账号" sizeWithAttributes:@{NSFontAttributeName:[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]}].width);
        for (id model in models) {
            id name=DyyinRead(model,@"nickname"); if (![name isKindOfClass:NSString.class]) continue;
            BOOL selected=[DyyinRead(model,@"isSelected") boolValue];
            CGFloat text=ceil([name sizeWithAttributes:@{NSFontAttributeName:font}].width);
            contentWidth=MAX(contentWidth,60+text+(selected ? status+26 : 14));
        }
        if (!rows) rows=[models count]+1;
    }
    if (state.phase==DyyinAccountPreparing) { state.rows=MAX(1,rows); state.contentWidth=contentWidth; }
    else { rows=state.rows; contentWidth=state.contentWidth; }
    return DyyinAccountPopupLayout(CGRectGetWidth(root.bounds),CGRectGetHeight(root.bounds),root.safeAreaInsets.top,root.safeAreaInsets.bottom,
        root.safeAreaInsets.left,root.safeAreaInsets.right,rows,DyyinAccountCompactRowHeight(),contentWidth);
}

static void DyyinAccountCompactLayout(id controller) {
    if (!DyyinAccountCompact(controller) || DyyinAccountTransitionFor(controller).phase>=DyyinAccountHiding) return;
    UIView *root=[controller viewIfLoaded],*container=DyyinRead(controller,@"containerView");
    UITableView *table=DyyinRead(controller,@"tableView");
    if (CGRectGetWidth(root.bounds)<=0 || !container.superview || ![container isKindOfClass:UIView.class] || ![table isKindOfClass:UITableView.class]) return;
    [controller setOverrideUserInterfaceStyle:DyyinInterfaceStyle()];
    DyyinAccountPopupFrame frame=DyyinAccountCompactFrame(controller);
    CGFloat width=frame.width,height=frame.height;
    CGRect rect=[root convertRect:CGRectMake(frame.x,frame.y,width,height) toView:container.superview];
    container.translatesAutoresizingMaskIntoConstraints=YES;
    for (NSLayoutConstraint *constraint in [container.superview.constraints copy]) if (constraint.firstItem==container || constraint.secondItem==container) constraint.active=NO;
    for (NSLayoutConstraint *constraint in [container.constraints copy]) if (constraint.firstItem==container || constraint.secondItem==container) constraint.active=NO;
    CGRect bounds=(CGRect){CGPointZero,rect.size}; CGPoint center=CGPointMake(CGRectGetMidX(rect),CGRectGetMidY(rect));
    if (!CGRectEqualToRect(container.bounds,bounds)) container.bounds=bounds;
    if (!CGPointEqualToPoint(container.center,center)) container.center=center;
    container.layer.mask=nil;
    container.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;
    container.layer.cornerRadius=18; container.layer.maskedCorners=kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner|kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner;
    container.layer.masksToBounds=YES;
    DyyinApplyLiveEntryGlass(container,18);
    UIView *mask=DyyinRead(controller,@"maskView");
    if ([mask isKindOfClass:UIView.class] && mask.superview) {
        mask.frame=[root convertRect:root.bounds toView:mask.superview];
        mask.accessibilityFrame=[root convertRect:root.bounds toView:nil];
    }
    UIGestureRecognizer *panGesture=DyyinRead(controller,@"panGes"); if ([panGesture isKindOfClass:UIGestureRecognizer.class]) panGesture.enabled=NO;
    UIView *pan=DyyinRead(controller,@"panHolderView"); if ([pan isKindOfClass:UIView.class]) pan.hidden=YES;
    if (table.superview!=container) {
        for (NSLayoutConstraint *constraint in [table.superview.constraints copy]) if (constraint.firstItem==table || constraint.secondItem==table) constraint.active=NO;
        [table removeFromSuperview]; [container addSubview:table];
    }
    UIView *background=DyyinRead(controller,@"backgroundView");
    if ([background isKindOfClass:UIView.class] && background!=container && background!=root && ![table isDescendantOfView:background]) background.hidden=YES;
    for (NSLayoutConstraint *constraint in [container.constraints copy]) if (constraint.firstItem==table || constraint.secondItem==table) constraint.active=NO;
    table.translatesAutoresizingMaskIntoConstraints=YES; table.frame=CGRectMake(0,height-frame.tableHeight-6,width,frame.tableHeight);
    table.backgroundColor=UIColor.clearColor; table.separatorStyle=UITableViewCellSeparatorStyleNone;
    table.contentInset=UIEdgeInsetsZero; table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    table.showsVerticalScrollIndicator=YES;
    UILabel *header=objc_getAssociatedObject(controller,&DyyinAccountHeaderKey);
    if (!header) { header=[UILabel new]; header.text=@"切换账号"; header.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; header.adjustsFontForContentSizeCategory=YES; header.textColor=UIColor.labelColor; [container addSubview:header]; objc_setAssociatedObject(controller,&DyyinAccountHeaderKey,header,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    header.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    header.frame=CGRectMake(14,5,width-28,MAX(0,height-frame.tableHeight-16));
    for (UITableViewCell *cell in table.visibleCells) DyyinAccountCompactLayoutCell(cell);
}
static void DyyinAccountCompactDidLayout(id owner,SEL selector,IMP original) {
    if (!DyyinAccountCompact(owner)) { ((void(*)(id,SEL))original)(owner,selector); return; }
    if ([objc_getAssociatedObject(owner,&DyyinAccountLayoutActiveKey) boolValue]) return;
    objc_setAssociatedObject(owner,&DyyinAccountLayoutActiveKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try { [UIView performWithoutAnimation:^{ DyyinAccountCompactLayout(owner); }]; }
    @finally { objc_setAssociatedObject(owner,&DyyinAccountLayoutActiveKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static void DyyinAccountCompactPrepare(id owner) {
    DyyinAccountTransitionV103 *state=DyyinAccountTransitionFor(owner);
    if (state.phase!=DyyinAccountPreparing && state.phase!=DyyinAccountHidden) return;
    state.phase=DyyinAccountPreparing; state.closingRequested=NO;
    UIView *root=[owner viewIfLoaded],*container=DyyinRead(owner,@"containerView"),*mask=DyyinRead(owner,@"maskView");
    [UIView performWithoutAnimation:^{
        root.userInteractionEnabled=YES; container.hidden=NO;
        container.alpha=0; mask.alpha=0;
        container.transform=UIAccessibilityIsReduceMotionEnabled() ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0,12);
        DyyinAccountCompactLayout(owner);
    }];
}
static void DyyinAccountCompactFreeze(id owner) {
    DyyinAccountTransitionV103 *state=DyyinAccountTransitionFor(owner);
    state.generation++;
    if (!state.animator) return;
    UIView *container=DyyinRead(owner,@"containerView"),*mask=DyyinRead(owner,@"maskView");
    CALayer *cardPresentation=container.layer.presentationLayer,*maskPresentation=mask.layer.presentationLayer;
    CGAffineTransform transform=cardPresentation ? cardPresentation.affineTransform : container.transform;
    CGFloat alpha=cardPresentation ? cardPresentation.opacity : container.alpha;
    CGFloat maskAlpha=maskPresentation ? maskPresentation.opacity : mask.alpha;
    [state.animator stopAnimation:YES]; state.animator=nil;
    [UIView performWithoutAnimation:^{ container.transform=transform; container.alpha=alpha; mask.alpha=maskAlpha; }];
}
static void DyyinAccountCompactComplete(id owner) {
    DyyinAccountTransitionV103 *state=DyyinAccountTransitionFor(owner);
    DyyinAccountCompactFreeze(owner); state.phase=DyyinAccountHidden;
    UIView *container=DyyinRead(owner,@"containerView"),*mask=DyyinRead(owner,@"maskView");
    container.hidden=YES; mask.alpha=0;
    NSArray *callbacks=[state.completions copy]; [state.completions removeAllObjects];
    for (void (^callback)(void) in callbacks) callback();
}
static void DyyinAccountCompactShow(id owner) {
    DyyinAccountTransitionV103 *state=DyyinAccountTransitionFor(owner);
    if (state.phase!=DyyinAccountPreparing || state.closingRequested) return;
    DyyinAccountCompactPrepare(owner);
    [UIView performWithoutAnimation:^{ [[owner viewIfLoaded] layoutIfNeeded]; DyyinAccountCompactLayout(owner); }];
    state.phase=DyyinAccountShowing; NSUInteger generation=++state.generation;
    UIView *container=DyyinRead(owner,@"containerView"),*mask=DyyinRead(owner,@"maskView");
    UIViewPropertyAnimator *animator=[[UIViewPropertyAnimator alloc] initWithDuration:UIAccessibilityIsReduceMotionEnabled() ? .14 : .24 curve:UIViewAnimationCurveEaseOut animations:^{
        container.alpha=1; mask.alpha=1; container.transform=CGAffineTransformIdentity;
    }];
    __weak DyyinAccountTransitionV103 *weakState=state;
    [animator addCompletion:^(__unused UIViewAnimatingPosition position) {
        DyyinAccountTransitionV103 *current=weakState;
        if (!current || current.generation!=generation) return;
        current.animator=nil; current.phase=DyyinAccountVisible;
    }];
    state.animator=animator; [animator startAnimation];
}
static BOOL DyyinAccountCompactRequestDismiss(id owner,void (^completion)(void)) {
    DyyinAccountTransitionV103 *state=DyyinAccountTransitionFor(owner);
    if (state.phase==DyyinAccountHidden) { if (completion) completion(); return NO; }
    if (state.closingRequested) { if (completion) [state.completions addObject:[completion copy]]; return NO; }
    state.closingRequested=YES; return YES;
}
static void DyyinAccountCompactHide(id owner,void (^completion)(void)) {
    DyyinAccountTransitionV103 *state=DyyinAccountTransitionFor(owner);
    if (state.phase==DyyinAccountHidden) { if (completion) completion(); return; }
    if (state.phase==DyyinAccountHiding) { if (completion) [state.completions addObject:[completion copy]]; return; }
    if (completion) [state.completions insertObject:[completion copy] atIndex:0];
    DyyinAccountCompactFreeze(owner); state.phase=DyyinAccountHiding; state.closingRequested=YES;
    UIView *root=[owner viewIfLoaded],*container=DyyinRead(owner,@"containerView"),*mask=DyyinRead(owner,@"maskView");
    root.userInteractionEnabled=NO; NSUInteger generation=state.generation;
    if (!root.window || ![UIView areAnimationsEnabled]) { DyyinAccountCompactComplete(owner); return; }
    UIViewPropertyAnimator *animator=[[UIViewPropertyAnimator alloc] initWithDuration:UIAccessibilityIsReduceMotionEnabled() ? .12 : .18 curve:UIViewAnimationCurveEaseIn animations:^{
        container.alpha=0; mask.alpha=0;
        container.transform=UIAccessibilityIsReduceMotionEnabled() ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0,12);
    }];
    __weak id weakOwner=owner;
    [animator addCompletion:^(__unused UIViewAnimatingPosition position) {
        id current=weakOwner; if (!current || DyyinAccountTransitionFor(current).generation!=generation) return;
        DyyinAccountTransitionFor(current).animator=nil;
        DyyinAccountCompactComplete(current);
    }];
    state.animator=animator; [animator startAnimation];
}

static void DyyinAccountUIHook(Class cls,NSString *name,IMP replacement,IMP *original) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),name];
    BOOL ok=DyyinHook(cls,NSSelectorFromString(name),replacement,original);
    if (ok) [DyyinAccountUIHooks addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"AccountSwitchUI." stringByAppendingString:key],ok);
}
void DyyinInstallAccountSwitchUI(void) {
    if (!DyyinAccountUIHooks) DyyinAccountUIHooks=[NSMutableSet new];
    Class cls=NSClassFromString(@"DYAQuickSwitchMultiAccountViewController");
    if (!cls) return;
    for (NSString *name in @[@"viewDidLayoutSubviews",@"tableView:cellForRowAtIndexPath:",@"tableView:heightForRowAtIndexPath:",@"tableView:heightForHeaderInSection:",@"tableView:heightForFooterInSection:"]) {
        NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),name]; if ([DyyinAccountUIHooks containsObject:key]) continue;
        SEL selector=NSSelectorFromString(name); Method method=class_getInstanceMethod(cls,selector); if (!method) continue;
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        __block IMP original=NULL; IMP replacement=NULL;
        if ([name isEqual:@"viewDidLayoutSubviews"] && sig.numberOfArguments==2 && !strcmp(sig.methodReturnType,"v"))
            replacement=imp_implementationWithBlock(^(id owner) { DyyinAccountCompactDidLayout(owner,selector,original); });
        else if (sig.numberOfArguments==4 && !strcmp([sig getArgumentTypeAtIndex:2],"@")) {
            if (!strcmp(sig.methodReturnType,"@") && !strcmp([sig getArgumentTypeAtIndex:3],"@"))
                replacement=imp_implementationWithBlock(^id(id owner,id table,id path) {
                    UITableViewCell *cell=((id(*)(id,SEL,id,id))original)(owner,selector,table,path);
                    if ([cell isKindOfClass:UITableViewCell.class]) { objc_setAssociatedObject(cell,&DyyinAccountCompactCellKey,@(DyyinAccountCompact(owner)),OBJC_ASSOCIATION_RETAIN_NONATOMIC); [cell setNeedsLayout]; }
                    return cell;
                });
            else if (!strcmp(sig.methodReturnType,@encode(double)) && !strcmp([sig getArgumentTypeAtIndex:3],"@"))
                replacement=imp_implementationWithBlock(^double(id owner,id table,id path) { return DyyinAccountCompact(owner) ? DyyinAccountCompactRowHeight() : ((double(*)(id,SEL,id,id))original)(owner,selector,table,path); });
            else if (!strcmp(sig.methodReturnType,@encode(double)) && !strcmp([sig getArgumentTypeAtIndex:3],@encode(NSInteger)))
                replacement=imp_implementationWithBlock(^double(id owner,id table,NSInteger section) { return DyyinAccountCompact(owner) ? .01 : ((double(*)(id,SEL,id,NSInteger))original)(owner,selector,table,section); });
        }
        if (replacement) DyyinAccountUIHook(cls,name,replacement,&original);
    }
    for (NSString *name in @[@"containerWidth",@"containerHeight",@"viewDidLoad",@"viewWillAppear:",@"viewDidDisappear:",
        @"defaultShowAnimation",@"fadeInAnimation",@"dismissWithDuration:afterDismissBlock:",
        @"transitionDismissWithAnimationStyle:",@"defaultHideAnimationWithDuration:completion:",@"fadeOutAnimation:"]) {
        NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),name];
        if ([DyyinAccountUIHooks containsObject:key]) continue;
        SEL selector=NSSelectorFromString(name); Method method=class_getInstanceMethod(cls,selector);
        NSMethodSignature *sig=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (!sig) continue;
        __block IMP original=NULL; IMP replacement=NULL;
        if (sig.numberOfArguments==2 && !strcmp(sig.methodReturnType,@encode(double))) {
            BOOL width=[name isEqual:@"containerWidth"];
            replacement=imp_implementationWithBlock(^double(id owner) {
                if (!DyyinAccountCompact(owner) || CGRectGetWidth([[owner viewIfLoaded] bounds])<=0) return ((double(*)(id,SEL))original)(owner,selector);
                DyyinAccountPopupFrame frame=DyyinAccountCompactFrame(owner); return width ? frame.width : frame.height;
            });
        } else if (!strcmp(sig.methodReturnType,"v")) {
            if (sig.numberOfArguments==2) {
                BOOL loading=[name isEqual:@"viewDidLoad"];
                replacement=imp_implementationWithBlock(^(id owner) {
                    if (!DyyinAccountCompact(owner)) { ((void(*)(id,SEL))original)(owner,selector); return; }
                    if (loading) { ((void(*)(id,SEL))original)(owner,selector); DyyinAccountCompactPrepare(owner); }
                    else DyyinAccountCompactShow(owner);
                });
            } else if (sig.numberOfArguments==3 && !strcmp([sig getArgumentTypeAtIndex:2],@encode(BOOL))) {
                BOOL appearing=[name isEqual:@"viewWillAppear:"];
                replacement=imp_implementationWithBlock(^(id owner,BOOL animated) {
                    ((void(*)(id,SEL,BOOL))original)(owner,selector,animated);
                    if (!DyyinAccountCompact(owner)) return;
                    if (appearing) DyyinAccountCompactPrepare(owner);
                    else {
                        DyyinAccountTransitionV103 *state=DyyinAccountTransitionFor(owner);
                        if (state.closingRequested) DyyinAccountCompactComplete(owner);
                        else {
                            DyyinAccountCompactFreeze(owner); state.phase=DyyinAccountPreparing;
                        }
                    }
                });
            } else if (sig.numberOfArguments==3 && !strcmp([sig getArgumentTypeAtIndex:2],@encode(NSUInteger))) {
                replacement=imp_implementationWithBlock(^(id owner,NSUInteger style) {
                    if (!DyyinAccountCompact(owner) || DyyinAccountCompactRequestDismiss(owner,nil))
                        ((void(*)(id,SEL,NSUInteger))original)(owner,selector,style);
                });
            } else if (sig.numberOfArguments==3 && !strcmp([sig getArgumentTypeAtIndex:2],"@?")) {
                replacement=imp_implementationWithBlock(^(id owner,void (^completion)(void)) {
                    if (DyyinAccountCompact(owner)) DyyinAccountCompactHide(owner,completion);
                    else ((void(*)(id,SEL,id))original)(owner,selector,completion);
                });
            } else if (sig.numberOfArguments==4 && !strcmp([sig getArgumentTypeAtIndex:2],@encode(double)) && !strcmp([sig getArgumentTypeAtIndex:3],"@?")) {
                BOOL visual=[name isEqual:@"defaultHideAnimationWithDuration:completion:"];
                replacement=imp_implementationWithBlock(^(id owner,double duration,void (^completion)(void)) {
                    if (!DyyinAccountCompact(owner)) { ((void(*)(id,SEL,double,id))original)(owner,selector,duration,completion); return; }
                    if (visual) DyyinAccountCompactHide(owner,completion);
                    else if (DyyinAccountCompactRequestDismiss(owner,completion)) ((void(*)(id,SEL,double,id))original)(owner,selector,duration,completion);
                });
            }
        }
        if (replacement) DyyinAccountUIHook(cls,name,replacement,&original);
    }
    for (NSString *className in @[@"DYAQuickSwitchOtherAccountTableViewCell",@"DYAQuickSwitchAddAccountTableViewCell"]) {
        Class cellClass=NSClassFromString(className); if (!cellClass) continue;
        NSString *key=[className stringByAppendingString:@".layoutSubviews"];
        if (![DyyinAccountUIHooks containsObject:key]) {
            __block IMP original=NULL; IMP replacement=imp_implementationWithBlock(^(UITableViewCell *cell) { ((void(*)(id,SEL))original)(cell,@selector(layoutSubviews)); DyyinAccountCompactLayoutCell(cell); });
            DyyinAccountUIHook(cellClass,@"layoutSubviews",replacement,&original);
        }
        for (NSString *name in @[@"configWithModel:",@"configWithModel:canDelete:isManage:deleteAction:"]) {
            key=[NSString stringWithFormat:@"%@.%@",className,name];
            SEL selector=NSSelectorFromString(name); Method method=class_getInstanceMethod(cellClass,selector);
            NSMethodSignature *sig=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
            if ([DyyinAccountUIHooks containsObject:key] || !sig || strcmp(sig.methodReturnType,"v")) continue;
            __block IMP original=NULL; IMP replacement=NULL;
            if (sig.numberOfArguments==3 && !strcmp([sig getArgumentTypeAtIndex:2],"@"))
                replacement=imp_implementationWithBlock(^(id cell,id model) { ((void(*)(id,SEL,id))original)(cell,selector,model); objc_setAssociatedObject(cell,&DyyinAccountSelectedKey,@([DyyinRead(model,@"isSelected") boolValue]),OBJC_ASSOCIATION_RETAIN_NONATOMIC); });
            else if (sig.numberOfArguments==6 && !strcmp([sig getArgumentTypeAtIndex:2],"@") &&
                !strcmp([sig getArgumentTypeAtIndex:3],@encode(BOOL)) && !strcmp([sig getArgumentTypeAtIndex:4],@encode(BOOL)) && !strcmp([sig getArgumentTypeAtIndex:5],"@?"))
                replacement=imp_implementationWithBlock(^(id cell,id model,BOOL canDelete,BOOL manage,id action) { ((void(*)(id,SEL,id,BOOL,BOOL,id))original)(cell,selector,model,canDelete,manage,action); objc_setAssociatedObject(cell,&DyyinAccountSelectedKey,@([DyyinRead(model,@"isSelected") boolValue]),OBJC_ASSOCIATION_RETAIN_NONATOMIC); });
            if (replacement) DyyinAccountUIHook(cellClass,name,replacement,&original);
        }
    }
}
