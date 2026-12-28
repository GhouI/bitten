/* Locales, and wide and multibyte characters. */
#define _GNU_SOURCE
#include <errno.h>
#include <inttypes.h>
#include <langinfo.h>
#include <locale.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <wchar.h>

#include "dx.h"

/* ---- locale ------------------------------------------------------------ */

/* Darwin LC_*_MASK bit order: COLLATE CTYPE MESSAGES MONETARY NUMERIC TIME */
static int host_locale_mask(int d) {
    int h = 0;
    if (d & 1) h |= LC_COLLATE_MASK;
    if (d & 2) h |= LC_CTYPE_MASK;
    if (d & 4) h |= LC_MESSAGES_MASK;
    if (d & 8) h |= LC_MONETARY_MASK;
    if (d & 16) h |= LC_NUMERIC_MASK;
    if (d & 32) h |= LC_TIME_MASK;
    return h;
}
/* NULL is the C locale to these, and LC_GLOBAL_LOCALE names the one
 * setlocale changes; glibc takes neither everywhere. */
static locale_t d_duplocale(locale_t l) { return l ? duplocale(l) : newlocale(LC_ALL_MASK, "C", (locale_t)0); }
DX_FN(duplocale);
static int d_freelocale(locale_t l) {
    if (l && l != LC_GLOBAL_LOCALE) freelocale(l);
    return 0;
}
DX_FN(freelocale);
/* The base stays the caller's: Darwin copies it where glibc takes it over. */
static locale_t d_newlocale(int mask, const char *name, locale_t base) {
    locale_t copy = d_duplocale(base), l = newlocale(host_locale_mask(mask), name, copy);
    if (!l) l = newlocale(host_locale_mask(mask), "C", copy);
    return l;
}
DX_FN(newlocale);
DX_PASS(uselocale);
/* Darwin LC_* categories: ALL 0 COLLATE 1 CTYPE 2 MONETARY 3 NUMERIC 4 TIME 5 MESSAGES 6 */
extern int dx_mb_cur_max;
static char *d_setlocale(int cat, const char *name) {
    static const int map[] = {LC_ALL, LC_COLLATE, LC_CTYPE, LC_MONETARY, LC_NUMERIC, LC_TIME, LC_MESSAGES};
    if (cat < 0 || cat > 6) return NULL;
    char *r = setlocale(map[cat], name);
    if (!r && name) r = setlocale(map[cat], "C");
    if (name) dx_mb_cur_max = (int)MB_CUR_MAX;
    return r;
}
DX_FN(setlocale);
DX_PASS(localeconv);

static nl_item host_nl_item(int d) {
    static const nl_item base[] = {CODESET, D_T_FMT, D_FMT, T_FMT, T_FMT_AMPM, AM_STR, PM_STR};
    if (d >= 0 && d <= 6) return base[d];
    if (d >= 7 && d <= 13) return DAY_1 + (d - 7);
    if (d >= 14 && d <= 20) return ABDAY_1 + (d - 14);
    if (d >= 21 && d <= 32) return MON_1 + (d - 21);
    if (d >= 33 && d <= 44) return ABMON_1 + (d - 33);
    switch (d) {
    case 45: return ERA;
    case 46: return ERA_D_FMT;
    case 47: return ERA_D_T_FMT;
    case 48: return ERA_T_FMT;
    case 49: return ALT_DIGITS;
    case 50: return RADIXCHAR;
    case 51: return THOUSEP;
    case 52: return YESEXPR;
    case 53: return NOEXPR;
    case 56: return CRNCYSTR;
    }
    return CODESET;
}
static char *d_nl_langinfo(int item) { return nl_langinfo(host_nl_item(item)); }
DX_FN(nl_langinfo);
static int use_default_locale(locale_t l) { return !l || l == LC_GLOBAL_LOCALE; }
static char *d_nl_langinfo_l(int item, locale_t l) {
    return use_default_locale(l) ? nl_langinfo(host_nl_item(item)) : nl_langinfo_l(host_nl_item(item), l);
}
DX_FN(nl_langinfo_l);

/* ---- wide characters ---------------------------------------------------
 * Both Darwin x86-64 and Linux x86-64 use signed 32-bit UTF-32 wchar_t, and
 * glibc's 8-byte mbstate_t fits inside Darwin's 128-byte mbstate_t (both use
 * all-zeros for the initial shift state). Functions that set errno (including
 * EILSEQ, which is 84 on Linux vs 92 on Darwin) or accept Darwin's NULL
 * locale_t are wrapped accordingly. */
_Static_assert(sizeof(wchar_t) == 4 && (wchar_t)-1 < 0,
               "Darwin and Linux share signed 32-bit wchar_t");
_Static_assert(sizeof(mbstate_t) <= 128,
               "glibc mbstate_t fits inside Darwin's 128-byte mbstate_t");

#define DX_WIDE_ERRNO(type, call)                                      \
    do {                                                               \
        int saved_ = errno;                                            \
        errno = 0;                                                     \
        type r_ = (call);                                              \
        if (errno) dx_set_errno(dx_errno_to_darwin(errno));            \
        errno = saved_;                                                \
        return r_;                                                     \
    } while (0)

static size_t d_mbstowcs(wchar_t *dst, const char *src, size_t n) {
    DX_WIDE_ERRNO(size_t, mbstowcs(dst, src, n));
}
DX_FN(mbstowcs);
static size_t d_wcstombs(char *dst, const wchar_t *src, size_t n) {
    DX_WIDE_ERRNO(size_t, wcstombs(dst, src, n));
}
DX_FN(wcstombs);
static size_t d_mbrtowc(wchar_t *pwc, const char *s, size_t n, mbstate_t *ps) {
    DX_WIDE_ERRNO(size_t, mbrtowc(pwc, s, n, ps));
}
DX_FN(mbrtowc);
static size_t d_wcrtomb(char *s, wchar_t wc, mbstate_t *ps) {
    DX_WIDE_ERRNO(size_t, wcrtomb(s, wc, ps));
}
DX_FN(wcrtomb);
static int d_mbtowc(wchar_t *pwc, const char *s, size_t n) {
    DX_WIDE_ERRNO(int, mbtowc(pwc, s, n));
}
DX_FN(mbtowc);
static int d_wctomb(char *s, wchar_t wc) {
    DX_WIDE_ERRNO(int, wctomb(s, wc));
}
DX_FN(wctomb);
static int d_mblen(const char *s, size_t n) {
    DX_WIDE_ERRNO(int, mblen(s, n));
}
DX_FN(mblen);
static size_t d_mbsrtowcs(wchar_t *dst, const char **src, size_t len, mbstate_t *ps) {
    DX_WIDE_ERRNO(size_t, mbsrtowcs(dst, src, len, ps));
}
DX_FN(mbsrtowcs);
static size_t d_wcsrtombs(char *dst, const wchar_t **src, size_t len, mbstate_t *ps) {
    DX_WIDE_ERRNO(size_t, wcsrtombs(dst, src, len, ps));
}
DX_FN(wcsrtombs);
static size_t d_mbrlen(const char *s, size_t n, mbstate_t *ps) {
    DX_WIDE_ERRNO(size_t, mbrlen(s, n, ps));
}
DX_FN(mbrlen);
static size_t d_mbsnrtowcs(wchar_t *dst, const char **src, size_t nms, size_t len, mbstate_t *ps) {
    DX_WIDE_ERRNO(size_t, mbsnrtowcs(dst, src, nms, len, ps));
}
DX_FN(mbsnrtowcs);
static size_t d_wcsnrtombs(char *dst, const wchar_t **src, size_t nwc, size_t len, mbstate_t *ps) {
    DX_WIDE_ERRNO(size_t, wcsnrtombs(dst, src, nwc, len, ps));
}
DX_FN(wcsnrtombs);

DX_PASS(wcslen); DX_PASS(wcsnlen); DX_PASS(wcwidth); DX_PASS(wcswidth); DX_PASS(mbsinit);
DX_PASS(wcscmp); DX_PASS(wcsncmp); DX_PASS(wcscasecmp); DX_PASS(wcsncasecmp);
DX_PASS(wcscpy); DX_PASS(wcsncpy); DX_PASS(wcscat); DX_PASS(wcsncat);
DX_PASS(wcschr); DX_PASS(wcsrchr); DX_PASS(wcsstr); DX_PASS(wcspbrk);
DX_PASS(wcsspn); DX_PASS(wcscspn); DX_PASS(wcscoll); DX_PASS(wcsxfrm);
DX_PASS(wmemcpy); DX_PASS(wmemset); DX_PASS(wmemchr); DX_PASS(wmemcmp); DX_PASS(wmemmove);
DX_PASS(btowc); DX_PASS(wctob);

static int d_wcscasecmp_l(const wchar_t *a, const wchar_t *b, locale_t l) {
    return use_default_locale(l) ? wcscasecmp(a, b) : wcscasecmp_l(a, b, l);
}
DX_FN(wcscasecmp_l);
static int d_wcsncasecmp_l(const wchar_t *a, const wchar_t *b, size_t n, locale_t l) {
    return use_default_locale(l) ? wcsncasecmp(a, b, n) : wcsncasecmp_l(a, b, n, l);
}
DX_FN(wcsncasecmp_l);
static int d_wcscoll_l(const wchar_t *a, const wchar_t *b, locale_t l) {
    return use_default_locale(l) ? wcscoll(a, b) : wcscoll_l(a, b, l);
}
DX_FN(wcscoll_l);
static size_t d_wcsxfrm_l(wchar_t *dst, const wchar_t *src, size_t n, locale_t l) {
    return use_default_locale(l) ? wcsxfrm(dst, src, n) : wcsxfrm_l(dst, src, n, l);
}
DX_FN(wcsxfrm_l);

static wchar_t *d_wcsdup(const wchar_t *s) {
    DX_WIDE_ERRNO(wchar_t *, wcsdup(s));
}
DX_FN(wcsdup);
static double d_wcstod(const wchar_t *s, wchar_t **end) {
    DX_WIDE_ERRNO(double, wcstod(s, end));
}
DX_FN(wcstod);
static float d_wcstof(const wchar_t *s, wchar_t **end) {
    DX_WIDE_ERRNO(float, wcstof(s, end));
}
DX_FN(wcstof);
static long double d_wcstold(const wchar_t *s, wchar_t **end) {
    DX_WIDE_ERRNO(long double, wcstold(s, end));
}
DX_FN(wcstold);
static long d_wcstol(const wchar_t *s, wchar_t **end, int base) {
    DX_WIDE_ERRNO(long, wcstol(s, end, base));
}
DX_FN(wcstol);
static long long d_wcstoll(const wchar_t *s, wchar_t **end, int base) {
    DX_WIDE_ERRNO(long long, wcstoll(s, end, base));
}
DX_FN(wcstoll);
static unsigned long d_wcstoul(const wchar_t *s, wchar_t **end, int base) {
    DX_WIDE_ERRNO(unsigned long, wcstoul(s, end, base));
}
DX_FN(wcstoul);
static unsigned long long d_wcstoull(const wchar_t *s, wchar_t **end, int base) {
    DX_WIDE_ERRNO(unsigned long long, wcstoull(s, end, base));
}
DX_FN(wcstoull);
static intmax_t d_wcstoimax(const wchar_t *s, wchar_t **end, int base) {
    DX_WIDE_ERRNO(intmax_t, wcstoimax(s, end, base));
}
DX_FN(wcstoimax);
static uintmax_t d_wcstoumax(const wchar_t *s, wchar_t **end, int base) {
    DX_WIDE_ERRNO(uintmax_t, wcstoumax(s, end, base));
}
DX_FN(wcstoumax);
static double d_wcstod_l(const wchar_t *s, wchar_t **end, locale_t l) {
    DX_WIDE_ERRNO(double, use_default_locale(l) ? wcstod(s, end) : wcstod_l(s, end, l));
}
DX_FN(wcstod_l);
static float d_wcstof_l(const wchar_t *s, wchar_t **end, locale_t l) {
    DX_WIDE_ERRNO(float, use_default_locale(l) ? wcstof(s, end) : wcstof_l(s, end, l));
}
DX_FN(wcstof_l);
static long double d_wcstold_l(const wchar_t *s, wchar_t **end, locale_t l) {
    DX_WIDE_ERRNO(long double, use_default_locale(l) ? wcstold(s, end) : wcstold_l(s, end, l));
}
DX_FN(wcstold_l);
static long d_wcstol_l(const wchar_t *s, wchar_t **end, int base, locale_t l) {
    DX_WIDE_ERRNO(long, use_default_locale(l) ? wcstol(s, end, base) : wcstol_l(s, end, base, l));
}
DX_FN(wcstol_l);
static long long d_wcstoll_l(const wchar_t *s, wchar_t **end, int base, locale_t l) {
    DX_WIDE_ERRNO(long long, use_default_locale(l) ? wcstoll(s, end, base) : wcstoll_l(s, end, base, l));
}
DX_FN(wcstoll_l);
static unsigned long d_wcstoul_l(const wchar_t *s, wchar_t **end, int base, locale_t l) {
    DX_WIDE_ERRNO(unsigned long, use_default_locale(l) ? wcstoul(s, end, base) : wcstoul_l(s, end, base, l));
}
DX_FN(wcstoul_l);
static unsigned long long d_wcstoull_l(const wchar_t *s, wchar_t **end, int base, locale_t l) {
    DX_WIDE_ERRNO(unsigned long long, use_default_locale(l) ? wcstoull(s, end, base) : wcstoull_l(s, end, base, l));
}
DX_FN(wcstoull_l);
#undef DX_WIDE_ERRNO

DX_PASS(pause); DX_PASS(mkstemps);

static long d_times(void *buf) {
    if (buf) memset(buf, 0, 32);
    return 0;
}
DX_FN(times);

/* src/loader/chkstk.S */
extern void dx_chkstk_darwin(void);
DX_EXPORT("____chkstk_darwin", dx_chkstk_darwin);
