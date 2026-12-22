// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_LIVE_LIKE_POLICY_H
#define DYYIN_LIVE_LIKE_POLICY_H
#include <stdbool.h>
#include <math.h>
#include <stddef.h>
#include <string.h>

enum { DyyinLiveLikeDefaultTarget = 100, DyyinLiveLikeMaximumTarget = 9999,
       DyyinLiveLikeMaximumPending = 20 };

static inline unsigned DyyinLiveLikeTarget(double value) {
    if (!isfinite(value) || value < 1) return DyyinLiveLikeDefaultTarget;
    return value > DyyinLiveLikeMaximumTarget ? DyyinLiveLikeMaximumTarget : (unsigned)value;
}
static inline double DyyinLiveLikeInterval(double value) {
    if (!isfinite(value) || value <= 0) return .3;
    return round(fmin(2.0, fmax(.1, value)) * 10.0) / 10.0;
}
static inline double DyyinLiveLikePause(double value) {
    if (!isfinite(value) || value <= 0) return 1.0;
    return round(fmin(3.0, fmax(.5, value)) * 10.0) / 10.0;
}

static inline double DyyinLiveLikeNativeGap(double interval) {
    return fmax(.03, fmin(.7, DyyinLiveLikeInterval(interval) * .5));
}
static inline double DyyinLiveLikeInitialDelay(double interval, double nativeGap) {
    double reset = isfinite(nativeGap) && nativeGap > 0 ? nativeGap + .15 : 0;
    return fmax(DyyinLiveLikeInterval(interval), reset);
}
static inline const char *DyyinLiveLikeResolveRoom(const char *const *rooms, size_t count) {
    const char *room = NULL;
    for (size_t i = 0; i < count; i++) {
        const char *candidate = rooms[i];
        if (!candidate || !*candidate || !strcmp(candidate, "0")) continue;
        if (room && strcmp(room, candidate)) return NULL;
        room = candidate;
    }
    return room;
}
static inline bool DyyinLiveLikeSameAccount(const char *initial, const char *current) {
    return !strcmp(initial ? initial : "", current ? current : "");
}

typedef struct {
    unsigned target, emitted, assigned, confirmed;
    double nextAction, pendingSince, interval, pause;
    bool failed;
} DyyinLiveLikeProgress;

static inline bool DyyinLiveLikeComplete(const DyyinLiveLikeProgress *p) {
    return !p->failed && p->target > 0 && p->emitted == p->target && p->confirmed == p->target;
}
static inline bool DyyinLiveLikeTimedOut(const DyyinLiveLikeProgress *p, double now) {
    return p->emitted > p->confirmed && now - p->pendingSince >= 30.0;
}
static inline bool DyyinLiveLikeCanEmit(const DyyinLiveLikeProgress *p, double now) {
    return !p->failed && p->emitted < p->target && now >= p->nextAction &&
        p->emitted - p->confirmed < DyyinLiveLikeMaximumPending && !DyyinLiveLikeTimedOut(p, now);
}
static inline bool DyyinLiveLikeAccept(DyyinLiveLikeProgress *p, double now) {
    if (!DyyinLiveLikeCanEmit(p, now)) return false;
    if (p->emitted == p->confirmed) p->pendingSince = now;
    p->emitted++;
    double delay = DyyinLiveLikeInterval(p->interval);
    if (p->emitted % 20 == 0) delay = fmax(delay, DyyinLiveLikePause(p->pause));
    p->nextAction = now + delay;
    return true;
}
static inline unsigned DyyinLiveLikeAssign(DyyinLiveLikeProgress *p, unsigned batch) {
    unsigned available = p->emitted - p->assigned;
    unsigned credited = batch < available ? batch : available;
    p->assigned += credited;
    return credited;
}
static inline bool DyyinLiveLikeConfirm(DyyinLiveLikeProgress *p, unsigned credit, bool success, double now) {
    if (p->failed || !credit || credit > p->assigned - p->confirmed) return false;
    if (!success) { p->failed = true; return false; }
    p->confirmed += credit;
    p->pendingSince = p->emitted > p->confirmed ? now : 0;
    return true;
}
#endif
