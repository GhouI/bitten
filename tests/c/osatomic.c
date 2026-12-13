/* Darwin OSAtomic* family (add, inc/dec, CAS, bitwise, memory barrier). */
#include "darwin.h"

typedef void *pthread_t;
int pthread_create(pthread_t *, void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);

int32_t OSAtomicAdd32(int32_t, volatile int32_t *);
int32_t OSAtomicAdd32Barrier(int32_t, volatile int32_t *);
int64_t OSAtomicAdd64(int64_t, volatile int64_t *);
int64_t OSAtomicAdd64Barrier(int64_t, volatile int64_t *);
int32_t OSAtomicIncrement32(volatile int32_t *);
int32_t OSAtomicIncrement32Barrier(volatile int32_t *);
int32_t OSAtomicDecrement32(volatile int32_t *);
int32_t OSAtomicDecrement32Barrier(volatile int32_t *);
int64_t OSAtomicIncrement64(volatile int64_t *);
int64_t OSAtomicIncrement64Barrier(volatile int64_t *);
int64_t OSAtomicDecrement64(volatile int64_t *);
int64_t OSAtomicDecrement64Barrier(volatile int64_t *);
_Bool OSAtomicCompareAndSwap32(int32_t, int32_t, volatile int32_t *);
_Bool OSAtomicCompareAndSwap32Barrier(int32_t, int32_t, volatile int32_t *);
_Bool OSAtomicCompareAndSwapInt(int, int, volatile int *);
_Bool OSAtomicCompareAndSwapIntBarrier(int, int, volatile int *);
_Bool OSAtomicCompareAndSwap64(int64_t, int64_t, volatile int64_t *);
_Bool OSAtomicCompareAndSwap64Barrier(int64_t, int64_t, volatile int64_t *);
_Bool OSAtomicCompareAndSwapLong(long, long, volatile long *);
_Bool OSAtomicCompareAndSwapLongBarrier(long, long, volatile long *);
_Bool OSAtomicCompareAndSwapPtr(void *, void *, void *volatile *);
_Bool OSAtomicCompareAndSwapPtrBarrier(void *, void *, void *volatile *);
int32_t OSAtomicOr32(uint32_t, volatile uint32_t *);
int32_t OSAtomicOr32Barrier(uint32_t, volatile uint32_t *);
int32_t OSAtomicOr32Orig(uint32_t, volatile uint32_t *);
int32_t OSAtomicAnd32(uint32_t, volatile uint32_t *);
int32_t OSAtomicAnd32OrigBarrier(uint32_t, volatile uint32_t *);
int32_t OSAtomicXor32(uint32_t, volatile uint32_t *);
int32_t OSAtomicXor32Orig(uint32_t, volatile uint32_t *);
void OSMemoryBarrier(void);

static volatile int32_t count32;
static volatile int64_t count64;

static void *worker(void *arg) {
    (void)arg;
    for (unsigned i = 0; i < 4000; i++) {
        OSAtomicAdd32Barrier(1, &count32);
        OSAtomicIncrement64Barrier(&count64);
    }
    return 0;
}

int main(void) {
    /* 32-bit add / inc / dec + wrap-around */
    CHECK(OSAtomicAdd32(4, &count32) == 4);
    CHECK(OSAtomicAdd32Barrier(-4, &count32) == 0);
    CHECK(OSAtomicIncrement32(&count32) == 1);
    CHECK(OSAtomicIncrement32Barrier(&count32) == 2);
    CHECK(OSAtomicDecrement32(&count32) == 1);
    CHECK(OSAtomicDecrement32Barrier(&count32) == 0);

    /* 64-bit add / inc / dec */
    CHECK(OSAtomicAdd64(10000000000LL, &count64) == 10000000000LL);
    CHECK(OSAtomicAdd64Barrier(-10000000000LL, &count64) == 0);
    CHECK(OSAtomicIncrement64(&count64) == 1);
    CHECK(OSAtomicDecrement64(&count64) == 0);
    CHECK(OSAtomicIncrement64Barrier(&count64) == 1);
    CHECK(OSAtomicDecrement64Barrier(&count64) == 0);

    /* Multi-threaded contention */
    pthread_t t[4];
    for (unsigned i = 0; i < 4; i++) CHECK(pthread_create(&t[i], 0, worker, 0) == 0);
    for (unsigned i = 0; i < 4; i++) CHECK(pthread_join(t[i], 0) == 0);
    CHECK(count32 == 16000 && OSAtomicAdd32Barrier(-16000, &count32) == 0);
    CHECK(count64 == 16000 && OSAtomicAdd64Barrier(-16000, &count64) == 0);

    /* Two's-complement wrap-around */
    CHECK(OSAtomicAdd32(2147483647, &count32) == 2147483647);
    CHECK(OSAtomicAdd32Barrier(1, &count32) == (-2147483647 - 1));

    /* Compare-and-swap 32 / Int / 64 / Long / Ptr */
    volatile int32_t v32 = 10;
    CHECK(!OSAtomicCompareAndSwap32(9, 20, &v32) && v32 == 10);
    CHECK(OSAtomicCompareAndSwap32(10, 20, &v32) && v32 == 20);
    CHECK(OSAtomicCompareAndSwap32Barrier(20, 30, &v32) && v32 == 30);
    volatile int vi = 1;
    CHECK(OSAtomicCompareAndSwapInt(1, 2, &vi) && vi == 2);
    CHECK(OSAtomicCompareAndSwapIntBarrier(2, 3, &vi) && vi == 3);

    volatile int64_t v64 = 100;
    CHECK(!OSAtomicCompareAndSwap64(99, 200, &v64) && v64 == 100);
    CHECK(OSAtomicCompareAndSwap64(100, 200, &v64) && v64 == 200);
    CHECK(OSAtomicCompareAndSwap64Barrier(200, 300, &v64) && v64 == 300);
    volatile long vl = 7;
    CHECK(OSAtomicCompareAndSwapLong(7, 8, &vl) && vl == 8);
    CHECK(OSAtomicCompareAndSwapLongBarrier(8, 9, &vl) && vl == 9);

    int a = 1, b = 2;
    void *volatile ptr = &a;
    CHECK(!OSAtomicCompareAndSwapPtr(&b, &b, &ptr) && ptr == &a);
    CHECK(OSAtomicCompareAndSwapPtr(&a, &b, &ptr) && ptr == &b);
    CHECK(OSAtomicCompareAndSwapPtrBarrier(&b, &a, &ptr) && ptr == &a);

    /* Bitwise 32-bit operations */
    volatile uint32_t bits = 0x05u;
    CHECK(OSAtomicOr32(0x12u, &bits) == 0x17 && bits == 0x17u);
    CHECK(OSAtomicOr32Orig(0x20u, &bits) == 0x17 && bits == 0x37u);
    CHECK(OSAtomicOr32Barrier(0x40u, &bits) == 0x77 && bits == 0x77u);
    CHECK(OSAtomicAnd32(0x3fu, &bits) == 0x37 && bits == 0x37u);
    CHECK(OSAtomicAnd32OrigBarrier(0x0fu, &bits) == 0x37 && bits == 0x07u);
    CHECK(OSAtomicXor32(0x03u, &bits) == 0x04 && bits == 0x04u);
    CHECK(OSAtomicXor32Orig(0x05u, &bits) == 0x04 && bits == 0x01u);

    OSMemoryBarrier();
    puts("osatomic ok");
    return 0;
}
