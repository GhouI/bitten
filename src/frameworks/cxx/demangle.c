/* Itanium C++ ABI __cxa_demangle.
 * Darwin's malloc/realloc/free bind to the host allocator, so the host
 * C++ ABI demangler satisfies the exact buffer ownership/reallocation ABI. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>

#include "dx.h"

typedef char *(*cxa_demangle_fn)(const char *, char *, size_t *, int *);

static pthread_once_t demangler_once = PTHREAD_ONCE_INIT;
static cxa_demangle_fn host_demangle;

static void find_demangler(void) {
    host_demangle = (cxa_demangle_fn)dlsym(RTLD_DEFAULT, "__cxa_demangle");
    if (host_demangle) return;
    static const char *const libs[] = { "libc++abi.so.1", "libstdc++.so.6" };
    for (size_t i = 0; i < sizeof(libs) / sizeof(libs[0]); i++) {
        void *lib = dlopen(libs[i], RTLD_LOCAL | RTLD_LAZY);
        if (!lib) continue;
        host_demangle = (cxa_demangle_fn)dlsym(lib, "__cxa_demangle");
        if (host_demangle) return;
    }
}

static char *d_cxa_demangle(const char *mangled_name, char *output_buffer,
                            size_t *length, int *status) {
    if (!mangled_name || (output_buffer && !length)) {
        if (status) *status = -3; /* invalid arguments */
        return NULL;
    }
    pthread_once(&demangler_once, find_demangler);
    if (!host_demangle) {
        if (status) *status = -1;
        dx_fatal("libc++abi: host __cxa_demangle unavailable");
    }
    return host_demangle(mangled_name, output_buffer, length, status);
}
DX_EXPORT("___cxa_demangle", d_cxa_demangle);
