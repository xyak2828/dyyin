// 项目许可见 LICENSE，第三方声明见 NOTICE。
#pragma once
#import <Foundation/Foundation.h>
#include <math.h>

typedef enum {
    DyyinTaskImmediate, DyyinTaskRemaining, DyyinTaskAfterEntry
} DyyinTaskTimingMode;
typedef struct {
    DyyinTaskTimingMode mode;
    double seconds;
} DyyinTaskTiming;

static inline BOOL DyyinTaskSecondsValid(double seconds) {
    return isfinite(seconds) && seconds>=1 && seconds<=86400 && floor(seconds)==seconds;
}
static inline BOOL DyyinTaskSecondsTextValid(NSString *text) {
    return text.length && text.length<=5 &&
        [text rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location==NSNotFound &&
        DyyinTaskSecondsValid(text.doubleValue);
}
static inline DyyinTaskTiming DyyinMakeTiming(NSString *name,double remaining,double afterEntry) {
    if ([name isEqual:@"remaining"]) return (DyyinTaskTiming){DyyinTaskRemaining,DyyinTaskSecondsValid(remaining) ? remaining : 30};
    if ([name isEqual:@"entry"]) return (DyyinTaskTiming){DyyinTaskAfterEntry,DyyinTaskSecondsValid(afterEntry) ? afterEntry : 10};
    return (DyyinTaskTiming){DyyinTaskImmediate,0};
}

#define DyyinTimingFor(prefix) DyyinMakeTiming(DyyinString(prefix @".timing"), DyyinNumber(prefix @".remainingSeconds"), DyyinNumber(prefix @".entrySeconds"))

static inline double DyyinTaskWait(DyyinTaskTiming timing,double remaining,double elapsed) {
    if (timing.mode==DyyinTaskImmediate) return 0;
    double clock=timing.mode==DyyinTaskAfterEntry ? elapsed : remaining;
    if (!isfinite(clock) || clock<0) return INFINITY;
    return fmax(0,timing.mode==DyyinTaskAfterEntry ? timing.seconds-clock : clock-timing.seconds);
}
