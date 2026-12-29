// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinSeatAudience.h"
#import "DyyinSeatAudienceLayout.h"
#import "DyyinSeatAudienceModel.h"
#import "DyyinSeatAudiencePK.h"
#import "DyyinLivePKBar.h"
#import "DyyinLiveInfo.h"
#import "DyyinLiveFloatingButton.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinLiveTools.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <string.h>

@interface DyyinSeatAudienceBinding : NSObject
@property(nonatomic, weak) UIView *seat;
@property(nonatomic, weak) UIView *gift;
@property(nonatomic, copy) NSArray<UIView *> *avoid;
@property(nonatomic) CGRect bounds;
@property(nonatomic, copy) NSString *uid;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic, strong) id room;
@end
@implementation DyyinSeatAudienceBinding
@end

@interface DyyinSeatAudienceState : NSObject
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, weak) id provider;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic, copy) NSString *accountID;
@property(nonatomic, strong) NSMutableDictionary<NSString *, DyyinSeatAudienceReading *> *readings;
@property(nonatomic, strong) NSMutableDictionary<NSString *, UIView *> *badges;
@property(nonatomic) NSTimeInterval layoutAt, nextTrackSearch;
@property(nonatomic, weak) UIView *pkTrack;
@property(nonatomic, strong) NSHashTable<UIView *> *tickets;
@property(nonatomic) BOOL refreshing;
@property(nonatomic) BOOL updatePending;
- (void)refresh;
- (void)clear;
@end

static NSHashTable<DyyinSeatAudienceState *> *SeatStates;
static NSHashTable *SeatDynamicComponents;
static char SeatStateKey;
static BOOL SeatInstalled;
static BOOL SeatActive;
static __weak UIViewController *SeatLastOwner;
static NSString *SeatLastRoom;

static NSString *SeatClass(id object) { return object ? NSStringFromClass([object class]) : @"nil"; }

static BOOL SeatContains(UIView *ancestor, UIView *view) {
    return ancestor && view && (view == ancestor || [view isDescendantOfView:ancestor]);
}

static BOOL SeatOnscreen(UIView *view, UIView *within) {
    if (!view.window || !SeatContains(within, view) || CGRectIsEmpty(view.bounds)) return NO;
    for (UIView *node = view; node; node = node.superview) {
        if (node.hidden || node.alpha < .05) return NO;
        if (node == within) return YES;
    }
    return NO;
}

static CGRect SeatVisibleBounds(UIView *seat, CGRect region, UIView *root) {
    CGRect available = CGRectIntersection(seat.bounds, region);
    for (UIView *node = seat.superview; node; node = node.superview) {
        if (node.clipsToBounds || node == root || node == root.window)
            available = CGRectIntersection(available, [node convertRect:node.bounds toView:seat]);
        if (node == root.window) break;
    }
    return available;
}

static UIView *SeatView(id object, NSString *key) {
    id value = DyyinLiveRoomValue(object, key);
    return [value isKindOfClass:UIView.class] ? value : nil;
}

static id SeatResolveProvider(UIViewController *owner, NSString *roomID) {

    Class manager = NSClassFromString(@"IESLiveDIManager");
    Protocol *protocol = NSProtocolFromString(@"IESLiveInteractDynamicContainerProvider");
    SEL selector = NSSelectorFromString(@"objectforProtocol:withContextAtttacher:");
    Method method = class_getClassMethod(manager, selector);
    if (protocol && method) {
        NSMethodSignature *abi = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (abi.numberOfArguments == 4 && abi.methodReturnType[0] == '@' &&
            [abi getArgumentTypeAtIndex:2][0] == '@' && [abi getArgumentTypeAtIndex:3][0] == '@') {
            @try {
                id provider = ((id (*)(id, SEL, id, id))objc_msgSend)(manager, selector, protocol, owner);
                if (DyyinSeatResolveRoomModel(DyyinLiveRoomValue(provider, @"room"), roomID)) {

                    return provider;
                }
            } @catch (__unused NSException *exception) {  }
        }
    }
    for (id component in SeatDynamicComponents.allObjects) {
        id provider = DyyinLiveRoomValue(component, @"dynamicContainerProvider");
        if (DyyinSeatResolveRoomModel(DyyinLiveRoomValue(provider, @"room"), roomID)) {

            return provider;
        }

    }

    return nil;
}

static id SeatDynamicProvider(DyyinSeatAudienceState *state) {
    id provider = state.provider;
    if (!DyyinSeatResolveRoomModel(DyyinLiveRoomValue(provider, @"room"), state.roomID)) {
        provider = SeatResolveProvider(state.owner, state.roomID);
        state.provider = provider;
    }
    return provider;
}

static id SeatViewingRoom(DyyinSeatAudienceState *state) {
    id room = DyyinSeatResolveRoomModel(state.owner,state.roomID);
    if (room) return room;
    return DyyinSeatResolveRoomModel(DyyinLiveRoomValue(SeatDynamicProvider(state),@"room"),state.roomID);
}

static BOOL SeatCollectDynamic(DyyinSeatAudienceState *state, void (^emit)(UIView *, UIView *, UIView *, id, CGRect, NSArray<UIView *> *)) {
    id provider = SeatDynamicProvider(state);
    id inRoom=DyyinLiveRoomValue(provider, @"isInRoom");
    id layout = DyyinLiveRoomValue(provider, @"getLayout");
    id seats = DyyinLiveRoomValue(provider, @"allSeatProviderViews");

    if (inRoom && ![inRoom boolValue]) return NO;
    BOOL officialMode = [DyyinLiveRoomValue(layout, @"isCrossRoomLayout") boolValue] ||
        [DyyinLiveRoomValue(layout, @"isCrossRoomDynamicLayout") boolValue] ||
        [DyyinLiveRoomValue(layout, @"isRoomBattleOrTeamFlightLayout") boolValue];
    if ([seats isKindOfClass:NSDictionary.class]) seats=[seats allValues];
    if (![seats isKindOfClass:NSArray.class] && ![seats isKindOfClass:NSSet.class]) return NO;
    for (id entry in seats) {
        UIView *seat = DyyinSeatProviderContainer(entry);
        if (![seat isKindOfClass:UIView.class]) seat = nil;
        if (!seat && [entry isKindOfClass:UIView.class]) seat=entry;
        UIView *gift = SeatView(entry, @"fanticketView");
        if (!SeatOnscreen(gift, state.owner.viewIfLoaded)) gift = SeatView(entry, @"interactGiftContainer");
        UIView *name = SeatView(entry, @"nickNameView");
        id participant = DyyinLiveRoomValue(entry, @"user") ?: DyyinLiveRoomValue(entry, @"linkmicUser");
        if (seat && participant) emit(seat, gift, name, participant, seat.bounds, nil);
    }
    return officialMode;
}

static BOOL SeatIsGiftChip(UIView *v) {
    CGFloat w=v.bounds.size.width,h=v.bounds.size.height;
    if (h<10 || h>32 || w<20 || w>136 || w<h*1.15) return NO;
    NSString *name=SeatClass(v).lowercaseString;
    if ([name containsString:@"fanticket"] || [name containsString:@"giftbutton"] ||
        [name containsString:@"scoreview"] || [name containsString:@"scorebutton"]) return YES;
    if (![name containsString:@"lynx"]) return NO;
    NSString *title=DyyinLiveRoomValue(v,@"accessibilityLabel");
    if ([title isKindOfClass:NSString.class] && ([title containsString:@"礼物"] || [title containsString:@"票数"])) return YES;

    if ([name containsString:@"uilynxview"] && h<=24 && w>=26 && (w<=82 || v.subviews.count)) return YES;
    if (![name containsString:@"textview"]) return NO;
    id text=DyyinLiveRoomValue(DyyinLiveRoomValue(v,@"textRenderer"),@"attrStr") ?: DyyinLiveRoomValue(v,@"text");
    if ([text isKindOfClass:NSAttributedString.class]) text=[text string];
    return [text isKindOfClass:NSString.class] && [text length] &&
        ([text containsString:@"礼物"] || [text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location!=NSNotFound);
}

static NSArray<UIView *> *SeatControls(DyyinSeatAudienceState *state, NSArray<DyyinSeatAudienceBinding *> *bindings, NSTimeInterval now) {
    UIView *root=state.owner.viewIfLoaded;
    if (now>=state.nextTrackSearch) {
        state.nextTrackSearch=now+.75;
        if (!SeatOnscreen(state.pkTrack,root)) state.pkTrack=DyyinSeatPKTrack(state.owner,state.roomID);
        state.tickets=[NSHashTable weakObjectsHashTable];
        Class ticket=NSClassFromString(@"IESLiveInteractionFanTicketView");
        {
            NSMutableArray<UIView *> *stack=[NSMutableArray arrayWithObject:root];
            NSUInteger budget=2000;
            while (stack.count && budget--) {
                UIView *v=stack.lastObject; [stack removeLastObject];
                if (v.hidden || v.alpha<.05) continue;
                if (!state.pkTrack && DyyinSeatIsSplitTrack(v,root)) state.pkTrack=v;
                if ([v isKindOfClass:ticket] || SeatIsGiftChip(v)) [state.tickets addObject:v];
                else [stack addObjectsFromArray:v.subviews];
            }
        }
    }
    NSMutableOrderedSet *controls=[NSMutableOrderedSet new];
    if (state.pkTrack) [controls addObject:state.pkTrack];
    for (UIView *ticket in state.tickets) {
        UIView *chip=[ticket isKindOfClass:NSClassFromString(@"IESLiveInteractionFanTicketView")] ? SeatView(ticket,@"fanticketBGView") : nil;
        [controls addObject:SeatOnscreen(chip,root) ? chip : ticket];
    }

    for (DyyinSeatAudienceBinding *binding in bindings) {
        if (binding.gift) [controls addObject:binding.gift];
        if (binding.avoid) [controls addObjectsFromArray:binding.avoid];
    }
    return controls.array;
}

static NSString *SeatDraw(DyyinSeatAudienceState *state, DyyinSeatAudienceBinding *binding, NSString *value,
                     NSMutableSet<NSString *> *rendered) {
    UIView *seat = binding.seat, *root = state.owner.viewIfLoaded;
    if (!value) return @"no_value";
    if (!SeatOnscreen(seat, root)) return @"seat_offscreen";
    CGRect room = [seat convertRect:SeatVisibleBounds(seat, binding.bounds, root) toView:root];
    if (CGRectIsEmpty(room) || room.size.width < 18 || room.size.height < 12) return @"visible_area_too_small";
    CGRect available = CGRectInset(room, 2, 2);
    CGRect occupied[20]; NSUInteger count=0;
    for (UIView *control in binding.avoid) {
        if (!SeatOnscreen(control,root)) continue;
        CGRect visible=SeatVisibleBounds(control,control.bounds,root);
        if (CGRectIsEmpty(visible)) continue;
        CGRect box=[control convertRect:visible toView:root];

        if (box.size.height>MAX(48,room.size.height*.45) && box.size.width>room.size.width*.65) continue;
        box=CGRectInset(box,-3,-3);
        if (CGRectIntersectsRect(box,available)) occupied[count++]=box;
        if (count==20) break;
    }
    NSString *position = DyyinString(@"seatAudience.position");
    DyyinSeatBadgePosition preferred = DyyinSeatBadgeTopRight;
    if ([position isEqual:@"topLeft"]) preferred = DyyinSeatBadgeTopLeft;
    else if ([position isEqual:@"bottomLeft"] || [position isEqual:@"below"]) preferred = DyyinSeatBadgeBottomLeft;
    else if ([position isEqual:@"bottomRight"]) preferred = DyyinSeatBadgeBottomRight;
    CGFloat scale = DyyinNumber(@"seatAudience.scale");
    UIFont *font = [UIFont monospacedDigitSystemFontOfSize:DyyinNumber(@"seatAudience.fontSize") weight:UIFontWeightSemibold];
    CGFloat height = ceil(font.lineHeight + 4 * scale);
    value = DyyinSeatFormatCount(value, [DyyinString(@"liveInfo.countFormat") isEqual:@"compact"]);
    NSString *full = [@"在线 " stringByAppendingString:value];
    NSString *line = DyyinBool(@"seatAudience.digitsOnly") ? value : full;
    CGFloat width = ceil([line sizeWithAttributes:@{NSFontAttributeName:font}].width + 8 * scale);
    CGRect frame = DyyinSeatClearFrame(available, CGSizeMake(width, height), preferred, occupied, count);
    if (CGRectIsNull(frame)) {
        line = value;
        width = ceil([line sizeWithAttributes:@{NSFontAttributeName:font}].width + 8 * scale);
        frame = DyyinSeatClearFrame(available, CGSizeMake(width, height), preferred, occupied, count);
    }
    if (CGRectIsNull(frame)) return @"badge_does_not_fit";
    // 1.0.44 连线在线人数胶囊统一液态玻璃：容器+内层 label，
    // 玻璃层由 DyyinApplyLiveEntryGlass 插入容器底层，文字在上层不被模糊盖住。
    UIView *badge = state.badges[binding.uid];
    UILabel *label = (UILabel *)[badge viewWithTag:7341];
    if (!badge || !label) {
        [badge removeFromSuperview];
        badge = [UIView new];
        badge.userInteractionEnabled = NO;
        badge.isAccessibilityElement = YES;
        label = [UILabel new];
        label.tag = 7341;
        label.userInteractionEnabled = NO;
        label.isAccessibilityElement = NO;
        label.textAlignment = NSTextAlignmentCenter;
        label.backgroundColor = UIColor.clearColor;
        [badge addSubview:label];
        state.badges[binding.uid]=badge;
    }

    if (CGRectIsEmpty(frame) || !CGRectContainsRect(root.bounds,frame) || seat==root) return @"outside_room";
    frame=[root convertRect:frame toView:seat];
    if (badge.superview != seat) [seat addSubview:badge];
    badge.hidden = NO;
    badge.alpha = 1;
    if (!CGRectEqualToRect(badge.frame, frame)) badge.frame = frame;
    label.frame = badge.bounds;
    // 跟随外观设置「胶囊风格」liveEntries.glassStyle +「胶囊字体颜色」，
    // 与广场卡/悬浮入口/Toast 等全部胶囊同一套；原版档恢复连线自有底色。
    BOOL glass = DyyinApplyLiveEntryGlass(badge, height / 2);
    [badge bringSubviewToFront:label];
    label.frame = badge.bounds;
    if (glass) {
        BOOL light = [DyyinLiveEntryGlassStyle() isEqualToString:@"light"];
        label.textColor = DyyinCapsuleTextColor() ?: (light ? UIColor.labelColor : UIColor.whiteColor);
    } else {
        UIColor *back = DyyinColorFromHex(DyyinString(@"seatAudience.backgroundColor"), [UIColor colorWithWhite:.10 alpha:1]);
        badge.backgroundColor = [back colorWithAlphaComponent:DyyinNumber(@"seatAudience.opacity")];
        badge.clipsToBounds = YES;
        badge.layer.cornerRadius = height / 2;
        badge.layer.shadowOpacity = 0;
        label.textColor = DyyinCapsuleTextColor() ?: DyyinColorFromHex(DyyinString(@"seatAudience.textColor"), UIColor.whiteColor);
    }
    label.font = font;
    if (![label.text isEqual:line]) label.text = line;
    badge.accessibilityLabel = full;
    [rendered addObject:binding.uid];
    return nil;
}

@implementation DyyinSeatAudienceState

- (void)dealloc {
    for (UIView *badge in self.badges.allValues) [badge removeFromSuperview];
}

- (void)clear {
    for (UIView *badge in self.badges.allValues) [badge removeFromSuperview];
    [self.badges removeAllObjects];
    [self.readings removeAllObjects];
    self.provider = nil; self.pkTrack=nil; self.tickets=nil; self.nextTrackSearch=0;
}

- (BOOL)isCurrent {
    return SeatActive && DyyinBool(@"seatAudience.enabled") &&
        [self.accountID isEqual:(DyyinCurrentAccountID() ?: @"")] && DyyinLiveToolsOwnerIsCurrent(self.owner, self.roomID);
}

- (void)request:(DyyinSeatAudienceReading *)reading at:(NSTimeInterval)now {
    Class cls = NSClassFromString(@"HTSLiveRoomAPI");
    if (!DyyinLiveRoomAPIAvailable(cls)) {

        return;
    }
    NSNumber *roomNumber = @([reading.roomID longLongValue]);
    id<DyyinNativeRoomAPI> api = [(id<DyyinNativeRoomAPI>)[cls alloc] initWithRoomID:roomNumber];
    if (!api) {

        return;
    }

    [reading begin:api at:now];
    __weak typeof(self) weakSelf = self;
    __weak DyyinSeatAudienceReading *weakReading = reading;
    __weak id weakAPI = api;
    @try {
        [api fetchRoomInfoWithRoomID:roomNumber completion:^(id room, __unused id serverTime, id error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                DyyinSeatAudienceState *state = weakSelf;
                DyyinSeatAudienceReading *pending = weakReading;
                id request = weakAPI;
                if (!pending || ![state isCurrent] || state.readings[pending.roomID] != pending) {

                    return;
                }
                if ([pending finish:request room:room error:error at:CACurrentMediaTime()]) [state refresh];
            });
        }];
    } @catch (NSException *exception) {

        [reading finish:api room:nil error:exception at:now];
    }
}

- (void)refresh {
    if (self.refreshing) return;
    self.refreshing = YES;
    @try { [self updateSeats]; }
    @finally { self.refreshing = NO; }
}

- (void)updateSeats {
    if (![self isCurrent]) {

        [self clear]; return;
    }
    UIViewController *owner = self.owner;
    UIView *root = owner.viewIfLoaded;
    id viewingRoom = SeatViewingRoom(self);
    if (!DyyinSeatRoomIsLive(viewingRoom, YES)) {

        [self clear]; return;
    }
    NSTimeInterval now = CACurrentMediaTime();
    NSMutableArray<DyyinSeatAudienceBinding *> *bindings = [NSMutableArray new];
    void (^emit)(UIView *, UIView *, UIView *, id, CGRect, NSArray<UIView *> *) =
        ^(UIView *seat, UIView *gift, UIView *name, id participant, CGRect bounds, NSArray<UIView *> *avoid) {

        if (bindings.count >= 32 || !SeatOnscreen(seat, root) || CGRectIsEmpty(SeatVisibleBounds(seat, bounds, root))) return;
        NSString *target = DyyinSeatCandidateRoom(participant, viewingRoom, self.roomID);
        if (!target) return;
        DyyinSeatAudienceBinding *binding = [DyyinSeatAudienceBinding new];
        binding.seat = seat;
        binding.gift = gift;
        binding.avoid = name ? [(avoid ?: @[]) arrayByAddingObject:name] : avoid;
        binding.bounds = bounds;
        binding.uid = DyyinSeatParticipantID(participant);
        binding.roomID = target;
        binding.room = [target isEqual:self.roomID] ? viewingRoom : DyyinLiveRoomValue(participant, @"room");
        [bindings addObject:binding];
    };
    BOOL explicitMode = SeatCollectDynamic(self, emit);
    NSUInteger dynamicCount=bindings.count;
    __block BOOL nativePKMode = NO;
    DyyinSeatPKEnumerate(owner, self.roomID, ^(UIView *seat, UIView *gift, UIView *name, id participant,
                                               CGRect bounds, NSArray<UIView *> *avoid) {
        NSUInteger previousCount = bindings.count;
        emit(seat, gift, name, participant, bounds, avoid);
        if (bindings.count > previousCount) nativePKMode = YES;
    });
    explicitMode |= nativePKMode;

    for (NSUInteger i=dynamicCount;i<bindings.count;i++) {
        DyyinSeatAudienceBinding *video=bindings[i];
        if (CGRectEqualToRect(video.seat.bounds,video.bounds)) continue;
        for (NSUInteger j=0;j<dynamicCount;j++) {
            DyyinSeatAudienceBinding *other=bindings[j];
            if (![video.uid isEqual:other.uid] || ![video.roomID isEqual:other.roomID]) continue;
            [bindings exchangeObjectAtIndex:i withObjectAtIndex:j]; break;
        }
    }

    NSMutableDictionary<NSString *, NSString *> *owners = [NSMutableDictionary new];
    NSMutableSet<NSString *> *conflicts = [NSMutableSet new];
    for (DyyinSeatAudienceBinding *binding in bindings) {
        NSString *uid = owners[binding.roomID];
        if (uid && ![uid isEqual:binding.uid]) [conflicts addObject:binding.roomID];
        owners[binding.roomID] = binding.uid;
    }
    [owners removeObjectsForKeys:conflicts.allObjects];

    BOOL hasRemote = NO;
    for (NSString *key in owners) if (![key isEqual:self.roomID]) { hasRemote = YES; break; }

    if ((!explicitMode && !hasRemote) || !owners.count) { [self clear]; return; }

    for (NSString *key in self.readings.allKeys)
        if (![self.readings[key].uid isEqual:owners[key]]) [self.readings removeObjectForKey:key];

    NSMutableArray<DyyinSeatAudienceReading *> *pending = [NSMutableArray new];
    NSMutableSet<NSString *> *seen = [NSMutableSet new];
    NSUInteger running = 0;
    BOOL confirmedMode = explicitMode;
    for (DyyinSeatAudienceBinding *binding in bindings) {
        NSString *key = binding.roomID;
        if (!owners[key]) continue;
        DyyinSeatAudienceReading *reading = self.readings[key];
        if (!reading) self.readings[key] = reading = [[DyyinSeatAudienceReading alloc] initWithUser:binding.uid room:key];
        reading.refreshInterval=DyyinNumber(@"seatAudience.refresh");
        [reading observeRoom:binding.room visibleOwner:[key isEqual:self.roomID] at:now];
        if (![key isEqual:self.roomID] && reading.verifiedLive) confirmedMode = YES;
        if ([seen containsObject:key]) continue;
        [seen addObject:key];
        if ([reading readyAt:now]) [pending addObject:reading];
        if (reading.request) ++running;
    }
    for (DyyinSeatAudienceReading *reading in pending) {
        if (running >= 2) break;
        if (!confirmedMode && [reading.roomID isEqual:self.roomID]) continue;
        [self request:reading at:now];
        if (reading.request) ++running;
    }
    NSMutableSet<NSString *> *rendered = [NSMutableSet new];
    NSArray *controls=SeatControls(self,bindings,now);
    NSMutableSet<NSString *> *shown = [NSMutableSet new];
    for (DyyinSeatAudienceBinding *binding in bindings) {
        if (!confirmedMode || [shown containsObject:binding.uid]) {

            continue;
        }
        NSString *value = [self.readings[binding.roomID] textAt:now];
        binding.avoid=controls;
        SeatDraw(self, binding, value, rendered);

        if ([rendered containsObject:binding.uid]) [shown addObject:binding.uid];
    }
    for (NSString *uid in self.badges.allKeys) {
        if (![rendered containsObject:uid]) {
            [self.badges[uid] removeFromSuperview];
            [self.badges removeObjectForKey:uid];
        }
    }

}
@end

void DyyinSeatAudienceRefresh(UIViewController *owner, NSString *roomID) {
    if (owner && roomID.length) { SeatLastOwner = owner; SeatLastRoom = [roomID copy]; }
    if (!SeatInstalled || !owner) { return; }
    DyyinSeatAudienceState *state = objc_getAssociatedObject(owner, &SeatStateKey);
    if (!SeatActive || !DyyinBool(@"seatAudience.enabled") || !roomID.length ||
        !DyyinLiveToolsOwnerIsCurrent(owner, roomID)) {
        if (state) DyyinSeatAudienceStop(owner);
        return;
    }
    NSString *account = DyyinCurrentAccountID() ?: @"";
    if (![state.roomID isEqual:roomID] || ![state.accountID isEqual:account]) {
        DyyinSeatAudienceStop(owner);
        state = [DyyinSeatAudienceState new];
        state.owner = owner;
        state.roomID = roomID;
        state.accountID = account;
        state.badges = [NSMutableDictionary new];
        state.readings = [NSMutableDictionary new];
        objc_setAssociatedObject(owner, &SeatStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [SeatStates addObject:state];
    }
    if (CACurrentMediaTime() < state.layoutAt) return;
    state.layoutAt = CACurrentMediaTime() + .25;
    [state refresh];
}

void DyyinSeatAudienceStop(UIViewController *owner) {
    if (!owner || !SeatInstalled) return;
    DyyinSeatAudienceState *state = objc_getAssociatedObject(owner, &SeatStateKey);
    if (!state) return;
    [state clear];
    [SeatStates removeObject:state];
    objc_setAssociatedObject(owner, &SeatStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void DyyinSeatAudienceInvalidateLayout(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinSeatAudienceInvalidateLayout(); }); return; }
    if (!SeatActive || !DyyinBool(@"seatAudience.enabled")) return;
    for (DyyinSeatAudienceState *state in SeatStates.allObjects) {
        if (state.updatePending) continue;
        state.updatePending = YES;
        __weak DyyinSeatAudienceState *weakState = state;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DyyinSeatAudienceState *current = weakState;
            current.updatePending = NO;
            [current refresh];
        });
    }
}

static void SeatPreferencesChanged(NSString *key) {
    // 胶囊风格/字体颜色变化也要即时刷新连线胶囊，不等下一轮布局
    if (key.length && ![key hasPrefix:@"seatAudience."] &&
        ![key isEqualToString:@"liveEntries.glassStyle"] &&
        ![key isEqualToString:@"liveEntries.capsuleTextColor"]) return;
    if (!DyyinBool(@"seatAudience.enabled")) {
        for (DyyinSeatAudienceState *state in SeatStates.allObjects) DyyinSeatAudienceStop(state.owner);
    } else if (!SeatStates.allObjects.count && SeatLastOwner && DyyinLiveToolsOwnerIsCurrent(SeatLastOwner,SeatLastRoom)) {
        DyyinSeatAudienceRefresh(SeatLastOwner,SeatLastRoom);
    } else {
        DyyinSeatAudienceInvalidateLayout();
    }
}
static void SeatComponentChange(id object, BOOL remove) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SeatComponentChange(object, remove); });
        return;
    }
    if (remove) [SeatDynamicComponents removeObject:object];
    else [SeatDynamicComponents addObject:object];
    for (DyyinSeatAudienceState *state in SeatStates.allObjects) state.provider = nil;
    DyyinSeatAudienceInvalidateLayout();
}

static void SeatHookComponent(NSString *name, NSUInteger count, BOOL remove) {
    Class cls = NSClassFromString(@"IESLiveInteractDynamicContainerComponent");
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return;
    NSMethodSignature *abi = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (abi.numberOfArguments != count + 2 || abi.methodReturnType[0] != 'v') return;
    for (NSUInteger i = 0; i < count; ++i) if (strcmp([abi getArgumentTypeAtIndex:i+2], "@")) return;
    __block IMP original = NULL;
    IMP hook;
    if (count == 2) hook = imp_implementationWithBlock(^(id object, id from, id to) {
        ((void (*)(id, SEL, id, id))original)(object, selector, from, to);
        SeatComponentChange(object, remove);
    });
    else if (count == 1) hook = imp_implementationWithBlock(^(id object, id list) {
        ((void (*)(id, SEL, id))original)(object, selector, list);
        SeatComponentChange(object, remove);
    });
    else hook = imp_implementationWithBlock(^(id object) {
        ((void (*)(id, SEL))original)(object, selector);
        SeatComponentChange(object, remove);
    });
    BOOL installed = DyyinHook(cls, selector, hook, &original);
    if (!installed) imp_removeBlock(hook);
    DyyinRecordHook([@"连线主播人数 / " stringByAppendingString:name], installed);
}

void DyyinInstallSeatAudience(void) {
    if (SeatInstalled) return;
    NSBundle *bundle = NSBundle.mainBundle;
    if (!DyyinSeatSupportsVersion([bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"],
                                  [bundle objectForInfoDictionaryKey:@"CFBundleVersion"])) return;
    SeatInstalled = YES;
    SeatActive = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    SeatStates = [NSHashTable weakObjectsHashTable];
    SeatDynamicComponents = [NSHashTable weakObjectsHashTable];
    SeatHookComponent(@"componentMount", 0, NO);
    SeatHookComponent(@"componentUnmount", 0, YES);
    SeatHookComponent(@"componentDidUpdatedGuestList:", 1, NO);
    SeatHookComponent(@"componentDidChangedFromLayout:toLayout:", 2, NO);
    DyyinSeatPKInstall();

    NSNotificationCenter *notifications = NSNotificationCenter.defaultCenter;
    [notifications addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue
        usingBlock:^(__unused NSNotification *notification) {
        SeatActive = NO;
        for (DyyinSeatAudienceState *state in SeatStates.allObjects) DyyinSeatAudienceStop(state.owner);
    }];
    [notifications addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
        usingBlock:^(__unused NSNotification *notification) { SeatActive = YES; }];
    [notifications addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *notification) {
        SeatPreferencesChanged(notification.userInfo[@"key"]);
    }];
}
