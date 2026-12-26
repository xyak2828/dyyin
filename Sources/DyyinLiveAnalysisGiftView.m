// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveAnalysisGiftView.h"
#import "DyyinLiveAnalysisViews.h"
#import "DyyinLiveAnalysisModel.h"
#import "DyyinLiveAnalysisScores.h"
#import "DyyinAvatar.h"
#import "DyyinCore.h"
#import "DyyinLiveAnalysisDisplay.h"

static UILabel *LAGiftLabel(CGFloat size,UIFontWeight weight,UIColor *color,BOOL numeric) {
    size=MAX(10,size*.95);
    UILabel *label=[UILabel new];
    UIFont *base=numeric ? [UIFont monospacedDigitSystemFontOfSize:size weight:weight] : [UIFont systemFontOfSize:size weight:weight];
    label.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:base];
    label.adjustsFontForContentSizeCategory=YES; label.textColor=color; label.numberOfLines=0;
    return label;
}
static UIStackView *LAGiftStack(NSArray *views,BOOL vertical,CGFloat spacing) {
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:views];
    stack.axis=vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    stack.spacing=spacing*.95; stack.alignment=vertical ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    return stack;
}
static void LAGiftPin(UIView *child,UIView *parent,CGFloat side,CGFloat vertical) {
    side*=.95; vertical*=.95;
    child.translatesAutoresizingMaskIntoConstraints=NO; [parent addSubview:child];
    [NSLayoutConstraint activateConstraints:@[
        [child.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor constant:side],
        [child.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor constant:-side],
        [child.topAnchor constraintEqualToAnchor:parent.topAnchor constant:vertical],
        [child.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor constant:-vertical]]];
}

@interface DyyinLAGiftPillV103 : UIView
@property(nonatomic,strong) UILabel *label;
- (instancetype)initWithColor:(UIColor *)color;
@end
@implementation DyyinLAGiftPillV103
- (instancetype)initWithColor:(UIColor *)color {
    if ((self=[super initWithFrame:CGRectZero])) {
        self.backgroundColor=[color colorWithAlphaComponent:.14]; self.layer.cornerCurve=kCACornerCurveContinuous;
        _label=LAGiftLabel(12,UIFontWeightSemibold,color,YES);
        _label.textAlignment=NSTextAlignmentCenter; _label.lineBreakMode=NSLineBreakByCharWrapping;
        LAGiftPin(_label,self,8,4);
    }
    return self;
}
- (void)layoutSubviews { [super layoutSubviews]; self.layer.cornerRadius=MIN(18,CGRectGetHeight(self.bounds)/2); }
@end

@interface DyyinLAGiftCellV103 : UITableViewCell
@property(nonatomic,strong) UILabel *nameLabel,*unitLabel,*totalLabel;
@property(nonatomic,strong) UIImageView *giftImage;
@property(nonatomic,strong) DyyinLAGiftPillV103 *ordinal,*quantity;
@property(nonatomic,strong) UIStackView *values;
@property(nonatomic,copy) NSString *imageBinding;
- (void)bind:(NSDictionary *)gift rank:(NSUInteger)rank;
@end
@implementation DyyinLAGiftCellV103
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self=[super initWithStyle:style reuseIdentifier:identifier])) {
        self.backgroundColor=UIColor.clearColor; self.contentView.backgroundColor=UIColor.clearColor;
        self.backgroundConfiguration=UIBackgroundConfiguration.clearConfiguration; self.selectionStyle=UITableViewCellSelectionStyleNone;
        UIView *card=[UIView new]; card.backgroundColor=DyyinCardBackground(); card.layer.cornerRadius=18;
        card.layer.cornerCurve=kCACornerCurveContinuous; LAGiftPin(card,self.contentView,8,4);
        _ordinal=[[DyyinLAGiftPillV103 alloc] initWithColor:DyyinAccent()];
        _quantity=[[DyyinLAGiftPillV103 alloc] initWithColor:UIColor.systemTealColor];
        _giftImage=[UIImageView new]; _giftImage.tintColor=DyyinAccent(); _giftImage.contentMode=UIViewContentModeScaleAspectFit;
        _giftImage.backgroundColor=[DyyinAccent() colorWithAlphaComponent:.06]; _giftImage.layer.cornerRadius=12; _giftImage.clipsToBounds=YES;
        [_giftImage.widthAnchor constraintEqualToConstant:38].active=YES;
        [_giftImage.heightAnchor constraintEqualToConstant:38].active=YES;
        _nameLabel=LAGiftLabel(15,UIFontWeightSemibold,UIColor.labelColor,NO);
        _nameLabel.lineBreakMode=NSLineBreakByCharWrapping;
        [_nameLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        _unitLabel=LAGiftLabel(11,UIFontWeightRegular,UIColor.secondaryLabelColor,YES);
        _totalLabel=LAGiftLabel(12,UIFontWeightSemibold,UIColor.labelColor,YES); _totalLabel.lineBreakMode=NSLineBreakByCharWrapping;
        UIStackView *title=LAGiftStack(@[_ordinal,_giftImage,_nameLabel],NO,8);
        UIStackView *numbers=LAGiftStack(@[_unitLabel,_totalLabel],YES,4);
        _values=LAGiftStack(@[numbers,_quantity],NO,8);
        [numbers setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [_quantity setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
        UIStackView *stack=LAGiftStack(@[title,_values],YES,8); LAGiftPin(stack,card,10,10);

        [_ordinal.widthAnchor constraintLessThanOrEqualToAnchor:card.widthAnchor multiplier:.22].active=YES;
        [_quantity.widthAnchor constraintLessThanOrEqualToAnchor:card.widthAnchor multiplier:.52].active=YES;
        self.isAccessibilityElement=YES;
    }
    return self;
}
- (void)layoutSubviews {
    BOOL wrap=UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) || self.bounds.size.width<300;
    self.values.axis=wrap ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.values.alignment=wrap ? UIStackViewAlignmentLeading : UIStackViewAlignmentCenter;
    [super layoutSubviews];
}
- (void)bind:(NSDictionary *)gift rank:(NSUInteger)rank {
    NSString *name=DyyinLAText(gift[@"name"]); self.nameLabel.text=name.length ? name : @"礼物";
    self.ordinal.label.text=[@(rank) stringValue];
    self.ordinal.hidden=!DyyinLADisplayEnabled(@"giftOrdinal"); self.giftImage.hidden=!DyyinLADisplayEnabled(@"giftImage");
    self.quantity.hidden=!DyyinLADisplayEnabled(@"giftCount"); self.unitLabel.hidden=!DyyinLADisplayEnabled(@"giftUnit"); self.totalLabel.hidden=!DyyinLADisplayEnabled(@"giftTotal");
    self.values.hidden=self.quantity.hidden && self.unitLabel.hidden && self.totalLabel.hidden;
    UIColor *rankColor=rank==1 ? UIColor.systemOrangeColor : rank==2 ? UIColor.systemIndigoColor : rank==3 ? UIColor.systemPinkColor : DyyinAccent();
    self.ordinal.label.textColor=rankColor; self.ordinal.backgroundColor=[rankColor colorWithAlphaComponent:.14];
    NSString *count=DyyinLAInteger(gift[@"count"]),*unit=DyyinLAInteger(gift[@"unit"]),*total=DyyinLAInteger(gift[@"total"]);
    self.quantity.label.text=count.length ? [@"×" stringByAppendingString:DyyinLAGroupedNumber(count)] : @"数量待确认";
    NSString *source=DyyinLAText(gift[@"unitSource"]);
    BOOL reference=[@[@"catalog",@"reference",@"fallback"] containsObject:source];
    self.unitLabel.text=[gift[@"mixedPrice"] boolValue] ? @"单价随礼物消息变化" : unit.length ?
        [NSString stringWithFormat:@"%@ %@ 音浪",reference ? @"参考单价" : @"单价",DyyinLAGroupedNumber(unit)] : @"单价尚未返回";
    self.totalLabel.text=total.length ? [NSString stringWithFormat:@"累计 %@ 音浪",DyyinLAGroupedNumber(total)] : @"累计音浪尚未返回";
    NSArray *urls=DyyinLAArray(gift[@"avatarURLs"]); NSString *giftID=DyyinLAText(gift[@"giftID"]);
    NSString *binding=[NSString stringWithFormat:@"%@|%@",giftID,urls];
    if (![self.imageBinding isEqual:binding]) {
        self.imageBinding=binding;
        NSString *identity=[@"gift/" stringByAppendingString:giftID];
        DyyinLoadAvatarURLs(self.giftImage,@[],identity);
        self.giftImage.image=[UIImage systemImageNamed:@"gift.fill"];
        if (urls.count) DyyinLoadAvatarURLs(self.giftImage,urls,identity);
    }
    NSMutableArray *spoken=[NSMutableArray arrayWithObject:self.nameLabel.text];
    if (!self.ordinal.hidden) [spoken insertObject:[NSString stringWithFormat:@"第 %lu",(unsigned long)rank] atIndex:0];
    if (!self.quantity.hidden) [spoken addObject:self.quantity.label.text];
    if (!self.unitLabel.hidden) [spoken addObject:self.unitLabel.text];
    if (!self.totalLabel.hidden) [spoken addObject:self.totalLabel.text];
    self.accessibilityLabel=[spoken componentsJoinedByString:@"，"];
}
- (void)prepareForReuse {
    [super prepareForReuse]; self.imageBinding=nil;
    DyyinLoadAvatarURLs(self.giftImage,@[],@""); self.giftImage.image=[UIImage systemImageNamed:@"gift.fill"];
}
@end

@interface DyyinLAGiftDetailViewV103 () <UITableViewDataSource,UITableViewDelegate>
@property(nonatomic,strong) UILabel *userLabel,*periodLabel,*coverageLabel;
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) DyyinLAStateViewV103 *empty;
@property(nonatomic,copy) NSArray *rows,*pendingRows;
@property(nonatomic,copy) NSDictionary *displayPreferences;
@end
@implementation DyyinLAGiftDetailViewV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.backgroundColor=DyyinBackground(); self.accessibilityViewIsModal=YES;
        self.accessibilityIdentifier=@"dyyin.LiveGiftDetails";
        UILabel *heading=LAGiftLabel(19,UIFontWeightBold,UIColor.labelColor,NO); heading.text=@"已送礼物";
        heading.accessibilityTraits|=UIAccessibilityTraitHeader;
        UIButton *close=DyyinLAPill(nil,@"xmark",@"关闭礼物明细",self,@selector(closePressed));
        UIStackView *title=LAGiftStack(@[heading,close],NO,8);
        [heading setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        _userLabel=LAGiftLabel(15,UIFontWeightSemibold,DyyinAccent(),NO); _userLabel.lineBreakMode=NSLineBreakByCharWrapping;
        _periodLabel=LAGiftLabel(12,UIFontWeightRegular,UIColor.secondaryLabelColor,NO);
        _coverageLabel=LAGiftLabel(11,UIFontWeightRegular,UIColor.secondaryLabelColor,NO);
        UIStackView *header=LAGiftStack(@[title,_userLabel,_periodLabel,_coverageLabel],YES,5);
        header.translatesAutoresizingMaskIntoConstraints=NO; [self addSubview:header];
        _table=[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _table.translatesAutoresizingMaskIntoConstraints=NO; _table.backgroundColor=UIColor.clearColor;
        _table.dataSource=self; _table.delegate=self; _table.separatorStyle=UITableViewCellSeparatorStyleNone;
        _table.rowHeight=UITableViewAutomaticDimension; _table.estimatedRowHeight=116;
        _table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
        _table.contentInset=UIEdgeInsetsMake(4,0,12,0);
        [_table registerClass:DyyinLAGiftCellV103.class forCellReuseIdentifier:@"gift"];
        [self addSubview:_table];
        [NSLayoutConstraint activateConstraints:@[
            [header.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],
            [header.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
            [header.topAnchor constraintEqualToAnchor:self.topAnchor constant:8],
            [_table.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:8],
            [_table.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_table.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_table.bottomAnchor constraintEqualToAnchor:self.bottomAnchor]]];
        _empty=[DyyinLAStateViewV103 new];
        [_empty setTitle:@"尚未收到该用户的礼物" detail:@"这里显示接收到的礼物明细，开始记录前的礼物无法从总分还原。" loading:NO];
        _table.backgroundView=_empty; _rows=@[]; _displayPreferences=DyyinLADisplaySnapshot();
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(displayChanged:) name:DyyinPreferencesChangedNotification object:nil];
    }
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)displayChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self displayChanged:note]; }); return; }
    NSDictionary *next=DyyinLADisplaySnapshot(); if ([next isEqual:self.displayPreferences]) return; self.displayPreferences=next;
    [UIView performWithoutAnimation:^{ [self.table reloadData]; }];
}
- (void)closePressed { if (self.close) self.close(); }
- (BOOL)accessibilityPerformEscape { [self closePressed]; return YES; }
- (void)updateDetails:(NSDictionary *)details {
    NSDictionary *user=DyyinLAObject(details[@"user"]);
    NSString *name=DyyinLAText(user[@"name"]);
    self.userLabel.text=[user[@"hidden"] boolValue] ? @"隐身用户" : name.length ? name : @"用户";
    NSString *time=DyyinLATimeLabel(details[@"startedAt"]);
    self.periodLabel.text=time.length ? [NSString stringWithFormat:@"自 %@ 记录 · 按音浪排序",time] : @"已收到的礼物 · 按音浪排序";
    self.coverageLabel.text=[details[@"finished"] boolValue] ? @"本次记录已结束" : @"礼物明细随收到的消息更新";
    if ([details[@"incomplete"] boolValue]) self.coverageLabel.text=[self.coverageLabel.text stringByAppendingString:@"，记录可能不完整"];
    self.coverageLabel.textColor=[details[@"incomplete"] boolValue] ? UIColor.systemRedColor : UIColor.secondaryLabelColor;
    self.pendingRows=DyyinLAArray(details[@"gifts"]);
    [self applyPendingRows];
}
- (void)applyPendingRows {
    if (!self.pendingRows || self.table.tracking || self.table.dragging || self.table.decelerating) return;
    NSArray *rows=self.pendingRows; self.pendingRows=nil;
    if ([rows isEqualToArray:self.rows]) return;
    NSIndexPath *top=self.table.indexPathsForVisibleRows.firstObject;
    NSString *giftID=top && (NSUInteger)top.row<self.rows.count ? DyyinLAText(self.rows[top.row][@"giftID"]) : nil;
    CGFloat relative=top ? self.table.contentOffset.y-CGRectGetMinY([self.table rectForRowAtIndexPath:top]) : 0;
    __block CGPoint offset=self.table.contentOffset;
    self.rows=rows;
    [UIView performWithoutAnimation:^{
        [self.table reloadData]; [self.table layoutIfNeeded];
        if (giftID.length) {
            NSUInteger index=[self.rows indexOfObjectPassingTest:^BOOL(NSDictionary *row,NSUInteger idx,BOOL *stop) {
                return [DyyinLAText(row[@"giftID"]) isEqual:giftID];
            }];
            if (index!=NSNotFound) offset.y=CGRectGetMinY([self.table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:index inSection:0]])+relative;
        }
        CGFloat minimum=-self.table.adjustedContentInset.top;
        CGFloat maximum=MAX(minimum,self.table.contentSize.height-self.table.bounds.size.height+self.table.adjustedContentInset.bottom);
        [self.table setContentOffset:CGPointMake(0,MAX(minimum,MIN(maximum,offset.y))) animated:NO];
    }];
    self.empty.hidden=self.rows.count>0;
}
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate { if (!decelerate) [self applyPendingRows]; }
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView { [self applyPendingRows]; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.rows.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    DyyinLAGiftCellV103 *cell=[table dequeueReusableCellWithIdentifier:@"gift" forIndexPath:path];
    if ((NSUInteger)path.row<self.rows.count) [cell bind:self.rows[path.row] rank:path.row+1];
    return cell;
}
@end
