/* libm beyond double and float: long double, complex, the floating-point
 * environment. Long double is the x87 80-bit format on both systems and
 * complex values travel in the same registers, so glibc's functions serve
 * as they are; fenv_t is laid out differently. */
#define _GNU_SOURCE
#include <complex.h>
#include <fenv.h>
#include <math.h>
#include <string.h>

#include "dx.h"

/* ---- long double ------------------------------------------------------- */

DX_PASS(sinl); DX_PASS(cosl); DX_PASS(tanl); DX_PASS(asinl); DX_PASS(acosl); DX_PASS(atanl); DX_PASS(atan2l);
DX_PASS(sinhl); DX_PASS(coshl); DX_PASS(tanhl); DX_PASS(asinhl); DX_PASS(acoshl); DX_PASS(atanhl);
DX_PASS(expl); DX_PASS(exp2l); DX_PASS(expm1l); DX_PASS(logl); DX_PASS(log2l); DX_PASS(log10l); DX_PASS(log1pl);
DX_PASS(powl); DX_PASS(cbrtl); DX_PASS(hypotl); DX_PASS(erfl); DX_PASS(erfcl); DX_PASS(lgammal); DX_PASS(tgammal);
DX_PASS(scalblnl); DX_PASS(logbl);
DX_PASS(nearbyintl); DX_PASS(lrintl); DX_PASS(llrintl); DX_PASS(lroundl); DX_PASS(llroundl); DX_PASS(remquol);
DX_PASS(copysignl); DX_PASS(nanl); DX_PASS(nextafterl); DX_PASS(nexttowardl); DX_PASS(fdiml); DX_PASS(fmaxl);
DX_PASS(fminl);
/* also missing in double and float */
DX_PASS(remquo); DX_PASS(remquof); DX_PASS(nexttowardf); DX_PASS(significand); DX_PASS(drem); DX_PASS(lgammaf_r);
DX_PASS(lgammal_r);
DX_EXPORT("___sincos", sincos);
DX_EXPORT("___sincosf", sincosf);
DX_EXPORT("_signgam", &signgam);

/* FP_ILOGB0 and FP_ILOGBNAN are INT_MIN on Darwin, as in glibc on x86. */
DX_PASS(ilogb); DX_PASS(ilogbf); DX_PASS(ilogbl);

/* What <math.h>'s classification macros call for a long double. Darwin's
 * numbers differ from glibc's. */
static int d___fpclassifyl(long double x) {
    switch (fpclassify(x)) {
    case FP_NAN: return 1;
    case FP_INFINITE: return 2;
    case FP_ZERO: return 3;
    case FP_SUBNORMAL: return 5;
    default: return 4;
    }
}
static int d___isfinitel(long double x) { return isfinite(x) != 0; }
static int d___isinfl(long double x) { return isinf(x) != 0; }
static int d___isnanl(long double x) { return isnan(x) != 0; }
static int d___isnormall(long double x) { return isnormal(x) != 0; }
DX_FN(__fpclassifyl); DX_FN(__isfinitel); DX_FN(__isinfl); DX_FN(__isnanl); DX_FN(__isnormall);

/* sin(pi x) and friends, exact at multiples of a half. */
static double d___sinpi(double x) {
    double r = remainder(x, 2.0), a = fabs(r);
    if (a == 0 || a == 1) return copysign(0.0, x);
    if (a == 0.5) return copysign(1.0, r);
    return a <= 0.25 ? sin(M_PI * r) : a < 0.75 ? copysign(cos(M_PI * (0.5 - a)), r) : copysign(sin(M_PI * (1 - a)), r);
}
static double d___cospi(double x) {
    double a = fabs(remainder(x, 2.0));
    if (a == 0.5) return 0;
    return a <= 0.25 ? cos(M_PI * a) : a < 0.75 ? sin(M_PI * (0.5 - a)) : -cos(M_PI * (1 - a));
}
static double d___tanpi(double x) {
    double r = remainder(x, 1.0), a = fabs(r);
    if (a == 0) return copysign(0.0, x);
    if (a == 0.5) return copysign(INFINITY, r);
    return tan(M_PI * r);
}
static float d___sinpif(float x) { return (float)d___sinpi(x); }
static float d___cospif(float x) { return (float)d___cospi(x); }
static float d___tanpif(float x) { return (float)d___tanpi(x); }
DX_FN(__sinpi); DX_FN(__cospi); DX_FN(__tanpi);
DX_FN(__sinpif); DX_FN(__cospif); DX_FN(__tanpif);

/* ---- complex ------------------------------------------------------------- */

#define COMPLEX(fn) DX_PASS(fn); DX_PASS(fn##f); DX_PASS(fn##l)
COMPLEX(cabs); COMPLEX(carg); COMPLEX(cimag); COMPLEX(creal); COMPLEX(conj); COMPLEX(cproj);
COMPLEX(cexp); COMPLEX(clog); COMPLEX(cpow); COMPLEX(csqrt);
COMPLEX(csin); COMPLEX(ccos); COMPLEX(ctan); COMPLEX(casin); COMPLEX(cacos); COMPLEX(catan);
COMPLEX(csinh); COMPLEX(ccosh); COMPLEX(ctanh); COMPLEX(casinh); COMPLEX(cacosh); COMPLEX(catanh);

/* what compilers call for * and / on complex operands */
extern float _Complex __mulsc3(float, float, float, float), __divsc3(float, float, float, float);
extern double _Complex __muldc3(double, double, double, double), __divdc3(double, double, double, double);
extern long double _Complex __mulxc3(long double, long double, long double, long double),
    __divxc3(long double, long double, long double, long double);
DX_PASS(__mulsc3); DX_PASS(__muldc3); DX_PASS(__mulxc3);
DX_PASS(__divsc3); DX_PASS(__divdc3); DX_PASS(__divxc3);

/* ---- the floating-point environment ----------------------------------------- */

/* The exception and rounding constants are the hardware's on both systems. */
DX_PASS(fegetround); DX_PASS(fesetround);
DX_PASS(feclearexcept); DX_PASS(feraiseexcept); DX_PASS(fetestexcept);

struct d_fenv { uint16_t control, status; uint32_t mxcsr; char reserved[8]; };
static const struct d_fenv default_env = {.control = 0x037f, .mxcsr = 0x1f80};
static const struct d_fenv no_denorms_env = {.control = 0x037f, .mxcsr = 0x9fc0};
DX_EXPORT("__FE_DFL_ENV", &default_env);
DX_EXPORT("__FE_DFL_DISABLE_SSE_DENORMS_ENV", &no_denorms_env);

struct x87_env { uint32_t control, status, tags, ip, cs_op, dp, ds; };

static int d_fegetenv(struct d_fenv *env) {
    memset(env, 0, sizeof *env);
    __asm__ volatile("fnstcw %0; fnstsw %1; stmxcsr %2" : "=m"(env->control), "=m"(env->status), "=m"(env->mxcsr));
    return 0;
}
static int d_fesetenv(const struct d_fenv *env) {
    struct x87_env x87;
    __asm__ volatile("fnstenv %0" : "=m"(x87));
    x87.control = (x87.control & 0xffff0000) | env->control;
    x87.status = (x87.status & 0xffff0000) | env->status;
    __asm__ volatile("fldenv %0; ldmxcsr %1" :: "m"(x87), "m"(env->mxcsr));
    return 0;
}
static int d_feholdexcept(struct d_fenv *env) {
    d_fegetenv(env);
    struct d_fenv held = *env;
    held.control |= FE_ALL_EXCEPT;
    held.status &= (uint16_t)~0x80ff;       /* no exception pending, not busy */
    held.mxcsr = (held.mxcsr & ~(uint32_t)FE_ALL_EXCEPT) | (uint32_t)FE_ALL_EXCEPT << 7;
    return d_fesetenv(&held);
}
static int d_feupdateenv(const struct d_fenv *env) {
    int raised = fetestexcept(FE_ALL_EXCEPT);
    d_fesetenv(env);
    return feraiseexcept(raised);
}
DX_FN(fegetenv); DX_FN(fesetenv); DX_FN(feholdexcept); DX_FN(feupdateenv);

static int d_fegetexceptflag(uint16_t *flags, int which) {
    *flags = (uint16_t)fetestexcept(which & FE_ALL_EXCEPT);
    return 0;
}
/* Sets the flags without raising them. */
static int d_fesetexceptflag(const uint16_t *flags, int which) {
    struct d_fenv env;
    d_fegetenv(&env);
    which &= FE_ALL_EXCEPT;
    env.status = (uint16_t)((env.status & ~which) | (*flags & which));
    env.mxcsr = (env.mxcsr & ~(uint32_t)which) | (*flags & which);
    return d_fesetenv(&env);
}
DX_FN(fegetexceptflag); DX_FN(fesetexceptflag);

/* ---- math ------------------------------------------------------------------------ */

static int d___fpclassifyd(double x) {
    switch (fpclassify(x)) {
    case FP_NAN: return 1;
    case FP_INFINITE: return 2;
    case FP_ZERO: return 3;
    case FP_SUBNORMAL: return 5;
    default: return 4;
    }
}
DX_FN(__fpclassifyd);
static int d___fpclassifyf(float x) {
    switch (fpclassify(x)) {
    case FP_NAN: return 1;
    case FP_INFINITE: return 2;
    case FP_ZERO: return 3;
    case FP_SUBNORMAL: return 5;
    default: return 4;
    }
}
DX_FN(__fpclassifyf);
static int d___fpclassify(long double x) {
    switch (fpclassify(x)) {
    case FP_NAN: return 1;
    case FP_INFINITE: return 2;
    case FP_ZERO: return 3;
    case FP_SUBNORMAL: return 5;
    default: return 4;
    }
}
DX_FN(__fpclassify);
static int d___isfinited(double x) { return isfinite(x) != 0; }
DX_FN(__isfinited);
static int d___isfinitef(float x) { return isfinite(x) != 0; }
DX_FN(__isfinitef);
static int d___isfinite(long double x) { return isfinite(x) != 0; }
DX_FN(__isfinite);
static int d___isinfd(double x) { return isinf(x) != 0; }
DX_FN(__isinfd);
static int d___isinff(float x) { return isinf(x) != 0; }
DX_FN(__isinff);
static int d___isinf(long double x) { return isinf(x) != 0; }
DX_FN(__isinf);
static int d___isnand(double x) { return isnan(x) != 0; }
DX_FN(__isnand);
static int d___isnanf(float x) { return isnan(x) != 0; }
DX_FN(__isnanf);
static int d___isnan(long double x) { return isnan(x) != 0; }
DX_FN(__isnan);
static int d___isnormald(double x) { return isnormal(x) != 0; }
DX_FN(__isnormald);
static int d___isnormalf(float x) { return isnormal(x) != 0; }
DX_FN(__isnormalf);
static int d___isnormal(long double x) { return isnormal(x) != 0; }
DX_FN(__isnormal);
static int d___signbitf(float x) { return signbit(x) != 0; }
DX_FN(__signbitf);
static int d___signbitd(double x) { return signbit(x) != 0; }
DX_FN(__signbitd);
static int d___signbitl(long double x) { return signbit(x) != 0; }
DX_FN(__signbitl);
static double d___exp10(double x) { return exp10(x); }
DX_FN(__exp10);
static float d___exp10f(float x) { return exp10f(x); }
DX_FN(__exp10f);
