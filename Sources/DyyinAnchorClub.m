// 查主播粉丝团（1.0 成员金额行修复）：按原理文件——数字uid + live.douyin.com club_user_list web参数。
#import "DyyinAnchorClub.h"
#import "DyyinFansService.h"
#import "DyyinLiveAnalysisNative.h"
#import "DyyinFansRowCell.h"
#import "DyyinCore.h"
#import <objc/message.h>

static NSString *ACStr(id v){ if([v isKindOfClass:NSString.class])return v; if([v isKindOfClass:NSNumber.class])return [v stringValue]; return @""; }
static id ACFirst(NSDictionary *d, NSArray *keys){ if(![d isKindOfClass:NSDictionary.class])return nil; for(NSString *k in keys){ id v=d[k]; if(v&&v!=NSNull.null)return v; } return nil; }
static NSNumber *ACNum(id v){ if([v isKindOfClass:NSNumber.class])return v; if([v isKindOfClass:NSString.class]&&[v length])return @([v longLongValue]); return nil; }
static NSString *ACFmt(NSNumber *n){ if(!n)return @"—"; NSNumberFormatter *f=[NSNumberFormatter new]; f.numberStyle=NSNumberFormatterDecimalStyle; return [f stringFromNumber:n]?:n.stringValue; }

// 真名/真号统一提取：解析层与脱敏探针共用，保证探针判未打码、页面就显示真值。
// 打码判定认任意星号（***、**、单* 都是脱敏形态），不再只认 ***。
static BOOL ACMaskedValue(NSString *v){ return [v containsString:@"*"]||[v containsString:@"＊"]; }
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
static NSString *ACHandleFromUser(NSDictionary *user){
    NSString *placeholder=@"";
    for(NSString *k in @[@"unique_id",@"display_id",@"special_id",@"short_id",@"web_rid",@"uniqueID"]){
        NSString *v=[ACStr(user[k]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if(ACValidHandle(v))return v;
        if(v.length&&!placeholder.length)placeholder=v;
    }
    return placeholder; // 只剩脱敏占位时原样返回，显示层转「未公开（已脱敏）」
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
    NSString *uid0=ACStr(ACFirst(user,@[@"id_str",@"uid",@"user_id",@"id"]));
    NSString *handle0=ACHandleFromUser(user);
    if(name.length&&((level&&level.integerValue>0)||ACCollectAllowNoLevel)){
        NSString *uid=uid0;
        NSString *sec=ACStr(ACFirst(user,@[@"sec_uid",@"sec_user_id",@"secUID",@"secUid"]));
        NSString *avatar0=@"";
        id av0=ACFirst(user,@[@"avatar_thumb",@"avatar_medium",@"avatar_larger",@"avatar"]);
        if([av0 isKindOfClass:NSDictionary.class]){ id list=ACFirst(av0,@[@"url_list",@"urlList"]); if([list isKindOfClass:NSArray.class]&&[list count])avatar0=ACStr(list[0]); }
        else avatar0=ACStr(av0);
        // 去重键：sec_uid > 真实uid > 头像 > 真实抖音号 > 页内索引（脱敏111111/N***不再塌缩）
        NSString *key=nil;
        if(sec.length&&![sec isEqual:@"111111"])key=[@"sec:" stringByAppendingString:sec];
        else if(uid.length&&![uid isEqual:@"111111"])key=[@"uid:" stringByAppendingString:uid];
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
            BOOL isMember=[ACFirst(club,@[@"is_member",@"isMember"]) boolValue]||[ACNum(ACFirst(club,@[@"subscribe_level",@"member_level"])) integerValue]>0;
            BOOL isGuardian=[ACNum(ACFirst(club,@[@"user_guard_status",@"guard_status"])) integerValue]>0;
            [out addObject:@{@"name":name,@"uid":uid,@"key":key,@"secUID":sec,@"payLevel":payLevel?:@(-1),
                @"payDiamondMin":payMin?:@0,
                @"payDiamondMax":payMax?:@0,
                @"payDiamond":ACNum(ACFirst(user,@[@"total_recharge_diamond_count",@"totalRechargeDiamondCount"]))?:@0,
                @"member":@(isMember),@"guardian":@(isGuardian),
                @"handle":handle0,
                @"fans":ACNum(ACFirst(user,@[@"follower_count",@"fans_count",@"followerCount"]))?:@0,
                @"level":level?:@0,@"lit":@(lit),@"litKnown":@(litKnown),@"avatar":avatar,@"admin":@(admin)}];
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
@property(nonatomic,strong) UIButton *detectBtn; @property(nonatomic) BOOL detecting; @property(nonatomic,copy) NSString *lastDetectText;
@property(nonatomic,copy) NSString *memberSource; @property(nonatomic) BOOL fallbackTried;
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
    __weak typeof(self) weak=self;
    [self.service resolveInput:input mode:DyyinFansInputAutomatic completion:^(id person,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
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
    NSMutableArray *lines=[NSMutableArray new];
    __block BOOL webOK=NO,nativeOK=NO,homeOK=NO,backupOK=NO;
    NSArray *items=@[
        @{@"label":@"homepage 接口",@"path":@"/webcast/fansclub/homepage/",@"channel":@"web",@"params":@{}},
        @{@"label":@"web 成员接口 t1",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"web",
          @"params":@{@"type":@"1",@"source":@"1",@"offset":@0,@"count":@1}},
        @{@"label":@"native 成员接口 t0",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"native",
          @"params":@{@"type":@"0",@"source":@"1",@"offset":@0,@"count":@1}},
        @{@"label":@"native 成员接口 t1",@"path":@"/webcast/fansclub/club_user_list/",@"channel":@"native",
          @"params":@{@"type":@"1",@"source":@"1",@"offset":@0,@"count":@1}},
        @{@"label":@"guard_list 接口",@"path":@"/webcast/fansclub/guard_list/",@"channel":@"web",
          @"params":@{@"offset":@0,@"count":@1}},
        @{@"label":@"备用 守护排行",@"path":@"/webcast/fansclub/guard/ranklist/",@"channel":@"native",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"sec_anchor_id":self.anchorSecUID?:@"",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 守护名单",@"path":@"/webcast/fansclub/guard/list/",@"channel":@"native",@"backup":@YES,
          @"params":@{@"room_id":self.anchorRoom.length?self.anchorRoom:@"0",@"sec_anchor_id":self.anchorSecUID?:@"",@"count":@"1",@"offset":@"0"}},
        @{@"label":@"备用 星守护名单",@"path":@"/webcast/fansclub/star_guard/list/",@"channel":@"native",@"backup":@YES,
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
                    BOOL ok=found.count>0&&([st isEqual:@"0"]||[st isEqual:@"ok"]);
                    backupOK=backupOK||ok;
                    [lines addObject:[NSString stringWithFormat:@"%@：%@（状态码 %@，可解析 %lu 位）",
                        item[@"label"],[weak detectVerdict:st rows:found.count],st,(unsigned long)found.count]];
                }else if([item[@"label"] hasPrefix:@"guard"]){
                    [lines addObject:[NSString stringWithFormat:@"%@：%@（状态码 %@）",
                        item[@"label"],[weak detectVerdict:st rows:0],st]];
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
    if(self.rateLimited&&!self.members.count)
        [t appendString:@"结论: 疑似限流（web+native 双通道均被拒 -11001/20003），成员接口被服务端拒绝，非代码丢弃\n"];
    else if(!self.members.count&&self.total.longLongValue>0)
        [t appendString:@"成员为0原因: 接口未返回成员行（见上方探针/club_user_list状态），非全部加载完成\n"];
    UIPasteboard.generalPasteboard.string=t;
    self.statusLabel.text=@"诊断已复制";
}
- (void)search{
    NSString *input=[self.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!input.length)return;
    [self.view endEditing:YES];
    self.statusLabel.text=@"正在解析主播…";
    self.members=[NSMutableArray new]; self.diag=[NSMutableArray new]; self.fieldKeys=[NSMutableArray new]; self.rawTotal=0; self.dedupDropped=0;
    self.queryGen++; self.droppedCallbacks=0; self.emptyRetried=NO; self.awaitingRetry=NO; self.rateLimited=NO; self.offset=0; self.hasMore=YES; self.loading=NO; self.probed=NO; self.autoLimit=2000; self.pausedByLimit=NO; self.lastPageRaw=0; [self.backfillTried removeAllObjects]; [self.backfillQueue removeAllObjects]; self.bestPath=nil; self.bestParams=nil; self.bestType=@"1"; self.bestSource=@"1"; self.bestChannel=@"web"; self.maskSummary=@""; self.memberSource=@""; self.fallbackTried=NO;
    self.total=self.litCount=self.todayNew=nil; self.clubName=@""; [self renderStats]; [self.tableView reloadData];
    self.service=[DyyinFansService new];
    __weak typeof(self) weak=self;
    [self.service resolveInput:input mode:DyyinFansInputAutomatic completion:^(id person,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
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
                weak.statusLabel.text=@"请选择要查询的主播";
                return;
            }
            if(error||![person isKindOfClass:NSDictionary.class]){
                weak.statusLabel.text=error.localizedDescription?:@"没找到这个主播"; return;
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
                    weak.statusLabel.text=[NSString stringWithFormat:@"解析结果与输入不一致（解析到 %@ · 抖音号 %@），已停止。请用准确抖音号或主页链接。",n,h];
                    return;
                }
            }
            weak.anchorUID=ACStr(person[@"uid"]); weak.anchorSecUID=ACStr(person[@"secUID"]);
            weak.anchorName=ACStr(person[@"name"]); weak.anchorHandle=ACStr(person[@"handle"]); weak.anchorRoom=ACStr(person[@"roomID"]);
            if(!weak.anchorUID.length){ weak.statusLabel.text=@"主播资料不完整，换抖音号/链接试试"; return; }
            weak.statusLabel.text=[NSString stringWithFormat:@"%@ · 正在查粉丝团…",weak.anchorName];
            [weak loadHomepage];
        });
    }];
}
- (void)acceptPerson:(NSDictionary *)person input:(NSString *)input picked:(BOOL)picked{
    // 1.0 全路径严格校验：ASCII 输入时抖音号必须完全一致，否则停（候选/别名字段匹配不算）
    if(!picked&&[input canBeConvertedToEncoding:NSASCIIStringEncoding]&&
       [ACStr(person[@"handle"]) caseInsensitiveCompare:input]!=NSOrderedSame){
        self.statusLabel.text=[NSString stringWithFormat:@"解析结果与输入不一致（解析到 %@ · 抖音号 %@），已停止。请用准确抖音号或主页链接。",
            ACStr(person[@"name"]),ACStr(person[@"handle"])];
        return;
    }
    self.anchorUID=ACStr(person[@"uid"]); self.anchorSecUID=ACStr(person[@"secUID"]);
    self.anchorName=ACStr(person[@"name"]); self.anchorHandle=ACStr(person[@"handle"]); self.anchorRoom=ACStr(person[@"roomID"]);
    if(!self.anchorUID.length){ self.statusLabel.text=@"主播资料不完整，换抖音号/链接试试"; return; }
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
    // web 回退才带 aid/app_name 等 web 参数（live.douyin.com）
    NSMutableDictionary *p=[@{@"anchor_id":self.anchorUID,@"aid":@"6383",@"app_name":@"douyin_web",
        @"live_id":@"1",@"device_platform":@"web",@"language":@"zh",@"source":@"1"} mutableCopy];
    [p addEntriesFromDictionary:params];
    NSURLComponents *c=[NSURLComponents componentsWithString:[@"https://live.douyin.com" stringByAppendingString:path]];
    NSMutableArray *items=[NSMutableArray new];
    for(NSString *k in p)[items addObject:[NSURLQueryItem queryItemWithName:k value:ACStr(p[k])]];
    c.queryItems=items;
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:c.URL];
    req.timeoutInterval=15;
    [req setValue:@"https://live.douyin.com/" forHTTPHeaderField:@"Referer"];
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data,NSURLResponse *resp,NSError *err){
        id body=data.length?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
        if(reply)reply(body,err?:(body?nil:[NSError errorWithDomain:@"DyyinClub" code:-1 userInfo:nil]));
    }] resume];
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
    if(![self numericUID]){ self.statusLabel.text=@"没拿到主播数字 uid，换主页链接试试"; return; }
    if(!self.clubName.length){
        @try{ id saved=[DyyinPreferences() dictionaryForKey:@"dyyin.clubNameCache.v1"];
            NSString *cached=[saved isKindOfClass:NSDictionary.class]?ACStr(saved[self.anchorUID]):@"";
            if(ACValidClubName(cached)){ self.clubName=cached; [self renderStats]; }
        }@catch(__unused NSException *e){}
    }
    __weak typeof(self) weak=self; NSInteger gen=self.queryGen;
    [self webGet:@"/webcast/fansclub/homepage/" params:[self webParams:@{}] reply:^(id body,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if(gen!=weak.queryGen){weak.droppedCallbacks++;return;} // 只丢明确过期的旧代次回调
            id hdata=[body isKindOfClass:NSDictionary.class]?body[@"data"]:nil;
            id ci=[hdata isKindOfClass:NSDictionary.class]?hdata[@"club_info"]:nil;
            [weak.diag addObject:[NSString stringWithFormat:@"homepage:%@",[weak statusOf:body error:error]]];
            if(ci)[weak applyStats:ci];
            [weak probeMask];
        });
    }];
    [self webGet:@"/webcast/fansclub/guard_list/" params:[self webParams:@{@"offset":@0,@"count":@100}] reply:^(id body,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            [weak.diag addObject:[NSString stringWithFormat:@"guard_list:%@",[weak statusOf:body error:error]]];
        });
    }];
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
                    for(NSString *k in @[@"nickname",@"desensitized_nickname",@"remark_name",@"webcast_nick",@"display_id",@"short_id",@"special_id",@"web_rid"]){
                        NSString *v=ACStr(u0[k]);
                        [parts addObject:[NSString stringWithFormat:@"%@:%@/%lu",k,!v.length?@"空":(ACMaskedValue(v)||[v isEqual:@"111111"]?@"打码":@"真值"),(unsigned long)v.length]];
                    }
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
    // 1.0 脱敏探针：web 接口（live.douyin.com + web 参数）为主通道，native 作兜底；
    // 依次试 type/source/通道，选未打码最多者分页
    NSArray *variants=@[
        @{@"label":@"web t1 s1",@"type":@"1",@"source":@"1",@"channel":@"web"},
        @{@"label":@"web t0 s1",@"type":@"0",@"source":@"1",@"channel":@"web"},
        @{@"label":@"web t3 s1",@"type":@"3",@"source":@"1",@"channel":@"web"},
        @{@"label":@"native t0 s1",@"type":@"0",@"source":@"1",@"channel":@"native"},
        @{@"label":@"native t1 s1",@"type":@"1",@"source":@"1",@"channel":@"native"},
        @{@"label":@"native t3 s1",@"type":@"3",@"source":@"1",@"channel":@"native"},
        @{@"label":@"native t1 s0",@"type":@"1",@"source":@"0",@"channel":@"native"},
        @{@"label":@"native t1 s2",@"type":@"1",@"source":@"2",@"channel":@"native"},
        @{@"label":@"native t1 无source",@"type":@"1",@"source":@"",@"channel":@"native"},
    ];
    self.statusLabel.text=@"正在探脱敏变体…";
    __weak typeof(self) weak=self; NSInteger gen=self.queryGen;
    __block NSInteger idx=0; __block id bestBody=nil; __block NSDictionary *bestVar=nil; __block double bestScore=-1;
    NSMutableSet *rejectedChannels=[NSMutableSet new]; // 被服务端拒绝的通道（web/native 分开记）
    NSMutableArray *holder=[NSMutableArray new];
    void (^finish)(void)=^{
        if(bestVar){ weak.bestType=bestVar[@"type"]; weak.bestSource=bestVar[@"source"]; weak.bestChannel=bestVar[@"channel"]; }
        weak.maskSummary=[NSString stringWithFormat:@"选用 %@（未打码比例 %.0f%%）",bestVar[@"label"]?:@"默认",MAX(bestScore,0)*100];
        if(bestBody){
            NSInteger raw=0; NSMutableArray *found=[weak extract:bestBody rawCount:&raw];
            [weak.members addObjectsFromArray:found]; weak.offset=raw; weak.hasMore=raw>=50; weak.lastPageRaw=raw; weak.lastOK=YES;
            [weak.tableView reloadData];
            [weak updateLoadStatus];
            if(weak.hasMore&&!weak.pausedByLimit)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weak loadMembers];});
        } else {
            // club_user_list 双通道无数据：先试参数变体，再走备用数据源链，不直接放弃
            [weak tryParamVariantsThenFallback];
        }
        [holder removeAllObjects];
    };
    void (^step)(void)=^{
        // 跳过已被拒绝通道的剩余组合；web+native 都被拒才判定限流停探
        while(idx<(NSInteger)variants.count&&[rejectedChannels containsObject:variants[idx][@"channel"]])idx++;
        if(idx>=(NSInteger)variants.count){
            if(rejectedChannels.count>=2&&!bestBody){
                weak.rateLimited=YES;
                [weak.diag addObject:@"web+native 双通道均被拒绝，判定限流停止探针"];
            }
            finish(); return;
        }
        NSDictionary *v=variants[idx++];
        NSDictionary *params=@{@"type":v[@"type"],@"source":v[@"source"],@"offset":@0,@"count":@100};
        [weak webGet:@"/webcast/fansclub/club_user_list/" params:params channel:v[@"channel"] reply:^(id body,NSError *error){
            dispatch_async(dispatch_get_main_queue(),^{
                if(gen!=weak.queryGen){weak.droppedCallbacks++;return;}
                NSDictionary *sc=[weak maskScore:body];
                NSInteger rows=[sc[@"rows"] integerValue],un=[sc[@"unName"] integerValue],uh=[sc[@"unHandle"] integerValue];
                NSMutableArray *ms=[NSMutableArray new];
                for(NSString *k in sc[@"mystery"])[ms addObject:[NSString stringWithFormat:@"%@:%@",k,sc[@"mystery"][k]]];
                NSString *st=[weak statusOf:body error:error];
                [weak.diag addObject:[NSString stringWithFormat:@"探针 %@:%@/%ld 未打码名%ld 号%ld mystery_man{%@}",
                    v[@"label"],st,(long)rows,(long)un,(long)uh,[ms componentsJoinedByString:@","]]];
                if([st isEqual:@"err-11001"]||[st isEqual:@"-11001"]||[st isEqual:@"20003"]||[st isEqual:@"err20003"]){
                    // 单通道被拒不等于全限流：记下该通道，跳过其剩余组合，继续试另一通道；
                    // 双通道都拒才在 step 顶部判定限流停探
                    [rejectedChannels addObject:v[@"channel"]];
                    [weak.diag addObject:[NSString stringWithFormat:@"探针 %@ 通道被拒（%@），跳过该通道剩余组合，继续试另一通道",v[@"channel"],st]];
                    ((void (^)(void))holder.firstObject)();
                    return;
                }
                double score=rows>0?(un*2.0+uh)/(rows*3.0):0; // 按未打码比例打分，行少但全未打码不吃亏
                if(rows>0&&score>bestScore){bestScore=score;bestBody=body;bestVar=v;}
                weak.statusLabel.text=[NSString stringWithFormat:@"探脱敏 %ld/%lu · %@ 未打码 %ld/%ld",(long)idx,(unsigned long)variants.count,v[@"label"],(long)un,(long)rows];
                if(rows>0&&un*2>=rows){ finish(); return; } // 过半未打码直接用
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
    self.hasMore=NO; self.awaitingRetry=YES;
    self.statusLabel.text=self.rateLimited?@"接口暂时限流，成员拉不到，稍后再试（点按重试）":@"接口未返回成员，点按这里重试";
    [self.diag addObject:@"备用数据源全部无数据，结论仍为服务端拒绝"];
}
- (void)tryParamVariantsThenFallback{
    if(self.fallbackTried){ [self fallbackFailed]; return; }
    self.fallbackTried=YES;
    __weak typeof(self) weak=self; NSInteger gen=self.queryGen;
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
                if(gen!=weak.queryGen){weak.droppedCallbacks++;return;}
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
    self.pausedByLimit=self.hasMore&&(NSInteger)self.members.count>=self.autoLimit;
    if(self.pausedByLimit)
        self.statusLabel.text=[NSString stringWithFormat:@"已加载 %lu 位 · 本页 %ld 位 · 已暂停自动加载，点按这里继续",(unsigned long)self.members.count,(long)self.lastPageRaw];
    else if(self.hasMore)
        self.statusLabel.text=[NSString stringWithFormat:@"已加载 %lu 位 · 本页 %ld 位 · %@，继续拉取…",(unsigned long)self.members.count,(long)self.lastPageRaw,self.lastOK?@"状态正常":@"状态异常"];
    else
        self.statusLabel.text=[NSString stringWithFormat:@"已加载 %lu 位 · 全部加载完成",(unsigned long)self.members.count];
}
- (void)statusTapped{
    if(self.awaitingRetry&&!self.members.count){
        self.awaitingRetry=NO; self.emptyRetried=NO; self.rateLimited=NO; self.offset=0; self.hasMore=YES; self.fallbackTried=NO; self.memberSource=@"";
        self.statusLabel.text=@"正在重试…（限流时建议隔1分钟再试）";
        [self probeMask]; return;
    }
    if(!self.pausedByLimit)return;
    self.autoLimit+=2000; self.pausedByLimit=NO;
    self.statusLabel.text=@"继续加载…";
    [self loadMembers];
}
- (void)loadMembers{
    if(self.loading||!self.hasMore||self.pausedByLimit)return;
    self.loading=YES;
    __weak typeof(self) weak=self; NSInteger gen=self.queryGen;
    NSDictionary *params=[self webParams:@{@"type":self.bestType?:@"1",@"source":self.bestSource?:@"1",@"offset":@(self.offset),@"count":@100}];
    [self webGet:@"/webcast/fansclub/club_user_list/" params:params channel:self.bestChannel?:@"auto" reply:^(id body,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            if(gen!=weak.queryGen){weak.droppedCallbacks++;return;}
            NSInteger raw=0;
            NSMutableArray *found=body&&!error?[weak extract:body rawCount:&raw]:[NSMutableArray new];
            [weak.diag addObject:[NSString stringWithFormat:@"club_user_list:%@/%ld",
                [weak statusOf:body error:error],(long)raw]];
            [weak.members addObjectsFromArray:found];
            weak.offset+=raw; weak.loading=NO;
            weak.hasMore=raw>=50; weak.lastPageRaw=raw; weak.lastOK=body&&!error;
            NSString *lst=[weak statusOf:body error:error];
            if([lst isEqual:@"err-11001"]||[lst isEqual:@"-11001"]||[lst isEqual:@"20003"]||[lst isEqual:@"err20003"]){
                weak.rateLimited=YES; weak.hasMore=NO;
                if(!weak.members.count)weak.awaitingRetry=YES;
                [weak.diag addObject:@"分页遇限流码停止拉取，等待点按重试"];
            } else if(!weak.members.count&&raw==0&&weak.total.longLongValue>0){
                weak.hasMore=NO; weak.awaitingRetry=YES;
                [weak.diag addObject:@"club_user_list返回0行但总成员>0，等待点按重试"];
            }
            [weak.tableView reloadData];
            [weak updateLoadStatus];
            if(weak.hasMore&&!weak.pausedByLimit)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.5*NSEC_PER_SEC)),
                dispatch_get_main_queue(),^{[weak loadMembers];});
        });
    }];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{ return self.members.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip{
    DyyinFansRowCell *cell=[t dequeueReusableCellWithIdentifier:@"relation" forIndexPath:ip];
    NSDictionary *m=self.members[ip.row];
    NSString *realHandle=[m[@"handle"] length]&&![m[@"handle"] isEqual:@"111111"]?m[@"handle"]:@"未公开（已脱敏）";
    NSMutableDictionary *entry=[@{@"id":m[@"uid"]?:@"",@"name":m[@"name"]?:@"",@"handle":realHandle,@"avatarURL":m[@"avatar"]?:@""} mutableCopy];
    if([m[@"payLevel"] integerValue]>=0)entry[@"payLevel"]=m[@"payLevel"];
    if([m[@"payDiamondMin"] longLongValue]>0)entry[@"payDiamondMin"]=m[@"payDiamondMin"];
    if([m[@"payDiamondMax"] longLongValue]>0)entry[@"payDiamondMax"]=m[@"payDiamondMax"];
    if([m[@"payDiamond"] longLongValue]>0)entry[@"payDiamond"]=m[@"payDiamond"]; // 金额行：约x~y万钻（约x~y万元），RowCell已排版
    NSDictionary *row=@{@"entry":entry,@"clubName":self.clubName?:@"",@"clubState":@"joined",@"clubLevel":m[@"level"]?:@0,
        @"light":m[@"litKnown"]&&![m[@"litKnown"] boolValue]?@"":([m[@"lit"] boolValue]?@"lit":@"unlit"),
        @"memberState":[m[@"member"] boolValue]?@"member":@"not_member",
        @"guardianState":[m[@"guardian"] boolValue]?@"guardian":@"not_guardian"};
    [cell configureRelation:row];
    return cell;
}
- (void)tableView:(UITableView *)t willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)ip{
    if(ip.row>=(NSInteger)self.members.count)return;
    NSDictionary *m=self.members[ip.row];
    BOOL masked=ACMaskedValue(m[@"name"]?:@"")||![m[@"handle"] length]||[m[@"handle"] isEqual:@"111111"];
    if(!masked)return;
    NSString *sec=m[@"secUID"],*uid=m[@"uid"];
    NSString *input=sec.length>8&&![sec containsString:@"***"]?[@"sec_uid:" stringByAppendingString:sec]
        :(uid.length&&![uid isEqual:@"111111"]&&[uid rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location==NSNotFound?[@"uid:" stringByAppendingString:uid]:nil);
    if(!input)return; // uid/sec_uid 也打码就不发请求
    NSString *key=m[@"key"]?:input;
    if([self.backfillTried containsObject:key])return;
    [self.backfillTried addObject:key];
    [self.backfillQueue addObject:@{@"key":key,@"input":input}];
    [self pumpBackfill];
}
- (void)pumpBackfill{
    while(self.backfillActive<3&&self.backfillQueue.count){
        NSDictionary *job=self.backfillQueue.firstObject; [self.backfillQueue removeObjectAtIndex:0];
        self.backfillActive++;
        DyyinFansService *svc=[DyyinFansService new]; [self.backfillServices addObject:svc];
        __weak typeof(self) weak=self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.25*self.backfillActive*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            [svc resolveInput:job[@"input"] mode:DyyinFansInputAutomatic completion:^(id person,NSError *error){
                dispatch_async(dispatch_get_main_queue(),^{
                    weak.backfillActive--; [weak.backfillServices removeObject:svc];
                    if([person isKindOfClass:NSDictionary.class]){
                        NSString *name=ACStr(person[@"name"]),*handle=ACStr(person[@"handle"]);
                        for(NSUInteger i=0;i<weak.members.count;i++){
                            if(![weak.members[i][@"key"] isEqual:job[@"key"]])continue;
                            NSMutableDictionary *m=[weak.members[i] mutableCopy];
                            if(name.length&&!ACMaskedValue(name))m[@"name"]=name;
                            if(handle.length&&![handle isEqual:@"111111"])m[@"handle"]=handle;
                            weak.members[i]=m;
                            [weak.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:i inSection:0]] withRowAnimation:UITableViewRowAnimationNone];
                            break;
                        }
                    }
                    [weak pumpBackfill];
                });
            }];
        });
    }
}

@end

UIViewController *DyyinAnchorClubController(void){ return [DyyinAnchorClubVC new]; }
