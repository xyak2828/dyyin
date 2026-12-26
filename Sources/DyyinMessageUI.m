// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinMessageUI.h"
#import "DyyinCore.h"
#import "DyyinRecall.h"
#import "DyyinRecallPolicy.h"
#import "DyyinEditHistory.h"
#import "DyyinRecallMediaView.h"
#import "DyyinArchiveNative.h"
#import "DyyinMessageLayout.h"
#import "DyyinAvatar.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static char kDyyinCellStateKey, kDyyinHeaderStateKey;
static NSUInteger DyyinDecorationGeneration = 1;
static NSMutableSet<NSString *> *DyyinInstalledUIHooks;
static void DyyinUpdateOfficialHeader(id header);
static void DyyinQueueCellUpdate(UITableViewCell *cell);
static void DyyinQueueNativeTableRefresh(UIViewController *controller);
@class DyyinCellDecorationStateV103;
static BOOL DyyinMessageAllowsBubbleTint(UITableViewCell *cell);
static UIColor *DyyinTintColor(NSString *key);
static void DyyinRestorePlainBubble(DyyinCellDecorationStateV103 *state);
static NSTimeInterval DyyinNormalizedTimestamp(double value) {
    if (!isfinite(value) || value <= 0) return 0;
    for (unsigned i=0;i<3 && value>100000000000.0;i++) value/=1000.0;
    if (value > 4133980800.0) return 0;
    return value;
}
static NSTimeInterval DyyinTimestampForMessage(id message) {
    if (!message) return 0;
    for (NSString *key in @[@"serverCreatedAt", @"createdAt", @"createTime", @"clientCreatedAt", @"localCreatedAt", @"create_time", @"sendTime", @"timestamp"]) {
        id value = DyyinRead(message, key);
        double seconds = 0;
        if ([value isKindOfClass:NSDate.class]) seconds = [value timeIntervalSince1970];
        else if ([value isKindOfClass:NSNumber.class] && [value class] != [@(YES) class]) seconds = [value doubleValue];
        else if ([value isKindOfClass:NSString.class]) {
            NSScanner *scanner = [NSScanner scannerWithString:value];
            if (![scanner scanDouble:&seconds] || !scanner.isAtEnd) continue;
        } else continue;
        NSTimeInterval stamp = DyyinNormalizedTimestamp(seconds);
        if (stamp > 0) return stamp;
    }
    return 0;
}
static NSString *DyyinConversationForMessage(id message) {
    NSString *value = DyyinIdentifier(DyyinRead(message, @"belongingConversationIdentifier"));
    return value.length ? value : DyyinIdentifier(DyyinRead(message, @"conversationID"));
}
static NSString *DyyinMessageKey(id message, NSString *account, NSString *conversation) {
    NSString *identifier = DyyinIdentifier(DyyinRead(message, @"identifier"));
    if (!identifier.length) identifier = DyyinIdentifier(DyyinRead(message, @"messageID"));
    if (!identifier.length) identifier = DyyinIdentifier(DyyinRead(message, @"serverMessageID"));
    return [NSString stringWithFormat:@"%@|%@|%@", account ?: @"", conversation ?: @"", identifier ?: @""];
}
static id DyyinMessageForViewModel(id model) {
    return DyyinRead(model,@"iesMessage") ?: DyyinRead(model,@"message") ?: DyyinRead(DyyinRead(model,@"componentContext"),@"message");
}
static id DyyinViewModelForCell(UITableViewCell *cell) {
    return DyyinRead(DyyinRead(cell, @"currentContext"), @"messageViewModel") ?: DyyinRead(cell, @"viewModel") ?: DyyinRead(cell,@"messageViewModel");
}
static id DyyinMessageForCell(UITableViewCell *cell) {
    return DyyinMessageForViewModel(DyyinViewModelForCell(cell)) ?: DyyinRead(DyyinRead(cell,@"currentContext"),@"message") ?: DyyinRead(cell,@"message");
}
static NSNumber *DyyinMessageDirection(id message, NSString *account) {
    if (!message) return nil;
    NSString *sender = DyyinIdentifier(DyyinRead(message, @"sender"));
    if (!sender.length) sender = DyyinIdentifier(DyyinRead(message, @"fromUid"));
    if (account.length && sender.length) return @([account isEqualToString:sender]);
    for (NSString *key in @[@"isOutgoing",@"isFromMe",@"isSelfSend"]) {
        id flag = DyyinRead(message, key);
        if ([flag isKindOfClass:NSNumber.class]) return @([flag boolValue]);
    }
    return nil;
}

static BOOL DyyinClockExcludedName(NSString *name) {
    if (![name isKindOfClass:NSString.class] || !name.length) return NO;
    static NSSet *types;
    if (!types) types=[NSSet setWithArray:@[@"AWEIMSystemMessageTableViewCell", @"AWEIMNoticeMessageViewModel",
        @"AWEIMNoticeMessage", @"AWEIMStrongNoticeMessage", @"AWEIMDividingLineMessage", @"AWEIMRecallMessage",
        @"AWEIMCustomerServiceNoticeTipMessageViewModel", @"AWEIMCustomerServiceNoticeTipMessage",
        @"AWEIMGroupNoticeMessage", @"AWEIMGroupNoticeModifyMessage", @"AWEIMFansGroupNoticeTipMessage",
        @"AWEIMFansGroupWelcomeMessage", @"AWEIMNonUserOneCardMessage", @"AWEIMLocalPromptCreateFansGroupCardMessage",
        @"AWEIMEnterpriseServiceEvaluateMessage", @"AWEIMEnterpriseContentEvaluateMessage",
        @"AWEECOMIMRatingMsgModel", @"AWEECOMIMRatingMsgCell", @"AWEECOMIMSystemMsgModel", @"AWEECOMIMSystemMsgCell",
        @"AWEECOMIMSystemNotifyMsgModel", @"AWEECOMIMSystemNotifyMsgCell", @"AWEECOMIMInteractiveSystemMsgModel",
        @"AWEECOMIMInteractiveSystemMsgCell", @"LSIMMessageEvaluateCellVM", @"LSIMMessageEvaluateCellView",
        @"LSIMMessageSystemCellVM", @"LSIMMessageSystemCellView"]];
    if ([types containsObject:name]) return YES;

    for (NSString *prefix in @[@"AWEIMEnterpriseServiceEvaluate", @"AWEIMEnterpriseContentEvaluate",
        @"AWEEnterpriseServiceEvaluate", @"AWEEnterpriseContentEvaluate", @"AWEECOMIMRating",
        @"AWEIMCustomerServiceNoticeTip", @"AWEIMMessageNotice", @"AWEIMMessageNewStyleNotice",
        @"AWEIMNonUserOneCard", @"AWEIMSystemMessage", @"IESIMDividingLine", @"IESIMThreadDividingLine"])
        if ([name hasPrefix:prefix]) return YES;
    return NO;
}
static BOOL DyyinClockExcludedType(id object) {
    if (!object) return NO;
    for (Class cls=[object class]; cls && cls!=NSObject.class; cls=[cls superclass])
        if (DyyinClockExcludedName(NSStringFromClass(cls))) return YES;
    return DyyinClockExcludedName(DyyinRead(object,@"contentComponentName"));
}
static BOOL DyyinClockAllowsRow(id model,id message,UITableViewCell *cell) {
    id context=DyyinRead(cell,@"currentContext");
    id presentation=DyyinRead(model,@"message");
    id components=DyyinRead(model,@"componentContext");

    id candidates[]={model,message,presentation,DyyinRead(model,@"iesMessage"),
        DyyinRead(components,@"message"),DyyinRead(cell,@"message"),DyyinRead(context,@"message"),
        DyyinRead(cell,@"cellModel"),DyyinRead(cell,@"cellVM"),cell,
        DyyinRead(cell,@"visibleContentView"),DyyinRead(cell,@"contentTargetView")};
    Class nativeMessage=NSClassFromString(@"AWEIMMessage");
    BOOL generated=NO;
    for (NSUInteger i=0;i<sizeof(candidates)/sizeof(candidates[0]);i++) {
        id object=candidates[i]; if (!object) continue;
        BOOL duplicate=NO;
        for (NSUInteger j=0;j<i;j++) if (candidates[j]==object) { duplicate=YES; break; }
        if (duplicate) continue;
        if (DyyinClockExcludedType(object)) return NO;
        for (NSString *key in @[@"isSystemType",@"isSystemMessage"]) {
            id flag=DyyinRead(object,key);
            if ([flag isKindOfClass:NSNumber.class] && [flag boolValue]) return NO;
        }
        if (nativeMessage && [object isKindOfClass:nativeMessage]) {
            id flag=DyyinRead(object,@"userGenerated");
            if (![flag isKindOfClass:NSNumber.class] || ![flag boolValue]) return NO;
            generated=YES;
        }
    }

    return generated;
}
static UIFont *DyyinTimeFont(void) {
    double value = DyyinNumber(@"time.fontSize");
    CGFloat size = isfinite(value) && value > 0 ? MIN(18, MAX(9, value)) : 11;
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption2] scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightMedium] maximumPointSize:22];
}
static UIFont *DyyinRecallFont(void) {
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption1] scaledFontForFont:[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold] maximumPointSize:18];
}
static UIColor *DyyinReadableTimeColor(void) {
    UIColor *chosen = DyyinColorFromHex(DyyinString(@"time.color"), DyyinAccent());
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        UIColor *resolved = [chosen resolvedColorWithTraitCollection:traits];
        CGFloat red = 0, green = 0, blue = 0, alpha = 1;
        if (![resolved getRed:&red green:&green blue:&blue alpha:&alpha]) return resolved;
        CGFloat luminance = red * .2126 + green * .7152 + blue * .0722;
        if (traits.userInterfaceStyle != UIUserInterfaceStyleDark && luminance > .55) {
            CGFloat scale = .42 / luminance;
            return [UIColor colorWithRed:red * scale green:green * scale blue:blue * scale alpha:1];
        }
        if (traits.userInterfaceStyle == UIUserInterfaceStyleDark && luminance < .3)
            return [UIColor colorWithRed:.55 + red * .45 green:.55 + green * .45 blue:.55 + blue * .45 alpha:1];
        return resolved;
    }];
}
NSString *DyyinFormatMessageTime(NSTimeInterval timestamp) {
    timestamp = DyyinNormalizedTimestamp(timestamp);
    if (!timestamp) return @"";
    NSString *pattern = DyyinString(@"time.format");
    if (!pattern.length || pattern.length > 80) pattern = @"HH:mm:ss";
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:timestamp];
    NSDate *now = NSDate.date;
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    NSDateFormatter *formatter = thread[@"dyyin.MessageDateFormatter"];
    if (!formatter) { formatter = [NSDateFormatter new]; thread[@"dyyin.MessageDateFormatter"] = formatter; }
    formatter.locale = NSLocale.autoupdatingCurrentLocale;
    formatter.calendar = NSCalendar.autoupdatingCurrentCalendar;
    formatter.timeZone = NSTimeZone.localTimeZone;
    formatter.dateFormat = pattern;
    NSString *value = nil;
    @try { value = [formatter stringFromDate:date]; } @catch (__unused NSException *exception) { }
    if (!value.length) { formatter.dateFormat = @"HH:mm:ss"; value = [formatter stringFromDate:date]; }
    NSMutableString *tokens = [NSMutableString string];
    BOOL inLiteral = NO;
    for (NSUInteger index = 0; index < pattern.length; index++) {
        unichar character = [pattern characterAtIndex:index];
        if (character == '\'') { inLiteral = !inLiteral; continue; }
        if (!inLiteral) [tokens appendFormat:@"%C", character];
    }
    BOOL includesDate = [tokens rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"yYuUrQqMLwWdDFgEec"]].location != NSNotFound;
    if (!DyyinBool(@"time.smartDate") || includesDate) return value ?: @"";
    NSCalendar *calendar = NSCalendar.autoupdatingCurrentCalendar;
    if ([calendar isDate:date inSameDayAsDate:now]) return value ?: @"";
    NSDate *yesterday = [calendar dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:now options:0];
    if (yesterday && [calendar isDate:date inSameDayAsDate:yesterday]) return [@"昨天 " stringByAppendingString:value ?: @""];
    formatter.dateFormat = [calendar component:NSCalendarUnitYear fromDate:date] == [calendar component:NSCalendarUnitYear fromDate:now] ? @"MM-dd" : @"yyyy-MM-dd";
    return [NSString stringWithFormat:@"%@ %@", [formatter stringFromDate:date] ?: @"", value ?: @""];
}

static DyyinLayoutPosition DyyinPreferredPosition(NSString *key) {
    NSString *value = DyyinString(key);
    if ([value isEqualToString:@"above"]) return DyyinLayoutAbove;
    if ([value isEqualToString:@"below"]) return DyyinLayoutBelow;
    return DyyinLayoutRight;
}
static DyyinLayoutRect DyyinLayoutRectFromCGRect(CGRect rect) { return (DyyinLayoutRect){rect.origin.x, rect.origin.y, rect.size.width, rect.size.height}; }
static CGRect DyyinCGRectFromLayoutRect(DyyinLayoutRect rect) { return CGRectMake(rect.x, rect.y, rect.width, rect.height); }
static BOOL DyyinValidRect(CGRect rect) { return !CGRectIsNull(rect) && !CGRectIsInfinite(rect) && isfinite(rect.origin.x + rect.origin.y + rect.size.width + rect.size.height) && rect.size.width > 8 && rect.size.height > 8; }
static BOOL DyyinSignature(Class cls, SEL selector, const char *result, unsigned arguments) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != arguments) return NO;
    char type[64] = {0}; method_getReturnType(method, type, sizeof(type));
    if (type[0] != result[0]) return NO;
    for (unsigned index = 2; index < arguments; index++) {
        method_getArgumentType(method, index, type, sizeof(type));
        if (type[0] != '@') return NO;
    }
    return YES;
}

@interface DyyinRecallBadgeV103 : UIButton
@property(nonatomic, copy) NSString *conversationID;
@property(nonatomic, weak) UIViewController *source;
@end
@implementation DyyinRecallBadgeV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.layer.cornerRadius = 7;
        self.layer.masksToBounds = YES;
        self.layer.borderWidth = .5;
        self.contentEdgeInsets = UIEdgeInsetsMake(2, 6, 2, 6);
        self.titleLabel.font = DyyinRecallFont();
        self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addTarget:self action:@selector(openArchive) forControlEvents:UIControlEventTouchUpInside];
        self.accessibilityHint = @"打开当前会话的撤回记录";
    }
    return self;
}
- (void)openArchive {
    if (self.source && self.conversationID.length) DyyinPresentRecallArchive(self.source, self.conversationID);
}
@end

static UIColor *DyyinRecallAccent(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithRed:.86 green:.64 blue:.69 alpha:1] : [UIColor colorWithRed:.51 green:.28 blue:.34 alpha:1];
    }];
}
static void DyyinConfigureTime(UILabel *label, NSString *text) {
    label.text = text;
    label.font = DyyinTimeFont();
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = DyyinReadableTimeColor();
    label.lineBreakMode = NSLineBreakByTruncatingMiddle; label.adjustsFontSizeToFitWidth=YES; label.minimumScaleFactor=.72;
    label.layer.cornerRadius = 7;
    label.layer.masksToBounds = YES;
    label.backgroundColor = DyyinBool(@"time.background") ? [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithRed:.13 green:.15 blue:.16 alpha:.9] : [UIColor colorWithRed:.93 green:.95 blue:.95 alpha:.95];
    }] : UIColor.clearColor;
    label.layer.borderWidth = DyyinBool(@"time.background") ? .5 : 0;
    label.layer.borderColor = [[label.textColor colorWithAlphaComponent:.20] resolvedColorWithTraitCollection:label.traitCollection].CGColor;
    double opacity = DyyinNumber(@"time.opacity");
    label.alpha = isfinite(opacity) ? MIN(1, MAX(.35, opacity)) : .94;
    label.accessibilityLabel = [@"消息时间 " stringByAppendingString:text ?: @""];
}
static void DyyinConfigureRecall(DyyinRecallBadgeV103 *badge, BOOL available) {
    badge.titleLabel.font = DyyinRecallFont();
    [badge setTitle:DyyinRecallMarkerText() forState:UIControlStateNormal];
    badge.titleLabel.numberOfLines = 1; badge.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    UIColor *color = DyyinRecallAccent();
    [badge setTitleColor:color forState:UIControlStateNormal];
    badge.tintColor = color;
    badge.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithRed:.20 green:.16 blue:.18 alpha:.9] : [UIColor colorWithRed:.97 green:.93 blue:.94 alpha:.94];
    }];
    badge.layer.borderColor = [[color colorWithAlphaComponent:.27] resolvedColorWithTraitCollection:badge.traitCollection].CGColor;
    badge.accessibilityLabel = available ? @"对方已撤回，原始内容已保留" : @"对方已撤回，原文未取得";
}

@interface DyyinEditBadgeV103 : UIButton
@property(nonatomic, weak) UIViewController *source;
@property(nonatomic, copy) NSDictionary *record;
@end
@implementation DyyinEditBadgeV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.layer.cornerRadius = 7; self.layer.borderWidth = .5; self.clipsToBounds = YES;
        self.titleLabel.font = DyyinRecallFont(); self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        self.contentEdgeInsets = UIEdgeInsetsMake(2, 6, 2, 6);
        [self addTarget:self action:@selector(openHistory) forControlEvents:UIControlEventTouchUpInside];
        self.accessibilityHint = @"查看这条消息的原文、编辑版本和时间";
    } return self;
}
- (void)openHistory {
    if ([self.record[@"account"] isEqual:DyyinCurrentAccountID()]) DyyinPresentEditHistory(self.source, self.record[@"conversation"], self.record[@"key"]);
}
@end
static void DyyinConfigureEdit(UIButton *badge, NSUInteger changes) {
    badge.titleLabel.font = DyyinRecallFont(); badge.titleLabel.numberOfLines = 1;
    badge.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [badge setTitle:[NSString stringWithFormat:@"%@ · %lu", DyyinEditMarkerText(), (unsigned long)changes] forState:UIControlStateNormal];
    [badge setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    badge.backgroundColor = [UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:.96];
    badge.layer.borderColor = [UIColor.separatorColor resolvedColorWithTraitCollection:badge.traitCollection].CGColor;
    badge.accessibilityLabel = [NSString stringWithFormat:@"对方已编辑，已留存 %lu 次编辑，点按查看历史", (unsigned long)changes];
}
@interface DyyinCellDecorationStateV103 : NSObject
@property(nonatomic, weak) UIViewController *controller;
@property(nonatomic, weak) id message;
@property(nonatomic, weak) id observedMessage;
@property(nonatomic, copy) NSString *messageKey;
@property(nonatomic, copy) NSString *conversationID;
@property(nonatomic) NSTimeInterval timestamp;
@property(nonatomic) BOOL outgoing, directionKnown;
@property(nonatomic, strong) UILabel *timeLabel;
@property(nonatomic, strong) DyyinRecallBadgeV103 *recallBadge;
@property(nonatomic, strong) DyyinEditBadgeV103 *editBadge;
@property(nonatomic, strong) DyyinRecallCoverViewV103 *coverFallback;
@property(nonatomic, strong) UIImageView *authorFallback;
@property(nonatomic, weak) UIView *bubbleView;
@property(nonatomic, weak) UIView *messageContentView,*timeAnchorView;
@property(nonatomic) NSUInteger geometryGeneration;
@property(nonatomic, weak) UIView *tintedView;
@property(nonatomic, strong) UIImage *originalBubbleImage;
@property(nonatomic, strong) UIImage *appliedBubbleImage;
@property(nonatomic, weak) CAGradientLayer *tintedGradient;
@property(nonatomic, copy) NSArray *originalGradientColors;
@property(nonatomic, copy) NSArray *appliedGradientColors;
@property(nonatomic, weak) CALayer *tintedContentsLayer;
@property(nonatomic, strong) id originalLayerContents;
@property(nonatomic, strong) id appliedLayerContents;
@property(nonatomic, strong) UIColor *originalFill;
@property(nonatomic, strong) UIColor *appliedFill;
@property(nonatomic, copy) NSString *fillProperty;
@property(nonatomic) NSUInteger appearanceGeneration;
@property(nonatomic, copy) NSString *styleKey;
@property(nonatomic) NSUInteger layoutDepth;
@property(nonatomic) BOOL hasClockInset;
@property(nonatomic) CGRect unmodifiedContentFrame, insetContentFrame;
@property(nonatomic) BOOL queued;
@property(nonatomic) BOOL updating;
@property(nonatomic) BOOL recalled;
@property(nonatomic) BOOL available;
@property(nonatomic) BOOL plainBubbleActive;
@property(nonatomic) NSUInteger plainBubbleGeneration;
@property(nonatomic, strong) NSArray *plainBubbleParts;
@property(nonatomic, strong) NSArray *plainBubbleTextParts;
@end
@implementation DyyinCellDecorationStateV103 @end

@interface DyyinPlainBubblePartV103 : NSObject
@property(nonatomic, weak) UIView *view;
@property(nonatomic) BOOL originalHidden;
@property(nonatomic) BOOL changedHidden;
@property(nonatomic, strong) UIColor *originalBackground;
@property(nonatomic, strong) UIColor *appliedBackground;
@property(nonatomic, strong) UIColor *originalFill;
@property(nonatomic, strong) UIColor *appliedFill;
@property(nonatomic) CGFloat originalCornerRadius;
@property(nonatomic) CGFloat appliedCornerRadius;
@property(nonatomic) BOOL originalClips;
@property(nonatomic) BOOL appliedClips;
@property(nonatomic, weak) CALayer *layer;
@property(nonatomic, strong) id originalContents;
@property(nonatomic, strong) id appliedContents;
@property(nonatomic) BOOL clearedContents;
@property(nonatomic, copy) NSArray *originalColors;
@property(nonatomic, copy) NSArray *appliedColors;
@end
@implementation DyyinPlainBubblePartV103 @end

@interface DyyinPlainBubbleTextPartV103 : NSObject
@property(nonatomic, weak) UIView *view;
@property(nonatomic, strong) NSAttributedString *originalText;
@property(nonatomic, strong) NSAttributedString *appliedText;
@end
@implementation DyyinPlainBubbleTextPartV103 @end
static DyyinCellDecorationStateV103 *DyyinCellState(UITableViewCell *cell, BOOL create) {
    DyyinCellDecorationStateV103 *state = objc_getAssociatedObject(cell, &kDyyinCellStateKey);
    if (!state && create) { state = [DyyinCellDecorationStateV103 new]; objc_setAssociatedObject(cell, &kDyyinCellStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return state;
}
static void DyyinClearNativeMediaFallback(DyyinCellDecorationStateV103 *state) {
    [state.coverFallback cancel]; [state.coverFallback removeFromSuperview]; state.coverFallback = nil;
    [state.authorFallback removeFromSuperview]; state.authorFallback = nil;
}
static void DyyinRepairNativeMedia(UITableViewCell *cell, DyyinCellDecorationStateV103 *state, NSDictionary *record) {
    if (!record || !state.recalled) { DyyinClearNativeMediaFallback(state); return; }
    NSMutableArray *pending = [NSMutableArray arrayWithObject:cell.contentView]; NSUInteger budget = 160;
    UIImageView *cover = nil, *avatar = nil;
    while (pending.count && budget--) {
        UIView *view = pending.lastObject; [pending removeLastObject];
        NSString *name = NSStringFromClass(view.class);
        if ([@[@"AWEIMShareFeedCardView", @"AWEIMMediaView", @"AWEIMFeedInfoCardView", @"AWEIMShareLongVideoCardView"] containsObject:name]) {
            id candidate = DyyinRead(view, @"coverImageView"); if ([candidate isKindOfClass:UIImageView.class]) cover = candidate;
            candidate = DyyinRead(view, @"cardAvatarImageView"); if ([candidate isKindOfClass:UIImageView.class]) avatar = candidate;
            if (cover) break;
        }
        if (view != state.coverFallback && view != state.authorFallback) [pending addObjectsFromArray:view.subviews];
    }
    if (!cover || cover.image) { [state.coverFallback cancel]; [state.coverFallback removeFromSuperview]; state.coverFallback = nil; }
    else {
        if (!state.coverFallback) state.coverFallback = [DyyinRecallCoverViewV103 new];
        if (state.coverFallback.superview != cover) { [state.coverFallback removeFromSuperview]; [cover insertSubview:state.coverFallback atIndex:0]; }
        state.coverFallback.frame = cover.bounds; state.coverFallback.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [state.coverFallback configureRecord:record];
    }
    NSDictionary *share = record[@"share"];
    if (!avatar || avatar.image || ![share[@"authorID"] length] || ![share[@"authorAvatarURLs"] count]) { [state.authorFallback removeFromSuperview]; state.authorFallback = nil; }
    else {
        if (!state.authorFallback) { state.authorFallback = [UIImageView new]; state.authorFallback.userInteractionEnabled = NO; state.authorFallback.contentMode = UIViewContentModeScaleAspectFill; state.authorFallback.clipsToBounds = YES; }
        if (state.authorFallback.superview != avatar) { [state.authorFallback removeFromSuperview]; [avatar addSubview:state.authorFallback]; }
        state.authorFallback.frame = avatar.bounds; state.authorFallback.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        DyyinLoadAvatarURLs(state.authorFallback, share[@"authorAvatarURLs"], [NSString stringWithFormat:@"%@/author/%@", record[@"key"], share[@"authorID"]]);
    }
}
static void DyyinRestoreTint(DyyinCellDecorationStateV103 *state) {
    UIView *view = state.tintedView;
    UIColor *current = view ? DyyinRead(view, state.fillProperty) : nil;
    if (view && [current isKindOfClass:UIColor.class] && [current isEqual:state.appliedFill]) DyyinWrite(view, state.fillProperty, state.originalFill);
    if ([view isKindOfClass:UIImageView.class] && state.appliedBubbleImage && [(UIImageView *)view image] == state.appliedBubbleImage)
        [(UIImageView *)view setImage:state.originalBubbleImage];
    if (state.tintedGradient && [state.tintedGradient.colors isEqual:state.appliedGradientColors]) state.tintedGradient.colors = state.originalGradientColors;
    if (state.tintedContentsLayer && state.tintedContentsLayer.contents == state.appliedLayerContents) state.tintedContentsLayer.contents = state.originalLayerContents;
    state.tintedContentsLayer = nil; state.originalLayerContents = nil; state.appliedLayerContents = nil;
    state.originalBubbleImage = nil; state.appliedBubbleImage = nil; state.tintedGradient = nil; state.originalGradientColors = nil; state.appliedGradientColors = nil;
    state.tintedView = nil; state.originalFill = nil; state.appliedFill = nil; state.fillProperty = nil;
}
static void DyyinHideCellDecorations(DyyinCellDecorationStateV103 *state) {
    if (state.timeLabel && !state.timeLabel.hidden) state.timeLabel.hidden = YES;
    if (state.recallBadge && !state.recallBadge.hidden) state.recallBadge.hidden = YES;
    state.editBadge.hidden = YES; state.editBadge.record = nil;
    DyyinRestoreTint(state); DyyinRestorePlainBubble(state);
}
static BOOL DyyinIsOwnDecoration(UIView *view, DyyinCellDecorationStateV103 *state) { return view == state.timeLabel || view == state.recallBadge || view == state.editBadge; }

static BOOL DyyinDisplayedInCell(UIView *view, UITableViewCell *cell) {
    if (![view isKindOfClass:UIView.class] || view == cell || view == cell.contentView) return NO;
    UIView *ancestor = view;
    for (NSUInteger depth = 0; ancestor && depth < 20; depth++, ancestor = ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha < .01) return NO;
        if (ancestor == cell) return YES;
    }
    return NO;
}
static BOOL DyyinCanBeBubble(UIView *view, UITableViewCell *cell) {
    if (!DyyinDisplayedInCell(view, cell)) return NO;
    CGRect rect = [view convertRect:view.bounds toView:cell];
    if (!DyyinValidRect(rect) || rect.size.width > cell.bounds.size.width - 24 || !CGRectIntersectsRect(cell.bounds, rect)) return NO;
    NSString *name = NSStringFromClass(view.class);
    for (NSString *exclude in @[@"Avatar", @"Nickname", @"NameLabel", @"State", @"ReplyButton", @"QuickReply", @"Header", @"Footer"])
        if ([name containsString:exclude]) return NO;
    UIView *parent = view.superview;
    for (NSUInteger depth = 0; parent && parent != cell.contentView && depth < 12; depth++, parent = parent.superview) {
        if (![NSStringFromClass(parent.class) isEqual:@"AWEIMAudioContentView"]) continue;
        for (NSString *key in @[@"backPathView", @"forePathView", @"playStatusView"]) {
            UIView *wave = DyyinRead(parent, key);
            if ([wave isKindOfClass:UIView.class] && (view == wave || [view isDescendantOfView:wave])) return NO;
        }
    }
    return YES;
}
static UIView *DyyinActualBubbleView(UIView *view, UITableViewCell *cell) {
    if (![view isKindOfClass:UIView.class]) return nil;
    if ([NSStringFromClass(view.class) isEqualToString:@"AWEIMMessageBubbleGradientView"]) {
        // updateContentRect: 会把它们定位在更宽的承载视图内。
        for (NSString *key in @[@"userBubbleView", @"gradientView"]) {
            UIView *inner = DyyinRead(view, key);
            if (DyyinCanBeBubble(inner, cell) && [inner isDescendantOfView:view]) {
                if (![inner isKindOfClass:UIImageView.class] || [(UIImageView *)inner image]) return inner;
            }
        }
    }
    return DyyinCanBeBubble(view, cell) ? view : nil;
}
static NSInteger DyyinBubbleScore(UIView *view) {
    NSString *name = NSStringFromClass(view.class);
    if ([name isEqualToString:@"AWEIMShapeView"]) return 120;
    if ([name isEqualToString:@"AWEIMMessageBubbleGradientView"]) return 150;
    if ([name isEqualToString:@"AWEIMMessageBubbleThemeView"]) return 110;
    if ([name hasPrefix:@"AWEIM"] && [name containsString:@"Bubble"] && ![name containsString:@"Window"]) return 100;
    if ([name hasPrefix:@"AWEIM"] && ([name containsString:@"ImageContentView"] || [name containsString:@"VideoContentView"] || [name containsString:@"AudioContentView"])) return 95;
    if ([name hasPrefix:@"AWEIM"] && [name containsString:@"CardView"]) return 105;
    if ([name hasPrefix:@"AWEIM"] && [name hasSuffix:@"ContentView"] &&
        ([name containsString:@"Share"] || [name containsString:@"Feed"] || [name containsString:@"Aweme"] ||
         [name containsString:@"Lynx"] || [name containsString:@"BigPicture"] || [name containsString:@"LinkPreview"])) return 105;
    if ([name hasPrefix:@"AWEIM"] && ([name containsString:@"TextContent"] || [name containsString:@"RichText"])) return 80;
    if ([name hasPrefix:@"AWEIM"] && [name containsString:@"GiphyContentView"]) return 90;
    return 0;
}
static void DyyinConsiderBubble(UIView *view, UITableViewCell *cell, NSInteger priority, UIView **best, NSInteger *score) {
    if (![view isKindOfClass:UIView.class] || priority <= *score) return;
    UIView *actual = DyyinActualBubbleView(view, cell);
    if (actual) { *best = actual; *score = priority; }
}
static void DyyinFindBubbleInView(UIView *view, UITableViewCell *cell, NSUInteger depth, NSUInteger *budget, UIView **best, NSInteger *score) {
    if (depth > 8 || !*budget || view.hidden || view.alpha < .01) return;
    (*budget)--;
    NSInteger candidate = DyyinBubbleScore(view);
    DyyinConsiderBubble(view, cell, candidate, best, score);
    for (UIView *child in view.subviews) DyyinFindBubbleInView(child, cell, depth + 1, budget, best, score);
}
static UIView *DyyinContentFromComponents(id manager, UITableViewCell *cell, NSUInteger depth, NSUInteger *budget) {
    if (!manager || depth > 3 || !*budget) return nil;
    id components = DyyinRead(manager, @"components");
    if (![components isKindOfClass:NSArray.class]) return nil;
    for (id component in components) {
        if (!*budget) break;
        (*budget)--;
        NSString *name = NSStringFromClass([component class]);
        if (![name hasPrefix:@"AWEIM"] || ![name containsString:@"ContentComponent"]) continue;
        // 这些原生 getter 用来识别消息内容，而非猜测 UILabel
        //（昵称和其他插件可能用同一个 label 类）。
        UIView *visible = DyyinRead(component, @"visibleContentView");
        if (DyyinCanBeBubble(visible, cell)) return visible;
        visible = DyyinRead(DyyinRead(component, @"presenter"), @"view");
        if (DyyinCanBeBubble(visible, cell)) return visible;
        visible = DyyinContentFromComponents(DyyinRead(component, @"componentManager"), cell, depth + 1, budget);
        if (visible) return visible;
    }
    return nil;
}
static UIView *DyyinFindBubble(UITableViewCell *cell, UIView **content) {
    id model = DyyinViewModelForCell(cell);
    UIView *visible = DyyinRead(cell, @"visibleContentView");
    if (!DyyinCanBeBubble(visible, cell)) {
        NSUInteger componentBudget = 48;
        visible = DyyinContentFromComponents(DyyinRead(model, @"componentManager"), cell, 0, &componentBudget);
    }
    if (!DyyinCanBeBubble(visible, cell)) visible = DyyinRead(cell, @"contentTargetView");
    *content = DyyinCanBeBubble(visible, cell) ? visible : nil;
    UIView *best = nil; NSInteger score = 0; NSUInteger budget = 220;
    DyyinConsiderBubble(DyyinRead(cell, @"bubbleView"), cell, 175, &best, &score);
    DyyinConsiderBubble(*content, cell, 90, &best, &score);
    DyyinFindBubbleInView(cell.contentView, cell, 0, &budget, &best, &score);
    if (*content && best && best != *content &&
        !CGRectIntersectsRect([best convertRect:best.bounds toView:cell], [*content convertRect:(*content).bounds toView:cell])) best = *content;
    return best;
}
static UIColor *DyyinPlainBubbleFallbackColor(BOOL outgoing, UITraitCollection *traits) {
    if (traits.userInterfaceStyle == UIUserInterfaceStyleDark) return outgoing ? [UIColor colorWithRed:.24 green:.25 blue:.29 alpha:1] : [UIColor colorWithRed:.22 green:.22 blue:.23 alpha:1];
    return outgoing ? [UIColor colorWithRed:.87 green:.89 blue:.96 alpha:1] : [UIColor colorWithRed:.93 green:.93 blue:.94 alpha:1];
}
static UIColor *DyyinPlainBubbleReferenceColor(UITableViewCell *cell, BOOL outgoing, UITraitCollection *traits) {
    UITableView *table = DyyinRead(DyyinRead(DyyinCellState(cell,NO),@"controller"),@"tableView");
    for (UITableViewCell *other in table.visibleCells) {
        if (other == cell || !DyyinMessageAllowsBubbleTint(other)) continue;
        NSDictionary *record = DyyinRecallRecordForMessage(DyyinMessageForCell(other));
        BOOL otherOutgoing = [record[@"sender"] length] ? [record[@"sender"] isEqualToString:record[@"account"]] : [DyyinMessageDirection(DyyinMessageForCell(other),DyyinCurrentAccountID()) boolValue];
        if (otherOutgoing != outgoing) continue;
        UIView *root = other.contentView; NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:root]; BOOL hasSkin = NO;
        for (NSUInteger visited=0; pending.count && visited<128; visited++) {
            UIView *view = pending.lastObject; [pending removeLastObject]; NSString *name = NSStringFromClass(view.class);
            UIView *skin = DyyinRead(view,@"userBubbleView");
            if ([name isEqual:@"AWEIMMessageBubbleGradientView"] && [skin isKindOfClass:UIImageView.class] && ((UIImageView *)skin).image) { hasSkin=YES; break; }
            for (UIView *child in view.subviews) { if (pending.count>=128) break; [pending addObject:child]; }
        }
        if (hasSkin) continue;
        UIView *content=nil; UIView *bubble = DyyinFindBubble(other,&content); UIColor *color = DyyinRead(bubble,@"fillColor");
        if (![color isKindOfClass:UIColor.class] || CGColorGetAlpha(color.CGColor)<.05) color=bubble.backgroundColor;
        if ([color isKindOfClass:UIColor.class] && CGColorGetAlpha(color.CGColor)>=.05) return [color resolvedColorWithTraitCollection:traits];
        CAGradientLayer *gradient = [bubble.layer isKindOfClass:CAGradientLayer.class] ? (id)bubble.layer : nil;
        if (!gradient) for (CALayer *layer in bubble.layer.sublayers) if ([layer isKindOfClass:CAGradientLayer.class]) { gradient=(id)layer; break; }
        id value=gradient.colors.firstObject;
        if (value && CFGetTypeID((__bridge CFTypeRef)value)==CGColorGetTypeID()) return [UIColor colorWithCGColor:(__bridge CGColorRef)value];
    }
    return DyyinPlainBubbleFallbackColor(outgoing,traits);
}
static void DyyinRestorePlainBubble(DyyinCellDecorationStateV103 *state) {
    for (DyyinPlainBubbleTextPartV103 *part in state.plainBubbleTextParts) {
        UIView *view=part.view;
        id current=view ? DyyinRead(view,@"attributedText") : nil;
        if ([current isKindOfClass:NSAttributedString.class] && [current isEqualToAttributedString:part.appliedText]) DyyinWrite(view,@"attributedText",part.originalText);
    }
    for (DyyinPlainBubblePartV103 *part in state.plainBubbleParts) {
        UIView *view=part.view; CALayer *layer=part.layer;
        if (view && part.changedHidden && view.hidden) view.hidden=part.originalHidden;
        if (view && part.appliedBackground && [view.backgroundColor isEqual:part.appliedBackground]) view.backgroundColor=part.originalBackground;
        UIColor *fill=view ? DyyinRead(view,@"fillColor") : nil;
        if (view && part.appliedFill && [fill isEqual:part.appliedFill]) DyyinWrite(view,@"fillColor",part.originalFill);
        if (view && part.appliedCornerRadius && fabs(view.layer.cornerRadius-part.appliedCornerRadius)<.001) view.layer.cornerRadius=part.originalCornerRadius;
        if (view && part.appliedClips && view.clipsToBounds==part.appliedClips) view.clipsToBounds=part.originalClips;
        if (layer && part.clearedContents && !layer.contents) layer.contents=part.originalContents;
        else if (layer && part.appliedContents && layer.contents==part.appliedContents) layer.contents=part.originalContents;
        if (layer && part.appliedColors && [layer isKindOfClass:CAGradientLayer.class] && [((CAGradientLayer *)layer).colors isEqual:part.appliedColors]) ((CAGradientLayer *)layer).colors=part.originalColors;
    }
    state.plainBubbleTextParts=nil; state.plainBubbleParts=nil; state.plainBubbleActive=NO; state.plainBubbleGeneration=0;
}
static DyyinPlainBubblePartV103 *DyyinPlainPartForView(NSMutableArray *parts, UIView *view) {
    for (DyyinPlainBubblePartV103 *part in parts) if (part.view==view) return part;
    DyyinPlainBubblePartV103 *part=[DyyinPlainBubblePartV103 new]; part.view=view; part.originalHidden=view.hidden;
    part.originalBackground=view.backgroundColor; part.originalFill=DyyinRead(view,@"fillColor");
    part.originalCornerRadius=view.layer.cornerRadius; part.originalClips=view.clipsToBounds; [parts addObject:part]; return part;
}
static void DyyinHidePlainSkinView(NSMutableArray *parts, UIView *view) {
    if (!view || view.hidden) return;
    DyyinPlainBubblePartV103 *part=DyyinPlainPartForView(parts,view); part.changedHidden=YES; view.hidden=YES;
}
static void DyyinSetPlainBubbleSurface(NSMutableArray *parts, UIView *view, UIColor *color) {
    if (!view || ![view isKindOfClass:UIView.class]) return;
    DyyinPlainBubblePartV103 *part=DyyinPlainPartForView(parts,view);
    view.backgroundColor=color; part.appliedBackground=color;
    if ([view respondsToSelector:NSSelectorFromString(@"setFillColor:")]) { DyyinWrite(view,@"fillColor",color); part.appliedFill=color; }
    if (view.layer.cornerRadius<6) { part.appliedCornerRadius=16; view.layer.cornerRadius=16; }
    if (!view.clipsToBounds) { part.appliedClips=YES; view.clipsToBounds=YES; }
}
static void DyyinFlattenPlainGradient(NSMutableArray *parts, CALayer *root, UIColor *color, NSUInteger depth) {
    if (depth>4) return;
    for (CALayer *layer in root.sublayers) {
        if ([layer isKindOfClass:CAGradientLayer.class] && ((CAGradientLayer *)layer).colors.count) {
            DyyinPlainBubblePartV103 *part=[DyyinPlainBubblePartV103 new]; part.layer=layer; part.originalColors=((CAGradientLayer *)layer).colors;
            NSMutableArray *flat=[NSMutableArray array]; for (NSUInteger i=0;i<part.originalColors.count;i++) [flat addObject:(__bridge id)color.CGColor];
            part.appliedColors=flat; ((CAGradientLayer *)layer).colors=flat; [parts addObject:part];
        }
        if (layer.contents) { DyyinPlainBubblePartV103 *part=[DyyinPlainBubblePartV103 new]; part.layer=layer; part.originalContents=layer.contents; part.clearedContents=YES; layer.contents=nil; [parts addObject:part]; }
        DyyinFlattenPlainGradient(parts,layer,color,depth+1);
    }
}
static BOOL DyyinRecolorPlainBubbleText(NSMutableArray *textParts, UIView *cell, UIColor *color) {
    CGFloat red=0,green=0,blue=0,alpha=1; [color getRed:&red green:&green blue:&blue alpha:&alpha];
    UIColor *textColor=(red*.2126+green*.7152+blue*.0722)*alpha+1-alpha>.50 ? [UIColor colorWithRed:.10 green:.10 blue:.12 alpha:1] : [UIColor colorWithRed:.96 green:.96 blue:.97 alpha:1];
    Class labelClass=NSClassFromString(@"IESIMTextKitLabel"); if (!labelClass) return NO;
    NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:cell]; BOOL changed=NO;
    for (NSUInteger visited=0; pending.count && visited<180; visited++) {
        UIView *view=pending.lastObject; [pending removeLastObject]; NSString *name=NSStringFromClass(view.class);
        if ([name containsString:@"Giphy"] || [name containsString:@"Emoticon"] || [name containsString:@"Sticker"] || [name containsString:@"Emoji"]) continue;
        if ([view isKindOfClass:labelClass]) {
            NSAttributedString *original=DyyinRead(view,@"attributedText");
            if (original.length && original.length<8192) {
                __block UIColor *dominant=nil; __block NSUInteger largest=0;
                [original enumerateAttribute:NSForegroundColorAttributeName inRange:NSMakeRange(0,original.length) options:0 usingBlock:^(id value,NSRange range,BOOL *stop){
                    if (![value isKindOfClass:UIColor.class] || [original attribute:NSLinkAttributeName atIndex:range.location effectiveRange:NULL] || [original attribute:NSAttachmentAttributeName atIndex:range.location effectiveRange:NULL]) return;
                    NSUInteger weight=range.length;
                    if (weight>largest) { largest=weight; dominant=value; }
                }];
                if (dominant) {
                    NSMutableAttributedString *copy=[original mutableCopy];
                    [original enumerateAttribute:NSForegroundColorAttributeName inRange:NSMakeRange(0,original.length) options:0 usingBlock:^(id value,NSRange range,BOOL *stop){
                        if ([value isKindOfClass:UIColor.class] && [value isEqual:dominant] &&
                            ![original attribute:NSLinkAttributeName atIndex:range.location effectiveRange:NULL] &&
                            ![original attribute:NSAttachmentAttributeName atIndex:range.location effectiveRange:NULL]) [copy addAttribute:NSForegroundColorAttributeName value:textColor range:range];
                    }];
                    if (![copy isEqualToAttributedString:original]) { DyyinPlainBubbleTextPartV103 *part=[DyyinPlainBubbleTextPartV103 new]; part.view=view; part.originalText=original; part.appliedText=copy; [textParts addObject:part]; DyyinWrite(view,@"attributedText",copy); changed=YES; }
                }
            }
        } else for (UIView *child in view.subviews) { if (pending.count>=180) break; [pending addObject:child]; }
    }
    return changed;
}
static BOOL DyyinApplyPlainBubbleSkin(DyyinCellDecorationStateV103 *state, UITableViewCell *cell, BOOL outgoing, UITraitCollection *traits) {
    NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:cell.contentView], *skinViews=[NSMutableArray array], *hosts=[NSMutableArray array], *surfaces=[NSMutableArray array];
    for (NSUInteger visited=0; pending.count && visited<220; visited++) {
        UIView *view=pending.lastObject; [pending removeLastObject]; NSString *name=NSStringFromClass(view.class);
        if ([name isEqual:@"AWEIMMessageBubbleGradientView"]) {
            UIView *bubble=DyyinRead(view,@"userBubbleView");
            if ([bubble isKindOfClass:UIImageView.class] && ((UIImageView *)bubble).image) { [skinViews addObject:bubble]; [hosts addObject:view]; }
        } else if ([name isEqual:@"AWEIMMessageBubbleThemeView"]) {
            BOOL themed=NO;
            for (NSString *key in @[@"leftTopView",@"rightTopView",@"leftBottomView",@"rightBottomView"]) { id image=DyyinRead(view,key); if ([image isKindOfClass:UIImageView.class] && ((UIImageView *)image).image) themed=YES; }
            if (themed) {
                [skinViews addObject:view];
                for (UIView *parent=view.superview; parent && parent!=cell.contentView; parent=parent.superview) {
                    NSString *parentName=NSStringFromClass(parent.class);
                    if ([parentName isEqual:@"AWEIMShapeView"] || [parentName containsString:@"MessageBubble"]) { [surfaces addObject:parent]; break; }
                }
            }
        } else if ([name isEqual:@"AWEIMMessageAnimationBubbleView"] && DyyinIdentifier(DyyinRead(view,@"bubbleID")).length) [skinViews addObject:view];
        for (UIView *child in view.subviews) { if (pending.count>=220) break; [pending addObject:child]; }
    }
    if (!DyyinRecallShouldNormalizeBubbleSkin(state.recalled,DyyinBool(@"recall.plainBubbleOnSkin"),DyyinMessageAllowsBubbleTint(cell),skinViews.count>0)) return NO;
    UIColor *fill=DyyinPlainBubbleReferenceColor(cell,outgoing,traits);
    if (DyyinBool(@"recall.tintBubble")) fill=[DyyinTintColor(@"recall.bubbleColor") resolvedColorWithTraitCollection:traits];
    NSMutableArray *parts=[NSMutableArray array], *textParts=[NSMutableArray array];
    for (UIView *view in skinViews) DyyinHidePlainSkinView(parts,view);
    for (UIView *host in hosts) {
        UIView *surface=DyyinRead(host,@"gradientView");
        if ([surface isKindOfClass:UIView.class]) { DyyinSetPlainBubbleSurface(parts,surface,fill); DyyinFlattenPlainGradient(parts,surface.layer,fill,0); }
    }
    for (UIView *surface in surfaces) DyyinSetPlainBubbleSurface(parts,surface,fill);
    UIView *content=state.messageContentView;
    if (!DyyinCanBeBubble(content,cell)) {
        NSUInteger componentBudget=48;
        content=DyyinContentFromComponents(DyyinRead(DyyinViewModelForCell(cell),@"componentManager"),cell,0,&componentBudget);
    }
    if (!surfaces.count && !hosts.count) {
        UIView *candidate=state.bubbleView;
        if (!DyyinCanBeBubble(candidate,cell)) candidate=DyyinFindBubble(cell,&content);
        NSString *candidateName=NSStringFromClass(candidate.class);
        if ([candidateName isEqual:@"AWEIMShapeView"] || [candidateName containsString:@"MessageBubble"]) DyyinSetPlainBubbleSurface(parts,candidate,fill);
    }
    DyyinRecolorPlainBubbleText(textParts,content ?: cell,fill);
    state.plainBubbleParts=parts; state.plainBubbleTextParts=textParts; state.plainBubbleActive=YES; state.plainBubbleGeneration=DyyinDecorationGeneration;
    return YES;
}
static CGRect DyyinBubbleRect(UITableViewCell *cell, UIView *bubble, UIView *content) {
    CGRect rect = bubble ? [bubble convertRect:bubble.bounds toView:cell] : CGRectNull;
    if (bubble && [NSStringFromClass(bubble.class) isEqualToString:@"AWEIMShapeView"]) {
        CAShapeLayer *layer = DyyinRead(bubble, @"shapeLayer");
        if ([layer isKindOfClass:CAShapeLayer.class] && layer.path) {
            CGRect path = CGPathGetBoundingBox(layer.path);
            if (DyyinValidRect(path)) rect = [bubble convertRect:path toView:cell];
        }
    }
    if (content && content != bubble) {
        CGRect contentRect = [content convertRect:content.bounds toView:cell];
        CGRect combined = CGRectIsNull(rect) ? contentRect : CGRectUnion(rect, contentRect);
        if (DyyinValidRect(combined) && combined.size.width <= cell.bounds.size.width - 24) rect = combined;
    }
    if (DyyinValidRect(rect)) return rect;
    SEL selector = NSSelectorFromString(@"messageBubbleFrame");
    Method method = class_getInstanceMethod(cell.class, selector);
    char result[160] = {0};
    if (!method || method_getNumberOfArguments(method) != 2) return CGRectNull;
    method_getReturnType(method, result, sizeof(result));
    if (strcmp(result, @encode(CGRect)) != 0) return CGRectNull;
    rect = ((CGRect (*)(id, SEL))objc_msgSend)(cell, selector);
    return DyyinValidRect(rect) ? rect : CGRectNull;
}

static BOOL DyyinTimeAccessory(NSString *name) {
    for (NSString *part in @[@"Avatar",@"Portrait",@"Nickname",@"NameLabel",@"Quote",@"Reference",@"ReplyCard",@"ReplyDetail",@"ReplyButton",@"QuickReply",@"RepliedMessage",@"RefMessage",@"Header",@"Footer",@"TimeLabel",@"ReadStatus"])
        if ([name containsString:part]) return YES;
    return NO;
}
static void DyyinTimeAnchorInTree(UIView *v, UITableViewCell *cell, DyyinCellDecorationStateV103 *state, unsigned depth,
    NSUInteger *budget, NSInteger *bestScore, UIView **best) {
    if (!v || depth>12 || !*budget || v.hidden || v.alpha<.01 || DyyinIsOwnDecoration(v,state)) return;
    --*budget; NSString *name=NSStringFromClass(v.class);
    if (DyyinTimeAccessory(name) || [name hasPrefix:@"Dyyin"]) return;
    NSInteger score=0;
    if ([name isEqual:@"AWEIMShapeView"] || [name containsString:@"MessageBubbleGradient"]) score=160;
    else if ([name containsString:@"TextContent"] || [name containsString:@"RichText"]) score=145;
    else if ([name containsString:@"Sticker"] || [name containsString:@"Emoticon"] || [name containsString:@"Emoji"] || [name containsString:@"Giphy"]) score=140;
    else if (DyyinBubbleScore(v)>0) score=100;
    else if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image && v.bounds.size.height>=25) score=35;
    else if ([v isKindOfClass:UILabel.class] && [(UILabel *)v text].length) score=20;
    if (score>0 && score>=*bestScore) {
        UIView *candidate=DyyinActualBubbleView(v,cell);

        if (!candidate && score>=80 && DyyinDisplayedInCell(v,cell)) {
            CGRect wide=[v convertRect:v.bounds toView:cell];
            if (DyyinValidRect(wide) && wide.size.width<=cell.bounds.size.width+.5 && CGRectIntersectsRect(cell.bounds,wide)) candidate=v;
        }
        if (candidate) {
            CGRect frame=[candidate convertRect:candidate.bounds toView:cell];
            if (score<=35 && (CGRectGetMidX(frame)<40 || CGRectGetMidX(frame)>CGRectGetMaxX(cell.bounds)-40)) candidate=nil;
            if (candidate && (score>*bestScore || !*best || CGRectGetMinY(frame)<CGRectGetMinY([*best convertRect:(*best).bounds toView:cell]))) {
                *bestScore=score; *best=candidate;
            }
        }
    }
    for (UIView *child in v.subviews) DyyinTimeAnchorInTree(child,cell,state,depth+1,budget,bestScore,best);
}
static CGRect DyyinVisibleObstacleBounds(UIView *view) {
    UIColor *background = view.backgroundColor;
    BOOL filled = background && CGColorGetAlpha(background.CGColor) > .01;
    if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        if (!label.text.length && !label.attributedText.length) return filled ? view.bounds : CGRectNull;
        if (filled) return view.bounds;
        // textRect 反映换行、对齐与原生内边距。label 的
        // 透明全宽 frame 本身不是绘制出来的内容。
        CGRect text = [label textRectForBounds:label.bounds limitedToNumberOfLines:label.numberOfLines];
        return CGRectIsEmpty(text) ? view.bounds : CGRectIntersection(view.bounds, text);
    }
    if ([view isKindOfClass:UIImageView.class]) {
        UIImageView *image = (UIImageView *)view;
        if (!image.image && !image.highlightedImage && !image.animationImages.count && !filled) return CGRectNull;
    }
    return view.bounds;
}
static void DyyinCollectObstacles(UIView *view, UITableViewCell *cell, UIView *bubble, UIView *content, DyyinCellDecorationStateV103 *state,
    NSUInteger depth, NSUInteger *budget, DyyinLayoutRect *rects, size_t *count) {
    if (!view || depth > 8 || !*budget || *count >= 128 || view.hidden || view.alpha < .01 || DyyinIsOwnDecoration(view, state)) return;
    (*budget)--;
    if (view == bubble) return;
    NSString *name = NSStringFromClass(view.class);
    BOOL ornament = [name containsString:@"Separator"] || [name containsString:@"Background"] || [name containsString:@"Highlight"] || [name containsString:@"Selection"];
    BOOL container = (bubble && [bubble isDescendantOfView:view]) || (content && [content isDescendantOfView:view]);
    BOOL paint = DyyinTimeAccessory(name) || [view isKindOfClass:UILabel.class] || [view isKindOfClass:UIImageView.class] || [view isKindOfClass:UIControl.class] || [name containsString:@"Label"] || [name containsString:@"Avatar"];
    if (view != cell.contentView && paint && !ornament && !container) {
        CGRect local = DyyinVisibleObstacleBounds(view);
        if (!CGRectIsNull(local) && !CGRectIsEmpty(local)) {
            CGRect rect = CGRectIntersection(cell.bounds, [view convertRect:local toView:cell]);
            if (!CGRectIsNull(rect) && !CGRectIsEmpty(rect)) rects[(*count)++] = DyyinLayoutRectFromCGRect(CGRectInset(rect, -1, -1));
        }
    }
    for (UIView *child in view.subviews) DyyinCollectObstacles(child, cell, bubble, content, state, depth + 1, budget, rects, count);
}
static BOOL DyyinViewContainsTransparentMedia(UIView *view, NSUInteger depth, NSUInteger *budget) {
    if (!view || depth > 6 || !*budget) return NO;
    (*budget)--;
    NSString *name = NSStringFromClass(view.class);
    for (NSString *word in @[@"Giphy", @"Emoticon", @"Emoji", @"Sticker", @"ImageContent", @"VideoContent", @"WatchOnce"])
        if ([name containsString:word]) return YES;
    for (UIView *child in view.subviews) if (DyyinViewContainsTransparentMedia(child, depth + 1, budget)) return YES;
    return NO;
}
static UIColor *DyyinTintColor(NSString *key) {
    UIColor *chosen = DyyinColorFromHex(DyyinString(key), [UIColor colorWithRed:.29 green:.19 blue:.22 alpha:1]);
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        if (traits.userInterfaceStyle == UIUserInterfaceStyleDark) return chosen;
        CGFloat r = 0, g = 0, b = 0, a = 1; [chosen getRed:&r green:&g blue:&b alpha:&a];
        return [UIColor colorWithRed:.78 + .22*r green:.78 + .22*g blue:.78 + .22*b alpha:1];
    }];
}
static void DyyinApplyTint(DyyinCellDecorationStateV103 *state, UIView *bubble, NSString *colorKey, UITraitCollection *traits) {
    if (!colorKey.length || !bubble) { DyyinRestoreTint(state); return; }
    NSUInteger budget = 100;
    if (DyyinViewContainsTransparentMedia(bubble, 0, &budget)) { DyyinRestoreTint(state); return; }
    UIColor *color = [DyyinTintColor(colorKey) resolvedColorWithTraitCollection:traits];
    if ([bubble isKindOfClass:UIImageView.class]) {
        UIImageView *image = (UIImageView *)bubble;
        if (!image.image || DyyinRead(bubble.superview, @"userBubbleView") != bubble) { DyyinRestoreTint(state); return; }
        if (state.tintedView != image || image.image != state.appliedBubbleImage) {
            DyyinRestoreTint(state); state.originalBubbleImage = image.image;
            state.appliedBubbleImage = [image.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
            state.originalFill = image.tintColor; state.tintedView = image; state.fillProperty = @"tintColor";
        } else if (![image.tintColor isEqual:state.appliedFill]) state.originalFill = image.tintColor;
        image.image = state.appliedBubbleImage; image.tintColor = color; state.appliedFill = color; return;
    }
    CAGradientLayer *gradient = nil;
    BOOL nativeGradient = [NSStringFromClass(bubble.superview.class) isEqual:@"AWEIMMessageBubbleGradientView"] && DyyinRead(bubble.superview, @"gradientView") == bubble;
    if (nativeGradient) {
        if ([bubble.layer isKindOfClass:CAGradientLayer.class]) gradient = (CAGradientLayer *)bubble.layer;
        else for (CALayer *layer in bubble.layer.sublayers) if ([layer isKindOfClass:CAGradientLayer.class]) { gradient = (CAGradientLayer *)layer; break; }
    }
    if (gradient.colors.count) {
        if (state.tintedGradient != gradient) { DyyinRestoreTint(state); state.tintedGradient = gradient; state.originalGradientColors = gradient.colors; }
        else if (![gradient.colors isEqual:state.appliedGradientColors]) state.originalGradientColors = gradient.colors;
        NSMutableArray *colors = [NSMutableArray array];
        for (NSUInteger i = 0; i < state.originalGradientColors.count; i++) [colors addObject:(__bridge id)color.CGColor];
        if (![gradient.colors isEqual:colors]) gradient.colors = colors;
        state.appliedGradientColors = colors; return;
    }
    id contents = bubble.layer.contents;
    if (nativeGradient && contents && CFGetTypeID((__bridge CFTypeRef)contents) == CGImageGetTypeID()) {
        if (state.tintedContentsLayer == bubble.layer && contents == state.appliedLayerContents && [state.appliedFill isEqual:color]) return;
        if (state.tintedContentsLayer != bubble.layer || contents != state.appliedLayerContents) {
            DyyinRestoreTint(state); state.tintedContentsLayer = bubble.layer; state.originalLayerContents = contents;
        }
        UIImage *original = [UIImage imageWithCGImage:(__bridge CGImageRef)state.originalLayerContents];
        UIImage *painted = [original imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
        if (!painted.CGImage) { DyyinRestoreTint(state); return; }
        state.appliedLayerContents = (__bridge id)painted.CGImage; state.appliedFill = color;
        bubble.layer.contents = state.appliedLayerContents; return;
    }
    UIView *target = bubble;
    NSString *property = [NSStringFromClass(target.class) isEqualToString:@"AWEIMShapeView"] ? @"fillColor" : @"backgroundColor";
    UIColor *current = DyyinRead(target, property);
    if ((!current || ![current isKindOfClass:UIColor.class] || CGColorGetAlpha(current.CGColor) < .05) && [NSStringFromClass(bubble.class) isEqualToString:@"AWEIMMessageBubbleGradientView"]) {
        UIView *gradient = DyyinRead(bubble, @"gradientView");
        if ([gradient isKindOfClass:UIView.class] && ![gradient isKindOfClass:UIImageView.class]) { target = gradient; property = @"backgroundColor"; current = gradient.backgroundColor; }
    }
    if (![current isKindOfClass:UIColor.class] || CGColorGetAlpha(current.CGColor) < .05) { DyyinRestoreTint(state); return; }
    if (state.tintedView == target && [state.fillProperty isEqualToString:property] && [state.appliedFill isEqual:color] && [current isEqual:color]) return;
    if (state.tintedGradient || state.tintedContentsLayer || state.appliedBubbleImage || state.tintedView != target || ![state.fillProperty isEqualToString:property]) { DyyinRestoreTint(state); state.originalFill = current; }
    else if (![current isEqual:state.appliedFill]) state.originalFill = current;
    state.tintedView = target; state.fillProperty = property; state.appliedFill = color;
    DyyinWrite(target, property, color);
}
static BOOL DyyinMessageAllowsBubbleTint(UITableViewCell *cell) {
    NSString *name = NSStringFromClass([DyyinViewModelForCell(cell) class]);
    for (NSString *word in @[@"Giphy", @"Emoticon", @"Emoji", @"Sticker", @"NormalImage", @"MixImage", @"VideoMessage", @"EncryptedImage", @"MixVideo"])
        if ([name containsString:word]) return NO;
    return YES;
}
static UIUserInterfaceStyle DyyinChatStyle(UIView *view) {
    Class cls = NSClassFromString(@"AWEUIThemeManager");
    Method method = class_getClassMethod(cls, NSSelectorFromString(@"isLightTheme"));
    if (method && method_getNumberOfArguments(method) == 2) {
        char result[8] = {0}; method_getReturnType(method, result, sizeof(result));
        if (result[0] == 'B' || result[0] == 'c') return ((BOOL (*)(id, SEL))objc_msgSend)(cls, NSSelectorFromString(@"isLightTheme")) ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    }
    return view.window.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
}
static char DyyinClockMetricKey, DyyinClockHeightPendingKey, DyyinClockDesiredKey, DyyinClockAppliedKey;
static BOOL DyyinClockTableNeedsLayout(id table, NSString *key, BOOL enabled) {
    NSString *applied=objc_getAssociatedObject(table,&DyyinClockAppliedKey);
    objc_setAssociatedObject(table,&DyyinClockDesiredKey,key,OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (!enabled && !applied) return NO;
    return ![applied isEqual:key];
}
@interface DyyinClockMetricV103 : NSObject
@property(nonatomic) CGFloat nativeHeight, width, lane;
@property(nonatomic) BOOL needsSideFallback;
@property(nonatomic,weak) id excludedBinding;
@property(nonatomic,copy) NSString *layoutKey;
@end
@implementation DyyinClockMetricV103 @end
static DyyinClockMetricV103 *DyyinMetricForModel(id model, BOOL create) {
    if (!model) return nil;
    DyyinClockMetricV103 *metric=objc_getAssociatedObject(model,&DyyinClockMetricKey);
    if (!metric && create) { metric=[DyyinClockMetricV103 new]; objc_setAssociatedObject(model,&DyyinClockMetricKey,metric,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return metric;
}
static id DyyinListModelAtPath(UIViewController *controller, NSIndexPath *path) {
    id list=DyyinRead(controller,@"listViewModel"); SEL sel=NSSelectorFromString(@"messageViewModelAtIndexPath:");
    if (!path || !DyyinSignature([list class],sel,"@",3)) return nil;
    return ((id (*)(id,SEL,id))objc_msgSend)(list,sel,path);
}
static CGFloat DyyinLaneHeight(void) { return ceil(DyyinTimeFont().lineHeight)+10; }

static BOOL DyyinClockWideMessage(id model,id message,CGFloat tableWidth) {
    id presentation=DyyinRead(model,@"message") ?: DyyinRead(DyyinRead(model,@"componentContext"),@"message") ?: message;
    id value=DyyinRead(presentation,@"messageSize");
    if (![value isKindOfClass:NSValue.class] || strcmp([value objCType],@encode(CGSize))!=0 || !isfinite(tableWidth) || tableWidth<=0) return NO;
    CGSize size=CGSizeZero; [value getValue:&size];
    if (!isfinite(size.width) || size.width<=0) return NO;
    NSTimeInterval timestamp=DyyinTimestampForMessage(message);
    if (!timestamp) timestamp=DyyinTimestampForMessage(model);
    if (!timestamp) return NO;
    NSString *text=DyyinFormatMessageTime(timestamp);
    CGFloat clockWidth=MIN(200,ceil([text sizeWithAttributes:@{NSFontAttributeName:DyyinTimeFont()}].width)+10);
    CGFloat gutter=MIN(52,tableWidth*.13);
    return size.width+gutter+clockWidth+9>tableWidth;
}
static CGFloat (*DyyinOriginalRowHeight)(id,SEL,UITableView *,NSIndexPath *);
static CGFloat DyyinChatRowHeight(UIViewController *controller,SEL cmd,UITableView *table,NSIndexPath *path) {
    CGFloat native=DyyinOriginalRowHeight(controller,cmd,table,path);
    if (!DyyinBool(@"time.enabled") || !isfinite(native) || native<=0) return native;
    id model=DyyinListModelAtPath(controller,path);
    id message=DyyinMessageForViewModel(model);
    if (!model || (!message && !DyyinTimestampForMessage(model))) return native;
    DyyinClockMetricV103 *metric=DyyinMetricForModel(model,YES);
    if (metric.excludedBinding==(message ?: model) || !DyyinClockAllowsRow(model,message,nil)) {
        metric.lane=0;
        metric.needsSideFallback=NO;
        return native;
    }
    NSString *key=objc_getAssociatedObject(table,&DyyinClockDesiredKey);
    if (fabs(metric.width-table.bounds.size.width)>.5 || !(metric.layoutKey==key || [metric.layoutKey isEqual:key])) metric.needsSideFallback=NO;
    metric.layoutKey=key;
    metric.width=table.bounds.size.width; metric.nativeHeight=native;
    metric.lane=DyyinPreferredPosition(@"time.position")!=DyyinLayoutRight || metric.needsSideFallback || DyyinClockWideMessage(model,message,table.bounds.size.width) ? DyyinLaneHeight() : 0;
    return native+metric.lane;
}

static void DyyinRemeasureClockRows(UIViewController *controller) {
    UITableView *list=DyyinRead(controller,@"tableView");
    if (![list isKindOfClass:UITableView.class] || !list.window || objc_getAssociatedObject(list,&DyyinClockHeightPendingKey)) return;
    objc_setAssociatedObject(list,&DyyinClockHeightPendingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *owner=controller; __weak UITableView *target=list;
    dispatch_async(dispatch_get_main_queue(),^{
        UITableView *table=target; if (!table) return;
        UIViewController *vc=owner;
        if (table.window && vc && DyyinRead(vc,@"tableView")==table && table.hasUncommittedUpdates) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                if (!target) return;
                objc_setAssociatedObject(target,&DyyinClockHeightPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (DyyinRead(owner,@"tableView")==target) DyyinRemeasureClockRows(owner);
            }); return;
        }
        objc_setAssociatedObject(table,&DyyinClockHeightPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!table.window || !vc || DyyinRead(vc,@"tableView")!=table) return;
        NSString *layoutKey=objc_getAssociatedObject(table,&DyyinClockDesiredKey);
        NSIndexPath *anchor=table.indexPathsForVisibleRows.firstObject;
        CGFloat dy=anchor ? table.contentOffset.y-CGRectGetMinY([table rectForRowAtIndexPath:anchor]) : 0;
        [UIView performWithoutAnimation:^{
            [table beginUpdates]; [table endUpdates]; [table layoutIfNeeded];
            objc_setAssociatedObject(table,&DyyinClockAppliedKey,layoutKey,OBJC_ASSOCIATION_COPY_NONATOMIC);
            if (!table.isDragging && !table.isDecelerating && anchor && anchor.section<table.numberOfSections && anchor.row<[table numberOfRowsInSection:anchor.section]) {
                CGFloat low=-table.adjustedContentInset.top, high=MAX(low,table.contentSize.height-table.bounds.size.height+table.adjustedContentInset.bottom);
                CGPoint offset=table.contentOffset; offset.y=MIN(high,MAX(low,CGRectGetMinY([table rectForRowAtIndexPath:anchor])+dy)); table.contentOffset=offset;
            }
            for (UITableViewCell *row in table.visibleCells) DyyinQueueCellUpdate(row);
        }];
    });
}
static void DyyinRestoreClockInset(UITableViewCell *cell,DyyinCellDecorationStateV103 *state) {
    if (!state.hasClockInset) return;
    if (CGRectEqualToRect(cell.contentView.frame,state.insetContentFrame)) cell.contentView.frame=state.unmodifiedContentFrame;
    state.hasClockInset=NO;
}
static BOOL DyyinSetClockInset(UITableViewCell *cell,DyyinCellDecorationStateV103 *state,DyyinClockMetricV103 *metric,BOOL show,BOOL above) {
    CGFloat lane=metric.lane;
    if (!show || !isfinite(lane+metric.nativeHeight+cell.bounds.size.height) || lane<=0 || metric.nativeHeight<=0 || fabs(cell.bounds.size.height-metric.nativeHeight-lane)>1.5) { DyyinRestoreClockInset(cell,state); return NO; }
    CGRect actual=cell.contentView.frame;
    if (!state.hasClockInset || !CGRectEqualToRect(actual,state.insetContentFrame)) state.unmodifiedContentFrame=actual;
    CGRect target=state.unmodifiedContentFrame; target.size.height=MIN(target.size.height,MAX(1,metric.nativeHeight-(CGRectGetMinY(target)-CGRectGetMinY(cell.bounds))));
    if (above) target.origin.y+=lane;
    state.insetContentFrame=target; state.hasClockInset=YES;
    if (!CGRectEqualToRect(actual,target)) { cell.contentView.frame=target; [cell.contentView layoutIfNeeded]; }
    return YES;
}
static id DyyinDisplayedMessageModel(UITableViewCell *cell, UIViewController *controller) {
    UITableView *table=DyyinRead(controller,@"tableView");
    if (![table isKindOfClass:UITableView.class]) return nil;
    NSIndexPath *path=[table indexPathForCell:cell]; if (!path || [table cellForRowAtIndexPath:path]!=cell) return nil;
    return DyyinListModelAtPath(controller,path);
}
static void DyyinResetMessageBinding(DyyinCellDecorationStateV103 *state) {
    if (!state) return;
    DyyinHideCellDecorations(state);
    DyyinClearNativeMediaFallback(state);
    state.message = nil; state.observedMessage = nil;
    state.messageKey = nil; state.conversationID = nil; state.styleKey = nil;
    state.timestamp = 0; state.outgoing = NO; state.directionKnown = NO;
    state.recalled = NO; state.available = NO;
    state.appearanceGeneration = 0; state.geometryGeneration = 0;
    state.timeAnchorView = nil; state.bubbleView = nil; state.messageContentView = nil;
}
static void DyyinUpdateCell(UITableViewCell *cell) {
    DyyinCellDecorationStateV103 *state = DyyinCellState(cell, NO);
    if (!NSThread.isMainThread || !state || state.updating || !state.controller || !cell.window) return;
    state.updating = YES;
    @try {
        if (!DyyinBool(@"time.enabled")) DyyinRestoreClockInset(cell,state);
        if (!DyyinBool(@"time.enabled") && !DyyinBool(@"recall.enabled") && !DyyinBool(@"edit.enabled")) { DyyinHideCellDecorations(state); DyyinClearNativeMediaFallback(state); return; }
        BOOL timeEnabled = DyyinBool(@"time.enabled");
        id timeModel = DyyinViewModelForCell(cell);
        id message = DyyinMessageForCell(cell);
        if (!message && timeEnabled) {
            timeModel = DyyinDisplayedMessageModel(cell, state.controller) ?: timeModel;
            message = DyyinMessageForViewModel(timeModel);
        }
        id binding = message ?: (timeEnabled ? timeModel : nil);
        if (!binding) { DyyinRestoreClockInset(cell,state); DyyinResetMessageBinding(state); return; }
        NSTimeInterval modelTime = message ? 0 : DyyinTimestampForMessage(timeModel);

        NSString *modelAccount = message ? nil : DyyinCurrentAccountID();
        NSNumber *modelDirection = message ? nil : DyyinMessageDirection(timeModel, modelAccount);
        BOOL modelChanged = !message && (state.timestamp != modelTime || state.outgoing != modelDirection.boolValue || state.directionKnown != (modelDirection != nil));
        BOOL bindingChanged = state.message != binding || modelChanged;
        if (bindingChanged) {
            DyyinResetMessageBinding(state);
            state.message = binding;
            // 每次绑定在原生布局栈返回后只解析一次 SDK 元数据。
            // 之后所有几何计算都用这些普通值。
            NSDictionary *record = DyyinRecallRecordForMessage(message);
            NSString *account = record[@"account"] ?: modelAccount ?: DyyinCurrentAccountID();
            state.conversationID = record[@"conversation"] ?: DyyinConversationForMessage(message);
            state.messageKey = record[@"key"] ?: DyyinMessageKey(message, account, state.conversationID);
            state.timestamp = DyyinNormalizedTimestamp([record[@"createdAt"] doubleValue]);
            if (!state.timestamp) state.timestamp = message ? DyyinTimestampForMessage(message) : modelTime;
            NSNumber *direction = nil;
            if ([record[@"sender"] length] && account.length) direction = @([record[@"sender"] isEqualToString:account]);
            if (!direction) direction = message ? (DyyinMessageDirection(message, account) ?: DyyinMessageDirection(timeModel, account)) : modelDirection;
            state.directionKnown = direction != nil;
            state.outgoing = direction.boolValue;
        }
        if (!DyyinBool(@"recall.enabled") && !DyyinBool(@"edit.enabled")) state.observedMessage = nil;
        else if (message && state.observedMessage != message) {
            state.observedMessage = message;
            DyyinObserveMessage(message);
            DyyinObserveMessageContext(DyyinViewModelForCell(cell));
        }
        BOOL recallEnabled = message && DyyinRecallEnabledForMessage(message);
        if (state.appearanceGeneration != DyyinDecorationGeneration || bindingChanged) {
            state.appearanceGeneration = DyyinDecorationGeneration;
            NSDictionary *record = DyyinRecallRecordForMessage(message);
            NSTimeInterval updated = DyyinNormalizedTimestamp([record[@"createdAt"] doubleValue]);
            if (updated) state.timestamp = updated;
            if ([record[@"conversation"] length]) state.conversationID = record[@"conversation"];
            if ([record[@"key"] length]) state.messageKey = record[@"key"];
            if ([record[@"account"] length] && [record[@"sender"] length]) {
                state.directionKnown = YES;
                state.outgoing = [record[@"account"] isEqualToString:record[@"sender"]];
            }
            state.recalled = recallEnabled && !state.outgoing && DyyinMessageWasRecalled(message);
            state.available = state.recalled && [record[@"available"] boolValue];
        }
        BOOL recalled = recallEnabled && state.recalled;
        BOOL plainSkinEnabled = recalled && DyyinBool(@"recall.plainBubbleOnSkin") && DyyinMessageAllowsBubbleTint(cell);
        if (state.plainBubbleActive && (!plainSkinEnabled || state.plainBubbleGeneration != DyyinDecorationGeneration)) { DyyinRestoreTint(state); DyyinRestorePlainBubble(state); state.geometryGeneration=0; }
        if (recalled && state.available && DyyinRestoreRecallPresentation(DyyinViewModelForCell(cell), message)) {
            state.geometryGeneration = 0; DyyinQueueNativeTableRefresh(state.controller); return;
        }
        DyyinRepairNativeMedia(cell, state, recalled ? DyyinRecallRecordForMessage(message) : nil);
        if (timeEnabled && message && !state.timestamp) {
            state.timestamp = DyyinTimestampForMessage(message);
            if (!state.timestamp) state.timestamp = DyyinTimestampForMessage(timeModel);
        }
        id heightModel=timeEnabled ? (DyyinDisplayedMessageModel(cell,state.controller) ?: timeModel) : nil;
        BOOL showTime = timeEnabled && state.timestamp > 0 && DyyinClockAllowsRow(timeModel,message,cell) &&
            (heightModel==timeModel || DyyinClockAllowsRow(heightModel,DyyinMessageForViewModel(heightModel),nil));
        BOOL showRecall = recalled && DyyinBool(@"recall.badge");
        NSDictionary *editRecord = DyyinEditRecordForMessage(message);
        BOOL showEdit = !state.outgoing && DyyinBool(@"edit.badge") && editRecord != nil;
        NSString *tintKey = recalled && DyyinBool(@"recall.tintBubble") ? @"recall.bubbleColor" :
            (!state.outgoing && editRecord && DyyinBool(@"edit.tintBubble") ? @"edit.bubbleColor" : nil);
        DyyinClockMetricV103 *metric=DyyinMetricForModel(heightModel,showTime);
        if (!showTime) {
            DyyinRestoreClockInset(cell,state);
            if (metric.lane>0) {
                metric.excludedBinding=DyyinMessageForViewModel(heightModel) ?: heightModel;
                metric.lane=0;
                DyyinRemeasureClockRows(state.controller);
            }
        } else if (metric.excludedBinding) {
            metric.excludedBinding=nil;
            DyyinRemeasureClockRows(state.controller);
        }
        if (!showTime && !showRecall && !showEdit && !tintKey && !plainSkinEnabled) { DyyinHideCellDecorations(state); return; }
        if ([DyyinRead(cell, @"isMultiselect") boolValue] || [DyyinRead(state.controller, @"isMultiselect") boolValue]) { DyyinHideCellDecorations(state); if (!showTime) return;
            showRecall=NO; showEdit=NO; tintKey=nil; plainSkinEnabled=NO;
        }
        if (plainSkinEnabled && !state.plainBubbleActive) {
            UIUserInterfaceStyle skinStyle=DyyinChatStyle(cell);
            state.plainBubbleActive=DyyinApplyPlainBubbleSkin(state,cell,state.outgoing,[UITraitCollection traitCollectionWithUserInterfaceStyle:skinStyle]);
            if (state.plainBubbleActive) state.geometryGeneration=0;
        }
        DyyinLayoutPosition requested=DyyinPreferredPosition(@"time.position");
        BOOL hasLane=DyyinSetClockInset(cell,state,metric,showTime,requested==DyyinLayoutAbove);
        UIView *content = state.messageContentView;
        UIView *bubble = state.bubbleView;
        if (state.geometryGeneration != DyyinDecorationGeneration || !DyyinCanBeBubble(bubble, cell) || (content && !DyyinCanBeBubble(content, cell))) {
            content = nil; bubble = DyyinFindBubble(cell, &content);
            state.bubbleView = bubble; state.messageContentView = content; state.geometryGeneration = DyyinDecorationGeneration;
        }
        CGRect bubbleRect = DyyinBubbleRect(cell, bubble, content);
        CGRect layoutBounds=CGRectIntersection(cell.bounds,[cell.contentView convertRect:cell.contentView.bounds toView:cell]);
        UIView *safeWindow=cell.window; CGRect visible=[safeWindow convertRect:safeWindow.safeAreaLayoutGuide.layoutFrame toView:cell];

        layoutBounds=CGRectIntersection(layoutBounds,CGRectMake(visible.origin.x,layoutBounds.origin.y,visible.size.width,layoutBounds.size.height));
        if (!DyyinValidRect(layoutBounds)) { DyyinHideCellDecorations(state); return; }
        UIView *primary=state.timeAnchorView;
        if (showTime && !DyyinDisplayedInCell(primary,cell)) {
            NSInteger score=0; NSUInteger budget=185; UIView *found=nil;
            DyyinTimeAnchorInTree(cell.contentView,cell,state,0,&budget,&score,&found); state.timeAnchorView=primary=found;
        }
        CGRect timeRect=CGRectNull;
        if (primary) { CGRect paint=DyyinVisibleObstacleBounds(primary); if (DyyinValidRect(paint)) timeRect=CGRectIntersection(layoutBounds,[primary convertRect:paint toView:cell]); }
        if (!DyyinValidRect(timeRect)) timeRect=CGRectIntersection(layoutBounds,bubbleRect);
        BOOL timeOutgoing=state.outgoing;
        if (showTime && !state.directionKnown && DyyinValidRect(timeRect)) {

            CGFloat right=CGRectGetMaxX(layoutBounds)-CGRectGetMaxX(timeRect),left=CGRectGetMinX(timeRect)-CGRectGetMinX(layoutBounds);
            if (right>=0 && right<65 && left>right+24) timeOutgoing=YES;
        }
        if (showTime && !DyyinValidRect(timeRect)) {
            CGFloat w=MAX(10,layoutBounds.size.width*.35),h=MIN(38,layoutBounds.size.height);
            CGFloat gutter=MIN(52,layoutBounds.size.width*.13);
            timeRect=CGRectMake(timeOutgoing ? CGRectGetMaxX(layoutBounds)-gutter-w : CGRectGetMinX(layoutBounds)+gutter,CGRectGetMidY(layoutBounds)-h/2,w,h);
        }
        if (!DyyinValidRect(bubbleRect) || !CGRectIntersectsRect(cell.bounds, bubbleRect)) {
            bubbleRect=showTime ? timeRect : CGRectInset(layoutBounds,8,3);
        }
        UIUserInterfaceStyle style = DyyinChatStyle(cell);
        UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:style];
        DyyinApplyTint(state, bubble, DyyinMessageAllowsBubbleTint(cell) ? tintKey : nil, traits);
        if (!showTime && !showRecall && !showEdit) { state.timeLabel.hidden = YES; state.recallBadge.hidden = YES; state.editBadge.hidden = YES; return; }
        if (!state.timeLabel) {
            state.timeLabel = [UILabel new]; state.timeLabel.userInteractionEnabled = NO; state.timeLabel.isAccessibilityElement = YES;
            state.timeLabel.accessibilityIdentifier = @"dyyin.MessageTime";
            [cell.contentView addSubview:state.timeLabel];
        }
        if (!state.recallBadge) { state.recallBadge = [DyyinRecallBadgeV103 new]; state.recallBadge.accessibilityIdentifier = @"dyyin.RecallBadge"; [cell.contentView addSubview:state.recallBadge]; }
        UIView *clockParent=hasLane ? cell : cell.contentView;
        if (state.timeLabel.superview!=clockParent) [clockParent addSubview:state.timeLabel];
        if (state.recallBadge.superview != cell.contentView) [cell.contentView addSubview:state.recallBadge];
        if (state.timeLabel.overrideUserInterfaceStyle != style) state.timeLabel.overrideUserInterfaceStyle = style;
        if (state.recallBadge.overrideUserInterfaceStyle != style) state.recallBadge.overrideUserInterfaceStyle = style;
        NSString *time = showTime ? DyyinFormatMessageTime(state.timestamp) : @"";
        NSString *styleKey = [NSString stringWithFormat:@"%lu|%ld|%d|%@", (unsigned long)DyyinDecorationGeneration, (long)style, state.available, time];
        if (![state.styleKey isEqualToString:styleKey]) {
            state.styleKey = styleKey; DyyinConfigureTime(state.timeLabel, time); DyyinConfigureRecall(state.recallBadge, state.available);
        }
        if (!state.editBadge && showEdit) { state.editBadge = [DyyinEditBadgeV103 new]; state.editBadge.accessibilityIdentifier = @"dyyin.EditHistoryBadge"; [cell.contentView addSubview:state.editBadge]; }
        state.editBadge.hidden = !showEdit; state.editBadge.record = editRecord; state.editBadge.source = state.controller;
        state.editBadge.overrideUserInterfaceStyle = style;
        if (showEdit) DyyinConfigureEdit(state.editBadge, [editRecord[@"changes"] unsignedIntegerValue]);
        state.recallBadge.source = state.controller; state.recallBadge.conversationID = state.conversationID;
        CGFloat timeWidth = MIN(200, ceil([time sizeWithAttributes:@{NSFontAttributeName:state.timeLabel.font}].width) + 10);
        CGFloat recallWidth = MIN(156, ceil([state.recallBadge.currentTitle sizeWithAttributes:@{NSFontAttributeName:state.recallBadge.titleLabel.font}].width) + 12);
        DyyinLayoutItem timeItem = {timeWidth, ceil(state.timeLabel.font.lineHeight) + 4, showTime, DyyinPreferredPosition(@"time.position")};
        CGFloat recallHeight = ceil(state.recallBadge.titleLabel.font.lineHeight) + 4;
        CGFloat editWidth = showEdit ? MIN(160, ceil([state.editBadge.currentTitle sizeWithAttributes:@{NSFontAttributeName:state.editBadge.titleLabel.font}].width) + 12) : 0;
        CGFloat editHeight = showEdit ? ceil(state.editBadge.titleLabel.font.lineHeight) + 4 : 0;
        DyyinLayoutItem recallItem = {recallWidth, recallHeight, showRecall, DyyinPreferredPosition(@"recall.position")};
        DyyinLayoutItem editItem = {editWidth, editHeight, showEdit, DyyinPreferredPosition(@"edit.position")};
        CGFloat available = CGRectGetMaxX(layoutBounds) - CGRectGetMaxX(bubbleRect) - 9;
        if (available >= 40) {
            if (recallItem.position == DyyinLayoutRight) recallItem.width = MIN(recallItem.width, available);
            if (editItem.position == DyyinLayoutRight) editItem.width = MIN(editItem.width, available);
        }
        BOOL compact = showTime && (showRecall || showEdit) && timeItem.height + MAX(recallHeight, editHeight) + 2 > layoutBounds.size.height - 4;
        if (compact) { timeItem.height -= 2; recallItem.height -= 2; editItem.height -= 2; }
        UIEdgeInsets badgeInsets = UIEdgeInsetsMake(compact ? 1 : 2, 6, compact ? 1 : 2, 6);
        state.recallBadge.contentEdgeInsets = badgeInsets; state.editBadge.contentEdgeInsets = badgeInsets;
        DyyinLayoutRect obstacles[128]; size_t count = 0; NSUInteger budget = 240;
        DyyinCollectObstacles(cell,cell,showTime && primary ? primary : bubble,content,state,0,&budget,obstacles,&count);
        DyyinDecorationLayoutResult layout = DyyinChatLayout(DyyinLayoutRectFromCGRect(layoutBounds), DyyinLayoutRectFromCGRect(bubbleRect), DyyinLayoutRectFromCGRect(showTime ? timeRect : bubbleRect), timeItem, recallItem, editItem, timeOutgoing, obstacles, count);
        BOOL side=requested==DyyinLayoutRight;
        BOOL correctSide=timeOutgoing ? CGRectGetMaxX(DyyinCGRectFromLayoutRect(layout.frames[0]))<=CGRectGetMinX(timeRect) : layout.frames[0].x>=CGRectGetMaxX(timeRect);
        BOOL cleanSide=side && layout.visible[0] && correctSide && DyyinLayoutFits(layout.frames[0],DyyinLayoutRectFromCGRect(layoutBounds),obstacles,count);
        if (showTime && metric && !hasLane && metric.nativeHeight>0 && side && !cleanSide && !metric.needsSideFallback) {
            metric.needsSideFallback=YES; DyyinRemeasureClockRows(state.controller);
        }
        if (hasLane && !cleanSide) {
            DyyinLayoutRect row=DyyinLayoutRectFromCGRect(CGRectMake(CGRectGetMinX(layoutBounds),CGRectGetMinY(cell.bounds),layoutBounds.size.width,cell.bounds.size.height));
            DyyinLayoutRect band;
            if (DyyinClockLane(row,DyyinLayoutRectFromCGRect(layoutBounds),DyyinLayoutRectFromCGRect(timeRect),timeItem,requested==DyyinLayoutAbove,timeOutgoing,&band)) {
                DyyinLayoutItem noTime={0};
                layout=DyyinComputeDecorationLayout(DyyinLayoutRectFromCGRect(layoutBounds),DyyinLayoutRectFromCGRect(bubbleRect),noTime,recallItem,editItem,timeOutgoing,obstacles,count);
                layout.frames[0]=band; layout.visible[0]=1;
            }
        }
        UIView *views[3] = {state.timeLabel, state.recallBadge, state.editBadge};
        for (NSUInteger i = 0; i < 3; i++) {
            views[i].hidden = !layout.visible[i];
            if (layout.visible[i]) {
                UIView *parent=views[i].superview;
                views[i].frame=[cell convertRect:DyyinCGRectFromLayoutRect(layout.frames[i]) toView:parent];
                [parent bringSubviewToFront:views[i]];
            }
        }
    } @finally { state.updating = NO; }
}
static void DyyinQueueCellUpdate(UITableViewCell *cell) {
    DyyinCellDecorationStateV103 *state = DyyinCellState(cell, NO);
    if (!state || state.queued || state.updating) return;
    state.queued = YES;
    __weak UITableViewCell *weakCell = cell;
    dispatch_async(dispatch_get_main_queue(), ^{
        UITableViewCell *strongCell = weakCell;
        if (!strongCell) return;
        DyyinCellState(strongCell, NO).queued = NO;
        DyyinUpdateCell(strongCell);
    });
}
@interface DyyinMessageUICoordinatorV103 : NSObject
@property(nonatomic, strong) NSHashTable<UIViewController *> *controllers;
@property(nonatomic) BOOL scheduled;
@property(nonatomic) BOOL invalidationPending;
+ (instancetype)shared;
- (void)scheduleInvalidation:(BOOL)invalidate;
@end
@implementation DyyinMessageUICoordinatorV103
+ (instancetype)shared {
    static DyyinMessageUICoordinatorV103 *coordinator; static dispatch_once_t once;
    dispatch_once(&once, ^{
        coordinator = [self new]; coordinator.controllers = [NSHashTable weakObjectsHashTable];
        for (NSNotificationName name in @[DyyinPreferencesChangedNotification, DyyinRecallChangedNotification, DyyinEditHistoryChangedNotification, UIContentSizeCategoryDidChangeNotification,
            UIApplicationSignificantTimeChangeNotification, NSSystemTimeZoneDidChangeNotification, NSCurrentLocaleDidChangeNotification, UIApplicationDidBecomeActiveNotification])
            [NSNotificationCenter.defaultCenter addObserver:coordinator selector:@selector(changed:) name:name object:nil];
    });
    return coordinator;
}
- (void)changed:(NSNotification *)notification { [self scheduleInvalidation:YES]; }
- (void)scheduleInvalidation:(BOOL)invalidate {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self scheduleInvalidation:invalidate]; }); return; }
    self.invalidationPending |= invalidate;
    if (self.scheduled) return;
    self.scheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.scheduled = NO;
        if (self.invalidationPending) { DyyinDecorationGeneration++; self.invalidationPending = NO; }
        BOOL enabled=DyyinBool(@"time.enabled");
        NSString *clockKey=enabled ? [NSString stringWithFormat:@"%@|%.2f|%@|%d",DyyinString(@"time.position"),DyyinTimeFont().lineHeight,DyyinString(@"time.format"),DyyinBool(@"time.smartDate")] : @"off";
        for (UIViewController *controller in self.controllers) {
            if (!controller.isViewLoaded || !controller.view.window) continue;
            UITableView *table = DyyinRead(controller, @"tableView");
            if (![table isKindOfClass:UITableView.class]) continue;
            if (DyyinClockTableNeedsLayout(table,clockKey,enabled)) DyyinRemeasureClockRows(controller);
            for (UITableViewCell *cell in table.visibleCells) {
                DyyinCellState(cell, YES).controller = controller;
                DyyinQueueCellUpdate(cell);
            }
            NSMutableIndexSet *sections = [NSMutableIndexSet indexSet];
            for (NSIndexPath *path in table.indexPathsForVisibleRows) [sections addIndex:path.section];
            [sections enumerateIndexesUsingBlock:^(NSUInteger section, BOOL *stop) { DyyinUpdateOfficialHeader([table headerViewForSection:section]); }];
        }
    });
}
@end
static void DyyinQueueNativeTableRefresh(UIViewController *controller) {
    if (!controller) return;
    static NSHashTable *pending; static BOOL scheduled;
    if (!pending) pending = [NSHashTable weakObjectsHashTable]; [pending addObject:controller];
    if (scheduled) return; scheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSArray *controllers = pending.allObjects; [pending removeAllObjects]; scheduled = NO;
        for (UIViewController *active in controllers) {
            if (!active.isViewLoaded || !active.view.window) continue;
            UITableView *table = DyyinRead(active, @"tableView"); if (![table isKindOfClass:UITableView.class]) continue;
            NSIndexPath *anchor = table.indexPathsForVisibleRows.firstObject; CGFloat anchorDelta = anchor ? table.contentOffset.y - CGRectGetMinY([table rectForRowAtIndexPath:anchor]) : 0;
            CGPoint previousOffset = table.contentOffset;
            SEL selector = NSSelectorFromString(@"updateAllCellHeight:"); Method method = class_getInstanceMethod(active.class, selector);
            char returned[8] = {0}, argument[8] = {0};
            if (method) { method_getReturnType(method, returned, sizeof(returned)); method_getArgumentType(method, 2, argument, sizeof(argument)); }
            BOOL canUpdateHeight = method && method_getNumberOfArguments(method) == 3 && returned[0] == 'v' && strchr("Bc", argument[0]);
            [UIView performWithoutAnimation:^{
                if (canUpdateHeight) ((void (*)(id, SEL, BOOL))objc_msgSend)(active, selector, NO);
                [table reloadData];
                [table layoutIfNeeded];
                CGPoint offset = previousOffset;
                if (anchor && anchor.section < [table numberOfSections] && anchor.row < [table numberOfRowsInSection:anchor.section]) offset.y = CGRectGetMinY([table rectForRowAtIndexPath:anchor]) + anchorDelta;
                CGFloat minimum = -table.adjustedContentInset.top, maximum = MAX(minimum, table.contentSize.height - table.bounds.size.height + table.adjustedContentInset.bottom);
                offset.y = MIN(maximum, MAX(minimum, offset.y)); [table setContentOffset:offset animated:NO];
            }];
        }
        [[DyyinMessageUICoordinatorV103 shared] scheduleInvalidation:YES];
    });
}
void DyyinRefreshMessageDecorations(void) { [[DyyinMessageUICoordinatorV103 shared] scheduleInvalidation:YES]; }
static void (*DyyinOriginalWillDisplay)(id, SEL, id, id, id);
static void DyyinWillDisplay(id controller, SEL selector, UITableView *table, UITableViewCell *cell, NSIndexPath *path) {
    DyyinOriginalWillDisplay(controller, selector, table, cell, path);
    if (![cell isKindOfClass:UITableViewCell.class]) return;
    [[DyyinMessageUICoordinatorV103 shared].controllers addObject:controller];
    DyyinCellDecorationStateV103 *state = DyyinCellState(cell, YES);
    DyyinRestoreClockInset(cell,state);
    if (state.message || state.timestamp) DyyinResetMessageBinding(state);
    state.controller = controller;
    DyyinQueueCellUpdate(cell);
}
static void DyyinInstallLifecycleHook(NSString *name) {
    NSString *key = [@"lifecycle:" stringByAppendingString:name];
    if ([DyyinInstalledUIHooks containsObject:key]) return;
    Class cls = NSClassFromString(@"AWEIMMessageListViewController"); SEL selector = NSSelectorFromString(name);
    if (!DyyinSignature(cls, selector, "v", 2)) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(UIViewController *controller) {
        ((void (*)(id, SEL))original)(controller, selector);
        [[DyyinMessageUICoordinatorV103 shared].controllers addObject:controller];
        [[DyyinMessageUICoordinatorV103 shared] scheduleInvalidation:NO];
    });
    BOOL installed = DyyinHook(cls, selector, replacement, &original);
    if (installed) [DyyinInstalledUIHooks addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook([@"消息列表 / " stringByAppendingString:name], installed);
}
static void DyyinInstallAppearanceHook(void) {
    NSString *key = @"lifecycle:viewDidAppear:";
    if ([DyyinInstalledUIHooks containsObject:key]) return;
    Class cls = NSClassFromString(@"AWEIMMessageListViewController"); SEL selector = @selector(viewDidAppear:);
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 3) return;
    char result[16] = {0}, argument[16] = {0}; method_getReturnType(method, result, 16); method_getArgumentType(method, 2, argument, 16);
    if (result[0] != 'v' || (argument[0] != 'B' && argument[0] != 'c')) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(UIViewController *controller, BOOL animated) {
        ((void (*)(id, SEL, BOOL))original)(controller, selector, animated);
        [[DyyinMessageUICoordinatorV103 shared].controllers addObject:controller];
        [[DyyinMessageUICoordinatorV103 shared] scheduleInvalidation:YES];
    });
    if (DyyinHook(cls, selector, replacement, &original)) [DyyinInstalledUIHooks addObject:key]; else imp_removeBlock(replacement);
}
static void DyyinInstallCellHooks(NSString *name) {
    Class cls = NSClassFromString(name);
    if (!cls || ![cls isSubclassOfClass:UITableViewCell.class]) return;
    NSString *layoutKey = [name stringByAppendingString:@":layoutSubviews"]; SEL layout = @selector(layoutSubviews);
    if (![DyyinInstalledUIHooks containsObject:layoutKey] && DyyinSignature(cls, layout, "v", 2)) {
        __block IMP original = NULL;
        IMP replacement = imp_implementationWithBlock(^(UITableViewCell *cell) {
            DyyinCellDecorationStateV103 *state = DyyinCellState(cell, NO);
            if (state) state.layoutDepth++;
            @try { ((void (*)(id, SEL))original)(cell, layout); }
            @finally { if (state && state.layoutDepth) state.layoutDepth--; }
            if (state && !state.layoutDepth) DyyinQueueCellUpdate(cell);
        });
        BOOL installed = DyyinHook(cls, layout, replacement, &original);
        if (installed) [DyyinInstalledUIHooks addObject:layoutKey]; else imp_removeBlock(replacement);
        DyyinRecordHook([name stringByAppendingString:@" / 异步标签布局"], installed);
    }
    NSString *reuseKey = [name stringByAppendingString:@":prepareForReuse"]; SEL reuse = @selector(prepareForReuse);
    if (![DyyinInstalledUIHooks containsObject:reuseKey] && DyyinSignature(cls, reuse, "v", 2)) {
        __block IMP original = NULL;
        IMP replacement = imp_implementationWithBlock(^(UITableViewCell *cell) {
            DyyinRestoreClockInset(cell,DyyinCellState(cell,NO));
            DyyinArchiveCellWillReuse(cell);
            DyyinCellDecorationStateV103 *state = DyyinCellState(cell, NO);
            DyyinResetMessageBinding(state);
            state.controller = nil;
            ((void (*)(id, SEL))original)(cell, reuse);
        });
        if (DyyinHook(cls, reuse, replacement, &original)) [DyyinInstalledUIHooks addObject:reuseKey]; else imp_removeBlock(replacement);
    }
}
static void DyyinRestoreOfficialHeader(id header) {
    NSArray *saved = objc_getAssociatedObject(header, &kDyyinHeaderStateKey);
    if (saved.count != 4) return;
    if ([saved[0] isKindOfClass:UIView.class] && [saved[0] isHidden]) [saved[0] setHidden:[saved[1] boolValue]];
    if ([saved[2] isKindOfClass:UIView.class] && [saved[2] isHidden]) [saved[2] setHidden:[saved[3] boolValue]];
    objc_setAssociatedObject(header, &kDyyinHeaderStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void DyyinUpdateOfficialHeader(id header) {
    if (!header) return;
    if (!DyyinBool(@"time.enabled") || !DyyinBool(@"time.hideOfficial")) { DyyinRestoreOfficialHeader(header); return; }
    UIView *label = DyyinRead(header, @"timeLabel"), *background = DyyinRead(header, @"timeLabelBgView");
    if (![label isKindOfClass:UIView.class] || ![background isKindOfClass:UIView.class]) return;
    NSArray *saved = objc_getAssociatedObject(header, &kDyyinHeaderStateKey);
    if (saved.count != 4 || saved[0] != label || saved[2] != background) {
        DyyinRestoreOfficialHeader(header);
        objc_setAssociatedObject(header, &kDyyinHeaderStateKey, @[label, @(label.hidden), background, @(background.hidden)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!label.hidden) label.hidden = YES;
    if (!background.hidden) background.hidden = YES;
}
static void DyyinInstallOfficialHeaderHook(void) {
    NSString *key = @"header:configWithText:chatHasBackground:";
    if ([DyyinInstalledUIHooks containsObject:key]) return;
    Class cls = NSClassFromString(@"AWEIMMessageBaseHeaderView"); SEL selector = NSSelectorFromString(@"configWithText:chatHasBackground:");
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 4) return;
    char result[16] = {0}, first[16] = {0}, last[16] = {0};
    method_getReturnType(method, result, 16); method_getArgumentType(method, 2, first, 16); method_getArgumentType(method, 3, last, 16);
    if (result[0] != 'v' || first[0] != '@' || (last[0] != 'B' && last[0] != 'c')) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id header, id text, BOOL background) {
        DyyinRestoreOfficialHeader(header);
        ((void (*)(id, SEL, id, BOOL))original)(header, selector, text, background);
        DyyinUpdateOfficialHeader(header);
    });
    BOOL installed = DyyinHook(cls, selector, replacement, &original);
    if (installed) [DyyinInstalledUIHooks addObject:key]; else imp_removeBlock(replacement);
    DyyinRecordHook(@"消息 / 原生时间配置", installed);
}
void DyyinInstallMessageUIHooks(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallMessageUIHooks(); }); return; }
    if (!DyyinInstalledUIHooks) DyyinInstalledUIHooks = [NSMutableSet set];
    [DyyinMessageUICoordinatorV103 shared];
    Class cls = NSClassFromString(@"AWEIMMessageListViewController");
    if (!DyyinOriginalRowHeight) {
        SEL height=@selector(tableView:heightForRowAtIndexPath:);
        if (DyyinSignature(cls,height,@encode(CGFloat),4)) DyyinHook(cls,height,(IMP)DyyinChatRowHeight,(IMP *)&DyyinOriginalRowHeight);
    }
    if (!DyyinOriginalWillDisplay) {
        SEL selector = NSSelectorFromString(@"tableView:willDisplayCell:forRowAtIndexPath:");
        BOOL installed = DyyinSignature(cls, selector, "v", 5) && DyyinHook(cls, selector, (IMP)DyyinWillDisplay, (IMP *)&DyyinOriginalWillDisplay);
        DyyinRecordHook(@"消息 / 绑定消息装饰", installed);
    }
    DyyinInstallLifecycleHook(@"viewDidLoad"); DyyinInstallLifecycleHook(@"vm_afterReloadData"); DyyinInstallLifecycleHook(@"vm_afterUpdateData"); DyyinInstallAppearanceHook();
    for (NSString *name in @[@"AWEIMReusableCommonCell", @"AWEIMMessageBaseTableViewCell", @"AWEIMUserMessageTableViewCell",
        @"AWEIMCloseFriendInviteMessageTableViewCell", @"AWEIMInviteFriendTableViewCell", @"AWEIMShareH5GoodsMessageTableViewCell", @"AWEIMShareGameMessageTableViewCell",
        @"AWEIMShareLiveMessageTableViewCell", @"AWEIMTextLinkMessageTableViewCell", @"AWEIMThirdPartLinkMessageTableViewCell", @"AWEIMVoipMessageTableViewCell"]) DyyinInstallCellHooks(name);
    DyyinInstallOfficialHeaderHook();

}
@interface DyyinTimePreviewV103 : UIView
@property(nonatomic) BOOL editPreview;
@property(nonatomic, strong) UILabel *caption;
@property(nonatomic, strong) UILabel *bubble;
@property(nonatomic, strong) UIImageView *avatar;
@property(nonatomic, strong) UILabel *hint;
@property(nonatomic, strong) UILabel *timeLabel;
@property(nonatomic, strong) DyyinRecallBadgeV103 *recallBadge;
@end
@implementation DyyinTimePreviewV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.layer.cornerRadius = 18; self.layer.masksToBounds = YES; self.clipsToBounds = YES; self.opaque = YES;
        self.caption = [UILabel new]; self.caption.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium]; self.caption.textColor = UIColor.secondaryLabelColor;
        self.avatar = [UIImageView new]; self.avatar.contentMode = UIViewContentModeScaleAspectFill; self.avatar.image = [UIImage systemImageNamed:@"person.crop.circle.fill"]; self.avatar.layer.cornerRadius = 15; self.avatar.layer.masksToBounds = YES;
        self.bubble = [UILabel new]; self.bubble.text = @"  每一句，都有迹可循。 "; self.bubble.font = [UIFont systemFontOfSize:13]; self.bubble.textColor = UIColor.labelColor; self.bubble.numberOfLines = 2; self.bubble.layer.cornerRadius = 12; self.bubble.layer.masksToBounds = YES;
        self.hint = [UILabel new]; self.hint.font = [UIFont systemFontOfSize:10]; self.hint.textColor = UIColor.tertiaryLabelColor; self.hint.numberOfLines = 2; self.hint.text = nil;
        self.timeLabel = [UILabel new]; self.recallBadge = [DyyinRecallBadgeV103 new]; self.recallBadge.userInteractionEnabled = NO;
        for (UIView *view in @[self.caption, self.avatar, self.bubble, self.hint, self.timeLabel, self.recallBadge]) [self addSubview:view];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:DyyinPreferencesChangedNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:UIContentSizeCategoryDidChangeNotification object:nil];
        [self refresh:nil];
    }
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.window) DyyinLoadCurrentAccountAvatar(self.avatar); }
- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, 194 + MAX(0, DyyinTimeFont().lineHeight - 15)); }
- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(size.width, self.intrinsicContentSize.height); }
- (void)refresh:(NSNotification *)notification {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self refresh:notification]; }); return; }
    UIUserInterfaceStyle style = DyyinInterfaceStyle();
    if (self.overrideUserInterfaceStyle != style) self.overrideUserInterfaceStyle = style;
    self.backgroundColor = DyyinCardBackground();
    self.caption.text = DyyinBool(self.editPreview ? @"edit.enabled" : @"recall.enabled") || DyyinBool(@"time.enabled") ? @"样式预览" : @"样式预览 · 尚未启用";
    self.avatar.tintColor = DyyinAccent(); self.avatar.backgroundColor = [DyyinAccent() colorWithAlphaComponent:.12]; DyyinLoadCurrentAccountAvatar(self.avatar);
    DyyinLayoutPosition pos=DyyinPreferredPosition(@"time.position");
    self.hint.text=pos==DyyinLayoutAbove ? @"消息上方预留时间行" : pos==DyyinLayoutBelow ? @"消息下方预留时间行" : @"收右发左，长消息空间不足时下移一行";
    BOOL recallPlain=DyyinBool(@"recall.plainBubbleOnSkin");
    BOOL recallTint=DyyinBool(@"recall.tintBubble");
    if (self.editPreview) self.bubble.backgroundColor=DyyinBool(@"edit.tintBubble") ? DyyinTintColor(@"edit.bubbleColor") : [DyyinAccent() colorWithAlphaComponent:.11];
    else if (recallTint) self.bubble.backgroundColor=DyyinTintColor(@"recall.bubbleColor");
    else if (recallPlain) self.bubble.backgroundColor=self.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark ? [UIColor colorWithRed:.22 green:.22 blue:.23 alpha:1] : [UIColor colorWithRed:.93 green:.93 blue:.94 alpha:1];
    else self.bubble.backgroundColor=[DyyinAccent() colorWithAlphaComponent:.11];
    DyyinConfigureTime(self.timeLabel, DyyinFormatMessageTime(NSDate.date.timeIntervalSince1970));
    if (self.editPreview) DyyinConfigureEdit(self.recallBadge, 1); else DyyinConfigureRecall(self.recallBadge, YES);
    [self invalidateIntrinsicContentSize]; [self setNeedsLayout];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previous]) {
        DyyinConfigureTime(self.timeLabel, self.timeLabel.text); if (self.editPreview) DyyinConfigureEdit(self.recallBadge, 1); else DyyinConfigureRecall(self.recallBadge, YES);
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    self.caption.frame = CGRectMake(16, 15, MAX(0,width-32), 20);
    self.hint.frame = CGRectMake(16, self.bounds.size.height-31, MAX(0,width-32), 25);
    CGRect bubble = CGRectMake(52, 75, MAX(80,MIN(160,width-142)), 42);
    self.avatar.frame = CGRectMake(14, bubble.origin.y+2, 30, 30); self.bubble.frame = bubble;
    DyyinLayoutRect obstacle = DyyinLayoutRectFromCGRect(self.avatar.frame);
    DyyinLayoutItem time = {MIN(200, ceil([self.timeLabel.text sizeWithAttributes:@{NSFontAttributeName:self.timeLabel.font}].width)+10), ceil(self.timeLabel.font.lineHeight)+4, 1, DyyinPreferredPosition(@"time.position")};
    DyyinLayoutItem recall = {MIN(156, ceil([self.recallBadge.currentTitle sizeWithAttributes:@{NSFontAttributeName:self.recallBadge.titleLabel.font}].width)+12), ceil(self.recallBadge.titleLabel.font.lineHeight)+4, 1, DyyinPreferredPosition(self.editPreview ? @"edit.position" : @"recall.position")};
    DyyinLayoutRect bounds = {0, 36, width, MAX(0,self.bounds.size.height-72)};
    if (recall.position == DyyinLayoutRight) { CGFloat available = width - CGRectGetMaxX(bubble) - 9; if (available >= 40) recall.width = MIN(recall.width, available); }
    DyyinLayoutItem hidden = {0};
    DyyinDecorationLayoutResult layout = DyyinComputeDecorationLayout(bounds, DyyinLayoutRectFromCGRect(bubble), time, self.editPreview ? hidden : recall, self.editPreview ? recall : hidden, 0, &obstacle, 1);
    NSUInteger status = self.editPreview ? 2 : 1;
    self.timeLabel.hidden = !layout.visible[0]; self.recallBadge.hidden = !layout.visible[status];
    if (layout.visible[0]) self.timeLabel.frame = DyyinCGRectFromLayoutRect(layout.frames[0]);
    if (layout.visible[status]) self.recallBadge.frame = DyyinCGRectFromLayoutRect(layout.frames[status]);
}
@end
UIView *DyyinCreateTimePreview(void) { return [[DyyinTimePreviewV103 alloc] initWithFrame:CGRectMake(0,0,340,194)]; }

UIView *DyyinCreateEditPreview(void) { DyyinTimePreviewV103 *preview = [[DyyinTimePreviewV103 alloc] initWithFrame:CGRectMake(0,0,340,194)]; preview.editPreview = YES; [preview refresh:nil]; return preview; }
