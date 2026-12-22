// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinEditContent.h"
#import "DyyinEditPolicy.h"
#import "DyyinRecallContent.h"

NSString *DyyinEditableText(id content) {
    if (![content isKindOfClass:NSDictionary.class]) return @"";
    for (NSString *key in @[@"text", @"text_content", @"rich_text", @"content"]) {
        id value = content[key];
        if (![value isKindOfClass:NSString.class] || ![value length] || [value isEqual:@"Recall Content Hided"]) continue;
        if ([value hasPrefix:@"{"] || [value hasPrefix:@"["]) {
            id decoded = [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            if ([decoded isKindOfClass:NSDictionary.class] && decoded != content) {
                id text = decoded[@"text"] ?: decoded[@"text_content"];
                if ([text isKindOfClass:NSString.class]) return text;
            }
            continue;
        }
        return value;
    }
    return @"";
}
NSDictionary *DyyinMergeEditRecord(NSDictionary *previous, NSDictionary *event) {
    NSDictionary *body = event[@"content"];
    BOOL available = [body isKindOfClass:NSDictionary.class] && body.count && ![body[@"text"] isEqual:@"Recall Content Hided"] && !DyyinRecallContentIsNotice(body);
    NSDictionary *last = [previous[@"versions"] lastObject];
    NSString *text = DyyinEditableText(body), *oldText = DyyinEditableText(last[@"content"]);
    BOOL same = text.length && oldText.length ? [text isEqual:oldText] : [body isEqual:last[@"content"]];
    DyyinEditDecision decision = DyyinDecideEdit(available && ![event[@"recalled"] boolValue], previous != nil,
        [event[@"edited"] boolValue], same, [previous[@"revisionTime"] doubleValue], [event[@"editTime"] doubleValue],
        [previous[@"revisionCount"] longLongValue], [event[@"editCount"] longLongValue]);
    if (decision == DyyinEditIgnore && !previous) return nil;
    NSMutableDictionary *result = previous ? [previous mutableCopy] : [NSMutableDictionary dictionary];
    for (NSString *key in @[@"key", @"account", @"conversation", @"messageID", @"serverID", @"sender", @"createdAt", @"senderName", @"senderAvatar", @"conversationName", @"group"])
        if (event[key] && (![event[key] isKindOfClass:NSString.class] || [event[key] length])) {
            if ([key isEqual:@"createdAt"] && ([result[key] doubleValue] > 0 || [event[key] doubleValue] <= 0)) continue;
            result[key] = event[key];
        }
    if (decision == DyyinEditIgnore) return [result isEqual:previous] ? previous : result;
    BOOL firstEdited = decision == DyyinEditFirstSeenEdited;
    if (!previous) { result[@"firstObservedAt"] = event[@"observedAt"] ?: @0; result[@"originalMissing"] = @(firstEdited); }
    double editTime = [event[@"editTime"] doubleValue];
    NSMutableArray *versions = [previous[@"versions"] mutableCopy] ?: [NSMutableArray array];
    BOOL edited = decision != DyyinEditBaseline;
    NSDictionary *version = @{@"content": body, @"text": text, @"summary": DyyinRecallSummary(@{@"content": body, @"available": @YES}),
        @"edited": @(edited), @"editTime": @(edited ? editTime : 0), @"observedAt": event[@"observedAt"] ?: @0,
        @"editor": event[@"editor"] ?: @"", @"serverCount": event[@"editCount"] ?: @0};
    [versions addObject:version]; result[@"versions"] = versions;
    result[@"revisionTime"] = @(editTime); result[@"revisionCount"] = event[@"editCount"] ?: @0;
    result[@"changes"] = @([previous[@"changes"] unsignedIntegerValue] + (edited ? 1 : 0));
    result[@"lastEditAt"] = edited ? @(editTime > 0 ? editTime : [event[@"observedAt"] doubleValue]) : @0;
    result[@"summary"] = version[@"summary"];
    return result;
}
