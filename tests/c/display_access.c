/* Who may have the display's page: localhost, a page only its own windows,
 * and everybody else with the token that was printed. Asked of a server for
 * this machine only, one for others too, and one behind a container's port. */
#include "darwin.h"

struct address { unsigned char len, family; unsigned short port; unsigned int ip; char zero[8]; };
int bitten_display_listen(int);
int socket(int, int, int), connect(int, const void *, unsigned), getsockname(int, void *, unsigned *);
long send(int, const void *, unsigned long, int), recv(int, void *, unsigned long, int);
long read(int, void *, unsigned long);
int close(int), pipe(int *), dup2(int, int), fork(void), waitpid(int, int *, int);
int atoi(const char *);
char *strstr(const char *, const char *);
int setenv(const char *, const char *, int), unsetenv(const char *);

enum { LOOPBACK = 0x0100007f };
static int port;
static unsigned int from = LOOPBACK; /* the address the server is reached at, and seen from */

/* What a request is answered with, as far as there is room for it. */
static const char *answer(const char *path, const char *host, const char *more, long room) {
    static char request[80000], reply[1024];
    struct address a = {16, 2, (unsigned short)((port >> 8) | (port << 8)), from, {0}};
    int fd = socket(2, 1, 0);
    CHECK(fd >= 0 && !connect(fd, &a, 16));
    const int n = snprintf(request, sizeof request, "GET %s HTTP/1.1\r\n%s%s%s%s\r\n", path, host ? "Host: " : "", host ? host : "",
                           host ? "\r\n" : "", more);
    CHECK(send(fd, request, (unsigned long)n, 0) == n);
    long got = 0, k;
    while (got < room && (k = recv(fd, reply + got, (unsigned long)(room - got), 0)) > 0) got += k;
    close(fd);
    reply[got] = 0;
    return reply;
}
/* Only the status. */
static int ask(const char *path, const char *host, const char *more) {
    const char *reply = answer(path, host, more, 12);
    return strlen(reply) == 12 && !memcmp(reply, "HTTP/1.1 ", 9) ? atoi(reply + 9) : 0;
}
#define UPGRADE "Upgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n"
static int open_socket(const char *host, const char *origin) {
    char more[600];
    snprintf(more, sizeof more, UPGRADE "%s%s%s", origin ? "Origin: " : "", origin ? origin : "", origin ? "\r\n" : "");
    return ask("/ws", host, more);
}

static void run(int is_public, int forwarded) {
    static char log[4096], path[200], wrong[200];
    int fds[2];
    if (is_public) CHECK(!setenv("BITTEN_DISPLAY_PUBLIC", "1", 1));
    else unsetenv("BITTEN_DISPLAY_PUBLIC");
    if (forwarded) CHECK(!setenv("BITTEN_DISPLAY_FORWARDED", "1", 1));
    else unsetenv("BITTEN_DISPLAY_FORWARDED");
    CHECK(!pipe(fds) && dup2(fds[1], 2) == 2);
    port = bitten_display_listen(0);
    CHECK(port > 0);
    char here[40], other[40];
    snprintf(here, sizeof here, "localhost:%d", port);
    snprintf(other, sizeof other, "localhost:%d", port + 1);

    /* localhost, by each of its names and whatever port leads here */
    CHECK(ask("/", here, "") == 200 && ask("/", "localhost", "") == 200 && ask("/", "LocalHost:8000", "") == 200);
    CHECK(ask("/", "127.0.0.1:9000", "") == 200 && ask("/", "[::1]:9000", "") == 200);
    CHECK(open_socket(here, NULL) == 101);

    /* no page may show this one in a frame, where the user's clicks would reach it */
    const char *head = answer("/", here, "", 1000), *body = strstr(head, "\r\n\r\n");
    const char *deny = strstr(head, "\r\nX-Frame-Options: DENY\r\n"), *none = strstr(head, "\r\nContent-Security-Policy: frame-ancestors 'none'\r\n");
    CHECK(body && deny && deny < body && none && none < body && !memcmp(body + 4, "<!", 2));

    /* a page: its own windows, and no other page */
    char own[60];
    snprintf(own, sizeof own, "http://%s", here);
    CHECK(open_socket(here, own) == 101);
    CHECK(open_socket("localhost:8000", "http://localhost:8000") == 101 && open_socket("127.0.0.1:80", "http://127.0.0.1") == 101);
    CHECK(open_socket("localhost", "https://localhost") == 101 && open_socket("[::1]:7000", "http://[::1]:7000") == 101);
    snprintf(own, sizeof own, "http://%s", other);
    CHECK(open_socket(here, own) == 403);
    const char *foreign[] = {"http://example.com", "https://example.com:7681", "null", "", "file://", "http://localhost", "http://127.0.0.1:7681",
                             "http://localhost:7681.example.com", "http://localhost@example.com", "http://localhost:7681, http://example.com",
                             "http://other.localhost:7681", "https://localhost:443", "chrome-extension://localhost:7681"};
    for (unsigned i = 0; i < sizeof foreign / sizeof *foreign; i++) CHECK(open_socket("localhost:7681", foreign[i]) == 403);

    /* another name for this machine, on every path */
    const char *names[] = {"example.com", "example.com:7681", "localhost.example.com", "other.localhost:7681", "127.0.0.2", "192.168.1.5:7681",
                           "localhost.", "[::2]:80"};
    for (unsigned i = 0; i < sizeof names / sizeof *names; i++) {
        CHECK(ask("/", names[i], "") == 403 && ask("/favicon.ico", names[i], "") == 403 && open_socket(names[i], NULL) == 403);
        snprintf(own, sizeof own, "http://%s", names[i]);
        CHECK(open_socket(names[i], own) == 403);
    }
    /* what cannot be judged */
    CHECK(ask("/", NULL, "") == 400 && ask("/", "", "") == 400 && ask("/", "localhost:1x", "") == 400 && ask("/", "[::1", "") == 400);
    CHECK(ask("/", here, "Host: localhost\r\n") == 400 && ask("/ws", here, UPGRADE "Origin: null\r\nOrigin: null\r\n") == 400);
    static char filler[70001];
    memset(filler, 'a', sizeof filler - 1);
    memcpy(filler, "X: ", 3);
    memcpy(filler + sizeof filler - 3, "\r\n", 2);
    CHECK(ask("/", here, filler) == 431 || ask("/", here, filler) == 0); /* (0: the rest was still on its way) */
    memcpy(filler + 20000, "\r\n", 3);
    CHECK(ask("/", here, filler) == 200);

    /* the token */
    char *token = NULL;
    for (long n = 0, k; !token && n < (long)sizeof log - 1 && (k = read(fds[0], log + n, sizeof log - 1 - (unsigned long)n)) > 0;) {
        n += k;
        log[n] = 0;
        token = strstr(log, "?token=");
        if (token && strlen(token) < 7 + 32) token = NULL;
    }
    CHECK(token && strstr(log, "windows at http://localhost:"));
    CHECK(!strstr(log, "from another machine") == !is_public);
    token[7 + 32] = 0;
    snprintf(path, sizeof path, "/%s", token);
    CHECK(ask(path, "example.com", "") == 200 && ask(path, "192.168.1.5:7681", "") == 200);
    snprintf(path, sizeof path, "/ws?a=b&%s", token + 1);
    CHECK(ask(path, "example.com", UPGRADE) == 101 && ask(path, "example.com", UPGRADE "Origin: http://example.com\r\n") == 101);
    CHECK(ask(path, "example.com", UPGRADE "Origin: https://example.com\r\n") == 101); /* by way of a server that speaks TLS */
    CHECK(ask(path, "example.com", UPGRADE "Origin: http://example.org\r\n") == 403);
    CHECK(ask(path, here, UPGRADE "Origin: http://example.org\r\n") == 403);
    snprintf(wrong, sizeof wrong, "/ws%s", token);
    wrong[strlen(wrong) - 1] ^= 1;
    CHECK(ask(wrong, "example.com", UPGRADE) == 403);
    wrong[strlen(wrong) - 1] = 0;
    CHECK(ask(wrong, "example.com", UPGRADE) == 403);
    CHECK(ask("/ws?token=", "example.com", UPGRADE) == 403 && ask("/ws?token", "example.com", UPGRADE) == 403);
    snprintf(wrong, sizeof wrong, "/ws?x%s", token + 1);
    CHECK(ask(wrong, "example.com", UPGRADE) == 403);

    /* seen from elsewhere, a client that only says it is here is not believed,
     * unless all come by a container's port */
    struct address far = {16, 2, 0x3500, 0x08080808, {0}}, mine = {0};
    unsigned size = 16;
    int fd = socket(2, 2, 0);
    if (is_public && fd >= 0 && !connect(fd, &far, 16) && !getsockname(fd, &mine, &size) && mine.ip && (mine.ip & 0xff) != 127) {
        from = mine.ip;
        CHECK(ask("/", here, "") == (forwarded ? 200 : 403) && open_socket(here, NULL) == (forwarded ? 101 : 403));
        CHECK(ask(path, here, UPGRADE) == 101);
        from = LOOPBACK;
    }
}

int main(void) {
    const int ways[3][2] = {{0, 0}, {1, 0}, {1, 1}};
    for (int i = 0; i < 3; i++) {
        int status = 0, child = fork();
        if (!child) {
            run(ways[i][0], ways[i][1]);
            exit(0);
        }
        CHECK(child > 0 && waitpid(child, &status, 0) == child);
        if (status) printf("FAIL: public %d, forwarded %d\n", ways[i][0], ways[i][1]);
        CHECK(!status);
    }
    printf("display access: ok\n");
    return 0;
}
