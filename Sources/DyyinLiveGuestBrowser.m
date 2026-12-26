// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveGuestBrowser.h"
#import "DyyinCredentialPage.h"
#import "DyyinCore.h"
#import "DyyinLiveGuestTransport.h"
#import "DyyinLiveTools.h"

@interface DyyinGuestBrowserControllerV103 : DyyinCredentialPageV103 @end
@implementation DyyinGuestBrowserControllerV103
- (void)readCandidate:(void (^)(NSDictionary *,NSString *))reply {
    if (DyyinLiveToolsHasOpenRoom()) { reply(nil,@"请退出直播间后再更新游客 ttwid。"); return; }
    [self.web.configuration.websiteDataStore.httpCookieStore getAllCookies:^(NSArray *cookies) {
        BOOL rejected=NO;
        NSString *value=DyyinGuestCookieCandidate(cookies,NSDate.date,&rejected);
        reply(value.length ? @{@"identity":value} : nil, rejected ? @"网页包含登录态，请返回后重新以游客身份打开。" : nil);
    }];
}
- (BOOL)storeCandidate:(NSDictionary *)candidate {
    if (DyyinLiveToolsHasOpenRoom()) return NO;
    NSString *value=candidate[@"identity"];
    if (!value.length) return NO;
    DyyinSet(@"liveTools.ttwid",value);
    return [value isEqual:DyyinString(@"liveTools.ttwid")];
}
@end
void DyyinPresentGuestBrowser(UIViewController *source) {
    if (DyyinLiveToolsHasOpenRoom()) { DyyinToast(@"请退出直播间后再获取游客 ttwid"); return; }
    DyyinGuestBrowserControllerV103 *page=[DyyinGuestBrowserControllerV103 new];
    page.title=@"获取游客 ttwid"; page.startURL=[NSURL URLWithString:@"https://www.douyin.com/"];
    page.browserUserAgent=@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_5 like Mac OS X) AppleWebKit/605.1.15 Version/16.5 Mobile/15E148 Safari/604.1";
    page.instructions=@"请保持游客状态。网页签发 ttwid 后会提示保存。";
    page.resultTitle=@"游客 ttwid 获取成功"; page.resultDetail=@"保存到本机，供直播隐身模式使用。";
    page.savedMessage=@"游客 ttwid 已保存"; DyyinPresentController(source,page);
}
