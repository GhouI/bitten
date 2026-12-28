/* Named semaphores, fork handlers, contexts, nftw, copyfile and the
 * locale-taking parsers, with Darwin's types and constants. */
#include "darwin.h"

typedef struct sem sem_t;
sem_t *sem_open(const char *, int, ...);
int sem_close(sem_t *), sem_unlink(const char *), sem_post(sem_t *), sem_wait(sem_t *), sem_trywait(sem_t *);
int sem_init(sem_t *, int, unsigned);
int pthread_atfork(void (*)(void), void (*)(void), void (*)(void));
int fork(void), waitpid(int, int *, int), getpid(void);
void _exit(int) __attribute__((noreturn));
double strtod(const char *, char **);
long strtol(const char *, char **, int);
double strtod_l(const char *, char **, void *);
unsigned long long strtoull_l(const char *, char **, int, void *);
int swprintf(int *, size_t, const int *, ...);
char *strnstr(const char *, const char *, size_t);
char *mktemp(char *);
int mkdir(const char *, int), unlink(const char *), rmdir(const char *), symlink(const char *, const char *);
int open(const char *, int, ...), close(int);
ssize_t read(int, void *, size_t), write(int, const void *, size_t);
int fcopyfile(int, int, void *, unsigned);
const char *querylocale(int, void *);
int notify_register_file_descriptor(const char *, int *, int, int *), notify_cancel(int);
int copyfile(const char *, const char *, void *, unsigned);
int nftw(const char *, int (*)(const char *, const void *, int, void *), int, int) __asm("_nftw$INODE64");
extern const char *const sys_errlist[];
extern const int sys_nerr;
void *hash_create(int);
void *hash_search(void *, const char *, void *, void (*)(void *));

struct ucontext {
    int onstack; unsigned mask;
    struct { void *sp; size_t size; int flags; } stack;
    struct ucontext *link;
    size_t mcsize;
    void *mcontext;
    char data[768];
};
int getcontext(struct ucontext *), setcontext(const struct ucontext *), swapcontext(struct ucontext *, const struct ucontext *);
void makecontext(struct ucontext *, void (*)(void), int, ...);

static int prepared, in_parent, in_child;
static void prepare(void) { prepared++; }
static void parent(void) { in_parent++; }
static void child(void) { in_child++; }

static struct ucontext caller, coroutine;
static int trace;
static void body(int a, int b) {
    trace = a * 10 + b;
    swapcontext(&coroutine, &caller);
    trace++;
}

static int files, dirs, dirs_after, links;
static int visit(const char *path, const void *st, int kind, void *ftw) {
    (void)path; (void)ftw;
    unsigned mode = *(const uint16_t *)((const char *)st + 4);
    if (kind == 0) { files++; CHECK((mode & 0170000) == 0100000); }
    if (kind == 1) dirs++;
    if (kind == 3) dirs_after++;
    if (kind == 5) { links++; CHECK((mode & 0170000) == 0120000); }
    return 0;
}

int main(void) {
    char name[32];
    snprintf(name, sizeof name, "/bt%d", getpid());
    CHECK(sem_open(name, 0) == (sem_t *)-1 && errno == 2);
    sem_t *s = sem_open(name, 0x200 | 0x800, 0600, 1);
    CHECK(s != (sem_t *)-1);
    CHECK(sem_wait(s) == 0);
    CHECK(sem_trywait(s) == -1 && errno == 35); /* EAGAIN */
    CHECK(sem_post(s) == 0 && sem_trywait(s) == 0);
    CHECK(sem_close(s) == 0 && sem_unlink(name) == 0);
    CHECK(sem_init(s, 0, 1) == -1 && errno == 78);

    CHECK(pthread_atfork(prepare, parent, child) == 0);
    int pid = fork(), status = -1;
    if (!pid) _exit(prepared == 1 && in_child == 1 && !in_parent ? 0 : 1);
    CHECK(waitpid(pid, &status, 0) == pid && status == 0);
    CHECK(prepared == 1 && in_parent == 1 && !in_child);

    static char stack[65536];
    CHECK(getcontext(&coroutine) == 0);
    coroutine.stack.sp = stack;
    coroutine.stack.size = sizeof stack;
    coroutine.link = &caller;
    makecontext(&coroutine, (void (*)(void))body, 2, 4, 2);
    CHECK(swapcontext(&caller, &coroutine) == 0 && trace == 42);
    CHECK(swapcontext(&caller, &coroutine) == 0 && trace == 43); /* back through link */
    static volatile int again;
    CHECK(getcontext(&caller) == 0);
    if (!again) { again = 1; setcontext(&caller); }
    CHECK(again == 1);

    char *end;
    CHECK(strtod_l("2.5x", &end, NULL) == 2.5 && *end == 'x');
    CHECK(strtod_l("2.5", NULL, (void *)-1) == 2.5 && querylocale(2, (void *)-1) && querylocale(2, NULL));
    int first, second, reuse;
    CHECK(notify_register_file_descriptor("a", &first, 0, &reuse) == 0 && notify_cancel(reuse) == 0 && close(first) == 0);
    for (int i = 0; i < 2000; i++) {
        CHECK(notify_register_file_descriptor("a", &second, 0, &reuse) == 0);
        CHECK(notify_cancel(reuse) == 0 && close(second) == 0 && second == first);
    }
    CHECK(strtoull_l("ff", NULL, 16, NULL) == 255);
    errno = 0;
    CHECK(strtol("99999999999999999999", NULL, 10) == 0x7fffffffffffffff && errno == 34); /* ERANGE */
    errno = 0;
    CHECK(strtod("1e999", NULL) > 1e308 && errno == 34);
    errno = 0;
    CHECK(strtol("12", NULL, 10) == 12 && errno == 0);
    int wide[16];
    static const int format[] = {'%', 'd', '!', 0};
    CHECK(swprintf(wide, 16, format, 12) == 3 && wide[0] == '1' && wide[2] == '!');
    CHECK(strnstr("hello world", "world", 11) && !strnstr("hello world", "world", 8));
    CHECK(sys_nerr == 107 && strlen(sys_errlist[35]) > 0);
    void *table = hash_create(8);
    CHECK(!hash_search(table, "k", NULL, NULL));
    CHECK(hash_search(table, "k", "v", NULL) && !strcmp(hash_search(table, "k", NULL, NULL), "v"));

    char dir[] = "/tmp/bittenXXXXXX", a[64], b[64], l[64];
    CHECK(mktemp(dir) == dir && strcmp(dir, "/tmp/bittenXXXXXX"));
    CHECK(mkdir(dir, 0700) == 0);
    snprintf(a, sizeof a, "%s/a", dir);
    snprintf(b, sizeof b, "%s/b", dir);
    snprintf(l, sizeof l, "%s/l", dir);
    int fd = open(a, 0x200 | 1, 0640);
    CHECK(fd >= 0 && write(fd, "data", 4) == 4 && close(fd) == 0);
    CHECK(copyfile(a, b, NULL, 0xf) == 0);
    CHECK(copyfile(a, b, NULL, 0xf | 1 << 17) == -1 && errno == 17);
    CHECK(copyfile(a, a, NULL, 0xf) == -1 && copyfile(a, a, NULL, 0xf | 1 << 21) == -1); /* onto itself */
    int same = open(a, 0), out = open(a, 1);
    CHECK(fcopyfile(same, out, NULL, 8) == -1 && close(same) == 0 && close(out) == 0);
    char buf[8];
    fd = open(a, 0);
    CHECK(fd >= 0 && read(fd, buf, 8) == 4 && close(fd) == 0);
    fd = open(b, 0);
    CHECK(fd >= 0 && read(fd, buf, 8) == 4 && !memcmp(buf, "data", 4) && close(fd) == 0);
    CHECK(symlink("a", l) == 0);
    CHECK(nftw(dir, visit, 8, 1 | 4) == 0); /* FTW_PHYS | FTW_DEPTH */
    CHECK(files == 2 && dirs == 0 && dirs_after == 1 && links == 1);
    CHECK(unlink(a) == 0 && unlink(b) == 0 && unlink(l) == 0 && rmdir(dir) == 0);
    puts("posix_ext ok");
    return 0;
}
