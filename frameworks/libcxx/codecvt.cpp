/* The codecvt facets: conversion between character encodings.
 *
 * Each is a pair of encodings, and an encoding is two functions: read one
 * code point, write one code point. */
#include "facets.h"

namespace std {
inline namespace __1 {

typedef codecvt_base::result result;
static const uint32_t MAX_UNICODE = 0x10ffff;

/* ---- encodings ---- */
struct utf8 {
    static const int longest = 4, bom_length = 3;
    template <class E> static bool skip_bom(const E *&p, const E *e) {
        if (e - p < 3 || (unsigned char)p[0] != 0xef || (unsigned char)p[1] != 0xbb || (unsigned char)p[2] != 0xbf) return false;
        p += 3;
        return true;
    }
    template <class E> static result read(const E *&p, const E *e, uint32_t &c) {
        unsigned char lead = (unsigned char)*p;
        if (lead < 0x80) {
            c = lead;
            p++;
            return codecvt_base::ok;
        }
        int n = lead < 0xc2 ? 0 : lead < 0xe0 ? 2 : lead < 0xf0 ? 3 : lead < 0xf5 ? 4 : 0;
        if (!n) return codecvt_base::error;
        c = lead & (0x7f >> n);
        for (int i = 1; i < n; i++) {
            if (e - p <= i) return codecvt_base::partial;
            unsigned char b = (unsigned char)p[i];
            /* the second byte rules out overlong forms, surrogates and
             * anything past U+10FFFF */
            unsigned low = i > 1 ? 0x80 : lead == 0xe0 ? 0xa0 : lead == 0xf0 ? 0x90 : 0x80;
            unsigned high = i > 1 ? 0xbf : lead == 0xed ? 0x9f : lead == 0xf4 ? 0x8f : 0xbf;
            if (b < low || b > high) return codecvt_base::error;
            c = c << 6 | (b & 0x3f);
        }
        p += n;
        return codecvt_base::ok;
    }
    template <class E> static result write(E *&p, E *e, uint32_t c) {
        int n = c < 0x80 ? 1 : c < 0x800 ? 2 : c < 0x10000 ? 3 : 4;
        if (e - p < n) return codecvt_base::partial;
        static const unsigned char lead[] = {0, 0, 0xc0, 0xe0, 0xf0};
        for (int i = n - 1; i > 0; i--, c >>= 6) p[i] = (E)(0x80 | (c & 0x3f));
        p[0] = (E)(lead[n] | c);
        p += n;
        return codecvt_base::ok;
    }
};
/* One unit per code point. */
struct one_unit {
    template <class I> static result read(const I *&p, const I *, uint32_t &c) {
        c = (uint32_t)*p;
        if (c >= 0xd800 && c < 0xe000) return codecvt_base::error;
        p++;
        return codecvt_base::ok;
    }
    template <class I> static result write(I *&p, I *e, uint32_t c) {
        if (sizeof(I) == 2 && c > 0xffff) return codecvt_base::error;
        if (p == e) return codecvt_base::partial;
        *p++ = (I)c;
        return codecvt_base::ok;
    }
};
/* UTF-16 in units of any width. */
struct utf16 {
    template <class I> static result read(const I *&p, const I *e, uint32_t &c) {
        c = (uint32_t)*p;
        if (c > 0xffff || (c >= 0xdc00 && c < 0xe000)) return codecvt_base::error;
        if (c < 0xd800 || c >= 0xe000) {
            p++;
            return codecvt_base::ok;
        }
        if (e - p < 2) return codecvt_base::partial;
        uint32_t low = (uint32_t)p[1];
        if (low < 0xdc00 || low >= 0xe000) return codecvt_base::error;
        c = 0x10000 + ((c - 0xd800) << 10) + (low - 0xdc00);
        p += 2;
        return codecvt_base::ok;
    }
    template <class I> static result write(I *&p, I *e, uint32_t c) {
        int n = c < 0x10000 ? 1 : 2;
        if (e - p < n) return codecvt_base::partial;
        if (n == 1) *p++ = (I)c;
        else {
            *p++ = (I)(0xd800 + ((c - 0x10000) >> 10));
            *p++ = (I)(0xdc00 + ((c - 0x10000) & 0x3ff));
        }
        return codecvt_base::ok;
    }
};
/* UTF-16 as bytes. */
template <bool Little> struct utf16_bytes {
    static const int longest = 4, bom_length = 2;
    static uint16_t unit(const char *p) {
        unsigned a = (unsigned char)p[0], b = (unsigned char)p[1];
        return (uint16_t)(Little ? b << 8 | a : a << 8 | b);
    }
    static bool skip_bom(const char *&p, const char *e) {
        if (e - p < 2 || unit(p) != 0xfeff) return false;
        p += 2;
        return true;
    }
    static result read(const char *&p, const char *e, uint32_t &c) {
        uint16_t units[2];
        ptrdiff_t n = min<ptrdiff_t>((e - p) / 2, 2);
        if (!n) return codecvt_base::partial;
        for (ptrdiff_t i = 0; i < n; i++) units[i] = unit(p + 2 * i);
        const uint16_t *u = units;
        result r = utf16::read(u, (const uint16_t *)units + n, c);
        p += 2 * (u - units);
        return r;
    }
    static result write(char *&p, char *e, uint32_t c) {
        uint16_t units[2], *u = units;
        utf16::write(u, units + 2, c);
        if (e - p < 2 * (u - units)) return codecvt_base::partial;
        for (uint16_t *i = units; i < u; i++) {
            *p++ = (char)(Little ? *i : *i >> 8);
            *p++ = (char)(Little ? *i >> 8 : *i);
        }
        return codecvt_base::ok;
    }
};

/* ---- the conversion loop ---- */
template <class From, class To, class A, class B>
static result convert(const A *f, const A *fe, const A *&fn, B *t, B *te, B *&tn, uint32_t limit = MAX_UNICODE) {
    result r = codecvt_base::ok;
    while (f != fe && r == codecvt_base::ok) {
        const A *next = f;
        uint32_t c;
        r = From::read(next, fe, c);
        if (r == codecvt_base::ok && c > limit) r = codecvt_base::error;
        if (r == codecvt_base::ok) r = To::write(t, te, c);
        if (r == codecvt_base::ok) f = next;
    }
    fn = f;
    tn = t;
    return r;
}
/* How many bytes make at most n internal units. */
template <class From, class To, class I, class A> static int measure(const A *f, const A *fe, size_t n, uint32_t limit = MAX_UNICODE) {
    const A *start = f;
    while (n && f != fe) {
        const A *next = f;
        uint32_t c;
        I units[2], *u = units;
        if (From::read(next, fe, c) != codecvt_base::ok || c > limit) break;
        if (To::write(u, units + min<size_t>(n, 2), c) != codecvt_base::ok) break;
        n -= (size_t)(u - units);
        f = next;
    }
    return (int)(f - start);
}

/* ---- codecvt<char, char>: nothing to do ---- */
template <> locale::id codecvt<char, char, mbstate_t>::id = locale::id();
template <> codecvt<char, char, mbstate_t>::codecvt(size_t refs) : locale::facet(refs) {}
template <> codecvt<char, char, mbstate_t>::~codecvt() {}
template <> result codecvt<char, char, mbstate_t>::do_out(mbstate_t &, const char *f, const char *, const char *&fn, char *t, char *, char *&tn) const {
    fn = f;
    tn = t;
    return noconv;
}
template <> result codecvt<char, char, mbstate_t>::do_in(mbstate_t &, const char *f, const char *, const char *&fn, char *t, char *, char *&tn) const {
    fn = f;
    tn = t;
    return noconv;
}
template <> result codecvt<char, char, mbstate_t>::do_unshift(mbstate_t &, char *t, char *, char *&tn) const {
    tn = t;
    return noconv;
}
template <> int codecvt<char, char, mbstate_t>::do_encoding() const noexcept { return 1; }
template <> bool codecvt<char, char, mbstate_t>::do_always_noconv() const noexcept { return true; }
template <> int codecvt<char, char, mbstate_t>::do_length(mbstate_t &, const char *f, const char *fe, size_t n) const {
    return (int)min((size_t)(fe - f), n);
}
template <> int codecvt<char, char, mbstate_t>::do_max_length() const noexcept { return 1; }
template class codecvt<char, char, mbstate_t>;

/* ---- codecvt<char16_t or char32_t, char or char8_t> ---- */
#define UNICODE_CODECVT(I, E, intern)                                                                              \
    template <> locale::id codecvt<I, E, mbstate_t>::id = locale::id();                                            \
    template <> codecvt<I, E, mbstate_t>::codecvt(size_t refs) : locale::facet(refs) {}                            \
    template <> codecvt<I, E, mbstate_t>::~codecvt() {}                                                            \
    template <> result codecvt<I, E, mbstate_t>::do_out(mbstate_t &, const I *f, const I *fe, const I *&fn, E *t, E *te, E *&tn) const { \
        return convert<intern, utf8>(f, fe, fn, t, te, tn);                                                        \
    }                                                                                                              \
    template <> result codecvt<I, E, mbstate_t>::do_in(mbstate_t &, const E *f, const E *fe, const E *&fn, I *t, I *te, I *&tn) const { \
        return convert<utf8, intern>(f, fe, fn, t, te, tn);                                                        \
    }                                                                                                              \
    template <> result codecvt<I, E, mbstate_t>::do_unshift(mbstate_t &, E *t, E *, E *&tn) const {                \
        tn = t;                                                                                                    \
        return noconv;                                                                                             \
    }                                                                                                              \
    template <> int codecvt<I, E, mbstate_t>::do_encoding() const noexcept { return 0; }                           \
    template <> bool codecvt<I, E, mbstate_t>::do_always_noconv() const noexcept { return false; }                 \
    template <> int codecvt<I, E, mbstate_t>::do_length(mbstate_t &, const E *f, const E *fe, size_t n) const {    \
        return measure<utf8, intern, I>(f, fe, n);                                                                 \
    }                                                                                                              \
    template <> int codecvt<I, E, mbstate_t>::do_max_length() const noexcept { return 4; }                         \
    template class codecvt<I, E, mbstate_t>;
UNICODE_CODECVT(char16_t, char, utf16)
UNICODE_CODECVT(char32_t, char, one_unit)
UNICODE_CODECVT(char16_t, char8_t, utf16)
UNICODE_CODECVT(char32_t, char8_t, one_unit)

/* ---- codecvt<wchar_t, char>: a byte per character in "C", else UTF-8 ---- */
struct bytes {
    static result read(const char *&p, const char *, uint32_t &c) {
        c = (unsigned char)*p++;
        return codecvt_base::ok;
    }
    static result write(char *&p, char *e, uint32_t c) {
        if (c > 0xff) return codecvt_base::error;
        if (p == e) return codecvt_base::partial;
        *p++ = (char)c;
        return codecvt_base::ok;
    }
};
typedef codecvt<wchar_t, char, mbstate_t> wide_codecvt;
static int unicode_marker;
locale::id wide_codecvt::id;
wide_codecvt::codecvt(size_t refs) : locale::facet(refs), __l_() {}
wide_codecvt::codecvt(const char *name, size_t refs) : locale::facet(refs), __l_(__is_c_locale(name) ? nullptr : &unicode_marker) {
    if (!__known_locale(name)) __unknown_locale("codecvt_byname<wchar_t, char, mbstate_t>::codecvt_byname", name);
}
wide_codecvt::~codecvt() {}
result wide_codecvt::do_out(mbstate_t &, const wchar_t *f, const wchar_t *fe, const wchar_t *&fn, char *t, char *te, char *&tn) const {
    return __l_ ? convert<one_unit, utf8>(f, fe, fn, t, te, tn) : convert<one_unit, bytes>(f, fe, fn, t, te, tn);
}
result wide_codecvt::do_in(mbstate_t &, const char *f, const char *fe, const char *&fn, wchar_t *t, wchar_t *te, wchar_t *&tn) const {
    return __l_ ? convert<utf8, one_unit>(f, fe, fn, t, te, tn) : convert<bytes, one_unit>(f, fe, fn, t, te, tn);
}
result wide_codecvt::do_unshift(mbstate_t &, char *t, char *, char *&tn) const {
    tn = t;
    return ok;
}
int wide_codecvt::do_encoding() const noexcept { return __l_ ? 0 : 1; }
bool wide_codecvt::do_always_noconv() const noexcept { return false; }
int wide_codecvt::do_length(mbstate_t &, const char *f, const char *fe, size_t n) const {
    return __l_ ? measure<utf8, one_unit, wchar_t>(f, fe, n) : (int)min((size_t)(fe - f), n);
}
int wide_codecvt::do_max_length() const noexcept { return __l_ ? 4 : 1; }

template <class I, class E, class S> codecvt_byname<I, E, S>::~codecvt_byname() {}
codecvt_byname<wchar_t, char, mbstate_t>::~codecvt_byname() {}
template class codecvt_byname<char, char, mbstate_t>;
template class codecvt_byname<char16_t, char, mbstate_t>;
template class codecvt_byname<char32_t, char, mbstate_t>;
template class codecvt_byname<char16_t, char8_t, mbstate_t>;
template class codecvt_byname<char32_t, char8_t, mbstate_t>;

/* ---- the <codecvt> header ---- */
#define HEADER_CODECVT(params, cls, I, external, intern)                                                          \
    params result cls::do_out(mbstate_t &, const I *f, const I *fe, const I *&fn, char *t, char *te, char *&tn) const { \
        fn = f;                                                                                                   \
        tn = t;                                                                                                   \
        if ((__mode_ & generate_header) && external::write(t, te, 0xfeff) != codecvt_base::ok) return codecvt_base::partial; \
        return convert<intern, external>(f, fe, fn, t, te, tn, (uint32_t)min<unsigned long>(__maxcode_, MAX_UNICODE)); \
    }                                                                                                             \
    params result cls::do_in(mbstate_t &, const char *f, const char *fe, const char *&fn, I *t, I *te, I *&tn) const { \
        if (__mode_ & consume_header) external::skip_bom(f, fe);                                                  \
        return convert<external, intern>(f, fe, fn, t, te, tn, (uint32_t)min<unsigned long>(__maxcode_, MAX_UNICODE)); \
    }                                                                                                             \
    params result cls::do_unshift(mbstate_t &, char *t, char *, char *&tn) const {                                \
        tn = t;                                                                                                   \
        return codecvt_base::noconv;                                                                              \
    }                                                                                                             \
    params int cls::do_encoding() const noexcept { return 0; }                                                    \
    params bool cls::do_always_noconv() const noexcept { return false; }                                          \
    params int cls::do_length(mbstate_t &, const char *f, const char *fe, size_t n) const {                       \
        const char *start = f;                                                                                    \
        if (__mode_ & consume_header) external::skip_bom(f, fe);                                                  \
        return (int)(f - start) + measure<external, intern, I>(f, fe, n, (uint32_t)min<unsigned long>(__maxcode_, MAX_UNICODE)); \
    }                                                                                                             \
    params int cls::do_max_length() const noexcept {                                                              \
        return external::longest + (__mode_ & consume_header ? external::bom_length : 0);                         \
    }
template <bool Little> using utf16_external = utf16_bytes<Little>;
HEADER_CODECVT(template <class I>, __codecvt_utf8<I>, I, utf8, one_unit)
HEADER_CODECVT(template <class I>, __codecvt_utf8_utf16<I>, I, utf8, utf16)
#define COMMA ,
HEADER_CODECVT(template <class I COMMA bool Little>, __codecvt_utf16<I COMMA Little>, I, utf16_external<Little>, one_unit)
#define EACH_WIDTH(X) X(wchar_t) X(char16_t) X(char32_t)
#define INSTANTIATE(I)                    \
    template class __codecvt_utf8<I>;       \
    template class __codecvt_utf8_utf16<I>; \
    template class __codecvt_utf16<I, false>; \
    template class __codecvt_utf16<I, true>;
EACH_WIDTH(INSTANTIATE)

/* The conversions std::filesystem::path makes. */
template <size_t> struct __narrow_to_utf8;
template <> struct __narrow_to_utf8<16> : codecvt<char16_t, char, mbstate_t> { ~__narrow_to_utf8(); };
template <> struct __narrow_to_utf8<32> : codecvt<char32_t, char, mbstate_t> { ~__narrow_to_utf8(); };
template <size_t> struct __widen_from_utf8;
template <> struct __widen_from_utf8<16> : codecvt<char16_t, char, mbstate_t> { ~__widen_from_utf8(); };
template <> struct __widen_from_utf8<32> : codecvt<char32_t, char, mbstate_t> { ~__widen_from_utf8(); };
__narrow_to_utf8<16>::~__narrow_to_utf8() {}
__narrow_to_utf8<32>::~__narrow_to_utf8() {}
__widen_from_utf8<16>::~__widen_from_utf8() {}
__widen_from_utf8<32>::~__widen_from_utf8() {}

} // namespace __1
} // namespace std
