// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DyyinLiveIdentityPolicy_h
#define DyyinLiveIdentityPolicy_h
#include <stdbool.h>
#include <stdint.h>
#include <math.h>
typedef enum { DyyinIdentityIdle, DyyinIdentityLeaving, DyyinIdentityEntering,
    DyyinIdentityComplete, DyyinIdentityBlocked, DyyinIdentityCancelled } DyyinIdentityPhase;
typedef struct { uint64_t generation; DyyinIdentityPhase phase; double deadline; } DyyinIdentityTransaction;
static inline bool DyyinIdentityBusy(DyyinIdentityTransaction s) {
    return s.phase == DyyinIdentityLeaving || s.phase == DyyinIdentityEntering;
}
static inline uint64_t DyyinIdentityBegin(DyyinIdentityTransaction *s, double now) {
    if (!s || !isfinite(now) || DyyinIdentityBusy(*s) || s->phase == DyyinIdentityBlocked) return 0;
    ++s->generation; s->phase=DyyinIdentityLeaving; s->deadline=now+12; return s->generation;
}
static inline bool DyyinIdentityAccept(DyyinIdentityTransaction *s, uint64_t ticket, DyyinIdentityPhase phase, double now) {
    if (!s || s->generation != ticket || s->phase != phase || !isfinite(now)) return false;
    if (now >= s->deadline) { s->phase=DyyinIdentityBlocked; return false; }
    return true;
}
static inline bool DyyinIdentityLeft(DyyinIdentityTransaction *s, uint64_t ticket, bool success, double now) {
    if (!DyyinIdentityAccept(s,ticket,DyyinIdentityLeaving,now)) return false;
    s->phase=success ? DyyinIdentityEntering : DyyinIdentityBlocked; s->deadline=now+15; return success;
}
static inline bool DyyinIdentityEntered(DyyinIdentityTransaction *s, uint64_t ticket, bool success, double now) {
    if (!DyyinIdentityAccept(s,ticket,DyyinIdentityEntering,now)) return false;
    s->phase=success ? DyyinIdentityComplete : DyyinIdentityBlocked; return success;
}
static inline bool DyyinIdentityExpire(DyyinIdentityTransaction *s, double now) {
    if (!s || !DyyinIdentityBusy(*s) || !isfinite(now) || now < s->deadline) return false;
    s->phase=DyyinIdentityBlocked; ++s->generation; return true;
}
static inline void DyyinIdentityCancel(DyyinIdentityTransaction *s) {
    if (!s) return;
    ++s->generation; s->phase=DyyinIdentityCancelled; s->deadline=0;
}
#endif
