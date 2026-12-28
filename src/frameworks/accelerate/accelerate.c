/* Accelerate: the vDSP and vImage functions programs use, in plain C.
 * vDSP's real FFT follows Apple's packing and scaling: a real signal of
 * 2^n samples goes in as a split complex of 2^(n-1) (even samples in the
 * real part, odd in the imaginary, see vDSP_ctoz); out of the forward
 * transform come twice the DFT's values, with X[0] in realp[0] and X[N/2]
 * in imagp[0]. The inverse leaves 2N times the signal. */
#include <math.h>
#include <stdlib.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "dx.h"
#include "fft.h"

typedef struct { float real, imag; } DSPComplex;
enum { FFT_FORWARD = 1, FFT_INVERSE = -1 };

struct fft_setup {
    unsigned log2n;
    double *cosv, *sinv;                    /* the twiddles of a 2^log2n transform */
};

struct fft_setup *bitten_fft_create(vDSP_Length log2n) {
    if (log2n > 24) return NULL;
    struct fft_setup *s = calloc(1, sizeof *s);
    if (!s) return NULL;
    size_t n = (size_t)1 << log2n;
    s->log2n = (unsigned)log2n;
    s->cosv = malloc(n * sizeof(double));
    s->sinv = malloc(n * sizeof(double));
    if (!s->cosv || !s->sinv) { free(s->cosv); free(s->sinv); free(s); return NULL; }
    for (size_t k = 0; k < n; k++) {
        s->cosv[k] = cos(2 * M_PI * (double)k / (double)n);
        s->sinv[k] = sin(2 * M_PI * (double)k / (double)n);
    }
    return s;
}
static struct fft_setup *d_vDSP_create_fftsetup(vDSP_Length log2n, int radix) { return bitten_fft_create(log2n); }
DX_FN(vDSP_create_fftsetup);

void bitten_fft_destroy(struct fft_setup *s) {
    if (!s) return;
    free(s->cosv);
    free(s->sinv);
    free(s);
}
static void d_vDSP_destroy_fftsetup(struct fft_setup *s) { bitten_fft_destroy(s); }
DX_FN(vDSP_destroy_fftsetup);

/* In-place complex FFT of n = 2^log2n points (sign -1 forward, +1 inverse),
 * with twiddles from a setup for a transform at least this long. */
static void fft(const struct fft_setup *s, double *re, double *im, unsigned log2n, int sign) {
    size_t n = (size_t)1 << log2n, step = (size_t)1 << (s->log2n - log2n);
    for (size_t i = 1, j = 0; i < n; i++) {
        size_t bit = n >> 1;
        for (; j & bit; bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) {
            double t = re[i]; re[i] = re[j]; re[j] = t;
            t = im[i]; im[i] = im[j]; im[j] = t;
        }
    }
    for (size_t len = 2; len <= n; len <<= 1) {
        size_t half = len / 2, stride = (n / len) * step;
        for (size_t i = 0; i < n; i += len)
            for (size_t k = 0; k < half; k++) {
                double c = s->cosv[k * stride], sn = sign * s->sinv[k * stride];
                double xr = re[i + k + half] * c - im[i + k + half] * sn;
                double xi = re[i + k + half] * sn + im[i + k + half] * c;
                re[i + k + half] = re[i + k] - xr;
                im[i + k + half] = im[i + k] - xi;
                re[i + k] += xr;
                im[i + k] += xi;
            }
    }
}

static double value(const void *p, size_t size, size_t i) { return size == sizeof(double) ? ((const double *)p)[i] : ((const float *)p)[i]; }
static void put(void *p, size_t size, size_t i, double v) {
    if (size == sizeof(double)) ((double *)p)[i] = v;
    else ((float *)p)[i] = (float)v;
}
void bitten_fft_real(const struct fft_setup *s, void *real, void *imag, size_t size, vDSP_Stride stride, vDSP_Length log2n,
                     int direction) {
    if (!s || log2n < 1 || log2n > s->log2n) return;
    size_t n = (size_t)1 << log2n, h = n / 2, by = (size_t)stride;
    double *re = calloc(n, sizeof(double)), *im = calloc(n, sizeof(double));
    if (!re || !im) { free(re); free(im); return; }
    if (direction == FFT_FORWARD) {
        for (size_t k = 0; k < h; k++) {
            re[2 * k] = value(real, size, k * by);
            re[2 * k + 1] = value(imag, size, k * by);
        }
        fft(s, re, im, (unsigned)log2n, -1);
        put(real, size, 0, 2 * re[0]);
        put(imag, size, 0, 2 * re[h]);
        for (size_t k = 1; k < h; k++) {
            put(real, size, k * by, 2 * re[k]);
            put(imag, size, k * by, 2 * im[k]);
        }
    } else {
        re[0] = value(real, size, 0);
        re[h] = value(imag, size, 0);
        for (size_t k = 1; k < h; k++) {
            re[k] = value(real, size, k * by);
            im[k] = value(imag, size, k * by);
            re[n - k] = re[k];
            im[n - k] = -im[k];
        }
        fft(s, re, im, (unsigned)log2n, +1);
        for (size_t k = 0; k < h; k++) {
            put(real, size, k * by, re[2 * k]);
            put(imag, size, k * by, re[2 * k + 1]);
        }
    }
    free(re);
    free(im);
}
static void d_vDSP_fft_zrip(struct fft_setup *s, const DSPSplitComplex *c, vDSP_Stride stride, vDSP_Length log2n,
                            int direction) {
    if (c) bitten_fft_real(s, c->realp, c->imagp, sizeof(float), stride, log2n, direction);
}
DX_FN(vDSP_fft_zrip);

/* Complex (interleaved) to split complex, and back. Strides count floats
 * on the interleaved side in pairs, as Apple's do (2 = contiguous). */
static void d_vDSP_ctoz(const DSPComplex *c, vDSP_Stride ic, const DSPSplitComplex *z, vDSP_Stride iz, vDSP_Length n) {
    for (vDSP_Length i = 0; i < n; i++) {
        z->realp[i * (size_t)iz] = c[i * (size_t)ic / 2].real;
        z->imagp[i * (size_t)iz] = c[i * (size_t)ic / 2].imag;
    }
}
DX_FN(vDSP_ctoz);
static void d_vDSP_ztoc(const DSPSplitComplex *z, vDSP_Stride iz, DSPComplex *c, vDSP_Stride ic, vDSP_Length n) {
    for (vDSP_Length i = 0; i < n; i++) {
        c[i * (size_t)ic / 2].real = z->realp[i * (size_t)iz];
        c[i * (size_t)ic / 2].imag = z->imagp[i * (size_t)iz];
    }
}
DX_FN(vDSP_ztoc);

static void d_vDSP_vsmul(const float *a, vDSP_Stride ia, const float *b, float *c, vDSP_Stride ic, vDSP_Length n) {
    for (vDSP_Length i = 0; i < n; i++) c[i * (size_t)ic] = a[i * (size_t)ia] * *b;
}
DX_FN(vDSP_vsmul);
static void d_vDSP_vadd(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic,
                        vDSP_Length n) {
    for (vDSP_Length i = 0; i < n; i++) c[i * (size_t)ic] = a[i * (size_t)ia] + b[i * (size_t)ib];
}
DX_FN(vDSP_vadd);
static void d_vDSP_vmul(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Stride ic,
                        vDSP_Length n) {
    for (vDSP_Length i = 0; i < n; i++) c[i * (size_t)ic] = a[i * (size_t)ia] * b[i * (size_t)ib];
}
DX_FN(vDSP_vmul);
static void d_vDSP_zvabs(const DSPSplitComplex *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n) {
    for (vDSP_Length i = 0; i < n; i++)
        c[i * (size_t)ic] = hypotf(a->realp[i * (size_t)ia], a->imagp[i * (size_t)ia]);
}
DX_FN(vDSP_zvabs);
static void d_vDSP_zvmags(const DSPSplitComplex *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n) {
    for (vDSP_Length i = 0; i < n; i++) {
        float r = a->realp[i * (size_t)ia], m = a->imagp[i * (size_t)ia];
        c[i * (size_t)ic] = r * r + m * m;
    }
}
DX_FN(vDSP_zvmags);
static void d_vDSP_maxv(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) {
    float m = -INFINITY;
    for (vDSP_Length i = 0; i < n; i++) if (a[i * (size_t)ia] > m) m = a[i * (size_t)ia];
    *c = m;
}
DX_FN(vDSP_maxv);
static void d_vDSP_meanv(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) {
    double s = 0;
    for (vDSP_Length i = 0; i < n; i++) s += a[i * (size_t)ia];
    *c = n ? (float)(s / (double)n) : 0;
}
DX_FN(vDSP_meanv);
static void d_vDSP_rmsqv(const float *a, vDSP_Stride ia, float *c, vDSP_Length n) {
    double s = 0;
    for (vDSP_Length i = 0; i < n; i++) s += (double)a[i * (size_t)ia] * a[i * (size_t)ia];
    *c = n ? (float)sqrt(s / (double)n) : 0;
}
DX_FN(vDSP_rmsqv);

/* ---- vImage ---- */

typedef struct { void *data; unsigned long height, width; size_t rowBytes; } vImage_Buffer;
#define kvImageNoError 0
#define kvImageBufferSizeMismatch (-21774)
#define kvImageNullPointerArgument (-21772)

static long d_vImageConvert_RGB888toRGBA8888(const vImage_Buffer *src, const vImage_Buffer *alpha, uint8_t a,
                                             const vImage_Buffer *dst, bool premultiply, uint32_t flags) {
    if (!src || !dst || !src->data || !dst->data) return kvImageNullPointerArgument;
    if (src->width != dst->width || src->height != dst->height) return kvImageBufferSizeMismatch;
    for (unsigned long y = 0; y < src->height; y++) {
        const uint8_t *s = (const uint8_t *)src->data + y * src->rowBytes;
        const uint8_t *al = alpha && alpha->data ? (const uint8_t *)alpha->data + y * alpha->rowBytes : NULL;
        uint8_t *d = (uint8_t *)dst->data + y * dst->rowBytes;
        for (unsigned long x = 0; x < src->width; x++) {
            uint8_t av = al ? al[x] : a;
            for (int c = 0; c < 3; c++) d[x * 4 + c] = premultiply ? (uint8_t)((s[x * 3 + c] * av + 127) / 255) : s[x * 3 + c];
            d[x * 4 + 3] = av;
        }
    }
    return kvImageNoError;
}
DX_FN(vImageConvert_RGB888toRGBA8888);
/* 0 to 65535 becomes 0 to 1, as half precision numbers. */
static long d_vImageConvert_16Uto16F(const vImage_Buffer *src, const vImage_Buffer *dst, uint32_t flags) {
    if (!src || !dst || !src->data || !dst->data) return kvImageNullPointerArgument;
    if (dst->width > src->width || dst->height > src->height) return kvImageBufferSizeMismatch;
    for (unsigned long y = 0; y < dst->height; y++) {
        const uint16_t *from = (const uint16_t *)((const char *)src->data + y * src->rowBytes);
        uint16_t *to = (uint16_t *)((char *)dst->data + y * dst->rowBytes);
        for (unsigned long x = 0; x < dst->width; x++) {
            int e;
            double m = frexp(from[x] / 65535.0, &e); /* 0.5 to 1 times 2^e */
            to[x] = !from[x] ? 0 : e > -14 ? (uint16_t)(((e + 14) << 10) + lrint((m * 2 - 1) * 1024))
                                           : (uint16_t)lrint(ldexp(m, e + 24));
        }
    }
    return kvImageNoError;
}
DX_FN(vImageConvert_16Uto16F);

static long d_vImagePremultiplyData_RGBA8888(const vImage_Buffer *src, const vImage_Buffer *dst, uint32_t flags) {
    if (!src || !dst || !src->data || !dst->data) return kvImageNullPointerArgument;
    if (src->width != dst->width || src->height != dst->height) return kvImageBufferSizeMismatch;
    for (unsigned long y = 0; y < src->height; y++) {
        const uint8_t *s = (const uint8_t *)src->data + y * src->rowBytes;
        uint8_t *d = (uint8_t *)dst->data + y * dst->rowBytes;
        for (unsigned long x = 0; x < src->width; x++) {
            uint8_t a = s[x * 4 + 3];
            for (int c = 0; c < 3; c++) d[x * 4 + c] = (uint8_t)((s[x * 4 + c] * a + 127) / 255);
            d[x * 4 + 3] = a;
        }
    }
    return kvImageNoError;
}
DX_FN(vImagePremultiplyData_RGBA8888);

static long d_vImageUnpremultiplyData_RGBA8888(const vImage_Buffer *src, const vImage_Buffer *dst, uint32_t flags) {
    if (!src || !dst || !src->data || !dst->data) return kvImageNullPointerArgument;
    if (src->width != dst->width || src->height != dst->height) return kvImageBufferSizeMismatch;
    for (unsigned long y = 0; y < src->height; y++) {
        const uint8_t *s = (const uint8_t *)src->data + y * src->rowBytes;
        uint8_t *d = (uint8_t *)dst->data + y * dst->rowBytes;
        for (unsigned long x = 0; x < src->width; x++) {
            uint8_t a = s[x * 4 + 3];
            for (int c = 0; c < 3; c++) {
                unsigned v = a ? (s[x * 4 + c] * 255u + a / 2) / a : 0;
                d[x * 4 + c] = (uint8_t)(v > 255 ? 255 : v);
            }
            d[x * 4 + 3] = a;
        }
    }
    return kvImageNoError;
}
DX_FN(vImageUnpremultiplyData_RGBA8888);

/* How much of red, green and blue go into Y', Cb and Cr. */
struct argb_to_ycbcr { float r_y, g_y, b_y, r_cb, g_cb, b_cb_r_cr, g_cr, b_cr; };
static const struct argb_to_ycbcr matrix_709 = {0.2126f, 0.7152f, 0.0722f, -0.1146f, -0.3854f, 0.5f, -0.4542f, -0.0458f};
static const struct argb_to_ycbcr matrix_601 = {0.299f, 0.587f, 0.114f, -0.168736f, -0.331264f, 0.5f, -0.418688f, -0.081312f};
static const struct argb_to_ycbcr *const matrix_709_pointer = &matrix_709, *const matrix_601_pointer = &matrix_601;
DX_EXPORT("_kvImage_ARGBToYpCbCrMatrix_ITU_R_709_2", &matrix_709_pointer);
DX_EXPORT("_kvImage_ARGBToYpCbCrMatrix_ITU_R_601_4", &matrix_601_pointer);

static long d_vImageBufferFill_ARGB8888(const vImage_Buffer *dst, const uint8_t *color, uint32_t flags) {
    if (!dst || !dst->data || !color) return kvImageNullPointerArgument;
    for (unsigned long y = 0; y < dst->height; y++) {
        uint8_t *d = (uint8_t *)dst->data + y * dst->rowBytes;
        for (unsigned long x = 0; x < dst->width; x++) memcpy(d + x * 4, color, 4);
    }
    return kvImageNoError;
}
DX_FN(vImageBufferFill_ARGB8888);

static long d_vImageLookupTable_Planar8toPlanarF(const vImage_Buffer *src, const vImage_Buffer *dst, const float *table,
                                                 uint32_t flags) {
    if (!src || !dst || !src->data || !dst->data || !table) return kvImageNullPointerArgument;
    if (src->width < dst->width || src->height < dst->height) return kvImageBufferSizeMismatch;
    for (unsigned long y = 0; y < dst->height; y++) {
        const uint8_t *s = (const uint8_t *)src->data + y * src->rowBytes;
        float *d = (float *)((uint8_t *)dst->data + y * dst->rowBytes);
        for (unsigned long x = 0; x < dst->width; x++) d[x] = table[s[x]];
    }
    return kvImageNoError;
}
DX_FN(vImageLookupTable_Planar8toPlanarF);

static uint8_t clamp8(int64_t v) { return v < 0 ? 0 : v > 255 ? 255 : (uint8_t)v; }
/* Each pixel, a row of four channels, times the matrix. */
static long d_vImageMatrixMultiply_ARGB8888(const vImage_Buffer *src, const vImage_Buffer *dst, const int16_t *matrix, int32_t divisor,
                                            const int16_t *before, const int32_t *after, uint32_t flags) {
    if (!src || !dst || !src->data || !dst->data || !matrix) return kvImageNullPointerArgument;
    if (src->width < dst->width || src->height < dst->height) return kvImageBufferSizeMismatch;
    if (!divisor) divisor = 1;
    for (unsigned long y = 0; y < dst->height; y++) {
        const uint8_t *s = (const uint8_t *)src->data + y * src->rowBytes;
        uint8_t *d = (uint8_t *)dst->data + y * dst->rowBytes;
        for (unsigned long x = 0; x < dst->width; x++, s += 4, d += 4) {
            int64_t sum[4];
            for (int out = 0; out < 4; out++) {
                sum[out] = after ? after[out] : 0;
                for (int in = 0; in < 4; in++) sum[out] += (int64_t)(s[in] + (before ? before[in] : 0)) * matrix[4 * in + out];
            }
            for (int out = 0; out < 4; out++) d[out] = clamp8(sum[out] / divisor);
        }
    }
    return kvImageNoError;
}
DX_FN(vImageMatrixMultiply_ARGB8888);

/* The mean over a box around each pixel. Beyond the edges lies the edge's
 * own pixel, or the background colour (kvImageBackgroundColorFill). */
static long d_vImageBoxConvolve_ARGB8888(const vImage_Buffer *src, const vImage_Buffer *dst, void *temp, unsigned long left,
                                         unsigned long top, uint32_t high, uint32_t wide, const uint8_t *background, uint32_t flags) {
    enum { InvalidKernelSize = -21767, BackgroundFill = 4, GetTempBufferSize = 128 };
    if (flags & GetTempBufferSize) return 0;
    if (!src || !dst || !src->data || !dst->data) return kvImageNullPointerArgument;
    if (!(high & 1) || !(wide & 1)) return InvalidKernelSize;
    long w = (long)src->width, h = (long)src->height, rx = wide / 2, ry = high / 2;
    bool fill = flags & BackgroundFill && background;
    uint32_t *sums = malloc((size_t)(w ? w : 1) * 4 * sizeof *sums); /* of each column's box */
    if (!sums) return kvImageNullPointerArgument;
    for (unsigned long y = 0; y < dst->height; y++) {
        memset(sums, 0, (size_t)w * 4 * sizeof *sums);
        for (long k = -ry; k <= ry; k++) {
            long at = (long)(y + top) + k;
            bool outside = at < 0 || at >= h;
            const uint8_t *s = (const uint8_t *)src->data + (at < 0 ? 0 : at >= h ? h - 1 : at) * (long)src->rowBytes;
            for (long i = 0; i < w * 4; i++) sums[i] += outside && fill ? background[i & 3] : s[i];
        }
        uint8_t *d = (uint8_t *)dst->data + y * dst->rowBytes;
        for (int c = 0; c < 4; c++) {
            uint64_t edge = fill ? (uint64_t)background[c] * high : 0, sum = 0;
#define COLUMN(x) ((x) < 0 ? fill ? edge : sums[c] : (x) >= w ? fill ? edge : sums[(w - 1) * 4 + c] : sums[(x) * 4 + c])
            for (long k = -rx; k <= rx; k++) sum += COLUMN((long)left + k);
            for (unsigned long x = 0; x < dst->width; x++) {
                long at = (long)(x + left);
                d[x * 4 + (unsigned)c] = (uint8_t)((sum + (uint64_t)high * wide / 2) / ((uint64_t)high * wide));
                sum += COLUMN(at + rx + 1);
                sum -= COLUMN(at - rx);
            }
#undef COLUMN
        }
    }
    free(sums);
    return kvImageNoError;
}
DX_FN(vImageBoxConvolve_ARGB8888);
