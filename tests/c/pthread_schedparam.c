#include "darwin.h"
struct d_sched_param { int sched_priority; };
typedef struct d_thread *pthread_t;
extern pthread_t pthread_self(void);
extern int pthread_setschedparam(pthread_t, int, const struct d_sched_param *);
extern int pthread_getschedparam(pthread_t, int *, struct d_sched_param *);

int main(void) {
    pthread_t self = pthread_self();
    int previous = -1, policy = -1;
    struct d_sched_param initial = {0}, param = {0}, result = {-1};
    CHECK(pthread_getschedparam(self, &previous, &initial) == 0);
    CHECK(pthread_setschedparam(self, 1, &param) == 0);
    CHECK(pthread_getschedparam(self, &policy, &result) == 0);
    CHECK(policy == 1 && result.sched_priority == 0);
    CHECK(pthread_setschedparam(self, 0, &param) == 22);
    CHECK(pthread_setschedparam(self, 1, 0) == 22);
    CHECK(pthread_setschedparam(self, previous, &initial) == 0);
    return 0;
}
