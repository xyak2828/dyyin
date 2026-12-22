// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_RECALL_REENTRY_H
#define DYYIN_RECALL_REENTRY_H
#include <stdbool.h>
typedef struct DyyinRecallFrame {
    const void *object;
    unsigned int operation;
    struct DyyinRecallFrame *previous;
} DyyinRecallFrame;
enum { DyyinRecallReadContent = 1, DyyinRecallReadFlag, DyyinRecallWriteContent,
       DyyinRecallWriteFlag, DyyinRecallWriteOriginal, DyyinRecallApply, DyyinRecallApplyV2, DyyinRecallWriteEdit };
static inline bool DyyinRecallFrameContains(const DyyinRecallFrame *frame, const void *object, unsigned int operation) {
    for (; frame; frame = frame->previous)
        if (frame->object == object && frame->operation == operation) return true;
    return false;
}
static inline bool DyyinRecallFrameIsMutating(const DyyinRecallFrame *frame, const void *object) {
    for (; frame; frame = frame->previous)
        if (frame->object == object && frame->operation >= DyyinRecallWriteContent) return true;
    return false;
}
#endif
