// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinShareParserModel.h"
#import "DyyinShareCityCodes.h"
#import <math.h>

static NSDictionary *DyyinShareModelUnwrap(id json) {
    id current=json;
    for (NSUInteger depth=0;depth<6;depth++) {
        if ([current isKindOfClass:NSArray.class]) current=[current firstObject];
        if (![current isKindOfClass:NSDictionary.class]) return nil;
        id nested=nil;
        for (NSString *key in @[@"data",@"result",@"aweme_detail",@"video_info",@"item"]) {
            id candidate=[(NSDictionary *)current objectForKey:key];
            if ([candidate isKindOfClass:NSDictionary.class] || [candidate isKindOfClass:NSArray.class]) { nested=candidate; break; }
        }
        if (!nested) return current;
        current=nested;
    }
    return [current isKindOfClass:NSDictionary.class] ? current : nil;
}

static id DyyinShareModelValue(id object, NSString *path) {
    if (!object || ![path isKindOfClass:NSString.class]) return nil;
    @try {
        id value=object;
        for (NSString *component in [path componentsSeparatedByString:@"."]) {
            if ([value isKindOfClass:NSDictionary.class]) value=[(NSDictionary *)value objectForKey:component];
            else if ([value isKindOfClass:NSArray.class]) {
                NSUInteger index=component.integerValue;
                if (!component.length || index >= [(NSArray *)value count]) return nil;
                value=[(NSArray *)value objectAtIndex:index];
            } else if ([value respondsToSelector:@selector(valueForKey:)]) value=[value valueForKey:component];
            else return nil;
            if (!value || value==NSNull.null) return nil;
        }
        return value;
    } @catch (NSException *exception) { (void)exception; return nil; }
}

static id DyyinShareModelPick(id object, NSArray<NSString *> *paths) {
    for (NSString *path in paths) {
        id value=DyyinShareModelValue(object,path);
        if (!value || value==NSNull.null) continue;
        if ([value isKindOfClass:NSString.class] && ![value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) continue;
        if (([value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) && ![value count]) continue;
        return value;
    }
    return nil;
}

static NSString *DyyinShareModelText(id value) {
    if ([value isKindOfClass:NSString.class]) return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return @"";
}

static NSString *DyyinShareModelURL(id value) {
    if ([value isKindOfClass:NSString.class]) {
        NSString *text=DyyinShareModelText(value); NSURL *url=[NSURL URLWithString:text];
        return [@[@"http",@"https"] containsObject:url.scheme.lowercaseString] && url.host.length ? text : @"";
    }
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) { NSString *url=DyyinShareModelURL(item); if (url.length) return url; }
        return @"";
    }
    if ([value isKindOfClass:NSDictionary.class])
        return DyyinShareModelURL(DyyinShareModelPick(value,@[@"url_list.0",@"url_list",@"urlList.0",@"urlList",@"url",@"uri"]));
    return @"";
}

static NSString *DyyinShareModelFirstURL(id object, NSArray<NSString *> *paths) {
    for (NSString *path in paths) {
        NSString *url=DyyinShareModelURL(DyyinShareModelValue(object,path));
        if (url.length) return url;
    }
    return @"";
}

BOOL DyyinShareParserIsDailyWork(id aweme) {
    for (NSString *key in @[@"isStory",@"is25Story",@"isStoryAlbum",@"isStoryImageOriginText",
                            @"isStoryLivePhotoVideo",@"isStoryRichAweme",@"isStorySimpleImage"]) {
        id value=DyyinShareModelValue(aweme,key);
        if ([value respondsToSelector:@selector(boolValue)] && [value boolValue]) return YES;
    }
    return NO;
}
static NSString *DyyinShareModelLiveURL(id object) {
    return DyyinShareModelFirstURL(object,@[@"live_videourl",@"videoURL",@"live_url",@"livePhotoUrl",@"live_photo_url",
        @"clipVideo.playURL.originURLList",@"clipVideo.playURL.urlList",@"clipVideo.playURL.origin_url_list",@"clipVideo.playURL.url_list",@"clipVideo.playURL.url",
        @"clipVideo.h264URL.originURLList",@"clipVideo.h264URL.urlList",
        @"clip_video.play_addr.url_list",@"clip_video.play_url.url_list",@"clip_video.play_url"]);
}

static void DyyinShareModelCollectURLs(id value, NSMutableArray<NSString *> *urls, NSUInteger depth) {
    if (!value || value==NSNull.null || depth>10 || urls.count>=100) return;
    if ([value isKindOfClass:NSString.class]) {
        NSString *text=DyyinShareModelText(value);
        NSArray *lines=[text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
        if (lines.count>1) {
            for (NSString *line in lines) DyyinShareModelCollectURLs(line,urls,depth+1);
            return;
        }
        NSArray *pipeParts=[text componentsSeparatedByString:@"|"];
        if (pipeParts.count>1) {
            for (NSString *part in pipeParts) DyyinShareModelCollectURLs(part,urls,depth+1);
            return;
        }
        NSString *url=DyyinShareModelURL(text);
        if (url.length && ![urls containsObject:url]) [urls addObject:url];
        return;
    }
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)value) {
            DyyinShareModelCollectURLs(item,urls,depth+1);
            if (urls.count>=100) break;
        }
        return;
    }
    if (![value isKindOfClass:NSDictionary.class]) return;
    NSDictionary *dictionary=value;
    for (NSString *key in @[@"originURLList",@"origin_url_list",@"URLList",@"url_list",@"urlList",@"url",@"uri",@"src",@"origin_url",@"originUrl",
                            @"image_url",@"imageUrl",@"display_image",@"origin_image",@"image"]) {
        id candidate=dictionary[key];
        if (candidate) DyyinShareModelCollectURLs(candidate,urls,depth+1);
        if (urls.count>=100) break;
    }
}

static NSArray<NSString *> *DyyinShareModelURLs(id value) {
    NSMutableArray<NSString *> *urls=[NSMutableArray new];
    DyyinShareModelCollectURLs(value,urls,0);
    return [urls copy];
}

static BOOL DyyinShareModelVideoURL(NSString *value) {
    NSURLComponents *parts=[NSURLComponents componentsWithString:value];
    if ([@[@"mp4",@"mov",@"m4v"] containsObject:parts.URL.pathExtension.lowercaseString]) return YES;
    for (NSURLQueryItem *item in parts.queryItems)
        if ([item.name.lowercaseString isEqual:@"mime_type"] && [item.value.lowercaseString containsString:@"video"]) return YES;
    return [parts.path.lowercaseString containsString:@"/video/"];
}

static NSDictionary *DyyinShareModelMediaEntry(id entry, NSUInteger index, NSString *forcedLive) {
    NSString *url=DyyinShareModelURL(entry);
    NSString *label=DyyinShareModelText(DyyinShareModelPick(entry,@[@"level",@"label",@"title",@"type"]));
    NSString *kind=DyyinShareModelText(DyyinShareModelValue(entry,@"kind")).lowercaseString;
    NSString *live=forcedLive.length ? forcedLive : DyyinShareModelLiveURL(entry);
    NSString *image=DyyinShareModelURL(DyyinShareModelPick(entry,@[@"imageURL",@"image_url",@"cover",@"cover_url",@"origin_image"]));
    BOOL isLive=live.length || [kind isEqual:@"live"] || [label containsString:@"实况"] || [label containsString:@"动图"] || [label.lowercaseString containsString:@"live"];
    BOOL isVideo=[kind isEqual:@"video"] || DyyinShareModelVideoURL(url);
    if (isLive) {
        if (!live.length && isVideo) live=url;
        if (!image.length && !isVideo && ![url isEqual:live]) image=url;
        kind=@"live";
    } else if (isVideo) { live=url; kind=@"video"; }
    else { if (!image.length) image=url; kind=@"image"; }
    if (!image.length && !live.length) return nil;
    NSString *noun=[kind isEqual:@"live"] ? @"实况" : ([kind isEqual:@"video"] ? @"视频" : @"图片");
    return @{@"kind":kind,@"imageURL":image ?: @"",@"videoURL":live ?: @"",@"index":@(index),
        @"label":[NSString stringWithFormat:@"第 %lu 张%@",(unsigned long)index+1,noun],
        @"size":DyyinShareModelText(DyyinShareModelValue(entry,@"size"))};
}

NSArray<NSDictionary *> *DyyinShareParserMediaItems(NSDictionary *result) {
    NSArray *ready=[result[@"mediaItems"] isKindOfClass:NSArray.class] ? result[@"mediaItems"] : nil;
    if (ready) return ready;
    NSMutableArray *items=[NSMutableArray new];
    NSArray *images=[result[@"images"] isKindOfClass:NSArray.class] ? result[@"images"] : @[];
    NSArray *lives=[result[@"imageLiveVideos"] isKindOfClass:NSArray.class] ? result[@"imageLiveVideos"] : @[];
    for (NSUInteger i=0;i<images.count;i++) {
        NSString *live=i<lives.count ? DyyinShareModelURL(lives[i]) : @"";
        NSDictionary *item=DyyinShareModelMediaEntry(images[i],i,live);
        if (item) [items addObject:item];
    }
    if (!items.count) {
        NSString *video=DyyinShareModelURL(result[@"video"]);
        if (video.length) [items addObject:@{@"kind":@"video",@"imageURL":@"",@"videoURL":video,@"index":@0,@"label":@"视频作品",@"size":@""}];
    }
    return [items copy];
}

NSString *DyyinShareParserAlbumDescription(NSDictionary *result) {
    NSMutableArray *fields=[NSMutableArray new];
    for (NSArray *pair in @[@[@"author",@"抖音作者"],@[@"authorDisplayID",@"抖音号"],@[@"authorUID",@"作者 UID"],@[@"authorID",@"平台作者 ID"],
        @[@"authorProfile",@"作者主页"],@[@"caption",@"作品文案"],@[@"workID",@"作品 ID"],@[@"date",@"发布时间"],@[@"ip",@"发布属地"]]) {
        NSString *text=DyyinShareModelText(result[pair[0]]);
        if (text.length) [fields addObject:[NSString stringWithFormat:@"%@：%@",pair[1],text]];
    }
    NSURLComponents *source=[NSURLComponents componentsWithString:DyyinShareModelURL(result[@"source"])];
    if (source.host.length) { source.query=nil; source.fragment=nil; [fields addObject:[@"作品链接：" stringByAppendingString:source.string]]; }
    return [fields componentsJoinedByString:@"\n"];
}

static NSString *DyyinShareModelLevel(id value) {
    if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) return DyyinShareModelText(value);
    if ([value isKindOfClass:NSArray.class]) {
        NSMutableArray *parts=[NSMutableArray new];
        for (id item in value) { NSString *part=DyyinShareModelLevel(item); if (part.length) [parts addObject:part]; }
        return [parts componentsJoinedByString:@" · "];
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableArray *parts=[NSMutableArray new];
        for (NSString *key in @[@"resolution",@"width",@"height",@"fps",@"frame_rate",@"frameRate",@"size",@"name",@"level"]) {
            NSString *part=DyyinShareModelText([value objectForKey:key]);
            if (part.length) [parts addObject:[NSString stringWithFormat:@"%@ %@",key,part]];
        }
        return [parts componentsJoinedByString:@" · "];
    }
    return @"";
}

static void DyyinShareMergeStatistics(NSMutableDictionary *mapped, id post) {
    NSDictionary *aliases=@{
        @"likes":@[@"diggCount",@"digg_count",@"like_count",@"likeCount"],
        @"comments":@[@"commentCount",@"comment_count"],
        @"favorites":@[@"favoriteCount",@"collectCount",@"collect_count",@"favorite_count"],
        @"shares":@[@"shareCount",@"share_count"],
        @"downloads":@[@"downLoadCount",@"downloadCount",@"download_count",@"down_load_count"],
        @"recommendations":@[@"recommendCount",@"recommend_count"],
        @"viewsExact":@[@"playCount",@"play_count"]
    };
    NSString *pattern=@"^(?:[0-9]{1,20}|[0-9]{1,3}(?:,[0-9]{3}){1,6}|[0-9]{1,12}(?:[.][0-9]{1,3})?[万亿])[+]?$";
    id statistics=DyyinShareModelPick(post,@[@"statistics",@"stats"]);
    for (NSString *key in aliases) {
        if ([key isEqual:@"viewsExact"] && DyyinShareModelText(mapped[key]).length) continue;
        for (NSString *name in aliases[key]) {
            id raw=DyyinShareModelValue(statistics,name) ?: DyyinShareModelValue(post,name);
            if ([raw isKindOfClass:[@YES class]]) continue;
            NSString *value=DyyinShareModelText(raw);
            if (!value.length || value.length>28 || [value rangeOfString:pattern options:NSRegularExpressionSearch].location==NSNotFound) continue;
            mapped[key]=value;
            break;
        }
    }
}

static NSString *DyyinShareModelDate(id value) {
    NSString *raw=DyyinShareModelText(value);
    if (!raw.length || [raw rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location!=NSNotFound) return raw;
    double epoch=raw.doubleValue;
    if (epoch>100000000000.0) epoch/=1000.0;
    if (epoch<=0 || epoch>=32503680000.0 || !isfinite(epoch)) return @"";
    NSDateFormatter *formatter=[NSDateFormatter new]; formatter.locale=[NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    formatter.timeZone=[NSTimeZone localTimeZone];
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    NSString *dateFormat=@"yyyy-MM-dd HH:mm:ss";
    if ([defaults boolForKey:@"DYYYDateTimeFormat_YMDHM"]) dateFormat=@"yyyy-MM-dd HH:mm";
    else if ([defaults boolForKey:@"DYYYDateTimeFormat_MDHM"]) dateFormat=@"MM-dd HH:mm";
    else if ([defaults boolForKey:@"DYYYDateTimeFormat_HMS"]) dateFormat=@"HH:mm:ss";
    else if ([defaults boolForKey:@"DYYYDateTimeFormat_HM"]) dateFormat=@"HH:mm";
    else if ([defaults boolForKey:@"DYYYDateTimeFormat_YMD"]) dateFormat=@"yyyy-MM-dd";
    else {
        NSString *custom=[defaults stringForKey:@"DYYYDateTimeFormat"];
        if (custom.length) dateFormat=custom;
    }
    formatter.dateFormat=dateFormat;
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:epoch]] ?: raw;
}

static NSArray *DyyinShareAvatarCandidates(id data,NSArray *paths) {
    NSMutableArray *urls=[NSMutableArray new];
    for (NSString *path in paths) {
        id raw=DyyinShareModelValue(data,path);
        if (raw && ![raw isKindOfClass:NSString.class] && ![raw isKindOfClass:NSArray.class] && ![raw isKindOfClass:NSDictionary.class])
            {
            NSMutableArray *native=[NSMutableArray new];
            for (NSString *key in @[@"originURLList",@"URLList",@"urlList"])
                [native addObjectsFromArray:DyyinShareModelURLs(DyyinShareModelValue(raw,key))];
            raw=native;
        }
        for (NSString *url in DyyinShareModelURLs(raw)) {
        if (![urls containsObject:url]) [urls addObject:url];
        if (urls.count>=6) return urls;
        }
    }
    return urls;
}
NSArray<NSString *> *DyyinShareParserAvatarURLs(NSDictionary *result,BOOL original) {
    (void)original;
    return DyyinShareAvatarCandidates(result,@[@"avatarOriginalURLs",@"avatarURLs",@"avatar"]);
}
NSDictionary *DyyinShareParserAvatarProfileResult(NSDictionary *result,id response) {
    if (![response isKindOfClass:NSDictionary.class]) return nil;
    id code=response[@"status_code"];
    if (code && ![DyyinShareModelText(code) isEqual:@"0"]) return nil;
    id body=[response[@"data"] isKindOfClass:NSDictionary.class] ? response[@"data"] : response;
    code=body[@"status_code"]; if (code && ![DyyinShareModelText(code) isEqual:@"0"]) return nil;
    id user=body[@"user"] ?: body[@"user_info"];
    if (![user isKindOfClass:NSDictionary.class]) return nil;
    NSString *uid=DyyinShareModelText(result[@"authorUID"]),*sec=DyyinShareModelText(result[@"authorSecUID"]);
    NSString *gotUID=DyyinShareModelText(user[@"uid"]),*gotSec=DyyinShareModelText(user[@"sec_uid"]);
    if ((!uid.length && !sec.length) || (uid.length && ![uid isEqual:gotUID]) || (sec.length && ![sec isEqual:gotSec])) return nil;
    NSArray *urls=DyyinShareAvatarCandidates(user,@[@"avatar_larger",@"avatar_medium",@"avatar_300x300",@"avatar_168x168",@"avatar_thumb"]);
    if (!urls.count) return nil;
    NSMutableDictionary *updated=[result mutableCopy];
    updated[@"avatarOriginalURLs"]=urls; updated[@"avatarURLs"]=urls; updated[@"avatar"]=urls.firstObject;
    updated[@"avatarSource"]=@"verified_profile";
    return updated;
}
NSDictionary *DyyinShareParserMappedResult(id json, NSString *sourceURL) {
    if ([json isKindOfClass:NSDictionary.class] && [json[@"__dyyin_share_parser_v2"] boolValue] && [json[@"source"] isEqual:sourceURL]) {
        NSMutableDictionary *cached=[json mutableCopy];
        cached[@"mediaItems"]=DyyinShareParserMediaItems(json);
        return [cached copy];
    }
    if ([json isKindOfClass:NSDictionary.class]) {
        id code=json[@"code"];
        if (code && code!=NSNull.null) {
            NSString *value=DyyinShareModelText(code);
            if (![value isEqual:@"200"] && [value caseInsensitiveCompare:@"success"]!=NSOrderedSame) return nil;
        }
    }
    NSDictionary *data=DyyinShareModelUnwrap(json);
    if (!data || !sourceURL.length) return nil;
    NSString *name=DyyinShareModelText(DyyinShareModelPick(data,@[@"author.nickname",@"author_name",@"authorname",@"nickname",@"author"]));
    NSArray *avatarURLs=DyyinShareAvatarCandidates(data,@[@"author.avatar_larger",@"author.avatar300",@"author.avatar_medium",@"author.avatar_thumb",@"author.avatar",@"avatar",@"avatar_url",@"author_avatar_url"]);
    NSArray *originalAvatars=DyyinShareAvatarCandidates(data,@[@"author.avatar_larger",@"author.avatar_medium",@"author.avatar_thumb",@"author.avatar",@"avatar",@"avatar_url",@"author_avatar_url"]);
    NSString *avatar=avatarURLs.firstObject ?: @"";
    NSString *bio=DyyinShareModelText(DyyinShareModelPick(data,@[@"author.signature",@"author.bio",@"author_desc",@"signature"]));
    NSMutableArray<NSString *> *images=[NSMutableArray new];
    for (NSString *path in @[@"images",@"image_list",@"imageList",@"image_urls",@"imageUrls",@"photo_urls",@"photoUrls",@"photos",@"album_images",@"albumImages",@"image"]) {
        DyyinShareModelCollectURLs(DyyinShareModelValue(data,path),images,0);
        if (images.count>=100) break;
    }
    id rawURL=DyyinShareModelPick(data,@[@"url"]);
    NSString *mediaType=DyyinShareModelText(DyyinShareModelPick(data,@[@"media_type",@"mediaType",@"type",@"aweme_type"])).lowercaseString;
    BOOL imageType=[mediaType containsString:@"image"] || [mediaType containsString:@"photo"] ||
        [mediaType containsString:@"album"] || [mediaType containsString:@"图"] || [mediaType isEqual:@"68"];
    if (!images.count && ([rawURL isKindOfClass:NSArray.class] || [rawURL isKindOfClass:NSDictionary.class])) {
        NSArray *candidates=DyyinShareModelURLs(rawURL);
        if (imageType || candidates.count>1 || [[NSURL URLWithString:candidates.firstObject].pathExtension.lowercaseString isEqual:@"jpg"] ||
            [[NSURL URLWithString:candidates.firstObject].pathExtension.lowercaseString isEqual:@"jpeg"] ||
            [[NSURL URLWithString:candidates.firstObject].pathExtension.lowercaseString isEqual:@"png"] ||
            [[NSURL URLWithString:candidates.firstObject].pathExtension.lowercaseString isEqual:@"webp"] ||
            [[NSURL URLWithString:candidates.firstObject].pathExtension.lowercaseString isEqual:@"heic"])
            [images addObjectsFromArray:candidates];
    }
    if (!images.count && [rawURL isKindOfClass:NSString.class]) {
        NSString *extension=[NSURL URLWithString:DyyinShareModelURL(rawURL)].pathExtension.lowercaseString;
        if (imageType || [@[@"jpg",@"jpeg",@"png",@"webp",@"heic"] containsObject:extension])
            [images addObjectsFromArray:DyyinShareModelURLs(rawURL)];
    }
    NSString *video=DyyinShareModelURL(DyyinShareModelPick(data,@[@"video.play_addr",@"video.download_addr",@"video.playAddr",@"video_url",@"videoUrl",@"play_url",@"playUrl"]));
    if (!video.length && !images.count) video=DyyinShareModelURL(rawURL);
    NSString *music=DyyinShareModelURL(DyyinShareModelPick(data,@[@"music.play_url",@"music.playUrl",@"music_url",@"music.url"]));
    NSString *fuzzy=DyyinShareModelText(DyyinShareModelPick(data,@[@"play_count_fuzzy",@"statistics.play_count_fuzzy",@"statistics.play_count",@"play_count",@"view_count",@"views"]));
    NSString *exact=DyyinShareModelText(DyyinShareModelPick(data,@[@"play_count_exact",@"statistics.play_count_exact",@"play_count",@"view_count",@"views"]));
    NSMutableArray *levelParts=[NSMutableArray new];
    NSString *size=DyyinShareModelText(DyyinShareModelPick(data,@[@"size",@"video.size",@"file_size_text",@"LEVEL.size"]));
    NSString *fps=DyyinShareModelText(DyyinShareModelPick(data,@[@"fps",@"frame_rate",@"frameRate",@"video.fps",@"video.frame_rate",@"LEVEL.fps"]));
    if (size.length) [levelParts addObject:[NSString stringWithFormat:@"文件大小 %@",size]];
    if (fps.length) [levelParts addObject:[fps.lowercaseString containsString:@"fps"] ? fps : [NSString stringWithFormat:@"%@ fps",fps]];
    NSString *level=DyyinShareModelLevel(DyyinShareModelPick(data,@[@"LEVEL",@"level",@"video.level"]));
    if (!level.length) level=[levelParts componentsJoinedByString:@" · "];
    NSMutableArray *mediaItems=[NSMutableArray new];
    NSArray *serviceItems=[data[@"images"] isKindOfClass:NSArray.class] ? data[@"images"] : nil;
    if (serviceItems) for (id raw in serviceItems) {
        if (mediaItems.count>=100) break;
        NSDictionary *entry=DyyinShareModelMediaEntry(raw,mediaItems.count,@"");
        if (entry) [mediaItems addObject:entry];
    }
    if (!mediaItems.count) for (NSUInteger i=0;i<images.count;i++) {
        NSString *image=images[i];
        NSDictionary *entry=DyyinShareModelMediaEntry(image,i,@"");
        if (entry) [mediaItems addObject:entry];
    }
    if (mediaItems.count) {
        [images removeAllObjects];
        for (NSDictionary *entry in mediaItems) if ([entry[@"imageURL"] length]) [images addObject:entry[@"imageURL"]];
    }
    if (!mediaItems.count && video.length) [mediaItems addObject:@{@"kind":@"video",@"imageURL":@"",@"videoURL":video,@"index":@0,@"label":@"视频作品",@"size":size}];
    NSDictionary *result=@{
        @"__dyyin_share_parser_v2":@YES,@"source":sourceURL,@"author":name,@"avatar":avatar,@"avatarURLs":avatarURLs,@"avatarOriginalURLs":originalAvatars,@"bio":bio,
        @"video":video,@"images":[images copy],@"music":music,@"mediaItems":[mediaItems copy],
        @"authorDisplayID":DyyinShareModelText(DyyinShareModelPick(data,@[@"author.unique_id",@"author.uniqueID",@"author.short_id",@"unique_id"])),
        @"authorUID":DyyinShareModelText(DyyinShareModelPick(data,@[@"author.uid",@"author.userID",@"author_uid"])),
        @"authorSecUID":DyyinShareModelText(DyyinShareModelPick(data,@[@"author.sec_uid",@"author.secUserID",@"sec_uid"])),
        @"authorID":DyyinShareModelText(DyyinShareModelPick(data,@[@"author_id",@"aweme_author_id"])),
        @"workID":DyyinShareModelText(DyyinShareModelPick(data,@[@"aweme_id",@"itemID",@"id"])),
        @"musicName":DyyinShareModelText(DyyinShareModelPick(data,@[@"music.title",@"music_name",@"music"])),
        @"caption":DyyinShareModelText(DyyinShareModelPick(data,@[@"desc",@"caption",@"aweme_desc",@"title"])),
        @"views":fuzzy,@"viewsExact":exact,
        @"date":DyyinShareModelDate(DyyinShareModelPick(data,@[@"create_time",@"createTime",@"publish_time",@"publishTime",@"publish_time_text"])),
        @"ip":DyyinShareModelText(DyyinShareModelPick(data,@[@"ip_location",@"ipAttribution",@"ip_attribution",@"ipLocation",@"publish_ip",@"ip"])),
        @"level":level,@"size":size,@"fps":fps,
        @"cityCode":DyyinShareModelText(DyyinShareModelPick(data,@[@"city_code",@"cityCode"]))
    };
    NSMutableDictionary *withMetadata=[result mutableCopy];
    DyyinShareMergeStatistics(withMetadata,data);
    NSString *city=DyyinShareCityName(result[@"cityCode"]);
    if (city.length) withMetadata[@"ip"]=city;
    return [withMetadata copy];
}

NSDictionary *DyyinShareParserApplyingPostMetadata(NSDictionary *result, id aweme) {
    if (![result isKindOfClass:NSDictionary.class] || ![result[@"__dyyin_share_parser_v2"] boolValue] || !aweme) return result;
    NSString *nativeWork=DyyinShareModelText(DyyinShareModelPick(aweme,@[@"itemID",@"awemeId",@"aweme_id"]));
    NSString *resultWork=DyyinShareModelText(result[@"workID"]);
    NSString *nativeUID=DyyinShareModelText(DyyinShareModelPick(aweme,@[@"author.userID",@"author.uid"]));
    NSString *resultUID=DyyinShareModelText(result[@"authorUID"]);
    if ((nativeWork.length && resultWork.length && ![nativeWork isEqual:resultWork]) ||
        (nativeUID.length && resultUID.length && ![nativeUID isEqual:resultUID])) return result;
    NSMutableDictionary *mapped=[result mutableCopy];
    DyyinShareMergeStatistics(mapped,aweme);
    NSArray *nativeLarge=DyyinShareAvatarCandidates(aweme,@[@"author.avatarLarger",@"author.avatar_larger",
        @"author.avatar300",@"author.avatar300X300",@"author.avatar300x300",@"author.avatar168",
        @"author.avatar168X168",@"author.avatar168x168",@"author.avatarMedium",@"author.avatarThumb"]);
    if (nativeLarge.count) {
        mapped[@"avatarURLs"]=nativeLarge; mapped[@"avatarOriginalURLs"]=nativeLarge;
        mapped[@"avatar"]=nativeLarge.firstObject; mapped[@"avatarSource"]=@"native";
    }
    NSArray *existing=DyyinShareParserMediaItems(result);
    id album=DyyinShareModelValue(aweme,@"albumImages");
    if ([album isKindOfClass:NSArray.class] && [album count]) {
        NSMutableArray<NSDictionary *> *nativeItems=[NSMutableArray new];
        NSUInteger index=0;
        for (id raw in (NSArray *)album) {
            if (index>=100) break;
            NSString *image=DyyinShareModelURL(DyyinShareModelPick(raw,@[@"urlList.0",@"url_list.0",@"display_image.url_list.0",@"origin_url_list.0",@"originURLList.0",@"url"]));
            NSString *live=DyyinShareModelLiveURL(raw);
            BOOL liveMarked=live.length || DyyinShareModelValue(raw,@"clipVideo") || DyyinShareModelValue(raw,@"clip_video");
            NSDictionary *entry=DyyinShareModelMediaEntry(@{@"imageURL":image ?: @"",@"videoURL":live ?: @"",
                @"kind":liveMarked ? @"live" : @"image"},index,live);
            if (entry) [nativeItems addObject:entry];
            index++;
        }
        if (nativeItems.count && (!existing.count || nativeItems.count==existing.count)) {
            NSMutableArray *merged=[NSMutableArray new];
            for (NSUInteger i=0;i<nativeItems.count;i++) {
                NSMutableDictionary *entry=[(i<existing.count ? existing[i] : nativeItems[i]) mutableCopy];
                NSDictionary *native=nativeItems[i];
                if (![entry[@"imageURL"] length] && [native[@"imageURL"] length]) entry[@"imageURL"]=native[@"imageURL"];
                if (![entry[@"videoURL"] length] && [native[@"videoURL"] length]) entry[@"videoURL"]=native[@"videoURL"];
                if ([native[@"kind"] isEqual:@"live"] || ([entry[@"imageURL"] length] && [entry[@"videoURL"] length])) entry[@"kind"]=@"live";
                entry[@"index"]=@(i);
                NSString *noun=[entry[@"kind"] isEqual:@"live"] ? @"实况" : ([entry[@"kind"] isEqual:@"video"] ? @"视频" : @"图片");
                entry[@"label"]=[NSString stringWithFormat:@"第 %lu 张%@",(unsigned long)i+1,noun];
                [merged addObject:entry];
            }
            mapped[@"mediaItems"]=[merged copy];
        }
    }
    BOOL animated=DyyinShareModelValue(aweme,@"animatedImageVideoInfo")!=nil ||
        DyyinShareModelValue(aweme,@"animated_image_video_info")!=nil ||
        [DyyinShareModelValue(aweme,@"isLivePhoto") boolValue];
    if ((!([album isKindOfClass:NSArray.class]) || ![album count]) && animated && existing.count<=1) {
        NSString *video=DyyinShareModelFirstURL(aweme,@[@"video.playURL.originURLList",@"video.playURL.urlList",
            @"video.h264URL.originURLList",@"video.h264URL.urlList",@"video.play_addr.url_list"]);
        NSString *photo=DyyinShareModelFirstURL(aweme,@[@"video.coverURL.originURLList",@"video.coverURL.urlList",
            @"video.originCover.originURLList",@"video.cover.url_list",@"video.origin_cover.url_list"]);
        NSMutableDictionary *entry=existing.count ? [existing[0] mutableCopy] : [NSMutableDictionary new];
        if (video.length && ![entry[@"videoURL"] length]) entry[@"videoURL"]=video;
        if (![entry[@"imageURL"] length] && photo.length) entry[@"imageURL"]=photo;
        if ([entry[@"videoURL"] length] || [entry[@"imageURL"] length]) {
            entry[@"kind"]=@"live"; entry[@"index"]=@0; entry[@"label"]=@"第 1 张实况";
            mapped[@"mediaItems"]=@[entry];
        }
    }
    NSArray *items=DyyinShareParserMediaItems(mapped);
    NSMutableArray *images=[NSMutableArray new], *liveURLs=[NSMutableArray new];
    for (NSDictionary *entry in items) if ([entry[@"imageURL"] length]) {
        [images addObject:entry[@"imageURL"]];
        [liveURLs addObject:[entry[@"kind"] isEqual:@"live"] ? entry[@"videoURL"] : @""];
    }
    mapped[@"images"]=[images copy];
    mapped[@"imageLiveVideos"]=[liveURLs copy];
    for (NSArray *field in @[
        @[@"author",@[@"author.nickname"]],
        @[@"bio",@[@"author.signature",@"author.bio"]],
        @[@"authorDisplayID",@[@"author.uniqueIDForShow",@"author.tiktokDisplayID",@"author.uniqueID",@"author.uniqueId",@"author.unique_id",@"author.shortID",@"author.short_id"]],
        @[@"authorUID",@[@"author.userID",@"author.uid",@"author.author_id"]],
        @[@"workID",@[@"itemID",@"awemeId",@"aweme_id"]],
        @[@"caption",@[@"caption",@"descriptionString",@"descriptionSimpleString",@"desc",@"itemTitle"]]]) {
        if (!DyyinShareModelText(mapped[field[0]]).length) {
            NSString *text=DyyinShareModelText(DyyinShareModelPick(aweme,field[1]));
            if (text.length) mapped[field[0]]=text;
        }
    }
    if (!DyyinShareModelText(mapped[@"musicName"]).length) mapped[@"musicName"]=DyyinShareModelText(DyyinShareModelPick(aweme,@[@"music.musicName",@"music.title",@"music.music_name"]));
    if (!DyyinShareModelText(mapped[@"music"]).length) mapped[@"music"]=DyyinShareModelURL(DyyinShareModelPick(aweme,@[@"music.playURL.originURLList.0",@"music.playURL.urlList.0",@"music.play_url.url_list.0",@"music.playUrl"]));
    NSString *secUID=DyyinShareModelText(DyyinShareModelPick(aweme,@[@"author.secUserID",@"author.secUid",@"author.sec_uid"]));
    if (secUID.length) mapped[@"authorSecUID"]=secUID;
    if (secUID.length && [secUID rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"] invertedSet]].location==NSNotFound)
        mapped[@"authorProfile"]=[@"https://www.douyin.com/user/" stringByAppendingString:secUID];
    id created=DyyinShareModelPick(aweme,@[@"createTime",@"create_time",@"publishTime",@"publish_time"]);
    double epoch=[DyyinShareModelText(created) doubleValue];
    if (epoch>100000000000.0) epoch/=1000.0;
    if (epoch>0 && epoch<32503680000.0) mapped[@"createEpoch"]=@(epoch);
    if (!DyyinShareModelText(mapped[@"date"]).length) {
        NSString *date=DyyinShareModelDate(created);
        if (date.length) mapped[@"date"]=date;
    }
    NSString *cityCode=DyyinShareModelText(DyyinShareModelPick(aweme,@[@"cityCode",@"city_code"]));
    if (!cityCode.length) cityCode=DyyinShareModelText(mapped[@"cityCode"]);
    if (cityCode.length) mapped[@"cityCode"]=cityCode;
    NSString *city=DyyinShareCityName(cityCode);
    if (city.length) mapped[@"ip"]=city;
    for (NSArray *field in @[@[@"fps",@[@"video.fps",@"video.frameRate",@"video.frame_rate"]],
                              @[@"size",@[@"video.fileSizeText",@"video.sizeText"]]]) {
        if (!DyyinShareModelText(mapped[field[0]]).length) {
            NSString *value=DyyinShareModelText(DyyinShareModelPick(aweme,field[1]));
            if (value.length) mapped[field[0]]=value;
        }
    }
    if (!DyyinShareModelText(mapped[@"ip"]).length) {
        NSString *ip=DyyinShareModelText(DyyinShareModelPick(aweme,@[@"ipAttribution",@"ip_attribution",@"ipLocation",@"ip_location"]));
        if (ip.length) mapped[@"ip"]=ip;
    }
    return [mapped copy];
}
NSString *DyyinShareParserDisplayCount(NSString *value, BOOL exact) {
    NSString *text=DyyinShareModelText(value);
    if (exact || !text.length || [text rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location!=NSNotFound) return text;
    double count=text.doubleValue;
    if (count>=100000000.0) return [NSString stringWithFormat:@"%.1f亿",count/100000000.0];
    if (count>=10000.0) return [NSString stringWithFormat:@"%.1f万",count/10000.0];
    return text;
}

NSString *DyyinShareParserMusicFilename(NSDictionary *result) {
    NSString *identifier=DyyinShareModelText(result[@"workID"]);
    if (!identifier.length) identifier=[NSURL URLWithString:DyyinShareModelText(result[@"music"])].lastPathComponent.stringByDeletingPathExtension;
    NSString *name=DyyinShareModelText(result[@"musicName"]);
    if (!name.length || [name hasPrefix:@"http"]) name=@"背景音乐";
    NSString *base=identifier.length ? [NSString stringWithFormat:@"%@_%@",identifier,name] : name;
    NSMutableCharacterSet *invalid=[NSMutableCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|\n\r\t"];
    [invalid formUnionWithCharacterSet:NSCharacterSet.controlCharacterSet];
    base=[[base componentsSeparatedByCharactersInSet:invalid] componentsJoinedByString:@"_"];
    base=[base stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ._"]];
    while ([base lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>180 && base.length) {
        NSRange tail=[base rangeOfComposedCharacterSequenceAtIndex:base.length-1]; base=[base substringToIndex:tail.location];
    }
    if (!base.length) base=@"背景音乐";
    if ([base.pathExtension.lowercaseString isEqual:@"mp3"]) base=base.stringByDeletingPathExtension;
    return [base stringByAppendingPathExtension:@"mp3"];
}

#pragma mark - External parser visibility gate

static NSNumber *DyyinShareVisibilityNumber(id value) {
    if ([value isKindOfClass:NSNumber.class]) {
        double number=[value doubleValue];
        return isfinite(number) && fabs(number)<9e15 && trunc(number)==number ? value : nil;
    }
    if ([value isKindOfClass:NSString.class] && [value length] && [value length]<24) {
        NSScanner *scanner=[NSScanner scannerWithString:value]; long long number=0;
        if ([scanner scanLongLong:&number] && scanner.isAtEnd) return @(number);
    }
    return nil;
}
BOOL DyyinShareParserAllowsExternalParsing(id aweme) {
    if (!aweme) return NO;
    for (NSString *key in @[@"status.isPrivate",@"status.isNotPublic",@"status.isFriendVisible",@"status.isCloseFriends",
        @"status.isPartOfVisible",@"status.isSelfSeeing",@"status.isPublishExclusion",
        @"status.deleted",@"status.isProhibited",@"closeFriendVisibleMoment",
        @"status.is_private",@"status.is_not_public",@"status.is_friend_visible",@"status.is_close_friends",
        @"status.is_part_of_visible",@"status.is_self_seeing"]) {
        id value=DyyinShareModelValue(aweme,key);
        if (value && (!DyyinShareVisibilityNumber(value) || [value longLongValue]!=0)) return NO;
    }
    for (NSString *key in @[@"status.privateUserStatus",@"status.private_user_status"]) {
        NSNumber *value=DyyinShareVisibilityNumber(DyyinShareModelValue(aweme,key));
        long long status=value.longLongValue;
        if (value && (status==146 || (status>=161 && status<=164))) return NO;
    }
    id rawPrivacy=DyyinShareModelValue(aweme,@"status.privacyType");
    id rawAlias=DyyinShareModelValue(aweme,@"status.privacy_type");
    NSNumber *privacy=DyyinShareVisibilityNumber(rawPrivacy);
    NSNumber *alias=DyyinShareVisibilityNumber(rawAlias);
    if ((rawPrivacy && !privacy) || (rawAlias && !alias)) return NO;
    if ((privacy && privacy.longLongValue!=0) || (alias && alias.longLongValue!=0)) return NO;
    if (privacy && alias && ![privacy isEqual:alias]) return NO;
    id shared=DyyinShareModelPick(aweme,@[@"status.allowShare",@"status.allow_share"]);
    if (shared && (!DyyinShareVisibilityNumber(shared) || ![shared boolValue])) return NO;
    return YES;
}

NSDictionary *DyyinShareParserDailyMedia(id aweme) {
    if (!DyyinShareParserIsDailyWork(aweme)) return nil;
    NSString *source=DyyinShareModelText(DyyinShareModelPick(aweme,@[@"awemeID",@"awemeId",@"itemID"]));
    NSMutableDictionary *result=[@{@"__dyyin_share_parser_v2":@YES,@"source":[@"daily:" stringByAppendingString:source],
        @"title":DyyinShareModelText(DyyinShareModelValue(aweme,@"descriptionString"))} mutableCopy];
    result=[DyyinShareParserApplyingPostMetadata(result,aweme) mutableCopy];
    NSArray *items=DyyinShareParserMediaItems(result);
    if (items.count) {
        if (!source.length) result[@"source"]=[@"daily:" stringByAppendingString:DyyinShareModelText(items.firstObject[@"imageURL"])];
        return result;
    }
    id video=DyyinShareModelValue(aweme,@"video");
    NSString *url=DyyinShareModelFirstURL(video,@[@"playURL.originURLList",@"playURL.urlList",@"playURL.URLList",
        @"h264URL.originURLList",@"h264URL.urlList",@"playAddr.urlList",@"play_addr.url_list",
        @"getHighestQualityURL.originURLList",@"getHighestQualityURL.urlList",@"getHighestQualityURL"]);
    NSString *audio=DyyinShareModelFirstURL(video,@[@"preloadedAudioBSModel.urlList",@"preloadedAudioBSModel.playAddr.originURLList",
        @"preloadedAudioBSModel.playAddr.urlList",@"preloadedAudioBSModel.playURLList"]);
    if (!url.length || !audio.length) {
        id dash=DyyinShareModelPick(video,@[@"dashDicVideoModel",@"dashJsonVideoModel",@"dashVideoModel"]);
        if ([dash isKindOfClass:NSString.class] && [dash length]<=2*1024*1024)
            dash=[NSJSONSerialization JSONObjectWithData:[dash dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        if ([dash isKindOfClass:NSDictionary.class]) {
            NSArray *streams=DyyinShareModelValue(dash,@"dynamic_video_list");
            double best=-1;
            BOOL selectVideo=!url.length;
            if (selectVideo && [streams isKindOfClass:NSArray.class]) for (id stream in streams) {
                NSString *candidate=DyyinShareModelFirstURL(stream,@[@"main_url",@"backup_url_1",@"backup_url",@"url"]);
                double bitrate=[DyyinShareModelValue(stream,@"bitrate") doubleValue];
                if (candidate.length && bitrate>best) { best=bitrate; url=candidate; }
            }
            if (!audio.length) audio=DyyinShareModelFirstURL(dash,@[@"dynamic_audio_list.0.main_url",@"dynamic_audio_list.0.backup_url_1"]);
        }
        if (!url.length) url=DyyinShareModelFirstURL(video,@[@"preloadedBSModel.playAddr.originURLList",
            @"preloadedBSModel.playAddr.urlList",@"preloadedBSModel.playURLList",@"preloadedBSModel.preloadedUrl",
            @"playBSModel.playAddr.urlList",@"playBSModel.playURLList"]);
    }
    if (!url.length) return [result copy];
    if (!source.length) result[@"source"]=[@"daily:" stringByAppendingString:url];
    result[@"mediaItems"]=@[@{@"kind":@"video",@"imageURL":@"",@"videoURL":url,@"audioURL":audio ?: @"",
        @"index":@0,@"label":@"日常作品",@"size":@""}];
    return result;
}
