/* Accelerate's BLAS, in four scalar types: every combination of order,
 * side, triangle and transposition against sums written out. */
#ifndef KIND
#include "darwin.h"
double fabs(double);
float cblas_sdot(int, const float *, int, const float *, int);
double cblas_ddot(int, const double *, int, const double *, int);
double cblas_dsdot(int, const float *, int, const float *, int);
float cblas_scnrm2(int, const void *, int);
double cblas_dznrm2(int, const void *, int), cblas_dnrm2(int, const double *, int);
int cblas_idamax(int, const double *, int), idamax_(const int *, const double *, const int *);
void cblas_drotg(double *, double *, double *, double *);
void cblas_drot(int, double *, int, double *, int, double, double);
void catlas_daxpby(int, double, const double *, int, double, double *, int);
enum { ROW = 101, COL = 102, N = 111, TR = 112, CT = 113, UP = 121, LO = 122, NONUNIT = 131, UNIT = 132, LEFT = 141, RIGHT = 142 };
static unsigned long seed = 1;
static volatile double zero_;
static double number(void) {
    seed = seed * 6364136223846793005ul + 1442695040888963407ul;
    return (double)(seed >> 40) / (1 << 23) - 1;
}

#define KIND 1
#include "accelerate_blas.c"
#undef KIND
#define KIND 2
#include "accelerate_blas.c"
#undef KIND
#define KIND 3
#include "accelerate_blas.c"
#undef KIND
#define KIND 4
#include "accelerate_blas.c"

int main(void) {
    s_test();
    d_test();
    c_test();
    z_test();
    double x[] = {3, -8, 1}, y[] = {1, 2, 3}, big[] = {3e200, 4e200}, small[] = {3e-200, 4e-200}, a = 3, b = 4, c, s;
    int three = 3, one = 1;
    CHECK(cblas_ddot(3, x, 1, y, -1) == 9 - 16 + 1);
    CHECK(cblas_idamax(3, x, 1) == 1 && idamax_(&three, x, &one) == 2);
    CHECK(fabs(cblas_dnrm2(2, big, 1) / 5e200 - 1) < 1e-15 && fabs(cblas_dnrm2(2, small, 1) / 5e-200 - 1) < 1e-15);
    CHECK(cblas_dnrm2(0, big, 1) == 0);
    cblas_drotg(&a, &b, &c, &s);
    CHECK(fabs(a - 5) < 1e-15 && fabs(c - 0.6) < 1e-15 && fabs(s - 0.8) < 1e-15);
    double p = 3, q = 4;
    cblas_drot(1, &p, 1, &q, 1, c, s);
    CHECK(fabs(p - 5) < 1e-15 && fabs(q) < 1e-15);
    catlas_daxpby(3, 2, x, 1, 10, y, 1);
    CHECK(y[0] == 16 && y[1] == 4 && y[2] == 32);
    puts("accelerate blas ok");
    return 0;
}
#else
#include "scalar.h"
void CBLAS(gemm)(int, int, int, int, int, int, ARG, const T *, int, const T *, int, ARG, T *, int);
void CBLAS(gemv)(int, int, int, int, ARG, const T *, int, const T *, int, ARG, T *, int);
void CBLAS(symm)(int, int, int, int, int, ARG, const T *, int, const T *, int, ARG, T *, int);
void CBLAS(syrk)(int, int, int, int, int, ARG, const T *, int, ARG, T *, int);
void CBLAS(syr2k)(int, int, int, int, int, ARG, const T *, int, const T *, int, ARG, T *, int);
void CBLAS(trsm)(int, int, int, int, int, int, int, ARG, const T *, int, T *, int);
void CBLAS(trmm)(int, int, int, int, int, int, int, ARG, const T *, int, T *, int);
void CBLAS(trsv)(int, int, int, int, int, const T *, int, T *, int);
void CBLAS(trmv)(int, int, int, int, int, const T *, int, T *, int);
void CBLAS(axpy)(int, ARG, const T *, int, T *, int);
int FORTRAN(copy)(const int *, const T *, const int *, T *, const int *);
int FORTRAN(gemm)(const char *, const char *, const int *, const int *, const int *, const T *, const T *, const int *, const T *, const int *,
                  const T *, T *, const int *);
#if COMPLEX
void CBLAS(hemm)(int, int, int, int, int, ARG, const T *, int, const T *, int, ARG, T *, int);
void CBLAS(herk)(int, int, int, int, int, R, const T *, int, R, T *, int);
void CBLAS(her2k)(int, int, int, int, int, ARG, const T *, int, const T *, int, R, T *, int);
void CBLAS(hemv)(int, int, int, ARG, const T *, int, const T *, int, ARG, T *, int);
void CBLAS(her)(int, int, int, R, const T *, int, T *, int);
void CBLAS(her2)(int, int, int, ARG, const T *, int, const T *, int, T *, int);
void CBLAS(gerc)(int, int, int, ARG, const T *, int, const T *, int, T *, int);
void CBLAS(dotc_sub)(int, const T *, int, const T *, int, T *);
void CBLAS(dotu_sub)(int, const T *, int, const T *, int, T *);
#endif
static T FN(any)(void) {
    T v;
    __real__ v = (R)number();
#if COMPLEX
    __imag__ v = (R)number();
#endif
    return v;
}
static double FN(size)(T v) { return fabs(__real__ v) + fabs(__imag__ v); }
enum { FN(M) = 90 }; /* the leading dimension of everything here */
#define M_ FN(M)
static T FN(a)[M_ * M_], FN(b)[M_ * M_], FN(c)[M_ * M_], FN(was)[M_ * M_];
/* Element (i, j) as the call sees it. */
#undef AT
#define AT(x, order, i, j) x[(order) == COL ? (i) + (j) * M_ : (j) + (i) * M_]
static T FN(op)(const T *x, int order, int trans, int i, int j) {
    return trans == N ? AT(x, order, i, j) : trans == TR ? AT(x, order, j, i) : CONJ(AT(x, order, j, i));
}
static T FN(symmetric)(const T *x, int order, int uplo, int herm, int i, int j) {
    if ((uplo == UP) == (i <= j) || i == j) {
        T v = AT(x, order, i, j);
        if (herm && i == j) v = REAL_PART(v);
        return v;
    }
    return herm ? CONJ(AT(x, order, j, i)) : AT(x, order, j, i);
}
static T FN(triangle)(const T *x, int order, int uplo, int trans, int diag, int i, int j) {
    int si = trans == N ? i : j, sj = trans == N ? j : i;
    if (i == j && diag == UNIT) return 1;
    if ((uplo == UP) ? si > sj : si < sj) return 0;
    return FN(op)(x, order, trans, i, j);
}
static void FN(fill)(void) {
    for (int i = 0; i < M_ * M_; i++) {
        FN(a)[i] = FN(any)();
        FN(b)[i] = FN(any)();
        FN(was)[i] = FN(c)[i] = FN(any)();
    }
}

static void FN(test)(void) {
    static const int sizes[][3] = {{1, 1, 1}, {3, 5, 2}, {17, 9, 33}, {40, 70, 81}, {0, 3, 2}, {4, 4, 0}};
    static const int ops[] = {N, TR, CT};
    T alpha = FN(any)(), beta = FN(any)();
    double loose = EPS * 1000;
#define EACH_ORDER for (int o = 0, order = ROW; o < 2; o++, order = COL)
#define SAME(x, order, i, j, want) CHECK(FN(size)(AT(x, order, i, j) - (want)) < loose)
    EACH_ORDER for (int s = 0; s < 6; s++) for (int ta = 0; ta < 3; ta++) for (int tb = 0; tb < 3; tb++) {
        int m = sizes[s][0], n = sizes[s][1], k = sizes[s][2];
        FN(fill)();
        CBLAS(gemm)(order, ops[ta], ops[tb], m, n, k, PASS(alpha), FN(a), M_, FN(b), M_, PASS(beta), FN(c), M_);
        for (int i = 0; i < m + 1; i++) for (int j = 0; j < n + 1; j++) {
            T sum = 0;
            for (int l = 0; l < k; l++) sum += FN(op)(FN(a), order, ops[ta], i, l) * FN(op)(FN(b), order, ops[tb], l, j);
            /* Beyond the matrix nothing is written. */
            SAME(FN(c), order, i, j, i < m && j < n ? alpha * sum + beta * AT(FN(was), order, i, j) : AT(FN(was), order, i, j));
        }
    }
    int m = 37, n = 41;
    EACH_ORDER for (int side = LEFT; side <= RIGHT; side++) for (int uplo = UP; uplo <= LO; uplo++) for (int herm = 0; herm <= COMPLEX; herm++) {
        FN(fill)();
#if COMPLEX
        (herm ? CBLAS(hemm) : CBLAS(symm))(order, side, uplo, m, n, PASS(alpha), FN(a), M_, FN(b), M_, PASS(beta), FN(c), M_);
#else
        CBLAS(symm)(order, side, uplo, m, n, PASS(alpha), FN(a), M_, FN(b), M_, PASS(beta), FN(c), M_);
#endif
        for (int i = 0; i < m; i++) for (int j = 0; j < n; j++) {
            T sum = 0;
            if (side == LEFT) for (int l = 0; l < m; l++) sum += FN(symmetric)(FN(a), order, uplo, herm, i, l) * AT(FN(b), order, l, j);
            else for (int l = 0; l < n; l++) sum += AT(FN(b), order, i, l) * FN(symmetric)(FN(a), order, uplo, herm, l, j);
            SAME(FN(c), order, i, j, alpha * sum + beta * AT(FN(was), order, i, j));
        }
    }
    n = 61;
    int k = 23;
    EACH_ORDER for (int uplo = UP; uplo <= LO; uplo++) for (int trans = 0; trans < 2; trans++) for (int herm = 0; herm <= COMPLEX; herm++)
        for (int two = 0; two < 2; two++) {
            int adjoint = herm ? CT : TR, ta = trans ? adjoint : N, tb = trans ? N : adjoint;
            T by = alpha, keep = beta;
            FN(fill)();
            if (herm) {
                keep = REAL_PART(keep);
                if (!two) by = REAL_PART(by);
            }
#if COMPLEX
            if (herm && two) CBLAS(her2k)(order, uplo, ta == N ? N : CT, n, k, &by, FN(a), M_, FN(b), M_, __real__ keep, FN(c), M_);
            else if (herm) CBLAS(herk)(order, uplo, ta == N ? N : CT, n, k, __real__ by, FN(a), M_, __real__ keep, FN(c), M_);
            else
#endif
            if (two) CBLAS(syr2k)(order, uplo, ta, n, k, PASS(by), FN(a), M_, FN(b), M_, PASS(keep), FN(c), M_);
            else CBLAS(syrk)(order, uplo, ta, n, k, PASS(by), FN(a), M_, PASS(keep), FN(c), M_);
            for (int i = 0; i < n; i++) for (int j = 0; j < n; j++) {
                T old = AT(FN(was), order, i, j), sum = 0;
                if (uplo == UP ? i > j : i < j) { SAME(FN(c), order, i, j, old); continue; }
                if (herm && i == j) old = REAL_PART(old);
                for (int l = 0; l < k; l++) {
                    sum += by * FN(op)(FN(a), order, ta, i, l) * FN(op)(two ? FN(b) : FN(a), order, tb, l, j);
                    if (two) sum += (herm ? CONJ(by) : by) * FN(op)(FN(b), order, ta, i, l) * FN(op)(FN(a), order, tb, l, j);
                }
                SAME(FN(c), order, i, j, sum + keep * old);
            }
        }
    m = 45;
    n = 39;
    EACH_ORDER for (int side = LEFT; side <= RIGHT; side++) for (int uplo = UP; uplo <= LO; uplo++) for (int t = 0; t < 3; t++)
        for (int diag = NONUNIT; diag <= UNIT; diag++) {
            FN(fill)();
            for (int i = 0; i < M_; i++) for (int j = 0; j < M_; j++) AT(FN(a), order, i, j) = AT(FN(a), order, i, j) / 40 + (i == j ? 2 : 0);
            CBLAS(trmm)(order, side, uplo, ops[t], diag, m, n, PASS(alpha), FN(a), M_, FN(c), M_);
            for (int i = 0; i < m; i++) for (int j = 0; j < n; j++) {
                T sum = 0;
                if (side == LEFT) for (int l = 0; l < m; l++) sum += FN(triangle)(FN(a), order, uplo, ops[t], diag, i, l) * AT(FN(was), order, l, j);
                else for (int l = 0; l < n; l++) sum += AT(FN(was), order, i, l) * FN(triangle)(FN(a), order, uplo, ops[t], diag, l, j);
                SAME(FN(c), order, i, j, alpha * sum);
            }
            T back = 1 / alpha;
            CBLAS(trsm)(order, side, uplo, ops[t], diag, m, n, PASS(back), FN(a), M_, FN(c), M_);
            for (int i = 0; i < m; i++) for (int j = 0; j < n; j++) SAME(FN(c), order, i, j, AT(FN(was), order, i, j));
            if (side == RIGHT) continue;
            /* The same with a vector, forwards and backwards. */
            for (int inc = -2; inc <= 1; inc += 3) {
                T x[2 * 45], y[2 * 45];
                for (int i = 0; i < 2 * m; i++) y[i] = x[i] = FN(any)();
#define X(v, i) v[inc > 0 ? (i) * inc : (m - 1 - (i)) * -inc]
                CBLAS(trmv)(order, uplo, ops[t], diag, m, FN(a), M_, x, inc);
                for (int i = 0; i < m; i++) {
                    T sum = 0;
                    for (int l = 0; l < m; l++) sum += FN(triangle)(FN(a), order, uplo, ops[t], diag, i, l) * X(y, l);
                    CHECK(FN(size)(X(x, i) - sum) < loose);
                }
                CBLAS(trsv)(order, uplo, ops[t], diag, m, FN(a), M_, x, inc);
                for (int i = 0; i < m; i++) CHECK(FN(size)(X(x, i) - X(y, i)) < loose);
#undef X
            }
        }
    EACH_ORDER for (int t = 0; t < 3; t++) {
        T x[80], y[80], z[80];
        FN(fill)();
        for (int i = 0; i < 80; i++) { x[i] = FN(any)(); z[i] = y[i] = FN(any)(); }
        int rows = ops[t] == N ? 20 : 30, columns = 50 - rows;
        CBLAS(gemv)(order, ops[t], 20, 30, PASS(alpha), FN(a), M_, x, 2, PASS(beta), y, -1);
        for (int i = 0; i < rows; i++) {
            T sum = 0;
            for (int l = 0; l < columns; l++) sum += FN(op)(FN(a), order, ops[t], i, l) * x[2 * l];
            CHECK(FN(size)(y[rows - 1 - i] - (alpha * sum + beta * z[rows - 1 - i])) < loose);
        }
#if COMPLEX
        int uplo = t ? UP : LO;
        CBLAS(hemv)(order, uplo, 30, &alpha, FN(a), M_, x, 1, &beta, z, 1);
        CBLAS(gemv)(order, ops[t], 20, 30, &beta, FN(a), M_, x, 2, &alpha, y, -1); /* z was y's old value */
        CBLAS(her)(order, uplo, 30, 2, x, 1, FN(c), M_);
        CBLAS(her2)(order, uplo, 30, &alpha, x, 1, z, 1, FN(c), M_);
        CBLAS(gerc)(order, 20, 30, &alpha, x, 1, z, 2, FN(b), M_);
        T sum = 0;
        for (int l = 0; l < 30; l++) sum += FN(symmetric)(FN(a), order, uplo, 1, 7, l) * x[l];
        (void)sum;
        int i = uplo == UP ? 3 : 19, j = uplo == UP ? 19 : 3;
        SAME(FN(c), order, i, j, AT(FN(was), order, i, j) + 2 * x[i] * ~x[j] + alpha * x[i] * ~z[j] + ~alpha * z[i] * ~x[j]);
        SAME(FN(c), order, j, i, AT(FN(was), order, j, i));
        T before[1];
        CBLAS(dotc_sub)(30, x, 1, z, 1, before);
        T want = 0, plain = 0;
        for (int l = 0; l < 30; l++) { want += ~x[l] * z[l]; plain += x[l] * z[29 - l]; }
        CHECK(FN(size)(*before - want) < loose);
        CBLAS(dotu_sub)(30, x, 1, z, -1, before);
        CHECK(FN(size)(*before - plain) < loose);
        CBLAS(hemv)(order, uplo, 30, &alpha, FN(a), M_, x, 1, &beta, y, 1);
        for (int r = 0; r < 30; r++) z[r] = y[r];
        T zero = 0, one = 1;
        CBLAS(hemv)(order, uplo, 30, &one, FN(a), M_, x, 1, &zero, z, 1);
        CHECK(FN(size)(z[7] - sum) < loose);
#endif
    }
    T x[] = {1, 2, 3}, y[3] = {0}, two = 2;
    int three = 3, one = 1, back = -1;
    FORTRAN(copy)(&three, x, &one, y, &back);
    CHECK(y[0] == 3 && y[2] == 1);
    CBLAS(axpy)(3, PASS(two), x, 1, y, 1);
    CHECK(y[0] == 5 && y[1] == 6 && y[2] == 7);
    T p[4] = {1, 2, 3, 4}, q[4] = {5, 6, 7, 8}, r[4], zero = 0, unit = 1;
    r[0] = r[1] = r[2] = r[3] = (R)(0.0 / zero_); /* a zero beta ignores what was there */
    int order2 = 2;
    FORTRAN(gemm)("n", "T", &order2, &order2, &order2, &unit, p, &order2, q, &order2, &zero, r, &order2);
    CHECK(r[0] == 1 * 5 + 3 * 7 && r[1] == 2 * 5 + 4 * 7 && r[2] == 1 * 6 + 3 * 8);
}
#undef M_
#undef EACH_ORDER
#undef SAME
#endif
