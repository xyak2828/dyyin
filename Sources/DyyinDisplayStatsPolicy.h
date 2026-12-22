// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_DISPLAY_STATS_POLICY_H
#define DYYIN_DISPLAY_STATS_POLICY_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#define DYYIN_DISPLAY_STATS_MAX UINT64_C(999999999)

typedef enum {
    DyyinDisplayStatsInvalid = -1,
    DyyinDisplayStatsOriginal = 0,
    DyyinDisplayStatsCustom = 1
} DyyinDisplayStatsInput;

static inline DyyinDisplayStatsInput DyyinDisplayStatsParse(const char *text, uint64_t *result) {
    if (!text) return DyyinDisplayStatsInvalid;
    if (!*text) return DyyinDisplayStatsOriginal;
    uint64_t value = 0;
    size_t length = 0;
    for (const unsigned char *cursor = (const unsigned char *)text; *cursor; cursor++) {
        if (++length > 32 || *cursor < '0' || *cursor > '9') return DyyinDisplayStatsInvalid;
        unsigned digit = *cursor - '0';
        if (value > (DYYIN_DISPLAY_STATS_MAX - digit) / 10) return DyyinDisplayStatsInvalid;
        value = value * 10 + digit;
    }
    if (result) *result = value;
    return DyyinDisplayStatsCustom;
}

static inline bool DyyinDisplayStatsSameAccount(bool enabled, const char *owner, const char *account) {
    return enabled && owner && account && *owner && *account && strcmp(owner, account) == 0;
}

static inline DyyinDisplayStatsInput DyyinDisplayStatsResolve(bool enabled, bool sameAccount,
        bool useOriginal, const char *itemValue, const char *commonValue, uint64_t *result) {
    if (!enabled || !sameAccount || useOriginal) return DyyinDisplayStatsOriginal;
    if (itemValue && *itemValue) return DyyinDisplayStatsParse(itemValue, result);
    return commonValue ? DyyinDisplayStatsParse(commonValue, result) : DyyinDisplayStatsOriginal;
}

static inline bool DyyinDisplayStatsEditorMatches(const char *account, const char *expectedAccount,
        const char *item, const char *expectedItem) {
    if (!DyyinDisplayStatsSameAccount(true, account, expectedAccount)) return false;
    if (!expectedItem || !*expectedItem) return !item || !*item;
    return item && strcmp(item, expectedItem) == 0;
}

static inline bool DyyinDisplayStatsEditorSessionValid(bool invalidated,
        const char *account, const char *expectedAccount) {
    return !invalidated && DyyinDisplayStatsSameAccount(true, account, expectedAccount);
}

static inline bool DyyinDisplayStatsShouldResetOnPull(bool enabled, bool insideUserDrag,
        unsigned long long refreshType, bool ownHomepage, bool sameAccount, size_t accountConfigCount) {
    return enabled && insideUserDrag && refreshType == 0 && ownHomepage && sameAccount && accountConfigCount > 0;
}

static inline bool DyyinDisplayStatsWorkShowsPlays(const char *iconName) {
    return iconName && (!strcmp(iconName, "icon_home_viewnum") || !strcmp(iconName, "profile_video_HD"));
}

typedef enum {
    DyyinDisplayStatsLabelKeepNative,
    DyyinDisplayStatsLabelRestoreSaved,
    DyyinDisplayStatsLabelRestoreCurrent,
    DyyinDisplayStatsLabelAwaitNative
} DyyinDisplayStatsLabelRecovery;

static inline DyyinDisplayStatsLabelRecovery DyyinDisplayStatsRecoverLabel(bool isApplied,
        bool sameVideo, bool hasCurrentOriginal) {
    if (!isApplied) return DyyinDisplayStatsLabelKeepNative;
    if (sameVideo) return DyyinDisplayStatsLabelRestoreSaved;
    return hasCurrentOriginal ? DyyinDisplayStatsLabelRestoreCurrent : DyyinDisplayStatsLabelAwaitNative;
}

static inline bool DyyinDisplayStatsPraiseRange(const char *text, const char *original,
        size_t *offset, size_t *length) {
    if (!text || !original || !*original) return false;
    const char *prefix = "共获得 ", *suffix = " 个赞", *match = NULL, *cursor = text;
    while ((cursor = strstr(cursor, prefix))) { match = cursor; cursor++; }
    if (!match) return false;
    const char *start = match + strlen(prefix);
    size_t countLength = strlen(original);
    if (strncmp(start, original, countLength) || strcmp(start + countLength, suffix)) return false;
    if (offset) *offset = (size_t)(start - text);
    if (length) *length = countLength;
    return true;
}

#endif
