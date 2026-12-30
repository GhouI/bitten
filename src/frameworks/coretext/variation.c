/* Variable fonts, as the OpenType specification lays them out: the axes of
 * design a font has (fvar), what a position on them means (avar), and how
 * each glyph's points and widths move from the default design (gvar). A face
 * at such a position is a face of its own, sharing the file's bytes. */
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "ct.h"

#define TAG(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))
static uint16_t u16(const uint8_t *p) { return (uint16_t)(p[0] << 8 | p[1]); }
static int16_t s16(const uint8_t *p) { return (int16_t)u16(p); }
static uint32_t u32(const uint8_t *p) { return (uint32_t)u16(p) << 16 | u16(p + 2); }
static double fixed(const uint8_t *p) { return (int32_t)u32(p) / 65536.0; }
static double f2dot14(const uint8_t *p) { return s16(p) / 16384.0; }
enum { MOST_AXES = 64 };

/* ---- axes ---- */

static const uint8_t *axis_record(const struct ttf *f, int i, int *count) {
    uint32_t length = 0;
    const uint8_t *t = ttf_table(f, TAG('f', 'v', 'a', 'r'), &length);
    *count = 0;
    if (!t || length < 16 || u16(t) != 1) return NULL;
    uint32_t at = u16(t + 4), n = u16(t + 8), size = u16(t + 10);
    if (!n || n > MOST_AXES || size < 20 || (uint64_t)at + (uint64_t)n * size > length) return NULL;
    *count = (int)n;
    return i >= 0 && i < (int)n ? t + at + (uint32_t)i * size : NULL;
}
int ttf_axis_count(const struct ttf *f) {
    int n;
    axis_record(f, 0, &n);
    return n;
}
bool ttf_axis(const struct ttf *f, int i, struct ttf_axis *axis) {
    int n;
    const uint8_t *r = axis_record(f, i, &n);
    if (!r) return false;
    *axis = (struct ttf_axis){u32(r), fixed(r + 4), fixed(r + 8), fixed(r + 12), (u16(r + 16) & 1) != 0, ""};
    ttf_name(f, u16(r + 18), axis->name, sizeof axis->name);
    if (!axis->name[0]) snprintf(axis->name, sizeof axis->name, "%c%c%c%c", r[0], r[1], r[2], r[3]);
    return true;
}
double ttf_axis_value(const struct ttf *f, int i) {
    struct ttf_axis a;
    return f->design ? f->design[i] : ttf_axis(f, i, &a) ? a.normal : 0;
}

/* A value on axis i as a place from -1 through 0, the default, to 1. */
static double place(const struct ttf *f, int i, double v) {
    struct ttf_axis a;
    if (!ttf_axis(f, i, &a)) return 0;
    v = fmin(fmax(v, a.least), a.most);
    v = v < a.normal ? (v - a.normal) / (a.normal - a.least) : v > a.normal ? (v - a.normal) / (a.most - a.normal) : 0;
    uint32_t length = 0, at = 8;
    const uint8_t *t = ttf_table(f, TAG('a', 'v', 'a', 'r'), &length);
    if (!t || length < 8 || i >= u16(t + 6)) return v;
    for (int skip = i; at + 2 <= length; skip--) {
        unsigned n = u16(t + at);
        if (at + 2 + 4ull * n > length) return v;
        const uint8_t *map = t + at + 2;
        at += 2 + 4 * n;
        if (skip) continue;
        for (unsigned k = 1; k < n; k++) {
            double x0 = f2dot14(map + 4 * k - 4), x1 = f2dot14(map + 4 * k), y0 = f2dot14(map + 4 * k - 2), y1 = f2dot14(map + 4 * k + 2);
            if (v >= x0 && v <= x1) return x1 > x0 ? y0 + (y1 - y0) * (v - x0) / (x1 - x0) : y1;
        }
        return v;
    }
    return v;
}

struct ttf *ttf_varied(struct ttf *f, const double *values) {
    static struct variant { struct variant *next; struct ttf face; } *made;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    struct ttf *base = f->base ? f->base : f;
    int n = ttf_axis_count(base);
    double design[MOST_AXES], places[MOST_AXES];
    bool moved = false;
    for (int i = 0; i < n; i++) {
        struct ttf_axis a;
        ttf_axis(base, i, &a);
        design[i] = fmin(fmax(values[i], a.least), a.most);
        places[i] = place(base, i, design[i]);
        moved |= design[i] != a.normal;
    }
    if (!moved) return base;
    size_t size = (size_t)n * sizeof(double);
    pthread_mutex_lock(&lock);
    struct variant *v = made;
    while (v && (v->face.base != base || memcmp(v->face.design, design, size))) v = v->next;
    if (!v && (v = malloc(sizeof *v + 2 * size))) {
        double *kept = (double *)(v + 1);
        v->face = *base;
        v->face.base = base;
        v->face.design = memcpy(kept, design, size);
        v->face.places = memcpy(kept + n, places, size);
        for (int i = 0; i < n; i++) {
            struct ttf_axis a;
            ttf_axis(base, i, &a);
            if (a.tag == TAG('w', 'g', 'h', 't')) v->face.weight = (int)lround(design[i]);
            if (a.tag == TAG('i', 't', 'a', 'l')) v->face.italic = design[i] >= 0.5;
            if (a.tag == TAG('s', 'l', 'n', 't')) v->face.italic = design[i] != 0;
        }
        v->next = made;
        made = v;
    }
    pthread_mutex_unlock(&lock);
    return v ? &v->face : base;
}

/* ---- the points of a glyph ---- */

struct reader { const uint8_t *p, *end; bool bad; };
static unsigned byte(struct reader *r) {
    if (r->p >= r->end) { r->bad = true; return 0; }
    return *r->p++;
}
static int word(struct reader *r) {
    unsigned high = byte(r);
    return (int16_t)(high << 8 | byte(r));
}

/* The points a set of deltas is for, each marked in `which`, and in order in
 * `list` (that many are returned), or -1 for every point. */
static int read_points(struct reader *r, uint16_t *list, int most) {
    int count = (int)byte(r);
    if (!count) return -1;
    if (count & 0x80) count = (count & 0x7f) << 8 | (int)byte(r);
    if (count > most) { r->bad = true; return 0; }
    unsigned at = 0;
    for (int i = 0; i < count && !r->bad;) {
        unsigned control = byte(r);
        for (unsigned run = (control & 0x7f) + 1; run && i < count; run--) {
            at += control & 0x80 ? (uint16_t)word(r) : byte(r);
            list[i++] = (uint16_t)at;
        }
    }
    return count;
}
static void read_deltas(struct reader *r, double *out, int count) {
    for (int i = 0; i < count && !r->bad;) {
        unsigned control = byte(r);
        for (unsigned run = (control & 0x3f) + 1; run && i < count; run--)
            out[i++] = control & 0x80 ? 0 : control & 0x40 ? word(r) : (int8_t)byte(r);
    }
}

/* How much of a change made for `peak` holds at the face's place. */
static double share(const struct ttf *f, int axes, const uint8_t *peak, const uint8_t *from, const uint8_t *to) {
    double share = 1;
    for (int i = 0; i < axes; i++) {
        double p = f2dot14(peak + 2 * i), v = f->places[i];
        if (!p || v == p) continue;
        if (from) {
            double a = f2dot14(from + 2 * i), b = f2dot14(to + 2 * i);
            if (a > p || p > b || (a < 0 && b > 0)) continue;
            if (v <= a || v >= b) return 0;
            share *= v < p ? (v - a) / (p - a) : (b - v) / (b - p);
        } else {
            if (v / p <= 0 || v / p > 1) return 0;
            share *= v / p;
        }
    }
    return share;
}

/* Points of a contour the font says nothing of follow their neighbours. */
static void follow(const double *at, double *delta, const bool *told, int first, int last) {
    int start = first;
    while (start <= last && !told[start]) start++;
    if (start > last) return;
    int n = last - first + 1, one = start;
    do {
        int two = one;
        do two = two == last ? first : two + 1; while (!told[two]);
        double a = at[one], b = at[two], da = delta[one], db = delta[two];
        if (a > b) { double t = a; a = b, b = t, t = da, da = db, db = t; }
        for (int i = one == last ? first : one + 1, left = n; i != two && left--; i = i == last ? first : i + 1)
            delta[i] = a == b ? (da == db ? da : 0) : at[i] <= a ? da : at[i] >= b ? db : da + (db - da) * (at[i] - a) / (b - a);
        one = two;
    } while (one != start);
}

bool ttf_glyph_moves(const struct ttf *f, uint16_t glyph, int points, const uint8_t *ends, int contours, const double *xs, const double *ys,
                     double *dx, double *dy) {
    uint32_t length = 0;
    const uint8_t *t = f->places ? ttf_table(f, TAG('g', 'v', 'a', 'r'), &length) : NULL;
    int axes = ttf_axis_count(f), all = points + 4; /* four more places: where the glyph starts and ends */
    if (!t || length < 20 || u16(t + 4) != axes || glyph >= u16(t + 12)) return false;
    bool longs = u16(t + 14) & 1;
    uint32_t shared = u32(t + 8), base = u32(t + 16), at = 20 + (longs ? 4u : 2u) * glyph;
    if (at + (longs ? 8 : 4) > length || (uint64_t)shared + 2ull * axes * u16(t + 6) > length) return false;
    uint64_t a = base + (longs ? (uint64_t)u32(t + at) : 2ull * u16(t + at)), b = base + (longs ? (uint64_t)u32(t + at + 4) : 2ull * u16(t + at + 2));
    if (b > length || a + 4 > b) return false;
    const uint8_t *g = t + a, *end = t + b, *head = g + 4;
    unsigned tuples = u16(g);
    if (u16(g + 2) > b - a) return false;
    struct reader r = {g + u16(g + 2), end, false};
    uint16_t *common = malloc((size_t)all * 2 * sizeof *common), *own = common + all;
    double *change = malloc((size_t)all * 4 * sizeof *change);
    bool *told = malloc((size_t)all);
    if (!common || !change || !told) goto done;
    memset(dx, 0, (size_t)all * sizeof *dx);
    memset(dy, 0, (size_t)all * sizeof *dy);
    int ncommon = tuples & 0x8000 ? read_points(&r, common, all) : -1;
    for (unsigned k = 0; k < (tuples & 0xfff) && !r.bad; k++) {
        if (head + 4 > end) break;
        unsigned size = u16(head), index = u16(head + 2);
        head += 4;
        const uint8_t *peak = t + shared + 2 * (uint32_t)axes * (index & 0xfff), *from = NULL, *to = NULL;
        if (index & 0x8000) peak = head, head += 2 * axes;
        else if ((index & 0xfff) >= u16(t + 6)) break;
        if (index & 0x4000) from = head, to = head + 2 * axes, head += 4 * axes;
        if (head > end || size > (size_t)(end - r.p)) break;
        struct reader one = {r.p, r.p + size, false};
        r.p += size;
        double part = share(f, axes, peak, from, to);
        if (part == 0) continue;
        int n = index & 0x2000 ? read_points(&one, own, all) : ncommon;
        const uint16_t *list = index & 0x2000 ? own : common;
        int count = n < 0 ? all : n;
        double *read = change + 2 * all, *cx = change, *cy = change + all;
        read_deltas(&one, read, count);
        read_deltas(&one, read + all, count);
        if (one.bad) continue;
        memset(told, n < 0, (size_t)all);
        memset(change, 0, (size_t)all * 2 * sizeof *change);
        for (int i = 0; i < count; i++) {
            int p = n < 0 ? i : list[i];
            if (p >= all) continue;
            cx[p] = read[i], cy[p] = read[all + i];
            told[p] = true;
        }
        if (n >= 0)
            for (int c = 0, first = 0; c < contours; c++) {
                int last = u16(ends + 2 * c);
                if (last < first || last >= points) break;
                follow(xs, cx, told, first, last);
                follow(ys, cy, told, first, last);
                first = last + 1;
            }
        for (int i = 0; i < all; i++) dx[i] += part * cx[i], dy[i] += part * cy[i];
    }
done:
    free(common);
    free(change);
    free(told);
    return common && change && told;
}
