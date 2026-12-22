// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_LIST_CLEAR_POLICY_H
#define DYYIN_LIST_CLEAR_POLICY_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#define DYYIN_LIST_CLEAR_BATCH 20u
#define DYYIN_LIST_CLEAR_MAX_ITEMS 30000u
#define DYYIN_LIST_CLEAR_MAX_PAGES 2500u
#define DYYIN_LIST_CLEAR_DEFAULT_ITEMS 200u

static inline bool DyyinListClearSkipEmptyFolder(bool countKnown, int64_t count) {
    return countKnown && count == 0;
}

static inline bool DyyinListClearParseLimit(const char *text, size_t *value) {
    if (!text || !*text || !value) return false;
    size_t n = 0;
    for (const char *p = text; *p; ++p) {
        if (*p < '0' || *p > '9' || n > DYYIN_LIST_CLEAR_MAX_ITEMS / 10) return false;
        n = n * 10 + (size_t)(*p - '0');
        if (n > DYYIN_LIST_CLEAR_MAX_ITEMS) return false;
    }
    if (!n) return false;
    *value = n; return true;
}
static inline double DyyinListClearDelay(bool removing, size_t completed, bool slowed) {
    if (removing) return completed && completed % 200 == 0 ? 10 : (slowed ? 3 : 1.8);
    return completed && completed % 10 == 0 ? 8 : (slowed ? 2.5 : 1.0);
}
static inline double DyyinListClearReadRetryDelay(size_t failures) {
    return failures <= 1 ? 10.0 : (failures == 2 ? 30.0 : 60.0);
}
static inline bool DyyinListClearMayAdvance(bool active, bool waiting, bool paused, bool foreground, bool verifying, double now, double next) {
    return active && !waiting && !paused && foreground && !verifying && now >= next;
}

static inline const char *DyyinListClearEndpoint(unsigned int kind) {
    switch (kind) {
        case 0: return "/aweme/v1/familiar/recommend/batch/cancel";
        case 1: return "/aweme/v1/aweme/cancel/collect/multi";
        case 2: return "/aweme/v1/aweme/cancel/item/digg/multi";
        default: return NULL;
    }
}
static inline bool DyyinListClearMatchesPath(const char *path, unsigned int kind) {
    const char *expected = DyyinListClearEndpoint(kind);
    if (!path || !expected) return false;
    size_t length = strlen(path), expectedLength = strlen(expected);
    if (length == expectedLength + 1 && path[length - 1] == '/') --length;
    return length == expectedLength && memcmp(path, expected, length) == 0;
}
static inline bool DyyinListClearVerifiedReceipt(bool submitted, bool requestMatched, bool modelMatched,
                                                bool statusPresent, int64_t statusCode, bool hasError,
                                                bool failedIDsValid, bool failuresAreSubmittedIDs) {
    return submitted && requestMatched && modelMatched && statusPresent && statusCode == 0 &&
        !hasError && failedIDsValid && failuresAreSubmittedIDs;
}

static inline int DyyinListClearKindForProfileTab(int64_t tabType) {
    if (tabType == 33) return 0;
    if (tabType == 16) return 1;
    if (tabType == 2) return 2;
    return -1;
}
#define DYYIN_LIST_CLEAR_MAX_MERGED_TABS 16u
typedef struct {
    const char *title;
    int64_t childTabType, providerTabType;
    int providerKind;
} DyyinListClearMergedTab;

static inline int DyyinListClearKindForMergedTitle(const char *title) {
    if (!title) return -1;
    if (strcmp(title, "点赞") == 0) return 2;
    if (strcmp(title, "推荐") == 0) return 0;
    return -1;
}
static inline int DyyinListClearKindForMergedTab(DyyinListClearMergedTab tab) {
    int kind = DyyinListClearKindForMergedTitle(tab.title);
    return kind >= 0 && kind == tab.providerKind && tab.childTabType >= 0 &&
        tab.childTabType == tab.providerTabType ? kind : -1;
}
static inline int DyyinListClearMergedTabIndex(const char *pressedTitle, const DyyinListClearMergedTab *tabs, size_t count) {
    int kind = DyyinListClearKindForMergedTitle(pressedTitle), match = -1;
    if (kind < 0 || !tabs || !count || count > DYYIN_LIST_CLEAR_MAX_MERGED_TABS) return -1;
    for (size_t index = 0; index < count; ++index) {
        if (!tabs[index].title || strcmp(pressedTitle, tabs[index].title) != 0) continue;
        if (match >= 0 || DyyinListClearKindForMergedTab(tabs[index]) != kind) return -1;
        match = (int)index;
    }
    return match;
}
static inline bool DyyinListClearEligibleProfile(bool homeClass, bool detailClass, bool homeMarker, bool detailMarker, bool sameAccount) {
    return sameAccount && ((homeClass && homeMarker) || (detailClass && detailMarker));
}
static inline bool DyyinListClearPrimaryTabIndex(bool primaryContainer, size_t index, size_t viewCount, size_t modelCount) {
    return primaryContainer && viewCount > 0 && index < viewCount && index < modelCount;
}

typedef struct {
    uint64_t generation, ticket;
    size_t total, confirmed, pages, emptyPages;
    bool active, waiting, removing;
} DyyinListClearState;

typedef enum {
    DyyinListClearContinue,
    DyyinListClearComplete,
    DyyinListClearPartial,
    DyyinListClearInvalid,
    DyyinListClearLimit,
    DyyinListClearNoProgress
} DyyinListClearDecision;

static inline void DyyinListClearBegin(DyyinListClearState *s) {
    uint64_t next = s->generation + 1;
    *s = (DyyinListClearState){.generation = next, .active = true};
}
static inline void DyyinListClearStop(DyyinListClearState *s) {
    s->active = false; s->waiting = false; ++s->generation;
}
static inline uint64_t DyyinListClearIssue(DyyinListClearState *s) {
    if (!s->active || s->waiting) return 0;
    s->waiting = true; return ++s->ticket;
}
static inline bool DyyinListClearIsCurrent(const DyyinListClearState *s, uint64_t generation, uint64_t ticket) {
    return s->active && s->waiting && s->generation == generation && s->ticket == ticket;
}
static inline bool DyyinListClearConsume(DyyinListClearState *s, uint64_t generation, uint64_t ticket) {
    if (!DyyinListClearIsCurrent(s, generation, ticket)) return false;
    s->waiting = false; return true;
}
static inline DyyinListClearDecision DyyinListClearPage(DyyinListClearState *s, size_t fresh, bool more, bool advanced) {
    if (!s->active || s->removing) return DyyinListClearInvalid;
    if (fresh > DYYIN_LIST_CLEAR_MAX_ITEMS - s->total || ++s->pages > DYYIN_LIST_CLEAR_MAX_PAGES)
        return DyyinListClearLimit;
    s->total += fresh; s->emptyPages = fresh ? 0 : s->emptyPages + 1;
    if (more && (!advanced || s->emptyPages >= 3)) return DyyinListClearNoProgress;
    return more ? DyyinListClearContinue : DyyinListClearComplete;
}
static inline DyyinListClearDecision DyyinListClearLimitedPage(DyyinListClearState *s, size_t fresh, bool more, bool advanced, size_t limit) {
    if (!limit || limit > DYYIN_LIST_CLEAR_MAX_ITEMS || s->total > limit || fresh > limit - s->total) return DyyinListClearInvalid;
    return DyyinListClearPage(s, fresh, more && s->total + fresh < limit, advanced);
}
static inline DyyinListClearDecision DyyinListClearBatchResult(DyyinListClearState *s, size_t submitted, size_t failed, bool verified) {
    if (!s->active || !s->removing || !verified || submitted == 0 || submitted > DYYIN_LIST_CLEAR_BATCH ||
        failed > submitted || s->confirmed > s->total || submitted > s->total - s->confirmed)
        return DyyinListClearInvalid;
    s->confirmed += submitted - failed;
    if (failed) return DyyinListClearPartial;
    return s->confirmed == s->total ? DyyinListClearComplete : DyyinListClearContinue;
}
#endif
