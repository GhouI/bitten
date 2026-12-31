// Driver for async_exceptions.swift: an exception that an async function
// raises reaches the @catch around the job, backtraces go on past async
// frames, and one that nobody catches is reported.
#include "darwin.h"

void swl_catch(void), swl_uncaught(void);
void dispatch_main(void) __attribute__((noreturn));
int fork(void), waitpid(int, int *, int), pipe(int *), dup2(int, int), close(int);
long read(int, void *, unsigned long);
char *strstr(const char *, const char *);
int backtrace(void **, int);
struct _Unwind_Context;
int _Unwind_Backtrace(int (*)(struct _Unwind_Context *, void *), void *);
unsigned long _Unwind_GetIP(struct _Unwind_Context *);

void swl_check(int ok, long line) {
    if (!ok) {
        printf("check failed: async_exceptions.swift:%ld\n", line);
        exit(1);
    }
}
void swl_done(void) {
    puts("swift concurrency: exceptions ok");
    exit(0);
}

static volatile long seed = 40;
static unsigned long try_start;
/* 0 when the body returns, 1 when what it raised was caught and the
 * registers this function keeps across the call came back, else 2. */
__attribute__((noinline)) long swl_try(void (^body)(void)) {
    long a = seed + 1, b = seed * 3, c = seed - 7, d = seed ^ 9, raised = 0;
    try_start = (unsigned long)swl_try;
    @try {
        body();
    } @catch (id e) {
        raised = 1;
    }
    if (a + b + c + d != 41 + 120 + 33 + 33) raised = 2;
    return raised;
}
static int in_try(unsigned long pc) { return pc > try_start && pc < try_start + 0x400; }
static int visit(struct _Unwind_Context *context, void *found) {
    if (in_try(_Unwind_GetIP(context))) *(int *)found = 1;
    return 0;
}
/* Which walks up the stack come to swl_try: 1 backtrace's, 2 the unwinder's. */
long swl_sees_try(void) {
    void *pc[128];
    int n = backtrace(pc, 128), unwound = 0;
    long seen = 0;
    for (int i = 0; i < n; i++) seen |= in_try((unsigned long)pc[i]);
    _Unwind_Backtrace(visit, &unwound);
    return seen | unwound << 1;
}

int main(void) {
    int ends[2], status = 0;
    if (pipe(ends)) return 1;
    int child = fork();
    if (!child) {
        dup2(ends[1], 2);
        swl_uncaught();
        dispatch_main();
    }
    close(ends[1]);
    static char said[65536];
    long n = 0, got;
    while (n < (long)sizeof said - 1 && (got = read(ends[0], said + n, sizeof said - 1 - n)) > 0) n += got;
    waitpid(child, &status, 0);
    if ((status & 0x7f) != 6 || !strstr(said, "Terminating app due to uncaught exception 'NSRangeException'")) {
        printf("uncaught: status %x, said: %s\n", status, said);
        return 1;
    }
    swl_catch();
    dispatch_main();
}
