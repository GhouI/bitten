/* malloc zones: a program can register its own zone, move it to the front of
 * the list, and have free, realloc and malloc_size find its blocks. The zone
 * in front is where malloc goes, and malloc_default_zone's is not in the list
 * but stands for that one (as jemalloc's zone.c, which relies on it, says). */
#include "darwin.h"

typedef struct zone zone_t;
struct zone {
    void *reserved1, *reserved2;
    size_t (*size)(zone_t *, const void *);
    void *(*malloc)(zone_t *, size_t);
    void *(*calloc)(zone_t *, size_t, size_t);
    void *(*valloc)(zone_t *, size_t);
    void (*free)(zone_t *, void *);
    void *(*realloc)(zone_t *, void *, size_t);
    void (*destroy)(zone_t *);
    const char *zone_name;
    unsigned (*batch_malloc)(zone_t *, size_t, void **, unsigned);
    void (*batch_free)(zone_t *, void **, unsigned);
    void *introspect;
    unsigned version;
    void *(*memalign)(zone_t *, size_t, size_t);
    void (*free_definite_size)(zone_t *, void *, size_t);
    size_t (*pressure_relief)(zone_t *, size_t);
    int (*claimed_address)(zone_t *, void *);
};
zone_t *malloc_default_zone(void);
zone_t *malloc_default_purgeable_zone(void);
int malloc_get_all_zones(unsigned, void *, zone_t ***, unsigned *);
void malloc_zone_register(zone_t *);
void malloc_zone_unregister(zone_t *);
zone_t *malloc_zone_from_ptr(const void *);
void *malloc_zone_malloc(zone_t *, size_t);
void *malloc_zone_memalign(zone_t *, size_t, size_t);
unsigned malloc_zone_batch_malloc(zone_t *, size_t, void **, unsigned);
size_t malloc_zone_pressure_relief(zone_t *, size_t);
size_t malloc_size(const void *);
void *realloc(void *, size_t);

void *_Znwm(size_t);
void _ZdlPv(void *);
char *strdup(const char *);
void *calloc(size_t, size_t);
int asprintf(char **, const char *, ...);
void *CFAllocatorAllocate(const void *, long, unsigned long);
void CFAllocatorDeallocate(const void *, void *);

static char pool[4096];
static int freed, resized;
static size_t pool_size(zone_t *z, const void *p) {
    return (const char *)p >= pool && (const char *)p < pool + sizeof pool ? 64 : 0;
}
static void *pool_malloc(zone_t *z, size_t n) { return pool + 128; }
static void *pool_calloc(zone_t *z, size_t a, size_t b) { return pool + 192; }
static void pool_free(zone_t *z, void *p) { freed++; }
static void *pool_realloc(zone_t *z, void *p, size_t n) { resized++; return pool + 256; }

int main(void) {
    static zone_t mine;
    zone_t **all, *def = malloc_default_zone(), *purgeable = malloc_default_purgeable_zone();
    unsigned n = 0;
    CHECK(def && purgeable && def != purgeable);
    CHECK(malloc_get_all_zones(0, 0, &all, &n) == 0 && n == 2);
    zone_t *system = all[0];
    CHECK(system != def && all[1] == purgeable);
    CHECK(def->introspect != 0 && system->introspect != 0);

    mine = *def;
    mine.size = pool_size;
    mine.malloc = pool_malloc;
    mine.calloc = pool_calloc;
    mine.free = pool_free;
    mine.realloc = pool_realloc;
    mine.zone_name = "Mine";
    malloc_zone_register(&mine);
    /* the way a program puts its zone first */
    malloc_zone_unregister(system);
    malloc_zone_register(system);
    malloc_zone_unregister(purgeable);
    malloc_zone_register(purgeable);
    CHECK(malloc_get_all_zones(0, 0, &all, &n) == 0 && n == 3);
    CHECK(all[0] == &mine);

    void *p = malloc_zone_malloc(&mine, 10);
    CHECK(p == pool + 128 && malloc_size(p) == 64 && malloc_zone_from_ptr(p) == &mine);
    CHECK(realloc(p, 100) == pool + 256 && resized == 1);
    free(p);
    CHECK(freed == 1);

    /* an older zone: what it lacks is not taken from the default zone, and
     * fields its version does not have are not looked at */
    void *few[2];
    mine.version = 4;
    mine.batch_malloc = 0;
    mine.memalign = (void *)1;
    mine.pressure_relief = (void *)1;
    CHECK(malloc_zone_batch_malloc(&mine, 10, few, 2) == 2 && few[0] == pool + 128);
    CHECK(malloc_zone_memalign(&mine, 64, 10) == 0);
    CHECK(malloc_zone_pressure_relief(&mine, 0) == 0);

    /* malloc, what stands for it and what gives the program a block to free */
    CHECK(malloc(100) == pool + 128 && calloc(1, 100) == pool + 192 && realloc(0, 10) == pool + 128);
    CHECK(malloc_zone_malloc(def, 10) == pool + 128 && def->malloc(def, 10) == pool + 128);
    CHECK(_Znwm(10) == pool + 128);
    CHECK(strdup("given") == pool + 128 && !strcmp(pool + 128, "given"));
    char *text = 0;
    CHECK(asprintf(&text, "%d", 42) == 2 && text == pool + 128 && !strcmp(text, "42"));
    CHECK(CFAllocatorAllocate(0, 10, 0) == pool + 128);
    _ZdlPv(text);
    CFAllocatorDeallocate(0, text);
    CHECK(freed == 3);
    /* the system's own zone is still its own */
    void *q = malloc_zone_malloc(system, 100);
    CHECK(q != pool + 128 && malloc_size(q) >= 100 && malloc_zone_from_ptr(q) == system);
    q = realloc(q, 1000);
    CHECK(q && malloc_size(q) >= 1000 && malloc_zone_from_ptr(q) == system);
    free(q);
    malloc_zone_unregister(&mine);
    CHECK(malloc_get_all_zones(0, 0, &all, &n) == 0 && n == 2);
    q = malloc(100);
    CHECK(q != pool + 128 && malloc_zone_from_ptr(q) == system);
    free(q);

    /* blocks come cleared, whatever was in the memory before */
    static const size_t sizes[] = {1, 24, 200, 1032, 5000, 70000};
    for (int s = 0; s < 6; s++) {
        void *old[8];
        for (int i = 0; i < 8; i++) old[i] = memset(malloc(sizes[s]), 0xaa, sizes[s]);
        for (int i = 0; i < 8; i++) free(old[i]);
        for (int i = 0; i < 8; i++) {
            unsigned char *b = old[i] = i < 6 ? malloc(sizes[s]) : malloc_zone_memalign(def, 64, sizes[s]);
            for (size_t k = 0; k < sizes[s]; k++) CHECK(!b[k]);
        }
        for (int i = 0; i < 8; i++) {
            unsigned char *b = realloc(memset(old[i], 0xbb, sizes[s]), sizes[s] * 2);
            CHECK(b[0] == 0xbb && b[sizes[s] - 1] == 0xbb);
            for (size_t k = malloc_size(b); k > sizes[s] + 32; k--) CHECK(!b[k - 1]);
            free(b);
        }
    }
    CHECK(freed == 3 && resized == 1);
    puts("malloc zones ok");
    return 0;
}
