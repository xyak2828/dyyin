// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveAppearance.h"
#import "DyyinLiveInfo.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

DyyinLiveAppearance DyyinCurrentLiveAppearance(void) {
    return DyyinLiveAppearanceFromStoredValue([DyyinPreferences() objectForKey:DyyinLiveAppearancePreferencesKey]);
}
DyyinLiveAppearanceLayout DyyinMeasureLiveCapsules(
    DyyinLiveAppearance appearance, DyyinLiveCapsuleV103 *viewers, DyyinLiveCapsuleV103 *duration, CGSize availableSize) {
    appearance = DyyinLiveAppearanceNormalize(appearance);
    viewers.appearanceScale = appearance.scale;
    duration.appearanceScale = appearance.scale;
    CGSize viewerSize = viewers ? viewers.intrinsicContentSize : CGSizeZero;
    CGSize durationSize = duration ? duration.intrinsicContentSize : CGSizeZero;
    return DyyinLiveAppearanceComputeLayout(appearance,
        (DyyinLiveAppearanceSize){viewerSize.width, viewerSize.height},
        (DyyinLiveAppearanceSize){durationSize.width, durationSize.height}, viewers != nil, duration != nil,
        (DyyinLiveAppearanceSize){availableSize.width, availableSize.height});
}
static void DyyinApplyLiveCapsuleFrame(DyyinLiveCapsuleV103 *capsule, DyyinLiveAppearanceRect frame, BOOL visible) {
    capsule.hidden = !visible;
    capsule.frame = visible ? CGRectMake(frame.x, frame.y, frame.width, frame.height) : CGRectZero;
    if (visible) [capsule layoutIfNeeded];
}
void DyyinApplyLiveCapsuleLayout(DyyinLiveAppearanceLayout layout, DyyinLiveCapsuleV103 *viewers, DyyinLiveCapsuleV103 *duration) {
    DyyinApplyLiveCapsuleFrame(viewers, layout.viewers, layout.fits && layout.showsViewers);
    DyyinApplyLiveCapsuleFrame(duration, layout.duration, layout.fits && layout.showsDuration);
    UIView *group = viewers.superview ?: duration.superview;
    if (group && (!viewers || viewers.superview == group) && (!duration || duration.superview == group)) {

        NSMutableArray *elements = [NSMutableArray array];
        if (viewers && layout.fits && layout.showsViewers) [elements addObject:viewers];
        if (duration && layout.fits && layout.showsDuration) {
            NSUInteger index = elements.count && layout.duration.y >= layout.viewers.y ? elements.count : 0;
            [elements insertObject:duration atIndex:index];
        }
        group.accessibilityElements = elements;
    }
}

@interface DyyinLiveAppearancePreviewV103 : UIView
@property(nonatomic) DyyinLiveAppearance appearance;
@property(nonatomic, strong) UIView *group;
@property(nonatomic, strong) DyyinLiveCapsuleV103 *viewers;
@property(nonatomic, strong) DyyinLiveCapsuleV103 *duration;
@end
@implementation DyyinLiveAppearancePreviewV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _appearance = DyyinLiveAppearanceDefault();
        self.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
            return [UIColor colorWithWhite:traits.userInterfaceStyle==UIUserInterfaceStyleDark ? .14 : .78 alpha:1];
        }];
        self.layer.cornerRadius = 18;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.clipsToBounds = YES;
        self.accessibilityIdentifier = @"liveAppearance.preview";
        _group = [UIView new];
        _viewers = [[DyyinLiveCapsuleV103 alloc] initWithFrame:CGRectZero];
        _duration = [[DyyinLiveCapsuleV103 alloc] initWithFrame:CGRectZero];
        [_viewers setViewerCountString:@"12.8万"];
        [_duration setElapsedString:@"01:23:45"];
        [_group addSubview:_viewers];
        [_group addSubview:_duration];
        [self addSubview:_group];
    }
    return self;
}
- (void)setAppearance:(DyyinLiveAppearance)appearance {
    _appearance = DyyinLiveAppearanceNormalize(appearance);
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect available = CGRectInset(self.bounds, 16, 16);
    DyyinLiveAppearanceLayout layout = DyyinMeasureLiveCapsules(self.appearance, self.viewers, self.duration, available.size);
    self.group.hidden = !layout.fits;
    if (layout.fits) self.group.frame = CGRectMake(CGRectGetMidX(available) - layout.size.width / 2,
        CGRectGetMidY(available) - layout.size.height / 2, layout.size.width, layout.size.height);
    DyyinApplyLiveCapsuleLayout(layout, self.viewers, self.duration);
}
@end

@interface DyyinLiveAppearanceEditorV103 : UITableViewController
@property(nonatomic,strong) DyyinLiveAppearanceDraftV103 *draft;
@property(nonatomic,strong) DyyinLiveAppearancePreviewV103 *preview;
@property(nonatomic,strong) UISegmentedControl *alignmentControl, *orderControl;
@property(nonatomic,strong) UISlider *scaleControl;
@property(nonatomic,strong) UILabel *scaleLabel;
@end
@implementation DyyinLiveAppearanceEditorV103
- (instancetype)init {
    if ((self=[super initWithStyle:UITableViewStyleInsetGrouped])) {
        _draft=[[DyyinLiveAppearanceDraftV103 alloc] initWithStoredValue:[DyyinPreferences() objectForKey:DyyinLiveAppearancePreferencesKey]];
        self.title=@"直播卡片样式";
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad]; DyyinStyleController(self);
    self.tableView.estimatedRowHeight=92;
    self.tableView.backgroundColor=DyyinBackground(); self.tableView.separatorColor=UIColor.separatorColor;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(saveEditing)];
    self.preview=[[DyyinLiveAppearancePreviewV103 alloc] initWithFrame:CGRectZero];
    self.alignmentControl=[[UISegmentedControl alloc] initWithItems:@[@"左对齐",@"居中",@"右对齐"]];
    self.orderControl=[[UISegmentedControl alloc] initWithItems:@[@"人数在上",@"时长在上"]];
    self.scaleControl=[UISlider new]; self.scaleControl.minimumValue=DyyinLiveAppearanceMinimumScale;
    self.scaleControl.maximumValue=DyyinLiveAppearanceMaximumScale; self.scaleControl.continuous=YES;
    self.scaleLabel=[UILabel new]; self.scaleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.scaleLabel.adjustsFontForContentSizeCategory=YES; self.scaleLabel.textColor=UIColor.labelColor;
    self.alignmentControl.accessibilityLabel=@"胶囊对齐方式"; self.orderControl.accessibilityLabel=@"胶囊上下顺序";
    self.scaleControl.accessibilityLabel=@"胶囊大小，75% 至 150%";
    self.alignmentControl.accessibilityIdentifier=@"liveAppearance.alignment";
    self.orderControl.accessibilityIdentifier=@"liveAppearance.order";
    self.scaleControl.accessibilityIdentifier=@"liveAppearance.scale";
    for (UIControl *control in @[self.alignmentControl,self.orderControl,self.scaleControl])
        [control addTarget:self action:@selector(changeAppearance:) forControlEvents:UIControlEventValueChanged];
    [self refreshPreview];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; DyyinStyleController(self); }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section==1 ? 2 : 1; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"实时预览",@"排列方式",@"胶囊大小",@""][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section==0) return @"示例人数和时长，仅用于预览样式。";
    if (section==2) return @"调整后点击右上角保存。已拖动的位置保持不变。";
    return nil;
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section==0) return 180;
    return UITableViewAutomaticDimension;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.adjustsFontForContentSizeCategory=YES; cell.textLabel.numberOfLines=0;
    cell.backgroundColor=DyyinCardBackground(); cell.selectionStyle=UITableViewCellSelectionStyleNone;
    if (path.section==3) {
        cell.textLabel.text=@"恢复默认样式"; cell.textLabel.textColor=DyyinAccent();
        cell.imageView.image=[UIImage systemImageNamed:@"arrow.counterclockwise"]; cell.imageView.tintColor=DyyinAccent();
        cell.selectionStyle=UITableViewCellSelectionStyleDefault; cell.accessibilityIdentifier=@"liveAppearance.reset"; return cell;
    }
    UIView *content=path.section==0 ? self.preview : path.section==1 ? (path.row==0 ? self.alignmentControl : self.orderControl) : self.scaleControl;
    content.translatesAutoresizingMaskIntoConstraints=NO; [cell.contentView addSubview:content];
    if (path.section==0) {
        [NSLayoutConstraint activateConstraints:@[[content.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:12],
            [content.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-12],
            [content.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:12],
            [content.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-12]]];
    } else {
        UILabel *label=path.section==2 ? self.scaleLabel : [UILabel new];
        label.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; label.adjustsFontForContentSizeCategory=YES; label.numberOfLines=0;
        label.textColor=UIColor.labelColor; label.translatesAutoresizingMaskIntoConstraints=NO;
        if (path.section==1) label.text=path.row==0 ? @"对齐方式" : @"上下顺序";
        [cell.contentView addSubview:label];
        [NSLayoutConstraint activateConstraints:@[[label.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16],
            [label.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16],
            [label.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:12],
            [content.leadingAnchor constraintEqualToAnchor:label.leadingAnchor],
            [content.trailingAnchor constraintEqualToAnchor:label.trailingAnchor],
            [content.topAnchor constraintEqualToAnchor:label.bottomAnchor constant:10],
            [content.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-12]]];
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (path.section==3) { self.draft.appearance=DyyinLiveAppearanceDefault(); [self refreshPreview]; }
}
- (void)refreshPreview {
    DyyinLiveAppearance a=self.draft.appearance;
    self.alignmentControl.selectedSegmentIndex=a.alignment; self.orderControl.selectedSegmentIndex=a.order;
    self.scaleControl.value=a.scale; self.scaleLabel.text=[NSString stringWithFormat:@"大小  %.0f%%",a.scale*100];
    self.scaleControl.accessibilityValue=[NSString stringWithFormat:@"%.0f%%",a.scale*100];
    self.preview.appearance=a; [self.preview layoutIfNeeded];
}
- (void)changeAppearance:(UIControl *)sender {
    double scale=sender==self.scaleControl ? round(self.scaleControl.value*20)/20 : self.draft.appearance.scale;
    self.draft.appearance=(DyyinLiveAppearance){self.alignmentControl.selectedSegmentIndex,self.orderControl.selectedSegmentIndex,scale};
    [self refreshPreview];
}
- (void)saveEditing {
    NSDictionary *value=[self.draft commit]; if (!value) return;
    self.navigationItem.rightBarButtonItem.enabled=NO; DyyinSet(DyyinLiveAppearancePreferencesKey,value);
    DyyinSuccessToast(@"直播卡片样式已保存");
    if (self.navigationController.viewControllers.count>1) [self.navigationController popViewControllerAnimated:YES];
    else [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isMovingFromParentViewController || self.isBeingDismissed || self.navigationController.isBeingDismissed) [self.draft cancel];
}
@end
UIViewController *DyyinLiveAppearanceController(void) { return [DyyinLiveAppearanceEditorV103 new]; }
void DyyinPresentLiveAppearanceEditor(UIViewController *source) {
    DyyinPresentController(source,DyyinLiveAppearanceController());
}
