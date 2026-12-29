/* Compact Font Format fonts (Adobe's Technical Note 5176), alone or as the
 * `CFF ` table of an OpenType font, and the Type 2 charstrings (5177) their
 * glyphs are drawn by. Hints are passed over. */
#include <stdlib.h>
#include <string.h>

#include "ct.h"

struct index { uint32_t count, offsets, base; int size; };     /* base: where offset 0 would be */
struct private { struct index subrs; };
struct cff {
    const uint8_t *data;
    size_t size;
    struct index strings, global, glyphs;
    struct private *fonts;                /* one, or a CID font's many */
    int font_count;
    uint32_t select;                      /* FDSelect; 0 for none */
    uint32_t encoding;
    uint16_t *charset;                    /* the name (or CID) of each glyph */
    bool cid;
    CGAffineTransform matrix, *font_matrix;
};

static bool in(const struct cff *f, uint64_t at, uint64_t n) { return at <= f->size && n <= f->size - at; }
static uint32_t number(const struct cff *f, uint64_t at, int size) {
    uint32_t v = 0;
    if (!in(f, at, (uint64_t)size)) return 0;
    for (int i = 0; i < size; i++) v = v << 8 | f->data[at + (uint64_t)i];
    return v;
}

/* Where the index ends, or 0. */
static uint32_t read_index(const struct cff *f, uint32_t at, struct index *out) {
    *out = (struct index){0};
    if (!in(f, at, 2)) return 0;
    out->count = number(f, at, 2);
    if (!out->count) return at + 2;
    out->size = (int)number(f, at + 2, 1);
    out->offsets = at + 3;
    uint64_t base = (uint64_t)at + 3 + (uint64_t)(out->count + 1) * (uint64_t)out->size - 1;
    if (out->size < 1 || out->size > 4 || !in(f, base, 1)) return *out = (struct index){0}, 0;
    out->base = (uint32_t)base;
    uint64_t end = base + number(f, out->offsets + (uint64_t)out->count * (uint64_t)out->size, out->size);
    return end <= f->size ? (uint32_t)end : 0;
}
static const uint8_t *item(const struct cff *f, const struct index *x, uint32_t i, uint32_t *length) {
    if (i >= x->count) return NULL;
    uint32_t from = number(f, x->offsets + (uint64_t)i * (uint64_t)x->size, x->size),
             to = number(f, x->offsets + (uint64_t)(i + 1) * (uint64_t)x->size, x->size);
    if (from < 1 || to < from || !in(f, (uint64_t)x->base + from, to - from)) return NULL;
    *length = to - from;
    return f->data + x->base + from;
}

/* ---- dictionaries ---- */

/* The numbers before an operator (two-byte ones are 1200 and up); how many. */
static int dict(const uint8_t *p, uint32_t n, int wanted, double *out, int room) {
    double held[48];
    int count = 0;
    for (const uint8_t *end = p + n; p < end;) {
        int b = *p++;
        double v = 0;
        if (b <= 21) {
            int op = b == 12 && p < end ? 1200 + *p++ : b;
            if (op == wanted) {
                for (int i = 0; i < count && i < room; i++) out[i] = held[i];
                return count;
            }
            count = 0;
            continue;
        }
        if (b == 28 && end - p >= 2) v = (int16_t)(p[0] << 8 | p[1]), p += 2;
        else if (b == 29 && end - p >= 4) v = (int32_t)((uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]), p += 4;
        else if (b == 30) {
            char text[64];
            size_t k = 0;
            for (bool more = true; more && p < end;) {
                int pair = *p++;
                for (int half = 0; half < 2 && more; half++) {
                    int d = half ? pair & 15 : pair >> 4;
                    if (d == 15) more = false;
                    else if (k + 2 < sizeof text) {
                        text[k++] = "0123456789.EE -"[d];
                        if (d == 12) text[k++] = '-';
                    }
                }
            }
            text[k] = 0;
            v = strtod(text, NULL);
        } else if (b >= 32 && b <= 246) v = b - 139;
        else if (b >= 247 && b <= 250 && p < end) v = (b - 247) * 256 + *p++ + 108;
        else if (b >= 251 && b <= 254 && p < end) v = -(b - 251) * 256 - *p++ - 108;
        if (count < 48) held[count++] = v;
    }
    return -1;
}
static struct private read_private(const struct cff *f, const uint8_t *d, uint32_t n) {
    struct private p = {{0}};
    double where[2], subrs;
    if (dict(d, n, 18, where, 2) == 2 && where[0] >= 0 && where[1] >= 0 && in(f, (uint64_t)where[1], (uint64_t)where[0]) &&
        dict(f->data + (uint32_t)where[1], (uint32_t)where[0], 19, &subrs, 1) == 1 && subrs > 0)
        read_index(f, (uint32_t)(where[1] + subrs), &p.subrs);
    return p;
}
static bool read_matrix(const uint8_t *d, uint32_t n, CGAffineTransform *m) {
    double v[6];
    if (dict(d, n, 1207, v, 6) != 6) return false;
    *m = (CGAffineTransform){v[0], v[1], v[2], v[3], v[4], v[5]};
    return true;
}

static void read_charset(struct cff *f, uint32_t at) {
    uint32_t n = f->glyphs.count;
    if (at <= 2) {                                              /* ISOAdobe; the expert ones are not told apart */
        for (uint32_t g = 0; g < n; g++) f->charset[g] = (uint16_t)(at == 0 ? g : 0);
        return;
    }
    int format = (int)number(f, at++, 1);
    for (uint32_t g = 1; g < n;) {
        if (!in(f, at, 2)) return;
        uint32_t first = number(f, at, 2), left = format ? number(f, at + 2, format) : 0;
        at += 2 + (uint32_t)format;
        if (format > 2) return;
        for (uint32_t k = 0; k <= left && g < n; k++) f->charset[g++] = (uint16_t)(first + k);
    }
}

struct cff *cff_open(const uint8_t *data, size_t size) {
    struct cff *f = calloc(1, sizeof *f);
    if (!f) return NULL;
    f->data = data;
    f->size = size < UINT32_MAX ? size : UINT32_MAX;
    f->matrix = (CGAffineTransform){0.001, 0, 0, 0.001, 0, 0};
    struct index names, tops, list;
    uint32_t at = size >= 4 && data[0] == 1 ? read_index(f, data[2], &names) : 0, n = 0;
    if (at) at = read_index(f, at, &tops);
    if (at) at = read_index(f, at, &f->strings);
    if (at) read_index(f, at, &f->global);
    const uint8_t *top = at ? item(f, &tops, 0, &n) : NULL;
    double v[4];
    if (!top || dict(top, n, 17, v, 1) != 1 || v[0] <= 0 || !read_index(f, (uint32_t)v[0], &f->glyphs) || !f->glyphs.count) goto fail;
    read_matrix(top, n, &f->matrix);
    f->cid = dict(top, n, 1230, v, 3) >= 0;
    if (!f->cid && dict(top, n, 16, v, 1) == 1) f->encoding = (uint32_t)v[0];
    f->charset = calloc(f->glyphs.count, sizeof *f->charset);
    if (!f->charset) goto fail;
    read_charset(f, dict(top, n, 15, v, 1) == 1 && v[0] > 0 ? (uint32_t)v[0] : 0);
    if (f->cid && dict(top, n, 1236, v, 1) == 1 && read_index(f, (uint32_t)v[0], &list) && list.count) {
        f->font_count = (int)list.count;
        if (dict(top, n, 1237, v, 1) == 1) f->select = (uint32_t)v[0];
    } else f->font_count = 1, list.count = 0;
    f->fonts = calloc((size_t)f->font_count, sizeof *f->fonts);
    f->font_matrix = calloc((size_t)f->font_count, sizeof *f->font_matrix);
    if (!f->fonts || !f->font_matrix) goto fail;
    bool whole = dict(top, n, 1207, v, 4) >= 0;
    for (int i = 0; i < f->font_count; i++) {
        uint32_t length = n;
        const uint8_t *d = list.count ? item(f, &list, (uint32_t)i, &length) : top;
        f->font_matrix[i] = CG_IDENTITY;
        if (!d) continue;
        f->fonts[i] = read_private(f, d, length);
        /* A CID font's parts may have the scale instead of the whole, or as well. */
        CGAffineTransform m;
        if (list.count && read_matrix(d, length, &m)) f->font_matrix[i] = whole ? m : cg_concat(m, (CGAffineTransform){1000, 0, 0, 1000, 0, 0});
    }
    return f;
fail:
    cff_close(f);
    return NULL;
}
void cff_close(struct cff *f) {
    if (!f) return;
    free(f->charset);
    free(f->fonts);
    free(f->font_matrix);
    free(f);
}
int cff_glyph_count(const struct cff *f) { return (int)f->glyphs.count; }
bool cff_is_cid(const struct cff *f) { return f->cid; }
CGAffineTransform cff_matrix(const struct cff *f) { return f->matrix; }
uint16_t cff_cid(const struct cff *f, uint16_t glyph) { return glyph < f->glyphs.count ? f->charset[glyph] : 0; }

/* ---- which glyph ---- */

uint16_t cff_glyph_for_cid(const struct cff *f, uint32_t cid) {
    if (cid < f->glyphs.count && f->charset[cid] == cid) return (uint16_t)cid;
    for (uint32_t g = 0; g < f->glyphs.count; g++) if (f->charset[g] == cid) return (uint16_t)g;
    return 0;
}
static bool names(const struct cff *f, uint32_t sid, const char *name) {
    if (sid < 391) return !strcmp(cff_standard_strings[sid], name);
    uint32_t n;
    const uint8_t *s = item(f, &f->strings, sid - 391, &n);
    return s && strlen(name) == n && !memcmp(s, name, n);
}
uint16_t cff_glyph_for_name(const struct cff *f, const char *name) {
    for (uint32_t g = 1; !f->cid && g < f->glyphs.count; g++) if (names(f, f->charset[g], name)) return (uint16_t)g;
    return 0;
}
/* By the font's own encoding. */
uint16_t cff_glyph_for_code(const struct cff *f, int code) {
    if (f->encoding <= 1) {
        const char *name = f->encoding ? NULL : ct_standard_name(code);
        return name ? cff_glyph_for_name(f, name) : 0;
    }
    int format = (int)number(f, f->encoding, 1), n = (int)number(f, f->encoding + 1, 1);
    uint32_t at = f->encoding + 2, glyph = 1;
    for (int i = 0; i < n; i++) {
        if ((format & 127) == 0) {
            if ((int)number(f, at++, 1) == code) return (uint16_t)glyph;
            glyph++;
        } else {
            int first = (int)number(f, at, 1), left = (int)number(f, at + 1, 1);
            at += 2;
            if (code >= first && code <= first + left) return (uint16_t)(glyph + (uint32_t)(code - first));
            glyph += (uint32_t)left + 1;
        }
    }
    if (!(format & 128)) return 0;
    n = (int)number(f, at++, 1);
    for (int i = 0; i < n; i++, at += 3) {
        if ((int)number(f, at, 1) != code) continue;
        uint32_t sid = number(f, at + 1, 2);
        for (uint32_t g = 1; g < f->glyphs.count; g++) if (f->charset[g] == sid) return (uint16_t)g;
    }
    return 0;
}

/* ---- charstrings ---- */

struct drawing {
    const struct cff *f;
    const struct index *subrs;
    const CGAffineTransform *t;
    struct cg_path *path;
    double v[256];
    int n, hints;
    CGPoint at;
    bool open, wide, done;
    int depth;
};
static CGPoint placed(const struct drawing *d) { return d->t ? cg_apply(*d->t, d->at) : d->at; }
static void finish(struct drawing *d) {
    if (d->open) cg_path_close(d->path);
    d->open = false;
}
static void move(struct drawing *d, double x, double y) {
    finish(d);
    d->at.x += x, d->at.y += y;
    cg_path_move(d->path, placed(d));
    d->open = true;
}
static void line(struct drawing *d, double x, double y) {
    d->at.x += x, d->at.y += y;
    if (d->open) cg_path_line(d->path, placed(d));
}
static void curve(struct drawing *d, double ax, double ay, double bx, double by, double cx, double cy) {
    d->at.x += ax, d->at.y += ay;
    CGPoint a = placed(d);
    d->at.x += bx, d->at.y += by;
    CGPoint b = placed(d);
    d->at.x += cx, d->at.y += cy;
    if (d->open) cg_path_curve(d->path, a, b, placed(d));
}
/* The glyph's width may come before the first operator's own numbers. */
static int skip_width(struct drawing *d, bool there) {
    int from = !d->wide && there;
    d->wide = true;
    return from;
}

static void run(struct drawing *d, const uint8_t *p, uint32_t length) {
    if (++d->depth > 12) { d->depth--; return; }
    double *v = d->v;
    for (const uint8_t *end = p + length; p < end && !d->done;) {
        int b = *p++, i = 0;
        if (b >= 32 || b == 28) {
            double x = 0;
            if (b == 28 && end - p >= 2) x = (int16_t)(p[0] << 8 | p[1]), p += 2;
            else if (b <= 246) x = b - 139;
            else if (b <= 250 && p < end) x = (b - 247) * 256 + *p++ + 108;
            else if (b <= 254 && p < end) x = -(b - 251) * 256 - *p++ - 108;
            else if (b == 255 && end - p >= 4) x = (int32_t)((uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]) / 65536.0, p += 4;
            if (d->n < 256) v[d->n++] = x;
            continue;
        }
        int n = d->n;
        switch (b) {
        case 1: case 3: case 18: case 23:                       /* stems */
            skip_width(d, n & 1);
            d->hints += n / 2;
            break;
        case 19: case 20:                                       /* masks, with stems left out before them */
            skip_width(d, n & 1);
            d->hints += n / 2;
            p += (d->hints + 7) / 8;
            break;
        /* Moves go by the last numbers: a width, or what a careless font left, is before them. */
        case 21: d->wide = true; if (n >= 2) move(d, v[n - 2], v[n - 1]); break;
        case 22: d->wide = true; if (n >= 1) move(d, v[n - 1], 0); break;
        case 4: d->wide = true; if (n >= 1) move(d, 0, v[n - 1]); break;
        case 5: for (; i + 2 <= n; i += 2) line(d, v[i], v[i + 1]); break;
        case 6: case 7:
            for (bool across = b == 6; i < n; i++, across = !across) line(d, across ? v[i] : 0, across ? 0 : v[i]);
            break;
        case 8: for (; i + 6 <= n; i += 6) curve(d, v[i], v[i + 1], v[i + 2], v[i + 3], v[i + 4], v[i + 5]); break;
        case 24:
            for (; i + 8 <= n; i += 6) curve(d, v[i], v[i + 1], v[i + 2], v[i + 3], v[i + 4], v[i + 5]);
            if (i + 2 <= n) line(d, v[i], v[i + 1]);
            break;
        case 25:
            for (; i + 8 <= n; i += 2) line(d, v[i], v[i + 1]);
            if (i + 6 <= n) curve(d, v[i], v[i + 1], v[i + 2], v[i + 3], v[i + 4], v[i + 5]);
            break;
        case 26: {
            double x = n & 1 ? v[i++] : 0;
            for (; i + 4 <= n; i += 4, x = 0) curve(d, x, v[i], v[i + 1], v[i + 2], 0, v[i + 3]);
            break;
        }
        case 27: {
            double y = n & 1 ? v[i++] : 0;
            for (; i + 4 <= n; i += 4, y = 0) curve(d, v[i], y, v[i + 1], v[i + 2], v[i + 3], 0);
            break;
        }
        case 30: case 31:
            for (bool across = b == 31; i + 4 <= n; i += 4, across = !across) {
                double last = n - i == 5 ? v[i + 4] : 0;
                if (across) curve(d, v[i], 0, v[i + 1], v[i + 2], last, v[i + 3]);
                else curve(d, 0, v[i], v[i + 1], v[i + 2], v[i + 3], last);
            }
            break;
        case 10: case 29: {
            const struct index *x = b == 10 ? d->subrs : &d->f->global;
            uint32_t length_of = 0;
            if (!n) break;
            double k = v[--d->n] + (x->count < 1240 ? 107 : x->count < 33900 ? 1131 : 32768);
            const uint8_t *s = k >= 0 ? item(d->f, x, (uint32_t)k, &length_of) : NULL;
            if (s) run(d, s, length_of);
            continue;                                           /* what it left stays */
        }
        case 11: d->depth--; return;
        case 12: {
            int c = p < end ? *p++ : 0;
            if (c == 35 && n >= 12) {                           /* flex */
                curve(d, v[0], v[1], v[2], v[3], v[4], v[5]);
                curve(d, v[6], v[7], v[8], v[9], v[10], v[11]);
            } else if (c == 34 && n >= 7) {                     /* hflex */
                curve(d, v[0], 0, v[1], v[2], v[3], 0);
                curve(d, v[4], 0, v[5], -v[2], v[6], 0);
            } else if (c == 36 && n >= 9) {                     /* hflex1 */
                curve(d, v[0], v[1], v[2], v[3], v[4], 0);
                curve(d, v[5], 0, v[6], v[7], v[8], -(v[1] + v[3] + v[7]));
            } else if (c == 37 && n >= 11) {                    /* flex1 */
                double dx = v[0] + v[2] + v[4] + v[6] + v[8], dy = v[1] + v[3] + v[5] + v[7] + v[9];
                curve(d, v[0], v[1], v[2], v[3], v[4], v[5]);
                curve(d, v[6], v[7], v[8], v[9], fabs(dx) > fabs(dy) ? v[10] : -dx, fabs(dx) > fabs(dy) ? -dy : v[10]);
            }
            break;
        }
        case 14:
            i = skip_width(d, n == 1 || n == 5);
            finish(d);
            if (n >= i + 4) {                                   /* an accented letter: two glyphs, by standard codes */
                for (int k = 0; k < 2; k++) {
                    const char *name = ct_standard_name((int)v[i + 2 + k]);
                    uint16_t glyph = name ? cff_glyph_for_name(d->f, name) : 0;
                    CGAffineTransform by = {1, 0, 0, 1, k ? v[i] : 0, k ? v[i + 1] : 0};
                    if (d->t) by = cg_concat(by, *d->t);
                    uint32_t part;
                    const uint8_t *s = glyph ? item(d->f, &d->f->glyphs, glyph, &part) : NULL;
                    struct drawing *other = s ? calloc(1, sizeof *other) : NULL;
                    if (!other) continue;
                    other->f = d->f, other->subrs = d->subrs, other->t = &by, other->path = d->path, other->depth = d->depth;
                    run(other, s, part);
                    finish(other);
                    free(other);
                }
            }
            d->done = true;
            break;
        default: break;                                         /* reserved, and arithmetic no font is known to use */
        }
        d->n = 0;
    }
    d->depth--;
}

static int font_of(const struct cff *f, uint32_t glyph) {
    if (!f->select) return 0;
    int format = (int)number(f, f->select, 1);
    if (format == 0) return (int)number(f, (uint64_t)f->select + 1 + glyph, 1);
    uint32_t lo = 0, hi = number(f, f->select + 1, 2);
    if (format != 3 || !hi) return 0;
    while (hi - lo > 1) {
        uint32_t mid = (lo + hi) / 2;
        if (number(f, (uint64_t)f->select + 3 + mid * 3, 2) <= glyph) lo = mid;
        else hi = mid;
    }
    return (int)number(f, (uint64_t)f->select + 5 + lo * 3, 1);
}
void cff_outline(const struct cff *f, uint16_t glyph, const CGAffineTransform *t, struct cg_path *path) {
    uint32_t n;
    const uint8_t *s = item(f, &f->glyphs, glyph, &n);
    int font = font_of(f, glyph);
    struct drawing *d = s ? calloc(1, sizeof *d) : NULL;
    if (!d) return;
    if (font >= f->font_count) font = 0;
    CGAffineTransform m = f->font_matrix[font];
    if (t) m = cg_concat(m, *t);
    d->f = f, d->subrs = &f->fonts[font].subrs, d->t = &m, d->path = path;
    run(d, s, n);
    finish(d);
    free(d);
}

void cff_blank(const struct cff *f, const uint8_t *used, uint8_t *copy) {
    for (uint32_t g = 1; g < f->glyphs.count && g < 65536; g++) {
        uint32_t n;
        const uint8_t *p = used[g >> 3] >> (g & 7) & 1 ? NULL : item(f, &f->glyphs, g, &n);
        if (p) memset(copy + (p - f->data), 14 /* endchar */, n);
    }
}
