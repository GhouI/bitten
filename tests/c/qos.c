/* A thread's quality of service: the main thread's, what a thread asked for
 * or was made with, and that of the queue whose block it runs. And memory
 * copied by the kernel. */
#include "darwin.h"

typedef void *pthread_t, *queue_t;
int pthread_create(pthread_t *, const void *, void *(*)(void *), void *), pthread_join(pthread_t, void **);
pthread_t pthread_self(void);
int pthread_attr_init(void *), pthread_attr_destroy(void *);
int pthread_attr_set_qos_class_np(void *, unsigned, int), pthread_attr_get_qos_class_np(void *, unsigned *, int *);
int pthread_set_qos_class_self_np(unsigned, int), pthread_get_qos_class_np(pthread_t, unsigned *, int *);
unsigned qos_class_self(void), qos_class_main(void);
queue_t dispatch_get_global_queue(long, unsigned long), dispatch_queue_create(const char *, void *);
void *dispatch_queue_attr_make_with_qos_class(void *, unsigned, int);
void *dispatch_semaphore_create(long);
long dispatch_semaphore_wait(void *, uint64_t), dispatch_semaphore_signal(void *);
void dispatch_async_f(queue_t, void *, void (*)(void *));
extern unsigned mach_task_self_;
int vm_copy(unsigned, uint64_t, uint64_t, uint64_t);

enum { INTERACTIVE = 0x21, INITIATED = 0x19, DEFAULT = 0x15, UTILITY = 0x11, BACKGROUND = 0x09 };
static void *mine(void *change) {
    if (change && pthread_set_qos_class_self_np(BACKGROUND, 0)) return 0;
    return (void *)(long)qos_class_self();
}
static void *done;
static unsigned seen;
static void look(void *unused) {
    seen = qos_class_self();
    dispatch_semaphore_signal(done);
}
static unsigned on(queue_t queue) {
    dispatch_async_f(queue, 0, look);
    dispatch_semaphore_wait(done, ~0ull);
    return seen;
}

int main(void) {
    CHECK(qos_class_self() == INTERACTIVE && qos_class_main() == INTERACTIVE);
    pthread_t t;
    void *result;
    CHECK(!pthread_create(&t, 0, mine, 0) && !pthread_join(t, &result) && (long)result == DEFAULT);
    CHECK(!pthread_create(&t, 0, mine, &t) && !pthread_join(t, &result) && (long)result == BACKGROUND);

    long attr[8];
    unsigned qos = 1;
    int relative = 1;
    CHECK(!pthread_attr_init(attr) && !pthread_attr_get_qos_class_np(attr, &qos, &relative) && qos == 0 && relative == 0);
    CHECK(pthread_attr_set_qos_class_np(attr, 0x20, 0) == 22 && pthread_attr_set_qos_class_np(attr, UTILITY, 1) == 22);
    CHECK(!pthread_attr_set_qos_class_np(attr, UTILITY, -3));
    CHECK(!pthread_attr_get_qos_class_np(attr, &qos, &relative) && qos == UTILITY && relative == -3);
    CHECK(!pthread_create(&t, attr, mine, 0) && !pthread_join(t, &result) && (long)result == UTILITY && !pthread_attr_destroy(attr));

    CHECK(!pthread_set_qos_class_self_np(INITIATED, -1) && pthread_set_qos_class_self_np(3, 0) == 22);
    CHECK(!pthread_get_qos_class_np(pthread_self(), &qos, &relative) && qos == INITIATED && relative == -1);

    done = dispatch_semaphore_create(0);
    CHECK(on(dispatch_get_global_queue(BACKGROUND, 0)) == BACKGROUND);
    CHECK(on(dispatch_queue_create("one", dispatch_queue_attr_make_with_qos_class(0, UTILITY, 0))) == UTILITY);
    CHECK(on(dispatch_queue_create("two", 0)) == DEFAULT);

    char from[64] = "copied", to[64] = "";
    CHECK(!vm_copy(mach_task_self_, (uint64_t)from, sizeof from, (uint64_t)to) && !strcmp(to, "copied"));
    CHECK(vm_copy(mach_task_self_, 16, 8, (uint64_t)to) == 1);
    puts("qos ok");
    return 0;
}
