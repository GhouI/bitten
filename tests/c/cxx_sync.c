/* Darwin libc++ std::thread (join, detach, hardware_concurrency) and
 * std::shared_timed_mutex / std::__shared_mutex_base tests. */
#include "darwin.h"

extern long sysconf(int);
extern int pthread_create(void **, const void *, void *(*)(void *), void *);
extern int pthread_join(void *, void **);
extern int usleep(unsigned);

extern unsigned hardware_concurrency(void) __asm__("__ZNSt3__16thread20hardware_concurrencyEv");
extern void thread_join(void **) __asm__("__ZNSt3__16thread4joinEv");
extern void thread_detach(void **) __asm__("__ZNSt3__16thread6detachEv");
extern void thread_dtor(void **) __asm__("__ZNSt3__16threadD1Ev");

struct shared_timed_mutex { unsigned long opaque[21]; };
extern void stm_ctor(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutexC1Ev");
extern void stm_lock(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutex4lockEv");
extern _Bool stm_try_lock(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutex8try_lockEv");
extern void stm_unlock(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutex6unlockEv");
extern void stm_lock_shared(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutex11lock_sharedEv");
extern _Bool stm_try_lock_shared(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutex15try_lock_sharedEv");
extern void stm_unlock_shared(struct shared_timed_mutex *) __asm__("__ZNSt3__118shared_timed_mutex13unlock_sharedEv");
extern void smb_ctor(struct shared_timed_mutex *) __asm__("__ZNSt3__119__shared_mutex_baseC1Ev");
extern void smb_dtor(struct shared_timed_mutex *) __asm__("__ZNSt3__119__shared_mutex_baseD1Ev");
extern _Bool smb_try_lock(struct shared_timed_mutex *) __asm__("__ZNSt3__119__shared_mutex_base8try_lockEv");
extern void smb_unlock(struct shared_timed_mutex *) __asm__("__ZNSt3__119__shared_mutex_base6unlockEv");
extern void mutex_dtor(void *) __asm__("__ZNSt3__15mutexD2Ev");
extern void cv_dtor(void *) __asm__("__ZNSt3__118condition_variableD2Ev");

extern void *assoc_vtable[] __asm__("__ZTVNSt3__117__assoc_sub_stateE");
extern void assoc_wait(void *) __asm__("__ZNSt3__117__assoc_sub_state4waitEv");
extern void assoc_make_ready(void *) __asm__("__ZNSt3__117__assoc_sub_state12__make_readyEv");
static int deferred_runs;
/* __deferred_assoc_state::__execute() stores its result, locking the state. */
static void deferred_execute(void *state) {
    deferred_runs++;
    assoc_make_ready(state);
}

static void *join_worker(void *p) {
    *(int *)p = 42;
    return NULL;
}

static void *detach_worker(void *p) {
    __atomic_store_n((int *)p, 99, __ATOMIC_RELEASE);
    return NULL;
}

static struct shared_timed_mutex mu;
static int reader_entered, writer_entered;

static void *writer(void *arg) {
    (void)arg;
    stm_lock(&mu);
    __atomic_store_n(&writer_entered, 1, __ATOMIC_RELEASE);
    stm_unlock(&mu);
    return NULL;
}

static void *reader(void *arg) {
    (void)arg;
    stm_lock_shared(&mu);
    __atomic_store_n(&reader_entered, 1, __ATOMIC_RELEASE);
    stm_unlock_shared(&mu);
    return NULL;
}

int main(void) {
    /* hardware_concurrency matches Darwin _SC_NPROCESSORS_ONLN (58) */
    long online = sysconf(58);
    CHECK(online >= 1 && hardware_concurrency() == (unsigned)online);

    /* std::thread::join on Darwin dx_thread* handle */
    int joined_val = 0;
    void *th = NULL;
    CHECK(pthread_create(&th, NULL, join_worker, &joined_val) == 0 && th);
    thread_join(&th);
    CHECK(th == NULL && joined_val == 42);
    thread_dtor(&th);

    /* std::thread::detach on Darwin dx_thread* handle */
    int detached_val = 0;
    CHECK(pthread_create(&th, NULL, detach_worker, &detached_val) == 0 && th);
    thread_detach(&th);
    CHECK(th == NULL);
    for (int i = 0; i < 200 && !__atomic_load_n(&detached_val, __ATOMIC_ACQUIRE); i++)
        usleep(1000);
    CHECK(__atomic_load_n(&detached_val, __ATOMIC_ACQUIRE) == 99);

    /* shared_timed_mutex: readers, writer exclusion, try_lock/try_lock_shared, inline dtor ABI */
    stm_ctor(&mu);
    CHECK(stm_try_lock(&mu) == 1);
    CHECK(stm_try_lock(&mu) == 0);
    CHECK(stm_try_lock_shared(&mu) == 0);
    stm_unlock(&mu);

    stm_lock_shared(&mu);
    CHECK(stm_try_lock(&mu) == 0);
    CHECK(stm_try_lock_shared(&mu) == 1);
    stm_unlock_shared(&mu);

    void *t = NULL;
    CHECK(pthread_create(&t, NULL, reader, NULL) == 0 && pthread_join(t, NULL) == 0);
    CHECK(__atomic_load_n(&reader_entered, __ATOMIC_ACQUIRE) == 1);

    CHECK(pthread_create(&t, NULL, writer, NULL) == 0);
    usleep(5000);
    CHECK(__atomic_load_n(&writer_entered, __ATOMIC_ACQUIRE) == 0);
    stm_unlock_shared(&mu);
    CHECK(pthread_join(t, NULL) == 0);
    CHECK(__atomic_load_n(&writer_entered, __ATOMIC_ACQUIRE) == 1);

    /* Inline ~shared_timed_mutex() destroys gate2 (0x70), gate1 (0x40), mut (0x00) */
    cv_dtor(&mu.opaque[14]);
    cv_dtor(&mu.opaque[8]);
    mutex_dtor(&mu);

    /* __shared_mutex_base shares the same layout and operations */
    struct shared_timed_mutex base_mu;
    smb_ctor(&base_mu);
    CHECK(smb_try_lock(&base_mu) == 1);
    CHECK(smb_try_lock(&base_mu) == 0);
    smb_unlock(&base_mu);
    smb_dtor(&base_mu);

    /* Waiting on std::async(launch::deferred) runs it without self-deadlock */
    void *vt[7];
    memcpy(vt, assoc_vtable, sizeof vt);
    vt[5] = (void *)deferred_execute;
    void *state[18] = { &vt[2] };
    *(unsigned *)((char *)state + 0x88) = 8; /* deferred */
    assoc_wait(state);
    assoc_wait(state);
    CHECK(deferred_runs == 1);
    cv_dtor((char *)state + 0x58);
    mutex_dtor((char *)state + 0x18);

    puts("cxx sync ok");
    return 0;
}
