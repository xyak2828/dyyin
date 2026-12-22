// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_RECALL_POLICY_H
#define DYYIN_RECALL_POLICY_H
#include <stdbool.h>
typedef struct { bool persist; bool notify; } DyyinRecallDecision;
static inline DyyinRecallDecision DyyinRecallDecide(bool enabled, bool hasPrevious, bool samePayload,
                                               bool previousRecalled, bool recalled,
                                               bool previousAvailable, bool available) {
    DyyinRecallDecision result = { false, false };
    if (!enabled) return result;
    result.persist = !hasPrevious || !samePayload || previousRecalled != recalled;
    result.notify = (!previousRecalled && recalled) || (recalled && !previousAvailable && available);
    return result;
}
static inline bool DyyinRecallShouldNormalizeBubbleSkin(bool recalled, bool enabled, bool ordinaryText, bool hasSkin) {
    return recalled && enabled && ordinaryText && hasSkin;
}
static inline bool DyyinRecallDisplayState(bool enabled, bool original, bool recorded, bool available) {
    return enabled && recorded && available ? false : original;
}
static inline bool DyyinRecallShouldRestore(bool enabled, bool recalled, bool available, bool systemNotice,
                                          bool mutationInProgress, bool sameMessage, unsigned long revision,
                                          unsigned long renderedRevision) {
    return enabled && recalled && available && !systemNotice && !mutationInProgress && revision > 0 && (!sameMessage || revision != renderedRevision);
}
static inline bool DyyinRecallShouldHydrate(bool storedAvailable, bool currentAvailable, bool storedRecalled, bool currentRecalled) {
    return storedAvailable && (!currentAvailable || storedRecalled || currentRecalled);
}
#endif
