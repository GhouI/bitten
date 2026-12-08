#include "darwin.h"

struct unwind_context;
extern int _Unwind_Backtrace(int (*)(struct unwind_context *, void *), void *);
extern unsigned long _Unwind_GetIP(struct unwind_context *);

struct callback_state { unsigned frames; unsigned stop; unsigned long first_pc; };

static int visit(struct unwind_context *context, void *arg) {
    struct callback_state *state = arg;
    unsigned long pc = _Unwind_GetIP(context);
    if (!state->frames++) state->first_pc = pc;
    return state->stop ? 4 : 0;
}

__attribute__((noinline, optnone))
static int snapshot(struct callback_state *state) {
    return _Unwind_Backtrace(visit, state);
}

int main(void) {
    struct callback_state state = { 0, 1, 0 };
    if (snapshot(&state) != 4 || state.frames != 1 || !state.first_pc) return 1;
    state.frames = state.stop = 0;
    if (snapshot(&state) != 5 || !state.frames || !state.first_pc) return 2;
    return 0;
}
