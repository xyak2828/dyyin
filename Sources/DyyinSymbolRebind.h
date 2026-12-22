// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DyyinFishhook_h
#define DyyinFishhook_h

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

struct dyyin_rebinding {
    const char *name;
    void *replacement;
    void **replaced;
};

struct dyyin_rebinding_status {
    uint64_t symbol_matches;
    uint64_t successful_writes;
    uint64_t protection_failures;
};

int dyyin_rebind_symbols(struct dyyin_rebinding rebindings[], size_t count);

/// 返回当前已加载镜像及后续镜像中的实际匹配/写入计数。
int dyyin_rebinding_status_for_name(const char *name, struct dyyin_rebinding_status *status);

#ifdef __cplusplus
}
#endif

#endif
