/* Formatting and scanning wide strings. glibc's wide formats agree with
 * Darwin's; errno does not. */
#define _GNU_SOURCE
#include <errno.h>
#include <locale.h>
#include <stdarg.h>
#include <stdio.h>
#include <time.h>
#include <wchar.h>

#include "dx.h"

/* A buffer that is too small is EOVERFLOW on Darwin (glibc leaves errno
 * alone or sets E2BIG); callers grow the buffer when they see it and give
 * up on EILSEQ. */
static int d_vswprintf(wchar_t *buf, size_t n, const wchar_t *fmt, va_list ap) {
    int saved = errno;
    errno = 0;
    int r = vswprintf(buf, n, fmt, ap);
    if (r < 0) dx_set_errno(errno == EILSEQ || errno == ENOMEM ? dx_errno_to_darwin(errno) : 84 /* EOVERFLOW */);
    errno = saved;
    return r;
}
DX_FN(vswprintf);
static int d_swprintf(wchar_t *buf, size_t n, const wchar_t *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    int r = d_vswprintf(buf, n, fmt, ap);
    va_end(ap);
    return r;
}
DX_FN(swprintf);

static int d_vswscanf(const wchar_t *s, const wchar_t *fmt, va_list ap) { return vswscanf(s, fmt, ap); }
DX_FN(vswscanf);
static int d_swscanf(const wchar_t *s, const wchar_t *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    int r = d_vswscanf(s, fmt, ap);
    va_end(ap);
    return r;
}
DX_FN(swscanf);

DX_PASS(wcstok);
DX_PASS(wcsftime);

static int d_vsprintf_l(char *buf, locale_t l, const char *fmt, va_list ap) {
    static locale_t c_locale;
    if (!l) { /* NULL is the C locale */
        if (!c_locale) c_locale = newlocale(LC_ALL_MASK, "C", NULL);
        l = c_locale;
    }
    locale_t old = uselocale(l);
    int r = vsprintf(buf, fmt, ap);
    uselocale(old);
    return r;
}
DX_FN(vsprintf_l);
