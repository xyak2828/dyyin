// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSNotificationName const DyyinCacheStatisticsChangedNotification;
FOUNDATION_EXPORT void DyyinInstallCacheCleanerHooks(void);
FOUNDATION_EXPORT void DyyinRunCacheMaintenance(void);
FOUNDATION_EXPORT NSDictionary *DyyinCachedCacheStatistics(void);
FOUNDATION_EXPORT void DyyinCacheStatistics(void (^completion)(NSDictionary *statistics));
FOUNDATION_EXPORT void DyyinRefreshCacheStatistics(void (^completion)(NSDictionary *statistics));
FOUNDATION_EXPORT void DyyinCleanHostCache(void (^completion)(NSDictionary *statistics));
FOUNDATION_EXPORT void DyyinCancelHostCacheCleanup(void);
FOUNDATION_EXPORT NSString *DyyinCacheFormatBytes(uint64_t bytes);
