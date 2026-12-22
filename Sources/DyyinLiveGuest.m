// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCore.h"
#import "DyyinLiveTools.h"
#import "DyyinLiveGuest.h"
#import "DyyinLiveGuestPolicy.h"
#import "DyyinLiveGuestTransport.h"
#import "DyyinLiveIdentity.h"
#import "DyyinLiveInfo.h"
#import "DyyinLiveRoomContext.h"

static NSMutableSet<NSString *> *DyyinGuestInstalled;
static char DyyinGuestCookieKey;
static char DyyinGuestMessageCookieKey;
static IMP DyyinGuestOriginalJSON, DyyinGuestOriginalJSONLevel, DyyinGuestOriginalBinary;
static NSString *const DyyinGuestConstructionKey=@"dyyin.liveGuest.requestConstruction";

static NSString *DyyinGuestCookie(void) {
    NSString *value=DyyinLiveGuestNormalizeTTWID(DyyinString(@"liveTools.ttwid"));

    return value.length ? [@"ttwid=" stringByAppendingString:value] : @"";
}

static BOOL DyyinGuestEnabledForRequest(id url,id params) {

    if (!DyyinGuestEndpoint(url)) return NO;
    NSString *room=DyyinGuestRequestRoomID(url,params);
    if (DyyinGuestRelationEndpoint(DyyinGuestURL(url).path.lowercaseString.UTF8String) && !room.length) return NO;
    if (DyyinGuestRoomOnlyEndpoint(DyyinGuestURL(url).path.lowercaseString.UTF8String) && !DyyinLiveIdentityHasRoom(room)) return NO;
    return DyyinLiveIdentityGuestForRoom(room);
}
static BOOL DyyinGuestEnabledForURL(id url) { return DyyinGuestEnabledForRequest(url,nil); }

static NSDictionary *DyyinGuestConstruction(id url,id params,id former) {
    id identity=former ? objc_getAssociatedObject(former,&DyyinGuestCookieKey) : nil;
    if (!identity && !DyyinGuestEndpoint(url)) return nil;
    NSURL *endpoint=DyyinGuestURL(url);
    if (!endpoint) return nil;
    if (!identity) identity=DyyinGuestEnabledForRequest(url,params) ? (id)DyyinGuestCookie() : (id)NSNull.null;
    return @{@"endpoint":endpoint,@"room":DyyinGuestRequestRoomID(url,params) ?: @"",@"identity":identity};
}
static id DyyinGuestBeginConstruction(NSDictionary *context) {
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    id previous=thread[DyyinGuestConstructionKey];

    if (context) thread[DyyinGuestConstructionKey]=context;
    else [thread removeObjectForKey:DyyinGuestConstructionKey];
    return previous;
}
static void DyyinGuestEndConstruction(id previous) {
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    if (previous) thread[DyyinGuestConstructionKey]=previous;
    else [thread removeObjectForKey:DyyinGuestConstructionKey];
}
static void DyyinGuestBindConstruction(id object,id value) {
    if (!object || objc_getAssociatedObject(object,&DyyinGuestCookieKey)) return;
    NSDictionary *context=NSThread.currentThread.threadDictionary[DyyinGuestConstructionKey];
    NSURL *url=DyyinGuestURL(value),*endpoint=context[@"endpoint"];
    if (!url || !endpoint || ![url.host.lowercaseString isEqual:endpoint.host.lowercaseString] ||
        ![url.scheme.lowercaseString isEqual:endpoint.scheme.lowercaseString] ||
        ![url.path isEqual:endpoint.path] || ![(url.port ?: @0) isEqual:(endpoint.port ?: @0)]) return;
    NSString *room=DyyinGuestRequestRoomID(value,nil),*expected=context[@"room"];
    if (room.length && expected.length && ![room isEqual:expected]) return;
    id identity=context[@"identity"];
    if (identity) objc_setAssociatedObject(object,&DyyinGuestCookieKey,identity,OBJC_ASSOCIATION_RETAIN);
}
static NSString *DyyinGuestCookieForURL(id object, id url) {
    DyyinGuestBindConstruction(object,url);
    id pinned=objc_getAssociatedObject(object,&DyyinGuestCookieKey);
    if (pinned==NSNull.null) return nil;
    if (pinned) return DyyinGuestEndpoint(url) ? pinned : @"";
    if (!DyyinGuestEndpoint(url)) return nil;
    if (!DyyinGuestEnabledForURL(url)) {
        objc_setAssociatedObject(object,&DyyinGuestCookieKey,NSNull.null,OBJC_ASSOCIATION_RETAIN);
        return nil;
    }
    pinned=DyyinGuestCookie();
    objc_setAssociatedObject(object,&DyyinGuestCookieKey,pinned,OBJC_ASSOCIATION_COPY_NONATOMIC);
    return pinned;
}
static NSString *DyyinGuestCookieForRequest(id object) {
    return DyyinGuestCookieForURL(object,DyyinRead(object,@"URL"));
}
static NSString *DyyinGuestCookieForMessageObject(id object) {
    id pinned=objc_getAssociatedObject(object,&DyyinGuestMessageCookieKey);
    if (pinned==NSNull.null) return nil;
    if ([pinned isKindOfClass:NSString.class]) return pinned;
    return DyyinLiveIdentityGuestForObjects(object,nil) ? DyyinGuestCookie() : nil;
}

static BOOL DyyinGuestSignature(Class cls, SEL sel, const char *result, const char *args) {
    Method method=class_getInstanceMethod(cls,sel);
    if (!method || method_getNumberOfArguments(method)!=strlen(args)+2) return NO;
    char type[64]; method_getReturnType(method,type,sizeof(type));
    if (!strchr(result,type[0])) return NO;
    for (size_t i=0;i<strlen(args);i++) {
        method_getArgumentType(method,(unsigned int)i+2,type,sizeof(type));
        const char *t=type; while (*t && strchr("rnNoORV",*t)) t++;
        if (args[i]=='B' ? (*t!='B' && *t!='c') : (*t!=args[i])) return NO;
    }
    return YES;
}
static BOOL DyyinGuestInstall(Class cls, NSString *name, IMP replacement, IMP *original,
                               const char *result, const char *args) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),name];
    if ([DyyinGuestInstalled containsObject:key]) return YES;
    BOOL valid=cls && DyyinGuestSignature(cls,NSSelectorFromString(name),result,args);
    BOOL installed=valid && DyyinHook(cls,NSSelectorFromString(name),replacement,original);
    if (installed) [DyyinGuestInstalled addObject:key];
    DyyinRecordHook([@"LiveGuest." stringByAppendingString:key],installed);
    return installed;
}

typedef id (*DyyinGuestJSONFn)(id,SEL,id,id,id,BOOL,id,Class,Class,BOOL,BOOL,BOOL,id,id,id,SEL);
static id DyyinGuestJSON(id self, SEL cmd, id url, id params, id method, BOOL common, id headers,
                        Class serializer, Class response, BOOL resume, BOOL verify, BOOL cookie, id cb, id cbResponse, id queue, SEL entry) {
    NSDictionary *context=DyyinGuestConstruction(url,params,nil);
    id identity=context[@"identity"];
    if ([identity isKindOfClass:NSString.class]) {
        headers=DyyinGuestHeaders(headers,identity); params=DyyinGuestRequestParams(params,url);
        url=DyyinGuestCleanURL(url); cookie=YES;
    }
    id previous=DyyinGuestBeginConstruction(context);
    @try { return ((DyyinGuestJSONFn)DyyinGuestOriginalJSON)(self,cmd,url,params,method,common,headers,
        serializer,response,resume,verify,cookie,cb,cbResponse,queue,entry); }
    @finally { DyyinGuestEndConstruction(previous); }
}
typedef id (*DyyinGuestJSONLevelFn)(id,SEL,id,id,id,BOOL,int,id,Class,Class,BOOL,BOOL,BOOL,id,id,id,SEL);
static id DyyinGuestJSONLevel(id self, SEL cmd, id url, id params, id method, BOOL common, int level, id headers,
                             Class serializer, Class response, BOOL resume, BOOL verify, BOOL cookie, id cb, id cbResponse, id queue, SEL entry) {
    NSDictionary *context=DyyinGuestConstruction(url,params,nil);
    id identity=context[@"identity"];
    if ([identity isKindOfClass:NSString.class]) {
        headers=DyyinGuestHeaders(headers,identity); params=DyyinGuestRequestParams(params,url);
        url=DyyinGuestCleanURL(url); cookie=YES;
    }
    id previous=DyyinGuestBeginConstruction(context);
    @try { return ((DyyinGuestJSONLevelFn)DyyinGuestOriginalJSONLevel)(self,cmd,url,params,method,common,level,headers,
        serializer,response,resume,verify,cookie,cb,cbResponse,queue,entry); }
    @finally { DyyinGuestEndConstruction(previous); }
}
typedef id (*DyyinGuestBinaryFn)(id,SEL,id,id,id,BOOL,id,BOOL,id,Class,Class,BOOL,BOOL,id,id,id,id,id,id __autoreleasing *,id,SEL);
static id DyyinGuestBinary(id self, SEL cmd, id url, id params, id method, BOOL common, id headers, BOOL cache,
                          id former, Class serializer, Class response, BOOL resume, BOOL cookie,
                          id headCB, id dataCB, id cb, id cbResponse, id redirectCB, id __autoreleasing *progress, id queue, SEL entry) {
    NSDictionary *context=DyyinGuestConstruction(url,params,former);
    id pinned=context[@"identity"];
    NSString *previousCookie=[pinned isKindOfClass:NSString.class] ? pinned : nil;
    if (previousCookie!=nil) {
        headers=DyyinGuestHeaders(headers,DyyinGuestEndpoint(url) ? previousCookie : @"");
        params=DyyinGuestRequestParams(params,url);
        url=DyyinGuestCleanURL(url); cookie=YES; cache=NO;
    }
    id previous=DyyinGuestBeginConstruction(context);
    if (former) DyyinGuestBindConstruction(former,url);
    @try { return ((DyyinGuestBinaryFn)DyyinGuestOriginalBinary)(self,cmd,url,params,method,common,headers,cache,former,
        serializer,response,resume,cookie,headCB,dataCB,cb,cbResponse,redirectCB,progress,queue,entry); }
    @finally { DyyinGuestEndConstruction(previous); }
}

static void DyyinGuestObjectGetter(NSString *className, NSString *name, id (^transform)(id,id)) {
    Class cls=NSClassFromString(className); SEL sel=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    if ([DyyinGuestInstalled containsObject:key] || !DyyinGuestSignature(cls,sel,"@","")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^id(id object) {
        id value=((id (*)(id,SEL))original)(object,sel);
        return transform(object,value);
    });
    if (!DyyinGuestInstall(cls,name,replacement,&original,"@","")) imp_removeBlock(replacement);
}
static void DyyinGuestBoolGetter(NSString *className, NSString *name, BOOL guestValue, BOOL requestScoped) {
    Class cls=NSClassFromString(className); SEL sel=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    if ([DyyinGuestInstalled containsObject:key] || !DyyinGuestSignature(cls,sel,"Bc","")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^BOOL(id object) {
        BOOL guest=requestScoped ? DyyinGuestCookieForRequest(object)!=nil : DyyinGuestCookieForMessageObject(object)!=nil;
        return guest ? guestValue : ((BOOL (*)(id,SEL))original)(object,sel);
    });
    if (!DyyinGuestInstall(cls,name,replacement,&original,"Bc","")) imp_removeBlock(replacement);
}
static void DyyinGuestRequestGetters(NSString *className) {

    for (NSString *name in @[@"setUrlString:",@"setURL:"]) {
        Class target=NSClassFromString(className); SEL selector=NSSelectorFromString(name);
        NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
        if ([DyyinGuestInstalled containsObject:key] || !DyyinGuestSignature(target,selector,"v","@")) continue;
        __block IMP originalSetter=NULL;
        IMP setter=imp_implementationWithBlock(^(id request,id value) {
            DyyinGuestBindConstruction(request,value);
            if ([objc_getAssociatedObject(request,&DyyinGuestCookieKey) isKindOfClass:NSString.class])
                value=DyyinGuestCleanURL(value);
            ((void (*)(id,SEL,id))originalSetter)(request,selector,value);
        });
        if (!DyyinGuestInstall(target,name,setter,&originalSetter,"v","@")) imp_removeBlock(setter);
    }

    for (NSString *name in @[@"valueForHTTPHeaderField:",@"ignoreCaseValueForHTTPHeaderField:"]) {
        Class target=NSClassFromString(className); SEL selector=NSSelectorFromString(name);
        NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
        if ([DyyinGuestInstalled containsObject:key] || !DyyinGuestSignature(target,selector,"@","@")) continue;
        __block IMP originalHeader=NULL;
        IMP header=imp_implementationWithBlock(^id(id request,id field) {
            NSString *cookie=DyyinGuestCookieForRequest(request);
            if (cookie!=nil && [field isKindOfClass:NSString.class]) {
                NSString *lower=[field lowercaseString];
                if ([lower isEqualToString:@"cookie"]) return cookie;
                if ([lower isEqualToString:@"cli_need_drop_request"] && !cookie.length) return @"1";
                if ([lower isEqualToString:@"content-length"]) return nil;
                if (DyyinGuestSecretField(lower.UTF8String)) return nil;
            }
            return ((id (*)(id,SEL,id))originalHeader)(request,selector,field);
        });
        if (!DyyinGuestInstall(target,name,header,&originalHeader,"@","@")) imp_removeBlock(header);
    }

    Class cls=NSClassFromString(className);
    NSString *copyKey=[className stringByAppendingString:@".copyWithZone:"];
    if (![DyyinGuestInstalled containsObject:copyKey] && DyyinGuestSignature(cls,@selector(copyWithZone:),"@","^")) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^id(id object, NSZone *zone) {
            DyyinGuestCookieForRequest(object);
            id identity=objc_getAssociatedObject(object,&DyyinGuestCookieKey);
            id copy=((id (*)(id,SEL,NSZone *))original)(object,@selector(copyWithZone:),zone);

            if (copy && identity) objc_setAssociatedObject(copy,&DyyinGuestCookieKey,identity,OBJC_ASSOCIATION_RETAIN);
            return copy;
        });
        if (!DyyinGuestInstall(cls,@"copyWithZone:",replacement,&original,"@","^")) imp_removeBlock(replacement);
    }

    for (NSString *name in @[@"URL",@"urlString"])
        DyyinGuestObjectGetter(className,name,^id(id object,id value) {
            return DyyinGuestCookieForURL(object,value)!=nil ? DyyinGuestCleanURL(value) : value;
        });
    for (NSString *name in @[@"allHTTPHeaderFields"]) {
        DyyinGuestObjectGetter(className,name,^id(id object,id value) {
            NSString *cookie=DyyinGuestCookieForRequest(object);
            if (cookie==nil) return value;
            NSMutableDictionary *headers=[DyyinGuestHeaders(value,cookie) mutableCopy];

            if (!cookie.length) headers[@"cli_need_drop_request"]=@"1";
            return headers;
        });
    }
    DyyinGuestObjectGetter(className,@"params",^id(id object,id value) {
        return DyyinGuestCookieForRequest(object)!=nil ? DyyinGuestRequestParams(value,DyyinRead(object,@"URL")) : value;
    });
    DyyinGuestObjectGetter(className,@"HTTPBody",^id(id object,id value) {
        return DyyinGuestCookieForRequest(object)!=nil ? DyyinGuestRequestBody(value,DyyinRead(object,@"allHTTPHeaderFields"),DyyinRead(object,@"URL")) : value;
    });
    for (NSString *name in @[@"ttaccount_token",@"authCredentials",@"ttaccount_useTokenCluster"]) {
        DyyinGuestObjectGetter(className,name,^id(id object,id value) {
            return DyyinGuestCookieForRequest(object)!=nil ? nil : value;
        });
    }
    DyyinGuestBoolGetter(className,@"forceIgnore_X_TT_TOKEN",YES,YES);
}

static void DyyinGuestMessageFactory(NSString *className,NSString *name) {
    Class cls=object_getClass(NSClassFromString(className)); SEL sel=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    if ([DyyinGuestInstalled containsObject:key] || !DyyinGuestSignature(cls,sel,"@","@")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^id(id object,id config) {

        NSString *room=DyyinLiveContextRoomID(config);
        DyyinLiveIdentityAssociateRoom(config,room);
        id identity=room.length && DyyinLiveIdentityGuestForRoom(room) ? (id)DyyinGuestCookie() : (id)NSNull.null;
        id value=((id (*)(id,SEL,id))original)(object,sel,config);
        DyyinLiveIdentityAssociateRoom(value,room);

        if (value && room.length)
            objc_setAssociatedObject(value,&DyyinGuestMessageCookieKey,identity,OBJC_ASSOCIATION_RETAIN);
        return value;
    });
    if (!DyyinGuestInstall(cls,name,replacement,&original,"@","@")) imp_removeBlock(replacement);
}

static void DyyinGuestMessageParams(NSString *name, BOOL headers) {
    Class cls=NSClassFromString(@"IESLiveIMBaseActionCreator"); SEL sel=NSSelectorFromString(name);
    NSString *key=[@"IESLiveIMBaseActionCreator." stringByAppendingString:name];
    if ([DyyinGuestInstalled containsObject:key] || !DyyinGuestSignature(cls,sel,"@","@")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^id(id object,id context) {
        id value=((id (*)(id,SEL,id))original)(object,sel,context);
        if (!DyyinLiveIdentityGuestForObjects(object,context)) return value;
        if (headers) return DyyinGuestHeaders(value,DyyinGuestCookie());
        id sanitized=DyyinGuestParams(value);
        if (![sanitized isKindOfClass:NSDictionary.class]) return sanitized;
        NSMutableDictionary *params=[sanitized mutableCopy];

        for (NSString *field in @[@"user_id",@"user_unique_id",@"uid"])
            if (params[field]) params[field]=@"0";
        if (params[@"sec_user_id"]) params[@"sec_user_id"]=@"";
        return params;
    });
    if (!DyyinGuestInstall(cls,name,replacement,&original,"@","@")) imp_removeBlock(replacement);
}

static void DyyinGuestEntryGate(NSString *className, NSString *name) {
    Class cls=NSClassFromString(className); SEL sel=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    if ([DyyinGuestInstalled containsObject:key] || !DyyinGuestSignature(cls,sel,"v","@")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id object,id argument) {
        NSString *room=DyyinLiveContextRoomID(argument) ?: DyyinLiveContextRoomID(object);
        DyyinPrepareLiveCardIdentity(room);
        NSString *problem=DyyinLiveIdentityGuestForObjects(object,argument) ? DyyinLiveGuestConfigurationProblem() : nil;
        if (problem) {
            if ([argument respondsToSelector:NSSelectorFromString(@"cancelRoomAisle")])
                ((void (*)(id,SEL))objc_msgSend)(argument,NSSelectorFromString(@"cancelRoomAisle"));
            dispatch_async(dispatch_get_main_queue(),^{ DyyinShowToast(@"liveTools",problem,NO,NO); });
            return;
        }
        ((void (*)(id,SEL,id))original)(object,sel,argument);
    });
    if (!DyyinGuestInstall(cls,name,replacement,&original,"v","@")) imp_removeBlock(replacement);
}

static NSString *const DyyinGuestAudienceContextKey=@"dyyin.liveGuest.audienceContext";
static id DyyinGuestBeginAudience(id fragment) {
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    id previous=thread[DyyinGuestAudienceContextKey];
    NSString *room=DyyinIdentifier(DyyinRead(DyyinRead(fragment,@"room"),@"roomID"));
    BOOL guest=room.length && DyyinLiveIdentityHasRoom(room) && DyyinLiveIdentityGuestForRoom(room);
    thread[DyyinGuestAudienceContextKey]=@(guest);
    return previous;
}
static void DyyinGuestEndAudience(id previous) {
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    if (previous) thread[DyyinGuestAudienceContextKey]=previous;
    else [thread removeObjectForKey:DyyinGuestAudienceContextKey];
}
static BOOL DyyinGuestBuildingAudience(void) {
    return [NSThread.currentThread.threadDictionary[DyyinGuestAudienceContextKey] boolValue];
}
static void DyyinGuestInstallAudienceScope(void) {
    DyyinGuestObjectGetter(@"IESLiveUserServiceImpl",@"currentLoginUser",^id(id object,id value) {
        return DyyinGuestBuildingAudience() ? nil : value;
    });
    Class user=NSClassFromString(@"IESLiveUserServiceImpl");
    if (![DyyinGuestInstalled containsObject:@"IESLiveUserServiceImpl.isLogin"] && DyyinGuestSignature(user,NSSelectorFromString(@"isLogin"),"Bc","")) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^BOOL(id object) {
            return DyyinGuestBuildingAudience() ? NO : ((BOOL(*)(id,SEL))original)(object,NSSelectorFromString(@"isLogin"));
        });
        if (!DyyinGuestInstall(user,@"isLogin",replacement,&original,"Bc","")) imp_removeBlock(replacement);
    }
    Class cls=NSClassFromString(@"IESLiveAudienceRankListSwiftFragment");
    for (NSString *name in @[@"showAudienceRankList",@"showAudienceRankListWithCustomParam:",
        @"showLynxAudienceListWith:",@"showLynxAudienceListWith:customParam:useKrossRouter:"]) {
        NSString *key=[@"IESLiveAudienceRankListSwiftFragment." stringByAppendingString:name];
        if ([DyyinGuestInstalled containsObject:key]) continue;
        SEL sel=NSSelectorFromString(name); __block IMP original=NULL;
        const char *result; const char *args; id block;
        if ([name isEqualToString:@"showAudienceRankList"]) {
            result="v"; args="";
            block=^(id object) { id previous=DyyinGuestBeginAudience(object);
                @try { ((void(*)(id,SEL))original)(object,sel); }
                @finally { DyyinGuestEndAudience(previous); }
            };
        } else if ([name isEqualToString:@"showAudienceRankListWithCustomParam:"]) {
            result="@"; args="@";
            block=^id(id object,id params) { id previous=DyyinGuestBeginAudience(object);
                @try { return ((id(*)(id,SEL,id))original)(object,sel,params); }
                @finally { DyyinGuestEndAudience(previous); }
            };
        } else if ([name isEqualToString:@"showLynxAudienceListWith:"]) {
            result="v"; args="q";
            block=^(id object,long long kind) { id previous=DyyinGuestBeginAudience(object);
                @try { ((void(*)(id,SEL,long long))original)(object,sel,kind); }
                @finally { DyyinGuestEndAudience(previous); }
            };
        } else {
            result="@"; args="q@B";
            block=^id(id object,long long kind,id params,BOOL router) { id previous=DyyinGuestBeginAudience(object);
                @try { return ((id(*)(id,SEL,long long,id,BOOL))original)(object,sel,kind,params,router); }
                @finally { DyyinGuestEndAudience(previous); }
            };
        }
        if (!DyyinGuestSignature(cls,sel,result,args)) continue;
        IMP replacement=imp_implementationWithBlock(block);
        if (!DyyinGuestInstall(cls,name,replacement,&original,result,args)) imp_removeBlock(replacement);
    }
}

NSString *DyyinLiveGuestConfigurationProblem(void) {
    if (!DyyinLiveGuestNormalizeTTWID(DyyinString(@"liveTools.ttwid"))) return @"请先填写独立游客会话的 ttwid；不接受完整登录 Cookie。";
    BOOL json=DyyinGuestOriginalJSON || DyyinGuestOriginalJSONLevel;
    BOOL transport=YES,messages=YES;
    for (NSString *key in @[@"TTHttpRequestChromium.allHTTPHeaderFields",@"TTHttpRequestChromium.URL",
        @"TTHttpRequestChromium.HTTPBody",@"TTHttpRequestChromium.params",@"TTHttpRequest.forceIgnore_X_TT_TOKEN",
        @"TTHttpRequest.ttaccount_token",@"TTHttpRequest.authCredentials",@"TTHttpRequest.ttaccount_useTokenCluster",
        @"TTHttpRequestChromium.setUrlString:",@"TTHttpRequestChromium.urlString"])
        transport=transport && [DyyinGuestInstalled containsObject:key];
    for (NSString *key in @[@"IESLiveIMConfig.enableWS",@"IESLiveIMConfig.forceUseWS",@"IESLiveIMConfig.disableExtraLink",
        @"IESLiveIMConfig.useTwoWayBackup",@"IESLiveIMBaseActionCreator.useUnifiedClient",
        @"IESLiveIMConfig.configWithBizConfig:",@"IESLiveIMAppInfo.appInfoForUniversal:",@"IESLiveIMAppInfo.sessionId",
        @"IESLiveIMAppInfo.ttToken",@"IESLiveIMAppInfo.extraHeaders",@"HTSLiveMessageConfigImp.useUnifiedChannel",
        @"HTSLiveMessageConfigImp.enableExtraFrontier",@"HTSLiveMessageConfigImp.enableWS",
        @"HTSLiveMessageConfigImp.websocketFirst",@"HTSLiveMessageConfigImp.customParams",@"HTSLiveMessageConfigImp.customHeaders"])
        messages=messages && [DyyinGuestInstalled containsObject:key];
    if (!json || !DyyinGuestOriginalBinary || !transport || !messages)
        return @"当前版本的游客网络接口尚未匹配，请更新适配后再开启。";
    return nil;
}
void DyyinInstallLiveGuestHooks(void) {
    if (!DyyinGuestInstalled) DyyinGuestInstalled=[NSMutableSet set];
    Class manager=NSClassFromString(@"TTNetworkManagerChromium");
    DyyinGuestInstall(manager,@"buildJSONHttpTask:params:method:needCommonParams:headerField:requestSerializer:responseSerializer:autoResume:verifyRequest:isCustomizedCookie:callback:callbackWithResponse:dispatch_queue:entrySelector:",
        (IMP)DyyinGuestJSON,&DyyinGuestOriginalJSON,"@","@@@B@##BBB@@@:");
    DyyinGuestInstall(manager,@"buildJSONHttpTask:params:method:needCommonParams:commonParamLevel:headerField:requestSerializer:responseSerializer:autoResume:verifyRequest:isCustomizedCookie:callback:callbackWithResponse:dispatch_queue:entrySelector:",
        (IMP)DyyinGuestJSONLevel,&DyyinGuestOriginalJSONLevel,"@","@@@Bi@##BBB@@@:");
    DyyinGuestInstall(manager,@"buildBinaryHttpTask:params:method:needCommonParams:headerField:enableHttpCache:formerRequest:requestSerializer:responseSerializer:autoResume:isCustomizedCookie:headerCallback:dataCallback:callback:callbackWithResponse:redirectCallback:progress:dispatch_queue:entrySelector:",
        (IMP)DyyinGuestBinary,&DyyinGuestOriginalBinary,"@","@@@B@B@##BB@@@@@^@:");
    DyyinGuestRequestGetters(@"TTHttpRequest");
    DyyinGuestRequestGetters(@"TTHttpRequestChromium");
    DyyinGuestEntryGate(@"AWELiveNewPreStreamViewController",@"enterLiveRoom:");
    DyyinGuestEntryGate(@"IESLiveEnterRoomHandleManager",@"enterNewRoom:");

    DyyinGuestMessageFactory(@"IESLiveIMAppInfo",@"appInfoForUniversal:");
    DyyinGuestMessageFactory(@"IESLiveIMConfig",@"configWithBizConfig:");
    for (NSString *name in @[@"enableWS",@"enableExtraFrontier",@"useUnifiedChannel",@"websocketFirst"])
        DyyinGuestBoolGetter(@"HTSLiveMessageConfigImp",name,NO,NO);
    DyyinGuestObjectGetter(@"HTSLiveMessageConfigImp",@"customParams",^id(id object,id value) {
        return DyyinLiveIdentityGuestForObjects(object,nil) ?
            DyyinGuestRequestParams(value,@"https://webcast.amemv.com/webcast/im/fetch/") : value;
    });
    DyyinGuestObjectGetter(@"HTSLiveMessageConfigImp",@"customHeaders",^id(id object,id value) {
        return DyyinLiveIdentityGuestForObjects(object,nil) ? DyyinGuestHeaders(value,DyyinGuestCookie()) : value;
    });
    DyyinGuestBoolGetter(@"IESLiveIMConfig",@"enableWS",NO,NO);
    DyyinGuestBoolGetter(@"IESLiveIMConfig",@"forceUseWS",NO,NO);
    DyyinGuestBoolGetter(@"IESLiveIMConfig",@"disableExtraLink",YES,NO);
    DyyinGuestBoolGetter(@"IESLiveIMConfig",@"useTwoWayBackup",NO,NO);
    DyyinGuestBoolGetter(@"IESLiveIMBaseActionCreator",@"useUnifiedClient",NO,NO);
    Class creator=NSClassFromString(@"IESLiveIMBaseActionCreator");
    if (![DyyinGuestInstalled containsObject:@"IESLiveIMBaseActionCreator.useUnifiedClient:"] &&
        DyyinGuestSignature(creator,NSSelectorFromString(@"useUnifiedClient:"),"Bc","@")) {
        __block IMP originalUnified=NULL;
        IMP unified=imp_implementationWithBlock(^BOOL(id object,id config) {
            if (DyyinLiveIdentityGuestForObjects(object,config)) return NO;
            return ((BOOL (*)(id,SEL,id))originalUnified)(object,NSSelectorFromString(@"useUnifiedClient:"),config);
        });
        if (!DyyinGuestInstall(creator,@"useUnifiedClient:",unified,&originalUnified,"Bc","@")) imp_removeBlock(unified);
    }
    DyyinGuestBoolGetter(@"IESLiveIMByteLinkApiHandler",@"forceHttp",YES,NO);
    for (NSString *name in @[@"sessionId",@"ttToken"]) {
        DyyinGuestObjectGetter(@"IESLiveIMAppInfo",name,^id(__unused id object,id value) {
            return DyyinGuestCookieForMessageObject(object)!=nil ? @"" : value;
        });
    }
    DyyinGuestObjectGetter(@"IESLiveIMAppInfo",@"extraHeaders",^id(__unused id object,id value) {
        NSString *cookie=DyyinGuestCookieForMessageObject(object);
        return cookie!=nil ? DyyinGuestHeaders(value,cookie) : value;
    });
    DyyinGuestMessageParams(@"httpParams:",NO);
    DyyinGuestMessageParams(@"httpQuerys:",NO);
    DyyinGuestMessageParams(@"websocketParams:",NO);
    DyyinGuestMessageParams(@"websocketHeaders:",YES);
    DyyinGuestInstallAudienceScope();

}
