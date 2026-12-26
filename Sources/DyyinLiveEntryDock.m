// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveEntryDock.h"
#import "DyyinLiveEntries.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static char DyyinEntryDockKey;
static NSHashTable *DyyinEntryDocks;
static NSMutableDictionary *DyyinEntryDockMemories;

@interface DyyinLiveEntryDockMemoryV103 : NSObject
@property(nonatomic) BOOL idle;
@property(nonatomic) NSUInteger activity;
@end
@implementation DyyinLiveEntryDockMemoryV103 @end

static NSString *DyyinEntryOpacityKey(NSString *identifier) {
    return @{@"liveEntries.collectionPosition":@"liveEntries.opacity",
        @"liveTools.identityPosition":@"liveTools.identityOpacity",@"liveTools.schedulerPosition":@"liveTools.schedulerOpacity",
        @"liveAnalysis.entryPosition":@"liveAnalysis.entryOpacity",@"redEnvelope.entryPosition":@"redEnvelope.entryOpacity",
        @"lucky.entry":@"lucky.entryOpacity",@"superLucky.entryPosition":@"superLucky.entryOpacity"}[identifier ?: @""];
}

@interface DyyinLiveEntryDockV103 : NSObject
@property(nonatomic, weak) UIControl *entry;
@property(nonatomic, weak) UIView *parent;
@property(nonatomic) CGRect parentBounds;
@property(nonatomic) CGRect restingFrame;
@property(nonatomic) BOOL placed;
@property(nonatomic,strong) DyyinLiveEntryDockMemoryV103 *memory;
@property(nonatomic,copy) NSString *identifier;
@property(nonatomic) BOOL pending;
@property(nonatomic) BOOL touching;
@property(nonatomic) BOOL interacting;
@property(nonatomic) NSUInteger generation;
- (void)refresh;
- (void)applyAnimated:(BOOL)animated;
- (void)cancel;
- (void)schedule;
@end

@implementation DyyinLiveEntryDockV103
- (BOOL)visible {
    if (!self.placed || !self.entry.window || self.entry.hidden ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return NO;
    for (UIView *parent=self.entry.superview;parent;parent=parent.superview)
        if (parent.hidden || parent.alpha<=.01) return NO;
    return YES;
}
- (void)cancel {
    self.generation++;
    self.pending=NO;
}
- (CGRect)displayFrame {
    CGRect frame=self.restingFrame;
    if (!self.memory.idle || !DyyinBool(@"liveEntries.snapToEdge")) return frame;
    UIView *parent=self.entry.superview;
    CGRect screen=[parent convertRect:self.entry.window.bounds fromView:self.entry.window];
    CGRect visible=CGRectIntersection(parent.bounds,screen);
    if (CGRectIsEmpty(visible) || CGRectIsNull(visible)) return frame;

    frame.origin.x=CGRectGetMidX(frame)<CGRectGetMidX(visible) ?
        CGRectGetMinX(visible)-frame.size.width*.5 : CGRectGetMaxX(visible)-frame.size.width*.5;
    return frame;
}
- (void)applyAnimated:(BOOL)animated {
    if (!self.placed || !self.entry.superview) return;
    CGRect frame=[self displayFrame];
    NSString *key=DyyinEntryOpacityKey(self.identifier);
    double configured=key ? DyyinNumber(key) : DyyinLiveEntryOpacity();
    CGFloat opacity=self.memory.idle ? (isfinite(configured) && configured>0 ? MAX(.25,MIN(1,configured)) : .55) : 1;
    if (CGRectEqualToRect(self.entry.frame,frame) && fabs(self.entry.alpha-opacity)<.001) return;
    void (^changes)(void)=^{ self.entry.frame=frame; self.entry.alpha=opacity; };
    if (animated && !UIAccessibilityIsReduceMotionEnabled())
        [UIView animateWithDuration:.32 delay:0 options:UIViewAnimationOptionBeginFromCurrentState |
            UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseInOut animations:changes completion:nil];
    else [UIView performWithoutAnimation:changes];
}
- (void)schedule {
    if (self.pending || self.memory.idle || self.touching || self.interacting || ![self visible]) return;
    self.pending=YES;
    NSUInteger generation=++self.generation;
    NSUInteger activity=self.memory.activity;
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.8*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
        DyyinLiveEntryDockV103 *dock=weakSelf;
        if (!dock || dock.generation!=generation) return;
        dock.pending=NO;
        if (![dock visible] || dock.touching || dock.interacting || dock.memory.activity!=activity) return;
        dock.memory.idle=YES;
        [dock applyAnimated:YES];
    });
}
- (void)refresh {
    if (![self visible]) {
        [self cancel]; self.touching=NO; self.interacting=NO;
        return;
    }
    if (self.touching || self.interacting) return;
    [self applyAnimated:NO];
    [self schedule];
}
- (void)touchDown {
    [self cancel]; self.touching=YES;
    self.memory.activity++;

    [UIView animateWithDuration:.16 delay:0 options:UIViewAnimationOptionBeginFromCurrentState |
        UIViewAnimationOptionAllowUserInteraction animations:^{ self.entry.alpha=1; } completion:nil];
}
- (void)touchEnded {
    self.touching=NO;
    if (![self visible] || self.interacting) return;
    self.memory.idle=NO; self.memory.activity++;
    [self applyAnimated:YES]; [self schedule];
}
- (void)touchCancelled {
    self.touching=NO;
    if (![self visible] || self.interacting) return;
    [self applyAnimated:NO]; [self schedule];
}
@end

static DyyinLiveEntryDockV103 *DyyinEntryDock(UIControl *entry) {
    DyyinLiveEntryDockV103 *dock=objc_getAssociatedObject(entry,&DyyinEntryDockKey);
    if (dock) return dock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinEntryDocks=[NSHashTable weakObjectsHashTable];
        DyyinEntryDockMemories=[NSMutableDictionary new];
        for (NSString *name in @[DyyinPreferencesChangedNotification,UIApplicationWillResignActiveNotification,
            UIApplicationDidBecomeActiveNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                for (DyyinLiveEntryDockV103 *item in DyyinEntryDocks.allObjects) {
                    if ([note.name isEqualToString:UIApplicationWillResignActiveNotification]) {
                        [item cancel]; item.touching=NO; item.interacting=NO;
                    } else [item refresh];
                }
            }];
    });
    dock=[DyyinLiveEntryDockV103 new]; dock.entry=entry; dock.memory=[DyyinLiveEntryDockMemoryV103 new];
    objc_setAssociatedObject(entry,&DyyinEntryDockKey,dock,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [DyyinEntryDocks addObject:dock];
    [entry addTarget:dock action:@selector(touchDown) forControlEvents:UIControlEventTouchDown];
    [entry addTarget:dock action:@selector(touchEnded) forControlEvents:UIControlEventTouchUpInside];
    [entry addTarget:dock action:@selector(touchCancelled) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    return dock;
}
void DyyinLiveEntryDockConfigure(UIControl *entry, NSString *identifier) {
    if (!entry || !DyyinEntryOpacityKey(identifier)) return;
    DyyinLiveEntryDockV103 *dock=DyyinEntryDock(entry);
    if ([dock.identifier isEqualToString:identifier]) return;
    [dock cancel]; dock.touching=NO; dock.interacting=NO;
    DyyinLiveEntryDockMemoryV103 *memory=DyyinEntryDockMemories[identifier];
    if (!memory) { memory=[DyyinLiveEntryDockMemoryV103 new]; DyyinEntryDockMemories[identifier]=memory; }
    dock.identifier=identifier; dock.memory=memory;
}
void DyyinLiveEntryDockRefresh(UIControl *entry) {
    [objc_getAssociatedObject(entry,&DyyinEntryDockKey) refresh];
}
CGRect DyyinLiveEntryRestingFrame(UIView *entry) {
    DyyinLiveEntryDockV103 *dock=objc_getAssociatedObject(entry,&DyyinEntryDockKey);
    return dock.placed && !dock.interacting ? dock.restingFrame : entry.frame;
}
void DyyinLiveEntryPlace(UIControl *entry, CGRect frame, BOOL animated) {
    if (!entry.superview || CGRectIsEmpty(frame) || CGRectIsNull(frame)) return;
    DyyinLiveEntryDockV103 *dock=DyyinEntryDock(entry);
    if (dock.interacting) return;
    BOOL moved=dock.parent!=entry.superview || !CGRectEqualToRect(dock.parentBounds,entry.superview.bounds);
    if (moved) {
        [dock cancel]; dock.touching=NO;
        [entry.layer removeAllAnimations];
    }
    dock.parent=entry.superview; dock.parentBounds=entry.superview.bounds;
    dock.restingFrame=frame; dock.placed=YES;
    if (!dock.touching) [dock applyAnimated:animated];
    [dock schedule];
}
void DyyinLiveEntryInteract(UIControl *entry, BOOL interacting) {
    DyyinLiveEntryDockV103 *dock=DyyinEntryDock(entry);
    [dock cancel]; dock.interacting=interacting;
    if (interacting) {
        dock.memory.activity++; dock.memory.idle=NO;
        dock.touching=NO;
        [entry.layer removeAllAnimations];
        [dock applyAnimated:NO];
    } else {

        dock.restingFrame=entry.frame;
        [dock schedule];
    }
}
void DyyinLiveEntryKeepAwake(UIControl *entry, BOOL awake) {
    DyyinLiveEntryDockV103 *dock=DyyinEntryDock(entry);
    [dock cancel]; dock.interacting=awake; dock.touching=NO;
    if (awake) { dock.memory.activity++; dock.memory.idle=NO; }
    [dock applyAnimated:YES];
    if (!awake) [dock schedule];
}
