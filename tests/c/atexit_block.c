/* Darwin block-based atexit_b: capture copy/release, LIFO ordering, thread safety. */
#include "darwin.h"

typedef void *pthread_t;
int pthread_create(pthread_t *, void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);
int atexit(void (*)(void));
int atexit_b(void (^)(void));
void _exit(int) __attribute__((noreturn));

static int seq[8];
static int seq_pos;
static int thread_hits;

static void record(int v) {
    if (seq_pos < 8) seq[seq_pos++] = v;
}

static void verify(void) {
    /* Expected LIFO order for main-thread registrations: 4, 3, 2, 1 */
    if (seq_pos != 4 || seq[0] != 4 || seq[1] != 3 || seq[2] != 2 || seq[3] != 1) {
        printf("FAIL atexit_b order: n=%d [%d,%d,%d,%d]\n",
               seq_pos, seq[0], seq[1], seq[2], seq[3]);
        _exit(1);
    }
    if (thread_hits != 4) {
        printf("FAIL atexit_b thread_hits=%d\n", thread_hits);
        _exit(1);
    }
    puts("atexit block ok");
}

static void fn_step3(void) { record(3); }

static void register_handlers(int captured_a, int captured_b) {
    CHECK(atexit(verify) == 0);
    /* Global block (no captures) -> runs last among steps (value 1) */
    CHECK(atexit_b(^{ record(1); }) == 0);
    /* Stack block with capture -> runs third (value 2) */
    CHECK(atexit_b(^{ record(captured_a); }) == 0);
    /* Interleaved C atexit -> runs second (value 3) */
    CHECK(atexit(fn_step3) == 0);
    /* Stack block with capture -> runs first (value 4) */
    CHECK(atexit_b(^{ record(captured_b); }) == 0);
}

static void *reg_worker(void *arg) {
    int delta = (int)(long)arg;
    CHECK(atexit_b(^{ __atomic_fetch_add(&thread_hits, delta, __ATOMIC_SEQ_CST); }) == 0);
    return NULL;
}

int main(void) {
    errno = 0;
    CHECK(atexit_b(NULL) == -1 && errno == 22);

    register_handlers(2, 4);

    pthread_t ts[4];
    for (int i = 0; i < 4; i++) CHECK(pthread_create(&ts[i], NULL, reg_worker, (void *)1L) == 0);
    for (int i = 0; i < 4; i++) CHECK(pthread_join(ts[i], NULL) == 0);
    return 0;
}
