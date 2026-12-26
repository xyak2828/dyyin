// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinCommentStyleEditor.h"
#import "DyyinCommentColor.h"
#import "DyyinCore.h"

static NSAttributedString *DyyinCommentRenderPlan(NSDictionary *plan) {
    NSMutableAttributedString *preview=[[NSMutableAttributedString alloc] initWithString:plan[@"text"]
        attributes:@{NSForegroundColorAttributeName:UIColor.labelColor}];
    NSArray *segments=plan[@"segments"];

    for (NSDictionary *segment in segments.reverseObjectEnumerator) {
        NSRange range=[segment[@"range"] rangeValue];
        if (NSMaxRange(range)>preview.length) continue;
        NSInteger type=[segment[@"type"] integerValue];
        [preview addAttribute:NSForegroundColorAttributeName value:UIColor.systemBlueColor range:range];
        NSDictionary *style=DyyinCommentStyleForType(type);
        if ([style[@"textOnly"] boolValue]) continue;
        UIImage *icon=DyyinMenuIcon(style[@"icon"]);
        if (!icon) continue;
        NSTextAttachment *attachment=[NSTextAttachment new];
        attachment.image=[icon imageWithTintColor:UIColor.systemBlueColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        attachment.bounds=CGRectMake(0,-3,19,19);
        [preview insertAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]
            atIndex:type==14 ? NSMaxRange(range) : range.location];
    }
    return preview;
}

NSAttributedString *DyyinCommentStylePreview(NSString *sample, NSArray *rules, BOOL enabled) {
    NSDictionary *plan=enabled ? DyyinCommentSymbolPreview(sample,rules) : @{@"text":sample ?: @"",@"segments":@[]};
    return DyyinCommentRenderPlan(plan);
}

NSAttributedString *DyyinCommentPresetStylePreview(NSString *sample, NSInteger type, NSString *pattern) {
    return DyyinCommentRenderPlan(DyyinCommentPresetPreview(sample,type,pattern));
}

@interface DyyinCommentPresetTypePickerV103 : UITableViewController
@end
@implementation DyyinCommentPresetTypePickerV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"选择蓝字标识"; DyyinStyleController(self);
    self.tableView.rowHeight=UITableViewAutomaticDimension; self.tableView.estimatedRowHeight=72;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return DyyinCommentStyles().count; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"点选后立即保存。评论和回复直接按所选标识与排列发送，无需添加符号。图标为样式示意，最终显示以抖音为准。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    NSDictionary *style=DyyinCommentStyles()[path.row];
    cell.backgroundColor=DyyinCardBackground(); cell.tintColor=DyyinAccent();
    cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.textLabel.adjustsFontForContentSizeCategory=YES; cell.detailTextLabel.adjustsFontForContentSizeCategory=YES;
    cell.textLabel.numberOfLines=0; cell.detailTextLabel.numberOfLines=0;
    cell.textLabel.text=style[@"name"]; cell.detailTextLabel.text=style[@"hint"];
    cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
    cell.imageView.image=DyyinMenuIcon(style[@"icon"]); cell.imageView.tintColor=UIColor.systemBlueColor;
    cell.accessoryType=[style[@"type"] isEqual:[DyyinPreferences() objectForKey:@"comments.presetType"]] ?
        UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",style[@"name"],style[@"hint"]];
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (![DyyinString(@"comments.publishColor") isEqual:@"preset"]) {
        DyyinToast(@"请先选择预设蓝字"); return;
    }
    NSArray *styles=DyyinCommentStyles();
    if (path.section!=0 || (NSUInteger)path.row>=styles.count) return;
    DyyinSet(@"comments.presetType",styles[path.row][@"type"]);
    if (self.navigationController.viewControllers.count>1) [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}
@end

void DyyinPresentCommentPresetTypePicker(UIViewController *source) {
    if (![DyyinString(@"comments.publishColor") isEqual:@"preset"]) return;
    DyyinPresentController(source,[DyyinCommentPresetTypePickerV103 new]);
}

@interface DyyinCommentSymbolEditorV103 : UITableViewController
@property(nonatomic,copy) NSArray *originalRules;
@property(nonatomic,strong) NSMutableArray *draft;
@property(nonatomic) NSUInteger index;
@property(nonatomic,weak) UIAlertController *symbolAlert;
@end

@implementation DyyinCommentSymbolEditorV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"蓝字符号与标识";
    DyyinStyleController(self);
    self.tableView.rowHeight=UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight=66;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone
        target:self action:@selector(save)];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section==2 ? DyyinCommentStyles().count : 1;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"效果预览",@"标记符号",@"选择蓝字标识"][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section==1) return @"输入时用左右符号包住文字。支持与其他组混用；嵌套或未闭合符号保留原文。";
    if (section==2) return @"选择后点右上角保存。图标用于区分样式，实际发布显示以抖音为准。";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor=DyyinCardBackground(); cell.tintColor=DyyinAccent();
    cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.textLabel.adjustsFontForContentSizeCategory=YES;
    cell.detailTextLabel.adjustsFontForContentSizeCategory=YES;
    cell.textLabel.numberOfLines=0; cell.detailTextLabel.numberOfLines=0;
    cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
    NSDictionary *rule=self.draft[self.index];
    NSDictionary *style=DyyinCommentStyleForType([rule[@"type"] integerValue]);
    if (path.section==0) {
        NSString *sample=[NSString stringWithFormat:@"%@你好呀%@",rule[@"open"],rule[@"close"]];
        cell.textLabel.attributedText=DyyinCommentStylePreview(sample,self.draft,YES);
        cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ · 输入 %@",style[@"name"],sample];
        cell.selectionStyle=UITableViewCellSelectionStyleNone;
        cell.accessibilityLabel=[NSString stringWithFormat:@"%@，%@，你好呀",style[@"name"],style[@"hint"]];
    } else if (path.section==1) {
        cell.textLabel.text=[NSString stringWithFormat:@"%@文字%@",rule[@"open"],rule[@"close"]];
        cell.detailTextLabel.text=@"点击修改左右符号";
        cell.imageView.image=DyyinMenuIcon(@"textformat");
        cell.imageView.tintColor=DyyinAccent();
        cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    } else {
        NSDictionary *choice=DyyinCommentStyles()[path.row];
        cell.textLabel.text=choice[@"name"]; cell.detailTextLabel.text=choice[@"hint"];
        cell.imageView.image=DyyinMenuIcon(choice[@"icon"]); cell.imageView.tintColor=UIColor.systemBlueColor;
        cell.accessoryType=[choice[@"type"] isEqual:rule[@"type"]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        cell.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",choice[@"name"],choice[@"hint"]];
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section==1) { [self editMarkers]; return; }
    if (path.section!=2 || (NSUInteger)path.row>=DyyinCommentStyles().count) return;
    NSMutableDictionary *rule=[self.draft[self.index] mutableCopy];
    rule[@"type"]=DyyinCommentStyles()[path.row][@"type"];
    self.draft[self.index]=rule;
    [self.tableView reloadData];
}
- (NSArray *)markerDraft {
    if (!self.symbolAlert || self.symbolAlert.textFields.count!=2 || self.index>=self.draft.count) return nil;
    NSMutableArray *rules=[self.draft mutableCopy];
    NSMutableDictionary *rule=[rules[self.index] mutableCopy];
    rule[@"open"]=self.symbolAlert.textFields[0].text ?: @"";
    rule[@"close"]=self.symbolAlert.textFields[1].text ?: @"";
    rules[self.index]=rule;
    return rules;
}
- (void)markersChanged:(UITextField *)field {
    NSArray *rules=[self markerDraft];
    NSString *problem=DyyinCommentSymbolValidation(rules);
    self.symbolAlert.actions.lastObject.enabled=problem==nil;
    self.symbolAlert.message=problem ?: @"左右符号可以相同，例如 B文字B。不能与其他组起始符号相同或互为前缀。";
}
- (void)editMarkers {
    NSDictionary *rule=self.draft[self.index];
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"修改标记符号" message:nil preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle=DyyinInterfaceStyle(); alert.view.tintColor=DyyinAccent(); self.symbolAlert=alert;
    for (NSString *key in @[@"open",@"close"]) [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text=rule[key]; field.placeholder=[key isEqual:@"open"] ? @"起始符号" : @"结束符号";
        field.accessibilityLabel=field.placeholder;
        field.autocorrectionType=UITextAutocorrectionTypeNo; field.autocapitalizationType=UITextAutocapitalizationTypeNone;
        field.smartQuotesType=UITextSmartQuotesTypeNo; field.smartDashesType=UITextSmartDashesTypeNo;
        [field addTarget:self action:@selector(markersChanged:) forControlEvents:UIControlEventEditingChanged];
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf=self;
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSArray *rules=[weakSelf markerDraft];
        if (DyyinCommentSymbolValidation(rules)) return;
        weakSelf.draft=[rules mutableCopy]; [weakSelf.tableView reloadData];
    }]];
    [self markersChanged:nil]; [self presentViewController:alert animated:YES completion:nil];
}
- (void)save {
    NSString *problem=DyyinCommentSymbolValidation(self.draft);
    if (problem) { DyyinToast(problem); return; }
    if (![DyyinString(@"comments.publishColor") isEqual:@"symbols"]) {
        DyyinToast(@"请先开启符号标记蓝字"); return;
    }
    NSArray *current=DyyinCommentSymbolRules([DyyinPreferences() objectForKey:@"comments.colorSymbols"]);
    if (![current isEqualToArray:self.originalRules]) {
        DyyinShowNotice(self,@"符号设置已更新",@"请返回评论设置后重新打开，避免覆盖刚保存的修改。"); return;
    }
    DyyinSet(@"comments.colorSymbols",[self.draft copy]);
    if (self.navigationController.viewControllers.count>1)
        [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}
@end

void DyyinPresentCommentSymbolEditor(UIViewController *source, NSUInteger index) {
    NSArray *rules=DyyinCommentSymbolRules([DyyinPreferences() objectForKey:@"comments.colorSymbols"]);
    if (index>rules.count || index>=8) return;
    DyyinCommentSymbolEditorV103 *editor=[DyyinCommentSymbolEditorV103 new];
    editor.originalRules=rules; editor.draft=[rules mutableCopy]; editor.index=index;
    if (index==rules.count) {
        NSDictionary *rule=DyyinCommentSuggestedSymbolRule(rules);
        if (!rule) { DyyinToast(@"请先调整已有符号，避免新组与它们重叠"); return; }
        [editor.draft addObject:rule];
    }
    DyyinPresentController(source,editor);
}

#pragma mark - Comment sorting button appearance (iOS 14+)
#import "DyyinCommentSortAppearance.h"
#import "DyyinButtonAsset.h"
#import "DyyinLiveEntryAsset.h"
#import <PhotosUI/PhotosUI.h>
#import <dlfcn.h>

#import "DyyinCommentIconCrop.h"
typedef NS_ENUM(NSInteger, DyyinSortIconRow) {
    DyyinSortIconPhotos, DyyinSortIconFiles, DyyinSortIconCrop, DyyinSortIconBackground, DyyinSortIconReset
};
@interface DyyinCommentSortAppearanceEditorV103 : UITableViewController <PHPickerViewControllerDelegate>
@property(nonatomic) NSUInteger selectionGeneration;
@property(nonatomic) UIUserInterfaceStyle selectingStyle;
@property(nonatomic) BOOL loading;
@end
@implementation DyyinCommentSortAppearanceEditorV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title=@"排序按钮外观"; DyyinStyleController(self); }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section<2 ? 5 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return section==0?@"浅色模式":section==1?@"深色模式":@"全部外观"; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section<2 ? @"原图导入保留透明像素和 GIF、APNG 动画。需要调整静态图时可选裁剪。" : @"深浅色配置分别保存，随当前主题切换。取消选图或裁剪会保留原设置。";
}
- (UIUserInterfaceStyle)styleForSection:(NSInteger)section { return section==1?UIUserInterfaceStyleDark:UIUserInterfaceStyleLight; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.textColor=UIColor.labelColor; cell.backgroundColor=DyyinCardBackground(); cell.detailTextLabel.numberOfLines=0;
    UIUserInterfaceStyle style=[self styleForSection:indexPath.section];
    if (indexPath.section==2) { cell.textLabel.text=@"全部恢复默认"; cell.detailTextLabel.text=@"恢复浅色和深色的图标与背景"; }
    else if (indexPath.row==DyyinSortIconCrop) {
        cell.textLabel.text=self.loading&&self.selectingStyle==style ? @"正在读取图片…" : @"选择图片并裁剪";
        cell.detailTextLabel.text=@"拖动定位 · 双指缩放 · 圆形 / 方形";
        UIImage *icon=DyyinCommentSortIconForStyle(style);
        UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat]; format.opaque=NO;
        cell.imageView.image=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(40,40) format:format] imageWithActions:^(__unused UIGraphicsImageRendererContext *c){
            CGFloat scale=MIN(40/MAX(1,icon.size.width),40/MAX(1,icon.size.height));
            CGSize size=CGSizeMake(icon.size.width*scale,icon.size.height*scale);
            [icon drawInRect:CGRectMake((40-size.width)/2,(40-size.height)/2,size.width,size.height)];
        }];
        cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row==DyyinSortIconBackground) {
        cell.textLabel.text=@"透明背景"; UISwitch *control=[UISwitch new]; control.tag=style;
        control.on=DyyinCommentSortTransparentForStyle(style); [control addTarget:self action:@selector(toggleBackground:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView=control; cell.selectionStyle=UITableViewCellSelectionStyleNone;
    } else if (indexPath.row==DyyinSortIconPhotos || indexPath.row==DyyinSortIconFiles) {
        cell.textLabel.text=indexPath.row==DyyinSortIconPhotos ? @"从相册导入原图" : @"从文件导入原图";
        cell.detailTextLabel.text=@"透明 PNG、GIF、APNG";
        NSString *token=DyyinString(DyyinSortButtonAssetKey(style));
        if (indexPath.row==DyyinSortIconPhotos && DyyinIsLiveEntryAsset(token)) {
            DyyinLiveEntryImageViewV103 *preview=[[DyyinLiveEntryImageViewV103 alloc] initWithFrame:CGRectMake(0,0,36,36)];
            cell.accessoryView=preview;
            DyyinLoadLiveEntryAsset(token,^(UIImage *image){ preview.image=image; });
        }
    } else { cell.textLabel.text=indexPath.section==1?@"仅恢复深色默认":@"仅恢复浅色默认"; cell.detailTextLabel.text=@"恢复本模式的图标与背景，保留另一模式"; }
    return cell;
}
- (void)toggleBackground:(UISwitch *)control { DyyinCommentSortSetTransparentForStyle(control.on,(UIUserInterfaceStyle)control.tag); }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section==2 || indexPath.row==DyyinSortIconReset) {
        self.selectionGeneration++; self.loading=NO;
        for (NSNumber *theme in @[@(UIUserInterfaceStyleLight),@(UIUserInterfaceStyleDark)])
            if (indexPath.section==2 || theme.integerValue==[self styleForSection:indexPath.section])
                DyyinSetButtonAsset(DyyinSortButtonAssetKey(theme.integerValue),nil);
        if (indexPath.section==2) DyyinCommentSortResetAllAppearance(); else DyyinCommentSortResetAppearanceForStyle([self styleForSection:indexPath.section]);
        [self.tableView reloadData]; return;
    }
    if (indexPath.row==DyyinSortIconFiles || indexPath.row==DyyinSortIconPhotos) {
        self.selectionGeneration++;
        self.loading=NO;
        NSString *key=DyyinSortButtonAssetKey([self styleForSection:indexPath.section]);
        UIUserInterfaceStyle chosen=[self styleForSection:indexPath.section];
        DyyinChooseButtonAsset(self,key,indexPath.row==DyyinSortIconFiles,^{ DyyinCommentSortSetTransparentForStyle(YES,chosen); [self.tableView reloadData]; });
        return;
    }
    if (indexPath.row!=DyyinSortIconCrop || self.loading || self.presentedViewController) return;
    static void *framework; if (!framework) framework=dlopen("/System/Library/Frameworks/PhotosUI.framework/PhotosUI",RTLD_LAZY|RTLD_LOCAL);
    Class configClass=NSClassFromString(@"PHPickerConfiguration"), pickerClass=NSClassFromString(@"PHPickerViewController"),filterClass=NSClassFromString(@"PHPickerFilter");
    if (!framework || !configClass || !pickerClass || !filterClass) { DyyinToast(@"系统照片选择器暂不可用"); return; }
    self.selectingStyle=[self styleForSection:indexPath.section];
    PHPickerConfiguration *configuration=[[configClass alloc] init]; configuration.selectionLimit=1; configuration.filter=[filterClass imagesFilter];
    configuration.preferredAssetRepresentationMode=PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker=[[pickerClass alloc] initWithConfiguration:configuration]; picker.delegate=self; [self presentViewController:picker animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSUInteger generation=++self.selectionGeneration; UIUserInterfaceStyle style=self.selectingStyle;
    NSItemProvider *provider=results.firstObject.itemProvider;
    __weak typeof(self) weak=self;
    [picker dismissViewControllerAnimated:YES completion:^{
        typeof(self) owner=weak; if (!owner || !provider || generation!=owner.selectionGeneration) return;
        [owner loadProvider:provider style:style generation:generation];
    }];
}
- (void)loadProvider:(NSItemProvider *)provider style:(UIUserInterfaceStyle)style generation:(NSUInteger)generation {
    NSString *type=[provider hasItemConformingToTypeIdentifier:@"public.png"] ? @"public.png" : @"public.image";
    if (![provider hasItemConformingToTypeIdentifier:type]) { DyyinToast(@"请选择可读取的图片"); return; }
    self.loading=YES; [self.tableView reloadData]; __weak typeof(self) weak=self;
    [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url,NSError *readError) {
        NSNumber *size=nil; if (url.isFileURL) [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        NSData *data=nil;
        if (!readError && size.unsignedLongLongValue>0 && size.unsignedLongLongValue<=12*1024*1024)
            data=[NSData dataWithContentsOfURL:url options:0 error:nil];
        UIImage *image=data ? DyyinCommentSortDecodeCropSource(data) : nil;
        dispatch_async(dispatch_get_main_queue(),^{
            typeof(self) strong=weak; if (!strong || generation!=strong.selectionGeneration) return;
            strong.loading=NO; [strong.tableView reloadData];
            if (!image) { DyyinToast(@"读取图片失败或超过12MB，原图标未改变"); return; }
            if (strong.navigationController.topViewController!=strong) return;
            DyyinPresentCommentIconCrop(strong,image,^(NSData *png){
                typeof(self) editor=weak; if (!editor || editor.selectionGeneration!=generation) return;
                NSError *error=nil; if (!DyyinCommentSortSaveIconDataForStyle(png,style,&error)) DyyinToast(error.localizedDescription ?: @"保存失败，原图标未改变");
                else DyyinSetButtonAsset(DyyinSortButtonAssetKey(style),nil);
                [editor.tableView reloadData];
            });
        });
    }];
}
@end
void DyyinPresentCommentSortAppearanceEditor(UIViewController *source) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinPresentCommentSortAppearanceEditor(source); }); return; }
    if (source) DyyinPresentController(source,[DyyinCommentSortAppearanceEditorV103 new]);
}
