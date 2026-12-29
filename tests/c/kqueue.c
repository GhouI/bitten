/* kqueue filters beyond sockets: user events, timers, process exit, pipes. */
#include "darwin.h"

struct timespec { long tv_sec, tv_nsec; };
struct kevent { unsigned long ident; short filter; unsigned short flags; uint32_t fflags; long data; void *udata; };
int kqueue(void), dup(int);
int kevent(int, const struct kevent *, int, struct kevent *, int, const struct timespec *);
int pipe(int[2]);
int close(int);
ssize_t write(int, const void *, size_t);
ssize_t read(int, void *, size_t);
int fork(void);
int waitpid(int, int *, int);
void _exit(int);
int usleep(unsigned);

#define EVFILT_READ (-1)
#define EVFILT_PROC (-5)
#define EVFILT_TIMER (-7)
#define EVFILT_USER (-10)
#define EV_ADD 1
#define EV_DELETE 2
#define EV_ONESHOT 0x10
#define EV_CLEAR 0x20
#define EV_EOF 0x8000
#define NOTE_TRIGGER 0x01000000
#define NOTE_EXIT 0x80000000u
#define ENOENT 2

int pthread_create(void **, const void *, void *(*)(void *), void *);
int pthread_join(void *, void **);
static volatile int stop;
static void *keep_busy(void *p) {
    struct kevent ch = {1, EVFILT_USER, EV_ADD, 0, 0, NULL};
    while (!stop) kevent(*(int *)p, &ch, 1, NULL, 0, NULL);
    return NULL;
}

int main(void) {
    int kq = kqueue();
    CHECK(kq >= 0);
    struct kevent ch, ev[4];
    struct timespec zero = {0, 0}, sec = {2, 0};

    /* nothing registered: a zero timeout returns immediately */
    CHECK(kevent(kq, NULL, 0, ev, 4, &zero) == 0);

    /* user event */
    ch = (struct kevent){42, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, (void *)0x1234};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    CHECK(kevent(kq, NULL, 0, ev, 4, &zero) == 0);
    ch = (struct kevent){42, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    CHECK(kevent(kq, NULL, 0, ev, 4, &sec) == 1);
    CHECK(ev[0].ident == 42 && ev[0].filter == EVFILT_USER && ev[0].udata == (void *)0x1234);
    CHECK(kevent(kq, NULL, 0, ev, 4, &zero) == 0); /* EV_CLEAR reset it */

    /* adding it again triggers it and changes its udata, but its flags stay as first registered */
    for (int i = 0; i < 3; i++) {
        unsigned short extra = i == 1 ? EV_ONESHOT : 0;
        ch = (struct kevent){42, EVFILT_USER, EV_ADD | extra, NOTE_TRIGGER, 0, (void *)(0x2000L + i)};
        CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
        CHECK(kevent(kq, NULL, 0, ev, 4, &sec) == 1);
        CHECK(ev[0].ident == 42 && ev[0].udata == (void *)(0x2000L + i));
        CHECK((ev[0].flags & (EV_CLEAR | EV_ONESHOT)) == EV_CLEAR);
        CHECK(kevent(kq, NULL, 0, ev, 4, &zero) == 0);
    }
    ch = (struct kevent){43, EVFILT_USER, EV_ADD, 0, 0, NULL};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    ch = (struct kevent){43, EVFILT_USER, EV_ADD | EV_CLEAR, NOTE_TRIGGER, 0, NULL};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    for (int i = 0; i < 2; i++) CHECK(kevent(kq, NULL, 0, ev, 4, &sec) == 1 && ev[0].ident == 43);
    ch = (struct kevent){43, EVFILT_USER, EV_DELETE, 0, 0, NULL};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0 && kevent(kq, NULL, 0, ev, 4, &zero) == 0);

    /* deleting an unknown event reports ENOENT */
    ch = (struct kevent){77, EVFILT_USER, EV_DELETE, 0, 0, NULL};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == -1 && errno == ENOENT);

    /* pipe readability, level-triggered, then EOF */
    int p[2];
    CHECK(pipe(p) == 0);
    ch = (struct kevent){p[0], EVFILT_READ, EV_ADD, 0, 0, (void *)7};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    CHECK(kevent(kq, NULL, 0, ev, 4, &zero) == 0);
    CHECK(write(p[1], "abc", 3) == 3);
    CHECK(kevent(kq, NULL, 0, ev, 4, &sec) == 1);
    CHECK(ev[0].ident == (unsigned long)p[0] && ev[0].filter == EVFILT_READ && ev[0].data == 3);
    CHECK(kevent(kq, NULL, 0, ev, 4, &sec) == 1); /* still readable */
    char buf[8];
    CHECK(read(p[0], buf, 8) == 3);
    CHECK(kevent(kq, NULL, 0, ev, 4, &zero) == 0);
    close(p[1]);
    CHECK(kevent(kq, NULL, 0, ev, 4, &sec) == 1);
    CHECK(ev[0].flags & EV_EOF);
    close(p[0]);
    CHECK(kevent(kq, NULL, 0, ev, 4, &zero) == 0);

    /* one-shot timer, 20 ms */
    ch = (struct kevent){1, EVFILT_TIMER, EV_ADD | EV_ONESHOT, 0, 20, NULL};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    CHECK(kevent(kq, NULL, 0, ev, 4, &sec) == 1);
    CHECK(ev[0].filter == EVFILT_TIMER && ev[0].ident == 1 && ev[0].data >= 1);

    /* process exit */
    int pid = fork();
    CHECK(pid >= 0);
    if (pid == 0) {
        usleep(30000);
        _exit(5);
    }
    ch = (struct kevent){pid, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    CHECK(kevent(kq, NULL, 0, ev, 4, &sec) == 1);
    CHECK(ev[0].filter == EVFILT_PROC && ev[0].ident == (unsigned long)pid && (ev[0].fflags & NOTE_EXIT));
    int st;
    CHECK(waitpid(pid, &st, 0) == pid && ((st >> 8) & 0xff) == 5);

    /* a duplicate is the same kqueue, and outlives the descriptor it came from */
    int first = kqueue(), second = dup(first);
    CHECK(first >= 0 && second >= 0);
    ch = (struct kevent){7, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, NULL};
    CHECK(kevent(first, &ch, 1, NULL, 0, NULL) == 0);
    CHECK(close(first) == 0 && kevent(first, NULL, 0, ev, 4, &zero) == -1);
    ch = (struct kevent){7, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL};
    CHECK(kevent(second, &ch, 1, NULL, 0, NULL) == 0 && kevent(second, NULL, 0, ev, 4, &sec) == 1 && ev[0].ident == 7);
    CHECK(close(second) == 0);

    /* a child forked while other threads use a kqueue: it has none, and may
     * close descriptors before it starts another program */
    void *threads[3];
    for (int i = 0; i < 3; i++) CHECK(pthread_create(&threads[i], NULL, keep_busy, &kq) == 0);
    for (int i = 0; i < 100; i++) {
        pid = fork();
        if (pid == 0) {
            close(0);
            _exit(kevent(kq, NULL, 0, ev, 4, &zero) == -1 && kqueue() >= 0 ? 0 : 1);
        }
        int waited = 0;
        while ((waited = waitpid(pid, &st, 1 /* WNOHANG */)) == 0) {
            static int turns;
            CHECK(turns++ < 20000);
            usleep(500);
        }
        CHECK(waited == pid && st == 0);
    }
    stop = 1;
    for (int i = 0; i < 3; i++) pthread_join(threads[i], NULL);

    CHECK(close(kq) == 0);
    puts("kqueue ok");
    return 0;
}
