/* Itanium ABI standard libc++abi exception objects (non-throwing ABI). */
#include "darwin.h"

struct cxx_type_info { const void *vptr; const char *name; };
struct cxx_si_type_info { struct cxx_type_info ti; const struct cxx_type_info *base; };
struct cxx_exception { const void **vptr; };

extern void exc_ctor1(void *) __asm__("__ZNSt9exceptionC1Ev");
extern void exc_dtor1(void *) __asm__("__ZNSt9exceptionD1Ev");
extern const char *exc_what(const void *) __asm__("__ZNKSt9exception4whatEv");
extern const void *exc_vtable[] __asm__("__ZTVSt9exception");
extern const struct cxx_type_info exc_ti __asm__("__ZTISt9exception");
extern const char exc_ts[] __asm__("__ZTSSt9exception");

extern void bad_alloc_ctor1(void *) __asm__("__ZNSt9bad_allocC1Ev");
extern void bad_alloc_ctor2(void *) __asm__("__ZNSt9bad_allocC2Ev");
extern void bad_alloc_dtor1(void *) __asm__("__ZNSt9bad_allocD1Ev");
extern const char *bad_alloc_what(const void *) __asm__("__ZNKSt9bad_alloc4whatEv");
extern const void *bad_alloc_vtable[] __asm__("__ZTVSt9bad_alloc");
extern const struct cxx_si_type_info bad_alloc_ti __asm__("__ZTISt9bad_alloc");
extern const char bad_alloc_ts[] __asm__("__ZTSSt9bad_alloc");

extern void bad_exc_ctor1(void *) __asm__("__ZNSt13bad_exceptionC1Ev");
extern void bad_exc_dtor2(void *) __asm__("__ZNSt13bad_exceptionD2Ev");
extern const char *bad_exc_what(const void *) __asm__("__ZNKSt13bad_exception4whatEv");
extern const void *bad_exc_vtable[] __asm__("__ZTVSt13bad_exception");
extern const struct cxx_si_type_info bad_exc_ti __asm__("__ZTISt13bad_exception");
extern const char bad_exc_ts[] __asm__("__ZTSSt13bad_exception");

int main(void) {
    struct cxx_exception ex = {0}, ba1 = {0}, ba2 = {0}, be = {0};

    exc_ctor1(&ex);
    CHECK(ex.vptr == exc_vtable + 2);
    CHECK(ex.vptr[-1] == &exc_ti && exc_ti.name == exc_ts && !strcmp(exc_ts, "St9exception"));
    CHECK(!strcmp(exc_what(&ex), "std::exception"));
    CHECK(!strcmp(((const char *(*)(const void *))ex.vptr[2])(&ex), "std::exception"));
    exc_dtor1(&ex);

    bad_alloc_ctor1(&ba1);
    bad_alloc_ctor2(&ba2);
    CHECK(ba1.vptr == bad_alloc_vtable + 2 && ba1.vptr == ba2.vptr);
    CHECK(ba1.vptr[-1] == &bad_alloc_ti);
    CHECK(bad_alloc_ti.ti.name == bad_alloc_ts && !strcmp(bad_alloc_ts, "St9bad_alloc"));
    CHECK(bad_alloc_ti.base == &exc_ti);
    CHECK(!strcmp(bad_alloc_what(&ba1), "std::bad_alloc"));
    CHECK(!strcmp(((const char *(*)(const void *))ba2.vptr[2])(&ba2), "std::bad_alloc"));
    bad_alloc_dtor1(&ba1);
    ((void (*)(void *))ba2.vptr[0])(&ba2);

    /* Virtual deleting destructor (D0Ev at vptr[1]) on a heap object. */
    struct cxx_exception *heap = malloc(sizeof *heap);
    CHECK(heap != 0);
    bad_alloc_ctor1(heap);
    ((void (*)(void *))heap->vptr[1])(heap);

    bad_exc_ctor1(&be);
    CHECK(be.vptr == bad_exc_vtable + 2);
    CHECK(be.vptr[-1] == &bad_exc_ti && bad_exc_ti.base == &exc_ti);
    CHECK(bad_exc_ti.ti.name == bad_exc_ts && !strcmp(bad_exc_ts, "St13bad_exception"));
    CHECK(!strcmp(bad_exc_what(&be), "std::bad_exception"));
    CHECK(!strcmp(((const char *(*)(const void *))be.vptr[2])(&be), "std::bad_exception"));
    bad_exc_dtor2(&be);

    puts("cxx exception objects ok");
    return 0;
}
