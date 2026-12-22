// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansRowCell.h"
#import "DyyinFansPresentationModel.h"
#import "DyyinFansModel.h"
#import "DyyinAvatar.h"
#import "DyyinCore.h"
#import "DyyinLevelBadgeIcon.h"
#import "DyyinFansBadgeData.h"
#include <math.h>
static NSInteger DyyinRowLevel(id value) {
    return [value isKindOfClass:NSNumber.class] ? [value integerValue] : -1;
}
// 消费等级徽章图标只用于消费等级；粉丝团/会员/星守护等级保留文字 Lv.X，不借用消费徽章。
static void DyyinRowApplyBadge(UILabel *label, NSInteger level) {
    if (level < 1 || !label.text.length) return;
    label.attributedText = DyyinLevelBadgeAttributedText(label.text, level, label.font, label.textColor);
}


// 1.1-48 裁掉徽章图透明边（星守护图右边多出一截透明/尾巴导致比例不对），按裁后原图宽高比显示。
static UIImage *DyyinTrimTransparent(UIImage *image) {
    @try {
    CGImageRef src=image.CGImage; if (!src) return image;
    size_t w=CGImageGetWidth(src), h=CGImageGetHeight(src);
    if (!w || !h || w>2048 || h>2048) return image;
    size_t bpr=w*4; unsigned char *px=calloc(h,bpr); if (!px) return image;
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(px,w,h,8,bpr,cs,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    UIImage *out=image;
    if (ctx) {
        CGContextDrawImage(ctx,CGRectMake(0,0,w,h),src);
        size_t minX=w,minY=h,maxX=0,maxY=0; BOOL found=NO;
        for (size_t y=0;y<h;y++) for (size_t x=0;x<w;x++) {
            if (px[(y*w+x)*4+3]>10) { found=YES; if(x<minX)minX=x; if(x>maxX)maxX=x; if(y<minY)minY=y; if(y>maxY)maxY=y; }
        }
        if (found && (minX>0||minY>0||maxX+1<w||maxY+1<h)) {
            CGImageRef cropped=CGImageCreateWithImageInRect(src,CGRectMake(minX,minY,maxX-minX+1,maxY-minY+1));
            if (cropped) { out=[UIImage imageWithCGImage:cropped scale:image.scale orientation:image.imageOrientation]; CGImageRelease(cropped); }
        }
        CGContextRelease(ctx);
    }
    if (cs) CGColorSpaceRelease(cs);
    free(px);
    return out;
    } @catch (__unused NSException *ignored) { return image; }
}

// 1.1-49 星守护徽章原图90x48，主体(心形+等级+箭头)只占左侧约57px，右侧约33px是预留给
// 团名的空胶囊，整图显示会多出一截尾巴。实测star_guard_advanced_badge_13/17_xmp主体bbox
// x5-57/y6-42。按官方胶囊比例裁到宽=高*1.25(60/90)，右端圆角遮罩，不拉伸不变形。
static UIImage *DyyinCropStarGuardTail(UIImage *image, NSString *url) {
    // 1.1-51 原色修复：旧版手动像素缓冲重绘导致红蓝通道错位（橙色变蓝）。
    // 改用系统绘图裁剪：等比裁到宽=高*1.25去尾巴，右端圆角裁剪，像素颜色原样保留。
    @try {
    if (!image || ![url.lowercaseString containsString:@"star_guard"]) return image;
    CGFloat w=image.size.width, h=image.size.height;
    if (w<=0 || h<=0 || w<=h*5/4) return image;
    CGFloat tw=h*5/4;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(tw,h), NO, image.scale);
    CGFloat r=h/2.0-1.0;
    UIBezierPath *clip=[UIBezierPath bezierPath];
    [clip moveToPoint:CGPointMake(0,0)];
    [clip addLineToPoint:CGPointMake(tw-r,0)];
    [clip addArcWithCenter:CGPointMake(tw-r,h/2.0) radius:r startAngle:-M_PI_2 endAngle:M_PI_2 clockwise:YES];
    [clip addLineToPoint:CGPointMake(0,h)];
    [clip closePath];
    [clip addClip];
    [image drawAtPoint:CGPointZero];
    UIImage *out=UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: image;
    } @catch (__unused NSException *ignored) { return image; }
}
// 1.1-41 真实徽章小图标：异步下载缓存，文字后内嵌显示；无URL不显示。文字固定显示。
static NSCache *DyyinBadgeCache(void) { static NSCache *c; static dispatch_once_t t; dispatch_once(&t,^{c=[NSCache new];}); return c; }

// 1.1-41 图标在文字后面（文字固定显示状态，等级在图标上）。
static NSMutableAttributedString *DyyinRowTextWithBadgeAfterLevel(NSString *text, NSTextAttachment *att, UIFont *font, UIColor *color) {
    NSMutableAttributedString *ms=[NSMutableAttributedString new];
    if (text.length) [ms appendAttributedString:[[NSAttributedString alloc] initWithString:[text stringByAppendingString:@" "] attributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:color}]];
    [ms appendAttributedString:[NSAttributedString attributedStringWithAttachment:att]];
    return ms;
}
// 星守护本地兜底图标：紫粉胶囊+白心+等级，与会员 V 胶囊同风格同位置（文字后）。
// 接口徽章图优先；无图/下载失败才用本地图，绝不只剩文字。
static UIImage *DyyinGuardianLocalBadgeImage(NSInteger level) {
    @try {
    NSString *cacheKey=[NSString stringWithFormat:@"guardian-local/%ld",(long)level];
    UIImage *cached=[DyyinBadgeCache() objectForKey:cacheKey];
    if (cached) return cached;
    CGFloat h=48, w=level>0?92:72;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(w,h), NO, 3.0);
    UIBezierPath *capsule=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,w,h) cornerRadius:h/2.0];
    [capsule addClip];
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    NSArray *colors=@[(id)[UIColor colorWithRed:0.62 green:0.20 blue:0.85 alpha:1].CGColor,
                      (id)[UIColor colorWithRed:0.95 green:0.30 blue:0.65 alpha:1].CGColor];
    CGGradientRef grad=CGGradientCreateWithColors(cs,(CFArrayRef)colors,NULL);
    if (ctx&&grad) CGContextDrawLinearGradient(ctx,grad,CGPointMake(0,0),CGPointMake(w,h),0);
    if (grad) CGGradientRelease(grad);
    if (cs) CGColorSpaceRelease(cs);
    UIImage *heart=nil;
    if (@available(iOS 13,*)) heart=[UIImage systemImageNamed:@"heart.fill"];
    if (heart) {
        UIImage *white=[heart imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        [white drawInRect:CGRectMake(10,10,28,28)];
    }
    if (level>0) {
        NSString *lv=[NSString stringWithFormat:@"%ld",(long)level];
        NSDictionary *attrs=@{NSFontAttributeName:[UIFont boldSystemFontOfSize:26],NSForegroundColorAttributeName:UIColor.whiteColor};
        CGSize sz=[lv sizeWithAttributes:attrs];
        [lv drawAtPoint:CGPointMake(42+(w-42-sz.width)/2.0,(h-sz.height)/2.0) withAttributes:attrs];
    }
    UIImage *out=UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (out) [DyyinBadgeCache() setObject:out forKey:cacheKey];
    return out;
    } @catch (__unused NSException *ignored) { return nil; }
}
static BOOL DyyinRowPrependEmbeddedBadge(UILabel *label, UIImage *image);
static void DyyinRowPrependBadgeLocalFallback(UILabel *label, NSString *url, NSString *fallback, UIImage *local, NSString *identity, DyyinFansRowCell *cell);
static void DyyinRowPrependBadgeFallback(UILabel *label, NSString *url, NSString *fallback, NSString *identity, DyyinFansRowCell *cell);
static void DyyinRowPrependBadge(UILabel *label, NSString *url, NSString *identity, DyyinFansRowCell *cell) { DyyinRowPrependBadgeFallback(label,url,nil,identity,cell); }
static void DyyinRowPrependBadgeFallback(UILabel *label, NSString *url, NSString *fallback, NSString *identity, DyyinFansRowCell *cell) {
    DyyinRowPrependBadgeLocalFallback(label,url,fallback,nil,identity,cell);
}
static void DyyinRowPrependBadgeLocalFallback(UILabel *label, NSString *url, NSString *fallback, UIImage *local, NSString *identity, DyyinFansRowCell *cell) {
    @try {
    if (!label) return;
    if (![url isKindOfClass:NSString.class] || ![url hasPrefix:@"http"]) {
        if (local) DyyinRowPrependEmbeddedBadge(label,local);
        return;
    }
    NSString *text=label.text ?: @""; UIFont *font=label.font ?: [UIFont systemFontOfSize:13]; UIColor *color=label.textColor ?: UIColor.labelColor;
    __weak DyyinFansRowCell *weakCell=cell; __weak UILabel *weakLabel=label;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-retain-cycles"
    __block void (^apply)(UIImage *)=^(UIImage *image){
        if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ apply(image); }); return; }
        @try {
        DyyinFansRowCell *cell=weakCell; UILabel *label=weakLabel;
        if (!image || !cell || !label || ![cell.representedID isEqual:identity] || ![(label.text ?: @"") isEqual:text]) return;
        NSTextAttachment *att=[NSTextAttachment new]; att.image=[image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        // 1.1-38 恢复1.1-34优化前尺寸 lineHeight*0.95，对齐保留（中心对齐capHeight）。
        CGFloat h=font.lineHeight*0.95; CGFloat w=image.size.height>0 ? h*image.size.width/image.size.height : h;
        if (!isfinite(w) || w<=0) w=h;
        att.bounds=CGRectMake(0,(font.capHeight-h)/2,w,h);
        NSMutableAttributedString *ms=DyyinRowTextWithBadgeAfterLevel(text,att,font,color);
        label.attributedText=ms;
        } @catch (__unused NSException *ignored) {}
    };
#pragma clang diagnostic pop
    NSString *cacheKey=[@"orig5:" stringByAppendingString:url];
    UIImage *cached=[DyyinBadgeCache() objectForKey:cacheKey];
    if (cached) { apply(cached); return; }
    NSURL *badgeURL=[NSURL URLWithString:url];
    if (!badgeURL) { if (fallback.length) DyyinRowPrependBadgeLocalFallback(label,fallback,nil,local,identity,cell); else if (local) apply(local); return; }
    [[[NSURLSession sharedSession] dataTaskWithURL:badgeURL completionHandler:^(NSData *data, NSURLResponse *r, NSError *e){
        @try {
        UIImage *image=data.length ? DyyinTrimTransparent(DyyinCropStarGuardTail([UIImage imageWithData:data],url)) : nil;
        if (!image) { dispatch_async(dispatch_get_main_queue(),^{ if (weakCell && weakLabel) { if (fallback.length) DyyinRowPrependBadgeLocalFallback(weakLabel,fallback,nil,local,identity,weakCell); else if (local) apply(local); } }); return; }
        [DyyinBadgeCache() setObject:image forKey:cacheKey];
        dispatch_async(dispatch_get_main_queue(),^{ apply(image); });
        } @catch (__unused NSException *ignored) {}
    }] resume];
    } @catch (__unused NSException *ignored) {}
}
// 1.1-40 用户图标包内嵌图：粉丝团1-20级优先内嵌（未点亮灰度化）；1.1-49 member.png作会员主图。
static UIImage *DyyinEmbeddedBadgeImage(NSString *key, const unsigned char *bytes, NSUInteger length, BOOL gray) {
    @try {
    NSString *cacheKey=gray ? [key stringByAppendingString:@"/gray2"] : key;
    UIImage *cached=[DyyinBadgeCache() objectForKey:cacheKey];
    if (cached) return cached;
    UIImage *image=DyyinTrimTransparent([UIImage imageWithData:[NSData dataWithBytes:bytes length:length]]);
    if (image && gray) {
        // 1.1-42 逐像素去色：旧kCGBlendModeLuminosity在透明画布上不生效，熄灭仍彩色。
        CGImageRef src=image.CGImage;
        size_t w=src ? CGImageGetWidth(src) : 0, h=src ? CGImageGetHeight(src) : 0;
        if (src && w>0 && h>0) {
            size_t bpr=w*4;
            unsigned char *pixels=calloc(h,bpr);
            CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
            CGContextRef ctx=pixels ? CGBitmapContextCreate(pixels,w,h,8,bpr,cs,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big) : NULL;
            if (ctx) {
                CGContextDrawImage(ctx,CGRectMake(0,0,w,h),src);
                for (size_t i=0;i<w*h;i++) {
                    unsigned char *p=pixels+i*4;
                    unsigned char luma=(unsigned char)((p[0]*299+p[1]*587+p[2]*114)/1000);
                    p[0]=p[1]=p[2]=luma;
                }
                CGImageRef out=CGBitmapContextCreateImage(ctx);
                if (out) { image=[UIImage imageWithCGImage:out scale:image.scale orientation:image.imageOrientation]; CGImageRelease(out); }
            }
            if (ctx) CGContextRelease(ctx);
            if (cs) CGColorSpaceRelease(cs);
            free(pixels);
        }
    }
    if (image) [DyyinBadgeCache() setObject:image forKey:cacheKey];
    return image;
    } @catch (__unused NSException *ignored) { return nil; }
}
// 1.1-53 会员图标定版：年会用内嵌member.png橙红金色V年完整胶囊（不用card粉色图）；
// 非年会用member.png裁掉「年」字、橙红V完整胶囊（宽>高，不裁成圆）。两图原色完整显示。
static UIImage *DyyinMemberVOnlyImage(void) {
    @try {
    UIImage *cached=[DyyinBadgeCache() objectForKey:@"member-v-only-v2"];
    if (cached) return cached;
    UIImage *full=DyyinEmbeddedBadgeImage(@"member-pack",DyyinMemberBadge,DyyinMemberBadgeLength,NO);
    if (!full) return nil;
    CGFloat w=full.size.width, h=full.size.height;
    if (w<=0 || h<=0) return full;
    // V主体约在原图x 18%~51%；裁出V后置于宽=1.5*高的橙红胶囊中央，完整胶囊不裁圆。
    CGFloat sx=w*0.18, sw=w*0.33, cw=h*1.5;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(cw,h), NO, full.scale);
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0,0,cw,h) cornerRadius:h/2.0] addClip];
    // member.png底色橙红 (200,63,31)
    [[UIColor colorWithRed:200/255.0 green:63/255.0 blue:31/255.0 alpha:1.0] setFill];
    UIRectFill(CGRectMake(0,0,cw,h));
    CGImageRef src=full.CGImage;
    CGFloat scale=full.scale>0 ? full.scale : 1;
    CGImageRef crop=src ? CGImageCreateWithImageInRect(src,CGRectMake(sx*scale,0,sw*scale,h*scale)) : NULL;
    if (crop) {
        UIImage *v=[UIImage imageWithCGImage:crop scale:scale orientation:full.imageOrientation];
        [v drawInRect:CGRectMake((cw-sw)/2.0,0,sw,h)];
        CGImageRelease(crop);
    } else {
        [full drawAtPoint:CGPointMake((cw-sw)/2.0-sx,0)];
    }
    UIImage *out=UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (out) [DyyinBadgeCache() setObject:out forKey:@"member-v-only-v2"];
    return out ?: full;
    } @catch (__unused NSException *ignored) { return nil; }
}
static BOOL DyyinRowPrependEmbeddedBadge(UILabel *label, UIImage *image) {
    @try {
    if (!label || !image) return NO;
    NSString *text=label.text ?: @""; UIFont *font=label.font ?: [UIFont systemFontOfSize:13]; UIColor *color=label.textColor ?: UIColor.labelColor;
    NSTextAttachment *att=[NSTextAttachment new]; att.image=[image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    CGFloat h=font.lineHeight*0.95; CGFloat w=image.size.height>0 ? h*image.size.width/image.size.height : h;
    if (!isfinite(w) || w<=0) w=h;
    att.bounds=CGRectMake(0,(font.capHeight-h)/2,w,h);
    NSMutableAttributedString *ms=DyyinRowTextWithBadgeAfterLevel(text,att,font,color);
    label.attributedText=ms;
    return YES;
    } @catch (__unused NSException *ignored) { return NO; }
}
@interface DyyinFansRowCell ()
@property(nonatomic,strong) UIImageView *portrait;
@property(nonatomic,strong) UILabel *nameLabel,*handleLabel,*amountLabel,*detailLabel,*memberLabel,*guardianLabel;
@property(nonatomic,copy,readwrite) NSString *representedID;
@end
@implementation DyyinFansRowCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self=[super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor=DyyinCardBackground();
        _portrait=[UIImageView new]; _portrait.contentMode=UIViewContentModeScaleAspectFill;
        _portrait.clipsToBounds=YES; _portrait.layer.cornerRadius=24;
        _portrait.tintColor=UIColor.tertiaryLabelColor; _portrait.backgroundColor=UIColor.tertiarySystemFillColor;
        _portrait.translatesAutoresizingMaskIntoConstraints=NO;
        _nameLabel=[UILabel new]; _handleLabel=[UILabel new]; _amountLabel=[UILabel new]; _detailLabel=[UILabel new]; _memberLabel=[UILabel new]; _guardianLabel=[UILabel new];
        // 1.1-48 金额行移到抖音号上面：名字 / 金额 / 抖音号 / 粉丝牌 / 会员 / 星守护。
        NSArray *labels=@[_nameLabel,_amountLabel,_handleLabel,_detailLabel,_memberLabel,_guardianLabel];
        NSArray *styles=@[UIFontTextStyleBody,UIFontTextStyleFootnote,UIFontTextStyleFootnote,UIFontTextStyleFootnote,UIFontTextStyleFootnote,UIFontTextStyleFootnote];
        for (NSUInteger i=0;i<labels.count;i++) {
            UILabel *label=labels[i]; label.font=[UIFont preferredFontForTextStyle:styles[i]];
            label.adjustsFontForContentSizeCategory=YES; label.numberOfLines=i==0 ? 1 : 0;
            label.lineBreakMode=i==0 ? NSLineBreakByTruncatingTail : NSLineBreakByWordWrapping;
            label.textColor=i==0 ? UIColor.labelColor : UIColor.secondaryLabelColor;
        }
        _nameLabel.lineBreakMode=NSLineBreakByTruncatingTail; [_nameLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal]; _nameLabel.font=[UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]];
        UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:labels];
        stack.axis=UILayoutConstraintAxisVertical; stack.spacing=4; stack.translatesAutoresizingMaskIntoConstraints=NO;
        [self.contentView addSubview:_portrait]; [self.contentView addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[
            [_portrait.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_portrait.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:16],
            [_portrait.widthAnchor constraintEqualToConstant:48],[_portrait.heightAnchor constraintEqualToConstant:48],
            [_portrait.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-16],
            [stack.leadingAnchor constraintEqualToAnchor:_portrait.trailingAnchor constant:12],
            [stack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [stack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12],
            [stack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-12]]];
    } return self;
}
- (void)configureEntry:(NSDictionary *)entry detail:(NSString *)detail {
    if (![entry isKindOfClass:NSDictionary.class]) entry=@{};
    if (![detail isKindOfClass:NSString.class]) detail=@"";
    NSString *(^text)(id)=^NSString *(id value) { return [value isKindOfClass:NSString.class] ? value : @""; };
    self.representedID=text(entry[@"id"]);
    NSString *anchorName=text(entry[@"name"]).length ? entry[@"name"] : @"主播资料待更新";
    NSNumber *payLevel=[entry[@"payLevel"] isKindOfClass:NSNumber.class] ? entry[@"payLevel"] : nil;
    NSNumber *payDiamond=[entry[@"payDiamond"] isKindOfClass:NSNumber.class] ? entry[@"payDiamond"] : nil;
    NSNumber *payMin=[entry[@"payDiamondMin"] isKindOfClass:NSNumber.class] ? entry[@"payDiamondMin"] : nil;
    NSNumber *payMax=[entry[@"payDiamondMax"] isKindOfClass:NSNumber.class] ? entry[@"payDiamondMax"] : nil;
    NSString *amount=DyyinFansDiamondAmountText(payDiamond,payMin,payMax);
    self.nameLabel.text=(payLevel && payLevel.integerValue >= 0 && payLevel.integerValue <= 1000) ? [NSString stringWithFormat:@"%@ · 消费等级 Lv.%@",anchorName,payLevel] : anchorName;
    DyyinRowApplyBadge(self.nameLabel, DyyinRowLevel(payLevel));
    self.handleLabel.hidden=NO;
    self.handleLabel.text=[NSString stringWithFormat:@"抖音号：%@",text(entry[@"handle"]).length ? entry[@"handle"] : @"暂未提供"];
    // 1.1-47 消费金额单独一行，不挤抖音号旁。
    self.amountLabel.text=amount; self.amountLabel.hidden=!amount.length;
    self.amountLabel.textColor=UIColor.systemRedColor; // 消费金额行红色（粉丝团/星牌同款行一致）
    self.detailLabel.text=detail; self.detailLabel.hidden=!detail.length;
    self.detailLabel.textColor=UIColor.secondaryLabelColor;
    self.memberLabel.hidden=YES; self.memberLabel.text=nil;
    self.guardianLabel.hidden=YES; self.guardianLabel.text=nil;
    self.backgroundColor=DyyinCardBackground(); self.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    self.selectionStyle=UITableViewCellSelectionStyleDefault;
    DyyinLoadAvatar(self.portrait,text(entry[@"avatarURL"]),[NSString stringWithFormat:@"fans/%@",self.representedID]);
}
- (void)configureCheckinRow:(NSDictionary *)row account:(NSString *)account selected:(BOOL)selected {
    if (![row isKindOfClass:NSDictionary.class]) row=@{};
    self.representedID = [row[@"key"] isKindOfClass:NSString.class] ? row[@"key"] : @"";
    self.nameLabel.text = [row[@"title"] isKindOfClass:NSString.class] ? row[@"title"] : @"";
    self.detailLabel.textColor = UIColor.secondaryLabelColor;
    self.detailLabel.text = [row[@"subtitle"] isKindOfClass:NSString.class] ? row[@"subtitle"] : @"";
    self.detailLabel.hidden = NO;
    self.handleLabel.hidden = YES;
    self.amountLabel.hidden = YES;
    self.memberLabel.hidden = YES;
    self.guardianLabel.hidden = YES;
    self.tintColor = DyyinAccent();
    self.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    self.accessibilityTraits = (self.accessibilityTraits & ~UIAccessibilityTraitSelected) | (selected ? UIAccessibilityTraitSelected : 0);
    NSString *identity = [NSString stringWithFormat:@"checkin/%@/%@",account,self.representedID];
    DyyinLoadAvatarURLs(self.portrait,row[@"avatarURLs"],identity);
}
- (void)configureRelation:(NSDictionary *)row {
    @try {
    if (![row isKindOfClass:NSDictionary.class]) row=@{};
    NSMutableDictionary *entry=[([row[@"entry"] isKindOfClass:NSDictionary.class] ? row[@"entry"] : @{}) mutableCopy];
    NSString *identity=DyyinFansRelationIdentity(row);
    if (identity.length) entry[@"id"]=identity;
    // 只显示图标 / 只显示文字独立开关（星牌查询设置页·主播行显示）：
    // 只图标开、只文字关 -> 只显图标；只文字开、只图标关 -> 只显文字；
    // 都关或都开 -> 图标+文字。启用星牌查询开关只管功能，不管图标。
    // 粉丝团行与星牌行共用本 cell，行为一致。
    BOOL iconOnly=DyyinBool(@"fans.iconOnly") && !DyyinBool(@"fans.textOnly");
    BOOL textOnly=DyyinBool(@"fans.textOnly") && !DyyinBool(@"fans.iconOnly");
    BOOL clubIcon=!textOnly;
    BOOL memberIcon=!textOnly;
    BOOL guardianIcon=!textOnly;
    [self configureEntry:entry detail:DyyinFansRelationBadgeText(row)];
    NSInteger clubLevel=[row[@"clubLevel"] isKindOfClass:NSNumber.class] ? [row[@"clubLevel"] integerValue] : 0;
    BOOL clubEmbedded=clubIcon && [row[@"clubState"] isEqual:@"joined"] && clubLevel>=1 && clubLevel<=20;
    // 1.1-53 会员图标定版：年会内嵌member.png橙红V年完整胶囊优先（不用card粉色图），
    // 非年会member.png裁年字橙红V完整胶囊。
    BOOL memberAnnual=[row[@"memberAnnual"] boolValue] || ([row[@"memberTypeText"] isKindOfClass:NSString.class] && [row[@"memberTypeText"] containsString:@"年会"]);
    BOOL memberEmbedded=memberIcon && [row[@"memberState"] isEqual:@"member"] && memberAnnual;
    self.detailLabel.hidden=!self.detailLabel.text.length;
    self.detailLabel.textColor=[row[@"light"] isEqual:@"lit"] ? DyyinAccent() : UIColor.secondaryLabelColor;
    self.memberLabel.text=DyyinFansRelationMemberText(row);
    self.memberLabel.hidden=!self.memberLabel.text.length;
    self.memberLabel.textColor=[row[@"memberState"] isEqual:@"member"] ? UIColor.systemOrangeColor : UIColor.secondaryLabelColor;
    self.guardianLabel.text=DyyinFansRelationGuardianText(row);
    self.guardianLabel.hidden=!self.guardianLabel.text.length;
    self.guardianLabel.textColor=[row[@"guardianState"] isEqual:@"guardian"] ? UIColor.systemPurpleColor : UIColor.secondaryLabelColor;
    // 只显示图标：有图标可显的行清掉文字（徽章函数以 label.text 为底，空文字只剩图标）；
    // 无图标状态（未加入/未开通/无徽章图）保留文字，避免整行空白丢信息。
    if (iconOnly) {
        BOOL clubHasIcon=clubEmbedded || ([row[@"clubBadgeURL"] isKindOfClass:NSString.class] && [row[@"clubBadgeURL"] length]) || ([row[@"clubBadgeFallbackURL"] isKindOfClass:NSString.class] && [row[@"clubBadgeFallbackURL"] length]);
        if (clubHasIcon) self.detailLabel.text=@"";
        if ([row[@"memberState"] isEqual:@"member"]) self.memberLabel.text=@"";
        if ([row[@"guardianState"] isEqual:@"guardian"]) self.guardianLabel.text=@"";
        self.detailLabel.hidden=!self.detailLabel.text.length && !clubHasIcon;
        self.memberLabel.hidden=!self.memberLabel.text.length && ![row[@"memberState"] isEqual:@"member"];
        self.guardianLabel.hidden=!self.guardianLabel.text.length && ![row[@"guardianState"] isEqual:@"guardian"];
    }
    if (clubIcon) {
        BOOL done=NO;
        if (clubEmbedded) done=DyyinRowPrependEmbeddedBadge(self.detailLabel,
            DyyinEmbeddedBadgeImage([NSString stringWithFormat:@"fans/%ld",(long)clubLevel],
                DyyinFansBadgeData[clubLevel],DyyinFansBadgeLength[clubLevel],[row[@"light"] isEqual:@"unlit"]));
        if (!done) DyyinRowPrependBadgeFallback(self.detailLabel,row[@"clubBadgeURL"],row[@"clubBadgeFallbackURL"],self.representedID,self);
    }
    if (memberIcon && [row[@"memberState"] isEqual:@"member"]) {
        NSString *memberBadgeURL=[row[@"memberBadgeURL"] isKindOfClass:NSString.class] ? row[@"memberBadgeURL"] : nil;
        if (memberAnnual) {
            // 年会：内嵌member.png橙红金色V年完整胶囊优先，card图仅内嵌失败回落。
            BOOL done=memberEmbedded && DyyinRowPrependEmbeddedBadge(self.memberLabel,
                DyyinEmbeddedBadgeImage(@"member-pack",DyyinMemberBadge,DyyinMemberBadgeLength,NO));
            if (!done && memberBadgeURL.length) DyyinRowPrependBadge(self.memberLabel,memberBadgeURL,self.representedID,self);
        } else {
            // 非年会：member.png裁年字橙红V完整胶囊（不裁成圆）。
            if (!DyyinRowPrependEmbeddedBadge(self.memberLabel,DyyinMemberVOnlyImage()) && memberBadgeURL.length)
                DyyinRowPrependBadge(self.memberLabel,memberBadgeURL,self.representedID,self);
        }
    }
    if (guardianIcon && [row[@"guardianState"] isEqual:@"guardian"]) {
        // 星守护图标：接口徽章图优先，无图按等级拼 CDN 图，再不行本地紫粉胶囊兜底。
        NSInteger guardianLevel=[row[@"guardianLevel"] isKindOfClass:NSNumber.class] ? [row[@"guardianLevel"] integerValue] : 0;
        NSString *guardianBadgeURL=[row[@"guardianBadgeURL"] isKindOfClass:NSString.class] ? row[@"guardianBadgeURL"] : nil;
        if (!guardianBadgeURL.length && guardianLevel>0)
            guardianBadgeURL=[NSString stringWithFormat:@"https://p3-webcast.douyinpic.com/img/webcast/star_guard_advanced_badge_%ld_xmp.png~tplv-obj.image",(long)guardianLevel];
        DyyinRowPrependBadgeLocalFallback(self.guardianLabel,guardianBadgeURL,nil,
            DyyinGuardianLocalBadgeImage(guardianLevel),self.representedID,self);
    }
    self.accessoryType=UITableViewCellAccessoryNone; self.selectionStyle=UITableViewCellSelectionStyleNone;
    } @catch (__unused NSException *ignored) {}
}
@end
