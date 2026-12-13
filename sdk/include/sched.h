/* bitten SDK: <sched.h>. */
#ifndef BITTEN_SCHED_H
#define BITTEN_SCHED_H
#include <sys/_types.h>
#define SCHED_OTHER 1
#define SCHED_RR 2
#define SCHED_FIFO 4
struct sched_param {
    int sched_priority;
    char __opaque[4];
};
__BEGIN_DECLS
int sched_yield(void);
int sched_get_priority_min(int);
int sched_get_priority_max(int);
__END_DECLS
#endif
