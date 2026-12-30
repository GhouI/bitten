/* err(3): the program's name, the message and what the error means, on
 * standard error or a file of the program's; and the function that runs
 * before the program ends. With them, a few file calls macOS has. */
#include "darwin.h"
typedef __builtin_va_list va_list;
#define va_start __builtin_va_start
#define va_end __builtin_va_end

typedef struct FILE FILE;
FILE *open_memstream(char **, size_t *);
int fclose(FILE *), fflush(FILE *);
void err(int, const char *, ...), errc(int, int, const char *, ...), errx(int, const char *, ...);
void warn(const char *, ...), warnc(int, const char *, ...), warnx(const char *, ...);
void vwarn(const char *, va_list), vwarnc(int, const char *, va_list), vwarnx(const char *, va_list);
void verr(int, const char *, va_list), verrc(int, int, const char *, va_list), verrx(int, const char *, va_list);
void err_set_file(void *), err_set_exit(void (*)(int));
char *strerror(int);
char *strstr(const char *, const char *);
char *mkdtemp(char *);
int fork(void), waitpid(int, int *, int), pipe(int *), dup2(int, int);
void _exit(int) __attribute__((noreturn));
int open(const char *, int, ...), close(int), unlink(const char *), rmdir(const char *);
ssize_t read(int, void *, size_t), write(int, const void *, size_t);
int exchangedata(const char *, const char *, unsigned);
int mkfifoat(int, const char *, int), mknodat(int, const char *, int, int);
int pthread_getconcurrency(void), pthread_setconcurrency(int);
int mkfifo(const char *, int);

enum { NOENT = 2, INVAL = 22, AGAIN = 35, NOTSUP = 45 }; /* 35 and 45 mean other things on Linux */
static char *text;
static size_t size;
static FILE *to;
static int left_with;
static void leaving(int status) {
    if (write(2, "bye\n", 4) == 4) _exit(status + 1);
}

/* The one line written since last time, after the program's name. */
static int said(const char *message, int code) {
    static size_t start;
    char want[256];
    snprintf(want, sizeof want, ": %s%s%s\n", message, code && *message ? ": " : "", code ? strerror(code) : "");
    fflush(to);
    char *line = text + start, *found = strstr(line, ": ");
    int same = found && found > line && !strcmp(found, want);
    start = size;
    return same;
}
static void with_list(int which, const char *format, ...) {
    va_list list;
    va_start(list, format);
    if (which == 0) vwarn(format, list);
    else if (which == 1) vwarnc(NOTSUP, format, list);
    else if (which == 2) vwarnx(format, list);
    else if (which == 3) verr(10, format, list);
    else if (which == 4) verrc(20, NOTSUP, format, list);
    else verrx(30, format, list);
    va_end(list);
}
/* What a child that ends itself writes, and its status. */
static const char *ending(int which, int hook) {
    static char got[256];
    int ends[2], status = 0;
    if (pipe(ends)) return "";
    int child = fork();
    if (!child) {
        dup2(ends[1], 2);
        err_set_file(0);
        if (hook) err_set_exit(leaving);
        errno = AGAIN;
        if (which == 0) err(10, "no %s", "luck");
        else if (which == 1) errc(20, NOTSUP, "no %s", "luck");
        else if (which == 2) errx(30, "no %s", "luck");
        else with_list(which, "no %s", "luck");
        _exit(99);
    }
    close(ends[1]);
    size_t n = 0;
    ssize_t r;
    while (n < sizeof got - 1 && (r = read(ends[0], got + n, sizeof got - 1 - n)) > 0) n += (size_t)r;
    got[n] = 0;
    close(ends[0]);
    waitpid(child, &status, 0);
    left_with = status >> 8;
    const char *message = strstr(got, ": ");
    return message ? message + 2 : "";
}

int main(void) {
    char want[256];
    CHECK((to = open_memstream(&text, &size)));
    err_set_file(to);
    errno = AGAIN;
    warn("file %d", 7);
    CHECK(said("file 7", AGAIN));
    errno = AGAIN;
    warn(0);
    CHECK(said("", AGAIN));
    warnc(NOTSUP, "swap");
    CHECK(said("swap", NOTSUP));
    warnx("only %s", "this");
    CHECK(said("only this", 0));
    errno = AGAIN;
    with_list(0, "a %d", 1);
    CHECK(said("a 1", AGAIN));
    with_list(1, "b %d", 2);
    CHECK(said("b 2", NOTSUP));
    with_list(2, "c %d", 3);
    CHECK(said("c 3", 0));

    for (int which = 0; which < 6; which++) {
        int kind = which % 3, code = kind == 0 ? AGAIN : NOTSUP;
        snprintf(want, sizeof want, kind == 2 ? "no luck\n" : "no luck: %s\n", strerror(code));
        CHECK(!strcmp(ending(which, 0), want) && left_with == (kind + 1) * 10);
    }
    snprintf(want, sizeof want, "no luck: %s\nbye\n", strerror(AGAIN));
    CHECK(!strcmp(ending(0, 1), want) && left_with == 11);

    char dir[] = "/tmp/bitten-errXXXXXX", a[64], b[64];
    CHECK(mkdtemp(dir));
    snprintf(a, sizeof a, "%s/a", dir);
    snprintf(b, sizeof b, "%s/b", dir);
    int fd = open(dir, 0);
    CHECK(fd >= 0 && mkfifoat(fd, "a", 0600) == 0 && mkfifoat(fd, "a", 0600) == -1 && errno == 17);
    CHECK(mknodat(fd, "b", 0010000 | 0600, 0) == 0 && mkfifo(b, 0600) == -1 && errno == 17);
    CHECK(exchangedata(a, b, 0) == -1 && errno == INVAL); /* not regular files */
    CHECK(unlink(a) == 0 && unlink(b) == 0);
    CHECK(exchangedata(a, b, 0) == -1 && errno == NOENT);
    CHECK(close(open(a, 0x200 | 1, 0600)) == 0 && close(open(b, 0x200 | 1, 0600)) == 0);
    CHECK(exchangedata(a, a, 0) == -1 && errno == INVAL);
    CHECK(exchangedata(a, b, 0) == -1 && errno == NOTSUP); /* as on APFS */
    CHECK(unlink(a) == 0 && unlink(b) == 0 && close(fd) == 0 && rmdir(dir) == 0);

    CHECK(pthread_getconcurrency() == 0 && pthread_setconcurrency(3) == 0 && pthread_getconcurrency() == 3);
    CHECK(pthread_setconcurrency(-1) == INVAL);
    puts("err messages ok");
    return 0;
}
