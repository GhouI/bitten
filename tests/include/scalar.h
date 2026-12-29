/* The scalar type a numerics test is compiled for: KIND is 1 (float), 2
 * (double), 3 (float complex) or 4 (double complex). */
#undef T
#undef R
#undef COMPLEX
#undef CBLAS
#undef FORTRAN
#undef OR
#undef SY
#undef FN
#undef EPS
#undef REAL_PART
#undef CONJ
#undef ARG
#undef PASS
#if KIND == 1
#define T float
#define R float
#define CBLAS(name) cblas_s##name
#define FORTRAN(name) s##name##_
#define FN(name) s_##name
#elif KIND == 2
#define T double
#define R double
#define CBLAS(name) cblas_d##name
#define FORTRAN(name) d##name##_
#define FN(name) d_##name
#elif KIND == 3
#define T float _Complex
#define R float
#define CBLAS(name) cblas_c##name
#define FORTRAN(name) c##name##_
#define FN(name) c_##name
#else
#define T double _Complex
#define R double
#define CBLAS(name) cblas_z##name
#define FORTRAN(name) z##name##_
#define FN(name) z_##name
#endif
#define REAL_PART(x) (((x) + CONJ(x)) / 2)
#define COMPLEX (KIND > 2)
#define EPS (KIND == 1 || KIND == 3 ? 6e-8 : 1.2e-16)
#if KIND > 2
#define CONJ(x) (~(x))
#define ARG const T * /* complex scalars go by address */
#define PASS(x) (&(x))
#define OR(name) FORTRAN(un##name)
#define SY(name) FORTRAN(he##name)
#else
#define CONJ(x) (x)
#define ARG T
#define PASS(x) (x)
#define OR(name) FORTRAN(or##name)
#define SY(name) FORTRAN(sy##name)
#endif
