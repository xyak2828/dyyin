// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansCheckin.h"
#import "DyyinDrawReminder.h"
#import "DyyinEnhancements.h"
#import "DyyinCore.h"
#import "DyyinCommentExpand.h"
#import "DyyinCommentColor.h"
#import "DyyinCommentVisibility.h"
#import "DyyinCommentSort.h"
#import "DyyinAIComment.h"
#import "DyyinRecordDuration.h"
#import "DyyinProfilePrivacy.h"
#import "DyyinViewHistory.h"
#import "DyyinPlaybackScale.h"
#import "DyyinAdChapters.h"
#import "DyyinAccountSwitch.h"
#import "DyyinEditHistory.h"
#import "DyyinRecall.h"
#import "DyyinLuckyBag.h"
#import "DyyinMessageUI.h"
#import "DyyinRecallNotifications.h"
#import "DyyinPlayback.h"
#import "DyyinCacheCleaner.h"
#import "DyyinFeedFilter.h"
#import "DyyinLiveLike.h"
#import "DyyinAppTarget.h"
#import "DyyinDisplayStats.h"
#import "DyyinSpark.h"
#import "DyyinListClear.h"
#import "DyyinLiveIdentity.h"
#import "DyyinRedEnvelope.h"
#import "DyyinSuperLucky.h"
#import "DyyinBackup.h"
#import "DyyinFeedPresentation.h"
#import "DyyinHomeInteraction.h"
#import "DyyinSeatAudience.h"
#import "DyyinFeedGesture.h"
#import "DyyinTabBarLabels.h"
#import "DyyinLowLikesFilter.h"
#import "DyyinQuietUI.h"
#import "DyyinLiveAnalysisNative.h"
#import "DyyinFansWeb.h"
#import "DyyinNewGroupMute.h"
#import "DyyinAudioBoost.h"
#import "DyyinAudioPlaybackScope.h"
#import "DyyinCaptionSearch.h"
#import "DyyinPinchGuard.h"
#import "DyyinShareParser.h"
#import "DyyinFansService.h"
#import "DyyinNowPlaying.h"
#import "DyyinAutoPlay.h"
#import "DyyinRadarStore.h"

typedef void (*DyyinModuleInstaller)(void);
typedef NS_ENUM(NSUInteger, DyyinModuleIndex) {
    DyyinModuleCore,
    DyyinModuleSettings,
    DyyinModuleFeedPresentation,
    DyyinModulePlayback,
    DyyinModuleDefaultPlayback,
    DyyinModuleAutoPlay,
    DyyinModuleFeedFilter,
    DyyinModuleNowPlaying,
    DyyinModuleDrawReminders,
    DyyinModuleEditHistory,
    DyyinModuleRecall,
    DyyinModuleRecallNotifications,
    DyyinModuleMessageUI,
    DyyinModuleLuckyBag,
    DyyinModuleLiveLike,
    DyyinModuleCacheCleaner,
    DyyinModuleLiveInfo,
    DyyinModuleLiveTools,
    DyyinModuleLiveIdentity,
    DyyinModuleRedEnvelope,
    DyyinModuleSuperLucky,
    DyyinModuleRadar,
    DyyinModuleFans,
    DyyinModuleConfirmation,
    DyyinModuleDisplayStats,
    DyyinModuleSpark,
    DyyinModuleListClear,
    DyyinModuleCommentExpand,
    DyyinModuleCommentColor,
    DyyinModuleCommentSort,
    DyyinModuleCommentVisibility,
    DyyinModuleRecordDuration,
    DyyinModuleProfilePrivacy,
    DyyinModuleAdChapters,
    DyyinModuleAccountSwitch,
    DyyinModuleFeedGesture,
    DyyinModuleAudioBoost,
    DyyinModuleCaptionSearch,
    DyyinModulePinchGuard,
    DyyinModuleTabBarLabels,
    DyyinModuleLowLikes,
    DyyinModuleQuietUI,
    DyyinModuleNewGroupMute,
    DyyinModuleViewHistory,
    DyyinModulePlaybackScale,
    DyyinModuleHomeInteraction,
    DyyinModuleSeatAudience,
    DyyinModuleAIComment,
};
static DyyinModuleInstaller const DyyinModuleInstallers[] = {
    DyyinInstallCoreHooks,
    DyyinInstallSettingsHook,
    DyyinInstallFeedPresentationHooks,
    DyyinInstallPlaybackHooks,
    DyyinInstallDefaultPlaybackHooks,
    DyyinInstallAutoPlay,
    DyyinInstallFeedFilterHooks,
    DyyinInstallNowPlayingHooks,
    DyyinInstallDrawReminders,
    DyyinInstallEditHistory,
    DyyinInstallRecallHooks,
    DyyinInstallRecallNotifications,
    DyyinInstallMessageUIHooks,
    DyyinInstallLuckyBagHooks,
    DyyinInstallLiveLikeHooks,
    DyyinInstallCacheCleanerHooks,
    DyyinInstallLiveInfoHooks,
    DyyinInstallLiveToolsHooks,
    DyyinInstallLiveIdentityHooks,
    DyyinInstallRedEnvelopeHooks,
    DyyinInstallSuperLuckyHooks,
    DyyinInstallRadar,
    DyyinInstallFansHooks,
    DyyinInstallConfirmationHooks,
    DyyinInstallDisplayStats,
    DyyinInstallSpark,
    DyyinInstallListClear,
    DyyinInstallCommentExpand,
    DyyinInstallCommentColor,
    DyyinInstallCommentSort,
    DyyinInstallCommentVisibility,
    DyyinInstallRecordDuration,
    DyyinInstallProfilePrivacy,
    DyyinInstallAdChapters,
    DyyinInstallAccountSwitch,
    DyyinInstallFeedGestureHooks,
    DyyinInstallAudioBoostHooks,
    DyyinInstallCaptionSearch,
    DyyinInstallPinchGuard,
    DyyinInstallTabBarLabels,
    DyyinInstallLowLikesFilter,
    DyyinInstallQuietUI,
    DyyinInstallNewGroupMute,
    DyyinInstallViewHistory,
    DyyinInstallPlaybackScale,
    DyyinInstallHomeInteraction,
    DyyinInstallSeatAudience,
    DyyinInstallAIComment,
};
static const NSUInteger DyyinModuleInstallerCount = sizeof(DyyinModuleInstallers) / sizeof(DyyinModuleInstallers[0]);
static NSUInteger DyyinModuleInstallerIndex;
static BOOL DyyinModuleInstallerCompleted[sizeof(DyyinModuleInstallers) / sizeof(DyyinModuleInstallers[0])];
static BOOL DyyinModuleInstallRunning;
static BOOL DyyinModuleInstallNeedsRetry;
static BOOL DyyinModuleInstallRescanRequested;
static BOOL DyyinModuleInstallScheduled;
static BOOL DyyinInitialModuleInstallStarted;
static BOOL DyyinInitialModuleInstallScheduled;
static void DyyinScheduleModuleInstall(void);
static void DyyinRunModuleInstallBatch(void);
static BOOL DyyinAnyPreferenceEnabled(NSArray<NSString *> *keys) {
    for (NSString *key in keys) if (DyyinBool(key)) return YES;
    return NO;
}
static BOOL DyyinModuleShouldInstall(DyyinModuleIndex module) {
    switch (module) {
        case DyyinModuleCore:
        case DyyinModuleSettings:
        case DyyinModuleAccountSwitch:
            return YES;
        case DyyinModulePlayback:
            return DyyinAnyPreferenceEnabled(@[@"playback.stopAtEnd", @"playback.longPressEnabled"]);
        case DyyinModuleFeedPresentation:
            return DyyinNumber(@"playback.tabBarStyle")>0 || DyyinAnyPreferenceEnabled(@[@"playback.homeFullscreen", @"playback.blockAutoLive", @"playback.hideLiveEntryTip"]);
        case DyyinModuleDefaultPlayback:
            return DyyinBool(@"playback.defaultEnabled");
        case DyyinModuleAutoPlay:
            return DyyinBool(@"autoPlay.enabled");
        case DyyinModuleFeedFilter:
            return DyyinAnyPreferenceEnabled(@[@"experimental.skipAds", @"feed.seen.enabled"]);
        case DyyinModuleNowPlaying:
            return DyyinBool(@"playback.hideNowPlaying");
        case DyyinModuleDrawReminders:
            return DyyinAnyPreferenceEnabled(@[@"lucky.drawReminder", @"superLucky.drawReminder"]);
        case DyyinModuleEditHistory:
            return DyyinBool(@"edit.enabled");
        case DyyinModuleRecall:
            return DyyinAnyPreferenceEnabled(@[@"recall.enabled", @"edit.enabled"]);
        case DyyinModuleRecallNotifications:
            return DyyinAnyPreferenceEnabled(@[@"recall.notifications", @"edit.notifications"]);
        case DyyinModuleLuckyBag:
            return DyyinBool(@"lucky.enabled");
        case DyyinModuleLiveLike:
            return DyyinBool(@"liveLike.enabled");
        case DyyinModuleCacheCleaner:
            return DyyinAnyPreferenceEnabled(@[@"cache.enabled", @"cache.onLaunch", @"cache.onReturn"]);
        case DyyinModuleLiveInfo:
            return DyyinAnyPreferenceEnabled(@[@"liveInfo.viewers", @"liveInfo.duration", @"liveInfo.cardDuration", @"liveTools.cardIdentity"]);
        case DyyinModuleLiveTools:
            return YES;
        case DyyinModuleLiveIdentity:
            return DyyinAnyPreferenceEnabled(@[@"liveTools.stealth", @"liveTools.identityButton", @"liveTools.cardIdentity", @"lamp.autoRenew"]);
        case DyyinModuleRedEnvelope:
            return DyyinAnyPreferenceEnabled(@[@"redEnvelope.enabled", @"redEnvelope.autoClaim"]);
        case DyyinModuleSuperLucky:
            return DyyinBool(@"superLucky.enabled");
        case DyyinModuleFans:
            return DyyinBool(@"fans.enabled");
        case DyyinModuleConfirmation:
            return DyyinAnyPreferenceEnabled(@[@"confirm.like", @"confirm.favorite", @"confirm.follow", @"confirm.commentLike", @"confirm.commentDislike"]);
        case DyyinModuleDisplayStats:
            return DyyinBool(@"displayStats.enabled");
        case DyyinModuleSpark:
            return DyyinBool(@"spark.enabled");
        case DyyinModuleListClear:
            return DyyinBool(@"listClear.enabled");
        case DyyinModuleCommentExpand:
            return DyyinBool(@"comments.enabled");
        case DyyinModuleCommentColor:

            return YES;
        case DyyinModuleAIComment:
            return DyyinBool(@"aiComment.enabled") || [DyyinPreferences() arrayForKey:@"aiComment.toolbarOrder"].count ||
                [DyyinPreferences() arrayForKey:@"aiComment.toolbarHidden"].count;
        case DyyinModuleCommentSort:
            return DyyinBool(@"comments.sortEnabled");
        case DyyinModuleCommentVisibility:
            return DyyinBool(@"comments.visibilityEnabled");
        case DyyinModuleRecordDuration:
            return DyyinBool(@"record.extendedDuration");
        case DyyinModuleProfilePrivacy:
            return DyyinAnyPreferenceEnabled(@[@"profile.defaultWorks", @"privacy.disableVisitUpload"]);
        case DyyinModuleAdChapters:
            return DyyinBool(@"playback.skipAdChapters");
        case DyyinModuleFeedGesture:
            return DyyinBool(@"playback.splitHorizontalSwipe");
        case DyyinModuleAudioBoost:
            return DyyinNumber(@"playback.audioBoost")>=30;
        case DyyinModuleCaptionSearch:
            return DyyinBool(@"caption.disableSearchJump");
        case DyyinModulePinchGuard:
            return DyyinBool(@"playback.pinchLock");
        case DyyinModuleTabBarLabels:
            return DyyinBool(@"tabLabels.enabled");
        case DyyinModuleViewHistory:
            return DyyinBool(@"privacy.disableViewUpload");
        case DyyinModuleSeatAudience:
            return DyyinBool(@"seatAudience.enabled");
        case DyyinModuleHomeInteraction:
            return DyyinAnyPreferenceEnabled(@[@"playback.keepHomeOnRetap", @"playback.disableHomeDoubleColumn", @"playback.disableRecommendPullRefresh"]);
        case DyyinModulePlaybackScale:
            return DyyinBool(@"playbackScale.enabled") && (DyyinNumber(@"playbackScale.right")!=1 || DyyinNumber(@"playbackScale.nickname")!=1 || DyyinNumber(@"playbackScale.caption")!=1);
        case DyyinModuleNewGroupMute:
            return DyyinBool(@"messages.autoMuteNewGroups") || DyyinBool(@"messages.foldKeepNotifications");
        case DyyinModuleLowLikes:
            return DyyinBool(@"feed.lowLikes.enabled");
        case DyyinModuleQuietUI:
            return DyyinBool(@"share.hideCreateGroup") || DyyinBool(@"tabLabels.hideBadges");
        case DyyinModuleMessageUI:
            return DyyinAnyPreferenceEnabled(@[@"time.enabled", @"recall.enabled", @"edit.enabled"]);
        case DyyinModuleRadar:

            return YES;
    }
    return NO;
}
static void DyyinInstallModules(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallModules(); });
        return;
    }
    if (DyyinModuleInstallRunning) {
        DyyinModuleInstallRescanRequested = YES;
        return;
    }
    if (DyyinModuleInstallerIndex >= DyyinModuleInstallerCount) DyyinModuleInstallerIndex = 0;
    DyyinModuleInstallRunning = YES;
    DyyinInitialModuleInstallStarted = YES;
    DyyinRunModuleInstallBatch();
}
static void DyyinRunModuleInstallBatch(void) {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive || !DyyinActiveWindow()) {
        DyyinModuleInstallRunning = NO;
        DyyinModuleInstallNeedsRetry = YES;
        return;
    }
    while (DyyinModuleInstallerIndex < DyyinModuleInstallerCount) {
        NSUInteger index = DyyinModuleInstallerIndex++;
        if (DyyinModuleInstallerCompleted[index] || !DyyinModuleShouldInstall((DyyinModuleIndex)index)) continue;
        DyyinModuleInstallers[index]();
        DyyinModuleInstallerCompleted[index] = YES;
        break;
    }
    if (DyyinModuleInstallerIndex < DyyinModuleInstallerCount) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.025 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            DyyinRunModuleInstallBatch();
        });
        return;
    }

    DyyinModuleInstallRunning = NO;
    if (DyyinModuleInstallNeedsRetry || DyyinModuleInstallRescanRequested) {
        DyyinModuleInstallNeedsRetry = NO;
        DyyinModuleInstallRescanRequested = NO;
        DyyinModuleInstallerIndex = 0;
        DyyinScheduleModuleInstall();
    }
}
static void DyyinScheduleInitialModuleInstall(void) {
    if (DyyinInitialModuleInstallStarted || DyyinInitialModuleInstallScheduled) return;
    DyyinInitialModuleInstallScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.85 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DyyinInitialModuleInstallScheduled = NO;
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive || !DyyinActiveWindow()) return;
        DyyinModuleInstallNeedsRetry = NO;
        DyyinInstallModules();
    });
}
static void DyyinShowBackupCompletionIfVisible(void) {
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || !DyyinActiveWindow()) return;
    NSString *message=DyyinBackupTakeCompletion(); if (message) DyyinSuccessToast(message);
}
static BOOL DyyinModulesNeedInstall;
static void DyyinScheduleModuleInstall(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinScheduleModuleInstall(); });
        return;
    }
    if (!DyyinInitialModuleInstallStarted) return;
    if (DyyinModuleInstallRunning) {
        DyyinModuleInstallRescanRequested = YES;
        return;
    }
    if (DyyinModuleInstallScheduled) return;
    DyyinModuleInstallScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35*NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DyyinModuleInstallScheduled = NO;
        if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || !DyyinActiveWindow()) {
            DyyinModulesNeedInstall=YES;
            return;
        }
        DyyinModulesNeedInstall=NO;
        DyyinInstallModules();
    });
}
// 自证（1.0.4 cookie5）：新 dylib 一加载就把进程内含 dyyin 的 image 路径与份数
// 写到 App 容器 Application Support/dyyin/images.log（只路径，不含任何凭据）。
// 不依赖任何插件类注册，旧副本影子也挡不住；份数 >1 即实锤两份同时加载。
#include <mach-o/dyld.h>
#include <dlfcn.h>
#include <string.h>
__attribute__((constructor)) static void DyyinImagesProofV103(void) {
    @autoreleasepool {
        NSMutableArray *paths = [NSMutableArray new];
        uint32_t n = _dyld_image_count();
        for (uint32_t i = 0; i < n; i++) {
            const char *name = _dyld_get_image_name(i);
            if (name && strcasestr(name, "dyyin")) [paths addObject:[NSString stringWithUTF8String:name]];
        }
        Dl_info info; NSString *selfPath = @"未知";
        if (dladdr((const void *)DyyinImagesProofV103, &info) && info.dli_fname)
            selfPath = [NSString stringWithUTF8String:info.dli_fname];
        NSString *dir = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject
                         stringByAppendingPathComponent:@"dyyin"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *body = [NSString stringWithFormat:@"构建标识: 1.0.4 cookie5-20261225\n本版image: %@\n进程内dyyin image共%lu份:\n%@\n",
                          selfPath, (unsigned long)paths.count,
                          paths.count ? [paths componentsJoinedByString:@"\n"] : @"无"];
        [body writeToFile:[dir stringByAppendingPathComponent:@"images.log"]
               atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}
__attribute__((constructor)) static void DyyinStartV103(void) {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        if ([bundle.bundlePath.pathExtension isEqualToString:@"appex"] ||
            [bundle objectForInfoDictionaryKey:@"NSExtension"]) return;
        NSString *executable = bundle.executablePath.lastPathComponent;
        if (!DyyinAppTargetMatches(bundle.bundleIdentifier.UTF8String, executable.UTF8String)) return;


        if (DyyinModuleShouldInstall(DyyinModuleTabBarLabels) && !DyyinBackupHasPendingOperation())
            DyyinPrepareTabBarLabelsForLaunch();
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
            BOOL ready=DyyinBackupApplyPending();
            dispatch_async(dispatch_get_main_queue(), ^{
            if(!ready) { DyyinShowNotice(DyyinTopController(),@"插件记录待恢复",DyyinBackupStatus()); return; }

            DyyinRegisterDefaults();
            if (DyyinBool(@"playback.backgroundMix")) DyyinInstallBackgroundMix();
            if (DyyinModuleShouldInstall(DyyinModuleTabBarLabels)) {
                DyyinInstallTabBarLabels();
                DyyinModuleInstallerCompleted[DyyinModuleTabBarLabels] = YES;
            }
            if (DyyinModuleShouldInstall(DyyinModuleAudioBoost)) DyyinInstallAudioBoostHooks();
            DyyinStartFansCheckin();
            DyyinFansWebCookieCaptureInstallV102(); // 账号 Cookie 请求头捕获兜底，启动即装
            DyyinLANativeCaptureInstall(); // 1.1-34 会员探针：启动即装原生捕获，打开会员页前钩子已就位
            DyyinInstallShareParser();
            if (DyyinModuleShouldInstall(DyyinModuleFeedPresentation)) DyyinInstallFeedPresentationHooks();
            DyyinShowBackupCompletionIfVisible();
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification) {
                    if (!DyyinInitialModuleInstallStarted) DyyinScheduleInitialModuleInstall();
                    else if (DyyinModulesNeedInstall || DyyinModuleInstallNeedsRetry) DyyinScheduleModuleInstall();
                    DyyinShowBackupCompletionIfVisible();
                }];
            for (NSNotificationName name in @[UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeKeyNotification, UISceneDidActivateNotification]) {
                [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *notification) { DyyinScheduleInitialModuleInstall(); }];
            }
            DyyinScheduleInitialModuleInstall();
            [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil
                queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
                    NSString *key = notification.userInfo[@"key"];
                    if ((!key.length || [key isEqual:@"playback.backgroundMix"]) && DyyinBool(@"playback.backgroundMix")) DyyinInstallBackgroundMix();
                    DyyinScheduleModuleInstall();
                    if (!key.length || [key hasPrefix:@"lucky."] || [key hasPrefix:@"liveTools."] || [key isEqualToString:@"appearance"] || [key isEqualToString:@"accent"]) DyyinLuckyPreferencesChanged();
                    if (!key.length || [@[@"recall.enabled", @"recall.retentionDays", @"recall.maxRecords"] containsObject:key]) DyyinRecallMaintenance();
                }];
            });
        });
    }
}
