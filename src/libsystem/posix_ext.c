/* POSIX calls whose types or constants differ from the host's: named
 * semaphores, nftw, the _l number parsers, copyfile, sys_errlist, syslog,
 * and small libc helpers (strnstr, mktemp, the string-keyed hash table). */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <ftw.h>
#include <langinfo.h>
#include <limits.h>
#include <locale.h>
#include <math.h>
#include <pthread.h>
#include <semaphore.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <syslog.h>
#include <unistd.h>
#include <wchar.h>

#include "darwin_abi.h"
#include "dx.h"

/* ---- fork handlers and lock attributes --------------------------------------- */

static int d_pthread_atfork(void (*prepare)(void), void (*parent)(void), void (*child)(void)) {
    return dx_errno_to_darwin(pthread_atfork(prepare, parent, child));
}
DX_FN(pthread_atfork);

/* pthread_rwlockattr_t: a signature and the sharing mode (1 shared, 2 private). */
struct d_rwlockattr { long sig; int pshared; };
static int d_pthread_rwlockattr_init(struct d_rwlockattr *a) { a->sig = 0x2D5A5257; a->pshared = 2; return 0; }
DX_FN(pthread_rwlockattr_init);
static int d_pthread_rwlockattr_destroy(struct d_rwlockattr *a) { a->sig = 0; return 0; }
DX_FN(pthread_rwlockattr_destroy);
static int d_pthread_rwlockattr_getpshared(const struct d_rwlockattr *a, int *shared) { *shared = a->pshared; return 0; }
DX_FN(pthread_rwlockattr_getpshared);
static int d_pthread_rwlockattr_setpshared(struct d_rwlockattr *a, int shared) {
    if (shared != 1 && shared != 2) return 22; /* EINVAL */
    a->pshared = shared;
    return 0;
}
DX_FN(pthread_rwlockattr_setpshared);

/* ---- named semaphores --------------------------------------------------------- */

#define D_SEM_FAILED ((sem_t *)-1)
static sem_t *d_sem_open(const char *name, int oflag, ...) {
    mode_t mode = 0;
    unsigned value = 0;
    if (oflag & D_O_CREAT) {
        va_list ap;
        va_start(ap, oflag);
        mode = (mode_t)va_arg(ap, int);
        value = va_arg(ap, unsigned);
        va_end(ap);
    }
    int h = (oflag & D_O_CREAT ? O_CREAT : 0) | (oflag & D_O_EXCL ? O_EXCL : 0);
    sem_t *s = sem_open(name, h, mode, value);
    if (s != SEM_FAILED) return s;
    dx_set_errno(dx_errno_to_darwin(errno));
    return D_SEM_FAILED;
}
DX_FN(sem_open);
static int d_sem_close(sem_t *s) { return DX_RET(sem_close(s)); }
DX_FN(sem_close);
static int d_sem_unlink(const char *name) { return DX_RET(sem_unlink(name)); }
DX_FN(sem_unlink);
static int d_sem_post(sem_t *s) { return DX_RET(sem_post(s)); }
DX_FN(sem_post);
static int d_sem_wait(sem_t *s) { return DX_RET(sem_wait(s)); }
DX_FN(sem_wait);
static int d_sem_trywait(sem_t *s) { return DX_RET(sem_trywait(s)); }
DX_FN(sem_trywait);
/* Darwin has unnamed semaphores only as failing calls, and programs test for that. */
static int sem_unsupported(void) { dx_set_errno(78); return -1; } /* ENOSYS */
DX_EXPORT("_sem_init", sem_unsupported);
DX_EXPORT("_sem_destroy", sem_unsupported);
DX_EXPORT("_sem_getvalue", sem_unsupported);

/* ---- syslog -------------------------------------------------------------------- */

DX_PASS(openlog); DX_PASS(closelog); DX_PASS(setlogmask);
DX_PASS(syslog); DX_PASS(vsyslog);
DX_EXPORT("_syslog$DARWIN_EXTSN", syslog);
DX_EXPORT("_vsyslog$DARWIN_EXTSN", vsyslog);

/* ---- error tables ----------------------------------------------------------------- */

enum { D_NERR = 107 };
static const char *d_sys_errlist[D_NERR];
static const int d_sys_nerr = D_NERR;
DX_EXPORT("_sys_errlist", d_sys_errlist);
DX_EXPORT("_sys_nerr", &d_sys_nerr);
__attribute__((constructor)) static void errlist_init(void) {
    for (int e = 0; e < D_NERR; e++) d_sys_errlist[e] = strdup(strerror(dx_errno_from_darwin(e)));
}

/* ---- numbers in a locale -------------------------------------------------------------- */

/* NULL is the C locale. LC_GLOBAL_LOCALE stays what it is: uselocale takes
 * it, but glibc's own _l functions do not, so those are not used here. */
static locale_t locale_or_c(locale_t l) {
    static locale_t c;
    if (l) return l;
    if (!__atomic_load_n(&c, __ATOMIC_ACQUIRE)) {
        locale_t made = newlocale(LC_ALL_MASK, "C", (locale_t)0), none = 0;
        if (!__atomic_compare_exchange_n(&c, &none, made, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) freelocale(made);
    }
    return c;
}
/* Run a call under the locale given. */
#define IN_LOCALE(l, type, expr)                         \
    do {                                                 \
        locale_t old_ = uselocale(locale_or_c(l));  \
        type r_ = (expr);                                \
        uselocale(old_);                                 \
        return r_;                                       \
    } while (0)
#define KEEP_ERRNO(type, expr)                                       \
    do {                                                             \
        errno = 0;                                                   \
        type r_ = (expr);                                            \
        if (errno) dx_set_errno(dx_errno_to_darwin(errno));          \
        return r_;                                                   \
    } while (0)
#define STRTO_L(name, type)                                                       \
    static type d_##name##_l(const char *s, char **end, int base, locale_t l) {   \
        (void)l;                                                                  \
        KEEP_ERRNO(type, name(s, end, base));                                     \
    }                                                                             \
    DX_FN(name##_l)
STRTO_L(strtol, long);
STRTO_L(strtoul, unsigned long);
STRTO_L(strtoll, long long);
STRTO_L(strtoull, unsigned long long);
static double strtod_in(const char *s, char **end, locale_t l) { IN_LOCALE(l, double, strtod(s, end)); }
static float strtof_in(const char *s, char **end, locale_t l) { IN_LOCALE(l, float, strtof(s, end)); }
static long double strtold_in(const char *s, char **end, locale_t l) { IN_LOCALE(l, long double, strtold(s, end)); }
static double d_strtod_l(const char *s, char **end, locale_t l) {
    KEEP_ERRNO(double, strtod_in(s, end, l));
}
DX_FN(strtod_l);
static float d_strtof_l(const char *s, char **end, locale_t l) {
    KEEP_ERRNO(float, strtof_in(s, end, l));
}
DX_FN(strtof_l);
static long double d_strtold_l(const char *s, char **end, locale_t l) {
    KEEP_ERRNO(long double, strtold_in(s, end, l));
}
DX_FN(strtold_l);
static size_t d_strftime_l(char *s, size_t n, const char *f, const struct tm *t, locale_t l) {
    IN_LOCALE(l, size_t, strftime(s, n, f, t));
}
DX_FN(strftime_l);
static int d_vsnprintf_l(char *s, size_t n, locale_t l, const char *f, va_list ap) {
    IN_LOCALE(l, int, vsnprintf(s, n, f, ap));
}
DX_FN(vsnprintf_l);
static int d_snprintf_l(char *s, size_t n, locale_t l, const char *f, ...) {
    va_list ap;
    va_start(ap, f);
    int r = d_vsnprintf_l(s, n, l, f, ap);
    va_end(ap);
    return r;
}
DX_FN(snprintf_l);
static int d_sprintf_l(char *s, locale_t l, const char *f, ...) {
    va_list ap;
    va_start(ap, f);
    int r = d_vsnprintf_l(s, INT_MAX, l, f, ap);
    va_end(ap);
    return r;
}
DX_FN(sprintf_l);
static int d_vasprintf_l(char **s, locale_t l, const char *f, va_list ap) { IN_LOCALE(l, int, vasprintf(s, f, ap)); }
DX_FN(vasprintf_l);
static int d_asprintf_l(char **s, locale_t l, const char *f, ...) {
    va_list ap;
    va_start(ap, f);
    int r = d_vasprintf_l(s, l, f, ap);
    va_end(ap);
    return r;
}
DX_FN(asprintf_l);
static int d_sscanf_l(const char *s, locale_t l, const char *f, ...) {
    locale_t old = uselocale(locale_or_c(l));
    va_list ap;
    va_start(ap, f);
    int r = vsscanf(s, f, ap);
    va_end(ap);
    uselocale(old);
    return r;
}
DX_FN(sscanf_l);
static struct lconv *d_localeconv_l(locale_t l) { IN_LOCALE(l, struct lconv *, localeconv()); }
DX_FN(localeconv_l);
static size_t d_mbrtowc_l(wchar_t *w, const char *s, size_t n, mbstate_t *st, locale_t l) {
    IN_LOCALE(l, size_t, mbrtowc(w, s, n, st));
}
DX_FN(mbrtowc_l);
static size_t d_wcrtomb_l(char *s, wchar_t w, mbstate_t *st, locale_t l) { IN_LOCALE(l, size_t, wcrtomb(s, w, st)); }
DX_FN(wcrtomb_l);
static size_t d_mbsrtowcs_l(wchar_t *w, const char **s, size_t n, mbstate_t *st, locale_t l) {
    IN_LOCALE(l, size_t, mbsrtowcs(w, s, n, st));
}
DX_FN(mbsrtowcs_l);
static size_t d_wcsrtombs_l(char *s, const wchar_t **w, size_t n, mbstate_t *st, locale_t l) {
    IN_LOCALE(l, size_t, wcsrtombs(s, w, n, st));
}
DX_FN(wcsrtombs_l);

/* MB_CUR_MAX: Darwin reads a variable for the global locale and calls for others. */
int dx_mb_cur_max = 1; /* kept current by setlocale */
DX_EXPORT("___mb_cur_max", &dx_mb_cur_max);
static int d____mb_cur_max(void) { return (int)MB_CUR_MAX; }
DX_FN(___mb_cur_max);
static int d____mb_cur_max_l(locale_t l) { IN_LOCALE(l, int, (int)MB_CUR_MAX); }
DX_FN(___mb_cur_max_l);

/* The name of the locale used for the lowest category in the mask. */
static const char *d_querylocale(int mask, locale_t l) {
    static const int item[] = {LC_COLLATE, LC_CTYPE, LC_MESSAGES, LC_MONETARY, LC_NUMERIC, LC_TIME};
    if (!(mask & 63)) { dx_set_errno(22); return NULL; }
    int category = item[__builtin_ctz((unsigned)mask & 63)];
    if (l == LC_GLOBAL_LOCALE) return setlocale(category, NULL);
    return nl_langinfo_l(_NL_LOCALE_NAME(category), locale_or_c(l));
}
DX_FN(querylocale);

DX_PASS(swprintf); DX_PASS(vswprintf);

/* ---- strings and names ------------------------------------------------------------------- */

static char *d_strnstr(const char *s, const char *find, size_t n) {
    size_t f = strlen(find);
    return memmem(s, strnlen(s, n), find, f);
}
DX_FN(strnstr);

static char *d_mktemp(char *path) {
    static const char set[] = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
    size_t end = strlen(path), start = end;
    while (start && path[start - 1] == 'X') start--;
    for (int tries = 0; tries < 1000; tries++) {
        unsigned char random[256];
        size_t n = end - start < sizeof random ? end - start : sizeof random;
        if (n && getentropy(random, n) < 0) break;
        for (size_t i = 0; i < n; i++) path[end - 1 - i] = set[random[i] % (sizeof set - 1)];
        struct stat st;
        char buf[PATH_MAX];
        if (lstat(dx_path(path, buf, sizeof buf), &st) < 0) {
            if (errno == ENOENT) return path;
            break;
        }
        if (start == end) { errno = EEXIST; break; }
    }
    dx_set_errno(dx_errno_to_darwin(errno));
    return NULL;
}
DX_FN(mktemp);

/* <strhash.h>: a chained table with string keys. */
struct hash_node { struct hash_node *next; char *key; void *data; };
struct hash_table { int size; struct hash_node **buckets; };
static struct hash_table *d_hash_create(int size) {
    struct hash_table *t = size > 0 ? calloc(1, sizeof *t) : NULL;
    if (!t) return NULL;
    t->size = size;
    t->buckets = calloc((size_t)size, sizeof *t->buckets);
    if (!t->buckets) { free(t); return NULL; }
    return t;
}
DX_FN(hash_create);
/* Finds `key`; with `replace`, also gives the old data to it and stores the
 * new. A key that is not there is added when there is data for it. */
static void *d_hash_search(struct hash_table *t, const char *key, void *datum, void (*replace)(void *)) {
    unsigned h = 0;
    for (const char *p = key; *p; p++) h = h * 33 + (unsigned char)*p;
    struct hash_node **b = &t->buckets[h % (unsigned)t->size];
    for (struct hash_node *n = *b; n; n = n->next) {
        if (strcmp(n->key, key)) continue;
        if (replace) { replace(n->data); n->data = datum; }
        return n->data;
    }
    if (!datum) return NULL;
    struct hash_node *n = malloc(sizeof *n);
    if (!n || !(n->key = strdup(key))) { free(n); return NULL; }
    n->data = datum;
    n->next = *b;
    *b = n;
    return datum;
}
DX_FN(hash_search);
static void d_hash_traverse(struct hash_table *t, int (*each)(const char *, void *, void *), void *arg) {
    for (int i = 0; i < t->size; i++)
        for (struct hash_node *n = t->buckets[i], *next; n; n = next) {
            next = n->next;
            if (!each(n->key, n->data, arg)) return;
        }
}
DX_FN(hash_traverse);
static void d_hash_purge(struct hash_table *t, void (*release)(void *)) {
    for (int i = 0; i < t->size; i++) {
        for (struct hash_node *n = t->buckets[i], *next; n; n = next) {
            next = n->next;
            if (release) release(n->data);
            free(n->key);
            free(n);
        }
        t->buckets[i] = NULL;
    }
}
DX_FN(hash_purge);

/* ---- 128-bit division, FD_SET, daemon ------------------------------------------------------- */

extern unsigned __int128 __udivti3(unsigned __int128, unsigned __int128);
extern unsigned __int128 __umodti3(unsigned __int128, unsigned __int128);
extern __int128 __divti3(__int128, __int128);
extern __int128 __modti3(__int128, __int128);
DX_PASS(__udivti3); DX_PASS(__umodti3); DX_PASS(__divti3); DX_PASS(__modti3);

static int d___darwin_check_fd_set_overflow(int fd, const void *set, int unlimited) {
    (void)set;
    return fd >= 0 && (unlimited || fd < 1024);
}
DX_FN(__darwin_check_fd_set_overflow);
static int d_daemon_1050(int nochdir, int noclose) { return DX_RET(daemon(nochdir, noclose)); }
DX_EXPORT("_daemon$1050", d_daemon_1050);
DX_EXPORT("_daemon$1050$NOCANCEL", d_daemon_1050);
DX_PASS(frexpl); DX_PASS(ldexpl); DX_PASS(scalbnl); DX_PASS(modfl);

/* ---- nftw ------------------------------------------------------------------------------------- */

struct d_ftw { int base, level; };
typedef int (*d_nftw_fn)(const char *, const struct d_stat *, int, struct d_ftw *);
static __thread d_nftw_fn nftw_fn;

static int nftw_step(const char *path, const struct stat *st, int kind, struct FTW *f) {
    (void)st;
    /* The host has NS 3, SL 4, DP 5 where Darwin has DP 3, NS 4, SL 5. */
    static const int kinds[] = {0, 1, 2, 4, 5, 3, 6};
    static int (*lstat_d)(const char *, struct d_stat *), (*stat_d)(const char *, struct d_stat *);
    if (!lstat_d) {
        stat_d = dx_registry_lookup("_stat$INODE64");
        lstat_d = dx_registry_lookup("_lstat$INODE64");
    }
    struct d_stat d = {0};
    if (kind != FTW_NS) (kind == FTW_SL || kind == FTW_SLN ? lstat_d : stat_d)(path, &d);
    struct d_ftw df = {f->base, f->level};
    return nftw_fn(path, &d, kinds[kind], &df);
}
static int d_nftw(const char *path, d_nftw_fn fn, int depth, int flags) {
    int h = (flags & 1 ? FTW_PHYS : 0) | (flags & 2 ? FTW_MOUNT : 0) | (flags & 4 ? FTW_DEPTH : 0) |
            (flags & 8 ? FTW_CHDIR : 0);
    char buf[PATH_MAX];
    d_nftw_fn outer = nftw_fn;
    nftw_fn = fn;
    int r = nftw(dx_path(path, buf, sizeof buf), nftw_step, depth, h);
    int e = errno;
    nftw_fn = outer;
    errno = e;
    return DX_RET(r);
}
DX_FN(nftw);
DX_EXPORT("_nftw$INODE64", d_nftw);

/* ---- copyfile ---------------------------------------------------------------------------------- */

enum {
    COPYFILE_STAT = 2, COPYFILE_DATA = 8, COPYFILE_EXCL = 1 << 17, COPYFILE_NOFOLLOW_SRC = 1 << 18,
    COPYFILE_NOFOLLOW_DST = 1 << 19, COPYFILE_MOVE = 1 << 20, COPYFILE_UNLINK = 1 << 21,
    COPYFILE_RECURSIVE = 1 << 15,
};
/* COPYFILE_STATE_: SRC_FD 1, SRC_FILENAME 2, DST_FD 3, DST_FILENAME 4, STATUS_CB 6, STATUS_CTX 7, COPIED 8 */
struct copyfile_state { int src, dst; void *slot[16]; int64_t copied; };
static struct copyfile_state *d_copyfile_state_alloc(void) {
    struct copyfile_state *s = calloc(1, sizeof *s);
    if (s) s->src = s->dst = -2;
    return s;
}
DX_FN(copyfile_state_alloc);
static int d_copyfile_state_free(struct copyfile_state *s) { free(s); return 0; }
DX_FN(copyfile_state_free);
static int d_copyfile_state_get(struct copyfile_state *s, uint32_t what, void *out) {
    switch (what) {
    case 1: *(int *)out = s->src; return 0;
    case 3: *(int *)out = s->dst; return 0;
    case 6: case 7: *(void **)out = s->slot[what]; return 0;
    case 8: *(int64_t *)out = s->copied; return 0;
    }
    dx_set_errno(22);
    return -1;
}
DX_FN(copyfile_state_get);
static int d_copyfile_state_set(struct copyfile_state *s, uint32_t what, const void *in) {
    switch (what) {
    case 1: s->src = *(const int *)in; return 0;
    case 3: s->dst = *(const int *)in; return 0;
    case 6: case 7: s->slot[what] = (void *)in; return 0;
    }
    dx_set_errno(22);
    return -1;
}
DX_FN(copyfile_state_set);

static bool same_file(const struct stat *a, const struct stat *b) {
    return a->st_dev == b->st_dev && a->st_ino == b->st_ino;
}
static int copy_fd(int in, int out, struct copyfile_state *state, uint32_t flags) {
    struct stat st, to;
    if (fstat(in, &st) < 0 || fstat(out, &to) < 0) return -1;
    if (same_file(&st, &to)) { errno = EINVAL; return -1; } /* truncating it would lose the data */
    if (flags & COPYFILE_DATA) {
        if (ftruncate(out, 0) < 0 && errno != EINVAL) return -1;
        char buf[1 << 16];
        for (ssize_t n; (n = read(in, buf, sizeof buf)) != 0;) {
            if (n < 0) { if (errno == EINTR) continue; return -1; }
            for (ssize_t at = 0, w; at < n; at += w)
                if ((w = write(out, buf + at, (size_t)(n - at))) < 0) { if (errno != EINTR) return -1; w = 0; }
            if (state) state->copied += n;
        }
    }
    if (flags & COPYFILE_STAT) {
        struct timespec t[2] = {st.st_atim, st.st_mtim};
        if (fchmod(out, st.st_mode & 07777) < 0) return -1;
        futimens(out, t);
    }
    return 0;
}
static int d_fcopyfile(int in, int out, struct copyfile_state *state, uint32_t flags) {
    return DX_RET(copy_fd(in, out, state, flags));
}
DX_FN(fcopyfile);

static int copy_path(const char *from, const char *to, struct copyfile_state *state, uint32_t flags) {
    struct stat st, existing;
    if ((flags & COPYFILE_NOFOLLOW_SRC ? lstat : stat)(from, &st) < 0) return -1;
    if ((flags & COPYFILE_NOFOLLOW_DST ? lstat : stat)(to, &existing) == 0 && same_file(&st, &existing)) {
        errno = EINVAL;
        return -1;
    }
    if (flags & COPYFILE_UNLINK && unlink(to) < 0 && errno != ENOENT) return -1;
    if (S_ISLNK(st.st_mode)) {
        char target[PATH_MAX];
        ssize_t n = readlink(from, target, sizeof target - 1);
        if (n < 0) return -1;
        target[n] = 0;
        return symlink(target, to);
    }
    if (S_ISDIR(st.st_mode)) {
        if (flags & COPYFILE_RECURSIVE) { errno = ENOTSUP; return -1; }
        return mkdir(to, st.st_mode & 0777) < 0 && errno != EEXIST ? -1 : 0;
    }
    int in = open(from, O_RDONLY | O_CLOEXEC);
    if (in < 0) return -1;
    int out = open(to, O_WRONLY | O_CREAT | O_CLOEXEC | (flags & COPYFILE_EXCL ? O_EXCL : 0) |
                   (flags & COPYFILE_NOFOLLOW_DST ? O_NOFOLLOW : 0), st.st_mode & 0777);
    int r = out < 0 ? -1 : copy_fd(in, out, state, flags), e = errno;
    close(in);
    if (out >= 0 && close(out) < 0 && !r) { r = -1; e = errno; }
    if (!r && (flags & COPYFILE_MOVE)) { r = unlink(from); e = errno; }
    errno = e;
    return r;
}
static int d_copyfile(const char *from, const char *to, struct copyfile_state *state, uint32_t flags) {
    char a[PATH_MAX], b[PATH_MAX];
    if (!from || !to) { dx_set_errno(22); return -1; }
    return DX_RET(copy_path(dx_path(from, a, sizeof a), dx_path(to, b, sizeof b), state, flags));
}
DX_FN(copyfile);
