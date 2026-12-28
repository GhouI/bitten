/* Libraries compiled from Metal source (tools/metal/source.py), and what a
 * library with function constants needs: a copy of it for each set of
 * values, since the constants are its variables. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "dx.h"
#include "library.h"
#include "render.h"

/* The compiler is part of what a cached library was made from. */
static char tool[PATH_MAX];
static uint64_t tool_hash;
static void find_compiler(void) {
    static const char *const parts[] = {"metal/source.py", "metal/metal_stdlib.h", "metal/shader_abi.h", "metal/translate.py", "metal/structure.py",
                                         "metal/spirv.py", "metal/llvmir.py", "metal/air.py"};
    char path[PATH_MAX];
    tool_hash = BN_METAL_HASH;
    for (int i = sizeof parts / sizeof parts[0] - 1; i >= 0; i--) {
        const char *p = bn_metal_tool(parts[i], path, sizeof path);
        size_t n = 0;
        char *text = p ? bn_metal_read(p, &n) : NULL;
        if (!text) return;
        tool_hash = bn_metal_hash(tool_hash, text, n);
        free(text);
    }
    snprintf(tool, sizeof tool, "%s", path);
}
static pthread_once_t found = PTHREAD_ONCE_INIT;
uint64_t bn_metal_tools(void) {
    pthread_once(&found, find_compiler);
    return tool_hash;
}

static struct bn_metal_lib *load(const char *so, char *why, size_t whylen) {
    static const struct { const char *name; uint32_t use; } uses[] = {
        {"bn_ddx", BN_USES_DERIVATIVES}, {"bn_ddy", BN_USES_DERIVATIVES}, {"bn_image_lod", BN_USES_DERIVATIVES}, {"bn_image_sample", BN_USES_SAMPLES},
        {"bn_image_compare", BN_USES_SAMPLES}, {"bn_discard", BN_USES_DISCARD}, {"bn_group_barrier", BN_USES_BARRIER},
    };
    struct bn_metal_lib *l = bn_metal_load(so, why, whylen);
    if (!l) return NULL;
    /* the renderer's functions that it calls are names in its symbol table */
    size_t n = 0;
    char *bytes = bn_metal_read(so, &n);
    for (size_t i = 0; bytes && i < sizeof uses / sizeof uses[0]; i++) {
        char name[32] = "";
        size_t len = strlen(uses[i].name);
        memcpy(name + 1, uses[i].name, len);
        if (memmem(bytes, n, name, len + 2)) l->uses |= uses[i].use;
    }
    free(bytes);
    return l;
}

/* `defines` are "-DNAME=VALUE" and end with a null. */
struct bn_metal_lib *bitten_metal_compile(const char *source, size_t len, const char *const *defines, bool gpu, char *why, size_t whylen) {
    uint64_t h = bn_metal_tools();
    if (!tool[0]) {
        snprintf(why, whylen, "tools/metal/source.py not found next to mrun or in /usr/local/lib/bitten/tools");
        return NULL;
    }
    char root[PATH_MAX], name[80], dir[PATH_MAX + 96], so[PATH_MAX + 128];
    const char *args[256] = {tool, "@input", "@out", root, bn_metal_clang()};
    int n = 5;
    h = bn_metal_hash(h, source, len);
    if (gpu) args[n++] = "--gpu";
    for (; defines && *defines; defines++) {
        if (n == sizeof args / sizeof args[0] - 1) {
            snprintf(why, whylen, "more than %d preprocessor macros", n - 5);
            return NULL;
        }
        args[n++] = *defines;
        h = bn_metal_hash(h, *defines, strlen(*defines) + 1);
    }
    bn_metal_cache(root, sizeof root);
    snprintf(name, sizeof name, "%s-%016llx-%zx", gpu ? "vulkan" : "source", (unsigned long long)h, len);
    if (!bn_metal_build(dir, sizeof dir, name, "source.metal", source, len, args, why, whylen)) return NULL;
    snprintf(so, sizeof so, "%s/shaders.so", dir);
    struct bn_metal_lib *l = load(so, why, whylen);
    if (l) l->path = strdup(so);
    return l;
}
DX_EXPORT("_bitten_metal_compile", bitten_metal_compile);

/* dlopen gives one copy for each file, and goes by its name first, so this
 * makes another file for as long as that takes. */
struct bn_metal_lib *bitten_metal_specialize(struct bn_metal_lib *l, char *why, size_t whylen) {
    size_t n = 0, at = 0;
    char *bytes = bn_metal_read(l->path, &n), path[PATH_MAX + 160];
    snprintf(path, sizeof path, "%s.XXXXXX", l->path);
    int fd = bytes ? mkstemp(path) : -1;
    while (fd >= 0 && at < n) {
        ssize_t w = write(fd, bytes + at, n - at);
        if (w <= 0) break;
        at += (size_t)w;
    }
    struct bn_metal_lib *copy = NULL;
    if (fd >= 0 && at == n) copy = bn_metal_load(path, why, whylen);
    else snprintf(why, whylen, "cannot copy %s", l->path);
    if (copy) copy->uses = l->uses, copy->path = strdup(l->path);
    if (fd >= 0) close(fd), unlink(path);
    free(bytes);
    return copy;
}
DX_EXPORT("_bitten_metal_specialize", bitten_metal_specialize);

void bitten_metal_constants_ready(struct bn_metal_lib *l) {
    void (*set)(void) = (void (*)(void))dlsym(l->dl, "bn_constants_set");
    if (set) set();
}
DX_EXPORT("_bitten_metal_constants_ready", bitten_metal_constants_ready);

const struct bn_shader_entry *bitten_metal_shaders(struct bn_metal_lib *l) { return dlsym(l->dl, "bn_shaders"); }
DX_EXPORT("_bitten_metal_shaders", bitten_metal_shaders);
const struct bn_constant *bitten_metal_constants(struct bn_metal_lib *l) { return dlsym(l->dl, "bn_constants"); }
DX_EXPORT("_bitten_metal_constants", bitten_metal_constants);

struct bn_shader *bitten_metal_shader(struct bn_metal_lib *l, const struct bn_shader_entry *entry) {
    struct bn_shader *s = calloc(1, sizeof *s);
    if (!s) return NULL;
    s->call = entry->call;
    s->uses = l->uses;
    entry->describe(&s->desc);
    if (entry->call) return s;
    char path[PATH_MAX + 256];
    size_t n = 0, dir = (size_t)(strrchr(l->path, '/') - l->path);
    snprintf(path, sizeof path, "%.*s/%s.spv", (int)dir, l->path, entry->name);
    s->words = (uint32_t *)bn_metal_read(path, &n);
    s->word_count = (uint32_t)(n / 4);
    snprintf(path, sizeof path, "%.*s/%s.txt", (int)dir, l->path, entry->name);
    s->notes = bn_metal_read(path, &n);
    s->globals = dlsym(l->dl, "bn_globals");
    if (!s->words || !s->notes || !s->globals) return bitten_metal_shader_free(s), NULL;
    return s;
}
DX_EXPORT("_bitten_metal_shader", bitten_metal_shader);
void bitten_metal_shader_free(struct bn_shader *s) {
    if (s) free(s->words), free(s->notes);
    free(s);
}
DX_EXPORT("_bitten_metal_shader_free", bitten_metal_shader_free);
