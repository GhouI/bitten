/* System libraries that are the same open source library on both systems:
 * /usr/lib/libicucore.A.dylib is ICU and /usr/lib/libexpat.1.dylib is
 * expat. Their C interfaces and types do not differ, so the loader binds
 * what a program imports from them straight to the host's copy. On a
 * system without them a program stops at its first call, by name. */
#include "hostlib.h"

#include <dlfcn.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

enum { NEWEST_ICU = 99, OLDEST_ICU = 50 };
static void *icu[2]; /* common, internationalization */
static int icu_version;
static void *expat;
static pthread_once_t once = PTHREAD_ONCE_INIT;
static void open_host(void) {
    char name[32];
    for (int v = NEWEST_ICU; v >= OLDEST_ICU && !icu[0]; v--) {
        snprintf(name, sizeof name, "libicuuc.so.%d", v);
        if (!(icu[0] = dlopen(name, RTLD_LAZY | RTLD_LOCAL))) continue;
        icu_version = v;
        snprintf(name, sizeof name, "libicui18n.so.%d", v);
        icu[1] = dlopen(name, RTLD_LAZY | RTLD_LOCAL);
    }
    expat = dlopen("libexpat.so.1", RTLD_LAZY | RTLD_LOCAL);
}

static bool is(const char *library, const char *prefix) {
    const char *base = strrchr(library, '/');
    return !strncmp(base ? base + 1 : library, prefix, strlen(prefix));
}
void *dx_host_library_symbol(const char *library, const char *symbol) {
    bool wants_icu = library && is(library, "libicucore."), wants_expat = library && is(library, "libexpat.");
    if ((!wants_icu && !wants_expat) || symbol[0] != '_') return NULL;
    pthread_once(&once, open_host);
    if (wants_expat) return expat ? dlsym(expat, symbol + 1) : NULL;
    /* Linux builds of ICU carry the version in every name. */
    char versioned[256];
    if (!icu[0] || snprintf(versioned, sizeof versioned, "%s_%d", symbol + 1, icu_version) >= (int)sizeof versioned) return NULL;
    void *found = dlsym(icu[0], versioned);
    return found || !icu[1] ? found : dlsym(icu[1], versioned);
}
