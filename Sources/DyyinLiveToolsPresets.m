// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveToolsPresets.h"

NSUInteger DyyinLiveToolsNextIndex(DyyinLiveSendMode mode, NSUInteger count, NSUInteger previous, NSUInteger draw) {
    if (!count || count>DYYIN_LIVE_TOOLS_MAX_PRESETS) return NSNotFound;
    if (count==1) return 0;
    if (mode==DyyinLiveSendRandom) {
        if (previous>=count) return draw%count;
        NSUInteger index=draw%(count-1);
        return index>=previous ? index+1 : index;
    }
    if (previous>=count) return 0;
    return mode==DyyinLiveSendOrdered ? (previous+1)%count : previous;
}

NSUInteger DyyinLiveToolsTextLength(NSString *text) {
    NSUInteger offset = 0, count = 0;
    while (offset < text.length) {
        NSRange range = [text rangeOfComposedCharacterSequenceAtIndex:offset];
        offset = NSMaxRange(range);
        count++;
    }
    return count;
}

NSString *DyyinLiveToolsLimitText(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return @"";
    NSUInteger offset = 0, count = 0;
    while (offset < text.length && count < DYYIN_LIVE_TOOLS_MAX_TEXT) {
        offset = NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:offset]);
        count++;
    }
    return offset < text.length ? [text substringToIndex:offset] : text;
}

NSString *DyyinLiveToolsNormalizeText(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    return DyyinLiveToolsLimitText([value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
}

NSArray<NSString *> *DyyinLiveToolsRestorePresets(id stored, id legacyText, BOOL migrated) {
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    if ([stored isKindOfClass:NSArray.class]) {
        for (id value in stored) {
            NSString *text = DyyinLiveToolsNormalizeText(value);
            if (text.length && ![result containsObject:text]) [result addObject:text];
            if (result.count == DYYIN_LIVE_TOOLS_MAX_PRESETS) break;
        }
    }

    NSString *legacy = migrated ? @"" : DyyinLiveToolsNormalizeText(legacyText);
    if (legacy.length && result.count < DYYIN_LIVE_TOOLS_MAX_PRESETS && ![result containsObject:legacy]) [result addObject:legacy];
    return [NSArray arrayWithArray:result];
}
