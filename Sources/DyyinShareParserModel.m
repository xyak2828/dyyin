// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinShareParserModel.h"
#import "DyyinShareCityCodes.h"
#import <math.h>

static NSDictionary *DyyinShareModelUnwrap(id json);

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

static NSString *DyyinShareNormKey(NSString *key) {
    NSMutableString *norm=[NSMutableString new];
    NSString *lower=[key lowercaseString];
    for (NSUInteger i=0;i<lower.length;i++) {
        unichar c=[lower characterAtIndex:i];
        if (c=='_' || c=='-' || c==' ' || c=='.') continue;
        [norm appendFormat:@"%C",c];
    }
    return norm;
}
static id DyyinShareModelValueCI(id object, NSString *path) {
    if (!object || ![path isKindOfClass:NSString.class]) return nil;
    @try {
        id value=object;
        for (NSString *component in [path componentsSeparatedByString:@"."]) {
            if ([value isKindOfClass:NSDictionary.class]) {
                id exact=[(NSDictionary *)value objectForKey:component];
                if (exact && exact!=NSNull.null) { value=exact; continue; }
                NSString *want=DyyinShareNormKey(component); id found=nil;
                for (id key in (NSDictionary *)value) {
                    if (![key isKindOfClass:NSString.class]) continue;
                    if ([DyyinShareNormKey(key) isEqual:want]) { found=[(NSDictionary *)value objectForKey:key]; break; }
                }
                value=found;
            } else if ([value isKindOfClass:NSArray.class]) {
                NSUInteger index=component.integerValue;
                if (!component.length || index >= [(NSArray *)value count]) return nil;
                value=[(NSArray *)value objectAtIndex:index];
            } else return nil;
            if (!value || value==NSNull.null) return nil;
        }
        return value;
    } @catch (NSException *exception) { (void)exception; return nil; }
}
static id DyyinShareModelPick(id object, NSArray<NSString *> *paths) {
    for (NSString *path in paths) {
        id value=DyyinShareModelValue(object,path) ?: DyyinShareModelValueCI(object,path);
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
        return DyyinShareModelURL(DyyinShareModelPick(value,@[@"url_list.0",@"url_list",@"urlList.0",@"urlList",@"image_url",@"imageUrl",@"url",@"uri",@"src",@"href",@"link",@"origin_url",@"originUrl",@"download_url",@"downloadUrl",@"play_url",@"playUrl",@"video_url",@"videoUrl",@"file_url",@"media_url",@"direct_url"]));
    return @"";
}

static NSString *DyyinShareModelFirstURL(id object, NSArray<NSString *> *paths) {
    for (NSString *path in paths) {
        NSString *url=DyyinShareModelURL(DyyinShareModelValue(object,path) ?: DyyinShareModelValueCI(object,path));
        if (url.length) return url;
    }
    return @"";
}


#pragma mark - Generic custom parser adaptation (any API shape)

// Extract http(s) links embedded in plain text / HTML / escaped JSON strings.
static NSArray<NSString *> *DyyinShareExtractURLs(NSString *text) {
    NSMutableArray<NSString *> *urls=[NSMutableArray new];
    if (![text isKindOfClass:NSString.class] || !text.length) return urls;
    NSString *clean=[[text stringByReplacingOccurrencesOfString:@"\\/" withString:@"/"]
        stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
    NSRegularExpression *regex=[NSRegularExpression regularExpressionWithPattern:@"https?://[^\\s\"'<>\\\\]+"
        options:NSRegularExpressionCaseInsensitive error:nil];
    for (NSTextCheckingResult *match in [regex matchesInString:clean options:0 range:NSMakeRange(0,clean.length)]) {
        NSString *url=[clean substringWithRange:match.range];
        while (url.length && [@[@".",@",",@";",@")",@"]",@"}",@">"] containsObject:[url substringFromIndex:url.length-1]])
            url=[url substringToIndex:url.length-1];
        url=DyyinShareModelURL(url);
        if (url.length && ![urls containsObject:url]) [urls addObject:url];
        if (urls.count>=100) break;
    }
    return urls;
}
// Douyin work/profile page links are not downloadable media.
static BOOL DyyinShareIsPageURL(NSString *value) {
    NSURLComponents *parts=[NSURLComponents componentsWithString:value ?: @""];
    NSString *host=parts.host.lowercaseString ?: @"", *path=parts.path.lowercaseString ?: @"";
    BOOL douyin=[host containsString:@"douyin.com"] || [host containsString:@"iesdouyin.com"];
    if (douyin && ([path hasPrefix:@"/video/"] || [path hasPrefix:@"/note/"] ||
                   [path hasPrefix:@"/user/"] || [path hasPrefix:@"/share/"])) return YES;
    return NO;
}
// 0 unknown, 1 video, 2 image, 3 audio
static NSInteger DyyinShareURLKind(NSString *value) {
    NSURLComponents *parts=[NSURLComponents componentsWithString:value ?: @""];
    NSString *ext=parts.URL.pathExtension.lowercaseString ?: @"";
    if ([@[@"mp4",@"mov",@"m4v",@"webm",@"mkv"] containsObject:ext]) return 1;
    if ([@[@"jpg",@"jpeg",@"png",@"webp",@"heic",@"heif",@"gif",@"avif",@"bmp"] containsObject:ext]) return 2;
    if ([@[@"mp3",@"m4a",@"aac",@"wav",@"ogg",@"flac"] containsObject:ext]) return 3;
    for (NSURLQueryItem *item in parts.queryItems) {
        if (![item.name.lowercaseString isEqual:@"mime_type"]) continue;
        NSString *mime=item.value.lowercaseString ?: @"";
        if ([mime containsString:@"video"]) return 1;
        if ([mime containsString:@"image"]) return 2;
        if ([mime containsString:@"audio"]) return 3;
    }
    return 0;
}
// Parse JSON text, JSONP callback(...), or JSON embedded in surrounding text.
static id DyyinShareParseTextJSON(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return nil;
    NSString *trimmed=[text stringByTrimmingCharactersInSet:
        [NSCharacterSet characterSetWithCharactersInString:@" \t\r\n\uFEFF"]];
    if (!trimmed.length) return nil;
    NSMutableArray<NSString *> *candidates=[NSMutableArray arrayWithObject:trimmed];
    NSRange open=[trimmed rangeOfString:@"("], close=[trimmed rangeOfString:@")" options:NSBackwardsSearch];
    if (open.location!=NSNotFound && close.location!=NSNotFound && close.location>open.location+1 &&
        open.location<64 && ![trimmed hasPrefix:@"{"] && ![trimmed hasPrefix:@"["])
        [candidates addObject:[trimmed substringWithRange:NSMakeRange(open.location+1,close.location-open.location-1)]];
    NSRange brace=[trimmed rangeOfString:@"{"], bracket=[trimmed rangeOfString:@"["];
    NSUInteger first=MIN(brace.location==NSNotFound ? trimmed.length : brace.location,
                         bracket.location==NSNotFound ? trimmed.length : bracket.location);
    NSRange lastBrace=[trimmed rangeOfString:@"}" options:NSBackwardsSearch];
    NSRange lastBracket=[trimmed rangeOfString:@"]" options:NSBackwardsSearch];
    NSUInteger last=MAX(lastBrace.location==NSNotFound ? 0 : lastBrace.location+1,
                        lastBracket.location==NSNotFound ? 0 : lastBracket.location+1);
    if (first<trimmed.length && last>first)
        [candidates addObject:[trimmed substringWithRange:NSMakeRange(first,last-first)]];
    for (NSString *candidate in candidates) {
        NSData *data=[candidate dataUsingEncoding:NSUTF8StringEncoding];
        if (!data.length || data.length>4*1024*1024) continue;
        id parsed=[NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingFragmentsAllowed error:nil];
        if ([parsed isKindOfClass:NSDictionary.class] || [parsed isKindOfClass:NSArray.class]) return parsed;
        if ([parsed isKindOfClass:NSString.class] && ![parsed isEqual:trimmed]) {
            id nested=DyyinShareParseTextJSON(parsed);
            if (nested) return nested;
        }
    }
    return nil;
}
// Plain link list -> synthetic work data.
static NSDictionary *DyyinShareSyntheticData(NSArray<NSString *> *urls) {
    NSMutableArray<NSString *> *videos=[NSMutableArray new], *images=[NSMutableArray new], *audios=[NSMutableArray new];
    for (NSString *url in urls) {
        if (DyyinShareIsPageURL(url)) continue;
        NSInteger kind=DyyinShareURLKind(url);
        if (kind==1) [videos addObject:url];
        else if (kind==2) [images addObject:url];
        else if (kind==3) [audios addObject:url];
        else if (!videos.count) [videos addObject:url]; // bare direct link: assume video
    }
    if (!videos.count && !images.count && !audios.count) return nil;
    NSMutableDictionary *data=[NSMutableDictionary new];
    if (videos.count) data[@"url"]=videos.firstObject;
    if (images.count && !videos.count) data[@"images"]=[images copy];
    else if (images.count) data[@"cover"]=images.firstObject;
    if (audios.count) data[@"music_url"]=audios.firstObject;
    return data;
}
// Deep scan unknown nesting for media links, classified by extension + key hints.
static void DyyinShareDeepCollect(id value, NSString *keyHint, NSMutableArray *found,
                                  NSUInteger depth, NSUInteger *budget) {
    if (!value || value==NSNull.null || depth>12 || *budget==0 || found.count>=200) return;
    (*budget)--;
    NSString *hint=DyyinShareNormKey(keyHint ?: @"");
    if ([value isKindOfClass:NSString.class]) {
        id parsed=DyyinShareParseTextJSON(value);
        if (parsed && parsed!=value) { DyyinShareDeepCollect(parsed,keyHint,found,depth+1,budget); return; }
        for (NSString *url in DyyinShareExtractURLs(value)) {
            if (DyyinShareIsPageURL(url)) continue;
            [found addObject:@{@"url":url,@"hint":hint}];
            if (found.count>=200) break;
        }
        return;
    }
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)value) {
            DyyinShareDeepCollect(item,keyHint,found,depth+1,budget);
            if (*budget==0 || found.count>=200) break;
        }
        return;
    }
    if (![value isKindOfClass:NSDictionary.class]) return;
    for (id key in (NSDictionary *)value) {
        if (![key isKindOfClass:NSString.class]) continue;
        NSString *norm=DyyinShareNormKey(key);
        // Never treat avatars / profile / share pages as work media.
        if ([norm containsString:@"avatar"] || [norm containsString:@"profile"] ||
            [norm containsString:@"share"] || [norm containsString:@"icon"] ||
            [norm containsString:@"logo"] || [norm containsString:@"emoji"]) continue;
        DyyinShareDeepCollect([(NSDictionary *)value objectForKey:key],
                              [hint stringByAppendingString:norm],found,depth+1,budget);
        if (*budget==0 || found.count>=200) break;
    }
}
static NSDictionary *DyyinShareDeepMedia(id json) {
    NSMutableArray *found=[NSMutableArray new];
    NSUInteger budget=6000;
    DyyinShareDeepCollect(json,@"",found,0,&budget);
    NSString *bestVideo=@"", *music=@"", *cover=@"";
    NSInteger bestScore=NSIntegerMin;
    NSMutableArray<NSString *> *images=[NSMutableArray new];
    for (NSDictionary *entry in found) {
        NSString *url=entry[@"url"], *hint=entry[@"hint"];
        NSInteger kind=DyyinShareURLKind(url);
        BOOL audioHint=[hint containsString:@"music"] || [hint containsString:@"audio"] ||
                       [hint containsString:@"bgm"] || [hint containsString:@"sound"] || [hint containsString:@"song"];
        BOOL imageHint=[hint containsString:@"image"] || [hint containsString:@"pic"] ||
                       [hint containsString:@"photo"] || [hint containsString:@"album"] || [hint containsString:@"gallery"];
        BOOL coverHint=[hint containsString:@"cover"] || [hint containsString:@"thumb"] || [hint containsString:@"poster"];
        BOOL videoHint=[hint containsString:@"video"] || [hint containsString:@"play"] ||
                       [hint containsString:@"download"] || [hint containsString:@"stream"] ||
                       [hint containsString:@"media"] || [hint containsString:@"file"] ||
                       [hint containsString:@"direct"] || [hint containsString:@"original"] ||
                       [hint containsString:@"nwm"] || [hint containsString:@"nowatermark"];
        if (kind==3 || (kind==0 && audioHint)) { if (!music.length) music=url; continue; }
        if (kind==2 || (kind==0 && (imageHint || coverHint) && !videoHint)) {
            if (coverHint) { if (!cover.length) cover=url; }
            else if (![images containsObject:url] && images.count<100) [images addObject:url];
            continue;
        }
        if (kind==1 || (kind==0 && videoHint) ||
            (kind==0 && ([hint hasSuffix:@"url"] || [hint hasSuffix:@"link"] ||
                         [hint hasSuffix:@"src"] || [hint hasSuffix:@"href"]))) {
            if (coverHint || audioHint) continue;
            NSInteger score=0;
            if ([hint containsString:@"nwm"] || [hint containsString:@"nowatermark"] ||
                [hint containsString:@"original"] || [hint containsString:@"origin"]) score+=50;
            if ([hint containsString:@"hd"] || [hint containsString:@"1080"] || [hint containsString:@"4k"]) score+=20;
            if ([hint containsString:@"download"]) score+=10;
            if ([hint containsString:@"play"]) score+=10;
            if ([hint containsString:@"watermark"] && ![hint containsString:@"nowatermark"]) score-=30;
            if ([hint containsString:@"backup"]) score-=5;
            if (score>bestScore) { bestScore=score; bestVideo=url; }
        }
    }
    NSMutableDictionary *media=[NSMutableDictionary new];
    if (bestVideo.length) media[@"video"]=bestVideo;
    if (images.count) media[@"images"]=[images copy];
    if (music.length) media[@"music"]=music;
    if (cover.length) media[@"cover"]=cover;
    else if (images.count && bestVideo.length) media[@"cover"]=images.firstObject;
    return media;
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
    return DyyinShareModelFirstURL(object,@[@"live_videourl",@"liveVideoUrl",@"live_video",@"motion_url",@"motionUrl",@"live_url",@"livePhotoUrl",@"live_photo_url",@"live_photo_video",@"animated_url",@"videoURL",@"video_url",@"videoUrl",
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
    NSSet *wanted=[NSSet setWithArray:@[@"originurllist",@"urllist",@"url",@"uri",@"src",@"href",@"link",@"originurl",
        @"imageurl",@"picurl",@"photourl",@"displayimage",@"originimage",@"image",@"downloadurl",@"playurl"]];
    for (id key in dictionary) {
        if (![key isKindOfClass:NSString.class]) continue;
        if (![wanted containsObject:DyyinShareNormKey(key)]) continue;
        DyyinShareModelCollectURLs(dictionary[key],urls,depth+1);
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

static NSString *DyyinShareModelSizeText(id value) {
    NSString *text=DyyinShareModelText(value);
    if (!text.length) return @"";
    if ([text rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location==NSNotFound) {
        double bytes=text.doubleValue;
        if (bytes>=1024.0*1024.0) return [NSString stringWithFormat:@"%.2fMB",bytes/1024.0/1024.0];
        if (bytes>=1024.0) return [NSString stringWithFormat:@"%.1fKB",bytes/1024.0];
        if (bytes>0) return [NSString stringWithFormat:@"%@B",text];
        return @"";
    }
    return text;
}
static NSDictionary *DyyinShareModelMediaEntry(id entry, NSUInteger index, NSString *forcedLive) {
    NSString *url=DyyinShareModelURL(entry);
    NSString *label=DyyinShareModelText(DyyinShareModelPick(entry,@[@"level",@"label",@"title",@"type",@"quality",@"resolution",@"name"]));
    NSString *kind=DyyinShareModelText(DyyinShareModelPick(entry,@[@"kind",@"media_type",@"mediaType",@"type"])).lowercaseString;
    NSString *live=forcedLive.length ? forcedLive : DyyinShareModelLiveURL(entry);
    NSString *image=DyyinShareModelURL(DyyinShareModelPick(entry,@[@"imageURL",@"image_url",@"pic_url",@"photo_url",@"cover",@"cover_url",@"thumbnail",@"thumb",@"origin_image",@"display_image"]));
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
        @"size":DyyinShareModelSizeText(DyyinShareModelPick(entry,@[@"size",@"file_size",@"fileSize",@"filesize"])),
        @"fps":DyyinShareModelText(DyyinShareModelPick(entry,@[@"fps",@"frame_rate",@"frameRate"])),
        @"level":DyyinShareModelText(DyyinShareModelPick(entry,@[@"level",@"quality",@"resolution",@"label"]))};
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
            id raw=DyyinShareModelValue(statistics,name) ?: DyyinShareModelValueCI(statistics,name)
                ?: DyyinShareModelValue(post,name) ?: DyyinShareModelValueCI(post,name);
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
        id raw=DyyinShareModelValue(data,path) ?: DyyinShareModelValueCI(data,path);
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
NSString *DyyinShareParserErrorMessage(id json) {
    if ([json isKindOfClass:NSString.class]) {
        id parsed=DyyinShareParseTextJSON(json);
        if (parsed) return DyyinShareParserErrorMessage(parsed);
        NSString *text=DyyinShareModelText(json);
        if (text.length && text.length<=200 && !DyyinShareExtractURLs(text).count &&
            ([text containsString:@"失败"] || [text containsString:@"错误"] ||
             [text.lowercaseString containsString:@"error"] || [text.lowercaseString containsString:@"fail"]))
            return [NSString stringWithFormat:@"解析失败：%@",text];
        return @"";
    }
    if (![json isKindOfClass:NSDictionary.class]) return @"";
    NSString *message=DyyinShareModelText(DyyinShareModelPick(json,
        @[@"msg",@"message",@"error_msg",@"errorMsg",@"error_message",@"error",@"detail",@"reason",@"tip",@"errmsg"]));
    id success=DyyinShareModelPick(json,@[@"success",@"is_success",@"ok"]);
    if (success && [success respondsToSelector:@selector(boolValue)] && ![success boolValue] &&
        !DyyinShareModelPick(json,@[@"data",@"result",@"content",@"payload"]))
        return message.length ? [NSString stringWithFormat:@"解析失败：%@",message] : @"解析失败（接口返回失败状态）";
    for (NSString *key in @[@"code",@"status_code",@"statusCode",@"errno",@"errcode",@"err_code",
                            @"error_code",@"ret",@"retcode",@"result_code",@"status",@"state"]) {
        id code=DyyinShareModelValueCI(json,key);
        if (!code || code==NSNull.null) continue;
        if ([code isKindOfClass:NSDictionary.class] || [code isKindOfClass:NSArray.class]) continue;
        NSString *value=DyyinShareModelText(code);
        NSString *lower=value.lowercaseString;
        if ([@[@"0",@"200",@"1",@"success",@"ok",@"true",@"yes",@"succeed",@"successful"] containsObject:lower]) continue;
        // A bare status word only counts as failure when it says so.
        if (([key isEqual:@"status"] || [key isEqual:@"state"]) &&
            ![lower containsString:@"error"] && ![lower containsString:@"fail"] &&
            ![lower isEqual:@"false"]) continue;
        return message.length ? [NSString stringWithFormat:@"解析失败：%@",message]
                              : [NSString stringWithFormat:@"解析失败（接口返回 %@）",value];
    }
    return @"";
}
// Descend through wrapper keys (data/result/content/...) merging each level,
// so author/title kept at an outer level survive a nested media object.
// String wrappers may hold JSON text or a bare link; arrays may be media lists.
static NSDictionary *DyyinShareModelUnwrap(id json) {
    id current=json;
    if ([current isKindOfClass:NSString.class]) {
        id parsed=DyyinShareParseTextJSON(current);
        if (parsed) current=parsed;
        else return DyyinShareSyntheticData(DyyinShareExtractURLs(current));
    }
    NSMutableDictionary *merged=[NSMutableDictionary new];
    for (NSUInteger depth=0;depth<8;depth++) {
        if ([current isKindOfClass:NSString.class]) {
            id parsed=DyyinShareParseTextJSON(current);
            if (parsed) { current=parsed; continue; }
            NSDictionary *synthetic=DyyinShareSyntheticData(DyyinShareExtractURLs(current));
            if (synthetic) [merged addEntriesFromDictionary:synthetic];
            break;
        }
        if ([current isKindOfClass:NSArray.class]) {
            NSArray *array=current;
            if (!array.count) break;
            BOOL allText=YES, allMedia=YES;
            for (id item in array) {
                if (![item isKindOfClass:NSString.class]) allText=NO;
                if ([item isKindOfClass:NSDictionary.class]) {
                    if (DyyinShareModelPick(item,@[@"title",@"desc",@"author",@"nickname",@"caption"]))
                        allMedia=NO;
                } else if (![item isKindOfClass:NSString.class]) allMedia=NO;
            }
            if (allText) {
                NSMutableArray<NSString *> *urls=[NSMutableArray new];
                for (id item in array) [urls addObjectsFromArray:DyyinShareExtractURLs(item)];
                NSDictionary *synthetic=DyyinShareSyntheticData(urls);
                if (synthetic) [merged addEntriesFromDictionary:synthetic];
                break;
            }
            if (allMedia && array.count>1) {
                BOOL qualityLike=NO;
                for (id item in array)
                    if ([item isKindOfClass:NSDictionary.class] &&
                        DyyinShareModelPick(item,@[@"quality",@"level",@"resolution",@"bitrate",@"height"]))
                        qualityLike=YES;
                merged[qualityLike ? @"video_list" : @"images"]=array;
                break;
            }
            current=[array firstObject];
            continue;
        }
        if (![current isKindOfClass:NSDictionary.class]) break;
        NSDictionary *dict=current;
        id nested=nil; NSString *nestedKey=nil;
        for (NSString *key in @[@"data",@"result",@"content",@"payload",@"aweme_detail",@"awemeDetail",
                                @"aweme",@"detail",@"video_info",@"videoInfo",@"item",@"post",@"work",
                                @"info",@"response",@"return_data",@"returnData",@"media_info"]) {
            id candidate=DyyinShareModelValueCI(dict,key);
            if ([candidate isKindOfClass:NSDictionary.class] ||
                [candidate isKindOfClass:NSArray.class] ||
                ([candidate isKindOfClass:NSString.class] && [candidate length])) {
                // Only descend when the wrapper plausibly holds the work itself:
                // a sibling media/title field means this level already is the work.
                BOOL selfContained=DyyinShareModelPick(dict,@[@"video_url",@"play_url",@"download_url",
                    @"images",@"image_list",@"video_list",@"title",@"desc",@"author",@"nickname"])!=nil;
                if (selfContained && ![key isEqual:@"data"] && ![key isEqual:@"result"]) continue;
                nested=candidate; nestedKey=key; break;
            }
        }
        for (id key in dict) {
            if ([key isKindOfClass:NSString.class] &&
                [DyyinShareNormKey(key) isEqual:DyyinShareNormKey(nestedKey ?: @"")]) continue;
            merged[key]=dict[key];
        }
        if (!nested) break;
        current=nested;
    }
    return merged.count ? [merged copy] : nil;
}
NSDictionary *DyyinShareParserMappedResult(id json, NSString *sourceURL) {
    if ([json isKindOfClass:NSDictionary.class] && [json[@"__dyyin_share_parser_v2"] boolValue] && [json[@"source"] isEqual:sourceURL]) {
        NSMutableDictionary *cached=[json mutableCopy];
        cached[@"mediaItems"]=DyyinShareParserMediaItems(json);
        return [cached copy];
    }
    if (DyyinShareParserErrorMessage(json).length) return nil;
    NSDictionary *data=DyyinShareModelUnwrap(json);
    if (!data || !sourceURL.length) return nil;
    NSString *name=DyyinShareModelText(DyyinShareModelPick(data,@[@"author.nickname",@"author.name",@"user.nickname",@"user.name",
        @"owner.nickname",@"owner.name",@"creator.nickname",@"creator.name",@"author_name",@"authorname",@"nickname",
        @"user_name",@"username",@"uploader",@"author"]));
    if ([name hasPrefix:@"http"]) name=@"";
    NSArray *avatarURLs=DyyinShareAvatarCandidates(data,@[@"author.avatar_larger",@"author.avatar300",@"author.avatar_medium",@"author.avatar_thumb",@"author.avatar",
        @"user.avatar_larger",@"user.avatar_medium",@"user.avatar_thumb",@"user.avatar",@"owner.avatar",@"creator.avatar",
        @"avatar",@"avatar_url",@"author_avatar_url",@"author_avatar",@"profile_pic",@"head_url",@"avatar_larger",@"avatar_medium",@"avatar_thumb"]);
    NSArray *originalAvatars=DyyinShareAvatarCandidates(data,@[@"author.avatar_larger",@"author.avatar_medium",@"author.avatar_thumb",@"author.avatar",
        @"user.avatar_larger",@"user.avatar",@"avatar",@"avatar_url",@"author_avatar_url",@"author_avatar",@"profile_pic",@"head_url"]);
    NSString *avatar=avatarURLs.firstObject ?: @"";
    NSString *bio=DyyinShareModelText(DyyinShareModelPick(data,@[@"author.signature",@"author.bio",@"author.desc",@"user.signature",@"author_desc",@"signature",@"bio"]));
    NSMutableArray<NSString *> *images=[NSMutableArray new];
    for (NSString *path in @[@"images",@"image_list",@"imageList",@"image_urls",@"imageUrls",@"photo_urls",@"photoUrls",@"photos",@"photo_list",
                             @"pics",@"pic_list",@"img_list",@"imgs",@"pictures",@"picture_list",@"album_images",@"albumImages",@"album",@"gallery",@"image"]) {
        DyyinShareModelCollectURLs(DyyinShareModelValueCI(data,path),images,0);
        if (images.count>=100) break;
    }
    id rawURL=DyyinShareModelPick(data,@[@"url",@"link",@"href",@"src",@"media_url",@"file_url",@"direct_url",@"resource_url"]);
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
    NSString *video=DyyinShareModelURL(DyyinShareModelPick(data,@[@"video.play_addr",@"video.download_addr",@"video.playAddr",@"video.url",@"video.src",
        @"nwm_url",@"no_watermark_url",@"nowatermark_url",@"url_nwm",@"original_url",@"hd_url",@"video_url",@"videoUrl",
        @"download_url",@"downloadURL",@"play_url",@"playUrl",@"media_url",@"file_url",@"direct_url",@"resource_url",
        @"video_link",@"videoLink",@"wm_url",@"watermark_url"]));
    if (DyyinShareIsPageURL(video)) video=@"";
    NSString *cover=DyyinShareModelURL(DyyinShareModelPick(data,@[@"cover",@"cover_url",@"coverUrl",@"thumbnail",@"thumb",@"poster",
        @"video_cover",@"origin_cover",@"dynamic_cover",@"video.cover",@"video.cover_url",@"video.thumbnail"]));
    // Quality lists under any common key; entries may use any alias set.
    NSMutableArray *qualities=[NSMutableArray new];
    NSDictionary *bestQuality=nil; double bestQualityScore=-1;
    NSArray *qualityList=nil;
    for (NSString *key in @[@"video_list",@"videoList",@"qualities",@"quality_list",@"qualityList",@"streams",
                            @"bitrate_list",@"play_list",@"download_list",@"video_urls",@"videoUrls",
                            @"formats",@"medias",@"media_list",@"urls"]) {
        id candidate=DyyinShareModelValueCI(data,key);
        if ([candidate isKindOfClass:NSArray.class] && [candidate count]) { qualityList=candidate; break; }
    }
    if (qualityList) for (id raw in qualityList) {
        if (qualities.count>=32) break;
        NSString *qURL=@"";
        NSDictionary *entry=[raw isKindOfClass:NSDictionary.class] ? raw : nil;
        if (entry) qURL=DyyinShareModelURL(DyyinShareModelPick(entry,@[@"url",@"play_url",@"video_url",@"download_url",
            @"nwm_url",@"original_url",@"hd_url",@"src",@"link",@"href",@"file_url",@"media_url"]));
        else qURL=DyyinShareModelURL(raw);
        if (!qURL.length || DyyinShareIsPageURL(qURL)) continue;
        if (entry && DyyinShareURLKind(qURL)==2) continue; // image entry, not a quality
        BOOL original=entry && ([DyyinShareModelPick(entry,@[@"original",@"is_original",@"isOriginal"]) boolValue] ||
            DyyinShareModelPick(entry,@[@"nwm_url",@"no_watermark_url"])!=nil);
        double height=[DyyinShareModelText(DyyinShareModelPick(entry,@[@"height",@"video_height"])) doubleValue];
        double bitrate=[DyyinShareModelText(DyyinShareModelPick(entry,@[@"bitrate",@"bit_rate",@"br"])) doubleValue];
        NSString *resText=DyyinShareModelText(DyyinShareModelPick(entry,@[@"resolution",@"label",@"quality",@"level",@"name"]));
        if (!height) { // "1080x1920" / "1080P" style labels
            NSRegularExpression *rx=[NSRegularExpression regularExpressionWithPattern:@"(\\d{3,4})\\s*[xX×]\\s*(\\d{3,4})|(\\d{3,4})\\s*[pP]"
                options:0 error:nil];
            NSTextCheckingResult *m=[rx firstMatchInString:resText options:0 range:NSMakeRange(0,resText.length)];
            if (m) for (NSUInteger g=1;g<m.numberOfRanges;g++)
                if ([m rangeAtIndex:g].location!=NSNotFound)
                    height=MAX(height,[resText substringWithRange:[m rangeAtIndex:g]].doubleValue);
        }
        NSDictionary *quality=@{@"quality":DyyinShareModelText(DyyinShareModelPick(entry,@[@"quality",@"name"])),
            @"label":DyyinShareModelText(DyyinShareModelPick(entry,@[@"label",@"name",@"title"])),
            @"level":DyyinShareModelText(DyyinShareModelPick(entry,@[@"level",@"quality",@"definition",@"clarity"])),
            @"resolution":DyyinShareModelText(DyyinShareModelPick(entry,@[@"resolution",@"size_text"])),
            @"fps":DyyinShareModelText(DyyinShareModelPick(entry,@[@"fps",@"frame_rate",@"frameRate"])),
            @"size":DyyinShareModelSizeText(DyyinShareModelPick(entry,@[@"size",@"file_size",@"fileSize",@"filesize"])),
            @"url":qURL,
            @"backupURL":DyyinShareModelURL(DyyinShareModelPick(entry,@[@"backup_url",@"backupUrl",@"backup"])),
            @"original":@(original),@"height":@(height),@"bitrate":@(bitrate),
            @"width":@([DyyinShareModelText(DyyinShareModelPick(entry,@[@"width",@"video_width"])) doubleValue])};
        [qualities addObject:quality];
        double score=(original ? 1e12 : 0)+height*1e6+bitrate;
        if (!bestQuality || score>bestQualityScore) { bestQuality=quality; bestQualityScore=score; }
    }
    // Only let a quality list override the main video when it is the original
    // or no main video was found; image galleries keep their images.
    if (bestQuality && !images.count && (!video.length || [bestQuality[@"original"] boolValue]))
        video=bestQuality[@"url"];
    if (!video.length && !images.count) {
        video=DyyinShareModelURL(rawURL);
        if (DyyinShareIsPageURL(video)) video=@"";
    }
    NSString *music=DyyinShareModelURL(DyyinShareModelPick(data,@[@"music.play_url",@"music.playUrl",@"music.download_url",@"music.url",@"music.src",
        @"music_url",@"audio_url",@"bgm_url",@"mp3_url",@"song_url",@"audio.url",@"bgm.url"]));
    id playAvailable=DyyinShareModelValueCI(data,@"play_count_available");
    BOOL playCountAvailable=playAvailable==nil || [playAvailable boolValue];
    NSString *fuzzy=playCountAvailable ? DyyinShareModelText(DyyinShareModelPick(data,@[@"play_count_fuzzy",@"playCountFuzzy",@"statistics.play_count_fuzzy",@"statistics.play_count",@"play_count",@"playCount",@"view_count",@"viewCount",@"views",@"watched_count"])) : @"";
    NSString *exact=playCountAvailable ? DyyinShareModelText(DyyinShareModelPick(data,@[@"play_count_exact",@"playCountExact",@"statistics.play_count_exact",@"play_count",@"playCount",@"view_count",@"viewCount",@"views"])) : @"";
    // Unknown nesting fallback: deep-scan the whole response for media links.
    if ((!video.length && !images.count) || !music.length || !cover.length) {
        NSDictionary *deep=DyyinShareDeepMedia(json);
        if (!video.length && !images.count && [deep[@"video"] length]) video=deep[@"video"];
        if (!video.length && !images.count && [deep[@"images"] count])
            [images addObjectsFromArray:deep[@"images"]];
        if (!music.length && [deep[@"music"] length]) music=deep[@"music"];
        if (!cover.length && [deep[@"cover"] length]) cover=deep[@"cover"];
    }
    NSString *durationText=@"";
    double durationMs=[DyyinShareModelText(DyyinShareModelPick(data,@[@"duration",@"duration_ms",@"durationMs",@"video_duration",@"video.duration",@"length_seconds"])) doubleValue];
    if (durationMs>0) { long long seconds=(long long)llround(durationMs>10000 ? durationMs/1000.0 : durationMs);
        durationText=[NSString stringWithFormat:@"%lld:%02lld",seconds/60,seconds%60]; }
    NSMutableArray *levelParts=[NSMutableArray new];
    NSString *size=DyyinShareModelSizeText(DyyinShareModelPick(data,@[@"size",@"video.size",@"file_size",@"fileSize",@"filesize",@"file_size_text",@"LEVEL.size"]));
    if (!size.length && bestQuality) size=bestQuality[@"size"];
    NSString *fps=DyyinShareModelText(DyyinShareModelPick(data,@[@"fps",@"frame_rate",@"frameRate",@"video.fps",@"video.frame_rate",@"LEVEL.fps"]));
    if (!fps.length && bestQuality) fps=bestQuality[@"fps"];
    if (size.length) [levelParts addObject:[NSString stringWithFormat:@"文件大小 %@",size]];
    if (fps.length) [levelParts addObject:[fps.lowercaseString containsString:@"fps"] ? fps : [NSString stringWithFormat:@"%@ fps",fps]];
    NSString *level=DyyinShareModelLevel(DyyinShareModelPick(data,@[@"LEVEL",@"level",@"quality",@"resolution",@"definition",@"clarity",@"video.level",@"video.quality"]));
    if (!level.length && bestQuality) level=DyyinShareModelText(bestQuality[@"level"]);
    if (!level.length) level=[levelParts componentsJoinedByString:@" · "];
    NSMutableArray *mediaItems=[NSMutableArray new];
    NSArray *serviceItems=nil;
    for (NSString *key in @[@"images",@"image_list",@"imageList",@"photos",@"photo_list",@"pics",@"pic_list",
                            @"img_list",@"imgs",@"pictures",@"picture_list",@"album_images",@"album",@"gallery"]) {
        id candidate=DyyinShareModelValueCI(data,key);
        if ([candidate isKindOfClass:NSArray.class] && [candidate count]) { serviceItems=candidate; break; }
    }
    NSArray *liveItems=@[];
    for (NSString *key in @[@"live_items",@"live_list",@"live_photos",@"livePhotos",@"motion_list"]) {
        id candidate=DyyinShareModelValueCI(data,key);
        if ([candidate isKindOfClass:NSArray.class] && [candidate count]) { liveItems=candidate; break; }
    }
    if (serviceItems) for (NSUInteger i=0;i<serviceItems.count;i++) {
        if (mediaItems.count>=100) break;
        NSString *forcedLive=i<liveItems.count ? DyyinShareModelLiveURL(liveItems[i]) : @"";
        if (!forcedLive.length && i<liveItems.count) forcedLive=DyyinShareModelURL(liveItems[i]);
        NSDictionary *entry=DyyinShareModelMediaEntry(serviceItems[i],mediaItems.count,forcedLive);
        if (entry) [mediaItems addObject:entry];
    }
    if (!mediaItems.count && liveItems.count) for (id raw in liveItems) {
        if (mediaItems.count>=100) break;
        NSDictionary *entry=DyyinShareModelMediaEntry(raw,mediaItems.count,DyyinShareModelLiveURL(raw));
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
    if (!mediaItems.count && video.length) [mediaItems addObject:@{@"kind":@"video",@"imageURL":cover ?: @"",@"videoURL":video,@"index":@0,@"label":@"视频作品",@"size":size,@"fps":fps,@"level":level}];
    NSDictionary *result=@{
        @"__dyyin_share_parser_v2":@YES,@"source":sourceURL,@"author":name,@"avatar":avatar,@"avatarURLs":avatarURLs,@"avatarOriginalURLs":originalAvatars,@"bio":bio,
        @"video":video,@"images":[images copy],@"music":music,@"mediaItems":[mediaItems copy],
        @"authorDisplayID":DyyinShareModelText(DyyinShareModelPick(data,@[@"author.unique_id",@"author.uniqueID",@"author.short_id",@"user.unique_id",@"unique_id",@"douyin_id"])),
        @"authorUID":DyyinShareModelText(DyyinShareModelPick(data,@[@"author.uid",@"author.userID",@"author.id",@"user.uid",@"author_uid",@"uid"])),
        @"authorSecUID":DyyinShareModelText(DyyinShareModelPick(data,@[@"author.sec_uid",@"author.secUserID",@"user.sec_uid",@"sec_uid",@"secUid"])),
        @"authorID":DyyinShareModelText(DyyinShareModelPick(data,@[@"author_id",@"authorId",@"aweme_author_id"])),
        @"workID":DyyinShareModelText(DyyinShareModelPick(data,@[@"aweme_id",@"awemeId",@"item_id",@"itemID",@"video_id",@"videoId",@"work_id",@"post_id",@"note_id",@"id"])),
        @"musicName":DyyinShareModelText(DyyinShareModelPick(data,@[@"music.title",@"music.name",@"music_name",@"musicName",@"bgm_name",@"song_name",@"audio_name"])),
        @"caption":DyyinShareModelText(DyyinShareModelPick(data,@[@"desc",@"description",@"caption",@"aweme_desc",@"title",@"video_title",@"share_title",@"content",@"text"])),
        @"views":fuzzy,@"viewsExact":exact,
        @"date":DyyinShareModelDate(DyyinShareModelPick(data,@[@"create_time",@"createTime",@"created_at",@"publish_time",@"publishTime",@"published_at",@"upload_time",@"publish_time_text",@"timestamp",@"date"])),
        @"ip":DyyinShareModelText(DyyinShareModelPick(data,@[@"ip_location",@"ipAttribution",@"ip_attribution",@"ipLocation",@"publish_ip",@"location",@"region",@"ip"])),
        @"level":level,@"size":size,@"fps":fps,@"cover":cover,@"duration":durationText,
        @"qualities":[qualities copy],@"videoBackup":DyyinShareModelURL(DyyinShareModelPick(data,@[@"backup_url",@"backupUrl",@"backup_urls.0",@"backupUrls.0"])),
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
