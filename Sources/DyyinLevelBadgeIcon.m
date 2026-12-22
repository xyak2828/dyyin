// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLevelBadgeIcon.h"
#import "DyyinCore.h"
#import "DyyinGradeBadgeData.h"
#include <dlfcn.h>

static NSString *DyyinGradeBadgesDirectory(void) {
    static NSString *directory;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray<NSString *> *candidates = [NSMutableArray array];
        // 以本 dylib 位置推导：.../Library/MobileSubstrate/DynamicLibraries/dyyin.dylib
        // 资源在同级 .../Library/Application Support/dyyin/grade_badges（rootless 为 /var/jb 前缀）。
        Dl_info info;
        if (dladdr((const void *)DyyinGradeBadgesDirectory, &info) && info.dli_fname) {
            NSString *library = [[[[NSString stringWithUTF8String:info.dli_fname]
                stringByDeletingLastPathComponent] stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
            [candidates addObject:[library stringByAppendingPathComponent:@"Application Support/dyyin/grade_badges"]];
        }
        [candidates addObject:@"/var/jb/Library/Application Support/dyyin/grade_badges"];
        [candidates addObject:@"/Library/Application Support/dyyin/grade_badges"];
        for (NSString *candidate in candidates) {
            BOOL isDirectory = NO;
            if ([NSFileManager.defaultManager fileExistsAtPath:candidate isDirectory:&isDirectory] && isDirectory) {
                directory = [candidate copy];
                break;
            }
        }
        if (!directory) directory = candidates.firstObject ?: @"";
    });
    return directory;
}

UIImage *DyyinLevelBadgeImage(NSInteger level) {
    @try {
    if (level < 0) return nil; // 0级用内嵌灰度图标
    if (level > 75) level = 75;
    static NSCache<NSNumber *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 80; });
    UIImage *image = [cache objectForKey:@(level)];
    if (image) return image;
    // 优先内嵌数据（只注入 dylib 未装 deb 资源时也能显示），外部文件仅作兜底。
    NSData *embedded = [NSData dataWithBytes:DyyinGradeBadgeData[level] length:DyyinGradeBadgeLength[level]];
    image = [UIImage imageWithData:embedded];
    if (!image) {
        NSString *path = [DyyinGradeBadgesDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat:@"new_user_grade_level_v1_%ld.png", (long)level]];
        image = [UIImage imageWithContentsOfFile:path];
    }
    if (image) [cache setObject:image forKey:@(level)];
    return image;
    } @catch (__unused NSException *ignored) { return nil; }
}

static NSAttributedString *DyyinLevelBadgeAttributedTextInternal(NSString *text, NSInteger level, UIFont *font, UIColor *color, BOOL forceIcon) {
    @try {
    if (![text isKindOfClass:NSString.class]) text = @"";
    font = font ?: [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    NSMutableDictionary *attributes = [@{NSFontAttributeName: font} mutableCopy];
    if (color) attributes[NSForegroundColorAttributeName] = color;
    NSMutableAttributedString *result = [[NSMutableAttributedString alloc] initWithString:text attributes:attributes];
    // 只显示文字开关：开且未开只显示图标时不显示消费等级徽章图标；启用开关只管功能。
    if (!forceIcon && DyyinBool(@"fans.textOnly") && !DyyinBool(@"fans.iconOnly")) return result;
    UIImage *image = DyyinLevelBadgeImage(level);
    if (!image) return result;
    // 徽章原图 96x48（2:1），按文字行高缩放，基线与 capHeight 对齐，不撑破行高。
    CGFloat height = MAX(12, MIN(font.lineHeight, font.pointSize * 1.25));
    NSTextAttachment *attachment = [NSTextAttachment new];
    attachment.image = image;
    attachment.bounds = CGRectMake(0, (font.capHeight - height) / 2, height * 2, height);
    NSAttributedString *icon = [NSAttributedString attributedStringWithAttachment:attachment];
    NSString *marker = [NSString stringWithFormat:@"Lv.%ld", (long)level];
    NSRange range = [text rangeOfString:marker];
    // 只保留图标：图标本身带等级数字，去掉 "Lv.X" 文字、原位换成图标。
    // 等级 >75 时图标只能用 75 级图，保留文字避免图标数字与真实等级不符。
    if (range.location != NSNotFound && level <= 75) {
        [result replaceCharactersInRange:range withAttributedString:icon];
        return result;
    }
    NSUInteger insertAt = range.location != NSNotFound ? NSMaxRange(range) : text.length;
    if (insertAt > result.length) insertAt = result.length;
    [result insertAttributedString:[[NSAttributedString alloc] initWithString:@" " attributes:attributes] atIndex:insertAt];
    [result insertAttributedString:icon atIndex:MIN(insertAt + 1, result.length)];
    return result;
    } @catch (__unused NSException *ignored) {
        return [[NSAttributedString alloc] initWithString:[text isKindOfClass:NSString.class] ? text : @""];
    }
}
NSAttributedString *DyyinLevelBadgeAttributedText(NSString *text, NSInteger level, UIFont *font, UIColor *color) {
    return DyyinLevelBadgeAttributedTextInternal(text, level, font, color, NO);
}
NSAttributedString *DyyinLevelBadgePreviewAttributedText(NSString *text, NSInteger level, UIFont *font, UIColor *color) {
    return DyyinLevelBadgeAttributedTextInternal(text, level, font, color, YES);
}
