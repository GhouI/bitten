/* Itanium C++ ABI RTTI (fundamental, pointer, const-pointer type_info),
 * standard libc++abi exception objects, and __cxa_demangle tests. */
#include "darwin.h"

struct cxx_type_info { const void *vptr; const char *name; };
struct cxx_si_type_info { struct cxx_type_info ti; const struct cxx_type_info *base; };
struct cxx_ptr_type_info { struct cxx_type_info ti; unsigned flags; const struct cxx_type_info *pointee; };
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

extern const void *class_ti_vt[] __asm__("__ZTVN10__cxxabiv117__class_type_infoE");
extern const void *si_ti_vt[] __asm__("__ZTVN10__cxxabiv120__si_class_type_infoE");
extern const void *fund_ti_vt[] __asm__("__ZTVN10__cxxabiv123__fundamental_type_infoE");
extern const void *ptr_ti_vt[] __asm__("__ZTVN10__cxxabiv119__pointer_type_infoE");

extern const struct cxx_type_info ti_bool __asm__("__ZTIb");
extern const char ts_bool[] __asm__("__ZTSb");
extern const struct cxx_type_info ti_double __asm__("__ZTId");
extern const struct cxx_type_info ti_int __asm__("__ZTIi");
extern const char ts_int[] __asm__("__ZTSi");
extern const struct cxx_type_info ti_void __asm__("__ZTIv");
extern const struct cxx_type_info ti_nullptr __asm__("__ZTIDn");
extern const struct cxx_ptr_type_info ti_pv __asm__("__ZTIPv");
extern const struct cxx_ptr_type_info ti_pkc __asm__("__ZTIPKc");
extern const char ts_pkc[] __asm__("__ZTSPKc");
extern const struct cxx_type_info ti_char __asm__("__ZTIc");

extern const void *dyn_cast(const void *, const void *, const void *, long) __asm__("___dynamic_cast");
extern char *demangle(const char *, char *, size_t *, int *) __asm__("___cxa_demangle");

int main(void) {
    /* 1. Standard exception objects + dynamic_cast across std::exception hierarchy */
    struct cxx_exception ex = {0}, ba1 = {0}, ba2 = {0}, be = {0};

    exc_ctor1(&ex);
    CHECK(ex.vptr == exc_vtable + 2);
    CHECK(ex.vptr[-1] == &exc_ti && exc_ti.vptr == class_ti_vt + 2);
    CHECK(exc_ti.name == exc_ts && !strcmp(exc_ts, "St9exception"));
    CHECK(!strcmp(exc_what(&ex), "std::exception"));
    CHECK(!strcmp(((const char *(*)(const void *))ex.vptr[2])(&ex), "std::exception"));
    CHECK(dyn_cast(&ex, &exc_ti, &bad_alloc_ti, 0) == NULL);
    exc_dtor1(&ex);

    bad_alloc_ctor1(&ba1);
    bad_alloc_ctor2(&ba2);
    CHECK(ba1.vptr == bad_alloc_vtable + 2 && ba1.vptr == ba2.vptr);
    CHECK(ba1.vptr[-1] == &bad_alloc_ti && bad_alloc_ti.ti.vptr == si_ti_vt + 2);
    CHECK(bad_alloc_ti.ti.name == bad_alloc_ts && !strcmp(bad_alloc_ts, "St9bad_alloc"));
    CHECK(bad_alloc_ti.base == &exc_ti);
    CHECK(!strcmp(bad_alloc_what(&ba1), "std::bad_alloc"));
    CHECK(!strcmp(((const char *(*)(const void *))ba2.vptr[2])(&ba2), "std::bad_alloc"));
    CHECK(dyn_cast(&ba1, &exc_ti, &bad_alloc_ti, 0) == &ba1);
    CHECK(dyn_cast(&ba1, &exc_ti, &bad_exc_ti, 0) == NULL);
    bad_alloc_dtor1(&ba1);
    ((void (*)(void *))ba2.vptr[0])(&ba2);

    struct cxx_exception *heap = malloc(sizeof *heap);
    CHECK(heap != NULL);
    bad_alloc_ctor1(heap);
    ((void (*)(void *))heap->vptr[1])(heap); /* D0 deleting dtor */

    bad_exc_ctor1(&be);
    CHECK(be.vptr == bad_exc_vtable + 2);
    CHECK(be.vptr[-1] == &bad_exc_ti && bad_exc_ti.base == &exc_ti);
    CHECK(bad_exc_ti.ti.name == bad_exc_ts && !strcmp(bad_exc_ts, "St13bad_exception"));
    CHECK(!strcmp(bad_exc_what(&be), "std::bad_exception"));
    CHECK(dyn_cast(&be, &exc_ti, &bad_exc_ti, 0) == &be);
    bad_exc_dtor2(&be);

    /* 2. Fundamental, pointer, and const-pointer RTTI */
    CHECK(ti_bool.vptr == fund_ti_vt + 2 && ti_bool.name == ts_bool && !strcmp(ts_bool, "b"));
    CHECK(ti_int.vptr == fund_ti_vt + 2 && ti_int.name == ts_int && !strcmp(ts_int, "i"));
    CHECK(!strcmp(ti_double.name, "d") && !strcmp(ti_void.name, "v") && !strcmp(ti_nullptr.name, "Dn"));
    CHECK(ti_pv.ti.vptr == ptr_ti_vt + 2 && !strcmp(ti_pv.ti.name, "Pv"));
    CHECK(ti_pv.flags == 0 && ti_pv.pointee == &ti_void);
    CHECK(ti_pkc.ti.vptr == ptr_ti_vt + 2 && ti_pkc.ti.name == ts_pkc && !strcmp(ts_pkc, "PKc"));
    CHECK(ti_pkc.flags == 1 && ti_pkc.pointee == &ti_char);

    /* 3. __cxa_demangle contract (status 0, -2, -3, realloc & fresh alloc) */
    int status = 99;
    size_t cap = 1;
    char *buf = malloc(cap);
    CHECK(buf != NULL);
    char *name = demangle("_ZN3foo3barEi", buf, &cap, &status);
    CHECK(name != NULL && status == 0 && !strcmp(name, "foo::bar(int)") && cap >= strlen(name) + 1);
    /* Reuse larger buffer without shrinking */
    size_t prev_cap = cap;
    char *reused = demangle("St9exception", name, &cap, &status);
    CHECK(reused == name && status == 0 && !strcmp(reused, "std::exception") && cap >= prev_cap);
    free(reused);

    /* Fresh allocation with NULL buffer */
    size_t out_len = 0;
    name = demangle("_ZN3foo3barEi", NULL, &out_len, &status);
    CHECK(name != NULL && status == 0 && !strcmp(name, "foo::bar(int)") && out_len >= strlen(name) + 1);
    free(name);

    /* Invalid mangled name -> status == -2 */
    status = 99;
    CHECK(demangle("_not_a_C++_name", NULL, NULL, &status) == NULL && status == -2);

    /* Invalid arguments -> status == -3 */
    status = 99;
    CHECK(demangle(NULL, NULL, NULL, &status) == NULL && status == -3);
    char small[4];
    status = 99;
    CHECK(demangle("_ZN3foo3barEi", small, NULL, &status) == NULL && status == -3);

    puts("cxx rtti ok");
    return 0;
}
