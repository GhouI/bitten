/* Legacy Darwin OSAtomic* routines backed by GCC/C11 atomic builtins. */
#include <stdbool.h>
#include <stdint.h>

#include "dx.h"

/* Unsigned fetch-and-add avoids signed-overflow UB while returning the new
 * two's-complement value expected by Darwin callers. */
static int32_t d_OSAtomicAdd32(int32_t amount, volatile int32_t *value) {
    return (int32_t)__atomic_add_fetch((volatile uint32_t *)value, (uint32_t)amount, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicAdd32);

static int32_t d_OSAtomicAdd32Barrier(int32_t amount, volatile int32_t *value) {
    return (int32_t)__atomic_add_fetch((volatile uint32_t *)value, (uint32_t)amount, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicAdd32Barrier);

static int64_t d_OSAtomicAdd64(int64_t amount, volatile int64_t *value) {
    return (int64_t)__atomic_add_fetch((volatile uint64_t *)value, (uint64_t)amount, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicAdd64);

static int64_t d_OSAtomicAdd64Barrier(int64_t amount, volatile int64_t *value) {
    return (int64_t)__atomic_add_fetch((volatile uint64_t *)value, (uint64_t)amount, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicAdd64Barrier);

static int32_t d_OSAtomicIncrement32(volatile int32_t *value) {
    return (int32_t)__atomic_add_fetch((volatile uint32_t *)value, 1u, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicIncrement32);

static int32_t d_OSAtomicIncrement32Barrier(volatile int32_t *value) {
    return (int32_t)__atomic_add_fetch((volatile uint32_t *)value, 1u, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicIncrement32Barrier);

static int32_t d_OSAtomicDecrement32(volatile int32_t *value) {
    return (int32_t)__atomic_sub_fetch((volatile uint32_t *)value, 1u, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicDecrement32);

static int32_t d_OSAtomicDecrement32Barrier(volatile int32_t *value) {
    return (int32_t)__atomic_sub_fetch((volatile uint32_t *)value, 1u, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicDecrement32Barrier);

static int64_t d_OSAtomicIncrement64(volatile int64_t *value) {
    return (int64_t)__atomic_add_fetch((volatile uint64_t *)value, 1ull, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicIncrement64);

static int64_t d_OSAtomicIncrement64Barrier(volatile int64_t *value) {
    return (int64_t)__atomic_add_fetch((volatile uint64_t *)value, 1ull, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicIncrement64Barrier);

static int64_t d_OSAtomicDecrement64(volatile int64_t *value) {
    return (int64_t)__atomic_sub_fetch((volatile uint64_t *)value, 1ull, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicDecrement64);

static int64_t d_OSAtomicDecrement64Barrier(volatile int64_t *value) {
    return (int64_t)__atomic_sub_fetch((volatile uint64_t *)value, 1ull, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicDecrement64Barrier);

static bool d_OSAtomicCompareAndSwap32(int32_t old_val, int32_t new_val, volatile int32_t *value) {
    int32_t expected = old_val;
    return __atomic_compare_exchange_n(value, &expected, new_val, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicCompareAndSwap32);
DX_EXPORT("_OSAtomicCompareAndSwapInt", d_OSAtomicCompareAndSwap32);

static bool d_OSAtomicCompareAndSwap32Barrier(int32_t old_val, int32_t new_val, volatile int32_t *value) {
    int32_t expected = old_val;
    return __atomic_compare_exchange_n(value, &expected, new_val, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicCompareAndSwap32Barrier);
DX_EXPORT("_OSAtomicCompareAndSwapIntBarrier", d_OSAtomicCompareAndSwap32Barrier);

static bool d_OSAtomicCompareAndSwap64(int64_t old_val, int64_t new_val, volatile int64_t *value) {
    int64_t expected = old_val;
    return __atomic_compare_exchange_n(value, &expected, new_val, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicCompareAndSwap64);
DX_EXPORT("_OSAtomicCompareAndSwapLong", d_OSAtomicCompareAndSwap64);

static bool d_OSAtomicCompareAndSwap64Barrier(int64_t old_val, int64_t new_val, volatile int64_t *value) {
    int64_t expected = old_val;
    return __atomic_compare_exchange_n(value, &expected, new_val, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicCompareAndSwap64Barrier);
DX_EXPORT("_OSAtomicCompareAndSwapLongBarrier", d_OSAtomicCompareAndSwap64Barrier);

static bool d_OSAtomicCompareAndSwapPtr(void *old_val, void *new_val, void *volatile *value) {
    void *expected = old_val;
    return __atomic_compare_exchange_n(value, &expected, new_val, false, __ATOMIC_RELAXED, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicCompareAndSwapPtr);

static bool d_OSAtomicCompareAndSwapPtrBarrier(void *old_val, void *new_val, void *volatile *value) {
    void *expected = old_val;
    return __atomic_compare_exchange_n(value, &expected, new_val, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicCompareAndSwapPtrBarrier);

static int32_t d_OSAtomicOr32(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_or_fetch(value, mask, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicOr32);

static int32_t d_OSAtomicOr32Barrier(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_or_fetch(value, mask, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicOr32Barrier);

static int32_t d_OSAtomicOr32Orig(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_fetch_or(value, mask, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicOr32Orig);

static int32_t d_OSAtomicOr32OrigBarrier(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_fetch_or(value, mask, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicOr32OrigBarrier);

static int32_t d_OSAtomicAnd32(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_and_fetch(value, mask, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicAnd32);

static int32_t d_OSAtomicAnd32Barrier(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_and_fetch(value, mask, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicAnd32Barrier);

static int32_t d_OSAtomicAnd32Orig(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_fetch_and(value, mask, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicAnd32Orig);

static int32_t d_OSAtomicAnd32OrigBarrier(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_fetch_and(value, mask, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicAnd32OrigBarrier);

static int32_t d_OSAtomicXor32(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_xor_fetch(value, mask, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicXor32);

static int32_t d_OSAtomicXor32Barrier(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_xor_fetch(value, mask, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicXor32Barrier);

static int32_t d_OSAtomicXor32Orig(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_fetch_xor(value, mask, __ATOMIC_RELAXED);
}
DX_FN(OSAtomicXor32Orig);

static int32_t d_OSAtomicXor32OrigBarrier(uint32_t mask, volatile uint32_t *value) {
    return (int32_t)__atomic_fetch_xor(value, mask, __ATOMIC_SEQ_CST);
}
DX_FN(OSAtomicXor32OrigBarrier);

static void d_OSMemoryBarrier(void) {
    __atomic_thread_fence(__ATOMIC_SEQ_CST);
}
DX_FN(OSMemoryBarrier);
