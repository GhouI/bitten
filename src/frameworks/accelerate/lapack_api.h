/* LAPACK's Fortran entry points for one scalar type: every argument by
 * address, 32-bit integers, and 0 returned, as f2c's subroutines do. An
 * argument out of range gives info = -its position. The functions bring
 * their own memory, so a work array is only written with the size it should
 * have: a query, lwork = -1, gets LAPACK's documented minimum. */

#ifndef BITTEN_LAPACK_API_H
#define BITTEN_LAPACK_API_H
#define CHECK_ARG(position, condition) do { if (!(condition)) { *info = -(position); return 0; } } while (0)
static bool among(char c, const char *letters) { return c && strchr(letters, c); }
#endif
#undef ORTHOGONAL
#undef HERMITIAN
#undef RWORK
#undef TRANS
#if COMPLEX
#define ORTHOGONAL "un"
#define HERMITIAN "he"
#define TRANS "NC"
#define RWORK(...) , ##__VA_ARGS__
#else
#define ORTHOGONAL "or"
#define HERMITIAN "sy"
#define TRANS "NTC"
#define RWORK(...)
#endif
#define FORTRAN(name, fn) ACC_EXPORT("_" LETTER name "_", fn)

static int P(l_getrf)(const int *m, const int *n, T *a, const int *lda, int *ipiv, int *info) {
    CHECK_ARG(1, *m >= 0);
    CHECK_ARG(2, *n >= 0);
    CHECK_ARG(4, *lda >= MAX(1, *m));
    *info = P(getrf)(*m, *n, a, *lda, ipiv);
    return 0;
}
FORTRAN("getrf", P(l_getrf));
static int P(l_getrs)(const char *trans, const int *n, const int *nrhs, const T *a, const int *lda, const int *ipiv, T *b, const int *ldb,
                      int *info) {
    CHECK_ARG(1, among(letter(trans), "NTC"));
    CHECK_ARG(2, *n >= 0);
    CHECK_ARG(3, *nrhs >= 0);
    CHECK_ARG(5, *lda >= MAX(1, *n));
    CHECK_ARG(8, *ldb >= MAX(1, *n));
    P(getrs)(letter(trans), *n, *nrhs, a, *lda, ipiv, b, *ldb);
    *info = 0;
    return 0;
}
FORTRAN("getrs", P(l_getrs));
static int P(l_gesv)(const int *n, const int *nrhs, T *a, const int *lda, int *ipiv, T *b, const int *ldb, int *info) {
    CHECK_ARG(1, *n >= 0);
    CHECK_ARG(2, *nrhs >= 0);
    CHECK_ARG(4, *lda >= MAX(1, *n));
    CHECK_ARG(7, *ldb >= MAX(1, *n));
    *info = P(getrf)(*n, *n, a, *lda, ipiv);
    if (!*info) P(getrs)('N', *n, *nrhs, a, *lda, ipiv, b, *ldb);
    return 0;
}
FORTRAN("gesv", P(l_gesv));
static int P(l_getri)(const int *n, T *a, const int *lda, const int *ipiv, T *work, const int *lwork, int *info) {
    CHECK_ARG(1, *n >= 0);
    CHECK_ARG(3, *lda >= MAX(1, *n));
    CHECK_ARG(6, *lwork == -1 || *lwork >= 1);
    *info = *lwork == -1 ? 0 : P(getri)(*n, a, *lda, ipiv);
    work[0] = MAX(1, *n);
    return 0;
}
FORTRAN("getri", P(l_getri));

static int P(l_potrf)(const char *uplo, const int *n, T *a, const int *lda, int *info) {
    CHECK_ARG(1, among(letter(uplo), "UL"));
    CHECK_ARG(2, *n >= 0);
    CHECK_ARG(4, *lda >= MAX(1, *n));
    *info = P(potrf)(letter(uplo), *n, a, *lda);
    return 0;
}
FORTRAN("potrf", P(l_potrf));
static int P(l_potri)(const char *uplo, const int *n, T *a, const int *lda, int *info) {
    CHECK_ARG(1, among(letter(uplo), "UL"));
    CHECK_ARG(2, *n >= 0);
    CHECK_ARG(4, *lda >= MAX(1, *n));
    *info = P(potri)(letter(uplo), *n, a, *lda);
    return 0;
}
FORTRAN("potri", P(l_potri));
static int P(l_potrs)(const char *uplo, const int *n, const int *nrhs, const T *a, const int *lda, T *b, const int *ldb, int *info) {
    CHECK_ARG(1, among(letter(uplo), "UL"));
    CHECK_ARG(2, *n >= 0);
    CHECK_ARG(3, *nrhs >= 0);
    CHECK_ARG(5, *lda >= MAX(1, *n));
    CHECK_ARG(7, *ldb >= MAX(1, *n));
    P(potrs)(letter(uplo), *n, *nrhs, a, *lda, b, *ldb);
    *info = 0;
    return 0;
}
FORTRAN("potrs", P(l_potrs));
static int P(l_posv)(const char *uplo, const int *n, const int *nrhs, T *a, const int *lda, T *b, const int *ldb, int *info) {
    CHECK_ARG(1, among(letter(uplo), "UL"));
    CHECK_ARG(2, *n >= 0);
    CHECK_ARG(3, *nrhs >= 0);
    CHECK_ARG(5, *lda >= MAX(1, *n));
    CHECK_ARG(7, *ldb >= MAX(1, *n));
    *info = P(potrf)(letter(uplo), *n, a, *lda);
    if (!*info) P(potrs)(letter(uplo), *n, *nrhs, a, *lda, b, *ldb);
    return 0;
}
FORTRAN("posv", P(l_posv));
static int P(l_trtri)(const char *uplo, const char *diag, const int *n, T *a, const int *lda, int *info) {
    CHECK_ARG(1, among(letter(uplo), "UL"));
    CHECK_ARG(2, among(letter(diag), "NU"));
    CHECK_ARG(3, *n >= 0);
    CHECK_ARG(5, *lda >= MAX(1, *n));
    *info = P(trtri)(letter(uplo), letter(diag) == 'U', *n, a, *lda);
    return 0;
}
FORTRAN("trtri", P(l_trtri));
static int P(l_trtrs)(const char *uplo, const char *trans, const char *diag, const int *n, const int *nrhs, const T *a, const int *lda, T *b,
                      const int *ldb, int *info) {
    CHECK_ARG(1, among(letter(uplo), "UL"));
    CHECK_ARG(2, among(letter(trans), "NTC"));
    CHECK_ARG(3, among(letter(diag), "NU"));
    CHECK_ARG(4, *n >= 0);
    CHECK_ARG(5, *nrhs >= 0);
    CHECK_ARG(7, *lda >= MAX(1, *n));
    CHECK_ARG(9, *ldb >= MAX(1, *n));
    *info = 0;
    if (letter(diag) == 'N') for (dim i = 0; i < *n; i++) if (a[i + i * *lda] == 0) { *info = (int)i + 1; return 0; }
    P(trsm)(true, letter(uplo), letter(trans), letter(diag) == 'U', *n, *nrhs, 1, a, *lda, b, *ldb);
    return 0;
}
FORTRAN("trtrs", P(l_trtrs));

/* ---- QR and LQ ---- */

static int P(l_geqrf)(const int *m, const int *n, T *a, const int *lda, T *tau, T *work, const int *lwork, int *info) {
    CHECK_ARG(1, *m >= 0);
    CHECK_ARG(2, *n >= 0);
    CHECK_ARG(4, *lda >= MAX(1, *m));
    CHECK_ARG(7, *lwork == -1 || *lwork >= 1);
    if (*lwork != -1) P(geqrf)(*m, *n, a, *lda, tau);
    work[0] = MAX(1, *n);
    *info = 0;
    return 0;
}
FORTRAN("geqrf", P(l_geqrf));
static int P(l_orgqr)(const int *m, const int *n, const int *k, T *a, const int *lda, const T *tau, T *work, const int *lwork, int *info) {
    CHECK_ARG(1, *m >= 0);
    CHECK_ARG(2, *n >= 0 && *n <= *m);
    CHECK_ARG(3, *k >= 0 && *k <= *n);
    CHECK_ARG(5, *lda >= MAX(1, *m));
    CHECK_ARG(8, *lwork == -1 || *lwork >= 1);
    if (*lwork != -1) P(orgqr)(*m, *n, *k, a, *lda, tau);
    work[0] = MAX(1, *n);
    *info = 0;
    return 0;
}
FORTRAN(ORTHOGONAL "gqr", P(l_orgqr));
static int P(l_ormqr)(const char *side, const char *trans, const int *m, const int *n, const int *k, const T *a, const int *lda, const T *tau,
                      T *c, const int *ldc, T *work, const int *lwork, int *info) {
    bool left = letter(side) == 'L';
    CHECK_ARG(1, among(letter(side), "LR"));
    CHECK_ARG(2, among(letter(trans), TRANS));
    CHECK_ARG(3, *m >= 0);
    CHECK_ARG(4, *n >= 0);
    CHECK_ARG(5, *k >= 0 && *k <= (left ? *m : *n));
    CHECK_ARG(7, *lda >= MAX(1, left ? *m : *n));
    CHECK_ARG(10, *ldc >= MAX(1, *m));
    CHECK_ARG(12, *lwork == -1 || *lwork >= 1);
    if (*lwork != -1) P(ormqr)(left, letter(trans), *m, *n, *k, a, *lda, tau, c, *ldc);
    work[0] = MAX(1, left ? *n : *m);
    *info = 0;
    return 0;
}
FORTRAN(ORTHOGONAL "mqr", P(l_ormqr));
/* A = L Q: the QR of the adjoint, stored as its adjoint. */
static int P(l_gelqf)(const int *m, const int *n, T *a, const int *lda, T *tau, T *work, const int *lwork, int *info) {
    CHECK_ARG(1, *m >= 0);
    CHECK_ARG(2, *n >= 0);
    CHECK_ARG(4, *lda >= MAX(1, *m));
    CHECK_ARG(7, *lwork == -1 || *lwork >= 1);
    if (*lwork != -1) {
        T *b = NEW(T, (dim)*m * *n);
        P(adjoint)(*m, *n, a, *lda, b, *n);
        P(geqrf)(*n, *m, b, *n, tau);
        P(adjoint)(*n, *m, b, *n, a, *lda);
        free(b);
    }
    work[0] = MAX(1, *m);
    *info = 0;
    return 0;
}
FORTRAN("gelqf", P(l_gelqf));
static int P(l_orglq)(const int *m, const int *n, const int *k, T *a, const int *lda, const T *tau, T *work, const int *lwork, int *info) {
    CHECK_ARG(1, *m >= 0);
    CHECK_ARG(2, *n >= *m);
    CHECK_ARG(3, *k >= 0 && *k <= *m);
    CHECK_ARG(5, *lda >= MAX(1, *m));
    CHECK_ARG(8, *lwork == -1 || *lwork >= 1);
    if (*lwork != -1) {
        T *b = NEW(T, (dim)*m * *n);
        P(adjoint)(*m, *n, a, *lda, b, *n);
        P(orgqr)(*n, *m, *k, b, *n, tau);
        P(adjoint)(*n, *m, b, *n, a, *lda);
        free(b);
    }
    work[0] = MAX(1, *m);
    *info = 0;
    return 0;
}
FORTRAN(ORTHOGONAL "glq", P(l_orglq));
static int P(l_gels)(const char *trans, const int *m, const int *n, const int *nrhs, T *a, const int *lda, T *b, const int *ldb, T *work,
                     const int *lwork, int *info) {
    CHECK_ARG(1, among(letter(trans), TRANS));
    CHECK_ARG(2, *m >= 0);
    CHECK_ARG(3, *n >= 0);
    CHECK_ARG(4, *nrhs >= 0);
    CHECK_ARG(6, *lda >= MAX(1, *m));
    CHECK_ARG(8, *ldb >= MAX(1, MAX(*m, *n)));
    CHECK_ARG(10, *lwork == -1 || *lwork >= 1);
    *info = 0;
    if (*lwork != -1) {
        if (MIN(*m, *n) == 0) for (dim j = 0; j < *nrhs; j++) memset(b + j * *ldb, 0, (size_t)MAX(*m, *n) * sizeof(T));
        else *info = P(gels)(letter(trans) == 'N' ? 'N' : 'C', *m, *n, *nrhs, a, *lda, b, *ldb);
    }
    work[0] = MAX(1, MIN(*m, *n) + MAX(MIN(*m, *n), *nrhs));
    return 0;
}
FORTRAN("gels", P(l_gels));

/* ---- singular values ---- */

static int P(l_gesvd)(const char *jobu, const char *jobvt, const int *m, const int *n, T *a, const int *lda, R *s, T *u, const int *ldu, T *vt,
                      const int *ldvt, T *work, const int *lwork RWORK(R *rwork), int *info) {
    char ju = letter(jobu), jv = letter(jobvt);
    int k = MIN(*m, *n), most = MAX(*m, *n);
    CHECK_ARG(1, among(ju, "ASON"));
    CHECK_ARG(2, among(jv, "ASON") && !(ju == 'O' && jv == 'O'));
    CHECK_ARG(3, *m >= 0);
    CHECK_ARG(4, *n >= 0);
    CHECK_ARG(6, *lda >= MAX(1, *m));
    CHECK_ARG(9, *ldu >= 1 && (!among(ju, "AS") || *ldu >= *m));
    CHECK_ARG(11, *ldvt >= 1 && (jv != 'A' || *ldvt >= *n) && (jv != 'S' || *ldvt >= k));
    CHECK_ARG(13, *lwork == -1 || *lwork >= 1);
    *info = *lwork == -1 ? 0 : P(gesvd)(ju, jv, *m, *n, a, *lda, s, u, *ldu, vt, *ldvt);
    work[0] = MAX(1, COMPLEX ? 2 * k + most : MAX(3 * k + most, 5 * k));
    return 0;
}
FORTRAN("gesvd", P(l_gesvd));
static int P(l_gesdd)(const char *jobz, const int *m, const int *n, T *a, const int *lda, R *s, T *u, const int *ldu, T *vt, const int *ldvt,
                      T *work, const int *lwork RWORK(R *rwork), int *iwork, int *info) {
    char job = letter(jobz);
    int k = MIN(*m, *n), most = MAX(*m, *n);
    bool wide = *m < *n;
    CHECK_ARG(1, among(job, "ASON"));
    CHECK_ARG(2, *m >= 0);
    CHECK_ARG(3, *n >= 0);
    CHECK_ARG(5, *lda >= MAX(1, *m));
    CHECK_ARG(8, *ldu >= 1 && (!(among(job, "AS") || (job == 'O' && wide)) || *ldu >= *m));
    CHECK_ARG(10, *ldvt >= 1 && (!(job == 'A' || (job == 'O' && !wide)) || *ldvt >= *n) && (job != 'S' || *ldvt >= k));
    CHECK_ARG(12, *lwork == -1 || *lwork >= 1);
    /* 'O': the side that has A's shape goes there, the other in full. */
    char ju = job != 'O' ? job : wide ? 'A' : 'O', jv = job != 'O' ? job : wide ? 'O' : 'A';
    *info = *lwork == -1 ? 0 : P(gesvd)(ju, jv, *m, *n, a, *lda, s, u, *ldu, vt, *ldvt);
    double kk = k, size;
    if (COMPLEX) size = job == 'N' ? 2 * kk + most : job == 'O' ? 2 * kk * kk + 2 * kk + most : job == 'S' ? kk * kk + 3 * kk : kk * kk + 2 * kk + most;
    else size = job == 'N' ? 3 * kk + MAX(most, 7 * kk) : job == 'O' ? 3 * kk + MAX(most, 5 * kk * kk + 4 * kk)
              : job == 'S' ? 4 * kk * kk + 7 * kk : 4 * kk * kk + 6 * kk + most;
    work[0] = (R)MAX(1, COMPLEX ? MAX(size, 2 * kk + most) : MAX(size, 3 * kk + most));
    return 0;
}
FORTRAN("gesdd", P(l_gesdd));

static int P(least_squares)(const int *m, const int *n, const int *nrhs, T *a, const int *lda, T *b, const int *ldb, R *s, const R *rcond,
                            int *rank, T *work, const int *lwork, R *rwork, int *iwork, int *info) {
    CHECK_ARG(1, *m >= 0);
    CHECK_ARG(2, *n >= 0);
    CHECK_ARG(3, *nrhs >= 0);
    CHECK_ARG(5, *lda >= MAX(1, *m));
    CHECK_ARG(7, *ldb >= MAX(1, MAX(*m, *n)));
    CHECK_ARG(12, *lwork == -1 || *lwork >= 1);
    enum { LEAF = 25 };
    double k = MIN(*m, *n), most = MAX(*m, *n), rhs = *nrhs;
    double levels = MAX(0, (int)log2(MAX(1, k) / (LEAF + 1.0)) + 1);
    *info = *lwork == -1 ? 0 : P(gelsd)(*m, *n, *nrhs, a, *lda, b, *ldb, s, *rcond, rank);
    work[0] = (R)MAX(1, COMPLEX ? 2 * k + MAX(most, k * rhs) : MAX(12 * k + 2 * k * LEAF + 8 * k * levels + k * rhs + (LEAF + 1) * (LEAF + 1), 3 * k + MAX(most, rhs)));
    if (rwork) rwork[0] = (R)(10 * k + 2 * k * LEAF + 8 * k * levels + 3 * LEAF * rhs + MAX((LEAF + 1) * (LEAF + 1), k * (1 + rhs) + 2 * rhs));
    if (iwork) iwork[0] = (int)MAX(1, 3 * k * levels + 11 * k);
    return 0;
}
static int P(l_gelsd)(const int *m, const int *n, const int *nrhs, T *a, const int *lda, T *b, const int *ldb, R *s, const R *rcond, int *rank,
                      T *work, const int *lwork RWORK(R *rwork), int *iwork, int *info) {
#if !COMPLEX
    R *rwork = NULL;
#endif
    return P(least_squares)(m, n, nrhs, a, lda, b, ldb, s, rcond, rank, work, lwork, rwork, iwork, info);
}
FORTRAN("gelsd", P(l_gelsd));
static int P(l_gelss)(const int *m, const int *n, const int *nrhs, T *a, const int *lda, T *b, const int *ldb, R *s, const R *rcond, int *rank,
                      T *work, const int *lwork RWORK(R *rwork), int *info) {
    return P(least_squares)(m, n, nrhs, a, lda, b, ldb, s, rcond, rank, work, lwork, NULL, NULL, info);
}
FORTRAN("gelss", P(l_gelss));

/* ---- eigenvalues ---- */

static int P(l_syev)(const char *jobz, const char *uplo, const int *n, T *a, const int *lda, R *w, T *work, const int *lwork RWORK(R *rwork),
                     int *info) {
    CHECK_ARG(1, among(letter(jobz), "NV"));
    CHECK_ARG(2, among(letter(uplo), "UL"));
    CHECK_ARG(3, *n >= 0);
    CHECK_ARG(5, *lda >= MAX(1, *n));
    CHECK_ARG(8, *lwork == -1 || *lwork >= 1);
    *info = *lwork == -1 ? 0 : P(syev)(letter(jobz) == 'V', letter(uplo), *n, a, *lda, w);
    work[0] = MAX(1, COMPLEX ? 2 * *n - 1 : 3 * *n - 1);
    return 0;
}
FORTRAN(HERMITIAN "ev", P(l_syev));
static int P(l_syevd)(const char *jobz, const char *uplo, const int *n, T *a, const int *lda, R *w, T *work, const int *lwork
                      RWORK(R *rwork, const int *lrwork), int *iwork, const int *liwork, int *info) {
    bool vectors = letter(jobz) == 'V', query = *lwork == -1 || *liwork == -1;
    CHECK_ARG(1, among(letter(jobz), "NV"));
    CHECK_ARG(2, among(letter(uplo), "UL"));
    CHECK_ARG(3, *n >= 0);
    CHECK_ARG(5, *lda >= MAX(1, *n));
    double size = *n, workspace = size <= 1 ? 1 : COMPLEX ? (vectors ? 2 * size + size * size : size + 1) : vectors ? 1 + 6 * size + 2 * size * size : 2 * size + 1;
#if COMPLEX
    query |= *lrwork == -1;
#endif
    CHECK_ARG(8, query || *lwork >= 1);
    *info = query ? 0 : P(syev)(vectors, letter(uplo), *n, a, *lda, w);
    work[0] = (R)workspace;
#if COMPLEX
    rwork[0] = (R)(size <= 1 ? 1 : vectors ? 1 + 5 * size + 2 * size * size : size);
#endif
    iwork[0] = size <= 1 || !vectors ? 1 : 3 + 5 * *n;
    return 0;
}
FORTRAN(HERMITIAN "evd", P(l_syevd));

static int P(l_geev)(const char *jobvl, const char *jobvr, const int *n, T *a, const int *lda,
#if COMPLEX
                     T *w, T *vl, const int *ldvl, T *vr, const int *ldvr, T *work, const int *lwork, R *rwork, int *info) {
    enum { FIRST_VECTOR = 8 };
#else
                     R *wr, R *wi, T *vl, const int *ldvl, T *vr, const int *ldvr, T *work, const int *lwork, int *info) {
    enum { FIRST_VECTOR = 9 };
#endif
    bool left = letter(jobvl) == 'V', right = letter(jobvr) == 'V';
    CHECK_ARG(1, among(letter(jobvl), "NV"));
    CHECK_ARG(2, among(letter(jobvr), "NV"));
    CHECK_ARG(3, *n >= 0);
    CHECK_ARG(5, *lda >= MAX(1, *n));
    CHECK_ARG(FIRST_VECTOR, *ldvl >= 1 && (!left || *ldvl >= *n));
    CHECK_ARG(FIRST_VECTOR + 2, *ldvr >= 1 && (!right || *ldvr >= *n));
    CHECK_ARG(FIRST_VECTOR + 4, *lwork == -1 || *lwork >= 1);
    work[0] = MAX(1, COMPLEX ? 2 * *n : 4 * *n);
    *info = 0;
    if (*lwork == -1) return 0;
#if COMPLEX
    R *wr = NEW(R, 2 * (dim)*n), *wi = wr + *n;
#endif
    *info = P(geev)(*n, a, *lda, wr, wi, left ? vl : NULL, *ldvl, right ? vr : NULL, *ldvr);
#if COMPLEX
    for (dim i = 0; i < *n; i++) { RE(w[i]) = wr[i]; IM(w[i]) = wi[i]; }
    free(wr);
#endif
    return 0;
}
FORTRAN("geev", P(l_geev));
