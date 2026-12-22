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

static id PKParticipant(id participant, BOOL primary, NSString *viewingRoomID) {
    NSString *uid = DyyinSeatParticipantID(participant);
    if (!uid || [DyyinLiveRoomValue(participant,@"preLink") boolValue] ||
        [DyyinLiveRoomValue(participant,@"inWaitingList") boolValue]) return nil;
    id room = DyyinLiveRoomValue(participant,@"room");
    id user = DyyinLiveRoomValue(participant,@"user");
    id own = DyyinLiveRoomValue(user,@"currentRoomID");
    NSString *ownID = own ? DyyinSeatRoomID(@{@"roomID":own}) : nil;
    id raw = DyyinLiveRoomValue(participant,@"roomID");
    NSString *declared = raw ? DyyinSeatRoomID(@{@"roomID":raw}) : nil;
    NSString *embedded = DyyinSeatRoomID(room);
    BOOL anchor = primary || [DyyinLiveRoomValue(participant,@"isAnchor") boolValue] || [DyyinSeatOwnerID(room) isEqual:uid];
    if (!anchor) {

        if ([DyyinLiveRoomValue(participant,@"linkStatus") integerValue] != 2 || !ownID ||
            [ownID isEqual:viewingRoomID] || (declared && ![declared isEqual:ownID]) ||
            (embedded && ![embedded isEqual:ownID])) return nil;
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
static NSArray<UIView *> *PKCollectInfoViews(UIView *root) {
    Class type = NSClassFromString(@"IESLiveMultiLinkerInfoView");
    Class mediaType = NSClassFromString(@"IESLiveMediaMultiLinkerInfoView");
    if ((!type && !mediaType) || !root) return @[];
    NSMutableArray *found = [NSMutableArray new];
    NSMutableArray *pending = [NSMutableArray arrayWithObject:root];
    while (pending.count) {
        UIView *view = pending.lastObject;
        [pending removeLastObject];
        if (view.hidden || view.alpha < .05) continue;
        if ([view isKindOfClass:type] || [view isKindOfClass:mediaType]) [found addObject:view];
        else [pending addObjectsFromArray:view.subviews];
    }
    return found;
}

static UIView *PKMatchingInfo(NSArray *views, id provider, UIView *root, NSString *roomID, NSString *uid, NSString *link) {
    UIView *match = nil;
    Class type = NSClassFromString(@"IESLiveMultiLinkerInfoView");
    Class mediaType = NSClassFromString(@"IESLiveMediaMultiLinkerInfoView");
    for (UIView *view in views) {
        if ((![view isKindOfClass:type] && ![view isKindOfClass:mediaType]) || view.bounds.size.width < 50 || view.bounds.size.height < 40 || !PKVisible(view,root)) continue;
        id host = DyyinLiveRoomValue(view,@"provider");
        if (host && host != provider && !PKCurrentProvider(host,roomID)) continue;
        id guest = DyyinLiveRoomValue(view,@"user") ?: DyyinLiveRoomValue(view,@"guest");
        NSString *guestUID = DyyinSeatParticipantID(guest);
        if (!guestUID && guest) {
            if (DyyinLiveRoomValue(guest,@"user")) continue;
            guestUID = DyyinSeatParticipantID(@{@"user":guest});
        }
        NSString *guestLink = PKLinkID(guest) ?: PKLinkID(view);
        if ((guestUID && ![guestUID isEqual:uid]) || (guestLink && link && ![guestLink isEqual:link])) continue;
        if (![guestUID isEqual:uid] && !(link && [guestLink isEqual:link])) continue;
        if (match && match != view) return nil;
        match = view;
    }
    return match;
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
    id participant=PKParticipant(nativeUser,primary,roomID);
    NSString *uid=DyyinSeatParticipantID(participant);
    NSString *reason=nil;
    if (!uid || !DyyinSeatCandidateRoomReason(participant,room,roomID,&reason)) {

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
    if (info) {  emit(info,score,name,participant,info.bounds,nil); return; }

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
            if (![view isKindOfClass:NSClassFromString(@"IESLiveMediaMultiLinkerInfoView")] || !PKVisible(view,root) ||
                DyyinLiveRoomValue(view,@"provider")!=provider) continue;
            id user=DyyinLiveRoomValue(view,@"user");
            if (user && DyyinSeatParticipantID(user)) [users addObject:user];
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
    for (id fragment in providers) PKVisitProvider(fragment,root,viewingRoomID,infoViews,emit);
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

    for (id component in components) PKVisitPair(component, root, viewingRoomID, infoViews, emit);
    if (currentList) PKVisitList(currentList, root, viewingRoomID, YES, emit);
    for (UIView *list in PKGuestLists.allObjects)
        if (list != currentList) PKVisitList(list, root, viewingRoomID, NO, emit);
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
