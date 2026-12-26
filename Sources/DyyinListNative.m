// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinListNative.h"

BOOL DyyinListMethod(id object, NSString *name, const char *result, const char *arguments) {
    if (!object) return NO;
    NSMethodSignature *signature = [object methodSignatureForSelector:NSSelectorFromString(name)];
    if (!signature || !strchr(result,signature.methodReturnType[0]) || signature.numberOfArguments != strlen(arguments)+2) return NO;
    for (NSUInteger i=0;i<strlen(arguments);i++) if ([signature getArgumentTypeAtIndex:i+2][0]!=arguments[i]) return NO;
    return YES;
}
NSString *DyyinListID(id value) {
    NSString *text=DyyinIdentifier(value);
    if (!text.length || [text isEqual:@"0"] || [text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location!=NSNotFound) return nil;
    return text;
}
id DyyinListCurrentUser(void) {
    Class cls=NSClassFromString(@"AWEUserService");
    if (!DyyinListMethod(cls,@"sharedService","@","")) return nil;
    id service=((id (*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"sharedService"));
    id user=DyyinRead(service,@"currentLoginUser");
    return [DyyinListID(DyyinRead(user,@"userID")) isEqual:DyyinCurrentAccountID()] ? user : nil;
}
NSNumber *DyyinListMore(id controller) {
    for (NSString *key in @[@"hasMore",@"loadmoreHasMore"]) {
        if (!DyyinListMethod(controller,key,"Bc","")) continue;
        @try { return @(((BOOL (*)(id,SEL))objc_msgSend)(controller,NSSelectorFromString(key))); }
        @catch (__unused NSException *exception) { return nil; }
    }
    return nil;
}
static __weak id DyyinListOwner;
BOOL DyyinListAcquire(id owner) {
    if (!NSThread.isMainThread || !owner || (DyyinListOwner && DyyinListOwner!=owner)) return NO;
    DyyinListOwner=owner; return YES;
}
void DyyinListRelease(id owner) { if (DyyinListOwner==owner) DyyinListOwner=nil; }
BOOL DyyinListVerificationVisible(void) {
    Class cls=NSClassFromString(@"BDTuringVerifyView"); if (!cls) return NO;
    UIWindow *active=DyyinActiveWindow();
    NSMutableArray *views=[NSMutableArray arrayWithArray:active.windowScene.windows ?: (active ? @[active] : @[])];
    NSUInteger budget=1500;
    while (views.count && budget--) {
        UIView *view=views.lastObject; [views removeLastObject];
        if (view.hidden || view.alpha<.01) continue;
        if ([view isKindOfClass:cls]) { id shown=DyyinRead(view,@"isShow"); if (!shown || [shown boolValue]) return YES; }
        for (UIView *child in view.subviews) { if (views.count>=1500) break; [views addObject:child]; }
    }
    return NO;
}
static NSString *const DyyinListNativeScope=@"dyyin.List.NativeScope";
@interface DyyinListNativeRequestV103 ()
@property(nonatomic, copy) NSString *account, *target;
@property(nonatomic, copy) void (^completion)(id,NSError *);
@property(nonatomic, strong) id task;
@property(nonatomic) Class responseClass;
@property(nonatomic) BOOL submitted, captured, finished, cancelled, received;
@end
static NSError *DyyinListNativeError(NSString *text) {
    return [NSError errorWithDomain:@"dyyin.List" code:1 userInfo:@{NSLocalizedDescriptionKey:text}];
}
@implementation DyyinListNativeRequestV103
+ (instancetype)account:(NSString *)account target:(NSString *)target model:(Class)model invoke:(dispatch_block_t)invoke completion:(void (^)(id,NSError *))completion {
    DyyinListNativeRequestV103 *request=[self new]; request.account=account; request.target=target; request.responseClass=model; request.completion=completion;
    if (!model || !account.length || ![account isEqual:DyyinCurrentAccountID()] || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {
        request.finished=YES; request.completion=nil; dispatch_async(dispatch_get_main_queue(),^{ if (!request.cancelled) completion(nil,DyyinListNativeError(@"账号、接口或前台状态已变化")); }); return request;
    }
    NSMutableDictionary *state=NSThread.currentThread.threadDictionary; id previous=state[DyyinListNativeScope]; state[DyyinListNativeScope]=request;
    @try { invoke(); } @catch (__unused NSException *exception) { }
    @finally { if (previous) state[DyyinListNativeScope]=previous; else [state removeObjectForKey:DyyinListNativeScope]; }
    if (!request.captured) dispatch_async(dispatch_get_main_queue(),^{
        if (request.finished) return; request.finished=YES; request.completion=nil;
        completion(nil,DyyinListNativeError(@"当前版本未返回可核对的请求，请刷新后重试"));
    });
    return request;
}
- (void)cancel {
    self.cancelled=YES; self.finished=YES; self.completion=nil;
    if (DyyinListMethod(self.task,@"cancel","v","")) ((void (*)(id,SEL))objc_msgSend)(self.task,NSSelectorFromString(@"cancel"));
    self.task=nil;
}
@end

typedef id (*DyyinListNativeIMP)(id,SEL,id,id,Class,id);
static DyyinListNativeIMP DyyinListNativeGetOriginal,DyyinListNativePostOriginal;
static id DyyinListNativeNetwork(DyyinListNativeIMP original,id object,SEL selector,id url,id params,Class model,id completion) {
    DyyinListNativeRequestV103 *request=NSThread.currentThread.threadDictionary[DyyinListNativeScope];
    if (![request isKindOfClass:DyyinListNativeRequestV103.class]) return original(object,selector,url,params,model,completion);
    if (request.captured) return nil;
    request.captured=YES;
    BOOL current=[request.account isEqual:DyyinCurrentAccountID()] && UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    BOOL sameModel=model==request.responseClass || (request.responseClass==NSClassFromString(@"AWEProfileFavoriteCollectsListResponseModel") && model==NSClassFromString(@"AFDFavoriteFolderListModel"));
    BOOL allowed=current && completion && model && sameModel;
    if (request.target.length) {
        NSString *uid=[params isKindOfClass:NSDictionary.class] ? DyyinListID(params[@"user_id"] ?: params[@"to_user_id"]) : nil;
        id type=[params isKindOfClass:NSDictionary.class] ? (params[@"type"] ?: params[@"follow_type"]) : nil;
        NSString *typeText=DyyinIdentifier(type);
        allowed=allowed && [uid isEqual:request.target] && [typeText isEqual:@"0"] && model==NSClassFromString(@"AWEUserFollowResponseModel");
    } else allowed=allowed && selector==NSSelectorFromString(@"getWithURLString:params:modelClass:completion:");
    void (^host)(id,id)=[completion copy];
    void (^reply)(id,id)=^(id first,id second) {
        dispatch_async(dispatch_get_main_queue(),^{
            if (request.received) return;
            request.received=YES; request.task=nil;
            id response=[first isKindOfClass:model] ? first : ([second isKindOfClass:model] ? second : nil);
            NSError *failure=[first isKindOfClass:NSError.class] ? first : ([second isKindOfClass:NSError.class] ? second : nil);
            BOOL sameAccount=[request.account isEqual:DyyinCurrentAccountID()];
            @try {
                if (host && sameAccount) host(first,second);
                else if (host) host(nil,DyyinListNativeError(@"账号已切换"));
            } @catch (__unused NSException *exception) { }
            if (request.finished) return;
            request.finished=YES;
            if (!sameAccount) failure=DyyinListNativeError(@"账号已切换");
            id code=DyyinRead(response,@"statusCode"), favoriteCode=DyyinRead(response,@"favoriteStatusCode");
            if (!failure && (!allowed || !response || ![code isKindOfClass:NSNumber.class] || [code longLongValue]!=0 ||
                (favoriteCode && (![favoriteCode isKindOfClass:NSNumber.class] || [favoriteCode longLongValue]!=0))))
                failure=DyyinListNativeError(@"官方请求未成功，进度已保留，请稍后继续");
            void (^done)(id,NSError *)=request.completion; request.completion=nil;
            dispatch_async(dispatch_get_main_queue(),^{
                if (done && !request.cancelled) done(response,[request.account isEqual:DyyinCurrentAccountID()] ? failure : DyyinListNativeError(@"账号已切换"));
            });
        });
    };
    if (!allowed) { reply(nil,DyyinListNativeError(@"请求范围无法核对，未执行操作")); return nil; }
    request.submitted=YES; request.task=original(object,selector,url,params,model,reply); return request.task;
}
static id DyyinListNativeGet(id o,SEL s,id u,id p,Class m,id c) { return DyyinListNativeNetwork(DyyinListNativeGetOriginal,o,s,u,p,m,c); }
static id DyyinListNativePost(id o,SEL s,id u,id p,Class m,id c) { return DyyinListNativeNetwork(DyyinListNativePostOriginal,o,s,u,p,m,c); }
void DyyinInstallListNative(void) {
    Class cls=NSClassFromString(@"AWENetworkService");
    if (!DyyinListNativeGetOriginal && DyyinListMethod(cls,@"getWithURLString:params:modelClass:completion:","@","@@#@"))
        DyyinHook(object_getClass(cls),NSSelectorFromString(@"getWithURLString:params:modelClass:completion:"),(IMP)DyyinListNativeGet,(IMP *)&DyyinListNativeGetOriginal);
    if (!DyyinListNativePostOriginal && DyyinListMethod(cls,@"postWithURLString:params:modelClass:completion:","@","@@#@"))
        DyyinHook(object_getClass(cls),NSSelectorFromString(@"postWithURLString:params:modelClass:completion:"),(IMP)DyyinListNativePost,(IMP *)&DyyinListNativePostOriginal);
}
