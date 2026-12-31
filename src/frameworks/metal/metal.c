/* Shaders for bitten's software Metal device (frameworks/Metal). A Metal
 * library is compiled once, by tools/metal-compile.py with clang, into a
 * shared object of x86-64 code and a manifest describing each function's
 * arguments and outputs; the result is cached under
 * $HOME/Library/Caches/bitten/metal/<hash of the library>/ and loaded
 * here. The compiled functions are called from the Metal framework through
 * bn_call_<name>(args, out), a plain C function.
 *
 * Compiling needs python3 and a clang that reads Apple's AIR bitcode
 * (BITTEN_CLANG, else clang on PATH, else the Swift toolchain's). */
#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#include "dx.h"
#include "library.h"

uint64_t bn_metal_hash(uint64_t h, const void *data, size_t n) {
    const uint8_t *p = data;
    for (size_t i = 0; i < n; i++) {
        h ^= p[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static void mkdirs(const char *path) {
    char tmp[PATH_MAX + 64];
    snprintf(tmp, sizeof tmp, "%s", path);
    for (char *p = tmp + 1; *p; p++)
        if (*p == '/') {
            *p = 0;
            mkdir(tmp, 0755);
            *p = '/';
        }
    mkdir(tmp, 0755);
}

static void remove_dir(const char *dir) {
    DIR *d = opendir(dir);
    for (struct dirent *e; d && (e = readdir(d));) unlinkat(dirfd(d), e->d_name, 0);
    if (d) closedir(d);
    rmdir(dir);
}

static int exists(const char *p) { return access(p, F_OK) == 0; }

const char *bn_metal_tool(const char *name, char *buf, size_t n) {
    /* next to mrun: build/mrun -> tools/, or an installed copy */
    snprintf(buf, n, "%s", dx_loader_path());
    char *slash = strrchr(buf, '/');
    if (slash) {
        snprintf(slash, n - (size_t)(slash - buf), "/../tools/%s", name);
        if (exists(buf)) return buf;
        snprintf(slash, n - (size_t)(slash - buf), "/tools/%s", name);
        if (exists(buf)) return buf;
    }
    snprintf(buf, n, "/usr/local/lib/bitten/tools/%s", name);
    return exists(buf) ? buf : NULL;
}

const char *bn_metal_clang(void) {
    const char *env = getenv("BITTEN_CLANG");
    if (env && *env) return env;
    static const char *const candidates[] = {"/opt/swift/usr/bin/clang", "/usr/bin/clang", "/usr/local/bin/clang", NULL};
    for (int i = 0; candidates[i]; i++)
        if (access(candidates[i], X_OK) == 0) return candidates[i];
    return "clang";
}

void bn_metal_cache(char *buf, size_t n) {
    const char *home = getenv("HOME");
    snprintf(buf, n, "%s/Library/Caches/bitten/metal", home && *home ? home : "/tmp");
}

char *bn_metal_read(const char *path, size_t *len) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    long n = fseek(f, 0, SEEK_END) ? -1 : ftell(f);
    char *s = n < 0 || fseek(f, 0, SEEK_SET) ? NULL : malloc((size_t)n + 1);
    if (s) {
        size_t got = fread(s, 1, (size_t)n, f);
        s[got] = 0;
        if (len) *len = got;
    }
    fclose(f);
    return s;
}

static int run_python(const char *const *args, const char *input, const char *out) {
    const char *argv[64] = {"python3"};
    int n = 1;
    for (; *args && n < 63; args++) argv[n++] = !strcmp(*args, "@input") ? input : !strcmp(*args, "@out") ? out : *args;
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        execvp("python3", (char **)argv);
        _exit(127);
    }
    int st = 0;
    while (waitpid(pid, &st, 0) < 0 && errno == EINTR) {
    }
    return WIFEXITED(st) && WEXITSTATUS(st) == 0 ? 0 : -1;
}

int bn_metal_build(char *dir, size_t dirlen, const char *name, const char *input, const void *data, size_t len,
                   const char *const *args, char *why, size_t whylen) {
    char root[PATH_MAX], so[PATH_MAX + 96], file[PATH_MAX + 160], tmp[PATH_MAX + 96];
    bn_metal_cache(root, sizeof root);
    snprintf(dir, dirlen, "%s/%s", root, name);
    snprintf(so, sizeof so, "%s/shaders.so", dir);
    if (exists(so)) return 1;
    /* in a scratch directory of its own, then moved into place */
    mkdirs(root);
    snprintf(tmp, sizeof tmp, "%s.tmp.XXXXXX", dir);
    if (!mkdtemp(tmp)) {
        snprintf(why, whylen, "cannot create scratch directory %s", tmp);
        return 0;
    }
    snprintf(file, sizeof file, "%s/%s", tmp, input);
    FILE *f = fopen(file, "wb");
    int written = f && fwrite(data, 1, len, f) == len;
    if (f && fclose(f)) written = 0;
    if (!written) {
        remove_dir(tmp);
        snprintf(why, whylen, "cannot write %s", file);
        return 0;
    }
    if (run_python(args, file, tmp)) {
        snprintf(file, sizeof file, "%s/error.txt", tmp);
        char *text = bn_metal_read(file, NULL);
        if (text) snprintf(why, whylen, "%s", text);
        else snprintf(why, whylen, "compiling the Metal library failed (python3 %s, %s)", args[0], bn_metal_clang());
        free(text);
        remove_dir(tmp);
        return 0;
    }
    if (rename(tmp, dir) != 0) {
        remove_dir(tmp);
        if (!exists(so)) {
            snprintf(why, whylen, "cannot move %s into place", tmp);
            return 0;
        }
    }
    return 1;
}

struct bn_metal_lib *bn_metal_load(const char *so, char *why, size_t whylen) {
    struct bn_metal_lib *l = calloc(1, sizeof *l);
    if (l) l->dl = dlopen(so, RTLD_NOW | RTLD_LOCAL);
    if (l && l->dl) return l;
    snprintf(why, whylen, "%s", l ? dlerror() : "out of memory");
    free(l);
    return NULL;
}

/* A compiled library for the metallib's bytes, or NULL (and a reason). For a
 * graphics card it is as source.c makes them. */
struct bn_metal_lib *bitten_metal_open(const void *data, size_t len, bool gpu, char *why, size_t whylen) {
    char name[64], dir[PATH_MAX + 64], path[PATH_MAX + 96], toolbuf[PATH_MAX];
    const char *env = getenv("BITTEN_METAL_COMPILER"), *tool = env && *env ? env : bn_metal_tool("metal-compile.py", toolbuf, sizeof toolbuf);
    if (!tool) tool = "metal-compile.py";       /* a library that is in the cache still loads */
    snprintf(name, sizeof name, "%s-%016llx-%zx", gpu ? "vulkan-air" : "v3", (unsigned long long)bn_metal_hash(gpu ? bn_metal_tools() : BN_METAL_HASH, data, len), len);
    const char *args[] = {tool, "@input", "@out", bn_metal_clang(), gpu ? "--gpu" : NULL, NULL};
    if (!bn_metal_build(dir, sizeof dir, name, "library.metallib", data, len, args, why, whylen)) return NULL;
    snprintf(path, sizeof path, "%s/shaders.so", dir);
    struct bn_metal_lib *l = bn_metal_load(path, why, whylen);
    if (!l) return NULL;
    if (gpu) {
        l->path = strdup(path);
        return l;
    }
    snprintf(path, sizeof path, "%s/manifest.txt", dir);
    l->manifest = bn_metal_read(path, NULL);
    return l;
}
DX_EXPORT("_bitten_metal_open", bitten_metal_open);

void bitten_metal_close(struct bn_metal_lib *l) {
    if (!l) return;
    if (l->dl) dlclose(l->dl);
    free(l->manifest);
    free(l->path);
    free(l);
}
DX_EXPORT("_bitten_metal_close", bitten_metal_close);

const char *bitten_metal_manifest(struct bn_metal_lib *l) { return l && l->manifest ? l->manifest : ""; }
DX_EXPORT("_bitten_metal_manifest", bitten_metal_manifest);

/* bn_call_<name>(const void *args, void *out), or NULL. */
void *bitten_metal_entry(struct bn_metal_lib *l, const char *name) {
    if (!l) return NULL;
    char sym[256];
    snprintf(sym, sizeof sym, "bn_call_%s", name);
    return dlsym(l->dl, sym);
}
DX_EXPORT("_bitten_metal_entry", bitten_metal_entry);

bool bitten_metal_shows_opengl(void) { return dx_main_imports("_CVOpenGLTextureCacheCreate"); }
DX_EXPORT("_bitten_metal_shows_opengl", bitten_metal_shows_opengl);
