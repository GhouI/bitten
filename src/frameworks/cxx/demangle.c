/* The Itanium C++ ABI demangler has the same C ABI on Linux and Darwin.
 * Darwin's malloc/realloc/free imports already use the host allocator. */
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>

#include "dx.h"

static pthread_once_t demangler_once = PTHREAD_ONCE_INIT;
static char *(*host_demangle)(const char *, char *, size_t *, int *);

static void find_demangler(void) {
    void *lib = dlopen("libstdc++.so.6", RTLD_LOCAL | RTLD_LAZY);
    if (lib)
        host_demangle = (char *(*)(const char *, char *, size_t *, int *))
            dlsym(lib, "__cxa_demangle");
}

static char *d_cxa_demangle(const char *name, char *buf, size_t *capacity, int *status) {
    pthread_once(&demangler_once, find_demangler);
    if (!host_demangle) dx_fatal("libc++abi: host __cxa_demangle unavailable");
    return host_demangle(name, buf, capacity, status);
}
DX_EXPORT("___cxa_demangle", d_cxa_demangle);
