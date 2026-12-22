// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DyyinRadarPolicy_h
#define DyyinRadarPolicy_h
#include <stdbool.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
bool DyyinRadarNoticeReady(double now, double shownAt);
double DyyinRadarInterval(double value);
double DyyinRadarRetryInterval(double interval, unsigned failures);
bool DyyinRadarDue(double now, double lastAttempt, double interval, unsigned failures);
size_t DyyinRadarNewItems(const char *const *current, size_t count,
                  const char *const *previous, size_t previousCount,
                  const char *const *seen, size_t seenCount,
                  bool baselineValid, bool previousComplete,
                  bool *selected, bool *gap);
#ifdef __cplusplus
}
#endif
#endif
