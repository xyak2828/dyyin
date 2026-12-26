// 查主播粉丝团（1.0 成员金额行修复）：按原理文件——数字uid + live.douyin.com club_user_list web参数。
// web 通道必须登录态 + a_bogus 签名（裸请求回 20003），统一走 DyyinFansWebClientV103 签名通道。
#import "DyyinAnchorClub.h"
#import "DyyinFansService.h"
#import "DyyinFansWeb.h"
#import "DyyinLiveAnalysisNative.h"
#import "DyyinFansRowCell.h"
#import "DyyinFansPresentationModel.h"
#import "DyyinFansLibrary.h"
#import "DyyinCore.h"
#import <objc/message.h>
#include <math.h>
#include <mach-o/dyld.h>
#include <dlfcn.h>
#include <string.h>


// 自证：本版构建标识 + 进程内含 dyyin 的 image 路径（只报路径）。
// 真机曾出现设置页新版、粉丝团旧版，疑似 IPA 内嵌旧副本与 deb 新版同时注入；
// 列出所有 dyyin image 即可一眼看出有几份、在哪。cookie3 起粉丝团链路类名已改 V102 唯一名绕影子。
static NSString *ACBuildProof(void){
    NSMutableArray *paths=[NSMutableArray new];
    uint32_t n=_dyld_image_count();
    for(uint32_t i=0;i<n;i++){
        const char *name=_dyld_get_image_name(i);
        if(name&&strcasestr(name,"dyyin"))[paths addObject:[NSString stringWithUTF8String:name]];
    }
    Dl_info info; NSString *selfPath=@"未知";
    if(dladdr((const void *)ACBuildProof,&info)&&info.dli_fname)selfPath=[NSString stringWithUTF8String:info.dli_fname];
    return [NSString stringWithFormat:@"构建标识: %@ cookie15-20261225 本版image:%@ 进程内dyyin image共%lu份:%@",
        DyyinVersionV103,selfPath,(unsigned long)paths.count,
        paths.count?[paths componentsJoinedByString:@" | "]:@"无"];
}
static NSString *ACStr(id v){ if([v isKindOfClass:NSString.class])return v; if([v isKindOfClass:NSNumber.class])return [v stringValue]; return @""; }
static id ACFirst(NSDictionary *d, NSArray *keys){ if(![d isKindOfClass:NSDictionary.class])return nil; for(NSString *k in keys){ id v=d[k]; if(v&&v!=NSNull.null)return v; } return nil; }
static NSNumber *ACNum(id v){ if([v isKindOfClass:NSNumber.class])return v; if([v isKindOfClass:NSString.class]&&[v length])return @([v longLongValue]); return nil; }
static NSString *ACFmt(NSNumber *n){ if(!n)return @"—"; NSNumberFormatter *f=[NSNumberFormatter new]; f.numberStyle=NSNumberFormatterDecimalStyle; return [f stringFromNumber:n]?:n.stringValue; }
// 亲密度数值解析：数字/数字串/带千分位/带万字串都认；解析不出回 nil 不编造。
static BOOL ACMaskedValue(NSString *v);
static NSNumber *ACIntimacyNum(id v){
    if([v isKindOfClass:NSNumber.class])return v;
    if(![v isKindOfClass:NSString.class])return nil;
    NSString *t=[[v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        stringByReplacingOccurrencesOfString:@"," withString:@""];
    if(!t.length||ACMaskedValue(t))return nil;
    double mult=1;
    if([t hasSuffix:@"万"]){ mult=10000; t=[t substringToIndex:t.length-1]; }
    NSScanner *sc=[NSScanner scannerWithString:t]; double d=0;
    if(![sc scanDouble:&d]||!sc.isAtEnd||d<0)return nil;
    return @(llround(d*mult));
}
// 亲密度信息：user_fansclub_info 的 intimacy/intimacy_str/increased_intimacy_today/
// temporary_intimacy/next_level_intimacy；接口没给就不带 intimacyKnown，行内不显示。
static NSDictionary *ACIntimacyInfo(NSDictionary *club){
    if(![club isKindOfClass:NSDictionary.class])return @{};
    NSNumber *val=ACIntimacyNum(ACFirst(club,@[@"intimacy",@"intimacy_value",@"intimacy_count",@"fansclub_intimacy"]));
    if(!val)val=ACIntimacyNum(club[@"intimacy_str"]);
    NSNumber *today=ACIntimacyNum(ACFirst(club,@[@"increased_intimacy_today",@"intimacy_today",@"today_intimacy",@"today_increased_intimacy"]));
    NSNumber *temp=ACIntimacyNum(ACFirst(club,@[@"temporary_intimacy",@"temp_intimacy"]));
    NSNumber *next=ACIntimacyNum(ACFirst(club,@[@"next_level_intimacy",@"next_intimacy"]));
    if(!val&&!today)return @{};
    NSMutableDictionary *info=[NSMutableDictionary new];
    if(val)info[@"intimacy"]=val;
    if(today)info[@"intimacyToday"]=today;
    if(temp)info[@"intimacyTemp"]=temp;
    if(next)info[@"intimacyNext"]=next;
    info[@"intimacyKnown"]=@YES;
    return info;
}

// 诊断公开字段描述：theme/badge 等公开字段记内容定性；敏感键（登录/签名类）一律跳过不记值。
static NSString *ACDescribePublicValue(id v,int depth){
    if(!v||v==NSNull.null)return @"(无)";
    if([v isKindOfClass:NSString.class]){
        NSString *t=v;
        return t.length>180?[t substringToIndex:180]:t;
    }
    if([v isKindOfClass:NSNumber.class])return [v stringValue];
    if(depth>2){
        if([v isKindOfClass:NSArray.class])return [NSString stringWithFormat:@"[数组%lu条]",(unsigned long)[v count]];
        if([v isKindOfClass:NSDictionary.class])return [NSString stringWithFormat:@"{字典%lu键}",(unsigned long)[v count]];
        return NSStringFromClass([v class]);
    }
    if([v isKindOfClass:NSArray.class]){
        NSMutableArray *parts=[NSMutableArray new];
        for(id e in v){ if(parts.count>=3)break; [parts addObject:ACDescribePublicValue(e,depth+1)]; }
        return [NSString stringWithFormat:@"[%@%@]",[parts componentsJoinedByString:@","],
            [v count]>3?[NSString stringWithFormat:@"…共%lu条",(unsigned long)[v count]]:@""];
    }
    if([v isKindOfClass:NSDictionary.class]){
        NSMutableArray *parts=[NSMutableArray new];
        NSMutableArray *stringKeys=[NSMutableArray new];
        for(id k in [v allKeys])if([k isKindOfClass:NSString.class])[stringKeys addObject:k];
        for(NSString *k in [stringKeys sortedArrayUsingSelector:@selector(compare:)]){
            NSString *lower=k.lowercaseString;
            BOOL sensitive=NO;
            for(NSString *mark in @[@"token",@"cookie",@"sign",@"auth",@"session",@"password",@"secret"])
                if([lower containsString:mark]&&![lower isEqual:@"is_sign_up_guard"])sensitive=YES;
            if(sensitive)continue;
            [parts addObject:[NSString stringWithFormat:@"%@=%@",k,ACDescribePublicValue(v[k],depth+1)]];
            if(parts.count>=14)break;
        }
        NSString *joined=[parts componentsJoinedByString:@";"];
        return [NSString stringWithFormat:@"{%@}",joined.length>420?[joined substringToIndex:420]:joined];
    }
    return NSStringFromClass([v class]);
}
// 成员灯牌徽章提取：badge_image_list(_v2) + user_fansclub_info.badge 等，接口图只作红色判断证据/本地图不可用时兜底，行内显示本地橙胶囊优先。
// 人气榜红色粉丝团：uri 含明确红色/人气榜词段判红，普通橙胶囊 uri 判普通，灰图不参与判断，
// 拿不准标 unknown 待主色分析，不猜。
static void ACAddClubBadgeCandidate(NSMutableArray *cands, NSString *url, NSString *uri, NSString *alt, BOOL explicitClub, NSInteger orderBonus){
    if(![url hasPrefix:@"http"])return;
    NSString *probe=[NSString stringWithFormat:@"%@ %@ %@",uri?:@"",url,alt?:@""];
    NSString *lower=probe.lowercaseString;
    if([lower containsString:@"star_guard"]||[lower containsString:@"subscribe"]||[lower containsString:@"user_grade"])return;
    BOOL isClub=explicitClub||[lower containsString:@"fansclub"]||[lower containsString:@"fans_club"];
    if(!isClub)return;
    NSString *basis=nil;
    BOOL red=DyyinFansClubRedEvidenceText(probe,&basis);
    // 淡色/熄灭变体：lightdown/gray/grey/dark/unlit 不是点亮彩色版，已点亮选它会变浅黄/淡色。
    BOOL dim=[lower containsString:@"lightdown"]||[lower containsString:@"light_down"]
        ||[lower containsString:@"gray"]||[lower containsString:@"grey"]
        ||[lower containsString:@"dark"]||[lower containsString:@"unlit"];
    BOOL advanced=[lower containsString:@"advanced"];
    NSInteger score=orderBonus+(red?100:0)+(dim?-100:(advanced?60:50));
    [cands addObject:@{@"url":url,@"uri":uri.length?uri:url,@"probe":probe,@"score":@(score),
                       @"red":@(red),@"gray":@(dim),@"dim":@(dim),@"advanced":@(advanced),@"basis":basis?:@""}];
}
static void ACCollectClubBadgeValue(NSMutableArray *cands, id v, BOOL explicitClub, NSInteger orderBonus, int depth){
    if(depth>3||!v||v==NSNull.null)return;
    if([v isKindOfClass:NSString.class]){ ACAddClubBadgeCandidate(cands,v,v,@"",explicitClub,orderBonus); return; }
    if([v isKindOfClass:NSArray.class]){ for(id e in v)ACCollectClubBadgeValue(cands,e,explicitClub,orderBonus,depth+1); return; }
    if(![v isKindOfClass:NSDictionary.class])return;
    NSDictionary *d=v;
    NSString *uri=ACStr(ACFirst(d,@[@"uri",@"image_uri",@"icon_uri"]));
    NSString *url=nil;
    id urls=ACFirst(d,@[@"url_list",@"urlList",@"URLListArray"]);
    if([urls isKindOfClass:NSArray.class])for(id u in urls)if([ACStr(u) hasPrefix:@"http"]){ url=ACStr(u); break; }
    if(!url)for(NSString *k in @[@"url",@"image_url",@"icon_url",@"icon"])if([ACStr(d[k]) hasPrefix:@"http"]){ url=ACStr(d[k]); break; }
    NSDictionary *content=[d[@"content"] isKindOfClass:NSDictionary.class]?d[@"content"]:nil;
    NSString *alt=ACStr(ACFirst(content,@[@"alternative_text",@"alternativeText",@"name",@"text"]));
    if(url)ACAddClubBadgeCandidate(cands,url,uri,alt,explicitClub,orderBonus);
    // 嵌套徽章字典（badge.image / badge.icon 等）继续找
    for(NSString *k in @[@"image",@"icon",@"badge_image",@"badgeImage",@"medal"])
        if(d[k]&&d[k]!=v)ACCollectClubBadgeValue(cands,d[k],explicitClub,orderBonus-1,depth+1);
}
static NSDictionary *ACClubBadgeInfo(NSDictionary *row, NSDictionary *user, NSDictionary *club){
    NSMutableArray *cands=[NSMutableArray new];
    if([user isKindOfClass:NSDictionary.class]){
        NSInteger bonus=30;
        for(NSString *listKey in @[@"badge_image_list_v2",@"badge_image_list",@"media_badge_image_list"]){
            id list=user[listKey];
            if([list isKindOfClass:NSArray.class])for(id badge in list)
                ACCollectClubBadgeValue(cands,badge,NO,bonus,0);
            bonus-=5;
        }
    }
    // user_fansclub_info.badge / fans_club.data.badge 是明确粉丝团徽章字段
    if([club isKindOfClass:NSDictionary.class]){
        ACCollectClubBadgeValue(cands,club[@"badge"],YES,20,0);
        ACCollectClubBadgeValue(cands,club[@"badge_image"],YES,18,0);
        ACCollectClubBadgeValue(cands,club[@"medal_image"],YES,16,0);
    }
    if([row isKindOfClass:NSDictionary.class]){
        NSDictionary *fc=[row[@"user_info"] isKindOfClass:NSDictionary.class]?row[@"user_info"][@"fans_club"]:nil;
        NSDictionary *fcData=[fc isKindOfClass:NSDictionary.class]&&[fc[@"data"] isKindOfClass:NSDictionary.class]?fc[@"data"]:nil;
        if(fcData)ACCollectClubBadgeValue(cands,fcData[@"badge"],YES,14,0);
    }
    if(!cands.count)return @{};
    // 点亮状态：status 1=已点亮 2=已熄灭；未知按已点亮选彩色（未点亮行内会灰度化彩图）。
    NSNumber *badgeStatus=ACNum(ACFirst(club?:@{},@[@"status",@"user_fans_club_status",@"userFansClubStatus",@"fansclub_status",@"light_status"]));
    BOOL litKnown=badgeStatus!=nil;
    BOOL lit=!litKnown||badgeStatus.integerValue==1;
    NSDictionary *best=nil;
    for(NSDictionary *c in cands){
        NSInteger sc=[c[@"score"] integerValue];
        if(litKnown&&!lit)sc=[c[@"dim"] boolValue]?sc+200:sc; // 未点亮优先灰色/熄灭变体
        if(!best||sc>[best[@"pickScore"] integerValue]){
            NSMutableDictionary *cc=[c mutableCopy]; cc[@"pickScore"]=@(sc); best=cc;
        }
    }
    NSMutableDictionary *info=[NSMutableDictionary new];
    info[@"clubBadgeURI"]=best[@"uri"];
    info[@"clubBadgeVariant"]=[best[@"dim"] boolValue]?@"淡色/熄灭变体":([best[@"advanced"] boolValue]?@"advanced彩色变体":@"彩色变体");
    if(lit&&[best[@"dim"] boolValue]){
        // 已点亮只有淡色变体：不用接口图，回落本地橙胶囊（颜色证据仍保留供判团色）
        info[@"clubBadgeSource"]=@"只有淡色变体，回落本地橙胶囊";
    }else{
        info[@"clubBadgeURL"]=best[@"url"];
        info[@"clubBadgeSource"]=[best[@"dim"] boolValue]?@"接口图（灰）":@"接口图";
    }
    if([best[@"red"] boolValue]){
        info[@"clubRed"]=@YES; info[@"clubColorState"]=@"red";
        info[@"clubRedBasis"]=ACStr(best[@"basis"]).length?best[@"basis"]:@"徽章uri红色词段";
    }else if([best[@"dim"] boolValue]){
        info[@"clubColorState"]=@"unknown"; info[@"clubRedBasis"]=@"只有淡色/熄灭徽章图，不参与颜色判断";
    }else if(DyyinFansClubOrdinaryBadgeText(best[@"probe"])){
        info[@"clubColorState"]=@"normal"; info[@"clubRedBasis"]=@"徽章uri为普通橙胶囊";
    }else{
        info[@"clubColorState"]=@"unknown"; info[@"clubRedBasis"]=@"徽章uri无颜色词段，待主色分析";
    }
    return info;
}

// plist 安全过滤：缓存只保留 NSString 键 + plist 值，防坏缓存/非 plist 值写入崩溃
static id ACPlistSafe(id v,int depth){
    if(depth>6||!v||v==NSNull.null)return nil;
    if([v isKindOfClass:NSString.class]||[v isKindOfClass:NSNumber.class]||[v isKindOfClass:NSData.class]||[v isKindOfClass:NSDate.class])return v;
    if([v isKindOfClass:NSArray.class]){ NSMutableArray *o=[NSMutableArray new]; for(id e in v){ id x=ACPlistSafe(e,depth+1); if(x)[o addObject:x]; } return o; }
    if([v isKindOfClass:NSDictionary.class]){ NSMutableDictionary *o=[NSMutableDictionary new];
        for(id k in v){ if(![k isKindOfClass:NSString.class])continue; id x=ACPlistSafe(v[k],depth+1); if(x)o[k]=x; } return o; }
    return nil;
}
static NSMutableDictionary *ACSanitizeCache(id d){
    NSMutableDictionary *o=[NSMutableDictionary new];
    if(![d isKindOfClass:NSDictionary.class])return o;
    for(id k in d){ if(![k isKindOfClass:NSString.class])continue; id x=ACPlistSafe(d[k],0); if(x)o[k]=x; }
    return o;
}
// 真名/真号统一提取：解析层与脱敏探针共用，保证探针判未打码、页面就显示真值。
// 打码判定（旧版脱敏修复包扩充）：星号外加 ×/✕、圆点 •·●、省略号 …/...、
// 已隐藏/匿名用户/神秘人/未公开 等占位文案、连续 xxxx/XXXX，防假名入真名池。
static BOOL ACMaskedValue(NSString *v){
    if(![v isKindOfClass:NSString.class])return NO;
    NSString *t=[v stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!t.length)return NO;
    // 单个·是常见昵称分隔符，只认连续圆点打码
    for(NSString *mark in @[@"*",@"＊",@"×",@"✕",@"✖",@"•",@"●",@"○",@"…",@"...",@"··"])
        if([t containsString:mark])return YES;
    for(NSString *word in @[@"已隐藏",@"匿名用户",@"匿名",@"神秘人",@"神秘用户",@"未公开",@"昵称未公开",@"用户已隐藏",@"已脱敏"])
        if([t isEqual:word]||[t hasPrefix:[word stringByAppendingString:@"（"]]||[t hasPrefix:[word stringByAppendingString:@"("]])return YES;
    // 连续 xxxx（大小写、含 x 与其它字符混排的打码尾巴如 abcxxxx / xx**** 已由星号覆盖）
    NSString *lower=t.lowercaseString;
    if([lower containsString:@"xxxx"])return YES;
    // 纯 x/× 串（如 xxx、×××）也是占位；单个 x 可能是真名不判。
    if(t.length>=2&&[lower stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"x×✕"]].length==0)return YES;
    return NO;
}
// Canonical Key 归一化：去前缀/空白、大小写统一，入池Key与查询Key同规，解决池内有数据交叉匹配为0
static NSString *ACCanonicalKey(NSString *v){
    if(![v isKindOfClass:NSString.class])v=ACStr(v);
    NSString *t=[[v?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    for(NSString *pre in @[@"av:",@"sec_uid:",@"uid:",@"handle:"]) if([t hasPrefix:pre]){ t=[t substringFromIndex:pre.length]; break; }
    return [[t componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
static BOOL ACPlaceholderValue(NSString *v){ if(![v isKindOfClass:NSString.class])return YES; return !v.length||ACMaskedValue(v)||[v isEqual:@"111111"]||[v isEqual:@"0"]; }
static NSString *ACHandleFromUser(NSDictionary *user);
static NSString *ACNameFromUser(NSDictionary *user){
    if(![user isKindOfClass:NSDictionary.class])return @"";
    NSString *masked=@"";
    for(NSString *k in @[@"nickname",@"remark_name",@"webcast_nick",@"display_name",@"name",@"nick_name",@"user_name",@"screen_name",@"desensitized_nickname"]){
        NSString *v=[ACStr(user[k]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(!v.length)continue;
        if(!ACMaskedValue(v))return v; // nickname 真名优先，desensitized_nickname 只作最后兜底
        if(!masked.length)masked=v;
    }
    return masked;
}
static BOOL ACValidHandle(NSString *v){
    if(![v isKindOfClass:NSString.class]||!v.length||[v isEqual:@"111111"]||ACMaskedValue(v))return NO;
    // 全零占位不是真号
    if([v stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"0"]].length==0)return NO;
    return YES;
}
// 未脱敏数字 uid 判定：>=5 位纯数字、非全零/111111/打码占位。
// id_str/sec_uid 常被脱敏，但 id/webcast_uid/user_open_id 可能仍是真数字 uid，可拿去回填真名。
static BOOL ACNumericUID(NSString *v){
    if(![v isKindOfClass:NSString.class]||v.length<5||ACMaskedValue(v)||[v isEqual:@"111111"])return NO;
    if([v rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location!=NSNotFound)return NO;
    if([v stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"0"]].length==0)return NO;
    return [v longLongValue]>0;
}
// 全字段深挖标识：成员行所有嵌套（fans_group_info/authorization_info/j_accredit_info/
// follow_info/media_badge_image_list/share_qrcode_uri/signature/bg_img_url 等）递归扫
// 显式 uid/sec 键与 URL 参数里的 uid/sec_uid。只认明确形态，不从图片文件名数字段瞎猜，防串人。
static void ACDeepScanIDs(id obj, NSMutableArray *uids, NSMutableArray *secs, int depth){
    if(depth>8||!obj)return;
    if([obj isKindOfClass:NSArray.class]){ for(id v in obj)ACDeepScanIDs(v,uids,secs,depth+1); return; }
    if([obj isKindOfClass:NSString.class]){
        NSString *t=obj;
        if(t.length<8||ACMaskedValue(t))return;
        static NSRegularExpression *secRe=nil,*uidRe=nil;
        static dispatch_once_t once; dispatch_once(&once,^{
            secRe=[NSRegularExpression regularExpressionWithPattern:@"MS4wLjAB[A-Za-z0-9_\\-]{16,}" options:0 error:nil];
            uidRe=[NSRegularExpression regularExpressionWithPattern:@"(?:uid|user_id|anchor_id|open_id|sec_uid)=([0-9]{5,20})" options:0 error:nil];
        });
        for(NSTextCheckingResult *m in [secRe matchesInString:t options:0 range:NSMakeRange(0,t.length)]){
            NSString *v=[t substringWithRange:m.range];
            if(![secs containsObject:v])[secs addObject:v];
        }
        for(NSTextCheckingResult *m in [uidRe matchesInString:t options:0 range:NSMakeRange(0,t.length)]){
            NSString *v=[t substringWithRange:[m rangeAtIndex:1]];
            if(ACNumericUID(v)&&![uids containsObject:v])[uids addObject:v];
        }
        return;
    }
    if(![obj isKindOfClass:NSDictionary.class])return;
    NSDictionary *d=obj;
    for(NSString *k in @[@"webcast_uid",@"id",@"user_open_id",@"uid",@"user_id",@"id_str",@"open_id",@"union_id"]){
        NSString *v=[ACStr(d[k]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(ACNumericUID(v)&&![uids containsObject:v])[uids addObject:v];
    }
    for(NSString *k in @[@"sec_uid",@"sec_user_id",@"secUID",@"secUid"]){
        NSString *v=[ACStr(d[k]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if([v hasPrefix:@"MS4wLjAB"]&&v.length>=20&&!ACMaskedValue(v)&&![secs containsObject:v])[secs addObject:v];
    }
    for(id v in [d allValues])ACDeepScanIDs(v,uids,secs,depth+1);
}
static __attribute__((unused)) NSArray *ACAltUIDs(NSDictionary *user){
    NSMutableArray *out=[NSMutableArray new],*secs=[NSMutableArray new];
    ACDeepScanIDs(user,out,secs,0);
    return out;
}
static __attribute__((unused)) NSString *ACDeepSecUID(NSDictionary *user){
    NSMutableArray *uids=[NSMutableArray new],*secs=[NSMutableArray new];
    ACDeepScanIDs(user,uids,secs,0);
    return secs.firstObject?:@"";
}
static BOOL ACValidSecUID(NSString *v){ return [v isKindOfClass:NSString.class]&&[v hasPrefix:@"MS4wLjAB"]&&v.length>=20&&v.length<=128&&!ACMaskedValue(v)&&[v rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@" \t\n"]].location==NSNotFound; }
// 统一身份提取：uid 只认显式字段经 ACNumericUID 校验，altUIDs 为其他已验证候选（不直接 firstObject 当 uid），
// sec_uid 查格式/长度/脱敏，脱敏ID/头像文件名数字绝不当UID。无有效标识 identity_valid=NO（no_valid_id，不请求）。
static NSDictionary *ACExtractIdentity(NSDictionary *user){
    if(![user isKindOfClass:NSDictionary.class])user=@{};
    NSString *uid0=[ACStr(ACFirst(user,@[@"id_str",@"uid",@"user_id",@"id"])) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *alt=[NSMutableArray new],*secs=[NSMutableArray new];
    ACDeepScanIDs(user,alt,secs,0);
    NSString *uid=ACNumericUID(uid0)?uid0:@"";
    if(uid.length)[alt removeObject:uid];
    NSString *sec=[ACStr(ACFirst(user,@[@"sec_uid",@"sec_user_id",@"secUID",@"secUid"])) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!ACValidSecUID(sec))sec=secs.firstObject?:@"";
    if(!ACValidSecUID(sec))sec=@"";
    NSString *name=ACNameFromUser(user),*handle=ACHandleFromUser(user);
    NSString *avatar=@"";
    id av=ACFirst(user,@[@"avatar_thumb",@"avatar_medium",@"avatar_larger",@"avatar"]);
    if([av isKindOfClass:NSDictionary.class]){ id list=ACFirst(av,@[@"url_list",@"urlList"]); if([list isKindOfClass:NSArray.class]&&[list count])avatar=ACStr(list[0]); }
    else avatar=ACStr(av);
    BOOL valid=uid.length>0||sec.length>0||alt.count>0;
    NSString *openID=[ACStr(ACFirst(user,@[@"user_open_id",@"open_id"])) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!ACNumericUID(openID))openID=@"";
    BOOL maskedID=NO;
    for(NSString *k in @[@"id_str",@"id",@"sec_uid",@"uid",@"user_id",@"webcast_uid",@"user_open_id"]){
        NSString *v=ACStr(user[k]); if(v.length&&ACMaskedValue(v))maskedID=YES;
    }
    BOOL verified=uid.length>0||sec.length>0; // altUIDs 只是候选，未验证不算身份已验证
    return @{@"uid":uid,@"sec_uid":sec,@"user_open_id":openID,@"altUIDs":alt,@"display_id":ACValidHandle(handle)?handle:@"",@"nickname":ACMaskedValue(name)?@"":name,@"avatar":avatar,@"identity_valid":@(valid),@"identity_verified":@(verified),@"identity_source":verified?@"club_user_list":@"",@"masked_id":@(maskedID)};
}
// 首行样本字段状态（不露真值）：空/打码/真值/数字uid/字典·键数/数组·条数
static NSString *ACFieldState(id v){
    if(!v||v==NSNull.null)return @"空/0";
    if([v isKindOfClass:NSDictionary.class])return [NSString stringWithFormat:@"字典/%lu键",(unsigned long)[v count]];
    if([v isKindOfClass:NSArray.class])return [NSString stringWithFormat:@"数组/%lu条",(unsigned long)[v count]];
    NSString *t=ACStr(v);
    if(!t.length)return @"空/0";
    if(ACMaskedValue(t)||[t isEqual:@"111111"])return [NSString stringWithFormat:@"打码/%lu",(unsigned long)t.length];
    if(ACNumericUID(t))return [NSString stringWithFormat:@"数字uid/%lu",(unsigned long)t.length];
    return [NSString stringWithFormat:@"真值/%lu",(unsigned long)t.length];
}
static NSString *ACHandleFromUser(NSDictionary *user){
    if(![user isKindOfClass:NSDictionary.class])return @"";
    NSString *placeholder=@"";
    for(NSString *k in @[@"unique_id",@"display_id",@"special_id",@"short_id",@"web_rid",@"uniqueID"]){
        NSString *v=[ACStr(user[k]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(ACValidHandle(v))return v;
        if(v.length&&!placeholder.length)placeholder=v;
    }
    return placeholder; // 只剩脱敏占位时原样返回，显示层转「未公开（已脱敏）」
}

// 头像匹配键：成员行与守护/排行行标识全脱敏时，靠头像 uri 对上真名行。
// 1.0.4 多键归一化：同一头像在 club_user_list/homepage/搜索/缓存里可能以
// uri、url_list 多个 CDN、100x100/300x300 尺寸、~c5_100x100、tos-cn-i-*/token、
// 百分号编码等形态出现。旧版只取第一个字段第一个 key，114 位未匹配里混有
// 这种变体未对上。现收集全部头像字段/全部 url_list，逐个归一化成键集合。
static NSString *ACAvatarKey(NSString *s){
    if(![s isKindOfClass:NSString.class]||!s.length)return @"";
    NSString *t=[s stringByRemovingPercentEncoding]?:s;
    NSRange hash=[t rangeOfString:@"#"]; if(hash.location!=NSNotFound)t=[t substringToIndex:hash.location];
    NSRange q=[t rangeOfString:@"?"]; if(q.location!=NSNotFound)t=[t substringToIndex:q.location];
    NSRange r=[t rangeOfString:@"aweme-avatar/"];
    if(r.location!=NSNotFound)t=[t substringFromIndex:r.location];
    else t=[t lastPathComponent];
    NSRange tilde=[t rangeOfString:@"~"]; if(tilde.location!=NSNotFound)t=[t substringToIndex:tilde.location];
    NSRange dot=[t rangeOfString:@"." options:NSBackwardsSearch];
    if(dot.location!=NSNotFound&&dot.location>0)t=[t substringToIndex:dot.location];
    // 尺寸后缀：_100x100 / -300x300 / _168x168 等反复剥掉
    static NSRegularExpression *sizeRe=nil;
    static dispatch_once_t once; dispatch_once(&once,^{
        sizeRe=[NSRegularExpression regularExpressionWithPattern:@"[_\\-][0-9]{2,4}x[0-9]{2,4}$" options:NSRegularExpressionCaseInsensitive error:nil];
    });
    for(int i=0;i<3;i++){
        NSTextCheckingResult *m=[sizeRe firstMatchInString:t options:0 range:NSMakeRange(0,t.length)];
        if(!m)break;
        t=[t substringToIndex:m.range.location];
    }
    for(NSString *suffix in @[@"_thumb",@"_medium",@"_larger",@"_large",@"_small",@"-thumb",@"-medium",@"-larger"])
        if([t.lowercaseString hasSuffix:suffix]){ t=[t substringToIndex:t.length-suffix.length]; break; }
    NSString *key=ACCanonicalKey(t);
    if(!key.length||[key containsString:@"default_avatar"]||[key containsString:@"avatar_default"]||
       [key containsString:@"placeholder"]||[key containsString:@"no_avatar"]||[key isEqual:@"aweme-avatar/"])
        return @"";
    return key;
}
static void ACAddAvatarKeysFromValue(id value, NSMutableArray *out){
    if(!value||value==NSNull.null)return;
    if([value isKindOfClass:NSString.class]){
        NSString *k=ACAvatarKey(value);
        if(k.length&&![out containsObject:k])[out addObject:k];
        return;
    }
    if([value isKindOfClass:NSArray.class]){ for(id v in value)ACAddAvatarKeysFromValue(v,out); return; }
    if(![value isKindOfClass:NSDictionary.class])return;
    NSDictionary *d=value;
    for(NSString *k in @[@"uri",@"url",@"image_uri",@"image_url",@"avatar_url"])
        ACAddAvatarKeysFromValue(d[k],out);
    for(NSString *k in @[@"url_list",@"urlList",@"URLListArray"])
        ACAddAvatarKeysFromValue(d[k],out);
}
static NSArray *ACAvatarKeysFromUser(NSDictionary *user, NSDictionary *club){
    if(![user isKindOfClass:NSDictionary.class])user=@{};
    if(![club isKindOfClass:NSDictionary.class])club=@{};
    NSMutableArray *out=[NSMutableArray new];
    for(NSString *k in @[@"user_avatar_url",@"avatar_url",@"user_avatar"])
        ACAddAvatarKeysFromValue(club[k],out);
    for(NSString *k in @[@"avatar_thumb",@"avatar_medium",@"avatar_larger",@"avatar",
                         @"avatar_168x168",@"avatar_300x300",@"avatar_jpg",@"avatar_url",@"user_avatar"])
        ACAddAvatarKeysFromValue(user[k],out);
    return out;
}
static NSString *ACAvatarKeyFromUser(NSDictionary *user, NSDictionary *club){
    return ACAvatarKeysFromUser(user,club).firstObject?:@"";
}
static NSArray *ACAvatarKeysFromRow(NSDictionary *row){
    if(![row isKindOfClass:NSDictionary.class])return @[];
    NSMutableArray *out=[NSMutableArray new];
    if([row[@"avatarKeys"] isKindOfClass:NSArray.class])
        for(id v in row[@"avatarKeys"]){
            NSString *k=ACAvatarKey(ACStr(v));
            if(!k.length)k=ACCanonicalKey(ACStr(v));
            if(k.length&&![out containsObject:k])[out addObject:k];
        }
    for(NSString *field in @[@"avatarKey",@"avatar",@"avatarURL"]){
        NSString *k=ACAvatarKey(ACStr(row[field]));
        if(k.length&&![out containsObject:k])[out addObject:k];
    }
    NSDictionary *profile=[row[@"profile"] isKindOfClass:NSDictionary.class]?row[@"profile"]:nil;
    if(profile)for(NSString *k in ACAvatarKeysFromRow(profile))if(![out containsObject:k])[out addObject:k];
    return out;
}


// ===== 三层模型：成员记录 / 身份标识 / 展示资料 独立保存 =====
// 成员无 UID 不丢弃整行；公开昵称无身份也可入昵称缓存（标未验证），但不据此认定同人。
// 用户资料深层提取（旧版脱敏修复包，有限深度4层）：profile/other 与名册行资料可能
// 埋在 data/result/profile/user_profile/author 等多层容器里，旧版只认顶层三键会漏。
// 只沿明确容器键下钻，不全字典乱扫防串人；命中须带昵称/抖音号/sec/uid 任一标识字段。
static NSDictionary *ACDeepUserInfo(id obj,int depth){
    if(depth>4||![obj isKindOfClass:NSDictionary.class])return nil;
    NSDictionary *d=obj;
    if(d[@"nickname"]||d[@"unique_id"]||d[@"display_id"]||d[@"sec_uid"]||d[@"sec_user_id"]||d[@"id_str"])return d;
    for(NSString *k in @[@"user_info",@"user",@"member_info",@"user_profile",@"profile",@"author",@"owner",@"data",@"result",@"user_data",@"base_info"]){
        NSDictionary *hit=ACDeepUserInfo(d[k],depth+1);
        if(hit)return hit;
    }
    return nil;
}
static NSDictionary *ACExtractUserInfo(NSDictionary *row){
    if(![row isKindOfClass:NSDictionary.class])return nil;
    for(NSString *k in @[@"user_info",@"user",@"member_info"])
        if([row[k] isKindOfClass:NSDictionary.class])return row[k];
    if(row[@"nickname"]||row[@"unique_id"]||row[@"display_id"]||row[@"sec_uid"]||row[@"id_str"])return row;
    return ACDeepUserInfo(row,0);
}
static NSDictionary *ACExtractClubInfo(NSDictionary *row){
    if(![row isKindOfClass:NSDictionary.class])return @{};
    for(NSString *k in @[@"user_fansclub_info",@"user_fans_club_info",@"fansclub_info",@"fans_club"])
        if([row[k] isKindOfClass:NSDictionary.class]){
            NSDictionary *c=row[k];
            if([c[@"data"] isKindOfClass:NSDictionary.class])c=c[@"data"];
            return c;
        }
    return @{};
}
static NSDictionary *ACExtractPublicProfile(NSDictionary *userInfo, NSDictionary *club){
    NSString *name=ACNameFromUser(userInfo?:@{});
    NSString *handle=ACHandleFromUser(userInfo?:@{});
    BOOL nameClear=name.length&&!ACMaskedValue(name);
    BOOL handleClear=ACValidHandle(handle);
    NSString *avatar=@"";
    id av=ACFirst(userInfo?:@{},@[@"avatar_thumb",@"avatar_medium",@"avatar_larger",@"avatar"]);
    if([av isKindOfClass:NSDictionary.class]){ id list=ACFirst(av,@[@"url_list",@"urlList"]); if([list isKindOfClass:NSArray.class]&&[list count])avatar=ACStr(list[0]); }
    else avatar=ACStr(av);
    NSArray *avatarKeys=ACAvatarKeysFromUser(userInfo?:@{},club?:@{});
    return @{@"nickname":nameClear?name:@"",@"masked_nickname":nameClear?@"":name,
        @"display_id":handleClear?handle:@"",@"avatar":avatar,
        @"avatarKey":avatarKeys.firstObject?:@"",@"avatarKeys":avatarKeys,
        @"profile_source":@"club_user_list",@"profile_verified":@NO,
        @"masked_status":nameClear?(handleClear?@"clear":@"partial"):@"masked"};
}
static NSString *ACProfileState(NSDictionary *identity, NSDictionary *profile){
    if(![identity isKindOfClass:NSDictionary.class])identity=@{};
    if(![profile isKindOfClass:NSDictionary.class])profile=@{};
    BOOL clear=[ACStr(profile[@"nickname"]) length]>0;
    BOOL verified=[identity[@"identity_verified"] boolValue];
    if(clear&&verified)return @"SUCCESS";
    if(clear)return @"PUBLIC_NICKNAME_ONLY";
    if([identity[@"masked_id"] boolValue])return @"MASKED_ID";
    if(!verified)return @"NO_ID";
    return @"QUEUED";
}
static NSDictionary *ACParseClubRow(NSDictionary *row, NSString *sourceType){
    NSDictionary *user=ACExtractUserInfo(row);
    NSDictionary *club=ACExtractClubInfo(row);
    NSDictionary *identity=user?ACExtractIdentity(user):@{@"uid":@"",@"sec_uid":@"",@"user_open_id":@"",@"altUIDs":@[],@"identity_valid":@NO,@"identity_verified":@NO,@"identity_source":@"",@"masked_id":@NO};
    NSMutableDictionary *profile=[ACExtractPublicProfile(user,club) mutableCopy];
    profile[@"profile_verified"]=identity[@"identity_verified"]?:@NO;
    NSNumber *level=ACNum(ACFirst(club,@[@"level",@"fansclub_level",@"medal_level",@"badge_level",@"fans_level"]));
    NSNumber *status=ACNum(ACFirst(club,@[@"status",@"user_fans_club_status",@"userFansClubStatus",@"fansclub_status",@"light_status"]));
    NSString *recordKey=@"";
    if([identity[@"uid"] length])recordKey=[@"uid:" stringByAppendingString:identity[@"uid"]];
    else if([identity[@"sec_uid"] length])recordKey=[@"sec:" stringByAppendingString:identity[@"sec_uid"]];
    else if([profile[@"avatarKey"] length])recordKey=[NSString stringWithFormat:@"av:%@|%@",profile[@"avatarKey"],level?:@0];
    NSDictionary *intimacyInfo=ACIntimacyInfo(club);
    NSMutableDictionary *memberRecord=[@{@"member_record_key":recordKey,@"club_status":status?:@0,
        @"club_level":level?:@0,@"intimacy":intimacyInfo[@"intimacy"]?:@0,
        @"participate_time":ACNum(ACFirst(club,@[@"participate_time",@"join_time"]))?:@0,
        @"source_type":sourceType?:@""} mutableCopy];
    [memberRecord addEntriesFromDictionary:intimacyInfo];
    return @{@"memberRecord":memberRecord,@"identity":identity,@"profile":profile,
        @"userInfo":user?:@{},@"clubInfo":club,@"state":ACProfileState(identity,profile),
        @"rejectReason":user?@"":@"no_user_info"};
}
// 昵称缓存与身份缓存分开：无 UID 公开昵称入昵称缓存标未验证；同名无头像/身份无法区分不同人，拒绝并记原因。
static NSString *ACInsertNicknameCache(NSMutableDictionary *cache, NSDictionary *profile, NSDictionary *identity){
    if(![cache isKindOfClass:NSMutableDictionary.class]||![profile isKindOfClass:NSDictionary.class])return @"reject:bad_cache_or_profile";
    if(![identity isKindOfClass:NSDictionary.class])identity=@{};
    NSString *nick=ACStr(profile[@"nickname"]);
    if(!nick.length||ACMaskedValue(nick))return @"reject:nickname_masked_or_empty";
    NSString *key=nil;
    if([ACStr(identity[@"uid"]) length])key=[@"uid:" stringByAppendingString:ACStr(identity[@"uid"])];
    else if([ACStr(identity[@"sec_uid"]) length])key=[@"sec:" stringByAppendingString:ACStr(identity[@"sec_uid"])];
    else if([ACStr(profile[@"avatarKey"]) length])key=[NSString stringWithFormat:@"nick:%@|%@",ACCanonicalKey(nick),ACStr(profile[@"avatarKey"])];
    else return @"reject:no_stable_key_unverified_nickname";
    if([cache[key] isKindOfClass:NSDictionary.class]){
        NSMutableDictionary *ex=[cache[key] mutableCopy]; BOOL ch=NO;
        if(![ACStr(ex[@"display_id"]) length]&&[ACStr(profile[@"display_id"]) length]){ex[@"display_id"]=ACStr(profile[@"display_id"]);ch=YES;}
        if(![ACStr(ex[@"avatar"]) length]&&[ACStr(profile[@"avatar"]) length]){ex[@"avatar"]=ACStr(profile[@"avatar"]);ch=YES;}
        if(![ACStr(ex[@"avatarKey"]) length]&&[ACStr(profile[@"avatarKey"]) length]){ex[@"avatarKey"]=ACStr(profile[@"avatarKey"]);ch=YES;}
        if(![ACStr(ex[@"uid"]) length]&&[ACStr(identity[@"uid"]) length]){ex[@"uid"]=ACStr(identity[@"uid"]);ch=YES;}
        if(ch)cache[key]=ex;
        return @"duplicate";
    }
    NSMutableDictionary *rec=ACSanitizeCache(profile);
    rec[@"unverified"]=identity[@"identity_verified"]?@(![identity[@"identity_verified"] boolValue]):@YES;
    cache[key]=rec;
    return @"inserted";
}
static NSString *ACInsertIdentityCache(NSMutableDictionary *cache, NSDictionary *identity, NSDictionary *profile){
    if(![cache isKindOfClass:NSMutableDictionary.class])return @"reject:bad_cache";
    if(![identity isKindOfClass:NSDictionary.class])identity=@{};
    if(![profile isKindOfClass:NSDictionary.class])profile=@{};
    if(![identity[@"identity_verified"] boolValue])return @"reject:no_verified_identity";
    if(![ACStr(identity[@"uid"]) length]&&![ACStr(identity[@"sec_uid"]) length])return @"reject:no_verified_identity";
    NSString *key=[ACStr(identity[@"uid"]) length]?[@"uid:" stringByAppendingString:ACStr(identity[@"uid"])]
                                           :[@"sec:" stringByAppendingString:ACStr(identity[@"sec_uid"])];
    if([cache[key] isKindOfClass:NSDictionary.class]){
        // 重复时合并缺失字段（昵称/抖音号/头像键/openID），房管 uid 反查映射靠这些字段
        NSMutableDictionary *ex=[cache[key] mutableCopy]; BOOL ch=NO;
        NSDictionary *fill=@{@"nickname":ACStr(profile[@"nickname"]),@"display_id":ACStr(profile[@"display_id"]),
            @"avatar":ACStr(profile[@"avatar"]),@"avatarKey":ACStr(profile[@"avatarKey"]),
            @"user_open_id":ACStr(identity[@"user_open_id"]),@"sec_uid":ACStr(identity[@"sec_uid"])};
        for(NSString *k in fill)if(![ACStr(ex[k]) length]&&[ACStr(fill[k]) length]){ex[k]=fill[k];ch=YES;}
        if(ch)cache[key]=ex;
        return @"duplicate";
    }
    cache[key]=@{@"uid":ACStr(identity[@"uid"]),@"sec_uid":ACStr(identity[@"sec_uid"]),
        @"user_open_id":ACStr(identity[@"user_open_id"]),@"identity_verified":@YES,
        @"identity_source":ACStr(identity[@"identity_source"]),
        @"nickname":ACStr(profile[@"nickname"]),@"display_id":ACStr(profile[@"display_id"]),
        @"avatar":ACStr(profile[@"avatar"]),@"avatarKey":ACStr(profile[@"avatarKey"])};
    return @"inserted";
}
// 分级匹配主键：验证 UID > 验证 sec_uid > 头像键（恢复头像键匹配，复合键太严导致合并掉）。
// 昵称/消费等级/粉丝团等级单独不作匹配依据；头像键为接口头像稳定标识，单独可匹配。
static NSString *ACGradedPoolKey(NSDictionary *identity, NSDictionary *profile, NSNumber *clubLevel){
    (void)clubLevel;
    if(![identity isKindOfClass:NSDictionary.class])identity=@{};
    if(![profile isKindOfClass:NSDictionary.class])profile=@{};
    if([ACStr(identity[@"uid"]) length])return [@"uid:" stringByAppendingString:ACStr(identity[@"uid"])];
    if([ACStr(identity[@"sec_uid"]) length])return [@"sec:" stringByAppendingString:ACStr(identity[@"sec_uid"])];
    NSString *av=ACCanonicalKey(ACStr(profile[@"avatarKey"]));
    if(av.length)return [@"av:" stringByAppendingString:av];
    return @"";
}

// 深挖标识字段（club_id 等）：字典/数组递归找首个非空值，数字转串；找不到回空串不崩溃。
static NSString *ACFindID(id obj, NSArray *keys, int depth){
    if(depth>6||!obj)return @"";
    if([obj isKindOfClass:NSDictionary.class]){
        for(NSString *k in keys){ NSString *v=[ACStr(obj[k]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if(v.length&&![v isEqual:@"0"]&&!ACMaskedValue(v))return v; }
        for(id v in [obj allValues]){ NSString *r=ACFindID(v,keys,depth+1); if(r.length)return r; }
    }else if([obj isKindOfClass:NSArray.class]){
        for(id v in obj){ NSString *r=ACFindID(v,keys,depth+1); if(r.length)return r; }
    }
    return @"";
}
// club_id 深挖：先在 homepage club_info（21键）范围内找（含其 id），再全 body 找明确 club 键；
// 全 body 不找通用 id/group_id，防误拿用户 id。找不到回空串（club_id 仅 member/list 检测用，名册不带）。
static NSString *ACFindClubID(id body, id clubInfo){
    NSArray *scoped=@[@"club_id",@"clubId",@"clubID",@"fansclub_id",@"fans_club_id",@"fansClubId",@"fansClubID",@"fansclub_open_id",@"fans_club_open_id",@"club_open_id",@"group_id",@"fans_group_id",@"club_group_id",@"id"];
    if([clubInfo isKindOfClass:NSDictionary.class]){ NSString *r=ACFindID(clubInfo,scoped,0); if(r.length)return r; }
    NSArray *wide=@[@"club_id",@"clubId",@"clubID",@"fansclub_id",@"fans_club_id",@"fansClubId",@"fansClubID",@"fansclubId",@"club_open_id",@"fans_club_open_id",@"fansclub_open_id",@"club_group_id",@"fans_group_id"];
    return ACFindID(body,wide,0);
}

// club_id/room_id 备用解析（用户原理）：schema 正则 -> 反查 -> 辅助键；room/info 换 room_id。
static NSString *ACRegexClubID(NSString *t){
    if(![t isKindOfClass:NSString.class]||t.length<8||ACMaskedValue(t))return @"";
    NSString *dec=[t stringByRemovingPercentEncoding]?:t;
    static NSRegularExpression *re=nil; static dispatch_once_t once;
    dispatch_once(&once,^{ re=[NSRegularExpression regularExpressionWithPattern:@"(?:club_id|clubId|fansclub_id|fans_club_id|fansClubId)[\"'\\s]*[:=][\"'\\s]*([A-Za-z0-9_\\-]{4,64})" options:NSRegularExpressionCaseInsensitive error:nil]; });
    NSTextCheckingResult *m=[re firstMatchInString:dec options:0 range:NSMakeRange(0,dec.length)];
    if(!m||m.numberOfRanges<2)return @"";
    NSString *v=[dec substringWithRange:[m rangeAtIndex:1]];
    return ([v isEqual:@"0"]||ACMaskedValue(v))?@"":v;
}
static void ACCollectStringsForKeys(id obj, NSArray *keys, NSMutableArray *out, int depth){
    if(depth>7||!obj||out.count>=40)return;
    if([obj isKindOfClass:NSArray.class]){ for(id v in obj)ACCollectStringsForKeys(v,keys,out,depth+1); return; }
    if(![obj isKindOfClass:NSDictionary.class])return;
    for(NSString *k in obj){ id v=obj[k];
        if([keys containsObject:k]&&[v isKindOfClass:NSString.class])[out addObject:v];
        ACCollectStringsForKeys(v,keys,out,depth+1); }
}
static NSString *ACFindClubIDFromKeys(id body, NSArray *keys){
    NSMutableArray *strs=[NSMutableArray new]; ACCollectStringsForKeys(body,keys,strs,0);
    for(NSString *t in strs){ NSString *r=ACRegexClubID(t); if(r.length)return r; }
    return @"";
}
static NSString *ACLiveStateText(id body){
    NSMutableArray *parts=[NSMutableArray new];
    for(NSString *k in @[@"is_group_live",@"luna_show_entrance",@"is_live",@"live_status",@"is_living"]){
        NSString *v=ACFindID(body,@[k],0); if(v.length)[parts addObject:[NSString stringWithFormat:@"%@=%@",k,v]];
    }
    return parts.count?[parts componentsJoinedByString:@","]:@"无开播状态键";
}
// room_id 深挖：字符串/数字都认（ACStat 只认数字，room_id 为字符串时漏挖）；"0"/空/打码不算。
static NSString *ACFindRoomID(id body){
    NSString *r=ACFindID(body,@[@"room_id",@"roomId",@"roomID",@"live_room_id",@"liveRoomId",@"webcast_room_id"],0);
    return [r isEqual:@"0"]?@"":r;
}

// 直播间房管证据：只认明确 room/live/moderator/admin 字段与房管徽章文案；
// 粉丝团 club 字典里的 admin/manager 是团管理，不冒充直播间房管。
static BOOL ACRoomAdminValue(id v){
    if([v isKindOfClass:NSNumber.class])return [v boolValue];
    NSString *t=[ACStr(v) lowercaseString];
    if([@[@"true",@"yes",@"y",@"admin",@"administrator",@"manager",@"moderator",@"room_admin",@"live_admin"] containsObject:t])return YES;
    if([t containsString:@"房管"]||[t containsString:@"直播间管理员"])return YES;
    return t.length&&[t rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location==NSNotFound&&[t longLongValue]>0;
}
static void ACScanRoomAdmin(id obj, NSString *path, NSMutableArray *evidence, int depth){
    if(depth>8||!obj||obj==NSNull.null||evidence.count>=4)return;
    if([obj isKindOfClass:NSArray.class]){ for(id v in obj)ACScanRoomAdmin(v,path,evidence,depth+1); return; }
    if(![obj isKindOfClass:NSDictionary.class])return;
    for(NSString *k in obj){
        if(![k isKindOfClass:NSString.class])continue;
        id v=obj[k]; NSString *lower=k.lowercaseString;
        NSString *child=path.length?[NSString stringWithFormat:@"%@.%@",path,k]:k;
        NSString *pl=child.lowercaseString;
        BOOL clubPath=[pl containsString:@"fansclub"]||[pl containsString:@"fans_club"]||[pl containsString:@"user_fansclub"];
        BOOL explicitKey=[lower containsString:@"room_admin"]||[lower containsString:@"live_admin"]
            ||[lower containsString:@"moderator"]||[lower containsString:@"room_manager"]||[lower containsString:@"live_manager"];
        BOOL genericKey=!clubPath&&[@[@"is_admin",@"is_manager",@"admin",@"manager"] containsObject:lower];
        BOOL typedKey=!clubPath&&([pl containsString:@"room"]||[pl containsString:@"live"]||[pl containsString:@"audience"])
            &&[@[@"admin_type",@"manager_type",@"moderator_type"] containsObject:lower];
        if((explicitKey||genericKey||typedKey)&&ACRoomAdminValue(v)){
            [evidence addObject:[NSString stringWithFormat:@"%@=%@",child,ACStr(v)]]; continue;
        }
        if([v isKindOfClass:NSString.class]&&![lower isEqual:@"user_role"]
           &&([lower containsString:@"badge"]||[lower containsString:@"role"]||[lower containsString:@"identity"]
              ||[lower containsString:@"title"]||[lower containsString:@"label"]||[lower containsString:@"tag"])
           &&ACRoomAdminValue(v)){
            [evidence addObject:[NSString stringWithFormat:@"%@=%@",child,ACStr(v)]]; continue;
        }
        ACScanRoomAdmin(v,child,evidence,depth+1);
    }
}
// 把房管证据并入既有 admin/adminText/adminEvidence（成员行只显示一行管理身份）。
static void ACMergeRoomAdminInto(NSMutableDictionary *row, id source){
    NSMutableArray *evidence=[NSMutableArray new];
    ACScanRoomAdmin(source,@"",evidence,0);
    if(!evidence.count)return;
    row[@"admin"]=@YES; row[@"roomAdmin"]=@YES;
    row[@"adminText"]=@"直播间房管";
    NSString *old=ACStr(row[@"adminEvidence"]);
    row[@"adminEvidence"]=old.length?[NSString stringWithFormat:@"%@,%@",old,[evidence componentsJoinedByString:@","]]
                                     :[evidence componentsJoinedByString:@","];
    row[@"roomAdminEvidence"]=[evidence componentsJoinedByString:@","];
}
// user_role/is_in_room/with_car_management_permission 解析：值原样存行供诊断分布；
// user_role 只有明确房管文案（admin/manager/moderator/房管/管理）才标直播间房管，
// 数值枚举含义未证实不猜、不误标（分布见复制诊断，证实后再映射）。is_in_room/car 权限只统计不标房管。
static void ACApplyRoleInfo(NSMutableDictionary *row, NSDictionary *raw, NSDictionary *user){
    id role=ACFirst(user,@[@"user_role",@"userRole"])?:ACFirst(raw,@[@"user_role",@"userRole"]);
    if(role){
        NSString *rv=ACStr(role);
        if(!rv.length&&[role isKindOfClass:NSDictionary.class])
            rv=[NSString stringWithFormat:@"字典{%@}",[[[role allKeys] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]];
        else if(!rv.length&&[role isKindOfClass:NSArray.class])
            rv=[NSString stringWithFormat:@"数组%lu条",(unsigned long)[role count]];
        if(rv.length>64)rv=[rv substringToIndex:64];
        row[@"userRole"]=rv.length?rv:@"(空)";
        NSString *low=rv.lowercaseString;
        if([low containsString:@"admin"]||[low containsString:@"manager"]||[low containsString:@"moderator"]
           ||[rv containsString:@"房管"]||[rv containsString:@"管理"]){
            row[@"admin"]=@YES; row[@"roomAdmin"]=@YES; row[@"adminText"]=@"直播间房管";
            NSString *ev=[NSString stringWithFormat:@"user_info.user_role=%@",rv];
            NSString *old=ACStr(row[@"adminEvidence"]);
            row[@"adminEvidence"]=old.length?[NSString stringWithFormat:@"%@,%@",old,ev]:ev;
            row[@"roomAdminEvidence"]=ev;
        }
    }
    id inRoom=ACFirst(raw,@[@"is_in_room",@"isInRoom"])?:ACFirst(user,@[@"is_in_room",@"isInRoom"]);
    if([inRoom isKindOfClass:NSNumber.class]||[inRoom isKindOfClass:NSString.class]){
        row[@"isInRoom"]=@([inRoom boolValue]); row[@"isInRoomKnown"]=@YES;
    }
    id car=ACFirst(user,@[@"with_car_management_permission"])?:ACFirst(raw,@[@"with_car_management_permission"]);
    if([car isKindOfClass:NSNumber.class]||[car isKindOfClass:NSString.class]){
        row[@"carMgmt"]=@([car boolValue]); row[@"carMgmtKnown"]=@YES;
    }
}
// web_rid 深挖：homepage/club_info/homepage_schema 里找直播间号，供进房接口补 room_id。
static NSString *ACFindWebRID(id body){
    NSString *r=ACFindID(body,@[@"web_rid",@"webRid",@"webRID",@"live_rid",@"room_web_id"],0);
    if(r.length)return r;
    NSMutableArray *stack=[NSMutableArray arrayWithObject:body?:@""];
    NSInteger guard=0;
    while(stack.count&&guard++<300){
        id obj=stack.lastObject; [stack removeLastObject];
        if([obj isKindOfClass:NSString.class]){
            NSRange m=[obj rangeOfString:@"live.douyin.com/"];
            if(m.location!=NSNotFound){
                NSString *tail=[obj substringFromIndex:m.location+m.length];
                NSRange end=[tail rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/?&# \"'"]];
                NSString *cand=end.location==NSNotFound?tail:[tail substringToIndex:end.location];
                if(cand.length&&cand.length<=64&&!ACMaskedValue(cand))return cand;
            }
        }else if([obj isKindOfClass:NSDictionary.class])[stack addObjectsFromArray:[obj allValues]];
        else if([obj isKindOfClass:NSArray.class])[stack addObjectsFromArray:obj];
    }
    return @"";
}
// 进房返回 room_id：data.data[0].id_str / data.room.id_str 定点取，避免误拿 owner.id。
static NSString *ACFindEnterRoomID(id body){
    id data=[body isKindOfClass:NSDictionary.class]?body[@"data"]:nil;
    NSMutableArray *cands=[NSMutableArray new];
    if([data isKindOfClass:NSDictionary.class]){
        if([data[@"data"] isKindOfClass:NSArray.class]&&[data[@"data"] count])[cands addObject:data[@"data"][0]];
        if([data[@"room"] isKindOfClass:NSDictionary.class])[cands addObject:data[@"room"]];
        [cands addObject:data];
    }else if([data isKindOfClass:NSArray.class]&&[data count])[cands addObject:data[0]];
    for(id c in cands){
        if(![c isKindOfClass:NSDictionary.class])continue;
        for(NSString *k in @[@"room_id",@"roomId",@"roomID",@"id_str",@"id"]){
            NSString *v=[ACStr(c[k]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if(v.length&&![v isEqual:@"0"]&&!ACMaskedValue(v)
               &&[v rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location==NSNotFound)return v;
        }
    }
    return ACFindRoomID(body);
}
// 探针响应形状诊断：只报键名/条数，不报值。
static NSString *ACBodyShape(id body){
    if(![body isKindOfClass:NSDictionary.class])return @"非字典";
    id data=body[@"data"];
    if([data isKindOfClass:NSDictionary.class]){
        NSMutableArray *parts=[NSMutableArray new];
        for(NSString *k in [[data allKeys] sortedArrayUsingSelector:@selector(compare:)]){
            id v=data[k];
            if([v isKindOfClass:NSArray.class])[parts addObject:[NSString stringWithFormat:@"%@数组%lu",k,(unsigned long)[v count]]];
            else if([v isKindOfClass:NSDictionary.class])[parts addObject:[NSString stringWithFormat:@"%@字典%lu键",k,(unsigned long)[v count]]];
            else [parts addObject:k];
            if(parts.count>=14)break;
        }
        return [NSString stringWithFormat:@"data键:%@",[parts componentsJoinedByString:@","]];
    }
    if([data isKindOfClass:NSArray.class])return [NSString stringWithFormat:@"data数组%lu",(unsigned long)[data count]];
    return [NSString stringWithFormat:@"顶层键:%@",[[[body allKeys] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","]];
}
// 进房 data 深挖房管字段：只报键路径/形状不报值；similar_rooms 是推荐房跳过防噪声。
static void ACScanAdminKeys(id obj, NSString *path, NSMutableArray *found, int depth){
    if(depth>9||!obj||obj==NSNull.null||found.count>=24)return;
    if([obj isKindOfClass:NSArray.class]){ NSInteger i=0; for(id v in obj){ if(i++>=3)break; ACScanAdminKeys(v,[path stringByAppendingString:@"[]"],found,depth+1); } return; }
    if(![obj isKindOfClass:NSDictionary.class])return;
    for(NSString *k in obj){
        if(![k isKindOfClass:NSString.class]||[k isEqual:@"similar_rooms"])continue;
        id v=obj[k]; NSString *lower=k.lowercaseString;
        NSString *child=path.length?[NSString stringWithFormat:@"%@.%@",path,k]:k;
        if([lower containsString:@"admin"]||[lower containsString:@"manager"]||[lower containsString:@"moderator"]){
            NSString *shape=[v isKindOfClass:NSArray.class]?[NSString stringWithFormat:@"数组%lu",(unsigned long)[v count]]
                :[v isKindOfClass:NSDictionary.class]?[NSString stringWithFormat:@"字典%lu键",(unsigned long)[v count]]
                :[v isKindOfClass:NSNumber.class]?@"数字":[v isKindOfClass:NSString.class]?@"字符串":@"其他";
            [found addObject:[NSString stringWithFormat:@"%@:%@",child,shape]];
        }
        ACScanAdminKeys(v,child,found,depth+1);
    }
}
static NSString *ACEnterDeepDiag(id body){
    if(![body isKindOfClass:NSDictionary.class])return @"进房深挖: 非字典";
    id data=body[@"data"]; NSDictionary *room=nil; NSDictionary *user=nil;
    if([data isKindOfClass:NSDictionary.class]){
        if([data[@"data"] isKindOfClass:NSArray.class]&&[data[@"data"] count]&&[data[@"data"][0] isKindOfClass:NSDictionary.class])room=data[@"data"][0];
        if(!room&&[data[@"room"] isKindOfClass:NSDictionary.class])room=data[@"room"];
        if([data[@"user"] isKindOfClass:NSDictionary.class])user=data[@"user"];
    }
    NSMutableArray *found=[NSMutableArray new];
    ACScanAdminKeys(body,@"",found,0);
    NSArray *roomKeys=room?[[room allKeys] sortedArrayUsingSelector:@selector(compare:)]:@[];
    if(roomKeys.count>40)roomKeys=[roomKeys subarrayWithRange:NSMakeRange(0,40)];
    NSArray *userKeys=user?[[user allKeys] sortedArrayUsingSelector:@selector(compare:)]:@[];
    if(userKeys.count>30)userKeys=[userKeys subarrayWithRange:NSMakeRange(0,30)];
    return [NSString stringWithFormat:@"进房深挖: room键[%@] user键[%@] 房管键%@",
        [roomKeys componentsJoinedByString:@","],[userKeys componentsJoinedByString:@","],
        found.count?[found componentsJoinedByString:@","]:@"无"];
}

// 进房返回 room_status/status_str 定点取（诊断定性，不靠开播猜房管）。
static NSString *ACEnterRoomStatus(id body){
    id data=[body isKindOfClass:NSDictionary.class]?body[@"data"]:nil;
    NSMutableArray *cands=[NSMutableArray new];
    if([data isKindOfClass:NSDictionary.class]){
        if([data[@"data"] isKindOfClass:NSArray.class]&&[data[@"data"] count])[cands addObject:data[@"data"][0]];
        if([data[@"room"] isKindOfClass:NSDictionary.class])[cands addObject:data[@"room"]];
        [cands addObject:data];
    }else if([data isKindOfClass:NSArray.class]&&[data count])[cands addObject:data[0]];
    if([body isKindOfClass:NSDictionary.class])[cands addObject:body];
    for(id c in cands){
        if(![c isKindOfClass:NSDictionary.class])continue;
        for(NSString *k in @[@"room_status",@"room_status_str",@"status_str",@"live_status",@"live_status_str"]){
            NSString *v=ACStr(c[k]);
            if(v.length)return [NSString stringWithFormat:@"%@=%@",k,v];
        }
    }
    return @"无room_status键";
}
// 进房 room.admin_user_ids / admin_user_open_ids（及 *_str 变体）解析：数组/逗号串/数字都认，只收未打码数字ID。
static void ACCollectAdminIDs(id v, NSMutableSet *out){
    if([v isKindOfClass:NSArray.class]){ for(id x in v)ACCollectAdminIDs(x,out); return; }
    if([v isKindOfClass:NSDictionary.class]){ for(NSString *k in @[@"id_str",@"uid",@"user_id",@"id",@"open_id",@"user_open_id",@"open_id_str"])ACCollectAdminIDs(v[k],out); return; }
    NSString *t=[ACStr(v) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!t.length)return;
    for(NSString *part in [t componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",;| "] ]){
        NSString *x=[part stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" \t\n\"'[]"]];
        if(ACNumericUID(x))[out addObject:x];
    }
}
static void ACScanAdminIDLists(id obj, NSMutableSet *uids, NSMutableSet *openIDs, int depth){
    if(depth>9||!obj||obj==NSNull.null)return;
    if([obj isKindOfClass:NSArray.class]){ for(id v in obj)ACScanAdminIDLists(v,uids,openIDs,depth+1); return; }
    if(![obj isKindOfClass:NSDictionary.class])return;
    for(NSString *k in obj){
        if(![k isKindOfClass:NSString.class]||[k isEqual:@"similar_rooms"])continue;
        NSString *lower=k.lowercaseString;
        if([lower isEqual:@"admin_user_ids"]||[lower isEqual:@"admin_user_ids_str"]||[lower isEqual:@"admin_ids"]||[lower isEqual:@"room_admin_ids"])
            ACCollectAdminIDs(obj[k],uids);
        else if([lower isEqual:@"admin_user_open_ids"]||[lower isEqual:@"admin_user_open_ids_str"]||[lower isEqual:@"admin_open_ids"]||[lower isEqual:@"room_admin_open_ids"])
            ACCollectAdminIDs(obj[k],openIDs);
        else ACScanAdminIDLists(obj[k],uids,openIDs,depth+1);
    }
}
static NSNumber *ACStat(id obj, NSArray *keys, int depth){
    if(depth>6||!obj)return nil;
    if([obj isKindOfClass:NSDictionary.class]){
        for(NSString *k in keys){ NSNumber *n=ACNum(obj[k]); if(n&&n.longLongValue>0)return n; }
        for(id v in [obj allValues]){ NSNumber *n=ACStat(v,keys,depth+1); if(n)return n; }
    } else if([obj isKindOfClass:NSArray.class]){
        for(id v in obj){ NSNumber *n=ACStat(v,keys,depth+1); if(n)return n; }
    }
    return nil;
}
static NSNumber *ACStatZero(id obj, NSArray *keys, int depth){
    if(depth>6||!obj)return nil;
    if([obj isKindOfClass:NSDictionary.class]){
        for(NSString *k in keys){ NSNumber *n=ACNum(obj[k]); if(n)return n; }
        for(id v in [obj allValues]){ NSNumber *n=ACStatZero(v,keys,depth+1); if(n)return n; }
    } else if([obj isKindOfClass:NSArray.class]){
        for(id v in obj){ NSNumber *n=ACStatZero(v,keys,depth+1); if(n)return n; }
    }
    return nil;
}
static BOOL ACValidClubName(NSString *n){
    if(!n.length||n.length>64)return NO;
    // 1.0 通用名不是团名（如 club_name="粉丝"），过滤后继续找真实团名
    return ![ @[@"粉丝",@"粉丝团",@"粉丝灯牌",@"灯牌",@"团",@"粉丝牌",@"fans",@"fan",@"club"] containsObject:n.lowercaseString];
}
static NSString *ACClubName(id obj,int depth){
    if(depth>6||!obj)return @"";
    if([obj isKindOfClass:NSDictionary.class]){
        NSDictionary *ci=obj[@"club_info"];
        if([ci isKindOfClass:NSDictionary.class]){
            // 1.0 club_info.name 常为空串，团名在 fans_name；逐个取第一个非空
            for(NSString *k in @[@"fans_name",@"name",@"club_name",@"fansclub_name",@"fans_club_name",@"medal_name",@"badge_name",@"title"]){
                NSString *s=ACStr(ci[k]); if(ACValidClubName(s))return s;
            }
        }
        for(NSString *k in @[@"club_name",@"fans_name",@"fansclub_name",@"fans_club_name",@"medal_name"]){
            NSString *s=ACStr(obj[k]); if(ACValidClubName(s))return s;
        }
        // 直接传入 club_info 本身时团名常在 name（如 fans_name=粉丝 name=iyin）；
        // 只认带团统计字段的字典，避免递归时把成员 nickname 误当团名
        if(obj[@"fans_name"]||obj[@"total_fans_count"]||obj[@"active_fans_count"]||obj[@"today_new_fans_count"]){
            for(NSString *k in @[@"name",@"title",@"badge_name"]){
                NSString *s=ACStr(obj[k]); if(ACValidClubName(s))return s;
            }
        }
        for(id v in [obj allValues]){ NSString *s=ACClubName(v,depth+1); if(s.length)return s; }
    } else if([obj isKindOfClass:NSArray.class]){
        for(id v in obj){ NSString *s=ACClubName(v,depth+1); if(s.length)return s; }
    }
    return @"";
}
// 1.0 团名补星牌缓存：与星牌查询共用 dyyin.clubNameCache.v1（anchorUID->团名），
// 星牌行显示「粉丝灯牌 · 团名 · 已点亮/已熄灭」。
static void ACCacheClubName(NSString *anchor, NSString *name){
    if(!anchor.length||!ACValidClubName(name))return;
    @try{
        id saved=[DyyinPreferences() dictionaryForKey:@"dyyin.clubNameCache.v1"];
        NSMutableDictionary *cache=[saved isKindOfClass:NSDictionary.class]?[saved mutableCopy]:[NSMutableDictionary dictionary];
        if([cache[anchor] isEqual:name])return;
        cache[anchor]=name;
        if(cache.count>600)[cache removeObjectsForKeys:[cache.allKeys subarrayWithRange:NSMakeRange(0,cache.count-600)]];
        [DyyinPreferences() setObject:cache forKey:@"dyyin.clubNameCache.v1"];
    }@catch(__unused NSException *e){}
}

// 1.0 消费等级：pay_grade.level 常被和谐成0，真实等级在 badge_image_list 的
// new_user_grade_level_v1_<等级>.png 里；无真实数据返回nil，行上不显示Lv.0。
static NSNumber *ACBadgePayLevel(id obj,int depth){
    if(depth>5||!obj)return nil;
    if([obj isKindOfClass:NSString.class]){
        NSRange r=[obj rangeOfString:@"new_user_grade_level_v1_"];
        if(r.location==NSNotFound)r=[obj rangeOfString:@"user_grade_level_v1_"];
        if(r.location!=NSNotFound){
            NSString *tail=[obj substringFromIndex:r.location+r.length];
            NSInteger v=[tail integerValue];
            if(v>0&&v<=1000)return @(v);
        }
        return nil;
    }
    if([obj isKindOfClass:NSDictionary.class]){ for(id v in [obj allValues]){ NSNumber *n=ACBadgePayLevel(v,depth+1); if(n)return n; } }
    else if([obj isKindOfClass:NSArray.class]){ for(id v in obj){ NSNumber *n=ACBadgePayLevel(v,depth+1); if(n)return n; } }
    return nil;
}
// 1.0 等级->钻石区间表：与星牌 payGrade.thisGradeMin/MaxDiamond 同源锚点
// （实测 35:23~30万 39:62~76万 42:110~130万 45:190~220万 46:220~260万
//  52:590~690万 66:5100~5900万），锚点间几何插值；成员接口不给 min/max 时按等级补，行上标「约」。
static const long long ACPayThresholds[]={0,1,7,16,29,45,66,90,132,175,243,320,421,573,732,971,1300,1700,2200,2900,3800,5200,6600,8700,11000,15000,21000,26000,34000,44000,60000,70000,100000,130000,170000,230000,300000,380000,490000,620000,760000,910000,1100000,1300000,1600000,1900000,2200000,2600000,3100000,3600000,4300000,5000000,5900000,6900000,8000000,9400000,11000000,13000000,15000000,17000000,20000000,24000000,28000000,32000000,37000000,44000000,51000000,59000000,67000000,75000000,85000000,96000000,110000000,120000000,140000000,160000000};
static NSNumber *ACLevelFromScore(long long score){
    if(score<=0)return nil;
    NSInteger lv=0; for(NSInteger i=1;i<76;i++){ if(score>=ACPayThresholds[i])lv=i; else break; }
    return lv>0?@(lv):nil;
}
static NSNumber *ACPayLevel(NSDictionary *user, NSDictionary *pg){
    NSNumber *badge=ACBadgePayLevel(ACFirst(user,@[@"badge_image_list_v2",@"badge_image_list",@"media_badge_image_list",@"badge_list",@"badges",@"medal_image_list"]),0);
    if(!badge)badge=ACBadgePayLevel(user,0);
    if(badge&&badge.integerValue>0)return badge;
    NSNumber *lv=ACNum(ACFirst(pg,@[@"level",@"pay_level",@"payLevel",@"grade_level",@"current_level",@"wealth_level"]));
    if(!lv)lv=ACNum(ACFirst(user,@[@"pay_level",@"consume_level",@"grade_level",@"consume_diamond_level",@"pay_grade_level",@"wealth_level",@"rich_level",@"level"]));
    // experience / pay_scores 变体：字典取 level，数值当累计分反查等级
    for(NSString *k in @[@"experience",@"pay_scores",@"pay_score_info",@"grade_info"]){
        if(lv&&lv.integerValue>0)break;
        id v=user[k];
        if([v isKindOfClass:NSDictionary.class]){
            lv=ACNum(ACFirst(v,@[@"level",@"pay_level",@"grade_level",@"current_level",@"wealth_level"]));
            if(!lv||lv.integerValue<=0)lv=ACLevelFromScore([ACNum(ACFirst(v,@[@"score",@"pay_score",@"total_score",@"diamond",@"total_diamond"])) longLongValue]);
        } else if([v isKindOfClass:NSArray.class]){
            for(id e in v){ if([e isKindOfClass:NSDictionary.class]){ lv=ACNum(ACFirst(e,@[@"level",@"pay_level",@"grade_level"])); if(lv&&lv.integerValue>0)break; } }
        } else if(v){ lv=ACLevelFromScore([ACNum(v) longLongValue]); }
    }
    if(!lv||lv.integerValue<=0)lv=ACLevelFromScore([ACNum(ACFirst(user,@[@"pay_score",@"payScore",@"total_recharge_diamond_count"])) longLongValue]);
    if(lv&&lv.integerValue>0&&lv.integerValue<=1000)return lv;
    return nil; // 0/无数据=未知，不显示Lv.0
}

// 会员/星守护全字段深挖：成员行所有嵌套递归扫（fans_club.data.user_guard_status/
// guard_expired_time、user_info.subscribe/top_vip_no、user_fansclub_info.biz_extra、
// badge_image_list 徽章图、subscribe/member/guard 容器等）。
// 正证据（状态>0/等级>0/到期未过/非灰徽章）显真实状态；明确 0/已过期显未加入/未开通；
// 无任何证据显待确认，绝不再默认未加入/未开通。top_vip_no 是平台 VIP 编号，只记样本不冒充专属会员。
static double ACTimestamp(id v){
    double x=[ACStr(v) doubleValue];
    if(x>=1e12)x/=1000.0;
    return (x>1e9&&x<4102444800.0)?x:0;
}
static NSNumber *ACFlagNum(id v){
    if([v isKindOfClass:NSNumber.class])return @([v boolValue]);
    if([v isKindOfClass:NSString.class]){
        NSString *t=[v lowercaseString];
        if([@[@"true",@"yes",@"y"] containsObject:t])return @YES;
        if([@[@"false",@"no",@"n"] containsObject:t])return @NO;
        if(t.length&&[t rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location==NSNotFound)
            return @([t longLongValue]>0);
    }
    return nil;
}
static void ACScanRelation(id obj, NSMutableDictionary *out, NSString *path, BOOL inM, BOOL inG, int depth){
    if(depth>8||!obj||obj==NSNull.null)return;
    if([obj isKindOfClass:NSArray.class]){
        for(id v in obj)ACScanRelation(v,out,path,inM,inG,depth+1);
        return;
    }
    if([obj isKindOfClass:NSString.class]){
        NSString *t=obj;
        NSString *trim=[t stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if([trim hasPrefix:@"{"]||[trim hasPrefix:@"["]){ // biz_extra 等 JSON 字符串
            id parsed=[NSJSONSerialization JSONObjectWithData:[trim dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            if(parsed){ ACScanRelation(parsed,out,path,inM,inG,depth+1); return; }
        }
        NSString *lower=t.lowercaseString;
        NSString *pl=path.lowercaseString;
        BOOL badgePath=[pl containsString:@"badge"]||[pl containsString:@"medal"]||[pl containsString:@"icon"]||[pl containsString:@"uri"]||[pl containsString:@"url"];
        BOOL guardBadgeText=[lower containsString:@"star_guard"]||[lower containsString:@"starguard"]
            ||[lower containsString:@"guard_badge"]||[lower containsString:@"guardian_badge"]
            ||[lower containsString:@"fans_guard"]||[lower containsString:@"guard_advanced"]
            ||[t containsString:@"星守护"];
        if(badgePath&&![lower containsString:@"gray"]&&![lower containsString:@"grey"]){
            if(guardBadgeText){
                // 接口真实徽章图只作已开通证据+图标本身：绝不从 uri 数字提取/显示等级（防串级，如灯牌16显守护Lv20）
                out[@"guardianBadge"]=@YES;
                NSString *gurl=[t hasPrefix:@"http"]?t:nil;
                if(!gurl&&[t containsString:@"/"]&&([t hasSuffix:@".png"]||[t containsString:@".png~"]))
                    gurl=[NSString stringWithFormat:@"https://p3-webcast.douyinpic.com/img/%@~tplv-obj.image",[t hasPrefix:@"/"]?[t substringFromIndex:1]:t];
                if(gurl&&!out[@"guardianBadgeURL"]){ out[@"guardianBadgeURL"]=gurl; out[@"guardianBadgeSource"]=@"接口图"; }
            }else if([lower containsString:@"subscribe"]||[t containsString:@"专属会员"]){
                out[@"memberBadge"]=@YES;
                if([t hasPrefix:@"http"]&&!out[@"memberBadgeURL"])out[@"memberBadgeURL"]=t;
                if([lower containsString:@"year"]||[lower containsString:@"annual"]||[t containsString:@"年会"])out[@"memberAnnual"]=@YES;
            }
        }
        return;
    }
    if(![obj isKindOfClass:NSDictionary.class])return;
    NSDictionary *d=obj;
    // 徽章字典：uri/url 命中时 content.level 即会员/守护等级
    {
        NSMutableArray *texts=[NSMutableArray new];
        for(NSString *k in @[@"uri",@"url",@"image_url",@"icon",@"alternative_text",@"alternativeText",@"name",@"text"])if([d[k] isKindOfClass:NSString.class])[texts addObject:d[k]];
        id urls=ACFirst(d,@[@"url_list",@"urlList",@"URLListArray"]);
        if([urls isKindOfClass:NSArray.class])for(id u in urls)if([u isKindOfClass:NSString.class])[texts addObject:u];
        NSString *probe=[[texts componentsJoinedByString:@" "] lowercaseString];
        id content=[d[@"content"] isKindOfClass:NSDictionary.class]?d[@"content"]:nil;
        NSNumber *cl=ACNum(ACFirst(content,@[@"level",@"member_level",@"guard_level"]));
        if(probe.length&&![probe containsString:@"gray"]&&![probe containsString:@"grey"]){
            NSString *badgeURL=nil;
            for(NSString *t in texts)if([t hasPrefix:@"http"]){ badgeURL=t; break; }
            if(!badgeURL)for(NSString *t in texts)if([t containsString:@"/"]&&([t hasSuffix:@".png"]||[t containsString:@".png~"])){
                badgeURL=[NSString stringWithFormat:@"https://p3-webcast.douyinpic.com/img/%@~tplv-obj.image",[t hasPrefix:@"/"]?[t substringFromIndex:1]:t]; break; }
            BOOL guardProbe=[probe containsString:@"star_guard"]||[probe containsString:@"starguard"]
                ||[probe containsString:@"guard_badge"]||[probe containsString:@"guardian_badge"]
                ||[probe containsString:@"fans_guard"]||[probe containsString:@"guard_advanced"];
            if(guardProbe){ out[@"guardianBadge"]=@YES;
                // 只用接口徽章图本身作图标，content.level/uri 数字绝不提取为守护等级
                if(badgeURL&&!out[@"guardianBadgeURL"]){ out[@"guardianBadgeURL"]=badgeURL; out[@"guardianBadgeSource"]=@"接口图"; } }
            else if([probe containsString:@"subscribe"]){ out[@"memberBadge"]=@YES; if(cl&&cl.integerValue>0&&cl.integerValue<=1000)out[@"memberLevel"]=cl;
                if(badgeURL&&!out[@"memberBadgeURL"])out[@"memberBadgeURL"]=badgeURL; }
        }
    }
    for(NSString *k in d){
        if(![k isKindOfClass:NSString.class])continue;
        id v=d[k];
        NSString *lower=k.lowercaseString;
        NSString *childPath=path.length?[NSString stringWithFormat:@"%@.%@",path,k]:k;
        BOOL childM=inM||[lower containsString:@"subscribe"]||[lower containsString:@"subscription"]
            ||[lower isEqual:@"member"]||([lower hasPrefix:@"member_"]&&![lower isEqual:@"member_info"]&&![lower isEqual:@"member_list"])||[lower hasSuffix:@"_member"]
            ||[lower containsString:@"member_entrance"]||[lower containsString:@"memberentrance"];
        BOOL childG=inG||[lower containsString:@"guard"]||[lower containsString:@"guardian"];
        // 明确会员状态字段
        if([@[@"is_member",@"ismember",@"member_status",@"memberstatus",@"subscribe_status",@"subscribestatus",
              @"is_subscribe",@"issubscribe",@"is_subscribed",@"issubscribed",@"is_vip_member"] containsObject:lower]
           ||([lower isEqual:@"subscribe"]&&![v isKindOfClass:NSDictionary.class]&&![v isKindOfClass:NSArray.class])){
            NSNumber *f=ACFlagNum(v);
            if(f){ out[@"memberSeen"]=@YES; if(f.boolValue)out[@"memberFlag"]=@YES; else if(!out[@"memberFlag"])out[@"memberFlag"]=@NO;
                   [out[@"memberPaths"] addObject:[NSString stringWithFormat:@"%@=%@",childPath,ACStr(v)]]; }
            continue;
        }
        // 明确星守护状态字段（fans_club.data.user_guard_status 在此命中）
        if([@[@"user_guard_status",@"userguardstatus",@"guard_status",@"guardstatus",@"is_guardian",@"isguardian",
              @"guardian_status",@"is_sign_up_guard",@"sign_up_guard",@"issignupguard",@"star_guard_status"] containsObject:lower]){
            NSNumber *f=ACFlagNum(v);
            if(f){ out[@"guardianSeen"]=@YES; if(f.boolValue)out[@"guardianFlag"]=@YES; else if(!out[@"guardianFlag"])out[@"guardianFlag"]=@NO;
                   [out[@"guardianPaths"] addObject:[NSString stringWithFormat:@"%@=%@",childPath,ACStr(v)]]; }
            continue;
        }
        if([lower isEqual:@"top_vip_no"]||[lower isEqual:@"vip_no"]||[lower isEqual:@"topvipno"]){
            if(ACStr(v).length){ out[@"topVipNo"]=ACStr(v); [out[@"memberPaths"] addObject:[NSString stringWithFormat:@"%@=%@(平台VIP,不作专属会员证据)",childPath,ACStr(v)]]; }
            continue;
        }
        // 等级
        if([@[@"member_level",@"memberlevel",@"subscribe_level",@"subscribelevel",@"subscription_level"] containsObject:lower]
           ||(childM&&[lower isEqual:@"level"])){
            NSNumber *n=ACNum(v);
            if(n){ out[@"memberSeen"]=@YES; if(n.integerValue>0&&n.integerValue<=1000)out[@"memberLevel"]=n;
                   [out[@"memberPaths"] addObject:[NSString stringWithFormat:@"%@=%@",childPath,ACStr(v)]]; }
            continue;
        }
        if([@[@"guardian_level",@"guardianlevel",@"guard_level",@"guardlevel",@"star_guard_level"] containsObject:lower]
           ||(childG&&[lower isEqual:@"level"])){
            NSNumber *n=ACNum(v);
            if(n){ out[@"guardianSeen"]=@YES; if(n.integerValue>0&&n.integerValue<=1000){ out[@"guardianLevel"]=n; out[@"guardianLevelSource"]=childPath; }
                   [out[@"guardianPaths"] addObject:[NSString stringWithFormat:@"%@=%@",childPath,ACStr(v)]]; }
            continue;
        }
        // 到期/开通时间
        BOOL expireKey=[@[@"expire_time",@"expiretime",@"end_time",@"endtime",@"valid_until",@"expire_at",
                          @"guard_expired_time",@"guardexpiredtime",@"guard_expire_time",@"subscribe_expire_time",
                          @"member_expire_time"] containsObject:lower];
        if(expireKey&&(childM||childG||[lower containsString:@"guard"]||[lower containsString:@"subscribe"]||[lower containsString:@"member"])){
            double ts=ACTimestamp(v);
            BOOL guardSide=childG||[lower containsString:@"guard"];
            if(guardSide){ out[@"guardianSeen"]=@YES; if(ts>0)out[@"guardianExpire"]=@(ts);
                [out[@"guardianPaths"] addObject:[NSString stringWithFormat:@"%@=%@",childPath,ACStr(v)]]; }
            else{ out[@"memberSeen"]=@YES; if(ts>0)out[@"memberExpire"]=@(ts);
                [out[@"memberPaths"] addObject:[NSString stringWithFormat:@"%@=%@",childPath,ACStr(v)]]; }
            continue;
        }
        BOOL startKey=[@[@"start_time",@"starttime",@"subscribe_time",@"open_time",@"join_time",@"begin_time",
                         @"guard_start_time",@"member_start_time"] containsObject:lower];
        if(startKey&&(childM||childG)){
            double ts=ACTimestamp(v);
            if(ts>0){ if(childG)out[@"guardianStart"]=@(ts); else out[@"memberStart"]=@(ts); }
            continue;
        }
        // 守护天数
        if(childG&&([lower containsString:@"day"]||[lower isEqual:@"duration"])){
            NSNumber *n=ACNum(v);
            if(n&&n.integerValue>0&&n.integerValue<=100000){
                if([lower containsString:@"total"])out[@"guardianTotalDays"]=n; else out[@"guardianDays"]=n;
                out[@"guardianSeen"]=@YES;
            }
            continue;
        }
        // 会员类型文案
        if(childM&&[@[@"subscribe_type_name",@"type_name",@"period_name",@"package_name",@"buy_type_name",@"duration_name"] containsObject:lower]){
            NSString *t=[ACStr(v) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if(t.length&&t.length<=32){ out[@"memberTypeText"]=t; out[@"memberSeen"]=@YES; }
            continue;
        }
        // 容器内通用状态
        if((childM||childG)&&[@[@"status",@"open",@"is_open",@"enabled",@"active",@"is_active"] containsObject:lower]
           &&![v isKindOfClass:NSDictionary.class]&&![v isKindOfClass:NSArray.class]){
            NSNumber *f=ACFlagNum(v);
            if(f){
                if(childG&&!childM){ out[@"guardianSeen"]=@YES; if(f.boolValue)out[@"guardianFlag"]=@YES; else if(!out[@"guardianFlag"])out[@"guardianFlag"]=@NO; }
                else if(childM){ out[@"memberSeen"]=@YES; if(f.boolValue)out[@"memberFlag"]=@YES; else if(!out[@"memberFlag"])out[@"memberFlag"]=@NO; }
            }
            continue;
        }
        ACScanRelation(v,out,childPath,childM,childG,depth+1);
    }
}
static NSDictionary *ACRelationEvidence(NSDictionary *row){
    NSMutableDictionary *out=[NSMutableDictionary dictionaryWithDictionary:@{
        @"memberPaths":[NSMutableArray new],@"guardianPaths":[NSMutableArray new]}];
    ACScanRelation(row,out,@"",NO,NO,0);
    double now=NSDate.date.timeIntervalSince1970;
    BOOL mPos=[out[@"memberFlag"] boolValue]||[out[@"memberBadge"] boolValue]
        ||[out[@"memberLevel"] integerValue]>0||[out[@"memberExpire"] doubleValue]>now;
    BOOL mNeg=!mPos&&([out[@"memberFlag"] isEqual:@NO]
        ||([out[@"memberExpire"] doubleValue]>0&&[out[@"memberExpire"] doubleValue]<=now));
    BOOL gPos=[out[@"guardianFlag"] boolValue]||[out[@"guardianBadge"] boolValue]
        ||[out[@"guardianLevel"] integerValue]>0||[out[@"guardianExpire"] doubleValue]>now;
    BOOL gNeg=!gPos&&([out[@"guardianFlag"] isEqual:@NO]
        ||([out[@"guardianExpire"] doubleValue]>0&&[out[@"guardianExpire"] doubleValue]<=now));
    NSMutableDictionary *r=[NSMutableDictionary new];
    r[@"memberState"]=mPos?@"member":mNeg?@"not_member":@"unknown";
    r[@"guardianState"]=gPos?@"guardian":gNeg?@"not_guardian":@"unknown";
    for(NSString *k in @[@"memberLevel",@"memberExpire",@"memberStart",@"memberTypeText",@"memberAnnual",@"memberBadgeURL",
                         @"guardianExpire",@"guardianStart",@"guardianDays",@"guardianTotalDays",@"topVipNo"])
        if(out[k])r[k]=out[k];
    // 星守护等级只认明确 guard 字段（guardian_level/guard_level/star_guard_level/guard 容器内 level），无来源不带等级，行内不显示 Lv
    if(out[@"guardianLevel"]&&[ACStr(out[@"guardianLevelSource"]) length]){ r[@"guardianLevel"]=out[@"guardianLevel"]; r[@"guardianLevelSource"]=out[@"guardianLevelSource"]; }
    // 星守护图标用之前那种带星旋纹的星守护徽章图：只认接口 star_guard 徽章图
    // （蓝色爱心等非 star_guard 接口图不用）；缺失按等级拼官方 star_guard_advanced 图；
    // 无明确等级时行内按灯牌等级拼。不要灯牌爱心胶囊、不要蓝色爱心、不要紫盾，不显示假 Lv。
    if(gPos&&out[@"guardianBadgeURL"]&&[ACStr(out[@"guardianBadgeURL"]).lowercaseString containsString:@"star_guard"]){
        r[@"guardianBadgeURL"]=out[@"guardianBadgeURL"]; r[@"guardianBadgeSource"]=@"接口star_guard徽章图"; }
    if(gPos&&!r[@"guardianBadgeURL"]&&[r[@"guardianLevel"] integerValue]>0){
        r[@"guardianBadgeURL"]=[NSString stringWithFormat:@"https://p3-webcast.douyinpic.com/img/webcast/star_guard_advanced_badge_%ld_xmp.png~tplv-obj.image",(long)[r[@"guardianLevel"] integerValue]];
        r[@"guardianBadgeSource"]=@"官方star_guard拼图";
    }
    r[@"memberEvidence"]=[out[@"memberPaths"] componentsJoinedByString:@","];
    r[@"guardianEvidence"]=[out[@"guardianPaths"] componentsJoinedByString:@","];
    return r;
}


// 管理身份只认明确字段（is_admin/is_manager/房管类标记、管理类型、角色文案含管理/房管），
// 通用 identity_type 不单独作证据，防把会员身份误标成管理。无证据 admin=NO，行内不显示。
static NSDictionary *ACAdminInfo(NSDictionary *row, NSDictionary *user, NSDictionary *club){
    NSMutableArray *evidence=[NSMutableArray new]; NSString *label=@"";
    NSArray *dicts=@[row?:@{},club?:@{},user?:@{}];
    NSArray *boolKeys=@[@"is_admin",@"is_manager",@"is_room_admin",@"is_live_admin",@"is_fansclub_admin",@"is_fans_club_admin",@"admin",@"manager",@"room_admin",@"live_admin"];
    for(NSDictionary *d in dicts)for(NSString *k in boolKeys){
        id v=d[k]; if(!v||v==NSNull.null)continue;
        if(([v isKindOfClass:NSNumber.class]||[v isKindOfClass:NSString.class])&&[v boolValue]){ [evidence addObject:[NSString stringWithFormat:@"%@=1",k]];
            if(!label.length&&([k containsString:@"room"]||[k containsString:@"live"]))label=@"房管"; }
    }
    for(NSDictionary *d in dicts)for(NSString *k in @[@"admin_type",@"manager_type",@"room_admin_type",@"live_admin_type"]){
        NSNumber *n=ACNum(d[k]); if(n&&n.integerValue>0){ [evidence addObject:[NSString stringWithFormat:@"%@=%@",k,n]];
            if(!label.length&&([k containsString:@"room"]||[k containsString:@"live"]))label=@"房管"; }
    }
    for(NSDictionary *d in dicts)for(NSString *k in @[@"admin_name",@"manager_name",@"role_name",@"identity_name",@"admin_title",@"manager_title"]){
        NSString *t=[ACStr(d[k]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(t.length&&t.length<=16&&([t containsString:@"管理"]||[t containsString:@"房管"])){
            [evidence addObject:[NSString stringWithFormat:@"%@=%@",k,t]]; if(!label.length)label=t;
        }
    }
    // user.fans_club.data 等嵌套里也可能带管理标记
    NSDictionary *fc=[user[@"fans_club"] isKindOfClass:NSDictionary.class]?user[@"fans_club"]:nil;
    NSDictionary *fcData=[fc[@"data"] isKindOfClass:NSDictionary.class]?fc[@"data"]:nil;
    if(fcData&&fcData!=club){
        NSDictionary *nested=ACAdminInfo(nil,nil,fcData);
        if([nested[@"admin"] boolValue]){ [evidence addObjectsFromArray:nested[@"adminEvidenceList"]?:@[]];
            if(!label.length)label=ACStr(nested[@"adminText"]); }
    }
    BOOL admin=evidence.count>0;
    return @{@"admin":@(admin),@"adminText":admin?(label.length?label:@"管理"):@"",
             @"adminEvidence":[evidence componentsJoinedByString:@","],@"adminEvidenceList":evidence};
}
static BOOL ACCollectAllowNoLevel=NO; // 备用数据源（守护排行等）行可能无灯牌等级，允许无等级行，缺字段留空不编造
static void ACCollect(id obj, NSMutableArray *out, NSMutableSet *seen, int depth, NSString *fallbackKey){
    if(depth>7||!obj||out.count>500)return;
    if([obj isKindOfClass:NSArray.class]){ for(id v in obj)ACCollect(v,out,seen,depth+1,fallbackKey); return; }
    if(![obj isKindOfClass:NSDictionary.class])return;
    NSDictionary *d=obj;
    // 过滤 club_info 伪成员：团信息本身不是成员（有团名+anchor_id、无用户字段）
    if(d[@"club_info"]&&!d[@"user_info"]&&!d[@"user"]){ ACCollect(d[@"data"],out,seen,depth+1,fallbackKey); return; }
    BOOL looksClubInfo=(d[@"club_name"]||d[@"fansclub_name"])&&d[@"anchor_id"]&&!d[@"nickname"]&&!d[@"unique_id"]&&!d[@"user_info"]&&!d[@"user"];
    if(looksClubInfo)return;
    NSDictionary *user=ACExtractUserInfo(d)?:d; // 深层容器（限深4）也认，防资料埋深漏行
    NSDictionary *club=[d[@"user_fansclub_info"] isKindOfClass:NSDictionary.class]?d[@"user_fansclub_info"]:
        [d[@"user_fans_club_info"] isKindOfClass:NSDictionary.class]?d[@"user_fans_club_info"]:
        [d[@"fansclub_info"] isKindOfClass:NSDictionary.class]?d[@"fansclub_info"]:
        [d[@"fans_club"] isKindOfClass:NSDictionary.class]?d[@"fans_club"]:d;
    if([club[@"data"] isKindOfClass:NSDictionary.class])club=club[@"data"];
    NSString *name=ACNameFromUser(user); // mystery_man=1 不强制打码，接口给真名就显示真名
    NSNumber *level=ACNum(ACFirst(club,@[@"level",@"fansclub_level",@"medal_level",@"badge_level",@"fans_level"]));
    NSString *handle0=ACHandleFromUser(user);
    if(name.length&&((level&&level.integerValue>0)||ACCollectAllowNoLevel)){
        NSDictionary *ident=ACExtractIdentity(user);
        NSArray *altUIDs=ident[@"altUIDs"];
        NSString *uid=ident[@"uid"]; // 只认显式校验uid，altUIDs不直接firstObject
        NSString *sec=ident[@"sec_uid"];
        // 去重键：sec_uid > 真实uid > 头像 > 真实抖音号 > 页内索引（脱敏111111/N***不再塌缩）
        NSString *key=nil;
        if(ACValidSecUID(sec))key=[@"sec:" stringByAppendingString:sec];
        else if(ACNumericUID(uid))key=[@"uid:" stringByAppendingString:uid];
        else if(ACAvatarKeyFromUser(user,club).length)key=[@"av:" stringByAppendingString:ACAvatarKeyFromUser(user,club)];
        else if(handle0.length&&![handle0 isEqual:@"111111"])key=[@"h:" stringByAppendingString:handle0];
        else key=fallbackKey.length?fallbackKey:[NSString stringWithFormat:@"idx:%lu",(unsigned long)seen.count];
        if(![seen containsObject:key]){
            [seen addObject:key];
            NSNumber *status=ACNum(ACFirst(club,@[@"status",@"user_fans_club_status",@"userFansClubStatus",@"fansclub_status",@"light_status"]));
            BOOL lit=status&&status.integerValue==1; // 1=已点亮 2=已熄灭（与星牌判定一致）
            id lightFlag=ACFirst(club,@[@"is_light",@"is_lighted",@"lighted",@"has_light_up",@"is_light_up"]);
            BOOL litKnown=status!=nil||lightFlag!=nil; // 备用源无亮灭字段时标待确认，不编造已熄灭
            if(lightFlag)lit=[lightFlag boolValue];
            NSString *avatar=@"";
            id av=ACFirst(user,@[@"avatar_thumb",@"avatar_medium",@"avatar_larger",@"avatar"]);
            if([av isKindOfClass:NSDictionary.class]){ id list=ACFirst(av,@[@"url_list",@"urlList"]); if([list isKindOfClass:NSArray.class]&&[list count])avatar=ACStr(list[0]); }
            else avatar=ACStr(av);
            NSDictionary *adminInfo=ACAdminInfo(d,user,club);
            NSDictionary *pg=[user[@"pay_grade"] isKindOfClass:NSDictionary.class]?user[@"pay_grade"]:[user[@"payGrade"] isKindOfClass:NSDictionary.class]?user[@"payGrade"]:@{};
            NSNumber *payLevel=ACPayLevel(user,pg);
            NSNumber *payMin=ACNum(ACFirst(pg,@[@"this_grade_min_diamond",@"thisGradeMinDiamond",@"min_diamond",@"grade_min_diamond",@"minDiamond"]));
            NSNumber *payMax=ACNum(ACFirst(pg,@[@"this_grade_max_diamond",@"thisGradeMaxDiamond",@"max_diamond",@"grade_max_diamond",@"maxDiamond"]));
            if((!payMin||payMin.longLongValue<=0)&&payLevel&&payLevel.integerValue>=1&&payLevel.integerValue<76){
                payMin=@(ACPayThresholds[payLevel.integerValue]);
                payMax=@(ACPayThresholds[payLevel.integerValue+1]); // 按等级查区间表补金额行
            }
            NSDictionary *rel=ACRelationEvidence(d); // 全行深挖会员/星守护，无证据待确认不默认未加入/未开通
            NSMutableDictionary *memberRow=[@{@"name":name,@"uid":uid,@"altUIDs":altUIDs,@"key":key,@"secUID":sec,@"payLevel":payLevel?:@(-1),
                @"payDiamondMin":payMin?:@0,
                @"payDiamondMax":payMax?:@0,
                @"payDiamond":ACNum(ACFirst(user,@[@"total_recharge_diamond_count",@"totalRechargeDiamondCount"]))?:@0,
                @"member":@([rel[@"memberState"] isEqual:@"member"]),@"guardian":@([rel[@"guardianState"] isEqual:@"guardian"]),
                @"handle":handle0,
                @"mysteryMan":@([ACStr(user[@"mystery_man"]) integerValue]!=0),
                @"fans":ACNum(ACFirst(user,@[@"follower_count",@"fans_count",@"followerCount"]))?:@0,
                @"level":level?:@0,@"lit":@(lit),@"litKnown":@(litKnown),@"avatar":avatar,@"avatarKey":ACAvatarKeyFromUser(user,club),@"avatarKeys":ACAvatarKeysFromUser(user,club),@"admin":adminInfo[@"admin"],@"adminText":adminInfo[@"adminText"],@"adminEvidence":adminInfo[@"adminEvidence"],@"openID":ident[@"user_open_id"]?:@"",@"identityValid":ident[@"identity_valid"],@"noValidID":@(![ident[@"identity_valid"] boolValue])} mutableCopy];
            [memberRow addEntriesFromDictionary:rel];
            [memberRow addEntriesFromDictionary:ACClubBadgeInfo(d,user,club)]; // 接口真实灯牌徽章图+红色判定
            [memberRow addEntriesFromDictionary:ACIntimacyInfo(club)]; // 亲密度原值（名册行优先，合并时不被池覆盖）
            ACMergeRoomAdminInto(memberRow,d);
            ACApplyRoleInfo(memberRow,d,user); // 直播间房管深挖（嵌套字段/徽章文案）
            NSDictionary *layers=ACParseClubRow(d,@"");
            memberRow[@"memberRecord"]=layers[@"memberRecord"];
            memberRow[@"identity"]=layers[@"identity"];
            memberRow[@"profile"]=layers[@"profile"];
            memberRow[@"profileState"]=layers[@"state"];
            [out addObject:memberRow];
        }
        return;
    }
    for(id v in [d allValues])ACCollect(v,out,seen,depth+1,fallbackKey);
}

// native 搜索返回的是模型对象数组（非字典），旧 extractRealRows 只认字典导致提取0行。
// 把模型对象按常见字段名转成 user_info 形状字典再走同一提取；只读公开字段，不碰登录态。
static id ACModelValue(id obj, NSArray *keys){
    for(NSString *k in keys){ @try{ id v=[obj valueForKey:k]; if(v&&v!=NSNull.null)return v; }@catch(__unused NSException *e){} }
    return nil;
}
static NSDictionary *ACModelUserDict(id obj){
    if([obj isKindOfClass:NSDictionary.class])return obj;
    if(!obj||[obj isKindOfClass:NSString.class]||[obj isKindOfClass:NSNumber.class]||[obj isKindOfClass:NSArray.class])return nil;
    NSString *name=ACStr(ACModelValue(obj,@[@"nickname",@"nickName",@"name"]));
    if(!name.length)return nil;
    NSMutableDictionary *u=[NSMutableDictionary new];
    u[@"nickname"]=name;
    NSString *handle=ACStr(ACModelValue(obj,@[@"unique_id",@"uniqueId",@"display_id",@"displayId",@"short_id",@"shortId"]));
    if(handle.length)u[@"unique_id"]=handle;
    NSString *sec=ACStr(ACModelValue(obj,@[@"sec_uid",@"secUid",@"sec_user_id"]));
    if(sec.length)u[@"sec_uid"]=sec;
    NSString *uid=ACStr(ACModelValue(obj,@[@"id_str",@"uid",@"user_id",@"userID"]));
    if(uid.length)u[@"id_str"]=uid;
    for(NSString *k in @[@"avatar_thumb",@"avatarThumb",@"avatar_medium",@"avatarMedium",@"avatar_larger",@"avatarLarger",@"avatar"]){
        id av=ACModelValue(obj,@[k]); if(!av)continue;
        if([av isKindOfClass:NSDictionary.class]){ u[@"avatar_thumb"]=av; break; }
        if([av isKindOfClass:NSString.class]&&[av length]){ u[@"avatar_thumb"]=@{@"url_list":@[av]}; break; }
        id list=ACModelValue(av,@[@"url_list",@"urlList",@"urls"]);
        NSString *uri=ACStr(ACModelValue(av,@[@"uri",@"url"]));
        if([list isKindOfClass:NSArray.class]&&[list count]){ u[@"avatar_thumb"]=@{@"url_list":list,@"uri":uri?:@""}; break; }
        if(uri.length){ u[@"avatar_thumb"]=@{@"uri":uri}; break; }
    }
    return @{@"user_info":u};
}
static id ACNormalizeBody(id obj,int depth){
    if(depth>5||!obj)return obj;
    if([obj isKindOfClass:NSArray.class]){
        NSMutableArray *out=[NSMutableArray new];
        for(id v in obj){ id n=ACNormalizeBody(v,depth+1); if(n)[out addObject:n]; }
        return out;
    }
    if([obj isKindOfClass:NSDictionary.class]){
        NSMutableDictionary *out=[NSMutableDictionary new];
        for(id k in obj)out[k]=ACNormalizeBody(obj[k],depth+1)?:NSNull.null;
        return out;
    }
    if([obj isKindOfClass:NSString.class]||[obj isKindOfClass:NSNumber.class])return obj;
    return ACModelUserDict(obj);
}

// 1.1.3 提速：native分页1.5秒/页（旧版1.2秒节奏量级）、每轮1000位暂停；web节奏不动、风控即停不变
static const double ACPagingInterval=1.2; // 1.1.4 native旧节奏1.2秒/页，首屏后首翻只等0.3秒
static const NSInteger ACPagingRound=1000;
@interface DyyinAnchorClubVCV103 : UITableViewController
@property(nonatomic,strong) UITextField *field;
@property(nonatomic,strong) UILabel *totalNum,*litNum,*todayNum,*totalCap,*overviewLabel,*statusLabel;
@property(nonatomic,strong) NSMutableArray *members,*diag;
@property(nonatomic,strong) DyyinFansServiceV103 *service;
@property(nonatomic,copy) NSString *anchorUID,*anchorSecUID,*clubName,*anchorName,*anchorHandle,*anchorRoom,*anchorWebRID,*bestPath,*clubID,*clubIDSource,*roomIDSource,*clubFallbackReason,*roomFallbackReason,*liveStateText;
@property(nonatomic,strong) NSDictionary *bestParams; @property(nonatomic) BOOL probed;
@property(nonatomic) NSInteger offset; @property(nonatomic) BOOL loading,hasMore;
@property(nonatomic,strong) NSNumber *total,*litCount,*todayNew;
@property(nonatomic) NSInteger rawTotal,dedupDropped;
@property(nonatomic,strong) NSMutableArray *fieldKeys;
@property(nonatomic,copy) NSString *bestType,*bestSource,*bestChannel,*maskSummary;
@property(nonatomic) NSInteger autoLimit,lastPageRaw; @property(nonatomic) BOOL pausedByLimit,lastOK;
@property(nonatomic,strong) NSMutableSet *backfillTried; @property(nonatomic,strong) NSMutableArray *backfillQueue,*backfillServices;
@property(nonatomic) NSInteger backfillActive,queryGen,droppedCallbacks; @property(nonatomic) BOOL emptyRetried,awaitingRetry,rateLimited;
@property(nonatomic,strong) UIButton *detectBtn,*searchBtn; @property(nonatomic) BOOL detecting,querying; @property(nonatomic,copy) NSString *lastDetectText;
@property(nonatomic,copy) NSString *memberSource,*rosterSource; @property(nonatomic) BOOL fallbackTried;
@property(nonatomic,strong) NSMutableSet *webClients;
@property(nonatomic) NSInteger bfOK,bfFail,bfNoID,bfEnqueued,bfCacheHit,bfRequested,bfMismatch,bfAPIMasked,bfValidUID,bfValidSec; @property(nonatomic,strong) NSMutableSet *bfIdentityTried; /* bfEnqueued: 本轮回填已入队请求数，上限12 */ @property(nonatomic,strong) NSMutableDictionary *bfCache; // 在途 web 签名请求 client，回调后移除
@property(nonatomic,strong) NSMutableDictionary *realPool; // 头像键->真名行（守护/排行/homepage 合并用）
@property(nonatomic) BOOL mergeTried,poolExpandTried,t0Unmasked,awaitingPageRetry; @property(nonatomic) NSInteger mergeMatched,pageRetryCount;
@property(nonatomic,strong) NSMutableDictionary *typeUnmasked,*typePoolAdded,*typePoolKeys; // type->是否未打码≥50% / type->入池行数（t0点亮 t3 t4没点亮）
@property(nonatomic,strong) NSMutableDictionary *nicknameCache,*identityCache,*poolIndex,*t0StageStats; // 昵称/身份缓存分开；poolIndex 次级键->主键
@property(nonatomic) NSInteger poolSessionInserted,poolSessionDuplicate,poolSessionReject,nicknameSessionInserted,identitySessionInserted;
@property(nonatomic,strong) NSMutableSet *bfMismatchKeys,*profileTried,*searchTried,*roomAdminUIDs,*roomAdminOpenIDs; @property(nonatomic,copy) NSString *roomAdminNote;
@property(nonatomic,strong) NSMutableSet *roomAdminCacheUIDs,*roomAdminCacheOpenIDs;
@property(nonatomic,copy) NSString *roomAdminCacheAnchor,*roomAdminCacheEvidence; @property(nonatomic,strong) NSNumber *roomAdminCacheUpdatedAt;
@property(nonatomic) NSInteger roomAdminLiveMarked,roomAdminCacheMarked; @property(nonatomic) BOOL roomAdminUsedCache,earlyAdminDone;
@property(nonatomic) NSInteger roomAdminMatchDirect,roomAdminMatchPool,roomAdminMatchCache,roomAdminUnmatched,roomAdminUnmatchedNoMap,roomAdminUnmatchedNoRoster,roomAdminUnmatchedAmbiguous;
@property(nonatomic) BOOL earlyT0Unmasked,riskRecoveryScheduled,adminProbeLimited;
@property(nonatomic) BOOL deepSourcesTried,deepSourcesDone,adminVariantDeferred,adminVariantRetryScheduled;
@property(nonatomic) NSInteger deepSourceCount,deepSourceMatched;
@property(nonatomic,copy) NSString *homeStatus,*resolveRouteText; @property(nonatomic) BOOL homeClubInfo,homeRetried,probeOKZero,probeNative11001; @property(nonatomic) NSInteger probeRejected;
@property(nonatomic,copy) NSString *clubColorState,*clubColorBasis,*clubIconURL; @property(nonatomic,strong) NSMutableSet *clubColorCheckedURLs; @property(nonatomic) BOOL clubColorBadgeChecked;
@property(nonatomic,strong) NSDate *queryStartDate; @property(nonatomic) NSInteger cacheNameApplied,cacheAdminApplied; @property(nonatomic) BOOL t0MaskedSeen,rosterChainDiagDone,earlySearchDone,status2Masked; @property(nonatomic,copy) NSString *t0ZeroReason;
@property(nonatomic,strong) UIButton *rosterModeBtn,*exportBtn,*restartBtn;
@property(nonatomic,copy) NSString *rosterModeType,*cacheDiagSummary,*searchStopReason,*checkpointNote;
@property(nonatomic) NSInteger searchRequestCount,expandRequestCount,deepRequestCount,profileRequestCount,duplicatePageStreak,rosterPagesLoaded,lastNextOffset;
@property(nonatomic) BOOL backfillChainStarted,checkpointLoaded,lastHasMoreKnown,lastHasMore;
@property(nonatomic,strong) NSMutableDictionary *historicalIndex; @property(nonatomic,strong) NSMutableSet *historicalAmbiguous;
@property(nonatomic,strong) NSDictionary *earlyT0Body;
@property(nonatomic,strong) NSMutableSet *memberKeys; // 去重键增量维护，extract不再每页全量重建seen(O(n^2))
@property(nonatomic,strong) NSDate *pagingStartDate; @property(nonatomic) NSInteger pagingStartCount; // 速度显示
@property(nonatomic) NSInteger pagesSinceCheckpoint; @property(nonatomic) BOOL historicalBuilding,probeStartedParallel; // 断点/缓存落盘节流计数
@property(nonatomic) NSInteger displayedCount; @property(nonatomic) BOOL revealScheduled;
@property(nonatomic,strong) NSDate *resolveDoneDate,*homepageStartDate,*homepageDoneDate,*probeStartDate,*probeDoneDate,*firstScreenDate;
@property(nonatomic) double extractMs,mergeMs,uiMs,mainBlockMaxMs; @property(nonatomic,copy) NSString *mainBlockWhere;
- (void)expandRealPoolThenFetch;
- (void)profileOtherBackfillWithCompletion:(void (^)(void))done;
- (void)searchUserBackfillWithCompletion:(void (^)(void))done;
- (void)fetchRealNameSourcesWithCompletion:(void (^)(void))done;
- (void)loadMembers;
- (void)updateLoadStatus;
- (NSInteger)applyRealPool:(NSString *)source;
- (NSInteger)applyRealPool:(NSString *)source fromIndex:(NSUInteger)fromIndex;
- (BOOL)hasMaskedMembers;
- (void)maybeStartBackfillChain;
- (void)saveRosterCheckpoint;
- (BOOL)loadRosterCheckpoint;
- (long long)rosterTargetCount;
- (NSString *)rosterProgressText;
- (void)buildHistoricalIndexIfNeeded;
- (void)prebuildHistoricalIndexInBackground;
- (void)buildHistoricalIndexInto:(NSMutableDictionary *)histIndex ambiguous:(NSMutableSet *)histAmb bf:(NSDictionary *)bfDict nick:(NSDictionary *)nickDict ident:(NSDictionary *)idDict;
- (BOOL)isRiskStatus:(NSString *)st;
- (void)noteExternalStatus:(id)body error:(NSError *)error;
- (NSString *)desensitizeDiagLine;
@end

static UILabel *ACLabel(NSString *t, CGFloat s, UIFontWeight w, UIColor *c){
    UILabel *l=[UILabel new]; l.text=t; l.font=[UIFont systemFontOfSize:s weight:w]; l.textColor=c; return l;
}

static dispatch_queue_t ACWorkQueue(void){ static dispatch_queue_t q; static dispatch_once_t t;
    dispatch_once(&t,^{ q=dispatch_queue_create("com.dyyin.anchorclub.work",DISPATCH_QUEUE_SERIAL); }); return q; }
@implementation DyyinAnchorClubVCV103
- (double)acSince:(NSDate *)d{ return d?-[d timeIntervalSinceNow]:-1; }
- (void)acNoteMainBlock:(double)ms where:(NSString *)where{
    if(NSThread.isMainThread&&ms>self.mainBlockMaxMs){ self.mainBlockMaxMs=ms; self.mainBlockWhere=where; } }
- (NSString *)acStageLine{
    return [NSString stringWithFormat:@"分段计时: 解析%.2fs(目标≤1.5) homepage%@ probe%@ 首屏%@ extract%.0fms merge%.0fms UI%.0fms 主线程最长阻塞%.0fms(%@,目标<50) 显示%ld/%lu位",
        [self acSince:self.queryStartDate]>=0&&self.resolveDoneDate?[self.resolveDoneDate timeIntervalSinceDate:self.queryStartDate]:-1,
        self.homepageDoneDate?[NSString stringWithFormat:@"%.2fs",[self.homepageDoneDate timeIntervalSinceDate:self.queryStartDate]]:@"未回",
        self.probeDoneDate?[NSString stringWithFormat:@"%.2fs",[self.probeDoneDate timeIntervalSinceDate:self.queryStartDate]]:@"未回",
        self.firstScreenDate?[NSString stringWithFormat:@"%.2fs(目标≤3)",[self.firstScreenDate timeIntervalSinceDate:self.queryStartDate]]:@"未上屏",
        self.extractMs,self.mergeMs,self.uiMs,self.mainBlockMaxMs,self.mainBlockWhere?:@"无",
        (long)self.displayedCount,(unsigned long)self.members.count]; }
- (void)viewDidLoad{
    [super viewDidLoad]; self.title=@"查主播粉丝团";
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithTitle:@"复制诊断" style:UIBarButtonItemStylePlain target:self action:@selector(copyDiag)];
    self.members=[NSMutableArray new]; self.displayedCount=0; self.memberKeys=[NSMutableSet new]; DyyinFansRowCellPrewarmBadges(); self.diag=[NSMutableArray new]; self.fieldKeys=[NSMutableArray new]; self.hasMore=YES; self.autoLimit=ACPagingRound; self.rosterModeType=@"1"; self.backfillTried=[NSMutableSet new]; self.backfillQueue=[NSMutableArray new]; self.backfillServices=[NSMutableArray new];
    self.tableView.estimatedRowHeight=178; self.tableView.rowHeight=178; // 行高按可见行数确定性计算(heightForRow)，不用AutomaticDimension估算(118与实际约185差太多，591行contentSize失真致空白/跳顶)
    [self.tableView registerClass:DyyinFansRowCellV103.class forCellReuseIdentifier:@"relation"];
    self.tableView.separatorStyle=UITableViewCellSeparatorStyleNone;
    UIColor *bg=[UIColor colorWithRed:.945 green:.95 blue:.96 alpha:1];
    if(DyyinOSAtLeast(13)) bg=UIColor.systemGroupedBackgroundColor;
    self.view.backgroundColor=bg; self.tableView.backgroundColor=bg;
    CGFloat w=MAX(self.view.bounds.size.width,320);
    UIView *head=[[UIView alloc]initWithFrame:CGRectMake(0,0,w,500)];
    head.autoresizingMask=UIViewAutoresizingFlexibleWidth; head.backgroundColor=bg;
    UILabel *title=ACLabel(@"查主播粉丝团",22,UIFontWeightBold,UIColor.labelColor);
    UILabel *hint=ACLabel(@"主播（昵称 / 抖音号 / uid / 主页或直播间链接）",15,UIFontWeightRegular,UIColor.secondaryLabelColor);
    self.field=[UITextField new];
    self.field.placeholder=@"输入主播"; self.field.font=[UIFont systemFontOfSize:18];
    self.field.autocorrectionType=UITextAutocorrectionTypeNo; self.field.returnKeyType=UIReturnKeySearch;
    self.field.textColor=UIColor.labelColor;
    self.field.backgroundColor=[UIColor colorWithRed:.93 green:.935 blue:.95 alpha:1];
    self.field.layer.cornerRadius=16; self.field.layer.masksToBounds=YES;
    self.field.leftView=[[UIView alloc]initWithFrame:CGRectMake(0,0,16,1)];
    self.field.leftViewMode=UITextFieldViewModeAlways;
    [self.field addTarget:self action:@selector(search) forControlEvents:UIControlEventEditingDidEndOnExit];
    UIButton *btn=[UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:@"查询粉丝团灯牌" forState:UIControlStateNormal];
    btn.titleLabel.font=[UIFont boldSystemFontOfSize:17]; btn.tintColor=UIColor.whiteColor;
    btn.backgroundColor=[UIColor colorWithRed:.05 green:.55 blue:.48 alpha:1]; btn.layer.cornerRadius=16;
    btn.layer.shadowColor=[UIColor colorWithRed:.05 green:.55 blue:.48 alpha:1].CGColor; btn.layer.shadowOpacity=.25;
    btn.layer.shadowRadius=12; btn.layer.shadowOffset=CGSizeMake(0,6);
    [btn addTarget:self action:@selector(search) forControlEvents:UIControlEventTouchUpInside];
    self.searchBtn=btn;
    self.detectBtn=[UIButton buttonWithType:UIButtonTypeSystem];
    [self.detectBtn setTitle:@"接口检测" forState:UIControlStateNormal];
    self.detectBtn.titleLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    [self.detectBtn addTarget:self action:@selector(detectTapped) forControlEvents:UIControlEventTouchUpInside];
    self.rosterModeBtn=[UIButton buttonWithType:UIButtonTypeSystem];
    [self.rosterModeBtn setTitle:@"全部成员" forState:UIControlStateNormal];
    self.rosterModeBtn.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [self.rosterModeBtn addTarget:self action:@selector(rosterModeTapped) forControlEvents:UIControlEventTouchUpInside];
    self.exportBtn=[UIButton buttonWithType:UIButtonTypeSystem];
    [self.exportBtn setTitle:@"导出名单" forState:UIControlStateNormal];
    self.exportBtn.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [self.exportBtn addTarget:self action:@selector(exportRosterTapped) forControlEvents:UIControlEventTouchUpInside];
    self.restartBtn=[UIButton buttonWithType:UIButtonTypeSystem];
    [self.restartBtn setTitle:@"清除断点重拉" forState:UIControlStateNormal];
    self.restartBtn.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    [self.restartBtn addTarget:self action:@selector(restartRosterTapped) forControlEvents:UIControlEventTouchUpInside];
    // 三列大数字
    UIStackView *stats=[UIStackView new]; stats.axis=UILayoutConstraintAxisHorizontal;
    stats.distribution=UIStackViewDistributionFillEqually; stats.alignment=UIStackViewAlignmentTop;
    self.totalNum=ACLabel(@"—",30,UIFontWeightBold,[UIColor colorWithRed:.05 green:.72 blue:.35 alpha:1]);
    self.litNum=ACLabel(@"—",30,UIFontWeightBold,UIColor.labelColor);
    self.todayNum=ACLabel(@"—",30,UIFontWeightBold,[UIColor colorWithRed:.98 green:.62 blue:.05 alpha:1]);
    for(UILabel *n in @[self.totalNum,self.litNum,self.todayNum]){
        n.numberOfLines=1; n.adjustsFontSizeToFitWidth=YES; n.minimumScaleFactor=.45;
        n.lineBreakMode=NSLineBreakByClipping;
    }
    self.totalCap=ACLabel(@"总成员",14,UIFontWeightRegular,UIColor.secondaryLabelColor);
    self.totalCap.numberOfLines=2;
    NSArray *nums=@[self.totalNum,self.litNum,self.todayNum];
    NSArray *caps=@[self.totalCap,ACLabel(@"点亮人数",14,UIFontWeightRegular,UIColor.secondaryLabelColor),
                    ACLabel(@"今日新增",14,UIFontWeightRegular,UIColor.secondaryLabelColor)];
    for(int i=0;i<3;i++){
        UIStackView *col=[[UIStackView alloc]initWithArrangedSubviews:@[nums[i],caps[i]]];
        col.axis=UILayoutConstraintAxisVertical; col.spacing=2; col.alignment=UIStackViewAlignmentLeading;
        [stats addArrangedSubview:col];
    }
    self.overviewLabel=ACLabel(@"粉丝团总览：—",15,UIFontWeightRegular,UIColor.secondaryLabelColor);
    self.statusLabel=ACLabel(@"输入主播后点查询",13,UIFontWeightRegular,UIColor.tertiaryLabelColor);
    self.statusLabel.numberOfLines=3;
    self.statusLabel.userInteractionEnabled=YES;
    [self.statusLabel addGestureRecognizer:[[UITapGestureRecognizer alloc]initWithTarget:self action:@selector(statusTapped)]];
    for(UIView *v in @[title,hint,self.field,btn,self.detectBtn,self.rosterModeBtn,self.exportBtn,self.restartBtn,stats,self.overviewLabel,self.statusLabel]){
        v.translatesAutoresizingMaskIntoConstraints=NO; [head addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:head.topAnchor constant:14],
        [title.leadingAnchor constraintEqualToAnchor:head.leadingAnchor constant:20],
        [hint.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:6],
        [hint.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [self.field.topAnchor constraintEqualToAnchor:hint.bottomAnchor constant:12],
        [self.field.leadingAnchor constraintEqualToAnchor:head.leadingAnchor constant:16],
        [self.field.trailingAnchor constraintEqualToAnchor:head.trailingAnchor constant:-16],
        [self.field.heightAnchor constraintEqualToConstant:62],
        [btn.topAnchor constraintEqualToAnchor:self.field.bottomAnchor constant:14],
        [btn.leadingAnchor constraintEqualToAnchor:self.field.leadingAnchor],
        [btn.trailingAnchor constraintEqualToAnchor:self.field.trailingAnchor],
        [btn.heightAnchor constraintEqualToConstant:62],
        [self.detectBtn.topAnchor constraintEqualToAnchor:btn.bottomAnchor constant:6],
        [self.detectBtn.leadingAnchor constraintEqualToAnchor:self.field.leadingAnchor],
        [self.detectBtn.heightAnchor constraintEqualToConstant:36],
        [self.rosterModeBtn.topAnchor constraintEqualToAnchor:self.detectBtn.topAnchor],
        [self.rosterModeBtn.leadingAnchor constraintEqualToAnchor:self.detectBtn.trailingAnchor constant:14],
        [self.rosterModeBtn.heightAnchor constraintEqualToConstant:36],
        [self.exportBtn.topAnchor constraintEqualToAnchor:self.detectBtn.topAnchor],
        [self.exportBtn.leadingAnchor constraintEqualToAnchor:self.rosterModeBtn.trailingAnchor constant:14],
        [self.exportBtn.heightAnchor constraintEqualToConstant:36],
        [self.restartBtn.topAnchor constraintEqualToAnchor:self.detectBtn.topAnchor],
        [self.restartBtn.leadingAnchor constraintEqualToAnchor:self.exportBtn.trailingAnchor constant:14],
        [self.restartBtn.heightAnchor constraintEqualToConstant:36],
        [stats.topAnchor constraintEqualToAnchor:self.detectBtn.bottomAnchor constant:10],
        [stats.leadingAnchor constraintEqualToAnchor:head.leadingAnchor constant:20],
        [stats.trailingAnchor constraintEqualToAnchor:head.trailingAnchor constant:-16],
        [self.overviewLabel.topAnchor constraintEqualToAnchor:stats.bottomAnchor constant:12],
        [self.overviewLabel.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [self.statusLabel.topAnchor constraintEqualToAnchor:self.overviewLabel.bottomAnchor constant:6],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:head.trailingAnchor constant:-16],
        [self.statusLabel.bottomAnchor constraintLessThanOrEqualToAnchor:head.bottomAnchor constant:-10],
    ]];
    self.tableView.tableHeaderView=head;
}
- (void)viewDidLayoutSubviews{
    [super viewDidLayoutSubviews];
    UIView *head=self.tableView.tableHeaderView; CGFloat w=self.tableView.bounds.size.width;
    if(head&&w>0){
        // header高度按内容自适应(原固定500，状态行下方留大片空白，列表像断了)
        CGSize fit=[head systemLayoutSizeFittingSize:CGSizeMake(w,UILayoutFittingCompressedSize.height)
            withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        CGFloat h=fit.height>0?fit.height:head.frame.size.height;
        if(fabs(head.frame.size.width-w)>0.5||fabs(head.frame.size.height-h)>1.0){
            CGRect f=head.frame; f.size.width=w; f.size.height=h; head.frame=f; self.tableView.tableHeaderView=head;
        }
    }
}
// 名单刷新：分页追加用insertRows不reloadData(保contentOffset不跳顶不空白)；
// 同行数只刷可见行；行数变少reload并钳制offset。
- (void)acReloadMembers{
    if(!NSThread.isMainThread){ dispatch_async(dispatch_get_main_queue(),^{[self acReloadMembers];}); return; }
    NSDate *uiT0=NSDate.date;
    NSInteger shown=[self.tableView numberOfRowsInSection:0];
    // 1.1.4 首屏分批上屏：一次最多新露60行，余下每帧续露，cell/头像/徽章不挤同一帧卡一下
    NSInteger total=MIN((NSInteger)self.members.count,MAX(shown,MIN(shown+60,(NSInteger)self.members.count)));
    if(shown==0)total=MIN((NSInteger)self.members.count,30);
    self.displayedCount=total;
    if(total<(NSInteger)self.members.count&&!self.revealScheduled){ self.revealScheduled=YES;
        __weak typeof(self) weak=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.04*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            weak.revealScheduled=NO; [weak acReloadMembers]; }); }
    [self.view setNeedsLayout];
    if(shown>0&&total>shown){
        NSMutableArray *ips=[NSMutableArray new];
        for(NSInteger i=shown;i<total;i++)[ips addObject:[NSIndexPath indexPathForRow:i inSection:0]];
        @try{ [self.tableView beginUpdates];
              [self.tableView insertRowsAtIndexPaths:ips withRowAnimation:UITableViewRowAnimationNone];
              [self.tableView endUpdates]; }
        @catch(__unused NSException *e){ [self.tableView reloadData]; }
    }else if(total!=shown){
        CGPoint off=self.tableView.contentOffset;
        [self.tableView reloadData]; [self.tableView layoutIfNeeded];
        CGFloat maxY=MAX(0,self.tableView.contentSize.height-self.tableView.bounds.size.height+self.tableView.adjustedContentInset.bottom);
        off.y=MIN(MAX(off.y,-self.tableView.adjustedContentInset.top),maxY);
        [self.tableView setContentOffset:off animated:NO];
    }else{
        NSArray *vis=[self.tableView indexPathsForVisibleRows];
        if(vis.count)@try{ [self.tableView reloadRowsAtIndexPaths:vis withRowAnimation:UITableViewRowAnimationNone]; }
                      @catch(__unused NSException *e){ [self.tableView reloadData]; }
    }
    self.uiMs=[uiT0 timeIntervalSinceNow]*-1000; [self acNoteMainBlock:self.uiMs where:@"acReloadMembers"];
}

- (NSString *)detectVerdict:(NSString *)st rows:(NSInteger)rows{
    if([st isEqual:@"0"]||[st isEqual:@"ok"])return rows>0?@"通":@"通（无数据）";
    if([st isEqual:@"-11001"]||[st isEqual:@"err-11001"]||[st isEqual:@"20003"]||[st isEqual:@"err20003"])return @"被拒";
    return @"异常";
}
- (void)detectTapped{
    if(self.detecting)return;
    NSString *input=[self.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!self.anchorUID.length&&!input.length){
        self.statusLabel.text=@"先填主播，再点接口检测"; return;
    }
    if(self.anchorUID.length){ [self runDetect]; return; }
    // 还没解析过主播：先解析拿到 uid（不清空现有列表），再检测
    self.detecting=YES; self.detectBtn.enabled=NO;
    [self.detectBtn setTitle:@"接口检测中…" forState:UIControlStateNormal];
    if(!self.service)self.service=[DyyinFansServiceV103 new];
    NSInteger gen=self.queryGen;
    __weak typeof(self) weak=self;
    // 解析状态实时显示当前路（service progress），不再一直停在「正在解析主播」。
    self.service.progress=^(NSString *text){
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen]||!weak.querying||weak.anchorUID.length)return;
            if(text.length)weak.statusLabel.text=text;
        });
    };
    // 解析看门狗：service总超时30秒应先返回；35秒仍无结果强制恢复按钮可重试，迟到回调按代次丢弃。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(35.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if([weak staleGen:gen]||!weak.querying||weak.anchorUID.length)return;
        weak.queryGen++;
        [weak.service cancel];
        [weak setQuerying:NO];
        weak.statusLabel.text=@"主播解析超时，请点查询重试，或换主页链接。";
        [weak.diag addObject:@"主播解析: 页面看门狗35秒超时，已恢复可重试"];
    });
    [self.service resolveInput:input mode:DyyinFansInputAutomatic completion:^(id person,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen])return;
            weak.resolveDoneDate=NSDate.date;
            [weak.diag addObject:[NSString stringWithFormat:@"分段: 解析完成 查询+%.2fs",[weak.resolveDoneDate timeIntervalSinceDate:weak.queryStartDate]]];
            NSDictionary *picked=[person isKindOfClass:NSDictionary.class]?person:nil;
            if(!picked&&error.code==300&&[error.userInfo[@"DyyinFansCandidates"] isKindOfClass:NSArray.class]){
                for(NSDictionary *c in error.userInfo[@"DyyinFansCandidates"])
                    if([ACStr(c[@"handle"]) caseInsensitiveCompare:input]==NSOrderedSame||
                       [ACStr(c[@"name"]) caseInsensitiveCompare:input]==NSOrderedSame||
                       [ACStr(c[@"uid"]) isEqual:input]){ picked=c; break; }
            }
            if(!picked||!ACStr(picked[@"uid"]).length){
                weak.detecting=NO; weak.detectBtn.enabled=YES;
                [weak.detectBtn setTitle:@"接口检测" forState:UIControlStateNormal];
                NSString *cat=ACStr(error.userInfo[@"DyyinFansResolveCategory"]);
                weak.statusLabel.text=cat.length?[NSString stringWithFormat:@"%@，先点查询确认主播再检测",cat]:@"没解析到主播，先点查询确认主播再检测"; return;
            }
            weak.anchorUID=ACStr(picked[@"uid"]); weak.anchorSecUID=ACStr(picked[@"secUID"]);
            weak.anchorName=ACStr(picked[@"name"]); weak.anchorHandle=ACStr(picked[@"handle"]);
            if(ACStr(picked[@"webRID"]).length)weak.anchorWebRID=ACStr(picked[@"webRID"]);
            if(ACStr(picked[@"roomID"]).length&&![ACStr(picked[@"roomID"]) isEqual:@"0"])weak.anchorRoom=ACStr(picked[@"roomID"]);
            weak.detecting=NO;
            [weak runDetect];
        });
    }];
}
- (void)runDetect{
    if(self.detecting)return;
    if(![self numericUID]){ self.statusLabel.text=@"没拿到主播数字 uid，先点查询确认主播再检测"; return; }
    // 先等账号 Cookie 现读完成（WK 异步）再检测：旧版同步读缓存，
    // WK 还没回来就判登录态无，结论和元信息都不可信。
    self.detecting=YES; self.detectBtn.enabled=NO;
    [self.detectBtn setTitle:@"接口检测中…" forState:UIControlStateNormal];
    __weak typeof(self) weakDetect=self;
    DyyinFansWebRefreshCookiesWithCompletionV102(^{
        __strong typeof(weakDetect) strong=weakDetect;
        if(!strong)return;
        strong.detecting=NO;
        [strong runDetectNow];
    });
}
- (void)runDetectNow{
    if(self.detecting)return;
    if(![self numericUID]){ self.statusLabel.text=@"没拿到主播数字 uid，先点查询确认主播再检测"; return; }
    self.detecting=YES; self.detectBtn.enabled=NO;
    [self.detectBtn setTitle:@"接口检测中…" forState:UIControlStateNormal];
    NSString *uid=self.anchorUID;
    // 只记登录态/签名有无，不记 Cookie/token 值；web 项走签名通道（同查询）
    NSString *detectRisk=DyyinFansWebRiskReasonV102();
    NSMutableArray *lines=[NSMutableArray arrayWithObjects:
        ACBuildProof(),
        [NSString stringWithFormat:@"web通道: 登录态%@ 签名有(a_bogus+msToken) anchor_id数字uid:是 sec_anchor_id:%@ club_id:%@ room_id:%@ %@",
        DyyinFansWebConnectedV102()?@"有":@"无",self.anchorSecUID.length?@"有":@"无(缺此参数native易-11001)",
        self.clubID.length?@"有":@"无",
        (self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"])?@"有":@"无",DyyinFansWebCookieSummaryV102()],
        @"说明: 检测homepage强制web/count=1，正式查询homepage native优先、名册count=100并合并缓存；名册参数anchor+sec+source/type/offset/count，club_id/room_id不带；检测全err401多为风控期探针被拒，不等于正式名册完全拉不到",
        detectRisk?[NSString stringWithFormat:@"风控状态: %@，冷却剩%ld秒；检测跳过web项只跑native，不连撞",detectRisk,
            (long)DyyinFansWebRiskRemainingSecondsV102()]
            :@"风控状态: 无冷却",nil];
    __block BOOL webOK=NO,nativeOK=NO,homeOK=NO,backupOK=NO;
    NSArray *items=@[
        // 手册 web_user_self：仅手动检测时校验账号 Cookie 是否生效，正常查询不发此请求。
        @{@"label":@"账号Cookie校验 web_user_self",@"path":@"/aweme/v1/web/user/profile/self/",@"channel":@"webSelf",@"params":@{}},
        @{@"label":@"homepage 接口",@"path":@"/webcast/fansclub/homepage/",@"channel":@"web",@"params":@{}},
        @{@"label":@"web 成员接口 t1",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"web",
          @"params":@{@"type":@"1",@"source":@"1",@"offset":@0,@"count":@1}},
        @{@"label":@"native 成员接口 t0",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"native",
          @"params":@{@"type":@"0",@"source":@"1",@"offset":@0,@"count":@1}},
        @{@"label":@"native 成员接口 t1",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"native",
          @"params":@{@"type":@"1",@"source":@"1",@"offset":@0,@"count":@1}},
        // 资料（接口合集/手册/crawler）新增兜底接口：仅手动接口检测时跑，正常查询不发；
        // 走同一全局串行限速队列、带账号 Cookie。已确认 404 的 guard_list/guard/*/star_guard/*
        // 与旧备用解析探针已移除，不再浪费请求。
        @{@"label":@"备用 名册memberlist native",@"path":@"/webcast/fansclub/memberlist/",@"channel":@"native",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 名册member/list www",@"path":@"/aweme/v1/web/live/fansclub/member/list/",@"channel":@"webWWW",@"backup":@YES,
          @"params":@{@"anchor_id":uid,@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 粉丝团info web",@"path":@"/webcast/fansclub/info/",@"channel":@"web",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0"}},
        @{@"label":@"备用 粉丝团summary native",@"path":@"/webcast/fansclub/anchor/summary/",@"channel":@"native",@"backup":@YES,
          @"params":@{}},
        @{@"label":@"备用 房管名单 native",@"path":@"/webcast/room/admin/list/",@"channel":@"native",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0"}},
        @{@"label":@"备用 专属会员名单 native",@"path":@"/webcast/exclusive/member/list/",@"channel":@"native",@"backup":@YES,
          @"params":@{@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 消费等级paygrade web",@"path":@"/webcast/privilege/paygrade/",@"channel":@"web",@"backup":@YES,
          @"params":@{}},
        // 原理资料名册接口 live 版（member/list，count上限50/须club_id）：仅手动检测对照
        // club_user_list，不进正式链（真机已证 club_user_list type=1 count=100 可用）。
        @{@"label":@"备用 名册member/list live",@"path":@"/webcast/fansclub/member/list/",@"channel":@"web",@"backup":@YES,
          @"params":@{@"anchor_id":uid,@"club_id":self.clubID?:@"",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 在线观众audience/list native",@"path":@"/webcast/room/audience/list/",@"channel":@"native",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"anchor_id":uid,@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 解析user/info www",@"path":@"/web/api/v2/user/info/",@"channel":@"webWWW",@"backup":@YES,
          @"params":@{@"unique_id":self.anchorHandle?:@""}},
        @{@"label":@"备用 在线观众rank web",@"path":@"/webcast/ranklist/rank/",@"channel":@"web",@"backup":@YES,
          @"params":@{@"rank_type":@"30",@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"count":@"1"}},
        @{@"label":@"备用 我的资料user/me web",@"path":@"/webcast/user/me/",@"channel":@"web",@"backup":@YES,
          @"params":@{}},
    ];
    __weak typeof(self) weak=self;
    __block NSInteger idx=0;
    NSMutableArray *holder=[NSMutableArray new];
    void (^finish)(void)=^{
        weak.detecting=NO; weak.detectBtn.enabled=YES;
        [weak.detectBtn setTitle:@"接口检测" forState:UIControlStateNormal];
        NSString *conclusion;
        if(webOK&&nativeOK)conclusion=@"web 与 native 都通，当前用 web";
        else if(webOK)conclusion=@"web 通、native 被拒，当前用 web";
        else if(nativeOK)conclusion=@"web 被拒、native 通，可切 native";
        else if(backupOK)conclusion=@"club_user_list 双通道被拒，备用数据源有可用项（见上方备用行）";
        else conclusion=DyyinFansWebRiskReasonV102()?@"风控/验证码冷却中，web项已跳过或被拒；完成抖音验证并等冷却后再检测/继续拉取":@"双通道与备用数据源均被拒，疑似限流，稍后再试";
        if(!homeOK)conclusion=[conclusion stringByAppendingString:@"；homepage 也不通，查网络/登录态"];
        [lines addObject:[weak desensitizeDiagLine]];
        [lines addObject:[NSString stringWithFormat:@"检测后%@",DyyinFansWebCookieSummaryV102()]];
        NSDateFormatter *df=[NSDateFormatter new]; df.dateFormat=@"yyyy-MM-dd HH:mm:ss";
        NSMutableString *text=[NSMutableString stringWithFormat:@"接口检测 %@\n主播: %@ 抖音号:%@ uid尾号:%@\n%@\n结论: %@\n",
            [df stringFromDate:[NSDate date]],weak.anchorName?:@"",weak.anchorHandle?:@"",
            uid.length>4?[uid substringFromIndex:uid.length-4]:@"",
            [lines componentsJoinedByString:@"\n"],conclusion];
        weak.lastDetectText=text;
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"接口检测结果"
            message:[NSString stringWithFormat:@"%@\n\n结论：%@",[lines componentsJoinedByString:@"\n"],conclusion]
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"复制检测结果" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
            UIPasteboard.generalPasteboard.string=weak.lastDetectText;
            weak.statusLabel.text=@"检测结果已复制";
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
        [weak presentViewController:alert animated:YES completion:nil];
        [holder removeAllObjects];
    };
    void (^step)(void)=^{
        if(idx>=(NSInteger)items.count){ finish(); return; }
        NSDictionary *item=items[idx++];
        BOOL isWebItem=![item[@"channel"] isEqual:@"native"];
        if(isWebItem&&DyyinFansWebRiskReasonV102()){
            [lines addObject:[NSString stringWithFormat:@"%@：跳过（风控/验证码冷却，本地未发请求）",item[@"label"]]];
            weak.statusLabel.text=[NSString stringWithFormat:@"接口检测 %ld/%lu…",(long)idx,(unsigned long)items.count];
            ((void (^)(void))holder.firstObject)();
            return;
        }
        void (^detectReply)(id,NSError *)=^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                NSString *st=[weak statusOf:body error:error];
                // err401 分清：本地无会话/风控停机未发请求 vs 服务器真拒。
                NSString *localNote=@"";
                if(error){
                    NSString *msg=error.localizedDescription?:@"";
                    if([msg containsString:@"本地未发请求"]&&[msg containsString:@"风控"])localNote=@",本地未发请求(风控/验证码冷却)";
                    else if([msg containsString:@"本地未发请求"])localNote=@",本地未发请求(无匹配域会话)";
                    else if([msg hasPrefix:@"HTTP "])localNote=@",HTTP服务器拒绝/风控";
                    else if(error.code==401||error.code==403)localNote=@",服务器/接口拒绝";
                }
                if([item[@"channel"] isEqual:@"webSelf"]){
                    BOOL ok=([st isEqual:@"0"]||[st isEqual:@"ok"])&&(body[@"user"]||body[@"data"]);
                    [lines addObject:[NSString stringWithFormat:@"%@：%@（状态码 %@，账号资料%@）",
                        item[@"label"],ok?@"Cookie生效":@"Cookie未生效/被拒",st,ok?@"有":@"无"]];
                }else if([item[@"label"] hasPrefix:@"homepage"]){
                    NSString *club=ACClubName(body,0);
                    NSNumber *tot=ACStat(body,@[@"total_fans_count",@"total_member_count",@"member_count"],0);
                    homeOK=[st isEqual:@"0"]||[st isEqual:@"ok"];
                    [lines addObject:[NSString stringWithFormat:@"%@：%@（状态码 %@%@，团名 %@，总成员 %@）",
                        item[@"label"],[weak detectVerdict:st rows:homeOK?1:0],st,localNote,
                        club.length?club:@"未拿到",tot?ACFmt(tot):@"未拿到"]];
                }else if([item[@"backup"] boolValue]){
                    NSMutableArray *found=[weak extractFallback:body];
                    NSMutableArray *real=[weak extractRealRows:body];
                    BOOL ok=real.count>0&&([st isEqual:@"0"]||[st isEqual:@"ok"]);
                    backupOK=backupOK||ok;
                    [lines addObject:[NSString stringWithFormat:@"%@：%@（状态码 %@%@，可解析 %lu 位，未打码 %lu 位）",
                        item[@"label"],[weak detectVerdict:st rows:found.count],st,localNote,
                        (unsigned long)found.count,(unsigned long)real.count]];
                }else{
                    NSDictionary *sc=[weak maskScore:body];
                    NSInteger rows=[sc[@"rows"] integerValue];
                    BOOL ok=rows>0&&([st isEqual:@"0"]||[st isEqual:@"ok"]);
                    if([item[@"channel"] isEqual:@"web"])webOK=webOK||ok; else nativeOK=nativeOK||ok;
                    [lines addObject:[NSString stringWithFormat:@"%@：%@（状态码 %@%@，返回 %ld 行，未打码名 %ld、未打码号 %ld）",
                        item[@"label"],[weak detectVerdict:st rows:rows],st,localNote,(long)rows,
                        (long)[sc[@"unName"] integerValue],(long)[sc[@"unHandle"] integerValue]]];
                }
                weak.statusLabel.text=[NSString stringWithFormat:@"接口检测 %ld/%lu…",(long)idx,(unsigned long)items.count];
                ((void (^)(void))holder.firstObject)();
            });
        };
        if([item[@"channel"] isEqual:@"webSelf"]||[item[@"channel"] isEqual:@"webWWW"]){
            if(!weak.webClients)weak.webClients=[NSMutableSet new];
            DyyinFansWebClientV103 *client=[DyyinFansWebClientV103 new];
            client.priority=DyyinFansWebPriorityCriticalV102; client.queueLabel=item[@"label"];
            [weak.webClients addObject:client];
            [client getWebPath:item[@"path"] params:item[@"params"]?:@{} completion:^(id body,NSError *error){
                [weak.webClients removeObject:client];
                detectReply(body,error);
            }];
        }else [weak webGet:item[@"path"] params:item[@"params"] channel:item[@"channel"] reply:detectReply];
    };
    [holder addObject:[step copy]];
    step();
}
- (long long)rosterTargetCount{
    if([self.rosterModeType isEqual:@"0"])return self.litCount.longLongValue;
    return self.total.longLongValue;
}
- (NSString *)rosterProgressText{
    long long target=[self rosterTargetCount];
    NSString *mode=[self.rosterModeType isEqual:@"0"]?@"只拉点亮":@"全部成员";
    if(target>0){
        double pct=MIN(100.0,(double)self.members.count*100.0/(double)target);
        long long remain=MAX(0LL,target-(long long)self.members.count);
        long long pages=(remain+99)/100;
        double etaMin=pages*ACPagingInterval/60.0; // 分页间隔1.5秒/页估算，不含风控冷却
        NSString *speed=@"";
        if(self.pagingStartDate){ double el=-[self.pagingStartDate timeIntervalSinceNow];
            if(el>=5&&(NSInteger)self.members.count>self.pagingStartCount)
                speed=[NSString stringWithFormat:@" · 约%.0f位/分钟",((NSInteger)self.members.count-self.pagingStartCount)*60.0/el]; }
        return [NSString stringWithFormat:@"%@进度 %lu/%@（%.2f%%） offset=%ld 页=%ld 预计还需%lld页/约%.0f分钟（不含风控冷却）%@%@",
            mode,(unsigned long)self.members.count,ACFmt(@(target)),pct,(long)self.offset,
            (long)self.rosterPagesLoaded,pages,etaMin,speed,
            self.checkpointNote.length?[NSString stringWithFormat:@" · %@",self.checkpointNote]:@""];
    }
    return [NSString stringWithFormat:@"%@进度 已加载%lu位 offset=%ld 页=%ld（总人数未拿到）%@",
        mode,(unsigned long)self.members.count,(long)self.offset,(long)self.rosterPagesLoaded,
        self.checkpointNote.length?[NSString stringWithFormat:@" · %@",self.checkpointNote]:@""];
}
- (NSString *)rosterCheckpointPath{
    NSString *base=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
    if(!base.length)return [NSTemporaryDirectory() stringByAppendingPathComponent:@"rosterCheckpoint.v1.plist"];
    NSString *dir=[base stringByAppendingPathComponent:@"dyyin"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"rosterCheckpoint.v1.plist"];
}
- (NSString *)rosterCheckpointKey{
    return [NSString stringWithFormat:@"%@|%@",self.anchorUID?:@"",self.rosterModeType?:@"1"];
}
- (void)saveRosterCheckpoint{
    if(!self.anchorUID.length||!self.members.count)return;
    @try{
        // 1.1.4 断点全量清洗/序列化/读旧文件/落盘全后台，主线程只快照引用
        NSArray *membersSnap=[self.members copy];
        NSDictionary *entry=@{
            @"anchorUID":self.anchorUID,@"anchorName":self.anchorName?:@"",@"anchorHandle":self.anchorHandle?:@"",
            @"anchorSecUID":self.anchorSecUID?:@"",@"clubName":self.clubName?:@"",
            @"total":self.total?:@0,@"litCount":self.litCount?:@0,@"todayNew":self.todayNew?:@0,
            @"offset":@(self.offset),@"hasMore":@(self.hasMore),@"bestType":self.bestType?:self.rosterModeType?:@"1",
            @"bestSource":self.bestSource?:@"1",@"bestChannel":self.bestChannel?:@"web",
            @"rawTotal":@(self.rawTotal),@"dedupDropped":@(self.dedupDropped),
            @"rosterPagesLoaded":@(self.rosterPagesLoaded),@"updatedAt":@(NSDate.date.timeIntervalSince1970),
            @"clubID":self.clubID?:@"",@"segment":self.rosterModeType?:@"1",
            @"lastMemberKey":ACStr([self.members.lastObject isKindOfClass:NSDictionary.class]?(self.members.lastObject[@"secUID"]?:self.members.lastObject[@"sec_uid"]):@"").length
                ?ACStr(self.members.lastObject[@"secUID"]?:self.members.lastObject[@"sec_uid"]):ACStr([self.members.lastObject isKindOfClass:NSDictionary.class]?self.members.lastObject[@"uid"]:@""),
            @"members":membersSnap?:@[]};
        self.checkpointNote=[NSString stringWithFormat:@"断点已保存 offset=%ld", (long)self.offset];
        NSString *path=[self rosterCheckpointPath]; NSString *key=[self rosterCheckpointKey];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
            @try{ NSMutableDictionary *all=ACSanitizeCache([NSDictionary dictionaryWithContentsOfFile:path]);
                  NSMutableDictionary *e=[entry mutableCopy];
                  e[@"members"]=ACPlistSafe(membersSnap,0)?:@[];
                  all[key]=e; [all writeToFile:path atomically:YES]; }@catch(__unused NSException *ex){}
        });
    }@catch(__unused NSException *e){}
}
- (BOOL)loadRosterCheckpoint{
    if(!self.anchorUID.length)return NO;
    @try{
        NSDictionary *all=[NSDictionary dictionaryWithContentsOfFile:[self rosterCheckpointPath]];
        NSDictionary *entry=[all[[self rosterCheckpointKey]] isKindOfClass:NSDictionary.class]?all[[self rosterCheckpointKey]]:nil;
        NSArray *saved=[entry[@"members"] isKindOfClass:NSArray.class]?entry[@"members"]:nil;
        if(!entry||!saved.count)return NO;
        NSMutableArray *rows=[NSMutableArray new];
        for(id row in saved)if([row isKindOfClass:NSDictionary.class])[rows addObject:[row mutableCopy]];
        if(!rows.count)return NO;
        self.members=rows;
        self.memberKeys=[NSMutableSet new];
        for(NSDictionary *r in rows)if([r[@"key"] length])[self.memberKeys addObject:r[@"key"]];
        self.offset=[entry[@"offset"] integerValue];
        self.hasMore=[entry[@"hasMore"] boolValue];
        self.bestType=ACStr(entry[@"bestType"]).length?ACStr(entry[@"bestType"]):self.rosterModeType;
        self.bestSource=ACStr(entry[@"bestSource"]).length?ACStr(entry[@"bestSource"]):@"1";
        self.bestChannel=ACStr(entry[@"bestChannel"]).length?ACStr(entry[@"bestChannel"]):@"web";
        self.rawTotal=[entry[@"rawTotal"] integerValue];
        self.dedupDropped=[entry[@"dedupDropped"] integerValue];
        self.rosterPagesLoaded=[entry[@"rosterPagesLoaded"] integerValue];
        if(!self.total&&[entry[@"total"] longLongValue]>0)self.total=entry[@"total"];
        if(!self.litCount&&[entry[@"litCount"] longLongValue]>0)self.litCount=entry[@"litCount"];
        if(!self.todayNew&&entry[@"todayNew"])self.todayNew=entry[@"todayNew"];
        if(!self.clubName.length)self.clubName=ACStr(entry[@"clubName"]);
        if(!self.clubID.length&&ACStr(entry[@"clubID"]).length){ self.clubID=ACStr(entry[@"clubID"]); self.clubIDSource=@"断点恢复"; }
        self.rosterSource=[self.rosterModeType isEqual:@"0"]?@"type=0点亮名册（断点续拉）":@"type=1全量名册（断点续拉）";
        // 旧版98行误判截断存的hasMore=NO：未达总人数且offset>0则复活，点状态行可续拉
        { long long tgt=[self rosterTargetCount];
          if(!self.hasMore&&self.offset>0&&(!tgt||(long long)self.members.count<tgt))self.hasMore=YES; }
        self.checkpointLoaded=YES;
        self.checkpointNote=[NSString stringWithFormat:@"已恢复断点 offset=%ld", (long)self.offset];
        self.pausedByLimit=self.hasMore;
        self.awaitingPageRetry=NO; self.awaitingRetry=NO; self.lastOK=YES;
        [self.diag addObject:[NSString stringWithFormat:@"名册断点: 恢复%@，已加载%lu位 offset=%ld hasMore=%@；不自动请求，点状态行继续每轮1000位",
            [self.rosterModeType isEqual:@"0"]?@"点亮":@"全部",(unsigned long)self.members.count,
            (long)self.offset,self.hasMore?@"是":@"否"]];
        return YES;
    }@catch(__unused NSException *e){ return NO; }
}
- (void)rosterModeTapped{
    self.rosterModeType=[self.rosterModeType isEqual:@"0"]?@"1":@"0";
    [self.rosterModeBtn setTitle:[self.rosterModeType isEqual:@"0"]?@"只拉点亮":@"全部成员" forState:UIControlStateNormal];
    self.statusLabel.text=[self.rosterModeType isEqual:@"0"]
        ?@"已切到只拉点亮（type=0），重新点查询生效；断点与全部成员分开保存"
        :@"已切到全部成员（type=1，含点亮+熄灭），重新点查询生效；断点与点亮分开保存";
}
- (void)restartRosterTapped{
    if(!self.anchorUID.length){ self.statusLabel.text=@"先查询一个主播，再清除断点"; return; }
    @try{
        NSMutableDictionary *all=ACSanitizeCache([NSDictionary dictionaryWithContentsOfFile:[self rosterCheckpointPath]]);
        [all removeObjectForKey:[self rosterCheckpointKey]];
        [all writeToFile:[self rosterCheckpointPath] atomically:YES];
    }@catch(__unused NSException *e){}
    self.checkpointLoaded=NO; self.checkpointNote=@"断点已清除";
    self.statusLabel.text=@"当前主播断点已清除，重新点查询将从 offset=0 拉取";
    [self.diag addObject:@"名册断点: 用户清除当前主播/模式断点"];
}
- (NSString *)csvEscaped:(NSString *)value{
    NSString *t=value?:@"";
    return [NSString stringWithFormat:@"\"%@\"",[t stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""]];
}
- (void)exportRosterTapped{
    if(!self.members.count){ self.statusLabel.text=@"还没有已加载成员，先查询再导出"; return; }
    @try{
        NSString *base=NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject
            ?:NSTemporaryDirectory();
        NSString *dir=[base stringByAppendingPathComponent:@"dyyin-exports"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSDateFormatter *df=[NSDateFormatter new]; df.dateFormat=@"yyyyMMdd-HHmmss";
        NSString *stamp=[df stringFromDate:NSDate.date];
        NSString *who=self.anchorHandle.length?self.anchorHandle:(self.anchorUID.length>4?[self.anchorUID substringFromIndex:self.anchorUID.length-4]:@"anchor");
        who=[[who componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>| "]] componentsJoinedByString:@"_"];
        NSString *mode=[self.rosterModeType isEqual:@"0"]?@"lit":@"all";
        NSString *csvPath=[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"fansclub-%@-%@-%@.csv",who,mode,stamp]];
        NSString *jsonPath=[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"fansclub-%@-%@-%@.json",who,mode,stamp]];
        [[NSFileManager defaultManager] createFileAtPath:csvPath contents:nil attributes:nil];
        [[NSFileManager defaultManager] createFileAtPath:jsonPath contents:nil attributes:nil];
        NSFileHandle *csv=[NSFileHandle fileHandleForWritingAtPath:csvPath];
        NSFileHandle *json=[NSFileHandle fileHandleForWritingAtPath:jsonPath];
        if(!csv||!json){ self.statusLabel.text=@"导出失败：文件创建不了"; return; }
        [csv writeData:[@"name,handle,uid,sec_uid,level,lit,intimacy,pay_level,admin,avatar_key,masked\n" dataUsingEncoding:NSUTF8StringEncoding]];
        NSDictionary *meta=@{@"anchor_name":self.anchorName?:@"",@"anchor_handle":self.anchorHandle?:@"",
            @"club_name":self.clubName?:@"",@"mode":mode,@"loaded":@(self.members.count),
            @"total":self.total?:@0,@"lit_count":self.litCount?:@0,@"offset":@(self.offset),
            @"has_more":@(self.hasMore),@"exported_at":stamp};
        NSData *metaData=[NSJSONSerialization dataWithJSONObject:meta options:0 error:nil];
        [json writeData:[@"{\"meta\":" dataUsingEncoding:NSUTF8StringEncoding]];
        if(metaData)[json writeData:metaData];
        [json writeData:[@",\"members\":[" dataUsingEncoding:NSUTF8StringEncoding]];
        BOOL first=YES;
        for(NSDictionary *m in [self.members copy]){
            if(![m isKindOfClass:NSDictionary.class])continue;
            NSString *name=ACStr(m[@"name"]),*handle=ACValidHandle(ACStr(m[@"handle"]))?ACStr(m[@"handle"]):@"";
            BOOL masked=ACMaskedValue(name)||!handle.length;
            NSArray *fields=@[[self csvEscaped:name],[self csvEscaped:handle],[self csvEscaped:ACStr(m[@"uid"])],
                [self csvEscaped:ACStr(m[@"secUID"])],[NSString stringWithFormat:@"%ld",(long)[m[@"level"] integerValue]],
                [m[@"lit"] boolValue]?@"1":@"0",[NSString stringWithFormat:@"%lld",[m[@"intimacy"] longLongValue]],
                [NSString stringWithFormat:@"%ld",(long)[m[@"payLevel"] integerValue]],
                ([m[@"admin"] boolValue]||[m[@"roomAdmin"] boolValue])?@"1":@"0",
                [self csvEscaped:ACAvatarKeysFromRow(m).firstObject?:@""],masked?@"1":@"0"];
            [csv writeData:[[[fields componentsJoinedByString:@","] stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
            NSDictionary *row=@{@"name":name,@"handle":handle,@"uid":ACStr(m[@"uid"]),@"sec_uid":ACStr(m[@"secUID"]),
                @"level":ACNum(m[@"level"])?:@0,@"lit":@([m[@"lit"] boolValue]),
                @"intimacy":ACNum(m[@"intimacy"])?:@0,@"pay_level":ACNum(m[@"payLevel"])?:@(-1),
                @"admin":@([m[@"admin"] boolValue]||[m[@"roomAdmin"] boolValue]),
                @"avatar_keys":ACAvatarKeysFromRow(m),@"masked":@(masked)};
            NSData *rowData=[NSJSONSerialization dataWithJSONObject:row options:0 error:nil];
            if(rowData){
                if(!first)[json writeData:[@"," dataUsingEncoding:NSUTF8StringEncoding]];
                first=NO;
                [json writeData:rowData];
            }
        }
        [json writeData:[@"]}" dataUsingEncoding:NSUTF8StringEncoding]];
        [csv closeFile]; [json closeFile];
        long long target=[self rosterTargetCount];
        NSString *note=target>0&&(long long)self.members.count<target
            ?[NSString stringWithFormat:@"已导出当前%lu位（目标%@，未拉完；断点offset=%ld可继续）",
                (unsigned long)self.members.count,ACFmt(@(target)),(long)self.offset]
            :[NSString stringWithFormat:@"已导出%lu位",(unsigned long)self.members.count];
        self.statusLabel.text=note;
        [self.diag addObject:[NSString stringWithFormat:@"名册导出: %@ CSV+JSON",note]];
        UIActivityViewController *share=[[UIActivityViewController alloc]
            initWithActivityItems:@[[NSURL fileURLWithPath:csvPath],[NSURL fileURLWithPath:jsonPath]] applicationActivities:nil];
        share.popoverPresentationController.sourceView=self.exportBtn;
        share.popoverPresentationController.sourceRect=self.exportBtn.bounds;
        [self presentViewController:share animated:YES completion:nil];
    }@catch(NSException *e){
        self.statusLabel.text=[NSString stringWithFormat:@"导出失败：%@",e.name?:@"异常"];
    }
}
// 一键脱敏判因诊断（复制诊断/接口检测共用）：按来源统计 mystery_man/打码/明文/身份可用，
// 只计数不记原值（不记昵称/抖音号/uid/sec 原文），最后给综合结论。
- (NSString *)desensitizeDiagLine{
    NSInteger mTotal=0,mMystery=0,mMasked=0,mClear=0,mIdentity=0;
    for(NSDictionary *mm in [self.members copy]){
        if(![mm isKindOfClass:NSDictionary.class])continue;
        mTotal++;
        if([mm[@"mysteryMan"] boolValue])mMystery++;
        NSString *name=ACStr(mm[@"name"]);
        if(name.length&&!ACMaskedValue(name))mClear++; else mMasked++;
        if(ACNumericUID(ACStr(mm[@"uid"]))||ACValidSecUID(ACStr(mm[@"secUID"])))mIdentity++;
    }
    NSInteger pTotal=0,pMasked=0,pClear=0,pIdentity=0;
    for(NSDictionary *pp in [self.realPool.allValues copy]){
        if(![pp isKindOfClass:NSDictionary.class])continue;
        pTotal++;
        NSString *name=ACStr(pp[@"name"]);
        if(name.length&&!ACMaskedValue(name))pClear++; else pMasked++;
        if(ACNumericUID(ACStr(pp[@"uid"]))||ACValidSecUID(ACStr(pp[@"secUID"])))pIdentity++;
    }
    NSString *conclusion;
    if(!mTotal)conclusion=@"尚无名册行，先查询再判因";
    else if(mClear*2>=mTotal)conclusion=@"名册多数明文，脱敏不严重，真名以名册为准";
    else if(mMystery*2>=mTotal&&mIdentity*2<mTotal)conclusion=@"平台 mystery_man 脱敏且身份键不足，只能靠头像/历史缓存回填，不编造";
    else if(mMasked*2>=mTotal&&mIdentity*2>=mTotal)conclusion=@"名册打码但身份键可用，可限量 profile 回填（并发1/间隔1.5秒）";
    else if(mMasked*2>=mTotal)conclusion=@"名册多数打码且 mystery 占比不高，疑静默降级（登陆态/签名/指纹不自洽）或平台脱敏";
    else conclusion=@"明文与打码混合，真名池/缓存合并补齐剩余打码行";
    return [NSString stringWithFormat:@"脱敏判因: 名册%ld位 mystery_man%ld 打码%ld 明文%ld 身份可用%ld；真名池%ld行 打码%ld 明文%ld 身份可用%ld；%@；%@（只计数不记原值）",
        (long)mTotal,(long)mMystery,(long)mMasked,(long)mClear,(long)mIdentity,
        (long)pTotal,(long)pMasked,(long)pClear,(long)pIdentity,
        DyyinFansWebSoftRejectSummaryV102(),conclusion];
}
- (void)copyDiag{
    NSMutableString *t=[NSMutableString stringWithFormat:@"查主播粉丝团诊断 %@ cookie15-20261225\n%@\n输入: %@\n主播: %@ 抖音号:%@ uid尾号:%@\n团名: %@ 总成员:%@ 点亮:%@ 今日新增:%@\n接口状态:\n%@\n去重: 接口原始 %ld 位 -> 去重后 %lu 位（丢弃 %ld）\n脱敏探针: %@\n字段keys:\n%@\n",
        DyyinVersionV103,ACBuildProof(),self.field.text?:@"",self.anchorName?:@"",self.anchorHandle?:@"",self.anchorUID.length>4?[self.anchorUID substringFromIndex:self.anchorUID.length-4]:@"",
        self.clubName?:@"",ACFmt(self.total),ACFmt(self.litCount),ACFmt(self.todayNew),
        [self.diag componentsJoinedByString:@"\n"],(long)self.rawTotal,
        (unsigned long)self.members.count,(long)self.dedupDropped,self.maskSummary?:@"未探",
        [self.fieldKeys componentsJoinedByString:@"\n"]];
    [t appendFormat:@"代次: %ld 丢弃过期回调: %ld 位成员: %lu 探针选用: %@\n",
        (long)self.queryGen,(long)self.droppedCallbacks,(unsigned long)self.members.count,self.maskSummary?:@"未探"];
    if(self.memberSource.length)[t appendFormat:@"成员来源: %@（备用数据源，非全量）\n",self.memberSource];
    [t appendFormat:@"名册全量: %@ 模式:%@ count=100/页 offset深翻（资料提示offset约5000~10000易返空，截断明示） has_more:%@ next_offset:%ld\n",
        [self rosterProgressText],[self.rosterModeType isEqual:@"0"]?@"只拉点亮 type=0":@"全部成员 type=1",
        self.lastHasMoreKnown?(self.lastHasMore?@"是":@"否"):@"未下发",(long)self.lastNextOffset];
    [t appendFormat:@"列表UI: members=%lu tableRows=%ld 可见行=%lu contentSize高=%.0f offsetY=%.0f table高=%.0f header高=%.0f\n",
        (unsigned long)self.members.count,(long)[self.tableView numberOfRowsInSection:0],
        (unsigned long)self.tableView.visibleCells.count,self.tableView.contentSize.height,
        self.tableView.contentOffset.y,self.tableView.bounds.size.height,
        self.tableView.tableHeaderView?self.tableView.tableHeaderView.frame.size.height:0];
    [t appendFormat:@"%@\n",[self acStageLine]];
    [t appendFormat:@"请求预算: 扩容%ld/4 profile%ld/8 搜索%ld/12 深挖%ld/3 身份回填入队%ld/12（名册分页每轮1000位另计，风控即停不自动重试）\n",
        (long)self.expandRequestCount,(long)self.profileRequestCount,(long)self.searchRequestCount,
        (long)self.deepRequestCount,(long)self.bfEnqueued];
    [t appendFormat:@"%@\n",[self desensitizeDiagLine]];
    if(self.cacheDiagSummary.length)[t appendFormat:@"%@\n",self.cacheDiagSummary];
    [t appendString:@"真名来源评估: 接入=历史缓存全索引/主播库/homepage相关/房管native/观众贡献榜1次/profile限量/搜索限量；不接自动链=follower/following(状态8)、guard/star_guard(404/-1011)、memberlist/summary/exclusive(-1011)、paygrade/panel/info/user-me(无映射或err401)\n"];
    NSInteger noID=0; for(NSDictionary *mm in self.members)if([mm[@"noValidID"] boolValue])noID++;
    [t appendFormat:@"资料补全统计: 原始%lu 有效UID%ld 有效sec%ld 无有效身份%ld 缓存命中%ld 实际请求%ld 成功%ld 失败%ld 身份不匹配%ld 接口脱敏%ld 已入队%ld/12\n",(unsigned long)self.members.count,(long)self.bfValidUID,(long)self.bfValidSec,(long)noID,(long)self.bfCacheHit,(long)self.bfRequested,(long)self.bfOK,(long)self.bfFail,(long)self.bfMismatch,(long)self.bfAPIMasked,(long)self.bfEnqueued];
    [t appendFormat:@"未补全分类: A无有效UID/sec=%ld B接口不支持/未请求=%ld C请求失败=%ld D接口返回脱敏=%ld E身份不匹配未关联=%ld F缓存命中=%ld\n",(long)noID,(long)MAX(0,(NSInteger)self.members.count-self.bfRequested-noID),(long)self.bfFail,(long)self.bfAPIMasked,(long)self.bfMismatch,(long)self.bfCacheHit];
    [t appendFormat:@"真名合并总计: 本轮累计匹配%ld 位（真名池去重后总量 %lu 行，本轮新增%ld 重复%ld 拒绝%ld；昵称缓存总量%lu 本轮新增%ld；身份缓存总量%lu 本轮新增%ld；历史合并缓存总量%lu）\n",
        (long)self.mergeMatched,(unsigned long)self.realPool.count,(long)self.poolSessionInserted,(long)self.poolSessionDuplicate,(long)self.poolSessionReject,
        (unsigned long)self.nicknameCache.count,(long)self.nicknameSessionInserted,
        (unsigned long)self.identityCache.count,(long)self.identitySessionInserted,(unsigned long)[self bfCacheDict].count];
    {
        NSDictionary *st=self.t0StageStats?:@{};
        NSMutableArray *reasons=[NSMutableArray new];
        for(NSString *k in [[st allKeys] sortedArrayUsingSelector:@selector(compare:)])
            if([k hasPrefix:@"reject_"])[reasons addObject:[NSString stringWithFormat:@"%@=%ld",[k substringFromIndex:7],(long)[st[k] integerValue]]];
        [t appendFormat:@"t0逐阶段累计: raw=%ld parsed=%ld user_info=%ld nickname_valid=%ld identity_valid=%ld identity_verified=%ld pool_insert=%ld duplicate=%ld reject=%ld 拒绝原因{%@} nickname_cache_insert=%ld identity_cache_insert=%ld 路径=data.club_user_list[].user_info.nickname\n",
            (long)[st[@"raw"] integerValue],(long)[st[@"parsed"] integerValue],(long)[st[@"user_info"] integerValue],
            (long)[st[@"nickname_valid"] integerValue],(long)[st[@"identity_valid"] integerValue],(long)[st[@"identity_verified"] integerValue],
            (long)[st[@"insert"] integerValue],(long)[st[@"duplicate"] integerValue],(long)[st[@"reject"] integerValue],
            reasons.count?[reasons componentsJoinedByString:@","]:@"无",
            (long)[st[@"nickname_insert"] integerValue],(long)[st[@"identity_insert"] integerValue]];
        NSMutableDictionary *states=[NSMutableDictionary new]; NSInteger unmatched=0;
        for(NSDictionary *mm in self.members){
            NSString *ps=mm[@"profileState"]?:@"NO_ID";
            states[ps]=@([states[ps] integerValue]+1);
            if(ACMaskedValue(mm[@"name"]?:@"")||!ACValidHandle(mm[@"handle"]?:@""))unmatched++;
        }
        NSMutableArray *sp=[NSMutableArray new];
        for(NSString *k in @[@"NO_ID",@"MASKED_ID",@"PUBLIC_NICKNAME_ONLY",@"CACHE_MATCHED",@"QUEUED",@"REQUESTING",@"SUCCESS",@"FAILED",@"IDENTITY_MISMATCH"])
            [sp addObject:[NSString stringWithFormat:@"%@=%ld",k,(long)[states[k] integerValue]]];
        [t appendFormat:@"资料状态: %@ 当前未匹配%ld\n",[sp componentsJoinedByString:@" "],(long)unmatched];
    }
    {
        NSInteger mYes=0,mNo=0,mUnk=0,gYes=0,gNo=0,gUnk=0,mEv=0,gEv=0,aYes=0,aEv=0;
        for(NSDictionary *mm in self.members){
            NSString *ms=mm[@"memberState"]?:@"unknown",*gs=mm[@"guardianState"]?:@"unknown";
            if([ms isEqual:@"member"])mYes++; else if([ms isEqual:@"not_member"])mNo++; else mUnk++;
            if([gs isEqual:@"guardian"])gYes++; else if([gs isEqual:@"not_guardian"])gNo++; else gUnk++;
            if([mm[@"memberEvidence"] length])mEv++;
            if([mm[@"guardianEvidence"] length])gEv++;
            if([mm[@"admin"] boolValue])aYes++;
            if([mm[@"adminEvidence"] length])aEv++;
        }
        [t appendFormat:@"会员/星守护命中: 专属会员 已加入%ld 未加入%ld 待确认%ld（证据字段命中%ld行） 星守护 已开通%ld 未开通%ld 待确认%ld（证据字段命中%ld行）\n",
            (long)mYes,(long)mNo,(long)mUnk,(long)mEv,(long)gYes,(long)gNo,(long)gUnk,(long)gEv];
        {
            NSMutableDictionary *gDist=[NSMutableDictionary new],*gSrc=[NSMutableDictionary new];
            NSInteger gNoLevel=0;
            for(NSDictionary *mm in self.members){
                if(![mm[@"guardianState"] isEqual:@"guardian"])continue;
                NSInteger gl=[mm[@"guardianLevel"] integerValue];
                if(gl>0){ NSString *gk=[NSString stringWithFormat:@"Lv%ld",(long)gl]; gDist[gk]=@([gDist[gk] integerValue]+1);
                    NSString *src=ACStr(mm[@"guardianLevelSource"]); if(!src.length)src=@"无来源(不应显示)";
                    gSrc[src]=@([gSrc[src] integerValue]+1);
                }else gNoLevel++;
            }
            NSMutableArray *gd=[NSMutableArray new],*gsd=[NSMutableArray new];
            for(NSString *k in [[gDist allKeys] sortedArrayUsingSelector:@selector(compare:)])
                [gd addObject:[NSString stringWithFormat:@"%@:%ld",k,(long)[gDist[k] integerValue]]];
            for(NSString *k in [[gSrc allKeys] sortedArrayUsingSelector:@selector(compare:)])
                [gsd addObject:[NSString stringWithFormat:@"%@:%ld",k,(long)[gSrc[k] integerValue]]];
            [t appendFormat:@"星守护等级分布: {%@} 已开通无等级%ld位（不显示Lv） 等级来源{%@}（只认guard字段，不借灯牌/徽章content.level）\n",
                gd.count?[gd componentsJoinedByString:@","]:@"无", (long)gNoLevel,
                gsd.count?[gsd componentsJoinedByString:@","]:@"无"];
            NSInteger iconApi=0,iconCdn=0,iconCapsule=0,uriAdvanced=0,uriStarGuard=0,uriOther=0;
            for(NSDictionary *mm in self.members){
                if(![mm[@"guardianState"] isEqual:@"guardian"])continue;
                NSString *bs=ACStr(mm[@"guardianBadgeSource"]);
                NSString *burl=ACStr(mm[@"guardianBadgeURL"]).lowercaseString;
                if([burl containsString:@"star_guard_advanced"])uriAdvanced++;
                else if([burl containsString:@"star_guard"])uriStarGuard++;
                else if(burl.length)uriOther++;
                if([burl containsString:@"star_guard"]&&([bs containsString:@"接口"]))iconApi++;
                else if([burl containsString:@"star_guard"])iconCdn++;
                else if([mm[@"level"] integerValue]>=1&&[mm[@"level"] integerValue]<=20)iconCdn++; // 行内按灯牌等级拼官方图
                else iconCapsule++;
            }
            [t appendFormat:@"星守护图标实际显示: 接口star_guard徽章图%ld位 官方star_guard拼图%ld位 无图标%ld位（之前那种带星旋纹星守护徽章，不要灯牌爱心胶囊/蓝色爱心/紫盾；完整显示不截断；拼图数字为明确守护/灯牌等级，文字不显示假Lv）接口徽章uri类别: star_guard_advanced%ld 其他star_guard%ld 非官方/其他%ld\n",
                (long)iconApi,(long)iconCdn,(long)iconCapsule,(long)uriAdvanced,(long)uriStarGuard,(long)uriOther];
        }
        {
            NSInteger iYes=0,iToday=0;
            for(NSDictionary *mm in self.members){
                if([mm[@"intimacyKnown"] boolValue]&&[mm[@"intimacy"] isKindOfClass:NSNumber.class])iYes++;
                if([mm[@"intimacyToday"] longLongValue]>0)iToday++;
            }
            [t appendFormat:@"亲密度命中: 有亲密度%ld位/名册%lu位 今日增加%ld位（接口没给不显示）\n",
                (long)iYes,(unsigned long)self.members.count,(long)iToday];
        }
        {
            NSInteger badgeApi=0,badgeRed=0;
            for(NSDictionary *mm in self.members){
                if(ACStr(mm[@"clubBadgeURL"]).length&&[ACStr(mm[@"clubBadgeSource"]) hasPrefix:@"接口图"])badgeApi++;
                if([mm[@"clubRed"] boolValue])badgeRed++;
            }
            NSString *colorText=[self.clubColorState isEqual:@"red"]?@"红色（人气榜）"
                :[self.clubColorState isEqual:@"normal"]?@"普通":@"未确认";
            [t appendFormat:@"粉丝团颜色: %@（依据: %@；成员接口徽章证据图%ld位 红色证据%ld位）\n",
                colorText,self.clubColorBasis.length?self.clubColorBasis:@"无明确字段/徽章证据，不猜",
                (long)badgeApi,(long)badgeRed];
        }
        {
            NSInteger badgeColored=0,badgeDim=0,badgeAdvanced=0;
            NSInteger badgeLocalDisplay=0,badgeApiFallback=0,badgeNoDisplay=0;
            for(NSDictionary *mm in self.members){
                NSString *uri=ACStr(mm[@"clubBadgeURI"]).lowercaseString;
                if(uri.length){
                    if([uri containsString:@"lightdown"]||[uri containsString:@"light_down"]||[uri containsString:@"gray"]
                       ||[uri containsString:@"grey"]||[uri containsString:@"dark"]||[uri containsString:@"unlit"])badgeDim++;
                    else { badgeColored++; if([uri containsString:@"advanced"])badgeAdvanced++; }
                }
                // 显示口径与 RowCell 一致：本地橙胶囊优先（红色团也不例外），
                // 本地图不可用（等级不在1-20）才接口图兜底，都没有则无图标。
                NSInteger lv=[mm[@"level"] integerValue];
                if(lv>=1&&lv<=20)badgeLocalDisplay++;
                else if(ACStr(mm[@"clubBadgeURL"]).length)badgeApiFallback++;
                else badgeNoDisplay++;
            }
            if([self.typePoolAdded[@"0"] integerValue]==0)
                [t appendFormat:@"t0入池0原因: %@（已走变体/status/t3/t4/搜索回填提前）\n",self.t0ZeroReason.length?self.t0ZeroReason:@"探针未返回真名行"];
            [t appendFormat:@"调度与缓存: msToken来源:%@ t0脱敏:%@ 缓存立即套用真名%ld位 房管%ld位 队列:%@\n",
                DyyinFansWebMSTokenSourceV102(),self.t0MaskedSeen?@"是（已轮换重试/冷却中）":@"否",
                (long)self.cacheNameApplied,(long)self.cacheAdminApplied,DyyinFansWebQueueSummaryV102()];
            [t appendFormat:@"灯牌图标显示: 本地橙胶囊%ld位 接口图兜底%ld位 无图标%ld位（全部本地优先，红色团不例外；接口徽章证据变体 彩色%ld位 advanced%ld位 淡色/熄灭%ld位）\n",
                (long)badgeLocalDisplay,(long)badgeApiFallback,(long)badgeNoDisplay,
                (long)badgeColored,(long)badgeAdvanced,(long)badgeDim];
        }
        [t appendFormat:@"管理命中: 管理%ld位（证据字段命中%ld行）%@\n",
            (long)aYes,(long)aEv,aYes?@"":@"（接口未给管理字段时为0，行内不显示）"];
        NSInteger raYes=0; for(NSDictionary *mm in self.members)if([mm[@"roomAdmin"] boolValue])raYes++;
        NSInteger poolRA=0; for(NSDictionary *pp in self.realPool.allValues)if([pp[@"roomAdmin"] boolValue])poolRA++;
        [t appendFormat:@"增强通道: %@ club_id:%@（来源:%@%@） room_id:%@（来源:%@%@） 开播状态:%@\n",
            (self.clubID.length||(self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"]))?@"全量模式（任一恢复）":@"降级模式（web分页主链路，增强通道不可用）",
            self.clubID.length?@"有":@"无",self.clubIDSource.length?self.clubIDSource:@"无",
            self.clubID.length?@"":[NSString stringWithFormat:@" 原因:%@",self.clubFallbackReason.length?self.clubFallbackReason:@"接口未下发/反查无匹配"],
            (self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"])?@"有":@"无",self.roomIDSource.length?self.roomIDSource:@"无",
            (self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"])?@"":[NSString stringWithFormat:@" 原因:%@",self.roomFallbackReason.length?self.roomFallbackReason:@"接口未下发/未开播"],
            self.liveStateText.length?self.liveStateText:@"未知"];
        [self loadRoomAdminCache];
        NSString *adminCacheTime=@"无";
        if(self.roomAdminCacheUpdatedAt.longLongValue>0){
            NSDateFormatter *df=[NSDateFormatter new]; df.dateFormat=@"yyyy-MM-dd HH:mm"; df.locale=[NSLocale localeWithLocaleIdentifier:@"zh_CN"];
            adminCacheTime=[df stringFromDate:[NSDate dateWithTimeIntervalSince1970:self.roomAdminCacheUpdatedAt.doubleValue]];
        }
        [t appendFormat:@"直播间房管命中: 名册已标记%ld 位 真名池房管行%ld room_id:%@ web_rid:%@ admin名单:%@ 本轮名单%lu个（uid%lu/open%lu） 缓存名单%lu个（uid%lu/open%lu，更新%@%@） 标记来源 本轮%ld位/缓存%ld位%@\n",
            (long)raYes,(long)poolRA,
            (self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"])?@"有":@"无",
            self.anchorWebRID.length?@"有":@"无",
            self.roomAdminNote.length?self.roomAdminNote:@"未解析（进房未跑/无room）",
            (unsigned long)(self.roomAdminUIDs.count+self.roomAdminOpenIDs.count),
            (unsigned long)self.roomAdminUIDs.count,(unsigned long)self.roomAdminOpenIDs.count,
            (unsigned long)(self.roomAdminCacheUIDs.count+self.roomAdminCacheOpenIDs.count),
            (unsigned long)self.roomAdminCacheUIDs.count,(unsigned long)self.roomAdminCacheOpenIDs.count,
            adminCacheTime,
            self.roomAdminCacheEvidence.length?[NSString stringWithFormat:@"，证据:%@",self.roomAdminCacheEvidence]:@"",
            (long)self.roomAdminLiveMarked,(long)self.roomAdminCacheMarked,
            self.roomAdminCacheMarked>0?@"（房管来自缓存）":@""];
        [t appendFormat:@"房管名单匹配路径: 直配uid%ld位 池映射%ld位 缓存映射%ld位 未匹配%ld位（无身份映射%ld 映射不在已加载名册%ld 映射歧义%ld；admin uid只记个数）\n",
            (long)self.roomAdminMatchDirect,(long)self.roomAdminMatchPool,(long)self.roomAdminMatchCache,
            (long)self.roomAdminUnmatched,(long)self.roomAdminUnmatchedNoMap,
            (long)self.roomAdminUnmatchedNoRoster,(long)self.roomAdminUnmatchedAmbiguous];
        // user_role 值分布 + is_in_room/car 权限统计（名册+真名池去重口径分开报，数值枚举不猜含义）
        NSMutableDictionary *roleDist=[NSMutableDictionary new],*poolRoleDist=[NSMutableDictionary new];
        NSInteger inRoomYes=0,inRoomKnown=0,carYes=0,carKnown=0,roleAdminYes=0;
        for(NSDictionary *mm in self.members){
            NSString *rv=ACStr(mm[@"userRole"]); if(rv.length)roleDist[rv]=@([roleDist[rv] integerValue]+1);
            if([mm[@"isInRoomKnown"] boolValue]){ inRoomKnown++; if([mm[@"isInRoom"] boolValue])inRoomYes++; }
            if([mm[@"carMgmtKnown"] boolValue]){ carKnown++; if([mm[@"carMgmt"] boolValue])carYes++; }
            if([ACStr(mm[@"roomAdminEvidence"]) containsString:@"user_role"])roleAdminYes++;
        }
        for(NSDictionary *pp in self.realPool.allValues){
            NSString *rv=ACStr(pp[@"userRole"]); if(rv.length)poolRoleDist[rv]=@([poolRoleDist[rv] integerValue]+1);
        }
        NSMutableArray *rd=[NSMutableArray new],*prd=[NSMutableArray new];
        for(NSString *k in [[roleDist allKeys] sortedArrayUsingSelector:@selector(compare:)])
            [rd addObject:[NSString stringWithFormat:@"%@:%ld",k,(long)[roleDist[k] integerValue]]];
        for(NSString *k in [[poolRoleDist allKeys] sortedArrayUsingSelector:@selector(compare:)])
            [prd addObject:[NSString stringWithFormat:@"%@:%ld",k,(long)[poolRoleDist[k] integerValue]]];
        [t appendFormat:@"user_role分布: 名册{%@} 真名池{%@} 房管文案标记%ld位（数值枚举含义未证实不标，明确房管文案才标）\n",
            rd.count?[rd componentsJoinedByString:@","]:@"无字段",prd.count?[prd componentsJoinedByString:@","]:@"无字段",(long)roleAdminYes];
        [t appendFormat:@"is_in_room统计: 在房%ld/已知%ld（名册%lu） with_car_management_permission: 有%ld/已知%ld\n",
            (long)inRoomYes,(long)inRoomKnown,(unsigned long)self.members.count,(long)carYes,(long)carKnown];
        { // 任意主播全功能验收逐项命中（大团小团新团同口径，不靠缓存单独判定）
            NSInteger realName=0,adminN=0,intimN=0,badgeN=0,memberN=0,guardN=0,guardIconN=0,redN=0;
            for(NSDictionary *mm in self.members){
                if(!ACMaskedValue(ACStr(mm[@"name"]))&&ACValidHandle(ACStr(mm[@"handle"])))realName++;
                if([mm[@"roomAdmin"] boolValue])adminN++;
                if([mm[@"intimacyKnown"] boolValue])intimN++;
                if([mm[@"level"] integerValue]>0)badgeN++;
                if([mm[@"memberState"] isEqual:@"member"])memberN++;
                if([mm[@"guardianState"] isEqual:@"guardian"]){ guardN++; if(ACStr(mm[@"guardianBadgeURL"]).length)guardIconN++; }
                if([mm[@"clubRed"] boolValue])redN++;
            }
            [t appendFormat:@"全功能验收: 解析%@ 名册%lu位 真名%ld位(合并%ld) 房管%ld位(池房管行%ld 本轮名单%lu个) 亲密度%ld位 灯牌%ld位 专属会员%ld位 星守护%ld位(接口/拼图图标%ld位 本地胶囊%ld位) 红色粉丝团%@(红色证据%ld位) t0入池%ld t3入池%ld t4入池%ld\n",
                self.anchorUID.length?@"成功":@"失败",(unsigned long)self.members.count,(long)realName,(long)self.mergeMatched,
                (long)adminN,(long)poolRA,(unsigned long)(self.roomAdminUIDs.count+self.roomAdminOpenIDs.count),
                (long)intimN,(long)badgeN,(long)memberN,(long)guardN,(long)guardIconN,(long)(guardN-guardIconN),
                [self.clubColorState isEqual:@"red"]?@"是":[self.clubColorState isEqual:@"normal"]?@"普通":@"未确认",(long)redN,
                (long)[self.typePoolAdded[@"0"] integerValue],(long)[self.typePoolAdded[@"3"] integerValue],(long)[self.typePoolAdded[@"4"] integerValue]];
            [t appendFormat:@"深挖来源: 已试%ld个 匹配%ld位 进房变体待冷却重试:%@\n",
                (long)self.deepSourceCount,(long)self.deepSourceMatched,self.adminVariantDeferred?@"是":@"否"];
        }
    }
    if(!self.members.count)
        [t appendFormat:@"结论: %@（homepage=%@ club_info=%@ 探针正常0行=%@ 探针被拒=%ld 解析采用=%@）\n",
            [self clubFailureText],self.homeStatus.length?self.homeStatus:@"未跑",
            self.homeClubInfo?@"有":@"无",self.probeOKZero?@"是":@"否",(long)self.probeRejected,
            self.resolveRouteText.length?self.resolveRouteText:@"未知"];
    UIPasteboard.generalPasteboard.string=t;
    self.statusLabel.text=@"诊断已复制";
}
- (void)setQuerying:(BOOL)on{
    _querying=on; self.searchBtn.enabled=!on;
    [self.searchBtn setTitle:on?@"查询中…":@"查询粉丝团灯牌" forState:UIControlStateNormal];
    self.searchBtn.alpha=on?0.55:1.0;
}
// 代次校验：回调捕获查询开始时的代次，与当前不一致=旧查询残留，丢弃防覆盖。
// 当前查询代次在 search 开始时递增后固定，自身回调恒相等，不会误杀（吸取旧防串查教训）。
- (BOOL)staleGen:(NSInteger)gen{
    if(gen==self.queryGen)return NO;
    self.droppedCallbacks++; return YES;
}
- (BOOL)strictHandleInput:(NSString *)input{
    // 只有纯抖音号形态才严格校验 handle；昵称/纯数字(uid或号)/链接/sec_uid 不误杀。
    if(!input.length||[input containsString:@"http"]||[input containsString:@" "]||[input containsString:@"："]||[input containsString:@":"])return NO;
    if([input hasPrefix:@"MS4wLjAB"])return NO;
    if(![input canBeConvertedToEncoding:NSASCIIStringEncoding])return NO;
    if([input rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location==NSNotFound)return NO; // 纯数字
    return YES;
}
- (void)noteResolvePerson:(NSDictionary *)person{
    if([person[@"resolveDiag"] isKindOfClass:NSArray.class])
        for(id line in person[@"resolveDiag"])if([line isKindOfClass:NSString.class])[self.diag addObject:[@"主播解析: " stringByAppendingString:line]];
    self.resolveRouteText=ACStr(person[@"resolveRoute"]);
    if(self.resolveRouteText.length)[self.diag addObject:[NSString stringWithFormat:@"主播解析: 最终采用=%@",self.resolveRouteText]];
    if(ACStr(person[@"webRID"]).length)self.anchorWebRID=ACStr(person[@"webRID"]);
}
- (void)noteResolveError:(NSError *)error{
    if([error.userInfo[@"DyyinFansResolveDiag"] isKindOfClass:NSArray.class])
        for(id line in error.userInfo[@"DyyinFansResolveDiag"])if([line isKindOfClass:NSString.class])[self.diag addObject:[@"主播解析: " stringByAppendingString:line]];
    NSString *cat=ACStr(error.userInfo[@"DyyinFansResolveCategory"]);
    [self.diag addObject:[NSString stringWithFormat:@"主播解析: 失败分类=%@ err%ld",cat.length?cat:@"解析失败",(long)error.code]];
}
- (NSString *)rosterParamSummary:(NSString *)channel type:(NSString *)type{
    // 名册参数清单（只记有无与尾号）：资料/旧版成功形态 anchor_id+sec_anchor_id+source=1+type+offset+count，
    // club_id/room_id 不在 club_user_list 参数表内，1.0.4 起多带疑似触发 native -11001，1.0.9 起不带。
    NSString *uid=self.anchorUID?:@"";
    return [NSString stringWithFormat:@"参数[通道:%@ anchor_id:%@(尾%@) sec_anchor_id:%@ club_id:%@(名册不带) room_id:%@(名册不带) source=1 type=%@ offset=0 count=100]",
        channel?:@"",uid.length?@"有":@"无",uid.length>4?[uid substringFromIndex:uid.length-4]:uid,
        self.anchorSecUID.length?@"有":@"无(缺sec native易-11001)",
        self.clubID.length?@"有":@"无",
        (self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"])?@"有":@"无",type?:@"1"];
}
- (NSString *)clubFailureText{
    if(self.probeNative11001&&DyyinFansWebRiskReasonV102())
        return [NSString stringWithFormat:@"web风控冷却中（剩%ld秒），native成员接口被拒(-11001)；等冷却后点这里重试（走web兜底一次），连续点会延长封控",
            (long)DyyinFansWebRiskRemainingSecondsV102()];
    if(self.probeNative11001)
        return @"native成员接口被拒(-11001)，web兜底也无数据；稍后点这里重试，连续查询易触发风控";
    if(self.rateLimited)return @"接口限流，成员拉不到，稍后重试（点按重试）";
    if([self.homeStatus isEqual:@"0"]||[self.homeStatus isEqual:@"ok"]){
        if(!self.homeClubInfo&&!self.clubName.length&&self.total.longLongValue<=0)
            return @"该主播没开通粉丝团（homepage 无团信息，点按重试）";
        if(self.homeClubInfo&&self.total&&self.total.longLongValue<=0)
            return @"粉丝团成员为空或没开通粉丝团（点按重试）";
        if(self.total.longLongValue>0)
            return @"接口未返回成员行（总成员大于0，解析/接口异常，点按重试）";
    }
    if(self.probeOKZero&&self.probeRejected==0)
        return @"该主播没开通粉丝团或成员为空（成员接口正常返回0行，点按重试）";
    if(self.probeRejected>0)
        return @"接口拒绝（登录态/权限，非限流），成员拉不到，稍后重试（点按重试）";
    return @"接口未返回成员，点按这里重试";
}
- (void)search{
    if(self.querying)return; // 查询进行中忽略重复点击，防旧分页与新查询互相覆盖
    NSString *input=[self.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!input.length)return;
    [self.view endEditing:YES];
    NSTimeInterval riskUntil=DyyinFansWebRiskUntilV102();
    self.statusLabel.text=riskUntil>0
        ?[NSString stringWithFormat:@"web风控冷却中（剩%ld秒），解析web直查单次探活、名册仍暂停；连续查询会延长封控",(long)DyyinFansWebRiskRemainingSecondsV102()]
        :@"正在解析主播…（抖音号/昵称/uid/链接都可）";
    self.members=[NSMutableArray new]; self.memberKeys=[NSMutableSet new]; self.pagingStartDate=nil; self.pagingStartCount=0; self.pagesSinceCheckpoint=0; self.diag=[NSMutableArray new]; self.fieldKeys=[NSMutableArray new]; self.rawTotal=0; self.dedupDropped=0;
    self.queryGen++; self.droppedCallbacks=0; self.emptyRetried=NO; self.awaitingRetry=NO; self.rateLimited=NO; self.offset=0; self.hasMore=YES; self.loading=NO; self.probed=NO; self.autoLimit=ACPagingRound; self.pausedByLimit=NO; self.lastPageRaw=0; [self.backfillTried removeAllObjects]; [self.backfillQueue removeAllObjects]; self.bestPath=nil; self.bestParams=nil; self.bestType=@"1"; self.bestSource=@"1"; self.bestChannel=@"native"; // 旧节奏默认native，web仅兜底成功时才切换 self.maskSummary=@""; self.memberSource=@""; self.rosterSource=@""; self.fallbackTried=NO; self.bfOK=0; self.bfFail=0; self.bfNoID=0; self.bfEnqueued=0; self.bfCacheHit=0; self.bfRequested=0; self.bfMismatch=0; self.bfAPIMasked=0; self.bfValidUID=0; self.bfValidSec=0; self.bfIdentityTried=[NSMutableSet new]; self.realPool=[NSMutableDictionary new]; self.mergeTried=NO; self.mergeMatched=0; self.poolExpandTried=NO; self.t0Unmasked=NO; self.typeUnmasked=[NSMutableDictionary new]; self.typePoolAdded=[NSMutableDictionary new]; self.typePoolKeys=[NSMutableDictionary new]; self.awaitingPageRetry=NO; self.pageRetryCount=0; self.roomAdminUIDs=[NSMutableSet new]; self.roomAdminOpenIDs=[NSMutableSet new]; self.roomAdminNote=@""; self.roomAdminCacheUIDs=[NSMutableSet new]; self.roomAdminCacheOpenIDs=[NSMutableSet new]; self.roomAdminCacheAnchor=@""; self.roomAdminCacheEvidence=@""; self.roomAdminCacheUpdatedAt=nil; self.roomAdminLiveMarked=0; self.roomAdminCacheMarked=0; self.roomAdminUsedCache=NO; self.earlyAdminDone=NO; self.roomAdminMatchDirect=0; self.roomAdminMatchPool=0; self.roomAdminMatchCache=0; self.roomAdminUnmatched=0; self.roomAdminUnmatchedNoMap=0; self.roomAdminUnmatchedNoRoster=0; self.roomAdminUnmatchedAmbiguous=0; self.earlyT0Unmasked=NO; self.riskRecoveryScheduled=NO; self.adminProbeLimited=NO; self.deepSourcesTried=NO; self.deepSourcesDone=NO; self.deepSourceCount=0; self.deepSourceMatched=0; self.adminVariantDeferred=NO; self.adminVariantRetryScheduled=NO; self.homeStatus=@""; self.homeClubInfo=NO; self.homeRetried=NO; self.probeOKZero=NO; self.probeRejected=0; self.probeNative11001=NO; self.resolveRouteText=@"";
    self.clubColorState=@"unknown"; self.clubColorBasis=@""; self.clubIconURL=@""; self.clubColorCheckedURLs=[NSMutableSet new]; self.clubColorBadgeChecked=NO;
    if(DyyinFansWebRiskReasonV102())[self.diag addObject:[NSString stringWithFormat:@"web风控停机: 跨查询残留冷却剩%ld秒，解析web直查单次探活（成功清冷却），名册/批量仍暂停；连续查询会延长封控",
        (long)DyyinFansWebRiskRemainingSecondsV102()]];
    DyyinFansWebWarmCookiesV102(); // 查询开始先现读账号 Cookie，探针发送前还会确认
    self.queryStartDate=NSDate.date; self.resolveDoneDate=nil; self.homepageStartDate=nil; self.homepageDoneDate=nil; self.probeStartDate=nil; self.probeDoneDate=nil; self.firstScreenDate=nil; self.extractMs=0; self.mergeMs=0; self.uiMs=0; self.mainBlockMaxMs=0; self.mainBlockWhere=@""; self.displayedCount=0; self.revealScheduled=NO; self.cacheNameApplied=0; self.cacheAdminApplied=0; self.t0MaskedSeen=NO; self.rosterChainDiagDone=NO; self.earlySearchDone=NO; self.status2Masked=NO; self.t0ZeroReason=@""; self.searchTried=[NSMutableSet new];
    self.searchRequestCount=0; self.expandRequestCount=0; self.deepRequestCount=0; self.profileRequestCount=0;
    self.duplicatePageStreak=0; self.rosterPagesLoaded=0; self.lastNextOffset=0; self.lastHasMoreKnown=NO; self.lastHasMore=YES;
    self.backfillChainStarted=NO; self.checkpointLoaded=NO; self.checkpointNote=@""; self.cacheDiagSummary=@""; self.searchStopReason=@"";
    self.probeStartedParallel=NO; // 历史索引跨查询复用不重建(新真名走realPool/bfCache) self.earlyT0Body=nil;
    if(!self.rosterModeType.length)self.rosterModeType=@"1";
    self.bestType=self.rosterModeType;
    // 1.1.4 缓存跨查询复用：已加载不重读plist；未加载后台读，首查不等
    if(!self.nicknameCache||!self.identityCache){
        self.nicknameCache=[NSMutableDictionary new]; self.identityCache=[NSMutableDictionary new];
        NSInteger cgen=self.queryGen; __weak typeof(self) cweak=self;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            NSMutableDictionary *nick=[cweak loadSeparateCache:@"memberNicknameCache.v1.plist"];
            NSMutableDictionary *ident=[cweak loadSeparateCache:@"memberIdentityCache.v1.plist"];
            dispatch_async(dispatch_get_main_queue(),^{
                if(cgen!=cweak.queryGen)return;
                if(!cweak.nicknameCache.count)cweak.nicknameCache=nick;
                if(!cweak.identityCache.count)cweak.identityCache=ident;
                cweak.historicalIndex=nil; cweak.historicalBuilding=NO;
                [cweak prebuildHistoricalIndexInBackground];
            });
        });
    }
    [self prebuildHistoricalIndexInBackground]; // 与解析/homepage/探针并行，首屏不等索引
    self.poolIndex=[NSMutableDictionary new]; self.t0StageStats=[NSMutableDictionary new];
    self.clubID=@""; self.anchorRoom=@""; self.anchorWebRID=@""; self.clubIDSource=@""; self.roomIDSource=@""; self.clubFallbackReason=@""; self.roomFallbackReason=@""; self.liveStateText=@""; self.profileTried=[NSMutableSet new]; self.poolSessionInserted=0; self.poolSessionDuplicate=0; self.poolSessionReject=0; self.nicknameSessionInserted=0; self.identitySessionInserted=0; self.bfMismatchKeys=[NSMutableSet new];
    self.total=self.litCount=self.todayNew=nil; self.clubName=@""; [self renderStats]; [self.tableView reloadData];
    [self setQuerying:YES];
    NSInteger gen=self.queryGen;
    self.service=[DyyinFansServiceV103 new];
    __weak typeof(self) weak=self;
    [self.service resolveInput:input mode:DyyinFansInputAutomatic completion:^(id person,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen])return;
            if(error&&error.code==300&&[error.userInfo[@"DyyinFansCandidates"] isKindOfClass:NSArray.class]){
                NSArray *cands=error.userInfo[@"DyyinFansCandidates"];
                // 精确匹配优先：抖音号/昵称与输入完全一致的直接用
                [weak noteResolveError:error];
                NSDictionary *exact=nil;
                for(NSDictionary *c in cands){
                    BOOL ok=[ACStr(c[@"handle"]) caseInsensitiveCompare:input]==NSOrderedSame||
                            [ACStr(c[@"name"]) caseInsensitiveCompare:input]==NSOrderedSame||
                            [ACStr(c[@"uid"]) isEqual:input];
                    if(ok){ exact=c; break; }
                }
                if(exact){ [weak acceptPerson:exact input:input picked:NO]; return; }
                UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"请选择主播" message:@"没找到与输入完全一致的账号，请确认头像与抖音号" preferredStyle:UIAlertControllerStyleActionSheet];
                for(NSDictionary *c in [cands subarrayWithRange:NSMakeRange(0,MIN(cands.count,(NSUInteger)8))]){
                    NSString *t=[NSString stringWithFormat:@"%@（抖音号 %@）",ACStr(c[@"name"]),ACStr(c[@"handle"])];
                    [sheet addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ [weak acceptPerson:c input:input picked:YES]; }]];
                }
                [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a){
                    weak.statusLabel.text=@"已取消选择主播";
                }]];
                sheet.popoverPresentationController.sourceView=weak.field;
                sheet.popoverPresentationController.sourceRect=weak.field.bounds;
                [weak presentViewController:sheet animated:YES completion:nil];
                [weak setQuerying:NO];
                weak.statusLabel.text=@"请选择要查询的主播";
                return;
            }
            if(error||![person isKindOfClass:NSDictionary.class]){
                [weak noteResolveError:error];
                [weak setQuerying:NO];
                NSString *cat=ACStr(error.userInfo[@"DyyinFansResolveCategory"]);
                weak.statusLabel.text=cat.length?[NSString stringWithFormat:@"%@：%@",cat,error.localizedDescription?:@"没找到这个主播"]
                                                :(error.localizedDescription?:@"没找到这个主播");
                return;
            }
            [weak noteResolvePerson:person];
            // 精确校验：纯抖音号/昵称输入时，解析结果必须一致，防止串人
            if([weak strictHandleInput:input]){
                NSString *h=ACStr(person[@"handle"]),*n=ACStr(person[@"name"]);
                BOOL mismatch=[h caseInsensitiveCompare:input]!=NSOrderedSame;
                if(mismatch){
                    [weak setQuerying:NO];
                    weak.statusLabel.text=[NSString stringWithFormat:@"解析结果与输入不一致（解析到 %@ · 抖音号 %@），已停止。请用准确抖音号或主页链接。",n,h];
                    return;
                }
            }
            weak.anchorUID=ACStr(person[@"uid"]); weak.anchorSecUID=ACStr(person[@"secUID"]);
            weak.anchorName=ACStr(person[@"name"]); weak.anchorHandle=ACStr(person[@"handle"]); weak.anchorRoom=[ACStr(person[@"roomID"]) isEqual:@"0"]?@"":ACStr(person[@"roomID"]);
            if(!weak.anchorUID.length){ [weak setQuerying:NO]; weak.statusLabel.text=@"解析失败：没拿到主播数字 uid，换主页链接试试"; return; }
            weak.statusLabel.text=[NSString stringWithFormat:@"%@ · 正在查粉丝团…",weak.anchorName.length?weak.anchorName:weak.anchorHandle];
            [weak loadHomepage];
        });
    }];
}
- (void)acceptPerson:(NSDictionary *)person input:(NSString *)input picked:(BOOL)picked{
    [self setQuerying:YES];
    // 纯抖音号输入严格校验 handle；昵称/纯数字/链接输入不误杀（解析链已精确匹配）
    if(!picked&&[self strictHandleInput:input]&&
       [ACStr(person[@"handle"]) caseInsensitiveCompare:input]!=NSOrderedSame){
        [self setQuerying:NO];
        self.statusLabel.text=[NSString stringWithFormat:@"解析结果与输入不一致（解析到 %@ · 抖音号 %@），已停止。请用准确抖音号或主页链接。",
            ACStr(person[@"name"]),ACStr(person[@"handle"])];
        return;
    }
    self.anchorUID=ACStr(person[@"uid"]); self.anchorSecUID=ACStr(person[@"secUID"]);
    self.anchorName=ACStr(person[@"name"]); self.anchorHandle=ACStr(person[@"handle"]); self.anchorRoom=[ACStr(person[@"roomID"]) isEqual:@"0"]?@"":ACStr(person[@"roomID"]);
    if(ACStr(person[@"webRID"]).length)self.anchorWebRID=ACStr(person[@"webRID"]);
    if(!self.anchorUID.length){ [self setQuerying:NO]; self.statusLabel.text=@"解析失败：没拿到主播数字 uid，换主页链接试试"; return; }
    self.statusLabel.text=[NSString stringWithFormat:@"%@ · 正在查粉丝团…",self.anchorName.length?self.anchorName:self.anchorHandle];
    [self loadHomepage];
}
- (void)renderStats{
    self.totalNum.text=ACFmt(self.total); self.litNum.text=ACFmt(self.litCount); self.todayNum.text=ACFmt(self.todayNew);
    self.totalCap.text=@"总成员";
    // 人气榜红色粉丝团判红才标红字，普通/未确认保持原样不猜
    BOOL red=[self.clubColorState isEqual:@"red"];
    self.overviewLabel.text=red
        ? [NSString stringWithFormat:@"粉丝团总览：%@ · 人气榜红色粉丝团",self.clubName.length?self.clubName:@"—"]
        : [NSString stringWithFormat:@"粉丝团总览：%@",self.clubName.length?self.clubName:@"—"];
    self.overviewLabel.textColor=red?UIColor.systemRedColor:UIColor.secondaryLabelColor;
}
// 粉丝团颜色判定汇总：字段/uri 明确证据优先，主色分析兜底；判红才标，判不出未确认。
- (void)noteClubColorState:(NSString *)state basis:(NSString *)basis{
    if(!NSThread.isMainThread){ dispatch_async(dispatch_get_main_queue(),^{[self noteClubColorState:state basis:basis];}); return; }
    if(!state.length||[state isEqual:@"unknown"])return;
    if([self.clubColorState isEqual:@"red"])return; // 已判红不被普通覆盖
    if([state isEqual:self.clubColorState]&&ACStr(self.clubColorBasis).length)return;
    self.clubColorState=state;
    if(basis.length)self.clubColorBasis=basis;
    [self renderStats];
    [self acReloadMembers];
}
- (void)noteClubColorEvidenceText:(NSString *)text basisPrefix:(NSString *)prefix{
    NSString *basis=nil;
    if(DyyinFansClubRedEvidenceText(text,&basis))
        [self noteClubColorState:@"red" basis:[NSString stringWithFormat:@"%@%@",prefix?:@"",basis?:@"红色词段"]];
    else if(DyyinFansClubOrdinaryBadgeText(text))
        [self noteClubColorState:@"normal" basis:[NSString stringWithFormat:@"%@徽章uri为普通橙胶囊",prefix?:@""]];
}
// 主色分析兜底：下载徽章图/club_icon 统计红色占比；灰图/彩色像素太少判不出保持未确认。
- (void)analyzeClubColorImageURL:(NSString *)url label:(NSString *)label isBadge:(BOOL)isBadge gen:(NSInteger)gen{
    if(![url hasPrefix:@"http"])return;
    if(!self.clubColorCheckedURLs)self.clubColorCheckedURLs=[NSMutableSet new];
    if([self.clubColorCheckedURLs containsObject:url])return;
    [self.clubColorCheckedURLs addObject:url];
    __weak typeof(self) weak=self;
    // 徽章图是公开 CDN，不带登陆态：ephemeral 会话禁 Cookie 存储，防登陆态外泄到图片域。
    NSURLSessionConfiguration *imgConfig=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    imgConfig.HTTPCookieStorage=nil; imgConfig.URLCache=nil;
    NSURLSession *imgSession=[NSURLSession sessionWithConfiguration:imgConfig];
    [[imgSession dataTaskWithURL:[NSURL URLWithString:url] completionHandler:^(NSData *data, NSURLResponse *r, NSError *e){
        [imgSession finishTasksAndInvalidate];
        UIImage *image=data.length?[UIImage imageWithData:data]:nil;
        if(!image)return;
        double ratio=0,colored=0;
        BOOL red=DyyinFansBadgeImageLooksRed(image,&ratio,&colored);
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen])return;
            if(isBadge)weak.clubColorBadgeChecked=YES;
            NSString *basis=[NSString stringWithFormat:@"%@主色分析红色占比%.0f%%彩色占比%.0f%%",label?:@"徽章图",ratio*100,colored*100];
            if(red)[weak noteClubColorState:@"red" basis:basis];
            else if(colored>=0.25&&ratio<0.12)[weak noteClubColorState:@"normal" basis:basis];
            else if(!ACStr(weak.clubColorBasis).length)weak.clubColorBasis=[basis stringByAppendingString:@"（判不出，未确认）"];
        });
    }] resume];
}
// 成员行到达后汇总颜色证据：任一成员判红即红团；有普通徽章证据判普通；
// 都看不出时拿首个已点亮接口徽章图主色分析，再不行用 club_icon 兜底。
- (void)noteClubColorFromMembers:(NSArray *)found{
    BOOL sawNormal=NO; NSString *normalBasis=nil; NSString *badgeURL=nil;
    for(NSDictionary *m in found){
        if(![m isKindOfClass:NSDictionary.class])continue;
        if([m[@"clubRed"] boolValue]||[m[@"clubColorState"] isEqual:@"red"]){
            [self noteClubColorState:@"red" basis:ACStr(m[@"clubRedBasis"]).length?m[@"clubRedBasis"]:@"成员徽章红色证据"];
            return;
        }
        if([m[@"clubColorState"] isEqual:@"normal"]){ sawNormal=YES; normalBasis=ACStr(m[@"clubRedBasis"]); }
        if(!badgeURL&&[m[@"lit"] boolValue]&&ACStr(m[@"clubBadgeURL"]).length
           &&![ACStr(m[@"clubBadgeURL"]).lowercaseString containsString:@"gray"])
            badgeURL=ACStr(m[@"clubBadgeURL"]);
    }
    if(sawNormal){ [self noteClubColorState:@"normal" basis:normalBasis.length?normalBasis:@"成员徽章为普通橙胶囊"]; return; }
    if([self.clubColorState isEqual:@"red"]||[self.clubColorState isEqual:@"normal"])return;
    if(badgeURL&&!self.clubColorBadgeChecked)[self analyzeClubColorImageURL:badgeURL label:@"成员徽章图" isBadge:YES gen:self.queryGen];
    else if(self.clubIconURL.length)[self analyzeClubColorImageURL:self.clubIconURL label:@"club_icon" isBadge:NO gen:self.queryGen];
}
- (void)applyStats:(id)body{
    if(!self.total)self.total=ACStat(body,@[@"total_fans_count",@"total_member_count",@"member_count",@"fansclub_member_count",@"club_member_count",@"member_total",@"total_count",@"member_cnt",@"club_member_cnt",@"fans_club_member_count",@"total_member",@"member_num",@"club_user_count",@"user_count"],0);
    if(!self.litCount)self.litCount=ACStat(body,@[@"active_fans_count",@"light_up_count",@"lighted_count",@"light_count",@"today_light_count",@"active_member_count",@"light_member_count",@"light_up_member_count",@"lighted_member_count",@"today_light_up_count",@"active_count"],0);
    if(!self.todayNew)self.todayNew=ACStatZero(body,@[@"today_new_fans_count",@"today_new_fans",@"new_fans_count",@"daily_new_fans_count",@"today_new",@"new_count_today",@"today_increment",@"increment_today",@"today_new_member_count",@"today_new_count",@"new_member_count",@"today_add_count",@"daily_new_count",@"today_join_count",@"new_join_count",@"today_member_count"],0);
    if(!self.clubName.length)self.clubName=ACClubName(body,0);
    if(self.clubName.length)ACCacheClubName(self.anchorUID,self.clubName);
    [self renderStats];
}
- (NSString *)statusOf:(id)body error:(NSError *)error{
    if(error)return [NSString stringWithFormat:@"err%ld",(long)error.code];
    if([body isKindOfClass:NSDictionary.class]){
        id s=ACFirst(body,@[@"status_code",@"status",@"code"]);
        if(s)return ACStr(s);
    }
    return body?@"ok":@"空";
}
- (BOOL)numericUID{
    if(!self.anchorUID.length)return NO;
    return [self.anchorUID rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location==NSNotFound;
}
- (BOOL)loginFailed:(id)body error:(NSError *)error{
    if(error)return YES;
    NSString *st=[self statusOf:body error:nil];
    // native 成员 -11001/登录冲突 8 也切 web 兜底一次；限流码不切通道连撞。
    return [st isEqual:@"20003"]||[st isEqual:@"-1011"]||[st isEqual:@"-1012"]||
           [st isEqual:@"-11001"]||[st isEqual:@"8"];
}
- (void)noteExternalStatus:(id)body error:(NSError *)error{
    NSString *st=[self statusOf:body error:error];
    NSInteger code=0;
    if([st hasPrefix:@"err"])code=[[st substringFromIndex:3] integerValue];
    else code=[st integerValue];
    if(code)DyyinFansWebNoteExternalStatusV102(code);
}
- (BOOL)isRiskStatus:(NSString *)st{
    // status=8 软拒绝不在此列：单次只记诊断，连续3次才120秒短冷却（FansWeb 计数）。
    return [@[@"10001",@"err10001",@"10011",@"err10011",@"429",@"err429",
              @"401",@"err401",@"403",@"err403",@"20003",@"err20003",
              @"-1011",@"err-1011",@"-1012",@"err-1012"] containsObject:st?:@""];
}
- (void)webFallback:(NSString *)path params:(NSDictionary *)params reply:(void (^)(id,NSError *))reply{
    [self webFallback:path params:params priority:DyyinFansWebPriorityNormalV102 label:path reply:reply];
}
- (void)webFallback:(NSString *)path params:(NSDictionary *)params priority:(DyyinFansWebPriorityV102)priority label:(NSString *)label reply:(void (^)(id,NSError *))reply{
    // web 通道走 DyyinFansWebClientV103 同款签名通道（登录态 Cookie + msToken + a_bogus + 桌面 UA/Referer）：
    // 原理文件明确成员接口必须登录态+签名，旧裸 NSURLSession 无 Cookie 无签名必回 20003。
    // anchor_id 必须数字 uid（只传 sec_uid 拿脱敏列表）；sec_anchor_id 仅作附加参数。
    if(![self numericUID]){
        if(reply)reply(nil,[NSError errorWithDomain:@"DyyinClub" code:-3 userInfo:@{NSLocalizedDescriptionKey:@"没拿到主播数字 uid"}]);
        return;
    }
    NSMutableDictionary *p=[@{@"anchor_id":self.anchorUID,@"source":@"1"} mutableCopy];
    if(self.anchorSecUID.length)p[@"sec_anchor_id"]=self.anchorSecUID;
    [p addEntriesFromDictionary:params];
    // club_user_list 参数表只有 anchor_id/sec_anchor_id/source/type/offset/count（资料+旧版成功形态）；
    // club_id/room_id 是 member/list 的参数，多带疑似触发 native -11001，名册一律不带。
    if([path containsString:@"club_user_list"])[p removeObjectsForKeys:@[@"club_id",@"room_id"]];
    if(![ACStr(p[@"source"]) length])[p removeObjectForKey:@"source"];
    // 诊断只记登录态/签名有无，不记 Cookie/token 值
    NSString *authLine=[NSString stringWithFormat:@"web通道: 登录态%@ 签名有(a_bogus+msToken) msToken来源:%@ anchor_id数字uid:是 %@",
        DyyinFansWebConnectedV102()?@"有":@"无",DyyinFansWebMSTokenSourceV102(),DyyinFansWebCookieSummaryV102()];
    if(![self.diag containsObject:authLine])[self.diag addObject:authLine];
    NSString *risk=DyyinFansWebRiskReasonV102();
    if(risk){
        NSString *line=[NSString stringWithFormat:@"web风控停机: %@，本轮不再发 web 请求",risk];
        if(![self.diag containsObject:line])[self.diag addObject:line];
        self.statusLabel.text=[NSString stringWithFormat:@"%@，已暂停查询，请稍后再查",risk];
        if(reply)reply(nil,[NSError errorWithDomain:@"DyyinClub" code:401 userInfo:@{NSLocalizedDescriptionKey:line}]);
        return;
    }
    if(!self.webClients)self.webClients=[NSMutableSet new];
    DyyinFansWebClientV103 *client=[DyyinFansWebClientV103 new];
    client.priority=priority; client.queueLabel=label.length?label:path;
    [self.webClients addObject:client]; // 每请求独立 client；底层全局串行限速优先队列，真名/房管探针插队名册分页前面
    __weak typeof(self) weak=self;
    [client getLivePath:path params:p completion:^(id body,NSError *error){
        [weak.webClients removeObject:client];
        NSString *riskAfter=DyyinFansWebRiskReasonV102();
        if(riskAfter){
            NSString *line=[NSString stringWithFormat:@"web风控停机: %@，本轮不再发 web 请求",riskAfter];
            if(![weak.diag containsObject:line])[weak.diag addObject:line];
            weak.statusLabel.text=[NSString stringWithFormat:@"%@，已暂停查询，请稍后再查",riskAfter];
        }
        if(reply)reply(body,error);
    }];
}
- (void)webGet:(NSString *)path params:(NSDictionary *)params reply:(void (^)(id,NSError *))reply{
    [self webGet:path params:params priority:DyyinFansWebPriorityNormalV102 label:path reply:reply];
}
- (void)webGet:(NSString *)path params:(NSDictionary *)params priority:(DyyinFansWebPriorityV102)priority label:(NSString *)label reply:(void (^)(id,NSError *))reply{
    // native 主通道（AWENetworkService 同 homepage）：anchor_id+sec_anchor_id+source/type/offset/count，
    // 与旧版 native t1 成功形态一致；club_id/room_id 不带（见 webFallback 注释）。
    NSMutableDictionary *native=[@{@"anchor_id":self.anchorUID,@"source":@"1"} mutableCopy];
    if(self.anchorSecUID.length)native[@"sec_anchor_id"]=self.anchorSecUID;
    [native addEntriesFromDictionary:params];
    if([path containsString:@"club_user_list"])[native removeObjectsForKeys:@[@"club_id",@"room_id"]];
    if(![ACStr(native[@"source"]) length])[native removeObjectForKey:@"source"];
    NSString *nativeLine=[NSString stringWithFormat:@"native通道: 抖音自身网络栈(天然登陆态) %@",path];
    if(![self.diag containsObject:nativeLine])[self.diag addObject:nativeLine];
    __weak typeof(self) weak=self;
    BOOL sent=DyyinLANativeGet(path,native,15,^(id body,NSError *error){
        [weak noteExternalStatus:body error:error];
        if([weak loginFailed:body error:error]&&!DyyinFansWebRiskReasonV102())
            [weak webFallback:path params:params priority:priority label:label reply:reply];
        else if(reply)reply(body,error);
    },NULL);
    if(!sent)[self webFallback:path params:params priority:priority label:label reply:reply];
}
- (void)webGet:(NSString *)path params:(NSDictionary *)params channel:(NSString *)channel reply:(void (^)(id,NSError *))reply{
    [self webGet:path params:params channel:channel priority:DyyinFansWebPriorityNormalV102 label:path reply:reply];
}
- (void)webGet:(NSString *)path params:(NSDictionary *)params channel:(NSString *)channel priority:(DyyinFansWebPriorityV102)priority label:(NSString *)label reply:(void (^)(id,NSError *))reply{
    if([channel isEqual:@"web"]){ [self webFallback:path params:params priority:priority label:label reply:reply]; return; }
    if([channel isEqual:@"native"]){
        NSMutableDictionary *native=[@{@"anchor_id":self.anchorUID} mutableCopy];
        if(self.anchorSecUID.length)native[@"sec_anchor_id"]=self.anchorSecUID; // 缺此参数 native 易回 -11001
        [native addEntriesFromDictionary:params];
        if([path containsString:@"club_user_list"])[native removeObjectsForKeys:@[@"club_id",@"room_id"]];
        if(![ACStr(native[@"source"]) length])[native removeObjectForKey:@"source"];
        NSString *nativeLine=[NSString stringWithFormat:@"native通道: 抖音自身网络栈(天然登陆态) %@",path];
        if(![self.diag containsObject:nativeLine])[self.diag addObject:nativeLine];
        __weak typeof(self) weak=self;
        BOOL sent=DyyinLANativeGet(path,native,15,^(id body,NSError *error){
            [weak noteExternalStatus:body error:error];
            if(reply)reply(body,error);
        },NULL);
        if(!sent&&reply)reply(nil,[NSError errorWithDomain:@"DyyinClub" code:-2 userInfo:nil]);
        return;
    }
    [self webGet:path params:params priority:priority label:label reply:reply];
}
- (NSDictionary *)webParams:(NSDictionary *)extra{ return extra; }


// 进房直调：只带进房本身参数（web_rid/enter_from/browser指纹），不经 webFallback 注入
// anchor_id/source/sec_anchor_id——与 FansService 直播间解析同款参数，恢复之前能查到房管的请求形态。
// 仍走 DyyinFansWebClientV103 全局串行限速优先队列（Critical），不并行、不绕限速。
- (void)webLiveDirect:(NSString *)path params:(NSDictionary *)params label:(NSString *)label reply:(void (^)(id,NSError *))reply{
    NSString *authLine=[NSString stringWithFormat:@"web通道(进房): 登录态%@ 签名有(a_bogus+msToken) %@",DyyinFansWebConnectedV102()?@"有":@"无",DyyinFansWebCookieSummaryV102()];
    if(![self.diag containsObject:authLine])[self.diag addObject:authLine];
    if(!self.webClients)self.webClients=[NSMutableSet new];
    DyyinFansWebClientV103 *client=[DyyinFansWebClientV103 new];
    client.priority=DyyinFansWebPriorityCriticalV102; client.queueLabel=label.length?label:path;
    [self.webClients addObject:client];
    __weak typeof(self) weak=self;
    [client getLivePath:path params:params completion:^(id body,NSError *error){
        [weak.webClients removeObject:client];
        if(reply)reply(body,error);
    }];
}
// 进房响应统一处理：补 room_id/web_rid/club_id、入池、扫 admin 名单、非空立即落盘、套标记。
// 诊断记请求参数类别（不记登录/token值）与返回 room_status。
- (NSInteger)handleEnterBody:(id)body error:(NSError *)error label:(NSString *)label paramNote:(NSString *)paramNote{
    NSString *rid=ACFindEnterRoomID(body);
    if(rid.length){ self.anchorRoom=rid; if(!self.roomIDSource.length)self.roomIDSource=label; }
    if(!self.anchorWebRID.length)self.anchorWebRID=ACFindWebRID(body);
    if(!self.clubID.length){ self.clubID=ACFindClubID(body,nil); if(self.clubID.length)self.clubIDSource=label; }
    NSArray *enterRows=[self extractRealRows:body];
    NSInteger added=[self ingestRealRows:enterRows];
    NSInteger roomAdmins=0;
    for(NSDictionary *r in enterRows)if([r[@"roomAdmin"] boolValue])roomAdmins++;
    [self.diag addObject:[NSString stringWithFormat:@"直播间房管: %@ %@ room_id:%@ web_rid:%@ club_id:%@ 入池%ld 房管证据%ld room_status:%@ 参数:%@ %@",
        label,[self statusOf:body error:error],
        (self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"])?@"有":@"无",
        self.anchorWebRID.length?@"有":@"无",self.clubID.length?@"有":@"无",
        (long)added,(long)roomAdmins,ACEnterRoomStatus(body),paramNote?:@"",ACBodyShape(body)]];
    [self.diag addObject:[NSString stringWithFormat:@"直播间房管: %@",ACEnterDeepDiag(body)]];
    if(!self.roomAdminUIDs)self.roomAdminUIDs=[NSMutableSet new];
    if(!self.roomAdminOpenIDs)self.roomAdminOpenIDs=[NSMutableSet new];
    ACScanAdminIDLists(body,self.roomAdminUIDs,self.roomAdminOpenIDs,0);
    if(self.roomAdminUIDs.count||self.roomAdminOpenIDs.count)
        [self saveRoomAdminCacheWithEvidence:[NSString stringWithFormat:@"%@ admin_user_ids/open_ids",label]]; // 非空立即原子写盘
    NSInteger adminMarked=[self applyRoomAdminIDs];
    if(!self.roomAdminUIDs.count&&!self.roomAdminOpenIDs.count){
        [self loadRoomAdminCache];
        self.roomAdminNote=(self.roomAdminCacheUIDs.count||self.roomAdminCacheOpenIDs.count)
            ?[NSString stringWithFormat:@"本轮admin数组为空，用缓存名单%lu个（房管来自缓存）",
                (unsigned long)(self.roomAdminCacheUIDs.count+self.roomAdminCacheOpenIDs.count)]
            :@"admin_user_ids/open_ids数组为空且无缓存名单";
        [self.diag addObject:[NSString stringWithFormat:@"直播间房管: %@",self.roomAdminNote]];
    }else{
        self.roomAdminNote=[NSString stringWithFormat:@"admin_user_ids %lu个 open_ids %lu个 名册标记%ld位",
            (unsigned long)self.roomAdminUIDs.count,(unsigned long)self.roomAdminOpenIDs.count,(long)adminMarked];
        [self.diag addObject:[NSString stringWithFormat:@"直播间房管: %@",self.roomAdminNote]];
    }
    return adminMarked+roomAdmins;
}
// 探针顺序：homepage 后先跑进房探针，紧跟 t0 真名首屏，再跑 t4/rank/native 等房管其余探针。
// 嘉豪诊断：房管链 t4 连续 10001 先把 web 打进风控停机，之后 t0/t3/t4/搜索全 err401。
// t0 必须在 t4 前拿到真名；任一房管探针撞限流/风控立即停剩余 web 房管探针，不连撞触发停机。
- (void)earlyAdminProbesThenResolve:(NSInteger)gen{
    if(self.earlyAdminDone){ [self resolveEnhanceIDsThenProbe:gen]; return; }
    self.earlyAdminDone=YES;
    [self loadRoomAdminCache];
    // 旧版1.0诊断对照：以前web无登陆态，进房/t0等web探针全err401等于没真发，
    // 名册靠native t1+分页拉到2478位不弹验证码。今版web带账号Cookie后探针真打服务器，
    // 叠加接口检测易触发风控。故恢复旧节奏：homepage(native优先)后直奔native名册，
    // web进房/t0探针移出自动链（房管/真名走名册暂停后的限量深挖链），web只在native被拒时兜底一次。
    [self.diag addObject:[NSString stringWithFormat:@"调度: 旧节奏native优先（查询+%.1fs，homepage后直奔native名册；web进房/t0探针已移出自动链，web仅native被拒时兜底）队列:%@",
        self.queryStartDate?-[self.queryStartDate timeIntervalSinceNow]:0,DyyinFansWebQueueSummaryV102()]];
    [self resolveEnhanceIDsThenProbe:gen];
}
- (void)earlyWebProbesDeferred:(NSInteger)gen{ // 保留备查，自动链不再调用（见上）
    if(self.earlyAdminDone){ [self resolveEnhanceIDsThenProbe:gen]; return; }
    self.earlyAdminDone=YES;
    [self loadRoomAdminCache];
    // 1.0.4 瘦身：正式查询只跑进房1次 + t0首屏1次。旧链 t4 s0/s2、rank、
    // native club、进房变体、info_by_user 在 Prince.B.H 诊断里多为打码/限流/空，
    // 却先把账号打进风控。房管/贡献等来源改到名册暂停后的深挖链限量试（见 fetchRealNameSources）。
    [self.diag addObject:[NSString stringWithFormat:@"调度: 探针顺序（查询+%.1fs，homepage后：进房1次>t0首屏1次>t1名册；t4/rank/变体已移出自动链）队列:%@",
        self.queryStartDate?-[self.queryStartDate timeIntervalSinceNow]:0,DyyinFansWebQueueSummaryV102()]];
    __weak typeof(self) weak=self;
    void (^t0Step)(void)=^{
        if([weak staleGen:gen])return;
        if(DyyinFansWebRiskReasonV102()){
            [weak.diag addObject:@"探针顺序: web风控/验证码冷却，跳过t0首屏，不连撞"];
            [weak resolveEnhanceIDsThenProbe:gen];
            return;
        }
        NSDictionary *params=@{@"type":@"0",@"source":@"1",@"offset":@0,@"count":@100};
        [weak webGet:@"/webcast/fansclub/club_user_list/" params:params channel:@"web" priority:DyyinFansWebPriorityCriticalV102 label:@"web t0 s1真名首屏" reply:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                if([weak staleGen:gen])return;
                [weak noteExternalStatus:body error:error];
                NSDictionary *sc=[weak maskScore:body];
                NSInteger rows=[sc[@"rows"] integerValue],un=[sc[@"unName"] integerValue];
                if(rows>0)weak.earlyT0Body=[body isKindOfClass:NSDictionary.class]?body:nil;
                NSInteger added=[[weak ingestClubBody:body type:@"0" label:@"web t0 s1真名首屏"][@"counted"] integerValue];
                if(added>0){ if(!weak.typePoolAdded)weak.typePoolAdded=[NSMutableDictionary new];
                    weak.typePoolAdded[@"0"]=@([weak.typePoolAdded[@"0"] integerValue]+added); }
                if(rows>0&&un*2>=rows){ weak.t0Unmasked=YES; weak.earlyT0Unmasked=YES;
                    if(!weak.typeUnmasked)weak.typeUnmasked=[NSMutableDictionary new]; weak.typeUnmasked[@"0"]=@YES; }
                if(rows>0&&un==0)weak.t0MaskedSeen=YES;
                NSString *st=[weak statusOf:body error:error];
                if([weak isRiskStatus:st])weak.adminProbeLimited=YES;
                [weak applyRoomAdminIDs];
                [weak.diag addObject:[NSString stringWithFormat:@"探针顺序: web t0 s1真名首屏 %@/%ld 未打码名%ld 入池%ld（只探1次，打码/限流不重试不轮换msToken）",
                    st,(long)rows,(long)un,(long)added]];
                [weak resolveEnhanceIDsThenProbe:gen];
            });
        }];
    };
    NSString *webRID=self.anchorWebRID.length?self.anchorWebRID:self.anchorHandle;
    if(!webRID.length||DyyinFansWebRiskReasonV102()){
        [self.diag addObject:DyyinFansWebRiskReasonV102()?@"直播间房管: web风控/验证码冷却，跳过进房探针":@"直播间房管: 进房探针跳过（无web_rid/抖音号）"];
        t0Step();
        return;
    }
    NSDictionary *params=@{@"web_rid":webRID,@"enter_from":@"web_live",@"cookie_enabled":@"true",
        @"browser_language":@"zh-CN",@"browser_platform":@"Win32",@"browser_name":@"Chrome",
        @"browser_version":@"135.0.0.0",@"language":@"zh-CN"};
    NSString *note=[NSString stringWithFormat:@"web_rid来源:%@ enter_from=web_live 带browser指纹 不带anchor_id/source/sec_anchor_id msToken来源:%@",
        self.anchorWebRID.length?@"homepage/解析web_rid":@"抖音号",DyyinFansWebMSTokenSourceV102()];
    [self webLiveDirect:@"/webcast/room/web/enter/" params:params label:@"web 进房探针(room/web/enter)" reply:^(id body,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen])return;
            [weak noteExternalStatus:body error:error];
            [weak handleEnterBody:body error:error label:@"web 进房探针(room/web/enter)" paramNote:note];
            t0Step();
        });
    }];
}
- (void)resolveEnhanceIDsThenProbe:(NSInteger)gen{
    // 1.0.4：club/list、fansclub/list、room/info、live/room/info 已证 404/无匹配，
    // 不再每查浪费4次请求。club_id/room_id 只认 homepage/进房直下，缺失就降级 t1 名册。
    if([self staleGen:gen])return;
    if(!self.clubID.length&&!self.clubFallbackReason.length)self.clubFallbackReason=@"homepage/进房未下发（旧反查接口已证404，不再探）";
    if((!self.anchorRoom.length||[self.anchorRoom isEqual:@"0"])&&!self.roomFallbackReason.length)
        self.roomFallbackReason=[NSString stringWithFormat:@"homepage/进房未下发/可能未开播（%@）",self.liveStateText.length?self.liveStateText:@"开播状态未知"];
    BOOL full=self.clubID.length||(self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"]);
    [self.diag addObject:[NSString stringWithFormat:@"增强通道: %@ club_id:%@（来源:%@） room_id:%@（来源:%@）",
        full?@"全量模式":@"降级模式（t1名册主链路）",
        self.clubID.length?@"有":@"无",self.clubIDSource.length?self.clubIDSource:self.clubFallbackReason,
        (self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"])?@"有":@"无",
        self.roomIDSource.length?self.roomIDSource:self.roomFallbackReason]];
    [self probeMask];
}
- (void)loadHomepage{
    self.homepageStartDate=NSDate.date;
    if(![self numericUID]){ [self setQuerying:NO]; self.statusLabel.text=@"没拿到主播数字 uid，换主页链接试试"; return; }
    NSInteger gen=self.queryGen;
    if(!self.clubName.length){
        @try{ id saved=[DyyinPreferences() dictionaryForKey:@"dyyin.clubNameCache.v1"];
            NSString *cached=[saved isKindOfClass:NSDictionary.class]?ACStr(saved[self.anchorUID]):@"";
            if(ACValidClubName(cached)){ self.clubName=cached; [self renderStats]; }
        }@catch(__unused NSException *e){}
    }
    __weak typeof(self) weak=self;
    // 首查提速：sec已齐且无断点时，探针与homepage并行发，不串行等homepage回来才拉首屏；
    // homepage回来只补总览/club_id/room_id。无sec时保持原串行(等homepage补sec防-11001)。
    BOOL parallelProbe=self.anchorSecUID.length&&!self.members.count&&!self.probeStartedParallel;
    if(parallelProbe){
        // 先探断点：有断点直接显示，不浪费探针请求
        if([self loadRosterCheckpoint]){
            [self loadRoomAdminCache]; [self applyRoomAdminIDs];
            [self acReloadMembers]; [self updateLoadStatus];
            [self.diag addObject:@"首查提速: 断点命中立即显示，homepage只补总览"];
            parallelProbe=NO; self.probeStartedParallel=YES; // 标记已处理，homepage回调不再走探针链
            [self setQuerying:NO];
        }else{
            self.probeStartedParallel=YES;
            [self.diag addObject:[NSString stringWithFormat:@"首查提速: homepage与名册探针并行（查询+%.1fs）",
                self.queryStartDate?-[self.queryStartDate timeIntervalSinceNow]:0]];
            [self earlyAdminProbesThenResolve:gen];
        }
    }
    [self webGet:@"/webcast/fansclub/homepage/" params:[self webParams:@{}] channel:@"auto" priority:DyyinFansWebPriorityHighV102 label:@"homepage" reply:^(id body,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen])return;
            id hdata=[body isKindOfClass:NSDictionary.class]?body[@"data"]:nil;
            id ci=[hdata isKindOfClass:NSDictionary.class]?hdata[@"club_info"]:nil;
            NSString *homeSt=[weak statusOf:body error:error];
            weak.homepageDoneDate=NSDate.date;
            [weak.diag addObject:[NSString stringWithFormat:@"分段: homepage回 查询+%.2fs",[weak.homepageDoneDate timeIntervalSinceDate:weak.queryStartDate]]];
            weak.homeStatus=homeSt; weak.homeClubInfo=[ci isKindOfClass:NSDictionary.class];
            [weak.diag addObject:[NSString stringWithFormat:@"homepage:%@",homeSt]];
            [weak noteExternalStatus:body error:error];
            if([weak isRiskStatus:homeSt]&&!weak.probeStartedParallel){
                weak.rateLimited=YES; weak.awaitingRetry=YES;
                [weak.diag addObject:[NSString stringWithFormat:@"homepage风控/限流%@，停止自动请求（不3秒重试连撞），完成验证/等冷却后点状态行手动重试",homeSt]];
                weak.statusLabel.text=@"接口风控/限流，已暂停自动请求。完成抖音验证后点这里手动重试";
                [weak setQuerying:NO];
                return;
            }
            if(ci)[weak applyStats:ci];
            // homepage 深挖 room_id/club_id 存实例变量供扩容链 audience/member 探针用；
            // anchorRoom 为空或"0"都算没拿到（旧版"0"长度非空挡住深挖、诊断误报 room_id:有而探针跳过）。
            if(!weak.anchorRoom.length||[weak.anchorRoom isEqual:@"0"]){ weak.anchorRoom=ACFindRoomID(body); if(weak.anchorRoom.length)weak.roomIDSource=@"homepage直下"; }
            if(!weak.anchorWebRID.length)weak.anchorWebRID=ACFindWebRID(body);
            // 缓存命中可能缺 sec_anchor_id（native 易 -11001）：只从 homepage 主播容器补，不扫成员行防串人。
            if(!weak.anchorSecUID.length&&[hdata isKindOfClass:NSDictionary.class]){
                for(NSString *ck in @[@"anchor_info",@"anchor",@"owner_info",@"owner",@"user_info",@"user"]){
                    id box=hdata[ck];
                    if(![box isKindOfClass:NSDictionary.class])continue;
                    NSString *sec=ACFindID(box,@[@"sec_anchor_id",@"sec_uid",@"sec_user_id"],0);
                    if(sec.length){ weak.anchorSecUID=sec;
                        [weak.diag addObject:[NSString stringWithFormat:@"sec_anchor_id: 缓存缺失，homepage %@容器补齐",ck]]; break; }
                }
            }
            if(!weak.clubID.length){ weak.clubID=ACFindClubID(body,ci); if(weak.clubID.length)weak.clubIDSource=@"homepage/club_info直下"; }
            if(!weak.clubID.length){ weak.clubID=ACFindClubIDFromKeys(body,@[@"homepage_schema",@"schema",@"deep_link",@"deeplink",@"url",@"link",@"jump_url"]); if(weak.clubID.length)weak.clubIDSource=@"homepage_schema正则"; }
            if(!weak.clubID.length){ weak.clubID=ACFindClubIDFromKeys(body,@[@"participate_text",@"fansclub_mode",@"participate_mode",@"fans_name"]); if(weak.clubID.length)weak.clubIDSource=@"辅助键解析"; }
            weak.liveStateText=ACLiveStateText(body);
            // 粉丝团颜色证据值（公开字段）：theme 内容、club_icon uri、fansclub_mode/club_level/
            // participate_mode 值——只记这些，不记登录/签名信息；明确红色/人气榜词段直接判红。
            {
                NSDictionary *ciD=[ci isKindOfClass:NSDictionary.class]?ci:@{};
                NSDictionary *hd=[hdata isKindOfClass:NSDictionary.class]?hdata:@{};
                id iconVal=ACFirst(ciD,@[@"club_icon",@"clubIcon",@"icon"]);
                NSString *iconURL=@"",*iconURI=@"";
                if([iconVal isKindOfClass:NSString.class]){ iconURI=iconVal; if([iconVal hasPrefix:@"http"])iconURL=iconVal; }
                else if([iconVal isKindOfClass:NSDictionary.class]){
                    iconURI=ACStr(ACFirst(iconVal,@[@"uri",@"image_uri"]));
                    id urls=ACFirst(iconVal,@[@"url_list",@"urlList"]);
                    if([urls isKindOfClass:NSArray.class])for(id u in urls)if([ACStr(u) hasPrefix:@"http"]){ iconURL=ACStr(u); break; }
                    if(!iconURL.length)for(NSString *k in @[@"url",@"image_url",@"icon_url"])if([ACStr(iconVal[k]) hasPrefix:@"http"]){ iconURL=ACStr(iconVal[k]); break; }
                }
                if(iconURL.length)weak.clubIconURL=iconURL;
                NSString *evidenceLine=[NSString stringWithFormat:@"粉丝团颜色证据: theme=%@ club_icon=%@ club_icon_uri=%@ fansclub_mode=%@ club_level=%@ participate_mode=%@",
                    ACDescribePublicValue(hd[@"theme"],0),
                    iconURL.length?iconURL:ACDescribePublicValue(iconVal,0),
                    iconURI.length?iconURI:@"(无)",
                    ACDescribePublicValue(ACFirst(ciD,@[@"fansclub_mode",@"fans_club_mode"]),0),
                    ACDescribePublicValue(ACFirst(ciD,@[@"club_level",@"fansclub_level"]),0),
                    ACDescribePublicValue(ACFirst(ciD,@[@"participate_mode"]),0)];
                if(![weak.diag containsObject:evidenceLine])[weak.diag addObject:evidenceLine];
                [weak noteClubColorEvidenceText:[NSString stringWithFormat:@"%@ %@ %@ %@",
                    ACDescribePublicValue(hd[@"theme"],0),iconURI,iconURL,
                    ACStr(ACFirst(ciD,@[@"fansclub_mode",@"fans_club_mode"]))] basisPrefix:@"homepage字段:"];
            }
            [weak.diag addObject:[NSString stringWithFormat:@"club_id:%@ club_info键:%@ room_id:%@",weak.clubID.length?@"有":@"无（homepage/club_info未给）",
                [ci isKindOfClass:NSDictionary.class]?[[ci allKeys] componentsJoinedByString:@","]:@"无club_info",
                (weak.anchorRoom.length&&![weak.anchorRoom isEqual:@"0"])?@"有":@"无"]];
            [weak.diag addObject:[NSString stringWithFormat:@"直播间房管: homepage room_id:%@ web_rid:%@",
                (weak.anchorRoom.length&&![weak.anchorRoom isEqual:@"0"])?@"有":@"无",
                weak.anchorWebRID.length?@"有":@"无"]];
            // homepage top_fans/rank 深挖入池；无论入池多少都记诊断定性（data 键名+各嵌套条数）
            NSInteger added=[weak ingestRealRows:[weak extractRealRows:body]];
            NSMutableArray *deep=[NSMutableArray new];
            if([hdata isKindOfClass:NSDictionary.class]){
                [deep addObject:[NSString stringWithFormat:@"data键:%@",[[hdata allKeys] componentsJoinedByString:@","]]];
                for(NSString *k in [[hdata allKeys] sortedArrayUsingSelector:@selector(compare:)]){ // homepage 全字段逐项定性
                    id nv=hdata[k]; if(!nv||nv==NSNull.null)continue;
                    [deep addObject:[NSString stringWithFormat:@"%@:%@",k,ACFieldState(nv)]];
                }
            }
            [weak.diag addObject:[NSString stringWithFormat:@"homepage深挖: %@ 入池%ld行 room_id:%@",
                deep.count?[deep componentsJoinedByString:@" "]:@"无data",(long)added,(weak.anchorRoom.length&&![weak.anchorRoom isEqual:@"0"])?@"有":@"无"]];
            if(added>0)[weak.diag addObject:[NSString stringWithFormat:@"真名合并: 来源homepage 真名行%ld 位（待成员加载后匹配）",(long)added]];
            if(weak.probeStartedParallel){
                // 探针已并行/断点已显示：homepage只补总览，真名池有新行则套一次
                if(added>0&&weak.members.count)[weak applyRealPool:@"homepage真名行套池"];
                [weak updateLoadStatus];
                return;
            }
            if([weak loadRosterCheckpoint]){
                [weak loadRoomAdminCache];
                [weak applyRoomAdminIDs];
                [weak applyRealPool:@"断点恢复缓存套用"];
                [weak applyRoomAdminIDs];
                [weak acReloadMembers];
                [weak updateLoadStatus];
                [weak setQuerying:NO];
                return;
            }
            [weak earlyAdminProbesThenResolve:gen]; // 旧节奏：直奔native名册，web探针不进自动链
        });
    }];
    // guard_list 不再单独裸调（web 通道 err404、参数缺 room_id/sec_anchor_id）：
    // 统一在真名合并源里带守护参数 web/native 各试一次，诊断逐源记录。
}
- (NSMutableArray *)extract:(id)body rawCount:(NSInteger *)rawCount{
    NSMutableArray *found=[NSMutableArray new];
    if(rawCount)*rawCount=0;
    if(![body isKindOfClass:NSDictionary.class])return found;
    id data=body[@"data"];
    if(![data isKindOfClass:NSDictionary.class])return found;
    id ci=data[@"club_info"];
    if([ci isKindOfClass:NSDictionary.class]){ [self applyStats:ci];
        if(!self.clubID.length)self.clubID=ACFindClubID(body,ci);
        NSString *line=[NSString stringWithFormat:@"club_info keys: %@ fans_name=%@ name=%@ club_name=%@ fansclub_mode=%@ club_level=%@ participate_mode=%@ club_icon=%@",
            [[ci allKeys] componentsJoinedByString:@","],
            ACStr(ci[@"fans_name"]),ACStr(ci[@"name"]),ACStr(ci[@"club_name"]),
            ACDescribePublicValue(ACFirst(ci,@[@"fansclub_mode",@"fans_club_mode"]),0),
            ACDescribePublicValue(ACFirst(ci,@[@"club_level",@"fansclub_level"]),0),
            ACDescribePublicValue(ACFirst(ci,@[@"participate_mode"]),0),
            ACDescribePublicValue(ACFirst(ci,@[@"club_icon",@"clubIcon",@"icon"]),0)];
        if(![self.fieldKeys containsObject:line])[self.fieldKeys addObject:line]; }
    // 分页字段：资料只证 count=100+offset；has_more/next_offset 有则认，没有不编造游标。
    id moreValue=ACFirst(data,@[@"has_more",@"hasMore"])?:ACFirst(body,@[@"has_more",@"hasMore"]);
    self.lastHasMoreKnown=moreValue!=nil;
    self.lastHasMore=moreValue?[moreValue boolValue]:YES;
    NSNumber *nextOffset=ACNum(ACFirst(data,@[@"next_offset",@"nextOffset"])?:ACFirst(body,@[@"next_offset",@"nextOffset"]));
    self.lastNextOffset=nextOffset?nextOffset.integerValue:0;
    id rows=data[@"club_user_list"];
    if([rows isKindOfClass:NSArray.class]){
        // 1.0 club_info 团名为空时，从成员 user_fansclub_info.club_name 补
        if(!self.clubName.length){
            for(id row in rows){
                if(![row isKindOfClass:NSDictionary.class])continue;
                NSDictionary *fc=[row[@"user_fansclub_info"] isKindOfClass:NSDictionary.class]?row[@"user_fansclub_info"]:nil;
                NSString *cn=ACStr(fc[@"club_name"]);
                if(ACValidClubName(cn)){ self.clubName=cn; ACCacheClubName(self.anchorUID,cn); [self renderStats]; break; }
            }
        }
        if(rawCount)*rawCount=[rows count];
        if(!self.memberKeys){ self.memberKeys=[NSMutableSet new];
            for(NSDictionary *m in self.members)if([m[@"key"] length])[self.memberKeys addObject:m[@"key"]]; }
        NSMutableSet *seen=self.memberKeys; // 增量去重集，跨页复用不再O(n)重建
        NSInteger before=self.members.count;
        for(NSUInteger i=0;i<[rows count];i++){
            id row=rows[i];
            if(i==0&&[row isKindOfClass:NSDictionary.class]){
                [self.fieldKeys addObject:[NSString stringWithFormat:@"row keys: %@",[[row allKeys] componentsJoinedByString:@","]]];
                for(NSString *k in @[@"user_info",@"user",@"user_fansclub_info",@"fansclub_info"])
                    if([row[k] isKindOfClass:NSDictionary.class])
                        [self.fieldKeys addObject:[NSString stringWithFormat:@"%@ keys: %@",k,[[row[k] allKeys] componentsJoinedByString:@","]]];
                NSDictionary *u0=[row[@"user_info"] isKindOfClass:NSDictionary.class]?row[@"user_info"]:nil;
                id pg0=u0[@"pay_grade"]?:u0[@"payGrade"];
                [self.fieldKeys addObject:[NSString stringWithFormat:@"pay_grade keys: %@ level=%@ min=%@ max=%@ pay_scores=%@ experience=%@ user_level=%@",
                    [pg0 isKindOfClass:NSDictionary.class]?[[pg0 allKeys] componentsJoinedByString:@","]:@"(无)",
                    ACStr(pg0[@"level"]),ACStr(pg0[@"this_grade_min_diamond"]),ACStr(pg0[@"this_grade_max_diamond"]),
                    ACStr(u0[@"pay_scores"]),ACStr(u0[@"experience"]),ACStr(u0[@"level"])]];
                BOOL sampleLogged=NO;
                for(NSString *fl in self.fieldKeys)if([fl hasPrefix:@"首行样本"])sampleLogged=YES;
                if(!sampleLogged&&u0){
                    NSMutableArray *parts=[NSMutableArray new];
                    for(NSString *k in @[@"nickname",@"desensitized_nickname",@"remark_name",@"webcast_nick",@"display_id",@"short_id",@"special_id",@"web_rid",@"sec_uid",@"id_str",@"uid",@"id",@"webcast_uid",@"user_open_id",@"top_fans",@"fans_club",@"fans_group_info",@"authorization_info",@"j_accredit_info",@"follow_info",@"media_badge_image_list",@"share_qrcode_uri",@"signature",@"bg_img_url"]){
                        [parts addObject:[NSString stringWithFormat:@"%@:%@",k,ACFieldState(u0[k])]];
                    }
                    // top_fans/fans_club 嵌套键名（只报键名不报值），判断里面有没有可入池的真名行
                    for(NSString *k in @[@"top_fans",@"fans_club",@"fans_group_info",@"authorization_info",@"j_accredit_info",@"follow_info"]){
                        id nv=u0[k];
                        if([nv isKindOfClass:NSDictionary.class])
                            [parts addObject:[NSString stringWithFormat:@"%@键:%@",k,[[nv allKeys] componentsJoinedByString:@","]]];
                        else if([nv isKindOfClass:NSArray.class]&&[nv count]&&[nv[0] isKindOfClass:NSDictionary.class])
                            [parts addObject:[NSString stringWithFormat:@"%@首项键:%@",k,[[nv[0] allKeys] componentsJoinedByString:@","]]];
                        if([k isEqual:@"fans_club"]&&[nv isKindOfClass:NSDictionary.class])
                            for(NSString *sk in @[@"data",@"prefer_data"]){
                                id sv=nv[sk];
                                if([sv isKindOfClass:NSDictionary.class])
                                    [parts addObject:[NSString stringWithFormat:@"fans_club.%@键:%@",sk,[[sv allKeys] componentsJoinedByString:@","]]];
                                else if(sv&&sv!=NSNull.null)
                                    [parts addObject:[NSString stringWithFormat:@"fans_club.%@:%@",sk,ACFieldState(sv)]];
                            }
                    }
                    NSDictionary *fc0=[row[@"user_fansclub_info"] isKindOfClass:NSDictionary.class]?row[@"user_fansclub_info"]:nil;
                    NSDictionary *fcd0=[u0[@"fans_club"] isKindOfClass:NSDictionary.class]&&[u0[@"fans_club"][@"data"] isKindOfClass:NSDictionary.class]?u0[@"fans_club"][@"data"]:nil;
                    NSDictionary *rel0=ACRelationEvidence(row);
                    [parts addObject:[NSString stringWithFormat:@"subscribe:%@ top_vip_no:%@ biz_extra:%@ fans_club.data.user_guard_status=%@ guard_expired_time=%@",
                        ACFieldState(u0[@"subscribe"]),ACStr(u0[@"top_vip_no"]).length?ACStr(u0[@"top_vip_no"]):@"(无)",
                        ACFieldState(fc0[@"biz_extra"]),ACStr(fcd0[@"user_guard_status"]).length?ACStr(fcd0[@"user_guard_status"]):@"(无)",
                        ACStr(fcd0[@"guard_expired_time"]).length?ACStr(fcd0[@"guard_expired_time"]):@"(无)"]];
                    [parts addObject:[NSString stringWithFormat:@"会员判定:%@ 证据[%@] 星守护判定:%@ 证据[%@]",
                        rel0[@"memberState"],[rel0[@"memberEvidence"] length]?rel0[@"memberEvidence"]:@"无",
                        rel0[@"guardianState"],[rel0[@"guardianEvidence"] length]?rel0[@"guardianEvidence"]:@"无"]];
                    // 粉丝团颜色证据值：首行 badge 内容/mode、fans_club.data.badge_type、徽章图完整 uri
                    NSDictionary *badgeInfo0=ACClubBadgeInfo(row,u0,fc0?:@{});
                    [self.fieldKeys addObject:[NSString stringWithFormat:@"粉丝团颜色首行证据: user_fansclub_info.badge=%@ mode=%@ fans_club.data.badge_type=%@ badge_uri=%@ badge_url=%@ 判定=%@(%@)",
                        ACDescribePublicValue(fc0[@"badge"],0),
                        ACDescribePublicValue(ACFirst(fc0?:@{},@[@"mode",@"fansclub_mode"]),0),
                        ACDescribePublicValue(fcd0[@"badge_type"],0),
                        ACStr(badgeInfo0[@"clubBadgeURI"]).length?badgeInfo0[@"clubBadgeURI"]:@"(无)",
                        ACStr(badgeInfo0[@"clubBadgeURL"]).length?badgeInfo0[@"clubBadgeURL"]:@"(无)",
                        ACStr(badgeInfo0[@"clubColorState"]).length?badgeInfo0[@"clubColorState"]:@"unknown",
                        ACStr(badgeInfo0[@"clubRedBasis"]).length?badgeInfo0[@"clubRedBasis"]:@"无徽章证据"]];
                    [self.fieldKeys addObject:[NSString stringWithFormat:@"首行样本(字段:状态/长度) %@",[parts componentsJoinedByString:@" "]]];
                }
            }
            ACCollect(row,found,seen,0,[NSString stringWithFormat:@"idx:%ld-%lu",(long)self.offset,(unsigned long)i]);
        }
        [self noteClubColorFromMembers:found];
        self.rawTotal+=[rows count];
        self.dedupDropped+=MAX(0,(NSInteger)[rows count]-(NSInteger)found.count);
        (void)before;
    }
    return found;
}

- (NSDictionary *)maskScore:(id)body{
    NSInteger rows=0,unName=0,unHandle=0; NSMutableDictionary *mystery=[NSMutableDictionary new];
    id data=[body isKindOfClass:NSDictionary.class]?body[@"data"]:nil;
    id list=[data isKindOfClass:NSDictionary.class]?data[@"club_user_list"]:nil;
    if([list isKindOfClass:NSArray.class])for(id row in list){
        if(![row isKindOfClass:NSDictionary.class])continue; rows++;
        NSDictionary *u=ACExtractUserInfo(row)?:row;
        NSString *pn=ACNameFromUser(u); if(pn.length&&!ACMaskedValue(pn))unName++;
        if(ACValidHandle(ACHandleFromUser(u)))unHandle++;
        NSString *mv=ACStr(u[@"mystery_man"]); if(!mv.length)mv=@"(无)";
        mystery[mv]=@([mystery[mv] integerValue]+1);
    }
    return @{@"rows":@(rows),@"unName":@(unName),@"unHandle":@(unHandle),@"mystery":mystery};
}
- (void)probeMask{
    // 旧节奏native优先：全部成员先 native t1 一次（抖音自身栈天然登陆态，旧版靠它拉2478位），
    // native登录类被拒(-11001等)才 web t1 兜底一次；native风控/限流直接停，不切web连撞。
    // 只拉点亮先 native t0，登录类被拒才 web t0 兜底一次。
    // t0 打码不轮换 msToken、不重试；t1 限流不 3 秒连重试；不跑 t3/native t0 组合。
    NSInteger gen=self.queryGen;
    BOOL litMode=[self.rosterModeType isEqual:@"0"];
    NSMutableArray *variants=[NSMutableArray new];
    __block id rosterBody=nil; __block NSDictionary *rosterVar=nil; __block double rosterScore=-1;
    if(litMode&&self.earlyT0Body){
        NSDictionary *sc=[self maskScore:self.earlyT0Body];
        if([sc[@"rows"] integerValue]>0){
            rosterBody=self.earlyT0Body;
            rosterVar=@{@"label":@"web t0 s1（早期首屏复用）",@"type":@"0",@"source":@"1",@"channel":@"web"};
            NSInteger rows=[sc[@"rows"] integerValue];
            rosterScore=rows>0?([sc[@"unName"] integerValue]*2.0+[sc[@"unHandle"] integerValue])/(rows*3.0):0;
            [self.diag addObject:@"探针瘦身: 只拉点亮复用早期t0首屏，不重复请求"];
        }
    }
    if(!rosterBody){
        if(litMode){
            [variants addObject:@{@"label":@"native t0 s1",@"type":@"0",@"source":@"1",@"channel":@"native"}];
            if(!DyyinFansWebRiskReasonV102())
                [variants addObject:@{@"label":@"web t0 s1",@"type":@"0",@"source":@"1",@"channel":@"web"}];
        }else{
            [variants addObject:@{@"label":@"native t1 s1",@"type":@"1",@"source":@"1",@"channel":@"native"}];
            if(DyyinFansWebRiskReasonV102())
                [self.diag addObject:@"web风控/验证码冷却: probeMask 只试native t1一次，不空跑err401"];
            else
                [variants addObject:@{@"label":@"web t1 s1",@"type":@"1",@"source":@"1",@"channel":@"web"}];
        }
    }
    self.probeStartDate=NSDate.date; self.statusLabel.text=litMode?@"正在拉点亮名册…":@"正在拉全部成员名册…";
    [self.diag addObject:[NSString stringWithFormat:@"调度: 名册探针开始（查询+%.1fs，%@，最多%lu次成员请求）msToken来源:%@ 队列:%@",
        self.queryStartDate?-[self.queryStartDate timeIntervalSinceNow]:0,
        litMode?@"只拉点亮 type=0":@"全部成员 type=1",(unsigned long)variants.count,
        DyyinFansWebMSTokenSourceV102(),DyyinFansWebQueueSummaryV102()]];
    __weak typeof(self) weak=self;
    __block NSInteger idx=0,rejectedCount=0,rateRejectedCount=0;
    NSMutableArray *holder=[NSMutableArray new];
    void (^finish)(void)=^{
        if(rosterVar){ weak.bestType=rosterVar[@"type"]; weak.bestSource=rosterVar[@"source"]; weak.bestChannel=rosterVar[@"channel"]; }
        weak.rosterSource=litMode?[NSString stringWithFormat:@"type=0点亮名册（%@）",rosterVar[@"label"]?:@""]
                                  :[NSString stringWithFormat:@"type=1全量名册（%@）",rosterVar[@"label"]?:@""];
        weak.maskSummary=[NSString stringWithFormat:@"名册选用 %@（未打码比例 %.0f%%，真名池 %lu 行）",
            rosterVar[@"label"]?:@"默认",MAX(rosterScore,0)*100,(unsigned long)weak.realPool.count];
        [weak.diag addObject:[NSString stringWithFormat:@"双路合并: %@，真名池 %lu 行（名册先完整，真名后回填）",
            weak.rosterSource,(unsigned long)weak.realPool.count]];
        if(rosterBody){
          // 1.1.4 行模型构建(extract深挖99行)放后台串行队列，主线程只上屏，查出来不卡一下
          dispatch_async(ACWorkQueue(),^{
            NSDate *exT0=NSDate.date; NSInteger raw=0;
            NSMutableArray *found=nil;
            @synchronized(weak){ found=[weak extract:rosterBody rawCount:&raw]; }
            double exMs=[exT0 timeIntervalSinceNow]*-1000;
            dispatch_async(dispatch_get_main_queue(),^{
            if(gen!=weak.queryGen){ [holder removeAllObjects]; return; }
            weak.extractMs=exMs; weak.probeDoneDate=NSDate.date;
            [weak.members addObjectsFromArray:found];
            weak.offset=raw;
            if(weak.lastNextOffset>weak.offset&&weak.lastNextOffset<=weak.offset+1000)weak.offset=weak.lastNextOffset;
            long long target=[weak rosterTargetCount];
            weak.hasMore=raw>0&&found.count>0&&(!weak.lastHasMoreKnown||weak.lastHasMore)&& // 首屏98行不满100是服务端过滤，不判终；空页/重复/达总人数才停
                
                (!target||(long long)weak.members.count<target);
            weak.lastPageRaw=raw; weak.lastOK=YES; weak.rosterPagesLoaded=1;
            // 首屏先显示：97位立即上屏+分页先排上，真名合并/断点/回填随后，不阻塞翻页
            [weak acReloadMembers];
            [weak updateLoadStatus];
            [weak setQuerying:NO];
            weak.pagingStartDate=NSDate.date; weak.pagingStartCount=(NSInteger)weak.members.count;
            weak.firstScreenDate=NSDate.date;
            [weak.diag addObject:[NSString stringWithFormat:@"首屏显示: 查询+%.2fs 首屏%lu位已上屏(分批露行)，合并后台跟进",
                weak.queryStartDate?-[weak.queryStartDate timeIntervalSinceNow]:0,(unsigned long)weak.members.count]];
            if(weak.hasMore&&!weak.pausedByLimit)
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                    if(gen==weak.queryGen)[weak loadMembers];
                });
            dispatch_async(ACWorkQueue(),^{
                if(gen!=weak.queryGen)return;
                NSInteger cacheBefore=weak.cacheNameApplied,adminCacheBefore=weak.cacheAdminApplied;
                [weak loadRoomAdminCache];
                [weak applyRoomAdminIDs];
                if(weak.historicalIndex)[weak applyRealPool:@"首屏缓存/真名池"]; // 索引未就绪不现建阻塞，后台就绪时自动套
                else [weak.diag addObject:@"首屏合并: 历史索引后台预建中，就绪后自动套池"];
                [weak applyRoomAdminIDs];
                [weak.diag addObject:[NSString stringWithFormat:@"缓存立即套用: 首屏真名%ld位 房管%ld位（历史缓存，不等扩容）",
                    (long)(weak.cacheNameApplied-cacheBefore),(long)(weak.cacheAdminApplied-adminCacheBefore)]];
                [weak saveRosterCheckpoint];
                dispatch_async(dispatch_get_main_queue(),^{
                    if(gen!=weak.queryGen)return;
                    [weak acReloadMembers];
                    [weak enqueueMaskedBackfill];
                    [weak updateLoadStatus];
                    if(!weak.hasMore||weak.pausedByLimit)[weak maybeStartBackfillChain];
                });
            });
            });
          });
        }else{
            if(rejectedCount>0){
                weak.rateLimited=rateRejectedCount>0||DyyinFansWebRiskReasonV102()!=nil;
                [weak.diag addObject:[NSString stringWithFormat:@"探针瘦身: 成员请求%ld次仍无数据（被拒%ld，其中风控/限流%ld），不继续变体连撞",
                    (long)idx,(long)rejectedCount,(long)rateRejectedCount]];
            }
            if(weak.probeNative11001&&DyyinFansWebRiskReasonV102()){
                // web冷却残留+native被拒：单次探针即停，不试房管/变体连撞；冷却后手动重试走web兜底一次。
                weak.awaitingRetry=YES; weak.hasMore=NO; weak.rateLimited=YES;
                [weak.diag addObject:@"探针分类: native -11001被拒且web风控冷却残留，停自动请求；等冷却后点状态行重试（native一次、被拒再web兜底一次），连续查询延长封控"];
                weak.statusLabel.text=[weak clubFailureText];
                [weak scheduleRiskRecovery:gen];
                [weak setQuerying:NO];
            }else if(rateRejectedCount>0){ // 风控/限流后连房管兜底也不试，彻底停机等冷却
                weak.awaitingRetry=YES; weak.hasMore=NO;
                weak.statusLabel.text=@"接口风控/限流，已暂停自动请求，等冷却后点这里手动重试";
                [weak setQuerying:NO];
            }else if(rejectedCount>=2){ // native+web双通道各试一次仍被拒，不再房管探针连撞
                weak.awaitingRetry=YES; weak.hasMore=NO;
                [weak.diag addObject:@"探针分类: native与web各试一次均被拒，停自动请求等手动重试，不连撞备用探针"];
                weak.statusLabel.text=[weak clubFailureText];
                [weak setQuerying:NO];
            }else [weak tryParamVariantsThenFallback];
        }
        [holder removeAllObjects];
    };
    void (^step)(void)=^{
        if(rosterBody||idx>=(NSInteger)variants.count){ finish(); return; }
        NSDictionary *v=variants[idx++];
        NSDictionary *params=@{@"type":v[@"type"],@"source":v[@"source"],@"offset":@0,@"count":@100};
        [weak webGet:@"/webcast/fansclub/club_user_list/" params:params channel:v[@"channel"]
            priority:DyyinFansWebPriorityCriticalV102 label:v[@"label"] reply:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                [weak noteExternalStatus:body error:error];
                NSDictionary *sc=[weak maskScore:body];
                NSInteger rows=[sc[@"rows"] integerValue],un=[sc[@"unName"] integerValue],uh=[sc[@"unHandle"] integerValue];
                NSMutableArray *ms=[NSMutableArray new];
                for(NSString *k in sc[@"mystery"])[ms addObject:[NSString stringWithFormat:@"%@:%@",k,sc[@"mystery"][k]]];
                NSString *st=[weak statusOf:body error:error];
                [weak.diag addObject:[NSString stringWithFormat:@"探针 %@:%@/%ld 未打码名%ld 号%ld mystery_man{%@} %@",
                    v[@"label"],st,(long)rows,(long)un,(long)uh,[ms componentsJoinedByString:@","],
                    [weak rosterParamSummary:v[@"channel"] type:v[@"type"]]]];
                if([v[@"channel"] isEqual:@"native"]&&[@[@"-11001",@"err-11001"] containsObject:st])weak.probeNative11001=YES;
                BOOL risk=[weak isRiskStatus:st];
                BOOL rejected=risk||[@[@"-11001",@"err-11001"] containsObject:st];
                if(rejected){ rejectedCount++; weak.probeRejected++; if(risk)rateRejectedCount++; }
                if(rows==0&&([st isEqual:@"0"]||[st isEqual:@"ok"]))weak.probeOKZero=YES;
                if(rows>0){
                    rosterBody=body; rosterVar=v;
                    rosterScore=(un*2.0+uh)/(rows*3.0);
                    finish(); return;
                }
                // native风控/限流直接停，不切web连撞（旧版native t0 10001后也不靠web）；
                // native登录类被拒才web兜底一次，web再拒就停，不重试、不变体。
                if(risk&&[v[@"channel"] isEqual:@"native"]){
                    [weak.diag addObject:@"探针瘦身: native风控/限流，停自动请求，不切web连撞，等冷却手动重试"];
                    finish(); return;
                }
                ((void (^)(void))holder.firstObject)();
            });
        }];
    };
    [holder addObject:[step copy]];
    step();
}
// 真名行提取：守护/排行/homepage 返回里未打码的行（与成员去重无关，独立 seen，
// 否则头像键与成员行撞键会被 extractFallback 丢掉）。只认真名行，打码行不入池。
- (void)collectNestedReal:(id)obj found:(NSMutableArray *)found seen:(NSMutableSet *)seen depth:(int)depth{
    // 全树深挖：成员行/homepage 任意嵌套（fans_group_info、authorization_info、j_accredit_info、
    // follow_info、media_badge_image_list、fans_club.data/prefer_data、top_fans/rank 等）
    // 只要像用户行就 ACCollect 入池（只收未打码，extractRealRows 过滤；团伪行/主播本人过滤兜底，
    // 入池按头像键匹配，不直接安到成员头上防串人），再递归全部子值不漏层。
    if(depth>8||!obj||found.count>500)return;
    if([obj isKindOfClass:NSArray.class]){ for(id v in obj)[self collectNestedReal:v found:found seen:seen depth:depth+1]; return; }
    if(![obj isKindOfClass:NSDictionary.class])return;
    NSDictionary *d=obj;
    BOOL userLike=d[@"nickname"]||d[@"unique_id"]||d[@"display_id"]||d[@"sec_uid"]||d[@"id_str"]
        ||d[@"avatar_thumb"]||d[@"avatar_medium"]||d[@"user_info"]||d[@"user"]||d[@"member_info"];
    if(userLike)ACCollect(d,found,seen,0,@"nested");
    for(id v in [d allValues])[self collectNestedReal:v found:found seen:seen depth:depth+1];
}
- (NSMutableArray *)extractRealRows:(id)body{
    NSMutableArray *found=[NSMutableArray new];
    body=ACNormalizeBody(body,0); // native 搜索模型对象数组/嵌套模型先转字典形状
    if([body isKindOfClass:NSArray.class])body=@{@"data":body};
    if(![body isKindOfClass:NSDictionary.class])return found;
    NSMutableSet *seen=[NSMutableSet new];
    ACCollectAllowNoLevel=YES;
    ACCollect(body[@"data"]?:body,found,seen,0,@"real");
    // 嵌套真名行用独立 seen：与打码成员行同键也不能被丢掉，入池靠头像键去重
    [self collectNestedReal:body found:found seen:[NSMutableSet new] depth:0];
    ACCollectAllowNoLevel=NO;
    NSMutableArray *rows=[NSMutableArray new];
    for(NSDictionary *m in found){
        if(![m isKindOfClass:NSDictionary.class])continue;
        if(ACMaskedValue(ACStr(m[@"name"])))continue;
        if(self.anchorUID.length&&[ACStr(m[@"uid"]) isEqual:self.anchorUID])continue;
        if(self.anchorName.length&&[ACStr(m[@"name"]) isEqual:self.anchorName]&&![m[@"level"] integerValue])continue;
        [rows addObject:m];
    }
    return rows;
}
- (NSInteger)ingestRealRows:(NSArray *)rows{ return [self ingestRealRows:rows type:nil]; }
// 入池计数按 type 唯一头像键计：真名行已在池（缓存/主播库先入）也算该 type 入池，
// 不再因 added=0 显示 t0入池0；同 type 重复变体同行不重复计数防封顶误停。
- (NSMutableDictionary *)loadSeparateCache:(NSString *)name{
    @try{
        NSString *base=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
        if(!base.length||!name.length)return [NSMutableDictionary new];
        NSString *path=[[base stringByAppendingPathComponent:@"dyyin"] stringByAppendingPathComponent:name];
        if(![[NSFileManager defaultManager] fileExistsAtPath:path])return [NSMutableDictionary new];
        NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:path];
        return ACSanitizeCache(d);
    }@catch(__unused NSException *e){ return [NSMutableDictionary new]; }
}
- (void)saveSeparateCaches{
    NSDictionary *nickSnap=[self.nicknameCache copy],*idSnap=[self.identityCache copy];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
    @try{
        NSString *base=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
        if(!base.length)return;
        NSString *dir=[base stringByAppendingPathComponent:@"dyyin"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        for(NSArray *pair in @[@[@"memberNicknameCache.v1.plist",nickSnap?:@{}],
                               @[@"memberIdentityCache.v1.plist",idSnap?:@{}]]){
            NSMutableDictionary *c=ACSanitizeCache(pair[1]);
            if(c.count>5000)[c removeObjectsForKeys:[c.allKeys subarrayWithRange:NSMakeRange(0,c.count-5000)]];
            [c writeToFile:[dir stringByAppendingPathComponent:pair[0]] atomically:YES];
        }
    }@catch(__unused NSException *e){}
    });
}
// 单行入池：昵称缓存/身份缓存分开记，真名池按分级主键。返回 countedNew（该 type 新计数行数），
// stats 记录 insert/duplicate/reject 及原因，绝不静默丢弃。
- (NSInteger)ingestCandidate:(NSDictionary *)m type:(NSString *)type stats:(NSMutableDictionary *)stats{
    if(![m isKindOfClass:NSDictionary.class])return 0;
    if(![stats isKindOfClass:NSMutableDictionary.class])stats=[NSMutableDictionary new];
    if(!self.realPool)self.realPool=[NSMutableDictionary new];
    if(!self.poolIndex)self.poolIndex=[NSMutableDictionary new];
    if(!self.nicknameCache)self.nicknameCache=[NSMutableDictionary new];
    if(!self.identityCache)self.identityCache=[NSMutableDictionary new];
    if(!self.typePoolKeys)self.typePoolKeys=[NSMutableDictionary new];
    NSDictionary *identity=[m[@"identity"] isKindOfClass:NSDictionary.class]?m[@"identity"]:
        @{@"uid":ACNumericUID(ACStr(m[@"uid"]))?ACStr(m[@"uid"]):@"",@"sec_uid":ACValidSecUID(ACStr(m[@"secUID"]))?ACStr(m[@"secUID"]):@"",
          @"identity_verified":@(ACNumericUID(ACStr(m[@"uid"]))||ACValidSecUID(ACStr(m[@"secUID"])))};
    NSDictionary *profile=[m[@"profile"] isKindOfClass:NSDictionary.class]?m[@"profile"]:
        @{@"nickname":ACMaskedValue(ACStr(m[@"name"]))?@"":ACStr(m[@"name"]),
          @"display_id":ACValidHandle(ACStr(m[@"handle"]))?ACStr(m[@"handle"]):@"",
          @"avatar":ACStr(m[@"avatar"]),@"avatarKey":ACAvatarKeysFromRow(m).firstObject?:ACStr(m[@"avatarKey"]),
          @"avatarKeys":ACAvatarKeysFromRow(m),
          @"profile_source":@"pool",@"profile_verified":identity[@"identity_verified"]?:@NO,@"masked_status":@"clear"};
    NSString *nickResult=ACInsertNicknameCache(self.nicknameCache,profile,identity);
    if([nickResult isEqual:@"inserted"]){ self.nicknameSessionInserted++; stats[@"nickname_insert"]=@([stats[@"nickname_insert"] integerValue]+1); }
    else if([nickResult isEqual:@"duplicate"])stats[@"nickname_duplicate"]=@([stats[@"nickname_duplicate"] integerValue]+1);
    NSString *idResult=ACInsertIdentityCache(self.identityCache,identity,profile);
    if([idResult isEqual:@"inserted"]){ self.identitySessionInserted++; stats[@"identity_insert"]=@([stats[@"identity_insert"] integerValue]+1); }
    NSNumber *clubLevel=ACNum(m[@"level"])?:([m[@"memberRecord"] isKindOfClass:NSDictionary.class]?ACNum(m[@"memberRecord"][@"club_level"]):nil);
    NSString *key=ACGradedPoolKey(identity,profile,clubLevel);
    if(![ACStr(profile[@"nickname"]) length]){
        stats[@"reject"]=@([stats[@"reject"] integerValue]+1);
        stats[@"reject_nickname_masked_or_empty"]=@([stats[@"reject_nickname_masked_or_empty"] integerValue]+1);
        self.poolSessionReject++; return 0;
    }
    if(!key.length){ // 公开昵称已入昵称缓存（未验证），但无稳定关联标识不入真名池、不强行关联成员
        stats[@"reject"]=@([stats[@"reject"] integerValue]+1);
        stats[@"reject_no_stable_key"]=@([stats[@"reject_no_stable_key"] integerValue]+1);
        self.poolSessionReject++; return 0;
    }
    NSMutableSet *counted=nil;
    if(type){ counted=self.typePoolKeys[type]; if(!counted){ counted=[NSMutableSet new]; self.typePoolKeys[type]=counted; } }
    NSInteger countedNew=0;
    if(counted&&![counted containsObject:key]){ [counted addObject:key]; countedNew=1; }
    // 次级索引：全部头像键变体 -> 主键；同时保留头像键+等级复合索引兼容旧缓存
    for(NSString *avCanon in ACAvatarKeysFromRow(profile)){
        self.poolIndex[[@"av:" stringByAppendingString:avCanon]]=key;
        if(clubLevel.integerValue>0)
            self.poolIndex[[NSString stringWithFormat:@"av:%@|%ld",avCanon,(long)clubLevel.integerValue]]=key;
    }
    if([self.realPool[key] isKindOfClass:NSDictionary.class]){
        NSMutableDictionary *ex=[self.realPool[key] mutableCopy]; BOOL ch=NO;
        if(ACPlaceholderValue(ACStr(ex[@"name"]))&&!ACPlaceholderValue(ACStr(profile[@"nickname"]))){ex[@"name"]=ACStr(profile[@"nickname"]);ch=YES;}
        if(!ACValidHandle(ACStr(ex[@"handle"]))&&ACValidHandle(ACStr(profile[@"display_id"]))){ex[@"handle"]=ACStr(profile[@"display_id"]);ch=YES;}
        if([m[@"admin"] boolValue]&&![ex[@"admin"] boolValue]){ex[@"admin"]=@YES;ex[@"adminText"]=ACStr(m[@"adminText"]);ex[@"adminEvidence"]=ACStr(m[@"adminEvidence"]);ch=YES;}
        if([m[@"roomAdmin"] boolValue]&&![ex[@"roomAdmin"] boolValue]){ex[@"roomAdmin"]=@YES;ex[@"roomAdminEvidence"]=ACStr(m[@"roomAdminEvidence"]);ex[@"admin"]=@YES;ex[@"adminText"]=@"直播间房管";ch=YES;}
        for(NSString *rk in @[@"userRole",@"isInRoom",@"isInRoomKnown",@"carMgmt",@"carMgmtKnown"])
            if(m[rk]&&!ex[rk]){ex[rk]=m[rk];ch=YES;}
        // 亲密度：池行缺失才补，已有原值不覆盖
        if([m[@"intimacyKnown"] boolValue]&&![ex[@"intimacyKnown"] boolValue]){
            for(NSString *rk in @[@"intimacy",@"intimacyToday",@"intimacyTemp",@"intimacyNext",@"intimacyKnown"])
                if(m[rk])ex[rk]=m[rk];
            ch=YES;
        }
        if(m[@"guardianBadgeURL"]&&!ex[@"guardianBadgeURL"]){ex[@"guardianBadgeURL"]=m[@"guardianBadgeURL"];ex[@"guardianBadgeSource"]=ACStr(m[@"guardianBadgeSource"]).length?m[@"guardianBadgeSource"]:@"接口图";ch=YES;}
        // 灯牌徽章图：池行缺失才补，红色证据可升级（同团徽章，不跨团存缓存）
        if(m[@"clubBadgeURL"]&&!ex[@"clubBadgeURL"]){
            for(NSString *rk in @[@"clubBadgeURL",@"clubBadgeURI",@"clubBadgeSource",@"clubBadgeVariant",@"clubColorState",@"clubRedBasis"])
                if(m[rk])ex[rk]=m[rk];
            if([m[@"clubRed"] boolValue])ex[@"clubRed"]=@YES;
            ch=YES;
        }else if([m[@"clubRed"] boolValue]&&![ex[@"clubRed"] boolValue]){
            ex[@"clubRed"]=@YES; ex[@"clubColorState"]=@"red";
            if(ACStr(m[@"clubRedBasis"]).length)ex[@"clubRedBasis"]=m[@"clubRedBasis"];
            ch=YES;
        }
        NSMutableArray *mergedKeys=[ACAvatarKeysFromRow(ex) mutableCopy];
        for(NSString *k in ACAvatarKeysFromRow(profile))if(![mergedKeys containsObject:k]){ [mergedKeys addObject:k]; ch=YES; }
        if(mergedKeys.count)ex[@"avatarKeys"]=mergedKeys;
        if(ch)self.realPool[key]=ex;
        stats[@"duplicate"]=@([stats[@"duplicate"] integerValue]+1);
        self.poolSessionDuplicate++;
        return countedNew;
    }
    NSMutableDictionary *poolRow=[@{@"name":ACStr(profile[@"nickname"]),@"handle":ACStr(profile[@"display_id"]),
        @"level":clubLevel?:@0,@"uid":ACStr(identity[@"uid"]),@"secUID":ACStr(identity[@"sec_uid"]),@"openID":ACStr(identity[@"user_open_id"]),@"altUIDs":[m[@"altUIDs"] isKindOfClass:NSArray.class]?m[@"altUIDs"]:@[],
        @"avatarKey":ACAvatarKeysFromRow(profile).firstObject?:ACStr(profile[@"avatarKey"]),
        @"avatarKeys":ACAvatarKeysFromRow(profile),@"identity":identity,@"profile":profile,
        @"memberRecord":[m[@"memberRecord"] isKindOfClass:NSDictionary.class]?m[@"memberRecord"]:@{},@"profileState":ACProfileState(identity,profile)} mutableCopy];
    for(NSString *rk in @[@"memberState",@"memberLevel",@"memberExpire",@"memberStart",@"memberTypeText",@"memberAnnual",@"memberEvidence",
                          @"guardianState",@"guardianLevel",@"guardianLevelSource",@"guardianExpire",@"guardianStart",@"guardianDays",@"guardianTotalDays",@"guardianEvidence",@"guardianBadgeURL",@"guardianBadgeSource",@"memberBadgeURL",
                          @"admin",@"adminText",@"adminEvidence",@"roomAdmin",@"roomAdminEvidence",
                          @"userRole",@"isInRoom",@"isInRoomKnown",@"carMgmt",@"carMgmtKnown",
                          @"intimacy",@"intimacyToday",@"intimacyTemp",@"intimacyNext",@"intimacyKnown",
                          @"clubBadgeURL",@"clubBadgeURI",@"clubBadgeSource",@"clubBadgeVariant",@"clubRed",@"clubColorState",@"clubRedBasis"])
        if(m[rk])poolRow[rk]=m[rk];
    self.realPool[key]=poolRow;
    stats[@"insert"]=@([stats[@"insert"] integerValue]+1);
    self.poolSessionInserted++;
    return countedNew;
}
- (NSInteger)ingestRealRows:(NSArray *)rows type:(NSString *)type{
    NSMutableDictionary *stats=[NSMutableDictionary new];
    NSInteger counted=0;
    if([rows isKindOfClass:NSArray.class])
        for(id m in [rows copy])@try{ counted+=[self ingestCandidate:m type:type stats:stats]; }@catch(__unused NSException *e){}
    [self saveSeparateCaches];
    return counted;
}
// club_user_list 直解析逐阶段计数：raw->parsed->user_info->nickname_valid->identity_valid->入池/重复/拒绝(原因)。
// t0 s0 未打码100 入池0 时，诊断逐项说明100条去向。不新增请求，只处理已有响应。
- (NSDictionary *)ingestClubBody:(id)body type:(NSString *)type label:(NSString *)label{
    NSMutableDictionary *st=[NSMutableDictionary new];
    id data=[body isKindOfClass:NSDictionary.class]?body[@"data"]:nil;
    id list=[data isKindOfClass:NSDictionary.class]?data[@"club_user_list"]:nil;
    if(![list isKindOfClass:NSArray.class]){
        NSInteger added=[self ingestRealRows:[self extractRealRows:body] type:type];
        st[@"counted"]=@(added); st[@"insert"]=@(added);
        return st;
    }
    NSInteger counted=0;
    for(id row in [list copy]){@try{
        st[@"raw"]=@([st[@"raw"] integerValue]+1);
        if(![row isKindOfClass:NSDictionary.class]){
            st[@"reject"]=@([st[@"reject"] integerValue]+1);
            st[@"reject_not_dict"]=@([st[@"reject_not_dict"] integerValue]+1); continue;
        }
        st[@"parsed"]=@([st[@"parsed"] integerValue]+1);
        NSDictionary *layers=ACParseClubRow(row,type?:@"");
        if([layers[@"rejectReason"] length]){
            st[@"reject"]=@([st[@"reject"] integerValue]+1);
            NSString *rk=[@"reject_" stringByAppendingString:layers[@"rejectReason"]];
            st[rk]=@([st[rk] integerValue]+1); continue;
        }
        st[@"user_info"]=@([st[@"user_info"] integerValue]+1);
        NSDictionary *profile=layers[@"profile"],*identity=layers[@"identity"];
        if([profile[@"nickname"] length])st[@"nickname_valid"]=@([st[@"nickname_valid"] integerValue]+1);
        if([identity[@"identity_valid"] boolValue])st[@"identity_valid"]=@([st[@"identity_valid"] integerValue]+1);
        if([identity[@"identity_verified"] boolValue])st[@"identity_verified"]=@([st[@"identity_verified"] integerValue]+1);
        if(self.anchorUID.length&&[identity[@"uid"] isEqual:self.anchorUID]){
            st[@"reject"]=@([st[@"reject"] integerValue]+1);
            st[@"reject_anchor_self"]=@([st[@"reject_anchor_self"] integerValue]+1); continue;
        }
        NSMutableDictionary *cand=[@{@"name":profile[@"nickname"]?:@"",@"handle":profile[@"display_id"]?:@"",
            @"level":layers[@"memberRecord"][@"club_level"]?:@0,@"avatar":profile[@"avatar"]?:@"",
            @"avatarKey":profile[@"avatarKey"]?:@"",@"avatarKeys":profile[@"avatarKeys"]?:@[],@"uid":identity[@"uid"]?:@"",@"secUID":identity[@"sec_uid"]?:@"",@"openID":identity[@"user_open_id"]?:@"",
            @"identity":identity,@"profile":profile,@"memberRecord":layers[@"memberRecord"]} mutableCopy];
        [cand addEntriesFromDictionary:ACRelationEvidence(row)];
        [cand addEntriesFromDictionary:ACClubBadgeInfo(row,ACExtractUserInfo(row),ACExtractClubInfo(row))];
        NSDictionary *adminInfo=ACAdminInfo(row,ACExtractUserInfo(row),ACExtractClubInfo(row));
        cand[@"admin"]=adminInfo[@"admin"]; cand[@"adminText"]=adminInfo[@"adminText"]; cand[@"adminEvidence"]=adminInfo[@"adminEvidence"];
        ACMergeRoomAdminInto(cand,row);
        ACApplyRoleInfo(cand,row,ACExtractUserInfo(row));
        for(NSString *rk in @[@"intimacy",@"intimacyToday",@"intimacyTemp",@"intimacyNext",@"intimacyKnown"])
            if(layers[@"memberRecord"][rk])cand[rk]=layers[@"memberRecord"][rk];
        counted+=[self ingestCandidate:cand type:type stats:st];
    }@catch(NSException *e){ st[@"reject"]=@([st[@"reject"] integerValue]+1); st[@"reject_exception"]=@([st[@"reject_exception"] integerValue]+1); } }
    st[@"counted"]=@(counted);
    [self saveSeparateCaches];
    if([type isEqual:@"0"]){
        if(!self.t0StageStats)self.t0StageStats=[NSMutableDictionary new];
        for(NSString *k in st)self.t0StageStats[k]=@([self.t0StageStats[k] integerValue]+[st[k] integerValue]);
        NSMutableArray *reasons=[NSMutableArray new];
        for(NSString *k in [[st allKeys] sortedArrayUsingSelector:@selector(compare:)])
            if([k hasPrefix:@"reject_"])[reasons addObject:[NSString stringWithFormat:@"%@=%ld",[k substringFromIndex:7],(long)[st[k] integerValue]]];
        [self.diag addObject:[NSString stringWithFormat:
            @"t0逐阶段 %@: raw=%ld parsed=%ld user_info=%ld nickname_valid=%ld identity_valid=%ld identity_verified=%ld pool_insert=%ld duplicate=%ld reject=%ld 拒绝原因{%@} nickname_cache_insert=%ld identity_cache_insert=%ld 路径=data.club_user_list[].user_info.nickname",
            label?:@"t0",(long)[st[@"raw"] integerValue],(long)[st[@"parsed"] integerValue],(long)[st[@"user_info"] integerValue],
            (long)[st[@"nickname_valid"] integerValue],(long)[st[@"identity_valid"] integerValue],(long)[st[@"identity_verified"] integerValue],
            (long)[st[@"insert"] integerValue],(long)[st[@"duplicate"] integerValue],(long)[st[@"reject"] integerValue],
            reasons.count?[reasons componentsJoinedByString:@","]:@"无",
            (long)[st[@"nickname_insert"] integerValue],(long)[st[@"identity_insert"] integerValue]]];
    }
    return st;
}
// 按头像键把真名池合并回打码成员行；匹配不上保持打码，不编造。
// 顺带查跨会话缓存（bfCache 以头像键存过往合并结果）。

// 独立房管缓存：ApplicationSupport/dyyin/roomAdminCache.v1.plist
// 结构 {anchorUID:{uids:[],openIDs:[],updatedAt:秒,evidence:""}}，以 anchorUID 为键防串团。
// 房管主来源是查询探针（进房名单/池行字段），缓存只是下播/接口不给名单时的兜底。
- (NSString *)roomAdminCachePath{
    NSString *base=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
    if(!base.length)return [NSTemporaryDirectory() stringByAppendingPathComponent:@"roomAdminCache.v1.plist"];
    NSString *dir=[base stringByAppendingPathComponent:@"dyyin"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"roomAdminCache.v1.plist"];
}
- (void)loadRoomAdminCache{
    if(!self.anchorUID.length)return;
    if([self.roomAdminCacheAnchor isEqual:self.anchorUID])return;
    self.roomAdminCacheAnchor=self.anchorUID;
    self.roomAdminCacheUIDs=[NSMutableSet new]; self.roomAdminCacheOpenIDs=[NSMutableSet new];
    self.roomAdminCacheUpdatedAt=nil; self.roomAdminCacheEvidence=@"";
    @try{
        NSDictionary *all=[NSDictionary dictionaryWithContentsOfFile:[self roomAdminCachePath]];
        NSDictionary *entry=[all[self.anchorUID] isKindOfClass:NSDictionary.class]?all[self.anchorUID]:nil;
        if(!entry)return;
        for(id v in ([entry[@"uids"] isKindOfClass:NSArray.class]?entry[@"uids"]:@[]))
            if(ACNumericUID(ACStr(v)))[self.roomAdminCacheUIDs addObject:ACStr(v)];
        for(id v in ([entry[@"openIDs"] isKindOfClass:NSArray.class]?entry[@"openIDs"]:@[]))
            if(ACNumericUID(ACStr(v)))[self.roomAdminCacheOpenIDs addObject:ACStr(v)];
        if([entry[@"updatedAt"] isKindOfClass:NSNumber.class])self.roomAdminCacheUpdatedAt=entry[@"updatedAt"];
        self.roomAdminCacheEvidence=ACStr(entry[@"evidence"]);
    }@catch(__unused NSException *e){}
}
// 本轮探针拿到非空名单立即原子写盘（标记前先落盘，标记后补写一次更新证据/时间）。
- (void)saveRoomAdminCacheWithEvidence:(NSString *)evidence{
    if(!self.anchorUID.length)return;
    if(!self.roomAdminUIDs.count&&!self.roomAdminOpenIDs.count)return;
    @try{
        NSMutableDictionary *all=ACSanitizeCache([NSDictionary dictionaryWithContentsOfFile:[self roomAdminCachePath]]);
        NSNumber *now=@(NSDate.date.timeIntervalSince1970);
        all[self.anchorUID]=@{@"uids":[[self.roomAdminUIDs allObjects] sortedArrayUsingSelector:@selector(compare:)],
                              @"openIDs":[[self.roomAdminOpenIDs allObjects] sortedArrayUsingSelector:@selector(compare:)],
                              @"updatedAt":now,@"evidence":evidence.length?evidence:@"room.admin_user_ids/open_ids"};
        if([all writeToFile:[self roomAdminCachePath] atomically:YES]){
            self.roomAdminCacheAnchor=self.anchorUID;
            self.roomAdminCacheUIDs=[self.roomAdminUIDs mutableCopy];
            self.roomAdminCacheOpenIDs=[self.roomAdminOpenIDs mutableCopy];
            self.roomAdminCacheUpdatedAt=now;
            self.roomAdminCacheEvidence=evidence.length?evidence:@"room.admin_user_ids/open_ids";
        }
    }@catch(__unused NSException *e){}
}
- (NSInteger)poolRoomAdminCount{
    NSInteger n=0; for(NSDictionary *pp in self.realPool.allValues)if([pp[@"roomAdmin"] boolValue])n++;
    return n;
}
// admin_user_ids/open_ids 套名册+真名池。名册 uid 脱敏时（求初真：名单4个、名册有效UID0、标记0），
// 用真名池/历史身份缓存/昵称缓存/bfCache 把 admin uid 转成头像键/抖音号/昵称再匹配名册行；
// 池房管行传播到名册同头像行；缓存名单同样映射。路径计数：直配uid/池映射/缓存映射，未匹配记原因。
// admin uid 只记个数不记全值。昵称只在唯一时匹配，防同名串人；头像键/抖音号优先。
- (NSInteger)applyRoomAdminIDs{
    [self loadRoomAdminCache];
    BOOL live=self.roomAdminUIDs.count||self.roomAdminOpenIDs.count;
    NSSet *uidSet=live?self.roomAdminUIDs:self.roomAdminCacheUIDs;
    NSSet *openSet=live?self.roomAdminOpenIDs:self.roomAdminCacheOpenIDs;
    if(!uidSet.count&&!openSet.count){
        // 无名单时仍传播池房管行（行内证据）到名册同头像行
        if(![self poolRoomAdminCount])return 0;
    }
    if(!live&&(uidSet.count||openSet.count))self.roomAdminUsedCache=YES;
    self.roomAdminMatchDirect=0; self.roomAdminMatchPool=0; self.roomAdminMatchCache=0;
    self.roomAdminUnmatched=0; self.roomAdminUnmatchedNoMap=0;
    self.roomAdminUnmatchedNoRoster=0; self.roomAdminUnmatchedAmbiguous=0;
    NSInteger marked=0; __block BOOL anyHit=NO;
    // 身份描述符：admin id -> {avatarKey,name,handle,source:pool/cache}
    NSMutableDictionary *desc=[NSMutableDictionary new];
    void (^addDesc)(NSString *,NSDictionary *,NSString *)=^(NSString *aid,NSDictionary *row,NSString *source){
        if(!ACNumericUID(aid)||![row isKindOfClass:NSDictionary.class])return;
        NSMutableDictionary *d=[desc[aid] mutableCopy]?:[NSMutableDictionary new];
        NSString *av=ACCanonicalKey(ACStr(row[@"avatarKey"]));
        if(!av.length)av=ACCanonicalKey(ACStr(row[@"avatar"]));
        if(av.length&&!ACStr(d[@"avatarKey"]).length)d[@"avatarKey"]=av;
        NSString *nm=ACStr(row[@"name"]); if(!nm.length)nm=ACStr(row[@"nickname"]);
        if(nm.length&&!ACMaskedValue(nm)&&!ACStr(d[@"name"]).length)d[@"name"]=nm;
        NSString *hd=ACStr(row[@"handle"]); if(!ACValidHandle(hd))hd=ACStr(row[@"display_id"]);
        if(ACValidHandle(hd)&&!ACValidHandle(ACStr(d[@"handle"])))d[@"handle"]=hd;
        if(!ACStr(d[@"source"]).length||[source isEqual:@"pool"])d[@"source"]=source;
        if(d.count)desc[aid]=d;
    };
    void (^descFromRow)(NSDictionary *,NSString *)=^(NSDictionary *row,NSString *source){
        if(![row isKindOfClass:NSDictionary.class])return;
        addDesc(ACStr(row[@"uid"]),row,source);
        if([row[@"altUIDs"] isKindOfClass:NSArray.class])for(id x in row[@"altUIDs"])addDesc(ACStr(x),row,source);
        addDesc(ACStr(row[@"openID"]),row,source);
        addDesc(ACStr(row[@"user_open_id"]),row,source);
        NSDictionary *ident=[row[@"identity"] isKindOfClass:NSDictionary.class]?row[@"identity"]:nil;
        if(ident){ addDesc(ACStr(ident[@"uid"]),row,source); addDesc(ACStr(ident[@"user_open_id"]),row,source);
            if([ident[@"altUIDs"] isKindOfClass:NSArray.class])for(id x in ident[@"altUIDs"])addDesc(ACStr(x),row,source); }
    };
    for(NSDictionary *pp in self.realPool.allValues)descFromRow(pp,@"pool");
    for(NSString *k in self.identityCache.allKeys){
        NSDictionary *v=self.identityCache[k];
        descFromRow(v,@"cache");
        if([k hasPrefix:@"uid:"])addDesc([k substringFromIndex:4],v,@"cache");
    }
    for(NSString *k in self.nicknameCache.allKeys){
        NSDictionary *v=self.nicknameCache[k];
        descFromRow(v,@"cache");
        if([k hasPrefix:@"uid:"])addDesc([k substringFromIndex:4],v,@"cache");
    }
    for(NSDictionary *v in [self bfCacheDict].allValues)descFromRow(v,@"cache");
    // 名册索引
    NSMutableDictionary *byAvatar=[NSMutableDictionary new],*byHandle=[NSMutableDictionary new],*byName=[NSMutableDictionary new];
    for(NSUInteger i=0;i<self.members.count;i++){
        NSDictionary *m=self.members[i]; if(![m isKindOfClass:NSDictionary.class])continue;
        NSString *av=ACCanonicalKey(ACStr(m[@"avatarKey"]));
        if(av.length){ NSMutableArray *a=byAvatar[av]?:[NSMutableArray new]; [a addObject:@(i)]; byAvatar[av]=a; }
        NSString *hd=ACStr(m[@"handle"]).lowercaseString;
        if(ACValidHandle(hd)){ NSMutableArray *a=byHandle[hd]?:[NSMutableArray new]; [a addObject:@(i)]; byHandle[hd]=a; }
        NSString *nm=ACStr(m[@"name"]);
        if(nm.length&&!ACMaskedValue(nm)){ NSMutableArray *a=byName[nm]?:[NSMutableArray new]; [a addObject:@(i)]; byName[nm]=a; }
    }
    __block NSInteger newlyMarked=0;
    void (^markRow)(NSUInteger,NSString *)=^(NSUInteger i,NSString *ev){
        NSDictionary *m=self.members[i]; if(![m isKindOfClass:NSDictionary.class])return;
        BOOL was=[m[@"roomAdmin"] boolValue];
        NSMutableDictionary *row=[m mutableCopy];
        row[@"roomAdmin"]=@YES; row[@"admin"]=@YES; row[@"adminText"]=@"直播间房管";
        row[@"roomAdminEvidence"]=ev; row[@"adminEvidence"]=ev;
        self.members[i]=row;
        anyHit=YES;
        if(!was){ newlyMarked++; if(live)self.roomAdminLiveMarked++; else if(uidSet.count||openSet.count)self.roomAdminCacheMarked++; }
        NSString *avKey=ACCanonicalKey(ACStr(m[@"avatarKey"]));
        if(avKey.length){
            NSString *ck=[@"av:" stringByAppendingString:avKey];
            NSMutableDictionary *cacheHit=[[self bfCacheDict][ck] mutableCopy]?:[NSMutableDictionary new];
            if(!ACMaskedValue(ACStr(m[@"name"]))&&ACStr(m[@"name"]).length)cacheHit[@"name"]=ACStr(m[@"name"]);
            if(ACValidHandle(ACStr(m[@"handle"])))cacheHit[@"handle"]=ACStr(m[@"handle"]);
            if(ACNumericUID(ACStr(m[@"uid"])))cacheHit[@"uid"]=ACStr(m[@"uid"]);
            if(ACNumericUID(ACStr(m[@"openID"])))cacheHit[@"openID"]=ACStr(m[@"openID"]);
            cacheHit[@"avatarKey"]=avKey;
            cacheHit[@"roomAdmin"]=@YES; cacheHit[@"admin"]=@YES; cacheHit[@"adminText"]=@"直播间房管";
            cacheHit[@"roomAdminEvidence"]=ev; cacheHit[@"adminEvidence"]=ev;
            if(self.anchorUID.length)cacheHit[@"adminAnchorUID"]=self.anchorUID;
            [[self bfCacheDict] setObject:cacheHit forKey:ck];
        }
    };
    // 池行直配标记（名单命中池行 uid/openID）
    for(NSString *k in [self.realPool.allKeys copy]){
        NSDictionary *m=self.realPool[k]; if(![m isKindOfClass:NSDictionary.class])continue;
        NSMutableSet *ids=[NSMutableSet new];
        if(ACNumericUID(ACStr(m[@"uid"])))[ids addObject:ACStr(m[@"uid"])];
        if([m[@"altUIDs"] isKindOfClass:NSArray.class])for(id x in m[@"altUIDs"])if(ACNumericUID(ACStr(x)))[ids addObject:ACStr(x)];
        if(ACNumericUID(ACStr(m[@"openID"])))[ids addObject:ACStr(m[@"openID"])];
        NSDictionary *ident=[m[@"identity"] isKindOfClass:NSDictionary.class]?m[@"identity"]:@{};
        if(ACNumericUID(ACStr(ident[@"uid"])))[ids addObject:ACStr(ident[@"uid"])];
        if(ACNumericUID(ACStr(ident[@"user_open_id"])))[ids addObject:ACStr(ident[@"user_open_id"])];
        if(![ids intersectsSet:uidSet?:[NSSet set]]&&![ids intersectsSet:openSet?:[NSSet set]])continue;
        NSMutableDictionary *row=[m mutableCopy];
        row[@"roomAdmin"]=@YES; row[@"admin"]=@YES; row[@"adminText"]=@"直播间房管";
        NSString *ev=live?@"room.admin_user_ids/open_ids":@"room.admin_user_ids/open_ids（房管来自缓存）";
        row[@"roomAdminEvidence"]=ev; row[@"adminEvidence"]=ev;
        self.realPool[k]=row;
    }
    // 逐个 admin id 匹配名册
    NSMutableSet *allAdmin=[NSMutableSet new];
    [allAdmin unionSet:uidSet?:[NSSet set]]; [allAdmin unionSet:openSet?:[NSSet set]];
    for(NSString *aid in allAdmin){
        // 直配：名册行 uid/alt/openID
        NSMutableArray *direct=[NSMutableArray new];
        for(NSUInteger i=0;i<self.members.count;i++){
            NSDictionary *m=self.members[i]; if(![m isKindOfClass:NSDictionary.class])continue;
            NSMutableSet *ids=[NSMutableSet new];
            if(ACNumericUID(ACStr(m[@"uid"])))[ids addObject:ACStr(m[@"uid"])];
            if([m[@"altUIDs"] isKindOfClass:NSArray.class])for(id x in m[@"altUIDs"])if(ACNumericUID(ACStr(x)))[ids addObject:ACStr(x)];
            if(ACNumericUID(ACStr(m[@"openID"])))[ids addObject:ACStr(m[@"openID"])];
            NSDictionary *ident=[m[@"identity"] isKindOfClass:NSDictionary.class]?m[@"identity"]:@{};
            if(ACNumericUID(ACStr(ident[@"uid"])))[ids addObject:ACStr(ident[@"uid"])];
            if(ACNumericUID(ACStr(ident[@"user_open_id"])))[ids addObject:ACStr(ident[@"user_open_id"])];
            if([ids containsObject:aid])[direct addObject:@(i)];
        }
        NSString *baseEv=live?@"room.admin_user_ids/open_ids":@"room.admin_user_ids/open_ids（房管来自缓存）";
        if(direct.count){
            self.roomAdminMatchDirect++;
            for(NSNumber *n in direct)markRow(n.unsignedIntegerValue,[baseEv stringByAppendingString:@" 直配uid"]);
            continue;
        }
        NSDictionary *d=desc[aid];
        if(!d||(!ACStr(d[@"avatarKey"]).length&&!ACValidHandle(ACStr(d[@"handle"]))&&!ACStr(d[@"name"]).length)){
            self.roomAdminUnmatched++; self.roomAdminUnmatchedNoMap++; continue;
        }
        NSArray *hits=nil; BOOL ambiguous=NO;
        NSString *av=ACCanonicalKey(ACStr(d[@"avatarKey"]));
        if(av.length&&[byAvatar[av] count])hits=byAvatar[av];
        if(!hits&&ACValidHandle(ACStr(d[@"handle"]))){
            NSArray *h=byHandle[ACStr(d[@"handle"]).lowercaseString];
            if(h.count==1)hits=h; else if(h.count>1)ambiguous=YES;
        }
        if(!hits&&!ambiguous&&ACStr(d[@"name"]).length){
            NSArray *h=byName[ACStr(d[@"name"])];
            if(h.count==1)hits=h; else if(h.count>1)ambiguous=YES;
        }
        if(hits.count){
            BOOL poolSrc=[ACStr(d[@"source"]) isEqual:@"pool"];
            if(poolSrc)self.roomAdminMatchPool++; else self.roomAdminMatchCache++;
            NSString *ev=[baseEv stringByAppendingString:poolSrc?@" 池映射(头像/抖音号/昵称)":@" 缓存映射(头像/抖音号/昵称)"];
            for(NSNumber *n in hits)markRow(n.unsignedIntegerValue,ev);
        }else{
            self.roomAdminUnmatched++;
            if(ambiguous)self.roomAdminUnmatchedAmbiguous++; else self.roomAdminUnmatchedNoRoster++;
        }
    }
    // 池房管行传播到名册同头像/同抖音号行（名单未覆盖的行内证据）
    for(NSDictionary *pp in self.realPool.allValues){
        if(![pp[@"roomAdmin"] boolValue])continue;
        NSString *av=ACCanonicalKey(ACStr(pp[@"avatarKey"]));
        NSArray *hits=av.length?byAvatar[av]:nil;
        if(!hits.count&&ACValidHandle(ACStr(pp[@"handle"]))){
            NSArray *h=byHandle[ACStr(pp[@"handle"]).lowercaseString];
            if(h.count==1)hits=h;
        }
        for(NSNumber *n in hits?:@[]){
            NSDictionary *m=self.members[n.unsignedIntegerValue];
            if(![m[@"roomAdmin"] boolValue]){
                self.roomAdminMatchPool++;
                markRow(n.unsignedIntegerValue,@"真名池房管行传播(同头像/抖音号)");
            }
        }
    }
    marked=newlyMarked;
    if(anyHit){
        { NSDictionary *snap=[[self bfCacheDict] copy]; NSString *bp=[self bfCachePath]; dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ @try{ [ACSanitizeCache(snap) writeToFile:bp atomically:YES]; }@catch(__unused NSException *e){} }); }
        if(live)[self saveRoomAdminCacheWithEvidence:@"room.admin_user_ids/open_ids（标记后补写）"];
        [self acReloadMembers];
    }
    return marked;
}
- (void)prebuildHistoricalIndexInBackground{
    // 首查提速：查询一开始就后台建历史索引(约2万条)，与解析/homepage/探针并行；
    // 建完主线程一次性赋值。applyRealPool若先到仍同步建(幂等)，不读半成品。
    if(self.historicalIndex||self.historicalBuilding)return;
    self.historicalBuilding=YES;
    NSDictionary *nickSnap=[self.nicknameCache copy],*idSnap=[self.identityCache copy];
    NSInteger gen=self.queryGen;
    __weak typeof(self) weak=self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSDictionary *bfSnap=[[weak bfCacheDict] copy]; // bfCache读盘也在后台
        NSMutableDictionary *index=[NSMutableDictionary new];
        NSMutableSet *amb=[NSMutableSet new];
        [weak buildHistoricalIndexInto:index ambiguous:amb bf:bfSnap nick:nickSnap ident:idSnap];
        dispatch_async(dispatch_get_main_queue(),^{
            weak.historicalBuilding=NO;
            if(gen!=weak.queryGen||weak.historicalIndex)return;
            weak.historicalIndex=index; weak.historicalAmbiguous=amb;
            [weak.diag addObject:[NSString stringWithFormat:@"历史缓存索引: 后台预建完成 索引%lu键 歧义%lu键（与解析并行，零请求）",
                (unsigned long)index.count,(unsigned long)amb.count]];
            if(weak.members.count)[weak applyRealPool:@"后台索引就绪套池"];
        });
    });
}
- (void)buildHistoricalIndexIfNeeded{
    if(self.historicalIndex)return;
    NSMutableDictionary *index=[NSMutableDictionary new];
    NSMutableSet *amb=[NSMutableSet new];
    [self buildHistoricalIndexInto:index ambiguous:amb bf:[self bfCacheDict] nick:self.nicknameCache ident:self.identityCache];
    self.historicalIndex=index; self.historicalAmbiguous=amb;
    [self.diag addObject:[NSString stringWithFormat:@"历史缓存索引: bfCache%lu 昵称缓存%lu 身份缓存%lu -> 索引%lu键 歧义%lu键（零请求）",
        (unsigned long)[self bfCacheDict].count,(unsigned long)self.nicknameCache.count,
        (unsigned long)self.identityCache.count,(unsigned long)index.count,(unsigned long)amb.count]];
}
- (void)buildHistoricalIndexInto:(NSMutableDictionary *)histIndex ambiguous:(NSMutableSet *)histAmb bf:(NSDictionary *)bfDict nick:(NSDictionary *)nickDict ident:(NSDictionary *)idDict{
    // 历史合并缓存20035条旧版只查 av:<单键> 精确命中，昵称/身份缓存里的头像键
    // 没建索引。现零请求建全索引：uid/sec/open/handle/avatar全部键，冲突标歧义不套。
    void (^addHit)(NSString *,NSDictionary *)=^(NSString *indexKey,NSDictionary *hit){
        if(!indexKey.length||![hit isKindOfClass:NSDictionary.class])return;
        NSString *name=ACStr(hit[@"name"]); if(!name.length)name=ACStr(hit[@"nickname"]);
        NSString *handle=ACValidHandle(ACStr(hit[@"handle"]))?ACStr(hit[@"handle"]):
            (ACValidHandle(ACStr(hit[@"display_id"]))?ACStr(hit[@"display_id"]):@"");
        if((!name.length||ACMaskedValue(name))&&!handle.length)return;
        if([histAmb containsObject:indexKey])return;
        NSDictionary *old=histIndex[indexKey];
        if(old){
            NSString *oldName=ACStr(old[@"name"]),*oldHandle=ACStr(old[@"handle"]);
            NSString *oldUID=ACStr(old[@"uid"]),*newUID=ACStr(hit[@"uid"]);
            NSString *oldSec=ACStr(old[@"secUID"]),*newSec=ACStr(hit[@"secUID"]);
            BOOL conflict=(oldName.length&&name.length&&!ACMaskedValue(oldName)&&!ACMaskedValue(name)&&![oldName isEqual:name])||
                (oldHandle.length&&handle.length&&[oldHandle caseInsensitiveCompare:handle]!=NSOrderedSame)||
                (ACNumericUID(oldUID)&&ACNumericUID(newUID)&&![oldUID isEqual:newUID])||
                (ACValidSecUID(oldSec)&&ACValidSecUID(newSec)&&![oldSec isEqual:newSec]);
            if(conflict){
                [histIndex removeObjectForKey:indexKey];
                [histAmb addObject:indexKey];
                return;
            }
            NSMutableDictionary *merged=[old mutableCopy];
            if(!ACStr(merged[@"name"]).length&&name.length&&!ACMaskedValue(name))merged[@"name"]=name;
            if(!ACValidHandle(ACStr(merged[@"handle"]))&&handle.length)merged[@"handle"]=handle;
            for(NSString *k in @[@"uid",@"secUID",@"openID",@"admin",@"adminText",@"adminEvidence",
                                 @"roomAdmin",@"roomAdminEvidence",@"adminAnchorUID",@"memberState",@"guardianState"])
                if(hit[k]&&!merged[k])merged[k]=hit[k];
            NSMutableArray *keys=[ACAvatarKeysFromRow(merged) mutableCopy];
            for(NSString *k in ACAvatarKeysFromRow(hit))if(![keys containsObject:k])[keys addObject:k];
            merged[@"avatarKeys"]=keys;
            histIndex[indexKey]=merged;
            return;
        }
        NSMutableDictionary *row=[hit mutableCopy];
        row[@"name"]=ACMaskedValue(name)?@"":name;
        row[@"handle"]=handle;
        row[@"avatarKeys"]=ACAvatarKeysFromRow(hit);
        histIndex[indexKey]=row;
    };
    void (^indexEntry)(NSString *,NSDictionary *)=^(NSString *cacheKey,NSDictionary *value){
        if(![value isKindOfClass:NSDictionary.class])return;
        NSMutableDictionary *hit=[value mutableCopy];
        if(!ACStr(hit[@"name"]).length&&ACStr(hit[@"nickname"]).length)hit[@"name"]=ACStr(hit[@"nickname"]);
        if(!ACStr(hit[@"handle"]).length&&ACStr(hit[@"display_id"]).length)hit[@"handle"]=ACStr(hit[@"display_id"]);
        if(!ACStr(hit[@"secUID"]).length&&ACStr(hit[@"sec_uid"]).length)hit[@"secUID"]=ACStr(hit[@"sec_uid"]);
        NSMutableArray *avatarKeys=[ACAvatarKeysFromRow(hit) mutableCopy];
        if([cacheKey hasPrefix:@"av:"]){
            NSString *raw=[cacheKey substringFromIndex:3];
            NSRange bar=[raw rangeOfString:@"|"];
            if(bar.location!=NSNotFound)raw=[raw substringToIndex:bar.location];
            NSString *k=ACAvatarKey(raw);
            if(!k.length)k=ACCanonicalKey(raw);
            if(k.length&&![avatarKeys containsObject:k])[avatarKeys addObject:k];
        }
        if([cacheKey hasPrefix:@"nick:"]){
            NSRange bar=[cacheKey rangeOfString:@"|" options:NSBackwardsSearch];
            if(bar.location!=NSNotFound){
                NSString *k=ACAvatarKey([cacheKey substringFromIndex:bar.location+1]);
                if(!k.length)k=ACCanonicalKey([cacheKey substringFromIndex:bar.location+1]);
                if(k.length&&![avatarKeys containsObject:k])[avatarKeys addObject:k];
            }
        }
        hit[@"avatarKeys"]=avatarKeys;
        if(ACNumericUID(ACStr(hit[@"uid"])))addHit([@"uid:" stringByAppendingString:ACStr(hit[@"uid"])],hit);
        if(ACValidSecUID(ACStr(hit[@"secUID"])))addHit([@"sec:" stringByAppendingString:ACStr(hit[@"secUID"])],hit);
        if(ACNumericUID(ACStr(hit[@"openID"])))addHit([@"open:" stringByAppendingString:ACStr(hit[@"openID"])],hit);
        if(ACValidHandle(ACStr(hit[@"handle"])))addHit([@"handle:" stringByAppendingString:ACStr(hit[@"handle"]).lowercaseString],hit);
        for(NSString *k in avatarKeys)addHit([@"av:" stringByAppendingString:k],hit);
        if([cacheKey hasPrefix:@"uid:"]||[cacheKey hasPrefix:@"sec:"])addHit(cacheKey,hit);
    };
    for(NSString *k in bfDict.allKeys)indexEntry(k,bfDict[k]);
    for(NSString *k in nickDict.allKeys)indexEntry(k,nickDict[k]);
    for(NSString *k in idDict.allKeys)indexEntry(k,idDict[k]);
}
- (NSInteger)applyRealPool:(NSString *)source{ return [self applyRealPool:source fromIndex:0]; }
- (NSInteger)applyRealPool:(NSString *)source fromIndex:(NSUInteger)fromIndex{
    NSInteger matched=0; BOOL anyChanged=NO;
    NSMutableArray *changedRows=[NSMutableArray new]; // UI批量刷新：攒齐只刷可见行一次，不再逐行reload
    if(![self.members isKindOfClass:NSMutableArray.class])return 0;
    if(![self.realPool isKindOfClass:NSMutableDictionary.class])self.realPool=[NSMutableDictionary new];
    if(![self.poolIndex isKindOfClass:NSMutableDictionary.class])self.poolIndex=[NSMutableDictionary new];
    NSDate *mgT0=NSDate.date;
    if(!self.historicalIndex&&!self.historicalBuilding)[self buildHistoricalIndexIfNeeded]; // 后台预建中不现建阻塞主线程，就绪自动套
    for(NSUInteger i=fromIndex;i<self.members.count;i++){@try{
        NSDictionary *m=self.members[i];
        if(![m isKindOfClass:NSDictionary.class])continue;
        NSDictionary *hit=nil; BOOL hitFromCache=NO;
        NSMutableArray *identityKeys=[NSMutableArray new];
        if(ACNumericUID(ACStr(m[@"uid"])))[identityKeys addObject:[@"uid:" stringByAppendingString:ACStr(m[@"uid"])]];
        if(ACValidSecUID(ACStr(m[@"secUID"])))[identityKeys addObject:[@"sec:" stringByAppendingString:ACStr(m[@"secUID"])]];
        if(ACNumericUID(ACStr(m[@"openID"])))[identityKeys addObject:[@"open:" stringByAppendingString:ACStr(m[@"openID"])]];
        if([m[@"altUIDs"] isKindOfClass:NSArray.class])
            for(id u in m[@"altUIDs"])if(ACNumericUID(ACStr(u)))[identityKeys addObject:[@"uid:" stringByAppendingString:ACStr(u)]];
        if(ACValidHandle(ACStr(m[@"handle"])))
            [identityKeys addObject:[@"handle:" stringByAppendingString:ACStr(m[@"handle"]).lowercaseString]];
        for(NSString *k in identityKeys){
            hit=self.realPool[k];
            if([hit isKindOfClass:NSDictionary.class])break;
            hit=self.historicalIndex[k];
            if([hit isKindOfClass:NSDictionary.class]){ hitFromCache=YES; break; }
        }
        NSArray *avatarKeys=ACAvatarKeysFromRow(m);
        if(![hit isKindOfClass:NSDictionary.class]){
            for(NSString *avKey in avatarKeys){
                NSString *avFull=[@"av:" stringByAppendingString:avKey];
                NSString *composite=[m[@"level"] integerValue]>0?
                    [NSString stringWithFormat:@"av:%@|%ld",avKey,(long)[m[@"level"] integerValue]]:avFull;
                for(NSString *cand in @[avFull,composite]){
                    NSString *primary=self.poolIndex[cand]?:cand;
                    hit=self.realPool[primary];
                    if([hit isKindOfClass:NSDictionary.class])break;
                    if([self.historicalAmbiguous containsObject:cand])continue;
                    hit=self.historicalIndex[cand];
                    if([hit isKindOfClass:NSDictionary.class]){ hitFromCache=YES; break; }
                    hit=[[self bfCacheDict] objectForKey:cand];
                    if([hit isKindOfClass:NSDictionary.class]){ hitFromCache=YES; break; }
                }
                if([hit isKindOfClass:NSDictionary.class])break;
            }
        }
        if(![hit isKindOfClass:NSDictionary.class])continue;
        NSMutableDictionary *row=[m mutableCopy];
        BOOL changed=NO,nameChanged=NO;
        if(ACMaskedValue(ACStr(row[@"name"]))&&[ACStr(hit[@"name"]) length]&&!ACMaskedValue(ACStr(hit[@"name"]))){ row[@"name"]=ACStr(hit[@"name"]); changed=YES; nameChanged=YES; }
        if(!ACValidHandle(ACStr(row[@"handle"]))&&ACValidHandle(ACStr(hit[@"handle"]))){ row[@"handle"]=ACStr(hit[@"handle"]); changed=YES; nameChanged=YES; }
        if(!ACNumericUID(ACStr(row[@"uid"]))&&ACNumericUID(ACStr(hit[@"uid"]))){ row[@"uid"]=ACStr(hit[@"uid"]); changed=YES; }
        if(!ACValidSecUID(ACStr(row[@"secUID"]))&&ACValidSecUID(ACStr(hit[@"secUID"]))){ row[@"secUID"]=ACStr(hit[@"secUID"]); changed=YES; }
        if(!ACNumericUID(ACStr(row[@"openID"]))&&ACNumericUID(ACStr(hit[@"openID"]))){ row[@"openID"]=ACStr(hit[@"openID"]); changed=YES; }
        NSMutableArray *mergedAvatarKeys=[avatarKeys mutableCopy];
        for(NSString *k in ACAvatarKeysFromRow(hit))if(![mergedAvatarKeys containsObject:k]){ [mergedAvatarKeys addObject:k]; changed=YES; }
        if(mergedAvatarKeys.count)row[@"avatarKeys"]=mergedAvatarKeys;
        for(NSString *sk in @[@"memberState",@"guardianState"]){
            NSString *cur=ACStr(row[sk]).length?ACStr(row[sk]):@"unknown",*poolState=ACStr(hit[sk]).length?ACStr(hit[sk]):@"unknown";
            BOOL poolPos=[poolState isEqual:@"member"]||[poolState isEqual:@"guardian"];
            if(poolPos&&![cur isEqual:poolState]){ row[sk]=poolState; changed=YES; }
            else if([cur isEqual:@"unknown"]&&![poolState isEqual:@"unknown"]){ row[sk]=poolState; changed=YES; }
        }
        for(NSString *rk in @[@"memberLevel",@"memberExpire",@"memberStart",@"memberTypeText",@"memberAnnual",
                              @"guardianLevel",@"guardianLevelSource",@"guardianExpire",@"guardianStart",@"guardianDays",@"guardianTotalDays",@"guardianBadgeURL",@"guardianBadgeSource",@"memberBadgeURL"]){
            if([rk isEqual:@"guardianLevel"]&&![ACStr(hit[@"guardianLevelSource"]) length])continue;
            if(([rk isEqual:@"guardianBadgeURL"]||[rk isEqual:@"guardianBadgeSource"])&&![ACStr(hit[@"guardianLevelSource"]) length]
               &&![ACStr(hit[@"guardianBadgeSource"]) isEqual:@"接口图"])continue;
            if(hit[rk]&&!row[rk]){ row[rk]=hit[rk]; changed=YES; }
        }
        if(!hitFromCache&&[hit[@"roomAdmin"] boolValue]&&![row[@"roomAdmin"] boolValue]){
            row[@"roomAdmin"]=@YES; row[@"admin"]=@YES; row[@"adminText"]=@"直播间房管";
            row[@"roomAdminEvidence"]=ACStr(hit[@"roomAdminEvidence"]).length?ACStr(hit[@"roomAdminEvidence"]):@"真名池房管行";
            row[@"adminEvidence"]=row[@"roomAdminEvidence"]; changed=YES; }
        BOOL adminCacheOK=self.anchorUID.length&&[ACStr(hit[@"adminAnchorUID"]) isEqual:self.anchorUID];
        if(adminCacheOK&&[hit[@"admin"] boolValue]&&![row[@"admin"] boolValue]){
            row[@"admin"]=@YES; row[@"adminText"]=ACStr(hit[@"adminText"]); row[@"adminEvidence"]=ACStr(hit[@"adminEvidence"]); changed=YES;
            if(hitFromCache)self.cacheAdminApplied++; }
        if(adminCacheOK&&[hit[@"roomAdmin"] boolValue]&&![row[@"roomAdmin"] boolValue]){
            row[@"roomAdmin"]=@YES; row[@"roomAdminEvidence"]=ACStr(hit[@"roomAdminEvidence"]);
            row[@"admin"]=@YES; row[@"adminText"]=@"直播间房管"; changed=YES; }
        for(NSString *rk in @[@"userRole",@"isInRoomKnown",@"carMgmt",@"carMgmtKnown"])
            if(hit[rk]&&!row[rk]){ row[rk]=hit[rk]; changed=YES; }
        if([hit[@"isInRoom"] boolValue]&&![row[@"isInRoom"] boolValue]){ row[@"isInRoom"]=@YES; row[@"isInRoomKnown"]=@YES; changed=YES; }
        if(hit[@"clubBadgeURL"]&&!row[@"clubBadgeURL"]){
            for(NSString *rk in @[@"clubBadgeURL",@"clubBadgeURI",@"clubBadgeSource",@"clubBadgeVariant",@"clubColorState",@"clubRedBasis"])
                if(hit[rk])row[rk]=hit[rk];
            if([hit[@"clubRed"] boolValue])row[@"clubRed"]=@YES;
            changed=YES;
        }else if([hit[@"clubRed"] boolValue]&&![row[@"clubRed"] boolValue]){
            row[@"clubRed"]=@YES; row[@"clubColorState"]=@"red";
            if(ACStr(hit[@"clubRedBasis"]).length)row[@"clubRedBasis"]=hit[@"clubRedBasis"];
            changed=YES;
        }
        if([hit[@"intimacyKnown"] boolValue]&&![row[@"intimacyKnown"] boolValue]){
            for(NSString *rk in @[@"intimacy",@"intimacyToday",@"intimacyTemp",@"intimacyNext",@"intimacyKnown"])
                if(hit[rk])row[rk]=hit[rk];
            changed=YES;
        }
        if(!changed)continue;
        if(hitFromCache&&nameChanged)self.cacheNameApplied++;
        if([row[@"memberState"] isEqual:@"member"])row[@"member"]=@YES;
        if([row[@"guardianState"] isEqual:@"guardian"])row[@"guardian"]=@YES;
        row[@"profileState"]=@"CACHE_MATCHED";
        self.members[i]=row; anyChanged=YES; if(nameChanged)matched++;
        NSMutableDictionary *cacheHit=[@{@"name":ACStr(hit[@"name"]),@"handle":ACStr(hit[@"handle"]),
            @"level":ACNum(m[@"level"])?:@0,@"uid":ACStr(row[@"uid"]),@"secUID":ACStr(row[@"secUID"]),
            @"openID":ACStr(row[@"openID"]),@"avatarKeys":mergedAvatarKeys} mutableCopy];
        for(NSString *rk in @[@"memberState",@"memberLevel",@"memberExpire",@"guardianState",@"guardianExpire",@"admin",@"adminText",@"adminEvidence",@"roomAdmin",@"roomAdminEvidence"])
            if(hit[rk])cacheHit[rk]=hit[rk];
        if([hit[@"roomAdmin"] boolValue]&&self.anchorUID.length)cacheHit[@"adminAnchorUID"]=self.anchorUID;
        for(NSString *avKey in mergedAvatarKeys){
            [[self bfCacheDict] setObject:cacheHit forKey:[@"av:" stringByAppendingString:avKey]];
            if([m[@"level"] integerValue]>0)
                [[self bfCacheDict] setObject:cacheHit forKey:[NSString stringWithFormat:@"av:%@|%ld",avKey,(long)[m[@"level"] integerValue]]];
        }
        [changedRows addObject:[NSIndexPath indexPathForRow:i inSection:0]];
    }@catch(__unused NSException *e){} }
    if(changedRows.count){
        NSArray *changedCopy=[changedRows copy];
        dispatch_async(dispatch_get_main_queue(),^{
            NSSet *vis=[NSSet setWithArray:[self.tableView indexPathsForVisibleRows]?:@[]];
            NSMutableArray *visChanged=[NSMutableArray new];
            for(NSIndexPath *ip in changedCopy)if([vis containsObject:ip]&&ip.row<self.displayedCount)[visChanged addObject:ip];
            if(visChanged.count)@try{ [self.tableView reloadRowsAtIndexPaths:visChanged withRowAnimation:UITableViewRowAnimationNone]; }@catch(__unused NSException *e){}
        });
    }
    self.mergeMs=[mgT0 timeIntervalSinceNow]*-1000; [self acNoteMainBlock:self.mergeMs where:@"applyRealPool"];
    if(fromIndex>0){ // 分页增量：跳过全量未匹配分类扫描与bfCache落盘（暂停/收尾全量调用时做），不阻塞翻页
        if(anyChanged){ self.mergeMatched+=matched;
            if(matched>0)[self.diag addObject:[NSString stringWithFormat:@"真名合并: 来源%@ 匹配%ld 位",source,(long)matched]]; }
        return matched;
    }
    // 未匹配分类：无头像键 / 头像不在缓存池 / 头像歧义 / 有身份无命中 / 无身份
    NSInteger masked=0,noAvatar=0,avatarMiss=0,ambiguous=0,identityMiss=0,noIdentity=0;
    for(NSDictionary *m in [self.members copy]){
        if(![m isKindOfClass:NSDictionary.class])continue;
        if(!ACMaskedValue(ACStr(m[@"name"]))&&ACValidHandle(ACStr(m[@"handle"])))continue;
        masked++;
        NSArray *keys=ACAvatarKeysFromRow(m);
        BOOL hasIdentity=ACNumericUID(ACStr(m[@"uid"]))||ACValidSecUID(ACStr(m[@"secUID"]))||ACNumericUID(ACStr(m[@"openID"]));
        if(!keys.count)noAvatar++;
        else{
            BOOL amb=NO,known=NO;
            for(NSString *k in keys){
                NSString *full=[@"av:" stringByAppendingString:k];
                if([self.historicalAmbiguous containsObject:full])amb=YES;
                if(self.historicalIndex[full]||self.poolIndex[full])known=YES;
            }
            if(amb&&!known)ambiguous++;
            else if(!known)avatarMiss++;
            else if(hasIdentity)identityMiss++;
            else avatarMiss++;
        }
        if(!hasIdentity)noIdentity++;
    }
    self.cacheDiagSummary=[NSString stringWithFormat:@"真名未匹配分类: 脱敏/缺号%ld 无头像键%ld 头像不在缓存池%ld 头像歧义%ld 有身份无命中%ld 无有效UID/sec%ld（无身份键不编造）",
        (long)masked,(long)noAvatar,(long)avatarMiss,(long)ambiguous,(long)identityMiss,(long)noIdentity];
    if(anyChanged){
        self.mergeMatched+=matched;
        { NSDictionary *snap=[ACSanitizeCache([self bfCacheDict]) copy]; NSString *bp=[self bfCachePath];
          dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ [snap writeToFile:bp atomically:YES]; }); }
        if(matched>0)[self.diag addObject:[NSString stringWithFormat:@"真名合并: 来源%@ 匹配%ld 位",source,(long)matched]];
        [self noteClubColorFromMembers:self.members];
    }
    return matched;
}
- (BOOL)hasMaskedMembers{
    for(NSDictionary *m in [self.members copy])
        if([m isKindOfClass:NSDictionary.class]&&(ACMaskedValue(ACStr(m[@"name"]))||!ACValidHandle(ACStr(m[@"handle"]))))return YES;
    return NO;
}

// 真名池扩容（串行限速间隔1.2s，遇10001只跳过该变体、等5s继续试剩余变体）：没点亮探针最优先（status=2 已证直出没点亮真名，status/t4变体先探后紧跟 status=2 深分页 offset 100..1900 必跑，避开后面请求堆积触发限流；深跳16000/20000/30000/50000 全限流无用已删省请求），其次 t0 跳页探没点亮（offset
// 3000/5000/8000/12000，深处可能混入没点亮真名）；其次 t4（没点亮）/t3 首屏探，
// 任一 type 未打码≥50% 就分页入池（t3/t4 每 type 最多 5 页/入池 500 行）；再 t0 深分页 offset 100..1900；
// 参数变体删减后置（小 count/aid1128/t2/t5/s3/s4 已证无用或 502，删掉省请求防限流）；每步入池后立即套池。
// 扩容完再走守护/排行源，避免两条链并发加重风控。
- (void)crossMatchLibrary{ // 主播库交叉：条目含 uid/secUID 真名，按分级主键入池，零请求；无身份时头像键入池
    if(!self.realPool)self.realPool=[NSMutableDictionary new];
    @try{
        NSString *account=DyyinCurrentAccountID()?:@"";
        NSArray *entries=DyyinFansLibraryEntries(account);
        NSMutableDictionary *stats=[NSMutableDictionary new];
        for(NSDictionary *e in entries){
            NSString *name=ACStr(e[@"name"]),*handle=ACStr(e[@"handle"]);
            if(!name.length||ACMaskedValue(name))continue;
            NSString *uid=ACStr(e[@"uid"]),*sec=ACStr(e[@"secUID"]);
            NSDictionary *identity=@{@"uid":ACNumericUID(uid)?uid:@"",@"sec_uid":ACValidSecUID(sec)?sec:@"",
                @"identity_verified":@(ACNumericUID(uid)||ACValidSecUID(sec)),@"identity_source":@"library"};
            NSDictionary *profile=@{@"nickname":name,@"display_id":ACValidHandle(handle)?handle:@"",
                @"avatar":ACStr(e[@"avatarURL"]),@"avatarKey":ACAvatarKey(ACStr(e[@"avatarURL"])),
                @"avatarKeys":ACAvatarKey(ACStr(e[@"avatarURL"])).length?@[ACAvatarKey(ACStr(e[@"avatarURL"]))]:@[],
                @"profile_source":@"library",@"profile_verified":identity[@"identity_verified"],@"masked_status":@"clear"};
            [self ingestCandidate:@{@"name":name,@"handle":handle,@"level":@0,@"avatarKey":profile[@"avatarKey"],
                @"uid":identity[@"uid"],@"secUID":identity[@"sec_uid"],@"identity":identity,@"profile":profile}
                type:nil stats:stats];
        }
        NSInteger added=[stats[@"insert"] integerValue];
        NSInteger matched=[self applyRealPool:@"主播库/星牌缓存分级交叉"];
        [self.diag addObject:[NSString stringWithFormat:@"主播库交叉: 条目%lu 入池%ld 重复%ld 拒绝%ld 匹配%ld 池%lu行",
            (unsigned long)entries.count,(long)added,(long)[stats[@"duplicate"] integerValue],
            (long)[stats[@"reject"] integerValue],(long)matched,(unsigned long)self.realPool.count]];
    }@catch(NSException *e){
        [self.diag addObject:[NSString stringWithFormat:@"主播库交叉: 异常 %@",e.name?:@""]];
    }
}
- (NSString *)typePoolSummary{
    return [NSString stringWithFormat:@"真名池 t0入池%ld t3入池%ld t4入池%ld",
        (long)[self.typePoolAdded[@"0"] integerValue],(long)[self.typePoolAdded[@"3"] integerValue],(long)[self.typePoolAdded[@"4"] integerValue]];
}
// 新原理探针行解析（audience/list）：兼容多种字段形状，
// data.members[]/member_list/club_user_list/audience_list/list/users/ranks，行内 user/user_info/member_info 或行即用户；
// club_grade/light_status 在行级或 club 字典。只入未打码真名行，拿不到记诊断不崩溃。
- (NSDictionary *)ingestProbeBody:(id)body label:(NSString *)label{
    NSMutableDictionary *st=[NSMutableDictionary new];
    id data=[body isKindOfClass:NSDictionary.class]?body[@"data"]:nil;
    NSArray *list=nil;
    if([data isKindOfClass:NSDictionary.class])
        for(NSString *k in @[@"members",@"member_list",@"club_user_list",@"audience_list",@"audience",@"list",@"users",@"user_list",@"ranks",@"rank_list",@"ranklist",@"contribution_list",@"contribution_rank_list",@"audience_rank_list",@"followers",@"followings",@"follower_list",@"following_list",@"guard_list",@"data"])
            if([data[k] isKindOfClass:NSArray.class]){ list=data[k]; break; }
    if(!list&&[body isKindOfClass:NSDictionary.class])
        for(NSString *k in @[@"members",@"member_list",@"list",@"users"])
            if([body[k] isKindOfClass:NSArray.class]){ list=body[k]; break; }
    if(!list){ // 形状不认识：全树深挖兜底，行数记提取行数由诊断定性
        NSArray *real=[self extractRealRows:body];
        NSInteger added=[self ingestRealRows:real],ra=0;
        for(NSDictionary *r in real)if([r[@"roomAdmin"] boolValue])ra++;
        st[@"rows"]=@(real.count); st[@"un"]=@(real.count); st[@"added"]=@(added); st[@"roomAdmins"]=@(ra); return st;
    }
    NSInteger rows=0,un=0,added=0,roomAdmins=0;
    BOOL adminList=[label containsString:@"房管名单"]; // ranklist/audience 行不整表标房管，只认行内明确证据
    NSMutableDictionary *stats=[NSMutableDictionary new];
    for(id row in [list copy]){@try{
        if(![row isKindOfClass:NSDictionary.class])continue;
        rows++;
        NSDictionary *user=ACExtractUserInfo(row);
        if(!user)continue;
        NSDictionary *club=ACExtractClubInfo(row);
        NSString *name=ACNameFromUser(user);
        if(name.length&&!ACMaskedValue(name))un++;
        NSDictionary *identity=ACExtractIdentity(user);
        if(self.anchorUID.length&&[identity[@"uid"] isEqual:self.anchorUID])continue;
        NSNumber *level=ACNum(ACFirst(row,@[@"club_grade",@"grade",@"fansclub_level",@"level"]))
            ?:ACNum(ACFirst(club,@[@"level",@"club_grade",@"grade",@"fansclub_level",@"medal_level"]));
        NSMutableDictionary *profile=[ACExtractPublicProfile(user,club) mutableCopy];
        profile[@"profile_source"]=label?:@"probe";
        profile[@"profile_verified"]=identity[@"identity_verified"]?:@NO;
        NSMutableDictionary *cand=[@{@"name":profile[@"nickname"]?:@"",@"handle":profile[@"display_id"]?:@"",
            @"level":level?:@0,@"avatar":profile[@"avatar"]?:@"",@"avatarKey":profile[@"avatarKey"]?:@"",
            @"avatarKeys":profile[@"avatarKeys"]?:@[],
            @"uid":identity[@"uid"]?:@"",@"secUID":identity[@"sec_uid"]?:@"",@"openID":identity[@"user_open_id"]?:@"",
            @"identity":identity,@"profile":profile,
            @"memberRecord":@{@"club_level":level?:@0,
                @"club_status":ACNum(ACFirst(row,@[@"light_status",@"is_light",@"status"]))?:ACNum(ACFirst(club,@[@"status",@"light_status"]))?:@0,
                @"source_type":label?:@""}} mutableCopy];
        [cand addEntriesFromDictionary:ACRelationEvidence(row)];
        NSDictionary *adminInfo=ACAdminInfo(row,user,club);
        cand[@"admin"]=adminInfo[@"admin"]; cand[@"adminText"]=adminInfo[@"adminText"]; cand[@"adminEvidence"]=adminInfo[@"adminEvidence"];
        ACMergeRoomAdminInto(cand,row);
        ACApplyRoleInfo(cand,row,user);
        if(adminList&&![cand[@"roomAdmin"] boolValue]){
            cand[@"roomAdmin"]=@YES; cand[@"roomAdminEvidence"]=[NSString stringWithFormat:@"%@名单行",label?:@"房管接口"];
            cand[@"admin"]=@YES; cand[@"adminText"]=@"直播间房管";
        }
        if([cand[@"roomAdmin"] boolValue])roomAdmins++;
        added+=[self ingestCandidate:cand type:nil stats:stats];
    }@catch(__unused NSException *e){} }
    [self saveSeparateCaches];
    st[@"rows"]=@(rows); st[@"un"]=@(un); st[@"added"]=@(added); st[@"roomAdmins"]=@(roomAdmins);
    return st;
}
// profile/other 补全：池/名册有有效 sec_uid 的打码/缺号行限量补 unique_id/nickname，
// 并发1、间隔1.5秒、每轮最多8个；多容器深层解包（限深4），返回 sec_uid 须与请求
// 精确相等才采用（缺失/不一致都丢弃防串号）；诊断统计。
- (void)profileOtherBackfillWithCompletion:(void (^)(void))done{
    NSInteger gen=self.queryGen;
    if(DyyinFansWebRiskReasonV102()){
        [self.diag addObject:@"profile/other补全: 风控/验证码冷却，跳过，不连撞"];
        if(done)done();
        return;
    }
    if(!self.profileTried)self.profileTried=[NSMutableSet new];
    NSMutableArray *secs=[NSMutableArray new];
    for(NSDictionary *m in [self.members copy]){
        if(![m isKindOfClass:NSDictionary.class])continue;
        NSString *sec=ACStr(m[@"secUID"]);
        if(ACValidSecUID(sec)&&(ACMaskedValue(ACStr(m[@"name"]))||!ACValidHandle(ACStr(m[@"handle"])))
           &&![self.profileTried containsObject:sec]&&![secs containsObject:sec])[secs addObject:sec];
    }
    for(NSDictionary *m in [self.realPool.allValues copy]){
        if(![m isKindOfClass:NSDictionary.class])continue;
        NSString *sec=ACStr(m[@"secUID"]);
        if(ACValidSecUID(sec)&&!ACValidHandle(ACStr(m[@"handle"]))
           &&![self.profileTried containsObject:sec]&&![secs containsObject:sec])[secs addObject:sec];
    }
    if(secs.count>8)[secs removeObjectsInRange:NSMakeRange(8,secs.count-8)]; // 单轮上限8，串行
    if(!secs.count){
        [self.diag addObject:@"profile/other补全: 候选0（无有效sec_uid的打码行，不请求）"];
        if(done)done();
        return;
    }
    for(NSString *sec in secs)[self.profileTried addObject:sec];
    __weak typeof(self) weak=self;
    __block NSInteger idx=0,ok=0,fail=0,mismatch=0,matched=0;
    NSMutableArray *holder=[NSMutableArray new];
    void (^step)(void)=^{
        if(idx>=(NSInteger)secs.count||DyyinFansWebRiskReasonV102()){
            [weak.diag addObject:[NSString stringWithFormat:@"profile/other补全: 候选%lu 请求%ld 成功%ld 串号丢弃%ld 失败%ld 匹配%ld%@",
                (unsigned long)secs.count,(long)weak.profileRequestCount,(long)ok,(long)mismatch,(long)fail,(long)matched,
                DyyinFansWebRiskReasonV102()?@"（风控停机提前停）":@""]];
            [weak updateLoadStatus];
            [holder removeAllObjects];
            if(done)done();
            return;
        }
        NSString *sec=secs[idx++];
        if(!weak.webClients)weak.webClients=[NSMutableSet new];
        DyyinFansWebClientV103 *client=[DyyinFansWebClientV103 new];
        client.priority=DyyinFansWebPriorityLowV102; client.queueLabel=@"profile/other补全";
        [weak.webClients addObject:client];
        weak.profileRequestCount++;
        [client get:@"profile" params:@{@"sec_user_id":sec,@"publish_video_strategy_type":@"2"}
            completion:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                [weak.webClients removeObject:client];
                if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                [weak noteExternalStatus:body error:error];
                @try{
                    // 多容器解包：user/data.user/data.profile/result.user 等限深4下钻。
                    NSDictionary *u=ACDeepUserInfo(body,0);
                    NSString *rSec=u?ACStr(ACFirst(u,@[@"sec_uid",@"sec_user_id",@"secUID",@"secUid"])):@"";
                    if(u&&![rSec isEqual:sec])mismatch++; // sec 精确对号：缺失/不一致都丢弃防串号
                    else if(u){
                        NSString *name=ACNameFromUser(u),*handle=ACHandleFromUser(u);
                        if((name.length&&!ACMaskedValue(name))||ACValidHandle(handle)){
                            ok++;
                            NSDictionary *identity=@{@"uid":ACNumericUID(ACStr(ACFirst(u,@[@"uid",@"id_str",@"id"])))?ACStr(ACFirst(u,@[@"uid",@"id_str",@"id"])):@"",
                                @"sec_uid":sec,@"identity_verified":@YES,@"identity_source":@"profile/other"};
                            NSMutableDictionary *profile=[ACExtractPublicProfile(u,@{}) mutableCopy];
                            profile[@"profile_source"]=@"profile/other"; profile[@"profile_verified"]=@YES;
                            NSMutableDictionary *stats=[NSMutableDictionary new];
                            [weak ingestCandidate:@{@"name":profile[@"nickname"]?:@"",@"handle":profile[@"display_id"]?:@"",
                                @"level":@0,@"avatar":profile[@"avatar"]?:@"",@"avatarKey":profile[@"avatarKey"]?:@"",
                                @"avatarKeys":profile[@"avatarKeys"]?:@[],
                                @"uid":identity[@"uid"],@"secUID":sec,@"identity":identity,@"profile":profile}
                                type:nil stats:stats];
                            matched+=[weak applyRealPool:@"profile/other补全"];
                        }else fail++;
                    }else fail++;
                }@catch(__unused NSException *e){ fail++; }
                // 并发1、间隔1.5秒：上一请求回来后等1.5秒再发下一条，不连撞。
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                    ((void (^)(void))holder.firstObject)();
                });
            });
        }];
    };
    [holder addObject:[step copy]];
    step();
}
// 搜索回填止损（1.0.4）：旧版候选30、每候选最多7路、请求61次、命中0。
// 现按前缀分组、弱前缀不搜、每组只搜1次、单轮总上限12、连续5组0命中早停、
// 连续3次提取0行早停、风控/限流立即停；不搜 offset50/100、不拼团名/主播名、
// 不切 native 搜索（真机提取0行）。只认头像键集合交集防串人。
static BOOL ACSearchPrefixMeaningful(NSString *prefix){
    NSString *t=[prefix stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(t.length<2)return NO;
    NSInteger cjk=0,alnum=0;
    for(NSUInteger i=0;i<t.length;i++){
        unichar c=[t characterAtIndex:i];
        if(c>=0x4E00&&c<=0x9FFF)cjk++;
        else if((c>='0'&&c<='9')||(c>='A'&&c<='Z')||(c>='a'&&c<='z'))alnum++;
    }
    if(cjk>=2)return YES;
    if(alnum>=3)return YES;
    return cjk>=1&&alnum>=1&&t.length>=3;
}
- (void)searchUserBackfillWithCompletion:(void (^)(void))done{
    NSInteger gen=self.queryGen;
    if(DyyinFansWebRiskReasonV102()){
        self.searchStopReason=@"风控/验证码冷却跳过";
        [self.diag addObject:@"搜索回填: 风控/验证码冷却，跳过（不切native连撞）"];
        if(done)done();
        return;
    }
    if(!self.searchTried)self.searchTried=[NSMutableSet new];
    NSMutableDictionary *groups=[NSMutableDictionary new];
    NSMutableArray *order=[NSMutableArray new];
    NSInteger weakSkipped=0;
    for(NSDictionary *m in [self.members copy]){
        if(![m isKindOfClass:NSDictionary.class])continue;
        if(!ACMaskedValue(ACStr(m[@"name"]))&&ACValidHandle(ACStr(m[@"handle"])))continue;
        NSArray *avatarKeys=ACAvatarKeysFromRow(m);
        if(!avatarKeys.count)continue;
        NSString *name=ACStr(m[@"name"]);
        NSString *prefix=name;
        // 打码符号扩充后前缀同样在首个打码标记处截断（星号/×/圆点/省略号/xxxx）。
        NSRange star=[name rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"*＊×✕✖•●○…"]];
        NSRange xxxx=[name.lowercaseString rangeOfString:@"xxxx"];
        if(xxxx.location!=NSNotFound&&(star.location==NSNotFound||xxxx.location<star.location))star=xxxx;
        if(star.location!=NSNotFound)prefix=[name substringToIndex:star.location];
        prefix=[prefix stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(!prefix.length&&name.length&&!ACMaskedValue(name))prefix=name;
        if(!ACSearchPrefixMeaningful(prefix)){ weakSkipped++; continue; }
        if([self.searchTried containsObject:prefix])continue;
        NSMutableDictionary *group=groups[prefix];
        if(!group){
            if(order.count>=12)continue;
            group=[@{@"keyword":prefix,@"avatarKeys":[NSMutableSet new]} mutableCopy];
            groups[prefix]=group;
            [order addObject:group];
        }
        [group[@"avatarKeys"] addObjectsFromArray:avatarKeys];
    }
    if(!order.count){
        [self.diag addObject:[NSString stringWithFormat:@"搜索回填: 候选组0（弱前缀跳过%ld，不请求）",(long)weakSkipped]];
        if(done)done();
        return;
    }
    [self.diag addObject:[NSString stringWithFormat:@"搜索回填: 前缀组%lu 弱前缀跳过%ld 单轮上限12 每组1次",
        (unsigned long)order.count,(long)weakSkipped]];
    __weak typeof(self) weak=self;
    __block NSInteger idx=0,hit=0,matched=0,zeroHitStreak=0,zeroExtractStreak=0;
    NSMutableArray *holder=[NSMutableArray new];
    void (^finish)(NSString *)=^(NSString *reason){
        weak.searchStopReason=reason?:@"";
        [weak.diag addObject:[NSString stringWithFormat:@"搜索回填汇总: 前缀组%lu 请求%ld 头像命中%ld 匹配%ld%@",
            (unsigned long)order.count,(long)weak.searchRequestCount,(long)hit,(long)matched,
            reason.length?[NSString stringWithFormat:@"（%@）",reason]:@""]];
        [weak acReloadMembers]; [weak updateLoadStatus];
        [holder removeAllObjects];
        if(done)done();
    };
    void (^step)(void)=^{
        if(idx>=(NSInteger)order.count){ finish(@""); return; }
        if(weak.searchRequestCount>=12){ finish(@"单轮请求上限12"); return; }
        if(zeroHitStreak>=5){ finish(@"连续5组0命中早停"); return; }
        if(zeroExtractStreak>=3){ finish(@"连续3次提取0行早停"); return; }
        if(DyyinFansWebRiskReasonV102()){ finish(@"风控/验证码停机"); return; }
        NSDictionary *group=order[idx++];
        NSString *prefix=group[@"keyword"];
        [weak.searchTried addObject:prefix];
        if(!weak.webClients)weak.webClients=[NSMutableSet new];
        DyyinFansWebClientV103 *client=[DyyinFansWebClientV103 new];
        client.priority=DyyinFansWebPriorityHighV102; client.queueLabel=@"搜索回填（限量）";
        [weak.webClients addObject:client];
        weak.searchRequestCount++;
        NSDictionary *params=@{@"keyword":prefix,
            @"search_id":[[NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""] lowercaseString],
            @"search_channel":@"aweme_user",@"search_type":@"1",@"offset":@"0",@"count":@"50",
            @"sort_type":@"0",@"publish_time":@"0",@"search_source":@"normal_search",
            @"query_correct_type":@"1",@"is_filter_search":@"0",@"pc_search_type":@"1",
            @"from_group_id":@"",@"need_filter_settings":@"1",@"list_type":@"single"};
        [client get:@"search" params:params completion:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                [weak.webClients removeObject:client];
                if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                [weak noteExternalStatus:body error:error];
                NSString *st=[weak statusOf:body error:error];
                NSArray *all=(!error&&body)?[weak extractRealRows:body]:@[];
                NSMutableArray *rows=[NSMutableArray new];
                NSSet *wanted=group[@"avatarKeys"];
                for(NSDictionary *r in all){
                    for(NSString *k in ACAvatarKeysFromRow(r))
                        if([wanted containsObject:k]){ [rows addObject:r]; break; }
                }
                [weak.diag addObject:[NSString stringWithFormat:@"搜索回填: 前缀%@ 状态%@ 提取%lu行 头像命中%lu",
                    prefix,st,(unsigned long)all.count,(unsigned long)rows.count]];
                if(rows.count){
                    hit++; zeroHitStreak=0; zeroExtractStreak=0;
                    [weak ingestRealRows:rows];
                    NSInteger m=[weak applyRealPool:@"搜索回填"];
                    [weak applyRoomAdminIDs];
                    matched+=m;
                    if(m>0){ [weak acReloadMembers]; [weak updateLoadStatus]; }
                }else{
                    zeroHitStreak++;
                    if(all.count==0)zeroExtractStreak++; else zeroExtractStreak=0;
                }
                if([weak isRiskStatus:st]||DyyinFansWebRiskReasonV102()){
                    finish(@"风控/限流立即停");
                    return;
                }
                ((void (^)(void))holder.firstObject)();
            });
        }];
    };
    [holder addObject:[step copy]];
    step();
}
// 风控恢复只提示手动继续，不自动重试 t0/进房/搜索（旧版恢复后连发3链易再触发验证码）。
- (void)scheduleAdminVariantRetry:(NSInteger)gen{
    [self.diag addObject:@"直播间房管: 进房变体已移出自动链，风控后不自动重试"];
}
- (void)scheduleRiskRecovery:(NSInteger)gen{
    if(self.riskRecoveryScheduled)return;
    NSTimeInterval until=DyyinFansWebRiskUntilV102();
    if(until<=0)return;
    self.riskRecoveryScheduled=YES;
    NSTimeInterval wait=MAX(until-NSDate.date.timeIntervalSince1970,1)+2;
    [self.diag addObject:[NSString stringWithFormat:@"web风控停机: 已停自动请求，约%.0fs后只提示手动继续（不自动重试t0/进房/搜索）",wait]];
    __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(!weak||[weak staleGen:gen])return;
        weak.riskRecoveryScheduled=NO;
        if(DyyinFansWebRiskReasonV102()){ [weak scheduleRiskRecovery:gen]; return; }
        [weak.diag addObject:@"web风控冷却结束: 等待用户点状态行手动继续，不自动连撞"];
        weak.statusLabel.text=[NSString stringWithFormat:@"风控冷却结束，已加载 %lu 位，点这里继续拉取", (unsigned long)weak.members.count];
        [weak updateLoadStatus];
    });
}
- (void)maybeStartBackfillChain{
    if(self.backfillChainStarted||!self.members.count||![self hasMaskedMembers])return;
    if(self.loading||(self.hasMore&&!self.pausedByLimit&&!self.awaitingPageRetry))return;
    if(DyyinFansWebRiskReasonV102()){
        [self.diag addObject:@"真名回填链: 风控/验证码冷却，暂不启动自动回填请求"];
        return;
    }
    self.backfillChainStarted=YES;
    [self expandRealPoolThenFetch];
}
- (void)expandRealPoolThenFetch{
    if(self.poolExpandTried||!self.members.count){
        __weak typeof(self) weak=self;
        [self profileOtherBackfillWithCompletion:^{
            [weak searchUserBackfillWithCompletion:^{
                [weak fetchRealNameSourcesWithCompletion:nil];
            }];
        }];
        return;
    }
    self.poolExpandTried=YES;
    [self crossMatchLibrary]; // 零请求：主播库+历史缓存索引先套
    [self applyRealPool:@"扩容前缓存套用"];
    NSInteger gen=self.queryGen;
    __weak typeof(self) weak=self;
    void (^finishChain)(void)=^{
        [weak applyRoomAdminIDs];
        NSInteger finalMatched=[weak applyRealPool:@"扩容结束套池"];
        [weak applyRoomAdminIDs];
        [weak acReloadMembers];
        [weak updateLoadStatus];
        [weak.diag addObject:[NSString stringWithFormat:@"真名池扩容: 请求%ld 结束套池匹配%ld 位，真名池 %lu 行，累计匹配 %ld 位，%@；%@",
            (long)weak.expandRequestCount,(long)finalMatched,(unsigned long)weak.realPool.count,
            (long)weak.mergeMatched,[weak typePoolSummary],weak.cacheDiagSummary?:@""]];
        [weak profileOtherBackfillWithCompletion:^{
            if([weak staleGen:gen])return;
            [weak searchUserBackfillWithCompletion:^{
                if([weak staleGen:gen])return;
                [weak fetchRealNameSourcesWithCompletion:nil];
            }];
        }];
    };
    // 只有 t0 首屏已证未打码才分页入池，最多4页；t0 全打码/限流时
    // status/t3/t4/变体/深分页全部跳过（Prince.B.H 已证全打码+10001）。
    if(!self.t0Unmasked||![self hasMaskedMembers]||DyyinFansWebRiskReasonV102()){
        [self.diag addObject:[NSString stringWithFormat:@"真名池扩容: 跳过变体/深分页（t0%@，请求0；旧链约144步已砍）",
            self.t0Unmasked?@"未打码但无脱敏成员":(DyyinFansWebRiskReasonV102()?@"风控冷却":@"全打码/限流")]];
        finishChain();
        return;
    }
    __block NSInteger pageIndex=0;
    NSMutableArray *holder=[NSMutableArray new];
    void (^step)(void)=^{
        if(pageIndex>=4||![weak hasMaskedMembers]||DyyinFansWebRiskReasonV102()){
            [holder removeAllObjects];
            finishChain();
            return;
        }
        NSInteger offset=100+pageIndex*100;
        pageIndex++;
        weak.expandRequestCount++;
        [weak webGet:@"/webcast/fansclub/club_user_list/"
            params:@{@"type":@"0",@"source":@"1",@"offset":@(offset),@"count":@100}
            channel:@"web" priority:DyyinFansWebPriorityHighV102
            label:[NSString stringWithFormat:@"web t0 分页%ld",(long)offset] reply:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                [weak noteExternalStatus:body error:error];
                NSDictionary *sc=[weak maskScore:body];
                NSInteger rows=[sc[@"rows"] integerValue],un=[sc[@"unName"] integerValue];
                NSInteger added=[[weak ingestClubBody:body type:@"0"
                    label:[NSString stringWithFormat:@"web t0 分页%ld",(long)offset]][@"counted"] integerValue];
                if(added>0){ if(!weak.typePoolAdded)weak.typePoolAdded=[NSMutableDictionary new];
                    weak.typePoolAdded[@"0"]=@([weak.typePoolAdded[@"0"] integerValue]+added); }
                NSInteger matched=added>0?[weak applyRealPool:@"t0分页入池"]:0;
                [weak applyRoomAdminIDs];
                NSString *st=[weak statusOf:body error:error];
                [weak.diag addObject:[NSString stringWithFormat:@"真名池扩容: web t0 分页%ld %@/%ld 未打码%ld 入池%ld 匹配%ld",
                    (long)offset,st,(long)rows,(long)un,(long)added,(long)matched]];
                if([weak isRiskStatus:st]||rows==0||un==0){
                    [weak.diag addObject:@"真名池扩容: t0分页打码/限流/空页，立即停扩容，不重试"];
                    [holder removeAllObjects];
                    finishChain();
                    return;
                }
                ((void (^)(void))holder.firstObject)();
            });
        }];
    };
    [holder addObject:[step copy]];
    step();
}
// 深挖来源评估（1.0.4，请求量可控才接）:
// 接：room/admin/list native（真机通、房管身份）、homepage source=2 相关用户（1次）、
//     ranklist/audience rank_type=1（有room时贡献/观众真名，1次）。
// 不接自动链：follower/following（状态8登录冲突）、guard/star_guard（404/-1011重复）、
//     memberlist/summary/exclusive（native -1011）、paygrade/panel/info/user-me（无身份映射或err401）、
//     rank_type 2/3/4 与 contribution 重复榜、room/audience/list 与 audience榜重复。
// 上述不接项保留在手动接口检测或诊断说明，不在正常查询连撞。
- (void)fetchRealNameSourcesWithCompletion:(void (^)(void))done{
    if(self.deepSourcesTried){ if(done)done(); return; }
    if(!self.members.count||![self hasMaskedMembers]){ if(done)done(); return; }
    if(DyyinFansWebRiskReasonV102()){
        [self.diag addObject:@"深挖来源: 风控/验证码冷却，跳过全部自动深挖"];
        if(done)done();
        return;
    }
    self.deepSourcesTried=YES;
    NSInteger gen=self.queryGen;
    NSString *room=self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"]?self.anchorRoom:@"";
    NSMutableArray *sources=[NSMutableArray new];
    if(room.length){
        [sources addObject:@{@"label":@"房管名单 room/admin/list native",@"path":@"/webcast/room/admin/list/",
            @"channel":@"native",@"params":@{@"room_id":room}}];
    }
    [sources addObject:@{@"label":@"homepage相关用户 source=2",@"path":@"/webcast/fansclub/homepage/",
        @"channel":@"web",@"params":@{@"source":@"2"}}];
    if(room.length){
        NSMutableDictionary *rankParams=[@{@"room_id":room,@"count":@"200",@"offset":@"0",
            @"rank_type":@"1",@"source":@"1",@"req_from":@"2"} mutableCopy];
        if(self.anchorSecUID.length)rankParams[@"sec_anchor_id"]=self.anchorSecUID;
        if(self.anchorWebRID.length)rankParams[@"web_rid"]=self.anchorWebRID;
        [sources addObject:@{@"label":@"观众/贡献榜 ranklist/audience rank_type=1",
            @"path":@"/webcast/ranklist/audience/",@"channel":@"web",@"params":rankParams}];
    }
    [self.diag addObject:[NSString stringWithFormat:@"深挖来源: 限量试%lu个（房管native/homepage相关/观众榜各1次；follower/guard/memberlist等已证冲突或-1011不接自动链）",
        (unsigned long)sources.count]];
    __weak typeof(self) weak=self;
    __block NSInteger idx=0,tried=0,totalMatched=0;
    NSMutableArray *holder=[NSMutableArray new];
    void (^finish)(NSString *)=^(NSString *reason){
        weak.deepSourcesDone=YES;
        [weak.diag addObject:[NSString stringWithFormat:@"深挖来源汇总: 已试%ld个 匹配%ld位%@ 房管名单%lu个 池房管行%ld；%@",
            (long)tried,(long)totalMatched,reason.length?[NSString stringWithFormat:@"（%@）",reason]:@"",
            (unsigned long)(weak.roomAdminUIDs.count+weak.roomAdminOpenIDs.count),
            (long)[weak poolRoomAdminCount],weak.cacheDiagSummary?:@""]];
        [weak applyRoomAdminIDs]; [weak applyRealPool:@"深挖来源结束套池"]; [weak applyRoomAdminIDs];
        [weak acReloadMembers]; [weak updateLoadStatus];
        [holder removeAllObjects];
        if(done)done();
    };
    void (^step)(void)=^{
        if(idx>=(NSInteger)sources.count||![weak hasMaskedMembers]){ finish(@""); return; }
        if(DyyinFansWebRiskReasonV102()){ finish(@"风控停机提前停"); return; }
        NSDictionary *src=sources[idx++];
        tried++; weak.deepSourceCount=tried; weak.deepRequestCount=tried;
        [weak webGet:src[@"path"] params:src[@"params"] channel:src[@"channel"]
            priority:DyyinFansWebPriorityHighV102 label:src[@"label"] reply:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                [weak noteExternalStatus:body error:error];
                NSString *st=[weak statusOf:body error:error];
                NSDictionary *pst=[weak ingestProbeBody:body label:src[@"label"]];
                if(!weak.roomAdminUIDs)weak.roomAdminUIDs=[NSMutableSet new];
                if(!weak.roomAdminOpenIDs)weak.roomAdminOpenIDs=[NSMutableSet new];
                NSUInteger before=weak.roomAdminUIDs.count+weak.roomAdminOpenIDs.count;
                ACScanAdminIDLists(body,weak.roomAdminUIDs,weak.roomAdminOpenIDs,0);
                if(weak.roomAdminUIDs.count+weak.roomAdminOpenIDs.count>before)
                    [weak saveRoomAdminCacheWithEvidence:[NSString stringWithFormat:@"%@ admin名单",src[@"label"]]];
                NSInteger matched=[weak applyRealPool:src[@"label"]];
                [weak applyRoomAdminIDs];
                totalMatched+=matched; weak.deepSourceMatched=totalMatched;
                [weak.diag addObject:[NSString stringWithFormat:@"深挖来源: %@ 状态%@ 行%ld 未打码%ld 入池%ld 匹配%ld 房管证据%ld",
                    src[@"label"],st,(long)[pst[@"rows"] integerValue],(long)[pst[@"un"] integerValue],
                    (long)[pst[@"added"] integerValue],(long)matched,(long)[pst[@"roomAdmins"] integerValue]]];
                if(matched>0||[pst[@"roomAdmins"] integerValue]>0)[weak acReloadMembers];
                [weak updateLoadStatus];
                if([weak isRiskStatus:st]||DyyinFansWebRiskReasonV102()){
                    finish(@"风控/限流立即停，不切通道连撞");
                    return;
                }
                ((void (^)(void))holder.firstObject)();
            });
        }];
    };
    [holder addObject:[step copy]];
    step();
}
- (NSMutableArray *)extractFallback:(id)body{
    NSMutableArray *found=[NSMutableArray new];
    if(![body isKindOfClass:NSDictionary.class])return found;
    NSMutableSet *seen=[NSMutableSet new];
    for(NSDictionary *m in self.members)if([m[@"key"] length])[seen addObject:m[@"key"]];
    ACCollectAllowNoLevel=YES;
    ACCollect(body[@"data"]?:body,found,seen,0,@"fb");
    ACCollectAllowNoLevel=NO;
    // 过滤主播本人伪行
    NSMutableArray *rows=[NSMutableArray new];
    for(NSDictionary *m in found){
        if(self.anchorUID.length&&[m[@"uid"] isEqual:self.anchorUID])continue;
        if(self.anchorName.length&&[m[@"name"] isEqual:self.anchorName]&&![m[@"level"] integerValue])continue;
        [rows addObject:m];
    }
    return rows;
}
- (void)fallbackFailed{
    [self setQuerying:NO];
    self.hasMore=NO; self.awaitingRetry=YES;
    self.statusLabel.text=[self clubFailureText];
    [self.diag addObject:[NSString stringWithFormat:@"备用数据源全部无数据，结论: %@",[self clubFailureText]]];
}
- (void)tryParamVariantsThenFallback{
    // 1.0.4：成员双通道已各试一次，不再 sec变体+4个guard接口连撞（已证404/-1011）。
    // 仅有 room_id 时试房管名单 native 一次作非全量兜底，否则停机等手动重试。
    if(self.fallbackTried){ [self fallbackFailed]; return; }
    self.fallbackTried=YES;
    NSString *room=self.anchorRoom.length&&![self.anchorRoom isEqual:@"0"]?self.anchorRoom:@"";
    if(!room.length||DyyinFansWebRiskReasonV102()){
        [self.diag addObject:@"备用数据源: 无room_id或风控冷却，不试guard变体连撞，等待手动重试"];
        [self fallbackFailed];
        return;
    }
    NSInteger gen=self.queryGen;
    __weak typeof(self) weak=self;
    self.statusLabel.text=@"成员接口被拒，尝试房管名单兜底…";
    [self webGet:@"/webcast/room/admin/list/" params:@{@"room_id":room} channel:@"native"
        priority:DyyinFansWebPriorityNormalV102 label:@"房管名单兜底" reply:^(id body,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen])return;
            [weak noteExternalStatus:body error:error];
            NSMutableArray *found=[weak extractFallback:body];
            [weak.diag addObject:[NSString stringWithFormat:@"备用 房管名单:%@/%ld 位",
                [weak statusOf:body error:error],(long)found.count]];
            if(found.count){
                [weak.members addObjectsFromArray:found];
                weak.memberSource=@"房管名单";
                weak.hasMore=NO; weak.awaitingRetry=NO; weak.lastOK=YES;
                [weak loadRoomAdminCache];
                [weak applyRoomAdminIDs];
                [weak applyRealPool:@"备用数据源缓存套用"];
                [weak applyRoomAdminIDs];
                [weak acReloadMembers];
                [weak updateLoadStatus];
                [weak setQuerying:NO];
                return;
            }
            [weak fallbackFailed];
        });
    }];
}
- (void)updateLoadStatus{
    if(!NSThread.isMainThread){ dispatch_async(dispatch_get_main_queue(),^{[self updateLoadStatus];}); return; }
    if(self.memberSource.length&&self.members.count){
        self.statusLabel.text=[NSString stringWithFormat:@"已加载 %lu 位 · 成员来自%@（非全量，club_user_list 被拒时备用）",
            (unsigned long)self.members.count,self.memberSource]; return;
    }
    if(!self.hasMore&&!self.members.count&&self.total.longLongValue>0)self.awaitingRetry=YES;
    if(self.awaitingRetry&&!self.members.count){
        self.statusLabel.text=[self clubFailureText]; return;
    }
    NSString *progress=[self rosterProgressText];
    if(self.awaitingPageRetry){
        NSString *risk=DyyinFansWebRiskReasonV102();
        self.statusLabel.text=risk
            ?[NSString stringWithFormat:@"接口风控/验证码冷却中（剩%ld秒），%@，完成验证后点这里继续",
                (long)DyyinFansWebRiskRemainingSecondsV102(),progress]
            :[NSString stringWithFormat:@"接口限流，%@，点这里继续",progress];
        return;
    }
    self.pausedByLimit=self.hasMore&&(NSInteger)self.members.count>=self.autoLimit;
    NSString *maskNote=@"";
    if([self hasMaskedMembers])
        maskNote=self.deepSourcesDone?[NSString stringWithFormat:@"（真名回填已试深挖%ld个，剩余多为无身份键）",(long)self.deepSourceCount]
            :self.backfillChainStarted?@"（真名回填中）":@"（名册优先，真名稍后回填）";
    NSString *src=self.rosterSource.length
        ?[NSString stringWithFormat:@" · %@ · 真名合并%ld/%lu位%@",self.rosterSource,
            (long)self.mergeMatched,(unsigned long)self.members.count,maskNote]:@"";
    if(self.pausedByLimit)
        self.statusLabel.text=[NSString stringWithFormat:@"%@ · 本轮已暂停自动加载，点这里再拉1000位%@",progress,src];
    else if(self.hasMore)
        self.statusLabel.text=[NSString stringWithFormat:@"%@ · 本页 %ld 位 · 继续拉取…%@",progress,(long)self.lastPageRaw,src];
    else{
        long long target=[self rosterTargetCount];
        BOOL truncated=target>0&&(long long)self.members.count<target;
        self.statusLabel.text=truncated
            ?[NSString stringWithFormat:@"%@ · 接口已截断/空页，未拉满（offset深翻可能返空），可导出当前名单%@",progress,src]
            :[NSString stringWithFormat:@"%@ · 全部加载完成%@",progress,src];
    }
}
- (void)statusTapped{
    NSString *risk=DyyinFansWebRiskReasonV102();
    // web冷却不拦native分页继续（native走抖音自身栈）；只有web通道/无成员重试才等冷却
    BOOL nativeContinue=[self.bestChannel isEqual:@"native"]&&self.members.count>0&&(self.pausedByLimit||self.awaitingPageRetry||(self.checkpointLoaded&&self.hasMore));
    if(risk&&!nativeContinue){
        self.statusLabel.text=[NSString stringWithFormat:@"风控/验证码冷却中（剩%ld秒），完成抖音验证并等冷却后再点继续；已加载%lu位断点已保存",
            (long)DyyinFansWebRiskRemainingSecondsV102(),
            (unsigned long)self.members.count];
        return;
    }
    if(self.awaitingRetry&&!self.members.count){
        self.awaitingRetry=NO; self.emptyRetried=NO; self.rateLimited=NO; self.offset=0; self.hasMore=YES; self.probeStartedParallel=NO;
        self.fallbackTried=NO; self.memberSource=@""; self.rosterSource=@""; self.probeOKZero=NO; self.probeRejected=0; self.probeNative11001=NO;
        self.earlyAdminDone=NO; self.backfillChainStarted=NO; self.poolExpandTried=NO; self.deepSourcesTried=NO;
        self.statusLabel.text=@"正在手动重试…";
        [self setQuerying:YES];
        [self loadHomepage];
        return;
    }
    if(self.awaitingPageRetry){
        self.awaitingPageRetry=NO; self.pageRetryCount=0; self.rateLimited=NO;
        self.autoLimit=(NSInteger)self.members.count+ACPagingRound;
        self.pausedByLimit=NO;
        self.pagingStartDate=NSDate.date; self.pagingStartCount=(NSInteger)self.members.count;
        self.statusLabel.text=@"手动继续拉取（本轮1000位）…";
        [self loadMembers]; return;
    }
    if(self.pausedByLimit||(self.checkpointLoaded&&self.hasMore)){
        self.autoLimit=(NSInteger)self.members.count+ACPagingRound;
        self.pausedByLimit=NO;
        self.pagingStartDate=NSDate.date; self.pagingStartCount=(NSInteger)self.members.count;
        self.statusLabel.text=@"继续拉取（本轮1000位）…";
        [self loadMembers]; return;
    }
    if(self.members.count&&!self.hasMore){
        [self exportRosterTapped];
    }
}
- (void)loadMembers{
    if(self.loading||!self.hasMore||self.pausedByLimit)return;
    if(DyyinFansWebRiskReasonV102()&&![self.bestChannel isEqual:@"native"]){
        NSString *line=@"名册分页: web风控/验证码冷却，停分页并保存断点（不自动重试）";
        if(![self.diag containsObject:line])[self.diag addObject:line];
        self.awaitingPageRetry=YES; self.rateLimited=YES;
        [self saveRosterCheckpoint];
        [self scheduleRiskRecovery:self.queryGen];
        [self updateLoadStatus];
        [self maybeStartBackfillChain];
        return;
    }
    self.loading=YES;
    NSInteger gen=self.queryGen;
    __weak typeof(self) weak=self;
    NSDictionary *params=[self webParams:@{@"type":self.bestType?:self.rosterModeType?:@"1",
        @"source":self.bestSource?:@"1",@"offset":@(self.offset),@"count":@100}];
    if(!self.rosterChainDiagDone){ self.rosterChainDiagDone=YES;
        [self.diag addObject:[NSString stringWithFormat:@"调度: 名册分页链开始（查询+%.1fs，count=100/页，页间约1.5秒（native抖音栈），每轮1000位暂停）队列:%@",
            self.queryStartDate?-[self.queryStartDate timeIntervalSinceNow]:0,DyyinFansWebQueueSummaryV102()]]; }
    [self webGet:@"/webcast/fansclub/club_user_list/" params:params channel:self.bestChannel?:@"auto"
        priority:DyyinFansWebPriorityLowV102
        label:[NSString stringWithFormat:@"名册分页%ld",(long)self.offset] reply:^(id body,NSError *error){
        // 1.1.4 每页extract/入池/合并全后台串行队列，主线程只露行更新状态
        dispatch_async(ACWorkQueue(),^{
            if([weak staleGen:gen])return;
            [weak noteExternalStatus:body error:error];
            NSDate *exT0=NSDate.date; NSInteger raw=0;
            NSMutableArray *found=nil;
            @synchronized(weak){ found=body&&!error?[weak extract:body rawCount:&raw]:[NSMutableArray new]; }
            weak.extractMs=[exT0 timeIntervalSinceNow]*-1000;
            NSString *pageStatus=[weak statusOf:body error:error];
            [weak.diag addObject:[NSString stringWithFormat:@"club_user_list:%@/%ld offset=%ld has_more=%@ next_offset=%ld",
                pageStatus,(long)raw,(long)weak.offset,
                weak.lastHasMoreKnown?(weak.lastHasMore?@"是":@"否"):@"未下发",(long)weak.lastNextOffset]];
            weak.loading=NO;
            if(raw==0&&([weak isRiskStatus:pageStatus]||[@[@"-11001",@"err-11001"] containsObject:pageStatus]||DyyinFansWebRiskReasonV102())){
                weak.hasMore=YES; weak.lastOK=NO; weak.rateLimited=YES; weak.awaitingPageRetry=YES;
                [weak.diag addObject:@"名册分页: 风控/限流/被拒，保存断点停分页（不自动重试3次），手动继续"];
                [weak saveRosterCheckpoint];
                [weak scheduleRiskRecovery:gen];
                [weak updateLoadStatus];
                [weak maybeStartBackfillChain];
                return;
            }
            weak.pageRetryCount=0; weak.awaitingPageRetry=NO;
            NSUInteger beforeCount=weak.members.count;
            [weak.members addObjectsFromArray:found];
            if(raw>0)[weak ingestClubBody:body type:weak.bestType label:@"club_user_list分页"];
            [weak applyRoomAdminIDs];
            [weak applyRealPool:@"真名池" fromIndex:beforeCount]; // 只合并本页新行，不再全量重扫
            [weak applyRoomAdminIDs];
            NSInteger oldOffset=weak.offset;
            weak.offset+=raw;
            if(weak.lastNextOffset>weak.offset&&weak.lastNextOffset<=oldOffset+1000)weak.offset=weak.lastNextOffset;
            weak.rosterPagesLoaded++;
            if(raw>0&&found.count==0)weak.duplicatePageStreak++; else weak.duplicatePageStreak=0;
            long long target=[weak rosterTargetCount];
            weak.hasMore=raw>0&&(!weak.lastHasMoreKnown||weak.lastHasMore)&& // 不满100继续翻，空页(raw=0)/连续重复/达总人数才判终
                
                weak.duplicatePageStreak<2&&(!target||(long long)weak.members.count<target);
            // 原理资料静默降级判定：200 有行但昵称非空率低 = 登陆态/签名/指纹不自洽，
            // 不在本页重试连撞；真名靠缓存池回填，诊断明示降级而非假装正常。
            if(raw>0){
                NSInteger named=0;
                for(id r in found)if([r isKindOfClass:NSDictionary.class]&&ACStr(r[@"name"]).length&&!ACMaskedValue(ACStr(r[@"name"])))named++;
                if(named*5<raw*4)
                    [weak.diag addObject:[NSString stringWithFormat:@"静默降级判定: 本页昵称非空%ld/%ld（<80%%），疑登陆态/签名/指纹不自洽或平台打码，不重试本页，真名走缓存回填",(long)named,(long)raw]];
            }
            if(raw>0&&raw<100&&target>0&&(long long)weak.members.count<target)
                [weak.diag addObject:[NSString stringWithFormat:@"名册分页: 本页%ld行不满100（服务端过滤），offset按实际行数推进继续翻，目标%@",
                    (long)raw,ACFmt(@(target))]];
            if(weak.duplicatePageStreak>=2)
                [weak.diag addObject:@"名册分页: 连续2页全重复，停分页防死循环，断点已保存"];
            weak.lastPageRaw=raw; weak.lastOK=body&&!error;
            if(!weak.members.count&&raw==0&&weak.total.longLongValue>0){
                weak.hasMore=NO; weak.awaitingRetry=YES;
                [weak.diag addObject:@"club_user_list返回0行但总成员>0，等待点按重试"];
            }
            weak.pagesSinceCheckpoint++;
            // 断点落盘节流：每5页/暂停/收尾才写全量plist（原每页写591+行阻塞主线程）
            if(!weak.hasMore||weak.pausedByLimit||(NSInteger)weak.members.count>=weak.autoLimit||weak.pagesSinceCheckpoint>=5){
                weak.pagesSinceCheckpoint=0; [weak saveRosterCheckpoint];
                [weak applyRealPool:@"分页阶段套池"]; // 阶段收尾全量套一次+bfCache落盘
            }
            [weak acReloadMembers];
            [weak enqueueMaskedBackfill];
            [weak updateLoadStatus];
            if(weak.hasMore&&!weak.pausedByLimit)
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(ACPagingInterval*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                    if(gen==weak.queryGen)[weak loadMembers];
                });
            else [weak maybeStartBackfillChain];
        });
    }];
}
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)ip{
    // 与cell可见行数对齐：名字/抖音号/灯牌/会员/星守护恒5行，金额/亲密度/房管有才占行
    NSDictionary *m=(ip.row>=0&&ip.row<(NSInteger)self.members.count&&[self.members[ip.row] isKindOfClass:NSDictionary.class])?self.members[ip.row]:@{};
    NSInteger lines=5;
    if([m[@"payDiamond"] longLongValue]>0||[m[@"payDiamondMin"] longLongValue]>0||[m[@"payDiamondMax"] longLongValue]>0)lines++;
    if([m[@"intimacyKnown"] boolValue]||[m[@"intimacy"] longLongValue]>0)lines++;
    if([m[@"admin"] boolValue]||[m[@"roomAdmin"] boolValue]||ACStr(m[@"adminText"]).length)lines++;
    return 24+22+(lines-1)*22; // 上下内边距24 + 名字行22 + 其余行(18+间距4)
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{ return MIN(self.displayedCount,(NSInteger)self.members.count); }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip{
    DyyinFansRowCellV103 *cell=[t dequeueReusableCellWithIdentifier:@"relation" forIndexPath:ip];
    NSDictionary *m=(ip.row>=0&&ip.row<(NSInteger)self.members.count&&[self.members[ip.row] isKindOfClass:NSDictionary.class])?self.members[ip.row]:@{};
    NSString *realHandle=ACValidHandle(ACStr(m[@"handle"]))?ACStr(m[@"handle"]):([m[@"lit"] boolValue]?@"未公开（未匹配真名）":@"未公开（接口脱敏）"); // 状态拆分 API_MASKED/UNMATCHED
    NSMutableDictionary *entry=[@{@"id":ACStr(m[@"uid"]),@"name":ACStr(m[@"name"]),@"handle":realHandle,@"avatarURL":ACStr(m[@"avatar"])} mutableCopy];
    if([m[@"payLevel"] integerValue]>=0)entry[@"payLevel"]=m[@"payLevel"];
    if([m[@"payDiamondMin"] longLongValue]>0)entry[@"payDiamondMin"]=m[@"payDiamondMin"];
    if([m[@"payDiamondMax"] longLongValue]>0)entry[@"payDiamondMax"]=m[@"payDiamondMax"];
    if([m[@"payDiamond"] longLongValue]>0)entry[@"payDiamond"]=m[@"payDiamond"]; // 金额行：约x~y万钻（约x~y万元），RowCell已排版
    NSMutableDictionary *row=[@{@"entry":entry,@"clubName":self.clubName?:@"",@"clubState":@"joined",@"clubLevel":ACNum(m[@"level"])?:@0,
        @"light":m[@"litKnown"]&&![m[@"litKnown"] boolValue]?@"":([m[@"lit"] boolValue]?@"lit":@"unlit"),
        @"memberState":ACStr(m[@"memberState"]).length?ACStr(m[@"memberState"]):([m[@"member"] boolValue]?@"member":@"unknown"),
        @"guardianState":ACStr(m[@"guardianState"]).length?ACStr(m[@"guardianState"]):([m[@"guardian"] boolValue]?@"guardian":@"unknown"),
        @"levelTextAlways":@YES} mutableCopy]; // 粉丝团行无徽章图标，等级文字直接显示
    for(NSString *rk in @[@"memberLevel",@"memberExpire",@"memberStart",@"memberTypeText",@"memberAnnual",
                          @"guardianLevel",@"guardianLevelSource",@"guardianExpire",@"guardianStart",@"guardianDays",@"guardianTotalDays",@"guardianBadgeURL",@"guardianBadgeSource",@"memberBadgeURL",
                          @"admin",@"adminText",@"adminEvidence",@"roomAdmin",@"roomAdminEvidence",
                          @"intimacy",@"intimacyToday",@"intimacyTemp",@"intimacyNext",@"intimacyKnown",
                          @"clubBadgeURL",@"clubBadgeURI",@"clubBadgeSource",@"clubBadgeVariant",@"clubRed",@"clubColorState",@"clubRedBasis"])
        if(m[rk])row[rk]=m[rk];
    if([self.clubColorState isEqual:@"red"]){ row[@"clubRed"]=@YES; row[@"clubColorState"]=@"red"; } // 团判红全员已点亮行红字
    [cell configureRelation:row];
    return cell;
}
- (NSString *)bfCachePath{
    NSString *base=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
    if(!base.length)return [NSTemporaryDirectory() stringByAppendingPathComponent:@"memberNameCache.v1.plist"];
    NSString *dir=[base stringByAppendingPathComponent:@"dyyin"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"memberNameCache.v1.plist"];
}
- (NSMutableDictionary *)bfCacheDict{
    if(![self.bfCache isKindOfClass:NSMutableDictionary.class]){
        @try{ NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:[self bfCachePath]];
            self.bfCache=ACSanitizeCache(d);
        }@catch(__unused NSException *e){ self.bfCache=[NSMutableDictionary new]; }
    }
    return self.bfCache;
}
- (void)applyBackfill:(NSDictionary *)hit key:(NSString *)key{
    if(![hit isKindOfClass:NSDictionary.class]||![key isKindOfClass:NSString.class])return;
    NSString *name=ACStr(hit[@"name"]),*handle=ACStr(hit[@"handle"]);
    for(NSUInteger i=0;i<self.members.count;i++){
        if(![self.members[i][@"key"] isEqual:key])continue;
        NSMutableDictionary *m=[self.members[i] mutableCopy];
        if(name.length&&!ACMaskedValue(name))m[@"name"]=name; // 字段独立合并，脱敏不覆盖真实
        if(ACValidHandle(handle))m[@"handle"]=handle;
        if(ACStr(hit[@"avatar"]).length)m[@"avatar"]=hit[@"avatar"];
        if(ACNumericUID(ACStr(hit[@"uid"])))m[@"uid"]=hit[@"uid"];
        if(ACValidSecUID(ACStr(hit[@"secUID"])))m[@"secUID"]=hit[@"secUID"];
        NSMutableArray *keys=[ACAvatarKeysFromRow(m) mutableCopy];
        for(NSString *k in ACAvatarKeysFromRow(hit))if(![keys containsObject:k])[keys addObject:k];
        if(keys.count)m[@"avatarKeys"]=keys;
        self.members[i]=m;
        NSIndexPath *changedIP=[NSIndexPath indexPathForRow:i inSection:0];
        dispatch_async(dispatch_get_main_queue(),^{
            if([[self.tableView indexPathsForVisibleRows] containsObject:changedIP])
                @try{ [self.tableView reloadRowsAtIndexPaths:@[changedIP] withRowAnimation:UITableViewRowAnimationNone]; }@catch(__unused NSException *e){}
        });
        break;
    }
}
- (void)setMemberState:(NSString *)key state:(NSString *)state{
    for(NSUInteger i=0;i<self.members.count;i++)
        if([self.members[i][@"key"] isEqual:key]){
            NSMutableDictionary *m=[self.members[i] mutableCopy]; m[@"profileState"]=state; self.members[i]=m; return;
        }
}
- (void)enqueueBackfillFor:(NSDictionary *)m{
    if(![m isKindOfClass:NSDictionary.class])return;
    if(![self.backfillTried isKindOfClass:NSMutableSet.class])self.backfillTried=[NSMutableSet new];
    if(![self.backfillQueue isKindOfClass:NSMutableArray.class])self.backfillQueue=[NSMutableArray new];
    if(![self.bfIdentityTried isKindOfClass:NSMutableSet.class])self.bfIdentityTried=[NSMutableSet new];
    BOOL masked=ACMaskedValue(ACStr(m[@"name"]))||!ACValidHandle(ACStr(m[@"handle"]));
    if(!masked)return;
    NSString *key=ACStr(m[@"key"]); if(!key.length||[self.backfillTried containsObject:key])return;
    NSString *sec=ACStr(m[@"secUID"]);
    BOOL secOK=ACValidSecUID(sec); if(secOK)self.bfValidSec++;
    // 数字 uid 候选：uid 本身 + id/webcast_uid/user_open_id 等未脱敏字段（altUIDs 解析时已筛）
    NSMutableArray *uids=[NSMutableArray new];
    if(ACNumericUID(ACStr(m[@"uid"])))[uids addObject:ACStr(m[@"uid"])];
    if([m[@"altUIDs"] isKindOfClass:NSArray.class])
        for(id u in m[@"altUIDs"])if(ACNumericUID(ACStr(u))&&![uids containsObject:ACStr(u)])[uids addObject:ACStr(u)];
    if(uids.count)self.bfValidUID++;
    // 本地缓存命中直接填，不发请求（跨会话复用；任一标识键命中即可）
    NSMutableArray *cacheKeys=[NSMutableArray new];
    if(secOK)[cacheKeys addObject:sec];
    [cacheKeys addObjectsFromArray:uids];
    for(NSString *ck in cacheKeys){
        NSDictionary *hit=[[self bfCacheDict] objectForKey:ck];
        if([hit isKindOfClass:NSDictionary.class]){ [self.backfillTried addObject:key]; self.bfCacheHit++; self.bfOK++; [self applyBackfill:hit key:key]; return; }
    }
    if(!secOK&&!uids.count){ // 无有效身份不发请求：全部头像键查池/历史索引
        [self buildHistoricalIndexIfNeeded];
        NSDictionary *hit=nil;
        for(NSString *ak in ACAvatarKeysFromRow(m)){
            NSString *avFull=[@"av:" stringByAppendingString:ak];
            NSString *composite=[m[@"level"] integerValue]>0?[NSString stringWithFormat:@"av:%@|%ld",ak,(long)[m[@"level"] integerValue]]:avFull;
            for(NSString *cand in @[avFull,composite]){
                hit=[self.realPool isKindOfClass:NSDictionary.class]?self.realPool[([self.poolIndex isKindOfClass:NSDictionary.class]?self.poolIndex[cand]:nil)?:cand]:nil;
                if([hit isKindOfClass:NSDictionary.class])break;
                if([self.historicalAmbiguous containsObject:cand])continue;
                hit=self.historicalIndex[cand];
                if([hit isKindOfClass:NSDictionary.class])break;
                hit=[[self bfCacheDict] objectForKey:cand];
                if([hit isKindOfClass:NSDictionary.class])break;
            }
            if([hit isKindOfClass:NSDictionary.class])break;
        }
        [self.backfillTried addObject:key];
        if([hit isKindOfClass:NSDictionary.class]&&!ACPlaceholderValue(ACStr(hit[@"name"]))){
            self.bfOK++; [self applyBackfill:hit key:key]; [self setMemberState:key state:@"CACHE_MATCHED"];
        }else{
            self.bfNoID++;
            BOOL clearName=[ACStr(m[@"name"]) length]&&!ACMaskedValue(ACStr(m[@"name"]));
            [self setMemberState:key state:clearName?@"PUBLIC_NICKNAME_ONLY":
                (([m[@"identity"] isKindOfClass:NSDictionary.class]&&[m[@"identity"][@"masked_id"] boolValue])?@"MASKED_ID":@"NO_ID")];
        }
        return;
    }
    NSString *identKey=secOK?sec:uids.firstObject;
    if([self.bfIdentityTried containsObject:identKey])return; // 同身份不重复请求
    if(DyyinFansWebRiskReasonV102())return; // 风控期只用缓存，不发身份回填请求
    if(self.bfEnqueued>=12)return; // 本轮身份回填网络上限12，防风控；不标记已试
    [self.bfIdentityTried addObject:identKey];
    [self.backfillTried addObject:key];
    self.bfEnqueued++;
    NSMutableArray *inputs=[NSMutableArray new];
    if(secOK)[inputs addObject:[@"sec_uid:" stringByAppendingString:sec]];
    for(NSString *u in uids)[inputs addObject:[@"uid:" stringByAppendingString:u]]; // 逐个候选 uid 试，失败换下一个
    [self setMemberState:key state:@"QUEUED"];
    [self.backfillQueue addObject:@{@"key":key,@"inputs":inputs,@"cacheKey":secOK?sec:uids.firstObject,@"reqSec":secOK?sec:@"",@"reqUIDs":uids,@"gen":@(self.queryGen)}];
    [self pumpBackfill];
}
- (void)enqueueMaskedBackfill{
    if(!NSThread.isMainThread){ dispatch_async(dispatch_get_main_queue(),^{[self enqueueMaskedBackfill];}); return; } // 打码行入队（网络上限12，缓存命中不限），遍历快照防变异崩溃
    // 必须遍历快照：enqueueBackfillFor 会经 applyBackfill/setMemberState 原地替换 self.members[i]，
    // 直接快速枚举 self.members 会抛 NSGenericException 集合变异闪退（点查询即崩）。
    for(id m in [self.members copy])@try{ [self enqueueBackfillFor:m]; }@catch(__unused NSException *e){}
}
- (void)tableView:(UITableView *)t willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip{
    if(ip.row>=(NSInteger)self.members.count)return;
    [self enqueueBackfillFor:self.members[ip.row]];
}
- (void)pumpBackfill{
    if(DyyinFansWebRiskReasonV102()){ [self.backfillQueue removeAllObjects]; return; }
    while(self.backfillActive<1&&self.backfillQueue.count){ // 身份/profile回填并发1
        NSDictionary *job=self.backfillQueue.firstObject; [self.backfillQueue removeObjectAtIndex:0];
        self.backfillActive++;
        DyyinFansServiceV103 *svc=[DyyinFansServiceV103 new]; [self.backfillServices addObject:svc];
        __weak typeof(self) weak=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            [weak runBackfill:job svc:svc index:0]; // 间隔1.5秒
        });
    }
}
- (void)runBackfill:(NSDictionary *)job svc:(DyyinFansServiceV103 *)svc index:(NSUInteger)idx{
    NSArray *inputs=job[@"inputs"];
    if(idx>=inputs.count){ self.backfillActive--; [self.backfillServices removeObject:svc]; self.bfFail++;
        [self setMemberState:job[@"key"] state:[self.bfMismatchKeys containsObject:job[@"key"]]?@"IDENTITY_MISMATCH":@"FAILED"];
        [self pumpBackfill]; return; }
    [self setMemberState:job[@"key"] state:@"REQUESTING"];
    __weak typeof(self) weak=self;
    [svc resolveInput:inputs[idx] mode:DyyinFansInputAutomatic completion:^(id person,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([job[@"gen"] integerValue]!=weak.queryGen){ // 旧查询回填不写新列表
                weak.backfillActive--; [weak.backfillServices removeObject:svc]; weak.droppedCallbacks++; [weak pumpBackfill]; return;
            }
            weak.bfRequested++;
            if(error&&([weak isRiskStatus:[NSString stringWithFormat:@"err%ld",(long)error.code]]||DyyinFansWebRiskReasonV102())){
                weak.backfillActive--; [weak.backfillServices removeObject:svc]; weak.bfFail++;
                [weak.backfillQueue removeAllObjects];
                [weak.diag addObject:@"身份回填: 风控/限流，清空队列停自动回填"];
                return;
            }
            NSString *name=[person isKindOfClass:NSDictionary.class]?ACStr(person[@"name"]):@"";
            NSString *handle=[person isKindOfClass:NSDictionary.class]?ACStr(person[@"handle"]):@"";
            NSString *rUID=[person isKindOfClass:NSDictionary.class]?ACStr(person[@"uid"]):@"";
            NSString *rSec=[person isKindOfClass:NSDictionary.class]?ACStr(person[@"secUID"]):@"";
            BOOL idMatch=YES;
            if(ACNumericUID(rUID)&&[job[@"reqUIDs"] count]&&![job[@"reqUIDs"] containsObject:rUID])idMatch=NO;
            if(ACValidSecUID(rSec)&&ACStr(job[@"reqSec"]).length&&![rSec isEqual:job[@"reqSec"]])idMatch=NO;
            if([person isKindOfClass:NSDictionary.class]&&!idMatch){ weak.bfMismatch++;
                if(!weak.bfMismatchKeys)weak.bfMismatchKeys=[NSMutableSet new];
                [weak.bfMismatchKeys addObject:job[@"key"]];
                [weak setMemberState:job[@"key"] state:@"IDENTITY_MISMATCH"];
                [weak runBackfill:job svc:svc index:idx+1]; return; } // 串号丢弃
            BOOL got=(name.length&&!ACMaskedValue(name))||ACValidHandle(handle);
            if([person isKindOfClass:NSDictionary.class]&&!got&&(ACMaskedValue(name)||ACMaskedValue(handle)))weak.bfAPIMasked++;
            if(got){
                weak.backfillActive--; [weak.backfillServices removeObject:svc]; weak.bfOK++;
                NSDictionary *hit=@{@"name":ACMaskedValue(name)?@"":(name?:@""),@"handle":ACValidHandle(handle)?handle:@"",@"avatar":ACStr(person[@"avatar"])?:@"",@"uid":ACNumericUID(rUID)?rUID:@"",@"secUID":ACValidSecUID(rSec)?rSec:@""};
                [[weak bfCacheDict] setObject:hit forKey:job[@"cacheKey"]];
                { NSDictionary *snap=[[weak bfCacheDict] copy]; NSString *bp=[weak bfCachePath]; dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ @try{ [ACSanitizeCache(snap) writeToFile:bp atomically:YES]; }@catch(__unused NSException *e){} }); }
                [weak applyBackfill:hit key:job[@"key"]];
                [weak setMemberState:job[@"key"] state:@"SUCCESS"];
                [weak pumpBackfill];
            }else{
                [weak runBackfill:job svc:svc index:idx+1]; // sec 失败再试 uid
            }
        });
    }];
}

@end

UIViewController *DyyinAnchorClubControllerV102(void){ return [DyyinAnchorClubVCV103 new]; }
