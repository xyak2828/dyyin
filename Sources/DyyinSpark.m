// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinSpark.h"
#import "DyyinSparkPolicy.h"
#import "DyyinSparkProjection.h"
#import <stdatomic.h>

static NSString *const DyyinSparkMasterKey = @"spark.enabled";
static NSString *const DyyinSparkSettingsKey = @"spark.settings";
static char DyyinSparkManagerScopeKey, DyyinSparkPopupBindingKey, DyyinSparkValueScopeKey;
static NSHashTable *DyyinSparkManagers, *DyyinSparkPanels, *DyyinSparkPopupViews;
static NSMutableArray *DyyinSparkPopupRoutes;
static NSMutableSet *DyyinSparkTouchedScopes;
static __weak id DyyinSparkService, DyyinSparkInjector;
static IMP DyyinSparkOriginalFlame, DyyinSparkOriginalChat, DyyinSparkOriginalInjector, DyyinSparkOriginalClientInjector;
static __thread NSUInteger DyyinSparkNativeReadDepth;
static _Atomic(uint64_t) DyyinSparkRevision, DyyinSparkManagerGeneration;
static NSObject *DyyinSparkManagerLock(void) {
    static NSObject *lock; static dispatch_once_t once; dispatch_once(&once, ^{ lock = [NSObject new]; }); return lock;
}
static NSArray *DyyinSparkManagerSnapshot(void) {
    @synchronized (DyyinSparkManagerLock()) { return DyyinSparkManagers.allObjects ?: @[]; }
}
@interface DyyinSparkPanelBindingV103 : NSObject
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) NSString *conversation;
@property(nonatomic, weak) id nativeConversation;
@property(nonatomic, weak) id model;
@property(nonatomic, weak) id viewModel;
@property(nonatomic, weak) id context;
@property(nonatomic, copy) NSString *schema;
@property(nonatomic, copy) NSString *channel;
@property(nonatomic, copy) NSString *bundle;
@end
@implementation DyyinSparkPanelBindingV103
@end

static BOOL DyyinSparkSignature(Method method, const char *returns, const char *arguments) {
    if (!method) return NO;
    NSMethodSignature *s = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (s.methodReturnType[0] != returns[0] || s.numberOfArguments != strlen(arguments) + 2) return NO;
    for (NSUInteger i = 0; arguments[i]; i++) if ([s getArgumentTypeAtIndex:i + 2][0] != arguments[i]) return NO;
    return YES;
}
static NSString *DyyinSparkConversationID(id conversation) {
    if (!conversation) return nil;
    id wrappedNative = DyyinRead(conversation, @"con");
    NSString *wrapperID = DyyinIdentifier(DyyinRead(conversation, @"conversationID")) ?: DyyinIdentifier(DyyinRead(conversation, @"identifier"));
    NSString *nativeID = DyyinIdentifier(DyyinRead(wrappedNative, @"identifier"));
    if (wrapperID.length && nativeID.length && ![wrapperID isEqual:nativeID]) return nil;
    NSString *identifier = DyyinIdentifier(DyyinRead(conversation, @"conversationID")) ?:
                           DyyinIdentifier(DyyinRead(conversation, @"identifier")) ?:
                           DyyinIdentifier(DyyinRead(DyyinRead(conversation, @"con"), @"identifier"));
    if (!identifier.length || identifier.length > 512) return nil;
    id native = DyyinRead(conversation, @"con") ?: conversation;
    NSNumber *type = DyyinRead(native, @"type");
    if ([type isKindOfClass:NSNumber.class] && type.unsignedIntegerValue == 2) return identifier;
    return DyyinSparkSingleChatParts(identifier.UTF8String, NULL, NULL, NULL, NULL) ? identifier : nil;
}
static NSString *DyyinSparkSDKAccount(id conversation) {
    id native = DyyinRead(conversation, @"con") ?: conversation;
    Class model = NSClassFromString(@"TIMXOModel");
    if (!model || ![native isKindOfClass:model]) return nil;
    Ivar rootIvar = class_getInstanceVariable(model, "_r");
    const char *encoding = rootIvar ? ivar_getTypeEncoding(rootIvar) : NULL;
    if (!encoding || encoding[0] != '@' || encoding[1] == '?') return nil;
    id root = object_getIvar(native, rootIvar);
    NSString *account = DyyinIdentifier(DyyinRead(DyyinRead(root, @"config"), @"uid"));
    return account.length && ![account isEqualToString:@"0"] ? account : nil;
}
static NSString *DyyinSparkConversationAccount(id conversation) {
    NSString *account = DyyinCurrentAccountID(), *identifier = DyyinSparkConversationID(conversation);
    NSString *sdkAccount = DyyinSparkSDKAccount(conversation);
    id native = DyyinRead(conversation, @"con") ?: conversation;
    NSNumber *type = DyyinRead(native, @"type"), *participant = DyyinRead(native, @"isCurrentUserAParticipant");
    if ([type isKindOfClass:NSNumber.class] && type.unsignedIntegerValue == 2) {
        return DyyinSparkGroupBindingMatches(identifier.UTF8String, account.UTF8String, sdkAccount.UTF8String, 2,
            [participant isKindOfClass:NSNumber.class] && participant.boolValue) ? account : nil;
    }
    if ([type isKindOfClass:NSNumber.class] && type.unsignedIntegerValue != 1) return nil;
    return DyyinSparkSingleChatBindingMatches(identifier.UTF8String, account.UTF8String, sdkAccount.UTF8String, NULL) ? account : nil;
}
static BOOL DyyinSparkIsGroup(id conversation) {
    id native = DyyinRead(conversation, @"con") ?: conversation;
    NSNumber *type = DyyinRead(native, @"type");
    return [type isKindOfClass:NSNumber.class] && type.unsignedIntegerValue == 2 && DyyinSparkConversationAccount(conversation).length;
}
static id DyyinSparkContextConversation(id context) {
    id wrapper = DyyinRead(context, @"conversation"), native = DyyinRead(context, @"con");
    NSString *wrapperID = DyyinSparkConversationID(wrapper), *nativeID = DyyinSparkConversationID(native);
    if (wrapperID.length && nativeID.length && ![wrapperID isEqual:nativeID]) return nil;
    NSString *current = DyyinCurrentAccountID();
    for (id object in @[wrapper ?: NSNull.null, native ?: NSNull.null]) {
        NSString *owner = DyyinSparkSDKAccount(object);
        if (owner.length && ![owner isEqual:current]) return nil;
    }
    return nativeID.length ? native : wrapperID.length ? wrapper : nil;
}
static NSString *DyyinSparkContextPeerID(id context, id conversation) {
    NSString *account = DyyinSparkConversationAccount(conversation);
    char peerBuffer[33];
    if (!DyyinSparkSingleChatPeer(DyyinSparkConversationID(conversation).UTF8String,
                                  account.UTF8String, peerBuffer, sizeof(peerBuffer))) return nil;
    NSString *peerID = [NSString stringWithUTF8String:peerBuffer];
    id wrapper = DyyinRead(context, @"conversation");
    id peer = DyyinRead(context, @"peerUser") ?: DyyinRead(wrapper, @"peerUser");
    NSString *contextPeer = DyyinIdentifier(DyyinRead(peer, @"uid")) ?: DyyinIdentifier(DyyinRead(peer, @"userID"));
    NSString *declared = DyyinIdentifier(DyyinRead(wrapper ?: conversation, @"peerUserID"));
    if ([contextPeer isEqual:@"0"]) contextPeer = nil;
    if ([declared isEqual:@"0"]) declared = nil;
    NSString *identifier = DyyinSparkConversationID(conversation);
    if (!DyyinSparkSingleChatBindingMatches(identifier.UTF8String, account.UTF8String, NULL, contextPeer.UTF8String) ||
        !DyyinSparkSingleChatBindingMatches(identifier.UTF8String, account.UTF8String, NULL, declared.UTF8String)) return nil;
    return peerID;
}
static NSDictionary *DyyinSparkAllSettings(void) {
    id value = [DyyinPreferences() objectForKey:DyyinSparkSettingsKey];
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}
static NSDictionary *DyyinSparkOptions(NSString *account, NSString *conversation) {
    if (!account.length || !conversation.length) return @{};
    id accounts = DyyinSparkAllSettings()[account];
    id options = [accounts isKindOfClass:NSDictionary.class] ? accounts[conversation] : nil;
    return [options isKindOfClass:NSDictionary.class] ? options : @{};
}
static NSDictionary *DyyinSparkActiveOptions(NSString *account, NSString *conversation) {
    if (!account.length || !conversation.length || ![account isEqual:DyyinCurrentAccountID()] || !DyyinBool(DyyinSparkMasterKey)) return nil;
    NSDictionary *options = DyyinSparkOptions(account, conversation);
    if (![options[@"enabled"] isKindOfClass:NSNumber.class] || ![options[@"enabled"] boolValue]) return nil;
    unsigned days = 0;
    if (![options[@"lit"] isKindOfClass:NSNumber.class] || ![options[@"days"] isKindOfClass:NSNumber.class] ||
        !DyyinSparkParseDays([options[@"days"] stringValue].UTF8String, &days)) return nil;
    return options;
}
static BOOL DyyinSparkNeedsDetailProjection(NSString *account, NSString *conversation) {
    if (!account.length || !conversation.length || ![account isEqual:DyyinCurrentAccountID()]) return NO;
    NSArray *scope = @[account, conversation];
    BOOL active = DyyinSparkActiveOptions(account, conversation) != nil;
    @synchronized (DyyinSparkManagerLock()) {
        if (active) {
            if (!DyyinSparkTouchedScopes) DyyinSparkTouchedScopes = [NSMutableSet set];
            [DyyinSparkTouchedScopes addObject:scope];
        }
        return active || [DyyinSparkTouchedScopes containsObject:scope];
    }
}
static void DyyinSparkSave(NSString *account, NSString *conversation, NSDictionary *options) {
    if (!account.length || !conversation.length || ![account isEqual:DyyinCurrentAccountID()]) return;
    NSMutableDictionary *all = [DyyinSparkAllSettings() mutableCopy];
    id saved = all[account];
    NSMutableDictionary *chats = [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary dictionary];
    if (options.count) chats[conversation] = options; else [chats removeObjectForKey:conversation];
    if (chats.count) all[account] = chats; else [all removeObjectForKey:account];
    DyyinSet(DyyinSparkSettingsKey, all);
}

static BOOL DyyinSparkPanelScopeValid(DyyinSparkPanelBindingV103 *binding) {
    return binding && DyyinSparkScopeMatches(binding.account.UTF8String, binding.conversation.UTF8String,
        DyyinSparkConversationAccount(binding.nativeConversation).UTF8String, DyyinSparkConversationID(binding.nativeConversation).UTF8String);
}

static NSString *DyyinSparkURLString(id value) {
    if ([value isKindOfClass:NSString.class]) return [value length] <= 32768 ? value : nil;
    if ([value isKindOfClass:NSURL.class]) {
        NSString *string = [value absoluteString];
        return string.length <= 32768 ? string : nil;
    }
    return nil;
}
static BOOL DyyinSparkMergeRoute(NSMutableDictionary *route, NSDictionary *candidate, BOOL *hasAny) {
    if (![candidate isKindOfClass:NSDictionary.class]) return YES;
    for (NSString *key in @[@"conversation_id", @"channel", @"bundle"]) {
        if (!candidate[key]) continue;
        id raw = candidate[key];
        if (raw == NSNull.null) return NO;
        NSString *value = DyyinIdentifier(raw);
        if (!value.length) return NO;
        if (![key isEqual:@"conversation_id"] && ![raw isKindOfClass:NSString.class]) return NO;
        *hasAny = YES;
        NSString *existing = route[key];
        if (!DyyinSparkRouteFieldCompatible(existing.UTF8String, value.UTF8String)) return NO;
        route[key] = value;
    }
    return YES;
}
static BOOL DyyinSparkMergeRouteURL(NSMutableDictionary *route, id source, BOOL *hasAny) {
    if (!source) return YES;
    NSString *schema = DyyinSparkURLString(source);
    if (!schema.length) return NO;
    NSURLComponents *components = [NSURLComponents componentsWithString:schema];
    if (!components) return NO;
    NSMutableDictionary *fromURL = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in components.queryItems) {
        if (![@[@"conversation_id", @"channel", @"bundle"] containsObject:item.name]) continue;
        if (!item.value.length || fromURL[item.name]) return NO;
        fromURL[item.name] = item.value;
    }
    return DyyinSparkMergeRoute(route, fromURL, hasAny);
}
static BOOL DyyinSparkMergeRouteObject(NSMutableDictionary *route, id source, BOOL *hasAny) {
    if (!source || source == NSNull.null) return YES;
    if (!DyyinSparkMergeRouteURL(route, DyyinRead(source, @"originURL"), hasAny)) return NO;
    id schemaParams = DyyinRead(source, @"schemaParams");
    if (schemaParams && !DyyinSparkMergeRouteURL(route, DyyinRead(schemaParams, @"originURL"), hasAny)) return NO;
    for (id queryOwner in @[source, schemaParams ?: NSNull.null]) {
        if (queryOwner == NSNull.null) continue;
        id query = DyyinRead(queryOwner, @"queryItems");
        if (query && ![query isKindOfClass:NSDictionary.class]) return NO;
        if (query && !DyyinSparkMergeRoute(route, query, hasAny)) return NO;
        NSMutableDictionary *fields = [NSMutableDictionary dictionary];
        for (NSString *key in @[@"channel", @"bundle"]) {
            id value = DyyinRead(queryOwner, key);
            if (value && ![value isKindOfClass:NSString.class]) return NO;
            if ([value length]) fields[key] = value;
        }
        if (!DyyinSparkMergeRoute(route, fields, hasAny)) return NO;
    }
    return YES;
}
static NSDictionary *DyyinSparkPopupRoute(NSString *schema) {
    NSMutableDictionary *route = [NSMutableDictionary dictionary]; BOOL hasAny = NO;
    if (!DyyinSparkMergeRouteURL(route, schema, &hasAny) || route.count != 3) return nil;
    return [route copy];
}
static NSDictionary *DyyinSparkPopupRouteForObject(id object, id context, NSString **schemaOut) {
    NSMutableDictionary *route = [NSMutableDictionary dictionary]; BOOL hasAny = NO;
    if (!DyyinSparkMergeRouteObject(route, object, &hasAny) || !DyyinSparkMergeRouteObject(route, context, &hasAny)) return nil;
    NSString *schema = DyyinSparkURLString(DyyinRead(object, @"originURL")) ?: DyyinSparkURLString(DyyinRead(context, @"originURL"));
    if (schemaOut) *schemaOut = schema;
    if (route.count != 3) return nil;
    return [route copy];
}
static BOOL DyyinSparkPopupRouteIsBound(DyyinSparkPanelBindingV103 *binding, NSDictionary *route) {
    return DyyinSparkPanelScopeValid(binding) && DyyinSparkPopupRouteMatches(binding.account.UTF8String,
        binding.conversation.UTF8String, DyyinCurrentAccountID().UTF8String, [route[@"conversation_id"] UTF8String],
        binding.channel.UTF8String, binding.bundle.UTF8String, [route[@"channel"] UTF8String], [route[@"bundle"] UTF8String]);
}
static DyyinSparkPanelBindingV103 *DyyinSparkPopupScopeWithRoute(id conversation, NSString *schema, NSDictionary *route) {
    NSString *account = DyyinSparkConversationAccount(conversation), *identifier = DyyinSparkConversationID(conversation);
    if (!route || !account.length || ![identifier isEqual:route[@"conversation_id"]]) return nil;
    DyyinSparkPanelBindingV103 *binding = [DyyinSparkPanelBindingV103 new];
    binding.account = account; binding.conversation = identifier; binding.nativeConversation = conversation;
    binding.schema = schema; binding.channel = route[@"channel"]; binding.bundle = route[@"bundle"];
    return binding;
}
static DyyinSparkPanelBindingV103 *DyyinSparkPopupScope(id conversation, NSString *schema) {
    return DyyinSparkPopupScopeWithRoute(conversation, schema, DyyinSparkPopupRoute(schema));
}
static void DyyinSparkRememberPopupRoute(id conversation, NSString *schema) {
    DyyinSparkPanelBindingV103 *binding = DyyinSparkPopupScope(conversation, schema);
    if (!binding) return;
    if (!DyyinSparkPopupRoutes) DyyinSparkPopupRoutes = [NSMutableArray array];
    for (DyyinSparkPanelBindingV103 *old in [DyyinSparkPopupRoutes copy]) {
        if (!DyyinSparkPanelScopeValid(old) || DyyinSparkPopupRouteIsBound(old, DyyinSparkPopupRoute(schema)))
            [DyyinSparkPopupRoutes removeObjectIdenticalTo:old];
    }
    [DyyinSparkPopupRoutes addObject:binding];
    if (DyyinSparkPopupRoutes.count > 32) [DyyinSparkPopupRoutes removeObjectAtIndex:0];
}
static DyyinSparkPanelBindingV103 *DyyinSparkPopupScopeForRoute(NSString *schema, NSDictionary *route) {
    if (!NSThread.isMainThread) return nil;
    if (!route) return nil;
    for (DyyinSparkPanelBindingV103 *candidate in DyyinSparkPopupRoutes.reverseObjectEnumerator)
        if (DyyinSparkPopupRouteIsBound(candidate, route)) return DyyinSparkPopupScopeWithRoute(candidate.nativeConversation, schema, route);
    if (![route[@"channel"] isEqual:@"im_flame_reactlynx"] ||
        ![route[@"bundle"] isEqual:@"react_popup_fire_achievement/template.js"]) return nil;
    Class utility = NSClassFromString(@"IESIMConversationUtility");
    SEL lookup = NSSelectorFromString(@"conversationForIdentifier:");
    if (!DyyinSparkSignature(class_getClassMethod(utility, lookup), "@", "@")) return nil;
    id conversation = ((id (*)(id, SEL, id))objc_msgSend)(utility, lookup, route[@"conversation_id"]);
    return DyyinSparkPopupScopeWithRoute(conversation, schema, route);
}
static DyyinSparkPanelBindingV103 *DyyinSparkPopupScopeForSchema(NSString *schema) {
    return DyyinSparkPopupScopeForRoute(schema, DyyinSparkPopupRoute(schema));
}

static id DyyinSparkReadNative(id service, id conversation, BOOL chat) {
    IMP original = chat ? DyyinSparkOriginalChat : DyyinSparkOriginalFlame;
    if (!service || !original) return nil;
    DyyinSparkNativeReadDepth++;
    @try { return ((id (*)(id, SEL, id))original)(service,
        NSSelectorFromString(chat ? @"imStreakInfoChatDataModelForConversation:" : @"imStreakFlameInfoModelForConversation:"), conversation); }
    @finally { DyyinSparkNativeReadDepth--; }
}
static NSString *DyyinSparkLevelForConversation(id conversation, id flame, id chat) {
    id level = DyyinRead(flame, @"level");
    if ([level isKindOfClass:NSString.class] && [level length] && ![level isEqual:@"disable"]) return level;
    Class cls = NSClassFromString(@"AWEIMChatListConsecutiveChatDaysHintProvider");
    SEL shared = NSSelectorFromString(@"sharedInstance"), getter = NSSelectorFromString(@"chatLevelWithConversation:");
    if (DyyinSparkSignature(class_getClassMethod(cls, shared), "@", "") &&
        DyyinSparkSignature(class_getInstanceMethod(cls, getter), "@", "@")) {
        id provider = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
        level = ((id (*)(id, SEL, id))objc_msgSend)(provider, getter, conversation);
        if ([level isKindOfClass:NSString.class] && [level length] && ![level isEqual:@"disable"]) return level;
    }
    return DyyinSparkProjectionLevel(flame, chat);
}
static NSDictionary *DyyinSparkNativeDefaults(NSString *account, NSString *conversation) {
    for (id manager in DyyinSparkManagerSnapshot()) {
        id native = DyyinRead(manager, @"conversation");
        if (!DyyinSparkScopeMatches(account.UTF8String, conversation.UTF8String,
            DyyinSparkConversationAccount(native).UTF8String, DyyinSparkConversationID(native).UTF8String)) continue;
        id flame = DyyinSparkReadNative(DyyinSparkService, native, NO);
        unsigned days = 1; id value = DyyinRead(flame, @"days");
        if ([value isKindOfClass:NSNumber.class]) DyyinSparkParseDays([value stringValue].UTF8String, &days);
        return @{@"days":@(days), @"lit":@([DyyinRead(flame, @"state") longLongValue] == 1)};
    }
    return @{@"days":@1, @"lit":@YES};
}
static NSDictionary *DyyinSparkGenerateDetail(DyyinSparkPanelBindingV103 *binding) {
    if (!DyyinSparkPanelScopeValid(binding) || !DyyinSparkOriginalInjector ||
        !DyyinSparkNeedsDetailProjection(binding.account, binding.conversation)) return nil;
    id injector = DyyinSparkInjector;
    if (!injector) injector = [NSClassFromString(@"AWEIMStreakHunterBizDataInjector") new];
    if (!injector) return nil;
    @try {
        id value = ((id (*)(id, SEL, id))DyyinSparkOriginalInjector)(injector,
            NSSelectorFromString(@"achievementIMHunterServerDataWithConversation:"), binding.nativeConversation);
        value = DyyinSparkProjectDetail(value, DyyinSparkActiveOptions(binding.account, binding.conversation));
        id client = DyyinSparkOriginalClientInjector ? ((id (*)(id, SEL, id))DyyinSparkOriginalClientInjector)(injector,
            NSSelectorFromString(@"achievementIMHunterClientDataWithConversation:"), binding.nativeConversation) : nil;
        if (![value isKindOfClass:NSDictionary.class] || ![client isKindOfClass:NSDictionary.class]) return nil;
        return @{@"server":value, @"client":client};
    } @catch (__unused NSException *exception) { return nil; }
}
static DyyinSparkPanelBindingV103 *DyyinSparkPopupForViewModel(id viewModel, id model) {
    if (!NSThread.isMainThread) return nil;
    NSString *schema = DyyinSparkURLString(DyyinRead(model, @"schema"));
    DyyinSparkPanelBindingV103 *binding = objc_getAssociatedObject(viewModel, &DyyinSparkPopupBindingKey);
    if (binding && (binding.model != model || !DyyinSparkPopupRouteIsBound(binding, DyyinSparkPopupRoute(schema)))) binding = nil;
    if (!binding) binding = DyyinSparkPopupScopeForSchema(schema);
    objc_setAssociatedObject(viewModel, &DyyinSparkPopupBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (binding) {
        binding.model = model; binding.viewModel = viewModel;
        id context = DyyinRead(DyyinRead(viewModel, @"context"), @"bdxContext");
        binding.context = context;
        if (context) objc_setAssociatedObject(context, &DyyinSparkPopupBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!DyyinSparkPanels) DyyinSparkPanels = [NSHashTable weakObjectsHashTable];
        [DyyinSparkPanels addObject:viewModel];
    }
    return binding;
}
static DyyinSparkPanelBindingV103 *DyyinSparkPopupForBDX(id view) {
    if (!NSThread.isMainThread) return nil;
    id params = DyyinRead(view, @"params"), context = DyyinRead(params, @"context"); NSString *schema = nil;
    NSDictionary *route = DyyinSparkPopupRouteForObject(params, context, &schema);
    DyyinSparkPanelBindingV103 *binding = objc_getAssociatedObject(view, &DyyinSparkPopupBindingKey);
    if (binding && (binding.model != params || binding.context != context || !DyyinSparkPopupRouteIsBound(binding, route))) binding = nil;
    if (!binding) binding = DyyinSparkPopupScopeForRoute(schema, route);
    objc_setAssociatedObject(view, &DyyinSparkPopupBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (binding) {
        binding.model = params; binding.context = context;
        if (!DyyinSparkPopupViews) DyyinSparkPopupViews = [NSHashTable weakObjectsHashTable];
        [DyyinSparkPopupViews addObject:view];
    }
    return binding;
}
static id DyyinSparkValueDictionary(id value) {
    if ([value isKindOfClass:NSDictionary.class]) return value;
    if ([value isKindOfClass:NSClassFromString(@"LynxTemplateData")]) return DyyinRead(value, @"dictionary");
    if ([value isKindOfClass:NSString.class] && [value length] < 2097152)
        return [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    return nil;
}
static BOOL DyyinSparkValueMatchesScope(id value, DyyinSparkPanelBindingV103 *binding) {
    NSDictionary *stamp = objc_getAssociatedObject(value, &DyyinSparkValueScopeKey);
    if (stamp && (!binding || !DyyinSparkScopeMatches([stamp[@"account"] UTF8String], [stamp[@"conversation"] UTF8String],
        binding.account.UTF8String, binding.conversation.UTF8String))) return NO;
    if (!binding) return YES;
    id data = DyyinSparkValueDictionary(value);
    if (![data isKindOfClass:NSDictionary.class]) return YES;
    id client = data[@"__clientData"] ?: data;
    id info = [client isKindOfClass:NSDictionary.class] ? client[@"conversation_info"] : nil;
    id identifier = [info isKindOfClass:NSDictionary.class] ? info[@"conversation_id"] : nil;
    return !identifier || ([identifier isKindOfClass:NSString.class] && [identifier isEqual:binding.conversation]);
}
static id DyyinSparkStampValue(id value, DyyinSparkPanelBindingV103 *binding) {
    if (value && binding.account.length && binding.conversation.length)
        objc_setAssociatedObject(value, &DyyinSparkValueScopeKey,
            @{@"account":binding.account, @"conversation":binding.conversation}, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return value;
}
static NSDictionary *DyyinSparkProjectContainer(NSDictionary *data, DyyinSparkPanelBindingV103 *binding) {
    if (![data isKindOfClass:NSDictionary.class] || !DyyinSparkPanelScopeValid(binding)) return data;
    NSDictionary *generated = DyyinSparkGenerateDetail(binding);
    if (!generated) return data;
    NSDictionary *result = DyyinSparkMergeDetailEnvelope(data, generated[@"server"], generated[@"client"]);
    return result != data ? DyyinSparkStampValue(result, binding) : result;
}
static id DyyinSparkProjectValue(id value, DyyinSparkPanelBindingV103 *binding) {
    if (!DyyinSparkPanelScopeValid(binding) || !DyyinSparkValueMatchesScope(value, binding)) return value;
    if ([value isKindOfClass:NSDictionary.class]) return DyyinSparkProjectContainer(value, binding);
    if ([value isKindOfClass:NSString.class] && [value length] < 2097152) {
        id parsed = [NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        id visible = DyyinSparkProjectContainer(parsed, binding);
        if (visible != parsed && [NSJSONSerialization isValidJSONObject:visible]) {
            NSData *data = [NSJSONSerialization dataWithJSONObject:visible options:0 error:NULL];
            return data ? DyyinSparkStampValue([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding], binding) : value;
        }
    } else if ([value isKindOfClass:NSClassFromString(@"LynxTemplateData")]) {
        id dictionary = DyyinRead(value, @"dictionary"), visible = DyyinSparkProjectContainer(dictionary, binding);
        if (visible != dictionary) {
            id copy = DyyinRead(value, @"deepClone"); SEL update = NSSelectorFromString(@"updateWithDictionary:");
            if (copy && copy != value && DyyinSparkSignature(class_getInstanceMethod([copy class], update), "v", "@")) {
                ((void (*)(id, SEL, id))objc_msgSend)(copy, update, visible); return DyyinSparkStampValue(copy, binding);
            }
        }
    }
    return value;
}
static void DyyinSparkRefreshViews(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinSparkRefreshViews(); }); return; }
    atomic_fetch_add_explicit(&DyyinSparkRevision, 1, memory_order_acq_rel);
    SEL update = NSSelectorFromString(@"imStreakDataDidUpdateWithConversation:");
    for (id manager in DyyinSparkManagerSnapshot()) {
        id conversation = DyyinRead(manager, @"conversation");
        if (!DyyinSparkConversationAccount(conversation).length ||
            !DyyinSparkSignature(class_getInstanceMethod([manager class], update), "v", "@")) continue;
        ((void (*)(id, SEL, id))objc_msgSend)(manager, update, conversation);
    }
    SEL reload = NSSelectorFromString(@"containerStartLoadingWithType:");
    for (id viewModel in DyyinSparkPanels.allObjects) {
        DyyinSparkPanelBindingV103 *binding = DyyinSparkPopupForViewModel(viewModel, DyyinRead(viewModel, @"dynamicPatchModel"));
        if (DyyinSparkPanelScopeValid(binding) && DyyinSparkSignature(class_getInstanceMethod([viewModel class], reload), "v", "q"))
            ((void (*)(id, SEL, long long))objc_msgSend)(viewModel, reload, 6);
    }
    SEL bdxUpdate = NSSelectorFromString(@"updateData:processorName:");
    for (id view in DyyinSparkPopupViews.allObjects) {
        DyyinSparkPanelBindingV103 *binding = DyyinSparkPopupForBDX(view);
        NSDictionary *generated = DyyinSparkGenerateDetail(binding);
        if (!generated || !DyyinSparkSignature(class_getInstanceMethod([view class], bdxUpdate), "v", "@@")) continue;
        id current = DyyinRead(view, @"getCurrentData");
        id visible = DyyinSparkProjectValue(current, binding);
        if (visible != current) ((void (*)(id, SEL, id, id))objc_msgSend)(view, bdxUpdate, visible, nil);
    }
}
static void DyyinSparkInstallNativeModels(void) {
    Class service = NSClassFromString(@"_TtC15AWEIMGrowthImpl23StreakModuleServiceImpl");
    NSArray *names = @[@"imStreakFlameInfoModelForConversation:", @"imStreakInfoChatDataModelForConversation:"];
    static BOOL installed[2];
    for (NSUInteger index = 0; index < names.count; index++) {
        if (installed[index]) continue;
        SEL selector = NSSelectorFromString(names[index]); Method method = class_getInstanceMethod(service, selector);
        if (!DyyinSparkSignature(method, "@", "@")) continue;
        IMP original = method_getImplementation(method);
        if (index) DyyinSparkOriginalChat = original; else DyyinSparkOriginalFlame = original;
        IMP replacement = imp_implementationWithBlock(^id(id owner, id conversation) {
            BOOL nested = DyyinSparkNativeReadDepth > 0;
            id native = DyyinSparkReadNative(owner, conversation, index != 0);
            if (nested) return native;
            DyyinSparkService = owner;
            NSString *account = DyyinSparkConversationAccount(conversation), *identifier = DyyinSparkConversationID(conversation);
            NSDictionary *options = DyyinSparkActiveOptions(account, identifier);
            if (!options) return native;
            DyyinSparkNeedsDetailProjection(account, identifier);
            id chat = index ? native : DyyinSparkReadNative(owner, conversation, YES);
            id flame = index ? DyyinSparkReadNative(owner, conversation, NO) : native;
            id progress = DyyinRead(DyyinRead(chat, @"consecutiveCountInfoModel"), @"consecutiveCount");
            if (!flame && (![progress isKindOfClass:NSNumber.class] || [progress longLongValue] <= 0)) return native;
            NSString *level = DyyinSparkLevelForConversation(conversation, flame, chat);
            id visible = index ? DyyinSparkProjectChatModel(chat, flame, options, level) :
                DyyinSparkProjectFlameModel(flame, options, level);
            return visible;
        });
        class_replaceMethod(service, selector, replacement, method_getTypeEncoding(method)); installed[index] = YES;
    }
    DyyinRecordHook(@"spark.nativeFlameSource", installed[0]);
    DyyinRecordHook(@"spark.nativeChatSource", installed[1]);
}
static NSMethodSignature *DyyinSparkBlockSignature(id block) {
    if (!block || ![NSStringFromClass(object_getClass(block)) containsString:@"Block"]) return nil;
    struct BlockLayout { void *isa; int flags; int reserved; void *invoke; const void *descriptor; };
    const struct BlockLayout *layout = (__bridge const void *)block;
    if (!(layout->flags & (1 << 30)) || !layout->descriptor) return nil;
    const uint8_t *cursor = layout->descriptor; cursor += 2 * sizeof(unsigned long);
    if (layout->flags & (1 << 25)) cursor += 2 * sizeof(void *);
    const char *signature = *(const char *const *)cursor;
    return signature ? [NSMethodSignature signatureWithObjCTypes:signature] : nil;
}
static void DyyinSparkTrackManager(id manager, id conversation) {
    NSString *account = DyyinSparkConversationAccount(conversation), *identifier = DyyinSparkConversationID(conversation);
    uint64_t generation = atomic_fetch_add_explicit(&DyyinSparkManagerGeneration, 1, memory_order_acq_rel) + 1;
    NSDictionary *ticket = @{@"account":account ?: @"", @"conversation":identifier ?: @"", @"generation":@(generation)};
    objc_setAssociatedObject(manager, &DyyinSparkManagerScopeKey, ticket, OBJC_ASSOCIATION_RETAIN);
    @synchronized (DyyinSparkManagerLock()) {
        if (!DyyinSparkManagers) DyyinSparkManagers = [NSHashTable weakObjectsHashTable];
        [DyyinSparkManagers addObject:manager];
    }
}
static void DyyinSparkInstallManagers(void) {
    Class cls = NSClassFromString(@"_TtC15AWEIMGrowthImpl20StreakDisplayManager");
    static BOOL setup[2], attributed[2];
    NSArray *names = @[@"setupWithConversation:", @"setupWithConversation:peerUser:"];
    for (NSUInteger i = 0; i < names.count; i++) {
        if (setup[i]) continue;
        SEL selector = NSSelectorFromString(names[i]); Method method = class_getInstanceMethod(cls, selector);
        if (!DyyinSparkSignature(method, "v", i ? "@@" : "@")) continue;
        IMP original = method_getImplementation(method), replacement;
        if (i) replacement = imp_implementationWithBlock(^(id manager, id conversation, id peer) {
            DyyinSparkTrackManager(manager, conversation);
            ((void (*)(id, SEL, id, id))original)(manager, selector, conversation, peer);
        });
        else replacement = imp_implementationWithBlock(^(id manager, id conversation) {
            DyyinSparkTrackManager(manager, conversation);
            ((void (*)(id, SEL, id))original)(manager, selector, conversation);
        });
        class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); setup[i] = YES;
    }
    NSArray *callbacks = @[@"getStreakAttributedStringWithCompletion:", @"getStreakYYAttributedStringWithCompletion:"];
    for (NSUInteger i = 0; i < callbacks.count; i++) {
        if (attributed[i]) continue;
        SEL selector = NSSelectorFromString(callbacks[i]); Method method = class_getInstanceMethod(cls, selector);
        if (!DyyinSparkSignature(method, "v", "@")) continue;
        IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(id manager, id completion) {
            NSMethodSignature *signature = DyyinSparkBlockSignature(completion);
            NSDictionary *ticket = objc_getAssociatedObject(manager, &DyyinSparkManagerScopeKey);
            if (!ticket || !signature || signature.numberOfArguments != 3 || signature.methodReturnType[0] != 'v' ||
                [signature getArgumentTypeAtIndex:1][0] != '@' || strcmp([signature getArgumentTypeAtIndex:2], @encode(CGSize))) {
                ((void (*)(id, SEL, id))original)(manager, selector, completion); return;
            }
            uint64_t revision = atomic_load_explicit(&DyyinSparkRevision, memory_order_acquire);
            __weak id weakManager = manager;
            void (^wrapped)(id, CGSize) = ^(id result, CGSize size) {
                id owner = weakManager, current = DyyinRead(owner, @"conversation");
                NSDictionary *latest = objc_getAssociatedObject(owner, &DyyinSparkManagerScopeKey);
                BOOL same = DyyinSparkScopeMatches([ticket[@"account"] UTF8String],
                    [ticket[@"conversation"] UTF8String], DyyinSparkConversationAccount(current).UTF8String,
                    DyyinSparkConversationID(current).UTF8String);
                if (!DyyinSparkDeliveryIsCurrent([ticket[@"generation"] unsignedLongLongValue], [latest[@"generation"] unsignedLongLongValue],
                    revision, atomic_load_explicit(&DyyinSparkRevision, memory_order_acquire), same)) return;
                ((void (^)(id, CGSize))completion)(result, size);
            };
            ((void (*)(id, SEL, id))original)(manager, selector, wrapped);
        });
        class_replaceMethod(cls, selector, replacement, method_getTypeEncoding(method)); attributed[i] = YES;
    }
    DyyinRecordHook(@"spark.nativeManagerScope", setup[0] && setup[1]);
    DyyinRecordHook(@"spark.nativeDeliveryScope", attributed[0] && attributed[1]);
}
static void DyyinSparkInstallDetails(void) {
    static BOOL injectorInstalled, routeInstalled, hunterInstalled[2], initialInstalled[2], updateInstalled;
    static BOOL injectionEndInstalled;
    Class injector = NSClassFromString(@"AWEIMStreakHunterBizDataInjector");
    SEL clientInject = NSSelectorFromString(@"achievementIMHunterClientDataWithConversation:");
    Method clientMethod = class_getInstanceMethod(injector, clientInject);
    if (!DyyinSparkOriginalClientInjector && DyyinSparkSignature(clientMethod, "@", "@"))
        DyyinSparkOriginalClientInjector = method_getImplementation(clientMethod);
    SEL inject = NSSelectorFromString(@"achievementIMHunterServerDataWithConversation:");
    Method method = class_getInstanceMethod(injector, inject);
    if (!injectorInstalled && DyyinSparkSignature(method, "@", "@")) {
        DyyinSparkOriginalInjector = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^id(id owner, id conversation) {
            DyyinSparkInjector = owner;
            return ((id (*)(id, SEL, id))DyyinSparkOriginalInjector)(owner, inject, conversation);
        });
        class_replaceMethod(injector, inject, replacement, method_getTypeEncoding(method)); injectorInstalled = YES;
    }
    Class param = NSClassFromString(@"IESIMOpenHunterContainerParamModel");
    SEL setter = NSSelectorFromString(@"setConversation:"); method = class_getInstanceMethod(param, setter);
    if (!routeInstalled && DyyinSparkSignature(method, "v", "@")) {
        IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(id model, id conversation) {
            ((void (*)(id, SEL, id))original)(model, setter, conversation);
            if (NSThread.isMainThread) DyyinSparkRememberPopupRoute(conversation, DyyinRead(model, @"schema"));
        });
        class_replaceMethod(param, setter, replacement, method_getTypeEncoding(method)); routeInstalled = YES;
    }
    Class hunter = NSClassFromString(@"HunterContainerViewModel");
    NSArray *names = @[@"getContainerData", @"getUpdatedContainerDataWithDynamicPatchModel:"];
    for (NSUInteger i = 0; i < names.count; i++) {
        if (hunterInstalled[i]) continue;
        SEL selector = NSSelectorFromString(names[i]); method = class_getInstanceMethod(hunter, selector);
        if (!DyyinSparkSignature(method, "@", i ? "@" : "")) continue;
        IMP original = method_getImplementation(method), replacement;
        if (i) replacement = imp_implementationWithBlock(^id(id viewModel, id model) {
            id data = ((id (*)(id, SEL, id))original)(viewModel, selector, model);
            return DyyinSparkProjectValue(data, DyyinSparkPopupForViewModel(viewModel, model));
        });
        else replacement = imp_implementationWithBlock(^id(id viewModel) {
            id data = ((id (*)(id, SEL))original)(viewModel, selector);
            return DyyinSparkProjectValue(data, DyyinSparkPopupForViewModel(viewModel, DyyinRead(viewModel, @"dynamicPatchModel")));
        });
        class_replaceMethod(hunter, selector, replacement, method_getTypeEncoding(method)); hunterInstalled[i] = YES;
    }
    Class plugin = NSClassFromString(@"IESIMHunterDataInjectionPlugin");
    SEL processEnd = NSSelectorFromString(@"onHunterProcessEnd:"); method = class_getInstanceMethod(plugin, processEnd);
    if (!injectionEndInstalled && DyyinSparkSignature(method, "v", "@")) {
        IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(id owner, id argument) {
            ((void (*)(id, SEL, id))original)(owner, processEnd, argument);
            if (!NSThread.isMainThread) return;
            id container = DyyinRead(owner, @"hunterContainerView"), model = DyyinRead(container, @"dynamicPatchModel");
            NSString *schema = DyyinSparkURLString(DyyinRead(model, @"schema"));
            DyyinSparkPanelBindingV103 *binding = DyyinSparkPopupScopeForSchema(schema);
            if (!binding) return;
            id context = DyyinRead(DyyinRead(owner, @"hunterContext"), @"bdxContext");
            id data = DyyinRead(context, @"initialData"), visible = DyyinSparkProjectValue(data, binding);
            if (context) objc_setAssociatedObject(context, &DyyinSparkPopupBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (visible != data) DyyinWrite(context, @"initialData", visible);
        });
        class_replaceMethod(plugin, processEnd, replacement, method_getTypeEncoding(method)); injectionEndInstalled = YES;
    }
    Class bdx = NSClassFromString(@"BDXLynxView");
    NSArray *initial = @[@"getNewInitialData", @"p_generateInitData_deprecated"];
    for (NSUInteger i = 0; i < initial.count; i++) {
        if (initialInstalled[i]) continue;
        SEL selector = NSSelectorFromString(initial[i]); method = class_getInstanceMethod(bdx, selector);
        if (!DyyinSparkSignature(method, "@", "")) continue;
        IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^id(id view) {
            id data = ((id (*)(id, SEL))original)(view, selector);
            DyyinSparkPanelBindingV103 *binding = DyyinSparkPopupForBDX(view);
            return DyyinSparkProjectValue(data, binding);
        });
        class_replaceMethod(bdx, selector, replacement, method_getTypeEncoding(method)); initialInstalled[i] = YES;
    }
    SEL update = NSSelectorFromString(@"updateData:processorName:"); method = class_getInstanceMethod(bdx, update);
    if (!updateInstalled && DyyinSparkSignature(method, "v", "@@")) {
        IMP original = method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^(id view, id data, id processor) {
            DyyinSparkPanelBindingV103 *binding = DyyinSparkPopupForBDX(view);
            if (!DyyinSparkValueMatchesScope(data, binding)) return;
            id visible = DyyinSparkProjectValue(data, binding);
            ((void (*)(id, SEL, id, id))original)(view, update, visible, processor);
        });
        class_replaceMethod(bdx, update, replacement, method_getTypeEncoding(method)); updateInstalled = YES;
    }
    DyyinRecordHook(@"spark.nativeDetailSource", injectorInstalled);
    DyyinRecordHook(@"spark.nativeDetailClientSource", DyyinSparkOriginalClientInjector != NULL);
    DyyinRecordHook(@"spark.detailRoute", routeInstalled);
    DyyinRecordHook(@"spark.detailContainer", hunterInstalled[0] && hunterInstalled[1]);
    DyyinRecordHook(@"spark.detailFinalInjection", injectionEndInstalled);
    DyyinRecordHook(@"spark.detailGeneratedData", initialInstalled[0] && initialInstalled[1]);
    DyyinRecordHook(@"spark.detailUpdate", updateInstalled);
}
void DyyinInstallSpark(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DyyinInstallSpark(); }); return; }
    [DyyinPreferences() registerDefaults:@{DyyinSparkMasterKey:@NO, DyyinSparkSettingsKey:@{}}];
    DyyinSparkInstallNativeModels(); DyyinSparkInstallManagers(); DyyinSparkInstallDetails();
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:DyyinPreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key = note.userInfo[@"key"];
            if (!key.length || [key hasPrefix:@"spark."]) DyyinSparkRefreshViews();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DyyinSparkRefreshViews(); }];
    });
    DyyinInstallSparkMenu();
}

@interface DyyinSparkControllerV103 : UITableViewController
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) NSString *conversation;
@property(nonatomic, copy) NSString *personName;
@end

static UITableViewCell *DyyinSparkCell(NSString *title, NSString *subtitle, BOOL arrow) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = DyyinCardBackground();
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = title; content.secondaryText = subtitle;
    content.textProperties.numberOfLines = 0; content.secondaryTextProperties.numberOfLines = 0;
    content.textProperties.color = UIColor.labelColor;
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(14, 20, 14, 20);
    cell.contentConfiguration = content;
    cell.accessoryType = arrow ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    return cell;
}
@implementation DyyinSparkControllerV103
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = self.conversation.length ? @"自定义火花" : @"聊天火花";
    self.tableView.rowHeight = UITableViewAutomaticDimension; self.tableView.estimatedRowHeight = 64;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:DyyinPreferencesChangedNotification object:nil];
    [self refresh];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refresh]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)refresh { DyyinStyleController(self); [self.tableView reloadData]; }
- (BOOL)validAccount {
    if (!self.account.length || ![self.account isEqual:DyyinCurrentAccountID()]) {
        DyyinToast(@"账号已变化，请重新打开火花设置"); return NO;
    }
    return YES;
}
- (NSDictionary *)options { return DyyinSparkOptions(self.account, self.conversation); }
- (NSMutableDictionary *)editableOptions {
    NSMutableDictionary *options = [self.options mutableCopy];
    NSDictionary *defaults = DyyinSparkNativeDefaults(self.account, self.conversation);
    if (![options[@"days"] isKindOfClass:NSNumber.class]) options[@"days"] = defaults[@"days"];
    if (![options[@"lit"] isKindOfClass:NSNumber.class]) options[@"lit"] = defaults[@"lit"];
    return options;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return self.conversation.length ? 3 : 1;
    return 1;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? (self.personName.length ? self.personName : @"显示设置") : @"恢复原状";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) return @"恢复后使用抖音原始显示，并同步已适配页面；不会影响真实火花、聊天记录或对方看到的内容。详情未更新时，可关闭后重新进入。";
    if (!self.conversation.length) return @"开启后，在聊天右上角信息页选择“自定义火花”，分别设置单聊或群聊的天数和点亮状态。沿用已有的原生火花入口和样式，仅改变本机显示，不增加真实天数或奖励。";
    return DyyinBool(DyyinSparkMasterKey) ? @"仅对此聊天生效，支持已点亮、已熄灭和点亮中的原生火花入口。沿用抖音图标、配色与布局，同步已适配的聊天、列表和详情；详情未更新时，可关闭后重新进入。" : @"总开关目前关闭，下面的设置会保留。请先在 抖音功能优化 → 聊天火花开启总开关。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section == 1) return DyyinSparkCell(self.conversation.length ? @"恢复此聊天原状" : @"恢复当前账号全部火花", @"清除对应的自定义显示设置", NO);
    if (path.row == 0) {
        UITableViewCell *cell = DyyinSparkCell(self.conversation.length ? @"启用此聊天" : @"启用火花自定义", @"只修改本机显示", NO);
        UISwitch *toggle = [UISwitch new]; toggle.onTintColor = DyyinAccent();
        toggle.on = self.conversation.length ? [self.options[@"enabled"] boolValue] : DyyinBool(DyyinSparkMasterKey);
        [toggle addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventValueChanged]; cell.accessoryView = toggle; return cell;
    }
    if (path.row == 1) return DyyinSparkCell(@"火花状态", [self.editableOptions[@"lit"] boolValue] ? @"点亮" : @"熄灭", YES);
    return DyyinSparkCell(@"显示天数", [NSString stringWithFormat:@"%@ 天", self.editableOptions[@"days"]], YES);
}
- (void)toggle:(UISwitch *)toggle {
    if (![self validAccount]) { [self refresh]; return; }
    if (!self.conversation.length) DyyinSet(DyyinSparkMasterKey, @(toggle.on));
    else { NSMutableDictionary *options = self.editableOptions; options[@"enabled"] = @(toggle.on); DyyinSparkSave(self.account, self.conversation, options); }
    DyyinToast(!toggle.on ? @"已恢复抖音原始显示" : self.conversation.length && !DyyinBool(DyyinSparkMasterKey) ?
               @"设置已保存，开启总开关后生效" : @"已启用火花自定义显示");
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (![self validAccount]) return;
    if (path.section == 1) {
        DyyinConfirm(self, @"恢复火花原状？", self.conversation.length ? @"将清除此聊天的自定义天数和状态，并恢复抖音原始显示。" : @"将清除当前账号所有聊天的火花自定义显示，其他账号的设置不受影响。", @"恢复原状", YES, ^{
            if (![self validAccount]) return;
            if (self.conversation.length) {
                DyyinSparkSave(self.account, self.conversation, nil); DyyinSparkRefreshViews(); [self refresh];
                DyyinSuccessToast(@"已恢复此聊天的火花显示");
            } else { DyyinRestoreSparkForAccount(self.account); [self refresh]; }
        }); return;
    }
    if (!self.conversation.length || path.row == 0) return;
    if (path.row == 1) {
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"火花状态" message:@"仅改变本机显示" preferredStyle:UIAlertControllerStyleActionSheet];
        sheet.overrideUserInterfaceStyle = DyyinInterfaceStyle(); sheet.view.tintColor = DyyinAccent();
        for (NSNumber *lit in @[@YES, @NO]) [sheet addAction:[UIAlertAction actionWithTitle:lit.boolValue ? @"点亮" : @"熄灭" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            if (![self validAccount]) return;
            NSMutableDictionary *options = self.editableOptions; options[@"lit"] = lit; DyyinSparkSave(self.account, self.conversation, options);
        }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = [tableView cellForRowAtIndexPath:path];
        sheet.popoverPresentationController.sourceRect = [tableView cellForRowAtIndexPath:path].bounds;
        [self presentViewController:sheet animated:YES completion:nil]; return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"显示天数" message:@"输入 1–99999 的整数，仅用于本机展示。" preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = DyyinInterfaceStyle(); alert.view.tintColor = DyyinAccent();
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.keyboardType = UIKeyboardTypeNumberPad; field.text = [self.editableOptions[@"days"] stringValue]; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        if (![self validAccount]) return;
        unsigned days = 0;
        if (!DyyinSparkParseDays(alert.textFields.firstObject.text.UTF8String, &days)) { DyyinToast(@"请输入 1–99999 的整数，原设置已保留"); return; }
        NSMutableDictionary *options = self.editableOptions; options[@"days"] = @(days); DyyinSparkSave(self.account, self.conversation, options);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end

UIViewController *DyyinSparkSettingsController(void) {
    DyyinSparkControllerV103 *controller = [DyyinSparkControllerV103 new]; controller.account = DyyinCurrentAccountID(); return controller;
}
@protocol DyyinSparkChatItemInitializableV103 <NSObject>
- (instancetype)initWithIdentifier:(NSString *)identifier;
@end
void DyyinSparkAppendChatItem(id provider, NSMutableArray *items) {
    id context = DyyinRead(provider, @"context");
    id conversation = DyyinSparkContextConversation(context);
    NSString *identifier = DyyinSparkConversationID(conversation), *account = DyyinSparkConversationAccount(conversation);
    NSString *peerID = DyyinSparkContextPeerID(context, conversation);
    BOOL group = DyyinSparkIsGroup(conversation);
    BOOL conversationMatched = identifier.length > 0;
    BOOL accountMatched = account.length > 0 && [account isEqual:DyyinCurrentAccountID()];
    BOOL peerMatched = group || peerID.length > 0;
    DyyinRecordHook(@"spark.chatEntry.conversation", conversationMatched);
    DyyinRecordHook(@"spark.chatEntry.account", accountMatched);
    DyyinRecordHook(@"spark.chatEntry.peer", peerMatched);
    DyyinRecordHook(@"spark.chatEntry.group", group);
    DyyinRecordHook(@"spark.chatEntry.itemModel", NO);
    DyyinRecordHook(@"spark.chatEntry.inserted", NO);
    if (!conversationMatched || !accountMatched || !peerMatched) return;
    for (id existing in items) if ([DyyinRead(existing, @"identifier") isEqual:@"com.dyyin.spark-settings"]) {
        DyyinRecordHook(@"spark.chatEntry.itemModel", YES);
        DyyinRecordHook(@"spark.chatEntry.inserted", YES); return;
    }
    Class cls = NSClassFromString(@"IESIMChatSettingsItemInfoViewModel"); SEL initializer = NSSelectorFromString(@"initWithIdentifier:");
    BOOL modelSupported = DyyinSparkSignature(class_getInstanceMethod(cls, initializer), "@", "@");
    DyyinRecordHook(@"spark.chatEntry.itemModel", modelSupported);
    if (!modelSupported) return;
    id item = [(id<DyyinSparkChatItemInitializableV103>)[cls alloc] initWithIdentifier:@"com.dyyin.spark-settings"];
    __weak id weakProvider = provider;
    dispatch_block_t open = ^{
        id currentContext = DyyinRead(weakProvider, @"context");
        id currentConversation = DyyinSparkContextConversation(currentContext);
        if (!DyyinSparkScopeMatches(account.UTF8String, identifier.UTF8String, DyyinCurrentAccountID().UTF8String,
                                    DyyinSparkConversationID(currentConversation).UTF8String) ||
            ![account isEqual:DyyinSparkConversationAccount(currentConversation)] ||
            (group ? !DyyinSparkIsGroup(currentConversation) : ![peerID isEqual:DyyinSparkContextPeerID(currentContext, currentConversation)])) {
            DyyinToast(@"会话信息已变化，请重新打开聊天信息页"); return;
        }
        DyyinSparkControllerV103 *controller = [DyyinSparkControllerV103 new]; controller.account = account; controller.conversation = identifier;
        id name = group ? DyyinRead(currentConversation, @"name") : DyyinRead(DyyinRead(currentContext, @"peerUser"), @"nickname");
        if ([name isKindOfClass:NSString.class]) controller.personName = name;
        UIViewController *source = DyyinRead(currentContext, @"hostViewController");
        DyyinPresentController([source isKindOfClass:UIViewController.class] ? source : DyyinTopController(), controller);
    };
    if (item && DyyinWrite(item, @"title", @"自定义火花") && DyyinWrite(item, @"subtitle", @"天数与点亮状态 · 仅本机显示") && DyyinWrite(item, @"onClicked", open)) {
        DyyinWrite(item, @"disableArrow", @NO); [items addObject:item];
        DyyinRecordHook(@"spark.chatEntry.inserted", YES);
    }
}

void DyyinResetSpark(void) {
    DyyinSet(DyyinSparkMasterKey, @NO); DyyinSet(DyyinSparkSettingsKey, @{}); DyyinSparkRefreshViews();
}
BOOL DyyinSparkHasCustomizationsForAccount(NSString *account) {
    if (!account.length || ![account isEqual:DyyinCurrentAccountID()]) return NO;
    id chats = DyyinSparkAllSettings()[account];
    return [chats isKindOfClass:NSDictionary.class] && [chats count] > 0;
}
void DyyinRestoreSparkForAccount(NSString *account) {
    if (!NSThread.isMainThread) {
        NSString *captured = [account copy]; dispatch_async(dispatch_get_main_queue(), ^{ DyyinRestoreSparkForAccount(captured); }); return;
    }
    if (!account.length || ![account isEqual:DyyinCurrentAccountID()]) {
        DyyinToast(@"账号已变化，请重新打开当前页面"); return;
    }
    NSMutableDictionary *all = [DyyinSparkAllSettings() mutableCopy];
    [all removeObjectForKey:account]; DyyinSet(DyyinSparkSettingsKey, all);
    DyyinSparkRefreshViews();
    DyyinSuccessToast(@"已恢复当前账号的火花显示");
}
