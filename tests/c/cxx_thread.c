#include "darwin.h"

int pthread_create(void **, const void *, void *(*)(void *), void *);
void join(void **) __asm__("__ZNSt3__16thread4joinEv");

static void *worker(void *p) {
    *(int *)p = 42;
    return NULL;
}

int main(void) {
    int result = 0;
    void *thread = NULL;
    CHECK(pthread_create(&thread, NULL, worker, &result) == 0 && thread);
    join(&thread);
    CHECK(thread == NULL && result == 42);
    puts("libc++ thread join ok");
    return 0;
}
