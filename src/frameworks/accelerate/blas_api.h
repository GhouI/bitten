/* BLAS's entry points for one scalar type. A row major matrix is the
 * transpose of the column major one in the same memory, so CBLAS turns each
 * call into one on that. */

#ifndef BITTEN_BLAS_API_H
#define BITTEN_BLAS_API_H
/* The first element in the order of the operation: at the far end of the
 * memory for a negative increment. */
#define FIRST(x, n, inc) ((x) + ((inc) < 0 ? (dim)(1 - (n)) * (inc) : 0))
static inline char op_of(int trans) { return trans == NoTrans ? 'N' : trans == Trans ? 'T' : 'C'; }
static inline char flip(char uplo) { return uplo == 'U' ? 'L' : 'U'; }
static inline char uplo_of(int order, int uplo) { return (uplo == Upper) == (order == ColMajor) ? 'U' : 'L'; }
#endif

#define NAMES(name, cblas, fortran) \
    ACC_EXPORT("_cblas_" LETTER name, cblas); \
    ACC_EXPORT("_" LETTER name "_", fortran)

/* ---- vectors ---- */

static void P(axpy)(dim n, T alpha, const T *x, dim incx, T *y, dim incy) {
    if (n <= 0 || alpha == 0) return;
    if (incx == 1 && incy == 1) { P(axpy1)(n, alpha, x, y); return; }
    x = FIRST(x, n, incx);
    y = FIRST(y, n, incy);
    for (dim i = 0; i < n; i++) y[i * incy] += alpha * x[i * incx];
}
static void P(cblas_axpy)(int n, BY_VALUE alpha, const T *x, int incx, T *y, int incy) { P(axpy)(n, VALUE(alpha), x, incx, y, incy); }
static int P(f_axpy)(const int *n, const T *alpha, const T *x, const int *incx, T *y, const int *incy) {
    P(axpy)(*n, *alpha, x, *incx, y, *incy);
    return 0;
}
NAMES("axpy", P(cblas_axpy), P(f_axpy));
/* y = alpha x + beta y, which CBLAS lacks and Accelerate adds. */
static void P(catlas_axpby)(int n, BY_VALUE alpha, const T *x, int incx, BY_VALUE beta, T *y, int incy) {
    x = FIRST(x, n, incx);
    y = FIRST(y, n, incy);
    for (dim i = 0; i < n; i++) y[i * incy] = VALUE(alpha) * x[i * incx] + (VALUE(beta) == 0 ? 0 : VALUE(beta) * y[i * incy]);
}
ACC_EXPORT("_catlas_" LETTER "axpby", P(catlas_axpby));
static void P(catlas_set)(int n, BY_VALUE alpha, T *x, int incx) {
    x = FIRST(x, n, incx);
    for (dim i = 0; i < n; i++) x[i * incx] = VALUE(alpha);
}
ACC_EXPORT("_catlas_" LETTER "set", P(catlas_set));

static void P(cblas_copy)(int n, const T *x, int incx, T *y, int incy) {
    x = FIRST(x, n, incx);
    y = FIRST(y, n, incy);
    for (dim i = 0; i < n; i++) y[i * incy] = x[i * incx];
}
static int P(f_copy)(const int *n, const T *x, const int *incx, T *y, const int *incy) {
    P(cblas_copy)(*n, x, *incx, y, *incy);
    return 0;
}
NAMES("copy", P(cblas_copy), P(f_copy));

static void P(cblas_swap)(int n, T *x, int incx, T *y, int incy) {
    x = FIRST(x, n, incx);
    y = FIRST(y, n, incy);
    for (dim i = 0; i < n; i++) {
        T v = x[i * incx];
        x[i * incx] = y[i * incy];
        y[i * incy] = v;
    }
}
static int P(f_swap)(const int *n, T *x, const int *incx, T *y, const int *incy) {
    P(cblas_swap)(*n, x, *incx, y, *incy);
    return 0;
}
NAMES("swap", P(cblas_swap), P(f_swap));

static void P(cblas_scal)(int n, BY_VALUE alpha, T *x, int incx) {
    if (incx > 0) for (dim i = 0; i < n; i++) x[i * incx] *= VALUE(alpha);
}
static int P(f_scal)(const int *n, const T *alpha, T *x, const int *incx) {
    if (*incx > 0) for (dim i = 0; i < *n; i++) x[i * *incx] *= *alpha;
    return 0;
}
NAMES("scal", P(cblas_scal), P(f_scal));

static R P(cblas_nrm2)(int n, const T *x, int incx) { return incx > 0 ? P(nrm2)(n, x, incx) : 0; }
static R P(cblas_asum)(int n, const T *x, int incx) {
    R s = 0;
    if (incx > 0) for (dim i = 0; i < n; i++) s += ABS1(x[i * incx]);
    return s;
}
static int P(cblas_iamax)(int n, const T *x, int incx) {
    int at = 0;
    if (incx > 0) for (dim i = 1; i < n; i++) if (ABS1(x[i * incx]) > ABS1(x[at * (dim)incx])) at = (int)i;
    return at;
}
static int P(f_iamax)(const int *n, const T *x, const int *incx) { return *n < 1 || *incx < 1 ? 0 : P(cblas_iamax)(*n, x, *incx) + 1; }
ACC_EXPORT("_cblas_i" LETTER "amax", P(cblas_iamax));
ACC_EXPORT("_i" LETTER "amax_", P(f_iamax));

static T P(dot)(bool conj, dim n, const T *x, dim incx, const T *y, dim incy) {
    T s = 0;
    if (n <= 0) return s;
    if (conj && incx == 1 && incy == 1) return P(dotc1)(n, x, y);
    x = FIRST(x, n, incx);
    y = FIRST(y, n, incy);
    for (dim i = 0; i < n; i++) s += (conj ? CONJ(x[i * incx]) : x[i * incx]) * y[i * incy];
    return s;
}
#if COMPLEX
ACC_EXPORT("_cblas_" REAL_LETTER LETTER "nrm2", P(cblas_nrm2));
ACC_EXPORT("_cblas_" REAL_LETTER LETTER "asum", P(cblas_asum));
static void P(cblas_dotu_sub)(int n, const T *x, int incx, const T *y, int incy, T *out) { *out = P(dot)(false, n, x, incx, y, incy); }
static void P(cblas_dotc_sub)(int n, const T *x, int incx, const T *y, int incy, T *out) { *out = P(dot)(true, n, x, incx, y, incy); }
ACC_EXPORT("_cblas_" LETTER "dotu_sub", P(cblas_dotu_sub));
ACC_EXPORT("_cblas_" LETTER "dotc_sub", P(cblas_dotc_sub));
static void P(cblas_rscal)(int n, R alpha, T *x, int incx) {
    if (incx > 0) for (dim i = 0; i < n; i++) x[i * incx] *= alpha;
}
static int P(f_rscal)(const int *n, const R *alpha, T *x, const int *incx) {
    P(cblas_rscal)(*n, *alpha, x, *incx);
    return 0;
}
ACC_EXPORT("_cblas_" LETTER REAL_LETTER "scal", P(cblas_rscal));
ACC_EXPORT("_" LETTER REAL_LETTER "scal_", P(f_rscal));
#define ROT_NAME LETTER REAL_LETTER "rot"
#else
ACC_EXPORT("_cblas_" LETTER "nrm2", P(cblas_nrm2));
ACC_EXPORT("_cblas_" LETTER "asum", P(cblas_asum));
static T P(cblas_dot)(int n, const T *x, int incx, const T *y, int incy) { return P(dot)(true, n, x, incx, y, incy); }
ACC_EXPORT("_cblas_" LETTER "dot", P(cblas_dot));
#define ROT_NAME LETTER "rot"
#endif

/* A plane rotation of the points (x, y). */
static void P(cblas_rot)(int n, T *x, int incx, T *y, int incy, R c, R s) {
    x = FIRST(x, n, incx);
    y = FIRST(y, n, incy);
    for (dim i = 0; i < n; i++) {
        T a = x[i * incx], b = y[i * incy];
        x[i * incx] = c * a + s * b;
        y[i * incy] = c * b - s * a;
    }
}
static int P(f_rot)(const int *n, T *x, const int *incx, T *y, const int *incy, const R *c, const R *s) {
    P(cblas_rot)(*n, x, *incx, y, *incy, *c, *s);
    return 0;
}
ACC_EXPORT("_cblas_" ROT_NAME, P(cblas_rot));
ACC_EXPORT("_" ROT_NAME "_", P(f_rot));
#undef ROT_NAME
#if !COMPLEX
/* The rotation that turns (a, b) into (r, 0); z holds c and s in one number. */
static void P(cblas_rotg)(T *a, T *b, T *c, T *s) {
    T most = fabs(*a) > fabs(*b) ? *a : *b, r = copysign(hypot(*a, *b), most), z;
    if (r == 0) { *c = 1; *s = 0; *a = *b = 0; return; }
    *c = *a / r;
    *s = *b / r;
    z = fabs(*a) > fabs(*b) ? *s : *c != 0 ? 1 / *c : 1;
    *a = r;
    *b = z;
}
ACC_EXPORT("_cblas_" LETTER "rotg", P(cblas_rotg));
ACC_EXPORT("_" LETTER "rotg_", P(cblas_rotg));
#endif

/* ---- a matrix and vectors ---- */

/* The vector with adjacent elements and, on request, conjugated. */
static T *P(packed)(dim n, const T *x, dim incx, bool conj) {
    T *v = malloc((size_t)MAX(n, 1) * sizeof(T));
    if (!v) abort();
    x = FIRST(x, n, incx);
    for (dim i = 0; i < n; i++) v[i] = conj ? CONJ(x[i * incx]) : x[i * incx];
    return v;
}
static void P(unpacked)(dim n, T *v, T *x, dim incx, bool conj) {
    x = FIRST(x, n, incx);
    for (dim i = 0; i < n; i++) x[i * incx] = conj ? CONJ(v[i]) : v[i];
    free(v);
}

/* 'R' is the matrix conjugated but not transposed. */
static void P(any_gemv)(char trans, dim m, dim n, T alpha, const T *a, dim lda, const T *x, dim incx, T beta, T *y, dim incy) {
    if (m <= 0 || n <= 0) return;
    dim lenx = trans == 'N' || trans == 'R' ? n : m, leny = m + n - lenx;
    if (trans != 'R') {
        P(gemv)(trans, m, n, alpha, a, lda, FIRST(x, lenx, incx), incx, beta, FIRST(y, leny, incy), incy);
        return;
    }
    T *px = P(packed)(lenx, x, incx, true), *py = P(packed)(leny, y, incy, true);
    P(gemv)('N', m, n, CONJ(alpha), a, lda, px, 1, CONJ(beta), py, 1);
    free(px);
    P(unpacked)(leny, py, y, incy, true);
}
static void P(cblas_gemv)(int order, int trans, int m, int n, BY_VALUE alpha, const T *a, int lda, const T *x, int incx, BY_VALUE beta,
                          T *y, int incy) {
    if (order == ColMajor) P(any_gemv)(op_of(trans), m, n, VALUE(alpha), a, lda, x, incx, VALUE(beta), y, incy);
    else P(any_gemv)(trans == NoTrans ? 'T' : trans == Trans ? 'N' : 'R', n, m, VALUE(alpha), a, lda, x, incx, VALUE(beta), y, incy);
}
static int P(f_gemv)(const char *trans, const int *m, const int *n, const T *alpha, const T *a, const int *lda, const T *x, const int *incx,
                     const T *beta, T *y, const int *incy) {
    P(any_gemv)(letter(trans), *m, *n, *alpha, a, *lda, x, *incx, *beta, y, *incy);
    return 0;
}
NAMES("gemv", P(cblas_gemv), P(f_gemv));

/* A += alpha x y', either vector conjugated first. */
static void P(ger)(dim m, dim n, T alpha, const T *x, dim incx, bool conjx, const T *y, dim incy, bool conjy, T *a, dim lda) {
    if (m <= 0 || n <= 0 || alpha == 0) return;
    T *px = P(packed)(m, x, incx, conjx);
    y = FIRST(y, n, incy);
    for (dim j = 0; j < n; j++) P(axpy1)(m, alpha * (conjy ? CONJ(y[j * incy]) : y[j * incy]), px, a + j * lda);
    free(px);
}
#define GER(name, conj) \
    static void P(cblas_##name)(int order, int m, int n, BY_VALUE alpha, const T *x, int incx, const T *y, int incy, T *a, int lda) { \
        if (order == ColMajor) P(ger)(m, n, VALUE(alpha), x, incx, false, y, incy, conj, a, lda); \
        else P(ger)(n, m, VALUE(alpha), y, incy, conj, x, incx, false, a, lda); \
    } \
    static int P(f_##name)(const int *m, const int *n, const T *alpha, const T *x, const int *incx, const T *y, const int *incy, T *a, \
                           const int *lda) { \
        P(ger)(*m, *n, *alpha, x, *incx, false, y, *incy, conj, a, *lda); \
        return 0; \
    } \
    NAMES(#name, P(cblas_##name), P(f_##name))
#if COMPLEX
GER(geru, false);
GER(gerc, true);
#else
GER(ger, false);
#endif
#undef GER

/* y = alpha A x + beta y with one triangle of A given; conjugated for a
 * Hermitian matrix in row major order. */
static void P(any_symv)(bool herm, bool conj, char uplo, dim n, T alpha, const T *a, dim lda, const T *x, dim incx, T beta, T *y, dim incy) {
    if (n <= 0) return;
    T *px = P(packed)(n, x, incx, conj), *py = P(packed)(n, y, incy, conj);
    P(symm)(herm, true, uplo, n, 1, conj ? CONJ(alpha) : alpha, a, lda, px, n, conj ? CONJ(beta) : beta, py, n);
    free(px);
    P(unpacked)(n, py, y, incy, conj);
}
/* One triangle of A += alpha x x' or, with y, alpha x y' + alpha y x'. */
static void P(any_syr2)(bool herm, bool conj, char uplo, dim n, T alpha, const T *x, dim incx, const T *y, dim incy, T *a, dim lda) {
    if (n <= 0 || alpha == 0) return;
    T *px = P(packed)(n, x, incx, conj), *py = y ? P(packed)(n, y, incy, conj) : NULL;
    for (dim j = 0; j < n; j++) {
        dim from = uplo == 'U' ? 0 : j, count = uplo == 'U' ? j + 1 : n - j;
        T *to = a + from + j * lda, by = herm ? CONJ((y ? py : px)[j]) : (y ? py : px)[j];
        P(axpy1)(count, alpha * by, px + from, to);
        if (y) P(axpy1)(count, herm ? CONJ(alpha) * CONJ(px[j]) : alpha * px[j], py + from, to);
#if COMPLEX
        if (herm) IM(a[j + j * lda]) = 0;
#endif
    }
    free(px);
    free(py);
}
#define SYMMETRIC(prefix, herm, SCALAR, value) \
    static void P(cblas_##prefix##mv)(int order, int uplo, int n, BY_VALUE alpha, const T *a, int lda, const T *x, int incx, \
                                      BY_VALUE beta, T *y, int incy) { \
        P(any_symv)(herm, herm && order == RowMajor, uplo_of(order, uplo), n, VALUE(alpha), a, lda, x, incx, VALUE(beta), y, incy); \
    } \
    static int P(f_##prefix##mv)(const char *uplo, const int *n, const T *alpha, const T *a, const int *lda, const T *x, const int *incx, \
                                 const T *beta, T *y, const int *incy) { \
        P(any_symv)(herm, false, letter(uplo), *n, *alpha, a, *lda, x, *incx, *beta, y, *incy); \
        return 0; \
    } \
    NAMES(#prefix "mv", P(cblas_##prefix##mv), P(f_##prefix##mv)); \
    static void P(cblas_##prefix##r)(int order, int uplo, int n, SCALAR alpha, const T *x, int incx, T *a, int lda) { \
        P(any_syr2)(herm, herm && order == RowMajor, uplo_of(order, uplo), n, value, x, incx, NULL, 0, a, lda); \
    } \
    static int P(f_##prefix##r)(const char *uplo, const int *n, const SCALAR *alpha, const T *x, const int *incx, T *a, const int *lda) { \
        P(any_syr2)(herm, false, letter(uplo), *n, *alpha, x, *incx, NULL, 0, a, *lda); \
        return 0; \
    } \
    NAMES(#prefix "r", P(cblas_##prefix##r), P(f_##prefix##r)); \
    static void P(cblas_##prefix##r2)(int order, int uplo, int n, BY_VALUE alpha, const T *x, int incx, const T *y, int incy, T *a, \
                                      int lda) { \
        if (herm && order == RowMajor) P(any_syr2)(true, true, uplo_of(order, uplo), n, VALUE(alpha), y, incy, x, incx, a, lda); \
        else P(any_syr2)(herm, false, uplo_of(order, uplo), n, VALUE(alpha), x, incx, y, incy, a, lda); \
    } \
    static int P(f_##prefix##r2)(const char *uplo, const int *n, const T *alpha, const T *x, const int *incx, const T *y, \
                                 const int *incy, T *a, const int *lda) { \
        P(any_syr2)(herm, false, letter(uplo), *n, *alpha, x, *incx, y, *incy, a, *lda); \
        return 0; \
    } \
    NAMES(#prefix "r2", P(cblas_##prefix##r2), P(f_##prefix##r2))
#if COMPLEX
SYMMETRIC(he, true, R, alpha);
#else
SYMMETRIC(sy, false, T, alpha);
#endif
#undef SYMMETRIC

/* x = op(A) x and the solution of op(A) x = b, for a triangular A. */
typedef void (*P(triangular))(bool, char, char, bool, dim, dim, T, const T *, dim, T *, dim);
static void P(any_trv)(P(triangular) f, char uplo, char trans, bool unit, dim n, const T *a, dim lda, T *x, dim incx) {
    if (n <= 0) return;
    T *px = P(packed)(n, x, incx, trans == 'R');
    f(true, uplo, trans == 'R' ? 'N' : trans, unit, n, 1, 1, a, lda, px, n);
    P(unpacked)(n, px, x, incx, trans == 'R');
}
#define TRIANGULAR(kind) \
    static void P(cblas_##kind##v)(int order, int uplo, int trans, int diag, int n, const T *a, int lda, T *x, int incx) { \
        char op = order == ColMajor ? op_of(trans) : trans == NoTrans ? 'T' : trans == Trans ? 'N' : 'R'; \
        P(any_trv)(P(kind##m), uplo_of(order, uplo), op, diag == Unit, n, a, lda, x, incx); \
    } \
    static int P(f_##kind##v)(const char *uplo, const char *trans, const char *diag, const int *n, const T *a, const int *lda, T *x, \
                              const int *incx) { \
        P(any_trv)(P(kind##m), letter(uplo), letter(trans), letter(diag) == 'U', *n, a, *lda, x, *incx); \
        return 0; \
    } \
    NAMES(#kind "v", P(cblas_##kind##v), P(f_##kind##v)); \
    static void P(cblas_##kind##m)(int order, int side, int uplo, int trans, int diag, int m, int n, BY_VALUE alpha, const T *a, int lda, \
                                   T *b, int ldb) { \
        bool col = order == ColMajor; \
        P(kind##m)((side == Left) == col, uplo_of(order, uplo), op_of(trans), diag == Unit, col ? m : n, col ? n : m, VALUE(alpha), a, lda, \
                   b, ldb); \
    } \
    static int P(f_##kind##m)(const char *side, const char *uplo, const char *trans, const char *diag, const int *m, const int *n, \
                              const T *alpha, const T *a, const int *lda, T *b, const int *ldb) { \
        P(kind##m)(letter(side) == 'L', letter(uplo), letter(trans), letter(diag) == 'U', *m, *n, *alpha, a, *lda, b, *ldb); \
        return 0; \
    } \
    NAMES(#kind "m", P(cblas_##kind##m), P(f_##kind##m))
TRIANGULAR(trs);
TRIANGULAR(trm);
#undef TRIANGULAR

/* ---- matrices ---- */

static void P(cblas_gemm)(int order, int ta, int tb, int m, int n, int k, BY_VALUE alpha, const T *a, int lda, const T *b, int ldb,
                          BY_VALUE beta, T *c, int ldc) {
    if (order == ColMajor) P(gemm)(op_of(ta), op_of(tb), m, n, k, VALUE(alpha), a, lda, b, ldb, VALUE(beta), c, ldc);
    else P(gemm)(op_of(tb), op_of(ta), n, m, k, VALUE(alpha), b, ldb, a, lda, VALUE(beta), c, ldc);
}
static int P(f_gemm)(const char *ta, const char *tb, const int *m, const int *n, const int *k, const T *alpha, const T *a, const int *lda,
                     const T *b, const int *ldb, const T *beta, T *c, const int *ldc) {
    P(gemm)(letter(ta), letter(tb), *m, *n, *k, *alpha, a, *lda, b, *ldb, *beta, c, *ldc);
    return 0;
}
NAMES("gemm", P(cblas_gemm), P(f_gemm));

#define SYMMETRIC_PRODUCTS(prefix, herm, SCALAR, SCALAR2, ALPHA, BETA) \
    static void P(cblas_##prefix##mm)(int order, int side, int uplo, int m, int n, BY_VALUE alpha, const T *a, int lda, const T *b, \
                                      int ldb, BY_VALUE beta, T *c, int ldc) { \
        bool col = order == ColMajor; \
        P(symm)(herm, (side == Left) == col, uplo_of(order, uplo), col ? m : n, col ? n : m, VALUE(alpha), a, lda, b, ldb, VALUE(beta), \
                c, ldc); \
    } \
    static int P(f_##prefix##mm)(const char *side, const char *uplo, const int *m, const int *n, const T *alpha, const T *a, \
                                 const int *lda, const T *b, const int *ldb, const T *beta, T *c, const int *ldc) { \
        P(symm)(herm, letter(side) == 'L', letter(uplo), *m, *n, *alpha, a, *lda, b, *ldb, *beta, c, *ldc); \
        return 0; \
    } \
    NAMES(#prefix "mm", P(cblas_##prefix##mm), P(f_##prefix##mm)); \
    static void P(cblas_##prefix##rk)(int order, int uplo, int trans, int n, int k, SCALAR alpha, const T *a, int lda, SCALAR beta, T *c, \
                                      int ldc) { \
        P(syrk)(herm, uplo_of(order, uplo), (trans == NoTrans) == (order == ColMajor) ? 'N' : 'T', n, k, ALPHA, a, lda, BETA, c, ldc); \
    } \
    static int P(f_##prefix##rk)(const char *uplo, const char *trans, const int *n, const int *k, const SCALAR2 *alpha, const T *a, \
                                 const int *lda, const SCALAR2 *beta, T *c, const int *ldc) { \
        P(syrk)(herm, letter(uplo), letter(trans), *n, *k, *alpha, a, *lda, *beta, c, *ldc); \
        return 0; \
    } \
    NAMES(#prefix "rk", P(cblas_##prefix##rk), P(f_##prefix##rk)); \
    static void P(cblas_##prefix##r2k)(int order, int uplo, int trans, int n, int k, BY_VALUE alpha, const T *a, int lda, const T *b, \
                                       int ldb, SCALAR beta, T *c, int ldc) { \
        T by = herm && order == RowMajor ? CONJ(VALUE(alpha)) : VALUE(alpha); \
        P(syr2k)(herm, uplo_of(order, uplo), (trans == NoTrans) == (order == ColMajor) ? 'N' : 'T', n, k, by, a, lda, b, ldb, BETA, c, ldc); \
    } \
    static int P(f_##prefix##r2k)(const char *uplo, const char *trans, const int *n, const int *k, const T *alpha, const T *a, \
                                  const int *lda, const T *b, const int *ldb, const SCALAR2 *beta, T *c, const int *ldc) { \
        P(syr2k)(herm, letter(uplo), letter(trans), *n, *k, *alpha, a, *lda, b, *ldb, *beta, c, *ldc); \
        return 0; \
    } \
    NAMES(#prefix "r2k", P(cblas_##prefix##r2k), P(f_##prefix##r2k))
SYMMETRIC_PRODUCTS(sy, false, BY_VALUE, T, VALUE(alpha), VALUE(beta));
#if COMPLEX
SYMMETRIC_PRODUCTS(he, true, R, R, alpha, beta);
#endif
#undef SYMMETRIC_PRODUCTS
