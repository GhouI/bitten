/* POSIX thread scheduling with Darwin policy/struct translation. */
#include "darwin.h"

struct d_sched_param { int sched_priority; char opaque[4]; };
typedef struct d_thread *pthread_t;
typedef struct { long sig; char opaque[56]; } pthread_attr_t;

pthread_t pthread_self(void);
int pthread_create(pthread_t *, const pthread_attr_t *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
int pthread_setschedparam(pthread_t, int, const struct d_sched_param *);
int pthread_getschedparam(pthread_t, int *, struct d_sched_param *);
int sched_get_priority_min(int);
int sched_get_priority_max(int);
int pthread_attr_init(pthread_attr_t *);
int pthread_attr_destroy(pthread_attr_t *);
int pthread_attr_setschedpolicy(pthread_attr_t *, int);
int pthread_attr_getschedpolicy(const pthread_attr_t *, int *);
int pthread_attr_setschedparam(pthread_attr_t *, const struct d_sched_param *);
int pthread_attr_getschedparam(const pthread_attr_t *, struct d_sched_param *);
int pthread_attr_setinheritsched(pthread_attr_t *, int);
int pthread_attr_getinheritsched(const pthread_attr_t *, int *);

enum { D_SCHED_OTHER = 1, D_SCHED_RR = 2, D_SCHED_FIFO = 4 };
enum { D_INHERIT_SCHED = 1, D_EXPLICIT_SCHED = 2 };

static void *child(void *arg) {
    (void)arg;
    int pol = -1;
    struct d_sched_param p = {-1, {0}};
    CHECK(pthread_getschedparam(pthread_self(), &pol, &p) == 0);
    CHECK(pol == D_SCHED_OTHER && p.sched_priority == 0);
    return NULL;
}

int usleep(unsigned);
static int release_rt;
static void *rt_child(void *arg) {
    while (!__atomic_load_n(&release_rt, __ATOMIC_ACQUIRE)) usleep(1000);
    return arg;
}

int main(void) {
    CHECK(sizeof(struct d_sched_param) == 8);

    /* Priority ranges for Darwin policy values */
    int min_other = sched_get_priority_min(D_SCHED_OTHER);
    int max_other = sched_get_priority_max(D_SCHED_OTHER);
    CHECK(min_other >= 0 && max_other >= min_other);
    int min_rr = sched_get_priority_min(D_SCHED_RR);
    int max_rr = sched_get_priority_max(D_SCHED_RR);
    CHECK(min_rr > 0 && max_rr > min_rr);
    int min_fifo = sched_get_priority_min(D_SCHED_FIFO);
    int max_fifo = sched_get_priority_max(D_SCHED_FIFO);
    CHECK(min_fifo > 0 && max_fifo > min_fifo);

    /* Linux SCHED_OTHER (0) is invalid on Darwin */
    errno = 0;
    CHECK(sched_get_priority_min(0) == -1 && errno == 22);
    errno = 0;
    CHECK(sched_get_priority_max(99) == -1 && errno == 22);

    /* Self get/set scheduling parameters */
    pthread_t self = pthread_self();
    int previous = -1, policy = -1;
    struct d_sched_param initial = {0, {0}}, param = {min_other, {0}}, result = {-1, {1, 2, 3, 4}};
    CHECK(pthread_getschedparam(self, &previous, &initial) == 0);
    CHECK(pthread_setschedparam(self, D_SCHED_OTHER, &param) == 0);
    CHECK(pthread_getschedparam(self, &policy, &result) == 0);
    CHECK(policy == D_SCHED_OTHER && result.sched_priority == min_other);
    CHECK(pthread_setschedparam(self, 0, &param) == 22);
    CHECK(pthread_setschedparam(self, D_SCHED_OTHER, 0) == 22);
    CHECK(pthread_setschedparam(NULL, D_SCHED_OTHER, &param) == 3);
    CHECK(pthread_setschedparam(self, previous, &initial) == 0);

    /* Thread attributes scheduling round-trip */
    pthread_attr_t attr;
    CHECK(pthread_attr_init(&attr) == 0);
    int inh = -1, apol = -1;
    struct d_sched_param ap = {-1, {0}};
    CHECK(pthread_attr_setinheritsched(&attr, D_EXPLICIT_SCHED) == 0);
    CHECK(pthread_attr_getinheritsched(&attr, &inh) == 0 && inh == D_EXPLICIT_SCHED);
    CHECK(pthread_attr_setinheritsched(&attr, 0) == 22);
    CHECK(pthread_attr_setschedpolicy(&attr, D_SCHED_OTHER) == 0);
    CHECK(pthread_attr_getschedpolicy(&attr, &apol) == 0 && apol == D_SCHED_OTHER);
    CHECK(pthread_attr_setschedpolicy(&attr, 0) == 22);
    CHECK(pthread_attr_setschedparam(&attr, &param) == 0);
    CHECK(pthread_attr_getschedparam(&attr, &ap) == 0 && ap.sched_priority == min_other);

    pthread_t t;
    CHECK(pthread_create(&t, &attr, child, NULL) == 0);
    CHECK(pthread_join(t, NULL) == 0);

    /* Real-time scheduling needs no privilege on Darwin. */
    struct d_sched_param rt = {min_rr, {0}};
    CHECK(pthread_attr_setschedpolicy(&attr, D_SCHED_RR) == 0);
    CHECK(pthread_attr_setschedparam(&attr, &rt) == 0);
    CHECK(pthread_create(&t, &attr, rt_child, NULL) == 0);
    CHECK(pthread_setschedparam(t, D_SCHED_RR, &rt) == 0);
    __atomic_store_n(&release_rt, 1, __ATOMIC_RELEASE);
    CHECK(pthread_join(t, NULL) == 0);
    CHECK(pthread_attr_getinheritsched(&attr, &inh) == 0 && inh == D_EXPLICIT_SCHED);
    CHECK(pthread_attr_destroy(&attr) == 0);

    puts("pthread schedparam ok");
    return 0;
}
