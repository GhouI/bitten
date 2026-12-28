/* Signals: Darwin numbering, sigaction layout, siginfo and ucontext.
 *
 * A Darwin handler expects Darwin's siginfo and ucontext/mcontext layouts
 * and may edit the saved registers (the Go runtime does this for
 * preemption and panics). The host handler below builds those structures
 * from the Linux ones, calls the Darwin handler, and copies register
 * changes back so the kernel resumes with them. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <string.h>
#include <ucontext.h>
#include <unistd.h>

#include "darwin_abi.h"
#include "dx.h"

#define D_SA_ONSTACK 0x01
#define D_SA_RESTART 0x02
#define D_SA_RESETHAND 0x04
#define D_SA_NOCLDSTOP 0x08
#define D_SA_NODEFER 0x10
#define D_SA_NOCLDWAIT 0x20
#define D_SA_SIGINFO 0x40

struct d_sigaction {
    void *handler;
    uint32_t mask;
    int flags;
};

struct d_stack {
    void *ss_sp;
    size_t ss_size;
    int ss_flags;
};

struct d_siginfo {
    int signo, err, code, pid;
    uint32_t uid;
    int status;
    void *addr;
    void *value;
    long band;
    unsigned long pad[7];
};
_Static_assert(sizeof(struct d_siginfo) == 104, "Darwin siginfo_t is 104 bytes");

struct d_mcontext64 {
    struct {
        uint16_t trapno, cpu;
        uint32_t err;
        uint64_t faultvaddr;
    } es;
    struct {
        uint64_t rax, rbx, rcx, rdx, rdi, rsi, rbp, rsp;
        uint64_t r8, r9, r10, r11, r12, r13, r14, r15;
        uint64_t rip, rflags, cs, fs, gs;
    } ss;
    struct {
        int reserved[2];
        uint8_t fxsave[512];
        int reserved1;
    } fs;
};

struct d_ucontext {
    int uc_onstack;
    uint32_t uc_sigmask;
    struct d_stack uc_stack;
    struct d_ucontext *uc_link;
    size_t uc_mcsize;
    struct d_mcontext64 *uc_mcontext;
};

void dx_sigset_to_host(uint32_t d, void *host) {
    sigset_t *h = host;
    sigemptyset(h);
    for (int s = 1; s < 32; s++)
        if (d & (1u << (s - 1))) sigaddset(h, dx_sig_to_host(s));
    /* SIGSYS carries raw-syscall emulation and must never be blocked */
    sigdelset(h, SIGSYS);
}

/* ---- crash reports -------------------------------------------------------
 * A fault the program does not handle (SIGSEGV, SIGBUS, SIGILL, SIGFPE,
 * SIGTRAP) prints what a Mac's crash report would start with: the signal,
 * the faulting address, the registers, and a frame-pointer backtrace with
 * each address placed in its Mach-O image (or in bitten itself), into
 * ~/Library/Logs/DiagnosticReports/<program>-<pid>.crash. Then the default
 * action runs, as before. BITTEN_CRASH_REPORT=stderr prints it instead;
 * BITTEN_CRASH_REPORT=0 turns it off. */
static int is_fault(int hsig) {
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
static int crash_disabled;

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
static void crash_report(int hsig, siginfo_t *hi, void *hctx) {
    static volatile int reporting;
    if (__atomic_fetch_add(&reporting, 1, __ATOMIC_ACQ_REL) != 0) return; /* a fault while reporting: just die */
    if (crash_disabled) return;
    greg_t *g = ((ucontext_t *)hctx)->uc_mcontext.gregs;
    char buf[640];
    int fd = 2;
    if (strcmp(crash_report_mode, "stderr") != 0) {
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
        fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
        if (fd < 0) return;
    }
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
    uintptr_t *fp = (uintptr_t *)g[REG_RBP];
    for (int n = 2; n < 64 && fp && ((uintptr_t)fp & 7) == 0 && readable(fp, 16); n++) {
        if (!fp[1]) break;
        crash_line(fd, n, fp[1]);
        uintptr_t *next = (uintptr_t *)fp[0];
        if (next <= fp || (uintptr_t)next - (uintptr_t)fp > (64u << 20)) break;
        fp = next;
    }
    if (fd != 2) close(fd);
}

/* Install the SIGSYS handler used for raw Darwin syscalls, and the crash
 * reporter for faults (on an alternate stack, so stack overflows report). */
static void host_handler(int hsig, siginfo_t *hi, void *hctx);
void dx_signal_init(void) {
    const char *env = getenv("BITTEN_CRASH_REPORT");
    if (env) {
        if (*env == '0') crash_disabled = 1;
        else snprintf(crash_report_mode, sizeof crash_report_mode, "%s", env);
    }
    const char *home = getenv("HOME");
    if (home && *home) snprintf(crash_home_dir, sizeof crash_home_dir, "%s", home);
    struct sigaction ha;
    memset(&ha, 0, sizeof ha);
    ha.sa_sigaction = host_handler;
    ha.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER | SA_RESTART;
    sigemptyset(&ha.sa_mask);
    sigaction(SIGSYS, &ha, NULL);
    stack_t st;
    memset(&st, 0, sizeof st);
    st.ss_size = 64 * 1024;
    st.ss_sp = mmap(NULL, st.ss_size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (st.ss_sp != MAP_FAILED) sigaltstack(&st, NULL);
    static const int faults[] = {SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP};
    ha.sa_flags = SA_SIGINFO | SA_ONSTACK;
    for (size_t i = 0; i < sizeof faults / sizeof *faults; i++) sigaction(faults[i], &ha, NULL);
}

uint32_t dx_sigset_from_host(const void *host) {
    const sigset_t *h = host;
    uint32_t d = 0;
    for (int s = 1; s < 32; s++)
        if (sigismember(h, dx_sig_to_host(s)) == 1) d |= 1u << (s - 1);
    return d;
}

static struct d_sigaction actions[65];
static int watched[65];            /* kqueues with an EVFILT_SIGNAL for it */
static unsigned action_seq[65];

static struct d_sigaction action_read(int hsig) {
    struct d_sigaction a;
    for (;;) {
        unsigned s1 = __atomic_load_n(&action_seq[hsig], __ATOMIC_ACQUIRE);
        if (s1 & 1u) continue;
        a = actions[hsig];
        __atomic_thread_fence(__ATOMIC_ACQUIRE);
        unsigned s2 = __atomic_load_n(&action_seq[hsig], __ATOMIC_RELAXED);
        if (s1 == s2) return a;
    }
}

static void action_write(int hsig, struct d_sigaction a) {
    __atomic_fetch_add(&action_seq[hsig], 1u, __ATOMIC_ACQUIRE);
    actions[hsig] = a;
    __atomic_fetch_add(&action_seq[hsig], 1u, __ATOMIC_RELEASE);
}

static int code_from_host(int hsig, int code) {
    if (code <= 0) return 0x10001; /* SI_USER */
    if (hsig == SIGFPE) {
        static const int map[] = {0, 7, 8, 1, 2, 3, 4, 5, 6}; /* Linux -> Darwin FPE_* */
        if (code <= 8) return map[code];
    }
    return code;
}

void dx_rawsys_dispatch(void *ucontext);
int dx_rawsys_is_dispatch(const siginfo_t *si);

static void host_handler(int hsig, siginfo_t *hi, void *hctx) {
    int saved_errno = errno;
    if (hsig == SIGSYS && dx_rawsys_is_dispatch(hi)) {
        /* a raw Darwin syscall instruction: emulate it and resume */
        dx_rawsys_dispatch(hctx);
        errno = saved_errno;
        return;
    }
    if (__atomic_load_n(&watched[hsig], __ATOMIC_ACQUIRE)) dx_kqueue_signal(hsig);
    struct d_sigaction act = action_read(hsig);
    if ((uintptr_t)act.handler == 0 && is_fault(hsig)) {
        /* an unhandled fault: report it, then let the default action run
         * when the instruction faults again */
        crash_report(hsig, hi, hctx);
        signal(hsig, SIG_DFL);
        if (hi->si_code <= 0) raise(hsig); /* sent, not a fault: no instruction repeats it */
        errno = saved_errno;
        return;
    }
    if ((uintptr_t)act.handler <= 1) {
        if (hsig == SIGSYS && (uintptr_t)act.handler == 0) {
            /* default action for a genuine SIGSYS */
            signal(SIGSYS, SIG_DFL);
            raise(SIGSYS);
        }
        errno = saved_errno;
        return;
    }
    int dsig = dx_sig_from_host(hsig);
    struct dx_thread *t = dx_thread_self();
    int saved_derrno = t->d_errno;

    if (!(act.flags & D_SA_SIGINFO)) {
        ((void (*)(int))act.handler)(dsig);
        t->d_errno = saved_derrno;
        errno = saved_errno;
        return;
    }

    ucontext_t *hu = hctx;
    greg_t *g = hu->uc_mcontext.gregs;
    struct d_siginfo di;
    memset(&di, 0, sizeof di);
    di.signo = dsig;
    di.err = dx_errno_to_darwin(hi->si_errno);
    di.code = code_from_host(hsig, hi->si_code);
    if (hsig == SIGSEGV || hsig == SIGBUS || hsig == SIGILL || hsig == SIGFPE || hsig == SIGTRAP) {
        di.addr = hi->si_addr;
    } else if (hsig == SIGCHLD) {
        di.pid = hi->si_pid;
        di.uid = hi->si_uid;
        di.code = hi->si_code;
        if (hi->si_code == CLD_KILLED || hi->si_code == CLD_DUMPED ||
            hi->si_code == CLD_STOPPED || hi->si_code == CLD_TRAPPED)
            di.status = dx_sig_from_host(hi->si_status);
        else
            di.status = hi->si_status;
    } else {
        di.pid = hi->si_pid;
        di.uid = hi->si_uid;
        di.value = hi->si_value.sival_ptr;
    }

    struct d_mcontext64 mc;
    memset(&mc, 0, sizeof mc);
    mc.es.trapno = (uint16_t)g[REG_TRAPNO];
    mc.es.err = (uint32_t)g[REG_ERR];
    mc.es.faultvaddr = (uint64_t)g[REG_CR2];
    mc.ss.rax = g[REG_RAX]; mc.ss.rbx = g[REG_RBX]; mc.ss.rcx = g[REG_RCX]; mc.ss.rdx = g[REG_RDX];
    mc.ss.rdi = g[REG_RDI]; mc.ss.rsi = g[REG_RSI]; mc.ss.rbp = g[REG_RBP]; mc.ss.rsp = g[REG_RSP];
    mc.ss.r8 = g[REG_R8]; mc.ss.r9 = g[REG_R9]; mc.ss.r10 = g[REG_R10]; mc.ss.r11 = g[REG_R11];
    mc.ss.r12 = g[REG_R12]; mc.ss.r13 = g[REG_R13]; mc.ss.r14 = g[REG_R14]; mc.ss.r15 = g[REG_R15];
    mc.ss.rip = g[REG_RIP];
    mc.ss.rflags = g[REG_EFL];
    mc.ss.cs = g[REG_CSGSFS] & 0xffff;
    mc.ss.gs = (g[REG_CSGSFS] >> 16) & 0xffff;
    mc.ss.fs = (g[REG_CSGSFS] >> 32) & 0xffff;
    if (hu->uc_mcontext.fpregs) memcpy(mc.fs.fxsave, hu->uc_mcontext.fpregs, 512);

    struct d_ucontext du;
    memset(&du, 0, sizeof du);
    du.uc_onstack = (hu->uc_stack.ss_flags & SS_ONSTACK) ? 1 : 0;
    du.uc_sigmask = dx_sigset_from_host(&hu->uc_sigmask);
    du.uc_stack.ss_sp = hu->uc_stack.ss_sp;
    du.uc_stack.ss_size = hu->uc_stack.ss_size;
    du.uc_stack.ss_flags = (hu->uc_stack.ss_flags & SS_ONSTACK ? 1 : 0) | (hu->uc_stack.ss_flags & SS_DISABLE ? 4 : 0);
    du.uc_mcsize = sizeof mc;
    du.uc_mcontext = &mc;

    ((void (*)(int, struct d_siginfo *, void *))act.handler)(dsig, &di, &du);

    g[REG_RAX] = mc.ss.rax; g[REG_RBX] = mc.ss.rbx; g[REG_RCX] = mc.ss.rcx; g[REG_RDX] = mc.ss.rdx;
    g[REG_RDI] = mc.ss.rdi; g[REG_RSI] = mc.ss.rsi; g[REG_RBP] = mc.ss.rbp; g[REG_RSP] = mc.ss.rsp;
    g[REG_R8] = mc.ss.r8; g[REG_R9] = mc.ss.r9; g[REG_R10] = mc.ss.r10; g[REG_R11] = mc.ss.r11;
    g[REG_R12] = mc.ss.r12; g[REG_R13] = mc.ss.r13; g[REG_R14] = mc.ss.r14; g[REG_R15] = mc.ss.r15;
    g[REG_RIP] = mc.ss.rip;
    g[REG_EFL] = mc.ss.rflags;
    dx_sigset_to_host(du.uc_sigmask, &hu->uc_sigmask);

    t->d_errno = saved_derrno;
    errno = saved_errno;
}

static int ignored_by_default(int hsig) {
    return hsig == SIGCHLD || hsig == SIGURG || hsig == SIGWINCH || hsig == SIGCONT || hsig == SIGIO;
}

/* Give the kernel the host form of a Darwin action. */
static int install(int hsig, const struct d_sigaction *act) {
    struct sigaction ha;
    memset(&ha, 0, sizeof ha);
    uintptr_t handler = (uintptr_t)act->handler;
    if (hsig == SIGSYS) {
        /* keep our handler in place; it forwards real SIGSYS signals */
        ha.sa_sigaction = host_handler;
        ha.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER;
    } else if (handler == 0 && is_fault(hsig)) {
        ha.sa_sigaction = host_handler; /* the crash reporter */
        ha.sa_flags = SA_SIGINFO | SA_ONSTACK;
    } else if (watched[hsig] && (handler == 1 || (handler == 0 && ignored_by_default(hsig)))) {
        ha.sa_sigaction = host_handler; /* tells the kqueues, and ignores it */
        ha.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_RESTART | (hsig == SIGCHLD && handler ? SA_NOCLDWAIT : 0);
    } else if (handler == 0) ha.sa_handler = SIG_DFL;
    else if (handler == 1) ha.sa_handler = SIG_IGN;
    else {
        ha.sa_sigaction = host_handler;
        ha.sa_flags = SA_SIGINFO;
    }
    dx_sigset_to_host(act->mask, &ha.sa_mask);
    if (act->flags & D_SA_ONSTACK) ha.sa_flags |= SA_ONSTACK;
    if (act->flags & D_SA_RESTART) ha.sa_flags |= SA_RESTART;
    if (act->flags & D_SA_RESETHAND) ha.sa_flags |= SA_RESETHAND;
    if (act->flags & D_SA_NOCLDSTOP) ha.sa_flags |= SA_NOCLDSTOP;
    if (act->flags & D_SA_NODEFER) ha.sa_flags |= SA_NODEFER;
    if (act->flags & D_SA_NOCLDWAIT) ha.sa_flags |= SA_NOCLDWAIT;
    return sigaction(hsig, &ha, NULL);
}

void dx_signal_watch(int hsig, int change) {
    struct sigaction now;
    __atomic_add_fetch(&watched[hsig], change, __ATOMIC_ACQ_REL);
    /* Dispatch's signal sources have a handler of their own in front, which
     * tells the kqueues too. */
    if (sigaction(hsig, NULL, &now) == 0 && (now.sa_flags & SA_SIGINFO) && now.sa_sigaction != host_handler) return;
    struct d_sigaction act = action_read(hsig);
    if ((uintptr_t)act.handler <= 1) install(hsig, &act);
}

static int d_sigaction(int dsig, const struct d_sigaction *nact, struct d_sigaction *oact) {
    int hsig = dx_sig_to_host(dsig);
    if (hsig <= 0 || hsig > 64) {
        dx_set_errno(22);
        return -1;
    }
    struct d_sigaction old = action_read(hsig);
    if (nact) {
        /* Publish the Darwin action first: the signal may arrive at once. */
        action_write(hsig, *nact);
        if (install(hsig, nact) < 0) {
            action_write(hsig, old);
            return DX_RET(-1);
        }
    }
    if (oact) *oact = old;
    return 0;
}
DX_FN(sigaction);

static void *d_signal(int dsig, void *handler) {
    struct d_sigaction na = {handler, 0, D_SA_RESTART}, oa;
    if (d_sigaction(dsig, &na, &oa) < 0) return (void *)-1;
    return oa.handler;
}
DX_FN(signal);
static int d_siginterrupt(int dsig, int interrupt) {
    struct d_sigaction act;
    if (d_sigaction(dsig, NULL, &act) < 0) return -1;
    act.flags = interrupt ? act.flags & ~D_SA_RESTART : act.flags | D_SA_RESTART;
    return d_sigaction(dsig, &act, NULL);
}
DX_FN(siginterrupt);

static int how_to_host(int how) { return how == 1 ? SIG_BLOCK : how == 2 ? SIG_UNBLOCK : SIG_SETMASK; }

static int d_pthread_sigmask(int how, const uint32_t *set, uint32_t *oset) {
    sigset_t hs, ho;
    if (set) dx_sigset_to_host(*set, &hs);
    int r = pthread_sigmask(how_to_host(how), set ? &hs : NULL, &ho);
    if (r) return dx_errno_to_darwin(r);
    if (oset) *oset = dx_sigset_from_host(&ho);
    return 0;
}
DX_FN(pthread_sigmask);

static int d_sigprocmask(int how, const uint32_t *set, uint32_t *oset) {
    int r = d_pthread_sigmask(how, set, oset);
    if (r) {
        dx_set_errno(r);
        return -1;
    }
    return 0;
}
DX_FN(sigprocmask);

static int d_sigaltstack(const struct d_stack *ss, struct d_stack *oss) {
    stack_t hs, ho;
    if (ss) {
        hs.ss_sp = ss->ss_sp;
        hs.ss_size = ss->ss_size;
        hs.ss_flags = (ss->ss_flags & 4) ? SS_DISABLE : 0;
    }
    int r = sigaltstack(ss ? &hs : NULL, &ho);
    if (r == 0 && oss) {
        oss->ss_sp = ho.ss_sp;
        oss->ss_size = ho.ss_size;
        oss->ss_flags = ((ho.ss_flags & SS_ONSTACK) ? 1 : 0) | ((ho.ss_flags & SS_DISABLE) ? 4 : 0);
    }
    return DX_RET(r);
}
DX_FN(sigaltstack);

static int d_kill(int pid, int sig) { return DX_RET(kill(pid, dx_sig_to_host(sig))); }
DX_FN(kill);
static int d_killpg(int pgrp, int sig) { return DX_RET(killpg(pgrp, dx_sig_to_host(sig))); }
DX_FN(killpg);
static int d_raise(int sig) { return DX_RET(raise(dx_sig_to_host(sig))); }
DX_FN(raise);

static int d_sigemptyset(uint32_t *s) { *s = 0; return 0; }
DX_FN(sigemptyset);
static int d_sigfillset(uint32_t *s) { *s = ~0u; return 0; }
DX_FN(sigfillset);
static int d_sigaddset(uint32_t *s, int sig) {
    if (sig < 1 || sig > 32) { dx_set_errno(22); return -1; }
    *s |= 1u << (sig - 1);
    return 0;
}
DX_FN(sigaddset);
static int d_sigdelset(uint32_t *s, int sig) {
    if (sig < 1 || sig > 32) { dx_set_errno(22); return -1; }
    *s &= ~(1u << (sig - 1));
    return 0;
}
DX_FN(sigdelset);
static int d_sigismember(const uint32_t *s, int sig) {
    if (sig < 1 || sig > 32) { dx_set_errno(22); return -1; }
    return (*s >> (sig - 1)) & 1;
}
DX_FN(sigismember);
static int d_sigpending(uint32_t *s) {
    sigset_t h;
    int r = sigpending(&h);
    if (r == 0) *s = dx_sigset_from_host(&h);
    return DX_RET(r);
}
DX_FN(sigpending);
static int d_sigsuspend(const uint32_t *s) {
    sigset_t h;
    dx_sigset_to_host(*s, &h);
    return DX_RET(sigsuspend(&h));
}
DX_FN(sigsuspend);
DX_EXPORT("_sigsuspend$NOCANCEL", d_sigsuspend);
static int d_sigwait(const uint32_t *s, int *sig) {
    sigset_t h;
    int hsig = 0;
    dx_sigset_to_host(*s, &h);
    int r = sigwait(&h, &hsig);
    if (r == 0) dx_kqueue_signal(hsig);
    if (r == 0) *sig = dx_sig_from_host(hsig);
    return dx_errno_to_darwin(r);
}
DX_FN(sigwait);
static char *d_strsignal(int sig) { return strsignal(dx_sig_to_host(sig)); }
DX_FN(strsignal);
