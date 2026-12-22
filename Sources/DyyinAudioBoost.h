// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
#import "DyyinAudioPCM.h"

FOUNDATION_EXPORT void DyyinInstallAudioBoost(void);
FOUNDATION_EXPORT void DyyinInstallAudioBoostEarlyHooks(void);
FOUNDATION_EXPORT void DyyinInstallAudioBoostHooks(void);
FOUNDATION_EXPORT NSString *DyyinAudioBoostStatus(void);

typedef struct DyyinAudioBoostPlaybackContext DyyinAudioBoostPlaybackContext;

FOUNDATION_EXPORT DyyinAudioBoostPlaybackContext *DyyinAudioBoostCreatePlaybackContext(void);

FOUNDATION_EXPORT BOOL DyyinAudioBoostSetPlaybackActive(DyyinAudioBoostPlaybackContext *context, BOOL consumerPlayback);
FOUNDATION_EXPORT void DyyinAudioBoostDestroyPlaybackContext(DyyinAudioBoostPlaybackContext *context);

FOUNDATION_EXPORT BOOL DyyinAudioBoostProcessPlaybackPCM(DyyinAudioBoostPlaybackContext *context,
    uint64_t format, DyyinPCMBuffer *buffers, unsigned count, unsigned frames);
