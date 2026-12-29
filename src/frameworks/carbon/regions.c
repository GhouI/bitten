/* QuickDraw's rectangles and regions (HIToolbox): what is left of QuickDraw for 64-bit
 * programs, which hold a region only by its handle. A region is a mutable
 * HIShape whose edges are whole numbers. */
#include <math.h>
#include <stdbool.h>
#include <stdlib.h>

#include "hishape.h"

typedef struct { int16_t top, left, bottom, right; } Rect;
typedef struct { int16_t v, h; } Point;
typedef struct shape *RgnHandle;

static HIRect wide(const Rect *r) { return (HIRect){r->left, r->top, r->right - r->left, r->bottom - r->top}; }
static bool empty(const Rect *r) { return r->right <= r->left || r->bottom <= r->top; }
static int16_t narrow(double v) { return (int16_t)(v < -32768 ? -32768 : v > 32767 ? 32767 : v); }
static Rect whole(HIRect r) {
    return (Rect){narrow(r.y), narrow(r.x), narrow(r.y + r.height), narrow(r.x + r.width)};
}

/* ---- rectangles ---- */

static void d_SetRect(Rect *r, int16_t left, int16_t top, int16_t right, int16_t bottom) {
    *r = (Rect){top, left, bottom, right};
}
DX_FN(SetRect);
static void d_OffsetRect(Rect *r, int16_t dh, int16_t dv) {
    *r = (Rect){(int16_t)(r->top + dv), (int16_t)(r->left + dh), (int16_t)(r->bottom + dv), (int16_t)(r->right + dh)};
}
DX_FN(OffsetRect);
static void d_InsetRect(Rect *r, int16_t dh, int16_t dv) {
    *r = (Rect){(int16_t)(r->top + dv), (int16_t)(r->left + dh), (int16_t)(r->bottom - dv), (int16_t)(r->right - dh)};
    if (empty(r)) *r = (Rect){0};
}
DX_FN(InsetRect);
static Boolean d_EmptyRect(const Rect *r) { return empty(r); }
DX_FN(EmptyRect);
static Boolean d_EqualRect(const Rect *a, const Rect *b) {
    return a->top == b->top && a->left == b->left && a->bottom == b->bottom && a->right == b->right;
}
DX_FN(EqualRect);
static Boolean d_PtInRect(Point p, const Rect *r) {
    return p.h >= r->left && p.h < r->right && p.v >= r->top && p.v < r->bottom;
}
DX_FN(PtInRect);
static Boolean d_SectRect(const Rect *a, const Rect *b, Rect *out) {
    Rect r = {a->top > b->top ? a->top : b->top, a->left > b->left ? a->left : b->left,
              a->bottom < b->bottom ? a->bottom : b->bottom, a->right < b->right ? a->right : b->right};
    bool meet = !empty(a) && !empty(b) && !empty(&r);
    *out = meet ? r : (Rect){0};
    return meet;
}
DX_FN(SectRect);
static void d_UnionRect(const Rect *a, const Rect *b, Rect *out) {
    if (empty(a)) *out = *b;
    else if (empty(b)) *out = *a;
    else *out = (Rect){a->top < b->top ? a->top : b->top, a->left < b->left ? a->left : b->left,
                       a->bottom > b->bottom ? a->bottom : b->bottom, a->right > b->right ? a->right : b->right};
}
DX_FN(UnionRect);

/* ---- regions ---- */

DX_EXPORT("_NewRgn", d_HIShapeCreateEmpty);
static void d_DisposeRgn(RgnHandle r) {
    if (r) d_CFRelease(r);
}
DX_FN(DisposeRgn);
DX_EXPORT("_SetEmptyRgn", d_HIShapeSetEmpty);
static void d_RectRgn(RgnHandle r, const Rect *rect) {
    if (!r || !rect) return;
    d_HIShapeSetEmpty(r);
    HIRect w = wide(rect);
    if (!empty(rect)) d_HIShapeUnionWithRect(r, &w);
}
DX_FN(RectRgn);
static void d_SetRectRgn(RgnHandle r, int16_t left, int16_t top, int16_t right, int16_t bottom) {
    d_RectRgn(r, &(Rect){top, left, bottom, right});
}
DX_FN(SetRectRgn);
static void d_CopyRgn(const struct shape *from, RgnHandle to) { d_HIShapeSetWithShape(to, from); }
DX_FN(CopyRgn);
static void d_OffsetRgn(RgnHandle r, int16_t dh, int16_t dv) { d_HIShapeOffset(r, dh, dv); }
DX_FN(OffsetRgn);
static void d_InsetRgn(RgnHandle r, int16_t dh, int16_t dv) { d_HIShapeInset(r, dh, dv); }
DX_FN(InsetRgn);
DX_EXPORT("_UnionRgn", d_HIShapeUnion);
DX_EXPORT("_SectRgn", d_HIShapeIntersect);
DX_EXPORT("_DiffRgn", d_HIShapeDifference);
DX_EXPORT("_XorRgn", d_HIShapeXor);

DX_EXPORT("_EmptyRgn", d_HIShapeIsEmpty);
DX_EXPORT("_IsRegionRectangular", d_HIShapeIsRectangular);
static Boolean d_EqualRgn(const struct shape *a, const struct shape *b) { return a && b && d_CFEqual(a, b); }
DX_FN(EqualRgn);
static Boolean d_PtInRgn(Point p, const struct shape *r) { return d_HIShapeContainsPoint(r, &(HIPoint){p.h, p.v}); }
DX_FN(PtInRgn);
static Boolean d_RectInRgn(const Rect *rect, const struct shape *r) {
    if (!rect || empty(rect)) return 0;
    HIRect w = wide(rect);
    return d_HIShapeIntersectsRect(r, &w);
}
DX_FN(RectInRgn);
static Rect *d_GetRegionBounds(const struct shape *r, Rect *out) {
    HIRect w;
    if (out) *out = whole(*d_HIShapeGetBounds(r, &w));
    return out;
}
DX_FN(GetRegionBounds);
DX_EXPORT("_HIShapeCreateWithQDRgn", d_HIShapeCreateCopy);
static OSStatus d_HIShapeGetAsQDRgn(const struct shape *s, RgnHandle out) { return d_HIShapeSetWithShape(out, s); }
DX_FN(HIShapeGetAsQDRgn);

typedef OSStatus (*region_callback)(uint16_t message, RgnHandle r, const Rect *rect, void *context);
struct parse { region_callback call; void *context; };
static OSStatus parse_step(int message, const struct shape *s, const HIRect *r, void *context) {
    struct parse *p = context;
    Rect rect = r ? whole(*r) : (Rect){0};
    return p->call((uint16_t)message, (RgnHandle)s, &rect, p->context);
}
/* Directions: from the top 1, bottom 2, left 4, right 8. */
static OSStatus d_QDRegionToRects(RgnHandle r, int32_t direction, region_callback call, void *context) {
    if (!r || !call) return paramErr;
    struct parse p = {call, context};
    return d_HIShapeEnumerate(r, (direction & 2 ? 1u : 0) | (direction & 8 ? 2u : 0), parse_step, &p);
}
DX_FN(QDRegionToRects);

/* ---- outlines ----
 * Between OpenRgn and CloseRgn the pen's lines are the outline of a region.
 * A pixel is in it when a line from its middle crosses the outline an odd
 * number of times. */

struct line { Point a, b; };
static __thread struct {
    Point pen;
    struct line *lines;
    size_t count, room;
    bool open;
} drawing;

static void d_MoveTo(int16_t h, int16_t v) { drawing.pen = (Point){v, h}; }
DX_FN(MoveTo);
static void d_LineTo(int16_t h, int16_t v) {
    Point to = {v, h};
    if (drawing.open) {
        if (drawing.count == drawing.room) {
            size_t room = drawing.room ? drawing.room * 2 : 16;
            struct line *lines = realloc(drawing.lines, room * sizeof *lines);
            if (!lines) return;
            drawing.lines = lines;
            drawing.room = room;
        }
        drawing.lines[drawing.count++] = (struct line){drawing.pen, to};
    }
    drawing.pen = to;
}
DX_FN(LineTo);
static void d_Move(int16_t dh, int16_t dv) { d_MoveTo((int16_t)(drawing.pen.h + dh), (int16_t)(drawing.pen.v + dv)); }
DX_FN(Move);
static void d_Line(int16_t dh, int16_t dv) { d_LineTo((int16_t)(drawing.pen.h + dh), (int16_t)(drawing.pen.v + dv)); }
DX_FN(Line);
static void d_OpenRgn(void) {
    drawing.count = 0;
    drawing.open = true;
}
DX_FN(OpenRgn);

static int by_place(const void *a, const void *b) { return *(const int16_t *)a - *(const int16_t *)b; }
/* Where the outline crosses the middle of the row under v, in order. */
static size_t crossings(int v, int16_t *at) {
    size_t n = 0;
    for (size_t i = 0; i < drawing.count; i++) {
        Point a = drawing.lines[i].a, b = drawing.lines[i].b;
        if (a.v == b.v || v < (a.v < b.v ? a.v : b.v) || v >= (a.v < b.v ? b.v : a.v)) continue;
        double x = a.h + (v + 0.5 - a.v) * (b.h - a.h) / (b.v - a.v);
        at[n++] = narrow(ceil(x - 0.5)); /* the first pixel whose middle is not left of it */
    }
    qsort(at, n, sizeof *at, by_place);
    return n;
}
static void d_CloseRgn(RgnHandle out) {
    drawing.open = false;
    if (!out) return;
    d_HIShapeSetEmpty(out);
    int top = 32767, bottom = -32768;
    for (size_t i = 0; i < drawing.count; i++) {
        struct line l = drawing.lines[i];
        top = l.a.v < top ? l.a.v : top;
        bottom = l.a.v > bottom ? l.a.v : bottom;
        top = l.b.v < top ? l.b.v : top;
        bottom = l.b.v > bottom ? l.b.v : bottom;
    }
    int16_t *here = malloc((2 * drawing.count + 1) * sizeof *here);
    int16_t *next = here ? here + drawing.count : NULL;
    size_t n = here && top < bottom ? crossings(top, here) : 0;
    for (int from = top, v = top + 1; here && v <= bottom; v++) {
        size_t m = v < bottom ? crossings(v, next) : 0;
        bool same = v < bottom && m == n;
        for (size_t i = 0; same && i < n; i++) same = here[i] == next[i];
        if (same) continue;
        for (size_t i = 0; i + 1 < n; i += 2)
            if (here[i] < here[i + 1])
                d_HIShapeUnionWithRect(out, &(HIRect){here[i], from, here[i + 1] - here[i], v - from});
        for (size_t i = 0; i < m; i++) here[i] = next[i];
        n = m;
        from = v;
    }
    free(here);
    drawing.count = 0;
}
DX_FN(CloseRgn);
