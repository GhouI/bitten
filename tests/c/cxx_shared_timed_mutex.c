#include "darwin.h"

struct shared_timed_mutex { unsigned long opaque[21]; };
extern void construct(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutexC1Ev");
extern void lock(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutex4lockEv");
extern void unlock(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutex6unlockEv");
extern void lock_shared(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutex11lock_sharedEv");
extern void unlock_shared(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutex13unlock_sharedEv");
extern void mutex_dtor(void *) __asm__("__ZNSt3__15mutexD2Ev");
extern void cv_dtor(void *) __asm__("__ZNSt3__118condition_variableD2Ev");

extern int pthread_create(void **, void *, void *(*)(void *), void *);
extern int pthread_join(void *, void **);

static struct shared_timed_mutex mu;
static int reader_entered, writer_entered;

static void *writer(void *arg) {
    (void)arg;
    lock(&mu);
    __atomic_store_n(&writer_entered, 1, __ATOMIC_RELEASE);
    unlock(&mu);
    return NULL;
}

static void *reader(void *arg) {
    (void)arg;
    lock_shared(&mu);
    __atomic_store_n(&reader_entered, 1, __ATOMIC_RELEASE);
    unlock_shared(&mu);
    return NULL;
}

int main(void) {
    void *t;
    construct(&mu);
    lock_shared(&mu);
    /* A second reader can complete while the first still holds the lock. */
    if (pthread_create(&t, NULL, reader, NULL) || pthread_join(t, NULL) ||
        !__atomic_load_n(&reader_entered, __ATOMIC_ACQUIRE)) return 1;
    if (pthread_create(&t, NULL, writer, NULL)) return 2;
    if (__atomic_load_n(&writer_entered, __ATOMIC_ACQUIRE)) return 3;
    unlock_shared(&mu);
    if (pthread_join(t, NULL) || !__atomic_load_n(&writer_entered, __ATOMIC_ACQUIRE)) return 4;
    cv_dtor(&mu.opaque[14]);
    cv_dtor(&mu.opaque[8]);
    mutex_dtor(&mu);
    return 0;
}
