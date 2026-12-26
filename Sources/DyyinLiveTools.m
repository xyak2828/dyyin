// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLivePoints.h"
#import "DyyinCore.h"
#import "DyyinLiveTools.h"
#import "DyyinDrawDismiss.h"
#import "DyyinLiveLike.h"
#import "DyyinLamp.h"
#import "DyyinLiveAnalysis.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinSeatAudience.h"
#import "DyyinLiveRoomRoute.h"
#import "DyyinLiveToolsPolicy.h"
#import "DyyinLiveToolsPresets.h"
#import "DyyinLiveToolsEditor.h"
#import "DyyinLiveGuest.h"
#import "DyyinLiveIdentity.h"
#import "DyyinLiveOverlays.h"
#import "DyyinLiveFloatingButton.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import <string.h>
#import <stdatomic.h>

static char DyyinLiveToolsStateKey;
static char DyyinLiveToolsFragmentRoomKey;
static NSHashTable *DyyinLiveToolsStates;
static NSHashTable *DyyinLiveToolsFragments;
static NSMutableSet<NSString *> *DyyinLiveToolsInstalledHooks;
static CFTimeInterval DyyinLiveToolsLastAuthFeedback;
static atomic_bool DyyinLiveToolsRoomOpen;

static IMP DyyinLiveToolsOriginalRequestIsLogin;
static IMP DyyinLiveToolsOriginalBuildRequestParams;
static IMP DyyinLiveToolsOriginalBuildPreloadRequestParams;
static IMP DyyinLiveToolsOriginalHTSEnterWithLogin;
static IMP DyyinLiveToolsOriginalHTSEnterWithRequest;
static IMP DyyinLiveToolsOriginalHTSEnterPreload;
static IMP DyyinLiveToolsOriginalIESLiveEnter;
static IMP DyyinLiveToolsOriginalIESLiveEnterPreload;
static IMP DyyinLiveToolsOriginalIESLiveEnterPrivate;

static IMP DyyinLiveToolsOriginalSendComment;
static IMP DyyinLiveToolsOriginalSendBarrage;
static IMP DyyinLiveToolsOriginalSendBarrageTrack;
static IMP DyyinLiveToolsOriginalSendCommentWithTrack;
static IMP DyyinLiveToolsOriginalSendCommentWithContext;
static IMP DyyinLiveToolsOriginalSendBarrageWithContext;

static IMP DyyinLiveToolsOriginalModuleSendGift;
static IMP DyyinLiveToolsOriginalModuleAdapterSendGift;
static IMP DyyinLiveToolsOriginalGiftSend0;
static IMP DyyinLiveToolsOriginalGiftSend1;
static IMP DyyinLiveToolsOriginalGiftSend2;
static IMP DyyinLiveToolsOriginalGiftSend3;
static IMP DyyinLiveToolsOriginalGiftSend4;
static IMP DyyinLiveToolsOriginalGiftStoreSend;
static IMP DyyinLiveToolsOriginalGiftStoreSendConfig;

static IMP DyyinLiveToolsOriginalLiveLogin0;
static IMP DyyinLiveToolsOriginalLiveLogin1;
static IMP DyyinLiveToolsOriginalLiveLogin2;
static IMP DyyinLiveToolsOriginalLiveLogin3;
static IMP DyyinLiveToolsOriginalUserLogin0;
static IMP DyyinLiveToolsOriginalUserLogin1;
static IMP DyyinLiveToolsOriginalUserLogin2;
static IMP DyyinLiveToolsOriginalUserLogin3;

static void DyyinLiveToolsMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

BOOL DyyinLiveToolsStealthActive(void) {
    return DyyinLiveIdentityGuestForRoom(nil);
}

BOOL DyyinLiveToolsGuardAuthenticatedAction(__unused NSString *action) {
    if (!DyyinLiveIdentityBlocksAutomation() && (!DyyinLiveToolsStealthActive() || !DyyinLiveToolsHasOpenRoom())) return NO;
    DyyinLiveToolsMain(^{
        CFTimeInterval now = CACurrentMediaTime();
        if (now - DyyinLiveToolsLastAuthFeedback < .45) return;
        DyyinLiveToolsLastAuthFeedback = now;
        DyyinShowToast(@"liveTools", DyyinLiveIdentityBlocksAutomation() ? @"直播身份尚未确认，互动操作已暂停" : @"当前为游客身份，暂不支持此操作", NO, NO);
        UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [feedback prepare];
        [feedback impactOccurred];
    });
    return YES;
}

static NSString *DyyinLiveToolsRoomID(id object, __unused NSUInteger depth) {
    return DyyinLiveContextRoomID(object);
}

static BOOL DyyinLiveToolsValidSignature(Class cls, SEL selector, const char *result, const char *arguments) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char buffer[32] = {0};
    method_getReturnType(method, buffer, sizeof(buffer));
    if (!strchr(result, buffer[0])) return NO;
    for (NSUInteger index = 0; index < strlen(arguments); index++) {
        method_getArgumentType(method, (unsigned int)index + 2, buffer, sizeof(buffer));
        char actual = buffer[0], expected = arguments[index];
        if (expected == 'B') {
            if (actual != 'B' && actual != 'c') return NO;
        } else if (expected == 'Q') {
            if (actual != 'Q' && actual != 'q') return NO;
        } else if (actual != expected) return NO;
    }
    return YES;
}

static BOOL DyyinLiveToolsCanCall(id object, SEL selector, const char *result, const char *arguments) {
    if (!object || !DyyinLiveToolsValidSignature(object_getClass(object), selector, result, arguments)) return NO;
    return YES;
}

static id DyyinLiveToolsGuestParams(id params) {
    if (![params isKindOfClass:NSDictionary.class]) return params;
    NSString *room=DyyinLiveToolsRoomID(params,0);
    BOOL guest=DyyinLiveIdentityGuestForRoom(room);
    BOOL account=!guest && DyyinLiveIdentityHasRoom(room) && DyyinCurrentAccountID().length;
    if (!guest && !account) return params;
    NSMutableDictionary *copy = [params mutableCopy];
    copy[@"is_login"] = @(!guest);
    if (copy[@"isLogin"] != nil) copy[@"isLogin"] = @(!guest);
    return copy;
}

static BOOL DyyinLiveToolsRequestIsLogin(id self, SEL cmd) {
    NSString *room=DyyinLiveToolsRoomID(self,0);
    if (DyyinLiveIdentityGuestForRoom(room)) return NO;
    if (DyyinLiveIdentityHasRoom(room) && DyyinCurrentAccountID().length) return YES;
    return ((BOOL (*)(id, SEL))DyyinLiveToolsOriginalRequestIsLogin)(self, cmd);
}

static id DyyinLiveToolsBuildRequestParams(id self, SEL cmd) {
    id params = ((id (*)(id, SEL))DyyinLiveToolsOriginalBuildRequestParams)(self, cmd);
    return DyyinLiveToolsGuestParams(params);
}

static id DyyinLiveToolsBuildPreloadRequestParams(id self, SEL cmd) {
    id params = ((id (*)(id, SEL))DyyinLiveToolsOriginalBuildPreloadRequestParams)(self, cmd);
    return DyyinLiveToolsGuestParams(params);
}

static void DyyinLiveToolsHTSEnterWithLogin(id self, SEL cmd, BOOL login, id room, id source, id finish) {
    NSString *roomID=DyyinLiveToolsRoomID(room,0);
    BOOL guest=DyyinLiveIdentityGuestForRoom(roomID);
    BOOL effectiveLogin=guest ? NO : (DyyinLiveIdentityHasRoom(roomID) && DyyinCurrentAccountID().length ? YES : login);
    ((void (*)(id, SEL, BOOL, id, id, id))DyyinLiveToolsOriginalHTSEnterWithLogin)(self, cmd,
        effectiveLogin, room, source, finish);
}

static void DyyinLiveToolsHTSEnterWithRequest(id self, SEL cmd, id request, id finish) {
    ((void (*)(id, SEL, id, id))DyyinLiveToolsOriginalHTSEnterWithRequest)(self, cmd, request, finish);
}

static void DyyinLiveToolsHTSEnterPreload(id self, SEL cmd, id request, id finish) {
    ((void (*)(id, SEL, id, id))DyyinLiveToolsOriginalHTSEnterPreload)(self, cmd, request, finish);
}

static void DyyinLiveToolsIESLiveEnter(id self, SEL cmd, id request, id finish) {
    ((void (*)(id, SEL, id, id))DyyinLiveToolsOriginalIESLiveEnter)(self, cmd, request, finish);
}

static void DyyinLiveToolsIESLiveEnterPreload(id self, SEL cmd, id request, id finish) {
    ((void (*)(id, SEL, id, id))DyyinLiveToolsOriginalIESLiveEnterPreload)(self, cmd, request, finish);
}

static void DyyinLiveToolsIESLiveEnterPrivate(id self, SEL cmd, id request, BOOL preload, id finish) {
    ((void (*)(id, SEL, id, BOOL, id))DyyinLiveToolsOriginalIESLiveEnterPrivate)(self, cmd, request, preload, finish);
}

static BOOL DyyinLiveToolsFragmentCanSend(id fragment) {
    if (!fragment) return NO;
    if (DyyinLiveToolsCanCall(fragment, NSSelectorFromString(@"sendComment:commentContext:completion:"), "v", "@@@") ||
        DyyinLiveToolsCanCall(fragment, NSSelectorFromString(@"sendBarrage:commentContext:completion:"), "v", "@@@")) return YES;
    id store = DyyinRead(fragment, @"store");
    return DyyinLiveToolsCanCall(store, NSSelectorFromString(@"sendCommentWithCommentContext:completion:"), "v", "@@");
}

static void DyyinLiveToolsSendComment(id self, SEL cmd, id text, id context, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"评论")) return;
    ((void (*)(id, SEL, id, id, id))DyyinLiveToolsOriginalSendComment)(self, cmd, text, context, completion);
}

static void DyyinLiveToolsSendBarrage(id self, SEL cmd, id text, id context, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"弹幕")) return;
    ((void (*)(id, SEL, id, id, id))DyyinLiveToolsOriginalSendBarrage)(self, cmd, text, context, completion);
}

static void DyyinLiveToolsSendBarrageTrack(id self, SEL cmd, id text, id track, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"弹幕")) return;
    ((void (*)(id, SEL, id, id, id))DyyinLiveToolsOriginalSendBarrageTrack)(self, cmd, text, track, completion);
}

static void DyyinLiveToolsSendCommentWithTrack(id self, SEL cmd, id text, long long enterSource,
                                               id requestSource, id trackParams, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"评论")) return;
    ((void (*)(id, SEL, id, long long, id, id, id))DyyinLiveToolsOriginalSendCommentWithTrack)(self, cmd,
        text, enterSource, requestSource, trackParams, completion);
}

static void DyyinLiveToolsSendCommentWithContext(id self, SEL cmd, id context, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"评论")) return;
    ((void (*)(id, SEL, id, id))DyyinLiveToolsOriginalSendCommentWithContext)(self, cmd, context, completion);
}

static void DyyinLiveToolsSendBarrageWithContext(id self, SEL cmd, id context, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"弹幕")) return;
    ((void (*)(id, SEL, id, id))DyyinLiveToolsOriginalSendBarrageWithContext)(self, cmd, context, completion);
}

static void DyyinLiveToolsModuleSendGift(id self, SEL cmd, id params, long long diamondCount, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, long long, id))DyyinLiveToolsOriginalModuleSendGift)(self, cmd, params, diamondCount, completion);
}

static void DyyinLiveToolsModuleAdapterSendGift(id self, SEL cmd, id params, long long diamondCount, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, long long, id))DyyinLiveToolsOriginalModuleAdapterSendGift)(self, cmd,
        params, diamondCount, completion);
}

static void DyyinLiveToolsGiftSend0(id self, SEL cmd, id gift) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id))DyyinLiveToolsOriginalGiftSend0)(self, cmd, gift);
}

static void DyyinLiveToolsGiftSend1(id self, SEL cmd, id gift, unsigned long long count) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, unsigned long long))DyyinLiveToolsOriginalGiftSend1)(self, cmd, gift, count);
}

static void DyyinLiveToolsGiftSend2(id self, SEL cmd, id gift, unsigned long long count, id extraTrack) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, unsigned long long, id))DyyinLiveToolsOriginalGiftSend2)(self, cmd,
        gift, count, extraTrack);
}

static void DyyinLiveToolsGiftSend3(id self, SEL cmd, id gift, unsigned long long count, id toUser, id extraTrack) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, unsigned long long, id, id))DyyinLiveToolsOriginalGiftSend3)(self, cmd,
        gift, count, toUser, extraTrack);
}

static void DyyinLiveToolsGiftSend4(id self, SEL cmd, id gift, unsigned long long count, id toUser, id params,
                                    id extraTrack, id success, id error) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, unsigned long long, id, id, id, id, id))DyyinLiveToolsOriginalGiftSend4)(self, cmd,
        gift, count, toUser, params, extraTrack, success, error);
}

static void DyyinLiveToolsGiftStoreSend(id self, SEL cmd, id gift, unsigned long long count, id toUser, id params,
                                        id extraTrack, id success, id error) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, unsigned long long, id, id, id, id, id))DyyinLiveToolsOriginalGiftStoreSend)(self, cmd,
        gift, count, toUser, params, extraTrack, success, error);
}

static void DyyinLiveToolsGiftStoreSendConfig(id self, SEL cmd, id gift, id config, long long count,
                                              long long sendType, unsigned long long sendScene, id traceTool,
                                              id extraParams, id callback) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, id, long long, long long, unsigned long long, id, id, id))DyyinLiveToolsOriginalGiftStoreSendConfig)(self,
        cmd, gift, config, count, sendType, sendScene, traceTool, extraParams, callback);
}

static void DyyinLiveToolsLiveLogin0(id self, SEL cmd, id userInfo) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id))DyyinLiveToolsOriginalLiveLogin0)(self, cmd, userInfo);
}

static void DyyinLiveToolsLiveLogin1(id self, SEL cmd, id userInfo, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, id))DyyinLiveToolsOriginalLiveLogin1)(self, cmd, userInfo, completion);
}

static void DyyinLiveToolsLiveLogin2(id self, SEL cmd, id userInfo, BOOL fifa, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, BOOL, id))DyyinLiveToolsOriginalLiveLogin2)(self, cmd, userInfo, fifa, completion);
}

static void DyyinLiveToolsLiveLogin3(id self, SEL cmd, id userInfo, id themeID, id loginDesc, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, id, id, id))DyyinLiveToolsOriginalLiveLogin3)(self, cmd,
        userInfo, themeID, loginDesc, completion);
}

static void DyyinLiveToolsUserLogin0(id self, SEL cmd, id userInfo) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id))DyyinLiveToolsOriginalUserLogin0)(self, cmd, userInfo);
}

static void DyyinLiveToolsUserLogin1(id self, SEL cmd, id userInfo, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, id))DyyinLiveToolsOriginalUserLogin1)(self, cmd, userInfo, completion);
}

static void DyyinLiveToolsUserLogin2(id self, SEL cmd, id userInfo, BOOL fifa, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, BOOL, id))DyyinLiveToolsOriginalUserLogin2)(self, cmd, userInfo, fifa, completion);
}

static void DyyinLiveToolsUserLogin3(id self, SEL cmd, id userInfo, id themeID, id loginDesc, id completion) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, id, id, id))DyyinLiveToolsOriginalUserLogin3)(self, cmd,
        userInfo, themeID, loginDesc, completion);
}

static void DyyinLiveToolsSetContextValue(id context, NSString *key, id value) {
    if (context && value) DyyinWrite(context, key, value);
}

static id DyyinLiveToolsCommentContext(NSString *text) {
    Class contextClass = NSClassFromString(@"IESLiveCommentContext");
    SEL initializer = NSSelectorFromString(@"initWithState:enterSource:type:");
    Method method = class_getInstanceMethod(contextClass, initializer);
    if (!contextClass || !method || method_getNumberOfArguments(method) != 5) return nil;
    id context = ((id (*)(id, SEL, long long, long long, long long))objc_msgSend)(
        [contextClass alloc], initializer, 0, 0, 0);
    if (!context) return nil;
    DyyinLiveToolsSetContextValue(context, @"plainText", text);
    DyyinLiveToolsSetContextValue(context, @"displayedText", [[NSAttributedString alloc] initWithString:text]);
    DyyinLiveToolsSetContextValue(context, @"currentState", @1);
    DyyinLiveToolsSetContextValue(context, @"publicScreenID", @(-1));
    DyyinLiveToolsSetContextValue(context, @"publicScreenType", @0);
    DyyinLiveToolsSetContextValue(context, @"requestSource", @"DyyinLiveTools");
    return context;
}

static BOOL DyyinLiveToolsSendText(id fragment, NSString *text) {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"弹幕")) return NO;
    if (!fragment || !text.length) return NO;
    id context = DyyinLiveToolsCommentContext(text);
    if (!context) return NO;
    SEL sendComment = NSSelectorFromString(@"sendComment:commentContext:completion:");
    if (DyyinLiveToolsCanCall(fragment, sendComment, "v", "@@@")) {
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(fragment, sendComment, text, context, nil);
        return YES;
    }
    SEL sendBarrage = NSSelectorFromString(@"sendBarrage:commentContext:completion:");
    if (DyyinLiveToolsCanCall(fragment, sendBarrage, "v", "@@@")) {
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(fragment, sendBarrage, text, context, nil);
        return YES;
    }
    id store = DyyinRead(fragment, @"store");
    SEL sendStore = NSSelectorFromString(@"sendCommentWithCommentContext:completion:");
    if (DyyinLiveToolsCanCall(store, sendStore, "v", "@@")) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(store, sendStore, context, nil);
        return YES;
    }
    return NO;
}

static void DyyinLiveToolsRegisterFragment(id fragment, id room) {
    if (!fragment || !DyyinLiveToolsFragments) return;
    [DyyinLiveToolsFragments addObject:fragment];
    NSString *roomID = DyyinLiveToolsRoomID(room, 0);
    if (!roomID.length) roomID = DyyinLiveToolsRoomID(fragment, 0);
    objc_setAssociatedObject(fragment, &DyyinLiveToolsFragmentRoomKey, roomID, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static id DyyinLiveToolsFragmentForRoom(NSString *roomID) {
    if (!roomID.length) return nil;
    for (id fragment in DyyinLiveToolsFragments.allObjects.reverseObjectEnumerator) {
        if (!DyyinLiveToolsFragmentCanSend(fragment)) continue;
        NSString *fragmentRoom = DyyinLiveToolsRoomID(fragment, 0);
        if (!fragmentRoom.length) continue;
        NSString *boundRoom = objc_getAssociatedObject(fragment, &DyyinLiveToolsFragmentRoomKey);
        if (boundRoom.length && ![boundRoom isEqualToString:fragmentRoom]) continue;
        if ([roomID isEqualToString:fragmentRoom]) return fragment;
    }
    return nil;
}

static BOOL DyyinLiveToolsThreeFingerGesture(UIGestureRecognizer *gesture) {
    if ([gesture isKindOfClass:UITapGestureRecognizer.class]) return ((UITapGestureRecognizer *)gesture).numberOfTouchesRequired>=3;
    if ([gesture isKindOfClass:UILongPressGestureRecognizer.class]) return ((UILongPressGestureRecognizer *)gesture).numberOfTouchesRequired>=3;
    if ([gesture isKindOfClass:UIPanGestureRecognizer.class]) return ((UIPanGestureRecognizer *)gesture).minimumNumberOfTouches>=3;
    return gesture.numberOfTouches>=3;
}
@interface DyyinLiveToolsLongPressV103 : UILongPressGestureRecognizer
@property(nonatomic,strong) NSMutableSet<UITouch *> *contacts;
@end
@implementation DyyinLiveToolsLongPressV103
- (void)reset { [super reset]; [self.contacts removeAllObjects]; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.contacts) self.contacts=[NSMutableSet new];
    [self.contacts unionSet:touches];
    if (self.contacts.count>2) {
        self.state=self.state==UIGestureRecognizerStatePossible ? UIGestureRecognizerStateFailed : UIGestureRecognizerStateCancelled;
        return;
    }
    [super touchesBegan:touches withEvent:event];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self.contacts minusSet:touches]; [super touchesEnded:touches withEvent:event];
}
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other {
    return !DyyinLiveToolsThreeFingerGesture(other) && [super canPreventGestureRecognizer:other];
}
@end

@interface DyyinLiveToolsStateV103 : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, copy) NSString *guestNoticeRoomID;
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, strong) UILongPressGestureRecognizer *gesture;
@property(nonatomic, strong) DyyinLiveFloatingButtonV103 *entryButton;
@property(nonatomic, weak) DyyinLiveToolsEditorControllerV103 *editor;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) NSTimer *roomRefreshTimer;
@property(nonatomic) BOOL guestNoticePending;
@property(nonatomic) BOOL refreshingRoom;
@property(nonatomic) CFTimeInterval lastRoomRefresh;
@property(nonatomic) CGSize lastRoomSize;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic, copy) NSString *preservedIdentityRoomID;
@property(nonatomic, copy) NSString *accountID;
@property(nonatomic, copy) NSString *scheduleText;
@property(nonatomic, copy) NSArray<NSString *> *schedulePresets;
@property(nonatomic) DyyinLiveSendMode sendMode;
@property(nonatomic) NSUInteger scheduleIndex;
@property(nonatomic) NSTimeInterval scheduleInterval;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger sentCount;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL scheduleActive;
@property(nonatomic) BOOL gestureArmed;
@property(nonatomic) BOOL editorPending;
@property(nonatomic) BOOL preserveIdentityOnDeactivate;
- (void)temporarilyDisappear;
- (instancetype)initWithOwner:(UIViewController *)owner;
- (void)activate;
- (void)enterRoom:(id)room;
- (void)deactivate;
- (void)leaveRoom;
- (void)closeRoomKeepingIdentity;
- (void)refresh;
- (void)openEditor;
- (void)startScheduleWithText:(NSString *)text interval:(NSTimeInterval)interval;
- (void)sendScheduledText;
- (NSString *)intervalText:(NSTimeInterval)interval;
- (void)stopSchedule;
@end

@implementation DyyinLiveToolsStateV103

- (instancetype)initWithOwner:(UIViewController *)owner {
    if ((self = [super init])) {
        _owner = owner;
        _scheduleText = DyyinString(@"liveTools.text");
        _scheduleInterval = DyyinLiveToolsInterval(DyyinNumber(@"liveTools.interval"));
    }
    return self;
}

- (void)dealloc {
    [self.roomRefreshTimer invalidate];
    [self stopSchedule];
    [self.gesture.view removeGestureRecognizer:self.gesture];
    [self.entryButton removeFromSuperview];
}

- (void)activate {
    self.active = YES;
    if (!self.roomRefreshTimer) {
        __weak typeof(self) weakSelf=self;
        self.roomRefreshTimer=[NSTimer timerWithTimeInterval:.4 repeats:YES block:^(__unused NSTimer *timer) { [weakSelf refresh]; }];
        [NSRunLoop.mainRunLoop addTimer:self.roomRefreshTimer forMode:NSRunLoopCommonModes];
    }
    if (!self.accountID.length) self.accountID = DyyinCurrentAccountID();
    if (!self.roomID.length) self.roomID = DyyinLiveToolsRoomID(self.owner, 0);
    if (self.preservedIdentityRoomID.length && self.roomID.length && ![self.preservedIdentityRoomID isEqualToString:self.roomID]) {
        DyyinLiveIdentityDeactivate(self.owner);
        self.preservedIdentityRoomID=nil;
    } else if ([self.preservedIdentityRoomID isEqualToString:self.roomID]) {
        self.preservedIdentityRoomID=nil;
    }
    [self refresh];
}

- (void)enterRoom:(id)room {
    NSString *roomID = DyyinLiveToolsRoomID(room, 0) ?: DyyinLiveToolsRoomID(self.owner, 0);
    if (self.preservedIdentityRoomID.length && roomID.length && ![self.preservedIdentityRoomID isEqualToString:roomID]) {
        DyyinLiveIdentityDeactivate(self.owner);
        self.preservedIdentityRoomID=nil;
    } else if ([self.preservedIdentityRoomID isEqualToString:roomID]) {
        self.preservedIdentityRoomID=nil;
    }
    if (roomID.length && self.roomID.length && ![roomID isEqualToString:self.roomID]) [self deactivate];
    if (roomID.length) self.roomID = roomID;
    self.accountID = DyyinCurrentAccountID();
    [self activate];
}

- (void)deactivate {
    if (!self.active && !self.roomID.length) return;
    NSString *endingRoom=self.roomID;
    self.editorPending = NO;
    self.gestureArmed = NO;
    self.active = NO;
    [self.roomRefreshTimer invalidate]; self.roomRefreshTimer=nil;
    self.guestNoticePending=NO;
    DyyinLiveToolsHasOpenRoom();
    if (self.preserveIdentityOnDeactivate) {
        if (endingRoom.length) self.preservedIdentityRoomID=endingRoom;
        DyyinLiveIdentityDeactivateTemporarily(self.owner);
    } else {
        DyyinLiveIdentityDeactivate(self.owner);
        self.preservedIdentityRoomID=nil;
    }
    self.preserveIdentityOnDeactivate=NO;
    [self stopSchedule];
    DyyinLampDeactivate(self.owner);
    DyyinLiveAnalysisDeactivate(self.owner);
    DyyinSeatAudienceStop(self.owner);
    DyyinLiveOverlaysDeactivate(self.owner);
    [self.gesture.view removeGestureRecognizer:self.gesture];
    self.gesture = nil;
    [self.entryButton removeFromSuperview]; self.entryButton=nil;
    self.roomID = nil;
    self.guestNoticeRoomID = nil;
    self.accountID = nil;
    self.editor.startAction = nil;
    self.editor.stopAction = nil;
    if (self.editor.presentingViewController) [self.editor dismissViewControllerAnimated:NO completion:nil];
}

- (void)leaveRoom {
    DyyinLivePointsUnbind(self.owner);
    self.preserveIdentityOnDeactivate=NO;
    [self deactivate];
    DyyinLiveIdentityDeactivate(self.owner);
    self.preservedIdentityRoomID=nil;
}

- (void)closeRoomKeepingIdentity {
    DyyinLivePointsUnbind(self.owner);
    self.preserveIdentityOnDeactivate=YES;
    [self deactivate];
}

- (void)temporarilyDisappear {
    // 展示自己的编辑器不等于退房；真实退房由专用回调处理。
    if (!self.active) return;

    if (!self.owner.isBeingDismissed && !self.owner.isMovingFromParentViewController &&
        DyyinLiveAssistantPanelIsPresented(self.owner)) return;
    if (DyyinLiveToolsKeepEditor(self.editorPending, self.editor.presentingViewController != nil,
                                self.owner.isBeingDismissed || self.owner.isMovingFromParentViewController)) return;
    [self stopSchedule];
    DyyinLiveIdentityPause(self.owner);

    self.preserveIdentityOnDeactivate=YES;
    [self deactivate];
}

- (void)refreshAfterLayout {

    if (!CGSizeEqualToSize(self.lastRoomSize,self.owner.viewIfLoaded.bounds.size) ||
        CACurrentMediaTime()-self.lastRoomRefresh>=.25) [self refresh];
}
- (void)refresh {
    if (self.refreshingRoom) return;
    self.refreshingRoom=YES;
    self.lastRoomRefresh=CACurrentMediaTime();
    self.lastRoomSize=self.owner.viewIfLoaded.bounds.size;
    @try { [self refreshRoom]; } @finally { self.refreshingRoom=NO; }
}
- (void)refreshRoom {
    if (self.active) {
        NSString *room=DyyinLiveContextRoomID(self.owner);
        if (room.length && ![room isEqualToString:self.roomID]) {
            if (self.roomID.length) { [self deactivate]; [self activate]; return; }
            if (self.preservedIdentityRoomID.length) {
                if (![self.preservedIdentityRoomID isEqualToString:room])
                    DyyinLiveIdentityDeactivate(self.owner);
                self.preservedIdentityRoomID=nil;
            }
            self.roomID=room;
        }
    }
    DyyinLiveToolsHasOpenRoom();
    if (self.active && self.roomID.length) DyyinLiveOverlaysRefresh(self.owner,self.roomID);
    DyyinLiveAnalysisRefresh(self.owner,self.active ? self.roomID : nil);
    DyyinSeatAudienceRefresh(self.owner, self.active ? self.roomID : nil);
    if (self.active) DyyinCheckDrawResults(self.owner,self.roomID);
    if (self.active && self.roomID.length) DyyinLiveIdentityRefresh(self.owner,self.roomID);
    DyyinLampRefresh(self.owner,self.active ? self.roomID : nil);
    if (!DyyinLiveToolsStealthActive() && !DyyinLiveIdentityBlocksAutomation()) self.guestNoticeRoomID=nil;
    if (DyyinLiveIdentityGuestForRoom(self.roomID) && !DyyinLiveIdentityBlocksAutomation() &&
        DyyinLiveToolsOwnerIsCurrent(self.owner,self.roomID) && DyyinLiveIdentityHasRoom(self.roomID) &&
        !self.guestNoticePending && ![self.guestNoticeRoomID isEqualToString:self.roomID]) {
        self.guestNoticePending=YES;
        NSString *room=[self.roomID copy]; __weak typeof(self) weakSelf=self;
        DyyinShowToastInWindow(@"liveGuestEntry",@"已以游客身份进入 · 评论、送礼、福袋和红包等互动暂不可用",
            self.owner.viewIfLoaded.window,^BOOL {
                DyyinLiveToolsStateV103 *state=weakSelf;
                BOOL valid=state && [room isEqualToString:state.roomID] && DyyinLiveToolsOwnerIsCurrent(state.owner,room) &&
                    DyyinLiveIdentityGuestForRoom(room) && !DyyinLiveIdentityBlocksAutomation();
                if (!valid) state.guestNoticePending=NO;
                return valid;
            },^{ weakSelf.guestNoticeRoomID=room; weakSelf.guestNoticePending=NO; });
    }
    if (DyyinLiveIdentityAutomaticActionsPaused() || !self.active || !DyyinBool(@"liveTools.scheduler")) {
        [self stopSchedule];
        [self.gesture.view removeGestureRecognizer:self.gesture];
        self.gesture = nil;
        [self.entryButton removeFromSuperview]; self.entryButton=nil;
        self.editorPending = NO;
        self.gestureArmed = NO;
        self.editor.startAction = nil;
        self.editor.stopAction = nil;
        if (self.editor.presentingViewController) [self.editor dismissViewControllerAnimated:NO completion:nil];
        return;
    }
    UIView *root = self.owner.viewIfLoaded;
    if (!root.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { self.entryButton.hidden=YES; return; }
    if (!DyyinBool(@"liveTools.longPressEntry")) {
        [self.gesture.view removeGestureRecognizer:self.gesture]; self.gesture=nil; self.gestureArmed=NO;
    } else if (!self.gesture || self.gesture.view != root) {
        [self.gesture.view removeGestureRecognizer:self.gesture];
        self.gesture = [[DyyinLiveToolsLongPressV103 alloc] initWithTarget:self action:@selector(handleGesture:)];
        self.gesture.minimumPressDuration = .65;
        self.gesture.numberOfTouchesRequired = 2;
        self.gesture.cancelsTouchesInView = YES;
        self.gesture.allowableMovement = 18;
        self.gesture.delegate = self;
        self.gesture.accessibilityLabel = @"双指长按打开定时弹幕";
        [root addGestureRecognizer:self.gesture];
    }
    if (DyyinBool(@"liveTools.floatingEntry")) {
        if (!self.entryButton) {
            self.entryButton=[[DyyinLiveFloatingButtonV103 alloc] initWithFrame:CGRectZero];
            self.entryButton.positionKey=@"liveTools.schedulerPosition";
            self.entryButton.defaultPosition=CGPointMake(0,.45);
            self.entryButton.symbol.image=[UIImage systemImageNamed:@"clock.badge.checkmark"];
            self.entryButton.accessibilityLabel=@"直播定时弹幕";
            [self.entryButton addTarget:self action:@selector(openEditor) forControlEvents:UIControlEventTouchUpInside];
        }
        if (self.entryButton.superview!=root) [root addSubview:self.entryButton];
        self.entryButton.detail.text=self.scheduleActive ? @"发送中" : @"弹幕";
        self.entryButton.hidden=DyyinLiveOverlaysHidden(root) || !DyyinLiveToolsOwnerIsCurrent(self.owner,self.roomID) || !DyyinLiveOverlayTouchAllowed(self.owner,nil);
        [self.entryButton setNeedsLayout]; [self.entryButton fitInParent];
        [root bringSubviewToFront:self.entryButton];
    } else { [self.entryButton removeFromSuperview]; self.entryButton=nil; }
}

- (void)openEditor {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"定时弹幕")) {
        [self stopSchedule];
        return;
    }
    if (!self.active || !DyyinBool(@"liveTools.scheduler") || self.editorPending || self.editor.presentingViewController ||
        !self.owner.viewIfLoaded.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIViewController *presenter = self.owner;
    if (presenter.presentedViewController) return;
    self.editorPending = YES;
    NSString *editorRoom = [self.roomID copy];
    DyyinLiveToolsEditorControllerV103 *editor = [DyyinLiveToolsEditorControllerV103 new];
    editor.initialText = self.scheduleText ?: DyyinString(@"liveTools.text");
    editor.initialInterval = self.scheduleInterval;
    editor.scheduleActive = self.scheduleActive;
    __weak typeof(self) weakSelf = self;
    editor.startAction = ^(NSString *text, NSTimeInterval interval) {
        DyyinLiveToolsStateV103 *state = weakSelf;
        if (state.active && DyyinLiveToolsRoomMatches(editorRoom.UTF8String, state.roomID.UTF8String))
            [state startScheduleWithText:text interval:interval];
    };
    editor.stopAction = ^{
        DyyinLiveToolsStateV103 *state = weakSelf;
        if (state) [state stopSchedule];
    };
    editor.modalPresentationStyle = UIModalPresentationOverFullScreen;
    editor.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    self.editor = editor;
    DyyinLivePointsRegisterPanel(presenter,editor);
    [presenter presentViewController:editor animated:!UIAccessibilityIsReduceMotionEnabled() completion:^{
        weakSelf.editorPending = NO;
    }];
}

- (void)startScheduleWithText:(NSString *)text interval:(NSTimeInterval)interval {
    if (DyyinLiveToolsGuardAuthenticatedAction(@"定时弹幕")) {
        [self stopSchedule];
        return;
    }
    NSString *account = DyyinCurrentAccountID();
    NSString *currentRoom = DyyinLiveToolsRoomID(self.owner, 0);
    if (!self.active || !DyyinLiveIdentityHasRoom(self.roomID) || !DyyinBool(@"liveTools.scheduler") || !self.owner.viewIfLoaded.window ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        !account.length || [account isEqualToString:@"0"] ||
        !DyyinLiveToolsRoomMatches(self.roomID.UTF8String, currentRoom.UTF8String) ||
        !DyyinLiveToolsFragmentForRoom(self.roomID)) {
        DyyinShowToast(@"liveTools", @"当前房间或评论通道尚未就绪，请稍后再试", NO, NO);
        return;
    }
    self.accountID = account;
    NSString *normalized = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!normalized.length) return;
    normalized = DyyinLiveToolsLimitText(normalized);
    [self stopSchedule];
    self.scheduleText = normalized;
    double mode=DyyinNumber(@"liveTools.sendMode");
    self.sendMode=mode==1 ? DyyinLiveSendOrdered : mode==2 ? DyyinLiveSendRandom : DyyinLiveSendSingle;
    NSArray *presets=DyyinLiveToolsRestorePresets([DyyinPreferences() objectForKey:@"liveTools.presets"],nil,YES);
    self.schedulePresets=self.sendMode!=DyyinLiveSendSingle && [presets containsObject:normalized] ? presets : @[normalized];
    self.scheduleIndex=self.sendMode==DyyinLiveSendRandom ? NSNotFound : [self.schedulePresets indexOfObject:normalized];
    self.scheduleInterval = DyyinLiveToolsInterval(interval);
    self.scheduleActive = YES;
    self.sentCount = 0;
    DyyinSet(@"liveTools.text", normalized);
    DyyinSet(@"liveTools.interval", @(self.scheduleInterval));
    NSUInteger generation = self.generation;
    __weak typeof(self) weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:self.scheduleInterval repeats:YES block:^(__unused NSTimer *timer) {
        DyyinLiveToolsStateV103 *state = weakSelf;
        if (!state || state.generation != generation) return;
        [state sendScheduledText];
    }];
    self.timer.tolerance = MIN(3, self.scheduleInterval * .08);
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    DyyinShowToast(@"liveTools", [NSString stringWithFormat:@"定时弹幕已启动 · 每 %@", [self intervalText:self.scheduleInterval]], NO, NO);
}

- (NSString *)intervalText:(NSTimeInterval)interval {
    return [NSString stringWithFormat:@"%.0f 秒", interval];
}

- (void)sendScheduledText {
    if (DyyinLiveIdentityAutomaticActionsPaused() || !self.active || !self.scheduleActive || !DyyinBool(@"liveTools.scheduler") ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        [self stopSchedule];
        return;
    }
    NSString *account = DyyinCurrentAccountID();
    if (!account.length || !self.accountID.length || ![self.accountID isEqualToString:account]) {
        [self stopSchedule];
        return;
    }
    NSString *currentRoom = DyyinLiveToolsRoomID(self.owner, 0);
    if (!DyyinLiveIdentityHasRoom(self.roomID) || !DyyinLiveToolsRoomMatches(self.roomID.UTF8String, currentRoom.UTF8String) || !self.owner.viewIfLoaded.window) {
        [self stopSchedule];
        return;
    }
    id fragment = DyyinLiveToolsFragmentForRoom(self.roomID);
    NSArray<NSString *> *presets=self.schedulePresets;
    NSUInteger index=self.scheduleIndex;
    if (self.sentCount || self.sendMode==DyyinLiveSendRandom) {
        NSUInteger choices=presets.count-(index<presets.count ? 1 : 0);
        NSUInteger draw=self.sendMode==DyyinLiveSendRandom && choices>1 ? arc4random_uniform((uint32_t)choices) : 0;
        index=DyyinLiveToolsNextIndex(self.sendMode,presets.count,index,draw);
    }
    if (!fragment || index>=presets.count || !DyyinLiveToolsSendText(fragment, presets[index])) {
        [self stopSchedule];
        DyyinShowToast(@"liveTools", @"评论通道不可用，定时任务已停止", NO, NO);
        return;
    }
    self.scheduleIndex=index;
    self.sentCount += 1;
    DyyinShowToast(@"liveTools", @"已提交定时弹幕", NO, NO);
    UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [feedback impactOccurred];
}

- (void)stopSchedule {
    self.generation += 1;
    [self.timer invalidate];
    self.timer = nil;
    self.scheduleActive = NO;
    self.schedulePresets = nil;
    self.editor.scheduleActive = NO;
}

- (void)handleGesture:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        self.gestureArmed = YES;
        UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [feedback impactOccurred];
    } else if (gesture.state == UIGestureRecognizerStateEnded) {
        BOOL armed = self.gestureArmed;
        self.gestureArmed = NO;
        if (armed) dispatch_async(dispatch_get_main_queue(), ^{ [self openEditor]; });
    } else if (gesture.state == UIGestureRecognizerStateCancelled || gesture.state == UIGestureRecognizerStateFailed) {
        self.gestureArmed = NO;
    }
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    return self.active && DyyinBool(@"liveTools.longPressEntry") && gestureRecognizer.numberOfTouches==2 && DyyinLiveOverlayTouchAllowed(self.owner,nil) && DyyinBool(@"liveTools.scheduler") && !DyyinLiveIdentityAutomaticActionsPaused() &&
        !self.editorPending && !self.editor.presentingViewController && !self.owner.presentedViewController;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    BOOL allowed=DyyinLiveOverlayTouchAllowed(self.owner,touch);
    if (!allowed) gesture.state=gesture.state==UIGestureRecognizerStatePossible ? UIGestureRecognizerStateFailed : UIGestureRecognizerStateCancelled;
    return allowed;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return DyyinLiveToolsThreeFingerGesture(other);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [other isKindOfClass:UILongPressGestureRecognizer.class] &&
           ((UILongPressGestureRecognizer *)other).numberOfTouchesRequired == 1;
}

@end

static DyyinLiveToolsStateV103 *DyyinLiveToolsStateForOwner(UIViewController *owner, BOOL create) {
    if (!owner) return nil;
    DyyinLiveToolsStateV103 *state = objc_getAssociatedObject(owner, &DyyinLiveToolsStateKey);
    if (!state && create) {
        state = [[DyyinLiveToolsStateV103 alloc] initWithOwner:owner];
        objc_setAssociatedObject(owner, &DyyinLiveToolsStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DyyinLiveToolsStates addObject:state];
    }
    return state;
}

static IMP DyyinLiveToolsOriginalFragmentBind;
static IMP DyyinLiveToolsOriginalFragmentRoom;
static IMP DyyinLiveToolsOriginalCloseButton;
static IMP DyyinLiveToolsOriginalExitRoom;
static IMP DyyinLiveToolsOriginalGestureExit;

static void DyyinLiveToolsCloseButton(id owner, SEL selector) {
    if (!DyyinLiveRoomRouteHandleClose(owner)) {
        [DyyinLiveToolsStateForOwner(owner,NO) leaveRoom];
        ((void (*)(id,SEL))DyyinLiveToolsOriginalCloseButton)(owner,selector);
    }
}

static void DyyinLiveToolsGestureExit(id process, SEL selector) {
    UIViewController *owner=DyyinRead(process,@"delegate");
    if (!DyyinLiveRoomRouteHandleClose(owner)) {
        [DyyinLiveToolsStateForOwner(owner,NO) leaveRoom];
        ((void (*)(id,SEL))DyyinLiveToolsOriginalGestureExit)(process,selector);
    }
}

static BOOL DyyinLiveToolsExitRoom(id process, SEL selector, id context) {
    UIViewController *owner=DyyinRead(process,@"delegate");
    if (DyyinLiveRoomRouteHandleClose(owner)) return YES;
    return ((BOOL (*)(id,SEL,id))DyyinLiveToolsOriginalExitRoom)(process,selector,context);
}

static void DyyinLiveToolsFragmentBind(id self, SEL cmd) {
    ((void (*)(id, SEL))DyyinLiveToolsOriginalFragmentBind)(self, cmd);
    DyyinLiveToolsMain(^{ DyyinLiveToolsRegisterFragment(self, DyyinRead(self, @"room") ?: DyyinRead(self, @"roomModel")); });
}

static void DyyinLiveToolsFragmentRoom(id self, SEL cmd, id room, id context, id track) {
    ((void (*)(id, SEL, id, id, id))DyyinLiveToolsOriginalFragmentRoom)(self, cmd, room, context, track);
    DyyinLiveToolsMain(^{ DyyinLiveToolsRegisterFragment(self, room); });
}

static void DyyinLiveToolsInstallLifecycleHook(NSString *method, const char *arguments, NSInteger transition) {
    NSString *key = [NSString stringWithFormat:@"IESLiveAudienceViewController.%@", method];
    if ([DyyinLiveToolsInstalledHooks containsObject:key]) return;
    Class cls = NSClassFromString(@"IESLiveAudienceViewController");
    SEL selector = NSSelectorFromString(method);
    if (!DyyinLiveToolsValidSignature(cls, selector, "v", arguments)) return;
    BOOL confirmsExit=[method isEqualToString:@"didCloseRoom:closeType:"];
    BOOL willDisappear=[method isEqualToString:@"viewWillDisappear:"];
    BOOL didDisappear=[method isEqualToString:@"viewDidDisappear:"];
    __block IMP original = NULL;
    void (^perform)(id, id, BOOL, unsigned long long) = ^(id owner, id object, BOOL flag, unsigned long long type) {
        DyyinLiveToolsStateV103 *state = DyyinLiveToolsStateForOwner(owner, transition != 2);
        NSString *closingRoom=confirmsExit && NSThread.isMainThread ? DyyinLiveAnalysisClosingRoom(owner,object) : nil;
        if (transition == 2) DyyinLiveToolsMain(^{
            NSString *activeRoom=state.roomID ?: state.preservedIdentityRoomID;
            if (!closingRoom.length || !activeRoom.length || [closingRoom isEqualToString:activeRoom])
                [state closeRoomKeepingIdentity];
        });
        if (willDisappear) DyyinLiveRoomRouteOwnerWillDisappear(owner);
        if (!strcmp(arguments, "B")) ((void (*)(id, SEL, BOOL))original)(owner, selector, flag);
        else if (!strcmp(arguments, "@Q")) ((void (*)(id, SEL, id, unsigned long long))original)(owner, selector, object, type);
        else if (!strcmp(arguments, "@")) ((void (*)(id, SEL, id))original)(owner, selector, object);
        else ((void (*)(id, SEL))original)(owner, selector);
        DyyinLiveToolsMain(^{
            DyyinLiveToolsStateV103 *current = DyyinLiveToolsStateForOwner(owner, transition != 2);
            if (confirmsExit) DyyinLiveAnalysisDidCloseRoom(owner,closingRoom ?: DyyinLiveAnalysisClosingRoom(owner,object));
            if (transition == 1 || transition == 3) DyyinLiveRoomRouteOwnerDidAppear(owner);
            if (transition == 3) [current enterRoom:object];
            else if (transition == 1) [current activate];
            else if (transition == 4) [current refreshAfterLayout];
            else if (transition == 5) {
                [current temporarilyDisappear];
                if (didDisappear) DyyinLiveRoomRouteOwnerDidDisappear(owner);
            }
        });
    };
    IMP replacement;
    if (!strcmp(arguments, "B")) replacement = imp_implementationWithBlock(^(id owner, BOOL flag) { perform(owner, nil, flag, 0); });
    else if (!strcmp(arguments, "@Q")) replacement = imp_implementationWithBlock(^(id owner, id object, unsigned long long type) { perform(owner, object, NO, type); });
    else if (!strcmp(arguments, "@")) replacement = imp_implementationWithBlock(^(id owner, id object) { perform(owner, object, NO, 0); });
    else replacement = imp_implementationWithBlock(^(id owner) { perform(owner, nil, NO, 0); });
    if (DyyinHook(cls, selector, replacement, &original)) [DyyinLiveToolsInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DyyinLiveToolsInstallMethod(NSString *className, NSString *selectorName,
                                        const char *result, const char *arguments,
                                        IMP replacement, IMP *original) {
    NSString *key = [NSString stringWithFormat:@"%@.%@", className, selectorName];
    if (!replacement || !original || *original || [DyyinLiveToolsInstalledHooks containsObject:key]) return;
    Class cls = NSClassFromString(className);
    SEL selector = NSSelectorFromString(selectorName);
    if (!DyyinLiveToolsValidSignature(cls, selector, result, arguments)) return;
    BOOL installed = DyyinHook(cls, selector, replacement, original);
    if (installed) [DyyinLiveToolsInstalledHooks addObject:key];
    DyyinRecordHook([@"直播间工具 / " stringByAppendingString:key], installed);
}

static void DyyinLiveToolsInstallGuestEntryHooks(void) {
    DyyinLiveToolsInstallMethod(@"LiveEnterRoomRequestModel", @"isLogin", "Bc", "",
        (IMP)DyyinLiveToolsRequestIsLogin, &DyyinLiveToolsOriginalRequestIsLogin);
    DyyinLiveToolsInstallMethod(@"LiveEnterRoomRequestModel", @"buildRequestParams", "@", "",
        (IMP)DyyinLiveToolsBuildRequestParams, &DyyinLiveToolsOriginalBuildRequestParams);
    DyyinLiveToolsInstallMethod(@"LiveEnterRoomRequestModel", @"buildPreloadRequestParams", "@", "",
        (IMP)DyyinLiveToolsBuildPreloadRequestParams, &DyyinLiveToolsOriginalBuildPreloadRequestParams);

    DyyinLiveToolsInstallMethod(@"HTSLiveRoomAPI", @"enterRoomWithLogin:roomModel:sourcePage:finish:", "v", "B@@@",
        (IMP)DyyinLiveToolsHTSEnterWithLogin, &DyyinLiveToolsOriginalHTSEnterWithLogin);
    DyyinLiveToolsInstallMethod(@"HTSLiveRoomAPI", @"enterRoomWithRequestModel:finish:", "v", "@@",
        (IMP)DyyinLiveToolsHTSEnterWithRequest, &DyyinLiveToolsOriginalHTSEnterWithRequest);
    DyyinLiveToolsInstallMethod(@"HTSLiveRoomAPI", @"enterRoomPreloadWithRequestModel:finish:", "v", "@@",
        (IMP)DyyinLiveToolsHTSEnterPreload, &DyyinLiveToolsOriginalHTSEnterPreload);

    DyyinLiveToolsInstallMethod(@"IESLiveRoomService", @"enterRoomWithRequestModel:finish:", "v", "@@",
        (IMP)DyyinLiveToolsIESLiveEnter, &DyyinLiveToolsOriginalIESLiveEnter);
    DyyinLiveToolsInstallMethod(@"IESLiveRoomService", @"enterRoomPreloadWithRequestModel:finish:", "v", "@@",
        (IMP)DyyinLiveToolsIESLiveEnterPreload, &DyyinLiveToolsOriginalIESLiveEnterPreload);
    DyyinLiveToolsInstallMethod(@"IESLiveRoomService", @"_enterRoomWithRequestModel:preload:finish:", "v", "@B@",
        (IMP)DyyinLiveToolsIESLiveEnterPrivate, &DyyinLiveToolsOriginalIESLiveEnterPrivate);
}

static void DyyinLiveToolsInstallAuthenticatedActionHooks(void) {
    DyyinInstallLiveLikeIdentityGuards();
    DyyinLiveToolsInstallMethod(@"HTSLiveCommentFragment", @"sendComment:commentContext:completion:", "v", "@@@",
        (IMP)DyyinLiveToolsSendComment, &DyyinLiveToolsOriginalSendComment);
    DyyinLiveToolsInstallMethod(@"HTSLiveCommentFragment", @"sendBarrage:commentContext:completion:", "v", "@@@",
        (IMP)DyyinLiveToolsSendBarrage, &DyyinLiveToolsOriginalSendBarrage);
    DyyinLiveToolsInstallMethod(@"HTSLiveCommentFragment", @"sendBarrage:trackParams:completion:", "v", "@@@",
        (IMP)DyyinLiveToolsSendBarrageTrack, &DyyinLiveToolsOriginalSendBarrageTrack);
    DyyinLiveToolsInstallMethod(@"HTSLiveCommentFragment", @"sendComment:enterSource:requestSource:trackParams:completion:", "v", "@q@@@",
        (IMP)DyyinLiveToolsSendCommentWithTrack, &DyyinLiveToolsOriginalSendCommentWithTrack);
    DyyinLiveToolsInstallMethod(@"HTSLiveCommentStore", @"sendCommentWithCommentContext:completion:", "v", "@@",
        (IMP)DyyinLiveToolsSendCommentWithContext, &DyyinLiveToolsOriginalSendCommentWithContext);
    DyyinLiveToolsInstallMethod(@"HTSLiveCommentStore", @"sendBarrageWithCommentContext:completion:", "v", "@@",
        (IMP)DyyinLiveToolsSendBarrageWithContext, &DyyinLiveToolsOriginalSendBarrageWithContext);

    DyyinLiveToolsInstallMethod(@"AWELiveModuleService", @"sendGiftWithParams:diamondCount:completion:", "v", "@q@",
        (IMP)DyyinLiveToolsModuleSendGift, &DyyinLiveToolsOriginalModuleSendGift);
    DyyinLiveToolsInstallMethod(@"AWELiveModuleServiceCommonAdaperDefault", @"sendGiftWithParams:diamondCount:completion:", "v", "@q@",
        (IMP)DyyinLiveToolsModuleAdapterSendGift, &DyyinLiveToolsOriginalModuleAdapterSendGift);
    DyyinLiveToolsInstallMethod(@"IESLiveGiveGiftFragment", @"sendGift:", "v", "@",
        (IMP)DyyinLiveToolsGiftSend0, &DyyinLiveToolsOriginalGiftSend0);
    DyyinLiveToolsInstallMethod(@"IESLiveGiveGiftFragment", @"sendGift:count:", "v", "@Q",
        (IMP)DyyinLiveToolsGiftSend1, &DyyinLiveToolsOriginalGiftSend1);
    DyyinLiveToolsInstallMethod(@"IESLiveGiveGiftFragment", @"sendGift:count:extraTrack:", "v", "@Q@",
        (IMP)DyyinLiveToolsGiftSend2, &DyyinLiveToolsOriginalGiftSend2);
    DyyinLiveToolsInstallMethod(@"IESLiveGiveGiftFragment", @"sendGift:count:toUser:extraTrack:", "v", "@Q@@",
        (IMP)DyyinLiveToolsGiftSend3, &DyyinLiveToolsOriginalGiftSend3);
    DyyinLiveToolsInstallMethod(@"IESLiveGiveGiftFragment", @"sendGift:count:toUser:params:extraTrack:successCallback:errorCallback:", "v", "@Q@@@@@",
        (IMP)DyyinLiveToolsGiftSend4, &DyyinLiveToolsOriginalGiftSend4);
    DyyinLiveToolsInstallMethod(@"IESLiveGiveGiftStore", @"sendGift:count:toUser:params:extraTrack:successCallback:errorCallback:", "v", "@Q@@@@@",
        (IMP)DyyinLiveToolsGiftStoreSend, &DyyinLiveToolsOriginalGiftStoreSend);
    DyyinLiveToolsInstallMethod(@"IESLiveGiveGiftStore", @"sendGift:config:count:sendType:sendScene:traceTool:extraParams:callback:", "v", "@@qqQ@@@",
        (IMP)DyyinLiveToolsGiftStoreSendConfig, &DyyinLiveToolsOriginalGiftStoreSendConfig);

    DyyinLiveToolsInstallMethod(@"AWELiveLoginServiceImpl", @"loginWithUserInfo:", "v", "@",
        (IMP)DyyinLiveToolsLiveLogin0, &DyyinLiveToolsOriginalLiveLogin0);
    DyyinLiveToolsInstallMethod(@"AWELiveLoginServiceImpl", @"loginWithUserInfo:completion:", "v", "@@",
        (IMP)DyyinLiveToolsLiveLogin1, &DyyinLiveToolsOriginalLiveLogin1);
    DyyinLiveToolsInstallMethod(@"AWELiveLoginServiceImpl", @"loginWithUserInfo:isFIFARoom:completion:", "v", "@B@",
        (IMP)DyyinLiveToolsLiveLogin2, &DyyinLiveToolsOriginalLiveLogin2);
    DyyinLiveToolsInstallMethod(@"AWELiveLoginServiceImpl", @"loginWithUserInfo:themeId:loginDesc:completion:", "v", "@@@@",
        (IMP)DyyinLiveToolsLiveLogin3, &DyyinLiveToolsOriginalLiveLogin3);
    DyyinLiveToolsInstallMethod(@"IESLiveUserServiceImpl", @"loginWithUserInfo:", "v", "@",
        (IMP)DyyinLiveToolsUserLogin0, &DyyinLiveToolsOriginalUserLogin0);
    DyyinLiveToolsInstallMethod(@"IESLiveUserServiceImpl", @"loginWithUserInfo:completion:", "v", "@@",
        (IMP)DyyinLiveToolsUserLogin1, &DyyinLiveToolsOriginalUserLogin1);
    DyyinLiveToolsInstallMethod(@"IESLiveUserServiceImpl", @"loginWithUserInfo:isFIFARoom:completion:", "v", "@B@",
        (IMP)DyyinLiveToolsUserLogin2, &DyyinLiveToolsOriginalUserLogin2);
    DyyinLiveToolsInstallMethod(@"IESLiveUserServiceImpl", @"loginWithUserInfo:themeId:loginDesc:completion:", "v", "@@@@",
        (IMP)DyyinLiveToolsUserLogin3, &DyyinLiveToolsOriginalUserLogin3);
}

void DyyinLiveToolsIdentityDidEnter(UIViewController *owner, BOOL guest) {
    DyyinLiveToolsStateV103 *state=objc_getAssociatedObject(owner,&DyyinLiveToolsStateKey);
    state.guestNoticeRoomID=guest ? state.roomID : nil;
}

static void DyyinLiveToolsPreferencesChanged(NSNotification *notification) {
    NSString *key = notification.userInfo[@"key"];
    if ([key hasPrefix:@"liveAnalysis."] || [key hasPrefix:@"livePK."]) {
        for (DyyinLiveToolsStateV103 *state in DyyinLiveToolsStates.allObjects) DyyinLiveAnalysisRefresh(state.owner,state.active ? state.roomID : nil);
    } else if (!key.length || [key hasPrefix:@"liveTools."]) {
        for (DyyinLiveToolsStateV103 *state in DyyinLiveToolsStates.allObjects) [state refresh];
    }
}

BOOL DyyinLiveToolsCanCloseRoom(UIViewController *owner) {
    return [DyyinLiveToolsInstalledHooks containsObject:@"IESLiveAudienceViewController.didCloseRoom:closeType:"] &&
        DyyinLiveToolsCanCall(owner,NSSelectorFromString(@"closeButtonAction"),"v","");
}
BOOL DyyinLiveToolsCanJumpToRoom(UIViewController *owner) {
    return [DyyinLiveRoomRouteV103 canStartFrom:owner];
}
DyyinLiveRoomRouteV103 *DyyinLiveToolsJumpToRoom(UIViewController *owner, NSDictionary *target) {
    return [DyyinLiveRoomRouteV103 startFrom:owner target:target];
}
BOOL DyyinLiveToolsOwnerIsCurrent(UIViewController *owner, NSString *roomID) {
    DyyinLiveToolsStateV103 *state=objc_getAssociatedObject(owner,&DyyinLiveToolsStateKey);
    UIView *view=owner.viewIfLoaded; UIWindow *window=view.window;
    if (!state.active || !roomID.length || ![state.roomID isEqualToString:roomID] ||
        ![roomID isEqualToString:DyyinLiveContextRoomID(owner)] || !window || window.hidden ||
        CGRectIsEmpty(view.bounds) || owner.isBeingDismissed || owner.isMovingFromParentViewController ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return NO;
    for (UIView *v=view;v;v=v.superview) if (v.hidden || v.alpha<.05) return NO;
    CGRect visible=CGRectIntersection([view convertRect:view.bounds toView:window],window.bounds);
    return !CGRectIsNull(visible) && visible.size.width>=MIN(window.bounds.size.width,view.bounds.size.width)*.85 &&
        visible.size.height>=MIN(window.bounds.size.height,view.bounds.size.height)*.65;
}
BOOL DyyinLiveToolsHasOpenRoom(void) {
    if (!NSThread.isMainThread) return atomic_load(&DyyinLiveToolsRoomOpen);
    BOOL open=NO;
    for (DyyinLiveToolsStateV103 *state in DyyinLiveToolsStates.allObjects) {
        if (state.active && state.owner && state.roomID.length && (DyyinLiveToolsOwnerIsCurrent(state.owner,state.roomID) || DyyinLiveIdentityHasRoom(state.roomID))) { open=YES; break; }
    }
    atomic_store(&DyyinLiveToolsRoomOpen,open);
    return open;
}
BOOL DyyinLiveToolsIsRoomVisible(NSString *roomID) {
    if (!NSThread.isMainThread || !roomID.length) return NO;
    for (DyyinLiveToolsStateV103 *state in DyyinLiveToolsStates.allObjects)
        if ([state.roomID isEqual:roomID] && DyyinLiveToolsOwnerIsCurrent(state.owner,roomID)) return YES;
    return NO;
}

static void DyyinLiveToolsPause(void) {
    for (DyyinLiveToolsStateV103 *state in DyyinLiveToolsStates.allObjects) { [state stopSchedule]; DyyinLiveIdentityPause(state.owner); }
}

void DyyinInstallLiveToolsHooks(void) {
    static dispatch_once_t setupOnce;
    dispatch_once(&setupOnce, ^{
        DyyinLiveToolsStates = [NSHashTable weakObjectsHashTable];
        DyyinLiveToolsFragments = [NSHashTable weakObjectsHashTable];
        DyyinLiveToolsInstalledHooks = [NSMutableSet set];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            DyyinLiveToolsPreferencesChanged(notification);
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification) {
            DyyinLiveToolsPause();
        }];
    });
    DyyinInstallLiveGuestHooks();
    DyyinLiveToolsInstallGuestEntryHooks();
    DyyinLiveToolsInstallAuthenticatedActionHooks();

    DyyinLiveToolsInstallMethod(@"IESLiveAudienceRoomExitProcess", @"fullScreenPopEnd", "v", "",
        (IMP)DyyinLiveToolsGestureExit, &DyyinLiveToolsOriginalGestureExit);
    DyyinLiveToolsInstallMethod(@"IESLiveAudienceRoomExitProcess", @"processExitRoomWithContext:", "Bc", "@",
        (IMP)DyyinLiveToolsExitRoom, &DyyinLiveToolsOriginalExitRoom);
    DyyinLiveToolsInstallLifecycleHook(@"viewDidAppear:", "B", 1);
    DyyinLiveToolsInstallLifecycleHook(@"didEnterRoom:", "@", 3);
    DyyinLiveToolsInstallLifecycleHook(@"roomDidBecomeActive:", "@", 1);
    DyyinLiveToolsInstallLifecycleHook(@"roomWillEnterForeground:", "@", 1);
    DyyinLiveToolsInstallLifecycleHook(@"viewDidLayoutSubviews", "", 4);
    DyyinLiveToolsInstallLifecycleHook(@"viewWillDisappear:", "B", 5);
    DyyinLiveToolsInstallLifecycleHook(@"viewDidDisappear:", "B", 5);

    DyyinLiveToolsInstallLifecycleHook(@"roomWillResignActive:", "@", 5);
    DyyinLiveToolsInstallLifecycleHook(@"roomDidEnterBackground:", "@", 5);

    DyyinLiveToolsInstallLifecycleHook(@"onStartLeaveRoomAnimation", "", 5);
    DyyinLiveToolsInstallLifecycleHook(@"didCloseRoom:closeType:", "@Q", 2);
    DyyinLiveToolsInstallMethod(@"IESLiveAudienceViewController", @"closeButtonAction", "v", "",
        (IMP)DyyinLiveToolsCloseButton, &DyyinLiveToolsOriginalCloseButton);

    DyyinLiveToolsInstallMethod(@"HTSLiveCommentFragment", @"componentBindService", "v", "",
        (IMP)DyyinLiveToolsFragmentBind, &DyyinLiveToolsOriginalFragmentBind);
    DyyinLiveToolsInstallMethod(@"HTSLiveCommentFragment", @"setRoom:componentContext:trackContext:", "v", "@@@",
        (IMP)DyyinLiveToolsFragmentRoom, &DyyinLiveToolsOriginalFragmentRoom);
}
