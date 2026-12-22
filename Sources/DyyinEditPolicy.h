// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_EDIT_POLICY_H
#define DYYIN_EDIT_POLICY_H
#include <stdbool.h>
typedef enum { DyyinEditIgnore, DyyinEditBaseline, DyyinEditFirstSeenEdited, DyyinEditAppend } DyyinEditDecision;
static inline DyyinEditDecision DyyinDecideEdit(bool valid, bool previous, bool edited, bool same,
    double previousTime, double currentTime, long long previousCount, long long currentCount) {
    if (!valid) return DyyinEditIgnore;
    if (!previous) return edited ? DyyinEditFirstSeenEdited : DyyinEditBaseline;
    if (!edited) return DyyinEditIgnore;
    if (currentTime > 0 && previousTime > currentTime) return DyyinEditIgnore;
    if (currentCount > 0 && previousCount > currentCount) return DyyinEditIgnore;
    bool newer = currentTime > previousTime || currentCount > previousCount;
    if (same) return DyyinEditIgnore;
    if (newer) return DyyinEditAppend;
    if (same || previousTime > 0 || previousCount > 0) return DyyinEditIgnore;
    return DyyinEditAppend;
}
static inline bool DyyinEditShouldNotify(bool hadPrevious, bool hadCapturedVersion, long long previousChanges, long long currentChanges) {
    return hadPrevious && hadCapturedVersion && currentChanges > previousChanges;
}
#endif
