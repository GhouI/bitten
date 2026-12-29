/* Eigenvalues and eigenvectors for one scalar type. */

/* ---- symmetric and Hermitian matrices ---- */

/* A = Q T Q' with T tridiagonal and real: its diagonal goes to d, what is
 * beside it to e, and a, whose lower triangle is given, becomes Q when
 * 'vectors'. */
FOR_THIS_PROCESSOR
static void P(tridiagonal)(dim n, T *a, dim lda, R *d, R *e, bool vectors) {
    T *tau = NEW(T, 2 * n), *w = tau + n;
    for (dim k = 0; k + 1 < n; k++) {
        dim r = n - k - 1;
        T *v = a + k + 1 + k * lda, *rest = a + k + 1 + (k + 1) * lda;
        tau[k] = P(larfg)(r, v, v + 1);
        e[k] = RE(*v);
        if (tau[k] == 0) continue;
        *v = 1;
        memset(w, 0, (size_t)r * sizeof(T));
        for (dim j = 0; j < r; j++) {
            T *column = rest + j * lda;
            w[j] += RE(column[j]) * v[j] + P(dotc1)(r - j - 1, column + j + 1, v + j + 1);
            P(axpy1)(r - j - 1, v[j], column + j + 1, w + j + 1);
        }
        for (dim j = 0; j < r; j++) w[j] *= tau[k];
        P(axpy1)(r, -CONJ(tau[k]) * P(dotc1)(r, v, w) / 2, v, w);
        for (dim j = 0; j < r; j++) {
            P(axpy1)(r - j, -CONJ(w[j]), v + j, rest + j + j * lda);
            P(axpy1)(r - j, -CONJ(v[j]), w + j, rest + j + j * lda);
        }
        *v = e[k];
    }
    for (dim k = 0; k < n; k++) d[k] = RE(a[k + k * lda]);
    if (vectors) {
        /* The reflectors act on rows 1 on: Q is 1 beside theirs. */
        T *q = NEW(T, n * n);
        for (dim j = 0; j + 1 < n; j++) memcpy(q + j + 1 + (j + 1) * n, a + j + 1 + j * lda, (size_t)(n - j - 1) * sizeof(T));
        q[0] = 1;
        if (n > 1) P(orgqr)(n - 1, n - 1, n - 1, q + 1 + n, n, tau);
        P(lacpy)(n, n, q, n, a, lda);
        free(q);
    }
    free(tau);
}
/* Diagonalises the tridiagonal (d, e) by QL steps with implicit shifts,
 * the rotations also applied to z's columns. Info counts what is left. */
FOR_THIS_PROCESSOR
static int P(ql)(dim n, R *d, R *e, T *z, dim ldz) {
    if (n > 0) e[n - 1] = 0;
    for (dim l = 0; l < n; l++)
        for (int turn = 0;; turn++) {
            dim m = l;
            while (m + 1 < n && fabs(e[m]) > EPS * (fabs(d[m]) + fabs(d[m + 1])) && fabs(e[m]) > TINY) m++;
            if (m == l) break;
            if (turn == 60) {
                int left = 0;
                for (dim i = 0; i + 1 < n; i++) left += e[i] != 0;
                return left;
            }
            R g = (d[l + 1] - d[l]) / (2 * e[l]), shift = d[l] - e[l] / (g + copysign(hypot(g, 1), g));
            g = d[m] - shift;
            R s = 1, c = 1, p = 0;
            dim i = m - 1;
            for (; i >= l; i--) {
                R f = s * e[i], b = c * e[i], r = hypot(f, g);
                e[i + 1] = r;
                if (r == 0) { d[i + 1] -= p; break; }
                s = f / r;
                c = g / r;
                R next = d[i + 1] - p, q = (d[i] - next) * s + 2 * c * b;
                p = s * q;
                d[i + 1] = next + p;
                g = c * q - b;
                if (z) {
                    T *restrict x = z + i * ldz, *restrict y = z + (i + 1) * ldz;
                    for (dim k = 0; k < n; k++) {
                        T v = y[k];
                        y[k] = s * x[k] + c * v;
                        x[k] = c * x[k] - s * v;
                    }
                }
            }
            if (i < l) {
                d[l] -= p;
                e[l] = g;
            }
            e[m] = 0;
        }
    return 0;
}
static int P(syev)(bool vectors, char uplo, dim n, T *a, dim lda, R *w) {
    if (n <= 0) return 0;
    if (uplo == 'U') for (dim j = 0; j < n; j++) for (dim i = 0; i < j; i++) a[j + i * lda] = CONJ(a[i + j * lda]);
    for (dim j = 0; j < n; j++) for (dim i = 0; i < j; i++) a[i + j * lda] = 0; /* only the lower triangle is read */
    R by = P(scale_for)(n, n, a, lda), *e = NEW(R, n);
    if (by == 0) {
        for (dim i = 0; i < n; i++) w[i] = (R)NAN;
        free(e);
        return (int)n;
    }
    for (dim j = 0; j < n; j++) for (dim i = j; i < n; i++) a[i + j * lda] *= by;
    P(tridiagonal)(n, a, lda, w, e, vectors);
    int info = P(ql)(n, w, e, vectors ? a : NULL, lda);
    free(e);
    for (dim i = 0; i < n; i++) w[i] /= by;
    for (dim i = 0; i < n && !info; i++) { /* rising */
        dim least = i;
        for (dim j = i + 1; j < n; j++) if (w[j] < w[least]) least = j;
        if (least == i) continue;
        R v = w[i];
        w[i] = w[least];
        w[least] = v;
        if (vectors) for (dim k = 0; k < n; k++) {
            T t = a[k + i * lda];
            a[k + i * lda] = a[k + least * lda];
            a[k + least * lda] = t;
        }
    }
    return info;
}

/* ---- any square matrix ---- */

/* Scales rows and columns alike by powers of two until they are of
 * similar size: a = D^-1 A D. */
static void P(balance)(dim n, T *a, R *scale) {
    for (dim i = 0; i < n; i++) scale[i] = 1;
    for (bool changed = true; changed;) {
        changed = false;
        for (dim i = 0; i < n; i++) {
            R c = 0, r = 0;
            for (dim j = 0; j < n; j++) if (j != i) {
                c += ABS1(a[j + i * n]);
                r += ABS1(a[i + j * n]);
            }
            if (c == 0 || r == 0) continue;
            R f = 1, sum = c + r, limit = 1 / sqrt(TINY);
            while (c < r / 2 && f < limit) { f *= 2; c *= 4; }
            while (c >= r * 2 && f > 1 / limit) { f /= 2; c /= 4; }
            if ((c + r) / f >= (R)0.95 * sum || scale[i] * f > limit || scale[i] * f < 1 / limit) continue;
            changed = true;
            scale[i] *= f;
            for (dim j = 0; j < n; j++) a[i + j * n] /= f;
            for (dim j = 0; j < n; j++) a[j + i * n] *= f;
        }
    }
}
/* a = Z H Z' with nothing below H's first subdiagonal. */
FOR_THIS_PROCESSOR
static void P(hessenberg)(dim n, T *a, T *z) {
    T *tau = NEW(T, 2 * n), *w = tau + n;
    if (z) P(identity)(n, n, z, n);
    for (dim k = 0; k + 2 < n; k++) {
        dim r = n - k - 1;
        T *v = a + k + 1 + k * n;
        tau[k] = P(larfg)(r, v, v + 1);
        T d = *v;
        *v = 1;
        for (dim j = k + 1; j < n; j++) P(axpy1)(r, -CONJ(tau[k]) * P(dotc1)(r, v, a + k + 1 + j * n), v, a + k + 1 + j * n);
        memset(w, 0, (size_t)n * sizeof(T));
        for (dim j = 0; j < r; j++) P(axpy1)(n, v[j], a + (k + 1 + j) * n, w);
        for (dim j = 0; j < r; j++) P(axpy1)(n, -tau[k] * CONJ(v[j]), w, a + (k + 1 + j) * n);
        *v = d;
    }
    for (dim k = n - 3; k >= 0; k--) {
        dim r = n - k - 1;
        T *v = a + k + 1 + k * n, d = *v;
        *v = 1;
        if (z) for (dim j = k + 1; j < n; j++) P(axpy1)(r, -tau[k] * P(dotc1)(r, v, z + k + 1 + j * n), v, z + k + 1 + j * n);
        *v = d;
        for (dim i = 1; i < r; i++) v[i] = 0;
    }
    free(tau);
}
/* The start of the block that ends at hi: where a subdiagonal element is
 * too small to matter, which is then made 0. */
static dim P(split)(dim n, T *h, dim hi, R norm) {
    for (dim l = hi; l > 0; l--) {
        R near = ABS1(h[l - 1 + (l - 1) * n]) + ABS1(h[l + l * n]);
        if (ABS1(h[l + (l - 1) * n]) <= MAX(EPS * (near == 0 ? norm : near), TINY)) {
            h[l + (l - 1) * n] = 0;
            return l;
        }
    }
    return 0;
}

#if COMPLEX
/* To triangular form by QR steps with one shift each. */
FOR_THIS_PROCESSOR
static int P(schur)(dim n, T *h, R *wr, R *wi, T *z, R norm) {
    dim hi = n - 1;
    for (int turn = 0; hi >= 0;) {
        dim l = P(split)(n, h, hi, norm);
        if (l == hi) { hi--; turn = 0; continue; }
        if (turn++ == 60) return (int)hi + 1;
        T d = h[hi + hi * n], shift = d;
        if (turn % 10 == 0) shift = d + (R)0.75 * ABS1(h[hi + (hi - 1) * n]);
        else { /* the eigenvalue of the last two rows nearest to the last */
            T bc = h[hi - 1 + hi * n] * h[hi + (hi - 1) * n], half = (h[hi - 1 + (hi - 1) * n] - d) / 2;
            if (bc != 0) {
                T root = csqrt(half * half + bc);
                if (RE(half) * RE(root) + IM(half) * IM(root) < 0) root = -root;
                shift = d - bc / (half + root);
            }
        }
        T f = h[l + l * n] - shift, g = h[l + 1 + l * n];
        for (dim k = l; k < hi; k++) {
            if (k > l) { f = h[k + (k - 1) * n]; g = h[k + 1 + (k - 1) * n]; }
            R af = MODULUS(f), r = hypot(af, MODULUS(g)), c = r == 0 ? 1 : af / r;
            T s = r == 0 ? 0 : (af == 0 ? 1 : f / af) * CONJ(g) / r;
            for (dim j = MAX(k - 1, 0); j < n; j++) {
                T x = h[k + j * n], y = h[k + 1 + j * n];
                h[k + j * n] = c * x + s * y;
                h[k + 1 + j * n] = c * y - CONJ(s) * x;
            }
            if (k > l) h[k + 1 + (k - 1) * n] = 0;
            for (int which = 0; which < 2; which++) {
                T *of = which ? z : h;
                if (!of) continue;
                T *restrict x = of + k * n, *restrict y = of + (k + 1) * n;
                dim rows = which ? n : MIN(k + 3, hi + 1);
                for (dim i = 0; i < rows; i++) {
                    T a = x[i], b = y[i];
                    x[i] = c * a + CONJ(s) * b;
                    y[i] = c * b - s * a;
                }
            }
        }
    }
    for (dim i = 0; i < n; i++) {
        wr[i] = RE(h[i + i * n]);
        wi[i] = IM(h[i + i * n]);
    }
    return 0;
}
#else
/* The rotation (c, s) that brings the block [a b; c d] of a real matrix to
 * triangular form or, when its eigenvalues are complex, to equal diagonal
 * elements. The block is replaced. */
static void P(standardise)(R *a, R *b, R *c, R *d, R *cs, R *sn) {
    R half = (*a - *d) / 2, bc = MAX(fabs(*b), fabs(*c)) * MIN(fabs(*b), fabs(*c)) * copysign((R)1, *b) * copysign((R)1, *c);
    R size = MAX(fabs(half), MAX(fabs(*b), fabs(*c))), under = size == 0 ? 0 : half / size * half + bc / size;
    *cs = 1;
    *sn = 0;
    if (*c == 0) return;
    if (*b == 0) { /* already triangular, the other way round */
        R first = *a;
        *a = *d;
        *d = first;
        *b = -*c;
        *c = 0;
        *cs = 0;
        *sn = 1;
        return;
    }
    if (under >= 0) {
        R z = half + copysign(sqrt(size) * sqrt(under), half), r = hypot(z, *c), low = *d - bc / z;
        *cs = z / r;
        *sn = *c / r;
        *a = *d + z;
        *d = low;
        *b -= *c;
        *c = 0;
        return;
    }
    if (half == 0) return; /* equal already */
    R sum = *b + *c, r = hypot(sum, 2 * half), middle = *d + half;
    *cs = sqrt((1 + fabs(sum) / r) / 2);
    *sn = -(half / (r * *cs)) * copysign((R)1, sum);
    R aa = *a * *cs + *b * *sn, bb = *b * *cs - *a * *sn, cc = *c * *cs + *d * *sn, dd = *d * *cs - *c * *sn;
    *b = bb * *cs + dd * *sn;
    *c = cc * *cs - aa * *sn;
    *a = *d = middle;
    if (*c == 0 || (*b < 0) != (*c < 0)) return;
    /* Rounding made them real after all, and all but equal. */
    if (*b == 0) {
        R turned = *cs;
        *b = -*c;
        *c = 0;
        *cs = -*sn;
        *sn = turned;
        return;
    }
    R sb = sqrt(fabs(*b)), sc = sqrt(fabs(*c)), p = copysign(sb * sc, *c), by = 1 / sqrt(fabs(*b + *c)), c1 = sb * by, s1 = sc * by;
    *a = middle + p;
    *d = middle - p;
    *b -= *c;
    *c = 0;
    R turned = *cs * c1 - *sn * s1;
    *sn = *cs * s1 + *sn * c1;
    *cs = turned;
}
/* To real Schur form, with blocks of two for complex pairs, by Francis's
 * QR steps with two shifts each. */
FOR_THIS_PROCESSOR
static int P(schur)(dim n, T *h, R *wr, R *wi, T *z, R norm) {
#define H(i, j) h[(i) + (j) * n]
    dim hi = n - 1;
    for (int turn = 0; hi >= 0;) {
        dim l = P(split)(n, h, hi, norm);
        if (l == hi) {
            wr[hi] = H(hi, hi);
            wi[hi] = 0;
            hi--;
            turn = 0;
            continue;
        }
        if (l == hi - 1) {
            R c, s;
            P(standardise)(&H(l, l), &H(l, hi), &H(hi, l), &H(hi, hi), &c, &s);
            for (dim j = hi + 1; j < n; j++) {
                R x = H(l, j), y = H(hi, j);
                H(l, j) = c * x + s * y;
                H(hi, j) = c * y - s * x;
            }
            for (int which = 0; which < 2; which++) {
                T *of = which ? z : h;
                if (of) for (dim i = 0; i < (which ? n : l); i++) {
                    R x = of[i + l * n], y = of[i + hi * n];
                    of[i + l * n] = c * x + s * y;
                    of[i + hi * n] = c * y - s * x;
                }
            }
            wr[l] = H(l, l);
            wr[hi] = H(hi, hi);
            wi[l] = H(hi, l) == 0 ? 0 : sqrt(fabs(H(l, hi))) * sqrt(fabs(H(hi, l)));
            wi[hi] = -wi[l];
            hi -= 2;
            turn = 0;
            continue;
        }
        if (turn++ == 60) return (int)hi + 1;
        R x = H(hi, hi), y = H(hi - 1, hi - 1), w = H(hi, hi - 1) * H(hi - 1, hi);
        if (turn % 10 == 0) { /* unusual shifts, to break a cycle */
            R s = fabs(H(hi, hi - 1)) + fabs(H(hi - 1, hi - 2));
            x = y = H(hi, hi) + (R)0.75 * s;
            w = (R)-0.4375 * s * s;
        }
        /* Start where two small subdiagonal elements in a row allow it. */
        dim m = hi - 2;
        R p, q, r;
        for (;; m--) {
            R d = H(m, m), dx = x - d, dy = y - d;
            p = (dx * dy - w) / H(m + 1, m) + H(m, m + 1);
            q = H(m + 1, m + 1) - d - dx - dy;
            r = H(m + 2, m + 1);
            R size = fabs(p) + fabs(q) + fabs(r);
            if (size > 0) { p /= size; q /= size; r /= size; }
            if (m == l) break;
            if (fabs(H(m, m - 1)) * (fabs(q) + fabs(r)) <=
                EPS * fabs(p) * (fabs(H(m - 1, m - 1)) + fabs(d) + fabs(H(m + 1, m + 1)))) break;
        }
        for (dim i = m + 2; i <= hi; i++) {
            H(i, i - 2) = 0;
            if (i > m + 2) H(i, i - 3) = 0;
        }
        for (dim k = m; k < hi; k++) {
            bool three = k + 2 <= hi;
            if (k > m) { p = H(k, k - 1); q = H(k + 1, k - 1); r = three ? H(k + 2, k - 1) : 0; }
            else if (!three) r = 0;
            T v[2] = {q, r}, beta = p, tau = P(larfg)(3, &beta, v);
            if (tau == 0) continue;
            if (k > m) {
                H(k, k - 1) = beta;
                H(k + 1, k - 1) = 0;
                if (three) H(k + 2, k - 1) = 0;
            } else if (l < m) H(k, k - 1) *= 1 - tau; /* the rest of the column is negligible */
            for (dim j = k; j < n; j++) {
                R sum = tau * (H(k, j) + v[0] * H(k + 1, j) + (three ? v[1] * H(k + 2, j) : 0));
                H(k, j) -= sum;
                H(k + 1, j) -= sum * v[0];
                if (three) H(k + 2, j) -= sum * v[1];
            }
            for (int which = 0; which < 2; which++) {
                T *of = which ? z : h;
                if (!of) continue;
                T *restrict c0 = of + k * n, *restrict c1 = c0 + n, *restrict c2 = c1 + n;
                dim rows = which ? n : MIN(k + 4, hi + 1);
                if (three) for (dim i = 0; i < rows; i++) {
                    R sum = tau * (c0[i] + v[0] * c1[i] + v[1] * c2[i]);
                    c0[i] -= sum;
                    c1[i] -= sum * v[0];
                    c2[i] -= sum * v[1];
                } else for (dim i = 0; i < rows; i++) {
                    R sum = tau * (c0[i] + v[0] * c1[i]);
                    c0[i] -= sum;
                    c1[i] -= sum * v[0];
                }
            }
        }
    }
#undef H
    return 0;
}
#endif

/* The eigenvector x of the Schur form t for its eigenvalue at k (the first
 * of a pair), right or left, by substitution away from k. A left vector is
 * a right one of the transpose, taken from the other end. */
static void P(eigenvector)(dim n, const T *t, dim k, double _Complex value, bool left, double smallest, double _Complex *x) {
#define E(i, j) ((double _Complex)(left ? t[(j) + (i) * n] : t[(i) + (j) * n]))
#if COMPLEX
#define PAIRED(i) false /* row i + 1 belongs with row i */
#else
#define PAIRED(i) ((i) + 1 < n && t[(i) + 1 + (i) * n] != 0)
#endif
    memset(x, 0, (size_t)n * sizeof *x);
    bool pair = PAIRED(k);
    x[k] = 1;
    if (pair) {
        double b = __real__ E(k, k + 1), c = __real__ E(k + 1, k), im = __imag__ value;
        if (fabs(b) >= fabs(c)) x[k + 1] = im / b * 1.0i;
        else { x[k] = im / c * 1.0i; x[k + 1] = 1; }
    }
    dim from = left ? k + (pair ? 2 : 1) : k - 1, end = left ? n : -1, step = left ? 1 : -1;
    for (dim i = from; i != end;) {
        dim low = left ? 0 : i + 1, high = left ? i : k + (pair ? 2 : 1), other = i;
        if (left) { low = k; if (PAIRED(i)) other = i + 1; }
        else if (i > 0 && PAIRED(i - 1)) other = i - 1;
        double most = 0;
        double _Complex r1 = 0, r2 = 0, d1 = E(i, i) - value;
        for (dim j = low; j < high; j++) {
            r1 -= E(i, j) * x[j];
            if (other != i) r2 -= E(other, j) * x[j];
        }
        if (other == i) {
            if (fabs(__real__ d1) + fabs(__imag__ d1) < smallest) d1 = smallest;
            x[i] = r1 / d1;
        } else {
            double _Complex d2 = E(other, other) - value, b = E(i, other), c = E(other, i), det = d1 * d2 - b * c;
            if (fabs(__real__ det) + fabs(__imag__ det) < smallest * smallest) det = smallest * smallest;
            x[i] = (r1 * d2 - b * r2) / det;
            x[other] = (d1 * r2 - c * r1) / det;
        }
        most = fmax(cabs(x[i]), cabs(x[other]));
        if (most > 1e100) for (dim j = 0; j < n; j++) x[j] /= most;
        i = other + step;
    }
    if (left) for (dim i = 0; i < n; i++) x[i] = ~x[i];
#undef E
#undef PAIRED
}

/* Eigenvalues in wr and wi; the right and left eigenvectors of length 1,
 * if asked for, as LAPACK packs them: a real matrix's complex pair is two
 * columns, the real and the imaginary part of the first's vector. */
static int P(geev)(dim n, const T *matrix, dim lda, R *wr, R *wi, T *vl, dim ldvl, T *vr, dim ldvr) {
    if (n <= 0) return 0;
    T *a = NEW(T, n * n), *z = vl || vr ? NEW(T, n * n) : NULL;
    R *scale = NEW(R, n), by = P(scale_for)(n, n, matrix, lda), norm = 0;
    int info = 0;
    if (by == 0) { /* infinities or NaNs */
        for (dim i = 0; i < n; i++) wr[i] = wi[i] = (R)NAN;
        info = (int)n;
        goto done;
    }
    for (dim j = 0; j < n; j++) for (dim i = 0; i < n; i++) a[i + j * n] = matrix[i + j * lda] * by;
    P(balance)(n, a, scale);
    P(hessenberg)(n, a, z);
    for (dim i = 0; i < n * n; i++) norm = MAX(norm, ABS1(a[i]));
    if ((info = P(schur)(n, a, wr, wi, z, norm))) goto done;
    double _Complex *x = NEW(double _Complex, 2 * n), *y = x + n;
    for (dim k = 0; k < n; k++) {
        bool pair = !COMPLEX && wi[k] != 0;
        double _Complex value = wr[k] + wi[k] * 1.0i;
        for (int left = 0; left < 2; left++) {
            T *v = left ? vl : vr;
            dim ldv = left ? ldvl : ldvr;
            if (!v) continue;
            P(eigenvector)(n, a, k, value, left, MAX(EPS * (double)norm, TINY / EPS), x);
            memset(y, 0, (size_t)n * sizeof *y);
            for (dim j = 0; j < n; j++) if (x[j] != 0) for (dim i = 0; i < n; i++) y[i] += z[i + j * n] * x[j];
            double most = 0, length = 0;
            dim largest = 0;
            for (dim i = 0; i < n; i++) {
                if (left) y[i] /= scale[i];
                else y[i] *= scale[i];
                double size = cabs(y[i]);
                if (size > most) { most = size; largest = i; }
            }
            for (dim i = 0; i < n; i++) length += pow(cabs(y[i]) / most, 2);
            length = sqrt(length) * most;
            /* The largest component of a complex vector is real. */
            double _Complex turn = COMPLEX || pair ? ~y[largest] / most / length : 1 / length;
            for (dim i = 0; i < n; i++) {
                double _Complex e = y[i] * turn;
#if COMPLEX
                v[i + k * ldv] = (T)e;
                if (i == largest) IM(v[i + k * ldv]) = 0;
#else
                v[i + k * ldv] = (T)__real__ e;
                if (pair) v[i + (k + 1) * ldv] = i == largest ? 0 : (T)__imag__ e;
#endif
            }
        }
        if (pair) k++;
    }
    free(x);
    for (dim i = 0; i < n; i++) {
        wr[i] /= by;
        wi[i] /= by;
    }
done:
    free(a);
    free(z);
    free(scale);
    return info;
}
