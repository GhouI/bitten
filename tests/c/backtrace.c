/* Diagnostic backtrace APIs: _Unwind_Backtrace, _Unwind_GetIP/Info/CFA,
 * backtrace, backtrace_symbols, and backtrace_symbols_fd. */
#include "darwin.h"

struct unwind_context;
int _Unwind_Backtrace(int (*)(struct unwind_context *, void *), void *);
unsigned long _Unwind_GetIP(struct unwind_context *);
unsigned long _Unwind_GetIPInfo(struct unwind_context *, int *);
unsigned long _Unwind_GetCFA(struct unwind_context *);
int backtrace(void **, int);
char **backtrace_symbols(void *const *, int);
void backtrace_symbols_fd(void *const *, int, int);
int pipe(int[2]);
ssize_t read(int, void *, size_t);
int close(int);

struct callback_state {
    unsigned frames;
    unsigned stop;
    unsigned long first_pc;
    unsigned long first_cfa;
};

static int visit(struct unwind_context *context, void *arg) {
    struct callback_state *state = arg;
    int before = 99;
    unsigned long pc = _Unwind_GetIP(context);
    unsigned long pc2 = _Unwind_GetIPInfo(context, &before);
    CHECK(pc == pc2 && before == 0);
    if (!state->frames++) {
        state->first_pc = pc;
        state->first_cfa = _Unwind_GetCFA(context);
    }
    return state->stop ? 4 : 0; /* _URC_NORMAL_STOP or _URC_NO_REASON */
}

__attribute__((noinline, optnone))
static int snapshot_unwind(struct callback_state *state) {
    return _Unwind_Backtrace(visit, state);
}

__attribute__((noinline, optnone))
static int snapshot_bt(void **frames, int cap) {
    return backtrace(frames, cap);
}

int main(void) {
    /* NULL/0 bounds safety */
    CHECK(_Unwind_Backtrace(NULL, NULL) == 5);
    CHECK(_Unwind_GetIP(NULL) == 0 && _Unwind_GetCFA(NULL) == 0);
    CHECK(backtrace(NULL, 8) == 0);
    void *frames[16];
    CHECK(backtrace(frames, 0) == 0 && backtrace(frames, -1) == 0);
    CHECK(backtrace_symbols(NULL, 4) == NULL);
    CHECK(backtrace_symbols(frames, -1) == NULL);
    char **empty_syms = backtrace_symbols(frames, 0);
    CHECK(empty_syms != NULL);
    free(empty_syms);

    /* _Unwind_Backtrace early stop and full walk */
    struct callback_state state = {0, 1, 0, 0};
    CHECK(snapshot_unwind(&state) == 4 && state.frames == 1 && state.first_pc && state.first_cfa);
    state.frames = state.stop = 0;
    CHECK(snapshot_unwind(&state) == 5 && state.frames >= 1 && state.first_pc);

    /* backtrace + backtrace_symbols + backtrace_symbols_fd */
    int n = snapshot_bt(frames, 16);
    CHECK(n >= 1 && n <= 16 && frames[0] != NULL);
    char **syms = backtrace_symbols(frames, n);
    CHECK(syms != NULL);
    for (int i = 0; i < n; i++) CHECK(syms[i] != NULL && strlen(syms[i]) > 0);
    free(syms);

    int fds[2];
    CHECK(pipe(fds) == 0);
    backtrace_symbols_fd(frames, n, fds[1]);
    close(fds[1]);
    char buf[1024];
    ssize_t got = read(fds[0], buf, sizeof buf - 1);
    close(fds[0]);
    CHECK(got > 0);
    buf[got] = '\0';
    int lines = 0;
    for (ssize_t i = 0; i < got; i++) if (buf[i] == '\n') lines++;
    CHECK(lines == n);

    puts("backtrace ok");
    return 0;
}
