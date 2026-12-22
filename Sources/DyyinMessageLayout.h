// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_MESSAGE_LAYOUT_H
#define DYYIN_MESSAGE_LAYOUT_H
#include <math.h>
#include <stddef.h>

typedef struct { double x, y, width, height; } DyyinLayoutRect;
typedef enum { DyyinLayoutRight, DyyinLayoutAbove, DyyinLayoutBelow, DyyinLayoutLeft } DyyinLayoutPosition;
typedef struct { double width, height; int visible; DyyinLayoutPosition position; } DyyinLayoutItem;
typedef struct { DyyinLayoutRect time, recall; int timeVisible, recallVisible; DyyinLayoutPosition timePosition, recallPosition; } DyyinMessageLayoutResult;
static inline double DyyinLayoutMax(double a, double b) { return a > b ? a : b; }
static inline double DyyinLayoutMin(double a, double b) { return a < b ? a : b; }
static inline int DyyinLayoutIntersects(DyyinLayoutRect a, DyyinLayoutRect b) {
    return a.width > 0 && a.height > 0 && b.width > 0 && b.height > 0 &&
        a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
}
static inline int DyyinLayoutFits(DyyinLayoutRect r, DyyinLayoutRect bounds, const DyyinLayoutRect *obstacles, size_t count) {
    if (!isfinite(r.x + r.y + r.width + r.height + bounds.x + bounds.y + bounds.width + bounds.height) || bounds.width <= 0 || bounds.height <= 0 || r.width <= 0 || r.height <= 0 ||
        r.x < bounds.x + 4 || r.y < bounds.y + 2 ||
        r.x + r.width > bounds.x + bounds.width - 4 || r.y + r.height > bounds.y + bounds.height - 2) return 0;
    for (size_t i = 0; i < count; i++) if (DyyinLayoutIntersects(r, obstacles[i])) return 0;
    return 1;
}
static inline DyyinLayoutRect DyyinLayoutCandidate(DyyinLayoutRect bubble, double width, double height, DyyinLayoutPosition position, int outgoing) {
    const double gap = 5;
    DyyinLayoutRect r = {bubble.x, bubble.y, width, height};
    if (position == DyyinLayoutRight) { r.x = bubble.x + bubble.width + gap; r.y = bubble.y + (bubble.height - height) / 2; }
    else { r.x = outgoing ? bubble.x + bubble.width - width : bubble.x; r.y = position == DyyinLayoutAbove ? bubble.y - height - 3 : bubble.y + bubble.height + 3; }
    return r;
}
static inline int DyyinLayoutRightColumn(DyyinLayoutRect bounds, DyyinLayoutRect candidate,
    const DyyinLayoutRect *obstacles, size_t count, DyyinLayoutRect *result) {
    double minY = bounds.y + 2, maxY = bounds.y + bounds.height - candidate.height - 2;
    if (maxY < minY) return 0;
    candidate.y = DyyinLayoutMax(minY, DyyinLayoutMin(maxY, candidate.y));
    if (DyyinLayoutFits(candidate, bounds, obstacles, count)) { *result = candidate; return 1; }
    double nearest = INFINITY;
    // 整列绕开已有 label 移动；其 x 永不越过气泡。
    for (size_t i = 0; i < count; i++) {
        if (candidate.x >= obstacles[i].x + obstacles[i].width || candidate.x + candidate.width <= obstacles[i].x) continue;
        double edges[2] = {obstacles[i].y - candidate.height - 2, obstacles[i].y + obstacles[i].height + 2};
        for (size_t edge = 0; edge < 2; edge++) {
            DyyinLayoutRect shifted = candidate; shifted.y = edges[edge];
            double distance = fabs(shifted.y - candidate.y);
            if (distance < nearest && DyyinLayoutFits(shifted, bounds, obstacles, count)) { *result = shifted; nearest = distance; }
        }
    }
    return isfinite(nearest);
}
static inline int DyyinLayoutRightPlace(DyyinLayoutRect bounds, DyyinLayoutRect candidate,
    const DyyinLayoutRect *obstacles, size_t count, DyyinLayoutRect *result) {
    if (DyyinLayoutRightColumn(bounds, candidate, obstacles, count, result)) return 1;
    // 最近的一列可能已被另一插件占用。让我们的两个 label 保持
    // 在一起，并在其右侧尝试一小组有限的列。
    double columns[8]; size_t columnsCount = 0;
    for (size_t i = 0; i < count; i++) {
        double x = obstacles[i].x + obstacles[i].width + 3;
        if (!isfinite(x) || x <= candidate.x || x + candidate.width > bounds.x + bounds.width - 4) continue;
        size_t position = 0;
        while (position < columnsCount && columns[position] < x) position++;
        if (position < columnsCount && columns[position] == x) continue;
        if (position >= 8) continue;
        if (columnsCount < 8) columnsCount++;
        for (size_t j = columnsCount - 1; j > position; j--) columns[j] = columns[j - 1];
        columns[position] = x;
    }
    for (size_t i = 0; i < columnsCount; i++) {
        DyyinLayoutRect shifted = candidate; shifted.x = columns[i];
        if (DyyinLayoutRightColumn(bounds, shifted, obstacles, count, result)) return 1;
    }
    return 0;
}
static inline DyyinLayoutRect DyyinMirrorColumn(DyyinLayoutRect r, DyyinLayoutRect bounds) {
    r.x=bounds.x+bounds.width-(r.x-bounds.x)-r.width; return r;
}
static inline int DyyinLayoutLeftPlace(DyyinLayoutRect bounds, DyyinLayoutRect bubble, DyyinLayoutItem item,
    const DyyinLayoutRect *obstacles, size_t count, DyyinLayoutRect *result) {
    DyyinLayoutRect mirrored[132], placed;
    if (count>132 || (count && !obstacles)) return 0;
    for (size_t i=0;i<count;i++) mirrored[i]=DyyinMirrorColumn(obstacles[i],bounds);
    DyyinLayoutRect r=DyyinLayoutCandidate(DyyinMirrorColumn(bubble,bounds),item.width,item.height,DyyinLayoutRight,0);
    if (!DyyinLayoutRightPlace(bounds,r,mirrored,count,&placed)) return 0;
    *result=DyyinMirrorColumn(placed,bounds); return 1;
}
static inline int DyyinLayoutPlace(DyyinLayoutRect bounds, DyyinLayoutRect bubble, DyyinLayoutItem item, int outgoing,
    const DyyinLayoutRect *obstacles, size_t count, DyyinLayoutRect *result, DyyinLayoutPosition *resolved) {
    if (!isfinite(item.width + item.height) || item.width <= 0 || item.height <= 0) return 0;
    if (item.position==DyyinLayoutLeft && DyyinLayoutLeftPlace(bounds,bubble,item,obstacles,count,result)) { *resolved=DyyinLayoutLeft; return 1; }
    DyyinLayoutPosition order[3] = {DyyinLayoutRight, DyyinLayoutBelow, DyyinLayoutAbove};
    if (item.position == DyyinLayoutBelow || item.position == DyyinLayoutAbove) order[0] = item.position;
    if (item.position == DyyinLayoutBelow) { order[1] = DyyinLayoutRight; order[2] = DyyinLayoutAbove; }
    if (item.position == DyyinLayoutAbove) { order[1] = DyyinLayoutBelow; order[2] = DyyinLayoutRight; }
    for (size_t p = 0; p < 3; p++) {
        DyyinLayoutRect r = DyyinLayoutCandidate(bubble, item.width, item.height, order[p], outgoing);
        if (order[p] == DyyinLayoutRight) {
            if (DyyinLayoutRightPlace(bounds, r, obstacles, count, result)) { *resolved = DyyinLayoutRight; return 1; }
            continue;
        }
        if (DyyinLayoutFits(r, bounds, obstacles, count)) { *result = r; *resolved = order[p]; return 1; }
    }
    return 0;
}
static inline DyyinMessageLayoutResult DyyinComputeMessageLayout(DyyinLayoutRect bounds, DyyinLayoutRect bubble,
    DyyinLayoutItem time, DyyinLayoutItem recall, int outgoing, const DyyinLayoutRect *obstacles, size_t count) {
    DyyinMessageLayoutResult result = {0};
    if (count > 128 || (count && !obstacles) || bubble.width <= 0 || bubble.height <= 0 || !isfinite(bubble.x + bubble.y + bubble.width + bubble.height)) return result;
    DyyinLayoutRect occupied[131];
    size_t used = 0;
    for (size_t i = 0; i < count; i++) occupied[used++] = obstacles[i];
    occupied[used++] = bubble;
    if (time.visible && recall.visible && time.position == recall.position) {
        DyyinLayoutItem group = {DyyinLayoutMax(time.width, recall.width), time.height + recall.height + 2, 1, time.position};
        DyyinLayoutRect placed;
        DyyinLayoutPosition position;
        if (DyyinLayoutPlace(bounds, bubble, group, outgoing, occupied, used, &placed, &position)) {
            result.time = (DyyinLayoutRect){placed.x, placed.y, time.width, time.height};
            result.recall = (DyyinLayoutRect){placed.x, placed.y + time.height + 2, recall.width, recall.height};
            result.timeVisible = result.recallVisible = 1;
            result.timePosition = result.recallPosition = position;
        }
        // 绝不把共享列拆成互不相关的单个 label。
        return result;
    }
    if (time.visible) {
        result.timeVisible = DyyinLayoutPlace(bounds, bubble, time, outgoing, occupied, used, &result.time, &result.timePosition);
        if (result.timeVisible) occupied[used++] = result.time;
    }
    if (recall.visible) result.recallVisible = DyyinLayoutPlace(bounds, bubble, recall, outgoing, occupied, used, &result.recall, &result.recallPosition);
    return result;
}
// 兜底：把状态放进消息的绘制区域内，绝不放到行外。
static inline DyyinLayoutRect DyyinStatusFallbackRect(DyyinLayoutRect bounds, DyyinLayoutRect bubble, double width, double height) {
    DyyinLayoutRect empty = {0};
    if (!isfinite(bounds.x + bounds.y + bounds.width + bounds.height + bubble.x + bubble.y + bubble.width + width + height) || bounds.width < 24 || bounds.height < 16 || width <= 0 || height <= 0) return empty;
    width = DyyinLayoutMin(width, bounds.width - 8); height = DyyinLayoutMin(height, bounds.height - 4);
    return (DyyinLayoutRect){DyyinLayoutMax(bounds.x + 4, DyyinLayoutMin(bubble.x + bubble.width - width, bounds.x + bounds.width - width - 4)),
        DyyinLayoutMax(bounds.y + 2, DyyinLayoutMin(bubble.y + 2, bounds.y + bounds.height - height - 2)), width, height};
}
// 三个各自配置的装饰项；状态标记优先于时间标签。
typedef struct { DyyinLayoutRect frames[3]; int visible[3]; DyyinLayoutPosition positions[3]; int statusFallback; } DyyinDecorationLayoutResult;
static inline DyyinDecorationLayoutResult DyyinPlaceDecorations(DyyinLayoutRect bounds, DyyinLayoutRect bubble,
    const DyyinLayoutItem items[3], int outgoing, const DyyinLayoutRect *obstacles, size_t count) {
    DyyinDecorationLayoutResult result = {0};
    if (count > 128 || (count && !obstacles) || !isfinite(bubble.x + bubble.y + bubble.width + bubble.height) || bubble.width <= 0 || bubble.height <= 0) return result;
    DyyinLayoutRect occupied[132]; size_t used = 0;
    for (size_t i = 0; i < count; i++) occupied[used++] = obstacles[i];
    occupied[used++] = bubble;
    int processed[3] = {0}, order[3] = {1, 2, 0};
    for (int priority = 0; priority < 3; priority++) {
        int first = order[priority]; if (processed[first] || !items[first].visible) continue;
        DyyinLayoutItem group = {0, 0, 1, items[first].position}; int members[3], total = 0;
        for (int i = 0; i < 3; i++) if (!processed[i] && items[i].visible && items[i].position == group.position) {
            processed[i] = 1; members[total++] = i;
            group.width = DyyinLayoutMax(group.width, items[i].width); group.height += items[i].height + (total > 1 ? 2 : 0);
        }
        DyyinLayoutRect frame; DyyinLayoutPosition position;
        if (!DyyinLayoutPlace(bounds, bubble, group, outgoing, occupied, used, &frame, &position)) continue;
        double y = frame.y;
        for (int n = 0; n < total; n++) {
            int i = members[n]; result.frames[i] = (DyyinLayoutRect){frame.x, y, items[i].width, items[i].height};
            result.visible[i] = 1; result.positions[i] = position; y += items[i].height + 2;
        }
        occupied[used++] = frame;
    }
    return result;
}
static inline DyyinDecorationLayoutResult DyyinComputeDecorationLayout(DyyinLayoutRect bounds, DyyinLayoutRect bubble,
    DyyinLayoutItem time, DyyinLayoutItem recall, DyyinLayoutItem edit, int outgoing, const DyyinLayoutRect *obstacles, size_t count) {
    DyyinLayoutItem items[3] = {time, recall, edit};
    DyyinDecorationLayoutResult result = {0};
    if (count > 128 || (count && !obstacles)) return result;
    result = DyyinPlaceDecorations(bounds, bubble, items, outgoing, obstacles, count);
    if ((recall.visible && !result.visible[1]) || (edit.visible && !result.visible[2])) {
        items[0].visible = 0;
        result = DyyinPlaceDecorations(bounds, bubble, items, outgoing, obstacles, count);
    }
    if ((recall.visible && !result.visible[1]) || (edit.visible && !result.visible[2])) {
        // 空间耗尽时，仍让两个安全标记在短行内可读。
        int both = recall.visible && edit.visible;
        int horizontal = both && recall.height + edit.height + 2 > bounds.height - 4;
        double width = both ? (horizontal ? recall.width + edit.width + 4 : DyyinLayoutMax(recall.width, edit.width)) : (recall.visible ? recall.width : edit.width);
        double height = both ? (horizontal ? DyyinLayoutMax(recall.height, edit.height) : recall.height + edit.height + 2) : (recall.visible ? recall.height : edit.height);
        DyyinLayoutRect frame = DyyinStatusFallbackRect(bounds, bubble, width, height);
        result.visible[0] = result.visible[1] = result.visible[2] = 0;
        result.statusFallback = 1;
        if (frame.width <= 0 || frame.height <= 0) return result;
        if (!both) { int i = recall.visible ? 1 : 2; result.frames[i] = frame; result.visible[i] = 1; }
        else if (horizontal) {
            double firstWidth = DyyinLayoutMin(recall.width, (frame.width - 4) * .5);
            result.frames[1] = (DyyinLayoutRect){frame.x, frame.y, firstWidth, frame.height};
            result.frames[2] = (DyyinLayoutRect){frame.x + firstWidth + 4, frame.y, frame.width - firstWidth - 4, frame.height};
            result.visible[1] = result.visible[2] = 1;
        } else {
            result.frames[1] = (DyyinLayoutRect){frame.x, frame.y, frame.width, recall.height};
            result.frames[2] = (DyyinLayoutRect){frame.x, frame.y + recall.height + 2, frame.width, edit.height};
            result.visible[1] = result.visible[2] = 1;
        }
    }
    return result;
}

static inline DyyinDecorationLayoutResult DyyinChatLayout(DyyinLayoutRect bounds, DyyinLayoutRect bubble,
    DyyinLayoutRect primary, DyyinLayoutItem time, DyyinLayoutItem recall, DyyinLayoutItem edit,
    int outgoing, const DyyinLayoutRect *obstacles, size_t count) {
    int side=outgoing ? DyyinLayoutLeft : DyyinLayoutRight;
    if (outgoing && time.position==DyyinLayoutRight) time.position=DyyinLayoutLeft;
    int sameAnchor=bubble.x==primary.x && bubble.y==primary.y && bubble.width==primary.width && bubble.height==primary.height;
    DyyinLayoutItem hidden={0};
    DyyinDecorationLayoutResult r=DyyinComputeDecorationLayout(bounds,bubble,sameAnchor ? time : hidden,recall,edit,outgoing,obstacles,count);
    if (r.visible[0] || !time.visible || count>128 || (count && !obstacles) || bounds.width<24 || bounds.height<12 ||
        !isfinite(bounds.x+bounds.y+bounds.width+bounds.height+primary.x+primary.y+primary.width+primary.height+time.width+time.height) ||
        primary.width<=0 || primary.height<=0 || time.width<=0 || time.height<=0) return r;
    DyyinLayoutRect occupied[132],status[2]; size_t n=0,k=0;
    for (size_t i=0;i<count;i++) occupied[n++]=obstacles[i];
    for (int i=1;i<=2;i++) if (r.visible[i]) { status[k++]=r.frames[i]; occupied[n++]=r.frames[i]; }
    occupied[n++]=primary;
    time.width=fmin(time.width,bounds.width-8); time.height=fmin(time.height,bounds.height-4);
    DyyinLayoutPosition resolved; DyyinLayoutRect frame;
    if (DyyinLayoutPlace(bounds,primary,time,outgoing,occupied,n,&frame,&resolved)) {
        r.frames[0]=frame; r.visible[0]=1; r.positions[0]=resolved; return r;
    }

    double space=outgoing ? primary.x-bounds.x-9 : bounds.x+bounds.width-primary.x-primary.width-9;
    if (space<time.width && space>=fmax(40,time.width*.72)) {
        DyyinLayoutItem small=time; small.width=space; small.position=side;
        if (DyyinLayoutPlace(bounds,primary,small,outgoing,occupied,n,&frame,&resolved)) {
            r.frames[0]=frame; r.visible[0]=1; r.positions[0]=resolved; return r;
        }
    }

    double xs[]={bounds.x+4,bounds.x+bounds.width-time.width-4};
    double ys[]={fmax(bounds.y+2,fmin(bounds.y+bounds.height-time.height-2,primary.y+(primary.height-time.height)/2)),bounds.y+bounds.height-time.height-2,bounds.y+2};
    for (int pass=0;pass<2;pass++) for (int y=0;y<3;y++) for (int j=0;j<2;j++) {
        frame=(DyyinLayoutRect){xs[outgoing ? j : 1-j],ys[y],time.width,time.height};
        if (DyyinLayoutFits(frame,bounds,pass ? status : occupied,pass ? k : n)) {
            r.frames[0]=frame; r.visible[0]=1; r.positions[0]=side; return r;
        }
    }

    if (k && bounds.width >= 80 && bounds.height >= 16) {
        double clockWidth = fmin(time.width, floor((bounds.width - 12) * .48));
        double reserved = clockWidth + 4;
        DyyinLayoutRect rest = bounds;
        rest.width -= reserved;
        if (outgoing) rest.x += reserved;
        frame = (DyyinLayoutRect){outgoing ? bounds.x + 4 : bounds.x + bounds.width - clockWidth - 4,
                                  ys[0], clockWidth, time.height};
        DyyinDecorationLayoutResult packed = DyyinComputeDecorationLayout(rest, bubble, hidden, recall, edit, outgoing, obstacles, count);
        if ((!recall.visible || (packed.visible[1] && DyyinLayoutFits(packed.frames[1], rest, NULL, 0))) &&
            (!edit.visible || (packed.visible[2] && DyyinLayoutFits(packed.frames[2], rest, NULL, 0)))) {
            packed.visible[0] = 1;
            packed.positions[0] = side;
            packed.frames[0] = frame;
            return packed;
        }
    }
    return r;
}

static inline int DyyinClockLane(DyyinLayoutRect bounds, DyyinLayoutRect content, DyyinLayoutRect primary,
    DyyinLayoutItem clock, int above, int outgoing, DyyinLayoutRect *frame) {
    if (!frame || !clock.visible || !isfinite(bounds.x+bounds.y+bounds.width+bounds.height+
        content.x+content.y+content.width+content.height+primary.x+primary.y+primary.width+primary.height+clock.width+clock.height) ||
        bounds.width<12 || bounds.height<=0 || content.width<=0 || content.height<=0 ||
        primary.width<=0 || primary.height<=0 || clock.width<=0 || clock.height<=0) return 0;
    double top=above ? bounds.y : content.y+content.height;
    double bottom=above ? content.y : bounds.y+bounds.height;
    if (bottom-top<clock.height+4 || top<bounds.y || bottom>bounds.y+bounds.height) return 0;
    double width=fmin(clock.width,bounds.width-8);
    double x=outgoing ? primary.x+primary.width-width : primary.x;
    DyyinLayoutRect candidate={fmax(bounds.x+4,fmin(x,bounds.x+bounds.width-width-4)),top+(bottom-top-clock.height)/2,width,clock.height};
    if (!DyyinLayoutFits(candidate,bounds,NULL,0) || DyyinLayoutIntersects(candidate,content)) return 0;
    *frame=candidate;
    return 1;
}
#endif
