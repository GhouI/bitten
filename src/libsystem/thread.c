/* Darwin pthreads on top of host pthreads.
 *
 * Darwin's pthread objects are larger than glibc's and start with a
 * signature word that static initialisers set, so each wrapper keeps the
 * signature and stores the host object behind it. */
#define _GNU_SOURCE
#include <limits.h>
#include <asm/prctl.h>
#include <errno.h>
#include <linux/futex.h>
#include <pthread.h>
#include <sys/resource.h>
#include <sched.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#include "dx.h"

/* ---- thread blocks ---------------------------------------------------- */

static __thread struct dx_thread *self_block;
static pthread_key_t cleanup_key;
static pthread_once_t cleanup_once = PTHREAD_ONCE_INIT;
static void (*destructors[DX_TSD_SLOTS])(void *);
static unsigned char key_used[DX_TSD_SLOTS];
static uint32_t key_gen[DX_TSD_SLOTS];
static pthread_mutex_t key_lock = PTHREAD_MUTEX_INITIALIZER;
static struct dx_thread *main_thread, *running;
static pthread_mutex_t running_lock = PTHREAD_MUTEX_INITIALIZER;
#define MAIN_STACK (8UL << 20)
int dx_rawsys_enable_thread(void);

/* Darwin emits this call for objects in Mach-O's thread-local storage.
 * glibc drains these callbacks in reverse order before pthread key
 * destructors free Bitten's per-image TLV storage. The owner of the
 * registration is the host executable, not a Mach-O image pointer. */
extern void *__dso_handle;
extern int __cxa_thread_atexit_impl(void (*)(void *), void *, void *);

static void d__tlv_atexit(void (*destroy)(void *), void *object) {
    if (__cxa_thread_atexit_impl(destroy, object, &__dso_handle) != 0)
        dx_fatal("could not register a thread-local destructor");
}
DX_FN(_tlv_atexit);

void dx_thread_run_destructors(struct dx_thread *t) {
    for (int round = 0; round < 4; round++) {
        int again = 0;
        for (int k = DX_TSD_FIRST_DYNAMIC; k < DX_TSD_SLOTS; k++) {
            void *v = t->tsd[k];
            if (!v) continue;
            pthread_mutex_lock(&key_lock);
            void (*d)(void *) = (key_used[k] && t->tsd_gen[k] == key_gen[k]) ? destructors[k] : NULL;
            pthread_mutex_unlock(&key_lock);
            if (d) {
                t->tsd[k] = NULL;
                d(v);
                again = 1;
            }
        }
        if (!again) break;
    }
}

static void thread_cleanup(void *arg) {
    struct dx_thread *t = arg;
    dx_thread_run_destructors(t);
    if (t == main_thread) return;
    pthread_mutex_lock(&running_lock);
    if (t->prev) t->prev->next = t->next;
    else running = t->next;
    if (t->next) t->next->prev = t->prev;
    pthread_mutex_unlock(&running_lock);
    self_block = NULL;
    syscall(SYS_arch_prctl, ARCH_SET_GS, 0UL);
    int prev = __atomic_fetch_or(&t->detached, 2, __ATOMIC_ACQ_REL);
    if (prev & 1) free(t);
}

static void cleanup_init(void) { pthread_key_create(&cleanup_key, thread_cleanup); }

/* All 8 MB of a Mac program's main stack are mapped from the start, and a
 * program may protect pages at its far end; Linux maps the stack as it is
 * used. Touching the far end maps everything in between. The arguments and
 * environment above the stack count against the limit, so it is raised for
 * the moment that takes. */
static void map_main_stack(struct dx_thread *t) {
    struct rlimit old, more;
    if (getrlimit(RLIMIT_STACK, &old) != 0) return;
    more = old;
    if (old.rlim_cur != RLIM_INFINITY && old.rlim_cur < 2 * MAIN_STACK) {
        more.rlim_cur = 2 * MAIN_STACK;
        if ((old.rlim_max != RLIM_INFINITY && old.rlim_max < more.rlim_cur) || setrlimit(RLIMIT_STACK, &more) != 0) return;
    }
    t->stack_size = MAIN_STACK;
    (void)*(volatile char *)((char *)t->stack_hi - MAIN_STACK);
    setrlimit(RLIMIT_STACK, &old);
}

static void install(struct dx_thread *t) {
    t->tsd[0] = t;
    t->tsd[1] = &t->d_errno;
    t->host = (unsigned long)pthread_self();
    pthread_attr_t a;
    if (pthread_getattr_np(pthread_self(), &a) == 0) {
        void *addr;
        size_t size;
        if (pthread_attr_getstack(&a, &addr, &size) == 0) {
            t->stack_hi = (char *)addr + size;
            t->stack_size = size;
            if (t == main_thread) map_main_stack(t);
        }
        pthread_attr_destroy(&a);
    }
    __atomic_store_n(&t->tid, (uint64_t)syscall(SYS_gettid), __ATOMIC_RELEASE);
    if (syscall(SYS_arch_prctl, ARCH_SET_GS, (unsigned long)t) != 0)
        dx_fatal("arch_prctl(ARCH_SET_GS) failed: %s", strerror(errno));
    self_block = t;
    if (t != main_thread) dx_rawsys_enable_thread();
    pthread_once(&cleanup_once, cleanup_init);
    pthread_setspecific(cleanup_key, t);
    pthread_mutex_lock(&running_lock);
    t->next = running;
    if (running) running->prev = t;
    running = t;
    pthread_mutex_unlock(&running_lock);
}

struct dx_thread *dx_thread_attach(void) {
    if (self_block) return self_block;
    struct dx_thread *t = calloc(1, sizeof *t);
    t->detached = 1;
    if (!main_thread) main_thread = t;
    install(t);
    return t;
}

struct dx_thread *dx_thread_self(void) {
    struct dx_thread *t = self_block;
    return t ? t : dx_thread_attach();
}

unsigned long dx_tsd_key_alloc(void (*destructor)(void *)) {
    pthread_mutex_lock(&key_lock);
    for (int k = DX_TSD_FIRST_DYNAMIC; k < DX_TSD_SLOTS; k++) {
        if (!key_used[k]) {
            key_used[k] = 1;
            key_gen[k]++;
            destructors[k] = destructor;
            pthread_mutex_unlock(&key_lock);
            return k;
        }
    }
    pthread_mutex_unlock(&key_lock);
    return 0;
}

static int d_pthread_key_create(unsigned long *key, void (*destructor)(void *)) {
    unsigned long k = dx_tsd_key_alloc(destructor);
    if (!k) return 35; /* EAGAIN */
    *key = k;
    return 0;
}
DX_FN(pthread_key_create);

static int d_pthread_key_delete(unsigned long key) {
    if (key < DX_TSD_FIRST_DYNAMIC || key >= DX_TSD_SLOTS) return 22;
    pthread_mutex_lock(&key_lock);
    key_used[key] = 0;
    key_gen[key]++;
    destructors[key] = NULL;
    pthread_mutex_unlock(&key_lock);
    return 0;
}
DX_FN(pthread_key_delete);

static int d_pthread_setspecific(unsigned long key, const void *value) {
    if (key >= DX_TSD_SLOTS) return 22;
    struct dx_thread *t = dx_thread_self();
    if (key >= DX_TSD_FIRST_DYNAMIC) {
        uint32_t g = __atomic_load_n(&key_gen[key], __ATOMIC_ACQUIRE);
        t->tsd_gen[key] = g;
    }
    t->tsd[key] = (void *)value;
    return 0;
}
DX_FN(pthread_setspecific);

static void *d_pthread_getspecific(unsigned long key) {
    if (key >= DX_TSD_SLOTS) return NULL;
    struct dx_thread *t = dx_thread_self();
    if (key >= DX_TSD_FIRST_DYNAMIC) {
        uint32_t g = __atomic_load_n(&key_gen[key], __ATOMIC_ACQUIRE);
        if (t->tsd_gen[key] != g) return NULL;
    }
    return t->tsd[key];
}
DX_FN(pthread_getspecific);

/* ---- attributes ------------------------------------------------------- */

#define SIG_ATTR 0x54484441L /* 'THDA', and above it the QoS class and the priority within it */
#define IS_ATTR(a) ((uint32_t)(a)->sig == SIG_ATTR)
struct d_attr {
    long sig;
    pthread_attr_t host;
};
_Static_assert(sizeof(struct d_attr) <= 64, "pthread_attr_t must fit Darwin's 64 bytes");

static int d_pthread_attr_init(struct d_attr *a) {
    a->sig = SIG_ATTR;
    return dx_errno_to_darwin(pthread_attr_init(&a->host));
}
DX_FN(pthread_attr_init);
static int d_pthread_attr_destroy(struct d_attr *a) {
    a->sig = 0;
    return dx_errno_to_darwin(pthread_attr_destroy(&a->host));
}
DX_FN(pthread_attr_destroy);
static int d_pthread_attr_getstacksize(struct d_attr *a, size_t *size) {
    return dx_errno_to_darwin(pthread_attr_getstacksize(&a->host, size));
}
DX_FN(pthread_attr_getstacksize);
static int d_pthread_attr_setstacksize(struct d_attr *a, size_t size) {
    if (size < 256 * 1024) size = 256 * 1024; /* host libc needs more stack than Darwin's */
    return dx_errno_to_darwin(pthread_attr_setstacksize(&a->host, size));
}
DX_FN(pthread_attr_setstacksize);
static int d_pthread_attr_setdetachstate(struct d_attr *a, int state) {
    /* Darwin: JOINABLE 1, DETACHED 2 */
    return dx_errno_to_darwin(pthread_attr_setdetachstate(
        &a->host, state == 2 ? PTHREAD_CREATE_DETACHED : PTHREAD_CREATE_JOINABLE));
}
DX_FN(pthread_attr_setdetachstate);
static int d_pthread_attr_getdetachstate(struct d_attr *a, int *state) {
    int s;
    int r = pthread_attr_getdetachstate(&a->host, &s);
    if (!r) *state = s == PTHREAD_CREATE_DETACHED ? 2 : 1;
    return dx_errno_to_darwin(r);
}
DX_FN(pthread_attr_getdetachstate);
static int d_pthread_attr_setscope(struct d_attr *a, int scope) { (void)a; (void)scope; return 0; }
DX_FN(pthread_attr_setscope);
static int d_pthread_attr_setguardsize(struct d_attr *a, size_t n) {
    return dx_errno_to_darwin(pthread_attr_setguardsize(&a->host, n));
}
DX_FN(pthread_attr_setguardsize);
static int d_pthread_attr_getguardsize(struct d_attr *a, size_t *n) {
    return dx_errno_to_darwin(pthread_attr_getguardsize(&a->host, n));
}
DX_FN(pthread_attr_getguardsize);
/* Darwin's scheduling policies use Mach policy numbers, not Linux SCHED_* values,
 * and Darwin's struct sched_param is 8 bytes (int sched_priority + 4-byte pad). */
enum {
    D_SCHED_OTHER = 1,
    D_SCHED_RR = 2,
    D_SCHED_FIFO = 4,
    D_PTHREAD_INHERIT_SCHED = 1,
    D_PTHREAD_EXPLICIT_SCHED = 2,
};

struct d_sched_param {
    int sched_priority;
    char opaque[4];
};
_Static_assert(sizeof(struct d_sched_param) == 8, "Darwin struct sched_param is 8 bytes");

static int sched_policy_to_host(int policy) {
    switch (policy) {
    case D_SCHED_OTHER: return SCHED_OTHER;
    case D_SCHED_RR:    return SCHED_RR;
    case D_SCHED_FIFO:  return SCHED_FIFO;
    default:            return -1;
    }
}

static int sched_policy_from_host(int host_policy) {
    switch (host_policy) {
    case SCHED_OTHER:
    case SCHED_BATCH:
    case SCHED_IDLE:
        return D_SCHED_OTHER;
    case SCHED_RR:   return D_SCHED_RR;
    case SCHED_FIFO: return D_SCHED_FIFO;
    default:         return -1;
    }
}

static int d_pthread_attr_setinheritsched(struct d_attr *a, int inherit) {
    if (!a || !IS_ATTR(a)) return dx_errno_to_darwin(EINVAL);
    int host;
    if (inherit == D_PTHREAD_INHERIT_SCHED) host = PTHREAD_INHERIT_SCHED;
    else if (inherit == D_PTHREAD_EXPLICIT_SCHED) host = PTHREAD_EXPLICIT_SCHED;
    else return dx_errno_to_darwin(EINVAL);
    return dx_errno_to_darwin(pthread_attr_setinheritsched(&a->host, host));
}
DX_FN(pthread_attr_setinheritsched);

static int d_pthread_attr_getinheritsched(const struct d_attr *a, int *inherit) {
    if (!a || !IS_ATTR(a) || !inherit) return dx_errno_to_darwin(EINVAL);
    int host;
    int r = pthread_attr_getinheritsched(&a->host, &host);
    if (!r) *inherit = (host == PTHREAD_EXPLICIT_SCHED) ? D_PTHREAD_EXPLICIT_SCHED : D_PTHREAD_INHERIT_SCHED;
    return dx_errno_to_darwin(r);
}
DX_FN(pthread_attr_getinheritsched);

static int d_pthread_attr_setschedpolicy(struct d_attr *a, int policy) {
    if (!a || !IS_ATTR(a)) return dx_errno_to_darwin(EINVAL);
    int host = sched_policy_to_host(policy);
    if (host < 0) return dx_errno_to_darwin(EINVAL);
    return dx_errno_to_darwin(pthread_attr_setschedpolicy(&a->host, host));
}
DX_FN(pthread_attr_setschedpolicy);

static int d_pthread_attr_getschedpolicy(const struct d_attr *a, int *policy) {
    if (!a || !IS_ATTR(a) || !policy) return dx_errno_to_darwin(EINVAL);
    int host;
    int r = pthread_attr_getschedpolicy(&a->host, &host);
    if (r) return dx_errno_to_darwin(r);
    int d = sched_policy_from_host(host);
    if (d < 0) return dx_errno_to_darwin(ENOTSUP);
    *policy = d;
    return 0;
}
DX_FN(pthread_attr_getschedpolicy);

static int d_pthread_attr_setschedparam(struct d_attr *a, const struct d_sched_param *param) {
    if (!a || !IS_ATTR(a) || !param) return dx_errno_to_darwin(EINVAL);
    struct sched_param hp = { .sched_priority = param->sched_priority };
    return dx_errno_to_darwin(pthread_attr_setschedparam(&a->host, &hp));
}
DX_FN(pthread_attr_setschedparam);

static int d_pthread_attr_getschedparam(const struct d_attr *a, struct d_sched_param *param) {
    if (!a || !IS_ATTR(a) || !param) return dx_errno_to_darwin(EINVAL);
    struct sched_param hp;
    int r = pthread_attr_getschedparam(&a->host, &hp);
    if (!r) {
        memset(param, 0, sizeof *param);
        param->sched_priority = hp.sched_priority;
    }
    return dx_errno_to_darwin(r);
}
DX_FN(pthread_attr_getschedparam);

/* Quality of service: kept and told, while the host schedules all alike. */
static int qos_valid(unsigned qos, int relative) {
    return (qos == 0x21 || qos == 0x19 || qos == 0x15 || qos == 0x11 || qos == 0x09) && relative <= 0 && relative >= -15;
}
static int d_pthread_attr_set_qos_class_np(struct d_attr *a, unsigned qos, int relative) {
    if (!a || !IS_ATTR(a) || !qos_valid(qos, relative)) return 22; /* EINVAL */
    a->sig = (long)((unsigned long)(uint8_t)relative << 40 | (unsigned long)qos << 32 | SIG_ATTR);
    return 0;
}
DX_FN(pthread_attr_set_qos_class_np);
static int d_pthread_attr_get_qos_class_np(struct d_attr *a, unsigned *qos, int *relative) {
    if (!a || !IS_ATTR(a)) return 22;
    if (qos) *qos = (uint8_t)(a->sig >> 32);
    if (relative) *relative = (int8_t)(a->sig >> 40);
    return 0;
}
DX_FN(pthread_attr_get_qos_class_np);
static int d_pthread_set_qos_class_self_np(unsigned qos, int relative) {
    if (!qos_valid(qos, relative)) return 22;
    struct dx_thread *t = dx_thread_self();
    t->qos = qos;
    t->qos_relative = relative;
    return 0;
}
DX_FN(pthread_set_qos_class_self_np);
static unsigned thread_qos(const struct dx_thread *t) {
    return t->qos ? t->qos : t == main_thread ? 0x21 /* user interactive */ : 0x15 /* default */;
}
static int d_pthread_get_qos_class_np(const struct dx_thread *t, unsigned *qos, int *relative) {
    if (!t) return 3; /* ESRCH */
    if (qos) *qos = thread_qos(t);
    if (relative) *relative = t->qos_relative;
    return 0;
}
DX_FN(pthread_get_qos_class_np);
static unsigned d_qos_class_self(void) { return thread_qos(dx_thread_self()); }
DX_FN(qos_class_self);
/* Asked by thread-local destructors, of code that would not run then. */
static int d_pthread_self_is_exiting_np(void) { return 0; }
DX_FN(pthread_self_is_exiting_np);

/* ---- create / join ---------------------------------------------------- */

static void *trampoline(void *arg) {
    struct dx_thread *t = arg;
    install(t);
    t->result = t->start(t->arg);
    return t->result;
}

static int d_pthread_create(struct dx_thread **out, struct d_attr *attr, void *(*start)(void *),
                            void *arg) {
    struct dx_thread *t = calloc(1, sizeof *t);
    if (!t) return 12;
    t->start = start;
    t->arg = arg;
    pthread_attr_t *ha = NULL;
    if (attr && IS_ATTR(attr)) {
        ha = &attr->host;
        d_pthread_attr_get_qos_class_np(attr, &t->qos, &t->qos_relative);
        int ds;
        if (!pthread_attr_getdetachstate(ha, &ds)) t->detached = ds == PTHREAD_CREATE_DETACHED;
    }
    /* Publish the handle before the thread can run so callers that read
     * *out from the new thread see it. glibc stores the host id through the
     * pointer before the thread starts, so join/kill on a thread that has
     * not run yet still find it. */
    if (out) *out = t;
    _Static_assert(sizeof(pthread_t) == sizeof t->host, "pthread_t size");
    int r = pthread_create((pthread_t *)&t->host, ha, trampoline, t);
    if (r == EPERM && ha) {
        /* Darwin grants real-time policies to ordinary processes; Linux needs
         * CAP_SYS_NICE. Start the thread with the creator's scheduling. */
        pthread_attr_t inherit = *ha;
        pthread_attr_setinheritsched(&inherit, PTHREAD_INHERIT_SCHED);
        r = pthread_create((pthread_t *)&t->host, &inherit, trampoline, t);
    }
    if (r) {
        free(t);
        return dx_errno_to_darwin(r);
    }
    return 0;
}
DX_FN(pthread_create);

int dx_thread_join(struct dx_thread *t, void **result) {
    if (!t) return 3;
    int r = pthread_join((pthread_t)t->host, result);
    if (!r) {
        if (result && *result == PTHREAD_CANCELED) *result = (void *)1; /* Darwin PTHREAD_CANCELED */
        free(t);
    }
    return dx_errno_to_darwin(r);
}
static int d_pthread_join(struct dx_thread *t, void **result) {
    return dx_thread_join(t, result);
}
DX_FN(pthread_join);

/* Darwin cancellation constants differ from glibc:
 *   DISABLE=0, ENABLE=1  (glibc: ENABLE=0, DISABLE=1)
 *   ASYNCHRONOUS=0, DEFERRED=2  (glibc: DEFERRED=0, ASYNCHRONOUS=1)
 *   PTHREAD_CANCELED=(void *)1  (glibc: (void *)-1) */
enum {
    D_PTHREAD_CANCEL_DISABLE = 0,
    D_PTHREAD_CANCEL_ENABLE = 1,
    D_PTHREAD_CANCEL_ASYNCHRONOUS = 0,
    D_PTHREAD_CANCEL_DEFERRED = 2,
};

static int d_pthread_setcancelstate(int state, int *previous) {
    if (state != D_PTHREAD_CANCEL_DISABLE && state != D_PTHREAD_CANCEL_ENABLE)
        return dx_errno_to_darwin(EINVAL);
    int old;
    int r = pthread_setcancelstate(
        state == D_PTHREAD_CANCEL_ENABLE ? PTHREAD_CANCEL_ENABLE : PTHREAD_CANCEL_DISABLE, &old);
    if (!r && previous)
        *previous = (old == PTHREAD_CANCEL_ENABLE) ? D_PTHREAD_CANCEL_ENABLE : D_PTHREAD_CANCEL_DISABLE;
    return dx_errno_to_darwin(r);
}
DX_FN(pthread_setcancelstate);

static int d_pthread_setcanceltype(int type, int *previous) {
    if (type != D_PTHREAD_CANCEL_ASYNCHRONOUS && type != D_PTHREAD_CANCEL_DEFERRED)
        return dx_errno_to_darwin(EINVAL);
    int old;
    int r = pthread_setcanceltype(
        type == D_PTHREAD_CANCEL_DEFERRED ? PTHREAD_CANCEL_DEFERRED : PTHREAD_CANCEL_ASYNCHRONOUS, &old);
    if (!r && previous)
        *previous = (old == PTHREAD_CANCEL_DEFERRED) ? D_PTHREAD_CANCEL_DEFERRED : D_PTHREAD_CANCEL_ASYNCHRONOUS;
    return dx_errno_to_darwin(r);
}
DX_FN(pthread_setcanceltype);

static int d_pthread_cancel(struct dx_thread *t) {
    return t ? dx_errno_to_darwin(pthread_cancel((pthread_t)t->host)) : 3;
}
DX_FN(pthread_cancel);
DX_PASS(pthread_testcancel);

int dx_thread_detach(struct dx_thread *t) {
    if (!t) return 3;
    pthread_t host = (pthread_t)t->host;
    int prev = __atomic_fetch_or(&t->detached, 1, __ATOMIC_ACQ_REL);
    if (prev & 1) return 22; /* EINVAL */
    int r = pthread_detach(host);
    if (prev & 2) free(t);
    return dx_errno_to_darwin(r);
}
static int d_pthread_detach(struct dx_thread *t) {
    return dx_thread_detach(t);
}
DX_FN(pthread_detach);

static struct dx_thread *d_pthread_self(void) { return dx_thread_self(); }
DX_FN(pthread_self);
static int d_pthread_equal(struct dx_thread *a, struct dx_thread *b) { return a == b; }
DX_FN(pthread_equal);
static void d_pthread_exit(void *v) {
    dx_thread_self()->result = v;
    pthread_exit(v);
}
DX_FN(pthread_exit);
static int d_pthread_main_np(void) { return dx_thread_self() == main_thread; }
DX_FN(pthread_main_np);
/* A thread finds out its id and stack itself as it starts, and its creator
 * may ask before that. */
static struct dx_thread *started(struct dx_thread *t) {
    while (t && !__atomic_load_n(&t->tid, __ATOMIC_ACQUIRE)) sched_yield();
    return t;
}
static void *d_pthread_get_stackaddr_np(struct dx_thread *t) { return started(t) ? t->stack_hi : NULL; }
DX_FN(pthread_get_stackaddr_np);
static size_t d_pthread_get_stacksize_np(struct dx_thread *t) { return started(t) ? t->stack_size : 0; }
DX_FN(pthread_get_stacksize_np);
static int d_pthread_threadid_np(struct dx_thread *t, uint64_t *id) {
    if (!t) t = dx_thread_self();
    *id = started(t)->tid;
    return 0;
}
DX_FN(pthread_threadid_np);
static unsigned d_pthread_mach_thread_np(struct dx_thread *t) { return started(t) ? (unsigned)t->tid : 0; }
DX_FN(pthread_mach_thread_np);
static struct dx_thread *d_pthread_from_mach_thread_np(unsigned port) {
    pthread_mutex_lock(&running_lock);
    struct dx_thread *t = running;
    while (t && (unsigned)t->tid != port) t = t->next;
    pthread_mutex_unlock(&running_lock);
    return t;
}
DX_FN(pthread_from_mach_thread_np);
static unsigned d_mach_thread_self(void) { return (unsigned)dx_thread_self()->tid; }
DX_FN(mach_thread_self);
static int d_pthread_setname_np(const char *name) {
    char buf[16];
    strncpy(buf, name ? name : "", sizeof buf - 1);
    buf[15] = 0;
    pthread_setname_np(pthread_self(), buf);
    return 0;
}
DX_FN(pthread_setname_np);
static int d_pthread_getname_np(struct dx_thread *t, char *buf, size_t len) {
    if (!t) return 3;
    return dx_errno_to_darwin(pthread_getname_np((pthread_t)t->host, buf, len));
}
DX_FN(pthread_getname_np);
static int d_pthread_kill(struct dx_thread *t, int sig) {
    if (!t) return 3;
    return dx_errno_to_darwin(pthread_kill((pthread_t)t->host, dx_sig_to_host(sig)));
}
DX_FN(pthread_kill);

static int d_pthread_setschedparam(struct dx_thread *thread, int policy, const struct d_sched_param *param) {
    if (!thread) return dx_errno_to_darwin(ESRCH);
    if (!param) return dx_errno_to_darwin(EINVAL);
    int host_policy = sched_policy_to_host(policy);
    if (host_policy < 0) return dx_errno_to_darwin(EINVAL);
    struct sched_param hp = { .sched_priority = param->sched_priority };
    int err = pthread_setschedparam((pthread_t)thread->host, host_policy, &hp);
    /* An unprivileged Darwin process may raise its own threads; treat the
     * request as a hint where Linux refuses it. */
    return err == EPERM ? 0 : dx_errno_to_darwin(err);
}
DX_FN(pthread_setschedparam);

static int d_pthread_getschedparam(struct dx_thread *thread, int *policy, struct d_sched_param *param) {
    if (!thread) return dx_errno_to_darwin(ESRCH);
    if (!policy || !param) return dx_errno_to_darwin(EINVAL);
    int host_policy;
    struct sched_param hp;
    int err = pthread_getschedparam((pthread_t)thread->host, &host_policy, &hp);
    if (err) return dx_errno_to_darwin(err);
    int darwin_policy = sched_policy_from_host(host_policy);
    if (darwin_policy < 0) return dx_errno_to_darwin(ENOTSUP);
    *policy = darwin_policy;
    memset(param, 0, sizeof *param);
    param->sched_priority = hp.sched_priority;
    return 0;
}
DX_FN(pthread_getschedparam);

static int d_sched_get_priority_min(int policy) {
    int host_policy = sched_policy_to_host(policy);
    if (host_policy < 0) {
        dx_set_errno(dx_errno_to_darwin(EINVAL));
        return -1;
    }
    return DX_RET(sched_get_priority_min(host_policy));
}
DX_FN(sched_get_priority_min);

static int d_sched_get_priority_max(int policy) {
    int host_policy = sched_policy_to_host(policy);
    if (host_policy < 0) {
        dx_set_errno(dx_errno_to_darwin(EINVAL));
        return -1;
    }
    return DX_RET(sched_get_priority_max(host_policy));
}
DX_FN(sched_get_priority_max);

static void d_pthread_yield_np(void) { sched_yield(); }
DX_FN(pthread_yield_np);
DX_PASS(sched_yield);
static int d_pthread_getconcurrency(void) { return pthread_getconcurrency(); }
DX_FN(pthread_getconcurrency);
static int d_pthread_setconcurrency(int level) { return dx_errno_to_darwin(pthread_setconcurrency(level)); }
DX_FN(pthread_setconcurrency);
static int d_pthread_is_threaded_np(void) { return 1; }
DX_FN(pthread_is_threaded_np);

/* ---- mutex ------------------------------------------------------------ */

#define SIG_MUTEX 0x4d555458L /* 'MUTX' */
#define D_MUTEX_SIG_ERRORCHECK 0x32AAABA1L
#define D_MUTEX_SIG_RECURSIVE 0x32AAABA2L
struct d_mutex {
    long sig;
    pthread_mutex_t host;
};
_Static_assert(sizeof(struct d_mutex) <= 64, "pthread_mutex_t must fit Darwin's 64 bytes");

#define SIG_MATTR 0x4d415454L
struct d_mutexattr {
    long sig;
    pthread_mutexattr_t host;
};
_Static_assert(sizeof(struct d_mutexattr) <= 16, "mutexattr");

static pthread_mutex_t lazy_lock = PTHREAD_MUTEX_INITIALIZER;

static int host_mutex_type(int d) {
    switch (d) {
    case 1: return PTHREAD_MUTEX_ERRORCHECK;
    case 2: return PTHREAD_MUTEX_RECURSIVE;
    default: return PTHREAD_MUTEX_NORMAL;
    }
}

static void mutex_lazy(struct d_mutex *m) {
    pthread_mutex_lock(&lazy_lock);
    if (m->sig != SIG_MUTEX) {
        pthread_mutexattr_t a;
        pthread_mutexattr_init(&a);
        if (m->sig == D_MUTEX_SIG_RECURSIVE) pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE);
        else if (m->sig == D_MUTEX_SIG_ERRORCHECK) pthread_mutexattr_settype(&a, PTHREAD_MUTEX_ERRORCHECK);
        pthread_mutex_init(&m->host, &a);
        pthread_mutexattr_destroy(&a);
        __atomic_store_n(&m->sig, SIG_MUTEX, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&lazy_lock);
}
#define MUTEX(m) do { if (__atomic_load_n(&(m)->sig, __ATOMIC_ACQUIRE) != SIG_MUTEX) mutex_lazy(m); } while (0)

static int d_pthread_mutex_init(struct d_mutex *m, struct d_mutexattr *a) {
    int r = pthread_mutex_init(&m->host, (a && a->sig == SIG_MATTR) ? &a->host : NULL);
    m->sig = SIG_MUTEX;
    return dx_errno_to_darwin(r);
}
DX_FN(pthread_mutex_init);
static int d_pthread_mutex_destroy(struct d_mutex *m) {
    if (m->sig != SIG_MUTEX) return 0;
    m->sig = 0;
    pthread_mutex_destroy(&m->host);
    return 0;
}
DX_FN(pthread_mutex_destroy);
static int d_pthread_mutex_lock(struct d_mutex *m) {
    MUTEX(m);
    return dx_errno_to_darwin(pthread_mutex_lock(&m->host));
}
DX_FN(pthread_mutex_lock);
static int d_pthread_mutex_trylock(struct d_mutex *m) {
    MUTEX(m);
    return dx_errno_to_darwin(pthread_mutex_trylock(&m->host));
}
DX_FN(pthread_mutex_trylock);
static int d_pthread_mutex_unlock(struct d_mutex *m) {
    MUTEX(m);
    return dx_errno_to_darwin(pthread_mutex_unlock(&m->host));
}
DX_FN(pthread_mutex_unlock);

static int d_pthread_mutexattr_init(struct d_mutexattr *a) {
    a->sig = SIG_MATTR;
    return dx_errno_to_darwin(pthread_mutexattr_init(&a->host));
}
DX_FN(pthread_mutexattr_init);
static int d_pthread_mutexattr_destroy(struct d_mutexattr *a) {
    a->sig = 0;
    return dx_errno_to_darwin(pthread_mutexattr_destroy(&a->host));
}
DX_FN(pthread_mutexattr_destroy);
static int d_pthread_mutexattr_settype(struct d_mutexattr *a, int type) {
    return dx_errno_to_darwin(pthread_mutexattr_settype(&a->host, host_mutex_type(type)));
}
DX_FN(pthread_mutexattr_settype);
/* PTHREAD_PROCESS_SHARED and _PRIVATE are 1 and 2 on Darwin, 1 and 0 here. */
static int d_pthread_mutexattr_setpshared(struct d_mutexattr *a, int v) {
    if (a->sig != SIG_MATTR || (v != 1 && v != 2)) return 22; /* EINVAL */
    return dx_errno_to_darwin(pthread_mutexattr_setpshared(&a->host, v == 1));
}
DX_FN(pthread_mutexattr_setpshared);
/* PTHREAD_PRIO_NONE, _INHERIT and _PROTECT have the same values on both. */
static int d_pthread_mutexattr_setprotocol(struct d_mutexattr *a, int protocol) {
    if (a->sig != SIG_MATTR) return 22;
    return dx_errno_to_darwin(pthread_mutexattr_setprotocol(&a->host, protocol));
}
DX_FN(pthread_mutexattr_setprotocol);
static int d_pthread_mutexattr_getprotocol(const struct d_mutexattr *a, int *protocol) {
    if (a->sig != SIG_MATTR) return 22;
    return dx_errno_to_darwin(pthread_mutexattr_getprotocol(&a->host, protocol));
}
DX_FN(pthread_mutexattr_getprotocol);
/* Fair or first-fit hand-over: the host's mutex has one policy. */
static int d_pthread_mutexattr_setpolicy_np(struct d_mutexattr *a, int policy) { return a->sig == SIG_MATTR ? 0 : 22; }
DX_FN(pthread_mutexattr_setpolicy_np);
static int d_pthread_mutexattr_getpshared(const struct d_mutexattr *a, int *out) {
    int shared = 0;
    if (a->sig != SIG_MATTR) return 22;
    int e = pthread_mutexattr_getpshared(&a->host, &shared);
    *out = shared ? 1 : 2;
    return dx_errno_to_darwin(e);
}
DX_FN(pthread_mutexattr_getpshared);

/* ---- condition variables --------------------------------------------- */

#define SIG_COND 0x434f4e44L /* 'COND' */
struct d_cond {
    long sig;
    pthread_cond_t *host;
};
_Static_assert(sizeof(struct d_cond) <= 48, "pthread_cond_t must fit Darwin's 48 bytes");

/* A host condition variable does not fit in Darwin's 48 bytes, so it lives on
 * the heap, which another process cannot see. One made for sharing between
 * processes is instead a sequence number in the object itself: waiters sleep
 * on it with a shared futex and a signal moves it on. */
#define SIG_COND_SHARED 0x53434e44L /* 'SCND' */
struct d_shared_cond {
    long sig;
    uint32_t sequence;
};
#define SHARED(c) (__atomic_load_n(&(c)->sig, __ATOMIC_ACQUIRE) == SIG_COND_SHARED)

static int shared_cond_wake(struct d_cond *c, int count) {
    uint32_t *sequence = &((struct d_shared_cond *)c)->sequence;
    __atomic_add_fetch(sequence, 1, __ATOMIC_SEQ_CST);
    syscall(SYS_futex, sequence, FUTEX_WAKE, count, NULL, NULL, 0);
    return 0;
}
static int shared_cond_wait(struct d_cond *c, struct d_mutex *m, const struct timespec *deadline) {
    uint32_t *sequence = &((struct d_shared_cond *)c)->sequence;
    uint32_t seen = __atomic_load_n(sequence, __ATOMIC_SEQ_CST);
    int e = pthread_mutex_unlock(&m->host);
    if (e) return dx_errno_to_darwin(e);
    long r = syscall(SYS_futex, sequence, FUTEX_WAIT_BITSET | FUTEX_CLOCK_REALTIME, seen, deadline, NULL,
                     FUTEX_BITSET_MATCH_ANY);
    e = r < 0 && errno == ETIMEDOUT ? ETIMEDOUT : 0; /* anything else is a wake-up, perhaps spurious */
    int locked = pthread_mutex_lock(&m->host);
    return dx_errno_to_darwin(locked ? locked : e);
}

static void cond_lazy(struct d_cond *c) {
    pthread_mutex_lock(&lazy_lock);
    if (c->sig != SIG_COND) {
        pthread_cond_t *h = malloc(sizeof *h);
        pthread_cond_init(h, NULL);
        c->host = h;
        __atomic_store_n(&c->sig, SIG_COND, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&lazy_lock);
}
#define COND(c) do { if (__atomic_load_n(&(c)->sig, __ATOMIC_ACQUIRE) != SIG_COND) cond_lazy(c); } while (0)

#define SIG_CATTR 0x43415454L /* 'CATT' */
struct d_condattr {
    long sig;
    int pshared; /* PTHREAD_PROCESS_SHARED is 1 on Darwin, PRIVATE 2 */
};
_Static_assert(sizeof(struct d_condattr) <= 16, "condattr");

static int d_pthread_cond_init(struct d_cond *c, const struct d_condattr *attr) {
    if (attr && attr->sig == SIG_CATTR && attr->pshared == 1) {
        ((struct d_shared_cond *)c)->sequence = 0;
        __atomic_store_n(&c->sig, SIG_COND_SHARED, __ATOMIC_RELEASE);
        return 0;
    }
    c->sig = 0;
    cond_lazy(c);
    return 0;
}
DX_FN(pthread_cond_init);
static int d_pthread_cond_destroy(struct d_cond *c) {
    if (SHARED(c)) c->sig = 0;
    if (c->sig == SIG_COND) {
        c->sig = 0;
        pthread_cond_destroy(c->host);
        free(c->host);
        c->host = NULL;
    }
    return 0;
}
DX_FN(pthread_cond_destroy);
static int d_pthread_cond_signal(struct d_cond *c) {
    if (SHARED(c)) return shared_cond_wake(c, 1);
    COND(c);
    return dx_errno_to_darwin(pthread_cond_signal(c->host));
}
DX_FN(pthread_cond_signal);
static int d_pthread_cond_broadcast(struct d_cond *c) {
    if (SHARED(c)) return shared_cond_wake(c, INT_MAX);
    COND(c);
    return dx_errno_to_darwin(pthread_cond_broadcast(c->host));
}
DX_FN(pthread_cond_broadcast);
static int d_pthread_cond_wait(struct d_cond *c, struct d_mutex *m) {
    MUTEX(m);
    if (SHARED(c)) return shared_cond_wait(c, m, NULL);
    COND(c);
    return dx_errno_to_darwin(pthread_cond_wait(c->host, &m->host));
}
DX_FN(pthread_cond_wait);
static int d_pthread_cond_timedwait(struct d_cond *c, struct d_mutex *m, const struct timespec *abs) {
    MUTEX(m);
    if (SHARED(c)) return shared_cond_wait(c, m, abs);
    COND(c);
    return dx_errno_to_darwin(pthread_cond_timedwait(c->host, &m->host, abs));
}
DX_FN(pthread_cond_timedwait);
static int d_pthread_cond_timedwait_relative_np(struct d_cond *c, struct d_mutex *m,
                                                const struct timespec *rel) {
    if (!rel) return d_pthread_cond_wait(c, m);
    if (rel->tv_sec < 0 || rel->tv_nsec < 0 || rel->tv_nsec >= 1000000000L) return 22; /* EINVAL */
    struct timespec abs;
    clock_gettime(CLOCK_REALTIME, &abs);
    if (rel->tv_sec > INT64_MAX - abs.tv_sec - 1)
        return d_pthread_cond_wait(c, m);
    abs.tv_sec += rel->tv_sec;
    abs.tv_nsec += rel->tv_nsec;
    if (abs.tv_nsec >= 1000000000L) {
        abs.tv_sec++;
        abs.tv_nsec -= 1000000000L;
    }
    return d_pthread_cond_timedwait(c, m, &abs);
}
DX_FN(pthread_cond_timedwait_relative_np);
static int d_pthread_condattr_init(struct d_condattr *a) {
    a->sig = SIG_CATTR;
    a->pshared = 2;
    return 0;
}
DX_FN(pthread_condattr_init);
static int d_pthread_condattr_getpshared(const struct d_condattr *a, int *out) {
    if (a->sig != SIG_CATTR) return 22; /* EINVAL */
    *out = a->pshared;
    return 0;
}
DX_FN(pthread_condattr_getpshared);
static int d_pthread_condattr_setpshared(struct d_condattr *a, int value) {
    if (a->sig != SIG_CATTR || (value != 1 && value != 2)) return 22;
    a->pshared = value;
    return 0;
}
DX_FN(pthread_condattr_setpshared);
static int d_pthread_condattr_destroy(struct d_condattr *a) { a->sig = 0; return 0; }
DX_FN(pthread_condattr_destroy);

/* ---- rwlock / once ---------------------------------------------------- */

#define SIG_RWLOCK 0x52574c4bL
struct d_rwlock {
    long sig;
    pthread_rwlock_t host;
};
_Static_assert(sizeof(struct d_rwlock) <= 200, "rwlock");

static void rwlock_lazy(struct d_rwlock *l) {
    pthread_mutex_lock(&lazy_lock);
    if (l->sig != SIG_RWLOCK) {
        pthread_rwlock_init(&l->host, NULL);
        __atomic_store_n(&l->sig, SIG_RWLOCK, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&lazy_lock);
}
#define RWLOCK(l) do { if (__atomic_load_n(&(l)->sig, __ATOMIC_ACQUIRE) != SIG_RWLOCK) rwlock_lazy(l); } while (0)

static int d_pthread_rwlock_init(struct d_rwlock *l, void *a) { (void)a; l->sig = 0; rwlock_lazy(l); return 0; }
DX_FN(pthread_rwlock_init);
static int d_pthread_rwlock_destroy(struct d_rwlock *l) {
    if (l->sig == SIG_RWLOCK) { l->sig = 0; pthread_rwlock_destroy(&l->host); }
    return 0;
}
DX_FN(pthread_rwlock_destroy);
static int d_pthread_rwlock_rdlock(struct d_rwlock *l) { RWLOCK(l); return dx_errno_to_darwin(pthread_rwlock_rdlock(&l->host)); }
DX_FN(pthread_rwlock_rdlock);
static int d_pthread_rwlock_wrlock(struct d_rwlock *l) { RWLOCK(l); return dx_errno_to_darwin(pthread_rwlock_wrlock(&l->host)); }
DX_FN(pthread_rwlock_wrlock);
static int d_pthread_rwlock_tryrdlock(struct d_rwlock *l) { RWLOCK(l); return dx_errno_to_darwin(pthread_rwlock_tryrdlock(&l->host)); }
DX_FN(pthread_rwlock_tryrdlock);
static int d_pthread_rwlock_trywrlock(struct d_rwlock *l) { RWLOCK(l); return dx_errno_to_darwin(pthread_rwlock_trywrlock(&l->host)); }
DX_FN(pthread_rwlock_trywrlock);
static int d_pthread_rwlock_unlock(struct d_rwlock *l) { RWLOCK(l); return dx_errno_to_darwin(pthread_rwlock_unlock(&l->host)); }
DX_FN(pthread_rwlock_unlock);

struct d_once {
    long sig;
    long state; /* 0 = not run, 1 = running, 2 = done */
};
static pthread_mutex_t once_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t once_cond = PTHREAD_COND_INITIALIZER;

static int d_pthread_once(struct d_once *o, void (*fn)(void)) {
    if (__atomic_load_n(&o->state, __ATOMIC_ACQUIRE) == 2) return 0;
    pthread_mutex_lock(&once_lock);
    while (o->state == 1) pthread_cond_wait(&once_cond, &once_lock);
    if (o->state == 0) {
        o->state = 1;
        pthread_mutex_unlock(&once_lock);
        fn();
        pthread_mutex_lock(&once_lock);
        __atomic_store_n(&o->state, 2, __ATOMIC_RELEASE);
        pthread_cond_broadcast(&once_cond);
    }
    pthread_mutex_unlock(&once_lock);
    return 0;
}
DX_FN(pthread_once);

/* ---- ulock (futex-style waits used by the Go runtime and libc++) ------ */

#define UL_OPCODE_MASK 0xff
#define UL_COMPARE_AND_WAIT 1
#define UL_UNFAIR_LOCK 2
#define UL_COMPARE_AND_WAIT_SHARED 3
#define ULF_WAKE_ALL 0x100
#define ULF_NO_ERRNO 0x01000000

static int ulock_result(uint32_t op, long r) {
    if (r >= 0) return (int)r;
    int e = dx_errno_to_darwin(errno);
    if (op & ULF_NO_ERRNO) return -e;
    dx_set_errno(e);
    return -1;
}

static int d___ulock_wait(uint32_t op, void *addr, uint64_t value, uint32_t timeout_us) {
    struct timespec ts, *tp = NULL;
    if (timeout_us) {
        ts.tv_sec = timeout_us / 1000000;
        ts.tv_nsec = (long)(timeout_us % 1000000) * 1000;
        tp = &ts;
    }
    long r = syscall(SYS_futex, addr, FUTEX_WAIT, (uint32_t)value, tp, NULL, 0);
    if (r < 0 && errno == EAGAIN) return 0; /* value already changed: not an error on Darwin */
    return ulock_result(op, r);
}
DX_FN(__ulock_wait);

static int d___ulock_wait2(uint32_t op, void *addr, uint64_t value, uint64_t timeout_ns, uint64_t v2) {
    (void)v2;
    struct timespec ts, *tp = NULL;
    if (timeout_ns) {
        ts.tv_sec = timeout_ns / 1000000000ULL;
        ts.tv_nsec = timeout_ns % 1000000000ULL;
        tp = &ts;
    }
    long r = syscall(SYS_futex, addr, FUTEX_WAIT, (uint32_t)value, tp, NULL, 0);
    if (r < 0 && errno == EAGAIN) return 0;
    return ulock_result(op, r);
}
DX_FN(__ulock_wait2);

static int d___ulock_wake(uint32_t op, void *addr, uint64_t wake_value) {
    (void)wake_value;
    long r = syscall(SYS_futex, addr, FUTEX_WAKE, (op & ULF_WAKE_ALL) ? INT32_MAX : 1, NULL, NULL, 0);
    if (r == 0) {
        /* Darwin reports ENOENT when nobody was waiting. */
        if (op & ULF_NO_ERRNO) return -2;
        dx_set_errno(2);
        return -1;
    }
    return ulock_result(op, r > 0 ? 0 : r);
}
DX_FN(__ulock_wake);

/* os_unfair_lock: a 32-bit word; implemented as a simple futex lock. */
static void d_os_unfair_lock_lock(uint32_t *l) {
    uint32_t z = 0;
    if (__atomic_compare_exchange_n(l, &z, 1, 0, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED)) return;
    for (;;) {
        uint32_t c = __atomic_exchange_n(l, 2, __ATOMIC_ACQUIRE);
        if (c == 0) return;
        syscall(SYS_futex, l, FUTEX_WAIT_PRIVATE, 2, NULL, NULL, 0);
    }
}
DX_FN(os_unfair_lock_lock);
static void d_os_unfair_lock_lock_with_options(uint32_t *l, uint32_t options) { d_os_unfair_lock_lock(l); }
DX_FN(os_unfair_lock_lock_with_options);
static int d_os_unfair_lock_trylock(uint32_t *l) {
    uint32_t z = 0;
    return __atomic_compare_exchange_n(l, &z, 1, 0, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED);
}
DX_FN(os_unfair_lock_trylock);
static void d_os_unfair_lock_unlock(uint32_t *l) {
    if (__atomic_exchange_n(l, 0, __ATOMIC_RELEASE) == 2)
        syscall(SYS_futex, l, FUTEX_WAKE_PRIVATE, 1, NULL, NULL, 0);
}
DX_FN(os_unfair_lock_unlock);
/* Ownership isn't recorded (the word holds 0/1/2), so the assertions only
 * check what they can: that the lock is held at all. */
static void d_os_unfair_lock_assert_owner(const uint32_t *l) {
    if (!__atomic_load_n(l, __ATOMIC_RELAXED)) dx_fatal("os_unfair_lock_assert_owner: lock is not held");
}
DX_FN(os_unfair_lock_assert_owner);
static void d_os_unfair_lock_assert_not_owner(const uint32_t *l) { (void)l; }
DX_FN(os_unfair_lock_assert_not_owner);
