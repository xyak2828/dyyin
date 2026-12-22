// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *DyyinSparkProjectionLevel(id flame, id chatData);
FOUNDATION_EXPORT id DyyinSparkProjectFlameModel(id flame, NSDictionary *options, NSString *level);
FOUNDATION_EXPORT id DyyinSparkProjectChatModel(id chatData, id nativeFlame, NSDictionary *options, NSString *level);
FOUNDATION_EXPORT NSDictionary *DyyinSparkProjectDetail(NSDictionary *data, NSDictionary *options);
FOUNDATION_EXPORT NSDictionary *DyyinSparkMergeDetailEnvelope(NSDictionary *data, NSDictionary *server, NSDictionary *client);
