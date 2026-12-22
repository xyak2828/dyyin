// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_LIVE_TOOLS_POLICY_H
#define DYYIN_LIVE_TOOLS_POLICY_H

#include <math.h>
#include <stdbool.h>
#include <string.h>

#define DYYIN_LIVE_TOOLS_MIN_INTERVAL 3.0
#define DYYIN_LIVE_TOOLS_MAX_INTERVAL 600.0
#define DYYIN_LIVE_TOOLS_DEFAULT_INTERVAL 10.0

static inline double DyyinLiveToolsInterval(double value) {
    if (!isfinite(value)) return DYYIN_LIVE_TOOLS_DEFAULT_INTERVAL;
    return fmin(DYYIN_LIVE_TOOLS_MAX_INTERVAL,
                fmax(DYYIN_LIVE_TOOLS_MIN_INTERVAL, round(value)));
}

static inline bool DyyinLiveToolsParseSeconds(const char *text, double *seconds) {
    if (!text || !*text) return false;
    unsigned value = 0;
    for (const unsigned char *p = (const unsigned char *)text; *p; p++) {
        if (*p < '0' || *p > '9') return false;
        value = value * 10 + (*p - '0');
        if (value > DYYIN_LIVE_TOOLS_MAX_INTERVAL) return false;
    }
    if (value < DYYIN_LIVE_TOOLS_MIN_INTERVAL) return false;
    if (seconds) *seconds = value;
    return true;
}

static inline bool DyyinLiveToolsRoomMatches(const char *expected, const char *actual) {
    return expected && actual && *expected && *actual && !strcmp(expected, actual);
}

static inline bool DyyinLiveToolsKeepEditor(bool presenting, bool editorVisible, bool leaving) {
    return !leaving && (presenting || editorVisible);
}

static inline bool DyyinLiveToolsGuestLogin(bool stealth, bool originalValue) {
    return stealth ? false : originalValue;
}

static inline bool DyyinLiveToolsBlocksAuthenticatedAction(bool stealth) {
    return stealth;
}

#endif
