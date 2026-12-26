// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCacheCleaner.h"
#import "DyyinCore.h"
#import "DyyinCachePolicy.h"
#import <stdatomic.h>
#import <mach-o/dyld.h>

NSNotificationName const DyyinCacheStatisticsChangedNotification = @"com.dyyin.cache-statistics";
static dispatch_queue_t DyyinCacheQueue;
static atomic_bool DyyinCacheEnabled, DyyinCacheOnLaunch, DyyinCacheOnReturn, DyyinCacheForeground, DyyinCachePending, DyyinCacheManualPending, DyyinCacheCancelled;
static DyyinCacheLifecycle DyyinCacheLifecycleState;
static int DyyinCacheCurrentEvent;
static _Atomic(NSUInteger) DyyinCacheOpenGeneration;
static _Atomic(double) DyyinCacheMaxMB, DyyinCacheMaxAge;
static NSDictionary *DyyinLastCacheStatistics, *DyyinLastCacheResult, *DyyinVisibleCacheStatistics, *DyyinLastCompleteCacheStatistics;
static CFAbsoluteTime DyyinCacheLastScan;
static dispatch_source_t DyyinCacheTimer;

@interface DyyinCacheRootV103 : NSObject
@property(nonatomic, copy) NSString *path;
@property(nonatomic) int descriptor;
@property(nonatomic) int scope;
@property(nonatomic) uint64_t bytes;
@property(nonatomic) uint64_t reclaimable;
@end
@implementation DyyinCacheRootV103
- (instancetype)init { if ((self = [super init])) _descriptor = -1; return self; }
- (void)dealloc { if (_descriptor >= 0) close(_descriptor); }
@end
@interface DyyinCacheFileV103 : NSObject
@property(nonatomic, strong) DyyinCacheRootV103 *root;
@property(nonatomic, copy) NSString *relative;
@property(nonatomic) struct stat snapshot;
@property(nonatomic) double newestWrite;
@property(nonatomic) int kind;
@end
@implementation DyyinCacheFileV103 @end

@interface DyyinCacheJobV103 : NSObject { @public DyyinCacheWalker walker; }
@property(nonatomic, strong) NSArray<DyyinCacheRootV103 *> *roots;
@property(nonatomic, strong) NSMutableArray<DyyinCacheFileV103 *> *oldest;
@property(nonatomic, strong) NSMutableArray *completions;
@property(nonatomic, strong) NSMutableSet<NSString *> *skippedFiles;
@property(nonatomic) NSUInteger rootIndex;
@property(nonatomic) NSUInteger count;
@property(nonatomic) uint64_t bytes;
@property(nonatomic) uint64_t managedBytes;
@property(nonatomic) uint64_t reclaimableBytes;
@property(nonatomic) uint64_t deletedBytes;
@property(nonatomic) NSUInteger deletedCount;
@property(nonatomic) NSUInteger passDeleted;
@property(nonatomic) NSUInteger passSkipped;
@property(nonatomic) NSUInteger deleteIndex;
@property(nonatomic) NSUInteger skipped;
@property(nonatomic) BOOL remove;
@property(nonatomic) BOOL manual;
@property(nonatomic) BOOL byRules;
@property(nonatomic) int activationEvent;
@property(nonatomic) NSUInteger activationGeneration;
@property(nonatomic) BOOL incomplete;
@property(nonatomic) BOOL overflow;
@property(nonatomic) BOOL cancelled;
@property(nonatomic) BOOL scanFinished;
@property(nonatomic) BOOL needsSafetyScan;
@property(nonatomic) BOOL verifying;
@property(nonatomic, copy) NSArray<NSString *> *pluginNames;
@property(nonatomic) CFAbsoluteTime started;
@property(nonatomic) CFAbsoluteTime published;
@end
@implementation DyyinCacheJobV103
- (instancetype)init { if ((self = [super init])) { _oldest = [NSMutableArray array]; _completions = [NSMutableArray array]; _skippedFiles = [NSMutableSet set]; _started = CFAbsoluteTimeGetCurrent(); } return self; }
- (void)dealloc { DyyinCacheWalkClose(&walker); }
@end
static DyyinCacheJobV103 *DyyinActiveCacheJob;

NSDictionary *DyyinCachedCacheStatistics(void) { return NSThread.isMainThread ? DyyinVisibleCacheStatistics : nil; }
NSString *DyyinCacheFormatBytes(uint64_t bytes) {
    if (!bytes) return @"0 MB";
    if (bytes < 104858) return @"<0.1 MB";
    if (bytes < 1073741824ULL) return [NSString stringWithFormat:@"%.1f MB", (double)bytes / 1048576.0];
    return [NSString stringWithFormat:@"%.2f GB", (double)bytes / 1073741824.0];
}
static NSArray<NSString *> *DyyinCachePluginNames(void) {
    NSMutableSet *names = [NSMutableSet set];
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *raw = _dyld_get_image_name(i); if (!raw) continue;
        NSString *path = [NSString stringWithUTF8String:raw];
        BOOL bundled = [path hasPrefix:[NSBundle.mainBundle.bundlePath stringByAppendingString:@"/"]] &&
            [path.pathExtension.lowercaseString isEqual:@"dylib"];
        if (![path containsString:@"/DynamicLibraries/"] && ![path containsString:@"/TweakInject/"] &&
            ![path containsString:@"/tweaksupport/"] && !bundled) continue;
        NSString *name = path.lastPathComponent.stringByDeletingPathExtension.lowercaseString;
        if (name.length >= 3) [names addObject:name];
        if ([name hasPrefix:@"lib"] && name.length > 5) [names addObject:[name substringFromIndex:3]];
    }
    NSString *preferences = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Preferences"];
    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:preferences error:nil]) {
        NSString *name = file.stringByDeletingPathExtension.lowercaseString;
        if (![file.pathExtension.lowercaseString isEqual:@"plist"] || [name hasPrefix:@"com.apple."] ||
            [name hasPrefix:@"com.ss."] || [name hasPrefix:@"com.bytedance."]) continue;
        if (name.length >= 3) [names addObject:name];
    }
    return names.allObjects;
}
static BOOL DyyinCacheIsPluginConfiguration(NSString *relative, NSArray<NSString *> *names) {
    NSArray<NSString *> *snapshot = [names copy];
    const NSUInteger count = snapshot.count;
    const char *plugins[count ?: 1];
    for (NSUInteger index = 0; index < count; index++) plugins[index] = snapshot[index].UTF8String;
    return DyyinCachePluginConfiguration(relative.UTF8String, plugins, count);
}
static NSString *DyyinCacheIdentity(struct stat st) { return [NSString stringWithFormat:@"%llu:%llu", (unsigned long long)st.st_dev, (unsigned long long)st.st_ino]; }
static NSArray<DyyinCacheRootV103 *> *DyyinCacheRoots(BOOL *incomplete) {
    NSString *home = NSHomeDirectory().stringByResolvingSymlinksInPath;
    int container = open(home.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (container < 0) { *incomplete = YES; return @[]; }
    NSMutableArray *roots = [NSMutableArray array];
    for (NSString *relative in @[@"Library/Caches", @"tmp", @"Library/Application Support/gurd_cache", @"Library/BDByteCast", @"Library/kitelog"]) {
        int scope = DyyinCacheRootScope(relative.UTF8String); if (!scope) continue;
        char leaf[256]; NSString *anchor = [relative stringByAppendingPathComponent:@".dyyin-check"];
        int descriptor = DyyinCacheOpenParent(container, anchor.fileSystemRepresentation, leaf);
        if (descriptor < 0) { if (errno != ENOENT) *incomplete = YES; continue; }
        DyyinCacheRootV103 *root = [DyyinCacheRootV103 new]; root.descriptor = descriptor; root.scope = scope;
        root.path = [home stringByAppendingPathComponent:relative];
        [roots addObject:root];
    }
    close(container); return roots;
}
static BOOL DyyinCacheOpenAllowed(DyyinCacheJobV103 *job) {
    return job.activationGeneration == atomic_load_explicit(&DyyinCacheOpenGeneration, memory_order_relaxed) && DyyinCacheEventEnabled(job.activationEvent, atomic_load_explicit(&DyyinCacheOnLaunch, memory_order_relaxed), atomic_load_explicit(&DyyinCacheOnReturn, memory_order_relaxed)) && atomic_load_explicit(&DyyinCacheForeground, memory_order_relaxed);
}
static BOOL DyyinCacheJobCanRemove(DyyinCacheJobV103 *job) {
    return job.remove && (job.manual ? !atomic_load_explicit(&DyyinCacheCancelled, memory_order_acquire) : DyyinCacheOpenAllowed(job) || (job.byRules && atomic_load_explicit(&DyyinCacheEnabled, memory_order_relaxed)));
}
static BOOL DyyinCacheFileAllowed(DyyinCacheFileV103 *file, DyyinCacheJobV103 *job) {
    return DyyinCacheJobCanRemove(job) && DyyinCacheDeletionAllowed(job.manual || DyyinCacheOpenAllowed(job), atomic_load_explicit(&DyyinCacheEnabled, memory_order_relaxed),
        (job.manual && atomic_load_explicit(&DyyinCacheCancelled, memory_order_acquire)), file.root.scope, job.managedBytes,
        DyyinCacheByteLimit(atomic_load_explicit(&DyyinCacheMaxMB, memory_order_relaxed)), file.newestWrite,
        NSDate.date.timeIntervalSince1970, atomic_load_explicit(&DyyinCacheMaxAge, memory_order_relaxed));
}
static BOOL DyyinCacheRemoveFile(DyyinCacheFileV103 *file, DyyinCacheJobV103 *job, uint64_t *bytes) {
    if (DyyinCacheIsPluginConfiguration(file.relative, job.pluginNames) || !DyyinCacheFileAllowed(file, job)) return NO;
    struct stat expected = file.snapshot;
    if (job.manual || DyyinCacheOpenAllowed(job))
        return DyyinCacheUnlinkCurrent(file.root.descriptor, file.relative.fileSystemRepresentation, &expected, bytes);
    return DyyinCacheUnlinkVerified(file.root.descriptor, file.relative.fileSystemRepresentation, &expected);
}
static NSDictionary *DyyinCacheSnapshot(DyyinCacheJobV103 *job, NSString *phase) {
    NSMutableArray *categories = [NSMutableArray array];
    NSArray *names = @[@"", @"应用缓存", @"临时文件", @"页面资源", @"投屏缓存", @"诊断日志"];
    NSArray *keys = @[@"", @"media", @"temporary", @"resources", @"cast", @"logs"];
    for (DyyinCacheRootV103 *root in job.roots) [categories addObject:@{@"key": keys[root.scope], @"title": names[root.scope], @"bytes": @(root.bytes), @"reclaimableBytes": @(root.reclaimable)}];
    BOOL busy = ![phase isEqualToString:@"idle"];
    NSString *status = @"用量已更新，清理范围内仅保留插件配置";
    if ([phase isEqualToString:@"scanning"]) status = [NSString stringWithFormat:@"正在统计 · 已检查 %lu 个文件", (unsigned long)job.count];
    else if ([phase isEqualToString:@"cleaning"]) status = [NSString stringWithFormat:@"正在清理 · 已释放 %@", DyyinCacheFormatBytes(job.deletedBytes)];
    else if (job.cancelled) status = job.scanFinished ? @"本次清理已停止，已释放的空间会保留" : @"已停止，当前仅为已统计用量，可下拉刷新";
    else if (!job.roots.count) status = @"暂时无法读取缓存目录，可稍后刷新";
    else if (job.incomplete) status = @"部分目录不可读取，以下仅为已统计用量";
    else if (job.remove && job.skipped) status = [NSString stringWithFormat:@"已清理 %@ · %lu 个文件暂未删除", DyyinCacheFormatBytes(job.deletedBytes), (unsigned long)job.skipped];
    else if (job.manual && job.overflow && job.reclaimableBytes) status = [NSString stringWithFormat:@"已释放 %@，仍有缓存未清理", DyyinCacheFormatBytes(job.deletedBytes)];
    else if (job.remove) status = job.deletedCount ? [NSString stringWithFormat:@"已释放 %@ · %lu 个文件", DyyinCacheFormatBytes(job.deletedBytes), (unsigned long)job.deletedCount] : @"没有待清理缓存，插件配置已保留";
    NSMutableDictionary *result = [@{@"bytes": @(job.bytes), @"managedBytes": @(job.managedBytes), @"count": @(job.count),
        @"reclaimableBytes": @(job.reclaimableBytes), @"protectedBytes": @(job.bytes >= job.reclaimableBytes ? job.bytes - job.reclaimableBytes : 0),
        @"rootCount": @(job.roots.count), @"categories": categories, @"deletedBytes": @(job.deletedBytes), @"deletedCount": @(job.deletedCount),
        @"skippedActive": @(job.skipped), @"partial": @(job.incomplete || !job.scanFinished || job.skipped > 0), @"busy": @(busy), @"manual": @(job.manual),
        @"cancelled": @(job.cancelled), @"phase": phase, @"status": status, @"scannedCount": @(job.count), @"scanDate": NSDate.date} mutableCopy];
    if (DyyinLastCacheResult) result[@"lastCleanup"] = DyyinLastCacheResult;
    if ([phase isEqualToString:@"scanning"] && DyyinLastCompleteCacheStatistics) {
        for (NSString *key in @[@"bytes", @"managedBytes", @"reclaimableBytes", @"protectedBytes", @"categories", @"scanDate"])
            if (!job.deletedCount && DyyinLastCompleteCacheStatistics[key]) result[key] = DyyinLastCompleteCacheStatistics[key];
    }
    return result;
}
static void DyyinCachePublish(DyyinCacheJobV103 *job, NSString *phase, BOOL force) {
    if (!force && CFAbsoluteTimeGetCurrent() - job.published < .35) return;
    job.published = CFAbsoluteTimeGetCurrent();
    NSDictionary *snapshot = DyyinCacheSnapshot(job, phase); DyyinLastCacheStatistics = snapshot;
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinVisibleCacheStatistics = snapshot;
        [NSNotificationCenter.defaultCenter postNotificationName:DyyinCacheStatisticsChangedNotification object:nil userInfo:snapshot];
    });
}
static void DyyinCacheFinish(DyyinCacheJobV103 *job) {
    DyyinCacheWalkClose(&job->walker);
    if (DyyinCacheRecordCleanup(job.remove, job.manual || job.activationEvent != DyyinCacheEventNone,
        job.deletedCount, job.incomplete || job.skipped || job.cancelled)) {
        DyyinLastCacheResult = @{@"date": NSDate.date, @"deletedBytes": @(job.deletedBytes),
            @"deletedCount": @(job.deletedCount), @"partial": @(job.incomplete || job.skipped > 0 || !job.scanFinished),
            @"cancelled": @(job.cancelled), @"skipped": @(job.skipped)};
        [DyyinPreferences() setObject:DyyinLastCacheResult forKey:@"cache.lastCleanup"];
    }
    DyyinCachePublish(job, @"idle", YES);
    NSDictionary *statistics = DyyinLastCacheStatistics;
    if (job.scanFinished) DyyinLastCompleteCacheStatistics = statistics;
    DyyinCacheLastScan = job.scanFinished ? CFAbsoluteTimeGetCurrent() : 0;
    NSArray *callbacks = job.completions.copy; DyyinActiveCacheJob = nil;
    atomic_store_explicit(&DyyinCachePending, false, memory_order_release);
    atomic_store_explicit(&DyyinCacheManualPending, false, memory_order_release);
    dispatch_async(dispatch_get_main_queue(), ^{ for (void (^completion)(NSDictionary *) in callbacks) completion(statistics); });
}
static void DyyinCacheStep(DyyinCacheJobV103 *job);
static void DyyinCacheDeleteStep(DyyinCacheJobV103 *job) {
    @autoreleasepool {
        CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + .04; NSUInteger examined = 0;
        while (job.deleteIndex < job.oldest.count && examined++ < 256 && CFAbsoluteTimeGetCurrent() < deadline) {
            if (!DyyinCacheJobCanRemove(job)) { job.cancelled = job.manual; DyyinCacheFinish(job); return; }
            DyyinCacheFileV103 *file = job.oldest[job.deleteIndex++];
            if (!DyyinCacheFileAllowed(file, job)) continue;
            uint64_t size = (uint64_t)file.snapshot.st_size;
            job.reclaimableBytes -= MIN(job.reclaimableBytes, size); file.root.reclaimable -= MIN(file.root.reclaimable, size);
            if (!DyyinCacheRemoveFile(file, job, &size)) {
                [job.skippedFiles addObject:DyyinCacheIdentity(file.snapshot)]; job.skipped++; job.passSkipped++; continue;
            }
            job.bytes -= MIN(job.bytes, size); file.root.bytes -= MIN(file.root.bytes, size);
            job.managedBytes -= MIN(job.managedBytes, size); job.count--;
            job.deletedBytes = DyyinCacheAddBytes(job.deletedBytes, size); job.deletedCount++; job.passDeleted++;
        }
        DyyinCachePublish(job, @"cleaning", NO);
        if (job.deleteIndex >= job.oldest.count) {
            if (job.overflow && (job.passDeleted || job.passSkipped) && DyyinCacheJobCanRemove(job)) {
                job.rootIndex = 0; job.bytes = 0; job.count = 0; job.managedBytes = 0; job.reclaimableBytes = 0;
                job.passDeleted = 0; job.passSkipped = 0; job.deleteIndex = 0; job.overflow = NO; job.scanFinished = NO; [job.oldest removeAllObjects];
                for (DyyinCacheRootV103 *root in job.roots) { root.bytes = 0; root.reclaimable = 0; }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), DyyinCacheQueue, ^{ DyyinCacheStep(job); }); return;
            }
            job.verifying = YES; job.rootIndex = 0; job.bytes = 0; job.count = 0;
            job.managedBytes = 0; job.reclaimableBytes = 0; job.scanFinished = NO;
            [job.oldest removeAllObjects];
            for (DyyinCacheRootV103 *root in job.roots) { root.bytes = 0; root.reclaimable = 0; }
            dispatch_async(DyyinCacheQueue, ^{ DyyinCacheStep(job); }); return;
        }
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC), DyyinCacheQueue, ^{ DyyinCacheDeleteStep(job); });
}
static void DyyinCacheStep(DyyinCacheJobV103 *job) {
    @autoreleasepool {
        if (job.manual && atomic_load_explicit(&DyyinCacheCancelled, memory_order_acquire)) { job.cancelled = YES; DyyinCacheFinish(job); return; }
        CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + (job.remove ? .04 : .06); NSUInteger entries = 0;
        while (job.rootIndex < job.roots.count && entries++ < (job.remove ? 1000 : 12000) && CFAbsoluteTimeGetCurrent() < deadline) {
            DyyinCacheRootV103 *root = job.roots[job.rootIndex];
            if (!job->walker.frames && !DyyinCacheWalkStart(&job->walker, root.descriptor)) { job.incomplete = YES; job.rootIndex++; continue; }
            job->walker.pruneEmpty = job.verifying && DyyinCacheJobCanRemove(job);
            char path[4096]; struct stat st; int parent = -1;
            int result = DyyinCacheWalkNext(&job->walker, NULL, NULL, path, &st, &parent);
            if (!result) { job.incomplete |= job->walker.incomplete; DyyinCacheWalkClose(&job->walker); job.rootIndex++; continue; }
            if (result != 1 || st.st_size < 0) continue;
            uint64_t size = (uint64_t)st.st_size; job.bytes = DyyinCacheAddBytes(job.bytes, size); root.bytes = DyyinCacheAddBytes(root.bytes, size); job.count++;
            if (!job.remove || job.needsSafetyScan) continue;
            NSString *relative = [NSString stringWithUTF8String:path]; if (!relative || DyyinCacheIsPluginConfiguration(relative, job.pluginNames)) continue;
            int kind = DyyinCacheFileKind(root.scope, path); if (!kind) continue;
            if (!job.verifying && [job.skippedFiles containsObject:DyyinCacheIdentity(st)]) continue;
            job.managedBytes = DyyinCacheAddBytes(job.managedBytes, size);
            DyyinCacheFileV103 *file = [DyyinCacheFileV103 new]; file.root = root; file.relative = relative; file.snapshot = st; file.kind = kind;
            file.newestWrite = MAX((double)st.st_mtime, (double)st.st_ctime);
            if (!DyyinCacheIdle(root.scope, file.newestWrite, NSDate.date.timeIntervalSince1970)) continue;
            job.reclaimableBytes = DyyinCacheAddBytes(job.reclaimableBytes, size); root.reclaimable = DyyinCacheAddBytes(root.reclaimable, size);
            if (job.verifying) continue;
            if (job.manual || DyyinCacheOpenAllowed(job)) {
                uint64_t deleted = size;
                if (DyyinCacheRemoveFile(file, job, &deleted)) {
                    job.bytes -= MIN(job.bytes, size); root.bytes -= MIN(root.bytes, size);
                    job.managedBytes -= MIN(job.managedBytes, size); job.count--;
                    job.reclaimableBytes -= MIN(job.reclaimableBytes, size); root.reclaimable -= MIN(root.reclaimable, size);
                    job.deletedBytes = DyyinCacheAddBytes(job.deletedBytes, deleted); job.deletedCount++;
                } else {
                    job.skipped++; [job.skippedFiles addObject:DyyinCacheIdentity(st)];
                }
                continue;
            }
            NSUInteger position = [job.oldest indexOfObject:file inSortedRange:NSMakeRange(0, job.oldest.count) options:NSBinarySearchingInsertionIndex usingComparator:^NSComparisonResult(DyyinCacheFileV103 *a, DyyinCacheFileV103 *b) {
                if (a.newestWrite != b.newestWrite) return a.newestWrite < b.newestWrite ? NSOrderedAscending : NSOrderedDescending;
                return [a.relative compare:b.relative];
            }];
            if (position < 4096) [job.oldest insertObject:file atIndex:position]; else job.overflow = YES;
            if (job.oldest.count > 4096) { [job.oldest removeLastObject]; job.overflow = YES; }
        }
        if (job.rootIndex >= job.roots.count) {
            job.scanFinished = YES;
            if (job.needsSafetyScan) {
                DyyinCachePublish(job, @"scanning", YES);
                BOOL incomplete = NO; job.roots = DyyinCacheRoots(&incomplete);
                job.incomplete = incomplete; job.needsSafetyScan = NO;
                job.rootIndex = 0; job.bytes = 0; job.count = 0; job.managedBytes = 0; job.reclaimableBytes = 0;
                job.scanFinished = NO;
                dispatch_async(DyyinCacheQueue, ^{ DyyinCacheStep(job); }); return;
            }
            if (!job.remove || job.verifying) { DyyinCacheFinish(job); return; }
            DyyinCachePublish(job, @"cleaning", YES); DyyinCacheDeleteStep(job); return;
        }
        DyyinCachePublish(job, job.deletedCount ? @"cleaning" : @"scanning", NO);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (job.remove ? 10 : 1) * NSEC_PER_MSEC), DyyinCacheQueue, ^{ DyyinCacheStep(job); });
}
static void DyyinCacheStart(int mode, NSUInteger generation, NSArray<NSString *> *plugins, void (^completion)(NSDictionary *)) {
    if (DyyinActiveCacheJob) {
        if (plugins.count) {
            NSMutableSet *names = [NSMutableSet setWithArray:DyyinActiveCacheJob.pluginNames ?: @[]];
            [names addObjectsFromArray:plugins]; DyyinActiveCacheJob.pluginNames = names.allObjects;
        }
        if (mode > 0 && !DyyinActiveCacheJob.remove) { DyyinActiveCacheJob.needsSafetyScan = YES; }
        DyyinActiveCacheJob.remove |= mode > 0; DyyinActiveCacheJob.manual |= mode == 2; DyyinActiveCacheJob.byRules |= mode == 1; if (mode >= DyyinCacheEventLaunch) { DyyinActiveCacheJob.activationEvent = mode; DyyinActiveCacheJob.activationGeneration = generation; }
        if (completion) [DyyinActiveCacheJob.completions addObject:[completion copy]];
        DyyinCachePublish(DyyinActiveCacheJob, DyyinActiveCacheJob.scanFinished ? @"cleaning" : @"scanning", YES); return;
    }
    DyyinCacheJobV103 *job = [DyyinCacheJobV103 new]; BOOL incomplete = NO; job.roots = DyyinCacheRoots(&incomplete);
    job.incomplete = incomplete; job.remove = mode > 0; job.manual = mode == 2; job.byRules = mode == 1; job.activationEvent = mode >= DyyinCacheEventLaunch ? mode : DyyinCacheEventNone; job.activationGeneration = generation;
    if (completion) [job.completions addObject:[completion copy]];
    job.pluginNames = plugins;
    DyyinActiveCacheJob = job; DyyinCachePublish(job, @"scanning", YES); DyyinCacheStep(job);
}
static void DyyinCacheRequest(int mode, BOOL refresh, void (^completion)(NSDictionary *)) {
    NSUInteger generation = atomic_load_explicit(&DyyinCacheOpenGeneration, memory_order_relaxed);
    dispatch_async(dispatch_get_main_queue(), ^{
        DyyinInstallCacheCleanerHooks();
        NSArray *plugins = mode ? DyyinCachePluginNames() : @[];
        dispatch_async(DyyinCacheQueue, ^{
            if (!mode && !refresh && !DyyinActiveCacheJob && DyyinLastCacheStatistics && CFAbsoluteTimeGetCurrent() - DyyinCacheLastScan < 30) {
                NSDictionary *snapshot = DyyinLastCacheStatistics;
                if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(snapshot); });
                return;
            }
            DyyinCacheStart(mode, generation, plugins, completion);
        });
    });
}
void DyyinRunCacheMaintenance(void) {
    if (!atomic_load_explicit(&DyyinCacheEnabled, memory_order_relaxed) ||
        (atomic_load_explicit(&DyyinCacheMaxMB, memory_order_relaxed) <= 0 && atomic_load_explicit(&DyyinCacheMaxAge, memory_order_relaxed) <= 0)) return;
    if (atomic_exchange_explicit(&DyyinCachePending, true, memory_order_acq_rel)) return;
    DyyinCacheRequest(1, YES, nil);
}
void DyyinCacheStatistics(void (^completion)(NSDictionary *)) { if (completion) DyyinCacheRequest(0, NO, completion); }
void DyyinRefreshCacheStatistics(void (^completion)(NSDictionary *)) { if (completion) DyyinCacheRequest(0, YES, completion); }
void DyyinCleanHostCache(void (^completion)(NSDictionary *)) {
    if (!atomic_exchange_explicit(&DyyinCacheManualPending, true, memory_order_acq_rel)) atomic_store_explicit(&DyyinCacheCancelled, false, memory_order_release);
    DyyinCacheRequest(2, YES, completion);
}
void DyyinCancelHostCacheCleanup(void) { atomic_store_explicit(&DyyinCacheCancelled, true, memory_order_release); }
static void DyyinCacheOpened(void) {
    atomic_store_explicit(&DyyinCacheForeground, true, memory_order_relaxed);
    int event = DyyinCacheActivationEvent(&DyyinCacheLifecycleState); if (!event) return;
    DyyinCacheCurrentEvent = event;
    NSUInteger generation = ++DyyinCacheOpenGeneration;
    NSString *key = event == DyyinCacheEventLaunch ? @"cache.onLaunch" : @"cache.onReturn";
    if (!DyyinBool(key)) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation != DyyinCacheOpenGeneration || !DyyinBool(key) || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        DyyinShowToast(@"cache", @"正在自动清理缓存", YES, NO);
        DyyinCacheRequest(event, YES, ^(NSDictionary *result) {
            if (generation != DyyinCacheOpenGeneration || !DyyinBool(key) || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
            NSString *message = [NSString stringWithFormat:@"自动清理完成 · 本次已清理 %@", DyyinCacheFormatBytes([result[@"deletedBytes"] unsignedLongLongValue])];
            if (![result[@"deletedCount"] unsignedLongLongValue]) message = @"缓存已检查 · 暂无需要清理的内容";
            if ([result[@"partial"] boolValue]) message = [NSString stringWithFormat:@"本次已清理 %@ · 部分文件已跳过", DyyinCacheFormatBytes([result[@"deletedBytes"] unsignedLongLongValue])];
            DyyinShowToast(@"cache", message, NO, YES);
        });
    });
}
static void DyyinCacheReload(void) {
    double mb = DyyinNumber(@"cache.maxMB"), age = DyyinNumber(@"cache.maxAgeHours");
    atomic_store_explicit(&DyyinCacheMaxMB, isfinite(mb) && mb > 0 ? mb : 0, memory_order_relaxed);
    atomic_store_explicit(&DyyinCacheMaxAge, isfinite(age) && age > 0 ? age : 0, memory_order_relaxed);
    atomic_store_explicit(&DyyinCacheEnabled, DyyinBool(@"cache.enabled"), memory_order_relaxed);
    atomic_store_explicit(&DyyinCacheOnLaunch, DyyinBool(@"cache.onLaunch"), memory_order_relaxed);
    atomic_store_explicit(&DyyinCacheOnReturn, DyyinBool(@"cache.onReturn"), memory_order_relaxed);
    if (DyyinCacheCurrentEvent && !DyyinCacheEventEnabled(DyyinCacheCurrentEvent, DyyinBool(@"cache.onLaunch"), DyyinBool(@"cache.onReturn"))) { DyyinCacheOpenGeneration++; DyyinDismissToast(@"cache"); }
    DyyinRunCacheMaintenance();
}
void DyyinInstallCacheCleanerHooks(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallCacheCleanerHooks(); }); return; }
    static dispatch_once_t once; dispatch_once(&once, ^{
        DyyinCacheQueue = dispatch_queue_create("com.dyyin.cache-maintenance", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
        NSDictionary *stored = [DyyinPreferences() dictionaryForKey:@"cache.lastCleanup"];
        if ([stored[@"date"] isKindOfClass:NSDate.class] && [stored[@"deletedBytes"] isKindOfClass:NSNumber.class] &&
            [stored[@"deletedCount"] isKindOfClass:NSNumber.class]) DyyinLastCacheResult = stored;
        DyyinCacheReload();
        if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) DyyinCacheOpened();
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key = note.userInfo[@"key"]; if (!key.length || [key hasPrefix:@"cache."]) DyyinCacheReload();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DyyinCacheLifecycleState.backgrounded = 1; DyyinCacheOpenGeneration++; atomic_store_explicit(&DyyinCacheForeground, false, memory_order_relaxed); DyyinDismissToast(@"cache"); DyyinRunCacheMaintenance(); }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DyyinCacheOpened(); dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ DyyinRunCacheMaintenance(); }); }];
        DyyinCacheTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(DyyinCacheTimer, dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_SEC), 300 * NSEC_PER_SEC, 30 * NSEC_PER_SEC);
        dispatch_source_set_event_handler(DyyinCacheTimer, ^{ DyyinRunCacheMaintenance(); }); dispatch_resume(DyyinCacheTimer);
    });
}
