// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveRoomContext.h"
#import <objc/runtime.h>
id DyyinLiveRoomValue(id object, NSString *key) {
    if (!object || object==NSNull.null || !key.length) return nil;
    if (![object isKindOfClass:NSDictionary.class] && ![object respondsToSelector:NSSelectorFromString(key)]) {
        Class cls=object_getClass(object);
        IMP undefined=class_getMethodImplementation(cls,@selector(valueForUndefinedKey:));
        IMP standard=class_getMethodImplementation(NSObject.class,@selector(valueForUndefinedKey:));
        IMP read=class_getMethodImplementation(cls,@selector(valueForKey:));
        IMP standardRead=class_getMethodImplementation(NSObject.class,@selector(valueForKey:));
        NSString *capital=[key stringByReplacingCharactersInRange:NSMakeRange(0,1) withString:[key substringToIndex:1].uppercaseString];
        BOOL alternate=[object respondsToSelector:NSSelectorFromString([@"get" stringByAppendingString:capital])] ||
            [object respondsToSelector:NSSelectorFromString([@"is" stringByAppendingString:capital])];
        if (undefined==standard && read==standardRead && !alternate && !class_getInstanceVariable(cls,key.UTF8String) &&
            !class_getInstanceVariable(cls,[@"_" stringByAppendingString:key].UTF8String)) return nil;
    }
    @try {
        id value=[object isKindOfClass:NSDictionary.class] ? [object objectForKey:key] : [object valueForKey:key];
        return value==NSNull.null ? nil : value;
    } @catch (__unused NSException *e) { return nil; }
}
static NSString *DyyinRoomNumber(id value) {
    NSString *s=[value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
    if (!s.length || s.length>95 || [s isEqualToString:@"0"]) return nil;
    for (NSUInteger i=0;i<s.length;i++) if ([s characterAtIndex:i]<'0' || [s characterAtIndex:i]>'9') return nil;
    return s;
}
static NSString *DyyinResolveRoom(id object, NSUInteger depth, NSHashTable *seen, NSUInteger *remaining) {
    if (!object || depth>5 || !*remaining || [seen containsObject:object]) return nil;
    (*remaining)--; [seen addObject:object];
    NSString *number=DyyinRoomNumber(object); if (number) return number;
    for (NSString *key in @[@"roomID",@"roomIdStr",@"roomId",@"room_id_str",@"room_id",@"idStr",@"id_str",@"identifier"])
        if ((number=DyyinRoomNumber(DyyinLiveRoomValue(object,key)))) return number;

    for (NSString *key in @[@"roomModel",@"roomGuarder",@"room",@"currentRoom",@"roomConfig",@"enterProcess",@"rawRoom",@"rawHTSLiveRoomModel",@"liveRoom",@"roomAisle",@"originRoom"]) {
        id nested=DyyinLiveRoomValue(object,key);
        if (nested && nested!=object && (number=DyyinResolveRoom(nested,depth+1,seen,remaining))) return number;
    }
    return nil;
}
NSString *DyyinLiveContextRoomID(id object) {
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSUInteger remaining=64;
    return DyyinResolveRoom(object,0,seen,&remaining);
}
