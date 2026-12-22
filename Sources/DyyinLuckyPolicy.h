// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_LUCKY_POLICY_H
#define DYYIN_LUCKY_POLICY_H
#include <stdbool.h>
#include <string.h>
#include <math.h>
static inline bool DyyinLuckyRequestExpired(double openedAt, double now) {
    return !isfinite(openedAt) || !isfinite(now) || openedAt <= 0 || now < openedAt || now - openedAt >= 40;
}
static inline bool DyyinLuckyShouldRefreshParticipation(unsigned count, double last, double now) {
    return count < 4 && isfinite(now) && (count == 0 || (isfinite(last) && now - last >= (count < 2 ? 2.5 : 8)));
}
static inline bool DyyinLuckyShouldRefreshConditions(unsigned count, bool pending, double last, double now) {
    if (pending || count >= 3 || !isfinite(now)) return false;
    return count == 0 || (isfinite(last) && now >= last && now - last >= (count == 1 ? 2.5 : 8));
}
typedef enum { DyyinLuckyButtonUnknown, DyyinLuckyButtonJoin, DyyinLuckyButtonSubmitted } DyyinLuckyButtonKind;
static inline DyyinLuckyButtonKind DyyinLuckyClassifyButton(const char *text) {
    if (!text) return DyyinLuckyButtonUnknown;
    const char *join[] = {"参与福袋","一键参与福袋","立即参与福袋","免费参与福袋","参与","立即参与","一键参与","免费参与","参与抽奖","立即参与抽奖","免费立即参与抽奖","点击参与","点击参与福袋","报名","立即报名","报名抽奖","报名福袋","立即报名抽奖","立即报名福袋"};
    for (unsigned i = 0; i < sizeof(join)/sizeof(*join); i++) if (!strcmp(text,join[i])) return DyyinLuckyButtonJoin;
    const char *submitted[] = {"已参与","参与成功","已参与福袋","等待开奖","报名成功"};
    for (unsigned i = 0; i < sizeof(submitted)/sizeof(*submitted); i++) if (!strcmp(text,submitted[i])) return DyyinLuckyButtonSubmitted;
    return DyyinLuckyButtonUnknown;
}
static inline bool DyyinLuckyCanActivate(bool roomValid, bool visible, bool enabled, unsigned matches,
    bool alreadySubmitted, bool conditionsPending, DyyinLuckyButtonKind kind) {
    return roomValid && visible && enabled && matches == 1 && !alreadySubmitted && !conditionsPending && kind == DyyinLuckyButtonJoin;
}
typedef enum {
    DyyinLuckyPlanNone = 0,
    DyyinLuckyPlanOpen = 1 << 0,
    DyyinLuckyPlanPhrase = 1 << 1,
    DyyinLuckyPlanJoin = 1 << 2,
    DyyinLuckyPlanManual = 1 << 3
} DyyinLuckyPlan;
typedef enum {
    DyyinLuckyConditionIgnore, DyyinLuckyConditionPhrase, DyyinLuckyConditionFans, DyyinLuckyConditionManual
} DyyinLuckyConditionKind;
static inline bool DyyinLuckyFanEligible(bool known, bool member, bool active, long long level, long long required) {
    return known && member && active && level >= (required > 0 ? required : 0);
}
static inline bool DyyinLuckyEligibilityFresh(bool sameContext, double checkedAt, double now) {
    return sameContext && checkedAt > 0 && now >= checkedAt && now - checkedAt < 30;
}
typedef enum {
    DyyinLuckyEligibilityNoticeNone, DyyinLuckyEligibilityNoticeFans,
    DyyinLuckyEligibilityNoticeUnknown, DyyinLuckyEligibilityNoticeRestricted
} DyyinLuckyEligibilityNotice;
static inline DyyinLuckyEligibilityNotice DyyinLuckyFanNotice(bool requiresFans, bool pending,
    bool checked, bool known, bool restricted, bool unmet, bool unknownLevel) {
    if (!requiresFans || pending || !checked) return DyyinLuckyEligibilityNoticeNone;
    if (restricted) return DyyinLuckyEligibilityNoticeRestricted;
    if (!known || unknownLevel) return DyyinLuckyEligibilityNoticeUnknown;
    return unmet ? DyyinLuckyEligibilityNoticeFans : DyyinLuckyEligibilityNoticeNone;
}
typedef enum { DyyinLuckyRouteOriginal, DyyinLuckyRouteCancel, DyyinLuckyRouteQuiet } DyyinLuckyRouteAction;
static inline DyyinLuckyRouteAction DyyinLuckyRoutePolicy(bool tagged, bool sameRequest,
    bool requestValid, bool occupied) {
    if (!tagged) return DyyinLuckyRouteOriginal;
    return sameRequest && requestValid && !occupied ? DyyinLuckyRouteQuiet : DyyinLuckyRouteCancel;
}
static inline bool DyyinLuckyConditionIsInstruction(const char *text) {
    if (!text) return false;
    const char *labels[] = {"手动参与", "点击参与", "参与福袋", "点击参与福袋", "无需额外条件"};
    for (unsigned i = 0; i < sizeof(labels)/sizeof(*labels); i++) if (!strcmp(text, labels[i])) return true;
    return false;
}
static inline DyyinLuckyConditionKind DyyinLuckyClassifyCondition(int type, bool validPhrase,
    bool hasText, bool paid, bool fans, bool explicitAction, bool instruction) {
    if (fans) return DyyinLuckyConditionFans;
    if (paid || explicitAction) return DyyinLuckyConditionManual;
    if (type == 3 && validPhrase) return DyyinLuckyConditionPhrase;
    if (instruction) return DyyinLuckyConditionIgnore;
    return hasText || type != 0 ? DyyinLuckyConditionManual : DyyinLuckyConditionIgnore;
}
static inline unsigned DyyinLuckyParticipationPlan(bool enabled, bool currentRoom, bool stopped,
    bool hasPhrase, bool phraseAuthorized, bool phraseAlreadySubmitted, bool extraConditions, bool autoJoin) {
    if (!enabled || !currentRoom || stopped) return DyyinLuckyPlanNone;
    unsigned plan = DyyinLuckyPlanOpen;
    if (!extraConditions && hasPhrase && phraseAuthorized && !phraseAlreadySubmitted) plan |= DyyinLuckyPlanPhrase;
    if (extraConditions || (hasPhrase && !phraseAuthorized) || !autoJoin) plan |= DyyinLuckyPlanManual;
    else plan |= DyyinLuckyPlanJoin;
    return plan;
}
#endif
