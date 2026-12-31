// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinSeatAudiencePK.h"
#import "DyyinCore.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinSeatAudience.h"
#import "DyyinSeatAudienceModel.h"
#include <math.h>
#include <string.h>

static NSHashTable *PKScoreComponents;
static NSHashTable *PKGuestLists;
static NSHashTable *PKProviders;
static NSHashTable *PKUnmountedProviders;

static UIView *PKView(id object, NSString *key) {
    id view = DyyinLiveRoomValue(object, key);
    return [view isKindOfClass:UIView.class] ? view : nil;
}

static BOOL PKContains(UIView *ancestor, UIView *view) {
    return ancestor && view && (view == ancestor || [view isDescendantOfView:ancestor]);
}

static BOOL PKVisible(UIView *view, UIView *root) {
    if (!root.window || view.window != root.window || !PKContains(root, view) || CGRectIsEmpty(view.bounds)) return NO;
    CGRect rect = [view convertRect:view.bounds toView:root];
    if (!CGRectIntersectsRect(rect, root.bounds)) return NO;
    for (UIView *node = view; node; node = node.superview) {
        if (node.hidden || node.alpha < .05) return NO;
        if (node.clipsToBounds && !CGRectIntersectsRect(rect, [node convertRect:node.bounds toView:root])) return NO;
        if (node == root.window) break;
    }
    return YES;
}

static id PKService(NSString *name, id context) {
    Class cls = NSClassFromString(@"IESLiveDIManager");
    Protocol *protocol = NSProtocolFromString(name);
    SEL selector = NSSelectorFromString(@"objectforProtocol:withContextAtttacher:");
    Method method = class_getClassMethod(cls, selector);
    if (!context || !protocol || !method) return nil;
    NSMethodSignature *abi = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (abi.numberOfArguments != 4 || abi.methodReturnType[0] != '@' ||
        [abi getArgumentTypeAtIndex:2][0] != '@' || [abi getArgumentTypeAtIndex:3][0] != '@') return nil;
    @try { return ((id (*)(id, SEL, id, id))objc_msgSend)(cls, selector, protocol, context); }
    @catch (__unused NSException *exception) { return nil; }
}

static BOOL PKCurrentProvider(id provider, NSString *roomID) {
    if (!provider || [PKUnmountedProviders containsObject:provider] ||
        [DyyinLiveRoomValue(provider, @"isPreviewStream") boolValue] ||
        [DyyinLiveRoomValue(provider, @"didUnmount") boolValue]) return NO;
    NSString *current=DyyinLiveContextRoomID(DyyinLiveRoomValue(provider,@"roomModel"));
    if (current && ![current isEqual:roomID]) return NO;
    return DyyinSeatRoomIsLive(DyyinSeatResolveRoomModel(provider,roomID),YES);
}

// 1.0.52 合并参与者字段：旧提取只回 user 本体，roomID/currentRoomID/
// isAnchor/linkStatus 全丢，跨房主播被判成同房嘉宾、全格共用本房人数。
static id PKMergedParticipant(id participant, NSArray *holders) {
    NSString *uid = DyyinSeatParticipantID(participant);
    if (!uid) return participant;
    NSMutableDictionary *merged = [NSMutableDictionary dictionaryWithObject:uid forKey:@"userID"];
    NSArray<NSString *> *keys = @[@"roomID", @"currentRoomID", @"liveRoomID", @"fromRoomID",
        @"anchorRoomID", @"hostRoomID", @"ownRoomID", @"sourceRoomID", @"isAnchor", @"isHost",
        @"isGuest", @"linkStatus", @"linkType", @"anchorType", @"roleType", @"guestType",
        @"preLink", @"inWaitingList", @"room", @"user", @"guest", @"anchor"];
    for (id holder in holders) {
        if (!holder) continue;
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

static NSString *PKOwnRoomID(id participant) {
    for (NSString *key in @[@"fromRoomID", @"anchorRoomID", @"hostRoomID", @"ownRoomID",
                             @"sourceRoomID", @"currentRoomID", @"liveRoomID"]) {
        id value = DyyinLiveRoomValue(participant, key) ?:
            DyyinLiveRoomValue(DyyinLiveRoomValue(participant, @"user"), key) ?:
            DyyinLiveRoomValue(DyyinLiveRoomValue(participant, @"guest"), key);
        NSString *rid = value ? DyyinSeatRoomID(@{@"roomID": value}) : nil;
        if (rid) return rid;
    }
    return nil;
}

static id PKParticipant(id participant, BOOL primary, NSString *viewingRoomID) {
    participant = PKMergedParticipant(participant, @[participant ?: NSNull.null]);
    NSString *uid = DyyinSeatParticipantID(participant);
    if (!uid || [DyyinLiveRoomValue(participant,@"preLink") boolValue] ||
        [DyyinLiveRoomValue(participant,@"inWaitingList") boolValue]) return nil;
    id room = DyyinLiveRoomValue(participant,@"room");
    id user = DyyinLiveRoomValue(participant,@"user");
    NSString *ownID = PKOwnRoomID(participant);
    id raw = DyyinLiveRoomValue(participant,@"roomID");
    NSString *declared = raw ? DyyinSeatRoomID(@{@"roomID":raw}) : nil;
    NSString *embedded = DyyinSeatRoomID(room);
    BOOL anchor = primary || [DyyinLiveRoomValue(participant,@"isAnchor") boolValue] ||
        [DyyinLiveRoomValue(participant,@"isHost") boolValue] ||
        [DyyinLiveRoomValue(participant,@"linkStatus") integerValue] == 2 ||
        [DyyinSeatOwnerID(room) isEqual:uid];
    if (!anchor) {
        // 1.0.47 同房嘉宾（聊天室/多人连线格）没有自己的房间：放行到
        // SeatAudience，由席位数量门控决定是否显示；跨房仍须 linkStatus=2
        // 且声明/内嵌房间与自己房间一致，防串房不变。
        BOOL crossRoom = ownID && ![ownID isEqual:viewingRoomID];
        if (crossRoom && ([DyyinLiveRoomValue(participant,@"linkStatus") integerValue] != 2 ||
            (declared && ![declared isEqual:ownID]) ||
            (embedded && ![embedded isEqual:ownID]))) return nil;
        if (!crossRoom && declared && embedded && ![declared isEqual:embedded]) return nil;
    }
    if (declared || embedded || !ownID) return participant;
    NSMutableDictionary *candidate = [@{@"userID":uid, @"roomID":ownID, @"isAnchor":@(anchor), @"user":user} mutableCopy];
    if (room) candidate[@"room"] = room;
    id status = DyyinLiveRoomValue(participant,@"linkStatus");
    if (status) candidate[@"linkStatus"] = status;
    return candidate;
}

static NSString *PKLinkID(id model) {
    for (NSString *key in @[@"linkmicIdStr",@"linkmicID",@"linkmicId"]) {
        NSString *value = DyyinIdentifier(DyyinLiveRoomValue(model,key));
        if (value.length && ![value isEqual:@"0"]) return value;
    }
    return nil;
}

typedef NSArray<UIView *> *(^PKInfoViews)(void);
// 1.0.48 多人格小格信息视图不止 MultiLinker 一种：聊天室/派对小格是
// BigPartyGuestInfoView（IPA strings 实证），观众互动/KTV 格另有其类。
// 只认前两种时上面两大格有、下面小格全漏。
static BOOL PKIsInfoView(UIView *view) {
    static NSArray<Class> *classes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray<Class> *found = [NSMutableArray new];
        for (NSString *name in @[@"IESLiveMultiLinkerInfoView", @"IESLiveMediaMultiLinkerInfoView",
                                 @"IESLiveBigPartyGuestInfoView", @"IESLiveAudienceInteractiveInfoView",
                                 @"IESLiveAudienceInteractiveNormalInfoView", @"IESLiveMultiAudioKTVGuestInfoView",
                                 @"IESLivePKGuestInteractiveNormalInfoView", @"IESLiveGuestBattleInfoView",
                                 @"IESLiveMultiLinkerExtraInfoView", @"IESLivePKChatGuestInfoView",
                                 @"IESLiveScreencastLinkGuestInfoView", @"AWELiveBigPartyGuestListCell",
                                 @"IESLiveBigPartyGuestInfoStackView"]) {
            Class cls = NSClassFromString(name);
            if (cls) [found addObject:cls];
        }
        classes = [found copy];
    });
    for (Class cls in classes) if ([view isKindOfClass:cls]) return YES;
    return NO;
}

// 信息视图上的参与者挂法不一：直接 user/guest，或藏在 viewModel/model 里。
static id PKInfoParticipant(UIView *info) {
    // 1.0.52 回参与者时把信息视图/viewModel 上的房间与主播字段一并带上，
    // 否则跨房主播只剩 user 本体、被判同房共用人数。
    for (NSString *key in @[@"user", @"guest", @"participant", @"linkmicUser", @"anchor", @"guestUser"]) {
        id value = DyyinLiveRoomValue(info, key);
        if (!value) continue;
        if (DyyinSeatParticipantID(value)) return PKMergedParticipant(value, @[value, info]);
        if (DyyinSeatParticipantID(@{@"user": value}))
            return PKMergedParticipant(@{@"user": value}, @[info, @{@"user": value}]);
    }
    for (NSString *key in @[@"viewModel", @"bigPartyViewModel", @"guestInfoViewModel", @"model", @"data",
                             @"infoModel", @"guestModel", @"seatModel", @"linkmicModel", @"guestInfo"]) {
        id holder = DyyinLiveRoomValue(info, key);
        if (!holder || holder == info) continue;
        if (DyyinSeatParticipantID(holder)) return PKMergedParticipant(holder, @[holder, info]);
        for (NSString *inner in @[@"user", @"guest", @"participant", @"linkmicUser", @"userModel",
                                   @"guestUser", @"anchorUser", @"anchor", @"owner"]) {
            id value = DyyinLiveRoomValue(holder, inner);
            if (!value) continue;
            if (DyyinSeatParticipantID(value)) return PKMergedParticipant(value, @[value, holder, info]);
            if (DyyinSeatParticipantID(@{@"user": value}))
                return PKMergedParticipant(@{@"user": value}, @[holder, info, @{@"user": value}]);
        }
    }
    // 1.0.50 小格信息视图可能只挂 uid/linkmic id，不挂完整参与者。
    for (NSString *key in @[@"userID", @"uid", @"guestID", @"guestId", @"anchorID",
                             @"linkmicIdStr", @"linkmicID", @"linkmicId"]) {
        id value = DyyinLiveRoomValue(info, key);
        if (value && DyyinSeatParticipantID(@{@"userID": value}))
            return PKMergedParticipant(@{@"userID": value}, @[info, @{@"userID": value}]);
        id holder = DyyinLiveRoomValue(info, @"viewModel") ?: DyyinLiveRoomValue(info, @"bigPartyViewModel");
        value = DyyinLiveRoomValue(holder, key);
        if (value && DyyinSeatParticipantID(@{@"userID": value}))
            return PKMergedParticipant(@{@"userID": value}, @[holder ?: NSNull.null, info, @{@"userID": value}]);
    }
    return nil;
}

static NSArray<UIView *> *PKCollectInfoViews(UIView *root) {
    if (!root) return @[];
    NSMutableArray *found = [NSMutableArray new];
    NSMutableArray *pending = [NSMutableArray arrayWithObject:root];
    // 1.0.50 直播间视图树很大，4000 预算常在走到下面小格前耗尽；
    // 放宽预算，且信息视图内部可能嵌套小格信息视图，一并往下找。
    NSUInteger budget = 16000;
    while (pending.count && budget--) {
        UIView *view = pending.lastObject;
        [pending removeLastObject];
        if (view.hidden || view.alpha < .05) continue;
        if (PKIsInfoView(view)) [found addObject:view];
        [pending addObjectsFromArray:view.subviews];
    }
    return found;
}

static UIView *PKMatchingInfo(NSArray *views, id provider, UIView *root, NSString *roomID, NSString *uid, NSString *link) {
    UIView *match = nil;
    for (UIView *view in views) {
        // 小格信息视图可能只是底部昵称条（高 <40），尺寸门槛放宽，认人仍靠 uid/link 核对。
        if (!PKIsInfoView(view) || view.bounds.size.width < 40 || view.bounds.size.height < 16 || !PKVisible(view,root)) continue;
        id host = DyyinLiveRoomValue(view,@"provider");
        if (host && host != provider && !PKCurrentProvider(host,roomID)) continue;
        id guest = PKInfoParticipant(view);
        NSString *guestUID = DyyinSeatParticipantID(guest);
        NSString *guestLink = PKLinkID(guest) ?: PKLinkID(view);
        if ((guestUID && ![guestUID isEqual:uid]) || (guestLink && link && ![guestLink isEqual:link])) continue;
        if (![guestUID isEqual:uid] && !(link && [guestLink isEqual:link])) continue;
        if (match && match != view) return nil;
        match = view;
    }
    return match;
}

// 信息视图若只是昵称条，胶囊塞不进去：向上找整格大小的祖先当席位
// （小格约 98x110，父级可能还是条状 stack，再上一层才是整格）。
static UIView *PKSeatForInfo(UIView *info, UIView *root, CGRect *bounds) {
    *bounds = info.bounds;
    if (info.bounds.size.height >= 60) return info;
    UIView *node = info.superview;
    for (NSUInteger depth = 0; node && node != root && depth < 4; depth++, node = node.superview) {
        if (node.bounds.size.height >= 60 && node.bounds.size.height <= 420 &&
            node.bounds.size.width >= 50 && node.bounds.size.width <= root.bounds.size.width * .65 &&
            PKVisible(node, root)) {
            *bounds = node.bounds;
            return node;
        }
    }
    return info;
}

static CGRect PKAnchorRegion(NSDictionary *frames, NSString *uid, UIView *media) {
    id value = uid ? frames[uid] : nil;
    if (![value isKindOfClass:NSValue.class] || strcmp([value objCType], @encode(CGRect))) return CGRectNull;
    CGRect region = [value CGRectValue];
    if (!isfinite(region.origin.x) || !isfinite(region.origin.y) || !isfinite(region.size.width) ||
        !isfinite(region.size.height) || CGRectIsEmpty(region)) return CGRectNull;

    return CGRectIntersection(media.bounds,region);
}

static void PKVisitProviderParticipant(id provider, id nativeUser, BOOL primary, id room, UIView *root, PKInfoViews infoViews, DyyinSeatPKVisitor emit) {
    NSString *roomID = DyyinSeatRoomID(room);
    if (nativeUser && !DyyinSeatParticipantID(nativeUser) &&
        DyyinSeatParticipantID(@{@"user":nativeUser})) nativeUser=@{@"user":nativeUser};
    id participant=PKParticipant(nativeUser,primary,roomID);
    NSString *uid=DyyinSeatParticipantID(participant);
    NSString *reason=nil;
    if (!uid || (!DyyinSeatCandidateRoomReason(participant,room,roomID,&reason) &&
                 !DyyinSeatParticipantIsSameRoom(participant,room,roomID))) {

        return;
    }
    NSMutableOrderedSet *keys=[NSMutableOrderedSet orderedSetWithObject:uid];
    id renderKeys=DyyinLiveRoomValue(provider,@"uidToRenderKeys");
    id render=[renderKeys isKindOfClass:NSDictionary.class] ? renderKeys[uid] : nil;
    if ([render isKindOfClass:NSString.class] && [render length]) [keys addObject:render];
    NSString *link=PKLinkID(nativeUser);
    if (link.length) [keys addObject:link];
    SEL append=NSSelectorFromString(@"appendKeyWithUserID:");
    NSMethodSignature *abi=[provider methodSignatureForSelector:append];
    if (abi.numberOfArguments==3 && abi.methodReturnType[0]=='@' && [abi getArgumentTypeAtIndex:2][0]=='@') {
        @try {
            id key=((id (*)(id,SEL,id))objc_msgSend)(provider,append,uid);
            if ([key isKindOfClass:NSString.class] && [key length]) [keys addObject:key];
        } @catch (__unused NSException *exception) {}
    }
    UIView *container=PKView(provider,@"containerView");
    id frames=DyyinLiveRoomValue(provider,@"smallViewFrames");
    id infos=DyyinLiveRoomValue(provider,@"infoViewsMap");
    id instance=DyyinLiveRoomValue(provider,@"currentInstance");

    UIView *info = PKMatchingInfo([infos isKindOfClass:NSDictionary.class] ? [infos allValues] : nil,provider,root,roomID,uid,link);
    if (!info) info = PKMatchingInfo(infoViews(),provider,root,roomID,uid,link);

    UIView *score=PKView(info,@"scoreView"), *name=PKView(info,@"nameLabel");
    if ([info isKindOfClass:NSClassFromString(@"IESLiveMediaMultiLinkerInfoView")]) {
        UIView *focus=PKView(info,@"focusProfileView");
        name=PKVisible(focus,root) ? focus : PKView(info,@"profileView");
    }
    if (PKVisible(container,root)) {

        for (NSString *key in keys) {
            CGRect bounds=[frames isKindOfClass:NSDictionary.class] ? PKAnchorRegion(frames,key,container) : CGRectNull;
            if (!CGRectIsNull(bounds) && !CGRectIsEmpty(bounds)) {
                 emit(container,score,name,participant,bounds,nil); return;
            }
        }

    }
    UIView *media=PKView(PKService(@"HTSLiveViewHierarchyProvider",instance ?: provider),@"mediaContainer");
    if (PKVisible(media,root)) for (NSString *field in @[@"smallViewFramesByUid",@"anchorViewFrames"]) {
        id uidFrames=DyyinLiveRoomValue(provider,field);
        if (![uidFrames isKindOfClass:NSDictionary.class]) continue;
        CGRect bounds=PKAnchorRegion(uidFrames,uid,media);
        if (!CGRectIsNull(bounds) && !CGRectIsEmpty(bounds)) {
             emit(media,score,name,participant,bounds,nil); return;
        }
    }
    if (info) {
        CGRect seatBounds;
        UIView *seat = PKSeatForInfo(info, root, &seatBounds);
        emit(seat,score,name,participant,seatBounds,nil); return;
    }

}

static void PKVisitProvider(id provider, UIView *root, NSString *roomID, PKInfoViews infoViews, DyyinSeatPKVisitor emit) {
    if (!PKCurrentProvider(provider,roomID)) {

        return;
    }
    id service=DyyinLiveRoomValue(provider,@"userService") ?: DyyinLiveRoomValue(provider,@"interactUserService");
    id current=DyyinLiveRoomValue(service,@"currentAnchor"),opposite=DyyinLiveRoomValue(service,@"oppositeAnchor");
    NSMutableOrderedSet *users=[NSMutableOrderedSet new];
    if (current) [users addObject:current];
    if (opposite) [users addObject:opposite];
    for (NSString *field in @[@"currentRoomInteractList",@"oppositeRoomInteractList",@"activedListAll",@"activedList"]) {
        id entries=DyyinLiveRoomValue(service,field);
        if ([entries isKindOfClass:NSArray.class]) [users addObjectsFromArray:entries];
    }

    id mapped=DyyinLiveRoomValue(provider,@"infoViewsMap");
    if ([mapped isKindOfClass:NSDictionary.class] && [mapped count]<=64) {
        for (UIView *view in [mapped allValues]) {
            // 1.0.48 多人格信息视图各类都收（含 BigParty 小格），
            // 参与者挂法不一，统一走 PKInfoParticipant。
            if (!PKIsInfoView(view) || !PKVisible(view,root)) continue;
            id host=DyyinLiveRoomValue(view,@"provider");
            if (host && host!=provider && !PKCurrentProvider(host,roomID)) continue;
            id user=PKInfoParticipant(view);
            if (user) [users addObject:user];
        }
    }

    id room = DyyinSeatResolveRoomModel(provider,roomID);
    if (!room) return;
    for (id user in users) PKVisitProviderParticipant(provider,user,user==current || user==opposite,room,root,infoViews,emit);
}

static void PKVisitPair(id component, UIView *root, NSString *roomID, PKInfoViews infoViews, DyyinSeatPKVisitor emit) {
    id provider = DyyinLiveRoomValue(component, @"pkProvider");
    if (!PKCurrentProvider(provider, roomID)) return;
    NSString *componentRoom = DyyinLiveContextRoomID(DyyinLiveRoomValue(component, @"roomModel"));
    if (componentRoom && ![componentRoom isEqual:roomID]) return;
    id room = DyyinSeatResolveRoomModel(provider,roomID);
    id model = DyyinLiveRoomValue(component, @"pkmodel");
    id instance = DyyinLiveRoomValue(provider, @"currentInstance");
    UIView *media = PKView(PKService(@"HTSLiveViewHierarchyProvider", instance ?: provider), @"mediaContainer");
    id frames = DyyinLiveRoomValue(provider, @"anchorViewFrames");

    if (!PKVisible(media,root) || ![frames isKindOfClass:NSDictionary.class]) frames=nil;
    id own = DyyinLiveRoomValue(model, @"ownUser");
    id opposite = DyyinLiveRoomValue(model, @"oppositeUser");
    if (own && [DyyinSeatParticipantID(own) isEqual:DyyinSeatParticipantID(opposite)]) return;
    UIButton *ownGift = (UIButton *)PKView(component, @"ownerInteractScoreButton");
    UIButton *oppositeGift = (UIButton *)PKView(component, @"oppositeInteractScoreButton");

    void (^visit)(id, UIButton *, UIButton *) = ^(id nativeUser, UIButton *gift, UIButton *otherGift) {
        id participant = PKParticipant(nativeUser, YES, roomID);
        if (!participant) return;
        CGRect region = PKAnchorRegion(frames, DyyinSeatParticipantID(participant), media);
        if (!CGRectIsNull(region) && !CGRectIsEmpty(region)) emit(media, gift, nil, participant, region, otherGift ? @[otherGift] : nil);
        else PKVisitProviderParticipant(provider,nativeUser,YES,room,root,infoViews,
            ^(UIView *seat,UIView *score,UIView *name,id user,CGRect bounds,NSArray *avoid) {
                NSMutableArray *controls=[NSMutableArray arrayWithArray:avoid ?: @[]];
                if (gift) [controls addObject:gift];
                if (otherGift) [controls addObject:otherGift];
                emit(seat,score,name,user,bounds,controls);
            });
    };
    visit(own, ownGift, oppositeGift);
    visit(opposite, oppositeGift, ownGift);
}

static void PKVisitList(UIView *list, UIView *root, NSString *roomID, BOOL providerOwned, DyyinSeatPKVisitor emit) {
    id service = DyyinLiveRoomValue(list, @"userService");
    NSString *serviceRoom = DyyinLiveContextRoomID(DyyinLiveRoomValue(service, @"config"));
    NSString *delegateRoom = DyyinLiveContextRoomID(DyyinLiveRoomValue(DyyinLiveRoomValue(list, @"delegate"), @"roomModel"));
    id entries = DyyinLiveRoomValue(list, @"uidToGuestView");
    id slots = DyyinLiveRoomValue(list, @"slots");
    BOOL visible = PKVisible(list, root);
    BOOL roomMismatch = (serviceRoom && ![serviceRoom isEqual:roomID]) || (delegateRoom && ![delegateRoom isEqual:roomID]) ||
        (!providerOwned && !serviceRoom && !delegateRoom);
    BOOL shape = [entries isKindOfClass:NSDictionary.class] && [slots isKindOfClass:NSArray.class];

    if (!visible || roomMismatch || !shape) return;
    Class infoClass = NSClassFromString(@"IESLivePKChatGuestInfoView");
    Class slotClass = NSClassFromString(@"IESLivePKChatSlotView");
    for (id key in entries) {
        UIView *info = entries[key];

        if (![info isKindOfClass:infoClass] || !PKVisible(info, list) ||
            [DyyinLiveRoomValue(info, @"isPreView") boolValue] || [DyyinLiveRoomValue(info, @"isConnecting") boolValue]) {
             continue;
        }
        id guest = DyyinLiveRoomValue(info, @"guest");
        NSString *linkID = DyyinIdentifier(DyyinLiveRoomValue(guest, @"linkmicIdStr")) ?:
            DyyinIdentifier(DyyinLiveRoomValue(guest, @"linkmicID"));
        NSString *entryID=DyyinIdentifier(key);
        if (!linkID.length || (![entryID isEqual:linkID] && ![entryID isEqual:DyyinSeatParticipantID(guest)])) {  continue; }

        UIView *slot = info.superview;
        while (slot && slot != list && ![slot isKindOfClass:slotClass]) slot = slot.superview;
        if (!slot || ![slots containsObject:slot] || !PKContains(PKView(slot, @"infoView"), info) ||
            [DyyinLiveRoomValue(slot, @"isPreView") boolValue] || [DyyinLiveRoomValue(slot, @"isConnecting") boolValue]) {  continue; }
        id participant = PKParticipant(guest, NO, roomID);
        if (!participant) {  continue; }
        id slotUser = DyyinLiveRoomValue(slot, @"user");
        NSString *slotUID = slotUser ? DyyinSeatParticipantID(@{@"user":slotUser}) : nil;
        if (slotUID && ![slotUID isEqual:DyyinSeatParticipantID(participant)]) {  continue; }

        UIView *gift = PKView(info, @"scoreView");
        NSMutableArray *avoid = [NSMutableArray new];
        for (NSString *field in @[@"acceptButton", @"closeButton", @"statusLabel", @"silenceView"]) {
            UIView *control = PKView(info, field);
            if (control) [avoid addObject:control];
        }
        UIView *slotName = PKView(slot, @"nameLabel");
        if (slotName) [avoid addObject:slotName];
        emit(slot, gift, PKView(info, @"nameLabel"), participant, slot.bounds, avoid);
    }

}

void DyyinSeatPKEnumerate(UIViewController *owner, NSString *viewingRoomID, DyyinSeatPKVisitor emit) {
    UIView *root = owner.viewIfLoaded;
    if (!emit || !viewingRoomID.length || !root.window) return;

    id provider = PKService(@"IESLivePKProvider", owner);
    NSMutableSet *providers=[NSMutableSet setWithArray:PKProviders.allObjects ?: @[]];
    if (provider) [providers addObject:provider];
    for (NSString *protocol in @[@"IESLiveMultiLinkerProvider",@"IESLiveRevenueInteractLinkerProvider",@"IESLiveMediaMultiLinkerProvider"]) {
        id fragment=PKService(protocol,owner);
        if (fragment) [providers addObject:fragment];
    }
    __block NSArray<UIView *> *visibleInfos = nil;
    PKInfoViews infoViews = ^NSArray<UIView *> *{
        if (!visibleInfos) visibleInfos = PKCollectInfoViews(root);
        return visibleInfos;
    };
    NSMutableSet<NSString *> *emittedUIDs=[NSMutableSet new];
    DyyinSeatPKVisitor countingEmit=^(UIView *seat,UIView *gift,UIView *name,id participant,CGRect bounds,NSArray<UIView *> *avoid){
        NSString *uid=DyyinSeatParticipantID(participant);
        if (uid) [emittedUIDs addObject:uid];
        emit(seat,gift,name,participant,bounds,avoid);
    };
    for (id fragment in providers) PKVisitProvider(fragment,root,viewingRoomID,infoViews,countingEmit);
    id currentList = nil;
    NSMutableSet *components = [NSMutableSet setWithArray:PKScoreComponents.allObjects ?: @[]];
    Class scoreClass = NSClassFromString(@"IESLivePKComponentInteractScore");
    if (PKCurrentProvider(provider, viewingRoomID)) {
        id manager = DyyinLiveRoomValue(DyyinLiveRoomValue(provider, @"currentInstance"), @"componentManager");
        id native = DyyinLiveRoomValue(manager, @"components");
        if ([native isKindOfClass:NSDictionary.class]) {
            for (id component in [native objectEnumerator])
                if ([component isKindOfClass:scoreClass]) [components addObject:component];
        }
        id plugin = DyyinLiveRoomValue(provider, @"guestPlugin");
        currentList = PKView(DyyinLiveRoomValue(plugin, @"guestInstance"), @"pkGuestListView");
    }

    for (id component in components) PKVisitPair(component, root, viewingRoomID, infoViews, countingEmit);
    if (currentList) PKVisitList(currentList, root, viewingRoomID, YES, countingEmit);
    for (UIView *list in PKGuestLists.allObjects)
        if (list != currentList) PKVisitList(list, root, viewingRoomID, NO, countingEmit);
    // 1.0.48 兜底常开：旧逻辑 emitted<3 才扫，但 emitted 数的是重复上报
    // （多个 provider 重复报上面两大格就凑满 3），下面小格永远扫不到。
    // 改为每轮都扫画面信息视图逐格认人，已上报 uid 跳过；同房/跨房
    // 判定仍在 SeatAudience 门控，这里只负责把每格参与者交出去。
    for (UIView *info in infoViews()) {
        if (!PKVisible(info,root) || info.bounds.size.width < 40 || info.bounds.size.height < 16) continue;
        id participant=PKInfoParticipant(info);
        NSString *uid=DyyinSeatParticipantID(participant);
        if (!uid || [emittedUIDs containsObject:uid]) continue;
        if ([DyyinLiveRoomValue(info,@"isPreView") boolValue] ||
            [DyyinLiveRoomValue(info,@"isConnecting") boolValue]) continue;
        UIView *score=PKView(info,@"scoreView"), *name=PKView(info,@"nameLabel");
        if ([info isKindOfClass:NSClassFromString(@"IESLiveMediaMultiLinkerInfoView")]) {
            UIView *focus=PKView(info,@"focusProfileView");
            name=PKVisible(focus,root) ? focus : PKView(info,@"profileView");
        }
        CGRect bounds;
        UIView *seat=PKSeatForInfo(info,root,&bounds);
        countingEmit(seat,score,name,participant,bounds,nil);
    }
}

static void PKTrack(id object, NSHashTable *table, BOOL remove) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ PKTrack(object, table, remove); });
        return;
    }
    if (table==PKProviders) {
        if (remove) [PKUnmountedProviders addObject:object];
        else [PKUnmountedProviders removeObject:object];
    }
    if (remove) [table removeObject:object];
    else [table addObject:object];
    DyyinSeatAudienceInvalidateLayout();
}

static void PKHookLifecycle(Class cls, NSString *name, NSHashTable *table, BOOL remove) {
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 2) return;
    char result[8] = {0};
    method_getReturnType(method, result, sizeof(result));
    if (strcmp(result, "v")) return;
    __block IMP original = NULL;
    IMP hook = imp_implementationWithBlock(^(id object) {
        ((void (*)(id, SEL))original)(object, selector);
        PKTrack(object, table, remove);
    });
    BOOL installed = DyyinHook(cls, selector, hook, &original);
    if (!installed) imp_removeBlock(hook);
    DyyinRecordHook([@"连线主播人数 / " stringByAppendingString:name], installed);
}

void DyyinSeatPKInstall(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        PKScoreComponents = [NSHashTable weakObjectsHashTable];
        PKGuestLists = [NSHashTable weakObjectsHashTable];
        PKProviders = [NSHashTable weakObjectsHashTable];
        PKUnmountedProviders = [NSHashTable weakObjectsHashTable];
        for (NSString *name in @[@"IESLivePKAudienceFragment",@"IESLiveMultiLinkerAudienceFragment",@"IESLiveRevenueInteractLinkerAudienceFragment",@"IESLiveMultiLinkerMediaAudienceFragment"]) {
            Class fragment=NSClassFromString(name);
            PKHookLifecycle(fragment,@"componentMount",PKProviders,NO);
            PKHookLifecycle(fragment,@"componentUnmount",PKProviders,YES);
        }
        Class score = NSClassFromString(@"IESLivePKComponentInteractScore");
        PKHookLifecycle(score, @"setupView", PKScoreComponents, NO);
        PKHookLifecycle(score, @"componentContainerFrameChanged", PKScoreComponents, NO);
        PKHookLifecycle(score, @"clean", PKScoreComponents, YES);
        Class list = NSClassFromString(@"IESLivePKChatGuestListView");
        PKHookLifecycle(list, @"updateSlotsView", PKGuestLists, NO);
        PKHookLifecycle(list, @"clearListView", PKGuestLists, YES);
    });
}
