// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_FOLLOW_CLEAR_POLICY_H
#define DYYIN_FOLLOW_CLEAR_POLICY_H
#include <stdbool.h>
#include <stddef.h>
#include <math.h>
#define DYYIN_FOLLOW_CLEAR_POLL_INTERVAL 0.25
static inline bool DyyinFollowProtected(long long follow, long long follower, long long special, long long close, bool remark,
                                        bool mutualRule, bool specialRule, bool remarkRule, bool excluded) {
    return excluded || (follow!=1 && follow!=2) || (follow==2 && follower!=1) || (mutualRule && follow==2 && follower==1) ||
        (specialRule && (special>0 || close>0)) || (remarkRule && remark);
}
static inline bool DyyinFollowVisible(unsigned scope, bool chosen, bool excluded, bool special) {
    switch (scope) {
        case 1: return chosen;
        case 2: return excluded;
        case 3: return special;
        default: return true;
    }
}
static inline bool DyyinFollowReceipt(bool error, bool statusKnown, long long status, bool relationKnown, long long relation) {
    return !error && statusKnown && status==0 && relationKnown && relation==0;
}
static inline double DyyinFollowClearDelay(size_t completed, double requestDuration) {
    if (completed && completed%20==0) return 3.0;
    if (!isfinite(requestDuration) || requestDuration<0) return 2.5;
    return requestDuration>=2.5 ? 0.0 : 2.5-requestDuration;
}
#endif
