// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveAnalysisNetworkModel.h"
#import "DyyinAudienceRankResponse.h"
#import "DyyinLiveAnalysisModel.h"

BOOL DyyinLAWebSocketHost(NSString *host) {
    return [@[@"webcast100-ws-web-hl.douyin.com",@"webcast100-ws-web-lf.douyin.com",@"webcast100-ws-web-lq.douyin.com"] containsObject:host.lowercaseString];
}
NSURL *DyyinLAWebSocketEndpoint(NSString *server) {
    if (![server isKindOfClass:NSString.class] || server.length>2048) return nil;
    NSURLComponents *url=[NSURLComponents componentsWithString:server];
    if (![url.scheme.lowercaseString isEqual:@"wss"] || !DyyinLAWebSocketHost(url.host) || url.user || url.password ||
        (url.port && url.port.integerValue!=443) || ![@[@"/webcast/im/push/v2/",@"/webcast/im/push/v2"] containsObject:url.path]) return nil;
    url.path=@"/webcast/im/push/v2/"; url.query=nil; url.fragment=nil; return url.URL;
}
NSError *DyyinLAResponseError(id response) {
    NSDictionary *outer=DyyinLAObject(response),*data=DyyinLAObject(outer[@"data"]);
    NSString *code=DyyinLAInteger(outer[@"status_code"]); NSInteger kind=0;
    if ([@[@"8",@"20003",@"20011"] containsObject:code]) kind=401;
    else if ([code isEqual:@"403"]) kind=403;
    else if ([code isEqual:@"429"]) kind=429;
    if (![code isEqual:@"0"]) for (NSDictionary *part in @[outer,data]) for (NSString *key in @[@"message",@"status_msg",@"prompts"]) {
        NSString *message=DyyinLAText(part[key]); if (message.length>512) continue;
        NSString *lower=message.lowercaseString;
        if ([lower containsString:@"no permission"] || [lower containsString:@"permission denied"] || [message containsString:@"无权限"] || [message containsString:@"没有权限"]) kind=403;
        else if (!kind && ([lower containsString:@"doesn't login"] || [lower containsString:@"not login"] || [message containsString:@"未登录"])) kind=401;
    }
    if (!kind) return nil;
    return [NSError errorWithDomain:@"dyyin.LiveAnalysis" code:kind userInfo:@{NSLocalizedDescriptionKey:
        kind==401 ? @"当前账号未登录或会话失效" : kind==403 ? @"当前账号无权读取主播数据" : @"请求受限，请稍后刷新"}];
}
NSDictionary *DyyinLANormalizeResponse(id response, NSString *route, NSString *expectedRoom, BOOL authenticated) {
    if ([route isEqual:@"audience"] && [response isKindOfClass:NSData.class]) {
        NSData *bytes=response;
        if (!bytes.length || bytes.length>2*1024*1024) return nil;
        response=[NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL] ?: DyyinDecodeAudienceRankResponse(bytes);
    }
    if (![response isKindOfClass:NSDictionary.class]) return nil;
    NSString *statusCode=DyyinLAInteger(response[@"status_code"] ?: response[@"statusCode"]);
    if (statusCode.length && ![statusCode isEqual:@"0"]) return nil;
    NSDictionary *body=DyyinLAObject(response[@"data"] ?: response[@"data_p"]);
    if (!body.count && ([response[@"ranks"] isKindOfClass:NSArray.class] || [response[@"rank_list"] isKindOfClass:NSArray.class])) body=response;
    // 抖音改版兼容：榜单列表可能换键名或多嵌一层 data，统一归一到 body[@"ranks"]。
    if (([route isEqual:@"audience"] || [route isEqual:@"rank"] || [route isEqual:@"hot"]) && ![body[@"ranks"] isKindOfClass:NSArray.class]) {
        NSDictionary *nested=DyyinLAObject(body[@"data"]);
        NSArray *list=nil; NSDictionary *holder=body;
        for (NSDictionary *candidate in @[body,nested]) {
            for (NSString *key in @[@"rank_list",@"rankList",@"audience_list",@"audienceList",@"list",@"users",@"contributors"]) {
                if ([candidate[key] isKindOfClass:NSArray.class]) { list=candidate[key]; holder=candidate; break; }
            }
            if (list) break;
        }
        if (list) { NSMutableDictionary *merged=[holder mutableCopy]; merged[@"ranks"]=list; body=merged; }
    }
    if ([route isEqual:@"room"] || [route isEqual:@"room-detail"]) {
        if (!body[@"status"] && [body[@"room"] isKindOfClass:NSDictionary.class]) body=body[@"room"];
        else if (!body[@"status"] && [body[@"data"] isKindOfClass:NSArray.class]) {
            NSDictionary *found=nil;
            for (id candidate in body[@"data"]) {
                NSDictionary *room=DyyinLAObject(candidate);
                NSString *rid=DyyinLAIdentifier(room[@"id_str"]) ?: DyyinLAIdentifier(room[@"id"]) ?: DyyinLAIdentifier(room[@"room_id"]);
                if (expectedRoom.length ? [expectedRoom isEqual:rid] : [body[@"data"] count]==1) {
                    if (found) return nil;
                    found=room;
                }
            }
            if (!found) return nil; body=found;
        }
        if (body.count && !DyyinLAInteger(body[@"status"]).length) return nil;
        NSString *rid=DyyinLAIdentifier(body[@"id_str"]) ?: DyyinLAIdentifier(body[@"id"]) ?: DyyinLAIdentifier(body[@"room_id"]);
        if (expectedRoom.length && ![rid isEqual:expectedRoom]) return nil;
        if (rid && !body[@"id_str"]) { NSMutableDictionary *room=[body mutableCopy]; room[@"id_str"]=rid; body=room; }
    } else if ([route isEqual:@"club"]) {
        NSDictionary *club=DyyinLAObject(body[@"club_info"]);
        if (!club.count) return nil;
        NSString *rid=DyyinLAIdentifier(body[@"room_id_str"] ?: body[@"room_id"]);
        if (expectedRoom.length && rid.length && ![rid isEqual:expectedRoom]) return nil;
    } else if ([route isEqual:@"hot"]) {
        if (![body[@"ranks"] isKindOfClass:NSArray.class] || !DyyinLAIdentifier(body[@"updated_at"])) return nil;
    } else if ([route isEqual:@"rank"] || [route isEqual:@"audience"]) {
        if (![body[@"ranks"] isKindOfClass:NSArray.class]) return nil;
        NSString *rid=DyyinLAIdentifier(body[@"room_id_str"]) ?: DyyinLAIdentifier(body[@"room_id"]);
        if (expectedRoom.length && rid.length && ![expectedRoom isEqual:rid]) return nil;
    } else return nil;
    NSMutableDictionary *result=[response mutableCopy]; result[@"data"]=body;
    result[@"dyyin_authenticated"]=@(authenticated);
    result[@"dyyin_source"]=[route isEqual:@"audience"] ? @"audience_rank" : ([route isEqual:@"rank"] ? @"popularity_rank" : route);
    if ([route isEqual:@"audience"]) result[@"dyyin_rank_type"]=DyyinLAInteger(body[@"rank_type"]) ?: @"";
    else if ([route isEqual:@"rank"] || [route isEqual:@"hot"]) result[@"dyyin_rank_type"]=@"3";
    return result;
}

static NSString *LAEnvelopeText(id value, NSUInteger maximum) {
    return [value isKindOfClass:NSString.class] && [value length]<=maximum ? value : @"";
}
static NSDictionary *LAEnvelopeMessage(NSString *method, NSData *payload) {
    if (!method.length || method.length>160 || (![method hasPrefix:@"Webcast"] && ![method isEqual:@"LinkMicMethod"]) || !payload.length) return nil;
    NSData *decoded=DyyinLAInflate(payload);
    if (!decoded.length || !DyyinLAProto(decoded)) return nil;
    return @{@"method":method,@"payload":decoded};
}
NSDictionary *DyyinLADecodeIMResponse(NSData *input, BOOL webSocket) {
    if (![input isKindOfClass:NSData.class] || !input.length || input.length>4*1024*1024) return nil;
    NSData *bytes=DyyinLAInflate(input); if (!bytes.length) return nil;
    NSMutableDictionary *result=[NSMutableDictionary new]; NSMutableArray *messages=[NSMutableArray new];
    const uint8_t *raw=bytes.bytes; NSUInteger first=0;
    while (first<bytes.length && (raw[first]==' ' || raw[first]=='\n' || raw[first]=='\r' || raw[first]=='\t')) first++;
    if (first<bytes.length && raw[first]=='{') {
        if (webSocket) return nil;
        id json=[NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil]; NSDictionary *outer=DyyinLAObject(json);
        if (outer[@"status_code"] && ![DyyinLAInteger(outer[@"status_code"]) isEqual:@"0"]) return nil;
        NSDictionary *body=[outer[@"data"] isKindOfClass:NSDictionary.class] ? outer[@"data"] : outer;
        if (![body[@"messages"] isKindOfClass:NSArray.class] || [body[@"messages"] count]>1000) return nil;
        NSUInteger budget=0;
        for (id item in body[@"messages"]) {
            NSDictionary *m=DyyinLAObject(item); NSString *encoded=LAEnvelopeText(m[@"payload"],4*1024*1024);
            NSData *payload=[[NSData alloc] initWithBase64EncodedString:encoded options:0];
            NSDictionary *message=LAEnvelopeMessage(LAEnvelopeText(m[@"method"],160),payload);
            budget+=[message[@"payload"] length]; if (budget>4*1024*1024) return nil;
            if (message) [messages addObject:message];
        }
        result[@"cursor"]=LAEnvelopeText(body[@"cursor"],2048); result[@"internal_ext"]=LAEnvelopeText(body[@"internal_ext"],8192);
        NSURL *server=DyyinLAWebSocketEndpoint(body[@"push_server_v2"]) ?: DyyinLAWebSocketEndpoint(body[@"push_server"]);
        if (server) result[@"server"]=server;
        NSString *heartbeat=DyyinLAInteger(body[@"heartbeat_duration"]); if (heartbeat.length) result[@"heartbeat"]=heartbeat;
        NSString *interval=DyyinLAInteger(body[@"fetch_interval"]); if (interval.length) result[@"fetch_interval"]=interval;
    } else {
        NSDictionary *frame=DyyinLAProto(bytes), *response=frame;
        NSString *type=DyyinLAProtoText(frame,7); NSData *payload=DyyinLAProtoBytes(frame,8);
        BOOL wrapped=payload.length && (!type.length || [type isEqual:@"msg"]);
        if (webSocket && !wrapped) return nil;
        if (wrapped) response=DyyinLAProto(DyyinLAInflate(payload));
        if (!response) return nil;
        NSArray *entries=DyyinLAArray(response[@1]);
        if (entries.count>1000) return nil;
        NSString *cursor=DyyinLAProtoText(response,2), *ext=DyyinLAProtoText(response,5);
        NSString *serverText=DyyinLAProtoText(response,14); if (!serverText.length) serverText=DyyinLAProtoText(response,10);
        if (!entries.count && !cursor.length && !ext.length && !serverText.length &&
            !(wrapped && ([DyyinLAProtoInteger(response,9) isEqual:@"1"] || DyyinLAProtoInteger(response,8).length))) return nil;
        NSUInteger budget=0;
        for (id entry in entries) {
            NSDictionary *m=DyyinLAProto(entry);
            NSDictionary *message=LAEnvelopeMessage(DyyinLAProtoText(m,1),DyyinLAProtoBytes(m,2));
            budget+=[message[@"payload"] length]; if (budget>4*1024*1024) return nil;
            if (message) [messages addObject:message];
        }
        result[@"cursor"]=LAEnvelopeText(cursor,2048); result[@"internal_ext"]=LAEnvelopeText(ext,8192);
        NSURL *server=DyyinLAWebSocketEndpoint(serverText); if (server) result[@"server"]=server;
        NSString *heartbeat=DyyinLAProtoInteger(response,8); if (heartbeat.length) result[@"heartbeat"]=heartbeat;
        NSString *interval=DyyinLAProtoInteger(response,3); if (interval.length) result[@"fetch_interval"]=interval;
        if (wrapped && [DyyinLAProtoInteger(response,9) isEqual:@"1"]) {
            NSString *log=DyyinLAProtoInteger(frame,2);
            if (log.length) { result[@"ack_log"]=log; result[@"ack_payload"]=DyyinLAProtoBytes(response,5) ?: NSData.data; }
        }
    }
    result[@"messages"]=messages; return result;
}
