// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT void DyyinInstallCommentColor(void);

FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinCommentDefaultSymbols(void);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinCommentStyles(void);
FOUNDATION_EXPORT NSDictionary *DyyinCommentStyleForType(NSInteger type);
FOUNDATION_EXPORT NSDictionary *DyyinCommentSuggestedSymbolRule(NSArray *rules);
FOUNDATION_EXPORT NSString *DyyinCommentSymbolValidation(id rules);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinCommentSymbolRules(id configured);
FOUNDATION_EXPORT NSDictionary *DyyinCommentSymbolPreview(NSString *text, NSArray *rules);
FOUNDATION_EXPORT id DyyinCommentSymbolParameters(id parameters, NSArray *rules, BOOL hasMedia);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinCommentPresetPatterns(void);
FOUNDATION_EXPORT NSDictionary *DyyinCommentPresetPreview(NSString *text, NSInteger type, NSString *pattern);
FOUNDATION_EXPORT id DyyinCommentPresetParameters(id parameters, NSInteger type, NSString *pattern, BOOL hasMedia);
