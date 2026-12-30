/* Messages with the program's name in front (err(3)): on standard error, or
 * the file err_set_file names. */
#define _GNU_SOURCE
#include <errno.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "dx_stdio.h"

static d_FILE *file;
static void (*leaving)(int);
static void d_err_set_file(void *f) { file = f; }
DX_FN(err_set_file);
static void d_err_set_exit(void (*f)(int)) { leaving = f; }
DX_FN(err_set_exit);

/* With a code (Darwin's), what it means comes last. */
static void say(int code, const char *fmt, va_list ap) {
    FILE *to = dx_file_host(file ? file : dx_stderr);
    fprintf(to, "%s: ", program_invocation_short_name);
    if (fmt) vfprintf(to, fmt, ap);
    if (code >= 0) fprintf(to, "%s%s", fmt ? ": " : "", strerror(dx_errno_from_darwin(code)));
    fputc('\n', to);
}
static _Noreturn void leave(int status) {
    if (leaving) leaving(status);
    exit(status);
}
static int code_now(void) { return dx_thread_self()->d_errno; }

#define SAID(code)          \
    do {                    \
        int code_ = (code); \
        va_list ap;         \
        va_start(ap, fmt);  \
        say(code_, fmt, ap);\
        va_end(ap);         \
    } while (0)

static void d_vwarn(const char *fmt, va_list ap) { say(code_now(), fmt, ap); }
DX_FN(vwarn);
static void d_vwarnc(int code, const char *fmt, va_list ap) { say(code, fmt, ap); }
DX_FN(vwarnc);
static void d_vwarnx(const char *fmt, va_list ap) { say(-1, fmt, ap); }
DX_FN(vwarnx);
static void d_warn(const char *fmt, ...) { SAID(code_now()); }
DX_FN(warn);
static void d_warnc(int code, const char *fmt, ...) { SAID(code); }
DX_FN(warnc);
static void d_warnx(const char *fmt, ...) { SAID(-1); }
DX_FN(warnx);

static void d_verr(int status, const char *fmt, va_list ap) { say(code_now(), fmt, ap); leave(status); }
DX_FN(verr);
static void d_verrc(int status, int code, const char *fmt, va_list ap) { say(code, fmt, ap); leave(status); }
DX_FN(verrc);
static void d_verrx(int status, const char *fmt, va_list ap) { say(-1, fmt, ap); leave(status); }
DX_FN(verrx);
static void d_err(int status, const char *fmt, ...) { SAID(code_now()); leave(status); }
DX_FN(err);
static void d_errc(int status, int code, const char *fmt, ...) { SAID(code); leave(status); }
DX_FN(errc);
static void d_errx(int status, const char *fmt, ...) { SAID(-1); leave(status); }
DX_FN(errx);
