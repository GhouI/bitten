/* Where macOS's ncurses (interface 5) differs from the host's (interface 6):
 *
 *   cchar_t   a character with its attributes: the host's has the colour
 *             pair in a member of its own too, at the end
 *   mmask_t   the mouse's buttons: 64 bits, six for each of four buttons,
 *             where the host has 32, five for each of five
 *   streams   Darwin's FILE
 *
 * WINDOW, which programs may look into, begins alike; what the host adds is
 * at its end. */
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <wchar.h>

#include "dx.h"
#include "dx_stdio.h"
#include "hostlib.h"

enum { ERR = -1 };
typedef struct window WINDOW;
struct d_cchar { uint32_t attributes; wchar_t text[5]; };
struct h_cchar { uint32_t attributes; wchar_t text[5]; int pair; };

#define HOST(name) ({ static void *f_; if (!f_) f_ = dx_host_library_call("ncurses", name); f_; })
#define CALL(type, name, params, ...) ((type(*) params)HOST(name))(__VA_ARGS__)
static WINDOW *screen(void) { return *(WINDOW **)HOST("stdscr"); }
static bool move_to(WINDOW *w, int y, int x) { return CALL(int, "wmove", (WINDOW *, int, int), w, y, x) != ERR; }

/* ---- characters with attributes ------------------------------------------- */

static struct h_cchar to_host(const struct d_cchar *c) {
    struct h_cchar h = {.attributes = c->attributes, .pair = (int)(c->attributes >> 8 & 0xff)};
    memcpy(h.text, c->text, sizeof h.text);
    return h;
}
static struct d_cchar from_host(const struct h_cchar *h) {
    struct d_cchar c = {.attributes = h->attributes};
    memcpy(c.text, h->text, sizeof c.text);
    return c;
}

static int d_setcchar(struct d_cchar *out, const wchar_t *text, uint32_t attributes, short pair, const void *options) {
    struct h_cchar h = {0};
    int r = CALL(int, "setcchar", (struct h_cchar *, const wchar_t *, uint32_t, short, const void *), out ? &h : NULL, text, attributes, pair, options);
    if (r != ERR) *out = from_host(&h);
    return r;
}
DX_FN(setcchar);
static int d_getcchar(const struct d_cchar *c, wchar_t *text, uint32_t *attributes, short *pair, void *options) {
    if (!c) return ERR;
    struct h_cchar h = to_host(c);
    return CALL(int, "getcchar", (const struct h_cchar *, wchar_t *, uint32_t *, short *, void *), &h, text, attributes, pair, options);
}
DX_FN(getcchar);
static wchar_t *d_wunctrl(const struct d_cchar *c) {
    if (!c) return NULL;
    struct h_cchar h = to_host(c);
    return CALL(wchar_t *, "wunctrl", (struct h_cchar *), &h);
}
DX_FN(wunctrl);

/* A call on a window, and its forms on the screen, after a move, and both. */
#define ARGS(...) __VA_ARGS__
#define FORMS(name, params, args)                                                                            \
    DX_FN(w##name);                                                                                          \
    static int d_##name params { return d_w##name(screen(), args); }                                         \
    DX_FN(name)
#define MOVED(name, moves, window_moves, args)                                                               \
    static int d_mv##name moves { return move_to(screen(), y, x) ? d_w##name(screen(), args) : ERR; }        \
    DX_FN(mv##name);                                                                                         \
    static int d_mvw##name window_moves { return move_to(w, y, x) ? d_w##name(w, args) : ERR; }              \
    DX_FN(mvw##name)

#define PUT_ONE(name)                                                                                        \
    static int d_w##name(WINDOW *w, const struct d_cchar *c) {                                               \
        struct h_cchar h = to_host(c);                                                                       \
        return CALL(int, "w" #name, (WINDOW *, const struct h_cchar *), w, &h);                              \
    }                                                                                                        \
    FORMS(name, (const struct d_cchar *c), c)
PUT_ONE(add_wch);
MOVED(add_wch, (int y, int x, const struct d_cchar *c), (WINDOW *w, int y, int x, const struct d_cchar *c), c);
PUT_ONE(ins_wch);
MOVED(ins_wch, (int y, int x, const struct d_cchar *c), (WINDOW *w, int y, int x, const struct d_cchar *c), c);
PUT_ONE(echo_wchar);
PUT_ONE(bkgrnd);
static void d_wbkgrndset(WINDOW *w, const struct d_cchar *c) {
    struct h_cchar h = to_host(c);
    CALL(void, "wbkgrndset", (WINDOW *, const struct h_cchar *), w, &h);
}
DX_FN(wbkgrndset);
static void d_bkgrndset(const struct d_cchar *c) { d_wbkgrndset(screen(), c); }
DX_FN(bkgrndset);
static int d_pecho_wchar(WINDOW *w, const struct d_cchar *c) {
    struct h_cchar h = to_host(c);
    return CALL(int, "pecho_wchar", (WINDOW *, const struct h_cchar *), w, &h);
}
DX_FN(pecho_wchar);

#define LINE(name)                                                                                           \
    static int d_w##name(WINDOW *w, const struct d_cchar *c, int n) {                                        \
        struct h_cchar h;                                                                                    \
        if (c) h = to_host(c);                                                                               \
        return CALL(int, "w" #name, (WINDOW *, const struct h_cchar *, int), w, c ? &h : NULL, n);           \
    }                                                                                                        \
    FORMS(name, (const struct d_cchar *c, int n), ARGS(c, n));                                               \
    MOVED(name, (int y, int x, const struct d_cchar *c, int n), (WINDOW *w, int y, int x, const struct d_cchar *c, int n), ARGS(c, n))
LINE(hline_set);
LINE(vline_set);
static int d_wborder_set(WINDOW *w, const struct d_cchar *a, const struct d_cchar *b, const struct d_cchar *c, const struct d_cchar *d,
                         const struct d_cchar *e, const struct d_cchar *f, const struct d_cchar *g, const struct d_cchar *i) {
    const struct d_cchar *in[] = {a, b, c, d, e, f, g, i};
    struct h_cchar h[8];
    const struct h_cchar *p[8];
    for (int n = 0; n < 8; n++) {
        if (in[n]) h[n] = to_host(in[n]);
        p[n] = in[n] ? &h[n] : NULL;
    }
    typedef const struct h_cchar *one;
    return CALL(int, "wborder_set", (WINDOW *, one, one, one, one, one, one, one, one), w, p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7]);
}
FORMS(border_set, (const struct d_cchar *a, const struct d_cchar *b, const struct d_cchar *c, const struct d_cchar *d,
                   const struct d_cchar *e, const struct d_cchar *f, const struct d_cchar *g, const struct d_cchar *i), ARGS(a, b, c, d, e, f, g, i));
static int d_box_set(WINDOW *w, const struct d_cchar *v, const struct d_cchar *h) { return d_wborder_set(w, v, v, h, h, NULL, NULL, NULL, NULL); }
DX_FN(box_set);

/* Strings of them end with one that has no text. */
static int d_wadd_wchnstr(WINDOW *w, const struct d_cchar *c, int n) {
    int count = 0;
    while (c && (n < 0 || count < n) && c[count].text[0]) count++;
    struct h_cchar h[count + 1];
    memset(h, 0, sizeof h);
    for (int i = 0; i < count; i++) h[i] = to_host(&c[i]);
    return CALL(int, "wadd_wchnstr", (WINDOW *, const struct h_cchar *, int), w, c ? h : NULL, count);
}
FORMS(add_wchnstr, (const struct d_cchar *c, int n), ARGS(c, n));
MOVED(add_wchnstr, (int y, int x, const struct d_cchar *c, int n), (WINDOW *w, int y, int x, const struct d_cchar *c, int n), ARGS(c, n));
static int d_wadd_wchstr(WINDOW *w, const struct d_cchar *c) { return d_wadd_wchnstr(w, c, -1); }
FORMS(add_wchstr, (const struct d_cchar *c), c);
MOVED(add_wchstr, (int y, int x, const struct d_cchar *c), (WINDOW *w, int y, int x, const struct d_cchar *c), c);

static int d_win_wch(WINDOW *w, struct d_cchar *out) {
    struct h_cchar h = {0};
    int r = CALL(int, "win_wch", (WINDOW *, struct h_cchar *), w, &h);
    if (r != ERR) *out = from_host(&h);
    return r;
}
FORMS(in_wch, (struct d_cchar *out), out);
MOVED(in_wch, (int y, int x, struct d_cchar *out), (WINDOW *w, int y, int x, struct d_cchar *out), out);
static int d_wgetbkgrnd(WINDOW *w, struct d_cchar *out) {
    struct h_cchar h = {0};
    int r = CALL(int, "wgetbkgrnd", (WINDOW *, struct h_cchar *), w, &h);
    if (r != ERR) *out = from_host(&h);
    return r;
}
FORMS(getbkgrnd, (struct d_cchar *out), out);
/* Up to n, or the end of the line, and an empty one after them. */
static int d_win_wchnstr(WINDOW *w, struct d_cchar *out, int n) {
    int left = CALL(int, "getmaxx", (WINDOW *), w) - CALL(int, "getcurx", (WINDOW *), w);
    if (left < 0) return ERR;
    if (n < 0 || n > left) n = left;
    struct h_cchar h[n + 1];
    memset(h, 0, sizeof h);
    int r = CALL(int, "win_wchnstr", (WINDOW *, struct h_cchar *, int), w, h, n);
    if (r == ERR) return r;
    int count = 0;
    while (count < n && h[count].text[0]) out[count] = from_host(&h[count]), count++;
    out[count] = (struct d_cchar){0};
    return r;
}
FORMS(in_wchnstr, (struct d_cchar *out, int n), ARGS(out, n));
MOVED(in_wchnstr, (int y, int x, struct d_cchar *out, int n), (WINDOW *w, int y, int x, struct d_cchar *out, int n), ARGS(out, n));
static int d_win_wchstr(WINDOW *w, struct d_cchar *out) { return d_win_wchnstr(w, out, -1); }
FORMS(in_wchstr, (struct d_cchar *out), out);
MOVED(in_wchstr, (int y, int x, struct d_cchar *out), (WINDOW *w, int y, int x, struct d_cchar *out), out);

/* ---- starting, with a screen's streams and its line-drawing characters ------ */

enum { ACS = 128 };
static struct d_cchar wide_acs[ACS];
static struct d_cchar *d__nc_wacs = wide_acs;
DX_EXPORT("__nc_wacs", &d__nc_wacs);

static void started(void) {
    const struct h_cchar **wide = HOST("_nc_wacs");
    for (int i = 0; wide && *wide && i < ACS; i++) wide_acs[i] = from_host(&(*wide)[i]);
    dx_terminfo_changed();
}
static WINDOW *d_initscr(void) {
    WINDOW *w = CALL(WINDOW *, "initscr", (void), );
    started();
    return w;
}
DX_FN(initscr);
static void *d_newterm(const char *terminal, d_FILE *out, d_FILE *in) {
    void *s = CALL(void *, "newterm", (const char *, FILE *, FILE *), terminal, dx_file_host(out), dx_file_host(in));
    started();
    return s;
}
DX_FN(newterm);
static void *d_set_term(void *s) {
    void *old = CALL(void *, "set_term", (void *), s);
    dx_terminfo_changed();
    return old;
}
DX_FN(set_term);
static WINDOW *d_getwin(d_FILE *f) { return CALL(WINDOW *, "getwin", (FILE *), dx_file_host(f)); }
DX_FN(getwin);
static int d_putwin(WINDOW *w, d_FILE *f) { return CALL(int, "putwin", (WINDOW *, FILE *), w, dx_file_host(f)); }
DX_FN(putwin);

/* ---- the mouse ----------------------------------------------------------------
 * The bits of a button are released, pressed, clicked, clicked twice, three
 * times, and one macOS has no use for; after the last button come Control,
 * Shift, Alt and movement. */
enum { D_BUTTONS = 4, H_BUTTONS = 5, D_BITS = 6, H_BITS = 5, OF_BUTTON = 0x1f, MODIFIERS = 0xf };
static uint32_t mask_to_host(uint64_t d) {
    uint32_t h = (uint32_t)(d >> D_BUTTONS * D_BITS & MODIFIERS) << H_BUTTONS * H_BITS;
    for (int b = 0; b < D_BUTTONS; b++) h |= (uint32_t)(d >> b * D_BITS & OF_BUTTON) << b * H_BITS;
    return h;
}
static uint64_t mask_from_host(uint32_t h) {
    uint64_t d = (uint64_t)(h >> H_BUTTONS * H_BITS & MODIFIERS) << D_BUTTONS * D_BITS;
    for (int b = 0; b < D_BUTTONS; b++) d |= (uint64_t)(h >> b * H_BITS & OF_BUTTON) << b * D_BITS;
    return d;
}
struct d_mouse { short id; int x, y, z; uint64_t state; };
struct h_mouse { short id; int x, y, z; uint32_t state; };
static uint64_t d_mousemask(uint64_t wanted, uint64_t *old) {
    uint32_t before = 0, r = CALL(uint32_t, "mousemask", (uint32_t, uint32_t *), mask_to_host(wanted), &before);
    if (old) *old = mask_from_host(before);
    return mask_from_host(r);
}
DX_FN(mousemask);
/* The wheel turned down is the host's fifth button, which macOS has not. */
static int d_getmouse(struct d_mouse *out) {
    struct h_mouse h;
    int r = CALL(int, "getmouse", (struct h_mouse *), out ? &h : NULL);
    if (r != ERR) *out = (struct d_mouse){h.id, h.x, h.y, h.z, mask_from_host(h.state)};
    return r;
}
DX_FN(getmouse);
static int d_ungetmouse(const struct d_mouse *in) {
    if (!in) return ERR;
    struct h_mouse h = {in->id, in->x, in->y, in->z, mask_to_host(in->state)};
    return CALL(int, "ungetmouse", (struct h_mouse *), &h);
}
DX_FN(ungetmouse);
