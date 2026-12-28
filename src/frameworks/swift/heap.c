/* Swift heap objects: allocation, strong/unowned/weak reference counts,
 * boxes, swift_once and exclusivity checks.
 *
 * A native Swift object is {metadata, refcount word}. Compiled code never
 * inlines reference counting on x86-64 Darwin, so the word's encoding is
 * ours. The one constraint comes from statically emitted objects: swiftc
 * emits them with a zero word and an 8-byte once-token just before the
 * object, and calls swift_initStaticObject before first use, which makes
 * them immortal here. Apple's runtime marks immortal objects by setting
 * the low 32 bits; we use the same test so an object written with Apple's
 * immortal pattern is also left alone.
 *
 *   bits  0..31  unowned count: +1 for all strong references together, +1
 *                per unowned reference. The memory is freed when it reaches
 *                zero. All ones: immortal.
 *   bit   32     deiniting: the strong count reached zero (or the compiler
 *                said so with swift_setDeallocating). Strong loads through
 *                weak and unowned references fail from here on.
 *   bit   33     the object has a native weak-reference record (below)
 *   bits 34..63  strong count minus one
 *
 * Weak references (swift_weak*) are bitwise-takable on Darwin: the compiler
 * may move a struct holding one with memcpy. So a weak slot cannot be
 * registered by address the way Objective-C __weak variables are. Instead it
 * points at a small record shared by every weak reference to the object;
 * the record forgets the object when deinit starts and is freed when the
 * last weak reference goes away. */
#define _GNU_SOURCE
#include <stdlib.h>
#include <string.h>
#include <malloc.h>
#include <linux/hw_breakpoint.h>
#include <linux/perf_event.h>
#include <sys/syscall.h>
#include <unistd.h>

#include "heap.h"

static int quarantine = -1;

#define RC_OBJC_SIDE (1ull << 34)            /* the Objective-C runtime has an entry for it */
#define RC_STRONG_SHIFT 35
#define RC_STRONG_ONE (1ull << RC_STRONG_SHIFT)
#define RC_STRONG_MAX (~0ull >> RC_STRONG_SHIFT)
#define RC_INITIAL 1ull                     /* strong 1, unowned 1 */

static inline uint64_t rc_strong_extra(uint64_t w) { return w >> RC_STRONG_SHIFT; }

static void obj_trace(const char *what, sw_heap_object *o);
static const char *trace_obj_name;

#define SW_POISON 0xddddddddddddddddull
static void report_stale(const char *what, const sw_heap_object *o) {
    char line[256];
    int n = snprintf(line, sizeof line, "bitten: %s of freed object %p:", what, (const void *)o);
    void **fp = __builtin_frame_address(0);
    for (int i = 0; i < 14 && fp && n < (int)sizeof line - 20; i++) {
        n += snprintf(line + n, sizeof line - n, " %p", fp[1]);
        void **next = fp[0];
        if (next <= fp || (char *)next - (char *)fp > (1 << 20)) break;
        fp = next;
    }
    fprintf(stderr, "%s\n", line);
}
/* Swift class instances (metadata that is also an Objective-C class: its
 * first word an isa pointer, not a small kind) count in BITTEN_ALLOC_STATS. */
static const void *counted_class(const sw_metadata *m) {
    return m && *(const uintptr_t *)m > 0x7FF ? (const void *)m : NULL;
}
static void heap_free(sw_heap_object *o) {
    dx_alloc_note(counted_class(o->metadata), -1);
    dx_live_note(o, -1);
    if (trace_obj_name) obj_trace("freed", o);
    if (quarantine < 0) quarantine = getenv("BITTEN_HEAP_QUARANTINE") != NULL;
    if (quarantine) {
        /* the metadata word is left alone (BITTEN_WATCH_OBJ watches it) */
        memset((char *)o + 8, 0xdd, malloc_usable_size(o) - 8);
        return;
    }
    free(o);
}

/* ---- allocation ------------------------------------------------------------ */

/* malloc returns 16-byte aligned blocks; bigger alignments need asking. */
#define MALLOC_ALIGN_MASK 15

static void *slow_alloc(size_t size, size_t align_mask) {
    void *p;
    if (align_mask <= MALLOC_ALIGN_MASK || align_mask == ~(size_t)0) {
        p = malloc(size ? size : 1);
    } else {
        size_t align = align_mask + 1;
        p = aligned_alloc(align, (size + align_mask) & ~align_mask);
    }
    if (!p) dx_fatal("swift: out of memory allocating %zu bytes", size);
    return p;
}
static void *d_swift_slowAlloc(size_t size, size_t align_mask) { return slow_alloc(size, align_mask); }
DX_FN(swift_slowAlloc);

/* Frames of yield-once coroutines (modify/read accessors) that do not fit
 * the caller's fixed buffer. The compiler frees them with free(), so this
 * must be plain malloc. The second argument is a malloc type id, which only
 * selects an allocation zone on macOS. */
static void *d_swift_coroFrameAlloc(size_t size, uint64_t type_id) {
    (void)type_id;
    return malloc(size);
}
DX_FN(swift_coroFrameAlloc);
static void d_swift_slowDealloc(void *p, size_t size, size_t align_mask) {
    if (quarantine < 0) quarantine = getenv("BITTEN_HEAP_QUARANTINE") != NULL;
    static int keep_freed = -1;
    if (keep_freed < 0) keep_freed = quarantine && getenv("BITTEN_HEAP_QUARANTINE")[0] >= '2';
    if (keep_freed && p) {
        memset(p, 0xdd, malloc_usable_size(p));
        return;
    }
    free(p);
}
DX_FN(swift_slowDealloc);

/* BITTEN_TRACE_OBJ=Name logs where Swift objects whose class name contains
 * Name are allocated and destroyed (raw return addresses, newest first). */
static int trace_obj_inited;
static void obj_trace(const char *what, sw_heap_object *o) {
    if (!trace_obj_inited) {
        trace_obj_name = getenv("BITTEN_TRACE_OBJ");
        trace_obj_inited = 1;
    }
    if (!trace_obj_name || !o || !o->metadata) return;
    uintptr_t k = sw_kind((const sw_metadata *)o->metadata);
    if (k != SW_KIND_CLASS && k <= 0x7FF) return;
    const char *name = sw_type_name((const sw_metadata *)o->metadata, 1);
    if (!name || !strstr(name, trace_obj_name)) return;
    char line[512];
    int n = snprintf(line, sizeof line, "bitten: object %s %p (%s):", what, (void *)o, name);
    void **fp = __builtin_frame_address(0);
    for (int i = 0; i < 12 && fp && n < (int)sizeof line - 20; i++) {
        n += snprintf(line + n, sizeof line - n, " %p", fp[1]);
        void **next = fp[0];
        /* frames without frame pointers break the chain: stay on this stack */
        if (next <= fp || (char *)next - (char *)fp > (1 << 20)) break;
        fp = next;
    }
    fprintf(stderr, "%s\n", line);
}

static const char *watch_obj_name;
static int watch_obj_inited;
static void obj_watch(sw_heap_object *o) {
    static int fds[4] = {-1, -1, -1, -1};
    static unsigned next;
    if (!watch_obj_inited) {
        watch_obj_name = getenv("BITTEN_WATCH_OBJ");
        watch_obj_inited = 1;
    }
    if (!watch_obj_name) return;
    uintptr_t k = sw_kind((const sw_metadata *)o->metadata);
    if (k != SW_KIND_CLASS && k <= 0x7FF) return;
    const char *name = sw_type_name((const sw_metadata *)o->metadata, 1);
    if (!name || !strstr(name, watch_obj_name)) return;
    struct perf_event_attr a;
    memset(&a, 0, sizeof a);
    a.type = PERF_TYPE_BREAKPOINT;
    a.size = sizeof a;
    a.bp_type = HW_BREAKPOINT_W;
    a.bp_addr = (uintptr_t)o;
    a.bp_len = HW_BREAKPOINT_LEN_1;
    a.sample_period = 1;
    a.sigtrap = 1;
    a.remove_on_exec = 1;
    a.exclude_kernel = 1;
    a.exclude_hv = 1;
    unsigned slot = next++ % 4;
    if (fds[slot] >= 0) close(fds[slot]);
    fds[slot] = (int)syscall(SYS_perf_event_open, &a, 0, -1, -1, PERF_FLAG_FD_CLOEXEC);
    if (fds[slot] < 0) fprintf(stderr, "bitten: watch %p failed\n", (void *)o);
    else fprintf(stderr, "bitten: watching %p (%s)\n", (void *)o, name);
}

sw_heap_object *sw_alloc_object(const sw_metadata *m, size_t size, size_t align_mask) {
    sw_heap_object *o = slow_alloc(size, align_mask);
    o->metadata = m;
    o->refcounts = RC_INITIAL;
    dx_alloc_note(counted_class(m), 1);
    dx_live_note(o, 1);
    if (trace_obj_name || !trace_obj_inited) obj_trace("made", o);
    if (watch_obj_name || !watch_obj_inited) obj_watch(o);
    return o;
}
static sw_heap_object *d_swift_allocObject(const sw_metadata *m, size_t size, size_t align_mask) {
    return sw_alloc_object(m, size, align_mask);
}
DX_FN(swift_allocObject);

/* Stack-promoted objects start with an extra unowned count, so that the
 * final release runs the deinit but nothing ever frees the memory. */
static sw_heap_object *d_swift_initStackObject(const sw_metadata *m, sw_heap_object *o) {
    o->metadata = m;
    o->refcounts = RC_INITIAL + 1;
    return o;
}
DX_FN(swift_initStackObject);

/* Called by the compiler (at -Onone) once a stack object's lifetime ends: by
 * then its deinit must have run and nothing else may still hold it. */
static void d_swift_verifyEndOfLifetime(sw_heap_object *o) {
    uint64_t w = rc_load(o);
    if (rc_strong_extra(w) && !rc_immortal(w))
        dx_fatal("swift: fatal error: stack object %p escaped (it is still referenced at the end of its lifetime)",
                 (void *)o);
}
DX_FN(swift_verifyEndOfLifetime);

/* Statically emitted objects: the once-token sits in the word before the
 * object. The header is written once, atomically, before anyone uses it. */
struct static_init {
    sw_heap_object *o;
    const sw_metadata *m;
};
/* An absolute symbol in Apple's runtime: its address is the refcount word
 * statically initialized objects carry, so binding it hands programs the
 * immortal pattern itself. */
DX_EXPORT("_swiftImmortalRefCount", RC_IMMORTAL);
DX_EXPORT("__swiftImmortalRefCount", RC_IMMORTAL);

static void init_static_object(void *ctx) {
    struct static_init *si = ctx;
    si->o->metadata = si->m;
    __atomic_store_n(&si->o->refcounts, RC_IMMORTAL, __ATOMIC_RELEASE);
}

static sw_heap_object *d_swift_initStaticObject(const sw_metadata *m, sw_heap_object *o) {
    struct static_init si = {o, m};
    d_swift_once((uintptr_t *)o - 1, init_static_object, &si);
    return o;
}
DX_FN(swift_initStaticObject);

/* ---- strong references ------------------------------------------------------ */

sw_heap_object *sw_retain(sw_heap_object *o) {
    if (!valid(o)) return o;
    if (quarantine > 0 && o->refcounts == SW_POISON) {
        report_stale("retain", o);
        return o;
    }
    uint64_t w = rc_load(o);
    do {
        if (rc_immortal(w)) return o;
        /* an overflowing count makes the object immortal: it leaks, safely */
        if (rc_strong_extra(w) == RC_STRONG_MAX) {
            __atomic_store_n(&o->refcounts, RC_IMMORTAL, __ATOMIC_RELAXED);
            return o;
        }
    } while (!rc_cas(o, &w, w + RC_STRONG_ONE));
    return o;
}

sw_heap_object *sw_retain_n(sw_heap_object *o, uint32_t n) {
    if (!valid(o) || !n) return o;
    uint64_t w = rc_load(o);
    do {
        if (rc_immortal(w)) return o;
        if (rc_strong_extra(w) > RC_STRONG_MAX - n) {
            __atomic_store_n(&o->refcounts, RC_IMMORTAL, __ATOMIC_RELAXED);
            return o;
        }
    } while (!rc_cas(o, &w, w + (uint64_t)n * RC_STRONG_ONE));
    return o;
}

/* Runs the object's destroyer (class deinit + ivar destruction, or the
 * box/context destroyer), which ends with swift_deallocClassInstance or
 * swift_deallocObject. */
sw_heap_object *volatile sw_last_destroyed;
void sw_destroy(sw_heap_object *o) {
    sw_last_destroyed = o;
    if (trace_obj_name) obj_trace("destroyed", o);
    const sw_heap_metadata_header *h = (const sw_heap_metadata_header *)o->metadata - 1;
    if (!h->destroy) {
        /* No destroyer (metadata built without one): the object leaks. */
        static int told;
        if (!told++) {
            dx_log(0, "swift: object %p of %s has no destroyer; leaking it", (void *)o,
                   sw_type_name((const sw_metadata *)o->metadata, 1));
        }
        return;
    }
    sw_call_with_self(h->destroy, o);
}
/* The strong count reached zero and the object is marked: cut its weak
 * references, then destroy it. */
static void deinit_object(sw_heap_object *o, uint64_t w) {
    if (w & RC_HAS_WEAK) sw_weak_object_deiniting(o);
    sw_destroy(o);
}

void sw_release_n(sw_heap_object *o, uint32_t n) {
    if (!valid(o) || !n) return;
    if (quarantine > 0 && o->refcounts == SW_POISON) {
        report_stale("release", o);
        return;
    }
    uint64_t w = rc_load(o), nw;
    for (;;) {
        if (rc_immortal(w)) return;
        uint64_t extra = rc_strong_extra(w);
        if (extra >= n) {
            nw = w - (uint64_t)n * RC_STRONG_ONE;
            if (rc_cas(o, &w, nw)) return;
            continue;
        }
        /* Releases while deinit runs balance retains made by the deinit
         * itself; one too many must not start a second deinit. */
        if (w & RC_DEINITING) return;
        if (extra + 1 != n)
            dx_fatal("swift: object %p over-released (strong count %llu, releasing %u)", (void *)o,
                     (unsigned long long)extra + 1, n);
        nw = (w & ~(RC_STRONG_MAX << RC_STRONG_SHIFT)) | RC_DEINITING;
        if (rc_cas(o, &w, nw)) break;
    }
    deinit_object(o, nw);
}

void sw_release(sw_heap_object *o) { sw_release_n(o, 1); }

/* The entry points programs call: the common case (a live, counted
 * object, its count not overflowing or reaching zero) inline; anything
 * else through the full functions above. */
static sw_heap_object *d_swift_retain(sw_heap_object *o) {
    if (valid(o) && quarantine <= 0) {
        uint64_t w = rc_load(o);
        if (!rc_immortal(w) && rc_strong_extra(w) != RC_STRONG_MAX &&
            rc_cas(o, &w, w + RC_STRONG_ONE))
            return o;
    }
    return sw_retain(o);
}
DX_FN(swift_retain);
static sw_heap_object *d_swift_nonatomic_retain(sw_heap_object *o) {
    if (valid(o) && quarantine <= 0) {
        uint64_t w = o->refcounts;
        if (!rc_immortal(w) && rc_strong_extra(w) != RC_STRONG_MAX) {
            o->refcounts = w + RC_STRONG_ONE;
            return o;
        }
    }
    return sw_retain(o);
}
DX_FN(swift_nonatomic_retain);
static void d_swift_release(sw_heap_object *o) {
    if (valid(o) && quarantine <= 0) {
        uint64_t w = rc_load(o);
        if (!rc_immortal(w)) {
            if (rc_strong_extra(w) >= 1) {
                if (rc_cas(o, &w, w - RC_STRONG_ONE)) return;
            } else if (!(w & RC_DEINITING)) {
                uint64_t nw = (w & ~(RC_STRONG_MAX << RC_STRONG_SHIFT)) | RC_DEINITING;
                if (rc_cas(o, &w, nw)) {
                    deinit_object(o, nw);
                    return;
                }
            }
        }
    }
    sw_release_n(o, 1);
}
DX_FN(swift_release);
static void d_swift_nonatomic_release(sw_heap_object *o) {
    if (valid(o) && quarantine <= 0) {
        uint64_t w = o->refcounts;
        if (!rc_immortal(w) && rc_strong_extra(w) >= 1) {
            o->refcounts = w - RC_STRONG_ONE;
            return;
        }
    }
    sw_release_n(o, 1);
}
DX_FN(swift_nonatomic_release);
static sw_heap_object *d_swift_retain_n(sw_heap_object *o, uint32_t n) { return sw_retain_n(o, n); }
DX_FN(swift_retain_n);
static sw_heap_object *d_swift_nonatomic_retain_n(sw_heap_object *o, uint32_t n) {
    if (valid(o) && quarantine <= 0 && n > 0) {
        uint64_t w = o->refcounts;
        if (!rc_immortal(w) && rc_strong_extra(w) <= RC_STRONG_MAX - n) {
            o->refcounts = w + ((uint64_t)n << RC_STRONG_SHIFT);
            return o;
        }
    }
    return sw_retain_n(o, n);
}
DX_FN(swift_nonatomic_retain_n);
static void d_swift_release_n(sw_heap_object *o, uint32_t n) { sw_release_n(o, n); }
DX_FN(swift_release_n);
static void d_swift_nonatomic_release_n(sw_heap_object *o, uint32_t n) {
    if (valid(o) && quarantine <= 0 && n > 0) {
        uint64_t w = o->refcounts;
        if (!rc_immortal(w) && rc_strong_extra(w) >= n) {
            o->refcounts = w - ((uint64_t)n << RC_STRONG_SHIFT);
            return;
        }
    }
    sw_release_n(o, n);
}
DX_FN(swift_nonatomic_release_n);

/* Returns 1 (and retains) unless the object's deinit has started. */
int sw_try_retain(sw_heap_object *o) {
    uint64_t w = rc_load(o);
    do {
        if (rc_immortal(w)) return 1;
        if (w & RC_DEINITING) return 0;
        if (rc_strong_extra(w) == RC_STRONG_MAX) return 1; /* saturate: treat as immortal */
    } while (!rc_cas(o, &w, w + RC_STRONG_ONE));
    return 1;
}
static _Bool d_swift_tryRetain(sw_heap_object *o) { return valid(o) && sw_try_retain(o); }
DX_FN(swift_tryRetain);

int sw_is_deiniting(const sw_heap_object *o) {
    uint64_t w = rc_load(o);
    return !rc_immortal(w) && (w & RC_DEINITING);
}
static _Bool d_swift_isDeallocating(sw_heap_object *o) { return valid(o) && sw_is_deiniting(o); }
DX_FN(swift_isDeallocating);

size_t sw_retain_count(const sw_heap_object *o) {
    uint64_t w = rc_load(o);
    if (rc_immortal(w)) return (size_t)1 << 62;
    if (w & RC_DEINITING) return 0;
    return rc_strong_extra(w) + 1;
}
static size_t d_swift_retainCount(sw_heap_object *o) { return valid(o) ? sw_retain_count(o) : 0; }
DX_FN(swift_retainCount);

/* The compiler emits this before tearing down an object it has proven to be
 * uniquely referenced, instead of releasing it. */
void sw_set_deallocating(sw_heap_object *o) {
    if (!valid(o)) return;
    uint64_t w = rc_load(o);
    do {
        if (rc_immortal(w) || (w & RC_DEINITING)) return;
    } while (!rc_cas(o, &w, w | RC_DEINITING));
    if (w & RC_HAS_WEAK) sw_weak_object_deiniting(o);
}
DX_EXPORT("_swift_setDeallocating", sw_set_deallocating);

/* ---- unowned references ------------------------------------------------------ */

void sw_unowned_retain_n(sw_heap_object *o, uint32_t n) {
    if (!valid(o) || !n) return;
    uint64_t w = rc_load(o);
    do {
        if (rc_immortal(w)) return;
        if ((w & RC_UNOWNED_MASK) + n >= RC_UNOWNED_MASK)
            dx_fatal("swift: unowned reference count of %p overflowed", (void *)o);
    } while (!rc_cas(o, &w, w + n));
}

void sw_unowned_release_n(sw_heap_object *o, uint32_t n) {
    if (!valid(o) || !n) return;
    uint64_t w = rc_load(o);
    do {
        if (rc_immortal(w)) return;
        if ((w & RC_UNOWNED_MASK) < n) dx_fatal("swift: object %p over-released (unowned count)", (void *)o);
    } while (!rc_cas(o, &w, w - n));
    if ((w & RC_UNOWNED_MASK) == n) heap_free(o);
}

static sw_heap_object *d_swift_unownedRetain(sw_heap_object *o) {
    sw_unowned_retain_n(o, 1);
    return o;
}
DX_FN(swift_unownedRetain);
DX_EXPORT("_swift_nonatomic_unownedRetain", d_swift_unownedRetain);
static void d_swift_unownedRelease(sw_heap_object *o) { sw_unowned_release_n(o, 1); }
DX_FN(swift_unownedRelease);
DX_EXPORT("_swift_nonatomic_unownedRelease", d_swift_unownedRelease);
static sw_heap_object *d_swift_unownedRetain_n(sw_heap_object *o, uint32_t n) {
    sw_unowned_retain_n(o, n);
    return o;
}
DX_FN(swift_unownedRetain_n);
DX_EXPORT("_swift_nonatomic_unownedRetain_n", d_swift_unownedRetain_n);
static void d_swift_unownedRelease_n(sw_heap_object *o, uint32_t n) { sw_unowned_release_n(o, n); }
DX_FN(swift_unownedRelease_n);
DX_EXPORT("_swift_nonatomic_unownedRelease_n", d_swift_unownedRelease_n);

__attribute__((noreturn)) static void unowned_dead(const void *o) {
    dx_fatal("swift: fatal error: attempted to read an unowned reference but object %p was already deallocated",
             o);
}
static sw_heap_object *d_swift_unownedRetainStrong(sw_heap_object *o) {
    if (valid(o) && !sw_try_retain(o)) unowned_dead(o);
    return o;
}
DX_FN(swift_unownedRetainStrong);
DX_EXPORT("_swift_nonatomic_unownedRetainStrong", d_swift_unownedRetainStrong);
static void d_swift_unownedRetainStrongAndRelease(sw_heap_object *o) {
    if (!valid(o)) return;
    if (!sw_try_retain(o)) unowned_dead(o);
    sw_unowned_release_n(o, 1);
}
DX_FN(swift_unownedRetainStrongAndRelease);
DX_EXPORT("_swift_nonatomic_unownedRetainStrongAndRelease", d_swift_unownedRetainStrongAndRelease);
static void d_swift_unownedCheck(sw_heap_object *o) {
    if (valid(o) && sw_is_deiniting(o)) unowned_dead(o);
}
DX_FN(swift_unownedCheck);
static size_t d_swift_unownedRetainCount(sw_heap_object *o) {
    if (!valid(o)) return 0;
    uint64_t w = rc_load(o);
    if (rc_immortal(w)) return (size_t)1 << 31;
    /* minus the one held on behalf of the strong references */
    return (w & RC_UNOWNED_MASK) - !(w & RC_DEINITING);
}
DX_FN(swift_unownedRetainCount);

/* ---- deallocation ---------------------------------------------------------------- */

/* Drops the unowned count the strong references held. The memory goes once
 * no unowned reference is left (stack objects hold one more and never go). */
void d_swift_deallocObject(sw_heap_object *o, size_t size, size_t align_mask) {
    if (!valid(o)) return;
    sw_unowned_release_n(o, 1);
}
DX_FN(swift_deallocObject);

static void d_swift_deallocUninitializedObject(sw_heap_object *o, size_t size, size_t align_mask) {
    if (!valid(o)) return;
    sw_set_deallocating(o);
    sw_unowned_release_n(o, 1);
}
DX_FN(swift_deallocUninitializedObject);

/* The last step of every class's destroyer. A Swift class is also an
 * Objective-C class: __weak variables and associated objects may refer to
 * the instance and have to be cleared before the memory can be reused. */
static void d_swift_deallocClassInstance(sw_heap_object *o, size_t size, size_t align_mask) {
    if (!valid(o)) return;
    uint64_t w = rc_load(o);
    if (rc_immortal(w)) return;
    if (w & RC_HAS_WEAK) sw_weak_object_deiniting(o);
    /* Only an object the Objective-C runtime noted (a __weak variable,
     * associated objects, a side retain count) has anything to clear there:
     * most objects skip the side-table lookup. */
    if (w & RC_OBJC_SIDE) dx_objc_object_destroyed(o);
    sw_unowned_release_n(o, 1);
}
DX_FN(swift_deallocClassInstance);

/* Called by the Objective-C runtime when it makes a side-table entry for an
 * object: a Swift-refcounted instance remembers it in its refcount word, so
 * its deallocation knows to clear the entry. */
void dx_swift_note_objc_side(void *object) {
    sw_heap_object *o = object;
    if (!valid(o)) return;
    const sw_class_metadata *c = (const sw_class_metadata *)o->metadata;
    if (!c || (uintptr_t)c < 4096 || !sw_class_is_swift(c) || !(c->flags & SW_CLASS_USES_SWIFT_REFCOUNTING)) return;
    uint64_t w = rc_load(o);
    while (!rc_immortal(w) && !(w & RC_OBJC_SIDE) && !rc_cas(o, &w, w | RC_OBJC_SIDE)) {
    }
}

/* A failable or throwing initializer gave up on a partially initialised
 * object: destroy the stored properties of the classes whose initializers
 * completed (those below `m`, the class that failed), then free it without
 * running any deinit. */
static void d_swift_deallocPartialClassInstance(sw_heap_object *o, const sw_class_metadata *m, size_t size,
                                                size_t align_mask) {
    if (!valid(o)) return;
    /* Destroy the ivars of the classes below `m` whose initializers ran. */
    const sw_class_metadata *c = (const sw_class_metadata *)o->metadata;
    for (; c && c != m; c = c->superclass) {
        if (!sw_class_is_swift(c)) break;
        if (c->ivar_destroyer) sw_call_with_self(c->ivar_destroyer, o);
    }
    if (!sw_is_native(o)) {
        /* Objective-C ancestry (e.g. the placeholder Swift allocates before
         * calling a factory method imported as an initializer): give the
         * object the nearest pure Objective-C class, whose -dealloc runs,
         * and release it the Objective-C way. */
        const sw_class_metadata *objc = (const sw_class_metadata *)o->metadata;
        while (objc && sw_class_is_swift(objc)) objc = objc->superclass;
        static void *(*set_class)(void *, const void *);
        if (!set_class) set_class = (void *(*)(void *, const void *))dx_registry_lookup("_object_setClass");
        if (objc && set_class) set_class(o, objc);
        dx_objc_release(o);
        return;
    }
    sw_set_deallocating(o);
    d_swift_deallocClassInstance(o, size, align_mask);
}
DX_FN(swift_deallocPartialClassInstance);

/* ---- uniqueness -------------------------------------------------------------------- */

int sw_unique(const sw_heap_object *o) {
    uint64_t w = __atomic_load_n(&o->refcounts, __ATOMIC_ACQUIRE);
    return !rc_immortal(w) && rc_strong_extra(w) == 0;
}
static _Bool d_swift_isUniquelyReferenced_native(const sw_heap_object *o) { return valid(o) && sw_unique(o); }
DX_FN(swift_isUniquelyReferenced_native);
DX_EXPORT("_swift_isUniquelyReferenced_nonNull_native", d_swift_isUniquelyReferenced_native);

/* The non-native forms accept any object; an Objective-C object is never
 * reported unique (callers then copy, which is always safe). */
static _Bool d_swift_isUniquelyReferencedNonObjC(const sw_heap_object *o) {
    return valid(o) && sw_is_native(o) && sw_unique(o);
}
DX_FN(swift_isUniquelyReferencedNonObjC);
DX_EXPORT("_swift_isUniquelyReferencedNonObjC_nonNull", d_swift_isUniquelyReferencedNonObjC);
DX_EXPORT("_swift_isUniquelyReferenced", d_swift_isUniquelyReferencedNonObjC);
DX_EXPORT("_swift_isUniquelyReferenced_nonNull", d_swift_isUniquelyReferencedNonObjC);

static _Bool d_swift_isUniquelyReferencedNonObjC_nonNull_bridgeObject(uintptr_t bits) {
    if (bits & SW_BRIDGE_TAG_MASK) return 0;
    if (bits & SW_BRIDGE_OBJC_BIT) return 0;
    return d_swift_isUniquelyReferencedNonObjC((const sw_heap_object *)(bits & ~SW_BRIDGE_SPARE_MASK));
}
DX_FN(swift_isUniquelyReferencedNonObjC_nonNull_bridgeObject);
DX_EXPORT("_swift_isUniquelyReferenced_nonNull_bridgeObject",
          d_swift_isUniquelyReferencedNonObjC_nonNull_bridgeObject);

/* withoutActuallyEscaping: the closure context must not have outlived the
 * call. Returns true after reporting (the caller then traps). */
static _Bool d_swift_isEscapingClosureAtFileLocation(const sw_heap_object *o, const char *file, int32_t file_len,
                                                     int32_t line, int32_t column, unsigned type) {
    if (!valid(o) || sw_unique(o)) return 0;
    fprintf(stderr, "%.*s:%d:%d: Fatal error: %s\n", (int)file_len, file ? file : "", line, column,
            type == 1 ? "closure argument passed as @noescape to Objective-C has escaped"
                      : "closure argument was escaped in withoutActuallyEscaping block");
    return 1;
}
DX_FN(swift_isEscapingClosureAtFileLocation);
