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
@property(nonatomic, copy) NSString *readingUID;
@property(nonatomic) BOOL sameRoom;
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
// 1.0.51 保活：席位/枚举/读数单轮短暂丢失时保留旧胶囊，不摘不重绘。
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *badgeSeenAt;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *badgeRenderKeys;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *badgeStyleKeys;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *lastValueByRoom;
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *lastValueAtByRoom;
@property(nonatomic, strong) NSArray<DyyinSeatAudienceBinding *> *cachedSmallBindings;
@property(nonatomic) NSTimeInterval multiSeatUntil, explicitUntil, lastRenderedAt, smallCellsAt;
@property(nonatomic) NSTimeInterval layoutAt, nextTrackSearch;
@property(nonatomic, weak) UIView *pkTrack;
@property(nonatomic, strong) NSHashTable<UIView *> *tickets;
@property(nonatomic) BOOL refreshing;
@property(nonatomic) BOOL updatePending;
@property(nonatomic) BOOL tickScheduled;
- (void)refresh;
- (void)clear;
- (BOOL)retainBadgesThroughTransientAt:(NSTimeInterval)now;
@end

// 1.0.51 单轮丢失保活时长：枚举/席位/读数抖动多在数秒内恢复，
// 超过此时长仍没回来才真摘，避免嘉宾真离开后胶囊久留。
static const NSTimeInterval SeatBadgeGraceSeconds = 6;

static DyyinSeatAudienceBinding *SeatCloneBinding(DyyinSeatAudienceBinding *binding) {
    DyyinSeatAudienceBinding *copy = [DyyinSeatAudienceBinding new];
    copy.seat = binding.seat;
    copy.gift = binding.gift;
    copy.avoid = binding.avoid;
    copy.bounds = binding.bounds;
    copy.uid = binding.uid;
    copy.roomID = binding.roomID;
    copy.readingUID = binding.readingUID;
    copy.sameRoom = binding.sameRoom;
    copy.room = binding.room;
    return copy;
}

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

// 1.0.52 合并参与者字段（与 PK 侧同口径）：只回 user 本体会丢房间字段，
// 跨房主播被判同房、全格共用本房人数。
static id SeatMergedParticipant(id participant, NSArray *holders) {
    NSString *uid = DyyinSeatParticipantID(participant);
    if (!uid) return participant;
    NSMutableDictionary *merged = [NSMutableDictionary dictionaryWithObject:uid forKey:@"userID"];
    NSArray<NSString *> *keys = @[@"roomID", @"currentRoomID", @"liveRoomID", @"fromRoomID",
        @"anchorRoomID", @"hostRoomID", @"ownRoomID", @"sourceRoomID", @"isAnchor", @"isHost",
        @"isGuest", @"linkStatus", @"linkType", @"anchorType", @"roleType", @"guestType",
        @"preLink", @"inWaitingList", @"room", @"user", @"guest", @"anchor"];
    for (id holder in holders) {
        if (!holder || holder == NSNull.null) continue;
        for (NSString *key in keys) {
            if (merged[key]) continue;
            id value = DyyinLiveRoomValue(holder, key);
            if (value) merged[key] = value;
        }
    }
    if (!merged[@"user"]) {
        id user = DyyinLiveRoomValue(participant, @"user") ?: DyyinLiveRoomValue(participant, @"guest") ?:
            DyyinLiveRoomValue(participant, @"anchor");
        if (user) merged[@"user"] = user;
        else if (![participant isKindOfClass:NSDictionary.class]) merged[@"user"] = participant;
    }
    return merged;
}

// 1.0.52 小格几何兜底也要认人认房：扫格子子树里挂的参与者/viewModel，
// 带回 uid+自己房间；认不到才用合成 uid 共用同房人数。
static id SeatParticipantFromViewTree(UIView *cell) {
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:cell];
    NSUInteger budget = 800;
    while (stack.count && budget--) {
        UIView *view = stack.lastObject;
        [stack removeLastObject];
        if (view.hidden || view.alpha < .05) continue;
        for (NSString *key in @[@"user", @"guest", @"participant", @"linkmicUser", @"anchor",
                                 @"guestUser", @"viewModel", @"bigPartyViewModel",
                                 @"guestInfoViewModel", @"model", @"data", @"infoModel",
                                 @"guestModel", @"seatModel", @"linkmicModel", @"guestInfo"]) {
            id value = DyyinLiveRoomValue(view, key);
            if (!value || value == view) continue;
            if (DyyinSeatParticipantID(value))
                return SeatMergedParticipant(value, @[value, view, cell]);
            if (DyyinSeatParticipantID(@{@"user": value}))
                return SeatMergedParticipant(@{@"user": value}, @[view, cell, @{@"user": value}]);
            for (NSString *inner in @[@"user", @"guest", @"participant", @"linkmicUser",
                                       @"userModel", @"guestUser", @"anchorUser", @"anchor"]) {
                id innerValue = DyyinLiveRoomValue(value, inner);
                if (!innerValue) continue;
                if (DyyinSeatParticipantID(innerValue))
                    return SeatMergedParticipant(innerValue, @[innerValue, value, view, cell]);
                if (DyyinSeatParticipantID(@{@"user": innerValue}))
                    return SeatMergedParticipant(@{@"user": innerValue},
                                                 @[value, view, cell, @{@"user": innerValue}]);
            }
        }
        [stack addObjectsFromArray:view.subviews];
    }
    return nil;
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
        if (!seat) seat = SeatView(entry, @"containerView") ?: SeatView(entry, @"seatView") ?:
            SeatView(entry, @"infoView") ?: SeatView(entry, @"contentView");
        UIView *gift = SeatView(entry, @"fanticketView");
        if (!SeatOnscreen(gift, state.owner.viewIfLoaded)) gift = SeatView(entry, @"interactGiftContainer");
        if (!SeatOnscreen(gift, state.owner.viewIfLoaded)) gift = SeatView(entry, @"scoreView");
        UIView *name = SeatView(entry, @"nickNameView") ?: SeatView(entry, @"nameLabel");
        id participant = DyyinLiveRoomValue(entry, @"user") ?: DyyinLiveRoomValue(entry, @"linkmicUser") ?:
            DyyinLiveRoomValue(entry, @"guest") ?: DyyinLiveRoomValue(entry, @"participant") ?:
            DyyinLiveRoomValue(entry, @"anchor");
        if (participant && !DyyinSeatParticipantID(participant) &&
            DyyinSeatParticipantID(@{@"user":participant})) participant=@{@"user":participant};
        if (participant) participant = SeatMergedParticipant(participant, @[participant, entry]);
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


// 1.0.50 通用小格兜底：真机 2 大格 + 8 小格时只有大格有胶囊，
// 小格参与者/信息视图枚举不到（类名/挂法与猜测不符）。不再猜类名，
// 按画面几何认小格：宽 56~150、高 64~180、格内有礼物票小胶囊、
// 位于聊天区上方，且不与已有席位重叠。人数是同房共用一份，
// 小格只需一个稳定合成 uid 当胶囊钥匙，不需要真 uid。
static void SeatCollectSmallCells(DyyinSeatAudienceState *state,
                                  NSArray<DyyinSeatAudienceBinding *> *existing,
                                  void (^emit)(UIView *, UIView *, UIView *, id, CGRect, NSArray<UIView *> *),
                                  NSUInteger *outCandidates, NSUInteger *outPicked) {
    *outCandidates = 0; *outPicked = 0;
    UIView *root = state.owner.viewIfLoaded;
    if (!root.window || existing.count < 1) return;
    NSMutableArray<UIView *> *chips = [NSMutableArray new];
    NSMutableArray<UIView *> *labels = [NSMutableArray new];
    NSMutableArray<UIView *> *candidates = [NSMutableArray new];
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    NSUInteger budget = 16000;
    while (stack.count && budget--) {
        UIView *view = stack.lastObject;
        [stack removeLastObject];
        if (view.hidden || view.alpha < .05) continue;
        if (view != root && SeatIsGiftChip(view)) [chips addObject:view];
        if ([view isKindOfClass:UILabel.class] && [(UILabel *)view text].length) [labels addObject:view];
        CGFloat w = view.bounds.size.width, h = view.bounds.size.height;
        if (view != root && w >= 56 && w <= 150 && h >= 64 && h <= 180 &&
            w / MAX(h, 1) >= .55 && w / MAX(h, 1) <= 1.35 && SeatOnscreen(view, root)) {
            CGRect frame = [view convertRect:view.bounds toView:root];
            if (CGRectGetMinY(frame) < root.bounds.size.height * .72 &&
                CGRectGetMaxY(frame) < root.bounds.size.height * .80)
                [candidates addObject:view];
        }
        [stack addObjectsFromArray:view.subviews];
    }
    if (!chips.count || !candidates.count) return;
    NSMutableArray<NSValue *> *covered = [NSMutableArray new];
    for (DyyinSeatAudienceBinding *binding in existing) {
        if (!binding.seat) continue;
        CGRect frame = [binding.seat convertRect:binding.bounds toView:root];
        if (!CGRectIsEmpty(frame)) [covered addObject:[NSValue valueWithCGRect:frame]];
    }
    [candidates sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat areaA = a.bounds.size.width * a.bounds.size.height;
        CGFloat areaB = b.bounds.size.width * b.bounds.size.height;
        if (areaA != areaB) return areaA < areaB ? NSOrderedAscending : NSOrderedDescending;
        // 1.0.51 同面积候选按位置定序，避免每轮挑中不同嵌套视图导致胶囊跳格闪烁。
        CGRect frameA = [a convertRect:a.bounds toView:root];
        CGRect frameB = [b convertRect:b.bounds toView:root];
        if (fabs(frameA.origin.y - frameB.origin.y) > .5)
            return frameA.origin.y < frameB.origin.y ? NSOrderedAscending : NSOrderedDescending;
        if (fabs(frameA.origin.x - frameB.origin.x) > .5)
            return frameA.origin.x < frameB.origin.x ? NSOrderedAscending : NSOrderedDescending;
        return NSOrderedSame;
    }];
    NSMutableArray<NSValue *> *pickedFrames = [NSMutableArray new];
    for (UIView *candidate in candidates) {
        if (pickedFrames.count >= 16) break;
        CGRect frame = [candidate convertRect:candidate.bounds toView:root];
        BOOL overlap = NO;
        for (NSValue *value in covered) {
            CGRect other = value.CGRectValue;
            CGRect inter = CGRectIntersection(frame, other);
            if (!CGRectIsEmpty(inter) &&
                inter.size.width * inter.size.height > frame.size.width * frame.size.height * .5) { overlap = YES; break; }
        }
        if (overlap) continue;
        for (NSValue *value in pickedFrames) {
            CGRect other = value.CGRectValue;
            CGRect inter = CGRectIntersection(frame, other);
            if (!CGRectIsEmpty(inter) &&
                inter.size.width * inter.size.height > frame.size.width * frame.size.height * .5) { overlap = YES; break; }
        }
        if (overlap) continue;
        UIView *chip = nil;
        for (UIView *view in chips) {
            CGRect chipFrame = [view convertRect:view.bounds toView:root];
            if (CGRectContainsPoint(frame, CGPointMake(CGRectGetMidX(chipFrame), CGRectGetMidY(chipFrame)))) { chip = view; break; }
        }
        if (!chip) continue;
        (*outCandidates)++;
        NSString *name = nil;
        UIView *nameView = nil;
        CGFloat bestY = -1;
        for (UIView *view in labels) {
            CGRect labelFrame = [view convertRect:view.bounds toView:root];
            if (!CGRectContainsPoint(frame, CGPointMake(CGRectGetMidX(labelFrame), CGRectGetMidY(labelFrame)))) continue;
            NSString *text = [(UILabel *)view text];
            if (text.length < 1 || text.length > 24) continue;
            if ([text rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location == NSNotFound &&
                [text rangeOfCharacterFromSet:[NSCharacterSet characterSetWithRange:NSMakeRange(0x4e00, 0x5200)]].location == NSNotFound) continue;
            if (CGRectGetMidY(labelFrame) > bestY) { bestY = CGRectGetMidY(labelFrame); name = text; nameView = view; }
        }
        // 1.0.51 合成 uid 只认格子位置（20pt 量化），不再掺昵称：
        // 昵称截断/礼物文案变化曾让 uid 每轮变，旧胶囊被摘、新胶囊重建造成闪烁。
        (void)name;
        NSString *seed = [NSString stringWithFormat:@"cell|%.0f|%.0f",
                          round(frame.origin.x / 20) * 20, round(frame.origin.y / 20) * 20];
        NSUInteger hash = 5381;
        for (NSUInteger i = 0; i < seed.length; i++) hash = hash * 33 + [seed characterAtIndex:i];
        NSString *uid = [NSString stringWithFormat:@"%llu", 900000000000ULL + (hash % 89999999999ULL)];
        [pickedFrames addObject:[NSValue valueWithCGRect:frame]];
        (*outPicked)++;
        // 1.0.52 先从格子树认真人真房（跨房各查各房），认不到才合成 uid。
        id participant = SeatParticipantFromViewTree(candidate);
        emit(candidate, chip, nameView, participant ?: @{@"userID": uid}, candidate.bounds, nil);
    }
}

static NSString *SeatDraw(DyyinSeatAudienceState *state, DyyinSeatAudienceBinding *binding, NSString *value,
                     NSMutableSet<NSString *> *rendered, NSTimeInterval now) {
    UIView *seat = binding.seat, *root = state.owner.viewIfLoaded;
    if (!value) return @"no_value";
    if (!SeatOnscreen(seat, root)) return @"seat_offscreen";
    CGRect room = [seat convertRect:SeatVisibleBounds(seat, binding.bounds, root) toView:root];
    if (CGRectIsEmpty(room) || room.size.width < 18 || room.size.height < 12) return @"visible_area_too_small";
    CGRect available = CGRectInset(room, 2, 2);
    NSString *position = DyyinString(@"seatAudience.position");
    CGFloat scale = DyyinNumber(@"seatAudience.scale");
    CGFloat fontSize = DyyinNumber(@"seatAudience.fontSize");
    value = DyyinSeatFormatCount(value, [DyyinString(@"liveInfo.countFormat") isEqual:@"compact"]);
    NSString *full = [@"在线 " stringByAppendingString:value];
    // 1.0.52 大小格统一「在线 N」：不再因避让塞不下就降级纯数字，
    // 塞不下先缩字号（下限 8pt），仍塞不下才按格宽截断胶囊宽度。
    NSString *line = DyyinBool(@"seatAudience.digitsOnly") ? value : full;
    UIFont *font = [UIFont monospacedDigitSystemFontOfSize:fontSize weight:UIFontWeightSemibold];
    CGFloat width = ceil([line sizeWithAttributes:@{NSFontAttributeName:font}].width + 8 * scale);
    while (width > available.size.width - 8 && fontSize > 8) {
        fontSize -= .5;
        font = [UIFont monospacedDigitSystemFontOfSize:fontSize weight:UIFontWeightSemibold];
        width = ceil([line sizeWithAttributes:@{NSFontAttributeName:font}].width + 8 * scale);
    }
    if (width > available.size.width - 8) width = MAX(available.size.width - 8, 18);
    CGFloat height = ceil(font.lineHeight + 4 * scale);
    if (height > available.size.height - 4) height = MAX(available.size.height - 4, 12);
    // 1.0.52 统一右上对齐：横向贴格右内缩 6pt 不切边；纵向与本格左上
    // 礼物票同行对齐（两大格礼物票同高，胶囊就同高），不再被避让控件
    // 一格推上、一格推下。没礼物票时贴格顶内缩 6pt。
    CGFloat frameY = CGRectGetMinY(available) + 4;
    if (binding.gift && SeatOnscreen(binding.gift, root)) {
        CGRect giftFrame = [binding.gift convertRect:binding.gift.bounds toView:root];
        if (CGRectGetMidX(giftFrame) < CGRectGetMidX(room) &&
            CGRectGetMinY(giftFrame) >= CGRectGetMinY(room) - 20 &&
            CGRectGetMinY(giftFrame) < CGRectGetMidY(room))
            frameY = CGRectGetMinY(giftFrame);
    }
    CGRect frame = CGRectMake(CGRectGetMaxX(available) - width - 4, frameY, width, height);
    frame.origin.x = MIN(MAX(frame.origin.x, CGRectGetMinX(available) + 2),
                         CGRectGetMaxX(available) - width - 2);
    frame.origin.y = MIN(MAX(frame.origin.y, CGRectGetMinY(available) + 2),
                         CGRectGetMaxY(available) - height - 2);
    frame.origin.x = MIN(frame.origin.x, CGRectGetMaxX(root.bounds) - width - 4);
    frame.origin.y = MAX(frame.origin.y, CGRectGetMinY(root.bounds) + 4);
    if (CGRectIsEmpty(frame) || !CGRectContainsRect(root.bounds,frame) || seat==root) return @"outside_room";
    if (!state.badgeSeenAt) state.badgeSeenAt = [NSMutableDictionary new];
    if (!state.badgeRenderKeys) state.badgeRenderKeys = [NSMutableDictionary new];
    if (!state.badgeStyleKeys) state.badgeStyleKeys = [NSMutableDictionary new];
    // 1.0.44 连线在线人数胶囊统一液态玻璃：容器+内层 label，
    // 玻璃层由 DyyinApplyLiveEntryGlass 插入容器底层，文字在上层不被模糊盖住。
    UIView *badge = state.badges[binding.uid];
    if (!badge) {
        // 1.0.51 uid 抖动时按位置收养未被本轮认领的旧胶囊，复用同一视图，
        // 不摘旧建新，避免闪烁；只收养保活期内、中心距 30pt 内的。
        CGFloat bestDistance = 30;
        NSString *adoptUID = nil;
        for (NSString *uid in state.badges.allKeys) {
            if ([rendered containsObject:uid]) continue;
            if (now - state.badgeSeenAt[uid].doubleValue > SeatBadgeGraceSeconds) continue;
            UIView *orphan = state.badges[uid];
            if (!orphan.superview || !orphan.window) continue;
            CGRect orphanFrame = [orphan.superview convertRect:orphan.frame toView:root];
            CGFloat distance = hypot(CGRectGetMidX(orphanFrame) - CGRectGetMidX(frame),
                                     CGRectGetMidY(orphanFrame) - CGRectGetMidY(frame));
            if (distance < bestDistance) { bestDistance = distance; adoptUID = uid; }
        }
        if (adoptUID) {
            badge = state.badges[adoptUID];
            state.badges[binding.uid] = badge;
            [state.badges removeObjectForKey:adoptUID];
            if (state.badgeRenderKeys[adoptUID]) state.badgeRenderKeys[binding.uid] = state.badgeRenderKeys[adoptUID];
            if (state.badgeStyleKeys[adoptUID]) state.badgeStyleKeys[binding.uid] = state.badgeStyleKeys[adoptUID];
            [state.badgeRenderKeys removeObjectForKey:adoptUID];
            [state.badgeStyleKeys removeObjectForKey:adoptUID];
            [state.badgeSeenAt removeObjectForKey:adoptUID];
        }
    }
    UILabel *label = (UILabel *)[badge viewWithTag:7341];
    BOOL created = NO;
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
        [state.badgeRenderKeys removeObjectForKey:binding.uid];
        [state.badgeStyleKeys removeObjectForKey:binding.uid];
        created = YES;
    }
    frame=[root convertRect:frame toView:seat];
    frame = CGRectIntegral(frame);
    // 1.0.51 位置迟滞：避让控件动画带来的 2pt 内抖动不挪胶囊。
    if (!created && badge.superview == seat &&
        fabs(badge.frame.origin.x - frame.origin.x) <= 2 &&
        fabs(badge.frame.origin.y - frame.origin.y) <= 2 &&
        fabs(badge.frame.size.width - frame.size.width) <= 2 &&
        fabs(badge.frame.size.height - frame.size.height) <= 2)
        frame = badge.frame;
    NSString *styleKey = [NSString stringWithFormat:@"%@|%@|%@|%.2f|%.2f|%@|%@|%.2f|%@",
        DyyinLiveEntryGlassStyle() ?: @"", DyyinCapsuleTextColor().description ?: @"",
        position ?: @"", scale, DyyinNumber(@"seatAudience.fontSize"),
        DyyinString(@"seatAudience.backgroundColor") ?: @"",
        DyyinString(@"seatAudience.textColor") ?: @"",
        DyyinNumber(@"seatAudience.opacity"), NSStringFromCGSize(frame.size)];
    NSString *renderKey = [NSString stringWithFormat:@"%@|%@|%@", line, full, styleKey];
    // 1.0.51 文本/样式/位置都没变：不重绘、不重套玻璃、不动层级，只续保活时间。
    if (!created && badge.superview == seat && CGRectEqualToRect(badge.frame, frame) &&
        [label.text isEqual:line] && [state.badgeRenderKeys[binding.uid] isEqual:renderKey]) {
        if (badge.hidden) badge.hidden = NO;
        if (badge.alpha != 1) badge.alpha = 1;
        if (seat.subviews.lastObject != badge) [seat bringSubviewToFront:badge];
        state.badgeSeenAt[binding.uid] = @(now);
        [rendered addObject:binding.uid];
        return nil;
    }
    BOOL moved = badge.superview != seat;
    if (moved) [seat addSubview:badge];
    if (badge.hidden) badge.hidden = NO;
    if (badge.alpha != 1) badge.alpha = 1;
    if (!CGRectEqualToRect(badge.frame, frame)) badge.frame = frame;
    if (!CGRectEqualToRect(label.frame, badge.bounds)) label.frame = badge.bounds;
    // 跟随外观设置「胶囊风格」liveEntries.glassStyle +「胶囊字体颜色」，
    // 与广场卡/悬浮入口/Toast 等全部胶囊同一套；原版档恢复连线自有底色。
    // 样式没变时不重套玻璃（重套会重建高光/阴影路径，是闪烁来源之一）。
    BOOL styleChanged = created || moved || ![state.badgeStyleKeys[binding.uid] isEqual:styleKey];
    BOOL glass = [DyyinLiveEntryGlassStyle() isEqualToString:@"original"] ? NO : YES;
    if (styleChanged) glass = DyyinApplyLiveEntryGlass(badge, height / 2);
    if (badge.subviews.lastObject != label) [badge bringSubviewToFront:label];
    if (!CGRectEqualToRect(label.frame, badge.bounds)) label.frame = badge.bounds;
    UIColor *textColor = nil;
    if (glass) {
        BOOL light = [DyyinLiveEntryGlassStyle() isEqualToString:@"light"];
        textColor = DyyinCapsuleTextColor() ?: (light ? UIColor.labelColor : UIColor.whiteColor);
    } else {
        if (styleChanged) {
            UIColor *back = DyyinColorFromHex(DyyinString(@"seatAudience.backgroundColor"), [UIColor colorWithWhite:.10 alpha:1]);
            badge.backgroundColor = [back colorWithAlphaComponent:DyyinNumber(@"seatAudience.opacity")];
            badge.clipsToBounds = YES;
            badge.layer.cornerRadius = height / 2;
            badge.layer.shadowOpacity = 0;
        }
        textColor = DyyinCapsuleTextColor() ?: DyyinColorFromHex(DyyinString(@"seatAudience.textColor"), UIColor.whiteColor);
    }
    if (![label.textColor isEqual:textColor]) label.textColor = textColor;
    if (![label.font.fontName isEqual:font.fontName] || label.font.pointSize != font.pointSize) label.font = font;
    if (![label.text isEqual:line]) label.text = line;
    if (![badge.accessibilityLabel isEqual:full]) badge.accessibilityLabel = full;
    if (seat.subviews.lastObject != badge) [seat bringSubviewToFront:badge];
    state.badgeRenderKeys[binding.uid] = renderKey;
    state.badgeStyleKeys[binding.uid] = styleKey;
    state.badgeSeenAt[binding.uid] = @(now);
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
    [self.badgeSeenAt removeAllObjects];
    [self.badgeRenderKeys removeAllObjects];
    [self.badgeStyleKeys removeAllObjects];
    [self.lastValueByRoom removeAllObjects];
    [self.lastValueAtByRoom removeAllObjects];
    self.cachedSmallBindings = nil;
    self.multiSeatUntil = 0; self.explicitUntil = 0;
    self.lastRenderedAt = 0; self.smallCellsAt = 0;
    [self.readings removeAllObjects];
    self.provider = nil; self.pkTrack=nil; self.tickets=nil; self.nextTrackSearch=0;
}

// 1.0.51 房间模型/枚举单轮解析失败时先保住旧胶囊原样不动，
// 保活期内恢复就无缝续上；真退出/真结束时超过保活期下一轮照常清掉。
- (BOOL)retainBadgesThroughTransientAt:(NSTimeInterval)now {
    if (!self.badges.count || !self.lastRenderedAt) return NO;
    if (now - self.lastRenderedAt > SeatBadgeGraceSeconds) return NO;
    if (!self.owner.viewIfLoaded.window) return NO;
    return YES;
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
    // 1.0.54 自带节拍：布局停了也要每秒重读本房原生实时数、到期
    // 发跨房请求，不再只靠布局回调（静止时人数不动的来源之一）。
    if (!self.tickScheduled && self.readings.count && [self isCurrent]) {
        self.tickScheduled = YES;
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            DyyinSeatAudienceState *state = weakSelf;
            if (!state) return;
            state.tickScheduled = NO;
            if ([state isCurrent] && state.readings.count) [state refresh];
        });
    }
}

- (void)updateSeats {
    NSTimeInterval now = CACurrentMediaTime();
    if (![self isCurrent]) {
        // 开关关/切后台/换账号是真停，立即清；其余（页面当前性单轮抖动）先保活。
        BOOL hardStop = !SeatActive || !DyyinBool(@"seatAudience.enabled") ||
            ![self.accountID isEqual:(DyyinCurrentAccountID() ?: @"")];
        if (hardStop || ![self retainBadgesThroughTransientAt:now]) [self clear];
        return;
    }
    UIViewController *owner = self.owner;
    UIView *root = owner.viewIfLoaded;
    id viewingRoom = SeatViewingRoom(self);
    if (!DyyinSeatRoomIsLive(viewingRoom, YES)) {
        if (![self retainBadgesThroughTransientAt:now]) [self clear];
        return;
    }
    NSMutableArray<DyyinSeatAudienceBinding *> *bindings = [NSMutableArray new];
    // 1.0.48 多个 provider 会重复报同一格，重复件挤满 32 名额后
    // 后报的小格进不来；同 uid+同席位+同区域只收一份。
    NSMutableSet<NSString *> *seenSeats = [NSMutableSet new];
    void (^emit)(UIView *, UIView *, UIView *, id, CGRect, NSArray<UIView *> *) =
        ^(UIView *seat, UIView *gift, UIView *name, id participant, CGRect bounds, NSArray<UIView *> *avoid) {

        if (bindings.count >= 32 || !SeatOnscreen(seat, root) || CGRectIsEmpty(SeatVisibleBounds(seat, bounds, root))) return;
        NSString *uid = DyyinSeatParticipantID(participant);
        if (!uid) return;
        NSString *seatKey = [NSString stringWithFormat:@"%@|%p|%@", uid, seat, NSStringFromCGRect(bounds)];
        if ([seenSeats containsObject:seatKey]) return;
        [seenSeats addObject:seatKey];
        NSString *target = DyyinSeatCandidateRoom(participant, viewingRoom, self.roomID);
        BOOL sameRoom = NO;
        if (!target) {
            // 1.0.47 多人格同房席位先收下，是否显示在下面按格数门控；
            // 双人/普通连麦（<3 格）仍按旧行为不显示同房人数。
            if (!DyyinSeatParticipantIsSameRoom(participant, viewingRoom, self.roomID)) return;
            target = self.roomID; sameRoom = YES;
        }
        DyyinSeatAudienceBinding *binding = [DyyinSeatAudienceBinding new];
        binding.seat = seat;
        binding.gift = gift;
        binding.avoid = name ? [(avoid ?: @[]) arrayByAddingObject:name] : avoid;
        binding.bounds = bounds;
        binding.uid = uid;
        binding.roomID = target;
        binding.sameRoom = sameRoom;
        // 同房多格共用本房一份人数，读数校验认房主 uid，不认每位嘉宾。
        binding.readingUID = sameRoom ? (DyyinSeatOwnerID(viewingRoom) ?: uid) : uid;
        if ([target isEqual:self.roomID]) binding.room = viewingRoom;
        else {
            id participantRoom = DyyinLiveRoomValue(participant, @"room");
            // 内嵌房间不是目标房时不喂读数层，避免拿本房模型冒充别房。
            binding.room = [DyyinSeatRoomID(participantRoom) isEqual:target] ? participantRoom : nil;
        }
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
    NSUInteger beforeSmall = bindings.count;
    NSUInteger smallCandidates = 0, smallPicked = 0;
    // 1.0.51 小格全树扫描最重，1 秒内复用上轮认领结果（席位视图仍在屏才用），
    // 减少每轮重扫带来的卡顿与候选抖动；席位被回收/布局大变则立即重扫。
    BOOL reuseSmall = self.cachedSmallBindings.count && now - self.smallCellsAt < 1;
    if (reuseSmall) {
        for (DyyinSeatAudienceBinding *cached in self.cachedSmallBindings)
            if (!SeatOnscreen(cached.seat, root)) { reuseSmall = NO; break; }
    }
    if (reuseSmall) {
        NSMutableSet<NSString *> *existingUIDs = [NSMutableSet new];
        for (DyyinSeatAudienceBinding *binding in bindings) [existingUIDs addObject:binding.uid];
        for (DyyinSeatAudienceBinding *cached in self.cachedSmallBindings) {
            if ([existingUIDs containsObject:cached.uid]) continue;
            DyyinSeatAudienceBinding *clone = SeatCloneBinding(cached);
            if (clone.sameRoom || [clone.roomID isEqual:self.roomID]) clone.room = viewingRoom;
            if (clone.sameRoom) clone.readingUID = DyyinSeatOwnerID(viewingRoom) ?: clone.readingUID;
            [bindings addObject:clone];
        }
        smallCandidates = self.cachedSmallBindings.count;
        smallPicked = bindings.count - beforeSmall;
    } else {
        SeatCollectSmallCells(self, [bindings copy], emit, &smallCandidates, &smallPicked);
        NSMutableArray<DyyinSeatAudienceBinding *> *fresh = [NSMutableArray new];
        for (NSUInteger i = beforeSmall; i < bindings.count; i++)
            [fresh addObject:SeatCloneBinding(bindings[i])];
        self.cachedSmallBindings = fresh;
        self.smallCellsAt = now;
    }
    NSUInteger smallAdded = bindings.count - beforeSmall;
    if (smallAdded) explicitMode = YES;

    for (NSUInteger i=dynamicCount;i<bindings.count;i++) {
        DyyinSeatAudienceBinding *video=bindings[i];
        if (CGRectEqualToRect(video.seat.bounds,video.bounds)) continue;
        for (NSUInteger j=0;j<dynamicCount;j++) {
            DyyinSeatAudienceBinding *other=bindings[j];
            if (![video.uid isEqual:other.uid] || ![video.roomID isEqual:other.roomID]) continue;
            [bindings exchangeObjectAtIndex:i withObjectAtIndex:j]; break;
        }
    }

    // 1.0.47 多人格门控：>=3 个不同席位才算多人连线/聊天室，
    // 同房每格都显示本房在线人数；不足 3 格剔除同房席位，保持旧行为。
    NSMutableSet<NSString *> *seatUIDs = [NSMutableSet new];
    for (DyyinSeatAudienceBinding *binding in bindings) [seatUIDs addObject:binding.uid];
    BOOL multiSeat = seatUIDs.count >= 3;
    // 1.0.51 多人格门控锁存：枚举单轮掉到 2 格不立刻剔除同房席位，
    // 否则每格胶囊会整排消失又回来；真变双人时锁存到期自动恢复旧行为。
    if (multiSeat) self.multiSeatUntil = now + 10;
    else if (seatUIDs.count >= 2 && now < self.multiSeatUntil) multiSeat = YES;
    if (!multiSeat) {
        NSMutableArray<DyyinSeatAudienceBinding *> *kept = [NSMutableArray new];
        for (DyyinSeatAudienceBinding *binding in bindings) if (!binding.sameRoom) [kept addObject:binding];
        bindings = kept;
    } else explicitMode = YES;

    NSMutableDictionary<NSString *, NSString *> *owners = [NSMutableDictionary new];
    NSMutableSet<NSString *> *conflicts = [NSMutableSet new];
    for (DyyinSeatAudienceBinding *binding in bindings) {
        NSString *uid = owners[binding.roomID];
        // 本房多格共用一份读数不算冲突；远端房被两个 uid 认领仍判串房剔除。
        if (uid && ![uid isEqual:binding.readingUID] && ![binding.roomID isEqual:self.roomID])
            [conflicts addObject:binding.roomID];
        owners[binding.roomID] = binding.readingUID;
    }
    [owners removeObjectsForKeys:conflicts.allObjects];

    BOOL hasRemote = NO;
    for (NSString *key in owners) if (![key isEqual:self.roomID]) { hasRemote = YES; break; }

    if (explicitMode) self.explicitUntil = now + 10;
    else if (bindings.count && now < self.explicitUntil) explicitMode = YES;
    if ((!explicitMode && !hasRemote) || !owners.count) {
        if (![self retainBadgesThroughTransientAt:now]) [self clear];
        return;
    }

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
        if (!reading) self.readings[key] = reading = [[DyyinSeatAudienceReading alloc] initWithUser:binding.readingUID room:key];
        // 1.0.54 跨房提速：房少 0.7 秒一轮、房多 1.5 秒错峰防限流；
        // 本房主要读原生 IM，请求只作兜底 2 秒。用户滑杆只作上限参考，
        // 不再让默认 5 秒拖慢实时。
        NSTimeInterval userInterval = DyyinNumber(@"seatAudience.refresh");
        NSTimeInterval fast = owners.count <= 4 ? 0.7 : 1.5;
        if ([key isEqual:self.roomID]) fast = 2;
        reading.refreshInterval = MIN(fast, userInterval > 0 ? userInterval : fast);
        [reading observeRoom:binding.room visibleOwner:[key isEqual:self.roomID] at:now];
        if (![key isEqual:self.roomID] && reading.verifiedLive) confirmedMode = YES;
        if ([seen containsObject:key]) continue;
        [seen addObject:key];
        if ([reading readyAt:now]) [pending addObject:reading];
        if (reading.request) ++running;
    }
    for (DyyinSeatAudienceReading *reading in pending) {
        if (running >= 6) break;
        if (!confirmedMode && [reading.roomID isEqual:self.roomID]) continue;
        [self request:reading at:now];
        if (reading.request) ++running;
    }
    NSMutableSet<NSString *> *rendered = [NSMutableSet new];
    // 同 uid 多个候选格（容器区域/信息视图重复枚举）时，面积小的精确格先画，
    // 后面的重复格被 shown 去重，不会把胶囊挂到整屏容器上。
    [bindings sortUsingComparator:^NSComparisonResult(DyyinSeatAudienceBinding *a, DyyinSeatAudienceBinding *b) {
        // 1.0.51 同 uid 重复候选优先沿用胶囊当前所在的席位视图，
        // 不在两个容器之间来回搬家；其余按面积+uid 定序保证每轮一致。
        if ([a.uid isEqual:b.uid]) {
            UIView *currentSeat = self.badges[a.uid].superview;
            if (currentSeat && a.seat == currentSeat && b.seat != currentSeat) return NSOrderedAscending;
            if (currentSeat && b.seat == currentSeat && a.seat != currentSeat) return NSOrderedDescending;
        }
        CGFloat areaA = a.bounds.size.width * a.bounds.size.height;
        CGFloat areaB = b.bounds.size.width * b.bounds.size.height;
        if (areaA != areaB) return areaA < areaB ? NSOrderedAscending : NSOrderedDescending;
        NSComparisonResult byUID = [a.uid compare:b.uid];
        if (byUID != NSOrderedSame) return byUID;
        return a.seat < b.seat ? NSOrderedAscending : a.seat > b.seat ? NSOrderedDescending : NSOrderedSame;
    }];
    NSArray *controls=SeatControls(self,bindings,now);
    NSMutableSet<NSString *> *shown = [NSMutableSet new];
    NSUInteger drawFails = 0;
    NSString *lastDrawFail = nil;
    for (DyyinSeatAudienceBinding *binding in bindings) {
        if (!confirmedMode || [shown containsObject:binding.uid]) {

            continue;
        }
        NSString *value = [self.readings[binding.roomID] textAt:now];
        // 1.0.51 读数短暂过期/请求失败时沿用最近一次人数（60 秒内），
        // 胶囊不因没新数就消失；有新数立即覆盖。
        if (!self.lastValueByRoom) self.lastValueByRoom = [NSMutableDictionary new];
        if (!self.lastValueAtByRoom) self.lastValueAtByRoom = [NSMutableDictionary new];
        if (value) {
            self.lastValueByRoom[binding.roomID] = value;
            self.lastValueAtByRoom[binding.roomID] = @(now);
        } else if (self.lastValueByRoom[binding.roomID] &&
                   now - self.lastValueAtByRoom[binding.roomID].doubleValue <= 60) {
            value = self.lastValueByRoom[binding.roomID];
        }
        binding.avoid=controls;
        NSString *fail = SeatDraw(self, binding, value, rendered, now);
        if (fail) { drawFails++; lastDrawFail = fail; }

        if ([rendered containsObject:binding.uid]) [shown addObject:binding.uid];
    }
    // 1.0.50 诊断计数：下次真机截图对不上时，看设置页这行就知道
    // 卡在枚举（席位少）/小格兜底（候选少）/绘制（失败多）哪一步。
    if (rendered.count) self.lastRenderedAt = now;
    // 1.0.51 未被本轮认领的旧胶囊先保活：席位短暂丢失不摘、不动，
    // 超过保活期或同席位已被新胶囊接替才真摘。
    NSUInteger keptBadges = 0;
    for (NSString *uid in self.badges.allKeys.copy) {
        if ([rendered containsObject:uid]) continue;
        UIView *badge = self.badges[uid];
        BOOL superseded = NO;
        for (NSString *renderedUID in rendered)
            if (badge.superview && self.badges[renderedUID].superview == badge.superview) { superseded = YES; break; }
        NSTimeInterval seenAt = self.badgeSeenAt[uid].doubleValue ?: self.lastRenderedAt;
        if (!superseded && seenAt && now - seenAt <= SeatBadgeGraceSeconds) { keptBadges++; continue; }
        [badge removeFromSuperview];
        [self.badges removeObjectForKey:uid];
        [self.badgeSeenAt removeObjectForKey:uid];
        [self.badgeRenderKeys removeObjectForKey:uid];
        [self.badgeStyleKeys removeObjectForKey:uid];
    }
    NSUInteger crossRoomCount = 0, sameRoomCount = 0;
    for (DyyinSeatAudienceBinding *binding in bindings)
        if (binding.sameRoom) sameRoomCount++; else crossRoomCount++;
    DyyinSeatAudienceReading *ownReading = self.readings[self.roomID];
    NSTimeInterval ownAge = ownReading ? [ownReading countAgeAt:now] : -1;
    NSString *diag = [NSString stringWithFormat:
        @"动态=%lu 连线=%lu 小格候选=%lu 小格认领=%lu 席位=%lu 不同人=%lu 多人=%@ 跨房=%lu 同房=%lu 已画=%lu 保活=%lu 本房源=%@ 龄=%.1fs 画失败=%lu%@",
        (unsigned long)dynamicCount, (unsigned long)(beforeSmall - dynamicCount),
        (unsigned long)smallCandidates, (unsigned long)smallPicked,
        (unsigned long)bindings.count, (unsigned long)seatUIDs.count,
        multiSeat ? @"是" : @"否", (unsigned long)crossRoomCount, (unsigned long)sameRoomCount,
        (unsigned long)rendered.count,
        (unsigned long)keptBadges,
        ownReading.countSource ?: @"无", ownAge,
        (unsigned long)drawFails, lastDrawFail ? [@"(" stringByAppendingFormat:@"%@)", lastDrawFail] : @""];
    if (![diag isEqualToString:DyyinString(@"seatAudience.diag")])
        [DyyinPreferences() setObject:diag forKey:@"seatAudience.diag"];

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
        state.badgeSeenAt = [NSMutableDictionary new];
        state.badgeRenderKeys = [NSMutableDictionary new];
        state.badgeStyleKeys = [NSMutableDictionary new];
        state.lastValueByRoom = [NSMutableDictionary new];
        state.lastValueAtByRoom = [NSMutableDictionary new];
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
