/* VLC's TagLib plug-in uses the barrier form to update reference counts. */
#include "darwin.h"
typedef void *pthread_t;
int pthread_create(pthread_t *, void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
int32_t OSAtomicAdd32(int32_t, volatile int32_t *);
int32_t OSAtomicAdd32Barrier(int32_t, volatile int32_t *);

static volatile int32_t count;
static void *worker(void *arg) {
    for (unsigned i = 0; i < 4000; i++) OSAtomicAdd32Barrier(1, &count);
    return 0;
}

int main(void) {
    CHECK(OSAtomicAdd32(4, &count) == 4);
    CHECK(OSAtomicAdd32Barrier(-4, &count) == 0);
    pthread_t t[4];
    for (unsigned i = 0; i < 4; i++) CHECK(pthread_create(&t[i], 0, worker, 0) == 0);
    for (unsigned i = 0; i < 4; i++) CHECK(pthread_join(t[i], 0) == 0);
    CHECK(count == 16000 && OSAtomicAdd32Barrier(-16000, &count) == 0);
    CHECK(OSAtomicAdd32(2147483647, &count) == 2147483647);
    CHECK(OSAtomicAdd32Barrier(1, &count) == (-2147483647 - 1));
    return 0;
}
