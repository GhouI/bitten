/* stdio on Darwin's FILE.
 *
 * macOS's <stdio.h> inlines getc_unlocked, putc_unlocked, feof_unlocked,
 * ferror_unlocked, clearerr_unlocked and fileno_unlocked into programs, so
 * FILE cannot be the host's: that code reads and writes its fields. Here a
 * FILE has Darwin's layout and points at a host stream that does the work.
 * Its buffer counts stay zero, which sends every inlined getc to __srget
 * and every putc to __swbuf; its flags and descriptor follow the host's. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <wchar.h>

#include "darwin_abi.h"
#include "dx.h"
#include "dx_stdio.h"

struct d_sbuf { unsigned char *base; int size; };
struct d_FILE {
    unsigned char *p;
    int r, w;
    int16_t flags, file;
    struct d_sbuf bf;
    int lbfsize;
    void *cookie, *close, *read, *seek, *write;
    struct d_sbuf ub;
    void *extra;
    int ur;
    unsigned char ubuf[3], nbuf[1];
    struct d_sbuf lb;
    int blksize;
    int64_t offset;
    /* beyond Darwin's fields */
    FILE *host;
    char *line; /* fgetln's */
    size_t line_size;
};
_Static_assert(offsetof(struct d_FILE, flags) == 16 && offsetof(struct d_FILE, lbfsize) == 40 &&
               offsetof(struct d_FILE, extra) == 104 && offsetof(struct d_FILE, host) == 152, "Darwin FILE");
enum { S_RD = 4, S_WR = 8, S_EOF = 0x20, S_ERR = 0x40 };

static d_FILE std_files[3];
d_FILE *dx_stdin = &std_files[0], *dx_stdout = &std_files[1], *dx_stderr = &std_files[2];
DX_EXPORT("___stdinp", &dx_stdin);
DX_EXPORT("___stdoutp", &dx_stdout);
DX_EXPORT("___stderrp", &dx_stderr);

static void attach(d_FILE *f, FILE *host) {
    f->host = host;
    f->r = f->w = f->lbfsize = 0;
    int fd = fileno(host);
    f->file = (int16_t)(fd < 0 || fd > SHRT_MAX ? -1 : fd);
    f->flags = S_RD | S_WR;
}
__attribute__((constructor)) static void stdio_init(void) {
    attach(dx_stdin, stdin);
    attach(dx_stdout, stdout);
    attach(dx_stderr, stderr);
}

d_FILE *dx_file_wrap(FILE *host) {
    if (!host) return NULL;
    d_FILE *f = calloc(1, sizeof *f);
    if (!f) { fclose(host); errno = ENOMEM; return NULL; }
    attach(f, host);
    return f;
}

/* clearerr_unlocked clears only the flags this side holds. */
FILE *dx_file_host(d_FILE *f) {
    int held = (feof_unlocked(f->host) ? S_EOF : 0) | (ferror_unlocked(f->host) ? S_ERR : 0);
    if (held & ~f->flags) clearerr_unlocked(f->host);
    return f->host;
}
static void sync_flags(d_FILE *f) {
    f->flags = (int16_t)((f->flags & ~(S_EOF | S_ERR)) | (feof_unlocked(f->host) ? S_EOF : 0) |
                         (ferror_unlocked(f->host) ? S_ERR : 0));
}

/* Run a host call on f's stream; when `failed` (of the result r) holds,
 * its errno becomes the program's. */
#define ON(f, type, expr, failed)                                  \
    ({                                                             \
        FILE *h = dx_file_host(f);                                 \
        errno = 0;                                                 \
        type r = (expr);                                           \
        int e_ = errno;                                            \
        sync_flags(f);                                             \
        if (e_ && (failed)) dx_set_errno(dx_errno_to_darwin(e_));  \
        r;                                                         \
    })

/* ---- opening and closing ------------------------------------------------- */

static d_FILE *opened(FILE *host) {
    d_FILE *f = dx_file_wrap(host);
    if (!f) dx_set_errno(dx_errno_to_darwin(errno));
    return f;
}
static d_FILE *d_fopen(const char *path, const char *mode) {
    char buf[PATH_MAX];
    if (mode[0] != 'r' && dx_is_console(path)) {
        int fd = fcntl(STDERR_FILENO, F_DUPFD_CLOEXEC, 0);
        return opened(fd < 0 ? NULL : fdopen(fd, "w"));
    }
    return opened(fopen(dx_path(path, buf, sizeof buf), mode));
}
DX_FN(fopen);
DX_EXPORT("_fopen$DARWIN_EXTSN", d_fopen);
static d_FILE *d_fdopen(int fd, const char *mode) { return opened(fdopen(fd, mode)); }
DX_FN(fdopen);
DX_EXPORT("_fdopen$DARWIN_EXTSN", d_fdopen);
static d_FILE *d_tmpfile(void) { return opened(tmpfile()); }
DX_FN(tmpfile);
char *dx_shell_command(const char *cmd); /* proc.c */
static d_FILE *d_popen(const char *command, const char *mode) {
    char *with_lib = dx_shell_command(command);
    d_FILE *f = with_lib ? opened(popen(with_lib, mode)) : NULL;
    free(with_lib);
    return f;
}
DX_FN(popen);
DX_EXPORT("_popen$DARWIN_EXTSN", d_popen);
static d_FILE *d_fmemopen(void *buf, size_t n, const char *mode) { return opened(fmemopen(buf, n, mode)); }
DX_FN(fmemopen);
static d_FILE *d_open_memstream(char **buf, size_t *n) { return opened(open_memstream(buf, n)); }
DX_FN(open_memstream);

static void discard(d_FILE *f) {
    dx_free(f->line);
    free(f);
}
static d_FILE *d_freopen(const char *path, const char *mode, d_FILE *f) {
    char buf[PATH_MAX];
    FILE *h = freopen(path ? dx_path(path, buf, sizeof buf) : NULL, mode, f->host);
    if (!h) {
        dx_set_errno(dx_errno_to_darwin(errno));
        return NULL;
    }
    attach(f, h);
    return f;
}
DX_FN(freopen);
DX_EXPORT("_freopen$DARWIN_EXTSN", d_freopen);
int dx_file_close(d_FILE *f) {
    if (f >= std_files && f < std_files + 3) {
        /* bitten writes to these too, so only the descriptor goes: later
         * output fails with EBADF, and freopen can bring the stream back. */
        int r = fflush(f->host);
        return close(fileno(f->host)) < 0 ? EOF : r;
    }
    int r = fclose(f->host), e = errno;
    discard(f);
    errno = e;
    return r;
}
static int d_fclose(d_FILE *f) { return DX_RET(dx_file_close(f)); }
DX_FN(fclose);
static int d_pclose(d_FILE *f) {
    int r = pclose(f->host), e = errno;
    discard(f);
    errno = e;
    return r < 0 ? DX_RET(r) : dx_wait_status_from_host(r);
}
DX_FN(pclose);

/* A stream over the program's own functions. */
struct callbacks {
    void *cookie;
    int (*read)(void *, char *, int);
    int (*write)(void *, const char *, int);
    int64_t (*seek)(void *, int64_t, int);
    int (*close)(void *);
};
static int cookie_count(size_t n) { return n > INT_MAX ? INT_MAX : (int)n; }
/* The program's functions report through Darwin's errno. */
static void host_errno(void) { errno = dx_errno_from_darwin(dx_thread_self()->d_errno); }
static ssize_t cookie_read(void *c, char *buf, size_t n) {
    struct callbacks *cb = c;
    int r = cb->read(cb->cookie, buf, cookie_count(n));
    if (r < 0) host_errno();
    return r;
}
static ssize_t cookie_write(void *c, const char *buf, size_t n) {
    struct callbacks *cb = c;
    int r = cb->write(cb->cookie, buf, cookie_count(n));
    if (r < 0) host_errno();
    return r < 0 ? 0 : r;
}
static int cookie_seek(void *c, off64_t *at, int whence) {
    struct callbacks *cb = c;
    int64_t r = cb->seek(cb->cookie, *at, whence);
    if (r < 0) { host_errno(); return -1; }
    *at = r;
    return 0;
}
static int cookie_close(void *c) {
    struct callbacks *cb = c;
    int r = cb->close ? cb->close(cb->cookie) : 0;
    if (r) host_errno();
    free(cb);
    return r;
}
static d_FILE *d_funopen(void *cookie, int (*rd)(void *, char *, int), int (*wr)(void *, const char *, int),
                         int64_t (*sk)(void *, int64_t, int), int (*cl)(void *)) {
    struct callbacks *cb = rd || wr ? malloc(sizeof *cb) : NULL;
    if (!cb) { dx_set_errno(rd || wr ? 12 : 22); return NULL; }
    *cb = (struct callbacks){cookie, rd, wr, sk, cl};
    cookie_io_functions_t io = {rd ? cookie_read : NULL, wr ? cookie_write : NULL, sk ? cookie_seek : NULL,
                                cookie_close};
    FILE *h = fopencookie(cb, rd && wr ? "r+" : rd ? "r" : "w", io);
    if (!h) free(cb);
    return opened(h);
}
DX_FN(funopen);

/* ---- bytes ------------------------------------------------------------------ */

static int d_getc(d_FILE *f) { return ON(f, int, fgetc(h), r == EOF); }
DX_EXPORT("_fgetc", d_getc);
DX_EXPORT("_getc", d_getc);
static int d_getc_unlocked(d_FILE *f) { return ON(f, int, fgetc_unlocked(h), r == EOF); }
DX_FN(getc_unlocked);
static int d___srget(d_FILE *f) {
    f->r = 0; /* the caller has just taken one from an empty buffer */
    return d_getc_unlocked(f);
}
DX_FN(__srget);
static int d_getchar(void) { return d_getc(dx_stdin); }
DX_FN(getchar);
static int d_getchar_unlocked(void) { return d_getc_unlocked(dx_stdin); }
DX_FN(getchar_unlocked);
static int d_putc(int c, d_FILE *f) { return ON(f, int, fputc(c, h), r == EOF); }
DX_EXPORT("_fputc", d_putc);
DX_EXPORT("_putc", d_putc);
static int d_putc_unlocked(int c, d_FILE *f) { return ON(f, int, fputc_unlocked(c, h), r == EOF); }
DX_FN(putc_unlocked);
static int d___swbuf(int c, d_FILE *f) {
    f->w = 0;
    return d_putc_unlocked(c, f);
}
DX_FN(__swbuf);
static int d_putchar(int c) { return d_putc(c, dx_stdout); }
DX_FN(putchar);
static int d_putchar_unlocked(int c) { return d_putc_unlocked(c, dx_stdout); }
DX_FN(putchar_unlocked);
static int d_ungetc(int c, d_FILE *f) { return ON(f, int, ungetc(c, h), r == EOF); }
DX_FN(ungetc);
static int d_getw(d_FILE *f) { return ON(f, int, getw(h), r == EOF); }
DX_FN(getw);
static int d_putw(int v, d_FILE *f) { return ON(f, int, putw(v, h), r == EOF); }
DX_FN(putw);

size_t dx_file_read(void *p, size_t size, size_t n, d_FILE *f) { return ON(f, size_t, fread(p, size, n, h), r < n); }
DX_EXPORT("_fread", dx_file_read);
size_t dx_file_write(const void *p, size_t size, size_t n, d_FILE *f) {
    return ON(f, size_t, fwrite(p, size, n, h), r < n);
}
DX_EXPORT("_fwrite", dx_file_write);
static char *d_fgets(char *s, int n, d_FILE *f) { return ON(f, char *, fgets(s, n, h), !r); }
DX_FN(fgets);
static int d_fputs(const char *s, d_FILE *f) { return ON(f, int, fputs(s, h), r == EOF); }
DX_FN(fputs);
DX_EXPORT("_fputs$DARWIN_EXTSN", d_fputs);
static int d_puts(const char *s) { return ON(dx_stdout, int, fputs(s, h) < 0 ? EOF : fputc('\n', h), r == EOF); }
DX_FN(puts);
static char *d_gets(char *s) {
    char *at = s;
    for (int c; (c = d_getc(dx_stdin)) != '\n';) {
        if (c == EOF) {
            if (at == s) return NULL;
            break;
        }
        *at++ = (char)c;
    }
    *at = 0;
    return s;
}
DX_FN(gets);
static ssize_t d_getdelim(char **line, size_t *cap, int delim, d_FILE *f) {
    char *text = NULL;
    size_t size = 0;
    if (!line || !cap) {
        dx_set_errno(EINVAL);
        return -1;
    }
    ssize_t n = ON(f, ssize_t, getdelim(&text, &size, delim, h), r < 0);
    if (n >= 0 && (!*line || *cap < (size_t)n + 1)) {
        char *grown = dx_realloc(*line, size);
        if (grown) *line = grown, *cap = size;
        else n = -1;
    }
    if (n >= 0) memcpy(*line, text, (size_t)n + 1);
    free(text);
    return n;
}
DX_FN(getdelim);
static ssize_t d_getline(char **line, size_t *cap, d_FILE *f) { return d_getdelim(line, cap, '\n', f); }
DX_FN(getline);
static char *d_fgetln(d_FILE *f, size_t *len) {
    ssize_t n = d_getdelim(&f->line, &f->line_size, '\n', f);
    *len = n < 0 ? 0 : (size_t)n;
    return n < 0 ? NULL : f->line;
}
DX_FN(fgetln);

/* ---- state -------------------------------------------------------------------- */

static int d_fflush(d_FILE *f) { return f ? ON(f, int, fflush(h), r == EOF) : DX_RET(fflush(NULL)); }
DX_FN(fflush);
static int d_fseeko(d_FILE *f, int64_t at, int whence) { return ON(f, int, fseeko(h, at, whence), r < 0); }
DX_FN(fseeko);
DX_EXPORT("_fseek", d_fseeko);
static int64_t d_ftello(d_FILE *f) { return ON(f, int64_t, ftello(h), r < 0); }
DX_FN(ftello);
DX_EXPORT("_ftell", d_ftello);
static void d_rewind(d_FILE *f) { (void)ON(f, int, (rewind(h), 0), 0); }
DX_FN(rewind);
static int d_fgetpos(d_FILE *f, int64_t *at) { return (*at = d_ftello(f)) < 0 ? -1 : 0; }
DX_FN(fgetpos);
static int d_fsetpos(d_FILE *f, const int64_t *at) { return d_fseeko(f, *at, SEEK_SET); }
DX_FN(fsetpos);
static int d_feof(d_FILE *f) { return feof(dx_file_host(f)); }
DX_FN(feof);
DX_EXPORT("_feof_unlocked", d_feof);
static int d_ferror(d_FILE *f) { return ferror(dx_file_host(f)); }
DX_FN(ferror);
DX_EXPORT("_ferror_unlocked", d_ferror);
static void d_clearerr(d_FILE *f) {
    clearerr(f->host);
    sync_flags(f);
}
DX_FN(clearerr);
DX_EXPORT("_clearerr_unlocked", d_clearerr);
static int d_fileno(d_FILE *f) { return DX_RET(fileno(f->host)); }
DX_FN(fileno);
DX_EXPORT("_fileno_unlocked", d_fileno);
static int d_setvbuf(d_FILE *f, char *buf, int mode, size_t n) { return ON(f, int, setvbuf(h, buf, mode, n), r); }
DX_FN(setvbuf);
static void d_setbuf(d_FILE *f, char *buf) { setbuf(f->host, buf); }
DX_FN(setbuf);
static void d_setbuffer(d_FILE *f, char *buf, int n) { setbuffer(f->host, buf, (size_t)n); }
DX_FN(setbuffer);
static int d_setlinebuf(d_FILE *f) { setlinebuf(f->host); return 0; }
DX_FN(setlinebuf);
extern void __fpurge(FILE *);
static int d_fpurge(d_FILE *f) { __fpurge(f->host); return 0; }
DX_FN(fpurge);
static void d_flockfile(d_FILE *f) { flockfile(f->host); }
DX_FN(flockfile);
static int d_ftrylockfile(d_FILE *f) { return ftrylockfile(f->host); }
DX_FN(ftrylockfile);
static void d_funlockfile(d_FILE *f) { funlockfile(f->host); }
DX_FN(funlockfile);

/* ---- formats --------------------------------------------------------------------- */

DX_PASS(sprintf); DX_PASS(vsprintf); DX_PASS(snprintf); DX_PASS(vsnprintf);
DX_PASS(dprintf); DX_PASS(vdprintf); DX_PASS(sscanf); DX_PASS(vsscanf);

#define VARIADIC(call, last)      \
    ({                            \
        va_list ap;               \
        va_start(ap, last);       \
        int v_ = (call);          \
        va_end(ap);               \
        v_;                       \
    })
static int d_vfprintf(d_FILE *f, const char *fmt, va_list ap) { return ON(f, int, vfprintf(h, fmt, ap), r < 0); }
DX_FN(vfprintf);
static int d_fprintf(d_FILE *f, const char *fmt, ...) { return VARIADIC(d_vfprintf(f, fmt, ap), fmt); }
DX_FN(fprintf);
static int d_vprintf(const char *fmt, va_list ap) { return d_vfprintf(dx_stdout, fmt, ap); }
DX_FN(vprintf);
static int d_printf(const char *fmt, ...) { return VARIADIC(d_vfprintf(dx_stdout, fmt, ap), fmt); }
DX_FN(printf);
static int d_vfscanf(d_FILE *f, const char *fmt, va_list ap) { return ON(f, int, vfscanf(h, fmt, ap), r == EOF); }
DX_FN(vfscanf);
static int d_fscanf(d_FILE *f, const char *fmt, ...) { return VARIADIC(d_vfscanf(f, fmt, ap), fmt); }
DX_FN(fscanf);
static int d_vscanf(const char *fmt, va_list ap) { return d_vfscanf(dx_stdin, fmt, ap); }
DX_FN(vscanf);
static int d_scanf(const char *fmt, ...) { return VARIADIC(d_vfscanf(dx_stdin, fmt, ap), fmt); }
DX_FN(scanf);
static void d_perror(const char *s) {
    const char *msg = strerror(dx_errno_from_darwin(dx_thread_self()->d_errno));
    if (s && *s) d_fprintf(dx_stderr, "%s: %s\n", s, msg);
    else d_fprintf(dx_stderr, "%s\n", msg);
}
DX_FN(perror);

/* ---- wide characters ---------------------------------------------------------------- */

static wint_t d_fgetwc(d_FILE *f) { return ON(f, wint_t, fgetwc(h), r == WEOF); }
DX_FN(fgetwc);
DX_EXPORT("_getwc", d_fgetwc);
static wint_t d_getwchar(void) { return d_fgetwc(dx_stdin); }
DX_FN(getwchar);
static wint_t d_fputwc(wchar_t c, d_FILE *f) { return ON(f, wint_t, fputwc(c, h), r == WEOF); }
DX_FN(fputwc);
DX_EXPORT("_putwc", d_fputwc);
static wint_t d_putwchar(wchar_t c) { return d_fputwc(c, dx_stdout); }
DX_FN(putwchar);
static wint_t d_ungetwc(wint_t c, d_FILE *f) { return ON(f, wint_t, ungetwc(c, h), r == WEOF); }
DX_FN(ungetwc);
static wchar_t *d_fgetws(wchar_t *s, int n, d_FILE *f) { return ON(f, wchar_t *, fgetws(s, n, h), !r); }
DX_FN(fgetws);
static int d_fputws(const wchar_t *s, d_FILE *f) { return ON(f, int, fputws(s, h), r < 0); }
DX_FN(fputws);
static int d_fwide(d_FILE *f, int mode) { return fwide(f->host, mode); }
DX_FN(fwide);
static int d_vfwprintf(d_FILE *f, const wchar_t *fmt, va_list ap) { return ON(f, int, vfwprintf(h, fmt, ap), r < 0); }
DX_FN(vfwprintf);
static int d_fwprintf(d_FILE *f, const wchar_t *fmt, ...) { return VARIADIC(d_vfwprintf(f, fmt, ap), fmt); }
DX_FN(fwprintf);
static int d_vwprintf(const wchar_t *fmt, va_list ap) { return d_vfwprintf(dx_stdout, fmt, ap); }
DX_FN(vwprintf);
static int d_wprintf(const wchar_t *fmt, ...) { return VARIADIC(d_vfwprintf(dx_stdout, fmt, ap), fmt); }
DX_FN(wprintf);
