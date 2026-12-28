/* POSIX and BSD calls programs built for macOS expect from libSystem: asl,
 * fnmatch, statvfs, file flags, uuid_*, Mach-O section lookup, and small
 * string and sort helpers. Constants and structures that differ from Linux
 * are translated. */
#define _GNU_SOURCE
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <fnmatch.h>
#include <limits.h>
#include <search.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <syslog.h>
#include <unistd.h>

#include "dx.h"
#include "macho.h"

enum { D_ERANGE = 34, D_EINVAL = 22, D_ENOTSUP = 45, D_ENOMEM = 12 };

/* ---- logging ------------------------------------------------------------------ */

/* Apple system log: a message is a list of keys and values. Sending one
 * writes its Message at its Level to the host's syslog. */
struct asl_pair { struct asl_pair *next; char *key, *value; };
struct asl_object { struct asl_pair *pairs; char *ident; };

static struct asl_object *d_asl_open(const char *ident, const char *facility, uint32_t opts) {
    (void)facility; (void)opts;
    struct asl_object *c = calloc(1, sizeof *c);
    if (c && ident) c->ident = strdup(ident);
    return c;
}
DX_FN(asl_open);
static struct asl_object *d_asl_new(uint32_t type) { (void)type; return calloc(1, sizeof(struct asl_object)); }
DX_FN(asl_new);
static void d_asl_free(struct asl_object *m) {
    if (!m) return;
    for (struct asl_pair *p = m->pairs, *next; p; p = next) {
        next = p->next;
        free(p->key);
        free(p->value);
        free(p);
    }
    free(m->ident);
    free(m);
}
DX_FN(asl_free);
DX_EXPORT("_asl_close", d_asl_free);
DX_EXPORT("_asl_release", d_asl_free);
static const char *d_asl_get(struct asl_object *m, const char *key) {
    for (struct asl_pair *p = m ? m->pairs : NULL; p; p = p->next)
        if (!strcasecmp(p->key, key)) return p->value;
    return NULL;
}
DX_FN(asl_get);
static int d_asl_set(struct asl_object *m, const char *key, const char *value) {
    if (!m || !key) return -1;
    struct asl_pair *p = m->pairs;
    while (p && strcasecmp(p->key, key)) p = p->next;
    if (!p) {
        if (!(p = calloc(1, sizeof *p))) return -1;
        p->key = strdup(key);
        p->next = m->pairs;
        m->pairs = p;
    }
    free(p->value);
    p->value = value ? strdup(value) : NULL;
    return 0;
}
DX_FN(asl_set);
static int d_asl_send(struct asl_object *c, struct asl_object *m) {
    const char *level = d_asl_get(m, "Level"), *text = d_asl_get(m, "Message");
    (void)c;
    if (text) syslog(level ? atoi(level) & 7 : LOG_DEBUG, "%s", text);
    return 0;
}
DX_FN(asl_send);
static int d_asl_vlog(struct asl_object *c, struct asl_object *m, int level, const char *fmt, va_list ap) {
    (void)c; (void)m;
    vsyslog(level & 7, fmt, ap);
    return 0;
}
DX_FN(asl_vlog);
static int d_asl_log(struct asl_object *c, struct asl_object *m, int level, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    int r = d_asl_vlog(c, m, level, fmt, ap);
    va_end(ap);
    return r;
}
DX_FN(asl_log);

/* ---- file name matching ----------------------------------------------------------- */

/* Darwin: NOESCAPE 1, PATHNAME 2; Linux has them the other way round. */
static int d_fnmatch(const char *pattern, const char *s, int flags) {
    int h = flags & (4 | 8 | 16);
    if (flags & 1) h |= FNM_NOESCAPE;
    if (flags & 2) h |= FNM_PATHNAME;
    return fnmatch(pattern, s, h);
}
DX_FN(fnmatch);

/* ---- file systems and file flags ------------------------------------------------------ */

struct d_statvfs {
    unsigned long f_bsize, f_frsize;
    uint32_t f_blocks, f_bfree, f_bavail, f_files, f_ffree, f_favail;
    unsigned long f_fsid, f_flag, f_namemax;
};
static uint32_t clamp32(unsigned long n) { return n > UINT32_MAX ? UINT32_MAX : (uint32_t)n; }
/* Counts are 32-bit on Darwin: scale the fragment size up until they fit. */
static void statvfs_from_host(const struct statvfs *h, struct d_statvfs *d) {
    unsigned shift = 0;
    while (((unsigned long)h->f_blocks >> shift) > UINT32_MAX) shift++;
    *d = (struct d_statvfs){
        .f_bsize = h->f_bsize, .f_frsize = h->f_frsize << shift,
        .f_blocks = (uint32_t)(h->f_blocks >> shift), .f_bfree = clamp32(h->f_bfree >> shift),
        .f_bavail = clamp32(h->f_bavail >> shift), .f_files = clamp32(h->f_files), .f_ffree = clamp32(h->f_ffree),
        .f_favail = clamp32(h->f_favail), .f_fsid = h->f_fsid, .f_flag = h->f_flag & 3, .f_namemax = h->f_namemax,
    };
}
static int d_statvfs(const char *path, struct d_statvfs *out) {
    char buf[PATH_MAX];
    struct statvfs h;
    int r = statvfs(dx_path(path, buf, sizeof buf), &h);
    if (!r) statvfs_from_host(&h, out);
    return DX_RET(r);
}
DX_FN(statvfs);
static int d_fstatvfs(int fd, struct d_statvfs *out) {
    struct statvfs h;
    int r = fstatvfs(fd, &h);
    if (!r) statvfs_from_host(&h, out);
    return DX_RET(r);
}
DX_FN(fstatvfs);

/* No BSD file flags here: clearing them succeeds, setting one is ENOTSUP,
 * which callers that restore metadata treat as a file system without them. */
static int set_flags(int exists, unsigned flags) {
    if (exists < 0) return DX_RET(-1);
    if (!flags) return 0;
    dx_set_errno(D_ENOTSUP);
    return -1;
}
static int d_chflags(const char *path, unsigned flags) {
    char buf[PATH_MAX];
    return set_flags(access(dx_path(path, buf, sizeof buf), F_OK), flags);
}
DX_FN(chflags);
static int d_lchflags(const char *path, unsigned flags) {
    char buf[PATH_MAX];
    return set_flags(faccessat(AT_FDCWD, dx_path(path, buf, sizeof buf), F_OK, AT_SYMLINK_NOFOLLOW), flags);
}
DX_FN(lchflags);
static int d_fchflags(int fd, unsigned flags) { return set_flags(fcntl(fd, F_GETFD), flags); }
DX_FN(fchflags);
static int d_lchmod(const char *path, int mode) {
    char buf[PATH_MAX];
    return DX_RET(lchmod(dx_path(path, buf, sizeof buf), (mode_t)mode));
}
DX_FN(lchmod);
/* ---- uuid ---------------------------------------------------------------------------------- */

static void d_uuid_generate_random(uint8_t u[16]) {
    if (getrandom(u, 16, 0) != 16) dx_fatal("uuid_generate: getrandom failed");
    u[6] = (uint8_t)((u[6] & 0x0f) | 0x40);
    u[8] = (uint8_t)((u[8] & 0x3f) | 0x80);
}
DX_FN(uuid_generate_random);
DX_EXPORT("_uuid_generate", d_uuid_generate_random);
DX_EXPORT("_uuid_generate_time", d_uuid_generate_random);
static void unparse(const uint8_t *u, char *out, const char *digits) {
    for (int i = 0; i < 16; i++) {
        if (i == 4 || i == 6 || i == 8 || i == 10) *out++ = '-';
        *out++ = digits[u[i] >> 4];
        *out++ = digits[u[i] & 15];
    }
    *out = 0;
}
static void d_uuid_unparse_lower(const uint8_t *u, char *out) { unparse(u, out, "0123456789abcdef"); }
DX_FN(uuid_unparse_lower);
static void d_uuid_unparse_upper(const uint8_t *u, char *out) { unparse(u, out, "0123456789ABCDEF"); }
DX_FN(uuid_unparse_upper);
DX_EXPORT("_uuid_unparse", d_uuid_unparse_upper);
static int d_uuid_parse(const char *s, uint8_t *u) {
    uint8_t out[16] = {0};
    size_t digits = 0;
    if (strlen(s) != 36) return -1;
    for (int i = 0; i < 36; i++) {
        if (i == 8 || i == 13 || i == 18 || i == 23) {
            if (s[i] != '-') return -1;
            continue;
        }
        if (!isxdigit((unsigned char)s[i])) return -1;
        int c = s[i] | 32;
        out[digits / 2] = (uint8_t)(out[digits / 2] << 4 | (c >= 'a' ? c - 'a' + 10 : c - '0'));
        digits++;
    }
    memcpy(u, out, 16);
    return 0;
}
DX_FN(uuid_parse);
static void d_uuid_copy(uint8_t *dst, const uint8_t *src) { memcpy(dst, src, 16); }
DX_FN(uuid_copy);
static void d_uuid_clear(uint8_t *u) { memset(u, 0, 16); }
DX_FN(uuid_clear);
static int d_uuid_is_null(const uint8_t *u) {
    static const uint8_t zero[16];
    return !memcmp(u, zero, 16);
}
DX_FN(uuid_is_null);
static int d_uuid_compare(const uint8_t *a, const uint8_t *b) { return memcmp(a, b, 16); }
DX_FN(uuid_compare);

/* ---- Mach-O sections of a loaded image -------------------------------------------------------- */

typedef const struct mach_header_64 *image_header;
#define EACH_SEGMENT(mh, seg)                                                                     \
    const struct load_command *lc = (const void *)((mh) + 1);                                     \
    for (uint32_t i_ = 0; i_ < (mh)->ncmds; i_++, lc = (const void *)((const char *)lc + lc->cmdsize)) \
        for (const struct segment_command_64 *seg = (const void *)lc; seg && lc->cmd == LC_SEGMENT_64; seg = NULL)

static intptr_t header_slide(image_header mh) {
    EACH_SEGMENT(mh, seg)
        if (!strncmp(seg->segname, "__TEXT", 16)) return (intptr_t)mh - (intptr_t)seg->vmaddr;
    return 0;
}
static const struct section_64 *d_getsectbynamefromheader_64(image_header mh, const char *segname, const char *sectname) {
    EACH_SEGMENT(mh, seg) {
        const struct section_64 *sect = (const void *)(seg + 1);
        for (uint32_t j = 0; j < seg->nsects; j++)
            if (!strncmp(sect[j].segname, segname, 16) && !strncmp(sect[j].sectname, sectname, 16)) return &sect[j];
    }
    return NULL;
}
DX_FN(getsectbynamefromheader_64);
static void *d_getsectiondata(image_header mh, const char *segname, const char *sectname, unsigned long *size) {
    const struct section_64 *s = d_getsectbynamefromheader_64(mh, segname, sectname);
    if (size) *size = s ? s->size : 0;
    return s ? (void *)(s->addr + header_slide(mh)) : NULL;
}
DX_FN(getsectiondata);
/* Like getsectdata, the unslid address. */
static char *d_getsectdatafromheader_64(image_header mh, const char *segname, const char *sectname, uint64_t *size) {
    const struct section_64 *s = d_getsectbynamefromheader_64(mh, segname, sectname);
    if (size) *size = s ? s->size : 0;
    return s ? (char *)s->addr : NULL;
}
DX_FN(getsectdatafromheader_64);
static void *d_getsegmentdata(image_header mh, const char *segname, unsigned long *size) {
    if (size) *size = 0;
    EACH_SEGMENT(mh, seg) {
        if (strncmp(seg->segname, segname, 16)) continue;
        if (size) *size = seg->vmsize;
        return (void *)(seg->vmaddr + header_slide(mh));
    }
    return NULL;
}
DX_FN(getsegmentdata);
/* These two look in the main executable, and give the unslid address. */
static const struct section_64 *d_getsectbyname(const char *segname, const char *sectname) {
    return dx_image_count() ? d_getsectbynamefromheader_64(dx_image_header(0), segname, sectname) : NULL;
}
DX_FN(getsectbyname);
static char *d_getsectdata(const char *segname, const char *sectname, unsigned long *size) {
    const struct section_64 *s = d_getsectbyname(segname, sectname);
    if (size) *size = s ? s->size : 0;
    return s ? (char *)s->addr : NULL;
}
DX_FN(getsectdata);

/* ---- strings, sorting, searching --------------------------------------------------------------------- */

static long long d_strtonum(const char *s, long long min, long long max, const char **why) {
    const char *reason = NULL;
    char *end;
    errno = 0;
    long long n = strtoll(s, &end, 10);
    if (min > max || end == s || *end) reason = "invalid";
    else if (n < min || (errno == ERANGE && n < 0)) reason = "too small";
    else if (n > max || errno == ERANGE) reason = "too large";
    if (why) *why = reason;
    if (reason) dx_set_errno(*reason == 'i' ? D_EINVAL : D_ERANGE);
    return reason ? 0 : n;
}
DX_FN(strtonum);
static int d_timingsafe_bcmp(const void *a, const void *b, size_t n) {
    const volatile uint8_t *x = a, *y = b;
    uint8_t diff = 0;
    while (n--) diff |= *x++ ^ *y++;
    return diff != 0;
}
DX_FN(timingsafe_bcmp);
static int d_fls(int x) { return x ? 32 - __builtin_clz((unsigned)x) : 0; }
DX_FN(fls);
static int d_flsl(long x) { return x ? 64 - __builtin_clzl((unsigned long)x) : 0; }
DX_FN(flsl);
DX_EXPORT("_flsll", d_flsl);
DX_PASS(ffsl); DX_PASS(ffsll);

typedef int (*compare_fn)(const void *, const void *);
/* Stable, which qsort does not promise. */
static int d_mergesort(void *base, size_t count, size_t width, compare_fn cmp) {
    if (!width) { dx_set_errno(D_EINVAL); return -1; }
    char *from = base, *spare = malloc(count * width + 1), *to = spare;
    if (!spare) { dx_set_errno(D_ENOMEM); return -1; }
    for (size_t run = 1; run < count; run *= 2) {
        for (size_t lo = 0; lo < count; lo += run * 2) {
            size_t mid = lo + run < count ? lo + run : count, hi = lo + run * 2 < count ? lo + run * 2 : count;
            for (size_t i = lo, j = mid, k = lo; k < hi; k++) {
                size_t pick = i < mid && (j == hi || cmp(from + i * width, from + j * width) <= 0) ? i++ : j++;
                memcpy(to + k * width, from + pick * width, width);
            }
        }
        char *swap = from;
        from = to;
        to = swap;
    }
    if (from != base) memcpy(base, from, count * width);
    free(spare);
    return 0;
}
DX_FN(mergesort);
DX_EXPORT("_heapsort", d_mergesort);
DX_PASS(lfind); DX_PASS(lsearch); DX_PASS(insque); DX_PASS(remque);
DX_PASS(hcreate); DX_PASS(hdestroy); DX_PASS(hsearch);
DX_PASS(getsubopt); DX_PASS(swab); DX_PASS(a64l); DX_PASS(l64a); DX_PASS(ecvt); DX_PASS(fcvt); DX_PASS(gcvt);

extern char *tempnam(const char *, const char *);
DX_PASS(tmpnam); DX_PASS(tempnam);

/* ---- process odds and ends --------------------------------------------------------------------------------- */

DX_PASS(ualarm);
static char *d_ctermid_r(char *buf) { return buf ? strcpy(buf, "/dev/tty") : NULL; }
DX_FN(ctermid_r);

/* ---- memory, errors, threads ---------------------------------------------------- */

static int d_memset_s(void *s, size_t smax, int c, size_t n) {
    if (!s) return 22;                                    /* EINVAL */
    int err = 0;
    if (n > smax) { n = smax; err = 84; }                 /* EOVERFLOW */
    volatile unsigned char *p = s;
    while (n--) *p++ = (unsigned char)c;
    return err;
}
DX_FN(memset_s);
