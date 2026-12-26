// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinAudienceRankResponse.h"
#import <objc/runtime.h>

@protocol DyyinRankPBV103 <NSObject>
+ (id)parseFromData:(NSData *)data error:(NSError **)error;
- (id)ieslive_toJsonWithInt64ToString:(BOOL)convert;
@end

static id RParse(NSString *name,NSData *bytes) {
    if (![bytes isKindOfClass:NSData.class] || !bytes.length || bytes.length>524288) return nil;
    Class<DyyinRankPBV103> cls=NSClassFromString(name);
    Method method=class_getClassMethod(cls,@selector(parseFromData:error:));
    if (!method || method_getNumberOfArguments(method)!=4) return nil;
    char type[32]; method_getReturnType(method,type,sizeof(type));
    if (type[0]!='@') return nil;
    method_getArgumentType(method,2,type,sizeof(type)); if (type[0]!='@') return nil;
    method_getArgumentType(method,3,type,sizeof(type)); if (strncmp(type,"^@",2)) return nil;
    NSError *error=nil;
    id result=[cls parseFromData:bytes error:&error];
    return !error && [result isKindOfClass:cls] ? result : nil;
}

NSDictionary *DyyinDecodeAudienceRankResponse(NSData *bytes) {
    @try {
        id wrapper=RParse(@"HTSLivePBResponse",bytes);
        if (![[wrapper valueForKey:@"hasHeader"] boolValue]) return nil;
        id header=[wrapper valueForKey:@"header"];
        if (![header isKindOfClass:NSClassFromString(@"HTSLivePBResponse_Header")] || ![[header valueForKey:@"statusCode"] isEqual:@0]) return nil;
        id rank=nil;
        for (NSString *name in @[@"RanklistRoomResponse",@"HTSLiveRanklistRoomResponse",@"IESLiveRanklistRoomResponse",@"WebcastRanklistRoomResponse"]) {
            rank=RParse(name,[wrapper valueForKey:@"body"]); if (rank) break;
        }
        if (!rank) return nil;
        id payload=nil;
        for (NSString *key in @[@"data_p",@"data",@"responseData",@"response_data"]) {
            @try { payload=[rank valueForKey:key]; } @catch (__unused NSException *e) { payload=nil; }
            if (payload) break;
        }
        if (!payload) return nil;
        Method method=class_getInstanceMethod(object_getClass(payload),@selector(ieslive_toJsonWithInt64ToString:));
        if (!method || method_getNumberOfArguments(method)!=3) return nil;
        char type[32]; method_getReturnType(method,type,sizeof(type));
        if (type[0]!='@') return nil;
        method_getArgumentType(method,2,type,sizeof(type)); if (!strchr("BcC",type[0])) return nil;
        NSDictionary *data=[(id<DyyinRankPBV103>)payload ieslive_toJsonWithInt64ToString:YES];
        if (![data isKindOfClass:NSDictionary.class]) return nil;
        if (!data[@"ranks"]) {
            for (NSString *key in @[@"rank_list",@"rankList",@"audience_list",@"list"]) {
                if ([data[key] isKindOfClass:NSArray.class]) { NSMutableDictionary *mapped=[data mutableCopy]; mapped[@"ranks"]=data[key]; data=mapped; break; }
            }
        }
        if (!data[@"ranks"] && [[payload valueForKey:@"ranksArray_Count"] isEqual:@0]) {
            NSMutableDictionary *empty=[data mutableCopy]; empty[@"ranks"]=@[]; data=empty;
        }
        if (![data[@"ranks"] isKindOfClass:NSArray.class]) return nil;
        return @{@"status_code":@0,@"data":data,@"extra":@{@"now":[header valueForKey:@"now"] ?: @0}};
    } @catch (NSException *exception) { return nil; }
}
