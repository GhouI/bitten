/* Extended libm and Darwin FP-classification imports. */
#include "darwin.h"

double erf(double), erfc(double), fdim(double, double);
double asinh(double), acosh(double), atanh(double);
double j0(double), j1(double), jn(int, double), y0(double), y1(double), yn(int, double);
double lgamma(double), lgamma_r(double, int *), tgamma(double), logb(double);
double nextafter(double, double), nexttoward(double, long double);
double scalb(double, double), scalbln(double, long), scalbn(double, int);
float asinf(float), acosf(float), atanf(float), cbrtf(float);
float sinhf(float), coshf(float), tanhf(float);
float exp2f(float), expm1f(float), log1pf(float);
float ldexpf(float, int), scalbnf(float, int), scalblnf(float, long);
float copysignf(float, float), fdimf(float, float), nanf(const char *);
long lrintf(float);
long long llroundf(float), llrint(double), llrintf(float);
int __fpclassify(long double);
int __isfinited(double), __isfinitef(float), __isfinite(long double);
int __isinfd(double), __isinff(float), __isinf(long double);
int __isnand(double), __isnanf(float), __isnan(long double);
int __isnormald(double), __isnormalf(float), __isnormal(long double);
int __signbitf(float), __signbitd(double), __signbitl(long double);

int main(void) {
    int sign = 0;
    CHECK(erf(0) == 0 && erfc(0) == 1 && fdim(5, 2) == 3);
    CHECK(asinh(0) == 0 && acosh(1) == 0 && atanh(0) == 0);
    CHECK(j0(0) == 1 && j1(0) == 0 && jn(2, 0) == 0);
    CHECK(yn(0, 1) == y0(1) && yn(1, 1) == y1(1));
    CHECK(lgamma(1) == 0 && lgamma_r(1, &sign) == 0 && sign == 1);
    CHECK(tgamma(5) == 24 && logb(8) == 3);
    CHECK(nextafter(1, 2) == 0x1.0000000000001p0);
    CHECK(nexttoward(1, 2.0L) == 0x1.0000000000001p0);
    CHECK(scalb(1.5, 2) == 6 && scalbln(1.5, -2L) == 0.375);
    CHECK(scalbn(0.75, 5) == 24 && scalbnf(0.75f, 5) == 24.0f && ldexpf(8.0f, -2) == 2.0f);
    CHECK(scalblnf(1.5f, -2L) == 0.375f);
    CHECK(exp2f(-3.0f) == 0.125f && cbrtf(-27.0f) == -3.0f);
    CHECK(sinhf(0.0f) == 0.0f && coshf(0.0f) == 1.0f && tanhf(0.0f) == 0.0f);
    CHECK(expm1f(0.0f) == 0.0f && log1pf(0.0f) == 0.0f);
    CHECK(copysignf(3.0f, -1.0f) == -3.0f && fdimf(5.0f, 2.0f) == 3.0f);

    float s = asinf(1.0f), a = acosf(0.0f), t = atanf(1.0f);
    CHECK(s > 1.57079f && s < 1.57080f);
    CHECK(a > 1.57079f && a < 1.57080f);
    CHECK(t > 0.78539f && t < 0.78540f);

    CHECK(llroundf(2.5f) == 3 && llroundf(-2.5f) == -3 && llroundf(-1.25f) == -1);
    CHECK(llroundf(33554432.0f) == 33554432LL);
    CHECK(llrint(2.5) == 2 && llrint(-3.5) == -4 && llrintf(2.5f) == 2 && lrintf(2.5f) == 2);
    volatile float fnan_fn = nanf("");
    CHECK(fnan_fn != fnan_fn);

    double dinf = __builtin_inf(), dnan = __builtin_nan("");
    float finf = __builtin_inff(), fnan = __builtin_nanf("");
    long double linf = __builtin_infl(), lnan = __builtin_nanl("");
    CHECK(__isfinited(0.0) && __isfinited(-1.25) && !__isfinited(dinf) && !__isfinited(dnan));
    CHECK(__isfinitef(0.0f) && __isfinitef(-1.25f) && !__isfinitef(finf) && !__isfinitef(fnan));
    CHECK(__isfinite(0.0L) && __isfinite(-1.25L) && !__isfinite(linf) && !__isfinite(lnan));
    CHECK(!__isinfd(1.0) && __isinfd(dinf) && __isinfd(-dinf) && !__isinfd(dnan));
    CHECK(!__isinff(1.0f) && __isinff(finf) && __isinff(-finf) && !__isinff(fnan));
    CHECK(!__isinf(1.0L) && __isinf(linf) && __isinf(-linf) && !__isinf(lnan));
    CHECK(!__isnand(1.0) && !__isnand(dinf) && __isnand(dnan));
    CHECK(!__isnanf(1.0f) && !__isnanf(finf) && __isnanf(fnan));
    CHECK(!__isnan(1.0L) && !__isnan(linf) && __isnan(lnan));
    CHECK(__isnormald(1.0) && !__isnormald(0.0) && !__isnormald(dinf) && !__isnormald(dnan));
    CHECK(__isnormalf(1.0f) && !__isnormalf(0.0f) && !__isnormalf(finf) && !__isnormalf(fnan));
    CHECK(__isnormal(1.0L) && !__isnormal(0.0L) && !__isnormal(linf) && !__isnormal(lnan));
    CHECK(__fpclassify(lnan) == 1 && __fpclassify(linf) == 2 && __fpclassify(0.0L) == 3 &&
          __fpclassify(1.0L) == 4);
    CHECK(__signbitf(-0.0f) && !__signbitf(0.0f));
    CHECK(__signbitd(-1.0) && !__signbitd(1.0));
    CHECK(__signbitl(-1.0L) && !__signbitl(1.0L));
    puts("libm extensions ok");
    return 0;
}
