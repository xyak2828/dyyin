// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import "DyyinRadarMonitor.h"
UIWindow *DyyinRadarActiveWindow(void);
UIViewController *DyyinRadarTopController(UIViewController *controller);
UIUserInterfaceStyle DyyinRadarStyle(void);
UIColor *DyyinRadarAccent(void);
UIColor *DyyinRadarButtonColor(void);
UILabel *DyyinRadarLabel(NSString *text, CGFloat size, UIFontWeight weight);
UITableViewCell *DyyinRadarCell(NSString *title, NSString *subtitle, NSString *symbol, BOOL disclosure);
UITableViewCell *DyyinRadarPersonCell(NSDictionary *person, NSString *subtitle, BOOL disclosure);
void DyyinRadarToast(UIViewController *presenter, NSString *message);
void DyyinRadarMessage(UIViewController *presenter, NSString *title, NSString *message);
void DyyinRadarConfirm(UIViewController *presenter, NSString *title, NSString *message, NSString *button, dispatch_block_t action);
void DyyinRadarSheet(UIViewController *presenter, NSString *title, NSArray<NSString *> *options, void (^chosen)(NSUInteger index));
void DyyinRadarCopy(UIViewController *presenter, NSString *text);
void DyyinRadarCopySignature(UIViewController *presenter, id signature);
void DyyinRadarOpenVideo(UIViewController *presenter, NSString *videoID);
void DyyinRadarOpenSettings(UIViewController *source);
@interface DyyinRadarTableControllerV103 : UITableViewController
- (void)refresh;
- (void)updateTheme;
- (BOOL)checkAccount:(NSString *)account;
@end
@interface DyyinRadarSettingsControllerV103 : DyyinRadarTableControllerV103
@end
@interface DyyinRadarPeoplePickerV103 : DyyinRadarTableControllerV103
@end
@interface DyyinRadarHistoryControllerV103 : DyyinRadarTableControllerV103
@property(nonatomic, copy) NSString *personID;
@end
@interface DyyinRadarPersonControllerV103 : DyyinRadarTableControllerV103
@property(nonatomic, copy) NSString *personID;
@end
@interface DyyinRadarRecordControllerV103 : DyyinRadarTableControllerV103
@property(nonatomic, copy) NSDictionary *record;
@end
void DyyinRadarShowNotice(NSArray<NSDictionary *> *events);
void DyyinRadarDismissNotice(void);
