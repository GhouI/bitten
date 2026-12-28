/* System calls and C library calls that few programs make. */
#include "darwin.h"

long syscall(int, ...);
int getpid(void), pipe(int *), close(int), socket(int, int, int), bind(int, const void *, unsigned), listen(int, int), accept(int, void *, unsigned *);
int getsockname(int, void *, unsigned *), connectx(int, const void *, unsigned, unsigned, const void *, unsigned, size_t *, unsigned *);
int disconnectx(int, unsigned, unsigned), pthread_threadid_np(void *, uint64_t *);
ssize_t read(int, void *, size_t), write(int, const void *, size_t);
void qsort_b(void *, size_t, size_t, int (^)(const void *, const void *));
unsigned char *CC_MD4(const void *, unsigned, unsigned char *);
int CC_MD4_Init(void *), CC_MD4_Update(void *, const void *, unsigned), CC_MD4_Final(unsigned char *, void *);
char *crypt(const char *, const char *), *initstate(unsigned, char *, size_t), *setstate(const char *);
long random(void);
int siginterrupt(int, int), sigaction(int, const void *, void *), raise(int);
void *signal(int, void (*)(int));
unsigned alarm(unsigned);
int proc_get_wakemon_params(int, int *, int *), quotactl(const char *, int, int, void *);
int pselect(int, void *, void *, void *, const void *, const unsigned *) __asm("_pselect$1050");
int DNSServiceBrowse(void **, unsigned, unsigned, const char *, const char *, void *, void *), DNSServiceRefSockFD(void *);
char *getsectdatafromheader_64(const void *, const char *, const char *, uint64_t *);
extern const char _mh_execute_header[];
int tcflow(int, int), sethostname(const char *, int), getdomainname(char *, int), isascii(int);
char *gets(char *);
void *freopen(const char *, const char *, void *);
extern void *__stdinp;
int unlink(const char *), mkstemp(char *);

static void nothing(int s) { (void)s; }

int main(void) {
    int fds[2];
    char buf[64];
    uint64_t tid;
    CHECK(syscall(20) == getpid() && !pthread_threadid_np(NULL, &tid) && (uint64_t)syscall(372) == tid);
    CHECK(!pipe(fds) && syscall(4, fds[1], "abc", 3L) == 3 && syscall(3, fds[0], buf, 64L) == 3 && !memcmp(buf, "abc", 3));
    CHECK(syscall(6, -1) == -1 && errno == 9 && syscall(9999) == -1 && errno == 78);

    int v[] = {5, 1, 4, 2, 3};
    __block int calls = 0;
    qsort_b(v, 5, sizeof *v, ^(const void *a, const void *b) { calls++; return *(const int *)b - *(const int *)a; });
    for (int i = 0; i < 5; i++) CHECK(v[i] == 5 - i);
    CHECK(calls > 3);

    static const struct { const char *text; unsigned char digest[4]; } md4[] = { /* RFC 1320 */
        {"", {0x31, 0xd6, 0xcf, 0xe0}}, {"abc", {0xa4, 0x48, 0x01, 0x7a}},
        {"12345678901234567890123456789012345678901234567890123456789012345678901234567890", {0xe3, 0x3b, 0x4d, 0xdc}}};
    unsigned char digest[16], context[92];
    for (int i = 0; i < 3; i++) {
        CC_MD4(md4[i].text, (unsigned)strlen(md4[i].text), digest);
        CHECK(!memcmp(digest, md4[i].digest, 4));
    }
    CHECK(CC_MD4_Init(context) == 1 && CC_MD4_Update(context, md4[2].text, 33) == 1);
    CHECK(CC_MD4_Update(context, md4[2].text + 33, 47) == 1 && CC_MD4_Final(digest, context) == 1 && !memcmp(digest, md4[2].digest, 4));

    char *hash = crypt("password", "ab");
    CHECK(hash && !strcmp(hash, "abJnggxhB/yWI"));

    char state[128], *old = initstate(1, state, sizeof state);
    long first = random();
    random();
    CHECK(old && initstate(1, state, sizeof state) && random() == first && setstate(old) == state);

    /* one address: length, family, port, 127.0.0.1 */
    unsigned char at[16] = {16, 2, 0, 0, 127, 0, 0, 1};
    unsigned size = sizeof at;
    int server = socket(2, 1, 0), client = socket(2, 1, 0);
    CHECK(!bind(server, at, 16) && !listen(server, 1) && !getsockname(server, at, &size));
    struct { unsigned interface; const void *from; unsigned from_length; const void *to; unsigned to_length; } ends = {0, NULL, 0, at, 16};
    struct { const void *base; size_t length; } parts[] = {{"he", 2}, {"llo", 3}};
    size_t sent = 99;
    CHECK(!connectx(client, &ends, 0, 0, parts, 2, &sent, NULL) && sent == 5);
    int peer = accept(server, NULL, NULL);
    CHECK(read(peer, buf, 64) == 5 && !memcmp(buf, "hello", 5));
    CHECK(!disconnectx(client, 0, 0) && read(peer, buf, 64) == 0);
    CHECK(connectx(client, NULL, 0, 0, NULL, 0, NULL, NULL) == -1 && errno == 22);

    /* A call goes on after a signal unless the signal is to interrupt. */
    struct { void *handler; unsigned mask; int flags; } action;
    signal(14, nothing);
    CHECK(!siginterrupt(14, 1) && !sigaction(14, NULL, &action) && !(action.flags & 2));
    alarm(1);
    CHECK(read(fds[0], buf, 1) == -1 && errno == 4);
    CHECK(!siginterrupt(14, 0) && !sigaction(14, NULL, &action) && (action.flags & 2));
    unsigned bits[32] = {1u << fds[0]}, none = 0;
    long soon[2] = {0, 1000000};
    CHECK(pselect(fds[0] + 1, bits, NULL, NULL, soon, &none) == 0 && write(fds[1], "x", 1) == 1);
    bits[0] = 1u << fds[0];
    CHECK(pselect(fds[0] + 1, bits, NULL, NULL, soon, NULL) == 1 && bits[0] == 1u << fds[0]);

    int rate, flags;
    CHECK(!proc_get_wakemon_params(getpid(), &rate, &flags) && flags == 2);
    CHECK(quotactl("/tmp", 0, 0, buf) == -1 && errno == 45 && quotactl("/none", 0, 0, buf) == -1 && errno == 2);
    void *service = buf;
    CHECK(DNSServiceBrowse(&service, 0, 0, "_x._tcp", NULL, nothing, NULL) == -65563 && !service && DNSServiceRefSockFD(service) == -1);
    uint64_t length;
    CHECK(getsectdatafromheader_64(_mh_execute_header, "__TEXT", "__text", &length) && length > 100);
    CHECK(!getsectdatafromheader_64(_mh_execute_header, "__TEXT", "__none", &length) && length == 0);
    CHECK(tcflow(fds[0], 1) == -1 && errno == 25 && tcflow(fds[0], 9) == -1 && errno == 22);
    CHECK(!getdomainname(buf, sizeof buf) && isascii('a') && !isascii(200));

    char path[] = "/tmp/gets.XXXXXX";
    int fd = mkstemp(path);
    CHECK(write(fd, "one\n\nlast", 9) == 9 && freopen(path, "r", __stdinp));
    CHECK(gets(buf) && !strcmp(buf, "one") && gets(buf) && !*buf && gets(buf) && !strcmp(buf, "last") && !gets(buf));
    unlink(path);
    return 0;
}
