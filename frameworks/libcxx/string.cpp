/* std::basic_string for char and wchar_t, and the conversions between
 * strings and numbers. */
#include "std.h"

extern "C" {
long wcstol(const wchar_t *, wchar_t **, int);
unsigned long wcstoul(const wchar_t *, wchar_t **, int);
long long wcstoll(const wchar_t *, wchar_t **, int);
unsigned long long wcstoull(const wchar_t *, wchar_t **, int);
float wcstof(const wchar_t *, wchar_t **);
double wcstod(const wchar_t *, wchar_t **);
long double wcstold(const wchar_t *, wchar_t **);
}

namespace std {
inline namespace __1 {

#define STRING template <class C, class T, class A>
#define STR basic_string<C, T, A>

template <class C> static void copy_chars(C *to, const C *from, size_t n) {
    if (n) memmove(to, from, n * sizeof(C));
}
template <class C> static void fill_chars(C *to, size_t n, C c) {
    while (n--) *to++ = c;
}

STRING const typename STR::size_type STR::npos;

/* ---- storage ---- */
STRING C *STR::__allocate(size_type cap) {
    size_type n = (cap + 1 + 16 / sizeof(C) - 1) & ~(size_type)(16 / sizeof(C) - 1);
    C *p = static_cast<C *>(::operator new(n * sizeof(C)));
    __r_.l.cap = n | 1;
    __r_.l.size = 0;
    return __r_.l.data = p;
}
STRING C *STR::__start(size_type n) {
    if (n > max_size()) __throw_length_error("basic_string");
    if (n < (size_type)__min_cap) {
        __zero();
        __r_.s.size = (unsigned char)(n << 1);
        return __r_.s.data;
    }
    C *p = __allocate(n);
    __r_.l.size = n;
    return p;
}
STRING void STR::__init(const C *s, size_type n) {
    C *p = __start(n);
    copy_chars(p, s, n);
    p[n] = C();
}
STRING void STR::__init(const C *s, size_type n, size_type reserve) {
    C *p = __start(reserve);
    copy_chars(p, s, n);
    __set_size(n);
}
STRING void STR::__init(size_type n, C c) {
    C *p = __start(n);
    fill_chars(p, n, c);
    p[n] = C();
}
STRING void STR::__init_copy_ctor_external(const C *s, size_type n) { __init(s, n); }
STRING STR::basic_string(const basic_string &s) { __init(s.data(), s.size()); }
STRING STR::basic_string(const basic_string &s, const A &) { __init(s.data(), s.size()); }
STRING STR::basic_string(const basic_string &s, size_type pos, size_type n, const A &) {
    if (pos > s.size()) __throw_out_of_range("basic_string");
    __init(s.data() + pos, min(n, s.size() - pos));
}
STRING STR::~basic_string() { __free(); }

/* Moves to a larger buffer with a hole of `added` characters where
 * `removed` used to be, after the first `keep`. */
STRING void STR::__grow_by(size_type old_cap, size_type delta, size_type old_size, size_type keep, size_type removed,
                           size_type added) {
    size_type limit = max_size();
    if (delta > limit - old_cap) __throw_length_error("basic_string");
    size_type cap = old_cap < limit / 2 ? max(old_cap + delta, 2 * old_cap) : limit;
    basic_string old;
    old.__r_ = __r_;
    C *p;
    try {
        p = __allocate(cap);
    } catch (...) {
        old.__zero();
        throw;
    }
    const C *from = old.data();
    copy_chars(p, from, keep);
    copy_chars(p + keep + added, from + keep + removed, old_size - removed - keep);
}
STRING void STR::__grow_by_and_replace(size_type old_cap, size_type delta, size_type old_size, size_type keep,
                                       size_type removed, size_type added, const C *with) {
    basic_string copy_of; /* `with` may point into this string */
    if (with >= data() && with <= data() + old_size) {
        copy_of.__init(with, added);
        with = copy_of.data();
    }
    __grow_by(old_cap, delta, old_size, keep, removed, added);
    copy_chars(__r_.l.data + keep, with, added);
    __set_size(old_size - removed + added);
}

STRING void STR::reserve(size_type n) {
    if (n > max_size()) __throw_length_error("basic_string");
    if (n <= capacity()) return;
    size_type size = this->size();
    basic_string grown;
    grown.__init(data(), size, n);
    swap(__r_, grown.__r_);
}
STRING void STR::__shrink(size_type cap) {
    if (!__is_long() || cap >= capacity()) return;
    basic_string small(data(), size());
    if (small.capacity() < capacity()) swap(__r_, small.__r_);
}
STRING void STR::resize(size_type n, C c) {
    size_type size = this->size();
    if (n > size) append(n - size, c);
    else __set_size(n);
}

/* ---- modifiers: every one is a splice ---- */
STRING STR &STR::__splice(size_type pos, size_type removed, const C *s, size_type n) {
    size_type size = this->size(), cap = capacity();
    if (pos > size) __throw_out_of_range("basic_string");
    removed = min(removed, size - pos);
    if (cap - size + removed < n) {
        __grow_by_and_replace(cap, size - removed + n - cap, size, pos, removed, n, s);
        return *this;
    }
    C *p = data();
    basic_string copy_of;
    if (n && s >= p && s <= p + size && removed != n) {
        copy_of.__init(s, n);
        s = copy_of.data();
    }
    if (removed != n) copy_chars(p + pos + n, p + pos + removed, size - pos - removed);
    copy_chars(p + pos, s, n);
    __set_size(size - removed + n);
    return *this;
}
STRING STR &STR::operator=(const basic_string &s) { return this == &s ? *this : assign(s.data(), s.size()); }
STRING STR &STR::operator=(C c) { return assign(&c, 1); }
STRING STR &STR::assign(const C *s) { return assign(s, T::length(s)); }
STRING STR &STR::assign(const C *s, size_type n) { return __splice(0, npos, s, n); }
STRING STR &STR::assign(size_type n, C c) {
    clear();
    return append(n, c);
}
STRING STR &STR::assign(const basic_string &s, size_type pos, size_type n) {
    if (pos > s.size()) __throw_out_of_range("basic_string");
    return assign(s.data() + pos, min(n, s.size() - pos));
}
STRING template <bool Short> STR &STR::__assign_no_alias(const C *s, size_type n) { return assign(s, n); }
STRING STR &STR::__assign_external(const C *s) { return assign(s); }
STRING STR &STR::__assign_external(const C *s, size_type n) { return assign(s, n); }

STRING STR &STR::append(const C *s, size_type n) { return __splice(size(), 0, s, n); }
STRING STR &STR::append(const C *s) { return append(s, T::length(s)); }
STRING STR &STR::append(const basic_string &s) { return append(s.data(), s.size()); }
STRING STR &STR::append(const basic_string &s, size_type pos, size_type n) {
    if (pos > s.size()) __throw_out_of_range("basic_string");
    return append(s.data() + pos, min(n, s.size() - pos));
}
STRING STR &STR::append(size_type n, C c) { return replace(size(), 0, n, c); }
STRING void STR::push_back(C c) {
    size_type size = this->size(), cap = capacity();
    if (size == cap) __grow_by(cap, 1, size, size, 0, 0);
    data()[size] = c;
    __set_size(size + 1);
}

STRING STR &STR::insert(size_type pos, const C *s) { return __splice(pos, 0, s, T::length(s)); }
STRING STR &STR::insert(size_type pos, const C *s, size_type n) { return __splice(pos, 0, s, n); }
STRING STR &STR::insert(size_type pos, size_type n, C c) { return replace(pos, 0, n, c); }
STRING STR &STR::insert(size_type pos, const basic_string &s, size_type pos2, size_type n) {
    return replace(pos, 0, s, pos2, n);
}
STRING typename STR::iterator STR::insert(const_iterator at, C c) {
    size_type pos = (size_type)(at.base() - data());
    __splice(pos, 0, &c, 1);
    return iterator(data() + pos);
}
STRING STR &STR::erase(size_type pos, size_type n) { return __splice(pos, n, nullptr, 0); }
STRING void STR::__erase_external_with_move(size_type pos, size_type n) { __splice(pos, n, nullptr, 0); }

STRING STR &STR::replace(size_type pos, size_type n1, const C *s) { return __splice(pos, n1, s, T::length(s)); }
STRING STR &STR::replace(size_type pos, size_type n1, const C *s, size_type n2) { return __splice(pos, n1, s, n2); }
STRING STR &STR::replace(size_type pos, size_type n1, const basic_string &s, size_type pos2, size_type n2) {
    if (pos2 > s.size()) __throw_out_of_range("basic_string");
    return __splice(pos, n1, s.data() + pos2, min(n2, s.size() - pos2));
}
STRING STR &STR::replace(size_type pos, size_type n1, size_type n2, C c) {
    size_type size = this->size(), cap = capacity();
    if (pos > size) __throw_out_of_range("basic_string");
    n1 = min(n1, size - pos);
    if (cap - size + n1 < n2) __grow_by(cap, size - n1 + n2 - cap, size, pos, n1, n2);
    else copy_chars(data() + pos + n2, data() + pos + n1, size - pos - n1);
    fill_chars(data() + pos, n2, c);
    __set_size(size - n1 + n2);
    return *this;
}

/* ---- queries ---- */
STRING const C &STR::at(size_type i) const {
    if (i >= size()) __throw_out_of_range("basic_string");
    return data()[i];
}
STRING C &STR::at(size_type i) {
    if (i >= size()) __throw_out_of_range("basic_string");
    return data()[i];
}
STRING typename STR::size_type STR::copy(C *to, size_type n, size_type pos) const {
    if (pos > size()) __throw_out_of_range("basic_string");
    n = min(n, size() - pos);
    copy_chars(to, data() + pos, n);
    return n;
}
STRING typename STR::size_type STR::find(const C *s, size_type pos, size_type n) const noexcept {
    const C *p = data();
    size_type size = this->size();
    if (pos > size || n > size - pos) return npos;
    if (!n) return pos;
    for (size_type last = size - n; pos <= last; pos++) {
        const C *hit = T::find(p + pos, last - pos + 1, *s);
        if (!hit) return npos;
        pos = (size_type)(hit - p);
        if (!T::compare(hit, s, n)) return pos;
    }
    return npos;
}
STRING typename STR::size_type STR::find(const C *s, size_type pos) const noexcept { return find(s, pos, T::length(s)); }
STRING typename STR::size_type STR::find(C c, size_type pos) const noexcept {
    if (pos >= size()) return npos;
    const C *hit = T::find(data() + pos, size() - pos, c);
    return hit ? (size_type)(hit - data()) : npos;
}
STRING typename STR::size_type STR::rfind(const C *s, size_type pos, size_type n) const noexcept {
    if (n > size()) return npos;
    for (pos = min(pos, size() - n);; pos--) {
        if (!T::compare(data() + pos, s, n)) return pos;
        if (!pos) return npos;
    }
}
STRING typename STR::size_type STR::rfind(const C *s, size_type pos) const noexcept { return rfind(s, pos, T::length(s)); }
STRING typename STR::size_type STR::rfind(C c, size_type pos) const noexcept { return rfind(&c, pos, 1); }

template <class T, class C> static size_t scan_forward(const C *p, size_t size, const C *s, size_t pos, size_t n, bool in) {
    for (; pos < size; pos++)
        if ((T::find(s, n, p[pos]) != nullptr) == in) return pos;
    return (size_t)-1;
}
template <class T, class C> static size_t scan_back(const C *p, size_t size, const C *s, size_t pos, size_t n, bool in) {
    for (pos = pos < size ? pos + 1 : size; pos--;)
        if ((T::find(s, n, p[pos]) != nullptr) == in) return pos;
    return (size_t)-1;
}
STRING typename STR::size_type STR::find_first_of(const C *s, size_type pos, size_type n) const noexcept {
    return scan_forward<T>(data(), size(), s, pos, n, true);
}
STRING typename STR::size_type STR::find_first_not_of(const C *s, size_type pos, size_type n) const noexcept {
    return scan_forward<T>(data(), size(), s, pos, n, false);
}
STRING typename STR::size_type STR::find_last_of(const C *s, size_type pos, size_type n) const noexcept {
    return scan_back<T>(data(), size(), s, pos, n, true);
}
STRING typename STR::size_type STR::find_last_not_of(const C *s, size_type pos, size_type n) const noexcept {
    return scan_back<T>(data(), size(), s, pos, n, false);
}

STRING int STR::compare(size_type pos, size_type n1, const C *s, size_type n2) const {
    if (n2 == npos || pos > size()) __throw_out_of_range("basic_string");
    n1 = min(n1, size() - pos);
    int r = T::compare(data() + pos, s, min(n1, n2));
    return r ? r : n1 < n2 ? -1 : n1 > n2;
}
STRING int STR::compare(const C *s) const noexcept { return compare(0, npos, s, T::length(s)); }
STRING int STR::compare(size_type pos, size_type n1, const C *s) const { return compare(pos, n1, s, T::length(s)); }
STRING int STR::compare(size_type pos, size_type n1, const basic_string &s, size_type pos2, size_type n2) const {
    if (pos2 > s.size()) __throw_out_of_range("basic_string");
    return compare(pos, n1, s.data() + pos2, min(n2, s.size() - pos2));
}

template class basic_string<char>;
template class basic_string<wchar_t>;
template string &string::__assign_no_alias<true>(const char *, size_t);
template string &string::__assign_no_alias<false>(const char *, size_t);
template wstring &wstring::__assign_no_alias<true>(const wchar_t *, size_t);
template wstring &wstring::__assign_no_alias<false>(const wchar_t *, size_t);

template <class C, class T, class A> basic_string<C, T, A> operator+(const C *a, const basic_string<C, T, A> &b) {
    basic_string<C, T, A> r;
    size_t n = T::length(a);
    r.reserve(n + b.size());
    r.append(a, n).append(b.data(), b.size());
    return r;
}
template string operator+ <char, char_traits<char>, allocator<char>>(const char *, const string &);

/* ---- numbers ---- */
template <class S> static S widen_ascii(const char *s) {
    S r;
    for (; *s; s++) r.push_back((typename S::value_type)(unsigned char)*s);
    return r;
}
template <class S, class N> static S print_number(const char *format, N n) {
    char buf[64], *p = buf;
    int len = snprintf(buf, sizeof buf, format, n);
    if (len < (int)sizeof buf) return widen_ascii<S>(buf);
    string big((size_t)len + 1, 0);
    p = big.data();
    snprintf(p, (size_t)len + 1, format, n);
    return widen_ascii<S>(p);
}
#define PRINT(type, format)                                                         \
    string to_string(type n) { return print_number<string>(format, n); }            \
    wstring to_wstring(type n) { return print_number<wstring>(format, n); }
PRINT(int, "%d")
PRINT(unsigned, "%u")
PRINT(long, "%ld")
PRINT(unsigned long, "%lu")
PRINT(long long, "%lld")
PRINT(unsigned long long, "%llu")
PRINT(float, "%f")
PRINT(double, "%f")
PRINT(long double, "%Lf")

template <class V, class S, class Parse> static V parse_number(const char *name, const S &s, size_t *used, Parse parse) {
    typedef typename S::value_type C;
    const C *start = s.c_str();
    C *end;
    int saved = errno;
    errno = 0;
    V v = parse(start, &end);
    int error = errno;
    errno = saved;
    if (error == ERANGE) throw out_of_range(string(name) + ": out of range");
    if (end == start) throw invalid_argument(string(name) + ": no conversion");
    if (used) *used = (size_t)(end - start);
    return v;
}
#define PARSE_INTEGER(name, type, wide, narrow_fn, wide_fn)                                           \
    type name(const string &s, size_t *used, int base) {                                              \
        return (type)parse_number<wide>(#name, s, used, [=](const char *p, char **e) {                \
            return check_range<type>(narrow_fn(p, e, base));                                          \
        });                                                                                           \
    }                                                                                                 \
    type name(const wstring &s, size_t *used, int base) {                                             \
        return (type)parse_number<wide>(#name, s, used, [=](const wchar_t *p, wchar_t **e) {          \
            return check_range<type>(wide_fn(p, e, base));                                            \
        });                                                                                           \
    }
#define PARSE_FLOAT(name, type, narrow_fn, wide_fn)                                                             \
    type name(const string &s, size_t *used) { return parse_number<type>(#name, s, used, narrow_fn); }          \
    type name(const wstring &s, size_t *used) { return parse_number<type>(#name, s, used, wide_fn); }
template <class To, class V> static V check_range(V v) {
    if ((V)(To)v != v) errno = ERANGE;
    return v;
}
PARSE_INTEGER(stoi, int, long, strtol, wcstol)
PARSE_INTEGER(stol, long, long, strtol, wcstol)
PARSE_INTEGER(stoul, unsigned long, unsigned long, strtoul, wcstoul)
PARSE_INTEGER(stoll, long long, long long, strtoll, wcstoll)
PARSE_INTEGER(stoull, unsigned long long, unsigned long long, strtoull, wcstoull)
PARSE_FLOAT(stof, float, strtof, wcstof)
PARSE_FLOAT(stod, double, strtod, wcstod)
PARSE_FLOAT(stold, long double, strtold, wcstold)

} // namespace __1
} // namespace std
