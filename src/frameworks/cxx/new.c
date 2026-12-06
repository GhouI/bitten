/* The C++ runtime's allocation entry points (libc++abi's operator new and
 * delete, in their Itanium-mangled Darwin names): plain, array, sized,
 * nothrow and aligned forms over malloc. There are no C++ exceptions
 * here, so an allocation that fails aborts with a message where libc++
 * would throw std::bad_alloc. */
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"

static void *must(void *p, size_t n) {
    if (!p && n) {
        fprintf(stderr, "bitten: operator new(%zu) failed (std::bad_alloc)\n", n);
        abort();
    }
    return p;
}
static void *aligned(size_t n, size_t align) {
    if (align < sizeof(void *)) align = sizeof(void *);
    void *p = NULL;
    if (posix_memalign(&p, align, n ? n : 1)) p = NULL;
    return p;
}

static void *d_new(size_t n) { return must(malloc(n ? n : 1), n); }
static void *d_new_nothrow(size_t n, const void *tag) { return malloc(n ? n : 1); }
static void *d_new_aligned(size_t n, size_t align) { return must(aligned(n, align), n); }
static void *d_new_aligned_nothrow(size_t n, size_t align, const void *tag) { return aligned(n, align); }
static void d_delete(void *p) { free(p); }
static void d_delete_sized(void *p, size_t n) { free(p); }
static void d_delete_aligned(void *p, size_t align) { free(p); }
static void d_delete_sized_aligned(void *p, size_t n, size_t align) { free(p); }
static void d_delete_nothrow(void *p, const void *tag) { free(p); }

/* operator new / new[] (unsigned long), nothrow, align_val_t */
DX_EXPORT("__Znwm", d_new);
DX_EXPORT("__Znam", d_new);
DX_EXPORT("__ZnwmRKSt9nothrow_t", d_new_nothrow);
DX_EXPORT("__ZnamRKSt9nothrow_t", d_new_nothrow);
DX_EXPORT("__ZnwmSt11align_val_t", d_new_aligned);
DX_EXPORT("__ZnamSt11align_val_t", d_new_aligned);
DX_EXPORT("__ZnwmSt11align_val_tRKSt9nothrow_t", d_new_aligned_nothrow);
DX_EXPORT("__ZnamSt11align_val_tRKSt9nothrow_t", d_new_aligned_nothrow);
/* operator delete / delete[]: plain, sized, aligned, nothrow */
DX_EXPORT("__ZdlPv", d_delete);
DX_EXPORT("__ZdaPv", d_delete);
DX_EXPORT("__ZdlPvm", d_delete_sized);
DX_EXPORT("__ZdaPvm", d_delete_sized);
DX_EXPORT("__ZdlPvSt11align_val_t", d_delete_aligned);
DX_EXPORT("__ZdaPvSt11align_val_t", d_delete_aligned);
DX_EXPORT("__ZdlPvmSt11align_val_t", d_delete_sized_aligned);
DX_EXPORT("__ZdaPvmSt11align_val_t", d_delete_sized_aligned);
DX_EXPORT("__ZdlPvRKSt9nothrow_t", d_delete_nothrow);
DX_EXPORT("__ZdaPvRKSt9nothrow_t", d_delete_nothrow);

/* Itanium C++ ABI thread-safe function-local static initialization guards. */
static pthread_mutex_t cxa_guard_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cxa_guard_cond = PTHREAD_COND_INITIALIZER;

static int d___cxa_guard_acquire(uint64_t *guard) {
    uint8_t *b = (uint8_t *)guard;
    if (__atomic_load_n(&b[0], __ATOMIC_ACQUIRE)) return 0;
    pthread_mutex_lock(&cxa_guard_mutex);
    while (b[1]) pthread_cond_wait(&cxa_guard_cond, &cxa_guard_mutex);
    if (b[0]) {
        pthread_mutex_unlock(&cxa_guard_mutex);
        return 0;
    }
    b[1] = 1;
    pthread_mutex_unlock(&cxa_guard_mutex);
    return 1;
}
DX_EXPORT("___cxa_guard_acquire", d___cxa_guard_acquire);

static void d___cxa_guard_release(uint64_t *guard) {
    uint8_t *b = (uint8_t *)guard;
    pthread_mutex_lock(&cxa_guard_mutex);
    __atomic_store_n(&b[0], 1, __ATOMIC_RELEASE);
    b[1] = 0;
    pthread_cond_broadcast(&cxa_guard_cond);
    pthread_mutex_unlock(&cxa_guard_mutex);
}
DX_EXPORT("___cxa_guard_release", d___cxa_guard_release);

static void d___cxa_guard_abort(uint64_t *guard) {
    uint8_t *b = (uint8_t *)guard;
    pthread_mutex_lock(&cxa_guard_mutex);
    b[1] = 0;
    pthread_cond_broadcast(&cxa_guard_cond);
    pthread_mutex_unlock(&cxa_guard_mutex);
}
DX_EXPORT("___cxa_guard_abort", d___cxa_guard_abort);

static void d___cxa_pure_virtual(void) {
    fprintf(stderr, "bitten: pure virtual method called\n");
    abort();
}
DX_EXPORT("___cxa_pure_virtual", d___cxa_pure_virtual);

static void d_std_terminate(void) {
    fprintf(stderr, "bitten: std::terminate() called\n");
    abort();
}
DX_EXPORT("__ZSt9terminatev", d_std_terminate);

/* libc++ std::__1::mutex, recursive_mutex, condition_variable, and __call_once.
 * Darwin pthread_mutex_t is 64 bytes (Linux is 40), pthread_cond_t is 48 bytes
 * (Linux is 48). Darwin's constexpr mutex constructor writes _PTHREAD_MUTEX_SIG_init
 * instead of Linux's all-zeros, so we lazily initialize a Linux mutex in-place
 * using a magic tag at offset 56 guarded by cxx_sync_init_lock. */
static pthread_mutex_t cxx_sync_init_lock = PTHREAD_MUTEX_INITIALIZER;
static const uint64_t CXX_MUTEX_MAGIC = 0x424954544d555458ULL;

struct cxx_mutex {
    pthread_mutex_t m;
    char pad[56 - sizeof(pthread_mutex_t)];
    uint64_t magic;
};
_Static_assert(sizeof(struct cxx_mutex) == 64, "Darwin std::mutex fits 64 bytes");

static pthread_mutex_t *ensure_cxx_mutex(void *raw, int recursive) {
    struct cxx_mutex *cm = raw;
    if (__atomic_load_n(&cm->magic, __ATOMIC_ACQUIRE) != CXX_MUTEX_MAGIC) {
        pthread_mutex_lock(&cxx_sync_init_lock);
        if (cm->magic != CXX_MUTEX_MAGIC) {
            pthread_mutexattr_t attr;
            pthread_mutexattr_init(&attr);
            if (recursive) pthread_mutexattr_settype(&attr, PTHREAD_MUTEX_RECURSIVE);
            pthread_mutex_init(&cm->m, &attr);
            pthread_mutexattr_destroy(&attr);
            __atomic_store_n(&cm->magic, CXX_MUTEX_MAGIC, __ATOMIC_RELEASE);
        }
        pthread_mutex_unlock(&cxx_sync_init_lock);
    }
    return &cm->m;
}

static void d_cxx_mutex_lock(void *self) { pthread_mutex_lock(ensure_cxx_mutex(self, 0)); }
static void d_cxx_mutex_unlock(void *self) { pthread_mutex_unlock(ensure_cxx_mutex(self, 0)); }
static int d_cxx_mutex_try_lock(void *self) { return pthread_mutex_trylock(ensure_cxx_mutex(self, 0)) == 0; }
static void d_cxx_mutex_dtor(void *self) {
    struct cxx_mutex *cm = self;
    if (__atomic_load_n(&cm->magic, __ATOMIC_ACQUIRE) == CXX_MUTEX_MAGIC) {
        pthread_mutex_destroy(&cm->m);
        cm->magic = 0;
    }
}
DX_EXPORT("__ZNSt3__15mutex4lockEv", d_cxx_mutex_lock);
DX_EXPORT("__ZNSt3__15mutex6unlockEv", d_cxx_mutex_unlock);
DX_EXPORT("__ZNSt3__15mutex8try_lockEv", d_cxx_mutex_try_lock);
DX_EXPORT("__ZNSt3__15mutexD1Ev", d_cxx_mutex_dtor);
DX_EXPORT("__ZNSt3__15mutexD2Ev", d_cxx_mutex_dtor);

static void d_cxx_rmutex_ctor(void *self) {
    struct cxx_mutex *cm = self;
    cm->magic = 0;
    ensure_cxx_mutex(self, 1);
}
static void d_cxx_rmutex_lock(void *self) { pthread_mutex_lock(ensure_cxx_mutex(self, 1)); }
static void d_cxx_rmutex_unlock(void *self) { pthread_mutex_unlock(ensure_cxx_mutex(self, 1)); }
static int d_cxx_rmutex_try_lock(void *self) { return pthread_mutex_trylock(ensure_cxx_mutex(self, 1)) == 0; }
DX_EXPORT("__ZNSt3__115recursive_mutexC1Ev", d_cxx_rmutex_ctor);
DX_EXPORT("__ZNSt3__115recursive_mutexC2Ev", d_cxx_rmutex_ctor);
DX_EXPORT("__ZNSt3__115recursive_mutex4lockEv", d_cxx_rmutex_lock);
DX_EXPORT("__ZNSt3__115recursive_mutex6unlockEv", d_cxx_rmutex_unlock);
DX_EXPORT("__ZNSt3__115recursive_mutex8try_lockEv", d_cxx_rmutex_try_lock);
DX_EXPORT("__ZNSt3__115recursive_mutexD1Ev", d_cxx_mutex_dtor);
DX_EXPORT("__ZNSt3__115recursive_mutexD2Ev", d_cxx_mutex_dtor);

/* Darwin condition_variable is 48 bytes; we map each guest cv address to a
 * heap-allocated Linux pthread_cond_t to avoid colliding with Darwin's _SIG. */
struct cxx_cond_node {
    void *key;
    pthread_cond_t c;
    struct cxx_cond_node *next;
};
static struct cxx_cond_node *cxx_cond_head;
static pthread_cond_t *ensure_cxx_cond(void *key) {
    pthread_mutex_lock(&cxx_sync_init_lock);
    for (struct cxx_cond_node *n = cxx_cond_head; n; n = n->next) {
        if (n->key == key) {
            pthread_mutex_unlock(&cxx_sync_init_lock);
            return &n->c;
        }
    }
    struct cxx_cond_node *n = malloc(sizeof *n);
    n->key = key;
    pthread_cond_init(&n->c, NULL);
    n->next = cxx_cond_head;
    cxx_cond_head = n;
    pthread_mutex_unlock(&cxx_sync_init_lock);
    return &n->c;
}
static void d_cxx_cond_notify_one(void *self) { pthread_cond_signal(ensure_cxx_cond(self)); }
static void d_cxx_cond_notify_all(void *self) { pthread_cond_broadcast(ensure_cxx_cond(self)); }
static void d_cxx_cond_wait(void *self, void **unique_lock) {
    pthread_cond_t *c = ensure_cxx_cond(self);
    pthread_mutex_t *m = ensure_cxx_mutex(*unique_lock, 0);
    pthread_cond_wait(c, m);
}
static void d_cxx_cond_dtor(void *self) {
    pthread_mutex_lock(&cxx_sync_init_lock);
    struct cxx_cond_node **pp = &cxx_cond_head;
    while (*pp) {
        if ((*pp)->key == self) {
            struct cxx_cond_node *n = *pp;
            *pp = n->next;
            pthread_cond_destroy(&n->c);
            free(n);
            break;
        }
        pp = &(*pp)->next;
    }
    pthread_mutex_unlock(&cxx_sync_init_lock);
}
DX_EXPORT("__ZNSt3__118condition_variable10notify_oneEv", d_cxx_cond_notify_one);
DX_EXPORT("__ZNSt3__118condition_variable10notify_allEv", d_cxx_cond_notify_all);
DX_EXPORT("__ZNSt3__118condition_variable4waitERNS_11unique_lockINS_5mutexEEE", d_cxx_cond_wait);
DX_EXPORT("__ZNSt3__118condition_variableD1Ev", d_cxx_cond_dtor);
DX_EXPORT("__ZNSt3__118condition_variableD2Ev", d_cxx_cond_dtor);

static void d_cxx_call_once(volatile unsigned long *flag, void *arg, void (*func)(void *)) {
    if (__atomic_load_n(flag, __ATOMIC_ACQUIRE) == ~0UL) return;
    pthread_mutex_lock(&cxa_guard_mutex);
    while (*flag == 1UL) pthread_cond_wait(&cxa_guard_cond, &cxa_guard_mutex);
    if (*flag == ~0UL) {
        pthread_mutex_unlock(&cxa_guard_mutex);
        return;
    }
    *flag = 1UL;
    pthread_mutex_unlock(&cxa_guard_mutex);
    func(arg);
    pthread_mutex_lock(&cxa_guard_mutex);
    __atomic_store_n(flag, ~0UL, __ATOMIC_RELEASE);
    pthread_cond_broadcast(&cxa_guard_cond);
    pthread_mutex_unlock(&cxa_guard_mutex);
}
DX_EXPORT("__ZNSt3__111__call_onceERVmPvPFvS2_E", d_cxx_call_once);
