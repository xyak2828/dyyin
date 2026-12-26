// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT BOOL DyyinPreviewVerificationFailure(id value);

@protocol DyyinPreviewHostNodeV103 <NSObject>
- (id<DyyinPreviewHostNodeV103>)dyyin_previewParent;
- (id<DyyinPreviewHostNodeV103>)dyyin_previewContent;
- (BOOL)dyyin_previewIsCard;
- (BOOL)dyyin_previewIsCell;
- (BOOL)dyyin_previewIsScroll;
- (BOOL)dyyin_previewIsVisible;
- (id)dyyin_previewMount;
- (void)dyyin_setPreviewMount:(id)mount;
@end
FOUNDATION_EXPORT id<DyyinPreviewHostNodeV103> DyyinPreviewCanonicalHost(id<DyyinPreviewHostNodeV103> node);
FOUNDATION_EXPORT BOOL DyyinPreviewNodeVisibleInHost(id<DyyinPreviewHostNodeV103> node, id<DyyinPreviewHostNodeV103> host);

@protocol DyyinPreviewMountV103 <NSObject>
- (id<DyyinPreviewHostNodeV103>)previewHost;
- (void)retirePreviewMount;
@end
@interface DyyinPreviewMountRegistryV103 : NSObject {
    NSHashTable *_mounts;
}
- (id<DyyinPreviewMountV103>)mountForNode:(id<DyyinPreviewHostNodeV103>)node;
- (void)attachMount:(id<DyyinPreviewMountV103>)mount;
- (BOOL)ownsMount:(id<DyyinPreviewMountV103>)mount;
- (NSArray *)allMounts;
@end

@interface DyyinPreviewRoomSessionV103 : NSObject {
    NSString *_roomID;
    NSNumber *_viewerCount, *_lastModelCount;
    double _roomStart, _nextRequestAt;
    NSUInteger _generation, _failures;
    BOOL _requestInFlight, _requestsSuspended;
}
@property(nonatomic, copy, readonly) NSString *roomID;
@property(nonatomic, strong, readonly) NSNumber *viewerCount;
@property(nonatomic, readonly) double roomStart;
@property(nonatomic, readonly) NSUInteger generation;
@property(nonatomic, readonly) BOOL requestInFlight;
@property(nonatomic, readonly) BOOL requestsSuspended;
- (void)suspendRequestsForVerificationAt:(double)now;
- (BOOL)bindRoomID:(NSString *)roomID;
- (void)invalidateRequest;
- (void)observeModelCount:(NSNumber *)count start:(double)start;
- (NSUInteger)beginRequestAt:(double)now interval:(double)interval;
- (BOOL)finishRequest:(NSUInteger)generation roomID:(NSString *)roomID
               count:(NSNumber *)count start:(double)start at:(double)now;
@end
