/* Process-local Mach semaphores (semaphore_create, semaphore_destroy,
 * semaphore_signal, semaphore_signal_all, semaphore_wait, semaphore_timedwait,
 * semaphore_wait_signal, semaphore_timedwait_signal).
 * Synchronization only: no Mach port rights or inter-task transfer. */
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <time.h>

#include "dx.h"

enum {
    D_KERN_SUCCESS = 0,
    D_KERN_INVALID_ARGUMENT = 4,
    D_KERN_RESOURCE_SHORTAGE = 6,
    D_KERN_INVALID_POLICY = 28,
    D_KERN_TERMINATED = 37,
    D_KERN_OPERATION_TIMED_OUT = 49,
};

enum {
    D_SYNC_POLICY_FIFO = 0,
    D_SYNC_POLICY_LIFO = 2,
};

struct d_mach_timespec {
    uint32_t tv_sec;
    int32_t tv_nsec;
};
_Static_assert(sizeof(struct d_mach_timespec) == 8, "Darwin mach_timespec_t is 8 bytes");

struct semaphore_waiter {
    struct semaphore_waiter *next;
    bool granted;
};

struct semaphore {
    struct semaphore *next;
    uint32_t name;
    int policy;
    int count;
    unsigned waiting;
    bool destroyed;
    pthread_cond_t changed;
    struct semaphore_waiter *head, *tail;
};

static pthread_mutex_t semaphore_lock = PTHREAD_MUTEX_INITIALIZER;
static struct semaphore *semaphores;
static uint32_t next_semaphore = 0x40000000;

static struct semaphore *find_semaphore(uint32_t name) {
    for (struct semaphore *s = semaphores; s; s = s->next)
        if (s->name == name) return s;
    return NULL;
}

static bool self_task(uint32_t task) {
    const uint32_t *self = dx_registry_lookup("_mach_task_self_");
    return self && task == *self;
}

static void reclaim(struct semaphore *s) {
    if (s->destroyed && !s->waiting) {
        pthread_cond_destroy(&s->changed);
        free(s);
    }
}

static void enqueue_waiter(struct semaphore *s, struct semaphore_waiter *w) {
    if (s->policy == D_SYNC_POLICY_LIFO) {
        w->next = s->head;
        s->head = w;
        if (!s->tail) s->tail = w;
    } else {
        w->next = NULL;
        if (s->tail) s->tail->next = w;
        else s->head = w;
        s->tail = w;
    }
}

static void unlink_waiter(struct semaphore *s, struct semaphore_waiter *w) {
    struct semaphore_waiter *previous = NULL;
    struct semaphore_waiter **link = &s->head;
    while (*link && *link != w) {
        previous = *link;
        link = &previous->next;
    }
    if (*link) *link = w->next;
    if (s->tail == w) s->tail = previous;
    w->next = NULL;
}

static int grant_next(struct semaphore *s) {
    if (s->head) {
        struct semaphore_waiter *next = s->head;
        s->head = next->next;
        if (!s->head) s->tail = NULL;
        next->next = NULL;
        next->granted = true;
        pthread_cond_broadcast(&s->changed);
        return D_KERN_SUCCESS;
    }
    if (s->count == INT_MAX) return D_KERN_RESOURCE_SHORTAGE;
    s->count++;
    return D_KERN_SUCCESS;
}

static int d_semaphore_create(uint32_t task, uint32_t *name, int policy, int count) {
    if (!self_task(task) || !name || count < 0) return D_KERN_INVALID_ARGUMENT;
    if (policy != D_SYNC_POLICY_FIFO && policy != D_SYNC_POLICY_LIFO)
        return D_KERN_INVALID_POLICY;
    struct semaphore *s = calloc(1, sizeof *s);
    if (!s) return D_KERN_RESOURCE_SHORTAGE;
    pthread_condattr_t cattr;
    if (pthread_condattr_init(&cattr) != 0) {
        free(s);
        return D_KERN_RESOURCE_SHORTAGE;
    }
    pthread_condattr_setclock(&cattr, CLOCK_MONOTONIC);
    int cr = pthread_cond_init(&s->changed, &cattr);
    pthread_condattr_destroy(&cattr);
    if (cr != 0) {
        free(s);
        return D_KERN_RESOURCE_SHORTAGE;
    }
    pthread_mutex_lock(&semaphore_lock);
    if (next_semaphore >= 0x80000000) {
        pthread_mutex_unlock(&semaphore_lock);
        pthread_cond_destroy(&s->changed);
        free(s);
        return D_KERN_RESOURCE_SHORTAGE;
    }
    s->name = next_semaphore++;
    s->policy = policy;
    s->count = count;
    s->next = semaphores;
    semaphores = s;
    *name = s->name;
    pthread_mutex_unlock(&semaphore_lock);
    return D_KERN_SUCCESS;
}
DX_FN(semaphore_create);

static int d_semaphore_destroy(uint32_t task, uint32_t name) {
    if (!self_task(task)) return D_KERN_INVALID_ARGUMENT;
    pthread_mutex_lock(&semaphore_lock);
    struct semaphore **link = &semaphores;
    while (*link && (*link)->name != name) link = &(*link)->next;
    struct semaphore *s = *link;
    if (!s) {
        pthread_mutex_unlock(&semaphore_lock);
        return D_KERN_INVALID_ARGUMENT;
    }
    *link = s->next;
    s->destroyed = true;
    s->head = s->tail = NULL;
    pthread_cond_broadcast(&s->changed);
    reclaim(s);
    pthread_mutex_unlock(&semaphore_lock);
    return D_KERN_SUCCESS;
}
DX_FN(semaphore_destroy);

static int d_semaphore_signal(uint32_t name) {
    pthread_mutex_lock(&semaphore_lock);
    struct semaphore *s = find_semaphore(name);
    int result = s ? grant_next(s) : D_KERN_INVALID_ARGUMENT;
    pthread_mutex_unlock(&semaphore_lock);
    return result;
}
DX_FN(semaphore_signal);

static int d_semaphore_signal_all(uint32_t name) {
    pthread_mutex_lock(&semaphore_lock);
    struct semaphore *s = find_semaphore(name);
    if (!s) {
        pthread_mutex_unlock(&semaphore_lock);
        return D_KERN_INVALID_ARGUMENT;
    }
    if (s->head) {
        struct semaphore_waiter *w = s->head;
        s->head = s->tail = NULL;
        while (w) {
            struct semaphore_waiter *next = w->next;
            w->next = NULL;
            w->granted = true;
            w = next;
        }
        pthread_cond_broadcast(&s->changed);
    }
    pthread_mutex_unlock(&semaphore_lock);
    return D_KERN_SUCCESS;
}
DX_FN(semaphore_signal_all);

struct wait_cleanup {
    struct semaphore *s;
    struct semaphore_waiter *waiter;
};

static void semaphore_wait_cancelled(void *arg) {
    struct wait_cleanup *cleanup = arg;
    struct semaphore *s = cleanup->s;
    struct semaphore_waiter *waiter = cleanup->waiter;
    if (waiter->granted) {
        if (!s->destroyed) grant_next(s);
    } else {
        unlink_waiter(s, waiter);
    }
    s->waiting--;
    reclaim(s);
    pthread_mutex_unlock(&semaphore_lock);
}

static bool valid_mach_timespec(struct d_mach_timespec t) {
    return t.tv_nsec >= 0 && t.tv_nsec < 1000000000;
}

static int wait_block_locked(struct semaphore *s, const struct timespec *deadline) {
    struct semaphore_waiter waiter = {0};
    enqueue_waiter(s, &waiter);
    s->waiting++;
    struct wait_cleanup cleanup = { s, &waiter };
    int result;
    pthread_cleanup_push(semaphore_wait_cancelled, &cleanup);
    while (!waiter.granted && !s->destroyed) {
        int wr = deadline
            ? pthread_cond_timedwait(&s->changed, &semaphore_lock, deadline)
            : pthread_cond_wait(&s->changed, &semaphore_lock);
        if (wr == ETIMEDOUT) break;
    }
    if (waiter.granted) {
        result = D_KERN_SUCCESS;
    } else if (s->destroyed) {
        result = D_KERN_TERMINATED;
    } else {
        unlink_waiter(s, &waiter);
        result = D_KERN_OPERATION_TIMED_OUT;
    }
    pthread_cleanup_pop(0);
    s->waiting--;
    reclaim(s);
    pthread_mutex_unlock(&semaphore_lock);
    return result;
}

/* Expects semaphore_lock to be held; always unlocks before returning. */
static int wait_locked(struct semaphore *s, bool timed, struct d_mach_timespec rel) {
    if (s->count > 0) {
        s->count--;
        pthread_mutex_unlock(&semaphore_lock);
        return D_KERN_SUCCESS;
    }
    if (timed && rel.tv_sec == 0 && rel.tv_nsec == 0) {
        pthread_mutex_unlock(&semaphore_lock);
        return D_KERN_OPERATION_TIMED_OUT;
    }
    struct timespec deadline = {0};
    const struct timespec *dp = NULL;
    if (timed) {
        clock_gettime(CLOCK_MONOTONIC, &deadline);
        if ((uint64_t)rel.tv_sec <= (uint64_t)(INT64_MAX - deadline.tv_sec - 1)) {
            deadline.tv_sec += (time_t)rel.tv_sec;
            deadline.tv_nsec += rel.tv_nsec;
            if (deadline.tv_nsec >= 1000000000L) {
                deadline.tv_sec++;
                deadline.tv_nsec -= 1000000000L;
            }
            dp = &deadline;
        }
    }
    return wait_block_locked(s, dp);
}

static int d_semaphore_wait(uint32_t name) {
    pthread_mutex_lock(&semaphore_lock);
    struct semaphore *s = find_semaphore(name);
    if (!s) {
        pthread_mutex_unlock(&semaphore_lock);
        return D_KERN_INVALID_ARGUMENT;
    }
    return wait_locked(s, false, (struct d_mach_timespec){0, 0});
}
DX_FN(semaphore_wait);

static int d_semaphore_timedwait(uint32_t name, struct d_mach_timespec wait_time) {
    if (!valid_mach_timespec(wait_time)) return D_KERN_INVALID_ARGUMENT;
    pthread_mutex_lock(&semaphore_lock);
    struct semaphore *s = find_semaphore(name);
    if (!s) {
        pthread_mutex_unlock(&semaphore_lock);
        return D_KERN_INVALID_ARGUMENT;
    }
    return wait_locked(s, true, wait_time);
}
DX_FN(semaphore_timedwait);

static int d_semaphore_wait_signal(uint32_t wait_sem, uint32_t signal_sem) {
    pthread_mutex_lock(&semaphore_lock);
    struct semaphore *ws = find_semaphore(wait_sem);
    struct semaphore *ss = find_semaphore(signal_sem);
    if (!ws || !ss) {
        pthread_mutex_unlock(&semaphore_lock);
        return D_KERN_INVALID_ARGUMENT;
    }
    int sr = grant_next(ss);
    if (sr != D_KERN_SUCCESS) {
        pthread_mutex_unlock(&semaphore_lock);
        return sr;
    }
    return wait_locked(ws, false, (struct d_mach_timespec){0, 0});
}
DX_FN(semaphore_wait_signal);

static int d_semaphore_timedwait_signal(uint32_t wait_sem, uint32_t signal_sem,
                                        struct d_mach_timespec wait_time) {
    if (!valid_mach_timespec(wait_time)) return D_KERN_INVALID_ARGUMENT;
    pthread_mutex_lock(&semaphore_lock);
    struct semaphore *ws = find_semaphore(wait_sem);
    struct semaphore *ss = find_semaphore(signal_sem);
    if (!ws || !ss) {
        pthread_mutex_unlock(&semaphore_lock);
        return D_KERN_INVALID_ARGUMENT;
    }
    int sr = grant_next(ss);
    if (sr != D_KERN_SUCCESS) {
        pthread_mutex_unlock(&semaphore_lock);
        return sr;
    }
    return wait_locked(ws, true, wait_time);
}
DX_FN(semaphore_timedwait_signal);
