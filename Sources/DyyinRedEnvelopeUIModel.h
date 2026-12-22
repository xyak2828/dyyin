// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSString *DyyinRELynxText(id ui);
#import "DyyinRedEnvelopePolicy.h"

FOUNDATION_EXPORT NSSet<NSString *> *DyyinREPayloadBoxIDs(id payload, NSString *roomID);

FOUNDATION_EXPORT NSSet<NSString *> *DyyinREPageBoxIDs(id payload, NSString *roomID);

FOUNDATION_EXPORT NSSet<NSString *> *DyyinRENodeBoxIDs(id payload, NSString *roomID);
FOUNDATION_EXPORT NSString *DyyinREUIIdentifier(id value);
FOUNDATION_EXPORT DyyinREProof DyyinREModernModelProof(id model);

FOUNDATION_EXPORT NSString *DyyinREPageConditionText(id payload, NSString *box, NSString *room);

FOUNDATION_EXPORT double DyyinREPageCountdown(NSString *text, BOOL *untilClaim);
typedef NS_ENUM(NSInteger, DyyinREPageState) {
    DyyinREPageUnknown, DyyinREPageWaiting, DyyinREPageMissed, DyyinREPageEmpty, DyyinREPageWon,
    DyyinREPageError
};
FOUNDATION_EXPORT DyyinREPageState DyyinREReadPageState(NSString *text);

FOUNDATION_EXPORT BOOL DyyinREPageStateIsDecisive(DyyinREPageState state, NSUInteger claimTargets, BOOL submitted);

FOUNDATION_EXPORT NSString *DyyinREPageStatusText(DyyinREPageState state);

FOUNDATION_EXPORT id DyyinRELynxClaimReceiver(id hit, NSString *event, NSArray *listeners, NSArray *cardNodes);

FOUNDATION_EXPORT NSString *DyyinREProgressText(NSUInteger grabbed, NSUInteger total, NSUInteger conditional);
FOUNDATION_EXPORT NSString *DyyinRECostNotice(const DyyinREEntry *entry, NSDictionary *receipt, BOOL *verified);

FOUNDATION_EXPORT NSString *DyyinREManualClaimBox(id target, NSString *event, NSSet<NSString *> *knownIDs);

FOUNDATION_EXPORT BOOL DyyinREConfirmParticipation(DyyinREEntry *entry, DyyinREPageState state, NSUInteger claimTargets, double now);
