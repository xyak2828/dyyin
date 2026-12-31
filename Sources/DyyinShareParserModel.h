// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSDictionary *DyyinShareParserMappedResult(id json, NSString *sourceURL);
FOUNDATION_EXPORT NSString *DyyinShareParserErrorMessage(id json);
FOUNDATION_EXPORT NSDictionary *DyyinShareParserApplyingPostMetadata(NSDictionary *result, id aweme);
FOUNDATION_EXPORT NSArray<NSString *> *DyyinShareParserAvatarURLs(NSDictionary *result, BOOL original);
FOUNDATION_EXPORT NSDictionary *DyyinShareParserAvatarProfileResult(NSDictionary *result, id response);

FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinShareParserMediaItems(NSDictionary *result);
FOUNDATION_EXPORT NSString *DyyinShareParserAlbumDescription(NSDictionary *result);

FOUNDATION_EXPORT NSString *DyyinShareParserDisplayCount(NSString *value, BOOL exact);

NSString *DyyinShareParserMusicFilename(NSDictionary *result);

FOUNDATION_EXPORT BOOL DyyinShareParserAllowsExternalParsing(id aweme);
FOUNDATION_EXPORT BOOL DyyinShareParserIsDailyWork(id aweme);
FOUNDATION_EXPORT NSDictionary *DyyinShareParserDailyMedia(id aweme);
