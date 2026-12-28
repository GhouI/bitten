/* What language runtimes (the Java virtual machine, Chez Scheme) ask of the
 * system: load, boot time, thread times, terminal descriptions, the main
 * stack's guard pages, signals through kqueue, and the proxy settings. */
#include "darwin.h"

void *fopen(const char *, const char *);
int fputs(const char *, void *), fclose(void *);
struct timespec { long sec, nsec; };

int getloadavg(double *, int), lockf(int, int, long), getpeereid(int, unsigned *, unsigned *);
int socketpair(int, int, int, int *), open(const char *, int, ...), close(int), mkstemp(char *), unlink(const char *);
int mprotect(void *, size_t, int), setenv(const char *, const char *, int), unsetenv(const char *);
int dup(int), dup2(int, int), pipe(int *), getpid(void), kill(int, int);
ssize_t read(int, void *, size_t);
void *pthread_self(void), *pthread_get_stackaddr_np(void *);
size_t pthread_get_stacksize_np(void *);
int pthread_attr_init(void *), pthread_attr_getguardsize(void *, size_t *);
unsigned mach_thread_self(void);
int thread_info(unsigned, int, int *, unsigned *);
int strcoll_l(const char *, const char *, void *), ___toupper_l(int, void *), ___tolower_l(int, void *);
const unsigned *_NSGetMachExecuteHeader(void);
struct utmpx { char user[256], id[4], line[32]; int pid; short type; long sec; int usec; char host[256]; unsigned pad[16]; };
void setutxent(void), endutxent(void);
struct utmpx *getutxent(void);
int setupterm(const char *, int, int *), tigetnum(const char *), tputs(const char *, int, int (*)(int));
char *tigetstr(const char *);
extern void *cur_term;
struct kevent { unsigned long ident; short filter; unsigned short flags; unsigned fflags; long data; void *udata; };
int kqueue(void), kevent(int, const struct kevent *, int, struct kevent *, int, const struct timespec *);
void (*signal(int, void (*)(int)))(int);
const void *SCDynamicStoreCopyProxies(const void *), *CFDictionaryGetValue(const void *, const void *);
const void *CFStringCreateWithCString(const void *, const char *, unsigned), *CFURLCreateWithString(const void *, const void *, const void *);
const void *CFNetworkCopyProxiesForURL(const void *, const void *), *CFArrayGetValueAtIndex(const void *, long);
unsigned char CFEqual(const void *, const void *), CFNumberGetValue(const void *, long, void *);
extern const void *kSCPropNetProxiesHTTPProxy, *kSCPropNetProxiesHTTPPort, *kSCPropNetProxiesSOCKSProxy;
extern const void *kCFProxyTypeKey, *kCFProxyTypeHTTP, *kCFProxyTypeNone, *kCFProxyHostNameKey,
    *kCFProxyUsernameKey, *kCFProxyPasswordKey, *kSCPropNetProxiesHTTPSProxy;

static int put_count;
static int put(int c) { (void)c; return ++put_count; }
static int handled;
static void on_signal(int n) { handled = n; }

static volatile int source_fired;
static void on_source(void *context) { (void)context; source_fired++; }
int sigprocmask(int, const unsigned *, unsigned *), usleep(unsigned);
extern const char _dispatch_source_type_signal;
void *dispatch_source_create(const void *, unsigned long, unsigned long, void *), *dispatch_get_global_queue(long, unsigned long);
void dispatch_source_set_event_handler_f(void *, void (*)(void *)), dispatch_resume(void *), dispatch_source_cancel(void *);

static const void *text(const char *s) { return CFStringCreateWithCString(NULL, s, 0x08000100); }
static const void *proxy_for(const char *url, const void *settings) {
    return CFArrayGetValueAtIndex(CFNetworkCopyProxiesForURL(CFURLCreateWithString(NULL, text(url), NULL), settings), 0);
}

int main(void) {
    double load[3] = {-1, -1, -1};
    CHECK(getloadavg(load, 3) == 3 && load[0] >= 0 && load[2] >= 0);
    CHECK(_NSGetMachExecuteHeader()[0] == 0xfeedfacf);

    char name[] = "/tmp/bitten-lockf-XXXXXX";
    int fd = mkstemp(name);
    CHECK(fd >= 0 && lockf(fd, 1, 0) == 0 && lockf(fd, 0, 0) == 0);
    close(fd);
    unlink(name);

    int pair[2];
    unsigned uid = 77777, gid = 77777;
    CHECK(socketpair(1, 1, 0, pair) == 0 && getpeereid(pair[0], &uid, &gid) == 0 && uid != 77777 && gid != 77777);

    CHECK(strcoll_l("a", "b", NULL) < 0 && ___toupper_l('a', NULL) == 'A' && ___tolower_l('A', NULL) == 'a');

    setutxent();
    struct utmpx *u = getutxent();
    CHECK(u && u->type == 2 && u->sec > 1000000000);
    endutxent();

    int info[16];
    unsigned count = 10;
    CHECK(thread_info(mach_thread_self(), 3, info, &count) == 0 && count == 10 && info[6] == 1);
    count = 2;
    CHECK(thread_info(mach_thread_self(), 3, info, &count) == 4);

    size_t guard = 0;
    char attr[64];
    CHECK(pthread_attr_init(attr) == 0 && pthread_attr_getguardsize(attr, &guard) == 0 && guard > 0);

    /* the far end of the main thread's stack can be protected */
    char *top = pthread_get_stackaddr_np(pthread_self());
    char *end = top - pthread_get_stacksize_np(pthread_self());
    CHECK(top - end >= 8 << 20 && mprotect(end, 16384, 0) == 0 && mprotect(end, 16384, 3) == 0);

    /* the console is standard error */
    int p[2], saved = dup(2);
    char got[8] = "";
    CHECK(pipe(p) == 0 && dup2(p[1], 2) == 2);
    void *console = fopen("/dev/console", "w");
    CHECK(console && fputs("hello", console) >= 0 && fclose(console) == 0);
    dup2(saved, 2);
    CHECK(read(p[0], got, 5) == 5 && !strcmp(got, "hello"));

    int error = 9;
    if (setupterm("xterm", 1, &error) == 0) {      /* the host may have no terminfo */
        CHECK(error == 1 && cur_term && tigetnum("cols") == 80);
        CHECK(tputs(tigetstr("clear"), 1, put) == 0 && put_count > 3);
    }

    /* signals: seen by kqueue whether handled, ignored or ignored by default */
    int kq = kqueue();
    struct timespec sec = {1, 0}, zero = {0, 0};
    struct kevent ch = {30, -6, 1, 0, 0, (void *)7}, ev;    /* SIGUSR1, EVFILT_SIGNAL, EV_ADD */
    signal(30, on_signal);
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    CHECK(kill(getpid(), 30) == 0 && kill(getpid(), 30) == 0);
    CHECK(kevent(kq, NULL, 0, &ev, 1, &sec) == 1);
    CHECK(ev.ident == 30 && ev.filter == -6 && ev.data == 2 && ev.udata == (void *)7 && handled == 30);
    CHECK(kevent(kq, NULL, 0, &ev, 1, &zero) == 0);
    signal(30, (void (*)(int))1);
    CHECK(kill(getpid(), 30) == 0 && kevent(kq, NULL, 0, &ev, 1, &sec) == 1 && ev.data == 1);
    ch = (struct kevent){20, -6, 1, 0, 0, NULL};             /* SIGCHLD */
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    CHECK(kill(getpid(), 20) == 0 && kevent(kq, NULL, 0, &ev, 1, &sec) == 1 && ev.ident == 20);
    ch = (struct kevent){30, -6, 2, 0, 0, NULL};             /* EV_DELETE */
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0 && kill(getpid(), 30) == 0);
    CHECK(kevent(kq, NULL, 0, &ev, 1, &zero) == 0);

    /* disabled: counted, and reported once enabled */
    ch = (struct kevent){30, -6, 1 | 8, 0, 0, NULL};         /* EV_ADD | EV_DISABLE */
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0 && kill(getpid(), 30) == 0);
    CHECK(kevent(kq, NULL, 0, &ev, 1, &zero) == 0);
    ch = (struct kevent){30, -6, 4, 0, 0, NULL};             /* EV_ENABLE */
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0 && kevent(kq, NULL, 0, &ev, 1, &sec) == 1 && ev.data == 1);
    /* blocked: reported when it is sent, and not again when it is delivered */
    unsigned set = 1u << 29;
    handled = 0;
    signal(30, on_signal);
    CHECK(sigprocmask(1, &set, NULL) == 0 && kill(getpid(), 30) == 0);
    CHECK(kevent(kq, NULL, 0, &ev, 1, &sec) == 1 && ev.ident == 30 && ev.data == 1 && handled == 0);
    CHECK(sigprocmask(2, &set, NULL) == 0 && handled == 30);
    CHECK(kevent(kq, NULL, 0, &ev, 1, &zero) == 0);
    CHECK(kill(getpid(), 30) == 0 && kevent(kq, NULL, 0, &ev, 1, &sec) == 1 && ev.data == 1);
    /* next to a dispatch source for the same signal, and after it is gone */
    signal(30, (void (*)(int))1);
    void *source = dispatch_source_create(&_dispatch_source_type_signal, 30, 0, dispatch_get_global_queue(0, 0));
    dispatch_source_set_event_handler_f(source, on_source);
    dispatch_resume(source);
    usleep(50000);
    ch = (struct kevent){31, -6, 1, 0, 0, NULL};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    ch = (struct kevent){30, -6, 2, 0, 0, NULL};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0);
    ch = (struct kevent){30, -6, 1, 0, 0, NULL};
    CHECK(kevent(kq, &ch, 1, NULL, 0, NULL) == 0 && kill(getpid(), 30) == 0);
    CHECK(kevent(kq, NULL, 0, &ev, 1, &sec) == 1 && ev.ident == 30);
    for (int i = 0; i < 100 && !source_fired; i++) usleep(10000);
    CHECK(source_fired == 1);
    dispatch_source_cancel(source);
    usleep(50000);
    CHECK(kill(getpid(), 30) == 0 && kevent(kq, NULL, 0, &ev, 1, &sec) == 1 && ev.ident == 30);

    setenv("http_proxy", "http://user:p%40w@proxy.example:3128/", 1);
    setenv("no_proxy", ".internal.example,localhost", 1);
    unsetenv("all_proxy");
    unsetenv("ALL_PROXY");
    const void *settings = SCDynamicStoreCopyProxies(NULL);
    int port = 0;
    CHECK(CFEqual(CFDictionaryGetValue(settings, kSCPropNetProxiesHTTPProxy), text("proxy.example")));
    CHECK(CFNumberGetValue(CFDictionaryGetValue(settings, kSCPropNetProxiesHTTPPort), 9, &port) && port == 3128);
    CHECK(!CFDictionaryGetValue(settings, kSCPropNetProxiesSOCKSProxy));
    const void *proxy = proxy_for("http://www.example/x", settings);
    CHECK(CFEqual(CFDictionaryGetValue(proxy, kCFProxyTypeKey), kCFProxyTypeHTTP));
    CHECK(CFEqual(CFDictionaryGetValue(proxy, kCFProxyHostNameKey), text("proxy.example")));
    CHECK(CFEqual(CFDictionaryGetValue(proxy, kCFProxyUsernameKey), text("user")));
    CHECK(CFEqual(CFDictionaryGetValue(proxy, kCFProxyPasswordKey), text("p@w")));
    CHECK(CFEqual(CFDictionaryGetValue(proxy_for("http://a.internal.example/", settings), kCFProxyTypeKey), kCFProxyTypeNone));
    unsetenv("https_proxy");
    unsetenv("HTTPS_PROXY");
    setenv("all_proxy", "http://every.example:8080", 1);     /* for what has no proxy of its own */
    settings = SCDynamicStoreCopyProxies(NULL);
    CHECK(CFEqual(CFDictionaryGetValue(settings, kSCPropNetProxiesHTTPSProxy), text("every.example")));
    CHECK(CFEqual(CFDictionaryGetValue(settings, kSCPropNetProxiesHTTPProxy), text("proxy.example")));
    puts("runtime support ok");
    return 0;
}
