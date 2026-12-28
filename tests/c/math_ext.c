/* Long double, complex and floating-point environment functions. */
#include "darwin.h"

long double sinl(long double), powl(long double, long double), frexpl(long double, int *), log2l(long double);
long double copysignl(long double, long double);
double _Complex csqrt(double _Complex), cexp(double _Complex);
double cabs(double _Complex);
long double cabsl(long double _Complex);
float _Complex conjf(float _Complex);
double __sinpi(double), __cospi(double), __tanpi(double), remquo(double, double, int *);
void __sincos(double, double *, double *);
int fegetround(void), fesetround(int), feclearexcept(int), feraiseexcept(int), fetestexcept(int);
typedef struct { uint16_t control, status; uint32_t mxcsr; char reserved[8]; } fenv_t;
extern const fenv_t _FE_DFL_ENV;
int fegetenv(fenv_t *), fesetenv(const fenv_t *), feholdexcept(fenv_t *), feupdateenv(const fenv_t *);
int fegetexceptflag(uint16_t *, int), fesetexceptflag(const uint16_t *, int);

#define FE_DIVBYZERO 4
#define FE_INEXACT 0x20
#define FE_ALL 0x3f
#define FE_UPWARD 0x800

static volatile double one = 1, three = 3, zero = 0;
static volatile double _Complex z = 3 + 4i, w = 1 - 2i;

int main(void) {
    int e = 0;
    CHECK(sinl(0) == 0 && powl(2, 70) == 0x1p70L && frexpl(8, &e) == 0.5L && e == 4 && log2l(1024) == 10);
    CHECK(copysignl(1.0L, -0.0L) == -1);
    CHECK(remquo(7, 2, &e) == -1 && (e & 7) == 4);

    CHECK(cabs(z) == 5 && cabsl(3 + 4i) == 5);
    double _Complex r = csqrt(-4);
    CHECK(__real__ r == 0 && __imag__ r == 2);
    r = z * w;                      /* __muldc3 */
    CHECK(__real__ r == 11 && __imag__ r == -2);
    r = cexp(0);
    CHECK(__real__ r == 1 && __imag__ r == 0);
    float _Complex f = conjf(1.0f + 2.0fi);
    CHECK(__real__ f == 1 && __imag__ f == -2);

    CHECK(__sinpi(1) == 0 && __sinpi(0.5) == 1 && __sinpi(-2.5) == -1 && __cospi(0.5) == 0 && __cospi(3) == -1);
    CHECK(__sinpi(1.0 / 6) > 0.49999999999999 && __sinpi(1.0 / 6) < 0.50000000000001);
    CHECK(__cospi(2.0 / 3) < -0.49999999999999 && __cospi(2.0 / 3) > -0.50000000000001);
    CHECK(__tanpi(0.25) > 0.99999999999999 && __tanpi(0.25) < 1.00000000000001);
    double s, c;
    __sincos(0, &s, &c);
    CHECK(s == 0 && c == 1);

    CHECK(sizeof(fenv_t) == 16 && _FE_DFL_ENV.control == 0x37f && _FE_DFL_ENV.mxcsr == 0x1f80);
    struct { fenv_t env; uint32_t guard; } saved = {.guard = 0x5a5a5a5a};
    double down = one / three;
    CHECK(fegetround() == 0 && fesetround(FE_UPWARD) == 0 && fegetround() == FE_UPWARD);
    CHECK(one / three > down);
    CHECK(fegetenv(&saved.env) == 0 && saved.guard == 0x5a5a5a5a);
    CHECK(fesetenv(&_FE_DFL_ENV) == 0 && fegetround() == 0 && one / three == down);
    CHECK(fesetenv(&saved.env) == 0 && fegetround() == FE_UPWARD);
    CHECK(fesetenv(&_FE_DFL_ENV) == 0 && fetestexcept(FE_ALL) == 0);

    volatile double inf = one / zero;
    CHECK(inf > 1 && fetestexcept(FE_ALL) == FE_DIVBYZERO);
    uint16_t flag;
    CHECK(fegetexceptflag(&flag, FE_ALL) == 0 && feclearexcept(FE_ALL) == 0 && fetestexcept(FE_ALL) == 0);
    CHECK(fesetexceptflag(&flag, FE_ALL) == 0 && fetestexcept(FE_ALL) == FE_DIVBYZERO);
    CHECK(feholdexcept(&saved.env) == 0 && fetestexcept(FE_ALL) == 0 && saved.guard == 0x5a5a5a5a);
    inf = one / three;
    CHECK(feupdateenv(&saved.env) == 0 && fetestexcept(FE_ALL) == (FE_DIVBYZERO | FE_INEXACT));
    puts("ok");
    return 0;
}
