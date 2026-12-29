/* vDSP's vector functions: values worked out by hand from Apple's formulas,
 * with strides and in both precisions. */
#include "darwin.h"
double fabs(double), sin(double);
typedef struct { float *realp, *imagp; } Split;
typedef unsigned long Count;
#define F2(name) void name(const float *, long, const float *, long, float *, long, Count)
#define F1(name) void name(const float *, long, float *, long, Count)
#define SUM(name) void name(const float *, long, float *, Count)
F2(vDSP_vsub); F2(vDSP_vdiv); F2(vDSP_vadd); F2(vDSP_vmul); F2(vDSP_vmax);
F1(vDSP_vabs); F1(vDSP_vneg); F1(vDSP_vssq);
SUM(vDSP_sve); SUM(vDSP_svesq); SUM(vDSP_svemg); SUM(vDSP_maxmgv); SUM(vDSP_maxv); SUM(vDSP_minv); SUM(vDSP_meanv); SUM(vDSP_rmsqv);
void vDSP_vsubD(const double *, long, const double *, long, double *, long, Count);
void vDSP_vsadd(const float *, long, const float *, float *, long, Count), vDSP_vsaddD(const double *, long, const double *, double *, long, Count);
void vDSP_vsma(const float *, long, const float *, const float *, long, float *, long, Count);
void vDSP_vsmsa(const float *, long, const float *, const float *, float *, long, Count);
void vDSP_vclip(const float *, long, const float *, const float *, float *, long, Count);
void vDSP_conv(const float *, long, const float *, long, float *, long, Count, Count);
void vDSP_deq22(const float *, long, const float *, float *, long, Count);
void vDSP_deq22D(const double *, long, const double *, double *, long, Count);
void vDSP_zvmul(const Split *, long, const Split *, long, const Split *, long, Count, int);
void vDSP_zvphas(const Split *, long, float *, long, Count);
void vDSP_maxmgvi(const float *, long, float *, Count *, Count), vDSP_minvi(const float *, long, float *, Count *, Count);
void vDSP_mmul(const float *, long, const float *, long, float *, long, Count, Count, Count);
void vDSP_mtrans(const float *, long, float *, long, Count, Count);
void vDSP_vramp(const float *, const float *, float *, long, Count), vDSP_vgen(const float *, const float *, float *, long, Count);
void vDSP_vrvrs(float *, long, Count);
void vDSP_normalize(const float *, long, float *, long, float *, float *, Count);
void vDSP_hann_window(float *, Count, int);
void vDSP_vflt16(const short *, long, float *, long, Count);
void vDSP_vfix16(const float *, long, short *, long, Count), vDSP_vfixr16(const float *, long, short *, long, Count);
void vDSP_vdbcon(const float *, long, const float *, float *, long, Count, unsigned);
void vDSP_desamp(const float *, long, const float *, float *, Count, Count);

static int same(const float *a, const float *b, int n) {
    for (int i = 0; i < n; i++) if (!(fabs(a[i] - b[i]) < 1e-5)) { printf("%d: %g, not %g\n", i, a[i], b[i]); return 0; }
    return 1;
}
#define SAME(a, ...) CHECK(same(a, (const float[])__VA_ARGS__, sizeof((const float[])__VA_ARGS__) / sizeof(float)))

int main(void) {
    const float a[] = {1, -2, 3, -4, 5, -6}, b[] = {2, 4, 8, 16, 32, 64};
    float c[8] = {0}, v;
    vDSP_vsub(a, 1, b, 1, c, 1, 3); /* the first is taken from the second */
    SAME(c, {1, 6, 5});
    vDSP_vdiv(b, 1, a, 1, c, 1, 2);
    SAME(c, {0.5f, -0.5f});
    vDSP_vadd(a, 2, b, -1, c, 1, 1);
    vDSP_vmul(a, 2, b + 5, -2, c, 2, 3);
    CHECK(c[0] == 64 && c[2] == 48 && c[4] == 20);
    vDSP_vmax(a, 1, b, 1, c, 1, 2);
    SAME(c, {2, 4});
    vDSP_vabs(a, 1, c, 1, 4);
    SAME(c, {1, 2, 3, 4});
    vDSP_vssq(a, 1, c, 1, 3);
    SAME(c, {1, -4, 9});
    const float two = 2, ten = 10, low = -3, high = 4;
    vDSP_vsadd(a, 1, &ten, c, 1, 3);
    SAME(c, {11, 8, 13});
    vDSP_vsma(a, 1, &ten, b, 1, c, 1, 3);
    SAME(c, {12, -16, 38});
    vDSP_vsmsa(a, 1, &ten, &two, c, 1, 3);
    SAME(c, {12, -18, 32});
    vDSP_vclip(a, 1, &low, &high, c, 1, 6);
    SAME(c, {1, -2, 3, -3, 4, -3});
    vDSP_vdbcon(b, 1, &two, c, 1, 1, 0);
    CHECK(c[0] == 0);
    vDSP_vdbcon(&ten, 1, (const float[]){1}, c, 1, 1, 1);
    CHECK(fabs(c[0] - 20) < 1e-5);

    vDSP_sve(a, 2, &v, 3);
    CHECK(v == 9);
    vDSP_svesq(a, 1, &v, 3);
    CHECK(v == 14);
    vDSP_svemg(a, 1, &v, 6);
    CHECK(v == 21);
    vDSP_maxmgv(a, 1, &v, 6);
    CHECK(v == 6);
    vDSP_maxmgv(a, 1, &v, 0);
    CHECK(v == 0);
    vDSP_maxv(a, 1, &v, 0);
    CHECK(v < -1e38);
    vDSP_minv(a, 1, &v, 4);
    CHECK(v == -4);
    vDSP_meanv(a, 1, &v, 2);
    CHECK(v == -0.5f);
    Count at;
    vDSP_maxmgvi(a, 2, &v, &at, 3);
    CHECK(v == 5 && at == 4);
    vDSP_minvi(a, 1, &v, &at, 4);
    CHECK(v == -4 && at == 3);

    /* Correlation, then convolution with the filter backwards. */
    const float filter[] = {1, 10, 100};
    vDSP_conv(a, 1, filter, 1, c, 1, 4, 3);
    SAME(c, {281, -372, 463, -554});
    vDSP_conv(a, 1, filter + 2, -1, c, 1, 2, 3);
    SAME(c, {83, -174});
    vDSP_desamp(a, 2, filter, c, 2, 3);
    SAME(c, {281, 463});

    /* A second order section: its state is the two elements before. */
    const double in[] = {0, 0, 1, 0, 0, 0}, section[] = {1, 2, 1, -0.5, 0.25};
    double out[6] = {0};
    vDSP_deq22D(in, 1, section, out, 1, 4);
    CHECK(out[2] == 1 && out[3] == 2.5 && out[4] == 1 + 1.25 - 0.25 && out[5] == 1 - 0.625);
    const float inf[] = {0, 0, 0, 1, 0, 0}, sectionf[] = {1, 0, 0, -1, 0};
    vDSP_deq22(inf, 1, sectionf, c, 1, 0);
    c[0] = c[1] = 3;
    vDSP_deq22(inf, 1, sectionf, c, 1, 4);
    SAME(c, {3, 3, 3, 4, 4, 4});

    float ar[] = {1, 2}, ai[] = {2, 0}, br[] = {3, 1}, bi[] = {4, 1}, zr[2], zi[2];
    Split za = {ar, ai}, zb = {br, bi}, zc = {zr, zi};
    vDSP_zvmul(&za, 1, &zb, 1, &zc, 1, 2, 1);
    CHECK(zr[0] == -5 && zi[0] == 10 && zr[1] == 2 && zi[1] == 2);
    vDSP_zvmul(&za, 1, &zb, 1, &za, 1, 2, -1); /* conj(a) b, in place */
    CHECK(ar[0] == 11 && ai[0] == -2);
    vDSP_zvphas(&zb, 1, c, 1, 2);
    CHECK(fabs(c[1] - 0.785398f) < 1e-6);

    const float m[] = {1, 2, 3, 4, 5, 6};
    vDSP_mmul(m, 1, m, 1, c, 1, 2, 2, 3); /* 2 by 3 times 3 by 2, by rows */
    SAME(c, {22, 28, 49, 64});
    vDSP_mtrans(m, 1, c, 1, 3, 2);
    SAME(c, {1, 4, 2, 5, 3, 6});
    vDSP_vramp(&ten, &two, c, 1, 3);
    SAME(c, {10, 12, 14});
    vDSP_vgen(&two, &ten, c, 1, 5);
    SAME(c, {2, 4, 6, 8, 10});
    vDSP_vrvrs(c, 1, 5);
    SAME(c, {10, 8, 6, 4, 2});
    float mean, deviation;
    vDSP_normalize(c, 1, c, 1, &mean, &deviation, 5);
    CHECK(mean == 6 && fabs(deviation - 2.828427f) < 1e-5 && fabs(c[0] - 1.414214f) < 1e-5);
    vDSP_hann_window(c, 4, 0);
    SAME(c, {0, 0.5f, 1, 0.5f});
    const short whole[] = {-3, 32767};
    vDSP_vflt16(whole, 1, c, 1, 2);
    SAME(c, {-3, 32767});
    short cut[3];
    const float parts[] = {1.7f, -1.7f, 2.4f};
    vDSP_vfix16(parts, 1, cut, 1, 3);
    CHECK(cut[0] == 1 && cut[1] == -1 && cut[2] == 2);
    vDSP_vfixr16(parts, 1, cut, 1, 3);
    CHECK(cut[0] == 2 && cut[1] == -2 && cut[2] == 2);
    double da[] = {5, 6}, db[] = {1, 2}, by = 3;
    vDSP_vsubD(db, 1, da, 1, da, 1, 2);
    vDSP_vsaddD(da, 1, &by, da, 1, 2);
    CHECK(da[0] == 7 && da[1] == 7);
    puts("accelerate vdsp ok");
    return 0;
}
