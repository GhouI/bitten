/* Shader libraries: a shared object of x86-64 code, made by one of the
 * compilers in tools/ and kept in the user's caches. */
#ifndef BITTEN_METAL_LIBRARY_H
#define BITTEN_METAL_LIBRARY_H
#include <stddef.h>
#include <stdint.h>

struct bn_metal_lib {
    void *dl;
    char *manifest;
    char *path;          /* of the shared object */
    uint32_t uses;       /* BN_USES_* */
};

uint64_t bn_metal_hash(uint64_t h, const void *data, size_t n);
#define BN_METAL_HASH 1469598103934665603ULL
/* The path of tools/<name>, next to mrun or installed; NULL when missing. */
const char *bn_metal_tool(const char *name, char *buf, size_t n);
/* What a library made by tools/metal depends on beside its source. */
uint64_t bn_metal_tools(void);
const char *bn_metal_clang(void);
/* $HOME/Library/Caches/bitten/metal */
void bn_metal_cache(char *buf, size_t n);

/* The directory `name` of the cache. When it is not there, it is made:
 * `data` is written into it as `input`, and `args` run with python3, where
 * "@input" and "@out" stand for the file and the directory. False with the
 * reason, which is the compiler's error.txt when it left one. */
int bn_metal_build(char *dir, size_t dirlen, const char *name, const char *input, const void *data, size_t len,
                   const char *const *args, char *why, size_t whylen);
struct bn_metal_lib *bn_metal_load(const char *so, char *why, size_t whylen);
char *bn_metal_read(const char *path, size_t *len);
#endif
