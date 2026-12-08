#ifndef BITTEN_OSATOMIC_H
#define BITTEN_OSATOMIC_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
int32_t OSAtomicAdd32(int32_t amount, volatile int32_t *value);
int32_t OSAtomicAdd32Barrier(int32_t amount, volatile int32_t *value);
#ifdef __cplusplus
}
#endif
#endif
