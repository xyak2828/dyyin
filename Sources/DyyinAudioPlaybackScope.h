// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
#include <stdint.h>

FOUNDATION_EXPORT void DyyinInstallAudioPlaybackScope(void);

FOUNDATION_EXPORT uint64_t DyyinAudioPlaybackScopeToken(void);

FOUNDATION_EXPORT BOOL DyyinAudioPlaybackAllowsRegistration(void);
FOUNDATION_EXPORT void DyyinAudioPlaybackScopeInvalidate(void);
FOUNDATION_EXPORT NSString *DyyinAudioPlaybackScopeStatus(void);

FOUNDATION_EXPORT id DyyinAudioMixCandidate(void);
FOUNDATION_EXPORT void DyyinObserveMixPlayerExit(void (^handler)(id));
FOUNDATION_EXPORT void DyyinInstallBackgroundMix(void);
