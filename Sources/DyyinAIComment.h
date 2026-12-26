// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

void DyyinInstallAIComment(void);
void DyyinEditAICommentSetting(UIViewController *source,NSString *key,dispatch_block_t updated);
NSString *DyyinAISettingSummary(NSString *key);
NSURL *DyyinAIEndpoint(NSString *base);
void DyyinAIFetchModels(NSURL *endpoint, NSString *key, void (^completion)(NSArray<NSString *> *models, NSString *error));
void DyyinAIFetchBalance(NSURL *endpoint, NSString *key, void (^completion)(NSString *balance, NSString *error));
NSDictionary *DyyinAIRequestBody(NSString *model,NSString *persona,NSString *caption,NSArray *media,NSString *previous);
NSDictionary *DyyinAIRequestBodyWithEffort(NSString *model,NSString *persona,NSString *caption,NSArray *media,NSString *previous,NSString *effort);
NSString *DyyinAIReply(id response);
NSString *DyyinAIKey(NSURL *endpoint);
BOOL DyyinAIStoreKey(NSURL *endpoint,NSString *key);

void DyyinAIReadService(NSURL *url, NSString *key, NSUInteger limit, void (^completion)(id json, NSInteger status, NSError *error));

@interface DyyinAIAnalysisV103 : NSObject
- (void)prepareVideo:(NSURL *)video remote:(NSURL *)remote photos:(NSArray<NSURL *> *)photos mode:(NSString *)mode
          completion:(void (^)(NSArray *parts))completion;
- (void)request:(NSURL *)endpoint key:(NSString *)key body:(NSDictionary *)body
     completion:(void (^)(NSString *comment,NSString *error))completion;
- (void)cancel;
@end
