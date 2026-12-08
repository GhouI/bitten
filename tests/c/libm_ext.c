/* Extended libm and Darwin FP-classification imports. */
#include "darwin.h"

double erf(double), erfc(double), fdim(double, double);
double asinh(double), acosh(double), atanh(double);
double j0(double), j1(double), jn(int, double), y0(double), y1(double), yn(int, double);
double lgamma(double), lgamma_r(double, int *), tgamma(double), logb(double);
double nextafter(double, double), nexttoward(double, long double);
double scalb(double, double), scalbln(double, long), scalbn(double, int);
float asinf(float), acosf(float), atanf(float), cbrtf(float);
float exp2f(float), ldexpf(float, int), scalbnf(float, int);
int __isfinited(double), __isfinitef(float);
int __isinfd(double), __isinff(float);
int __isnand(double), __isnanf(float);
int __isnormald(double), __isnormalf(float);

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
    CHECK(exp2f(-3.0f) == 0.125f && cbrtf(-27.0f) == -3.0f);
    float s = asinf(1.0f), a = acosf(0.0f), t = atanf(1.0f);
    CHECK(s > 1.57079f && s < 1.57080f);
    CHECK(a > 1.57079f && a < 1.57080f);
    CHECK(t > 0.78539f && t < 0.78540f);
    double dinf = __builtin_inf(), dnan = __builtin_nan("");
    float finf = __builtin_inff(), fnan = __builtin_nanf("");
    CHECK(__isfinited(0.0) && __isfinited(-1.25) && !__isfinited(dinf) && !__isfinited(dnan));
    CHECK(__isfinitef(0.0f) && __isfinitef(-1.25f) && !__isfinitef(finf) && !__isfinitef(fnan));
    CHECK(!__isinfd(1.0) && __isinfd(dinf) && __isinfd(-dinf) && !__isinfd(dnan));
    CHECK(!__isinff(1.0f) && __isinff(finf) && __isinff(-finf) && !__isinff(fnan));
    CHECK(!__isnand(1.0) && !__isnand(dinf) && __isnand(dnan));
    CHECK(!__isnanf(1.0f) && !__isnanf(finf) && __isnanf(fnan));
    CHECK(__isnormald(1.0) && !__isnormald(0.0) && !__isnormald(dinf) && !__isnormald(dnan));
    CHECK(__isnormalf(1.0f) && !__isnormalf(0.0f) && !__isnormalf(finf) && !__isnormalf(fnan));
    puts("libm extensions ok");
    return 0;
}
