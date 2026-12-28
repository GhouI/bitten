/* The Metal standard library, for shader source compiled as C++ by
 * source.py: vector and matrix types, their operators, the functions of
 * <metal_stdlib>, and the texture and sampler types over shader_abi.h.
 * Address spaces are gone by the time clang sees a shader: device, constant,
 * thread and threadgroup memory are all ordinary memory here. The lines
 * reading BN_SWIZZLES(n) are filled in by source.py. */
#include "shader_abi.h"

typedef __SIZE_TYPE__ size_t;
typedef __PTRDIFF_TYPE__ ptrdiff_t;
typedef unsigned int uint;
typedef unsigned short ushort;
typedef unsigned char uchar;
typedef unsigned long ulong;
typedef _Float16 half;

#define BN_FN inline __attribute__((always_inline))

/* ---- what clang calls the builtin types ---- */

template<class T> struct bn_num { static constexpr bool ok = false; static constexpr int code = 1; };
#define BN_NUM(T, S, C, F) \
    template<> struct bn_num<T> { static constexpr bool ok = true, integer = !F; static constexpr int code = C; typedef S store; }
BN_NUM(float, float, 3, true); BN_NUM(half, half, 16, true);
BN_NUM(int, int, 29, false); BN_NUM(uint, uint, 33, false); BN_NUM(short, short, 37, false);
BN_NUM(ushort, ushort, 41, false); BN_NUM(char, signed char, 45, false); BN_NUM(signed char, signed char, 45, false);
BN_NUM(uchar, uchar, 49, false); BN_NUM(bool, uchar, 53, false); BN_NUM(long, long, 81, false);
BN_NUM(ulong, ulong, 85, false); BN_NUM(double, float, 3, true);
BN_NUM(long long, long, 81, false); BN_NUM(unsigned long long, ulong, 85, false);

template<bool B, class T = void> struct bn_if {};
template<class T> struct bn_if<true, T> { typedef T type; };
template<class A, class B> struct bn_same { static constexpr bool ok = false; };
template<class A> struct bn_same<A, A> { static constexpr bool ok = true; };
template<class T> struct bn_plain { typedef T type; };
template<class T> struct bn_plain<const T> { typedef T type; };
template<class T> struct bn_plain<T &> { typedef typename bn_plain<T>::type type; };
template<class T> T &&bn_value();

namespace metal {
template<class T, int N> struct vec;
template<class T, int N> struct packed_vec;
template<class T, int C, int R> struct matrix;
}
template<class T> struct bn_is_vec { static constexpr bool ok = false; };
template<class T, int N> struct bn_is_vec<metal::vec<T, N>> { static constexpr bool ok = true; };
template<class T, int N> struct bn_is_vec<metal::packed_vec<T, N>> { static constexpr bool ok = true; };
template<class T, int C, int R> struct bn_is_vec<metal::matrix<T, C, R>> { static constexpr bool ok = true; };

/* S can stand for a vector element of type T: a number, or something that converts to one. */
template<class S, class T> struct bn_converts {
    static char test(T);
    static long test(...);
    static constexpr bool value = sizeof(test(bn_value<S>())) == 1;
};
template<class S, class T, bool Number = bn_num<S>::ok || __is_enum(S), bool Vec = bn_is_vec<S>::ok> struct bn_scalar { static constexpr bool ok = Number; };
template<class S, class T> struct bn_scalar<S, T, false, false> { static constexpr bool ok = bn_converts<S, T>::value; };
#define BN_SCALAR(S, T) typename bn_if<bn_scalar<S, T>::ok, int>::type = 0

namespace metal {

/* ---- vectors ---- */

template<class T, int N> struct bn_ext { typedef typename bn_num<T>::store type __attribute__((ext_vector_type(N))); };
#define BN_CONST __builtin_is_constant_evaluated()

#define BN_VEC_COMMON(N) \
    typedef typename bn_ext<T, N>::type bn_ev; \
    typedef T bn_element; \
    vec() = default; \
    static BN_FN vec bn_make(bn_ev v) { vec r; r.bn_v = v; return r; } \
    template<class U> constexpr explicit vec(const vec<U, N> &o) : vec(o, 0) {} \
    constexpr T &operator[](size_t i) { return bn_a[i]; } \
    constexpr T operator[](size_t i) const { return BN_CONST ? bn_get(i) : bn_a[i]; }

template<class T> struct vec<T, 2> {
    union {
        struct { T x, y; };
        struct { T r, g; };
        T bn_a[2];
        typename bn_ext<T, 2>::type bn_v;
    };
    BN_VEC_COMMON(2)
    constexpr vec(T s) : x(s), y(s) {}
    constexpr vec(T a, T b) : x(a), y(b) {}
    template<class U> constexpr vec(const vec<U, 2> &o, int) : x(T(o.x)), y(T(o.y)) {}
    constexpr T bn_get(size_t i) const { return i ? y : x; }
    BN_SWIZZLES(2)
};
template<class T> struct vec<T, 3> {
    union {
        struct { T x, y, z; };
        struct { T r, g, b; };
        T bn_a[3];
        typename bn_ext<T, 3>::type bn_v;
    };
    BN_VEC_COMMON(3)
    constexpr vec(T s) : x(s), y(s), z(s) {}
    constexpr vec(T a, T b, T c) : x(a), y(b), z(c) {}
    constexpr vec(vec<T, 2> a, T b) : x(a.x), y(a.y), z(b) {}
    constexpr vec(T a, vec<T, 2> b) : x(a), y(b.x), z(b.y) {}
    template<class U> constexpr vec(const vec<U, 3> &o, int) : x(T(o.x)), y(T(o.y)), z(T(o.z)) {}
    constexpr T bn_get(size_t i) const { return i == 0 ? x : i == 1 ? y : z; }
    BN_SWIZZLES(3)
};
template<class T> struct vec<T, 4> {
    union {
        struct { T x, y, z, w; };
        struct { T r, g, b, a; };
        T bn_a[4];
        typename bn_ext<T, 4>::type bn_v;
    };
    BN_VEC_COMMON(4)
    constexpr vec(T s) : x(s), y(s), z(s), w(s) {}
    constexpr vec(T a, T b, T c, T d) : x(a), y(b), z(c), w(d) {}
    constexpr vec(vec<T, 3> a, T b) : x(a.x), y(a.y), z(a.z), w(b) {}
    constexpr vec(T a, vec<T, 3> b) : x(a), y(b.x), z(b.y), w(b.z) {}
    constexpr vec(vec<T, 2> a, vec<T, 2> b) : x(a.x), y(a.y), z(b.x), w(b.y) {}
    constexpr vec(vec<T, 2> a, T b, T c) : x(a.x), y(a.y), z(b), w(c) {}
    constexpr vec(T a, vec<T, 2> b, T c) : x(a), y(b.x), z(b.y), w(c) {}
    constexpr vec(T a, T b, vec<T, 2> c) : x(a), y(b), z(c.x), w(c.y) {}
    template<class U> constexpr vec(const vec<U, 4> &o, int) : x(T(o.x)), y(T(o.y)), z(T(o.z)), w(T(o.w)) {}
    constexpr T bn_get(size_t i) const { return i == 0 ? x : i == 1 ? y : i == 2 ? z : w; }
    BN_SWIZZLES(4)
};

/* f of each element, and of each pair. */
#define BN_EACH(R, N, e) bn_each<R, N>([&](int i) __attribute__((always_inline)) { return e; })
template<class R, int N, class F> BN_FN constexpr vec<R, N> bn_each(F f) {
    if constexpr (N == 2) return vec<R, 2>(f(0), f(1));
    else if constexpr (N == 3) return vec<R, 3>(f(0), f(1), f(2));
    else return vec<R, 4>(f(0), f(1), f(2), f(3));
}

/* Division by zero has some value on a GPU; on this processor it traps. */
#ifdef BN_GPU
template<class V> BN_FN V bn_nonzero(V v) { return v; }
#else
template<class V> BN_FN V bn_nonzero(V v) { return v | (V)((v == 0) & 1); }
#endif
template<class T, class V> BN_FN V bn_divide(V a, V b) {
    if constexpr (bn_num<T>::integer) return a / bn_nonzero(b);
    else return a / b;
}

#define BN_BINARY(op, fast) \
    template<class T, int N> BN_FN constexpr vec<T, N> operator op(vec<T, N> a, vec<T, N> b) { \
        return BN_CONST ? BN_EACH(T, N, T(a[i] op b[i])) : vec<T, N>::bn_make(fast); \
    } \
    template<class T, int N, class S, BN_SCALAR(S, T)> BN_FN constexpr vec<T, N> operator op(vec<T, N> a, S b) { return a op vec<T, N>(T(b)); } \
    template<class T, int N, class S, BN_SCALAR(S, T)> BN_FN constexpr vec<T, N> operator op(S a, vec<T, N> b) { return vec<T, N>(T(a)) op b; } \
    template<class T, int N, class B> BN_FN constexpr vec<T, N> &operator op##=(vec<T, N> &a, const B &b) { return a = a op b; } \
    template<class T, int N, class B> BN_FN constexpr packed_vec<T, N> &operator op##=(packed_vec<T, N> &a, const B &b) { return a = vec<T, N>(a) op b; } \
    BN_PACKED_BINARY(op)
#define BN_PACKED_BINARY(op) \
    template<class T, int N, class B> BN_FN constexpr auto operator op(packed_vec<T, N> a, const B &b) { return vec<T, N>(a) op b; } \
    template<class T, int N, class A> BN_FN constexpr auto operator op(const A &a, packed_vec<T, N> b) { return a op vec<T, N>(b); } \
    template<class T, class U, int N> BN_FN constexpr auto operator op(packed_vec<T, N> a, packed_vec<U, N> b) { return vec<T, N>(a) op vec<U, N>(b); }
#define BN_SHIFT(b) (b.bn_v & (typename bn_num<T>::store)(sizeof(T) * 8 - 1))
BN_BINARY(+, a.bn_v + b.bn_v)
BN_BINARY(-, a.bn_v - b.bn_v)
BN_BINARY(*, a.bn_v *b.bn_v)
BN_BINARY(/, bn_divide<T>(a.bn_v, b.bn_v))
BN_BINARY(%, a.bn_v % bn_nonzero(b.bn_v))
BN_BINARY(&, a.bn_v &b.bn_v)
BN_BINARY(|, a.bn_v | b.bn_v)
BN_BINARY(^, a.bn_v ^ b.bn_v)
BN_BINARY(<<, a.bn_v << BN_SHIFT(b))
BN_BINARY(>>, a.bn_v >> BN_SHIFT(b))

#define BN_COMPARE(op) \
    template<class T, int N> BN_FN constexpr vec<bool, N> operator op(vec<T, N> a, vec<T, N> b) { \
        return BN_CONST ? BN_EACH(bool, N, a[i] op b[i]) \
                        : vec<bool, N>::bn_make(__builtin_convertvector(a.bn_v op b.bn_v, typename bn_ext<bool, N>::type) & (uchar)1); \
    } \
    template<class T, int N, class S, BN_SCALAR(S, T)> BN_FN constexpr vec<bool, N> operator op(vec<T, N> a, S b) { return a op vec<T, N>(T(b)); } \
    template<class T, int N, class S, BN_SCALAR(S, T)> BN_FN constexpr vec<bool, N> operator op(S a, vec<T, N> b) { return vec<T, N>(T(a)) op b; } \
    BN_PACKED_BINARY(op)
BN_COMPARE(==) BN_COMPARE(!=) BN_COMPARE(<) BN_COMPARE(>) BN_COMPARE(<=) BN_COMPARE(>=)
template<int N> BN_FN constexpr vec<bool, N> operator&&(vec<bool, N> a, vec<bool, N> b) { return a & b; }
template<int N> BN_FN constexpr vec<bool, N> operator||(vec<bool, N> a, vec<bool, N> b) { return a | b; }
template<int N> BN_FN constexpr vec<bool, N> operator&&(vec<bool, N> a, bool b) { return a & vec<bool, N>(b); }
template<int N> BN_FN constexpr vec<bool, N> operator||(vec<bool, N> a, bool b) { return a | vec<bool, N>(b); }
template<int N> BN_FN constexpr vec<bool, N> operator&&(bool a, vec<bool, N> b) { return vec<bool, N>(a) & b; }
template<int N> BN_FN constexpr vec<bool, N> operator||(bool a, vec<bool, N> b) { return vec<bool, N>(a) | b; }
template<class T, int N> BN_FN constexpr vec<bool, N> operator!(vec<T, N> a) { return a == vec<T, N>(T(0)); }
template<class T, int N> BN_FN constexpr vec<T, N> operator-(vec<T, N> a) { return BN_CONST ? BN_EACH(T, N, T(-a[i])) : vec<T, N>::bn_make(-a.bn_v); }
template<class T, int N> BN_FN constexpr vec<T, N> operator+(vec<T, N> a) { return a; }
template<class T, int N> BN_FN constexpr vec<T, N> operator~(vec<T, N> a) { return BN_CONST ? BN_EACH(T, N, T(~a[i])) : vec<T, N>::bn_make(~a.bn_v); }
template<class T, int N> BN_FN constexpr vec<T, N> &operator++(vec<T, N> &a) { return a = a + vec<T, N>(T(1)); }
template<class T, int N> BN_FN constexpr vec<T, N> &operator--(vec<T, N> &a) { return a = a - vec<T, N>(T(1)); }
template<class T, int N> BN_FN constexpr vec<T, N> operator++(vec<T, N> &a, int) { vec<T, N> o = a; ++a; return o; }
template<class T, int N> BN_FN constexpr vec<T, N> operator--(vec<T, N> &a, int) { vec<T, N> o = a; --a; return o; }

/* Packed vectors: the elements alone, without a vector's alignment. */
#define BN_PACKED_COMMON(N) \
    typedef T bn_element; \
    packed_vec() = default; \
    template<class U> constexpr explicit packed_vec(const vec<U, N> &o) : packed_vec(vec<T, N>(o)) {} \
    template<class U> constexpr explicit packed_vec(const packed_vec<U, N> &o) : packed_vec(vec<T, N>(vec<U, N>(o))) {} \
    template<class U> constexpr explicit operator vec<U, N>() const { return vec<U, N>(vec<T, N>(*this)); } \
    constexpr packed_vec(T s) : packed_vec(vec<T, N>(s)) {} \
    constexpr T &operator[](size_t i) { return (&x)[i]; } \
    constexpr T operator[](size_t i) const { return BN_CONST ? vec<T, N>(*this)[i] : (&x)[i]; }
template<class T> struct packed_vec<T, 2> {
    union { T x, r; };
    union { T y, g; };
    BN_PACKED_COMMON(2)
    constexpr packed_vec(vec<T, 2> v) : x(v.x), y(v.y) {}
    constexpr packed_vec(T a, T b) : x(a), y(b) {}
    BN_FN constexpr operator vec<T, 2>() const { return vec<T, 2>(x, y); }
    BN_SWIZZLES(2)
};
template<class T> struct packed_vec<T, 3> {
    union { T x, r; };
    union { T y, g; };
    union { T z, b; };
    BN_PACKED_COMMON(3)
    constexpr packed_vec(vec<T, 3> v) : x(v.x), y(v.y), z(v.z) {}
    constexpr packed_vec(T a, T b, T c) : x(a), y(b), z(c) {}
    constexpr packed_vec(vec<T, 2> a, T b) : x(a.x), y(a.y), z(b) {}
    BN_FN constexpr operator vec<T, 3>() const { return vec<T, 3>(x, y, z); }
    BN_SWIZZLES(3)
};
template<class T> struct packed_vec<T, 4> {
    union { T x, r; };
    union { T y, g; };
    union { T z, b; };
    union { T w, a; };
    BN_PACKED_COMMON(4)
    constexpr packed_vec(vec<T, 4> v) : x(v.x), y(v.y), z(v.z), w(v.w) {}
    constexpr packed_vec(T a, T b, T c, T d) : x(a), y(b), z(c), w(d) {}
    constexpr packed_vec(vec<T, 3> a, T b) : x(a.x), y(a.y), z(a.z), w(b) {}
    constexpr packed_vec(vec<T, 2> a, vec<T, 2> b) : x(a.x), y(a.y), z(b.x), w(b.y) {}
    BN_FN constexpr operator vec<T, 4>() const { return vec<T, 4>(x, y, z, w); }
    BN_SWIZZLES(4)
};

/* ---- matrices: columns ---- */

template<class T, int C, int R> struct matrix {
    typedef vec<T, R> bn_column;
    bn_column columns[C];
    matrix() = default;
    constexpr explicit matrix(T d) : columns{} {
        for (int i = 0; i < C && i < R; i++) columns[i] = bn_column(T(0)), (&columns[i].x)[i] = d;
        for (int i = R; i < C; i++) columns[i] = bn_column(T(0));
    }
    constexpr matrix(bn_column a, bn_column b) : columns{a, b} { static_assert(C == 2, "columns"); }
    constexpr matrix(bn_column a, bn_column b, bn_column c) : columns{a, b, c} { static_assert(C == 3, "columns"); }
    constexpr matrix(bn_column a, bn_column b, bn_column c, bn_column d) : columns{a, b, c, d} { static_assert(C == 4, "columns"); }
    template<class... S, typename bn_if<sizeof...(S) + 2 == C * R && (C * R > 4 || (bn_num<S>::ok && ...)), int>::type = 0>
    constexpr matrix(T a, T b, S... s) : columns{} {
        const T v[] = {a, b, T(s)...};
        for (int i = 0; i < C; i++)
            for (int j = 0; j < R; j++) columns[i][j] = v[i * R + j];
    }
    template<class U> constexpr explicit matrix(const matrix<U, C, R> &o) : columns{} {
        for (int i = 0; i < C; i++) columns[i] = bn_column(o.columns[i]);
    }
    constexpr bn_column &operator[](size_t i) { return columns[i]; }
    constexpr const bn_column &operator[](size_t i) const { return columns[i]; }
};
template<class T, int C, int R> BN_FN matrix<T, C, R> operator+(const matrix<T, C, R> &a, const matrix<T, C, R> &b) {
    matrix<T, C, R> r;
    for (int i = 0; i < C; i++) r.columns[i] = a.columns[i] + b.columns[i];
    return r;
}
template<class T, int C, int R> BN_FN matrix<T, C, R> operator-(const matrix<T, C, R> &a, const matrix<T, C, R> &b) {
    matrix<T, C, R> r;
    for (int i = 0; i < C; i++) r.columns[i] = a.columns[i] - b.columns[i];
    return r;
}
template<class T, int C, int R, class S, BN_SCALAR(S, T)> BN_FN matrix<T, C, R> operator*(const matrix<T, C, R> &a, S s) {
    matrix<T, C, R> r;
    for (int i = 0; i < C; i++) r.columns[i] = a.columns[i] * T(s);
    return r;
}
template<class T, int C, int R, class S, BN_SCALAR(S, T)> BN_FN matrix<T, C, R> operator*(S s, const matrix<T, C, R> &a) { return a * s; }
template<class T, int C, int R> BN_FN vec<T, R> operator*(const matrix<T, C, R> &a, vec<T, C> v) {
    vec<T, R> r = a.columns[0] * v.x + a.columns[1] * v.y;
    if constexpr (C > 2) r = r + a.columns[2] * v.z;
    if constexpr (C > 3) r = r + a.columns[3] * v.w;
    return r;
}
template<class T, int C, int R> BN_FN vec<T, C> operator*(vec<T, R> v, const matrix<T, C, R> &a) {
    return BN_EACH(T, C, bn_sum(v * a.columns[i]));
}
template<class T, int C, int R> BN_FN vec<T, R> operator*(const matrix<T, C, R> &a, packed_vec<T, C> v) { return a * vec<T, C>(v); }
template<class T, int C, int R> BN_FN vec<T, C> operator*(packed_vec<T, R> v, const matrix<T, C, R> &a) { return vec<T, R>(v) * a; }
template<class T, int C, int R, int K> BN_FN matrix<T, K, R> operator*(const matrix<T, C, R> &a, const matrix<T, K, C> &b) {
    matrix<T, K, R> r;
    for (int i = 0; i < K; i++) r.columns[i] = a * b.columns[i];
    return r;
}
template<class T, int C, int R, class B> BN_FN matrix<T, C, R> &operator*=(matrix<T, C, R> &a, const B &b) { return a = a * b; }
template<class T, int C, int R> BN_FN matrix<T, C, R> &operator+=(matrix<T, C, R> &a, const matrix<T, C, R> &b) { return a = a + b; }
template<class T, int C, int R> BN_FN matrix<T, C, R> &operator-=(matrix<T, C, R> &a, const matrix<T, C, R> &b) { return a = a - b; }
template<class T, int C, int R> BN_FN vec<T, C> &operator*=(vec<T, C> &v, const matrix<T, C, R> &a) { return v = v * a; }
template<class T, int C, int R> BN_FN matrix<T, R, C> transpose(matrix<T, C, R> a) {
    matrix<T, R, C> r;
    for (int i = 0; i < C; i++)
        for (int j = 0; j < R; j++) r.columns[j][i] = a.columns[i][j];
    return r;
}
template<class T> BN_FN T determinant(matrix<T, 2, 2> m) { return m[0][0] * m[1][1] - m[1][0] * m[0][1]; }
template<class T> BN_FN T determinant(matrix<T, 3, 3> m) {
    return m[0][0] * (m[1][1] * m[2][2] - m[2][1] * m[1][2]) - m[1][0] * (m[0][1] * m[2][2] - m[2][1] * m[0][2]) +
           m[2][0] * (m[0][1] * m[1][2] - m[1][1] * m[0][2]);
}
template<class T> BN_FN T determinant(matrix<T, 4, 4> m) {
    T r = 0;
    for (int i = 0; i < 4; i++) {
        matrix<T, 3, 3> s;
        for (int c = 0, k = 0; c < 4; c++)
            if (c != i) s.columns[k++] = vec<T, 3>(m[c][1], m[c][2], m[c][3]);
        r += (i & 1 ? -m[i][0] : m[i][0]) * determinant(s);
    }
    return r;
}

template<class T, int N> BN_FN T bn_sum(vec<T, N> v) {
    if constexpr (N == 2) return v.x + v.y;
    else if constexpr (N == 3) return v.x + v.y + v.z;
    else return (v.x + v.y) + (v.z + v.w);
}

#define BN_VECTORS(X) \
    X(bool) X(char) X(uchar) X(short) X(ushort) X(int) X(uint) X(long) X(ulong) X(half) X(float)
}
#define BN_NAMES(T) \
    typedef metal::vec<T, 2> T##2; typedef metal::vec<T, 3> T##3; typedef metal::vec<T, 4> T##4; \
    typedef metal::packed_vec<T, 2> packed_##T##2; typedef metal::packed_vec<T, 3> packed_##T##3; typedef metal::packed_vec<T, 4> packed_##T##4;
BN_VECTORS(BN_NAMES)
#define BN_MATRIX_NAMES(T) \
    typedef metal::matrix<T, 2, 2> T##2x2; typedef metal::matrix<T, 2, 3> T##2x3; typedef metal::matrix<T, 2, 4> T##2x4; \
    typedef metal::matrix<T, 3, 2> T##3x2; typedef metal::matrix<T, 3, 3> T##3x3; typedef metal::matrix<T, 3, 4> T##3x4; \
    typedef metal::matrix<T, 4, 2> T##4x2; typedef metal::matrix<T, 4, 3> T##4x3; typedef metal::matrix<T, 4, 4> T##4x4;
BN_MATRIX_NAMES(float) BN_MATRIX_NAMES(half)

/* The bits of one type as another of the same size. */
template<class T, class U> struct bn_same_size { static_assert(sizeof(T) == sizeof(U), "as_type between types of different sizes"); };
template<class T, class U> BN_FN T as_type(U v) {
    bn_same_size<T, U> check;
    (void)check;
    T r;
    __builtin_memcpy(&r, &v, sizeof r);
    return r;
}

/* What a type is, for descriptions of arguments. */
template<class T> struct bn_type {
    static constexpr int code = bn_num<T>::ok ? bn_num<T>::code : 1, words = 1, arg = -1, access = 0, texture = 0;
};
template<class T> struct bn_type<const T> : bn_type<T> {};
template<class T, int N> struct bn_type<metal::vec<T, N>> {
    static constexpr int code = bn_num<T>::code + N - 1, words = N, arg = -1, access = 0, texture = 0;
};
template<class T, int N> struct bn_type<metal::packed_vec<T, N>> : bn_type<metal::vec<T, N>> {};
template<class T, int C, int R> struct bn_type<metal::matrix<T, C, R>> {
    static constexpr int code = (bn_num<T>::code == 16 ? 20 : 7) + (C - 2) * 3 + R - 2, words = 0, arg = -1, access = 0, texture = 0;
};
template<class T> struct bn_type<T *> { static constexpr int code = 60, words = 0, arg = 0, access = 0, texture = 0; };

namespace metal {
typedef float float_t;

/* ---- mathematics: the same names for float, half and their vectors ---- */

/* name(x) with `e` for a float x, and `v` for a clang vector x. */
#define BN_FOR_VECTORS(X, ...) X(2, __VA_ARGS__) X(3, __VA_ARGS__) X(4, __VA_ARGS__)
#define BN_F1V(N, name, v) \
    BN_FN float##N name(float##N a) { typename float##N::bn_ev x = a.bn_v; (void)x; return v; } \
    BN_FN half##N name(half##N a) { return half##N(name(float##N(a))); }
#define BN_F1(name, e, v) \
    BN_FN float name(float x) { return e; } \
    BN_FN half name(half x) { return half(name(float(x))); } \
    BN_F1V(2, name, v) BN_F1V(3, name, v) BN_F1V(4, name, v)
#define BN_WRAP(v) decltype(a)::bn_make(v)
#define BN_F1E(name, f) \
    BN_FN float name(float x) { return f(x); } \
    BN_FN half name(half x) { return half(name(float(x))); } \
    BN_FN float2 name(float2 a) { return float2(name(a.x), name(a.y)); } \
    BN_FN float3 name(float3 a) { return float3(name(a.x), name(a.y), name(a.z)); } \
    BN_FN float4 name(float4 a) { return float4(name(a.x), name(a.y), name(a.z), name(a.w)); } \
    BN_FN half2 name(half2 a) { return half2(name(float2(a))); } \
    BN_FN half3 name(half3 a) { return half3(name(float3(a))); } \
    BN_FN half4 name(half4 a) { return half4(name(float4(a))); }
#define BN_F2E(name, f) \
    BN_FN float name(float x, float y) { return f(x, y); } \
    BN_FN half name(half x, half y) { return half(name(float(x), float(y))); } \
    BN_FN float2 name(float2 a, float2 b) { return float2(name(a.x, b.x), name(a.y, b.y)); } \
    BN_FN float3 name(float3 a, float3 b) { return float3(name(a.x, b.x), name(a.y, b.y), name(a.z, b.z)); } \
    BN_FN float4 name(float4 a, float4 b) { return float4(name(a.x, b.x), name(a.y, b.y), name(a.z, b.z), name(a.w, b.w)); } \
    BN_FN half2 name(half2 a, half2 b) { return half2(name(float2(a), float2(b))); } \
    BN_FN half3 name(half3 a, half3 b) { return half3(name(float3(a), float3(b))); } \
    BN_FN half4 name(half4 a, half4 b) { return half4(name(float4(a), float4(b))); }
/* A formula in x (and y, z) that reads the same for a scalar and a vector type T. */
#define BN_FORMULA_T(T, name, params, ...) BN_FN T name params { __VA_ARGS__ }
#define BN_FLOATS(X, ...) \
    X(float, __VA_ARGS__) X(float2, __VA_ARGS__) X(float3, __VA_ARGS__) X(float4, __VA_ARGS__) \
    X(half, __VA_ARGS__) X(half2, __VA_ARGS__) X(half3, __VA_ARGS__) X(half4, __VA_ARGS__)

BN_FN float bn_exp10(float x) { return __builtin_powf(10.0f, x); }
BN_FN float bn_sinpi(float x) { return __builtin_sinf(x * 3.14159265358979323846f); }
BN_FN float bn_cospi(float x) { return __builtin_cosf(x * 3.14159265358979323846f); }
BN_FN float bn_tanpi(float x) { return __builtin_tanf(x * 3.14159265358979323846f); }
BN_FN float bn_powr(float x, float y) { return __builtin_powf(x, y); }
#ifdef BN_GPU
/* A GPU's own is for x above 0 only. */
BN_FN float bn_pow(float x, float y) {
    float r = __builtin_powf(__builtin_fabsf(x), y);
    if (x < 0) r = __builtin_roundevenf(y) != y ? __builtin_nanf("") : __builtin_roundevenf(y * 0.5f) != y * 0.5f ? -r : r;
    return y == 0 ? 1.0f : r;
}
#else
#define bn_pow __builtin_powf
#endif
BN_FN float bn_bits_float(uint i) { float f; __builtin_memcpy(&f, &i, 4); return f; }
BN_FN uint bn_float_bits(float f) { uint i; __builtin_memcpy(&i, &f, 4); return i; }
#ifdef BN_GPU
BN_FN float bn_nextafter(float x, float y) {
    uint i = bn_float_bits(x);
    if (x != x || y != y) return x + y;
    if (x == y) return y;
    if (x == 0) return bn_bits_float((bn_float_bits(y) & 0x80000000u) | 1);
    return bn_bits_float((x < y) == (x > 0) ? i + 1 : i - 1);
}
BN_FN float bn_frexp(float x, int &e) {
    uint i = bn_float_bits(x);
    int low = 0;
    if (!(i & 0x7f800000u)) i = bn_float_bits(x * 0x1p25f), low = 25;     /* a small number without its leading bit */
    if (!(i & 0x7fffffffu) || (i & 0x7f800000u) == 0x7f800000u) { e = 0; return x; }
    e = int(i >> 23 & 255) - 126 - low;
    return bn_bits_float((i & 0x807fffffu) | 0x3f000000u);
}
#else
#define bn_nextafter __builtin_nextafterf
BN_FN float bn_frexp(float x, int &e) { return __builtin_frexpf(x, &e); }
#endif
BN_FN float bn_fdim(float x, float y) { return x > y ? x - y : 0.0f; }

BN_F1(floor, __builtin_floorf(x), BN_WRAP(__builtin_elementwise_floor(x)))
BN_F1(ceil, __builtin_ceilf(x), BN_WRAP(__builtin_elementwise_ceil(x)))
BN_F1(trunc, __builtin_truncf(x), BN_WRAP(__builtin_elementwise_trunc(x)))
BN_F1(rint, __builtin_roundevenf(x), BN_WRAP(__builtin_elementwise_roundeven(x)))
BN_F1(fabs, __builtin_fabsf(x), BN_WRAP(__builtin_elementwise_abs(x)))
BN_F1(sqrt, __builtin_sqrtf(x), BN_WRAP(__builtin_elementwise_sqrt(x)))
BN_F1(rsqrt, 1.0f / __builtin_sqrtf(x), BN_WRAP(1.0f / __builtin_elementwise_sqrt(x)))
BN_F1E(round, __builtin_roundf)
BN_F1E(sin, __builtin_sinf) BN_F1E(cos, __builtin_cosf) BN_F1E(tan, __builtin_tanf)
BN_F1E(asin, __builtin_asinf) BN_F1E(acos, __builtin_acosf) BN_F1E(atan, __builtin_atanf)
BN_F1E(sinh, __builtin_sinhf) BN_F1E(cosh, __builtin_coshf) BN_F1E(tanh, __builtin_tanhf)
BN_F1E(asinh, __builtin_asinhf) BN_F1E(acosh, __builtin_acoshf) BN_F1E(atanh, __builtin_atanhf)
BN_F1E(exp, __builtin_expf) BN_F1E(exp2, __builtin_exp2f) BN_F1E(exp10, bn_exp10)
BN_F1E(log, __builtin_logf) BN_F1E(log2, __builtin_log2f) BN_F1E(log10, __builtin_log10f)
BN_F1E(sinpi, bn_sinpi) BN_F1E(cospi, bn_cospi) BN_F1E(tanpi, bn_tanpi)
BN_F2E(pow, bn_pow) BN_F2E(atan2, __builtin_atan2f) BN_F2E(fmod, __builtin_fmodf)
BN_F2E(copysign, __builtin_copysignf) BN_F2E(nextafter, bn_nextafter)
BN_F2E(powr, bn_powr) BN_F2E(fdim, bn_fdim)
BN_F2E(fmin, __builtin_fminf) BN_F2E(fmax, __builtin_fmaxf)

#define BN_FORMULA1(T, name, e) BN_FN T name(T x) { return e; }
#define BN_FORMULA2(T, name, e) BN_FN T name(T x, T y) { return e; }
#define BN_FORMULA3(T, name, e) BN_FN T name(T x, T y, T z) { return e; }

/* ---- integers ---- */

#define BN_INTS(X, ...) BN_INT_KIND(X, char, __VA_ARGS__) BN_INT_KIND(X, uchar, __VA_ARGS__) BN_INT_KIND(X, short, __VA_ARGS__) \
    BN_INT_KIND(X, ushort, __VA_ARGS__) BN_INT_KIND(X, int, __VA_ARGS__) BN_INT_KIND(X, uint, __VA_ARGS__) \
    BN_INT_KIND(X, long, __VA_ARGS__) BN_INT_KIND(X, ulong, __VA_ARGS__)
#define BN_INT_KIND(X, T, ...) X(T, __VA_ARGS__) X(T##2, __VA_ARGS__) X(T##3, __VA_ARGS__) X(T##4, __VA_ARGS__)

BN_FN constexpr bool bn_pick(bool c, bool a, bool b) { return c ? a : b; }
template<class T, BN_SCALAR(T, float)> BN_FN constexpr T bn_choose(bool c, T a, T b) { return c ? a : b; }
template<class T, int N> BN_FN constexpr vec<T, N> bn_choose(vec<bool, N> c, vec<T, N> a, vec<T, N> b) { return BN_EACH(T, N, c[i] ? a[i] : b[i]); }

/* The other one when one is not a number, which programs count on: clamp(NAN, 0, 1) is 0. */
#ifdef BN_GPU
template<class T> struct bn_less { static BN_FN T min(T a, T b) { return __builtin_elementwise_min(a, b); } static BN_FN T max(T a, T b) { return __builtin_elementwise_max(a, b); } };
template<class T, int N> struct bn_less<vec<T, N>> {
    typedef vec<T, N> V;
    static BN_FN V min(V a, V b) { return V::bn_make(__builtin_elementwise_min(a.bn_v, b.bn_v)); }
    static BN_FN V max(V a, V b) { return V::bn_make(__builtin_elementwise_max(a.bn_v, b.bn_v)); }
};
#else
template<class T> struct bn_less { static BN_FN T min(T a, T b) { return a <= b || b != b ? a : b; } static BN_FN T max(T a, T b) { return a >= b || b != b ? a : b; } };
template<class T, int N> struct bn_less<vec<T, N>> {
    typedef vec<T, N> V;
    static BN_FN V min(V a, V b) { return V::bn_make((a.bn_v <= b.bn_v) | (b.bn_v != b.bn_v) ? a.bn_v : b.bn_v); }
    static BN_FN V max(V a, V b) { return V::bn_make((a.bn_v >= b.bn_v) | (b.bn_v != b.bn_v) ? a.bn_v : b.bn_v); }
};
#endif
BN_FLOATS(BN_FORMULA2, min, bn_less<decltype(x)>::min(x, y))
BN_FLOATS(BN_FORMULA2, max, bn_less<decltype(x)>::max(x, y))
BN_INTS(BN_FORMULA2, min, bn_less<decltype(x)>::min(x, y))
BN_INTS(BN_FORMULA2, max, bn_less<decltype(x)>::max(x, y))
BN_FLOATS(BN_FORMULA3, clamp, min(max(x, y), z))
BN_INTS(BN_FORMULA3, clamp, min(max(x, y), z))
BN_FLOATS(BN_FORMULA1, abs, fabs(x))
#define BN_IABS(T, name, e) BN_FN T name(T x) { return bn_iabs(x); }
template<class T, BN_SCALAR(T, float)> BN_FN T bn_iabs(T x) { return x < T(0) ? T(-x) : x; }
template<class T, int N> BN_FN vec<T, N> bn_iabs(vec<T, N> x) { return BN_EACH(T, N, bn_iabs(x[i])); }
BN_INTS(BN_IABS, abs, 0)
#define BN_MIN3(T, name, e) BN_FN T min3(T x, T y, T z) { return min(x, min(y, z)); } \
    BN_FN T max3(T x, T y, T z) { return max(x, max(y, z)); } \
    BN_FN T median3(T x, T y, T z) { return max(min(x, y), min(max(x, y), z)); }
BN_FLOATS(BN_MIN3, , ) BN_INTS(BN_MIN3, , )

BN_FN float fmin3(float a, float b, float c) { return fmin(a, fmin(b, c)); }
BN_FN float fmax3(float a, float b, float c) { return fmax(a, fmax(b, c)); }

#define BN_BITS(name, body) \
    template<class T, typename bn_if<bn_num<T>::ok, int>::type = 0> BN_FN T name(T x) { return T(body); } \
    template<class T, int N> BN_FN vec<T, N> name(vec<T, N> x) { return BN_EACH(T, N, name(x[i])); }
template<class T> BN_FN ulong bn_zext(T x) { return ulong(x) & (sizeof(T) == 8 ? ~0ul : (1ul << (sizeof(T) * 8 & 63)) - 1); }
BN_BITS(popcount, __builtin_popcountl(bn_zext(x)))
BN_BITS(clz, bn_zext(x) ? __builtin_clzl(bn_zext(x)) - (64 - int(sizeof(T)) * 8) : int(sizeof(T)) * 8)
BN_BITS(ctz, bn_zext(x) ? __builtin_ctzl(bn_zext(x)) : int(sizeof(T)) * 8)
BN_BITS(reverse_bits, __builtin_bitreverse64(bn_zext(x)) >> (64 - sizeof(T) * 8))
template<class T, typename bn_if<bn_num<T>::ok, int>::type = 0> BN_FN T extract_bits(T x, uint offset, uint bits) {
    if (!bits) return T(0);
    uint w = sizeof(T) * 8, n = bits > w ? w : bits, o = offset + n > w ? w - n : offset;
    return T(T(ulong(x) << (w - n - o)) >> (w - n));
}
template<class T, int N> BN_FN vec<T, N> extract_bits(vec<T, N> x, uint offset, uint bits) { return BN_EACH(T, N, extract_bits(x[i], offset, bits)); }
template<class T, typename bn_if<bn_num<T>::ok, int>::type = 0> BN_FN T insert_bits(T base, T insert, uint offset, uint bits) {
    ulong m = (bits >= 64 ? ~0ul : (1ul << bits) - 1) << (offset & 63);
    return T((ulong(base) & ~m) | ((ulong(insert) << (offset & 63)) & m));
}
template<class T, int N> BN_FN vec<T, N> insert_bits(vec<T, N> x, vec<T, N> y, uint offset, uint bits) { return BN_EACH(T, N, insert_bits(x[i], y[i], offset, bits)); }
template<class T, typename bn_if<bn_num<T>::ok, int>::type = 0> BN_FN T rotate(T x, T by) {
    uint w = sizeof(T) * 8, n = uint(by) & (w - 1);
    return n ? T((bn_zext(x) << n) | (bn_zext(x) >> (w - n))) : x;
}
template<class T, int N> BN_FN vec<T, N> rotate(vec<T, N> x, vec<T, N> by) { return BN_EACH(T, N, rotate(x[i], by[i])); }
BN_FN int mul_hi(int a, int b) { return int((long(a) * long(b)) >> 32); }
BN_FN uint mul_hi(uint a, uint b) { return uint((ulong(a) * ulong(b)) >> 32); }
template<class T, int N> BN_FN vec<T, N> mul_hi(vec<T, N> a, vec<T, N> b) { return BN_EACH(T, N, mul_hi(a[i], b[i])); }
template<class T, typename bn_if<bn_num<T>::ok, int>::type = 0> BN_FN T absdiff(T a, T b) { return a < b ? b - a : a - b; }
template<class T, int N> BN_FN vec<T, N> absdiff(vec<T, N> a, vec<T, N> b) { return max(a, b) - min(a, b); }
template<class T> BN_FN T bn_largest(T) { return T(-1) < T(0) ? T(~0ul >> (65 - sizeof(T) * 8)) : T(~0ul); }
template<class T> BN_FN T bn_smallest(T) { return T(-1) < T(0) ? T(~bn_largest(T(0))) : T(0); }
template<class T, typename bn_if<bn_num<T>::ok, int>::type = 0> BN_FN T addsat(T a, T b) { T r; return __builtin_add_overflow(a, b, &r) ? (b < T(0) ? T(bn_smallest(r)) : T(bn_largest(r))) : r; }
template<class T, typename bn_if<bn_num<T>::ok, int>::type = 0> BN_FN T subsat(T a, T b) { T r; return __builtin_sub_overflow(a, b, &r) ? (b < T(0) || a > b ? T(bn_largest(r)) : T(bn_smallest(r))) : r; }
template<class T, int N> BN_FN vec<T, N> addsat(vec<T, N> a, vec<T, N> b) { return BN_EACH(T, N, addsat(a[i], b[i])); }
template<class T, int N> BN_FN vec<T, N> subsat(vec<T, N> a, vec<T, N> b) { return BN_EACH(T, N, subsat(a[i], b[i])); }
template<class T> BN_FN T mad(T a, T b, T c) { return a * b + c; }

/* ---- common functions ---- */

#define BN_FRACT(T, name, below_one) BN_FN T fract(T x) { return min(x - floor(x), T(below_one)); }
BN_FRACT(float, , 0x1.fffffep-1f) BN_FRACT(float2, , 0x1.fffffep-1f) BN_FRACT(float3, , 0x1.fffffep-1f) BN_FRACT(float4, , 0x1.fffffep-1f)
BN_FRACT(half, , 0x1.ffcp-1f) BN_FRACT(half2, , 0x1.ffcp-1f) BN_FRACT(half3, , 0x1.ffcp-1f) BN_FRACT(half4, , 0x1.ffcp-1f)
BN_FLOATS(BN_FORMULA1, saturate, min(max(x, decltype(x)(0)), decltype(x)(1)))
BN_FLOATS(BN_FORMULA3, mix, x + (y - x) * z)
BN_FLOATS(BN_FORMULA3, fma, x * y + z)
BN_FLOATS(BN_FORMULA2, step, bn_choose(y < x, decltype(x)(0), decltype(x)(1)))
#define BN_SMOOTHSTEP(T, name, e) BN_FN T smoothstep(T a, T b, T x) { T t = saturate((x - a) / (b - a)); return t * t * (T(3) - T(2) * t); }
BN_FLOATS(BN_SMOOTHSTEP, , )
#define BN_SIGN(T, name, e) BN_FN T sign(T x) { return bn_choose(x > T(0), T(1), bn_choose(x < T(0), T(-1), T(0))); }
BN_FLOATS(BN_SIGN, , )
#define BN_REFS(T, name, e) \
    BN_FN T modf(T x, T &whole) { whole = trunc(x); return x - whole; } \
    BN_FN T sincos(T x, T &c) { c = cos(x); return sin(x); }
BN_FLOATS(BN_REFS, , )
BN_FN float frexp(float x, int &e) { return bn_frexp(x, e); }
template<int N> BN_FN vec<float, N> frexp(vec<float, N> x, vec<int, N> &e) { return BN_EACH(float, N, frexp(x[i], e[i])); }
BN_FN float ldexp(float x, int e) { return __builtin_ldexpf(x, e); }
template<int N> BN_FN vec<float, N> ldexp(vec<float, N> x, vec<int, N> e) { return BN_EACH(float, N, ldexp(x[i], e[i])); }

/* ---- geometry ---- */

#define BN_GEOMETRY(T, V) \
    BN_FN T dot(V a, V b) { return bn_sum(a * b); } \
    BN_FN T length_squared(V a) { return dot(a, a); } \
    BN_FN T length(V a) { return sqrt(dot(a, a)); } \
    BN_FN T distance_squared(V a, V b) { return length_squared(a - b); } \
    BN_FN T distance(V a, V b) { return length(a - b); } \
    BN_FN V normalize(V a) { return a * rsqrt(dot(a, a)); } \
    BN_FN V reflect(V i, V n) { return i - n * (T(2) * dot(n, i)); } \
    BN_FN V refract(V i, V n, T eta) { \
        T d = dot(n, i), k = T(1) - eta * eta * (T(1) - d * d); \
        return k < T(0) ? V(T(0)) : i * eta - n * (eta * d + sqrt(k)); \
    } \
    BN_FN V faceforward(V n, V i, V r) { return dot(r, i) < T(0) ? n : -n; }
BN_GEOMETRY(float, float2) BN_GEOMETRY(float, float3) BN_GEOMETRY(float, float4)
BN_GEOMETRY(half, half2) BN_GEOMETRY(half, half3) BN_GEOMETRY(half, half4)
BN_FN float3 cross(float3 a, float3 b) { return a.yzx * b.zxy - a.zxy * b.yzx; }
BN_FN half3 cross(half3 a, half3 b) { return a.yzx * b.zxy - a.zxy * b.yzx; }

/* ---- relations ---- */

BN_FN bool all(bool a) { return a; }
BN_FN bool any(bool a) { return a; }
BN_FN bool all(bool2 a) { return a.x && a.y; }
BN_FN bool all(bool3 a) { return a.x && a.y && a.z; }
BN_FN bool all(bool4 a) { return a.x && a.y && a.z && a.w; }
BN_FN bool any(bool2 a) { return a.x || a.y; }
BN_FN bool any(bool3 a) { return a.x || a.y || a.z; }
BN_FN bool any(bool4 a) { return a.x || a.y || a.z || a.w; }
template<class T, typename bn_if<bn_num<T>::ok, int>::type = 0> BN_FN T select(T a, T b, bool c) { return c ? b : a; }
template<class T, int N> BN_FN vec<T, N> select(vec<T, N> a, vec<T, N> b, vec<bool, N> c) { return bn_choose(c, b, a); }
template<class T, int N> BN_FN vec<T, N> select(vec<T, N> a, vec<T, N> b, bool c) { return c ? b : a; }
#define BN_CLASS(name, e) \
    BN_FN bool name(float x) { return e; } \
    BN_FN bool name(half h) { float x = h; return e; } \
    template<class T, int N> BN_FN vec<bool, N> name(vec<T, N> v) { return BN_EACH(bool, N, name(v[i])); }
BN_CLASS(isnan, __builtin_isnan(x)) BN_CLASS(isinf, __builtin_isinf(x)) BN_CLASS(isfinite, __builtin_isfinite(x))
BN_CLASS(isnormal, __builtin_isnormal(x)) BN_CLASS(signbit, __builtin_signbit(x))
template<class T> BN_FN auto isordered(T a, T b) { return !isnan(a) && !isnan(b); }
template<class T> BN_FN auto isunordered(T a, T b) { return isnan(a) || isnan(b); }

/* ---- derivatives, and leaving a fragment ---- */

BN_FN bn_f4 bn_to4(float v) { return (bn_f4){v, 0, 0, 0}; }
BN_FN bn_f4 bn_to4(float2 v) { return (bn_f4){v.x, v.y, 0, 0}; }
BN_FN bn_f4 bn_to4(float3 v) { return (bn_f4){v.x, v.y, v.z, 0}; }
BN_FN bn_f4 bn_to4(float4 v) { return (bn_f4){v.x, v.y, v.z, v.w}; }
BN_FN void bn_from4(bn_f4 r, float &v) { v = r[0]; }
BN_FN void bn_from4(bn_f4 r, float2 &v) { v = float2(r[0], r[1]); }
BN_FN void bn_from4(bn_f4 r, float3 &v) { v = float3(r[0], r[1], r[2]); }
BN_FN void bn_from4(bn_f4 r, float4 &v) { v = float4(r[0], r[1], r[2], r[3]); }
#define BN_DERIVATIVE(F, H) \
    BN_FN F dfdx(F v) { F r; bn_from4(bn_ddx(bn_to4(v)), r); return r; } \
    BN_FN F dfdy(F v) { F r; bn_from4(bn_ddy(bn_to4(v)), r); return r; } \
    BN_FN F fwidth(F v) { return fabs(dfdx(v)) + fabs(dfdy(v)); } \
    BN_FN H dfdx(H v) { return H(dfdx(F(v))); } \
    BN_FN H dfdy(H v) { return H(dfdy(F(v))); } \
    BN_FN H fwidth(H v) { return H(fwidth(F(v))); }
BN_DERIVATIVE(float, half) BN_DERIVATIVE(float2, half2) BN_DERIVATIVE(float3, half3) BN_DERIVATIVE(float4, half4)
BN_FN void discard_fragment() { bn_discard(); }
BN_FN bool simd_is_helper_thread() { return bn_helper(); }

/* ---- packing ---- */

#define BN_PACK(bits, n, U, S, V) \
    BN_FN V unpack_unorm##n##x##bits##_to_float(U v) { return BN_EACH(float, n, float((v >> (i * bits)) & ((1u << bits) - 1)) / float((1u << bits) - 1)); } \
    BN_FN V unpack_snorm##n##x##bits##_to_float(U v) { return BN_EACH(float, n, max(float(S(v >> (i * bits))) / float((1u << (bits - 1)) - 1), -1.0f)); } \
    BN_FN U pack_float_to_unorm##n##x##bits(V v) { U r = 0; for (int i = 0; i < n; i++) r |= U(rint(saturate(v[i]) * float((1u << bits) - 1))) << (i * bits); return r; } \
    BN_FN U pack_float_to_snorm##n##x##bits(V v) { U r = 0; for (int i = 0; i < n; i++) r |= (U(int(rint(clamp(v[i], -1.0f, 1.0f) * float((1u << (bits - 1)) - 1)))) & ((1u << bits) - 1)) << (i * bits); return r; }
BN_PACK(8, 4, uint, int8_t, float4)
BN_PACK(16, 2, uint, short, float2)
BN_FN float bn_from_srgb(float c) { return c <= 0.04045f ? c / 12.92f : __builtin_powf((c + 0.055f) / 1.055f, 2.4f); }
BN_FN float bn_to_srgb(float c) { return c <= 0.0031308f ? c * 12.92f : 1.055f * __builtin_powf(c, 1.0f / 2.4f) - 0.055f; }
BN_FN float4 unpack_unorm4x8_srgb_to_float(uint v) { float4 c = unpack_unorm4x8_to_float(v); return float4(bn_from_srgb(c.x), bn_from_srgb(c.y), bn_from_srgb(c.z), c.w); }
BN_FN uint pack_float_to_srgb_unorm4x8(float4 c) { c = saturate(c); return pack_float_to_unorm4x8(float4(bn_to_srgb(c.x), bn_to_srgb(c.y), bn_to_srgb(c.z), c.w)); }
BN_FN float4 unpack_unorm10a2_to_float(uint v) { return float4(float(v & 1023) / 1023.0f, float((v >> 10) & 1023) / 1023.0f, float((v >> 20) & 1023) / 1023.0f, float(v >> 30) / 3.0f); }
BN_FN uint pack_float_to_unorm10a2(float4 c) { c = saturate(c); return uint(rint(c.x * 1023.0f)) | uint(rint(c.y * 1023.0f)) << 10 | uint(rint(c.z * 1023.0f)) << 20 | uint(rint(c.w * 3.0f)) << 30; }
BN_FN half4 unpack_unorm4x8_to_half(uint v) { return half4(unpack_unorm4x8_to_float(v)); }
BN_FN uint pack_half_to_unorm4x8(half4 v) { return pack_float_to_unorm4x8(float4(v)); }

/* ---- atomics and barriers ---- */

enum memory_order { memory_order_relaxed, memory_order_acquire, memory_order_release, memory_order_acq_rel, memory_order_seq_cst };
enum class mem_flags { mem_none = 0, mem_device = 1, mem_threadgroup = 2, mem_texture = 4, mem_threadgroup_imageblock = 8 };
BN_FN constexpr mem_flags operator|(mem_flags a, mem_flags b) { return mem_flags(int(a) | int(b)); }
BN_FN constexpr mem_flags operator&(mem_flags a, mem_flags b) { return mem_flags(int(a) & int(b)); }
enum class memory_scope { memory_scope_threadgroup, memory_scope_device, memory_scope_simdgroup };
BN_FN void threadgroup_barrier(mem_flags) { bn_group_barrier(); }
BN_FN void threadgroup_barrier(mem_flags, memory_scope) { bn_group_barrier(); }
BN_FN void simdgroup_barrier(mem_flags) {}
BN_FN void atomic_thread_fence(mem_flags, memory_order = memory_order_relaxed) { __atomic_thread_fence(__ATOMIC_SEQ_CST); }

template<class T> struct _atomic {
    typedef T bn_value_type;
    T bn_a;
};
template<class T> using atomic = _atomic<T>;
typedef _atomic<int> atomic_int;
typedef _atomic<uint> atomic_uint;
typedef _atomic<bool> atomic_bool;
typedef _atomic<float> atomic_float;
typedef _atomic<ulong> atomic_ulong;
template<class A> struct bn_atomic;
template<class T> struct bn_atomic<_atomic<T>> { typedef T type; };
template<class T> struct bn_atomic<volatile _atomic<T>> { typedef T type; };
template<class T> struct bn_atomic<const _atomic<T>> { typedef T type; };
template<class T> struct bn_atomic<const volatile _atomic<T>> { typedef T type; };
#define BN_AT(A) typename bn_atomic<A>::type
#define BN_ANY(A) typename bn_atomic<A>::type *bn_ = nullptr
template<class A, class B> BN_FN void atomic_store_explicit(A *p, B v, memory_order) { BN_AT(A) x = v; __atomic_store((BN_AT(A) *)&p->bn_a, &x, __ATOMIC_RELAXED); }
template<class A> BN_FN BN_AT(A) atomic_load_explicit(A *p, memory_order) { BN_AT(A) x; __atomic_load((const BN_AT(A) *)&p->bn_a, &x, __ATOMIC_RELAXED); return x; }
template<class A, class B> BN_FN BN_AT(A) atomic_exchange_explicit(A *p, B v, memory_order) { BN_AT(A) x = v, o; __atomic_exchange((BN_AT(A) *)&p->bn_a, &x, &o, __ATOMIC_SEQ_CST); return o; }
template<class A, class B> BN_FN bool atomic_compare_exchange_weak_explicit(A *p, BN_AT(A) *expected, B v, memory_order, memory_order) {
    BN_AT(A) x = v;
    return __atomic_compare_exchange((BN_AT(A) *)&p->bn_a, expected, &x, true, __ATOMIC_SEQ_CST, __ATOMIC_RELAXED);
}
template<class T, class F> BN_FN T bn_atomic_update(T *p, F f) {
    T o, n;
    __atomic_load(p, &o, __ATOMIC_RELAXED);
    do n = f(o); while (!__atomic_compare_exchange(p, &o, &n, true, __ATOMIC_SEQ_CST, __ATOMIC_RELAXED));
    return o;
}
#ifdef BN_GPU
/* The operation itself where a GPU has it. */
#define BN_ATOMIC(name, e, builtin) \
    template<class A, class B> BN_FN BN_AT(A) name(A *p, B b, memory_order) { \
        BN_AT(A) v = b; \
        if constexpr (bn_num<BN_AT(A)>::integer) return builtin((BN_AT(A) *)&p->bn_a, v, __ATOMIC_RELAXED); \
        else return bn_atomic_update((BN_AT(A) *)&p->bn_a, [=](BN_AT(A) o) __attribute__((always_inline)) { return BN_AT(A)(e); }); \
    }
#else
#define BN_ATOMIC(name, e, builtin) \
    template<class A, class B> BN_FN BN_AT(A) name(A *p, B b, memory_order) { \
        BN_AT(A) v = b; \
        return bn_atomic_update((BN_AT(A) *)&p->bn_a, [=](BN_AT(A) o) __attribute__((always_inline)) { return BN_AT(A)(e); }); \
    }
#endif
BN_ATOMIC(atomic_fetch_add_explicit, o + v, __atomic_fetch_add) BN_ATOMIC(atomic_fetch_sub_explicit, o - v, __atomic_fetch_sub)
BN_ATOMIC(atomic_fetch_min_explicit, v < o ? v : o, __atomic_fetch_min) BN_ATOMIC(atomic_fetch_max_explicit, o < v ? v : o, __atomic_fetch_max)
BN_ATOMIC(atomic_fetch_and_explicit, o &v, __atomic_fetch_and) BN_ATOMIC(atomic_fetch_or_explicit, o | v, __atomic_fetch_or)
BN_ATOMIC(atomic_fetch_xor_explicit, o ^ v, __atomic_fetch_xor)

/* A SIMD group here is one thread. */
#define BN_SIMD(name) template<class T> BN_FN T name(T v) { return v; }
BN_SIMD(simd_sum) BN_SIMD(simd_min) BN_SIMD(simd_max) BN_SIMD(simd_product) BN_SIMD(simd_and) BN_SIMD(simd_or) BN_SIMD(simd_xor)
BN_SIMD(simd_broadcast_first) BN_SIMD(simd_prefix_inclusive_sum)
template<class T> BN_FN T simd_prefix_exclusive_sum(T) { return T(0); }
template<class T> BN_FN T simd_broadcast(T v, ushort) { return v; }
template<class T> BN_FN T simd_shuffle(T v, ushort) { return v; }
BN_FN bool simd_all(bool v) { return v; }
BN_FN bool simd_any(bool v) { return v; }
BN_FN bool simd_is_first() { return true; }

/* ---- arrays ---- */

template<class T, size_t N> struct array {
    typedef T value_type;
    T bn_items[N];
    constexpr T &operator[](size_t i) { return bn_items[i]; }
    constexpr const T &operator[](size_t i) const { return bn_items[i]; }
    constexpr size_t size() const { return N; }
    constexpr T *data() { return bn_items; }
    constexpr const T *data() const { return bn_items; }
    constexpr T *begin() { return bn_items; }
    constexpr T *end() { return bn_items + N; }
    constexpr const T *begin() const { return bn_items; }
    constexpr const T *end() const { return bn_items + N; }
};

template<class T> struct numeric_limits;
#define BN_LIMITS(T, lo, hi, eps) \
    template<> struct numeric_limits<T> { \
        static constexpr T min() { return lo; } static constexpr T max() { return hi; } \
        static constexpr T lowest() { return bn_num<T>::integer ? T(lo) : T(-(hi)); } static constexpr T epsilon() { return eps; } \
        static constexpr T infinity() { return T(__builtin_inff()); } static constexpr T quiet_NaN() { return T(__builtin_nanf("")); } \
    };
BN_LIMITS(float, __FLT_MIN__, __FLT_MAX__, __FLT_EPSILON__) BN_LIMITS(half, __FLT16_MIN__, __FLT16_MAX__, __FLT16_EPSILON__)
#define BN_ILIMITS(T, lo, hi) \
    template<> struct numeric_limits<T> { \
        static constexpr T min() { return lo; } static constexpr T max() { return hi; } static constexpr T lowest() { return lo; } \
    };
BN_ILIMITS(int, -2147483647 - 1, 2147483647) BN_ILIMITS(uint, 0, 4294967295u) BN_ILIMITS(short, -32768, 32767) BN_ILIMITS(ushort, 0, 65535)
BN_ILIMITS(char, -128, 127) BN_ILIMITS(uchar, 0, 255) BN_ILIMITS(long, -9223372036854775807l - 1, 9223372036854775807l) BN_ILIMITS(ulong, 0, ~0ul)

template<class A, class B> struct is_same { static constexpr bool value = bn_same<A, B>::ok; };
template<class A, class B> constexpr bool is_same_v = bn_same<A, B>::ok;
template<bool B, class T = void> using enable_if_t = typename bn_if<B, T>::type;
template<bool B, class T = void> struct enable_if : bn_if<B, T> {};
template<bool B, class T, class F> struct conditional { typedef T type; };
template<class T, class F> struct conditional<false, T, F> { typedef F type; };
template<bool B, class T, class F> using conditional_t = typename conditional<B, T, F>::type;
template<class T> struct is_floating_point { static constexpr bool value = bn_num<T>::ok && !bn_num<T>::integer; };
template<class T> struct is_integral { static constexpr bool value = bn_num<T>::ok && bn_num<T>::integer; };
template<class T, T V> struct integral_constant { static constexpr T value = V; };
typedef integral_constant<bool, true> true_type;
typedef integral_constant<bool, false> false_type;
template<class T> struct remove_const { typedef typename bn_plain<T>::type type; };
template<class T> struct remove_reference { typedef T type; };
template<class T> struct remove_reference<T &> { typedef T type; };

/* ---- samplers ---- */

enum class coord { normalized, pixel };
enum class filter { nearest, linear, bicubic };
enum class min_filter { nearest, linear, bicubic };
enum class mag_filter { nearest, linear, bicubic };
enum class mip_filter { none, nearest, linear };
enum class address { clamp_to_edge = 0, mirrored_repeat = 3, repeat = 2, clamp_to_zero = 4, clamp_to_border = 5 };
enum class s_address { clamp_to_edge = 0, mirrored_repeat = 3, repeat = 2, clamp_to_zero = 4, clamp_to_border = 5 };
enum class t_address { clamp_to_edge = 0, mirrored_repeat = 3, repeat = 2, clamp_to_zero = 4, clamp_to_border = 5 };
enum class r_address { clamp_to_edge = 0, mirrored_repeat = 3, repeat = 2, clamp_to_zero = 4, clamp_to_border = 5 };
enum class border_color { transparent_black, opaque_black, opaque_white };
enum class compare_func { never, less, equal, less_equal, greater, not_equal, greater_equal, always, none = never };
enum class reduction { weighted_average, minimum, maximum };
struct max_anisotropy { int bn_v; constexpr explicit max_anisotropy(int v) : bn_v(v) {} };
struct lod_clamp { float bn_lo, bn_hi; constexpr lod_clamp(float a, float b) : bn_lo(a), bn_hi(b) {} };

struct sampler {
    uint64_t bn_s;
    constexpr sampler() : bn_s(BN_SAMP_DEFAULT) {}
    template<class A, class... O, typename bn_if<!bn_same<typename bn_plain<A>::type, sampler>::ok, int>::type = 0>
    constexpr sampler(A a, O... o) : bn_s(BN_SAMP_DEFAULT) { bn_set(a); (bn_set(o), ...); }
private:
    constexpr void bn_bits(int shift, int bits, uint64_t v) { bn_s = (bn_s & ~(((1ull << bits) - 1) << shift)) | (v << shift); }
    constexpr void bn_set(coord v) { bn_bits(13, 1, v == coord::pixel); }
    constexpr void bn_set(filter v) { bn_bits(0, 2, v == filter::nearest ? 0 : 3); }
    constexpr void bn_set(mag_filter v) { bn_bits(0, 1, v != mag_filter::nearest); }
    constexpr void bn_set(min_filter v) { bn_bits(1, 1, v != min_filter::nearest); }
    constexpr void bn_set(mip_filter v) { bn_bits(BN_SAMP_MIP_SHIFT, 2, uint64_t(v)); }
    constexpr void bn_set(address v) { bn_set(s_address(v)); bn_set(t_address(v)); bn_set(r_address(v)); }
    constexpr void bn_set(s_address v) { bn_bits(BN_SAMP_S_SHIFT, 3, uint64_t(v)); }
    constexpr void bn_set(t_address v) { bn_bits(BN_SAMP_T_SHIFT, 3, uint64_t(v)); }
    constexpr void bn_set(r_address v) { bn_bits(BN_SAMP_R_SHIFT, 3, uint64_t(v)); }
    constexpr void bn_set(border_color v) { bn_bits(BN_SAMP_BORDER_SHIFT, 2, uint64_t(v)); }
    constexpr void bn_set(compare_func v) { bn_bits(BN_SAMP_COMPARE_SHIFT, 3, uint64_t(v)); }
    constexpr void bn_set(reduction) {}
    constexpr void bn_set(max_anisotropy v) { bn_bits(BN_SAMP_ANISO_SHIFT, 4, v.bn_v > 16 ? 15 : v.bn_v < 1 ? 0 : v.bn_v - 1); }
    constexpr void bn_set(lod_clamp v) { bn_bits(BN_SAMP_LOD_MIN_SHIFT, 8, bn_lod(v.bn_lo)); bn_bits(BN_SAMP_LOD_MAX_SHIFT, 8, bn_lod(v.bn_hi)); }
    static constexpr uint64_t bn_lod(float v) { return v <= 0 ? 0 : v >= 15.9f ? 255 : uint64_t(v * 16.0f); }
};

/* ---- textures ---- */

enum class access { read = 0, read_write = 1, write = 2, sample = 3 };
enum class component { x, y, z, w };
enum class depth_format { depth_float };
struct bias { float bn_v; constexpr explicit bias(float v) : bn_v(v) {} };
struct level { float bn_v; constexpr explicit level(float v) : bn_v(v) {} };
struct min_lod_clamp { float bn_v; constexpr explicit min_lod_clamp(float v) : bn_v(v) {} };
struct gradient2d { float2 bn_dx, bn_dy; gradient2d(float2 a, float2 b) : bn_dx(a), bn_dy(b) {} };
struct gradient3d { float3 bn_dx, bn_dy; gradient3d(float3 a, float3 b) : bn_dx(a), bn_dy(b) {} };
struct gradientcube { float3 bn_dx, bn_dy; gradientcube(float3 a, float3 b) : bn_dx(a), bn_dy(b) {} };

/* Texels cross in four lanes: floats, or the bits of integers. */
template<class T> BN_FN vec<T, 4> bn_texel(bn_f4 v) {
    if constexpr (bn_num<T>::integer) return vec<T, 4>(int4::bn_make((typename int4::bn_ev)v));
    else return vec<T, 4>(float4::bn_make(v));
}
template<class T> BN_FN bn_f4 bn_untexel(vec<T, 4> v) {
    if constexpr (bn_num<T>::integer) return (bn_f4)int4(v).bn_v;
    else return float4(v).bn_v;
}
BN_FN bn_i4 bn_offset(int v) { return (bn_i4){v, 0, 0, 0}; }
BN_FN bn_i4 bn_offset(int2 v) { return (bn_i4){v.x, v.y, 0, 0}; }
BN_FN bn_i4 bn_offset(int3 v) { return (bn_i4){v.x, v.y, v.z, 0}; }
BN_FN bn_f4 bn_at(float c, float layer) { return (bn_f4){c, 0, 0, layer}; }
BN_FN bn_f4 bn_at(float2 c, float layer) { return (bn_f4){c.x, c.y, 0, layer}; }
BN_FN bn_f4 bn_at(float3 c, float layer) { return (bn_f4){c.x, c.y, c.z, layer}; }
BN_FN bn_i4 bn_iat(uint c, uint layer) { return (bn_i4){int(c), 0, 0, int(layer)}; }
BN_FN bn_i4 bn_iat(uint2 c, uint layer) { return (bn_i4){int(c.x), int(c.y), 0, int(layer)}; }
BN_FN bn_i4 bn_iat(uint3 c, uint layer) { return (bn_i4){int(c.x), int(c.y), int(c.z), int(layer)}; }

/* The options after a sample's coordinates, in the order the language has them. */
struct bn_options { float bias = 0, min_lod = 0, level = 0; int how = 0; bn_f4 dx = {}, dy = {}; };
BN_FN void bn_option(bn_options &o, bias v) { o.bias = v.bn_v; }
BN_FN void bn_option(bn_options &o, level v) { o.level = v.bn_v; o.how = 1; }
BN_FN void bn_option(bn_options &o, min_lod_clamp v) { o.min_lod = v.bn_v; }
BN_FN void bn_option(bn_options &o, gradient2d v) { o.dx = bn_to4(v.bn_dx); o.dy = bn_to4(v.bn_dy); o.how = 2; }
BN_FN void bn_option(bn_options &o, gradient3d v) { o.dx = bn_to4(v.bn_dx); o.dy = bn_to4(v.bn_dy); o.how = 2; }
BN_FN void bn_option(bn_options &o, gradientcube v) { o.dx = bn_to4(v.bn_dx); o.dy = bn_to4(v.bn_dy); o.how = 2; }
template<class O> struct bn_is_option { static constexpr bool ok = false; };
template<> struct bn_is_option<bias> { static constexpr bool ok = true; };
template<> struct bn_is_option<level> { static constexpr bool ok = true; };
template<> struct bn_is_option<min_lod_clamp> { static constexpr bool ok = true; };
template<> struct bn_is_option<gradient2d> { static constexpr bool ok = true; };
template<> struct bn_is_option<gradient3d> { static constexpr bool ok = true; };
template<> struct bn_is_option<gradientcube> { static constexpr bool ok = true; };
#define BN_OPT(O) typename bn_if<bn_is_option<O>::ok, int>::type = 0

/* What the renderer has to be told of a texture: all of its place, or its shape as well. */
#define BN_SHAPE(type, depth, kind, access) (uint(type) | uint(depth) << 4 | uint(kind) << 5 | (access) << 8)
#ifdef BN_GPU
#define BN_THIS bn_shape, bn_t
#define BN_PASS shape, t
#else
#define BN_IMAGE const bn_tex *t
#define BN_THIS bn_t
#define BN_PASS t
#endif
BN_FN bn_f4 bn_sample(BN_IMAGE, sampler s, bn_f4 at, bn_i4 off, const bn_options &o) {
    return o.how == 0 ? bn_image_sample(BN_PASS, s.bn_s, at, off, o.bias, o.min_lod)
         : o.how == 1 ? bn_image_sample_level(BN_PASS, s.bn_s, at, off, o.level)
                      : bn_image_sample_grad(BN_PASS, s.bn_s, at, off, o.dx, o.dy, o.min_lod);
}
BN_FN float bn_compare(BN_IMAGE, sampler s, bn_f4 at, bn_i4 off, float ref, const bn_options &o) {
    return o.how == 0 ? bn_image_compare(BN_PASS, s.bn_s, at, off, ref, o.bias, o.min_lod) : bn_image_compare_level(BN_PASS, s.bn_s, at, off, ref, o.level);
}

/* One texture class for all shapes: C is the coordinates' type, I the
 * texel's, F an offset's, Array whether a layer follows the coordinates,
 * and D whether a texel is a single depth. */
template<class T, access A, class C, class I, class F, bool Array, bool D, int Type> struct bn_texture {
    typedef typename conditional<D, T, vec<T, 4>>::type R;
    const bn_tex *bn_t;
    static constexpr uint bn_shape = BN_SHAPE(Type, D, bn_num<T>::integer ? T(-1) < T(0) ? 1 : 2 : 0, uint(A));
    static BN_FN R bn_ret(bn_f4 v) { if constexpr (D) return T(v[0]); else return bn_texel<T>(v); }

    BN_FN uint get_width(uint lod = 0) const { return bn_image_size(BN_THIS, 0, lod); }
    BN_FN uint get_height(uint lod = 0) const { return bn_image_size(BN_THIS, 1, lod); }
    BN_FN uint get_depth(uint lod = 0) const { return bn_image_size(BN_THIS, 2, lod); }
    BN_FN uint get_array_size() const { return bn_image_size(BN_THIS, 3, 0) / (Type == BN_TEX_CUBE_ARRAY ? 6 : 1); }
    BN_FN uint get_num_mip_levels() const { return bn_image_size(BN_THIS, 4, 0); }
    BN_FN uint get_num_samples() const { return bn_image_size(BN_THIS, 5, 0); }
    BN_FN void fence() const {}

    /* with coordinates alone */
    BN_FN R sample(sampler s, C c) const { static_assert(!Array, "an array texture's sample takes a layer"); return bn_ret(bn_sample(BN_THIS, s, bn_at(c, 0), bn_i4{}, bn_options())); }
    BN_FN R sample(sampler s, C c, F off) const { static_assert(!Array, "layer"); return bn_ret(bn_sample(BN_THIS, s, bn_at(c, 0), bn_offset(off), bn_options())); }
    template<class O, BN_OPT(O)> BN_FN R sample(sampler s, C c, O a, F off = F(0)) const { bn_options o; bn_option(o, a); return bn_ret(bn_sample(BN_THIS, s, bn_at(c, 0), bn_offset(off), o)); }
    template<class O, class P, BN_OPT(O), BN_OPT(P)> BN_FN R sample(sampler s, C c, O a, P b, F off = F(0)) const { bn_options o; bn_option(o, a); bn_option(o, b); return bn_ret(bn_sample(BN_THIS, s, bn_at(c, 0), bn_offset(off), o)); }
    /* with a layer */
    template<class L, typename bn_if<Array && bn_num<L>::ok, int>::type = 0> BN_FN R sample(sampler s, C c, L layer) const { return bn_ret(bn_sample(BN_THIS, s, bn_at(c, float(layer)), bn_i4{}, bn_options())); }
    template<class L, typename bn_if<Array && bn_num<L>::ok, int>::type = 0> BN_FN R sample(sampler s, C c, L layer, F off) const { return bn_ret(bn_sample(BN_THIS, s, bn_at(c, float(layer)), bn_offset(off), bn_options())); }
    template<class L, class O, BN_OPT(O), typename bn_if<Array && bn_num<L>::ok, int>::type = 0> BN_FN R sample(sampler s, C c, L layer, O a, F off = F(0)) const { bn_options o; bn_option(o, a); return bn_ret(bn_sample(BN_THIS, s, bn_at(c, float(layer)), bn_offset(off), o)); }
    template<class L, class O, class P, BN_OPT(O), BN_OPT(P), typename bn_if<Array && bn_num<L>::ok, int>::type = 0> BN_FN R sample(sampler s, C c, L layer, O a, P b, F off = F(0)) const { bn_options o; bn_option(o, a); bn_option(o, b); return bn_ret(bn_sample(BN_THIS, s, bn_at(c, float(layer)), bn_offset(off), o)); }

    /* depth comparisons */
    BN_FN T sample_compare(sampler s, C c, float ref) const { static_assert(!Array, "layer"); return T(bn_compare(BN_THIS, s, bn_at(c, 0), bn_i4{}, ref, bn_options())); }
    BN_FN T sample_compare(sampler s, C c, float ref, F off) const { static_assert(!Array, "layer"); return T(bn_compare(BN_THIS, s, bn_at(c, 0), bn_offset(off), ref, bn_options())); }
    template<class O, BN_OPT(O)> BN_FN T sample_compare(sampler s, C c, float ref, O a, F off = F(0)) const { bn_options o; bn_option(o, a); return T(bn_compare(BN_THIS, s, bn_at(c, 0), bn_offset(off), ref, o)); }
    template<class L, typename bn_if<Array && bn_num<L>::ok, int>::type = 0> BN_FN T sample_compare(sampler s, C c, L layer, float ref) const { return T(bn_compare(BN_THIS, s, bn_at(c, float(layer)), bn_i4{}, ref, bn_options())); }
    template<class L, typename bn_if<Array && bn_num<L>::ok, int>::type = 0> BN_FN T sample_compare(sampler s, C c, L layer, float ref, F off) const { return T(bn_compare(BN_THIS, s, bn_at(c, float(layer)), bn_offset(off), ref, bn_options())); }
    template<class L, class O, BN_OPT(O), typename bn_if<Array && bn_num<L>::ok, int>::type = 0> BN_FN T sample_compare(sampler s, C c, L layer, float ref, O a, F off = F(0)) const { bn_options o; bn_option(o, a); return T(bn_compare(BN_THIS, s, bn_at(c, float(layer)), bn_offset(off), ref, o)); }

    /* gathers */
    BN_FN vec<T, 4> gather(sampler s, C c, F off = F(0), component k = component::x) const { static_assert(!Array, "layer"); return bn_texel<T>(bn_image_gather(BN_THIS, s.bn_s, bn_at(c, 0), bn_offset(off), uint(k))); }
    template<class L, typename bn_if<Array && bn_num<L>::ok, int>::type = 0> BN_FN vec<T, 4> gather(sampler s, C c, L layer, F off = F(0), component k = component::x) const { return bn_texel<T>(bn_image_gather(BN_THIS, s.bn_s, bn_at(c, float(layer)), bn_offset(off), uint(k))); }
    BN_FN vec<T, 4> gather_compare(sampler s, C c, float ref, F off = F(0)) const { static_assert(!Array, "layer"); return bn_texel<T>(bn_image_gather_compare(BN_THIS, s.bn_s, bn_at(c, 0), bn_offset(off), ref)); }
    template<class L, typename bn_if<Array && bn_num<L>::ok, int>::type = 0> BN_FN vec<T, 4> gather_compare(sampler s, C c, L layer, float ref, F off = F(0)) const { return bn_texel<T>(bn_image_gather_compare(BN_THIS, s.bn_s, bn_at(c, float(layer)), bn_offset(off), ref)); }

    BN_FN float calculate_clamped_lod(sampler s, C c) const { return bn_image_lod(BN_THIS, s.bn_s, bn_at(c, 0), 1); }
    BN_FN float calculate_unclamped_lod(sampler s, C c) const { return bn_image_lod(BN_THIS, s.bn_s, bn_at(c, 0), 0); }

    /* texels by number: (coord, lod), or (coord, layer, lod) */
    static constexpr bool Cube = Type == BN_TEX_CUBE, CubeArray = Type == BN_TEX_CUBE_ARRAY;
    BN_FN R read(I c, uint lod = 0) const {
        if constexpr (Array) return bn_ret(bn_image_read(BN_THIS, bn_iat(c, lod), 0));
        else if constexpr (Cube) return bn_ret(bn_image_read(BN_THIS, bn_iat(c, lod), 0));
        else return bn_ret(bn_image_read(BN_THIS, bn_iat(c, 0), lod));
    }
    BN_FN R read(I c, uint layer, uint lod) const {
        if constexpr (CubeArray) return bn_ret(bn_image_read(BN_THIS, bn_iat(c, layer + 6 * lod), 0));
        else return bn_ret(bn_image_read(BN_THIS, bn_iat(c, layer), lod));
    }
    BN_FN R read(I c, uint face, uint layer, uint lod) const { return bn_ret(bn_image_read(BN_THIS, bn_iat(c, face + 6 * layer), lod)); }
    BN_FN void write(vec<T, 4> v, I c, uint lod = 0) const {
        if constexpr (Array || Cube) bn_image_write(BN_THIS, bn_iat(c, lod), 0, bn_untexel(v));
        else bn_image_write(BN_THIS, bn_iat(c, 0), lod, bn_untexel(v));
    }
    BN_FN void write(vec<T, 4> v, I c, uint layer, uint lod) const {
        if constexpr (CubeArray) bn_image_write(BN_THIS, bn_iat(c, layer + 6 * lod), 0, bn_untexel(v));
        else bn_image_write(BN_THIS, bn_iat(c, layer), lod, bn_untexel(v));
    }

#ifdef BN_GPU
#define BN_TEX_ATOMIC(name, f, number) \
    BN_FN vec<T, 4> name(I c, vec<T, 4> v) const { return vec<T, 4>(T(bn_image_atomic(BN_THIS, bn_iat(c, 0), number, uint(v.x))), T(0), T(0), T(0)); } \
    BN_FN vec<T, 4> name(I c, uint layer, vec<T, 4> v) const { return vec<T, 4>(T(bn_image_atomic(BN_THIS, bn_iat(c, layer), number, uint(v.x))), T(0), T(0), T(0)); }
#else
#define BN_TEX_ATOMIC(name, f, number) \
    BN_FN vec<T, 4> name(I c, vec<T, 4> v) const { return bn_atomic_at(bn_iat(c, 0), [=](_atomic<T> *p) { return f(p, v.x, memory_order_relaxed); }); } \
    BN_FN vec<T, 4> name(I c, uint layer, vec<T, 4> v) const { return bn_atomic_at(bn_iat(c, layer), [=](_atomic<T> *p) { return f(p, v.x, memory_order_relaxed); }); }
    template<class G> BN_FN vec<T, 4> bn_atomic_at(bn_i4 at, G g) const {
        void *p = bn_image_address(BN_THIS, at, 0);
        return vec<T, 4>(p ? g((_atomic<T> *)p) : T(0), T(0), T(0), T(0));
    }
#endif
    BN_TEX_ATOMIC(atomic_fetch_add, atomic_fetch_add_explicit, 1) BN_TEX_ATOMIC(atomic_fetch_sub, atomic_fetch_sub_explicit, 2)
    BN_TEX_ATOMIC(atomic_fetch_min, atomic_fetch_min_explicit, 6) BN_TEX_ATOMIC(atomic_fetch_max, atomic_fetch_max_explicit, 7)
    BN_TEX_ATOMIC(atomic_fetch_and, atomic_fetch_and_explicit, 3) BN_TEX_ATOMIC(atomic_fetch_or, atomic_fetch_or_explicit, 4)
    BN_TEX_ATOMIC(atomic_fetch_xor, atomic_fetch_xor_explicit, 5) BN_TEX_ATOMIC(atomic_exchange, atomic_exchange_explicit, 0)
    BN_TEX_ATOMIC(atomic_store_all, atomic_exchange_explicit, 0)
    BN_FN vec<T, 4> atomic_load(I c) const { return read(c); }
    BN_FN void atomic_store(vec<T, 4> v, I c) const { atomic_exchange(c, v); }
};

#define BN_TEXTURE(name, C, I, F, Array, D, Type) \
    template<class T, access A = access::sample> struct name : bn_texture<T, A, C, I, F, Array, D, Type> {};
BN_TEXTURE(texture1d, float, uint, int, false, false, BN_TEX_1D)
BN_TEXTURE(texture1d_array, float, uint, int, true, false, BN_TEX_1D_ARRAY)
BN_TEXTURE(texture2d, float2, uint2, int2, false, false, BN_TEX_2D)
BN_TEXTURE(texture2d_array, float2, uint2, int2, true, false, BN_TEX_2D_ARRAY)
BN_TEXTURE(texture3d, float3, uint3, int3, false, false, BN_TEX_3D)
BN_TEXTURE(texturecube, float3, uint2, int2, false, false, BN_TEX_CUBE)
BN_TEXTURE(texturecube_array, float3, uint2, int2, true, false, BN_TEX_CUBE_ARRAY)
BN_TEXTURE(texture_buffer, float, uint, int, false, false, BN_TEX_BUFFER)
BN_TEXTURE(depth2d, float2, uint2, int2, false, true, BN_TEX_2D)
BN_TEXTURE(depth2d_array, float2, uint2, int2, true, true, BN_TEX_2D_ARRAY)
BN_TEXTURE(depthcube, float3, uint2, int2, false, true, BN_TEX_CUBE)
BN_TEXTURE(depthcube_array, float3, uint2, int2, true, true, BN_TEX_CUBE_ARRAY)
template<class T, access A = access::read> struct texture2d_ms : bn_texture<T, A, float2, uint2, int2, false, false, BN_TEX_2D_MS> {};
template<class T, access A = access::read> struct depth2d_ms : bn_texture<T, A, float2, uint2, int2, false, true, BN_TEX_2D_MS> {};
template<class T, access A = access::read> struct texture2d_ms_array : bn_texture<T, A, float2, uint2, int2, true, false, BN_TEX_2D_MS_ARRAY> {};
template<class T> BN_FN bool is_null_texture(const T &t) { return !t.bn_t; }

/* ---- the fast and precise names ---- */

#define BN_USING \
    using metal::abs; using metal::acos; using metal::acosh; using metal::asin; using metal::asinh; using metal::atan; \
    using metal::atan2; using metal::atanh; using metal::ceil; using metal::clamp; using metal::copysign; using metal::cos; \
    using metal::cosh; using metal::cospi; using metal::cross; using metal::distance; using metal::distance_squared; \
    using metal::dot; using metal::exp; using metal::exp10; using metal::exp2; using metal::fabs; using metal::fdim; \
    using metal::floor; using metal::fma; using metal::fmax; using metal::fmin; using metal::fmod; using metal::fract; \
    using metal::frexp; using metal::ldexp; using metal::length; using metal::length_squared; using metal::log; \
    using metal::log10; using metal::log2; using metal::max; using metal::max3; using metal::median3; using metal::min; \
    using metal::min3; using metal::mix; using metal::modf; using metal::normalize; using metal::pow; using metal::powr; \
    using metal::rint; using metal::round; using metal::rsqrt; using metal::saturate; using metal::sign; using metal::sin; \
    using metal::sincos; using metal::sinh; using metal::sinpi; using metal::smoothstep; using metal::sqrt; using metal::step; \
    using metal::tan; using metal::tanh; using metal::tanpi; using metal::trunc;
namespace fast { BN_USING }
namespace precise { BN_USING }
template<class T> BN_FN T mulhi(T a, T b) { return mul_hi(a, b); }
}

/* <simd/simd.h> */
namespace simd {
#define BN_SIMD_NAMES(T) using ::T##2; using ::T##3; using ::T##4;
BN_VECTORS(BN_SIMD_NAMES)
#define BN_SIMD_MATRICES(T) using ::T##2x2; using ::T##2x3; using ::T##2x4; using ::T##3x2; using ::T##3x3; using ::T##3x4; \
    using ::T##4x2; using ::T##4x3; using ::T##4x4;
BN_SIMD_MATRICES(float) BN_SIMD_MATRICES(half)
}
#define BN_VECTOR_NAMES(T) typedef T##2 vector_##T##2; typedef T##3 vector_##T##3; typedef T##4 vector_##T##4; \
    typedef T##2 simd_##T##2; typedef T##3 simd_##T##3; typedef T##4 simd_##T##4;
BN_VECTORS(BN_VECTOR_NAMES)
typedef float2x2 matrix_float2x2, simd_float2x2;
typedef float3x3 matrix_float3x3, simd_float3x3;
typedef float4x4 matrix_float4x4, simd_float4x4;
typedef float4x3 matrix_float4x3, simd_float4x3;
typedef float3x4 matrix_float3x4, simd_float3x4;

/* ---- the glue source.py writes around each entry point ---- */

#define BN_TEXTURE_TYPE(name, Type) \
    template<class T, metal::access A> struct bn_type<metal::name<T, A>> { \
        static constexpr int code = bn_num<T>::code, words = 0, arg = BN_ARG_TEXTURE, texture = Type, \
                             access = A == metal::access::sample ? 0 : int(A); \
    };
BN_TEXTURE_TYPE(texture1d, 0) BN_TEXTURE_TYPE(texture1d_array, 1) BN_TEXTURE_TYPE(texture2d, 2) BN_TEXTURE_TYPE(texture2d_array, 3)
BN_TEXTURE_TYPE(texture2d_ms, 4) BN_TEXTURE_TYPE(depth2d_ms, 4) BN_TEXTURE_TYPE(texturecube, 5) BN_TEXTURE_TYPE(texturecube_array, 6)
BN_TEXTURE_TYPE(texture3d, 7) BN_TEXTURE_TYPE(texture2d_ms_array, 8) BN_TEXTURE_TYPE(texture_buffer, 9)
BN_TEXTURE_TYPE(depth2d, 2) BN_TEXTURE_TYPE(depth2d_array, 3) BN_TEXTURE_TYPE(depthcube, 5) BN_TEXTURE_TYPE(depthcube_array, 6)
template<> struct bn_type<metal::sampler> { static constexpr int code = 59, words = 0, arg = BN_ARG_SAMPLER, access = 0, texture = 0; };

/* A resource argument's value, from the bindings. */
template<class T> struct bn_bound {
    static constexpr int count = 1;
    static constexpr int kind = bn_type<T>::arg;
    static BN_FN T get(const bn_args *a, int index) {
        T r;
        if constexpr (kind == BN_ARG_SAMPLER) r.bn_s = a->samplers[index];
        else r.bn_t = a->textures[index];
        return r;
    }
};
template<class T, size_t N> struct bn_bound<metal::array<T, N>> {
    static constexpr int count = N;
    static constexpr int kind = bn_type<T>::arg;
    static BN_FN metal::array<T, N> get(const bn_args *a, int index) {
        metal::array<T, N> r;
        for (size_t i = 0; i < N; i++) r.bn_items[i] = bn_bound<T>::get(a, index + int(i));
        return r;
    }
};
template<class T, size_t N> struct bn_type<metal::array<T, N>> : bn_type<T> {};

/* A position or count of up to three axes as the type the shader asked for. */
template<class T> BN_FN T bn_system(const uint32_t *v) { return T(v[0]); }
#define BN_SYSTEM(T) \
    template<> BN_FN T##2 bn_system<T##2>(const uint32_t *v) { return T##2(T(v[0]), T(v[1])); } \
    template<> BN_FN T##3 bn_system<T##3>(const uint32_t *v) { return T##3(T(v[0]), T(v[1]), T(v[2])); }
BN_SYSTEM(uint) BN_SYSTEM(ushort) BN_SYSTEM(int) BN_SYSTEM(short)

/* Between a value of the shader's and 32-bit words. */
template<class T> BN_FN void bn_put(uint32_t *w, T v) {
    if constexpr (bn_num<T>::integer) w[0] = uint32_t(v);
    else { float f = float(v); __builtin_memcpy(w, &f, 4); }
}
template<class T, int N> BN_FN void bn_put(uint32_t *w, metal::vec<T, N> v) { for (int i = 0; i < N; i++) bn_put(w + i, v[i]); }
template<class T, int N> BN_FN void bn_put(uint32_t *w, metal::packed_vec<T, N> v) { bn_put(w, metal::vec<T, N>(v)); }
template<class T> struct bn_words {
    static BN_FN T get(const uint32_t *w) {
        if constexpr (bn_num<T>::integer) return T(w[0]);
        else { float f; __builtin_memcpy(&f, w, 4); return T(f); }
    }
};
template<class T, int N> struct bn_words<metal::vec<T, N>> {
    static BN_FN metal::vec<T, N> get(const uint32_t *w) { return metal::bn_each<T, N>([&](int i) __attribute__((always_inline)) { return bn_words<T>::get(w + i); }); }
};
template<class T, int N> struct bn_words<metal::packed_vec<T, N>> { static BN_FN metal::packed_vec<T, N> get(const uint32_t *w) { return bn_words<metal::vec<T, N>>::get(w); } };
template<class T, class U> BN_FN void bn_set(T &field, const U *w) { field = bn_words<T>::get((const uint32_t *)w); }
#ifdef BN_GPU
/* A stage input or output, and what the glue calls in and out: the fields of bn_vertex_in and the others. */
struct bn_port { uint what, index; BN_FN uint operator[](uint i) const { return bn_in_u(what, index, i); } };
template<uint What> struct bn_ports { BN_FN bn_port operator[](uint i) const { return {What, i}; } };
#define BN_IN(name, What) __declspec(property(get=bn_get_##name)) uint name; BN_FN uint bn_get_##name() const { return bn_in_u(What, 0, 0); }
#define BN_INS(name, What) __declspec(property(get=bn_get_##name)) bn_port name; BN_FN bn_port bn_get_##name() const { return {What, 0}; }
struct bn_inputs {
    BN_IN(vertex_id, BN_IO_VERTEX_ID) BN_IN(instance_id, BN_IO_INSTANCE_ID) BN_IN(base_vertex, BN_IO_BASE_VERTEX)
    BN_IN(base_instance, BN_IO_BASE_INSTANCE) BN_IN(front_facing, BN_IO_FRONT_FACING) BN_IN(primitive_id, BN_IO_PRIMITIVE_ID)
    BN_IN(sample_id, BN_IO_SAMPLE_ID) BN_IN(sample_mask, BN_IO_SAMPLE_MASK) BN_IN(layer, BN_IO_LAYER) BN_IN(viewport, BN_IO_VIEWPORT)
    BN_IN(index_in_group, BN_IO_INDEX_IN_GROUP)
    BN_INS(position, BN_IO_POSITION) BN_INS(point_coord, BN_IO_POINT_COORD) BN_INS(barycentric, BN_IO_BARYCENTRIC)
    BN_INS(in_grid, BN_IO_IN_GRID) BN_INS(in_group, BN_IO_IN_GROUP) BN_INS(group, BN_IO_GROUP) BN_INS(groups, BN_IO_GROUPS)
    BN_INS(group_size, BN_IO_GROUP_SIZE) BN_INS(grid_size, BN_IO_GRID_SIZE)
    bn_ports<BN_IO_ATTRIBUTE> attributes;
    bn_ports<BN_IO_TARGET> color;
};
#define BN_OUT(name, type, call, What) __declspec(property(put=bn_put_##name)) type name; BN_FN void bn_put_##name(type v) const { call(What, 0, 0, v); }
struct bn_outputs {
    BN_OUT(point_size, float, bn_out_f, BN_IO_POINT_SIZE) BN_OUT(depth, float, bn_out_f, BN_IO_DEPTH) BN_OUT(stencil, uint, bn_out_u, BN_IO_STENCIL)
    BN_OUT(sample_mask, uint, bn_out_u, BN_IO_SAMPLE_MASK) BN_OUT(layer, uint, bn_out_u, BN_IO_LAYER) BN_OUT(viewport, uint, bn_out_u, BN_IO_VIEWPORT)
    static constexpr bn_port position = {BN_IO_POSITION, 0}, clip = {BN_IO_CLIP, 0}, second = {BN_IO_SECOND, 0};
    bn_ports<BN_IO_COLOR> color;
};
template<class T> BN_FN T bn_system(bn_port p) {
    if constexpr (bn_is_vec<T>::ok) {
        typedef typename T::bn_element E;
        if constexpr (sizeof(T) / sizeof(E) == 2) return T(E(p[0]), E(p[1]));
        else return T(E(p[0]), E(p[1]), E(p[2]));
    } else return T(p[0]);
}
/* The part of a stage input at k as a T. */
template<class T> BN_FN T bn_take(bn_port p, uint k) {
    if constexpr (bn_num<T>::integer) return T(bn_in_u(p.what, p.index, k));
    else return T(bn_in_f(p.what, p.index, k));
}
template<class T> struct bn_input { static BN_FN T get(bn_port p) { return bn_take<T>(p, 0); } };
template<class T, int N> struct bn_input<metal::vec<T, N>> {
    static BN_FN metal::vec<T, N> get(bn_port p) { return metal::bn_each<T, N>([&](int i) __attribute__((always_inline)) { return bn_take<T>(p, uint(i)); }); }
};
template<class T, int N> struct bn_input<metal::packed_vec<T, N>> { static BN_FN metal::packed_vec<T, N> get(bn_port p) { return bn_input<metal::vec<T, N>>::get(p); } };
template<class T> BN_FN void bn_set(T &field, bn_port p) { field = bn_input<T>::get(p); }
template<class T> BN_FN void bn_give(bn_port p, uint k, T v) {
    if constexpr (!bn_num<T>::integer) bn_out_f(p.what, p.index, k, float(v));
    else if constexpr (T(-1) < T(0)) {
        if (p.what == BN_IO_COLOR) bn_out_i(p.what, p.index, k, uint(v));
        else bn_out_u(p.what, p.index, k, uint(v));
    } else bn_out_u(p.what, p.index, k, uint(v));
}
template<class T> BN_FN void bn_put(bn_port p, T v) { bn_give(p, 0, v); }
template<class T, int N> BN_FN void bn_put(bn_port p, metal::vec<T, N> v) {
    bn_give(p, 0, T(v.x));
    bn_give(p, 1, T(v.y));
    if constexpr (N > 2) bn_give(p, 2, T(v.z));
    if constexpr (N > 3) bn_give(p, 3, T(v.w));
}
template<class T, int N> BN_FN void bn_put(bn_port p, metal::packed_vec<T, N> v) { bn_put(p, metal::vec<T, N>(v)); }
template<class T> BN_FN void bn_put_color(bn_port p, T v) {
    bn_put(p, v);
    constexpr int have = bn_type<T>::words;
    if constexpr (bn_is_vec<T>::ok) {
        typedef typename T::bn_element E;
        if constexpr (have < 3) bn_give(p, 2, E(0));
        if constexpr (have < 4) bn_give(p, 3, E(1));
    } else {
        bn_give(p, 1, T(0));
        bn_give(p, 2, T(0));
        bn_give(p, 3, T(1));
    }
}
template<class T> BN_FN void bn_put_clip(bn_port p, const T &v) {
    float f[sizeof(T) / 4];
    __builtin_memcpy(f, &v, sizeof f);
    for (uint i = 0; i < sizeof(T) / 4; i++) bn_out_f(p.what, 0, i, f[i]);
}
#define BN_THREADGROUP_ARGUMENT(i) bn_threadgroup(i)
#define BN_CONSTANT(name, ...) extern __VA_ARGS__ name __asm__("bn_c_" #name); extern uchar bn_defined_##name __asm__("bn_c_defined_" #name)
#define BN_DERIVED(name, ...) extern __VA_ARGS__ name __asm__("bn_c_" #name)
#define BN_THREADGROUP static __attribute__((section("threadgroup")))
#else
template<class T> BN_FN void bn_put_clip(float *p, const T &v) { __builtin_memcpy(p, &v, sizeof v); }
#define BN_THREADGROUP_ARGUMENT(i) a->threadgroup[i]
#define BN_CONSTANT(name, ...) static __VA_ARGS__ name; static uchar bn_defined_##name
#define BN_DERIVED(name, ...) static __VA_ARGS__ name
#define BN_THREADGROUP static __thread      /* one group runs on one thread */
template<class T> BN_FN void bn_put(float *w, T v) { bn_put((uint32_t *)w, v); }
/* A colour output: missing channels read 0, 0, 0, 1. */
template<class T> BN_FN void bn_put_color(uint32_t *w, T v) {
    constexpr bool integer = bn_type<T>::code >= 29 && bn_type<T>::code < 58;
    w[1] = w[2] = 0;
    w[3] = integer ? 1u : 0x3f800000u;
    bn_put(w, v);
}
#endif

template<class T> constexpr int bn_components = bn_type<T>::words;
template<class T> constexpr bool bn_integer = bn_type<T>::code >= 29;
template<class A> BN_FN void bn_describe_argument(bn_shader_desc *d, const char *name, int kind, int index, int count, bool active,
                                                  const bn_member *members, int member_count, uint size, uint align) {
    if (d->arg_count >= int(sizeof d->args / sizeof d->args[0])) return;
    bn_arg *a = &d->args[d->arg_count++];
    a->name = name; a->kind = kind; a->index = index; a->count = count; a->active = active;
    a->access = bn_type<A>::access; a->texture_type = bn_type<A>::texture; a->data_type = bn_type<A>::code;
    a->size = size; a->align = align; a->members = members; a->member_count = member_count;
}
template<class T> BN_FN void bn_describe_varying(bn_shader_desc *d, const char *name, int interpolation) {
    if (d->varying_count >= 64 || d->varying_words + bn_components<T> > BN_VARYING_WORDS) return;
    bn_varying *v = &d->varyings[d->varying_count++];
    v->name = name; v->word = uint(d->varying_words); v->components = uint(bn_components<T>);
    v->integer = bn_integer<T>; v->interpolation = v->integer ? int(BN_FLAT) : interpolation;
    d->varying_words += bn_components<T>;
}
template<class T> BN_FN void bn_describe_attribute(bn_shader_desc *d, const char *name, int index, bool active) {
    if (d->attribute_count >= BN_ATTRIBUTES) return;
    bn_attribute *a = &d->attributes[d->attribute_count++];
    a->name = name; a->index = index; a->active = active; a->data_type = bn_type<T>::code;
}
template<class T> struct bn_member_of { static constexpr int kind = bn_type<T>::arg, count = 1; };
template<class T, size_t N> struct bn_member_of<metal::array<T, N>> { static constexpr int kind = bn_type<T>::arg, count = N; };
template<class T, size_t N> struct bn_member_of<T[N]> { static constexpr int kind = bn_member_of<T>::kind, count = N; };
