// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCommentCharacter.h"
#import "DyyinCommentVisibility.h"
#import "DyyinCommentVisibilityView.h"
#import "DyyinCore.h"
#import "DyyinAccountScope.h"
#import <objc/runtime.h>
#import <objc/message.h>
#include <math.h>
#include <limits.h>
#include <string.h>

static NSUInteger DyyinVisibilityEpoch=1;
static NSMutableDictionary *DyyinVisibilityPending;
static NSMutableOrderedSet *DyyinVisibilitySeen;
static BOOL DyyinVisibilityHooked,DyyinVisibilityParameterHooked,DyyinVisibilityRequestHooked;
static char DyyinVisibilityParameterScopeKey,DyyinVisibilitySubmissionKey;
NSNotificationName const DyyinCommentVisibilityStatusChangedNotification=@"dyyin.CommentVisibilityStatusChanged";
static NSString *DyyinVisibilityLastStatus;
static NSDictionary *DyyinVisibilityLastStatusScope;
static NSObject *DyyinVisibilityLock(void) {
    static NSObject *lock;static dispatch_once_t once;
    dispatch_once(&once,^{ lock=[NSObject new]; });return lock;
}
static NSUInteger DyyinVisibilityCurrentEpoch(void) {
    @synchronized(DyyinVisibilityLock()) { return DyyinVisibilityEpoch; }
}
static void DyyinVisibilitySetScopedStatus(NSString *status,NSDictionary *scope) {
    @synchronized(DyyinVisibilityLock()) {
        if ([DyyinVisibilityLastStatus isEqual:status] &&
            (DyyinVisibilityLastStatusScope==scope || [DyyinVisibilityLastStatusScope isEqual:scope])) return;
        DyyinVisibilityLastStatus=[status copy];
        DyyinVisibilityLastStatusScope=[scope copy];
    }
    dispatch_async(dispatch_get_main_queue(),^{
        [NSNotificationCenter.defaultCenter postNotificationName:DyyinCommentVisibilityStatusChangedNotification object:nil];
    });
}
static void DyyinVisibilitySetStatus(NSString *status) { DyyinVisibilitySetScopedStatus(status,nil); }
static BOOL DyyinVisibilityStatusScopeCurrent(NSDictionary *scope) {
    return !scope || DyyinAccountScopeMatches(scope[@"account"],[scope[@"generation"] unsignedIntegerValue]);
}
NSString *DyyinCommentVisibilityStatus(void) {
    if (!DyyinBool(@"comments.visibilityEnabled")) return @"未开启";
    NSString *status;NSDictionary *scope;
    @synchronized(DyyinVisibilityLock()) {
        status=DyyinVisibilityLastStatus;scope=DyyinVisibilityLastStatusScope;
    }
    if (!DyyinVisibilityStatusScopeCurrent(scope)) return @"账号状态已变化，等待下一条评论发送成功";
    return status ?: @"正在接入评论发送，请稍候";
}
static NSString *DyyinVisibilityID(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    if (![(NSString *)value length] || [value length]>80 || [value isEqual:@"0"] ||
        [value rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location!=NSNotFound) return nil;
    return [value copy];
}
static BOOL DyyinVisibilityInteger(id value,long long *out) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    double number=[value doubleValue];
    if (!isfinite(number) || number<0 || number>=0x1p63 || floor(number)!=number) return NO;
    *out=[value longLongValue];return YES;
}
static BOOL DyyinVisibilityActive(void) {
    return DyyinBool(@"comments.visibilityEnabled") && UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
}
static BOOL DyyinVisibilityScope(NSDictionary *scope) {
    return DyyinVisibilityActive() && [scope[@"epoch"] unsignedIntegerValue]==DyyinVisibilityCurrentEpoch() &&
        DyyinAccountScopeMatches(scope[@"account"],[scope[@"generation"] unsignedIntegerValue]);
}
static NSDictionary *DyyinVisibilityCaptureScope(void) {
    if (!DyyinBool(@"comments.visibilityEnabled")) return nil;
    (void)DyyinAccountScopeCurrentID();NSUInteger generation=0;
    NSString *account=DyyinAccountScopeCaptureKnownID(&generation);
    if (!account.length) return nil;
    return @{@"account":account,@"generation":@(generation),@"epoch":@(DyyinVisibilityCurrentEpoch()),@"ticket":NSUUID.UUID.UUIDString};
}
static void DyyinVisibilityPresentResult(NSDictionary *scope,NSString *status,NSString *excerpt,BOOL haptic) {
    NSString *message=excerpt.length ? [NSString stringWithFormat:@"「%@」%@",excerpt,status] : status;
    NSUInteger epoch=DyyinVisibilityCurrentEpoch();
    dispatch_async(dispatch_get_main_queue(),^{
        BOOL (^current)(void)=^BOOL {
            return scope ? DyyinVisibilityScope(scope) : DyyinVisibilityActive() && epoch==DyyinVisibilityCurrentEpoch();
        };
        if (!current()) return;
        DyyinVisibilitySetScopedStatus(message,scope ? @{@"account":scope[@"account"],@"generation":scope[@"generation"]} : nil);
        DyyinShowCommentVisibilityToast(message,DyyinActiveWindow(),current,^{
            if (!haptic || !current()) return;
            UIImpactFeedbackGenerator *feedback=[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            [feedback prepare];[feedback impactOccurred];
        });
    });
}
static void DyyinVisibilityPresent(NSDictionary *scope,NSString *message,BOOL haptic) {
    DyyinVisibilityPresentResult(scope,message,nil,haptic);
}
static const char *DyyinVisibilityType(const char *type) {
    while (*type && strchr("rnNoORV",*type)) type++;return type;
}
static BOOL DyyinVisibilityObjectType(const char *type) {
    type=DyyinVisibilityType(type);return type[0]=='@' && (!type[1] || type[1]=='"');
}
struct DyyinVisibilityBlockLayout { void *isa;int flags,reserved;void (*invoke)(void *,...);void *descriptor; };
static NSUInteger DyyinVisibilityCallbackKind(id callback) {
    Class blockClass=NSClassFromString(@"NSBlock");
    if (!blockClass || ![callback isKindOfClass:blockClass]) return 0;
    struct DyyinVisibilityBlockLayout *block=(__bridge void *)callback;
    if (!block->invoke || !(block->flags&(1<<30)) || !block->descriptor) return 0;
    uint8_t *descriptor=(uint8_t *)block->descriptor+2*sizeof(unsigned long);
    if (block->flags&(1<<25)) descriptor+=2*sizeof(void *);
    const char *encoding=*(const char **)descriptor;if (!encoding) return 0;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:encoding];
        if (strcmp(DyyinVisibilityType(sig.methodReturnType),"v") || sig.numberOfArguments!=4 ||
            !DyyinVisibilityObjectType([sig getArgumentTypeAtIndex:2]) ||
            !DyyinVisibilityObjectType([sig getArgumentTypeAtIndex:3])) return 0;
        const char *first=DyyinVisibilityType([sig getArgumentTypeAtIndex:1]);
        if (DyyinVisibilityObjectType(first)) return 1;
        if (!strcmp(first,"B")) return 2;
        if (!strcmp(first,"c")) return 3;
    } @catch (__unused NSException *exception) {}
    return 0;
}
static BOOL DyyinVisibilityMethod(Class cls,SEL selector) {
    Method method=class_getClassMethod(cls,selector);if (!method) return NO;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        return !strcmp(DyyinVisibilityType(sig.methodReturnType),"v") && sig.numberOfArguments==4 &&
            DyyinVisibilityObjectType([sig getArgumentTypeAtIndex:2]) && !strcmp([sig getArgumentTypeAtIndex:3],"@?");
    } @catch (__unused NSException *exception) { return NO; }
}
static NSDictionary *DyyinVisibilitySnapshot(id model) {
    if (!DyyinBool(@"comments.visibilityEnabled")) return nil;
    NSDictionary *scope=objc_getAssociatedObject(model,&DyyinVisibilityParameterScopeKey) ?: DyyinVisibilityCaptureScope();
    if (scope && !DyyinVisibilityScope(scope)) return nil;
    NSString *aweme=DyyinVisibilityID(DyyinRead(model,@"awemeID"));
    if (!aweme) { DyyinVisibilityPresent(scope,@"评论检测未启动：未取得作品编号",NO);return nil; }

    for (NSString *key in @[@"generalItemID",@"serviceID"]) {
        id value=DyyinRead(model,key);
        if (value && value!=NSNull.null && ![value isEqual:@""] && ![value isEqual:@"0"]) {
            DyyinVisibilityPresent(scope,@"评论检测未启动：暂不支持此类评论区",NO);return nil;
        }
    }
    id root=DyyinRead(model,@"replyCommentID");
    NSString *reply=DyyinVisibilityID(root);
    if ((root && ![root isEqual:@""] && ![root isEqual:@"0"] && !reply) ||
        (!reply && DyyinVisibilityID(DyyinRead(model,@"replySubCommentID")))) {
        DyyinVisibilityPresent(scope,@"评论检测未启动：未取得所属回复列表",NO);return nil;
    }
    if (!scope) { DyyinVisibilityPresent(nil,@"评论检测未启动：账号未登录或正在切换",NO);return nil; }
    NSMutableDictionary *snapshot=[scope mutableCopy];snapshot[@"aweme"]=aweme;snapshot[@"reply"]=reply ?: @"";
    for (NSArray *pair in @[@[@"referString",@"refer"],@[@"itemToken",@"auth"]]) {
        id value=DyyinRead(model,pair[0]);if ([value isKindOfClass:NSString.class] && [value length]<=4096) snapshot[pair[1]]=[value copy];
    }
    id text=DyyinRead(DyyinRead(model,@"contentModel"),@"content");
    if ([text isKindOfClass:NSString.class]) snapshot[@"text"]=[text copy];
    return snapshot;
}
static id DyyinVisibilityPublishedComment(id value) {
    Class modelClass=NSClassFromString(@"AWECommentModel");
    if (modelClass && [value isKindOfClass:modelClass]) return value;
    Class responseClass=NSClassFromString(@"AWEPostCommentResponse");
    if (!responseClass || ![value isKindOfClass:responseClass]) return nil;
    long long status=0;if (!DyyinVisibilityInteger(DyyinRead(value,@"statusCode"),&status) || status) return nil;
    id comment=DyyinRead(value,@"comment");return modelClass && [comment isKindOfClass:modelClass] ? comment : nil;
}
static NSDictionary *DyyinVisibilityReceipt(NSDictionary *snapshot,id first,id second,id error,BOOL explicitSuccess) {
    if (!snapshot || error || [first isKindOfClass:NSError.class] || [second isKindOfClass:NSError.class]) return nil;
    @try {

        Class responseClass=NSClassFromString(@"AWEPostCommentResponse");
        for (id value in @[first ?: NSNull.null,second ?: NSNull.null]) if (responseClass && [value isKindOfClass:responseClass]) {
            long long status=0;if (!DyyinVisibilityInteger(DyyinRead(value,@"statusCode"),&status) || status) return nil;
            explicitSuccess=YES;
        }
        id comment=DyyinVisibilityPublishedComment(first) ?: DyyinVisibilityPublishedComment(second);
        NSString *cid=DyyinVisibilityID(DyyinRead(comment,@"commentID"));if (!cid && !explicitSuccess) return nil;
        NSString *aweme=DyyinVisibilityID(DyyinRead(comment,@"awemeID"));
        if (aweme && ![aweme isEqual:snapshot[@"aweme"]]) return nil;
        NSString *author=DyyinVisibilityID(DyyinRead(DyyinRead(comment,@"author") ?: DyyinRead(comment,@"commentAuthor"),@"userID"));
        if (author && ![author isEqual:snapshot[@"account"]]) return nil;
        NSMutableDictionary *receipt=[snapshot mutableCopy];receipt[@"cid"]=cid ?: @"";
        id text=DyyinRead(comment,@"content");if ([text isKindOfClass:NSString.class] && [text length]) receipt[@"text"]=[text copy];
        return receipt;
    } @catch (__unused NSException *exception) { return nil; }
}

@interface DyyinCommentVisibilityJobV103 : NSObject
@property(nonatomic,copy) NSDictionary *receipt;
@property(nonatomic,copy) NSString *key;
@property(nonatomic) NSUInteger requestSerial;
@property(nonatomic,copy) NSString *incompleteReason;
@end
@implementation DyyinCommentVisibilityJobV103 @end
static BOOL DyyinVisibilityCurrent(DyyinCommentVisibilityJobV103 *job) {
    return DyyinVisibilityPending[job.key]==job && DyyinVisibilityScope(job.receipt);
}
static NSString *DyyinVisibilityExcerpt(NSString *text) {
    if (![text isKindOfClass:NSString.class] || !text.length) return @"附件评论";
    static const NSUInteger limit=5;
    NSMutableString *preview=[NSMutableString new];
    NSCharacterSet *spaces=NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSUInteger shown=0; BOOL gap=NO;
    for (NSUInteger i=0;i<text.length;) {
        if ([spaces characterIsMember:[text characterAtIndex:i]]) { gap=shown>0; i++; continue; }
        if (shown+(gap ? 1 : 0)>=limit) return [preview stringByAppendingString:@"…"];
        if (gap) { [preview appendString:@" "]; shown++; gap=NO; }
        NSRange character=DyyinCommentCharacterRange(text,i);
        [preview appendString:[text substringWithRange:character]]; shown++; i=NSMaxRange(character);
    }
    return shown ? preview : @"附件评论";
}
static void DyyinVisibilityFinish(DyyinCommentVisibilityJobV103 *job,NSString *outcome) {
    if (DyyinVisibilityPending[job.key]!=job) return;
    BOOL current=DyyinVisibilityCurrent(job);
    [DyyinVisibilityPending removeObjectForKey:job.key];job.requestSerial++;
    if (!current || !outcome.length) return;
    DyyinVisibilityPresentResult(job.receipt,outcome,DyyinVisibilityExcerpt(job.receipt[@"text"]),YES);
}
static void DyyinVisibilityMarkIncomplete(DyyinCommentVisibilityJobV103 *job,NSString *reason) {
    if (!job.incompleteReason.length) job.incompleteReason=reason;
}
static void DyyinVisibilityResponse(DyyinCommentVisibilityJobV103 *job,id response,id error) {
    if (!DyyinVisibilityCurrent(job)) { DyyinVisibilityFinish(job,nil);return; }
    Class responseClass=NSClassFromString(@"AWECommentResponseModel");
    long long status=0;
    if (error || !responseClass || ![response isKindOfClass:responseClass] ||
        !DyyinVisibilityInteger(DyyinRead(response,@"statusCode"),&status) || status) {
        DyyinVisibilityFinish(job,@"暂无法判断（读取失败）");return;
    }
    id comments=DyyinRead(response,@"commentArray"),more=DyyinRead(response,@"hasMore");
    if (![comments isKindOfClass:NSArray.class] || [(NSArray *)comments count]>500 || ![more isKindOfClass:NSNumber.class]) {
        DyyinVisibilityFinish(job,@"暂无法判断（列表数据不完整）");return;
    }
    Class commentClass=NSClassFromString(@"AWECommentModel");
    for (id comment in comments) {
        NSString *cid=commentClass && [comment isKindOfClass:commentClass] ? DyyinVisibilityID(DyyinRead(comment,@"commentID")) : nil;
        if (!cid) { DyyinVisibilityMarkIncomplete(job,@"列表包含无法识别的评论");continue; }
        NSString *aweme=DyyinVisibilityID(DyyinRead(comment,@"awemeID"));
        if (aweme && ![aweme isEqual:job.receipt[@"aweme"]]) { DyyinVisibilityMarkIncomplete(job,@"列表包含其他作品的评论");continue; }
        if ([cid isEqual:job.receipt[@"cid"]]) {
            id authorModel=DyyinRead(comment,@"author") ?: DyyinRead(comment,@"commentAuthor");
            id authorValue=DyyinRead(authorModel,@"userID");
            NSString *author=DyyinVisibilityID(authorValue);
            if (authorValue && !author) { DyyinVisibilityFinish(job,@"暂无法判断（评论作者信息异常）");return; }
            if (author && ![author isEqual:job.receipt[@"account"]]) {
                DyyinVisibilityFinish(job,@"暂无法判断（评论编号匹配，但作者不一致）");return;
            }

            if ([DyyinRead(comment,@"commentContentHidden") boolValue]) {
                DyyinVisibilityFinish(job,@"本次列表可见（正文被隐藏）");return;
            }
            NSString *publishedText=job.receipt[@"text"];id returnedText=DyyinRead(comment,@"content");
            BOOL changed=[publishedText isKindOfClass:NSString.class] && publishedText.length &&
                [returnedText isKindOfClass:NSString.class] && ![publishedText isEqual:returnedText];
            NSString *status=changed ? @"\u672c\u6b21\u5217\u8868\u53ef\u89c1\uff08\u6b63\u6587\u4e0e\u53d1\u5e03\u56de\u6267\u4e0d\u540c\uff09" : @"\u672c\u6b21\u5217\u8868\u53ef\u89c1";
            DyyinVisibilityFinish(job,status);return;
        }
    }
    if ([DyyinRead(response,@"hasSliceData") boolValue]) DyyinVisibilityMarkIncomplete(job,@"接口返回分片列表");
    if ([DyyinRead(response,@"isMergeLotComment") boolValue]) DyyinVisibilityMarkIncomplete(job,@"合并评论列表尚未单独检索");
    if ([DyyinRead(response,@"hotsoonHasMore") boolValue]) DyyinVisibilityMarkIncomplete(job,@"还有其他来源评论未检索");
    if ([DyyinRead(response,@"foldedCommentsCount") longLongValue]>0) DyyinVisibilityMarkIncomplete(job,@"还有折叠评论未检索");
    id review=DyyinRead(response,@"reviewStatus");
    if (review && review!=NSNull.null) {
        Class reviewClass=NSClassFromString(@"AWECommentReviewStatusModel");
        long long reviewCode=0;id code=DyyinRead(review,@"statusCode");
        if (!reviewClass || ![review isKindOfClass:reviewClass] || [DyyinRead(review,@"reviewText") length] ||
            (code && (!DyyinVisibilityInteger(code,&reviewCode) || reviewCode))) DyyinVisibilityMarkIncomplete(job,@"接口返回评论审核提示");
    }
    NSString *outcome=job.incompleteReason.length ? [NSString stringWithFormat:@"暂无法判断（%@）",job.incompleteReason] : @"本次列表不可见";
    DyyinVisibilityFinish(job,outcome);
}
static void DyyinVisibilityRequest(DyyinCommentVisibilityJobV103 *job) {
    if (!DyyinVisibilityCurrent(job)) { DyyinVisibilityFinish(job,nil);return; }
    if (![job.receipt[@"cid"] length]) { DyyinVisibilityFinish(job,@"暂无法判断（未取得评论编号）");return; }
    BOOL reply=[job.receipt[@"reply"] length]>0;
    Class helper=NSClassFromString(@"AWECommentBaseDataHelper");
    Class requestClass=NSClassFromString(reply ? @"AWECommentReplyListRequestModel" : @"AWECommentListRequestModel");
    SEL selector=NSSelectorFromString(reply ? @"requestCommentReplyListWithModel:completion:" : @"requestCommentListWithModel:completion:");
    if (!requestClass || !DyyinVisibilityMethod(helper,selector)) { DyyinVisibilityFinish(job,@"暂无法判断（当前接口未适配）");return; }
    id request=[[requestClass alloc] init];
    BOOL configured=DyyinWrite(request,@"awemeID",job.receipt[@"aweme"]) &&
        DyyinWrite(request,@"offset",@0) && DyyinWrite(request,@"count",@50);
    if (reply) configured=configured && DyyinWrite(request,@"commentID",job.receipt[@"reply"]);
    if (job.receipt[@"refer"]) configured=configured && DyyinWrite(request,@"referString",job.receipt[@"refer"]);
    if (!reply && job.receipt[@"auth"]) configured=configured && DyyinWrite(request,@"authToken",job.receipt[@"auth"]);

    if (!configured) { DyyinVisibilityFinish(job,@"暂无法判断（请求模型未适配）");return; }
    NSUInteger serial=++job.requestSerial;
    DyyinVisibilitySetStatus(@"正在查询本次评论列表");
    void (^completion)(id,id)=^(id response,id error) {
        dispatch_async(dispatch_get_main_queue(),^{
            if (serial!=job.requestSerial) return;job.requestSerial++;
            @try { DyyinVisibilityResponse(job,response,error); }
            @catch (__unused NSException *exception) { DyyinVisibilityFinish(job,@"暂无法判断（列表格式异常）"); }
        });
    };
    @try { ((void (*)(id,SEL,id,id))objc_msgSend)(helper,selector,request,completion); }
    @catch (__unused NSException *exception) { DyyinVisibilityFinish(job,@"暂无法判断（请求异常）");return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (serial==job.requestSerial) DyyinVisibilityFinish(job,@"暂无法判断（读取超时）");
    });
}
static void DyyinVisibilityAccepted(NSDictionary *receipt) {
    if (!receipt) return;
    dispatch_async(dispatch_get_main_queue(),^{
        if (!DyyinVisibilityScope(receipt)) return;
        if (!DyyinVisibilityPending) DyyinVisibilityPending=[NSMutableDictionary new];
        if (!DyyinVisibilitySeen) DyyinVisibilitySeen=[NSMutableOrderedSet new];
        NSString *prefix=[NSString stringWithFormat:@"%@/%@/%@/%@/",receipt[@"account"],receipt[@"generation"],receipt[@"epoch"],receipt[@"aweme"]];
        NSString *ticket=[prefix stringByAppendingFormat:@"ticket:%@",receipt[@"ticket"]];
        NSString *key=[prefix stringByAppendingString:[receipt[@"cid"] length] ? receipt[@"cid"] : receipt[@"ticket"]];
        for (DyyinCommentVisibilityJobV103 *pending in DyyinVisibilityPending.allValues) {
            if ([pending.receipt[@"ticket"] isEqual:receipt[@"ticket"]] && [pending.key hasPrefix:prefix]) {

                if (![pending.receipt[@"cid"] length] && [receipt[@"cid"] length]) pending.receipt=receipt;
                [DyyinVisibilitySeen addObject:key];return;
            }
        }
        if ([DyyinVisibilitySeen containsObject:key] || [DyyinVisibilitySeen containsObject:ticket]) return;
        [DyyinVisibilitySeen addObject:key];[DyyinVisibilitySeen addObject:ticket];
        while (DyyinVisibilitySeen.count>256) [DyyinVisibilitySeen removeObjectAtIndex:0];
        if (DyyinVisibilityPending.count>=8) {
            DyyinVisibilityPresent(receipt,@"评论检测任务较多，本条暂未加入",NO);return;
        }
        DyyinCommentVisibilityJobV103 *job=[DyyinCommentVisibilityJobV103 new];job.receipt=receipt;job.key=key;
        DyyinVisibilityPending[key]=job;
        DyyinVisibilitySetStatus(@"已收到发布成功回执，等待8秒后检测");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{ DyyinVisibilityRequest(job); });
    });
}
static void DyyinVisibilityCancelAll(void) {
    NSUInteger cancelledEpoch;
    @synchronized(DyyinVisibilityLock()) { cancelledEpoch=DyyinVisibilityEpoch++; }
    DyyinDismissStaleCommentVisibilityToast();
    dispatch_async(dispatch_get_main_queue(),^{
        for (DyyinCommentVisibilityJobV103 *job in DyyinVisibilityPending.allValues)
            if ([job.receipt[@"epoch"] unsignedIntegerValue]<=cancelledEpoch) DyyinVisibilityFinish(job,nil);
    });
}

static IMP DyyinVisibilityRequestInitOriginal;

typedef id (*DyyinVisibilityRequestInitIMP)(id __attribute__((ns_consumed)),SEL,id) __attribute__((ns_returns_retained));
static id DyyinVisibilityRequestInit(id __attribute__((ns_consumed)) object,SEL selector,id model) __attribute__((ns_returns_retained));
static id DyyinVisibilityRequestInit(id __attribute__((ns_consumed)) object,SEL selector,id model) {
    NSDictionary *scope=objc_getAssociatedObject(model,&DyyinVisibilityParameterScopeKey);
    NSDictionary *snapshot=scope && DyyinVisibilityScope(scope) ? DyyinVisibilitySnapshot(model) : nil;
    id request=((DyyinVisibilityRequestInitIMP)DyyinVisibilityRequestInitOriginal)(object,selector,model);
    if (snapshot && request) {
        objc_setAssociatedObject(request,&DyyinVisibilitySubmissionKey,snapshot,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DyyinVisibilitySetStatus(@"已识别评论发送，等待发布结果");
    }
    return request;
}
static BOOL DyyinVisibilityInstanceMethod(Class cls,SEL selector,const char *result) {
    Method method=class_getInstanceMethod(cls,selector);if (!method) return NO;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        return sig.numberOfArguments==3 && !strcmp(DyyinVisibilityType(sig.methodReturnType),result) &&
            DyyinVisibilityObjectType([sig getArgumentTypeAtIndex:2]);
    } @catch (__unused NSException *exception) { return NO; }
}
static void DyyinVisibilityInstallModelHooks(void) {
    if (!DyyinVisibilityParameterHooked) {
        Class cls=NSClassFromString(@"AWECommentPublishParameterModel");SEL selector=NSSelectorFromString(@"setAwemeID:");
        if (DyyinVisibilityInstanceMethod(cls,selector,"v")) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id model,id value) {
                ((void (*)(id,SEL,id))original)(model,selector,value);
                NSDictionary *scope=DyyinVisibilityID(value) ? DyyinVisibilityCaptureScope() : nil;
                objc_setAssociatedObject(model,&DyyinVisibilityParameterScopeKey,scope,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            });
            DyyinVisibilityParameterHooked=DyyinHook(cls,selector,replacement,&original);
            if (!DyyinVisibilityParameterHooked) imp_removeBlock(replacement);
        }
        DyyinRecordHook(@"CommentVisibility.publishScope",DyyinVisibilityParameterHooked);
    }
    if (!DyyinVisibilityRequestHooked) {
        Class cls=NSClassFromString(@"AWESendCommentRequestModel");SEL selector=NSSelectorFromString(@"initWithPublishParameterModel:");
        if (DyyinVisibilityInstanceMethod(cls,selector,"@"))
            DyyinVisibilityRequestHooked=DyyinHook(cls,selector,(IMP)DyyinVisibilityRequestInit,&DyyinVisibilityRequestInitOriginal);
        DyyinRecordHook(@"CommentVisibility.nativeSuccessScope",DyyinVisibilityRequestHooked);
    }
}
static void DyyinVisibilityNativeSuccess(NSNotification *note) {
    if (!DyyinVisibilityActive()) return;
    Class requestClass=NSClassFromString(@"AWESendCommentRequestModel"),commentClass=NSClassFromString(@"AWECommentModel");
    id request=note.userInfo[@"sendCommentRequestModel"],comment=note.userInfo[@"responseCommentModel"];
    if (!requestClass || ![request isKindOfClass:requestClass]) return;
    NSDictionary *snapshot=objc_getAssociatedObject(request,&DyyinVisibilitySubmissionKey);
    if (!snapshot || !DyyinVisibilityScope(snapshot)) return;
    if (!commentClass || ![comment isKindOfClass:commentClass]) comment=nil;
    NSDictionary *receipt=DyyinVisibilityReceipt(snapshot,comment,nil,nil,YES);
    if (receipt) DyyinVisibilityAccepted(receipt);
    else DyyinVisibilityPresent(snapshot,@"评论已发送，暂无法检测（成功回执与发送信息不一致）",YES);
}
static void DyyinVisibilityInstallHook(void) {
    DyyinVisibilityInstallModelHooks();
    if (DyyinVisibilityHooked) return;
    Class cls=NSClassFromString(@"AWECommentBaseDataHelper");SEL selector=NSSelectorFromString(@"publishCommentWithModel:completion:");
    if (!DyyinVisibilityMethod(cls,selector)) { DyyinVisibilitySetStatus(@"尚未接入评论发送：当前接口未就绪");return; }
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id helper,id model,id callback) {
        NSDictionary *snapshot=DyyinVisibilitySnapshot(model);NSUInteger kind=snapshot ? DyyinVisibilityCallbackKind(callback) : 0;
        if (snapshot) DyyinRecordHook(@"CommentVisibility.publishCallbackABI",kind!=0);
        if (snapshot) {
            if (kind) DyyinVisibilitySetStatus(@"已识别评论发送，等待发布结果");
            else DyyinVisibilityPresent(snapshot,@"评论检测未启动：当前发布回调未适配",NO);
        }

        id completion=kind ? [callback copy] : nil;
        id wrapped=callback;
        if (kind==1) wrapped=[^(id first,id second,id error) {
            NSDictionary *receipt=DyyinVisibilityReceipt(snapshot,first,second,error,NO);
            if (!receipt) DyyinVisibilityPresent(snapshot,@"未收到有效的评论发布成功回执，本次未检测",NO);
            ((void (^)(id,id,id))completion)(first,second,error);DyyinVisibilityAccepted(receipt);
        } copy];
        else if (kind==2) wrapped=[^(_Bool success,id result,id error) {
            NSDictionary *receipt=success ? DyyinVisibilityReceipt(snapshot,result,nil,error,YES) : nil;
            if (!receipt) DyyinVisibilityPresent(snapshot,@"未收到有效的评论发布成功回执，本次未检测",NO);
            ((void (^)(_Bool,id,id))completion)(success,result,error);DyyinVisibilityAccepted(receipt);
        } copy];
        else if (kind==3) wrapped=[^(signed char success,id result,id error) {
            NSDictionary *receipt=success ? DyyinVisibilityReceipt(snapshot,result,nil,error,YES) : nil;
            if (!receipt) DyyinVisibilityPresent(snapshot,@"未收到有效的评论发布成功回执，本次未检测",NO);
            ((void (^)(signed char,id,id))completion)(success,result,error);DyyinVisibilityAccepted(receipt);
        } copy];
        ((void (*)(id,SEL,id,id))original)(helper,selector,model,wrapped);
    });
    DyyinVisibilityHooked=DyyinHook(object_getClass(cls),selector,replacement,&original);
    DyyinRecordHook(@"CommentVisibility.publish",DyyinVisibilityHooked);
    DyyinVisibilitySetStatus(DyyinVisibilityHooked ? @"已就绪，等待下一条评论发送成功" : @"尚未接入评论发送：安装失败");
    if (!DyyinVisibilityHooked) imp_removeBlock(replacement);
}
void DyyinInstallCommentVisibility(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        [NSNotificationCenter.defaultCenter addObserverForName:@"AWECommentDidPublishSuccessNotification" object:nil queue:nil usingBlock:^(NSNotification *note) { DyyinVisibilityNativeSuccess(note); }];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (key.length && ![key isEqual:@"comments.visibilityEnabled"]) return;
            if (!DyyinBool(@"comments.visibilityEnabled")) {
                DyyinVisibilityCancelAll();DyyinVisibilitySetStatus(@"未开启");
            } else dispatch_async(dispatch_get_main_queue(),^{
                if (DyyinVisibilityHooked) DyyinVisibilitySetStatus(@"已就绪，等待下一条评论发送成功");
                DyyinVisibilityInstallHook();
            });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            NSUInteger pending=DyyinVisibilityPending.count;
            DyyinVisibilityCancelAll();
            if (pending && DyyinBool(@"comments.visibilityEnabled")) {
                DyyinVisibilitySetStatus(@"本次检测已取消，等待下一条评论发送成功");
            }
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            if (DyyinBool(@"comments.visibilityEnabled")) DyyinVisibilityInstallHook();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinAccountScopeChangedNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            DyyinDismissStaleCommentVisibilityToast();
            dispatch_async(dispatch_get_main_queue(),^{
                BOOL cancelled=NO;
                for (DyyinCommentVisibilityJobV103 *job in DyyinVisibilityPending.allValues) if (!DyyinVisibilityCurrent(job)) { DyyinVisibilityFinish(job,nil);cancelled=YES; }
                NSDictionary *scope;
                @synchronized(DyyinVisibilityLock()) { scope=DyyinVisibilityLastStatusScope; }
                BOOL stale=!DyyinVisibilityStatusScopeCurrent(scope);

                if (stale || (cancelled && !scope && !DyyinVisibilityPending.count)) {
                    @synchronized(DyyinVisibilityLock()) {
                        if (scope!=DyyinVisibilityLastStatusScope) return;
                        DyyinVisibilitySetStatus(@"账号状态已变化，等待下一条评论发送成功");
                    }
                }
            });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if ([note.userInfo[NSLoadedClasses] containsObject:@"AWECommentBaseDataHelper"] ||
                [note.userInfo[NSLoadedClasses] containsObject:@"AWECommentPublishParameterModel"] ||
                [note.userInfo[NSLoadedClasses] containsObject:@"AWESendCommentRequestModel"])
                dispatch_async(dispatch_get_main_queue(),^{ DyyinVisibilityInstallHook(); });
        }];
    });
    DyyinVisibilityInstallHook();
}
