/* libresolv over the host's: the state's fields are where <resolv.h> puts
 * them, _res is filled, servers can be read and set, and a query built,
 * sent and searched for reaches a server of our own. */
#include "darwin.h"

int res_9_init(void);
int res_9_ninit(void *);
void res_9_ndestroy(void *);
int res_9_getservers(void *, void *, int);
void res_9_setservers(void *, const void *, int);
int res_9_nmkquery(void *, int, const char *, int, int, const unsigned char *, int, const unsigned char *, unsigned char *, int);
int res_9_nsend(void *, const unsigned char *, int, unsigned char *, int);
int res_9_nquery(void *, const char *, int, int, unsigned char *, int);
int socket(int, int, int);
int bind(int, const void *, uint32_t);
int getsockname(int, void *, uint32_t *);
ssize_t recvfrom(int, void *, size_t, int, void *, uint32_t *);
ssize_t sendto(int, const void *, size_t, int, const void *, uint32_t);
int close(int);
typedef struct _opaque_pthread_t *pthread_t;
int pthread_create(pthread_t *, const void *, void *(*)(void *), void *);
int pthread_join(pthread_t, void **);

struct in { uint8_t len, family; uint16_t port; uint32_t addr; uint8_t zero[8]; };
union server { struct in in; char space[128]; };
extern char _res[552];

#define INT(s, at) (*(int *)((s) + (at)))
#define LONG(s, at) (*(unsigned long *)((s) + (at)))
#define PTR(s, at) (*(char **)((s) + (at)))

/* Answers so many queries with one A record, 192.0.2.7. */
struct serving { int fd, count; };
static void *serve(void *arg) {
    struct serving *s = arg;
    for (int i = 0; i < s->count; i++) {
        unsigned char m[512];
        struct in from;
        uint32_t len = sizeof from;
        ssize_t n = recvfrom(s->fd, m, sizeof m, 0, &from, &len);
        if (n < 12) break;
        n = 12;
        while (m[n]) n += m[n] + 1;
        n += 5; /* the question alone, without what follows it */
        static const unsigned char answer[] = {0xc0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 192, 0, 2, 7};
        memcpy(m + n, answer, sizeof answer);
        m[2] |= 0x80;
        m[3] = 0x80;
        m[7] = 1;
        m[8] = m[9] = m[10] = m[11] = 0;
        sendto(s->fd, m, n + sizeof answer, 0, &from, len);
    }
    return 0;
}

static void check_state(char *s) {
    CHECK(INT(s, 0) > 0 && INT(s, 4) > 0);
    CHECK((LONG(s, 8) & 0x2c1) == 0x2c1); /* INIT, RECURSE, DEFNAMES, DNSRCH */
    int servers = INT(s, 16);
    CHECK(servers >= 1 && servers <= 3);
    struct in *first = (struct in *)(s + 20);
    CHECK(first->family == 0 || (first->family == 2 && first->len == 16 && first->port == 0x3500));
    CHECK(!PTR(s, 72) || (PTR(s, 72) >= s + 128 && PTR(s, 72) < s + 384)); /* dnsrch in defdname */
    CHECK((s[392] & 15) >= 1); /* ndots */
}

int main(void) {
    char guarded[552 + 16];
    char *state = guarded;
    memset(guarded, 0x5a, sizeof guarded);
    CHECK(res_9_ninit(state) == 0);
    for (int i = 552; i < 568; i++) CHECK(guarded[i] == 0x5a);
    check_state(state);

    CHECK(INT(_res, 16) == 0);
    CHECK(res_9_init() == 0);
    check_state(_res);

    union server servers[3];
    int count = res_9_getservers(state, servers, 3);
    CHECK(count == INT(state, 16));
    CHECK(servers[0].in.family == 2 || servers[0].in.family == 30);

    struct serving s = {socket(2, 2, 0), 2};
    union server own;
    memset(&own, 0, sizeof own);
    own.in = (struct in){16, 2, 0, 0x0100007f, {0}};
    CHECK(bind(s.fd, &own, 16) == 0);
    uint32_t len = 16;
    CHECK(getsockname(s.fd, &own, &len) == 0);
    pthread_t t;
    CHECK(pthread_create(&t, 0, serve, &s) == 0);

    res_9_setservers(state, &own, 1);
    CHECK(INT(state, 16) == 1 && !memcmp(state + 20, &own, 16));
    CHECK(res_9_getservers(state, servers, 3) == 1 && servers[0].in.port == own.in.port);

    unsigned char query[512], answer[512];
    int n = res_9_nmkquery(state, 0, "host.example", 1, 1, 0, 0, 0, query, sizeof query);
    CHECK(n == 12 + 14 + 4 && query[12] == 4 && !memcmp(query + 13, "host", 4));
    n = res_9_nsend(state, query, n, answer, sizeof answer);
    CHECK(n == 46 && answer[7] == 1 && answer[42] == 192 && answer[45] == 7);

    /* A server written into the state itself is used too. */
    res_9_ndestroy(state);
    CHECK(res_9_nquery(state, "host.example", 1, 1, answer, sizeof answer) == -1);
    CHECK(res_9_ninit(state) == 0);
    INT(state, 16) = 1;
    memcpy(state + 20, &own, 16);
    CHECK(res_9_nquery(state, "host.example", 1, 1, answer, sizeof answer) == 46);
    pthread_join(t, 0);
    close(s.fd);
    res_9_ndestroy(state);
    printf("resolver ok\n");
    return 0;
}
