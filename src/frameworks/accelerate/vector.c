/* Accelerate, continued: vDSP's double precision transforms and vector
 * arithmetic, and vForce, whose functions take the count by pointer and
 * write their first argument. */
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "fft.h"

#define EACH for (vDSP_Length i = 0; i < n; i++)
#define A a[(vDSP_Stride)i * ia]
#define B b[(vDSP_Stride)i * ib]
#define C c[(vDSP_Stride)i * ic]

static struct fft_setup *d_vDSP_create_fftsetupD(vDSP_Length log2n, int radix) { return bitten_fft_create(log2n); }
DX_FN(vDSP_create_fftsetupD);
static void d_vDSP_destroy_fftsetupD(struct fft_setup *s) { bitten_fft_destroy(s); }
DX_FN(vDSP_destroy_fftsetupD);

/* The transforms with a caller's scratch buffer; ours brings its own. */
static void d_vDSP_fft_zript(struct fft_setup *s, const DSPSplitComplex *c, vDSP_Stride stride,
                             const DSPSplitComplex *scratch, vDSP_Length log2n, int direction) {
    bitten_fft_real(s, c->realp, c->imagp, sizeof(float), stride, log2n, direction);
}
DX_FN(vDSP_fft_zript);
static void d_vDSP_fft_zriptD(struct fft_setup *s, const DSPDoubleSplitComplex *c, vDSP_Stride stride,
                              const DSPDoubleSplitComplex *scratch, vDSP_Length log2n, int direction) {
    bitten_fft_real(s, c->realp, c->imagp, sizeof(double), stride, log2n, direction);
}
DX_FN(vDSP_fft_zriptD);

static void d_vDSP_ctozD(const double *a, vDSP_Stride ia, const DSPDoubleSplitComplex *z, vDSP_Stride ic, vDSP_Length n) {
    EACH {
        z->realp[(vDSP_Stride)i * ic] = a[(vDSP_Stride)i * ia];
        z->imagp[(vDSP_Stride)i * ic] = a[(vDSP_Stride)i * ia + 1];
    }
}
DX_FN(vDSP_ctozD);
static void d_vDSP_ztocD(const DSPDoubleSplitComplex *z, vDSP_Stride ia, double *c, vDSP_Stride ic, vDSP_Length n) {
    EACH {
        c[(vDSP_Stride)i * ic] = z->realp[(vDSP_Stride)i * ia];
        c[(vDSP_Stride)i * ic + 1] = z->imagp[(vDSP_Stride)i * ia];
    }
}
DX_FN(vDSP_ztocD);
static void d_vDSP_zvmagsD(const DSPDoubleSplitComplex *a, vDSP_Stride ia, double *c, vDSP_Stride ic, vDSP_Length n) {
    EACH {
        double r = a->realp[(vDSP_Stride)i * ia], m = a->imagp[(vDSP_Stride)i * ia];
        C = r * r + m * m;
    }
}
DX_FN(vDSP_zvmagsD);

static void d_vDSP_dotpr(const float *a, vDSP_Stride ia, const float *b, vDSP_Stride ib, float *c, vDSP_Length n) {
    double sum = 0;
    EACH sum += (double)A * B;
    *c = (float)sum;
}
DX_FN(vDSP_dotpr);
static void d_vDSP_vclr(float *c, vDSP_Stride ic, vDSP_Length n) { EACH C = 0; }
DX_FN(vDSP_vclr);
static void d_vDSP_vclrD(double *c, vDSP_Stride ic, vDSP_Length n) { EACH C = 0; }
DX_FN(vDSP_vclrD);
static void d_vDSP_vsdiv(const float *a, vDSP_Stride ia, const float *b, float *c, vDSP_Stride ic, vDSP_Length n) { EACH C = A / *b; }
DX_FN(vDSP_vsdiv);
static void d_vDSP_vsdivD(const double *a, vDSP_Stride ia, const double *b, double *c, vDSP_Stride ic, vDSP_Length n) { EACH C = A / *b; }
DX_FN(vDSP_vsdivD);
static void d_vDSP_vdpsp(const double *a, vDSP_Stride ia, float *c, vDSP_Stride ic, vDSP_Length n) { EACH C = (float)A; }
DX_FN(vDSP_vdpsp);
static void d_vDSP_vspdp(const float *a, vDSP_Stride ia, double *c, vDSP_Stride ic, vDSP_Length n) { EACH C = A; }
DX_FN(vDSP_vspdp);

/* ---- vForce ---- */

#define VV1(name, type, f) \
    static void d_##name(type *y, const type *x, const int *n) { for (int i = 0; i < *n; i++) y[i] = f(x[i]); } \
    DX_FN(name);
VV1(vvexp, double, exp)
VV1(vvexpf, float, expf)
VV1(vvlog, double, log)
VV1(vvlogf, float, logf)
VV1(vvsqrt, double, sqrt)
VV1(vvsqrtf, float, sqrtf)
#define VV_PAIR(suffix, type) \
    static void d_vvatan2##suffix(type *z, const type *y, const type *x, const int *n) { \
        for (int i = 0; i < *n; i++) z[i] = atan2##suffix(y[i], x[i]); \
    } \
    DX_FN(vvatan2##suffix); \
    static void d_vvsincos##suffix(type *s, type *c, const type *x, const int *n) { \
        for (int i = 0; i < *n; i++) { \
            type v = x[i]; \
            s[i] = sin##suffix(v); \
            c[i] = cos##suffix(v); \
        } \
    } \
    DX_FN(vvsincos##suffix);
VV_PAIR(, double)
VV_PAIR(f, float)
