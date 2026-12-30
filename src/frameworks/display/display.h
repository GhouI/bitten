/* The display's shared state, for its viewers: the browser page
 * (display.c) and X11 windows (x11.c). Guarded by display_lock; every
 * change bumps display_version and calls display_changed(). */
#pragma once
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>

struct window {
    uint32_t id;
    int32_t x, y;
    uint32_t width, height;
    char title[256];
    uint32_t flags;                        /* BITTEN_DISPLAY_BORDERLESS, _TRANSPARENT */
    int32_t level;                         /* NSWindow level: 0 normal, 3 floating, 101 pop-up menu, ... */
    uint32_t front;                        /* bumped by each order-front */
    uint8_t *rgba;                         /* straight alpha; NULL until the first frame */
    uint64_t version;
    /* Since full_version, only these rects changed (each at its version):
     * a viewer that saw full_version or later needs just their union. */
    uint64_t full_version;
    struct { uint64_t version; uint32_t x, y, w, h; } damage[16];
    int ndamage;
    bool closed;
    struct window *next;
};

struct bitten_display_event {
    uint32_t type;                         /* see enum below */
    uint32_t window;
    double x, y;                           /* in the window, origin top left; EV_MOVE: on the screen */
    double dx, dy;                         /* scroll deltas */
    uint32_t button;
    uint32_t modifiers;                    /* NSEventModifierFlags bits */
    uint32_t key_code;                     /* Mac virtual key code */
    char characters[32];                   /* UTF-8 */
    double width, height;                  /* resize */
};

enum {
    EV_MOUSE_DOWN = 1, EV_MOUSE_UP = 2, EV_MOUSE_MOVED = 3, EV_MOUSE_DRAGGED = 4, EV_SCROLL = 5,
    EV_KEY_DOWN = 6, EV_KEY_UP = 7, EV_CLOSE = 8, EV_RESIZE = 9, EV_MOVE = 10,
    EV_MINIATURIZE = 11, EV_ZOOM = 12, EV_DEMINIATURIZE = 13,   /* the title bar's buttons, the dock's chips */
    EV_ACTIVATION = 14, EV_WORKAREA = 15, EV_BAR_EDGE = 16, EV_MENU_CANCEL = 17,
};

extern pthread_mutex_t display_lock;
extern struct window *display_windows;
extern uint64_t display_version;
extern uint32_t display_key;               /* the window the program types into; 0 before there is one */

void display_changed(void);                /* with display_lock held */
void display_push_event(const struct bitten_display_event *e);
int display_press_timeout(int timeout_ms);
/* Event taps and event sources (coregraphics/eventtap.c) see each event
 * first; false when a tap keeps it. */
bool cg_event_arrives(struct bitten_display_event *e);

/* Show the windows as X11 windows on $DISPLAY; false when that is not
 * possible (no libX11, no server), and the browser page is used instead. */
bool display_x11_start(void);
/* The size of its screen, before or after it has started. */
bool display_x11_screen(double *width, double *height);
bool display_x11_workarea(double *rect);
/* Readable when the X11 viewer should look at the windows again; -1 when none. */
extern int display_x11_wake_fd;

/* Show the windows natively on Wayland ($WAYLAND_DISPLAY); false when
 * no Wayland compositor is reachable. */
bool display_wayland_start(void);
/* Readable when the Wayland viewer should look at the windows again; -1 when none. */
extern int display_wayland_wake_fd;

/* Compute the dirty rect to repaint for a viewer whose buffer is at `since`
 * (0 for a fresh buffer). Returns false if nothing changed; sets (rx,ry,rw,rh)
 * clamped to (w->width, w->height) otherwise. */
static inline bool display_dirty_rect(const struct window *w, uint64_t since,
                                      uint32_t *rx, uint32_t *ry, uint32_t *rw, uint32_t *rh) {
    if (!w->width || !w->height) return false;
    if (since >= w->version) return false;
    if (since < w->full_version || w->ndamage == 0) {
        *rx = 0; *ry = 0; *rw = w->width; *rh = w->height;
        return true;
    }
    uint32_t x0 = w->width, y0 = w->height, x1 = 0, y1 = 0;
    for (int i = 0; i < w->ndamage; i++) {
        if (w->damage[i].version <= since) continue;
        uint32_t dx = w->damage[i].x, dy = w->damage[i].y;
        uint32_t dw = w->damage[i].w, dh = w->damage[i].h;
        if (!dw || !dh) continue;
        if (dx < x0) x0 = dx;
        if (dy < y0) y0 = dy;
        if (dx + dw > x1) x1 = dx + dw;
        if (dy + dh > y1) y1 = dy + dh;
    }
    if (x0 >= x1 || y0 >= y1) return false;
    if (x1 > w->width) x1 = w->width;
    if (y1 > w->height) y1 = w->height;
    *rx = x0; *ry = y0; *rw = x1 - x0; *rh = y1 - y0;
    return true;
}
