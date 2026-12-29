/* LAPACK's factorisations for one scalar type, column major: LU with
 * partial pivoting, Cholesky, and Householder QR with the reflectors
 * H = I - tau v v' stored as LAPACK stores them. LU and Cholesky split the
 * matrix in halves; QR goes by panels of BLOCK_QR columns. The functions
 * return LAPACK's info. */

#ifndef BITTEN_LAPACK_FACTOR_H
#define BITTEN_LAPACK_FACTOR_H
enum { BLOCK_QR = 32, SMALL_LU = 8 };
static void *room(size_t count, size_t size) {
    void *p = calloc(count ? count : 1, size);
    if (!p) dx_fatal("LAPACK: out of memory");
    return p;
}
#endif
#define NEW(type, count) ((type *)room((size_t)(count), sizeof(type)))

static void P(lacpy)(dim m, dim n, const T *a, dim lda, T *b, dim ldb) {
    for (dim j = 0; j < n; j++) memcpy(b + j * ldb, a + j * lda, (size_t)MAX(m, 0) * sizeof(T));
}
/* B, n by m, becomes the adjoint of A, m by n. */
static void P(adjoint)(dim m, dim n, const T *a, dim lda, T *b, dim ldb) {
    for (dim j = 0; j < n; j++)
        for (dim i = 0; i < m; i++) b[j + i * ldb] = CONJ(a[i + j * lda]);
}
static void P(identity)(dim m, dim n, T *a, dim lda) {
    for (dim j = 0; j < n; j++) {
        memset(a + j * lda, 0, (size_t)m * sizeof(T));
        if (j < m) a[j + j * lda] = 1;
    }
}

/* ---- LU ---- */

/* The row exchanges first to last - 1, or the same undone. */
static void P(laswp)(dim n, T *a, dim lda, dim first, dim last, const int *ipiv, bool undo) {
    for (dim j = 0; j < n; j++) {
        T *x = a + j * lda;
        for (dim s = 0; s < last - first; s++) {
            dim i = undo ? last - 1 - s : first + s, p = ipiv[i] - 1;
            T v = x[i];
            x[i] = x[p];
            x[p] = v;
        }
    }
}
static int P(getrf)(dim m, dim n, T *a, dim lda, int *ipiv) {
    dim k = MIN(m, n);
    int info = 0;
    if (k <= 0) return 0;
    if (n > k) { /* wide: the square part, then the rest of U */
        info = P(getrf)(m, k, a, lda, ipiv);
        P(laswp)(n - k, a + k * lda, lda, 0, k, ipiv, false);
        P(trsm)(true, 'L', 'N', true, k, n - k, 1, a, lda, a + k * lda, lda);
        return info;
    }
    if (n <= SMALL_LU) {
        for (dim j = 0; j < n; j++) {
            T *x = a + j * lda;
            dim p = j;
            for (dim i = j + 1; i < m; i++) if (ABS1(x[i]) > ABS1(x[p])) p = i;
            ipiv[j] = (int)p + 1;
            if (x[p] == 0) { if (!info) info = (int)j + 1; continue; }
            if (p != j) for (dim c = 0; c < n; c++) {
                T v = a[j + c * lda];
                a[j + c * lda] = a[p + c * lda];
                a[p + c * lda] = v;
            }
            T d = x[j];
            for (dim i = j + 1; i < m; i++) x[i] /= d;
            for (dim c = j + 1; c < n; c++) P(axpy1)(m - j - 1, -a[j + c * lda], x + j + 1, a + j + 1 + c * lda);
        }
        return info;
    }
    dim h = n / 2;
    T *right = a + h * lda, *corner = right + h;
    info = P(getrf)(m, h, a, lda, ipiv);
    P(laswp)(n - h, right, lda, 0, h, ipiv, false);
    P(trsm)(true, 'L', 'N', true, h, n - h, 1, a, lda, right, lda);
    P(gemm)('N', 'N', m - h, n - h, h, -1, a + h, lda, right, lda, 1, corner, lda);
    int second = P(getrf)(m - h, n - h, corner, lda, ipiv + h);
    if (!info && second) info = second + (int)h;
    for (dim i = h; i < n; i++) ipiv[i] += (int)h;
    P(laswp)(h, a, lda, h, n, ipiv, false);
    return info;
}
static void P(getrs)(char trans, dim n, dim nrhs, const T *a, dim lda, const int *ipiv, T *b, dim ldb) {
    if (trans == 'N') {
        P(laswp)(nrhs, b, ldb, 0, n, ipiv, false);
        P(trsm)(true, 'L', 'N', true, n, nrhs, 1, a, lda, b, ldb);
        P(trsm)(true, 'U', 'N', false, n, nrhs, 1, a, lda, b, ldb);
    } else {
        P(trsm)(true, 'U', trans, false, n, nrhs, 1, a, lda, b, ldb);
        P(trsm)(true, 'L', trans, true, n, nrhs, 1, a, lda, b, ldb);
        P(laswp)(nrhs, b, ldb, 0, n, ipiv, true);
    }
}
static int P(getri)(dim n, T *a, dim lda, const int *ipiv) {
    for (dim i = 0; i < n; i++) if (a[i + i * lda] == 0) return (int)i + 1;
    T *lu = NEW(T, n * n);
    P(lacpy)(n, n, a, lda, lu, n);
    P(identity)(n, n, a, lda);
    P(getrs)('N', n, n, lu, n, ipiv, a, lda);
    free(lu);
    return 0;
}

/* ---- triangles and Cholesky ---- */

static void P(copy_triangle)(char uplo, dim n, const T *a, dim lda, T *b, dim ldb, bool unit) {
    for (dim j = 0; j < n; j++)
        for (dim i = uplo == 'U' ? 0 : j; i < (uplo == 'U' ? j + 1 : n); i++) if (!unit || i != j) b[i + j * ldb] = a[i + j * lda];
}
static int P(trtri)(char uplo, bool unit, dim n, T *a, dim lda) {
    if (!unit) for (dim i = 0; i < n; i++) if (a[i + i * lda] == 0) return (int)i + 1;
    T *inverse = NEW(T, n * n);
    P(identity)(n, n, inverse, MAX(n, 1));
    P(trsm)(true, uplo, 'N', unit, n, n, 1, a, lda, inverse, n);
    P(copy_triangle)(uplo, n, inverse, n, a, lda, unit);
    free(inverse);
    return 0;
}
static int P(potrf)(char uplo, dim n, T *a, dim lda) {
    if (n <= 0) return 0;
    if (n == 1) {
        R d = RE(a[0]);
        if (!(d > 0)) return 1;
        a[0] = sqrt(d);
        return 0;
    }
    dim h = n / 2, r = n - h;
    T *off = uplo == 'L' ? a + h : a + h * lda, *corner = a + h + h * lda;
    int info = P(potrf)(uplo, h, a, lda);
    if (info) return info;
    if (uplo == 'L') P(trsm)(false, 'L', 'C', false, r, h, 1, a, lda, off, lda);
    else P(trsm)(true, 'U', 'C', false, h, r, 1, a, lda, off, lda);
    P(syrk)(true, uplo, uplo == 'L' ? 'N' : 'C', r, h, -1, off, lda, 1, corner, lda);
    info = P(potrf)(uplo, r, corner, lda);
    return info ? info + (int)h : 0;
}
static void P(potrs)(char uplo, dim n, dim nrhs, const T *a, dim lda, T *b, dim ldb) {
    P(trsm)(true, uplo, uplo == 'L' ? 'N' : 'C', false, n, nrhs, 1, a, lda, b, ldb);
    P(trsm)(true, uplo, uplo == 'L' ? 'C' : 'N', false, n, nrhs, 1, a, lda, b, ldb);
}
static int P(potri)(char uplo, dim n, T *a, dim lda) {
    for (dim i = 0; i < n; i++) if (a[i + i * lda] == 0) return (int)i + 1;
    T *inverse = NEW(T, n * n);
    P(identity)(n, n, inverse, MAX(n, 1));
    P(potrs)(uplo, n, n, a, lda, inverse, n);
    P(copy_triangle)(uplo, n, inverse, n, a, lda, false);
    P(real_diagonal)(n, a, lda);
    free(inverse);
    return 0;
}

/* ---- QR ---- */

/* The reflector whose adjoint takes (alpha, x) to (beta, 0), beta real. x
 * becomes the rest of v, whose first element is 1, and alpha beta. */
static T P(larfg)(dim n, T *alpha, T *x) {
    R rest = P(nrm2)(n - 1, x, 1);
    if (n <= 0 || (rest == 0 && IM(*alpha) == 0)) return 0;
    R beta = -copysign(hypot(hypot(RE(*alpha), IM(*alpha)), rest), RE(*alpha)), small = TINY / EPS;
    if (fabs(beta) < small) { /* too small to divide by: enlarge, repeat */
        for (dim i = 0; i < n - 1; i++) x[i] *= 1 / small;
        *alpha *= 1 / small;
        T tau = P(larfg)(n, alpha, x);
        *alpha *= small;
        return tau;
    }
    T tau = (beta - *alpha) / beta, by = 1 / (*alpha - beta);
    for (dim i = 0; i < n - 1; i++) x[i] *= by;
    *alpha = beta;
    return tau;
}
/* v with its 1 and the zeros above, and the triangular t of the product
 * H1 ... Hk = I - V t V'. */
static void P(reflectors)(dim m, dim k, const T *a, dim lda, const T *tau, T *v, T *t) {
    for (dim j = 0; j < k; j++) {
        for (dim i = 0; i < m; i++) v[i + j * m] = i < j ? 0 : i == j ? 1 : a[i + j * lda];
        T product[BLOCK_QR];
        for (dim i = 0; i < j; i++) product[i] = -tau[j] * P(dotc1)(m - j, v + j + i * m, v + j + j * m);
        for (dim i = 0; i < j; i++) {
            T sum = 0;
            for (dim l = i; l < j; l++) sum += t[i + l * BLOCK_QR] * product[l];
            t[i + j * BLOCK_QR] = sum;
        }
        for (dim i = j + 1; i < BLOCK_QR; i++) t[i + j * BLOCK_QR] = 0;
        t[j + j * BLOCK_QR] = tau[j];
    }
}
/* C = (I - V op(t) V') C, or C (I - V op(t) V'). */
static void P(reflect)(bool left, char trans, dim m, dim n, dim k, const T *v, const T *t, T *c, dim ldc) {
    if (m <= 0 || n <= 0) return;
    dim other = left ? n : m;
    T *w = NEW(T, 2 * k * other), *x = w + k * other;
    if (left) {
        P(gemm)('C', 'N', k, n, m, 1, v, m, c, ldc, 0, w, k);
        P(gemm)(trans, 'N', k, n, k, 1, t, BLOCK_QR, w, k, 0, x, k);
        P(gemm)('N', 'N', m, n, k, -1, v, m, x, k, 1, c, ldc);
    } else {
        P(gemm)('N', 'N', m, k, n, 1, c, ldc, v, n, 0, w, m);
        P(gemm)('N', trans, m, k, k, 1, w, m, t, BLOCK_QR, 0, x, m);
        P(gemm)('N', 'C', m, n, k, -1, x, m, v, n, 1, c, ldc);
    }
    free(w);
}
FOR_THIS_PROCESSOR
static void P(geqrf)(dim m, dim n, T *a, dim lda, T *tau) {
    dim k = MIN(m, n);
    T *v = NEW(T, MAX(m, 1) * BLOCK_QR), t[BLOCK_QR * BLOCK_QR];
    for (dim j0 = 0; j0 < k; j0 += BLOCK_QR) {
        dim w = MIN(k - j0, BLOCK_QR);
        for (dim j = j0; j < j0 + w; j++) {
            T *x = a + j + j * lda;
            tau[j] = P(larfg)(m - j, x, x + 1);
            T d = *x;
            *x = 1;
            for (dim c = j + 1; c < j0 + w; c++) {
                T *y = a + j + c * lda;
                P(axpy1)(m - j, -CONJ(tau[j]) * P(dotc1)(m - j, x, y), x, y);
            }
            *x = d;
        }
        if (j0 + w < n) {
            P(reflectors)(m - j0, w, a + j0 + j0 * lda, lda, tau + j0, v, t);
            P(reflect)(true, 'C', m - j0, n - j0 - w, w, v, t, a + j0 + (j0 + w) * lda, lda);
        }
    }
    free(v);
}
/* C = op(Q) C or C op(Q) for the Q of k reflectors. */
static void P(ormqr)(bool left, char trans, dim m, dim n, dim k, const T *a, dim lda, const T *tau, T *c, dim ldc) {
    dim size = left ? m : n;
    bool forward = left == (trans != 'N');
    T *v = NEW(T, MAX(size, 1) * BLOCK_QR), t[BLOCK_QR * BLOCK_QR];
    dim blocks = (k + BLOCK_QR - 1) / BLOCK_QR;
    for (dim s = 0; s < blocks; s++) {
        dim j = (forward ? s : blocks - 1 - s) * BLOCK_QR, w = MIN(k - j, BLOCK_QR);
        P(reflectors)(size - j, w, a + j + j * lda, lda, tau + j, v, t);
        P(reflect)(left, trans == 'N' ? 'N' : 'C', left ? m - j : m, left ? n : n - j, w, v, t, left ? c + j : c + j * ldc, ldc);
    }
    free(v);
}
/* The first n columns of Q, in place of the reflectors. */
static void P(orgqr)(dim m, dim n, dim k, T *a, dim lda, const T *tau) {
    T *v = NEW(T, m * k);
    P(lacpy)(m, k, a, lda, v, m);
    P(identity)(m, n, a, lda);
    P(ormqr)(true, 'N', m, n, k, v, m, tau, a, lda);
    free(v);
}
/* Least squares or, underdetermined, the shortest solution, for A of full
 * rank; A is left as LAPACK leaves it, factored. */
static int P(gels)(char trans, dim m, dim n, dim nrhs, T *a, dim lda, T *b, dim ldb) {
    bool wide = m < n;
    dim tall = MAX(m, n), k = MIN(m, n);
    T *f = a, *tau = NEW(T, k);
    dim ldf = lda;
    if (wide) { /* the adjoint is tall */
        f = NEW(T, tall * k);
        ldf = tall;
        P(adjoint)(m, n, a, lda, f, ldf);
    }
    P(geqrf)(tall, k, f, ldf, tau);
    if (wide) P(adjoint)(tall, k, f, ldf, a, lda);
    int info = 0;
    for (dim i = 0; i < k && !info; i++) if (f[i + i * ldf] == 0) info = (int)i + 1;
    if (!info && (trans == 'N') != wide) { /* more equations than unknowns */
        P(ormqr)(true, 'C', tall, nrhs, k, f, ldf, tau, b, ldb);
        P(trsm)(true, 'U', 'N', false, k, nrhs, 1, f, ldf, b, ldb);
    } else if (!info) {
        P(trsm)(true, 'U', 'C', false, k, nrhs, 1, f, ldf, b, ldb);
        for (dim j = 0; j < nrhs; j++) for (dim i = k; i < tall; i++) b[i + j * ldb] = 0;
        P(ormqr)(true, 'N', tall, nrhs, k, f, ldf, tau, b, ldb);
    }
    if (wide) free(f);
    free(tau);
    return info;
}
