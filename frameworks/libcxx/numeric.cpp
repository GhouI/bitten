/* The num_get and num_put facets: numbers in and out of streams. */
#include "ios.h"
#include "scan.h"

namespace std {
inline namespace __1 {

/* ---- num_get ---- */
const int __num_get_base::__num_get_buf_sz;
const char __num_get_base::__src[33] = "0123456789abcdefABCDEFxX+-pPiInN";
enum { INT_ATOMS = 26, FLOAT_ATOMS = 32, DIGIT_ATOMS = 22 };

int __num_get_base::__get_base(ios_base &s) {
    switch (s.flags() & ios_base::basefield) {
    case ios_base::oct: return 8;
    case ios_base::hex: return 16;
    case 0: return 0;
    }
    return 10;
}

/* g holds the digit count of each group read, leftmost first; the leftmost
 * may be short, the others must match the grouping exactly. */
void __check_grouping(const string &grouping, unsigned *g, unsigned *g_end, ios_base::iostate &err) {
    if (grouping.empty() || g_end - g < 2) return;
    size_t i = 0;
    for (unsigned *r = g_end - 1; r > g; r--) {
        char want = grouping[i];
        if (want > 0 && want < CHAR_MAX && (unsigned)want != *r) {
            err = ios_base::failbit;
            return;
        }
        if (i + 1 < grouping.size()) i++;
    }
    char want = grouping[i];
    if (want > 0 && want < CHAR_MAX && (*g > (unsigned)want || !*g)) err = ios_base::failbit;
}

template <class C> string __num_get<C>::__stage2_int_prep(ios_base &s, C *atoms, C &sep) {
    locale l = s.getloc();
    use_facet<ctype<C>>(l).widen(__src, __src + INT_ATOMS, atoms);
    const numpunct<C> &np = use_facet<numpunct<C>>(l);
    sep = np.thousands_sep();
    return np.grouping();
}
template <class C> string __num_get<C>::__stage2_float_prep(ios_base &s, C *atoms, C &point, C &sep) {
    locale l = s.getloc();
    use_facet<ctype<C>>(l).widen(__src, __src + FLOAT_ATOMS, atoms);
    const numpunct<C> &np = use_facet<numpunct<C>>(l);
    point = np.decimal_point();
    sep = np.thousands_sep();
    return np.grouping();
}

/* Both loops take one character: 0 accepts it, -1 ends the number. */
template <class C>
int __num_get<C>::__stage2_int_loop(C c, int base, char *a, char *&a_end, unsigned &dc, C sep, const string &grouping,
                                    unsigned *g, unsigned *&g_end, C *atoms) {
    if (a_end == a && (c == atoms[24] || c == atoms[25])) {
        *a_end++ = c == atoms[24] ? '+' : '-';
        dc = 0;
        return 0;
    }
    if (!grouping.empty() && c == sep) {
        if (g_end - g < __num_get_buf_sz) {
            *g_end++ = dc;
            dc = 0;
        }
        return 0;
    }
    ptrdiff_t f = find(atoms, atoms + INT_ATOMS, c) - atoms;
    if (f >= 24) return -1;
    if ((base == 8 || base == 10) && f >= base) return -1;
    if (base == 16 && f >= DIGIT_ATOMS) {
        if (a_end == a || a_end - a > 2 || a_end[-1] != '0') return -1;
        dc = 0;
        *a_end++ = __src[f];
        return 0;
    }
    *a_end++ = __src[f];
    dc++;
    return 0;
}
static char upper(char c) { return c >= 'a' && c <= 'z' ? (char)(c - 32) : c; }
template <class C>
int __num_get<C>::__stage2_float_loop(C c, bool &in_units, char &exp, char *a, char *&a_end, C point, C sep,
                                      const string &grouping, unsigned *g, unsigned *&g_end, unsigned &dc, C *atoms) {
    auto end_group = [&] {
        if (!grouping.empty() && g_end - g < __num_get_buf_sz) *g_end++ = dc;
    };
    if (c == point) {
        if (!in_units) return -1;
        in_units = false;
        *a_end++ = '.';
        end_group();
        return 0;
    }
    if (!grouping.empty() && c == sep) {
        if (!in_units) return -1;
        end_group();
        dc = 0;
        return 0;
    }
    ptrdiff_t f = find(atoms, atoms + FLOAT_ATOMS, c) - atoms;
    if (f >= FLOAT_ATOMS) return -1;
    char x = __src[f];
    if (x == '-' || x == '+') {
        if (a_end != a && upper(a_end[-1]) != upper(exp)) return -1;
        *a_end++ = x;
        return 0;
    }
    if (x == 'x' || x == 'X') exp = 'P';
    else if (upper(x) == exp) {
        exp = (char)(exp + 32); /* seen: a second one is just a digit */
        if (in_units) {
            in_units = false;
            end_group();
        }
    }
    *a_end++ = x;
    if (f < DIGIT_ATOMS) dc++;
    return 0;
}
template struct __num_get<char>;
template struct __num_get<wchar_t>;

/* The characters of a number, growing as needed. */
struct digits {
    string text;
    char *end;
    digits() : text(__num_get_base::__num_get_buf_sz, 0), end(text.data()) {}
    void make_room() {
        size_t n = (size_t)(end - text.data());
        if (n + 1 < text.size()) return;
        text.resize(2 * text.size());
        end = text.data() + n;
    }
};

template <class C, class I> static string read_integer(I &b, I e, ios_base &s, int base, ios_base::iostate &err, unsigned *g, unsigned *&g_end) {
    C atoms[INT_ATOMS], sep;
    string grouping = __num_get<C>::__stage2_int_prep(s, atoms, sep);
    digits d;
    unsigned dc = 0;
    for (; !(b == e); ++b) {
        d.make_room();
        if (__num_get<C>::__stage2_int_loop(*b, base, d.text.data(), d.end, dc, sep, grouping, g, g_end, atoms)) break;
    }
    if (!grouping.empty() && g_end - g < __num_get_base::__num_get_buf_sz) *g_end++ = dc;
    __check_grouping(grouping, g, g_end, err);
    return string(d.text.data(), d.end);
}
template <class V, class C, class I> static I get_integer(I b, I e, ios_base &s, ios_base::iostate &err, V &v) {
    unsigned g[__num_get_base::__num_get_buf_sz], *g_end = g;
    int base = __num_get_base::__get_base(s);
    err = ios_base::goodbit;
    string text = read_integer<C>(b, e, s, base, err, g, g_end);
    const char *p = text.c_str();
    char *stop = nullptr;
    constexpr bool is_signed = (V)-1 < 0;
    constexpr V highest = is_signed ? (V)(((unsigned long long)1 << (sizeof(V) * 8 - 1)) - 1) : (V)-1;
    constexpr V lowest = is_signed ? (V)(-highest - 1) : 0;
    int saved = errno;
    errno = 0;
    bool negative = *p == '-';
    if constexpr (is_signed) {
        long long wide = strtoll(p, &stop, base);
        bool over = errno == ERANGE || wide < lowest || wide > highest;
        v = over ? negative ? lowest : highest : (V)wide;
        if (over) err = ios_base::failbit;
    } else {
        unsigned long long wide = strtoull(negative ? p + 1 : p, &stop, base);
        bool over = errno == ERANGE || wide > highest;
        v = over ? highest : negative ? (V)-wide : (V)wide;
        if (over) err = ios_base::failbit;
    }
    errno = saved;
    if (text.empty() || *stop || stop == p) {
        v = 0;
        err = ios_base::failbit;
    }
    if (b == e) err |= ios_base::eofbit;
    return b;
}
static float parse_float(const char *p, char **e, float *) { return strtof(p, e); }
static double parse_float(const char *p, char **e, double *) { return strtod(p, e); }
static long double parse_float(const char *p, char **e, long double *) { return strtold(p, e); }
template <class V, class C, class I> static I get_float(I b, I e, ios_base &s, ios_base::iostate &err, V &v) {
    C atoms[FLOAT_ATOMS], point, sep;
    string grouping = __num_get<C>::__stage2_float_prep(s, atoms, point, sep);
    unsigned g[__num_get_base::__num_get_buf_sz], *g_end = g, dc = 0;
    bool in_units = true;
    char exp = 'E';
    digits d;
    for (; !(b == e); ++b) {
        d.make_room();
        if (__num_get<C>::__stage2_float_loop(*b, in_units, exp, d.text.data(), d.end, point, sep, grouping, g, g_end, dc, atoms)) break;
    }
    if (!grouping.empty() && in_units && g_end - g < __num_get_base::__num_get_buf_sz) *g_end++ = dc;
    err = ios_base::goodbit;
    string text(d.text.data(), d.end);
    char *stop = nullptr;
    int saved = errno;
    errno = 0;
    v = parse_float(text.c_str(), &stop, &v);
    if (errno == ERANGE) err = ios_base::failbit;
    errno = saved;
    if (text.empty() || *stop) {
        v = 0;
        err = ios_base::failbit;
    }
    __check_grouping(grouping, g, g_end, err);
    if (b == e) err |= ios_base::eofbit;
    return b;
}

#define GET template <class C, class I> I num_get<C, I>
#define GET_WITH(function, type) \
    GET::do_get(I b, I e, ios_base &s, ios_base::iostate &err, type &v) const { return function<type, C>(b, e, s, err, v); }
template <class C, class I> locale::id num_get<C, I>::id;
GET_WITH(get_integer, long)
GET_WITH(get_integer, long long)
GET_WITH(get_integer, unsigned short)
GET_WITH(get_integer, unsigned int)
GET_WITH(get_integer, unsigned long)
GET_WITH(get_integer, unsigned long long)
GET_WITH(get_float, float)
GET_WITH(get_float, double)
GET_WITH(get_float, long double)
GET::do_get(I b, I e, ios_base &s, ios_base::iostate &err, bool &v) const {
    if (!(s.flags() & ios_base::boolalpha)) {
        long n = -1;
        b = do_get(b, e, s, err, n);
        v = n != 0;
        if (n != 0 && n != 1) err = ios_base::failbit;
        return b;
    }
    locale l = s.getloc();
    const numpunct<C> &np = use_facet<numpunct<C>>(l);
    const basic_string<C> names[2] = {np.truename(), np.falsename()};
    err = ios_base::goodbit;
    v = scan_word(b, e, names, names + 2, use_facet<ctype<C>>(l), err, false) == 0;
    return b;
}
GET::do_get(I b, I e, ios_base &s, ios_base::iostate &err, void *&v) const {
    unsigned g[__num_get_base::__num_get_buf_sz], *g_end = g;
    err = ios_base::goodbit;
    string text = read_integer<C>(b, e, s, 16, err, g, g_end);
    char *stop = nullptr;
    v = (void *)strtoul(text.c_str(), &stop, 16);
    if (text.empty() || *stop) err = ios_base::failbit;
    if (b == e) err |= ios_base::eofbit;
    return b;
}
template class num_get<char>;
template class num_get<wchar_t>;

/* ---- num_put ---- */
void __num_put_base::__format_int(char *f, const char *len, bool is_signed, ios_base::fmtflags flags) {
    ios_base::fmtflags base = flags & ios_base::basefield;
    *f++ = '%';
    if ((flags & ios_base::showpos) && base != ios_base::oct && base != ios_base::hex && is_signed) *f++ = '+';
    if (flags & ios_base::showbase) *f++ = '#';
    while (*len) *f++ = *len++;
    if (base == ios_base::oct) *f++ = 'o';
    else if (base == ios_base::hex) *f++ = flags & ios_base::uppercase ? 'X' : 'x';
    else *f++ = is_signed ? 'd' : 'u';
    *f = 0;
}
/* Returns whether the format takes a precision argument. */
bool __num_put_base::__format_float(char *f, const char *len, ios_base::fmtflags flags) {
    ios_base::fmtflags style = flags & ios_base::floatfield;
    bool precision = style != ios_base::floatfield, big = flags & ios_base::uppercase;
    *f++ = '%';
    if (flags & ios_base::showpos) *f++ = '+';
    if (flags & ios_base::showpoint) *f++ = '#';
    if (precision) {
        *f++ = '.';
        *f++ = '*';
    }
    while (*len) *f++ = *len++;
    char c = style == ios_base::fixed ? 'f' : style == ios_base::scientific ? 'e' : precision ? 'g' : 'a';
    *f++ = big ? upper(c) : c;
    *f = 0;
    return precision;
}
char *__num_put_base::__identify_padding(char *b, char *e, const ios_base &s) {
    ios_base::fmtflags adjust = s.flags() & ios_base::adjustfield;
    if (adjust == ios_base::left) return e;
    if (adjust == ios_base::internal) {
        if (*b == '-' || *b == '+') return b + 1;
        if (e - b >= 2 && *b == '0' && upper(b[1]) == 'X') return b + 2;
    }
    return b;
}
/* Copies digits [b, e) with separators, counting groups from the right. */
template <class C> static C *group_digits(char *b, char *e, C *out, const ctype<C> &ct, const numpunct<C> &np, const string &grouping) {
    C *start = out, sep = np.thousands_sep();
    size_t group = 0;
    int in_group = 0;
    while (e != b) {
        char size = grouping[group];
        if (size > 0 && size < CHAR_MAX && in_group == size) {
            *out++ = sep;
            in_group = 0;
            if (group + 1 < grouping.size()) group++;
        }
        *out++ = ct.widen(*--e);
        in_group++;
    }
    reverse(start, out);
    return out;
}
static bool is_digit(char c) { return c >= '0' && c <= '9'; }
static bool is_xdigit(char c) { return is_digit(c) || (upper(c) >= 'A' && upper(c) <= 'F'); }
template <class C>
void __num_put<C>::__widen_and_group_int(char *nb, char *np, char *ne, C *ob, C *&op, C *&oe, const locale &l) {
    const ctype<C> &ct = use_facet<ctype<C>>(l);
    const numpunct<C> &punct = use_facet<numpunct<C>>(l);
    string grouping = punct.grouping();
    if (grouping.empty()) {
        ct.widen(nb, ne, ob);
        oe = ob + (ne - nb);
    } else {
        char *p = nb;
        oe = ob;
        if (*p == '-' || *p == '+') *oe++ = ct.widen(*p++);
        if (ne - p >= 2 && *p == '0' && upper(p[1]) == 'X') {
            *oe++ = ct.widen(*p++);
            *oe++ = ct.widen(*p++);
        }
        oe = group_digits(p, ne, oe, ct, punct, grouping);
    }
    op = np == ne ? oe : ob + (np - nb);
}
template <class C>
void __num_put<C>::__widen_and_group_float(char *nb, char *np, char *ne, C *ob, C *&op, C *&oe, const locale &l) {
    const ctype<C> &ct = use_facet<ctype<C>>(l);
    const numpunct<C> &punct = use_facet<numpunct<C>>(l);
    string grouping = punct.grouping();
    char *p = nb;
    oe = ob;
    if (*p == '-' || *p == '+') *oe++ = ct.widen(*p++);
    char *end = p;
    if (ne - p >= 2 && *p == '0' && upper(p[1]) == 'X') {
        *oe++ = ct.widen(*p++);
        *oe++ = ct.widen(*p++);
        for (end = p; end < ne && is_xdigit(*end);) end++;
    } else while (end < ne && is_digit(*end)) end++;
    if (grouping.empty()) {
        ct.widen(p, end, oe);
        oe += end - p;
    } else oe = group_digits(p, end, oe, ct, punct, grouping);
    if (end < ne && *end == '.') {
        *oe++ = punct.decimal_point();
        end++;
    }
    ct.widen(end, ne, oe);
    oe += ne - end;
    op = np == ne ? oe : ob + (np - nb);
}
template struct __num_put<char>;
template struct __num_put<wchar_t>;

template <class C, class O, class V> static O put_integer(O o, ios_base &s, C fill, V v, const char *len) {
    char format[8], text[32];
    __num_put_base::__format_int(format, len, (V)-1 < 0, s.flags());
    int n = snprintf(text, sizeof text, format, v);
    C out[64], *op, *oe;
    __num_put<C>::__widen_and_group_int(text, __num_put_base::__identify_padding(text, text + n, s), text + n, out, op, oe, s.getloc());
    return pad_and_output(o, out, op, oe, s, fill);
}
template <class C, class O, class V> static O put_float(O o, ios_base &s, C fill, V v, const char *len) {
    char format[8], small[64];
    bool precision = __num_put_base::__format_float(format, len, s.flags());
    auto print = [&](char *to, size_t size) {
        return precision ? snprintf(to, size, format, (int)s.precision(), v) : snprintf(to, size, format, v);
    };
    int n = print(small, sizeof small);
    string large;
    char *text = small;
    if (n >= (int)sizeof small) {
        large.resize((size_t)n + 1);
        text = large.data();
        n = print(text, (size_t)n + 1);
    }
    basic_string<C> out(2 * (size_t)n + 2, C());
    C *op, *oe;
    __num_put<C>::__widen_and_group_float(text, __num_put_base::__identify_padding(text, text + n, s), text + n, out.data(), op, oe, s.getloc());
    return pad_and_output(o, (const C *)out.data(), (const C *)op, (const C *)oe, s, fill);
}
#define PUT template <class C, class O> O num_put<C, O>
template <class C, class O> locale::id num_put<C, O>::id;
PUT::do_put(O o, ios_base &s, C fill, long v) const { return put_integer(o, s, fill, v, "l"); }
PUT::do_put(O o, ios_base &s, C fill, long long v) const { return put_integer(o, s, fill, v, "ll"); }
PUT::do_put(O o, ios_base &s, C fill, unsigned long v) const { return put_integer(o, s, fill, v, "l"); }
PUT::do_put(O o, ios_base &s, C fill, unsigned long long v) const { return put_integer(o, s, fill, v, "ll"); }
PUT::do_put(O o, ios_base &s, C fill, double v) const { return put_float(o, s, fill, v, ""); }
PUT::do_put(O o, ios_base &s, C fill, long double v) const { return put_float(o, s, fill, v, "L"); }
PUT::do_put(O o, ios_base &s, C fill, bool v) const {
    if (!(s.flags() & ios_base::boolalpha)) return do_put(o, s, fill, (long)v);
    const numpunct<C> &np = use_facet<numpunct<C>>(s.getloc());
    basic_string<C> name = v ? np.truename() : np.falsename();
    const C *b = name.data(), *e = b + name.size();
    return pad_and_output(o, b, (s.flags() & ios_base::adjustfield) == ios_base::left ? e : b, e, s, fill);
}
PUT::do_put(O o, ios_base &s, C fill, const void *v) const {
    char text[24];
    int n = snprintf(text, sizeof text, "0x%lx", (unsigned long)v);
    C out[24];
    use_facet<ctype<C>>(s.getloc()).widen(text, text + n, out);
    return pad_and_output(o, out, out + (__num_put_base::__identify_padding(text, text + n, s) - text), out + n, s, fill);
}
template class num_put<char>;
template class num_put<wchar_t>;

} // namespace __1
} // namespace std
