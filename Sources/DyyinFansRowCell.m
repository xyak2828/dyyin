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

// 未点亮灰度化：接口给彩色徽章图时逐像素去色（与本地内嵌图灰度同法），熄灭保持灰。
static UIImage *DyyinGrayImage(UIImage *image) {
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
        for (size_t i=0;i<w*h;i++) {
            unsigned char *p=px+i*4;
            unsigned char luma=(unsigned char)((p[0]*299+p[1]*587+p[2]*114)/1000);
            p[0]=p[1]=p[2]=luma;
        }
        CGImageRef made=CGBitmapContextCreateImage(ctx);
        if (made) { out=[UIImage imageWithCGImage:made scale:image.scale orientation:image.imageOrientation]; CGImageRelease(made); }
        CGContextRelease(ctx);
    }
    if (cs) CGColorSpaceRelease(cs);
    free(px);
    return out;
    } @catch (__unused NSException *ignored) { return image; }
}
// 人气榜红色徽章主色分析：红像素=红通道高、绿/红比低（橙色胶囊绿通道约红的55%~65%，
// 红色爱心徽章绿通道约红的20%~40%，以0.45为界防橙色误判）；灰图饱和像素少，判不出不标。
BOOL DyyinFansBadgeImageLooksRed(UIImage *image, double *ratioOut, double *coloredOut) {
    if (ratioOut) *ratioOut=0;
    if (coloredOut) *coloredOut=0;
    @try {
    CGImageRef src=image.CGImage; if (!src) return NO;
    size_t w=CGImageGetWidth(src), h=CGImageGetHeight(src);
    if (!w || !h || w>2048 || h>2048) return NO;
    size_t bpr=w*4; unsigned char *px=calloc(h,bpr); if (!px) return NO;
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(px,w,h,8,bpr,cs,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    BOOL red=NO;
    if (ctx) {
        CGContextDrawImage(ctx,CGRectMake(0,0,w,h),src);
        size_t step=(w*h>16384)?2:1; // 大图隔点采样，够定性
        double opaque=0, colored=0, redPx=0;
        for (size_t y=0;y<h;y+=step) for (size_t x=0;x<w;x+=step) {
            unsigned char *p=px+(y*w+x)*4;
            double a=p[3]/255.0;
            if (a<0.35) continue;
            double r=p[0]/a, g=p[1]/a, b=p[2]/a; // 预乘还原
            if (r>255) r=255; if (g>255) g=255; if (b>255) b=255;
            opaque++;
            double mx=fmax(r,fmax(g,b)), mn=fmin(r,fmin(g,b));
            if (mx>60 && mx-mn>45) colored++;
            if (r>110 && g<r*0.45 && b<r*0.62 && r-g>55) redPx++;
        }
        double ratio=opaque>0?redPx/opaque:0;
        double coloredRatio=opaque>0?colored/opaque:0;
        if (ratioOut) *ratioOut=ratio;
        if (coloredOut) *coloredOut=coloredRatio;
        // 判红：红色占非透明35%以上，且占饱和彩色像素55%以上（普通橙胶囊红像素近0）
        red=(opaque>=80 && ratio>=0.35 && colored>0 && redPx/colored>=0.55);
        CGContextRelease(ctx);
    }
    if (cs) CGColorSpaceRelease(cs);
    free(px);
    return red;
    } @catch (__unused NSException *ignored) { return NO; }
}

// 1.1-49 星守护徽章原图90x48，主体(心形+等级+箭头)只占左侧约57px，右侧约33px是预留给
// 团名的空胶囊，整图显示会多出一截尾巴。实测star_guard_advanced_badge_13/17_xmp主体bbox
// x5-57/y6-42。按官方胶囊比例裁到宽=高*1.25(60/90)，右端圆角遮罩，不拉伸不变形。
static UIImage *DyyinCropStarGuardTail(UIImage *image, NSString *url) {
    // 1.1-51 原色修复：旧版手动像素缓冲重绘导致红蓝通道错位（橙色变蓝）。
    // 改用系统绘图裁剪：等比裁到宽=高*1.25去尾巴，右端圆角裁剪，像素颜色原样保留。
    @try {
    // 星守护与粉丝团徽章原图同为宽胶囊（右侧预留团名空段），接口图统一裁尾巴到宽=高*1.25。
    NSString *lowerURL=url.lowercaseString;
    if (!image || (![lowerURL containsString:@"star_guard"] && ![lowerURL containsString:@"fansclub"])) return image;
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
// 房管图标：照用户图本地绘制——粉红渐变圆形 + 白字「管」，与灯牌/会员图标同高（文字后）。
// 只有明确房管证据（adminLabel 有文字）才显示；无证据文字与图标都不占行。
static UIImage *DyyinAdminBadgeImage(void) {
    @try {
    UIImage *cached=[DyyinBadgeCache() objectForKey:@"admin-pink-guan-v1"];
    if (cached) return cached;
    CGFloat d=48;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(d,d), NO, 3.0);
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0,0,d,d)] addClip];
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    NSArray *colors=@[(id)[UIColor colorWithRed:1.00 green:0.45 blue:0.62 alpha:1].CGColor,
                      (id)[UIColor colorWithRed:0.98 green:0.16 blue:0.42 alpha:1].CGColor];
    CGGradientRef grad=CGGradientCreateWithColors(cs,(CFArrayRef)colors,NULL);
    if (ctx&&grad) CGContextDrawLinearGradient(ctx,grad,CGPointMake(0,0),CGPointMake(d,d),0);
    if (grad) CGGradientRelease(grad);
    if (cs) CGColorSpaceRelease(cs);
    // 左上柔和高光，贴近原图的光泽感
    [[UIColor colorWithWhite:1 alpha:0.22] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(6,3,22,14)] fill];
    NSDictionary *attrs=@{NSFontAttributeName:[UIFont boldSystemFontOfSize:29],
                          NSForegroundColorAttributeName:UIColor.whiteColor};
    CGSize sz=[@"管" sizeWithAttributes:attrs];
    [@"管" drawAtPoint:CGPointMake((d-sz.width)/2.0,(d-sz.height)/2.0-0.5) withAttributes:attrs];
    UIImage *out=UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (out) [DyyinBadgeCache() setObject:out forKey:@"admin-pink-guan-v1"];
    return out;
    } @catch (__unused NSException *ignored) { return nil; }
}
static BOOL DyyinRowPrependEmbeddedBadge(UILabel *label, UIImage *image);
static void DyyinRowPrependBadgeFull(UILabel *label, NSString *url, NSString *fallback, UIImage *local, BOOL gray, BOOL analyzeRed, NSString *identity, DyyinFansRowCellV103 *cell);
static void DyyinRowPrependBadgeLocalFallback(UILabel *label, NSString *url, NSString *fallback, UIImage *local, NSString *identity, DyyinFansRowCellV103 *cell) {
    DyyinRowPrependBadgeFull(label,url,fallback,local,NO,NO,identity,cell);
}
static void DyyinRowPrependBadgeFallback(UILabel *label, NSString *url, NSString *fallback, NSString *identity, DyyinFansRowCellV103 *cell) {
    DyyinRowPrependBadgeLocalFallback(label,url,fallback,nil,identity,cell);
}
static void DyyinRowPrependBadge(UILabel *label, NSString *url, NSString *identity, DyyinFansRowCellV103 *cell) { DyyinRowPrependBadgeFallback(label,url,nil,identity,cell); }
static void DyyinRowPrependBadgeFull(UILabel *label, NSString *url, NSString *fallback, UIImage *local, BOOL gray, BOOL analyzeRed, NSString *identity, DyyinFansRowCellV103 *cell) {
    @try {
    if (!label) return;
    if (![url isKindOfClass:NSString.class] || ![url hasPrefix:@"http"]) {
        if (local) DyyinRowPrependEmbeddedBadge(label,gray?DyyinGrayImage(local):local);
        return;
    }
    NSString *text=label.text ?: @""; UIFont *font=label.font ?: [UIFont systemFontOfSize:13]; UIColor *color=label.textColor ?: UIColor.labelColor;
    __weak DyyinFansRowCellV103 *weakCell=cell; __weak UILabel *weakLabel=label;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-retain-cycles"
    __block void (^apply)(UIImage *)=^(UIImage *image){
        if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ apply(image); }); return; }
        @try {
        DyyinFansRowCellV103 *cell=weakCell; UILabel *label=weakLabel;
        if (!image || !cell || !label || ![cell.representedID isEqual:identity] || ![(label.text ?: @"") isEqual:text]) return;
        // 人气榜红色徽章：接口图主色判红且已点亮，灯牌文字改红色（未点亮灰图不判、保持灰）
        UIColor *textColor=color;
        if (analyzeRed && !gray && [text containsString:@"已点亮"] && DyyinFansBadgeImageLooksRed(image,NULL,NULL))
            textColor=UIColor.systemRedColor;
        NSTextAttachment *att=[NSTextAttachment new]; att.image=[image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        // 1.1-38 恢复1.1-34优化前尺寸 lineHeight*0.95，对齐保留（中心对齐capHeight）。
        CGFloat h=font.lineHeight*0.95; CGFloat w=image.size.height>0 ? h*image.size.width/image.size.height : h;
        if (!isfinite(w) || w<=0) w=h;
        att.bounds=CGRectMake(0,(font.capHeight-h)/2,w,h);
        NSMutableAttributedString *ms=DyyinRowTextWithBadgeAfterLevel(text,att,font,textColor);
        label.attributedText=ms;
        if (textColor==UIColor.systemRedColor) label.textColor=textColor;
        } @catch (__unused NSException *ignored) {}
    };
#pragma clang diagnostic pop
    NSString *cacheKey=[NSString stringWithFormat:@"orig6:%@%@",gray?@"gray/":@"color/",url];
    UIImage *cached=[DyyinBadgeCache() objectForKey:cacheKey];
    if (cached) { apply(cached); return; }
    NSURL *badgeURL=[NSURL URLWithString:url];
    if (!badgeURL) { if (fallback.length) DyyinRowPrependBadgeFull(label,fallback,nil,local,gray,analyzeRed,identity,cell); else if (local) apply(gray?DyyinGrayImage(local):local); return; }
    [[[NSURLSession sharedSession] dataTaskWithURL:badgeURL completionHandler:^(NSData *data, NSURLResponse *r, NSError *e){
        @try {
        UIImage *image=data.length ? DyyinTrimTransparent(DyyinCropStarGuardTail([UIImage imageWithData:data],url)) : nil;
        if (!image) { dispatch_async(dispatch_get_main_queue(),^{ if (weakCell && weakLabel) { if (fallback.length) DyyinRowPrependBadgeFull(weakLabel,fallback,nil,local,gray,analyzeRed,identity,weakCell); else if (local) apply(gray?DyyinGrayImage(local):local); } }); return; }
        if (gray) image=DyyinGrayImage(image); // 未点亮：接口彩图也灰度化，熄灭保持灰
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
void DyyinFansRowCellPrewarmBadges(void){
    static dispatch_once_t once; dispatch_once(&once,^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
            for(NSInteger lv=1;lv<=20;lv++){
                DyyinEmbeddedBadgeImage([NSString stringWithFormat:@"fans/%ld",(long)lv],
                    DyyinFansBadgeData[lv],DyyinFansBadgeLength[lv],NO);
                DyyinEmbeddedBadgeImage([NSString stringWithFormat:@"fans/%ld",(long)lv],
                    DyyinFansBadgeData[lv],DyyinFansBadgeLength[lv],YES);
            }
            DyyinEmbeddedBadgeImage(@"member-pack",DyyinMemberBadge,DyyinMemberBadgeLength,NO);
            DyyinMemberVOnlyImage(); DyyinAdminBadgeImage();
        });
    });
}
@interface DyyinFansRowCellV103 ()
@property(nonatomic,strong) UIImageView *portrait;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) UILabel *nameLabel,*handleLabel,*amountLabel,*detailLabel,*intimacyLabel,*memberLabel,*guardianLabel,*adminLabel;
@property(nonatomic,copy,readwrite) NSString *representedID;
@end
@implementation DyyinFansRowCellV103
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self=[super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor=DyyinCardBackground();
        _portrait=[UIImageView new]; _portrait.contentMode=UIViewContentModeScaleAspectFill;
        _portrait.clipsToBounds=YES; _portrait.layer.cornerRadius=24;
        _portrait.tintColor=UIColor.tertiaryLabelColor; _portrait.backgroundColor=UIColor.tertiarySystemFillColor;
        _portrait.translatesAutoresizingMaskIntoConstraints=NO;
        _nameLabel=[UILabel new]; _handleLabel=[UILabel new]; _amountLabel=[UILabel new]; _detailLabel=[UILabel new]; _intimacyLabel=[UILabel new]; _memberLabel=[UILabel new]; _guardianLabel=[UILabel new]; _adminLabel=[UILabel new];
        // 行序：名字 / 金额 / 抖音号 / 亲密度 / 粉丝灯牌 / 会员 / 星守护 / 房管。
        // 亲密度与粉丝灯牌换位（亲密度在上、灯牌在下），图标跟各自文字行，其余顺序不变。
        NSArray *labels=@[_nameLabel,_amountLabel,_handleLabel,_intimacyLabel,_detailLabel,_memberLabel,_guardianLabel,_adminLabel];
        NSArray *styles=@[UIFontTextStyleBody,UIFontTextStyleFootnote,UIFontTextStyleFootnote,UIFontTextStyleFootnote,UIFontTextStyleFootnote,UIFontTextStyleFootnote,UIFontTextStyleFootnote,UIFontTextStyleFootnote];
        for (NSUInteger i=0;i<labels.count;i++) {
            UILabel *label=labels[i]; label.font=[UIFont preferredFontForTextStyle:styles[i]];
            label.adjustsFontForContentSizeCategory=YES; label.numberOfLines=i==0 ? 1 : 0;
            label.lineBreakMode=i==0 ? NSLineBreakByTruncatingTail : NSLineBreakByWordWrapping;
            label.textColor=i==0 ? UIColor.labelColor : UIColor.secondaryLabelColor;
        }
        _handleLabel.textColor=UIColor.secondaryLabelColor; // 默认灰色，查到真号时 configureEntry 改蓝色
        _nameLabel.lineBreakMode=NSLineBreakByTruncatingTail; [_nameLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal]; _nameLabel.font=[UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]];
        _stack=[[UIStackView alloc] initWithArrangedSubviews:labels];
        _stack.axis=UILayoutConstraintAxisVertical; _stack.spacing=4; _stack.translatesAutoresizingMaskIntoConstraints=NO;
        [self.contentView addSubview:_portrait]; [self.contentView addSubview:_stack];
        [NSLayoutConstraint activateConstraints:@[
            [_portrait.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
            [_portrait.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:16],
            [_portrait.widthAnchor constraintEqualToConstant:48],[_portrait.heightAnchor constraintEqualToConstant:48],
            [_portrait.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-16],
            [_stack.leadingAnchor constraintEqualToAnchor:_portrait.trailingAnchor constant:12],
            [_stack.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-16],
            [_stack.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12],
            [_stack.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-12]]];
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
    NSString *handle=text(entry[@"handle"]);
    self.handleLabel.text=[NSString stringWithFormat:@"抖音号：%@",handle.length ? handle : @"暂未提供"];
    // 查到真号蓝色；查不到（未公开/脱敏/未匹配/暂未提供/打码/111111/全零占位）灰色，与未加入/未开通同款。
    BOOL realHandle=handle.length && ![handle isEqual:@"111111"] &&
        [handle rangeOfString:@"*"].location==NSNotFound &&
        [handle rangeOfString:@"未公开"].location==NSNotFound &&
        [handle rangeOfString:@"暂未提供"].location==NSNotFound &&
        [handle rangeOfString:@"脱敏"].location==NSNotFound &&
        [handle rangeOfString:@"未匹配"].location==NSNotFound &&
        [handle stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"0"]].length>0;
    self.handleLabel.textColor=realHandle ? UIColor.systemBlueColor : UIColor.secondaryLabelColor;
    // 1.1-47 消费金额单独一行，不挤抖音号旁。
    self.amountLabel.text=amount; self.amountLabel.hidden=!amount.length;
    self.amountLabel.textColor=UIColor.systemRedColor; // 消费金额行红色（粉丝团/星牌同款行一致）
    self.detailLabel.text=detail; self.detailLabel.hidden=!detail.length;
    self.detailLabel.textColor=UIColor.secondaryLabelColor;
    self.intimacyLabel.hidden=YES; self.intimacyLabel.text=nil;
    self.memberLabel.hidden=YES; self.memberLabel.text=nil;
    self.guardianLabel.hidden=YES; self.guardianLabel.text=nil;
    self.adminLabel.hidden=YES; self.adminLabel.text=nil;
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
    self.intimacyLabel.hidden = YES;
    self.memberLabel.hidden = YES;
    self.guardianLabel.hidden = YES;
    self.adminLabel.hidden = YES;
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
    // 恒旧格式：文字+图标每行。粉丝团行与星牌行共用本 cell，行为一致。
    [self configureEntry:entry detail:DyyinFansRelationBadgeText(row)];
    NSInteger clubLevel=[row[@"clubLevel"] isKindOfClass:NSNumber.class] ? [row[@"clubLevel"] integerValue] : 0;
    BOOL clubEmbedded=[row[@"clubState"] isEqual:@"joined"] && clubLevel>=1 && clubLevel<=20;
    // 1.1-53 会员图标定版：年会内嵌member.png橙红V年完整胶囊优先（不用card粉色图），
    // 非年会member.png裁年字橙红V完整胶囊。
    BOOL memberAnnual=[row[@"memberAnnual"] boolValue] || ([row[@"memberTypeText"] isKindOfClass:NSString.class] && [row[@"memberTypeText"] containsString:@"年会"]);
    BOOL memberEmbedded=[row[@"memberState"] isEqual:@"member"] && memberAnnual;
    // 人气榜红色粉丝团：已点亮灯牌文字红色；普通团保持主题色，未点亮保持灰。
    BOOL clubRed=[row[@"clubRed"] boolValue] || [row[@"clubColorState"] isEqual:@"red"];
    self.detailLabel.textColor=[row[@"light"] isEqual:@"lit"]
        ? (clubRed ? UIColor.systemRedColor : DyyinAccent()) : UIColor.secondaryLabelColor;
    self.intimacyLabel.text=DyyinFansRelationIntimacyText(row);
    self.intimacyLabel.textColor=UIColor.systemPinkColor;
    self.memberLabel.text=DyyinFansRelationMemberText(row);
    self.memberLabel.textColor=[row[@"memberState"] isEqual:@"member"] ? UIColor.systemOrangeColor : UIColor.secondaryLabelColor;
    self.guardianLabel.text=DyyinFansRelationGuardianText(row);
    self.guardianLabel.textColor=[row[@"guardianState"] isEqual:@"guardian"] ? UIColor.systemPurpleColor : UIColor.secondaryLabelColor;
    self.adminLabel.text=DyyinFansRelationAdminText(row);
    self.adminLabel.textColor=UIColor.systemIndigoColor;
    self.detailLabel.hidden=!self.detailLabel.text.length;
    self.intimacyLabel.hidden=!self.intimacyLabel.text.length; // 接口没给亲密度不占行
    self.memberLabel.hidden=!self.memberLabel.text.length;
    self.guardianLabel.hidden=!self.guardianLabel.text.length;
    self.adminLabel.hidden=!self.adminLabel.text.length; // 无管理证据不占行
    {
        // 灯牌图标全部恢复之前样子：本地内嵌橙色胶囊优先（已点亮橙色、未点亮灰度），
        // 不留红色接口图例外；人气榜红色粉丝团判断/总览红字/灯牌文字红色保留，
        // 但图标仍用之前那种。接口徽章图只作本地图不可用时兜底（之前行为）。
        // 成员行与星牌行共用本 cell，行为一致。
        UIImage *localClub=clubEmbedded ? DyyinEmbeddedBadgeImage([NSString stringWithFormat:@"fans/%ld",(long)clubLevel],
            DyyinFansBadgeData[clubLevel],DyyinFansBadgeLength[clubLevel],[row[@"light"] isEqual:@"unlit"]) : nil;
        NSString *clubBadgeURL=[row[@"clubBadgeURL"] isKindOfClass:NSString.class] ? row[@"clubBadgeURL"] : nil;
        if (localClub) DyyinRowPrependEmbeddedBadge(self.detailLabel,localClub);
        else if (clubBadgeURL.length)
            DyyinRowPrependBadgeFull(self.detailLabel,clubBadgeURL,row[@"clubBadgeFallbackURL"],nil,
                [row[@"light"] isEqual:@"unlit"],[row[@"light"] isEqual:@"lit"],self.representedID,self);
    }
    if ([row[@"memberState"] isEqual:@"member"]) {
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
    if ([row[@"guardianState"] isEqual:@"guardian"]) {
        // 星守护图标用之前那种带星旋纹的星守护徽章图：接口 star_guard 徽章图优先，
        // 缺失按等级（明确守护等级优先、无则灯牌等级）拼官方 star_guard_advanced 图；
        // 不要灯牌爱心胶囊、不要蓝色爱心、不要紫盾；完整显示不截断。文字不显示假 Lv。
        NSInteger guardianLevel=[row[@"guardianLevel"] isKindOfClass:NSNumber.class] ? [row[@"guardianLevel"] integerValue] : 0;
        NSInteger badgeImgLevel=guardianLevel>0?guardianLevel:(clubLevel>=1&&clubLevel<=20?clubLevel:0);
        NSString *guardURL=[row[@"guardianBadgeURL"] isKindOfClass:NSString.class] ? row[@"guardianBadgeURL"] : nil;
        if (![guardURL.lowercaseString containsString:@"star_guard"]) guardURL=nil;
        NSString *guardCdnURL=badgeImgLevel>0?[NSString stringWithFormat:@"https://p3-webcast.douyinpic.com/img/webcast/star_guard_advanced_badge_%ld_xmp.png~tplv-obj.image",(long)badgeImgLevel]:nil;
        if (guardURL.length)
            DyyinRowPrependBadgeFallback(self.guardianLabel,guardURL,guardCdnURL,self.representedID,self);
        else if (guardCdnURL.length)
            DyyinRowPrependBadge(self.guardianLabel,guardCdnURL,self.representedID,self);
        // 无等级又无接口图：不显示图标，不拿爱心胶囊冒充
    }
    if (self.adminLabel.text.length) {
        // 房管文字+图标：粉红渐变圆形白字「管」本地绘制，紧跟「直播间房管」文字后。
        DyyinRowPrependEmbeddedBadge(self.adminLabel,DyyinAdminBadgeImage());
    }
    self.accessoryType=UITableViewCellAccessoryNone; self.selectionStyle=UITableViewCellSelectionStyleNone;
    } @catch (__unused NSException *ignored) {}
}
@end
