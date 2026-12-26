// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLivePreviewSession.h"
#include <math.h>

static double DyyinPreviewVerificationCooldown;
static BOOL DyyinPreviewVerificationValue(id value, NSUInteger depth) {
    if (!value || depth > 4) return NO;
    if ([value isKindOfClass:NSError.class]) {
        NSError *error=value;
        if (error.code==401 || error.code==403 || error.code==429) return YES;
        return DyyinPreviewVerificationValue(error.localizedDescription,depth+1) ||
            DyyinPreviewVerificationValue(error.userInfo,depth+1);
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        for (NSString *codeKey in @[@"status_code",@"code"]) {
            id code=[value objectForKey:codeKey];
            if (([code isKindOfClass:NSNumber.class] || [code isKindOfClass:NSString.class]) &&
                ([code integerValue]==401 || [code integerValue]==403 || [code integerValue]==429)) return YES;
        }
        for (NSString *key in @[@"status_msg",@"message",@"error",@"error_msg",@"prompt",@"description",
             NSLocalizedDescriptionKey,NSLocalizedFailureReasonErrorKey,NSUnderlyingErrorKey])
            if (DyyinPreviewVerificationValue([value objectForKey:key],depth+1)) return YES;
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *text=[value lowercaseString];
        for (NSString *marker in @[@"登录验证",@"环境存在风险",@"安全验证",@"验证码",@"请登录",@"访问频繁",
            @"频繁请求",@"请求频繁",@"操作频繁",@"操作过于频繁",@"环境异常",@"环境风险",@"验证后",
            @"验证失败",@"登录后",@"too many requests",@"rate limit",@"risk",@"captcha",@"verify login",@"login required",@"unauthorized",@"forbidden"])
            if ([text rangeOfString:marker].location!=NSNotFound) return YES;
    }
    return NO;
}
BOOL DyyinPreviewVerificationFailure(id value) { return DyyinPreviewVerificationValue(value,0); }

id<DyyinPreviewHostNodeV103> DyyinPreviewCanonicalHost(id<DyyinPreviewHostNodeV103> node) {
    id<DyyinPreviewHostNodeV103> host = node;

    for (id<DyyinPreviewHostNodeV103> current = node; current; current = [current dyyin_previewParent]) {
        if ([current dyyin_previewIsCell]) {
            if ([current dyyin_previewIsCard]) host = [current dyyin_previewContent];
            break;
        }
        if ([current dyyin_previewIsCard]) host = current;
    }
    return host;
}

BOOL DyyinPreviewNodeVisibleInHost(id<DyyinPreviewHostNodeV103> node, id<DyyinPreviewHostNodeV103> host) {
    if (!host) return NO;
    for (id<DyyinPreviewHostNodeV103> current = node; current; current = [current dyyin_previewParent]) {
        if (![current dyyin_previewIsVisible]) return NO;
        if (current == host) return YES;
    }
    return NO;
}

@implementation DyyinPreviewMountRegistryV103
- (instancetype)init {
    if ((self = [super init])) _mounts = [NSHashTable weakObjectsHashTable];
    return self;
}
- (id<DyyinPreviewMountV103>)mountForNode:(id<DyyinPreviewHostNodeV103>)node {
    id<DyyinPreviewHostNodeV103> host = DyyinPreviewCanonicalHost(node);
    if (!host) return nil;

    for (id<DyyinPreviewMountV103> previous in _mounts.allObjects) {
        id<DyyinPreviewHostNodeV103> previousHost = [previous previewHost];
        if (previousHost && previousHost != host && DyyinPreviewCanonicalHost(previousHost) == host) {
            [previous retirePreviewMount];
            if ([previousHost dyyin_previewMount] == previous) [previousHost dyyin_setPreviewMount:nil];
            [_mounts removeObject:previous];
        }
    }
    return [host dyyin_previewMount];
}
- (void)attachMount:(id<DyyinPreviewMountV103>)mount {
    id<DyyinPreviewHostNodeV103> host = [mount previewHost];
    if (!host || DyyinPreviewCanonicalHost(host) != host) { [mount retirePreviewMount]; return; }
    id<DyyinPreviewMountV103> previous = [self mountForNode:host];
    if (previous && previous != mount) { [previous retirePreviewMount]; [_mounts removeObject:previous]; }

    [host dyyin_setPreviewMount:mount];
    [_mounts addObject:mount];
}

- (NSArray *)allMounts { return _mounts.allObjects; }
- (BOOL)ownsMount:(id<DyyinPreviewMountV103>)mount {
    id<DyyinPreviewHostNodeV103> host = [mount previewHost];
    return host && DyyinPreviewCanonicalHost(host) == host && [host dyyin_previewMount] == mount;
}
@end

@interface DyyinPreviewRoomSessionV103 ()
@property(nonatomic, copy, readwrite) NSString *roomID;
@property(nonatomic, strong, readwrite) NSNumber *viewerCount;
@property(nonatomic, strong) NSNumber *lastModelCount;
@end
@implementation DyyinPreviewRoomSessionV103
@synthesize roomID = _roomID, viewerCount = _viewerCount, lastModelCount = _lastModelCount;
@synthesize roomStart = _roomStart, generation = _generation, requestInFlight = _requestInFlight, requestsSuspended = _requestsSuspended;
- (BOOL)bindRoomID:(NSString *)roomID {
    if ((_roomID == roomID) || [_roomID isEqualToString:roomID]) return NO;
    [self invalidateRequest];
    self.roomID = roomID;
    self.viewerCount = nil;
    self.lastModelCount = nil;
    _roomStart = 0;
    _failures = 0;
    _requestsSuspended = NO;
    _nextRequestAt = 0;
    return YES;
}
- (void)invalidateRequest {
    _generation++;
    _requestInFlight = NO;
}
- (void)observeModelCount:(NSNumber *)count start:(double)start {
    if (!_roomID.length) return;

    if (count && count.longLongValue >= 0 &&
        (!_viewerCount || ![_lastModelCount isEqualToNumber:count])) self.viewerCount = count;
    if (count) self.lastModelCount = count;
    if (!_roomStart && isfinite(start) && start > 0) _roomStart = start;
}
- (NSUInteger)beginRequestAt:(double)now interval:(double)interval {
    if (!_roomID.length || _requestInFlight || _requestsSuspended || !isfinite(now) || now < _nextRequestAt) return 0;
    @synchronized(DyyinPreviewRoomSessionV103.class) { if (now < DyyinPreviewVerificationCooldown) return 0; }
    _requestInFlight = YES;
    _nextRequestAt = now + (isfinite(interval) ? fmax(2, fmin(10, interval)) : 3);
    return ++_generation;
}
- (void)suspendRequestsForVerificationAt:(double)now {
    _requestsSuspended = YES;
    [self invalidateRequest];
    if (isfinite(now)) @synchronized(DyyinPreviewRoomSessionV103.class) {
        DyyinPreviewVerificationCooldown = fmax(DyyinPreviewVerificationCooldown, now + 600);
    }
}
- (BOOL)finishRequest:(NSUInteger)generation roomID:(NSString *)roomID
               count:(NSNumber *)count start:(double)start at:(double)now {
    if (!_requestInFlight || generation != _generation || ![_roomID isEqualToString:roomID]) return NO;
    _requestInFlight = NO;

    _generation++;
    BOOL validCount = count && count.longLongValue >= 0;
    BOOL validStart = isfinite(start) && start > 0;
    if (validCount) self.viewerCount = count;
    if (validStart) _roomStart = start;
    if (validCount || validStart) _failures = 0;
    else {
        _failures = MIN(_failures + 1, 4u);
        _nextRequestAt = now + fmin(30, pow(2, (double)_failures));
        if (_failures >= 3) _requestsSuspended = YES;
    }
    return YES;
}
@end
