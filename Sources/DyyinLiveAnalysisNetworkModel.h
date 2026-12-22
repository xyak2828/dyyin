// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NSError *DyyinLAResponseError(id response);

NSDictionary *DyyinLANormalizeResponse(id response, NSString *route, NSString *expectedRoom, BOOL authenticated);
BOOL DyyinLAWebSocketHost(NSString *host);
NSURL *DyyinLAWebSocketEndpoint(NSString *server);

NSDictionary *DyyinLADecodeIMResponse(NSData *input, BOOL webSocket);
