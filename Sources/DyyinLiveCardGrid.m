// 项目许可见 LICENSE，第三方声明见 NOTICE。
// 1.0.43：关注页天窗头像排只有一个显示时长——只有正在预览播放的那格
// 模型带开播/人数，其余格模型只有昵称/直播中，且旧逻辑宽<240 不发请求
// 补数。现紧凑头像（天窗/历史）走与广场共用的自适应请求队列逐格补
// 人数+开播，缓存更新通知即时上屏；长链通知旁路触发刷新（原生实时
// 通道更新模型后立刻重读）。人数真正实时：固定间隔改 AIMD 自适应——
// 成功逐步压到同房0.7秒、全局错峰0.1秒，失败立刻放宽到4秒/1秒，
// 探最低不被限流的间隔；限流/风控停发600秒保留。
// 1.0.42：0.5秒请求太密被限流（真机请求192成功94失败97、挂载0、
// 人数龄26.7s）。降频到同房2秒、并发8→3、失败指数退避2/4/8/16/30秒；
// 失败不再覆盖缓存旧人数/开播时间，旧值保持显示胶囊不消失。
// 1.0.41：进直播间闪退，禁用 1.0.40 新增 IM hook（胶囊 stats 显示保留）；
// 闪退日记改为可重复重装 handler（防被抖音崩溃上报覆盖）+ 启用心跳。
// 1.0.40：恢复人数显示。1.0.39 IM-only 真机实证广场响应无 IM 字段
// （IM探针=[userCount,stats.userCountStr,userCountStr]），胶囊全灭。
// 现 IM 深挖优先、找不到回落 stats 口径 0.5 秒实时请求，胶囊回来；
// 另接进房 IM 只读旁路（IESLiveUserSeqlistFragment trueValue +
// HTSLiveRoom setOnlineCountByIM:，签名核对、调原实现优先），进过房
// 的房间回广场优先显示 IM 真数（5 秒内不被 stats 盖掉）。
// 1.0.34：胶囊生命周期（上下滑残影/重叠/占位闪）。卡身份签名（非热度
// 文本）每轮校验，复用换房立即摘旧胶囊并清 found 缓存；滚动中不新建
// 胶囊（已有且身份未变的照常实时更新）；数据未齐不挂占位，同房有旧值
// 保持旧值；每卡清扫孤儿胶囊只留一个；收集不完整时不误删屏上胶囊。
// 1.0.33：主页作品页整轮跳过+置顶/日期帖子标记；胶囊防闪烁（固定宽、
// 文本/玻璃/frame 不变不重套）。
// 1.0.32 放宽火焰形态证据：聊天室/语音房徽章卡（文本可达 8 条）、
// 纯数字昵称（昵称数字+火焰数字两条数值文本）、单字符/符号昵称
// （如「.」）也认；帖子标记与搜索页整轮跳过不变，仍防搜索误挂。
// 1.0.28 IPA 实证广场入口：hook AWEFeedLiveTabDataApi/
// AWELiveTabDataController 的 LiveTab 请求（completion/finished 回调
// 只读旁路解析喂房间池，昵称/顺序认领），诊断 广场试/广场条。
// 1.0.27 防闪退：搜索页整轮跳过（搜索框/热搜/搜索页签信号，或候选卡
// 帖子标记占多数时，只摘已有胶囊，不深挖不挂载）；扫描整体 @try 全包，
// 单轮预算 30ms→20ms。扫描每轮给闪退日记打页面/阶段标记。
// 1.0.26：胶囊按文字自适应小胶囊（跟随设置「卡片胶囊样式」对齐/大小，
// 内边距 12），不再整卡宽；新增 BDXLynxKitParams.globalProps getter
// 只读试探（DYKiller 实证形态）喂房间池。修 itemKey 没触发：真机
// 数字段=[16,19,8] 但 itemKey用=0——深挖先摸到共享 roomID（房间=1
// 串卡拦截=6），旧门控要求无 roomID 才认 itemKey，分支被挡。现每卡
// 组件树内 itemKey 19 位候选强制覆盖共享段认领并触发请求；同轮多卡
// 同候选时逐卡退到各自次选候选（按位置归属），诊断记候选 distinct
// 数与尾号列表证明每卡候选不同。
// 1.0.24：胶囊改液态玻璃样式 + 排除直播间/连线画面误挂（真机截图：
// 连线对方画面被挂占位胶囊，与仓库原有「在线 N」并排）。胶囊容器
// UIVisualEffectView：iOS 26+ 运行时 NSClassFromString 检测 UIGlassEffect
// （签名核对 initWithStyle: 后 IMP 直调，tintColor 同法），低版本回退
// UIBlurEffect 毛玻璃+半透明描边+顶部高光；圆角胶囊、白字带阴影。
// 排除误挂三重：候选尺寸比例（高≤宽×1.6 且高≤屏高 55%，广场卡实测
// 197x248 比例 1.26，连线半屏画面比例更高）；卡内文本含直播间特征
// （「在线+数字」/连线中/已开播/说点什么/本场点赞）直接判非广场卡；
// 本体+祖先类名含 LiveRoom/LivePK/LinkMic/CoHost/SeatAudience 等
// 直播间组件标记同样排除。命中即摘已有胶囊，计入误挂拦截。
// 数据通道/护栏不变。
// 1.0.22：一次搞定版（William 明确要求不再单变量）。在 1.0.21 全部
// 通道基础上同版齐上：(1) 响应模型浅读——模型对象只读 @ 型 ivar 拼浅
// 字典（深度≤4、跳 NS/UI/CA/Lynx 类、visited+预算）找房间条目进池，
// 字典内嵌套模型同样转换；(2) 页数据——祖先 LynxView getCurrentData/
// getTemplateData.dictionary 签名核对解析进池，6 秒节流；(3) 点击事件
// hook sendEventToComponent:detail: 只读 detail 进池，调原实现优先；
// (4) itemKey 17/19 位数字段候选优先认领走请求队列验证；(5) 匹配兜底
// ——文本匹配全 0 时顺序+热度对齐认领（唯一偏移、至少 2 卡热度验证）。
// 任一通即显示；门控/30ms 预算/串卡拦截/限流/签名核对 IMP/不 KVC/
// 遍历快照/visited 护栏不变。诊断各路计数齐全。
// 1.0.21：只修捕获覆盖（真机 1.0.20 池0 网捕0，1.0.19 曾池74，
// 关键词漏广场请求）。AWENetworkService/NSURLSession 捕获取消 URL 关键词
// 门槛，全部响应投递串行后台队列，只递归字典/数组找房间条目，限 3MB/
// 限频（每分钟解析上限）；计数 网试/网解析/网无房。诊断保留历史最佳
// （池峰值/最近捕获时间/批条数，候选0 不覆盖有候选记录）；池过期
// 10 分钟延长到 30 分钟。匹配逻辑不变。
// 1.0.19：单变量组件直读补强（真机 1.0.18 Lynx钩=3 Lynx试=0，广场不走
// updateData 入口；组件房=0 但此前无组件/props/itemKey 诊断，看不清断点）。
// 仅火焰形态卡读 holdingUI/ui/dataset/lynxProps/itemKey（签名核对 IMP 直调，
// 不 KVC、不读 ivar）；组件树预算160、深度≤6、visited、copy 快照；props
// 字典/JSON 串递归只认字典/数组/字符串/数字，显式 room_id+昵称进本卡池
// 昵称唯一认领；itemKey 唯一 17~20 位纯数字段作 roomID 候选走请求验证，
// 失败不显示。诊断追加组件数/props非空/键样本/itemKey数字段长。
// 1.0.18：单变量加 Lynx 数据入口 hook（真机 1.0.17 网试13 网词13
// 网形 data=字典键[] 池0，广场数据不在 AWENetworkService 响应字典）。
// BDXLynxView/UILynxView/LynxView 的 updateData:processorName:/updateData:/
// updateGlobalProps:/updateMetaData: 运行时核对存在+参数个数+本类直接定义
// 才装（继承方法由定义类一处覆盖，防父子类双 hook 递归）；调原实现优先，
// 参数字典/数组/JSON 串/TemplateData 投递串行后台队列，条目显式 room_id+
// 昵称进池，昵称唯一匹配，串卡拦截保留。constructor 同步装+扫描补装幂等。
// 1.0.17：页面门控+深挖安全化（真机搜索页仍偶尔闪退）。每卡先纯文本
// 判断：含帖子标记或无火焰形态直接跳过全部深挖（ivar/模型/组件/
// PreviewRooms），只记误挂拦截。深挖安全化：object_getIvar 只读 @ 型、
// KVC 改签名核对 IMP 直调、递归≤8+visited、遍历 copy 快照。顺带响应
// 形态诊断（只记类名/顶层键名/data 键名/数组长度，不记值），不加模型递归。
// 1.0.16：单变量验证，只加 AWENetworkService 只读捕获一条数据通道
// （仓库 DyyinLiveAnalysisNative 九入口已证形态逐字复用，completion(first,second)，
// DyyinHook 链式叠加不冲突）。回调只投递串行后台队列，先调原回调；解析只递归
// NSDictionary/NSArray/NSString/NSNumber，绝不递归模型对象、不读 ivar、不 KVC。
// 条目须显式 room_id/roomId+昵称进池（上限200、过期10分钟），昵称唯一匹配认领后
// 走既有请求队列；串卡拦截保留。不加 Lynx hook/组件深挖/模型递归/页数据/itemKey/
// 阶段标记（基线既有通道不动）。主线程扫描加 30ms 纯计时预算，超时跳过剩余。
// 1.0.15：紧急回退到 1.0.9 稳定基线（1.0.14 打开抖音卡死/闪退）。
// 不带 1.0.10~1.0.14 的任何新通道；只在基线上收紧误挂门槛为纯文本
// 火焰形态（名称+热度、文本 2~4 条、无帖子标记），搜索作品卡零胶囊。
// 时长 >72 小时或 start 在未来判无效（1.0.9 已有，保留核对）。
// 1.0.8：一次性多路端到端（真机 1.0.7 三路全空、探针方法[] ivar[]）。
// 路A Lynx 组件 props 直取：wrapper.holdingUI/ui 组件树 dataset/lynxProps
//   （仓库观众榜 LABindingForComponent 同通道）；路B Lynx 数据入口 hook
//   （运行时方法列表核对后才装）捕获 TemplateData/字典进房间池；路C 只读
//   hook 已发 NSURLSession 响应解析推荐列表 JSON 进池（不改/不新造请求、
//   不碰签名，限 URL 关键词/大小/串行队列）；路D 昵称唯一匹配；路E 可见卡
//   行列顺序与捕获批次顺序对应，须昵称或火焰热度至少一项交叉验证。
// 任一路通即显示；唯一性串卡拦截保留，认不准占位。
// 1.0.7：真机 1.0.6 全占位（房间=1 串卡拦截=6 请求=0）：收紧到卡子树后每卡仍
// 摸到同一共享 roomID，Lynx 数据不在普通视图 ivars 里以每卡独立形态存在。三路并行：
// (1) 仓库现成 DyyinPreviewPreviewRooms 对卡+子视图逐 owner 提取（只跟命名键
// model/data/room 等走，可能避开共享容器）；(2) 深挖共享结构时收集带昵称的房间
// 条目，用卡内主播名 label 文本交叉匹配，唯一匹配才认；(3) Lynx 类方法/ivar
// 探针摘要进诊断（只记名字不记数据）。三路结果仍过同轮唯一性拦截，绝不串卡。
// 1.0.6：修串卡。1.0.5 真机所有双列卡同数（7,587/01:43:45，请求=2 成功=2）：
// 深挖入口含父链 4 层且排在子视图之前，共享容器模型里的第一个 roomID 被每张卡
// 先到先得认领，缓存按 roomID 命中后全卡同数。本版：提取收紧到卡片自身子树+
// 自身 ivars，父链只允许与卡尺寸基本一致（宽高差 ≤8pt）的包裹层、遇大容器即停；
// 深挖中出现 ≥2 个不同 roomID 判歧义弃用；同轮扫描同一 roomID 被 ≥2 张卡认领
// 全部拦截显示占位、不入队。认不准宁可占位，绝不串卡。
// 1.0.5：房间请求队列+缓存补数据（William 给的片段原样实现）。
// 帮助评估：解决「胶囊挂上后人数/开播字段缺失」的补齐，不解决「胶囊挂不上」
// （1.0.3 尺寸命中 0 是挂载问题，1.0.4 扩到所有可见 UIView 后尚未真机回报）。
// 成立前提：能可靠提取 roomID（只认 roomID/roomId/room_id 显式键）且有可复用通道
// （原生 HTSLiveRoomAPI，与旧预览刷新同一条，见 DyyinLivePreview.m
// requestViewerCountForRoomID:）。DyyinGridInterval()=15.0 按「同 roomID
// 缓存新鲜期/最小重复间隔」解释：若作全局请求间隔，可见约 6 张卡串行填满约
// 90 秒太慢；作同房间间隔则并发 2 下 6 张卡约 3 批、数秒填满，且防重复刷同一房间。
// 1.0.4：扫描对象从 cell 扩到所有可见 UIView。
// 1.0.3 真机诊断：开关开、扫描 129 次、cell=27、尺寸命中=0、挂载=0。
// 模块与扫描都在跑，断点在尺寸命中：双列卡大概率不是 cell 本身，而是
// 整行/整页 cell 里嵌的普通 UIView（cell 宽=全屏宽，过不了 35%~55%），
// 或 cell 尺寸口径与卡面不一致。1.0.4 遍历窗口视图树找双列尺寸的 view
// 直接挂胶囊，父子同尺寸去重只挂最外层；诊断记录最大候选 view 类名+尺寸。
// 1.0.3：双列直播卡通用通道（无条件兜底版）。
// 1.0.2 真机无胶囊且诊断为空：诊断只在全部判断（类名/页面含 Live、模型字段、
// 火焰 label）通过后才写，任一被挡就既不挂也不留痕，无法区分没跑还是没命中。
// 1.0.3 原则：先证明活着，再谈精准。构造器直接启动（不依赖入口模块门控），
// 只按双列尺寸挂占位胶囊再深挖填数，每次扫描必写诊断（全 0 也写）。
// 旧通道（DyyinLivePreview）要求卡类名命中名单/规律、先提取到 roomID、
// 可见性稳定、胶囊尺寸 fits，任一不过整卡隐藏，真机双列推荐页一个都不显示。
// 本通道不依赖卡类名：定时扫描当前窗口里可见的 collection/table cell，
// 用尺寸+火焰数字 label+所在页面/模型字段判断直播卡，直接挂人数/时长胶囊；
// 数据取不到时显示占位，区分「没挂上」与「挂上了但没数据」。
#import "DyyinCore.h"
#import "DyyinLiveInfo.h"
#import "DyyinLiveFloatingButton.h"
#import "DyyinLiveAppearance.h"
#import "DyyinLivePreviewModel.h"
#import "DyyinLivePreviewSession.h"
#import "DyyinAppTarget.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinCrashDiary.h"
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

static char DyyinGridLabelKey;
static char DyyinGridFoundKey;
static char DyyinGridFoundAtKey;
static char DyyinGridIdentityKey;
static char DyyinGridLastGoodKey;
static const NSInteger DyyinGridCapsuleLabelTag = 20261224;
static const NSInteger DyyinGridCapsuleViewTag = 20261234;
static BOOL DyyinGridCollectIncomplete;
static void DyyinGridHideLabel(UIView *cell);
static BOOL DyyinGridIsHeatText(NSString *text);

// 1.0.34：清扫卡子树里的孤儿胶囊（关联对象丢失/候选 view 换层时旧胶囊
// 还挂在子树里，是重叠残影来源之一）。keep 为本轮唯一保留的胶囊，
// 传 nil 则全摘。胶囊是 host 直接子视图，BFS 浅层即可命中，预算封顶。
static void DyyinGridSweepCapsules(UIView *root, UIView *keep) {
    if (!root) return;
    NSMutableArray<UIView *> *walk = [NSMutableArray arrayWithObject:root];
    NSMutableArray<UIView *> *orphans = [NSMutableArray array];
    for (NSUInteger i = 0; i < walk.count && i < 200; i++) {
        UIView *view = walk[i];
        BOOL isCapsule = view != root &&
            (view.tag == DyyinGridCapsuleViewTag ||
             [view.accessibilityLabel isEqualToString:@"直播卡片实时人数与开播时长"]);
        if (isCapsule) {
            if (view != keep) [orphans addObject:view];
            continue;
        }
        if (walk.count < 400)
            [walk addObjectsFromArray:([view.subviews copy] ?: @[])];
    }
    for (UIView *orphan in orphans) [orphan removeFromSuperview];
}
static NSHashTable *DyyinGridLabeledCells;
static NSTimer *DyyinGridTimer;
static NSTimer *DyyinGridRefreshTimer;
static NSMutableSet<NSString *> *DyyinGridVisibleRooms;
static double DyyinGridLastDiagAt;
static BOOL DyyinGridScanScheduled;
// 诊断统计：每次扫描更新，设置页「卡片诊断」直接读 prefs 里的摘要串。
static unsigned long long DyyinGridScanCount;
static NSUInteger DyyinGridViewsSeen;
static NSUInteger DyyinGridCandidates;
static NSUInteger DyyinGridSizeHits;
static NSUInteger DyyinGridMounted;
static NSString *DyyinGridLastCellClass;
static NSString *DyyinGridLastCountKey;
static NSString *DyyinGridLastCountSource; // 1.0.37 人数字段来源诊断
static NSString *DyyinGridLastIMProbe; // 1.0.39 响应里实际出现的人数字段名
static long long DyyinGridDiagDisplayCount;
static double DyyinGridDiagCountAt;
static NSString *DyyinGridLastStartKey;
static NSUInteger DyyinGridDiagDistinctRooms;
static NSUInteger DyyinGridDiagBlockedCards;
static NSString *DyyinGridDiagRoomTail;
static NSUInteger DyyinGridDiagPRRooms;
static NSUInteger DyyinGridDiagPRUsed;
static NSUInteger DyyinGridDiagNickMatched;
static NSString *DyyinGridProbeDesc;
static NSString *DyyinGridProbeV2Desc;
static NSUInteger DyyinGridDiagCompRooms;
static NSUInteger DyyinGridDiagOrderMatched;
static NSString *DyyinGridDiagCardSample;
static NSString *DyyinGridDiagMatchDesc;
static NSUInteger DyyinGridDiagFalseMountBlocked;
static NSUInteger DyyinGridDiagSearchSkipped;
static NSUInteger DyyinGridDiagCrashIntercepted;
static NSString *DyyinGridProbeClass;
static NSString *DyyinGridLargestDesc;
static double DyyinGridLargestArea;
static double DyyinGridLargestAt;
static NSMutableArray *DyyinGridScanLargest;

// 总开关：默认开。键不存在（默认值尚未注册/旧配置无此键）按开处理，
// 避免构造器早于 DyyinRegisterDefaults 时 DyyinBool 读到 NO 把通道关死。
static BOOL DyyinGridEnabled(void) {
    id value = [DyyinPreferences() objectForKey:@"liveInfo.everyCard"];
    return value ? [value boolValue] : YES;
}


static NSString *DyyinGridNormalizeKey(NSString *key) {
    NSMutableString *out = [NSMutableString stringWithCapacity:key.length];
    for (NSUInteger i = 0; i < key.length; i++) {
        unichar c = [key characterAtIndex:i];
        if (c == '_') continue;
        if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
        [out appendFormat:@"%C", c];
    }
    return out;
}

static BOOL DyyinGridIsCountKey(NSString *normalized) {
    static NSSet *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // 1.0.40：恢复 stats 口径显示（IM 优先、stats 兜底）；
        // 不认 watch/audience/viewer 累计观看口径。
        keys = [NSSet setWithArray:@[@"usercount", @"onlinecount", @"onlinecountbyim",
                                     @"truevalue", @"realonlinecount",
                                     @"usercountstr", @"onlineusercount"]];
    });
    return [keys containsObject:normalized];
}

static BOOL DyyinGridIsStartKey(NSString *normalized) {
    static NSSet *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = [NSSet setWithArray:@[@"starttime", @"livestarttime", @"livestarttimestamp",
                                     @"starttimestamp", @"roomstarttime",
                                     @"begintime", @"livestart", @"openlivetime"]];
        // 1.0.9：深挖不认 create_time——普通帖子的发布时间会被当开播时间；
        // 房间条目/请求缓存里的 create_time 有 roomID 佐证，仍可作 start。
    });
    return [keys containsObject:normalized];
}

static BOOL DyyinGridIsRoomKey(NSString *normalized) {
    return [normalized isEqualToString:@"roomid"] || [normalized isEqualToString:@"roomidstr"];
}

// 数值解析：NSNumber / 纯数字串 / 带逗号 / 1.2万 / 1.2亿。失败返回 -1。
static double DyyinGridNumberValue(id value) {
    if ([value isKindOfClass:NSNumber.class]) {
        double number = [value doubleValue];
        return isfinite(number) ? number : -1;
    }
    if (![value isKindOfClass:NSString.class]) return -1;
    NSString *text = [(NSString *)value stringByReplacingOccurrencesOfString:@"," withString:@""];
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!text.length || text.length > 24) return -1;
    // 1.0.45：广场大卡热度封顶显示「10万+」，尾部 + 是封顶标记不是
    // 数值的一部分，先剥掉再认万/亿（10万+→100000、10+→10）。
    if ([text hasSuffix:@"+"]) text = [text substringToIndex:text.length - 1];
    if (!text.length) return -1;
    double multiplier = 1;
    if ([text hasSuffix:@"万"]) { multiplier = 10000; text = [text substringToIndex:text.length - 1]; }
    else if ([text hasSuffix:@"亿"]) { multiplier = 100000000; text = [text substringToIndex:text.length - 1]; }
    if (!text.length) return -1;
    NSScanner *scanner = [NSScanner scannerWithString:text];
    double number = 0;
    if (![scanner scanDouble:&number] || !scanner.isAtEnd || !isfinite(number)) return -1;
    return number * multiplier;
}

@interface DyyinGridFound : NSObject
@property(nonatomic) long long count;
@property(nonatomic) double start;
@property(nonatomic) BOOL hasRoom;
@property(nonatomic) BOOL roomAmbiguous;
@property(nonatomic, strong) NSMutableSet<NSString *> *roomIDsSeen;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic, copy) NSString *countKey;
@property(nonatomic, copy) NSString *countSource;
@property(nonatomic, copy) NSString *startKey;
@property(nonatomic, copy) NSString *modelClass;
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *roomEntries;
@property(nonatomic, strong) NSMutableArray<NSString *> *labelTexts;
@property(nonatomic, copy) NSString *prRoomID;
@property(nonatomic, copy) NSString *roomSource;
@property(nonatomic, copy) NSString *compRoomID;
@property(nonatomic, copy) NSString *itemKeyTail;
@property(nonatomic, strong) NSArray<NSString *> *itemKeyCandidates;
@property(nonatomic, strong) NSMutableArray<NSString *> *labelClasses;
@property(nonatomic) BOOL hasLiveClass;
@property(nonatomic) BOOL ownRoomEntry;
@property(nonatomic) BOOL countFromRoomEntry;
@property(nonatomic) BOOL startFromRoomEntry;
@end
@implementation DyyinGridFound
@end

// 1.0.37 人数字段优先级排名（越小越真）：IM真实在线 > online口径 >
// stats.userCountStr > user_count兜底。来源串含键名即可判。
static NSInteger DyyinGridCountRank(NSString *source) {
    if (!source.length) return 9;
    NSString *s = DyyinGridNormalizeKey(source);
    if ([s containsString:@"onlinecountbyim"] || [s containsString:@"truevalue"] ||
        [s containsString:@"realonlinecount"] || [s hasPrefix:@"im."]) return 1;
    if ([s containsString:@"onlinecount"] || [s containsString:@"onlineusercount"]) return 2;
    if ([s containsString:@"usercountstr"]) return 3;
    if ([s containsString:@"usercount"]) return 4;
    return 9;
}

static void DyyinGridConsider(DyyinGridFound *found, NSString *rawKey, id value, NSString *ownerClass) {
    NSString *key = DyyinGridNormalizeKey(rawKey);
    if (DyyinGridIsRoomKey(key)) {
        // 只认显式 room 键（roomID/roomId/room_id/roomIdStr），不取裸 id/idStr，
        // 避免把用户 id/aweme id 误当房间号发请求。纯数字且 >0 才算。
        NSNumber *number = DyyinPreviewOnlineCount(
            [value isKindOfClass:NSNumber.class] ? value :
            ([value isKindOfClass:NSString.class] ? value : nil));
        if (number.longLongValue > 0) {
            found.hasRoom = YES;
            if (!found.roomIDsSeen) found.roomIDsSeen = [NSMutableSet set];
            [found.roomIDsSeen addObject:number.stringValue];
            if (found.roomIDsSeen.count > 1) {
                // 同一卡子树里摸到多个房间（共享列表/数据源）：认不准，弃用。
                found.roomAmbiguous = YES;
                found.roomID = nil;
            } else if (!found.roomID) {
                found.roomID = number.stringValue;
            }
        }
        return;
    }
    if (DyyinGridIsCountKey(key)) {
        // 1.0.37：不再先到先得——更高优先级字段（IM真实在线）覆盖旧值；
        // user_count 先摸到也不能挡住后面摸到的 onlineCountByIM。
        if (found.count > 0 &&
            DyyinGridCountRank(rawKey) >= DyyinGridCountRank(found.countSource))
            return;
        double number = DyyinGridNumberValue(value);
        if (number > 0 && number < 1e10) {
            found.count = (long long)llround(number);
            found.countKey = rawKey;
            found.countSource = rawKey;
            if (!found.modelClass) found.modelClass = ownerClass;
        }
        return;
    }
    if (found.start <= 0 && DyyinGridIsStartKey(key)) {
        double start = DyyinLiveTimestamp(DyyinGridNumberValue(value));
        if (start > 0 && DyyinLiveElapsed(start, NSDate.date.timeIntervalSince1970) >= 0) {
            found.start = start;
            found.startKey = rawKey;
            if (!found.modelClass) found.modelClass = ownerClass;
        }
    }
}

// 1.0.17 安全取值：不用 KVC（valueForKey 会落到 ivar 直读/签名不符野读）。
// 只认无参+返回对象型（type encoding @ 开头）的方法，IMP 直调。
static id DyyinGridSafeGetter(id object, NSString *key) {
    if (!object || !key.length) return nil;
    SEL sel = NSSelectorFromString(key);
    Method m = class_getInstanceMethod([object class], sel);
    if (!m || method_getNumberOfArguments(m) != 2) return nil;
    char ret[64];
    method_getReturnType(m, ret, sizeof(ret));
    if (ret[0] != '@') return nil;
    IMP imp = method_getImplementation(m);
    if (!imp) return nil;
    @try { return ((id (*)(id, SEL))imp)(object, sel); }
    @catch (__unused NSException *e) { return nil; }
}

// 从 cell 出发深挖关联 model/dict：ivars + 字典键，限深限宽防卡、防循环。
static DyyinGridFound *DyyinGridSearchCell(UIView *cell) {
    DyyinGridFound *found = [DyyinGridFound new];
    NSMutableArray *queue = [NSMutableArray arrayWithObject:cell];
    NSMutableArray<NSNumber *> *depths = [NSMutableArray arrayWithObject:@0];
    // 入口集合：命中 view 本体 + 自身子树。父链只允许与卡尺寸基本一致的
    // 包裹层（宽高差 ≤8pt，用窗口坐标比）；一旦遇到更大的容器（整行 cell/
    // 列表容器，模型里装着全部房间）立即停，绝不摸共享容器——1.0.5 串卡根因
    // 正是父链 4 层无条件入队且排在子视图之前。
    NSMutableSet *entryPointers = [NSMutableSet setWithObject:
        [NSValue valueWithPointer:(__bridge void *)cell]];
    if (cell.window) {
        CGRect cardRect = [cell convertRect:cell.bounds toView:cell.window];
        UIView *ancestor = cell.superview;
        for (NSUInteger i = 0; ancestor && i < 4; i++, ancestor = ancestor.superview) {
            if ([ancestor isKindOfClass:UIScrollView.class] ||
                [ancestor isKindOfClass:UIWindow.class]) break;
            CGRect rect = [ancestor convertRect:ancestor.bounds toView:cell.window];
            if (fabs(rect.size.width - cardRect.size.width) > 8 ||
                fabs(rect.size.height - cardRect.size.height) > 8) break;
            [queue addObject:ancestor];
            [depths addObject:@1];
            [entryPointers addObject:[NSValue valueWithPointer:(__bridge void *)ancestor]];
        }
    }
    // 卡容器 view 常挂在 contentView 下、模型在容器 ivars 里：子视图一并入队。
    NSMutableArray *subviews = [NSMutableArray arrayWithArray:([cell.subviews copy] ?: @[])];
    for (NSUInteger i = 0; i < subviews.count && i < 80; i++) {
        UIView *subview = subviews[i];
        [queue addObject:subview];
        [depths addObject:@1];
        [subviews addObjectsFromArray:([subview.subviews copy] ?: @[])];
        if ([NSStringFromClass([subview class]) containsString:@"Live"])
            found.hasLiveClass = YES;
        // 1.0.7：收集卡内文本（主播名 label / LynxText 的 text），供昵称匹配。
        // 只存本卡文本用于比对，不进诊断、不落盘。
        @try {
            id text = nil;
            NSString *subName = NSStringFromClass([subview class]);
            if ([subview isKindOfClass:UILabel.class] ||
                [subName containsString:@"Text"])
                text = DyyinGridSafeGetter(subview, @"text");
            if ([text isKindOfClass:NSString.class] && [text length] &&
                [text length] <= 40) {
                if (!found.labelTexts) found.labelTexts = [NSMutableArray array];
                if (![found.labelTexts containsObject:text] && found.labelTexts.count < 24) {
                    [found.labelTexts addObject:text];
                    if (!found.labelClasses) found.labelClasses = [NSMutableArray array];
                    [found.labelClasses addObject:NSStringFromClass([subview class])];
                }
            }
        } @catch (__unused NSException *e) {}
    }
    NSMutableSet *visited = [NSMutableSet set];
    NSUInteger budget = 400;
    while (queue.count && budget > 0) {
        id object = queue.firstObject;
        NSUInteger depth = depths.firstObject.unsignedIntegerValue;
        [queue removeObjectAtIndex:0];
        [depths removeObjectAtIndex:0];
        if (!object || object == NSNull.null) continue;
        NSValue *pointer = [NSValue valueWithPointer:(__bridge void *)object];
        if ([visited containsObject:pointer]) continue;
        [visited addObject:pointer];
        budget--;
        // 不提前 break：要扫完预算内对象，才能发现多 roomID 歧义防串卡。

        if ([object isKindOfClass:NSDictionary.class]) {
            NSDictionary *dict = object;
            NSUInteger seen = 0;
            for (id rawKey in ([dict.allKeys copy] ?: @[])) {
                if (++seen > 80) break;
                if (![rawKey isKindOfClass:NSString.class]) continue;
                id value = dict[rawKey];
                DyyinGridConsider(found, rawKey, value, @"NSDictionary");
                if (depth < 5 && value && value != NSNull.null &&
                    ![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class] &&
                    ![value isKindOfClass:NSData.class]) {
                    [queue addObject:value];
                    [depths addObject:@(depth + 1)];
                }
            }
            // 1.0.7：字典同时带显式 roomID+昵称时记为房间条目，供昵称交叉匹配。
            // 共享列表里装全部房间时，靠卡内主播名认领自己那条。
            {
                NSString *entryRoom = nil;
                for (NSString *k in @[@"roomID", @"roomId", @"room_id", @"roomIdStr"]) {
                    NSNumber *n = DyyinPreviewOnlineCount(
                        [dict[k] isKindOfClass:NSNumber.class] || [dict[k] isKindOfClass:NSString.class]
                        ? dict[k] : nil);
                    if (n.longLongValue > 0) { entryRoom = n.stringValue; break; }
                }
                NSString *nick = nil;
                for (NSString *k in @[@"nickname", @"nickName", @"anchorName", @"userName", @"ownerName"]) {
                    if ([dict[k] isKindOfClass:NSString.class] && [dict[k] length]) { nick = dict[k]; break; }
                }
                if (!nick) {
                    id ownerObj = dict[@"owner"] ?: dict[@"anchor"] ?: dict[@"user"];
                    if ([ownerObj isKindOfClass:NSDictionary.class]) {
                        for (NSString *k in @[@"nickname", @"nickName", @"name"]) {
                            id v = [(NSDictionary *)ownerObj objectForKey:k];
                            if ([v isKindOfClass:NSString.class] && [v length]) {
                                nick = v; break;
                            }
                        }
                    }
                }
                if (entryRoom && nick) {
                    if (!found.roomEntries) found.roomEntries = [NSMutableArray array];
                    BOOL dup = NO;
                    for (NSDictionary *e in found.roomEntries)
                        if ([e[@"roomID"] isEqualToString:entryRoom]) { dup = YES; break; }
                    if (!dup && found.roomEntries.count < 64) {
                        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
                        entry[@"roomID"] = entryRoom;
                        entry[@"nick"] = nick;
                        // 1.0.40：条目人数 IM 优先、stats/user_count 兜底
                        // （含 stats 子字典）。
                        for (NSString *k in @[@"onlineCountByIM", @"online_count_by_im",
                                              @"trueValue", @"true_value",
                                              @"onlineCount", @"online_count",
                                              @"onlineUserCount", @"online_user_count",
                                              @"userCountStr", @"user_count_str",
                                              @"userCount", @"user_count"]) {
                            double c = DyyinGridNumberValue(dict[k]);
                            NSString *srcKey = k;
                            if (!(c > 0 && c < 1e10)) {
                                for (NSString *sk in @[@"stats", @"room_view_stats",
                                                       @"roomViewStats", @"im_info"]) {
                                    id sub = dict[sk];
                                    if (![sub isKindOfClass:NSDictionary.class]) continue;
                                    c = DyyinGridNumberValue([(NSDictionary *)sub objectForKey:k]);
                                    if (c > 0 && c < 1e10) {
                                        srcKey = [NSString stringWithFormat:@"%@.%@", sk, k];
                                        break;
                                    }
                                }
                            }
                            if (c > 0 && c < 1e10) {
                                entry[@"count"] = @((long long)llround(c));
                                entry[@"countSource"] = srcKey;
                                break;
                            }
                        }
                        for (NSString *k in @[@"start_time", @"startTime", @"create_time", @"createTime"]) {
                            double st = DyyinLiveTimestamp(DyyinGridNumberValue(dict[k]));
                            if (st > 0) { entry[@"start"] = @(st); break; }
                        }
                        [found.roomEntries addObject:entry];
                        found.ownRoomEntry = YES;
                    }
                }
            }
            continue;
        }
        if ([object isKindOfClass:NSArray.class]) {
            if (depth < 5) {
                NSUInteger seen = 0;
                for (id value in ([(NSArray *)object copy] ?: @[])) {
                    if (++seen > 40) break;
                    if (value && value != NSNull.null &&
                        ![value isKindOfClass:NSString.class] && ![value isKindOfClass:NSNumber.class]) {
                        [queue addObject:value];
                        [depths addObject:@(depth + 1)];
                    }
                }
            }
            continue;
        }
        // 自定义对象（cell 本体、卡容器 view、model）：读 object 型 ivars。
        // UIKit/Foundation 系统类不深挖（cell 本体除外，它是入口）。
        BOOL isEntry = [entryPointers containsObject:pointer];
        NSString *className = NSStringFromClass([object class]);
        if (!isEntry && ([className hasPrefix:@"NS"] || [className hasPrefix:@"UI"] ||
                         [className hasPrefix:@"CA"] || [className hasPrefix:@"_"]))
            continue;
        for (Class cls = [object class]; cls && cls != NSObject.class; cls = class_getSuperclass(cls)) {
            NSString *clsName = NSStringFromClass(cls);
            if ([clsName hasPrefix:@"NS"] || [clsName hasPrefix:@"UI"] || [clsName hasPrefix:@"CA"]) break;
            unsigned int ivarCount = 0;
            Ivar *ivars = class_copyIvarList(cls, &ivarCount);
            for (unsigned int i = 0; i < ivarCount && budget > 0; i++) {
                const char *type = ivar_getTypeEncoding(ivars[i]);
                if (!type || type[0] != '@') continue;
                id value = nil;
                @try { value = object_getIvar(object, ivars[i]); } @catch (__unused NSException *e) { value = nil; }
                if (!value || value == NSNull.null) continue;
                NSString *name = @(ivar_getName(ivars[i]) ?: "");
                if ([name hasPrefix:@"_"]) name = [name substringFromIndex:1];
                DyyinGridConsider(found, name, value, className);
                if (depth >= 5) continue;
                if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class] ||
                    [value isKindOfClass:NSData.class] || [value isKindOfClass:NSDate.class] ||
                    [value isKindOfClass:NSURL.class] || [value isKindOfClass:UIImage.class] ||
                    [value isKindOfClass:UIColor.class] || [value isKindOfClass:UIFont.class])
                    continue;
                // view 只从入口 cell 向下走一层找卡容器，避免扫整棵视图树。
                if ([value isKindOfClass:UIView.class] && depth >= 1) continue;
                if ([value isKindOfClass:UIViewController.class]) continue;
                [queue addObject:value];
                [depths addObject:@(depth + 1)];
            }
            if (ivars) free(ivars);
        }
    }
    return found;
}

static NSString *DyyinGridCountText(long long count) {
    if (count <= 0) return @"--";
    // 1.0.31：人数格式全部跟随 liveInfo.countFormat。
    if (count < 10000 || [DyyinString(@"liveInfo.countFormat") isEqual:@"exact"]) {
        NSNumberFormatter *formatter = [NSNumberFormatter new];
        formatter.numberStyle = NSNumberFormatterDecimalStyle;
        return [formatter stringFromNumber:@(count)] ?: @(count).stringValue;
    }
    double value = count / 10000.0;
    return [NSString stringWithFormat:value == floor(value) ? @"%.0f万" : @"%.1f万", value];
}

// 1.0.9 时长合理性：start 在未来或已播 >72 小时判无效（帖子发布时间等误认）。
static double DyyinGridValidStart(double start) {
    if (start <= 0) return 0;
    double elapsed = NSDate.date.timeIntervalSince1970 - start;
    return (elapsed >= 0 && elapsed <= 72 * 3600) ? start : 0;
}

static NSString *DyyinGridElapsedText(double start) {
    double elapsed = DyyinLiveElapsed(DyyinGridValidStart(start),
                                      NSDate.date.timeIntervalSince1970);
    if (elapsed < 0) return @"--";
    unsigned long long seconds = (unsigned long long)elapsed;
    return [NSString stringWithFormat:@"%02llu:%02llu:%02llu",
            seconds / 3600, (seconds / 60) % 60, seconds % 60];
}


// ---- 1.0.5 房间请求队列+缓存（William 片段原样，名字/参数不改）----
// 通道复用旧预览刷新的原生 HTSLiveRoomAPI（DyyinLivePreview.m
// requestViewerCountForRoomID: 同形态：initWithRoomID + fetchRoomInfoWithRoomID，
// 解析用 DyyinPreviewNetworkViewerCount/RoomStart，风控判据
// DyyinPreviewVerificationFailure）。不新造裸请求、不碰签名。
// DyyinGridInterval()=2.0 = 同 roomID 最小重复间隔（1.0.42 降频防限流）。
static NSMutableDictionary<NSString *, NSDictionary *> *DyyinGridRoomCache;
static NSMutableSet<NSString *> *DyyinGridRequestsInFlight;
static NSMutableArray<NSString *> *DyyinGridRequestQueue;

static const NSUInteger DyyinGridMaxConcurrentRequests = 3; // 1.0.42：并发8太密被限流，降到3错峰
// 1.0.43 AIMD 自适应：初始同房1秒、全局发起错峰0.15秒；成功连压
// （×0.92，下限0.7/0.1），失败立刻放宽（×1.5，上限4/1）。
static double DyyinGridAdaptiveIntervalValue = 1.0;
static double DyyinGridGlobalGapValue = 0.15;
static double DyyinGridNextStartAt;
static NSMutableDictionary<NSString *, NSNumber *> *DyyinGridExternalVisibleAt;
static double DyyinGridInterval(void) { return DyyinGridAdaptiveIntervalValue; }
NSString *const DyyinGridRoomUpdatedNotification = @"DyyinGridRoomUpdated";

static NSMutableDictionary<NSString *, id> *DyyinGridRoomAPIs;
static NSMutableDictionary<NSString *, NSNumber *> *DyyinGridRoomLastAttemptAt;
static double DyyinGridRequestsPausedUntil;
static NSString *DyyinGridLastRequestStatus;
static unsigned long long DyyinGridRequestTotal;
static unsigned long long DyyinGridRequestOK;
static unsigned long long DyyinGridRequestFailed;
// 1.0.23 itemKey 强制认领候选登记：失败记账 30 分钟不重试，诊断记尾号/结果。
static NSMutableSet<NSString *> *DyyinGridItemKeyClaimed;
static NSString *DyyinGridDiagItemKeyTail;
static NSString *DyyinGridDiagItemKeyResult;
static void DyyinGridPumpRequests(void);
static void DyyinGridEnqueueRoomRequest(NSString *roomID);
static void DyyinGridScheduleScan(void);

// 全部容器只在主线程访问（扫描、入队、完成回调都切主线程），懒初始化。
static void DyyinGridEnsureQueue(void) {
    if (!DyyinGridRoomCache) DyyinGridRoomCache = [NSMutableDictionary dictionary];
    if (!DyyinGridRequestsInFlight) DyyinGridRequestsInFlight = [NSMutableSet set];
    if (!DyyinGridRequestQueue) DyyinGridRequestQueue = [NSMutableArray array];
    if (!DyyinGridRoomAPIs) DyyinGridRoomAPIs = [NSMutableDictionary dictionary];
    if (!DyyinGridRoomLastAttemptAt) DyyinGridRoomLastAttemptAt = [NSMutableDictionary dictionary];
    if (!DyyinGridItemKeyClaimed) DyyinGridItemKeyClaimed = [NSMutableSet set];
    if (!DyyinGridVisibleRooms) DyyinGridVisibleRooms = [NSMutableSet set];
    if (!DyyinGridExternalVisibleAt) DyyinGridExternalVisibleAt = [NSMutableDictionary dictionary];
}

// 1.0.43：天窗等外部登记的可见房（预览每秒刷新续期，4秒过期），
// 与广场扫描登记的可见房同等对待，队列不丢弃、完成后续发。
static BOOL DyyinGridRoomVisible(NSString *roomID) {
    DyyinGridEnsureQueue();
    if ([DyyinGridVisibleRooms containsObject:roomID]) return YES;
    double at = [DyyinGridExternalVisibleAt[roomID] doubleValue];
    return at > 0 && NSDate.date.timeIntervalSince1970 - at < 4;
}
// 1.0.36 真实时：成功缓存只作显示兜底，绝不挡下一次请求（旧逻辑按完成
// 时间新鲜1秒+扫描1秒相位，实际约2秒才发一次）。是否到期只看上次请求
// 发起时间（start-to-start 2秒）；失败指数退避2/4/8/16/30秒，限流停发600秒保留。
static NSDictionary *DyyinGridFreshCacheEntry(NSString *roomID) {
    DyyinGridEnsureQueue();
    NSDictionary *entry = DyyinGridRoomCache[roomID];
    if (!entry) return nil;
    double failedUntil = [entry[@"failedUntil"] doubleValue];
    if (failedUntil > NSDate.date.timeIntervalSince1970) return entry;
    return nil;
}
static BOOL DyyinGridRoomDue(NSString *roomID) {
    DyyinGridEnsureQueue();
    if (NSDate.date.timeIntervalSince1970 < DyyinGridRequestsPausedUntil) return NO;
    if (DyyinGridFreshCacheEntry(roomID)) return NO; // 失败退避中
    double last = [DyyinGridRoomLastAttemptAt[roomID] doubleValue];
    return last <= 0 ||
        NSDate.date.timeIntervalSince1970 - last >= DyyinGridInterval();
}

static void DyyinGridFinishRoomRequestWithSource(NSString *roomID, NSNumber *count,
                                                 double start, NSString *countSource,
                                                 BOOL verificationFailure);
static void DyyinGridFinishRoomRequest(NSString *roomID, NSNumber *count, double start,
                                       BOOL verificationFailure) {
    DyyinGridFinishRoomRequestWithSource(roomID, count, start, nil, verificationFailure);
}

static void DyyinGridFinishRoomRequestWithSource(NSString *roomID, NSNumber *count,
                                                 double start, NSString *countSource,
                                                 BOOL verificationFailure) {
    DyyinGridEnsureQueue();
    [DyyinGridRequestsInFlight removeObject:roomID];
    [DyyinGridRoomAPIs removeObjectForKey:roomID];
    double now = NSDate.date.timeIntervalSince1970;
    if (count && (count.longLongValue <= 0 || count.longLongValue > 20000000))
        count = nil;
    BOOL itemKeyClaim = [DyyinGridItemKeyClaimed containsObject:roomID];
    if (verificationFailure) {
        DyyinGridAdaptiveIntervalValue = 4.0;
        DyyinGridGlobalGapValue = 1.0;
        // 与旧预览一致：风控/限流停发 600 秒，队列保留不轰炸。
        DyyinGridRequestsPausedUntil = now + 600;
        DyyinGridLastRequestStatus = @"限流停发";
        DyyinGridRequestFailed++;
        // 1.0.42：失败保留旧人数/开播，胶囊继续显示旧值不消失。
        NSMutableDictionary *keep = [NSMutableDictionary dictionaryWithDictionary:
            DyyinGridRoomCache[roomID] ?: @{}];
        keep[@"failed"] = @YES;
        keep[@"failedUntil"] = @(now + 600);
        if (!keep[@"at"]) keep[@"at"] = @(now);
        DyyinGridRoomCache[roomID] = keep;
        if (itemKeyClaim) DyyinGridDiagItemKeyResult = @"限流停发";
    } else if (count || start > 0) {
        DyyinGridAdaptiveIntervalValue = MAX(0.7, DyyinGridAdaptiveIntervalValue * 0.92);
        DyyinGridGlobalGapValue = MAX(0.1, DyyinGridGlobalGapValue * 0.92);
        DyyinGridRequestOK++;
        DyyinGridLastRequestStatus = @"成功";
        NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:
            DyyinGridRoomCache[roomID] ?: @{}];
        // 1.0.40：进房 IM 真数 5 秒内不被 stats 请求盖掉；本次响应
        // 没人数时保留旧值，胶囊不闪灭。
        BOOL keepIM = count && entry[@"count"] &&
            DyyinGridCountRank(entry[@"countSource"]) == 1 &&
            DyyinGridCountRank(countSource) > 1 &&
            now - [entry[@"at"] doubleValue] < 5;
        if (count && !keepIM) {
            entry[@"count"] = count;
            if (countSource.length) entry[@"countSource"] = countSource;
            entry[@"at"] = @(now);
        } else if (!entry[@"at"]) {
            entry[@"at"] = @(now);
        }
        if (start > 0) entry[@"start"] = @(start);
        [entry removeObjectForKey:@"failed"];
        [entry removeObjectForKey:@"failedUntil"];
        [entry removeObjectForKey:@"failCount"];
        DyyinGridRoomCache[roomID] = entry;
        if (itemKeyClaim) DyyinGridDiagItemKeyResult = @"成功";
    } else {
        DyyinGridAdaptiveIntervalValue = MIN(4.0, DyyinGridAdaptiveIntervalValue * 1.5);
        DyyinGridGlobalGapValue = MIN(1.0, DyyinGridGlobalGapValue * 1.5);
        DyyinGridRequestFailed++;
        DyyinGridLastRequestStatus = @"失败";
        // 1.0.42：失败保留旧人数/开播（旧逻辑整表覆盖，胶囊随之消失），
        // 指数退避 2/4/8/16/30 秒，避免限流时越刷越失败。
        NSMutableDictionary *keep = [NSMutableDictionary dictionaryWithDictionary:
            DyyinGridRoomCache[roomID] ?: @{}];
        NSUInteger fails = [keep[@"failCount"] unsignedIntegerValue] + 1;
        NSTimeInterval backoff = MIN(30.0, (NSTimeInterval)(1 << MIN(fails, (NSUInteger)5)));
        keep[@"failed"] = @YES;
        keep[@"failCount"] = @(fails);
        keep[@"failedUntil"] = @(now + backoff);
        if (!keep[@"at"]) keep[@"at"] = @(now);
        DyyinGridRoomCache[roomID] = keep;
        if (itemKeyClaim) DyyinGridDiagItemKeyResult =
            [NSString stringWithFormat:@"失败退避%.0f秒", backoff];
    }
    DyyinGridPumpRequests();
    DyyinGridScheduleScan();
    [NSNotificationCenter.defaultCenter
        postNotificationName:DyyinGridRoomUpdatedNotification object:nil
                    userInfo:@{@"roomID": roomID ?: @""}];
    // 到 start+自适应间隔再发下一请求；完成即通知立刻上屏最新值。
    double lastAttempt = [DyyinGridRoomLastAttemptAt[roomID] doubleValue];
    double delay = lastAttempt > 0
        ? MAX(.05, lastAttempt + DyyinGridInterval() -
                    NSDate.date.timeIntervalSince1970)
        : DyyinGridInterval();
    NSString *roomCopy = [roomID copy];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        DyyinGridEnsureQueue();
        if (DyyinGridRoomVisible(roomCopy) &&
            (DyyinGridEnabled() || DyyinGridExternalVisibleAt[roomCopy]))
            DyyinGridEnqueueRoomRequest(roomCopy);
    });
}

static void DyyinGridStartRoomRequest(NSString *roomID) {
    NSNumber *roomNumber = DyyinPreviewOnlineCount(roomID);
    Class apiClass = NSClassFromString(@"HTSLiveRoomAPI");
    if (roomNumber.longLongValue <= 0 || !DyyinLiveRoomAPIAvailable(apiClass)) {
        DyyinGridLastRequestStatus = @"通道不可用";
        DyyinGridFinishRoomRequest(roomID, nil, 0, NO);
        return;
    }
    id<DyyinNativeRoomAPI> api = [(id<DyyinNativeRoomAPI>)[apiClass alloc] initWithRoomID:roomNumber];
    if (!api) {
        DyyinGridFinishRoomRequest(roomID, nil, 0, NO);
        return;
    }
    DyyinGridRoomAPIs[roomID] = api;
    DyyinGridRequestTotal++;
    DyyinGridRoomLastAttemptAt[roomID] = @(NSDate.date.timeIntervalSince1970);
    // 6 秒超时与旧预览一致；超时按失败记账，迟到回调因 api 已换代被忽略。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (DyyinGridRoomAPIs[roomID] == api)
            DyyinGridFinishRoomRequest(roomID, nil, 0, NO);
    });
    [api fetchRoomInfoWithRoomID:roomNumber
                      completion:^(id room, __unused id serverTime, id error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (DyyinGridRoomAPIs[roomID] != api) return;
            if (DyyinPreviewVerificationFailure(error) || DyyinPreviewVerificationFailure(room)) {
                DyyinGridFinishRoomRequest(roomID, nil, 0, YES);
                return;
            }
            NSString *countSource = nil;
            NSString *imProbe = nil;
            // 1.0.40：IM 深挖优先、无 IM 回落 stats 口径（0.5 秒实时），
            // probe 记录响应实际人数字段名进诊断。
            NSNumber *count = error ? nil :
                DyyinPreviewNetworkLiveViewerCountWithSource(room, roomID, &countSource, &imProbe);
            if (imProbe.length) DyyinGridLastIMProbe = imProbe;
            if (count && countSource.length) DyyinGridLastCountSource = countSource;
            if (!count) DyyinGridLastCountSource = @"无人数";
            double start = error ? 0 :
                DyyinPreviewNetworkRoomStart(room, roomID, NSDate.date.timeIntervalSince1970);
            DyyinGridFinishRoomRequestWithSource(roomID, count, start, countSource, NO);
        });
    }];
}

static void DyyinGridPumpRequests(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinGridPumpRequests(); });
        return;
    }
    DyyinGridEnsureQueue();
    double now = NSDate.date.timeIntervalSince1970;
    if (now < DyyinGridRequestsPausedUntil) return;
    while (DyyinGridRequestsInFlight.count < DyyinGridMaxConcurrentRequests &&
           DyyinGridRequestQueue.count) {
        // 1.0.43 全局错峰：发起间隔自适应，防多房同刻爆发触发限流。
        if (now < DyyinGridNextStartAt) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                (int64_t)((DyyinGridNextStartAt - now + .01) * NSEC_PER_SEC)),
                dispatch_get_main_queue(), ^{ DyyinGridPumpRequests(); });
            return;
        }
        // 取第一个已过同房间 2 秒间隔的；全在间隔内则定时唤醒再 pump。
        NSString *next = nil;
        double earliestWait = DyyinGridInterval();
        for (NSString *roomID in DyyinGridRequestQueue) {
            double last = [DyyinGridRoomLastAttemptAt[roomID] doubleValue];
            double wait = last > 0 ? DyyinGridInterval() - (now - last) : 0;
            if (wait <= 0) { next = roomID; break; }
            earliestWait = MIN(earliestWait, wait);
        }
        if (!next) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                         (int64_t)((earliestWait + .02) * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ DyyinGridPumpRequests(); });
            return;
        }
        [DyyinGridRequestQueue removeObject:next];
        if ((DyyinGridVisibleRooms.count || DyyinGridExternalVisibleAt.count) &&
            !DyyinGridRoomVisible(next)) continue;
        if (!DyyinGridRoomDue(next)) continue;
        [DyyinGridRequestsInFlight addObject:next];
        DyyinGridNextStartAt = NSDate.date.timeIntervalSince1970 + DyyinGridGlobalGapValue;
        DyyinGridStartRoomRequest(next);
    }
}

static void DyyinGridEnqueueRoomRequest(NSString *roomID) {
    if (!roomID.length) return;
    DyyinGridEnsureQueue();
    if (!DyyinGridRoomDue(roomID)) return;

    if ([DyyinGridRequestsInFlight containsObject:roomID] ||
        [DyyinGridRequestQueue containsObject:roomID]) {
        return;
    }

    [DyyinGridRequestQueue addObject:roomID];
    DyyinGridPumpRequests();
}

static void DyyinGridRemoveLabel(UIView *cell) {
    UIView *label = objc_getAssociatedObject(cell, &DyyinGridLabelKey);
    [label removeFromSuperview];
    DyyinGridSweepCapsules(cell, nil);
    objc_setAssociatedObject(cell, &DyyinGridLabelKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &DyyinGridFoundKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &DyyinGridFoundAtKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &DyyinGridIdentityKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &DyyinGridLastGoodKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [DyyinGridLabeledCells removeObject:cell];
}

// 诊断必写：每次扫描都更新（节流到约 1 秒一次落盘），全 0 也写，
// 真机据此区分「模块没跑」（无诊断/时间不走）与「跑了没命中」（计数为 0）。
// 1.0.4 追加最大候选 view（类名+窗口坐标尺寸），下一轮能直接看到卡是什么类、多大。
// ---- 1.0.8 房间条目池：Lynx 数据入口/网络响应捕获的房间条目统一进池 ----
// 条目：roomID/nick/count/start/heat/at/batch/order/source。只存解析结果，
// 不存响应原文；昵称仅供本机匹配，不进诊断、不落盘。
static NSMutableArray<NSDictionary *> *DyyinGridPool;
static NSUInteger DyyinGridPoolBatch;
static NSUInteger DyyinGridCaptureNet;
static NSUInteger DyyinGridCaptureLynx;
static NSString *DyyinGridCaptureDesc;
static dispatch_queue_t DyyinGridCaptureQueue;
static NSUInteger DyyinGridNetTried;
static NSUInteger DyyinGridNetKeyword;
static NSUInteger DyyinGridNetParsed;
static NSUInteger DyyinGridNetNoRoom;
static NSUInteger DyyinGridPoolPeak;
static double DyyinGridLastCaptureAt;
static NSUInteger DyyinGridLastCaptureCount;
static NSString *DyyinGridBestDiag;
static NSString *DyyinGridNetShapeDesc;
static NSUInteger DyyinGridLynxHookInstalled;
static NSUInteger DyyinGridLynxTried;
static double DyyinGridScanDeadline;
static NSUInteger DyyinGridDiagCompCount;
static NSUInteger DyyinGridDiagCompPropsNonEmpty;
static NSString *DyyinGridDiagCompKeysDesc;
static NSString *DyyinGridDiagItemKeyDesc;
// 1.0.22 各路计数（后台解析线程写，__atomic 读）。
static NSUInteger DyyinGridModelTried;
static NSUInteger DyyinGridModelEntries;
static NSUInteger DyyinGridPageTried;
static NSUInteger DyyinGridPageEntries;
static NSUInteger DyyinGridEventTried;
static NSUInteger DyyinGridEventEntries;
static NSUInteger DyyinGridDiagItemKeyUsed;
static NSUInteger DyyinGridDiagOrderFallback;
static NSUInteger DyyinGridInitialTried;
static NSUInteger DyyinGridInitialEntries;
static NSUInteger DyyinGridParamsTried;
static NSUInteger DyyinGridParamsEntries;
static NSUInteger DyyinGridPlazaTried;
static NSUInteger DyyinGridPlazaEntries;
static NSUInteger DyyinGridIMHookInstalled; // 1.0.40 进房 IM 旁路
static NSUInteger DyyinGridIMTried;
static NSUInteger DyyinGridIMMatched;
static NSUInteger DyyinGridDiagItemKeyDistinct;
static NSString *DyyinGridDiagItemKeyTails;

static void DyyinGridWriteDiag(BOOL enabled) {
    double now = CACurrentMediaTime();
    if (now - DyyinGridLastDiagAt < .9) return;
    DyyinGridLastDiagAt = now;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = @"HH:mm:ss";
    NSString *diag = [NSString stringWithFormat:@"%@ 开关=%@ 扫描=%llu view=%lu 候选=%lu 尺寸命中=%lu 挂载=%lu 卡=%@ 人数键=%@ 开播键=%@ 大=%@",
                      [formatter stringFromDate:NSDate.date],
                      enabled ? @"开" : @"关",
                      DyyinGridScanCount,
                      (unsigned long)DyyinGridViewsSeen,
                      (unsigned long)DyyinGridCandidates,
                      (unsigned long)DyyinGridSizeHits,
                      (unsigned long)DyyinGridMounted,
                      DyyinGridLastCellClass ?: @"无",
                      DyyinGridLastCountKey ?: @"未找到",
                      DyyinGridLastStartKey ?: @"未找到",
                      DyyinGridLargestDesc ?: @"无"];
    DyyinGridEnsureQueue();
    diag = [diag stringByAppendingFormat:@" 请求=%llu 成功=%llu 失败=%llu 队列=%lu 在飞=%lu 状态=%@",
            DyyinGridRequestTotal, DyyinGridRequestOK, DyyinGridRequestFailed,
            (unsigned long)DyyinGridRequestQueue.count,
            (unsigned long)DyyinGridRequestsInFlight.count,
            NSDate.date.timeIntervalSince1970 < DyyinGridRequestsPausedUntil
                ? @"限流停发" : (DyyinGridLastRequestStatus ?: @"无")];
    diag = [diag stringByAppendingFormat:@" 房间=%lu 串卡拦截=%lu 尾号=%@",
            (unsigned long)DyyinGridDiagDistinctRooms,
            (unsigned long)DyyinGridDiagBlockedCards,
            DyyinGridDiagRoomTail ?: @"无"];
    diag = [diag stringByAppendingFormat:@" PR房=%lu PR用=%lu 昵配=%lu 探针=%@",
            (unsigned long)DyyinGridDiagPRRooms,
            (unsigned long)DyyinGridDiagPRUsed,
            (unsigned long)DyyinGridDiagNickMatched,
            DyyinGridProbeDesc ?: @"无"];
    diag = [diag stringByAppendingFormat:
            @" 组件房=%lu 顺序配=%lu 池=%lu 网捕=%lu Lynx捕=%lu 捕获=%@ 探针v2=%@",
            (unsigned long)DyyinGridDiagCompRooms,
            (unsigned long)DyyinGridDiagOrderMatched,
            (unsigned long)DyyinGridPool.count,
            (unsigned long)DyyinGridCaptureNet,
            (unsigned long)DyyinGridCaptureLynx,
            DyyinGridCaptureDesc ?: @"无",
            DyyinGridProbeV2Desc ?: @"无"];
    diag = [diag stringByAppendingFormat:@" 误挂拦截=%lu 网试=%lu 网词=%lu 网解析=%lu 网无房=%lu 网形=%@ Lynx钩=%lu Lynx试=%lu",
            (unsigned long)DyyinGridDiagFalseMountBlocked,
            (unsigned long)__atomic_load_n(&DyyinGridNetTried, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridNetKeyword, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridNetParsed, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridNetNoRoom, __ATOMIC_RELAXED),
            DyyinGridNetShapeDesc ?: @"无",
            (unsigned long)DyyinGridLynxHookInstalled,
            (unsigned long)__atomic_load_n(&DyyinGridLynxTried, __ATOMIC_RELAXED)];
    diag = [diag stringByAppendingFormat:@" 组件数=%lu props非空=%lu 键样本=[%@] itemKey数字段=[%@]",
            (unsigned long)DyyinGridDiagCompCount,
            (unsigned long)DyyinGridDiagCompPropsNonEmpty,
            DyyinGridDiagCompKeysDesc ?: @"无",
            DyyinGridDiagItemKeyDesc ?: @"无"];
    // 1.0.20 匹配诊断：池样本昵称前3（主播公开名，截断）/卡文本样本/最高匹配分。
    NSMutableArray<NSString *> *poolSample = [NSMutableArray array];
    for (NSDictionary *e in ([DyyinGridPool copy] ?: @[])) {
        NSString *t = e[@"nick"];
        if (![t isKindOfClass:NSString.class] || !t.length)
            t = [e[@"texts"] firstObject];
        if ([t isKindOfClass:NSString.class] && t.length) {
            if (t.length > 12) t = [t substringToIndex:12];
            [poolSample addObject:t];
            if (poolSample.count >= 3) break;
        }
    }
    diag = [diag stringByAppendingFormat:@" 池样本=[%@] 卡文本=[%@] 匹配=%@",
            [poolSample componentsJoinedByString:@"|"],
            DyyinGridDiagCardSample ?: @"无",
            DyyinGridDiagMatchDesc ?: @"无"];
    diag = [diag stringByAppendingFormat:
            @" 模型试=%lu 模型条=%lu 页试=%lu 页条=%lu 事件试=%lu 事件条=%lu itemKey用=%lu 顺序兜底=%lu",
            (unsigned long)__atomic_load_n(&DyyinGridModelTried, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridModelEntries, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridPageTried, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridPageEntries, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridEventTried, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridEventEntries, __ATOMIC_RELAXED),
            (unsigned long)DyyinGridDiagItemKeyUsed,
            (unsigned long)DyyinGridDiagOrderFallback];
    diag = [diag stringByAppendingFormat:@" 初始试=%lu 初始条=%lu 参数试=%lu 参数条=%lu",
            (unsigned long)__atomic_load_n(&DyyinGridInitialTried, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridInitialEntries, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridParamsTried, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridParamsEntries, __ATOMIC_RELAXED)];
    diag = [diag stringByAppendingFormat:
            @" 人数源=%@ IM探针=[%@] IM通道=已禁用钩%lu/试%lu/接%lu 间隔=%.2fs 错峰=%.2fs 天窗房=%lu 人数值=%lld 人数龄=%.1fs",
            DyyinGridLastCountSource ?: @"无",
            DyyinGridLastIMProbe ?: @"未请求",
            (unsigned long)__atomic_load_n(&DyyinGridIMHookInstalled, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridIMTried, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridIMMatched, __ATOMIC_RELAXED),
            DyyinGridInterval(), DyyinGridGlobalGapValue,
            (unsigned long)DyyinGridExternalVisibleAt.count,
            DyyinGridDiagDisplayCount,
            DyyinGridDiagCountAt > 0
                ? NSDate.date.timeIntervalSince1970 - DyyinGridDiagCountAt
                : -1];
    diag = [diag stringByAppendingFormat:@" 广场试=%lu 广场条=%lu",
            (unsigned long)__atomic_load_n(&DyyinGridPlazaTried, __ATOMIC_RELAXED),
            (unsigned long)__atomic_load_n(&DyyinGridPlazaEntries, __ATOMIC_RELAXED)];
    diag = [diag stringByAppendingFormat:@" 搜索跳过=%lu 崩溃拦截=%lu",
            (unsigned long)DyyinGridDiagSearchSkipped,
            (unsigned long)DyyinGridDiagCrashIntercepted];
    diag = [diag stringByAppendingFormat:@" itemKey候选distinct=%lu 候选尾号列表=[%@]",
            (unsigned long)DyyinGridDiagItemKeyDistinct,
            DyyinGridDiagItemKeyTails ?: @"无"];
    diag = [diag stringByAppendingFormat:@" itemKey候选尾号=%@ itemKey结果=%@",
            DyyinGridDiagItemKeyTail ?: @"无",
            DyyinGridDiagItemKeyResult ?: @"无"];
    // 1.0.21 历史最佳：池峰值/最近捕获随诊断走；候选0 的扫描（设置页）
    // 不覆盖上一轮有候选记录，只在其后附历史计数。
    NSString *lastCap = DyyinGridLastCaptureAt > 0
        ? [formatter stringFromDate:
           [NSDate dateWithTimeIntervalSince1970:DyyinGridLastCaptureAt]]
        : @"无";
    NSString *history = [NSString stringWithFormat:
        @" 历史[池峰=%lu 最近捕获=%@ 批条=%lu 网试=%lu 网解析=%lu 网无房=%lu]",
        (unsigned long)DyyinGridPoolPeak, lastCap,
        (unsigned long)DyyinGridLastCaptureCount,
        (unsigned long)__atomic_load_n(&DyyinGridNetTried, __ATOMIC_RELAXED),
        (unsigned long)__atomic_load_n(&DyyinGridNetParsed, __ATOMIC_RELAXED),
        (unsigned long)__atomic_load_n(&DyyinGridNetNoRoom, __ATOMIC_RELAXED)];
    if (DyyinGridCandidates > 0 || DyyinGridPool.count > 0)
        DyyinGridBestDiag = diag;
    NSString *out = (DyyinGridCandidates == 0 && DyyinGridBestDiag.length)
        ? [DyyinGridBestDiag stringByAppendingString:history]
        : [diag stringByAppendingString:history];
    [DyyinPreferences() setObject:out forKey:@"liveInfo.everyCardDiag"];
}


static id DyyinGridSafeValue(id object, NSString *key) {
    return DyyinGridSafeGetter(object, key);
}

// 1.0.20：条目保留全部文本字段（昵称/标题/主播名各键名变体），
// 卡上显示的可能是标题也可能是昵称，匹配时任一文本命中即可。
static NSArray<NSString *> *DyyinGridDictTexts(NSDictionary *dict) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSArray<NSString *> *keys = @[@"nickname", @"nickName", @"nick_name",
        @"anchorName", @"anchor_name", @"userName", @"user_name",
        @"ownerName", @"owner_name", @"displayName", @"display_name",
        @"title", @"liveTitle", @"live_title", @"roomTitle", @"room_title",
        @"name"];
    NSMutableArray<NSDictionary *> *dicts = [NSMutableArray arrayWithObject:dict];
    for (NSString *k in @[@"owner", @"anchor", @"user", @"author",
                           @"room_owner", @"owner_info", @"anchor_info"]) {
        id sub = dict[k];
        if ([sub isKindOfClass:NSDictionary.class]) [dicts addObject:sub];
    }
    for (NSDictionary *d in dicts) {
        for (NSString *k in keys) {
            id v = d[k];
            if (![v isKindOfClass:NSString.class]) continue;
            NSString *t = [(NSString *)v stringByTrimmingCharactersInSet:
                           NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (t.length < 2 || t.length > 64) continue;
            if (![out containsObject:t]) [out addObject:t];
            if (out.count >= 8) return out;
        }
    }
    return out;
}

static NSString *DyyinGridDictNick(NSDictionary *dict) {
    for (NSString *k in @[@"nickname", @"nickName", @"nick_name", @"anchorName",
                           @"anchor_name", @"userName", @"user_name",
                           @"ownerName", @"owner_name", @"displayName"]) {
        id v = dict[k];
        if ([v isKindOfClass:NSString.class] && [v length]) return v;
    }
    for (NSString *k in @[@"owner", @"anchor", @"user", @"author"]) {
        id sub = dict[k];
        if ([sub isKindOfClass:NSDictionary.class]) {
            for (NSString *nk in @[@"nickname", @"nickName", @"name"]) {
                id v = [(NSDictionary *)sub objectForKey:nk];
                if ([v isKindOfClass:NSString.class] && [v length]) return v;
            }
        }
    }
    return nil;
}

static double DyyinGridDictNumber(NSDictionary *dict, NSArray<NSString *> *keys) {
    for (NSString *k in keys) {
        double v = DyyinGridNumberValue(dict[k]);
        if (v > 0) return v;
    }
    id stats = dict[@"stats"];
    if ([stats isKindOfClass:NSDictionary.class]) {
        for (NSString *k in keys) {
            double v = DyyinGridNumberValue([(NSDictionary *)stats objectForKey:k]);
            if (v > 0) return v;
        }
    }
    return 0;
}

// 从一个字典尝试做房间条目：显式 room_id，或 room 子字典的 id/id_str。
static NSDictionary *DyyinGridEntryFromDict(NSDictionary *dict) {
    NSString *roomID = nil;
    NSDictionary *roomDict = nil;
    for (NSString *k in @[@"roomID", @"roomId", @"room_id", @"roomIdStr", @"room_id_str"]) {
        NSNumber *n = DyyinPreviewOnlineCount(
            [dict[k] isKindOfClass:NSNumber.class] || [dict[k] isKindOfClass:NSString.class]
            ? dict[k] : nil);
        if (n.longLongValue > 0) { roomID = n.stringValue; break; }
    }
    id roomObj = dict[@"room"] ?: dict[@"live_room"] ?: dict[@"room_info"]
        ?: dict[@"liveRoom"];
    if ([roomObj isKindOfClass:NSDictionary.class]) {
        roomDict = roomObj;
        if (!roomID) {
            for (NSString *k in @[@"id_str", @"idStr", @"room_id", @"id"]) {
                NSNumber *n = DyyinPreviewOnlineCount(
                    [roomDict[k] isKindOfClass:NSNumber.class] ||
                    [roomDict[k] isKindOfClass:NSString.class] ? roomDict[k] : nil);
                // room.id 须足够长才认，防把普通 id 当房间号。
                if (n.longLongValue > 100000000LL) { roomID = n.stringValue; break; }
            }
        }
    }
    if (!roomID) {
        // room 对象本体形态：顶层 id_str + 人数/开播/昵称佐证才认。
        NSNumber *n = DyyinPreviewOnlineCount(
            [dict[@"id_str"] isKindOfClass:NSNumber.class] ||
            [dict[@"id_str"] isKindOfClass:NSString.class] ? dict[@"id_str"] : nil);
        if (n.longLongValue > 100000000LL &&
            (dict[@"user_count"] || dict[@"create_time"] || dict[@"nickname"] ||
             dict[@"owner"] || dict[@"anchor"]))
            roomID = n.stringValue;
    }
    if (!roomID) return nil;
    NSDictionary *src = roomDict ?: dict;
    NSString *nick = DyyinGridDictNick(src) ?: DyyinGridDictNick(dict);
    // 1.0.40：池条目人数 IM 优先、stats/user_count 兜底（含 stats 子字典）。
    NSString *countSource = nil;
    double count = 0;
    for (NSString *k in @[@"onlineCountByIM", @"online_count_by_im",
                          @"trueValue", @"true_value",
                          @"onlineCount", @"online_count",
                          @"onlineUserCount", @"online_user_count",
                          @"userCountStr", @"user_count_str",
                          @"userCount", @"user_count"]) {
        count = DyyinGridDictNumber(src, @[k]);
        if (count > 0) { countSource = k; break; }
        if (src != dict) {
            count = DyyinGridDictNumber(dict, @[k]);
            if (count > 0) { countSource = k; break; }
        }
        for (NSDictionary *holder in (src != dict ? @[src, dict] : @[src])) {
            for (NSString *sk in @[@"stats", @"room_view_stats", @"roomViewStats", @"im_info"]) {
                id sub = holder[sk];
                if (![sub isKindOfClass:NSDictionary.class]) continue;
                count = DyyinGridDictNumber(sub, @[k]);
                if (count > 0) {
                    countSource = [NSString stringWithFormat:@"%@.%@", sk, k];
                    break;
                }
            }
            if (count > 0) break;
        }
        if (count > 0) break;
    }
    double start = 0;
    for (NSString *k in @[@"start_time", @"startTime", @"create_time", @"createTime",
                          @"live_start_time"]) {
        start = DyyinLiveTimestamp(DyyinGridNumberValue(src[k]));
        if (start > 0) break;
        start = DyyinLiveTimestamp(DyyinGridNumberValue(dict[k]));
        if (start > 0) break;
    }
    double heat = DyyinGridDictNumber(src, @[@"hot_value", @"hotValue", @"heat",
                                              @"popularity", @"hot", @"fire_value",
                                              @"heat_value", @"popularity_value",
                                              @"hot_score", @"fireValue"]);
    if (heat <= 0) heat = DyyinGridDictNumber(dict, @[@"hot_value", @"hotValue", @"heat",
                                                       @"popularity", @"heat_value",
                                                       @"popularity_value"]);
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (NSString *t in DyyinGridDictTexts(src))
        if (![texts containsObject:t]) [texts addObject:t];
    if (src != dict)
        for (NSString *t in DyyinGridDictTexts(dict))
            if (![texts containsObject:t] && texts.count < 8) [texts addObject:t];
    if (!nick && texts.count) nick = texts.firstObject;
    if (!nick && count <= 0 && start <= 0) return nil;
    NSMutableDictionary *entry = [NSMutableDictionary dictionary];
    entry[@"roomID"] = roomID;
    if (nick) entry[@"nick"] = nick;
    if (texts.count) entry[@"texts"] = [texts copy];
    if (count > 0 && count < 1e10) {
        entry[@"count"] = @((long long)llround(count));
        if (countSource) entry[@"countSource"] = countSource;
    }
    if (start > 0) entry[@"start"] = @(start);
    if (heat > 0 && heat < 1e10) entry[@"heat"] = @((long long)llround(heat));
    return entry;
}

// 1.0.22 响应模型浅读：模型对象只读 @ 型 ivar 拼浅字典。跳系统/渲染类
// （NS/UI/CA/Lynx/下划线前缀），深度≤4、visited 防循环、预算硬限。
// 只读不改，不 KVC、不调未知方法。
static BOOL DyyinGridIsModelObject(id object) {
    if (!object || object == NSNull.null) return NO;
    if ([object isKindOfClass:NSDictionary.class] ||
        [object isKindOfClass:NSArray.class] ||
        [object isKindOfClass:NSString.class] ||
        [object isKindOfClass:NSNumber.class] ||
        [object isKindOfClass:NSData.class] ||
        [object isKindOfClass:NSDate.class] ||
        [object isKindOfClass:NSURL.class]) return NO;
    NSString *name = NSStringFromClass([object class]);
    return ![name hasPrefix:@"NS"] && ![name hasPrefix:@"UI"] &&
           ![name hasPrefix:@"CA"] && ![name hasPrefix:@"Lynx"] &&
           ![name hasPrefix:@"_"] && ![name containsString:@"Lynx"];
}
static id DyyinGridModelShallow(id object, NSUInteger depth,
                                NSMutableSet *visited, NSUInteger *budget) {
    if (!object || *budget == 0 || depth > 4) return nil;
    if ([object isKindOfClass:NSString.class] ||
        [object isKindOfClass:NSNumber.class]) return object;
    if ([object isKindOfClass:NSArray.class]) {
        NSMutableArray *out = [NSMutableArray array];
        NSUInteger seen = 0;
        for (id v in ([(NSArray *)object copy] ?: @[])) {
            if (++seen > 80 || *budget == 0) break;
            id c = DyyinGridModelShallow(v, depth + 1, visited, budget);
            if (c) [out addObject:c];
        }
        return out.count ? out : nil;
    }
    if ([object isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        NSUInteger seen = 0;
        for (id k in ([[(NSDictionary *)object allKeys] copy] ?: @[])) {
            if (++seen > 90 || *budget == 0) break;
            if (![k isKindOfClass:NSString.class]) continue;
            id c = DyyinGridModelShallow([(NSDictionary *)object objectForKey:k],
                                         depth + 1, visited, budget);
            if (c) out[k] = c;
        }
        return out.count ? out : nil;
    }
    if (!DyyinGridIsModelObject(object)) return nil;
    NSValue *ptr = [NSValue valueWithPointer:(__bridge void *)object];
    if ([visited containsObject:ptr]) return nil;
    [visited addObject:ptr];
    (*budget)--;
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (Class cls = [object class]; cls && cls != NSObject.class;
         cls = class_getSuperclass(cls)) {
        NSString *clsName = NSStringFromClass(cls);
        if ([clsName hasPrefix:@"NS"] || [clsName hasPrefix:@"UI"] ||
            [clsName hasPrefix:@"CA"] || [clsName containsString:@"Lynx"]) break;
        unsigned int ivarCount = 0;
        Ivar *ivars = class_copyIvarList(cls, &ivarCount);
        for (unsigned int i = 0; i < ivarCount && *budget > 0; i++) {
            const char *type = ivar_getTypeEncoding(ivars[i]);
            if (!type || type[0] != '@') continue;
            id value = nil;
            @try { value = object_getIvar(object, ivars[i]); }
            @catch (__unused NSException *e) { value = nil; }
            if (!value || value == NSNull.null) continue;
            NSString *name = @(ivar_getName(ivars[i]) ?: "");
            if ([name hasPrefix:@"_"]) name = [name substringFromIndex:1];
            if (!name.length || out[name]) continue;
            id c = DyyinGridModelShallow(value, depth + 1, visited, budget);
            if (c) out[name] = c;
        }
        if (ivars) free(ivars);
    }
    return out.count ? out : nil;
}

// 递归收集房间条目（限深限预算），保持出现顺序供顺序兜底。
static void DyyinGridCollectEntries(id object, NSMutableArray *out,
                                    NSUInteger depth, NSUInteger *budget) {
    if (!object || *budget == 0 || depth > 8 || out.count >= 120) return;
    (*budget)--;
    if ([object isKindOfClass:NSDictionary.class]) {
        NSDictionary *dict = object;
        NSDictionary *entry = DyyinGridEntryFromDict(dict);
        if (entry) {
            BOOL dup = NO;
            for (NSDictionary *e in out)
                if ([e[@"roomID"] isEqualToString:entry[@"roomID"]]) { dup = YES; break; }
            if (!dup) [out addObject:entry];
        }
        NSUInteger seen = 0;
        for (id key in ([dict.allKeys copy] ?: @[])) {
            if (++seen > 90 || *budget == 0) break;
            id value = dict[key];
            if ([value isKindOfClass:NSDictionary.class] ||
                [value isKindOfClass:NSArray.class])
                DyyinGridCollectEntries(value, out, depth + 1, budget);
            else if (depth <= 4 && DyyinGridIsModelObject(value)) {
                __atomic_add_fetch(&DyyinGridModelTried, 1, __ATOMIC_RELAXED);
                NSUInteger mb = 800;
                id shallow = DyyinGridModelShallow(value, 0,
                                                   [NSMutableSet set], &mb);
                if (shallow)
                    DyyinGridCollectEntries(shallow, out, depth + 1, budget);
            }
        }
    } else if ([object isKindOfClass:NSArray.class]) {
        NSUInteger seen = 0;
        for (id value in ([(NSArray *)object copy] ?: @[])) {
            if (++seen > 80 || *budget == 0) break;
            if ([value isKindOfClass:NSDictionary.class] ||
                [value isKindOfClass:NSArray.class])
                DyyinGridCollectEntries(value, out, depth + 1, budget);
            else if (depth <= 4 && DyyinGridIsModelObject(value)) {
                __atomic_add_fetch(&DyyinGridModelTried, 1, __ATOMIC_RELAXED);
                NSUInteger mb = 800;
                id shallow = DyyinGridModelShallow(value, 0,
                                                   [NSMutableSet set], &mb);
                if (shallow)
                    DyyinGridCollectEntries(shallow, out, depth + 1, budget);
            }
        }
    }
}

static void DyyinGridPoolAdd(NSArray<NSDictionary *> *entries, NSString *source) {
    if (!entries.count) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!DyyinGridPool) DyyinGridPool = [NSMutableArray array];
        DyyinGridPoolBatch++;
        double now = NSDate.date.timeIntervalSince1970;
        NSUInteger order = 0;
        for (NSDictionary *entry in entries) {
            NSMutableDictionary *item = [entry mutableCopy];
            item[@"at"] = @(now);
            item[@"batch"] = @(DyyinGridPoolBatch);
            item[@"order"] = @(order++);
            item[@"source"] = source;
            for (NSUInteger i = 0; i < DyyinGridPool.count; i++) {
                if ([DyyinGridPool[i][@"roomID"] isEqualToString:item[@"roomID"]]) {
                    [DyyinGridPool removeObjectAtIndex:i];
                    break;
                }
            }
            [DyyinGridPool addObject:item];
        }
        for (NSInteger i = (NSInteger)DyyinGridPool.count - 1; i >= 0; i--)
            if (now - [DyyinGridPool[(NSUInteger)i][@"at"] doubleValue] > 1800)
                [DyyinGridPool removeObjectAtIndex:(NSUInteger)i];
        while (DyyinGridPool.count > 200) [DyyinGridPool removeObjectAtIndex:0];
        if ([source isEqualToString:@"网络"]) DyyinGridCaptureNet++;
        else if ([source isEqualToString:@"页数据"])
            __atomic_add_fetch(&DyyinGridPageEntries, entries.count, __ATOMIC_RELAXED);
        else if ([source isEqualToString:@"事件"])
            __atomic_add_fetch(&DyyinGridEventEntries, entries.count, __ATOMIC_RELAXED);
        else if ([source isEqualToString:@"初始数据"])
            __atomic_add_fetch(&DyyinGridInitialEntries, entries.count, __ATOMIC_RELAXED);
        else if ([source isEqualToString:@"参数"])
            __atomic_add_fetch(&DyyinGridParamsEntries, entries.count, __ATOMIC_RELAXED);
        else if ([source isEqualToString:@"广场"])
            __atomic_add_fetch(&DyyinGridPlazaEntries, entries.count, __ATOMIC_RELAXED);
        else DyyinGridCaptureLynx++;
        if (DyyinGridPool.count > DyyinGridPoolPeak)
            DyyinGridPoolPeak = DyyinGridPool.count;
        DyyinGridLastCaptureAt = now;
        DyyinGridLastCaptureCount = entries.count;
        DyyinGridCaptureDesc = [NSString stringWithFormat:@"%@批%lu条%lu",
                                source, (unsigned long)DyyinGridPoolBatch,
                                (unsigned long)entries.count];
        DyyinGridScheduleScan();
    });
}

// 捕获对象（字典/TemplateData/JSON 串）摘要+解析进池。只记顶层键名与条数。
static void DyyinGridCaptureObject(id object, NSString *source) {
    if (!object) return;
    if (!DyyinGridCaptureQueue)
        DyyinGridCaptureQueue = dispatch_queue_create("dyyin.grid.capture",
                                                     DISPATCH_QUEUE_SERIAL);
    id snapshot = object;
    dispatch_async(DyyinGridCaptureQueue, ^{
        @try {
            id root = snapshot;
            if (![root isKindOfClass:NSDictionary.class] &&
                ![root isKindOfClass:NSArray.class] &&
                ![root isKindOfClass:NSString.class] &&
                [NSStringFromClass([root class]) containsString:@"TemplateData"])
                root = DyyinGridSafeValue(root, @"dictionary");
            if ([root isKindOfClass:NSString.class]) {
                if ([root length] > 2097152) return;
                root = [NSJSONSerialization JSONObjectWithData:
                        [root dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            }
            if (![root isKindOfClass:NSDictionary.class] &&
                ![root isKindOfClass:NSArray.class]) {
                if (!DyyinGridIsModelObject(root)) return;
                __atomic_add_fetch(&DyyinGridModelTried, 1, __ATOMIC_RELAXED);
                NSUInteger mb = 2000;
                root = DyyinGridModelShallow(root, 0, [NSMutableSet set], &mb);
                if (!root) return;
            }
            NSMutableArray *entries = [NSMutableArray array];
            NSUInteger budget = 4000;
            DyyinGridCollectEntries(root, entries, 0, &budget);
            // 收显式房间号条目：有昵称/文本供文本匹配，有热度/人数供
            // 顺序+热度兜底（1.0.22 放宽，不再只收带昵称的）。
            NSMutableArray *kept = [NSMutableArray array];
            for (NSDictionary *entry in entries)
                if ([entry[@"nick"] length] >= 2 || [entry[@"texts"] count] ||
                    [entry[@"heat"] longLongValue] > 0 ||
                    [entry[@"count"] longLongValue] > 0)
                    [kept addObject:entry];
            if (kept.count) DyyinGridPoolAdd(kept, source);
        } @catch (__unused NSException *e) {}
    });
}

// 路A：Lynx 组件 props 直取。卡/子视图的 holdingUI/ui 组件树，
// dataset/lynxProps 字典 + children（观众榜 LABindingForComponent 同通道）。
static void DyyinGridResolveByComponent(UIView *cell, DyyinGridFound *found) {
    NSMutableArray *views = [NSMutableArray arrayWithObject:cell];
    NSMutableArray *walk = [NSMutableArray arrayWithArray:([cell.subviews copy] ?: @[])];
    for (NSUInteger i = 0; i < walk.count && views.count < 40; i++) {
        UIView *sub = walk[i];
        [views addObject:sub];
        [walk addObjectsFromArray:([sub.subviews copy] ?: @[])];
    }
    NSMutableSet<NSString *> *roomIDs = [NSMutableSet set];
    NSDictionary *onlyEntry = nil;
    NSUInteger budget = 160;
    NSMutableSet *visited = [NSMutableSet set];
    // 1.0.19 诊断与 itemKey 候选收集（只记键名/数字段长度，roomID 尾4位）。
    NSUInteger compCount = 0, propsNonEmpty = 0;
    NSMutableArray<NSString *> *keySample = [NSMutableArray array];
    NSMutableSet<NSString *> *digitSegLens = [NSMutableSet set];
    NSMutableDictionary<NSString *, NSNumber *> *itemKeyCandidates = [NSMutableDictionary dictionary];
    for (UIView *view in views) {
        // wrapper 本体 itemKey 一并看（观众榜 LABindingForWrapper 同法）。
        NSMutableArray<NSDictionary *> *roots = [NSMutableArray array];
        id viewItemKey = DyyinGridSafeValue(view, @"itemKey");
        if ([viewItemKey isKindOfClass:NSString.class])
            [roots addObject:@{@"ik": viewItemKey,
                                @"pri": view == cell ? @3 : @2}];
        for (NSString *key in @[@"holdingUI", @"ui"]) {
            id component = DyyinGridSafeValue(view, key);
            if (!component || [component isKindOfClass:UIView.class]) continue;
            NSMutableArray *pending = [NSMutableArray arrayWithObject:component];
            NSMutableArray<NSNumber *> *depths = [NSMutableArray arrayWithObject:@0];
            while (pending.count && budget > 0) {
                id item = pending.lastObject;
                NSUInteger depth = depths.lastObject.unsignedIntegerValue;
                [pending removeLastObject];
                [depths removeLastObject];
                NSValue *ptr = [NSValue valueWithPointer:(__bridge void *)item];
                if ([visited containsObject:ptr]) continue;
                [visited addObject:ptr];
                budget--;
                compCount++;
                id itemKey = DyyinGridSafeValue(item, @"itemKey");
                if ([itemKey isKindOfClass:NSString.class]) {
                    [roots addObject:@{@"ik": itemKey, @"pri": @1}];
                    if ([itemKey length] > 4 && !found.itemKeyTail)
                        found.itemKeyTail = [itemKey substringFromIndex:[itemKey length] - 4];
                }
                for (NSString *pk in @[@"dataset", @"lynxProps"]) {
                    id props = DyyinGridSafeValue(item, pk);
                    if ([props isKindOfClass:NSString.class] &&
                        [props length] && [props length] <= 262144)
                        props = [NSJSONSerialization JSONObjectWithData:
                                 [props dataUsingEncoding:NSUTF8StringEncoding]
                                 options:0 error:NULL];
                    if (![props isKindOfClass:NSDictionary.class] &&
                        ![props isKindOfClass:NSArray.class]) continue;
                    if ([props isKindOfClass:NSDictionary.class]) {
                        NSDictionary *pd = props;
                        if (pd.count) {
                            propsNonEmpty++;
                            for (id k in ([pd.allKeys copy] ?: @[]))
                                if ([k isKindOfClass:NSString.class] &&
                                    ![keySample containsObject:k] &&
                                    keySample.count < 8)
                                    [keySample addObject:k];
                        }
                    } else if ([(NSArray *)props count]) propsNonEmpty++;
                    NSMutableArray *entries = [NSMutableArray array];
                    NSUInteger b = 600;
                    DyyinGridCollectEntries(props, entries, 0, &b);
                    for (NSDictionary *e in entries) {
                        [roomIDs addObject:e[@"roomID"]];
                        onlyEntry = e;
                        if (!found.roomEntries) found.roomEntries = [NSMutableArray array];
                        BOOL dup = NO;
                        for (NSDictionary *old in found.roomEntries)
                            if ([old[@"roomID"] isEqualToString:e[@"roomID"]]) { dup = YES; break; }
                        if (!dup && found.roomEntries.count < 64) {
                            [found.roomEntries addObject:e];
                            found.ownRoomEntry = YES;
                        }
                    }
                }
                if (depth >= 6) continue;
                id children = DyyinGridSafeValue(item, @"children");
                if ([children isKindOfClass:NSArray.class]) {
                    NSUInteger n = 0;
                    for (id child in ([(NSArray *)children copy] ?: @[])) {
                        if (++n > 40) break;
                        if (child && child != NSNull.null) {
                            [pending addObject:child];
                            [depths addObject:@(depth + 1)];
                        }
                    }
                }
            }
        }
        // itemKey 数字段扫描：唯一 17~20 位纯数字段才作候选。
        for (NSDictionary *root in roots) {
            NSString *ik = root[@"ik"];
            NSInteger pri = [root[@"pri"] integerValue];
            NSUInteger runStart = NSNotFound;
            for (NSUInteger i = 0; i <= ik.length; i++) {
                BOOL digit = i < ik.length &&
                    [ik characterAtIndex:i] >= '0' && [ik characterAtIndex:i] <= '9';
                if (digit && runStart == NSNotFound) runStart = i;
                if (!digit && runStart != NSNotFound) {
                    NSUInteger len = i - runStart;
                    if (len >= 4)
                        [digitSegLens addObject:[NSString stringWithFormat:@"%lu",
                                                 (unsigned long)len]];
                    if (len >= 17 && len <= 20) {
                        NSString *seg = [ik substringWithRange:
                                         NSMakeRange(runStart, len)];
                        NSInteger score = [itemKeyCandidates[seg] integerValue];
                        itemKeyCandidates[seg] = @(score + pri);
                    }
                    runStart = NSNotFound;
                }
            }
        }
    }
    if (compCount) {
        DyyinGridDiagCompCount = compCount;
        DyyinGridDiagCompPropsNonEmpty = propsNonEmpty;
        DyyinGridDiagCompKeysDesc = [keySample componentsJoinedByString:@","];
        NSArray *lens = [digitSegLens.allObjects sortedArrayUsingSelector:
                         @selector(compare:)];
        DyyinGridDiagItemKeyDesc = [lens componentsJoinedByString:@","];
    }
    if (roomIDs.count == 1 && onlyEntry) {
        found.compRoomID = onlyEntry[@"roomID"];
        if (!found.roomID || found.roomAmbiguous) {
            found.roomID = found.compRoomID;
            found.roomAmbiguous = NO;
            found.roomSource = @"Lynx组件";
            if (onlyEntry[@"count"]) {
                found.count = [onlyEntry[@"count"] longLongValue];
                found.countFromRoomEntry = YES;
                found.countSource = onlyEntry[@"countSource"];
            }
            if (onlyEntry[@"start"]) {
                found.start = [onlyEntry[@"start"] doubleValue];
                found.startFromRoomEntry = YES;
            }
        }
    } else if (itemKeyCandidates.count) {
        // 1.0.26：不再要求无 roomID——深挖摸到的多是共享段（全卡同一
        // roomID 串卡拦截），每卡自身 itemKey 候选强制覆盖认领。仅组件
        // props 唯一房间条目（上一分支）优先于 itemKey。
        // 1.0.23 itemKey 强制认领：最长纯数字段（17~20 位）直接作
        // roomID 候选入队请求验证，不再因多候选歧义放弃。同长度按
        // 来源优先级（卡本体>子视图>组件）累计分选，仍平局按字典序
        // 定选，保证每卡必选一个。请求成功且人数/开播合理才显示，
        // 失败记账 30 分钟不重试该候选；同轮多卡同候选串卡拦截。
        NSString *candidate = nil;
        for (NSString *c in itemKeyCandidates) {
            if (!candidate || c.length > candidate.length ||
                (c.length == candidate.length &&
                 ([itemKeyCandidates[c] integerValue] >
                      [itemKeyCandidates[candidate] integerValue] ||
                  ([itemKeyCandidates[c] integerValue] ==
                       [itemKeyCandidates[candidate] integerValue] &&
                   [c compare:candidate] == NSOrderedAscending))))
                candidate = c;
        }
        if (!candidate) return;
        // 候选按长度/来源分排序留档：同轮多卡同候选（共享段）时扫描层
        // 逐卡退到各自次选候选，按位置归属，不整卡共享一段。
        found.itemKeyCandidates = [itemKeyCandidates.allKeys
            sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
                if (a.length != b.length) return a.length > b.length
                    ? NSOrderedAscending : NSOrderedDescending;
                NSInteger sa = [itemKeyCandidates[a] integerValue];
                NSInteger sb = [itemKeyCandidates[b] integerValue];
                if (sa != sb) return sa > sb
                    ? NSOrderedAscending : NSOrderedDescending;
                return [a compare:b];
            }];
        found.count = 0; found.start = 0; found.countSource = nil;
        found.countFromRoomEntry = NO; found.startFromRoomEntry = NO;
        DyyinGridEnsureQueue();
        [DyyinGridItemKeyClaimed addObject:candidate];
        if (candidate.length > 4)
            DyyinGridDiagItemKeyTail =
                [candidate substringFromIndex:candidate.length - 4];
        if (!DyyinGridDiagItemKeyResult)
            DyyinGridDiagItemKeyResult = @"待请求";
        found.compRoomID = candidate;
        found.roomID = found.compRoomID;
        found.roomAmbiguous = NO;
        found.roomSource = @"itemKey候选";
    }
}

// 1.0.22 页数据 + 1.0.25 页面初始数据：祖先 LynxView 的
// getCurrentData/getTemplateData、bdxContext.initialData（Spark
// DyyinSpark.m:596-597 实证）、hybridView{initialData,globalProps,
// sourceData}（SuperLuckyNative SLNEntryPayload 实证）、
// uiOwner.rootUI 整树 dataset/lynxProps（SuperLuckyOfficial 实证）。
// 全部签名核对 IMP 直调，只读旁路，解析进现有房间池；6 秒节流，
// 只在火焰形态卡深挖时触发（门控先行）。
static void DyyinGridCaptureInitial(id data) {
    if (!data) return;
    id snapshot = ([data isKindOfClass:NSDictionary.class] ||
                   [data isKindOfClass:NSArray.class]) ? [data copy] : data;
    DyyinGridCaptureObject(snapshot, @"初始数据");
}
static void DyyinGridResolveByPageData(UIView *cell) {
    static double lastPageAt;
    double now = CACurrentMediaTime();
    if (now - lastPageAt < 6) return;
    UIView *ancestor = cell.superview;
    for (NSUInteger i = 0; ancestor && i < 12; i++, ancestor = ancestor.superview) {
        if (![NSStringFromClass([ancestor class]) containsString:@"Lynx"]) continue;
        lastPageAt = now;
        __atomic_add_fetch(&DyyinGridPageTried, 1, __ATOMIC_RELAXED);
        __atomic_add_fetch(&DyyinGridInitialTried, 1, __ATOMIC_RELAXED);
        @try {
            id current = DyyinGridSafeValue(ancestor, @"getCurrentData");
            if (current) DyyinGridCaptureObject(current, @"页数据");
            id templateData = DyyinGridSafeValue(ancestor, @"getTemplateData");
            id dict = templateData
                ? DyyinGridSafeValue(templateData, @"dictionary") : nil;
            if (dict && dict != current)
                DyyinGridCaptureObject(dict, @"页数据");
            // bdxContext.initialData：多条实证路径逐个试，签名核对。
            NSMutableArray *contexts = [NSMutableArray array];
            id direct = DyyinGridSafeValue(ancestor, @"bdxContext");
            if (direct) [contexts addObject:direct];
            for (NSString *mid in @[@"context", @"hunterContext", @"viewModel"]) {
                id holder = DyyinGridSafeValue(ancestor, mid);
                id ctx = holder ? DyyinGridSafeValue(holder, @"bdxContext") : nil;
                if (ctx && ![contexts containsObject:ctx]) [contexts addObject:ctx];
                id vmCtx = holder ? DyyinGridSafeValue(
                    DyyinGridSafeValue(holder, @"context"), @"bdxContext") : nil;
                if (vmCtx && ![contexts containsObject:vmCtx])
                    [contexts addObject:vmCtx];
            }
            for (id ctx in ([contexts copy] ?: @[]))
                DyyinGridCaptureInitial(DyyinGridSafeValue(ctx, @"initialData"));
            // 祖先链 hybridView 三字段。
            UIView *probe = ancestor;
            for (NSUInteger d = 0; probe && d < 8; d++, probe = probe.superview) {
                id hybrid = DyyinGridSafeValue(probe, @"hybridView");
                if (!hybrid || [hybrid isKindOfClass:UIView.class]) continue;
                for (NSString *key in @[@"initialData", @"globalProps",
                                        @"sourceData"])
                    DyyinGridCaptureInitial(DyyinGridSafeValue(hybrid, key));
            }
            // uiOwner.rootUI 整树 dataset/lynxProps 兜底（预算/visited）。
            id root = DyyinGridSafeValue(DyyinGridSafeValue(
                DyyinGridSafeValue(ancestor, @"templateRender"),
                @"uiOwner"), @"rootUI");
            if (!root)
                root = DyyinGridSafeValue(DyyinGridSafeValue(
                    DyyinGridSafeValue(ancestor, @"rendererContext"),
                    @"uiContext"), @"rootUI");
            if (root) {
                NSMutableArray *pending = [NSMutableArray arrayWithObject:root];
                NSMutableSet *visited = [NSMutableSet set];
                NSUInteger budget = 300;
                while (pending.count && budget > 0) {
                    id node = pending.lastObject;
                    [pending removeLastObject];
                    NSValue *ptr = [NSValue valueWithPointer:(__bridge void *)node];
                    if ([visited containsObject:ptr]) continue;
                    [visited addObject:ptr];
                    budget--;
                    for (NSString *pk in @[@"dataset", @"lynxProps"]) {
                        id props = DyyinGridSafeValue(node, pk);
                        if ([props isKindOfClass:NSDictionary.class] &&
                            [(NSDictionary *)props count])
                            DyyinGridCaptureInitial(props);
                    }
                    id children = DyyinGridSafeValue(node, @"children");
                    if ([children isKindOfClass:NSArray.class]) {
                        NSUInteger n = 0;
                        for (id child in ([(NSArray *)children copy] ?: @[])) {
                            if (++n > 60) break;
                            if (child && child != NSNull.null)
                                [pending addObject:child];
                        }
                    }
                }
            }
        } @catch (__unused NSException *e) {}
        return;
    }
}

// 探针 v2：子树类名去重 + 父链 6 层类名尺寸 + Lynx 类数据方法名。
static void DyyinGridProbeV2(UIView *cell) {
    NSMutableArray<NSString *> *classes = [NSMutableArray array];
    NSMutableArray *walk = [NSMutableArray arrayWithObject:cell];
    for (NSUInteger i = 0; i < walk.count && i < 120; i++) {
        UIView *v = walk[i];
        NSString *name = NSStringFromClass([v class]);
        if (![classes containsObject:name] && classes.count < 12) [classes addObject:name];
        [walk addObjectsFromArray:([v.subviews copy] ?: @[])];
    }
    NSMutableArray<NSString *> *parents = [NSMutableArray array];
    UIView *ancestor = cell;
    for (NSUInteger i = 0; ancestor && i < 6; i++, ancestor = ancestor.superview)
        [parents addObject:[NSString stringWithFormat:@"%@%.0fx%.0f",
                            NSStringFromClass([ancestor class]),
                            ancestor.bounds.size.width, ancestor.bounds.size.height]];
    NSMutableArray<NSString *> *methods = [NSMutableArray array];
    NSArray<NSString *> *keywords = @[@"data", @"prop", @"update", @"render", @"bind",
                                      @"context", @"template", @"global", @"item",
                                      @"list", @"cell", @"component", @"sign",
                                      @"identifier", @"holding", @"dataset"];
    NSMutableSet<NSString *> *seenClasses = [NSMutableSet set];
    for (UIView *v in walk) {
        NSString *name = NSStringFromClass([v class]);
        if (![name containsString:@"Lynx"] || [seenClasses containsObject:name]) continue;
        [seenClasses addObject:name];
        for (Class c = [v class]; c && c != UIView.class && c != NSObject.class;
             c = class_getSuperclass(c)) {
            unsigned int count = 0;
            Method *list = class_copyMethodList(c, &count);
            for (unsigned int i = 0; i < count && methods.count < 16; i++) {
                NSString *m = NSStringFromSelector(method_getName(list[i]));
                NSString *lower = m.lowercaseString;
                for (NSString *kw in keywords) {
                    if ([lower containsString:kw] && ![methods containsObject:m]) {
                        [methods addObject:m];
                        break;
                    }
                }
            }
            if (list) free(list);
        }
    }
    NSString *desc = [NSString stringWithFormat:@"子类[%@] 父[%@] Lynx方法[%@]",
                      [classes componentsJoinedByString:@","],
                      [parents componentsJoinedByString:@">"],
                      [methods componentsJoinedByString:@","]];
    if (desc.length > 520) desc = [desc substringToIndex:520];
    DyyinGridProbeV2Desc = desc;
}

// 路B/1.0.18：Lynx 数据入口 hook。候选类 BDXLynxView/UILynxView/LynxView
// × updateData:processorName:/updateData:/updateGlobalProps:/updateMetaData:，
// 运行时核对方法存在+参数个数，且只装本类直接定义的方法（继承方法由定义
// 类一处覆盖，防父子类双 hook 导致原实现链递归）。调原实现优先，@try 保护；
// 参数投递串行后台队列解析进池。constructor 同步装，扫描补装（幂等），
// 类晚加载也能补上。
static NSMutableDictionary<NSString *, NSValue *> *DyyinGridLynxOrigs;
static NSMutableSet<NSString *> *DyyinGridLynxInstalled;
static IMP DyyinGridLynxOrig(id object, SEL sel) {
    @synchronized ((id)DyyinGridLynxOrigs ?: (id)NSObject.class) {
        if (class_isMetaClass([object class])) {
            NSString *key = [NSString stringWithFormat:@"+%@|%@",
                             NSStringFromClass((Class)object),
                             NSStringFromSelector(sel)];
            NSValue *value = DyyinGridLynxOrigs[key];
            if (value) return (IMP)value.pointerValue;
        }
        for (Class cls = [object class]; cls; cls = class_getSuperclass(cls)) {
            NSString *key = [NSString stringWithFormat:@"%@|%@",
                             NSStringFromClass(cls), NSStringFromSelector(sel)];
            NSValue *value = DyyinGridLynxOrigs[key];
            if (value) return (IMP)value.pointerValue;
        }
    }
    return NULL;
}
static void DyyinGridHookUpdateData2(id o, SEL s, id data, id processor) {
    IMP orig = DyyinGridLynxOrig(o, s);
    if (orig) ((void (*)(id, SEL, id, id))orig)(o, s, data, processor);
    __atomic_add_fetch(&DyyinGridLynxTried, 1, __ATOMIC_RELAXED);
    @try { DyyinGridCaptureObject(data, @"Lynx"); } @catch (__unused NSException *e) {}
}
static void DyyinGridHookLynx1(id o, SEL s, id data) {
    IMP orig = DyyinGridLynxOrig(o, s);
    if (orig) ((void (*)(id, SEL, id))orig)(o, s, data);
    __atomic_add_fetch(&DyyinGridLynxTried, 1, __ATOMIC_RELAXED);
    @try { DyyinGridCaptureObject(data, @"Lynx"); } @catch (__unused NSException *e) {}
}
// 1.0.22 点击事件：sendEventToComponent:detail: 只读 detail 进池。
// 调原实现优先，detail 字典/数组/JSON 串/模型投递后台队列解析。
static void DyyinGridHookSendEvent(id o, SEL s, id component, id detail) {
    IMP orig = DyyinGridLynxOrig(o, s);
    if (orig) ((void (*)(id, SEL, id, id))orig)(o, s, component, detail);
    __atomic_add_fetch(&DyyinGridEventTried, 1, __ATOMIC_RELAXED);
    @try { if (detail) DyyinGridCaptureObject(detail, @"事件"); }
    @catch (__unused NSException *e) {}
}
// 1.0.25 页面初始数据入口：照 DyyinSpark.m:604-616 实证形态 hook
// getNewInitialData/p_generateInitData_deprecated。调原实现优先，
// 只读旁路返回值（字典/数组浅拷贝防变异）喂房间池，不改返回值。
static id DyyinGridHookInitialData(id o, SEL s) {
    IMP orig = DyyinGridLynxOrig(o, s);
    id data = orig ? ((id (*)(id, SEL))orig)(o, s) : nil;
    __atomic_add_fetch(&DyyinGridInitialTried, 1, __ATOMIC_RELAXED);
    @try { if (data) DyyinGridCaptureInitial(data); }
    @catch (__unused NSException *e) {}
    return data;
}
// 1.0.26 参数入口试探：BDXLynxKitParams.globalProps getter（DYKiller
// SearchClean 实证 hook 形态）。调原实现优先，只读返回值喂房间池。
static id DyyinGridHookParams(id o, SEL s) {
    IMP orig = DyyinGridLynxOrig(o, s);
    id data = orig ? ((id (*)(id, SEL))orig)(o, s) : nil;
    __atomic_add_fetch(&DyyinGridParamsTried, 1, __ATOMIC_RELAXED);
    @try {
        if (data) {
            id snapshot = ([data isKindOfClass:NSDictionary.class] ||
                           [data isKindOfClass:NSArray.class])
                ? [data copy] : data;
            DyyinGridCaptureObject(snapshot, @"参数");
        }
    } @catch (__unused NSException *e) {}
    return data;
}

// 1.0.28 IPA 实证直播广场入口：AWEFeedLiveTabDataApi
// requestLiveTabInfoWithType:params:tabItem:completion: 及重载、
// fetchLiveTabInfoWith:parameters:header:finished:、
// AWELiveTabDataController p_requestWithType:completion:。
// 运行时枚举两类（实例+类方法）中含 LiveTab 且以 completion:/finished:
// 结尾的方法，核对本类直接定义、参数个数 4~6、末参为 block、
// 其余参数非浮点（寄存器透传安全）才装；调原实现优先，回调只读
// 旁路解析（字典/数组/模型浅读经 CaptureObject）喂房间池。
static id DyyinGridWrapPlazaCompletion(id completion) {
    if (!completion) return completion;
    void (^host)(id, id, id) = [completion copy];
    return [^(id a, id b, id c) {
        @try {
            if (a && ![a isKindOfClass:NSError.class])
                DyyinGridCaptureObject(a, @"广场");
            if (b && ![b isKindOfClass:NSError.class] &&
                ([b isKindOfClass:NSDictionary.class] ||
                 [b isKindOfClass:NSArray.class]))
                DyyinGridCaptureObject(b, @"广场");
        } @catch (__unused NSException *e) {}
        if (host) host(a, b, c);
    } copy];
}
static id DyyinGridHookPlaza4(id o, SEL s, id a, id completion) {
    __atomic_add_fetch(&DyyinGridPlazaTried, 1, __ATOMIC_RELAXED);
    IMP orig = DyyinGridLynxOrig(o, s);
    id wrapped = DyyinGridWrapPlazaCompletion(completion);
    return orig ? ((id (*)(id, SEL, id, id))orig)(o, s, a, wrapped) : nil;
}
static id DyyinGridHookPlaza5(id o, SEL s, id a, id b, id completion) {
    __atomic_add_fetch(&DyyinGridPlazaTried, 1, __ATOMIC_RELAXED);
    IMP orig = DyyinGridLynxOrig(o, s);
    id wrapped = DyyinGridWrapPlazaCompletion(completion);
    return orig ? ((id (*)(id, SEL, id, id, id))orig)(o, s, a, b, wrapped) : nil;
}
static id DyyinGridHookPlaza6(id o, SEL s, id a, id b, id c, id completion) {
    __atomic_add_fetch(&DyyinGridPlazaTried, 1, __ATOMIC_RELAXED);
    IMP orig = DyyinGridLynxOrig(o, s);
    id wrapped = DyyinGridWrapPlazaCompletion(completion);
    return orig ? ((id (*)(id, SEL, id, id, id, id))orig)(o, s, a, b, c, wrapped) : nil;
}
static void DyyinGridInstallPlazaHooks(void) {
    if (!DyyinGridLynxOrigs) DyyinGridLynxOrigs = [NSMutableDictionary dictionary];
    if (!DyyinGridLynxInstalled) DyyinGridLynxInstalled = [NSMutableSet set];
    for (NSString *clsName in @[@"AWEFeedLiveTabDataApi",
                                @"AWELiveTabDataController"]) {
        Class cls = NSClassFromString(clsName);
        if (!cls) continue;
        for (int isClass = 0; isClass < 2; isClass++) {
            Class target = isClass ? object_getClass(cls) : cls;
            unsigned int count = 0;
            Method *list = class_copyMethodList(target, &count);
            for (unsigned int i = 0; i < count; i++) {
                SEL sel = method_getName(list[i]);
                NSString *name = NSStringFromSelector(sel);
                if (![name containsString:@"LiveTab"]) continue;
                if (![name hasSuffix:@"completion:"] &&
                    ![name hasSuffix:@"finished:"]) continue;
                unsigned int args = method_getNumberOfArguments(list[i]);
                if (args < 4 || args > 6) continue;
                char type[128];
                method_getArgumentType(list[i], args - 1, type, sizeof(type));
                if (type[0] != '@') continue;
                BOOL floatArg = NO;
                for (unsigned int a = 2; a + 1 < args; a++) {
                    method_getArgumentType(list[i], a, type, sizeof(type));
                    if (type[0] == 'd' || type[0] == 'f') floatArg = YES;
                }
                if (floatArg) continue;
                NSString *key = [NSString stringWithFormat:@"%@%@|%@",
                                 isClass ? @"+" : @"", clsName, name];
                if ([DyyinGridLynxInstalled containsObject:key]) continue;
                IMP repl = args == 4 ? (IMP)DyyinGridHookPlaza4
                    : (args == 5 ? (IMP)DyyinGridHookPlaza5
                                 : (IMP)DyyinGridHookPlaza6);
                IMP orig = NULL;
                if (!DyyinHook(target, sel, repl, &orig) || !orig ||
                    orig == repl) continue;
                @synchronized (DyyinGridLynxOrigs) {
                    DyyinGridLynxOrigs[key] =
                        [NSValue valueWithPointer:(void *)orig];
                }
                [DyyinGridLynxInstalled addObject:key];
            }
            if (list) free(list);
        }
    }
}

// 1.0.40 进房 IM 通道只读旁路：IPA strings 实证
// IESLiveUserSeqlistFragment.refreshVerticalUserCount:horizontalUserCount:trueValue:
// 与 onlineCountByIM/setOnlineCountByIM: 存在（DYYY 同入口）。广场响应
// 无 IM 字段，故 stats 兜底显示；进房时原生层把 IM 真数经此回调/setter
// 送进来，只读旁路记入房间缓存（rank1），回广场优先显示、5 秒内不被
// stats 请求盖掉。签名运行时核对：参数只认对象/整数型（arm64 同走寄存器，
// 透传安全），浮点/结构体一律不装；调原实现优先，@try 全包。
static BOOL DyyinGridIMTrueIsObject;
static BOOL DyyinGridIMSetterIsObject;
static void DyyinGridRecordIMCount(NSString *roomID, long long count,
                                   NSString *source) {
    if (!roomID.length || count <= 0 || count > 100000000LL) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinGridRecordIMCount(roomID, count, source);
        });
        return;
    }
    DyyinGridEnsureQueue();
    NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:
        DyyinGridRoomCache[roomID] ?: @{}];
    entry[@"count"] = @(count);
    entry[@"countSource"] = source;
    entry[@"at"] = @(NSDate.date.timeIntervalSince1970);
    [entry removeObjectForKey:@"failed"];
    [entry removeObjectForKey:@"failedUntil"];
    DyyinGridRoomCache[roomID] = entry;
    DyyinGridLastCountSource = source;
    __atomic_add_fetch(&DyyinGridIMMatched, 1, __ATOMIC_RELAXED);
    DyyinGridScheduleScan();
}
static NSString *DyyinGridIMRoomID(id root) {
    if (!root) return nil;
    NSMutableArray *queue = [NSMutableArray arrayWithObject:root];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSUInteger i = 0; i < queue.count && i < 32; i++) {
        id object = queue[i];
        NSValue *ptr = [NSValue valueWithPointer:(__bridge void *)object];
        if ([seen containsObject:ptr]) continue;
        [seen addObject:ptr];
        for (NSString *key in @[@"roomID", @"roomId", @"room_id", @"roomIdStr"]) {
            id value = [object isKindOfClass:NSDictionary.class]
                ? [(NSDictionary *)object objectForKey:key]
                : DyyinGridSafeGetter(object, key);
            NSNumber *number = DyyinPreviewOnlineCount(
                [value isKindOfClass:NSNumber.class] ||
                [value isKindOfClass:NSString.class] ? value : nil);
            if (number.longLongValue > 100000000LL)
                return number.stringValue;
        }
        for (NSString *key in @[@"room", @"roomModel", @"rawHTSLiveRoomModel",
                                @"rawRoom", @"liveRoom", @"store",
                                @"seqListStore", @"roomService", @"context",
                                @"componentContext", @"data", @"model",
                                @"viewModel"]) {
            id nested = [object isKindOfClass:NSDictionary.class]
                ? [(NSDictionary *)object objectForKey:key]
                : DyyinGridSafeGetter(object, key);
            if (nested && nested != NSNull.null &&
                ![nested isKindOfClass:NSString.class] &&
                ![nested isKindOfClass:NSNumber.class])
                [queue addObject:nested];
        }
    }
    return nil;
}
static long long DyyinGridIMCountValue(id value, BOOL isObject) {
    if (isObject) {
        NSNumber *number = DyyinPreviewOnlineCount(
            [value isKindOfClass:NSNumber.class] ||
            [value isKindOfClass:NSString.class] ? value : nil);
        return number.longLongValue;
    }
    return (long long)(uintptr_t)value;
}
static void DyyinGridHookSeqlist(id o, SEL s, id vertical, id horizontal,
                                 id trueValue) {
    IMP orig = DyyinGridLynxOrig(o, s);
    if (orig) ((void (*)(id, SEL, id, id, id))orig)(o, s, vertical,
                                                    horizontal, trueValue);
    __atomic_add_fetch(&DyyinGridIMTried, 1, __ATOMIC_RELAXED);
    @try {
        DyyinGridRecordIMCount(DyyinGridIMRoomID(o),
            DyyinGridIMCountValue(trueValue, DyyinGridIMTrueIsObject),
            @"im.trueValue");
    } @catch (__unused NSException *e) {}
}
static void DyyinGridHookSetOnlineCountByIM(id o, SEL s, id value) {
    IMP orig = DyyinGridLynxOrig(o, s);
    if (orig) ((void (*)(id, SEL, id))orig)(o, s, value);
    __atomic_add_fetch(&DyyinGridIMTried, 1, __ATOMIC_RELAXED);
    @try {
        DyyinGridRecordIMCount(DyyinGridIMRoomID(o),
            DyyinGridIMCountValue(value, DyyinGridIMSetterIsObject),
            @"im.onlineCountByIM");
    } @catch (__unused NSException *e) {}
}
static BOOL DyyinGridIMArgTypeOK(char type) {
    return type == '@' || type == 'q' || type == 'Q' || type == 'i' ||
           type == 'I' || type == 'l' || type == 'L' || type == 's' ||
           type == 'S' || type == 'c' || type == 'C' || type == 'B';
}
static void DyyinGridInstallIMHooks(void) {
    return; // 1.0.41 禁用：进直播间闪退嫌疑，先保不闪，胶囊走 stats
    if (!NSThread.isMainThread) return;
    if (!DyyinGridLynxOrigs) DyyinGridLynxOrigs = [NSMutableDictionary dictionary];
    if (!DyyinGridLynxInstalled) DyyinGridLynxInstalled = [NSMutableSet set];
    struct { NSString *cls; NSString *sel; IMP repl; NSUInteger args;
             NSUInteger valueArg; BOOL *isObject; } hooks[] = {
        {@"IESLiveUserSeqlistFragment",
         @"refreshVerticalUserCount:horizontalUserCount:trueValue:",
         (IMP)DyyinGridHookSeqlist, 5, 4, &DyyinGridIMTrueIsObject},
        {@"HTSLiveRoom", @"setOnlineCountByIM:",
         (IMP)DyyinGridHookSetOnlineCountByIM, 3, 2,
         &DyyinGridIMSetterIsObject},
    };
    for (NSUInteger i = 0; i < 2; i++) {
        Class cls = NSClassFromString(hooks[i].cls);
        SEL sel = NSSelectorFromString(hooks[i].sel);
        if (!cls) continue;
        // 找到真正定义方法的类再装，防父子类双 hook 递归。
        Class defining = nil;
        for (Class c = cls; c && c != NSObject.class;
             c = class_getSuperclass(c)) {
            unsigned int count = 0;
            Method *list = class_copyMethodList(c, &count);
            for (unsigned int j = 0; j < count; j++)
                if (method_getName(list[j]) == sel) defining = c;
            if (list) free(list);
            if (defining) break;
        }
        if (!defining) continue;
        NSString *key = [NSString stringWithFormat:@"%@|%@",
                         NSStringFromClass(defining), hooks[i].sel];
        if ([DyyinGridLynxInstalled containsObject:key]) continue;
        Method m = class_getInstanceMethod(defining, sel);
        if (!m || method_getNumberOfArguments(m) != hooks[i].args) continue;
        BOOL typesOK = YES;
        for (unsigned int a = 2; a < hooks[i].args; a++) {
            char type[64];
            method_getArgumentType(m, a, type, sizeof(type));
            if (!DyyinGridIMArgTypeOK(type[0])) typesOK = NO;
            if (a == hooks[i].valueArg) *hooks[i].isObject = type[0] == '@';
        }
        if (!typesOK) continue;
        IMP orig = NULL;
        if (!DyyinHook(defining, sel, hooks[i].repl, &orig) || !orig ||
            orig == hooks[i].repl) continue;
        @synchronized (DyyinGridLynxOrigs) {
            DyyinGridLynxOrigs[key] = [NSValue valueWithPointer:(void *)orig];
        }
        [DyyinGridLynxInstalled addObject:key];
        __atomic_add_fetch(&DyyinGridIMHookInstalled, 1, __ATOMIC_RELAXED);
    }
}

static BOOL DyyinGridClassDefines(Class cls, SEL sel) {
    unsigned int count = 0;
    Method *list = class_copyMethodList(cls, &count);
    BOOL found = NO;
    for (unsigned int i = 0; i < count; i++)
        if (method_getName(list[i]) == sel) { found = YES; break; }
    if (list) free(list);
    return found;
}
static void DyyinGridInstallLynxHooks(void) {
    if (!NSThread.isMainThread) return;
    if (!DyyinGridLynxOrigs) DyyinGridLynxOrigs = [NSMutableDictionary dictionary];
    if (!DyyinGridLynxInstalled) DyyinGridLynxInstalled = [NSMutableSet set];
    struct { NSString *cls; NSString *sel; IMP repl; NSUInteger args; } hooks[] = {
        {@"BDXLynxView", @"updateData:processorName:", (IMP)DyyinGridHookUpdateData2, 4},
        {@"UILynxView", @"updateData:processorName:", (IMP)DyyinGridHookUpdateData2, 4},
        {@"LynxView", @"updateData:processorName:", (IMP)DyyinGridHookUpdateData2, 4},
        {@"BDXLynxView", @"updateData:", (IMP)DyyinGridHookLynx1, 3},
        {@"UILynxView", @"updateData:", (IMP)DyyinGridHookLynx1, 3},
        {@"LynxView", @"updateData:", (IMP)DyyinGridHookLynx1, 3},
        {@"BDXLynxView", @"updateGlobalProps:", (IMP)DyyinGridHookLynx1, 3},
        {@"UILynxView", @"updateGlobalProps:", (IMP)DyyinGridHookLynx1, 3},
        {@"LynxView", @"updateGlobalProps:", (IMP)DyyinGridHookLynx1, 3},
        {@"BDXLynxView", @"updateMetaData:", (IMP)DyyinGridHookLynx1, 3},
        {@"UILynxView", @"updateMetaData:", (IMP)DyyinGridHookLynx1, 3},
        {@"LynxView", @"updateMetaData:", (IMP)DyyinGridHookLynx1, 3},
        {@"BDXLynxView", @"sendEventToComponent:detail:", (IMP)DyyinGridHookSendEvent, 4},
        {@"UILynxView", @"sendEventToComponent:detail:", (IMP)DyyinGridHookSendEvent, 4},
        {@"LynxView", @"sendEventToComponent:detail:", (IMP)DyyinGridHookSendEvent, 4},
        {@"LynxListContainerComponentWrapper", @"sendEventToComponent:detail:",
         (IMP)DyyinGridHookSendEvent, 4},
        {@"BDXLynxView", @"getNewInitialData", (IMP)DyyinGridHookInitialData, 2},
        {@"UILynxView", @"getNewInitialData", (IMP)DyyinGridHookInitialData, 2},
        {@"LynxView", @"getNewInitialData", (IMP)DyyinGridHookInitialData, 2},
        {@"BDXLynxView", @"p_generateInitData_deprecated",
         (IMP)DyyinGridHookInitialData, 2},
        {@"UILynxView", @"p_generateInitData_deprecated",
         (IMP)DyyinGridHookInitialData, 2},
        {@"LynxView", @"p_generateInitData_deprecated",
         (IMP)DyyinGridHookInitialData, 2},
        {@"BDXLynxKitParams", @"globalProps", (IMP)DyyinGridHookParams, 2},
        // 1.0.43 原生实时通道：关注天窗长链推送更新直播列表后，只读
        // 旁路捕获通知内容进池并触发扫描，模型新数立刻上屏。
        {@"AWEConcernSkylightLiveElement",
         @"didReceiveLongChainLiveChangeNotification:",
         (IMP)DyyinGridHookLynx1, 3},
    };
    for (NSUInteger i = 0; i < 24; i++) {
        NSString *key = [NSString stringWithFormat:@"%@|%@", hooks[i].cls, hooks[i].sel];
        if ([DyyinGridLynxInstalled containsObject:key]) continue;
        Class cls = NSClassFromString(hooks[i].cls);
        SEL sel = NSSelectorFromString(hooks[i].sel);
        if (!cls || !DyyinGridClassDefines(cls, sel)) continue;
        Method m = class_getInstanceMethod(cls, sel);
        if (!m || method_getNumberOfArguments(m) != hooks[i].args) continue;
        if (hooks[i].args == 2) {
            char ret[64];
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] != '@') continue;
        }
        IMP orig = NULL;
        if (!DyyinHook(cls, sel, hooks[i].repl, &orig) || !orig ||
            orig == hooks[i].repl) continue;
        @synchronized (DyyinGridLynxOrigs) {
            DyyinGridLynxOrigs[key] = [NSValue valueWithPointer:(void *)orig];
        }
        [DyyinGridLynxInstalled addObject:key];
    }
    DyyinGridInstallPlazaHooks();
    DyyinGridInstallIMHooks();
    DyyinGridLynxHookInstalled = DyyinGridLynxInstalled.count;
}

// 路C：只读 hook 已发 NSURLSession 响应。包装 completion 先解析副本再调
// 原回调；不改请求、不新造请求。URL 关键词+大小过滤，串行队列解析。
static IMP DyyinGridOrigSessionReq;
static IMP DyyinGridOrigSessionURL;
static BOOL DyyinGridURLRelevant(NSString *url) {
    if (!url.length) return NO;
    NSString *lower = url.lowercaseString;
    for (NSString *kw in @[@"live", @"webcast", @"feed", @"aweme", @"room",
                           @"recommend", @"discover", @"skylight"])
        if ([lower containsString:kw]) return YES;
    return NO;
}
static id DyyinGridWrapCompletion(NSString *url, id completion) {
    if (!completion) return completion;
    __atomic_add_fetch(&DyyinGridNetTried, 1, __ATOMIC_RELAXED);
    if (DyyinGridURLRelevant(url))
        __atomic_add_fetch(&DyyinGridNetKeyword, 1, __ATOMIC_RELAXED);
    void (^host)(id, id, id) = [completion copy];
    return [^(id data, id response, id error) {
        @try {
            if (!error && [data isKindOfClass:NSData.class] &&
                [data length] >= 512 && [data length] <= 3145728) {
                const char *bytes = [data bytes];
                if (bytes && (bytes[0] == '{' || bytes[0] == '[')) {
                    NSData *copy = [data copy];
                    if (!DyyinGridCaptureQueue)
                        DyyinGridCaptureQueue = dispatch_queue_create(
                            "dyyin.grid.capture", DISPATCH_QUEUE_SERIAL);
                    dispatch_async(DyyinGridCaptureQueue, ^{
                        @try {
                            __atomic_add_fetch(&DyyinGridNetParsed, 1,
                                               __ATOMIC_RELAXED);
                            id root = [NSJSONSerialization JSONObjectWithData:copy
                                                                      options:0
                                                                        error:NULL];
                            if (root) {
                                NSMutableArray *entries = [NSMutableArray array];
                                NSUInteger budget = 6000;
                                DyyinGridCollectEntries(root, entries, 0, &budget);
                                if (entries.count >= 2)
                                    DyyinGridPoolAdd(entries, @"网络");
                                else
                                    __atomic_add_fetch(&DyyinGridNetNoRoom, 1,
                                                       __ATOMIC_RELAXED);
                            }
                        } @catch (__unused NSException *e) {}
                    });
                }
            }
        } @catch (__unused NSException *e) {}
        if (host) host(data, response, error);
    } copy];
}
static id DyyinGridHookSessionReq(id o, SEL s, id request, id completion) {
    NSString *url = [request isKindOfClass:NSURLRequest.class]
        ? [[(NSURLRequest *)request URL] absoluteString] : nil;
    id wrapped = DyyinGridWrapCompletion(url, completion);
    return DyyinGridOrigSessionReq
        ? ((id (*)(id, SEL, id, id))DyyinGridOrigSessionReq)(o, s, request, wrapped)
        : nil;
}
static id DyyinGridHookSessionURL(id o, SEL s, id url, id completion) {
    NSString *text = [url isKindOfClass:NSURL.class] ? [url absoluteString] : nil;
    id wrapped = DyyinGridWrapCompletion(text, completion);
    return DyyinGridOrigSessionURL
        ? ((id (*)(id, SEL, id, id))DyyinGridOrigSessionURL)(o, s, url, wrapped)
        : nil;
}


// 1.0.16 路F：AWENetworkService 只读捕获。九入口签名/参数个数与仓库
// DyyinLiveAnalysisNative 的 LACapture* 逐字一致；original 为前一个 IMP
// （可能是观众榜捕获或原生实现），链式调用不冲突。不改请求、不新造请求、
// 不碰签名。回调先调原 completion，再把响应投递串行后台队列解析；
// 只认 NSDictionary/NSArray（或 JSON NSData），模型对象直接忽略。
typedef id (*DyyinGridAWEIMP4)(id, SEL, id, id, id, id);
typedef id (*DyyinGridAWEIMPTimeout)(id, SEL, id, id, double, id);
typedef id (*DyyinGridAWEIMPBool)(id, SEL, id, id, BOOL, id);
typedef id (*DyyinGridAWEIMP3)(id, SEL, id, id, id);
static DyyinGridAWEIMPTimeout DyyinGridAWEOrigTimeout;
static DyyinGridAWEIMP4 DyyinGridAWEOrigModelGet, DyyinGridAWEOrigModelPost;
static DyyinGridAWEIMPBool DyyinGridAWEOrigCommon;
static DyyinGridAWEIMP3 DyyinGridAWEOrigGet3, DyyinGridAWEOrigPost3;
static DyyinGridAWEIMP4 DyyinGridAWEOrigGetH, DyyinGridAWEOrigPostH;
static DyyinGridAWEIMP4 DyyinGridAWEOrigReq;

// 1.0.17 响应形态诊断：只记类名/顶层键名/data 键名/数组长度，不记值。
static NSString *DyyinGridShapeKeys(NSDictionary *dict) {
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (id k in ([dict.allKeys copy] ?: @[])) {
        if (![k isKindOfClass:NSString.class]) continue;
        [keys addObject:k];
        if (keys.count >= 12) break;
    }
    [keys sortUsingSelector:@selector(compare:)];
    return [keys componentsJoinedByString:@","];
}
static void DyyinGridRecordNetShape(id root) {
    NSString *desc = nil;
    if ([root isKindOfClass:NSDictionary.class]) {
        NSDictionary *dict = root;
        id data = dict[@"data"];
        NSString *dataDesc = @"无";
        if ([data isKindOfClass:NSDictionary.class])
            dataDesc = [NSString stringWithFormat:@"字典键[%@]",
                        DyyinGridShapeKeys(data)];
        else if ([data isKindOfClass:NSArray.class])
            dataDesc = [NSString stringWithFormat:@"数组%lu",
                        (unsigned long)[(NSArray *)data count]];
        else if (data && data != NSNull.null)
            dataDesc = NSStringFromClass([data class]);
        desc = [NSString stringWithFormat:@"%@键[%@]data=%@",
                NSStringFromClass([root class]), DyyinGridShapeKeys(dict), dataDesc];
    } else if ([root isKindOfClass:NSArray.class]) {
        desc = [NSString stringWithFormat:@"%@数组%lu",
                NSStringFromClass([root class]),
                (unsigned long)[(NSArray *)root count]];
    } else if (root && root != NSNull.null) {
        desc = NSStringFromClass([root class]);
    }
    if (!desc) return;
    if (desc.length > 360) desc = [desc substringToIndex:360];
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinGridNetShapeDesc = desc;
    });
}

// 1.0.21 限频：串行队列内计数，每分钟最多解析 240 个响应，超限丢弃
// （只丢解析，不影响原回调）。队列串行，静态变量无需加锁。
static BOOL DyyinGridCaptureRateOK(void) {
    static double windowStart;
    static NSUInteger windowCount;
    double now = NSDate.date.timeIntervalSince1970;
    if (now - windowStart >= 60) { windowStart = now; windowCount = 0; }
    return ++windowCount <= 240;
}
static void DyyinGridAWEParse(id first, id second) {
    if (!DyyinGridCaptureQueue)
        DyyinGridCaptureQueue = dispatch_queue_create("dyyin.grid.capture",
                                                     DISPATCH_QUEUE_SERIAL);
    dispatch_async(DyyinGridCaptureQueue, ^{
        @try {
            if (!DyyinGridCaptureRateOK()) return;
            __atomic_add_fetch(&DyyinGridNetParsed, 1, __ATOMIC_RELAXED);
            id response = [first isKindOfClass:NSError.class] ? second : first;
            if (!response || [response isKindOfClass:NSError.class]) return;
            id root = response;
            if ([root isKindOfClass:NSData.class]) {
                if ([root length] < 64 || [root length] > 3145728) {
                    DyyinGridRecordNetShape(root);
                    return;
                }
                root = [NSJSONSerialization JSONObjectWithData:root options:0 error:NULL];
            }
            DyyinGridRecordNetShape(root);
            BOOL fromModel = NO;
            if (![root isKindOfClass:NSDictionary.class] &&
                ![root isKindOfClass:NSArray.class]) {
                // 1.0.22 响应模型浅读：模型对象拼浅字典再找房间条目。
                if (!DyyinGridIsModelObject(root)) {
                    __atomic_add_fetch(&DyyinGridNetNoRoom, 1, __ATOMIC_RELAXED);
                    return;
                }
                __atomic_add_fetch(&DyyinGridModelTried, 1, __ATOMIC_RELAXED);
                NSUInteger mb = 3000;
                root = DyyinGridModelShallow(root, 0, [NSMutableSet set], &mb);
                if (!root) {
                    __atomic_add_fetch(&DyyinGridNetNoRoom, 1, __ATOMIC_RELAXED);
                    return;
                }
                fromModel = YES;
            }
            NSMutableArray *entries = [NSMutableArray array];
            NSUInteger budget = 6000;
            DyyinGridCollectEntries(root, entries, 0, &budget);
            NSMutableArray *kept = [NSMutableArray array];
            for (NSDictionary *entry in entries)
                if ([entry[@"nick"] length] >= 2 || [entry[@"texts"] count] ||
                    [entry[@"heat"] longLongValue] > 0 ||
                    [entry[@"count"] longLongValue] > 0)
                    [kept addObject:entry];
            if (kept.count) {
                if (fromModel)
                    __atomic_add_fetch(&DyyinGridModelEntries, kept.count,
                                       __ATOMIC_RELAXED);
                DyyinGridPoolAdd(kept, @"网络");
            }
            else __atomic_add_fetch(&DyyinGridNetNoRoom, 1, __ATOMIC_RELAXED);
        } @catch (__unused NSException *e) {}
    });
}

static id DyyinGridAWEWrap(id url, id completion) {
    __atomic_add_fetch(&DyyinGridNetTried, 1, __ATOMIC_RELAXED);
    NSString *urlText = [url isKindOfClass:NSString.class] ? url
        : ([url isKindOfClass:NSURL.class] ? [url absoluteString] : nil);
    if (!completion) return completion;
    // 1.0.21 取消关键词门槛：全部响应都解析，关键词只计数对照。
    if (DyyinGridURLRelevant(urlText))
        __atomic_add_fetch(&DyyinGridNetKeyword, 1, __ATOMIC_RELAXED);
    void (^host)(id, id) = [completion copy];
    return [^(id first, id second) {
        if (host) host(first, second);
        @try { DyyinGridAWEParse(first, second); }
        @catch (__unused NSException *e) {}
    } copy];
}
static id DyyinGridAWETimeout(id o, SEL s, id u, id p, double t, id c) {
    return DyyinGridAWEOrigTimeout
        ? DyyinGridAWEOrigTimeout(o, s, u, p, t, DyyinGridAWEWrap(u, c)) : nil;
}
static id DyyinGridAWEModelGet(id o, SEL s, id u, id p, id m, id c) {
    return DyyinGridAWEOrigModelGet
        ? DyyinGridAWEOrigModelGet(o, s, u, p, m, DyyinGridAWEWrap(u, c)) : nil;
}
static id DyyinGridAWEModelPost(id o, SEL s, id u, id p, id m, id c) {
    return DyyinGridAWEOrigModelPost
        ? DyyinGridAWEOrigModelPost(o, s, u, p, m, DyyinGridAWEWrap(u, c)) : nil;
}
static id DyyinGridAWECommon(id o, SEL s, id u, id p, BOOL n, id c) {
    return DyyinGridAWEOrigCommon
        ? DyyinGridAWEOrigCommon(o, s, u, p, n, DyyinGridAWEWrap(u, c)) : nil;
}
static id DyyinGridAWEGet3(id o, SEL s, id u, id p, id c) {
    return DyyinGridAWEOrigGet3
        ? DyyinGridAWEOrigGet3(o, s, u, p, DyyinGridAWEWrap(u, c)) : nil;
}
static id DyyinGridAWEPost3(id o, SEL s, id u, id p, id c) {
    return DyyinGridAWEOrigPost3
        ? DyyinGridAWEOrigPost3(o, s, u, p, DyyinGridAWEWrap(u, c)) : nil;
}
static id DyyinGridAWEGetH(id o, SEL s, id u, id p, id h, id c) {
    return DyyinGridAWEOrigGetH
        ? DyyinGridAWEOrigGetH(o, s, u, p, h, DyyinGridAWEWrap(u, c)) : nil;
}
static id DyyinGridAWEPostH(id o, SEL s, id u, id p, id h, id c) {
    return DyyinGridAWEOrigPostH
        ? DyyinGridAWEOrigPostH(o, s, u, p, h, DyyinGridAWEWrap(u, c)) : nil;
}
static id DyyinGridAWEReq(id o, SEL s, id u, id p, id m, id c) {
    return DyyinGridAWEOrigReq
        ? DyyinGridAWEOrigReq(o, s, u, p, m, DyyinGridAWEWrap(u, c)) : nil;
}

static void DyyinGridInstallCaptureHooks(void) {
    DyyinGridInstallLynxHooks();
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        struct { NSString *sel; IMP repl; IMP *orig; } sessionHooks[] = {
            {@"dataTaskWithRequest:completionHandler:",
             (IMP)DyyinGridHookSessionReq, &DyyinGridOrigSessionReq},
            {@"dataTaskWithURL:completionHandler:",
             (IMP)DyyinGridHookSessionURL, &DyyinGridOrigSessionURL},
        };
        for (NSUInteger i = 0; i < 2; i++) {
            SEL sel = NSSelectorFromString(sessionHooks[i].sel);
            Method m = class_getInstanceMethod(NSURLSession.class, sel);
            if (!m || method_getNumberOfArguments(m) != 4) continue;
            DyyinHook(NSURLSession.class, sel, sessionHooks[i].repl,
                      sessionHooks[i].orig);
        }
        // 1.0.16 AWENetworkService 九入口（类方法，形态同 DyyinLiveAnalysisNative）。
        Class awe = NSClassFromString(@"AWENetworkService");
        if (awe) {
            struct { NSString *sel; IMP repl; IMP *orig; NSUInteger args; }
            aweHooks[] = {
                {@"getWithURLString:params:timeout:completion:",
                 (IMP)DyyinGridAWETimeout, (IMP *)&DyyinGridAWEOrigTimeout, 6},
                {@"getWithURLString:params:modelClass:completion:",
                 (IMP)DyyinGridAWEModelGet, (IMP *)&DyyinGridAWEOrigModelGet, 6},
                {@"postWithURLString:params:modelClass:completion:",
                 (IMP)DyyinGridAWEModelPost, (IMP *)&DyyinGridAWEOrigModelPost, 6},
                {@"getWithURLString:params:needCommonParams:completion:",
                 (IMP)DyyinGridAWECommon, (IMP *)&DyyinGridAWEOrigCommon, 6},
                {@"getWithURLString:params:completion:",
                 (IMP)DyyinGridAWEGet3, (IMP *)&DyyinGridAWEOrigGet3, 5},
                {@"postWithURLString:params:completion:",
                 (IMP)DyyinGridAWEPost3, (IMP *)&DyyinGridAWEOrigPost3, 5},
                {@"getWithURLString:params:headers:completion:",
                 (IMP)DyyinGridAWEGetH, (IMP *)&DyyinGridAWEOrigGetH, 6},
                {@"postWithURLString:params:headers:completion:",
                 (IMP)DyyinGridAWEPostH, (IMP *)&DyyinGridAWEOrigPostH, 6},
                {@"requestWithURLString:params:method:completion:",
                 (IMP)DyyinGridAWEReq, (IMP *)&DyyinGridAWEOrigReq, 6},
            };
            for (NSUInteger i = 0; i < 9; i++) {
                SEL sel = NSSelectorFromString(aweHooks[i].sel);
                Method m = class_getClassMethod(awe, sel);
                if (!m || method_getNumberOfArguments(m) != aweHooks[i].args) continue;
                DyyinHook(object_getClass(awe), sel, aweHooks[i].repl,
                          aweHooks[i].orig);
            }
        }
    });
}

// 昵称归一：去空白/分隔符、去尾部省略号，卡上主播名常被截断显示。
static NSString *DyyinGridNormalizeNick(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return @"";
    NSString *out = [text stringByTrimmingCharactersInSet:
                     NSCharacterSet.whitespaceAndNewlineCharacterSet];
    while (out.length > 3 && ([out hasSuffix:@"…"] || [out hasSuffix:@"..."]))
        out = [out substringToIndex:out.length - ([out hasSuffix:@"…"] ? 1 : 3)];
    NSMutableString *clean = [NSMutableString stringWithCapacity:out.length];
    NSCharacterSet *drop = [NSCharacterSet characterSetWithCharactersInString:
                            @" \t\n\r·・-_—|/\\()（）[]【】"];
    for (NSUInteger i = 0; i < out.length; i++) {
        unichar c = [out characterAtIndex:i];
        if (![drop characterIsMember:c]) [clean appendFormat:@"%C", c];
    }
    return clean;
}

// 1.0.20 文本匹配分：条目全部文本（昵称/标题）对卡内任一文本。
// 精确100 / 卡文本是条目文本前缀（截断显示）80 / 反向前缀70 / 包含50。
static NSInteger DyyinGridTextScore(NSDictionary *entry, NSArray<NSString *> *labels) {
    NSMutableArray<NSString *> *targets = [NSMutableArray array];
    for (NSString *t in (entry[@"texts"] ?: @[])) {
        NSString *n = DyyinGridNormalizeNick(t);
        if (n.length >= 2 && ![targets containsObject:n]) [targets addObject:n];
    }
    NSString *nick = DyyinGridNormalizeNick(entry[@"nick"]);
    if (nick.length >= 2 && ![targets containsObject:nick]) [targets addObject:nick];
    if (!targets.count) return 0;
    NSInteger best = 0;
    for (NSString *label in labels) {
        NSString *text = DyyinGridNormalizeNick(label);
        if (text.length < 2) continue;
        if (DyyinGridNumberValue(label) > 0) continue; // 纯热度数字不算文本
        for (NSString *target in targets) {
            NSInteger score = 0;
            if ([text isEqualToString:target]) score = 100;
            else if (text.length >= 3 && [target hasPrefix:text]) score = 80;
            else if (target.length >= 3 && [text hasPrefix:target]) score = 70;
            else if (text.length >= 4 && [target containsString:text]) score = 50;
            else if (target.length >= 4 && [text containsString:target]) score = 50;
            if (score > best) best = score;
            if (best >= 100) return best;
        }
    }
    return best;
}

// 1.0.20 热度交叉分：卡火焰数字对条目热度。±20%内40，2倍内25，同量级10。
static NSInteger DyyinGridHeatScore(NSDictionary *entry, NSArray<NSString *> *labels) {
    double heat = [entry[@"heat"] doubleValue];
    if (heat <= 0) return 0;
    NSInteger best = 0;
    for (NSString *label in labels) {
        NSString *t = [label stringByReplacingOccurrencesOfString:@"🔥" withString:@""];
        double v = DyyinGridNumberValue([t stringByTrimmingCharactersInSet:
                                         NSCharacterSet.whitespaceCharacterSet]);
        if (v <= 0) continue;
        double ratio = v > heat ? v / heat : heat / v;
        NSInteger score = ratio <= 1.2 ? 40 : (ratio <= 2.0 ? 25 : (ratio <= 10.0 ? 10 : 0));
        if (score > best) best = score;
    }
    return best;
}

static NSInteger DyyinGridMatchScore(NSDictionary *entry, NSArray<NSString *> *labels,
                                     NSInteger *textOut, NSInteger *heatOut) {
    NSInteger text = DyyinGridTextScore(entry, labels);
    NSInteger heat = DyyinGridHeatScore(entry, labels);
    if (textOut) *textOut = text;
    if (heatOut) *heatOut = heat;
    return text + heat;
}

// 1.0.20 匹配认领：文本分（昵称/标题任一）+热度分，最高分唯一且
// 领先第二名≥20才认；文本≥70，或文本≥50且热度≥25。认不准不显示。
static void DyyinGridResolveByNickname(DyyinGridFound *found) {
    if (!found.roomEntries.count || !found.labelTexts.count) return;
    if (found.roomID && !found.roomAmbiguous) return;
    NSDictionary *bestEntry = nil;
    NSInteger best = 0, second = 0, bestText = 0, bestHeat = 0;
    for (NSDictionary *entry in found.roomEntries) {
        NSInteger text = 0, heat = 0;
        NSInteger score = DyyinGridMatchScore(entry, found.labelTexts, &text, &heat);
        if (score <= 0) continue;
        if (bestEntry && [entry[@"roomID"] isEqualToString:bestEntry[@"roomID"]]) {
            if (score > best) { best = score; bestText = text; bestHeat = heat; }
            continue;
        }
        if (score > best) {
            second = best; best = score; bestEntry = entry;
            bestText = text; bestHeat = heat;
        } else if (score > second) {
            second = score;
        }
    }
    if (best > 0)
        DyyinGridDiagMatchDesc = [NSString stringWithFormat:
            @"最高%ld(文%ld热%ld)次%ld", (long)best, (long)bestText,
            (long)bestHeat, (long)second];
    BOOL textOK = bestText >= 70 || (bestText >= 50 && bestHeat >= 25);
    if (bestEntry && textOK && best - second >= 20) {
        found.roomID = bestEntry[@"roomID"];
        found.roomAmbiguous = NO;
        found.roomSource = @"昵称匹配";
        if (bestEntry[@"count"]) {
            found.count = [bestEntry[@"count"] longLongValue];
            found.countFromRoomEntry = YES;
            found.countSource = bestEntry[@"countSource"];
        }
        if (bestEntry[@"start"]) {
            found.start = [bestEntry[@"start"] doubleValue];
            found.startFromRoomEntry = YES;
        }
    }
}

// 1.0.7 路线1：仓库现成提取器对卡+子视图逐 owner 调。它只跟命名键
// （model/awemeModel/cellModel/data/room 等）走、首个 roomID 获胜；
// 多 owner 给出多个不同 roomID 则判歧义不用。结果仍过唯一性拦截。
static void DyyinGridResolveByPreviewRooms(UIView *cell, DyyinGridFound *found) {
    NSMutableArray *owners = [NSMutableArray arrayWithObject:cell];
    NSMutableArray *walk = [NSMutableArray arrayWithArray:([cell.subviews copy] ?: @[])];
    for (NSUInteger i = 0; i < walk.count && owners.count < 25; i++) {
        UIView *subview = walk[i];
        [owners addObject:subview];
        [walk addObjectsFromArray:([subview.subviews copy] ?: @[])];
    }
    NSMutableSet<NSString *> *ids = [NSMutableSet set];
    for (id owner in owners) {
        NSString *candidate = nil;
        @try { DyyinPreviewPreviewRooms(owner, nil, &candidate); }
        @catch (__unused NSException *e) { candidate = nil; }
        NSNumber *number = DyyinPreviewOnlineCount(candidate);
        if (number.longLongValue > 0) [ids addObject:number.stringValue];
        if (ids.count > 1) break;
    }
    if (ids.count == 1) {
        found.prRoomID = ids.anyObject;
        if (!found.roomID || found.roomAmbiguous) {
            found.roomID = found.prRoomID;
            found.roomAmbiguous = NO;
            found.roomSource = @"PreviewRooms";
        }
    }
}

// 路D 池昵称匹配：把捕获池条目并入本卡条目，复用昵称唯一匹配。
static void DyyinGridMergePoolEntries(DyyinGridFound *found) {
    if (!DyyinGridPool.count) return;
    double now = NSDate.date.timeIntervalSince1970;
    for (NSDictionary *e in ([DyyinGridPool copy] ?: @[])) {
        if (now - [e[@"at"] doubleValue] > 1800) continue;
        if (!found.roomEntries) found.roomEntries = [NSMutableArray array];
        BOOL dup = NO;
        for (NSDictionary *old in found.roomEntries)
            if ([old[@"roomID"] isEqualToString:e[@"roomID"]]) { dup = YES; break; }
        if (!dup && found.roomEntries.count < 160) [found.roomEntries addObject:e];
    }
}

// 路E 顺序兜底：可见卡行列顺序 vs 最新捕获批次顺序。先找验证分最高且
// 唯一的对齐偏移，只给昵称或火焰热度交叉验证通过的卡认领。
static void DyyinGridResolveByOrder(NSArray<UIView *> *views,
                                     NSArray<DyyinGridFound *> *founds) {
    if (!views.count || !DyyinGridPool.count) return;
    NSMutableArray<NSDictionary *> *batch = [NSMutableArray array];
    for (NSDictionary *e in ([DyyinGridPool copy] ?: @[]))
        if ([e[@"batch"] unsignedIntegerValue] == DyyinGridPoolBatch)
            [batch addObject:e];
    if (batch.count < views.count) {
        // 最新批太小（事件/页数据小批覆盖）：退到最近一个足够大的批。
        for (NSUInteger b = DyyinGridPoolBatch; b > 0 && batch.count < views.count; b--) {
            NSMutableArray<NSDictionary *> *cand = [NSMutableArray array];
            for (NSDictionary *e in ([DyyinGridPool copy] ?: @[]))
                if ([e[@"batch"] unsignedIntegerValue] == b) [cand addObject:e];
            if (cand.count > batch.count) batch = cand;
            if (DyyinGridPoolBatch - b > 20) break;
        }
    }
    if (batch.count < views.count) return;
    [batch sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSUInteger oa = [a[@"order"] unsignedIntegerValue];
        NSUInteger ob = [b[@"order"] unsignedIntegerValue];
        return oa < ob ? NSOrderedAscending : (oa > ob ? NSOrderedDescending
                                                        : NSOrderedSame);
    }];
    NSMutableArray<NSNumber *> *order = [NSMutableArray array];
    for (NSUInteger i = 0; i < views.count; i++) [order addObject:@(i)];
    [order sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        UIView *va = views[a.unsignedIntegerValue];
        UIView *vb = views[b.unsignedIntegerValue];
        CGRect ra = va.window ? [va convertRect:va.bounds toView:va.window] : va.frame;
        CGRect rb = vb.window ? [vb convertRect:vb.bounds toView:vb.window] : vb.frame;
        if (fabs(ra.origin.y - rb.origin.y) > 40)
            return ra.origin.y < rb.origin.y ? NSOrderedAscending : NSOrderedDescending;
        return ra.origin.x < rb.origin.x ? NSOrderedAscending : NSOrderedDescending;
    }];
    // 1.0.20 顺序放宽：偏移总分=各卡(文本分+热度分)，最高唯一且
    // 总分≥120、至少2张卡单分≥40才认领单分≥40的卡。
    NSInteger bestOffset = -1;
    NSInteger bestScore = 0;
    BOOL bestUnique = NO;
    for (NSUInteger offset = 0; offset + views.count <= batch.count; offset++) {
        NSInteger score = 0;
        for (NSUInteger pos = 0; pos < views.count; pos++) {
            DyyinGridFound *found = founds[order[pos].unsignedIntegerValue];
            score += DyyinGridMatchScore(batch[offset + pos], found.labelTexts,
                                         NULL, NULL);
        }
        if (score > bestScore) { bestScore = score; bestOffset = (NSInteger)offset; bestUnique = YES; }
        else if (score == bestScore && score > 0) bestUnique = NO;
    }
    if (bestOffset < 0 || bestScore < 120 || !bestUnique) {
        // 1.0.22 匹配兜底：文本匹配全 0/不足时，顺序+热度对齐认领。
        // 唯一偏移、总热度分≥80、至少 2 卡热度分≥25（±20%/2倍内），
        // 只认领热度验证通过的卡；串卡拦截仍在扫描层兜底。
        NSInteger heatOffset = -1, heatBest = 0;
        BOOL heatUnique = NO;
        for (NSUInteger offset = 0; offset + views.count <= batch.count; offset++) {
            NSInteger score = 0;
            for (NSUInteger pos = 0; pos < views.count; pos++) {
                DyyinGridFound *found = founds[order[pos].unsignedIntegerValue];
                score += DyyinGridHeatScore(batch[offset + pos], found.labelTexts);
            }
            if (score > heatBest) { heatBest = score; heatOffset = (NSInteger)offset; heatUnique = YES; }
            else if (score == heatBest && score > 0) heatUnique = NO;
        }
        if (heatOffset < 0 || heatBest < 80 || !heatUnique) return;
        NSUInteger heatVerified = 0;
        for (NSUInteger pos = 0; pos < views.count; pos++) {
            DyyinGridFound *found = founds[order[pos].unsignedIntegerValue];
            if (DyyinGridHeatScore(batch[(NSUInteger)heatOffset + pos],
                                   found.labelTexts) >= 25)
                heatVerified++;
        }
        if (heatVerified < 2) return;
        for (NSUInteger pos = 0; pos < views.count; pos++) {
            DyyinGridFound *found = founds[order[pos].unsignedIntegerValue];
            if (found.roomID && !found.roomAmbiguous) continue;
            NSDictionary *entry = batch[(NSUInteger)heatOffset + pos];
            if (DyyinGridHeatScore(entry, found.labelTexts) < 25) continue;
            found.roomID = entry[@"roomID"];
            found.roomAmbiguous = NO;
            found.roomSource = @"顺序兜底";
            if (entry[@"count"]) {
                found.count = [entry[@"count"] longLongValue];
                found.countFromRoomEntry = YES;
                found.countSource = entry[@"countSource"];
            }
            if (entry[@"start"]) {
                found.start = [entry[@"start"] doubleValue];
                found.startFromRoomEntry = YES;
            }
        }
        return;
    }
    NSUInteger verified = 0;
    for (NSUInteger pos = 0; pos < views.count; pos++) {
        DyyinGridFound *found = founds[order[pos].unsignedIntegerValue];
        if (DyyinGridMatchScore(batch[(NSUInteger)bestOffset + pos],
                                found.labelTexts, NULL, NULL) >= 40)
            verified++;
    }
    if (verified < 2) return;
    for (NSUInteger pos = 0; pos < views.count; pos++) {
        DyyinGridFound *found = founds[order[pos].unsignedIntegerValue];
        if (found.roomID && !found.roomAmbiguous) continue;
        NSDictionary *entry = batch[(NSUInteger)bestOffset + pos];
        if (DyyinGridMatchScore(entry, found.labelTexts, NULL, NULL) < 40)
            continue;
        found.roomID = entry[@"roomID"];
        found.roomAmbiguous = NO;
        found.roomSource = @"顺序验证";
        if (entry[@"count"]) {
            found.count = [entry[@"count"] longLongValue];
            found.countFromRoomEntry = YES;
            found.countSource = entry[@"countSource"];
        }
        if (entry[@"start"]) {
            found.start = [entry[@"start"] doubleValue];
            found.startFromRoomEntry = YES;
        }
    }
}

// 1.0.7 路线3 探针：Lynx 卡类方法/ivar 名字摘要（只记名字与类型，不记数据），
// 供下一版定位 props/数据绑定入口。每类只探一次。
static void DyyinGridProbeLynxClass(Class cls) {
    NSString *className = NSStringFromClass(cls);
    if ([DyyinGridProbeClass isEqualToString:className]) return;
    DyyinGridProbeClass = className;
    NSArray<NSString *> *keywords = @[@"prop", @"data", @"model", @"item", @"cell",
                                      @"bind", @"config", @"context", @"list"];
    NSMutableArray<NSString *> *methods = [NSMutableArray array];
    NSMutableArray<NSString *> *ivars = [NSMutableArray array];
    for (Class c = cls; c && c != UIView.class && c != NSObject.class;
         c = class_getSuperclass(c)) {
        unsigned int count = 0;
        Method *list = class_copyMethodList(c, &count);
        for (unsigned int i = 0; i < count && methods.count < 14; i++) {
            NSString *name = NSStringFromSelector(method_getName(list[i]));
            NSString *lower = name.lowercaseString;
            for (NSString *keyword in keywords) {
                if ([lower containsString:keyword] && ![methods containsObject:name]) {
                    [methods addObject:name];
                    break;
                }
            }
        }
        if (list) free(list);
        unsigned int ivarCount = 0;
        Ivar *ivarList = class_copyIvarList(c, &ivarCount);
        for (unsigned int i = 0; i < ivarCount && ivars.count < 14; i++) {
            NSString *name = @(ivar_getName(ivarList[i]) ?: "");
            NSString *lower = name.lowercaseString;
            for (NSString *keyword in keywords) {
                if ([lower containsString:keyword] && ![ivars containsObject:name]) {
                    [ivars addObject:name];
                    break;
                }
            }
        }
        if (ivarList) free(ivarList);
    }
    NSString *desc = [NSString stringWithFormat:@"%@ 方法[%@] ivar[%@]",
                      className,
                      [methods componentsJoinedByString:@","],
                      [ivars componentsJoinedByString:@","]];
    if (desc.length > 320) desc = [desc substringToIndex:320];
    DyyinGridProbeDesc = desc;
}

static BOOL DyyinGridHasLiveEvidence(UIView *cell, DyyinGridFound *found,
                                     NSUInteger claims);
// 1.0.33：主页作品卡标记——置顶/发布日期/相对时间/刚刚看过，广场直播卡
// 不会出现（聊天室卡只有昵称+热度+徽章，不受影响）。
static BOOL DyyinGridIsPostDateText(NSString *text) {
    // 2025-01-26 / 12-28 / 2025/01/26 形态
    NSUInteger n = text.length;
    if (n < 5 || n > 10) return NO;
    NSUInteger digits = 0, seps = 0;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= '0' && c <= '9') digits++;
        else if (c == '-' || c == '/') seps++;
        else return NO;
    }
    return digits >= 4 && seps >= 1;
}
static BOOL DyyinGridTextHasPostMarker(NSString *text) {
    if ([text containsString:@"♡"] || [text containsString:@"❤"] ||
        [text containsString:@"♥"] || [text containsString:@"作品"] ||
        [text containsString:@"粉丝"] || [text containsString:@"已关注"] ||
        [text containsString:@"抖音号"] || [text containsString:@"圈子"] ||
        [text containsString:@"点赞"] || [text containsString:@"评论"] ||
        [text containsString:@"收藏"] || [text containsString:@"置顶"] ||
        [text containsString:@"刚刚看过"] || [text containsString:@"批量下载"] ||
        [text hasSuffix:@"小时前"] || [text hasSuffix:@"天前"] ||
        [text hasSuffix:@"分钟前"] || [text isEqualToString:@"刚刚"])
        return YES;
    return DyyinGridIsPostDateText(text);
}


// 1.0.17 页面门控：先纯文本收集（只读 label/LynxText 的 text，签名核对
// IMP 直调，不深挖 ivar/模型/组件）。含帖子标记或无火焰形态的卡在
// FoundForCell 直接跳过全部深挖，搜索作品卡不再被深挖拖崩。
static DyyinGridFound *DyyinGridCollectTextsOnly(UIView *cell) {
    DyyinGridFound *found = [DyyinGridFound new];
    NSMutableArray *walk = [NSMutableArray arrayWithArray:([cell.subviews copy] ?: @[])];
    for (NSUInteger i = 0; i < walk.count && i < 80; i++) {
        UIView *subview = walk[i];
        [walk addObjectsFromArray:([subview.subviews copy] ?: @[])];
        NSString *subName = NSStringFromClass([subview class]);
        if ([subName containsString:@"Live"]) found.hasLiveClass = YES;
        if (![subview isKindOfClass:UILabel.class] &&
            ![subName containsString:@"Text"]) continue;
        id text = DyyinGridSafeGetter(subview, @"text");
        if ([text isKindOfClass:NSString.class] && [text length] &&
            [text length] <= 40) {
            if (!found.labelTexts) found.labelTexts = [NSMutableArray array];
            if (![found.labelTexts containsObject:text] && found.labelTexts.count < 24) {
                [found.labelTexts addObject:text];
                if (!found.labelClasses) found.labelClasses = [NSMutableArray array];
                [found.labelClasses addObject:subName];
            }
        }
    }
    return found;
}

// 1.0.34 卡身份签名：非热度文本（昵称/标题/徽章）排序拼接。热度实时
// 变化不算换卡；自家胶囊文本不算；尾部省略号归一，防截断形态变化误判。
static NSString *DyyinGridIdentitySignature(NSArray<NSString *> *texts) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *raw in texts) {
        NSString *text = [raw stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!text.length) continue;
        if ([text containsString:@"已播"] ||
            [text containsString:@"实时在线"] ||
            [text containsString:@"👁"]) continue;
        if (DyyinGridIsHeatText(text)) continue;
        if ([text containsString:@"在线"] ||
            [text containsString:@"观看"] ||
            [text containsString:@"人气"]) continue;
        while ([text hasSuffix:@"…"] || [text hasSuffix:@"..."])
            text = [text substringToIndex:text.length -
                    ([text hasSuffix:@"..."] ? 3 : 1)];
        text = [text stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length && ![parts containsObject:text]) [parts addObject:text];
    }
    if (!parts.count) return nil;
    [parts sortUsingSelector:@selector(compare:)];
    return [parts componentsJoinedByString:@"|"];
}

// 身份校验：签名变了（或文本被清空）说明 view 已被复用给别的卡，
// 立即摘旧胶囊、清 found 缓存，绝不让旧房数据骑在新卡上。
// 返回 YES 表示身份未变（或首次见到）。
static BOOL DyyinGridCheckIdentity(UIView *cell, NSString *signature) {
    NSString *stored = objc_getAssociatedObject(cell, &DyyinGridIdentityKey);
    BOOL same = !stored || (signature && [stored isEqualToString:signature]);
    if (!same) {
        DyyinGridHideLabel(cell);
        objc_setAssociatedObject(cell, &DyyinGridFoundKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, &DyyinGridFoundAtKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(cell, &DyyinGridIdentityKey, signature,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return same;
}

// 深挖结果缓存到 cell 关联对象，约 4 秒刷新一次，防每秒全量遍历卡顿。
// 1.0.34：缓存命中前先做身份校验，复用换卡不吃旧缓存。
static DyyinGridFound *DyyinGridFoundForCell(UIView *cell) {
    DyyinGridFound *probe = DyyinGridCollectTextsOnly(cell);
    DyyinGridCheckIdentity(cell,
        DyyinGridIdentitySignature(probe.labelTexts));
    NSNumber *at = objc_getAssociatedObject(cell, &DyyinGridFoundAtKey);
    DyyinGridFound *cached = objc_getAssociatedObject(cell, &DyyinGridFoundKey);
    double now = CACurrentMediaTime();
    if (cached && at && now - at.doubleValue < 4) {
        if (probe.labelTexts.count) cached.labelTexts = probe.labelTexts;
        return cached;
    }
    // 门控先行：无火焰形态/含帖子标记只留文本结果，不深挖。
    if (!DyyinGridHasLiveEvidence(cell, probe, 0)) {
        objc_setAssociatedObject(cell, &DyyinGridFoundKey, probe,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, &DyyinGridFoundAtKey, @(now),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return probe;
    }
    DyyinGridFound *found = DyyinGridSearchCell(cell);
    DyyinGridResolveByComponent(cell, found);
    DyyinGridResolveByPageData(cell);
    DyyinGridMergePoolEntries(found);
    DyyinGridResolveByNickname(found);
    DyyinGridResolveByPreviewRooms(cell, found);
    DyyinGridProbeV2(cell);
    if ([NSStringFromClass([cell class]) containsString:@"Lynx"])
        DyyinGridProbeLynxClass([cell class]);
    objc_setAssociatedObject(cell, &DyyinGridFoundKey, found, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &DyyinGridFoundAtKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return found;
}

// 1.0.15 误挂门槛（纯文本判断，不碰模型/组件/网络）：占位只认火焰
// 形态——卡内文本 2~4 条、含主播名+热度数字、无帖子标记
// （1.0.32 放宽：聊天室徽章卡文本≤8 条、纯数字/符号昵称也认）。唯一
// roomID/组件 room/类名 Live/直播词等辅助证据单独不再放行（搜索页
// 作品卡正是被辅助证据提前放行误挂）。推荐页直播卡为名称+热度形态，
// 数据未到前靠此挂占位。
static BOOL DyyinGridIsHeatText(NSString *text) {
    NSString *t = [text stringByTrimmingCharactersInSet:
                   NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([t hasPrefix:@"🔥"])
        t = [[t substringFromIndex:2] stringByTrimmingCharactersInSet:
             NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!t.length || t.length > 12) return NO;
    // 1.0.45：「10万+」封顶热度此前因尾部 + 被判非火焰形态，整卡
    // 跳过深挖没胶囊（下面 87/4177 纯数字卡正常）。剥 + 后再认万/亿。
    if ([t hasSuffix:@"+"]) t = [t substringToIndex:t.length - 1];
    if (!t.length) return NO;
    if ([t hasSuffix:@"万"] || [t hasSuffix:@"亿"])
        t = [t substringToIndex:t.length - 1];
    if (!t.length) return NO;
    BOOL digit = NO, dot = NO;
    for (NSUInteger i = 0; i < t.length; i++) {
        unichar c = [t characterAtIndex:i];
        if (c >= '0' && c <= '9') { digit = YES; continue; }
        if (c == ',') continue;
        if (c == '.' && !dot) { dot = YES; continue; }
        return NO;
    }
    return digit && DyyinGridNumberValue(t) > 0;
}


// 1.0.24 液态玻璃胶囊：复用仓库现有玻璃开关 liveEntries.glassStyle
// （设置→外观设置「胶囊风格」：原版/液态/清透/深色/浅色，
// 默认 liquid）与 DyyinApplyLiveEntryGlass，不新造开关。原版=深色
// 半透明胶囊；每轮扫描重套，切换样式下一轮自动生效。
static UIView *DyyinGridMakeCapsule(void) {
    UIView *capsule = [UIView new];
    capsule.tag = DyyinGridCapsuleViewTag;
    capsule.layer.cornerRadius = 11;
    capsule.layer.masksToBounds = YES;
    capsule.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:.55];
    capsule.userInteractionEnabled = NO;
    capsule.accessibilityLabel = @"直播卡片实时人数与开播时长";
    UILabel *label = [UILabel new];
    label.tag = DyyinGridCapsuleLabelTag;
    label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    label.textColor = UIColor.whiteColor;
    label.shadowColor = [UIColor.blackColor colorWithAlphaComponent:.35];
    label.shadowOffset = CGSizeMake(0, .5);
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 2;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .7;
    label.userInteractionEnabled = NO;
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth |
                             UIViewAutoresizingFlexibleHeight;
    [capsule addSubview:label];
    return capsule;
}

// 1.0.24 直播间/连线画面排除：广场双列卡不会出现这些特征，命中任一
// 即判非广场卡（不挂、摘已有）。文本只看已收集的 labelTexts，不新增遍历。
static BOOL DyyinGridIsLiveRoomContext(UIView *cell, DyyinGridFound *found) {
    // 几何：连线半屏/大画面比例远高于广场卡（实测 197x248，比例 1.26）。
    if (cell.window) {
        CGRect rect = [cell convertRect:cell.bounds toView:cell.window];
        CGFloat screenHeight = cell.window.bounds.size.height;
        if (rect.size.width > 0 &&
            (rect.size.height > rect.size.width * 1.6 ||
             (screenHeight > 0 && rect.size.height > screenHeight * .55)))
            return YES;
    }
    // 类名链：本体+祖先 8 层含直播间组件标记。
    UIView *ancestor = cell;
    for (NSUInteger i = 0; ancestor && i < 9; i++, ancestor = ancestor.superview) {
        NSString *name = NSStringFromClass([ancestor class]);
        if ([name containsString:@"LiveRoom"] ||
            [name containsString:@"LivePK"] ||
            [name containsString:@"LinkMic"] ||
            [name containsString:@"CoHost"] ||
            [name containsString:@"SeatAudience"] ||
            [name containsString:@"AnchorLink"])
            return YES;
    }
    // 文本特征：「在线 515」形态（仓库连线人数）/连线中/已开播等。
    for (NSString *raw in found.labelTexts) {
        NSString *text = [raw stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([text containsString:@"已播"] || [text containsString:@"实时在线"] || [text containsString:@"👁"])
            continue;
        if ([text containsString:@"连线中"] ||
            [text containsString:@"已开播"] ||
            [text containsString:@"说点什么"] ||
            [text containsString:@"本场点赞"])
            return YES;
        if ([text hasPrefix:@"在线"]) {
            NSString *rest = [[text substringFromIndex:2]
                stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (rest.length && DyyinGridIsHeatText(rest)) return YES;
        }
    }
    return NO;
}

static BOOL DyyinGridHasLiveEvidence(UIView *cell, DyyinGridFound *found,
                                     NSUInteger claims) {
    // 1.0.24：直播间/连线画面先排除，不进火焰形态判断。
    if (DyyinGridIsLiveRoomContext(cell, found)) return NO;
    (void)cell; (void)claims;
    NSUInteger texts = 0, heatTexts = 0;
    BOOL heat = NO, name = NO, badge = NO;
    for (NSString *raw in found.labelTexts) {
        NSString *text = [raw stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!text.length) continue;
        // 自己的胶囊文本不算证据、不计入形态。
        if ([text containsString:@"已播"] || [text containsString:@"实时在线"] || [text containsString:@"👁"]) continue;
        // 帖子标记任一出现直接判非直播卡（搜索作品卡：标题+♡点赞）。
        if (DyyinGridTextHasPostMarker(text)) return NO;
        texts++;
        if (texts > 8) return NO;
        // 1.0.32：聊天室/语音房/直播中徽章是强直播证据，这类卡文本
        // 常比普通卡多（徽章+昵称+热度+标题），上限放宽到 8 条；
        // 仍须有火焰热度，且帖子标记/搜索页跳过照常拦截。
        if ([text containsString:@"聊天室"] ||
            [text containsString:@"语音房"] ||
            [text containsString:@"语音直播"] ||
            [text containsString:@"直播中"] ||
            [text containsString:@"正在直播"] ||
            [text containsString:@"红包"] ||
            [text containsString:@"福袋"])
            badge = YES;
        if (DyyinGridIsHeatText(text)) { heat = YES; heatTexts++; }
        // 1.0.32：单字符/符号昵称（如「.」）也算名字，不再要求 ≥2 字。
        else if (text.length <= 20) name = YES;
    }
    if (!heat || texts < 2) return NO;
    if (badge) return YES;
    if (texts > 4) return NO;
    // 1.0.32：纯数字昵称会被当热度文本（如昵称 20777577807+火焰 20），
    // 两条数值文本即「数字昵称+热度」形态，同样认。
    return name || heatTexts >= 2;
}

// 只摘胶囊、保留 found 缓存：无证据卡每秒扫描不必重复深挖。
static void DyyinGridHideLabel(UIView *cell) {
    UIView *label = objc_getAssociatedObject(cell, &DyyinGridLabelKey);
    [label removeFromSuperview];
    DyyinGridSweepCapsules(cell, nil);
    objc_setAssociatedObject(cell, &DyyinGridLabelKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [DyyinGridLabeledCells removeObject:cell];
}

// 候选已在收集阶段按窗口坐标尺寸筛过（宽=屏宽 35%~55%、高>宽、屏幕内可见）。
// 命中 view 可能是 cell，也可能是 cell 里嵌的卡容器。
// 1.0.34：数据未齐不挂占位（同房旧值保持）；allowCreate=NO（滚动中）
// 只更新已有胶囊，不新建。
static void DyyinGridProcessView(UIView *cell, DyyinGridFound *found,
                                 BOOL blocked, BOOL allowCreate) {
    DyyinGridSizeHits++;
    DyyinGridLastCellClass = NSStringFromClass([cell class]);
    if (found.countKey) DyyinGridLastCountKey = found.countKey;
    if (found.countSource) DyyinGridLastCountSource = found.countSource;
    if (found.startKey) DyyinGridLastStartKey = found.startKey;
    // 1.0.5 补数据：模型缺人数/开播但挖到 roomID 时，缓存新鲜直接用，
    // 否则入队按房间请求（并发 2、同房间 2 秒不重复、限流停发）。
    // 只对当前可见卡入队（ProcessView 只处理扫描命中的可见 view）。
    // 显示值用局部变量，不回写缓存的 found（回写会让串卡数据黏在卡上）。
    // blocked（同 roomID 多卡认领/歧义）：不读缓存、不入队、不显示。
    // 1.0.9 来源限制：人数/时长只认房间条目/请求缓存，或有唯一 roomID
    // 佐证的深挖值；无 roomID 的深挖值（帖子字段等）不用。
    BOOL roomCorroborated = found.roomID && !found.roomAmbiguous;
    // 1.0.40：人数 IM 优先、stats 兜底都显示，胶囊回来。
    long long displayCount = blocked ? 0 :
        ((found.countFromRoomEntry || roomCorroborated) ? found.count : 0);
    double displayStart = blocked ? 0 :
        DyyinGridValidStart((found.startFromRoomEntry || roomCorroborated)
                            ? found.start : 0);
    // 1.0.30 实时刷新：可见卡每 1 秒重新请求人数（队列限流、并发 2 保留）；
    // 新鲜缓存的人数优先于深挖旧值，缓存过期即入队；时长由每秒扫描走字。
    if (!blocked && found.roomID) {
        DyyinGridEnsureQueue();
        [DyyinGridVisibleRooms addObject:found.roomID];
        NSDictionary *entry = DyyinGridRoomCache[found.roomID];
        if (entry) { // 1.0.42：失败也显示旧值，failed 只管退避不管显示
            if (entry[@"count"]) {
                // 1.0.37：缓存若只是 user_count 兜底、而卡条目有 IM 真实
                // 在线，保留条目值不被缓存盖掉；同级/更高缓存照常优先（更新）。
                // 1.0.38 最新值直显不平滑：请求缓存 3 秒内是最新实测，
                // 无条件盖过广场池条目旧值（旧逻辑池 IM 高优先级永远
                // 压住新请求值，卡面长期滞后进房人数）；缓存过期才比优先级。
                BOOL cacheFresh = NSDate.date.timeIntervalSince1970 -
                    [entry[@"at"] doubleValue] < 5;
                BOOL entryBetter = !cacheFresh && displayCount > 0 &&
                    DyyinGridCountRank(found.countSource) <
                    DyyinGridCountRank(entry[@"countSource"]);
                if (!entryBetter) {
                    displayCount = [entry[@"count"] longLongValue];
                    DyyinGridLastCountKey = @"请求缓存";
                    DyyinGridLastCountSource = entry[@"countSource"] ?: @"请求缓存";
                }
            }
            if (displayStart <= 0 && entry[@"start"]) {
                displayStart = DyyinGridValidStart([entry[@"start"] doubleValue]);
                if (displayStart > 0) DyyinGridLastStartKey = @"请求缓存";
            }
        }
        DyyinGridEnqueueRoomRequest(found.roomID); // 到期(距上次发起≥2秒)才真发
    }

    UIView *host = cell;
    if ([cell isKindOfClass:UICollectionViewCell.class])
        host = ((UICollectionViewCell *)cell).contentView;
    else if ([cell isKindOfClass:UITableViewCell.class])
        host = ((UITableViewCell *)cell).contentView;
    UIView *capsule = objc_getAssociatedObject(cell, &DyyinGridLabelKey);
    BOOL capsuleValid = capsule &&
        ![capsule isKindOfClass:UILabel.class] &&
        ![capsule isKindOfClass:UIVisualEffectView.class] &&
        [capsule viewWithTag:DyyinGridCapsuleLabelTag];
    // 1.0.34：人数/时长未齐不挂占位闪。同房已有旧值则保持旧胶囊不动
    // （请求已入队，数据回来下一轮更新）；无旧值/串卡拦截直接摘掉。
    if (blocked || displayCount <= 0 || displayStart <= 0) {
        if (displayCount <= 0) DyyinGridDiagDisplayCount = 0;
        NSDictionary *lastGood =
            objc_getAssociatedObject(cell, &DyyinGridLastGoodKey);
        if (!blocked && (capsuleValid || allowCreate) && found.roomID &&
            [lastGood[@"room"] isEqualToString:found.roomID] &&
            [lastGood[@"text"] length]) {
            // 1.0.42：旧胶囊已被摘掉时用 lastGood 文本重建，限流期间不消失。
            if (!capsuleValid) {
                [capsule removeFromSuperview];
                capsule = DyyinGridMakeCapsule();
                objc_setAssociatedObject(cell, &DyyinGridLabelKey, capsule,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                UILabel *oldLabel = (UILabel *)[capsule viewWithTag:DyyinGridCapsuleLabelTag];
                oldLabel.text = lastGood[@"text"];
                DyyinLiveAppearance ap = DyyinCurrentLiveAppearance();
                CGFloat sc = (CGFloat)DyyinLiveAppearanceClampScale(ap.scale);
                CGFloat w = MIN(126 * sc, MAX(host.bounds.size.width - 16, 60));
                CGFloat x = 8;
                if (ap.alignment == DyyinLiveAppearanceAlignmentCenter)
                    x = MAX((host.bounds.size.width - w) / 2, 8);
                else if (ap.alignment == DyyinLiveAppearanceAlignmentRight)
                    x = MAX(host.bounds.size.width - w - 8, 8);
                capsule.frame = CGRectMake(x, 8, w, 36 * sc);
                oldLabel.font = [UIFont monospacedDigitSystemFontOfSize:11 * sc
                                                                  weight:UIFontWeightSemibold];
                BOOL gl = DyyinApplyLiveEntryGlass(capsule, 14 * sc);
                if (!gl) {
                    capsule.backgroundColor =
                        [UIColor.blackColor colorWithAlphaComponent:.55];
                    capsule.layer.cornerRadius = 14 * sc;
                }
                oldLabel.textColor = DyyinCapsuleTextColor() ?: UIColor.whiteColor;
                oldLabel.frame = CGRectInset(capsule.bounds, 8, 2);
            }
            DyyinGridSweepCapsules(cell, capsule);
            if (capsule.superview != host) [host addSubview:capsule];
            if (host.subviews.lastObject != capsule)
                [host bringSubviewToFront:capsule];
            [DyyinGridLabeledCells addObject:cell];
            DyyinGridMounted++;
        } else {
            DyyinGridHideLabel(cell);
        }
        return;
    }
    if (!capsuleValid) {
        if (!allowCreate) return;
        [capsule removeFromSuperview];
        capsule = DyyinGridMakeCapsule();
        objc_setAssociatedObject(cell, &DyyinGridLabelKey, capsule,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // 每卡只留一个：清掉子树里其他孤儿胶囊。
    DyyinGridSweepCapsules(cell, capsule);
    if (capsule.superview != host) [host addSubview:capsule];
    UILabel *label = (UILabel *)[capsule viewWithTag:DyyinGridCapsuleLabelTag];
    DyyinGridDiagDisplayCount = displayCount;
    NSDictionary *diagEntry = found.roomID ? DyyinGridRoomCache[found.roomID] : nil;
    if (diagEntry[@"at"]) DyyinGridDiagCountAt = [diagEntry[@"at"] doubleValue];
    NSString *text = [NSString stringWithFormat:@"实时在线 %@\n已播 %@",
                      DyyinGridCountText(displayCount),
                      DyyinGridElapsedText(displayStart)];
    // 1.0.33 防闪烁：文本不变不更新；等宽数字防秒数跳动改宽。
    if (![label.text isEqualToString:text]) label.text = text;
    if (found.roomID)
        objc_setAssociatedObject(cell, &DyyinGridLastGoodKey,
            @{@"room": found.roomID, @"text": text,
              @"source": DyyinGridLastCountSource ?: @""},
            OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DyyinLiveAppearance appearance = DyyinCurrentLiveAppearance();
    CGFloat scale = (CGFloat)DyyinLiveAppearanceClampScale(appearance.scale);
    // 固定宽（按最长形态预留），不随人数/秒数位数跳动。
    CGFloat maxWidth = MAX(host.bounds.size.width - 16, 60);
    CGFloat width = MIN(126 * scale, maxWidth);
    CGFloat height = 36 * scale;
    CGFloat x = 8;
    if (appearance.alignment == DyyinLiveAppearanceAlignmentCenter)
        x = MAX((host.bounds.size.width - width) / 2, 8);
    else if (appearance.alignment == DyyinLiveAppearanceAlignmentRight)
        x = MAX(host.bounds.size.width - width - 8, 8);
    CGRect frame = CGRectMake(x, 8, width, height);
    BOOL frameChanged = !CGRectEqualToRect(capsule.frame, frame);
    if (frameChanged) capsule.frame = frame;
    // 玻璃/字体/颜色只在样式签名变化时重套，每轮重套会闪烁。
    NSString *styleSig = [NSString stringWithFormat:@"%@|%.2f|%@",
        DyyinLiveEntryGlassStyle() ?: @"", scale,
        DyyinCapsuleTextColor().description ?: @"follow"];
    static char DyyinGridCapsuleStyleKey;
    NSString *lastSig = objc_getAssociatedObject(capsule, &DyyinGridCapsuleStyleKey);
    if (![lastSig isEqualToString:styleSig] || frameChanged) {
        objc_setAssociatedObject(capsule, &DyyinGridCapsuleStyleKey, styleSig,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        label.font = [UIFont monospacedDigitSystemFontOfSize:11 * scale
                                                       weight:UIFontWeightSemibold];
        BOOL glass = DyyinApplyLiveEntryGlass(capsule, 14 * scale);
        if (!glass) {
            capsule.backgroundColor =
                [UIColor.blackColor colorWithAlphaComponent:.55];
            capsule.layer.cornerRadius = 14 * scale;
            capsule.layer.masksToBounds = YES;
            capsule.layer.borderWidth = 0;
        }
        label.textColor = DyyinCapsuleTextColor() ?: (glass &&
            [DyyinLiveEntryGlassStyle() isEqualToString:@"light"]
            ? UIColor.labelColor : UIColor.whiteColor);
    }
    CGRect labelFrame = CGRectInset(capsule.bounds, 8, 2);
    if (!CGRectEqualToRect(label.frame, labelFrame)) label.frame = labelFrame;
    if (capsule.subviews.lastObject != label)
        [capsule bringSubviewToFront:label];
    if (host.subviews.lastObject != capsule)
        [host bringSubviewToFront:capsule];
    [DyyinGridLabeledCells addObject:cell];
    DyyinGridMounted++;
}

// 直接遍历窗口视图树收集双列尺寸的可见 view，不再只认 cell：
// 双列卡可能是整行 cell 里嵌的普通 UIView，cell 本身宽=全屏宽。
// 尺寸一律用窗口坐标（convertRect），避开 bounds/transform 口径误差。
static void DyyinGridCollectViews(UIView *view, UIWindow *window, NSUInteger depth,
                                  NSMutableArray *out, NSMutableSet *seen, NSUInteger *budget) {
    if (!view || view.hidden || view.alpha <= .01) return;
    if (*budget == 0 || CACurrentMediaTime() > DyyinGridScanDeadline) {
        DyyinGridCollectIncomplete = YES;
        return;
    }
    NSString *className = NSStringFromClass([view class]);
    // dyyin 自己设置页/浮层整棵跳过，避免误挂到设置页卡片上。
    if ([className hasPrefix:@"Dyyin"]) return;
    if ([view.accessibilityLabel isEqualToString:@"直播卡片实时人数与开播时长"]) return;
    (*budget)--;
    DyyinGridViewsSeen++;

    CGFloat screenWidth = window.bounds.size.width;
    // bounds 粗筛后再 convertRect，省掉小图标/label 的坐标换算开销。
    if (screenWidth > 0 && view != window &&
        view.bounds.size.width > 40 && view.bounds.size.width < screenWidth * .75 &&
        view.bounds.size.height > view.bounds.size.width * .6) {
        CGRect inWindow = [view convertRect:view.bounds toView:window];
        CGFloat width = inWindow.size.width;
        CGFloat height = inWindow.size.height;
        CGRect visible = CGRectIntersection(inWindow, window.bounds);
        BOOL onScreen = !CGRectIsNull(visible) && visible.size.width >= width * .7 &&
                        visible.size.height >= MIN(40.0, height * .3);
        if (onScreen && width >= screenWidth * .18 && width <= screenWidth * .62 &&
            height > width * .7) {
            // 诊断：记录尺寸最大的候选（类名+尺寸，脱敏），供下一轮定位卡类。
            if (DyyinGridScanLargest.count < 300) {
                [DyyinGridScanLargest addObject:@{
                    @"desc": [NSString stringWithFormat:@"%@ %.0fx%.0f", className, width, height],
                    @"area": @(width * height)}];
            }
            BOOL leafOrControl = [view isKindOfClass:UILabel.class] ||
                                 [view isKindOfClass:UIImageView.class] ||
                                 [view isKindOfClass:UIControl.class] ||
                                 [view isKindOfClass:UITextView.class] ||
                                 [view isKindOfClass:UIScrollView.class] ||
                                 [view isKindOfClass:UIVisualEffectView.class];
            // 1.0.24：高≤宽×1.6 且高≤屏高 55%（广场卡 197x248 比例
            // 1.26；连线半屏画面比例更高，收集阶段先排除，残留胶囊由
            // 扫描清理摘掉）。
            CGFloat screenHeight = window.bounds.size.height;
            if (!leafOrControl && view.subviews.count > 0 &&
                width >= screenWidth * .35 && width <= screenWidth * .55 &&
                height > width && height <= width * 1.6 &&
                (screenHeight <= 0 || height <= screenHeight * .55)) {
                NSValue *pointer = [NSValue valueWithPointer:(__bridge void *)view];
                if (![seen containsObject:pointer]) {
                    [seen addObject:pointer];
                    [out addObject:@{@"view": view,
                                     @"rect": [NSValue valueWithCGRect:inWindow],
                                     @"depth": @(depth)}];
                }
            }
        }
    }
    if (depth >= 30) return;
    for (UIView *subview in ([view.subviews copy] ?: @[]))
        DyyinGridCollectViews(subview, window, depth + 1, out, seen, budget);
}

// 父子同尺寸去重：按深度升序（最外层优先），与已接受者重叠超过较小面积 85% 的丢弃，
// 避免 cell/contentView/卡容器/渐变层一卡挂多个胶囊。
static NSArray<UIView *> *DyyinGridDedupeCandidates(NSMutableArray *candidates) {
    [candidates sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSUInteger da = [a[@"depth"] unsignedIntegerValue];
        NSUInteger db = [b[@"depth"] unsignedIntegerValue];
        if (da != db) return da < db ? NSOrderedAscending : NSOrderedDescending;
        CGRect ra = [a[@"rect"] CGRectValue];
        CGRect rb = [b[@"rect"] CGRectValue];
        double areaA = ra.size.width * ra.size.height;
        double areaB = rb.size.width * rb.size.height;
        return areaA > areaB ? NSOrderedAscending : NSOrderedDescending;
    }];
    NSMutableArray<UIView *> *accepted = [NSMutableArray array];
    NSMutableArray<NSValue *> *acceptedRects = [NSMutableArray array];
    for (NSDictionary *candidate in candidates) {
        CGRect rect = [candidate[@"rect"] CGRectValue];
        double area = rect.size.width * rect.size.height;
        BOOL duplicate = NO;
        for (NSValue *value in acceptedRects) {
            CGRect other = [value CGRectValue];
            CGRect overlap = CGRectIntersection(rect, other);
            if (CGRectIsNull(overlap)) continue;
            double overlapArea = overlap.size.width * overlap.size.height;
            double smaller = MIN(area, other.size.width * other.size.height);
            if (smaller > 0 && overlapArea / smaller > .85) { duplicate = YES; break; }
        }
        if (duplicate) continue;
        [accepted addObject:candidate[@"view"]];
        [acceptedRects addObject:[NSValue valueWithCGRect:rect]];
    }
    return accepted;
}

// 更新「最大候选」诊断：取本轮面积前三（类名+尺寸去重）。
// 人进设置页读诊断时扫描仍在跑，设置页候选面积小，不覆盖推荐页留下的记录；
// 记录超过 2 分钟或本轮面积接近时才刷新，避免长期 stale。
static void DyyinGridUpdateLargest(void) {
    if (!DyyinGridScanLargest.count) return;
    [DyyinGridScanLargest sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        double areaA = [a[@"area"] doubleValue];
        double areaB = [b[@"area"] doubleValue];
        return areaA > areaB ? NSOrderedAscending : NSOrderedDescending;
    }];
    double topArea = [DyyinGridScanLargest.firstObject[@"area"] doubleValue];
    double now = CACurrentMediaTime();
    if (DyyinGridLargestDesc && now - DyyinGridLargestAt < 120 &&
        topArea < DyyinGridLargestArea * .6) return;
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSDictionary *item in DyyinGridScanLargest) {
        NSString *desc = item[@"desc"];
        if ([parts containsObject:desc]) continue;
        [parts addObject:desc];
        if (parts.count >= 3) break;
    }
    DyyinGridLargestDesc = [parts componentsJoinedByString:@" | "];
    DyyinGridLargestArea = topArea;
    DyyinGridLargestAt = now;
}


// 1.0.27 搜索页识别（轻量只读：类名 + label 文本，不深挖不读 ivar）。
// 强信号：搜索框类 + 热搜/搜索历史等文本或综合/用户/作品页签组合。
static BOOL DyyinGridDetectSearchPage(void) {
    BOOL searchBar = NO;
    NSUInteger strong = 0;
    BOOL profileWorks = NO, profileFollow = NO, profileMeta = NO;
    NSUInteger pinned = 0;
    NSMutableSet<NSString *> *tabs = [NSMutableSet set];
    NSMutableArray *stack = [NSMutableArray array];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows)
            if (!window.hidden) [stack addObject:window];
    }
    if (!stack.count)
        for (UIWindow *window in UIApplication.sharedApplication.windows)
            if (!window.hidden) [stack addObject:window];
    NSUInteger budget = 6000;
    while (stack.count && budget > 0) {
        if (CACurrentMediaTime() > DyyinGridScanDeadline) break;
        UIView *view = stack.lastObject;
        [stack removeLastObject];
        if (!view || view.hidden || view.alpha <= .01) continue;
        budget--;
        NSString *className = NSStringFromClass([view class]);
        if ([className hasPrefix:@"Dyyin"]) continue;
        if ([className containsString:@"SearchBar"] ||
            [className containsString:@"SearchTextField"] ||
            [className containsString:@"SearchField"])
            searchBar = YES;
        if ([view isKindOfClass:UILabel.class] ||
            [className containsString:@"Text"]) {
            id raw = DyyinGridSafeGetter(view, @"text");
            if ([raw isKindOfClass:NSString.class] && [raw length] <= 30) {
                NSString *text = [raw stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if ([text containsString:@"热搜"] ||
                    [text containsString:@"搜索历史"] ||
                    [text containsString:@"猜你想搜"] ||
                    [text containsString:@"搜索发现"] ||
                    [text containsString:@"大家都在搜"])
                    strong++;
                if ([text hasPrefix:@"作品"]) profileWorks = YES;
                if ([text containsString:@"+ 关注"] || [text containsString:@"+关注"] ||
                    ([text isEqualToString:@"关注"] && profileWorks)) profileFollow = YES;
                if ([text containsString:@"专属会员"] || [text containsString:@"获赞"] ||
                    [text containsString:@"粉丝"] || [text containsString:@"已实名"])
                    profileMeta = YES;
                if ([text isEqualToString:@"置顶"]) pinned++;
                if ([text isEqualToString:@"综合"] ||
                    [text isEqualToString:@"用户"] ||
                    [text isEqualToString:@"作品"])
                    [tabs addObject:text];
            }
        }
        if ((searchBar && (strong > 0 || tabs.count >= 2)) ||
            strong >= 2 || (strong >= 1 && tabs.count >= 2) ||
            (profileWorks && (profileFollow || profileMeta)) || pinned >= 2)
            return YES;
        for (UIView *subview in ([view.subviews copy] ?: @[]))
            [stack addObject:subview];
    }
    return (searchBar && (strong > 0 || tabs.count >= 2)) ||
           strong >= 2 || (strong >= 1 && tabs.count >= 2) ||
           (profileWorks && (profileFollow || profileMeta)) || pinned >= 2;
}

static BOOL DyyinGridFoundHasPostMarker(DyyinGridFound *found) {
    for (NSString *raw in found.labelTexts) {
        NSString *text = [raw stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([text containsString:@"已播"] || [text containsString:@"实时在线"]) continue;
        if (DyyinGridTextHasPostMarker(text)) return YES;
    }
    return NO;
}

static void DyyinGridSkipSearchPage(void) {
    DyyinCrashDiaryMark(@"search-skip", @"搜索页");
    DyyinGridDiagSearchSkipped++;
    for (UIView *cell in DyyinGridLabeledCells.allObjects)
        DyyinGridRemoveLabel(cell);
    DyyinGridCandidates = 0;
    DyyinGridMounted = 0;
    DyyinGridWriteDiag(YES);
}

// 1.0.34：卡所在滚动容器是否正在滚动（手指拖动或惯性滑动）。
static BOOL DyyinGridViewIsScrolling(UIView *view) {
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:UIScrollView.class]) {
            UIScrollView *scroll = (UIScrollView *)ancestor;
            if (scroll.isDragging || scroll.isDecelerating) return YES;
        }
    }
    return NO;
}

// 1.0.46：连麦等待列表粉丝团徽章被拉长（真机截图：黄色长条只有左端
// 等级数字、中间空，旁边还有一个正常宽度的同等级小徽章）。形态是
// 同一行出现两个同数字徽章：一个宽>=72 且子树只有等级数字（团名已
// 不在，宽度却保留），一个宽<60 的正常徽章。只收起拉长的重复件，
// 正常徽章保留，宽度即恢复正常；带团名的宽徽章子树有多条文本，
// 不命中。被收起的 view 若复用后出现团名/宽度恢复，自动放回。
static char DyyinGridBadgeFixKey;
static NSString *DyyinGridBadgeNumber(UIView *view, NSUInteger depth) {
    if (!view || depth > 6) return nil;
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:view];
    NSUInteger budget = 60;
    while (stack.count && budget--) {
        UIView *node = stack.lastObject;
        [stack removeLastObject];
        if (node != view && (node.hidden || node.alpha <= .01)) continue;
        if ([node isKindOfClass:UILabel.class]) {
            NSString *text = [((UILabel *)node).text
                stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (text.length) [texts addObject:text];
            if (texts.count > 1) return nil;
        }
        for (UIView *sub in [node.subviews copy]) [stack addObject:sub];
    }
    if (texts.count != 1) return nil;
    NSString *text = texts.firstObject;
    if (text.length > 3) return nil;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c < '0' || c > '9') return nil;
    }
    return text;
}
static void DyyinGridCollectBadges(UIView *view, NSUInteger depth,
                                   NSMutableArray *out, NSUInteger *budget) {
    if (!view || depth > 40 || !*budget) return;
    (*budget)--;
    if (view.hidden && !objc_getAssociatedObject(view, &DyyinGridBadgeFixKey))
        return;
    CGRect frame = view.frame;
    if (view.window && frame.size.height >= 13 && frame.size.height <= 30 &&
        frame.size.width >= 28 && frame.size.width <= 200 &&
        view.tag != DyyinGridCapsuleViewTag &&
        view.tag != DyyinGridCapsuleLabelTag) {
        NSString *number = DyyinGridBadgeNumber(view, 0);
        if (number) {
            CGRect rect = [view convertRect:view.bounds toView:view.window];
            if (!CGRectIsNull(rect) && rect.size.width >= 28)
                [out addObject:@{@"view": view, @"number": number,
                                 @"rect": [NSValue valueWithCGRect:rect]}];
        }
    }
    for (UIView *sub in [view.subviews copy])
        DyyinGridCollectBadges(sub, depth + 1, out, budget);
}
static void DyyinGridFixStretchedBadges(void) {
    NSMutableArray *badges = [NSMutableArray array];
    NSUInteger budget = 6000;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows)
            if (!window.hidden)
                DyyinGridCollectBadges(window, 0, badges, &budget);
    }
    if (!badges.count) return;
    // 同一位置嵌套命中的只留面积最小的（徽章本体），避免祖先误判。
    NSMutableArray *kept = [NSMutableArray array];
    for (NSDictionary *item in badges) {
        CGRect rect = [item[@"rect"] CGRectValue];
        BOOL nested = NO;
        for (NSDictionary *other in badges) {
            if (other == item) continue;
            CGRect o = [other[@"rect"] CGRectValue];
            if ([other[@"number"] isEqual:item[@"number"]] &&
                CGRectContainsRect(rect, o) &&
                o.size.width * o.size.height < rect.size.width * rect.size.height) {
                nested = YES;
                break;
            }
        }
        if (!nested) [kept addObject:item];
    }
    for (NSDictionary *item in kept) {
        UIView *view = item[@"view"];
        CGRect rect = [item[@"rect"] CGRectValue];
        BOOL marked = objc_getAssociatedObject(view, &DyyinGridBadgeFixKey) != nil;
        if (rect.size.width < 72) {
            if (marked) { // 复用后宽度恢复，放回显示
                view.hidden = NO;
                objc_setAssociatedObject(view, &DyyinGridBadgeFixKey, nil,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            continue;
        }
        // 拉长件：同行须有同数字正常宽徽章才收起，防误伤唯一徽章。
        BOOL hasNormal = NO;
        for (NSDictionary *other in kept) {
            if (other == item) continue;
            if (![other[@"number"] isEqual:item[@"number"]]) continue;
            CGRect o = [other[@"rect"] CGRectValue];
            if (o.size.width >= 60) continue;
            if (fabs(CGRectGetMidY(o) - CGRectGetMidY(rect)) > 6) continue;
            if (CGRectGetMinX(o) < CGRectGetMinX(rect) - 12) continue;
            if (CGRectGetMinX(o) > CGRectGetMaxX(rect) + 36) continue;
            hasNormal = YES;
            break;
        }
        if (hasNormal) {
            objc_setAssociatedObject(view, &DyyinGridBadgeFixKey, @YES,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (!view.hidden) view.hidden = YES;
        } else if (marked) {
            view.hidden = NO;
            objc_setAssociatedObject(view, &DyyinGridBadgeFixKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

static void DyyinGridScanInner(void) {
    if (!NSThread.isMainThread) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    DyyinGridScanCount++;
    DyyinGridFixStretchedBadges(); // 1.0.46 粉丝团徽章拉长修复，不受卡片开关影响
    static double lastLynxInstallAt;
    double scanNow = CACurrentMediaTime();
    if (scanNow - lastLynxInstallAt > 5) {
        lastLynxInstallAt = scanNow;
        DyyinGridInstallLynxHooks();
        DyyinCrashDiaryInstall(); // 1.0.41 每5秒重挂日记handler防被覆盖
    }
    DyyinGridScanDeadline = CACurrentMediaTime() + .020;
    DyyinCrashDiaryMark(@"scan-start", nil);
    DyyinGridViewsSeen = 0;
    DyyinGridCandidates = 0;
    DyyinGridSizeHits = 0;
    DyyinGridMounted = 0;
    DyyinGridCollectIncomplete = NO;
    DyyinGridEnsureQueue();
    [DyyinGridVisibleRooms removeAllObjects]; // 本轮 ProcessView 重新登记可见房
    DyyinGridScanLargest = [NSMutableArray array];
    BOOL enabled = DyyinGridEnabled();
    if (!enabled) {
        for (UIView *cell in DyyinGridLabeledCells.allObjects) DyyinGridRemoveLabel(cell);
        DyyinGridWriteDiag(NO);
        return;
    }
    // 1.0.27：搜索页整轮跳过，只摘已有胶囊，不深挖不挂载。
    if (DyyinGridDetectSearchPage()) {
        DyyinGridSkipSearchPage();
        return;
    }
    DyyinCrashDiaryMark(@"collect", @"非搜索页");
    NSMutableArray *candidates = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSUInteger budget = 15000;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows)
            if (!window.hidden) DyyinGridCollectViews(window, window, 0, candidates, seen, &budget);
    }
    if (!candidates.count && DyyinGridViewsSeen == 0) {
        for (UIWindow *window in UIApplication.sharedApplication.windows)
            if (!window.hidden) DyyinGridCollectViews(window, window, 0, candidates, seen, &budget);
    }
    DyyinGridCandidates = candidates.count;
    NSArray<UIView *> *accepted = DyyinGridDedupeCandidates(candidates);
    NSSet *acceptedSet = [NSSet setWithArray:accepted];
    // 复用/滚出屏幕的 view 清掉胶囊，避免残留到别的卡上。
    // 1.0.34：收集不完整（超时/预算耗尽）时，未被收集到的屏上卡不误删
    // （误删再重建是闪烁来源）；但已滚出屏幕/离窗的立即摘。
    for (UIView *view in DyyinGridLabeledCells.allObjects) {
        if ([acceptedSet containsObject:view]) continue;
        BOOL offscreen = !view.window || view.hidden || view.alpha <= .01;
        if (!offscreen) {
            CGRect rect = [view convertRect:view.bounds toView:view.window];
            CGRect visible = CGRectIntersection(rect, view.window.bounds);
            offscreen = CGRectIsNull(visible) ||
                        visible.size.width < 20 || visible.size.height < 20;
        }
        if (offscreen || !DyyinGridCollectIncomplete)
            DyyinGridRemoveLabel(view);
    }
    // 1.0.34 滚动中：不新建胶囊、不深挖新卡；已有胶囊先验身份
    // （复用换卡立即摘），身份未变的用缓存实时更新。停滚后下一轮
    // 扫描正常挂载，数据请求照常入队不耽误实时。
    BOOL scrolling = NO;
    for (UIView *view in accepted)
        if (DyyinGridViewIsScrolling(view)) { scrolling = YES; break; }
    if (scrolling) {
        for (UIView *view in DyyinGridLabeledCells.allObjects) {
            if (CACurrentMediaTime() > DyyinGridScanDeadline) break;
            DyyinGridFound *probe = DyyinGridCollectTextsOnly(view);
            if (!DyyinGridCheckIdentity(view,
                    DyyinGridIdentitySignature(probe.labelTexts)))
                continue;
            if (![acceptedSet containsObject:view]) continue;
            DyyinGridFound *cached =
                objc_getAssociatedObject(view, &DyyinGridFoundKey);
            if (cached)
                DyyinGridProcessView(view, cached,
                                     cached.roomAmbiguous, NO);
        }
        DyyinGridUpdateLargest();
        DyyinGridWriteDiag(YES);
        DyyinCrashDiaryMark(@"scan-done", nil);
        return;
    }
    // 1.0.27 第二道门：候选卡帖子标记占多数（搜索结果页）整轮跳过，
    // 只做纯文本探针，不进深挖/挂载。
    if (accepted.count >= 3) {
        NSUInteger postCards = 0, liveCards = 0;
        for (UIView *view in accepted) {
            if (CACurrentMediaTime() > DyyinGridScanDeadline) break;
            DyyinGridFound *probe = DyyinGridCollectTextsOnly(view);
            if (DyyinGridFoundHasPostMarker(probe)) postCards++;
            else if (DyyinGridHasLiveEvidence(view, probe, 0)) liveCards++;
        }
        if (postCards >= 2 && postCards * 2 > accepted.count &&
            postCards > liveCards) {
            DyyinGridSkipSearchPage();
            return;
        }
    }
    DyyinCrashDiaryMark(@"found", @"直播广场/推荐");
    // 唯一性校验：先收集每卡 found，同一 roomID 被 ≥2 张位置不同的卡认领
    // （accepted 已按重叠去重，位置互不重叠）则全部拦截，只显示占位。
    NSMutableDictionary<NSString *, NSNumber *> *claims = [NSMutableDictionary dictionary];
    NSMutableArray<DyyinGridFound *> *founds = [NSMutableArray arrayWithCapacity:accepted.count];
    for (UIView *view in accepted) {
        if (founds.count && CACurrentMediaTime() > DyyinGridScanDeadline) break;
        DyyinGridFound *found = DyyinGridFoundForCell(view);
        [founds addObject:found];
        if (found.roomID && !found.roomAmbiguous)
            claims[found.roomID] = @(claims[found.roomID].unsignedIntegerValue + 1);
    }
    if (founds.count < accepted.count)
        accepted = [accepted subarrayWithRange:NSMakeRange(0, founds.count)];
    DyyinGridResolveByOrder(accepted, founds);
    // 1.0.26 共享段退选：多卡认领同一 itemKey 候选时，后认领的卡逐个
    // 退到各自次选候选（组件树内各自 itemKey，按位置归属），保证每卡
    // 候选请求必触发、不被串卡拦截整批挡掉。
    for (NSUInteger pass = 0; pass < 3; pass++) {
        NSMutableDictionary<NSString *, NSNumber *> *now =
            [NSMutableDictionary dictionary];
        for (DyyinGridFound *found in founds)
            if (found.roomID && !found.roomAmbiguous)
                now[found.roomID] = @(now[found.roomID].unsignedIntegerValue + 1);
        BOOL changed = NO;
        NSMutableSet<NSString *> *kept = [NSMutableSet set];
        for (DyyinGridFound *found in founds) {
            if (![found.roomSource isEqualToString:@"itemKey候选"] ||
                !found.roomID) continue;
            if (now[found.roomID].unsignedIntegerValue < 2 ||
                ![kept containsObject:found.roomID]) {
                [kept addObject:found.roomID];
                continue;
            }
            for (NSString *alt in found.itemKeyCandidates) {
                if ([alt isEqualToString:found.roomID]) continue;
                if (now[alt].unsignedIntegerValue > 0) continue;
                now[found.roomID] = @(now[found.roomID].unsignedIntegerValue - 1);
                now[alt] = @1;
                found.roomID = alt;
                found.compRoomID = alt;
                DyyinGridEnsureQueue();
                [DyyinGridItemKeyClaimed addObject:alt];
                changed = YES;
                break;
            }
        }
        if (!changed) break;
    }
    [claims removeAllObjects];
    for (DyyinGridFound *found in founds)
        if (found.roomID && !found.roomAmbiguous)
            claims[found.roomID] = @(claims[found.roomID].unsignedIntegerValue + 1);
    // 设置页扫描 accepted=0 时保留推荐页上一轮记录，不清零诊断。
    if (accepted.count) {
        DyyinGridDiagDistinctRooms = claims.count;
        DyyinGridDiagBlockedCards = 0;
        DyyinGridDiagRoomTail = nil;
        NSMutableSet<NSString *> *prRooms = [NSMutableSet set];
        DyyinGridDiagPRUsed = 0;
        DyyinGridDiagNickMatched = 0;
        DyyinGridDiagOrderMatched = 0;
        DyyinGridDiagOrderFallback = 0;
        DyyinGridDiagItemKeyUsed = 0;
        DyyinGridDiagCompRooms = 0;
        DyyinGridDiagFalseMountBlocked = 0;
        for (DyyinGridFound *found in founds) {
            if (found.prRoomID) [prRooms addObject:found.prRoomID];
            if ([found.roomSource isEqualToString:@"PreviewRooms"]) DyyinGridDiagPRUsed++;
            if ([found.roomSource isEqualToString:@"昵称匹配"]) DyyinGridDiagNickMatched++;
            if ([found.roomSource isEqualToString:@"顺序验证"]) DyyinGridDiagOrderMatched++;
            if ([found.roomSource isEqualToString:@"顺序兜底"]) DyyinGridDiagOrderFallback++;
            if ([found.roomSource isEqualToString:@"itemKey候选"]) DyyinGridDiagItemKeyUsed++;
            if (found.compRoomID) DyyinGridDiagCompRooms++;
        }
        DyyinGridDiagPRRooms = prRooms.count;
        NSMutableSet<NSString *> *ikDistinct = [NSMutableSet set];
        NSMutableArray<NSString *> *ikTails = [NSMutableArray array];
        for (DyyinGridFound *found in founds) {
            if (![found.roomSource isEqualToString:@"itemKey候选"] ||
                !found.roomID) continue;
            [ikDistinct addObject:found.roomID];
            if (found.roomID.length > 4 && ikTails.count < 8)
                [ikTails addObject:
                 [found.roomID substringFromIndex:found.roomID.length - 4]];
        }
        DyyinGridDiagItemKeyDistinct = ikDistinct.count;
        DyyinGridDiagItemKeyTails = [ikTails componentsJoinedByString:@","];
        for (DyyinGridFound *found in founds) {
            if (!found.labelTexts.count) continue;
            NSString *sample = [found.labelTexts componentsJoinedByString:@"|"];
            if (sample.length > 48) sample = [sample substringToIndex:48];
            DyyinGridDiagCardSample = sample;
            break;
        }
    }
    DyyinCrashDiaryMark(@"process", @"直播广场/推荐");
    for (NSUInteger i = 0; i < accepted.count; i++) {
        if (i && CACurrentMediaTime() > DyyinGridScanDeadline) break;
        DyyinGridFound *found = founds[i];
        BOOL blocked = found.roomAmbiguous ||
            (found.roomID && claims[found.roomID].unsignedIntegerValue >= 2);
        if (blocked) DyyinGridDiagBlockedCards++;
        else if (found.roomID.length > 4)
            DyyinGridDiagRoomTail = [found.roomID substringFromIndex:found.roomID.length - 4];
        // 1.0.9：无直播证据不挂胶囊（普通帖子双列卡），摘掉已有胶囊。
        NSUInteger roomClaims = found.roomID
            ? claims[found.roomID].unsignedIntegerValue : 0;
        if (!DyyinGridHasLiveEvidence(accepted[i], found, roomClaims)) {
            DyyinGridDiagFalseMountBlocked++;
            DyyinGridHideLabel(accepted[i]);
            continue;
        }
        DyyinGridProcessView(accepted[i], found, blocked, YES);
    }
    DyyinGridUpdateLargest();
    DyyinGridWriteDiag(YES);
    DyyinCrashDiaryMark(@"scan-done", nil);
}

// 1.0.27：扫描整体 @try 全包，单卡/单轮异常只记闪退日记不拖崩 App。
static void DyyinGridScan(void) {
    @try {
        DyyinGridScanInner();
    } @catch (NSException *exception) {
        DyyinGridDiagCrashIntercepted++;
        DyyinCrashDiaryMark(@"scan-exception", nil);
        DyyinCrashDiaryRecordCaught(exception, @"scan");
    }
}

static void DyyinGridScheduleScan(void) {
    if (DyyinGridScanScheduled) return;
    DyyinGridScanScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinGridScanScheduled = NO;
        DyyinGridScan();
    });
}

// 1.0.43 天窗/紧凑头像共享入口：登记可见（续期）+ 入自适应队列。
void DyyinGridRequestRoomShared(NSString *roomID) {
    if (!roomID.length) return;
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DyyinGridRequestRoomShared(roomID);
        });
        return;
    }
    DyyinGridEnsureQueue();
    DyyinGridExternalVisibleAt[roomID] = @(NSDate.date.timeIntervalSince1970);
    DyyinGridEnqueueRoomRequest(roomID);
}
NSDictionary *DyyinGridCachedRoomShared(NSString *roomID) {
    if (!roomID.length || !NSThread.isMainThread) return nil;
    DyyinGridEnsureQueue();
    return [DyyinGridRoomCache[roomID] copy];
}
double DyyinGridAdaptiveIntervalShared(void) { return DyyinGridInterval(); }

void DyyinInstallLiveCardGrid(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DyyinGridLabeledCells = [NSHashTable weakObjectsHashTable];
        DyyinGridInstallCaptureHooks();
        // 通用触发点：cell 进入窗口时立刻扫一次（子类重写不调 super 时由定时扫描兜底）。
        __block IMP original = NULL;
        IMP replacement = imp_implementationWithBlock(^(UIView *owner) {
            if (original) ((void (*)(id, SEL))original)(owner, @selector(didMoveToWindow));
            if (owner.window) DyyinGridScheduleScan();
        });
        if (!DyyinHook(UICollectionViewCell.class, @selector(didMoveToWindow), replacement, &original))
            imp_removeBlock(replacement);
        DyyinGridTimer = [NSTimer timerWithTimeInterval:1 repeats:YES
                                                  block:^(__unused NSTimer *timer) { DyyinGridScan(); }];
        DyyinGridTimer.tolerance = 0;
        [[NSRunLoop mainRunLoop] addTimer:DyyinGridTimer forMode:NSRunLoopCommonModes];
        // 节拍：每0.5秒只查可见房是否到期(距上次发起≥自适应间隔)，到期立刻
        // 入队真请求，不等扫描相位、不吃成功缓存；限流停发在 RoomDue 内保留。
        DyyinGridRefreshTimer = [NSTimer timerWithTimeInterval:.5 repeats:YES
            block:^(__unused NSTimer *timer) {
                if (UIApplication.sharedApplication.applicationState !=
                        UIApplicationStateActive) return;
                DyyinGridEnsureQueue();
                for (NSString *roomID in [DyyinGridExternalVisibleAt.allKeys copy])
                    if (DyyinGridRoomVisible(roomID))
                        DyyinGridEnqueueRoomRequest(roomID);
                if (!DyyinGridEnabled()) return;
                for (NSString *roomID in [DyyinGridVisibleRooms copy])
                    DyyinGridEnqueueRoomRequest(roomID);
            }];
        DyyinGridRefreshTimer.tolerance = 0;
        [[NSRunLoop mainRunLoop] addTimer:DyyinGridRefreshTimer
                                  forMode:NSRunLoopCommonModes];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification
                                                        object:nil
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(__unused NSNotification *note) {
                                                        DyyinGridScheduleScan();
                                                    }];
        [NSNotificationCenter.defaultCenter
            addObserverForName:@"AWESkylightLiveStatusChangeNotification"
                        object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
                        DyyinGridScheduleScan();
                    }];
        NSLog(@"[dyyin livecard-grid] installed 1.0.43");
    });
    DyyinGridScheduleScan();
}

// 1.0.3：构造器无条件启动，不依赖 DyyinEntry 模块门控/备份恢复/窗口就绪链；
// 只受总开关 liveInfo.everyCard 控制（默认开，键缺失按开）。
__attribute__((constructor)) static void DyyinLiveCardGridStart(void) {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        if ([bundle.bundlePath.pathExtension isEqualToString:@"appex"] ||
            [bundle objectForInfoDictionaryKey:@"NSExtension"]) return;
        NSString *executable = bundle.executablePath.lastPathComponent;
        if (!DyyinAppTargetMatches(bundle.bundleIdentifier.UTF8String, executable.UTF8String)) return;
        // 1.0.18：Lynx hook 同步先装，抢在广场首次下发前；类未加载时扫描补装。
        if (NSThread.isMainThread) DyyinGridInstallLynxHooks();
        dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallLiveCardGrid(); });
    }
}
