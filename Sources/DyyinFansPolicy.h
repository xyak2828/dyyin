// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DyyinFans_POLICY_H
#define DyyinFans_POLICY_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

bool DyyinFansParseUnsigned(const char *text, size_t length, uint64_t maximum, uint64_t *value);
bool DyyinFansASCIIHandle(const char *text, size_t length);
bool DyyinFansASCIIUID(const char *text, size_t length);
bool DyyinFansASCIISECUid(const char *text, size_t length);
int DyyinFansProfileButtonWidth(double freeWidth);
bool DyyinFansCallbackCurrent(uint64_t expectedGeneration, uint64_t generation, uint64_t expectedOperation, uint64_t operation, bool pending);
#endif
