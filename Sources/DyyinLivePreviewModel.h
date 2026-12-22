// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT id DyyinPreviewValueForKey(id object, NSString *key);
FOUNDATION_EXPORT NSNumber *DyyinPreviewOnlineCount(id value);
FOUNDATION_EXPORT NSString *DyyinPreviewRoomID(id room);
FOUNDATION_EXPORT NSArray *DyyinPreviewPreviewRooms(id owner, id statusLabel, NSString *__autoreleasing *currentRoomID);
FOUNDATION_EXPORT NSNumber *DyyinPreviewViewerCount(NSArray *rooms);
FOUNDATION_EXPORT NSNumber *DyyinPreviewNetworkViewerCount(id object, NSString *roomID);
FOUNDATION_EXPORT double DyyinPreviewNetworkRoomStart(id object, NSString *roomID, double now);
FOUNDATION_EXPORT NSArray *DyyinPreviewRoomsForSources(NSArray *owners, id statusLabel, NSString *__autoreleasing *currentRoomID);
