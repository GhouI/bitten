/* System symbols: a name as its parts, and the pen that draws a glyph. */
#pragma once
#import <AppKit/AppKit.h>
#include <math.h>
#include <string.h>

#define MAXTOK 12

struct sym {
    const char *tok[MAXTOK];
    int n;
    char buf[160];
};

static inline int has(const struct sym *s, const char *t) {
    for (int i = 0; i < s->n; i++)
        if (!strcmp(s->tok[i], t)) return 1;
    return 0;
}
static inline int base_is(const struct sym *s, const char *t) { return s->n && !strcmp(s->tok[0], t); }

/* Paths are built in a unit square, y running down; `m` maps it into the
 * destination. */
struct pen {
    CGMutablePathRef stroke, fill;
    CGAffineTransform m;
};
static inline void mv(struct pen *p, CGFloat x, CGFloat y) { CGPathMoveToPoint(p->stroke, &p->m, x, y); }
static inline void ln(struct pen *p, CGFloat x, CGFloat y) { CGPathAddLineToPoint(p->stroke, &p->m, x, y); }
static inline void seg(struct pen *p, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1) {
    mv(p, x0, y0);
    ln(p, x1, y1);
}
static inline void arc(struct pen *p, CGFloat cx, CGFloat cy, CGFloat r, CGFloat a0, CGFloat a1, bool cw) {
    CGPathMoveToPoint(p->stroke, &p->m, cx + r * cos(a0), cy + r * sin(a0));
    CGPathAddArc(p->stroke, &p->m, cx, cy, r, a0, a1, cw);
}
static inline void ring(struct pen *p, CGFloat cx, CGFloat cy, CGFloat r) {
    CGPathAddEllipseInRect(p->stroke, &p->m, CGRectMake(cx - r, cy - r, 2 * r, 2 * r));
}
static inline void dot(struct pen *p, CGFloat cx, CGFloat cy, CGFloat r) {
    CGPathAddEllipseInRect(p->fill, &p->m, CGRectMake(cx - r, cy - r, 2 * r, 2 * r));
}
static inline void box(struct pen *p, CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat r) {
    CGPathAddRoundedRect(p->stroke, &p->m, CGRectMake(x, y, w, h), r, r);
}
static inline void tri(struct pen *p, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2, bool filled) {
    CGMutablePathRef t = filled ? p->fill : p->stroke;
    CGPathMoveToPoint(t, &p->m, x0, y0);
    CGPathAddLineToPoint(t, &p->m, x1, y1);
    CGPathAddLineToPoint(t, &p->m, x2, y2);
    CGPathCloseSubpath(t);
}
/* An open angle pointing along `a`. */
static inline void chevron(struct pen *p, CGFloat a, CGFloat cx, CGFloat cy, CGFloat size) {
    CGFloat tipx = cx + cos(a) * size * 0.25, tipy = cy + sin(a) * size * 0.25;
    mv(p, tipx - size * 0.5 * cos(a - M_PI / 4), tipy - size * 0.5 * sin(a - M_PI / 4));
    ln(p, tipx, tipy);
    ln(p, tipx - size * 0.5 * cos(a + M_PI / 4), tipy - size * 0.5 * sin(a + M_PI / 4));
}

/* The base glyph, in the unit square. Returns 0 for an unknown base. */
int bn_symbol_glyph(struct pen *p, const struct sym *s);
/* Its first family, chevrons and arrows (AppKitSymbolArrows.m). */
int bn_symbol_directions(struct pen *p, const struct sym *s);
