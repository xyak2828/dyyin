// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

@interface DyyinLAOverlayV103 : UIViewController
- (instancetype)initWithPage:(UIViewController *)page;
@property(nonatomic,copy) dispatch_block_t willClose, didClose;
- (BOOL)showFromController:(UIViewController *)source;
- (void)closeAnimated:(BOOL)animated;
- (void)closeAnimated:(BOOL)animated completion:(dispatch_block_t)completion;
@end

@interface DyyinLAPageV103 : UIViewController <UITableViewDataSource,UITableViewDelegate>
@property(nonatomic,readonly,strong) UITableView *table;
@property(nonatomic,readonly,strong) UILabel *heading,*subtitle;
@property(nonatomic,readonly,strong) UIStackView *actions;
- (UITableViewStyle)analysisTableStyle;
- (void)addCloseAction;
- (void)setSubtitleSpinning:(BOOL)spinning;
- (void)exitCard;
@end
UIButton *DyyinLAPill(NSString *title,NSString *symbol,NSString *accessibility,id target,SEL action);
UIView *DyyinLASection(NSString *title,NSString *symbol,NSString *badge);
UIView *DyyinLATeamHeader(NSString *title, NSString *badge, NSArray *urls, NSString *uid);
UIView *DyyinLACollapsibleTeamHeader(NSString *title, NSString *badge, NSArray *urls, NSString *uid, BOOL expanded, dispatch_block_t toggle);
void DyyinLASetSectionBadge(UITableViewHeaderFooterView *view,NSString *badge);
NSString *DyyinLATimeLabel(id timestamp);
void DyyinLAStyleStatus(UILabel *label, NSInteger state);

@interface DyyinLAAnchorCellV103 : UITableViewCell
@property(nonatomic,copy) dispatch_block_t openPK, openRoom;
@property(nonatomic,readonly,copy) NSString *rowKey;
- (void)bind:(NSDictionary *)row current:(BOOL)current rankLoading:(BOOL)rankLoading roomLoading:(BOOL)roomLoading;
@end

@interface DyyinLAContributorCellV103 : UITableViewCell
- (void)setGrouped:(BOOL)grouped last:(BOOL)last;
- (void)bind:(NSDictionary *)row avatarURLs:(NSArray *)urls rank:(NSString *)rank pk:(BOOL)pk;
@end

@interface DyyinLAJumpPromptV103 : UIView
- (instancetype)initWithAnchor:(NSDictionary *)anchor;
- (void)showIn:(UIView *)host;
- (void)setMessage:(NSString *)text canJump:(BOOL)enabled;
@property(nonatomic,copy) dispatch_block_t confirm,cancel;
@end

@interface DyyinLAStateViewV103 : UIView
- (void)setTitle:(NSString *)title detail:(NSString *)detail loading:(BOOL)loading;
@end
@interface DyyinLAStateCellV103 : UITableViewCell
- (void)setGrouped:(BOOL)grouped last:(BOOL)last;
- (void)setTitle:(NSString *)title detail:(NSString *)detail loading:(BOOL)loading;
@end

@interface DyyinLAPKScoreViewV103 : UIView
- (void)bindSeats:(NSArray *)seats teamScores:(NSArray *)teams anchor:(NSDictionary *)anchor profiles:(NSDictionary *)profiles finished:(BOOL)finished settled:(BOOL)settled;
@end
