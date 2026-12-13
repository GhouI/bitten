/* Itanium C++ ABI RTTI records (std::type_info hierarchy, fundamental and
 * pointer type_info tables) and standard libc++abi exception objects. */
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

#include "cxx_internal.h"

/* ---- Itanium ABI std::type_info & __cxxabiv1 RTTI class hierarchy ---- */

static void d_typeinfo_dtor(void *self) { (void)self; }
static void d_typeinfo_dtor_del(void *self) { free(self); }

static const char ts_type_info[]             = "St9type_info";
static const char ts_class_ti[]              = "N10__cxxabiv117__class_type_infoE";
static const char ts_si_class_ti[]           = "N10__cxxabiv120__si_class_type_infoE";
static const char ts_vmi_class_ti[]          = "N10__cxxabiv121__vmi_class_type_infoE";
static const char ts_fundamental_ti[]        = "N10__cxxabiv123__fundamental_type_infoE";
static const char ts_pbase_ti[]              = "N10__cxxabiv117__pbase_type_infoE";
static const char ts_pointer_ti[]            = "N10__cxxabiv119__pointer_type_infoE";
static const char ts_pointer_to_member_ti[]  = "N10__cxxabiv129__pointer_to_member_type_infoE";
static const char ts_array_ti[]              = "N10__cxxabiv117__array_type_infoE";
static const char ts_function_ti[]           = "N10__cxxabiv120__function_type_infoE";
static const char ts_enum_ti[]               = "N10__cxxabiv116__enum_type_infoE";

static const struct dx_type_info ti_type_info = {
    &dx_cxx_class_typeinfo_vtable[2], (uintptr_t)ts_type_info,
};
static const struct dx_si_type_info ti_class_ti = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_class_ti }, &ti_type_info,
};
static const struct dx_si_type_info ti_si_class_ti = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_si_class_ti }, &ti_class_ti.base,
};
static const struct dx_si_type_info ti_vmi_class_ti = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_vmi_class_ti }, &ti_class_ti.base,
};
static const struct dx_si_type_info ti_fundamental_ti = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_fundamental_ti }, &ti_type_info,
};
static const struct dx_si_type_info ti_pbase_ti = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_pbase_ti }, &ti_type_info,
};
static const struct dx_si_type_info ti_pointer_ti = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_pointer_ti }, &ti_pbase_ti.base,
};
static const struct dx_si_type_info ti_pointer_to_member_ti = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_pointer_to_member_ti }, &ti_pbase_ti.base,
};
static const struct dx_si_type_info ti_array_ti = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_array_ti }, &ti_type_info,
};
static const struct dx_si_type_info ti_function_ti = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_function_ti }, &ti_type_info,
};
static const struct dx_si_type_info ti_enum_ti = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_enum_ti }, &ti_type_info,
};

#define DEFINE_TI_VTABLE(sym, ti_ref) \
    void *sym[8] = { NULL, (void *)&(ti_ref), (void *)d_typeinfo_dtor, (void *)d_typeinfo_dtor_del }

DEFINE_TI_VTABLE(dx_cxx_typeinfo_vtable,            ti_type_info);
DEFINE_TI_VTABLE(dx_cxx_class_typeinfo_vtable,      ti_class_ti);
DEFINE_TI_VTABLE(dx_cxx_si_typeinfo_vtable,         ti_si_class_ti);
DEFINE_TI_VTABLE(dx_cxx_vmi_typeinfo_vtable,        ti_vmi_class_ti);
DEFINE_TI_VTABLE(dx_cxx_fundamental_typeinfo_vtable, ti_fundamental_ti);
DEFINE_TI_VTABLE(dx_cxx_pbase_typeinfo_vtable,      ti_pbase_ti);
DEFINE_TI_VTABLE(dx_cxx_pointer_typeinfo_vtable,    ti_pointer_ti);
static DEFINE_TI_VTABLE(dx_cxx_ptm_typeinfo_vtable,      ti_pointer_to_member_ti);
static DEFINE_TI_VTABLE(dx_cxx_array_typeinfo_vtable,    ti_array_ti);
static DEFINE_TI_VTABLE(dx_cxx_function_typeinfo_vtable, ti_function_ti);
static DEFINE_TI_VTABLE(dx_cxx_enum_typeinfo_vtable,     ti_enum_ti);
#undef DEFINE_TI_VTABLE

DX_EXPORT("__ZTVSt9type_info", dx_cxx_typeinfo_vtable);
DX_EXPORT("__ZTISt9type_info", &ti_type_info);
DX_EXPORT("__ZTSSt9type_info", ts_type_info);
DX_EXPORT("__ZNSt9type_infoD0Ev", d_typeinfo_dtor_del);
DX_EXPORT("__ZNSt9type_infoD1Ev", d_typeinfo_dtor);
DX_EXPORT("__ZNSt9type_infoD2Ev", d_typeinfo_dtor);

#define EXPORT_ABI_TI(mangled, vtable, ti_obj, ts_obj)     \
    DX_EXPORT("__ZTV" mangled, vtable);                    \
    DX_EXPORT("__ZTI" mangled, &(ti_obj));                 \
    DX_EXPORT("__ZTS" mangled, ts_obj);                    \
    DX_EXPORT("__Z" mangled "D0Ev", d_typeinfo_dtor_del);  \
    DX_EXPORT("__Z" mangled "D1Ev", d_typeinfo_dtor);      \
    DX_EXPORT("__Z" mangled "D2Ev", d_typeinfo_dtor)

EXPORT_ABI_TI("N10__cxxabiv117__class_type_infoE",
              dx_cxx_class_typeinfo_vtable, ti_class_ti, ts_class_ti);
EXPORT_ABI_TI("N10__cxxabiv120__si_class_type_infoE",
              dx_cxx_si_typeinfo_vtable, ti_si_class_ti, ts_si_class_ti);
EXPORT_ABI_TI("N10__cxxabiv121__vmi_class_type_infoE",
              dx_cxx_vmi_typeinfo_vtable, ti_vmi_class_ti, ts_vmi_class_ti);
EXPORT_ABI_TI("N10__cxxabiv123__fundamental_type_infoE",
              dx_cxx_fundamental_typeinfo_vtable, ti_fundamental_ti, ts_fundamental_ti);
EXPORT_ABI_TI("N10__cxxabiv117__pbase_type_infoE",
              dx_cxx_pbase_typeinfo_vtable, ti_pbase_ti, ts_pbase_ti);
EXPORT_ABI_TI("N10__cxxabiv119__pointer_type_infoE",
              dx_cxx_pointer_typeinfo_vtable, ti_pointer_ti, ts_pointer_ti);
EXPORT_ABI_TI("N10__cxxabiv129__pointer_to_member_type_infoE",
              dx_cxx_ptm_typeinfo_vtable, ti_pointer_to_member_ti, ts_pointer_to_member_ti);
EXPORT_ABI_TI("N10__cxxabiv117__array_type_infoE",
              dx_cxx_array_typeinfo_vtable, ti_array_ti, ts_array_ti);
EXPORT_ABI_TI("N10__cxxabiv120__function_type_infoE",
              dx_cxx_function_typeinfo_vtable, ti_function_ti, ts_function_ti);
EXPORT_ABI_TI("N10__cxxabiv116__enum_type_infoE",
              dx_cxx_enum_typeinfo_vtable, ti_enum_ti, ts_enum_ti);
#undef EXPORT_ABI_TI

/* ---- Fundamental, T*, and const T* type_info records (Itanium ABI 2.9.5) ---- */

enum { DX_PBASE_CONST_MASK = 0x1u };

#define EXPORT_FUNDAMENTAL(code)                                              \
    static const char ts_##code[] = #code;                                    \
    static const struct dx_type_info ti_##code = {                            \
        &dx_cxx_fundamental_typeinfo_vtable[2], (uintptr_t)ts_##code,         \
    };                                                                        \
    static const char ts_P##code[] = "P" #code;                               \
    static const struct dx_pbase_type_info ti_P##code = {                     \
        { &dx_cxx_pointer_typeinfo_vtable[2], (uintptr_t)ts_P##code },        \
        0u,                                                                   \
        &ti_##code,                                                           \
    };                                                                        \
    static const char ts_PK##code[] = "PK" #code;                             \
    static const struct dx_pbase_type_info ti_PK##code = {                    \
        { &dx_cxx_pointer_typeinfo_vtable[2], (uintptr_t)ts_PK##code },       \
        DX_PBASE_CONST_MASK,                                                  \
        &ti_##code,                                                           \
    };                                                                        \
    DX_EXPORT("__ZTS" #code, ts_##code);                                      \
    DX_EXPORT("__ZTI" #code, &ti_##code);                                     \
    DX_EXPORT("__ZTSP" #code, ts_P##code);                                    \
    DX_EXPORT("__ZTIP" #code, &ti_P##code);                                   \
    DX_EXPORT("__ZTSPK" #code, ts_PK##code);                                  \
    DX_EXPORT("__ZTIPK" #code, &ti_PK##code)

EXPORT_FUNDAMENTAL(v);  /* void */
EXPORT_FUNDAMENTAL(b);  /* bool */
EXPORT_FUNDAMENTAL(c);  /* char */
EXPORT_FUNDAMENTAL(a);  /* signed char */
EXPORT_FUNDAMENTAL(h);  /* unsigned char */
EXPORT_FUNDAMENTAL(w);  /* wchar_t */
EXPORT_FUNDAMENTAL(s);  /* short */
EXPORT_FUNDAMENTAL(t);  /* unsigned short */
EXPORT_FUNDAMENTAL(i);  /* int */
EXPORT_FUNDAMENTAL(j);  /* unsigned int */
EXPORT_FUNDAMENTAL(l);  /* long */
EXPORT_FUNDAMENTAL(m);  /* unsigned long */
EXPORT_FUNDAMENTAL(x);  /* long long */
EXPORT_FUNDAMENTAL(y);  /* unsigned long long */
EXPORT_FUNDAMENTAL(f);  /* float */
EXPORT_FUNDAMENTAL(d);  /* double */
EXPORT_FUNDAMENTAL(e);  /* long double */
EXPORT_FUNDAMENTAL(Dn); /* decltype(nullptr) */
EXPORT_FUNDAMENTAL(Ds); /* char16_t */
EXPORT_FUNDAMENTAL(Di); /* char32_t */
#undef EXPORT_FUNDAMENTAL

/* ---- Standard libc++abi exception objects (non-throwing ABI) ----
 * Vtable layout: [offset-to-top, RTTI, D1 complete dtor, D0 deleting dtor, what()]. */

static void d_std_exception_dtor(void *self) { (void)self; }
static void d_std_exception_delete(void *self) { free(self); }

static const char d_ts_exception[] = "St9exception";
const struct dx_type_info dx_cxx_ti_exception = {
    &dx_cxx_class_typeinfo_vtable[2], (uintptr_t)d_ts_exception,
};
DX_EXPORT("__ZTSSt9exception", d_ts_exception);
DX_EXPORT("__ZTISt9exception", &dx_cxx_ti_exception);

#define DX_STANDARD_EXCEPTION(tag, mangled, message, typeinfo)  \
    static const char *d_##tag##_what(const void *self) {       \
        (void)self;                                             \
        return (message);                                       \
    }                                                           \
    static void *d_##tag##_vtable[] = {                         \
        NULL,                                                   \
        (void *)&(typeinfo),                                    \
        (void *)d_std_exception_dtor,                           \
        (void *)d_std_exception_delete,                         \
        (void *)d_##tag##_what,                                 \
    };                                                          \
    static void d_##tag##_ctor(void *self) {                    \
        if (self) *(void ***)self = &d_##tag##_vtable[2];       \
    }                                                           \
    DX_EXPORT("__ZTVSt" mangled, d_##tag##_vtable);             \
    DX_EXPORT("__ZNSt" mangled "C1Ev", d_##tag##_ctor);         \
    DX_EXPORT("__ZNSt" mangled "C2Ev", d_##tag##_ctor);         \
    DX_EXPORT("__ZNSt" mangled "D0Ev", d_std_exception_delete); \
    DX_EXPORT("__ZNSt" mangled "D1Ev", d_std_exception_dtor);   \
    DX_EXPORT("__ZNSt" mangled "D2Ev", d_std_exception_dtor);   \
    DX_EXPORT("__ZNKSt" mangled "4whatEv", d_##tag##_what)

static const char d_ts_bad_alloc[] = "St9bad_alloc";
static const struct dx_si_type_info d_ti_bad_alloc = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)d_ts_bad_alloc }, &dx_cxx_ti_exception,
};
DX_EXPORT("__ZTSSt9bad_alloc", d_ts_bad_alloc);
DX_EXPORT("__ZTISt9bad_alloc", &d_ti_bad_alloc);
DX_STANDARD_EXCEPTION(bad_alloc, "9bad_alloc", "std::bad_alloc", d_ti_bad_alloc);

static const char d_ts_bad_exception[] = "St13bad_exception";
static const struct dx_si_type_info d_ti_bad_exception = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)d_ts_bad_exception }, &dx_cxx_ti_exception,
};
DX_EXPORT("__ZTSSt13bad_exception", d_ts_bad_exception);
DX_EXPORT("__ZTISt13bad_exception", &d_ti_bad_exception);
DX_STANDARD_EXCEPTION(bad_exception, "13bad_exception", "std::bad_exception", d_ti_bad_exception);

DX_STANDARD_EXCEPTION(exception, "9exception", "std::exception", dx_cxx_ti_exception);
#undef DX_STANDARD_EXCEPTION

static const char d_ts_logic_error[] = "St11logic_error";
static const struct dx_si_type_info d_ti_logic_error = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)d_ts_logic_error }, &dx_cxx_ti_exception,
};
static const char d_ts_length_error[] = "St12length_error";
static const struct dx_si_type_info d_ti_length_error = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)d_ts_length_error }, &d_ti_logic_error.base,
};
static const char *d_length_error_what(const void *self) {
    (void)self;
    return "std::length_error";
}
static void *d_length_error_vtable[6] = {
    NULL, (void *)&d_ti_length_error,
    (void *)d_std_exception_dtor, (void *)d_std_exception_delete, (void *)d_length_error_what, NULL,
};
DX_EXPORT("__ZTSSt11logic_error", d_ts_logic_error);
DX_EXPORT("__ZTISt11logic_error", &d_ti_logic_error);
DX_EXPORT("__ZTSSt12length_error", d_ts_length_error);
DX_EXPORT("__ZTISt12length_error", &d_ti_length_error);
DX_EXPORT("__ZTVSt12length_error", d_length_error_vtable);

static void d_logic_error_ctor(void *self, const char *msg) {
    (void)self;
    (void)msg;
}
DX_EXPORT("__ZNSt11logic_errorC1EPKc", d_logic_error_ctor);
DX_EXPORT("__ZNSt11logic_errorC2EPKc", d_logic_error_ctor);
DX_EXPORT("__ZNSt12length_errorD0Ev", d_std_exception_delete);
DX_EXPORT("__ZNSt12length_errorD1Ev", d_std_exception_dtor);
DX_EXPORT("__ZNSt12length_errorD2Ev", d_std_exception_dtor);

static void d_throw_system_error(int ev, const char *what) {
    dx_fatal("libc++: system_error(%d): %s", ev, what ? what : "");
}
DX_EXPORT("__ZNSt3__120__throw_system_errorEiPKc", d_throw_system_error);

static void *d___cxa_allocate_exception(size_t sz) {
    return calloc(1, sz + 128);
}
DX_EXPORT("___cxa_allocate_exception", d___cxa_allocate_exception);

static void d___cxa_free_exception(void *p) { free(p); }
DX_EXPORT("___cxa_free_exception", d___cxa_free_exception);

static void d___cxa_throw(void *obj, void *tinfo, void (*dtor)(void *)) {
    (void)obj;
    (void)tinfo;
    (void)dtor;
    dx_fatal("libc++abi: uncaught C++ exception");
}
DX_EXPORT("___cxa_throw", d___cxa_throw);

static void *d___cxa_begin_catch(void *ex) { return ex; }
DX_EXPORT("___cxa_begin_catch", d___cxa_begin_catch);

static void d___cxa_end_catch(void) {}
DX_EXPORT("___cxa_end_catch", d___cxa_end_catch);

static int d___gxx_personality_v0(int version, int actions, uint64_t ex_class, void *ex_obj, void *ctx) {
    (void)version;
    (void)actions;
    (void)ex_class;
    (void)ex_obj;
    (void)ctx;
    return 8; /* _URC_CONTINUE_UNWIND */
}
DX_EXPORT("___gxx_personality_v0", d___gxx_personality_v0);
