// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
// 徽章图主色分析：非透明像素里红色占比（橙色胶囊绿通道高，不算红；灰图饱和像素少判不出）。
// ratioOut 回红色占比（0~1），coloredOut 回饱和彩色像素占比；返回是否判红（阈值保守）。
BOOL DyyinFansBadgeImageLooksRed(UIImage *image, double *ratioOut, double *coloredOut);
void DyyinFansRowCellPrewarmBadges(void); // 1.1.4 后台预解码内嵌徽章，首屏cell不现解码卡帧
@interface DyyinFansRowCellV103 : UITableViewCell
@property(nonatomic,copy,readonly) NSString *representedID;
- (void)configureEntry:(NSDictionary *)entry detail:(NSString *)detail;
- (void)configureCheckinRow:(NSDictionary *)row account:(NSString *)account selected:(BOOL)selected;
- (void)configureRelation:(NSDictionary *)row;
@end
