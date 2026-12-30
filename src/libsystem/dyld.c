/* The dyld API: images, versions, dlopen and dlsym. */
#define _GNU_SOURCE
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "../frameworks/hostlib/hostlib.h"
#include "dx.h"
#include "macho.h"

/* ---- dyld API ---------------------------------------------------------- */

static uint32_t d__dyld_image_count(void) { return dx_image_count(); }
DX_FN(_dyld_image_count);
static const void *d__dyld_get_image_header(uint32_t i) { return dx_image_header(i); }
DX_FN(_dyld_get_image_header);
static const char *d__dyld_get_image_name(uint32_t i) { return dx_image_name(i); }
DX_FN(_dyld_get_image_name);
static intptr_t d__dyld_get_image_vmaddr_slide(uint32_t i) { return dx_image_slide(i); }
DX_FN(_dyld_get_image_vmaddr_slide);
static void d__dyld_register_func_for_add_image(void (*fn)(const void *mh, intptr_t slide)) {
    for (uint32_t i = 0; i < dx_image_count(); i++) fn(dx_image_header(i), dx_image_slide(i));
}
DX_FN(_dyld_register_func_for_add_image);
static void d__dyld_register_func_for_remove_image(void *fn) { (void)fn; }
DX_FN(_dyld_register_func_for_remove_image);
/* The SDK the program says it was built with (0 when it does not say). Apple's
 * frameworks keep old behaviour for programs built with old ones. */
static uint32_t d_dyld_get_program_sdk_version(void) {
    const struct { uint32_t magic, type[3], ncmds, size, flags, reserved; } *header = dx_image_header(0);
    const uint32_t *command = (const uint32_t *)(header + 1);
    for (uint32_t i = 0; header && i < header->ncmds; i++) {
        if (command[0] == 0x32 /* LC_BUILD_VERSION */) return command[4];
        if (command[0] == 0x24 /* LC_VERSION_MIN_MACOSX */) return command[3];
        command = (const uint32_t *)((const char *)command + command[1]);
    }
    return 0;
}
DX_FN(dyld_get_program_sdk_version);
/* The version of a library, named without its directory, `lib` and suffix,
 * that the program was linked against; -1 when it was not. */
static int32_t d_NSVersionOfLinkTimeLibrary(const char *name) {
    const struct mach_header_64 *mh = dx_image_count() ? dx_image_header(0) : NULL;
    if (!mh || !name) return -1;
    size_t n = strlen(name);
    const struct load_command *lc = (const void *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_LOAD_DYLIB && lc->cmd != LC_LOAD_WEAK_DYLIB && lc->cmd != LC_REEXPORT_DYLIB) continue;
        const struct dylib_command *d = (const void *)lc;
        const char *path = (const char *)lc + d->name_off, *leaf = strrchr(path, '/');
        leaf = leaf ? leaf + 1 : path;
        if (!strncmp(leaf, "lib", 3) && strncmp(name, "lib", 3)) leaf += 3;
        if (!strncmp(leaf, name, n) && (!leaf[n] || leaf[n] == '.')) return (int32_t)d->current_version;
    }
    return -1;
}
DX_FN(NSVersionOfLinkTimeLibrary);
static uint32_t d_dyld_get_active_platform(void) { return 1; }
DX_FN(dyld_get_active_platform);
/* `#available` checks. bitten presents macOS 15.0.0 exactly: anything
 * newer, including 15.x point releases, is "not available", or programs
 * call their weak imports of API added later, which are not there. The
 * check array is {platform, version} with the version packed as
 * major<<16 | minor<<8 | patch. */
#define BN_OS_PACKED (15u << 16)
static int os_at_least(uint32_t major, uint32_t minor, uint32_t patch) {
    uint32_t want = major << 16 | (minor & 0xFF) << 8 | (patch & 0xFF);
    return want <= BN_OS_PACKED;
}
static int d__availability_version_check(uint32_t count, void *versions) {
    const uint32_t *v = versions;
    for (uint32_t i = 0; i < count; i++)
        if (v[2 * i + 1] > BN_OS_PACKED) return 0;
    return 1;
}
DX_FN(_availability_version_check);
static int d___isOSVersionAtLeast(int major, int minor, int patch) {
    return os_at_least((uint32_t)major, (uint32_t)minor, (uint32_t)patch);
}
DX_FN(__isOSVersionAtLeast);
static int d___isPlatformVersionAtLeast(uint32_t platform, uint32_t major, uint32_t minor, uint32_t patch) {
    (void)platform;
    return os_at_least(major, minor, patch);
}
DX_FN(__isPlatformVersionAtLeast);

#define D_RTLD_DEFAULT ((void *)-2)
#define D_RTLD_NEXT ((void *)-1)
#define D_RTLD_SELF ((void *)-3)
#define D_RTLD_MAIN_ONLY ((void *)-5)
static __thread char dl_error[512];
static __thread int dl_error_set;

/* Handles of libraries that bitten provides without a file: one for each
 * path, whose symbols the host's copy may have (hostlib.h). */
static struct shim { char *path; } shims[256];
static struct shim *shim_for(const char *path) {
    for (struct shim *s = shims; s < shims + 255; s++) {
        if (!s->path) s->path = strdup(path);
        if (!strcmp(s->path, path)) return s;
    }
    return &shims[255]; /* any other */
}
static struct shim *is_shim(const void *handle) {
    return (const struct shim *)handle >= shims && (const struct shim *)handle < shims + 256 ? (struct shim *)handle : NULL;
}

/* The libraries of /usr/lib a program can name without a directory. Any
 * other bare name nobody has is an error, so that programs which try one
 * name after another reach the one they ship. */
static int system_library(const char *path) {
    static const char *const names[] = {
        "System", "System.B", "c", "m", "pthread", "dl", "util", "info", "resolv", "resolv.9", "objc", "objc.A",
        "c++", "c++.1", "c++abi", "stdc++", "stdc++.6", "z", "z.1", "bz2", "bz2.1.0", "compression", "sqlite3",
        "sqlite3.0", "curl", "curl.4", "xml2", "xml2.2", "iconv", "iconv.2", "charset", "charset.1", "ncurses",
        "ncurses.5.4", "curses", "proc", "sandbox", "sandbox.1", "swiftCore", NULL};
    /* folders for others' extensions: never bitten's */
    if (!strncmp(path, "/System/Library/Java/", 21) || !strncmp(path, "/usr/lib/java/", 14)) return 0;
    if (!strncmp(path, "/usr/lib/", 9) || !strncmp(path, "/System/Library/", 16)) return 1;
    if (strchr(path, '/') || strncmp(path, "lib", 3)) return 0;
    for (int i = 0; names[i]; i++) {
        size_t n = strlen(names[i]);
        if (!strncmp(path + 3, names[i], n) && !strcmp(path + 3 + n, ".dylib")) return 1;
    }
    return 0;
}

/* Loading, and running what it loaded, is one thread at a time; an
 * initializer may load more. */
static pthread_mutex_t dl_lock = PTHREAD_RECURSIVE_MUTEX_INITIALIZER_NP;

/* A program that is about to stop its other threads, to walk their stacks or
 * to fork, holds dyld's lock meanwhile, so that none stops inside dyld. */
void dx_dyld_lock(void) { pthread_mutex_lock(&dl_lock); }
void dx_dyld_unlock(void) { pthread_mutex_unlock(&dl_lock); }
DX_EXPORT("__dyld_atfork_prepare", dx_dyld_lock);
DX_EXPORT("__dyld_atfork_parent", dx_dyld_unlock);
DX_EXPORT("__dyld_dlopen_atfork_prepare", dx_dyld_lock);
DX_EXPORT("__dyld_dlopen_atfork_parent", dx_dyld_unlock);

/* On macOS the system's libraries are in dyld's cache and not on disk;
 * programs ask this before they take a missing file for a missing library. */
static bool d__dyld_shared_cache_contains_path(const char *path) {
    char found[PATH_MAX];
    if (!path || path[0] != '/' || !system_library(path)) return false;
    if (dx_dlopen_path(path, NULL, found)) return true;
    if (!strncmp(path, "/usr/lib/", 9)) return !strchr(path + 9, '/') && system_library(path + 9);
    /* X.framework/Versions/A/X or X.framework/X */
    const char *leaf = strrchr(path, '/') + 1, *framework = strstr(path, ".framework/");
    size_t n = strlen(leaf);
    return framework && (size_t)(framework - path) > n && framework[-(long)n - 1] == '/' && !strncmp(framework - n, leaf, n);
}
DX_FN(_dyld_shared_cache_contains_path);

#define D_RTLD_NOLOAD 0x10
#define D_RTLD_FIRST 0x100      /* dlsym looks in the library itself only: the handle's low bit */

static void *d_dlopen(const char *path, int mode) {
    dl_error_set = 0;
    if (!path) return D_RTLD_DEFAULT;
    char found[PATH_MAX];
    struct dx_image *img = NULL;
    pthread_mutex_lock(&dl_lock);
    int there = dx_dlopen_path(path, __builtin_return_address(0), found);
    if (there && (mode & D_RTLD_NOLOAD)) {
        img = dx_loaded_image(found);
    } else if (there) {
        img = dx_load_image(found, 0, __builtin_return_address(0));
        if (img) dx_run_initializers();
    }
    /* System libraries and frameworks are implemented inside bitten. */
    struct shim *shim = !img && !there && system_library(path) ? shim_for(path) : NULL;
    pthread_mutex_unlock(&dl_lock);
    if (img) return (char *)img + ((mode & D_RTLD_FIRST) != 0);
    if (shim) {
        dx_log(1, "dlopen(%s) -> built-in shims", path);
        return shim;
    }
    snprintf(dl_error, sizeof dl_error, "dlopen(%s): image not found", path);
    dl_error_set = 1;
    dx_log(1, "%s", dl_error);
    return NULL;
}
DX_FN(dlopen);

static void *d_dlsym(void *handle, const char *symbol) {
    char name[1024];
    snprintf(name, sizeof name, "_%s", symbol);
    void *r;
    dl_error_set = 0;
    if (handle == D_RTLD_NEXT || handle == D_RTLD_SELF)
        r = dx_lookup_from(__builtin_return_address(0), handle == D_RTLD_NEXT, name);
    else if (handle == D_RTLD_DEFAULT || handle == D_RTLD_MAIN_ONLY || !handle) {
        r = dx_global_lookup(name);
        if (!r && dx_main_image()) r = dx_handle_lookup(dx_main_image(), name);
    } else if (is_shim(handle)) {
        r = dx_system_lookup(name);
        if (!r && is_shim(handle)->path) r = dx_provider_lookup(is_shim(handle)->path, name);
        if (!r && is_shim(handle)->path) r = dx_host_library_symbol(is_shim(handle)->path, name);
    }
    else {
        int first = (uintptr_t)handle & 1;
        struct dx_image *img = (void *)((char *)handle - first);
        r = first ? dx_image_lookup(img, name) : dx_handle_lookup(img, name);
    }
    if (r) dx_provider_wait();
    if (!r) {
        snprintf(dl_error, sizeof dl_error, "dlsym: symbol not found: %s", symbol);
        dl_error_set = 1;
        dx_log(1, "%s", dl_error);
    }
    return r;
}
DX_FN(dlsym);

static int d_dlclose(void *h) { (void)h; return 0; }
DX_FN(dlclose);
static char *d_dlerror(void) {
    if (!dl_error_set) return NULL;
    dl_error_set = 0;
    return dl_error;
}
DX_FN(dlerror);

struct d_dl_info {
    const char *dli_fname;
    void *dli_fbase;
    const char *dli_sname;
    void *dli_saddr;
};
const char *dx_symbol_for_address(const void *addr, uintptr_t *sym_addr);
static int d_dladdr(const void *addr, struct d_dl_info *info) {
    const char *name;
    uintptr_t base;
    if (!dx_image_for_address(addr, &name, &base)) return 0;
    info->dli_fname = name;
    info->dli_fbase = (void *)base;
    uintptr_t sa = 0;
    const char *sn = dx_symbol_for_address(addr, &sa);
    info->dli_sname = sn && sn[0] == '_' ? sn + 1 : sn;
    info->dli_saddr = (void *)sa;
    return 1;
}
DX_FN(dladdr);
