/* What <algorithm>, <memory>, <random>, <valarray>, <vector> and the hash
 * tables leave to the library, and the array half of the C++ ABI. */
#include "std.h"

extern "C" {
uint32_t arc4random(void);
}

namespace std {
inline namespace __1 {

/* ---- sort ----
 * A heap sort for what a quicksort does not finish quickly, an insertion
 * sort for short runs. NaNs make no order, so nothing here may rely on
 * finding an element that stops a scan. */
template <class T, class U> struct __less {
    bool operator()(const T &a, const U &b) const { return a < b; }
};
template <class T, class Compare> static void insertion_sort(T *b, T *e, Compare &less) {
    for (T *i = b + 1; i < e; i++) {
        T v = *i, *j = i;
        for (; j > b && less(v, j[-1]); j--) *j = j[-1];
        *j = v;
    }
}
template <class T, class Compare> static void sift_down(T *b, size_t i, size_t n, Compare &less) {
    T v = b[i];
    for (size_t child; (child = 2 * i + 1) < n; i = child) {
        if (child + 1 < n && less(b[child], b[child + 1])) child++;
        if (!less(v, b[child])) break;
        b[i] = b[child];
    }
    b[i] = v;
}
template <class T, class Compare> static void heap_sort(T *b, T *e, Compare &less) {
    size_t n = (size_t)(e - b);
    for (size_t i = n / 2; i-- > 0;) sift_down(b, i, n, less);
    while (n > 1) {
        swap(b[0], b[--n]);
        sift_down(b, 0, n, less);
    }
}
template <class T, class Compare> static void quick_sort(T *b, T *e, Compare &less, int depth) {
    while (e - b > 24) {
        if (!depth--) return heap_sort(b, e, less);
        T *m = b + (e - b) / 2, *last = e - 1;
        if (less(*m, *b)) swap(*m, *b);
        if (less(*last, *m)) swap(*last, *m);
        if (less(*m, *b)) swap(*m, *b);
        T pivot = *m, *i = b, *j = last;
        while (i <= j) {
            while (i < last && less(*i, pivot)) i++;
            while (j > b && less(pivot, *j)) j--;
            if (i > j) break;
            swap(*i++, *j--);
        }
        /* the smaller side on the stack, the larger in this loop */
        if (j - b < last - i) {
            quick_sort(b, j + 1, less, depth);
            b = i;
        } else {
            quick_sort(i, e, less, depth);
            e = j + 1;
        }
    }
    insertion_sort(b, e, less);
}
template <class Compare, class I> void __sort(I b, I e, Compare less) {
    if (e - b > 1) quick_sort(b, e, less, 2 * (64 - __builtin_clzll((unsigned long long)(e - b))));
}
template <class Compare, class I> bool __insertion_sort_incomplete(I b, I e, Compare less) {
    if (e - b > 1) insertion_sort(b, e, less);
    return true;
}
#define SORT(T)                                                    \
    template void __sort<__less<T, T> &, T *>(T *, T *, __less<T, T> &); \
    template bool __insertion_sort_incomplete<__less<T, T> &, T *>(T *, T *, __less<T, T> &);
SORT(char) SORT(wchar_t) SORT(signed char) SORT(unsigned char) SORT(short) SORT(unsigned short) SORT(int)
SORT(unsigned) SORT(long) SORT(unsigned long) SORT(long long) SORT(unsigned long long) SORT(float) SORT(double)
SORT(long double)

/* ---- hash tables: the least prime that is at least n ---- */
size_t __next_prime(size_t n) {
    if (n <= 2) return n ? 2 : 0;
    if (n > 0xffffffffffffffc5u) throw overflow_error("__next_prime overflow");
    for (n |= 1;; n += 2) {
        bool prime = true;
        for (size_t d = 3; prime && d <= n / d; d += 2) prime = n % d != 0;
        if (prime) return n;
    }
}

/* ---- what older headers' vector and string call when out of bounds ---- */
template <bool> struct __vector_base_common {
    __attribute__((noreturn)) void __throw_length_error() const;
    __attribute__((noreturn)) void __throw_out_of_range() const;
};
template <bool B> void __vector_base_common<B>::__throw_length_error() const { __1::__throw_length_error("vector"); }
template <bool B> void __vector_base_common<B>::__throw_out_of_range() const { __1::__throw_out_of_range("vector"); }
template struct __vector_base_common<true>;
template <bool> struct __basic_string_common {
    __attribute__((noreturn)) void __throw_length_error() const;
    __attribute__((noreturn)) void __throw_out_of_range() const;
};
template <bool B> void __basic_string_common<B>::__throw_length_error() const { __1::__throw_length_error("basic_string"); }
template <bool B> void __basic_string_common<B>::__throw_out_of_range() const { __1::__throw_out_of_range("basic_string"); }
template struct __basic_string_common<true>;

/* ---- <memory> ---- */
void *align(size_t alignment, size_t size, void *&p, size_t &space) {
    size_t skip = -(uintptr_t)p & (alignment - 1);
    if (space < size || space - size < skip) return nullptr;
    space -= skip;
    return p = (char *)p + skip;
}
/* Garbage collection support: there is no collector to tell. */
void declare_reachable(void *) {}
void declare_no_pointers(char *, size_t) {}
void undeclare_no_pointers(char *, size_t) {}
void *__undeclare_reachable(void *p) { return p; }
void __do_nothing(void *) {}

/* ---- <random> ---- */
class random_device {
    int __f_; /* a file descriptor on systems without arc4random */
public:
    explicit random_device(const string &);
    ~random_device();
    unsigned operator()();
    double entropy() const noexcept;
};
random_device::random_device(const string &) {}
random_device::~random_device() {}
unsigned random_device::operator()() { return arc4random(); }
double random_device::entropy() const noexcept { return 32; }

/* The generator behind the random_shuffle that takes none. */
class __rs_default {
    static unsigned __c_;
    __rs_default();
public:
    typedef uint_fast32_t result_type;
    __rs_default(const __rs_default &);
    ~__rs_default();
    result_type operator()();
    friend __rs_default __rs_get();
};
unsigned __rs_default::__c_ = 0;
static pthread_mutex_t shuffle_lock = PTHREAD_MUTEX_INITIALIZER;
__rs_default::__rs_default() {
    pthread_mutex_lock(&shuffle_lock);
    __c_ = 1;
}
__rs_default::__rs_default(const __rs_default &) { ++__c_; }
__rs_default::~__rs_default() {
    if (!--__c_) pthread_mutex_unlock(&shuffle_lock);
}
/* A fixed sequence: a program's shuffles repeat from run to run. */
__rs_default::result_type __rs_default::operator()() {
    static uint64_t state = 0x9e3779b97f4a7c15;
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (result_type)(state >> 32);
}
__rs_default __rs_get() { return __rs_default(); }

/* ---- <valarray> ---- */
template <class T> class valarray {
    T *__begin_, *__end_;
public:
    valarray() : __begin_(), __end_() {}
    explicit valarray(size_t);
    ~valarray();
    void resize(size_t, T = T());
    size_t size() const { return (size_t)(__end_ - __begin_); }
    T &operator[](size_t i) { return __begin_[i]; }
    const T &operator[](size_t i) const { return __begin_[i]; }
};
template <class T> valarray<T>::valarray(size_t n) : __begin_(), __end_() { resize(n); }
template <class T> valarray<T>::~valarray() { ::operator delete(__begin_); }
template <class T> void valarray<T>::resize(size_t n, T v) {
    ::operator delete(__begin_);
    __begin_ = __end_ = nullptr;
    if (!n) return;
    if (n > (size_t)-1 / sizeof(T)) __throw_length_error("valarray");
    __begin_ = static_cast<T *>(::operator new(n * sizeof(T)));
    for (__end_ = __begin_; n; n--) *__end_++ = v;
}
template valarray<size_t>::valarray(size_t);
template valarray<size_t>::~valarray();
template void valarray<size_t>::resize(size_t, size_t);

class gslice {
    valarray<size_t> __size_, __stride_, __1d_;
    void __init(size_t start);
};
/* The index of every element, the last dimension varying fastest. */
void gslice::__init(size_t start) {
    size_t dimensions = __size_.size(), total = dimensions > 0;
    for (size_t d = 0; d < dimensions; d++) total *= __size_[d];
    __1d_.resize(total);
    for (size_t i = 0; i < total; i++) {
        size_t at = start;
        for (size_t d = dimensions, rest = i; d-- > 0; rest /= __size_[d]) at += rest % __size_[d] * __stride_[d];
        __1d_[i] = at;
    }
}

/* ---- the integer half of <charconv> older headers import ---- */
namespace __itoa {
static char *decimal(unsigned long long v, char *to) {
    char digits[20], *p = digits + sizeof digits;
    do *--p = (char)('0' + v % 10);
    while (v /= 10);
    size_t n = (size_t)(digits + sizeof digits - p);
    memcpy(to, p, n);
    return to + n;
}
char *__u32toa(uint32_t v, char *to) { return decimal(v, to); }
char *__u64toa(uint64_t v, char *to) { return decimal(v, to); }
}

} // namespace __1
} // namespace std
