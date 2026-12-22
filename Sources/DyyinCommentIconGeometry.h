// 项目许可见 LICENSE，第三方声明见 NOTICE。
#pragma once
#include <math.h>
typedef struct { double x,y,width,height; } DyyinCropRect;
static inline DyyinCropRect DyyinCropExportRect(double x,double y,double width,double height,double offsetX,double offsetY,double side) {
 if(!isfinite(side) || side<=0)return (DyyinCropRect){0};double scale=256.0/side;
 return (DyyinCropRect){(x-offsetX)*scale,(y-offsetY)*scale,width*scale,height*scale};
}
