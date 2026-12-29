/* The scalar type the BLAS and LAPACK templates are compiled for: include
 * with KIND set to 1 (float), 2 (double), 3 (float complex) or 4 (double
 * complex), once per type, each time followed by the template. */
#undef T
#undef R
#undef COMPLEX
#undef P
#undef LETTER
#undef REAL_LETTER
#undef EPS
#undef TINY
#undef BY_VALUE
#undef VALUE

#if KIND == 1
#define T float
#define R float
#define COMPLEX 0
#define P(name) acc_s_##name
#define LETTER "s"
#define REAL_LETTER "s"
#elif KIND == 2
#define T double
#define R double
#define COMPLEX 0
#define P(name) acc_d_##name
#define LETTER "d"
#define REAL_LETTER "d"
#elif KIND == 3
#define T float _Complex
#define R float
#define COMPLEX 1
#define P(name) acc_c_##name
#define LETTER "c"
#define REAL_LETTER "s"
#else
#define T double _Complex
#define R double
#define COMPLEX 1
#define P(name) acc_z_##name
#define LETTER "z"
#define REAL_LETTER "d"
#endif

/* EPS is LAPACK's: half the distance from 1 to the next number. */
#if KIND == 1 || KIND == 3
#define EPS (FLT_EPSILON / 2)
#define TINY FLT_MIN
#else
#define EPS (DBL_EPSILON / 2)
#define TINY DBL_MIN
#endif

/* CBLAS takes real scalars by value and complex ones by address. */
#if COMPLEX
#define BY_VALUE const T *
#define VALUE(x) (*(x))
#else
#define BY_VALUE T
#define VALUE(x) (x)
#endif

#ifndef BITTEN_ACCELERATE_SCALAR_H
#define BITTEN_ACCELERATE_SCALAR_H
#include <complex.h>
#include <float.h>
#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <tgmath.h>
#undef I

#define RE(x) (__real__(x))
#define IM(x) (__imag__(x))
#define MIN(a, b) ((a) < (b) ? (a) : (b))
#define MAX(a, b) ((a) > (b) ? (a) : (b))
typedef ptrdiff_t dim;

/* On the functions with the heavy loops: compiled twice, and the processor
 * picks at start-up. */
#define FOR_THIS_PROCESSOR __attribute__((target_clones("arch=x86-64-v3", "default")))

/* Fortran's letters come in either case. */
static inline char letter(const char *c) { return (char)(*c & ~0x20); }

/* Both interfaces, the first and the one of macOS 13.3 (its
 * names end in $NEWLAPACK), take the same arguments with 32-bit integers. */
#define ACC_EXPORT(sym, fn) DX_EXPORT(sym, fn); DX_EXPORT(sym "$NEWLAPACK", fn)
#endif

#undef CONJ
#undef ABS1
#undef ABS2
#undef MODULUS
#if COMPLEX
#define CONJ(x) (~(x))
#define ABS1(x) (fabs(RE(x)) + fabs(IM(x)))
#define ABS2(x) (RE(x) * RE(x) + IM(x) * IM(x))
#define MODULUS(x) hypot(RE(x), IM(x))
#else
#define CONJ(x) (x)
#define ABS1(x) fabs(x)
#define ABS2(x) ((x) * (x))
#define MODULUS(x) fabs(x)
#endif
