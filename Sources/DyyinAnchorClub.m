// 查主播粉丝团（1.0 成员金额行修复）：按原理文件——数字uid + live.douyin.com club_user_list web参数。
// web 通道必须登录态 + a_bogus 签名（裸请求回 20003），统一走 DyyinFansWebClient 签名通道。
#import "DyyinAnchorClub.h"
#import "DyyinFansService.h"
#import "DyyinFansWeb.h"
#import "DyyinLiveAnalysisNative.h"
#import "DyyinFansRowCell.h"
#import "DyyinFansLibrary.h"
#import "DyyinCore.h"
#import <objc/message.h>

static NSString *ACStr(id v){ if([v isKindOfClass:NSString.class])return v; if([v isKindOfClass:NSNumber.class])return [v stringValue]; return @""; }
static id ACFirst(NSDictionary *d, NSArray *keys){ if(![d isKindOfClass:NSDictionary.class])return nil; for(NSString *k in keys){ id v=d[k]; if(v&&v!=NSNull.null)return v; } return nil; }
static NSNumber *ACNum(id v){ if([v isKindOfClass:NSNumber.class])return v; if([v isKindOfClass:NSString.class]&&[v length])return @([v longLongValue]); return nil; }
static NSString *ACFmt(NSNumber *n){ if(!n)return @"—"; NSNumberFormatter *f=[NSNumberFormatter new]; f.numberStyle=NSNumberFormatterDecimalStyle; return [f stringFromNumber:n]?:n.stringValue; }

// 真名/真号统一提取：解析层与脱敏探针共用，保证探针判未打码、页面就显示真值。
// 打码判定认任意星号（***、**、单* 都是脱敏形态），不再只认 ***。
static BOOL ACMaskedValue(NSString *v){ return [v containsString:@"*"]||[v containsString:@"＊"]; }
// Canonical Key 归一化：去前缀/空白、大小写统一，入池Key与查询Key同规，解决池内有数据交叉匹配为0
static NSString *ACCanonicalKey(NSString *v){
    NSString *t=[[v?:@"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    for(NSString *pre in @[@"av:",@"sec_uid:",@"uid:",@"handle:"]) if([t hasPrefix:pre]){ t=[t substringFromIndex:pre.length]; break; }
    return [[t componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
static BOOL ACPlaceholderValue(NSString *v){ return !v.length||ACMaskedValue(v)||[v isEqual:@"111111"]||[v isEqual:@"0"]; }
static NSString *ACHandleFromUser(NSDictionary *user);
static NSString *ACNameFromUser(NSDictionary *user){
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
    if(!v.length||[v isEqual:@"111111"]||ACMaskedValue(v))return NO;
    // 全零占位不是真号
    if([v stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"0"]].length==0)return NO;
    return YES;
}
// 未脱敏数字 uid 判定：>=5 位纯数字、非全零/111111/打码占位。
// id_str/sec_uid 常被脱敏，但 id/webcast_uid/user_open_id 可能仍是真数字 uid，可拿去回填真名。
static BOOL ACNumericUID(NSString *v){
    if(v.length<5||ACMaskedValue(v)||[v isEqual:@"111111"])return NO;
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
static BOOL ACValidSecUID(NSString *v){ return [v hasPrefix:@"MS4wLjAB"]&&v.length>=20&&v.length<=128&&!ACMaskedValue(v)&&[v rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@" \t\n"]].location==NSNotFound; }
// 统一身份提取：uid 只认显式字段经 ACNumericUID 校验，altUIDs 为其他已验证候选（不直接 firstObject 当 uid），
// sec_uid 查格式/长度/脱敏，脱敏ID/头像文件名数字绝不当UID。无有效标识 identity_valid=NO（no_valid_id，不请求）。
static NSDictionary *ACExtractIdentity(NSDictionary *user){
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
    return @{@"uid":uid,@"sec_uid":sec,@"altUIDs":alt,@"display_id":ACValidHandle(handle)?handle:@"",@"nickname":ACMaskedValue(name)?@"":name,@"avatar":avatar,@"identity_valid":@(valid)};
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
    NSString *placeholder=@"";
    for(NSString *k in @[@"unique_id",@"display_id",@"special_id",@"short_id",@"web_rid",@"uniqueID"]){
        NSString *v=[ACStr(user[k]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(ACValidHandle(v))return v;
        if(v.length&&!placeholder.length)placeholder=v;
    }
    return placeholder; // 只剩脱敏占位时原样返回，显示层转「未公开（已脱敏）」
}

// 头像匹配键：成员行与守护/排行行标识全脱敏时，靠头像 uri 对上真名行。
// url_list（.../aweme/100x100/aweme-avatar/xxx.jpeg?from=..）、uri（aweme-avatar/xxx）、
// user_avatar_url（.../aweme-avatar/xxx~c5_100x100.jpeg）归一到 aweme-avatar/xxx。
static NSString *ACAvatarKey(NSString *s){
    if(!s.length)return @"";
    NSString *t=s;
    NSRange q=[t rangeOfString:@"?"]; if(q.location!=NSNotFound)t=[t substringToIndex:q.location];
    NSRange r=[t rangeOfString:@"aweme-avatar/"];
    if(r.location!=NSNotFound)t=[t substringFromIndex:r.location];
    else t=[t lastPathComponent];
    NSRange tilde=[t rangeOfString:@"~"]; if(tilde.location!=NSNotFound)t=[t substringToIndex:tilde.location];
    NSRange dot=[t rangeOfString:@"." options:NSBackwardsSearch];
    if(dot.location!=NSNotFound&&dot.location>0)t=[t substringToIndex:dot.location];
    return ACCanonicalKey(t);
}
static NSString *ACAvatarKeyFromUser(NSDictionary *user, NSDictionary *club){
    NSString *k=ACAvatarKey(ACStr(club[@"user_avatar_url"]));
    if(k.length)return k;
    for(NSString *key in @[@"avatar_thumb",@"avatar_medium",@"avatar_larger",@"avatar"]){
        id av=user[key];
        if([av isKindOfClass:NSDictionary.class]){
            k=ACAvatarKey(ACStr(ACFirst(av,@[@"uri",@"url"])));
            if(k.length)return k;
            id list=ACFirst(av,@[@"url_list",@"urlList"]);
            if([list isKindOfClass:NSArray.class]&&[list count]){ k=ACAvatarKey(ACStr(list[0])); if(k.length)return k; }
        }else{ k=ACAvatarKey(ACStr(av)); if(k.length)return k; }
    }
    return @"";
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
        if(badgePath&&![lower containsString:@"gray"]){
            if([lower containsString:@"star_guard"]){
                out[@"guardianBadge"]=@YES;
                if([t hasPrefix:@"http"]&&!out[@"guardianBadgeURL"])out[@"guardianBadgeURL"]=t; // 接口徽章图优先显示
                NSRange r=[lower rangeOfString:@"star_guard"];
                NSString *rest=[lower substringFromIndex:r.location+r.length];
                NSScanner *scan=[NSScanner scannerWithString:rest];
                [scan scanUpToCharactersFromSet:NSCharacterSet.decimalDigitCharacterSet intoString:nil];
                NSInteger n=0;
                if([scan scanInteger:&n]&&n>0&&n<=1000&&![out[@"guardianLevel"] integerValue])out[@"guardianLevel"]=@(n);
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
        for(NSString *k in @[@"uri",@"url",@"image_url",@"icon"])if([d[k] isKindOfClass:NSString.class])[texts addObject:d[k]];
        id urls=ACFirst(d,@[@"url_list",@"urlList",@"URLListArray"]);
        if([urls isKindOfClass:NSArray.class])for(id u in urls)if([u isKindOfClass:NSString.class])[texts addObject:u];
        NSString *probe=[[texts componentsJoinedByString:@" "] lowercaseString];
        id content=[d[@"content"] isKindOfClass:NSDictionary.class]?d[@"content"]:nil;
        NSNumber *cl=ACNum(ACFirst(content,@[@"level",@"member_level",@"guard_level"]));
        if(probe.length&&![probe containsString:@"gray"]){
            NSString *badgeURL=nil;
            for(NSString *t in texts)if([t hasPrefix:@"http"]){ badgeURL=t; break; }
            if([probe containsString:@"star_guard"]){ out[@"guardianBadge"]=@YES; if(cl&&cl.integerValue>0)out[@"guardianLevel"]=cl;
                if(badgeURL&&!out[@"guardianBadgeURL"])out[@"guardianBadgeURL"]=badgeURL; }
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
            if(n){ out[@"guardianSeen"]=@YES; if(n.integerValue>0&&n.integerValue<=1000)out[@"guardianLevel"]=n;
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
                         @"guardianLevel",@"guardianExpire",@"guardianStart",@"guardianDays",@"guardianTotalDays",@"guardianBadgeURL",@"topVipNo"])
        if(out[k])r[k]=out[k];
    // 星守护已开通但接口没给徽章图时，按实测 CDN 规律拼图（star_guard_advanced_badge_<等级>_xmp），行内再本地兜底。
    if(gPos&&!r[@"guardianBadgeURL"]&&[r[@"guardianLevel"] integerValue]>0)
        r[@"guardianBadgeURL"]=[NSString stringWithFormat:@"https://p3-webcast.douyinpic.com/img/webcast/star_guard_advanced_badge_%ld_xmp.png~tplv-obj.image",(long)[r[@"guardianLevel"] integerValue]];
    r[@"memberEvidence"]=[out[@"memberPaths"] componentsJoinedByString:@","];
    r[@"guardianEvidence"]=[out[@"guardianPaths"] componentsJoinedByString:@","];
    return r;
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
    NSDictionary *user=[d[@"user"] isKindOfClass:NSDictionary.class]?d[@"user"]:
        [d[@"user_info"] isKindOfClass:NSDictionary.class]?d[@"user_info"]:
        [d[@"member_info"] isKindOfClass:NSDictionary.class]?d[@"member_info"]:d;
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
        NSString *avatar0=@"";
        id av0=ACFirst(user,@[@"avatar_thumb",@"avatar_medium",@"avatar_larger",@"avatar"]);
        if([av0 isKindOfClass:NSDictionary.class]){ id list=ACFirst(av0,@[@"url_list",@"urlList"]); if([list isKindOfClass:NSArray.class]&&[list count])avatar0=ACStr(list[0]); }
        else avatar0=ACStr(av0);
        // 去重键：sec_uid > 真实uid > 头像 > 真实抖音号 > 页内索引（脱敏111111/N***不再塌缩）
        NSString *key=nil;
        if(ACValidSecUID(sec))key=[@"sec:" stringByAppendingString:sec];
        else if(ACNumericUID(uid))key=[@"uid:" stringByAppendingString:uid];
        else if(avatar0.length)key=[@"av:" stringByAppendingString:avatar0];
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
            BOOL admin=[ACFirst(club,@[@"is_admin",@"is_manager",@"admin",@"manager",@"is_fansclub_admin"]) boolValue]
                ||[ACFirst(user,@[@"is_admin",@"is_manager"]) boolValue]
                ||[ACNum(ACFirst(club,@[@"admin_type",@"manager_type",@"role_type",@"identity_type"])) integerValue]>0;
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
                @"fans":ACNum(ACFirst(user,@[@"follower_count",@"fans_count",@"followerCount"]))?:@0,
                @"level":level?:@0,@"lit":@(lit),@"litKnown":@(litKnown),@"avatar":avatar,@"avatarKey":ACAvatarKeyFromUser(user,club),@"admin":@(admin),@"identityValid":ident[@"identity_valid"],@"noValidID":@(![ident[@"identity_valid"] boolValue])} mutableCopy];
            [memberRow addEntriesFromDictionary:rel];
            [out addObject:memberRow];
        }
        return;
    }
    for(id v in [d allValues])ACCollect(v,out,seen,depth+1,fallbackKey);
}

@interface DyyinAnchorClubVC : UITableViewController
@property(nonatomic,strong) UITextField *field;
@property(nonatomic,strong) UILabel *totalNum,*litNum,*todayNum,*totalCap,*overviewLabel,*statusLabel;
@property(nonatomic,strong) NSMutableArray *members,*diag;
@property(nonatomic,strong) DyyinFansService *service;
@property(nonatomic,copy) NSString *anchorUID,*anchorSecUID,*clubName,*anchorName,*anchorHandle,*anchorRoom,*bestPath;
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
@property(nonatomic) NSInteger bfOK,bfFail,bfNoID,bfEnqueued,bfCacheHit,bfRequested,bfMismatch,bfAPIMasked,bfValidUID,bfValidSec; @property(nonatomic,strong) NSMutableSet *bfIdentityTried; /* bfEnqueued: 本轮回填已入队请求数，上限60 */ @property(nonatomic,strong) NSMutableDictionary *bfCache; // 在途 web 签名请求 client，回调后移除
@property(nonatomic,strong) NSMutableDictionary *realPool; // 头像键->真名行（守护/排行/homepage 合并用）
@property(nonatomic) BOOL mergeTried,poolExpandTried,t0Unmasked,awaitingPageRetry; @property(nonatomic) NSInteger mergeMatched,pageRetryCount;
@property(nonatomic,strong) NSMutableDictionary *typeUnmasked,*typePoolAdded; // type->是否未打码≥50% / type->入池行数（t0点亮 t3 t4没点亮）
@end

static UILabel *ACLabel(NSString *t, CGFloat s, UIFontWeight w, UIColor *c){
    UILabel *l=[UILabel new]; l.text=t; l.font=[UIFont systemFontOfSize:s weight:w]; l.textColor=c; return l;
}

@implementation DyyinAnchorClubVC
- (void)viewDidLoad{
    [super viewDidLoad]; self.title=@"查主播粉丝团";
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc]initWithTitle:@"复制诊断" style:UIBarButtonItemStylePlain target:self action:@selector(copyDiag)];
    self.members=[NSMutableArray new]; self.diag=[NSMutableArray new]; self.fieldKeys=[NSMutableArray new]; self.hasMore=YES; self.autoLimit=2000; self.backfillTried=[NSMutableSet new]; self.backfillQueue=[NSMutableArray new]; self.backfillServices=[NSMutableArray new];
    self.tableView.rowHeight=UITableViewAutomaticDimension; self.tableView.estimatedRowHeight=118;
    [self.tableView registerClass:DyyinFansRowCell.class forCellReuseIdentifier:@"relation"];
    self.tableView.separatorStyle=UITableViewCellSeparatorStyleNone;
    UIColor *bg=[UIColor colorWithRed:.945 green:.95 blue:.96 alpha:1];
    if(@available(iOS 13,*)) bg=UIColor.systemGroupedBackgroundColor;
    self.view.backgroundColor=bg; self.tableView.backgroundColor=bg;
    CGFloat w=MAX(self.view.bounds.size.width,320);
    UIView *head=[[UIView alloc]initWithFrame:CGRectMake(0,0,w,452)];
    head.autoresizingMask=UIViewAutoresizingFlexibleWidth; head.backgroundColor=bg;
    UILabel *title=ACLabel(@"查主播粉丝团",22,UIFontWeightBold,UIColor.labelColor);
    UILabel *hint=ACLabel(@"主播（昵称 / 抖音号 / 主页链接）",15,UIFontWeightRegular,UIColor.secondaryLabelColor);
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
    for(UIView *v in @[title,hint,self.field,btn,self.detectBtn,stats,self.overviewLabel,self.statusLabel]){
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
    if(head&&w>0&&fabs(head.frame.size.width-w)>0.5){
        CGRect f=head.frame; f.size.width=w; head.frame=f; self.tableView.tableHeaderView=head;
    }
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
    if(!self.service)self.service=[DyyinFansService new];
    NSInteger gen=self.queryGen;
    __weak typeof(self) weak=self;
    [self.service resolveInput:input mode:DyyinFansInputAutomatic completion:^(id person,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen])return;
            NSDictionary *picked=[person isKindOfClass:NSDictionary.class]?person:nil;
            if(!picked&&error.code==300&&[error.userInfo[@"DyyinFansCandidates"] isKindOfClass:NSArray.class]){
                for(NSDictionary *c in error.userInfo[@"DyyinFansCandidates"])
                    if([ACStr(c[@"handle"]) caseInsensitiveCompare:input]==NSOrderedSame||
                       [ACStr(c[@"name"]) caseInsensitiveCompare:input]==NSOrderedSame){ picked=c; break; }
            }
            if(!picked||!ACStr(picked[@"uid"]).length){
                weak.detecting=NO; weak.detectBtn.enabled=YES;
                [weak.detectBtn setTitle:@"接口检测" forState:UIControlStateNormal];
                weak.statusLabel.text=@"没解析到主播，先点查询确认主播再检测"; return;
            }
            weak.anchorUID=ACStr(picked[@"uid"]); weak.anchorSecUID=ACStr(picked[@"secUID"]);
            weak.anchorName=ACStr(picked[@"name"]); weak.anchorHandle=ACStr(picked[@"handle"]);
            weak.detecting=NO;
            [weak runDetect];
        });
    }];
}
- (void)runDetect{
    if(self.detecting)return;
    if(![self numericUID]){ self.statusLabel.text=@"没拿到主播数字 uid，先点查询确认主播再检测"; return; }
    self.detecting=YES; self.detectBtn.enabled=NO;
    [self.detectBtn setTitle:@"接口检测中…" forState:UIControlStateNormal];
    NSString *uid=self.anchorUID;
    // 只记登录态/签名有无，不记 Cookie/token 值；web 项走签名通道（同查询）
    NSMutableArray *lines=[NSMutableArray arrayWithObject:[NSString stringWithFormat:@"web通道: 登录态%@ 签名有(a_bogus+msToken) anchor_id数字uid:是",
        DyyinFansWebConnected()?@"有":@"无"]];
    __block BOOL webOK=NO,nativeOK=NO,homeOK=NO,backupOK=NO;
    NSArray *items=@[
        @{@"label":@"homepage 接口",@"path":@"/webcast/fansclub/homepage/",@"channel":@"web",@"params":@{}},
        @{@"label":@"web 成员接口 t1",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"web",
          @"params":@{@"type":@"1",@"source":@"1",@"offset":@0,@"count":@1}},
        @{@"label":@"native 成员接口 t0",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"native",
          @"params":@{@"type":@"0",@"source":@"1",@"offset":@0,@"count":@1}},
        @{@"label":@"native 成员接口 t1",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"native",
          @"params":@{@"type":@"1",@"source":@"1",@"offset":@0,@"count":@1}},
        @{@"label":@"guard_list 接口 web",@"path":@"/webcast/fansclub/guard_list/",@"channel":@"web",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"sec_anchor_id":self.anchorSecUID?:@"",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 守护排行 web",@"path":@"/webcast/fansclub/guard/ranklist/",@"channel":@"web",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"sec_anchor_id":self.anchorSecUID?:@"",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 守护排行 native",@"path":@"/webcast/fansclub/guard/ranklist/",@"channel":@"native",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"sec_anchor_id":self.anchorSecUID?:@"",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 守护名单 web",@"path":@"/webcast/fansclub/guard/list/",@"channel":@"web",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"sec_anchor_id":self.anchorSecUID?:@"",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 守护名单 native",@"path":@"/webcast/fansclub/guard/list/",@"channel":@"native",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"sec_anchor_id":self.anchorSecUID?:@"",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 星守护名单 web",@"path":@"/webcast/fansclub/star_guard/list/",@"channel":@"web",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"sec_anchor_id":self.anchorSecUID?:@"",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 星守护名单 native",@"path":@"/webcast/fansclub/star_guard/list/",@"channel":@"native",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"sec_anchor_id":self.anchorSecUID?:@"",@"count":@"1",@"offset":@"0"}},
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
        else if(backupOK)conclusion=@"club_user_list 双通道被拒，备用守护数据源可用，查询会自动走备用";
        else conclusion=@"双通道与备用数据源均被拒，疑似限流，稍后再试";
        if(!homeOK)conclusion=[conclusion stringByAppendingString:@"；homepage 也不通，查网络/登录态"];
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
        [weak webGet:item[@"path"] params:item[@"params"] channel:item[@"channel"] reply:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                NSString *st=[weak statusOf:body error:error];
                if([item[@"label"] hasPrefix:@"homepage"]){
                    NSString *club=ACClubName(body,0);
                    NSNumber *tot=ACStat(body,@[@"total_fans_count",@"total_member_count",@"member_count"],0);
                    homeOK=[st isEqual:@"0"]||[st isEqual:@"ok"];
                    [lines addObject:[NSString stringWithFormat:@"%@：%@（状态码 %@，团名 %@，总成员 %@）",
                        item[@"label"],[weak detectVerdict:st rows:homeOK?1:0],st,
                        club.length?club:@"未拿到",tot?ACFmt(tot):@"未拿到"]];
                }else if([item[@"backup"] boolValue]){
                    NSMutableArray *found=[weak extractFallback:body];
                    NSMutableArray *real=[weak extractRealRows:body];
                    BOOL ok=real.count>0&&([st isEqual:@"0"]||[st isEqual:@"ok"]);
                    backupOK=backupOK||ok;
                    [lines addObject:[NSString stringWithFormat:@"%@：%@（状态码 %@，可解析 %lu 位，未打码 %lu 位）",
                        item[@"label"],[weak detectVerdict:st rows:found.count],st,
                        (unsigned long)found.count,(unsigned long)real.count]];
                }else{
                    NSDictionary *sc=[weak maskScore:body];
                    NSInteger rows=[sc[@"rows"] integerValue];
                    BOOL ok=rows>0&&([st isEqual:@"0"]||[st isEqual:@"ok"]);
                    if([item[@"channel"] isEqual:@"web"])webOK=webOK||ok; else nativeOK=nativeOK||ok;
                    [lines addObject:[NSString stringWithFormat:@"%@：%@（状态码 %@，返回 %ld 行，未打码名 %ld、未打码号 %ld）",
                        item[@"label"],[weak detectVerdict:st rows:rows],st,(long)rows,
                        (long)[sc[@"unName"] integerValue],(long)[sc[@"unHandle"] integerValue]]];
                }
                weak.statusLabel.text=[NSString stringWithFormat:@"接口检测 %ld/%lu…",(long)idx,(unsigned long)items.count];
                ((void (^)(void))holder.firstObject)();
            });
        }];
    };
    [holder addObject:[step copy]];
    step();
}
- (void)copyDiag{
    NSMutableString *t=[NSMutableString stringWithFormat:@"查主播粉丝团诊断 %@\n输入: %@\n主播: %@ 抖音号:%@ uid尾号:%@\n团名: %@ 总成员:%@ 点亮:%@ 今日新增:%@\n接口状态:\n%@\n去重: 接口原始 %ld 位 -> 去重后 %lu 位（丢弃 %ld）\n脱敏探针: %@\n字段keys:\n%@\n",
        DyyinVersion,self.field.text?:@"",self.anchorName?:@"",self.anchorHandle?:@"",self.anchorUID.length>4?[self.anchorUID substringFromIndex:self.anchorUID.length-4]:@"",
        self.clubName?:@"",ACFmt(self.total),ACFmt(self.litCount),ACFmt(self.todayNew),
        [self.diag componentsJoinedByString:@"\n"],(long)self.rawTotal,
        (unsigned long)self.members.count,(long)self.dedupDropped,self.maskSummary?:@"未探",
        [self.fieldKeys componentsJoinedByString:@"\n"]];
    [t appendFormat:@"代次: %ld 丢弃过期回调: %ld 位成员: %lu 探针选用: %@\n",
        (long)self.queryGen,(long)self.droppedCallbacks,(unsigned long)self.members.count,self.maskSummary?:@"未探"];
    if(self.memberSource.length)[t appendFormat:@"成员来源: %@（备用数据源，非全量）\n",self.memberSource];
    NSInteger noID=0; for(NSDictionary *mm in self.members)if([mm[@"noValidID"] boolValue])noID++;
    [t appendFormat:@"资料补全统计: 原始%lu 有效UID%ld 有效sec%ld 无有效身份%ld 缓存命中%ld 实际请求%ld 成功%ld 失败%ld 身份不匹配%ld 接口脱敏%ld 已入队%ld/60\n",(unsigned long)self.members.count,(long)self.bfValidUID,(long)self.bfValidSec,(long)noID,(long)self.bfCacheHit,(long)self.bfRequested,(long)self.bfOK,(long)self.bfFail,(long)self.bfMismatch,(long)self.bfAPIMasked,(long)self.bfEnqueued];
    [t appendFormat:@"未补全分类: A无有效UID/sec=%ld B接口不支持/未请求=%ld C请求失败=%ld D接口返回脱敏=%ld E身份不匹配未关联=%ld F缓存命中=%ld\n",(long)noID,(long)MAX(0,(NSInteger)self.members.count-self.bfRequested-noID),(long)self.bfFail,(long)self.bfAPIMasked,(long)self.bfMismatch,(long)self.bfCacheHit];
    [t appendFormat:@"真名合并总计: 匹配%ld 位（真名池 %lu 行，来源明细见上方接口状态）\n",(long)self.mergeMatched,(unsigned long)self.realPool.count];
    {
        NSInteger mYes=0,mNo=0,mUnk=0,gYes=0,gNo=0,gUnk=0,mEv=0,gEv=0;
        for(NSDictionary *mm in self.members){
            NSString *ms=mm[@"memberState"]?:@"unknown",*gs=mm[@"guardianState"]?:@"unknown";
            if([ms isEqual:@"member"])mYes++; else if([ms isEqual:@"not_member"])mNo++; else mUnk++;
            if([gs isEqual:@"guardian"])gYes++; else if([gs isEqual:@"not_guardian"])gNo++; else gUnk++;
            if([mm[@"memberEvidence"] length])mEv++;
            if([mm[@"guardianEvidence"] length])gEv++;
        }
        [t appendFormat:@"会员/星守护命中: 专属会员 已加入%ld 未加入%ld 待确认%ld（证据字段命中%ld行） 星守护 已开通%ld 未开通%ld 待确认%ld（证据字段命中%ld行）\n",
            (long)mYes,(long)mNo,(long)mUnk,(long)mEv,(long)gYes,(long)gNo,(long)gUnk,(long)gEv];
    }
    if(self.rateLimited&&!self.members.count)
        [t appendString:@"结论: 探针试满全部组合仍无成员数据（各组合状态见上方），备用数据源亦无数据\n"];
    else if(!self.members.count&&self.total.longLongValue>0)
        [t appendString:@"成员为0原因: 接口未返回成员行（见上方探针/club_user_list状态），非全部加载完成\n"];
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
- (void)search{
    if(self.querying)return; // 查询进行中忽略重复点击，防旧分页与新查询互相覆盖
    NSString *input=[self.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!input.length)return;
    [self.view endEditing:YES];
    self.statusLabel.text=@"正在解析主播…";
    self.members=[NSMutableArray new]; self.diag=[NSMutableArray new]; self.fieldKeys=[NSMutableArray new]; self.rawTotal=0; self.dedupDropped=0;
    self.queryGen++; self.droppedCallbacks=0; self.emptyRetried=NO; self.awaitingRetry=NO; self.rateLimited=NO; self.offset=0; self.hasMore=YES; self.loading=NO; self.probed=NO; self.autoLimit=2000; self.pausedByLimit=NO; self.lastPageRaw=0; [self.backfillTried removeAllObjects]; [self.backfillQueue removeAllObjects]; self.bestPath=nil; self.bestParams=nil; self.bestType=@"1"; self.bestSource=@"1"; self.bestChannel=@"web"; self.maskSummary=@""; self.memberSource=@""; self.rosterSource=@""; self.fallbackTried=NO; self.bfOK=0; self.bfFail=0; self.bfNoID=0; self.bfEnqueued=0; self.bfCacheHit=0; self.bfRequested=0; self.bfMismatch=0; self.bfAPIMasked=0; self.bfValidUID=0; self.bfValidSec=0; self.bfIdentityTried=[NSMutableSet new]; self.realPool=[NSMutableDictionary new]; self.mergeTried=NO; self.mergeMatched=0; self.poolExpandTried=NO; self.t0Unmasked=NO; self.typeUnmasked=[NSMutableDictionary new]; self.typePoolAdded=[NSMutableDictionary new]; self.awaitingPageRetry=NO; self.pageRetryCount=0;
    self.total=self.litCount=self.todayNew=nil; self.clubName=@""; [self renderStats]; [self.tableView reloadData];
    [self setQuerying:YES];
    NSInteger gen=self.queryGen;
    self.service=[DyyinFansService new];
    __weak typeof(self) weak=self;
    [self.service resolveInput:input mode:DyyinFansInputAutomatic completion:^(id person,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen])return;
            if(error&&error.code==300&&[error.userInfo[@"DyyinFansCandidates"] isKindOfClass:NSArray.class]){
                NSArray *cands=error.userInfo[@"DyyinFansCandidates"];
                // 精确匹配优先：抖音号/昵称与输入完全一致的直接用
                NSDictionary *exact=nil;
                BOOL asciiInput=[input canBeConvertedToEncoding:NSASCIIStringEncoding];
                for(NSDictionary *c in cands){
                    // 1.0 ASCII 输入按抖音号严格校验：handle 必须完全一致，昵称一致不算（防串人）
                    BOOL ok=asciiInput?[ACStr(c[@"handle"]) caseInsensitiveCompare:input]==NSOrderedSame
                        :([ACStr(c[@"handle"]) caseInsensitiveCompare:input]==NSOrderedSame||
                          [ACStr(c[@"name"]) caseInsensitiveCompare:input]==NSOrderedSame);
                    if(ok){ exact=c; break; }
                }
                if(exact){ [weak acceptPerson:exact input:input picked:NO]; return; }
                UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"请选择主播" message:@"没找到与输入完全一致的账号，请确认头像与抖音号" preferredStyle:UIAlertControllerStyleActionSheet];
                for(NSDictionary *c in [cands subarrayWithRange:NSMakeRange(0,MIN(cands.count,(NSUInteger)8))]){
                    NSString *t=[NSString stringWithFormat:@"%@（抖音号 %@）",ACStr(c[@"name"]),ACStr(c[@"handle"])];
                    [sheet addAction:[UIAlertAction actionWithTitle:t style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ [weak acceptPerson:c input:input picked:YES]; }]];
                }
                [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                sheet.popoverPresentationController.sourceView=weak.field;
                sheet.popoverPresentationController.sourceRect=weak.field.bounds;
                [weak presentViewController:sheet animated:YES completion:nil];
                [weak setQuerying:NO];
                weak.statusLabel.text=@"请选择要查询的主播";
                return;
            }
            if(error||![person isKindOfClass:NSDictionary.class]){
                [weak setQuerying:NO]; weak.statusLabel.text=error.localizedDescription?:@"没找到这个主播"; return;
            }
            // 精确校验：纯抖音号/昵称输入时，解析结果必须一致，防止串人
            BOOL isLink=[input containsString:@"http"]||[input hasPrefix:@"uid:"]||[input hasPrefix:@"sec_uid:"];
            if(!isLink){
                NSString *h=ACStr(person[@"handle"]),*n=ACStr(person[@"name"]);
                // 1.0 ASCII 输入=抖音号，handle 必须完全一致否则停；非 ASCII 才允许昵称一致
                BOOL mismatch=[input canBeConvertedToEncoding:NSASCIIStringEncoding]
                    ?[h caseInsensitiveCompare:input]!=NSOrderedSame
                    :([h caseInsensitiveCompare:input]!=NSOrderedSame&&[n caseInsensitiveCompare:input]!=NSOrderedSame);
                if(mismatch){
                    [weak setQuerying:NO];
                    weak.statusLabel.text=[NSString stringWithFormat:@"解析结果与输入不一致（解析到 %@ · 抖音号 %@），已停止。请用准确抖音号或主页链接。",n,h];
                    return;
                }
            }
            weak.anchorUID=ACStr(person[@"uid"]); weak.anchorSecUID=ACStr(person[@"secUID"]);
            weak.anchorName=ACStr(person[@"name"]); weak.anchorHandle=ACStr(person[@"handle"]); weak.anchorRoom=ACStr(person[@"roomID"]);
            if(!weak.anchorUID.length){ [weak setQuerying:NO]; weak.statusLabel.text=@"主播资料不完整，换抖音号/链接试试"; return; }
            weak.statusLabel.text=[NSString stringWithFormat:@"%@ · 正在查粉丝团…",weak.anchorName];
            [weak loadHomepage];
        });
    }];
}
- (void)acceptPerson:(NSDictionary *)person input:(NSString *)input picked:(BOOL)picked{
    [self setQuerying:YES];
    // 1.0 全路径严格校验：ASCII 输入时抖音号必须完全一致，否则停（候选/别名字段匹配不算）
    if(!picked&&[input canBeConvertedToEncoding:NSASCIIStringEncoding]&&
       [ACStr(person[@"handle"]) caseInsensitiveCompare:input]!=NSOrderedSame){
        [self setQuerying:NO];
        self.statusLabel.text=[NSString stringWithFormat:@"解析结果与输入不一致（解析到 %@ · 抖音号 %@），已停止。请用准确抖音号或主页链接。",
            ACStr(person[@"name"]),ACStr(person[@"handle"])];
        return;
    }
    self.anchorUID=ACStr(person[@"uid"]); self.anchorSecUID=ACStr(person[@"secUID"]);
    self.anchorName=ACStr(person[@"name"]); self.anchorHandle=ACStr(person[@"handle"]); self.anchorRoom=ACStr(person[@"roomID"]);
    if(!self.anchorUID.length){ [self setQuerying:NO]; self.statusLabel.text=@"主播资料不完整，换抖音号/链接试试"; return; }
    self.statusLabel.text=[NSString stringWithFormat:@"%@ · 正在查粉丝团…",self.anchorName];
    [self loadHomepage];
}
- (void)renderStats{
    self.totalNum.text=ACFmt(self.total); self.litNum.text=ACFmt(self.litCount); self.todayNum.text=ACFmt(self.todayNew);
    self.totalCap.text=@"总成员";
    self.overviewLabel.text=[NSString stringWithFormat:@"粉丝团总览：%@",self.clubName.length?self.clubName:@"—"];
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
    return [st isEqual:@"20003"]||[st isEqual:@"-1011"]||[st isEqual:@"-1012"];
}
- (void)webFallback:(NSString *)path params:(NSDictionary *)params reply:(void (^)(id,NSError *))reply{
    // web 通道走 DyyinFansWebClient 同款签名通道（登录态 Cookie + msToken + a_bogus + 桌面 UA/Referer）：
    // 原理文件明确成员接口必须登录态+签名，旧裸 NSURLSession 无 Cookie 无签名必回 20003。
    // anchor_id 必须数字 uid（只传 sec_uid 拿脱敏列表）；sec_anchor_id 仅作附加参数。
    if(![self numericUID]){
        if(reply)reply(nil,[NSError errorWithDomain:@"DyyinClub" code:-3 userInfo:@{NSLocalizedDescriptionKey:@"没拿到主播数字 uid"}]);
        return;
    }
    NSMutableDictionary *p=[@{@"anchor_id":self.anchorUID,@"source":@"1"} mutableCopy];
    if(self.anchorSecUID.length)p[@"sec_anchor_id"]=self.anchorSecUID;
    [p addEntriesFromDictionary:params];
    if(![ACStr(p[@"source"]) length])[p removeObjectForKey:@"source"];
    // 诊断只记登录态/签名有无，不记 Cookie/token 值
    NSString *authLine=[NSString stringWithFormat:@"web通道: 登录态%@ 签名有(a_bogus+msToken) anchor_id数字uid:是",
        DyyinFansWebConnected()?@"有":@"无"];
    if(![self.diag containsObject:authLine])[self.diag addObject:authLine];
    if(!self.webClients)self.webClients=[NSMutableSet new];
    DyyinFansWebClient *client=[DyyinFansWebClient new];
    [self.webClients addObject:client]; // 每请求独立 client，homepage/guard 并发不互取消
    __weak typeof(self) weak=self;
    [client getLivePath:path params:p completion:^(id body,NSError *error){
        [weak.webClients removeObject:client];
        if(reply)reply(body,error);
    }];
}
- (void)webGet:(NSString *)path params:(NSDictionary *)params reply:(void (^)(id,NSError *))reply{
    // 原生登录通道只带 anchor_id/type/offset/count/source，web 参数会破坏登录态（err20003）
    NSMutableDictionary *native=[@{@"anchor_id":self.anchorUID,@"source":@"1"} mutableCopy];
    [native addEntriesFromDictionary:params];
    __weak typeof(self) weak=self;
    BOOL sent=DyyinLANativeGet(path,native,15,^(id body,NSError *error){
        if([weak loginFailed:body error:error])[weak webFallback:path params:params reply:reply];
        else if(reply)reply(body,error);
    },NULL);
    if(!sent)[self webFallback:path params:params reply:reply];
}
- (void)webGet:(NSString *)path params:(NSDictionary *)params channel:(NSString *)channel reply:(void (^)(id,NSError *))reply{
    if([channel isEqual:@"web"]){ [self webFallback:path params:params reply:reply]; return; }
    if([channel isEqual:@"native"]){
        NSMutableDictionary *native=[@{@"anchor_id":self.anchorUID} mutableCopy];
        if(self.anchorSecUID.length)native[@"sec_anchor_id"]=self.anchorSecUID; // 与星牌团名补查 members: 同款，缺此参数 native 易回 -11001
        [native addEntriesFromDictionary:params];
        if(![native[@"source"] length])[native removeObjectForKey:@"source"];
        BOOL sent=DyyinLANativeGet(path,native,15,^(id body,NSError *error){ if(reply)reply(body,error); },NULL);
        if(!sent&&reply)reply(nil,[NSError errorWithDomain:@"DyyinClub" code:-2 userInfo:nil]);
        return;
    }
    [self webGet:path params:params reply:reply];
}
- (NSDictionary *)webParams:(NSDictionary *)extra{ return extra; }
- (void)loadHomepage{
    if(![self numericUID]){ [self setQuerying:NO]; self.statusLabel.text=@"没拿到主播数字 uid，换主页链接试试"; return; }
    NSInteger gen=self.queryGen;
    if(!self.clubName.length){
        @try{ id saved=[DyyinPreferences() dictionaryForKey:@"dyyin.clubNameCache.v1"];
            NSString *cached=[saved isKindOfClass:NSDictionary.class]?ACStr(saved[self.anchorUID]):@"";
            if(ACValidClubName(cached)){ self.clubName=cached; [self renderStats]; }
        }@catch(__unused NSException *e){}
    }
    __weak typeof(self) weak=self;
    [self webGet:@"/webcast/fansclub/homepage/" params:[self webParams:@{}] reply:^(id body,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen])return;
            id hdata=[body isKindOfClass:NSDictionary.class]?body[@"data"]:nil;
            id ci=[hdata isKindOfClass:NSDictionary.class]?hdata[@"club_info"]:nil;
            [weak.diag addObject:[NSString stringWithFormat:@"homepage:%@",[weak statusOf:body error:error]]];
            if(ci)[weak applyStats:ci];
            if(!weak.anchorRoom.length){ NSNumber *rid=ACStat(body,@[@"room_id",@"roomId"],0); if(rid)weak.anchorRoom=rid.stringValue; }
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
                deep.count?[deep componentsJoinedByString:@" "]:@"无data",(long)added,weak.anchorRoom.length?@"有":@"无"]];
            if(added>0)[weak.diag addObject:[NSString stringWithFormat:@"真名合并: 来源homepage 真名行%ld 位（待成员加载后匹配）",(long)added]];
            [weak probeMask];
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
        NSString *line=[NSString stringWithFormat:@"club_info keys: %@ fans_name=%@ name=%@ club_name=%@",[[ci allKeys] componentsJoinedByString:@","],
            ACStr(ci[@"fans_name"]),ACStr(ci[@"name"]),ACStr(ci[@"club_name"])];
        if(![self.fieldKeys containsObject:line])[self.fieldKeys addObject:line]; }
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
        NSMutableSet *seen=[NSMutableSet new];
        for(NSDictionary *m in self.members)if([m[@"key"] length])[seen addObject:m[@"key"]];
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
                    [self.fieldKeys addObject:[NSString stringWithFormat:@"首行样本(字段:状态/长度) %@",[parts componentsJoinedByString:@" "]]];
                }
            }
            ACCollect(row,found,seen,0,[NSString stringWithFormat:@"idx:%ld-%lu",(long)self.offset,(unsigned long)i]);
        }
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
        NSDictionary *u=[row[@"user"] isKindOfClass:NSDictionary.class]?row[@"user"]:[row[@"user_info"] isKindOfClass:NSDictionary.class]?row[@"user_info"]:[row[@"member_info"] isKindOfClass:NSDictionary.class]?row[@"member_info"]:row;
        NSString *pn=ACNameFromUser(u); if(pn.length&&!ACMaskedValue(pn))unName++;
        if(ACValidHandle(ACHandleFromUser(u)))unHandle++;
        NSString *mv=ACStr(u[@"mystery_man"]); if(!mv.length)mv=@"(无)";
        mystery[mv]=@([mystery[mv] integerValue]+1);
    }
    return @{@"rows":@(rows),@"unName":@(unName),@"unHandle":@(unHandle),@"mystery":mystery};
}
- (void)probeMask{
    // 双路合并：名册以 type=1 全量为准（点亮+没点亮都显示），type=0/3 真名行入真名池
    // 按头像键合并填真名。探针瘦身（真机诊断：native 六组合全 -11001 白耗请求加重限流）：
    // web t0/t1/t3 先行，拿到 type=1 全量名册就不再试 native；native 仅 web 全失败
    // 或 web t1 拿不到全量时试 t0/t1 找全量。web t0 随机脱敏打码重试最多1次。
    // web t1 遇 10001/被拒不能当无数据回退 t0 非全量：等3s重试最多2次再判定。
    NSInteger gen=self.queryGen;
    NSArray *variants=@[
        @{@"label":@"web t0 s1",@"type":@"0",@"source":@"1",@"channel":@"web"},
        @{@"label":@"web t1 s1",@"type":@"1",@"source":@"1",@"channel":@"web"},
        @{@"label":@"web t3 s1",@"type":@"3",@"source":@"1",@"channel":@"web"},
        @{@"label":@"native t0 s1",@"type":@"0",@"source":@"1",@"channel":@"native"},
        @{@"label":@"native t1 s1",@"type":@"1",@"source":@"1",@"channel":@"native"},
    ];
    self.statusLabel.text=@"正在探脱敏变体…";
    __weak typeof(self) weak=self;
    __block NSInteger idx=0;
    __block id rosterBody=nil; __block NSDictionary *rosterVar=nil; __block double rosterScore=-1;
    __block id anyBody=nil; __block NSDictionary *anyVar=nil; __block double anyScore=-1;
    __block NSInteger rejectedCount=0; // 仅诊断计数，不停探、不跳组合
    __block NSInteger t0Try=0; // web t0 随机脱敏：打码时最多重试1次
    __block NSInteger webT1Retry=0; // web t1 限流/被拒：等3s重试最多2次
    __block BOOL webT1Exhausted=NO; // web t1 已判定无全量数据（重试耗尽或真无数据）
    __block BOOL poolReady=NO; // t0/t3 已拿到真名池
    NSMutableArray *holder=[NSMutableArray new];
    void (^finish)(void)=^{
        id body=rosterBody?:anyBody;
        NSDictionary *v=rosterVar?:anyVar;
        if(v){ weak.bestType=v[@"type"]; weak.bestSource=v[@"source"]; weak.bestChannel=v[@"channel"]; }
        BOOL fullRoster=rosterBody!=nil;
        weak.rosterSource=fullRoster?[NSString stringWithFormat:@"type=1全量名册（%@）",v[@"label"]?:@""]
                                     :[NSString stringWithFormat:@"%@名册（非全量，type=1无数据时兜底）",v[@"label"]?:@"默认"];
        weak.maskSummary=[NSString stringWithFormat:@"名册选用 %@（未打码比例 %.0f%%，真名池 %lu 行）",
            v[@"label"]?:@"默认",MAX(fullRoster?rosterScore:anyScore,0)*100,(unsigned long)weak.realPool.count];
        [weak.diag addObject:[NSString stringWithFormat:@"双路合并: %@，真名池 %lu 行",weak.rosterSource,(unsigned long)weak.realPool.count]];
        if(fullRoster)[weak.diag addObject:[NSString stringWithFormat:@"t1判定: 已拿到 type=1 全量名册（%@），不回退非全量",v[@"label"]?:@""]];
        else if(anyBody)[weak.diag addObject:[NSString stringWithFormat:@"t1判定: web t1%@后及 native t1 均无全量数据，才回退 %@ 非全量名册",webT1Exhausted?@"重试/判定":@"判定",v[@"label"]?:@"默认"]];
        else [weak.diag addObject:@"t1判定: 各组合均无成员数据，走备用数据源链"];
        if(body){
            NSInteger raw=0; NSMutableArray *found=[weak extract:body rawCount:&raw];
            [weak.members addObjectsFromArray:found]; weak.offset=raw; weak.hasMore=raw>=50; weak.lastPageRaw=raw; weak.lastOK=YES;
            [weak.tableView reloadData];
            [weak applyRealPool:@"type=0真名池/homepage/缓存池"];
            [weak expandRealPoolThenFetch];
            [weak enqueueMaskedBackfill];
            [weak updateLoadStatus];
            [weak setQuerying:NO]; // 首屏已出，允许再次查询；旧分页由代次拦截
            if(weak.hasMore&&!weak.pausedByLimit)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{ if(gen==weak.queryGen)[weak loadMembers]; });
        } else {
            // club_user_list 双通道无数据：先试参数变体，再走备用数据源链，不直接放弃
            [weak tryParamVariantsThenFallback];
        }
        [holder removeAllObjects];
    };
    void (^step)(void)=^{
        if(idx>=(NSInteger)variants.count){
            if(rejectedCount>0&&!rosterBody&&!anyBody){
                weak.rateLimited=YES;
                [weak.diag addObject:@"探针试满全部组合仍无成员数据（被拒组合见上方）"];
            }
            finish(); return;
        }
        NSDictionary *v=variants[idx++];
        NSDictionary *params=@{@"type":v[@"type"],@"source":v[@"source"],@"offset":@0,@"count":@100};
        [weak webGet:@"/webcast/fansclub/club_user_list/" params:params channel:v[@"channel"] reply:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                NSDictionary *sc=[weak maskScore:body];
                NSInteger rows=[sc[@"rows"] integerValue],un=[sc[@"unName"] integerValue],uh=[sc[@"unHandle"] integerValue];
                NSMutableArray *ms=[NSMutableArray new];
                for(NSString *k in sc[@"mystery"])[ms addObject:[NSString stringWithFormat:@"%@:%@",k,sc[@"mystery"][k]]];
                NSString *st=[weak statusOf:body error:error];
                BOOL isT0=[v[@"label"] isEqual:@"web t0 s1"];
                if(isT0)t0Try++;
                [weak.diag addObject:[NSString stringWithFormat:@"探针 %@%@:%@/%ld 未打码名%ld 号%ld mystery_man{%@}",
                    v[@"label"],isT0?[NSString stringWithFormat:@"(第%ld次)",(long)t0Try]:@"",st,(long)rows,(long)un,(long)uh,[ms componentsJoinedByString:@","]]];
                BOOL rejected=[@[@"10001",@"err10001",@"-11001",@"err-11001",@"20003",@"err20003",@"-1011",@"err-1011",@"-1012",@"err-1012"] containsObject:st];
                if(rejected)rejectedCount++; // 只计数；web t1 被拒另走下方重试判定
                BOOL isWebT1=[v[@"label"] isEqual:@"web t1 s1"];
                BOOL isNativeT1=[v[@"label"] isEqual:@"native t1 s1"];
                double score=rows>0?(un*2.0+uh)/(rows*3.0):0; // 按未打码比例打分
                BOOL isFull=[v[@"type"] isEqual:@"1"];
                if(rows>0&&score>anyScore){anyScore=score;anyBody=body;anyVar=v;}
                if(rows>0&&score>=0.5){ if(!weak.typeUnmasked)weak.typeUnmasked=[NSMutableDictionary new]; weak.typeUnmasked[v[@"type"]]=@YES; if(isT0)weak.t0Unmasked=YES; }
                if(rows>0&&!isFull){ // t0/t3 真名行入池，不作名册（已点亮为主，没点亮会缺）
                    NSInteger added=[weak ingestRealRows:[weak extractRealRows:body]];
                    if(added>0){ if(!weak.typePoolAdded)weak.typePoolAdded=[NSMutableDictionary new]; weak.typePoolAdded[v[@"type"]]=@([weak.typePoolAdded[v[@"type"]] integerValue]+added); poolReady=YES;
                        [weak.diag addObject:[NSString stringWithFormat:@"真名池: %@ 入池%ld 行",v[@"label"],(long)added]]; }
                }
                if(rows>0&&isFull&&score>rosterScore){rosterScore=score;rosterBody=body;rosterVar=v;}
                weak.statusLabel.text=[NSString stringWithFormat:@"探脱敏 %ld/%lu · %@ 未打码 %ld/%ld",(long)idx,(unsigned long)variants.count,v[@"label"],(long)un,(long)rows];
                if(isWebT1&&rows>0){
                    [weak.diag addObject:[NSString stringWithFormat:@"t1判定: web t1 有数据 %ld 行，使用 type=1 全量名册",(long)rows]];
                }
                if(isNativeT1){
                    [weak.diag addObject:rows>0?[NSString stringWithFormat:@"t1判定: native t1 有数据 %ld 行，使用 type=1 全量名册",(long)rows]
                                                :[NSString stringWithFormat:@"t1判定: native t1 无全量数据（状态%@）",st]];
                }
                if(isWebT1&&rows==0&&rejected&&webT1Retry<2){
                    // 10001/被拒不是真无数据：等3s重试同一 t1，最多2次，期间绝不回退 t0
                    webT1Retry++;
                    [weak.diag addObject:[NSString stringWithFormat:@"t1判定: web t1 状态%@ 被拒/限流，不算无数据，3s后重试（第%ld/2次）",st,(long)webT1Retry]];
                    weak.statusLabel.text=[NSString stringWithFormat:@"全量名册接口限流，3秒后重试（第%ld/2次）…",(long)webT1Retry];
                    idx--; // 重试同一 web t1 组合
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                        if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                        ((void (^)(void))holder.firstObject)();
                    });
                    return;
                }
                if(isWebT1&&rows==0){
                    webT1Exhausted=YES;
                    [weak.diag addObject:rejected?[NSString stringWithFormat:@"t1判定: web t1 重试2次后仍被拒/限流（状态%@），继续找全量，找不到才回退非全量",st]
                                                  :[NSString stringWithFormat:@"t1判定: web t1 真无数据（状态%@），继续找全量，找不到才回退非全量",st]];
                }
                if(isT0&&rows>0&&score<0.5&&t0Try<2){ // web t0 随机脱敏：最多重试1次，抓真名入池
                    [weak.diag addObject:[NSString stringWithFormat:@"web t0 打码，0.6s后重试1次（已试%ld次）",(long)t0Try]];
                    idx--; // 重试同一组合
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.6*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                        if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                        ((void (^)(void))holder.firstObject)();
                    });
                    return;
                }
                if(rosterBody&&rosterScore>=0.5){ finish(); return; } // t1 本身未打码，直接用 t1 全量
                if(rosterBody&&poolReady){ finish(); return; } // 双路齐了：t1 全量名册 + t0 真名池
                if([v[@"channel"] isEqual:@"web"]&&idx>=3&&rosterBody){
                    [weak.diag addObject:@"探针瘦身: web 已拿到 type=1 全量名册，跳过 native 组合"];
                    finish(); return;
                }
                if([v[@"channel"] isEqual:@"web"]&&idx>=3&&!rosterBody&&anyBody){
                    // 只有 t0/t3 非全量时不能直接回退：继续试 native t1 找全量
                    [weak.diag addObject:@"t1判定: web 未拿到全量名册，继续试 native 找 type=1 全量，不直接回退 t0/t3"];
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
    if(![body isKindOfClass:NSDictionary.class])return found;
    NSMutableSet *seen=[NSMutableSet new];
    ACCollectAllowNoLevel=YES;
    ACCollect(body[@"data"]?:body,found,seen,0,@"real");
    // 嵌套真名行用独立 seen：与打码成员行同键也不能被丢掉，入池靠头像键去重
    [self collectNestedReal:body found:found seen:[NSMutableSet new] depth:0];
    ACCollectAllowNoLevel=NO;
    NSMutableArray *rows=[NSMutableArray new];
    for(NSDictionary *m in found){
        if(ACMaskedValue(m[@"name"]?:@""))continue;
        if(self.anchorUID.length&&[m[@"uid"] isEqual:self.anchorUID])continue;
        if(self.anchorName.length&&[m[@"name"] isEqual:self.anchorName]&&![m[@"level"] integerValue])continue;
        [rows addObject:m];
    }
    return rows;
}
- (NSInteger)ingestRealRows:(NSArray *)rows{
    if(!self.realPool)self.realPool=[NSMutableDictionary new];
    NSInteger added=0;
    for(NSDictionary *m in rows){
        NSString *k=ACCanonicalKey(m[@"avatarKey"]?:@"");
        if(!k.length)continue;
        if(self.realPool[k]){ // 字段级非空覆盖：已有池行只补空字段，掩码/占位绝不覆盖明文
            NSMutableDictionary *ex=[self.realPool[k] mutableCopy]; BOOL ch=NO;
            if(ACPlaceholderValue(ex[@"name"]?:@"")&&!ACPlaceholderValue(m[@"name"]?:@"")){ex[@"name"]=m[@"name"];ch=YES;}
            if(!ACValidHandle(ex[@"handle"]?:@"")&&ACValidHandle(m[@"handle"]?:@"")){ex[@"handle"]=m[@"handle"];ch=YES;}
            if(ch){self.realPool[k]=ex;added++;}
            continue;
        }
        NSMutableDictionary *poolRow=[@{@"name":m[@"name"]?:@"",@"handle":m[@"handle"]?:@"",@"level":m[@"level"]?:@0} mutableCopy];
        for(NSString *rk in @[@"memberState",@"memberLevel",@"memberExpire",@"memberStart",@"memberTypeText",@"memberAnnual",@"memberEvidence",
                              @"guardianState",@"guardianLevel",@"guardianExpire",@"guardianStart",@"guardianDays",@"guardianTotalDays",@"guardianEvidence",@"guardianBadgeURL",@"memberBadgeURL"])
            if(m[rk])poolRow[rk]=m[rk]; // t0 真名行顺带会员/守护证据，合并回名册
        self.realPool[k]=poolRow;
        added++;
    }
    return added;
}
// 按头像键把真名池合并回打码成员行；匹配不上保持打码，不编造。
// 顺带查跨会话缓存（bfCache 以头像键存过往合并结果）。
- (NSInteger)applyRealPool:(NSString *)source{
    NSInteger matched=0; BOOL anyChanged=NO;
    for(NSUInteger i=0;i<self.members.count;i++){
        NSDictionary *m=self.members[i];
        NSString *k=ACCanonicalKey(m[@"avatarKey"]?:@"");
        if(!k.length)continue;
        NSDictionary *hit=self.realPool[k];
        if(![hit isKindOfClass:NSDictionary.class]){
            hit=[[self bfCacheDict] objectForKey:[@"av:" stringByAppendingString:k]];
            if([hit isKindOfClass:NSDictionary.class])self.realPool[k]=hit;
        }
        if(![hit isKindOfClass:NSDictionary.class])continue;
        NSMutableDictionary *row=[m mutableCopy];
        BOOL changed=NO,nameChanged=NO;
        if(ACMaskedValue(row[@"name"]?:@"")&&[hit[@"name"] length]&&!ACMaskedValue(hit[@"name"])){ row[@"name"]=hit[@"name"]; changed=YES; nameChanged=YES; }
        if(!ACValidHandle(row[@"handle"]?:@"")&&ACValidHandle(hit[@"handle"]?:@"")){ row[@"handle"]=hit[@"handle"]; changed=YES; nameChanged=YES; }
        // 会员/守护证据合并：池里有明确状态而名册待确认时补上，正证据覆盖负判定
        for(NSString *sk in @[@"memberState",@"guardianState"]){
            NSString *cur=row[sk]?:@"unknown",*poolState=hit[sk]?:@"unknown";
            BOOL poolPos=[poolState isEqual:@"member"]||[poolState isEqual:@"guardian"];
            if(poolPos&&![cur isEqual:poolState]){ row[sk]=poolState; changed=YES; }
            else if([cur isEqual:@"unknown"]&&![poolState isEqual:@"unknown"]){ row[sk]=poolState; changed=YES; }
        }
        for(NSString *rk in @[@"memberLevel",@"memberExpire",@"memberStart",@"memberTypeText",@"memberAnnual",
                              @"guardianLevel",@"guardianExpire",@"guardianStart",@"guardianDays",@"guardianTotalDays",@"guardianBadgeURL",@"memberBadgeURL"])
            if(hit[rk]&&!row[rk]){ row[rk]=hit[rk]; changed=YES; }
        if(!changed)continue;
        if([row[@"memberState"] isEqual:@"member"])row[@"member"]=@YES;
        if([row[@"guardianState"] isEqual:@"guardian"])row[@"guardian"]=@YES;
        self.members[i]=row; anyChanged=YES; if(nameChanged)matched++;
        NSMutableDictionary *cacheHit=[@{@"name":hit[@"name"]?:@"",@"handle":hit[@"handle"]?:@""} mutableCopy];
        for(NSString *rk in @[@"memberState",@"memberLevel",@"memberExpire",@"guardianState",@"guardianLevel",@"guardianExpire",@"guardianBadgeURL"])
            if(hit[rk])cacheHit[rk]=hit[rk];
        [[self bfCacheDict] setObject:cacheHit forKey:[@"av:" stringByAppendingString:k]];
        if(i<(NSUInteger)[self.tableView numberOfRowsInSection:0])
            [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]] withRowAnimation:UITableViewRowAnimationNone];
    }
    if(anyChanged){
        self.mergeMatched+=matched;
        [[self bfCacheDict] writeToFile:[self bfCachePath] atomically:YES];
        if(matched>0)[self.diag addObject:[NSString stringWithFormat:@"真名合并: 来源%@ 匹配%ld 位",source,(long)matched]];
    }
    return matched;
}
- (BOOL)hasMaskedMembers{
    for(NSDictionary *m in self.members)
        if(ACMaskedValue(m[@"name"]?:@"")||!ACValidHandle(m[@"handle"]?:@""))return YES;
    return NO;
}

// 真名池扩容（串行限速间隔0.6s，遇10001立即停链防风控）：t0 跳页探没点亮最优先（offset
// 3000/5000/8000/12000/16000/20000/30000，深处可能混入没点亮真名）；其次 t4（没点亮）/t3 首屏探，
// 任一 type 未打码≥50% 就分页入池（t3/t4 每 type 最多 5 页/入池 500 行）；再 t0 深分页 offset 100..1900；
// 参数变体删减后置（小 count/aid1128/t2/t5/s3/s4 已证无用或 502，删掉省请求防限流）；每步入池后立即套池。
// 扩容完再走守护/排行源，避免两条链并发加重风控。
- (void)crossMatchLibrary{ // 星牌缓存/主播库按头像键交叉：主播库条目含真名/真号/头像，零请求
    if(!self.realPool)self.realPool=[NSMutableDictionary new];
    @try{
        NSString *account=DyyinCurrentAccountID()?:@"";
        NSArray *entries=DyyinFansLibraryEntries(account);
        NSInteger added=0;
        for(NSDictionary *e in entries){
            NSString *name=ACStr(e[@"name"]),*handle=ACStr(e[@"handle"]);
            if(!name.length||ACMaskedValue(name))continue;
            NSString *k=ACAvatarKey(ACStr(e[@"avatarURL"]));
            if(!k.length||self.realPool[k])continue;
            self.realPool[k]=@{@"name":name,@"handle":ACValidHandle(handle)?handle:@"",@"level":@0};
            added++;
        }
        NSInteger matched=added>0?[self applyRealPool:@"主播库/星牌缓存头像交叉"]:0;
        [self.diag addObject:[NSString stringWithFormat:@"主播库交叉: 条目%lu 入池%ld 匹配%ld 池%lu行",
            (unsigned long)entries.count,(long)added,(long)matched,(unsigned long)self.realPool.count]];
    }@catch(NSException *e){
        [self.diag addObject:[NSString stringWithFormat:@"主播库交叉: 异常 %@",e.name?:@""]];
    }
}
- (NSString *)typePoolSummary{
    return [NSString stringWithFormat:@"真名池 t0入池%ld t3入池%ld t4入池%ld",
        (long)[self.typePoolAdded[@"0"] integerValue],(long)[self.typePoolAdded[@"3"] integerValue],(long)[self.typePoolAdded[@"4"] integerValue]];
}
- (void)expandRealPoolThenFetch{
    if(self.poolExpandTried||!self.members.count||![self hasMaskedMembers]){ [self fetchRealNameSources]; return; }
    self.poolExpandTried=YES;
    [self crossMatchLibrary];
    if(![self hasMaskedMembers]){ [self fetchRealNameSources]; return; }
    NSInteger gen=self.queryGen;
    NSMutableArray *steps=[NSMutableArray new];
    // 没点亮真名最优先：t0 跳页探深处（点亮人数之外可能混入没点亮成员），放扩容链最前面先拉
    for(NSNumber *off in @[@3000,@5000,@8000,@12000,@16000,@20000,@30000])
        [steps addObject:@{@"label":[NSString stringWithFormat:@"web t0 跳页%@探没点亮",off],@"type":@"0",@"source":@"1",@"offset":off,@"count":@100,@"page":@1}];
    [steps addObjectsFromArray:@[
        // t4（没点亮为主）首屏探未打码，未打码≥50% 立即分页入池；t3 同样
        @{@"label":@"web t4 首屏（没点亮）",@"type":@"4",@"source":@"1",@"offset":@0,@"count":@100},
        @{@"label":@"web t4 分页100",@"type":@"4",@"source":@"1",@"offset":@100,@"count":@100,@"page":@1},
        @{@"label":@"web t4 分页200",@"type":@"4",@"source":@"1",@"offset":@200,@"count":@100,@"page":@1},
        @{@"label":@"web t4 分页300",@"type":@"4",@"source":@"1",@"offset":@300,@"count":@100,@"page":@1},
        @{@"label":@"web t4 分页400",@"type":@"4",@"source":@"1",@"offset":@400,@"count":@100,@"page":@1},
        @{@"label":@"web t3 首屏",@"type":@"3",@"source":@"1",@"offset":@0,@"count":@100},
        @{@"label":@"web t3 分页100",@"type":@"3",@"source":@"1",@"offset":@100,@"count":@100,@"page":@1},
        @{@"label":@"web t3 分页200",@"type":@"3",@"source":@"1",@"offset":@200,@"count":@100,@"page":@1},
        @{@"label":@"web t3 分页300",@"type":@"3",@"source":@"1",@"offset":@300,@"count":@100,@"page":@1},
        @{@"label":@"web t3 分页400",@"type":@"3",@"source":@"1",@"offset":@400,@"count":@100,@"page":@1},
    ]];
    // t0 深分页：offset 100..1900 共 19 页（加探针首屏共 20 页/2000 行）
    for(NSInteger off=100;off<=1900;off+=100)
        [steps addObject:@{@"label":[NSString stringWithFormat:@"web t0 分页%ld",(long)off],@"type":@"0",@"source":@"1",@"offset":@(off),@"count":@100,@"page":@1}];
    // 参数变体删减后置省请求：小 count（count20/count1/count10）、aid1128（真机 502）、t2/t5（空/全打码）、
    // s3/s4（与首屏同批）已删；只留 source/room_id/删默认参数各 1 次对照
    [steps addObjectsFromArray:@[
        @{@"label":@"web t0 s0",@"type":@"0",@"source":@"0",@"offset":@0,@"count":@100},
        @{@"label":@"web t0 s2",@"type":@"0",@"source":@"2",@"offset":@0,@"count":@100},
        @{@"label":@"web t0 room_id",@"type":@"0",@"source":@"1",@"offset":@0,@"count":@100,@"room":@1},
        @{@"label":@"web t0 无device_platform",@"type":@"0",@"source":@"1",@"offset":@0,@"count":@100,@"extra":@{@"device_platform":@""}},
        @{@"label":@"web t0 无app_name",@"type":@"0",@"source":@"1",@"offset":@0,@"count":@100,@"extra":@{@"app_name":@""}},
        @{@"label":@"web t0 无live_id",@"type":@"0",@"source":@"1",@"offset":@0,@"count":@100,@"extra":@{@"live_id":@""}},
    ]];
    __weak typeof(self) weak=self;
    __block NSInteger idx=0;
    NSMutableArray *holder=[NSMutableArray new];
    void (^step)(void)=^{
        if(idx>=(NSInteger)steps.count||![weak hasMaskedMembers]||[weak.typePoolAdded[@"0"] integerValue]>=2800){ // 池满/无打码成员提前停
            [weak.diag addObject:[NSString stringWithFormat:@"真名池扩容: 结束，真名池 %lu 行，累计匹配 %ld 位，%@",
                (unsigned long)weak.realPool.count,(long)weak.mergeMatched,[weak typePoolSummary]]];
            [weak.diag addObject:[NSString stringWithFormat:@"真名来源汇总: 真名池 %lu 行 累计匹配 %ld 位 %@（逐项见上方扩容/homepage深挖/主播库交叉）",
                (unsigned long)weak.realPool.count,(long)weak.mergeMatched,[weak typePoolSummary]]];
            [holder removeAllObjects];
            [weak fetchRealNameSources];
            return;
        }
        NSDictionary *v=steps[idx++];
        if(v[@"page"]&&![weak.typeUnmasked[v[@"type"]] boolValue]&&!([v[@"type"] isEqual:@"0"]&&weak.t0Unmasked)){ // 该 type 从未未打码，分页也打码，跳过省请求
            [weak.diag addObject:[NSString stringWithFormat:@"真名池扩容: %@ 跳过（t%@ 未出现未打码）",v[@"label"],v[@"type"]]];
            ((void (^)(void))holder.firstObject)(); return;
        }
        NSInteger poolCap=[v[@"type"] isEqual:@"0"]?2800:500; // t0 跳页+深分页封顶 2800 行，t3/t4 封顶 500 行
        if(v[@"page"]&&[weak.typePoolAdded[v[@"type"]] integerValue]>=poolCap){
            [weak.diag addObject:[NSString stringWithFormat:@"真名池扩容: %@ 跳过（t%@ 入池已达%ld行）",v[@"label"],v[@"type"],(long)poolCap]];
            ((void (^)(void))holder.firstObject)(); return;
        }
        if(v[@"room"]&&(!weak.anchorRoom.length||[weak.anchorRoom isEqual:@"0"])){
            [weak.diag addObject:@"真名池扩容: web t0 room_id 跳过（homepage/解析未拿到 room_id）"];
            ((void (^)(void))holder.firstObject)(); return;
        }
        NSMutableDictionary *params=[@{@"type":v[@"type"],@"source":v[@"source"],@"offset":v[@"offset"],@"count":v[@"count"]} mutableCopy];
        if([v[@"extra"] isKindOfClass:NSDictionary.class])[params addEntriesFromDictionary:v[@"extra"]];
        if(v[@"room"])params[@"room_id"]=weak.anchorRoom;
        [weak webGet:@"/webcast/fansclub/club_user_list/" params:params channel:@"web" reply:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                NSDictionary *sc=[weak maskScore:body];
                NSInteger rows=[sc[@"rows"] integerValue],un=[sc[@"unName"] integerValue];
                double score=rows>0?(un*2.0+[sc[@"unHandle"] integerValue])/(rows*3.0):0;
                if(rows>0&&score>=0.5){ if(!weak.typeUnmasked)weak.typeUnmasked=[NSMutableDictionary new]; weak.typeUnmasked[v[@"type"]]=@YES; if([v[@"type"] isEqual:@"0"])weak.t0Unmasked=YES; }
                NSInteger added=[weak ingestRealRows:[weak extractRealRows:body]];
                if(added>0){ if(!weak.typePoolAdded)weak.typePoolAdded=[NSMutableDictionary new]; weak.typePoolAdded[v[@"type"]]=@([weak.typePoolAdded[v[@"type"]] integerValue]+added); }
                NSInteger matched=added>0?[weak applyRealPool:v[@"label"]]:0;
                [weak updateLoadStatus]; // 状态行实时刷真名合并/t0入池数
                NSString *st=[weak statusOf:body error:error];
                [weak.diag addObject:[NSString stringWithFormat:@"真名池扩容: %@ %@/%ld 未打码名%ld 入池%ld 匹配%ld 池%lu行",
                    v[@"label"],st,(long)rows,(long)un,(long)added,(long)matched,
                    (unsigned long)weak.realPool.count]];
                if([st isEqual:@"10001"]||[st isEqual:@"err10001"]){ // 限流立即停扩容链，不再叠请求
                    [weak.diag addObject:@"真名池扩容: 遇10001限流停链，剩余变体未试（防风控）"];
                    [weak.diag addObject:[NSString stringWithFormat:@"真名来源汇总: 真名池 %lu 行 累计匹配 %ld 位 %@（逐项见上方扩容/homepage深挖/主播库交叉）",
                        (unsigned long)weak.realPool.count,(long)weak.mergeMatched,[weak typePoolSummary]]];
                    [holder removeAllObjects];
                    [weak fetchRealNameSources];
                    return;
                }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.6*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                    if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                    ((void (^)(void))holder.firstObject)();
                });
            });
        }];
    };
    [holder addObject:[step copy]];
    step();
}
// 守护/排行真名源：web 签名通道与 native 各试一次，串行限量（count=50、间隔0.3s），
// 诊断逐源记录状态码/可解析行/未打码行/匹配数；无打码成员时提前停。
// 参数与仓内守护探针同款 room_id/anchor_id/sec_anchor_id/count/offset；
// guard_list 原裸调缺 room_id/sec_anchor_id 且 web err404，本轮带全参数双通道核对。
- (void)fetchRealNameSources{
    // 默认停用：真机诊断守护/排行源 web 全 404、native 全 -1011，10 请求白耗加重限流。
    // 接口检测里仍保留这些项，可手动测；确认可用后再恢复自动真名源。
    if(self.mergeTried)return;
    self.mergeTried=YES;
    if(self.members.count&&[self hasMaskedMembers])
        [self.diag addObject:@"真名源: 守护/排行默认停用（真机证 web404/native-1011，接口检测可手动测）"];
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
    self.statusLabel.text=self.rateLimited?@"接口暂时限流，成员拉不到，稍后再试（点按重试）":@"接口未返回成员，点按这里重试";
    [self.diag addObject:@"备用数据源全部无数据，结论仍为服务端拒绝"];
}
- (void)tryParamVariantsThenFallback{
    if(self.fallbackTried){ [self fallbackFailed]; return; }
    self.fallbackTried=YES;
    NSInteger gen=self.queryGen;
    __weak typeof(self) weak=self;
    NSMutableArray *steps=[NSMutableArray new];
    // 参数变体：解析主播已拿到 sec_uid 时，club_user_list 带 sec_anchor_id 各试一次（web/native）；
    // anchor_open_id 解析结果里没有，不试。证据：仓内守护名单参数含 sec_anchor_id。
    if(self.anchorSecUID.length){
        [steps addObject:@{@"label":@"club_user_list web+sec_anchor_id",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"web",
            @"params":@{@"type":@"1",@"source":@"1",@"offset":@0,@"count":@100,@"sec_anchor_id":self.anchorSecUID},@"source":@""}];
        [steps addObject:@{@"label":@"club_user_list native+sec_anchor_id",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"native",
            @"params":@{@"type":@"1",@"source":@"1",@"offset":@0,@"count":@100,@"sec_anchor_id":self.anchorSecUID},@"source":@""}];
    }else{
        [self.diag addObject:@"参数变体跳过：未拿到 sec_uid/anchor_open_id"];
    }
    // 备用数据源链：仓内 FansService 守护名单探针已有接口与参数
    // （room_id/anchor_id/sec_anchor_id/count=50/offset=0，原生登录通道），串行限量逐个试。
    NSDictionary *guardParams=@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",
        @"sec_anchor_id":self.anchorSecUID?:@"",@"count":@"50",@"offset":@"0"};
    for(NSArray *cand in @[@[@"守护排行",@"/webcast/fansclub/guard/ranklist/"],
                            @[@"守护名单",@"/webcast/fansclub/guard/list/"],
                            @[@"星守护名单",@"/webcast/fansclub/star_guard/list/"],
                            @[@"guard_list",@"/webcast/fansclub/guard_list/"]]){
        [steps addObject:@{@"label":cand[0],@"path":cand[1],@"channel":@"native",
            @"params":guardParams,@"source":cand[0]}];
    }
    __block NSInteger idx=0;
    NSMutableArray *holder=[NSMutableArray new];
    void (^step)(void)=^{
        if(idx>=(NSInteger)steps.count){ [weak fallbackFailed]; [holder removeAllObjects]; return; }
        NSDictionary *item=steps[idx++];
        weak.statusLabel.text=[NSString stringWithFormat:@"成员接口被拒，尝试备用数据源 %@…",item[@"label"]];
        [weak webGet:item[@"path"] params:item[@"params"] channel:item[@"channel"] reply:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                if([weak staleGen:gen]){ [holder removeAllObjects]; return; }
                NSString *st=[weak statusOf:body error:error];
                NSMutableArray *found=[NSMutableArray new]; NSInteger raw=0;
                if([item[@"source"] length]){
                    found=[weak extractFallback:body]; raw=found.count;
                }else{
                    found=body&&!error?[weak extract:body rawCount:&raw]:[NSMutableArray new];
                }
                [weak.diag addObject:[NSString stringWithFormat:@"备用 %@:%@/%ld 位",item[@"label"],st,(long)found.count]];
                if(found.count){
                    [weak.members addObjectsFromArray:found];
                    weak.memberSource=item[@"source"];
                    weak.hasMore=NO; weak.awaitingRetry=NO; weak.lastOK=YES;
                    [weak.tableView reloadData];
                    [weak updateLoadStatus];
                    [weak setQuerying:NO];
                    [holder removeAllObjects];
                    return;
                }
                ((void (^)(void))holder.firstObject)();
            });
        }];
    };
    [holder addObject:[step copy]];
    step();
}
- (void)updateLoadStatus{
    if(self.memberSource.length&&self.members.count){
        self.statusLabel.text=[NSString stringWithFormat:@"已加载 %lu 位 · 成员来自%@（非全量，club_user_list 被拒时备用）",
            (unsigned long)self.members.count,self.memberSource]; return;
    }
    if(!self.hasMore&&!self.members.count&&self.total.longLongValue>0)self.awaitingRetry=YES;
    if(self.awaitingRetry&&!self.members.count){
        self.statusLabel.text=self.rateLimited?@"接口暂时限流，成员拉不到，稍后再试（点按重试）":@"接口未返回成员，点按这里重试"; return;
    }
    if(self.awaitingPageRetry){
        self.statusLabel.text=[NSString stringWithFormat:@"接口限流，已加载 %lu 位，点按继续",(unsigned long)self.members.count]; return;
    }
    self.pausedByLimit=self.hasMore&&(NSInteger)self.members.count>=self.autoLimit;
    NSString *src=self.rosterSource.length?[NSString stringWithFormat:@" · %@ · 真名合并%ld位 · %@",self.rosterSource,(long)self.mergeMatched,[self typePoolSummary]]:@"";
    if(self.pausedByLimit)
        self.statusLabel.text=[NSString stringWithFormat:@"已加载 %lu 位 · 本页 %ld 位 · 已暂停自动加载，点按这里继续%@",(unsigned long)self.members.count,(long)self.lastPageRaw,src];
    else if(self.hasMore)
        self.statusLabel.text=[NSString stringWithFormat:@"已加载 %lu 位 · 本页 %ld 位 · %@，继续拉取…%@",(unsigned long)self.members.count,(long)self.lastPageRaw,self.lastOK?@"状态正常":@"状态异常",src];
    else
        self.statusLabel.text=[NSString stringWithFormat:@"已加载 %lu 位 · 全部加载完成%@",(unsigned long)self.members.count,src];
}
- (void)statusTapped{
    if(self.awaitingRetry&&!self.members.count){
        self.awaitingRetry=NO; self.emptyRetried=NO; self.rateLimited=NO; self.offset=0; self.hasMore=YES; self.fallbackTried=NO; self.memberSource=@""; self.rosterSource=@"";
        self.statusLabel.text=@"正在重试…（限流时建议隔1分钟再试）";
        [self setQuerying:YES];
        [self probeMask]; return;
    }
    if(self.awaitingPageRetry){
        self.awaitingPageRetry=NO; self.pageRetryCount=0; self.rateLimited=NO;
        self.statusLabel.text=@"继续加载…";
        [self loadMembers]; return;
    }
    if(!self.pausedByLimit)return;
    self.autoLimit+=2000; self.pausedByLimit=NO;
    self.statusLabel.text=@"继续加载…";
    [self loadMembers];
}
- (void)loadMembers{
    if(self.loading||!self.hasMore||self.pausedByLimit)return;
    self.loading=YES;
    NSInteger gen=self.queryGen;
    __weak typeof(self) weak=self;
    NSDictionary *params=[self webParams:@{@"type":self.bestType?:@"1",@"source":self.bestSource?:@"1",@"offset":@(self.offset),@"count":@100}];
    [self webGet:@"/webcast/fansclub/club_user_list/" params:params channel:self.bestChannel?:@"auto" reply:^(id body,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([weak staleGen:gen])return; // 旧查询分页不追加到新列表（loading 已由新查询重置）
            NSInteger raw=0;
            NSMutableArray *found=body&&!error?[weak extract:body rawCount:&raw]:[NSMutableArray new];
            NSString *pageStatus=[weak statusOf:body error:error];
            [weak.diag addObject:[NSString stringWithFormat:@"club_user_list:%@/%ld",pageStatus,(long)raw]];
            if(raw==0&&([pageStatus isEqual:@"10001"]||[pageStatus isEqual:@"err10001"])){
                // 分页限流：不推进 offset、不报全部完成；等3s自动重试该页最多3次
                weak.loading=NO; weak.hasMore=YES; weak.lastOK=NO; weak.rateLimited=YES;
                if(weak.pageRetryCount<3){
                    weak.pageRetryCount++;
                    [weak.diag addObject:[NSString stringWithFormat:@"分页限流10001，3s后自动重试该页（第%ld/3次）",(long)weak.pageRetryCount]];
                    weak.statusLabel.text=[NSString stringWithFormat:@"接口限流，已加载 %lu 位，3秒后自动重试…",(unsigned long)weak.members.count];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                        if(gen==weak.queryGen&&!weak.awaitingPageRetry)[weak loadMembers];
                    });
                }else{
                    weak.awaitingPageRetry=YES;
                    [weak.diag addObject:@"分页限流10001自动重试3次仍失败，等待点按继续（非全部完成）"];
                    [weak updateLoadStatus];
                }
                return;
            }
            weak.pageRetryCount=0; weak.awaitingPageRetry=NO;
            [weak.members addObjectsFromArray:found];
            [weak ingestRealRows:[weak extractRealRows:body]];
            [weak applyRealPool:@"真名池"];
            weak.offset+=raw; weak.loading=NO;
            weak.hasMore=raw>=50; weak.lastPageRaw=raw; weak.lastOK=body&&!error;
            if(!weak.members.count&&raw==0&&weak.total.longLongValue>0){
                weak.hasMore=NO; weak.awaitingRetry=YES;
                [weak.diag addObject:@"club_user_list返回0行但总成员>0，等待点按重试"];
            }
            [weak.tableView reloadData];
            [weak enqueueMaskedBackfill];
            [weak updateLoadStatus];
            if(weak.hasMore&&!weak.pausedByLimit)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.5*NSEC_PER_SEC)),
                dispatch_get_main_queue(),^{ if(gen==weak.queryGen)[weak loadMembers]; });
        });
    }];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{ return self.members.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip{
    DyyinFansRowCell *cell=[t dequeueReusableCellWithIdentifier:@"relation" forIndexPath:ip];
    NSDictionary *m=self.members[ip.row];
    NSString *realHandle=ACValidHandle(m[@"handle"]?:@"")?m[@"handle"]:([m[@"lit"] boolValue]?@"未公开（未匹配真名）":@"未公开（接口脱敏）"); // 状态拆分 API_MASKED/UNMATCHED
    NSMutableDictionary *entry=[@{@"id":m[@"uid"]?:@"",@"name":m[@"name"]?:@"",@"handle":realHandle,@"avatarURL":m[@"avatar"]?:@""} mutableCopy];
    if([m[@"payLevel"] integerValue]>=0)entry[@"payLevel"]=m[@"payLevel"];
    if([m[@"payDiamondMin"] longLongValue]>0)entry[@"payDiamondMin"]=m[@"payDiamondMin"];
    if([m[@"payDiamondMax"] longLongValue]>0)entry[@"payDiamondMax"]=m[@"payDiamondMax"];
    if([m[@"payDiamond"] longLongValue]>0)entry[@"payDiamond"]=m[@"payDiamond"]; // 金额行：约x~y万钻（约x~y万元），RowCell已排版
    NSMutableDictionary *row=[@{@"entry":entry,@"clubName":self.clubName?:@"",@"clubState":@"joined",@"clubLevel":m[@"level"]?:@0,
        @"light":m[@"litKnown"]&&![m[@"litKnown"] boolValue]?@"":([m[@"lit"] boolValue]?@"lit":@"unlit"),
        @"memberState":m[@"memberState"]?:([m[@"member"] boolValue]?@"member":@"unknown"),
        @"guardianState":m[@"guardianState"]?:([m[@"guardian"] boolValue]?@"guardian":@"unknown"),
        @"levelTextAlways":@YES} mutableCopy]; // 粉丝团行无徽章图标，等级文字直接显示
    for(NSString *rk in @[@"memberLevel",@"memberExpire",@"memberStart",@"memberTypeText",@"memberAnnual",
                          @"guardianLevel",@"guardianExpire",@"guardianStart",@"guardianDays",@"guardianTotalDays",@"guardianBadgeURL",@"memberBadgeURL"])
        if(m[rk])row[rk]=m[rk];
    [cell configureRelation:row];
    return cell;
}
- (NSString *)bfCachePath{
    NSString *dir=[NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject stringByAppendingPathComponent:@"dyyin"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"memberNameCache.v1.plist"];
}
- (NSMutableDictionary *)bfCacheDict{
    if(!self.bfCache){ NSDictionary *d=[NSDictionary dictionaryWithContentsOfFile:[self bfCachePath]];
        self.bfCache=[d isKindOfClass:NSDictionary.class]?[d mutableCopy]:[NSMutableDictionary new]; }
    return self.bfCache;
}
- (void)applyBackfill:(NSDictionary *)hit key:(NSString *)key{
    NSString *name=ACStr(hit[@"name"]),*handle=ACStr(hit[@"handle"]);
    for(NSUInteger i=0;i<self.members.count;i++){
        if(![self.members[i][@"key"] isEqual:key])continue;
        NSMutableDictionary *m=[self.members[i] mutableCopy];
        if(name.length&&!ACMaskedValue(name))m[@"name"]=name; // 字段独立合并，脱敏不覆盖真实
        if(ACValidHandle(handle))m[@"handle"]=handle;
        if(ACStr(hit[@"avatar"]).length)m[@"avatar"]=hit[@"avatar"];
        if(ACNumericUID(ACStr(hit[@"uid"])))m[@"uid"]=hit[@"uid"];
        if(ACValidSecUID(ACStr(hit[@"secUID"])))m[@"secUID"]=hit[@"secUID"];
        self.members[i]=m;
        if(i<(NSUInteger)[self.tableView numberOfRowsInSection:0])
            [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]] withRowAnimation:UITableViewRowAnimationNone];
        break;
    }
}
- (void)enqueueBackfillFor:(NSDictionary *)m{
    BOOL masked=ACMaskedValue(m[@"name"]?:@"")||!ACValidHandle(m[@"handle"]?:@"");
    if(!masked)return;
    NSString *key=m[@"key"]?:@""; if(!key.length||[self.backfillTried containsObject:key])return;
    NSString *sec=m[@"secUID"]?:@"";
    BOOL secOK=ACValidSecUID(sec); if(secOK)self.bfValidSec++;
    // 数字 uid 候选：uid 本身 + id/webcast_uid/user_open_id 等未脱敏字段（altUIDs 解析时已筛）
    NSMutableArray *uids=[NSMutableArray new];
    if(ACNumericUID(m[@"uid"]?:@""))[uids addObject:m[@"uid"]];
    for(NSString *u in (m[@"altUIDs"]?:@[]))if(ACNumericUID(u)&&![uids containsObject:u])[uids addObject:u]; if(uids.count)self.bfValidUID++;
    // 本地缓存命中直接填，不发请求（跨会话复用；任一标识键命中即可）
    NSMutableArray *cacheKeys=[NSMutableArray new];
    if(secOK)[cacheKeys addObject:sec];
    [cacheKeys addObjectsFromArray:uids];
    for(NSString *ck in cacheKeys){
        NSDictionary *hit=[[self bfCacheDict] objectForKey:ck];
        if([hit isKindOfClass:NSDictionary.class]){ [self.backfillTried addObject:key]; self.bfCacheHit++; self.bfOK++; [self applyBackfill:hit key:key]; return; }
    }
    if(!secOK&&!uids.count){ // 解除硬短路：先查本地历史池/缓存（头像键），命中直接填；未命中记UNMATCHED退避，不发无效请求
        NSString *ak=ACCanonicalKey(m[@"avatarKey"]?:@"");
        NSDictionary *hit=ak.length?self.realPool[ak]:nil;
        if(![hit isKindOfClass:NSDictionary.class]&&ak.length)hit=[[self bfCacheDict] objectForKey:[@"av:" stringByAppendingString:ak]];
        [self.backfillTried addObject:key];
        if([hit isKindOfClass:NSDictionary.class]&&!ACPlaceholderValue(hit[@"name"]?:@"")){ self.bfOK++; [self applyBackfill:hit key:key]; }
        else self.bfNoID++;
        return;
    }
    NSString *identKey=secOK?sec:uids.firstObject;
    if([self.bfIdentityTried containsObject:identKey])return; // 同身份不重复请求
    if(self.bfEnqueued>=60)return; // 本轮回填网络请求上限60，防风控；不标记已试，诊断计数可见
    [self.bfIdentityTried addObject:identKey];
    [self.backfillTried addObject:key];
    self.bfEnqueued++;
    NSMutableArray *inputs=[NSMutableArray new];
    if(secOK)[inputs addObject:[@"sec_uid:" stringByAppendingString:sec]];
    for(NSString *u in uids)[inputs addObject:[@"uid:" stringByAppendingString:u]]; // 逐个候选 uid 试，失败换下一个
    [self.backfillQueue addObject:@{@"key":key,@"inputs":inputs,@"cacheKey":secOK?sec:uids.firstObject,@"reqSec":secOK?sec:@"",@"reqUIDs":uids,@"gen":@(self.queryGen)}];
    [self pumpBackfill];
}
- (void)enqueueMaskedBackfill{ // 首屏全部打码行主动入队（网络请求上限60），不只等 willDisplay、不只扫前60行
    for(NSDictionary *m in self.members)[self enqueueBackfillFor:m];
}
- (void)tableView:(UITableView *)t willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip{
    if(ip.row>=(NSInteger)self.members.count)return;
    [self enqueueBackfillFor:self.members[ip.row]];
}
- (void)pumpBackfill{
    while(self.backfillActive<3&&self.backfillQueue.count){
        NSDictionary *job=self.backfillQueue.firstObject; [self.backfillQueue removeObjectAtIndex:0];
        self.backfillActive++;
        DyyinFansService *svc=[DyyinFansService new]; [self.backfillServices addObject:svc];
        __weak typeof(self) weak=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((0.25*self.backfillActive+MIN(self.bfFail,8)*0.2)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            [weak runBackfill:job svc:svc index:0];
        });
    }
}
- (void)runBackfill:(NSDictionary *)job svc:(DyyinFansService *)svc index:(NSUInteger)idx{
    NSArray *inputs=job[@"inputs"];
    if(idx>=inputs.count){ self.backfillActive--; [self.backfillServices removeObject:svc]; self.bfFail++; [self pumpBackfill]; return; }
    __weak typeof(self) weak=self;
    [svc resolveInput:inputs[idx] mode:DyyinFansInputAutomatic completion:^(id person,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if([job[@"gen"] integerValue]!=weak.queryGen){ // 旧查询回填不写新列表
                weak.backfillActive--; [weak.backfillServices removeObject:svc]; weak.droppedCallbacks++; [weak pumpBackfill]; return;
            }
            weak.bfRequested++;
            NSString *name=[person isKindOfClass:NSDictionary.class]?ACStr(person[@"name"]):@"";
            NSString *handle=[person isKindOfClass:NSDictionary.class]?ACStr(person[@"handle"]):@"";
            NSString *rUID=[person isKindOfClass:NSDictionary.class]?ACStr(person[@"uid"]):@"";
            NSString *rSec=[person isKindOfClass:NSDictionary.class]?ACStr(person[@"secUID"]):@"";
            BOOL idMatch=YES;
            if(ACNumericUID(rUID)&&[job[@"reqUIDs"] count]&&![job[@"reqUIDs"] containsObject:rUID])idMatch=NO;
            if(ACValidSecUID(rSec)&&ACStr(job[@"reqSec"]).length&&![rSec isEqual:job[@"reqSec"]])idMatch=NO;
            if([person isKindOfClass:NSDictionary.class]&&!idMatch){ weak.bfMismatch++; [weak runBackfill:job svc:svc index:idx+1]; return; } // 串号丢弃
            BOOL got=(name.length&&!ACMaskedValue(name))||ACValidHandle(handle);
            if([person isKindOfClass:NSDictionary.class]&&!got&&(ACMaskedValue(name)||ACMaskedValue(handle)))weak.bfAPIMasked++;
            if(got){
                weak.backfillActive--; [weak.backfillServices removeObject:svc]; weak.bfOK++;
                NSDictionary *hit=@{@"name":ACMaskedValue(name)?@"":(name?:@""),@"handle":ACValidHandle(handle)?handle:@"",@"avatar":ACStr(person[@"avatar"])?:@"",@"uid":ACNumericUID(rUID)?rUID:@"",@"secUID":ACValidSecUID(rSec)?rSec:@""};
                [[weak bfCacheDict] setObject:hit forKey:job[@"cacheKey"]];
                [[weak bfCacheDict] writeToFile:[weak bfCachePath] atomically:YES];
                [weak applyBackfill:hit key:job[@"key"]];
                [weak pumpBackfill];
            }else{
                [weak runBackfill:job svc:svc index:idx+1]; // sec 失败再试 uid
            }
        });
    }];
}

@end

UIViewController *DyyinAnchorClubController(void){ return [DyyinAnchorClubVC new]; }
