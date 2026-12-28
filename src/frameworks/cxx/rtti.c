/* Itanium C++ ABI RTTI records (std::type_info hierarchy, fundamental and
 * pointer type_info tables). */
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
