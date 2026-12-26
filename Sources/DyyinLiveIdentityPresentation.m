// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveIdentityPresentation.h"
#import "DyyinAccountScope.h"
#import "DyyinLiveIdentity.h"
#import "DyyinLiveGuestPolicy.h"
#import "DyyinLiveGuestTransport.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinCore.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>

@interface DyyinIdentityPresentationEpochV103 : NSObject
@property(nonatomic,copy) NSString *roomID, *accountID;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic,weak) id owner, service, roomDI;
@property(nonatomic,strong) id session;
@property(nonatomic) BOOL guest, bound, retired, needsRefresh;
@property(nonatomic) BOOL profileReloaded, fansRequested, vipRequested, ownerRequested, ownerLoaded;
@property(nonatomic,strong) id ownerAPI;
@property(nonatomic) NSUInteger refreshAttempts;
@property(nonatomic) NSTimeInterval refreshDeadline, nextRefreshAttempt;
@end
@implementation DyyinIdentityPresentationEpochV103 @end

static NSMutableDictionary<NSString *,DyyinIdentityPresentationEpochV103 *> *DyyinPresentationRooms;
static char DyyinPresentationOwnerKey, DyyinPresentationCallbackKey, DyyinPresentationPendingKey;
static NSMutableSet *DyyinPresentationInstalled;
static NSObject *DyyinPresentationLock(void) {
    static NSObject *lock; static dispatch_once_t once;
    dispatch_once(&once, ^{ lock=[NSObject new]; DyyinPresentationRooms=[NSMutableDictionary new]; });
    return lock;
}
static const char *DyyinPresentationType(const char *type) {
    while (*type && strchr("rnNoORV",*type)) type++;
    return type;
}
static BOOL DyyinPresentationCan(id object, NSString *name, const char *result, NSArray<NSString *> *arguments) {
    if (!object) return NO;
    @try {
        SEL selector=NSSelectorFromString(name);
        if (![object respondsToSelector:selector]) return NO;
        NSMethodSignature *sig=[object methodSignatureForSelector:selector];
        if (!sig || strcmp(DyyinPresentationType(sig.methodReturnType),result) || sig.numberOfArguments!=arguments.count+2) return NO;
        for (NSUInteger i=0;i<arguments.count;i++)
            if (strcmp(DyyinPresentationType([sig getArgumentTypeAtIndex:i+2]),arguments[i].UTF8String)) return NO;
        return YES;
    } @catch (__unused NSException *error) { return NO; }
}
static id DyyinPresentationGet(id object, NSString *name) {
    if (!DyyinPresentationCan(object,name,"@",@[])) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name)); }
    @catch (__unused NSException *error) { return nil; }
}
static id DyyinPresentationBlockGet(id object, NSString *name) {
    if (!DyyinPresentationCan(object,name,"@?",@[])) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name)); }
    @catch (__unused NSException *error) { return nil; }
}
static id DyyinPresentationService(id di, NSString *name) {
    Protocol *protocol=NSProtocolFromString(name);
    NSMutableArray *seen=[NSMutableArray new];
    @try {
        while (di && seen.count<8 && ![seen containsObject:di]) {
            [seen addObject:di];
            id factory=DyyinPresentationGet(di,@"realDI");
            if (DyyinPresentationCan(factory,@"singletonObjectWithProtocol:protocolName:","@",@[@"@",@"@"])) {
                id service=((id (*)(id,SEL,id,id))objc_msgSend)(factory,
                    NSSelectorFromString(@"singletonObjectWithProtocol:protocolName:"),protocol,name);
                if (service) return service;
            }
            if (protocol && DyyinPresentationCan(di,@"cacheObjectWithProtocol:","@",@[@"@"])) {
                id service=((id (*)(id,SEL,id))objc_msgSend)(di,NSSelectorFromString(@"cacheObjectWithProtocol:"),protocol);
                if (service) return service;
            }
            di=DyyinPresentationGet(di,@"parentDI");
        }
    } @catch (__unused NSException *error) { }
    return nil;
}
static BOOL DyyinPresentationOwnerMatches(DyyinIdentityPresentationEpochV103 *epoch) {
    if (!epoch.bound) return YES;
    id owner=epoch.owner, service=epoch.service, di=epoch.roomDI;
    return owner && service && di &&
        objc_getAssociatedObject(owner,&DyyinPresentationOwnerKey)==epoch &&
        DyyinPresentationGet(owner,@"roomModel")==service && DyyinPresentationGet(owner,@"roomDI")==di &&
        DyyinPresentationService(di,@"IESLiveRoomService")==service &&
        [DyyinLiveContextRoomID(service) isEqual:epoch.roomID];
}
static BOOL DyyinPresentationValid(DyyinIdentityPresentationEpochV103 *epoch) {
    if (!epoch) return NO;
    @synchronized (DyyinPresentationLock()) {
        if (epoch.retired || DyyinPresentationRooms[epoch.roomID]!=epoch) return NO;
    }
    (void)DyyinAccountScopeCurrentID();
    NSUInteger generation=0;
    NSString *account=DyyinAccountScopeCaptureKnownID(&generation);
    return generation==epoch.accountGeneration && [account isEqual:epoch.accountID] &&
        DyyinLiveIdentityHasRoom(epoch.roomID) &&
        DyyinLiveIdentityGuestForRoom(epoch.roomID)==epoch.guest && DyyinPresentationOwnerMatches(epoch);
}
static DyyinIdentityPresentationEpochV103 *DyyinPresentationRoomEpoch(NSString *roomID, BOOL create) {
    if (!roomID.length || !DyyinLiveIdentityHasRoom(roomID)) return nil;
    @synchronized (DyyinPresentationLock()) {
        DyyinIdentityPresentationEpochV103 *epoch=DyyinPresentationRooms[roomID];
        if (!epoch && create) {
            epoch=[DyyinIdentityPresentationEpochV103 new]; epoch.roomID=roomID;
            NSUInteger generation=0;
            epoch.accountID=DyyinAccountScopeCaptureKnownID(&generation); epoch.accountGeneration=generation;
            epoch.guest=DyyinLiveIdentityGuestForRoom(roomID);
            DyyinPresentationRooms[roomID]=epoch;

            if (DyyinPresentationRooms.count>24)
                for (NSString *key in DyyinPresentationRooms.allKeys)
                    if (![key isEqual:roomID] && (!DyyinPresentationRooms[key].owner || DyyinPresentationRooms[key].retired)) {
                        [DyyinPresentationRooms removeObjectForKey:key];
                        if (DyyinPresentationRooms.count<=24) break;
                    }
        }
        return epoch;
    }
}
static NSArray *DyyinPresentationProfileContainers(DyyinIdentityPresentationEpochV103 *epoch) {
    NSMutableArray *containers=[NSMutableArray new];
    id entrance=DyyinPresentationService(epoch.roomDI,@"IESLivePrivilegeModulePrivilegeEntranceInterface");
    id container=DyyinPresentationGet(DyyinPresentationGet(entrance,@"profileInterface"),@"profileContainer");
    if (container) [containers addObject:container];

    id root=DyyinPresentationGet(epoch.owner,@"viewIfLoaded");
    NSMutableArray *pending=root ? [NSMutableArray arrayWithObject:root] : [NSMutableArray new];
    for (NSUInteger i=0;i<pending.count && i<400;i++) {
        id view=pending[i]; NSString *name=NSStringFromClass([view class]);
        if ([name containsString:@"RoomProfileButtonContainer"] &&
            DyyinPresentationGet(DyyinPresentationGet(view,@"viewModel"),@"room")==epoch.service && ![containers containsObject:view]) [containers addObject:view];
        id children=DyyinPresentationGet(view,@"subviews");
        if ([children isKindOfClass:NSArray.class] && pending.count+[children count]<=400) [pending addObjectsFromArray:children];
    }
    return containers;
}
static BOOL DyyinPresentationReloadProfile(DyyinIdentityPresentationEpochV103 *epoch) {
    if (!DyyinPresentationValid(epoch) || !epoch.bound) return NO;
    BOOL reloaded=NO;
    @try {
        for (id container in DyyinPresentationProfileContainers(epoch)) if (DyyinPresentationCan(container,@"reloadContainer","v",@[])) {
            ((void (*)(id,SEL))objc_msgSend)(container,NSSelectorFromString(@"reloadContainer")); reloaded=YES;
            for (NSString *name in @[@"invalidateIntrinsicContentSize",@"setNeedsLayout"])
                if (DyyinPresentationCan(container,name,"v",@[])) ((void (*)(id,SEL))objc_msgSend)(container,NSSelectorFromString(name));
        }
        id entrance=DyyinPresentationService(epoch.roomDI,@"IESLivePrivilegeModulePrivilegeEntranceInterface");
        id profile=DyyinPresentationGet(entrance,@"profileInterface");
        if (DyyinPresentationCan(profile,@"reloadProfileViewIfNeeded","v",@[]))
            ((void (*)(id,SEL))objc_msgSend)(profile,NSSelectorFromString(@"reloadProfileViewIfNeeded"));
    } @catch (__unused NSException *error) { }
    return reloaded;
}
static void DyyinPresentationRefreshPending(DyyinIdentityPresentationEpochV103 *epoch);
static void DyyinPresentationRequestOwner(DyyinIdentityPresentationEpochV103 *epoch) {
    if (epoch.ownerRequested) return;

    if (epoch.guest) { epoch.ownerRequested=YES; return; }
    id owner=DyyinPresentationGet(epoch.service,@"owner");
    NSString *uid=DyyinPresentationGet(owner,@"idStr"),*secUID=DyyinPresentationGet(owner,@"secUid");
    if (![uid isKindOfClass:NSString.class] || !uid.length) return;
    id api=[NSClassFromString(@"HTSLiveUserAPI") new];
    if (!DyyinPresentationCan(api,@"fetchUserInfoWithParams:tintTags:finished:","v",@[@"@",@"@",@"@?"])) return;
    epoch.ownerRequested=YES; epoch.ownerAPI=api;
    NSDictionary *params=@{@"target_uid":uid,@"sec_target_uid":secUID ?: @"",@"anchor_id":uid,@"sec_anchor_id":secUID ?: @"",@"room_id":epoch.roomID,@"current_room_id":epoch.roomID,@"packed_level":@2,@"with_host_info":@1,@"source":@0,@"request_from":@"",@"target_display_role":@0};
    __weak DyyinIdentityPresentationEpochV103 *weakEpoch=epoch;
    NSObject *deliveryLock=[NSObject new]; __block BOOL delivered=NO;
    void (^callback)(id,id)=^(id response,id error) {
        @synchronized (deliveryLock) { if (delivered) return; delivered=YES; }
        dispatch_block_t apply=^{
            DyyinIdentityPresentationEpochV103 *current=weakEpoch;
            if (!DyyinPresentationValid(current)) return;
            current.ownerAPI=nil;
            id user=DyyinPresentationGet(response,@"user") ?: response;
            NSString *actual=DyyinPresentationGet(user,@"idStr");
            id info=DyyinPresentationGet(user,@"followInfo"),liveOwner=DyyinPresentationGet(current.service,@"owner");
            BOOL present=YES;
            if (DyyinPresentationCan(user,@"hasFollowInfo","B",@[])) present=((BOOL (*)(id,SEL))objc_msgSend)(user,NSSelectorFromString(@"hasFollowInfo"));
            if (error || ![actual isEqual:uid] || ![DyyinPresentationGet(liveOwner,@"idStr") isEqual:uid] || !present ||
                !DyyinPresentationCan(info,@"followStatus","q",@[]) || !DyyinPresentationCan(liveOwner,@"setFollowInfo:","v",@[@"@"])) return;

            DyyinLiveIdentityPerformForRoom(current.roomID,current.guest,^{
                ((void (*)(id,SEL,id))objc_msgSend)(liveOwner,NSSelectorFromString(@"setFollowInfo:"),info);
                current.ownerLoaded=YES;
                current.profileReloaded=DyyinPresentationReloadProfile(current);
            });
        };
        if (NSThread.isMainThread) apply(); else dispatch_async(dispatch_get_main_queue(),apply);
    };
    @try { ((void (*)(id,SEL,id,id,id))objc_msgSend)(api,NSSelectorFromString(@"fetchUserInfoWithParams:tintTags:finished:"),params,@{},callback); }
    @catch (__unused NSException *error) { epoch.ownerAPI=nil; }
}
static void DyyinPresentationRefreshPending(DyyinIdentityPresentationEpochV103 *epoch) {
    if (!epoch.needsRefresh || !DyyinPresentationValid(epoch) || !epoch.bound) return;
    if (epoch.profileReloaded && epoch.fansRequested && epoch.vipRequested && epoch.ownerRequested) return;
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    if (now>epoch.refreshDeadline || epoch.refreshAttempts>=20 || now<epoch.nextRefreshAttempt) return;
    epoch.refreshAttempts++; epoch.nextRefreshAttempt=now+.5;
    DyyinLiveIdentityPerformForRoom(epoch.roomID,epoch.guest,^{
        DyyinPresentationRequestOwner(epoch);
        if (!epoch.profileReloaded) epoch.profileReloaded=DyyinPresentationReloadProfile(epoch);
        id fans=DyyinPresentationService(epoch.roomDI,@"IESLiveUserRightsModuleFansGroupInterface");
        if (!fans) fans=DyyinPresentationService(epoch.roomDI,@"IESLiveMixFansGroupSwiftRouter");
        if (!epoch.fansRequested && DyyinPresentationCan(fans,@"requestFansClubEntryInfoWithSource:","v",@[@"Q"])) {
            epoch.fansRequested=YES;
            @try { ((void (*)(id,SEL,unsigned long long))objc_msgSend)(fans,NSSelectorFromString(@"requestFansClubEntryInfoWithSource:"),1); }
            @catch (__unused NSException *error) {   }
        }
        id vip=DyyinPresentationService(epoch.roomDI,@"IESLivePrivilegeModuleSubscribeVIPInterface");
        if (!epoch.vipRequested && DyyinPresentationCan(vip,@"updateSubscribeVIPInfoWithType:completion:","v",@[@"q",@"@?"])) {
            epoch.vipRequested=YES;

            @try { ((void (*)(id,SEL,long long,id))objc_msgSend)(vip,NSSelectorFromString(@"updateSubscribeVIPInfoWithType:completion:"),1,nil); }
            @catch (__unused NSException *error) { }
        }
    });
}
void DyyinLiveIdentityPresentationSuspend(id owner) {
    if (!owner) return;
    objc_setAssociatedObject(owner,&DyyinPresentationPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DyyinIdentityPresentationEpochV103 *epoch=objc_getAssociatedObject(owner,&DyyinPresentationOwnerKey);
    if (!epoch) return;
    @synchronized (DyyinPresentationLock()) { epoch.retired=YES; }
}
void DyyinLiveIdentityPresentationBind(id owner, NSString *roomID, id session, BOOL guest) {
    if (!NSThread.isMainThread || !owner || !session || !roomID.length) return;
    id service=DyyinPresentationGet(owner,@"roomModel"), di=DyyinPresentationGet(owner,@"roomDI");
    if (!service || !di || ![DyyinLiveContextRoomID(service) isEqual:roomID] ||
        DyyinPresentationService(di,@"IESLiveRoomService")!=service) return;
    DyyinIdentityPresentationEpochV103 *old=objc_getAssociatedObject(owner,&DyyinPresentationOwnerKey);
    if (old && old.session==session && [old.roomID isEqual:roomID] && old.guest==guest &&
        old.service==service && old.roomDI==di) {

        DyyinPresentationRefreshPending(old); return;
    }
    (void)DyyinAccountScopeCurrentID();
    DyyinIdentityPresentationEpochV103 *epoch=DyyinPresentationRoomEpoch(roomID,YES);
    @synchronized (DyyinPresentationLock()) {
        if (!epoch || epoch.bound || epoch.retired || epoch.guest!=guest) {
            if (epoch) epoch.retired=YES;
            [DyyinPresentationRooms removeObjectForKey:roomID];
            epoch=DyyinPresentationRoomEpoch(roomID,YES);
        }
        if (!epoch) return;
        if (old && old!=epoch) old.retired=YES;
        epoch.owner=owner; epoch.service=service; epoch.roomDI=di; epoch.session=session; epoch.bound=YES;
        objc_setAssociatedObject(owner,&DyyinPresentationOwnerKey,epoch,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSDictionary *pending=objc_getAssociatedObject(owner,&DyyinPresentationPendingKey);
    if (pending && pending[@"session"]==session && [pending[@"room"] isEqual:roomID] &&
        [pending[@"guest"] boolValue]==guest) {
        epoch.needsRefresh=YES; epoch.refreshDeadline=[pending[@"deadline"] doubleValue];
        objc_setAssociatedObject(owner,&DyyinPresentationPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DyyinPresentationRefreshPending(epoch);
}
void DyyinLiveIdentityPresentationRefresh(id owner, NSString *roomID, id session, BOOL guest) {
    if (!NSThread.isMainThread || !owner || !roomID.length || !session) return;

    DyyinLiveIdentityPresentationSuspend(owner);
    objc_setAssociatedObject(owner,&DyyinPresentationOwnerKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    objc_setAssociatedObject(owner,&DyyinPresentationPendingKey,@{@"room":roomID,@"session":session,
        @"guest":@(guest),@"deadline":@(NSDate.date.timeIntervalSince1970+10)},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DyyinLiveIdentityPresentationBind(owner,roomID,session,guest);
}
struct DyyinPresentationBlockLayout {
    void *isa; int flags, reserved; void (*invoke)(void *,...); void *descriptor;
};
static BOOL DyyinPresentationCallbackSignature(id callback,const char *arguments) {
    Class blockClass=NSClassFromString(@"NSBlock");
    if (!blockClass || ![callback isKindOfClass:blockClass]) return NO;
    struct DyyinPresentationBlockLayout *block=(__bridge void *)callback;
    if (!(block->flags & (1<<30)) || !block->descriptor) return NO;
    uint8_t *descriptor=(uint8_t *)block->descriptor+2*sizeof(unsigned long);
    if (block->flags & (1<<25)) descriptor+=2*sizeof(void *);
    const char *encoding=*(const char **)descriptor;
    if (!encoding) return NO;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:encoding];
        if (strcmp(sig.methodReturnType,"v") || sig.numberOfArguments!=strlen(arguments)+1) return NO;
        for (NSUInteger i=0;arguments[i];i++) {
            const char *type=DyyinPresentationType([sig getArgumentTypeAtIndex:i+1]);
            if (arguments[i]=='@') {
                if (type[0]!='@' || (type[1] && type[1]!='"')) return NO;
            } else if (type[0]!=arguments[i] || type[1]) return NO;
        }
        return YES;
    } @catch (__unused NSException *error) { return NO; }
}
static BOOL DyyinPresentationCallbackMatches(id callback) {
    return DyyinPresentationCallbackSignature(callback,"@@");
}
static NSString *DyyinPresentationFollowBlockReason(NSString *room) {

    if (![room isKindOfClass:NSString.class] || !room.length || !DyyinLiveIdentityHasRoom(room)) return nil;
    if (DyyinLiveIdentityGuestForRoom(room)) return @"游客身份不能关注或取消关注，请切换为账号身份";
    if (DyyinLiveIdentityBlocksAutomationForRoom(room)) return @"身份切换中，请稍后再试";
    return nil;
}
static NSError *DyyinPresentationFollowError(NSString *reason) {
    return [NSError errorWithDomain:@"dyyin.LiveIdentity" code:1 userInfo:@{NSLocalizedDescriptionKey:reason}];
}
static BOOL DyyinPresentationBlockFollowRequest(id request) {
    id path=DyyinPresentationGet(request,@"path");
    if (![path isKindOfClass:NSString.class]) return NO;
    NSString *route=[[NSURLComponents componentsWithString:path] path];
    if ([route hasSuffix:@"/"]) route=[route substringToIndex:route.length-1];
    if (![@[@"/user/relation/update",@"/webcast/user/relation/update",@"/aweme/v1/commit/follow/user"] containsObject:route]) return NO;
    id parameters=DyyinPresentationGet(request,@"parameters");
    NSString *room=DyyinGuestRequestRoomID(nil,parameters);
    if (!room.length && [parameters isKindOfClass:NSDictionary.class]) {
        id current=parameters[@"current_room_id"];
        if ([current isKindOfClass:NSString.class]) room=current;
        else if ([current isKindOfClass:NSNumber.class]) room=[current stringValue];
    }
    NSString *reason=DyyinPresentationFollowBlockReason(room);
    if (!reason) return NO;
    DyyinToast(reason);
    id callback=DyyinPresentationBlockGet(request,@"callback");
    if (DyyinPresentationCallbackMatches(callback)) ((void (^)(id,id))callback)(nil,DyyinPresentationFollowError(reason));
    return YES;
}
static void DyyinPresentationGuardRequest(id request) {
    id path=DyyinPresentationGet(request,@"path");
    if (![path isKindOfClass:NSString.class] || !DyyinGuestRelationEndpoint([path UTF8String])) return;
    NSString *room=DyyinGuestRequestRoomID(nil,DyyinPresentationGet(request,@"parameters"));
    (void)DyyinAccountScopeCurrentID();
    DyyinIdentityPresentationEpochV103 *epoch=DyyinPresentationRoomEpoch(room,YES);
    if (!epoch) return;
    id callback=DyyinPresentationBlockGet(request,@"callback");
    if (callback==objc_getAssociatedObject(request,&DyyinPresentationCallbackKey) ||
        !DyyinPresentationCallbackMatches(callback) || DyyinPresentationBlockGet(request,@"responseCallback") ||
        !DyyinPresentationCan(request,@"setCallback:","v",@[@"@?"])) return;
    void (^native)(id,id)=[callback copy];
    __block BOOL delivered=NO;
    NSObject *deliveryLock=[NSObject new];
    void (^guarded)(id,id)=[^(id response,id error) {
        @synchronized (deliveryLock) { if (delivered) return; delivered=YES; }
        dispatch_block_t apply=^{
            if (!DyyinPresentationValid(epoch)) return;

            DyyinLiveIdentityPerformForRoom(epoch.roomID,epoch.guest,^{
                native(response,error);
                if (!error) (void)DyyinPresentationReloadProfile(epoch);
            });
        };
        if (NSThread.isMainThread) apply(); else dispatch_async(dispatch_get_main_queue(),apply);
    } copy];
    ((void (*)(id,SEL,id))objc_msgSend)(request,NSSelectorFromString(@"setCallback:"),guarded);
    objc_setAssociatedObject(request,&DyyinPresentationCallbackKey,guarded,OBJC_ASSOCIATION_COPY_NONATOMIC);
}
static BOOL DyyinPresentationGuestFollowStatus(id viewModel, long long *status) {
    id service=DyyinPresentationGet(viewModel,@"room");
    NSString *room=DyyinLiveContextRoomID(service);
    DyyinIdentityPresentationEpochV103 *epoch=DyyinPresentationRoomEpoch(room,NO);
    if (!epoch.bound || (!epoch.guest && !epoch.ownerLoaded) || epoch.service!=service || !DyyinPresentationValid(epoch)) return NO;
    if (epoch.guest) { *status=0; return YES; }
    id info=DyyinPresentationGet(DyyinPresentationGet(service,@"owner"),@"followInfo");
    if (!DyyinPresentationCan(info,@"followStatus","q",@[])) return NO;
    *status=((long long (*)(id,SEL))objc_msgSend)(info,NSSelectorFromString(@"followStatus"));
    return YES;
}
void DyyinInstallLiveIdentityPresentationHooks(void) {
    if (!DyyinPresentationInstalled) DyyinPresentationInstalled=[NSMutableSet new];
    Class cls=NSClassFromString(@"HTSLiveApi");
    for (NSString *name in @[@"get:",@"post:"]) {
        if ([DyyinPresentationInstalled containsObject:name]) continue;
        SEL sel=NSSelectorFromString(name); Method method=class_getInstanceMethod(cls,sel);
        if (!method) continue;
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (sig.numberOfArguments!=3 || strcmp(sig.methodReturnType,"@") || strcmp([sig getArgumentTypeAtIndex:2],"@")) continue;
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^id(id api,id request) {
            if ([name isEqual:@"post:"] && DyyinPresentationBlockFollowRequest(request)) return nil;
            DyyinPresentationGuardRequest(request);
            return ((id (*)(id,SEL,id))original)(api,sel,request);
        });
        BOOL installed=DyyinHook(cls,sel,replacement,&original);
        if (installed) [DyyinPresentationInstalled addObject:name]; else imp_removeBlock(replacement);
        DyyinRecordHook([@"LiveIdentity.Relations." stringByAppendingString:name],installed);
    }
    NSString *followKey=@"IESLiveRoomProfileOperationViewModel.currentFollowStatus";
    cls=NSClassFromString(@"IESLiveRoomProfileOperationViewModel");
    SEL selector=NSSelectorFromString(@"currentFollowStatus");
    Method method=class_getInstanceMethod(cls,selector);
    if (![DyyinPresentationInstalled containsObject:followKey] && method) {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (sig.numberOfArguments==2 && !strcmp(sig.methodReturnType,"q")) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^long long(id model) {
                long long status=0;

                if (DyyinPresentationGuestFollowStatus(model,&status)) return status;
                return ((long long (*)(id,SEL))original)(model,selector);
            });
            BOOL installed=DyyinHook(cls,selector,replacement,&original);
            if (installed) [DyyinPresentationInstalled addObject:followKey]; else imp_removeBlock(replacement);
            DyyinRecordHook([@"LiveIdentity.Relations." stringByAppendingString:followKey],installed);
        }
    }

    NSString *clickKey=@"IESLiveRoomProfileOperationViewModel.didClickFollowButtonWithBeforeAction:complete:";
    cls=NSClassFromString(@"IESLiveRoomProfileOperationViewModel");
    SEL click=NSSelectorFromString(@"didClickFollowButtonWithBeforeAction:complete:");
    method=class_getInstanceMethod(cls,click);
    if (![DyyinPresentationInstalled containsObject:clickKey] && method) {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (sig.numberOfArguments==4 && !strcmp(sig.methodReturnType,"v") &&
            !strcmp([sig getArgumentTypeAtIndex:2],"@?") && !strcmp([sig getArgumentTypeAtIndex:3],"@?")) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id model,id before,id complete) {
                NSString *reason=DyyinPresentationFollowBlockReason(DyyinLiveContextRoomID(DyyinPresentationGet(model,@"room")));
                if (reason) { DyyinToast(reason); return; }
                ((void (*)(id,SEL,id,id))original)(model,click,before,complete);
            });
            BOOL installed=DyyinHook(cls,click,replacement,&original);
            if (installed) [DyyinPresentationInstalled addObject:clickKey]; else imp_removeBlock(replacement);
            DyyinRecordHook([@"LiveIdentity.Relations." stringByAppendingString:clickKey],installed);
        }
    }

    NSString *writeKey=@"HTSLiveUserAPI.changeFollowStatusToUser";
    cls=NSClassFromString(@"HTSLiveUserAPI");
    SEL write=NSSelectorFromString(@"changeFollowStatusToUser:secToUser:roomID:isFollow:secAnchorID:anchorID:extraParams:completion:");
    method=class_getInstanceMethod(cls,write);
    if (![DyyinPresentationInstalled containsObject:writeKey] && method) {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        BOOL compatible=sig.numberOfArguments==10 && !strcmp(sig.methodReturnType,"v");
        for (NSUInteger i=2;compatible && i<10;i++) {
            const char *type=[sig getArgumentTypeAtIndex:i];
            compatible=i==5 ? (!strcmp(type,"B") || !strcmp(type,"c")) : !strcmp(type,i==9 ? "@?" : "@");
        }
        if (compatible) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id api,id user,id secUser,id room,BOOL follow,id secAnchor,id anchor,id extra,id callback) {
                NSString *reason=DyyinPresentationFollowBlockReason(room);
                if (reason) {
                    DyyinToast(reason);
                    if (DyyinPresentationCallbackSignature(callback,"q@@"))
                        ((void (^)(long long,NSError *,NSString *))callback)(-1,DyyinPresentationFollowError(reason),nil);
                    return;
                }
                ((void (*)(id,SEL,id,id,id,BOOL,id,id,id,id))original)(api,write,user,secUser,room,follow,secAnchor,anchor,extra,callback);
            });
            BOOL installed=DyyinHook(cls,write,replacement,&original);
            if (installed) [DyyinPresentationInstalled addObject:writeKey]; else imp_removeBlock(replacement);
            DyyinRecordHook([@"LiveIdentity.Relations." stringByAppendingString:writeKey],installed);
        }
    }

}
