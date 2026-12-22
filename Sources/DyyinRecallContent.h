// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *DyyinRecallMessageKind(NSString *className);

FOUNDATION_EXPORT NSDictionary *DyyinRecallEnrichRecord(NSDictionary *record);
FOUNDATION_EXPORT NSArray *DyyinRecallMediaFromContent(id content);
FOUNDATION_EXPORT NSString *DyyinRecallSummary(NSDictionary *record);
FOUNDATION_EXPORT BOOL DyyinRecallContentIsNotice(id content);
FOUNDATION_EXPORT NSDictionary *DyyinRecallCommentFromContent(id content);
FOUNDATION_EXPORT NSDictionary *DyyinMergeCapturedComment(NSDictionary *previous, NSDictionary *candidate);
// 经校验的作品标识，用于原生详情路由，绝非任意 URL。
FOUNDATION_EXPORT NSString *DyyinRecallWorkIdentifier(NSDictionary *record);

FOUNDATION_EXPORT BOOL DyyinRecallRecordShouldHide(NSDictionary *record);
FOUNDATION_EXPORT NSArray *DyyinRecallPreviewCandidates(NSDictionary *record);
FOUNDATION_EXPORT NSDictionary *DyyinRecallPrimaryMedia(NSDictionary *record);
