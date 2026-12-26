// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveAnalysisAudience.h"
#import "DyyinLiveAnalysisModel.h"
#import "DyyinLiveAnalysisScores.h"
#import "DyyinLiveAnalysisSession.h"
#import "DyyinLiveAnalysisTransport.h"
#import "DyyinLiveAnalysisGifts.h"
#import "DyyinLiveAnalysisViews.h"
#import "DyyinLiveAnalysisDisplay.h"
#import "DyyinLiveRoomContext.h"
#import "DyyinCore.h"
#import "DyyinLiveAudienceProfile.h"
#import "DyyinLiveAnalysisNative.h"

static char LASheetKey, LADecorationKey;
static const char *LAAudienceOverlayMarker="dyyin.audience.overlay";
static NSMutableSet<NSString *> *LAAudienceViewHooks;
static NSMutableSet<NSString *> *LAAudienceInstalledHooks;
static NSTimer *LAAudienceInstallTimer;
static NSHashTable *LAActiveAudienceSheets;
static BOOL LAAudienceEnabled(void) {
    return DyyinBool(@"liveAnalysis.enabled") && (DyyinBool(@"liveAnalysis.audienceValues") || DyyinBool(@"liveAnalysis.localGiftRank"));
}
static id LAProperty(id object, NSString *key) {
    return [object respondsToSelector:NSSelectorFromString(key)] ? DyyinLiveRoomValue(object,key) : nil;
}
static UIView *LASheetView(id container) {
    if ([container isKindOfClass:UIViewController.class]) return ((UIViewController *)container).viewIfLoaded;
    if ([container isKindOfClass:UIView.class] && ![container isKindOfClass:UIWindow.class]) return container;
    for (NSString *key in @[@"viewControllerOfContainer",@"viewController",@"containerView",@"kitView",@"view"]) {
        id view=LAProperty(container,key);
        if ([view isKindOfClass:UIViewController.class]) view=[view viewIfLoaded];
        if ([view isKindOfClass:UIView.class] && ![view isKindOfClass:UIWindow.class]) return view;
    }
    return nil;
}
static BOOL LAOnScreen(UIView *view, UIView *root) {
    UIWindow *rootWindow=[root isKindOfClass:UIWindow.class] ? (UIWindow *)root : root.window;
    if (!view.window || view.window!=rootWindow || view.hidden || view.alpha<.02 || CGRectIsEmpty(view.bounds)) return NO;
    CGRect rect=[view convertRect:view.bounds toView:root];
    for (UIView *p=view.superview;p;p=p.superview) {
        if (p.hidden || p.alpha<.02) return NO;
        if (p.clipsToBounds || p==root) rect=CGRectIntersection(rect,[p convertRect:p.bounds toView:root]);
        if (CGRectIsEmpty(rect)) return NO;
        if (p==root) break;
    }
    return rect.size.width>2 && rect.size.height>2;
}
static NSString *LAViewCaption(UIView *view) {
    id text=LAProperty(view,@"text");
    if ([text isKindOfClass:NSString.class] && [text length]) return text;
    if ([text isKindOfClass:NSAttributedString.class] && [text length]) return [text string];
    id renderer=LAProperty(view,@"textRenderer"); text=LAProperty(renderer,@"attrStr") ?: LAProperty(renderer,@"textStorage");
    if ([text isKindOfClass:NSAttributedString.class] && [text length]) return [text string];
    if (view.accessibilityLabel.length) return view.accessibilityLabel;
    id value=LAProperty(view,@"accessibilityValue");
    if ([value isKindOfClass:NSString.class] && [value length]) return value;
    value=LAProperty(view,@"accessibilityHint");
    return [value isKindOfClass:NSString.class] ? value : nil;
}
static CGRect LAViewInkBounds(UIView *view) {
    if ([view isKindOfClass:UILabel.class]) return [(UILabel *)view textRectForBounds:view.bounds limitedToNumberOfLines:[(UILabel *)view numberOfLines]];
    id renderer=LAProperty(view,@"textRenderer"), box=LAProperty(renderer,@"textBoundingRect");

    if ([box isKindOfClass:NSValue.class] && !strcmp([box objCType],@encode(CGRect))) {
        CGRect rect=[box CGRectValue]; if (!CGRectIsEmpty(rect)) return CGRectIntersection(view.bounds,rect);
    }
    id value=LAProperty(renderer,@"attrStr") ?: LAProperty(renderer,@"textStorage");
    if (![value isKindOfClass:NSAttributedString.class] || ![(NSAttributedString *)value length]) return view.bounds;
    CGRect fit=[value boundingRectWithSize:view.bounds.size options:NSStringDrawingUsesLineFragmentOrigin|NSStringDrawingUsesFontLeading context:nil];
    if (CGRectIsEmpty(fit)) return view.bounds;
    CGFloat width=MIN(view.bounds.size.width,ceil(fit.size.width)), height=MIN(view.bounds.size.height,ceil(fit.size.height));
    NSParagraphStyle *style=[value attribute:NSParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
    CGFloat x=CGRectGetMinX(view.bounds);
    if (style.alignment==NSTextAlignmentCenter) x+=(view.bounds.size.width-width)/2;
    else if (style.alignment==NSTextAlignmentRight) x+=view.bounds.size.width-width;
    return CGRectMake(x,CGRectGetMidY(view.bounds)-height/2,width,height);
}

static NSString *LAAudienceTabCaption(NSString *text,BOOL *selected) {
    if (selected) *selected=NO;
    if (![text isKindOfClass:NSString.class]) return nil;
    NSString *value=[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    for (NSString *prefix in @[@"已选中,",@"已选中，"]) if ([value hasPrefix:prefix]) {
        value=[[value substringFromIndex:prefix.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (selected) *selected=YES; break;
    }
    for (NSString *name in @[@"贡献榜",@"高等级",@"千钻贡献",@"星守护"]) {
        if ([value isEqual:name]) return name;
        if ([value hasPrefix:name]) {
            NSString *suffix=[[value substringFromIndex:name.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if ([suffix hasPrefix:@"("] || [suffix hasPrefix:@"（"] || suffix.length<=4) return name;
        }
    }
    if ([value hasPrefix:@"贡献排行"] || [value hasPrefix:@"送礼榜"]) return @"贡献榜";
    return nil;
}

static BOOL LAAudienceTemplateURL(NSString *value) {
    if (![value isKindOfClass:NSString.class] || value.length>65536) return NO;
    for (NSUInteger depth=0;depth<4;depth++) {
        if ([value containsString:@"/audience_list"] || [value containsString:@"online_audience"] || [value containsString:@"audience-rank"] || [value containsString:@"audience_rank"]) return YES;
        NSString *decoded=value.stringByRemovingPercentEncoding;
        if (!decoded.length || [decoded isEqual:value]) break;
        value=decoded;
    }
    return NO;
}

static BOOL LAAudienceContributionPage(NSInteger index,NSArray *orderedTabs,NSString *selectedTab) {
    if (selectedTab.length) return [selectedTab isEqual:@"贡献榜"];

    return index==0 && [orderedTabs.firstObject isEqual:@"贡献榜"];
}
static NSDictionary *LAAudienceIdentityIndex(NSDictionary *rank,NSDictionary *pushed) {
    NSMutableDictionary *index=[NSMutableDictionary dictionaryWithDictionary:rank ?: @{}];
    for (NSString *uid in pushed) if (!index[uid]) index[uid]=pushed[uid];
    return index;
}
static BOOL LAAudienceBackgroundImage(CGRect frame,CGRect row,BOOL interactive) {
    return !interactive && frame.size.width>=row.size.width*.8 && frame.size.height>=row.size.height*.7;
}
static CGRect LAAudiencePillFrame(CGRect bounds,CGFloat width,CGFloat height,NSArray *occupied) {
    CGFloat x=CGRectGetMaxX(bounds)-10-width;
    if (x<CGRectGetMidX(bounds) || height+4>bounds.size.height) return CGRectNull;
    NSArray *ys=@[@(CGRectGetMidY(bounds)-height/2),@(CGRectGetMaxY(bounds)-height-3),@(CGRectGetMinY(bounds)+3)];
    for (NSNumber *y in ys) {
        CGRect frame=CGRectMake(x,y.doubleValue,width,height); BOOL clear=YES;
        for (NSValue *value in occupied) if (CGRectIntersectsRect(frame,value.CGRectValue)) { clear=NO; break; }
        if (clear) return frame;
    }
    return CGRectNull;
}

static BOOL LAAudiencePager(UIView *view) {
    return [view isKindOfClass:NSClassFromString(@"BDXLynxSwiperCollectionView")];
}
static UICollectionViewCell *LAAudienceCurrentPage(UICollectionView *pager,NSInteger *pageIndex) {
    if (pager.dragging || pager.decelerating || [LAProperty(pager,@"duringCustomScroll") boolValue] ||
        [LAProperty(pager.superview,@"isScrolling") boolValue]) return nil;
    CGPoint center=CGPointMake(CGRectGetMidX(pager.bounds),CGRectGetMidY(pager.bounds));
    NSIndexPath *index=[pager indexPathForItemAtPoint:center];
    UICollectionViewCell *page=index ? [pager cellForItemAtIndexPath:index] : nil;

    if (!page) {
        id current=LAProperty(pager.superview,@"curIndexCell");
        if ([current isKindOfClass:UICollectionViewCell.class] && [current isDescendantOfView:pager]) {
            page=current; index=[pager indexPathForCell:page];
        }
    }
    if (!page || !index || !LAOnScreen(page,pager)) return nil;
    CGRect visible=[page convertRect:page.bounds toView:pager];
    if (visible.size.width<pager.bounds.size.width*.9 || fabs(CGRectGetMidX(visible)-center.x)>2) return nil;
    if (pageIndex) *pageIndex=index.item;
    return page;
}
static NSString *LAAudienceSafeCaptionKind(NSString *caption,BOOL *selected) {
    if (selected) *selected=NO;
    if ([caption isEqual:@"在线观众"]) return @"audience_title";
    NSString *tab=LAAudienceTabCaption(caption,selected);
    if ([tab isEqual:@"贡献榜"]) return @"tab_contribution";
    if ([tab isEqual:@"高等级"]) return @"tab_level";
    if ([tab isEqual:@"千钻贡献"]) return @"tab_diamond";
    if ([tab isEqual:@"星守护"]) return @"tab_guardian";
    return caption.length ? @"other_text" : @"none";
}

static UIView *LASelectionResult(UIView *page,NSMutableDictionary *details,NSString *reason,NSString *path) {
    if (details) { details[@"reject_reason"]=reason ?: @"none"; details[@"selection_path"]=path ?: @"rejected";
        details[@"page_class"]=page ? NSStringFromClass(page.class) : @"none"; }
    return page;
}
static UIView *LASelectedPageProbe(UIView *sheet,BOOL *hasTitle,NSMutableDictionary *details) {
    if (hasTitle) *hasTitle=NO;
    if (!sheet) return LASelectionResult(nil,details,@"sheet_missing",nil);
    BOOL online=NO,knownTemplate=NO; UICollectionView *pager=nil; NSMutableDictionary *tabs=[NSMutableDictionary new];
    NSMutableArray *captionViews=[NSMutableArray new]; NSUInteger captionCount=0;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:sheet]; NSUInteger budget=600; BOOL ambiguous=NO;
    while (pending.count && budget--) {
        UIView *v=pending.lastObject; [pending removeLastObject];
        if (v.hidden || v.alpha<.02 || objc_getAssociatedObject(v,LAAudienceOverlayMarker)!=nil) continue;
        if (!knownTemplate) for (NSString *key in @[@"url",@"bdx_URL"]) {
            id url=LAProperty(v,key);
            knownTemplate |= LAAudienceTemplateURL([url isKindOfClass:NSString.class] ? url : LAProperty(url,@"absoluteString"));
        }
        if (LAAudiencePager(v)) {
            if (LAOnScreen(v,sheet) && v.bounds.size.width>=sheet.bounds.size.width*.6 && v.bounds.size.height>=120) {
                if (pager) ambiguous=YES; else pager=(id)v;

                UIView *current=LAAudienceCurrentPage((UICollectionView *)v,NULL);
                if (current) [pending addObject:current];
            }
            continue;
        }

        if ([v isKindOfClass:NSClassFromString(@"LynxListContainerView")]) continue;
        [pending addObjectsFromArray:v.subviews];
        NSString *text=[LAViewCaption(v) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (text.length && LAOnScreen(v,sheet)) {
            captionCount++;
            if (captionViews.count<96) [captionViews addObject:v];
        }
        if (!text.length || !LAOnScreen(v,sheet)) continue;
        if ([text isEqual:@"在线观众"]) { online=YES; continue; }
        NSString *name=LAAudienceTabCaption(text,NULL); if (!name) continue;
        UIView *previous=tabs[name]; if (!previous || v.bounds.size.width<previous.bounds.size.width) tabs[name]=v;
    }
    if (hasTitle) *hasTitle=online;
    if (details) { details[@"title_found"]=@(online); details[@"tab_count"]=@(tabs.count);
        details[@"selection_scan_truncated"]=@(pending.count>0); details[@"pager_found"]=@(pager!=nil);
        details[@"pager_class"]=pager ? NSStringFromClass(pager.class) : @"none"; details[@"selected_tab"]=@"unmarked";
        details[@"visible_caption_count"]=@(captionCount); }
    NSInteger index=NSNotFound; UICollectionViewCell *page=pager ? LAAudienceCurrentPage(pager,&index) : nil;
    if (details && pager) {
        details[@"page_index"]=index==NSNotFound ? @(-1) : @(index);
        details[@"current_cell_found"]=@(page!=nil);
        details[@"pager_scrolling"]=@(pager.dragging || pager.decelerating || [LAProperty(pager,@"duringCustomScroll") boolValue] || [LAProperty(pager.superview,@"isScrolling") boolValue]);
        details[@"pager_visible_cell_count"]=@(pager.visibleCells.count);
        NSMutableArray *cells=[NSMutableArray new];
        for (UICollectionViewCell *cell in pager.visibleCells) {
            if (cells.count>=8) break;
            NSIndexPath *path=[pager indexPathForCell:cell]; if (!path) continue;
            CGRect frame=[cell convertRect:cell.bounds toView:sheet];
            [cells addObject:@{@"class":NSStringFromClass(cell.class),@"section":@(path.section),@"item":@(path.item),
                @"frame":@[@(round(frame.origin.x)),@(round(frame.origin.y)),@(round(frame.size.width)),@(round(frame.size.height))],
                @"selected_trait":@((cell.accessibilityTraits&UIAccessibilityTraitSelected)!=0)}];
        }
        details[@"pager_visible_cells"]=cells;
        CGRect pagerFrame=[pager convertRect:pager.bounds toView:sheet];
        CGFloat bandTop=MAX(CGRectGetMinY(sheet.bounds),CGRectGetMinY(pagerFrame)-160);
        CGFloat bandBottom=MIN(CGRectGetMaxY(sheet.bounds),CGRectGetMinY(pagerFrame)+160);
        CGRect band=CGRectMake(CGRectGetMinX(sheet.bounds),bandTop,sheet.bounds.size.width,MAX(0,bandBottom-bandTop));
        NSMutableArray *captions=[NSMutableArray new];
        for (UIView *view in captionViews) {
            CGRect frame=[view convertRect:view.bounds toView:sheet];
            if (CGRectIsEmpty(CGRectIntersection(frame,band))) continue;
            NSString *caption=[LAViewCaption(view) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            BOOL spokenSelected=NO; NSString *kind=LAAudienceSafeCaptionKind(caption,&spokenSelected);
            if ([kind isEqual:@"other_text"] && captions.count>=16) continue;
            if (captions.count>=32) break;
            [captions addObject:@{@"class":NSStringFromClass(view.class),@"kind":kind,
                @"length_bucket":@(caption.length<=3 ? 1 : caption.length<=8 ? 2 : caption.length<=24 ? 3 : 4),
                @"selected_spoken":@(spokenSelected),@"selected_trait":@((view.accessibilityTraits&UIAccessibilityTraitSelected)!=0),
                @"control_selected":@([view isKindOfClass:UIControl.class] && [(UIControl *)view isSelected]),
                @"frame":@[@(round(frame.origin.x)),@(round(frame.origin.y)),@(round(frame.size.width)),@(round(frame.size.height))]}];
        }
        details[@"header_text_probes"]=captions;
    }
    if (pending.count) return LASelectionResult(nil,details,@"caption_scan_limit",nil);
    if (!online) return LASelectionResult(nil,details,@"title_missing",nil);
    if (ambiguous) return LASelectionResult(nil,details,@"multiple_pagers",nil);
    if (!tabs[@"贡献榜"]) {

        if (knownTemplate && !tabs.count && page && index==0) {
            NSMutableArray *views=[NSMutableArray arrayWithObject:page]; NSUInteger remaining=300; UIView *list=nil;
            while (views.count && remaining--) {
                UIView *view=views.lastObject; [views removeLastObject];
                if (!LAOnScreen(view,page)) continue;
                if ([view isKindOfClass:NSClassFromString(@"LynxListContainerView")]) {
                    if (list) return LASelectionResult(nil,details,@"multiple_visible_lists",nil);
                    if (view.bounds.size.width>=page.bounds.size.width*.9 && view.bounds.size.height>=120) list=view;
                    continue;
                }
                [views addObjectsFromArray:view.subviews];
            }
            if (list && !views.count) return LASelectionResult(page,details,nil,@"audience_template_first_page");
        }
        return LASelectionResult(nil,details,@"contribution_tab_missing",nil);
    }
    NSString *selected=nil;
    for (NSString *key in tabs) {
        UIView *tab=tabs[key];
        for (NSUInteger d=0;tab && d<3;d++,tab=tab.superview) {
            BOOL spokenSelected=NO; LAAudienceTabCaption(LAViewCaption(tab),&spokenSelected);
            if (spokenSelected || (tab.accessibilityTraits & UIAccessibilityTraitSelected) || ([tab isKindOfClass:UIControl.class] && [(UIControl *)tab isSelected])) {
                if (selected && ![selected isEqual:key]) return LASelectionResult(nil,details,@"conflicting_selected_tabs",nil);
                selected=key; break;
            }
        }
    }
    NSArray *order=[tabs keysSortedByValueUsingComparator:^NSComparisonResult(UIView *a,UIView *b) {
        CGFloat x=CGRectGetMidX([a convertRect:a.bounds toView:sheet]), y=CGRectGetMidX([b convertRect:b.bounds toView:sheet]);
        return x<y ? NSOrderedAscending : x>y ? NSOrderedDescending : NSOrderedSame;
    }];
    if (details && selected) details[@"selected_tab"]=@{@"贡献榜":@"contribution",@"高等级":@"level",@"千钻贡献":@"diamond",@"星守护":@"guardian"}[selected] ?: @"unknown";
    if (selected.length && ![selected isEqual:@"贡献榜"]) return LASelectionResult(nil,details,@"other_tab_selected",nil);
    if (pager && (pager.dragging || pager.decelerating || [LAProperty(pager,@"duringCustomScroll") boolValue] ||
        [LAProperty(pager.superview,@"isScrolling") boolValue])) return LASelectionResult(nil,details,@"pager_transition",nil);
    if (page) return LAAudienceContributionPage(index,order,selected) ? LASelectionResult(page,details,nil,@"pager_cell") : LASelectionResult(nil,details,@"unconfirmed_contribution_page",nil);

    if (![selected isEqual:@"贡献榜"]) return LASelectionResult(nil,details,@"cell_missing_and_selection_unmarked",nil);
    Class listClass=NSClassFromString(@"LynxListContainerView");
    UIView *visibleList=nil; pending=[NSMutableArray arrayWithObject:sheet]; budget=600;
    NSUInteger listSeen=0,listOffscreen=0,listGeometry=0;
    while (pending.count && budget--) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if (view.hidden || view.alpha<.02) continue;
        if ([view isKindOfClass:listClass]) { listSeen++; if (!LAOnScreen(view,sheet)) listOffscreen++; }
        if ([view isKindOfClass:listClass] && LAOnScreen(view,sheet)) {
            CGRect visible=[view convertRect:view.bounds toView:sheet];
            for (UIView *parent=view.superview;parent;parent=parent.superview) {
                if (parent.clipsToBounds || parent==sheet) visible=CGRectIntersection(visible,[parent convertRect:parent.bounds toView:sheet]);
                if (parent==sheet) break;
            }
            if (visible.size.width>=sheet.bounds.size.width*.9 && visible.size.height>=120 &&
                fabs(CGRectGetMidX([view convertRect:view.bounds toView:sheet])-CGRectGetMidX(sheet.bounds))<=2) {
                if (visibleList) return LASelectionResult(nil,details,@"multiple_visible_lists",nil);
                visibleList=view; continue;
            }
            listGeometry++;
        }
        [pending addObjectsFromArray:view.subviews];
    }
    if (details) { details[@"list_candidates"]=@(listSeen); details[@"list_offscreen"]=@(listOffscreen); details[@"list_geometry_rejected"]=@(listGeometry); }
    if (pending.count) return LASelectionResult(nil,details,@"list_scan_limit",nil);
    return LASelectionResult(visibleList,details,visibleList ? nil : listSeen ? @"visible_list_geometry_failed" : @"list_class_missing",visibleList ? @"visible_list" : nil);
}
static UIView *LASelectedPage(UIView *sheet,BOOL *hasTitle) { return LASelectedPageProbe(sheet,hasTitle,nil); }

static UIView *LAAudienceInteractionHost(UIView *sheet) {
    UIView *host=sheet;
    for (UIView *view=sheet;view && ![view isKindOfClass:UIWindow.class];view=view.superview) {
        if (([view isKindOfClass:NSClassFromString(@"LynxView")] || [view isKindOfClass:NSClassFromString(@"BDXLynxView")]) &&
            view.superview && ![view.superview isKindOfClass:UIWindow.class]) host=view.superview;
    }
    return host;
}
static CGRect LAAudienceViewport(UIView *slot,UIView *page,UIView *host) {
    if (!slot || !page || !host || ![slot isDescendantOfView:page] || ![page isDescendantOfView:host] || !LAOnScreen(slot,host)) return CGRectNull;
    CGRect viewport=[slot convertRect:slot.bounds toView:host];
    for (UIView *parent=slot.superview;parent;parent=parent.superview) {
        if (parent.clipsToBounds || parent==page || parent==host)
            viewport=CGRectIntersection(viewport,[parent convertRect:parent.bounds toView:host]);
        if (CGRectIsEmpty(viewport)) return CGRectNull;
        if (parent==host) break;
    }
    return viewport.size.width>=page.bounds.size.width*.6 && viewport.size.height>=120 ? viewport : CGRectNull;
}

static UIView *LAAudienceListInPage(UIView *page) {
    Class listClass=NSClassFromString(@"LynxListContainerView");
    NSMutableArray *pending=[NSMutableArray arrayWithObject:page]; UIView *list=nil; NSUInteger budget=600;
    while (pending.count && budget--) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if (view.hidden || view.alpha<.02) continue;
        if ([view isKindOfClass:listClass] && LAOnScreen(view,page) && view.bounds.size.width>=page.bounds.size.width*.6 && view.bounds.size.height>=120) {
            if (!list || view.bounds.size.width*view.bounds.size.height>list.bounds.size.width*list.bounds.size.height) list=view;
            continue;
        }
        [pending addObjectsFromArray:view.subviews];
    }
    return list;
}

static NSDictionary *LABindingForComponent(id component,id itemKey,NSDictionary *authorizedIndex,BOOL allowExplicitUID) {
    if (!component) return nil;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:component], *dicts=[NSMutableArray new]; NSUInteger budget=120;
    NSHashTable *visited=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    while (pending.count && budget--) {
        id item=pending.lastObject; [pending removeLastObject];
        if ([visited containsObject:item]) continue; [visited addObject:item];
        for (NSString *key in @[@"dataset",@"lynxProps"]) {
            NSDictionary *props=DyyinLAObject(LAProperty(item,key)); if (!props.count) continue;
            [dicts addObject:props];
            for (NSString *field in @[@"rankInfo",@"rank_info",@"rankItem",@"item",@"data"])
                if ([props[field] isKindOfClass:NSDictionary.class]) [dicts addObject:props[field]];
        }
        [pending addObjectsFromArray:DyyinLAArray(LAProperty(item,@"children"))];
    }
    NSString *uid=DyyinLAAudienceItemUID(LAProperty(component,@"itemKey") ?: itemKey,authorizedIndex,allowExplicitUID);
    if (uid) [dicts addObject:@{@"uid":uid}];
    NSMutableArray *audienceRows=[NSMutableArray arrayWithCapacity:dicts.count];
    for (NSDictionary *row in dicts) {
        NSMutableDictionary *tagged=[row mutableCopy];
        tagged[@"dyyin_audience_placeholder"]=@YES;
        [audienceRows addObject:tagged];
    }
    return pending.count ? nil : DyyinLAAudienceBinding(audienceRows);
}
static NSDictionary *LABindingForWrapper(UIView *wrapper,NSDictionary *authorizedIndex,BOOL allowExplicitUID) {
    return LABindingForComponent(LAProperty(wrapper,@"holdingUI") ?: LAProperty(wrapper,@"ui"),LAProperty(wrapper,@"itemKey"),authorizedIndex,allowExplicitUID);
}
static NSString *LAAudienceMetricScore(NSDictionary *entry) {
    return [entry[@"source"] isEqual:@"pk_contribution"] ? DyyinLASignedInteger(entry[@"score"]) : DyyinLAInteger(entry[@"score"]);
}

static NSDictionary *LAAudienceMetric(NSDictionary *native,NSDictionary *rank,NSDictionary *pushed) {
    NSArray *candidates=@[pushed ?: @{},rank ?: @{},native ?: @{}];
    for (NSDictionary *entry in candidates) if ([DyyinLAText(entry[@"source"]) isEqual:@"room_contribution"] && DyyinLAInteger(entry[@"score"]).length) return entry;
    for (NSDictionary *entry in candidates) if (LAAudienceMetricScore(entry).length) return entry;
    return nil;
}

static id LALynxOwner(UIView *view) {
    Class lynxClass=NSClassFromString(@"LynxView");
    for (UIView *parent=view;parent;parent=parent.superview) if ([parent isKindOfClass:lynxClass]) {
        return LAProperty(LAProperty(parent,@"templateRender"),@"uiOwner") ?:
            LAProperty(LAProperty(LAProperty(parent,@"rendererContext"),@"uiContext"),@"uiOwner");
    }
    return nil;
}
static NSArray *LAAudienceListRows(UIView *list) {
    id ui=LAProperty(list,@"ui");
    NSMutableArray *pending=[NSMutableArray arrayWithArray:DyyinLAArray(LAProperty(ui,@"children"))];
    for (id cell in DyyinLAArray(LAProperty(ui,@"visibleCells"))) {
        id component=LAProperty(cell,@"holdingUI") ?: LAProperty(cell,@"ui");
        if (component) [pending addObject:component];
    }

    NSDictionary *holder=DyyinLAObject(LAProperty(LALynxOwner(list),@"uiHolder"));
    if (holder.count<=4000) [pending addObjectsFromArray:holder.allValues];
    NSMutableArray *rows=[NSMutableArray new];
    NSHashTable *visited=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id component in pending) {
        if ([visited containsObject:component]) continue; [visited addObject:component];
        if (![component respondsToSelector:NSSelectorFromString(@"itemKey")]) continue;
        UIView *view=LAProperty(component,@"view");
        if (![view isKindOfClass:UIView.class] || view==list || ![view isDescendantOfView:list] || !LAOnScreen(view,list)) continue;
        if (view.bounds.size.width<list.bounds.size.width*.60 || view.bounds.size.height<36 || view.bounds.size.height>180) continue;
        [rows addObject:@{@"view":view,@"component":component}];
    }
    return rows;
}
@interface DyyinLAAudiencePillV103 : UIView
@property(nonatomic,strong) UILabel *label,*sourceLabel;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic,copy) NSString *uid,*source;
@property(nonatomic) BOOL waiting;
- (void)updateScore:(NSString *)score source:(NSString *)source waiting:(BOOL)waiting;
@end
@implementation DyyinLAAudiencePillV103
- (instancetype)initWithFrame:(CGRect)rect {
    if ((self=[super initWithFrame:rect])) {
        self.userInteractionEnabled=NO; self.isAccessibilityElement=YES;
        _label=[UILabel new]; _label.textAlignment=NSTextAlignmentCenter; _label.numberOfLines=2;
        _label.lineBreakMode=NSLineBreakByCharWrapping;
        _label.font=[UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold]; _label.adjustsFontSizeToFitWidth=YES; _label.minimumScaleFactor=.85;
        _sourceLabel=[UILabel new]; _sourceLabel.textAlignment=NSTextAlignmentCenter;
        _sourceLabel.font=[UIFont systemFontOfSize:9 weight:UIFontWeightMedium];
        _spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.hidesWhenStopped=YES; _spinner.transform=CGAffineTransformMakeScale(.65,.65);
        [self addSubview:_label]; [self addSubview:_sourceLabel]; [self addSubview:_spinner];
    } return self;
}
- (void)refreshColors {
    UIColor *tint=[self.source isEqual:@"pk_contribution"] ? UIColor.systemIndigoColor : UIColor.systemTealColor;
    self.backgroundColor=[tint colorWithAlphaComponent:.14]; self.label.textColor=[self.label.text hasPrefix:@"-"] ? UIColor.systemRedColor : UIColor.labelColor;
    self.sourceLabel.textColor=UIColor.secondaryLabelColor; self.spinner.color=tint;
}
- (void)updateScore:(NSString *)score source:(NSString *)source waiting:(BOOL)waiting {
    self.source=source; self.waiting=waiting;
    NSString *text=score.length ? [DyyinLAGroupedNumber(score) stringByAppendingString:@" 分"] : waiting ? @"获取中" : @"官方未开放分值";
    self.sourceLabel.text=[source isEqual:@"pk_contribution"] ? @"本场PK" : [source isEqual:@"gift_observed"] ? @"本地累计" : [source isEqual:@"official_card"] ? @"资料卡贡献" : [source isEqual:@"official_diamond"] ? @"千钻贡献" : [source isEqual:@"official_gift"] ? @"礼物展馆" : [source isEqual:@"official_rank"] ? @"官方榜单" : [source isEqual:@"hour_rank"] ? @"整点榜" : @"房间贡献";
    if (![self.label.text isEqual:text]) {
        if (self.window && self.label.text.length && !UIAccessibilityIsReduceMotionEnabled())
            [UIView transitionWithView:self.label duration:.18 options:UIViewAnimationOptionTransitionCrossDissolve|UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{ self.label.text=text; } completion:nil];
        else self.label.text=text;
    }
    if (waiting && self.window) [self.spinner startAnimating]; else [self.spinner stopAnimating];
    self.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",self.sourceLabel.text,text];
    [self refreshColors]; [self setNeedsLayout];
}
- (void)didMoveToWindow { [super didMoveToWindow]; if (self.waiting && self.window) [self.spinner startAnimating]; else [self.spinner stopAnimating]; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self refreshColors]; }
- (void)layoutSubviews {
    [super layoutSubviews]; self.layer.cornerRadius=self.bounds.size.height/2;
    CGFloat left=self.waiting ? 23 : 6; self.spinner.center=CGPointMake(12,(self.bounds.size.height-12)/2);
    self.label.frame=CGRectMake(left,3,self.bounds.size.width-left-6,self.bounds.size.height-17);
    self.sourceLabel.frame=CGRectMake(5,self.bounds.size.height-14,self.bounds.size.width-10,11);
}
@end
static void LAClearWrapper(UIView *wrapper) {
    [objc_getAssociatedObject(wrapper,&LADecorationKey) removeFromSuperview];
    objc_setAssociatedObject(wrapper,&LADecorationKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static CGRect LAGutter(UIView *row,CGFloat width,CGFloat height) {
    NSMutableArray *occupied=[NSMutableArray new], *views=[NSMutableArray arrayWithArray:row.subviews]; NSUInteger budget=160;
    while (views.count && budget--) {
        UIView *v=views.lastObject; [views removeLastObject];
        if (v.hidden || v.alpha<.02 || [v isKindOfClass:DyyinLAAudiencePillV103.class]) continue;
        CGRect frame=[v convertRect:v.bounds toView:row];
        BOOL text=[v isKindOfClass:UILabel.class] || [v isKindOfClass:UITextView.class] || LAProperty(v,@"textRenderer")!=nil;
        BOOL image=[v isKindOfClass:UIImageView.class] && [(UIImageView *)v image]!=nil;
        BOOL control=[v isKindOfClass:UIControl.class] && !LAAudienceBackgroundImage(frame,row.bounds,NO);
        if (image && LAAudienceBackgroundImage(frame,row.bounds,v.userInteractionEnabled)) image=NO;
        if (text || image || control) {
            CGRect ink=text ? LAViewInkBounds(v) : v.bounds;
            if (!CGRectIsEmpty(ink)) [occupied addObject:[NSValue valueWithCGRect:[v convertRect:ink toView:row]]];
        }
        [views addObjectsFromArray:v.subviews];
    }
    return views.count ? CGRectNull : LAAudiencePillFrame(row.bounds,width,height,occupied);
}

static NSArray *LAAudienceSnapshot(NSDictionary *response) {
    NSMutableArray *rows=[NSMutableArray new]; NSMutableSet *seen=[NSMutableSet new];
    for (id value in DyyinLAArray(DyyinLAObject(response[@"data"])[@"ranks"])) {
        NSDictionary *raw=DyyinLAObject(value), *user=DyyinLAObject(raw[@"user"] ?: raw[@"simple_user"] ?: raw);
        NSMutableDictionary *row=[DyyinLAUser(user) mutableCopy]; NSString *uid=DyyinLAIdentifier(row[@"uid"]);
        if (!uid || [seen containsObject:uid]) continue; [seen addObject:uid];
        BOOL hidden=NO;

        for (NSDictionary *privacy in @[raw,user]) for (NSString *flag in @[@"is_hidden",@"isHidden",@"profile_hidden",@"profileHidden",@"is_anonymous"])
            hidden |= [DyyinLAText(privacy[flag]) boolValue];
        row[@"rank"]=DyyinLAIdentifier(raw[@"rank"]) ?: [@(rows.count+1) stringValue]; row[@"hidden"]=@(hidden);
        [row addEntriesFromDictionary:DyyinLAAudienceProfileFields(raw,user)];
        if (hidden) { row[@"name"]=@"隐身用户"; row[@"avatarURLs"]=@[]; row[@"sec"]=@""; }
        [rows addObject:row]; if (rows.count==20) break;
    }
    return rows;
}
static NSArray *LAAudienceFallbackRows(NSArray *snapshot,NSDictionary *rank,NSDictionary *pushed,NSDictionary *local,BOOL waiting) {
    NSMutableArray *rows=[NSMutableArray new];
    for (NSDictionary *entry in snapshot) {
        NSString *uid=DyyinLAIdentifier(entry[@"uid"]); if (!uid) continue;
        NSMutableDictionary *row=[entry mutableCopy];
        BOOL hidden=[entry[@"hidden"] boolValue] || [rank[uid][@"hidden"] boolValue] || [pushed[uid][@"hidden"] boolValue];
        row[@"hidden"]=@(hidden);
        NSDictionary *metric=hidden ? nil : LAAudienceMetric(nil,rank[uid],pushed[uid]);
        row[@"contribution"]=LAAudienceMetricScore(metric);
        row[@"source"]=DyyinLAText(metric[@"source"]);
        row[@"sourceLabel"]=DyyinLAText(metric[@"sourceLabel"]).length ? DyyinLAText(metric[@"sourceLabel"]) : ([metric[@"source"] isEqual:@"pk_contribution"] ? @"本场PK" : @"房间贡献");
        // 官方分值缺失时用本地礼物累计兜底，明确标注来源，不冒充官方分值。
        if (!hidden && ![row[@"contribution"] length] && DyyinLAInteger(local[uid][@"contribution"]).length) {
            row[@"contribution"]=DyyinLAInteger(local[uid][@"contribution"]);
            row[@"source"]=@"gift_observed"; row[@"sourceLabel"]=@"本地累计";
        }
        row[@"pending"]=@(!hidden && waiting && ![row[@"contribution"] length]);
        if (!hidden && !waiting && ![row[@"contribution"] length]) { row[@"officialUnavailable"]=@YES; row[@"sourceLabel"]=@""; }
        [rows addObject:row];
    }
    return rows;
}

@interface DyyinLAAudienceCellV103 : DyyinLAContributorCellV103
@property(nonatomic,copy) NSDictionary *audienceRow;
@end
@implementation DyyinLAAudienceCellV103
- (void)prepareForReuse { [super prepareForReuse]; self.audienceRow=nil; }
@end

@interface DyyinLARoomGiftListV103 : UIView <UITableViewDelegate,UITableViewDataSource>
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) UILabel *info,*empty;
@property(nonatomic,strong) UIButton *back;
@property(nonatomic,weak) DyyinLAGiftLedgerV103 *ledger;
@property(nonatomic,copy) NSArray *rows;
@property(nonatomic,copy) NSString *senderKey;
@property(nonatomic,strong) NSDate *stamp;
@property(nonatomic) NSTimeInterval nextUpdate;
@property(nonatomic) BOOL incomplete;
@property(nonatomic) CGFloat savedOffset;
@end
@implementation DyyinLARoomGiftListV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        _info=[UILabel new]; _info.font=[UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        _info.textColor=UIColor.secondaryLabelColor; _info.numberOfLines=2;
        _back=[UIButton buttonWithType:UIButtonTypeSystem]; [_back setTitle:@"‹ 返回本地榜" forState:UIControlStateNormal];
        _back.tintColor=DyyinAccent(); _back.titleLabel.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        [_back addTarget:self action:@selector(returnToList) forControlEvents:UIControlEventTouchUpInside]; _back.hidden=YES;
        _empty=[UILabel new]; _empty.numberOfLines=0; _empty.textAlignment=NSTextAlignmentCenter;
        _empty.font=[UIFont systemFontOfSize:14]; _empty.textColor=UIColor.secondaryLabelColor;
        _table=[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _table.delegate=self; _table.dataSource=self; _table.backgroundColor=UIColor.clearColor;
        _table.rowHeight=UITableViewAutomaticDimension; _table.estimatedRowHeight=70;
        _table.separatorStyle=UITableViewCellSeparatorStyleNone;
        [_table registerClass:DyyinLAContributorCellV103.class forCellReuseIdentifier:@"localSender"];
        _table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
        _table.refreshControl=[UIRefreshControl new];
        [_table.refreshControl addTarget:self action:@selector(refreshNow) forControlEvents:UIControlEventValueChanged];
        [self addSubview:_info]; [self addSubview:_back]; [self addSubview:_table];
    } return self;
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat width=self.bounds.size.width, left=self.back.hidden ? 14 : 116;
    self.back.frame=CGRectMake(6,0,106,44);
    self.info.frame=CGRectMake(left,0,MAX(0,width-left-10),44);
    self.table.frame=CGRectMake(0,44,width,MAX(0,self.bounds.size.height-44));
}
- (void)refreshNow { self.nextUpdate=0; [self showLedger:self.ledger]; [self.table.refreshControl endRefreshing]; }
- (void)returnToList {
    self.senderKey=nil; [self refreshNow]; [self.table layoutIfNeeded];
    CGFloat maxY=MAX(0,self.table.contentSize.height-self.table.bounds.size.height);
    self.table.contentOffset=CGPointMake(0,MIN(maxY,self.savedOffset));
}
- (void)showLedger:(DyyinLAGiftLedgerV103 *)ledger {
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    BOOL changed=self.ledger!=ledger || (!ledger && self.rows.count);
    if (!changed && self.nextUpdate>0 && (now<self.nextUpdate || self.table.dragging || self.table.decelerating)) return;
    if (!changed && self.nextUpdate>0 && self.stamp==ledger.updated && self.incomplete==ledger.incomplete) return;
    if (changed) { self.senderKey=nil; self.savedOffset=0; }
    self.ledger=ledger; self.nextUpdate=now+2; self.stamp=ledger.updated;
    NSArray *senders=ledger.roomSenderRows ?: @[]; NSDictionary *selected=nil;
    if (self.senderKey.length) for (NSDictionary *row in senders) if ([row[@"ledgerKey"] isEqual:self.senderKey]) { selected=row; break; }
    self.incomplete=ledger.incomplete;
    if (!selected) self.senderKey=nil;
    self.back.hidden=!selected;
    NSString *name=DyyinLAText(selected[@"name"]);
    self.info.text=selected ? [NSString stringWithFormat:@"%@ · 共 %@ 钻",name.length ? name : @"观众",DyyinLAGroupedNumber(selected[@"contribution"])] :
        self.incomplete ? @"仅统计本机入场后收到的礼物，部分消息缺失" : @"仅统计本机入场后收到的礼物，点送礼值看明细";
    self.empty.text=ledger ? @"入场后暂未收到可统计的礼物" : @"正在确认本房间…";
    NSArray *next=selected ? selected[@"gifts"] : senders;
    if (![self.rows isEqual:next]) {
        self.rows=next;
        [UIView performWithoutAnimation:^{ [self.table reloadData]; }];
    }
    self.table.backgroundView=next.count ? nil : self.empty;
    [self setNeedsLayout];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.rows.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    NSDictionary *row=self.rows[path.row];
    if (!self.senderKey.length) {
        DyyinLAContributorCellV103 *sender=[table dequeueReusableCellWithIdentifier:@"localSender" forIndexPath:path];
        NSMutableDictionary *display=[row mutableCopy];
        display[@"groupLabel"]=[NSString stringWithFormat:@"%lu 种礼物",(unsigned long)[row[@"gifts"] count]];
        display[@"sourceLabel"]=@"查看明细 ›";
        if (![DyyinLAText(row[@"name"]) length]) display[@"name"]=@"观众";
        [sender bind:display avatarURLs:[row[@"hidden"] boolValue] ? @[] : DyyinLAArray(row[@"avatarURLs"])
                 rank:[@(path.row+1) stringValue] pk:NO];
        sender.accessibilityTraits|=UIAccessibilityTraitButton;
        sender.accessibilityHint=@"查看该观众送出的礼物、数量和送礼值";
        return sender;
    }
    NSString *key=@"gift";
    UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:key];
    if (!cell) {
        cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:key];
        cell.backgroundColor=UIColor.clearColor; cell.textLabel.font=[UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        cell.detailTextLabel.font=[UIFont systemFontOfSize:12]; cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
        cell.selectionStyle=UITableViewCellSelectionStyleNone;
        UILabel *value=[UILabel new]; value.textColor=DyyinAccent(); value.textAlignment=NSTextAlignmentRight;
        value.font=[UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold]; value.adjustsFontSizeToFitWidth=YES;
        value.minimumScaleFactor=.65; cell.accessoryView=value;
    }
    NSString *name=DyyinLAText(row[@"name"]);
    cell.textLabel.text=name.length ? name : @"未命名礼物";
    NSString *unit=DyyinLAText(row[@"unit"]);
    cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ 件 · %@",DyyinLAGroupedNumber(row[@"count"]),
        unit.length ? [NSString stringWithFormat:@"%@%@ 钻/件",[row[@"unitSource"] isEqual:@"catalog"] ? @"参考价 " : @"",unit] : @"按各次单价合计"];
    UILabel *value=(UILabel *)cell.accessoryView;
    value.text=[DyyinLAGroupedNumber(row[@"total"]) stringByAppendingString:@" 钻"];
    [value sizeToFit]; value.frame=CGRectMake(0,0,MIN(value.bounds.size.width+4,table.bounds.size.width*.48),44);
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    if (self.senderKey || (NSUInteger)path.row>=self.rows.count) return;
    self.savedOffset=MAX(0,table.contentOffset.y); self.senderKey=self.rows[path.row][@"ledgerKey"];
    [self refreshNow]; table.contentOffset=CGPointZero;
}
@end

@interface DyyinLAAudienceFallbackV103 : UIView <UITableViewDataSource,UITableViewDelegate,UIGestureRecognizerDelegate>
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) UITapGestureRecognizer *profileTap;
@property(nonatomic,weak) DyyinLAAudienceCellV103 *touchedCell;
@property(nonatomic,copy) NSDictionary *touchedRow;
@property(nonatomic,copy) NSString *profileMessage;
@property(nonatomic,copy) NSString *diagText;
@property(nonatomic,copy) NSString *probeStatus;
@property(nonatomic) NSTimeInterval profileMessageUntil;
@property(nonatomic,strong) DyyinLAStateViewV103 *state;
@property(nonatomic,strong) UILabel *caption;
@property(nonatomic,copy) NSDictionary *displayPreferences;
@property(nonatomic) BOOL displayOnlyUpdate;
@property(nonatomic,strong) UIButton *original,*retry,*alternate,*diag;
@property(nonatomic,strong) DyyinLARoomGiftListV103 *giftList;
@property(nonatomic) BOOL localMode;
@property(nonatomic,copy) dispatch_block_t switchRank;
- (void)updateRoomGifts:(UIView *)sheet room:(NSString *)room;
@property(nonatomic,copy) NSArray *officialRows,*rows;
@property(nonatomic,copy) dispatch_block_t refresh,showOriginal,loadMore,copyDiagnostic;
@property(nonatomic,copy) void (^openProfile)(NSDictionary *);
@property(nonatomic) BOOL hasMore,loadingMore;
@property(nonatomic) BOOL originalMode;
- (void)updateRows:(NSArray *)rows loading:(BOOL)loading failed:(BOOL)failed authMissing:(BOOL)authMissing;
- (void)updateDisplayedRows:(NSArray *)rows;

- (void)updateContextWaiting:(BOOL)waiting;
- (void)adoptHostStyle:(UIView *)view;
- (void)showProfileMessage:(NSString *)message;
@end
@implementation DyyinLAAudienceFallbackV103
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        objc_setAssociatedObject(self,LAAudienceOverlayMarker,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        self.clipsToBounds=YES; self.backgroundColor=UIColor.systemBackgroundColor;
        _caption=[UILabel new]; _caption.font=[UIFont systemFontOfSize:11 weight:UIFontWeightMedium]; _caption.textColor=UIColor.secondaryLabelColor;
        _original=[UIButton buttonWithType:UIButtonTypeSystem]; [_original setTitle:@"原榜" forState:UIControlStateNormal];
        _original.accessibilityLabel=@"返回原始观众榜"; [_original addTarget:self action:@selector(originalPressed) forControlEvents:UIControlEventTouchUpInside];
        _retry=[UIButton buttonWithType:UIButtonTypeSystem]; [_retry setTitle:@"刷新" forState:UIControlStateNormal];
        _retry.accessibilityLabel=@"刷新在线观众贡献"; [_retry addTarget:self action:@selector(refreshPressed) forControlEvents:UIControlEventTouchUpInside];
        _alternate=[UIButton buttonWithType:UIButtonTypeSystem];
        [_alternate addTarget:self action:@selector(switchPressed) forControlEvents:UIControlEventTouchUpInside];
        _alternate.hidden=YES; [self addSubview:_alternate]; _caption.numberOfLines=2;
        _diag=[UIButton buttonWithType:UIButtonTypeSystem]; [_diag setTitle:@"诊断" forState:UIControlStateNormal];
        _diag.accessibilityLabel=@"复制前20分值诊断"; [_diag addTarget:self action:@selector(diagPressed) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_diag];
        for (UIButton *button in @[_original,_retry,_alternate,_diag]) {
            button.titleLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; button.tintColor=DyyinAccent();
            button.backgroundColor=[DyyinAccent() colorWithAlphaComponent:.14]; button.layer.cornerRadius=16;
            button.layer.cornerCurve=kCACornerCurveContinuous;
        }
        _table=[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain]; _table.dataSource=self; _table.delegate=self;
        _table.backgroundColor=UIColor.clearColor; _table.separatorStyle=UITableViewCellSeparatorStyleNone; _table.rowHeight=UITableViewAutomaticDimension; _table.estimatedRowHeight=70;
        _table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
        [self installProfileTap];
        if (DyyinOSAtLeast(15)) _table.sectionHeaderTopPadding=0;
        [_table registerClass:DyyinLAAudienceCellV103.class forCellReuseIdentifier:@"audience"];
        _table.refreshControl=[UIRefreshControl new]; [_table.refreshControl addTarget:self action:@selector(refreshPressed) forControlEvents:UIControlEventValueChanged];
        _state=[DyyinLAStateViewV103 new];
        [self addSubview:_caption]; [self addSubview:_original]; [self addSubview:_retry]; [self addSubview:_table];
        _displayPreferences=DyyinLADisplaySnapshot();
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(displayChanged:) name:DyyinPreferencesChangedNotification object:nil];
    } return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)displayChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self displayChanged:note]; }); return; }
    NSDictionary *next=DyyinLADisplaySnapshot(); if ([next isEqual:self.displayPreferences]) return; self.displayPreferences=next;
    self.touchedCell=nil; self.touchedRow=nil; self.displayOnlyUpdate=YES;
    [UIView performWithoutAnimation:^{ [self.table reloadData]; [self.table layoutIfNeeded]; }];
    self.displayOnlyUpdate=NO;
}

- (void)showProfileMessage:(NSString *)message {
    self.profileMessage=message; self.profileMessageUntil=NSProcessInfo.processInfo.systemUptime+4;
    self.caption.text=message;
}
- (void)installProfileTap {
    if (self.profileTap) return;
    UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(profileTapped:)];

    tap.cancelsTouchesInView=YES; tap.delaysTouchesBegan=NO; tap.delaysTouchesEnded=YES; tap.delegate=self;

    [tap requireGestureRecognizerToFail:self.table.panGestureRecognizer];
    [self.table addGestureRecognizer:tap]; self.profileTap=tap;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (gesture!=self.profileTap) return NO;
    self.touchedCell=nil; self.touchedRow=nil;
    if (self.originalMode || !self.window || self.table.dragging || self.table.decelerating) return NO;
    if (![touch.view isDescendantOfView:self.table]) return NO;
    NSIndexPath *path=[self.table indexPathForRowAtPoint:[touch locationInView:self.table]];
    if (!path || path.section!=0 || path.row<0 || (NSUInteger)path.row>=self.rows.count) return NO;
    DyyinLAAudienceCellV103 *cell=(id)[self.table cellForRowAtIndexPath:path];
    if (![cell isKindOfClass:DyyinLAAudienceCellV103.class] || !cell.audienceRow) return NO;
    self.touchedCell=cell; self.touchedRow=cell.audienceRow;
     return YES;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return gesture==self.profileTap && [other isKindOfClass:UITapGestureRecognizer.class];
}
- (void)profileTapped:(UITapGestureRecognizer *)tap {
    if (tap!=self.profileTap || tap.state!=UIGestureRecognizerStateRecognized) return;
    DyyinLAAudienceCellV103 *cell=self.touchedCell; NSDictionary *rendered=self.touchedRow;
    self.touchedCell=nil; self.touchedRow=nil;
    if (self.originalMode || !self.window || self.table.dragging || self.table.decelerating || !rendered) return;
    NSIndexPath *path=[self.table indexPathForRowAtPoint:[tap locationInView:self.table]];
    if (!path || path.section!=0 || path.row<0 || (NSUInteger)path.row>=self.rows.count ||
        [self.table cellForRowAtIndexPath:path]!=cell ||
        ![DyyinLAText(cell.audienceRow[@"uid"]) isEqual:DyyinLAText(rendered[@"uid"])] ||
        ![DyyinLAText(cell.audienceRow[@"sec"]) isEqual:DyyinLAText(rendered[@"sec"])]) {
        [self showProfileMessage:@"榜单刚刚更新，请再点一次"]; return;
    }

    if (self.openProfile) self.openProfile(rendered);
}

- (void)adoptHostStyle:(UIView *)view {
    self.overrideUserInterfaceStyle=view.traitCollection.userInterfaceStyle;
    self.backgroundColor=UIColor.systemBackgroundColor;

    NSUInteger depth=0;
    for (UIView *parent=view;parent && ![parent isKindOfClass:UIWindow.class] && depth++<8;parent=parent.superview) {
        UIColor *color=[parent.backgroundColor resolvedColorWithTraitCollection:parent.traitCollection];
        CGFloat r=0,g=0,b=0,a=0;
        if (![color getRed:&r green:&g blue:&b alpha:&a] || a<.98) continue;
        self.overrideUserInterfaceStyle=(.2126*r+.7152*g+.0722*b)>.45 ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
        self.backgroundColor=color; break;
    }
    if (self.originalMode) self.backgroundColor=UIColor.clearColor;
}
- (void)updateRoomGifts:(UIView *)sheet room:(NSString *)room {
    if (!self.giftList) { self.giftList=[DyyinLARoomGiftListV103 new]; [self addSubview:self.giftList]; [self setNeedsLayout]; }
    self.caption.text=@"本地礼物榜";
    [self.giftList showLedger:DyyinLARoomGifts(sheet,room)];
}
- (void)switchPressed { if (self.switchRank) self.switchRank(); }
- (void)setOriginalMode:(BOOL)originalMode {
    _originalMode=originalMode;
    BOOL front=DyyinBool(@"liveAnalysis.audienceValues");
    self.alternate.hidden=!front || !DyyinBool(@"liveAnalysis.localGiftRank");
    [self.alternate setTitle:self.localMode ? @"前 9" : @"本地榜" forState:UIControlStateNormal];
    if (!self.localMode && self.giftList) { [self.giftList removeFromSuperview]; self.giftList=nil; }
    self.table.hidden=originalMode || self.localMode; self.caption.hidden=originalMode; self.retry.hidden=originalMode;
    [self.original setTitle:originalMode ? (front ? @"前20送礼值" : @"本地榜") : @"原榜" forState:UIControlStateNormal];
    self.original.backgroundColor=originalMode ? UIColor.secondarySystemBackgroundColor : [DyyinAccent() colorWithAlphaComponent:.14];
    self.original.accessibilityLabel=originalMode ? (front ? @"切换并刷新在线观众前20送礼值" : @"切换到本地礼物榜") : @"查看原始观众榜";
    self.alternate.backgroundColor=self.original.backgroundColor;
    self.retry.accessibilityLabel=self.localMode ? @"刷新本地礼物榜" : @"刷新在线观众贡献";
    if (originalMode || self.localMode) [self.table.refreshControl endRefreshing];
    [self setNeedsLayout];
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.originalMode) return CGRectContainsPoint(self.original.frame,point) || (!self.alternate.hidden && CGRectContainsPoint(self.alternate.frame,point));
    return [super pointInside:point withEvent:event];
}
- (void)layoutSubviews { [super layoutSubviews];
    CGFloat width=self.bounds.size.width; self.caption.frame=CGRectMake(12,0,MAX(0,width-(self.alternate.hidden ? 202 : 264)),48);
    self.diag.frame=CGRectMake(MAX(2,width-(self.alternate.hidden ? 188 : 250)),self.originalMode ? MAX(0,self.bounds.size.height-44) : 8,56,32);
    self.diag.hidden=self.originalMode || self.localMode;
    self.giftList.frame=CGRectMake(0,48,width,MAX(0,self.bounds.size.height-48));
    self.alternate.frame=CGRectMake(MAX(2,width-188),self.originalMode ? MAX(0,self.bounds.size.height-44) : 8,56,32);
    self.retry.frame=CGRectMake(width-126,8,54,32);
    self.original.frame=self.originalMode ? CGRectMake(MAX(8,width-126),MAX(0,self.bounds.size.height-44),114,32) : CGRectMake(width-66,8,54,32);
    self.table.frame=CGRectMake(0,48,width,MAX(0,self.bounds.size.height-48));
}

- (void)originalPressed { if (self.showOriginal) self.showOriginal(); }
- (void)diagPressed { if (self.copyDiagnostic) self.copyDiagnostic(); }
- (void)refreshPressed { if (self.localMode) [self.giftList refreshNow]; else if (self.refresh) self.refresh(); }
- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (!self.displayOnlyUpdate && self.rows.count && self.hasMore && !self.loadingMore && scroll.contentOffset.y+scroll.bounds.size.height>=scroll.contentSize.height-180 && self.loadMore) self.loadMore();
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return self.rows.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    DyyinLAAudienceCellV103 *cell=[table dequeueReusableCellWithIdentifier:@"audience" forIndexPath:path];
    NSDictionary *row=self.rows[path.row];
    cell.audienceRow=row;
    cell.accessibilityTraits|=UIAccessibilityTraitButton; cell.accessibilityHint=[row[@"profileUnavailable"] boolValue] ? @"暂无可打开的主页资料" : @"点按查看该用户主页";
    [cell bind:row avatarURLs:DyyinLAArray(row[@"avatarURLs"]) rank:DyyinLAText(row[@"rank"]) pk:[row[@"source"] isEqual:@"pk_contribution"]];
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (self.originalMode || table!=self.table || path.section!=0 || path.row<0 || (NSUInteger)path.row>=self.rows.count) return;
    DyyinLAAudienceCellV103 *cell=(id)[table cellForRowAtIndexPath:path];
    NSDictionary *row=[cell isKindOfClass:DyyinLAAudienceCellV103.class] ? cell.audienceRow : nil;

    if (self.profileTap.state==UIGestureRecognizerStateRecognized) return;

    if (row && self.openProfile) self.openProfile(row);
}
- (void)updateContextWaiting:(BOOL)waiting {
    [self updateRows:@[] loading:waiting failed:!waiting authMissing:NO];
    self.caption.text=waiting ? @"正在确认本房间…" : @"暂未确认本房间";
    [self.state setTitle:waiting ? @"正在连接本房间贡献数据" : @"本房间信息暂未就绪"
        detail:waiting ? @"确认后将按用户显示贡献值" : @"可刷新重试，或返回原榜查看" loading:waiting];
}
- (void)updateDisplayedRows:(NSArray *)rows {
    NSArray *next=[rows isKindOfClass:NSArray.class] ? [rows copy] : @[];
    if (![self.rows isEqual:next]) {
        BOOL first=!self.rows.count && next.count;
        NSArray *oldIDs=[self.rows valueForKey:@"uid"], *newIDs=[next valueForKey:@"uid"];
        BOOL reordered=![oldIDs isEqual:newIDs];
        if (reordered && (self.table.dragging || self.table.decelerating)) return;
        if (reordered) {
            NSIndexPath *firstPath=[self.table.indexPathsForVisibleRows sortedArrayUsingSelector:@selector(compare:)].firstObject;
            NSString *top=firstPath && firstPath.row>=0 && (NSUInteger)firstPath.row<self.rows.count ? self.rows[firstPath.row][@"uid"] : nil;
            CGFloat distance=firstPath ? self.table.contentOffset.y-CGRectGetMinY([self.table rectForRowAtIndexPath:firstPath]) : 0;
            self.rows=next; [self.table reloadData]; [self.table layoutIfNeeded];
            BOOL atTop=self.table.contentOffset.y<=0 || (firstPath.row==0 && distance<=0);
            NSUInteger position=top && !atTop ? [newIDs indexOfObject:top] : NSNotFound;
            if (position!=NSNotFound) {
                CGFloat y=CGRectGetMinY([self.table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:position inSection:0]])+distance;
                self.table.contentOffset=CGPointMake(0,MAX(0,MIN(y,self.table.contentSize.height-self.table.bounds.size.height)));
            }
        } else {
            self.rows=next;
            for (NSIndexPath *path in self.table.indexPathsForVisibleRows) if (path.row>=0 && (NSUInteger)path.row<next.count) {
                DyyinLAAudienceCellV103 *cell=(id)[self.table cellForRowAtIndexPath:path]; NSDictionary *row=next[path.row];
                cell.audienceRow=row;
                [cell bind:row avatarURLs:DyyinLAArray(row[@"avatarURLs"]) rank:DyyinLAText(row[@"rank"]) pk:[row[@"source"] isEqual:@"pk_contribution"]];
            }
        }
        if (first && !UIAccessibilityIsReduceMotionEnabled()) {
            self.table.alpha=0; [UIView animateWithDuration:.22 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{ self.table.alpha=1; } completion:nil];
        }
    }
    self.table.backgroundView=self.rows.count ? nil : self.state;
}
- (void)updateRows:(NSArray *)rows loading:(BOOL)loading failed:(BOOL)failed authMissing:(BOOL)authMissing {
    self.retry.enabled=!loading && !self.loadingMore;
    self.caption.text=self.profileMessage.length && NSProcessInfo.processInfo.systemUptime<self.profileMessageUntil ? self.profileMessage :
        self.probeStatus.length ? self.probeStatus :
        loading ? (self.rows.count ? @"正在刷新前20名…" : @"正在读取前20名…") : failed || authMissing ? @"刷新未完成，可重试" : @"在线观众 · 前20送礼值";
    if (!loading) [self.table.refreshControl endRefreshing];
    self.officialRows=[rows isKindOfClass:NSArray.class] ? [rows copy] : @[];
    [self updateDisplayedRows:self.officialRows];
    if (!self.rows.count) [self.state setTitle:loading ? @"正在读取在线观众" : authMissing ? @"登录状态暂不可用" : failed ? @"观众列表读取失败" : @"暂无在线观众数据"
        detail:loading ? @"正在连接本房间贡献数据" : self.diagText.length ? self.diagText : authMissing ? @"可刷新重试，或返回原榜查看" : failed ? @"点击刷新重试，或返回原榜查看" : @"下拉刷新，查看最新观众" loading:loading];
}
@end

@interface DyyinLAAudienceSheetV103 : NSObject
@property(nonatomic,weak) UIView *sheet,*page;
@property(nonatomic,weak) id container;
@property(nonatomic,weak) id fragment;
@property(nonatomic,copy) NSString *room,*owner,*anchor,*anchorSec,*pushAnchor;
@property(nonatomic) NSUInteger revision, ticket;
@property(nonatomic,strong) NSHashTable<UIView *> *decorated;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) DyyinLAClientV103 *client;
@property(nonatomic,strong) DyyinLAPushV103 *push;
@property(nonatomic,copy) NSDictionary *scores;
@property(nonatomic,copy) NSArray *snapshot,*pendingRows;
@property(nonatomic) NSUInteger nextOffset,pageOffset,refreshTarget,pageFailures;
@property(nonatomic) BOOL hasMore,loadingMore,inFlight;
@property(nonatomic) NSTimeInterval retryAt,requestDeadline;
@property(nonatomic,strong) DyyinLAAudienceFallbackV103 *fallback;
@property(nonatomic,weak) UIView *fallbackSlot;
@property(nonatomic) BOOL slotInteraction,slotAccessibility,prefersOriginal,prefersLocal;
@property(nonatomic) BOOL openingProfile;
@property(nonatomic) BOOL opened,requested,loading,authMissing,readFailed,stopped,contextMissing,ticking;
@property(nonatomic,copy) NSString *diagText;
@property(nonatomic,copy) NSDictionary *diagResponse,*diagParams;
@property(nonatomic,copy) NSString *diagError;
@property(nonatomic,strong) DyyinLAClientV103 *probeClient;
@property(nonatomic,copy) NSString *probeText,*probeStatus;
@property(nonatomic) BOOL probing;
@property(nonatomic) NSUInteger probeGeneration,probeDone;
@property(nonatomic) NSTimeInterval created,lastVisible,lastRequest;
@property(nonatomic) NSTimeInterval loadingDeadline,contextDeadline;
@end
@implementation DyyinLAAudienceSheetV103
- (void)clearRows { for (UIView *v in self.decorated.allObjects) LAClearWrapper(v); [self.decorated removeAllObjects]; }
- (void)cancelProbe { self.probeGeneration++; self.probing=NO; [self.probeClient cancel]; self.probeClient=nil; }
- (void)leaveTab {
    // 不取消探针：tick 每0.4秒检测页面，瞬时检测失败也会走 leaveTab，误杀会导致探针静默死亡无提示。
    // 探针用启动时捕获的 room/anchor 继续跑，切到别的房间由 step 的 room 校验收尾复制。
    [self removeFallback]; self.snapshot=nil; self.page=nil; self.pendingRows=nil;
    self.nextOffset=0; self.pageOffset=0; self.hasMore=NO; self.loadingMore=NO; self.inFlight=NO; self.retryAt=0; self.requestDeadline=0;
    if (self.opened || self.loading || self.authMissing) { self.ticket++; [self.client cancel]; [self.push close]; self.push=nil; self.scores=nil; self.loading=NO; self.loadingDeadline=0; self.authMissing=NO; self.readFailed=NO; self.requested=NO; self.opened=NO; }
    [self clearRows];
}
- (void)stop {  [self cancelProbe]; self.stopped=YES; [self.timer invalidate]; self.timer=nil; [self leaveTab]; [LAActiveAudienceSheets removeObject:self]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [self removeFallback]; [_timer invalidate]; [_client cancel]; [_push close]; for (UIView *v in _decorated.allObjects) LAClearWrapper(v); }
- (void)start {

    NSString *preferred=DyyinString(@"liveAnalysis.audienceDefault");
    self.prefersOriginal=[preferred isEqual:@"original"];
    self.prefersLocal=!self.prefersOriginal && DyyinBool(@"liveAnalysis.localGiftRank") &&
        ([preferred isEqual:@"local"] || !DyyinBool(@"liveAnalysis.audienceValues"));
    self.owner=DyyinCurrentAccountID() ?: @""; self.revision=DyyinLACredentialRevision(); self.created=NSProcessInfo.processInfo.systemUptime;
    self.contextDeadline=self.created+8;
    if (!LAActiveAudienceSheets) LAActiveAudienceSheets=[NSHashTable weakObjectsHashTable]; [LAActiveAudienceSheets addObject:self];
    DyyinLANativeCaptureInstall();
    self.decorated=[NSHashTable weakObjectsHashTable]; self.client=[DyyinLAClientV103 new]; __weak typeof(self) weak=self;
    self.timer=[NSTimer timerWithTimeInterval:.4 repeats:YES block:^(NSTimer *timer){ if (weak) [weak tick]; else [timer invalidate]; }];
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes]; [self tick];
}
- (void)connectPush {
    if (!self.room.length || (self.push && [self.pushAnchor ?: @"" isEqual:self.anchor ?: @""])) return;
    [self.push close]; self.pushAnchor=self.anchor;
    self.push=[DyyinLAPushV103 new];
    __weak typeof(self) weak=self; __weak DyyinLAPushV103 *connection=self.push;
    self.push.changed=^{
        if (!weak.opened || weak.push!=connection) return;
        [weak tick];
    };
    [self.push connectAudienceRoom:self.room anchor:self.anchor];
}

- (NSDictionary *)localScoreIndex {
    // 两本账：进房即记录的 entry 账本（DyyinLARoomGifts）+ 打开面板后 push 账本。
    // 此前只读 push 账本，进房到开面板之间的礼物全漏。每人取较大值避免同一礼物双计。
    // 1.1-24 持久化：按 anchor_id 存 NSUserDefaults，跨场次保留；与本场账本每人取较大值。
    NSMutableDictionary *index=[NSMutableDictionary new];
    DyyinLAGiftLedgerV103 *roomLedger=DyyinLARoomGifts(self.sheet,self.room);
    for (DyyinLAGiftLedgerV103 *ledger in @[roomLedger ?: (id)NSNull.null,self.push.giftLedger ?: (id)NSNull.null]) {
        if ((id)ledger==NSNull.null) continue;
        for (NSDictionary *row in [ledger rowsForAnchor:self.anchor]) {
            NSString *uid=DyyinLAIdentifier(row[@"uid"]);
            NSString *value=DyyinLAInteger(row[@"contribution"]);
            if (!uid || [row[@"hidden"] boolValue] || !value.length) continue;
            if (!index[uid] || strtoull(value.UTF8String,NULL,10)>strtoull(DyyinLAInteger(index[uid][@"contribution"]).UTF8String,NULL,10)) index[uid]=row;
        }
    }
    NSString *anchor=DyyinLAIdentifier(self.anchor);
    if (anchor) {
        static NSMutableDictionary *storedCache; static NSString *storedAnchor; static NSTimeInterval lastSave;
        if (![storedAnchor isEqual:anchor]) {
            storedAnchor=anchor;
            NSDictionary *all=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"dyyin.giftLedger.v1"];
            storedCache=[DyyinLAObject(all[anchor]) mutableCopy] ?: [NSMutableDictionary new];
        }
        BOOL changed=NO;
        for (NSString *uid in index) {
            NSString *value=DyyinLAInteger(index[uid][@"contribution"]);
            if (value.length && strtoull(value.UTF8String,NULL,10)>strtoull(DyyinLAInteger(storedCache[uid]).UTF8String,NULL,10)) {
                storedCache[uid]=value; changed=YES;
            }
        }
        for (NSString *uid in storedCache) {
            NSString *value=DyyinLAInteger(storedCache[uid]);
            if (!value.length || [value isEqual:@"0"]) continue;
            if (!index[uid] || strtoull(value.UTF8String,NULL,10)>strtoull(DyyinLAInteger(index[uid][@"contribution"]).UTF8String,NULL,10))
                index[uid]=@{@"uid":uid,@"contribution":value,@"source":@"gift_observed",@"sourceLabel":@"本地累计"};
        }
        NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
        if (changed && now-lastSave>5) {
            lastSave=now;
            NSMutableDictionary *all=[[NSUserDefaults.standardUserDefaults dictionaryForKey:@"dyyin.giftLedger.v1"] mutableCopy] ?: [NSMutableDictionary new];
            all[anchor]=storedCache.copy;
            [NSUserDefaults.standardUserDefaults setObject:all forKey:@"dyyin.giftLedger.v1"];
        }
    }
    return index;
}
// 1.1-24 原生请求捕获接入：用户点千钻贡献页签时 App 自己发的请求若带真实分值，
// 直接接入前20行（来源标注千钻贡献）；房间对不上或无真实分值则不接入。
- (NSUInteger)applyCapturedScores {
    NSUInteger applied=0;
    // 原生记录优先接入（getter 原生在前、插件在后，故正序找最新原生需两遍：先原生倒序，再插件倒序）。
    NSMutableArray *ordered=[NSMutableArray array];
    for (NSDictionary *record in DyyinLANativeCapturedRequests().reverseObjectEnumerator)
        if (![record[@"own"] boolValue]) [ordered addObject:record];
    for (NSDictionary *record in DyyinLANativeCapturedRequests().reverseObjectEnumerator)
        if ([record[@"own"] boolValue]) [ordered addObject:record];
    for (NSDictionary *record in ordered) {
        if (![record[@"real"] boolValue]) continue;
        NSString *recordRoom=DyyinLAIdentifier(record[@"params"][@"room_id"]);
        if (recordRoom && self.room.length && ![recordRoom isEqual:self.room]) continue;
        NSDictionary *realScores=record[@"realScores"];
        if (!realScores.count) continue;
        NSMutableDictionary *merged=[self.scores mutableCopy] ?: [NSMutableDictionary new];
        for (NSString *uid in realScores) {
            if (![[self.snapshot valueForKey:@"uid"] containsObject:uid]) continue;
            if ([merged[uid][@"score"] length]) continue;
            merged[uid]=@{@"uid":uid,@"score":realScores[uid],@"source":@"official_diamond",@"sourceLabel":@"千钻贡献"};
            applied++;
        }
        if (applied) { self.scores=merged; [self tick]; }
        break;
    }
    return applied;
}
static NSString *LADiagMask(NSString *value) {
    if (!value.length) return @"无";
    return [NSString stringWithFormat:@"长度%lu末2位%@",(unsigned long)value.length,value.length>=2 ? [value substringFromIndex:value.length-2] : value];
}
static void LADiagWalk(id value,NSString *path,NSUInteger depth,NSMutableArray *lines) {
    if (lines.count>=160) return;
    if ([value isKindOfClass:NSDictionary.class]) {
        [lines addObject:[NSString stringWithFormat:@"%@ = {dict %lu}",path,(unsigned long)[value count]]];
        if (depth>=5) return;
        for (id key in [[value allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            if (![key isKindOfClass:NSString.class]) continue;
            LADiagWalk(value[key],[NSString stringWithFormat:@"%@.%@",path,key],depth+1,lines);
            if (lines.count>=160) return;
        }
    } else if ([value isKindOfClass:NSArray.class]) {
        [lines addObject:[NSString stringWithFormat:@"%@ = [array %lu]",path,(unsigned long)[value count]]];
        if (depth<5 && [value count]) LADiagWalk(value[0],[path stringByAppendingString:@"[0]"],depth+1,lines);
    } else if ([value isKindOfClass:NSNumber.class]) {
        NSString *lower=path.lowercaseString;
        BOOL sensitive=[lower containsString:@"uid"] || [lower containsString:@"_id"] || [lower containsString:@"sec"];
        [lines addObject:sensitive ? [path stringByAppendingString:@" = <number>"] : [NSString stringWithFormat:@"%@ = %@",path,value]];
    } else if ([value isKindOfClass:NSString.class]) {
        NSString *lower=path.lowercaseString;
        BOOL sensitive=[lower containsString:@"uid"] || [lower containsString:@"_id"] || [lower containsString:@"sec"] ||
            [lower containsString:@"url"] || [lower containsString:@"nickname"] || [lower containsString:@"name"];
        [lines addObject:(sensitive || [value length]>24) ? [NSString stringWithFormat:@"%@ = <string len=%lu>",path,(unsigned long)[value length]]
            : [NSString stringWithFormat:@"%@ = \"%@\"",path,value]];
    } else {
        [lines addObject:[NSString stringWithFormat:@"%@ = <%@>",path,value ? NSStringFromClass([value class]) : @"null"]];
    }
}
- (NSString *)audienceDiagnosticText {
    NSMutableArray *lines=[NSMutableArray arrayWithObject:@"【前20送礼值诊断】"];
    NSDictionary *params=self.diagParams ?: @{};
    [lines addObject:[NSString stringWithFormat:@"请求 route=audience rank_type=%@ count=%@ offset=%@ req_from=%@ room_id=%@ anchor_id=%@ sec_anchor_id=%@",
        params[@"rank_type"] ?: @"无",params[@"count"] ?: @"无",params[@"offset"] ?: @"无",params[@"req_from"] ?: @"无",
        LADiagMask(DyyinLAText(params[@"room_id"])),LADiagMask(DyyinLAText(params[@"anchor_id"])),LADiagMask(DyyinLAText(params[@"sec_anchor_id"]))]];
    [lines addObject:[NSString stringWithFormat:@"响应错误: %@",self.diagError ?: @"无"]];
    NSDictionary *response=self.diagResponse;
    [lines addObject:[NSString stringWithFormat:@"响应 status_code=%@ 抖音功能优化_source=%@ 抖音功能优化_rank_type=%@",
        DyyinLAInteger(response[@"status_code"]) ?: @"无",DyyinLAText(response[@"dyyin_source"]) ?: @"无",DyyinLAText(response[@"dyyin_rank_type"]) ?: @"无"]];
    if (response) LADiagWalk(response,@"$",0,lines);
    else [lines addObject:@"响应为空（未收到或已丢弃）"];
    NSUInteger scored=0; for (NSDictionary *row in self.scores.allValues) if ([row[@"score"] length]) scored++;
    [lines addObject:[NSString stringWithFormat:@"榜单行=%lu ranklist分值行=%lu 本地累计行=%lu diagText=%@",
        (unsigned long)self.snapshot.count,(unsigned long)scored,(unsigned long)[self localScoreIndex].count,self.diagText ?: @"无"]];
    [lines addObject:self.push.diagnosticSummary ?: @"push未连接"];
    DyyinLAGiftLedgerV103 *roomLedger=DyyinLARoomGifts(self.sheet,self.room);
    [lines addObject:[NSString stringWithFormat:@"进房账本行=%lu 起始=%@ push账本行=%lu",
        (unsigned long)roomLedger.rows.count,roomLedger.startedAt ?: @"无",(unsigned long)self.push.giftLedger.rows.count]];
    NSUInteger capturedApplied=[self applyCapturedScores];
    NSMutableArray *captureLines=[NSMutableArray arrayWithObject:[NSString stringWithFormat:
        @"【原生请求捕获】hook=%@ 记录=%lu条 已接入前20=%lu行（先点千钻贡献/星守护页签再开贡献榜点诊断）",
        DyyinLANativeCaptureInstalled()?@"已安装":@"未安装",(unsigned long)DyyinLANativeCapturedRequests().count,(unsigned long)capturedApplied]];
    // 1.1-26 原生记录按route去重（同path+rank_type只留最新一条），守护相关route标★。
    NSMutableArray *displayRecords=[NSMutableArray array];
    NSMutableSet *seenRoutes=[NSMutableSet set];
    for (NSDictionary *record in DyyinLANativeCapturedRequests().reverseObjectEnumerator) {
        if ([record[@"own"] boolValue]) { [displayRecords insertObject:record atIndex:0]; continue; }
        NSString *routeKey=[NSString stringWithFormat:@"%@|%@",record[@"path"],
            record[@"params"][@"rank_type"] ?: record[@"params"][@"ranklist_type"] ?: @""];
        if ([seenRoutes containsObject:routeKey]) continue;
        [seenRoutes addObject:routeKey];
        [displayRecords insertObject:record atIndex:0];
    }
    for (NSDictionary *record in displayRecords) {
        NSDictionary *cp=record[@"params"];
        NSString *lowerPath=[record[@"path"] lowercaseString];
        BOOL guardRoute=![record[@"own"] boolValue] &&
            ([lowerPath containsString:@"guard"]||[lowerPath containsString:@"fansclub"]||
             [lowerPath containsString:@"fans_club"]||[lowerPath containsString:@"rank"]||
             [lowerPath containsString:@"contribution"]||[lowerPath containsString:@"diamond"]);
        [captureLines addObject:[NSString stringWithFormat:@"%@ %@%@ rank_type=%@ req_from=%@ count=%@ room_id=%@ anchor_id=%@ status=%@ ranks=%@ %@%@ resp=%@",
            record[@"own"] && [record[@"own"] boolValue] ? @"[插件]" : (guardRoute ? @"[原生★守护相关]" : @"[原生]"),
            [NSString stringWithFormat:@"[%@]%@",record[@"source"] ?: @"",record[@"path"]],
            [record[@"real"] boolValue] ? @" ★真实分值" : @"",
            cp[@"rank_type"] ?: cp[@"ranklist_type"] ?: @"无",cp[@"req_from"] ?: @"无",cp[@"count"] ?: @"无",
            LADiagMask(DyyinLAText(cp[@"room_id"])),LADiagMask(DyyinLAText(cp[@"anchor_id"])),
            record[@"status"],record[@"ranks"],record[@"samples"],
            [record[@"realScores"] count] ? [NSString stringWithFormat:@" realScores=%lu行",(unsigned long)[record[@"realScores"] count]] : @"",
            record[@"responseClass"]]];
        if ([record[@"targetSet"] boolValue] || [record[@"guardMarks"] length])
            [captureLines addObject:[NSString stringWithFormat:@"  目标uid%@%@",
                [record[@"targetSet"] boolValue] ? ([record[@"targetFound"] boolValue] ? @"出现" : @"未出现") : @"未设定",
                [record[@"guardMarks"] length] ? [NSString stringWithFormat:@" 守护字段:%@",record[@"guardMarks"]] : @""]];
    }
    [lines addObject:[captureLines componentsJoinedByString:@"\n"]];
    [lines addObject:self.probeText ?: @"【接口探针】未运行"];
    return [lines componentsJoinedByString:@"\n"];
}

// 接口探针：点诊断时并行3路找前20真实贡献值（单组3秒必结算，总≤30秒）：
// ①rank_type/req_from/count 组合（含千钻贡献页签候选 rank_type 32/33/35/37-43）；
// ②前20每位资料卡 contributor（ranking/contributionCount/index）与 giftExhibitionHomeStats。
// 探针走原生登录态通道（probeMode 跳过限流队列与网页回落，见 Transport）；直连网页访客态曾 err422/20003。
// 任一探到真实分值/贡献数直接接入前20行并标注来源；探不到诊断如实记录每组样本，行内显示本地累计+官方未开放。
- (void)runProbeThenCopyDiagnostic {
    if (self.probing) { DyyinToast(self.probeStatus.length ? self.probeStatus :
        [NSString stringWithFormat:@"探针运行中 已完成%lu组",(unsigned long)self.probeDone]); return; }
    if (!self.room.length || !self.anchor.length) {
        UIPasteboard.generalPasteboard.string=[self audienceDiagnosticText];
        self.probeStatus=@"探针未运行（房间上下文缺失）· 诊断已复制";
        self.fallback.probeStatus=self.probeStatus;
        DyyinToast(@"诊断已复制（探针未运行）"); return;
    }
    self.probing=YES; self.probeDone=0;
    NSUInteger generation=++self.probeGeneration;
    NSString *room=[self.room copy], *anchor=[self.anchor copy], *anchorSec=[self.anchorSec copy] ?: @"";
    NSTimeInterval deadline=NSProcessInfo.processInfo.systemUptime+30;
    NSArray *combos=@[
        @[@"1",@"2",@"9"],@[@"2",@"2",@"9"],@[@"3",@"2",@"9"],@[@"18",@"2",@"9"],
        @[@"22",@"2",@"9"],@[@"34",@"2",@"9"],@[@"30",@"0",@"9"],@[@"30",@"1",@"9"],
        @[@"30",@"",@"9"],@[@"30",@"2",@"100"],@[@"18",@"0",@"100"],@[@"3",@"2",@"100"],
        @[@"32",@"2",@"20",@"千钻候选"],@[@"33",@"2",@"20",@"千钻候选"],@[@"35",@"2",@"20",@"千钻候选"],
        @[@"37",@"2",@"20",@"千钻候选"],@[@"38",@"2",@"20",@"千钻候选"],@[@"39",@"2",@"20",@"千钻候选"],
        @[@"40",@"2",@"20",@"千钻候选"],@[@"41",@"2",@"20",@"千钻候选"],@[@"42",@"2",@"20",@"千钻候选"],
        @[@"43",@"2",@"20",@"千钻候选"]];
    NSMutableArray *results=[NSMutableArray arrayWithCapacity:combos.count];
    for (NSUInteger i=0;i<combos.count;i++) [results addObject:@""];
    NSMutableArray *clients=[NSMutableArray array];
    // 资料卡探针对象：当前前20非隐身行（uid/sec/rank），contributor/giftExhibition 逐位核对。
    NSMutableArray *cardTargets=[NSMutableArray array];
    for (NSDictionary *row in self.snapshot) {
        NSString *uid=DyyinLAIdentifier(row[@"uid"]);
        if (!uid || [row[@"hidden"] boolValue]) continue;
        [cardTargets addObject:@{@"uid":uid,@"sec":DyyinLAText(row[@"sec"]) ?: @"",@"rank":DyyinLAInteger(row[@"rank"]) ?: [@(cardTargets.count+1) stringValue]}];
        if (cardTargets.count>=20) break;
    }
    NSUInteger totalGroups=combos.count+cardTargets.count;
    NSMutableArray *cardResults=[NSMutableArray arrayWithCapacity:cardTargets.count];
    for (NSUInteger i=0;i<cardTargets.count;i++) [cardResults addObject:@""];
    NSMutableArray *cardApis=[NSMutableArray array];
    __weak typeof(self) weak=self;
    __block BOOL finished=NO, realFound=NO;
    __block NSUInteger nextIndex=0, inFlight=0, doneCount=0, comboDone=0;
    __block NSUInteger cardNext=0, cardInFlight=0; __block BOOL cardPhaseStarted=NO;
    __block void (^finish)(NSString *);
    __block void (^launch)(void);
    __block void (^launchCard)(void);
    finish=^(NSString *note){
        DyyinLAAudienceSheetV103 *sheet=weak;
        if (finished) return; finished=YES;
        for (DyyinLAClientV103 *client in clients) [client cancel];
        NSMutableArray *lines=[NSMutableArray arrayWithObject:@"【接口探针】rank_type组合+千钻候选+前20资料卡contributor/礼物展馆 并行3路原生登录态试探（单组≤3秒，总≤30秒）"];
        for (NSUInteger i=0;i<combos.count;i++) {
            if ([results[i] length]) [lines addObject:results[i]];
            else {
                NSArray *combo=combos[i];
                [lines addObject:[NSString stringWithFormat:@"rank_type=%@ req_from=%@ count=%@ 未完成（%@）",
                    combo[0],[combo[1] length]?combo[1]:@"无",combo[2],note ?: @"探针提前结束"]];
            }
        }
        [lines addObject:@"【资料卡探针】contributor/giftExhibitionHomeStats（前20逐位）"];
        for (NSUInteger i=0;i<cardTargets.count;i++) {
            if ([cardResults[i] length]) [lines addObject:cardResults[i]];
            else [lines addObject:[NSString stringWithFormat:@"资料卡 #%@ 未完成（%@）",cardTargets[i][@"rank"],note ?: @"探针提前结束"]];
        }
        if (!cardTargets.count) [lines addObject:@"资料卡 无可探对象（前20为空或全隐身）"];
        if (note) [lines addObject:note];
        if (sheet && sheet.probeGeneration==generation) {
            sheet.probing=NO; sheet.probeDone=doneCount;
            [sheet.probeClient cancel]; sheet.probeClient=nil;
            sheet.probeText=[lines componentsJoinedByString:@"\n"];
            sheet.probeStatus=[NSString stringWithFormat:@"探针完成 %lu/%lu · %@ · 诊断已复制",
                (unsigned long)doneCount,(unsigned long)totalGroups, realFound ? @"探到真实分值" : @"未探到真实分值"];
            sheet.fallback.probeStatus=sheet.probeStatus;
            UIPasteboard.generalPasteboard.string=[sheet audienceDiagnosticText];
            [sheet tick];
        } else {
            UIPasteboard.generalPasteboard.string=[lines componentsJoinedByString:@"\n"];
        }
        DyyinToast([NSString stringWithFormat:@"诊断已复制（完成%lu/%lu）",(unsigned long)doneCount,(unsigned long)totalGroups]);
        launch=nil; launchCard=nil; // 断开自持有环
    };
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-retain-cycles" // launch 自持有防释放，finish 置 nil 断开
    launch=^{
        DyyinLAAudienceSheetV103 *sheet=weak;
        if (finished) return;
        if (!sheet || sheet.probeGeneration!=generation) { finish(@"探针已取消，以上为已完成部分"); return; }
        if (sheet.stopped) { finish(@"面板已关闭，探针提前结束，以上为已完成部分"); return; }
        if (sheet.room.length && ![sheet.room isEqual:room]) { finish(@"已切换直播间，探针提前结束，以上为已完成部分"); return; }
        if (comboDone>=combos.count) {
            if (!cardTargets.count) { finish(nil); return; }
            if (!cardPhaseStarted) { cardPhaseStarted=YES; if (launchCard) launchCard(); }
            return;
        }
        if (NSProcessInfo.processInfo.systemUptime>=deadline) {
            finish([NSString stringWithFormat:@"探针总时长超30秒，已完成%lu/%lu组，其余跳过",(unsigned long)doneCount,(unsigned long)totalGroups]); return;
        }
        while (inFlight<3 && nextIndex<combos.count) {
            NSUInteger index=nextIndex++;
            inFlight++;
            NSArray *combo=combos[index];
            NSMutableDictionary *params=[@{@"room_id":room,@"anchor_id":anchor,
                @"rank_type":combo[0],@"sec_anchor_id":anchorSec,
                @"count":combo[2],@"offset":@"0"} mutableCopy];
            if ([combo[1] length]) params[@"req_from"]=combo[1];
            DyyinLAClientV103 *client=[DyyinLAClientV103 new]; client.probeMode=YES; client.probeRawResponse=YES;
            [clients addObject:client];
            NSTimeInterval started=NSProcessInfo.processInfo.systemUptime;
            __block BOOL settled=NO;
            void (^settle)(NSDictionary *, NSError *) = ^(NSDictionary *response, NSError *error){
                if (settled || finished) return; settled=YES;
                DyyinLAAudienceSheetV103 *inner=weak;
                if (!inner || inner.probeGeneration!=generation) { finish(@"探针已取消，以上为已完成部分"); return; }
                inFlight--; doneCount++; comboDone++; inner.probeDone=doneCount;
                NSInteger elapsed=(NSInteger)llround((NSProcessInfo.processInfo.systemUptime-started)*1000);
                if (error && error.code==408) {
                    results[index]=[NSString stringWithFormat:@"%@rank_type=%@ req_from=%@ count=%@ 超时3秒跳过 耗时%ldms",
                        combo.count>3 ? [combo[3] stringByAppendingString:@" "] : @"",combo[0],[combo[1] length]?combo[1]:@"无",combo[2],(long)elapsed];
                } else {
                    NSArray *ranks=DyyinLAArray(DyyinLAObject(response[@"data"])[@"ranks"]);
                    NSMutableArray *samples=[NSMutableArray new]; BOOL real=NO;
                    NSMutableSet *scores=[NSMutableSet set];
                    for (NSUInteger i=0;i<MIN((NSUInteger)3,ranks.count);i++) {
                        NSDictionary *row=DyyinLAObject(ranks[i]);
                        NSString *score=DyyinLAInteger(row[@"score"]) ?: @"-";
                        NSString *exact=DyyinLAInteger(row[@"exactly_score"]) ?: @"";
                        NSString *desc=DyyinLAText(row[@"score_description"]);
                        [samples addObject:[NSString stringWithFormat:@"#%lu score=%@ exactly=%@ desc=%@",
                            (unsigned long)(i+1),score,exact.length?exact:@"空",desc.length?desc:@"空"]];
                        if (exact.length && strtoull(exact.UTF8String,NULL,10)>0) real=YES;
                        if (desc.length && DyyinLAInteger(desc).length && strtoull(desc.UTF8String,NULL,10)>1) real=YES;
                        if (score.length && ![score isEqual:@"-"]) [scores addObject:score];
                    }
                    if (scores.count>=2) {
                        uint64_t max=0; for (NSString *v in scores) max=MAX(max,strtoull(v.UTF8String,NULL,10));
                        if (max>9) real=YES;
                    }
                    if (real) realFound=YES;
                    NSMutableString *line=[NSMutableString stringWithFormat:@"%@rank_type=%@ req_from=%@ count=%@ status=%@ 耗时%ldms ranks=%lu %@%@",
                        combo.count>3 ? [combo[3] stringByAppendingString:@" "] : @"",combo[0],[combo[1] length]?combo[1]:@"无",combo[2],
                        error?[NSString stringWithFormat:@"err%ld %@",(long)error.code,error.localizedDescription ?: @""]:(DyyinLAInteger(response[@"status_code"]) ?: @"无"),
                        (long)elapsed,(unsigned long)ranks.count,[samples componentsJoinedByString:@" | "],real?@" ★真实分值":@""];
                    if (real && response && [inner.room isEqual:room]) {
                        NSDictionary *incoming=DyyinLAAudienceScoreIndex(response);
                        NSMutableDictionary *merged=[inner.scores mutableCopy] ?: [NSMutableDictionary new];
                        NSUInteger applied=0;
                        for (NSString *uid in incoming) {
                            if (![inner.snapshot valueForKey:@"uid"] || ![[inner.snapshot valueForKey:@"uid"] containsObject:uid]) continue;
                            if (!DyyinLAInteger(incoming[uid][@"score"]).length || [incoming[uid][@"hidden"] boolValue]) continue;
                            NSMutableDictionary *entry=[incoming[uid] mutableCopy];
                            entry[@"source"]=combo.count>3 ? @"official_diamond" : @"official_rank";
                            entry[@"sourceLabel"]=combo.count>3 ? @"千钻贡献" : [NSString stringWithFormat:@"官方·rank_type%@",combo[0]];
                            merged[uid]=entry; applied++;
                        }
                        if (applied) { inner.scores=merged; [line appendFormat:@" 已接入前20 %lu 行",(unsigned long)applied]; [inner tick]; }
                    }
                    results[index]=[line copy];
                }
                inner.probeStatus=[NSString stringWithFormat:@"探针运行中 已完成%lu/%lu",(unsigned long)doneCount,(unsigned long)totalGroups];
                inner.fallback.probeStatus=inner.probeStatus;
                if (launch) launch();
            };
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (settled || finished) return;
                [client cancel];
                settle(nil,[NSError errorWithDomain:NSURLErrorDomain code:408 userInfo:nil]);
            });
            [client get:@"audience" params:params completion:^(NSDictionary *response,NSError *error){
                settle(response,error);
            }];
        }
        sheet.probeStatus=[NSString stringWithFormat:@"探针运行中 已完成%lu/%lu",(unsigned long)doneCount,(unsigned long)totalGroups];
        sheet.fallback.probeStatus=sheet.probeStatus;
        DyyinToast(sheet.probeStatus);
    };
    // 资料卡阶段：前20逐位查 contributor/giftExhibitionHomeStats，并行3路，单组3秒必结算。
    launchCard=^{
        DyyinLAAudienceSheetV103 *sheet=weak;
        if (finished) return;
        if (!sheet || sheet.probeGeneration!=generation) { finish(@"探针已取消，以上为已完成部分"); return; }
        if (sheet.stopped) { finish(@"面板已关闭，探针提前结束，以上为已完成部分"); return; }
        if (sheet.room.length && ![sheet.room isEqual:room]) { finish(@"已切换直播间，探针提前结束，以上为已完成部分"); return; }
        if (doneCount>=totalGroups) { finish(nil); return; }
        if (NSProcessInfo.processInfo.systemUptime>=deadline) {
            finish([NSString stringWithFormat:@"探针总时长超30秒，已完成%lu/%lu组，其余跳过",(unsigned long)doneCount,(unsigned long)totalGroups]); return;
        }
        while (cardInFlight<3 && cardNext<cardTargets.count) {
            NSUInteger index=cardNext++;
            cardInFlight++;
            NSDictionary *target=cardTargets[index];
            NSString *uid=target[@"uid"];
            NSTimeInterval started=NSProcessInfo.processInfo.systemUptime;
            __block BOOL settled=NO;
            void (^settleCard)(id,NSError *)=^(id response,NSError *error){
                if (settled || finished) return; settled=YES;
                DyyinLAAudienceSheetV103 *inner=weak;
                if (!inner || inner.probeGeneration!=generation) { finish(@"探针已取消，以上为已完成部分"); return; }
                cardInFlight--; doneCount++; inner.probeDone=doneCount;
                NSInteger elapsed=(NSInteger)llround((NSProcessInfo.processInfo.systemUptime-started)*1000);
                NSString *tail=uid.length>=2 ? [uid substringFromIndex:uid.length-2] : uid;
                if (error) {
                    cardResults[index]=[NSString stringWithFormat:@"资料卡 #%@ uid尾%@ err%ld 耗时%ldms",target[@"rank"],tail,(long)error.code,(long)elapsed];
                } else {
                    id profile=DyyinLiveRoomValue(response,@"userProfile");
                    id contributor=DyyinLiveRoomValue(profile,@"contributor");
                    NSString *ranking=DyyinLAInteger(DyyinLiveRoomValue(contributor,@"ranking")) ?: @"无";
                    NSString *count=DyyinLAInteger(DyyinLiveRoomValue(contributor,@"contributionCount")) ?: @"无";
                    NSString *cindex=DyyinLAInteger(DyyinLiveRoomValue(contributor,@"index")) ?: @"无";
                    id gift=DyyinLiveRoomValue(profile,@"giftExhibitionHomeStats");
                    NSMutableArray *giftParts=[NSMutableArray array];
                    NSString *giftScore=nil;
                    if (gift) {
                        unsigned propCount=0; objc_property_t *props=class_copyPropertyList(object_getClass(gift),&propCount);
                        for (unsigned i=0;i<propCount && giftParts.count<24;i++) {
                            NSString *name=[NSString stringWithUTF8String:property_getName(props[i])];
                            id value=DyyinLiveRoomValue(gift,name);
                            if ([value isKindOfClass:NSNumber.class]) {
                                [giftParts addObject:[NSString stringWithFormat:@"%@=%@",name,value]];
                                NSString *lower=name.lowercaseString;
                                if (!giftScore && [value longLongValue]>0 &&
                                    ([lower containsString:@"total"] || [lower containsString:@"diamond"] || [lower containsString:@"contribution"]))
                                    giftScore=[value stringValue];
                            } else if ([value isKindOfClass:NSString.class] && [value length] && [value length]<=24) {
                                [giftParts addObject:[NSString stringWithFormat:@"%@=%@",name,value]];
                                NSString *lower=name.lowercaseString;
                                if (!giftScore && DyyinLAInteger(value).length && strtoull(DyyinLAInteger(value).UTF8String,NULL,10)>0 &&
                                    ([lower containsString:@"total"] || [lower containsString:@"diamond"] || [lower containsString:@"contribution"]))
                                    giftScore=DyyinLAInteger(value);
                            }
                        }
                        if (props) free(props);
                    }
                    NSMutableString *line=[NSMutableString stringWithFormat:@"资料卡 #%@ uid尾%@ contributor ranking=%@ contributionCount=%@ index=%@ giftExhibition[%@]=%@ 耗时%ldms",
                        target[@"rank"],tail,ranking,count,cindex,
                        gift ? NSStringFromClass(object_getClass(gift)) : @"无",
                        giftParts.count ? [giftParts componentsJoinedByString:@" "] : @"无数值字段",(long)elapsed];
                    NSString *score=nil,*source=nil,*label=nil;
                    if (DyyinLAInteger(count).length && strtoull(count.UTF8String,NULL,10)>0) {
                        score=count; source=@"official_card"; label=@"资料卡贡献";
                    } else if (giftScore.length) {
                        score=giftScore; source=@"official_gift"; label=@"礼物展馆";
                    }
                    if (score.length && [inner.room isEqual:room] &&
                        !DyyinLAInteger(inner.scores[uid][@"score"]).length) {
                        NSMutableDictionary *merged=[inner.scores mutableCopy] ?: [NSMutableDictionary new];
                        merged[uid]=@{@"uid":uid,@"score":score,@"hidden":@NO,@"source":source,@"sourceLabel":label};
                        inner.scores=merged; realFound=YES;
                        [line appendFormat:@" ★真实贡献值 已接入前20（%@）",label];
                        [inner tick];
                    } else if (score.length) {
                        realFound=YES;
                        [line appendString:@" ★真实贡献值（已有分值，未覆盖）"];
                    }
                    cardResults[index]=[line copy];
                }
                inner.probeStatus=[NSString stringWithFormat:@"探针运行中 已完成%lu/%lu",(unsigned long)doneCount,(unsigned long)totalGroups];
                inner.fallback.probeStatus=inner.probeStatus;
                if (launchCard) launchCard();
            };
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (settled || finished) return;
                settleCard(nil,[NSError errorWithDomain:NSURLErrorDomain code:408 userInfo:nil]);
            });
            id api=[NSClassFromString(@"HTSLiveUserAPI") new];
            id params=nil;
            Class paramsClass=NSClassFromString(@"IESLiveProfileParamsModel");
            if (api && paramsClass && [api respondsToSelector:NSSelectorFromString(@"fetchUserProfileWithParamsModel:completion:")]) {
                @try {
                    params=[[paramsClass alloc] init];
                    SEL initSel=NSSelectorFromString(@"initWithTargetUid:anchorID:");
                    if ([paramsClass instancesRespondToSelector:initSel])
                        params=((id (*)(id,SEL,id,id))objc_msgSend)([paramsClass alloc],initSel,uid,anchor);
                    [params setValue:target[@"sec"] ?: @"" forKey:@"secTargetUid"];
                    [params setValue:@([room longLongValue]) forKey:@"roomID"];
                    [params setValue:anchorSec forKey:@"secAnchorID"];
                    [params setValue:@"" forKey:@"requestFromStr"];
                    [params setValue:@NO forKey:@"isPreload"];
                } @catch (__unused NSException *e) { params=nil; }
            }
            if (!api || !params) {
                settleCard(nil,[NSError errorWithDomain:@"dyyin.Probe" code:503 userInfo:@{NSLocalizedDescriptionKey:@"资料卡参数不兼容"}]);
                continue;
            }
            [cardApis addObject:api];
            void (^callback)(id,NSError *)=^(id value,NSError *error){
                dispatch_async(dispatch_get_main_queue(),^{ settleCard(value,error); });
            };
            @try {
                ((void (*)(id,SEL,id,id))objc_msgSend)(api,NSSelectorFromString(@"fetchUserProfileWithParamsModel:completion:"),params,callback);
            } @catch (__unused NSException *e) {
                settleCard(nil,[NSError errorWithDomain:@"dyyin.Probe" code:503 userInfo:@{NSLocalizedDescriptionKey:@"资料卡请求异常"}]);
            }
        }
        sheet.probeStatus=[NSString stringWithFormat:@"探针运行中 已完成%lu/%lu",(unsigned long)doneCount,(unsigned long)totalGroups];
        sheet.fallback.probeStatus=sheet.probeStatus;
        DyyinToast(sheet.probeStatus);
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(30*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        finish(@"探针总时长超30秒，以上为已完成部分");
    });
#pragma clang diagnostic pop
    launch(); // launch 经 __block 强引用自持有（finish 时置 nil），否则方法返回后被释放、只跑首批3组
}
- (void)loadScores:(NSString *)anchor {
    if (self.requested) return;
    self.requested=anchor.length>0; self.anchor=anchor;
    if (!self.loadingDeadline) self.loadingDeadline=NSProcessInfo.processInfo.systemUptime+45;
    self.loading=YES; [self connectPush];
    if (!anchor.length) {  return; }
    self.pendingRows=@[]; self.pageOffset=0; self.pageFailures=0; self.retryAt=0;
    self.refreshTarget=20;
    [self requestAudiencePage];
}
- (void)requestAudiencePage {
    if (self.inFlight || self.stopped || !self.opened || !self.anchor.length) return;
    self.inFlight=YES; self.retryAt=0; self.requestDeadline=NSProcessInfo.processInfo.systemUptime+28;

    NSUInteger ticket=++self.ticket, offset=self.pageOffset; NSString *room=self.room; __weak typeof(self) weak=self;
    NSDictionary *diagParams=@{@"room_id":room,@"anchor_id":self.anchor,@"rank_type":@"30",@"sec_anchor_id":self.anchorSec ?: @"",@"count":@"20",@"offset":[@(offset) stringValue],@"req_from":@"2"};
    [self.client get:@"audience" params:diagParams completion:^(NSDictionary *response,NSError *error) {
        if (!weak || weak.stopped || !weak.opened || weak.ticket!=ticket || ![weak.room isEqual:room]) return;
        weak.inFlight=NO; weak.requestDeadline=0;
        weak.diagParams=diagParams; weak.diagResponse=response;
        weak.diagError=error ? [NSString stringWithFormat:@"%@ %ld %@",error.domain,(long)error.code,error.localizedDescription ?: @""] : nil;
        NSString *type=DyyinLAInteger(DyyinLAObject(response[@"data"])[@"rank_type"] ?: response[@"dyyin_rank_type"]);
        if (error || !DyyinLAAudienceResponseMatches(response,room)) {
            weak.diagText=[NSString stringWithFormat:@"诊断：接口%@（rank_type=%@），点击刷新重试，或返回原榜查看",
                error ? [NSString stringWithFormat:@"返回错误 %ld",(long)error.code] : @"响应与房间不匹配",type.length ? type : @"无"];
            [weak audiencePageFailed:error]; [weak tick]; return;
        }
        NSUInteger rawCount=DyyinLAArray(DyyinLAObject(response[@"data"])[@"ranks"]).count;
        weak.diagText=rawCount ? nil : [NSString stringWithFormat:@"诊断：接口已返回但解析到0条（rank_type=%@），下拉刷新或返回原榜查看",type.length ? type : @"无"];

        weak.authMissing=NO; weak.readFailed=NO; weak.pageFailures=0;
        NSDictionary *data=DyyinLAObject(response[@"data"]), *incoming=DyyinLAAudienceScoreIndex(response);
        NSMutableDictionary *scores=[weak.scores mutableCopy] ?: [NSMutableDictionary new];
        for (NSString *uid in incoming) {
            NSDictionary *fresh=incoming[uid], *old=scores[uid];

            NSMutableDictionary *entry=[fresh mutableCopy];
            if (![fresh[@"hidden"] boolValue] && ![old[@"hidden"] boolValue] && !DyyinLAInteger(fresh[@"score"]).length && DyyinLAInteger(old[@"score"]).length)
                for (NSString *key in @[@"score",@"source",@"sourceLabel"]) if (old[key]) entry[key]=old[key];
            scores[uid]=entry;
        }
        NSMutableArray *rows=[weak.pendingRows mutableCopy] ?: [NSMutableArray new];
        NSMutableSet *seen=[NSMutableSet setWithArray:[rows valueForKey:@"uid"]]; NSUInteger added=0;
        for (NSDictionary *row in LAAudienceSnapshot(response)) {
            if ([seen containsObject:row[@"uid"]]) continue;
            [seen addObject:row[@"uid"]]; [rows addObject:row]; added++;
            if (rows.count>=20) break;
        }
        weak.pendingRows=rows; weak.scores=scores;
        NSUInteger count=DyyinLAArray(data[@"ranks"]).count;
        NSUInteger next=offset+count;
        NSString *serverOffset=DyyinLAInteger(data[@"offset"] ?: data[@"next_offset"]);
        uint64_t cursor=strtoull(serverOffset.UTF8String,NULL,10);
        if (cursor>offset && cursor<=20) next=(NSUInteger)cursor;
        BOOL more=[DyyinLAText(data[@"has_more"]) boolValue];
        more=more && added>0 && next>offset && next<20 && rows.count<20;
        weak.pageOffset=next;
        if (more && rows.count<weak.refreshTarget) { [weak requestAudiencePage]; [weak tick]; return; }
        weak.snapshot=rows; weak.pendingRows=nil; weak.nextOffset=next; weak.hasMore=more;
        weak.loading=NO; weak.loadingMore=NO; weak.retryAt=0; weak.lastRequest=NSProcessInfo.processInfo.systemUptime;

        NSMutableDictionary *visible=[NSMutableDictionary new];
        for (NSDictionary *row in rows) if (scores[row[@"uid"]]) visible[row[@"uid"]]=scores[row[@"uid"]];
        weak.scores=visible; [weak tick];
    }];
}
- (void)audiencePageFailed:(NSError *)error {

    self.authMissing=error.code==401 && [error.domain isEqual:@"dyyin.LiveAnalysis"];
    self.readFailed=!self.authMissing;
    BOOL retry=error && ![@[@401,@403,@409,@429] containsObject:@(error.code)] && self.pageFailures<2;
    self.loading=NO; self.loadingMore=NO;
    if (retry) { self.pageFailures++; self.retryAt=NSProcessInfo.processInfo.systemUptime+(self.pageFailures==1 ? 2 : 5); }
    else { self.pendingRows=nil; self.retryAt=0; }
}
- (void)loadMoreScores {
    if (self.stopped || !self.opened || self.loading || self.loadingMore || self.inFlight || self.retryAt || !self.hasMore) return;
    self.loadingMore=YES; self.readFailed=NO; self.pageFailures=0;
    self.pendingRows=self.snapshot; self.pageOffset=self.nextOffset; self.refreshTarget=self.snapshot.count+1;
    self.lastRequest=NSProcessInfo.processInfo.systemUptime;
    [self requestAudiencePage]; [self tick];
}
- (BOOL)waitingForScore {
    return self.loading || ((self.push.connecting || self.push.receiving) && self.loadingDeadline>NSProcessInfo.processInfo.systemUptime);
}
- (void)bindRow:(UIView *)wrapper component:(id)component seen:(NSHashTable *)seen {
    NSDictionary *index=LAAudienceIdentityIndex(self.scores,self.push.audienceScores);
    NSDictionary *row=component ? LABindingForComponent(component,nil,index,YES) : LABindingForWrapper(wrapper,index,YES);
    NSString *uid=row[@"uid"];
    if (!uid) {  return; }
    if (![[self.snapshot valueForKey:@"uid"] containsObject:uid]) return;
    if ([row[@"hidden"] boolValue] || [self.scores[uid][@"hidden"] boolValue] || [self.push.audienceScores[uid][@"hidden"] boolValue]) {  return; }
    NSDictionary *metric=LAAudienceMetric(row,self.scores[uid],self.push.audienceScores[uid]);
    NSString *score=LAAudienceMetricScore(metric);
    if (!score.length && DyyinLAInteger([self localScoreIndex][uid][@"contribution"]).length) {
        score=DyyinLAInteger([self localScoreIndex][uid][@"contribution"]);
        metric=@{@"source":@"gift_observed",@"sourceLabel":@"本地累计",@"score":score};
    }
    BOOL waiting=!score.length && [self waitingForScore];
    DyyinLAAudiencePillV103 *pill=objc_getAssociatedObject(wrapper,&LADecorationKey) ?: [DyyinLAAudiencePillV103 new];
    if (![pill.uid isEqual:uid]) { pill.uid=uid; pill.label.text=nil; }
    NSString *text=score.length ? [DyyinLAGroupedNumber(score) stringByAppendingString:[metric[@"source"] isEqual:@"gift_observed"] ? @" 钻" : @" 分"] : waiting ? @"获取中" : @"官方未开放分值";
    CGFloat natural=ceil([text sizeWithAttributes:@{NSFontAttributeName:pill.label.font}].width)+(waiting ? 32 : 18);
    CGFloat width=MIN(MAX(76,natural),floor(wrapper.bounds.size.width*.40));
    CGFloat height=natural>width ? 48 : 38;
    CGRect frame=LAGutter(wrapper,width,height); if (CGRectIsNull(frame)) {  return; }

    [seen addObject:wrapper]; BOOL added=!pill.superview;
    if (added) { [wrapper addSubview:pill]; objc_setAssociatedObject(wrapper,&LADecorationKey,pill,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    [wrapper bringSubviewToFront:pill];
    [pill updateScore:score source:DyyinLAText(metric[@"source"]) waiting:waiting]; pill.frame=frame;
    if (added && !UIAccessibilityIsReduceMotionEnabled()) {
        pill.alpha=0; pill.transform=CGAffineTransformMakeTranslation(0,3);
        [UIView animateWithDuration:.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{ pill.alpha=1; pill.transform=CGAffineTransformIdentity; } completion:nil];
    }
}
- (void)removeFallback {
    [self.fallback removeFromSuperview]; self.fallback=nil;
    if (self.fallbackSlot) { self.fallbackSlot.userInteractionEnabled=self.slotInteraction; self.fallbackSlot.accessibilityElementsHidden=self.slotAccessibility; }
    self.fallbackSlot=nil;
}
- (void)refreshScores {
    if (self.stopped || self.prefersLocal || !DyyinBool(@"liveAnalysis.audienceValues") || self.loading || self.loadingMore || self.inFlight) return;
    if (self.contextMissing) { self.contextDeadline=NSProcessInfo.processInfo.systemUptime+8; [self tick]; return; }
    if (!self.opened) return;
    self.lastRequest=NSProcessInfo.processInfo.systemUptime; self.ticket++; [self.client cancel]; self.requested=NO; self.retryAt=0; self.readFailed=NO; self.authMissing=NO;
    [self loadScores:self.anchor];
    if (self.push && !self.push.receiving && !self.push.connecting)
        [self.push connectAudienceRoom:self.room anchor:self.anchor];
    [self tick];
}
- (void)openProfileRow:(NSDictionary *)rendered from:(DyyinLAAudienceFallbackV103 *)fallback {
    if (!NSThread.isMainThread) return;
    UIView *sheet=self.sheet; NSString *issue=nil;
    if (self.stopped || fallback!=self.fallback || !fallback.window) issue=@"观众榜已变化，请重新打开后再试";
    else if (self.openingProfile) issue=@"正在打开主页，请稍候";
    else if (self.prefersOriginal || self.prefersLocal) issue=@"请在前20送礼值榜单中点按用户";
    else if (!DyyinBool(@"liveAnalysis.enabled") || !DyyinBool(@"liveAnalysis.audienceValues")) issue=@"观众贡献榜功能已关闭";
    else if (self.revision!=DyyinLACredentialRevision() || ![self.owner isEqual:DyyinCurrentAccountID() ?: @""])
        issue=@"账号状态已变化，请重新打开观众榜";
    else if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) issue=@"回到直播画面后再试";
    else if (!LASelectedPage(sheet,NULL)) issue=@"榜单正在切换，请停稳后再点一次";
    else if (!DyyinLAAudienceContext(sheet,self.room)) issue=@"暂未确认当前直播间，请刷新榜单后重试";
    if (issue) {  [fallback showProfileMessage:issue]; DyyinToast(issue); return; }

    NSString *uid=DyyinLAIdentifier(rendered[@"uid"]); NSDictionary *current=nil;
    for (NSDictionary *row in LAAudienceFallbackRows(self.snapshot,self.scores,self.push.audienceScores,[self localScoreIndex],NO))
        if (uid && [uid isEqual:row[@"uid"]]) { current=row; break; }

    BOOL private=[current[@"hidden"] boolValue] || [current[@"profileHidden"] boolValue] ||
        [rendered[@"hidden"] boolValue] || [rendered[@"profileHidden"] boolValue];
    if (!current || (!private && ![DyyinLAText(current[@"sec"]) isEqual:DyyinLAText(rendered[@"sec"])])) {
        [fallback showProfileMessage:@"用户资料已变化，请刷新榜单后重试"];
        DyyinToast(@"暂时无法打开该用户主页，请稍后重试"); return;
    }
    NSMutableDictionary *target=[current mutableCopy];
    if ([rendered[@"hidden"] boolValue] || [rendered[@"profileHidden"] boolValue]) target[@"profileHidden"]=@YES;
    if ([rendered[@"profileUnavailable"] boolValue]) target[@"profileUnavailable"]=@YES;
    NSString *owner=self.owner,*room=self.room; NSUInteger revision=self.revision;

    UIWindow *window=sheet.window; __weak typeof(self) weak=self; __weak id fragment=self.fragment;
    [fallback showProfileMessage:@"正在打开用户主页…"];
    self.openingProfile=YES;
    __weak DyyinLAAudienceFallbackV103 *weakFallback=fallback;
    DyyinLAAudienceOpenProfile(target,sheet,^BOOL{
        id active=objc_getAssociatedObject(fragment,&LASheetKey);
        NSString *rejected=nil;
        if (active && active!=weak) rejected=@"profile.scope_session_replaced";
        else if (!window) rejected=@"profile.scope_window_missing";
        else if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) rejected=@"profile.scope_background";
        else if (!DyyinBool(@"liveAnalysis.enabled") || !DyyinBool(@"liveAnalysis.audienceValues")) rejected=@"profile.scope_disabled";
        else if (revision!=DyyinLACredentialRevision() || ![owner isEqual:DyyinCurrentAccountID() ?: @""]) rejected=@"profile.scope_account_changed";
        else if (!DyyinLAAudienceContextForWindow(window,room)) rejected=@"profile.scope_room_window_rejected";

        return rejected==nil;
    },^(BOOL opened){
         weak.openingProfile=NO;
        if (opened) [weak stop]; else [weakFallback showProfileMessage:@"主页未打开，请刷新榜单后重试"];
    });
}
- (void)showFallbackIn:(UIView *)slot page:(UIView *)page {
    if (!slot || !LAOnScreen(slot,page)) {  [self removeFallback]; return; }
    UIView *host=LAAudienceInteractionHost(self.sheet);
    CGRect viewport=LAAudienceViewport(slot,page,host);
    if (CGRectIsNull(viewport) || CGRectIsEmpty(viewport)) {  [self removeFallback]; return; }

    if (self.fallbackSlot!=slot || self.fallback.superview!=host) {
        [self removeFallback]; self.fallbackSlot=slot; self.slotInteraction=slot.userInteractionEnabled; self.slotAccessibility=slot.accessibilityElementsHidden;
        self.fallback=[[DyyinLAAudienceFallbackV103 alloc] initWithFrame:viewport];
        __weak typeof(self) weak=self;
        __weak DyyinLAAudienceFallbackV103 *mounted=self.fallback;
        self.fallback.openProfile=^(NSDictionary *row){ [weak openProfileRow:row from:mounted]; };
        self.fallback.refresh=^{ weak.loadingDeadline=NSProcessInfo.processInfo.systemUptime+15; [weak refreshScores]; };
        self.fallback.loadMore=^{ [weak loadMoreScores]; };
        self.fallback.copyDiagnostic=^{ [weak runProbeThenCopyDiagnostic]; };
        self.fallback.showOriginal=^{
            weak.prefersOriginal=!weak.prefersOriginal;
            weak.prefersLocal=!weak.prefersOriginal && !DyyinBool(@"liveAnalysis.audienceValues");
            [weak clearRows];
            if (!weak.prefersOriginal && !weak.prefersLocal) {
                weak.loadingDeadline=NSProcessInfo.processInfo.systemUptime+15;
                [weak refreshScores];
            }
            [weak tick];
        };
        self.fallback.switchRank=^{
            if (!DyyinBool(@"liveAnalysis.localGiftRank") || !DyyinBool(@"liveAnalysis.audienceValues")) return;
            weak.prefersLocal=!weak.prefersLocal; weak.prefersOriginal=NO; [weak clearRows];
            if (!weak.prefersLocal) { weak.loadingDeadline=NSProcessInfo.processInfo.systemUptime+15; [weak refreshScores]; }
            [weak tick];
        };
        [host addSubview:self.fallback];
        if (!UIAccessibilityIsReduceMotionEnabled()) { self.fallback.alpha=0;
            [UIView animateWithDuration:.2 animations:^{ weak.fallback.alpha=1; }]; }
    }
    slot.userInteractionEnabled=self.prefersOriginal ? self.slotInteraction : NO;
    slot.accessibilityElementsHidden=self.prefersOriginal ? self.slotAccessibility : YES;
    self.fallback.localMode=self.prefersLocal;
    self.fallback.originalMode=self.prefersOriginal; [self.fallback adoptHostStyle:slot];
    self.fallback.frame=viewport; [host bringSubviewToFront:self.fallback];
    if (self.prefersLocal) {
        self.fallback.hasMore=NO;
        [self.fallback updateRoomGifts:self.sheet room:self.contextMissing ? nil : self.room];
        return;
    }
    NSArray *rows=LAAudienceFallbackRows(self.snapshot,self.scores,self.push.audienceScores,[self localScoreIndex],[self waitingForScore]);
    self.fallback.probeStatus=self.probeStatus;
    self.fallback.diagText=self.contextMissing ? @"诊断：未识别在线观众面板/房间上下文，可刷新重试，或返回原榜查看" : self.diagText;
    if (self.contextMissing) [self.fallback updateContextWaiting:self.loading];
    else {
        self.fallback.hasMore=self.hasMore; self.fallback.loadingMore=self.loadingMore || self.retryAt>0;
        [self.fallback updateRows:rows loading:self.loading failed:self.readFailed authMissing:self.authMissing];
    }
}

- (void)tick {
    if (self.stopped || self.ticking) return;
    self.ticking=YES;
    @try { [self updateVisiblePage]; } @finally { self.ticking=NO; }
}
- (void)updateVisiblePage {
    if (self.stopped) return;
    if (!self.fragment || (!LAAudienceEnabled()) || self.revision!=DyyinLACredentialRevision() ||
        ![self.owner isEqual:DyyinCurrentAccountID() ?: @""]) {  [self stop]; return; }
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {  [self leaveTab]; return; }
    if (!self.sheet.window && !self.opened) self.sheet=LASheetView(self.container) ?: DyyinTopController().viewIfLoaded;
    if (!self.sheet.window) {  if (self.opened || NSProcessInfo.processInfo.systemUptime-self.created>5) [self stop]; return; }
    BOOL hasTitle=NO; UIView *page=LASelectedPage(self.sheet,&hasTitle);
    if (!page) {

        [self leaveTab];
        if (!hasTitle && ((self.lastVisible && NSProcessInfo.processInfo.systemUptime-self.lastVisible>1.2) || (!self.lastVisible && NSProcessInfo.processInfo.systemUptime-self.created>6))) { [self stop]; return; }

        if (!self.lastVisible && NSProcessInfo.processInfo.systemUptime-self.created<5) self.sheet=LASheetView(self.container) ?: DyyinTopController().viewIfLoaded;
        return;
    }
    if (self.prefersLocal && !DyyinBool(@"liveAnalysis.localGiftRank")) self.prefersLocal=NO;
    if (!self.prefersOriginal && !DyyinBool(@"liveAnalysis.audienceValues")) self.prefersLocal=YES;
    self.lastVisible=NSProcessInfo.processInfo.systemUptime; self.page=page;
    UIView *list=LAAudienceListInPage(page);
    NSDictionary *ctx=DyyinLAAudienceContext(self.sheet,self.room);
    if (!ctx) {

        if (self.opened) [self leaveTab];
        self.page=page; self.contextMissing=YES;
        self.loading=NSProcessInfo.processInfo.systemUptime<self.contextDeadline; self.readFailed=!self.loading;
        [self clearRows]; [self showFallbackIn:list ?: page page:page]; return;
    }
    self.contextMissing=NO;
    if (!self.requested) self.lastRequest=NSProcessInfo.processInfo.systemUptime;
    self.room=ctx[@"room"]; self.anchorSec=DyyinLAText(ctx[@"sec"]); self.opened=YES;
    if (self.prefersLocal || !DyyinBool(@"liveAnalysis.audienceValues")) {
        if (self.requested || self.inFlight || self.push || self.retryAt) {
            self.ticket++; [self.client cancel]; [self.push close]; self.push=nil; self.pushAnchor=nil;
            self.requested=NO; self.inFlight=NO; self.retryAt=0; self.loadingMore=NO; self.pendingRows=nil;
        }
        self.anchor=DyyinLAIdentifier(ctx[@"uid"]); self.loading=NO;
        [self clearRows]; [self showFallbackIn:list ?: page page:page]; return;
    }
    [self loadScores:DyyinLAIdentifier(ctx[@"uid"])];
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if (self.inFlight && now>=self.requestDeadline) {
        self.ticket++; [self.client cancel]; self.inFlight=NO;
        [self audiencePageFailed:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]];
    }
    if (self.retryAt>0 && now>=self.retryAt) {
        self.loading=self.pageOffset==0; self.loadingMore=!self.loading; [self requestAudiencePage];
    }
    if (!self.requested && now>=self.loadingDeadline) self.loading=NO;

    [self clearRows]; [self showFallbackIn:list ?: page page:page];
    if (!self.fallback && !self.prefersOriginal && list) {
        for (NSDictionary *candidate in LAAudienceListRows(list))
            [self bindRow:candidate[@"view"] component:candidate[@"component"] seen:self.decorated];
    }
    BOOL missing=NO;
    for (NSDictionary *row in LAAudienceFallbackRows(self.snapshot,self.scores,self.push.audienceScores,[self localScoreIndex],NO))
        if (![row[@"hidden"] boolValue] && ![row[@"contribution"] length]) { missing=YES; break; }

    NSTimeInterval interval=missing && self.push.audienceScores.count && [self waitingForScore] ? 5 : 30;
    if (!self.prefersOriginal && self.fallback && !self.loading && !self.loadingMore && !self.inFlight && !self.retryAt && self.lastRequest>0 && now-self.lastRequest>=interval) [self refreshScores];
}
@end

static void LAEndSheet(id fragment) {
    [objc_getAssociatedObject(fragment,&LASheetKey) stop];
    objc_setAssociatedObject(fragment,&LASheetKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void LABeginSheet(id fragment, id container) {

    if (!NSThread.isMainThread || (!LAAudienceEnabled())) return;
    UIView *sheet=LASheetView(container);
    DyyinLAAudienceSheetV103 *old=objc_getAssociatedObject(fragment,&LASheetKey);
    if (old && !old.stopped && (old.sheet==sheet || (container && old.container==container))) { if (sheet) old.sheet=sheet; return; }
    for (DyyinLAAudienceSheetV103 *active in LAActiveAudienceSheets.allObjects) {
        if (active.stopped || !sheet || !active.sheet) continue;
        if (active.sheet==sheet || [active.sheet isDescendantOfView:sheet] || [sheet isDescendantOfView:active.sheet]) {
            if ([sheet isDescendantOfView:active.sheet]) active.sheet=sheet; return;
        }
    }
    LAEndSheet(fragment); DyyinLAAudienceSheetV103 *session=[DyyinLAAudienceSheetV103 new]; session.fragment=fragment; session.sheet=sheet; session.container=container;
    session.room=DyyinLiveContextRoomID(LAProperty(fragment,@"room"));
    objc_setAssociatedObject(fragment,&LASheetKey,session,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [session start];
}

static void LAObserveAudiencePopup(UIViewController *controller) {

    if (!NSThread.isMainThread || (!LAAudienceEnabled()) || !controller.viewIfLoaded.window || controller.isBeingDismissed) return;
    DyyinLAAudienceSheetV103 *existing=objc_getAssociatedObject(controller,&LASheetKey);
    if (existing && !existing.stopped) return;
    id config=LAProperty(controller,@"config");
    NSArray *urls=@[LAProperty(controller,@"originURL") ?: NSNull.null,
        LAProperty(config,@"originURL") ?: NSNull.null,LAProperty(config,@"resolvedURL") ?: NSNull.null];
    BOOL identified=NO;
    for (id url in urls) {
        NSString *value=[url isKindOfClass:NSString.class] ? url : LAProperty(url,@"absoluteString");
        if (LAAudienceTemplateURL(value)) { identified=YES; break; }
    }
    if (!identified) {
        BOOL title=NO; UIView *page=LASelectedPage(controller.viewIfLoaded,&title);
        identified=title && page!=nil;
    }
    if (identified) {  LABeginSheet(controller,controller); }
}

static void LAObserveAudienceView(UIView *view) {

    if (!NSThread.isMainThread || (!LAAudienceEnabled()) || !view.window) return;
    Class lynxClass=NSClassFromString(@"LynxView"); UIView *root=nil;
    for (UIView *parent=view;parent && ![parent isKindOfClass:UIWindow.class];parent=parent.superview)
        if ([parent isKindOfClass:lynxClass]) { root=parent; break; }
    if (!root) return;
    DyyinLAAudienceSheetV103 *existing=objc_getAssociatedObject(root,&LASheetKey);
    if (existing && !existing.stopped) return;
    BOOL identified=NO;
    for (NSString *key in @[@"url",@"bdx_URL"]) {
        id url=LAProperty(root,key); NSString *value=[url isKindOfClass:NSString.class] ? url : LAProperty(url,@"absoluteString");
        if (LAAudienceTemplateURL(value)) { identified=YES; break; }
    }
    if (!identified) { BOOL title=NO; identified=LASelectedPage(root,&title)!=nil && title; }
    if (identified) {  LABeginSheet(root,root); }
}
static BOOL LAInstanceMethod(Class cls,SEL sel,const char *result,NSUInteger arguments) {
    Method method=class_getInstanceMethod(cls,sel); char ret[24]={0}; if (!method || method_getNumberOfArguments(method)!=arguments) return NO;
    method_getReturnType(method,ret,sizeof(ret)); return ret[0]==result[0];
}
static void LAClearComponentRows(id component) {
    UIView *view=LAProperty(component,@"view");
    for (NSUInteger depth=0;[view isKindOfClass:UIView.class] && depth<5;depth++,view=view.superview)
        if (objc_getAssociatedObject(view,&LADecorationKey)) LAClearWrapper(view);
}

static BOOL LAInstallAudienceHook(Class cls,SEL selector,IMP replacement,IMP *previous) {
    if (!cls || !selector) return NO;
    NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),NSStringFromSelector(selector)];
    if (!LAAudienceInstalledHooks) LAAudienceInstalledHooks=[NSMutableSet new];
    if ([LAAudienceInstalledHooks containsObject:key]) return NO;
    BOOL installed=DyyinHook(cls,selector,replacement,previous);
    DyyinRecordHook([@"liveAnalysis.audience." stringByAppendingString:key],installed);
    if (installed) [LAAudienceInstalledHooks addObject:key];
    return installed;
}

static void LAInstallAudienceWindowHooks(void) {
    Class cls=NSClassFromString(@"AWEMaskWindow"); SEL selector=@selector(hitTest:withEvent:);
    Method method=class_getInstanceMethod(cls,selector); char pointType[128]={0},eventType[24]={0};
    if (method) { method_getArgumentType(method,2,pointType,sizeof(pointType)); method_getArgumentType(method,3,eventType,sizeof(eventType)); }
    if (!LAInstanceMethod(cls,selector,"@",4) || strcmp(pointType,@encode(CGPoint)) || strcmp(eventType,"@")) return;
    Method uiMethod=class_getInstanceMethod(class_getSuperclass(cls),selector);
    IMP uiHit=uiMethod ? method_getImplementation(uiMethod) : NULL; if (!uiHit) return;
    __block IMP previous=NULL;
    IMP replacement=imp_implementationWithBlock(^UIView *(UIWindow *window,CGPoint point,UIEvent *event) {
        UIView *native=((UIView *(*)(id,SEL,CGPoint,id))previous)(window,selector,point,event);
        if (!NSThread.isMainThread || !LAActiveAudienceSheets.count || !LAAudienceEnabled()) return native;

        UIView *ui=((UIView *(*)(id,SEL,CGPoint,id))uiHit)(window,selector,point,event);
        if (!ui || ui==native) return native;
        for (DyyinLAAudienceSheetV103 *session in LAActiveAudienceSheets.allObjects) {
            DyyinLAAudienceFallbackV103 *fallback=session.fallback;
            if (session.stopped || !fallback || fallback.window!=window || !LAOnScreen(fallback,window) ||
                session.revision!=DyyinLACredentialRevision() || ![session.owner isEqual:DyyinCurrentAccountID() ?: @""] ||
                ![ui isDescendantOfView:fallback]) continue;
             return ui;
        }
        return native;
    });
    if (!LAInstallAudienceHook(cls,selector,replacement,&previous)) imp_removeBlock(replacement);
}

static void LAInstallAudiencePopupHooks(void) {

    Class popup=NSClassFromString(@"BDXPopupViewController");
    for (NSString *name in @[@"viewDidAppear:",@"viewWillDisappear:"]) {
        SEL sel=NSSelectorFromString(name); Method m=class_getInstanceMethod(popup,sel); char flagType[12]={0};
        if (m) method_getArgumentType(m,2,flagType,sizeof(flagType));
        if (!LAInstanceMethod(popup,sel,"v",3) || (flagType[0]!='B' && flagType[0]!='c')) continue;
        BOOL enter=[name isEqual:@"viewDidAppear:"]; __block IMP previous=NULL;
        IMP replacement=imp_implementationWithBlock(^(UIViewController *controller,BOOL animated) {
            if (!enter) {
                for (DyyinLAAudienceSheetV103 *session in LAActiveAudienceSheets.allObjects)
                    if ([session.page isDescendantOfView:controller.viewIfLoaded] || [session.sheet isDescendantOfView:controller.viewIfLoaded]) [session stop];
                LAEndSheet(controller);
            }
            ((void (*)(id,SEL,BOOL))previous)(controller,sel,animated);
            if (enter) LAObserveAudiencePopup(controller);
        }); if (!LAInstallAudienceHook(popup,sel,replacement,&previous)) imp_removeBlock(replacement);
    }
    SEL layout=NSSelectorFromString(@"viewDidLayoutSubviews");
    if (LAInstanceMethod(popup,layout,"v",2)) {
        __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(UIViewController *controller) {
            ((void (*)(id,SEL))previous)(controller,layout);
            LAObserveAudiencePopup(controller);
        });
        if (!LAInstallAudienceHook(popup,layout,replacement,&previous)) imp_removeBlock(replacement);
    }
    for (NSString *name in @[@"container:didFinishLoadWithURL:",@"containerDidPageReady:sourceParam:"]) {
        SEL sel=NSSelectorFromString(name); if (!LAInstanceMethod(popup,sel,"v",4)) continue;
        Method method=class_getInstanceMethod(popup,sel); char first[16]={0},second[16]={0};
        method_getArgumentType(method,2,first,sizeof(first)); method_getArgumentType(method,3,second,sizeof(second));
        if (first[0]!='@' || second[0]!='@') continue;
        __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(UIViewController *controller,id container,id value) {
            ((void (*)(id,SEL,id,id))previous)(controller,sel,container,value);
            LAObserveAudiencePopup(controller);
        });
        if (!LAInstallAudienceHook(popup,sel,replacement,&previous)) imp_removeBlock(replacement);
    }
}
static void LAInstallAudienceViewHooks(void) {
    if (!LAAudienceViewHooks) LAAudienceViewHooks=[NSMutableSet new];
    for (NSString *className in @[@"LynxView",@"LynxListContainerView"]) {
        Class cls=NSClassFromString(className);
        for (NSString *methodName in @[@"didMoveToWindow",@"layoutSubviews"]) {
            NSString *key=[NSString stringWithFormat:@"%@.%@",className,methodName];
            if ([LAAudienceViewHooks containsObject:key]) continue;
            SEL selector=NSSelectorFromString(methodName);
            if (!LAInstanceMethod(cls,selector,"v",2)) continue;
            __block IMP previous=NULL;
            IMP replacement=imp_implementationWithBlock(^(UIView *view) {
                ((void (*)(id,SEL))previous)(view,selector);
                if (view.window) LAObserveAudienceView(view);
                else LAEndSheet(view);
            });
            BOOL installed=LAInstallAudienceHook(cls,selector,replacement,&previous);
            DyyinRecordHook([@"liveAnalysis.audience." stringByAppendingString:key],installed);
            if (installed) [LAAudienceViewHooks addObject:key]; else imp_removeBlock(replacement);
        }
    }
}
static void LAInstallAudienceHooksPass(void) {
    LAInstallAudienceWindowHooks();

    LAInstallAudienceViewHooks();
    Class cls=NSClassFromString(@"IESLiveAudienceRankListSwiftFragment");
    LAInstallAudiencePopupHooks();

        Class pager=NSClassFromString(@"BDXLynxSwiperCollectionView"); SEL offset=NSSelectorFromString(@"setContentOffset:");
        Method offsetMethod=class_getInstanceMethod(pager,offset); char pointType[80]={0};
        if (offsetMethod) method_getArgumentType(offsetMethod,2,pointType,sizeof(pointType));
        if (LAInstanceMethod(pager,offset,"v",3) && !strcmp(pointType,@encode(CGPoint))) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(UICollectionView *view,CGPoint point) {
                if (NSThread.isMainThread && fabs(view.contentOffset.x-point.x)>.1) for (DyyinLAAudienceSheetV103 *session in LAActiveAudienceSheets.allObjects)
                    if (session.fallback && [view isDescendantOfView:session.sheet]) { [session removeFallback]; [session clearRows]; }
                ((void (*)(id,SEL,CGPoint))previous)(view,offset,point);
            }); if (!LAInstallAudienceHook(pager,offset,replacement,&previous)) imp_removeBlock(replacement);
        }
        for (NSString *method in @[@"iesHYControllerDidFinishLoad:",@"iesHYControllerWillDismiss:",@"iesHYControllerDidDismiss:",@"puzzleHybridPopControllerDismissedWithObject:"]) {
            SEL sel=NSSelectorFromString(method); if (!LAInstanceMethod(cls,sel,"v",3)) continue;
            BOOL enter=[method isEqual:@"iesHYControllerDidFinishLoad:"]; __block IMP previous=NULL;
            IMP replacement=imp_implementationWithBlock(^(id fragment,id container) {
                if (!enter) LAEndSheet(fragment);
                ((void (*)(id,SEL,id))previous)(fragment,sel,container);
                if (enter) LABeginSheet(fragment,container);
            });
            if (!LAInstallAudienceHook(cls,sel,replacement,&previous)) imp_removeBlock(replacement);
        }
        SEL open=NSSelectorFromString(@"openHybridURL:fromInside:");
        Method method=class_getInstanceMethod(cls,open); char arg[16]={0}; if (method) method_getArgumentType(method,3,arg,sizeof(arg));
        if (LAInstanceMethod(cls,open,"@",4) && arg[0]=='@') {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^id(id fragment,id url,id inside) {
                id container=((id (*)(id,SEL,id,id))previous)(fragment,open,url,inside); LABeginSheet(fragment,container); return container;
            }); if (!LAInstallAudienceHook(cls,open,replacement,&previous)) imp_removeBlock(replacement);
        } else if (LAInstanceMethod(cls,open,"@",4) && (arg[0]=='B' || arg[0]=='c')) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^id(id fragment,id url,BOOL inside) {
                id container=((id (*)(id,SEL,id,BOOL))previous)(fragment,open,url,inside); LABeginSheet(fragment,container); return container;
            }); if (!LAInstallAudienceHook(cls,open,replacement,&previous)) imp_removeBlock(replacement);
        }

        SEL custom=NSSelectorFromString(@"showAudienceRankListWithCustomParam:");
        if (LAInstanceMethod(cls,custom,"@",3)) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^id(id fragment,id params) {
                id container=((id (*)(id,SEL,id))previous)(fragment,custom,params);
                LABeginSheet(fragment,container); return container;
            }); if (!LAInstallAudienceHook(cls,custom,replacement,&previous)) imp_removeBlock(replacement);
        }
        SEL kross=NSSelectorFromString(@"showLynxAudienceListWith:customParam:useKrossRouter:");
        Method krossMethod=class_getInstanceMethod(cls,kross); char kind[16]={0}, flag[16]={0}, customType[16]={0};
        if (krossMethod) { method_getArgumentType(krossMethod,2,kind,sizeof(kind)); method_getArgumentType(krossMethod,3,customType,sizeof(customType)); method_getArgumentType(krossMethod,4,flag,sizeof(flag)); }
        if (LAInstanceMethod(cls,kross,"@",5) && kind[0]=='q' && customType[0]=='@' && (flag[0]=='B' || flag[0]=='c')) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^id(id fragment,long long type,id params,BOOL useKross) {
                id container=((id (*)(id,SEL,long long,id,BOOL))previous)(fragment,kross,type,params,useKross);
                LABeginSheet(fragment,container); return container;
            }); if (!LAInstallAudienceHook(cls,kross,replacement,&previous)) imp_removeBlock(replacement);
        }
        for (NSString *name in @[@"showAudienceRankList",@"componentUnmount"]) {
            SEL sel=NSSelectorFromString(name); if (!LAInstanceMethod(cls,sel,"v",2)) continue;
            BOOL entering=[name isEqual:@"showAudienceRankList"]; __block IMP previous=NULL;
            IMP replacement=imp_implementationWithBlock(^(id fragment) {
                if (!entering) LAEndSheet(fragment);
                ((void (*)(id,SEL))previous)(fragment,sel);
                DyyinLAAudienceSheetV103 *existing=objc_getAssociatedObject(fragment,&LASheetKey);
                if (entering && (!existing || existing.stopped)) LABeginSheet(fragment,nil);
            }); if (!LAInstallAudienceHook(cls,sel,replacement,&previous)) imp_removeBlock(replacement);
        }

        NSDictionary *rebind=@{@"LynxListContainerComponentWrapper":@"setHoldingUI:",@"LynxListViewCellLightLynxUI":@"addLynxUI:"};
        for (NSString *name in rebind) {
            Class rowClass=NSClassFromString(name); SEL sel=NSSelectorFromString(rebind[name]);
            if (!LAInstanceMethod(rowClass,sel,"v",3)) continue;
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(UIView *row,id ui){
                if (objc_getAssociatedObject(row,&LADecorationKey)) LAClearWrapper(row);
                ((void (*)(id,SEL,id))previous)(row,sel,ui);
            }); if (!LAInstallAudienceHook(rowClass,sel,replacement,&previous)) imp_removeBlock(replacement);
        }
        Class owner=NSClassFromString(@"LynxUIOwner"); SEL willReuse=NSSelectorFromString(@"listWillReuseNode:withItemKey:");
        Method reuseMethod=class_getInstanceMethod(owner,willReuse); char signType[16]={0};
        if (reuseMethod) method_getArgumentType(reuseMethod,2,signType,sizeof(signType));
        if (LAInstanceMethod(owner,willReuse,"v",4) && signType[0]=='q') {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(id uiOwner,long long sign,id key) {
                if (NSThread.isMainThread && LAActiveAudienceSheets.count) {
                    NSDictionary *holder=DyyinLAObject(LAProperty(uiOwner,@"uiHolder")); LAClearComponentRows(holder[@(sign)]);
                }
                ((void (*)(id,SEL,long long,id))previous)(uiOwner,willReuse,sign,key);
            }); if (!LAInstallAudienceHook(owner,willReuse,replacement,&previous)) imp_removeBlock(replacement);
        }
        Class component=NSClassFromString(@"LynxUIComponent"); SEL directKey=NSSelectorFromString(@"setItemKey:");
        if (LAInstanceMethod(component,directKey,"v",3)) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(id ui,id key) {
                if (NSThread.isMainThread && LAActiveAudienceSheets.count && ![LAProperty(ui,@"itemKey") isEqual:key]) LAClearComponentRows(ui);
                ((void (*)(id,SEL,id))previous)(ui,directKey,key);
            }); if (!LAInstallAudienceHook(component,directKey,replacement,&previous)) imp_removeBlock(replacement);
        }
        SEL rekey=NSSelectorFromString(@"setItemKey:requestReset:");
        Method rekeyMethod=class_getInstanceMethod(component,rekey); char resetType[16]={0};
        if (rekeyMethod) method_getArgumentType(rekeyMethod,3,resetType,sizeof(resetType));
        if (LAInstanceMethod(component,rekey,"v",4) && (resetType[0]=='B' || resetType[0]=='c')) {
            __block IMP previous=NULL; IMP replacement=imp_implementationWithBlock(^(id ui,id key,BOOL reset){
                if (NSThread.isMainThread && LAActiveAudienceSheets.count) LAClearComponentRows(ui);
                ((void (*)(id,SEL,id,BOOL))previous)(ui,rekey,key,reset);
            }); if (!LAInstallAudienceHook(component,rekey,replacement,&previous)) imp_removeBlock(replacement);
        }
}

static BOOL LAAudienceCoreHooksReady(void) {
    for (NSString *key in @[@"LynxView.didMoveToWindow",@"LynxView.layoutSubviews",@"LynxListContainerView.layoutSubviews",
        @"BDXPopupViewController.viewDidLayoutSubviews",@"IESLiveAudienceRankListSwiftFragment.showAudienceRankList"])
        if (![LAAudienceInstalledHooks containsObject:key]) return NO;
    return YES;
}
void DyyinLAInstallAudienceHooks(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DyyinLAInstallAudienceHooks(); }); return; }
    LAInstallAudienceHooksPass();
    static dispatch_once_t observe; dispatch_once(&observe,^{
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(__unused NSNotification *note) { if (LAAudienceEnabled()) DyyinLAInstallAudienceHooks(); }];
    });
    if (LAAudienceCoreHooksReady()) { [LAAudienceInstallTimer invalidate]; LAAudienceInstallTimer=nil; return; }
    if (LAAudienceInstallTimer) return;

    LAAudienceInstallTimer=[NSTimer timerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
        if ((!LAAudienceEnabled())) { [timer invalidate]; LAAudienceInstallTimer=nil; return; }
        if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
        LAInstallAudienceHooksPass();
        if (LAAudienceCoreHooksReady()) { [timer invalidate]; LAAudienceInstallTimer=nil; }
    }];
    [NSRunLoop.mainRunLoop addTimer:LAAudienceInstallTimer forMode:NSRunLoopCommonModes];
}
