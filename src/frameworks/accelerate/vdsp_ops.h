/* vDSP's vector functions for one precision: T is float or double, V(name)
 * the exported name, S the split complex type. Strides count elements and
 * may be negative; a complex vector's strides count pairs. The order of the
 * operands is Apple's, which puts the subtrahend and the divisor first. */
#define EACH for (vDSP_Stride i = 0; i < (vDSP_Stride)n; i++)
#define A a[i * ia]
#define B b[i * ib]
#define C c[i * ic]
#define OUT d[i * id]
#define VDSP(name, ...) static void F(name)(__VA_ARGS__)
#define IN(x) const T *x, vDSP_Stride i##x

/* ---- element by element ---- */

#define BINARY(name, first, second, value) \
    VDSP(name, IN(first), IN(second), T *c, vDSP_Stride ic, vDSP_Length n) { EACH C = value; } \
    EXPORT(name)
BINARY(vadd, a, b, A + B);
BINARY(vsub, b, a, A - B);
BINARY(vmul, a, b, A * B);
BINARY(vdiv, b, a, A / B);
BINARY(vmax, a, b, MAX(A, B));
BINARY(vmin, a, b, MIN(A, B));
BINARY(vdist, a, b, (T)hypot(A, B));
#undef BINARY
#define WITH_SCALAR(name, value) \
    VDSP(name, IN(a), const T *b, T *c, vDSP_Stride ic, vDSP_Length n) { const T by = *b; EACH C = value; } \
    EXPORT(name)
WITH_SCALAR(vsadd, A + by);
WITH_SCALAR(vsmul, A * by);
WITH_SCALAR(vsdiv, A / by);
WITH_SCALAR(vthr, A >= by ? A : by);
WITH_SCALAR(vthres, A >= by ? A : 0);
#undef WITH_SCALAR
#define UNARY(name, value) \
    VDSP(name, IN(a), T *c, vDSP_Stride ic, vDSP_Length n) { EACH C = value; } \
    EXPORT(name)
UNARY(vabs, (T)fabs(A));
UNARY(vnabs, -(T)fabs(A));
UNARY(vneg, -A);
UNARY(vsq, A * A);
UNARY(vssq, A * (T)fabs(A));
UNARY(vfrac, A - (T)trunc(A));
#undef UNARY
VDSP(svdiv, const T *a, IN(b), T *c, vDSP_Stride ic, vDSP_Length n) { const T over = *a; EACH C = over / B; }
EXPORT(svdiv);
VDSP(vma, IN(a), IN(b), IN(c), T *d, vDSP_Stride id, vDSP_Length n) { EACH OUT = A * B + C; }
EXPORT(vma);
VDSP(vmsb, IN(a), IN(b), IN(c), T *d, vDSP_Stride id, vDSP_Length n) { EACH OUT = A * B - C; }
EXPORT(vmsb);
VDSP(vam, IN(a), IN(b), IN(c), T *d, vDSP_Stride id, vDSP_Length n) { EACH OUT = (A + B) * C; }
EXPORT(vam);
VDSP(vsbm, IN(a), IN(b), IN(c), T *d, vDSP_Stride id, vDSP_Length n) { EACH OUT = (A - B) * C; }
EXPORT(vsbm);
VDSP(vsma, IN(a), const T *b, IN(c), T *d, vDSP_Stride id, vDSP_Length n) { const T by = *b; EACH OUT = A * by + C; }
EXPORT(vsma);
VDSP(vsmsa, IN(a), const T *b, const T *c, T *d, vDSP_Stride id, vDSP_Length n) { const T by = *b, plus = *c; EACH OUT = A * by + plus; }
EXPORT(vsmsa);
VDSP(vasm, IN(a), IN(b), const T *c, T *d, vDSP_Stride id, vDSP_Length n) { const T by = *c; EACH OUT = (A + B) * by; }
EXPORT(vasm);
VDSP(vintb, IN(a), IN(b), const T *c, T *d, vDSP_Stride id, vDSP_Length n) { const T t = *c; EACH OUT = A + t * (B - A); }
EXPORT(vintb);
VDSP(vclip, IN(a), const T *low, const T *high, T *d, vDSP_Stride id, vDSP_Length n) {
    const T least = *low, most = *high;
    EACH OUT = A < least ? least : A > most ? most : A;
}
EXPORT(vclip);

/* ---- filling and moving ---- */

VDSP(vclr, T *c, vDSP_Stride ic, vDSP_Length n) { EACH C = 0; }
EXPORT(vclr);
VDSP(vfill, const T *a, T *c, vDSP_Stride ic, vDSP_Length n) { const T v = *a; EACH C = v; }
EXPORT(vfill);
VDSP(vramp, const T *a, const T *b, T *c, vDSP_Stride ic, vDSP_Length n) { const T from = *a, by = *b; EACH C = from + (T)i * by; }
EXPORT(vramp);
VDSP(vgen, const T *a, const T *b, T *c, vDSP_Stride ic, vDSP_Length n) {
    const T from = *a, by = n > 1 ? (*b - *a) / (T)(n - 1) : 0;
    EACH C = from + (T)i * by;
}
EXPORT(vgen);
VDSP(vrvrs, T *c, vDSP_Stride ic, vDSP_Length n) {
    for (vDSP_Stride i = 0, j = (vDSP_Stride)n - 1; i < j; i++, j--) { T v = C; C = c[j * ic]; c[j * ic] = v; }
}
EXPORT(vrvrs);
VDSP(vswap, T *a, vDSP_Stride ia, T *b, vDSP_Stride ib, vDSP_Length n) { EACH { T v = A; A = B; B = v; } }
EXPORT(vswap);
VDSP(mmov, const T *a, T *c, vDSP_Length columns, vDSP_Length rows, vDSP_Length ta, vDSP_Length tc) {
    for (vDSP_Length r = 0; r < rows; r++) memmove(c + r * tc, a + r * ta, columns * sizeof(T));
}
EXPORT(mmov);

/* ---- one number from a vector ---- */

#define REDUCE(name, start, step, result) \
    VDSP(name, IN(a), T *c, vDSP_Length n) { double s = start; EACH step; *c = (T)(result); } \
    EXPORT(name)
REDUCE(sve, 0, s += A, s);
REDUCE(svemg, 0, s += fabs(A), s);
REDUCE(svesq, 0, s += (double)A * A, s);
REDUCE(svs, 0, s += A * fabs(A), s);
REDUCE(meanv, 0, s += A, n ? s / (double)n : NAN);
REDUCE(meamgv, 0, s += fabs(A), n ? s / (double)n : NAN);
REDUCE(measqv, 0, s += (double)A * A, n ? s / (double)n : NAN);
REDUCE(rmsqv, 0, s += (double)A * A, n ? sqrt(s / (double)n) : NAN);
REDUCE(maxv, -INFINITY, s = A > s ? A : s, s);
REDUCE(minv, INFINITY, s = A < s ? A : s, s);
REDUCE(maxmgv, 0, s = fabs(A) > s ? fabs(A) : s, s);
REDUCE(minmgv, INFINITY, s = fabs(A) < s ? fabs(A) : s, s);
#undef REDUCE
/* Where the extreme is, counted in elements of the array, not of the vector. */
#define FIND(name, value, better, start) \
    VDSP(name, IN(a), T *c, vDSP_Length *at, vDSP_Length n) { \
        T s = start; \
        *at = 0; \
        EACH if ((value) better s) { s = value; *at = (vDSP_Length)(i * ia); } \
        *c = s; \
    } \
    EXPORT(name)
FIND(maxvi, A, >, (T)-INFINITY);
FIND(minvi, A, <, (T)INFINITY);
FIND(maxmgvi, (T)fabs(A), >, -1 + (T)(n == 0));
FIND(minmgvi, (T)fabs(A), <, (T)INFINITY);
#undef FIND
VDSP(dotpr, IN(a), IN(b), T *c, vDSP_Length n) { double s = 0; EACH s += (double)A * B; *c = (T)s; }
EXPORT(dotpr);
VDSP(distancesq, IN(a), IN(b), T *c, vDSP_Length n) { double s = 0; EACH s += (double)(A - B) * (A - B); *c = (T)s; }
EXPORT(distancesq);
/* The standard score of each element; the mean and deviation go out too. */
VDSP(normalize, IN(a), T *c, vDSP_Stride ic, T *mean, T *deviation, vDSP_Length n) {
    double sum = 0, square = 0;
    EACH sum += A;
    sum /= (double)n;
    EACH square += (A - sum) * (A - sum);
    square = sqrt(square / (double)n);
    if (c) EACH C = (T)((A - sum) / square);
    *mean = (T)sum;
    *deviation = (T)square;
}
EXPORT(normalize);

/* ---- filters and matrices ---- */

/* Correlation, or convolution when the filter is given from its end with a
 * negative stride. a holds n + p - 1 elements. */
VDSP(conv, IN(a), IN(b), T *c, vDSP_Stride ic, vDSP_Length n, vDSP_Length p) {
    EACH {
        double s = 0;
        for (vDSP_Stride k = 0; k < (vDSP_Stride)p; k++) s += (double)a[(i + k) * ia] * b[k * ib];
        C = (T)s;
    }
}
EXPORT(conv);
/* A second order section. The first two elements of a and c are the state
 * from before; n results follow them. */
VDSP(deq22, IN(a), const T *b, T *c, vDSP_Stride ic, vDSP_Length n) {
    for (vDSP_Stride i = 2; i < (vDSP_Stride)n + 2; i++)
        C = A * b[0] + a[(i - 1) * ia] * b[1] + a[(i - 2) * ia] * b[2] - c[(i - 1) * ic] * b[3] - c[(i - 2) * ic] * b[4];
}
EXPORT(deq22);
/* Every 'by'th result of a filter of p coefficients. */
VDSP(desamp, const T *a, vDSP_Stride by, const T *b, T *c, vDSP_Length n, vDSP_Length p) {
    EACH {
        double s = 0;
        for (vDSP_Length k = 0; k < p; k++) s += (double)a[i * by + (vDSP_Stride)k] * b[k];
        c[i] = (T)s;
    }
}
EXPORT(desamp);
/* C = A B, all by rows: m by p times p by n. */
VDSP(mmul, IN(a), IN(b), T *c, vDSP_Stride ic, vDSP_Length m, vDSP_Length n, vDSP_Length p) {
    for (vDSP_Length r = 0; r < m; r++)
        for (vDSP_Length k = 0; k < n; k++) {
            double s = 0;
            for (vDSP_Length l = 0; l < p; l++) s += (double)a[(vDSP_Stride)(r * p + l) * ia] * b[(vDSP_Stride)(l * n + k) * ib];
            c[(vDSP_Stride)(r * n + k) * ic] = (T)s;
        }
}
EXPORT(mmul);
VDSP(mtrans, IN(a), T *c, vDSP_Stride ic, vDSP_Length m, vDSP_Length n) {
    T *whole = malloc(m * n * sizeof(T)); /* a may be c */
    if (!whole) return;
    for (vDSP_Length r = 0; r < m; r++) for (vDSP_Length k = 0; k < n; k++) whole[r * n + k] = a[(vDSP_Stride)(k * m + r) * ia];
    for (vDSP_Length k = 0; k < m * n; k++) c[(vDSP_Stride)k * ic] = whole[k];
    free(whole);
}
EXPORT(mtrans);
/* Windows. HALF_WINDOW (1) stops at the middle; HANN_NORM (2) scales by the
 * window's mean square. */
#define WINDOW(name, value, norm) \
    VDSP(name, T *c, vDSP_Length n, int flag) { \
        double scale = norm; \
        for (vDSP_Length i = 0; i < (flag & 1 ? (n + 1) / 2 : n); i++) { \
            double x = 2 * M_PI * (double)i / (double)n; \
            c[i] = (T)(scale * (value)); \
        } \
    } \
    EXPORT(name)
WINDOW(hann_window, 0.5 * (1 - cos(x)), flag & 2 ? 1.6329931618554521 /* sqrt(8 / 3) */ : 1);
WINDOW(hamm_window, 0.54 - 0.46 * cos(x), 1);
WINDOW(blkman_window, 0.42 - 0.5 * cos(x) + 0.08 * cos(2 * x), 1);
#undef WINDOW
/* Decibels relative to *b; flag 1 for amplitudes, 0 for powers. */
VDSP(vdbcon, IN(a), const T *b, T *c, vDSP_Stride ic, vDSP_Length n, unsigned flag) {
    const double zero = *b, by = flag ? 20 : 10;
    EACH C = (T)(by * log10(A / zero));
}
EXPORT(vdbcon);

/* ---- split complex vectors ---- */

#define ZR(z, stride) (z)->realp[i * (stride)]
#define ZI(z, stride) (z)->imagp[i * (stride)]
VDSP(zvmul, const S *a, vDSP_Stride ia, const S *b, vDSP_Stride ib, const S *c, vDSP_Stride ic, vDSP_Length n, int conjugate) {
    const T sign = conjugate < 0 ? -1 : 1; /* of a's imaginary part */
    EACH {
        T ar = ZR(a, ia), ai = sign * ZI(a, ia), br = ZR(b, ib), bi = ZI(b, ib);
        ZR(c, ic) = ar * br - ai * bi;
        ZI(c, ic) = ar * bi + ai * br;
    }
}
EXPORT(zvmul);
/* conj(a) b + c */
VDSP(zvcma, const S *a, vDSP_Stride ia, const S *b, vDSP_Stride ib, const S *c, vDSP_Stride ic, const S *d, vDSP_Stride id, vDSP_Length n) {
    EACH {
        T ar = ZR(a, ia), ai = ZI(a, ia), br = ZR(b, ib), bi = ZI(b, ib), cr = ZR(c, ic), ci = ZI(c, ic);
        ZR(d, id) = ar * br + ai * bi + cr;
        ZI(d, id) = ar * bi - ai * br + ci;
    }
}
EXPORT(zvcma);
VDSP(zvadd, const S *a, vDSP_Stride ia, const S *b, vDSP_Stride ib, const S *c, vDSP_Stride ic, vDSP_Length n) {
    EACH {
        ZR(c, ic) = ZR(a, ia) + ZR(b, ib);
        ZI(c, ic) = ZI(a, ia) + ZI(b, ib);
    }
}
EXPORT(zvadd);
VDSP(zvmov, const S *a, vDSP_Stride ia, const S *c, vDSP_Stride ic, vDSP_Length n) {
    EACH {
        ZR(c, ic) = ZR(a, ia);
        ZI(c, ic) = ZI(a, ia);
    }
}
EXPORT(zvmov);
VDSP(zvconj, const S *a, vDSP_Stride ia, const S *c, vDSP_Stride ic, vDSP_Length n) {
    EACH {
        ZR(c, ic) = ZR(a, ia);
        ZI(c, ic) = -ZI(a, ia);
    }
}
EXPORT(zvconj);
VDSP(zvabs, const S *a, vDSP_Stride ia, T *c, vDSP_Stride ic, vDSP_Length n) { EACH C = (T)hypot(ZR(a, ia), ZI(a, ia)); }
EXPORT(zvabs);
VDSP(zvphas, const S *a, vDSP_Stride ia, T *c, vDSP_Stride ic, vDSP_Length n) { EACH C = (T)atan2(ZI(a, ia), ZR(a, ia)); }
EXPORT(zvphas);
VDSP(zvmags, const S *a, vDSP_Stride ia, T *c, vDSP_Stride ic, vDSP_Length n) {
    EACH C = ZR(a, ia) * ZR(a, ia) + ZI(a, ia) * ZI(a, ia);
}
EXPORT(zvmags);
VDSP(zvma, const S *a, vDSP_Stride ia, const S *b, vDSP_Stride ib, const S *c, vDSP_Stride ic, const S *d, vDSP_Stride id, vDSP_Length n) {
    EACH {
        T ar = ZR(a, ia), ai = ZI(a, ia), br = ZR(b, ib), bi = ZI(b, ib), cr = ZR(c, ic), ci = ZI(c, ic);
        ZR(d, id) = ar * br - ai * bi + cr;
        ZI(d, id) = ar * bi + ai * br + ci;
    }
}
EXPORT(zvma);
VDSP(zvzsml, const S *a, vDSP_Stride ia, const S *b, const S *c, vDSP_Stride ic, vDSP_Length n) {
    const T br = *b->realp, bi = *b->imagp;
    EACH {
        T ar = ZR(a, ia), ai = ZI(a, ia);
        ZR(c, ic) = ar * br - ai * bi;
        ZI(c, ic) = ar * bi + ai * br;
    }
}
EXPORT(zvzsml);
#undef EACH
#undef A
#undef B
#undef C
#undef OUT
#undef VDSP
#undef IN
#undef ZR
#undef ZI
