// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_RECORD_DURATION_POLICY_H
#define DYYIN_RECORD_DURATION_POLICY_H
#include <stdbool.h>
#include <math.h>
#define DYYIN_RECORD_MAX_SECONDS 99999.0
static inline bool DyyinRecordDurationEligible(bool enabled,bool knownVideo,bool photo,
    bool special,bool importedAsset,bool nativeFixed,double original) {
    return enabled && knownVideo && !photo && !special && !importedAsset && !nativeFixed &&
        isfinite(original) && original>0 && original<DYYIN_RECORD_MAX_SECONDS;
}
#endif
