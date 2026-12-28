/* swift_once and exclusivity checks. */
#define _GNU_SOURCE
#include <pthread.h>
#include <string.h>

#include "heap.h"

/* ---- swift_once ---------------------------------------------------------------------------
 * The predicate is one word. Compiled code tests it inline against ~0
 * ("cmpq $-1, token; jne slow") before calling here, as with dispatch_once
 * on Darwin, so ~0 must mean done. 0 is the initial state, 1 is "running". */
static pthread_mutex_t once_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t once_cond = PTHREAD_COND_INITIALIZER;
#define ONCE_DONE (~(uintptr_t)0)
#define ONCE_RUNNING ((uintptr_t)1)

void d_swift_once(uintptr_t *predicate, void (*fn)(void *), void *ctx) {
    if (__atomic_load_n(predicate, __ATOMIC_ACQUIRE) == ONCE_DONE) return;
    pthread_mutex_lock(&once_lock);
    while (*predicate == ONCE_RUNNING) pthread_cond_wait(&once_cond, &once_lock);
    if (*predicate == ONCE_DONE) {
        pthread_mutex_unlock(&once_lock);
        return;
    }
    *predicate = ONCE_RUNNING;
    pthread_mutex_unlock(&once_lock);
    fn(ctx);
    pthread_mutex_lock(&once_lock);
    __atomic_store_n(predicate, ONCE_DONE, __ATOMIC_RELEASE);
    pthread_cond_broadcast(&once_cond);
    pthread_mutex_unlock(&once_lock);
}
DX_FN(swift_once);

/* ---- exclusivity ----------------------------------------------------------------------------
 * swift_beginAccess/swift_endAccess let the runtime catch overlapping
 * accesses to the same variable, a diagnostic for programs that are already
 * wrong. They are accepted without tracking: a correct program behaves the
 * same, an incorrect one is not stopped. The buffer the compiler passes is
 * scratch space owned by the runtime; it is cleared so endAccess has nothing
 * stale to look at. */
static void d_swift_beginAccess(void *pointer, sw_value_buffer *buffer, uintptr_t flags, void *pc) {
    if (buffer) memset(buffer, 0, sizeof *buffer);
}
DX_FN(swift_beginAccess);
static void d_swift_endAccess(sw_value_buffer *buffer) {}
DX_FN(swift_endAccess);
