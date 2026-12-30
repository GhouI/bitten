/* malloc zones over the host allocator (malloc_zone_*, malloc_default_zone,
 * malloc_get_all_zones, malloc_zone_register, free, realloc, malloc_size).
 *
 * The program's malloc is the host's, until the program puts a zone of its
 * own first in the list (Chromium's PartitionAlloc and Firefox's mozjemalloc
 * do). The first zone is the default one: malloc, operator new and whatever
 * else hands the program a block to free then allocate from it, and code that
 * has that allocator's free built in frees them without asking for the zone.
 * A pointer handed to free, realloc or malloc_size here is offered to such
 * zones before it is taken for a host block. With none the cost is one test.
 *
 * Blocks come cleared. macOS clears small blocks when they are freed and maps
 * large ones afresh, so there memory a program forgot to set reads as zero,
 * and programs come to depend on it. */
#define _GNU_SOURCE
#include <errno.h>
#include <malloc.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"

struct zone;
struct zone_statistics {
    unsigned blocks_in_use;
    size_t size_in_use, max_size_in_use, size_allocated;
};
struct zone_introspection {
    int (*enumerator)(uint32_t task, void *ctx, unsigned types, uint64_t zone, void *reader, void *recorder);
    size_t (*good_size)(struct zone *, size_t);
    int (*check)(struct zone *);
    void (*print)(struct zone *, int verbose);
    void (*log)(struct zone *, void *);
    void (*force_lock)(struct zone *);
    void (*force_unlock)(struct zone *);
    void (*statistics)(struct zone *, struct zone_statistics *);
    int (*zone_locked)(struct zone *);
    int (*enable_discharge_checking)(struct zone *);
    void (*disable_discharge_checking)(struct zone *);
    void (*discharge)(struct zone *, void *);
    void *enumerate_discharged_pointers;
    void (*reinit_lock)(struct zone *);
    void (*print_task)(uint32_t task, unsigned level, uint64_t zone, void *reader, void *printer);
    void (*task_statistics)(uint32_t task, uint64_t zone, void *reader, struct zone_statistics *);
    unsigned zone_type;
};
/* malloc_zone_t: callers go through this table directly. */
struct zone {
    void *reserved1, *reserved2;
    size_t (*size)(struct zone *, const void *);
    void *(*malloc)(struct zone *, size_t);
    void *(*calloc)(struct zone *, size_t, size_t);
    void *(*valloc)(struct zone *, size_t);
    void (*free)(struct zone *, void *);
    void *(*realloc)(struct zone *, void *, size_t);
    void (*destroy)(struct zone *);
    const char *zone_name;
    unsigned (*batch_malloc)(struct zone *, size_t, void **, unsigned);
    void (*batch_free)(struct zone *, void **, unsigned);
    struct zone_introspection *introspect;
    unsigned version; /* a zone may end here: memalign needs 5, pressure_relief 8 */
    void *(*memalign)(struct zone *, size_t, size_t);
    void (*free_definite_size)(struct zone *, void *, size_t);
    size_t (*pressure_relief)(struct zone *, size_t);
    int (*claimed_address)(struct zone *, void *);
};

/* ---- the host allocator as a zone ---------------------------------------- */

static size_t host_size(struct zone *z, const void *p) { return p ? malloc_usable_size((void *)p) : 0; }
/* Clears a block from `used` on, unless it is pages of its own, which the
 * kernel cleared: glibc marks those in the word before the block. */
static void *cleared(void *p, size_t used) {
    if (!p || ((const size_t *)p)[-1] & 2) return p;
    const size_t size = malloc_usable_size(p);
    __asm__("" : "+r"(p)); /* or the compiler checks against the size asked for */
    if (size > used) memset((char *)p + used, 0, size - used);
    return p;
}
/* glibc's calloc passes over the blocks it caches for each thread, which are
 * no larger than this. */
enum { CACHED = 1032 };
static void *new_block(size_t n) { return n > CACHED ? calloc(1, n) : cleared(malloc(n), 0); }
static void *resized(void *p, size_t n) {
    const size_t used = p ? malloc_usable_size(p) : 0;
    return n || !p ? cleared(realloc(p, n), used) : realloc(p, n);
}
static void *host_malloc(struct zone *z, size_t n) { return new_block(n); }
static void *host_calloc(struct zone *z, size_t a, size_t b) { return calloc(a, b); }
static void *host_valloc(struct zone *z, size_t n) { return cleared(valloc(n), 0); }
static void host_free(struct zone *z, void *p) { free(p); }
static void *host_realloc(struct zone *z, void *p, size_t n) { return resized(p, n); }
static void host_destroy(struct zone *z) {}
static unsigned host_batch_malloc(struct zone *z, size_t n, void **out, unsigned count) {
    unsigned i = 0;
    for (; i < count; i++)
        if (!(out[i] = new_block(n))) break;
    return i;
}
static void host_batch_free(struct zone *z, void **p, unsigned count) {
    for (unsigned i = 0; i < count; i++) free(p[i]);
}
static void *host_memalign(struct zone *z, size_t a, size_t n) {
    void *p = NULL;
    return posix_memalign(&p, a < sizeof(void *) ? sizeof(void *) : a, n) ? NULL : cleared(p, 0);
}
static void host_free_sized(struct zone *z, void *p, size_t n) { free(p); }
/* Freed memory the allocator keeps goes back to the system (glibc keeps
 * it in its arenas; programs ask for this after dropping a lot, and
 * AppKit does when a window closes). Returns how much RSS dropped. */
static size_t host_pressure_relief(struct zone *z, size_t goal) {
    struct mallinfo2 before = mallinfo2();
    malloc_trim(0);
    struct mallinfo2 after = mallinfo2();
    size_t held0 = before.arena + before.hblkhd, held1 = after.arena + after.hblkhd;
    return held0 > held1 ? held0 - held1 : 0;
}
static int host_claimed(struct zone *z, void *p) { return p != NULL; }

static int intro_enumerate(uint32_t task, void *ctx, unsigned types, uint64_t zone, void *reader, void *recorder) {
    return 0;
}
static size_t intro_good_size(struct zone *z, size_t n) { return (n + 15) & ~(size_t)15; }
static int intro_check(struct zone *z) { return 1; }
static void intro_print(struct zone *z, int verbose) {}
static void intro_log(struct zone *z, void *p) {}
static void intro_nothing(struct zone *z) {}
static void intro_statistics(struct zone *z, struct zone_statistics *s) {
    struct mallinfo2 m = mallinfo2();
    s->blocks_in_use = (unsigned)m.hblks;
    s->size_in_use = s->max_size_in_use = m.uordblks + m.hblkhd;
    s->size_allocated = m.arena + m.hblkhd;
}
static int intro_unlocked(struct zone *z) { return 0; }
static struct zone_introspection host_introspection = {
    .enumerator = intro_enumerate, .good_size = intro_good_size, .check = intro_check,
    .print = intro_print, .log = intro_log, .force_lock = intro_nothing, .force_unlock = intro_nothing,
    .statistics = intro_statistics, .zone_locked = intro_unlocked, .reinit_lock = intro_nothing,
};

#define HOST_ZONE(name)                                                                              \
    {NULL, NULL, host_size, host_malloc, host_calloc, host_valloc, host_free, host_realloc,          \
     host_destroy, name, host_batch_malloc, host_batch_free, &host_introspection, 10, host_memalign, \
     host_free_sized, host_pressure_relief, host_claimed}
static struct zone default_zone = HOST_ZONE("DefaultMallocZone");
static struct zone purgeable_zone = HOST_ZONE("DefaultPurgeableMallocZone");

static int is_host(const struct zone *z) { return !z || z->malloc == host_malloc; }

/* ---- the list of zones ---------------------------------------------------- */

#define MAX_ZONES 64
static pthread_mutex_t zones_lock = PTHREAD_MUTEX_INITIALIZER;
static struct zone *zones[MAX_ZONES] = {&default_zone};
static unsigned zone_count = 1;
/* The registered zones that are the program's own, for readers that take no
 * lock. Unlike the list above, a zone here never moves while registered, so
 * a scan cannot miss it because another zone came or went. */
static struct zone *foreign[MAX_ZONES];
static unsigned foreign_end; /* slots ever used */

static void set_foreign(struct zone *old, struct zone *new) { /* zones_lock held */
    for (unsigned i = 0; i < MAX_ZONES; i++) {
        if (foreign[i] != old) continue;
        __atomic_store_n(&foreign[i], new, __ATOMIC_RELEASE);
        if (i >= foreign_end) __atomic_store_n(&foreign_end, i + 1, __ATOMIC_RELEASE);
        return;
    }
}

static int find_zone(const struct zone *z) {
    for (unsigned i = 0; i < zone_count; i++)
        if (zones[i] == z) return (int)i;
    return -1;
}
static struct zone any_zone;
static struct zone *listed(struct zone *z) { return z == &any_zone ? &default_zone : z; }
static void d_malloc_zone_register(struct zone *z) {
    z = listed(z);
    pthread_mutex_lock(&zones_lock);
    if (z && find_zone(z) < 0 && zone_count < MAX_ZONES) {
        zones[zone_count++] = z;
        if (!is_host(z)) set_foreign(NULL, z);
    }
    pthread_mutex_unlock(&zones_lock);
}
DX_FN(malloc_zone_register);
/* The last zone takes the removed one's place, as on Darwin: programs rely
 * on that to move a zone of theirs to the front. */
static void d_malloc_zone_unregister(struct zone *z) {
    z = listed(z);
    pthread_mutex_lock(&zones_lock);
    int i = find_zone(z);
    if (i >= 0) {
        zones[i] = zones[--zone_count];
        zones[zone_count] = NULL;
        if (!is_host(z)) set_foreign(z, NULL);
    }
    pthread_mutex_unlock(&zones_lock);
}
DX_FN(malloc_zone_unregister);
static int d_malloc_get_all_zones(uint32_t task, void *reader, struct zone ***out, unsigned *count) {
    *out = zones;
    *count = zone_count;
    return 0;
}
DX_FN(malloc_get_all_zones);

/* The zone that malloc goes to when it is the program's own, or NULL. */
static struct zone *front(void) {
    if (__builtin_expect(!__atomic_load_n(&foreign_end, __ATOMIC_ACQUIRE), 1)) return NULL;
    struct zone *z = __atomic_load_n(&zones[0], __ATOMIC_ACQUIRE);
    return z && z != &purgeable_zone && z->malloc != host_malloc ? z : NULL;
}
/* The program's own zone holding `p`, or NULL for a host block. */
static struct zone *foreign_owner(const void *p) {
    unsigned end = __atomic_load_n(&foreign_end, __ATOMIC_ACQUIRE);
    if (__builtin_expect(!end, 1) || !p) return NULL;
    for (unsigned i = 0; i < end; i++) {
        struct zone *z = __atomic_load_n(&foreign[i], __ATOMIC_ACQUIRE);
        if (z && z->size && z->size(z, p)) return z;
    }
    return NULL;
}

/* A new zone allocates from the host heap; its memory is not freed with it. */
static struct zone *d_malloc_create_zone(size_t start, unsigned flags) {
    struct zone *z = malloc(sizeof *z);
    if (!z) return NULL;
    *z = default_zone;
    z->zone_name = NULL;
    d_malloc_zone_register(z);
    return z;
}
DX_FN(malloc_create_zone);
static void d_malloc_destroy_zone(struct zone *z) {
    if (!z || z == &default_zone || z == &purgeable_zone || z == &any_zone) return;
    d_malloc_zone_unregister(z);
    if (!is_host(z)) {
        if (z->destroy) z->destroy(z);
        return;
    }
    free((void *)z->zone_name);
    free(z);
}
DX_FN(malloc_destroy_zone);
static struct zone *d_malloc_default_purgeable_zone(void) {
    d_malloc_zone_register(&purgeable_zone);
    return &purgeable_zone;
}
DX_FN(malloc_default_purgeable_zone);
static void d_malloc_set_zone_name(struct zone *z, const char *name) {
    if (!z || z == &default_zone || z == &purgeable_zone || z == &any_zone) return;
    char *copy = name ? strdup(name) : NULL;
    if (is_host(z)) free((void *)z->zone_name);
    z->zone_name = copy;
}
DX_FN(malloc_set_zone_name);
static const char *d_malloc_get_zone_name(struct zone *z) { return z ? z->zone_name : NULL; }
DX_FN(malloc_get_zone_name);

/* ---- allocation ------------------------------------------------------------ */

static size_t d_malloc_size(const void *p) {
    struct zone *z = foreign_owner(p);
    return z ? z->size(z, p) : host_size(NULL, p);
}
DX_FN(malloc_size);
void dx_free(void *p) {
    struct zone *z = foreign_owner(p);
    if (z) z->free(z, p);
    else free(p);
}
DX_EXPORT("_free", dx_free);
void *dx_malloc(size_t n) {
    struct zone *z = front();
    return z ? z->malloc(z, n) : new_block(n);
}
DX_EXPORT("_malloc", dx_malloc);
void *dx_calloc(size_t a, size_t b) {
    struct zone *z = front();
    return z ? z->calloc(z, a, b) : calloc(a, b);
}
DX_EXPORT("_calloc", dx_calloc);
void *dx_realloc(void *p, size_t n) {
    struct zone *z = p ? foreign_owner(p) : front();
    if (!z) return resized(p, n);
    return p ? z->realloc(z, p, n) : z->malloc(z, n);
}
DX_EXPORT("_realloc", dx_realloc);
static void *d_valloc(size_t n) {
    struct zone *z = front();
    return z ? z->valloc(z, n) : host_valloc(NULL, n);
}
DX_FN(valloc);
int dx_posix_memalign(void **out, size_t a, size_t n) {
    struct zone *z = front();
    if (!z || z->version < 5 || !z->memalign) {
        int error = posix_memalign(out, a, n);
        if (!error) cleared(*out, 0);
        return error;
    }
    if (a < sizeof(void *) || a & (a - 1)) return EINVAL;
    void *p = z->memalign(z, a, n);
    if (!p) return ENOMEM;
    *out = p;
    return 0;
}
DX_EXPORT("_posix_memalign", dx_posix_memalign);
static void *d_aligned_alloc(size_t a, size_t n) {
    void *p = NULL;
    if (!front()) return cleared(aligned_alloc(a, n), 0);
    int error = dx_posix_memalign(&p, a < sizeof(void *) ? sizeof(void *) : a, n);
    if (error) dx_set_errno(error);
    return p;
}
DX_FN(aligned_alloc);
void *dx_given(void *block) {
    struct zone *z = block ? front() : NULL;
    if (!z) return block;
    size_t n = malloc_usable_size(block);
    void *p = z->malloc(z, n);
    if (p) memcpy(p, block, n);
    free(block);
    return p;
}
static void *d_reallocf(void *p, size_t n) {
    void *r = dx_realloc(p, n);
    if (!r && n) dx_free(p);
    return r;
}
DX_FN(reallocf);

/* What malloc_default_zone returns: not in the list, it stands for whichever
 * zone is first there. */
static size_t any_size(struct zone *z, const void *p) { return d_malloc_size(p); }
static void *any_malloc(struct zone *z, size_t n) { return dx_malloc(n); }
static void *any_calloc(struct zone *z, size_t a, size_t b) { return dx_calloc(a, b); }
static void *any_valloc(struct zone *z, size_t n) { return d_valloc(n); }
static void any_free(struct zone *z, void *p) { dx_free(p); }
static void *any_realloc(struct zone *z, void *p, size_t n) { return dx_realloc(p, n); }
static void *any_memalign(struct zone *z, size_t a, size_t n) {
    void *p = NULL;
    return dx_posix_memalign(&p, a < sizeof(void *) ? sizeof(void *) : a, n) ? NULL : p;
}
static void any_free_sized(struct zone *z, void *p, size_t n) { dx_free(p); }
static struct zone any_zone = {
    NULL, NULL, any_size, any_malloc, any_calloc, any_valloc, any_free, any_realloc, host_destroy, "DefaultMallocZone",
    NULL, NULL, &host_introspection, 10, any_memalign, any_free_sized, host_pressure_relief, host_claimed,
};
static struct zone *d_malloc_default_zone(void) { return &any_zone; }
DX_FN(malloc_default_zone);

static void *d_malloc_zone_malloc(struct zone *z, size_t n) { return is_host(z) ? new_block(n) : z->malloc(z, n); }
DX_FN(malloc_zone_malloc);
static void *d_malloc_zone_calloc(struct zone *z, size_t a, size_t b) {
    return is_host(z) ? calloc(a, b) : z->calloc(z, a, b);
}
DX_FN(malloc_zone_calloc);
static void *d_malloc_zone_valloc(struct zone *z, size_t n) { return is_host(z) ? host_valloc(z, n) : z->valloc(z, n); }
DX_FN(malloc_zone_valloc);
static void *d_malloc_zone_realloc(struct zone *z, void *p, size_t n) {
    return is_host(z) ? dx_realloc(p, n) : z->realloc(z, p, n);
}
DX_FN(malloc_zone_realloc);
static void *d_malloc_zone_memalign(struct zone *z, size_t a, size_t n) {
    if (is_host(z)) return host_memalign(z, a, n);
    return z->version >= 5 && z->memalign ? z->memalign(z, a, n) : NULL;
}
DX_FN(malloc_zone_memalign);
static void d_malloc_zone_free(struct zone *z, void *p) {
    if (is_host(z)) dx_free(p);
    else z->free(z, p);
}
DX_FN(malloc_zone_free);
static unsigned d_malloc_zone_batch_malloc(struct zone *z, size_t n, void **out, unsigned count) {
    if (is_host(z)) return host_batch_malloc(z, n, out, count);
    if (z->batch_malloc) return z->batch_malloc(z, n, out, count);
    unsigned i = 0;
    for (; i < count; i++)
        if (!(out[i] = z->malloc(z, n))) break;
    return i;
}
DX_FN(malloc_zone_batch_malloc);
static void d_malloc_zone_batch_free(struct zone *z, void **p, unsigned count) {
    for (unsigned i = 0; i < count; i++) d_malloc_zone_free(z, p[i]);
}
DX_FN(malloc_zone_batch_free);
static struct zone *d_malloc_zone_from_ptr(const void *p) {
    struct zone *z = foreign_owner(p);
    return z ? z : p ? &default_zone : NULL;
}
DX_FN(malloc_zone_from_ptr);
static size_t d_malloc_zone_pressure_relief(struct zone *z, size_t goal) {
    if (is_host(z)) return host_pressure_relief(z, goal);
    return z->version >= 8 && z->pressure_relief ? z->pressure_relief(z, goal) : 0;
}
DX_FN(malloc_zone_pressure_relief);
static int d_malloc_zone_check(struct zone *z) { return 1; }
DX_FN(malloc_zone_check);
static void d_malloc_zone_print(struct zone *z, int verbose) { (void)z; (void)verbose; }
DX_FN(malloc_zone_print);
/* Set by tools that record allocations; none is here. */
static void *malloc_logger;
DX_EXPORT("_malloc_logger", &malloc_logger);
static void d_cache_simulate_memory_warning_event(uint64_t event) { (void)event; }
DX_FN(cache_simulate_memory_warning_event);
static void d_malloc_zone_statistics(struct zone *z, struct zone_statistics *s) {
    if (is_host(z) || !z->introspect || !z->introspect->statistics) intro_statistics(z, s);
    else z->introspect->statistics(z, s);
}
DX_FN(malloc_zone_statistics);
struct d_mstats {
    size_t bytes_total, chunks_used, bytes_used, chunks_free, bytes_free;
};
static struct d_mstats d_mstats(void) {
    struct mallinfo2 m = mallinfo2();
    return (struct d_mstats){m.arena + m.hblkhd, m.hblks, m.uordblks + m.hblkhd, m.ordblks, m.fordblks};
}
DX_FN(mstats);
