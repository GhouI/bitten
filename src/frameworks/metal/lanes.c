/* Coroutines for shaders that depend on their neighbours.
 *
 * A derivative needs the same value from the other pixels of a 2x2 quad,
 * and a barrier needs every thread of a group to arrive. The threads of a
 * quad or a group run as lanes: each has a stack, and at a wait the
 * processor passes to the next lane, so that when the first lane runs
 * again every lane has arrived. All of a quad's or group's lanes are on one
 * host thread, so thread-local storage is what they share. */
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

#include "render.h"

#define STACK (256u << 10)

struct lanes {
    uint32_t count, current, live, room;
    void (*fn)(void *, uint32_t);
    void *context;
    void *home;            /* the caller's stack pointer */
    void **sp;
    uint8_t *done;
    uint8_t *stacks;
    /* derivatives: the last two waits' values, since lanes are at most one apart */
    struct { bn_f4 v[2]; const void *site[2]; uint32_t step; } quad[4];
};
__thread struct bn_fragment_state *bn_fragment;
static __thread struct lanes *here;      /* the lanes running on this thread */
static __thread struct lanes *kept;      /* this thread's stacks, for the next run */

void bn_switch(void **save, void *to);
__asm__(".text\n.type bn_switch,@function\nbn_switch:\n"
        "push %rbp\npush %rbx\npush %r12\npush %r13\npush %r14\npush %r15\n"
        "mov %rsp, (%rdi)\nmov %rsi, %rsp\n"
        "pop %r15\npop %r14\npop %r13\npop %r12\npop %rbx\npop %rbp\nret\n"
        ".size bn_switch, .-bn_switch\n");

static uint32_t next_live(const struct lanes *l, uint32_t from) {
    for (uint32_t i = 1; i <= l->count; i++) {
        uint32_t n = from + i < l->count ? from + i : from + i - l->count;
        if (!l->done[n]) return n;
    }
    return from;
}

/* A lane's stack runs this for ever: one shader call for each run. */
static void lane_main(void) {
    for (;;) {
        struct lanes *l = here;
        uint32_t me = l->current;
        l->fn(l->context, me);
        l = here;
        l->done[me] = 1;
        if (--l->live) {
            uint32_t n = next_live(l, me);
            l->current = n;
            bn_switch(&l->sp[me], l->sp[n]);
        } else {
            bn_switch(&l->sp[me], l->home);
        }
    }
}

static pthread_key_t ending;             /* frees a thread's stacks when it ends */
static void lanes_free(void *lanes) {
    struct lanes *l = lanes;
    munmap(l->stacks, (size_t)l->room * STACK);
    free(l->sp);
    free(l->done);
    free(l);
    kept = NULL;
}
static void make_key(void) { pthread_key_create(&ending, lanes_free); }

static struct lanes *lanes_for(uint32_t count) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, make_key);
    struct lanes *l = kept;
    if (l && l->room >= count) return l;
    if (l) lanes_free(l);
    if (count < 4) count = 4;
    l = aligned_alloc(16, (sizeof *l + 15) & ~(size_t)15);
    if (!l) return NULL;
    memset(l, 0, sizeof *l);
    l->room = count;
    l->sp = calloc(count, sizeof *l->sp);
    l->done = calloc(count, 1);
    l->stacks = mmap(NULL, (size_t)count * STACK, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    if (!l->sp || !l->done || l->stacks == MAP_FAILED) abort();
    for (uint32_t i = 0; i < count; i++) {
        mprotect(l->stacks + (size_t)i * STACK, 4096, PROT_NONE);
        void **top = (void **)(l->stacks + (size_t)(i + 1) * STACK);
        *--top = NULL;                    /* lane_main's return address: it has none */
        *--top = (void *)lane_main;
        top -= 6;                         /* the registers bn_switch takes back */
        l->sp[i] = top;
    }
    pthread_setspecific(ending, l);
    return kept = l;
}

void bn_lanes_run(uint32_t lanes, void (*fn)(void *, uint32_t), void *context) {
    struct lanes *l = lanes_for(lanes);
    if (!l) return;
    l->count = l->live = lanes;
    l->current = 0;
    l->fn = fn;
    l->context = context;
    memset(l->done, 0, lanes);
    if (lanes == 4) for (int i = 0; i < 4; i++) l->quad[i].step = 0;
    here = l;
    bn_switch(&l->home, l->sp[0]);
    here = NULL;
}

static void lanes_wait(struct lanes *l) {
    uint32_t me = l->current, n = next_live(l, me);
    if (n == me) return;
    l->current = n;
    struct bn_fragment_state *mine = bn_fragment;
    bn_switch(&l->sp[me], l->sp[n]);
    bn_fragment = mine;
}

void bn_group_barrier(void) {
    if (here) lanes_wait(here);
}

/* `a` and `b` are the lanes to subtract. Lanes that took different paths to
 * different places have no derivative. */
static bn_f4 difference(bn_f4 v, const void *site, int across) {
    struct lanes *l = here;
    if (!l || l->count != 4) return (bn_f4){0, 0, 0, 0};
    uint32_t me = l->current, step = l->quad[me].step++, slot = step & 1;
    l->quad[me].v[slot] = v;
    l->quad[me].site[slot] = site;
    lanes_wait(l);
    uint32_t bit = across ? 1 : 2, a = me & ~bit, b = me | bit;
    if (l->quad[a].site[slot] != l->quad[b].site[slot] || l->quad[a].step - step - 1 > 1 || l->quad[b].step - step - 1 > 1)
        return (bn_f4){0, 0, 0, 0};
    return l->quad[b].v[slot] - l->quad[a].v[slot];
}
bn_f4 bn_ddx(bn_f4 v) { return difference(v, __builtin_return_address(0), 1); }
bn_f4 bn_ddy(bn_f4 v) { return difference(v, __builtin_return_address(0), 0); }

void bn_discard(void) {
    if (bn_fragment) bn_fragment->discarded = 1;
}
uint32_t bn_helper(void) { return bn_fragment ? bn_fragment->helper | bn_fragment->discarded : 0; }
