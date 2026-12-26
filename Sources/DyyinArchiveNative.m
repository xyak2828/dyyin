// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinArchiveNative.h"
#import "DyyinCore.h"
#import "DyyinRecallContent.h"
#import "DyyinArchivePolicy.h"
#import <ImageIO/ImageIO.h>

static id DyyinNativeInvoke(id target, NSString *name, NSArray *arguments) {
    SEL selector = NSSelectorFromString(name);
    if (![target respondsToSelector:selector]) return nil;
    NSMethodSignature *signature = [target methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments != arguments.count + 2) return nil;
    const char result = signature.methodReturnType[0];
    if (!strchr("@vBcqQ", result)) return nil;
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.target = target; invocation.selector = selector;
    for (NSUInteger index = 0; index < arguments.count; index++) {
        id value = arguments[index] == NSNull.null ? nil : arguments[index];
        const char type = [signature getArgumentTypeAtIndex:index + 2][0];
        if (type == '@' || type == '#') [invocation setArgument:&value atIndex:index + 2];
        else if (type == 'Q' || type == 'q' || type == 'B' || type == 'c') { long long number = [value longLongValue]; [invocation setArgument:&number atIndex:index + 2]; }
        else return nil;
    }
    @try {
        [invocation invoke];
        if (result == 'v') return @YES;
        if (result == '@') { __unsafe_unretained id value = nil; [invocation getReturnValue:&value]; return value; }
        if (result == 'B' || result == 'c') { BOOL value = NO; [invocation getReturnValue:&value]; return @(value); }
        long long value = 0; [invocation getReturnValue:&value]; return @(value);
    } @catch (__unused NSException *exception) { return nil; }
}
static id DyyinIMService(void) {
    id center = DyyinNativeInvoke(NSClassFromString(@"HTSServiceCenter"), @"defaultCenter", @[]);
    Class cls = NSClassFromString(@"AWEIMModuleService");
    id service = cls ? DyyinNativeInvoke(center, @"getService:", @[cls]) : nil;
    Protocol *protocol = NSProtocolFromString(@"AWEIMModuleService");
    return service ?: (protocol ? DyyinNativeInvoke(center, @"getProtocolService:", @[protocol]) : nil);
}
static NSString *DyyinNativeString(id object, NSArray *fields) {
    for (NSString *field in fields) {
        NSString *value = DyyinIdentifier(DyyinRead(object, field));
        if (value.length && ![value isEqual:@"0"]) return value;
    }
    return @"";
}
BOOL DyyinArchiveCanLocate(NSDictionary *record) {
    return [record[@"account"] length] && [record[@"conversation"] length] &&
        (DyyinNativeString(record, @[@"messageID", @"serverID"]).length > 0);
}
static BOOL DyyinNativeMatches(id message, NSDictionary *record) {
    if (!message || ![record[@"account"] isEqual:DyyinCurrentAccountID()]) return NO;
    NSString *conversation = DyyinNativeString(message, @[@"belongingConversationIdentifier", @"conversationID", @"conversationId"]);
    if (![conversation isEqual:record[@"conversation"]]) return NO;
    NSString *client = DyyinNativeString(message, @[@"identifier", @"messageID", @"messageId", @"clientMessageID"]);
    NSString *server = DyyinNativeString(message, @[@"serverMessageID", @"serverMessageId", @"serverID"]);
    return DyyinArchiveIdentityMatches([record[@"account"] UTF8String], DyyinCurrentAccountID().UTF8String,
        [record[@"conversation"] UTF8String], conversation.UTF8String, [DyyinIdentifier(record[@"messageID"]) UTF8String], client.UTF8String,
        [DyyinIdentifier(record[@"serverID"]) UTF8String], server.UTF8String);
}
static id DyyinNativeVM(UITableViewCell *cell) {
    return DyyinRead(DyyinRead(cell, @"currentContext"), @"messageViewModel") ?: DyyinRead(cell,@"messageViewModel") ?:
        DyyinRead(cell,@"viewModel") ?: DyyinRead(DyyinRead(cell,@"context"),@"messageViewModel");
}
static BOOL DyyinNativeVMMatches(id vm, NSDictionary *record) {
    return DyyinNativeMatches(DyyinRead(vm, @"iesMessage"), record) || DyyinNativeMatches(DyyinRead(vm, @"message"), record) ||
        DyyinNativeMatches(vm,record);
}
static UIViewController *DyyinNativeList(UIViewController *controller, NSString *conversation, NSUInteger depth) {
    if (!controller || depth > 14) return nil;
    if (controller.viewIfLoaded.window && !controller.viewIfLoaded.hidden &&
        ([controller isKindOfClass:NSClassFromString(@"AWEIMMessageListViewController")] ||
         [controller respondsToSelector:NSSelectorFromString(@"msg_listViewModel")])) {
        id model=DyyinRead(controller,@"listViewModel") ?: DyyinRead(controller,@"msg_listViewModel");
        id current=DyyinRead(controller,@"conversation") ?: DyyinRead(controller,@"msg_conversation") ?: DyyinRead(model,@"conversation");
        NSString *cid=DyyinNativeString(current,@[@"conversationID",@"conversationId"]);
        if (!cid.length) cid=DyyinNativeString(controller,@[@"msg_conversationID",@"conversationID"]);
        if ([cid isEqual:conversation]) return controller;
    }
    for (UIViewController *child in controller.childViewControllers.reverseObjectEnumerator) {
        UIViewController *found = DyyinNativeList(child, conversation, depth + 1); if (found) return found;
    }
    return DyyinNativeList(controller.presentedViewController, conversation, depth + 1);
}
static id DyyinNativeMessage(NSDictionary *record, id *model) {
    if (!DyyinArchiveCanLocate(record) || ![record[@"account"] isEqual:DyyinCurrentAccountID()]) return nil;
    UIViewController *list = DyyinNativeList(DyyinActiveWindow().rootViewController, record[@"conversation"], 0);
    UITableView *table = DyyinRead(list, @"tableView");
    if ([table isKindOfClass:UITableView.class]) for (UITableViewCell *cell in table.visibleCells) {
        id vm = DyyinNativeVM(cell);
        if (DyyinNativeVMMatches(vm, record)) { if (model) *model = vm; return DyyinRead(vm, @"message"); }
    }
    id listModel = DyyinRead(list, @"listViewModel");
    for (NSString *identifier in @[DyyinNativeString(record, @[@"messageID"]), DyyinNativeString(record, @[@"serverID"])]) {
        if (!identifier.length) continue;
        id index = DyyinNativeInvoke(listModel, @"indexPathOfMsgWithMsgID:", @[identifier]);
        if (![index isKindOfClass:NSIndexPath.class]) continue;
        id vm = DyyinNativeInvoke(listModel, @"messageViewModelAtIndexPath:", @[index]);
        if (DyyinNativeVMMatches(vm, record)) { if (model) *model = vm; return DyyinRead(vm, @"message"); }
    }
    return nil;
}
static NSString *DyyinNativePath(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length]) return nil;
    NSString *path = value;
    if ([path hasPrefix:@"file://"]) path = [NSURL URLWithString:path].path;
    if (!path.isAbsolutePath) path = [NSHomeDirectory() stringByAppendingPathComponent:path];
    path = path.stringByStandardizingPath.stringByResolvingSymlinksInPath;
    if (![path hasPrefix:[NSHomeDirectory().stringByResolvingSymlinksInPath stringByAppendingString:@"/"]]) return nil;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    return [attributes[NSFileType] isEqual:NSFileTypeRegular] && [attributes fileSize] > 0 &&
        [NSFileManager.defaultManager isReadableFileAtPath:path] ? path : nil;
}
static void DyyinNativeAddMedia(NSMutableArray *media, id value, NSString *kind) {
    if (!kind.length) return;
    NSString *path = DyyinNativePath(value); if (!path) return;
    for (NSDictionary *item in media) if ([item[@"sourcePath"] isEqual:path]) return;
    CGImageSourceRef image = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    BOOL isImage = image && CGImageSourceGetCount(image) > 0; if (image) CFRelease(image);
    if ([kind isEqual:@"image"] && !isImage) return;
    NSString *actualKind = isImage ? @"image" : kind;
    [media addObject:@{@"kind": actualKind, @"sourcePath": path, @"quality": @1000, @"native": @YES,
        @"cover": @([kind isEqual:@"video"] && isImage), @"name": isImage ? @"本地图片" : @"本地媒体"}];
}
NSArray<NSDictionary *> *DyyinArchiveLocalMedia(NSDictionary *record) {
    if (!NSThread.isMainThread || ![record[@"account"] isEqual:DyyinCurrentAccountID()]) return @[];
    NSString *kind = DyyinRecallEnrichRecord(record)[@"card"][@"kind"];
    if (![@[@"image", @"video", @"audio"] containsObject:kind ?: @""]) return @[];
    id vm = nil, message = DyyinNativeMessage(record, &vm); if (!message) return @[];
    NSMutableArray *media = [NSMutableArray array];
    DyyinNativeAddMedia(media, DyyinRead(message, @"filePath"), kind);
    id paths = DyyinRead(message, @"awe_filePathDictionary");
    if ([paths isKindOfClass:NSDictionary.class] && [paths count] <= 24)
        for (id value in [paths allValues]) DyyinNativeAddMedia(media, value, kind);
    if ([kind isEqual:@"image"]) for (NSString *field in @[@"cachedImageAttachmentFileAbsolutePath", @"imageAttachmentFileAbsolutePath"])
        DyyinNativeAddMedia(media, DyyinRead(vm, field), kind);
    id download = DyyinRead(vm, [kind isEqual:@"image"] ? @"imageDownloadVM" : @"downloadVM");
    if (DyyinNativeMatches(download, record)) DyyinNativeAddMedia(media, DyyinRead(download, @"localFilePath"), kind);
    return [record[@"account"] isEqual:DyyinCurrentAccountID()] ? media : @[];
}
UIImage *DyyinArchivePreviewImage(NSDictionary *record) {
    if (!NSThread.isMainThread || ![record[@"account"] isEqual:DyyinCurrentAccountID()]) return nil;
    NSString *kind = DyyinRecallEnrichRecord(record)[@"card"][@"kind"];
    if (![@[@"image", @"video"] containsObject:kind ?: @""]) return nil;
    id vm = nil, message = DyyinNativeMessage(record, &vm);
    for (id image in @[DyyinRead(vm, @"cachedImage") ?: NSNull.null, DyyinRead(message, @"forwardPreviewImage") ?: NSNull.null])
        if ([image isKindOfClass:UIImage.class]) return image;
    return nil;
}

static BOOL DyyinNativeIndexValid(UITableView *table,NSIndexPath *index) {
    return [index isKindOfClass:NSIndexPath.class] && index.length==2 && index.section>=0 && index.section<table.numberOfSections &&
        index.row>=0 && index.row<[table numberOfRowsInSection:index.section];
}
static BOOL DyyinNativeCellMatches(UITableViewCell *cell,UITableView *table,id model,NSDictionary *record) {
    if (!cell.window || cell.hidden || cell.alpha<.05) return NO;
    id vm=DyyinNativeVM(cell);
    if (DyyinNativeVMMatches(vm,record)) return YES;

    if (DyyinRead(vm,@"iesMessage") || DyyinRead(vm,@"message")) return NO;
    NSIndexPath *index=[table indexPathForCell:cell];
    return DyyinNativeIndexValid(table,index) && DyyinNativeVMMatches(DyyinNativeInvoke(model,@"messageViewModelAtIndexPath:",@[index]),record);
}
@interface DyyinArchiveLocatorV103 : NSObject
@property(nonatomic, copy) NSDictionary *record;
@property(nonatomic, weak) UIViewController *list;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) UIView *highlight;
@property(nonatomic, weak) UITableViewCell *highlightedCell;
@property(nonatomic) NSTimeInterval deadline;
@property(nonatomic) NSUInteger scrollAttempts;
@property(nonatomic) NSTimeInterval lastScrollRequest;
@property(nonatomic,copy) NSIndexPath *centeredIndex;
@property(nonatomic) NSUInteger searchSection,searchRow,centers;
@property(nonatomic) BOOL arrived;
@property(nonatomic) NSTimeInterval settleAfter;
- (void)beginFrom:(UIViewController *)source;
- (void)finish:(NSString *)message;
@end
static DyyinArchiveLocatorV103 *DyyinActiveLocator;
@implementation DyyinArchiveLocatorV103
- (void)finish:(NSString *)message {
    [self.timer invalidate]; self.timer = nil; [self.highlight.layer removeAllAnimations]; [self.highlight removeFromSuperview]; self.highlight = nil;
    DyyinDismissToast(@"archive-location"); if (message.length) DyyinToast(message);
    if (DyyinActiveLocator == self) DyyinActiveLocator = nil;
}
- (void)beginFrom:(UIViewController *)source {
    [source.view endEditing:YES];
    UINavigationController *navigation = source.navigationController;
    __weak typeof(self) weakSelf = self;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(backgrounded) name:UIApplicationDidEnterBackgroundNotification object:nil];
    dispatch_block_t navigate = ^{
        typeof(self) self = weakSelf; if (!self || self != DyyinActiveLocator) return;
        if (![self.record[@"account"] isEqual:DyyinCurrentAccountID()]) { [self finish:@"账号已切换，请重新打开记录"]; return; }
        UIViewController *top = DyyinTopController();
        UIViewController *list = DyyinNativeList(top, self.record[@"conversation"], 0);
        if (!list) {
            id service = DyyinIMService();
            id conversation = DyyinNativeInvoke(service, @"imMessageConversationWithConversationID:", @[self.record[@"conversation"]]);
            id type = DyyinRead(conversation, @"type");
            if (!top || !type || ![DyyinNativeString(conversation, @[@"conversationID"]) isEqual:self.record[@"conversation"]] ||
                !DyyinNativeInvoke(service, @"transferToMessageVCWithConversationID:conversationType:fromVC:extension:completion:",
                    @[self.record[@"conversation"], type, top, @{}, ^{}])) {
                [self finish:@"暂时无法打开原会话，记录仍然保留"]; return;
            }
        }
        self.deadline = NSDate.timeIntervalSinceReferenceDate + 10;
        self.settleAfter = NSDate.timeIntervalSinceReferenceDate + .5;
        self.timer = [NSTimer scheduledTimerWithTimeInterval:.1 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
        [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
        DyyinShowToast(@"archive-location", @"正在定位原消息…", YES, NO);
        [self tick:self.timer];
    };
    if ([navigation isKindOfClass:NSClassFromString(@"DyyinNavigationControllerV103")]) {
        if (navigation.presentingViewController) [navigation dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:navigate];
        else navigate();
    } else if (source.presentingViewController) [source dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:navigate];
    else navigate();
}
- (void)tick:(NSTimer *)timer {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { [self finish:nil]; return; }
    if (![self.record[@"account"] isEqual:DyyinCurrentAccountID()]) { [self finish:@"账号已切换，已停止定位"]; return; }
    UIViewController *top=DyyinTopController();
    UIViewController *list = DyyinNativeList(top,self.record[@"conversation"],0) ?: DyyinNativeList(top.viewIfLoaded.window.rootViewController,self.record[@"conversation"],0);
    if (self.arrived && self.list != list) { [self finish:nil]; return; }
    if (list) { self.list = list; self.arrived = YES; }
    UITableView *table = DyyinRead(list, @"tableView");
    if ([table isKindOfClass:UITableView.class] && (table.dragging || table.tracking)) { [self finish:nil]; return; }
    id model=DyyinRead(list,@"listViewModel") ?: DyyinRead(list,@"msg_listViewModel");
    if (self.highlight) {
        if (![table isKindOfClass:UITableView.class] || !DyyinNativeCellMatches(self.highlightedCell,table,model,self.record)) [self finish:nil];
        return;
    }
    if (NSDate.timeIntervalSinceReferenceDate >= self.deadline) { [self finish:@"未能定位原消息，它可能已从本机聊天记录中移除"]; return; }
    if (!list || ![table isKindOfClass:UITableView.class] || !list.view.window || list.transitionCoordinator || NSDate.timeIntervalSinceReferenceDate < self.settleAfter) return;
    if (table.decelerating || !table.window) return;

    NSIndexPath *index=nil;
    for (UITableViewCell *cell in table.visibleCells) {
        if (!DyyinNativeCellMatches(cell,table,model,self.record)) continue;
        index=[table indexPathForCell:cell];
        if (!DyyinNativeIndexValid(table,index)) continue;
        if ([index isEqual:self.centeredIndex] || self.centers>=3) { [self highlightCell:cell]; return; }
        break;
    }
    NSMutableOrderedSet *ids=[NSMutableOrderedSet orderedSet];
    for (NSString *field in @[@"messageID",@"serverID"]) {
        NSString *value=DyyinNativeString(self.record,@[field]); if (value.length) [ids addObject:value];
    }
    if (!index) for (NSString *candidate in ids) {
        NSIndexPath *found=DyyinNativeInvoke(model,@"indexPathOfMsgWithMsgID:",@[candidate]);
        if (!DyyinNativeIndexValid(table,found)) continue;
        if (DyyinNativeVMMatches(DyyinNativeInvoke(model,@"messageViewModelAtIndexPath:",@[found]),self.record)) { index=found; break; }
    }

    for (unsigned budget=32; !index && budget && self.searchSection<(NSUInteger)table.numberOfSections; --budget) {
        if (self.searchRow>=(NSUInteger)[table numberOfRowsInSection:self.searchSection]) { ++_searchSection; _searchRow=0; continue; }
        NSIndexPath *row=[NSIndexPath indexPathForRow:_searchRow++ inSection:self.searchSection];
        if (DyyinNativeVMMatches(DyyinNativeInvoke(model,@"messageViewModelAtIndexPath:",@[row]),self.record)) index=row;
    }
    if (index && self.centers<3 && DyyinNativeIndexValid(table,index) && !table.hasUncommittedUpdates) {
        ++_centers; self.centeredIndex=index;
        self.settleAfter=NSDate.timeIntervalSinceReferenceDate+.42;
        @try { [table scrollToRowAtIndexPath:index atScrollPosition:UITableViewScrollPositionMiddle animated:!UIAccessibilityIsReduceMotionEnabled()]; }
        @catch (__unused NSException *exception) { self.centeredIndex=nil; }
        return;
    }
    if (self.scrollAttempts>=ids.count*2 || NSDate.timeIntervalSinceReferenceDate-self.lastScrollRequest<1.8) return;
    self.lastScrollRequest=NSDate.timeIntervalSinceReferenceDate;
    NSString *identifier=ids[self.scrollAttempts%ids.count];
    BOOL fallback=self.scrollAttempts++>=ids.count;
    id data=DyyinRead(list,@"listDataService");
    if (![data respondsToSelector:NSSelectorFromString(@"scrollToMessageLocationIfNeedWithMessageID:completion:")]) {
        id components=DyyinRead(DyyinRead(list,@"componentCenter"),@"components");
        if ([components isKindOfClass:NSDictionary.class]) components=[components allValues];
        if ([components isKindOfClass:NSArray.class]) for (id component in components)
            if ([component isKindOfClass:NSClassFromString(@"AWEIMMessageListDataComponent")]) { data=component; break; }
    }
    self.searchSection=0; self.searchRow=0; self.settleAfter=self.lastScrollRequest+.32;
    if (!fallback && [DyyinNativeInvoke(data,@"scrollToMessageIDIfPossible:",@[identifier]) boolValue]) return;
    if (!fallback && DyyinNativeInvoke(data,@"scrollToMessageLocationIfNeedWithMessageID:completion:",@[identifier,^{}])) return;
    id conversation=DyyinRead(list,@"conversation") ?: DyyinRead(model,@"conversation");
    if (conversation) DyyinNativeInvoke(DyyinIMService(),@"scrollToMessageID:inConversation:completion:",@[identifier,conversation,^{}]);
}
- (void)backgrounded { [self finish:nil]; }
- (void)highlightCell:(UITableViewCell *)cell {
    DyyinDismissToast(@"archive-location");
    UIView *highlight = [[UIView alloc] initWithFrame:cell.bounds]; highlight.userInteractionEnabled = NO;
    highlight.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    highlight.backgroundColor = [UIColor.systemYellowColor colorWithAlphaComponent:.32]; highlight.alpha = 0;
    [cell addSubview:highlight]; self.highlight = highlight; self.highlightedCell = cell;
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, @"已定位到撤回的原消息");
    __weak typeof(self) weakSelf = self;
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : .18 animations:^{ highlight.alpha = 1; } completion:^(BOOL finished) {
        if (weakSelf.highlight != highlight) return;
        [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : .55 delay:1.6 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ highlight.alpha = 0; } completion:^(BOOL ended) { [weakSelf finish:nil]; }];
    }];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [self.timer invalidate]; [self.highlight removeFromSuperview]; }
@end
void DyyinArchiveCellWillReuse(UITableViewCell *cell) {
    if (DyyinActiveLocator.highlightedCell == cell) [DyyinActiveLocator finish:nil];
}
void DyyinArchiveLocateMessage(UIViewController *source, NSDictionary *record) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinArchiveLocateMessage(source, record); }); return; }
    if (!DyyinArchiveCanLocate(record)) { DyyinToast(@"这条旧记录缺少原消息编号，无法准确定位"); return; }
    if (![record[@"account"] isEqual:DyyinCurrentAccountID()]) { DyyinToast(@"账号已切换，请重新打开记录"); return; }
    if (DyyinActiveLocator && [DyyinActiveLocator.record isEqual:record]) return;
    [DyyinActiveLocator finish:nil];
    DyyinActiveLocator = [DyyinArchiveLocatorV103 new]; DyyinActiveLocator.record = record;
    [DyyinActiveLocator beginFrom:source ?: DyyinTopController()];
}
