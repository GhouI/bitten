/* Itanium ABI type_info records for fundamental types. The inline libc++
 * type_info name/hash/comparison operations read the name field directly.
 * This does not implement exception matching or dynamic_cast. */
#include "dx.h"

struct dx_type_info {
    const void *vptr;
    const char *name;
};

static const void *fundamental_vtable[8];
static const void *pointer_vtable[8];

#define FUNDAMENTAL(code)                                                       \
    static const struct dx_type_info ti_##code = {                              \
        &fundamental_vtable[2], #code                                          \
    };                                                                          \
    DX_EXPORT("__ZTI" #code, &ti_##code)

FUNDAMENTAL(v); /* void */
FUNDAMENTAL(b); /* bool */
FUNDAMENTAL(c); /* char */
FUNDAMENTAL(a); /* signed char */
FUNDAMENTAL(h); /* unsigned char */
FUNDAMENTAL(w); /* wchar_t */
FUNDAMENTAL(s); /* short */
FUNDAMENTAL(t); /* unsigned short */
FUNDAMENTAL(i); /* int */
FUNDAMENTAL(j); /* unsigned int */
FUNDAMENTAL(l); /* long */
FUNDAMENTAL(m); /* unsigned long */
FUNDAMENTAL(x); /* long long */
FUNDAMENTAL(y); /* unsigned long long */
FUNDAMENTAL(f); /* float */
FUNDAMENTAL(d); /* double */
FUNDAMENTAL(e); /* long double */

/* __pbase_type_info appends a qualification word and pointee RTTI. */
static const struct {
    struct dx_type_info base;
    unsigned flags;
    const struct dx_type_info *pointee;
} ti_Pv = { { &pointer_vtable[2], "Pv" }, 0, &ti_v };
DX_EXPORT("__ZTIPv", &ti_Pv);
