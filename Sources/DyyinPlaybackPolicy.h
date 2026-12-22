// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_PLAYBACK_POLICY_H
#define DYYIN_PLAYBACK_POLICY_H
#include <math.h>
#include <stdio.h>

typedef struct { double before; int active; } DyyinPressSession;
static inline int DyyinDefaultRateAllowed(int enabled, int video, int visible, int pressing) {
    return enabled && video && visible && !pressing;
}
static inline double DyyinPlaybackRate(double value) {
    if (!isfinite(value)) return 2;
    return round((value < 1 ? 1 : value > 3 ? 3 : value) * 100) / 100;
}
static inline void DyyinPlaybackRateLabel(char *buffer, size_t size, double rate) {
    int hundredths = (int)lround(DyyinPlaybackRate(rate) * 100);
    int whole = hundredths / 100, fraction = hundredths % 100;
    if (!fraction) snprintf(buffer, size, "%dx", whole);
    else if (!(fraction % 10)) snprintf(buffer, size, "%d.%dx", whole, fraction / 10);
    else snprintf(buffer, size, "%d.%02dx", whole, fraction);
}
static inline int DyyinPressBegin(DyyinPressSession *session, int enabled, double current) {
    if (!enabled || session->active || !isfinite(current) || current < .5 || current > 8) return 0;
    session->before = current; session->active = 1; return 1;
}
static inline int DyyinPressEnd(DyyinPressSession *session, double *restore) {
    if (!session->active) return 0;
    *restore = session->before; session->active = 0; return 1;
}

typedef struct DyyinPlaybackFrame {
    const void *object;
    const void *hook;
    struct DyyinPlaybackFrame *previous;
} DyyinPlaybackFrame;
static inline int DyyinPlaybackFrameContains(const DyyinPlaybackFrame *frame, const void *object, const void *hook) {
    for (; frame; frame = frame->previous)
        if (frame->object == object && frame->hook == hook) return 1;
    return 0;
}
static inline int DyyinPlaybackFrameContainsObject(const DyyinPlaybackFrame *frame, const void *object) {
    if (!object) return 0;
    for (; frame; frame = frame->previous)
        if (frame->object == object) return 1;
    return 0;
}
#endif
