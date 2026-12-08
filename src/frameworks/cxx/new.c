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
#include <time.h>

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
static void d_cxx_cond_timed_wait(void *self, void **unique_lock, int64_t abs_ns) {
    pthread_cond_t *c = ensure_cxx_cond(self);
    pthread_mutex_t *m = ensure_cxx_mutex(*unique_lock, 0);
    struct timespec ts;
    if (abs_ns <= 0) {
        ts.tv_sec = 0;
        ts.tv_nsec = 0;
    } else {
        ts.tv_sec = (time_t)(abs_ns / 1000000000LL);
        ts.tv_nsec = (long)(abs_ns % 1000000000LL);
    }
    pthread_cond_timedwait(c, m, &ts);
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
DX_EXPORT("__ZNSt3__118condition_variable15__do_timed_waitERNS_11unique_lockINS_5mutexEEENS_6chrono10time_pointINS5_12system_clockENS5_8durationIxNS_5ratioILl1ELl1000000000EEEEEEE", d_cxx_cond_timed_wait);
DX_EXPORT("__ZNSt3__118condition_variableD1Ev", d_cxx_cond_dtor);
DX_EXPORT("__ZNSt3__118condition_variableD2Ev", d_cxx_cond_dtor);

/* libc++ shared_timed_mutex retains the guest's mutex, condition variables,
 * and reader/writer state because its templated timed methods access them
 * inline. Reuse the existing host-backed Darwin mutex and CV adapters. */
struct cxx_shared_timed_mutex {
    struct cxx_mutex mutex;
    char writers[48];
    char readers_drained[48];
    uint32_t state;
};
static const uint32_t CXX_WRITER = 1u << 31;
static const uint32_t CXX_MAX_READERS = (1u << 31) - 1;

static void d_cxx_shared_timed_ctor(struct cxx_shared_timed_mutex *self) {
    self->mutex.magic = 0;
    self->state = 0;
    ensure_cxx_mutex(&self->mutex, 0);
}
DX_EXPORT("__ZNSt3__118shared_timed_mutexC1Ev", d_cxx_shared_timed_ctor);
DX_EXPORT("__ZNSt3__118shared_timed_mutexC2Ev", d_cxx_shared_timed_ctor);

static void d_cxx_shared_timed_lock(struct cxx_shared_timed_mutex *self) {
    pthread_mutex_t *mu = ensure_cxx_mutex(&self->mutex, 0);
    pthread_mutex_lock(mu);
    while (self->state & CXX_WRITER) pthread_cond_wait(ensure_cxx_cond(self->writers), mu);
    self->state |= CXX_WRITER;
    while (self->state & CXX_MAX_READERS)
        pthread_cond_wait(ensure_cxx_cond(self->readers_drained), mu);
    pthread_mutex_unlock(mu);
}
DX_EXPORT("__ZNSt3__118shared_timed_mutex4lockEv", d_cxx_shared_timed_lock);

static void d_cxx_shared_timed_unlock(struct cxx_shared_timed_mutex *self) {
    pthread_mutex_t *mu = ensure_cxx_mutex(&self->mutex, 0);
    pthread_mutex_lock(mu);
    self->state = 0;
    pthread_cond_broadcast(ensure_cxx_cond(self->writers));
    pthread_mutex_unlock(mu);
}
DX_EXPORT("__ZNSt3__118shared_timed_mutex6unlockEv", d_cxx_shared_timed_unlock);

static void d_cxx_shared_timed_lock_shared(struct cxx_shared_timed_mutex *self) {
    pthread_mutex_t *mu = ensure_cxx_mutex(&self->mutex, 0);
    pthread_mutex_lock(mu);
    while ((self->state & CXX_WRITER) || (self->state & CXX_MAX_READERS) == CXX_MAX_READERS)
        pthread_cond_wait(ensure_cxx_cond(self->writers), mu);
    ++self->state;
    pthread_mutex_unlock(mu);
}
DX_EXPORT("__ZNSt3__118shared_timed_mutex11lock_sharedEv", d_cxx_shared_timed_lock_shared);

static void d_cxx_shared_timed_unlock_shared(struct cxx_shared_timed_mutex *self) {
    pthread_mutex_t *mu = ensure_cxx_mutex(&self->mutex, 0);
    pthread_mutex_lock(mu);
    --self->state;
    uint32_t readers = self->state & CXX_MAX_READERS;
    if ((self->state & CXX_WRITER) && !readers)
        pthread_cond_signal(ensure_cxx_cond(self->readers_drained));
    else if (!(self->state & CXX_WRITER) && readers == CXX_MAX_READERS - 1)
        pthread_cond_signal(ensure_cxx_cond(self->writers));
    pthread_mutex_unlock(mu);
}
DX_EXPORT("__ZNSt3__118shared_timed_mutex13unlock_sharedEv", d_cxx_shared_timed_unlock_shared);

/* libc++ std::__1::__shared_mutex_base (Darwin sizeof >= 168 bytes; Linux pthread_rwlock_t is 56 bytes). */
struct cxx_rwlock {
    pthread_rwlock_t rw;
    uint64_t magic;
};
_Static_assert(sizeof(struct cxx_rwlock) <= 128, "pthread_rwlock_t fits inside Darwin __shared_mutex_base");
#define CXX_RW_MAGIC 0x42495452574C4B31ULL

static pthread_rwlock_t *ensure_cxx_rwlock(void *raw) {
    struct cxx_rwlock *cr = raw;
    if (__atomic_load_n(&cr->magic, __ATOMIC_ACQUIRE) != CXX_RW_MAGIC) {
        pthread_mutex_lock(&cxx_sync_init_lock);
        if (cr->magic != CXX_RW_MAGIC) {
            pthread_rwlock_init(&cr->rw, NULL);
            __atomic_store_n(&cr->magic, CXX_RW_MAGIC, __ATOMIC_RELEASE);
        }
        pthread_mutex_unlock(&cxx_sync_init_lock);
    }
    return &cr->rw;
}
static void d_cxx_shmutex_ctor(void *self) {
    struct cxx_rwlock *cr = self;
    cr->magic = 0;
    ensure_cxx_rwlock(self);
}
static void d_cxx_shmutex_dtor(void *self) {
    struct cxx_rwlock *cr = self;
    if (__atomic_load_n(&cr->magic, __ATOMIC_ACQUIRE) == CXX_RW_MAGIC) {
        pthread_rwlock_destroy(&cr->rw);
        cr->magic = 0;
    }
}
static void d_cxx_shmutex_lock(void *self) { pthread_rwlock_wrlock(ensure_cxx_rwlock(self)); }
static void d_cxx_shmutex_unlock(void *self) { pthread_rwlock_unlock(ensure_cxx_rwlock(self)); }
static int d_cxx_shmutex_try_lock(void *self) { return pthread_rwlock_trywrlock(ensure_cxx_rwlock(self)) == 0; }
static void d_cxx_shmutex_lock_shared(void *self) { pthread_rwlock_rdlock(ensure_cxx_rwlock(self)); }
static void d_cxx_shmutex_unlock_shared(void *self) { pthread_rwlock_unlock(ensure_cxx_rwlock(self)); }
static int d_cxx_shmutex_try_lock_shared(void *self) { return pthread_rwlock_tryrdlock(ensure_cxx_rwlock(self)) == 0; }
DX_EXPORT("__ZNSt3__119__shared_mutex_baseC1Ev", d_cxx_shmutex_ctor);
DX_EXPORT("__ZNSt3__119__shared_mutex_baseC2Ev", d_cxx_shmutex_ctor);
DX_EXPORT("__ZNSt3__119__shared_mutex_baseD1Ev", d_cxx_shmutex_dtor);
DX_EXPORT("__ZNSt3__119__shared_mutex_baseD2Ev", d_cxx_shmutex_dtor);
DX_EXPORT("__ZNSt3__119__shared_mutex_base4lockEv", d_cxx_shmutex_lock);
DX_EXPORT("__ZNSt3__119__shared_mutex_base6unlockEv", d_cxx_shmutex_unlock);
DX_EXPORT("__ZNSt3__119__shared_mutex_base8try_lockEv", d_cxx_shmutex_try_lock);
DX_EXPORT("__ZNSt3__119__shared_mutex_base11lock_sharedEv", d_cxx_shmutex_lock_shared);
DX_EXPORT("__ZNSt3__119__shared_mutex_base13unlock_sharedEv", d_cxx_shmutex_unlock_shared);
DX_EXPORT("__ZNSt3__119__shared_mutex_base15try_lock_sharedEv", d_cxx_shmutex_try_lock_shared);

/* libc++ std::__1::chrono::{steady_clock,system_clock} */
static int64_t d_chrono_steady_now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000000000LL + (int64_t)ts.tv_nsec;
}
static int64_t d_chrono_system_now(void) {
    /* libc++ system_clock::duration on Darwin is microseconds (ratio<1, 1000000>). */
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    return (int64_t)ts.tv_sec * 1000000LL + (int64_t)(ts.tv_nsec / 1000);
}
static int64_t d_chrono_system_to_time_t(const int64_t *tp_us) {
    return tp_us ? (*tp_us / 1000000LL) : 0;
}
static int64_t d_chrono_system_from_time_t(int64_t t) {
    return t * 1000000LL;
}
DX_EXPORT("__ZNSt3__16chrono12steady_clock3nowEv", d_chrono_steady_now);
DX_EXPORT("__ZNSt3__16chrono12system_clock3nowEv", d_chrono_system_now);
DX_EXPORT("__ZNSt3__16chrono12system_clock9to_time_tERKNS0_10time_pointIS1_NS0_8durationIxNS_5ratioILl1ELl1000000EEEEEEE", d_chrono_system_to_time_t);
DX_EXPORT("__ZNSt3__16chrono12system_clock11from_time_tEl", d_chrono_system_from_time_t);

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

/* libc++ std::__1::__shared_count & __shared_weak_count (std::shared_ptr / weak_ptr):
 *   offset 0x00: vptr (0:~dtor, 1:~dtor_del, 2:__on_zero_shared, 3:__get_deleter, 4:__on_zero_shared_weak)
 *   offset 0x08: long __shared_owners_      (0 means 1 owner; -1 means 0 owners)
 *   offset 0x10: long __shared_weak_owners_ (0 means 1 weak ref; -1 means 0 weak refs) */
struct cxx_shared_weak_count {
    void **vptr;
    long shared_owners;
    long shared_weak_owners;
};
static void d_cxx_shared_count_dtor(void *self) { (void)self; }
static void d_cxx_shared_weak_count_dtor(void *self) { (void)self; }
static const void *d_cxx_shared_weak_get_deleter(const void *self, const void *ti) {
    (void)self; (void)ti;
    return NULL;
}
static void d_cxx_shared_weak_release_weak(struct cxx_shared_weak_count *self) {
    if (!self) return;
    if (__atomic_load_n(&self->shared_weak_owners, __ATOMIC_ACQUIRE) == 0) {
        if (self->vptr && self->vptr[4]) ((void (*)(void *))self->vptr[4])(self);
    } else if (__atomic_sub_fetch(&self->shared_weak_owners, 1, __ATOMIC_ACQ_REL) == -1) {
        if (self->vptr && self->vptr[4]) ((void (*)(void *))self->vptr[4])(self);
    }
}
static struct cxx_shared_weak_count *d_cxx_shared_weak_lock(struct cxx_shared_weak_count *self) {
    if (!self) return NULL;
    long count = __atomic_load_n(&self->shared_owners, __ATOMIC_RELAXED);
    while (count != -1) {
        if (__atomic_compare_exchange_n(&self->shared_owners, &count, count + 1, 1,
                                        __ATOMIC_ACQ_REL, __ATOMIC_RELAXED))
            return self;
    }
    return NULL;
}
static void *d_cxx_swc_ti[2] = { NULL, (void *)"NSt3__119__shared_weak_countE" };
static void *d_cxx_bad_weak_ti[2] = { NULL, (void *)"NSt3__112bad_weak_ptrE" };
static void d_cxx_bad_weak_dtor(void *self) { (void)self; }
static const char *d_cxx_bad_weak_what(const void *self) { (void)self; return "bad_weak_ptr"; }
static void *d_cxx_bad_weak_vtable[5] = {
    NULL, d_cxx_bad_weak_ti, (void *)d_cxx_bad_weak_dtor, (void *)d_cxx_bad_weak_dtor, (void *)d_cxx_bad_weak_what
};
DX_EXPORT("__ZNSt3__114__shared_countD2Ev", d_cxx_shared_count_dtor);
DX_EXPORT("__ZNSt3__119__shared_weak_countD2Ev", d_cxx_shared_weak_count_dtor);
DX_EXPORT("__ZNKSt3__119__shared_weak_count13__get_deleterERKSt9type_info", d_cxx_shared_weak_get_deleter);
DX_EXPORT("__ZNSt3__119__shared_weak_count14__release_weakEv", d_cxx_shared_weak_release_weak);
DX_EXPORT("__ZNSt3__119__shared_weak_count4lockEv", d_cxx_shared_weak_lock);
DX_EXPORT("__ZTINSt3__119__shared_weak_countE", d_cxx_swc_ti);
DX_EXPORT("__ZNSt3__112bad_weak_ptrD1Ev", d_cxx_bad_weak_dtor);
DX_EXPORT("__ZNSt3__112bad_weak_ptrD2Ev", d_cxx_bad_weak_dtor);
DX_EXPORT("__ZTINSt3__112bad_weak_ptrE", d_cxx_bad_weak_ti);
DX_EXPORT("__ZTVNSt3__112bad_weak_ptrE", d_cxx_bad_weak_vtable);

/* std::exception_ptr (8-byte pointer wrapper). */
struct cxx_ex_ptr { void *ptr; };
static void d_ex_ptr_copy(struct cxx_ex_ptr *self, const struct cxx_ex_ptr *other) {
    if (self) self->ptr = other ? other->ptr : NULL;
}
static struct cxx_ex_ptr *d_ex_ptr_assign(struct cxx_ex_ptr *self, const struct cxx_ex_ptr *other) {
    if (self) self->ptr = other ? other->ptr : NULL;
    return self;
}
static void d_ex_ptr_dtor(struct cxx_ex_ptr *self) {
    if (self) self->ptr = NULL;
}
DX_EXPORT("__ZNSt13exception_ptrC1ERKS_", d_ex_ptr_copy);
DX_EXPORT("__ZNSt13exception_ptrC2ERKS_", d_ex_ptr_copy);
DX_EXPORT("__ZNSt13exception_ptraSERKS_", d_ex_ptr_assign);
DX_EXPORT("__ZNSt13exception_ptrD1Ev", d_ex_ptr_dtor);
DX_EXPORT("__ZNSt13exception_ptrD2Ev", d_ex_ptr_dtor);

/* libc++ std::__1::__assoc_sub_state, future<void>, promise<void> */
struct cxx_assoc_sub_state {
    void **vptr;
    long shared_owners;
    void *exception;
    struct cxx_mutex mut;
    char cv[48];
    unsigned state;
};
_Static_assert(__builtin_offsetof(struct cxx_assoc_sub_state, mut) == 0x18, "mut offset");
_Static_assert(__builtin_offsetof(struct cxx_assoc_sub_state, cv) == 0x58, "cv offset");
_Static_assert(__builtin_offsetof(struct cxx_assoc_sub_state, state) == 0x88, "state offset");

static void d_assoc_dtor(struct cxx_assoc_sub_state *self) {
    if (!self) return;
    d_cxx_cond_dtor(&self->cv);
    d_cxx_mutex_dtor(&self->mut);
}
static void d_assoc_dtor_del(struct cxx_assoc_sub_state *self) {
    d_assoc_dtor(self);
    free(self);
}
static void d_assoc_on_zero(struct cxx_assoc_sub_state *self) {
    d_assoc_dtor_del(self);
}
static void d_assoc_execute(struct cxx_assoc_sub_state *self) { (void)self; }
static void *d_assoc_ti[2] = { NULL, (void *)"NSt3__117__assoc_sub_stateE" };
static void *d_assoc_vtable[7] = {
    NULL,
    d_assoc_ti,
    (void *)d_assoc_dtor,       /* 0: ~__assoc_sub_state() */
    (void *)d_assoc_dtor_del,   /* 1: ~__assoc_sub_state() deleting */
    (void *)d_assoc_on_zero,    /* 2: __on_zero_shared() */
    (void *)d_assoc_execute,    /* 3: __execute() */
    NULL,
};
static void assoc_release(struct cxx_assoc_sub_state *s) {
    if (!s) return;
    if (__atomic_sub_fetch(&s->shared_owners, 1, __ATOMIC_ACQ_REL) == -1) {
        if (s->vptr && s->vptr[2]) ((void (*)(void *))s->vptr[2])(s);
        else d_assoc_on_zero(s);
    }
}
static void d_assoc_make_ready(struct cxx_assoc_sub_state *self) {
    if (!self) return;
    pthread_mutex_t *m = ensure_cxx_mutex(&self->mut, 0);
    pthread_mutex_lock(m);
    self->state |= 4u; /* ready */
    pthread_cond_broadcast(ensure_cxx_cond(&self->cv));
    pthread_mutex_unlock(m);
}
static void d_assoc_sub_wait(struct cxx_assoc_sub_state *self, void **unique_lock) {
    if (!self) return;
    if ((self->state & 4u) == 0) {
        if (self->state & 8u) {
            self->state &= ~8u;
            if (self->vptr && self->vptr[3]) ((void (*)(void *))self->vptr[3])(self);
        } else {
            pthread_cond_t *c = ensure_cxx_cond(&self->cv);
            pthread_mutex_t *m = ensure_cxx_mutex(*unique_lock, 0);
            while ((self->state & 4u) == 0) pthread_cond_wait(c, m);
        }
    }
}
static void d_assoc_wait(struct cxx_assoc_sub_state *self) {
    if (!self) return;
    pthread_mutex_t *m = ensure_cxx_mutex(&self->mut, 0);
    pthread_mutex_lock(m);
    void *lk[2] = { &self->mut, (void *)1 };
    d_assoc_sub_wait(self, lk);
    pthread_mutex_unlock(m);
}
static void d_assoc_set_exception(struct cxx_assoc_sub_state *self, void *ep) {
    if (!self) return;
    pthread_mutex_t *m = ensure_cxx_mutex(&self->mut, 0);
    pthread_mutex_lock(m);
    self->exception = ep;
    self->state |= 4u;
    pthread_cond_broadcast(ensure_cxx_cond(&self->cv));
    pthread_mutex_unlock(m);
}
DX_EXPORT("__ZTVNSt3__117__assoc_sub_stateE", d_assoc_vtable);
DX_EXPORT("__ZTINSt3__117__assoc_sub_stateE", d_assoc_ti);
DX_EXPORT("__ZNSt3__117__assoc_sub_state9__executeEv", d_assoc_execute);
DX_EXPORT("__ZNSt3__117__assoc_sub_state12__make_readyEv", d_assoc_make_ready);
DX_EXPORT("__ZNSt3__117__assoc_sub_state10__sub_waitERNS_11unique_lockINS_5mutexEEE", d_assoc_sub_wait);
DX_EXPORT("__ZNSt3__117__assoc_sub_state4waitEv", d_assoc_wait);
DX_EXPORT("__ZNSt3__117__assoc_sub_state13set_exceptionESt13exception_ptr", d_assoc_set_exception);

struct cxx_state_holder { struct cxx_assoc_sub_state *state; };
static void d_promise_void_ctor(struct cxx_state_holder *self) {
    struct cxx_assoc_sub_state *s = calloc(1, sizeof *s);
    s->vptr = &d_assoc_vtable[2];
    s->shared_owners = 0;
    s->state = 0;
    if (self) self->state = s;
}
static void d_promise_void_dtor(struct cxx_state_holder *self) {
    if (!self || !self->state) return;
    if ((self->state->state & 4u) == 0) d_assoc_make_ready(self->state);
    assoc_release(self->state);
    self->state = NULL;
}
/* future<void> has a non-trivial destructor, so get_future() uses hidden sret (%rdi). */
static struct cxx_state_holder *d_promise_void_get_future(struct cxx_state_holder *ret, struct cxx_state_holder *self) {
    struct cxx_assoc_sub_state *s = self ? self->state : NULL;
    if (s) {
        __atomic_add_fetch(&s->shared_owners, 1, __ATOMIC_RELAXED);
        s->state |= 2u; /* future_attached */
    }
    if (ret) ret->state = s;
    return ret;
}
static void d_promise_void_set_value(struct cxx_state_holder *self) {
    if (!self || !self->state) return;
    pthread_mutex_t *m = ensure_cxx_mutex(&self->state->mut, 0);
    pthread_mutex_lock(m);
    self->state->state |= 5u; /* constructed | ready */
    pthread_cond_broadcast(ensure_cxx_cond(&self->state->cv));
    pthread_mutex_unlock(m);
}
static void d_future_void_dtor(struct cxx_state_holder *self) {
    if (!self || !self->state) return;
    assoc_release(self->state);
    self->state = NULL;
}
DX_EXPORT("__ZNSt3__17promiseIvEC1Ev", d_promise_void_ctor);
DX_EXPORT("__ZNSt3__17promiseIvEC2Ev", d_promise_void_ctor);
DX_EXPORT("__ZNSt3__17promiseIvED1Ev", d_promise_void_dtor);
DX_EXPORT("__ZNSt3__17promiseIvED2Ev", d_promise_void_dtor);
DX_EXPORT("__ZNSt3__17promiseIvE10get_futureEv", d_promise_void_get_future);
DX_EXPORT("__ZNSt3__17promiseIvE9set_valueEv", d_promise_void_set_value);
DX_EXPORT("__ZNSt3__16futureIvED1Ev", d_future_void_dtor);
DX_EXPORT("__ZNSt3__16futureIvED2Ev", d_future_void_dtor);

static void *d_future_cat_obj[2] = { NULL, NULL };
static const void *d_future_category(void) { return d_future_cat_obj; }
static void *d_future_err_ti[2] = { NULL, (void *)"NSt3__112future_errorE" };
static void d_future_err_ctor(void *self, int code, const void *cat) { (void)self; (void)code; (void)cat; }
static void d_future_err_dtor(void *self) { (void)self; }
static const char *d_future_err_what(const void *self) { (void)self; return "future_error"; }
static void *d_future_err_vtable[5] = {
    NULL, d_future_err_ti, (void *)d_future_err_dtor, (void *)d_future_err_dtor, (void *)d_future_err_what
};
DX_EXPORT("__ZNSt3__115future_categoryEv", d_future_category);
DX_EXPORT("__ZNSt3__112future_errorC1ENS_10error_codeE", d_future_err_ctor);
DX_EXPORT("__ZNSt3__112future_errorC2ENS_10error_codeE", d_future_err_ctor);
DX_EXPORT("__ZNSt3__112future_errorD1Ev", d_future_err_dtor);
DX_EXPORT("__ZNSt3__112future_errorD2Ev", d_future_err_dtor);
DX_EXPORT("__ZTINSt3__112future_errorE", d_future_err_ti);
DX_EXPORT("__ZTVNSt3__112future_errorE", d_future_err_vtable);
