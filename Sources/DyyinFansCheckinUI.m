// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansCheckin.h"
#import "DyyinCore.h"

void DyyinPresentFansCheckin(UIViewController *source) {
    UIViewController *page = DyyinSettingsPageController(@"fansCheckin");
    if (source.navigationController) [source.navigationController pushViewController:page animated:YES];
    else DyyinPresentController(source, page);
}
