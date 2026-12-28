/* bitten's C++ standard library: the core declarations every source file
 * here builds on, written against the ABI that macOS programs are compiled
 * for (libc++ ABI version 1, inline namespace std::__1).
 *
 * Three things are ABI and must not drift: a declaration's name and
 * signature (they make the symbol), a class's data members, and the order
 * of its virtual functions. Names such as __grow_by or __stage2_int_loop
 * are part of the first: programs import them. Everything else is ours. */
#ifndef BITTEN_LIBCXX_STD_H
#define BITTEN_LIBCXX_STD_H

extern "C" {
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

size_t wcslen(const wchar_t *);
wchar_t *wmemchr(const wchar_t *, wchar_t, size_t);
int wmemcmp(const wchar_t *, const wchar_t *, size_t);
int wcscoll(const wchar_t *, const wchar_t *);
}

typedef union {
    char __mbstate8[128];
    long long _mbstateL;
} __mbstate_t;
typedef __mbstate_t mbstate_t;

inline void *operator new(size_t, void *p) noexcept { return p; }

/* ---- namespace std proper: what libc++abi owns (src/frameworks/cxx) ---- */
namespace std {
struct nothrow_t {};
extern const nothrow_t nothrow;
enum class align_val_t : size_t {};
using nullptr_t = decltype(nullptr);

class type_info {
protected:
    const char *__name;
public:
    virtual ~type_info();
    const char *name() const noexcept { return __name; }
};

class exception {
public:
    exception() noexcept {}
    exception(const exception &) noexcept = default;
    virtual ~exception() noexcept;
    virtual const char *what() const noexcept;
};
class bad_alloc : public exception {
public:
    bad_alloc() noexcept;
    ~bad_alloc() noexcept override;
    const char *what() const noexcept override;
};
class bad_cast : public exception {
public:
    bad_cast() noexcept;
    ~bad_cast() noexcept override;
    const char *what() const noexcept override;
};
class exception_ptr {
    void *__ptr_;
public:
    exception_ptr() noexcept : __ptr_() {}
    exception_ptr(const exception_ptr &) noexcept;
    exception_ptr &operator=(const exception_ptr &) noexcept;
    ~exception_ptr() noexcept;
    explicit operator bool() const noexcept { return __ptr_; }
};
exception_ptr current_exception() noexcept;
[[noreturn]] void rethrow_exception(exception_ptr);
bool uncaught_exception() noexcept;
[[noreturn]] void terminate() noexcept;

inline namespace __1 {
template <class C> struct char_traits;
template <class T> struct allocator {
    using value_type = T;
};
template <class C, class T = char_traits<C>, class A = allocator<C>> class basic_string;
using string = basic_string<char>;
using wstring = basic_string<wchar_t>;
}

class logic_error : public exception {
    const char *__text;
public:
    explicit logic_error(const string &);
    explicit logic_error(const char *);
    logic_error(const logic_error &) noexcept;
    logic_error &operator=(const logic_error &) noexcept;
    ~logic_error() noexcept override;
    const char *what() const noexcept override;
};
class length_error : public logic_error {
public:
    explicit length_error(const char *s) : logic_error(s) {}
    ~length_error() noexcept override;
};
class out_of_range : public logic_error {
public:
    explicit out_of_range(const string &s) : logic_error(s) {}
    explicit out_of_range(const char *s) : logic_error(s) {}
    ~out_of_range() noexcept override;
};
class invalid_argument : public logic_error {
public:
    explicit invalid_argument(const string &s) : logic_error(s) {}
    ~invalid_argument() noexcept override;
};
class runtime_error : public exception {
    const char *__text;
public:
    explicit runtime_error(const string &);
    explicit runtime_error(const char *);
    runtime_error(const runtime_error &) noexcept;
    runtime_error &operator=(const runtime_error &) noexcept;
    ~runtime_error() noexcept override;
    const char *what() const noexcept override;
};

class overflow_error : public runtime_error {
public:
    explicit overflow_error(const char *s) : runtime_error(s) {}
    ~overflow_error() noexcept override;
};

inline namespace __1 {

/* ---- small pieces of <type_traits>, <utility> and <algorithm> ---- */
template <class T> struct remove_reference { using type = T; };
template <class T> struct remove_reference<T &> { using type = T; };
template <class T> struct remove_reference<T &&> { using type = T; };
template <class T> constexpr typename remove_reference<T>::type &&move(T &&t) noexcept {
    return static_cast<typename remove_reference<T>::type &&>(t);
}
template <class A, class B> constexpr bool is_same_v = false;
template <class A> constexpr bool is_same_v<A, A> = true;
template <class T> constexpr const T &min(const T &a, const T &b) { return b < a ? b : a; }
template <class T> constexpr const T &max(const T &a, const T &b) { return a < b ? b : a; }
template <class T> void swap(T &a, T &b) {
    T t = move(a);
    a = move(b);
    b = move(t);
}
template <class I> I find(I b, I e, decltype(*b) v) {
    while (b != e && !(*b == v)) ++b;
    return b;
}
template <class I> void reverse(I b, I e) {
    while (b != e && b != --e) swap(*b++, *e);
}
template <class I, class O> O copy(I b, I e, O o) {
    for (; b != e; ++b, ++o) *o = *b;
    return o;
}

/* ---- <iosfwd> and <char_traits> ---- */
using streamoff = long long;
using streamsize = ptrdiff_t;
template <class S> class fpos {
    S __st_;
    streamoff __off_;
public:
    fpos(streamoff o = streamoff()) : __st_(), __off_(o) {}
    operator streamoff() const { return __off_; }
    S state() const { return __st_; }
    void state(S s) { __st_ = s; }
};
using streampos = fpos<mbstate_t>;

template <> struct char_traits<char> {
    using char_type = char;
    using int_type = int;
    static size_t length(const char *s) { return strlen(s); }
    static const char *find(const char *s, size_t n, char c) { return n ? (const char *)memchr(s, (unsigned char)c, n) : nullptr; }
    static int compare(const char *a, const char *b, size_t n) { return n ? memcmp(a, b, n) : 0; }
    static int to_int_type(char c) { return (unsigned char)c; }
    static bool lt(char a, char b) { return (unsigned char)a < (unsigned char)b; }
    static constexpr int eof() { return -1; }
};
template <> struct char_traits<wchar_t> {
    using char_type = wchar_t;
    using int_type = int;
    static size_t length(const wchar_t *s) { return wcslen(s); }
    static const wchar_t *find(const wchar_t *s, size_t n, wchar_t c) {
        for (; n; n--, s++) if (*s == c) return s;
        return nullptr;
    }
    static int compare(const wchar_t *a, const wchar_t *b, size_t n) {
        for (; n; n--, a++, b++) if (*a != *b) return *a < *b ? -1 : 1;
        return 0;
    }
    static int to_int_type(wchar_t c) { return c; }
    static bool lt(wchar_t a, wchar_t b) { return a < b; }
    static constexpr int eof() { return -1; }
};
template <class T> constexpr bool is_eof(int c) { return c == T::eof(); }

/* ---- <string> ---- */
template <class I> class __wrap_iter {
    I __i_;
public:
    explicit __wrap_iter(I i) noexcept : __i_(i) {}
    I base() const { return __i_; }
};

template <class C, class T> class basic_string_view {
    const C *__data_;
    size_t __size_;
public:
    basic_string_view() : __data_(), __size_() {}
    basic_string_view(const C *s) : __data_(s), __size_(T::length(s)) {}
    basic_string_view(const C *s, size_t n) : __data_(s), __size_(n) {}
    const C *data() const { return __data_; }
    size_t size() const { return __size_; }
    bool empty() const { return !__size_; }
    const C *begin() const { return __data_; }
    const C *end() const { return __data_ + __size_; }
    C operator[](size_t i) const { return __data_[i]; }
    bool operator==(basic_string_view o) const { return __size_ == o.__size_ && !T::compare(__data_, o.__data_, __size_); }
    basic_string_view substr(size_t pos, size_t n = -1) const { return {__data_ + pos, min(n, __size_ - pos)}; }
};
using string_view = basic_string_view<char, char_traits<char>>;

[[noreturn]] void __throw_length_error(const char *);
[[noreturn]] void __throw_out_of_range(const char *);
[[noreturn]] void __throw_runtime_error(const char *);
[[noreturn]] void __throw_system_error(int, const char *);
[[noreturn]] void __throw_bad_cast();

/* Both forms are 24 bytes, told apart by bit 0: a long string's allocation
 * is always even, and a short one keeps its length shifted left. */
template <class C, class T, class A> class basic_string {
public:
    using size_type = size_t;
    using value_type = C;
    using iterator = __wrap_iter<C *>;
    using const_iterator = __wrap_iter<const C *>;
    static const size_type npos = -1;

    basic_string() noexcept { __zero(); }
    basic_string(const C *s) { __init(s, T::length(s)); }
    basic_string(const C *s, size_type n) { __init(s, n); }
    basic_string(const C *b, const C *e) { __init(b, (size_type)(e - b)); }
    basic_string(size_type n, C c) { __init(n, c); }
    explicit basic_string(basic_string_view<C, T> v) { __init(v.data(), v.size()); }
    basic_string(const basic_string &);
    basic_string(basic_string &&s) noexcept {
        __r_ = s.__r_;
        s.__zero();
    }
    basic_string(const basic_string &, const A &);
    basic_string(const basic_string &, size_type pos, size_type n, const A & = A());
    ~basic_string();

    basic_string &operator=(const basic_string &);
    basic_string &operator=(basic_string &&s) noexcept {
        if (this == &s) return *this;
        __free();
        __r_ = s.__r_;
        s.__zero();
        return *this;
    }
    basic_string &operator=(C);
    basic_string &operator=(const C *s) { return assign(s); }

    size_type size() const noexcept { return __is_long() ? __r_.l.size : __r_.s.size >> 1; }
    size_type length() const noexcept { return size(); }
    size_type capacity() const noexcept { return (__is_long() ? __r_.l.cap & ~(size_type)1 : (size_type)__min_cap) - 1; }
    size_type max_size() const noexcept { return ((size_type)-1 >> 1) / sizeof(C) - 16; }
    bool empty() const noexcept { return !size(); }
    const C *data() const noexcept { return __is_long() ? __r_.l.data : __r_.s.data; }
    C *data() noexcept { return __is_long() ? __r_.l.data : __r_.s.data; }
    const C *c_str() const noexcept { return data(); }
    C *begin() noexcept { return data(); }
    const C *begin() const noexcept { return data(); }
    C *end() noexcept { return data() + size(); }
    const C *end() const noexcept { return data() + size(); }
    C &operator[](size_type i) { return data()[i]; }
    const C &operator[](size_type i) const { return data()[i]; }
    C &back() { return data()[size() - 1]; }
    const C &back() const { return data()[size() - 1]; }
    void clear() noexcept { __set_size(0); }
    operator basic_string_view<C, T>() const noexcept { return {data(), size()}; }

    const C &at(size_type) const;
    C &at(size_type);

    basic_string &assign(const C *);
    basic_string &assign(const C *, size_type);
    basic_string &assign(size_type, C);
    basic_string &assign(const basic_string &, size_type pos, size_type n = npos);
    template <bool Short> basic_string &__assign_no_alias(const C *, size_type);
    basic_string &__assign_external(const C *);
    basic_string &__assign_external(const C *, size_type);
    basic_string &append(const C *);
    basic_string &append(const C *, size_type);
    basic_string &append(size_type, C);
    basic_string &append(const basic_string &);
    basic_string &append(const basic_string &, size_type pos, size_type n = npos);
    basic_string &append(const C *b, const C *e) { return append(b, (size_type)(e - b)); }
    basic_string &append(basic_string_view<C, T> v) { return append(v.data(), v.size()); }
    void push_back(C);
    void pop_back() { __set_size(size() - 1); }
    basic_string &operator+=(const basic_string &s) { return append(s.data(), s.size()); }
    basic_string &operator+=(const C *s) { return append(s); }
    basic_string &operator+=(C c) { push_back(c); return *this; }

    basic_string &insert(size_type pos, const C *);
    basic_string &insert(size_type pos, const C *, size_type n);
    basic_string &insert(size_type pos, size_type n, C);
    basic_string &insert(size_type pos, const basic_string &, size_type pos2, size_type n = npos);
    iterator insert(const_iterator, C);
    basic_string &erase(size_type pos = 0, size_type n = npos);
    void __erase_external_with_move(size_type pos, size_type n);
    basic_string &replace(size_type pos, size_type n1, const C *);
    basic_string &replace(size_type pos, size_type n1, const C *, size_type n2);
    basic_string &replace(size_type pos, size_type n1, size_type n2, C);
    basic_string &replace(size_type pos, size_type n1, const basic_string &, size_type pos2, size_type n2 = npos);

    void reserve(size_type);
    void resize(size_type, C);
    void resize(size_type n) { resize(n, C()); }
    void shrink_to_fit() { __shrink(size()); }
    size_type copy(C *, size_type n, size_type pos = 0) const;

    size_type find(const C *, size_type pos, size_type n) const noexcept;
    size_type find(const C *, size_type pos = 0) const noexcept;
    size_type find(C, size_type pos = 0) const noexcept;
    size_type rfind(const C *, size_type pos, size_type n) const noexcept;
    size_type rfind(const C *, size_type pos = npos) const noexcept;
    size_type rfind(C, size_type pos = npos) const noexcept;
    size_type find_first_of(const C *, size_type pos, size_type n) const noexcept;
    size_type find_last_of(const C *, size_type pos, size_type n) const noexcept;
    size_type find_first_not_of(const C *, size_type pos, size_type n) const noexcept;
    size_type find_last_not_of(const C *, size_type pos, size_type n) const noexcept;
    int compare(const C *) const noexcept;
    int compare(size_type pos, size_type n1, const C *) const;
    int compare(size_type pos, size_type n1, const C *, size_type n2) const;
    int compare(size_type pos, size_type n1, const basic_string &, size_type pos2, size_type n2 = npos) const;
    friend bool operator==(const basic_string &a, const basic_string &b) {
        return a.size() == b.size() && !T::compare(a.data(), b.data(), a.size());
    }
    friend bool operator!=(const basic_string &a, const basic_string &b) { return !(a == b); }
    friend basic_string operator+(basic_string a, const basic_string &b) { return move(a += b); }
    friend basic_string operator+(basic_string a, const C *b) { return move(a += b); }

    void __init(const C *, size_type n, size_type reserve);
    void __init(const C *, size_type n);
    void __init(size_type n, C);
    void __init_copy_ctor_external(const C *, size_type n);
    void __grow_by(size_type old_cap, size_type delta, size_type old_size, size_type keep, size_type removed,
                   size_type added = 0);
    void __grow_by_and_replace(size_type old_cap, size_type delta, size_type old_size, size_type keep,
                               size_type removed, size_type added, const C *with);

private:
    enum { __min_cap = 23 / sizeof(C) > 2 ? 23 / sizeof(C) : 2 };
    union __rep {
        struct {
            size_type cap, size;
            C *data;
        } l;
        struct {
            unsigned char size;
            C data[__min_cap];
        } s;
    } __r_;
    static_assert(sizeof(__rep) == 24, "basic_string is three words");

    bool __is_long() const noexcept { return __r_.s.size & 1; }
    void __zero() noexcept { memset(&__r_, 0, sizeof __r_); }
    void __free() noexcept { if (__is_long()) ::operator delete(__r_.l.data); }
    void __set_size(size_type n) noexcept {
        if (__is_long()) __r_.l.size = n;
        else __r_.s.size = (unsigned char)(n << 1);
        data()[n] = C();
    }
    C *__allocate(size_type cap); /* becomes a long string holding nothing yet */
    C *__start(size_type n);
    void __shrink(size_type cap);
    basic_string &__splice(size_type pos, size_type removed, const C *s, size_type n);
};

string to_string(int);
string to_string(unsigned);
string to_string(long);
string to_string(unsigned long);
string to_string(long long);
string to_string(unsigned long long);

/* ---- <memory>: the reference counts under shared_ptr and locale ---- */
class __shared_count {
    __shared_count(const __shared_count &);
    __shared_count &operator=(const __shared_count &);
protected:
    long __shared_owners_;
    virtual ~__shared_count();
private:
    virtual void __on_zero_shared() noexcept = 0;
public:
    explicit __shared_count(long refs = 0) noexcept : __shared_owners_(refs) {}
    void __add_shared() noexcept;
    bool __release_shared() noexcept;
    long use_count() const noexcept { return __atomic_load_n(&__shared_owners_, __ATOMIC_RELAXED) + 1; }
};
class __shared_weak_count : private __shared_count {
    long __shared_weak_owners_;
protected:
    virtual ~__shared_weak_count();
public:
    explicit __shared_weak_count(long refs = 0) noexcept : __shared_count(refs), __shared_weak_owners_(refs) {}
    void __add_shared() noexcept;
    void __add_weak() noexcept;
    void __release_shared() noexcept;
    void __release_weak() noexcept;
    __shared_weak_count *lock() noexcept;
    virtual const void *__get_deleter(const type_info &) const noexcept;
private:
    virtual void __on_zero_shared_weak() noexcept = 0;
};

/* ---- <system_error> ---- */
class error_condition;
class error_code;
class error_category {
public:
    virtual ~error_category() noexcept;
    error_category() noexcept;
    error_category(const error_category &) = delete;
    virtual const char *name() const noexcept = 0;
    virtual error_condition default_error_condition(int) const noexcept;
    virtual bool equivalent(int, const error_condition &) const noexcept;
    virtual bool equivalent(const error_code &, int) const noexcept;
    virtual string message(int) const = 0;
    bool operator==(const error_category &o) const noexcept { return this == &o; }
};
const error_category &generic_category() noexcept;
const error_category &system_category() noexcept;
const error_category &iostream_category() noexcept;
const error_category &future_category() noexcept;
class error_condition {
    int __val_;
    const error_category *__cat_;
public:
    error_condition(int v, const error_category &c) noexcept : __val_(v), __cat_(&c) {}
    int value() const noexcept { return __val_; }
    const error_category &category() const noexcept { return *__cat_; }
    string message() const;
};
class error_code {
    int __val_;
    const error_category *__cat_;
public:
    error_code() noexcept : __val_(0), __cat_(&system_category()) {}
    error_code(int v, const error_category &c) noexcept : __val_(v), __cat_(&c) {}
    void assign(int v, const error_category &c) noexcept { __val_ = v; __cat_ = &c; }
    void clear() noexcept { assign(0, system_category()); }
    int value() const noexcept { return __val_; }
    const error_category &category() const noexcept { return *__cat_; }
    string message() const;
    explicit operator bool() const noexcept { return __val_; }
};
class system_error : public runtime_error {
    error_code __ec_;
    static string __init(const error_code &, string);
public:
    system_error(error_code, const string &);
    system_error(error_code, const char *);
    system_error(error_code);
    system_error(int, const error_category &, const string &);
    system_error(int, const error_category &, const char *);
    system_error(int, const error_category &);
    system_error(const system_error &) noexcept = default;
    ~system_error() noexcept override;
    const error_code &code() const noexcept { return __ec_; }
};
} // namespace __1
} // namespace std

#endif
