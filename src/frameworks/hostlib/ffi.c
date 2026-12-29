/* libffi, whose types are the same on both systems on x86-64: ffi_type and
 * ffi_cif have the same fields, and the default ABI is FFI_UNIX64 (2) in
 * both. Only ffi_closure begins with a trampoline of 24 bytes in Apple's and
 * 32 in current ones. Programs hand closures over by address, so it is
 * enough to allocate the larger when they ask for the smaller. */
#include <stddef.h>

#include "dx.h"
#include "hostlib.h"

static void *d_ffi_closure_alloc(size_t size, void **code) {
    enum { HOST_CLOSURE = 32 + 3 * sizeof(void *), APPLE_CLOSURE = 24 + 3 * sizeof(void *) };
    void *(*alloc)(size_t, void **) = (void *(*)(size_t, void **))dx_host_library_call("ffi", "ffi_closure_alloc");
    if (!alloc || size < APPLE_CLOSURE) return NULL;
    return alloc(size + (HOST_CLOSURE - APPLE_CLOSURE), code);
}
DX_FN(ffi_closure_alloc);
