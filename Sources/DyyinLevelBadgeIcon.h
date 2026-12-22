// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

// 抖音消费等级徽章图（Lv.1~75，随包安装在 Application Support/dyyin/grade_badges/）。
// 等级 <1 返回 nil（官方语义不显示）；>75 用 75 级图。
UIImage *DyyinLevelBadgeImage(NSInteger level);
// 只保留图标：把 text 中 "Lv.<level>" 文字原位换成徽章图标（图标自带等级数字）；
// 找不到 Lv. 时追加到末尾；等级 >75 保留文字（图标封顶 75，避免数字不实）。
// 无徽章图（等级 <1 无真实等级）时返回带 font/color 的纯文本富文本，不冒充图标。
NSAttributedString *DyyinLevelBadgeAttributedText(NSString *text, NSInteger level, UIFont *font, UIColor *color);
// 样式页预览专用：不受星牌查询开关影响，始终显示图标以便调样式。
NSAttributedString *DyyinLevelBadgePreviewAttributedText(NSString *text, NSInteger level, UIFont *font, UIColor *color);
