// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT BOOL DyyinPreviewVerificationFailure(id value);

@protocol DyyinPreviewHostNode <NSObject>
- (id<DyyinPreviewHostNode>)dyyin_previewParent;
- (id<DyyinPreviewHostNode>)dyyin_previewContent;
- (BOOL)dyyin_previewIsCard;
- (BOOL)dyyin_previewIsCell;
- (BOOL)dyyin_previewIsScroll;
- (BOOL)dyyin_previewIsVisible;
- (id)dyyin_previewMount;
- (void)dyyin_setPreviewMount:(id)mount;
@end
FOUNDATION_EXPORT id<DyyinPreviewHostNode> DyyinPreviewCanonicalHost(id<DyyinPreviewHostNode> node);
FOUNDATION_EXPORT BOOL DyyinPreviewNodeVisibleInHost(id<DyyinPreviewHostNode> node, id<DyyinPreviewHostNode> host);

@protocol DyyinPreviewMount <NSObject>
- (id<DyyinPreviewHostNode>)previewHost;
- (void)retirePreviewMount;
@end
@interface DyyinPreviewMountRegistry : NSObject {
    NSHashTable *_mounts;
}
- (id<DyyinPreviewMount>)mountForNode:(id<DyyinPreviewHostNode>)node;
- (void)attachMount:(id<DyyinPreviewMount>)mount;
- (BOOL)ownsMount:(id<DyyinPreviewMount>)mount;
- (NSArray *)allMounts;
@end

@interface DyyinPreviewRoomSession : NSObject {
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
