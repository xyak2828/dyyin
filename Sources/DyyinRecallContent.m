// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinRecallContent.h"
#import "DyyinArchivePolicy.h"
#import <objc/runtime.h>
#import "DyyinArchiveStorage.h"
#import <objc/message.h>
#import <math.h>

static BOOL DyyinHostIdentifiesRecallNotice(id type) {
    if ([type longLongValue] != 40001) return NO;
    static NSSet *systemTypes; static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class cls = NSClassFromString(@"AWEIMMessage"); SEL selector = NSSelectorFromString(@"notUserGeneratedMessageTypes"); Method method = class_getClassMethod(cls, selector); char returned[8] = {0};
        if (method) method_getReturnType(method, returned, sizeof(returned));
        if (!method || method_getNumberOfArguments(method) != 2 || returned[0] != '@') return;
        @try {
            id values = ((id (*)(id, SEL))objc_msgSend)(cls, selector);
            if ([values isKindOfClass:NSSet.class]) systemTypes = [values copy];
            else if ([values isKindOfClass:NSArray.class]) systemTypes = [NSSet setWithArray:values];
        } @catch (__unused NSException *exception) { }
    });
    return [systemTypes containsObject:@40001] || [systemTypes containsObject:@"40001"];
}

static NSString *DyyinContentString(id value) {
    return [value isKindOfClass:NSString.class] ? value : ([value isKindOfClass:NSNumber.class] ? [value stringValue] : @"");
}
static NSString *DyyinMediaIdentity(NSDictionary *media) {
    for (NSString *key in @[@"remoteURL", @"cachedPath", @"sourcePath"]) {
        NSString *value = DyyinContentString(media[key]); if (value.length) return value;
    }
    return @"";
}
static BOOL DyyinContainsAny(NSString *text, NSArray *words) {
    for (NSString *word in words) if ([text containsString:word]) return YES;
    return NO;
}
static NSString *DyyinValueForKeys(NSDictionary *node, NSArray *keys) {
    for (NSString *key in keys) { NSString *value = DyyinContentString(node[key]); if (value.length && ![value isEqual:@"Recall Content Hided"]) return value; }
    return @"";
}
static id DyyinUnpackContent(id node) {
    if (![node isKindOfClass:NSString.class] || [node length] > 1024 * 1024) return node;
    NSString *text = [node stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (![text hasPrefix:@"{"] && ![text hasPrefix:@"["]) return node;
    id parsed = [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    return [parsed isKindOfClass:NSDictionary.class] || [parsed isKindOfClass:NSArray.class] ? parsed : node;
}
NSString *DyyinRecallMessageKind(NSString *className) {
    if (![className isKindOfClass:NSString.class] || ![className hasPrefix:@"AWEIM"]) return @"";
    if ([className containsString:@"AudioMessage"]) return @"audio";
    if ([className containsString:@"ImageMessage"]) return @"image";
    if ([className containsString:@"VideoMessage"] && ![className containsString:@"Share"] && ![className containsString:@"Feed"]) return @"video";
    if ([className isEqual:@"AWEIMShareLocationMessage"]) return @"location";
    return @"";
}
static BOOL DyyinHasContentValue(NSDictionary *node, NSArray *keys) {
    for (NSString *key in keys) {
        id value = node[key];
        if ([value isKindOfClass:NSString.class] && [value length]) return YES;
        if (([value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) && [value count]) return YES;
    }
    return NO;
}
static NSString *DyyinNodeKind(NSDictionary *node, NSString *inherited) {
    if (DyyinValueForKeys(node, @[@"recall_user_id", @"recallUserID", @"recalled_message_id", @"recall_message_id", @"custom_recall_text", @"customRecallText"]).length) return @"recall-notice";
    if ([@[@"image", @"audio", @"video", @"location"] containsObject:inherited]) return inherited;
    if (DyyinValueForKeys(node, @[@"room_id", @"roomId", @"roomID", @"room_owner_id"]).length) return @"live";
    if (DyyinValueForKeys(node, @[@"product_id", @"productId", @"promotion_id", @"promotionId", @"chatGoodsSchema"]).length) return @"goods";
    if (DyyinValueForKeys(node, @[@"sticker_type", @"stickerType", @"sticker_id", @"stickerID", @"giphy_name", @"giphyName", @"emoji_type", @"emojiType", @"animate_url", @"animateURL"]).length || node[@"giphy_url"] || node[@"giphyURL"]) return @"sticker";
    if (DyyinHasContentValue(node, @[@"res_origin_url_list", @"resOriginUrlList", @"res_thumb_url_list", @"resThumbUrlList", @"res_medium_url_list", @"resMediumUrlList", @"res_large_url_list", @"resLargeUrlList", @"res_long_url_list", @"resLongUrlList", @"res_still_url_list", @"resStillUrlList"])) return @"image";
    BOOL resource = DyyinHasContentValue(node, @[@"resource_url", @"resourceUrl"]);
    NSString *contentType = DyyinValueForKeys(node, @[@"content_type", @"contentType"]).lowercaseString;
    BOOL dimensions = (node[@"cover_width"] || node[@"coverWidth"]) && (node[@"cover_height"] || node[@"coverHeight"]);
    if ([contentType hasPrefix:@"audio/"] || [@[@"audio", @"voice"] containsObject:contentType] ||
        (resource && (node[@"average_power_arr"] || node[@"averagePowerArr"] || (node[@"duration"] && !dimensions)))) return @"audio";
    if (resource && dimensions) return @"image";
    NSString *workID = DyyinValueForKeys(node, @[@"aweme_id", @"awemeID", @"itemId", @"item_id"]);
    if (workID.length && ![workID isEqual:@"0"]) return @"work";
    id latitude = node[@"latitude"], longitude = node[@"longitude"] ?: node[@"lng"];
    if ([latitude respondsToSelector:@selector(doubleValue)] && [longitude respondsToSelector:@selector(doubleValue)]) {
        double lat = [latitude doubleValue], lon = [longitude doubleValue];
        BOOL described = DyyinHasContentValue(node, @[@"cover_resource_url", @"coverResourceUrl", @"poi_name", @"poiName", @"poi_address", @"poiAddress"]);
        if (described && isfinite(lat) && isfinite(lon) && fabs(lat) <= 90 && fabs(lon) <= 180) return @"location";
    }
    return inherited ?: @"";
}
static NSString *DyyinKindForURL(NSString *path, NSString *context, NSURL *url) {
    NSString *all = [NSString stringWithFormat:@"%@ %@", path.lowercaseString, url.pathExtension.lowercaseString];
    if (DyyinContainsAny(all, @[@"avatar", @"portrait"])) return nil;
    if (DyyinContainsAny(all, @[@"cover", @"thumb", @"display_icon", @"displayicon", @"static_url", @"staticurl"])) return @"image";
    if ([@[@"image", @"audio", @"video"] containsObject:context] && DyyinContainsAny(path.lowercaseString, @[@"resource", @"res_", @"resorigin", @"resmedium", @"reslarge", @"reslong", @"resstill"])) return context;
    if (DyyinContainsAny(all, @[@"audio", @"voice", @"mp3", @"m4a", @"aac", @"wav", @"amr", @"opus"])) return @"audio";
    if (DyyinContainsAny(all, @[@"video", @"play_addr", @"playurl", @"play_url", @"mp4", @"mov", @"m3u8"])) return @"video";
    if (DyyinContainsAny(all, @[@"image", @"photo", @"giphy", @"sticker", @"emoji", @"animate", @"jpg", @"jpeg", @"png", @"gif", @"webp", @"heic"])) return @"image";
    if (DyyinContainsAny(all, @[@"file_url", @"fileurl", @"download_url"])) return @"file";
    if ([@[@"sticker", @"goods", @"live"] containsObject:context]) return @"image";
    return nil;
}
static BOOL DyyinUnrelatedMediaPath(NSString *path) {
    return DyyinContainsAny(path.lowercaseString, @[@".author", @".user", @".avatar", @".portrait", @".music", @".quote", @".reply", @".refer", @".comment", @".emoji_icon", @".blur", @".gaussian"]);
}
static NSInteger DyyinMediaQuality(NSString *path) {
    NSString *p = path.lowercaseString;
    if (DyyinContainsAny(p, @[@"origin", @"original", @"large", @"high_quality"])) return 600;
    if (DyyinContainsAny(p, @[@"thumb", @"small", @"preview"])) return 100;
    if (DyyinContainsAny(p, @[@"dynamic", @"animate"])) return 200;
    if (DyyinContainsAny(p, @[@"cover", @"poster"])) return 500;
    if (DyyinContainsAny(p, @[@"image", @"photo"])) return 400;
    return 300;
}
static void DyyinWalkContent(id raw, NSString *path, NSString *inherited, NSMutableDictionary *presentation,
                           NSMutableArray *media, NSMutableSet *seen, NSUInteger depth, NSUInteger *budget) {
    if (depth > 22 || !*budget || DyyinUnrelatedMediaPath(path)) return; (*budget)--;
    id node = DyyinUnpackContent(raw);
    if ([node isKindOfClass:NSDictionary.class]) {
        NSString *kind = DyyinNodeKind(node, inherited);
        NSDictionary *authorNode = [node[@"author"] isKindOfClass:NSDictionary.class] ? node[@"author"] : nil;
        NSString *authorName = DyyinValueForKeys(authorNode, @[@"nickname", @"name"]);
        if (authorName.length && ![presentation[@"author"] length]) presentation[@"author"] = authorName;
        if (kind.length && (![presentation[@"kind"] length] || [kind isEqual:@"recall-notice"])) presentation[@"kind"] = kind;
        if ([@[@"image", @"audio", @"video"] containsObject:kind] && DyyinValueForKeys(node, @[@"res_secret_key", @"resSecretKey", @"skey", @"tkey"]).length) presentation[@"encrypted"] = @YES;
        if ([kind isEqual:@"audio"]) {
            NSString *transcript = DyyinValueForKeys(node, @[@"audio_text", @"audioText"]);
            if (transcript.length && ![presentation[@"transcript"] length]) presentation[@"transcript"] = transcript;
        }
        NSString *title = DyyinValueForKeys(node, @[@"display_name", @"displayName", @"giphy_name", @"giphyName", @"contentTitle", @"content_title", @"awemeTitle", @"room_description", @"roomDescription", @"title", @"title_text", @"contentName", @"name"]);
        NSString *text = DyyinValueForKeys(node, @[@"text", @"text_content", @"description", @"desc", @"display_content", @"hint_content", @"hintContent"]);
        if (title.length && ![presentation[@"title"] length]) presentation[@"title"] = title;
        if (text.length && ![presentation[@"text"] length] && !DyyinContainsAny(path.lowercaseString, @[@"user", @"author", @"quote", @"reply"])) presentation[@"text"] = text;
        NSString *author = DyyinValueForKeys(node, @[@"room_owner_name", @"roomOwnerName", @"author_name", @"authorName"]);
        if (author.length && ![presentation[@"author"] length]) presentation[@"author"] = author;
        NSString *price = DyyinValueForKeys(node, @[@"price_desc", @"priceDesc", @"display_price", @"price_text"]);
        if (price.length) presentation[@"detail"] = price;
        NSString *identifier = DyyinValueForKeys(node, [kind isEqual:@"work"] ? @[@"aweme_id", @"awemeID", @"itemId", @"item_id"] : ([kind isEqual:@"live"] ? @[@"room_id", @"roomId", @"roomID"] : @[]));
        if (identifier.length && ![presentation[@"id"] length]) presentation[@"id"] = identifier;
        NSString *recallTarget = DyyinValueForKeys(node, @[@"recall_message_id", @"recalled_message_id", @"recalledMessageID", @"recalled_msg_id", @"recall_server_message_id"]);
        if (!recallTarget.length && [kind isEqual:@"recall-notice"]) recallTarget = DyyinValueForKeys(node, @[@"message_id", @"messageID", @"server_message_id"]);
        if (recallTarget.length) presentation[@"recallTargetID"] = recallTarget;
        // 动态表情优先，保持媒体顺序稳定。
        NSArray *keys = [[node allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
            BOOL aa = [a isKindOfClass:NSString.class] && [[a lowercaseString] containsString:@"animate"];
            BOOL ba = [b isKindOfClass:NSString.class] && [[b lowercaseString] containsString:@"animate"];
            return aa != ba ? (aa ? NSOrderedAscending : NSOrderedDescending) : [[a description] compare:[b description]];
        }];
        for (id key in keys) if ([key isKindOfClass:NSString.class]) DyyinWalkContent(node[key], [path stringByAppendingFormat:@".%@", key], kind, presentation, media, seen, depth + 1, budget);
    } else if ([node isKindOfClass:NSArray.class]) {
        for (id item in node) DyyinWalkContent(item, path, inherited, presentation, media, seen, depth + 1, budget);
    } else if ([node isKindOfClass:NSString.class] && media.count < 32) {
        NSURL *url = [NSURL URLWithString:node];
        if (![@[@"http", @"https"] containsObject:url.scheme.lowercaseString] || !url.host.length || [seen containsObject:node]) return;
        NSString *lower = path.lowercaseString;
        if (!DyyinContainsAny(lower, @[@"url", @"play_addr", @"src", @"cover", @"image", @"icon"])) return;
        NSString *kind = DyyinKindForURL(path, inherited, url); if (!kind.length) return;
        [seen addObject:node];
        BOOL cover = DyyinContainsAny(lower, @[@"cover", @"thumb", @"static", @"displayicon", @"display_icon"]);
        NSString *name = [inherited isEqual:@"sticker"] ? (cover ? @"表情预览" : @"表情") : (cover ? @"封面" : @{@"image": @"图片", @"audio": @"语音", @"video": @"视频", @"file": @"文件"}[kind]);
        NSMutableDictionary *item = [@{@"kind": kind, @"name": name ?: @"附件", @"remoteURL": node, @"cover": @(cover), @"role": cover ? @"cover" : kind, @"quality": @(DyyinMediaQuality(path)), @"field": path} mutableCopy];
        if ([presentation[@"encrypted"] boolValue]) item[@"encrypted"] = @YES;
        if ([@[@"work", @"live", @"goods"] containsObject:inherited]) item[@"shared"] = @YES;
        if ([inherited isEqual:@"sticker"]) item[@"sticker"] = @YES;
        [media addObject:item];
    }
}
static NSDictionary *DyyinExtractPresentationForKind(id content, NSString *kind) {
    NSMutableDictionary *presentation = [NSMutableDictionary dictionary]; NSMutableArray *media = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set]; NSUInteger budget = 4096;
    if (kind.length) presentation[@"kind"] = kind;
    DyyinWalkContent(content, @"content", kind ?: @"", presentation, media, seen, 0, &budget);
    if (media.count) presentation[@"media"] = media;
    return presentation;
}
static NSDictionary *DyyinExtractPresentation(id content) { return DyyinExtractPresentationForKind(content, @""); }
NSArray *DyyinRecallMediaFromContent(id content) { return DyyinExtractPresentation(content)[@"media"] ?: @[]; }
BOOL DyyinRecallContentIsNotice(id content) { return [DyyinExtractPresentation(content)[@"kind"] isEqual:@"recall-notice"]; }
// 仅解析消息正文中的评论，排除引用消息。
static NSDictionary *DyyinCommentInContent(id raw, NSUInteger depth, BOOL commentObject) {
    if (depth > 6) return nil;
    id node = DyyinUnpackContent(raw); if (![node isKindOfClass:NSDictionary.class]) return nil;
    NSString *identifier = DyyinValueForKeys(node, @[@"commentID", @"comment_id", @"cid"]);
    NSString *text = DyyinValueForKeys(node, @[@"comment", @"comment_text", @"commentText"]);
    if (!text.length && commentObject) text = DyyinValueForKeys(node, @[@"text"]);
    BOOL transcript = NO;
    if (!text.length && (identifier.length || commentObject)) {
        text = DyyinValueForKeys(node, @[@"audioText", @"audio_text"]); transcript = text.length > 0;
    }
    if (text.length) return @{@"text": text, @"id": identifier,
        @"author": DyyinValueForKeys(node, @[@"commentUserName", @"comment_user_name"]),
        @"authorID": DyyinValueForKeys(node, @[@"commentSecUid", @"comment_sec_uid"]), @"transcript": @(transcript)};
    for (NSString *field in @[@"comment", @"comment_info", @"commentInfo", @"content", @"data"]) {
        NSDictionary *found = DyyinCommentInContent(node[field], depth + 1, [field hasPrefix:@"comment"]);
        if (found) return found;
    }
    return nil;
}
NSDictionary *DyyinRecallCommentFromContent(id content) { return DyyinCommentInContent(content, 0, NO); }
NSDictionary *DyyinMergeCapturedComment(NSDictionary *previous, NSDictionary *candidate) {
    if (![previous isKindOfClass:NSDictionary.class]) previous = nil;
    if (![candidate isKindOfClass:NSDictionary.class]) candidate = nil;
    NSString *savedText = [previous[@"text"] isKindOfClass:NSString.class] ? previous[@"text"] : @"";
    NSString *newText = [candidate[@"text"] isKindOfClass:NSString.class] ? candidate[@"text"] : @"";
    if (!savedText.length) return newText.length ? [candidate copy] : nil;
    // 后续删除提示不能覆盖首次评论。
    NSMutableDictionary *result = [previous mutableCopy];
    if ([DyyinContentString(previous[@"id"]) length] && [DyyinContentString(candidate[@"id"]) length] && ![previous[@"id"] isEqual:candidate[@"id"]]) return previous;
    for (NSString *key in @[@"author", @"id", @"authorID"]) {
        if (!DyyinContentString(result[key]).length && [candidate[key] isKindOfClass:NSString.class] && [candidate[key] length]) result[key] = candidate[key];
    }
    return [result copy];
}
NSDictionary *DyyinRecallEnrichRecord(NSDictionary *record) {
    if (![record isKindOfClass:NSDictionary.class]) return @{};
    if ([record[@"presentationVersion"] integerValue] == 8) return record;
    NSMutableDictionary *result = [record mutableCopy];
    NSDictionary *comment = DyyinMergeCapturedComment(record[@"comment"], DyyinRecallCommentFromContent(record[@"content"]));
    if (comment) result[@"comment"] = comment;
    NSString *declaredKind = DyyinRecallMessageKind(record[@"presentationClass"]);
    NSMutableDictionary *presentation = [DyyinExtractPresentationForKind(record[@"content"], declaredKind) mutableCopy];
    NSDictionary *native = [record[@"card"] isKindOfClass:NSDictionary.class] ? record[@"card"] : @{};
    for (NSString *key in native) {
        if ([key isEqual:@"kind"] && (declaredKind.length || [native[key] isEqual:@"location"])) continue;
        if ([DyyinContentString(native[key]) length]) presentation[key] = native[key];
    }
    NSMutableArray *media = [NSMutableArray array]; NSMutableSet *seen = [NSMutableSet set];
    for (NSArray *items in @[presentation[@"media"] ?: @[], record[@"media"] ?: @[]]) for (NSDictionary * __strong item in items) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        if ([item[@"cachedPath"] isKindOfClass:NSString.class] || [item[@"sourcePath"] isKindOfClass:NSString.class]) {
            NSMutableDictionary *relocated = [item mutableCopy];
            for (NSString *key in @[@"cachedPath", @"sourcePath"]) if ([item[key] isKindOfClass:NSString.class]) relocated[key] = DyyinArchiveMediaPath(item[key]);
            item = relocated;
        }
        NSString *identity = DyyinMediaIdentity(item);
        if (DyyinUnrelatedMediaPath(DyyinContentString(item[@"field"]))) continue;
        if (identity.length && [seen containsObject:identity]) {
            NSUInteger index = [media indexOfObjectPassingTest:^BOOL(NSDictionary *candidate, NSUInteger i, BOOL *stop) { return [DyyinMediaIdentity(candidate) isEqual:identity]; }];
            if (index != NSNotFound) {
                NSMutableDictionary *merged = [media[index] mutableCopy];
                for (NSString *key in item) if (!merged[key] || [key isEqual:@"cachedPath"] || [key isEqual:@"sourcePath"] ||
                    ([key isEqual:@"encrypted"] && [item[key] boolValue]) ||
                    ([item[@"native"] boolValue] && [@[@"kind", @"name", @"field"] containsObject:key]) ||
                    ([key isEqual:@"quality"] && [item[key] integerValue] > [merged[key] integerValue])) merged[key] = item[key];
                media[index] = merged;
            }
            continue;
        }
        if (identity.length) [seen addObject:identity]; [media addObject:item];
    }
    [presentation removeObjectForKey:@"media"];
    BOOL direct = [@[@"image", @"audio", @"video"] containsObject:presentation[@"kind"]];
    BOOL encrypted = [presentation[@"encrypted"] boolValue] || (declaredKind.length && [DyyinContentString(record[@"presentationClass"]) containsString:@"Encrypt"]);
    if (direct) for (NSUInteger i = 0; i < media.count; i++) {
        NSMutableDictionary *item = [media[i] mutableCopy];
        if ([item[@"kind"] isEqual:@"file"]) item[@"kind"] = presentation[@"kind"];
        if (encrypted && [item[@"remoteURL"] length]) item[@"encrypted"] = @YES;
        media[i] = item;
    }
    if ([record[@"share"] count] && ![presentation[@"kind"] length]) presentation[@"kind"] = @"work";
    if (![presentation[@"kind"] length]) {
        for (NSDictionary *item in media) if ([@[@"image", @"audio", @"video"] containsObject:item[@"kind"]] && ![item[@"cover"] boolValue] && ![item[@"shared"] boolValue]) { presentation[@"kind"] = item[@"kind"]; break; }
    }
    if ([@[@"image", @"audio", @"video", @"location"] containsObject:presentation[@"kind"]]) [result removeObjectForKey:@"share"];
    if ([presentation[@"kind"] isEqual:@"work"]) {
        NSMutableDictionary *share = [record[@"share"] isKindOfClass:NSDictionary.class] ? [record[@"share"] mutableCopy] : [NSMutableDictionary dictionary];
        for (NSString *field in @[@"id", @"title", @"author"]) if (![DyyinContentString(share[field]) length] && [DyyinContentString(presentation[field]) length]) share[field] = presentation[field];
        if (share.count) result[@"share"] = share;
    }
    if ([presentation[@"kind"] isEqual:@"recall-notice"] || [record[@"systemRecallNotice"] boolValue] ||
        ([record[@"type"] longLongValue] == 60001 && [record[@"presentationClass"] isEqual:@"AWEIMRecallMessage"]) || DyyinHostIdentifiesRecallNotice(record[@"type"])) {
        presentation[@"kind"] = @"recall-notice";
        result[@"systemRecallNotice"] = @YES;
        result[@"available"] = @NO;
        if ([presentation[@"recallTargetID"] length]) result[@"recallTargetID"] = presentation[@"recallTargetID"];
    }
    result[@"card"] = presentation; result[@"media"] = media; result[@"presentationVersion"] = @8;
    return result;
}
NSString *DyyinRecallWorkIdentifier(NSDictionary *record) {
    record = DyyinRecallEnrichRecord(record);
    if ([record[@"systemRecallNotice"] boolValue]) return @"";
    NSDictionary *share = [record[@"share"] isKindOfClass:NSDictionary.class] ? record[@"share"] : @{};
    NSString *identifier = DyyinContentString(share[@"id"]);
    if (!identifier.length && [record[@"card"][@"kind"] isEqual:@"work"]) identifier = DyyinContentString(record[@"card"][@"id"]);
    if (!identifier.length || identifier.length > 40 || [identifier isEqual:@"0"]) return @"";
    for (NSUInteger i = 0; i < identifier.length; i++) { unichar c = [identifier characterAtIndex:i]; if (c < '0' || c > '9') return @""; }
    return identifier;
}
NSString *DyyinRecallSummary(NSDictionary *record) {
    record = DyyinRecallEnrichRecord(record);
    NSString *comment = DyyinContentString(record[@"comment"][@"text"]);
    NSString *sharedTitle = DyyinContentString(record[@"share"][@"title"]);
    if (comment.length) return [NSString stringWithFormat:@"评论：%@%@", comment, sharedTitle.length ? [@"\n分享作品：" stringByAppendingString:sharedTitle] : @""];
    if (sharedTitle.length) return [@"分享作品 · " stringByAppendingString:sharedTitle];
    NSDictionary *card = record[@"card"]; NSString *kind = card[@"kind"], *title = card[@"title"], *text = card[@"text"];
    if ([kind isEqual:@"recall-notice"]) return @"撤回提示 · 原始消息请查看对应记录";
    NSString *mediaLabel = @{@"image": @"图片消息", @"audio": @"语音消息", @"video": @"视频消息"}[kind ?: @""];
    if (mediaLabel) return [card[@"transcript"] length] ? [NSString stringWithFormat:@"%@\n转写：%@", mediaLabel, card[@"transcript"]] : mediaLabel;
    NSString *label = @{@"sticker": @"表情", @"work": @"分享作品", @"goods": @"商品", @"live": @"直播", @"location": @"位置"}[kind ?: @""];
    if (label) { NSString *detail = title.length ? title : text; return detail.length ? [NSString stringWithFormat:@"%@ · %@", label, detail] : label; }
    if (text.length) return text; if (title.length) return title;
    NSDictionary *content = [record[@"content"] isKindOfClass:NSDictionary.class] ? record[@"content"] : @{};
    NSString *plain = DyyinValueForKeys(content, @[@"text", @"content", @"title", @"display_content"]);
    if (plain.length && ![plain hasPrefix:@"{"]) return plain;
    NSDictionary *media = [record[@"media"] firstObject];
    NSString *name = @{@"image": @"图片消息", @"audio": @"语音消息", @"video": @"视频消息", @"file": @"文件消息"}[media[@"kind"] ?: @""];
    return name ?: ([record[@"available"] boolValue] ? @"未识别的消息" : @"未取得撤回前的内容");
}

BOOL DyyinRecallRecordShouldHide(NSDictionary *record) {
    record = DyyinRecallEnrichRecord(record);
    if ([record[@"systemRecallNotice"] boolValue]) return YES;
    if ([record[@"media"] count] || DyyinRecallWorkIdentifier(record).length) return NO;
    NSString *summary = DyyinRecallSummary(record);
    return [summary isEqual:@"未识别的消息"] || [summary isEqual:@"未取得撤回前的内容"];
}
NSArray *DyyinRecallPreviewCandidates(NSDictionary *record) {
    record = DyyinRecallEnrichRecord(record);
    NSMutableArray *images = [NSMutableArray array];
    BOOL work = DyyinRecallWorkIdentifier(record).length > 0 || [record[@"card"][@"kind"] isEqual:@"work"];
    for (NSDictionary *item in record[@"media"]) {
        if (![item[@"kind"] isEqual:@"image"] || DyyinUnrelatedMediaPath(DyyinContentString(item[@"field"]))) continue;
        // 旧的未分类图片不得顶替已明确识别的封面。
        if (work && [item[@"sticker"] boolValue]) continue;
        [images addObject:item];
    }
    [images sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSInteger qa = [a[@"quality"] integerValue], qb = [b[@"quality"] integerValue];
        if (!qa) qa = [a[@"cover"] boolValue] || [DyyinContentString(a[@"name"]) containsString:@"封面"] ? 500 : 50;
        if (!qb) qb = [b[@"cover"] boolValue] || [DyyinContentString(b[@"name"]) containsString:@"封面"] ? 500 : 50;
        return qa == qb ? NSOrderedSame : (qa > qb ? NSOrderedAscending : NSOrderedDescending);
    }];
    return images;
}
NSDictionary *DyyinRecallPrimaryMedia(NSDictionary *record) {
    record = DyyinRecallEnrichRecord(record);
    NSString *kind = record[@"card"][@"kind"];
    BOOL direct = [@[@"image", @"audio", @"video"] containsObject:kind ?: @""];
    NSDictionary *selected = nil; NSInteger best = NSIntegerMin;
    for (NSDictionary *item in record[@"media"]) {
        if (!DyyinArchiveMediaSelectable(kind.UTF8String, [DyyinContentString(item[@"kind"]) UTF8String],
            direct, [item[@"cover"] boolValue], [item[@"shared"] boolValue])) continue;
        BOOL local = NO;
        for (NSString *key in @[@"sourcePath", @"cachedPath"]) {
            NSString *path = [item[key] isKindOfClass:NSString.class] ? item[key] : nil;
            if (path.length && [NSFileManager.defaultManager isReadableFileAtPath:path]) local = YES;
        }
        NSInteger score = (local ? 100000 : 0) + (![item[@"encrypted"] boolValue] ? 10000 : 0) + [item[@"quality"] integerValue];
        if (!selected || score > best) { selected = item; best = score; }
    }
    return selected;
}
