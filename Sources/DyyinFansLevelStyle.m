// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinFansLevelBadge.h"
#import "DyyinLevelBadgeIcon.h"

static NSDictionary *DyyinLevelNormalize(id value) {
    NSDictionary *input = [value isKindOfClass:NSDictionary.class] ? value : @{};
    double legacyScale = [input[@"scale"] isKindOfClass:NSNumber.class] ? [input[@"scale"] doubleValue] : 1;
    double capsuleScale = [input[@"capsuleScale"] isKindOfClass:NSNumber.class] ? [input[@"capsuleScale"] doubleValue] : legacyScale;
    double fontScale = [input[@"fontScale"] isKindOfClass:NSNumber.class] ? [input[@"fontScale"] doubleValue] : legacyScale;
    return @{@"capsuleScale": @(isfinite(capsuleScale) ? MAX(.7, MIN(1.4, capsuleScale)) : 1),
             @"fontScale": @(isfinite(fontScale) ? MAX(.75, MIN(1.4, fontScale)) : 1),
             @"text": [input[@"text"] isKindOfClass:NSString.class] ? input[@"text"] : @"#FFFFFF",
             @"fill": [input[@"fill"] isKindOfClass:NSString.class] ? input[@"fill"] : @"#684AB2",
             @"fillEnabled": [input[@"fillEnabled"] isKindOfClass:NSNumber.class] ? input[@"fillEnabled"] : @NO};
}
NSDictionary *DyyinFansLevelStyle(void) {
    NSMutableDictionary *style = [DyyinLevelNormalize([DyyinPreferences() objectForKey:@"fans.levelAppearance"]) mutableCopy];
    // 「胶囊彩色底」开关（默认关）单独持久化，设置页与样式页共用同一状态。
    style[@"fillEnabled"] = @(DyyinBool(@"fans.levelFillEnabled"));
    return style;
}

@interface DyyinFansLevelLabelV103 ()
@property(nonatomic) CGFloat capsuleScale;
@property(nonatomic) UIActivityIndicatorView *loadingIndicator;
- (void)configureLevel:(NSNumber *)level style:(NSDictionary *)style preview:(BOOL)preview;
@end
@implementation DyyinFansLevelLabelV103
- (void)configureLevel:(NSNumber *)level style:(NSDictionary *)style { [self configureLevel:level style:style preview:NO]; }
- (void)configureLevelPreview:(NSNumber *)level style:(NSDictionary *)style { [self configureLevel:level style:style preview:YES]; }
- (void)configureLevel:(NSNumber *)level style:(NSDictionary *)style preview:(BOOL)preview {
    [self.loadingIndicator stopAnimating];
    [self.loadingIndicator removeFromSuperview];
    self.loadingIndicator = nil;
    self.capsuleScale = [style[@"capsuleScale"] doubleValue];
    self.font = [UIFont monospacedDigitSystemFontOfSize:12 * [style[@"fontScale"] doubleValue] weight:UIFontWeightSemibold];
    self.textAlignment = NSTextAlignmentCenter;
    self.textColor = DyyinColorFromHex(style[@"text"], UIColor.whiteColor);
    // 彩色底开关开=自定义配色底；关=透明底只显示图标/文字（默认关）。等级未知才隐藏。
    self.backgroundColor = [style[@"fillEnabled"] boolValue] ? DyyinColorFromHex(style[@"fill"], UIColor.clearColor) : UIColor.clearColor;
    if (level && level.integerValue >= 0) {
        self.hidden = NO;
        NSString *levelText = [@"Lv." stringByAppendingString:level.stringValue];
        self.attributedText = preview
            ? DyyinLevelBadgePreviewAttributedText(levelText, level.integerValue, self.font, self.textColor)
            : DyyinLevelBadgeAttributedText(levelText, level.integerValue, self.font, self.textColor);
    } else {
        self.text = nil;
        self.attributedText = nil;
        self.hidden = YES;
    }
    self.clipsToBounds = YES;
    self.userInteractionEnabled = NO;
    self.accessibilityLabel = level ? [NSString stringWithFormat:@"消费等级 %@ 级", level] : nil;
    [self invalidateIntrinsicContentSize];
}
- (void)configureLoadingWithStyle:(NSDictionary *)style {
    self.capsuleScale = [style[@"capsuleScale"] doubleValue];
    self.text = nil;
    self.font = [UIFont systemFontOfSize:12 * [style[@"fontScale"] doubleValue] weight:UIFontWeightSemibold];
    self.textColor = DyyinColorFromHex(style[@"text"], UIColor.whiteColor);
    self.backgroundColor = [style[@"fillEnabled"] boolValue] ? DyyinColorFromHex(style[@"fill"], UIColor.clearColor) : UIColor.clearColor;
    self.textAlignment = NSTextAlignmentCenter;
    self.clipsToBounds = YES;
    self.userInteractionEnabled = NO;
    self.accessibilityLabel = @"正在读取消费等级";
    if (!self.loadingIndicator) {
        self.loadingIndicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
        self.loadingIndicator.userInteractionEnabled = NO;
        self.loadingIndicator.transform = CGAffineTransformMakeScale(.72, .72);
        [self addSubview:self.loadingIndicator];
    }
    self.loadingIndicator.color = DyyinColorFromHex(style[@"text"], UIColor.whiteColor);
    if (!self.loadingIndicator.isAnimating) [self.loadingIndicator startAnimating];
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}
- (CGSize)intrinsicContentSize {
    CGSize content = [super intrinsicContentSize];
    CGFloat width = self.loadingIndicator ? 30 * self.capsuleScale : content.width + 14 * self.capsuleScale;
    return CGSizeMake(ceil(width), ceil(MAX(content.height + 5 * self.capsuleScale, 18 * self.capsuleScale)));
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.cornerRadius = CGRectGetHeight(self.bounds) / 2;
    self.loadingIndicator.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
}
@end

@interface DyyinFansLevelEditorV103 : UITableViewController <UIColorPickerViewControllerDelegate>
@property(nonatomic, strong) NSMutableDictionary *draft;
@property(nonatomic, strong) DyyinFansLevelLabelV103 *badge;
@property(nonatomic, copy) NSString *colorKey;
@end
@implementation DyyinFansLevelEditorV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"等级胶囊样式";
    self.draft = [DyyinFansLevelStyle() mutableCopy];
    self.badge = [DyyinFansLevelLabelV103 new];
    [self.badge configureLevelPreview:@32 style:self.draft];
    DyyinStyleController(self);
    self.tableView.backgroundColor = DyyinBackground();
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 86;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section == 1 ? 5 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"主页预览", @"胶囊外观", @""][section];
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)path {
    return path.section == 0 ? 150 : path.section == 1 && path.row < 2 ? UITableViewAutomaticDimension : 54;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.backgroundColor = DyyinCardBackground();
    cell.textLabel.textColor = UIColor.labelColor;
    if (path.section == 0) {
        cell.backgroundColor = [UIColor colorWithRed:.17 green:.16 blue:.22 alpha:1];
        UILabel *count = [UILabel new]; count.text = @"3.7万"; count.textColor = UIColor.whiteColor;
        count.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        UILabel *title = [UILabel new]; title.text = @"粉丝"; title.textColor = [UIColor.whiteColor colorWithAlphaComponent:.72];
        title.font = [UIFont systemFontOfSize:12];
        UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[count, title, self.badge]];
        line.alignment = UIStackViewAlignmentCenter; line.spacing = 6;
        line.translatesAutoresizingMaskIntoConstraints = NO; [cell.contentView addSubview:line];
        [NSLayoutConstraint activateConstraints:@[[line.centerXAnchor constraintEqualToAnchor:cell.contentView.centerXAnchor],
            [line.centerYAnchor constraintEqualToAnchor:cell.contentView.centerYAnchor],
            [line.leadingAnchor constraintGreaterThanOrEqualToAnchor:cell.contentView.leadingAnchor constant:16],
            [line.trailingAnchor constraintLessThanOrEqualToAnchor:cell.contentView.trailingAnchor constant:-16]]];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (path.section == 2) {
        cell.textLabel.text = @"恢复默认样式"; cell.textLabel.textColor = DyyinAccent();
    } else if (path.row < 2) {
        NSString *key = path.row == 0 ? @"capsuleScale" : @"fontScale";
        NSString *title = path.row == 0 ? @"胶囊大小" : @"文字大小";
        UILabel *label = [UILabel new]; label.tag = 701;
        label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        label.adjustsFontForContentSizeCategory = YES; label.numberOfLines = 0;
        label.text = [NSString stringWithFormat:@"%@ %.0f%%", title, [self.draft[key] doubleValue] * 100];
        UISlider *slider = [UISlider new];
        slider.minimumValue = path.row == 0 ? .7 : .75; slider.maximumValue = 1.4; slider.value = [self.draft[key] floatValue];
        slider.tintColor = DyyinAccent(); slider.accessibilityLabel = title;
        slider.accessibilityValue = [NSString stringWithFormat:@"%.0f%%", slider.value * 100];
        slider.tag = path.row;
        [slider addTarget:self action:@selector(sizeChanged:) forControlEvents:UIControlEventValueChanged];
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[label, slider]];
        stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 8;
        stack.translatesAutoresizingMaskIntoConstraints = NO; [cell.contentView addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16],
            [stack.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16],
            [stack.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:12],
            [stack.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-12],
            [slider.heightAnchor constraintGreaterThanOrEqualToConstant:36]]];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (path.row == 2) {
        cell.textLabel.text = @"胶囊彩色底";
        cell.detailTextLabel.text = @"关：透明底";
        UISwitch *toggle = [UISwitch new];
        toggle.on = [self.draft[@"fillEnabled"] boolValue];
        toggle.onTintColor = DyyinAccent();
        toggle.accessibilityLabel = @"胶囊彩色底";
        [toggle addTarget:self action:@selector(fillToggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSString *key = path.row == 3 ? @"text" : @"fill";
        cell.textLabel.text = path.row == 3 ? @"文字颜色" : @"背景颜色";
        UIView *swatch = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 30, 22)]; swatch.layer.cornerRadius = 11;
        swatch.layer.borderWidth = 1; swatch.layer.borderColor = UIColor.separatorColor.CGColor;
        swatch.backgroundColor = DyyinColorFromHex(self.draft[key], UIColor.whiteColor);
        cell.accessoryView = swatch;
    }
    return cell;
}
- (void)sizeChanged:(UISlider *)slider {
    NSString *key = slider.tag == 0 ? @"capsuleScale" : @"fontScale";
    self.draft[key] = @(round(slider.value * 100) / 100);
    [self.badge configureLevelPreview:@32 style:self.draft];
    NSIndexPath *path = [NSIndexPath indexPathForRow:slider.tag inSection:1];
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:path];
    UILabel *label = (UILabel *)[cell.contentView viewWithTag:701];
    label.text = [NSString stringWithFormat:@"%@ %.0f%%", slider.tag == 0 ? @"胶囊大小" : @"文字大小", slider.value * 100];
    slider.accessibilityValue = [NSString stringWithFormat:@"%.0f%%", slider.value * 100];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section == 2) {
        self.draft = [DyyinLevelNormalize(nil) mutableCopy];
        [self.badge configureLevelPreview:@32 style:self.draft];
        [self.tableView reloadData]; return;
    }
    if (path.section != 1 || path.row < 3) return;
    self.colorKey = path.row == 3 ? @"text" : @"fill";
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.supportsAlpha = NO;
    picker.selectedColor = DyyinColorFromHex(self.draft[self.colorKey], UIColor.whiteColor);
    picker.delegate = self; [self presentViewController:picker animated:YES completion:nil];
}
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)picker {
    CGFloat r, g, b, a;
    if (![picker.selectedColor getRed:&r green:&g blue:&b alpha:&a] || !self.colorKey) return;
    self.draft[self.colorKey] = [NSString stringWithFormat:@"#%02X%02X%02X", (unsigned)lround(r * 255), (unsigned)lround(g * 255), (unsigned)lround(b * 255)];
    [self.badge configureLevelPreview:@32 style:self.draft];
    NSIndexPath *index = [NSIndexPath indexPathForRow:[self.colorKey isEqual:@"text"] ? 3 : 4 inSection:1];
    [self.tableView cellForRowAtIndexPath:index].accessoryView.backgroundColor = picker.selectedColor;
}
- (void)fillToggled:(UISwitch *)toggle {
    self.draft[@"fillEnabled"] = @(toggle.on);
    [self.badge configureLevelPreview:@32 style:self.draft];
}
- (void)save {
    DyyinSet(@"fans.levelFillEnabled", @([self.draft[@"fillEnabled"] boolValue]));
    DyyinSet(@"fans.levelAppearance", DyyinLevelNormalize(self.draft));
    DyyinSuccessToast(@"等级胶囊样式已保存");
    if (self.navigationController.viewControllers.count > 1) [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}
@end
void DyyinPresentFansLevelStyle(UIViewController *source) {
    DyyinPresentController(source,[DyyinFansLevelEditorV103 new]);
}
