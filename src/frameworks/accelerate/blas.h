/* The matrix operations behind the CBLAS and Fortran names, in column major
 * order, for scalar.h's type. 'trans' is 'N', 'T' or 'C'; 'uplo' 'U' or 'L'. */
#undef TM
#define TM(op, i, j, a, lda) ((op) == 'N' ? (a)[(i) + (j) * (lda)] : (op) == 'T' ? (a)[(j) + (i) * (lda)] : CONJ((a)[(j) + (i) * (lda)]))

void P(gemm)(char ta, char tb, dim m, dim n, dim k, T alpha, const T *a, dim lda, const T *b, dim ldb, T beta, T *c, dim ldc);
void P(gemv)(char trans, dim m, dim n, T alpha, const T *a, dim lda, const T *x, dim incx, T beta, T *y, dim incy);
void P(trsm)(bool left, char uplo, char trans, bool unit, dim m, dim n, T alpha, const T *a, dim lda, T *b, dim ldb);
void P(trmm)(bool left, char uplo, char trans, bool unit, dim m, dim n, T alpha, const T *a, dim lda, T *b, dim ldb);
/* C = alpha A op(A) + beta C, one triangle; 'herm' for A times its adjoint. */
void P(syrk)(bool herm, char uplo, char trans, dim n, dim k, T alpha, const T *a, dim lda, T beta, T *c, dim ldc);
R P(nrm2)(dim n, const T *x, dim incx);

/* The two loops everything spends its time in, over adjacent elements. */
static inline void P(axpy1)(dim n, T a, const T *restrict x, T *restrict y) {
    for (dim i = 0; i < n; i++) y[i] += a * x[i];
}
/* The sum of conj(x) y. */
static inline T P(dotc1)(dim n, const T *x, const T *y) {
#if COMPLEX
    const R *p = (const R *)x, *q = (const R *)y;
    R re = 0, im = 0;
    for (dim i = 0; i < n; i++) {
        re += p[2 * i] * q[2 * i] + p[2 * i + 1] * q[2 * i + 1];
        im += p[2 * i] * q[2 * i + 1] - p[2 * i + 1] * q[2 * i];
    }
    T s;
    RE(s) = re;
    IM(s) = im;
    return s;
#else
    T s = 0;
    for (dim i = 0; i < n; i++) s += x[i] * y[i];
    return s;
#endif
}
/* A Hermitian result has a real diagonal, whatever rounding left. */
static inline void P(real_diagonal)(dim n, T *c, dim ldc) {
#if COMPLEX
    for (dim j = 0; j < n; j++) IM(c[j + j * ldc]) = 0;
#endif
}
