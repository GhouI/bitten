/* The *_l forms of the character, conversion and collation functions, and
 * wide-character classes in Darwin's representation. */
#define _GNU_SOURCE
#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <locale.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <wchar.h>
#include <wctype.h>

#include "dx.h"

/* A NULL locale_t is the C locale. */
static locale_t host_locale(locale_t l) {
    static locale_t c_locale;
    if (l) return l;
    if (!c_locale) c_locale = newlocale(LC_ALL_MASK, "C", NULL);
    return c_locale;
}
#define IN_LOCALE(type, l, call)                            \
    ({                                                      \
        locale_t old_ = uselocale(host_locale(l));          \
        int saved_ = errno;                                 \
        errno = 0;                                          \
        type r_ = (call);                                   \
        if (errno) dx_set_errno(dx_errno_to_darwin(errno)); \
        errno = saved_;                                     \
        uselocale(old_);                                    \
        r_;                                                 \
    })

static double d_atof_l(const char *s, locale_t l) { return IN_LOCALE(double, l, strtod(s, NULL)); }
DX_FN(atof_l);
static size_t d_strxfrm_l(char *dst, const char *src, size_t n, locale_t l) { return IN_LOCALE(size_t, l, strxfrm(dst, src, n)); }
DX_FN(strxfrm_l);
static int d_strcasecmp_l(const char *a, const char *b, locale_t l) { return IN_LOCALE(int, l, strcasecmp(a, b)); }
DX_FN(strcasecmp_l);
static int d_strncasecmp_l(const char *a, const char *b, size_t n, locale_t l) { return IN_LOCALE(int, l, strncasecmp(a, b, n)); }
DX_FN(strncasecmp_l);
static char *d_strcasestr_l(const char *a, const char *b, locale_t l) { return IN_LOCALE(char *, l, strcasestr(a, b)); }
DX_FN(strcasestr_l);
static size_t d_wcsftime_l(wchar_t *buf, size_t n, const wchar_t *fmt, const struct tm *tm, locale_t l) {
    return IN_LOCALE(size_t, l, wcsftime(buf, n, fmt, tm));
}
DX_FN(wcsftime_l);
static char *d_strptime_l(const char *s, const char *fmt, struct tm *tm, locale_t l) {
    return IN_LOCALE(char *, l, strptime(s, fmt, tm));
}
DX_FN(strptime_l);

/* ---- multibyte conversion ---------------------------------------------------- */

static size_t d_mbrlen_l(const char *s, size_t n, mbstate_t *ps, locale_t l) { return IN_LOCALE(size_t, l, mbrlen(s, n, ps)); }
DX_FN(mbrlen_l);
static int d_mbtowc_l(wchar_t *pwc, const char *s, size_t n, locale_t l) { return IN_LOCALE(int, l, mbtowc(pwc, s, n)); }
DX_FN(mbtowc_l);
static int d_wctomb_l(char *s, wchar_t wc, locale_t l) { return IN_LOCALE(int, l, wctomb(s, wc)); }
DX_FN(wctomb_l);
static size_t d_mbstowcs_l(wchar_t *dst, const char *src, size_t n, locale_t l) { return IN_LOCALE(size_t, l, mbstowcs(dst, src, n)); }
DX_FN(mbstowcs_l);
static size_t d_wcstombs_l(char *dst, const wchar_t *src, size_t n, locale_t l) { return IN_LOCALE(size_t, l, wcstombs(dst, src, n)); }
DX_FN(wcstombs_l);
static size_t d_mbsnrtowcs_l(wchar_t *dst, const char **src, size_t nms, size_t n, mbstate_t *ps, locale_t l) {
    return IN_LOCALE(size_t, l, mbsnrtowcs(dst, src, nms, n, ps));
}
DX_FN(mbsnrtowcs_l);
static size_t d_wcsnrtombs_l(char *dst, const wchar_t **src, size_t nwc, size_t n, mbstate_t *ps, locale_t l) {
    return IN_LOCALE(size_t, l, wcsnrtombs(dst, src, nwc, n, ps));
}
DX_FN(wcsnrtombs_l);
static wint_t d_btowc_l(int c, locale_t l) { return IN_LOCALE(wint_t, l, btowc(c)); }
DX_FN(btowc_l);
static int d_wctob_l(wint_t c, locale_t l) { return IN_LOCALE(int, l, wctob(c)); }
DX_FN(wctob_l);
static int d_mbsinit_l(const mbstate_t *ps, locale_t l) { (void)l; return mbsinit(ps); }
DX_FN(mbsinit_l);


/* ---- wide-character classes --------------------------------------------------- */

/* Darwin's wctype_t is the _CTYPE_ mask the compiled macros test, not a
 * handle, so both are answered here. */
static const struct { const char *name; uint32_t mask; int (*test)(wint_t); } classes[] = {
    {"alnum", 0x500, iswalnum},   {"alpha", 0x100, iswalpha},   {"blank", 0x20000, iswblank},
    {"cntrl", 0x200, iswcntrl},   {"digit", 0x400, iswdigit},   {"graph", 0x800, iswgraph},
    {"lower", 0x1000, iswlower},  {"print", 0x40000, iswprint}, {"punct", 0x2000, iswpunct},
    {"space", 0x4000, iswspace},  {"upper", 0x8000, iswupper},  {"xdigit", 0x10000, iswxdigit},
};
#define CLASS_COUNT (sizeof classes / sizeof *classes)

static uint32_t d_wctype(const char *name) {
    for (size_t i = 0; i < CLASS_COUNT; i++)
        if (!strcmp(name, classes[i].name)) return classes[i].mask;
    return 0;
}
DX_FN(wctype);
static uint32_t d_wctype_l(const char *name, locale_t l) { (void)l; return d_wctype(name); }
DX_FN(wctype_l);
static int d_iswctype(wint_t c, uint32_t mask) {
    for (size_t i = 1; i < CLASS_COUNT; i++) /* alnum is alpha | digit */
        if ((mask & classes[i].mask) && classes[i].test(c)) return 1;
    return 0;
}
DX_FN(iswctype);
static int d_iswctype_l(wint_t c, uint32_t mask, locale_t l) { return IN_LOCALE(int, l, d_iswctype(c, mask)); }
DX_FN(iswctype_l);
static unsigned long d____runetype_l(int c, locale_t l) {
    unsigned long mask = 0;
    locale_t old = uselocale(host_locale(l));
    for (size_t i = 1; i < CLASS_COUNT; i++)
        if (c >= 0 && classes[i].test((wint_t)c)) mask |= classes[i].mask;
    uselocale(old);
    return mask;
}
DX_FN(___runetype_l);
static unsigned long d____runetype(int c) { return d____runetype_l(c, uselocale(NULL)); }
DX_FN(___runetype);
static int d___maskrune_l(int c, unsigned long f, locale_t l) { return (int)(d____runetype_l(c, l) & f); }
DX_FN(__maskrune_l);

#define WIDE_CLASS(name)                                                             \
    DX_PASS(name);                                                                   \
    static int d_##name##_l(wint_t c, locale_t l) { return IN_LOCALE(int, l, name(c)); } \
    DX_FN(name##_l)
WIDE_CLASS(iswalnum); WIDE_CLASS(iswalpha); WIDE_CLASS(iswblank); WIDE_CLASS(iswcntrl);
WIDE_CLASS(iswdigit); WIDE_CLASS(iswgraph); WIDE_CLASS(iswlower); WIDE_CLASS(iswprint);
WIDE_CLASS(iswpunct); WIDE_CLASS(iswspace); WIDE_CLASS(iswupper); WIDE_CLASS(iswxdigit);
#define NARROW_CLASS_L(name)                                                         \
    static int d_##name##_l(int c, locale_t l) { return IN_LOCALE(int, l, name(c)); } \
    DX_FN(name##_l)
NARROW_CLASS_L(isalnum); NARROW_CLASS_L(isalpha); NARROW_CLASS_L(isblank); NARROW_CLASS_L(iscntrl);
NARROW_CLASS_L(isdigit); NARROW_CLASS_L(isgraph); NARROW_CLASS_L(islower); NARROW_CLASS_L(isprint);
NARROW_CLASS_L(ispunct); NARROW_CLASS_L(isspace); NARROW_CLASS_L(isupper); NARROW_CLASS_L(isxdigit);
NARROW_CLASS_L(tolower); NARROW_CLASS_L(toupper);
static int d_digittoint(int c) {
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : 0;
}
DX_FN(digittoint);

DX_PASS(towlower); DX_PASS(towupper);
static wint_t d_towlower_l(wint_t c, locale_t l) { return IN_LOCALE(wint_t, l, towlower(c)); }
DX_FN(towlower_l);
static wint_t d_towupper_l(wint_t c, locale_t l) { return IN_LOCALE(wint_t, l, towupper(c)); }
DX_FN(towupper_l);
static int d_wctrans(const char *name) { return !strcmp(name, "tolower") ? 1 : !strcmp(name, "toupper") ? 2 : 0; }
DX_FN(wctrans);
static wint_t d_towctrans(wint_t c, int t) { return t == 1 ? towlower(c) : t == 2 ? towupper(c) : c; }
DX_FN(towctrans);
DX_PASS(wcpcpy); DX_PASS(wcpncpy); DX_PASS(wcslcpy); DX_PASS(wcslcat);
