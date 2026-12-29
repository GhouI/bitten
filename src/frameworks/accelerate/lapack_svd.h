/* The singular value decomposition for one scalar type, by Golub and
 * Kahan's method: QR, a bidiagonal matrix by reflectors from both sides,
 * and QR steps on that. */

/* The power of two that brings the largest element near 1 (1 for a zero
 * matrix), or 0 when the matrix has an infinity or a NaN. */
static R P(scale_for)(dim m, dim n, const T *a, dim lda) {
    R most = 0;
    for (dim j = 0; j < n; j++)
        for (dim i = 0; i < m; i++) {
            R size = ABS1(a[i + j * lda]);
            if (!isfinite(size)) return 0;
            most = MAX(most, size);
        }
    if (most == 0) return 1;
    int e;
    frexp(most, &e);
    return ldexp((R)1, MIN(-e, sizeof(R) == 4 ? 126 : 1022));
}

/* R, n by n, becomes Q B P' with B upper bidiagonal and real: its diagonal
 * goes to d, what is above it to e. q and p, if given, get Q and P. */
FOR_THIS_PROCESSOR
static void P(bidiagonal)(dim n, T *a, R *d, R *e, T *q, T *p) {
    T *tau = NEW(T, 4 * n), *row = tau + n, *v = row + n, *w = v + n, *kept = NEW(T, n * n);
    for (dim k = 0; k < n; k++) {
        dim r = n - k - 1;
        T *x = a + k + k * n;
        tau[k] = P(larfg)(n - k, x, x + 1);
        d[k] = RE(*x);
        *x = 1;
        for (dim j = k + 1; j < n; j++) P(axpy1)(n - k, -CONJ(tau[k]) * P(dotc1)(n - k, x, a + k + j * n), x, a + k + j * n);
        if (r == 0) break;
        /* The row's adjoint has a reflector of its own, from the right. */
        for (dim j = 0; j < r; j++) v[j] = CONJ(a[k + (k + 1 + j) * n]);
        row[k] = P(larfg)(r, v, v + 1);
        e[k] = RE(v[0]);
        v[0] = 1;
        memcpy(kept + k + 1 + (k + 1) * n, v, (size_t)r * sizeof(T));
        memset(w, 0, (size_t)r * sizeof(T));
        for (dim j = 0; j < r; j++) P(axpy1)(r, v[j], a + k + 1 + (k + 1 + j) * n, w);
        for (dim j = 0; j < r; j++) P(axpy1)(r, -row[k] * CONJ(v[j]), w, a + k + 1 + (k + 1 + j) * n);
    }
    if (q) {
        P(lacpy)(n, n, a, n, q, n);
        P(orgqr)(n, n, n, q, n, tau);
    }
    if (p) {
        P(lacpy)(n, n, kept, n, p, n);
        p[0] = 1; /* P leaves the first row alone */
        for (dim j = 1; j < n; j++) p[j * n] = 0;
        if (n > 1) P(orgqr)(n - 1, n - 1, n - 1, p + 1 + n, n, row);
    }
    free(tau);
    free(kept);
}
/* The rotation that turns (f, g) into (r, 0). */
static R P(turn)(R f, R g, R *c, R *s) {
    R r = hypot(f, g);
    *c = r == 0 ? 1 : f / r;
    *s = r == 0 ? 0 : g / r;
    return r;
}
static inline void P(turn_columns)(dim n, T *restrict x, T *restrict y, R c, R s) {
    for (dim i = 0; i < n; i++) {
        T a = x[i], b = y[i];
        x[i] = c * a + s * b;
        y[i] = c * b - s * a;
    }
}
/* Makes the bidiagonal (d, e) diagonal by implicit QR steps, the rotations
 * from the left also applied to q's columns, those from the right to p's. */
FOR_THIS_PROCESSOR
static int P(bidiagonal_qr)(dim n, R *d, R *e, T *q, T *p) {
    R norm = 0;
    for (dim i = 0; i < n; i++) norm = MAX(norm, MAX(fabs(d[i]), i + 1 < n ? fabs(e[i]) : 0));
    dim hi = n - 1;
    for (dim steps = 60 * n; hi > 0;) {
        dim l = hi;
        for (; l > 0; l--) {
            R near = fabs(d[l - 1]) + fabs(d[l]);
            if (fabs(e[l - 1]) <= MAX(EPS * near, TINY)) { e[l - 1] = 0; break; }
        }
        if (l == hi) { hi--; continue; }
        if (steps-- == 0) {
            int left = 0;
            for (dim i = 0; i + 1 < n; i++) left += e[i] != 0;
            return left;
        }
        /* The shift is the smaller singular value of the last two rows, or
         * none where it would only cost a small value its accuracy. */
        R x = fabs(d[hi - 1]), y = fabs(d[hi]), largest = (hypot(x + y, e[hi - 1]) + hypot(x - y, e[hi - 1])) / 2;
        R shift = largest == 0 ? 0 : x / largest * y, f = d[l], g = e[l];
        for (dim i = l; i <= hi && shift != 0; i++) if (fabs(d[i]) <= EPS * norm) shift = 0;
        if (shift != 0) f = (fabs(d[l]) - shift) * (copysign((R)1, d[l]) + shift / d[l]);
        for (dim i = l; i < hi; i++) {
            R c, s, r = P(turn)(f, g, &c, &s);
            if (i > l) e[i - 1] = r;
            f = c * d[i] + s * e[i];
            e[i] = c * e[i] - s * d[i];
            g = s * d[i + 1];
            d[i + 1] = c * d[i + 1];
            if (p) P(turn_columns)(n, p + i * n, p + (i + 1) * n, c, s);
            d[i] = P(turn)(f, g, &c, &s);
            f = c * e[i] + s * d[i + 1];
            d[i + 1] = c * d[i + 1] - s * e[i];
            if (i + 1 < hi) {
                g = s * e[i + 1];
                e[i + 1] = c * e[i + 1];
            }
            if (q) P(turn_columns)(n, q + i * n, q + (i + 1) * n, c, s);
        }
        e[hi - 1] = f;
    }
    return 0;
}

/* A = U S V' for m >= n. a is destroyed; s falls; u, if given, gets the
 * first 'columns' (n to m) of U and vh, n by n, V'. Info is LAPACK's. */
static int P(svd_tall)(dim m, dim n, T *a, dim lda, R *s, T *u, dim ldu, dim columns, T *vh, dim ldvh) {
    R by = P(scale_for)(m, n, a, lda);
    if (by == 0) {
        for (dim i = 0; i < n; i++) s[i] = (R)NAN;
        return 1;
    }
    for (dim j = 0; j < n; j++) for (dim i = 0; i < m; i++) a[i + j * lda] *= by;
    T *tau = NEW(T, n), *r = NEW(T, n * n), *q = u ? NEW(T, n * n) : NULL, *p = vh ? NEW(T, n * n) : NULL;
    R *d = NEW(R, 2 * n), *e = d + n;
    P(geqrf)(m, n, a, lda, tau);
    P(copy_triangle)('U', n, a, lda, r, n, false);
    P(bidiagonal)(n, r, d, e, q, p);
    int info = P(bidiagonal_qr)(n, d, e, q, p);
    if (u) P(identity)(m, columns, u, ldu);
    for (dim c = 0; c < n; c++) { /* falling, and none negative */
        dim most = 0;
        for (dim i = 1; i < n; i++) if (fabs(d[i]) > fabs(d[most]) || isnan(d[most])) most = i;
        s[c] = fabs(d[most]) / by;
        if (u) memcpy(u + c * ldu, q + most * n, (size_t)n * sizeof(T));
        if (vh) for (dim i = 0; i < n; i++) vh[c + i * ldvh] = d[most] < 0 ? -CONJ(p[i + most * n]) : CONJ(p[i + most * n]);
        d[most] = (R)NAN; /* taken */
    }
    if (u) P(ormqr)(true, 'N', m, columns, n, a, lda, tau, u, ldu);
    free(tau);
    free(r);
    free(q);
    free(p);
    free(d);
    return info;
}

/* The same for any shape: u gets 'ucols' columns, vh 'vrows' rows, each
 * min(m, n) or all. */
static int P(svd)(dim m, dim n, T *a, dim lda, R *s, T *u, dim ldu, dim ucols, T *vh, dim ldvh, dim vrows) {
    if (m >= n && (!vh || vrows == n)) return P(svd_tall)(m, n, a, lda, s, u, ldu, ucols, vh, ldvh);
    /* A' = V S U'. */
    T *b = NEW(T, n * m), *v = vh ? NEW(T, n * vrows) : NULL, *uh = u ? NEW(T, m * m) : NULL;
    P(adjoint)(m, n, a, lda, b, n);
    int info = P(svd_tall)(n, m, b, n, s, v, n, vrows, uh, m);
    if (v) P(adjoint)(n, vrows, v, n, vh, ldvh);
    if (uh) P(adjoint)(m, m, uh, m, u, ldu);
    free(b);
    free(v);
    free(uh);
    return info;
}

/* gesvd's and gesdd's job letters; 'O' puts the vectors in A. */
static int P(gesvd)(char jobu, char jobvt, dim m, dim n, T *a, dim lda, R *s, T *u, dim ldu, T *vt, dim ldvt) {
    dim k = MIN(m, n), ucols = jobu == 'A' ? m : k, vrows = jobvt == 'A' ? n : k;
    if (k == 0) { /* no singular values, but still the bases asked for */
        if (jobu == 'A') P(identity)(m, m, u, ldu);
        if (jobvt == 'A') P(identity)(n, n, vt, ldvt);
        return 0;
    }
    T *copy = NEW(T, m * n), *over = jobu == 'O' || jobvt == 'O' ? NEW(T, m * n) : NULL;
    P(lacpy)(m, n, a, lda, copy, m);
    int info = P(svd)(m, n, copy, m, s, jobu == 'N' ? NULL : jobu == 'O' ? over : u, jobu == 'O' ? m : ldu, ucols,
                      jobvt == 'N' ? NULL : jobvt == 'O' ? over : vt, jobvt == 'O' ? k : ldvt, vrows);
    if (over) P(lacpy)(jobu == 'O' ? m : k, jobu == 'O' ? k : n, over, jobu == 'O' ? m : k, a, lda);
    free(copy);
    free(over);
    return info;
}

/* The shortest of the least squares solutions of A X = B, taking singular
 * values up to rcond times the largest as 0. */
static int P(gelsd)(dim m, dim n, dim nrhs, T *a, dim lda, T *b, dim ldb, R *s, R rcond, int *rank) {
    dim k = MIN(m, n);
    *rank = 0;
    if (k == 0) {
        for (dim j = 0; j < nrhs; j++) for (dim i = 0; i < n; i++) b[i + j * ldb] = 0;
        return 0;
    }
    T *u = NEW(T, k * k), *vh = NEW(T, k * n), *c = NEW(T, k * nrhs), *r = NEW(T, k * n);
    if (m >= n) { /* Q' B keeps the residual below row n, as LAPACK does */
        T *tau = NEW(T, n);
        P(geqrf)(m, n, a, lda, tau);
        P(ormqr)(true, 'C', m, nrhs, n, a, lda, tau, b, ldb);
        P(copy_triangle)('U', n, a, lda, r, n, false);
        free(tau);
    } else P(lacpy)(m, n, a, lda, r, k);
    int info = P(svd)(k, n, r, k, s, u, k, k, vh, k, k);
    if (!info) {
        R least = (rcond < 0 || rcond >= 1 ? EPS : rcond) * s[0];
        while (*rank < k && s[*rank] > least) ++*rank;
        P(gemm)('C', 'N', k, nrhs, k, 1, u, k, b, ldb, 0, c, k);
        for (dim j = 0; j < nrhs; j++) for (dim i = 0; i < k; i++) c[i + j * k] = i < *rank ? c[i + j * k] / s[i] : 0;
        P(gemm)('C', 'N', n, nrhs, k, 1, vh, k, c, k, 0, b, ldb);
    }
    free(u);
    free(vh);
    free(c);
    free(r);
    return info;
}
