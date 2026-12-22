// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_LA_PANEL_POLICY_H
#define DYYIN_LA_PANEL_POLICY_H
#include <math.h>
#include <stdbool.h>
typedef struct { double width, height, opacity, radius, dim; bool draggable; } DyyinLAPanelStyle;
typedef struct { double x, y, width, height, scale; bool valid; } DyyinLAPanelGeometry;
static inline double DyyinLAPanelClamp(double v,double lo,double hi,double fallback) {
    return isfinite(v) ? fmin(hi,fmax(lo,v)) : fallback;
}
static inline DyyinLAPanelStyle DyyinLAPanelDefault(void) {
    return (DyyinLAPanelStyle){1,1,1,24,.28,true};
}
static inline DyyinLAPanelStyle DyyinLAPanelNormalize(DyyinLAPanelStyle s) {
    s.width=DyyinLAPanelClamp(s.width,.78,1.25,1);
    s.height=DyyinLAPanelClamp(s.height,.65,1.25,1);
    s.opacity=DyyinLAPanelClamp(s.opacity,.65,1,1);
    s.radius=DyyinLAPanelClamp(s.radius,0,36,24);
    s.dim=DyyinLAPanelClamp(s.dim,0,.6,.28); return s;
}

static inline DyyinLAPanelGeometry DyyinLAPanelLayout(double w,double h,DyyinLAPanelStyle s,double x,double y,bool accessible) {
    DyyinLAPanelGeometry g={0};
    if (!isfinite(w)||!isfinite(h)||w<80||h<80) return g;
    s=DyyinLAPanelNormalize(s);
    double baseW=fmin(400,fmax(1,w-64)),baseH=fmin(600,h*.74);
    double maxW=w-16,maxH=h-16;
    g.width=fmin(maxW,fmax(fmin(260,baseW),baseW*s.width));
    g.height=fmin(maxH,fmax(fmin(280,baseH),baseH*s.height));
    g.scale=accessible ? 1 : fmin(1,g.width/baseW);
    g.x=8+fmax(0,maxW-g.width)*DyyinLAPanelClamp(x,0,1,.5);
    g.y=8+fmax(0,maxH-g.height)*DyyinLAPanelClamp(y,0,1,.5);
    g.valid=true; return g;
}
static inline double DyyinLAPanelPosition(double origin,double available,double length) {
    double travel=available-16-length;
    return travel>0 ? DyyinLAPanelClamp((origin-8)/travel,0,1,.5) : .5;
}
#endif
