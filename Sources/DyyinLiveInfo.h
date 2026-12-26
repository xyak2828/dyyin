// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinEnhancements.h"
#import "DyyinLiveInfoPolicy.h"
FOUNDATION_EXPORT NSString *DyyinLiveRoomIdentifier(id room);
FOUNDATION_EXPORT double DyyinLiveRoomStart(id room, NSString *roomID, NSUInteger depth);
FOUNDATION_EXPORT NSString *DyyinLiveElapsedText(double start);
FOUNDATION_EXPORT NSString *DyyinLiveElapsedDigits(double start);
FOUNDATION_EXPORT void DyyinLiveClockActivateIfNeeded(UIViewController *host, NSString *roomID);
FOUNDATION_EXPORT NSString *DyyinLiveClockDigits(UIViewController *host, NSString *roomID);
FOUNDATION_EXPORT void DyyinInstallPreviewHooks(void);
FOUNDATION_EXPORT void DyyinPrepareLiveCardIdentity(NSString *roomID);

typedef void (^DyyinRoomInfoCompletion)(id room, id serverTime, id error);
@protocol DyyinNativeRoomAPIV103 <NSObject>
- (instancetype)initWithRoomID:(NSNumber *)roomID;
- (void)fetchRoomInfoWithRoomID:(NSNumber *)roomID completion:(DyyinRoomInfoCompletion)completion;
@end
FOUNDATION_EXPORT BOOL DyyinLiveRoomAPIAvailable(Class cls);
@interface DyyinLiveCapsuleV103 : UIView
@property(nonatomic, strong) UILabel *label;
@property(nonatomic, strong) UIImageView *symbol;
@property(nonatomic) BOOL clock;

@property(nonatomic) BOOL compact;

@property(nonatomic) CGFloat appearanceScale;
- (void)setViewerCountString:(NSString *)text;
- (void)setElapsedString:(NSString *)text;
@end
