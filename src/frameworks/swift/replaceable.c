/* `dynamic` functions that another image replaces (@_dynamicReplacement).
 * Each starts by asking for its replacement; the replacement reaches the
 * original through a call that says, once, not to replace it. */
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>

#include "swift_internal.h"

static __thread bool call_original;

static void *d_swift_getFunctionReplacement(void **replacement, void *current) {
    if (*replacement == current) return NULL;
    if (call_original) {
        call_original = false;
        return NULL;
    }
    return *replacement;
}
DX_FN(swift_getFunctionReplacement);

static void *d_swift_getOrigOfReplaceable(void **original) {
    call_original = true;
    return *original;
}
DX_FN(swift_getOrigOfReplaceable);

/* An image's replacements are put in place when it loads. A dynamic
 * function has a chain: its root holds what runs, each replacement's entry
 * what ran before it, which is what the replacement calls as the original. */
struct chain { void *implementation; struct chain *next; };
struct replaced_key { int32_t root; uint32_t flags; };
struct replacement { int32_t key, function, chain; uint32_t flags; };
struct scope { uint32_t flags, count; struct replacement each[]; };
struct automatic { uint32_t flags, count; struct { int32_t scope; uint32_t flags; } each[]; };
enum { REPLACEMENT_CHAINS = 1 };

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static struct chain *root_of(const struct replacement *r) {
    const struct replaced_key *key = sw_rel_indirect(&r->key);
    return key ? (struct chain *)sw_rel(&key->root) : NULL; /* none: a weak import */
}
static void enable(const struct scope *s) {
    for (uint32_t i = 0; i < s->count; i++) {
        const struct replacement *r = &s->each[i];
        struct chain *root = root_of(r), *mine = (struct chain *)sw_rel(&r->chain);
        if (!root) continue;
        if (!(r->flags & REPLACEMENT_CHAINS) && root->next) {
            struct chain *before = root->next;
            root->implementation = before->implementation;
            root->next = before->next;
        }
        *mine = *root;
        root->implementation = (void *)sw_rel(&r->function);
        root->next = mine;
    }
}
static void disable(const struct scope *s) {
    for (uint32_t i = 0; i < s->count; i++) {
        struct chain *at = root_of(&s->each[i]), *mine = (struct chain *)sw_rel(&s->each[i].chain);
        while (at && at->next != mine) at = at->next;
        if (at) *at = *mine;
    }
}
static void d_swift_enableDynamicReplacementScope(const struct scope *s) {
    pthread_mutex_lock(&lock);
    enable(s);
    pthread_mutex_unlock(&lock);
}
DX_FN(swift_enableDynamicReplacementScope);
static void d_swift_disableDynamicReplacementScope(const struct scope *s) {
    pthread_mutex_lock(&lock);
    disable(s);
    pthread_mutex_unlock(&lock);
}
DX_FN(swift_disableDynamicReplacementScope);

static void add_section(const struct sw_section *s, void *ctx) {
    const char *p = s->start, *end = p + s->size;
    pthread_mutex_lock(&lock);
    while (end - p >= (ptrdiff_t)sizeof(struct automatic)) {
        const struct automatic *a = (const void *)p;
        for (uint32_t i = 0; i < a->count; i++) enable(sw_rel(&a->each[i].scope));
        p += sizeof *a + a->count * sizeof a->each[0];
    }
    pthread_mutex_unlock(&lock);
}
__attribute__((constructor)) static void init(void) { sw_each_section(SW_SECT_REPLACE, add_section, NULL, 1); }

/* Whether a temporary buffer (withUnsafeTemporaryAllocation) of more than a
 * kilobyte may go on the stack. Threads here can have small stacks, so it
 * goes on the heap, which callers are ready for. */
static bool d_swift_stdlib_isStackAllocationSafe(size_t size, size_t alignment) { return false; }
DX_FN(swift_stdlib_isStackAllocationSafe);
