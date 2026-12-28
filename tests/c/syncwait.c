/* Condition variables shared between processes, mach_wait_until, and the small
 * CoreServices, IOKit and character set calls media apps make. */
#include "darwin.h"

typedef struct { long opaque[8]; } mutex_t;
typedef struct { long opaque[6]; } cond_t;
typedef struct { long opaque[2]; } attr_t;
struct timespec { long tv_sec, tv_nsec; };
int pthread_mutexattr_init(attr_t *), pthread_mutexattr_setpshared(attr_t *, int), pthread_mutexattr_getpshared(attr_t *, int *);
int pthread_condattr_init(attr_t *), pthread_condattr_setpshared(attr_t *, int), pthread_condattr_getpshared(attr_t *, int *);
int pthread_mutex_init(mutex_t *, attr_t *), pthread_mutex_lock(mutex_t *), pthread_mutex_unlock(mutex_t *);
int pthread_cond_init(cond_t *, attr_t *), pthread_cond_destroy(cond_t *);
int pthread_cond_wait(cond_t *, mutex_t *), pthread_cond_signal(cond_t *), pthread_cond_broadcast(cond_t *);
int pthread_cond_timedwait_relative_np(cond_t *, mutex_t *, const struct timespec *);
void *mmap(void *, size_t, int, int, int, off_t);
int fork(void), waitpid(int, int *, int);
void _exit(int);
uint64_t mach_absolute_time(void);
int mach_wait_until(uint64_t);

#pragma pack(push, 2)
struct ae { uint32_t type; void *data; };
#pragma pack(pop)
short AECreateDesc(uint32_t, const void *, long, struct ae *), AEDisposeDesc(struct ae *), AEDuplicateDesc(struct ae *, struct ae *);
short AEGetDescData(struct ae *, void *, long), AEReplaceDescData(uint32_t, const void *, long, struct ae *);
long AEGetDescDataSize(struct ae *);
int32_t AEDeterminePermissionToAutomateTarget(struct ae *, uint32_t, uint32_t, unsigned char);
uint32_t IORegistryGetRootEntry(uint32_t), IOIteratorNext(uint32_t);
int IORegistryEntryCreateIterator(uint32_t, const char *, uint32_t, uint32_t *), IOObjectRelease(uint32_t);

struct shared { mutex_t lock; cond_t cond; int turn; };

static void test_shared_cond(void) {
    attr_t ma, ca;
    int v = 0;
    CHECK(pthread_mutexattr_init(&ma) == 0 && pthread_mutexattr_getpshared(&ma, &v) == 0 && v == 2);
    CHECK(pthread_mutexattr_setpshared(&ma, 1) == 0 && pthread_mutexattr_getpshared(&ma, &v) == 0 && v == 1);
    CHECK(pthread_mutexattr_setpshared(&ma, 7) == 22);
    CHECK(pthread_condattr_init(&ca) == 0 && pthread_condattr_getpshared(&ca, &v) == 0 && v == 2);
    CHECK(pthread_condattr_setpshared(&ca, 1) == 0 && pthread_condattr_setpshared(&ca, 7) == 22);
    CHECK(pthread_condattr_getpshared(&ca, &v) == 0 && v == 1);
    struct shared *s = mmap(NULL, sizeof *s, 3, 0x1001, -1, 0); /* MAP_SHARED | MAP_ANON */
    CHECK(s != (void *)-1 && pthread_mutex_init(&s->lock, &ma) == 0 && pthread_cond_init(&s->cond, &ca) == 0);
    int child = fork();
    for (int i = 0; i < 200; i++) {
        pthread_mutex_lock(&s->lock);
        while ((s->turn & 1) != !child) pthread_cond_wait(&s->cond, &s->lock);
        s->turn++;
        i & 1 ? pthread_cond_signal(&s->cond) : pthread_cond_broadcast(&s->cond);
        pthread_mutex_unlock(&s->lock);
    }
    if (!child) _exit(0);
    int status = 1;
    CHECK(waitpid(child, &status, 0) == child && status == 0 && s->turn == 400);
    struct timespec brief = {0, 5000000};
    pthread_mutex_lock(&s->lock);
    CHECK(pthread_cond_timedwait_relative_np(&s->cond, &s->lock, &brief) == 60); /* ETIMEDOUT */
    pthread_mutex_unlock(&s->lock);
    CHECK(pthread_cond_destroy(&s->cond) == 0);
}

int main(void) {
    test_shared_cond();
    uint64_t until = mach_absolute_time() + 3000000;
    CHECK(mach_wait_until(until) == 0 && mach_absolute_time() >= until && mach_wait_until(0) == 0);

    struct ae a, b;
    char text[8] = {0};
    CHECK(sizeof a == 12 && AECreateDesc('utf8', "hello", 5, &a) == 0 && AEGetDescDataSize(&a) == 5);
    CHECK(AEDuplicateDesc(&a, &b) == 0 && AEReplaceDescData('utf8', "bye", 3, &a) == 0);
    CHECK(AEGetDescData(&b, text, 3) == 0 && !strcmp(text, "hel") && AEGetDescDataSize(&a) == 3);
    CHECK(AEDeterminePermissionToAutomateTarget(&a, 'aevt', 'quit', 1) == -600);
    CHECK(AEDisposeDesc(&a) == 0 && AEDisposeDesc(&b) == 0 && b.type == 'null' && !b.data);
    CHECK(AECreateDesc('utf8', NULL, 5, &a) == -50);

    uint32_t iterator = 0;
    CHECK(IORegistryEntryCreateIterator(IORegistryGetRootEntry(0), "IOService", 1, &iterator) == 0 && iterator);
    CHECK(IOIteratorNext(iterator) == 0 && IOObjectRelease(iterator) == 0);
    CHECK(IORegistryEntryCreateIterator(0, "IOService", 1, &iterator) == 4);
    puts("syncwait ok");
    return 0;
}
