/* Which file a load command or dlopen path names. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "loader_internal.h"

static char *dir_of(const char *path) {
    char *d = strdup(path);
    char *slash = strrchr(d, '/');
    if (slash) *slash = 0;
    else strcpy(d, ".");
    return d;
}

static int try_macho(const char *cand, char *out) {
    char buf[PATH_MAX];
    const char *p = dx_path(cand, buf, sizeof buf);
    if (access(p, R_OK) == 0 && dx_is_macho_file(p)) {
        uint64_t off, size;
        int fd = open(p, O_RDONLY | O_CLOEXEC), rc = fd < 0 ? -1 : dx_ldr_find_slice(fd, &off, &size);
        if (fd >= 0) close(fd);
        if (rc) {
            dx_log(1, "%s: no x86-64 slice", p);
            return 0;
        }
        if (!realpath(p, out)) snprintf(out, PATH_MAX, "%s", p);
        return 1;
    }
    return 0;
}

static int expand(const char *name, const char *prefix, const char *with, char *out) {
    size_t n = strlen(prefix);
    if (strncmp(name, prefix, n)) return 0;
    snprintf(out, PATH_MAX, "%s%s", with, name + n);
    return 1;
}

/* A framework named without a version (X.framework/X) or by its current one:
 * bitten's own have no symbolic links to the one version they have. */
static int try_framework(const char *name, char *out) {
    const char *leaf = strrchr(name, '/'), *dot = strstr(name, ".framework/");
    if (!leaf || !dot) return 0;
    const char *rest = dot + strlen(".framework");
    if (rest != leaf && strncmp(rest, "/Versions/Current/", 18)) return 0;
    char cand[PATH_MAX];
    for (char version = 'A'; version <= 'E'; version++) {
        snprintf(cand, sizeof cand, "%.*s/Versions/%c%s", (int)(rest - name), name, version, leaf);
        if (try_macho(cand, out)) return 1;
    }
    return 0;
}

/* macOS 10.14.4+ dyld redirects bundled @rpath/libswift*.dylib ABI-compat
 * shims (excluding libswiftCompatibility*.dylib) to the OS Swift runtime
 * and frameworks rather than loading stale copies embedded in apps. */
bool dx_ldr_is_system_swift(const char *name) {
    return !strncmp(name, "@rpath/libswift", 15) && strncmp(name, "@rpath/libswiftCompatibility", 28);
}

/* Find the Mach-O file for an install name; 0 if none (shim-provided). */
int dx_ldr_resolve_dylib_path(struct dx_image *from, const char *name, char *out) {
    char cand[PATH_MAX], tmp[PATH_MAX];
    char *ldir = dir_of(from->path);
    char *edir = dir_of(dx_ldr_main_image ? dx_ldr_main_image->path : from->path);
    int ok = 0;
    if (expand(name, "@loader_path", ldir, cand)) {
        ok = try_macho(cand, out);
    } else if (expand(name, "@executable_path", edir, cand)) {
        ok = try_macho(cand, out);
    } else if (!strncmp(name, "@rpath", 6)) {
        if (dx_ldr_is_system_swift(name)) {
            const char *base = name + 7;
            if (!strcmp(base, "libswiftFoundation.dylib")) {
                ok = try_macho("/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation", out);
            } else if (!strcmp(base, "libswiftAppKit.dylib")) {
                ok = try_macho("/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit", out);
            } else {
                snprintf(cand, sizeof cand, "/usr/lib/swift/%s", base);
                ok = try_macho(cand, out);
            }
            free(ldir);
            free(edir);
            return ok;
        }
        /* The run paths of the image itself, of those that led to it being
         * loaded, and of the program. */
        int program = 0;
        for (struct dx_image *src = from; !ok && (src || !program); src = src->parent) {
            if (!src) src = dx_ldr_main_image;
            if (!src) break;
            if (src == dx_ldr_main_image) program = 1;
            char *sdir = dir_of(src->path);
            for (int i = 0; i < src->nrpaths && !ok; i++) {
                const char *rp = src->rpaths[i];
                if (expand(rp, "@loader_path", sdir, tmp) ||
                    expand(rp, "@executable_path", edir, tmp))
                    rp = tmp;
                snprintf(cand, sizeof cand, "%s%s", rp, name + 6);
                ok = try_macho(cand, out);
            }
            free(sdir);
        }
    } else {
        ok = try_macho(name, out) || try_framework(name, out);
    }
    free(ldir);
    free(edir);
    return ok;
}

/* The first Mach-O file called leaf in a colon-separated list of directories. */
static int search_dirs(const char *dirs, const char *leaf, char *out) {
    while (dirs && *dirs) {
        size_t n = strcspn(dirs, ":");
        char cand[PATH_MAX];
        if (n) {
            snprintf(cand, sizeof cand, "%.*s/%s", (int)n, dirs, leaf);
            if (try_macho(cand, out)) return 1;
        }
        dirs += n + (dirs[n] == ':');
    }
    return 0;
}

/* The file dlopen(name) means, called from the image at caller: 0 if there
 * is none. As dyld does, $DYLD_LIBRARY_PATH overrides any library's
 * directory; a bare file name is then looked for along the run paths of the
 * caller and the program and in the current directory, a relative path the
 * other way round; and what is still not found is tried in $DYLD_FALLBACK_LIBRARY_PATH. */
int dx_dlopen_path(const char *name, const void *caller, char *out) {
    struct dx_image *from = (struct dx_image *)dx_image_for_address(caller, NULL, NULL);
    if (!from) from = dx_ldr_main_image;
    const char *slash = strrchr(name, '/'), *leaf = slash ? slash + 1 : name;
    if (!strstr(name, ".framework/") && search_dirs(getenv("DYLD_LIBRARY_PATH"), leaf, out)) return 1;
    if (!slash && from) {
        char run_path[PATH_MAX];
        snprintf(run_path, sizeof run_path, "@rpath/%s", name);
        if (dx_ldr_resolve_dylib_path(from, run_path, out)) return 1;
    }
    if (from ? dx_ldr_resolve_dylib_path(from, name, out) : try_macho(name, out)) return 1;
    if (slash && from && *name != '/' && *name != '@') {     /* X.framework/X, as programs name their own */
        char run_path[PATH_MAX];
        snprintf(run_path, sizeof run_path, "@rpath/%s", name);
        if (dx_ldr_resolve_dylib_path(from, run_path, out)) return 1;
    }
    const char *fallback = getenv("DYLD_FALLBACK_LIBRARY_PATH");
    return search_dirs(fallback ? fallback : "/usr/local/lib:/usr/lib", leaf, out);
}
