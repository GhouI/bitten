/* Accelerate's LAPACK, in four scalar types: factorisations are multiplied
 * out again and compared with what went in, over square, tall, wide, rank
 * deficient and badly scaled matrices, with padding between the columns. */
#ifndef KIND
#include "darwin.h"
double fabs(double), sqrt(double);
static unsigned long seed = 7;
static double number(void) {
    seed = seed * 6364136223846793005ul + 1442695040888963407ul;
    return (double)(seed >> 40) / (1 << 23) - 1;
}
#define KIND 1
#include "accelerate_lapack.c"
#undef KIND
#define KIND 2
#include "accelerate_lapack.c"
#undef KIND
#define KIND 3
#include "accelerate_lapack.c"
#undef KIND
#define KIND 4
#include "accelerate_lapack.c"

int main(void) {
    s_test();
    d_test();
    c_test();
    z_test();
    puts("accelerate lapack ok");
    return 0;
}
#else
#include "scalar.h"
#undef RWORK
#undef RSIZE
#if COMPLEX
#define RWORK(...) , ##__VA_ARGS__
#else
#define RWORK(...)
#endif
void CBLAS(gemm)(int, int, int, int, int, int, ARG, const T *, int, const T *, int, ARG, T *, int);
int FORTRAN(getrf)(const int *, const int *, T *, const int *, int *, int *);
int FORTRAN(getri)(const int *, T *, const int *, const int *, T *, const int *, int *);
int FORTRAN(getrs)(const char *, const int *, const int *, const T *, const int *, const int *, T *, const int *, int *);
int FORTRAN(gesv)(const int *, const int *, T *, const int *, int *, T *, const int *, int *);
int FORTRAN(potrf)(const char *, const int *, T *, const int *, int *);
int FORTRAN(potri)(const char *, const int *, T *, const int *, int *);
int FORTRAN(posv)(const char *, const int *, const int *, T *, const int *, T *, const int *, int *);
int FORTRAN(trtri)(const char *, const char *, const int *, T *, const int *, int *);
int FORTRAN(geqrf)(const int *, const int *, T *, const int *, T *, T *, const int *, int *);
int FORTRAN(gelqf)(const int *, const int *, T *, const int *, T *, T *, const int *, int *);
int OR(gqr)(const int *, const int *, const int *, T *, const int *, const T *, T *, const int *, int *);
int OR(glq)(const int *, const int *, const int *, T *, const int *, const T *, T *, const int *, int *);
int OR(mqr)(const char *, const char *, const int *, const int *, const int *, const T *, const int *, const T *, T *, const int *, T *,
            const int *, int *);
int FORTRAN(gels)(const char *, const int *, const int *, const int *, T *, const int *, T *, const int *, T *, const int *, int *);
int FORTRAN(gelsd)(const int *, const int *, const int *, T *, const int *, T *, const int *, R *, const R *, int *, T *, const int *
                   RWORK(R *), int *, int *);
int FORTRAN(gesdd)(const char *, const int *, const int *, T *, const int *, R *, T *, const int *, T *, const int *, T *, const int *
                   RWORK(R *), int *, int *);
int FORTRAN(gesvd)(const char *, const char *, const int *, const int *, T *, const int *, R *, T *, const int *, T *, const int *, T *,
                   const int * RWORK(R *), int *);
int SY(evd)(const char *, const char *, const int *, T *, const int *, R *, T *, const int * RWORK(R *, const int *), int *, const int *, int *);
#if COMPLEX
int FORTRAN(geev)(const char *, const char *, const int *, T *, const int *, T *, T *, const int *, T *, const int *, T *, const int *, R *, int *);
#else
int FORTRAN(geev)(const char *, const char *, const int *, T *, const int *, R *, R *, T *, const int *, T *, const int *, T *, const int *, int *);
#endif

enum { FN(L) = 130, FN(ROOM) = 200000 };
#undef L_
#undef ROOM_
#define L_ FN(L)
#define ROOM_ FN(ROOM)
typedef T FN(matrix)[L_ * L_];
static FN(matrix) FN(a), FN(f), FN(q), FN(r), FN(v), FN(p);
static T FN(work)[ROOM_];
static R FN(rwork)[ROOM_], FN(s)[L_];
static int FN(iwork)[20 * L_];
static const int FN(ld) = L_, FN(lwork) = ROOM_, FN(liwork) = 20 * L_, FN(query) = -1;
static double FN(size)(T v) { return fabs(__real__ v) + fabs(__imag__ v); }
static T FN(any)(void) {
    T v = (R)number();
#if COMPLEX
    v += (R)number() * (T)1.0i;
#endif
    return v;
}
static void FN(copy)(const T *from, T *to) { for (int i = 0; i < L_ * L_; i++) to[i] = from[i]; }
/* A random matrix of a given rank, in what is otherwise filled with a mark. */
static void FN(random)(T *a, int m, int n, int rank) {
    for (int i = 0; i < L_ * L_; i++) a[i] = 77;
    for (int j = 0; j < n; j++) for (int i = 0; i < m; i++) a[i + j * L_] = rank ? FN(any)() : 0;
    for (int j = rank; j < n; j++) for (int i = 0; i < m; i++) {
        T sum = 0;
        for (int k = 0; k < rank; k++) sum += a[i + k * L_] * (R)(((j * 7 + k * 3) % 5) - 2);
        a[i + j * L_] = sum;
    }
}
static void FN(product)(char ta, char tb, int m, int n, int k, const T *a, const T *b, T *c) {
    T one = 1, zero = 0;
    CBLAS(gemm)(102, ta == 'N' ? 111 : 113, tb == 'N' ? 111 : 113, m, n, k, PASS(one), a, L_, b, L_, PASS(zero), c, L_);
}
static double FN(distance)(int m, int n, const T *a, const T *b) {
    double most = 0;
    for (int j = 0; j < n; j++) for (int i = 0; i < m; i++) {
        double d = FN(size)(a[i + j * L_] - (b ? b[i + j * L_] : i == j));
        if (!(d <= most)) most = d;
    }
    return most;
}
/* How far q's n columns of m, or its m rows of n, are from orthonormal. */
static double FN(skew)(int m, int n, const T *q) {
    static FN(matrix) g;
    if (m >= n) FN(product)('C', 'N', n, n, m, q, q, g);
    else FN(product)('N', 'C', m, m, n, q, q, g);
    return FN(distance)(m < n ? m : n, m < n ? m : n, g, 0);
}
static int FN(marked)(const T *a, int m, int n) { /* nothing written past the columns */
    for (int j = 0; j < n; j++) for (int i = m; i < L_; i++) if (a[i + j * L_] != 77) return 0;
    return 1;
}

static void FN(solving)(int n) {
    int info, ipiv[L_], nrhs = 3;
    double loose = EPS * 4000 * (n + 1);
    FN(random)(FN(a), n, n, n);
    FN(copy)(FN(a), FN(f));
    FN(random)(FN(q), n, nrhs, nrhs); /* the solution */
    FN(product)('N', 'N', n, nrhs, n, FN(a), FN(q), FN(r));
    FORTRAN(gesv)(&n, &nrhs, FN(f), &FN(ld), ipiv, FN(r), &FN(ld), &info);
    CHECK(info == 0 && FN(marked)(FN(f), n, n));
    FN(product)('N', 'N', n, nrhs, n, FN(a), FN(q), FN(p));
    FN(product)('N', 'N', n, nrhs, n, FN(a), FN(r), FN(v));
    CHECK(FN(distance)(n, nrhs, FN(v), FN(p)) < loose);
    FN(product)('C', 'N', n, nrhs, n, FN(a), FN(q), FN(r));
    FN(copy)(FN(r), FN(p));
    FORTRAN(getrs)(COMPLEX ? "C" : "T", &n, &nrhs, FN(f), &FN(ld), ipiv, FN(r), &FN(ld), &info);
    FN(product)('C', 'N', n, nrhs, n, FN(a), FN(r), FN(v));
    CHECK(info == 0 && FN(distance)(n, nrhs, FN(v), FN(p)) < loose);

    /* A A' is positive definite. */
    for (int i = 0; i < n; i++) FN(a)[i + i * L_] += 4; /* and well conditioned */
    FN(product)('N', 'C', n, n, n, FN(a), FN(a), FN(p));
    for (int lower = 0; lower < 2; lower++) {
        const char *uplo = lower ? "L" : "U";
        FN(copy)(FN(p), FN(f));
        for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) if (lower ? i < j : i > j) FN(f)[i + j * L_] = 55;
        FORTRAN(potrf)(uplo, &n, FN(f), &FN(ld), &info);
        CHECK(info == 0);
        FN(copy)(FN(f), FN(q));
        for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) if (lower ? i < j : i > j) {
            CHECK(FN(f)[i + j * L_] == 55);
            FN(q)[i + j * L_] = 0;
        }
        FN(product)(lower ? 'N' : 'C', lower ? 'C' : 'N', n, n, n, FN(q), FN(q), FN(r));
        CHECK(FN(distance)(n, n, FN(r), FN(p)) < loose * (n + 1));
        FORTRAN(potri)(uplo, &n, FN(f), &FN(ld), &info);
        for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) if (lower ? i < j : i > j) FN(f)[i + j * L_] = CONJ(FN(f)[j + i * L_]);
        FN(product)('N', 'N', n, n, n, FN(p), FN(f), FN(r));
        CHECK(info == 0 && FN(distance)(n, n, FN(r), 0) < loose * (n + 1));
        FORTRAN(trtri)(uplo, "N", &n, FN(q), &FN(ld), &info);
        CHECK(info == 0);
    }
    if (n > 3) { /* what cannot be factored says where */
        FN(p)[2 + 2 * L_] = -1;
        FORTRAN(potrf)("L", &n, FN(p), &FN(ld), &info);
        CHECK(info == 3);
        FN(random)(FN(a), n, n, n);
        for (int i = 0; i < n; i++) FN(a)[i + L_] = 0;
        FORTRAN(getrf)(&n, &n, FN(a), &FN(ld), ipiv, &info);
        CHECK(info == 2);
        FORTRAN(getri)(&n, FN(a), &FN(ld), ipiv, FN(work), &FN(lwork), &info);
        CHECK(info == 2);
    }
}

static void FN(orthogonal)(int m, int n) {
    int info, k = m < n ? m : n, ipiv[L_];
    double loose = EPS * 60 * (m + n + 1);
    T tau[L_];
    /* P L U */
    FN(random)(FN(a), m, n, n);
    FN(copy)(FN(a), FN(f));
    FORTRAN(getrf)(&m, &n, FN(f), &FN(ld), ipiv, &info);
    CHECK(info == 0);
    for (int j = 0; j < L_; j++) for (int i = 0; i < L_; i++) {
        FN(q)[i + j * L_] = i == j ? 1 : i > j ? FN(f)[i + j * L_] : 0;
        FN(r)[i + j * L_] = i <= j ? FN(f)[i + j * L_] : 0;
    }
    FN(product)('N', 'N', m, n, k, FN(q), FN(r), FN(p));
    for (int i = k - 1; i >= 0; i--) for (int j = 0; j < n; j++) {
        T t = FN(p)[i + j * L_];
        FN(p)[i + j * L_] = FN(p)[ipiv[i] - 1 + j * L_];
        FN(p)[ipiv[i] - 1 + j * L_] = t;
    }
    CHECK(FN(distance)(m, n, FN(p), FN(a)) < loose);

    /* Q R */
    FN(copy)(FN(a), FN(f));
    FORTRAN(geqrf)(&m, &n, FN(f), &FN(ld), tau, FN(work), &FN(query), &info);
    CHECK(info == 0 && __real__ FN(work)[0] >= n);
    FORTRAN(geqrf)(&m, &n, FN(f), &FN(ld), tau, FN(work), &FN(lwork), &info);
    CHECK(info == 0 && FN(marked)(FN(f), m, n));
    for (int j = 0; j < n; j++) for (int i = 0; i < m; i++) FN(r)[i + j * L_] = i <= j ? FN(f)[i + j * L_] : 0;
    for (int i = 0; i < k; i++) CHECK(__imag__ FN(r)[i + i * L_] == 0);
    FN(copy)(FN(r), FN(p));
    OR(mqr)("L", "N", &m, &n, &k, FN(f), &FN(ld), tau, FN(p), &FN(ld), FN(work), &FN(lwork), &info);
    CHECK(info == 0 && FN(distance)(m, n, FN(p), FN(a)) < loose);
    FN(copy)(FN(f), FN(q));
    OR(gqr)(&m, &m, &k, FN(q), &FN(ld), tau, FN(work), &FN(lwork), &info); /* all of Q */
    CHECK(info == 0 && FN(skew)(m, m, FN(q)) < loose);
    FN(product)('N', 'N', m, n, m, FN(q), FN(r), FN(p));
    CHECK(FN(distance)(m, n, FN(p), FN(a)) < loose);
    FN(product)('C', 'N', m, m, m, FN(q), FN(q), FN(p));
    OR(mqr)("R", COMPLEX ? "C" : "T", &m, &m, &k, FN(f), &FN(ld), tau, FN(p), &FN(ld), FN(work), &FN(lwork), &info);
    OR(mqr)("L", "N", &m, &m, &k, FN(f), &FN(ld), tau, FN(p), &FN(ld), FN(work), &FN(lwork), &info);
    CHECK(info == 0 && FN(distance)(m, m, FN(p), 0) < loose);

    /* L Q */
    FN(copy)(FN(a), FN(f));
    FORTRAN(gelqf)(&m, &n, FN(f), &FN(ld), tau, FN(work), &FN(lwork), &info);
    CHECK(info == 0 && FN(marked)(FN(f), m, n));
    for (int j = 0; j < k; j++) for (int i = 0; i < m; i++) FN(r)[i + j * L_] = i >= j ? FN(f)[i + j * L_] : 0;
    OR(glq)(&k, &n, &k, FN(f), &FN(ld), tau, FN(work), &FN(lwork), &info);
    CHECK(info == 0 && FN(skew)(k, n, FN(f)) < loose);
    FN(product)('N', 'N', m, n, k, FN(r), FN(f), FN(p));
    CHECK(FN(distance)(m, n, FN(p), FN(a)) < loose);

    /* Least squares: the residual is at right angles to the columns. */
    int nrhs = 2, most = m > n ? m : n, rank;
    R least = -1;
    for (int adjoint = 0; adjoint < 2; adjoint++) {
        int rows = adjoint ? n : m, columns = adjoint ? m : n;
        char t = adjoint ? 'C' : 'N', back = adjoint ? 'N' : 'C';
        FN(random)(FN(r), most, nrhs, nrhs);
        FN(copy)(FN(r), FN(v));
        FN(copy)(FN(a), FN(f));
        FORTRAN(gels)(!adjoint ? "N" : COMPLEX ? "C" : "T", &m, &n, &nrhs, FN(f), &FN(ld), FN(r), &FN(ld), FN(work), &FN(lwork), &info);
        CHECK(info == 0);
        FN(product)(t, 'N', rows, nrhs, columns, FN(a), FN(r), FN(p));
        for (int j = 0; j < nrhs; j++) for (int i = 0; i < rows; i++) FN(p)[i + j * L_] -= FN(v)[i + j * L_];
        double growth = 200 * (1 + FN(distance)(columns, nrhs, FN(r), 0));
        if (rows <= columns) CHECK(FN(distance)(rows, nrhs, FN(p), 0) - 1 < loose * growth);
        FN(product)(back, 'N', columns, nrhs, rows, FN(a), FN(p), FN(q));
        for (int j = 0; j < nrhs; j++) for (int i = 0; i < columns; i++) CHECK(FN(size)(FN(q)[i + j * L_]) < loose * growth);
        if (adjoint) continue;
        FN(copy)(FN(v), FN(p)); /* gelsd agrees, as the solution is unique */
        FN(copy)(FN(a), FN(f));
        FORTRAN(gelsd)(&m, &n, &nrhs, FN(f), &FN(ld), FN(p), &FN(ld), FN(s), &least, &rank, FN(work), &FN(lwork) RWORK(FN(rwork)), FN(iwork), &info);
        CHECK(info == 0 && rank == k && FN(distance)(n, nrhs, FN(p), FN(r)) < loose * growth);
        if (m > n) {
            double below = 0, above = 0;
            for (int i = n; i < m; i++) below += __real__(FN(p)[i] * CONJ(FN(p)[i]));
            for (int i = n; i < m; i++) above += __real__(FN(r)[i] * CONJ(FN(r)[i]));
            CHECK(fabs(below - above) < loose * growth);
        }
    }
}

static void FN(singular)(int m, int n, int rank, double scale) {
    int info, k = m < n ? m : n;
    double loose = EPS * 60 * (m + n + 1);
    R s[L_];
    FN(random)(FN(a), m, n, rank);
    for (int j = 0; j < n; j++) for (int i = 0; i < m; i++) FN(a)[i + j * L_] *= (R)scale;
    for (int job = 0; job < 4; job++) {
        char letters[] = "ASON", jobz[] = {letters[job], 0};
        FN(copy)(FN(a), FN(f));
        FORTRAN(gesdd)(jobz, &m, &n, FN(f), &FN(ld), FN(s), FN(q), &FN(ld), FN(v), &FN(ld), FN(work), &FN(query) RWORK(FN(rwork)), FN(iwork), &info);
        CHECK(info == 0 && __real__ FN(work)[0] >= k);
        FORTRAN(gesdd)(jobz, &m, &n, FN(f), &FN(ld), FN(s), FN(q), &FN(ld), FN(v), &FN(ld), FN(work), &FN(lwork) RWORK(FN(rwork)), FN(iwork), &info);
        CHECK(info == 0 && FN(marked)(FN(f), m, n));
        double most = 0;
        for (int i = 0; i < k; i++) {
            if (!job) s[i] = FN(s)[i];
            CHECK(FN(s)[i] >= 0 && (!i || FN(s)[i] <= FN(s)[i - 1]));
            CHECK(fabs(s[i] - FN(s)[i]) <= loose * s[0]);
            if (i >= rank) CHECK(FN(s)[i] <= loose * s[0]);
            most = s[0];
        }
        if (jobz[0] == 'N') continue;
        if (jobz[0] == 'O') FN(copy)(FN(f), m >= n ? FN(q) : FN(v));
        CHECK(FN(skew)(m, jobz[0] == 'A' ? m : k, FN(q)) < loose && FN(skew)(jobz[0] == 'A' ? n : k, n, FN(v)) < loose);
        for (int j = 0; j < k; j++) for (int i = 0; i < m; i++) FN(r)[i + j * L_] = FN(q)[i + j * L_] * FN(s)[j];
        FN(product)('N', 'N', m, n, k, FN(r), FN(v), FN(p));
        CHECK(FN(distance)(m, n, FN(p), FN(a)) <= loose * most);
    }
    FN(copy)(FN(a), FN(f));
    FORTRAN(gesvd)("N", "S", &m, &n, FN(f), &FN(ld), FN(s), FN(q), &FN(ld), FN(v), &FN(ld), FN(work), &FN(lwork) RWORK(FN(rwork)), &info);
    CHECK(info == 0 && FN(skew)(k, n, FN(v)) < loose);
    for (int i = 0; i < k; i++) CHECK(fabs(s[i] - FN(s)[i]) <= loose * s[0]);

    /* The shortest solution has no part that A maps to 0. */
    int nrhs = 2, found, most = m > n ? m : n;
    R least = (R)(EPS * 200);
    FN(random)(FN(p), most, nrhs, nrhs);
    FN(copy)(FN(p), FN(r));
    FN(copy)(FN(a), FN(f));
    FORTRAN(gelsd)(&m, &n, &nrhs, FN(f), &FN(ld), FN(p), &FN(ld), FN(s), &least, &found, FN(work), &FN(lwork) RWORK(FN(rwork)), FN(iwork), &info);
    CHECK(info == 0 && found == (rank < k ? rank : k));
    FN(copy)(FN(a), FN(f));
    FORTRAN(gesdd)("A", &m, &n, FN(f), &FN(ld), s, FN(q), &FN(ld), FN(v), &FN(ld), FN(work), &FN(lwork) RWORK(FN(rwork)), FN(iwork), &info);
    for (int c = 0; c < nrhs; c++) for (int i = 0; i < n; i++) {
        T along = 0, want = 0;
        for (int l = 0; l < n; l++) along += FN(v)[i + l * L_] * FN(p)[l + c * L_];
        if (i < found) for (int l = 0; l < m; l++) want += CONJ(FN(q)[l + i * L_]) * FN(r)[l + c * L_];
        if (i < found) want /= s[i];
        CHECK(FN(size)(along - want) * scale < loose * 3000);
    }
}

static void FN(symmetric)(int n, int kind) {
    int info, lower = kind & 1;
    double loose = EPS * 60 * (n + 1);
    R w[L_];
    FN(random)(FN(r), n, n, n);
    for (int j = 0; j < n; j++) for (int i = 0; i < n; i++)
        FN(a)[i + j * L_] = kind < 2 ? FN(r)[i + j * L_] + CONJ(FN(r)[j + i * L_]) : i == j ? (R)(i / 3) : 0; /* repeated values */
    FN(copy)(FN(a), FN(f));
    for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) if (lower ? i < j : i > j) FN(f)[i + j * L_] = 55;
    FN(copy)(FN(f), FN(q));
    SY(evd)("V", lower ? "L" : "U", &n, FN(f), &FN(ld), w, FN(work), &FN(query) RWORK(FN(rwork), &FN(query)), FN(iwork), &FN(query), &info);
    CHECK(info == 0 && (n < 2 || FN(iwork)[0] == 3 + 5 * n));
    SY(evd)("V", lower ? "L" : "U", &n, FN(f), &FN(ld), w, FN(work), &FN(lwork) RWORK(FN(rwork), &FN(lwork)), FN(iwork), &FN(liwork), &info);
    CHECK(info == 0 && FN(skew)(n, n, FN(f)) < loose);
    for (int i = 1; i < n; i++) CHECK(w[i] >= w[i - 1]);
    FN(product)('N', 'N', n, n, n, FN(a), FN(f), FN(p));
    for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) CHECK(FN(size)(FN(p)[i + j * L_] - FN(f)[i + j * L_] * w[j]) < loose * 4);
    SY(evd)("N", lower ? "L" : "U", &n, FN(q), &FN(ld), FN(s), FN(work), &FN(lwork) RWORK(FN(rwork), &FN(lwork)), FN(iwork), &FN(liwork), &info);
    for (int i = 0; i < n; i++) CHECK(info == 0 && fabs(w[i] - FN(s)[i]) < loose * 4);
}

enum { FN(RANDOM), FN(TURNS), FN(JORDAN), FN(SCALED), FN(UPPER), FN(KINDS) };
static void FN(general)(int n, int kind) {
    int info;
    double loose = EPS * 100 * (n + 1);
    static double wr[L_], wi[L_];
    FN(random)(FN(a), n, n, n);
    for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) {
        T *x = &FN(a)[i + j * L_];
        if (kind == FN(TURNS)) *x = i == (j + 1) % n; /* the roots of 1 */
        if (kind == FN(JORDAN)) *x = i == j ? 2 : i + 1 == j;
        if (kind == FN(UPPER) && i > j) *x = 0;
        if (kind == FN(SCALED)) for (int s = 0; s < i / 4; s++) *x *= 2;
        if (kind == FN(SCALED)) for (int s = 0; s < j / 4; s++) *x /= 2;
    }
    FN(copy)(FN(a), FN(f));
#if COMPLEX
    static T w[L_];
    FORTRAN(geev)("V", "V", &n, FN(f), &FN(ld), w, FN(q), &FN(ld), FN(v), &FN(ld), FN(work), &FN(lwork), FN(rwork), &info);
    for (int i = 0; i < n; i++) { wr[i] = __real__ w[i]; wi[i] = __imag__ w[i]; }
#else
    static R r[L_], im[L_];
    FORTRAN(geev)("V", "V", &n, FN(f), &FN(ld), r, im, FN(q), &FN(ld), FN(v), &FN(ld), FN(work), &FN(lwork), &info);
    for (int i = 0; i < n; i++) { wr[i] = r[i]; wi[i] = im[i]; }
#endif
    CHECK(info == 0);
    double _Complex trace = 0;
    for (int i = 0; i < n; i++) trace += FN(a)[i + i * L_] - (wr[i] + wi[i] * 1.0i);
    CHECK(fabs(__real__ trace) + fabs(__imag__ trace) < loose * (n + 1));
    if (kind == FN(UPPER)) for (int i = 0; i < n; i++) CHECK(wr[i] == __real__ FN(a)[i + i * L_] && wi[i] == __imag__ FN(a)[i + i * L_]);
    if (kind == FN(TURNS)) for (int i = 0; i < n; i++) CHECK(fabs(wr[i] * wr[i] + wi[i] * wi[i] - 1) < loose);
    for (int k = 0; k < n; k++) for (int left = 0; left < 2; left++) {
        const T *vectors = left ? FN(q) : FN(v);
        double _Complex x[L_], value = wr[k] + wi[k] * 1.0i;
        double length = 0, norm = 0;
        for (int i = 0; i < n; i++) {
            x[i] = vectors[i + k * L_];
#if !COMPLEX
            if (wi[k] > 0) x[i] += vectors[i + (k + 1) * L_] * 1.0i;
            if (wi[k] < 0) x[i] = vectors[i + (k - 1) * L_] - vectors[i + k * L_] * 1.0i;
            if (wi[k] > 0) CHECK(wi[k + 1] == -wi[k] && wr[k + 1] == wr[k]);
#endif
            length += __real__(x[i] * ~x[i]);
        }
        CHECK(fabs(length - 1) < loose);
        for (int i = 0; i < n; i++) for (int j = 0; j < n; j++) norm += FN(size)(FN(a)[i + j * L_]) / n;
        for (int i = 0; i < n; i++) {
            double _Complex sum = 0;
            for (int j = 0; j < n; j++) sum += (left ? ~(double _Complex)FN(a)[j + i * L_] : (double _Complex)FN(a)[i + j * L_]) * x[j];
            sum -= (left ? ~value : value) * x[i];
            CHECK(fabs(__real__ sum) + fabs(__imag__ sum) < loose * (1 + norm));
        }
    }
}

static void FN(test)(void) {
    static const int sizes[] = {0, 1, 2, 3, 8, 33, 70, 120};
    static const int shapes[][2] = {{1, 1}, {1, 7}, {7, 1}, {5, 5}, {40, 13}, {13, 40}, {90, 64}, {64, 90}, {120, 120}};
    for (int i = 0; i < 8; i++) {
        FN(solving)(sizes[i]);
        for (int kind = 0; kind < 4; kind++) FN(symmetric)(sizes[i], kind);
        if (sizes[i]) for (int kind = 0; kind < FN(KINDS); kind++) FN(general)(sizes[i], kind);
    }
    for (int i = 0; i < 9; i++) {
        int m = shapes[i][0], n = shapes[i][1], k = m < n ? m : n;
        FN(orthogonal)(m, n);
        FN(singular)(m, n, k, 1);
        FN(singular)(m, n, k / 2, 1);
        FN(singular)(m, n, k, EPS > 1e-10 ? 1e-30 : 1e-250);
    }
    int n = 2, bad = -1, info, one = 1;
    FORTRAN(potrf)("X", &n, FN(a), &FN(ld), &info);
    CHECK(info == -1);
    FORTRAN(potrf)("U", &bad, FN(a), &FN(ld), &info);
    CHECK(info == -2);
    FORTRAN(potrf)("U", &n, FN(a), &one, &info);
    CHECK(info == -4);
}
#undef L_
#undef ROOM_
#endif
