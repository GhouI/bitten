/* Crash reports.
 *
 * A fault the program does not handle (SIGSEGV, SIGBUS, SIGILL, SIGFPE,
 * SIGTRAP) or an abort() writes what a Mac's crash report would start with:
 * the signal, the faulting address, the registers, and a frame-pointer
 * backtrace with each address placed in its Mach-O image (or in bitten
 * itself), into ~/Library/Logs/DiagnosticReports/<program>-<pid>.crash. Then
 * the default action runs. BITTEN_CRASH_REPORT=stderr prints it instead;
 * BITTEN_CRASH_REPORT=0 turns it off.
 *
 * BITTEN_EXIT_REPORT=1 prints the same backtrace for each call of exit, for
 * a program that goes away without a word. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <ucontext.h>
#include <unistd.h>

#include "crash.h"
#include "dx.h"

int dx_is_fault(int hsig) {
    return hsig == SIGSEGV || hsig == SIGBUS || hsig == SIGILL || hsig == SIGFPE || hsig == SIGTRAP;
}
static int readable(const void *p, size_t n) {
    long pg = 4096;
    uintptr_t a = (uintptr_t)p & ~(uintptr_t)(pg - 1), e = (uintptr_t)p + n;
    unsigned char v;
    for (; a < e; a += (uintptr_t)pg)
        if (mincore((void *)a, (size_t)pg, &v) != 0) return 0;
    return 1;
}
static char crash_report_mode[32];
static char crash_home_dir[512];
static int crash_disabled, exit_reports;

static const char *sig_name_safe(int hsig) {
    switch (hsig) {
    case SIGSEGV: return "SIGSEGV";
    case SIGBUS:  return "SIGBUS";
    case SIGILL:  return "SIGILL";
    case SIGFPE:  return "SIGFPE";
    case SIGTRAP: return "SIGTRAP";
    case SIGABRT: return "SIGABRT";
    default:      return "signal";
    }
}

static size_t append_str(char *dst, size_t pos, size_t cap, const char *s) {
    if (!s) s = "(null)";
    while (*s && pos + 1 < cap) dst[pos++] = *s++;
    return pos;
}
static size_t append_u64(char *dst, size_t pos, size_t cap, uint64_t v, int base, int width) {
    static const char hex[] = "0123456789abcdef";
    char tmp[32];
    int n = 0;
    do { tmp[n++] = hex[v % (unsigned)base]; v /= (unsigned)base; } while (v);
    while (n < width && n < (int)sizeof tmp) tmp[n++] = '0';
    while (n > 0 && pos + 1 < cap) dst[pos++] = tmp[--n];
    return pos;
}
static size_t append_i64(char *dst, size_t pos, size_t cap, int64_t v) {
    if (v < 0) {
        if (pos + 1 < cap) dst[pos++] = '-';
        return append_u64(dst, pos, cap, (uint64_t)(-(v + 1)) + 1ULL, 10, 1);
    }
    return append_u64(dst, pos, cap, (uint64_t)v, 10, 1);
}

static void crash_line(int fd, int n, uintptr_t pc) {
    char buf[320];
    size_t len = 0;
    const char *img = NULL;
    uintptr_t base = 0, at = 0;
    len = append_str(buf, len, sizeof buf, "  #");
    len = append_u64(buf, len, sizeof buf, (uint64_t)n, 10, 1);
    if (n < 10) len = append_str(buf, len, sizeof buf, " ");
    len = append_str(buf, len, sizeof buf, " 0x");
    len = append_u64(buf, len, sizeof buf, (uint64_t)pc, 16, 16);
    if (dx_image_for_address((const void *)pc, &img, &base)) {
        const char *slash = img ? strrchr(img, '/') : NULL;
        const char *sym = dx_symbol_for_address((const void *)pc, &at);
        len = append_str(buf, len, sizeof buf, " ");
        len = append_str(buf, len, sizeof buf, slash ? slash + 1 : (img ? img : "?"));
        len = append_str(buf, len, sizeof buf, " + 0x");
        len = append_u64(buf, len, sizeof buf, (uint64_t)(pc - base), 16, 1);
        if (sym && pc - at < 0x100000) {
            len = append_str(buf, len, sizeof buf, "  (");
            len = append_str(buf, len, sizeof buf, sym);
            len = append_str(buf, len, sizeof buf, " + ");
            len = append_u64(buf, len, sizeof buf, (uint64_t)(pc - at), 10, 1);
            len = append_str(buf, len, sizeof buf, ")");
        }
    } else {
        len = append_str(buf, len, sizeof buf, " host");
    }
    if (len > sizeof buf - 2) len = sizeof buf - 2;
    buf[len++] = '\n';
    ssize_t w = write(fd, buf, len);
    (void)w;
}
/* The frames after the first, from a frame pointer. */
static void crash_frames(int fd, int n, uintptr_t *fp) {
    for (; n < 64 && fp && ((uintptr_t)fp & 7) == 0 && readable(fp, 16); n++) {
        if (!fp[1]) break;
        crash_line(fd, n, fp[1]);
        uintptr_t *next = (uintptr_t *)dx_frame_pointer(fp[0]);
        if (next <= fp || (uintptr_t)next - (uintptr_t)fp > (64u << 20)) break;
        fp = next;
    }
}
/* Where the report goes, or -1. */
static int open_report(void) {
    if (strcmp(crash_report_mode, "stderr") == 0) return 2;
    const char *prog = dx_image_count() ? dx_image_name(0) : "mrun";
    const char *slash = prog ? strrchr(prog, '/') : NULL;
    char dir[512], path[700];
    size_t dl = 0;
    dl = append_str(dir, dl, sizeof dir, crash_home_dir[0] ? crash_home_dir : "/tmp");
    dl = append_str(dir, dl, sizeof dir, "/Library/Logs/DiagnosticReports");
    dir[dl] = 0;
    for (char *c = dir + 1; *c; c++)
        if (*c == '/') { *c = 0; mkdir(dir, 0755); *c = '/'; }
    mkdir(dir, 0755);
    size_t pl = 0;
    pl = append_str(path, pl, sizeof path, dir);
    pl = append_str(path, pl, sizeof path, "/");
    pl = append_str(path, pl, sizeof path, slash ? slash + 1 : prog);
    pl = append_str(path, pl, sizeof path, "-");
    pl = append_i64(path, pl, sizeof path, (int64_t)getpid());
    pl = append_str(path, pl, sizeof path, ".crash");
    path[pl] = 0;
    return open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
}
static bool first_report(void) { /* a fault while reporting: just die */
    static int reporting;
    return !crash_disabled && __atomic_fetch_add(&reporting, 1, __ATOMIC_ACQ_REL) == 0;
}
void dx_crash_report(int hsig, siginfo_t *hi, void *hctx) {
    if (!first_report()) return;
    greg_t *g = ((ucontext_t *)hctx)->uc_mcontext.gregs;
    char buf[640];
    int fd = open_report();
    if (fd < 0) return;
    size_t len = 0;
    len = append_str(buf, len, sizeof buf, "bitten: crashed: signal ");
    len = append_i64(buf, len, sizeof buf, hsig);
    len = append_str(buf, len, sizeof buf, " (");
    len = append_str(buf, len, sizeof buf, sig_name_safe(hsig));
    len = append_str(buf, len, sizeof buf, "), code ");
    len = append_i64(buf, len, sizeof buf, hi->si_code);
    len = append_str(buf, len, sizeof buf, ", address 0x");
    len = append_u64(buf, len, sizeof buf, (uintptr_t)hi->si_addr, 16, 1);
    len = append_str(buf, len, sizeof buf, ", thread ");
    len = append_i64(buf, len, sizeof buf, (int64_t)gettid());
    len = append_str(buf, len, sizeof buf, "\n  rip ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_RIP], 16, 16);
    len = append_str(buf, len, sizeof buf, " rsp ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_RSP], 16, 16);
    len = append_str(buf, len, sizeof buf, " rbp ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_RBP], 16, 16);
    len = append_str(buf, len, sizeof buf, "\n  rax ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_RAX], 16, 16);
    len = append_str(buf, len, sizeof buf, " rbx ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_RBX], 16, 16);
    len = append_str(buf, len, sizeof buf, " rcx ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_RCX], 16, 16);
    len = append_str(buf, len, sizeof buf, " rdx ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_RDX], 16, 16);
    len = append_str(buf, len, sizeof buf, "\n  rdi ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_RDI], 16, 16);
    len = append_str(buf, len, sizeof buf, " rsi ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_RSI], 16, 16);
    len = append_str(buf, len, sizeof buf, " r8  ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_R8], 16, 16);
    len = append_str(buf, len, sizeof buf, " r9  ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_R9], 16, 16);
    len = append_str(buf, len, sizeof buf, "\n  r12 ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_R12], 16, 16);
    len = append_str(buf, len, sizeof buf, " r13 ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_R13], 16, 16);
    len = append_str(buf, len, sizeof buf, " r14 ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_R14], 16, 16);
    len = append_str(buf, len, sizeof buf, " r15 ");
    len = append_u64(buf, len, sizeof buf, (uint64_t)g[REG_R15], 16, 16);
    len = append_str(buf, len, sizeof buf, "\n");
    ssize_t w = write(fd, buf, len);
    (void)w;
    crash_line(fd, 0, (uintptr_t)g[REG_RIP]);
    /* a fault on a call through a bad pointer leaves the return address on top */
    uintptr_t *sp = (uintptr_t *)g[REG_RSP];
    if (readable(sp, 8)) crash_line(fd, 1, sp[0]);
    /* (marked already, when an async function had not saved it yet) */
    crash_frames(fd, 2, (uintptr_t *)dx_frame_pointer((uintptr_t)g[REG_RBP]));
    if (fd != 2) close(fd);
}

/* ---- leaving on purpose ---- */

static void say_who(int fd, const char *what, bool number, int value, uintptr_t *fp) {
    char buf[160];
    size_t len = append_str(buf, 0, sizeof buf, "bitten: ");
    len = append_str(buf, len, sizeof buf, what);
    if (number) len = append_i64(buf, len, sizeof buf, value);
    len = append_str(buf, len, sizeof buf, ", process ");
    len = append_i64(buf, len, sizeof buf, getpid());
    len = append_str(buf, len, sizeof buf, ", thread ");
    len = append_i64(buf, len, sizeof buf, gettid());
    len = append_str(buf, len, sizeof buf, "\n");
    ssize_t w = write(fd, buf, len);
    (void)w;
    crash_frames(fd, 0, fp);
}
static void d_abort(void) {
    int fd = !dx_signal_has_action(SIGABRT) && first_report() ? open_report() : -1;
    if (fd >= 0) say_who(fd, "crashed: signal 6 (SIGABRT), abort() called", false, 0, __builtin_frame_address(0));
    if (fd > 2) close(fd);
    abort();
}
DX_FN(abort);
void dx_exit_report(int status, void *frame) {
    if (exit_reports) say_who(2, "exits with status ", true, status, frame);
}
static void d_exit(int status) {
    dx_exit_report(status, __builtin_frame_address(0));
    exit(status);
}
DX_FN(exit);
static void d__exit(int status) {
    dx_exit_report(status, __builtin_frame_address(0));
    _exit(status);
}
DX_FN(_exit);
DX_EXPORT("__Exit", d__exit);

void dx_crash_init(void) {
    const char *env = getenv("BITTEN_CRASH_REPORT");
    if (env) {
        if (*env == '0') crash_disabled = 1;
        else snprintf(crash_report_mode, sizeof crash_report_mode, "%s", env);
    }
    env = getenv("BITTEN_EXIT_REPORT");
    exit_reports = env && *env && *env != '0';
    const char *home = getenv("HOME");
    if (home && *home) snprintf(crash_home_dir, sizeof crash_home_dir, "%s", home);
}
