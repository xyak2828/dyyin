// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT BOOL DyyinArchiveCanLocate(NSDictionary *record);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DyyinArchiveLocalMedia(NSDictionary *record);
FOUNDATION_EXPORT UIImage *DyyinArchivePreviewImage(NSDictionary *record);
FOUNDATION_EXPORT void DyyinArchiveLocateMessage(UIViewController *source, NSDictionary *record);
FOUNDATION_EXPORT void DyyinArchiveCellWillReuse(UITableViewCell *cell);
