// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinArchiveStorage.h"

NSURL *DyyinPrepareArchiveDirectory(NSURL *support, NSString *component, NSError **error) {
    if (!support.isFileURL || ![@[@"Recall", @"EditHistory"] containsObject:component]) return nil;
    NSFileManager *manager = NSFileManager.defaultManager;
    NSDictionary *protection = @{NSFileProtectionKey: NSFileProtectionCompleteUntilFirstUserAuthentication};
    NSURL *root = [support URLByAppendingPathComponent:@"dyyin" isDirectory:YES];
    NSURL *target = [root URLByAppendingPathComponent:component isDirectory:YES];
    if (![manager createDirectoryAtURL:root withIntermediateDirectories:YES attributes:protection error:error]) return nil;
    if (![manager createDirectoryAtURL:target withIntermediateDirectories:YES attributes:protection error:error]) return nil;
    [target setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    return target;
}
NSURL *DyyinArchiveDirectory(NSString *component) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return DyyinPrepareArchiveDirectory(support, component, nil);
}
NSString *DyyinArchiveMediaPath(NSString *path) {
    if (![path isKindOfClass:NSString.class] || !path.length) return nil;
    NSString *marker=@"/Library/Application Support/dyyin/Recall/Media/";
    NSRange range=[path rangeOfString:marker];
    if(range.location!=NSNotFound){NSString *relative=[path substringFromIndex:NSMaxRange(range)];
        for(NSString *part in [relative componentsSeparatedByString:@"/"])if(!part.length || [part isEqual:@".."] || [part isEqual:@"."])return nil;
        return [[DyyinArchiveDirectory(@"Recall") URLByAppendingPathComponent:[@"Media/" stringByAppendingString:relative]] path];
    }
    return path;
}
NSUserDefaults *DyyinCreatePreferences(void) {
    return [[NSUserDefaults alloc] initWithSuiteName:@"com.dyyin.douyin"];
}
