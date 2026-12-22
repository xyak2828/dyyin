// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinAudioBoost.h"
#import "DyyinAudioPlaybackScope.h"
#import "DyyinCore.h"
#import "DyyinSymbolRebind.h"
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <dlfcn.h>
#import <pthread.h>
#import <stdatomic.h>
#import <stdlib.h>

struct DyyinAudioBoostPlaybackContext {
    atomic_uint_fast64_t authorization;
    atomic_flag processing;
    atomic_bool resetRequested;
    uint64_t renderAuthorization;
    DyyinPCMState pcm;
};

static atomic_uint DyyinABPercent;
static atomic_ulong DyyinABProcessed,DyyinABCallbacks,DyyinABStarts;
static atomic_uint_fast64_t DyyinABMeasurement;
static atomic_uint DyyinABRunningOutputs;
static atomic_bool DyyinABUntrackedOutput;
static BOOL DyyinABInstalled;

typedef struct DyyinABUnit DyyinABUnit;
typedef struct DyyinABContext {
    DyyinABUnit *unit;
    AURenderCallbackStruct producer;
    atomic_bool active;
    DyyinAudioBoostPlaybackContext playback;
    struct DyyinABContext *next;
} DyyinABContext;
struct DyyinABUnit {
    AudioUnit handle;
    atomic_bool started, tainted;
    atomic_uint readers;
    atomic_uint_fast64_t revision, format;
    DyyinABContext *contexts;
    struct DyyinABUnit *next;
};
static DyyinABUnit *DyyinABUnits, *DyyinABRetired;
static pthread_mutex_t DyyinABLock=PTHREAD_MUTEX_INITIALIZER;
static OSStatus (*DyyinABOriginalSet)(AudioUnit,AudioUnitPropertyID,AudioUnitScope,AudioUnitElement,const void *,UInt32);
static OSStatus (*DyyinABOriginalStart)(AudioUnit);
static OSStatus (*DyyinABOriginalStop)(AudioUnit);
static OSStatus (*DyyinABOriginalDispose)(AudioComponentInstance);
static uint64_t DyyinABPCMFormat(AudioStreamBasicDescription f) {
    if (f.mFormatID!=kAudioFormatLinearPCM || !isfinite(f.mSampleRate) || f.mSampleRate<8000 || f.mSampleRate>192000 ||
        f.mFormatFlags&(kAudioFormatFlagIsBigEndian|kAudioFormatFlagIsAlignedHigh) || !(f.mFormatFlags&kAudioFormatFlagIsPacked)) return 0;
    DyyinPCMKind kind=DyyinPCMInvalid;
    if ((f.mFormatFlags&kAudioFormatFlagIsFloat) && f.mBitsPerChannel==32) kind=DyyinPCMFloat32;
    else if (!(f.mFormatFlags&kAudioFormatFlagIsFloat) && (f.mFormatFlags&kAudioFormatFlagIsSignedInteger)) {
        if (f.mBitsPerChannel==16) kind=DyyinPCMInt16;
        if (f.mBitsPerChannel==32) kind=DyyinPCMInt32;
    }
    unsigned sampleBytes=f.mBitsPerChannel/8;
    if (!sampleBytes || (f.mBytesPerFrame!=sampleBytes && f.mBytesPerFrame!=sampleBytes*f.mChannelsPerFrame)) return 0;
    return DyyinPCMFormat(kind,f.mChannelsPerFrame,(unsigned)f.mSampleRate);
}

static void DyyinABInitPlayback(DyyinAudioBoostPlaybackContext *context) {
    atomic_init(&context->authorization,0);
    atomic_init(&context->resetRequested,true);
    atomic_flag_clear(&context->processing);
    DyyinPCMReset(&context->pcm);
}
static void DyyinABRefresh(void) {
    double value=DyyinNumber(@"playback.audioBoost");
    unsigned percent=isfinite(value) && value>=30 && value<=300 && floor(value)==value ? (unsigned)value : 0;
    if (atomic_exchange_explicit(&DyyinABPercent,percent,memory_order_acq_rel)!=percent)
        atomic_store_explicit(&DyyinABMeasurement,0,memory_order_relaxed);
}
DyyinAudioBoostPlaybackContext *DyyinAudioBoostCreatePlaybackContext(void) {
    DyyinInstallAudioBoostHooks();
    DyyinAudioBoostPlaybackContext *context=calloc(1,sizeof(*context));
    if (context) DyyinABInitPlayback(context);
    return context;
}
BOOL DyyinAudioBoostSetPlaybackActive(DyyinAudioBoostPlaybackContext *context,BOOL consumerPlayback) {
    if (!context) return NO;
    atomic_store_explicit(&context->authorization,0,memory_order_release);
    atomic_store_explicit(&context->resetRequested,true,memory_order_release);
    uint64_t token=consumerPlayback && NSThread.isMainThread ? DyyinAudioPlaybackScopeToken() : 0;
    atomic_store_explicit(&context->authorization,token,memory_order_release);
    return token!=0;
}
void DyyinAudioBoostDestroyPlaybackContext(DyyinAudioBoostPlaybackContext *context) {
    free(context);
}
BOOL DyyinAudioBoostProcessPlaybackPCM(DyyinAudioBoostPlaybackContext *context,uint64_t format,
    DyyinPCMBuffer *buffers,unsigned count,unsigned frames) {
    if (!context || atomic_flag_test_and_set_explicit(&context->processing,memory_order_acquire)) return NO;
    uint64_t authorization=atomic_load_explicit(&context->authorization,memory_order_acquire);
    unsigned percent=atomic_load_explicit(&DyyinABPercent,memory_order_acquire);
    BOOL allowed=authorization && authorization==DyyinAudioPlaybackScopeToken();
    BOOL reset=atomic_exchange_explicit(&context->resetRequested,false,memory_order_acq_rel);
    if (reset || !allowed || !percent || authorization!=context->renderAuthorization) DyyinPCMReset(&context->pcm);
    context->renderAuthorization=allowed ? authorization : 0;
    BOOL processed=allowed && DyyinPCMProcess(&context->pcm,format,buffers,count,frames,percent);
    if (processed) {
        atomic_fetch_add_explicit(&DyyinABProcessed,frames,memory_order_relaxed);
        if (context->pcm.inputEnergy>1e-12 && isfinite(context->pcm.inputEnergy) && isfinite(context->pcm.outputEnergy)) {
            uint64_t ratio=(uint64_t)llrint(fmin(16,sqrt(context->pcm.outputEnergy/context->pcm.inputEnergy))*1000);
            uint64_t compressed=(uint64_t)context->pcm.limitedFrames*1000/frames;
            atomic_store_explicit(&DyyinABMeasurement,ratio|(compressed<<16)|((uint64_t)percent<<32),memory_order_relaxed);
        }
    }
    atomic_flag_clear_explicit(&context->processing,memory_order_release);
    return processed;
}

static OSStatus DyyinABRender(void *ref,AudioUnitRenderActionFlags *flags,const AudioTimeStamp *time,
    UInt32 bus,UInt32 frames,AudioBufferList *data) {
    DyyinABContext *context=ref;
    DyyinABUnit *unit=context->unit;
    atomic_fetch_add_explicit(&unit->readers,1,memory_order_acq_rel);
    atomic_fetch_add_explicit(&DyyinABCallbacks,1,memory_order_relaxed);
    uint64_t token=DyyinAudioPlaybackScopeToken();
    uint64_t revision=atomic_load_explicit(&unit->revision,memory_order_acquire);
    uint64_t format=atomic_load_explicit(&unit->format,memory_order_acquire);
    OSStatus status=context->producer.inputProc(context->producer.inputProcRefCon,flags,time,bus,frames,data);
    BOOL allowed=token && token==DyyinAudioPlaybackScopeToken() &&
        revision==atomic_load_explicit(&unit->revision,memory_order_acquire) && format &&
        atomic_load_explicit(&unit->started,memory_order_acquire) &&
        !atomic_load_explicit(&unit->tainted,memory_order_acquire) &&
        atomic_load_explicit(&context->active,memory_order_acquire) &&
        atomic_load_explicit(&DyyinABRunningOutputs,memory_order_acquire)==1 &&
        !atomic_load_explicit(&DyyinABUntrackedOutput,memory_order_acquire);
    if (!atomic_load_explicit(&DyyinABPercent,memory_order_acquire) || status!=noErr || bus!=0 || !allowed || !data || data->mNumberBuffers<1 || data->mNumberBuffers>8 ||
        (flags && (*flags&kAudioUnitRenderAction_OutputIsSilence))) {
        atomic_store_explicit(&context->playback.resetRequested,true,memory_order_release);
        atomic_fetch_sub_explicit(&unit->readers,1,memory_order_release);
        return status;
    }
    DyyinPCMBuffer buffers[8];
    for (UInt32 i=0;i<data->mNumberBuffers;i++)
        buffers[i]=(DyyinPCMBuffer){data->mBuffers[i].mData,data->mBuffers[i].mDataByteSize,data->mBuffers[i].mNumberChannels};
    atomic_store_explicit(&context->playback.authorization,token,memory_order_release);
    DyyinAudioBoostProcessPlaybackPCM(&context->playback,format,buffers,data->mNumberBuffers,frames);
    atomic_fetch_sub_explicit(&unit->readers,1,memory_order_release);
    return status;
}
static BOOL DyyinABDescription(AudioUnit unit,AudioComponentDescription *description) {
    AudioComponent component=AudioComponentInstanceGetComponent(unit);
    return component && AudioComponentGetDescription(component,description)==noErr && description->componentType==kAudioUnitType_Output;
}

static void DyyinABSweep(void) {
    DyyinABUnit **link=&DyyinABRetired;
    while (*link) {
        DyyinABUnit *unit=*link;
        if (atomic_load_explicit(&unit->readers,memory_order_acquire)) { link=&unit->next;continue; }
        *link=unit->next;
        while (unit->contexts) { DyyinABContext *c=unit->contexts;unit->contexts=c->next;free(c); }
        free(unit);
    }
}

static DyyinABUnit *DyyinABFind(AudioUnit handle,BOOL create) {
    DyyinABSweep();
    for (DyyinABUnit *unit=DyyinABUnits;unit;unit=unit->next) if (unit->handle==handle) return unit;
    AudioComponentDescription description={0};
    if (!create || !DyyinABDescription(handle,&description)) return NULL;
    DyyinABUnit *unit=calloc(1,sizeof(*unit));if (!unit) return NULL;
    unit->handle=handle;
    atomic_init(&unit->started,false);atomic_init(&unit->tainted,false);
    atomic_init(&unit->readers,0);atomic_init(&unit->revision,1);atomic_init(&unit->format,0);
    unit->next=DyyinABUnits;DyyinABUnits=unit;return unit;
}
static void DyyinABSuspend(DyyinABUnit *unit) {
    atomic_fetch_add_explicit(&unit->revision,1,memory_order_acq_rel);
    atomic_store_explicit(&unit->format,0,memory_order_release);
}
static uint64_t DyyinABReadFormat(DyyinABUnit *unit) {
    AudioComponentDescription description={0};
    if (atomic_load_explicit(&unit->tainted,memory_order_acquire) ||
        !DyyinABDescription(unit->handle,&description) || description.componentSubType!=kAudioUnitSubType_RemoteIO) return 0;
    UInt32 input=1,output=0,size=sizeof(UInt32);
    if (AudioUnitGetProperty(unit->handle,kAudioOutputUnitProperty_EnableIO,kAudioUnitScope_Input,1,&input,&size)!=noErr || size!=sizeof(input)) return 0;
    if (input) { atomic_store_explicit(&unit->tainted,true,memory_order_release);return 0; }
    size=sizeof(UInt32);
    if (AudioUnitGetProperty(unit->handle,kAudioOutputUnitProperty_EnableIO,kAudioUnitScope_Output,0,&output,&size)!=noErr || size!=sizeof(output) || !output) return 0;
    AudioStreamBasicDescription format={0};size=sizeof(format);
    if (AudioUnitGetProperty(unit->handle,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Input,0,&format,&size)!=noErr || size!=sizeof(format)) return 0;
    return DyyinABPCMFormat(format);
}
static void DyyinABMarkStarted(DyyinABUnit *unit,BOOL started) {
    BOOL old=atomic_load_explicit(&unit->started,memory_order_acquire);
    if (started && !old) atomic_fetch_add_explicit(&DyyinABRunningOutputs,1,memory_order_acq_rel);
    atomic_store_explicit(&unit->started,started,memory_order_release);
    if (!started && old) atomic_fetch_sub_explicit(&DyyinABRunningOutputs,1,memory_order_acq_rel);
}
static OSStatus DyyinABSet(AudioUnit handle,AudioUnitPropertyID property,AudioUnitScope scope,
    AudioUnitElement element,const void *data,UInt32 size) {
    DyyinABRefresh();
    BOOL callback=property==kAudioUnitProperty_SetRenderCallback && element==0 &&
        (scope==kAudioUnitScope_Input || scope==kAudioUnitScope_Global) && data && size==sizeof(AURenderCallbackStruct);
    BOOL mayWrap=atomic_load_explicit(&DyyinABPercent,memory_order_acquire)>0 && DyyinAudioPlaybackAllowsRegistration();
    BOOL config=property==kAudioUnitProperty_StreamFormat || property==kAudioOutputUnitProperty_EnableIO;
    UInt32 enableValue=0;
    if (property==kAudioOutputUnitProperty_EnableIO && data && size==sizeof(enableValue)) memcpy(&enableValue,data,sizeof(enableValue));
    if (!callback && !config) return DyyinABOriginalSet(handle,property,scope,element,data,size);
    pthread_mutex_lock(&DyyinABLock);
    BOOL inputEnabled=property==kAudioOutputUnitProperty_EnableIO && scope==kAudioUnitScope_Input && element==1 && enableValue;
    DyyinABUnit *unit=DyyinABFind(handle,mayWrap || inputEnabled);
    if (unit) DyyinABSuspend(unit);
    if (unit && inputEnabled) atomic_store_explicit(&unit->tainted,true,memory_order_release);
    uint64_t format=unit && callback && mayWrap ? DyyinABReadFormat(unit) : 0;
    AURenderCallbackStruct nativeCallback={0};
    if (callback && !mayWrap) {
        memcpy(&nativeCallback,data,sizeof(nativeCallback));

        if (nativeCallback.inputProc==DyyinABRender) {
            for (DyyinABUnit *owner=DyyinABUnits;owner && nativeCallback.inputProc==DyyinABRender;owner=owner->next) {
                for (DyyinABContext *old=owner->contexts;old;old=old->next) {
                    if (nativeCallback.inputProcRefCon!=old) continue;
                    nativeCallback=old->producer;
                    data=&nativeCallback;
                    break;
                }
            }
        }
    }
    pthread_mutex_unlock(&DyyinABLock);
    DyyinABContext *context=NULL;
    AURenderCallbackStruct wrapped={0};
    if (callback) {
        memcpy(&wrapped,data,sizeof(wrapped));
        if (wrapped.inputProc && wrapped.inputProc!=DyyinABRender && format && DyyinAudioPlaybackAllowsRegistration()) {
            context=calloc(1,sizeof(*context));
            if (context) {
                context->unit=unit;context->producer=wrapped;
                atomic_init(&context->active,false);DyyinABInitPlayback(&context->playback);
                wrapped=(AURenderCallbackStruct){DyyinABRender,context};
            }
        }
    }
    OSStatus status=DyyinABOriginalSet(handle,property,scope,element,context ? &wrapped : data,size);
    pthread_mutex_lock(&DyyinABLock);
    if (unit) {
        if (status==noErr && callback) {
            for (DyyinABContext *c=unit->contexts;c;c=c->next) atomic_store_explicit(&c->active,false,memory_order_release);
            if (context) {
                context->next=unit->contexts;unit->contexts=context;
                atomic_store_explicit(&context->active,true,memory_order_release);
            } else if (wrapped.inputProc==DyyinABRender) {

                for (DyyinABContext *c=unit->contexts;c;c=c->next)
                    if (c==wrapped.inputProcRefCon) atomic_store_explicit(&c->active,true,memory_order_release);
            }
        }

        if (status==noErr && (mayWrap || (!callback && unit->contexts)))
            atomic_store_explicit(&unit->format,DyyinABReadFormat(unit),memory_order_release);
    }
    pthread_mutex_unlock(&DyyinABLock);
    if (status!=noErr) free(context);
    return status;
}
static OSStatus DyyinABStart(AudioUnit handle) {
    DyyinABRefresh();
    pthread_mutex_lock(&DyyinABLock);
    DyyinABUnit *unit=DyyinABFind(handle,YES);
    if (unit) DyyinABSuspend(unit);
    BOOL mayWrap=atomic_load_explicit(&DyyinABPercent,memory_order_acquire)>0 && DyyinAudioPlaybackAllowsRegistration();
    uint64_t format=unit && mayWrap ? DyyinABReadFormat(unit) : 0;
    BOOL wasStarted=unit && atomic_load_explicit(&unit->started,memory_order_acquire);

    if (unit) DyyinABMarkStarted(unit,YES);
    else atomic_store_explicit(&DyyinABUntrackedOutput,true,memory_order_release);
    pthread_mutex_unlock(&DyyinABLock);
    if (format && atomic_load_explicit(&DyyinABPercent,memory_order_acquire)>0 && DyyinAudioPlaybackAllowsRegistration()) {
        for (unsigned i=0;i<2;i++) {
            AudioUnitScope scope=i ? kAudioUnitScope_Global : kAudioUnitScope_Input;
            AURenderCallbackStruct callback={0};UInt32 size=sizeof(callback);
            if (AudioUnitGetProperty(handle,kAudioUnitProperty_SetRenderCallback,scope,0,&callback,&size)!=noErr ||
                size!=sizeof(callback) || !callback.inputProc) continue;
            if (callback.inputProc!=DyyinABRender) DyyinABSet(handle,kAudioUnitProperty_SetRenderCallback,scope,0,&callback,size);
            break;
        }
    }
    OSStatus status=DyyinABOriginalStart(handle);
    pthread_mutex_lock(&DyyinABLock);
    if (unit) {
        if (status==noErr) {
            atomic_fetch_add_explicit(&DyyinABStarts,1,memory_order_relaxed);
            // 转场期间重启已接入的输出也要更新格式，恢复前台后才能继续处理。
            atomic_store_explicit(&unit->format,unit->contexts ? DyyinABReadFormat(unit) : 0,memory_order_release);
        }
        else { DyyinABSuspend(unit);DyyinABMarkStarted(unit,wasStarted); }
    }
    pthread_mutex_unlock(&DyyinABLock);
    return status;
}
static OSStatus DyyinABStop(AudioUnit handle) {
    pthread_mutex_lock(&DyyinABLock);
    DyyinABUnit *unit=DyyinABFind(handle,NO);
    if (unit) DyyinABSuspend(unit);
    pthread_mutex_unlock(&DyyinABLock);
    OSStatus status=DyyinABOriginalStop(handle);
    pthread_mutex_lock(&DyyinABLock);
    if (unit && status==noErr) DyyinABMarkStarted(unit,NO);
    pthread_mutex_unlock(&DyyinABLock);
    return status;
}
static OSStatus DyyinABDispose(AudioComponentInstance handle) {
    pthread_mutex_lock(&DyyinABLock);
    DyyinABUnit *unit=DyyinABFind(handle,NO);
    if (unit) {
        DyyinABSuspend(unit);

        DyyinABUnit **link=&DyyinABUnits;
        while (*link && *link!=unit) link=&(*link)->next;
        if (*link) *link=unit->next;
    }
    pthread_mutex_unlock(&DyyinABLock);
    OSStatus status=DyyinABOriginalDispose(handle);
    if (!unit) return status;
    pthread_mutex_lock(&DyyinABLock);
    if (status!=noErr) {
        unit->next=DyyinABUnits;DyyinABUnits=unit;
    } else {
        DyyinABMarkStarted(unit,NO);
        unit->next=DyyinABRetired;DyyinABRetired=unit;
        DyyinABSweep();
    }
    pthread_mutex_unlock(&DyyinABLock);
    return status;
}
void DyyinInstallAudioBoostEarlyHooks(void) {
    DyyinABRefresh();
    if (!atomic_load_explicit(&DyyinABPercent,memory_order_acquire)) return;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DyyinABOriginalSet=dlsym(RTLD_DEFAULT,"AudioUnitSetProperty");
        DyyinABOriginalStart=dlsym(RTLD_DEFAULT,"AudioOutputUnitStart");
        DyyinABOriginalStop=dlsym(RTLD_DEFAULT,"AudioOutputUnitStop");
        DyyinABOriginalDispose=dlsym(RTLD_DEFAULT,"AudioComponentInstanceDispose");
        if (!DyyinABOriginalSet || !DyyinABOriginalStart || !DyyinABOriginalStop || !DyyinABOriginalDispose) return;
        struct dyyin_rebinding bindings[]={
            {"AudioUnitSetProperty",DyyinABSet,NULL},{"AudioOutputUnitStart",DyyinABStart,NULL},
            {"AudioOutputUnitStop",DyyinABStop,NULL},{"AudioComponentInstanceDispose",DyyinABDispose,NULL}};
        DyyinABInstalled=dyyin_rebind_symbols(bindings,sizeof(bindings)/sizeof(*bindings))==0;
    });
}
void DyyinInstallAudioBoostHooks(void) {
    DyyinInstallAudioBoostEarlyHooks();
    if (!atomic_load_explicit(&DyyinABPercent,memory_order_acquire)) return;
    DyyinInstallAudioPlaybackScope();
    static dispatch_once_t once;
    dispatch_once(&once,^{
        for (NSNotificationName name in @[AVAudioSessionMediaServicesWereLostNotification,AVAudioSessionMediaServicesWereResetNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(__unused NSNotification *note) {

                pthread_mutex_lock(&DyyinABLock);
                for (DyyinABUnit *unit=DyyinABUnits;unit;unit=unit->next) { DyyinABSuspend(unit);DyyinABMarkStarted(unit,NO); }
                pthread_mutex_unlock(&DyyinABLock);
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (!key.length || [key isEqual:@"playback.audioBoost"]) {
                DyyinABRefresh();
                if (atomic_load_explicit(&DyyinABPercent,memory_order_acquire)) {
                    DyyinInstallAudioBoostEarlyHooks();
                    DyyinInstallAudioPlaybackScope();
                }
            }
        }];
    });
    DyyinABRefresh();
}
void DyyinInstallAudioBoost(void) { DyyinInstallAudioBoostHooks(); }
NSString *DyyinAudioBoostStatus(void) {
    unsigned percent=atomic_load_explicit(&DyyinABPercent,memory_order_relaxed);
    if (!percent) return @"声音增强已关闭；原生音频保持原样。";
    struct dyyin_rebinding_status binding={0};
    dyyin_rebinding_status_for_name("AudioOutputUnitStart",&binding);
    unsigned long frames=atomic_load_explicit(&DyyinABProcessed,memory_order_relaxed);
    uint64_t measurement=atomic_load_explicit(&DyyinABMeasurement,memory_order_relaxed);
    BOOL measured=(unsigned)(measurement>>32)==percent && (measurement&65535)>0;
    NSString *detail=measured ? [NSString stringWithFormat:@"最近片段：采样幅度约 %.2f 倍（%+.1f dB），压缩约 %.1f%% 的帧",
        (measurement&65535)/1000.0,20*log10((measurement&65535)/1000.0),((measurement>>16)&65535)/10.0] : @"等待支持的非静音播放 PCM";
    unsigned long callbacks=atomic_load_explicit(&DyyinABCallbacks,memory_order_relaxed);
    unsigned long starts=atomic_load_explicit(&DyyinABStarts,memory_order_relaxed);
    unsigned running=atomic_load_explicit(&DyyinABRunningOutputs,memory_order_relaxed);
    NSString *state=DyyinABInstalled && binding.successful_writes ? DyyinAudioPlaybackScopeStatus() : @"尚未接入音频输出";
    if (!measured && !callbacks) detail=starts ? @"尚无播放回调，请切换视频后复查" : @"等待播放器启动，首次开启可重新打开抖音";
    else if (!measured && running>1) detail=@"多个输出同时活动，保留原声";
    return [NSString stringWithFormat:@"增强档位：+%u%%（目标 %.2f 倍）\n%@\n%@\n本次启动累计：%lu 帧\n输出启动：%lu 次，当前活动：%u\n音频回调：%lu 次，输出接入点：%lu\n\n自动连接前台视频和非互动直播的独占 RemoteIO 输出。草稿、录音、拍摄、编辑及语音通话保留原声。其他输出可能不支持。打开设置时播放可能暂停，请对照累计帧数和最近片段判断。",
        percent,1+percent/100.0,state,detail,frames,starts,running,callbacks,(unsigned long)binding.successful_writes];
}
