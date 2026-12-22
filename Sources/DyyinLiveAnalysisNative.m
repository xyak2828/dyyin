// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveAnalysisNative.h"
#import "DyyinLiveAnalysisModel.h"
#import "DyyinCore.h"
#import <stdatomic.h>

NSNotificationName const DyyinLANativeMessageNotification=@"DyyinLANativeMessageNotification";
static NSString *const LACaptureOwnKey=@"dyyin.LA.CaptureOwn";
static BOOL LAHas(id target, SEL selector, const char *result, const char *args) {
    NSMethodSignature *sig=[target methodSignatureForSelector:selector];
    if (!sig || sig.numberOfArguments!=strlen(args)+2 || !strchr(result,sig.methodReturnType[0])) return NO;
    for (NSUInteger i=0;i<strlen(args);i++) {
        const char *type=[sig getArgumentTypeAtIndex:i+2]; while (*type && strchr("rnNoORV",*type)) type++;
        if (*type!=args[i]) return NO;
    } return YES;
}
static id LAGet(id object,NSString *name) {
    SEL sel=NSSelectorFromString(name); if (!object || !LAHas(object,sel,"@","")) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,sel); } @catch (__unused NSException *e) { return nil; }
}
NSString *DyyinLANativeAPIOrigin(void) {
    id raw=LAGet(NSClassFromString(@"IESLiveHTTPClientWrapper"),@"getCurrentHostURL");
    NSString *text=[raw isKindOfClass:NSURL.class] ? [raw absoluteString] : DyyinLAText(raw);
    NSURLComponents *url=[NSURLComponents componentsWithString:text]; NSString *host=url.host.lowercaseString;
    BOOL known=[host isEqual:@"webcast.amemv.com"] || ([host hasPrefix:@"webcast"] && [host hasSuffix:@".douyin.com"]);
    if (!known || ![url.scheme.lowercaseString isEqual:@"https"] || url.user || url.password || (url.port && url.port.integerValue!=443))
        return @"https://webcast.amemv.com";
    url.path=@""; url.query=nil; url.fragment=nil; return url.string;
}
NSString *DyyinLANativeSecUserID(void) {
    NSString *owner=DyyinLAIdentifier(DyyinCurrentAccountID()); if (!owner) return @"";
    id service=LAGet(NSClassFromString(@"AWEUserService"),@"sharedService");
    for (NSString *selector in @[@"currentLoginUser",@"currentUser"]) {
        id user=LAGet(service,selector);
        NSString *uid=DyyinLAIdentifier(LAGet(user,@"userID")); id raw=LAGet(user,@"secUserID");
        NSString *sec=[raw isKindOfClass:NSString.class] ? raw : nil;
        if (![uid isEqual:owner] || !sec.length || ![owner isEqual:DyyinLAIdentifier(DyyinCurrentAccountID())]) continue;
        return sec;
    }
    return @"";
}
BOOL DyyinLANativeGet(NSString *path,NSDictionary *params,NSTimeInterval timeout,void (^reply)(id,NSError *),id *task) {
    if ([path isEqual:@"/webcast/ranklist/hour_detail/"]) {
        NSMutableDictionary *scoped=[params mutableCopy] ?: [NSMutableDictionary new];
        scoped[@"sec_user_id"]=DyyinLANativeSecUserID(); params=scoped;
    }
    Class cls=NSClassFromString(@"AWENetworkService"); SEL sel=NSSelectorFromString(@"getWithURLString:params:timeout:completion:");
    if (!LAHas(cls,sel,"@","@@d@")) return NO;
    @try {
        NSString *origin=[path isEqual:@"/webcast/ranklist/hot"] ? @"https://webcast.amemv.com" : DyyinLANativeAPIOrigin();
        NSThread.currentThread.threadDictionary[LACaptureOwnKey]=@YES;
        id request=((id (*)(id,SEL,id,id,double,id))objc_msgSend)(cls,sel,[origin stringByAppendingString:path],params,timeout,reply);
        [NSThread.currentThread.threadDictionary removeObjectForKey:LACaptureOwnKey];
        if (task) *task=request; return YES;
    } @catch (__unused NSException *e) { return NO; }
}
void DyyinLANativeCancel(id task) {
    SEL sel=NSSelectorFromString(@"cancel"); if (!LAHas(task,sel,"v","")) return;
    @try { ((void (*)(id,SEL))objc_msgSend)(task,sel); } @catch (__unused NSException *e) {}
}

static atomic_uint LAObservers, LAObservationEpoch;
static BOOL LASupportedMessage(NSString *method) {
    static NSSet *names; static dispatch_once_t once; dispatch_once(&once,^{
        names=[NSSet setWithArray:@[@"LinkMicMethod",@"WebcastLinkMicMethod",@"WebcastLinkMicBattleFinishMethod",@"WebcastGiftMessage",@"WebcastRoomRankMessage",@"WebcastBattleStatusMessage",@"WebcastLinkMicBattleMethod",@"WebcastLinkmicBattleMessage",
            @"WebcastLinkMicArmiesMethod",@"WebcastLinkMicArmiesMessage",@"WebcastLinkmicTeamfightMessage",@"WebcastLinkmicTeamfightScoreMessage",@"WebcastLinkerContributeMessage",
            @"WebcastRanklistHourEntranceMessage",@"WebcastRanklistHourMessage",@"WebcastHourRankMessage",@"WebcastLinkMicScoreMessage",@"WebcastBattleScoreMessage"]];
    }); return [names containsObject:method];
}
static void LAPublishNative(id message,unsigned epoch) {

    NSString *method=DyyinLAText(LAGet(message,@"method")); NSData *payload=nil; BOOL appSchema=YES;
    if (LASupportedMessage(method)) payload=LAGet(message,@"payload");
    else {
        id common=LAGet(message,@"common"); method=DyyinLAText(LAGet(common,@"method"));
        if (LASupportedMessage(method)) { payload=LAGet(message,@"data"); appSchema=YES; }
    }
    if (!LASupportedMessage(method) || ![payload isKindOfClass:NSData.class] || !payload.length || payload.length>4*1024*1024) return;
    NSData *copy=[payload copy];
    dispatch_async(dispatch_get_main_queue(),^{
        if (atomic_load(&LAObservers) && epoch==atomic_load(&LAObservationEpoch) && DyyinBool(@"liveAnalysis.enabled"))
            [NSNotificationCenter.defaultCenter postNotificationName:DyyinLANativeMessageNotification object:nil userInfo:@{@"method":method,@"payload":copy,@"appSchema":@(appSchema)}];
    });
}
static void LAObservePacket(id packet) {
    if (!atomic_load(&LAObservers)) return;
    unsigned epoch=atomic_load(&LAObservationEpoch);
    id list=[packet isKindOfClass:NSArray.class] ? packet : LAGet(LAGet(packet,@"object"),@"messagesArray");
    if (![list isKindOfClass:NSArray.class]) list=LAGet(packet,@"messages");
    if (![list isKindOfClass:NSArray.class]) return;
    NSUInteger budget=500; for (id message in list) { if (!budget--) break; LAPublishNative(message,epoch); }
}
void DyyinLANativeObserve(BOOL start) {
    if (start) DyyinLANativeCaptureInstall();

    if (start) atomic_fetch_add(&LAObservers,1);
    else if (atomic_load(&LAObservers)) { atomic_fetch_sub(&LAObservers,1); atomic_fetch_add(&LAObservationEpoch,1); }
    static dispatch_once_t once; dispatch_once(&once,^{
        for (NSArray *entry in @[@[@"IESLiveIMMessageNormalDispatcher",@"didRecievePacket:"],
                                 @[@"IESLiveIMMessageDispatcher",@"didRecieveMessages:"],
                                 @[@"IESLiveIMBaseDispatcher",@"didRecieveMessages:"]]) {
            Class cls=NSClassFromString(entry[0]); SEL sel=NSSelectorFromString(entry[1]); Method m=class_getInstanceMethod(cls,sel);
            char ret[12]={0}, arg[12]={0}; if (!m || method_getNumberOfArguments(m)!=3) continue;
            method_getReturnType(m,ret,sizeof(ret)); method_getArgumentType(m,2,arg,sizeof(arg)); if (ret[0]!='v' || arg[0]!='@') continue;
            __block IMP old=NULL; IMP replacement=imp_implementationWithBlock(^(id receiver,id packet) {
                LAObservePacket(packet); ((void (*)(id,SEL,id))old)(receiver,sel,packet);
            });
            BOOL ok=DyyinHook(cls,sel,replacement,&old); if (!ok) imp_removeBlock(replacement);
            DyyinRecordHook([NSString stringWithFormat:@"LiveAnalysis.%@.%@",entry[0],entry[1]],ok);
        }
    });
}

// ---- 原生请求捕获（1.1-24）----
// 42组探针全负后改思路：用户点「千钻贡献」页签时 App 自己必然发请求，
// hook AWENetworkService 记录最近20条 ranklist/audience/contribution 相关请求
// （route+白名单参数+status+ranks数+前3分值样本），诊断展示；
// 若响应带真实分值，realScores(uid->score) 供前20直接接入显示。
static NSMutableArray *LACaptureNativeRecords; // 1.1-25 原生/插件分开存，各保留20条，插件探针不挤出原生
static NSMutableArray *LACaptureOwnRecords;
static id LACaptureLock(void){ static id lock; static dispatch_once_t o; dispatch_once(&o,^{lock=[NSObject new];}); return lock; }
static BOOL LACaptureInstalled;
static BOOL LACaptureRelevant(NSString *url) {
    NSString *lower=url.lowercaseString;
    if (!lower.length) return NO;
    for (NSString *key in @[@"ranklist",@"audience",@"contribution",@"fansclub",@"fans_club",@"guard",@"guardian",@"star_guard",@"diamond",@"privilege",@"subscribe",@"member",@"vip",@"noble"])
        if ([lower containsString:key]) return YES;
    return NO;
}
static NSString *LACapturePath(NSString *url) {
    NSURLComponents *parts=[NSURLComponents componentsWithString:url ?: @""];
    return parts.path.length ? parts.path : (url.length>120 ? [url substringToIndex:120] : url ?: @"");
}
static NSDictionary *LACaptureParams(id params, NSString *url) {
    NSMutableDictionary *kept=[NSMutableDictionary new];
    NSArray *keys=@[@"rank_type",@"ranklist_type",@"req_from",@"count",@"offset",@"room_id",@"anchor_id",@"tab_type",@"type",@"tab",@"scene",@"source",@"open",@"buy_type",@"identity_type",@"subscribe_type",@"period_type",@"member_type",@"entrance_type",@"package_type",@"duration_type"];
    if ([params isKindOfClass:NSDictionary.class])
        for (NSString *key in keys) { NSString *v=DyyinLAText(params[key]); if (v.length) kept[key]=v; }
    if (!kept.count) { // 参数可能拼在 URL query 里
        for (NSURLQueryItem *item in [NSURLComponents componentsWithString:url ?: @""].queryItems)
            if ([keys containsObject:item.name] && item.value.length) kept[item.name]=item.value;
    }
    return kept;
}
static id LACaptureField(id object, NSArray *names) {
    if ([object isKindOfClass:NSDictionary.class]) {
        for (NSString *name in names) if (object[name]) return object[name];
        return nil;
    }
    for (NSString *name in names) { id v=LAGet(object,name); if (v) return v; }
    return nil;
}
static NSArray *LACaptureRanks(id response) {
    id root=response;
    if ([root isKindOfClass:NSData.class])
        root=[NSJSONSerialization JSONObjectWithData:root options:0 error:nil];
    id data=LACaptureField(root,@[@"data"]) ?: root;
    id ranks=LACaptureField(data,@[@"ranks",@"list",@"rank_list",@"audience_ranks",@"contribution_list"]);
    if (![ranks isKindOfClass:NSArray.class]) ranks=LACaptureField(root,@[@"ranks",@"list"]);
    return [ranks isKindOfClass:NSArray.class] ? ranks : @[];
}

// 1.1-26 星守护捕获：探针登记查询对象uid，捕获记录标注响应是否含目标uid与守护证据字段，
// 用户点「星守护」页签时 App 自己发的请求 route/params/ranks/目标出现与否一并留痕。
static NSString *LACaptureTargetUID;
void DyyinLANativeCaptureSetTargetUID(NSString *uid) {
    @synchronized (LACaptureLock()) { LACaptureTargetUID=[uid copy]; }
}
// 1.1-34 会员类型字段扫描：buy_type/identity/expire/annual/year/month/level等命中处脱敏记录。
// 数字/布尔原样；字符串：URL只留path+参数名，纯数字长串只留末2位，其余截断60字。不记token/cookie/完整uid。
static NSString *LACaptureMemberValue(id child) {
    if ([child isKindOfClass:NSNumber.class]) return [child stringValue];
    if (![child isKindOfClass:NSString.class]) return nil;
    NSString *text=child;
    if ([text containsString:@"://"]) {
        NSURLComponents *parts=[NSURLComponents componentsWithString:text];
        NSMutableArray *names=[NSMutableArray array];
        for (NSURLQueryItem *item in parts.queryItems) if (![names containsObject:item.name]) [names addObject:item.name];
        return [NSString stringWithFormat:@"%@://%@%@?[%@]",parts.scheme?:@"?",parts.host?:@"?",
            parts.path.length?parts.path:@"/",[names componentsJoinedByString:@","]];
    }
    if (text.length>=8 && [text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location==NSNotFound)
        return [NSString stringWithFormat:@"数字串len%lu末2位%@",(unsigned long)text.length,[text substringFromIndex:text.length-2]];
    return text.length>60 ? [text substringToIndex:60] : text;
}
static BOOL LACaptureMemberKey(NSString *lower) {
    for (NSString *marker in @[@"buy_type",@"buytype",@"identity",@"subscribe_type",@"subscribetype",
            @"period",@"expire",@"annual",@"year",@"month",@"member_type",@"membertype",@"is_member",
            @"ismember",@"valid",@"duration",@"package",@"sku",@"product",@"member_level",@"memberlevel",
            @"subscribe_level",@"subscribelevel",@"start_time",@"starttime",@"end_time",@"endtime",
            @"member_count",@"membercount",@"entrance",@"schema",@"tracking"])
        if ([lower containsString:marker]) return YES;
    return NO;
}
static void LACaptureScan(id value, NSString *target, NSUInteger depth, NSUInteger *budget,
                          BOOL *targetFound, NSMutableArray *guardMarks) {
    if (!value || value==NSNull.null || depth>6 || !*budget) return;
    (*budget)--;
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) { if (!*budget) break; LACaptureScan(item,target,depth+1,budget,targetFound,guardMarks); }
        return;
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        for (id key in value) {
            if (![key isKindOfClass:NSString.class]) continue;
            id child=value[key]; NSString *lower=[key lowercaseString];
            if (target.length && ([lower isEqual:@"id"]||[lower isEqual:@"id_str"]||[lower isEqual:@"user_id"]||[lower isEqual:@"uid"])) {
                NSString *text=DyyinLAIdentifier(child);
                if ([text isEqual:target]) *targetFound=YES;
            }
            if (([lower containsString:@"guard"]||[lower isEqual:@"is_sign_up_guard"]) && guardMarks.count<6 &&
                ([child isKindOfClass:NSNumber.class]||[child isKindOfClass:NSString.class])) {
                NSString *mark=[NSString stringWithFormat:@"%@=%@",key,child];
                if (![guardMarks containsObject:mark]) [guardMarks addObject:mark];
            }
            // 1.1-34 会员字段命中（上限24条，敏感键跳过）。
            if (LACaptureMemberKey(lower) &&
                ![lower containsString:@"token"] && ![lower containsString:@"cookie"] &&
                ([child isKindOfClass:NSNumber.class]||[child isKindOfClass:NSString.class])) {
                NSUInteger memberCount=0;
                for (NSString *m in guardMarks) if ([m hasPrefix:@"会员:"]) memberCount++;
                if (memberCount<24) {
                    NSString *mark=[NSString stringWithFormat:@"会员:%@=%@",key,LACaptureMemberValue(child)];
                    if (![guardMarks containsObject:mark]) [guardMarks addObject:mark];
                }
            }
            LACaptureScan(child,target,depth+1,budget,targetFound,guardMarks);
            if (!*budget) return;
        }
        return;
    }
    // 模型对象：只读守护相关属性，避免全量遍历。
    if (depth<3) for (NSString *name in @[@"userGuardStatus",@"guardExpiredTime",@"isSignUpGuard",@"guardStatus"]) {
        id child=LAGet(value,name);
        if ([child isKindOfClass:NSNumber.class] && guardMarks.count<6) {
            NSString *mark=[NSString stringWithFormat:@"%@=%@",name,child];
            if (![guardMarks containsObject:mark]) [guardMarks addObject:mark];
        }
    }
}
static void LACaptureRecord(NSString *source, NSString *selector, NSString *url, id params, BOOL own, id first, id second) {
    @try {
        id response=[first isKindOfClass:NSError.class] ? second : first;
        NSError *error=[first isKindOfClass:NSError.class] ? first : ([second isKindOfClass:NSError.class] ? second : nil);
        id parsed=response;
        if ([parsed isKindOfClass:NSData.class])
            parsed=[NSJSONSerialization JSONObjectWithData:parsed options:0 error:nil];
        NSString *status=DyyinLAInteger(LACaptureField(parsed,@[@"status_code",@"statusCode",@"code"]));
        NSArray *ranks=LACaptureRanks(response);
        NSMutableArray *samples=[NSMutableArray new];
        NSMutableDictionary *realScores=[NSMutableDictionary new];
        NSMutableSet *scoreSet=[NSMutableSet set]; BOOL real=NO;
        for (NSUInteger i=0;i<ranks.count;i++) {
            id row=ranks[i];
            NSString *score=DyyinLAInteger(LACaptureField(row,@[@"score",@"contribution",@"diamond_count",@"value"]));
            NSString *exact=DyyinLAInteger(LACaptureField(row,@[@"exactly_score",@"exactlyScore"]));
            NSString *desc=DyyinLAText(LACaptureField(row,@[@"score_description",@"scoreDescription"]));
            if (i<3) [samples addObject:[NSString stringWithFormat:@"#%lu score=%@ exactly=%@ desc=%@",
                (unsigned long)(i+1),score ?: @"-",exact.length?exact:@"空",desc.length?desc:@"空"]];
            if (exact.length && strtoull(exact.UTF8String,NULL,10)>0) real=YES;
            if (desc.length && DyyinLAInteger(desc).length && strtoull(desc.UTF8String,NULL,10)>1) real=YES;
            if (score.length) [scoreSet addObject:score];
            NSString *value=exact.length && strtoull(exact.UTF8String,NULL,10)>0 ? exact :
                (desc.length && DyyinLAInteger(desc).length && strtoull(desc.UTF8String,NULL,10)>1 ? DyyinLAInteger(desc) : score);
            id user=LACaptureField(row,@[@"user",@"simple_user"]) ?: row;
            NSString *uid=DyyinLAIdentifier(LACaptureField(user,@[@"id_str",@"id",@"user_id",@"uid"]));
            if (uid && value.length && strtoull(value.UTF8String,NULL,10)>9) realScores[uid]=value;
        }
        if (scoreSet.count>=2) {
            uint64_t max=0; for (NSString *v in scoreSet) max=MAX(max,strtoull(v.UTF8String,NULL,10));
            if (max>9) real=YES;
        }
        if (!real) [realScores removeAllObjects];
        NSString *target; @synchronized (LACaptureLock()) { target=[LACaptureTargetUID copy]; }
        BOOL targetFound=NO; NSMutableArray *guardMarks=[NSMutableArray new];
        NSUInteger scanBudget=own?0:2000; // 1.1-27 插件自身请求不扫描，避免干扰探针 completion
        if (!own) LACaptureScan(parsed ?: response,target,0,&scanBudget,&targetFound,guardMarks);
        NSMutableArray *memberMarks=[NSMutableArray new], *pureGuard=[NSMutableArray new];
        for (NSString *mark in guardMarks)
            if ([mark hasPrefix:@"会员:"]) [memberMarks addObject:[mark substringFromIndex:3]];
            else [pureGuard addObject:mark];
        NSMutableArray *paramNames=[NSMutableArray new];
        if ([params isKindOfClass:NSDictionary.class])
            for (id k in params) if ([k isKindOfClass:NSString.class]) [paramNames addObject:k];
        for (NSURLQueryItem *item in [NSURLComponents componentsWithString:url ?: @""].queryItems)
            if (![paramNames containsObject:item.name]) [paramNames addObject:item.name];
        NSDictionary *record=@{@"time":NSDate.date,@"source":source ?: @"",@"selector":selector ?: @"",@"path":LACapturePath(url),
            @"params":LACaptureParams(params,url),@"own":@(own),
            @"paramNames":[paramNames componentsJoinedByString:@","],
            @"memberMarks":[memberMarks componentsJoinedByString:@" "],
            @"status":error ? [NSString stringWithFormat:@"err%ld",(long)error.code] : (status ?: @"无"),
            @"ranks":@(ranks.count),@"samples":[samples componentsJoinedByString:@" | "],
            @"real":@(real),@"realScores":realScores.copy,
            @"targetSet":@(target.length>0),@"targetFound":@(targetFound),
            @"guardMarks":[pureGuard componentsJoinedByString:@" "],
            @"responseClass":response ? NSStringFromClass([response class]) : @"nil"};
        @synchronized (LACaptureLock()) {
            NSMutableArray *bucket = own ? LACaptureOwnRecords : LACaptureNativeRecords;
            if (!bucket) { bucket=[NSMutableArray new]; if (own) LACaptureOwnRecords=bucket; else LACaptureNativeRecords=bucket; }
            [bucket addObject:record];
            while (bucket.count>(own?20:50)) [bucket removeObjectAtIndex:0]; // 1.1-26 原生桶50条
        }
    } @catch (__unused NSException *e) {}
}
NSArray<NSDictionary *> *DyyinLANativeCapturedRequests(void) {
    // 原生记录优先展示，插件记录在后；两桶各保留最近20条互不挤出。
    @synchronized (LACaptureLock()) {
        NSMutableArray *all=[NSMutableArray array];
        [all addObjectsFromArray:LACaptureNativeRecords ?: @[]];
        [all addObjectsFromArray:LACaptureOwnRecords ?: @[]];
        return all.copy;
    }
}
BOOL DyyinLANativeCaptureInstalled(void) { return LACaptureInstalled; }
typedef id (*LACaptureIMP4)(id,SEL,id,id,id,id);
typedef id (*LACaptureIMPTimeout)(id,SEL,id,id,double,id);
typedef id (*LACaptureIMPBool)(id,SEL,id,id,BOOL,id);
static LACaptureIMPTimeout LACaptureOrigTimeout;
static LACaptureIMP4 LACaptureOrigModelGet,LACaptureOrigModelPost;
static LACaptureIMPBool LACaptureOrigCommon;
static id LACaptureReply(SEL selector,id url,id params,id completion) {
    NSString *urlText=[url isKindOfClass:NSString.class] ? url : ([url isKindOfClass:NSURL.class] ? [url absoluteString] : nil);
    if (!completion || !urlText.length) return completion;
    BOOL own=[NSThread.currentThread.threadDictionary[LACaptureOwnKey] boolValue];
    // 1.1-26 原生请求全部记录（只记route+白名单参数+status，不记敏感头），
    // 星守护名单请求route未知、关键词抓不到；插件请求仍只记相关关键词防刷屏。
    if (own && !LACaptureRelevant(urlText)) return completion;
    NSString *name=NSStringFromSelector(selector);
    void (^host)(id,id)=[completion copy];
    return [^(id first,id second){
        LACaptureRecord(@"AWENetworkService",name,urlText,params,own,first,second);
        if (host) host(first,second);
    } copy];
}
static id LACaptureTimeout(id o,SEL s,id u,id p,double t,id c){ return LACaptureOrigTimeout(o,s,u,p,t,LACaptureReply(s,u,p,c)); }
static id LACaptureModelGet(id o,SEL s,id u,id p,id m,id c){ return LACaptureOrigModelGet(o,s,u,p,m,LACaptureReply(s,u,p,c)); }
static id LACaptureModelPost(id o,SEL s,id u,id p,id m,id c){ return LACaptureOrigModelPost(o,s,u,p,m,LACaptureReply(s,u,p,c)); }
static id LACaptureCommon(id o,SEL s,id u,id p,BOOL n,id c){ return LACaptureOrigCommon(o,s,u,p,n,LACaptureReply(s,u,p,c)); }
typedef id (*LACaptureIMP3)(id,SEL,id,id,id);
typedef id (*LACaptureIMP5)(id,SEL,id,id,id,id);
static LACaptureIMP3 LACaptureOrigGet3,LACaptureOrigPost3;
static LACaptureIMP4 LACaptureOrigGetH,LACaptureOrigPostH;
static LACaptureIMP5 LACaptureOrigReq;
static id LACaptureGet3(id o,SEL s,id u,id p,id c){ return LACaptureOrigGet3(o,s,u,p,LACaptureReply(s,u,p,c)); }
static id LACapturePost3(id o,SEL s,id u,id p,id c){ return LACaptureOrigPost3(o,s,u,p,LACaptureReply(s,u,p,c)); }
static id LACaptureGetH(id o,SEL s,id u,id p,id h,id c){ return LACaptureOrigGetH(o,s,u,p,h,LACaptureReply(s,u,p,c)); }
static id LACapturePostH(id o,SEL s,id u,id p,id h,id c){ return LACaptureOrigPostH(o,s,u,p,h,LACaptureReply(s,u,p,c)); }
static id LACaptureReq(id o,SEL s,id u,id p,id m,id c){ return LACaptureOrigReq(o,s,u,p,m,LACaptureReply(s,u,p,c)); }
typedef id (*LASessionIMP)(id,SEL,id,id);
static LASessionIMP LASessionOrigReq,LASessionOrigURL;
static id LASessionWrap(SEL sel,NSString *url,id completion){
    if (!completion || !url.length) return completion;
    if (!LACaptureRelevant(url)) return completion;
    BOOL own=[NSThread.currentThread.threadDictionary[LACaptureOwnKey] boolValue];
    void (^host)(id,id,id)=[completion copy]; NSString *name=NSStringFromSelector(sel);
    return [^(id data,id response,id error){
        LACaptureRecord(@"NSURLSession",name,url,nil,own,data,error);
        if (host) host(data,response,error);
    } copy];
}
static id LASessionReq(id o,SEL s,id req,id c){
    NSString *url=[req isKindOfClass:NSURLRequest.class] ? [[(NSURLRequest *)req URL] absoluteString] : nil;
    return LASessionOrigReq(o,s,req,LASessionWrap(s,url,c));
}
static id LASessionURL(id o,SEL s,id url,id c){
    NSString *text=[url isKindOfClass:NSURL.class] ? [url absoluteString] : nil;
    return LASessionOrigURL(o,s,url,LASessionWrap(s,text,c));
}
void DyyinLANativeCaptureInstall(void) {
    static dispatch_once_t once; dispatch_once(&once,^{
        Class cls=NSClassFromString(@"AWENetworkService");
        if (cls) {
            struct { NSString *name; IMP replacement; IMP *original; NSUInteger args; } hooks[]={
                {@"getWithURLString:params:timeout:completion:",(IMP)LACaptureTimeout,(IMP *)&LACaptureOrigTimeout,6},
                {@"getWithURLString:params:modelClass:completion:",(IMP)LACaptureModelGet,(IMP *)&LACaptureOrigModelGet,6},
                {@"postWithURLString:params:modelClass:completion:",(IMP)LACaptureModelPost,(IMP *)&LACaptureOrigModelPost,6},
                {@"getWithURLString:params:needCommonParams:completion:",(IMP)LACaptureCommon,(IMP *)&LACaptureOrigCommon,6},
                {@"getWithURLString:params:completion:",(IMP)LACaptureGet3,(IMP *)&LACaptureOrigGet3,5},
                {@"postWithURLString:params:completion:",(IMP)LACapturePost3,(IMP *)&LACaptureOrigPost3,5},
                {@"getWithURLString:params:headers:completion:",(IMP)LACaptureGetH,(IMP *)&LACaptureOrigGetH,6},
                {@"postWithURLString:params:headers:completion:",(IMP)LACapturePostH,(IMP *)&LACaptureOrigPostH,6},
                {@"requestWithURLString:params:method:completion:",(IMP)LACaptureReq,(IMP *)&LACaptureOrigReq,6}};
            for (NSUInteger i=0;i<9;i++) {
                SEL sel=NSSelectorFromString(hooks[i].name);
                Method m=class_getClassMethod(cls,sel);
                if (!m || method_getNumberOfArguments(m)!=hooks[i].args) continue;
                if (DyyinHook(object_getClass(cls),sel,hooks[i].replacement,hooks[i].original)) LACaptureInstalled=YES;
                DyyinRecordHook([NSString stringWithFormat:@"LiveAnalysis.Capture.%@",hooks[i].name],*hooks[i].original!=NULL);
            }
        }
        // NSURLSession completion 入口（实例方法）
        struct { NSString *name; IMP replacement; IMP *original; } sessionHooks[]={
            {@"dataTaskWithRequest:completionHandler:",(IMP)LASessionReq,(IMP *)&LASessionOrigReq},
            {@"dataTaskWithURL:completionHandler:",(IMP)LASessionURL,(IMP *)&LASessionOrigURL}};
        for (NSUInteger i=0;i<2;i++) {
            SEL sel=NSSelectorFromString(sessionHooks[i].name);
            Method m=class_getInstanceMethod(NSURLSession.class,sel);
            if (!m || method_getNumberOfArguments(m)!=4) continue;
            if (DyyinHook(NSURLSession.class,sel,sessionHooks[i].replacement,sessionHooks[i].original)) LACaptureInstalled=YES;
            DyyinRecordHook([NSString stringWithFormat:@"LiveAnalysis.Capture.NSURLSession.%@",sessionHooks[i].name],*sessionHooks[i].original!=NULL);
        }
    });
}
