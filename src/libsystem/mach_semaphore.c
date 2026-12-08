/* Process-local Mach semaphore names for Darwin clients such as VLC.
 * This is synchronization only: no Mach ports or task rights are created. */
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>

#include "dx.h"

enum { kern_invalid_argument = 4, kern_resource_shortage = 6,
       kern_invalid_policy = 28, kern_terminated = 37 };

struct semaphore_waiter {
    struct semaphore_waiter *next;
    bool granted;
};
struct semaphore {
    struct semaphore *next;
    uint32_t name;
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

static void grant_next(struct semaphore *s) {
    if (s->head) {
        struct semaphore_waiter *next = s->head;
        s->head = next->next;
        if (!s->head) s->tail = NULL;
        next->granted = true;
        pthread_cond_broadcast(&s->changed);
    } else if (s->count < INT_MAX) {
        s->count++;
    }
}

static int d_semaphore_create(uint32_t task, uint32_t *name, int policy, int count) {
    if (!self_task(task) || !name || count < 0) return kern_invalid_argument;
    if (policy != 0) return kern_invalid_policy; /* SYNC_POLICY_FIFO */
    struct semaphore *s = calloc(1, sizeof *s);
    if (!s) return kern_resource_shortage;
    if (pthread_cond_init(&s->changed, NULL) != 0) { free(s); return kern_resource_shortage; }
    pthread_mutex_lock(&semaphore_lock);
    if (next_semaphore >= 0x80000000) {
        pthread_mutex_unlock(&semaphore_lock);
        pthread_cond_destroy(&s->changed);
        free(s);
        return kern_resource_shortage;
    }
    s->name = next_semaphore++;
    s->count = count;
    s->next = semaphores;
    semaphores = s;
    *name = s->name;
    pthread_mutex_unlock(&semaphore_lock);
    return 0;
}
DX_FN(semaphore_create);

static int d_semaphore_destroy(uint32_t task, uint32_t name) {
    if (!self_task(task)) return kern_invalid_argument;
    pthread_mutex_lock(&semaphore_lock);
    struct semaphore **link = &semaphores;
    while (*link && (*link)->name != name) link = &(*link)->next;
    struct semaphore *s = *link;
    if (!s) { pthread_mutex_unlock(&semaphore_lock); return kern_invalid_argument; }
    *link = s->next;
    s->destroyed = true;
    s->head = s->tail = NULL;
    pthread_cond_broadcast(&s->changed);
    reclaim(s);
    pthread_mutex_unlock(&semaphore_lock);
    return 0;
}
DX_FN(semaphore_destroy);

static int d_semaphore_signal(uint32_t name) {
    pthread_mutex_lock(&semaphore_lock);
    struct semaphore *s = find_semaphore(name);
    int result = !s ? kern_invalid_argument : s->count == INT_MAX ? kern_resource_shortage : 0;
    if (!result) grant_next(s);
    pthread_mutex_unlock(&semaphore_lock);
    return result;
}
DX_FN(semaphore_signal);

struct wait_cleanup { struct semaphore *s; struct semaphore_waiter *waiter; };

static void semaphore_wait_cancelled(void *arg) {
    struct wait_cleanup *cleanup = arg;
    struct semaphore *s = cleanup->s;
    struct semaphore_waiter *waiter = cleanup->waiter;
    if (waiter->granted) {
        if (!s->destroyed) grant_next(s);
    } else {
        struct semaphore_waiter *previous = NULL;
        struct semaphore_waiter **link = &s->head;
        while (*link && *link != waiter) { previous = *link; link = &previous->next; }
        if (*link) *link = waiter->next;
        if (s->tail == waiter) s->tail = previous;
    }
    s->waiting--;
    reclaim(s);
    pthread_mutex_unlock(&semaphore_lock);
}

static int d_semaphore_wait(uint32_t name) {
    pthread_mutex_lock(&semaphore_lock);
    struct semaphore *s = find_semaphore(name);
    if (!s) { pthread_mutex_unlock(&semaphore_lock); return kern_invalid_argument; }
    if (s->count > 0) {
        s->count--;
        pthread_mutex_unlock(&semaphore_lock);
        return 0;
    }
    struct semaphore_waiter waiter = {0};
    if (s->tail) s->tail->next = &waiter;
    else s->head = &waiter;
    s->tail = &waiter;
    s->waiting++;
    struct wait_cleanup cleanup = { s, &waiter };
    int result;
    pthread_cleanup_push(semaphore_wait_cancelled, &cleanup);
    while (!waiter.granted && !s->destroyed) pthread_cond_wait(&s->changed, &semaphore_lock);
    result = waiter.granted ? 0 : kern_terminated;
    pthread_cleanup_pop(0);
    s->waiting--;
    reclaim(s);
    pthread_mutex_unlock(&semaphore_lock);
    return result;
}
DX_FN(semaphore_wait);
