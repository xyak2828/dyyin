// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT id DyyinPreviewValueForKey(id object, NSString *key);
FOUNDATION_EXPORT NSNumber *DyyinPreviewOnlineCount(id value);
FOUNDATION_EXPORT NSString *DyyinPreviewRoomID(id room);
FOUNDATION_EXPORT NSArray *DyyinPreviewPreviewRooms(id owner, id statusLabel, NSString *__autoreleasing *currentRoomID);
FOUNDATION_EXPORT NSNumber *DyyinPreviewViewerCount(NSArray *rooms);
FOUNDATION_EXPORT NSNumber *DyyinPreviewNetworkViewerCount(id object, NSString *roomID);
FOUNDATION_EXPORT NSNumber *DyyinPreviewViewerCountWithSource(NSArray *rooms, NSString *__autoreleasing *source);
FOUNDATION_EXPORT NSNumber *DyyinPreviewNetworkViewerCountWithSource(id object, NSString *roomID, NSString *__autoreleasing *source);
FOUNDATION_EXPORT double DyyinPreviewNetworkRoomStart(id object, NSString *roomID, double now);
// 1.0.39：只认 IM 真实在线（onlineCountByIM/trueValue），无则 nil；
// probe 回填响应里实际出现的人数字段名（只记键名），供诊断定位 IM 字段。
FOUNDATION_EXPORT NSNumber *DyyinPreviewNetworkIMViewerCountWithSource(id object, NSString *roomID, NSString *__autoreleasing *source, NSString *__autoreleasing *probe);
// 1.0.40：IM 深挖优先，找不到回落 stats/user_count 口径（0.5 秒实时
// 请求），胶囊必须回来；probe 仍记录响应实际人数字段名。
FOUNDATION_EXPORT NSNumber *DyyinPreviewNetworkLiveViewerCountWithSource(id object, NSString *roomID, NSString *__autoreleasing *source, NSString *__autoreleasing *probe);
FOUNDATION_EXPORT NSArray *DyyinPreviewRoomsForSources(NSArray *owners, id statusLabel, NSString *__autoreleasing *currentRoomID);
