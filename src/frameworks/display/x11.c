/* The display as X11 windows: each Mac window becomes a window on
 * $DISPLAY, drawn from the frames AppKit presents, with mouse, scroll and
 * keyboard input sent back as the browser page sends it. Chosen with
 * BITTEN_DISPLAY=x11. libX11 is loaded at run time, so mrun does not need
 * it unless this is used; the decision is in docs/DECISIONS.md.
 *
 * Keys are mapped by position (as the page maps KeyboardEvent.code) to Mac
 * virtual key codes; Super is Command, Alt is Option. */
#include "display.h"
#include "dx.h"
#include "../coregraphics/cg.h"

#if __has_include(<X11/Xlib.h>)
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <dlfcn.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/ipc.h>
#include <sys/shm.h>
#include <unistd.h>

#define X_FUNCS(F)                                                                                      \
    F(XOpenDisplay) F(XInternAtom) F(XMatchVisualInfo) F(XCreateColormap) F(XCreateWindow)             \
    F(XDestroyWindow) F(XChangeProperty) F(XSetWMProtocols) F(XSetWMNormalHints) F(XStoreName)          \
    F(XMapRaised) F(XRaiseWindow) F(XResizeWindow) F(XMoveWindow) F(XCreateGC) F(XFreeGC) F(XCreateImage) F(XPutImage) \
    F(XPending) F(XNextEvent) F(XFlush) F(XSync) F(XSetErrorHandler) F(XLookupString)                   \
    F(XTranslateCoordinates) F(XGetSelectionOwner) F(XSendEvent) F(XSetSelectionOwner)                   \
    F(XGetWindowProperty) F(XSelectInput) F(XFree) F(XGrabPointer) F(XUngrabPointer)                    \
    F(XGrabKeyboard) F(XUngrabKeyboard)
#define DECLARE(f) static __typeof__(&f) p##f;
X_FUNCS(DECLARE)

/* MIT-SHM ABI (stable since X11R5) — loaded via dlopen("libXext.so.6") so no
 * build-time XShm.h header is required. */
typedef struct {
    unsigned long shmseg;
    int shmid;
    char *shmaddr;
    Bool readOnly;
} BittenXShmSegmentInfo;

static Bool (*pXShmQueryExtension)(Display *);
static XImage *(*pXShmCreateImage)(Display *, Visual *, unsigned int, int, char *, BittenXShmSegmentInfo *,
                                   unsigned int, unsigned int);
static Status (*pXShmAttach)(Display *, BittenXShmSegmentInfo *);
static Status (*pXShmDetach)(Display *, BittenXShmSegmentInfo *);
static Status (*pXShmPutImage)(Display *, Drawable, GC, XImage *, int, int, int, int, unsigned int, unsigned int, Bool);
/* The SHAPE extension, likewise. */
static Bool (*pXShapeQueryExtension)(Display *, int *, int *);
static void (*pXShapeCombineRectangles)(Display *, Window, int, int, int, XRectangle *, int, int, int);
static void (*pXShapeCombineMask)(Display *, Window, int, int, int, Pixmap, int);
static bool xshape_available;
static bool xshm_available;
static bool xshm_error_seen;

static int xshm_err_handler(Display *d, XErrorEvent *ev) {
    (void)d; (void)ev;
    xshm_error_seen = true;
    return 0;
}

static Display *dpy;
static Window root;
static Visual *visual24, *visual32;
static Colormap colormap32;
static Atom wm_delete, wm_protocols, net_wm_name, utf8_string, motif_hints, net_wm_state, net_wm_state_above,
    net_wm_type, net_wm_type_menu, net_wm_user_time, net_active_window, compositor,
    workarea, desktop, bar_owner, dock;

enum { MENU_BAR = 2048, TRACKING_MENU = 4096, STATUS_ONLY = 8192 };
static pthread_mutex_t geometry_lock = PTHREAD_MUTEX_INITIALIZER;
static int screen_width, screen_height;
static double usable[4];

typedef struct {
    Atom name;
    Bool primary, automatic;
    int outputs, x, y, width, height, mm_width, mm_height;
    XID *ids;
} Monitor;
static Monitor *(*get_monitors)(Display *, Window, Bool, int *);
static void (*free_monitors)(Monitor *);

static bool cardinals(Atom property, long offset, long count, unsigned long *out) {
    Atom type;
    int bits;
    unsigned long n, rest;
    unsigned char *data = NULL;
    bool ok = pXGetWindowProperty(dpy, root, property, offset, count, False, XA_CARDINAL,
                                  &type, &bits, &n, &rest, &data) == Success &&
              type == XA_CARDINAL && bits == 32 && n == (unsigned long)count;
    if (ok) memcpy(out, data, n * sizeof *out);
    if (data) pXFree(data);
    return ok;
}

static void geometry(int width, int height) {
    unsigned long index = 0, area[4];
    int left = 0, top = 0, right = width, bottom = height;
    cardinals(desktop, 0, 1, &index);
    if (index < 65536 && cardinals(workarea, index * 4, 4, area) &&
        area[2] && area[3] && area[0] + area[2] <= (unsigned)width && area[1] + area[3] <= (unsigned)height) {
        left = area[0]; top = area[1];
        right = left + area[2]; bottom = top + area[3];
    }
    if (get_monitors && free_monitors) {
        int n = 0;
        Monitor *monitors = get_monitors(dpy, root, True, &n);
        if (monitors && n > 1) {
            Monitor *m = monitors;
            for (int i = 1; i < n; i++) if (monitors[i].primary) m = &monitors[i];
            if (m->x < right && m->y < bottom && m->x + m->width > left && m->y + m->height > top) {
                if (left < m->x) left = m->x;
                if (top < m->y) top = m->y;
                if (right > m->x + m->width) right = m->x + m->width;
                if (bottom > m->y + m->height) bottom = m->y + m->height;
            }
        }
        if (monitors) free_monitors(monitors);
    }
    double rect[] = {left, height - bottom, right - left, bottom - top};
    pthread_mutex_lock(&geometry_lock);
    bool changed = screen_width && (screen_width != width || screen_height != height || memcmp(usable, rect, sizeof rect));
    screen_width = width;
    screen_height = height;
    memcpy(usable, rect, sizeof rect);
    pthread_mutex_unlock(&geometry_lock);
    if (changed) display_push_event(&(struct bitten_display_event){.type = EV_WORKAREA});
}

struct xwin {
    uint32_t id;
    Window xw;
    GC gc;
    XImage *image;
    bool using_shm;
    BittenXShmSegmentInfo shm_info;
    uint64_t painted_version;              /* last window version converted into image */
    uint32_t width, height;                /* the last frame's size */
    uint32_t flags, front;
    int32_t level;
    bool cut_out;                          /* shaped, for want of a compositor */
    int x, y;                              /* where the window is on the screen, as last known */
    int asked_x, asked_y;                  /* where the program last had it */
    XPoint told[32];                       /* moves the program was told of and has yet to follow */
    unsigned ntold;
    char title[256];
    struct xwin *next;
};
static struct xwin *xwins;
static uint32_t key;                       /* the program's key window */
static bool key_moved;                     /* the X focus has yet to follow it */
static struct xwin *focused;               /* the window with the X focus, when it is one of these */
static Time pressed;                       /* when a key or button last went down */

static struct xwin *by_window(Window xw) {
    for (struct xwin *x = xwins; x; x = x->next)
        if (x->xw == xw) return x;
    return NULL;
}

static void free_image(struct xwin *x) {
    if (!x->image) return;
    if (x->using_shm) {
        pXShmDetach(dpy, &x->shm_info);
        pXSync(dpy, False);
        XDestroyImage(x->image);
        if (x->shm_info.shmaddr && x->shm_info.shmaddr != (char *)-1) shmdt(x->shm_info.shmaddr);
        x->using_shm = false;
        memset(&x->shm_info, 0, sizeof x->shm_info);
    } else {
        free(x->image->data);
        x->image->data = NULL;
        XDestroyImage(x->image);
    }
    x->image = NULL;
    x->painted_version = 0;
}

static void destroy(struct xwin *x) {
    free_image(x);
    if (x->gc) pXFreeGC(dpy, x->gc);
    if (x->xw) pXDestroyWindow(dpy, x->xw);
    if (focused == x) focused = NULL;
    x->gc = NULL;
    x->xw = 0;
    x->cut_out = false;
}

static bool popup(int32_t level) { return level >= 101; }       /* NSPopUpMenuWindowLevel and up */
static bool see_through(uint32_t flags) { return (flags & 2) && visual32; }
static bool same_surface(const struct xwin *x, const struct window *w) {
    return see_through(x->flags) == see_through(w->flags) && popup(x->level) == popup(w->level) &&
           !((x->flags ^ w->flags) & (1 | MENU_BAR | STATUS_ONLY));
}

/* The key window as X can focus it: menus are outside the window manager. */
static struct xwin *key_window(void) {
    for (struct xwin *x = xwins; x; x = x->next)
        if (x->id == key) return x->xw && !popup(x->level) ? x : NULL;
    return NULL;
}

/* The X focus goes to the key window once one of these windows has it: the
 * program's choice of window never takes the focus from other programs. */
static void focus_key_window(void) {
    struct xwin *x = key_window();
    if (!key_moved || !focused || !x) return;
    key_moved = false;
    if (x == focused) return;
    XEvent e = {.xclient = {.type = ClientMessage, .window = x->xw, .message_type = net_active_window, .format = 32}};
    e.xclient.data.l[0] = 1;                                /* from an application */
    e.xclient.data.l[1] = (long)pressed;
    e.xclient.data.l[2] = (long)focused->xw;
    pXSendEvent(dpy, root, False, SubstructureRedirectMask | SubstructureNotifyMask, &e);
}

static bool above(const struct xwin *a, const struct xwin *b) {
    return a->level != b->level ? a->level > b->level : a->front > b->front;
}
/* Brings a window to its place in the program's order: X can only put it
 * on top, so those that belong above it follow, lowest first. */
static void restack(struct xwin *x) {
    for (struct xwin *next; x; x = next) {
        pXRaiseWindow(dpy, x->xw);
        next = NULL;
        for (struct xwin *o = xwins; o; o = o->next)
            if (o->xw && above(o, x) && (!next || above(next, o))) next = o;
    }
}

static void create(struct xwin *x, const struct window *w) {
    bool argb = see_through(w->flags);
    XSetWindowAttributes a = {0};
    a.colormap = argb ? colormap32 : DefaultColormap(dpy, DefaultScreen(dpy));
    a.border_pixel = 0;
    a.background_pixel = argb ? 0 : 0xececec;
    a.override_redirect = popup(w->level) || (w->flags & MENU_BAR);
    a.event_mask = ExposureMask | ButtonPressMask | ButtonReleaseMask | PointerMotionMask | KeyPressMask |
                   KeyReleaseMask | StructureNotifyMask | FocusChangeMask;
    if (w->flags & MENU_BAR) a.event_mask |= EnterWindowMask | LeaveWindowMask;
    unsigned int w_px = w->width ? w->width : 1, h_px = w->height ? w->height : 1;
    x->xw = pXCreateWindow(dpy, root, w->x, w->y, w_px, h_px, 0, argb ? 32 : DefaultDepth(dpy, DefaultScreen(dpy)),
                           InputOutput, argb ? visual32 : visual24,
                           CWColormap | CWBorderPixel | CWBackPixel | CWOverrideRedirect | CWEventMask, &a);
    x->gc = pXCreateGC(dpy, x->xw, 0, NULL);
    x->x = x->asked_x = w->x;
    x->y = x->asked_y = w->y;
    x->ntold = 0;
    x->flags = w->flags;
    x->level = w->level;
    x->front = w->front;
    x->title[0] = 0;
    pXSetWMProtocols(dpy, x->xw, &wm_delete, 1);
    /* What the program places is what it draws: the title bar goes above that. */
    XSizeHints hints = {.flags = USPosition | PPosition | PWinGravity, .x = w->x, .y = w->y, .win_gravity = StaticGravity};
    pXSetWMNormalHints(dpy, x->xw, &hints);
    pXChangeProperty(dpy, x->xw, XA_WM_CLASS, XA_STRING, 8, PropModeReplace, (const unsigned char *)"bitten\0Bitten", 14);
    if (w->flags & MENU_BAR) {
        pXChangeProperty(dpy, x->xw, net_wm_type, XA_ATOM, 32, PropModeReplace, (unsigned char *)&dock, 1);
        if (!(w->flags & STATUS_ONLY)) pXSetSelectionOwner(dpy, bar_owner, x->xw, CurrentTime);
    } else if (popup(w->level)) {
        pXChangeProperty(dpy, x->xw, net_wm_type, XA_ATOM, 32, PropModeReplace, (unsigned char *)&net_wm_type_menu, 1);
    } else {
        if (w->flags & 1) {
            long motif[5] = {2, 0, 0, 0, 0};                /* MWM_HINTS_DECORATIONS: none */
            pXChangeProperty(dpy, x->xw, motif_hints, motif_hints, 32, PropModeReplace, (unsigned char *)motif, 5);
        }
        if (w->level > 0)
            pXChangeProperty(dpy, x->xw, net_wm_state, XA_ATOM, 32, PropModeReplace, (unsigned char *)&net_wm_state_above, 1);
    }
    struct xwin *typed_into = key_window();
    if (typed_into && typed_into != x) {
        long never = 0;                                     /* no focus for being new */
        pXChangeProperty(dpy, x->xw, net_wm_user_time, XA_CARDINAL, 32, PropModeReplace, (unsigned char *)&never, 1);
    }
    pXMapRaised(dpy, x->xw);
}

/* The program put the window elsewhere, or has caught up with a move it was told of. */
static void follow(struct xwin *x, const struct window *w) {
    if (w->x == x->asked_x && w->y == x->asked_y) return;
    x->asked_x = w->x;
    x->asked_y = w->y;
    for (unsigned i = 0; i < x->ntold; i++)
        if (x->told[i].x == w->x && x->told[i].y == w->y) {
            x->ntold -= i + 1;
            memmove(x->told, x->told + i + 1, x->ntold * sizeof *x->told);
            return;
        }
    x->ntold = 0;
    x->x = w->x;
    x->y = w->y;
    pXMoveWindow(dpy, x->xw, w->x, w->y);
}

/* Allocate (or reallocate on resize) the backing XImage, preferring MIT-SHM
 * zero-copy shared memory when available and falling back to malloc + XPutImage. */
static bool ensure_image(struct xwin *x, uint32_t w, uint32_t h, bool argb) {
    if (x->image && x->width == w && x->height == h) return true;
    free_image(x);
    Visual *vis = argb ? visual32 : visual24;
    unsigned int depth = argb ? 32 : (unsigned int)DefaultDepth(dpy, DefaultScreen(dpy));
    if (xshm_available && w && h) {
        memset(&x->shm_info, 0, sizeof x->shm_info);
        XImage *img = pXShmCreateImage(dpy, vis, depth, ZPixmap, NULL, &x->shm_info, w, h);
        if (img) {
            size_t bytes = (size_t)img->bytes_per_line * (size_t)img->height;
            x->shm_info.shmid = shmget(IPC_PRIVATE, bytes ? bytes : 4, IPC_CREAT | 0600);
            if (x->shm_info.shmid >= 0) {
                x->shm_info.shmaddr = (char *)shmat(x->shm_info.shmid, NULL, 0);
                if (x->shm_info.shmaddr != (char *)-1) {
                    img->data = x->shm_info.shmaddr;
                    x->shm_info.readOnly = False;
                    xshm_error_seen = false;
                    int (*prev)(Display *, XErrorEvent *) = pXSetErrorHandler(xshm_err_handler);
                    Status ok = pXShmAttach(dpy, &x->shm_info);
                    pXSync(dpy, False);
                    pXSetErrorHandler(prev);
                    shmctl(x->shm_info.shmid, IPC_RMID, NULL);
                    if (ok && !xshm_error_seen) {
                        x->image = img;
                        x->using_shm = true;
                        x->width = w;
                        x->height = h;
                        return true;
                    }
                    if (xshm_error_seen) xshm_available = false;
                    shmdt(x->shm_info.shmaddr);
                } else {
                    shmctl(x->shm_info.shmid, IPC_RMID, NULL);
                }
            }
            memset(&x->shm_info, 0, sizeof x->shm_info);
            img->data = NULL;
            XDestroyImage(img);
        }
    }
    char *data = malloc((size_t)w * h * 4 + 4);
    if (!data) return false;
    x->image = pXCreateImage(dpy, vis, depth, ZPixmap, 0, data, w, h, 32, 0);
    if (!x->image) { free(data); return false; }
    x->using_shm = false;
    x->width = w;
    x->height = h;
    return true;
}

/* Without a compositor the server ignores alpha, and what should be clear is
 * black. So the window is given the shape of what is at least half opaque. */
static void cut_out(struct xwin *x) {
    enum { BOUNDING = 0, SET = 0, SORTED = 3 };
    uint32_t stride = (uint32_t)(x->image->bytes_per_line / 4), last = 0;
    const uint32_t *base = (const uint32_t *)x->image->data;
    XRectangle *rects = NULL;
    size_t n = 0, room = 0, row_start = 0;
    for (uint32_t y = 0; y < x->height; y++) {
        const uint32_t *row = base + (size_t)y * stride;
        size_t start = n;
        for (uint32_t at = 0; at < x->width;) {
            while (at < x->width && row[at] >> 24 < 128) at++;
            uint32_t from = at;
            at += (uint32_t)cg_opaque_run8((const uint8_t *)(row + at), x->width - at);
            while (at < x->width && row[at] >> 24 >= 128) at++;
            if (at == from) continue;
            if (n == room) {
                XRectangle *more = realloc(rects, (room = room ? room * 2 : 64) * sizeof *rects);
                if (!more) {
                    free(rects);
                    return;
                }
                rects = more;
            }
            rects[n++] = (XRectangle){(short)from, (short)y, (unsigned short)(at - from), 1};
        }
        /* a row like the one above makes that one's rectangles taller */
        bool same = y && n > start && n - start == start - row_start && last == y - 1;
        for (size_t i = 0; same && i < n - start; i++)
            same = rects[row_start + i].x == rects[start + i].x && rects[row_start + i].width == rects[start + i].width;
        if (same) {
            for (size_t i = row_start; i < start; i++) rects[i].height++;
            n = start;
        } else row_start = start;
        last = y;
    }
    pXShapeCombineRectangles(dpy, x->xw, BOUNDING, 0, 0, rects, (int)n, SET, SORTED);
    free(rects);
    x->cut_out = true;
}
static bool composited(void) { return !xshape_available || pXGetSelectionOwner(dpy, compositor); }

/* Convert only the dirty rect (rx, ry, rw, rh) of the RGBA patch into the XImage.
 * `patch` holds `rw * rh * 4` bytes tightly packed for that rect. */
static void paint_rect(struct xwin *x, const uint8_t *patch, bool argb, bool blended,
                       uint32_t rx, uint32_t ry, uint32_t rw, uint32_t rh) {
    if (!x->image || !patch || !rw || !rh) return;
    uint32_t stride = (uint32_t)(x->image->bytes_per_line / 4);
    uint32_t *base = (uint32_t *)x->image->data;
    for (uint32_t row = 0; row < rh; row++) {
        uint32_t *out = base + (size_t)(ry + row) * stride + rx;
        const uint8_t *src = patch + (size_t)row * rw * 4;
        for (uint32_t col = 0; col < rw; col++) {
            const uint8_t *p = src + col * 4;
            uint32_t a = p[3], r, g, b;
            if (a == 255) {                       /* opaque: its own colour, however it is blended */
                size_t n = cg_opaque_run8(p, rw - col);
                cg_swap_rb8((uint8_t *)(out + col), p, n);
                col += (uint32_t)n - 1;
                continue;
            }
            if (argb && !blended) {
                r = p[0]; g = p[1]; b = p[2];     /* the edges, and what is cut away */
            } else if (argb) {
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

static void put_rect(struct xwin *x, uint32_t rx, uint32_t ry, uint32_t rw, uint32_t rh) {
    if (!x->image || !rw || !rh) return;
    if (x->using_shm)
        pXShmPutImage(dpy, x->xw, x->gc, x->image, (int)rx, (int)ry, (int)rx, (int)ry, rw, rh, False);
    else
        pXPutImage(dpy, x->xw, x->gc, x->image, (int)rx, (int)ry, (int)rx, (int)ry, rw, rh);
}

static void put(struct xwin *x) {
    put_rect(x, 0, 0, x->width, x->height);
}

static Window grabbed, attempted;

static void release_menu(void) {
    if (!grabbed) return;
    pXUngrabPointer(dpy, CurrentTime);
    pXUngrabKeyboard(dpy, CurrentTime);
    grabbed = None;
}

static void cancel_menu(struct xwin *menu) {
    release_menu();
    if (menu) display_push_event(&(struct bitten_display_event){.type = EV_MENU_CANCEL, .window = menu->id});
}

static void grab_menu(struct xwin *menu) {
    Window next = menu ? menu->xw : None;
    if (attempted == next) return;
    release_menu();
    attempted = next;
    if (!menu) return;
    if (pXGrabPointer(dpy, next, True, ButtonPressMask | ButtonReleaseMask | PointerMotionMask,
                      GrabModeAsync, GrabModeAsync, None, None, CurrentTime) != GrabSuccess) {
        cancel_menu(menu);
        return;
    }
    if (pXGrabKeyboard(dpy, next, True, GrabModeAsync, GrabModeAsync, CurrentTime) != GrabSuccess) {
        pXUngrabPointer(dpy, CurrentTime);
        cancel_menu(menu);
        return;
    }
    grabbed = next;
}

/* Bring the X windows up to date with the display's windows, copying and
 * blitting only the damaged sub-rect whenever possible. */
static void sync_windows(void) {
    static uint64_t seen;
    struct snap {
        struct window w;
        uint8_t *patch;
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
    if (key != display_key) {
        key = display_key;
        key_moved = true;
    }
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
                    /* Look up existing xwin to know what version it has painted. */
                    uint64_t xver = 0;
                    for (struct xwin *xw = xwins; xw; xw = xw->next) {
                        if (xw->id == w->id && xw->image && xw->width == w->width && xw->height == w->height &&
                            same_surface(xw, w)) {
                            xver = xw->painted_version;
                            break;
                        }
                    }
                    uint32_t rx = 0, ry = 0, rw = w->width, rh = w->height;
                    if (!display_dirty_rect(w, xver, &rx, &ry, &rw, &rh)) continue;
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
                        s->rx = rx; s->ry = ry; s->rw = rw; s->rh = rh;
                        s->has_patch = true;
                    }
                }
            }
        }
    }
    pthread_mutex_unlock(&display_lock);

    for (size_t i = 0; i < nsnaps; i++) {
        struct window *w = &snaps[i].w;
        struct xwin **pp = &xwins;
        while (*pp && (*pp)->id != w->id) pp = &(*pp)->next;
        struct xwin *x = *pp;
        if (w->closed) {
            if (x) {
                *pp = x->next;
                destroy(x);
                free(x);
            }
            free(snaps[i].patch);
            continue;
        }
        if (x && x->xw) follow(x, w);
        if (!snaps[i].has_patch) { free(snaps[i].patch); continue; }
        if (!x) {
            x = calloc(1, sizeof *x);
            if (!x) { free(snaps[i].patch); continue; }
            x->id = w->id;
            x->next = xwins;
            xwins = x;
        }
        if (x->xw && !same_surface(x, w)) destroy(x);
        bool fresh = !x->xw;
        unsigned int w_px = w->width ? w->width : 1, h_px = w->height ? w->height : 1;
        if (fresh) create(x, w);
        else if (x->width != w->width || x->height != w->height) pXResizeWindow(dpy, x->xw, w_px, h_px);
        if (strcmp(x->title, w->title)) {
            snprintf(x->title, sizeof x->title, "%s", w->title);
            pXStoreName(dpy, x->xw, x->title);
            pXChangeProperty(dpy, x->xw, net_wm_name, utf8_string, 8, PropModeReplace, (unsigned char *)x->title,
                             (int)strlen(x->title));
        }
        bool moved = fresh || x->front != w->front;
        x->front = w->front;
        x->flags = w->flags;
        x->level = w->level;
        if (moved) restack(x);
        if (ensure_image(x, w->width, w->height, see_through(w->flags))) {
            bool blended = !see_through(w->flags) || composited();
            if (blended && x->cut_out) {
                pXShapeCombineMask(dpy, x->xw, 0, 0, 0, None, 0);
                x->cut_out = false;
            }
            paint_rect(x, snaps[i].patch, see_through(w->flags), blended,
                       snaps[i].rx, snaps[i].ry, snaps[i].rw, snaps[i].rh);
            if (!blended) cut_out(x);
            x->painted_version = w->version;
            put_rect(x, snaps[i].rx, snaps[i].ry, snaps[i].rw, snaps[i].rh);
        }
        free(snaps[i].patch);
    }
    free(snaps);
    struct xwin *menu = NULL;
    for (struct xwin *x = xwins; x; x = x->next)
        if (x->flags & TRACKING_MENU) menu = x;
    grab_menu(menu);
    focus_key_window();
    pXFlush(dpy);
}

/* ---- input ------------------------------------------------------------------------ */

/* Linux evdev key codes (X key code - 8) to Mac virtual key codes plus one; 0: none. */
#define K(code) ((code) + 1)
static const uint8_t MAC_KEYS[128] = {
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

enum { CAPS = 1 << 16, SHIFT = 1 << 17, CONTROL = 1 << 18, OPTION = 1 << 19, COMMAND = 1 << 20 };

static uint32_t mac_modifiers(unsigned state) {
    return (state & LockMask ? CAPS : 0) | (state & ShiftMask ? SHIFT : 0) | (state & ControlMask ? CONTROL : 0) |
           (state & Mod1Mask ? OPTION : 0) | (state & Mod4Mask ? COMMAND : 0);
}

/* The flag a modifier key itself changes (X reports the state before the event). */
static uint32_t modifier_key(uint32_t code) {
    switch (code) {
    case 56: case 60: return SHIFT;
    case 59: case 62: return CONTROL;
    case 58: case 61: return OPTION;
    case 54: case 55: return COMMAND;
    case 57: return CAPS;
    }
    return 0;
}

static void utf8(uint32_t c, char *out) {
    if (c < 0x80) { out[0] = (char)c; out[1] = 0; }
    else if (c < 0x800) { out[0] = (char)(0xc0 | c >> 6); out[1] = (char)(0x80 | (c & 63)); out[2] = 0; }
    else if (c < 0x10000) {
        out[0] = (char)(0xe0 | c >> 12); out[1] = (char)(0x80 | (c >> 6 & 63)); out[2] = (char)(0x80 | (c & 63)); out[3] = 0;
    } else {
        out[0] = (char)(0xf0 | c >> 18); out[1] = (char)(0x80 | (c >> 12 & 63));
        out[2] = (char)(0x80 | (c >> 6 & 63)); out[3] = (char)(0x80 | (c & 63)); out[4] = 0;
    }
}

/* The characters a key types, ignoring Control (AppKit applies it), as the page sends them. */
static void key_characters(XKeyEvent *k, uint32_t code, char *out) {
    out[0] = 0;
    switch (code) {
    case 36: strcpy(out, "\r"); return;
    case 76: strcpy(out, "\x03"); return;
    case 48: strcpy(out, "\t"); return;
    case 51: strcpy(out, "\x7f"); return;
    case 53: strcpy(out, "\x1b"); return;
    }
    XKeyEvent plain = *k;
    plain.state &= ~(unsigned)ControlMask;
    char buf[16];
    KeySym sym = 0;
    pXLookupString(&plain, buf, sizeof buf, &sym, NULL);
    if ((sym >= 0x20 && sym <= 0x7e) || (sym >= 0xa0 && sym <= 0xff)) utf8((uint32_t)sym, out);
    else if ((sym & 0xff000000) == 0x01000000) utf8((uint32_t)(sym & 0xffffff), out);
}

static void activation(bool active) {
    display_push_event(&(struct bitten_display_event){.type = EV_ACTIVATION, .button = active});
}

static void handle(XEvent *ev) {
    if (ev->xany.window == root) {
        if (ev->type == ConfigureNotify) geometry(ev->xconfigure.width, ev->xconfigure.height);
        if (ev->type == PropertyNotify && (ev->xproperty.atom == workarea || ev->xproperty.atom == desktop))
            geometry(screen_width, screen_height);
        return;
    }
    struct xwin *x = by_window(ev->xany.window);
    if (!x) return;
    struct bitten_display_event e = {.window = x->id};
    switch (ev->type) {
    case SelectionClear:
        if (ev->xselectionclear.selection == bar_owner) activation(false);
        return;
    case EnterNotify:
    case LeaveNotify:
        if ((x->flags & MENU_BAR) && ev->xcrossing.mode == NotifyNormal)
            display_push_event(&(struct bitten_display_event){.type = EV_BAR_EDGE, .button = ev->type == EnterNotify});
        return;
    case Expose:
        if (ev->xexpose.count == 0) put(x);
        return;
    case FocusIn:
    case FocusOut:
        if (ev->xfocus.detail == NotifyPointer || ev->xfocus.mode == NotifyGrab || ev->xfocus.mode == NotifyUngrab) return;
        if (ev->type == FocusIn) {
            focused = x;
            activation(true);
        } else if (focused == x) {
            focused = NULL;
            activation(false);
        }
        focus_key_window();
        return;
    case ButtonPress:
    case ButtonRelease: {
        unsigned b = ev->xbutton.button;
        if (ev->type == ButtonPress) pressed = ev->xbutton.time;
        e.x = ev->xbutton.x;
        e.y = ev->xbutton.y;
        e.modifiers = mac_modifiers(ev->xbutton.state);
        if (b >= 4 && b <= 7) {                          /* the wheel: 3 lines of 16 points a notch */
            if (ev->type == ButtonRelease) return;
            e.type = EV_SCROLL;
            e.dy = b == 4 ? 48 : b == 5 ? -48 : 0;
            e.dx = b == 6 ? 48 : b == 7 ? -48 : 0;
            break;
        }
        if (b < 1 || b > 3) return;
        e.button = b - 1;
        e.type = ev->type == ButtonPress ? EV_MOUSE_DOWN : EV_MOUSE_UP;
        break;
    }
    case MotionNotify: {
        unsigned st = ev->xmotion.state;
        unsigned btn_mask = (st & Button1Mask ? 1u : 0) | (st & Button2Mask ? 2u : 0) | (st & Button3Mask ? 4u : 0);
        e.type = btn_mask ? EV_MOUSE_DRAGGED : EV_MOUSE_MOVED;
        e.x = ev->xmotion.x;
        e.y = ev->xmotion.y;
        e.button = btn_mask & 1 ? 0 : btn_mask & 4 ? 2 : btn_mask & 2 ? 1 : 0;
        e.modifiers = mac_modifiers(st);
        break;
    }
    case KeyPress:
    case KeyRelease: {
        unsigned evdev = ev->xkey.keycode - 8;
        if (ev->type == KeyPress) pressed = ev->xkey.time;
        if (evdev >= 128 || !MAC_KEYS[evdev]) return;
        e.type = ev->type == KeyPress ? EV_KEY_DOWN : EV_KEY_UP;
        e.key_code = MAC_KEYS[evdev] - 1u;
        e.modifiers = mac_modifiers(ev->xkey.state);
        uint32_t own = modifier_key(e.key_code);
        if (own == CAPS) e.modifiers ^= CAPS;
        else if (ev->type == KeyPress) e.modifiers |= own;
        else e.modifiers &= ~own;
        key_characters(&ev->xkey, e.key_code, e.characters);
        break;
    }
    case ClientMessage:
        if (ev->xclient.message_type != wm_protocols || (Atom)ev->xclient.data.l[0] != wm_delete) return;
        e.type = EV_CLOSE;
        break;
    case ConfigureNotify: {
        if (x->flags & (MENU_BAR | TRACKING_MENU)) return;
        if (ev->xconfigure.width != (int)x->width || ev->xconfigure.height != (int)x->height) {
            struct bitten_display_event r = e;
            r.type = EV_RESIZE;
            r.width = ev->xconfigure.width;
            r.height = ev->xconfigure.height;
            display_push_event(&r);
        }
        if (popup(x->level)) return;
        int sx, sy;
        Window child;
        if (!pXTranslateCoordinates(dpy, x->xw, root, 0, 0, &sx, &sy, &child) || (sx == x->x && sy == x->y)) return;
        x->x = sx;
        x->y = sy;
        if (x->ntold == 32) memmove(x->told, x->told + 1, --x->ntold * sizeof *x->told);
        x->told[x->ntold++] = (XPoint){(short)sx, (short)sy};
        e.type = EV_MOVE;
        e.x = sx;
        e.y = sy;
        break;
    }
    default:
        return;
    }
    display_push_event(&e);
}

static void *viewer(void *arg) {
    struct pollfd fds[2] = {{ConnectionNumber(dpy), POLLIN, 0}, {display_x11_wake_fd, POLLIN, 0}};
    for (;;) {
        sync_windows();
        for (int i = 0; i < 256 && pXPending(dpy); i++) {
            XEvent ev;
            pXNextEvent(dpy, &ev);
            handle(&ev);
        }
        int timeout = grabbed ? display_press_timeout(2000) : -1;
        if (timeout == 0) cancel_menu(by_window(grabbed));
        pXFlush(dpy);
        if (pXPending(dpy) || poll(fds, 2, timeout) < 0) continue;
        if (fds[1].revents & POLLIN) {
            uint64_t drain;
            (void)!read(display_x11_wake_fd, &drain, sizeof drain);
        }
    }
    return arg;
}

static bool connected;
static bool connect_server(void) {
    void *lib = dlopen("libX11.so.6", RTLD_NOW | RTLD_LOCAL);
    if (!lib) {
        dx_log(0, "display: cannot load libX11: %s", dlerror());
        return false;
    }
#define LOAD(f) if (!(p##f = (__typeof__(&f))dlsym(lib, #f))) return false;
    X_FUNCS(LOAD)
    dpy = pXOpenDisplay(NULL);
    if (!dpy) return false;
    int screen = DefaultScreen(dpy);
    root = RootWindow(dpy, screen);
    desktop = pXInternAtom(dpy, "_NET_CURRENT_DESKTOP", False);
    workarea = pXInternAtom(dpy, "_NET_WORKAREA", False);
    pXSelectInput(dpy, root, PropertyChangeMask | StructureNotifyMask);
    void *randr = dlopen("libXrandr.so.2", RTLD_NOW | RTLD_LOCAL);
    if (randr) {
        Status (*version)(Display *, int *, int *) = dlsym(randr, "XRRQueryVersion");
        int major, minor;
        if (version && version(dpy, &major, &minor) && (major > 1 || (major == 1 && minor >= 5))) {
            get_monitors = dlsym(randr, "XRRGetMonitors");
            free_monitors = dlsym(randr, "XRRFreeMonitors");
        }
    }
    geometry(DisplayWidth(dpy, screen), DisplayHeight(dpy, screen));
    return true;
}
static void connect_once(void) { connected = connect_server(); }
static bool display_x11_connect(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, connect_once);
    return connected;
}

bool display_x11_screen(double *width, double *height) {
    if (!display_x11_connect()) return false;
    pthread_mutex_lock(&geometry_lock);
    *width = screen_width;
    *height = screen_height;
    pthread_mutex_unlock(&geometry_lock);
    return true;
}

bool display_x11_workarea(double *rect) {
    if (!display_x11_connect()) return false;
    pthread_mutex_lock(&geometry_lock);
    memcpy(rect, usable, sizeof usable);
    pthread_mutex_unlock(&geometry_lock);
    return true;
}

bool display_x11_start(void) {
    if (!display_x11_connect()) return false;
    void *xext = dlopen("libXext.so.6", RTLD_NOW | RTLD_LOCAL);
    if (xext) {
        pXShmQueryExtension = dlsym(xext, "XShmQueryExtension");
        pXShmCreateImage = dlsym(xext, "XShmCreateImage");
        pXShmAttach = dlsym(xext, "XShmAttach");
        pXShmDetach = dlsym(xext, "XShmDetach");
        pXShmPutImage = dlsym(xext, "XShmPutImage");
        if (pXShmQueryExtension && pXShmCreateImage && pXShmAttach && pXShmDetach && pXShmPutImage &&
            pXShmQueryExtension(dpy))
            xshm_available = true;
        pXShapeQueryExtension = dlsym(xext, "XShapeQueryExtension");
        pXShapeCombineRectangles = dlsym(xext, "XShapeCombineRectangles");
        pXShapeCombineMask = dlsym(xext, "XShapeCombineMask");
        int events, errors;
        xshape_available = pXShapeQueryExtension && pXShapeCombineRectangles && pXShapeCombineMask &&
                           pXShapeQueryExtension(dpy, &events, &errors);
    }
    int screen = DefaultScreen(dpy);
    visual24 = DefaultVisual(dpy, screen);
    XVisualInfo vi;
    if (pXMatchVisualInfo(dpy, screen, 32, TrueColor, &vi)) {
        visual32 = vi.visual;
        colormap32 = pXCreateColormap(dpy, root, visual32, AllocNone);
    }
    wm_protocols = pXInternAtom(dpy, "WM_PROTOCOLS", False);
    wm_delete = pXInternAtom(dpy, "WM_DELETE_WINDOW", False);
    net_wm_name = pXInternAtom(dpy, "_NET_WM_NAME", False);
    utf8_string = pXInternAtom(dpy, "UTF8_STRING", False);
    motif_hints = pXInternAtom(dpy, "_MOTIF_WM_HINTS", False);
    net_wm_state = pXInternAtom(dpy, "_NET_WM_STATE", False);
    net_wm_state_above = pXInternAtom(dpy, "_NET_WM_STATE_ABOVE", False);
    net_wm_type = pXInternAtom(dpy, "_NET_WM_WINDOW_TYPE", False);
    net_wm_type_menu = pXInternAtom(dpy, "_NET_WM_WINDOW_TYPE_POPUP_MENU", False);
    dock = pXInternAtom(dpy, "_NET_WM_WINDOW_TYPE_DOCK", False);
    bar_owner = pXInternAtom(dpy, "_BITTEN_MAIN_MENU", False);
    net_wm_user_time = pXInternAtom(dpy, "_NET_WM_USER_TIME", False);
    net_active_window = pXInternAtom(dpy, "_NET_ACTIVE_WINDOW", False);
    char selection[32];
    snprintf(selection, sizeof selection, "_NET_WM_CM_S%d", screen);
    compositor = pXInternAtom(dpy, selection, False);
    display_x11_wake_fd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
    pthread_t t;
    if (display_x11_wake_fd < 0 || pthread_create(&t, NULL, viewer, NULL)) return false;
    pthread_detach(t);
    dx_log(0, "display: windows on X11 display %s (%s)", DisplayString(dpy),
           xshm_available ? "MIT-SHM" : "XPutImage");
    return true;
}

#else
bool display_x11_start(void) {
    dx_log(0, "display: built without X11 headers (libx11-dev)");
    return false;
}
bool display_x11_screen(double *width, double *height) { return false; }
bool display_x11_workarea(double *rect) { return false; }
#endif
