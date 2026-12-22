// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

#define DYYIN_LIVE_TOOLS_MAX_TEXT 120
#define DYYIN_LIVE_TOOLS_MAX_PRESETS 50

typedef NS_ENUM(NSUInteger, DyyinLiveSendMode) {
    DyyinLiveSendSingle, DyyinLiveSendOrdered, DyyinLiveSendRandom
};
FOUNDATION_EXPORT NSUInteger DyyinLiveToolsNextIndex(DyyinLiveSendMode mode, NSUInteger count, NSUInteger previous, NSUInteger draw);

FOUNDATION_EXPORT NSUInteger DyyinLiveToolsTextLength(NSString *text);
FOUNDATION_EXPORT NSString *DyyinLiveToolsLimitText(NSString *text);
FOUNDATION_EXPORT NSString *DyyinLiveToolsNormalizeText(id value);
FOUNDATION_EXPORT NSArray<NSString *> *DyyinLiveToolsRestorePresets(id stored, id legacyText, BOOL migrated);
