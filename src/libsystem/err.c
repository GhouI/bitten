/* Messages on standard error with the program name in front (err(3)). */
#define _GNU_SOURCE
#include <errno.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"

static void d_verrx(int eval, const char *fmt, va_list ap) {
    fprintf(stderr, "%s: ", program_invocation_short_name);
    if (fmt) vfprintf(stderr, fmt, ap);
    fputc('\n', stderr);
    exit(eval);
}
DX_FN(verrx);
static void d_errx(int eval, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    d_verrx(eval, fmt, ap);
}
DX_FN(errx);
static void d_warnx(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    fprintf(stderr, "%s: ", program_invocation_short_name);
    if (fmt) vfprintf(stderr, fmt, ap);
    fputc('\n', stderr);
    va_end(ap);
}
DX_FN(warnx);
static void d_warn(const char *fmt, ...) {
    int error = errno;
    va_list ap;
    va_start(ap, fmt);
    fprintf(stderr, "%s: ", program_invocation_short_name);
    if (fmt) {
        vfprintf(stderr, fmt, ap);
        fputs(": ", stderr);
    }
    fprintf(stderr, "%s\n", strerror(error));
    va_end(ap);
}
DX_FN(warn);
