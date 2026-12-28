/* Internal definitions shared across src/frameworks/cxx/ modules
 * (Darwin libc++ ABI v1 and Itanium C++ ABI on x86-64). */
#ifndef BITTEN_CXX_INTERNAL_H
#define BITTEN_CXX_INTERNAL_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "dx.h"

/* ---- Darwin libc++ ABI v1 std::__1::basic_string<char> (24 bytes) ---- */
struct cxx_string {
    union {
        struct {
            uint64_t cap;
            uint64_t size;
            char *data;
        } l;
        struct {
            uint8_t size_tag;
            char data[23];
        } s;
    } u;
};
_Static_assert(sizeof(struct cxx_string) == 24, "libc++ basic_string<char> is 24 bytes");

static inline bool cxx_str_is_long(const struct cxx_string *s) {
    return (s->u.s.size_tag & 1u) != 0;
}

static inline char *cxx_str_data(struct cxx_string *s) {
    return cxx_str_is_long(s) ? s->u.l.data : s->u.s.data;
}

static inline const char *cxx_str_cdata(const struct cxx_string *s) {
    return cxx_str_is_long(s) ? s->u.l.data : s->u.s.data;
}

static inline size_t cxx_str_size(const struct cxx_string *s) {
    return cxx_str_is_long(s) ? (size_t)s->u.l.size : (size_t)(s->u.s.size_tag >> 1);
}

static inline size_t cxx_str_cap(const struct cxx_string *s) {
    return cxx_str_is_long(s) ? (size_t)((s->u.l.cap & ~1ULL) - 1) : 22u;
}

static inline void cxx_str_set_size(struct cxx_string *s, size_t n) {
    if (cxx_str_is_long(s)) {
        s->u.l.size = n;
        s->u.l.data[n] = '\0';
    } else {
        s->u.s.size_tag = (uint8_t)(n << 1);
        s->u.s.data[n] = '\0';
    }
}

static inline void cxx_str_init_empty(struct cxx_string *s) {
    memset(s, 0, sizeof *s);
}

void dx_cxx_str_grow(struct cxx_string *s, size_t need_cap);
void dx_cxx_str_init_ptr_len(struct cxx_string *s, const char *p, size_t n);
void dx_cxx_str_dtor(struct cxx_string *s);

/* ---- Itanium C++ ABI RTTI layouts & vtables (defined in rtti.c) ---- */
struct dx_type_info {
    const void *vptr;
    uintptr_t name;
};

struct dx_si_type_info {
    struct dx_type_info base;
    const struct dx_type_info *parent;
};

struct dx_vmi_base_info {
    const struct dx_type_info *type;
    intptr_t offset_flags;
};

struct dx_vmi_type_info {
    struct dx_type_info base;
    unsigned flags;
    unsigned count;
    struct dx_vmi_base_info bases[];
};

struct dx_pbase_type_info {
    struct dx_type_info base;
    unsigned flags;
    const struct dx_type_info *pointee;
};
_Static_assert(sizeof(struct dx_pbase_type_info) == 32, "Itanium __pbase_type_info LP64 size");
_Static_assert(offsetof(struct dx_pbase_type_info, pointee) == 24, "Itanium __pbase_type_info pointee offset");

enum {
    DX_VMI_BASE_VIRTUAL = 1,
    DX_VMI_BASE_PUBLIC  = 2,
    DX_VMI_OFFSET_SHIFT = 8,
    DX_VMI_NON_DIAMOND  = 1,
    DX_VMI_DIAMOND      = 2,
};

extern void *dx_cxx_typeinfo_vtable[8];
extern void *dx_cxx_class_typeinfo_vtable[8];
extern void *dx_cxx_si_typeinfo_vtable[8];
extern void *dx_cxx_vmi_typeinfo_vtable[8];
extern void *dx_cxx_fundamental_typeinfo_vtable[8];
extern void *dx_cxx_pbase_typeinfo_vtable[8];
extern void *dx_cxx_pointer_typeinfo_vtable[8];

extern const struct dx_type_info dx_cxx_ti_exception;

/* ---- exceptions (exception.c, stdexcept.c) ---- */
extern void *dx_objc_ehtype_vtable[8]; /* marks type records of Objective-C exceptions */
/* Whether a handler for `catches` takes an exception of type `thrown`. On
 * success *object, the thrown object, becomes what the handler receives. */
bool dx_cxx_can_catch(const struct dx_type_info *catches, const struct dx_type_info *thrown, void **object);
bool dx_objc_can_catch(const struct dx_type_info *catches, const struct dx_type_info *thrown, void **object);
_Noreturn void dx_cxx_terminate(void);
_Noreturn void dx_cxx_throw_bad_alloc(void);
_Noreturn void dx_cxx_throw_bad_cast(void);
_Noreturn void dx_cxx_throw_length_error(const char *what);
_Noreturn void dx_cxx_throw_out_of_range(const char *what);
_Noreturn void dx_cxx_throw_invalid_argument(const char *what);

/* ---- Darwin libc++ ios_base constants & layouts ---- */
enum {
    CXX_IOS_GOODBIT = 0x0u,
    CXX_IOS_BADBIT  = 0x1u,
    CXX_IOS_EOFBIT  = 0x2u,
    CXX_IOS_FAILBIT = 0x4u,
};

enum {
    CXX_IOS_BOOLALPHA   = 0x0001u,
    CXX_IOS_DEC         = 0x0002u,
    CXX_IOS_FIXED       = 0x0004u,
    CXX_IOS_HEX         = 0x0008u,
    CXX_IOS_INTERNAL    = 0x0010u,
    CXX_IOS_LEFT        = 0x0020u,
    CXX_IOS_OCT         = 0x0040u,
    CXX_IOS_RIGHT       = 0x0080u,
    CXX_IOS_SCIENTIFIC  = 0x0100u,
    CXX_IOS_SHOWBASE    = 0x0200u,
    CXX_IOS_SHOWPOINT   = 0x0400u,
    CXX_IOS_SHOWPOS     = 0x0800u,
    CXX_IOS_SKIPWS      = 0x1000u,
    CXX_IOS_UNITBUF     = 0x2000u,
    CXX_IOS_UPPERCASE   = 0x4000u,
    CXX_IOS_ADJUSTFIELD = CXX_IOS_LEFT | CXX_IOS_RIGHT | CXX_IOS_INTERNAL,
    CXX_IOS_BASEFIELD   = CXX_IOS_DEC | CXX_IOS_OCT | CXX_IOS_HEX,
    CXX_IOS_FLOATFIELD  = CXX_IOS_SCIENTIFIC | CXX_IOS_FIXED,
};

enum {
    CXX_IOS_APP       = 0x01u,
    CXX_IOS_ATE       = 0x02u,
    CXX_IOS_BINARY    = 0x04u,
    CXX_IOS_IN        = 0x08u,
    CXX_IOS_OUT       = 0x10u,
    CXX_IOS_TRUNC     = 0x20u,
    CXX_IOS_NOREPLACE = 0x40u,
};

#endif
