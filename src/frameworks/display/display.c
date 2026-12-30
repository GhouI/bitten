/* The display: windows shown in a browser.
 *
 * AppKit draws each window into a bitmap (a CGBitmapContext) and hands it
 * here with bitten_display_present(). A small HTTP server in mrun (port
 * BITTEN_DISPLAY_PORT, 7681 by default; 0 picks a free port) serves a page
 * that draws every window on a canvas, over a WebSocket, and sends mouse,
 * scroll and keyboard input back; AppKit takes that input with
 * bitten_display_next_event() (or waits on bitten_display_event_fd()).
 * access.c says who may have the page. The decisions are recorded in
 * docs/DECISIONS.md.
 *
 * Coordinates are pixels with the origin at the top left: a window's
 * position on the page, and event locations within a window. Mac screen
 * coordinates (origin bottom left) are AppKit's to convert.
 *
 * Protocol, server to page, binary messages:
 *   1 (frame): u8 1, u32 window, i32 x, i32 y, u32 width, u32 height,
 *     u16 title length, title (UTF-8), then width*height RGBA bytes
 *     (straight alpha, as canvas ImageData wants)
 *   2 (close): u8 2, u32 window
 *   3 (part of a frame): as 1 up to the title, then u32 x, u32 y, u32
 *     width, u32 height of a rect in the window, and its RGBA bytes; the
 *     rest of the window is as the last frame left it
 * page to server, text messages, one JSON object each:
 *   {"t":"down"|"up"|"move"|"drag"|"scroll"|"key"|"keyup"|"close"|"resize"|
 *        "miniaturize"|"zoom"|"deminiaturize"|"viewport"|"edge"|"cancelMenu",
 *    "w":window, "x":..., "y":..., "b":button, "m":modifier flags,
 *    "k":virtual key code, "c":"characters", "dx":..., "dy":..., "cw":..., "ch":...}
 * Integers are little-endian. */
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#include "dx.h"
#include "../coregraphics/cg.h"

#include "access.h"
#include "display.h"
#include "page.h"                          /* the page: DISPLAY_PAGE */

/* ---- windows ------------------------------------------------------------------ */

pthread_mutex_t display_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
struct window *display_windows;
uint64_t display_version;                  /* bumped by every change */
uint32_t display_key;
int display_x11_wake_fd = -1;
int display_wayland_wake_fd = -1;

void display_changed(void) {
    pthread_cond_broadcast(&changed);
    uint64_t one = 1;
    if (display_x11_wake_fd >= 0) (void)!write(display_x11_wake_fd, &one, sizeof one);
    if (display_wayland_wake_fd >= 0) (void)!write(display_wayland_wake_fd, &one, sizeof one);
}

static struct window *find(uint32_t id) {
    for (struct window *w = display_windows; w; w = w->next)
        if (w->id == id) return w;
    return NULL;
}
static struct window *find_or_add(uint32_t id) {
    struct window *w = find(id);
    if (w) return w;
    w = calloc(1, sizeof *w);
    if (!w) return NULL;
    w->id = id;
    w->next = display_windows;
    display_windows = w;
    return w;
}

/* ---- events ---------------------------------------------------------------------- */

#define QUEUE 1024
static struct bitten_display_event queue[QUEUE];
static size_t q_head, q_count;
static int event_fd = -1;
static int64_t pending_press;

static int64_t now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

int display_press_timeout(int timeout_ms) {
    pthread_mutex_lock(&display_lock);
    int64_t since = pending_press;
    pthread_mutex_unlock(&display_lock);
    if (!since) return -1;
    int64_t left = since + timeout_ms - now_ms();
    return left > 0 ? (int)left : 0;
}

void display_push_event(const struct bitten_display_event *e) {
    pthread_mutex_lock(&display_lock);
    if (!pending_press && (e->type == EV_MOUSE_DOWN || e->type == EV_KEY_DOWN || e->type == EV_SCROLL))
        pending_press = now_ms();
    if (q_count == QUEUE) {                /* drop the oldest */
        q_head = (q_head + 1) % QUEUE;
        q_count--;
    }
    queue[(q_head + q_count) % QUEUE] = *e;
    q_count++;
    pthread_mutex_unlock(&display_lock);
    uint64_t one = 1;
    if (event_fd >= 0) (void)!write(event_fd, &one, sizeof one);
}

/* ---- the server ------------------------------------------------------------------------ */

static int listen_fd = -1, server_port, requested_port = -1;
static pthread_once_t started = PTHREAD_ONCE_INIT;

static bool send_all(int fd, const void *p, size_t n) {
    const uint8_t *b = p;
    while (n) {
        ssize_t k = send(fd, b, n, MSG_NOSIGNAL);
        if (k < 0 && errno == EINTR) continue;
        if (k <= 0) return false;
        b += k;
        n -= (size_t)k;
    }
    return true;
}

static void base64(const uint8_t *in, size_t n, char *out) {
    static const char t[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    size_t o = 0;
    for (size_t i = 0; i < n; i += 3) {
        uint32_t v = (uint32_t)in[i] << 16 | (i + 1 < n ? (uint32_t)in[i + 1] << 8 : 0) | (i + 2 < n ? in[i + 2] : 0);
        out[o++] = t[v >> 18 & 63];
        out[o++] = t[v >> 12 & 63];
        out[o++] = i + 1 < n ? t[v >> 6 & 63] : '=';
        out[o++] = i + 2 < n ? t[v & 63] : '=';
    }
    out[o] = 0;
}

/* A WebSocket message (unmasked, as servers send), optional second buffer to avoid copying pixels. */
static bool ws_send_parts(int fd, int opcode, const void *p1, size_t n1, const void *p2, size_t n2) {
    size_t n = n1 + n2;
    uint8_t h[10];
    size_t hl = 2;
    h[0] = (uint8_t)(0x80 | opcode);
    if (n < 126) h[1] = (uint8_t)n;
    else if (n < 65536) { h[1] = 126; h[2] = (uint8_t)(n >> 8); h[3] = (uint8_t)n; hl = 4; }
    else { h[1] = 127; for (int i = 0; i < 8; i++) h[2 + i] = (uint8_t)(n >> (56 - 8 * i)); hl = 10; }
    return send_all(fd, h, hl) && (!n1 || send_all(fd, p1, n1)) && (!n2 || send_all(fd, p2, n2));
}

static bool ws_send(int fd, int opcode, const void *data, size_t n) {
    return ws_send_parts(fd, opcode, data, n, NULL, 0);
}

static void put32(uint8_t *p, uint32_t v) { for (int i = 0; i < 4; i++) p[i] = (uint8_t)(v >> (8 * i)); }

static bool send_window(int fd, const struct window *w) {
    if (w->closed) {
        uint8_t m[5] = {2};
        put32(m + 1, w->id);
        return ws_send(fd, 2, m, sizeof m);
    }
    size_t tl = strlen(w->title);
    if (tl > sizeof w->title - 1) tl = sizeof w->title - 1;
    uint8_t hdr[35 + sizeof w->title];
    hdr[0] = 1;
    put32(hdr + 1, w->id);
    put32(hdr + 5, (uint32_t)w->x);
    put32(hdr + 9, (uint32_t)w->y);
    put32(hdr + 13, w->width);
    put32(hdr + 17, w->height);
    put32(hdr + 21, w->flags);
    put32(hdr + 25, (uint32_t)w->level);
    put32(hdr + 29, w->front);
    hdr[33] = (uint8_t)tl;
    hdr[34] = (uint8_t)(tl >> 8);
    memcpy(hdr + 35, w->title, tl);
    size_t pix = (size_t)w->width * w->height * 4;
    return ws_send_parts(fd, 2, hdr, 35 + tl, w->rgba, pix);
}

/* The rect of `w` changed since version `since`, when only parts of it
 * have (else false: a full frame is needed). */
static bool damage_since(const struct window *w, uint64_t since, uint32_t r[4]) {
    if (!w->rgba || w->closed || since < w->full_version) return false;
    uint32_t x0 = UINT32_MAX, y0 = UINT32_MAX, x1 = 0, y1 = 0;
    for (int i = 0; i < w->ndamage; i++) {
        if (w->damage[i].version <= since) continue;
        if (w->damage[i].x < x0) x0 = w->damage[i].x;
        if (w->damage[i].y < y0) y0 = w->damage[i].y;
        if (w->damage[i].x + w->damage[i].w > x1) x1 = w->damage[i].x + w->damage[i].w;
        if (w->damage[i].y + w->damage[i].h > y1) y1 = w->damage[i].y + w->damage[i].h;
    }
    if (x0 >= x1 || y0 >= y1) x0 = y0 = x1 = y1 = 0;
    r[0] = x0, r[1] = y0, r[2] = x1 - x0, r[3] = y1 - y0;
    return true;
}

/* Part of a window's frame: the header of a frame, the rect, its pixels
 * (copied from w->rgba, with display_lock held: the message is built
 * under the lock and sent without it). */
static uint8_t *part_message(const struct window *w, const uint32_t r[4], size_t *n) {
    size_t tl = strlen(w->title);
    *n = 1 + 4 * 8 + 2 + tl + 16 + (size_t)r[2] * r[3] * 4;
    uint8_t *m = malloc(*n);
    if (!m) return NULL;
    m[0] = 3;
    put32(m + 1, w->id);
    put32(m + 5, (uint32_t)w->x);
    put32(m + 9, (uint32_t)w->y);
    put32(m + 13, w->width);
    put32(m + 17, w->height);
    put32(m + 21, w->flags);
    put32(m + 25, (uint32_t)w->level);
    put32(m + 29, w->front);
    m[33] = (uint8_t)tl;
    m[34] = (uint8_t)(tl >> 8);
    memcpy(m + 35, w->title, tl);
    uint8_t *p = m + 35 + tl;
    for (int i = 0; i < 4; i++) put32(p + 4 * i, r[i]);
    p += 16;
    for (uint32_t row = 0; row < r[3]; row++)
        memcpy(p + (size_t)row * r[2] * 4, w->rgba + ((size_t)(r[1] + row) * w->width + r[0]) * 4, (size_t)r[2] * 4);
    return m;
}

/* Values out of the page's flat JSON objects. */
static double json_number(const char *s, const char *key, double fallback) {
    char k[16];
    snprintf(k, sizeof k, "\"%s\":", key);
    const char *p = strstr(s, k);
    return p ? strtod(p + strlen(k), NULL) : fallback;
}

static void json_string(const char *s, const char *key, char *out, size_t size) {
    char k[16];
    snprintf(k, sizeof k, "\"%s\":", key);
    const char *p = strstr(s, k);
    size_t o = 0;
    out[0] = 0;
    if (!p) return;
    p += strlen(k);
    while (*p == ' ' || *p == '\t') p++;
    if (*p != '"') return;
    for (p++; *p && *p != '"' && o + 1 < size; p++) {
        if (*p == '\\' && p[1]) {
            p++;
            if (*p == 'n') out[o++] = '\n';
            else if (*p == 't') out[o++] = '\t';
            else if (*p == 'r') out[o++] = '\r';
            else if (*p == 'u' && p[1] && p[2] && p[3] && p[4]) {
                char hex[5] = {p[1], p[2], p[3], p[4], 0};
                unsigned c = (unsigned)strtoul(hex, NULL, 16);
                p += 4;
                if (c < 0x80) out[o++] = (char)c;
                else if (c < 0x800 && o + 2 < size) { out[o++] = (char)(0xc0 | c >> 6); out[o++] = (char)(0x80 | (c & 63)); }
                else if (o + 3 < size) {
                    out[o++] = (char)(0xe0 | c >> 12);
                    out[o++] = (char)(0x80 | (c >> 6 & 63));
                    out[o++] = (char)(0x80 | (c & 63));
                }
            } else out[o++] = *p;
        } else {
            out[o++] = *p;
        }
    }
    out[o] = 0;
}

static void handle_input(const char *json) {
    static const struct { const char *name; uint32_t type; } kinds[] = {
        {"\"down\"", EV_MOUSE_DOWN}, {"\"up\"", EV_MOUSE_UP}, {"\"move\"", EV_MOUSE_MOVED},
        {"\"drag\"", EV_MOUSE_DRAGGED}, {"\"scroll\"", EV_SCROLL}, {"\"key\"", EV_KEY_DOWN},
        {"\"keyup\"", EV_KEY_UP}, {"\"close\"", EV_CLOSE}, {"\"resize\"", EV_RESIZE},
        {"\"miniaturize\"", EV_MINIATURIZE}, {"\"zoom\"", EV_ZOOM}, {"\"deminiaturize\"", EV_DEMINIATURIZE},
        {"\"viewport\"", EV_WORKAREA}, {"\"edge\"", EV_BAR_EDGE}, {"\"cancelMenu\"", EV_MENU_CANCEL},
    };
    const char *t = strstr(json, "\"t\":");
    if (!t) return;
    t += 4;
    while (*t == ' ' || *t == '\t') t++;
    struct bitten_display_event e;
    memset(&e, 0, sizeof e);
    for (size_t i = 0; i < sizeof kinds / sizeof *kinds; i++)
        if (!strncmp(t, kinds[i].name, strlen(kinds[i].name))) e.type = kinds[i].type;
    if (!e.type) return;
    e.window = (uint32_t)json_number(json, "w", 0);
    e.x = json_number(json, "x", 0);
    e.y = json_number(json, "y", 0);
    e.dx = json_number(json, "dx", 0);
    e.dy = json_number(json, "dy", 0);
    e.button = (uint32_t)json_number(json, "b", 0);
    e.modifiers = (uint32_t)json_number(json, "m", 0);
    e.key_code = (uint32_t)json_number(json, "k", 0);
    e.width = json_number(json, "cw", 0);
    e.height = json_number(json, "ch", 0);
    json_string(json, "c", e.characters, sizeof e.characters);
    display_push_event(&e);
}

/* Read one client message; false when the connection ends. */
static bool ws_read(int fd, char **out, size_t *len, int *opcode) {
    uint8_t h[2];
    if (recv(fd, h, 2, MSG_WAITALL) != 2) return false;
    *opcode = h[0] & 15;
    uint64_t n = h[1] & 127;
    if (n == 126) {
        uint8_t b[2];
        if (recv(fd, b, 2, MSG_WAITALL) != 2) return false;
        n = (uint64_t)b[0] << 8 | b[1];
    } else if (n == 127) {
        uint8_t b[8];
        if (recv(fd, b, 8, MSG_WAITALL) != 8) return false;
        n = 0;
        for (int i = 0; i < 8; i++) n = n << 8 | b[i];
    }
    if (n > (1 << 20)) return false;
    uint8_t mask[4] = {0};
    if ((h[1] & 128) && recv(fd, mask, 4, MSG_WAITALL) != 4) return false;
    char *m = malloc(n + 1);
    if (!m) return false;
    if (n && recv(fd, m, n, MSG_WAITALL) != (ssize_t)n) { free(m); return false; }
    for (uint64_t i = 0; i < n; i++) m[i] ^= (char)mask[i % 4];
    m[n] = 0;
    *out = m;
    *len = n;
    return true;
}

struct client { int fd; bool dead; pthread_mutex_t write_lock; };

static int by_front(const void *a, const void *b) {
    const struct window *x = *(const struct window *const *)a, *y = *(const struct window *const *)b;
    return x->front < y->front ? -1 : x->front > y->front;
}

/* Send every window whenever something changes. */
static void *client_writer(void *arg) {
    struct client *c = arg;
    uint64_t seen = 0;
    pthread_mutex_lock(&display_lock);
    while (!c->dead) {
        if (display_version != seen) {
            uint64_t since = seen;
            seen = display_version;
            /* The page stacks windows in the order they arrive: a viewer
             * that connects gets them back to front (by order-front). */
            size_t nw = 0;
            for (struct window *w = display_windows; w; w = w->next) nw++;
            struct window **order = malloc((nw ? nw : 1) * sizeof *order);
            if (!order) { c->dead = true; break; }
            nw = 0;
            for (struct window *w = display_windows; w; w = w->next) order[nw++] = w;
            if (since == 0) qsort(order, nw, sizeof *order, by_front);
            for (size_t k = 0; k < nw; k++) {
                struct window *w = order[k];
                if (w->version <= since || (!w->closed && !w->rgba)) continue;
                uint32_t r[4];
                if (damage_since(w, since, r)) {
                    size_t n;
                    uint8_t *m = part_message(w, r, &n);
                    pthread_mutex_unlock(&display_lock);
                    pthread_mutex_lock(&c->write_lock);
                    bool ok = m && ws_send(c->fd, 2, m, n);
                    pthread_mutex_unlock(&c->write_lock);
                    free(m);
                    pthread_mutex_lock(&display_lock);
                    if (!ok) c->dead = true;
                    if (c->dead) break;
                    continue;
                }
                /* Copy under the lock, send without it. */
                struct window copy = *w;
                copy.rgba = copy.closed ? NULL : malloc((size_t)copy.width * copy.height * 4 + 1);
                if (copy.rgba) memcpy(copy.rgba, w->rgba, (size_t)copy.width * copy.height * 4);
                pthread_mutex_unlock(&display_lock);
                pthread_mutex_lock(&c->write_lock);
                bool ok = (copy.closed || copy.rgba) && send_window(c->fd, &copy);
                pthread_mutex_unlock(&c->write_lock);
                free(copy.rgba);
                pthread_mutex_lock(&display_lock);
                if (!ok) c->dead = true;
                if (c->dead) break;
            }
            free(order);
            continue;
        }
        pthread_cond_wait(&changed, &display_lock);
    }
    pthread_mutex_unlock(&display_lock);
    return NULL;
}

static void serve_websocket(int fd, const char *key) {
    static const char guid[] = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
    char joined[128], accept[64], reply[256];
    uint8_t digest[20];
    snprintf(joined, sizeof joined, "%s%s", key, guid);
    unsigned char *(*sha1)(const void *, uint32_t, unsigned char *) = dx_registry_lookup("_CC_SHA1");
    if (!sha1) return;
    sha1(joined, (uint32_t)strlen(joined), digest);
    base64(digest, 20, accept);
    int n = snprintf(reply, sizeof reply,
                     "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                     "Sec-WebSocket-Accept: %s\r\n\r\n", accept);
    if (!send_all(fd, reply, (size_t)n)) return;
    struct client c = {fd, false, PTHREAD_MUTEX_INITIALIZER};
    pthread_t writer;
    if (pthread_create(&writer, NULL, client_writer, &c)) return;
    for (;;) {
        char *m;
        size_t len;
        int op;
        if (!ws_read(fd, &m, &len, &op)) break;
        if (op == 1) handle_input(m);
        else if (op == 9) {                                 /* ping -> pong */
            pthread_mutex_lock(&c.write_lock);
            ws_send(fd, 10, m, len);
            pthread_mutex_unlock(&c.write_lock);
        }
        bool close = op == 8;
        free(m);
        if (close) break;
    }
    pthread_mutex_lock(&display_lock);
    c.dead = true;
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&display_lock);
    shutdown(fd, SHUT_RDWR);
    pthread_join(writer, NULL);
    pthread_mutex_destroy(&c.write_lock);
}

/* What lets somebody in who does not reach this by localhost, and whether
 * the connections come by way of something that hides where they are from
 * (the ports of a container). */
static char token[DISPLAY_TOKEN_SIZE];
static bool forwarded;

static bool is_near(int fd) {
    struct sockaddr_in a = {0};
    socklen_t len = sizeof a;
    return forwarded || (!getpeername(fd, (struct sockaddr *)&a, &len) && a.sin_family == AF_INET && ntohl(a.sin_addr.s_addr) >> 24 == 127);
}
static void refuse(int fd, int status) {
    static const char why[] = "bitten shows this page at http://localhost only, or at the address with ?token= that it printed.\n";
    static bool said;
    if (status == 403 && !__atomic_exchange_n(&said, true, __ATOMIC_RELAXED))
        dx_log(0, "display: refused a page that is not at localhost. If it is yours, add ?token=%s to its address", token);
    char reply[400];
    int n = snprintf(reply, sizeof reply, "HTTP/1.1 %s\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: %zu\r\n"
                     "Connection: close\r\n\r\n%s",
                     status == 403 ? "403 Forbidden" : status == 431 ? "431 Request Header Fields Too Large" : "400 Bad Request",
                     strlen(why), why);
    send_all(fd, reply, (size_t)n);
}

static void *connection(void *arg) {
    int fd = (int)(intptr_t)arg;
    enum { ROOM = 65536 }; /* a browser sends the cookies of everything at localhost */
    char *req = malloc(ROOM), key[100];
    size_t n = 0;
    while (req && n + 1 < ROOM) {
        ssize_t k = recv(fd, req + n, ROOM - 1 - n, 0);
        if (k <= 0) break;
        n += (size_t)k;
        req[n] = 0;
        char *end = strstr(req, "\r\n\r\n");
        if (end) { end[4] = 0; break; } /* what follows is no header */
    }
    const int status = n ? display_access(req, token, is_near(fd)) : 0;
    if (status && status != 200) {
        refuse(fd, status);
    } else if (status && display_header(req, "Sec-WebSocket-Key", key, sizeof key) == 1) {
        serve_websocket(fd, key);
    } else if (status && !strncmp(req, "GET ", 4)) {
        char head[320];
        int hl = snprintf(head, sizeof head,
                          "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %zu\r\n"
                          "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Frame-Options: DENY\r\n"
                          "Content-Security-Policy: frame-ancestors 'none'\r\nConnection: close\r\n\r\n", strlen(DISPLAY_PAGE));
        if (send_all(fd, head, (size_t)hl)) send_all(fd, DISPLAY_PAGE, strlen(DISPLAY_PAGE));
    }
    free(req);
    close(fd);
    return NULL;
}

static void *acceptor(void *arg) {
    for (;;) {
        int fd = accept(listen_fd, NULL, NULL);
        if (fd < 0) {
            if (errno == EINTR) continue;
            return NULL;
        }
        int one = 1;
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
        pthread_t t;
        if (pthread_create(&t, NULL, connection, (void *)(intptr_t)fd) == 0) pthread_detach(t);
        else close(fd);
    }
}

static bool make_token(void) {
    uint8_t random[(DISPLAY_TOKEN_SIZE - 1) / 2];
    if (getrandom(random, sizeof random, 0) != sizeof random) return false;
    for (size_t i = 0; i < sizeof random; i++) snprintf(token + 2 * i, 3, "%02x", random[i]);
    return true;
}

static void start_server(void) {
    const char *env = getenv("BITTEN_DISPLAY_PORT");
    int port = requested_port >= 0 ? requested_port : env ? atoi(env) : 7681;
    int fd = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return;
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons((uint16_t)port)};
    const bool public = getenv("BITTEN_DISPLAY_PUBLIC");
    a.sin_addr.s_addr = htonl(public ? INADDR_ANY : INADDR_LOOPBACK);
    forwarded = getenv("BITTEN_DISPLAY_FORWARDED");
    socklen_t len = sizeof a;
    bool bound = !bind(fd, (struct sockaddr *)&a, sizeof a);
    if (!bound && errno == EADDRINUSE && requested_port < 0) { /* another program's, perhaps the one that started this one */
        a.sin_port = 0;
        bound = !bind(fd, (struct sockaddr *)&a, sizeof a);
    }
    if (!bound || !make_token() || listen(fd, 16) || getsockname(fd, (struct sockaddr *)&a, &len)) {
        dx_log(0, "display: cannot listen on port %d: %s", port, strerror(errno));
        close(fd);
        return;
    }
    listen_fd = fd;
    server_port = ntohs(a.sin_port);
    pthread_t t;
    if (pthread_create(&t, NULL, acceptor, NULL) == 0) pthread_detach(t);
    dx_log(0, "display: windows at http://localhost:%d/", server_port);
    if (public) dx_log(0, "display: from another machine, at this one's address: http://ADDRESS:%d/?token=%s", server_port, token);
}

/* Display backend selection:
 *   - bitten_display_listen(port) (requested_port >= 0) always starts the
 *     browser WebSocket server on that port.
 *   - BITTEN_DISPLAY=wayland|x11|web picks that backend explicitly (native
 *     backends fall back to the browser page if unreachable).
 *   - BITTEN_DISPLAY=auto (or unset when BITTEN_DISPLAY_PORT is not set)
 *     auto-detects a live Wayland compositor ($WAYLAND_DISPLAY), then X11
 *     ($DISPLAY), and otherwise falls back to the browser page. */
static bool on_x11;
static bool picks_itself(const char *which) {
    return (!which || !*which || !strcmp(which, "auto")) && !getenv("BITTEN_DISPLAY_PORT");
}
static void start_display(void) {
    event_fd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    const char *which = getenv("BITTEN_DISPLAY");
    if (requested_port < 0) {
        if (which && !strcmp(which, "wayland")) {
            if (display_wayland_start()) return;
            dx_log(0, "display: no Wayland compositor at %s; using the browser page",
                   getenv("WAYLAND_DISPLAY") ?: "(WAYLAND_DISPLAY unset)");
        } else if (which && !strcmp(which, "x11")) {
            if ((on_x11 = display_x11_start())) return;
            dx_log(0, "display: no X11 display at %s; using the browser page",
                   getenv("DISPLAY") ?: "(DISPLAY unset)");
        } else if (which && !strcmp(which, "web")) {
            /* explicit browser page */
        } else if (picks_itself(which)) {
            const char *wl = getenv("WAYLAND_DISPLAY");
            if (wl && *wl && display_wayland_start()) return;
            const char *x11 = getenv("DISPLAY");
            if (x11 && *x11 && (on_x11 = display_x11_start())) return;
        }
    }
    start_server();
}

/* ---- the API (for AppKit) ------------------------------------------------------------- */

/* Start the server (presenting a window starts it too); the port, or 0. */
int bitten_display_start(void) {
    pthread_once(&started, start_display);
    return server_port;
}
DX_EXPORT("_bitten_display_start", bitten_display_start);

/* Start the server on a given port (0: any free one), unless it runs
 * already; the port it listens on, or 0. */
int bitten_display_listen(int port) {
    requested_port = port;
    return bitten_display_start();
}
DX_EXPORT("_bitten_display_listen", bitten_display_listen);

static bool use_x11_geometry(void) {
    const char *which = getenv("BITTEN_DISPLAY"), *wl = getenv("WAYLAND_DISPLAY"), *x11 = getenv("DISPLAY");
    return on_x11 || (requested_port < 0 && x11 && *x11 &&
           (which && !strcmp(which, "x11") ? true : picks_itself(which) && !(wl && *wl)));
}

int bitten_display_workarea(double *rect) {
    return use_x11_geometry() && display_x11_workarea(rect);
}
DX_EXPORT("_bitten_display_workarea", bitten_display_workarea);

/* The size of the screen windows are shown on: what BITTEN_SCREEN=WxH says,
 * else the X11 screen's, else 1440x900. Programs place windows by it before
 * the first one is shown, so it is known without starting the display. */
void bitten_display_screen(double *width, double *height) {
    *width = 1440;
    *height = 900;
    const char *said = getenv("BITTEN_SCREEN");
    double w = 0, h = 0;
    if (said && sscanf(said, "%lfx%lf", &w, &h) == 2 && w > 0 && h > 0) {
        *width = w;
        *height = h;
        return;
    }
    if (use_x11_geometry()) display_x11_screen(width, height);
}
DX_EXPORT("_bitten_display_screen", bitten_display_screen);

int bitten_display_port(void) { return server_port; }
DX_EXPORT("_bitten_display_port", bitten_display_port);

/* The rect (x0, y0, w, h) of a bitmap as straight-alpha RGBA bytes, into
 * dst (rows of dst_width pixels). 8-bit colour with premultiplied alpha
 * (what windows draw into) is converted with integers. */
static void to_rgba(const struct cg_surface *s, size_t x0, size_t y0, size_t w, size_t h,
                    uint8_t *dst, size_t dst_width, size_t dst_x0, size_t dst_y0) {
    const struct cg_format *f = &s->format;
    bool fast = f->bytes == 4 && !f->gray && !f->alpha_only && f->a >= 0;
    for (size_t r = y0; r < y0 + h; r++) {
        const uint8_t *row = s->data + r * s->row_bytes;
        uint8_t *d = dst + ((r - dst_y0) * dst_width + (x0 - dst_x0)) * 4;
        if (fast) {
            const int ir = f->r, ig = f->g, ib = f->b, ia = f->a;
            const bool straight = f->straight, bgra = ib == 0 && ig == 1 && ir == 2 && ia == 3;
            for (size_t c = x0; c < x0 + w; c++, d += 4) {
                const uint8_t *p = row + c * 4;
                unsigned a = p[ia];
                if (a == 255 && bgra) {             /* (most pixels: opaque) */
                    size_t n = cg_opaque_run8(p, x0 + w - c);
                    cg_swap_rb8(d, p, n);
                    c += n - 1, d += (n - 1) * 4;
                    continue;
                }
                if (a == 255 || straight || !a) {   /* nothing to unpremultiply */
                    d[0] = p[ir], d[1] = p[ig], d[2] = p[ib], d[3] = (uint8_t)a;
                    continue;
                }
                unsigned rgb[3] = {p[ir], p[ig], p[ib]};
                for (int k = 0; k < 3; k++) {
                    unsigned v = (rgb[k] * 510 + a) / (2 * a);
                    d[k] = (uint8_t)(v > 255 ? 255 : v);
                }
                d[3] = (uint8_t)a;
            }
            continue;
        }
        for (size_t c = x0; c < x0 + w; c++, d += 4) {
            CGFloat px[4];
            cg_read_pixel(s, c, r, px);
            if (!f->straight && px[3] > 0 && px[3] < 1)
                for (int k = 0; k < 3; k++) px[k] /= px[3];
            for (int k = 0; k < 4; k++) d[k] = (uint8_t)(fmin(fmax(px[k], 0), 1) * 255 + 0.5);
        }
    }
}

/* Show (or update) window `id`: its pixels, as a bitmap context holds
 * them (8-bit RGB with alpha in any CGBitmapInfo layout), its position on
 * the page (origin top left) and its title. Returns 0, or -1 when the
 * layout is not one CoreGraphics draws. */
int bitten_display_present(uint32_t id, const void *pixels, size_t width, size_t height, size_t row_bytes,
                           uint32_t bitmap_info, double x, double y, const char *title) {
    struct cg_format f;
    if (!pixels || !cg_format_for(cg_space_rgb(), 8, 32, bitmap_info, &f)) return -1;
    bitten_display_start();
    uint8_t *rgba = malloc(width * height * 4 + 1);
    if (!rgba) return -1;
    struct cg_surface s = {.data = (uint8_t *)pixels, .width = width, .height = height, .row_bytes = row_bytes, .format = f};
    to_rgba(&s, 0, 0, width, height, rgba, width, 0, 0);
    pthread_mutex_lock(&display_lock);
    struct window *w = find_or_add(id);
    if (!w) { pthread_mutex_unlock(&display_lock); free(rgba); return -1; }
    free(w->rgba);
    w->rgba = rgba;
    w->width = (uint32_t)width;
    w->height = (uint32_t)height;
    w->x = (int32_t)x;
    w->y = (int32_t)y;
    w->closed = false;
    snprintf(w->title, sizeof w->title, "%s", title ? title : "");
    w->version = ++display_version;
    w->full_version = w->version;
    w->ndamage = 0;
    display_changed();
    pthread_mutex_unlock(&display_lock);
    return 0;
}
DX_EXPORT("_bitten_display_present", bitten_display_present);

/* Like bitten_display_present, when only the rect (rx, ry, rw, rh: pixels,
 * origin top left) of the bitmap changed since the window's last frame:
 * only that part is converted and sent. A first frame or a new size is
 * presented whole. */
int bitten_display_present_rect(uint32_t id, const void *pixels, size_t width, size_t height, size_t row_bytes,
                                uint32_t bitmap_info, double x, double y, const char *title, size_t rx, size_t ry,
                                size_t rw, size_t rh) {
    struct cg_format f;
    if (!pixels || !cg_format_for(cg_space_rgb(), 8, 32, bitmap_info, &f)) return -1;
    if (rx > width) rx = width;
    if (ry > height) ry = height;
    if (rw > width - rx) rw = width - rx;
    if (rh > height - ry) rh = height - ry;
    pthread_mutex_lock(&display_lock);
    struct window *w = find(id);
    bool whole = !w || !w->rgba || w->closed || w->width != width || w->height != height;
    pthread_mutex_unlock(&display_lock);
    if (whole) return bitten_display_present(id, pixels, width, height, row_bytes, bitmap_info, x, y, title);
    bitten_display_start();
    /* Convert the damaged rect outside display_lock so viewers aren't stalled. */
    uint8_t *patch = (rw && rh) ? malloc(rw * rh * 4) : NULL;
    if (rw && rh && !patch) return -1;
    if (patch) {
        struct cg_surface s = {.data = (uint8_t *)pixels, .width = width, .height = height, .row_bytes = row_bytes, .format = f};
        to_rgba(&s, rx, ry, rw, rh, patch, rw, rx, ry);
    }
    pthread_mutex_lock(&display_lock);
    w = find(id);
    if (!w || !w->rgba || w->closed || w->width != width || w->height != height) {
        pthread_mutex_unlock(&display_lock);
        free(patch);
        return bitten_display_present(id, pixels, width, height, row_bytes, bitmap_info, x, y, title);
    }
    if (patch) {
        for (size_t r = 0; r < rh; r++)
            memcpy(w->rgba + ((ry + r) * width + rx) * 4, patch + r * rw * 4, rw * 4);
    }
    free(patch);
    w->x = (int32_t)x;
    w->y = (int32_t)y;
    snprintf(w->title, sizeof w->title, "%s", title ? title : "");
    w->version = ++display_version;
    if (w->ndamage == (int)(sizeof w->damage / sizeof *w->damage)) {
        w->full_version = w->version;           /* too many parts: the next viewer gets it whole */
        w->ndamage = 0;
    } else {
        w->damage[w->ndamage].version = w->version;
        w->damage[w->ndamage].x = (uint32_t)rx;
        w->damage[w->ndamage].y = (uint32_t)ry;
        w->damage[w->ndamage].w = (uint32_t)rw;
        w->damage[w->ndamage].h = (uint32_t)rh;
        w->ndamage++;
    }
    display_changed();
    pthread_mutex_unlock(&display_lock);
    return 0;
}
DX_EXPORT("_bitten_display_present_rect", bitten_display_present_rect);

/* A new version of a window whose pixels are the same. display_lock held. */
static void same_picture(struct window *w) {
    w->version = ++display_version;
    if (!w->rgba || w->ndamage == (int)(sizeof w->damage / sizeof *w->damage)) {
        w->full_version = w->version;
        w->ndamage = 0;
    } else {
        w->damage[w->ndamage++] = (typeof(w->damage[0])){w->version, 0, 0, 0, 0};
    }
    display_changed();
}

/* The program moved window `id`, whose picture stays. */
void bitten_display_move(uint32_t id, double x, double y) {
    pthread_mutex_lock(&display_lock);
    struct window *w = find(id);
    if (w && !w->closed && (w->x != (int32_t)x || w->y != (int32_t)y)) {
        w->x = (int32_t)x;
        w->y = (int32_t)y;
        same_picture(w);
    }
    pthread_mutex_unlock(&display_lock);
}
DX_EXPORT("_bitten_display_move", bitten_display_move);

/* A window's look and stacking: flags 1 borderless (no title bar or
 * frame), 2 transparent (the page shows through where alpha < 1), 4 full-size
 * content (the title bar lies over the frame's top instead of above it),
 * 8 title hidden (the bar shows its buttons only), 16 resizable (the page
 * offers a grip), 32 miniaturizable and 64 zoomable (the yellow and green
 * buttons work), 128 miniaturized (the page shows it as a chip in its
 * dock instead), 256 behind-window material (an NSVisualEffectView blending
 * behind the window: the page blurs what shows through a transparent
 * window), 512 inactive (neither key nor main: grey title-bar buttons),
 * 1024 dark appearance (those greys darker), 2048 menu bar, 4096 tracked
 * menu, 8192 status-only strip;
 * level is
 * the NSWindow level, which orders windows before focus does. May come
 * before the window's first frame. */
int bitten_display_set_style(uint32_t id, uint32_t flags, int32_t level) {
    bitten_display_start();
    pthread_mutex_lock(&display_lock);
    struct window *w = find_or_add(id);
    if (w && (w->flags != flags || w->level != level)) {
        w->flags = flags;
        w->level = level;
        same_picture(w);
    }
    pthread_mutex_unlock(&display_lock);
    return w ? 0 : -1;
}
DX_EXPORT("_bitten_display_set_style", bitten_display_set_style);

/* Brings window `id` to the front of its level without focusing it. */
void bitten_display_order_front(uint32_t id) {
    static uint32_t fronts;
    pthread_mutex_lock(&display_lock);
    struct window *w = find_or_add(id);
    if (w) {
        w->front = ++fronts;
        w->version = ++display_version;
        w->full_version = w->version;
        w->ndamage = 0;
        display_changed();
    }
    pthread_mutex_unlock(&display_lock);
}
DX_EXPORT("_bitten_display_order_front", bitten_display_order_front);

/* Window `id` is the program's key window: the one the host's keyboard
 * focus belongs on. May come before the window's first frame. */
void bitten_display_make_key(uint32_t id) {
    pthread_mutex_lock(&display_lock);
    if (display_key != id) {
        display_key = id;
        ++display_version;
        display_changed();
    }
    pthread_mutex_unlock(&display_lock);
}
DX_EXPORT("_bitten_display_make_key", bitten_display_make_key);

/* Take window `id` off the page. */
void bitten_display_close(uint32_t id) {
    pthread_mutex_lock(&display_lock);
    struct window *w = find(id);
    if (w) {
        free(w->rgba);
        w->rgba = NULL;
        w->closed = true;
        w->version = ++display_version;
        w->full_version = w->version;
        display_changed();
    }
    pthread_mutex_unlock(&display_lock);
}
DX_EXPORT("_bitten_display_close", bitten_display_close);

static int take_event(struct bitten_display_event *out) {
    pthread_mutex_lock(&display_lock);
    int got = q_count > 0;
    if (pending_press) pending_press = got ? now_ms() : 0;
    if (got) {
        *out = queue[q_head];
        q_head = (q_head + 1) % QUEUE;
        q_count--;
    } else if (event_fd >= 0) {
        uint64_t drain;
        (void)!read(event_fd, &drain, sizeof drain);
    }
    pthread_mutex_unlock(&display_lock);
    return got;
}
/* The next input event, if any: 1 with *out filled, 0 when none waits. */
int bitten_display_next_event(struct bitten_display_event *out) {
    while (take_event(out)) if (cg_event_arrives(out)) return 1;
    return 0;
}
DX_EXPORT("_bitten_display_next_event", bitten_display_next_event);

/* A file descriptor that is readable while events wait (for run loops);
 * -1 before the server has started. */
int bitten_display_event_fd(void) { return event_fd; }
DX_EXPORT("_bitten_display_event_fd", bitten_display_event_fd);
