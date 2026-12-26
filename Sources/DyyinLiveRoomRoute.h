// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class UIViewController;

@interface DyyinLiveRoomRouteV103 : NSObject
@property(nonatomic,readonly) BOOL arrived,finished,sourceAvailable,sourceExited;
@property(nonatomic,readonly) NSError *error;
+ (BOOL)canStartFrom:(UIViewController *)source;
+ (NSString *)startIssueFrom:(UIViewController *)source;
+ (instancetype)startFrom:(UIViewController *)source target:(NSDictionary *)target;
- (void)cancel;
@end

FOUNDATION_EXPORT BOOL DyyinLiveRoomRouteCanLeaveCurrentRoom(UIViewController *owner);
FOUNDATION_EXPORT BOOL DyyinLiveRoomRouteCloseCurrentRoom(UIViewController *owner);

FOUNDATION_EXPORT BOOL DyyinLiveRoomRouteDismissCancelledEntry(UIViewController *owner,id aisle);
FOUNDATION_EXPORT BOOL DyyinLiveRoomRouteHandleClose(UIViewController *owner);
FOUNDATION_EXPORT void DyyinLiveRoomRouteOwnerWillDisappear(UIViewController *owner);
FOUNDATION_EXPORT void DyyinLiveRoomRouteOwnerDidDisappear(UIViewController *owner);

FOUNDATION_EXPORT void DyyinLiveRoomRouteOwnerDidAppear(UIViewController *owner);
