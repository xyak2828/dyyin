// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <CommonCrypto/CommonDigest.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "DyyinCore.h"
#import "DyyinLiveFloatingButton.h"
#import "DyyinShareParserModel.h"
#import "DyyinShareDownload.h"
#import "DyyinShareAvatar.h"
#import "DyyinShareMenuPolicy.h"
#import "DyyinShareLegacyMenu.h"
#import "DyyinShareCardLayout.h"
#import "DyyinOriginalPlayback.h"

static char DyyinShareOriginalKey, DyyinShareFilteredKey, DyyinShareFilterGuardKey, DyyinShareCellRegisteredKey, DyyinShareCreateGuardKey;
static NSHashTable *DyyinShareComponents;
static NSMutableSet *DyyinShareHooks;
static NSHashTable *DyyinShareManagers;
static IMP DyyinShareDataOriginal;
static id DyyinShareParserModel;
static id DyyinShareOriginalModel;
static NSUInteger DyyinShareParseGeneration;
static NSURLSessionDataTask *DyyinShareActiveTask;
static id DyyinShareRead(id object, NSString *key) { @try { return object ? [object valueForKey:key] : nil; } @catch (__unused NSException *e) { return nil; } }
static BOOL DyyinShareObjectType(const char *type) {
    while (type && *type && strchr("rnNoORV",*type)) type++;
    return type && type[0]=='@' && type[1]!='?';
}
static id DyyinShareComponentManager(id component) {
    id current=DyyinShareRead(component,@"currentDataManager");
    Class cls=NSClassFromString(@"AWESharePanelFunctionsDataManager");
    return cls && [current isKindOfClass:cls] ? current : DyyinShareRead(component,@"dataManager");
}
static BOOL DyyinShareCanDismiss(id object,SEL selector) { Method m=object?class_getInstanceMethod(object_getClass(object),selector):NULL;if(!m||method_getNumberOfArguments(m)!=4)return NO;char t[64]={0};method_getReturnType(m,t,sizeof(t));if(strcmp(t,"v"))return NO;method_getArgumentType(m,2,t,sizeof(t));if(strcmp(t,"B"))return NO;method_getArgumentType(m,3,t,sizeof(t));return !strcmp(t,"@?"); }
static NSArray<NSString *> *DyyinShareDefaultTitles(void) {
    static NSArray *titles; static dispatch_once_t once;
    dispatch_once(&once,^{ titles=@[@"转发到日常",@"推荐",@"私信",@"分享至群",@"帮上热门",@"分享链接",@"身边的人",@"不感兴趣",@"保存至相册",@"合拍",@"一起看视频",@"生成图片",@"更多分享",@"加桌面伙伴",@"举报"]; });
    return titles;
}
static NSArray<NSString *> *DyyinShareLines(NSString *text) {
    NSMutableArray *lines=[NSMutableArray new];
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *value=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (value.length && ![lines containsObject:value]) [lines addObject:value];
    }
    return lines;
}
static void DyyinShareRebuildComponents(void);
static BOOL DyyinShareCustomHooksReady(void) {
    return [DyyinShareHooks containsObject:@"cell"] && [DyyinShareHooks containsObject:@"select"] &&
        [DyyinShareHooks containsObject:@"display"];
}
static id DyyinShareMakeMenuModel(NSString *title) {
    Class cls=NSClassFromString(@"AWESharePanelFunctionCellViewModel");
    id model=nil;
    @try { model=[cls new]; [model setValue:title forKey:@"title"]; }
    @catch (__unused NSException *exception) { model=nil; }
    return model;
}
static id DyyinShareParserMenuModel(void) {
    if (!DyyinBool(@"shareParser.showParserButton") || !DyyinShareCustomHooksReady()) return nil;
    if (!DyyinShareParserModel) DyyinShareParserModel=DyyinShareMakeMenuModel(@"解析作品");
    return DyyinShareParserModel;
}
static id DyyinShareOriginalMenuModel(void) {
    if (!DyyinBool(@"shareParser.showOriginalButton") || !DyyinShareCustomHooksReady()) return nil;
    if (!DyyinShareOriginalModel) DyyinShareOriginalModel=DyyinShareMakeMenuModel(@"原画播放");
    return DyyinShareOriginalModel;
}
// 已启用的自定义按钮（解析作品、原画播放并列，顺序参与排序）
static NSArray *DyyinShareCustomMenuModels(void) {
    NSMutableArray *models=[NSMutableArray new];
    id parser=DyyinShareParserMenuModel(); if (parser) [models addObject:parser];
    id original=DyyinShareOriginalMenuModel(); if (original) [models addObject:original];
    return models;
}
// 曾经创建过的自定义模型（关开关后也要从原始行里剔除，防残留/重复）
static NSArray *DyyinShareKnownCustomModels(void) {
    NSMutableArray *models=[NSMutableArray new];
    if (DyyinShareParserModel) [models addObject:DyyinShareParserModel];
    if (DyyinShareOriginalModel) [models addObject:DyyinShareOriginalModel];
    return models;
}
static NSArray *DyyinShareOriginalRows(id manager,NSArray *incoming) {
    NSArray *saved=objc_getAssociatedObject(manager,&DyyinShareOriginalKey);
    if (saved) return saved;
    return [incoming isKindOfClass:NSArray.class] ? incoming : @[];
}

static NSArray *DyyinShareFilteredRows(id manager,NSArray *incoming) {
    NSArray *rows=DyyinShareOriginalRows(manager,incoming);
    NSDictionary *rules=[DyyinPreferences() dictionaryForKey:@"shareParser.rulesV2"];
    NSArray *hidden=[rules[@"hiddenTitles"] isKindOfClass:NSArray.class] ? rules[@"hiddenTitles"] : DyyinShareLines(DyyinString(@"shareParser.hiddenTitles"));
    if (![rules isKindOfClass:NSDictionary.class] && !DyyinBool(@"shareParser.hideEnabled")) hidden=@[];
    NSArray *filtered=DyyinShareFilterMenuRows(rows,hidden,NO);
    NSArray *order=[rules[@"order"] isKindOfClass:NSArray.class] ? rules[@"order"] : @[];
    return DyyinShareArrangeMenuRows(filtered,order,DyyinShareCustomMenuModels());
}

static void DyyinShareInstallDataHook(void) {
    Class cls=NSClassFromString(@"AWESharePanelFunctionsDataManager");
    SEL selector=NSSelectorFromString(@"setDataSource:");
    if (!cls || [DyyinShareHooks containsObject:@"data"]) return;
    Method method=class_getInstanceMethod(cls,selector);
    if (!method || method_getNumberOfArguments(method)!=3) return;
    char result[32]={0},argument[32]={0};
    method_getReturnType(method,result,sizeof(result)); method_getArgumentType(method,2,argument,sizeof(argument));
    if (strcmp(result,"v") || argument[0]!='@') return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id object,NSArray *incoming) {
        if (objc_getAssociatedObject(object,&DyyinShareFilterGuardKey)) {
            ((void(*)(id,SEL,id))original)(object,selector,incoming); return;
        }
        objc_setAssociatedObject(object,&DyyinShareFilterGuardKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        @try {
        NSArray *previous=objc_getAssociatedObject(object,&DyyinShareFilteredKey);
        NSArray *base=DyyinShareBaseMenuRows(incoming,previous,objc_getAssociatedObject(object,&DyyinShareOriginalKey),DyyinShareKnownCustomModels());
        objc_setAssociatedObject(object,&DyyinShareOriginalKey,base,OBJC_ASSOCIATION_COPY_NONATOMIC);
        if (DyyinShareManagers) [DyyinShareManagers addObject:object];
        NSArray *filtered=DyyinShareFilteredRows(object,base);
        objc_setAssociatedObject(object,&DyyinShareFilteredKey,filtered,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void(*)(id,SEL,id))original)(object,selector,filtered);
        }
        @finally { objc_setAssociatedObject(object,&DyyinShareFilterGuardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    });
    if (DyyinHook(cls,selector,replacement,&original)) {
        DyyinShareDataOriginal=original;
        if (!DyyinShareManagers) DyyinShareManagers=[NSHashTable weakObjectsHashTable];
        [DyyinShareHooks addObject:@"data"];
    } else imp_removeBlock(replacement);
}
static BOOL DyyinShareReconcileManager(id manager) {
    Class managerClass=NSClassFromString(@"AWESharePanelFunctionsDataManager");
    if (!managerClass || ![manager isKindOfClass:managerClass] || !DyyinShareDataOriginal || objc_getAssociatedObject(manager,&DyyinShareFilterGuardKey)) return NO;
    objc_setAssociatedObject(manager,&DyyinShareFilterGuardKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
    NSArray *current=DyyinShareRead(manager,@"dataSource");
    if (![current isKindOfClass:NSArray.class]) return NO;
    NSArray *base=DyyinShareBaseMenuRows(current,objc_getAssociatedObject(manager,&DyyinShareFilteredKey),
        objc_getAssociatedObject(manager,&DyyinShareOriginalKey),DyyinShareKnownCustomModels());
    objc_setAssociatedObject(manager,&DyyinShareOriginalKey,base,OBJC_ASSOCIATION_COPY_NONATOMIC);
    [DyyinShareManagers addObject:manager];
    NSArray *filtered=DyyinShareFilteredRows(manager,base);
    objc_setAssociatedObject(manager,&DyyinShareFilteredKey,filtered,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (DyyinShareSameRows(current,filtered)) return NO;
    ((void(*)(id,SEL,id))DyyinShareDataOriginal)(manager,NSSelectorFromString(@"setDataSource:"),filtered);
    return YES;
    } @finally { objc_setAssociatedObject(manager,&DyyinShareFilterGuardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static char DyyinShareMountKey;
static double DyyinShareAdapterMetric(id component,NSUInteger scene,double fallback);
@interface DyyinShareMount : NSObject
@property(nonatomic,weak) UIStackView *stack;
@property(nonatomic,weak) id window;
@property(nonatomic,weak) id manager,context;
@property(nonatomic,copy) NSArray *collections,*rows,*styles,*geometry;
@end
@implementation DyyinShareMount @end
static NSArray *DyyinShareCollections(id component,UIStackView *stack,NSUInteger count) {
    NSArray *views=DyyinShareRead(component,@"collectionViewList");
    if (![views isKindOfClass:NSArray.class] || views.count!=count || count>16 || !stack.window) return nil;
    NSArray *arranged=stack.arrangedSubviews; NSUInteger start=0;
    for (UICollectionView *view in views) {
        if (![view isKindOfClass:UICollectionView.class] || view.superview!=stack || start>=arranged.count) return nil;
        NSUInteger index=[arranged indexOfObjectIdenticalTo:view inRange:NSMakeRange(start,arranged.count-start)];
        if (index==NSNotFound) return nil;
        start=index+1;
    }
    return views;
}
static NSArray *DyyinShareRenderStyles(NSArray *rows) {
    if (![rows isKindOfClass:NSArray.class] || rows.count>16) return nil;
    NSMutableArray *result=[NSMutableArray new]; NSUInteger total=0;
    for (NSArray *row in rows) {
        if (![row isKindOfClass:NSArray.class] || row.count>512-total) return nil;
        total+=row.count; NSMutableArray *items=[NSMutableArray new];
        for (id model in row) {
            NSMutableArray *values=[NSMutableArray new];
            for (NSString *field in @[@"title",@"preferTheme",@"iconStyle",@"iconSize",@"lightImageUrls",@"darkImageUrls",@"titleColor",@"titleFont"]) {
                id value=[model respondsToSelector:NSSelectorFromString(field)] ? DyyinShareRead(model,field) : nil;
                [values addObject:[value conformsToProtocol:@protocol(NSCopying)] ? [value copy] : NSNull.null];
            }
            [items addObject:values];
        }
        [result addObject:items];
    }
    return result;
}
static NSArray *DyyinShareGeometry(id component,UIStackView *stack) {
    UITraitCollection *t=stack.traitCollection;
    return @[@(CGRectGetWidth(stack.bounds)),@(stack.effectiveUserInterfaceLayoutDirection),@(t.userInterfaceStyle),
        t.preferredContentSizeCategory ?: @"",DyyinShareRead(component,@"cellTopBottomInsetValue") ?: NSNull.null,
        @(DyyinShareAdapterMetric(component,37,0)),@(DyyinShareAdapterMetric(component,38,0)),@(DyyinShareAdapterMetric(component,39,0)),
        @(DyyinShareAdapterMetric(component,40,56)),@(DyyinShareAdapterMetric(component,42,12))];
}
static void DyyinShareCreateRows(id object,SEL selector,IMP original) {
    if (objc_getAssociatedObject(object,&DyyinShareCreateGuardKey)) return;
    objc_setAssociatedObject(object,&DyyinShareCreateGuardKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        id manager=DyyinShareComponentManager(object), context=DyyinShareRead(object,@"context");
        DyyinShareReconcileManager(manager);
        UIStackView *stack=DyyinShareRead(object,@"collectionListView");
        if (![stack isKindOfClass:UIStackView.class]) stack=nil;
        NSArray *rows=DyyinShareRead(manager,@"dataSource");
        NSArray *styles=stack.window ? DyyinShareRenderStyles(rows) : nil;
        NSArray *geometry=styles ? DyyinShareGeometry(object,stack) : nil;
        DyyinShareMount *mount=objc_getAssociatedObject(object,&DyyinShareMountKey);
        NSArray *views=styles ? DyyinShareCollections(object,stack,rows.count) : nil;
        if (mount && mount.window==stack.window && mount.stack==stack && mount.manager==manager && mount.context==context &&
            DyyinShareSameItems(mount.collections,views) && [mount.geometry isEqual:geometry]) {
            if (DyyinShareSameRows(mount.rows,rows) && [mount.styles isEqual:styles]) return;
            for (NSUInteger i=0;i<rows.count;i++) {
                if (DyyinShareSameItems(mount.rows[i],rows[i]) && [mount.styles[i] isEqual:styles[i]]) continue;
                UICollectionView *collection=views[i];
                [UIView performWithoutAnimation:^{ [collection reloadData]; }];
            }
        } else {
            NSArray *oldRows=DyyinShareRead(object,@"collectionViewList");
            oldRows=[oldRows isKindOfClass:NSArray.class] ? [oldRows copy] : nil;
            ((void(*)(id,SEL))original)(object,selector);
            NSArray *newRows=DyyinShareRead(object,@"collectionViewList");
            if (stack && [oldRows isKindOfClass:NSArray.class] && oldRows.count<=16 && [newRows isKindOfClass:NSArray.class])
                [UIView performWithoutAnimation:^{ for (UIView *row in oldRows)
                    if ([row isKindOfClass:UIView.class] && row.superview==stack && [newRows indexOfObjectIdenticalTo:row]==NSNotFound) {
                        [stack removeArrangedSubview:row]; [row removeFromSuperview];
                    }
                }];
            views=styles && stack==DyyinShareRead(object,@"collectionListView") ? DyyinShareCollections(object,stack,rows.count) : nil;
        }
        if (views) {
            if (!mount) mount=[DyyinShareMount new];
            mount.manager=manager; mount.stack=stack; mount.window=stack.window; mount.context=context; mount.geometry=geometry; mount.collections=views;
            mount.rows=[[NSArray alloc] initWithArray:rows copyItems:YES]; mount.styles=styles;
            objc_setAssociatedObject(object,&DyyinShareMountKey,mount,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else objc_setAssociatedObject(object,&DyyinShareMountKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DyyinShareComponents addObject:object];
    } @finally { objc_setAssociatedObject(object,&DyyinShareCreateGuardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static BOOL DyyinShareRefreshComponent(id component) {
    if (!NSThread.isMainThread) {
        __weak id weak=component;
        dispatch_async(dispatch_get_main_queue(),^{ id current=weak;if (current) DyyinShareRefreshComponent(current); });return NO;
    }
    [DyyinShareComponents addObject:component];
    if (objc_getAssociatedObject(component,&DyyinShareCreateGuardKey)) return NO;
    BOOL changed=DyyinShareReconcileManager(DyyinShareComponentManager(component));
    if (!changed && !objc_getAssociatedObject(component,&DyyinShareMountKey)) return NO;
    SEL selector=NSSelectorFromString(@"createCollectionViewList");
    Method method=class_getInstanceMethod(object_getClass(component),selector);
    char type[16]={0};if (method) method_getReturnType(method,type,sizeof(type));
    if ([DyyinShareHooks containsObject:@"create"] && method && method_getNumberOfArguments(method)==2 && !strcmp(type,"v"))
        ((void(*)(id,SEL))objc_msgSend)(component,selector);
    return changed;
}
static void DyyinShareInstallApplyHook(Class cls) {
    SEL selector=NSSelectorFromString(@"applyFunctionData:");
    if ([DyyinShareHooks containsObject:@"apply"]) return;
    Method method=class_getInstanceMethod(cls,selector);
    NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        !DyyinShareObjectType([signature getArgumentTypeAtIndex:2])) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id component,id data) {
        ((void(*)(id,SEL,id))original)(component,selector,data);
        DyyinShareRefreshComponent(component);
    });
    if (DyyinHook(cls,selector,replacement,&original)) [DyyinShareHooks addObject:@"apply"];
    else imp_removeBlock(replacement);
}
static NSString *DyyinShareString(id value) {
    if ([value isKindOfClass:NSString.class]) return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return @"";
}
static NSString *DyyinShareHash(NSString *s) { unsigned char h[CC_SHA256_DIGEST_LENGTH];CC_SHA256(s.UTF8String,(CC_LONG)strlen(s.UTF8String),h);NSMutableString *o=[NSMutableString new];for(int i=0;i<CC_SHA256_DIGEST_LENGTH;i++)[o appendFormat:@"%02x",h[i]];return o; }
static NSString *DyyinShareCacheKey(NSString *endpoint,NSString *url) {
    return DyyinShareHash([NSString stringWithFormat:@"v5-generic-api\n%@\n%@",endpoint,url]);
}
static NSDictionary *DyyinShareCached(NSString *key) {
    NSDictionary *all=[DyyinPreferences() dictionaryForKey:@"shareParser.cache"];
    NSDictionary *entry=all[key];
    if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"data"] isKindOfClass:NSDictionary.class]) return nil;
    NSTimeInterval age=NSDate.date.timeIntervalSince1970-[entry[@"time"] doubleValue];
    return age>=0 && age<86400 ? entry[@"data"] : nil;
}
static void DyyinShareSave(NSString *key,NSDictionary *data) {
    NSMutableDictionary *all=[[DyyinPreferences() dictionaryForKey:@"shareParser.cache"] mutableCopy] ?: [NSMutableDictionary new];
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    for (NSString *old in all.allKeys) {
        NSDictionary *entry=all[old];
        if (![entry isKindOfClass:NSDictionary.class] || now-[entry[@"time"] doubleValue]>=86400) [all removeObjectForKey:old];
    }
    all[key]=@{@"time":@(now),@"data":data};
    while (all.count>80) {
        NSString *oldest=nil; NSTimeInterval oldestTime=DBL_MAX;
        for (NSString *candidate in all) {
            NSTimeInterval time=[all[candidate][@"time"] doubleValue];
            if (time<oldestTime) { oldestTime=time; oldest=candidate; }
        }
        if (!oldest) break;
        [all removeObjectForKey:oldest];
    }
    [DyyinPreferences() setObject:all forKey:@"shareParser.cache"];
}
@interface DyyinShareTextEditor:UITableViewController <UITableViewDragDelegate,UITableViewDropDelegate>
@property(nonatomic,copy) NSArray<NSString *> *titles;
@property(nonatomic,strong) NSMutableArray<NSString *> *customTitles;
@property(nonatomic,strong) NSMutableSet<NSString *> *hiddenTitles;
@end
@implementation DyyinShareTextEditor
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"配置分享栏按钮"; self.view.backgroundColor=DyyinBackground();
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addTitle)];
    NSDictionary *rules=[DyyinPreferences() dictionaryForKey:@"shareParser.rulesV2"];
    NSArray *legacyTitles=DyyinShareLines(DyyinString(@"shareParser.hiddenTitles"));
    NSArray *savedHidden=[rules[@"hiddenTitles"] isKindOfClass:NSArray.class] ? rules[@"hiddenTitles"] : legacyTitles;
    self.hiddenTitles=[NSMutableSet setWithArray:([rules isKindOfClass:NSDictionary.class] || DyyinBool(@"shareParser.hideEnabled")) ? savedHidden : @[]];
    NSArray *savedCustom=[rules[@"customTitles"] isKindOfClass:NSArray.class] ? rules[@"customTitles"] : DyyinShareLines(DyyinString(@"shareParser.customTitles"));
    self.customTitles=[savedCustom mutableCopy];
    for (NSString *title in legacyTitles)
        if (![DyyinShareDefaultTitles() containsObject:title] && ![self.customTitles containsObject:title]) [self.customTitles addObject:title];
    NSMutableArray *titles=[DyyinShareDefaultTitles() mutableCopy];
    for (NSString *title in self.customTitles) if (![titles containsObject:title]) [titles addObject:title];
    if (DyyinBool(@"shareParser.showParserButton") && ![titles containsObject:@"解析作品"]) [titles addObject:@"解析作品"];
    if (![titles containsObject:@"原画播放"]) [titles addObject:@"原画播放"];
    NSMutableArray *ordered=[NSMutableArray new];
    for (id title in [rules[@"order"] isKindOfClass:NSArray.class] ? rules[@"order"] : @[]) if ([titles containsObject:title] && ![ordered containsObject:title]) [ordered addObject:title];
    for (NSString *title in titles) if (![ordered containsObject:title]) [ordered addObject:title];
    self.titles=ordered;
    self.tableView.dragInteractionEnabled=YES; self.tableView.dragDelegate=self; self.tableView.dropDelegate=self;
    self.tableView.backgroundColor=DyyinBackground(); self.tableView.separatorInset=UIEdgeInsetsMake(0,16,0,16);
}
- (void)persist {
    NSMutableArray *hidden=[NSMutableArray new];
    for (NSString *title in self.titles) if ([self.hiddenTitles containsObject:title]) [hidden addObject:title];
    DyyinSet(@"shareParser.rulesV2",@{@"hiddenTitles":[hidden copy],@"customTitles":[self.customTitles copy],@"order":self.titles});
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.titles.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier=@"DyyinShareTitle";
    UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) { cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier]; cell.selectionStyle=UITableViewCellSelectionStyleNone; cell.backgroundColor=DyyinCardBackground(); }
    NSString *title=self.titles[indexPath.row]; cell.textLabel.text=title; cell.textLabel.textColor=UIColor.labelColor;
    UISwitch *toggle=[UISwitch new]; toggle.onTintColor=DyyinAccent(); toggle.tag=indexPath.row; toggle.accessibilityIdentifier=title;
    toggle.on=[title isEqual:@"解析作品"] ? DyyinBool(@"shareParser.showParserButton") : [title isEqual:@"原画播放"] ? DyyinBool(@"shareParser.showOriginalButton") : ![self.hiddenTitles containsObject:title]; [toggle addTarget:self action:@selector(titleChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView=toggle; return cell;
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath { return 54; }
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath { NSString *title=self.titles[indexPath.row]; return ![title isEqual:@"解析作品"] && ![title isEqual:@"原画播放"] && [self.customTitles containsObject:title]; }
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (style!=UITableViewCellEditingStyleDelete || ![self.customTitles containsObject:self.titles[indexPath.row]]) return;
    NSString *title=self.titles[indexPath.row]; [self.customTitles removeObject:title]; [self.hiddenTitles removeObject:title];
    NSMutableArray *titles=[self.titles mutableCopy]; [titles removeObjectAtIndex:indexPath.row]; self.titles=titles;
    [self persist]; [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
}
- (void)titleChanged:(UISwitch *)toggle {
    NSString *title=toggle.accessibilityIdentifier;
    if (![self.titles containsObject:title]) return;
    if ([title isEqual:@"解析作品"]) { DyyinSet(@"shareParser.showParserButton",@(toggle.on)); return; }
    if ([title isEqual:@"原画播放"]) { DyyinSet(@"shareParser.showOriginalButton",@(toggle.on)); return; }
    if (toggle.on) [self.hiddenTitles removeObject:title]; else [self.hiddenTitles addObject:title];
    [self persist];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"长按任意条目拖动排序，松手立即生效。关闭开关可移除对应按钮。";
}
- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)path { return YES; }
- (NSArray<UIDragItem *> *)tableView:(UITableView *)tableView itemsForBeginningDragSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)path {
    session.localContext=self;
    NSString *title=self.titles[path.row]; UIDragItem *item=[[UIDragItem alloc] initWithItemProvider:[[NSItemProvider alloc] initWithObject:title]];
    item.localObject=title; return @[item];
}
- (BOOL)tableView:(UITableView *)tableView canHandleDropSession:(id<UIDropSession>)session { return session.localDragSession.localContext==self && session.items.count==1 && [self.titles containsObject:session.items.firstObject.localObject]; }
- (UITableViewDropProposal *)tableView:(UITableView *)tableView dropSessionDidUpdate:(id<UIDropSession>)session withDestinationIndexPath:(NSIndexPath *)path {
    return [[UITableViewDropProposal alloc] initWithDropOperation:[self tableView:tableView canHandleDropSession:session] ? UIDropOperationMove : UIDropOperationCancel intent:UITableViewDropIntentInsertAtDestinationIndexPath];
}
- (void)tableView:(UITableView *)tableView performDropWithCoordinator:(id<UITableViewDropCoordinator>)coordinator {
    if (![self tableView:tableView canHandleDropSession:coordinator.session]) return;
    id<UITableViewDropItem> item=coordinator.items.firstObject;
    NSUInteger source=[self.titles indexOfObject:item.dragItem.localObject];
    if (source==NSNotFound || !item.sourceIndexPath || !self.titles.count) return;
    NSUInteger row=coordinator.destinationIndexPath ? MIN((NSUInteger)coordinator.destinationIndexPath.row,self.titles.count-1) : self.titles.count-1;
    NSIndexPath *destination=[NSIndexPath indexPathForRow:row inSection:0];
    if (source!=row) {
        NSIndexPath *from=[NSIndexPath indexPathForRow:source inSection:0];
        [self tableView:tableView moveRowAtIndexPath:from toIndexPath:destination];
        [tableView moveRowAtIndexPath:from toIndexPath:destination];
    }
    [coordinator dropItem:item.dragItem toRowAtIndexPath:destination];
}
- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)source toIndexPath:(NSIndexPath *)destination {
    if (source.row<0 || destination.row<0 || (NSUInteger)source.row>=self.titles.count || (NSUInteger)destination.row>=self.titles.count) return;
    NSMutableArray *titles=[self.titles mutableCopy]; NSString *title=titles[source.row];
    [titles removeObjectAtIndex:source.row]; [titles insertObject:title atIndex:destination.row]; self.titles=titles;
    [self persist];
    for (UITableViewCell *cell in tableView.visibleCells) if ([cell.accessoryView isKindOfClass:UISwitch.class])
        cell.accessoryView.tag=(NSInteger)[self.titles indexOfObject:cell.textLabel.text];
}
- (void)addTitle {
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"添加按钮名称" message:@"输入分享栏中显示的完整文字。新增后默认移除，可随时打开开关恢复。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field){ field.placeholder=@"按钮名称"; field.clearButtonMode=UITextFieldViewModeWhileEditing; field.returnKeyType=UIReturnKeyDone; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"添加并移除" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
        NSString *title=[alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!title.length || [self.titles containsObject:title]) return;
        [self.customTitles addObject:title]; [self.hiddenTitles addObject:title];
        self.titles=[self.titles arrayByAddingObject:title];
        [self persist]; [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end
UIViewController *DyyinShareTextEditorController(NSString *key) { (void)key; return [DyyinShareTextEditor new]; }

@interface DyyinShareWrappingButton : UIButton
@end
@implementation DyyinShareWrappingButton
- (CGSize)intrinsicContentSize {
    CGSize base=[super intrinsicContentSize];
    CGFloat width=CGRectGetWidth(self.bounds);
    if (width<=0) width=CGRectGetWidth(self.superview.bounds);
    if (width>self.contentEdgeInsets.left+self.contentEdgeInsets.right) {
        CGSize text=[self.titleLabel sizeThatFits:CGSizeMake(width-self.contentEdgeInsets.left-self.contentEdgeInsets.right,CGFLOAT_MAX)];
        base.height=MAX(base.height,ceil(text.height)+self.contentEdgeInsets.top+self.contentEdgeInsets.bottom);
    }
    return base;
}
- (void)layoutSubviews {
    CGFloat before=self.titleLabel.preferredMaxLayoutWidth;
    self.titleLabel.preferredMaxLayoutWidth=MAX(0,CGRectGetWidth(self.bounds)-self.contentEdgeInsets.left-self.contentEdgeInsets.right);
    [super layoutSubviews];
    if (fabs(before-self.titleLabel.preferredMaxLayoutWidth)>.5) [self invalidateIntrinsicContentSize];
}
@end


// 作品解析「视频原画」点进去的画质选择面板：每档可下载 / 复制 URL
@interface DyyinShareQualityPicker : UIViewController
@property(nonatomic,copy) NSArray<NSDictionary *> *qualities;
@property(nonatomic,copy) void (^onDownload)(NSDictionary *quality);
@end
@implementation DyyinShareQualityPicker
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.overrideUserInterfaceStyle=DyyinInterfaceStyle();
    self.view.backgroundColor=[UIColor colorWithWhite:0 alpha:.38];
    UIControl *backdrop=[[UIControl alloc] initWithFrame:self.view.bounds];
    backdrop.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [backdrop addTarget:self action:@selector(closePicker) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:backdrop];
    UIView *card=[UIView new]; card.translatesAutoresizingMaskIntoConstraints=NO;
    card.backgroundColor=DyyinCardBackground(); card.layer.cornerRadius=24; card.layer.cornerCurve=kCACornerCurveContinuous; card.clipsToBounds=YES;
    card.layer.borderWidth=.5; card.layer.borderColor=[UIColor.separatorColor resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    [self.view addSubview:card];
    UILabel *title=[UILabel new]; title.text=@"选择视频画质"; title.textColor=UIColor.labelColor;
    title.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    title.translatesAutoresizingMaskIntoConstraints=NO; [card addSubview:title];
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem]; close.translatesAutoresizingMaskIntoConstraints=NO;
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    close.tintColor=UIColor.secondaryLabelColor; close.accessibilityLabel=@"关闭画质选择";
    [close addTarget:self action:@selector(closePicker) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:close];
    UIScrollView *scroll=[UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints=NO;
    scroll.showsVerticalScrollIndicator=YES; [card addSubview:scroll];
    UIStackView *stack=[UIStackView new]; stack.axis=UILayoutConstraintAxisVertical; stack.spacing=10;
    stack.translatesAutoresizingMaskIntoConstraints=NO; [scroll addSubview:stack];
    UIButton *cancel=[UIButton buttonWithType:UIButtonTypeSystem]; cancel.translatesAutoresizingMaskIntoConstraints=NO;
    [cancel setTitle:@"取消" forState:UIControlStateNormal];
    cancel.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    cancel.tintColor=UIColor.labelColor; cancel.backgroundColor=UIColor.secondarySystemFillColor;
    cancel.layer.cornerRadius=14;
    [cancel addTarget:self action:@selector(closePicker) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:cancel];
    for (NSUInteger i=0;i<self.qualities.count;i++) {
        NSDictionary *quality=self.qualities[i];
        UIView *row=[UIView new]; row.backgroundColor=UIColor.secondarySystemBackgroundColor;
        row.layer.cornerRadius=16; row.clipsToBounds=YES;
        if ([quality[@"original"] boolValue]) {
            row.layer.borderWidth=1.2;
            row.layer.borderColor=[DyyinAccent() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
        }
        UIStackView *content=[UIStackView new]; content.axis=UILayoutConstraintAxisHorizontal;
        content.alignment=UIStackViewAlignmentCenter; content.spacing=10;
        content.translatesAutoresizingMaskIntoConstraints=NO; [row addSubview:content];
        UIStackView *labels=[UIStackView new]; labels.axis=UILayoutConstraintAxisVertical; labels.spacing=4;
        UILabel *name=[UILabel new]; name.text=DyyinShareString(quality[@"name"]);
        name.textColor=UIColor.labelColor; name.numberOfLines=0;
        name.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        UILabel *detail=[UILabel new]; detail.text=DyyinShareString(quality[@"detail"]);
        detail.textColor=UIColor.secondaryLabelColor; detail.numberOfLines=0;
        detail.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        [labels addArrangedSubview:name]; [labels addArrangedSubview:detail];
        [labels setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        UIStackView *buttons=[UIStackView new]; buttons.axis=UILayoutConstraintAxisVertical; buttons.spacing=6;
        UIButton *download=[UIButton buttonWithType:UIButtonTypeSystem]; download.tag=(NSInteger)i;
        [download setTitle:@"下载" forState:UIControlStateNormal];
        download.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        download.tintColor=DyyinAccentForeground(); download.backgroundColor=DyyinAccent();
        download.layer.cornerRadius=10; download.contentEdgeInsets=UIEdgeInsetsMake(7,10,7,10);
        download.accessibilityLabel=[NSString stringWithFormat:@"下载%@",name.text];
        [download addTarget:self action:@selector(downloadQuality:) forControlEvents:UIControlEventTouchUpInside];
        UIButton *copy=[UIButton buttonWithType:UIButtonTypeSystem]; copy.tag=(NSInteger)i;
        [copy setTitle:@"复制 URL" forState:UIControlStateNormal];
        copy.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        copy.tintColor=DyyinAccent(); copy.backgroundColor=[DyyinAccent() colorWithAlphaComponent:.14];
        copy.layer.cornerRadius=10; copy.contentEdgeInsets=UIEdgeInsetsMake(7,10,7,10);
        copy.accessibilityLabel=[NSString stringWithFormat:@"复制%@ URL",name.text];
        [copy addTarget:self action:@selector(copyQuality:) forControlEvents:UIControlEventTouchUpInside];
        [buttons addArrangedSubview:download]; [buttons addArrangedSubview:copy];
        [buttons.widthAnchor constraintEqualToConstant:92].active=YES;
        [content addArrangedSubview:labels]; [content addArrangedSubview:buttons];
        [NSLayoutConstraint activateConstraints:@[
            [content.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:14],
            [content.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
            [content.topAnchor constraintEqualToAnchor:row.topAnchor constant:12],
            [content.bottomAnchor constraintEqualToAnchor:row.bottomAnchor constant:-12],
            [row.heightAnchor constraintGreaterThanOrEqualToConstant:72]]];
        [stack addArrangedSubview:row];
    }
    CGFloat screenHeight=CGRectGetHeight(UIScreen.mainScreen.bounds);
    CGFloat cardHeight=MIN(screenHeight*.84,134+74*(CGFloat)MAX((NSUInteger)1,self.qualities.count));
    NSLayoutConstraint *width=[card.widthAnchor constraintEqualToAnchor:self.view.widthAnchor constant:-32];
    width.priority=999;
    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        width,[card.widthAnchor constraintLessThanOrEqualToConstant:520],
        [card.heightAnchor constraintEqualToConstant:cardHeight],
        [title.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],
        [title.centerYAnchor constraintEqualToAnchor:close.centerYAnchor],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:close.leadingAnchor constant:-8],
        [close.topAnchor constraintEqualToAnchor:card.topAnchor constant:7],
        [close.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-7],
        [close.widthAnchor constraintEqualToConstant:44],[close.heightAnchor constraintEqualToConstant:44],
        [scroll.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [scroll.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [scroll.topAnchor constraintEqualToAnchor:card.topAnchor constant:58],
        [scroll.bottomAnchor constraintEqualToAnchor:cancel.topAnchor constant:-12],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [cancel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [cancel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [cancel.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
        [cancel.heightAnchor constraintEqualToConstant:44]]];
}
- (void)closePicker { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)copyQuality:(UIButton *)button {
    if (button.tag<0 || (NSUInteger)button.tag>=self.qualities.count) return;
    NSString *url=DyyinShareString(self.qualities[(NSUInteger)button.tag][@"url"]);
    if (!url.length) return;
    UIPasteboard.generalPasteboard.string=url; DyyinSuccessToast(@"已复制该画质 URL");
}
- (void)downloadQuality:(UIButton *)button {
    if (button.tag<0 || (NSUInteger)button.tag>=self.qualities.count) return;
    NSDictionary *quality=self.qualities[(NSUInteger)button.tag];
    void (^callback)(NSDictionary *)=self.onDownload;
    [self dismissViewControllerAnimated:YES completion:^{ if (callback) callback(quality); }];
}
@end

@interface DyyinShareParseCard:UIViewController <UIGestureRecognizerDelegate>
@property(nonatomic,strong) NSDictionary *data;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) UIView *card,*surface;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) NSLayoutConstraint *cardHeight;
@property(nonatomic,strong) UIStackView *dock;
@property(nonatomic,strong) NSArray<NSDictionary *> *mediaItems;
@property(nonatomic,strong) NSMutableArray<UIView *> *coloredViews;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *textColorViews;
@property(nonatomic,strong) NSMutableArray<void (^)(CGFloat)> *sizingBlocks;
@property(nonatomic,strong) NSMutableArray<UIStackView *> *mediaLayouts;
@property(nonatomic) CGFloat contentScale;
@property(nonatomic) NSInteger style;
@property(nonatomic) BOOL exactViews;
@property(nonatomic,strong) DyyinShareAvatarLoad *avatarLoad;
@end
@implementation DyyinShareParseCard
- (void)scaleFont:(UILabel *)label style:(UIFontTextStyle)style minimum:(CGFloat)minimum {
    label.font=[UIFont preferredFontForTextStyle:style];
    [self.sizingBlocks addObject:^(CGFloat scale) {
        UIFont *font=[UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:label.traitCollection];
        if ([style isEqualToString:UIFontTextStyleHeadline] || [style isEqualToString:UIFontTextStyleSubheadline]) {
            UIFontDescriptor *descriptor=[font.fontDescriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold];
            if (descriptor) font=[UIFont fontWithDescriptor:descriptor size:font.pointSize];
        }
        label.font=[font fontWithSize:MAX(minimum,font.pointSize*scale)];
    }];
}
// 文字分层（1.0.69）：主文字深色（系统 label，深浅色自适应）、次级/三级系统灰，
// 胶囊字体颜色只作点缀（accent 角色：关闭图标等），不再全卡染成胶囊色。
- (UIColor *)primaryTextColor { return UIColor.labelColor; }
- (UIColor *)secondaryTextColor { return UIColor.secondaryLabelColor; }
- (UIColor *)tertiaryTextColor { return UIColor.tertiaryLabelColor; }
- (UIColor *)accentTextColor { return DyyinCapsuleTextColor() ?: DyyinAccent(); }
- (UIColor *)textColorForRole:(NSString *)role {
    if ([role isEqualToString:@"secondary"]) return [self secondaryTextColor];
    if ([role isEqualToString:@"tertiary"]) return [self tertiaryTextColor];
    if ([role isEqualToString:@"onAccent"]) return DyyinAccentForeground();
    if ([role isEqualToString:@"accent"]) return [self accentTextColor];
    return [self primaryTextColor];
}
- (void)registerTextView:(UIView *)view role:(NSString *)role {
    if (!view) return;
    [self.textColorViews addObject:@{@"view":view,@"role":role ?: @"primary"}];
    [self refreshTextColors];
}
- (void)refreshTextColors {
    // 玻璃套用会把全部文字染成胶囊色，这里在其后恢复主/次/三级层次
    for (NSDictionary *entry in self.textColorViews) {
        UIView *view=entry[@"view"]; UIColor *color=[self textColorForRole:entry[@"role"]];
        if ([view isKindOfClass:UILabel.class]) ((UILabel *)view).textColor=color;
        else if ([view isKindOfClass:UIButton.class]) {
            UIButton *button=(UIButton *)view;
            if (button.currentImage && !button.currentTitle.length) button.tintColor=color;
            else { [button setTitleColor:color forState:UIControlStateNormal]; button.titleLabel.textColor=color; }
        }
    }
}
- (NSLayoutConstraint *)scaleConstraint:(NSLayoutConstraint *)constraint minimum:(CGFloat)minimum {
    CGFloat base=constraint.constant;
    [self.sizingBlocks addObject:^(CGFloat scale) {
        constraint.constant=base<0 ? -MAX(minimum,-base*scale) : MAX(minimum,base*scale);
    }];
    return constraint;
}
- (void)scaleInsets:(UIButton *)button value:(UIEdgeInsets)insets {
    button.contentEdgeInsets=insets;
    [self.sizingBlocks addObject:^(CGFloat scale) {
        button.contentEdgeInsets=UIEdgeInsetsMake(insets.top*scale,insets.left*scale,insets.bottom*scale,insets.right*scale);
        [button invalidateIntrinsicContentSize];
    }];
}
- (void)scaleSpacing:(UIStackView *)stack value:(CGFloat)spacing {
    stack.spacing=spacing;
    [self.sizingBlocks addObject:^(CGFloat scale) { stack.spacing=spacing*scale; }];
}
- (void)scaleRadius:(UIView *)view value:(CGFloat)radius {
    view.layer.cornerRadius=radius;
    [self.sizingBlocks addObject:^(CGFloat scale) { view.layer.cornerRadius=radius*scale; }];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.mediaItems=DyyinShareParserMediaItems(self.data);
    self.coloredViews=[NSMutableArray new]; self.sizingBlocks=[NSMutableArray new]; self.mediaLayouts=[NSMutableArray new]; self.textColorViews=[NSMutableArray new];
    self.style=MIN(2,MAX(0,(NSInteger)DyyinNumber(@"shareParser.style")));
    self.view.overrideUserInterfaceStyle=DyyinInterfaceStyle();
    self.view.backgroundColor=[UIColor colorWithWhite:0 alpha:.42];
    UIControl *backdrop=[[UIControl alloc] initWithFrame:self.view.bounds];
    backdrop.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    backdrop.isAccessibilityElement=NO;
    [backdrop addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:backdrop];
    self.card=[UIView new]; self.card.translatesAutoresizingMaskIntoConstraints=NO;
    [self scaleRadius:self.card value:self.style==1 ? 20 : 28];
    self.card.layer.shadowColor=UIColor.blackColor.CGColor; self.card.layer.shadowRadius=18;
    self.card.layer.shadowOpacity=.16; self.card.layer.shadowOffset=CGSizeMake(0,8);
    self.card.backgroundColor=UIColor.clearColor; self.card.layer.cornerCurve=kCACornerCurveContinuous;
    [self.view addSubview:self.card];
    self.surface=[UIView new]; self.surface.translatesAutoresizingMaskIntoConstraints=NO;
    self.surface.backgroundColor=DyyinCardBackground();
    // 不透明卡片：背景视频文字不透出；不透明度设置只在 .96~1 之间微调
    self.surface.alpha=MAX(.96,DyyinShareCardClamp(DyyinNumber(@"shareParser.opacity"),.65,1,.98));
    self.surface.clipsToBounds=YES; self.surface.layer.cornerCurve=kCACornerCurveContinuous;
    self.surface.layer.borderWidth=.5;
    self.surface.layer.borderColor=[UIColor.separatorColor resolvedColorWithTraitCollection:self.traitCollection].CGColor;
    [self scaleRadius:self.surface value:self.style==1 ? 20 : 28];
    [self.card addSubview:self.surface];
    [NSLayoutConstraint activateConstraints:@[[self.surface.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor],[self.surface.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor],[self.surface.topAnchor constraintEqualToAnchor:self.card.topAnchor],[self.surface.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor]]];
    if (self.style==2) {
        UIVisualEffectView *blur=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
        blur.translatesAutoresizingMaskIntoConstraints=NO; blur.clipsToBounds=YES;
        [self scaleRadius:blur value:28];
        [self.card insertSubview:blur belowSubview:self.surface];
        [NSLayoutConstraint activateConstraints:@[[blur.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor],[blur.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor],[blur.topAnchor constraintEqualToAnchor:self.card.topAnchor],[blur.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor]]];
    }
    UILabel *title=[UILabel new]; title.text=@"作品解析"; [self registerTextView:title role:@"primary"];
    [self scaleFont:title style:UIFontTextStyleHeadline minimum:15]; title.translatesAutoresizingMaskIntoConstraints=NO;
    title.adjustsFontSizeToFitWidth=YES; title.minimumScaleFactor=.75;
    [self.card addSubview:title];
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem]; close.translatesAutoresizingMaskIntoConstraints=NO;
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    close.backgroundColor=UIColor.tertiarySystemFillColor; close.layer.cornerRadius=18; close.clipsToBounds=YES;
    close.accessibilityLabel=@"关闭作品解析"; [self registerTextView:close role:@"accent"];
    [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [self.card addSubview:close];
    self.scroll=[UIScrollView new]; self.scroll.translatesAutoresizingMaskIntoConstraints=NO;
    self.scroll.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    self.scroll.showsVerticalScrollIndicator=YES; [self.card addSubview:self.scroll];
    self.stack=[UIStackView new]; self.stack.axis=UILayoutConstraintAxisVertical;
    [self scaleSpacing:self.stack value:8]; self.stack.translatesAutoresizingMaskIntoConstraints=NO;
    [self.scroll addSubview:self.stack];
    self.cardHeight=[self.card.heightAnchor constraintEqualToConstant:420];
    NSLayoutConstraint *width=[self.card.widthAnchor constraintEqualToAnchor:self.view.widthAnchor multiplier:DyyinShareCardClamp(DyyinNumber(@"shareParser.width"),.72,.94,.90)];
    width.priority=999;
    [NSLayoutConstraint activateConstraints:@[
        [self.card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],width,
        [self.card.widthAnchor constraintLessThanOrEqualToConstant:480],self.cardHeight,
        [self scaleConstraint:[title.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:20] minimum:0],
        [title.centerYAnchor constraintEqualToAnchor:close.centerYAnchor],
        [self scaleConstraint:[title.trailingAnchor constraintLessThanOrEqualToAnchor:close.leadingAnchor constant:-8] minimum:0],
        [self scaleConstraint:[close.topAnchor constraintEqualToAnchor:self.card.topAnchor constant:11] minimum:0],
        [self scaleConstraint:[close.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-14] minimum:0],
        [close.widthAnchor constraintEqualToConstant:36],[close.heightAnchor constraintEqualToConstant:36],
        [self scaleConstraint:[self.scroll.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:18] minimum:0],
        [self scaleConstraint:[self.scroll.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-18] minimum:0],
        [self scaleConstraint:[self.scroll.topAnchor constraintEqualToAnchor:self.card.topAnchor constant:52] minimum:48],
        [self.stack.leadingAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.leadingAnchor],
        [self.stack.trailingAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.trailingAnchor],
        [self.stack.topAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.topAnchor],
        [self.stack.bottomAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.bottomAnchor],
        [self.stack.widthAnchor constraintEqualToAnchor:self.scroll.frameLayoutGuide.widthAnchor]]];
    if (DyyinBool(@"shareParser.showVideo") && self.mediaItems.count>1) {
        self.dock=[self saveDock]; self.dock.translatesAutoresizingMaskIntoConstraints=NO; [self.card addSubview:self.dock];
        [NSLayoutConstraint activateConstraints:@[
            [self scaleConstraint:[self.dock.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:18] minimum:0],
            [self scaleConstraint:[self.dock.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-18] minimum:0],
            [self scaleConstraint:[self.dock.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor constant:-16] minimum:0],
            [self scaleConstraint:[self.scroll.bottomAnchor constraintEqualToAnchor:self.dock.topAnchor constant:-12] minimum:0]]];
    } else [self scaleConstraint:[self.scroll.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor constant:-16] minimum:0].active=YES;
    [self buildRows];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    DyyinApplyLiveEntryGlass(self.card,self.style==1 ? 20 : 28);
    // 玻璃只留描边/阴影/字体色跟随，卡面保持不透明
    self.surface.alpha=MAX(.96,DyyinShareCardClamp(DyyinNumber(@"shareParser.opacity"),.65,1,.98));
    self.surface.backgroundColor=DyyinCardBackground();
    self.surface.layer.borderColor=[UIColor.separatorColor resolvedColorWithTraitCollection:self.view.traitCollection].CGColor;
    [self refreshTextColors];
    CGFloat scale=DyyinShareCardScale(DyyinNumber(@"shareParser.width"),DyyinNumber(@"shareParser.height"));
    if (fabs(self.contentScale-scale)>.001) {
        self.contentScale=scale;
        for (void (^resize)(CGFloat) in self.sizingBlocks) resize(scale);
        [self.card setNeedsLayout]; [self.card layoutIfNeeded];
    }
    CGFloat width=MAX(1,CGRectGetWidth(self.card.bounds)-36*scale);
    for (UIStackView *row in self.mediaLayouts) {
        UIButton *save=(id)row.arrangedSubviews.lastObject;
        BOOL vertical=DyyinShareCardStacksDownload(width-26*scale,save.intrinsicContentSize.width,scale,UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory));
        row.axis=vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        row.alignment=vertical ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    }
    [self.stack layoutIfNeeded];
    CGSize fit=[self.stack systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    CGFloat dockHeight=self.dock ? [self.dock systemLayoutSizeFittingSize:CGSizeMake(width,0) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height+12*scale : 0;
    CGFloat chrome=MAX(48,52*scale)+12*scale+dockHeight;
    CGFloat height=DyyinShareCardHeight(fit.height,chrome,CGRectGetHeight(self.view.safeAreaLayoutGuide.layoutFrame),DyyinNumber(@"shareParser.height"));
    if (fabs(self.cardHeight.constant-height)>.5) self.cardHeight.constant=height;
    self.scroll.alwaysBounceVertical=fit.height>height-chrome+1;
    self.card.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:self.card.bounds cornerRadius:self.card.layer.cornerRadius].CGPath;
    for (UIView *view in self.coloredViews) {
        // 数据格统一中性底，不再每格一个彩虹色
        view.backgroundColor=UIColor.secondarySystemBackgroundColor;
        view.layer.borderColor=[UIColor.separatorColor resolvedColorWithTraitCollection:self.view.traitCollection].CGColor;
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous]; self.contentScale=0; [self.view setNeedsLayout];
}
- (void)close {
    if (!self.presentedViewController && !self.isBeingDismissed) [self dismissViewControllerAnimated:YES completion:nil];
}
- (UIStackView *)saveDock {
    UIButton *button=[DyyinShareWrappingButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:[NSString stringWithFormat:@"一键保存 %lu 项原画到相册",(unsigned long)self.mediaItems.count] forState:UIControlStateNormal];
    [self scaleFont:button.titleLabel style:UIFontTextStyleSubheadline minimum:13]; button.titleLabel.numberOfLines=0;
    button.titleLabel.lineBreakMode=NSLineBreakByWordWrapping;
    button.tintColor=DyyinAccentForeground(); button.backgroundColor=DyyinAccent(); [self scaleRadius:button value:16];
    [self registerTextView:button role:@"onAccent"];
    [self scaleInsets:button value:UIEdgeInsetsMake(13,14,13,14)]; [self scaleConstraint:[button.heightAnchor constraintGreaterThanOrEqualToConstant:48] minimum:44].active=YES;
    [button addTarget:self action:@selector(saveAllMedia) forControlEvents:UIControlEventTouchUpInside];
    return [[UIStackView alloc] initWithArrangedSubviews:@[button]];
}
- (void)saveAllMedia { [self saveMediaIndexes:nil]; }
- (void)saveMedia:(UIButton *)button { [self saveMediaIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)button.tag]]; }
- (void)saveMediaIndexes:(NSIndexSet *)indexes {
    if (DyyinShareDownloadMedia(self.data,indexes)) [self close];
}

- (NSString *)qualityDisplayName:(NSDictionary *)quality {
    NSString *name=@"";
    for (NSString *key in @[@"label",@"quality",@"level",@"resolution"]) {
        name=DyyinShareString(quality[key]);
        if (name.length) break;
    }
    if ([name containsString:@"_"]) {
        NSString *head=[name componentsSeparatedByString:@"_"].firstObject;
        double value=head.doubleValue;
        if (value>=2 && value<10) name=@"4K";
        else if (value>=360) name=[NSString stringWithFormat:@"%dP",(int)value];
    } else if (name.length && [name rangeOfCharacterFromSet:NSCharacterSet.letterCharacterSet].location==NSNotFound && name.doubleValue>=360) {
        name=[NSString stringWithFormat:@"%dP",(int)name.doubleValue];
    }
    if (!name.length) {
        double height=[quality[@"height"] doubleValue];
        if (height>=2160) name=@"4K";
        else if (height>=1440) name=@"1440P";
        else if (height>=1080) name=@"1080P";
        else if (height>=720) name=@"720P";
        else if (height>=480) name=@"480P";
        else if (height>0) name=[NSString stringWithFormat:@"%dP",(int)height];
        else name=[quality[@"original"] boolValue] ? @"原画" : @"视频画质";
    }
    if ([quality[@"original"] boolValue] && ![name containsString:@"原画"])
        name=[@"原画 · " stringByAppendingString:name];
    return name;
}
- (NSString *)qualityDisplayDetail:(NSDictionary *)quality name:(NSString *)name {
    NSMutableArray *parts=[NSMutableArray new];
    NSString *resolution=DyyinShareString(quality[@"resolution"]);
    if (resolution.length && ([resolution containsString:@"x"] || [resolution containsString:@"X"] || [resolution containsString:@"×"]) &&
        ![name containsString:resolution]) [parts addObject:resolution];
    NSString *size=DyyinShareString(quality[@"size"]);
    if (size.length) [parts addObject:[@"大小：" stringByAppendingString:size]];
    NSString *fps=DyyinShareString(quality[@"fps"]);
    if (fps.length) [parts addObject:[NSString stringWithFormat:@"帧率：%@%@",fps,[fps.lowercaseString containsString:@"fps"] ? @"" : @" fps"]];
    double bitrate=[quality[@"bitrate"] doubleValue];
    if (bitrate>=20000) [parts addObject:[NSString stringWithFormat:@"码率：%.0f kbps",bitrate/1000.0]];
    else if (bitrate>=100) [parts addObject:[NSString stringWithFormat:@"码率：%.0f kbps",bitrate]];
    else if (bitrate>0) [parts addObject:[NSString stringWithFormat:@"码率：%.2f Mbps",bitrate]];
    if (!parts.count) [parts addObject:@"点下载保存该档，或复制 URL"];
    return [parts componentsJoinedByString:@" · "];
}
- (NSArray<NSDictionary *> *)normalizedQualitiesForEntry:(NSDictionary *)entry {
    NSMutableArray *result=[NSMutableArray new];
    NSMutableSet *seen=[NSMutableSet new];
    NSArray *raw=[self.data[@"qualities"] isKindOfClass:NSArray.class] ? self.data[@"qualities"] : @[];
    for (id item in raw) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *quality=item;
        NSString *url=DyyinShareString(quality[@"url"]);
        if (!url.length || [seen containsObject:url]) continue;
        [seen addObject:url];
        NSString *name=[self qualityDisplayName:quality];
        [result addObject:@{@"name":name,@"detail":[self qualityDisplayDetail:quality name:name],
            @"url":url,@"original":@([quality[@"original"] boolValue]),
            @"height":@([quality[@"height"] doubleValue]),@"bitrate":@([quality[@"bitrate"] doubleValue]),
            @"size":DyyinShareString(quality[@"size"]),@"fps":DyyinShareString(quality[@"fps"])}];
    }
    NSString *current=DyyinShareString(entry[@"videoURL"]);
    if (current.length && ![seen containsObject:current]) {
        NSMutableDictionary *synthetic=[NSMutableDictionary dictionaryWithDictionary:@{
            @"label":@"原画",@"url":current,@"original":@YES,
            @"size":DyyinShareString(entry[@"size"]).length ? entry[@"size"] : DyyinShareString(self.data[@"size"]),
            @"fps":DyyinShareString(entry[@"fps"]).length ? entry[@"fps"] : DyyinShareString(self.data[@"fps"])}];
        NSString *name=[self qualityDisplayName:synthetic];
        [result addObject:@{@"name":name,@"detail":[self qualityDisplayDetail:synthetic name:name],
            @"url":current,@"original":@YES,@"height":@99999,@"bitrate":@0,
            @"size":DyyinShareString(synthetic[@"size"]),@"fps":DyyinShareString(synthetic[@"fps"])}];
    }
    [result sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        BOOL ao=[a[@"original"] boolValue],bo=[b[@"original"] boolValue];
        if (ao!=bo) return ao ? NSOrderedAscending : NSOrderedDescending;
        double ah=[a[@"height"] doubleValue],bh=[b[@"height"] doubleValue];
        if (fabs(ah-bh)>.5) return ah>bh ? NSOrderedAscending : NSOrderedDescending;
        double ab=[a[@"bitrate"] doubleValue],bb=[b[@"bitrate"] doubleValue];
        if (fabs(ab-bb)>.5) return ab>bb ? NSOrderedAscending : NSOrderedDescending;
        return NSOrderedSame;
    }];
    return [result copy];
}
- (void)downloadQuality:(NSDictionary *)quality entry:(NSDictionary *)entry {
    NSString *url=DyyinShareString(quality[@"url"]);
    if (!url.length) { DyyinToast(@"该画质没有可下载链接"); return; }
    NSMutableDictionary *modified=[self.data mutableCopy] ?: [NSMutableDictionary new];
    NSString *size=DyyinShareString(quality[@"size"]),*fps=DyyinShareString(quality[@"fps"]);
    modified[@"mediaItems"]=@[@{@"kind":@"video",@"imageURL":DyyinShareString(entry[@"imageURL"]),
        @"videoURL":url,@"index":@0,@"label":DyyinShareString(quality[@"name"]),
        @"size":size,@"fps":fps,@"level":DyyinShareString(quality[@"name"])}];
    modified[@"video"]=url;
    if (size.length) modified[@"size"]=size;
    if (fps.length) modified[@"fps"]=fps;
    if (DyyinShareDownloadMedia([modified copy],[NSIndexSet indexSetWithIndex:0])) [self close];
}
- (void)openQualityPickerForEntry:(NSDictionary *)entry {
    NSArray *qualities=[self normalizedQualitiesForEntry:entry];
    if (!qualities.count) { DyyinToast(@"暂未取得可选画质"); return; }
    DyyinShareQualityPicker *picker=[DyyinShareQualityPicker new];
    picker.qualities=qualities;
    __weak typeof(self) weakSelf=self;
    picker.onDownload=^(NSDictionary *quality) {
        typeof(self) strongSelf=weakSelf;
        if (strongSelf) [strongSelf downloadQuality:quality entry:entry];
    };
    picker.modalPresentationStyle=UIModalPresentationOverFullScreen;
    picker.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    [self presentViewController:picker animated:YES completion:nil];
}
- (void)openQualityPickerGesture:(UITapGestureRecognizer *)gesture {
    NSUInteger index=(NSUInteger)gesture.view.tag;
    if (index<self.mediaItems.count) [self openQualityPickerForEntry:self.mediaItems[index]];
}
- (void)openQualityPickerButton:(UIButton *)button {
    NSUInteger index=(NSUInteger)button.tag;
    if (index<self.mediaItems.count) [self openQualityPickerForEntry:self.mediaItems[index]];
}
- (void)saveMusic { if (DyyinShareDownloadMusic(self.data)) [self close]; }
- (void)saveAvatar { DyyinShareAvatarSave(self.data); }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [self.avatarLoad cancel]; self.avatarLoad=nil; }
- (void)styleCapsule:(UIView *)view tint:(UIColor *)tint {
    view.tintColor=tint; [self scaleRadius:view value:16]; view.layer.cornerCurve=kCACornerCurveContinuous;
    view.layer.borderWidth=.5; view.backgroundColor=UIColor.secondarySystemBackgroundColor;
    [self.coloredViews addObject:view];
}
// 数据格标题：小标签在上、数值在下（整行项为标签+数值），颜色分层跟随胶囊字体色
- (void)setChipTitle:(UIButton *)button label:(NSString *)label value:(NSString *)value stat:(BOOL)stat {
    NSMutableParagraphStyle *paragraph=[NSMutableParagraphStyle new];
    paragraph.lineSpacing=2; paragraph.alignment=NSTextAlignmentLeft;
    UIFont *labelFont=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    UIFont *valueFont=[UIFont preferredFontForTextStyle:stat ? UIFontTextStyleHeadline : UIFontTextStyleSubheadline];
    UIFontDescriptor *bold=[valueFont.fontDescriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold];
    if (bold) valueFont=[UIFont fontWithDescriptor:bold size:valueFont.pointSize];
    NSMutableAttributedString *text=[NSMutableAttributedString new];
    if (label.length) {
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:label attributes:@{
            NSFontAttributeName:labelFont,NSForegroundColorAttributeName:[self secondaryTextColor],NSParagraphStyleAttributeName:paragraph}]];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:(stat || value.length>18) ? @"\n" : @"  " attributes:@{NSParagraphStyleAttributeName:paragraph}]];
    }
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:value ?: @"" attributes:@{
        NSFontAttributeName:valueFont,NSForegroundColorAttributeName:[self primaryTextColor],NSParagraphStyleAttributeName:paragraph}]];
    [button setAttributedTitle:text forState:UIControlStateNormal];
    button.accessibilityLabel=label.length ? [NSString stringWithFormat:@"%@ %@",label,value ?: @""] : value;
}
- (UIButton *)chipButton:(NSDictionary *)item {
    NSString *value=DyyinShareString(item[@"value"]);
    BOOL stat=[item[@"stat"] boolValue];
    UIButton *button=[DyyinShareWrappingButton buttonWithType:UIButtonTypeSystem];
    NSRange colon=[value rangeOfString:@"："];
    if (colon.location!=NSNotFound && colon.location>0)
        [self setChipTitle:button label:[value substringToIndex:colon.location] value:[value substringFromIndex:colon.location+1] stat:stat];
    else [self setChipTitle:button label:@"" value:value stat:stat];
    button.titleLabel.numberOfLines=0; button.titleLabel.lineBreakMode=NSLineBreakByWordWrapping;
    button.titleLabel.textAlignment=NSTextAlignmentLeft;
    button.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeading;
    [button setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [self scaleInsets:button value:UIEdgeInsetsMake(8,12,8,12)];
    button.accessibilityValue=DyyinShareString(item[@"copy"]).length ? item[@"copy"] : value;
    button.accessibilityHint=[item[@"action"] isEqual:@"views"] ? @"切换精确与简写播放量" : @"轻点复制";
    [self styleCapsule:button tint:item[@"color"] ?: UIColor.systemBlueColor];
    [self scaleConstraint:[button.heightAnchor constraintGreaterThanOrEqualToConstant:stat ? 52 : 44] minimum:44].active=YES;
    [button addTarget:self action:[item[@"action"] isEqual:@"views"] ? @selector(toggleViews:) : @selector(copyChip:) forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (void)addChips:(NSArray<NSDictionary *> *)items {
    for (NSUInteger i=0; i<items.count; i++) {
        UIButton *first=[self chipButton:items[i]];
        if (!DyyinShareCardPairsChips([items[i][@"stat"] boolValue],i+1<items.count && [items[i+1][@"stat"] boolValue])) {
            [self.stack addArrangedSubview:first];
            continue;
        }
        UIButton *second=[self chipButton:items[++i]];
        UIStackView *row=[[UIStackView alloc] initWithArrangedSubviews:@[first,second]];
        row.axis=UILayoutConstraintAxisHorizontal;
        row.distribution=UIStackViewDistributionFillEqually;
        row.alignment=UIStackViewAlignmentFill;
        [self scaleSpacing:row value:8];
        [self.stack addArrangedSubview:row];
    }
}
- (NSString *)viewsText {
    NSString *value=DyyinShareString(self.data[self.exactViews ? @"viewsExact" : @"views"]);
    if (!value.length) value=DyyinShareString(self.data[self.exactViews ? @"views" : @"viewsExact"]);
    return DyyinShareParserDisplayCount(value,self.exactViews);
}
- (void)toggleViews:(UIButton *)button {
    self.exactViews=!self.exactViews; NSString *value=[self viewsText];
    [self setChipTitle:button label:@"播放量" value:value stat:NO]; button.accessibilityValue=value;
    [self.view setNeedsLayout];
}
- (void)copyChip:(UIButton *)button {
    if (!button.accessibilityValue.length) return;
    UIPasteboard.generalPasteboard.string=button.accessibilityValue; DyyinSuccessToast(@"已复制");
}
- (void)copyCapsule:(UITapGestureRecognizer *)gesture {
    NSString *url=gesture.view.accessibilityValue; if (!url.length) return;
    UIPasteboard.generalPasteboard.string=url; DyyinSuccessToast(@"已复制媒体 URL");
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    for (UIView *view=touch.view;view && view!=gesture.view;view=view.superview) if ([view isKindOfClass:UIControl.class]) return NO;
    return YES;
}
- (void)captionBlock:(NSString *)caption {
    if (!caption.length) return;
    UIButton *block=[DyyinShareWrappingButton buttonWithType:UIButtonTypeSystem];
    NSMutableParagraphStyle *paragraph=[NSMutableParagraphStyle new]; paragraph.lineSpacing=4;
    UIFont *headingFont=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    UIFontDescriptor *bold=[headingFont.fontDescriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold];
    if (bold) headingFont=[UIFont fontWithDescriptor:bold size:headingFont.pointSize];
    NSMutableAttributedString *text=[[NSMutableAttributedString alloc] initWithString:@"作品文案\n" attributes:@{
        NSFontAttributeName:headingFont,NSForegroundColorAttributeName:[self secondaryTextColor],NSParagraphStyleAttributeName:paragraph}];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:caption attributes:@{
        NSFontAttributeName:[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline],
        NSForegroundColorAttributeName:[self primaryTextColor],NSParagraphStyleAttributeName:paragraph}]];
    [block setAttributedTitle:text forState:UIControlStateNormal];
    block.titleLabel.numberOfLines=0; block.titleLabel.lineBreakMode=NSLineBreakByWordWrapping;
    block.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeading;
    [self scaleInsets:block value:UIEdgeInsetsMake(10,12,10,12)]; block.accessibilityValue=caption;
    block.accessibilityLabel=[@"作品文案 " stringByAppendingString:caption];
    block.accessibilityHint=@"轻点复制作品文案";
    [self styleCapsule:block tint:UIColor.systemPinkColor];
    [block addTarget:self action:@selector(copyChip:) forControlEvents:UIControlEventTouchUpInside];
    [self.stack addArrangedSubview:block];
}
- (void)addMediaCapsule:(NSString *)url heading:(NSString *)heading detail:(NSString *)detail index:(NSUInteger)index music:(BOOL)music qualityPicker:(BOOL)qualityPicker tint:(UIColor *)tint {
    if (!url.length) return;
    UIView *item=[UIView new]; item.accessibilityValue=url; item.tag=(NSInteger)index;
    item.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",heading,detail];
    item.accessibilityHint=qualityPicker ? @"轻点选择视频画质下载或复制 URL" : @"轻点胶囊复制 URL，点下载按钮保存";
    [self styleCapsule:item tint:tint];
    UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:qualityPicker ? @selector(openQualityPickerGesture:) : @selector(copyCapsule:)]; tap.delegate=self; [item addGestureRecognizer:tap];
    UIStackView *content=[UIStackView new]; content.axis=UILayoutConstraintAxisHorizontal;
    content.alignment=UIStackViewAlignmentCenter; [self scaleSpacing:content value:10]; content.distribution=UIStackViewDistributionFill; content.translatesAutoresizingMaskIntoConstraints=NO;
    UIStackView *labels=[UIStackView new]; labels.axis=UILayoutConstraintAxisVertical; [self scaleSpacing:labels value:3];
    UILabel *title=[UILabel new]; title.text=heading; title.numberOfLines=0;
    [self scaleFont:title style:UIFontTextStyleSubheadline minimum:13]; [self registerTextView:title role:@"primary"];
    UILabel *subtitle=[UILabel new]; subtitle.text=detail; subtitle.numberOfLines=2;
    subtitle.lineBreakMode=NSLineBreakByWordWrapping;
    [self scaleFont:subtitle style:UIFontTextStyleFootnote minimum:11]; [self registerTextView:subtitle role:@"secondary"];
    UILabel *hint=[UILabel new]; hint.text=qualityPicker ? @"点按选择画质 · 下载 / 复制 URL" : @"点按胶囊复制 URL"; hint.numberOfLines=1; hint.adjustsFontSizeToFitWidth=YES; hint.minimumScaleFactor=.8;
    [self scaleFont:hint style:UIFontTextStyleCaption2 minimum:10]; [self registerTextView:hint role:@"tertiary"];
    [labels addArrangedSubview:title]; [labels addArrangedSubview:subtitle]; [labels addArrangedSubview:hint];
    [labels setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIButton *save=[DyyinShareWrappingButton buttonWithType:UIButtonTypeSystem]; save.tag=(NSInteger)index;
    save.titleLabel.numberOfLines=1; save.titleLabel.lineBreakMode=NSLineBreakByClipping; save.titleLabel.adjustsFontSizeToFitWidth=YES; save.titleLabel.minimumScaleFactor=.85;
    [save setTitle:music ? @"下载音乐" : (qualityPicker ? @"选画质" : @"保存原画") forState:UIControlStateNormal];
    [self scaleFont:save.titleLabel style:UIFontTextStyleFootnote minimum:12];
    save.tintColor=DyyinAccentForeground(); [save setTitleColor:DyyinAccentForeground() forState:UIControlStateNormal];
    save.backgroundColor=DyyinAccent(); [self scaleRadius:save value:12]; save.layer.cornerCurve=kCACornerCurveContinuous;
    [self registerTextView:save role:@"onAccent"];
    [self scaleInsets:save value:UIEdgeInsetsMake(10,14,10,14)]; save.accessibilityLabel=music ? @"下载背景音乐 MP3" : heading;
    [save.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES;
    [save.widthAnchor constraintGreaterThanOrEqualToConstant:74].active=YES;
    [save setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [save setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [save addTarget:self action:music ? @selector(saveMusic) : (qualityPicker ? @selector(openQualityPickerButton:) : @selector(saveMedia:)) forControlEvents:UIControlEventTouchUpInside];
    [content addArrangedSubview:labels]; [content addArrangedSubview:save]; [item addSubview:content]; [self.mediaLayouts addObject:content];
    [NSLayoutConstraint activateConstraints:@[[self scaleConstraint:[content.leadingAnchor constraintEqualToAnchor:item.leadingAnchor constant:12] minimum:0],
        [self scaleConstraint:[content.trailingAnchor constraintEqualToAnchor:item.trailingAnchor constant:-12] minimum:0],
        [self scaleConstraint:[content.topAnchor constraintEqualToAnchor:item.topAnchor constant:12] minimum:0],
        [self scaleConstraint:[content.bottomAnchor constraintEqualToAnchor:item.bottomAnchor constant:-12] minimum:0],
        [self scaleConstraint:[item.heightAnchor constraintGreaterThanOrEqualToConstant:84] minimum:0]]];
    [self.stack addArrangedSubview:item];
}
- (void)buildRows {
    NSDictionary *data=self.data;
    NSString *author=DyyinShareString(data[@"author"]),*avatar=DyyinShareString(data[@"avatar"]);
    if (DyyinBool(@"shareParser.showAuthor") && (author.length || avatar.length)) {
        UIStackView *identity=[UIStackView new]; identity.axis=UILayoutConstraintAxisHorizontal;
        [self scaleSpacing:identity value:10]; identity.alignment=UIStackViewAlignmentCenter;
        if (avatar.length && DyyinBool(@"shareParser.showAvatar")) {
            UIImageView *portrait=[UIImageView new]; portrait.translatesAutoresizingMaskIntoConstraints=NO;
            [self scaleRadius:portrait value:22]; portrait.clipsToBounds=YES; portrait.contentMode=UIViewContentModeScaleAspectFill;
            portrait.backgroundColor=UIColor.tertiarySystemFillColor;
            portrait.layer.borderWidth=.5;
            portrait.layer.borderColor=[UIColor.separatorColor resolvedColorWithTraitCollection:self.traitCollection].CGColor;
            [self scaleConstraint:[portrait.widthAnchor constraintEqualToConstant:44] minimum:40].active=YES; [self scaleConstraint:[portrait.heightAnchor constraintEqualToConstant:44] minimum:40].active=YES;
            [portrait setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [identity addArrangedSubview:portrait];
            portrait.userInteractionEnabled=YES; portrait.isAccessibilityElement=YES;
            portrait.accessibilityLabel=@"作者头像"; portrait.accessibilityHint=@"轻点保存到相册"; portrait.accessibilityTraits=UIAccessibilityTraitButton;
            [portrait addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(saveAvatar)]];
            self.avatarLoad=[DyyinShareAvatarLoad preview:self.data imageView:portrait];
        }
        UIStackView *identityText=[UIStackView new]; identityText.axis=UILayoutConstraintAxisVertical;
        [self scaleSpacing:identityText value:3]; identityText.alignment=UIStackViewAlignmentLeading;
        [identityText setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        UIButton *name=[DyyinShareWrappingButton buttonWithType:UIButtonTypeSystem]; [name setTitle:author.length ? author : @"作品作者" forState:UIControlStateNormal];
        [self scaleFont:name.titleLabel style:UIFontTextStyleHeadline minimum:15]; [self registerTextView:name role:@"primary"];
        name.titleLabel.numberOfLines=0; name.titleLabel.lineBreakMode=NSLineBreakByWordWrapping; name.titleLabel.textAlignment=NSTextAlignmentLeft;
        name.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeading; name.contentEdgeInsets=UIEdgeInsetsZero;
        name.accessibilityValue=author; name.accessibilityHint=@"轻点复制昵称";
        [name addTarget:self action:@selector(copyChip:) forControlEvents:UIControlEventTouchUpInside];
        UILabel *authorHint=[UILabel new]; authorHint.text=author.length ? @"作者 · 点按复制昵称" : @"作者";
        [self scaleFont:authorHint style:UIFontTextStyleCaption1 minimum:10]; [self registerTextView:authorHint role:@"secondary"];
        [identityText addArrangedSubview:name]; [identityText addArrangedSubview:authorHint];
        [identity addArrangedSubview:identityText];
        [self.stack addArrangedSubview:identity];
    }
    NSMutableArray *chips=[NSMutableArray new];
    if (DyyinBool(@"shareParser.showViews") && [self viewsText].length) [chips addObject:@{@"value":[NSString stringWithFormat:@"播放量：%@",[self viewsText]],@"color":UIColor.systemOrangeColor,@"action":@"views"}];
    for (NSArray *field in @[
        @[@"likes",@"shareParser.showLikes",@"点赞数",UIColor.systemRedColor],
        @[@"comments",@"shareParser.showComments",@"评论数",UIColor.systemBlueColor],
        @[@"favorites",@"shareParser.showFavorites",@"收藏数",UIColor.systemOrangeColor],
        @[@"shares",@"shareParser.showShares",@"分享数",UIColor.systemTealColor],
        @[@"downloads",@"shareParser.showDownloads",@"下载数",UIColor.systemIndigoColor],
        @[@"recommendations",@"shareParser.showRecommendations",@"推荐数",UIColor.systemPinkColor]]) {
        NSString *value=DyyinShareString(data[field[0]]);
        if (value.length && DyyinBool(field[1])) [chips addObject:@{@"value":[NSString stringWithFormat:@"%@：%@",field[2],value],@"copy":value,@"color":field[3],@"stat":@YES}];
    }
    if (DyyinBool(@"shareParser.showDate") && DyyinShareString(data[@"date"]).length) [chips addObject:@{@"value":[@"发布时间：" stringByAppendingString:data[@"date"]],@"copy":data[@"date"],@"color":UIColor.systemPurpleColor}];
    if (DyyinBool(@"shareParser.showIP") && DyyinShareString(data[@"ip"]).length) [chips addObject:@{@"value":[@"发布 IP 属地：" stringByAppendingString:data[@"ip"]],@"copy":data[@"ip"],@"color":UIColor.systemTealColor}];
    if (DyyinBool(@"shareParser.showBio") && DyyinShareString(data[@"bio"]).length) [chips addObject:@{@"value":[@"作者简介：" stringByAppendingString:data[@"bio"]],@"copy":data[@"bio"],@"color":UIColor.systemIndigoColor}];
    [self addChips:chips];
    if (DyyinBool(@"shareParser.showCaption")) [self captionBlock:DyyinShareString(data[@"caption"])];
    if (DyyinBool(@"shareParser.showVideo")) for (NSUInteger index=0;index<self.mediaItems.count;index++) {
        NSDictionary *entry=self.mediaItems[index]; NSString *kind=DyyinShareString(entry[@"kind"]);
        BOOL live=[kind isEqual:@"live"],video=[kind isEqual:@"video"];
        NSString *url=DyyinShareString(entry[live || video ? @"videoURL" : @"imageURL"]);
        NSString *heading=video ? @"视频原画" : [NSString stringWithFormat:@"第 %lu 张 · %@原画",(unsigned long)index+1,live ? @"实况" : @"图片"];
        NSMutableArray *details=[NSMutableArray arrayWithObject:live ? @"照片 + 动态视频" : @"原画"];
        NSString *size=live ? @"" : DyyinShareString(entry[@"size"]); if (!size.length && video) size=DyyinShareString(data[@"size"]);
        NSString *fps=DyyinShareString(entry[@"fps"]); if (!fps.length && video) fps=DyyinShareString(data[@"fps"]);
        if (size.length) [details addObject:[@"大小：" stringByAppendingString:size]];
        if (fps.length) [details addObject:[NSString stringWithFormat:@"帧率：%@%@",fps,[fps.lowercaseString containsString:@"fps"] ? @"" : @" fps"]];
        if (video && [details containsObject:@"原画"]) {
            NSUInteger qualityCount=[self.data[@"qualities"] isKindOfClass:NSArray.class] ? [self.data[@"qualities"] count] : 0;
            if (qualityCount>1) details[0]=[NSString stringWithFormat:@"原画 · 共 %lu 档可选",(unsigned long)qualityCount];
        }
        [self addMediaCapsule:url heading:heading detail:[details componentsJoinedByString:@" · "] index:index music:NO qualityPicker:video tint:live ? UIColor.systemPurpleColor : UIColor.systemBlueColor];
    }
    if (DyyinBool(@"shareParser.showMusic")) {
        NSString *url=DyyinShareString(data[@"music"]),*name=DyyinShareString(data[@"musicName"]);
        if (url.length) [self addMediaCapsule:url heading:@"背景音乐" detail:name.length ? name : @"MP3 音频" index:0 music:YES qualityPicker:NO tint:UIColor.systemIndigoColor];
    }
}
@end

static BOOL DyyinSharePanelClass(id object) {
    for (NSString *name in @[@"AWESharePanelViewController",@"AWESharePanelContainerViewController",@"AWESharePanelController"]) {
        Class cls=NSClassFromString(name); if (cls && [object isKindOfClass:cls]) return YES;
    }
    return NO;
}
static UIViewController *DyyinShareOriginController(id component) {
    id host=DyyinShareRead(DyyinShareRead(component,@"context"),@"hostViewController");
    if (DyyinSharePanelClass(host)) return host;
    UIView *view=DyyinShareRead(component,@"componentView"); NSUInteger depth=0;
    for (UIResponder *responder=view;responder && depth++<64;responder=responder.nextResponder) {
        if (![responder isKindOfClass:UIViewController.class]) continue;
        NSUInteger parents=0;
        for (UIViewController *controller=(id)responder;controller && parents++<24;controller=controller.parentViewController)
            if (DyyinSharePanelClass(controller)) return controller;
    }
    return nil;
}

static BOOL DyyinShareHasData(NSDictionary *data) {
    if (DyyinShareParserMediaItems(data).count) return YES;
    for (NSString *key in @[@"author",@"avatar",@"bio",@"video",@"music",@"musicName",@"caption",@"views",@"viewsExact",@"date",@"ip",@"likes",@"comments",@"favorites",@"shares",@"downloads",@"recommendations"])
        if (DyyinShareString(data[key]).length) return YES;
    return NO;
}

static void DyyinShareShowResult(UIViewController *host,NSDictionary *result,NSUInteger generation) {
    NSCAssert(NSThread.isMainThread,@"Share presentation must use main queue");
    if (generation!=DyyinShareParseGeneration) return;
    if (!DyyinShareHasData(result)) { DyyinShowToast(@"share.parse",@"接口未返回可显示的作品资料",NO,NO); return; }
    UIViewController *top=DyyinTopController();
    BOOL sameHost=NO;
    for (UIViewController *parent=host;parent;parent=parent.parentViewController) if (parent==top) { sameHost=YES; break; }
    for (UIViewController *parent=top;parent;parent=parent.parentViewController) if (parent==host) { sameHost=YES; break; }
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || !host.viewIfLoaded.window ||
        !sameHost || top.presentedViewController || top.isBeingDismissed) {
        DyyinShowToast(@"share.parse",[result[@"source"] hasPrefix:@"daily:"] ? @"请从日常作品分享栏重新打开解析" : @"解析完成，结果已缓存；可从该作品分享栏再次打开",NO,YES); return;
    }
    DyyinShareParseCard *card=[DyyinShareParseCard new]; card.data=result;
    card.modalPresentationStyle=UIModalPresentationOverFullScreen; card.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    [top presentViewController:card animated:YES completion:^{
        DyyinShowToast(@"share.parse",@"解析成功",NO,YES);
        UIImpactFeedbackGenerator *feedback=[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight]; [feedback impactOccurred];
    }];
}

static void DyyinSharePresent(UIViewController *panel,id context) {
    NSCAssert(NSThread.isMainThread,@"Share parsing must start on main queue");
    id share=DyyinShareRead(context,@"shareContext") ?: context;
    id aweme=DyyinShareRead(share,@"aweme");
    if (!aweme) aweme=DyyinShareRead(share,@"awemeInfo");
    if (!aweme) aweme=DyyinShareRead(share,@"model");
    NSUInteger generation=++DyyinShareParseGeneration;
    [DyyinShareActiveTask cancel]; DyyinShareActiveTask=nil;
    UIViewController *host=panel.presentingViewController;
    if (!host) { id from=DyyinShareRead(share,@"fromVC"); if ([from isKindOfClass:UIViewController.class]) host=from; }
    if (!host) { id root=DyyinShareRead(panel,@"rootViewController"); if ([root isKindOfClass:UIViewController.class]) host=root; }
    if (!host) host=panel.parentViewController;
    if (!host) { DyyinShowToast(@"share.parse",@"暂未取得作品界面，请重新打开分享栏",NO,NO); return; }
    if (DyyinShareParserIsDailyWork(aweme)) {
        NSDictionary *media=DyyinShareParserDailyMedia(aweme);
        if (!DyyinShareHasData(media)) {
            DyyinShowToast(@"share.parse",@"尚未取得日常作品资料，请播放后重试",NO,NO); return;
        }
        __weak UIViewController *dailyHost=host;
        dispatch_block_t show=^{
            dispatch_async(dispatch_get_main_queue(),^{
                if (generation==DyyinShareParseGeneration) DyyinShareShowResult(dailyHost,media,generation);
            });
        };
        SEL dismiss=NSSelectorFromString(@"dismissAnimated:completion:");
        if (DyyinShareCanDismiss(panel,dismiss)) ((void(*)(id,SEL,BOOL,id))objc_msgSend)(panel,dismiss,YES,[show copy]);
        else if (panel.presentingViewController) [panel dismissViewControllerAnimated:YES completion:show];
        else show();
        return;
    }
    if (!DyyinShareParserAllowsExternalParsing(aweme)) {
        DyyinShowToast(@"share.parse",@"当前作品明确非公开或受限，未发送至外部解析器",NO,NO); return;
    }
    NSString *url=DyyinShareString(DyyinShareRead(aweme,@"shareURL"));
    if (!url.length) url=DyyinShareString(DyyinShareRead(DyyinShareRead(aweme,@"shareInfo"),@"shareUrl"));
    NSURL *shareURL=[NSURL URLWithString:url];
    if (![@[@"http",@"https"] containsObject:shareURL.scheme.lowercaseString] || !shareURL.host.length) {
        DyyinShowToast(@"share.parse",@"未获取到当前作品链接",NO,NO); return;
    }
    NSString *endpoint=[DyyinShareParserEndpoint() stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet]; // 公开源码默认接口为空，需填写自定义接口
    NSCharacterSet *unreserved=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"];
    NSString *encoded=[url stringByAddingPercentEncodingWithAllowedCharacters:unreserved] ?: @"";
    // Any custom endpoint shape: {url}/{{url}}/%s placeholder, trailing
    // "param=", trailing ?/&, an existing query, or a bare base address.
    NSString *requestText=nil;
    if ([endpoint containsString:@"{{url}}"])
        requestText=[endpoint stringByReplacingOccurrencesOfString:@"{{url}}" withString:encoded];
    else if ([endpoint containsString:@"{url}"])
        requestText=[endpoint stringByReplacingOccurrencesOfString:@"{url}" withString:encoded];
    else if ([endpoint containsString:@"%s"])
        requestText=[endpoint stringByReplacingOccurrencesOfString:@"%s" withString:encoded];
    else if ([endpoint hasSuffix:@"="])
        requestText=[endpoint stringByAppendingString:encoded];
    else if ([endpoint hasSuffix:@"?"] || [endpoint hasSuffix:@"&"])
        requestText=[endpoint stringByAppendingFormat:@"url=%@",encoded];
    else if ([endpoint containsString:@"?"])
        requestText=[endpoint stringByAppendingFormat:@"&url=%@",encoded];
    else if (endpoint.length)
        requestText=[endpoint stringByAppendingFormat:@"?url=%@",encoded];
    NSURL *requestURL=requestText.length ? [NSURL URLWithString:requestText] : nil;
    if (!requestURL || ![@[@"http",@"https"] containsObject:requestURL.scheme.lowercaseString] || !requestURL.host.length) {
        DyyinShowToast(@"share.parse",@"解析接口地址无效",NO,NO); return;
    }
    NSString *cacheKey=DyyinShareCacheKey(endpoint,url);
    __weak UIViewController *weakHost=host;
    DyyinShowToast(@"share.parse",@"正在解析作品…",YES,NO);
    dispatch_block_t begin=^{
        dispatch_async(dispatch_get_main_queue(),^{
            if (generation!=DyyinShareParseGeneration) return;
            if (!DyyinShareParserAllowsExternalParsing(aweme)) {
                DyyinShowToast(@"share.parse",@"作品可见性已变化，已停止外部解析；请重新打开分享栏",NO,NO); return;
            }
            NSDictionary *cached=DyyinShareCached(cacheKey);
            if (cached) {
                cached=DyyinShareParserApplyingPostMetadata(cached,aweme);
                DyyinShareSave(cacheKey,cached);
                DyyinShareShowResult(weakHost,cached,generation);
                return;
            }
            NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:requestURL cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
            DyyinShareActiveTask=[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *bytes,NSURLResponse *response,NSError *error) {
                NSHTTPURLResponse *http=[response isKindOfClass:NSHTTPURLResponse.class] ? (id)response : nil;
                id json=bytes.length<=4*1024*1024 ? [NSJSONSerialization JSONObjectWithData:bytes ?: [NSData data] options:NSJSONReadingFragmentsAllowed error:nil] : nil;
                // Plain-text / JSONP / HTML responses: hand the raw body to the
                // generic mapper, which extracts media links from any shape.
                if (!json && bytes.length && bytes.length<=4*1024*1024)
                    json=[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
                NSDictionary *mapped=DyyinShareParserMappedResult(json,url);
                dispatch_async(dispatch_get_main_queue(),^{
                    NSDictionary *enriched=DyyinShareParserApplyingPostMetadata(mapped,aweme);
                    if (generation!=DyyinShareParseGeneration) return;
                    DyyinShareActiveTask=nil;
                    if (!DyyinShareParserAllowsExternalParsing(aweme)) {
                        DyyinShowToast(@"share.parse",@"作品可见性已变化，未缓存外部解析结果",NO,NO); return;
                    }
                    if (error || !http || http.statusCode<200 || http.statusCode>=300 || !DyyinShareHasData(enriched)) {
                        NSString *apiMessage=DyyinShareParserErrorMessage(json);
                        NSString *message=error.localizedDescription ?: (apiMessage.length ? apiMessage :
                            (http && (http.statusCode<200 || http.statusCode>=300) ?
                            [NSString stringWithFormat:@"解析服务返回 HTTP %ld",(long)http.statusCode] : @"解析未返回有效作品数据"));
                        DyyinShowToast(@"share.parse",message,NO,NO); return;
                    }
                    DyyinShareSave(cacheKey,enriched);
                    DyyinShareShowResult(weakHost,enriched,generation);
                });
            }];
            [DyyinShareActiveTask resume];
        });
    };
    SEL dismiss=NSSelectorFromString(@"dismissAnimated:completion:");
    if (DyyinShareCanDismiss(panel,dismiss)) ((void(*)(id,SEL,BOOL,id))objc_msgSend)(panel,dismiss,YES,[begin copy]);
    else if (panel.presentingViewController) [panel dismissViewControllerAnimated:YES completion:begin];
    else begin();
}

static id DyyinShareCustomModelAtIndex(id component,id collection,NSIndexPath *indexPath) {
    if (![indexPath isKindOfClass:NSIndexPath.class] || indexPath.section!=0 || indexPath.item<0) return nil;
    if (!DyyinShareParserModel && !DyyinShareOriginalModel) return nil;
    NSArray *collections=DyyinShareRead(component,@"collectionViewList");
    if (![collections isKindOfClass:NSArray.class]) return nil;
    NSUInteger row=[collections indexOfObjectIdenticalTo:collection];
    NSArray *rows=DyyinShareRead(DyyinShareComponentManager(component),@"dataSource");
    if (![rows isKindOfClass:NSArray.class] || row>=rows.count || ![rows[row] isKindOfClass:NSArray.class]) return nil;
    NSArray *items=rows[row];
    if ((NSUInteger)indexPath.item>=items.count) return nil;
    id model=items[indexPath.item];
    return (model==DyyinShareParserModel || model==DyyinShareOriginalModel) ? model : nil;
}
static double DyyinShareAdapterMetric(id component,NSUInteger scene,double fallback) {
    id adapter=DyyinShareRead(DyyinShareRead(component,@"context"),@"bigFontAdapter");
    SEL selector=NSSelectorFromString(@"valueInScene:");
    NSMethodSignature *signature=[adapter methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,@encode(double)) || strcmp([signature getArgumentTypeAtIndex:2],@encode(NSUInteger))) return fallback;
    double value=((double(*)(id,SEL,NSUInteger))objc_msgSend)(adapter,selector,scene);
    return isfinite(value) && value>=8 && value<=96 ? value : fallback;
}
static UIUserInterfaceStyle DyyinShareHostStyle(id component,UICollectionView *collection) {
    id manager=DyyinShareComponentManager(component);
    for (id row in DyyinShareOriginalRows(manager,nil)) if ([row isKindOfClass:NSArray.class])
        for (id model in row) {
            id value=DyyinShareRead(model,@"preferTheme"); NSString *theme=[value isKindOfClass:NSString.class] ? [value lowercaseString] : @"";
            if ([theme isEqual:@"dark"]) return UIUserInterfaceStyleDark;
            if ([theme isEqual:@"light"]) return UIUserInterfaceStyleLight;
        }
    for (UIView *view=collection; view; view=view.superview) {
        UIColor *color=[view.backgroundColor resolvedColorWithTraitCollection:view.traitCollection];
        CGFloat r=0,g=0,b=0,a=0;
        if ([color getRed:&r green:&g blue:&b alpha:&a] && a>.85)
            return .2126*r+.7152*g+.0722*b<.5 ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    }
    return collection.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
}
static void DyyinShareOpenParser(id component) {
    UIViewController *panel=DyyinShareOriginController(component);
    id context=DyyinShareRead(component,@"context");
    if (!DyyinShareRead(context,@"shareContext")) context=DyyinShareRead(panel,@"currentShareContext") ?: context;
    DyyinSharePresent(panel,context);
}
// 分享栏「原画播放」：点按关分享栏，弹画质选档面板（各档/当前标记/最高档原画）
static void DyyinShareToggleOriginal(id component) {
    UIViewController *panel=DyyinShareOriginController(component);
    id context=DyyinShareRead(component,@"context");
    if (!DyyinShareRead(context,@"shareContext")) context=DyyinShareRead(panel,@"currentShareContext") ?: context;
    UIViewController *host=panel.presentingViewController;
    if (!host) { id from=DyyinShareRead(DyyinShareRead(context,@"shareContext") ?: context,@"fromVC"); if ([from isKindOfClass:UIViewController.class]) host=from; }
    if (!host) host=panel.parentViewController;
    __weak UIViewController *weakHost=host;
    id hint=context ?: component;
    dispatch_block_t show=^{ DyyinOriginalShowQualityPanel(weakHost,hint); };
    SEL dismiss=NSSelectorFromString(@"dismissAnimated:completion:");
    if (panel && DyyinShareCanDismiss(panel,dismiss)) ((void(*)(id,SEL,BOOL,id))objc_msgSend)(panel,dismiss,YES,[show copy]);
    else if (panel.presentingViewController) [panel dismissViewControllerAnimated:YES completion:show];
    else show();
}
@interface DyyinShareParseEntryCell : UICollectionViewCell
@property(nonatomic,strong) UIView *circle;
@property(nonatomic,strong) UIImageView *icon;
@property(nonatomic,strong) UILabel *titleLabel;
@property(nonatomic,weak) id component;
@property(nonatomic,weak) UICollectionView *collection;
@property(nonatomic,copy) NSArray *renderKey;
@property(nonatomic,strong) UIFont *neighborFont;
@property(nonatomic) CGFloat neighborFontSize;
@property(nonatomic,copy) NSString *entryTitle;
@property(nonatomic) BOOL entryActive;
- (void)configure:(id)component collection:(UICollectionView *)collection title:(NSString *)title active:(BOOL)active;
@end
@implementation DyyinShareParseEntryCell
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.backgroundColor=UIColor.clearColor; self.contentView.backgroundColor=UIColor.clearColor;
    self.circle=[UIView new]; self.circle.clipsToBounds=YES;
    self.icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sparkles" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold]]];
    self.entryTitle=@"解析作品"; self.entryActive=YES;
    self.icon.contentMode=UIViewContentModeScaleAspectFit;
    self.titleLabel=[UILabel new]; self.titleLabel.text=@"解析作品"; self.titleLabel.textAlignment=NSTextAlignmentCenter;
    self.titleLabel.numberOfLines=1; self.titleLabel.adjustsFontSizeToFitWidth=YES; self.titleLabel.minimumScaleFactor=.8;
    [self.contentView addSubview:self.circle]; [self.circle addSubview:self.icon]; [self.contentView addSubview:self.titleLabel];
    self.isAccessibilityElement=YES; self.accessibilityLabel=@"解析作品"; self.accessibilityHint=@"解析当前作品";
    return self;
}
- (void)configure:(id)component collection:(UICollectionView *)collection title:(NSString *)title active:(BOOL)active {
    BOOL same=self.component==component && self.collection==collection &&
        [self.entryTitle isEqual:title] && self.entryActive==active;
    self.component=component; self.collection=collection; self.entryTitle=title; self.entryActive=active;
    self.titleLabel.text=title; self.accessibilityLabel=title;
    self.accessibilityHint=[title isEqual:@"原画播放"] ? (@"点按打开画质选档面板") : @"解析当前作品";
    NSString *symbol=[title isEqual:@"原画播放"] ? @"play.rectangle.fill" : @"sparkles";
    self.icon.image=[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold]];
    if (!same) { self.renderKey=nil; [self setNeedsLayout]; }
}
- (void)prepareForReuse { [super prepareForReuse]; self.component=nil; self.collection=nil; self.neighborFont=nil; self.renderKey=nil; self.entryTitle=nil; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self setNeedsLayout]; }
- (void)awe_themeDidChange:(long long)theme { [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!self.component || !self.collection) return;
    UIUserInterfaceStyle style=DyyinShareHostStyle(self.component,self.collection);
    if (self.overrideUserInterfaceStyle!=style) self.overrideUserInterfaceStyle=style;
    CGFloat side=DyyinShareAdapterMetric(self.component,40,56);
    CGFloat inner=side*.5;
    CGFloat fontSize=DyyinShareAdapterMetric(self.component,42,12);
    if (self.neighborFontSize!=fontSize) self.neighborFont=nil;
    self.neighborFontSize=fontSize;
    UIFont *font=self.neighborFont ?: [UIFont systemFontOfSize:fontSize weight:UIFontWeightRegular];
    for (UICollectionViewCell *neighbor in self.collection.visibleCells) {
        if (![NSStringFromClass(neighbor.class) isEqual:@"AWESharePanelFunctionCell"]) continue;
        UILabel *label=DyyinShareRead(neighbor,@"titleLabel");
        if ([label isKindOfClass:UILabel.class] && label.font) { font=label.font; self.neighborFont=font; }
        break;
    }
    CGFloat width=CGRectGetWidth(self.contentView.bounds),height=CGRectGetHeight(self.contentView.bounds);
    CGFloat scale=self.window.screen.scale ?: UIScreen.mainScreen.scale;
    UIColor *accent=[DyyinAccent() resolvedColorWithTraitCollection:self.traitCollection];
    NSArray *key=@[@(style),@(side),font,accent,@(width),@(height),@(scale),self.entryTitle ?: @"",@(self.entryActive)];
    if ([self.renderKey isEqual:key]) return;
    self.renderKey=key;
    [UIView performWithoutAnimation:^{
        self.titleLabel.font=font;
        self.titleLabel.textColor=[UIColor colorWithWhite:style==UIUserInterfaceStyleDark ? .96 : .12 alpha:1];
        self.circle.backgroundColor=[UIColor colorWithWhite:style==UIUserInterfaceStyleDark ? .20 : .94 alpha:1];
        self.icon.tintColor=self.entryActive ? accent : [UIColor colorWithWhite:style==UIUserInterfaceStyleDark ? .55 : .45 alpha:1];
        self.circle.frame=CGRectMake((width-side)/2,0,side,side); self.circle.layer.cornerRadius=side*.5;
        self.icon.frame=CGRectMake((side-inner)/2,(side-inner)/2,inner,inner);
        CGFloat titleHeight=ceil(font.lineHeight*scale)/scale;
        self.titleLabel.frame=CGRectMake(-4,MAX(side+6,height-titleHeight),width+8,titleHeight);
    }];
}
@end
static UICollectionViewCell *DyyinShareCustomCell(id component,UICollectionView *collection,NSIndexPath *indexPath,id model) {
    static NSString *identifier=@"dyyin.ShareParser.Entry";
    if (!objc_getAssociatedObject(collection,&DyyinShareCellRegisteredKey)) {
        [collection registerClass:DyyinShareParseEntryCell.class forCellWithReuseIdentifier:identifier];
        objc_setAssociatedObject(collection,&DyyinShareCellRegisteredKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DyyinShareParseEntryCell *cell=[collection dequeueReusableCellWithReuseIdentifier:identifier forIndexPath:indexPath];
    BOOL original=model==DyyinShareOriginalModel;
    [cell configure:component collection:collection title:original ? @"原画播放" : @"解析作品"
             active:original ? DyyinBool(@"shareParser.originalPlayback") : YES];
    return cell;
}

static void DyyinShareInstallFunctionHooks(Class cls) {
    SEL heightSelector=NSSelectorFromString(@"componentHeight");
    if (![DyyinShareHooks containsObject:@"height"]) {
        Method method=class_getInstanceMethod(cls,heightSelector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==2 && !strcmp(signature.methodReturnType,@encode(double))) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^double(id component) {
                id manager=DyyinShareComponentManager(component);
                NSArray *rows=DyyinShareRead(manager,@"dataSource");
                if ([rows isKindOfClass:NSArray.class] && rows.count==0 && !DyyinBool(@"shareParser.showParserButton") && !DyyinBool(@"shareParser.showOriginalButton")) return 0;
                return ((double(*)(id,SEL))original)(component,heightSelector);
            });
            if (DyyinHook(cls,heightSelector,replacement,&original)) [DyyinShareHooks addObject:@"height"];
            else imp_removeBlock(replacement);
        }
    }
    SEL cellSelector=NSSelectorFromString(@"collectionView:cellForItemAtIndexPath:");
    if (![DyyinShareHooks containsObject:@"cell"]) {
        Method method=class_getInstanceMethod(cls,cellSelector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==4 && DyyinShareObjectType(signature.methodReturnType) &&
            DyyinShareObjectType([signature getArgumentTypeAtIndex:2]) && DyyinShareObjectType([signature getArgumentTypeAtIndex:3])) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^id(id component,id collection,NSIndexPath *indexPath) {
                id custom=DyyinShareCustomModelAtIndex(component,collection,indexPath);
                if (custom) return DyyinShareCustomCell(component,collection,indexPath,custom);
                return ((id(*)(id,SEL,id,id))original)(component,cellSelector,collection,indexPath);
            });
            if (DyyinHook(cls,cellSelector,replacement,&original)) [DyyinShareHooks addObject:@"cell"];
            else imp_removeBlock(replacement);
        }
    }
    SEL selectSelector=NSSelectorFromString(@"collectionView:didSelectItemAtIndexPath:");
    if (![DyyinShareHooks containsObject:@"select"]) {
        Method method=class_getInstanceMethod(cls,selectSelector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==4 && !strcmp(signature.methodReturnType,"v") &&
            DyyinShareObjectType([signature getArgumentTypeAtIndex:2]) && DyyinShareObjectType([signature getArgumentTypeAtIndex:3])) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id component,id collection,NSIndexPath *indexPath) {
                id custom=DyyinShareCustomModelAtIndex(component,collection,indexPath);
                if (custom) { if (custom==DyyinShareOriginalModel) DyyinShareToggleOriginal(component); else DyyinShareOpenParser(component); return; }
                ((void(*)(id,SEL,id,id))original)(component,selectSelector,collection,indexPath);
            });
            if (DyyinHook(cls,selectSelector,replacement,&original)) [DyyinShareHooks addObject:@"select"];
            else imp_removeBlock(replacement);
        }
    }
    SEL displaySelector=NSSelectorFromString(@"collectionView:willDisplayCell:forItemAtIndexPath:");
    if (![DyyinShareHooks containsObject:@"display"]) {
        Method method=class_getInstanceMethod(cls,displaySelector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==5 && !strcmp(signature.methodReturnType,"v") &&
            DyyinShareObjectType([signature getArgumentTypeAtIndex:2]) &&
            DyyinShareObjectType([signature getArgumentTypeAtIndex:3]) &&
            DyyinShareObjectType([signature getArgumentTypeAtIndex:4])) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id component,id collection,id cell,NSIndexPath *indexPath) {
                id custom=DyyinShareCustomModelAtIndex(component,collection,indexPath);
                if (custom) {
                    if ([cell isKindOfClass:DyyinShareParseEntryCell.class]) {
                        BOOL original=custom==DyyinShareOriginalModel;
                        [(DyyinShareParseEntryCell *)cell configure:component collection:collection
                            title:original ? @"原画播放" : @"解析作品"
                            active:original ? DyyinBool(@"shareParser.originalPlayback") : YES];
                    }
                    return;
                }
                ((void(*)(id,SEL,id,id,id))original)(component,displaySelector,collection,cell,indexPath);
            });
            if (DyyinHook(cls,displaySelector,replacement,&original)) [DyyinShareHooks addObject:@"display"];
            else imp_removeBlock(replacement);
        }
    }
}

static void DyyinShareRebuildComponents(void) {
    DyyinShareLegacyRefresh();
    for (id component in DyyinShareComponents.allObjects) {
        UIViewController *panel=DyyinShareOriginController(component);
        UIView *view=DyyinShareRead(component,@"componentView");
        if (![view isKindOfClass:UIView.class] || !view.window || !panel.viewIfLoaded.window || panel.isBeingDismissed ||
            ![view isDescendantOfView:panel.viewIfLoaded]) continue;
        id manager=DyyinShareComponentManager(component);
        BOOL changed=DyyinShareRefreshComponent(component);
        NSArray *visibleRows=DyyinShareRead(manager,@"dataSource");
        if (![visibleRows isKindOfClass:NSArray.class]) continue;
        BOOL hidden=visibleRows.count==0 && !DyyinBool(@"shareParser.showParserButton") && !DyyinBool(@"shareParser.showOriginalButton");
        static char hiddenByMenu;
        NSNumber *previousAccessibility=objc_getAssociatedObject(view,&hiddenByMenu);
        if (hidden && !view.hidden) {
            if (!previousAccessibility) objc_setAssociatedObject(view,&hiddenByMenu,@(view.accessibilityElementsHidden),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            view.hidden=YES; view.accessibilityElementsHidden=YES;
        } else if (!hidden && previousAccessibility) {
            view.hidden=NO; view.accessibilityElementsHidden=previousAccessibility.boolValue;
            objc_setAssociatedObject(view,&hiddenByMenu,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (!changed) continue;
        [view setNeedsLayout];
        id sheet=DyyinShareRead(panel,@"sheet");
        SEL update=NSSelectorFromString(@"updateUI");
        Method updater=sheet ? class_getInstanceMethod(object_getClass(sheet),update) : NULL;
        NSMethodSignature *signature=updater ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(updater)] : nil;
        if (signature.numberOfArguments==2 && !strcmp(signature.methodReturnType,"v"))
            ((void(*)(id,SEL))objc_msgSend)(sheet,update);
        [panel.viewIfLoaded setNeedsLayout];
    }
}

void DyyinInstallShareParser(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallShareParser(); }); return; }
    if (!DyyinShareHooks) DyyinShareHooks=[NSMutableSet new];
    if (!DyyinShareManagers) DyyinShareManagers=[NSHashTable weakObjectsHashTable];
    if (!DyyinShareComponents) DyyinShareComponents=[NSHashTable weakObjectsHashTable];
    DyyinShareLegacyInstall(^(UIViewController *panel,id context){ DyyinSharePresent(panel,context); });
    DyyinShareInstallDataHook();
    Class cls=NSClassFromString(@"AWESharePanelFunctionsComponent");
    if (cls) DyyinShareInstallFunctionHooks(cls);
    if (cls && ![DyyinShareHooks containsObject:@"mount"]) {
        SEL selector=NSSelectorFromString(@"componentDidMounted:"); Method method=class_getInstanceMethod(cls,selector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==3 && !strcmp(signature.methodReturnType,"v") && [signature getArgumentTypeAtIndex:2][0]=='@') {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id object,id host) {
                ((void(*)(id,SEL,id))original)(object,selector,host); [DyyinShareComponents addObject:object];
                DyyinShareRefreshComponent(object);
            });
            if (DyyinHook(cls,selector,replacement,&original)) [DyyinShareHooks addObject:@"mount"];
            else imp_removeBlock(replacement);
        }
    }
    if (cls && ![DyyinShareHooks containsObject:@"create"]) {
        SEL selector=NSSelectorFromString(@"createCollectionViewList"); Method method=class_getInstanceMethod(cls,selector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==2 && !strcmp(signature.methodReturnType,"v")) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id object) {
                DyyinShareCreateRows(object,selector,original);
            });
            if (DyyinHook(cls,selector,replacement,&original)) [DyyinShareHooks addObject:@"create"];
            else imp_removeBlock(replacement);
        }
    }
    if (cls) DyyinShareInstallApplyHook(cls);
    static dispatch_once_t observerOnce;
    dispatch_once(&observerOnce,^{
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if ([@[@"shareParser.rulesV2",@"shareParser.hiddenTitles",@"shareParser.hideEnabled",@"shareParser.showParserButton",@"shareParser.showOriginalButton",@"shareParser.originalPlayback"] containsObject:key])
                    DyyinShareRebuildComponents();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                BOOL relevant=NO;
                for (NSString *name in note.userInfo[NSLoadedClasses])
                    if ([@[@"AWESharePanelFunctionsComponent",@"AWESharePanelFunctionsDataManager",@"AWESharePanelFunctionCellViewModel",@"AWESharePanelController",@"AWEShareRowView",@"AWEShareItem"] containsObject:name]) { relevant=YES; break; }
                if (relevant) dispatch_async(dispatch_get_main_queue(),^{ DyyinInstallShareParser(); });
            }];
    });
}
