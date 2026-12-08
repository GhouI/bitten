/* Legacy Darwin 32-bit atomic additions. Both APIs return the new value. */
#include <stdint.h>
#include "dx.h"

static int32_t d_OSAtomicAdd32(int32_t amount, volatile int32_t *value) {
    return __atomic_add_fetch(value, amount, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicAdd32);

static int32_t d_OSAtomicAdd32Barrier(int32_t amount, volatile int32_t *value) {
    return __atomic_add_fetch(value, amount, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicAdd32Barrier);
