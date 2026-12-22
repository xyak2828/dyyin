// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_RED_ENVELOPE_POLICY_H
#define DYYIN_RED_ENVELOPE_POLICY_H

#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <math.h>
#define DyyinRE_CAPACITY 256
#define DyyinRE_ID_BYTES 96
#define DyyinRE_MAX_OPENS 2
#define DyyinRE_OPEN_TIMEOUT 8.0
#define DyyinRE_RETRY_DELAY 4.0

static inline double DyyinREDiscoveryDelay(unsigned failures, bool dirty) {
    return dirty ? 0.25 : failures ? fmin(60.0,5.0*failures) : 15.0;
}
static inline double DyyinREDiscoveryNextFetch(double now, double requestedAt, unsigned failures, bool dirty) {
    return fmax(requestedAt+1.0,now+DyyinREDiscoveryDelay(failures,dirty));
}

typedef enum {
    DyyinREQuietUnbound, DyyinREQuietControllerBinding, DyyinREQuietConfigBinding,
    DyyinREQuietContextBinding, DyyinREQuietConflictingBindings
} DyyinREQuietBinding;

static inline DyyinREQuietBinding DyyinREQuietExistingBinding(const void *controller,
                                                              const void *config, const void *context) {
    const void *bound=controller ? controller : config ? config : context;
    if ((controller && controller!=bound) || (config && config!=bound) || (context && context!=bound))
        return DyyinREQuietConflictingBindings;
    return controller ? DyyinREQuietControllerBinding : config ? DyyinREQuietConfigBinding :
        context ? DyyinREQuietContextBinding : DyyinREQuietUnbound;
}

typedef struct {
    bool currentSource, entranceAttached, currentMember, terminal;
    double now, sampledAt, deadline;
    bool deadlineKnown;
} DyyinREAvailability;

static inline bool DyyinRECurrentBox(DyyinREAvailability a) {
    if (!a.currentSource || !a.currentMember || a.terminal ||
        !isfinite(a.now) || !isfinite(a.sampledAt) || a.sampledAt<0 ||
        a.now<a.sampledAt || a.now-a.sampledAt>30) return false;
    return !a.deadlineKnown || (isfinite(a.deadline) && a.now<=a.deadline+30);
}
static inline bool DyyinREAvailable(DyyinREAvailability a) {
    return a.entranceAttached && DyyinRECurrentBox(a);
}

typedef enum {
    DyyinREReasonNone, DyyinREReasonProof, DyyinREReasonFans,
    DyyinREReasonFollow, DyyinREReasonPaid, DyyinREReasonTask,
    DyyinREReasonUnknown, DyyinREReasonNonOrdinary, DyyinREReasonExpired,
    DyyinREReasonAnonymous, DyyinREReasonDisabled, DyyinREReasonBackground,
    DyyinREReasonContext, DyyinREReasonLimit, DyyinREReasonPanel,
    DyyinREReasonButton, DyyinREReasonStopped, DyyinREReasonIdentity, DyyinREReasonPageError, DyyinREReasonManual
} DyyinREReason;
typedef enum {
    DyyinREWaiting, DyyinREOpening, DyyinREInspecting, DyyinRESubmitted,
    DyyinREReceived, DyyinRESkipped, DyyinREExhausted, DyyinRECancelled
} DyyinREState;
typedef struct {
    bool freeExplicit, unconditionalExplicit;
    DyyinREReason veto;
    bool oneDiamond, priceConfirmed, opaqueRequirement, requiresPrice, ticketFree;
} DyyinREProof;
typedef struct {
    char account[DyyinRE_ID_BYTES], room[DyyinRE_ID_BYTES], box[DyyinRE_ID_BYTES];
    DyyinREState state;
    DyyinREReason reason;
    DyyinREProof proof;
    unsigned opens, claims, resultChecks, deferrals;
    bool present, clockKnown, deadlineSet, joinBeforeDraw, inspectAnyTime, pageWaiting, drawClockKnown, eventSent, submittedOneDiamond, participationConfirmed, waitingEvidenceSet;
    double deadline, nextOpenAt, nextResultAt, waitingEvidenceAt;
} DyyinREEntry;
typedef struct {
    DyyinREEntry entries[DyyinRE_CAPACITY];
    size_t count;
    char account[DyyinRE_ID_BYTES], room[DyyinRE_ID_BYTES];
    uint64_t generation, serial;
    int active;
    bool running;
    double openedAt, observedAt;
    bool observedClockSet;
    DyyinREReason stopReason, visitPause;
} DyyinRELedger;
typedef struct { uint64_t generation, serial; int index; } DyyinREToken;

static inline bool DyyinREValidID(const char *s) {
    if (!s || !*s) return false;
    size_t n = 0;
    for (; n < DyyinRE_ID_BYTES && s[n]; n++)
        if ((unsigned char)s[n] <= 32 || (unsigned char)s[n] == 127) return false;
    return n < DyyinRE_ID_BYTES && !(n==1 && s[0]=='0');
}
static inline bool DyyinREExact(const char *s, const char *v) { return s && !strcmp(s,v); }

static inline bool DyyinREOnePrice(const char *s) {
    if (!s) return false;
    if (!strncmp(s,"抢",sizeof("抢")-1)) s+=sizeof("抢")-1;
    return DyyinREExact(s,"需1钻") || DyyinREExact(s,"需支付1钻") ||
           DyyinREExact(s,"(需1钻)") || DyyinREExact(s,"(需支付1钻)") ||
           DyyinREExact(s,"（需1钻）") || DyyinREExact(s,"（需支付1钻）") ||
           DyyinREExact(s,"需1钻石") || DyyinREExact(s,"需支付1钻石") ||
           DyyinREExact(s,"需1抖钻") || DyyinREExact(s,"需支付1抖钻");
}
static inline bool DyyinRETicketMessage(const char *s) {
    return DyyinREExact(s,"送出1个人气票礼物需要支付1钻，确定支付吗？") ||
           DyyinREExact(s,"送出1个人气票礼物需要支付1钻,确定支付吗?") ||
           DyyinREExact(s,"送出1个人气票礼物需要支付1钻，确定支付吗?");
}
static inline bool DyyinRERushPrice(const char *s) {
    return DyyinREOnePrice(s) && !strncmp(s,"抢",sizeof("抢")-1);
}

static inline DyyinREProof DyyinREReadText(const char *s, bool conditionField) {
    DyyinREProof p = {0};
    if (!s || !*s) return p;
    if (!conditionField && (DyyinREExact(s,"规则") || DyyinREExact(s,"红包规则"))) return p;
    if (DyyinREExact(s,"免费且无需条件") || DyyinREExact(s,"免费无条件领取") ||
        DyyinREExact(s,"免费领取，无需任何条件")) {
        p.freeExplicit = p.unconditionalExplicit = true; return p;
    }
    if (DyyinREExact(s,"免费") || DyyinREExact(s,"免费红包") ||
        DyyinREExact(s,"免费普通红包") || DyyinREExact(s,"免费领取")) {
        p.freeExplicit = true; return p;
    }
    if (DyyinREExact(s,"无需条件") || DyyinREExact(s,"无需任何条件") ||
        DyyinREExact(s,"无需额外条件") || DyyinREExact(s,"无参与条件") ||
        DyyinREExact(s,"无条件领取")) { p.unconditionalExplicit = true; return p; }
    if (DyyinREExact(s,"开奖时需在直播间") || DyyinREExact(s,"开奖时需在直播间内") ||
        DyyinREExact(s,"随机开奖，开奖时需在直播间") || DyyinREExact(s,"随机开奖,开奖时需在直播间")) return p;
    if (DyyinREExact(s,"送小心心💞抢红包") || DyyinREExact(s,"送小心心抢红包") ||
        DyyinREExact(s,"送人气票抢红包") || DyyinREExact(s,"送人气票可抢红包") ||
        DyyinREExact(s,"送1个人气票可抢红包") || DyyinREExact(s,"送人气票礼物可抢红包")) {
        p.requiresPrice=true; return p;
    }
    if (DyyinREOnePrice(s)) {
        p.veto=DyyinREReasonPaid; p.oneDiamond=true; return p;
    }

    if (strstr(s,"付费") || strstr(s,"支付") || strstr(s,"充值") ||
        strstr(s,"送礼") || strstr(s,"消耗") || strstr(s,"扣除") ||
        strstr(s,"购买") || strstr(s,"花费") || strstr(s,"开通") ||
        strstr(s,"送小心心") || strstr(s,"送人气票") || strstr(s,"赠送人气票") ||
        (strstr(s,"需") && (strstr(s,"钻") || strstr(s,"抖币") || strstr(s,"人气票")))) p.veto = DyyinREReasonPaid;
    else if (strstr(s,"粉丝") || strstr(s,"灯牌")) p.veto = DyyinREReasonFans;
    else if (strstr(s,"关注") && (conditionField ||
             !(DyyinREExact(s,"关注") || DyyinREExact(s,"已关注") || DyyinREExact(s,"+关注")))) p.veto = DyyinREReasonFollow;
    else if (strstr(s,"任务") || strstr(s,"分享") || strstr(s,"评论") ||
             strstr(s,"口令") || strstr(s,"观看满") || strstr(s,"邀请")) p.veto = DyyinREReasonTask;
    else if (conditionField || strstr(s,"条件") || strstr(s,"规则") ||
             strstr(s,"要求") || strstr(s,"需要") || strstr(s,"非免费") ||
             strstr(s,"不免费") || strstr(s,"登录") || strstr(s,"验证") ||
             strstr(s,"认证") || strstr(s,"绑定") || strstr(s,"门槛") || strstr(s,"等级")) p.veto = DyyinREReasonUnknown;
    return p;
}
static inline bool DyyinREClaimLabel(const char *s);

static inline bool DyyinRELooksLikeCondition(const char *s) {
    if (!s || !*s || DyyinREClaimLabel(s)) return false;
    if (DyyinREReadText(s,false).unconditionalExplicit) return false;
    if ((strstr(s,"需在直播间") || strstr(s,"需要在直播间")) &&
        !strstr(s,"灯牌") && !strstr(s,"粉丝") && !strstr(s,"钻") &&
        !strstr(s,"关注") && !strstr(s,"条件") && !strstr(s,"等级")) return false;
    return strstr(s,"条件") || strstr(s,"要求") || strstr(s,"需") || strstr(s,"需要") ||
        strstr(s,"粉丝团") || strstr(s,"灯牌") || strstr(s,"关注后") || strstr(s,"等级") ||
        strstr(s,"门槛") || strstr(s,"口令") || strstr(s,"任务") || strstr(s,"付费") ||
        strstr(s,"送礼") || (strstr(s,"钻") && strstr(s,"需"));
}
static inline DyyinREProof DyyinREMergeProof(DyyinREProof a, DyyinREProof b) {

    a.requiresPrice |= b.requiresPrice;
    bool price=a.oneDiamond || b.oneDiamond;
    if (price && a.opaqueRequirement && a.veto==DyyinREReasonUnknown) a.veto=DyyinREReasonNone;
    bool conflict=price && ((a.veto && !a.oneDiamond) || (b.veto && !b.oneDiamond));
    if (b.veto) a.opaqueRequirement=false;
    a.oneDiamond=price && !conflict;
    a.priceConfirmed=a.oneDiamond && (a.priceConfirmed || b.priceConfirmed);
    a.freeExplicit |= b.freeExplicit; a.unconditionalExplicit |= b.unconditionalExplicit;
    if (b.veto != DyyinREReasonNone && (a.veto == DyyinREReasonNone || a.veto == DyyinREReasonUnknown || b.veto == DyyinREReasonPaid)) a.veto = b.veto;
    if (conflict) a.veto=DyyinREReasonPaid;
    return a;
}

static inline DyyinREProof DyyinREInspectPrice(DyyinREProof proof, bool allow) {
    if (proof.requiresPrice && !allow) proof.veto=DyyinREReasonPaid;
    if (proof.oneDiamond) {
        if (!allow) proof.veto=DyyinREReasonPaid;
        else if (proof.veto==DyyinREReasonPaid) proof.veto=DyyinREReasonNone;
    }
    return proof;
}
static inline DyyinREProof DyyinREAuthorizePrice(DyyinREProof proof, bool allow, bool visiblePrice, bool rush) {
    if (!proof.oneDiamond) return proof;
    proof.priceConfirmed=allow && visiblePrice && rush && proof.veto==DyyinREReasonPaid;
    if (proof.priceConfirmed) {
        proof.veto=DyyinREReasonNone;
        proof.freeExplicit=false;
        proof.unconditionalExplicit=true;
    }
    return proof;
}
static inline DyyinREReason DyyinREEligibility(DyyinREProof p) {
    if (p.requiresPrice && !p.priceConfirmed) return DyyinREReasonPaid;
    if (p.oneDiamond) return p.priceConfirmed && !p.veto ? DyyinREReasonNone : DyyinREReasonPaid;
    return p.veto != DyyinREReasonNone ? p.veto :
        p.freeExplicit && p.unconditionalExplicit ? DyyinREReasonNone : DyyinREReasonProof;
}
static inline bool DyyinREHardVeto(DyyinREReason reason) {
    return reason == DyyinREReasonFans || reason == DyyinREReasonFollow ||
        reason == DyyinREReasonPaid || reason == DyyinREReasonTask ||
        reason == DyyinREReasonNonOrdinary;
}

static inline DyyinREProof DyyinREResolvePanelProof(DyyinREProof model, DyyinREProof panel) {

    if (panel.ticketFree && !panel.veto && panel.freeExplicit && panel.unconditionalExplicit &&
        !panel.oneDiamond && !panel.priceConfirmed && !panel.requiresPrice &&
        (model.requiresPrice || model.oneDiamond) && (!model.veto ||
            (model.veto==DyyinREReasonPaid && model.oneDiamond) ||
            (model.veto==DyyinREReasonUnknown && model.opaqueRequirement))) return panel;
    if (model.opaqueRequirement && !panel.priceConfirmed && !panel.veto) return model;
    if (panel.priceConfirmed && model.veto==DyyinREReasonUnknown && !model.opaqueRequirement)
        return (DyyinREProof){.veto=DyyinREReasonPaid};
    DyyinREProof merged = DyyinREMergeProof(model,panel);
    if (model.veto == DyyinREReasonUnknown && panel.veto == DyyinREReasonNone &&
        panel.unconditionalExplicit) merged.veto = DyyinREReasonNone;
    return merged;
}
static inline bool DyyinREClaimLabel(const char *s) {
    return DyyinREExact(s,"抢") || DyyinRERushPrice(s) || DyyinREExact(s,"抢红包") || DyyinREExact(s,"立即抢") || DyyinREExact(s,"领取") || DyyinREExact(s,"立即领取") ||
        DyyinREExact(s,"领取红包") || DyyinREExact(s,"免费领取") ||
        DyyinREExact(s,"免费无条件领取");
}
static inline bool DyyinRETerminal(DyyinREState s) {
    return s == DyyinRESubmitted || s == DyyinREReceived || s == DyyinRESkipped ||
        s == DyyinREExhausted || s == DyyinRECancelled;
}
static inline void DyyinREInit(DyyinRELedger *l) {
    memset(l,0,sizeof(*l)); l->active = -1; l->generation = 1;
}
static inline void DyyinRECancel(DyyinRELedger *l, DyyinREReason reason) {
    ++l->generation; l->running = false; l->stopReason = reason;
    if (l->active >= 0) {
        DyyinREEntry *e = &l->entries[l->active];
        if (!DyyinRETerminal(e->state)) { e->state = DyyinRECancelled; e->reason = reason; }
    }
    l->active = -1;
}
static inline bool DyyinREBind(DyyinRELedger *l, const char *account, const char *room,
                               bool anonymous, bool identityBlocked, bool enabled, bool foreground) {

    DyyinREReason stop = anonymous ? DyyinREReasonAnonymous : identityBlocked ? DyyinREReasonIdentity : !enabled ? DyyinREReasonDisabled :
        !foreground ? DyyinREReasonBackground :
        !DyyinREValidID(account) || !DyyinREValidID(room) ? DyyinREReasonContext : DyyinREReasonNone;
    if (stop) { DyyinRECancel(l,stop); return false; }
    bool changed = strcmp(l->account,account) || strcmp(l->room,room);
    if (changed) {
        DyyinRECancel(l,DyyinREReasonContext);
        strcpy(l->account,account); strcpy(l->room,room); l->visitPause=DyyinREReasonNone;
        for (size_t i=0;i<l->count;i++) l->entries[i].present = false;
    }
    if (l->visitPause) { l->running=false; l->stopReason=l->visitPause; return false; }
    l->running = true; l->stopReason = DyyinREReasonNone; return true;
}
static inline bool DyyinREInContext(const DyyinRELedger *l, const DyyinREEntry *e) {
    return !strcmp(l->account,e->account) && !strcmp(l->room,e->room);
}

static inline void DyyinREPauseVisit(DyyinRELedger *l, DyyinREReason reason) {
    if (!reason) return;
    DyyinRECancel(l,reason); l->visitPause=reason;
}
static inline void DyyinREResumeVisit(DyyinRELedger *l) {
    DyyinREReason reason=l->visitPause; l->visitPause=DyyinREReasonNone;
    if (!reason) return;
    for (size_t i=0;i<l->count;i++) {
        DyyinREEntry *e=&l->entries[i];
        if (DyyinREInContext(l,e) && !e->claims && e->reason==reason &&
            e->opens<DyyinRE_MAX_OPENS && (e->state==DyyinRECancelled || e->state==DyyinRESkipped)) {
            e->state=DyyinREWaiting; e->reason=DyyinREReasonNone;
        }
    }
}
static inline bool DyyinREWillContinue(const DyyinREEntry *e, bool authorized, bool paused) {
    return e && authorized && !paused && e->present && !DyyinRETerminal(e->state) &&
        !DyyinREHardVeto(e->proof.veto) && e->opens<DyyinRE_MAX_OPENS;
}
static inline void DyyinREBeginSnapshot(DyyinRELedger *l) {
    for (size_t i=0;i<l->count;i++) if (DyyinREInContext(l,&l->entries[i])) l->entries[i].present = false;
}
static inline bool DyyinREClockValid(const DyyinRELedger *l, double now) {
    return isfinite(now) && now>=0 && (!l->observedClockSet || now>=l->observedAt);
}
static inline int DyyinREObserve(DyyinRELedger *l, const char *box, double remaining,
                                 double now, DyyinREProof proof, bool received, bool expired) {
    if (!l->running || !DyyinREValidID(box)) return -1;
    if (!DyyinREClockValid(l,now)) { DyyinRECancel(l,DyyinREReasonUnknown); return -1; }
    l->observedAt=now; l->observedClockSet=true;
    int index = -1;
    for (size_t i=0;i<l->count;i++) if (DyyinREInContext(l,&l->entries[i]) && !strcmp(l->entries[i].box,box)) { index=(int)i; break; }
    if (index < 0) {
        if (l->count == DyyinRE_CAPACITY) return -1;
        index = (int)l->count++; DyyinREEntry *e = &l->entries[index];
        memset(e,0,sizeof(*e)); strcpy(e->account,l->account); strcpy(e->room,l->room); strcpy(e->box,box);
    }
    DyyinREEntry *e = &l->entries[index]; e->present = true; e->proof = proof;
    if (e->drawClockKnown) {

    } else if (isfinite(remaining) && remaining >= 0 && remaining <= 86400 && isfinite(now+remaining)) {
        double deadline = now + remaining;

        if (!e->deadlineSet || deadline < e->deadline) e->deadline = deadline;
        e->clockKnown = e->deadlineSet = true;
    } else {
        e->clockKnown = false;
    }

    bool retryPrice=e->reason==DyyinREReasonPaid &&
        ((proof.veto==DyyinREReasonNone && (proof.oneDiamond || proof.requiresPrice)) ||
         (proof.requiresPrice && proof.opaqueRequirement && proof.veto==DyyinREReasonUnknown));
    if (e->state==DyyinRESkipped && !e->opens && !e->claims &&
        (retryPrice || ((e->reason==DyyinREReasonUnknown || e->reason==DyyinREReasonProof) && proof.veto==DyyinREReasonNone))) {
        e->state=DyyinREWaiting; e->reason=DyyinREReasonNone;
    }
    if (received) { e->state = DyyinREReceived; e->reason = DyyinREReasonNone; }
    else if (!DyyinRETerminal(e->state)) {
        if (expired) { e->state = DyyinRESkipped; e->reason = DyyinREReasonExpired; }
        else if (proof.veto && proof.veto != DyyinREReasonUnknown) { e->state = DyyinRESkipped; e->reason = proof.veto; }
        else if (proof.veto == DyyinREReasonUnknown && e->state != DyyinREOpening && e->state != DyyinREInspecting) {
            e->state = DyyinREWaiting; e->reason = DyyinREReasonUnknown;
        }
    }
    return index;
}
static inline double DyyinRERemaining(const DyyinREEntry *e, double now) {
    return e->clockKnown && isfinite(now) ? fmax(0,e->deadline-now) : -1;
}
static inline bool DyyinRETimeReady(const DyyinREEntry *e, double now) {
    double remaining=DyyinRERemaining(e,now);
    return e->inspectAnyTime || (e->clockKnown && (e->joinBeforeDraw ? remaining>0 : remaining==0));
}
static inline bool DyyinRETokenValid(const DyyinRELedger *l, DyyinREToken t) {
    return l->running && t.generation == l->generation && t.serial == l->serial &&
        t.index >= 0 && t.index == l->active && (size_t)t.index < l->count &&
        l->entries[t.index].present && DyyinREInContext(l,&l->entries[t.index]);
}

static inline bool DyyinREObserveDrawCountdown(DyyinRELedger *l, DyyinREToken t, double seconds, double now) {
    if (!DyyinRETokenValid(l,t) || !DyyinREClockValid(l,now) || !isfinite(seconds) ||
        seconds<0 || seconds>86400 || !isfinite(now+seconds)) return false;
    DyyinREEntry *e=&l->entries[t.index];
    if (!e->claims) return false;
    double deadline=now+seconds;
    if (!e->drawClockKnown || deadline<e->deadline) e->deadline=deadline;
    e->drawClockKnown=e->clockKnown=e->deadlineSet=true;
    return true;
}
static inline int DyyinRENext(const DyyinRELedger *l, double now) {
    if (!l->running || l->active >= 0 || !DyyinREClockValid(l,now)) return -1;
    int chosen = -1;
    for (size_t i=0;i<l->count;i++) {
        const DyyinREEntry *e = &l->entries[i];
        if (!DyyinREInContext(l,e) || !e->present || DyyinRETerminal(e->state) ||
            !DyyinRETimeReady(e,now) || e->opens>=DyyinRE_MAX_OPENS ||
            now<e->nextOpenAt || DyyinREHardVeto(e->proof.veto)) continue;
        if (chosen<0 || e->deadline<l->entries[chosen].deadline) chosen=(int)i;
    }
    return chosen;
}
static inline bool DyyinREAcquire(DyyinRELedger *l, int index, double now, DyyinREToken *token) {
    if (!token || !l->running || l->active>=0 || index<0 || (size_t)index>=l->count || !DyyinREClockValid(l,now)) return false;
    DyyinREEntry *e = &l->entries[index];
    if (!e->present || !DyyinREInContext(l,e) || DyyinRETerminal(e->state) ||
        DyyinREHardVeto(e->proof.veto) || !DyyinRETimeReady(e,now) ||
        e->opens>=DyyinRE_MAX_OPENS || now<e->nextOpenAt) return false;
    e->opens++; e->state=DyyinREOpening; e->reason=DyyinREReasonNone;
    l->active=index; l->openedAt=l->observedAt=now; l->observedClockSet=true; ++l->serial;
    *token=(DyyinREToken){l->generation,l->serial,index}; return true;
}

static inline bool DyyinREAcquireResultCheck(DyyinRELedger *l, int index, double now, DyyinREToken *token) {
    if (!token || !l->running || l->active>=0 || index<0 || (size_t)index>=l->count || !DyyinREClockValid(l,now)) return false;
    DyyinREEntry *e=&l->entries[index];
    if (!DyyinREInContext(l,e) || !e->claims || !e->deadlineSet || e->resultChecks>=2 ||
        now<e->deadline+2 || now<e->nextResultAt) return false;
    e->resultChecks++; e->nextResultAt=now+20; e->present=true;
    l->active=index; l->openedAt=l->observedAt=now; l->observedClockSet=true; ++l->serial;
    *token=(DyyinREToken){l->generation,l->serial,index}; return true;
}

static inline bool DyyinREDeferUntilClaim(DyyinRELedger *l, DyyinREToken t, double seconds, double now) {
    if (!DyyinRETokenValid(l,t) || !DyyinREClockValid(l,now) || !isfinite(seconds) || seconds<0 || seconds>86400) return false;
    DyyinREEntry *e=&l->entries[t.index];
    if (e->claims || DyyinRETerminal(e->state) || e->deferrals>=4) return false;
    e->deferrals++; if (e->opens) e->opens--;
    e->state=DyyinREWaiting; e->reason=DyyinREReasonNone;
    e->nextOpenAt=now+fmax(1.0,seconds); e->deadline=now+seconds;
    e->clockKnown=e->deadlineSet=true;
    l->observedAt=now; l->observedClockSet=true; l->active=-1; ++l->serial;
    return true;
}
static inline bool DyyinREMarkInspecting(DyyinRELedger *l, DyyinREToken t) {
    if (!DyyinRETokenValid(l,t) || l->entries[t.index].state!=DyyinREOpening) return false;
    l->entries[t.index].state=DyyinREInspecting; return true;
}
static inline bool DyyinRECommitClaim(DyyinRELedger *l, DyyinREToken t, DyyinREProof panel,
                                     bool sameBox, unsigned enabledTargets, double now) {
    if (!DyyinRETokenValid(l,t) || !sameBox || enabledTargets!=1 || !DyyinREClockValid(l,now) ||
        now<l->openedAt || now-l->openedAt>DyyinRE_OPEN_TIMEOUT) return false;
    DyyinREEntry *e=&l->entries[t.index];
    if (e->state!=DyyinREInspecting || e->claims || !DyyinRETimeReady(e,now) ||
        DyyinREEligibility(DyyinREResolvePanelProof(e->proof,panel))!=DyyinREReasonNone) return false;

    l->observedAt=now; l->observedClockSet=true;
    e->submittedOneDiamond=panel.oneDiamond && panel.priceConfirmed;
    e->claims=1; e->state=DyyinRESubmitted; e->reason=DyyinREReasonNone; return true;
}
static inline bool DyyinREFinish(DyyinRELedger *l, DyyinREToken t, DyyinREReason reason, double now, bool retry) {
    if (!DyyinRETokenValid(l,t) || !DyyinREClockValid(l,now) || now < l->openedAt) return false;
    DyyinREEntry *e=&l->entries[t.index];
    if (!DyyinRETerminal(e->state)) {
        e->reason=reason;
        if (retry && e->opens<DyyinRE_MAX_OPENS) { e->state=DyyinREWaiting; e->nextOpenAt=now+DyyinRE_RETRY_DELAY; }
        else e->state=retry ? DyyinREExhausted : DyyinRESkipped;
    }
    l->observedAt=now; l->observedClockSet=true; l->active=-1; return true;
}

static inline void DyyinREReleaseActiveForRefresh(DyyinRELedger *l, double now) {
    if (l->active<0 || !DyyinREClockValid(l,now)) return;
    DyyinREEntry *e=&l->entries[l->active];
    if (!DyyinRETerminal(e->state)) {
        e->state=e->opens<DyyinRE_MAX_OPENS ? DyyinREWaiting : DyyinREExhausted;
        e->reason=DyyinREReasonContext; e->nextOpenAt=now+DyyinRE_RETRY_DELAY;
    }
    l->active=-1; l->observedAt=now; l->observedClockSet=true; ++l->serial;
}

static inline void DyyinREYieldForDetails(DyyinRELedger *l, double now) {
    if (l->active<0 || !DyyinREClockValid(l,now)) return;
    DyyinREEntry *e=&l->entries[l->active];
    if (!e->claims && !DyyinRETerminal(e->state) && e->opens) --e->opens;
    DyyinREReleaseActiveForRefresh(l,now);
}

static inline bool DyyinREObserveUserClaim(DyyinRELedger *l, int index, double now) {
    if (!l->running || l->visitPause || index<0 || (size_t)index>=l->count || !DyyinREClockValid(l,now)) return false;
    DyyinREEntry *e=&l->entries[index];
    if (!DyyinREInContext(l,e) || e->eventSent) return false;
    DyyinREYieldForDetails(l,now);
    e->claims=1; e->eventSent=true; e->state=DyyinRESubmitted; e->reason=DyyinREReasonNone;
    e->waitingEvidenceSet=false;
    l->observedAt=now; l->observedClockSet=true;
    return true;
}

static inline void DyyinREEndSnapshot(DyyinRELedger *l) {
    if (l->active < 0) return;
    DyyinREEntry *e = &l->entries[l->active];
    if (e->present && DyyinREInContext(l,e)) return;
    if (!DyyinRETerminal(e->state)) { e->state=DyyinRECancelled; e->reason=DyyinREReasonContext; }
    l->active=-1; ++l->serial;
}

static inline size_t DyyinREDisplayStep(size_t selected, size_t count, int direction) {
    if (!count) return 0;
    selected %= count;
    return direction<0 ? (selected ? selected-1 : count-1) : (selected+1)%count;
}
#endif
