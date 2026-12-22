// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DyyinShareCardLayout_h
#define DyyinShareCardLayout_h
#include <math.h>
#include <stdbool.h>

static inline double DyyinShareCardClamp(double value,double low,double high,double fallback) {
    return fmin(high,fmax(low,isfinite(value) ? value : fallback));
}

static inline double DyyinShareCardScale(double width,double height) {
    width=DyyinShareCardClamp(width,.72,.94,.90);
    height=DyyinShareCardClamp(height,.65,.95,.84);
    return DyyinShareCardClamp(sqrt((width/.90)*(height/.84)),.84,1.18,1);
}
static inline double DyyinShareCardHeight(double content,double chrome,double available,double fraction) {
    available=isfinite(available) && available>0 ? available : 1;
    content=isfinite(content) ? fmax(0,content) : 0;
    chrome=isfinite(chrome) ? fmax(0,chrome) : 0;
    double limit=available*DyyinShareCardClamp(fraction,.65,.95,.84);
    return fmin(limit,fmax(180,ceil(content)+chrome));
}

static inline bool DyyinShareCardPairsChips(bool statistic, bool nextStatistic) {
    return statistic && nextStatistic;
}
static inline bool DyyinShareCardStacksDownload(double width,double buttonWidth,double scale,bool accessibility) {
    return accessibility || width < buttonWidth+110*scale;
}
#endif
