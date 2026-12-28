/* Preloaded into the Linux programs an app starts, such as a login shell
 * given a command line: when one of them starts a Mach-O program in turn,
 * it is run by mrun. The kernel alone would answer ENOEXEC. exec_any in
 * src/libsystem/proc.c does the same for the app itself; it puts this
 * library in the child's LD_PRELOAD and mrun's path in BITTEN_LOADER. */
#define _GNU_SOURCE
#include <alloca.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern char **environ;

static char loader[PATH_MAX];
__attribute__((constructor)) static void find_loader(void) {
    const char *l = getenv("BITTEN_LOADER");
    if (l && strlen(l) < sizeof loader) strcpy(loader, l);
}

#define REAL(name) ({ static __typeof__(&name) real_; if (!real_) real_ = dlsym(RTLD_NEXT, #name); real_; })

static int is_macho(const char *path) {
    int saved = errno, fd = open(path, O_RDONLY | O_CLOEXEC);
    unsigned char b[8];
    ssize_t n = fd < 0 ? 0 : read(fd, b, sizeof b);
    if (fd >= 0) close(fd);
    errno = saved;
    if (n != sizeof b) return 0;
    if (!memcmp(b, "\xcf\xfa\xed\xfe", 4)) return 1;
    /* a universal file; Java classes start alike, then have a version (45 up) */
    return !memcmp(b, "\xca\xfe\xba", 3) && (b[3] == 0xbe || b[3] == 0xbf) && !b[4] && !b[5] && !b[6] && b[7] < 45;
}

static int count(char *const argv[]) {
    int n = 0;
    while (argv && argv[n]) n++;
    return n;
}
/* mrun --argv0 argv[0] -- path argv[1]...; `out` has room for n + 5. */
static void wrap(char **out, const char *path, char *const argv[], int n) {
    int k = 0;
    out[k++] = loader;
    if (n > 0) {
        out[k++] = (char *)"--argv0";
        out[k++] = argv[0];
    }
    out[k++] = (char *)"--";
    out[k++] = (char *)path;
    for (int i = 1; i < n; i++) out[k++] = argv[i];
    out[k] = NULL;
}
/* The environment without what this library needs, which is not for a
 * macOS program to see; `out` has room for every entry. */
static void clean(char **out, char *const envp[]) {
    int k = 0;
    for (; envp && *envp; envp++) {
        char *lib;
        if (!strncmp(*envp, "BITTEN_LOADER=", 14)) continue;
        if (!strncmp(*envp, "LD_PRELOAD=", 11) && (lib = strstr(*envp, "/libbitten-exec.so"))) {
            char *rest = strchr(lib, ':'); /* what the user preloads follows it */
            if (rest) {
                static char others[PATH_MAX];
                snprintf(others, sizeof others, "LD_PRELOAD=%s", rest + 1);
                out[k++] = others;
            }
            continue;
        }
        out[k++] = *envp;
    }
    out[k] = NULL;
}
static int ours(const char *path) { return path && loader[0] && access(path, X_OK) == 0 && is_macho(path); }

/* The file execvp would run, or NULL. */
static const char *search(const char *file, char out[PATH_MAX]) {
    if (!file || !*file) return NULL;
    if (strchr(file, '/')) return file;
    const char *p = getenv("PATH");
    for (p = p ? p : "/bin:/usr/bin"; ; p++) {
        const char *end = strchrnul(p, ':');
        int n = snprintf(out, PATH_MAX, "%.*s%s%s", (int)(end - p), p, end > p ? "/" : "", file);
        if (n > 0 && n < PATH_MAX && access(out, X_OK) == 0) return out;
        if (!*end) return NULL;
        p = end;
    }
}

int execve(const char *path, char *const argv[], char *const envp[]) {
    if (!ours(path)) return REAL(execve)(path, argv, envp);
    int n = count(argv);
    char **a = alloca((size_t)(n + 6) * sizeof *a);
    char **e = alloca((size_t)(count(envp) + 1) * sizeof *e);
    wrap(a, path, argv, n);
    clean(e, envp);
    return REAL(execve)(loader, a, e);
}
int execv(const char *path, char *const argv[]) { return execve(path, argv, environ); }
int execvpe(const char *file, char *const argv[], char *const envp[]) {
    char buf[PATH_MAX];
    const char *p = search(file, buf);
    if (ours(p)) return execve(p, argv, envp);
    return REAL(execvpe)(file, argv, envp);
}
int execvp(const char *file, char *const argv[]) { return execvpe(file, argv, environ); }

/* The list forms: their arguments as an array, up to the NULL. */
#define COLLECT(first, argv, ap)                                              \
    va_list ap;                                                               \
    int n_ = 1;                                                               \
    va_start(ap, first);                                                      \
    while (va_arg(ap, char *)) n_++;                                          \
    va_end(ap);                                                               \
    char **argv = alloca((size_t)(n_ + 1) * sizeof *argv);                    \
    va_start(ap, first);                                                      \
    argv[0] = (char *)first;                                                  \
    for (int i_ = 1; i_ <= n_; i_++) argv[i_] = va_arg(ap, char *)
int execl(const char *path, const char *arg, ...) {
    COLLECT(arg, argv, ap);
    va_end(ap);
    return execve(path, argv, environ);
}
int execlp(const char *file, const char *arg, ...) {
    COLLECT(arg, argv, ap);
    va_end(ap);
    return execvpe(file, argv, environ);
}
int execle(const char *path, const char *arg, ...) {
    COLLECT(arg, argv, ap);
    char **envp = va_arg(ap, char **);
    va_end(ap);
    return execve(path, argv, envp);
}

int posix_spawn(pid_t *pid, const char *path, const posix_spawn_file_actions_t *fa, const posix_spawnattr_t *attr,
                char *const argv[], char *const envp[]) {
    if (!ours(path)) return REAL(posix_spawn)(pid, path, fa, attr, argv, envp);
    int n = count(argv);
    char **a = alloca((size_t)(n + 6) * sizeof *a);
    char **e = alloca((size_t)(count(envp) + 1) * sizeof *e);
    wrap(a, path, argv, n);
    clean(e, envp);
    return REAL(posix_spawn)(pid, loader, fa, attr, a, e);
}
int posix_spawnp(pid_t *pid, const char *file, const posix_spawn_file_actions_t *fa, const posix_spawnattr_t *attr,
                 char *const argv[], char *const envp[]) {
    char buf[PATH_MAX];
    const char *p = search(file, buf);
    if (ours(p)) return posix_spawn(pid, p, fa, attr, argv, envp);
    return REAL(posix_spawnp)(pid, file, fa, attr, argv, envp);
}
