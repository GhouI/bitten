/* Native Wayland display backend: speaks the Wayland core + xdg-shell wire
 * protocol directly over $XDG_RUNTIME_DIR/$WAYLAND_DISPLAY with memfd_create
 * wl_shm double-buffering and dirty-rect damage. No build-time Wayland headers
 * or libwayland-client dependency is required.
 *
 * Chosen automatically when $WAYLAND_DISPLAY is set (unless BITTEN_DISPLAY or
 * BITTEN_DISPLAY_PORT overrides it), or explicitly via BITTEN_DISPLAY=wayland. */
#define _GNU_SOURCE
#include "display.h"
#include "dx.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <unistd.h>

#ifndef MFD_CLOEXEC
#define MFD_CLOEXEC 0x0001U
#endif

static int create_memfd(const char *name) {
    int fd = -1;
#ifdef SYS_memfd_create
    fd = (int)syscall(SYS_memfd_create, name, MFD_CLOEXEC);
    if (fd >= 0) return fd;
#endif
    char path[] = "/tmp/bitten-wl-XXXXXX";
    fd = mkstemp(path);
    if (fd >= 0) {
        unlink(path);
        fcntl(fd, F_SETFD, FD_CLOEXEC);
    }
    return fd;
}

/* ---- Wayland wire protocol helpers ---------------------------------------- */

/* Protocol opcodes (frozen in Wayland 1.0 & xdg-shell stable) */
enum {
    WL_DISPLAY_ID            = 1,
    WL_DISPLAY_SYNC          = 0,
    WL_DISPLAY_GET_REGISTRY  = 1,
    WL_DISPLAY_EV_ERROR      = 0,
    WL_DISPLAY_EV_DELETE_ID  = 1,

    WL_REGISTRY_BIND         = 0,
    WL_REGISTRY_EV_GLOBAL    = 0,

    WL_CALLBACK_EV_DONE      = 0,

    WL_COMPOSITOR_CREATE_SURFACE = 0,

    WL_SHM_CREATE_POOL       = 0,
    WL_SHM_FORMAT_ARGB8888   = 0,
    WL_SHM_FORMAT_XRGB8888   = 1,

    WL_SHM_POOL_CREATE_BUFFER = 0,
    WL_SHM_POOL_DESTROY       = 1,

    WL_BUFFER_DESTROY        = 0,
    WL_BUFFER_EV_RELEASE     = 0,

    WL_SURFACE_DESTROY       = 0,
    WL_SURFACE_ATTACH        = 1,
    WL_SURFACE_DAMAGE        = 2,
    WL_SURFACE_COMMIT        = 6,

    XDG_WM_BASE_DESTROY         = 0,
    XDG_WM_BASE_GET_XDG_SURFACE = 2,
    XDG_WM_BASE_PONG            = 3,
    XDG_WM_BASE_EV_PING         = 0,

    XDG_SURFACE_DESTROY       = 0,
    XDG_SURFACE_GET_TOPLEVEL  = 1,
    XDG_SURFACE_ACK_CONFIGURE = 4,
    XDG_SURFACE_EV_CONFIGURE  = 0,

    XDG_TOPLEVEL_DESTROY       = 0,
    XDG_TOPLEVEL_SET_TITLE     = 2,
    XDG_TOPLEVEL_SET_APP_ID    = 3,
    XDG_TOPLEVEL_EV_CONFIGURE  = 0,
    XDG_TOPLEVEL_EV_CLOSE      = 1,

    WL_SEAT_GET_POINTER     = 0,
    WL_SEAT_GET_KEYBOARD    = 1,
    WL_SEAT_EV_CAPABILITIES = 0,
    WL_SEAT_CAP_POINTER     = 1,
    WL_SEAT_CAP_KEYBOARD    = 2,

    WL_POINTER_EV_ENTER     = 0,
    WL_POINTER_EV_LEAVE     = 1,
    WL_POINTER_EV_MOTION    = 2,
    WL_POINTER_EV_BUTTON    = 3,
    WL_POINTER_EV_AXIS      = 4,

    WL_KEYBOARD_EV_KEYMAP    = 0,
    WL_KEYBOARD_EV_ENTER     = 1,
    WL_KEYBOARD_EV_LEAVE     = 2,
    WL_KEYBOARD_EV_KEY       = 3,
    WL_KEYBOARD_EV_MODIFIERS = 4,
};

static int wl_fd = -1;
static uint32_t wl_next_id = 2;

static uint32_t wl_alloc_id(void) {
    uint32_t id = wl_next_id++;
    if (wl_next_id >= 0xff000000U) wl_next_id = 100;
    return id;
}

static bool wl_send_raw(const void *buf, size_t len, int pass_fd) {
    if (wl_fd < 0) return false;
    const uint8_t *p = buf;
    bool sent_fd = (pass_fd < 0);
    while (len > 0) {
        struct iovec iov = {.iov_base = (void *)p, .iov_len = len};
        struct msghdr msg = {.msg_iov = &iov, .msg_iovlen = 1};
        union {
            char buf[CMSG_SPACE(sizeof(int))];
            struct cmsghdr align;
        } ctrl;
        if (!sent_fd) {
            memset(&ctrl, 0, sizeof ctrl);
            msg.msg_control = ctrl.buf;
            msg.msg_controllen = sizeof ctrl.buf;
            struct cmsghdr *cm = CMSG_FIRSTHDR(&msg);
            cm->cmsg_level = SOL_SOCKET;
            cm->cmsg_type = SCM_RIGHTS;
            cm->cmsg_len = CMSG_LEN(sizeof(int));
            memcpy(CMSG_DATA(cm), &pass_fd, sizeof(int));
        }
        ssize_t n = sendmsg(wl_fd, &msg, MSG_NOSIGNAL);
        if (n < 0) {
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == EWOULDBLOCK) {
                struct pollfd pf = {.fd = wl_fd, .events = POLLOUT};
                poll(&pf, 1, 100);
                continue;
            }
            return false;
        }
        sent_fd = true;
        p += (size_t)n;
        len -= (size_t)n;
    }
    return true;
}

static size_t wl_pack_str(uint32_t *out, const char *s) {
    if (!s) {
        out[0] = 0;
        return 1;
    }
    uint32_t len = (uint32_t)strlen(s) + 1;
    uint32_t words = (len + 3) / 4;
    out[0] = len;
    out[words] = 0;
    memcpy(&out[1], s, len);
    return 1 + words;
}

static bool wl_send_msg(uint32_t obj, uint16_t op, const uint32_t *args, size_t nargs, int pass_fd) {
    uint32_t msg[128];
    if (2 + nargs > sizeof msg / sizeof *msg) return false;
    uint32_t bytes = (uint32_t)((2 + nargs) * 4);
    msg[0] = obj;
    msg[1] = (bytes << 16) | op;
    if (nargs) memcpy(&msg[2], args, nargs * 4);
    return wl_send_raw(msg, bytes, pass_fd);
}

/* ---- Globals & window state ----------------------------------------------- */

static uint32_t wl_registry_id;
static uint32_t wl_compositor_id, wl_shm_id, xdg_wm_base_id, wl_seat_id;
static uint32_t wl_compositor_name, wl_shm_name, xdg_wm_base_name, wl_seat_name;
static uint32_t wl_compositor_ver, wl_shm_ver, xdg_wm_base_ver, wl_seat_ver;
static uint32_t wl_pointer_id, wl_keyboard_id;
static uint32_t wl_sync_cb_id;
static bool wl_sync_done;
static bool wl_dead;

struct wlbuf {
    int fd;
    uint8_t *data;
    size_t size;
    uint32_t width, height;
    uint32_t pool_id, buf_id;
    uint64_t painted_version;
    bool busy;
};

struct wlwin {
    uint32_t id;
    uint32_t surface_id;
    uint32_t xdg_surface_id;
    uint32_t xdg_toplevel_id;
    struct wlbuf slots[2];
    int pending_slot;                      /* >= 0 if waiting for initial configure */
    uint32_t pending_rx, pending_ry, pending_rw, pending_rh;
    bool configured;
    int32_t cfg_width, cfg_height;
    uint32_t width, height;
    uint32_t flags, front;
    int32_t level;
    char title[256];
    struct wlwin *next;
};
static struct wlwin *wlwins;

/* Input focus & state */
static uint32_t ptr_win_id;
static double ptr_x, ptr_y;
static uint32_t ptr_buttons;               /* bit 0: left, bit 1: mid, bit 2: right */
static uint32_t kbd_win_id;
static uint32_t kbd_modifiers;

static struct wlwin *by_surface(uint32_t surf_id) {
    for (struct wlwin *w = wlwins; w; w = w->next)
        if (w->surface_id == surf_id) return w;
    return NULL;
}
static struct wlwin *by_xdg_surface(uint32_t xid) {
    for (struct wlwin *w = wlwins; w; w = w->next)
        if (w->xdg_surface_id == xid) return w;
    return NULL;
}
static struct wlwin *by_xdg_toplevel(uint32_t tid) {
    for (struct wlwin *w = wlwins; w; w = w->next)
        if (w->xdg_toplevel_id == tid) return w;
    return NULL;
}

static void free_slot(struct wlbuf *s) {
    if (s->buf_id) wl_send_msg(s->buf_id, WL_BUFFER_DESTROY, NULL, 0, -1);
    if (s->pool_id) wl_send_msg(s->pool_id, WL_SHM_POOL_DESTROY, NULL, 0, -1);
    if (s->data && s->data != MAP_FAILED) munmap(s->data, s->size);
    if (s->fd >= 0) close(s->fd);
    memset(s, 0, sizeof *s);
    s->fd = -1;
}

static bool ensure_slot(struct wlbuf *s, uint32_t w, uint32_t h, bool argb) {
    if (s->buf_id && s->width == w && s->height == h) return true;
    free_slot(s);
    size_t stride = (size_t)w * 4;
    size_t size = stride * h;
    if (!size) size = 4;
    int fd = create_memfd("bitten-wl-shm");
    if (fd < 0) return false;
    if (ftruncate(fd, (off_t)size) < 0) {
        close(fd);
        return false;
    }
    uint8_t *data = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (data == MAP_FAILED) {
        close(fd);
        return false;
    }
    uint32_t pool_id = wl_alloc_id();
    uint32_t buf_id = wl_alloc_id();
    uint32_t pool_args[2] = {pool_id, (uint32_t)size};
    if (!wl_send_msg(wl_shm_id, WL_SHM_CREATE_POOL, pool_args, 2, fd)) {
        munmap(data, size);
        close(fd);
        return false;
    }
    uint32_t fmt = argb ? WL_SHM_FORMAT_ARGB8888 : WL_SHM_FORMAT_XRGB8888;
    uint32_t buf_args[6] = {buf_id, 0, w, h, (uint32_t)stride, fmt};
    if (!wl_send_msg(pool_id, WL_SHM_POOL_CREATE_BUFFER, buf_args, 6, -1)) {
        wl_send_msg(pool_id, WL_SHM_POOL_DESTROY, NULL, 0, -1);
        munmap(data, size);
        close(fd);
        return false;
    }
    s->fd = fd;
    s->data = data;
    s->size = size;
    s->width = w;
    s->height = h;
    s->pool_id = pool_id;
    s->buf_id = buf_id;
    s->painted_version = 0;
    s->busy = false;
    return true;
}

static void destroy_wlwin(struct wlwin *w) {
    free_slot(&w->slots[0]);
    free_slot(&w->slots[1]);
    if (w->xdg_toplevel_id) wl_send_msg(w->xdg_toplevel_id, XDG_TOPLEVEL_DESTROY, NULL, 0, -1);
    if (w->xdg_surface_id) wl_send_msg(w->xdg_surface_id, XDG_SURFACE_DESTROY, NULL, 0, -1);
    if (w->surface_id) wl_send_msg(w->surface_id, WL_SURFACE_DESTROY, NULL, 0, -1);
    if (ptr_win_id == w->id) ptr_win_id = 0;
    if (kbd_win_id == w->id) kbd_win_id = 0;
    w->xdg_toplevel_id = 0;
    w->xdg_surface_id = 0;
    w->surface_id = 0;
    w->configured = false;
    w->pending_slot = -1;
}

static void set_wl_title(struct wlwin *w, const char *title) {
    if (!w->xdg_toplevel_id) return;
    uint32_t args[80];
    size_t n = wl_pack_str(args, title ? title : "");
    wl_send_msg(w->xdg_toplevel_id, XDG_TOPLEVEL_SET_TITLE, args, n, -1);
}

static void create_wlwin(struct wlwin *w, const struct window *dw) {
    w->slots[0].fd = -1;
    w->slots[1].fd = -1;
    w->pending_slot = -1;
    w->surface_id = wl_alloc_id();
    w->xdg_surface_id = wl_alloc_id();
    w->xdg_toplevel_id = wl_alloc_id();
    wl_send_msg(wl_compositor_id, WL_COMPOSITOR_CREATE_SURFACE, &w->surface_id, 1, -1);
    uint32_t xs_args[2] = {w->xdg_surface_id, w->surface_id};
    wl_send_msg(xdg_wm_base_id, XDG_WM_BASE_GET_XDG_SURFACE, xs_args, 2, -1);
    wl_send_msg(w->xdg_surface_id, XDG_SURFACE_GET_TOPLEVEL, &w->xdg_toplevel_id, 1, -1);
    snprintf(w->title, sizeof w->title, "%s", dw->title);
    set_wl_title(w, w->title);
    uint32_t app_args[16];
    size_t an = wl_pack_str(app_args, "bitten");
    wl_send_msg(w->xdg_toplevel_id, XDG_TOPLEVEL_SET_APP_ID, app_args, an, -1);
    /* Initial empty commit triggers compositor's xdg_surface.configure. */
    wl_send_msg(w->surface_id, WL_SURFACE_COMMIT, NULL, 0, -1);
}

static void commit_slot(struct wlwin *w, int idx, uint32_t rx, uint32_t ry, uint32_t rw, uint32_t rh) {
    struct wlbuf *s = &w->slots[idx];
    if (!s->buf_id || !w->surface_id) return;
    uint32_t attach_args[3] = {s->buf_id, 0, 0};
    wl_send_msg(w->surface_id, WL_SURFACE_ATTACH, attach_args, 3, -1);
    uint32_t dmg_args[4] = {rx, ry, rw, rh};
    wl_send_msg(w->surface_id, WL_SURFACE_DAMAGE, dmg_args, 4, -1);
    wl_send_msg(w->surface_id, WL_SURFACE_COMMIT, NULL, 0, -1);
    s->busy = true;
}

static void paint_slot_rect(struct wlbuf *s, const uint8_t *patch, bool argb,
                            uint32_t rx, uint32_t ry, uint32_t rw, uint32_t rh) {
    if (!s->data || !patch || !rw || !rh) return;
    uint32_t *base = (uint32_t *)s->data;
    for (uint32_t row = 0; row < rh; row++) {
        uint32_t *out = base + (size_t)(ry + row) * s->width + rx;
        const uint8_t *src = patch + (size_t)row * rw * 4;
        for (uint32_t col = 0; col < rw; col++) {
            const uint8_t *p = src + col * 4;
            uint32_t a = p[3], r, g, b;
            if (argb) {
                r = p[0] * a / 255; g = p[1] * a / 255; b = p[2] * a / 255;
            } else {
                r = (p[0] * a + 0xec * (255 - a)) / 255;
                g = (p[1] * a + 0xec * (255 - a)) / 255;
                b = (p[2] * a + 0xec * (255 - a)) / 255;
                a = 255;
            }
            out[col] = a << 24 | r << 16 | g << 8 | b;
        }
    }
}

/* ---- Input mapping (evdev -> Mac virtual key codes + US ASCII) ------------ */

#define K(code) ((code) + 1)
static const uint8_t WL_MAC_KEYS[128] = {
    [1] = K(53), [2] = K(18), [3] = K(19), [4] = K(20), [5] = K(21), [6] = K(23), [7] = K(22), [8] = K(26), [9] = K(28), [10] = K(25),
    [11] = K(29), [12] = K(27), [13] = K(24), [14] = K(51), [15] = K(48), [16] = K(12), [17] = K(13), [18] = K(14), [19] = K(15),
    [20] = K(17), [21] = K(16), [22] = K(32), [23] = K(34), [24] = K(31), [25] = K(35), [26] = K(33), [27] = K(30), [28] = K(36),
    [29] = K(59), [30] = K(0), [31] = K(1), [32] = K(2), [33] = K(3), [34] = K(5), [35] = K(4), [36] = K(38), [37] = K(40), [38] = K(37),
    [39] = K(41), [40] = K(39), [41] = K(50), [42] = K(56), [43] = K(42), [44] = K(6), [45] = K(7), [46] = K(8), [47] = K(9), [48] = K(11),
    [49] = K(45), [50] = K(46), [51] = K(43), [52] = K(47), [53] = K(44), [54] = K(60), [55] = K(67), [56] = K(58), [57] = K(49),
    [58] = K(57), [59] = K(122), [60] = K(120), [61] = K(99), [62] = K(118), [63] = K(96), [64] = K(97), [65] = K(98), [66] = K(100),
    [67] = K(101), [68] = K(109), [69] = K(71), [71] = K(89), [72] = K(91), [73] = K(92), [74] = K(78), [75] = K(86), [76] = K(87),
    [77] = K(88), [78] = K(69), [79] = K(83), [80] = K(84), [81] = K(85), [82] = K(82), [83] = K(65), [86] = K(10), [87] = K(103),
    [88] = K(111), [96] = K(76), [97] = K(62), [98] = K(75), [100] = K(61), [102] = K(115), [103] = K(126), [104] = K(116),
    [105] = K(123), [106] = K(124), [107] = K(119), [108] = K(125), [109] = K(121), [110] = K(114), [111] = K(117), [117] = K(81),
    [125] = K(55), [126] = K(54),
};

enum { WL_CAPS = 1 << 16, WL_SHIFT = 1 << 17, WL_CTRL = 1 << 18, WL_OPT = 1 << 19, WL_CMD = 1 << 20 };

static void evdev_chars(uint32_t evdev, uint32_t mods, char *out) {
    static const char normal[64] = {
        [1] = 0x1b, [2] = '1', [3] = '2', [4] = '3', [5] = '4', [6] = '5', [7] = '6', [8] = '7', [9] = '8',
        [10] = '9', [11] = '0', [12] = '-', [13] = '=', [14] = 0x7f, [15] = '\t', [16] = 'q', [17] = 'w',
        [18] = 'e', [19] = 'r', [20] = 't', [21] = 'y', [22] = 'u', [23] = 'i', [24] = 'o', [25] = 'p',
        [26] = '[', [27] = ']', [28] = '\r', [30] = 'a', [31] = 's', [32] = 'd', [33] = 'f', [34] = 'g',
        [35] = 'h', [36] = 'j', [37] = 'k', [38] = 'l', [39] = ';', [40] = '\'', [41] = '`', [43] = '\\',
        [44] = 'z', [45] = 'x', [46] = 'c', [47] = 'v', [48] = 'b', [49] = 'n', [50] = 'm', [51] = ',',
        [52] = '.', [53] = '/', [57] = ' ',
    };
    static const char shifted[64] = {
        [1] = 0x1b, [2] = '!', [3] = '@', [4] = '#', [5] = '$', [6] = '%', [7] = '^', [8] = '&', [9] = '*',
        [10] = '(', [11] = ')', [12] = '_', [13] = '+', [14] = 0x7f, [15] = '\t', [16] = 'Q', [17] = 'W',
        [18] = 'E', [19] = 'R', [20] = 'T', [21] = 'Y', [22] = 'U', [23] = 'I', [24] = 'O', [25] = 'P',
        [26] = '{', [27] = '}', [28] = '\r', [30] = 'A', [31] = 'S', [32] = 'D', [33] = 'F', [34] = 'G',
        [35] = 'H', [36] = 'J', [37] = 'K', [38] = 'L', [39] = ':', [40] = '"', [41] = '~', [43] = '|',
        [44] = 'Z', [45] = 'X', [46] = 'C', [47] = 'V', [48] = 'B', [49] = 'N', [50] = 'M', [51] = '<',
        [52] = '>', [53] = '?', [57] = ' ',
    };
    out[0] = 0;
    if (evdev == 96) { out[0] = '\x03'; out[1] = 0; return; }
    if (evdev >= 64) return;
    bool sh = (mods & WL_SHIFT) != 0;
    char c = sh ? shifted[evdev] : normal[evdev];
    if (!sh && (mods & WL_CAPS) && c >= 'a' && c <= 'z') c = (char)(c - 'a' + 'A');
    if (c) { out[0] = c; out[1] = 0; }
}

/* ---- Wire event dispatch -------------------------------------------------- */

static void handle_wl_event(uint32_t obj, uint16_t op, const uint32_t *payload, size_t nwords) {
    if (obj == WL_DISPLAY_ID) {
        if (op == WL_DISPLAY_EV_ERROR && nwords >= 3) {
            const char *msg = (nwords >= 4 && payload[2] > 0) ? (const char *)&payload[3] : "";
            dx_log(0, "display: wayland error obj=%u code=%u: %s", payload[0], payload[1], msg);
            wl_dead = true;
        }
        return;
    }
    if (obj == wl_sync_cb_id && op == WL_CALLBACK_EV_DONE) {
        wl_sync_done = true;
        wl_sync_cb_id = 0;
        return;
    }
    if (obj == wl_registry_id && op == WL_REGISTRY_EV_GLOBAL && nwords >= 3) {
        uint32_t name = payload[0];
        uint32_t slen = payload[1];
        size_t swords = (slen + 3) / 4;
        if (2 + swords >= nwords) return;
        const char *iface = slen ? (const char *)&payload[2] : "";
        uint32_t ver = payload[2 + swords];
        if (!strcmp(iface, "wl_compositor")) { wl_compositor_name = name; wl_compositor_ver = ver; }
        else if (!strcmp(iface, "wl_shm")) { wl_shm_name = name; wl_shm_ver = ver; }
        else if (!strcmp(iface, "xdg_wm_base")) { xdg_wm_base_name = name; xdg_wm_base_ver = ver; }
        else if (!strcmp(iface, "wl_seat")) { wl_seat_name = name; wl_seat_ver = ver; }
        return;
    }
    if (obj == xdg_wm_base_id && op == XDG_WM_BASE_EV_PING && nwords >= 1) {
        wl_send_msg(xdg_wm_base_id, XDG_WM_BASE_PONG, &payload[0], 1, -1);
        return;
    }
    if (obj == wl_seat_id && op == WL_SEAT_EV_CAPABILITIES && nwords >= 1) {
        uint32_t caps = payload[0];
        if ((caps & WL_SEAT_CAP_POINTER) && !wl_pointer_id) {
            wl_pointer_id = wl_alloc_id();
            wl_send_msg(wl_seat_id, WL_SEAT_GET_POINTER, &wl_pointer_id, 1, -1);
        }
        if ((caps & WL_SEAT_CAP_KEYBOARD) && !wl_keyboard_id) {
            wl_keyboard_id = wl_alloc_id();
            wl_send_msg(wl_seat_id, WL_SEAT_GET_KEYBOARD, &wl_keyboard_id, 1, -1);
        }
        return;
    }
    if (obj == wl_pointer_id) {
        if (op == WL_POINTER_EV_ENTER && nwords >= 4) {
            struct wlwin *w = by_surface(payload[1]);
            ptr_win_id = w ? w->id : 0;
            ptr_x = (double)(int32_t)payload[2] / 256.0;
            ptr_y = (double)(int32_t)payload[3] / 256.0;
            if (ptr_win_id) {
                struct bitten_display_event e = {
                    .type = EV_MOUSE_MOVED, .window = ptr_win_id,
                    .x = ptr_x, .y = ptr_y, .modifiers = kbd_modifiers,
                };
                display_push_event(&e);
            }
        } else if (op == WL_POINTER_EV_LEAVE && nwords >= 2) {
            struct wlwin *w = by_surface(payload[1]);
            if (w && ptr_win_id == w->id) ptr_win_id = 0;
        } else if (op == WL_POINTER_EV_MOTION && nwords >= 3) {
            ptr_x = (double)(int32_t)payload[1] / 256.0;
            ptr_y = (double)(int32_t)payload[2] / 256.0;
            if (ptr_win_id) {
                struct bitten_display_event e = {
                    .type = ptr_buttons ? EV_MOUSE_DRAGGED : EV_MOUSE_MOVED,
                    .window = ptr_win_id, .x = ptr_x, .y = ptr_y,
                    .button = (ptr_buttons & 1) ? 0 : (ptr_buttons & 4) ? 2 : (ptr_buttons & 2) ? 1 : 0,
                    .modifiers = kbd_modifiers,
                };
                display_push_event(&e);
            }
        } else if (op == WL_POINTER_EV_BUTTON && nwords >= 4) {
            uint32_t btn = payload[2], state = payload[3];
            uint32_t mac_btn = btn == 0x110 ? 0 : btn == 0x111 ? 2 : btn == 0x112 ? 1 : 99;
            if (mac_btn <= 2 && ptr_win_id) {
                if (state) ptr_buttons |= (1u << mac_btn);
                else ptr_buttons &= ~(1u << mac_btn);
                struct bitten_display_event e = {
                    .type = state ? EV_MOUSE_DOWN : EV_MOUSE_UP,
                    .window = ptr_win_id, .x = ptr_x, .y = ptr_y,
                    .button = mac_btn, .modifiers = kbd_modifiers,
                };
                display_push_event(&e);
            }
        } else if (op == WL_POINTER_EV_AXIS && nwords >= 3 && ptr_win_id) {
            uint32_t axis = payload[1];
            double delta = -(double)(int32_t)payload[2] / 256.0 * 3.0;
            struct bitten_display_event e = {
                .type = EV_SCROLL, .window = ptr_win_id,
                .x = ptr_x, .y = ptr_y,
                .dx = axis == 1 ? delta : 0.0,
                .dy = axis == 0 ? delta : 0.0,
                .modifiers = kbd_modifiers,
            };
            display_push_event(&e);
        }
        return;
    }
    if (obj == wl_keyboard_id) {
        if (op == WL_KEYBOARD_EV_ENTER && nwords >= 2) {
            struct wlwin *w = by_surface(payload[1]);
            kbd_win_id = w ? w->id : 0;
        } else if (op == WL_KEYBOARD_EV_LEAVE && nwords >= 2) {
            struct wlwin *w = by_surface(payload[1]);
            if (w && kbd_win_id == w->id) kbd_win_id = 0;
        } else if (op == WL_KEYBOARD_EV_MODIFIERS && nwords >= 4) {
            uint32_t dep = payload[1], locked = payload[3];
            kbd_modifiers = ((dep & 1) ? WL_SHIFT : 0) | ((locked & 2) ? WL_CAPS : 0) |
                            ((dep & 4) ? WL_CTRL : 0) | ((dep & 8) ? WL_OPT : 0) |
                            ((dep & 64) ? WL_CMD : 0);
        } else if (op == WL_KEYBOARD_EV_KEY && nwords >= 4 && kbd_win_id) {
            uint32_t evdev = payload[2], state = payload[3];
            if (evdev < 128 && WL_MAC_KEYS[evdev]) {
                struct bitten_display_event e = {
                    .type = state ? EV_KEY_DOWN : EV_KEY_UP,
                    .window = kbd_win_id,
                    .key_code = WL_MAC_KEYS[evdev] - 1u,
                    .modifiers = kbd_modifiers,
                };
                evdev_chars(evdev, kbd_modifiers, e.characters);
                display_push_event(&e);
            }
        }
        return;
    }
    /* Window-scoped objects */
    struct wlwin *w = by_xdg_surface(obj);
    if (w && op == XDG_SURFACE_EV_CONFIGURE && nwords >= 1) {
        wl_send_msg(w->xdg_surface_id, XDG_SURFACE_ACK_CONFIGURE, &payload[0], 1, -1);
        w->configured = true;
        if (w->cfg_width > 0 && w->cfg_height > 0 &&
            ((uint32_t)w->cfg_width != w->width || (uint32_t)w->cfg_height != w->height)) {
            struct bitten_display_event e = {
                .type = EV_RESIZE, .window = w->id,
                .width = w->cfg_width, .height = w->cfg_height,
            };
            display_push_event(&e);
        }
        w->cfg_width = 0;
        w->cfg_height = 0;
        if (w->pending_slot >= 0) {
            commit_slot(w, w->pending_slot, w->pending_rx, w->pending_ry, w->pending_rw, w->pending_rh);
            w->pending_slot = -1;
        }
        return;
    }
    w = by_xdg_toplevel(obj);
    if (w) {
        if (op == XDG_TOPLEVEL_EV_CONFIGURE && nwords >= 2) {
            w->cfg_width = (int32_t)payload[0];
            w->cfg_height = (int32_t)payload[1];
        } else if (op == XDG_TOPLEVEL_EV_CLOSE) {
            struct bitten_display_event e = {.type = EV_CLOSE, .window = w->id};
            display_push_event(&e);
        }
        return;
    }
    /* Check wl_buffer.release */
    for (struct wlwin *ww = wlwins; ww; ww = ww->next) {
        for (int i = 0; i < 2; i++) {
            if (ww->slots[i].buf_id == obj && op == WL_BUFFER_EV_RELEASE) {
                ww->slots[i].busy = false;
                return;
            }
        }
    }
}

static uint8_t wl_rxbuf[16384];
static size_t wl_rxlen;

static bool wl_drain_events(bool block_once) {
    for (;;) {
        if (block_once) {
            struct pollfd pf = {.fd = wl_fd, .events = POLLIN};
            if (poll(&pf, 1, 2000) <= 0) return false;
            block_once = false;
        }
        struct iovec iov = {.iov_base = wl_rxbuf + wl_rxlen, .iov_len = sizeof wl_rxbuf - wl_rxlen};
        union {
            char buf[CMSG_SPACE(sizeof(int) * 16)];
            struct cmsghdr align;
        } ctrl;
        struct msghdr msg = {.msg_iov = &iov, .msg_iovlen = 1, .msg_control = ctrl.buf, .msg_controllen = sizeof ctrl.buf};
        ssize_t n = recvmsg(wl_fd, &msg, MSG_DONTWAIT | MSG_CMSG_CLOEXEC);
        /* Close any received SCM_RIGHTS fds (e.g., wl_keyboard.keymap) to avoid leaks. */
        for (struct cmsghdr *cm = CMSG_FIRSTHDR(&msg); cm; cm = CMSG_NXTHDR(&msg, cm)) {
            if (cm->cmsg_level == SOL_SOCKET && cm->cmsg_type == SCM_RIGHTS) {
                size_t nfds = (cm->cmsg_len - CMSG_LEN(0)) / sizeof(int);
                int fds[16];
                if (nfds > 16) nfds = 16;
                memcpy(fds, CMSG_DATA(cm), nfds * sizeof(int));
                for (size_t i = 0; i < nfds; i++) close(fds[i]);
            }
        }
        if (n < 0) {
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == EWOULDBLOCK) break;
            wl_dead = true;
            return false;
        }
        if (n == 0) {
            wl_dead = true;
            return false;
        }
        wl_rxlen += (size_t)n;
        size_t off = 0;
        while (wl_rxlen - off >= 8) {
            uint32_t hdr[2];
            memcpy(hdr, wl_rxbuf + off, 8);
            uint32_t obj = hdr[0];
            uint16_t op = (uint16_t)(hdr[1] & 0xffffu);
            uint32_t size = hdr[1] >> 16;
            if (size < 8 || (size & 3) || size > sizeof wl_rxbuf) { wl_dead = true; return false; }
            if (wl_rxlen - off < size) break;
            uint32_t payload[512];
            size_t nwords = (size - 8) / 4;
            if (nwords <= 512) {
                if (nwords) memcpy(payload, wl_rxbuf + off + 8, nwords * 4);
                handle_wl_event(obj, op, payload, nwords);
            }
            off += size;
        }
        if (off) {
            memmove(wl_rxbuf, wl_rxbuf + off, wl_rxlen - off);
            wl_rxlen -= off;
        }
        if (wl_dead) return false;
    }
    return true;
}

static bool wl_roundtrip(void) {
    wl_sync_done = false;
    wl_sync_cb_id = wl_alloc_id();
    if (!wl_send_msg(WL_DISPLAY_ID, WL_DISPLAY_SYNC, &wl_sync_cb_id, 1, -1)) return false;
    while (!wl_sync_done && !wl_dead) {
        if (!wl_drain_events(true)) return false;
    }
    return wl_sync_done && !wl_dead;
}

static bool wl_bind_global(uint32_t name, const char *iface, uint32_t ver, uint32_t new_id) {
    uint32_t args[32];
    args[0] = name;
    size_t n = 1 + wl_pack_str(&args[1], iface);
    args[n++] = ver;
    args[n++] = new_id;
    return wl_send_msg(wl_registry_id, WL_REGISTRY_BIND, args, n, -1);
}

/* ---- Sync display windows -> Wayland surfaces ----------------------------- */

static void sync_wl_windows(void) {
    static uint64_t seen;
    struct snap {
        struct window w;
        uint8_t *patch;
        int slot_idx;
        uint32_t rx, ry, rw, rh;
        bool has_patch;
    };
    struct snap *snaps = NULL;
    size_t nsnaps = 0;

    pthread_mutex_lock(&display_lock);
    if (display_version == seen) {
        pthread_mutex_unlock(&display_lock);
        return;
    }
    uint64_t since = seen;
    seen = display_version;
    size_t nw = 0;
    for (struct window *w = display_windows; w; w = w->next)
        if (w->version > since) nw++;
    if (nw) {
        snaps = calloc(nw, sizeof *snaps);
        if (snaps) {
            for (struct window *w = display_windows; w; w = w->next) {
                if (w->version <= since) continue;
                struct snap *s = &snaps[nsnaps++];
                s->w = *w;
                s->w.rgba = NULL;
                if (!w->closed && w->rgba && w->width && w->height) {
                    int slot_idx = 0;
                    uint64_t slot_ver = 0;
                    for (struct wlwin *ww = wlwins; ww; ww = ww->next) {
                        if (ww->id == w->id) {
                            slot_idx = ww->slots[0].busy && !ww->slots[1].busy ? 1 : 0;
                            struct wlbuf *sl = &ww->slots[slot_idx];
                            if (sl->buf_id && sl->width == w->width && sl->height == w->height &&
                                ((ww->flags & 2) == (w->flags & 2))) {
                                slot_ver = sl->painted_version;
                            }
                            break;
                        }
                    }
                    uint32_t rx = 0, ry = 0, rw = w->width, rh = w->height;
                    if (!display_dirty_rect(w, slot_ver, &rx, &ry, &rw, &rh)) continue;
                    size_t bytes = (size_t)rw * rh * 4;
                    s->patch = malloc(bytes);
                    if (s->patch) {
                        if (rx == 0 && rw == w->width) {
                            memcpy(s->patch, w->rgba + (size_t)ry * w->width * 4, bytes);
                        } else {
                            for (uint32_t r = 0; r < rh; r++)
                                memcpy(s->patch + (size_t)r * rw * 4,
                                       w->rgba + ((size_t)(ry + r) * w->width + rx) * 4, (size_t)rw * 4);
                        }
                        s->slot_idx = slot_idx;
                        s->rx = rx; s->ry = ry; s->rw = rw; s->rh = rh;
                        s->has_patch = true;
                    }
                }
            }
        }
    }
    pthread_mutex_unlock(&display_lock);

    for (size_t i = 0; i < nsnaps; i++) {
        struct window *dw = &snaps[i].w;
        struct wlwin **pp = &wlwins;
        while (*pp && (*pp)->id != dw->id) pp = &(*pp)->next;
        struct wlwin *ww = *pp;
        if (dw->closed) {
            if (ww) {
                *pp = ww->next;
                destroy_wlwin(ww);
                free(ww);
            }
            free(snaps[i].patch);
            continue;
        }
        if (!snaps[i].has_patch) { free(snaps[i].patch); continue; }
        if (!ww) {
            ww = calloc(1, sizeof *ww);
            if (!ww) { free(snaps[i].patch); continue; }
            ww->id = dw->id;
            ww->pending_slot = -1;
            ww->slots[0].fd = -1;
            ww->slots[1].fd = -1;
            ww->next = wlwins;
            wlwins = ww;
        }
        if (!ww->surface_id) create_wlwin(ww, dw);
        if (strcmp(ww->title, dw->title)) {
            snprintf(ww->title, sizeof ww->title, "%s", dw->title);
            set_wl_title(ww, ww->title);
        }
        bool argb = (dw->flags & 2) != 0;
        if ((ww->flags & 2) != (dw->flags & 2)) {
            free_slot(&ww->slots[0]);
            free_slot(&ww->slots[1]);
        }
        ww->flags = dw->flags;
        ww->level = dw->level;
        ww->front = dw->front;
        ww->width = dw->width;
        ww->height = dw->height;
        int idx = snaps[i].slot_idx;
        if (ensure_slot(&ww->slots[idx], dw->width, dw->height, argb)) {
            paint_slot_rect(&ww->slots[idx], snaps[i].patch, argb,
                            snaps[i].rx, snaps[i].ry, snaps[i].rw, snaps[i].rh);
            ww->slots[idx].painted_version = dw->version;
            if (ww->configured) {
                commit_slot(ww, idx, snaps[i].rx, snaps[i].ry, snaps[i].rw, snaps[i].rh);
            } else {
                ww->pending_slot = idx;
                ww->pending_rx = 0; ww->pending_ry = 0;
                ww->pending_rw = dw->width; ww->pending_rh = dw->height;
            }
        }
        free(snaps[i].patch);
    }
    free(snaps);
}

static void *wl_viewer(void *arg) {
    struct pollfd fds[2] = {{wl_fd, POLLIN, 0}, {display_wayland_wake_fd, POLLIN, 0}};
    while (!wl_dead) {
        sync_wl_windows();
        wl_drain_events(false);
        if (wl_dead) break;
        if (poll(fds, 2, -1) < 0) continue;
        if (fds[1].revents & POLLIN) {
            uint64_t drain;
            (void)!read(display_wayland_wake_fd, &drain, sizeof drain);
        }
    }
    return arg;
}

bool display_wayland_start(void) {
    const char *disp = getenv("WAYLAND_DISPLAY");
    if (!disp || !*disp) return false;
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    if (disp[0] == '/') {
        if (strlen(disp) >= sizeof addr.sun_path) return false;
        strcpy(addr.sun_path, disp);
    } else {
        const char *rt = getenv("XDG_RUNTIME_DIR");
        if (!rt || !*rt) return false;
        int n = snprintf(addr.sun_path, sizeof addr.sun_path, "%s/%s", rt, disp);
        if (n <= 0 || (size_t)n >= sizeof addr.sun_path) return false;
    }
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return false;
    if (connect(fd, (struct sockaddr *)&addr, sizeof addr) < 0) {
        close(fd);
        return false;
    }
    wl_fd = fd;
    wl_dead = false;
    wl_rxlen = 0;
    wl_next_id = 2;
    wl_compositor_id = wl_shm_id = xdg_wm_base_id = wl_seat_id = 0;
    wl_compositor_name = wl_shm_name = xdg_wm_base_name = wl_seat_name = 0;
    wl_pointer_id = wl_keyboard_id = 0;

    wl_registry_id = wl_alloc_id();
    if (!wl_send_msg(WL_DISPLAY_ID, WL_DISPLAY_GET_REGISTRY, &wl_registry_id, 1, -1) || !wl_roundtrip()) {
        close(wl_fd); wl_fd = -1;
        return false;
    }
    if (!wl_compositor_name || !wl_shm_name || !xdg_wm_base_name) {
        dx_log(0, "display: wayland compositor missing required globals (compositor/shm/xdg_wm_base)");
        close(wl_fd); wl_fd = -1;
        return false;
    }
    wl_compositor_id = wl_alloc_id();
    wl_bind_global(wl_compositor_name, "wl_compositor", wl_compositor_ver < 4 ? wl_compositor_ver : 4, wl_compositor_id);
    wl_shm_id = wl_alloc_id();
    wl_bind_global(wl_shm_name, "wl_shm", 1, wl_shm_id);
    xdg_wm_base_id = wl_alloc_id();
    wl_bind_global(xdg_wm_base_name, "xdg_wm_base", xdg_wm_base_ver < 2 ? xdg_wm_base_ver : 2, xdg_wm_base_id);
    if (wl_seat_name) {
        wl_seat_id = wl_alloc_id();
        wl_bind_global(wl_seat_name, "wl_seat", wl_seat_ver < 5 ? wl_seat_ver : 5, wl_seat_id);
    }
    if (!wl_roundtrip()) {
        close(wl_fd); wl_fd = -1;
        return false;
    }
    display_wayland_wake_fd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    pthread_t t;
    if (display_wayland_wake_fd < 0 || pthread_create(&t, NULL, wl_viewer, NULL)) {
        if (display_wayland_wake_fd >= 0) { close(display_wayland_wake_fd); display_wayland_wake_fd = -1; }
        close(wl_fd); wl_fd = -1;
        return false;
    }
    pthread_detach(t);
    dx_log(0, "display: windows natively on Wayland (%s)", addr.sun_path);
    return true;
}
