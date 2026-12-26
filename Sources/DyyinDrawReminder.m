// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinDrawReminder.h"
#import "DyyinDrawReminderPolicy.h"
#import "DyyinCore.h"
#import "DyyinAvatar.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinLiveTools.h"
#include <math.h>
#include <string.h>
#include <mach/mach_time.h>
BOOL DyyinLiveRoomRouteAvailable(NSDictionary *target) {
    NSString *route=DyyinDrawReminderRoute(target);
    Class router=NSClassFromString(@"AWERouter"); SEL sel=NSSelectorFromString(@"transferToURLString:");
    NSMethodSignature *sig=[router methodSignatureForSelector:sel];
    return route.length && sig.numberOfArguments==3 && strchr("Bc",*sig.methodReturnType) && *[sig getArgumentTypeAtIndex:2]=='@';
}
NSString *DyyinNavigateToLiveRoom(NSDictionary *target) {
    if (!DyyinLiveRoomRouteAvailable(target)) return @"当前版本暂不支持快捷进入直播间";
    NSString *route=DyyinDrawReminderRoute(target);
    Class router=NSClassFromString(@"AWERouter"); SEL sel=NSSelectorFromString(@"transferToURLString:");
    return ((BOOL (*)(id,SEL,id))objc_msgSend)(router,sel,route) ? nil : @"未能打开直播入口，请稍后从主播主页进入";
}
static double DRClock(void) { static mach_timebase_info_data_t scale; static dispatch_once_t once; dispatch_once(&once,^{ mach_timebase_info(&scale); }); return (double)mach_continuous_time()*scale.numer/scale.denom/1e9; }
@interface DyyinDrawCardV103 : UIViewController
@property(nonatomic,strong) NSDictionary *record;
@property(nonatomic,strong) UILabel *countdown;
@property(nonatomic,copy) void (^choice)(BOOL);
- (void)updateRemaining:(double)remaining;
@end
@implementation DyyinDrawCardV103
- (void)viewDidLoad {
    [super viewDidLoad]; DyyinStyleController(self); self.view.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.35];
    UIView *card=[UIView new]; card.backgroundColor=DyyinCardBackground(); card.layer.cornerRadius=22; card.clipsToBounds=YES; card.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:card];
    UIScrollView *scroll=[UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints=NO; [card addSubview:scroll];
    UIStackView *stack=[UIStackView new]; stack.axis=UILayoutConstraintAxisVertical; stack.spacing=11; stack.translatesAutoresizingMaskIntoConstraints=NO; [scroll addSubview:stack];
    UILabel *heading=[self label:[self.record[@"kind"] isEqual:@"lucky"] ? @"福袋即将开奖" : @"超级福袋即将开奖" style:UIFontTextStyleHeadline]; [stack addArrangedSubview:heading];
    UIImageView *avatar=[UIImageView new]; avatar.clipsToBounds=YES; avatar.layer.cornerRadius=25; avatar.contentMode=UIViewContentModeScaleAspectFill;
    [NSLayoutConstraint activateConstraints:@[[avatar.widthAnchor constraintEqualToConstant:50],[avatar.heightAnchor constraintEqualToConstant:50]]];
    DyyinLoadAvatar(avatar,self.record[@"avatar"],self.record[@"room"]);
    UILabel *name=[self label:[self.record[@"name"] length] ? self.record[@"name"] : @"已参与的直播间" style:UIFontTextStyleBody];
    NSString *handle=[self.record[@"handle"] length] ? [@"抖音号：" stringByAppendingString:self.record[@"handle"]] : @"抖音号暂未返回";
    UILabel *account=[self label:handle style:UIFontTextStyleCaption1]; account.textColor=UIColor.secondaryLabelColor;
    UIStackView *person=[[UIStackView alloc] initWithArrangedSubviews:@[name,account]]; person.axis=UILayoutConstraintAxisVertical; person.spacing=4;
    UIStackView *host=[[UIStackView alloc] initWithArrangedSubviews:@[avatar,person]]; host.spacing=12; host.alignment=UIStackViewAlignmentCenter; [stack addArrangedSubview:host];
    UIView *prizeCard=[UIView new]; prizeCard.backgroundColor=[UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle==UIUserInterfaceStyleDark ? [UIColor colorWithRed:.24 green:.18 blue:.09 alpha:1] : [UIColor colorWithRed:1 green:.94 blue:.81 alpha:1];
    }]; prizeCard.layer.cornerRadius=14; [stack addArrangedSubview:prizeCard];
    UILabel *prizeTitle=[self label:@"本轮奖品" style:UIFontTextStyleCaption1]; prizeTitle.textAlignment=NSTextAlignmentCenter; prizeTitle.textColor=UIColor.secondaryLabelColor;
    UILabel *prize=[self label:[self.record[@"prize"] length] ? self.record[@"prize"] : @"本场福袋" style:UIFontTextStyleHeadline]; prize.textAlignment=NSTextAlignmentCenter;
    UIStackView *prizes=[[UIStackView alloc] initWithArrangedSubviews:@[prizeTitle,prize]]; prizes.axis=UILayoutConstraintAxisVertical; prizes.spacing=6; prizes.translatesAutoresizingMaskIntoConstraints=NO; [prizeCard addSubview:prizes];
    [NSLayoutConstraint activateConstraints:@[[prizes.leadingAnchor constraintEqualToAnchor:prizeCard.leadingAnchor constant:12],
        [prizes.trailingAnchor constraintEqualToAnchor:prizeCard.trailingAnchor constant:-12],
        [prizes.topAnchor constraintEqualToAnchor:prizeCard.topAnchor constant:12],[prizes.bottomAnchor constraintEqualToAnchor:prizeCard.bottomAnchor constant:-12]]];
    self.countdown=[self label:@"即将开奖" style:UIFontTextStyleSubheadline]; self.countdown.textColor=DyyinAccent(); [stack addArrangedSubview:self.countdown];
    UIButton *jump=[UIButton buttonWithType:UIButtonTypeSystem]; [jump setTitle:@"一键跳转直播间" forState:UIControlStateNormal];
    jump.backgroundColor=DyyinAccent(); [jump setTitleColor:DyyinAccentForeground() forState:UIControlStateNormal]; jump.layer.cornerRadius=13;
    jump.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; jump.titleLabel.adjustsFontForContentSizeCategory=YES;
    jump.contentEdgeInsets=UIEdgeInsetsMake(12,10,12,10); [jump.heightAnchor constraintGreaterThanOrEqualToConstant:46].active=YES;
    [jump addTarget:self action:@selector(jump) forControlEvents:UIControlEventTouchUpInside]; [stack addArrangedSubview:jump];
    UIButton *ignore=[UIButton buttonWithType:UIButtonTypeSystem]; [ignore setTitle:@"忽略" forState:UIControlStateNormal]; [ignore setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    ignore.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; ignore.titleLabel.adjustsFontForContentSizeCategory=YES;
    [ignore.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES; [ignore addTarget:self action:@selector(ignore) forControlEvents:UIControlEventTouchUpInside]; [stack addArrangedSubview:ignore];
    NSLayoutConstraint *width=[card.widthAnchor constraintEqualToConstant:330]; width.priority=999;
    NSLayoutConstraint *height=[scroll.heightAnchor constraintEqualToAnchor:stack.heightAnchor constant:36]; height.priority=999;
    [NSLayoutConstraint activateConstraints:@[width,height,[card.widthAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.widthAnchor constant:-32],
        [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        [card.heightAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.heightAnchor constant:-28],
        [scroll.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:card.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-20],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:18],[stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-18],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40]]];
}
- (UILabel *)label:(NSString *)text style:(UIFontTextStyle)style { UILabel *v=[UILabel new]; v.text=text; v.numberOfLines=0; v.font=[UIFont preferredFontForTextStyle:style]; v.adjustsFontForContentSizeCategory=YES; v.textColor=UIColor.labelColor; return v; }
- (void)updateRemaining:(double)remaining { self.countdown.text=[NSString stringWithFormat:@"还剩 %ld 秒开奖",(long)ceil(MAX(0,remaining))]; }
- (void)jump { if (self.choice) self.choice(YES); }
- (void)ignore { if (self.choice) self.choice(NO); }
@end
@interface DyyinDrawCenterV103 : NSObject
@property(nonatomic,strong) NSMutableDictionary *records;
@property(nonatomic,strong) NSMutableDictionary *monotonic;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) DyyinDrawCardV103 *card;
@property(nonatomic) BOOL keyboardVisible;
@property(nonatomic) BOOL dismissing;
+ (instancetype)shared;
- (void)tick;
- (void)remember:(NSDictionary *)record;
@end
@implementation DyyinDrawCenterV103
+ (instancetype)shared { static id v; static dispatch_once_t once; dispatch_once(&once,^{v=[self new];}); return v; }
- (instancetype)init {
    if ((self=[super init])) {
        _records=[NSMutableDictionary new]; _monotonic=[NSMutableDictionary new];
        double now=NSDate.date.timeIntervalSince1970,mono=DRClock();
        id saved=[DyyinPreferences() objectForKey:@"drawReminders.records"];
        if ([saved isKindOfClass:NSArray.class]) for (id row in saved) {
            if (_records.count>=128) break; NSDictionary *r=DyyinDrawReminderRecord(row,now); if (!r) continue;
            NSString *key=DyyinDrawReminderKey(r); _records[key]=r; _monotonic[key]=@(mono+[r[@"deadline"] doubleValue]-now);
        }
        NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationDidBecomeActiveNotification,UIApplicationDidEnterBackgroundNotification,DyyinPreferencesChangedNotification]) [nc addObserver:self selector:@selector(changed:) name:name object:nil];
        [nc addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillShowNotification object:nil];
        [nc addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillHideNotification object:nil];
    } return self;
}
- (void)armTimer {
    if (self.timer) return;
    __weak typeof(self) weak=self; self.timer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){[weak tick];}];
    self.timer.tolerance=.1; [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
}
- (void)save { [DyyinPreferences() setObject:self.records.allValues forKey:@"drawReminders.records"]; }
- (BOOL)enabled:(NSDictionary *)r { return DyyinBool([r[@"kind"] stringByAppendingString:@".drawReminder"]); }
- (double)remaining:(NSString *)key { return [self.monotonic[key] doubleValue]-DRClock(); }
- (void)keyboard:(NSNotification *)n { self.keyboardVisible=[n.name isEqual:UIKeyboardWillShowNotification]; }
- (void)changed:(NSNotification *)n { dispatch_async(dispatch_get_main_queue(),^{ [self tick]; }); }
- (void)remember:(NSDictionary *)record {
    NSDictionary *r=DyyinDrawReminderRecord(record,NSDate.date.timeIntervalSince1970); if (!r || ![self enabled:r]) return;
    NSString *key=DyyinDrawReminderKey(r); NSDictionary *old=self.records[key];
    if ([old[@"shown"] boolValue]) return;
    NSMutableDictionary *row=[r mutableCopy];
    if (old && fabs([old[@"deadline"] doubleValue]-[row[@"deadline"] doubleValue])<2) return;
    self.records[key]=row; self.monotonic[key]=@(DRClock()+[row[@"deadline"] doubleValue]-NSDate.date.timeIntervalSince1970);
    if (self.records.count>128) {
        NSString *earliest=[self.records.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){ return [self.records[a][@"deadline"] compare:self.records[b][@"deadline"]]; }].firstObject;
        [self.records removeObjectForKey:earliest]; [self.monotonic removeObjectForKey:earliest];
    }
    [self save]; [self tick];
}
- (BOOL)canPresent:(UIViewController *)top {
    if (!top || !top.viewIfLoaded.window || top.presentedViewController || top.isBeingPresented || top.isBeingDismissed || self.keyboardVisible || self.dismissing || [top isKindOfClass:UIAlertController.class]) return NO;
    for (UIViewController *c=top;c;c=c.parentViewController ?: c.presentingViewController) {
        NSString *name=NSStringFromClass(c.class).lowercaseString;
        for (NSString *term in @[@"pay",@"cashier",@"orderconfirm",@"captcha",@"verify",@"camera",@"record",@"auth"]) if ([name containsString:term]) return NO;
    }
    return YES;
}
- (void)close:(BOOL)jump {
    if (!self.card || self.dismissing) return; self.dismissing=YES;
    NSDictionary *r=self.card.record; BOOL current=[r[@"account"] isEqual:DyyinCurrentAccountID()] && [self enabled:r] && [self remaining:DyyinDrawReminderKey(r)]>0;
    [self.card dismissViewControllerAnimated:YES completion:^{
        self.card=nil; self.dismissing=NO;
        if (jump && current && [self enabled:r] && [r[@"account"] isEqual:DyyinCurrentAccountID()] && [self remaining:DyyinDrawReminderKey(r)]>0) {
            NSString *issue=DyyinNavigateToLiveRoom(r); if (issue) DyyinToast(issue);
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[self tick];});
    }];
}
- (void)tick {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{[self tick];}); return; }
    BOOL active=UIApplication.sharedApplication.applicationState==UIApplicationStateActive,dirty=NO;
    NSString *account=DyyinCurrentAccountID();
    if (!account.length) {
        BOOL pending=NO;
        for (NSString *key in self.records.allKeys) {
            NSDictionary *r=self.records[key];
            if ([self remaining:key]<=0 || ![self enabled:r]) { [self.records removeObjectForKey:key]; [self.monotonic removeObjectForKey:key]; dirty=YES; }
            else if (![r[@"shown"] boolValue]) pending=YES;
        }
        if (dirty) [self save]; if (self.card) [self close:NO];
        if (active && pending) [self armTimer]; else { [self.timer invalidate]; self.timer=nil; }
        return;
    }
    NSMutableArray *due=[NSMutableArray new]; BOOL pending=NO;
    for (NSString *key in self.records.allKeys) {
        NSDictionary *r=self.records[key]; double remaining=[self remaining:key];
        if (remaining<=0 || ![r[@"account"] isEqual:account] || ![self enabled:r]) { [self.records removeObjectForKey:key]; [self.monotonic removeObjectForKey:key]; dirty=YES; continue; }
        if (![r[@"shown"] boolValue]) {
            BOOL dueNow=DyyinDrawReminderDueWithLead(r,account,[r[@"deadline"] doubleValue]-remaining,[DyyinPreferences() objectForKey:[r[@"kind"] stringByAppendingString:@".drawReminderSeconds"]]);
            if (active && dueNow && DyyinLiveToolsIsRoomVisible(r[@"room"])) {
                NSMutableDictionary *seen=[r mutableCopy]; seen[@"shown"]=@YES; self.records[key]=seen; dirty=YES;
            } else { pending=YES; if (dueNow) [due addObject:key]; }
        }
    }
    if (dirty) [self save];
    if (self.card) {
        NSString *key=DyyinDrawReminderKey(self.card.record);
        if (!active || !self.records[key] || [self remaining:key]<=0 || DyyinLiveToolsIsRoomVisible(self.card.record[@"room"])) [self close:NO];
        else [self.card updateRemaining:[self remaining:key]];
    }
    if (!active || (!pending && !self.card)) { [self.timer invalidate]; self.timer=nil; return; }
    [self armTimer];
    if (self.card || !due.count || ![self canPresent:DyyinTopController()]) return;
    [due sortUsingComparator:^NSComparisonResult(NSString *a,NSString *b){return [self.monotonic[a] compare:self.monotonic[b]];}];
    NSString *key=due.firstObject; NSMutableDictionary *r=[self.records[key] mutableCopy];
    if (DyyinLiveToolsIsRoomVisible(r[@"room"])) return;
    DyyinDrawCardV103 *card=[DyyinDrawCardV103 new]; card.record=r; card.modalPresentationStyle=UIModalPresentationOverFullScreen; card.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    __weak typeof(self) weak=self; card.choice=^(BOOL jump){[weak close:jump];}; self.card=card;
    [DyyinTopController() presentViewController:card animated:YES completion:^{
        if (self.card!=card || self.dismissing || !card.view.window || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || DyyinLiveToolsIsRoomVisible(r[@"room"])) { if (self.card==card) [self close:NO]; return; }
        r[@"shown"]=@YES; if (self.records[key]) self.records[key]=r; [self save];
        [card updateRemaining:[self remaining:key]];
        if (DyyinBool([r[@"kind"] stringByAppendingString:@".haptics"])) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    }];
}
@end
NSDictionary *DyyinDrawReminderOwner(id owner) {
    NSString *(^text)(NSArray *)=^NSString *(NSArray *keys){ for(NSString *key in keys) { id v=DyyinRead(owner,key); if ([v isKindOfClass:NSString.class] && [v length]) return v; } return @""; };
    NSString *ownerID=@"";
    for (NSString *key in @[@"idStr",@"id_p",@"userID",@"uid"]) { id v=DyyinRead(owner,key); if ([v isKindOfClass:NSNumber.class]) v=[v stringValue]; if ([v isKindOfClass:NSString.class] && [v length]) { ownerID=v; break; } }
    return @{@"ownerID":ownerID,@"name":text(@[@"nickname",@"name"]),@"handle":text(@[@"uniqueID",@"uniqueId",@"unique_id",@"displayID",@"displayId",@"shortID"]),@"avatar":DyyinAvatarURL(DyyinRead(owner,@"avatarMedium") ?: DyyinRead(owner,@"avatarThumb")) ?: @""};
}
void DyyinRememberDraw(NSString *kind,NSString *account,NSString *room,NSString *activity,NSString *prize,NSDictionary *owner,NSTimeInterval remaining) {
    if (!isfinite(remaining) || remaining<=0 || remaining>86400 || !kind.length || !account.length || !room.length || !activity.length) return;
    NSMutableDictionary *r=[(owner ?: @{}) mutableCopy]; [r addEntriesFromDictionary:@{@"kind":kind,@"account":account,@"room":room,@"activity":activity,@"prize":prize ?: @"",@"deadline":@(NSDate.date.timeIntervalSince1970+remaining),@"confirmed":@YES}];
    dispatch_async(dispatch_get_main_queue(),^{[[DyyinDrawCenterV103 shared] remember:r];});
}
void DyyinInstallDrawReminders(void) { dispatch_async(dispatch_get_main_queue(),^{[[DyyinDrawCenterV103 shared] tick];}); }
