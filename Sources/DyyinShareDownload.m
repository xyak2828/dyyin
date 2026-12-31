// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinShareMediaRequest.h"
#import "DyyinShareDownload.h"
#import "DyyinShareMediaSaver.h"
#import "DyyinShareParserModel.h"
#import "DyyinCore.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>

static NSMutableDictionary *DyyinShareDownloads;
@interface DyyinShareDownloadJob : NSObject
@property(nonatomic,copy) NSString *key,*channel,*token;
@property(nonatomic,strong) DyyinShareMediaSaver *media;
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSURLSessionDownloadTask *download;
@property(nonatomic,strong) NSURL *directory,*file;
@property(nonatomic) BOOL cancelled,finished,presenting,exportRetryScheduled;
@property(nonatomic) NSUInteger presentationAttempts;
- (void)cancel;
- (void)presentExport;
@end
@implementation DyyinShareDownloadJob
- (void)releaseJob {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self.session finishTasksAndInvalidate]; self.session=nil; self.download=nil; self.media=nil;
    if (self.directory) [[NSFileManager defaultManager] removeItemAtURL:self.directory error:nil];
    self.file=nil; self.directory=nil;
    [DyyinShareDownloads removeObjectForKey:self.key];
}
- (void)cancel {
    if (self.cancelled || self.finished) return;
    self.cancelled=YES;
    [self.media cancel]; [self.download cancel];
    if (self.file) [self musicFailed:@"背景音乐下载已停止"];
}
- (void)beginMedia:(NSDictionary *)result indexes:(NSIndexSet *)indexes {
    NSUInteger total=indexes ? indexes.count : DyyinShareParserMediaItems(result).count;
    __weak typeof(self) weakSelf=self;
    DyyinBeginProgressToast(self.channel,self.token,[NSString stringWithFormat:@"正在下载 · %lu 项",(unsigned long)total],^{ [weakSelf cancel]; });
    self.media=[DyyinShareMediaSaver saveResult:result indexes:indexes progress:^(NSUInteger completed,NSUInteger count,NSString *phase,double fraction) {
        DyyinShareDownloadJob *job=weakSelf; if (!job || job.finished) return;
        NSString *message=phase.length ? phase : [NSString stringWithFormat:@"正在保存到相册 · %lu/%lu 项",(unsigned long)completed+1,(unsigned long)count];
        if (fraction>=0) DyyinUpdateProgressToast(job.channel,job.token,message,fraction);
        else DyyinShowProgressToast(job.channel,job.token,message,^{ [weakSelf cancel]; });
    } completion:^(NSDictionary *summary) {
        DyyinShareDownloadJob *job=weakSelf; if (!job || job.finished) return;
        job.finished=YES;
        NSUInteger saved=[summary[@"saved"] unsignedIntegerValue],failed=[summary[@"failed"] unsignedIntegerValue];
        BOOL cancelled=[summary[@"cancelled"] boolValue];
        BOOL success=saved==total && !failed && ![summary[@"degraded"] unsignedIntegerValue] && !cancelled;
        NSUInteger live=[summary[@"liveSaved"] unsignedIntegerValue],fallback=[summary[@"liveFallbacks"] unsignedIntegerValue];
        NSString *detail=live==saved && live>0 ? [NSString stringWithFormat:@"%lu 张实况照片",(unsigned long)live] :
            (live ? [NSString stringWithFormat:@"%lu 项（含 %lu 张实况）",(unsigned long)saved,(unsigned long)live] : [NSString stringWithFormat:@"%lu 项",(unsigned long)saved]);
        NSString *message;
        if (cancelled) message=[NSString stringWithFormat:@"已停止 · 已保存 %@",detail];
        else if (success) message=[NSString stringWithFormat:@"已保存 %@到相册",detail];
        else if (saved) message=[NSString stringWithFormat:@"已保存 %@ · %lu 项未完成",detail,(unsigned long)(total-saved)];
        else message=[summary[@"errors"] firstObject] ?: @"保存失败，请检查相册权限或重新解析后重试";
        if (fallback) message=[message stringByAppendingFormat:@" · %lu 项仅保存静态封面",(unsigned long)fallback];
        DyyinFinishProgressToast(job.channel,job.token,message,success); [job releaseJob];
    }];
}
- (void)musicFailed:(NSString *)message {
    if (self.finished) return; self.finished=YES;
    DyyinFinishProgressToast(self.channel,self.token,self.cancelled ? @"背景音乐下载已停止" : message,NO);
    [self releaseJob];
}
- (void)beginMusic:(NSDictionary *)result {
    NSString *url=result[@"music"];
    NSString *filename=DyyinShareParserMusicFilename(result);
    self.directory=[[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES] URLByAppendingPathComponent:[@"dyyin-music-" stringByAppendingString:self.token] isDirectory:YES];
    NSError *error=nil;
    [[NSFileManager defaultManager] createDirectoryAtURL:self.directory withIntermediateDirectories:YES attributes:nil error:&error];
    if (error) { [self musicFailed:@"无法创建音乐保存目录"]; return; }
    NSURLSessionConfiguration *configuration=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.timeoutIntervalForRequest=30; configuration.timeoutIntervalForResource=120;
    self.session=[NSURLSession sessionWithConfiguration:configuration];
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    DyyinShareApplyMediaHeaders(request);
    __weak typeof(self) weakSelf=self;
    DyyinBeginProgressToast(self.channel,self.token,@"正在下载背景音乐…",^{ [weakSelf cancel]; });
    NSURL *destination=[self.directory URLByAppendingPathComponent:filename];
    self.download=[self.session downloadTaskWithRequest:request completionHandler:^(NSURL *location,NSURLResponse *response,NSError *failure) {
        NSHTTPURLResponse *http=[response isKindOfClass:NSHTTPURLResponse.class] ? (id)response : nil;
        NSError *fileError=failure;
        BOOL valid=location && http.statusCode>=200 && http.statusCode<300;
        if (valid && !failure) valid=[[NSFileManager defaultManager] moveItemAtURL:location toURL:destination error:&fileError];

        BOOL mp3=NO;
        if (valid && !fileError) {
            AVURLAsset *asset=[AVURLAsset URLAssetWithURL:destination options:nil];
            for (AVAssetTrack *track in [asset tracksWithMediaType:AVMediaTypeAudio]) {
                for (id raw in track.formatDescriptions) {
                    const AudioStreamBasicDescription *format=CMAudioFormatDescriptionGetStreamBasicDescription((__bridge CMAudioFormatDescriptionRef)raw);
                    if (format && format->mFormatID==kAudioFormatMPEGLayer3) mp3=YES;
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(),^{
            DyyinShareDownloadJob *job=weakSelf; if (!job) return;
            if (job.cancelled) { [job musicFailed:@"背景音乐下载已停止"]; return; }
            if (!valid || fileError || !mp3) {
                [job musicFailed:fileError.localizedDescription ?: (valid ? @"音乐源未返回有效 MP3 文件，请重新解析后重试" : @"背景音乐下载失败，请重新解析后重试")]; return;
            }
            job.file=destination;
            DyyinFinishProgressToast(job.channel,job.token,@"背景音乐下载完成",YES);
            [NSNotificationCenter.defaultCenter addObserver:job selector:@selector(becameActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
            [job presentExport];
        });
    }];
    self.download.priority=NSURLSessionTaskPriorityHigh; [self.download resume];
}
- (void)becameActive:(NSNotification *)notification { self.presentationAttempts=0; [self presentExport]; }
- (void)presentExport {
    if (!self.file || self.presenting || self.finished || self.cancelled) return;
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    UIViewController *host=DyyinTopController();
    if (!host.viewIfLoaded.window || host.isBeingDismissed || host.isBeingPresented || host.transitionCoordinator || host.presentedViewController || [host isKindOfClass:UIAlertController.class] || [host isKindOfClass:UIActivityViewController.class]) {

        self.presentationAttempts++;
        NSTimeInterval delay=self.presentationAttempts<20 ? .25 : 2.0;
        if (!self.exportRetryScheduled) {
            self.exportRetryScheduled=YES;
            __weak typeof(self) weakSelf=self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                DyyinShareDownloadJob *job=weakSelf;
                job.exportRetryScheduled=NO; [job presentExport];
            });
        }
        return;
    }
    self.presenting=YES;
    UIActivityViewController *activity=[[UIActivityViewController alloc] initWithActivityItems:@[self.file] applicationActivities:nil];
    activity.overrideUserInterfaceStyle=DyyinInterfaceStyle();
    __weak typeof(self) weakSelf=self;
    activity.completionWithItemsHandler=^(__unused UIActivityType type,__unused BOOL completed,__unused NSArray *items,__unused NSError *error) {
        DyyinShareDownloadJob *job=weakSelf; job.finished=YES; [job releaseJob];
    };
    activity.popoverPresentationController.sourceView=host.view;
    activity.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(host.view.bounds),CGRectGetMidY(host.view.bounds),1,1);
    [host presentViewController:activity animated:YES completion:nil];
}
@end
static DyyinShareDownloadJob *DyyinShareCreateJob(NSString *key) {
    NSCAssert(NSThread.isMainThread,@"Downloads start on main queue");
    if (!DyyinShareDownloads) DyyinShareDownloads=[NSMutableDictionary new];
    if (DyyinShareDownloads[key]) { DyyinToast(@"该文件正在下载或等待保存"); return nil; }
    DyyinShareDownloadJob *job=[DyyinShareDownloadJob new]; job.key=key; job.token=NSUUID.UUID.UUIDString;
    job.channel=[@"share.download." stringByAppendingString:job.token]; DyyinShareDownloads[key]=job;
    return job;
}
BOOL DyyinShareDownloadMedia(NSDictionary *result,NSIndexSet *indexes) {
    NSArray *items=DyyinShareParserMediaItems(result);
    if (!items.count || (indexes && (!indexes.count || indexes.lastIndex>=items.count))) {
        DyyinToast(@"没有可保存的媒体，请在当前作品重新打开解析"); return NO;
    }
    NSMutableArray *selected=[NSMutableArray new];
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index,BOOL *stop) { [selected addObject:[NSString stringWithFormat:@"%lu",(unsigned long)index]]; }];
    NSString *selection=indexes ? [selected componentsJoinedByString:@","] : @"all";
    NSMutableArray *selectedURLs=[NSMutableArray new];
    if (indexes) [indexes enumerateIndexesUsingBlock:^(NSUInteger index,BOOL *stop) {
        NSDictionary *item=items[index];
        [selectedURLs addObject:item[@"videoURL"] ?: item[@"imageURL"] ?: @""];
    }]; else for (NSDictionary *item in items) [selectedURLs addObject:item[@"videoURL"] ?: item[@"imageURL"] ?: @""];
    NSString *key=[NSString stringWithFormat:@"media:%@:%@:%@",result[@"source"] ?: @"",selection,[selectedURLs componentsJoinedByString:@"|"]];
    DyyinShareDownloadJob *job=DyyinShareCreateJob(key); if (!job) return NO;
    [job beginMedia:[result copy] indexes:[indexes copy]]; return YES;
}
BOOL DyyinShareDownloadMusic(NSDictionary *result) {
    NSString *value=[result[@"music"] isKindOfClass:NSString.class] ? result[@"music"] : @"";
    NSURL *url=[NSURL URLWithString:value];
    if (!url.host.length || ![@[@"http",@"https"] containsObject:url.scheme.lowercaseString]) { DyyinToast(@"未取得有效的背景音乐链接"); return NO; }
    DyyinShareDownloadJob *job=DyyinShareCreateJob([@"music:" stringByAppendingString:value]); if (!job) return NO;
    [job beginMusic:[result copy]]; return YES;
}
