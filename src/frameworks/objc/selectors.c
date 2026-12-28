/* Selectors: one address per name. */
#define _GNU_SOURCE
#include <stdlib.h>
#include <string.h>

#include "runtime_internal.h"

static const char **sel_table;
static size_t sel_cap, sel_count;
static pthread_mutex_t sel_lock = PTHREAD_MUTEX_INITIALIZER;

uint64_t dx_objc_str_hash(const char *s) {
    uint64_t h = 1469598103934665603ULL;
    for (; *s; s++) h = (h ^ (uint8_t)*s) * 1099511628211ULL;
    return h;
}

/* Returns the canonical pointer for a selector name. `name` itself becomes
 * canonical when `adopt` is set and the name is new (it must then live for
 * the life of the process and be 16-byte... any alignment; the dispatch
 * hash only needs distinct pointers). */
SEL dx_objc_sel_intern_impl(const char *name, int adopt) {
    if (!name) return NULL;
    pthread_mutex_lock(&sel_lock);
    if (sel_count * 2 >= sel_cap) {
        size_t ncap = sel_cap ? sel_cap * 2 : 4096;
        const char **nt = calloc(ncap, sizeof *nt);
        for (size_t i = 0; i < sel_cap; i++) {
            if (!sel_table[i]) continue;
            size_t j = dx_objc_str_hash(sel_table[i]) & (ncap - 1);
            while (nt[j]) j = (j + 1) & (ncap - 1);
            nt[j] = sel_table[i];
        }
        free(sel_table);
        sel_table = nt;
        sel_cap = ncap;
    }
    size_t i = dx_objc_str_hash(name) & (sel_cap - 1);
    while (sel_table[i]) {
        if (!strcmp(sel_table[i], name)) {
            SEL r = sel_table[i];
            pthread_mutex_unlock(&sel_lock);
            return r;
        }
        i = (i + 1) & (sel_cap - 1);
    }
    const char *canon;
    if (adopt) canon = name;
    else {
        /* 16-byte aligned so the cache hash (pointer >> 4) spreads well */
        size_t n = strlen(name) + 1;
        char *copy = aligned_alloc(16, (n + 15) & ~(size_t)15);
        memcpy(copy, name, n);
        canon = copy;
    }
    sel_table[i] = canon;
    sel_count++;
    pthread_mutex_unlock(&sel_lock);
    return canon;
}

SEL sel_intern(const char *name) { return dx_objc_sel_intern_impl(name, 0); }
dx_sel dx_sel_register(const char *name) { return sel_intern(name); }

SEL SEL_retain, SEL_release, SEL_autorelease, SEL_dealloc, SEL_alloc, SEL_init, SEL_new, SEL_class,
    SEL_copyWithZone, SEL_mutableCopyWithZone, SEL_initialize, SEL_load, SEL_cxx_destruct,
    SEL_cxx_construct, SEL_resolveInstanceMethod, SEL_resolveClassMethod,
    SEL_forwardingTargetForSelector, SEL_methodSignatureForSelector, SEL_forwardInvocation,
    SEL_doesNotRecognizeSelector, SEL_respondsToSelector, SEL_isKindOfClass, SEL_self,
    SEL_allocWithZone, SEL_retainCount, SEL_copy, SEL_allowsWeakReference, SEL_retainWeakReference;
