/* BLAS's operations for one scalar type, column major. Products of matrices
 * go by blocks copied into adjacent memory; the triangular operations split
 * the triangle in halves until it is small and leave the rest to gemm. */

#ifndef BITTEN_BLAS_OPS_H
#define BITTEN_BLAS_OPS_H
enum { BLOCK_K = 256, BLOCK_M = 128, SMALL_TRIANGLE = 32 };
#endif

/* C += the product of rows packed by MR in a and columns packed by NR in b. */
#undef MR
#undef NR
#if COMPLEX
#define MR 4
#define NR 2
#else
#define MR (int)(64 / sizeof(T))
#define NR 4
#endif
FOR_THIS_PROCESSOR
static void P(block)(dim m, dim n, dim k, const T *a, const T *b, T *c, dim ldc) {
    for (dim j = 0; j < n; j += NR)
        for (dim i = 0; i < m; i += MR) {
            const T *p = a + i * k, *q = b + j * k;
            dim rows = MIN(m - i, MR), columns = MIN(n - j, NR);
#if COMPLEX
            R re[NR][MR] = {{0}}, im[NR][MR] = {{0}};
            for (dim l = 0; l < k; l++, p += MR, q += NR) {
                const R *pr = (const R *)p, *pi = pr + MR; /* packed apart */
                for (int y = 0; y < NR; y++) {
                    R br = RE(q[y]), bi = IM(q[y]);
                    for (int x = 0; x < MR; x++) {
                        re[y][x] += pr[x] * br - pi[x] * bi;
                        im[y][x] += pr[x] * bi + pi[x] * br;
                    }
                }
            }
            for (dim y = 0; y < columns; y++)
                for (dim x = 0; x < rows; x++) {
                    T *to = &c[i + x + (j + y) * ldc];
                    RE(*to) += re[y][x];
                    IM(*to) += im[y][x];
                }
#else
            T sum[NR][MR] = {{0}};
            for (dim l = 0; l < k; l++, p += MR, q += NR)
                for (int y = 0; y < NR; y++)
                    for (int x = 0; x < MR; x++) sum[y][x] += p[x] * q[y];
            for (dim y = 0; y < columns; y++)
                for (dim x = 0; x < rows; x++) c[i + x + (j + y) * ldc] += sum[y][x];
#endif
        }
}

static void P(scale)(dim m, dim n, T beta, T *c, dim ldc) {
    if (beta == 1) return;
    for (dim j = 0; j < n; j++)
        for (dim i = 0; i < m; i++) c[i + j * ldc] = beta == 0 ? 0 : beta * c[i + j * ldc];
}

void P(gemm)(char ta, char tb, dim m, dim n, dim k, T alpha, const T *a, dim lda, const T *b, dim ldb, T beta, T *c, dim ldc) {
    if (m <= 0 || n <= 0) return;
    P(scale)(m, n, beta, c, ldc);
    if (k <= 0 || alpha == 0) return;
    T *pa = NULL, *pb = NULL;
    if (m * n * k > 512) {
        dim columns = (n + NR - 1) / NR * NR, rows = (MIN(m, BLOCK_M) + MR - 1) / MR * MR;
        pa = aligned_alloc(64, ((size_t)(rows * MIN(k, BLOCK_K)) * sizeof(T) + 63) / 64 * 64);
        pb = aligned_alloc(64, ((size_t)(columns * MIN(k, BLOCK_K)) * sizeof(T) + 63) / 64 * 64);
    }
    if (!pa || !pb) {
        free(pa);
        free(pb);
        for (dim j = 0; j < n; j++)
            for (dim l = 0; l < k; l++) {
                T by = alpha * TM(tb, l, j, b, ldb);
                for (dim i = 0; i < m; i++) c[i + j * ldc] += by * TM(ta, i, l, a, lda);
            }
        return;
    }
    for (dim l0 = 0; l0 < k; l0 += BLOCK_K) {
        dim kk = MIN(k - l0, BLOCK_K);
        for (dim j = 0; j < n; j += NR)
            for (dim l = 0; l < kk; l++)
                for (dim y = 0; y < NR; y++)
                    pb[j * kk + l * NR + y] = j + y < n ? alpha * TM(tb, l0 + l, j + y, b, ldb) : 0;
        for (dim i0 = 0; i0 < m; i0 += BLOCK_M) {
            dim mm = MIN(m - i0, BLOCK_M);
            for (dim i = 0; i < mm; i += MR)
                for (dim l = 0; l < kk; l++) {
                    T *to = pa + i * kk + l * MR;
                    for (dim x = 0; x < MR; x++) {
                        T v = i + x < mm ? TM(ta, i0 + i + x, l0 + l, a, lda) : 0;
#if COMPLEX
                        ((R *)to)[x] = RE(v);
                        ((R *)to)[MR + x] = IM(v);
#else
                        to[x] = v;
#endif
                    }
                }
            P(block)(mm, n, kk, pa, pb, c + i0, ldc);
        }
    }
    free(pa);
    free(pb);
}

void P(gemv)(char trans, dim m, dim n, T alpha, const T *a, dim lda, const T *x, dim incx, T beta, T *y, dim incy) {
    dim leny = trans == 'N' ? m : n;
    if (beta != 1) for (dim i = 0; i < leny; i++) y[i * incy] = beta == 0 ? 0 : beta * y[i * incy];
    if (alpha == 0) return;
    for (dim j = 0; j < n; j++) {
        const T *column = a + j * lda;
        if (trans == 'N') {
            T by = alpha * x[j * incx];
            if (incy == 1) P(axpy1)(m, by, column, y);
            else for (dim i = 0; i < m; i++) y[i * incy] += by * column[i];
        } else {
            T s = 0;
            if (trans == 'C' && incx == 1) s = P(dotc1)(m, column, x);
            else if (trans == 'C') for (dim i = 0; i < m; i++) s += CONJ(column[i]) * x[i * incx];
            else for (dim i = 0; i < m; i++) s += column[i] * x[i * incx];
            y[j * incy] += alpha * s;
        }
    }
}

/* Element (i, j) of op(A) for a triangular A, its diagonal apart. */
#undef TRI
#define TRI(i, j) TM(trans, i, j, a, lda)

/* B = op(A)^-1 B or B op(A)^-1 for a small triangle. 'low' says which
 * triangle op(A) is. */
static void P(trsm_small)(bool left, bool low, char trans, bool unit, dim m, dim n, const T *a, dim lda, T *b, dim ldb) {
    if (left) {
        for (dim j = 0; j < n; j++) {
            T *x = b + j * ldb;
            for (dim s = 0; s < m; s++) {
                dim i = low ? s : m - 1 - s;
                T v = x[i];
                for (dim k = low ? 0 : i + 1; k < (low ? i : m); k++) v -= TRI(i, k) * x[k];
                x[i] = unit ? v : v / TRI(i, i);
            }
        }
        return;
    }
    for (dim s = 0; s < n; s++) {
        dim j = low ? n - 1 - s : s;
        T *x = b + j * ldb;
        for (dim k = low ? j + 1 : 0; k < (low ? n : j); k++) P(axpy1)(m, -TRI(k, j), b + k * ldb, x);
        if (!unit) {
            T d = TRI(j, j);
            for (dim i = 0; i < m; i++) x[i] /= d;
        }
    }
}
static void P(trsm_split)(bool left, char uplo, char trans, bool unit, dim m, dim n, const T *a, dim lda, T *b, dim ldb) {
    dim size = left ? m : n;
    bool low = (uplo == 'L') == (trans == 'N');
    if (size <= SMALL_TRIANGLE) { P(trsm_small)(left, low, trans, unit, m, n, a, lda, b, ldb); return; }
    dim h = size / 2, r = size - h;
    /* The block off the diagonal, in A as it is stored. */
    const T *a22 = a + h + h * lda, *off = uplo == 'L' ? a + h : a + h * lda;
    T *b2 = left ? b + h : b + h * ldb;
    if (left && low) {
        P(trsm_split)(left, uplo, trans, unit, h, n, a, lda, b, ldb);
        P(gemm)(trans, 'N', r, n, h, -1, off, lda, b, ldb, 1, b2, ldb);
        P(trsm_split)(left, uplo, trans, unit, r, n, a22, lda, b2, ldb);
    } else if (left) {
        P(trsm_split)(left, uplo, trans, unit, r, n, a22, lda, b2, ldb);
        P(gemm)(trans, 'N', h, n, r, -1, off, lda, b2, ldb, 1, b, ldb);
        P(trsm_split)(left, uplo, trans, unit, h, n, a, lda, b, ldb);
    } else if (low) {
        P(trsm_split)(left, uplo, trans, unit, m, r, a22, lda, b2, ldb);
        P(gemm)('N', trans, m, h, r, -1, b2, ldb, off, lda, 1, b, ldb);
        P(trsm_split)(left, uplo, trans, unit, m, h, a, lda, b, ldb);
    } else {
        P(trsm_split)(left, uplo, trans, unit, m, h, a, lda, b, ldb);
        P(gemm)('N', trans, m, r, h, -1, b, ldb, off, lda, 1, b2, ldb);
        P(trsm_split)(left, uplo, trans, unit, m, r, a22, lda, b2, ldb);
    }
}
void P(trsm)(bool left, char uplo, char trans, bool unit, dim m, dim n, T alpha, const T *a, dim lda, T *b, dim ldb) {
    if (m <= 0 || n <= 0) return;
    P(scale)(m, n, alpha, b, ldb);
    if (alpha != 0) P(trsm_split)(left, uplo, trans, unit, m, n, a, lda, b, ldb);
}

static void P(trmm_small)(bool left, bool low, char trans, bool unit, dim m, dim n, const T *a, dim lda, T *b, dim ldb) {
    if (left) {
        for (dim j = 0; j < n; j++) {
            T *x = b + j * ldb;
            for (dim s = 0; s < m; s++) {
                dim i = low ? m - 1 - s : s;
                T v = unit ? x[i] : TRI(i, i) * x[i];
                for (dim k = low ? 0 : i + 1; k < (low ? i : m); k++) v += TRI(i, k) * x[k];
                x[i] = v;
            }
        }
        return;
    }
    for (dim s = 0; s < n; s++) {
        dim j = low ? s : n - 1 - s;
        T *x = b + j * ldb;
        if (!unit) {
            T d = TRI(j, j);
            for (dim i = 0; i < m; i++) x[i] *= d;
        }
        for (dim k = low ? j + 1 : 0; k < (low ? n : j); k++) P(axpy1)(m, TRI(k, j), b + k * ldb, x);
    }
}
static void P(trmm_split)(bool left, char uplo, char trans, bool unit, dim m, dim n, const T *a, dim lda, T *b, dim ldb) {
    dim size = left ? m : n;
    bool low = (uplo == 'L') == (trans == 'N');
    if (size <= SMALL_TRIANGLE) { P(trmm_small)(left, low, trans, unit, m, n, a, lda, b, ldb); return; }
    dim h = size / 2, r = size - h;
    const T *a22 = a + h + h * lda, *off = uplo == 'L' ? a + h : a + h * lda;
    T *b2 = left ? b + h : b + h * ldb;
    if (left && low) {
        P(trmm_split)(left, uplo, trans, unit, r, n, a22, lda, b2, ldb);
        P(gemm)(trans, 'N', r, n, h, 1, off, lda, b, ldb, 1, b2, ldb);
        P(trmm_split)(left, uplo, trans, unit, h, n, a, lda, b, ldb);
    } else if (left) {
        P(trmm_split)(left, uplo, trans, unit, h, n, a, lda, b, ldb);
        P(gemm)(trans, 'N', h, n, r, 1, off, lda, b2, ldb, 1, b, ldb);
        P(trmm_split)(left, uplo, trans, unit, r, n, a22, lda, b2, ldb);
    } else if (low) {
        P(trmm_split)(left, uplo, trans, unit, m, h, a, lda, b, ldb);
        P(gemm)('N', trans, m, h, r, 1, b2, ldb, off, lda, 1, b, ldb);
        P(trmm_split)(left, uplo, trans, unit, m, r, a22, lda, b2, ldb);
    } else {
        P(trmm_split)(left, uplo, trans, unit, m, r, a22, lda, b2, ldb);
        P(gemm)('N', trans, m, r, h, 1, b, ldb, off, lda, 1, b2, ldb);
        P(trmm_split)(left, uplo, trans, unit, m, h, a, lda, b, ldb);
    }
}
void P(trmm)(bool left, char uplo, char trans, bool unit, dim m, dim n, T alpha, const T *a, dim lda, T *b, dim ldb) {
    if (m <= 0 || n <= 0) return;
    P(scale)(m, n, alpha, b, ldb);
    if (alpha != 0) P(trmm_split)(left, uplo, trans, unit, m, n, a, lda, b, ldb);
}

/* One triangle of C += alpha op(A) op'(B), n by n: blocks on the diagonal
 * are computed whole and their triangle added. */
static void P(triangle)(char uplo, char ta, char tb, dim n, dim k, T alpha, const T *a, dim lda, const T *b, dim ldb, T *c, dim ldc) {
    enum { STEP = 48 };
    T whole[STEP * STEP];
    for (dim j = 0; j < n; j += STEP) {
        dim w = MIN(n - j, STEP), below = n - j - w;
        const T *aj = ta == 'N' ? a + j : a + j * lda, *bj = tb == 'N' ? b + j * ldb : b + j;
        P(gemm)(ta, tb, w, w, k, alpha, aj, lda, bj, ldb, 0, whole, STEP);
        for (dim y = 0; y < w; y++)
            for (dim x = uplo == 'U' ? 0 : y; x < (uplo == 'U' ? y + 1 : w); x++) c[j + x + (j + y) * ldc] += whole[x + y * STEP];
        if (uplo == 'U') P(gemm)(ta, tb, j, w, k, alpha, a, lda, bj, ldb, 1, c + j * ldc, ldc);
        else P(gemm)(ta, tb, below, w, k, alpha, ta == 'N' ? a + j + w : a + (j + w) * lda, lda, bj, ldb, 1, c + j + w + j * ldc, ldc);
    }
}
static void P(scale_triangle)(bool herm, char uplo, dim n, T beta, T *c, dim ldc) {
    for (dim j = 0; j < n; j++) {
        dim from = uplo == 'U' ? 0 : j, to = uplo == 'U' ? j + 1 : n;
        if (beta != 1) P(scale)(to - from, 1, beta, c + from + j * ldc, ldc);
#if COMPLEX
        if (herm) IM(c[j + j * ldc]) = 0;
#endif
    }
}
void P(syrk)(bool herm, char uplo, char trans, dim n, dim k, T alpha, const T *a, dim lda, T beta, T *c, dim ldc) {
    char other = herm ? 'C' : 'T';
    P(scale_triangle)(herm, uplo, n, beta, c, ldc);
    if (k <= 0 || alpha == 0) return;
    P(triangle)(uplo, trans == 'N' ? 'N' : other, trans == 'N' ? other : 'N', n, k, alpha, a, lda, a, lda, c, ldc);
    if (herm) P(real_diagonal)(n, c, ldc);
}
static void P(syr2k)(bool herm, char uplo, char trans, dim n, dim k, T alpha, const T *a, dim lda, const T *b, dim ldb, T beta, T *c,
                     dim ldc) {
    char other = herm ? 'C' : 'T', ta = trans == 'N' ? 'N' : other, tb = trans == 'N' ? other : 'N';
    P(scale_triangle)(herm, uplo, n, beta, c, ldc);
    if (k <= 0 || alpha == 0) return;
    P(triangle)(uplo, ta, tb, n, k, alpha, a, lda, b, ldb, c, ldc);
    P(triangle)(uplo, ta, tb, n, k, herm ? CONJ(alpha) : alpha, b, ldb, a, lda, c, ldc);
    if (herm) P(real_diagonal)(n, c, ldc);
}

/* C = alpha A B + beta C (or B A) with one triangle of A given. */
static void P(symm)(bool herm, bool left, char uplo, dim m, dim n, T alpha, const T *a, dim lda, const T *b, dim ldb, T beta, T *c,
                    dim ldc) {
    dim size = left ? m : n;
    if (m <= 0 || n <= 0) return;
    T *full = malloc((size_t)(size * size) * sizeof(T));
    if (!full) return;
    for (dim j = 0; j < size; j++)
        for (dim i = 0; i < size; i++) {
            bool given = uplo == 'U' ? i <= j : i >= j;
            T v = given ? a[i + j * lda] : herm ? CONJ(a[j + i * lda]) : a[j + i * lda];
#if COMPLEX
            if (herm && i == j) IM(v) = 0;
#endif
            full[i + j * size] = v;
        }
    if (left) P(gemm)('N', 'N', m, n, m, alpha, full, size, b, ldb, beta, c, ldc);
    else P(gemm)('N', 'N', m, n, n, alpha, b, ldb, full, size, beta, c, ldc);
    free(full);
}

/* The Euclidean norm, scaled when the squares would leave the range. */
R P(nrm2)(dim n, const T *x, dim incx) {
    R sum = 0;
    for (dim i = 0; i < n; i++) sum += ABS2(x[i * incx]);
    if (isnan(sum) || (sum > TINY / EPS && sum <= (R)1 / TINY)) return sqrt(sum);
    R most = 0;
    for (dim i = 0; i < n; i++) {
        R size = MAX(fabs(RE(x[i * incx])), fabs(IM(x[i * incx])));
        if (!(size <= most)) most = size;
    }
    if (most == 0 || !isfinite(most)) return most;
    int e;
    frexp(most, &e);
    sum = 0;
    for (dim i = 0; i < n; i++) {
        R re = ldexp(RE(x[i * incx]), -e), im = ldexp(IM(x[i * incx]), -e);
        sum += re * re + im * im;
    }
    return ldexp(sqrt(sum), e);
}
