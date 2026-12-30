/* libSystem basics: program variables, exit, strings, environment. */
#define _GNU_SOURCE
#include <ctype.h>
#include <errno.h>
#include <getopt.h>
#include <inttypes.h>
#include <limits.h>
#include <math.h>
#include <search.h>
#include <signal.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <wctype.h>

#include "dx.h"
#include "dx_objc.h"

/* ---- program variables ------------------------------------------------ */

int d_NXArgc;
char **d_NXArgv;
const char *d___progname = "";
static unsigned long d_stack_chk_guard;

DX_EXPORT("_NXArgc", &d_NXArgc);
DX_EXPORT("_NXArgv", &d_NXArgv);
DX_EXPORT("___progname", &d___progname);
DX_EXPORT("_environ", &environ);
DX_EXPORT("___stack_chk_guard", &d_stack_chk_guard);
extern void __stack_chk_fail(void);
extern int __cxa_atexit(void (*)(void *), void *, void *);
DX_PASS(__stack_chk_fail);

void dx_libsystem_init(int argc, char **argv, char **envp) {
    (void)envp;
    d_NXArgc = argc;
    d_NXArgv = argv;
    const char *slash = argc ? strrchr(argv[0], '/') : NULL;
    d___progname = argc ? (slash ? slash + 1 : argv[0]) : "";
    if (getrandom(&d_stack_chk_guard, sizeof d_stack_chk_guard, 0) != sizeof d_stack_chk_guard)
        d_stack_chk_guard = 0x2f5c9d1b00a3e7ULL;
    d_stack_chk_guard &= ~0xffUL; /* keep a terminating zero byte */
}

static char ***d__NSGetEnviron(void) { return &environ; }
DX_FN(_NSGetEnviron);
static int *d__NSGetArgc(void) { return &d_NXArgc; }
DX_FN(_NSGetArgc);
static char ***d__NSGetArgv(void) { return &d_NXArgv; }
DX_FN(_NSGetArgv);
static const void *d__NSGetMachExecuteHeader(void) { return dx_image_header(0); }
DX_FN(_NSGetMachExecuteHeader);
static const char **d__NSGetProgname(void) { return &d___progname; }
DX_FN(_NSGetProgname);
static const char *d_getprogname(void) { return d___progname; }
DX_FN(getprogname);
static void d_setprogname(const char *n) {
    const char *s = strrchr(n, '/');
    d___progname = s ? s + 1 : n;
}
DX_FN(setprogname);
static int d__NSGetExecutablePath(char *buf, uint32_t *size) {
    const char *p = dx_main_path();
    size_t need = strlen(p) + 1;
    if (*size < need) {
        *size = need;
        return -1;
    }
    memcpy(buf, p, need);
    return 0;
}
DX_FN(_NSGetExecutablePath);

/* ---- process exit ------------------------------------------------------ */

/* exit, _exit and abort are in crash.c, which can say who called them. */
DX_PASS(atexit);
DX_PASS(__cxa_atexit);

static void run_exit_block(void *arg) {
    struct dx_block *block = arg;
    ((void (*)(void *))block->invoke)(block);
    dx_block_release(block);
}

static int d_atexit_b(const struct dx_block *block) {
    if (!block) {
        dx_set_errno(dx_errno_to_darwin(EINVAL));
        return -1;
    }
    void *copy = dx_block_copy(block);
    if (!copy) {
        dx_set_errno(dx_errno_to_darwin(ENOMEM));
        return -1;
    }
    int saved = errno;
    errno = 0;
    int status = __cxa_atexit(run_exit_block, copy, NULL);
    if (status) {
        dx_set_errno(dx_errno_to_darwin(errno ? errno : ENOMEM));
        dx_block_release(copy);
    }
    errno = saved;
    return status;
}
DX_FN(atexit_b);
static void d___assert_rtn(const char *func, const char *file, int line, const char *expr) {
    dx_fatal("Assertion failed: (%s), function %s, file %s, line %d.", expr, func ? func : "?", file, line);
}
DX_FN(__assert_rtn);
static void d_abort_report_np(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
    ((void (*)(void))dx_registry_lookup("_abort"))();
}
DX_FN(abort_report_np);

/* ---- memory (frees and zones: malloc_zones.c) ----------------------------- */

static char *d_strdup(const char *s) { return dx_given(strdup(s)); }
DX_FN(strdup);
static char *d_strndup(const char *s, size_t n) { return dx_given(strndup(s, n)); }
DX_FN(strndup);
static size_t d_malloc_good_size(size_t n) { return (n + 15) & ~(size_t)15; }
DX_FN(malloc_good_size);
/* ---- strings ----------------------------------------------------------- */

DX_PASS(memcpy); DX_PASS(memmove); DX_PASS(memset); DX_PASS(memcmp); DX_PASS(memchr);
DX_PASS(memrchr); DX_PASS(memmem); DX_PASS(memccpy);
DX_PASS(strlen); DX_PASS(strnlen); DX_PASS(strcmp); DX_PASS(strncmp); DX_PASS(strcpy);
DX_PASS(strncpy); DX_PASS(strcat); DX_PASS(strncat); DX_PASS(strchr); DX_PASS(strrchr);
DX_PASS(strstr);  DX_PASS(strcasecmp); DX_PASS(strncasecmp);
DX_PASS(strcasestr); DX_PASS(strspn); DX_PASS(strcspn); DX_PASS(strpbrk); DX_PASS(strtok);
DX_PASS(strtok_r); DX_PASS(strsep); DX_PASS(strlcpy); DX_PASS(strlcat); DX_PASS(stpcpy);
DX_PASS(stpncpy); DX_PASS(strcoll); DX_PASS(strxfrm);
DX_PASS(atoi); DX_PASS(atol); DX_PASS(atoll); DX_PASS(atof);
DX_PASS(bzero); DX_PASS(bcopy); DX_PASS(bcmp); DX_PASS(ffs); DX_PASS(index); DX_PASS(rindex);
DX_PASS(qsort); DX_PASS(bsearch); DX_PASS(abs); DX_PASS(labs); DX_PASS(llabs); DX_PASS(imaxabs);
/* Darwin and glibc return these two-field structs with the same x86-64 ABI. */
DX_PASS(div); DX_PASS(ldiv); DX_PASS(lldiv); DX_PASS(imaxdiv);
/* POSIX search-tree nodes are opaque; key-pointer layout and VISIT tags match. */
DX_PASS(tsearch); DX_PASS(tfind); DX_PASS(tdelete); DX_PASS(twalk);
/* Darwin's qsort_r takes the context first, both in the call and the callback. */
struct qsort_ctx {
    void *thunk;
    int (*cmp)(void *, const void *, const void *);
};
static int qsort_adapter(const void *a, const void *b, void *arg) {
    struct qsort_ctx *q = arg;
    return q->cmp(q->thunk, a, b);
}
static void d_qsort_r(void *base, size_t n, size_t width, void *thunk,
                      int (*cmp)(void *, const void *, const void *)) {
    struct qsort_ctx q = {thunk, cmp};
    qsort_r(base, n, width, qsort_adapter, &q);
}
DX_FN(qsort_r);
/* Comparisons given as blocks. */
static int block_compare(void *block, const void *a, const void *b) {
    return ((int (*)(void *, const void *, const void *))(void *)((struct dx_block *)block)->invoke)(block, a, b);
}
static void d_qsort_b(void *base, size_t n, size_t width, void *block) { d_qsort_r(base, n, width, block, block_compare); }
DX_FN(qsort_b);
static void *d_bsearch_b(const void *key, const void *base, size_t n, size_t width, void *block) {
    for (size_t low = 0, high = n; low < high;) {
        size_t middle = low + (high - low) / 2;
        const void *here = (const char *)base + middle * width;
        int order = block_compare(block, key, here);
        if (!order) return (void *)here;
        if (order > 0) low = middle + 1;
        else high = middle;
    }
    return NULL;
}
DX_FN(bsearch_b);
DX_EXPORT("___bzero", bzero);
static void *d___memcpy_chk(void *d, const void *s, size_t n, size_t dn) { (void)dn; return memcpy(d, s, n); }
DX_FN(__memcpy_chk);
static void *d___memmove_chk(void *d, const void *s, size_t n, size_t dn) { (void)dn; return memmove(d, s, n); }
DX_FN(__memmove_chk);
static void *d___memset_chk(void *d, int c, size_t n, size_t dn) { (void)dn; return memset(d, c, n); }
DX_FN(__memset_chk);
static char *d___strcpy_chk(char *d, const char *s, size_t dn) { (void)dn; return strcpy(d, s); }
DX_FN(__strcpy_chk);
static char *d___stpcpy_chk(char *d, const char *s, size_t dn) { (void)dn; return stpcpy(d, s); }
DX_FN(__stpcpy_chk);
static char *d___strcat_chk(char *d, const char *s, size_t dn) { (void)dn; return strcat(d, s); }
DX_FN(__strcat_chk);
static char *d___strncpy_chk(char *d, const char *s, size_t n, size_t dn) { (void)dn; return strncpy(d, s, n); }
DX_FN(__strncpy_chk);
static char *d___strncat_chk(char *d, const char *s, size_t n, size_t dn) { (void)dn; return strncat(d, s, n); }
DX_FN(__strncat_chk);
extern int __snprintf_chk(char *, size_t, int, size_t, const char *, ...);
extern int __sprintf_chk(char *, int, size_t, const char *, ...);
extern int __vsnprintf_chk(char *, size_t, int, size_t, const char *, va_list);
extern int __vsprintf_chk(char *, int, size_t, const char *, va_list);
DX_PASS(__snprintf_chk); DX_PASS(__sprintf_chk); DX_PASS(__vsnprintf_chk); DX_PASS(__vsprintf_chk);
static size_t d___strlcpy_chk(char *d, const char *s, size_t n, size_t dn) { (void)dn; return strlcpy(d, s, n); }
DX_FN(__strlcpy_chk);
static size_t d___strlcat_chk(char *d, const char *s, size_t n, size_t dn) { (void)dn; return strlcat(d, s, n); }
DX_FN(__strlcat_chk);

static void d_memset_pattern16(void *b, const void *pat, size_t len) {
    char *p = b;
    while (len >= 16) { memcpy(p, pat, 16); p += 16; len -= 16; }
    if (len) memcpy(p, pat, len);
}
DX_FN(memset_pattern16);
static void d_memset_pattern8(void *b, const void *pat, size_t len) {
    char *p = b;
    while (len >= 8) { memcpy(p, pat, 8); p += 8; len -= 8; }
    if (len) memcpy(p, pat, len);
}
DX_FN(memset_pattern8);
static void d_memset_pattern4(void *b, const void *pat, size_t len) {
    char *p = b;
    while (len >= 4) { memcpy(p, pat, 4); p += 4; len -= 4; }
    if (len) memcpy(p, pat, len);
}
DX_FN(memset_pattern4);

/* ctype: the functions (Darwin's inline macros use the rune table below). */
DX_PASS(isalpha); DX_PASS(isdigit); DX_PASS(isalnum); DX_PASS(isspace); DX_PASS(isupper);
DX_PASS(islower); DX_PASS(isxdigit); DX_PASS(ispunct); DX_PASS(isprint); DX_PASS(isgraph);
DX_PASS(iscntrl); DX_PASS(isblank); DX_PASS(toupper); DX_PASS(tolower);
/* Compiled code tests ASCII through _DefaultRuneLocale and calls these for
 * everything else, wide characters included. As on Darwin, characters past
 * ASCII have a class and a case only in a multibyte (UTF-8) locale. */
static int d___tolower(int c) { return c >= 128 && MB_CUR_MAX > 1 ? (int)towlower((wint_t)c) : tolower(c); }
DX_FN(__tolower);
static int d___toupper(int c) { return c >= 128 && MB_CUR_MAX > 1 ? (int)towupper((wint_t)c) : toupper(c); }
DX_FN(__toupper);

#define D_CTYPE_A 0x00000100L
#define D_CTYPE_C 0x00000200L
#define D_CTYPE_D 0x00000400L
#define D_CTYPE_G 0x00000800L
#define D_CTYPE_L 0x00001000L
#define D_CTYPE_P 0x00002000L
#define D_CTYPE_S 0x00004000L
#define D_CTYPE_U 0x00008000L
#define D_CTYPE_X 0x00010000L
#define D_CTYPE_B 0x00020000L
#define D_CTYPE_R 0x00040000L
static struct d_rune_locale {
    char magic[8];
    char encoding[32];
    void *sgetrune, *sputrune;
    int invalid_rune;
    uint32_t runetype[256];
    int maplower[256];
    int mapupper[256];
    char rest[256];
} d_default_rune_locale;
DX_EXPORT("__DefaultRuneLocale", &d_default_rune_locale);
static struct d_rune_locale *d_current_rune_locale = &d_default_rune_locale;
DX_EXPORT("__CurrentRuneLocale", &d_current_rune_locale);

__attribute__((constructor)) static void rune_init(void) {
    memcpy(d_default_rune_locale.magic, "RuneMagA", 8);
    strcpy(d_default_rune_locale.encoding, "NONE");
    for (int c = 0; c < 256; c++) {
        uint32_t t = 0;
        if (c < 128) {
            if (isalpha(c)) t |= D_CTYPE_A;
            if (iscntrl(c)) t |= D_CTYPE_C;
            if (isdigit(c)) t |= D_CTYPE_D | (c - '0');
            if (isgraph(c)) t |= D_CTYPE_G;
            if (islower(c)) t |= D_CTYPE_L;
            if (ispunct(c)) t |= D_CTYPE_P;
            if (isspace(c)) t |= D_CTYPE_S;
            if (isupper(c)) t |= D_CTYPE_U;
            if (isxdigit(c)) t |= D_CTYPE_X;
            if (c == ' ' || c == '\t') t |= D_CTYPE_B;
            if (isprint(c)) t |= D_CTYPE_R;
        }
        d_default_rune_locale.runetype[c] = t;
        d_default_rune_locale.maplower[c] = c < 128 ? tolower(c) : c;
        d_default_rune_locale.mapupper[c] = c < 128 ? toupper(c) : c;
    }
}
static uint32_t wide_rune_type(wint_t c) {
    uint32_t t = 0;
    if (iswalpha(c)) t |= D_CTYPE_A;
    if (iswcntrl(c)) t |= D_CTYPE_C;
    if (iswgraph(c)) t |= D_CTYPE_G;
    if (iswlower(c)) t |= D_CTYPE_L;
    if (iswpunct(c)) t |= D_CTYPE_P;
    if (iswspace(c)) t |= D_CTYPE_S;
    if (iswupper(c)) t |= D_CTYPE_U;
    if (iswblank(c)) t |= D_CTYPE_B;
    if (iswprint(c)) t |= D_CTYPE_R;
    return t;
}
static int d___maskrune(int c, unsigned long f) {
    if (c < 0) return 0;
    if (c >= 128 && MB_CUR_MAX > 1) return (int)(wide_rune_type((wint_t)c) & f);
    return c < 256 ? (int)(d_default_rune_locale.runetype[c] & f) : 0;
}
DX_FN(__maskrune);

/* ---- environment, randomness, misc ------------------------------------ */

DX_PASS(getenv); DX_PASS(setenv); DX_PASS(unsetenv); DX_PASS(putenv);
DX_PASS(arc4random); DX_PASS(arc4random_buf); DX_PASS(arc4random_uniform);
DX_PASS(random); DX_PASS(srandom); DX_PASS(initstate); DX_PASS(setstate); DX_PASS(rand); DX_PASS(srand); DX_PASS(rand_r);
DX_PASS(drand48); DX_PASS(srand48); DX_PASS(lrand48); DX_PASS(mrand48);
DX_PASS(erand48); DX_PASS(nrand48); DX_PASS(jrand48); DX_PASS(seed48); DX_PASS(lcong48);
static void d_srandomdev(void) {
    unsigned seed = 0;
    if (getrandom(&seed, sizeof seed, 0) != sizeof seed) seed = (unsigned)getpid();
    srandom(seed);
}
DX_FN(srandomdev);
static int d_getentropy(void *buf, size_t n) { return DX_RET(getentropy(buf, n)); }
DX_FN(getentropy);
static int d_issetugid(void) { return 0; }
DX_FN(issetugid);
/* Darwin's jmp_buf is 148 bytes (int[37]) and sigjmp_buf is 152 bytes
 * (int[38]), whereas glibc's struct __jmp_buf_tag is 200 bytes. Passing
 * glibc setjmp/sigsetjmp directly overflows Darwin callers by up to 52
 * bytes and bypasses SIGSYS signal-mask translation. Our x86-64 save area
 * uses 80 bytes: rbx, rbp, r12..r15, rsp, rip, mxcsr, fcw, 32-bit Darwin
 * sigmask, and mask_was_saved. */
extern void dx_sigset_to_host(uint32_t d, void *host);
extern uint32_t dx_sigset_from_host(const void *host);

__attribute__((used)) static void dx_save_darwin_sigmask(uint32_t *out) {
    sigset_t h;
    sigemptyset(&h);
    pthread_sigmask(SIG_SETMASK, NULL, &h);
    *out = dx_sigset_from_host(&h);
}

__attribute__((used)) static void dx_restore_darwin_sigmask(uint32_t dmask) {
    sigset_t h;
    dx_sigset_to_host(dmask, &h);
    pthread_sigmask(SIG_SETMASK, &h, NULL);
}

extern int d__setjmp(void *env);
extern void d__longjmp(void *env, int val);
extern int d_sigsetjmp(void *env, int savemask);
extern void d_siglongjmp(void *env, int val);
extern int d_setjmp(void *env);
extern void d_longjmp(void *env, int val);

__asm__(
    ".text\n"
    ".globl d__setjmp\n"
    ".type d__setjmp, @function\n"
    "d__setjmp:\n"
    "  movq %rbx, 0(%rdi)\n"
    "  movq %rbp, 8(%rdi)\n"
    "  movq %r12, 16(%rdi)\n"
    "  movq %r13, 24(%rdi)\n"
    "  movq %r14, 32(%rdi)\n"
    "  movq %r15, 40(%rdi)\n"
    "  leaq 8(%rsp), %rax\n"
    "  movq %rax, 48(%rdi)\n"
    "  movq (%rsp), %rax\n"
    "  movq %rax, 56(%rdi)\n"
    "  stmxcsr 64(%rdi)\n"
    "  fnstcw 68(%rdi)\n"
    "  movl $0, 76(%rdi)\n"
    "  xorl %eax, %eax\n"
    "  ret\n"
    ".size d__setjmp, .-d__setjmp\n"
    "\n"
    ".globl d_setjmp\n"
    ".type d_setjmp, @function\n"
    "d_setjmp:\n"
    "  movl $1, %esi\n"
    "  jmp d_sigsetjmp\n"
    ".size d_setjmp, .-d_setjmp\n"
    "\n"
    ".globl d_sigsetjmp\n"
    ".type d_sigsetjmp, @function\n"
    "d_sigsetjmp:\n"
    "  movq %rbx, 0(%rdi)\n"
    "  movq %rbp, 8(%rdi)\n"
    "  movq %r12, 16(%rdi)\n"
    "  movq %r13, 24(%rdi)\n"
    "  movq %r14, 32(%rdi)\n"
    "  movq %r15, 40(%rdi)\n"
    "  leaq 8(%rsp), %rax\n"
    "  movq %rax, 48(%rdi)\n"
    "  movq (%rsp), %rax\n"
    "  movq %rax, 56(%rdi)\n"
    "  stmxcsr 64(%rdi)\n"
    "  fnstcw 68(%rdi)\n"
    "  movl $0, 76(%rdi)\n"
    "  testl %esi, %esi\n"
    "  jz 1f\n"
    "  movl $1, 76(%rdi)\n"
    "  leaq 72(%rdi), %rdi\n"
    "  subq $8, %rsp\n"
    "  call dx_save_darwin_sigmask\n"
    "  addq $8, %rsp\n"
    "1:\n"
    "  xorl %eax, %eax\n"
    "  ret\n"
    ".size d_sigsetjmp, .-d_sigsetjmp\n"
    "\n"
    ".globl d__longjmp\n"
    ".type d__longjmp, @function\n"
    "d__longjmp:\n"
    "  movl %esi, %eax\n"
    "  testl %eax, %eax\n"
    "  jnz 1f\n"
    "  movl $1, %eax\n"
    "1:\n"
    "  ldmxcsr 64(%rdi)\n"
    "  fldcw 68(%rdi)\n"
    "  movq 0(%rdi), %rbx\n"
    "  movq 8(%rdi), %rbp\n"
    "  movq 16(%rdi), %r12\n"
    "  movq 24(%rdi), %r13\n"
    "  movq 32(%rdi), %r14\n"
    "  movq 40(%rdi), %r15\n"
    "  movq 48(%rdi), %rsp\n"
    "  jmp *56(%rdi)\n"
    ".size d__longjmp, .-d__longjmp\n"
    "\n"
    ".globl d_longjmp\n"
    ".type d_longjmp, @function\n"
    "d_longjmp:\n"
    ".globl d_siglongjmp\n"
    ".type d_siglongjmp, @function\n"
    "d_siglongjmp:\n"
    "  cmpl $0, 76(%rdi)\n"
    "  je d__longjmp\n"
    "  movq %rdi, %rbx\n"
    "  movl %esi, %r12d\n"
    "  subq $8, %rsp\n"
    "  movl 72(%rbx), %edi\n"
    "  call dx_restore_darwin_sigmask\n"
    "  addq $8, %rsp\n"
    "  movq %rbx, %rdi\n"
    "  movl %r12d, %esi\n"
    "  jmp d__longjmp\n"
    ".size d_siglongjmp, .-d_siglongjmp\n"
);

DX_FN(setjmp); DX_FN(longjmp); DX_FN(_setjmp); DX_FN(_longjmp);
DX_FN(sigsetjmp); DX_FN(siglongjmp);

/* Darwin's dirname(3) and basename(3) never modify their input string; they
 * return a pointer to a thread-local buffer, and *_r write into a caller-
 * supplied buffer of at least MAXPATHLEN (1024) bytes. */
#define D_MAXPATHLEN 1024

static char *dirname_into(const char *path, char *out, size_t cap) {
    if (!out || cap < 2) {
        dx_set_errno(dx_errno_to_darwin(EINVAL));
        return NULL;
    }
    if (!path || !*path) {
        out[0] = '.';
        out[1] = '\0';
        return out;
    }
    const char *end = path + strlen(path) - 1;
    while (end > path && *end == '/') end--;
    while (end > path && *end != '/') end--;
    if (end == path) {
        out[0] = (*end == '/') ? '/' : '.';
        out[1] = '\0';
        return out;
    }
    do { end--; } while (end > path && *end == '/');
    size_t len = (size_t)(end - path + 1);
    if (len >= cap) {
        dx_set_errno(dx_errno_to_darwin(ENAMETOOLONG));
        return NULL;
    }
    memmove(out, path, len);
    out[len] = '\0';
    return out;
}

static char *basename_into(const char *path, char *out, size_t cap) {
    if (!out || cap < 2) {
        dx_set_errno(dx_errno_to_darwin(EINVAL));
        return NULL;
    }
    if (!path || !*path) {
        out[0] = '.';
        out[1] = '\0';
        return out;
    }
    const char *end = path + strlen(path) - 1;
    while (end > path && *end == '/') end--;
    if (end == path && *end == '/') {
        out[0] = '/';
        out[1] = '\0';
        return out;
    }
    const char *start = end;
    while (start > path && *(start - 1) != '/') start--;
    size_t len = (size_t)(end - start + 1);
    if (len >= cap) {
        dx_set_errno(dx_errno_to_darwin(ENAMETOOLONG));
        return NULL;
    }
    memmove(out, start, len);
    out[len] = '\0';
    return out;
}

static char *d_dirname(const char *path) {
    static __thread char buf[PATH_MAX];
    return dirname_into(path, buf, sizeof buf);
}
DX_FN(dirname);

static char *d_dirname_r(const char *path, char *buf) {
    return dirname_into(path, buf, D_MAXPATHLEN);
}
DX_FN(dirname_r);

static char *d_basename(const char *path) {
    static __thread char buf[PATH_MAX];
    return basename_into(path, buf, sizeof buf);
}
DX_FN(basename);

static char *d_basename_r(const char *path, char *buf) {
    return basename_into(path, buf, D_MAXPATHLEN);
}
DX_FN(basename_r);

DX_PASS(getopt); DX_PASS(getopt_long);
DX_EXPORT("_optarg", &optarg);
DX_EXPORT("_optind", &optind);
DX_EXPORT("_opterr", &opterr);
DX_EXPORT("_optopt", &optopt);

/* math (same ABI) */
DX_PASS(sin); DX_PASS(cos); DX_PASS(tan); DX_PASS(asin); DX_PASS(acos); DX_PASS(atan);
/* sin and cos together, returned as a struct: two doubles come back in
 * xmm0/xmm1 and two floats packed in xmm0, under both ABIs. */
struct sincos_d { double s, c; };
struct sincos_f { float s, c; };
static struct sincos_d d___sincos_stret(double x) { return (struct sincos_d){sin(x), cos(x)}; }
static struct sincos_f d___sincosf_stret(float x) { return (struct sincos_f){sinf(x), cosf(x)}; }
static struct sincos_d d___sincospi_stret(double x) { return (struct sincos_d){sin(M_PI * x), cos(M_PI * x)}; }
static struct sincos_f d___sincospif_stret(float x) { return (struct sincos_f){sinf((float)M_PI * x), cosf((float)M_PI * x)}; }
DX_FN(__sincos_stret);
DX_FN(__sincosf_stret);
DX_FN(__sincospi_stret);
DX_FN(__sincospif_stret);
DX_PASS(atan2); DX_PASS(sinh); DX_PASS(cosh); DX_PASS(tanh); DX_PASS(exp); DX_PASS(exp2);
DX_PASS(log); DX_PASS(log2); DX_PASS(log10); DX_PASS(log1p); DX_PASS(expm1); DX_PASS(pow);
DX_PASS(sqrt); DX_PASS(cbrt); DX_PASS(hypot); DX_PASS(floor); DX_PASS(ceil); DX_PASS(round);
DX_PASS(trunc); DX_PASS(fmod); DX_PASS(fabs); DX_PASS(frexp); DX_PASS(ldexp); DX_PASS(modf);
DX_PASS(rint); DX_PASS(nearbyint); DX_PASS(lround); DX_PASS(llround); DX_PASS(lrint);
DX_PASS(fmin); DX_PASS(fmax); DX_PASS(copysign); DX_PASS(nan); DX_PASS(remainder);
DX_PASS(acosh); DX_PASS(asinh); DX_PASS(atanh); DX_PASS(erf); DX_PASS(erfc);
DX_PASS(fdim); DX_PASS(j0); DX_PASS(j1); DX_PASS(jn); DX_PASS(y0); DX_PASS(y1); DX_PASS(yn);
DX_PASS(lgamma); DX_PASS(lgamma_r); DX_PASS(tgamma); DX_PASS(logb);
DX_PASS(nextafter); DX_PASS(nexttoward); DX_PASS(scalb); DX_PASS(scalbln); DX_PASS(scalbn);
DX_PASS(sinf); DX_PASS(cosf); DX_PASS(tanf); DX_PASS(asinf); DX_PASS(acosf); DX_PASS(atanf);
DX_PASS(sinhf); DX_PASS(coshf); DX_PASS(tanhf); DX_PASS(asinhf); DX_PASS(acoshf); DX_PASS(atanhf);
DX_PASS(expf); DX_PASS(exp2f); DX_PASS(expm1f); DX_PASS(logf); DX_PASS(log1pf);
DX_PASS(powf); DX_PASS(sqrtf); DX_PASS(cbrtf);
DX_PASS(floorf); DX_PASS(ceilf); DX_PASS(roundf); DX_PASS(truncf);
DX_PASS(frexpf); DX_PASS(ldexpf); DX_PASS(modff); DX_PASS(scalbnf); DX_PASS(scalblnf);
DX_PASS(fmodf); DX_PASS(fabsf); DX_PASS(atan2f); DX_PASS(log2f); DX_PASS(log10f);
DX_PASS(fminf); DX_PASS(fmaxf); DX_PASS(lroundf); DX_PASS(llroundf);
DX_PASS(rintf); DX_PASS(lrintf); DX_PASS(llrint); DX_PASS(llrintf); DX_PASS(hypotf);
DX_PASS(copysignf); DX_PASS(nextafterf); DX_PASS(logbf); DX_PASS(fdimf);
DX_PASS(erff); DX_PASS(erfcf); DX_PASS(lgammaf); DX_PASS(tgammaf); DX_PASS(nanf);
DX_PASS(fma); DX_PASS(fmaf); DX_PASS(remainderf); DX_PASS(nearbyintf);
/* long double is the x87 80-bit format on both systems */
DX_PASS(floorl); DX_PASS(ceill); DX_PASS(truncl); DX_PASS(roundl); DX_PASS(rintl);
DX_PASS(fmodl); DX_PASS(remainderl); DX_PASS(fmal); DX_PASS(sqrtl); DX_PASS(fabsl);
