/* HIShape: regions made of rectangles (HIServices).
 *
 * A shape is a list of rectangles that do not overlap, in bands: every
 * rectangle of a band has the same top and bottom, bands run downwards, and
 * a band's rectangles run rightwards with a gap between them. Bands that
 * touch and hold the same spans are one band, so equal areas have equal
 * lists. Combining two shapes walks the bands of both. */
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "../corefoundation/cf.h"

typedef struct { double x, y; } HIPoint;
typedef struct { double x, y, width, height; } HIRect;
typedef int32_t OSStatus;

struct box { double x0, y0, x1, y1; };
struct shape {
    struct cf_object base;
    struct box *boxes;
    size_t count, room;
};

enum { noErr = 0, paramErr = -50, memFullErr = -108 };
enum op { UNION, INTERSECT, DIFFERENCE, XOR };

static void shape_free(void *object) { free(((struct shape *)object)->boxes); }
/* Equal areas have equal lists. */
static Boolean shape_equal(const void *a, const void *b) {
    const struct shape *x = a, *y = b;
    for (size_t i = 0; x->count == y->count && i < x->count; i++) {
        struct box p = x->boxes[i], q = y->boxes[i];
        if (p.x0 != q.x0 || p.y0 != q.y0 || p.x1 != q.x1 || p.y1 != q.y1) return 0;
    }
    return x->count == y->count;
}
static CFHashCode shape_hash(const void *object) {
    const struct shape *s = object;
    CFHashCode h = s->count;
    for (size_t i = 0; i < s->count; i++) {
        struct box b = s->boxes[i];
        double edges[] = {b.x0 + 0.0, b.y0 + 0.0, b.x1 + 0.0, b.y1 + 0.0}; /* -0 hashes as 0 */
        h = h * 31 + cf_hash_bytes(edges, sizeof edges);
    }
    return h;
}
static const struct cf_ops shape_ops = {.destroy = shape_free, .equal = shape_equal, .hash = shape_hash};
CF_TYPE_ID(HIShape, CF_HISHAPE);

static struct shape *make(void) { return cf_alloc(NULL, sizeof(struct shape), CF_HISHAPE, &shape_ops); }
static bool add(struct shape *s, struct box b) {
    if (s->count == s->room) {
        size_t room = s->room ? s->room * 2 : 8;
        struct box *boxes = realloc(s->boxes, room * sizeof *boxes);
        if (!boxes) return false;
        s->boxes = boxes;
        s->room = room;
    }
    s->boxes[s->count++] = b;
    return true;
}
static struct box box_of(const HIRect *r) {
    double x1 = r->x + r->width, y1 = r->y + r->height;
    return (struct box){r->x < x1 ? r->x : x1, r->y < y1 ? r->y : y1, r->x < x1 ? x1 : r->x, r->y < y1 ? y1 : r->y};
}
static bool empty_box(struct box b) { return !(b.x1 > b.x0 && b.y1 > b.y0); }

static int by_value(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return x < y ? -1 : x > y;
}
/* The boxes of one shape that cover [y0, y1), from `at` on (bands only move down). */
static const struct box *band(const struct box *b, size_t n, size_t *at, double y, size_t *count) {
    while (*at < n && b[*at].y1 <= y) ++*at;
    size_t end = *at;
    while (end < n && b[end].y0 <= y) end++;
    *count = end - *at;
    return b + *at;
}
static bool inside(enum op op, bool a, bool b) {
    return op == UNION ? a || b : op == INTERSECT ? a && b : op == DIFFERENCE ? a && !b : a != b;
}

/* Put op(a, b) in out, which may be either of them. */
static OSStatus combine(enum op op, const struct box *a, size_t na, const struct box *b, size_t nb, struct shape *out) {
    struct shape made = {0};
    size_t edges = 0, ia = 0, ib = 0, last_band = 0, last_count = 0;
    double *ys = malloc((2 * (na + nb) + 1) * sizeof *ys), *xs = malloc((2 * (na + nb) + 1) * sizeof *xs);
    bool ok = ys && xs;
    for (size_t i = 0; ok && i < na; i++) { ys[edges++] = a[i].y0; ys[edges++] = a[i].y1; }
    for (size_t i = 0; ok && i < nb; i++) { ys[edges++] = b[i].y0; ys[edges++] = b[i].y1; }
    if (ok) qsort(ys, edges, sizeof *ys, by_value);
    for (size_t e = 0; ok && e + 1 < edges; e++) {
        double y0 = ys[e], y1 = ys[e + 1];
        if (y0 == y1) continue;
        size_t ca, cb, points = 0, start = made.count;
        const struct box *ba = band(a, na, &ia, y0, &ca), *bb = band(b, nb, &ib, y0, &cb);
        for (size_t i = 0; i < ca; i++) { xs[points++] = ba[i].x0; xs[points++] = ba[i].x1; }
        for (size_t i = 0; i < cb; i++) { xs[points++] = bb[i].x0; xs[points++] = bb[i].x1; }
        qsort(xs, points, sizeof *xs, by_value);
        size_t pa = 0, pb = 0;
        for (size_t i = 0; ok && i + 1 < points; i++) {
            double x0 = xs[i], x1 = xs[i + 1];
            if (x0 == x1) continue;
            while (pa < ca && ba[pa].x1 <= x0) pa++;
            while (pb < cb && bb[pb].x1 <= x0) pb++;
            if (!inside(op, pa < ca && ba[pa].x0 <= x0, pb < cb && bb[pb].x0 <= x0)) continue;
            if (made.count > start && made.boxes[made.count - 1].x1 == x0) made.boxes[made.count - 1].x1 = x1;
            else ok = add(&made, (struct box){x0, y0, x1, y1});
        }
        size_t count = made.count - start;
        bool same = count && count == last_count && made.boxes[last_band].y1 == y0;
        for (size_t i = 0; same && i < count; i++)
            same = made.boxes[last_band + i].x0 == made.boxes[start + i].x0 && made.boxes[last_band + i].x1 == made.boxes[start + i].x1;
        if (same) {
            for (size_t i = 0; i < count; i++) made.boxes[last_band + i].y1 = y1;
            made.count = start;
        } else {
            last_band = start;
            last_count = count;
        }
    }
    free(ys);
    free(xs);
    if (!ok) {
        free(made.boxes);
        return memFullErr;
    }
    free(out->boxes);
    out->boxes = made.boxes;
    out->count = made.count;
    out->room = made.room;
    return noErr;
}
static struct shape *combined(enum op op, const struct shape *a, const struct shape *b) {
    struct shape *s = a && b ? make() : NULL;
    if (s && combine(op, a->boxes, a->count, b->boxes, b->count, s)) {
        d_CFRelease(s);
        return NULL;
    }
    return s;
}

/* ---- making shapes ---- */

static struct shape *d_HIShapeCreateEmpty(void) { return make(); }
DX_FN(HIShapeCreateEmpty);
static struct shape *d_HIShapeCreateWithRect(const HIRect *r) {
    struct shape *s = r ? make() : NULL;
    if (s && !empty_box(box_of(r))) add(s, box_of(r));
    return s;
}
DX_FN(HIShapeCreateWithRect);
static struct shape *d_HIShapeCreateCopy(const struct shape *from) {
    struct shape *s = from ? make() : NULL;
    for (size_t i = 0; s && i < from->count; i++) add(s, from->boxes[i]);
    return s;
}
DX_FN(HIShapeCreateCopy);
static struct shape *d_HIShapeCreateUnion(const struct shape *a, const struct shape *b) { return combined(UNION, a, b); }
DX_FN(HIShapeCreateUnion);
static struct shape *d_HIShapeCreateIntersection(const struct shape *a, const struct shape *b) { return combined(INTERSECT, a, b); }
DX_FN(HIShapeCreateIntersection);
static struct shape *d_HIShapeCreateDifference(const struct shape *a, const struct shape *b) { return combined(DIFFERENCE, a, b); }
DX_FN(HIShapeCreateDifference);
static struct shape *d_HIShapeCreateXor(const struct shape *a, const struct shape *b) { return combined(XOR, a, b); }
DX_FN(HIShapeCreateXor);
DX_EXPORT("_HIShapeCreateMutable", d_HIShapeCreateEmpty);
DX_EXPORT("_HIShapeCreateMutableCopy", d_HIShapeCreateCopy);
DX_EXPORT("_HIShapeCreateMutableWithRect", d_HIShapeCreateWithRect);

/* ---- asking about them ---- */

static Boolean d_HIShapeIsEmpty(const struct shape *s) { return !s || !s->count; }
DX_FN(HIShapeIsEmpty);
static Boolean d_HIShapeIsRectangular(const struct shape *s) { return s && s->count == 1; }
DX_FN(HIShapeIsRectangular);
static Boolean d_HIShapeContainsPoint(const struct shape *s, const HIPoint *p) {
    for (size_t i = 0; s && p && i < s->count; i++)
        if (p->x >= s->boxes[i].x0 && p->x < s->boxes[i].x1 && p->y >= s->boxes[i].y0 && p->y < s->boxes[i].y1) return 1;
    return 0;
}
DX_FN(HIShapeContainsPoint);
static Boolean d_HIShapeIntersectsRect(const struct shape *s, const HIRect *r) {
    if (!s || !r) return 0;
    struct box b = box_of(r);
    if (empty_box(b)) return 0;
    for (size_t i = 0; i < s->count; i++)
        if (b.x0 < s->boxes[i].x1 && b.x1 > s->boxes[i].x0 && b.y0 < s->boxes[i].y1 && b.y1 > s->boxes[i].y0) return 1;
    return 0;
}
DX_FN(HIShapeIntersectsRect);
static HIRect *d_HIShapeGetBounds(const struct shape *s, HIRect *out) {
    if (!out) return NULL;
    *out = (HIRect){0};
    if (!s || !s->count) return out;
    struct box b = s->boxes[0];
    for (size_t i = 1; i < s->count; i++) {
        if (s->boxes[i].x0 < b.x0) b.x0 = s->boxes[i].x0;
        if (s->boxes[i].x1 > b.x1) b.x1 = s->boxes[i].x1;
        if (s->boxes[i].y1 > b.y1) b.y1 = s->boxes[i].y1;
    }
    *out = (HIRect){b.x0, b.y0, b.x1 - b.x0, b.y1 - b.y0};
    return out;
}
DX_FN(HIShapeGetBounds);
static HIRect rect_at(const struct shape *s, size_t i) {
    struct box b = s->boxes[i];
    return (HIRect){b.x0, b.y0, b.x1 - b.x0, b.y1 - b.y0};
}
static OSStatus d_HIShapeReplacePathInCGContext(const struct shape *s, void *context) {
    static void (*begin)(void *), (*add_rect)(void *, HIRect);
    if (!s || !context) return paramErr;
    if (!begin) {
        add_rect = (void (*)(void *, HIRect))dx_registry_lookup("_CGContextAddRect");
        begin = (void (*)(void *))dx_registry_lookup("_CGContextBeginPath");
    }
    begin(context);
    for (size_t i = 0; i < s->count; i++) add_rect(context, rect_at(s, i));
    return noErr;
}
DX_FN(HIShapeReplacePathInCGContext);

/* Calls back with 1 to begin, 2 for each rectangle, 3 at the end. */
typedef OSStatus (*shape_callback)(int message, const struct shape *s, const HIRect *r, void *context);
static OSStatus d_HIShapeEnumerate(const struct shape *s, uint32_t options, shape_callback call, void *context) {
    if (!s || !call) return paramErr;
    bool from_bottom = options & 1, from_right = options & 2;
    OSStatus status = call(1, s, NULL, context);
    size_t n = s->count;
    for (size_t done = 0; !status && done < n;) {
        size_t start, end; /* one band */
        if (from_bottom) {
            start = end = n - done;
            while (start && s->boxes[start - 1].y0 == s->boxes[end - 1].y0) start--;
        } else {
            start = end = done;
            while (end < n && s->boxes[end].y0 == s->boxes[start].y0) end++;
        }
        for (size_t i = start; !status && i < end; i++) {
            HIRect r = rect_at(s, from_right ? end - 1 - (i - start) : i);
            status = call(2, s, &r, context);
        }
        done += end - start;
    }
    OSStatus last = call(3, s, NULL, context);
    return status ? status : last;
}
DX_FN(HIShapeEnumerate);

/* ---- changing them ---- */

static OSStatus d_HIShapeSetEmpty(struct shape *s) {
    if (!s) return paramErr;
    s->count = 0;
    return noErr;
}
DX_FN(HIShapeSetEmpty);
static OSStatus d_HIShapeSetWithShape(struct shape *s, const struct shape *from) {
    return s && from ? combine(UNION, from->boxes, from->count, NULL, 0, s) : paramErr;
}
DX_FN(HIShapeSetWithShape);
static OSStatus into(enum op op, const struct shape *a, const struct shape *b, struct shape *out) {
    return a && b && out ? combine(op, a->boxes, a->count, b->boxes, b->count, out) : paramErr;
}
static OSStatus d_HIShapeUnion(const struct shape *a, const struct shape *b, struct shape *out) { return into(UNION, a, b, out); }
DX_FN(HIShapeUnion);
static OSStatus d_HIShapeIntersect(const struct shape *a, const struct shape *b, struct shape *out) { return into(INTERSECT, a, b, out); }
DX_FN(HIShapeIntersect);
static OSStatus d_HIShapeDifference(const struct shape *a, const struct shape *b, struct shape *out) { return into(DIFFERENCE, a, b, out); }
DX_FN(HIShapeDifference);
static OSStatus d_HIShapeXor(const struct shape *a, const struct shape *b, struct shape *out) { return into(XOR, a, b, out); }
DX_FN(HIShapeXor);
static OSStatus d_HIShapeUnionWithRect(struct shape *s, const HIRect *r) {
    if (!s || !r) return paramErr;
    struct box b = box_of(r);
    return empty_box(b) ? noErr : combine(UNION, s->boxes, s->count, &b, 1, s);
}
DX_FN(HIShapeUnionWithRect);
static OSStatus d_HIShapeOffset(struct shape *s, double dx, double dy) {
    if (!s) return paramErr;
    for (size_t i = 0; i < s->count; i++) {
        struct box *b = &s->boxes[i];
        *b = (struct box){b->x0 + dx, b->y0 + dy, b->x1 + dx, b->y1 + dy};
    }
    return noErr;
}
DX_FN(HIShapeOffset);
/* Along one axis (the other amount is 0): inwards, what is left once the
 * outside has grown by that much; outwards, the shape grown. */
static OSStatus inset(struct shape *s, double dx, double dy) {
    if (!s->count || (!dx && !dy)) return noErr;
    HIRect bounds;
    d_HIShapeGetBounds(s, &bounds);
    bool shrink = dx >= 0 && dy >= 0;
    dx = dx < 0 ? -dx : dx;
    dy = dy < 0 ? -dy : dy;
    struct shape grown = {0}, outside = {0};
    OSStatus status = noErr;
    const struct shape *from = s;
    struct box around = {bounds.x - dx - 1, bounds.y - dy - 1, bounds.x + bounds.width + dx + 1, bounds.y + bounds.height + dy + 1};
    if (shrink) {
        status = combine(DIFFERENCE, &around, 1, s->boxes, s->count, &outside);
        from = &outside;
    }
    for (size_t i = 0; !status && i < from->count; i++) {
        struct box b = from->boxes[i];
        b = (struct box){b.x0 - dx, b.y0 - dy, b.x1 + dx, b.y1 + dy};
        status = combine(UNION, grown.boxes, grown.count, &b, 1, &grown);
    }
    if (!status) status = shrink ? combine(DIFFERENCE, s->boxes, s->count, grown.boxes, grown.count, s)
                                 : combine(UNION, grown.boxes, grown.count, NULL, 0, s);
    free(grown.boxes);
    free(outside.boxes);
    return status;
}
static OSStatus d_HIShapeInset(struct shape *s, double dx, double dy) {
    if (!s) return paramErr;
    OSStatus status = inset(s, dx, 0);
    return status ? status : inset(s, 0, dy);
}
DX_FN(HIShapeInset);
