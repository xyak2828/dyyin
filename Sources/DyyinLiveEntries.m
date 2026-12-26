// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveEntries.h"
#import "DyyinLiveFloatingButton.h"
#import "DyyinLiveEntryAsset.h"
#import "DyyinLiveEntryAppearance.h"
#import "DyyinLiveTools.h"
#import "DyyinLiveInfo.h"
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>
#import <math.h>

static char DyyinEntryRecordKey, DyyinEntryCollectionKey, DyyinEntryAppearanceStateKey, DyyinEntryCustomIconKey;
static NSHashTable *DyyinEntryCollections;
static NSMutableDictionary *DyyinEntryIcons,*DyyinEntryIconSources;
static NSHashTable<UIView *> *DyyinEntryViews;

@interface DyyinLiveEntryRecordV103 : NSObject
@property(nonatomic, weak) UIControl *control;
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy) NSString *detail;
@property(nonatomic, strong) UIImage *icon;
@property(nonatomic) BOOL requestedHidden;
@property(nonatomic) BOOL synthetic;
@end
@implementation DyyinLiveEntryRecordV103 @end

@interface DyyinLiveEntryTileV103 : UIControl
@property(nonatomic, strong) DyyinLiveEntryRecordV103 *record;
@property(nonatomic, strong) UIImageView *symbol;
@property(nonatomic, strong) UILabel *nameLabel;
@property(nonatomic, strong) UILabel *statusLabel;
- (void)refresh;
@end
@implementation DyyinLiveEntryTileV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.backgroundColor=DyyinCardBackground(); self.layer.cornerRadius=14;
        _symbol=[UIImageView new]; _symbol.contentMode=UIViewContentModeScaleAspectFit;
        _nameLabel=[UILabel new]; _nameLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; _nameLabel.textColor=UIColor.labelColor;
        _statusLabel=[UILabel new]; _statusLabel.font=[UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightRegular];
        _statusLabel.textColor=UIColor.secondaryLabelColor;
        for (UILabel *label in @[_nameLabel,_statusLabel]) { label.textAlignment=NSTextAlignmentCenter; label.adjustsFontSizeToFitWidth=YES; label.minimumScaleFactor=.8; }
        for (UIView *view in @[_symbol,_nameLabel,_statusLabel]) { view.userInteractionEnabled=NO; [self addSubview:view]; }
        self.isAccessibilityElement=YES; self.accessibilityTraits=UIAccessibilityTraitButton;
    }
    return self;
}
- (void)refresh {
    self.overrideUserInterfaceStyle=DyyinInterfaceStyle(); self.symbol.tintColor=DyyinAccent();
    DyyinLiveEntryApplyAppearance(self,self.record.identifier);
    if (!DyyinLiveEntryTransparent(self.record.identifier) && DyyinApplyLiveEntryGlass(self,14)) {
        BOOL light=[DyyinLiveEntryGlassStyle() isEqualToString:@"light"];
        self.nameLabel.textColor=light ? UIColor.labelColor : UIColor.whiteColor;
        self.statusLabel.textColor=light ? UIColor.secondaryLabelColor : [UIColor colorWithWhite:1 alpha:.75];
    }
    self.symbol.image=self.record.icon;
    self.nameLabel.text=self.record.title; self.statusLabel.text=self.record.detail;
    self.accessibilityLabel=[NSString stringWithFormat:@"%@ %@",self.record.title,self.record.detail ?: @""];
    self.enabled=self.record.synthetic || self.record.control.enabled;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat width=self.bounds.size.width;
    DyyinLiveEntryApplyAppearance(self,self.record.identifier);
    if (!DyyinLiveEntryTransparent(self.record.identifier)) DyyinApplyLiveEntryGlass(self,14);
    UIImage *custom=DyyinLiveEntryCustomizedIcon(self.record.identifier,nil);
    BOOL iconOnly=DyyinLiveEntryTextHidden(self.record.identifier);
    CGFloat scale=DyyinLiveEntryIconScale(self.record.identifier);
    CGFloat height=self.bounds.size.height;
    CGFloat side=MIN(MAX(0,width-8),(iconOnly ? 60 : 22)*scale);
    CGFloat centerY=iconOnly ? height/2 : (height-34)/2;
    CGRect iconFrame=CGRectMake((width-side)/2,centerY-side/2,side,side);
    DyyinLiveEntryLayoutIcon(self.symbol,custom,iconFrame,NO);
    self.nameLabel.hidden=iconOnly;
    self.statusLabel.hidden=iconOnly;
    self.nameLabel.frame=CGRectMake(4,height-38,width-8,18); self.statusLabel.frame=CGRectMake(4,height-18,width-8,14);
}
@end

@interface DyyinLiveEntryCollectionV103 : NSObject
@property(nonatomic, weak) UIViewController *host;
@property(nonatomic, weak) UIView *root;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic, strong) DyyinLiveFloatingButtonV103 *button;
@property(nonatomic, strong) UIView *menu;
@property(nonatomic, strong) UIView *panel;
@property(nonatomic, strong) UIScrollView *scroll;
@property(nonatomic, strong) NSArray<DyyinLiveEntryTileV103 *> *tiles;
@property(nonatomic, strong) NSArray<DyyinLiveEntryRecordV103 *> *visibleEntries;
@property(nonatomic, strong) DyyinLiveEntryRecordV103 *cardIdentityRecord;
@property(nonatomic, strong) DyyinLiveEntryRecordV103 *clockRecord;
@property(nonatomic) BOOL queued;
@property(nonatomic) CGRect menuBounds;
- (void)refresh;
- (void)queueRefresh;
- (void)layoutTiles;
- (void)close;
@end

static NSDictionary *DyyinEntryTitles(void) {
    return @{@"liveInfo.duration": @"开播时长", @"liveTools.identityPosition": @"直播身份", @"liveAnalysis.entryPosition": @"直播数据",
        @"redEnvelope.entryPosition": @"红包助手", @"superLucky.entryPosition": @"超级福袋",
        @"lucky.entry": @"福袋助手", @"liveTools.cardIdentity": @"卡片身份", @"liveTools.schedulerPosition": @"定时弹幕"};
}

BOOL DyyinLiveClockIsCollected(void) {
    return DyyinBool(@"liveEntries.collectDuration") && DyyinBool(@"liveEntries.collect") && DyyinBool(@"liveInfo.duration");
}
CGFloat DyyinLiveEntryOpacity(void) {
    double value=DyyinNumber(@"liveEntries.opacity");
    return isfinite(value) ? MAX(.25,MIN(1,value)) : .55;
}
CGFloat DyyinLiveEntryIconScale(NSString *identifier) {
    if (!identifier.length) return 1;
    id stored=[DyyinPreferences() objectForKey:DyyinLiveEntryScaleKey(identifier)];
    if (![stored isKindOfClass:NSNumber.class] || !isfinite([stored doubleValue])) return 1;
    return MAX(.5,MIN(1.5,[stored doubleValue]));
}
NSString *DyyinLiveEntryIconKey(NSString *identifier) {
    return [@"liveEntries.icon." stringByAppendingString:identifier];
}
NSString *DyyinLiveEntryTransparentKey(NSString *identifier) {
    return [@"liveEntries.transparent." stringByAppendingString:identifier];
}
NSString *DyyinLiveEntryHideTextKey(NSString *identifier) {
    return [@"liveEntries.hideText." stringByAppendingString:identifier];
}
BOOL DyyinLiveEntryTextHidden(NSString *identifier) {
    if (!identifier.length) return NO;
    if ([DyyinString(DyyinLiveEntryIconKey(identifier)) hasPrefix:@"asset:"] && !DyyinLiveEntryCustomizedIcon(identifier,nil)) return NO;
    id stored=[DyyinPreferences() objectForKey:DyyinLiveEntryHideTextKey(identifier)];
    if ([stored isKindOfClass:NSNumber.class]) return [stored boolValue];

    return DyyinLiveEntryTransparent(identifier) && DyyinLiveEntryCustomizedIcon(identifier,nil)!=nil;
}
UIImage *DyyinLiveEntryCustomizedIcon(NSString *identifier, UIImage *fallback) {
    if (!identifier.length) return fallback;
    NSString *encoded=DyyinString(DyyinLiveEntryIconKey(identifier));
    static dispatch_once_t once;
    dispatch_once(&once,^{ DyyinEntryIcons=[NSMutableDictionary new]; DyyinEntryIconSources=[NSMutableDictionary new]; });
    if (!encoded.length || encoded.length>512*1024) {
        [DyyinEntryIcons removeObjectForKey:identifier]; [DyyinEntryIconSources removeObjectForKey:identifier];
        return fallback;
    }
    if ([DyyinEntryIconSources[identifier] isEqual:encoded]) return DyyinEntryIcons[identifier] ?: fallback;
    if (DyyinIsLiveEntryAsset(encoded)) {
        DyyinEntryIconSources[identifier]=encoded;
        [DyyinEntryIcons removeObjectForKey:identifier];
        DyyinLoadLiveEntryAsset(encoded,^(UIImage *poster) {
            if (![DyyinString(DyyinLiveEntryIconKey(identifier)) isEqual:encoded] ||
                ![DyyinEntryIconSources[identifier] isEqual:encoded]) return;
            if (poster) DyyinEntryIcons[identifier]=poster;
            for (UIView *view in DyyinEntryViews.allObjects) [view setNeedsLayout];
            [NSNotificationCenter.defaultCenter postNotificationName:DyyinPreferencesChangedNotification object:nil
                userInfo:@{@"key":DyyinLiveEntryIconKey(identifier)}];
        });
        return fallback;
    }
    NSData *data=[[NSData alloc] initWithBase64EncodedString:encoded options:0];
    CGImageSourceRef source=data.length<=384*1024 ? CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL) : NULL;
    CGImageRef cg=source ? CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)@{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@256,
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately:@YES}) : NULL;
    if (source) CFRelease(source);
    UIImage *custom=cg ? [UIImage imageWithCGImage:cg scale:1 orientation:UIImageOrientationUp] : nil;
    if (cg) CGImageRelease(cg);
    DyyinEntryIconSources[identifier]=encoded;
    if (custom) DyyinEntryIcons[identifier]=custom; else [DyyinEntryIcons removeObjectForKey:identifier];
    return custom ?: fallback;
}
BOOL DyyinLiveEntryTransparent(NSString *identifier) {
    return identifier.length && DyyinBool(DyyinLiveEntryTransparentKey(identifier));
}
BOOL DyyinLiveEntryApplyAppearance(UIView *entry, NSString *identifier) {
    if (!DyyinEntryViews) DyyinEntryViews=[NSHashTable weakObjectsHashTable];
    [DyyinEntryViews addObject:entry];
    BOOL transparent=DyyinLiveEntryTransparent(identifier);
    NSString *token=identifier.length ? DyyinString(DyyinLiveEntryIconKey(identifier)) : nil;
    if (DyyinIsLiveEntryAsset(token) && !DyyinLiveEntryCustomizedIcon(identifier,nil)) transparent=NO;
    NSMutableDictionary *appearance=objc_getAssociatedObject(entry,&DyyinEntryAppearanceStateKey);
    if (transparent) {
        if (!appearance) {
            appearance=[@{@"background":entry.backgroundColor ?: NSNull.null,
                @"borderWidth":@(entry.layer.borderWidth),@"shadowOpacity":@(entry.layer.shadowOpacity),@"clips":@(entry.clipsToBounds)} mutableCopy];
            objc_setAssociatedObject(entry,&DyyinEntryAppearanceStateKey,appearance,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else {

            if (![entry.backgroundColor isEqual:UIColor.clearColor]) appearance[@"background"]=entry.backgroundColor ?: NSNull.null;
            if (entry.layer.borderWidth>0) appearance[@"borderWidth"]=@(entry.layer.borderWidth);
            if (entry.layer.shadowOpacity>0) appearance[@"shadowOpacity"]=@(entry.layer.shadowOpacity);
        }
        entry.backgroundColor=UIColor.clearColor; entry.layer.borderWidth=0; entry.layer.shadowOpacity=0;
        entry.clipsToBounds=NO;
    } else if (appearance) {
        if ([entry.backgroundColor isEqual:UIColor.clearColor])
            entry.backgroundColor=appearance[@"background"]==NSNull.null ? nil : appearance[@"background"];
        if (entry.layer.borderWidth==0) entry.layer.borderWidth=[appearance[@"borderWidth"] doubleValue];
        if (entry.layer.shadowOpacity==0) entry.layer.shadowOpacity=[appearance[@"shadowOpacity"] floatValue];
        entry.clipsToBounds=[appearance[@"clips"] boolValue];
        objc_setAssociatedObject(entry,&DyyinEntryAppearanceStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return transparent;
}
void DyyinLiveEntryRefreshPlayback(UIImageView *symbol) {
    [(DyyinLiveEntryImageViewV103 *)objc_getAssociatedObject(symbol,&DyyinEntryCustomIconKey) refreshPlayback];
}
void DyyinLiveEntryLayoutIcon(UIImageView *symbol, UIImage *customIcon, CGRect frame, BOOL hidden) {
    UIImageView *customView=objc_getAssociatedObject(symbol,&DyyinEntryCustomIconKey);
    symbol.frame=frame;
    symbol.hidden=hidden || customIcon!=nil;
    if (!customIcon) {
        if (customView) {
            [customView removeFromSuperview];
            objc_setAssociatedObject(symbol,&DyyinEntryCustomIconKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!customView) {
        customView=[[DyyinLiveEntryImageViewV103 alloc] initWithFrame:CGRectZero];
        customView.userInteractionEnabled=NO; customView.isAccessibilityElement=NO;
        [symbol.superview insertSubview:customView aboveSubview:symbol];
        objc_setAssociatedObject(symbol,&DyyinEntryCustomIconKey,customView,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (customView.image!=customIcon) customView.image=customIcon;
    customView.frame=frame; customView.hidden=hidden;
}
CGRect DyyinLiveEntrySnap(CGRect frame, CGRect available) {
    if (DyyinBool(@"liveEntries.snapToEdge"))
        frame.origin.x=CGRectGetMidX(frame)<CGRectGetMidX(available) ? CGRectGetMinX(available) : CGRectGetMaxX(available)-frame.size.width;
    return frame;
}
BOOL DyyinLiveEntryHidden(UIControl *entry, BOOL requestedHidden, NSString *identifier, UIImage *icon, NSString *detail) {
    DyyinLiveEntryDockConfigure(entry,identifier);
    NSString *title=identifier ? DyyinEntryTitles()[identifier] : nil;
    if (!title) return requestedHidden;
    if ([identifier isEqualToString:@"liveTools.identityPosition"]) {
        NSString *cardStatus=DyyinBool(@"liveTools.cardIdentity") ? @"卡片入口开" : @"卡片入口关";
        detail=[NSString stringWithFormat:@"%@ · %@",detail.length ? detail : @"账号",cardStatus];
    }
    DyyinLiveEntryRecordV103 *record=objc_getAssociatedObject(entry,&DyyinEntryRecordKey);
    if (!record) {
        record=[DyyinLiveEntryRecordV103 new]; record.control=entry; record.identifier=identifier; record.title=title;
        objc_setAssociatedObject(entry,&DyyinEntryRecordKey,record,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL changed=record.requestedHidden!=requestedHidden || record.icon!=icon || ![record.detail isEqualToString:detail ?: @""];
    record.requestedHidden=requestedHidden; record.icon=icon; record.detail=detail ?: @"";
    DyyinLiveEntryCollectionV103 *collection=objc_getAssociatedObject(entry.superview,&DyyinEntryCollectionKey);
    if (changed) [collection queueRefresh];
    return requestedHidden || DyyinBool(@"liveEntries.collect");
}
void DyyinLiveEntryRefresh(UIControl *entry) {
    DyyinLiveEntryRecordV103 *record=objc_getAssociatedObject(entry,&DyyinEntryRecordKey);
    if (record) entry.hidden=record.requestedHidden;
    DyyinLiveEntryDockRefresh(entry);
}

@implementation DyyinLiveEntryCollectionV103
- (void)dealloc { [self.button removeFromSuperview]; [self.menu removeFromSuperview]; }
- (void)queueRefresh {
    if (self.queued) return;
    self.queued=YES; __weak typeof(self) weakSelf=self;
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinLiveEntryCollectionV103 *collection=weakSelf;
        @try { [collection refresh]; } @finally { collection.queued=NO; }
    });
}
- (NSArray *)availableEntries {
    NSMutableArray *records=[NSMutableArray new];
    for (UIView *view in self.root.subviews) {
        DyyinLiveEntryRecordV103 *record=objc_getAssociatedObject(view,&DyyinEntryRecordKey);
        if (record && !record.requestedHidden && (record.synthetic || record.control.window)) {
            [records addObject:record];
        }
    }
    if (DyyinBool(@"liveEntries.collect")) {
        if (!self.cardIdentityRecord) {
            self.cardIdentityRecord=[DyyinLiveEntryRecordV103 new];
            self.cardIdentityRecord.identifier=@"liveTools.cardIdentity";
            self.cardIdentityRecord.title=DyyinEntryTitles()[@"liveTools.cardIdentity"];
            self.cardIdentityRecord.icon=[UIImage systemImageNamed:@"person.crop.circle.badge.checkmark"];
            self.cardIdentityRecord.synthetic=YES;
        }
        self.cardIdentityRecord.detail=DyyinBool(@"liveTools.cardIdentity") ? @"已开启 · 点卡片选身份" : @"已关闭 · 点此开启";
        [records addObject:self.cardIdentityRecord];
    }
    if (self.roomID.length && DyyinLiveClockIsCollected()) {
        if (!self.clockRecord) {
            self.clockRecord=[DyyinLiveEntryRecordV103 new];
            self.clockRecord.identifier=@"liveInfo.duration";
            self.clockRecord.title=DyyinEntryTitles()[@"liveInfo.duration"];
            self.clockRecord.icon=[UIImage systemImageNamed:@"clock.fill"];
            self.clockRecord.synthetic=YES;
        }
        self.clockRecord.detail=DyyinLiveClockDigits(self.host,self.roomID) ?: @"暂无开播时间";
        [records addObject:self.clockRecord];
    } else self.clockRecord=nil;
    NSArray *order=@[@"liveTools.identityPosition",@"liveTools.cardIdentity",@"liveInfo.duration",@"liveAnalysis.entryPosition",@"redEnvelope.entryPosition",@"lucky.entry",@"superLucky.entryPosition",@"liveTools.schedulerPosition"];
    [records sortUsingComparator:^NSComparisonResult(DyyinLiveEntryRecordV103 *a,DyyinLiveEntryRecordV103 *b) {
        NSUInteger first=[order indexOfObject:a.identifier], second=[order indexOfObject:b.identifier];
        return first<second ? NSOrderedAscending : first>second ? NSOrderedDescending : NSOrderedSame;
    }];
    return records;
}
- (BOOL)active {
    return DyyinBool(@"liveEntries.collect") && self.root==self.host.viewIfLoaded &&
        !DyyinLiveOverlaysHidden(self.root) && DyyinLiveToolsOwnerIsCurrent(self.host,self.roomID) &&
        DyyinLiveOverlayTouchAllowed(self.host,nil);
}
- (void)refresh {
    for (UIView *view in self.root.subviews) {
        if (!objc_getAssociatedObject(view,&DyyinEntryRecordKey)) continue;
        DyyinLiveEntryRefresh((UIControl *)view);
        [view setNeedsLayout];
        if (!DyyinBool(@"liveEntries.collect") && [view isKindOfClass:DyyinLiveFloatingButtonV103.class])
            [(DyyinLiveFloatingButtonV103 *)view fitInParent];
    }

    if (self.roomID.length && DyyinBool(@"liveInfo.duration")) DyyinLiveClockActivateIfNeeded(self.host,self.roomID);
    NSArray *entries=[self availableEntries];
    BOOL changed=![entries isEqualToArray:self.visibleEntries];
    self.visibleEntries=entries;
    if (![self active] || !entries.count) { [self close]; [self.button removeFromSuperview]; return; }
    if (!self.button) {
        self.button=[[DyyinLiveFloatingButtonV103 alloc] initWithFrame:CGRectMake(0,0,44,44)];
        self.button.positionKey=@"liveEntries.collectionPosition"; self.button.defaultPosition=CGPointMake(1,.4);
        self.button.symbol.image=[UIImage systemImageNamed:@"square.grid.2x2.fill"];
        self.button.detail.text=@"工具"; self.button.accessibilityLabel=@"直播悬浮入口";
        self.button.accessibilityHint=@"点按展开，拖动调整位置";
        [self.button addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    }
    if (self.button.superview!=self.root) [self.root addSubview:self.button];
    self.button.overrideUserInterfaceStyle=DyyinInterfaceStyle();
    self.button.backgroundColor=DyyinCardBackground(); self.button.symbol.tintColor=DyyinAccent();
    self.button.detail.textColor=UIColor.labelColor;
    self.button.layer.borderColor=[[DyyinAccent() colorWithAlphaComponent:.3] resolvedColorWithTraitCollection:self.button.traitCollection].CGColor;
    self.button.hidden=NO; [self.button refreshGlassStyle]; [self.button fitInParent];
    if (self.menu) {
        self.menu.overrideUserInterfaceStyle=DyyinInterfaceStyle();
        self.panel.layer.borderColor=[UIColor.separatorColor resolvedColorWithTraitCollection:self.menu.traitCollection].CGColor;
        self.menu.tintColor=DyyinAccent();
    }
    if (self.menu && (changed || !CGRectEqualToRect(self.menuBounds,self.root.bounds))) [self close];
    if (self.menu) [self layoutTiles];
    for (DyyinLiveEntryTileV103 *tile in self.tiles) [tile refresh];
    [self.root bringSubviewToFront:self.button];
    if (self.menu) [self.root bringSubviewToFront:self.menu];
}
- (CGFloat)tileHeight {
    CGFloat scale=1;
    for (DyyinLiveEntryRecordV103 *record in self.visibleEntries)
        scale=MAX(scale,DyyinLiveEntryIconScale(record.identifier));
    return ceil(72+60*(scale-1));
}
- (void)layoutTiles {
    CGFloat width=(self.scroll.bounds.size.width-8)/2, height=self.tileHeight;
    for (NSUInteger i=0;i<self.tiles.count;i++)
        self.tiles[i].frame=CGRectMake((i%2)*(width+8),(i/2)*(height+8),width,height);
    self.scroll.contentSize=CGSizeMake(self.scroll.bounds.size.width,ceil(self.tiles.count/2.0)*(height+8));
}
- (void)close {
    if (self.menu) DyyinLiveEntryKeepAwake(self.button,NO);
    [self.menu removeFromSuperview]; self.menu=nil; self.panel=nil; self.scroll=nil; self.tiles=nil;
    self.button.accessibilityValue=@"已收起";
}
- (void)toggle {
    if (self.menu) { [self close]; return; }
    [self refresh]; if (![self active] || !self.visibleEntries.count) return;
    UIView *root=self.root; CGRect safe=CGRectInset(UIEdgeInsetsInsetRect(root.bounds,root.safeAreaInsets),10,10);
    CGFloat width=MIN(252,safe.size.width), height=MIN(52+ceil(self.visibleEntries.count/2.0)*(self.tileHeight+8),safe.size.height);
    if (width<160 || height<120) return;
    DyyinLiveEntryKeepAwake(self.button,YES);
    UIView *menu=[[UIView alloc] initWithFrame:root.bounds]; self.menu=menu; self.menuBounds=root.bounds;
    menu.overrideUserInterfaceStyle=DyyinInterfaceStyle(); menu.tintColor=DyyinAccent();
    UIButton *outside=[UIButton buttonWithType:UIButtonTypeCustom]; outside.frame=menu.bounds;
    outside.accessibilityLabel=@"收起直播工具"; [outside addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [menu addSubview:outside];
    CGFloat x=CGRectGetMidX(self.button.frame)<CGRectGetMidX(safe) ? CGRectGetMinX(safe) : CGRectGetMaxX(safe)-width;
    CGFloat y=CGRectGetMaxY(self.button.frame)+8;
    if (y+height>CGRectGetMaxY(safe)) y=MAX(CGRectGetMinY(safe),CGRectGetMinY(self.button.frame)-height-8);
    UIView *panel=[[UIView alloc] initWithFrame:CGRectMake(x,y,width,height)]; self.panel=panel;
    panel.backgroundColor=DyyinBackground(); panel.layer.cornerRadius=20; panel.layer.cornerCurve=kCACornerCurveContinuous;
    panel.layer.borderWidth=.5; panel.clipsToBounds=YES; [menu addSubview:panel];
    panel.layer.borderColor=[UIColor.separatorColor resolvedColorWithTraitCollection:panel.traitCollection].CGColor;
    BOOL panelGlass=DyyinApplyLiveEntryGlass(panel,20);
    UILabel *title=[[UILabel alloc] initWithFrame:CGRectMake(16,12,width-64,24)]; title.text=@"直播工具";
    title.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    title.textColor=panelGlass && ![DyyinLiveEntryGlassStyle() isEqualToString:@"light"] ? UIColor.whiteColor : UIColor.labelColor;
    [panel addSubview:title];
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem]; close.frame=CGRectMake(width-46,2,44,44);
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    close.accessibilityLabel=@"收起"; [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [panel addSubview:close];
    UIScrollView *scroll=[[UIScrollView alloc] initWithFrame:CGRectMake(8,44,width-16,height-52)]; self.scroll=scroll;
    for (UIView *ancestor=root;ancestor;ancestor=ancestor.superview)
        for (UIGestureRecognizer *gesture in ancestor.gestureRecognizers)
            if ([gesture isKindOfClass:UIPanGestureRecognizer.class]) [gesture requireGestureRecognizerToFail:scroll.panGestureRecognizer];
    [panel addSubview:scroll]; NSMutableArray *tiles=[NSMutableArray new];
    for (NSUInteger index=0;index<self.visibleEntries.count;index++) {
        DyyinLiveEntryTileV103 *tile=[[DyyinLiveEntryTileV103 alloc] initWithFrame:CGRectZero];
        tile.record=self.visibleEntries[index]; [tile refresh];
        [tile addTarget:self action:@selector(selectEntry:) forControlEvents:UIControlEventTouchUpInside]; [scroll addSubview:tile]; [tiles addObject:tile];
    }
    self.tiles=tiles; [self layoutTiles];
    menu.accessibilityViewIsModal=YES; [root addSubview:menu]; self.button.accessibilityValue=@"已展开";
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        panel.alpha=0; panel.transform=CGAffineTransformMakeScale(.96,.96);
        [UIView animateWithDuration:.2 animations:^{ panel.alpha=1; panel.transform=CGAffineTransformIdentity; }];
    }
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification,title);
}
- (void)selectEntry:(DyyinLiveEntryTileV103 *)tile {
    DyyinLiveEntryRecordV103 *record=tile.record;
    if (record.synthetic && [record.identifier isEqualToString:@"liveInfo.duration"]) {
        if (record!=self.clockRecord || !DyyinLiveClockIsCollected() || ![self active]) { [self close]; return; }
        NSString *digits=DyyinLiveClockDigits(self.host,self.roomID);
        DyyinToast(digits.length ? [@"开播时长 " stringByAppendingString:digits] : @"暂未取得本场开播时间");
        return;
    }
    if ([record.identifier isEqualToString:@"liveTools.cardIdentity"] && record.synthetic) {
        if (![self active]) { [self close]; return; }
        BOOL enabled=!DyyinBool(@"liveTools.cardIdentity");
        DyyinSet(@"liveTools.cardIdentity",@(enabled));
        DyyinToast(enabled ? @"直播卡片身份入口已开启" : @"直播卡片身份入口已关闭");
        [self queueRefresh];
        return;
    }
    if (![self active] || record.requestedHidden || record.control.superview!=self.root || !record.control.enabled) { [self close]; return; }
    [self close];
    [record.control sendActionsForControlEvents:UIControlEventTouchUpInside];
}
@end

void DyyinLiveEntriesRefresh(UIViewController *host, NSString *roomID) {
    UIView *root=host.viewIfLoaded; if (!root || !roomID.length) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinEntryCollections=[NSHashTable weakObjectsHashTable];
        for (NSString *name in @[DyyinPreferencesChangedNotification,DyyinLiveOverlaysVisibilityDidChangeNotification,
            UIApplicationWillResignActiveNotification,UIApplicationDidBecomeActiveNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                for (DyyinLiveEntryCollectionV103 *collection in DyyinEntryCollections.allObjects) {
                    if ([note.name isEqualToString:UIApplicationWillResignActiveNotification]) { [collection close]; collection.button.hidden=YES; }
                    else [collection queueRefresh];
                }
            }];
    });
    DyyinLiveEntryCollectionV103 *collection=objc_getAssociatedObject(root,&DyyinEntryCollectionKey);
    if (!collection) {
        collection=[DyyinLiveEntryCollectionV103 new]; collection.root=root;
        objc_setAssociatedObject(root,&DyyinEntryCollectionKey,collection,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DyyinEntryCollections addObject:collection];
    }
    if (collection.roomID.length && ![collection.roomID isEqualToString:roomID]) {
        [collection close]; collection.clockRecord=nil;
        for (UIView *entry in root.subviews)
            if (objc_getAssociatedObject(entry,&DyyinEntryRecordKey)) entry.hidden=YES;
    }
    collection.host=host; collection.roomID=roomID; [collection queueRefresh];
}

void DyyinLiveEntriesClockReady(void) {
    if (!DyyinBool(@"liveInfo.duration")) return;
    for (DyyinLiveEntryCollectionV103 *collection in DyyinEntryCollections.allObjects)
        if (collection.roomID.length) [collection queueRefresh];
}

void DyyinLiveEntriesUpdateClock(UIViewController *host, NSString *roomID, NSString *digits) {
    DyyinLiveEntryCollectionV103 *collection=objc_getAssociatedObject(host.viewIfLoaded,&DyyinEntryCollectionKey);
    if (!collection.menu || !collection.clockRecord || collection.host!=host || ![collection.roomID isEqual:roomID] || !DyyinLiveClockIsCollected()) return;
    NSString *detail=digits.length ? digits : @"暂无开播时间";
    if ([collection.clockRecord.detail isEqual:detail]) return;
    collection.clockRecord.detail=detail;
    for (DyyinLiveEntryTileV103 *tile in collection.tiles) if (tile.record==collection.clockRecord) {
        tile.statusLabel.text=detail;
        tile.accessibilityLabel=[NSString stringWithFormat:@"%@ %@",tile.record.title,detail];
        break;
    }
}
BOOL DyyinLiveEntriesMenuVisible(UIViewController *host) {
    UIView *root = host.viewIfLoaded;
    DyyinLiveEntryCollectionV103 *collection = objc_getAssociatedObject(root,&DyyinEntryCollectionKey);
    return collection.menu.window && collection.menu.superview == root && !collection.menu.hidden;
}
void DyyinLiveEntriesDeactivate(UIViewController *host) {
    DyyinLiveEntryCollectionV103 *collection=objc_getAssociatedObject(host.viewIfLoaded,&DyyinEntryCollectionKey);
    collection.roomID=nil; collection.clockRecord=nil; [collection close]; [collection.button removeFromSuperview];
    for (UIView *entry in host.viewIfLoaded.subviews)
        if (objc_getAssociatedObject(entry,&DyyinEntryRecordKey)) entry.hidden=YES;
}
void DyyinResetLiveEntryPositions(void) {
    for (NSString *prefix in @[@"liveTools.identityPosition",@"liveAnalysis.entryPosition",@"redEnvelope.entryPosition",
        @"superLucky.entryPosition",@"liveTools.schedulerPosition",@"liveEntries.collectionPosition"])
        for (NSString *orientation in @[@"portrait",@"landscape"])
            [DyyinPreferences() removeObjectForKey:[NSString stringWithFormat:@"%@.%@",prefix,orientation]];
    [DyyinPreferences() removeObjectForKey:@"lucky.cardX"]; [DyyinPreferences() removeObjectForKey:@"lucky.cardY"];
    [NSNotificationCenter.defaultCenter postNotificationName:DyyinPreferencesChangedNotification object:nil userInfo:@{@"key":@"liveEntries.position"}];
}
