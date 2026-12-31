// 项目许可见 LICENSE，第三方声明见 NOTICE。
// 1.0.81 修竖屏顶部被裁/黑边 + 自动切换有时没声音：竖屏视频（高≥宽）
// 一律 AspectFill 铺满宿主，不再因与宿主比例差 >1.18 被内缩露边、与原生
// 铺满画面错位；只有横屏视频（宽>高）进竖屏宿主才 Aspect 完整显示。
// 无声根因：叠层源可能只有视频轨（无音频轨），旧版照样静掉原生、开叠层
// 声音，结果两边都没声；且揭示后维护只重申原生静音、从不校验叠层是否
// 真在出声，叠层被静音/音量归零后一直无声。改为揭示前查音频轨：无音频
// 先换下一个地址，实在没有则保留原生声音只换画面；揭示后每约 0.8 秒
// 持续校验单声有声（叠层出声则重申叠层不静音+音量1+原生静音，原生
// 出声则恢复原生且叠层保持静音），绝不双声也不无声。
// 1.0.80 修切档后从头播：旧版原生进度只读 graph 第一个时间字段（常为 0/静态值），
// 预加载 seek 未就绪就开播、揭示前对齐 seek 不校验实际时间且超时也揭示，
// 播到 10 秒切 4K 叠层从 0 播、进度条仍原进度。改为原生进度多源快照
// （回调真时间优先、引擎链多字段聚类），揭示前暂停叠层 seek 到原生当前
// 进度，校验叠层实际时间与原生差 ≤0.8 秒才揭示，不对齐重 seek/换地址，
// 绝不揭示脱节画面；揭示后维护漂移 >1 秒立即纠偏。横屏比例差 >1.18 即
// 按原比例完整显示（图层框按比例内缩居中），不拉满裁切变形。
// 1.0.79 真变分辨率：adapt_lowest_4 等自适应档按 4K/2K 片源归位中文名，
// 换源就绪后校验实际出帧尺寸与目标档相符才算成功，不只看码率。
// 1.0.49 原画播放：currentAweme.video.videoBSModels 逐档比 bitrate 取最大档
// playAddr.urlList；分片 Range 竞速验证地址（借 sjj 后半截思路自研实现）；
// 找到裸 AVPlayer 时直接换源（1.0.68 按参考视频：不盖帧，切换时短暂卡顿一下），
// 校验失败自动回退原 item；
// 1.0.69 真正原画源：档位按分辨率→帧率→码率挑最高，地址优先 originURLList 原画源；
// TTPlayer 无裸 AVPlayer 时不再只写档位字段——把原画源地址直接换源播放
// （深挖 AVPlayerLayer 换源，挖不到则在 TTPlayerView 上叠 AVPlayerLayer 播原画源，
// 原生播放器静音防双声，划走/关开关自动撤下恢复）。
// 1.0.53 成功/失败弹液态玻璃 Toast（跟随胶囊风格/字体颜色），同视频同结果不重复弹。
// 1.0.55 提示必弹：走独立 originalPlayback 通道，不受「作品解析」/Toast 开关拦截；
// 真正显示后才记去重（10 秒内同结果防连弹，首弹不挡），没显示成挂起每秒重试；
// 已成功视频划走再划回会再提示一次。
// 1.0.56 提示加切前→切后码率对比：切前读 current/play BSModel（实际播放档优先，
// manual/preloaded 兜底），已是最高档明说无更高档且不做无谓换源；切前读不到标未知不编数。
// 1.0.58 分享栏「原画播放」点按弹底部画质选档面板：当前播放、各档名称/码率、
// 当前档标记、最高档标原画，点选手动切换并提示成功/失败；手动选档不被自动原画弹回，
// 面板内保留自动原画开关。
// 1.0.59 选档面板改约束布局防行重叠，面板高度按行数自适应，4_1_1 档名显示 4K。
// 1.0.71 修黑屏：新源就绪并确认出帧前不盖画面、不静音原生、不写原生档位，
// 失败必撤下恢复原画面；选档合并全部档位表（含 origin/manual/bsModelArray 等），
// 无地址档也列出走原生切档，1440 显示 2K、2160 显示 4K。
// 1.0.72 修切换超时：诊断细化卡在哪步（竞速/预加载第几个地址/状态/缓冲/已等秒数），
// 竞速扩到 8 地址并行、竞速不过也直连预加载；预加载多地址逐个重试（竞速胜者优先），
// 就绪判定放宽（就绪+缓冲覆盖/等满 3 秒必揭示），seek 容差放宽、不等最小卡顿缓冲。
// 1.0.73 修叠层预加载卡死：就绪状态不再重置停滞计数（只认缓冲/播放推进），
// 单地址无进展约 5 秒、绝对上限约 10 秒必换下一个，地址 1 不再耗满看门狗；
// 每秒维护不再误撤预加载中的叠层，叠层被撤/揭示卡住时轮询必重试或收尾，
// 轮询链强保活，不再静默断链等 50 秒看门狗。
// 1.0.74 修双声回音：静音对象扩到 TTPlayer 画面/子视图/引擎链，揭示后
// 原生必静音（静音+音量0双保险）且每秒维护重申（防原生自行恢复声音），
// 撤下先掐叠层声音再按原值恢复原生；原生实在静不掉时叠层保持静音，
// 只留一份声音，绝不双声。
// 1.0.75 修划走叠层赖着：旧版划走撤叠层只在自动开关开着的扫描里判，
// 手动选档（自动关）/忙碌中/宿主被下一条视频复用时旧画面旧声音一直盖着。
// 改为每 0.2 秒独立校验当前视频（不看自动开关、不分手动自动）：
// 当前 item 变了或宿主大多滑出屏幕，必撤叠层、掐叠层声音、恢复原生；
// 竞速/预加载中划走直接取消本次切换，不把旧视频盖到新视频上。
// 1.0.76 修横屏拉满变形 + 切回低档失败：叠层旧版一律 AspectFill 铺满宿主，
// 横屏视频在竖屏宿主里被裁切放大拉满全屏。改为按视频真实比例适配——
// 比例与宿主差得多（横屏/方屏）用 Aspect 完整显示（黑边透明透出原生同画面），
// 比例接近（竖屏全屏视频）才 AspectFill 铺满；尺寸取档位宽高、就绪后以
// 视频轨 naturalSize+preferredTransform 为准，维护节拍持续校正。
// 切回失败根因：深挖 AVPlayer 时把自家叠层播放器当成原生裸播放器，
// 撤叠层后其 item 被清空，换源直接判「无当前 item」失败。深挖/收集/手动
// 切换全程排除自家叠层播放器，切回低档走新叠层预加载揭示。
// 1.0.77 修叠层播放时进度条拉动/暂停无效：旧同步只扫控制器链（graph），
// 真正发声的 TTPlayer 引擎不在里面，原生进度/暂停读不到或读到静态值；
// 且每秒拿静态 rate=1 顶回叠层，用户暂停原生后叠层照播。改为同步对象
// 扩到宿主画面/子视图/引擎链，每 0.2 秒跟随：以原生时间真实推进判
// 播放/暂停（冻结判暂停、推进判播放），时间跳变判用户拖进度立即 seek
// 叠层，倍速由原生推进速度/引擎 playbackRate 推导；暂停证据优先于
// rate 字段，绝不拿静态倍速把已暂停的叠层顶回播放。
// 1.0.78 修拖进度/暂停仍无效：轮询读到的时间源不是原生真进度（暂停后
// 还在推进、拖动不跳变）。改挂原生回调直达叠层——进度回调
// videoPlayPeriodObserver/updatePlayProgress/player:updatePlayTime 喂真时间，
// setPlayerSeekTime 喂用户拖动目标立即 seek，setPauseBySingleClick/
// setIsPausedVideoByHand 喂暂停状态立即暂停/恢复；轮询只作兜底。
#import "DyyinCore.h"
#import "DyyinOriginalPlayback.h"
#import "DyyinLiveFloatingButton.h"
#import <AVFoundation/AVFoundation.h>

@interface DyyinOriginalWeakHolder : NSObject
@property (nonatomic, weak) id target;
@property (nonatomic) BOOL muted;
@property (nonatomic) double volume;
@property (nonatomic) BOOL hasVolume;
@property (nonatomic) BOOL appliedMuted;
@property (nonatomic) BOOL appliedVolume;
@end
@implementation DyyinOriginalWeakHolder
@end

static NSString *const DyyinOriginalKey = @"shareParser.originalPlayback";
static NSString *const DyyinOriginalDiagKey = @"shareParser.originalDiag";
static NSMutableDictionary<NSString *, NSString *> *DyyinOriginalDone;
static NSString *DyyinOriginalLastSeenItemKey;
static NSString *DyyinOriginalPendingToastText;
static BOOL DyyinOriginalPendingToastSuccess;
static BOOL DyyinOriginalToastFlushing;
static NSString *DyyinOriginalLastToastKey;
static NSDate *DyyinOriginalLastToastDate;
static NSMutableDictionary<NSString *, NSDate *> *DyyinOriginalRetryAfter;
static NSMutableDictionary<NSString *, NSNumber *> *DyyinOriginalManualGear;
static NSString *DyyinOriginalPendingManualItemID;
static double DyyinOriginalPendingManualBitrate;
static BOOL DyyinOriginalLastAutoEnabled;
static BOOL DyyinOriginalBusy;
static NSUInteger DyyinOriginalBusyGeneration;
static NSTimer *DyyinOriginalTimer;
static AVPlayer *DyyinOriginalOverlayPlayer;
static AVPlayerLayer *DyyinOriginalOverlayLayer;
static __weak UIView *DyyinOriginalOverlayHost;
static NSString *DyyinOriginalOverlayItemKey;
static NSString *DyyinOriginalOverlayItemID;
static __weak id DyyinOriginalOverlayModel;
static NSUInteger DyyinOriginalOverlayMismatchCount;
static NSDate *DyyinOriginalOverlayLastSyncDate;
static NSMutableArray<DyyinOriginalWeakHolder *> *DyyinOriginalSyncObjects;
static NSDate *DyyinOriginalSyncObjectsDate;
static __weak id DyyinOriginalSyncTimeObject;
static NSString *DyyinOriginalSyncTimeKey;
static NSMutableDictionary<NSString *, NSNumber *> *DyyinOriginalSyncPrevSamples;
static double DyyinOriginalSyncLastNativeTime;
static NSDate *DyyinOriginalSyncLastNativeDate;
static NSDate *DyyinOriginalSyncLastChangeDate;
static double DyyinOriginalSyncRate;
static BOOL DyyinOriginalSyncPausedOverlay;
static BOOL DyyinOriginalSyncSeekInFlight;
static NSDate *DyyinOriginalSyncLastSeekDate;
static NSDate *DyyinOriginalSyncLastDiagDate;
static double DyyinOriginalHookNativeTime;
static double DyyinOriginalHookNativeDuration;
static NSDate *DyyinOriginalHookNativeDate;
static BOOL DyyinOriginalHookPaused;
static NSDate *DyyinOriginalHookPausedDate;
static double DyyinOriginalHookSeekTarget;
static NSDate *DyyinOriginalHookSeekDate;
static NSMutableSet<NSString *> *DyyinOriginalSyncHooks;
static BOOL DyyinOriginalOverlayManual;
static BOOL DyyinOriginalOverlayRevealed;
static NSInteger DyyinOriginalOverlayAudioMode; // 0未定 1叠层出声 2原生出声
static CGSize DyyinOriginalOverlayVideoSize;
static void (^DyyinOriginalPendingApply)(void);
static id DyyinOriginalOverlayEndObserver;
static NSMutableArray<DyyinOriginalWeakHolder *> *DyyinOriginalMutedTargets;
static NSMutableArray<DyyinOriginalWeakHolder *> *DyyinOriginalOverlayGraph;
static NSString *DyyinOriginalStageText;
static NSDate *DyyinOriginalStageStartDate;
static void (^DyyinOriginalRetryBlock)(NSUInteger);
static void (^DyyinOriginalPollBlock)(void); // 轮询链强保活，收尾/换地址时更新
static double DyyinOriginalWrappedTimeDiff(double a, double b, double duration);

static void DyyinOriginalDiag(NSString *text) {
    if (!text.length) return;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = @"HH:mm:ss";
    DyyinSet(DyyinOriginalDiagKey,
             [NSString stringWithFormat:@"%@ %@", [formatter stringFromDate:[NSDate date]], text]);
}

// 阶段诊断：处理中每一步都写明卡在哪（竞速/预加载第几个地址/状态/缓冲），
// 超时回退时带上阶段与已等秒数，不再只有一句「切换超时」。
static void DyyinOriginalUpdateStage(NSString *stage) {
    if (!stage.length) return;
    DyyinOriginalStageText = stage;
    double elapsed = DyyinOriginalStageStartDate
        ? -DyyinOriginalStageStartDate.timeIntervalSinceNow : 0;
    DyyinOriginalDiag([NSString stringWithFormat:@"处理中[%@]（已等%.0fs）", stage, elapsed]);
}
static void DyyinOriginalSetStage(NSString *stage) {
    DyyinOriginalStageStartDate = [NSDate date];
    DyyinOriginalUpdateStage(stage);
}
static NSString *DyyinOriginalStageDetail(void) {
    double elapsed = DyyinOriginalStageStartDate
        ? -DyyinOriginalStageStartDate.timeIntervalSinceNow : 0;
    return [NSString stringWithFormat:@"卡在%@，已等%.0fs",
            DyyinOriginalStageText ?: @"未知阶段", elapsed];
}
static NSString *DyyinOriginalItemStatusText(AVPlayerItem *item) {
    if (!item) return @"无item";
    switch (item.status) {
        case AVPlayerItemStatusReadyToPlay: return @"就绪";
        case AVPlayerItemStatusFailed:
            return [NSString stringWithFormat:@"失败(%ld)", (long)item.error.code];
        default: return item.isPlaybackBufferEmpty ? @"缓冲中" : @"加载中";
    }
}
static double DyyinOriginalLoadedEndSeconds(AVPlayerItem *item) {
    double end = 0;
    for (NSValue *value in item.loadedTimeRanges ?: @[]) {
        CMTimeRange range = value.CMTimeRangeValue;
        double rangeEnd = CMTimeGetSeconds(CMTimeAdd(range.start, range.duration));
        if (rangeEnd > end && rangeEnd < 86400) end = rangeEnd;
    }
    return end;
}
// 视频真实尺寸：优先视频轨 naturalSize 叠加 preferredTransform（横屏常以
// 竖向存储+旋转变换呈现，不叠变换会把横屏误判竖屏），读不到返回零尺寸。
static CGSize DyyinOriginalItemVideoSize(AVPlayerItem *item) {
    @try {
        // presentationSize 是实际显示尺寸（已含旋转变换），最可信，优先用它判比例；
        // 只用轨 naturalSize+transform 时横屏存储方向误判会把横屏当竖屏拉满
        CGSize presentation = item.presentationSize;
        if (presentation.width > 0 && presentation.height > 0) return presentation;
        for (AVPlayerItemTrack *itemTrack in item.tracks ?: @[]) {
            AVAssetTrack *track = itemTrack.assetTrack;
            if (!track || ![track.mediaType isEqual:AVMediaTypeVideo]) continue;
            CGSize size = CGSizeApplyAffineTransform(track.naturalSize, track.preferredTransform);
            size = CGSizeMake(fabs(size.width), fabs(size.height));
            if (size.width > 0 && size.height > 0) return size;
        }
        AVAssetTrack *track = [item.asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        if (track) {
            CGSize size = CGSizeApplyAffineTransform(track.naturalSize, track.preferredTransform);
            size = CGSizeMake(fabs(size.width), fabs(size.height));
            if (size.width > 0 && size.height > 0) return size;
        }
    } @catch (__unused NSException *e) {}
    return CGSizeZero;
}
// 实际出帧尺寸文案（诊断用，读不到为空，不编数）
static NSString *DyyinOriginalActualSizeText(AVPlayerItem *item) {
    CGSize size = DyyinOriginalItemVideoSize(item);
    if (size.width <= 0 || size.height <= 0) return @"";
    return [NSString stringWithFormat:@"实际%.0f×%.0f", size.width, size.height];
}
// 真变分辨率校验：目标档长边与实际出帧长边比对（长边不受横竖屏/超宽裁切影响）。
// 目标未知或实际读不到时不拦截；实际明显低于目标（如选 4K 实际只出 1080P）
// 判该地址片源不符，换下一个地址，绝不拿码率变化冒充 4K/2K。
static BOOL DyyinOriginalResolutionMatches(CGSize expectedSize, AVPlayerItem *item) {
    double expectedLong = MAX(expectedSize.width, expectedSize.height);
    if (expectedLong < 720) return YES;
    CGSize actual = DyyinOriginalItemVideoSize(item);
    double actualLong = MAX(actual.width, actual.height);
    if (actualLong <= 0) return YES;
    return actualLong >= expectedLong * 0.82;
}
static CGSize DyyinOriginalEntryExpectedSize(NSDictionary *entry);
// 叠层填充方式按原视频比例适配，绝不拉伸：视频比例与宿主比例差得多
// （横屏 16:9 进竖屏宿主、方屏等）用 Aspect 完整显示，黑边区透明透出
// 原生同画面；比例接近（竖屏全屏视频）才 AspectFill 铺满，与原生一致。
// 尺寸未知时先 Fill（预加载期透明不可见，就绪后按轨尺寸校正再揭示；
// 先 Aspect 会在揭示瞬间内缩露边）。竖屏铺满、横屏完整显示（1.0.81）。
static AVLayerVideoGravity DyyinOriginalGravityForSize(CGSize videoSize, CGSize hostSize) {
    if (videoSize.width <= 0 || videoSize.height <= 0
        || hostSize.width <= 0 || hostSize.height <= 0)
        return AVLayerVideoGravityResizeAspectFill;
    // 竖屏/方屏视频一律铺满（1.0.81）：旧版 9:16 竖屏与全屏宿主比例差
    // 约 1.2 超过 1.18 阈值被内缩，顶部露边且与原生铺满画面错位被裁。
    // 原生竖屏就是铺满裁切，叠层跟随铺满才对齐；只有横屏才完整显示。
    if (videoSize.height >= videoSize.width)
        return AVLayerVideoGravityResizeAspectFill;
    double videoAspect = videoSize.width / videoSize.height;
    double hostAspect = hostSize.width / hostSize.height;
    double ratio = MAX(videoAspect, hostAspect) / MIN(videoAspect, hostAspect);
    return ratio > 1.18 ? AVLayerVideoGravityResizeAspect
                        : AVLayerVideoGravityResizeAspectFill;
}
// 叠层源音频轨判定：known=NO 表示轨信息还没读全（不拦截）；
// known=YES 且 hasAudio=NO 表示纯视频源，揭示时必须保留原生声音。
static BOOL DyyinOriginalItemHasAudio(AVPlayerItem *item, BOOL *known) {
    if (known) *known = NO;
    if (!item) return NO;
    @try {
        BOOL sawTrack = NO;
        for (AVPlayerItemTrack *itemTrack in item.tracks ?: @[]) {
            AVAssetTrack *track = itemTrack.assetTrack;
            if (!track) continue;
            sawTrack = YES;
            if ([track.mediaType isEqual:AVMediaTypeAudio]) {
                itemTrack.enabled = YES;
                if (known) *known = YES;
                return YES;
            }
        }
        if ([item.asset tracksWithMediaType:AVMediaTypeAudio].count) {
            if (known) *known = YES;
            return YES;
        }
        if (sawTrack || [item.asset tracksWithMediaType:AVMediaTypeVideo].count) {
            if (known) *known = YES;
            return NO;
        }
    } @catch (__unused NSException *e) {}
    return NO;
}
static void DyyinOriginalLayoutOverlayLayer(UIView *host) {
    if (!DyyinOriginalOverlayLayer || !host) return;
    CGSize size = DyyinOriginalItemVideoSize(DyyinOriginalOverlayPlayer.currentItem);
    if (size.width > 0 && size.height > 0) DyyinOriginalOverlayVideoSize = size;
    CGSize videoSize = DyyinOriginalOverlayVideoSize;
    CGRect bounds = host.bounds;
    DyyinOriginalOverlayLayer.masksToBounds = YES;
    if (videoSize.width > 0 && videoSize.height > 0
        && bounds.size.width > 0 && bounds.size.height > 0
        && DyyinOriginalGravityForSize(videoSize, bounds.size)
               == AVLayerVideoGravityResizeAspect) {
        // 比例差得多（横屏进竖屏宿主等）：图层框本身按视频比例内缩居中，
        // 完整显示不拉满不裁切，黑边区透明透出原生同画面；框内 Fill 不变形
        double scale = MIN(bounds.size.width / videoSize.width,
                           bounds.size.height / videoSize.height);
        CGSize fitted = CGSizeMake(videoSize.width * scale, videoSize.height * scale);
        DyyinOriginalOverlayLayer.frame = CGRectMake(
            bounds.origin.x + (bounds.size.width - fitted.width) / 2,
            bounds.origin.y + (bounds.size.height - fitted.height) / 2,
            fitted.width, fitted.height);
        DyyinOriginalOverlayLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    } else {
        DyyinOriginalOverlayLayer.frame = bounds;
        DyyinOriginalOverlayLayer.videoGravity =
            DyyinOriginalGravityForSize(videoSize, bounds.size);
    }
    DyyinOriginalOverlayLayer.backgroundColor = UIColor.clearColor.CGColor;
}
// 就绪揭示判定放宽：出帧推进 / 大概率可播 / 缓冲满 / 已缓冲覆盖当前位置，
// 任一成立即揭示；就绪等满约 3 秒也必揭示，不再因推进检测不灵卡到超时。
static BOOL DyyinOriginalReadyToReveal(AVPlayerItem *item, AVPlayer *player,
                                       CMTime readyAt, NSUInteger readyWaits) {
    if (!item || item.status != AVPlayerItemStatusReadyToPlay) return NO;
    double current = CMTimeGetSeconds(player.currentTime);
    BOOL advancing = CMTIME_IS_VALID(readyAt) && CMTimeGetSeconds(readyAt) > 0
        && current > CMTimeGetSeconds(readyAt) + 0.2;
    return advancing || item.isPlaybackLikelyToKeepUp || item.isPlaybackBufferFull
        || DyyinOriginalLoadedEndSeconds(item) > current + 0.25
        || readyWaits >= 15;
}
// 竞速胜者排最前，其余地址按原序作预加载重试兜底（最多试 4 个）
static NSArray<NSString *> *DyyinOriginalOrderedURLs(NSArray<NSString *> *urls, NSString *winner) {
    NSMutableArray<NSString *> *ordered = [NSMutableArray array];
    if (winner.length) [ordered addObject:winner];
    for (NSString *url in urls ?: @[])
        if (![ordered containsObject:url]) [ordered addObject:url];
    return ordered.count > 4 ? [ordered subarrayWithRange:NSMakeRange(0, 4)] : ordered;
}

static double DyyinOriginalNumber(id value) {
    if ([value isKindOfClass:NSNumber.class]) return [value doubleValue];
    if ([value isKindOfClass:NSString.class]) return [value doubleValue];
    return 0;
}

static NSArray<NSString *> *DyyinOriginalURLs(id playAddr) {
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    if (!playAddr) return urls;
    // 原画源优先：originURLList 排最前，竞速先验原画地址；其余地址作镜像兜底
    for (NSString *key in @[@"originURLList", @"origin_url_list", @"urlList", @"url_list", @"URLList"]) {
        id list = DyyinRead(playAddr, key);
        if ([list isKindOfClass:NSArray.class]) {
            for (id item in (NSArray *)list) {
                NSString *url = [item isKindOfClass:NSString.class] ? item : DyyinIdentifier(DyyinRead(item, @"url"));
                if ([url hasPrefix:@"http"] && ![urls containsObject:url]) [urls addObject:url];
            }
        } else if ([list isKindOfClass:NSString.class] && [list hasPrefix:@"http"] && ![urls containsObject:list]) {
            [urls addObject:list];
        }
    }
    return urls;
}

static double DyyinOriginalGearBitrate(id gear) {
    for (NSString *key in @[@"bitrate", @"bitRate", @"bit_rate", @"avgBitrate", @"averageBitrate",
                            @"definition_bitrate", @"definitionBitrate", @"vBitrate", @"videoBitrate"]) {
        double bitrate = DyyinOriginalNumber(DyyinRead(gear, key));
        if (bitrate > 0) return bitrate;
    }
    return 0;
}

static NSString *DyyinOriginalGearName(id gear) {
    return DyyinIdentifier(DyyinRead(gear, @"gearName"))
        ?: DyyinIdentifier(DyyinRead(gear, @"gear_name"))
        ?: DyyinIdentifier(DyyinRead(gear, @"videoDefinitionName"))
        ?: DyyinIdentifier(DyyinRead(gear, @"definitionName"))
        ?: DyyinIdentifier(DyyinRead(gear, @"definitionString"))
        ?: DyyinIdentifier(DyyinRead(gear, @"definition")) ?: @"";
}

static double DyyinOriginalGearNumber(id gear, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        double value = DyyinOriginalNumber(DyyinRead(gear, key));
        if (value > 0) return value;
    }
    return 0;
}

// 码率统一成 kbps 显示（原始值可能是 bps，也可能已是 kbps）
static double DyyinOriginalKbps(double bitrate) {
    return bitrate > 10000 ? bitrate / 1000 : bitrate;
}

// 切前档：优先实际播放档 current/play，其次 manual/selected/preloaded 兜底。
// 返回 @{bitrate, gear, actual}；读不到返回 nil（提示标未知，不编数）。
static NSDictionary *DyyinOriginalCurrentGear(NSArray *owners, NSArray<NSDictionary *> *gears) {
    NSArray<NSString *> *actualKeys = @[@"currentBSModel", @"playBSModel", @"playingBSModel",
                                        @"currentBitrateModel", @"currentGearModel"];
    NSArray<NSString *> *fallbackKeys = @[@"manualBSModel", @"selectedBSModel", @"preloadedBSModel"];
    NSArray *ownerList = owners ?: @[];
    for (NSUInteger pass = 0; pass < 2; pass++) {
        for (id owner in ownerList) {
            if (!owner) continue;
            for (NSString *key in pass == 0 ? actualKeys : fallbackKeys) {
                id current = DyyinRead(owner, key);
                if (!current) continue;
                // 与档位表对号：同一对象 / 地址重合 / 码率+档名一致
                NSArray<NSString *> *currentURLs = DyyinOriginalURLs(
                    DyyinRead(current, @"playAddr") ?: DyyinRead(current, @"play_addr"));
                double currentBitrate = DyyinOriginalGearBitrate(current);
                NSString *currentName = DyyinOriginalGearName(current);
                for (NSDictionary *gear in gears) {
                    BOOL sameObject = gear[@"model"] == current;
                    BOOL sameURL = NO;
                    for (NSString *url in currentURLs) {
                        if ([(NSArray *)gear[@"urls"] containsObject:url]) { sameURL = YES; break; }
                    }
                    BOOL sameGear = currentBitrate > 0
                        && fabs(DyyinOriginalKbps(currentBitrate)
                                - DyyinOriginalKbps([gear[@"bitrate"] doubleValue])) < 1
                        && (!currentName.length || [currentName isEqual:gear[@"gear"]]);
                    if (sameObject || sameURL || sameGear) {
                        return @{@"bitrate": gear[@"bitrate"], @"gear": gear[@"gear"] ?: @"",
                                 @"actual": @(pass == 0), @"entry": gear};
                    }
                }
                if (currentBitrate > 0) {
                    return @{@"bitrate": @(currentBitrate), @"gear": currentName,
                             @"actual": @(pass == 0)};
                }
                NSString *nameOnly = DyyinIdentifier(current);
                if (nameOnly.length) {
                    for (NSDictionary *gear in gears) {
                        if ([nameOnly isEqual:gear[@"gear"]]) {
                            return @{@"bitrate": gear[@"bitrate"], @"gear": gear[@"gear"] ?: @"",
                                     @"actual": @(pass == 0), @"entry": gear};
                        }
                    }
                }
            }
        }
    }
    // 档位对象读不到时，退而读 owner 上的当前码率数值字段
    for (id owner in ownerList) {
        if (!owner) continue;
        for (NSString *key in @[@"currentBitrate", @"playingBitrate", @"playBitrate"]) {
            double bitrate = DyyinOriginalNumber(DyyinRead(owner, key));
            if (bitrate > 0) return @{@"bitrate": @(bitrate), @"gear": @"", @"actual": @YES};
        }
    }
    return nil;
}

static NSString *DyyinOriginalGearDisplayName(NSDictionary *entry);
// 切前→切后对比文案；before 为 nil 时标未知
static NSString *DyyinOriginalCompareText(NSDictionary *before, NSDictionary *best) {
    double afterKbps = DyyinOriginalKbps([best[@"bitrate"] doubleValue]);
    NSString *afterName = [best[@"gear"] length] ? DyyinOriginalGearDisplayName(best) : @"最高档";
    NSUInteger count = [best[@"count"] unsignedIntegerValue];
    if (!before) {
        return [NSString stringWithFormat:@"切前未知→%@ %.0fkbps（共%lu档）",
                afterName, afterKbps, (unsigned long)count];
    }
    double beforeKbps = DyyinOriginalKbps([before[@"bitrate"] doubleValue]);
    NSString *beforeName = [before[@"gear"] length] ? DyyinOriginalGearDisplayName(before) : @"切前";
    if (fabs(beforeKbps - afterKbps) < 1) {
        return [NSString stringWithFormat:@"已是最高档 %@ %.0fkbps（共%lu档，无更高档）",
                afterName, afterKbps, (unsigned long)count];
    }
    if (beforeKbps > afterKbps) {
        return [NSString stringWithFormat:@"已是更高档 %@ %.0fkbps（最高档表 %.0fkbps）",
                beforeName, beforeKbps, afterKbps];
    }
    return [NSString stringWithFormat:@"%@ %.0f→%@ %.0fkbps（共%lu档）",
            beforeName, beforeKbps, afterName, afterKbps, (unsigned long)count];
}

// 从档位名推断短边（2160/1440/1080/720…），仅用于排序与显示，不编造码率
static double DyyinOriginalInferredShortSide(NSString *name) {
    NSString *lower = name.lowercaseString ?: @"";
    if ([lower containsString:@"4k"] || [lower hasPrefix:@"4_"]) return 2160;
    if ([lower containsString:@"2k"]) return 1440;
    // 自适应档 adapt_lowest_4_1 / adapt_1440 等：尾数就是片源档位，
    // 4=4K（与 adapt_lowest_1440/1080/720/540 同列），旧版认不出被排到最后。
    if ([lower containsString:@"adapt"]) {
        for (NSString *part in [lower componentsSeparatedByString:@"_"]) {
            if ([part isEqual:@"4"]) return 2160;
            double value = part.doubleValue;
            if (value >= 240 && value <= 4320) return value;
        }
    }
    if ([lower containsString:@"_4_"] || [lower hasSuffix:@"_4"]) return 2160;
    NSCharacterSet *digits = NSCharacterSet.decimalDigitCharacterSet;
    double best = 0;
    for (NSString *part in [name componentsSeparatedByCharactersInSet:digits.invertedSet]) {
        double value = part.doubleValue;
        if (value >= 240 && value <= 4320) best = MAX(best, value);
    }
    return best;
}

// 宽高多路读取：档位本体 / playAddr / size|resolution 子对象 / "3840x2160" 字符串
static void DyyinOriginalGearSize(id gear, double *outWidth, double *outHeight) {
    double width = 0, height = 0;
    NSMutableArray *sources = [NSMutableArray array];
    if (gear) [sources addObject:gear];
    for (NSString *key in @[@"playAddr", @"play_addr", @"size", @"videoSize", @"resolutionInfo", @"dimension"]) {
        id sub = DyyinRead(gear, key);
        if (sub && sub != gear) [sources addObject:sub];
    }
    for (id source in sources) {
        if (width <= 0) width = DyyinOriginalGearNumber(source,
            @[@"width", @"videoWidth", @"video_width", @"pixelWidth", @"w"]);
        if (height <= 0) height = DyyinOriginalGearNumber(source,
            @[@"height", @"videoHeight", @"video_height", @"pixelHeight", @"h"]);
    }
    if (width <= 0 || height <= 0) {
        for (id source in sources) {
            NSString *text = DyyinIdentifier(DyyinRead(source, @"resolution"))
                ?: DyyinIdentifier(DyyinRead(source, @"sizeString"));
            if (!text.length) continue;
            NSMutableArray<NSNumber *> *nums = [NSMutableArray array];
            for (NSString *part in [text componentsSeparatedByCharactersInSet:
                     NSCharacterSet.decimalDigitCharacterSet.invertedSet])
                if (part.length) [nums addObject:@(part.doubleValue)];
            if (nums.count >= 2 && nums[0].doubleValue >= 240 && nums[1].doubleValue >= 240) {
                width = nums[0].doubleValue; height = nums[1].doubleValue; break;
            }
        }
    }
    *outWidth = width; *outHeight = height;
}

// 合并全部档位表逐档收集，返回 @{model, urls, bitrate, gear, count, gears, before?}
// 1.0.71：旧版只读第一组非空表就 break，4K/2K 档常在 manual/origin/bsModelArray
// 等其它表里被漏掉；无地址档也保留（选档时走原生档位切换），不再直接丢弃。
static NSDictionary *DyyinOriginalBestGear(id video, NSArray *owners) {
    if (!video) return nil;
    NSMutableArray *gearObjects = [NSMutableArray array];
    NSArray *lists = @[@"videoBSModels", @"manualBitrateModels", @"bitrateModels",
                       @"bitrateModels_origin", @"bsModelArray", @"bitrateList", @"bitRateArray",
                       @"gear_info_list", @"definitionOptions", @"gearSet"];
    for (NSString *listKey in lists) {
        id list = DyyinRead(video, listKey);
        if ([list isKindOfClass:NSArray.class]) [gearObjects addObjectsFromArray:(NSArray *)list];
        else if ([list isKindOfClass:NSDictionary.class])
            [gearObjects addObjectsFromArray:[(NSDictionary *)list allValues]];
    }
    // originBitrateModels 是 NSMapTable/字典，取全部值
    id origin = DyyinRead(video, @"originBitrateModels");
    if ([origin isKindOfClass:NSMapTable.class])
        [gearObjects addObjectsFromArray:[[(NSMapTable *)origin objectEnumerator] allObjects]];
    else if ([origin isKindOfClass:NSDictionary.class])
        [gearObjects addObjectsFromArray:[(NSDictionary *)origin allValues]];
    else if ([origin isKindOfClass:NSArray.class])
        [gearObjects addObjectsFromArray:(NSArray *)origin];
    // definitionGroup 子表
    id group = DyyinRead(video, @"definitionGroup");
    for (NSString *key in @[@"models", @"bsModels", @"options", @"items", @"list", @"gears"]) {
        id list = DyyinRead(group, key);
        if ([list isKindOfClass:NSArray.class]) [gearObjects addObjectsFromArray:(NSArray *)list];
    }
    // 单档字段（手动/播放/预加载/mp4 手动档）也并入，避免最高档只挂在这里时漏列
    for (NSString *key in @[@"mp4BsModelForManual", @"manualBSModel", @"playBSModel",
                            @"currentBSModel", @"preloadedBSModel"]) {
        id single = DyyinRead(video, key);
        if (single) [gearObjects addObject:single];
    }
    NSMutableArray<NSDictionary *> *gears = [NSMutableArray array];
    NSMutableSet *seenModels = [NSMutableSet set];
    for (id gear in gearObjects) {
        if (!gear || gear == NSNull.null) continue;
        NSValue *identity = [NSValue valueWithNonretainedObject:gear];
        if ([seenModels containsObject:identity]) continue;
        [seenModels addObject:identity];
        double bitrate = DyyinOriginalGearBitrate(gear);
        NSString *gearName = DyyinOriginalGearName(gear);
        double width = 0, height = 0;
        DyyinOriginalGearSize(gear, &width, &height);
        id playAddr = DyyinRead(gear, @"playAddr") ?: DyyinRead(gear, @"play_addr");
        NSMutableArray<NSString *> *urls = [NSMutableArray array];
        // 本档各编码地址都收，原画源（origin）始终排最前
        for (NSString *addrKey in @[@"playAddr", @"play_addr", @"playAddr265Model",
                                    @"playAddrBytevc1Model", @"playAddrH264Model",
                                    @"playAddrLowbrModel"]) {
            for (NSString *url in DyyinOriginalURLs(DyyinRead(gear, addrKey)))
                if (![urls containsObject:url]) [urls addObject:url];
        }
        for (NSString *url in DyyinOriginalURLs(gear))
            if (![urls containsObject:url]) [urls addObject:url];
        // 没码率没档名没尺寸又没地址的不是画质档，跳过；其余保留（含无地址档）
        if (!urls.count && bitrate <= 0 && !gearName.length && width <= 0 && height <= 0) continue;
        double pixels = width > 0 && height > 0 ? width * height : 0;
        if (pixels <= 0) {
            double inferred = DyyinOriginalInferredShortSide(gearName);
            if (inferred > 0) pixels = inferred * inferred * 16.0 / 9.0;
        }
        NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:
            @{@"model": gear, @"urls": [urls copy], @"bitrate": @(bitrate),
              @"gear": gearName, @"width": @(width), @"height": @(height),
              @"pixels": @(pixels),
              @"fps": @(DyyinOriginalGearNumber(gear, @[@"fps", @"frameRate", @"frame_rate",
                                                         @"fpsValue", @"videoFps", @"fps_value"]))}];
        if (playAddr) entry[@"playAddr"] = playAddr;
        [gears addObject:entry];
    }
    if (!gears.count) return nil;
    // 真正原画档：先比分辨率（像素数差 >10%），再比帧率，最后比码率；
    // 只比码率会把低分辨率高码率档误当原画。面板同序从高到低。
    [gears sortUsingComparator:^NSComparisonResult(id a, id b) {
        double ap = [a[@"pixels"] doubleValue], bp = [b[@"pixels"] doubleValue];
        if (ap > 0 && bp > 0 && fabs(ap - bp) > MAX(ap, bp) * 0.1)
            return ap < bp ? NSOrderedDescending : NSOrderedAscending;
        if ((ap > 0) != (bp > 0)) return ap > 0 ? NSOrderedAscending : NSOrderedDescending;
        double af = [a[@"fps"] doubleValue], bf = [b[@"fps"] doubleValue];
        if (af > 0 && bf > 0 && fabs(af - bf) > 1)
            return af < bf ? NSOrderedDescending : NSOrderedAscending;
        double av = [a[@"bitrate"] doubleValue], bv = [b[@"bitrate"] doubleValue];
        return av < bv ? NSOrderedDescending : av > bv ? NSOrderedAscending : NSOrderedSame;
    }];
    // 去重只合并真重复（同分辨率+同帧率+同码率+同档名），地址合并保留；
    // 旧版只比码率+档名会把不同分辨率档误合并，4K/2K 就此消失。
    NSMutableArray<NSMutableDictionary *> *unique = [NSMutableArray array];
    for (NSDictionary *entry in gears) {
        NSMutableDictionary *duplicate = nil;
        for (NSMutableDictionary *kept in unique) {
            BOOL samePixels = fabs([kept[@"pixels"] doubleValue] - [entry[@"pixels"] doubleValue])
                <= MAX([kept[@"pixels"] doubleValue], [entry[@"pixels"] doubleValue]) * 0.05;
            if (kept[@"model"] == entry[@"model"]
                || (samePixels
                    && fabs([kept[@"fps"] doubleValue] - [entry[@"fps"] doubleValue]) < 1
                    && fabs(DyyinOriginalKbps([kept[@"bitrate"] doubleValue])
                            - DyyinOriginalKbps([entry[@"bitrate"] doubleValue])) < 1
                    && [kept[@"gear"] isEqual:entry[@"gear"]])) { duplicate = kept; break; }
        }
        if (!duplicate) {
            [unique addObject:[entry mutableCopy]];
        } else {
            NSMutableArray<NSString *> *merged = [NSMutableArray arrayWithArray:duplicate[@"urls"]];
            for (NSString *url in entry[@"urls"])
                if (![merged containsObject:url]) [merged addObject:url];
            duplicate[@"urls"] = [merged copy];
            if (!duplicate[@"playAddr"] && entry[@"playAddr"]) duplicate[@"playAddr"] = entry[@"playAddr"];
            if ([duplicate[@"width"] doubleValue] <= 0 && [entry[@"width"] doubleValue] > 0) {
                duplicate[@"width"] = entry[@"width"]; duplicate[@"height"] = entry[@"height"];
            }
        }
    }
    NSMutableDictionary *result = [unique.firstObject mutableCopy];
    result[@"count"] = @(unique.count);
    result[@"gears"] = [unique copy];
    NSDictionary *before = DyyinOriginalCurrentGear(owners, unique);
    if (before) result[@"before"] = before;
    return result;
}

static NSString *DyyinOriginalBitrateText(double bitrate) {
    double kbps = DyyinOriginalKbps(bitrate);
    if (kbps >= 1000) return [NSString stringWithFormat:@"%.2f Mbps", kbps / 1000];
    return [NSString stringWithFormat:@"%.0f kbps", kbps];
}

static NSString *DyyinOriginalGearDisplayName(NSDictionary *entry) {
    double width = [entry[@"width"] doubleValue], height = [entry[@"height"] doubleValue];
    double shortSide = width > 0 && height > 0 ? MIN(width, height) : MAX(width, height);
    double longSide = MAX(width, height);
    BOOL adaptNamed = [[(NSString *)(entry[@"gear"] ?: @"") lowercaseString] containsString:@"adapt"];
    NSString *sized = nil;
    if (shortSide >= 2000 || longSide >= 3400) sized = @"4K";
    else if (shortSide >= 1300 || longSide >= 2300) sized = @"2K";
    else if (shortSide >= 240) sized = [NSString stringWithFormat:@"%.0fP", round(shortSide)];
    if (sized) return adaptNamed ? [@"自适应·" stringByAppendingString:sized] : sized;
    NSString *name = entry[@"gear"] ?: @"";
    double inferred = DyyinOriginalInferredShortSide(name);
    BOOL adapt = [name.lowercaseString containsString:@"adapt"];
    NSString *base = nil;
    if (inferred >= 2000) base = @"4K";
    else if (inferred >= 1300) base = @"2K";
    else if (inferred >= 240) base = [NSString stringWithFormat:@"%.0fP", inferred];
    if (base) return adapt ? [@"自适应·" stringByAppendingString:base] : base;
    return adapt ? @"自适应" : (name.length ? name : @"画质档");
}
// 目标档预期尺寸：真实宽高优先，缺失时按档名推断短边补 16:9 长边，
// 供换源后校验实际出帧分辨率（adapt 档常无宽高字段）。
static CGSize DyyinOriginalEntryExpectedSize(NSDictionary *entry) {
    double width = [entry[@"width"] doubleValue], height = [entry[@"height"] doubleValue];
    if (width > 0 && height > 0) return CGSizeMake(width, height);
    double inferred = DyyinOriginalInferredShortSide(entry[@"gear"] ?: @"");
    if (inferred > 0) return CGSizeMake(inferred * 16.0 / 9.0, inferred);
    return CGSizeZero;
}

static NSString *DyyinOriginalGearTitle(NSDictionary *entry) {
    NSString *title = DyyinOriginalGearDisplayName(entry);
    double fps = [entry[@"fps"] doubleValue];
    if (fps >= 20 && fps <= 240) {
        title = [title stringByAppendingFormat:@" · %.0ffps", round(fps)];
    }
    return title;
}

static id DyyinOriginalModelFrom(id owner) {
    if (!owner) return nil;
    for (NSString *key in @[@"currentAweme", @"currentModel", @"model", @"awemeModel", @"aweme", @"videoModel"]) {
        id model = DyyinRead(owner, key);
        if (model && DyyinRead(model, @"video")) return model;
    }
    return nil;
}

// ---- 1.0.75 划走校验：认当前正在看的视频，与叠层所属视频比对 ----
static NSString *DyyinOriginalModelItemID(id model) {
    if (!model) return nil;
    return DyyinIdentifier(DyyinRead(model, @"itemID"))
        ?: DyyinIdentifier(DyyinRead(model, @"awemeID"))
        ?: DyyinIdentifier(DyyinRead(model, @"awemeId"))
        ?: DyyinIdentifier(DyyinRead(model, @"itemId"))
        ?: DyyinIdentifier(DyyinRead(model, @"groupID"))
        ?: DyyinIdentifier(DyyinRead(model, @"id"));
}

// 只读会随划动更新的动态字段；model/awemeModel 等静态字段是旧页自己的，
// 拿它比对永远等于叠层所属视频，会把划走误判成没划走。
static id DyyinOriginalDynamicModelFrom(id owner) {
    if (!owner) return nil;
    for (NSString *key in @[@"currentAweme", @"currentModel", @"currentItem", @"currentVideoModel"]) {
        id model = DyyinRead(owner, key);
        if (model && (DyyinRead(model, @"video") || DyyinOriginalModelItemID(model))) return model;
    }
    return nil;
}

// 视图在窗口里的可见面积占比（划动中页面滑出、宿主被复用都靠它判）
static CGFloat DyyinOriginalVisibleRatio(UIView *view) {
    if (!view || !view.window) return 0;
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha < 0.05) return 0;
    }
    UIWindow *window = view.window;
    CGRect frame = [view convertRect:view.bounds toView:window];
    CGRect visible = CGRectIntersection(frame, window.bounds);
    CGFloat windowArea = CGRectGetWidth(window.bounds) * CGRectGetHeight(window.bounds);
    if (CGRectIsNull(visible) || windowArea <= 0) return 0;
    return (CGRectGetWidth(visible) * CGRectGetHeight(visible)) / windowArea;
}

// 当前页视频：遍历顶层及子控制器，按可见面积选最占屏的那个模型；
// 相邻预加载页只露一截/在屏外，不会抢走当前页。动态字段小幅加权。
static NSString *DyyinOriginalVisibleCurrentItemID(id *modelOut, CGFloat *ratioOut) {
    if (modelOut) *modelOut = nil;
    if (ratioOut) *ratioOut = 0;
    UIViewController *top = DyyinTopController();
    if (!top) return nil;
    NSMutableArray<UIViewController *> *queue = [NSMutableArray arrayWithObject:top];
    NSMutableSet *seen = [NSMutableSet set];
    NSString *bestID = nil;
    id bestModel = nil;
    CGFloat bestScore = 0, bestRatio = 0;
    for (NSUInteger i = 0; i < queue.count && i < 80; i++) {
        UIViewController *controller = queue[i];
        NSValue *identity = [NSValue valueWithNonretainedObject:controller];
        if ([seen containsObject:identity]) continue;
        [seen addObject:identity];
        [queue addObjectsFromArray:controller.childViewControllers ?: @[]];
        CGFloat ratio = DyyinOriginalVisibleRatio(controller.viewIfLoaded);
        if (ratio < 0.35) continue; // 只露一截/屏外的是相邻页，不是当前页
        id dynamicModel = DyyinOriginalDynamicModelFrom(controller);
        id model = dynamicModel ?: DyyinOriginalModelFrom(controller);
        if (!model) {
            id videoController = DyyinRead(controller, @"playVideoViewController");
            dynamicModel = DyyinOriginalDynamicModelFrom(videoController);
            model = dynamicModel ?: DyyinOriginalModelFrom(videoController);
        }
        NSString *itemID = DyyinOriginalModelItemID(model);
        if (!itemID.length) continue;
        CGFloat score = ratio + (dynamicModel ? 0.05 : 0);
        if (score > bestScore + 0.01) {
            bestScore = score; bestRatio = ratio; bestID = itemID; bestModel = model;
        }
    }
    if (modelOut) *modelOut = bestModel;
    if (ratioOut) *ratioOut = bestRatio;
    return bestID;
}

// 叠层图里动态当前视频（宿主被下一条复用时，控制器 currentAweme 会先变）
static NSString *DyyinOriginalGraphCurrentItemID(NSString *overlayItemID) {
    NSString *differentID = nil;
    for (DyyinOriginalWeakHolder *holder in DyyinOriginalOverlayGraph ?: @[]) {
        id target = holder.target;
        if (!target) continue;
        NSString *itemID = DyyinOriginalModelItemID(DyyinOriginalDynamicModelFrom(target));
        if (!itemID.length) continue;
        if (overlayItemID.length && [itemID isEqual:overlayItemID]) return itemID;
        if (!differentID) differentID = itemID;
    }
    return differentID;
}

// 目标视频是否还是当前页：YES=还是/判不出（不误杀），NO=已划走
static BOOL DyyinOriginalTargetStillCurrent(NSString *itemID, id controller) {
    if (!itemID.length || [itemID hasPrefix:@"url"] || [itemID isEqual:@"panel"]) return YES; // 无真 ID 时不靠猜
    NSString *dynamicID = DyyinOriginalModelItemID(DyyinOriginalDynamicModelFrom(controller));
    if (dynamicID.length && ![dynamicID isEqual:itemID]) return NO;
    CGFloat ratio = 0;
    NSString *visibleID = DyyinOriginalVisibleCurrentItemID(nil, &ratio);
    if (visibleID.length && ratio >= 0.5 && ![visibleID isEqual:itemID]) return NO;
    return YES;
}

// 在播放器图里找裸 AVPlayer（借 DyyinPlayback 的入口键）
static AVPlayer *DyyinOriginalFindAVPlayer(id root, NSMutableArray *graph) {
    if (!root) return nil;
    NSMutableArray *queue = [NSMutableArray arrayWithObject:root];
    NSMutableSet *seen = [NSMutableSet set];
    NSArray<NSString *> *keys = @[@"playVideoViewController", @"playerController", @"playerViewController",
                                  @"playerProvider", @"player", @"avPlayer", @"videoPlayer",
                                  @"currentPlayer", @"engine", @"ttPlayer", @"dPlayer"];
    for (NSUInteger i = 0; i < queue.count && i < 40; i++) {
        id object = queue[i];
        NSValue *identity = [NSValue valueWithNonretainedObject:object];
        if ([seen containsObject:identity]) continue;
        [seen addObject:identity];
        if (graph && ![graph containsObject:object]) [graph addObject:object];
        // 绝不把自家叠层播放器当原生裸播放器：切回低档时撤叠层会清空其
        // item，随后换源必判「无当前 item」失败（1.0.76 真机切回失败根因）
        if ([object isKindOfClass:AVPlayer.class] && object != DyyinOriginalOverlayPlayer)
            return object;
        for (NSString *key in keys) {
            id child = DyyinRead(object, key);
            if (child && child != object && queue.count < 40) [queue addObject:child];
        }
    }
    return nil;
}

// 分片竞速：最多 8 地址并行 Range 拉前 16KB，谁先成功用谁；
// 竞速全败不直接判死——调用方改直连预加载逐个地址试（Range 被挡时播放器可能仍通）。
static void DyyinOriginalRace(NSArray<NSString *> *urls, void (^done)(NSString *winner)) {
    NSArray<NSString *> *candidates = urls.count > 8 ? [urls subarrayWithRange:NSMakeRange(0, 8)] : urls;
    if (!candidates.count) { done(nil); return; }
    DyyinOriginalUpdateStage([NSString stringWithFormat:@"竞速验证%lu个地址",
                              (unsigned long)candidates.count]);
    __block BOOL finished = NO;
    __block NSUInteger failures = 0;
    NSMutableDictionary<NSString *, NSNumber *> *statusCounts = [NSMutableDictionary dictionary];
    NSMutableArray<NSURLSessionDataTask *> *tasks = [NSMutableArray array];
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = 6;
    config.timeoutIntervalForResource = 7;
    config.HTTPMaximumConnectionsPerHost = 8;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    void (^finish)(NSString *) = ^(NSString *winner) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (finished) return;
            finished = YES;
            for (NSURLSessionDataTask *task in tasks) [task cancel];
            [session invalidateAndCancel];
            if (winner) {
                DyyinOriginalUpdateStage(@"竞速通过，开始预加载");
            } else {
                NSMutableArray<NSString *> *parts = [NSMutableArray array];
                for (NSString *key in statusCounts)
                    [parts addObject:[NSString stringWithFormat:@"%@×%@", key, statusCounts[key]]];
                DyyinOriginalUpdateStage([NSString stringWithFormat:@"竞速未过(%@)，改直连预加载",
                    parts.count ? [parts componentsJoinedByString:@" "] : @"超时"]);
            }
            done(winner);
        });
    };
    for (NSString *string in candidates) {
        NSURL *url = [NSURL URLWithString:string];
        if (!url || !([url.scheme isEqual:@"http"] || [url.scheme isEqual:@"https"])) {
            statusCounts[@"坏地址"] = @(statusCounts[@"坏地址"].integerValue + 1);
            if (++failures >= candidates.count) finish(nil);
            continue;
        }
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        request.timeoutInterval = 6;
        [request setValue:@"bytes=0-16383" forHTTPHeaderField:@"Range"];
        [request setValue:@"*/*" forHTTPHeaderField:@"Accept"];
        NSURLSessionDataTask *task = [session dataTaskWithRequest:request
            completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                NSInteger status = [(NSHTTPURLResponse *)response statusCode];
                if (!error && data.length && (status == 200 || status == 206)) {
                    finish(string);
                } else {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        NSString *key = error ? [NSString stringWithFormat:@"错%ld", (long)error.code]
                                              : [NSString stringWithFormat:@"HTTP%ld", (long)status];
                        statusCounts[key] = @(statusCounts[key].integerValue + 1);
                        if (++failures >= candidates.count) finish(nil);
                    });
                }
            }];
        [tasks addObject:task];
        [task resume];
    }
    if (!tasks.count) finish(nil);
    // 硬截止 7 秒必结束竞速，进预加载重试，不卡处理中
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(7 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ finish(nil); });
}

// 成功/失败提示必弹：独立通道 originalPlayback（Toast 偏好层对该通道恒放行，
// 不依赖「作品解析」提示开关/Toast 总开关）；胶囊风格/字体颜色仍跟随。
// 去重只认真正显示过的：同视频同结果 10 秒内不连弹，首弹永不被挡；
// 当下没显示成（后台/无可见窗口）挂起，扫描节拍每秒重试直到显示。
static void DyyinOriginalFlushToast(void) {
    if (!DyyinOriginalPendingToastText.length || DyyinOriginalToastFlushing) return;
    // 手动选档在自动开关关闭时也要提示，故不以开关拦截待弹提示
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIWindow *window = DyyinActiveWindow();
    if (!window) return;
    NSString *text = DyyinOriginalPendingToastText;
    BOOL success = DyyinOriginalPendingToastSuccess;
    DyyinOriginalToastFlushing = YES;
    dispatch_block_t didShow = ^{
        if ([DyyinOriginalPendingToastText isEqual:text]) DyyinOriginalPendingToastText = nil;
        DyyinOriginalLastToastDate = [NSDate date];
        DyyinOriginalToastFlushing = NO;
    };
    if (success) {
        DyyinShowSuccessToastInWindow(@"originalPlayback", text, window, ^BOOL { return YES; }, didShow);
    } else {
        DyyinShowToastInWindow(@"originalPlayback", text, window, ^BOOL { return YES; }, didShow);
    }
    // 显示回调没来（窗口被判不可见等）则解锁，下一拍重试，不吞提示
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ DyyinOriginalToastFlushing = NO; });
}

static void DyyinOriginalToast(NSString *itemKey, BOOL success, NSString *text) {
    if (!text.length || !itemKey.length) return;
    NSString *toastKey = [NSString stringWithFormat:@"%@|%@|%lu", itemKey,
                          success ? @"ok" : @"fail", (unsigned long)text.hash];
    BOOL recentlyShown = [DyyinOriginalLastToastKey isEqual:toastKey]
        && DyyinOriginalLastToastDate
        && -DyyinOriginalLastToastDate.timeIntervalSinceNow < 10;
    if (recentlyShown && !DyyinOriginalPendingToastText.length) return;
    DyyinOriginalLastToastKey = toastKey;
    DyyinOriginalPendingToastText = text;
    DyyinOriginalPendingToastSuccess = success;
    dispatch_async(dispatch_get_main_queue(), ^{ DyyinOriginalFlushToast(); });
}

static void DyyinOriginalFinish(NSString *itemKey, BOOL success, NSString *diag, NSString *toastText) {
    // 原生档位/源字段只在新源确认成功后才写入；失败直接丢弃，原画面/原声音不动
    void (^pendingApply)(void) = DyyinOriginalPendingApply;
    DyyinOriginalPendingApply = nil;
    if (success && pendingApply) { @try { pendingApply(); } @catch (__unused NSException *e) {} }
    DyyinOriginalBusy = NO;
    DyyinOriginalBusyGeneration++; // 作废看门狗
    DyyinOriginalRetryBlock = nil;
    DyyinOriginalPollBlock = nil;
    DyyinOriginalStageText = nil;
    DyyinOriginalStageStartDate = nil;
    if (!diag.length) diag = success ? @"成功：画质已切换" : @"失败：画质切换失败，已保持原画质";
    if (!toastText.length) toastText = success ? @"画质切换成功" : @"画质切换失败 · 已保持原画质";
    if (DyyinOriginalPendingManualItemID.length) {
        if (success) {
            DyyinOriginalManualGear[DyyinOriginalPendingManualItemID] = @(DyyinOriginalPendingManualBitrate);
        } else if (fabs([DyyinOriginalManualGear[DyyinOriginalPendingManualItemID] doubleValue]
                        - DyyinOriginalPendingManualBitrate) < 1) {
            [DyyinOriginalManualGear removeObjectForKey:DyyinOriginalPendingManualItemID];
        }
        DyyinOriginalPendingManualItemID = nil;
        DyyinOriginalPendingManualBitrate = 0;
    }
    DyyinOriginalDiag(diag);
    if (success) {
        if (toastText.length) DyyinOriginalDone[itemKey] = toastText;
    } else {
        DyyinOriginalRetryAfter[itemKey] = [NSDate dateWithTimeIntervalSinceNow:30];
    }
    DyyinOriginalToast(itemKey, success, toastText);
}

// 看门狗：竞速/多地址预加载任一步卡住，50 秒必回退收尾（清 busy、更新诊断、
// 必弹失败提示），诊断带卡住的阶段与已等秒数。正常收尾递增代次使看门狗失效。
static void DyyinOriginalArmWatchdog(NSString *itemKey, NSString *failureText);
static void DyyinOriginalRemoveOverlay(void);
static void DyyinOriginalCancelForSwipe(void); // 划走取消：撤叠层恢复原生，不弹失败提示
static void DyyinOriginalArmWatchdog(NSString *itemKey, NSString *failureText) {
    NSUInteger generation = ++DyyinOriginalBusyGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(50 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!DyyinOriginalBusy || generation != DyyinOriginalBusyGeneration) return;
        NSString *detail = DyyinOriginalStageDetail();
        DyyinOriginalRemoveOverlay();
        DyyinOriginalFinish(itemKey, NO,
            [NSString stringWithFormat:@"失败：切换超时（%@），已自动回退并保持原画质", detail],
            failureText);
    });
}

// 换源防黑屏 + 多地址重试：新源先在隐藏播放器预加载，就绪后才 replaceCurrentItem；
// 一个地址预加载失败/无进展，自动换下一个地址再试（竞速胜者优先，最多 4 个），
// 全部失败原 item 完全不动。整体预加载预算约 40 秒，单地址无进展约 8 秒换下一个。
static void DyyinOriginalSwap(AVPlayer *player, __unused UIView *hostView,
                              NSArray<NSString *> *urls,
                              NSString *itemKey, NSString *itemID, NSString *gearText,
                              NSString *successText, NSString *failureText, CGSize expectedSize) {
    AVPlayerItem *previous = player.currentItem;
    if (player == DyyinOriginalOverlayPlayer) previous = nil; // 自家叠层不走裸换源
    if (!previous || !urls.count) {
        DyyinOriginalFinish(itemKey, NO, @"失败：播放器无当前 item/无地址，已保持原画质", failureText);
        return;
    }
    float rate = player.rate;
    BOOL wasPlaying = rate > 0;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:40];
    __block void (^attempt)(NSUInteger);
    __weak void (^weakAttempt)(NSUInteger);
    attempt = ^(NSUInteger index) {
        NSString *urlString = urls[index];
        NSDate *attemptStart = [NSDate date];
        DyyinOriginalUpdateStage([NSString stringWithFormat:@"预加载地址%lu/%lu",
                                  (unsigned long)index + 1, (unsigned long)urls.count]);
        AVPlayerItem *item = [AVPlayerItem playerItemWithURL:[NSURL URLWithString:urlString]];
        item.preferredForwardBufferDuration = 1;
        AVPlayer *preload = [AVPlayer playerWithPlayerItem:item];
        preload.muted = YES;
        preload.automaticallyWaitsToMinimizeStalling = NO;
        preload.actionAtItemEnd = AVPlayerActionAtItemEndNone;
        double startPosition = CMTimeGetSeconds(player.currentTime);
        CMTime tolerance = CMTimeMakeWithSeconds(0.25, 600);
        if (startPosition > 0 && startPosition < 86400) {
            [preload seekToTime:CMTimeMakeWithSeconds(startPosition, 600)
                toleranceBefore:tolerance toleranceAfter:tolerance
              completionHandler:^(__unused BOOL finished) { [preload play]; }];
        } else {
            [preload play];
        }
        __block BOOL replaced = NO;
        __block BOOL alignSeekInFlight = NO;
        __block NSUInteger alignAttempts = 0;
        __block double expectedPosition = NAN;
        __block NSDate *replaceDate = nil;
        __block NSString *failStatus = nil;
        __block NSUInteger waits = 0, stallWaits = 0, readyWaits = 0;
        __block double lastLoadedEnd = 0, lastCurrent = -1;
        __block CMTime readyAt = kCMTimeZero;
        __block void (^poll)(void);
        __weak void (^weakPoll)(void);
        poll = ^{
            BOOL failed = item.status == AVPlayerItemStatusFailed || item.error != nil;
            double loadedEnd = DyyinOriginalLoadedEndSeconds(item);
            double current = CMTimeGetSeconds(preload.currentTime);
            // 只认真实进展（缓冲增长/播放推进）；光就绪不重置停滞计数，
            // 否则就绪却不出帧的地址会把停滞判定永远清零、耗满看门狗
            if (loadedEnd > lastLoadedEnd + 0.1 || current > lastCurrent + 0.1) {
                lastLoadedEnd = loadedEnd; lastCurrent = current; stallWaits = 0;
            } else {
                stallWaits++;
            }
            if (!replaced && !failed && item.status == AVPlayerItemStatusReadyToPlay) {
                readyWaits++;
                if (!(CMTIME_IS_VALID(readyAt) && CMTimeGetSeconds(readyAt) > 0)) {
                    if (preload.rate == 0) [preload play];
                    readyAt = preload.currentTime;
                    if (CMTimeGetSeconds(readyAt) <= 0) readyAt = CMTimeMakeWithSeconds(0.001, 600);
                }
                if (DyyinOriginalReadyToReveal(item, preload, readyAt, readyWaits)) {
                    BOOL audioKnown = NO;
                    BOOL hasAudio = DyyinOriginalItemHasAudio(item, &audioKnown);
                    if (audioKnown && !hasAudio) {
                        // 裸换源换上纯视频源会直接无声（1.0.81）：换地址，
                        // 全部无音频则失败保持原 item 原声音
                        failStatus = @"无音频轨";
                        stallWaits = 100;
                    } else if (!DyyinOriginalResolutionMatches(expectedSize, item)) {
                        failStatus = [NSString stringWithFormat:@"分辨率不符(%@)",
                                      DyyinOriginalActualSizeText(item)];
                        stallWaits = 100; // 立即换下一个地址，不拿低分辨率片源冒充目标档
                    } else {
                    // 预加载期间划走了：播放器可能已在播下一条，绝不把旧源换上去
                    if (!DyyinOriginalTargetStillCurrent(itemID, nil)) {
                        [preload pause];
                        DyyinOriginalCancelForSwipe();
                        return;
                    }
                    replaced = YES;
                    [preload pause];
                    // 换源后声音自检（1.0.81）：未静音却音量0是残留静音，恢复音量1
                    if (!player.muted && player.volume < 0.01) player.volume = 1;
                    // 换源瞬间原生进度为锚点，换后校验实际时间对齐才算成功，
                    // 不对齐重 seek（旧版 seek 完直接开播，从头播也报成功）
                    expectedPosition = CMTimeGetSeconds(player.currentTime);
                    replaceDate = [NSDate date];
                    [player replaceCurrentItemWithPlayerItem:item];
                    alignAttempts = 1;
                    alignSeekInFlight = YES;
                    [player seekToTime:CMTimeMakeWithSeconds(expectedPosition, 600)
                        toleranceBefore:tolerance toleranceAfter:tolerance
                     completionHandler:^(__unused BOOL finished) {
                        alignSeekInFlight = NO;
                        if (wasPlaying) [player play];
                        if (rate > 0) player.rate = rate;
                    }];
                    readyAt = kCMTimeZero;
                    readyWaits = 0;
                    waits = 0; stallWaits = 0; lastCurrent = -1;
                    DyyinOriginalUpdateStage([NSString stringWithFormat:@"已换源地址%lu，校验播放",
                                              (unsigned long)index + 1]);
                    }
                }
            } else if (replaced && !failed && player.currentItem == item
                       && item.status == AVPlayerItemStatusReadyToPlay) {
                readyWaits++;
                if (!(CMTIME_IS_VALID(readyAt) && CMTimeGetSeconds(readyAt) > 0)) {
                    if (wasPlaying && player.rate == 0) {
                        [player play];
                        if (rate > 0) player.rate = rate;
                    }
                    readyAt = player.currentTime;
                    if (CMTimeGetSeconds(readyAt) <= 0) readyAt = CMTimeMakeWithSeconds(0.001, 600);
                }
                BOOL advancing = !wasPlaying
                    || DyyinOriginalReadyToReveal(item, player, readyAt, readyWaits)
                    || player.rate > 0;
                double duration = CMTimeGetSeconds(item.duration);
                double expected = expectedPosition
                    + (wasPlaying && replaceDate
                           ? -replaceDate.timeIntervalSinceNow * rate : 0);
                if (duration > 0 && expected > duration)
                    expected = fmod(expected, duration);
                double diff = DyyinOriginalWrappedTimeDiff(
                    CMTimeGetSeconds(player.currentTime), expected, duration);
                if (fabs(diff) > 1.0 && !alignSeekInFlight && alignAttempts < 5) {
                    alignAttempts++;
                    alignSeekInFlight = YES;
                    stallWaits = 0;
                    NSUInteger token = alignAttempts;
                    [player seekToTime:CMTimeMakeWithSeconds(expected, 600)
                        toleranceBefore:tolerance toleranceAfter:tolerance
                     completionHandler:^(__unused BOOL finished) {
                        if (token == alignAttempts) alignSeekInFlight = NO;
                        if (wasPlaying) [player play];
                        if (rate > 0) player.rate = rate;
                    }];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                                 (int64_t)(1.5 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{
                        if (token == alignAttempts) alignSeekInFlight = NO;
                    });
                } else if (advancing && fabs(diff) <= 1.0) {
                    DyyinOriginalFinish(itemKey, YES,
                        [NSString stringWithFormat:@"成功：已切换 %@ %@ 进度已对齐%.1fs（地址%lu/%lu，预加载%.1fs）",
                         gearText, DyyinOriginalActualSizeText(item), expected,
                         (unsigned long)index + 1, (unsigned long)urls.count,
                         -attemptStart.timeIntervalSinceNow],
                        successText);
                    return;
                } else if (fabs(diff) > 1.0 && alignAttempts >= 5
                           && !alignSeekInFlight) {
                    failStatus = [NSString stringWithFormat:
                        @"进度对齐失败(应%.1fs实%.1fs)", expected,
                        CMTimeGetSeconds(player.currentTime)];
                    stallWaits = 100; // 回退原 item，不留脱节播放
                }
            }
            waits++;
            if (waits % 5 == 0 && !replaced) {
                DyyinOriginalUpdateStage([NSString stringWithFormat:
                    @"预加载地址%lu/%lu %@ 缓冲至%.0fs",
                    (unsigned long)index + 1, (unsigned long)urls.count,
                    DyyinOriginalItemStatusText(item), loadedEnd]);
            }
            // 单地址无进展约 5 秒、绝对上限约 10 秒必换下一个，不耗满看门狗
            BOOL attemptOver = failed || stallWaits > 25 || waits > 50
                || deadline.timeIntervalSinceNow < 0;
            if (attemptOver) {
                [preload pause];
                if (replaced && player.currentItem == item) {
                    double duration = CMTimeGetSeconds(previous.duration);
                    double expected = isnan(expectedPosition)
                        ? CMTimeGetSeconds(player.currentTime)
                        : expectedPosition + (wasPlaying && replaceDate
                            ? -replaceDate.timeIntervalSinceNow * rate : 0);
                    if (duration > 0 && expected > duration)
                        expected = fmod(expected, duration);
                    [player replaceCurrentItemWithPlayerItem:previous];
                    [player seekToTime:CMTimeMakeWithSeconds(expected, 600)
                        toleranceBefore:tolerance toleranceAfter:tolerance
                     completionHandler:^(__unused BOOL finished) {
                        if (wasPlaying) [player play];
                        if (rate > 0) player.rate = rate;
                    }];
                    DyyinOriginalFinish(itemKey, NO,
                        [NSString stringWithFormat:@"失败：新源校验不过（%@），已自动切回原画质",
                         DyyinOriginalItemStatusText(item)], failureText);
                    return;
                }
                void (^nextAttempt)(void) = nil;
                if (index + 1 < urls.count && deadline.timeIntervalSinceNow > 3
                    && weakAttempt) {
                    NSUInteger next = index + 1;
                    nextAttempt = ^{ weakAttempt(next); };
                }
                if (nextAttempt) {
                    DyyinOriginalUpdateStage([NSString stringWithFormat:
                        @"地址%lu%@，换下一个地址重试",
                        (unsigned long)index + 1, failStatus ?: DyyinOriginalItemStatusText(item)]);
                    nextAttempt();
                } else {
                    DyyinOriginalFinish(itemKey, NO,
                        [NSString stringWithFormat:@"失败：%lu个地址预加载均未就绪（末个%@），未切换，已保持原画质",
                         (unsigned long)urls.count, failStatus ?: DyyinOriginalItemStatusText(item)],
                        failureText);
                }
                return;
            }
            void (^next)(void) = DyyinOriginalPollBlock ?: weakPoll;
            if (next) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), next);
            } else {
                [preload pause];
                DyyinOriginalFinish(itemKey, NO, @"失败：新源校验中断，已保持原画质", failureText);
            }
        };
        weakPoll = poll;
        DyyinOriginalPollBlock = poll; // 强保活轮询链，防弱引用断链静默卡死
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), poll);
    };
    weakAttempt = attempt;
    DyyinOriginalRetryBlock = attempt; // 保活重试链，Finish 时清除
    attempt(0);
}

// TTPlayer 无裸 AVPlayer：把最高档写回原生档位字段
static BOOL DyyinOriginalApplyNativeGear(id video, id model, NSArray *graph, id gearModel) {
    BOOL applied = NO;
    NSMutableArray *targets = [NSMutableArray array];
    if (video) [targets addObject:video];
    if (model) [targets addObject:model];
    [targets addObjectsFromArray:graph ?: @[]];
    for (id target in targets) {
        for (NSString *key in @[@"manualBSModel", @"currentBSModel", @"playBSModel", @"preloadedBSModel"]) {
            if (DyyinRead(target, key) && DyyinWrite(target, key, gearModel)) applied = YES;
        }
    }
    return applied;
}


// ---- 1.0.69 真正原画源直接换源（TTPlayer 无裸 AVPlayer 时）----
static BOOL DyyinOriginalSignature(id object, SEL selector, char result, const char *arguments) {
    if (!object) return NO;
    Method method = class_getInstanceMethod([object class], selector);
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char type[64] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (result == 'B' ? (type[0] != 'B' && type[0] != 'c') : type[0] != result) return NO;
    for (unsigned i = 0; arguments[i]; i++) {
        method_getArgumentType(method, i + 2, type, sizeof(type));
        if (type[0] != arguments[i] && !(arguments[i] == 'B' && type[0] == 'c')) return NO;
    }
    return YES;
}

static double DyyinOriginalReadDouble(NSArray *objects, NSArray<NSString *> *keys) {
    for (id object in objects ?: @[]) {
        if (!object || object == NSNull.null) continue;
        for (NSString *key in keys) {
            SEL selector = NSSelectorFromString(key);
            if (DyyinOriginalSignature(object, selector, 'd', ""))
                return ((double (*)(id, SEL))objc_msgSend)(object, selector);
            if (DyyinOriginalSignature(object, selector, 'f', ""))
                return ((float (*)(id, SEL))objc_msgSend)(object, selector);
        }
    }
    return NAN;
}

static BOOL DyyinOriginalReadBool(NSArray *objects, NSArray<NSString *> *keys, BOOL *found) {
    for (id object in objects ?: @[]) {
        if (!object || object == NSNull.null) continue;
        for (NSString *key in keys) {
            SEL selector = NSSelectorFromString(key);
            if (DyyinOriginalSignature(object, selector, 'B', "")) {
                if (found) *found = YES;
                return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
            }
        }
    }
    if (found) *found = NO;
    return NO;
}

// 原生当前进度多源快照（1.0.80）：旧版只读 graph 第一个时间字段，常读到
// 0/静态值，叠层就从头播。改为：原生回调真时间新鲜时优先（按未暂停外推），
// 否则扫引擎链全部时间字段聚类——真进度通常多个对象报同一值，取成员
// 最多的簇，单个静态/假推进字段抢不走。读不到返回 NAN，调用方不得假定 0。
static NSArray *DyyinOriginalExpandedMuteTargets(NSArray *objects, UIView *host);
static double DyyinOriginalNativeTimeSnapshot(NSArray *objects, UIView *host,
                                              double durationHint) {
    double duration = durationHint > 0 && durationHint < 86400 ? durationHint : 0;
    if (DyyinOriginalHookNativeDate) {
        double age = -DyyinOriginalHookNativeDate.timeIntervalSinceNow;
        BOOL durationFits = duration <= 0 || DyyinOriginalHookNativeDuration <= 0
            || fabs(DyyinOriginalHookNativeDuration - duration)
                   <= MAX(5.0, duration * 0.2);
        if (age < 2.5 && durationFits
            && DyyinOriginalHookNativeTime >= 0
            && DyyinOriginalHookNativeTime < 86400) {
            double value = DyyinOriginalHookNativeTime;
            BOOL paused = DyyinOriginalHookPausedDate
                && -DyyinOriginalHookPausedDate.timeIntervalSinceNow < 30
                && DyyinOriginalHookPaused;
            if (!paused) value += age; // 回调后原生仍在播，按真实流逝外推
            if (duration > 0 && value > duration) value = fmod(value, duration);
            return value;
        }
    }
    NSArray *targets = DyyinOriginalExpandedMuteTargets(objects, host);
    NSMutableArray<NSNumber *> *values = [NSMutableArray array];
    for (id object in targets ?: @[]) {
        if (!object || object == NSNull.null
            || object == DyyinOriginalOverlayPlayer) continue;
        for (NSString *key in @[@"currentPlaybackTime", @"playbackTime",
                                @"currentPlayTime", @"playTime", @"currentPosition"]) {
            SEL selector = NSSelectorFromString(key);
            double value = NAN;
            if (DyyinOriginalSignature(object, selector, 'd', ""))
                value = ((double (*)(id, SEL))objc_msgSend)(object, selector);
            else if (DyyinOriginalSignature(object, selector, 'f', ""))
                value = ((float (*)(id, SEL))objc_msgSend)(object, selector);
            if (isnan(value) || value < 0 || value >= 86400) continue;
            if (duration > 0 && value > duration + 2) continue;
            if (duration <= 0 && value > 3600) continue; // 无时长参照时毫秒值不认
            [values addObject:@(value)];
        }
    }
    if (!values.count) return NAN;
    // 聚类：与某值差 ≤0.75 秒的成员最多者胜；同成员数取较大值簇
    // （0/静态字段常单独成簇，真进度多对象同报）
    double bestValue = NAN; NSUInteger bestMembers = 0;
    for (NSNumber *candidate in values) {
        NSUInteger members = 0; double sum = 0;
        for (NSNumber *other in values)
            if (fabs(other.doubleValue - candidate.doubleValue) <= 0.75) {
                members++; sum += other.doubleValue;
            }
        double mean = members ? sum / members : candidate.doubleValue;
        if (members > bestMembers
            || (members == bestMembers && mean > bestValue)) {
            bestMembers = members; bestValue = mean;
        }
    }
    return bestValue;
}
// 时间差按循环播放取最短距离（原生/叠层一前一后跨循环点时不误判脱节）
static double DyyinOriginalWrappedTimeDiff(double a, double b, double duration) {
    double diff = a - b;
    if (duration > 2) {
        while (diff > duration / 2) diff -= duration;
        while (diff < -duration / 2) diff += duration;
    }
    return diff;
}

// 在页面里找 TTPlayer 视频画面（叠原画源的宿主），取可见面积最大者
static UIView *DyyinOriginalFindHostView(UIViewController *controller) {
    UIView *root = controller.viewIfLoaded;
    if (!root) return nil;
    UIView *best = nil;
    CGFloat bestArea = 0;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && i < 700; i++) {
        UIView *view = queue[i];
        NSString *name = NSStringFromClass(view.class);
        if (([name containsString:@"TTPlayerView"] || [name containsString:@"TVLPlayerView"])
            && !view.hidden && view.alpha > 0.05 && view.window) {
            CGFloat area = CGRectGetWidth(view.bounds) * CGRectGetHeight(view.bounds);
            if (area > bestArea) { bestArea = area; best = view; }
        }
        [queue addObjectsFromArray:view.subviews ?: @[]];
    }
    return best;
}

// 深挖画面层里的 AVPlayerLayer（TTPlayer 底层若是 AVPlayer，直接换它的源）
static AVPlayer *DyyinOriginalFindPlayerInLayers(CALayer *layer, NSUInteger *budget) {
    if (!layer || !budget || *budget == 0) return nil;
    (*budget)--;
    if ([layer isKindOfClass:AVPlayerLayer.class] && layer != DyyinOriginalOverlayLayer) {
        AVPlayer *player = [(AVPlayerLayer *)layer player];
        if (player && player != DyyinOriginalOverlayPlayer && player.currentItem) return player;
    }
    for (CALayer *sub in layer.sublayers ?: @[]) {
        AVPlayer *player = DyyinOriginalFindPlayerInLayers(sub, budget);
        if (player) return player;
    }
    return nil;
}

static AVPlayer *DyyinOriginalFindPlayerInViewTree(UIView *root) {
    if (!root) return nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && i < 700; i++) {
        UIView *view = queue[i];
        NSUInteger budget = 120;
        AVPlayer *player = DyyinOriginalFindPlayerInLayers(view.layer, &budget);
        if (player) return player;
        [queue addObjectsFromArray:view.subviews ?: @[]];
    }
    return nil;
}

static void DyyinOriginalRestoreNativeMute(void) {
    // 撤下必恢复：静音与音量都按揭示前原值还原（只还原当时真正改过的）
    for (DyyinOriginalWeakHolder *holder in DyyinOriginalMutedTargets ?: @[]) {
        id target = holder.target;
        if (!target) continue;
        @try {
            if (holder.appliedMuted) {
                for (NSString *name in @[@"setMuted:", @"setMute:", @"setIsMuted:",
                                         @"setAudioMuted:", @"setMuteAudio:"]) {
                    SEL selector = NSSelectorFromString(name);
                    if (DyyinOriginalSignature(target, selector, 'v', "B")) {
                        ((void (*)(id, SEL, BOOL))objc_msgSend)(target, selector, holder.muted);
                        break;
                    }
                }
            }
            if (holder.appliedVolume) { // 原音量读不到也恢复 1，音量0绝不能粘住变无声
                for (NSString *name in @[@"setVolume:", @"setAudioVolume:", @"setPlayerVolume:"]) {
                    SEL selector = NSSelectorFromString(name);
                    if (DyyinOriginalSignature(target, selector, 'v', "f")) {
                        ((void (*)(id, SEL, float))objc_msgSend)(target, selector, (float)(holder.hasVolume ? holder.volume : 1));
                        break;
                    }
                    if (DyyinOriginalSignature(target, selector, 'v', "d")) {
                        ((void (*)(id, SEL, double))objc_msgSend)(target, selector, holder.hasVolume ? holder.volume : 1);
                        break;
                    }
                }
            }
        } @catch (__unused NSException *e) {}
    }
    [DyyinOriginalMutedTargets removeAllObjects];
}

static void DyyinOriginalRemoveOverlay(void) {
    if (DyyinOriginalOverlayEndObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:DyyinOriginalOverlayEndObserver];
        DyyinOriginalOverlayEndObserver = nil;
    }
    // 先掐叠层声音再撤画面、恢复原生，撤下瞬间也不双声、不留旧声音
    DyyinOriginalOverlayPlayer.muted = YES;
    DyyinOriginalOverlayPlayer.volume = 0;
    [DyyinOriginalOverlayPlayer pause];
    [DyyinOriginalOverlayPlayer replaceCurrentItemWithPlayerItem:nil];
    [DyyinOriginalOverlayLayer removeFromSuperlayer];
    DyyinOriginalOverlayPlayer = nil;
    DyyinOriginalOverlayLayer = nil;
    DyyinOriginalOverlayHost = nil;
    DyyinOriginalOverlayItemKey = nil;
    DyyinOriginalOverlayItemID = nil;
    DyyinOriginalOverlayModel = nil;
    DyyinOriginalOverlayMismatchCount = 0;
    DyyinOriginalOverlayManual = NO;
    DyyinOriginalOverlayRevealed = NO;
    DyyinOriginalOverlayAudioMode = 0;
    DyyinOriginalOverlayVideoSize = CGSizeZero;
    [DyyinOriginalOverlayGraph removeAllObjects];
    [DyyinOriginalSyncObjects removeAllObjects];
    DyyinOriginalSyncObjectsDate = nil;
    DyyinOriginalSyncTimeObject = nil;
    DyyinOriginalSyncTimeKey = nil;
    [DyyinOriginalSyncPrevSamples removeAllObjects];
    DyyinOriginalSyncLastNativeTime = NAN;
    DyyinOriginalSyncLastNativeDate = nil;
    DyyinOriginalSyncLastChangeDate = nil;
    DyyinOriginalSyncRate = 1;
    DyyinOriginalSyncPausedOverlay = NO;
    DyyinOriginalSyncSeekInFlight = NO;
    DyyinOriginalSyncLastSeekDate = nil;
    DyyinOriginalRestoreNativeMute();
}

// 划走收尾：撤叠层（掐旧声音+撤旧画面+恢复原生静音原值），
// 切换中途划走一并取消本次切换（清 busy/轮询/待写档位），不弹失败提示。
static void DyyinOriginalCancelForSwipe(void) {
    BOOL wasBusy = DyyinOriginalBusy;
    DyyinOriginalRemoveOverlay();
    if (wasBusy) {
        DyyinOriginalBusy = NO;
        DyyinOriginalBusyGeneration++; // 作废看门狗与旧轮询
        DyyinOriginalPendingApply = nil;
        DyyinOriginalRetryBlock = nil;
        DyyinOriginalPollBlock = nil;
        DyyinOriginalStageText = nil;
        DyyinOriginalStageStartDate = nil;
        DyyinOriginalPendingManualItemID = nil;
        DyyinOriginalPendingManualBitrate = 0;
    }
    DyyinOriginalDiag(@"已划走：撤下原画叠层，恢复原生画面声音");
}

// 扩静音对象：graph 之外把 TTPlayer 画面本身、其子视图、引擎链都算上。
// 旧版只静 graph（控制器链），真正的发声引擎不在里面时静了个寂寞→双声。
static NSArray *DyyinOriginalExpandedMuteTargets(NSArray *objects, UIView *host) {
    NSMutableArray *queue = [NSMutableArray array];
    NSMutableArray *result = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id object in objects ?: @[]) if (object && object != NSNull.null) [queue addObject:object];
    if (host) [queue addObject:host];
    NSArray<NSString *> *keys = @[@"player", @"avPlayer", @"videoPlayer", @"currentPlayer",
        @"engine", @"ttPlayer", @"dPlayer", @"mediaPlayer", @"audioPlayer",
        @"playerEngine", @"playbackEngine", @"corePlayer", @"internalPlayer",
        @"playerCore", @"audioEngine", @"renderEngine", @"playerView",
        @"videoView", @"renderView", @"playView", @"playerController",
        @"playerProvider", @"playVideoViewController", @"playerViewController"];
    for (NSUInteger i = 0; i < queue.count && i < 120; i++) {
        id object = queue[i];
        if (!object || object == NSNull.null) continue;
        NSValue *identity = [NSValue valueWithNonretainedObject:object];
        if ([seen containsObject:identity]) continue;
        [seen addObject:identity];
        [result addObject:object];
        if ([object isKindOfClass:UIView.class]) {
            for (UIView *sub in [(UIView *)object subviews] ?: @[])
                if (queue.count < 120) [queue addObject:sub];
        }
        for (NSString *key in keys) {
            id child = nil;
            @try { child = DyyinRead(object, key); } @catch (__unused NSException *e) {}
            if (child && child != object && child != NSNull.null && queue.count < 120)
                [queue addObject:child];
        }
    }
    return result;
}

// 原生播放器静音（画面/进度/手势仍走原生，声音只出原画源一份，防双声）。
// 静音+音量0双保险（旧版二选一，setMuted 不生效时音量还在→回音）；
// 已记录对象只重申静音、不覆盖揭示前原值（每秒维护重申时恢复仍是原值）。
// 返回真正静掉的对象数，0 表示原生静不掉，调用方须让叠层保持静音防双声。
static NSUInteger DyyinOriginalMuteNative(NSArray *objects) {
    if (!DyyinOriginalMutedTargets) DyyinOriginalMutedTargets = [NSMutableArray array];
    NSUInteger appliedCount = 0;
    NSMutableSet *seen = [NSMutableSet set];
    for (id target in objects ?: @[]) {
        if (!target || target == NSNull.null) continue;
        if (target == DyyinOriginalOverlayPlayer) continue; // 绝不静叠层自己
        NSValue *identity = [NSValue valueWithNonretainedObject:target];
        if ([seen containsObject:identity]) continue;
        [seen addObject:identity];
        DyyinOriginalWeakHolder *holder = nil;
        for (DyyinOriginalWeakHolder *existing in DyyinOriginalMutedTargets)
            if (existing.target == target) { holder = existing; break; }
        BOOL isNew = holder == nil;
        if (isNew) {
            holder = [DyyinOriginalWeakHolder new];
            holder.target = target;
            BOOL found = NO;
            holder.muted = DyyinOriginalReadBool(@[target],
                @[@"isMuted", @"muted", @"isMute", @"audioMuted"], &found);
            double volume = DyyinOriginalReadDouble(@[target],
                @[@"volume", @"audioVolume", @"playerVolume"]);
            holder.hasVolume = !isnan(volume);
            holder.volume = holder.hasVolume ? volume : 1;
        }
        BOOL appliedMuted = NO, appliedVolume = NO;
        @try {
            for (NSString *name in @[@"setMuted:", @"setMute:", @"setIsMuted:",
                                     @"setAudioMuted:", @"setMuteAudio:"]) {
                SEL selector = NSSelectorFromString(name);
                if (DyyinOriginalSignature(target, selector, 'v', "B")) {
                    ((void (*)(id, SEL, BOOL))objc_msgSend)(target, selector, YES);
                    appliedMuted = YES;
                    break;
                }
            }
            for (NSString *name in @[@"setVolume:", @"setAudioVolume:", @"setPlayerVolume:"]) {
                SEL selector = NSSelectorFromString(name);
                if (DyyinOriginalSignature(target, selector, 'v', "f")) {
                    ((void (*)(id, SEL, float))objc_msgSend)(target, selector, 0);
                    appliedVolume = YES;
                    break;
                }
                if (DyyinOriginalSignature(target, selector, 'v', "d")) {
                    ((void (*)(id, SEL, double))objc_msgSend)(target, selector, 0);
                    appliedVolume = YES;
                    break;
                }
            }
        } @catch (__unused NSException *e) {}
        if (appliedMuted || appliedVolume) {
            holder.appliedMuted = holder.appliedMuted || appliedMuted;
            holder.appliedVolume = holder.appliedVolume || appliedVolume;
            if (isNew) [DyyinOriginalMutedTargets addObject:holder];
            // 校验真静掉（1.0.81）：setter 存在不等于生效，读回仍未静音
            // 且音量>0 的对象不计数，免得误判原生已静、叠层开声变双声，
            // 或原生被静而叠层无音频轨变无声。读不回状态才按已应用计。
            BOOL foundMuted = NO;
            BOOL nowMuted = DyyinOriginalReadBool(@[target],
                @[@"isMuted", @"muted", @"isMute", @"audioMuted"], &foundMuted);
            double nowVolume = DyyinOriginalReadDouble(@[target],
                @[@"volume", @"audioVolume", @"playerVolume"]);
            BOOL verified = (foundMuted && nowMuted)
                || (!isnan(nowVolume) && nowVolume <= 0.001)
                || (!foundMuted && isnan(nowVolume));
            if (verified) appliedCount++;
        }
    }
    return appliedCount;
}


// 单声有声校验（1.0.81）：揭示时与揭示后维护每约 0.8 秒调用。
// 叠层源有音频轨→静原生（校验真静掉）+叠层不静音音量1；
// 叠层源无音频轨或原生实在静不掉→恢复/保留原生声音，叠层保持静音。
// 返回当前出声方：1叠层 2原生。
static NSInteger DyyinOriginalEnsureSingleSound(NSArray *objects) {
    AVPlayer *overlay = DyyinOriginalOverlayPlayer;
    if (!overlay) return 0;
    BOOL audioKnown = NO;
    BOOL hasAudio = DyyinOriginalItemHasAudio(overlay.currentItem, &audioKnown);
    if (audioKnown && !hasAudio) {
        // 纯视频源：画面换原画、声音留原生，绝不静原生变无声
        overlay.muted = YES;
        overlay.volume = 0;
        if (DyyinOriginalMutedTargets.count) DyyinOriginalRestoreNativeMute();
        DyyinOriginalOverlayAudioMode = 2;
        return 2;
    }
    NSUInteger mutedCount = DyyinOriginalMuteNative(objects);
    if (mutedCount > 0) {
        // 原生已静，叠层必须真出声：重申不静音+音量1，防被别处静掉后无声
        overlay.muted = NO;
        overlay.volume = 1;
        DyyinOriginalOverlayAudioMode = 1;
        return 1;
    }
    // 原生静不掉：叠层保持静音，只留原生一份声音
    overlay.muted = YES;
    overlay.volume = 0;
    DyyinOriginalOverlayAudioMode = 2;
    return 2;
}

// ---- 1.0.78 原生回调直达叠层（进度/暂停/seek）----
static void DyyinOriginalHookFeedTime(double time, double duration) {
    if (!NSThread.isMainThread || isnan(time) || time < 0 || time >= 86400) return;
    if (DyyinOriginalOverlayPlayer && duration > 0) {
        double overlayDuration = CMTimeGetSeconds(DyyinOriginalOverlayPlayer.currentItem.duration);
        // 同一条视频原生/叠层时长可差几秒（片头片尾裁剪），容差放宽；
        // 差得离谱才是预加载别条，不喂。旧版 2.5 秒容差把真进度全拒了
        if (overlayDuration > 0
            && fabs(duration - overlayDuration) > MAX(5.0, overlayDuration * 0.2))
            return;
    }
    DyyinOriginalHookNativeTime = time;
    if (duration > 0) DyyinOriginalHookNativeDuration = duration;
    DyyinOriginalHookNativeDate = [NSDate date];
}
static void DyyinOriginalHookSeekOverlay(double target) {
    if (!DyyinOriginalOverlayRevealed || !DyyinOriginalOverlayPlayer) return;
    AVPlayer *overlay = DyyinOriginalOverlayPlayer;
    if (fabs(CMTimeGetSeconds(overlay.currentTime) - target) < 0.4) return;
    BOOL keepPaused = DyyinOriginalHookPaused;
    __weak AVPlayer *weakOverlay = overlay;
    [overlay seekToTime:CMTimeMakeWithSeconds(target, 600)
        toleranceBefore:CMTimeMakeWithSeconds(0.25, 600)
         toleranceAfter:CMTimeMakeWithSeconds(0.25, 600)
      completionHandler:^(__unused BOOL finished) {
          if (DyyinOriginalOverlayPlayer != weakOverlay) return;
          if (keepPaused) [weakOverlay pause];
          else if (weakOverlay.rate == 0) [weakOverlay play];
      }];
    DyyinOriginalDiag([NSString stringWithFormat:
        @"同步：拖进度%.1fs，叠层已跟随seek", target]);
}
static BOOL DyyinOriginalInstallSyncHook(Class cls, NSString *name, const char *args,
                                        id (^make)(IMP original, SEL selector)) {
    if (!cls) return NO;
    if (!DyyinOriginalSyncHooks) DyyinOriginalSyncHooks = [NSMutableSet set];
    NSString *key = [NSString stringWithFormat:@"%@/%@", NSStringFromClass(cls), name];
    if ([DyyinOriginalSyncHooks containsObject:key]) return YES;
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != strlen(args) + 2) return NO;
    char type[64] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'v') return NO;
    for (unsigned i = 0; args[i]; i++) {
        method_getArgumentType(method, i + 2, type, sizeof(type));
        if (type[0] != args[i] && !(args[i] == 'B' && type[0] == 'c')) return NO;
    }
    IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(make(original, selector));
    if (!DyyinHook(cls, selector, replacement, &original)) {
        imp_removeBlock(replacement);
        return NO;
    }
    [DyyinOriginalSyncHooks addObject:key];
    DyyinRecordHook([@"原画同步 " stringByAppendingString:key], YES);
    return YES;
}
static void DyyinOriginalInstallSyncHooks(void) {
    @try {
        Class interaction = NSClassFromString(@"AWEPlayInteractionViewController");
        DyyinOriginalInstallSyncHook(interaction, @"videoPlayPeriodObserver:duration:", "dd",
            ^id(IMP original, SEL selector) {
                return ^(id owner, double time, double duration) {
                    ((void (*)(id, SEL, double, double))original)(owner, selector, time, duration);
                    DyyinOriginalHookFeedTime(time, duration);
                };
            });
        for (NSString *name in @[@"updatePlayProgressWithTime:totalDuration:model:",
                                 @"setPlayProgressWithTime:totalDuration:model:"])
            DyyinOriginalInstallSyncHook(interaction, name, "dd@",
                ^id(IMP original, SEL selector) {
                    return ^(id owner, double time, double duration, id model) {
                        ((void (*)(id, SEL, double, double, id))original)(owner, selector, time, duration, model);
                        DyyinOriginalHookFeedTime(time, duration);
                    };
                });
        for (NSString *clsName in @[@"AWEDPlayerVideoController", @"AWEDPlayerVideoController_Merge",
                                    @"AWEDPlayerViewController", @"AWEDPlayerViewController_Merge",
                                    @"AWEDPlayerFeedPlayerViewController", @"AWEPlayVideoViewController",
                                    @"AWEAwemePlayVideoViewController", @"AWEDPlayerComponentVideoPlayer"]) {
            Class cls = NSClassFromString(clsName);
            for (NSString *name in @[@"player:updatePlayTime:canPlayTime:totalTime:",
                                     @"playerController:updatePlayTime:canPlayTime:totalTime:"])
                DyyinOriginalInstallSyncHook(cls, name, "@ddd",
                    ^id(IMP original, SEL selector) {
                        return ^(id owner, id engine, double time, double playable, double length) {
                            ((void (*)(id, SEL, id, double, double, double))original)(
                                owner, selector, engine, time, playable, length);
                            DyyinOriginalHookFeedTime(time, length);
                        };
                    });
        }
        Class playVC = NSClassFromString(@"AWEPlayVideoViewController");
        DyyinOriginalInstallSyncHook(playVC, @"setPlayerSeekTime:completion:", "d@",
            ^id(IMP original, SEL selector) {
                return ^(id player, double position, id completion) {
                    ((void (*)(id, SEL, double, id))original)(player, selector, position, completion);
                    if (NSThread.isMainThread && position >= 0 && position < 86400) {
                        DyyinOriginalHookSeekTarget = position;
                        DyyinOriginalHookSeekDate = [NSDate date];
                        DyyinOriginalHookNativeTime = position;
                        DyyinOriginalHookNativeDate = [NSDate date];
                        DyyinOriginalHookSeekOverlay(position);
                    }
                };
            });
        for (NSString *name in @[@"setPauseBySingleClick:", @"setIsPausedVideoByHand:"])
            DyyinOriginalInstallSyncHook(playVC, name, "B",
                ^id(IMP original, SEL selector) {
                    return ^(id object, BOOL paused) {
                        ((void (*)(id, SEL, BOOL))original)(object, selector, paused);
                        if (!NSThread.isMainThread) return;
                        DyyinOriginalHookPaused = paused;
                        DyyinOriginalHookPausedDate = [NSDate date];
                        if (DyyinOriginalOverlayRevealed && DyyinOriginalOverlayPlayer) {
                            if (paused) [DyyinOriginalOverlayPlayer pause];
                            else [DyyinOriginalOverlayPlayer play];
                            DyyinOriginalDiag(paused ? @"同步：原生已暂停，叠层跟随暂停"
                                                     : @"同步：原生已播放，叠层跟随播放");
                        }
                    };
                });
    } @catch (__unused NSException *exception) {}
}

// 维护叠加的原画源：每 0.2 秒先校验划走（不看自动开关、不分手动自动、
// 预加载中也校验），划走必撤叠层恢复原生；进度/倍速/静音重申约每秒一次。
static void DyyinOriginalMaintainOverlay(void) {
    DyyinOriginalInstallSyncHooks();
    if (!DyyinOriginalOverlayLayer) return;
    UIView *host = DyyinOriginalOverlayHost;
    // 划走判定一：宿主大多滑出屏幕（旧页滑走）。宿主被下一条复用时占比不变，
    // 靠下面 item 比对兜底。预加载中宿主短暂隐藏不误撤，只认大多滑出。
    CGFloat hostRatio = DyyinOriginalVisibleRatio(host);
    BOOL hostMostlyGone = host && host.window && hostRatio < 0.35;
    // 划走判定二：当前视频 item 变了（图里动态字段 + 当前页可见面积认领）
    NSString *overlayItemID = DyyinOriginalOverlayItemID;
    BOOL itemMismatch = NO, itemMatches = NO;
    if (overlayItemID.length && ![overlayItemID hasPrefix:@"url"]
        && ![overlayItemID isEqual:@"panel"]) {
        NSString *graphID = DyyinOriginalGraphCurrentItemID(overlayItemID);
        CGFloat visibleRatio = 0;
        NSString *visibleID = DyyinOriginalVisibleCurrentItemID(nil, &visibleRatio);
        if ([graphID isEqual:overlayItemID] || [visibleID isEqual:overlayItemID])
            itemMatches = YES;
        if ((graphID.length && ![graphID isEqual:overlayItemID])
            || (visibleID.length && visibleRatio >= 0.5
                && ![visibleID isEqual:overlayItemID]))
            itemMismatch = YES;
        // 两边证据冲突（图里说还是这条、当前页说是别条）：以占屏过半的
        // 当前页为准——宿主复用时图里可能挂着旧页静态控制器。
        if (itemMismatch && itemMatches && visibleRatio < 0.5) itemMismatch = NO;
    } else if (DyyinOriginalOverlayModel) {
        // 无真 ID 时比模型对象：当前页模型换了对象即划走
        id visibleModel = nil;
        CGFloat visibleRatio = 0;
        DyyinOriginalVisibleCurrentItemID(&visibleModel, &visibleRatio);
        if (visibleModel && visibleRatio >= 0.5)
            itemMismatch = visibleModel != DyyinOriginalOverlayModel;
    }
    if (hostMostlyGone && (itemMismatch || DyyinOriginalOverlayRevealed)) {
        DyyinOriginalCancelForSwipe(); // 已滑出大半，立即撤，不等防抖
        return;
    }
    if (itemMismatch) {
        // 防抖：连续两次（约 0.4 秒）都判划走才撤，划一半又滑回不误撤
        if (++DyyinOriginalOverlayMismatchCount >= 2) {
            DyyinOriginalCancelForSwipe();
            return;
        }
    } else {
        DyyinOriginalOverlayMismatchCount = 0;
    }
    // 预加载中（busy 未揭示）不由维护撤叠层：宿主短暂隐藏/离窗时误撤会让
    // 预加载轮询失去叠层静默断链、耗满看门狗；真划走已由上面判定取消
    if (host && host.window) DyyinOriginalLayoutOverlayLayer(host);
    if (DyyinOriginalBusy && !DyyinOriginalOverlayRevealed) return;
    if (!host || !host.window || host.hidden || host.alpha < 0.05) {
        DyyinOriginalRemoveOverlay();
        return;
    }
    DyyinOriginalLayoutOverlayLayer(host);
    if (!DyyinOriginalOverlayRevealed) return; // 预加载中不干预，原画面照常
    if (DyyinOriginalOverlayPlayer.currentItem.status != AVPlayerItemStatusReadyToPlay)
        return;
    NSMutableArray *objects = [NSMutableArray array];
    for (DyyinOriginalWeakHolder *holder in DyyinOriginalOverlayGraph ?: @[])
        if (holder.target) [objects addObject:holder.target];
    // 同步对象扩到宿主画面/子视图/引擎链并缓存约 2 秒：旧版只扫控制器链，
    // TTPlayer 引擎不在里面，原生进度/暂停根本读不到（真机拖进度/暂停无效）
    if (!DyyinOriginalSyncObjects) DyyinOriginalSyncObjects = [NSMutableArray array];
    if (!DyyinOriginalSyncObjects.count || !DyyinOriginalSyncObjectsDate
        || -DyyinOriginalSyncObjectsDate.timeIntervalSinceNow > 2) {
        [DyyinOriginalSyncObjects removeAllObjects];
        for (id target in DyyinOriginalExpandedMuteTargets(objects, host)) {
            if (!target || target == DyyinOriginalOverlayPlayer) continue;
            DyyinOriginalWeakHolder *holder = [DyyinOriginalWeakHolder new];
            holder.target = target;
            [DyyinOriginalSyncObjects addObject:holder];
        }
        DyyinOriginalSyncObjectsDate = [NSDate date];
    }
    NSMutableArray *syncObjects = [NSMutableArray array];
    for (DyyinOriginalWeakHolder *holder in DyyinOriginalSyncObjects)
        if (holder.target && holder.target != DyyinOriginalOverlayPlayer)
            [syncObjects addObject:holder.target];
    if (!syncObjects.count) return;
    // 揭示后约每 0.8 秒持续校验单声有声（1.0.81）：原生可能自行恢复
    // 声音变双声，叠层也可能被静音/音量归零变无声，两边都重申校验；
    // 无音频轨时保留原生声音。已记录对象不覆盖原值，撤下仍能恢复
    if (!DyyinOriginalOverlayLastSyncDate
        || -DyyinOriginalOverlayLastSyncDate.timeIntervalSinceNow >= 0.8) {
        DyyinOriginalOverlayLastSyncDate = [NSDate date];
        (void)DyyinOriginalOverlayAudioMode; // 出声方由 Ensure 维护
        DyyinOriginalEnsureSingleSound(syncObjects);
    }
    // ---- 进度/暂停/倍速跟随（每 0.2 秒）----
    // 原生时间候选全扫：优先正在推进的那个（静态/过期字段不推进，自然淘汰），
    // 已选中的时间源保持不变，用户拖进度的时间跳变才判得准
    AVPlayer *overlay = DyyinOriginalOverlayPlayer;
    double overlayTime = CMTimeGetSeconds(overlay.currentTime);
    double duration = CMTimeGetSeconds(overlay.currentItem.duration);
    if (!DyyinOriginalSyncPrevSamples)
        DyyinOriginalSyncPrevSamples = [NSMutableDictionary dictionary];
    if (DyyinOriginalSyncPrevSamples.count > 400)
        [DyyinOriginalSyncPrevSamples removeAllObjects];
    NSDate *now = [NSDate date];
    double dt = DyyinOriginalSyncLastNativeDate
        ? [now timeIntervalSinceDate:DyyinOriginalSyncLastNativeDate] : 0.2;
    if (dt < 0.05 || dt > 2) dt = 0.2;
    NSArray<NSString *> *timeKeys = @[@"currentPlaybackTime", @"playbackTime",
        @"currentPlayTime", @"playTime", @"currentPosition"];
    NSMutableArray<NSDictionary *> *candidates = [NSMutableArray array];
    for (id object in syncObjects) {
        for (NSString *key in timeKeys) {
            SEL selector = NSSelectorFromString(key);
            double value = NAN;
            if (DyyinOriginalSignature(object, selector, 'd', ""))
                value = ((double (*)(id, SEL))objc_msgSend)(object, selector);
            else if (DyyinOriginalSignature(object, selector, 'f', ""))
                value = ((float (*)(id, SEL))objc_msgSend)(object, selector);
            if (isnan(value) || value < 0 || value >= 86400) continue;
            if (duration > 0 && value > duration + 2) continue;
            NSString *sampleKey = [NSString stringWithFormat:@"%p|%@", object, key];
            NSNumber *prev = DyyinOriginalSyncPrevSamples[sampleKey];
            double delta = prev ? value - prev.doubleValue : NAN;
            DyyinOriginalSyncPrevSamples[sampleKey] = @(value);
            [candidates addObject:@{@"object": object, @"key": key,
                                    @"value": @(value), @"delta": @(delta)}];
        }
    }
    NSDictionary *chosen = nil, *bestAdvancing = nil, *bestClosest = nil;
    // 聚类选源（1.0.80）：真进度多对象同报一簇；旧版挑离叠层最近的推进
    // 字段，叠层从头播时假字段也从 0 推进、永远最近，漂移永远判不出
    NSUInteger bestAdvancingMembers = 0, bestClosestMembers = 0;
    for (NSDictionary *candidate in candidates) {
        double value = [candidate[@"value"] doubleValue];
        double delta = [candidate[@"delta"] doubleValue];
        BOOL advancing = !isnan(delta) && delta > 0.03 && delta <= dt * 6 + 0.5;
        if (candidate[@"object"] == DyyinOriginalSyncTimeObject
            && [candidate[@"key"] isEqual:DyyinOriginalSyncTimeKey])
            chosen = candidate;
        NSUInteger advancingMembers = 0, members = 0;
        for (NSDictionary *other in candidates) {
            double otherValue = [other[@"value"] doubleValue];
            double otherDelta = [other[@"delta"] doubleValue];
            if (fabs(otherValue - value) > 0.75) continue;
            members++;
            if (!isnan(otherDelta) && otherDelta > 0.03
                && otherDelta <= dt * 6 + 0.5) advancingMembers++;
        }
        if (advancing && (advancingMembers > bestAdvancingMembers
            || (advancingMembers == bestAdvancingMembers && bestAdvancing
                && value > [bestAdvancing[@"value"] doubleValue])
            || !bestAdvancing)) {
            bestAdvancing = candidate;
            bestAdvancingMembers = advancingMembers;
        }
        if (!bestClosest || members > bestClosestMembers
            || (members == bestClosestMembers
                && value > [bestClosest[@"value"] doubleValue])) {
            bestClosest = candidate;
            bestClosestMembers = members;
        }
    }
    if (chosen) {
        double chosenDelta = [chosen[@"delta"] doubleValue];
        BOOL chosenAdvancing = !isnan(chosenDelta) && chosenDelta > 0.03
            && chosenDelta <= dt * 6 + 0.5;
        BOOL chosenJumped = !isnan(chosenDelta) && fabs(chosenDelta) > 1.0;
        // 已选源冻结而别处在推进：多半选到了静态字段，换推进的那个；
        // 已选源跳变是用户拖进度，保留它才能同步 seek
        if (!chosenAdvancing && !chosenJumped && bestAdvancing
            && DyyinOriginalSyncLastChangeDate
            && [now timeIntervalSinceDate:DyyinOriginalSyncLastChangeDate] > 0.65)
            chosen = bestAdvancing;
    } else {
        chosen = bestAdvancing ?: bestClosest;
    }
    BOOL timeValid = chosen != nil;
    double nativeTime = timeValid ? [chosen[@"value"] doubleValue] : NAN;
    // 原生回调喂的真时间优先（1.5 秒内新鲜）：轮询源可能是假推进字段
    double syncRate = (DyyinOriginalSyncRate >= 0.25
                       && DyyinOriginalSyncRate <= 4)
        ? DyyinOriginalSyncRate : 1;
    double hookAge = DyyinOriginalHookNativeDate
        ? -DyyinOriginalHookNativeDate.timeIntervalSinceNow : 1e9;
    BOOL hookPausedKnown = DyyinOriginalHookPausedDate
        && -DyyinOriginalHookPausedDate.timeIntervalSinceNow < 30
        && DyyinOriginalHookPaused;
    BOOL hookDurationFits = duration <= 0 || DyyinOriginalHookNativeDuration <= 0
        || fabs(DyyinOriginalHookNativeDuration - duration)
               <= MAX(5.0, duration * 0.2);
    if (hookAge < 2.5 && hookDurationFits) {
        nativeTime = DyyinOriginalHookNativeTime
            + (hookPausedKnown ? 0 : hookAge * syncRate);
        if (duration > 0 && nativeTime > duration)
            nativeTime = fmod(nativeTime, duration);
        timeValid = YES;
    } else if (hookAge < 10 && hookDurationFits && !hookPausedKnown
               && !isnan(DyyinOriginalSyncLastNativeTime)
               && fabs(DyyinOriginalWrappedTimeDiff(
                      DyyinOriginalHookNativeTime,
                      DyyinOriginalSyncLastNativeTime, duration)) < 3) {
        // 回调短暂断流：以最后真时间外推维持对齐，不退回假推进字段
        nativeTime = DyyinOriginalHookNativeTime
            + hookAge * syncRate;
        if (duration > 0 && nativeTime > duration)
            nativeTime = fmod(nativeTime, duration);
        timeValid = YES;
    }
    BOOL hookPausedFresh = DyyinOriginalHookPausedDate
        && -DyyinOriginalHookPausedDate.timeIntervalSinceNow < 30;
    if (timeValid && chosen
        && fabs(DyyinOriginalWrappedTimeDiff(
               [chosen[@"value"] doubleValue], nativeTime, duration)) <= 1.0) {
        // 只锁定与真进度一致的时间源，假推进字段不锁定
        DyyinOriginalSyncTimeObject = chosen[@"object"];
        DyyinOriginalSyncTimeKey = chosen[@"key"];
    }
    double nativeDelta = (timeValid && !isnan(DyyinOriginalSyncLastNativeTime))
        ? nativeTime - DyyinOriginalSyncLastNativeTime : NAN;
    BOOL advancingNow = !isnan(nativeDelta) && nativeDelta > 0.03
        && nativeDelta <= dt * 6 + 0.5;
    if (timeValid && (isnan(nativeDelta) || fabs(nativeDelta) > 0.02))
        DyyinOriginalSyncLastChangeDate = now;
    if (!DyyinOriginalSyncLastChangeDate) DyyinOriginalSyncLastChangeDate = now;
    BOOL integerGranularity = timeValid && fabs(nativeTime - round(nativeTime)) < 0.001;
    BOOL frozenLong = timeValid
        && [now timeIntervalSinceDate:DyyinOriginalSyncLastChangeDate]
               > (integerGranularity ? 1.4 : 0.65);
    // isPlaying 只作辅助：时间源同对象的最可信；别处冲突时以时间推进为准
    BOOL chosenFound = NO, anyYes = NO, anyNo = NO;
    BOOL chosenPlaying = NO;
    if (timeValid)
        chosenPlaying = DyyinOriginalReadBool(@[chosen[@"object"]],
            @[@"isPlaying", @"playing", @"isPlay"], &chosenFound);
    for (id object in syncObjects) {
        BOOL found = NO;
        BOOL playing = DyyinOriginalReadBool(@[object],
            @[@"isPlaying", @"playing", @"isPlay"], &found);
        if (found && playing) anyYes = YES;
        if (found && !playing) anyNo = YES;
    }
    BOOL playingEvidence = (!hookPausedFresh || !DyyinOriginalHookPaused)
        && (advancingNow
        || (chosenFound && chosenPlaying && !frozenLong)
        || (!timeValid && anyYes && !anyNo));
    BOOL pausedEvidence = (hookPausedFresh && DyyinOriginalHookPaused)
        || (!advancingNow && (frozenLong
        || (chosenFound && !chosenPlaying)
        || (!timeValid && anyNo && !anyYes)));
    // 倍速：优先引擎 playbackRate，其次由原生推进速度推导并吸附常用档；
    // 暂停证据优先，绝不拿静态 rate 字段把已暂停的叠层顶回播放（旧版根因）
    double rate = NAN;
    if (timeValid)
        rate = DyyinOriginalReadDouble(@[chosen[@"object"]],
                                       @[@"playbackRate", @"playRate"]);
    if (isnan(rate) || rate < 0.25 || rate > 4)
        rate = DyyinOriginalReadDouble(syncObjects, @[@"playbackRate", @"playRate"]);
    if ((isnan(rate) || rate < 0.25 || rate > 4) && advancingNow) {
        rate = nativeDelta / dt;
        for (NSNumber *common in @[@0.5, @0.75, @1, @1.25, @1.5, @2, @3])
            if (fabs(rate - common.doubleValue) < 0.12) rate = common.doubleValue;
    }
    if (!isnan(rate) && rate >= 0.25 && rate <= 4) DyyinOriginalSyncRate = rate;
    if (DyyinOriginalSyncRate < 0.25 || DyyinOriginalSyncRate > 4)
        DyyinOriginalSyncRate = 1;
    // 用户拖进度：原生时间跳变（与按倍速预测的位置差 >1 秒，或暂停时被拖动）
    double predicted = isnan(DyyinOriginalSyncLastNativeTime) ? NAN
        : DyyinOriginalSyncLastNativeTime
              + (pausedEvidence ? 0 : dt * DyyinOriginalSyncRate);
    BOOL jumped = timeValid && !isnan(predicted)
        && fabs(DyyinOriginalWrappedTimeDiff(nativeTime, predicted, duration)) > 0.8;
    if (DyyinOriginalHookSeekDate
        && -DyyinOriginalHookSeekDate.timeIntervalSinceNow < 2
        && fabs(DyyinOriginalHookSeekTarget - overlayTime) > 0.5) {
        nativeTime = DyyinOriginalHookSeekTarget; timeValid = YES; jumped = YES;
    }
    // 持续对齐：漂移 >1 秒立即纠偏（旧版 2.5 秒，脱节几秒才动甚至不动）
    BOOL drifted = timeValid
        && fabs(DyyinOriginalWrappedTimeDiff(nativeTime, overlayTime, duration)) > 1.0;
    if (DyyinOriginalSyncSeekInFlight && DyyinOriginalSyncLastSeekDate
        && [now timeIntervalSinceDate:DyyinOriginalSyncLastSeekDate] > 1.2)
        DyyinOriginalSyncSeekInFlight = NO; // seek 回调不来不永久挡同步
    BOOL seeked = NO;
    if (timeValid && (jumped || drifted)
        && fabs(DyyinOriginalWrappedTimeDiff(nativeTime, overlayTime, duration)) > 0.5
        && !DyyinOriginalSyncSeekInFlight
        && (!DyyinOriginalSyncLastSeekDate
            || [now timeIntervalSinceDate:DyyinOriginalSyncLastSeekDate] > 0.25)) {
        seeked = YES;
        DyyinOriginalSyncSeekInFlight = YES;
        DyyinOriginalSyncLastSeekDate = now;
        BOOL keepPaused = pausedEvidence;
        double keepRate = DyyinOriginalSyncRate;
        CMTime tolerance = CMTimeMakeWithSeconds(0.25, 600);
        __weak AVPlayer *weakOverlay = overlay;
        [overlay seekToTime:CMTimeMakeWithSeconds(nativeTime, 600)
            toleranceBefore:tolerance toleranceAfter:tolerance
          completionHandler:^(__unused BOOL finished) {
              if (DyyinOriginalOverlayPlayer != weakOverlay) return;
              DyyinOriginalSyncSeekInFlight = NO;
              if (keepPaused) [weakOverlay pause];
              else if (weakOverlay.rate == 0) weakOverlay.rate = (float)keepRate;
          }];
    }
    BOOL diagDue = !DyyinOriginalSyncLastDiagDate
        || [now timeIntervalSinceDate:DyyinOriginalSyncLastDiagDate] > 5;
    if (pausedEvidence) {
        if (overlay.rate != 0) {
            [overlay pause];
            DyyinOriginalSyncPausedOverlay = YES;
            if (diagDue) {
                DyyinOriginalSyncLastDiagDate = now;
                DyyinOriginalDiag(@"同步：原生已暂停，叠层跟随暂停");
            }
        }
    } else if (playingEvidence) {
        if (overlay.rate == 0
            && (DyyinOriginalSyncPausedOverlay || advancingNow || seeked)) {
            [overlay play];
            overlay.rate = (float)DyyinOriginalSyncRate;
            if (DyyinOriginalSyncPausedOverlay && diagDue) {
                DyyinOriginalSyncLastDiagDate = now;
                DyyinOriginalDiag(@"同步：原生已播放，叠层跟随播放");
            }
            DyyinOriginalSyncPausedOverlay = NO;
        } else if (overlay.rate != 0
                   && fabs(overlay.rate - DyyinOriginalSyncRate) > 0.04) {
            overlay.rate = (float)DyyinOriginalSyncRate; // 倍速跟随原生
        }
    }
    if (seeked && diagDue) {
        DyyinOriginalSyncLastDiagDate = now;
        DyyinOriginalDiag([NSString stringWithFormat:
            @"同步：原生进度%.1fs，叠层已跟随seek", nativeTime]);
    }
    if (timeValid) {
        DyyinOriginalSyncLastNativeTime = nativeTime;
        DyyinOriginalSyncLastNativeDate = now;
    }
}

// 把原画源地址直接换源播放：叠 AVPlayerLayer 到 TTPlayer 画面上播原画地址。
// 防黑屏：叠层先透明隐藏、静音预加载，原画面/原声音照常；就绪后必揭示
// （判定放宽+对齐 seek 超时也揭示+揭示后强制不透明）。多地址逐个重试，
// 一个地址失败/无进展自动换下一个，全部失败撤下透明叠层保持原画面。
static void DyyinOriginalOverlaySwap(UIView *host, NSArray *graph,
                                     NSArray<NSString *> *urls,
                                     NSString *itemKey, NSString *itemID, id model,
                                     NSString *gearText,
                                     NSString *successText, NSString *failureText, BOOL manual,
                                     CGSize videoSize) {
    NSUInteger generation = DyyinOriginalBusyGeneration; // 本次切换代次，防旧轮询误收尾
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:40];
    __block void (^attempt)(NSUInteger);
    __weak void (^weakAttempt)(NSUInteger);
    attempt = ^(NSUInteger index) {
        DyyinOriginalRemoveOverlay();
        NSString *urlString = urls[index];
        NSDate *attemptStart = [NSDate date];
        DyyinOriginalUpdateStage([NSString stringWithFormat:@"叠层预加载地址%lu/%lu",
                                  (unsigned long)index + 1, (unsigned long)urls.count]);
        // 原生进度多源快照（回调真时间/引擎链聚类），读不到记未知不假定 0；
        // 揭示前还会再快照对齐校验，这里只作预加载起点与外推锚点
        double position = DyyinOriginalNativeTimeSnapshot(graph, host,
                                                          DyyinOriginalHookNativeDuration);
        BOOL positionKnown = !isnan(position) && position >= 0 && position < 86400;
        if (!positionKnown) position = 0;
        double rate = DyyinOriginalReadDouble(graph, @[@"playbackRate", @"playRate", @"rate", @"speed"]);
        if (isnan(rate) || rate < 0.25 || rate > 4) rate = 1;
        BOOL foundPlaying = NO;
        BOOL playing = DyyinOriginalReadBool(graph, @[@"isPlaying", @"playing", @"isPlay"], &foundPlaying);
        BOOL wasPlaying = !foundPlaying || playing;
        if (DyyinOriginalHookPausedDate
            && -DyyinOriginalHookPausedDate.timeIntervalSinceNow < 30)
            wasPlaying = !DyyinOriginalHookPaused;
        AVPlayerItem *item = [AVPlayerItem playerItemWithURL:[NSURL URLWithString:urlString]];
        item.preferredForwardBufferDuration = 1;
        AVPlayer *player = [AVPlayer playerWithPlayerItem:item];
        player.actionAtItemEnd = AVPlayerActionAtItemEndNone;
        player.automaticallyWaitsToMinimizeStalling = NO;
        player.muted = YES; // 揭示前静音，避免与原生双声
        AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:player];
        // 按档位宽高先定填充（横屏 Aspect 完整显示不拉满），就绪后轨尺寸校正
        DyyinOriginalOverlayVideoSize = videoSize;
        layer.videoGravity = DyyinOriginalGravityForSize(videoSize, host.bounds.size);
        layer.frame = host.bounds;
        layer.backgroundColor = UIColor.clearColor.CGColor; // 不盖黑底
        layer.opacity = 0; // 就绪前完全透明，原画面照常
        [host.layer addSublayer:layer];
        DyyinOriginalOverlayPlayer = player;
        DyyinOriginalOverlayLayer = layer;
        DyyinOriginalOverlayHost = host;
        DyyinOriginalOverlayItemKey = itemKey;
        DyyinOriginalOverlayItemID = itemID;
        DyyinOriginalOverlayModel = model;
        DyyinOriginalOverlayMismatchCount = 0;
        DyyinOriginalOverlayManual = manual;
        DyyinOriginalOverlayRevealed = NO;
        DyyinOriginalLayoutOverlayLayer(host);
        if (!DyyinOriginalOverlayGraph) DyyinOriginalOverlayGraph = [NSMutableArray array];
        [DyyinOriginalOverlayGraph removeAllObjects];
        for (id target in graph ?: @[]) {
            if (!target || target == NSNull.null) continue;
            DyyinOriginalWeakHolder *holder = [DyyinOriginalWeakHolder new];
            holder.target = target;
            [DyyinOriginalOverlayGraph addObject:holder];
        }
        // 注意：揭示前不静音原生，失败时声音也无需恢复
        __weak AVPlayer *weakPlayer = player;
        DyyinOriginalOverlayEndObserver = [NSNotificationCenter.defaultCenter
            addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:item
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
                        if (!DyyinOriginalOverlayRevealed) {
                            [weakPlayer pause]; // 对齐中到尾不自作主张循环，交给对齐 seek
                            return;
                        }
                        [weakPlayer seekToTime:kCMTimeZero];
                        if (wasPlaying) [weakPlayer play];
                    }];
        CMTime tolerance = CMTimeMakeWithSeconds(0.25, 600);
        if (positionKnown && position > 0.05) {
            [player seekToTime:CMTimeMakeWithSeconds(position, 600)
               toleranceBefore:tolerance toleranceAfter:tolerance
             completionHandler:^(__unused BOOL finished) { [player play]; }];
            // seek 回调不来也开播预加载，不让地址卡在未播放无进展
            __weak AVPlayer *seekPlayer = player;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                if (DyyinOriginalOverlayPlayer == seekPlayer
                    && !DyyinOriginalOverlayRevealed && seekPlayer.rate == 0)
                    [seekPlayer play];
            });
        } else {
            [player play];
        }
        __block NSUInteger waits = 0, stallWaits = 0, readyWaits = 0, revealWaits = 0;
        __block double lastLoadedEnd = 0, lastCurrent = -1;
        __block CMTime readyAt = kCMTimeZero;
        __block BOOL aligning = NO, alignSeekInFlight = NO;
        __block NSUInteger alignAttempts = 0;
        __block double alignedNativeTime = NAN;
        __block NSString *failStatus = nil;
        __block void (^poll)(void);
        __weak void (^weakPoll)(void);
        poll = ^{
            if (generation != DyyinOriginalBusyGeneration) return; // 已被新切换/收尾取代
            BOOL overlayGone = DyyinOriginalOverlayPlayer != player;
            // 对齐/揭示中轮询继续跑状态机（旧版 revealing 直接返回等回调，
            // seek 没对齐也超时揭示，画面与进度脱节）；revealWaits 作上限，
            // 约 6 秒对不齐按失败换地址，不耗满看门狗
            if (aligning && !overlayGone) revealWaits++;
            BOOL failed = overlayGone || item.status == AVPlayerItemStatusFailed || item.error != nil;
            double loadedEnd = DyyinOriginalLoadedEndSeconds(item);
            double current = CMTimeGetSeconds(player.currentTime);
            // 只认真实进展（缓冲增长/播放推进）；光就绪不重置停滞计数
            if (loadedEnd > lastLoadedEnd + 0.1 || current > lastCurrent + 0.1) {
                lastLoadedEnd = loadedEnd; lastCurrent = current; stallWaits = 0;
            } else {
                stallWaits++;
            }
            if (!failed && item.status == AVPlayerItemStatusReadyToPlay) {
                readyWaits++;
                DyyinOriginalLayoutOverlayLayer(host); // 轨尺寸就绪，揭示前校正比例
                if (!(CMTIME_IS_VALID(readyAt) && CMTimeGetSeconds(readyAt) > 0)) {
                    if (player.rate == 0 && !aligning) [player play];
                    readyAt = player.currentTime;
                    if (CMTimeGetSeconds(readyAt) <= 0) readyAt = CMTimeMakeWithSeconds(0.001, 600);
                }
                BOOL audioKnown = NO;
                BOOL hasAudio = DyyinOriginalItemHasAudio(item, &audioKnown);
                if (DyyinOriginalReadyToReveal(item, player, readyAt, readyWaits)
                    && audioKnown && !hasAudio && index + 1 < urls.count) {
                    // 纯视频源无音频轨：先换下一个地址找带声音的源（1.0.81），
                    // 最后一个地址仍无音频才揭示并保留原生声音
                    failStatus = @"无音频轨";
                    stallWaits = 100;
                } else if (DyyinOriginalReadyToReveal(item, player, readyAt, readyWaits)
                    && !DyyinOriginalResolutionMatches(videoSize, item)) {
                    // 片源分辨率与目标档不符（如选 4K 实际 1080P）：不揭示，换地址
                    failStatus = [NSString stringWithFormat:@"分辨率不符(%@)",
                                  DyyinOriginalActualSizeText(item)];
                    stallWaits = 100;
                } else if (DyyinOriginalReadyToReveal(item, player, readyAt, readyWaits)) {
                    // 已就绪：先对齐原生进度，校验实际时间对齐才揭示（1.0.80）。
                    // 对齐中叠层暂停透明、原生照常播出声，不黑屏不双声；
                    // 对不齐重 seek，约 6 秒/6 次仍不对齐换地址，绝不揭示脱节画面
                    if (!aligning) {
                        aligning = YES; stallWaits = 0;
                        [player pause];
                        DyyinOriginalUpdateStage(@"原画源就绪，对齐原生进度");
                    }
                    void (^reveal)(void) = ^{
                        if (DyyinOriginalOverlayPlayer != player
                            || DyyinOriginalOverlayRevealed) return;
                        // 预加载期间划走了：绝不把旧视频揭示到新视频上
                        if (!DyyinOriginalTargetStillCurrent(itemID, nil)) {
                            DyyinOriginalCancelForSwipe();
                            return;
                        }
                        // 单声有声（1.0.81）：有音频轨先静原生（扩到画面/
                        // 引擎链并校验真静掉）再开叠层声音；无音频轨保留
                        // 原生声音只换画面；原生静不掉叠层保持静音防双声
                        NSInteger audioMode = DyyinOriginalEnsureSingleSound(
                            DyyinOriginalExpandedMuteTargets(graph, host));
                        DyyinOriginalOverlayRevealed = YES;
                        DyyinOriginalLayoutOverlayLayer(host);
                        [CATransaction begin];
                        [CATransaction setAnimationDuration:0.15];
                        layer.opacity = 1;
                        [CATransaction commit];
                        // 动画被打断也保证最终不透明，成功必揭示
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                                       dispatch_get_main_queue(), ^{
                            if (DyyinOriginalOverlayPlayer == player
                                && DyyinOriginalOverlayRevealed) {
                                [CATransaction begin];
                                [CATransaction setDisableActions:YES];
                                layer.opacity = 1;
                                DyyinOriginalLayoutOverlayLayer(host);
                                [CATransaction commit];
                            }
                        });
                        if (wasPlaying) { [player play]; player.rate = (float)rate; }
                        else [player pause];
                        // 同步锚点种下对齐时刻，维护立刻能判漂移/拖动，不从假源起步
                        DyyinOriginalSyncLastNativeTime = alignedNativeTime;
                        DyyinOriginalSyncLastNativeDate = [NSDate date];
                        DyyinOriginalSyncLastChangeDate = [NSDate date];
                        DyyinOriginalSyncRate = rate;
                        DyyinOriginalSyncPausedOverlay = !wasPlaying;
                        DyyinOriginalFinish(itemKey, YES,
                            [NSString stringWithFormat:@"成功：已直接换原画源播放 %@ %@ 进度已对齐%.1fs（地址%lu/%lu，预加载%.1fs）",
                             audioMode == 2
                                 ? [gearText stringByAppendingString:@"，声音保留原生（单声）"]
                                 : gearText,
                             DyyinOriginalActualSizeText(item),
                             alignedNativeTime,
                             (unsigned long)index + 1, (unsigned long)urls.count,
                             -attemptStart.timeIntervalSinceNow],
                            successText);
                    };
                    double duration = CMTimeGetSeconds(item.duration);
                    double nativeTime = DyyinOriginalNativeTimeSnapshot(graph, host, duration);
                    if (isnan(nativeTime) && positionKnown) {
                        // 快照一时读不到：用尝试开始锚点按流逝外推，仍校验对齐
                        nativeTime = position
                            + (wasPlaying ? -attemptStart.timeIntervalSinceNow * rate : 0);
                        if (duration > 0 && nativeTime > duration)
                            nativeTime = fmod(nativeTime, duration);
                    }
                    if (isnan(nativeTime) || nativeTime < 0 || nativeTime >= 86400) {
                        failStatus = @"读不到原生进度";
                        stallWaits = 100; // 不拿从头播冒充对齐，保持原画面
                    } else {
                        double diff = DyyinOriginalWrappedTimeDiff(current, nativeTime, duration);
                        if (fabs(diff) <= 0.8 && !alignSeekInFlight) {
                            alignedNativeTime = nativeTime;
                            reveal();
                        } else if (!alignSeekInFlight && alignAttempts < 6
                                   && revealWaits <= 30) {
                            alignAttempts++;
                            alignSeekInFlight = YES;
                            stallWaits = 0;
                            NSUInteger token = alignAttempts;
                            [player pause];
                            DyyinOriginalUpdateStage([NSString stringWithFormat:
                                @"对齐进度seek到%.1fs(第%lu次)", nativeTime,
                                (unsigned long)alignAttempts]);
                            [player seekToTime:CMTimeMakeWithSeconds(nativeTime, 600)
                               toleranceBefore:tolerance toleranceAfter:tolerance
                             completionHandler:^(__unused BOOL finished) {
                                if (token == alignAttempts) alignSeekInFlight = NO;
                             }];
                            // seek 回调不来 1.5 秒后放行重试，但不直接揭示
                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                                         (int64_t)(1.5 * NSEC_PER_SEC)),
                                           dispatch_get_main_queue(), ^{
                                if (DyyinOriginalOverlayPlayer == player
                                    && token == alignAttempts)
                                    alignSeekInFlight = NO;
                            });
                        } else if (alignAttempts >= 6 && !alignSeekInFlight) {
                            failStatus = [NSString stringWithFormat:
                                @"进度对齐失败(原生%.1fs叠层%.1fs)", nativeTime, current];
                            stallWaits = 100;
                        }
                    }
                    if (stallWaits < 100) {
                        void (^next)(void) = DyyinOriginalPollBlock ?: weakPoll;
                        if (next) dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                                               (int64_t)(0.2 * NSEC_PER_SEC)),
                                                 dispatch_get_main_queue(), next);
                        return;
                    }
                }
            }
            waits++;
            if (waits % 5 == 0) {
                DyyinOriginalUpdateStage([NSString stringWithFormat:
                    @"叠层预加载地址%lu/%lu %@ 缓冲至%.0fs",
                    (unsigned long)index + 1, (unsigned long)urls.count,
                    DyyinOriginalItemStatusText(item), loadedEnd]);
            }
            // 单地址无进展约 5 秒、绝对上限约 10 秒必换下一个，地址 1 不耗满看门狗
            BOOL attemptOver = failed || stallWaits > 25
                || waits > (aligning ? 90 : 50)
                || revealWaits > 30
                || deadline.timeIntervalSinceNow < 0 || !host.window;
            if (attemptOver) {
                NSString *status = failStatus ?: (overlayGone ? @"叠层被撤"
                                   : !host.window ? @"画面消失"
                                                : DyyinOriginalItemStatusText(item));
                DyyinOriginalRemoveOverlay();
                if (index + 1 < urls.count && deadline.timeIntervalSinceNow > 3
                    && host.window && weakAttempt) {
                    DyyinOriginalUpdateStage([NSString stringWithFormat:
                        @"地址%lu%@，换下一个地址重试",
                        (unsigned long)index + 1, status]);
                    weakAttempt(index + 1);
                } else {
                    DyyinOriginalFinish(itemKey, NO,
                        [NSString stringWithFormat:@"失败：%lu个地址预加载均未就绪（末个%@），未揭示叠层，已保持原画面原画质",
                         (unsigned long)urls.count, status], failureText);
                }
                return;
            }
            void (^next)(void) = DyyinOriginalPollBlock ?: weakPoll;
            if (next) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                                     dispatch_get_main_queue(), next);
            else DyyinOriginalFinish(itemKey, NO, @"失败：预加载轮询中断，已保持原画面原画质", failureText);
        };
        weakPoll = poll;
        DyyinOriginalPollBlock = poll; // 强保活轮询链，防弱引用断链静默卡死
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), poll);
    };
    weakAttempt = attempt;
    DyyinOriginalRetryBlock = attempt; // 保活重试链，Finish 时清除
    attempt(0);
}

// 原画源直达播放器：先深挖 AVPlayer 换源，其次叠层播原画地址，最后才退回写档位字段。
// 1.0.71：原生档位/源字段延迟到新源确认成功后才写（PendingApply），
// 失败时原生完全没被动过，不会因提前写档触发原生重载黑屏且回退不干净。
static void DyyinOriginalDirectSource(NSDictionary *context, NSDictionary *entry,
                                      NSArray<NSString *> *urls,
                                      NSString *itemKey, NSString *itemID, NSString *gearText,
                                      NSString *successText, NSString *failureText, BOOL manual) {
    id video = context[@"video"];
    id model = context[@"model"];
    NSArray *graph = context[@"graph"];
    // 竞速期间划走了：取消本次切换，不把旧视频的源盖到新视频上
    if (!DyyinOriginalTargetStillCurrent(itemID, context[@"controller"])) {
        DyyinOriginalCancelForSwipe();
        return;
    }
    void (^applyNative)(void) = ^{
        if (video && entry[@"playAddr"]) {
            for (NSString *key in @[@"playAddr", @"play_addr", @"playURL"]) {
                if (DyyinRead(video, key)) DyyinWrite(video, key, entry[@"playAddr"]);
            }
        }
        DyyinOriginalApplyNativeGear(video, model, graph, entry[@"model"]);
    };
    if (!urls.count) {
        // 无地址档（4K/2K 档只挂档位模型）：走原生档位切换，画面由原生接管
        BOOL applied = NO;
        @try { applyNative(); applied = YES; } @catch (__unused NSException *e) {}
        if (applied) {
            DyyinOriginalFinish(itemKey, YES,
                [NSString stringWithFormat:@"成功：已切原生档 %@（该档无直达地址）", gearText],
                successText);
        } else {
            DyyinOriginalFinish(itemKey, NO, @"失败：该档无地址且原生切档失败，已保持原画质", failureText);
        }
        return;
    }
    DyyinOriginalPendingApply = applyNative;
    DyyinOriginalUpdateStage(@"找播放画面");
    UIViewController *controller = context[@"controller"];
    UIView *host = context[@"hostView"] ?: DyyinOriginalFindHostView(controller);
    AVPlayer *deep = host ? DyyinOriginalFindPlayerInViewTree(host) : nil;
    if (!deep && controller) deep = DyyinOriginalFindPlayerInViewTree(controller.viewIfLoaded);
    if (deep == DyyinOriginalOverlayPlayer) deep = nil; // 自家叠层不是原生播放器
    if (deep) {
        DyyinOriginalRemoveOverlay();
        DyyinOriginalSwap(deep, host, urls, itemKey, itemID, gearText, successText, failureText,
                          DyyinOriginalEntryExpectedSize(entry));
        return;
    }
    if (host && host.window) {
        NSMutableArray *overlayGraph = [NSMutableArray arrayWithArray:graph ?: @[]];
        if (controller && ![overlayGraph containsObject:controller]) [overlayGraph addObject:controller];
        if (video && ![overlayGraph containsObject:video]) [overlayGraph addObject:video];
        if (model && ![overlayGraph containsObject:model]) [overlayGraph addObject:model];
        CGSize gearSize = DyyinOriginalEntryExpectedSize(entry);
        DyyinOriginalOverlaySwap(host, overlayGraph, urls, itemKey, itemID, model, gearText,
                                 successText, failureText, manual, gearSize);
        return;
    }
    DyyinOriginalFinish(itemKey, NO, @"失败：未找到播放画面，无法直接换原画源，已保持原画质", failureText);
}

// 从分享栏 context / 当前页收集当前视频与全部画质档（面板与手动切换共用）
static NSString *DyyinOriginalItemID(id model, NSDictionary *best) {
    NSString *itemID = DyyinIdentifier(DyyinRead(model, @"itemID"))
        ?: DyyinIdentifier(DyyinRead(model, @"awemeID"))
        ?: DyyinIdentifier(DyyinRead(model, @"awemeId"))
        ?: DyyinIdentifier(DyyinRead(model, @"itemId"))
        ?: DyyinIdentifier(DyyinRead(model, @"groupID"))
        ?: DyyinIdentifier(DyyinRead(model, @"id"));
    if (!itemID.length) {
        NSString *firstURL = [(NSArray *)best[@"urls"] firstObject] ?: @"";
        itemID = [NSString stringWithFormat:@"url%lu", (unsigned long)firstURL.hash];
    }
    return itemID;
}

static NSDictionary *DyyinOriginalCollect(id hint, UIViewController *presenter) {
    NSMutableArray *queue = [NSMutableArray array];
    if (hint) [queue addObject:hint];
    if (presenter) [queue addObject:presenter];
    UIViewController *top = DyyinTopController();
    if (top && top != presenter) [queue addObject:top];
    NSMutableSet *seen = [NSMutableSet set];
    NSArray<NSString *> *keys = @[@"context", @"shareContext", @"aweme", @"awemeInfo", @"model",
                                  @"currentAweme", @"currentModel", @"awemeModel", @"videoModel",
                                  @"viewModel", @"hostViewController", @"fromVC", @"rootViewController",
                                  @"playVideoViewController", @"presentingViewController", @"parentViewController"];
    id foundModel = nil, foundVideo = nil;
    UIViewController *foundController = nil;
    for (NSUInteger i = 0; i < queue.count && i < 90 && !foundVideo; i++) {
        id object = queue[i];
        if (!object || object == NSNull.null) continue;
        NSValue *identity = [NSValue valueWithNonretainedObject:object];
        if ([seen containsObject:identity]) continue;
        [seen addObject:identity];
        if ([object isKindOfClass:NSArray.class]) {
            for (id child in (NSArray *)object) if (queue.count < 90) [queue addObject:child];
            continue;
        }
        id video = DyyinRead(object, @"video");
        if (video && DyyinOriginalBestGear(video, @[video, object])) {
            foundModel = object; foundVideo = video;
            if ([object isKindOfClass:UIViewController.class]) foundController = object;
            break;
        }
        if (DyyinOriginalBestGear(object, @[object])) { foundVideo = object; break; }
        id model = DyyinOriginalModelFrom(object);
        if (model) {
            foundModel = model; foundVideo = DyyinRead(model, @"video");
            if ([object isKindOfClass:UIViewController.class]) foundController = object;
            break;
        }
        if ([object isKindOfClass:UIViewController.class]) {
            UIViewController *controller = object;
            if (!foundController) foundController = controller;
            for (UIViewController *child in controller.childViewControllers ?: @[]) {
                if (queue.count < 90) [queue addObject:child];
            }
        }
        for (NSString *key in keys) {
            id child = DyyinRead(object, key);
            if (child && child != object && queue.count < 90) [queue addObject:child];
        }
    }
    if (!foundVideo) return nil;
    NSMutableArray *owners = [NSMutableArray array];
    if (foundVideo) [owners addObject:foundVideo];
    if (foundModel) [owners addObject:foundModel];
    if (foundController) [owners addObject:foundController];
    if (hint) [owners addObject:hint];
    NSDictionary *best = DyyinOriginalBestGear(foundVideo, owners);
    if (!best || ![(NSArray *)best[@"gears"] count]) return nil;
    NSMutableArray *graph = [NSMutableArray array];
    AVPlayer *player = nil;
    for (id root in owners) {
        player = DyyinOriginalFindAVPlayer(root, graph);
        if (player) break;
    }
    if (!player && top) player = DyyinOriginalFindAVPlayer(top, graph);
    UIView *hostView = DyyinOriginalFindHostView(foundController ?: top);
    if (!player && hostView) player = DyyinOriginalFindPlayerInViewTree(hostView);
    if (player == DyyinOriginalOverlayPlayer) player = nil; // 切回低档不拿叠层当原生
    NSDictionary *before = best[@"before"];
    if (!before && graph.count) before = DyyinOriginalCurrentGear(graph, best[@"gears"]);
    NSMutableDictionary *context = [NSMutableDictionary dictionary];
    if (foundModel) context[@"model"] = foundModel;
    context[@"video"] = foundVideo;
    if (foundController) context[@"controller"] = foundController;
    else if (top) context[@"controller"] = top;
    if (hostView) context[@"hostView"] = hostView;
    context[@"graph"] = graph;
    if (player) context[@"player"] = player;
    context[@"best"] = best;
    context[@"gears"] = best[@"gears"];
    if (before) context[@"before"] = before;
    context[@"itemID"] = DyyinOriginalItemID(foundModel, best);
    return context;
}

static NSString *DyyinOriginalManualCompareText(NSDictionary *before, NSDictionary *entry,
                                                NSUInteger count, BOOL highest) {
    NSString *name = DyyinOriginalGearTitle(entry);
    NSString *bitrate = DyyinOriginalBitrateText([entry[@"bitrate"] doubleValue]);
    NSString *suffix = highest ? @"（原画·最高档）" : @"";
    if (!before) {
        return [NSString stringWithFormat:@"切前未知→%@ %@（共%lu档）%@",
                name, bitrate, (unsigned long)count, suffix];
    }
    double beforeKbps = DyyinOriginalKbps([before[@"bitrate"] doubleValue]);
    double afterKbps = DyyinOriginalKbps([entry[@"bitrate"] doubleValue]);
    if (fabs(beforeKbps - afterKbps) < 1) {
        return [NSString stringWithFormat:@"已是该档 %@ %@（共%lu档）%@",
                name, bitrate, (unsigned long)count, suffix];
    }
    NSDictionary *beforeEntry = before[@"entry"];
    NSString *beforeName = beforeEntry ? DyyinOriginalGearTitle(beforeEntry)
        : ([before[@"gear"] length] ? DyyinOriginalGearDisplayName(before) : @"切前");
    return [NSString stringWithFormat:@"%@ %@→%@ %@（共%lu档）%@",
            beforeName, DyyinOriginalBitrateText([before[@"bitrate"] doubleValue]),
            name, bitrate, (unsigned long)count, suffix];
}

// 面板点选一档：竞速验证后直接换源 / 切原生档，成功失败都提示
static void DyyinOriginalApplyGear(NSDictionary *context, NSDictionary *entry) {
    if (!DyyinOriginalManualGear) DyyinOriginalManualGear = [NSMutableDictionary dictionary];
    NSArray *gears = context[@"gears"] ?: @[];
    BOOL highest = entry == gears.firstObject;
    NSString *itemID = context[@"itemID"] ?: @"panel";
    double bitrate = [entry[@"bitrate"] doubleValue];
    NSString *itemKey = [NSString stringWithFormat:@"%@-manual-%.0f", itemID, bitrate];
    NSString *gearText = DyyinOriginalManualCompareText(context[@"before"], entry, gears.count, highest);
    NSString *successText = [NSString stringWithFormat:@"画质切换成功 · %@", gearText];
    NSString *failureText = [NSString stringWithFormat:@"画质切换失败 · 目标%@，已保持原画质", gearText];
    if (DyyinOriginalBusy) {
        DyyinOriginalToast(itemKey, NO, @"画质切换失败 · 正在切换中，请稍后再试");
        return;
    }
    NSDictionary *before = context[@"before"];
    // 已是该档直接成功提示，不再竞速验证/换源（真机曾卡在竞速处理中）；
    // 必须同档对象或同档名+同码率，只比码率会把同码率的 4K/2K 档误判已是该档
    if (before && (before[@"entry"] == entry
        || (fabs(DyyinOriginalKbps([before[@"bitrate"] doubleValue]) - DyyinOriginalKbps(bitrate)) < 1
            && [before[@"gear"] length] && [before[@"gear"] isEqual:entry[@"gear"]]))) {
        DyyinOriginalManualGear[itemID] = @(bitrate);
        DyyinOriginalDiag(gearText);
        DyyinOriginalToast(itemKey, YES, successText);
        return;
    }
    DyyinOriginalBusy = YES;
    DyyinOriginalPendingManualItemID = itemID;
    DyyinOriginalPendingManualBitrate = bitrate;
    DyyinOriginalSetStage([NSString stringWithFormat:@"手动切换 %@", gearText]);
    DyyinOriginalArmWatchdog(itemKey, failureText);
    @try { DyyinShowToast(@"originalPlayback", @"正在切换画质…", YES, NO); }
    @catch (__unused NSException *exception) {}
    AVPlayer *player = context[@"player"];
    if (player == DyyinOriginalOverlayPlayer) player = nil; // 切回必走新叠层预加载
    UIViewController *controller = context[@"controller"];
    __weak UIViewController *weakController = controller;
    if (![(NSArray *)entry[@"urls"] count]) {
        // 无地址档（常见于 4K/2K 只挂档位模型）：直接原生切档，不竞速
        DyyinOriginalDirectSource(context, entry, nil, itemKey, itemID, gearText,
                                  successText, failureText, YES);
        return;
    }
    @try {
        DyyinOriginalRace(entry[@"urls"], ^(NSString *winner) {
            @try {
                // 竞速不过也直连预加载逐个地址试，不直接判失败
                NSArray<NSString *> *ordered = DyyinOriginalOrderedURLs(entry[@"urls"], winner);
                if (player) {
                    DyyinOriginalRemoveOverlay();
                    DyyinOriginalSwap(player, weakController.view, ordered, itemKey, itemID, gearText,
                                      successText, failureText,
                                      DyyinOriginalEntryExpectedSize(entry));
                } else {
                    // TTPlayer：所选档原画地址直接换源播放，不只写档位字段
                    DyyinOriginalDirectSource(context, entry, ordered, itemKey, itemID, gearText,
                                              successText, failureText, YES);
                }
            } @catch (__unused NSException *exception) {
                DyyinOriginalRemoveOverlay();
                DyyinOriginalFinish(itemKey, NO, @"失败：切换异常，已自动回退并保持原画质", failureText);
            }
        });
    } @catch (__unused NSException *exception) {
        DyyinOriginalFinish(itemKey, NO, @"失败：切换启动异常，已保持原画质", failureText);
    }
}

static void DyyinOriginalScan(void) {
    BOOL autoEnabled = DyyinBool(DyyinOriginalKey);
    if (autoEnabled && !DyyinOriginalLastAutoEnabled) [DyyinOriginalManualGear removeAllObjects];
    DyyinOriginalLastAutoEnabled = autoEnabled;
    DyyinOriginalMaintainOverlay();
    DyyinOriginalFlushToast(); // 手动选档提示在自动开关关闭时也要重试必弹
    if (!autoEnabled) {
        if (DyyinOriginalOverlayLayer && !DyyinOriginalOverlayManual)
            DyyinOriginalRemoveOverlay();
        return;
    }
    if (DyyinOriginalBusy) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIViewController *top = DyyinTopController();
    if (!top || [NSStringFromClass(top.class) containsString:@"Dyyin"]) return;
    // 收集当前页及子控制器（播放器入口借 DyyinPlayback 的 owner 读法）
    NSMutableArray<UIViewController *> *controllers = [NSMutableArray arrayWithObject:top];
    for (NSUInteger i = 0; i < controllers.count && i < 24; i++) {
        [controllers addObjectsFromArray:controllers[i].childViewControllers ?: @[]];
    }
    for (UIViewController *controller in controllers) {
        id model = DyyinOriginalModelFrom(controller);
        if (!model) {
            id videoController = DyyinRead(controller, @"playVideoViewController");
            model = DyyinOriginalModelFrom(videoController);
            if (!model) continue;
        }
        id video = DyyinRead(model, @"video");
        if (!video) continue;
        NSDictionary *best = DyyinOriginalBestGear(video, @[video, model, controller]);
        if (!best) continue;
        NSString *itemID = DyyinIdentifier(DyyinRead(model, @"itemID"))
            ?: DyyinIdentifier(DyyinRead(model, @"awemeID"))
            ?: DyyinIdentifier(DyyinRead(model, @"awemeId"))
            ?: DyyinIdentifier(DyyinRead(model, @"itemId"))
            ?: DyyinIdentifier(DyyinRead(model, @"groupID"))
            ?: DyyinIdentifier(DyyinRead(model, @"id"));
        double bitrate = [best[@"bitrate"] doubleValue];
        // itemID 取不到时用最高档地址区分视频，避免多条视频撞同一键互相挡提示/处理
        if (!itemID.length) {
            NSString *firstURL = [(NSArray *)best[@"urls"] firstObject] ?: @"";
            itemID = [NSString stringWithFormat:@"url%lu", (unsigned long)firstURL.hash];
        }
        NSString *itemKey = [NSString stringWithFormat:@"%@-%.0f", itemID, bitrate];
        if (DyyinOriginalOverlayLayer && DyyinOriginalOverlayItemKey.length
            && ![DyyinOriginalOverlayItemKey isEqual:itemKey]
            && ![DyyinOriginalOverlayItemKey hasPrefix:[itemID stringByAppendingString:@"-"]])
            DyyinOriginalRemoveOverlay(); // 划到别的视频，撤下上一条原画源
        if (DyyinOriginalManualGear[itemID]) return; // 手动选过档，不被自动原画弹回最高档
        NSString *doneToast = DyyinOriginalDone[itemKey];
        if (doneToast) {
            // 已成功：划走再划回再提示一次；停在同一条不连弹
            if (![DyyinOriginalLastSeenItemKey isEqual:itemKey]) {
                DyyinOriginalLastSeenItemKey = itemKey;
                DyyinOriginalToast(itemKey, YES, doneToast);
            }
            return;
        }
        NSDate *retry = DyyinOriginalRetryAfter[itemKey];
        if (retry && retry.timeIntervalSinceNow > 0) return;
        NSMutableArray *graph = [NSMutableArray array];
        AVPlayer *player = DyyinOriginalFindAVPlayer(controller, graph);
        if (player == DyyinOriginalOverlayPlayer) player = nil;
        NSDictionary *before = best[@"before"];
        if (!before && graph.count) {
            before = DyyinOriginalCurrentGear(graph, best[@"gears"]);
        }
        NSString *gearText = DyyinOriginalCompareText(before, best);
        // 切前已是最高/更高档（实际播放档实证）：不换源，直接提示对比，免得看不出变化
        if (before && [before[@"actual"] boolValue]
            && (!before[@"entry"] || before[@"entry"] == best
                || DyyinOriginalKbps([before[@"bitrate"] doubleValue]) > DyyinOriginalKbps(bitrate) + 1)
            && DyyinOriginalKbps([before[@"bitrate"] doubleValue]) >= DyyinOriginalKbps(bitrate) - 1) {
            DyyinOriginalLastSeenItemKey = itemKey;
            DyyinOriginalDiag(gearText);
            NSString *toastText = [NSString stringWithFormat:@"原画成功 · %@", gearText];
            DyyinOriginalDone[itemKey] = toastText;
            DyyinOriginalToast(itemKey, YES, toastText);
            return;
        }
        DyyinOriginalLastSeenItemKey = itemKey;
        DyyinOriginalBusy = YES;
        DyyinOriginalSetStage(gearText);
        NSString *autoFailureText = [NSString stringWithFormat:@"原画失败 · 目标%@，已保持原画质", gearText];
        DyyinOriginalArmWatchdog(itemKey, autoFailureText);
        __weak UIViewController *weakController = controller;
        if (![(NSArray *)best[@"urls"] count]) {
            NSMutableDictionary *context = [NSMutableDictionary dictionary];
            context[@"video"] = video;
            if (model) context[@"model"] = model;
            if (controller) context[@"controller"] = controller;
            context[@"graph"] = graph;
            DyyinOriginalDirectSource(context, best, nil, itemKey, itemID, gearText,
                [NSString stringWithFormat:@"原画成功 · %@", gearText],
                [NSString stringWithFormat:@"原画失败 · 目标%@，已恢复原画质", gearText], NO);
            return;
        }
        @try {
        DyyinOriginalRace(best[@"urls"], ^(NSString *winner) {
            @try {
            // 竞速不过也直连预加载逐个地址试，不直接判失败
            NSArray<NSString *> *ordered = DyyinOriginalOrderedURLs(best[@"urls"], winner);
            if (player) {
                DyyinOriginalRemoveOverlay();
                DyyinOriginalSwap(player, weakController.view, ordered, itemKey, itemID, gearText,
                                  [NSString stringWithFormat:@"原画成功 · %@", gearText],
                                  [NSString stringWithFormat:@"原画失败 · 目标%@，已切回原画质", gearText],
                                  DyyinOriginalEntryExpectedSize(best));
            } else {
                // TTPlayer：最高档原画地址直接换源播放，不只写档位字段
                NSMutableDictionary *context = [NSMutableDictionary dictionary];
                context[@"video"] = video;
                if (model) context[@"model"] = model;
                if (weakController) context[@"controller"] = weakController;
                context[@"graph"] = graph;
                UIView *hostView = DyyinOriginalFindHostView(weakController);
                if (hostView) context[@"hostView"] = hostView;
                DyyinOriginalDirectSource(context, best, ordered, itemKey, itemID, gearText,
                    [NSString stringWithFormat:@"原画成功 · %@", gearText],
                    [NSString stringWithFormat:@"原画失败 · 目标%@，已恢复原画质", gearText], NO);
            }
            } @catch (__unused NSException *exception) {
                DyyinOriginalRemoveOverlay();
                DyyinOriginalFinish(itemKey, NO, @"失败：切换异常，已自动回退并保持原画质", autoFailureText);
            }
        });
        } @catch (__unused NSException *exception) {
            DyyinOriginalFinish(itemKey, NO, @"失败：切换启动异常，已保持原画质", autoFailureText);
        }
        return;
    }
}

// 底部画质选档面板（照视频样式：当前播放一行 + 各档列表 + 取消）
@interface DyyinOriginalQualityPanel : UIViewController
@property (nonatomic, strong) NSDictionary *context;
@property (nonatomic, copy) void (^onSelectGear)(NSDictionary *entry);
@property (nonatomic, copy) void (^onToggleAuto)(void);
@property (nonatomic, strong) UIView *sheet;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) NSLayoutConstraint *sheetHeight;
@property (nonatomic, strong) NSMutableArray<UIButton *> *rows;
@property (nonatomic, strong) UIButton *cancelButton;
@end

@implementation DyyinOriginalQualityPanel

- (UILabel *)labelWithText:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight
                     color:(UIColor *)color alignment:(NSTextAlignment)alignment {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    label.textAlignment = alignment;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.75;
    label.userInteractionEnabled = NO;
    return label;
}

- (UIButton *)rowButtonWithTitle:(NSString *)title detail:(NSString *)detail
                           badge:(NSString *)badge checked:(BOOL)checked action:(SEL)action {
    return [self rowButtonWithTitle:title detail:detail badge:badge
                        highlighted:checked checkmark:checked action:action];
}

- (UIButton *)rowButtonWithTitle:(NSString *)title detail:(NSString *)detail
                           badge:(NSString *)badge highlighted:(BOOL)highlighted
                        checkmark:(BOOL)checkmark action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.backgroundColor = UIColor.secondarySystemBackgroundColor; // 不透明行底，防漏字
    button.layer.cornerRadius = 14;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    if (highlighted) {
        button.layer.borderWidth = 1.5;
        button.layer.borderColor = DyyinAccent().CGColor;
    }
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    UILabel *titleLabel = [self labelWithText:title size:15 weight:UIFontWeightMedium
                                        color:UIColor.labelColor alignment:NSTextAlignmentLeft];
    titleLabel.tag = 1;
    [button addSubview:titleLabel];
    UILabel *detailLabel = [self labelWithText:detail size:13 weight:UIFontWeightRegular
                                         color:UIColor.secondaryLabelColor alignment:NSTextAlignmentRight];
    detailLabel.tag = 2;
    [button addSubview:detailLabel];
    if (badge.length) {
        UILabel *badgeLabel = [self labelWithText:badge size:11 weight:UIFontWeightSemibold
                                            color:UIColor.whiteColor alignment:NSTextAlignmentCenter];
        badgeLabel.tag = 3;
        badgeLabel.backgroundColor = DyyinAccent();
        badgeLabel.layer.cornerRadius = 8;
        badgeLabel.clipsToBounds = YES;
        [button addSubview:badgeLabel];
    }
    if (checkmark) {
        UIImageView *check = [[UIImageView alloc] initWithImage:
            [UIImage systemImageNamed:@"checkmark.circle.fill"]];
        check.tag = 4;
        check.tintColor = DyyinAccent();
        check.userInteractionEnabled = NO;
        [button addSubview:check];
    }
    button.accessibilityLabel = [NSString stringWithFormat:@"%@ %@", title, detail];
    // 行内约束布局：徽章/标题/详情/勾选互不重叠，标题可压缩、详情保宽
    for (UIView *sub in button.subviews) sub.translatesAutoresizingMaskIntoConstraints = NO;
    [titleLabel setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                forAxis:UILayoutConstraintAxisHorizontal];
    [detailLabel setContentCompressionResistancePriority:UILayoutPriorityRequired
                                                 forAxis:UILayoutConstraintAxisHorizontal];
    [titleLabel setContentHuggingPriority:UILayoutPriorityRequired
                                  forAxis:UILayoutConstraintAxisHorizontal];
    [detailLabel setContentHuggingPriority:UILayoutPriorityRequired
                                   forAxis:UILayoutConstraintAxisHorizontal];
    for (UILabel *label in @[titleLabel, detailLabel]) {
        label.hidden = NO; label.alpha = 1; label.numberOfLines = 1;
        label.adjustsFontSizeToFitWidth = NO;
    }
    [button bringSubviewToFront:titleLabel];
    [button bringSubviewToFront:detailLabel];
    titleLabel.lineBreakMode = NSLineBreakByClipping; // 档名完整显示，不省略号截断
    detailLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    UIView *badgeLabel = [button viewWithTag:3];
    UIView *checkView = [button viewWithTag:4];
    NSMutableArray<NSLayoutConstraint *> *cs = [NSMutableArray array];
    // 1.0.66 修空行：无徽章行（自动原画/非最高档）标题必须锚按钮左边缘，
    // 旧版锚 button.trailingAnchor 把标题+详情全推到行外，只剩勾选可见。
    NSLayoutXAxisAnchor *titleLeadingAnchor = button.leadingAnchor;
    CGFloat leadingGap = 14;
    if (badgeLabel) {
        [cs addObjectsFromArray:@[
            [badgeLabel.leadingAnchor constraintEqualToAnchor:button.leadingAnchor constant:12],
            [badgeLabel.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
            [badgeLabel.widthAnchor constraintEqualToConstant:40],
            [badgeLabel.heightAnchor constraintEqualToConstant:20]]];
        titleLeadingAnchor = badgeLabel.trailingAnchor; leadingGap = 8;
    }
    [cs addObjectsFromArray:@[
        [titleLabel.leadingAnchor constraintEqualToAnchor:titleLeadingAnchor constant:leadingGap],
        [titleLabel.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
        [detailLabel.trailingAnchor constraintEqualToAnchor:button.trailingAnchor
                                                    constant:checkView ? -40 : -14],
        [detailLabel.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
        [titleLabel.heightAnchor constraintEqualToConstant:22],
        [detailLabel.heightAnchor constraintEqualToConstant:22],
        [detailLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:titleLabel.trailingAnchor constant:8]]];
    if (checkView) {
        [cs addObjectsFromArray:@[
            [checkView.trailingAnchor constraintEqualToAnchor:button.trailingAnchor constant:-12],
            [checkView.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
            [checkView.widthAnchor constraintEqualToConstant:20],
            [checkView.heightAnchor constraintEqualToConstant:20]]];
    }
    [NSLayoutConstraint activateConstraints:cs];
    return button;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    UIButton *dim = [UIButton buttonWithType:UIButtonTypeCustom];
    dim.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.45];
    dim.frame = self.view.bounds;
    dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [dim addTarget:self action:@selector(dismissPanel) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:dim];

    self.sheet = [UIView new];
    self.sheet.backgroundColor = UIColor.systemBackgroundColor;
    self.sheet.layer.cornerRadius = 24;
    self.sheet.layer.cornerCurve = kCACornerCurveContinuous;
    self.sheet.clipsToBounds = YES;
    [self.view addSubview:self.sheet];
    // 不透明背板：玻璃会把面板底变透明，垫一层实底防背景文字透出
    UIView *backing = [UIView new];
    backing.tag = 100;
    backing.backgroundColor = [UIColor.systemBackgroundColor colorWithAlphaComponent:0.94];
    backing.layer.cornerRadius = 24;
    backing.layer.cornerCurve = kCACornerCurveContinuous;
    backing.clipsToBounds = YES;
    backing.userInteractionEnabled = NO;
    [self.sheet addSubview:backing];

    UILabel *title = [self labelWithText:@"切换画质" size:17 weight:UIFontWeightSemibold
                                   color:UIColor.labelColor alignment:NSTextAlignmentLeft];
    title.tag = 101;
    [self.sheet addSubview:title];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeCustom];
    close.tag = 102;
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    close.tintColor = UIColor.secondaryLabelColor;
    close.accessibilityLabel = @"关闭";
    [close addTarget:self action:@selector(dismissPanel) forControlEvents:UIControlEventTouchUpInside];
    [self.sheet addSubview:close];

    NSArray *gears = self.context[@"gears"] ?: @[];
    NSDictionary *before = self.context[@"before"];
    NSString *currentText;
    if (before) {
        NSDictionary *beforeEntry = before[@"entry"];
        NSString *name = beforeEntry ? DyyinOriginalGearTitle(beforeEntry)
            : ([before[@"gear"] length] ? DyyinOriginalGearDisplayName(before) : @"未知档");
        currentText = [NSString stringWithFormat:@"  当前播放  %@ · %@",
                       name, DyyinOriginalBitrateText([before[@"bitrate"] doubleValue])];
    } else {
        currentText = @"  当前播放  未知（选一档即可切换）";
    }
    UILabel *current = [self labelWithText:currentText size:13 weight:UIFontWeightRegular
                                     color:UIColor.secondaryLabelColor alignment:NSTextAlignmentLeft];
    current.tag = 103;
    current.backgroundColor = UIColor.secondarySystemBackgroundColor;
    current.layer.cornerRadius = 10;
    current.clipsToBounds = YES;
    [self.sheet addSubview:current];

    self.scroll = [UIScrollView new];
    self.scroll.showsVerticalScrollIndicator = NO;
    self.scroll.alwaysBounceVertical = NO;
    [self.sheet addSubview:self.scroll];
    self.stack = [UIStackView new];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = 8;
    self.stack.alignment = UIStackViewAlignmentFill;
    self.stack.distribution = UIStackViewDistributionFill;
    [self.scroll addSubview:self.stack];
    self.rows = [NSMutableArray array];

    BOOL autoEnabled = DyyinBool(DyyinOriginalKey);
    UIButton *autoRow = [self rowButtonWithTitle:@"自动原画（最高档）"
                                          detail:autoEnabled ? @"已开启" : @"已关闭"
                                           badge:nil highlighted:autoEnabled checkmark:NO
                                          action:@selector(toggleAuto)];
    [self.stack addArrangedSubview:autoRow];
    [self.rows addObject:autoRow];

    NSDictionary *currentEntry = before[@"entry"];
    NSUInteger bitrateMatches = 0;
    if (before && !currentEntry) {
        for (NSDictionary *entry in gears) {
            if (fabs(DyyinOriginalKbps([before[@"bitrate"] doubleValue])
                     - DyyinOriginalKbps([entry[@"bitrate"] doubleValue])) < 1) bitrateMatches++;
        }
    }
    BOOL currentMarked = NO;
    for (NSUInteger i = 0; i < gears.count; i++) {
        NSDictionary *entry = gears[i];
        BOOL isCurrent = !currentMarked && (entry == currentEntry
            || (before && bitrateMatches == 1
                && fabs(DyyinOriginalKbps([before[@"bitrate"] doubleValue])
                        - DyyinOriginalKbps([entry[@"bitrate"] doubleValue])) < 1
                && (![before[@"gear"] length] || [before[@"gear"] isEqual:entry[@"gear"]])));
        if (isCurrent) currentMarked = YES;
        NSString *detail = [entry[@"bitrate"] doubleValue] > 0
            ? DyyinOriginalBitrateText([entry[@"bitrate"] doubleValue]) : @"原生档";
        if ([entry[@"width"] doubleValue] > 0 && [entry[@"height"] doubleValue] > 0) {
            detail = [NSString stringWithFormat:@"%.0f×%.0f · %@",
                      [entry[@"width"] doubleValue], [entry[@"height"] doubleValue], detail];
        }
        UIButton *row = [self rowButtonWithTitle:DyyinOriginalGearTitle(entry)
                                          detail:detail
                                           badge:i == 0 ? @"原画" : nil
                                         checked:isCurrent
                                          action:@selector(selectGear:)];
        row.tag = (NSInteger)i;
        [self.stack addArrangedSubview:row];
        [self.rows addObject:row];
    }

    self.cancelButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.cancelButton setTitle:@"取消" forState:UIControlStateNormal];
    [self.cancelButton setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    self.cancelButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    self.cancelButton.backgroundColor = UIColor.secondarySystemBackgroundColor;
    self.cancelButton.layer.cornerRadius = 14;
    self.cancelButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.cancelButton addTarget:self action:@selector(dismissPanel)
                forControlEvents:UIControlEventTouchUpInside];
    [self.sheet addSubview:self.cancelButton];

    // 约束布局：标题/当前行/列表/取消自上而下，行高固定 52、间距 8，绝不重叠；
    // 面板高度按行数自适应（viewDidLayoutSubviews 里按可用高度封顶，超出列表滚动）
    for (UIView *sub in self.sheet.subviews) sub.translatesAutoresizingMaskIntoConstraints = NO;
    self.sheet.translatesAutoresizingMaskIntoConstraints = NO;
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    UILabel *titleLabel = [self.sheet viewWithTag:101];
    UIButton *closeButton = [self.sheet viewWithTag:102];
    UILabel *currentLabel = [self.sheet viewWithTag:103];
    CGFloat rowHeight = 52, rowGap = 8;
    CGFloat rowsHeight = self.rows.count * rowHeight + MAX(0, (NSInteger)self.rows.count - 1) * rowGap;
    self.sheetHeight = [self.sheet.heightAnchor constraintEqualToConstant:rowsHeight + 168];
    UIView *backingView = [self.sheet viewWithTag:100];
    NSLayoutConstraint *sheetWidth = [self.sheet.widthAnchor
        constraintEqualToAnchor:self.view.widthAnchor constant:-20];
    sheetWidth.priority = UILayoutPriorityRequired - 1; // 大屏被 560 上限接管
    [NSLayoutConstraint activateConstraints:@[
        [backingView.topAnchor constraintEqualToAnchor:self.sheet.topAnchor],
        [backingView.leadingAnchor constraintEqualToAnchor:self.sheet.leadingAnchor],
        [backingView.trailingAnchor constraintEqualToAnchor:self.sheet.trailingAnchor],
        [backingView.bottomAnchor constraintEqualToAnchor:self.sheet.bottomAnchor],
        [self.sheet.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.sheet.widthAnchor constraintLessThanOrEqualToConstant:560],
        sheetWidth,
        [self.sheet.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:10],
        [self.sheet.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-10],
        [self.sheet.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-10],
        self.sheetHeight,
        [titleLabel.topAnchor constraintEqualToAnchor:self.sheet.topAnchor constant:14],
        [titleLabel.leadingAnchor constraintEqualToAnchor:self.sheet.leadingAnchor constant:16],
        [titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:closeButton.leadingAnchor constant:-8],
        [titleLabel.heightAnchor constraintEqualToConstant:28],
        [closeButton.topAnchor constraintEqualToAnchor:self.sheet.topAnchor constant:12],
        [closeButton.trailingAnchor constraintEqualToAnchor:self.sheet.trailingAnchor constant:-16],
        [closeButton.widthAnchor constraintEqualToConstant:32],
        [closeButton.heightAnchor constraintEqualToConstant:32],
        [currentLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:8],
        [currentLabel.leadingAnchor constraintEqualToAnchor:self.sheet.leadingAnchor constant:16],
        [currentLabel.trailingAnchor constraintEqualToAnchor:self.sheet.trailingAnchor constant:-16],
        [currentLabel.heightAnchor constraintEqualToConstant:36],
        [self.scroll.topAnchor constraintEqualToAnchor:currentLabel.bottomAnchor constant:10],
        [self.scroll.leadingAnchor constraintEqualToAnchor:self.sheet.leadingAnchor constant:16],
        [self.scroll.trailingAnchor constraintEqualToAnchor:self.sheet.trailingAnchor constant:-16],
        [self.scroll.bottomAnchor constraintEqualToAnchor:self.cancelButton.topAnchor constant:-10],
        [self.stack.topAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.topAnchor],
        [self.stack.leadingAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.leadingAnchor],
        [self.stack.trailingAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.trailingAnchor],
        [self.stack.bottomAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.bottomAnchor],
        [self.stack.widthAnchor constraintEqualToAnchor:self.scroll.frameLayoutGuide.widthAnchor],
        [self.cancelButton.leadingAnchor constraintEqualToAnchor:self.sheet.leadingAnchor constant:16],
        [self.cancelButton.trailingAnchor constraintEqualToAnchor:self.sheet.trailingAnchor constant:-16],
        [self.cancelButton.bottomAnchor constraintEqualToAnchor:self.sheet.bottomAnchor constant:-12],
        [self.cancelButton.heightAnchor constraintEqualToConstant:50]]];
    for (UIButton *row in self.rows) {
        [row.heightAnchor constraintEqualToConstant:rowHeight].active = YES;
    }
    DyyinApplyLiveEntryGlass(self.sheet, 24);
    [self restoreBadgeColorsInView:self.sheet];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // 面板高度按行数自适应，封顶可用高度 82%，超出部分列表内滚动
    CGFloat rowHeight = 52, rowGap = 8;
    CGFloat rowsHeight = self.rows.count * rowHeight
        + MAX(0, (NSInteger)self.rows.count - 1) * rowGap;
    CGFloat desired = rowsHeight + 168;
    CGFloat capped = MIN(desired, self.view.bounds.size.height * 0.82);
    if (fabs(self.sheetHeight.constant - capped) > 0.5) self.sheetHeight.constant = capped;
    DyyinApplyLiveEntryGlass(self.sheet, 24); // 玻璃层跟随面板实际尺寸
    [self restoreBadgeColorsInView:self.sheet];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    DyyinApplyLiveEntryGlass(self.sheet, 24);
    [self restoreBadgeColorsInView:self.sheet];
}

// 玻璃会把全部文字染成胶囊字体颜色；原画徽章/勾选恢复本色，保证可读
- (void)restoreBadgeColorsInView:(UIView *)view {
    if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        label.hidden = NO; label.alpha = 1;
        if (view.tag == 3) label.textColor = UIColor.whiteColor;       // 原画徽章
        else if (view.tag == 2 || view.tag == 103)
            label.textColor = UIColor.secondaryLabelColor;              // 详情/当前行
        else label.textColor = UIColor.labelColor;                      // 标题/档名/自动行
        [label.superview bringSubviewToFront:label];
    }
    if ([view isKindOfClass:UIButton.class]) {
        UIButton *button = (UIButton *)view;
        if (button.titleLabel.text.length)
            [button setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    }
    if (view.tag == 4 && [view isKindOfClass:UIImageView.class])
        ((UIImageView *)view).tintColor = DyyinAccent();
    for (UIView *sub in view.subviews) [self restoreBadgeColorsInView:sub];
}

- (void)dismissPanel {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)toggleAuto {
    void (^action)(void) = self.onToggleAuto;
    [self dismissViewControllerAnimated:YES completion:^{ if (action) action(); }];
}

- (void)selectGear:(UIButton *)sender {
    NSArray *gears = self.context[@"gears"] ?: @[];
    if (sender.tag < 0 || (NSUInteger)sender.tag >= gears.count) return;
    NSDictionary *entry = gears[(NSUInteger)sender.tag];
    void (^action)(NSDictionary *) = self.onSelectGear;
    [self dismissViewControllerAnimated:YES completion:^{ if (action) action(entry); }];
}

@end

void DyyinOriginalShowQualityPanel(UIViewController *presenter, id hint) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinOriginalShowQualityPanel(presenter, hint); });
        return;
    }
    @try {
        NSDictionary *context = DyyinOriginalCollect(hint, presenter);
        if (!context) {
            DyyinOriginalDiag(@"失败：没找到当前视频画质档，无法打开选档面板");
            DyyinOriginalToast(@"panel", NO, @"画质切换失败 · 没找到当前视频画质档");
            return;
        }
        UIViewController *host = presenter;
        if (!host || !host.viewIfLoaded.window || host.isBeingDismissed) host = DyyinTopController();
        while (host.presentedViewController && !host.presentedViewController.isBeingDismissed) {
            host = host.presentedViewController;
        }
        if (!host || !host.viewIfLoaded.window) {
            DyyinOriginalToast(@"panel", NO, @"画质切换失败 · 当前页面无法打开选档面板");
            return;
        }
        DyyinOriginalQualityPanel *panel = [DyyinOriginalQualityPanel new];
        panel.context = context;
        panel.modalPresentationStyle = UIModalPresentationOverFullScreen;
        panel.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        panel.onSelectGear = ^(NSDictionary *entry) {
            DyyinOriginalApplyGear(context, entry);
        };
        panel.onToggleAuto = ^{
            BOOL enabled = !DyyinBool(DyyinOriginalKey);
            DyyinSet(DyyinOriginalKey, @(enabled));
            if (enabled) [DyyinOriginalManualGear removeObjectForKey:context[@"itemID"] ?: @""];
            DyyinShowToast(@"originalPlayback",
                           enabled ? @"原画播放已开启" : @"原画播放已关闭", NO, enabled);
            if (enabled) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{ DyyinOriginalScan(); });
            }
        };
        [host presentViewController:panel animated:YES completion:nil];
    } @catch (__unused NSException *exception) {
        DyyinOriginalDiag(@"失败：选档面板打开异常，已保持原画质");
        DyyinOriginalToast(@"panel", NO, @"画质切换失败 · 面板打开异常，已保持原画质");
    }
}

__attribute__((constructor)) static void DyyinOriginalPlaybackStart(void) {
    @autoreleasepool {
        DyyinOriginalDone = [NSMutableDictionary dictionary];
        DyyinOriginalRetryAfter = [NSMutableDictionary dictionary];
        DyyinOriginalManualGear = [NSMutableDictionary dictionary];
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinOriginalInstallSyncHooks();
            // 0.2 秒一拍：划走校验要跟手（旧画面旧声音最多赖约 0.4 秒）；
            // 自动扫描仍约每秒一次，不增加找档开销
            __block NSUInteger tick = 0;
            DyyinOriginalTimer = [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES
                block:^(__unused NSTimer *timer) {
                    @try {
                        DyyinOriginalFlushToast();
                        DyyinOriginalMaintainOverlay();
                        if (++tick % 5 == 0) DyyinOriginalScan();
                    } @catch (__unused NSException *exception) {
                        DyyinOriginalBusy = NO;
                    }
                }];
            DyyinOriginalTimer.tolerance = 0.05;
        });
    }
}
