/* libbz2 bridge: forwards Darwin /usr/lib/libbz2.1.0.dylib calls directly to
 * the host Linux libbz2.so.1.0 via dlopen/dlsym. FILE* in bitten is already
 * a host glibc FILE*, so BZ2_bzReadOpen / BZ2_bzWriteOpen forward directly. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

#include "dx.h"
#include "dx_stdio.h"

static void *bz2_handle;
static pthread_mutex_t bz2_lock = PTHREAD_MUTEX_INITIALIZER;

static void *bz2_sym(const char *name) {
    pthread_mutex_lock(&bz2_lock);
    if (!bz2_handle) {
        bz2_handle = dlopen("libbz2.so.1.0", RTLD_LAZY | RTLD_LOCAL);
        if (!bz2_handle) bz2_handle = dlopen("libbz2.so.1", RTLD_LAZY | RTLD_LOCAL);
        if (!bz2_handle) bz2_handle = dlopen("libbz2.so", RTLD_LAZY | RTLD_LOCAL);
    }
    void *h = bz2_handle;
    pthread_mutex_unlock(&bz2_lock);
    return h ? dlsym(h, name) : NULL;
}

#define BZ2_SYM(name, ret, params, args, fallback)                      \
    static ret d_##name params {                                        \
        static ret (*fn) params;                                        \
        if (!fn) fn = (ret (*) params)bz2_sym(#name);                   \
        return fn ? fn args : (fallback);                               \
    }                                                                   \
    DX_FN(name)

#define BZ2_SYM_VOID(name, params, args)                                \
    static void d_##name params {                                       \
        static void (*fn) params;                                       \
        if (!fn) fn = (void (*) params)bz2_sym(#name);                  \
        if (fn) fn args;                                                \
    }                                                                   \
    DX_FN(name)

/* Low-level streaming API */
BZ2_SYM(BZ2_bzCompressInit, int, (void *strm, int blockSize100k, int verbosity, int workFactor),
        (strm, blockSize100k, verbosity, workFactor), -2);
BZ2_SYM(BZ2_bzCompress, int, (void *strm, int action), (strm, action), -2);
BZ2_SYM(BZ2_bzCompressEnd, int, (void *strm), (strm), -2);
BZ2_SYM(BZ2_bzDecompressInit, int, (void *strm, int verbosity, int small), (strm, verbosity, small), -2);
BZ2_SYM(BZ2_bzDecompress, int, (void *strm), (strm), -2);
BZ2_SYM(BZ2_bzDecompressEnd, int, (void *strm), (strm), -2);

/* High-level FILE* streaming API */
BZ2_SYM(BZ2_bzReadOpen, void *, (int *bzerror, void *f, int verbosity, int small, void *unused, int nUnused),
        (bzerror, dx_file_host(f), verbosity, small, unused, nUnused), NULL);
BZ2_SYM_VOID(BZ2_bzReadClose, (int *bzerror, void *b), (bzerror, b));
BZ2_SYM_VOID(BZ2_bzReadGetUnused, (int *bzerror, void *b, void **unused, int *nUnused), (bzerror, b, unused, nUnused));
BZ2_SYM(BZ2_bzRead, int, (int *bzerror, void *b, void *buf, int len), (bzerror, b, buf, len), 0);
BZ2_SYM(BZ2_bzWriteOpen, void *, (int *bzerror, void *f, int blockSize100k, int verbosity, int workFactor),
        (bzerror, dx_file_host(f), blockSize100k, verbosity, workFactor), NULL);
BZ2_SYM_VOID(BZ2_bzWrite, (int *bzerror, void *b, void *buf, int len), (bzerror, b, buf, len));
BZ2_SYM_VOID(BZ2_bzWriteClose, (int *bzerror, void *b, int abandon, unsigned *nbytes_in, unsigned *nbytes_out),
             (bzerror, b, abandon, nbytes_in, nbytes_out));
BZ2_SYM_VOID(BZ2_bzWriteClose64, (int *bzerror, void *b, int abandon, unsigned *in_lo, unsigned *in_hi,
                                  unsigned *out_lo, unsigned *out_hi),
             (bzerror, b, abandon, in_lo, in_hi, out_lo, out_hi));

/* Buffer-to-buffer API */
BZ2_SYM(BZ2_bzBuffToBuffCompress, int,
        (char *dest, unsigned *destLen, char *source, unsigned sourceLen, int blockSize100k, int verbosity, int workFactor),
        (dest, destLen, source, sourceLen, blockSize100k, verbosity, workFactor), -2);
BZ2_SYM(BZ2_bzBuffToBuffDecompress, int,
        (char *dest, unsigned *destLen, char *source, unsigned sourceLen, int small, int verbosity),
        (dest, destLen, source, sourceLen, small, verbosity), -2);

/* Convenience & metadata */
BZ2_SYM(BZ2_bzopen, void *, (const char *path, const char *mode), (path, mode), NULL);
BZ2_SYM(BZ2_bzdopen, void *, (int fd, const char *mode), (fd, mode), NULL);
BZ2_SYM(BZ2_bzread, int, (void *b, void *buf, int len), (b, buf, len), -1);
BZ2_SYM(BZ2_bzwrite, int, (void *b, void *buf, int len), (b, buf, len), -1);
BZ2_SYM(BZ2_bzflush, int, (void *b), (b), 0);
BZ2_SYM_VOID(BZ2_bzclose, (void *b), (b));
BZ2_SYM(BZ2_bzerror, const char *, (void *b, int *errnum), (b, errnum), "bz2 unavailable");
BZ2_SYM(BZ2_bzlibVersion, const char *, (void), (), "1.0.8");
