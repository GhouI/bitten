// A program that ends itself leaves word of it: abort() writes a crash
// report to its home, and BITTEN_EXIT_REPORT says who called exit. A crash
// report shows the callers of a Swift async function too.
#include <darwin.h>

extern int fork(void), execv(const char *, char *const *), waitpid(int, int *, int), pipe(int *), dup2(int, int);
extern int setenv(const char *, const char *, int), unsetenv(const char *), close(int), open(const char *, int, ...);
extern char *mkdtemp(char *), *strstr(const char *, const char *);
extern ssize_t read(int, void *, size_t);
extern void _exit(int), abort(void);

static char said[4096];
static int run(const char *self, const char *how, int *pid) {
    int fds[2], st = -1;
    CHECK(pipe(fds) == 0);
    if ((*pid = fork()) == 0) {
        dup2(fds[1], 2);
        char *argv[] = {(char *)self, (char *)how, 0};
        execv(self, argv);
        _exit(100);
    }
    close(fds[1]);
    size_t n = 0;
    for (ssize_t r; n < sizeof said - 1 && (r = read(fds[0], said + n, sizeof said - 1 - n)) > 0;) n += (size_t)r;
    said[n] = 0;
    close(fds[0]);
    CHECK(waitpid(*pid, &st, 0) == *pid);
    return st;
}

__attribute__((noinline)) static void leave(const char *how) {
    if (!strcmp(how, "abort")) abort();
    if (!strcmp(how, "exit")) exit(4);
    /* as after an async function's first instruction: rbp is marked */
    if (!strcmp(how, "marked")) __asm__ volatile("btsq $60, %rbp\n movl %eax, 0x10");
    _exit(5);
}

int main(int argc, char **argv) {
    if (argc > 1) leave(argv[1]);
    char home[] = "/tmp/crash_reports.XXXXXX", path[512];
    CHECK(mkdtemp(home));
    setenv("HOME", home, 1);
    unsetenv("BITTEN_CRASH_REPORT");
    int pid;
    CHECK((run(argv[0], "abort", &pid) & 0x7f) == 6);
    CHECK(!said[0]);
    snprintf(path, sizeof path, "%s/Library/Logs/DiagnosticReports/crash_reports-%d.crash", home, pid);
    int fd = open(path, 0);
    CHECK(fd >= 0);
    ssize_t n = read(fd, said, sizeof said - 1);
    CHECK(n > 0);
    said[n] = 0;
    CHECK(strstr(said, "SIGABRT") && strstr(said, "crash_reports + 0x"));
    close(fd);

    CHECK((run(argv[0], "marked", &pid) & 0x7f) == 11);
    snprintf(path, sizeof path, "%s/Library/Logs/DiagnosticReports/crash_reports-%d.crash", home, pid);
    CHECK((fd = open(path, 0)) >= 0);
    CHECK((n = read(fd, said, sizeof said - 1)) > 0);
    said[n] = 0;
    CHECK(strstr(said, "SIGSEGV"));
    const char *caller = strstr(said, "#2 ");
    CHECK(caller && strstr(caller, "crash_reports + 0x"));

    CHECK(run(argv[0], "exit", &pid) >> 8 == 4 && !said[0]);
    setenv("BITTEN_EXIT_REPORT", "1", 1);
    CHECK(run(argv[0], "exit", &pid) >> 8 == 4);
    CHECK(strstr(said, "exits with status 4") && strstr(said, "crash_reports + 0x"));
    CHECK(run(argv[0], "_exit", &pid) >> 8 == 5);
    CHECK(strstr(said, "exits with status 5"));
    puts("ok");
    return 0;
}
