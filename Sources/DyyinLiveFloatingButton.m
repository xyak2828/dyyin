// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveFloatingButton.h"
#import "DyyinLiveEntries.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <objc/message.h>


// MARK: - 液态玻璃
static char DyyinGlassViewKey, DyyinGlassStateKey, DyyinGlassHighlightKey, DyyinGlassRimKey;

NSString *DyyinLiveEntryGlassStyle(void) {
    NSString *style=DyyinString(@"liveEntries.glassStyle");
    return [@[@"original",@"liquid",@"clear",@"dark",@"light"] containsObject:style] ? style : @"liquid";
}

UIColor *DyyinCapsuleTextColor(void) {
    NSString *value=DyyinString(@"liveEntries.capsuleTextColor");
    if (!value.length || [value isEqualToString:@"follow"] ||
        [value isEqualToString:@"custom"]) return nil;
    return DyyinColorFromHex(value, nil);
}

static char DyyinCapsuleOriginalTextColorKey;
// 全部胶囊统一字体颜色：递归 label/按钮标题；跟随风格时恢复原色。
static void DyyinApplyCapsuleTextColor(UIView *view, NSUInteger depth) {
    if (!view || depth>12) return;
    UIColor *color=DyyinCapsuleTextColor();
    UILabel *label=nil;
    if ([view isKindOfClass:UILabel.class]) label=(UILabel *)view;
    else if ([view isKindOfClass:UIButton.class]) label=((UIButton *)view).titleLabel;
    if (label) {
        UIColor *original=objc_getAssociatedObject(label,&DyyinCapsuleOriginalTextColorKey);
        if (color) {
            if (!original && label.textColor)
                objc_setAssociatedObject(label,&DyyinCapsuleOriginalTextColorKey,
                    label.textColor,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if ([view isKindOfClass:UIButton.class])
                [(UIButton *)view setTitleColor:color forState:UIControlStateNormal];
            label.textColor=color;
        } else if (original) {
            if ([view isKindOfClass:UIButton.class])
                [(UIButton *)view setTitleColor:original forState:UIControlStateNormal];
            label.textColor=original;
            objc_setAssociatedObject(label,&DyyinCapsuleOriginalTextColorKey,nil,
                OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    for (UIView *sub in [view.subviews copy])
        DyyinApplyCapsuleTextColor(sub,depth+1);
}

static BOOL DyyinGlassNative;
static UIVisualEffect *DyyinGlassEffect(NSString *style) {
    // 照 DYKiller：+[UIGlassEffect effectWithStyle:]，Clear 透底 + tintColor 染色 + interactive
    Class glassClass=NSClassFromString(@"UIGlassEffect");
    DyyinGlassNative=NO;
    if (glassClass && [glassClass respondsToSelector:NSSelectorFromString(@"effectWithStyle:")]) {
        NSInteger glassStyle=[style isEqualToString:@"dark"] ? 0 : 1; // Regular=0 Clear=1
        id effect=((id (*)(id,SEL,NSInteger))objc_msgSend)(glassClass,NSSelectorFromString(@"effectWithStyle:"),glassStyle);
        if ([effect isKindOfClass:UIVisualEffect.class]) {
            DyyinGlassNative=YES;
            // DYKiller 清透：UIGlassEffectStyleClear + 无染色最透；深色染色 black alpha .30，浅色不染色
            UIColor *tint=([style isEqualToString:@"light"] || [style isEqualToString:@"clear"]) ? nil
                : [UIColor colorWithWhite:0 alpha:[style isEqualToString:@"dark"] ? .45 : .30];
            if ([effect respondsToSelector:NSSelectorFromString(@"setTintColor:")])
                ((void (*)(id,SEL,id))objc_msgSend)(effect,NSSelectorFromString(@"setTintColor:"),tint);
            if ([effect respondsToSelector:NSSelectorFromString(@"setInteractive:")])
                ((void (*)(id,SEL,BOOL))objc_msgSend)(effect,NSSelectorFromString(@"setInteractive:"),YES);
            return effect;
        }
    }
    // 旧系统无原生 UIGlassEffect 时回落最薄模糊；清透用自适应 UltraThin
    UIBlurEffectStyle blur=[style isEqualToString:@"light"] ? UIBlurEffectStyleSystemUltraThinMaterialLight
        : [style isEqualToString:@"clear"] ? UIBlurEffectStyleSystemUltraThinMaterial
        : UIBlurEffectStyleSystemUltraThinMaterialDark;
    return [UIBlurEffect effectWithStyle:blur];
}

BOOL DyyinApplyLiveEntryGlass(UIView *view, CGFloat cornerRadius) {
    if (!view) return NO;
    NSString *style=DyyinLiveEntryGlassStyle();
    UIVisualEffectView *glass=objc_getAssociatedObject(view,&DyyinGlassViewKey);
    NSMutableDictionary *state=objc_getAssociatedObject(view,&DyyinGlassStateKey);
    if ([style isEqualToString:@"original"]) {
        if (glass) {
            [glass removeFromSuperview];
            objc_setAssociatedObject(view,&DyyinGlassViewKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [objc_getAssociatedObject(view,&DyyinGlassHighlightKey) removeFromSuperlayer];
            objc_setAssociatedObject(view,&DyyinGlassHighlightKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [objc_getAssociatedObject(view,&DyyinGlassRimKey) removeFromSuperlayer];
            objc_setAssociatedObject(view,&DyyinGlassRimKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (state) {
                view.backgroundColor=state[@"background"]==NSNull.null ? nil : state[@"background"];
                view.layer.borderWidth=[state[@"borderWidth"] doubleValue];
                view.layer.borderColor=(__bridge CGColorRef)state[@"borderColor"];
                view.layer.shadowOpacity=[state[@"shadowOpacity"] floatValue];
                view.layer.shadowRadius=[state[@"shadowRadius"] doubleValue];
                view.clipsToBounds=[state[@"clips"] boolValue];
                objc_setAssociatedObject(view,&DyyinGlassStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        DyyinApplyCapsuleTextColor(view,0);
        return NO;
    }
    if (!state) {
        state=[@{@"background":view.backgroundColor ?: NSNull.null,
            @"borderWidth":@(view.layer.borderWidth),
            @"borderColor":view.layer.borderColor ? (__bridge id)view.layer.borderColor : NSNull.null,
            @"shadowOpacity":@(view.layer.shadowOpacity),@"shadowRadius":@(view.layer.shadowRadius),
            @"clips":@(view.clipsToBounds)} mutableCopy];
        objc_setAssociatedObject(view,&DyyinGlassStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!glass || ![state[@"style"] isEqualToString:style]) {
        [glass removeFromSuperview];
        glass=[[UIVisualEffectView alloc] initWithEffect:DyyinGlassEffect(style)];
        glass.userInteractionEnabled=NO; glass.isAccessibilityElement=NO;
        // 半透明染色层：深色玻璃压暗、浅色玻璃提亮、液态玻璃微白
        glass.contentView.backgroundColor=UIColor.clearColor;
        // DYKiller 清透：override 不指定，跟随环境；其余档位固定深/浅
        glass.overrideUserInterfaceStyle=[style isEqualToString:@"clear"] ? UIUserInterfaceStyleUnspecified
            : [style isEqualToString:@"light"] ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
        state[@"native"]=@(DyyinGlassNative);
        objc_setAssociatedObject(view,&DyyinGlassViewKey,glass,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        state[@"style"]=style;
    }
    if (glass.superview!=view) [view insertSubview:glass atIndex:0];
    glass.frame=view.bounds;
    if ([style isEqualToString:@"clear"] && [state[@"native"] boolValue]) {
        // DYKiller 清透（iOS 26 原生 UIGlassEffect）：cornerConfiguration 定圆角，不手动裁剪
        Class configClass=NSClassFromString(@"UICornerConfiguration");
        Class radiusClass=NSClassFromString(@"UICornerRadius");
        if (configClass && radiusClass && [glass respondsToSelector:NSSelectorFromString(@"setCornerConfiguration:")]) {
            id fixed=((id (*)(id,SEL,CGFloat))objc_msgSend)(radiusClass,NSSelectorFromString(@"fixedRadius:"),cornerRadius);
            id config=((id (*)(id,SEL,id))objc_msgSend)(configClass,NSSelectorFromString(@"configurationWithUniformRadius:"),fixed);
            ((void (*)(id,SEL,id))objc_msgSend)(glass,NSSelectorFromString(@"setCornerConfiguration:"),config);
            glass.layer.cornerRadius=0; glass.clipsToBounds=NO;
        } else {
            glass.layer.cornerRadius=cornerRadius; glass.layer.cornerCurve=kCACornerCurveContinuous;
            glass.clipsToBounds=YES;
        }
    } else {
        glass.layer.cornerRadius=cornerRadius; glass.layer.cornerCurve=kCACornerCurveContinuous;
        glass.clipsToBounds=YES;
    }
    view.backgroundColor=UIColor.clearColor;
    view.layer.cornerRadius=cornerRadius; view.layer.cornerCurve=kCACornerCurveContinuous;
    // 高光描边
    view.layer.borderWidth=[state[@"native"] boolValue] ? 0 : 1;
    view.layer.borderColor=[UIColor colorWithWhite:1 alpha:[style isEqualToString:@"light"] ? .8 : .65].CGColor;
    // 阴影（clips 关闭才能显示，玻璃层自身裁剪圆角）
    view.clipsToBounds=NO;
    view.layer.shadowColor=UIColor.blackColor.CGColor;
    view.layer.shadowOpacity=.3; view.layer.shadowRadius=14; view.layer.shadowOffset=CGSizeMake(0,4);
    view.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:view.bounds cornerRadius:cornerRadius].CGPath;
    // 顶部高光渐变
    CAGradientLayer *highlight=objc_getAssociatedObject(view,&DyyinGlassHighlightKey);
    if (!highlight) {
        highlight=[CAGradientLayer layer];
        highlight.colors=@[(id)[UIColor colorWithWhite:1 alpha:.5].CGColor,(id)[UIColor colorWithWhite:1 alpha:.12].CGColor,(id)[UIColor colorWithWhite:1 alpha:0].CGColor];
        highlight.startPoint=CGPointMake(0,0); highlight.endPoint=CGPointMake(.7,1);
        objc_setAssociatedObject(view,&DyyinGlassHighlightKey,highlight,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (highlight.superlayer!=glass.contentView.layer) [glass.contentView.layer addSublayer:highlight];
    highlight.hidden=[state[@"native"] boolValue];
    highlight.frame=CGRectMake(0,0,view.bounds.size.width,view.bounds.size.height*.6);
    highlight.cornerRadius=cornerRadius; highlight.masksToBounds=YES;
    // 边缘折射亮边：内描边上亮下暗，模拟玻璃厚度
    CAShapeLayer *rim=objc_getAssociatedObject(view,&DyyinGlassRimKey);
    if (!rim) {
        rim=[CAShapeLayer layer]; rim.fillColor=UIColor.clearColor.CGColor;
        rim.strokeColor=[UIColor colorWithWhite:1 alpha:.85].CGColor; rim.lineWidth=1.2;
        objc_setAssociatedObject(view,&DyyinGlassRimKey,rim,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (rim.superlayer!=view.layer) [view.layer addSublayer:rim];
    rim.frame=view.bounds;
    rim.path=[UIBezierPath bezierPathWithRoundedRect:CGRectInset(view.bounds,.6,.6) cornerRadius:MAX(0,cornerRadius-.6)].CGPath;
    rim.opacity=[state[@"native"] boolValue] ? 0 : ([style isEqualToString:@"light"] ? .7 : 1);
    DyyinApplyCapsuleTextColor(view,0);
    return YES;
}

@interface DyyinLiveFloatingButton ()
@property(nonatomic,strong) UIImageView *symbol;
@property(nonatomic,strong) UILabel *detail;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic) BOOL dragging;
@property(nonatomic,strong) UIPanGestureRecognizer *dragGesture;
@end
@implementation DyyinLiveFloatingButton
- (void)setHidden:(BOOL)hidden {
    BOOL resolved=DyyinLiveEntryHidden(self,hidden,self.positionKey,self.symbol.image,self.busy ? @"处理中" : self.detail.text);
    if (self.hidden==resolved) return;
    [super setHidden:resolved]; DyyinLiveEntryRefreshPlayback(self.symbol); DyyinLiveEntryDockRefresh(self);
}
- (void)didMoveToSuperview {
    [super didMoveToSuperview]; DyyinLiveEntryRefresh(self);
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.backgroundColor=[UIColor colorWithWhite:.07 alpha:.94];
        self.layer.cornerRadius=22; self.layer.cornerCurve=kCACornerCurveContinuous;
        self.layer.borderWidth=1; self.layer.borderColor=[UIColor colorWithWhite:1 alpha:.15].CGColor;
        self.layer.shadowColor=UIColor.blackColor.CGColor; self.layer.shadowOpacity=.18;
        self.layer.shadowRadius=6; self.layer.shadowOffset=CGSizeMake(0,2);
        _defaultPosition=CGPointMake(1,.35); _overlayRole=DyyinLiveOverlayRoleNone;
        _symbol=[UIImageView new]; _symbol.contentMode=UIViewContentModeScaleAspectFit;
        _symbol.tintColor=UIColor.whiteColor;
        _detail=[UILabel new]; _detail.font=[UIFont monospacedDigitSystemFontOfSize:9 weight:UIFontWeightSemibold];
        _detail.textColor=UIColor.whiteColor; _detail.textAlignment=NSTextAlignmentCenter;
        _detail.adjustsFontSizeToFitWidth=YES; _detail.minimumScaleFactor=.8;
        _spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color=UIColor.whiteColor;
        for (UIView *v in @[_symbol,_detail,_spinner]) { v.userInteractionEnabled=NO; [self addSubview:v]; }
        UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)];
        self.dragGesture=pan; pan.maximumNumberOfTouches=1; pan.cancelsTouchesInView=YES; [self addGestureRecognizer:pan];
        self.isAccessibilityElement=YES; self.accessibilityTraits=UIAccessibilityTraitButton;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshGlassStyle)
            name:DyyinPreferencesChangedNotification object:nil];
    }
    return self;
}
- (void)refreshGlassStyle { [self setNeedsLayout]; }
- (void)didMoveToWindow {
    [super didMoveToWindow];
    DyyinLiveEntryDockRefresh(self);

    for (UIView *v=self.superview;v;v=v.superview)
        for (UIGestureRecognizer *gesture in v.gestureRecognizers)
            if ([gesture isKindOfClass:UIPanGestureRecognizer.class] && ((UIPanGestureRecognizer *)gesture).minimumNumberOfTouches==1)
                [gesture requireGestureRecognizerToFail:self.dragGesture];
}
- (NSString *)orientationKey {
    return [NSString stringWithFormat:@"%@.%@",self.positionKey ?: @"liveTools.entryPosition",
        self.superview.bounds.size.width>self.superview.bounds.size.height ? @"landscape" : @"portrait"];
}
- (CGRect)availableRect {
    return CGRectInset(UIEdgeInsetsInsetRect(self.superview.bounds,self.superview.safeAreaInsets),10,10);
}
- (void)fitInParent {
    DyyinLiveEntryRefresh(self);
    [self setNeedsLayout];
    if (DyyinLiveOverlaysHidden(self.superview)) self.hidden=YES;
    if (!self.superview || self.dragging) return;
    if (DyyinBool(@"liveEntries.collect") && ![self.positionKey isEqualToString:@"liveEntries.collectionPosition"]) {

        self.frame=CGRectMake(10,10,44,44); return;
    }
    CGFloat side=ceil(44*MAX(1,DyyinLiveEntryIconScale(self.positionKey)));
    CGRect r=[self availableRect]; if (r.size.width<side || r.size.height<side) { self.hidden=YES; return; }
    id saved=[DyyinPreferences() objectForKey:[self orientationKey]];
    BOOL hasSaved=[saved isKindOfClass:NSArray.class] && [saved count]==2 &&
        [saved[0] isKindOfClass:NSNumber.class] && [saved[1] isKindOfClass:NSNumber.class];
    double x=self.defaultPosition.x,y=self.defaultPosition.y;
    if (hasSaved) {
        x=[saved[0] doubleValue]; y=[saved[1] doubleValue];
    }
    if (!isfinite(x) || !isfinite(y)) { hasSaved=NO; x=self.defaultPosition.x; y=self.defaultPosition.y; }
    if (!isfinite(x)) x=1; if (!isfinite(y)) y=.35;
    DyyinLiveOverlayRole role=self.overlayRole;
    if (role==DyyinLiveOverlayRoleNone) {
        if ([self.positionKey isEqualToString:@"liveTools.identityPosition"]) role=DyyinLiveOverlayRoleIdentity;
        else if ([self.positionKey isEqualToString:@"redEnvelope.entryPosition"]) role=DyyinLiveOverlayRoleRedEnvelope;
    }
    CGRect defaultFrame=role==DyyinLiveOverlayRoleNone ? CGRectZero :
        DyyinLiveOverlayDefaultFrame(role,self.superview,CGSizeMake(side,side));
    if (!hasSaved && role!=DyyinLiveOverlayRoleNone && CGRectIsEmpty(defaultFrame)) { self.hidden=YES; return; }
    CGRect frame=defaultFrame;
    if (hasSaved || role==DyyinLiveOverlayRoleNone) frame=CGRectMake(r.origin.x+MAX(0,MIN(1,x))*(r.size.width-side),
        r.origin.y+MAX(0,MIN(1,y))*(r.size.height-side),side,side);
    frame=DyyinLiveOverlayAvoidOverlap(self,DyyinLiveEntrySnap(frame,r));
    if (CGRectIsEmpty(frame)) { self.hidden=YES; return; }
    DyyinLiveEntryPlace(self,frame,NO);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    DyyinLiveEntryApplyAppearance(self,self.positionKey);
    UIImage *custom=DyyinLiveEntryCustomizedIcon(self.positionKey,nil);
    BOOL iconOnly=DyyinLiveEntryTextHidden(self.positionKey);
    BOOL hasText=self.detail.text.length>0 && !iconOnly;
    CGFloat scale=DyyinLiveEntryIconScale(self.positionKey);
    CGFloat side=(iconOnly ? 38 : hasText ? 20 : 22)*scale;
    CGFloat width=self.bounds.size.width,height=self.bounds.size.height;
    CGFloat centerY=hasText ? (height-12)/2 : height/2;
    CGRect iconFrame=CGRectMake((width-side)/2,centerY-side/2,side,side);
    DyyinLiveEntryLayoutIcon(self.symbol,custom,iconFrame,self.busy);
    self.detail.frame=CGRectMake(2,height-16,width-4,12); self.detail.hidden=!hasText || self.busy;
    self.spinner.center=CGPointMake(width/2,height/2);
    self.layer.cornerRadius=MIN(width,height)/2;
    self.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:self.layer.cornerRadius].CGPath;
    BOOL transparent=DyyinLiveEntryTransparent(self.positionKey);
    BOOL glass=!transparent && DyyinApplyLiveEntryGlass(self,MIN(width,height)/2);
    if (transparent) {
        for (UIView *sub in self.subviews) if ([sub isKindOfClass:UIVisualEffectView.class]) sub.hidden=YES;
        self.backgroundColor=UIColor.clearColor; self.layer.borderWidth=0; self.layer.shadowOpacity=0;
    } else {
        for (UIView *sub in self.subviews) if ([sub isKindOfClass:UIVisualEffectView.class]) sub.hidden=NO;
    }
    if (glass) {
        BOOL light=[DyyinLiveEntryGlassStyle() isEqualToString:@"light"];
        UIColor *foreground=DyyinCapsuleTextColor() ?: (light ? [UIColor colorWithWhite:.12 alpha:1] : UIColor.whiteColor);
        if (!custom) self.symbol.tintColor=foreground;
        self.detail.textColor=foreground; self.spinner.color=foreground;
    }
}
- (void)setBusy:(BOOL)busy {
    _busy=busy; busy ? [self.spinner startAnimating] : [self.spinner stopAnimating]; [self setNeedsLayout];
}
- (void)pan:(UIPanGestureRecognizer *)g {
    UIView *parent=self.superview; if (!parent) return;
    if (g.state==UIGestureRecognizerStateBegan) { self.dragging=YES; DyyinLiveEntryInteract(self,YES); }
    CGPoint delta=[g translationInView:parent]; CGRect r=[self availableRect];
    CGRect f=CGRectOffset(self.frame,delta.x,delta.y);
    f.origin.x=MAX(CGRectGetMinX(r),MIN(f.origin.x,CGRectGetMaxX(r)-f.size.width));
    f.origin.y=MAX(CGRectGetMinY(r),MIN(f.origin.y,CGRectGetMaxY(r)-f.size.height));
    self.frame=f; [g setTranslation:CGPointZero inView:parent];
    if (g.state==UIGestureRecognizerStateEnded || g.state==UIGestureRecognizerStateCancelled || g.state==UIGestureRecognizerStateFailed) {
        self.dragging=NO;
        DyyinLiveEntryInteract(self,NO);
        CGRect resolved=DyyinLiveOverlayAvoidOverlap(self,DyyinLiveEntrySnap(f,r));
        if (CGRectIsEmpty(resolved)) { self.hidden=YES; return; }
        f=resolved; DyyinLiveEntryPlace(self,f,YES);
        double x=(f.origin.x-r.origin.x)/MAX(1,r.size.width-f.size.width);
        double y=(f.origin.y-r.origin.y)/MAX(1,r.size.height-f.size.height);
        [DyyinPreferences() setObject:@[@(MAX(0,MIN(1,x))),@(MAX(0,MIN(1,y)))] forKey:[self orientationKey]];
    }
}
@end
