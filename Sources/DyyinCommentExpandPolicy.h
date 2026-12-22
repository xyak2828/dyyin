// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DyyinCommentExpandPolicy_h
#define DyyinCommentExpandPolicy_h
#include <stdbool.h>
#include <stdint.h>

typedef struct {
    uint64_t ticket;
    unsigned attempts;
    bool pending;
    bool dispatched;
    bool resolved;
    bool userSelected;
} DyyinCommentExpandState;

static inline void DyyinCommentExpandCancel(DyyinCommentExpandState *state) {
    state->ticket++;
    state->pending = false;
    state->dispatched = false;
}
static inline uint64_t DyyinCommentExpandBegin(DyyinCommentExpandState *state, bool enabled, bool visible) {
    if (!enabled || !visible || state->pending || state->resolved || state->userSelected || state->attempts >= 3) return 0;
    state->pending = true;
    state->dispatched = false;
    return ++state->ticket;
}
static inline bool DyyinCommentExpandCurrent(const DyyinCommentExpandState *state, uint64_t ticket) {
    return ticket && state->pending && state->ticket == ticket && !state->userSelected;
}
static inline bool DyyinCommentExpandDispatch(DyyinCommentExpandState *state, uint64_t ticket) {
    if (!DyyinCommentExpandCurrent(state, ticket) || state->dispatched || state->attempts >= 3) return false;
    state->attempts++;
    state->dispatched = true;
    return true;
}
static inline void DyyinCommentExpandUser(DyyinCommentExpandState *state) {
    DyyinCommentExpandCancel(state);
    state->userSelected = true;
}
static inline void DyyinCommentExpandFinish(DyyinCommentExpandState *state, uint64_t ticket, bool expanded) {
    if (!DyyinCommentExpandCurrent(state, ticket)) return;
    state->pending = false;
    state->dispatched = false;
    state->resolved = expanded;
}
#endif
