// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveRoomPlayerProbe.h"
#import "DyyinLiveRoomContext.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

static BOOL DyyinRoomPlayerProbeType(const char *type,char expected) {
    if (!type) return NO;
    while (*type && strchr("rnNoORV",*type)) type++;
    if (expected=='B') return !strcmp(type,"B") || !strcmp(type,"c") || !strcmp(type,"C");
    if (expected=='Q') return !strcmp(type,"Q") || !strcmp(type,"q");
    return expected=='@' ? type[0]=='@' && type[1]!='?' : type[0]==expected && !type[1];
}
static BOOL DyyinRoomPlayerProbeCan(id object,NSString *name,char result,const char *arguments) {
    if (!object) return NO;
    @try {
        SEL selector=NSSelectorFromString(name);
        Method method=class_getInstanceMethod(object_getClass(object),selector);
        if (!method) {
            if (![object respondsToSelector:selector]) return NO;
            method=class_getInstanceMethod(object_getClass(object),selector);
        }

        if (method) {
            if (method_getNumberOfArguments(method)!=strlen(arguments)+2) return NO;
            char type[128]={0}; method_getReturnType(method,type,sizeof(type));
            if (!DyyinRoomPlayerProbeType(type,result)) return NO;
            for (NSUInteger i=0;i<strlen(arguments);i++) {
                method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
                if (!DyyinRoomPlayerProbeType(type,arguments[i])) return NO;
            }
            return YES;
        }

        NSMethodSignature *signature=[object methodSignatureForSelector:selector];
        if (!signature || signature.numberOfArguments!=strlen(arguments)+2 ||
            !DyyinRoomPlayerProbeType(signature.methodReturnType,result)) return NO;
        for (NSUInteger i=0;i<strlen(arguments);i++)
            if (!DyyinRoomPlayerProbeType([signature getArgumentTypeAtIndex:i+2],arguments[i])) return NO;
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
static id DyyinRoomPlayerProbeObject(id object,NSString *key) {
    if (!DyyinRoomPlayerProbeCan(object,key,'@',"")) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(key)); }
    @catch (__unused NSException *e) { return nil; }
}
static BOOL DyyinRoomPlayerProbeReadObject(id object,NSString *key,id *value) {
    if (!DyyinRoomPlayerProbeCan(object,key,'@',"")) return NO;
    @try { if (value) *value=((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(key)); return YES; }
    @catch (__unused NSException *e) { return NO; }
}
static BOOL DyyinRoomPlayerProbeReadFlag(id object,NSString *key,BOOL *value) {
    if (!DyyinRoomPlayerProbeCan(object,key,'B',"")) return NO;
    @try { if (value) *value=((BOOL (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(key)); return YES; }
    @catch (__unused NSException *e) { return NO; }
}
static BOOL DyyinRoomPlayerProbeReadState(id player,unsigned long long *state) {
    if (!DyyinRoomPlayerProbeCan(player,@"playbackState",'Q',"")) return NO;
    @try { if (state) *state=((unsigned long long (*)(id,SEL))objc_msgSend)(player,NSSelectorFromString(@"playbackState")); return YES; }
    @catch (__unused NSException *e) { return NO; }
}
static id DyyinRoomPlayerProbeGuard(id owner) {
    id guarder=DyyinRoomPlayerProbeObject(owner,@"streamGuarder");
    if (!guarder) {
        id context=DyyinRoomPlayerProbeObject(owner,@"containerContext") ?:
            DyyinRoomPlayerProbeObject(DyyinRoomPlayerProbeObject(owner,@"exitProcess"),@"containerContext");
        id container=DyyinRoomPlayerProbeObject(context,@"containerVC");
        if (container && container!=owner) return nil;
        guarder=DyyinRoomPlayerProbeObject(context,@"streamGuarder");
    }
    return guarder;
}
static id DyyinRoomPlayerProbeStream(id owner) {
    return DyyinRoomPlayerProbeObject(DyyinRoomPlayerProbeGuard(owner),@"streamPlayer");
}
static NSString *DyyinRoomPlayerProbeData(id stream) {
    id data=DyyinRoomPlayerProbeObject(stream,@"streamData");
    return [data isKindOfClass:NSString.class] && [data length]>0 && [data length]<=4*1024*1024 ? data : nil;
}
static NSString *DyyinRoomPlayerProbePlayerRoom(id player) {
    return DyyinLiveContextRoomID(DyyinRoomPlayerProbeObject(DyyinRoomPlayerProbeObject(player,@"config"),@"roomID"));
}
@interface DyyinLiveRoomPlayerProbeV103 ()
@property(nonatomic,weak) id guard,stream,player;
@property(nonatomic,copy) NSString *roomID,*streamData;
@property(nonatomic) BOOL emptyPreload;
- (BOOL)emptyPreloadStillStopped;
@end
@implementation DyyinLiveRoomPlayerProbeV103
+ (instancetype)captureFromOwner:(id)owner room:(NSString *)room {
    if (!NSThread.isMainThread || !room.length || ![room isEqual:DyyinLiveContextRoomID(owner)]) return nil;
    id stream=DyyinRoomPlayerProbeStream(owner);
    id model=DyyinRoomPlayerProbeObject(stream,@"roomModel"),player=DyyinRoomPlayerProbeObject(stream,@"player");
    unsigned long long state=0;
    if (!stream || !player || ![room isEqual:DyyinLiveContextRoomID(model)] || !DyyinRoomPlayerProbeReadState(player,&state)) return nil;
    NSString *playerRoom=DyyinRoomPlayerProbePlayerRoom(player);
    if (playerRoom.length && ![room isEqual:playerRoom]) return nil;
    DyyinLiveRoomPlayerProbeV103 *probe=[self new]; probe.guard=DyyinRoomPlayerProbeGuard(owner); probe.stream=stream; probe.player=player;
    probe.roomID=room; probe.streamData=DyyinRoomPlayerProbeData(stream);
    return probe;
}
+ (instancetype)captureForRetirementFromOwner:(id)owner room:(NSString *)room {
    DyyinLiveRoomPlayerProbeV103 *probe=[self captureFromOwner:owner room:room]; if (probe) return probe;
    if (!NSThread.isMainThread || !room.length || ![room isEqual:DyyinLiveContextRoomID(owner)]) return nil;
    id guard=DyyinRoomPlayerProbeGuard(owner),stream=nil,player=nil,model=nil;

    if (!DyyinRoomPlayerProbeReadObject(guard,@"streamPlayer",&stream)) return nil;
    if (stream && (!DyyinRoomPlayerProbeReadObject(stream,@"player",&player) || player ||
        !DyyinRoomPlayerProbeReadObject(stream,@"roomModel",&model))) return nil;
    NSString *streamRoom=DyyinLiveContextRoomID(model);
    if (streamRoom.length && ![room isEqual:streamRoom]) return nil;
    probe=[self new]; probe.guard=guard; probe.stream=stream; probe.roomID=room; probe.emptyPreload=YES;
    return probe;
}
- (BOOL)matchesOwner:(id)owner room:(NSString *)room {
    if (!NSThread.isMainThread || ![room isEqual:self.roomID] || ![room isEqual:DyyinLiveContextRoomID(owner)]) return NO;
    if (DyyinRoomPlayerProbeGuard(owner)!=self.guard) return NO;
    if (self.emptyPreload) return [self emptyPreloadStillStopped];
    id stream=DyyinRoomPlayerProbeStream(owner),player=DyyinRoomPlayerProbeObject(stream,@"player");
    NSString *playerRoom=DyyinRoomPlayerProbePlayerRoom(player);
    unsigned long long state=0;
    return stream && stream==self.stream && player && player==self.player &&
        [room isEqual:DyyinLiveContextRoomID(DyyinRoomPlayerProbeObject(stream,@"roomModel"))] &&
        (!playerRoom.length || [room isEqual:playerRoom]) && DyyinRoomPlayerProbeReadState(player,&state) &&
        (!self.streamData.length || [self.streamData isEqual:DyyinRoomPlayerProbeData(stream)]);
}
- (BOOL)emptyPreloadStillStopped {
    id guard=self.guard,stream=nil,player=nil,model=nil;
    if (!guard) return YES;
    if (!DyyinRoomPlayerProbeReadObject(guard,@"streamPlayer",&stream) || stream!=self.stream) return NO;
    if (!stream) return YES;
    if (!DyyinRoomPlayerProbeReadObject(stream,@"player",&player) || player || !DyyinRoomPlayerProbeReadObject(stream,@"roomModel",&model)) return NO;
    NSString *room=DyyinLiveContextRoomID(model);
    return !room.length || [room isEqual:self.roomID];
}
- (BOOL)stopped {
    if (!NSThread.isMainThread) return NO;
    if (self.emptyPreload) return [self emptyPreloadStillStopped];
    id stream=self.stream,player=self.player,guard=self.guard,current=nil;
    if (guard && !DyyinRoomPlayerProbeReadObject(guard,@"streamPlayer",&current)) return NO;
    if (current && current!=stream) return NO;
    id replacement=DyyinRoomPlayerProbeObject(stream,@"player");
    NSString *streamRoom=DyyinLiveContextRoomID(DyyinRoomPlayerProbeObject(stream,@"roomModel"));
    if ((replacement && replacement!=player) || (streamRoom.length && ![self.roomID isEqual:streamRoom])) return NO;
    if (!player) return YES;
    NSString *playerRoom=DyyinRoomPlayerProbePlayerRoom(player);
    if (playerRoom.length && ![self.roomID isEqual:playerRoom]) return NO;
    unsigned long long state=0;

    return DyyinRoomPlayerProbeReadState(player,&state) && state!=2;
}
- (NSNumber *)rendered {
    if (!NSThread.isMainThread) return nil;
    BOOL rendered=NO;
    return DyyinRoomPlayerProbeReadFlag(self.player,@"queryPlayerVideoFrameDidRender",&rendered) ? @(rendered) : nil;
}
@end
