/* Type 1 fonts (Adobe Type 1 Font Format): the clear text for the encoding
 * and the matrix, the encrypted part for the glyphs and subroutines, and
 * their charstrings. Hints are passed over; flex is drawn as its curves. */
#include <stdlib.h>
#include <string.h>

#include "ct.h"

struct string { const uint8_t *at; uint32_t n; };
struct glyph { char *name; struct string code; };
struct type1 {
    uint8_t *text, *secret;               /* the two parts, the second decrypted */
    size_t text_size, secret_size;
    struct glyph *glyphs;
    int count, subr_count, skip;          /* skip: random bytes before each charstring */
    struct string *subrs;
    char *encoding[256];
    bool standard;
    CGAffineTransform matrix;
};

static void decrypt(uint8_t *bytes, size_t n, uint16_t key) {
    for (size_t i = 0; i < n; i++) {
        uint8_t c = bytes[i];
        bytes[i] = (uint8_t)(c ^ key >> 8);
        key = (uint16_t)((c + key) * 52845 + 22719);
    }
}
static bool space(int c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == 0; }
static bool special(int c) { return space(c) || strchr("()<>[]{}/%", c); }
static int hex(int c) { return c >= '0' && c <= '9' ? c - '0' : (c | 32) >= 'a' && (c | 32) <= 'f' ? (c | 32) - 'a' + 10 : -1; }

/* Takes the segment headers of a .pfb file out. */
static uint8_t *joined(const uint8_t *in, size_t n, size_t *out) {
    uint8_t *bytes = malloc(n + 1);
    size_t at = 0, done = 0;
    if (!bytes) return NULL;
    if (n < 6 || in[0] != 0x80) return memcpy(bytes, in, n), *out = n, bytes;
    while (at + 6 <= n && in[at] == 0x80 && in[at + 1] != 3) {
        size_t length = in[at + 2] | (size_t)in[at + 3] << 8 | (size_t)in[at + 4] << 16 | (size_t)in[at + 5] << 24;
        at += 6;
        if (length > n - at) length = n - at;
        memcpy(bytes + done, in + at, length);
        done += length;
        at += length;
    }
    *out = done;
    return bytes;
}

/* The next word: a name with its slash, a bracket, or what stands between. */
static struct string token(const uint8_t **p, const uint8_t *end) {
    while (*p < end && (space(**p) || **p == '%')) {
        if (**p == '%') while (*p < end && **p != '\n' && **p != '\r') (*p)++;
        else (*p)++;
    }
    const uint8_t *from = *p;
    if (*p < end) {
        int c = *(*p)++;
        if (c == '/' || !special(c)) while (*p < end && !special(**p)) (*p)++;
    }
    return (struct string){from, (uint32_t)(*p - from)};
}
static bool is(struct string s, const char *word) { return s.n == strlen(word) && !memcmp(s.at, word, s.n); }
static long integer(struct string s) {
    char text[24] = {0};
    memcpy(text, s.at, s.n < 23 ? s.n : 23);
    char *mark = strchr(text, '#');
    return mark ? strtol(mark + 1, NULL, atoi(text) >= 2 && atoi(text) <= 36 ? atoi(text) : 10) : strtol(text, NULL, 10);
}
static const uint8_t *after(const uint8_t *from, const uint8_t *end, const char *word) {
    size_t n = strlen(word);
    const uint8_t *p = from < end ? memmem(from, (size_t)(end - from), word, n) : NULL;
    return p ? p + n : NULL;
}
static char *name_of(struct string s) { return s.n > 1 && s.at[0] == '/' ? strndup((const char *)s.at + 1, s.n - 1) : NULL; }

/* `n RD ` and then n bytes, whatever the font calls RD. */
static bool binary(const struct type1 *f, const uint8_t **p, const uint8_t *end, struct string *out) {
    long n = integer(token(p, end));
    token(p, end);
    if (n < 0 || n > end - *p - 1) return false;
    int skip = f->skip < 0 ? 0 : f->skip;
    uint8_t *code = (uint8_t *)*p + 1;
    *p = code + n;
    if (f->skip >= 0) decrypt(code, (size_t)n, 4330);
    *out = n >= skip ? (struct string){code + skip, (uint32_t)(n - skip)} : (struct string){code, 0};
    return true;
}

static void read_encoding(struct type1 *f) {
    const uint8_t *end = f->text + f->text_size, *p = after(f->text, end, "/Encoding");
    if (!p) { f->standard = true; return; }
    struct string s = token(&p, end);
    if (is(s, "StandardEncoding")) { f->standard = true; return; }
    if (is(s, "[")) {
        for (int i = 0; i < 256; i++) {
            s = token(&p, end);
            if (!s.n || is(s, "]")) return;
            f->encoding[i] = name_of(s);
        }
        return;
    }
    while (s = token(&p, end), s.n && !is(s, "def") && !is(s, "readonly")) {
        if (!is(s, "dup")) continue;
        long code = integer(token(&p, end));
        s = token(&p, end);
        if (code < 0 || code > 255 || !s.n || s.at[0] != '/') continue;
        free(f->encoding[code]);
        f->encoding[code] = name_of(s);
    }
}
static bool read_secret(struct type1 *f) {
    const uint8_t *end = f->secret + f->secret_size, *p = after(f->secret, end, "/lenIV");
    f->skip = p ? (int)integer(token(&p, end)) : 4;
    if ((p = after(f->secret, end, "/Subrs"))) {
        long n = integer(token(&p, end));
        if (n > 0 && n < 65536 && (f->subrs = calloc((size_t)n, sizeof *f->subrs))) {
            f->subr_count = (int)n;
            for (struct string s; s = token(&p, end), s.n && !is(s, "/CharStrings") && s.at[0] != '/';) {
                if (!is(s, "dup")) continue;
                long i = integer(token(&p, end));
                struct string code;
                if (!binary(f, &p, end, &code)) break;
                if (i >= 0 && i < n) f->subrs[i] = code;
            }
        }
    }
    /* The last such dictionary: a synthetic font has another before it. */
    const uint8_t *chars = NULL;
    for (p = f->secret; (p = after(p, end, "/CharStrings"));) chars = p;
    if (!(p = chars)) return false;
    long room = integer(token(&p, end));
    if (room <= 0 || room > 65535 || !(f->glyphs = calloc((size_t)room, sizeof *f->glyphs))) return false;
    for (struct string s; f->count < room && (s = token(&p, end), s.n) && !is(s, "end");) {
        if (s.at[0] != '/') continue;
        struct glyph g = {name_of(s), {0}};
        if (!g.name || !binary(f, &p, end, &g.code)) { free(g.name); break; }
        f->glyphs[f->count++] = g;
    }
    return f->count;
}

struct type1 *type1_open(const uint8_t *data, size_t size) {
    struct type1 *f = calloc(1, sizeof *f);
    if (!f) return NULL;
    f->matrix = (CGAffineTransform){0.001, 0, 0, 0.001, 0, 0};
    size_t n = 0;
    f->text = joined(data, size, &n);
    const uint8_t *end = f->text + n, *p = f->text ? after(f->text, end, "eexec") : NULL;
    if (!p) { type1_close(f); return NULL; }
    f->text_size = (size_t)(p - f->text);
    while (p < end && space(*p)) p++;
    size_t left = (size_t)(end - p);
    f->secret = malloc(left + 1);
    if (!f->secret || left < 8) { type1_close(f); return NULL; }
    bool text = true;                                           /* in hex, if its first four bytes are */
    for (int i = 0; i < 4; i++) text = text && hex(p[i]) >= 0;
    size_t done = 0;
    if (text) {
        int high = -1;
        for (; p < end; p++) {
            int v = hex(*p);
            if (v < 0) { if (space(*p)) continue; break; }
            if (high < 0) high = v;
            else f->secret[done++] = (uint8_t)(high << 4 | v), high = -1;
        }
    } else memcpy(f->secret, p, done = left);
    decrypt(f->secret, done, 55665);
    f->secret_size = done;
    read_encoding(f);
    if ((p = after(f->text, f->text + f->text_size, "/FontMatrix"))) {
        double v[6];
        int k = 0;
        for (struct string s = token(&p, end); k < 6 && s.n; ) {
            s = token(&p, end);
            char number[32] = {0};
            memcpy(number, s.at, s.n < 31 ? s.n : 31);
            v[k++] = strtod(number, NULL);
        }
        if (k == 6 && v[0] != 0) f->matrix = (CGAffineTransform){v[0], v[1], v[2], v[3], v[4], v[5]};
    }
    if (read_secret(f)) return f;
    type1_close(f);
    return NULL;
}
void type1_close(struct type1 *f) {
    if (!f) return;
    for (int i = 0; i < f->count; i++) free(f->glyphs[i].name);
    for (int i = 0; i < 256; i++) free(f->encoding[i]);
    free(f->glyphs);
    free(f->subrs);
    free(f->text);
    free(f->secret);
    free(f);
}
CGAffineTransform type1_matrix(const struct type1 *f) { return f->matrix; }
int type1_glyph_for_name(const struct type1 *f, const char *name) {
    for (int i = 0; i < f->count; i++) if (!strcmp(f->glyphs[i].name, name)) return i;
    return -1;
}
const char *type1_name_for_code(const struct type1 *f, int code) {
    return code < 0 || code > 255 ? NULL : f->standard ? ct_standard_name(code) : f->encoding[code];
}

/* ---- charstrings ---- */

struct drawing {
    const struct type1 *f;
    const CGAffineTransform *t;
    struct cg_path *path;
    double v[64], posted[64], width;
    int n, posts, depth, bends;
    CGPoint at, bend[7];
    bool open, bending, done;
};
static CGPoint place(const struct drawing *d, CGPoint p) { return d->t ? cg_apply(*d->t, p) : p; }
static void by(struct drawing *d, double x, double y) { d->at.x += x, d->at.y += y; }
static void close_path(struct drawing *d) {
    if (d->open) cg_path_close(d->path);
    d->open = false;
}
static void move(struct drawing *d, double x, double y) {
    by(d, x, y);
    if (d->bending) return;                                     /* one of a flex's points */
    close_path(d);
    cg_path_move(d->path, place(d, d->at));
    d->open = true;
}
static void line(struct drawing *d, double x, double y) {
    by(d, x, y);
    if (d->open) cg_path_line(d->path, place(d, d->at));
}
static void curve(struct drawing *d, double ax, double ay, double bx, double by_, double cx, double cy) {
    by(d, ax, ay);
    CGPoint a = place(d, d->at);
    by(d, bx, by_);
    CGPoint b = place(d, d->at);
    by(d, cx, cy);
    if (d->open) cg_path_curve(d->path, a, b, place(d, d->at));
}
static double draw_glyph(const struct type1 *f, int glyph, const CGAffineTransform *t, struct cg_path *path, int depth, CGPoint origin,
                       double *bearing);

static void other_subr(struct drawing *d, int which, int args) {
    d->posts = 0;
    if (which == 1) d->bending = true, d->bends = 0;
    else if (which == 2 && d->bending) { if (d->bends < 7) d->bend[d->bends++] = d->at; }
    else if (which == 0 && d->bending) {
        d->bending = false;
        if (d->bends == 7 && d->open)                           /* the first is only the reference point */
            for (int i = 1; i < 7; i += 3) cg_path_curve(d->path, place(d, d->bend[i]), place(d, d->bend[i + 1]), place(d, d->bend[i + 2]));
        d->posted[d->posts++] = d->at.y;
        d->posted[d->posts++] = d->at.x;
        d->n = args <= d->n ? d->n - args : 0;
        return;
    }
    for (int i = 0; i < args && d->n && d->posts < 64; i++) d->posted[d->posts++] = d->v[--d->n];
    if (which == 3 && d->posts) d->posted[d->posts - 1] = 3;     /* hint replacement: subroutine 3 does nothing */
}
static void run(struct drawing *d, struct string code, double *bearing) {
    if (++d->depth > 12) { d->depth--; return; }
    double *v = d->v;
    for (const uint8_t *p = code.at, *end = p + code.n; p < end && !d->done;) {
        int b = *p++, n = d->n;
        if (b >= 32) {
            double x = 0;
            if (b <= 246) x = b - 139;
            else if (b <= 250 && p < end) x = (b - 247) * 256 + *p++ + 108;
            else if (b <= 254 && p < end) x = -(b - 251) * 256 - *p++ - 108;
            else if (b == 255 && end - p >= 4) x = (int32_t)((uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]), p += 4;
            if (d->n < 64) v[d->n++] = x;
            continue;
        }
        if (b == 12) b = 100 + (p < end ? *p++ : 0);
        switch (b) {
        case 13: if (n >= 2) { *bearing = v[0]; d->width = v[1]; by(d, v[0], 0); } break;                 /* hsbw */
        case 107: if (n >= 4) { *bearing = v[0]; d->width = v[2]; by(d, v[0], v[1]); } break;             /* sbw */
        case 21: if (n >= 2) move(d, v[n - 2], v[n - 1]); break;
        case 22: if (n >= 1) move(d, v[n - 1], 0); break;
        case 4: if (n >= 1) move(d, 0, v[n - 1]); break;
        case 5: if (n >= 2) line(d, v[0], v[1]); break;
        case 6: if (n >= 1) line(d, v[0], 0); break;
        case 7: if (n >= 1) line(d, 0, v[0]); break;
        case 8: if (n >= 6) curve(d, v[0], v[1], v[2], v[3], v[4], v[5]); break;
        case 30: if (n >= 4) curve(d, 0, v[0], v[1], v[2], v[3], 0); break;
        case 31: if (n >= 4) curve(d, v[0], 0, v[1], v[2], 0, v[3]); break;
        case 9: close_path(d); break;
        case 14: close_path(d); d->done = true; break;
        case 11: d->depth--; return;
        case 10: {
            int i = n ? (int)v[--d->n] : -1;
            if (i >= 0 && i < d->f->subr_count && d->f->subrs[i].at) run(d, d->f->subrs[i], bearing);
            continue;
        }
        case 112: if (n >= 2) v[n - 2] = v[n - 1] ? v[n - 2] / v[n - 1] : 0, d->n--; continue;
        case 116: {
            if (n < 2) break;
            int which = (int)v[n - 1], args = (int)v[n - 2];
            d->n -= 2;
            other_subr(d, which, args < 0 ? 0 : args);
            continue;
        }
        case 117: if (d->n < 64) v[d->n] = d->posts ? d->posted[--d->posts] : 0, d->n++; continue;
        case 133: if (n >= 2) d->at = (CGPoint){v[0], v[1]}; break;                      /* setcurrentpoint */
        case 106:                                                /* seac: a letter and its accent */
            if (n >= 5) {
                double ignored, asb = v[0], x = v[1], y = v[2], left = *bearing;
                const char *base = ct_standard_name((int)v[3]), *accent = ct_standard_name((int)v[4]);
                int one = base ? type1_glyph_for_name(d->f, base) : -1, two = accent ? type1_glyph_for_name(d->f, accent) : -1;
                if (one >= 0) draw_glyph(d->f, one, d->t, d->path, d->depth, (CGPoint){0, 0}, &ignored);
                if (two >= 0) draw_glyph(d->f, two, d->t, d->path, d->depth, (CGPoint){left - asb + x, y}, &ignored);
            }
            d->done = true;
            break;
        default: break;                                         /* hints */
        }
        d->n = 0;
    }
    d->depth--;
}
static double draw_glyph(const struct type1 *f, int glyph, const CGAffineTransform *t, struct cg_path *path, int depth, CGPoint origin,
                       double *bearing) {
    struct drawing *d = depth > 12 ? NULL : calloc(1, sizeof *d);
    if (!d) return 0;
    *d = (struct drawing){.f = f, .t = t, .path = path, .depth = depth, .at = origin};
    *bearing = 0;
    run(d, f->glyphs[glyph].code, bearing);
    close_path(d);
    double width = d->width;
    free(d);
    return width;
}
void type1_outline(const struct type1 *f, int glyph, const CGAffineTransform *t, struct cg_path *path) {
    double bearing;
    if (glyph >= 0 && glyph < f->count) draw_glyph(f, glyph, t, path, 0, (CGPoint){0, 0}, &bearing);
}
double type1_advance(const struct type1 *f, int glyph) {
    struct cg_path *none = cg_path_new();
    double bearing, width = glyph >= 0 && glyph < f->count && none ? draw_glyph(f, glyph, NULL, none, 0, (CGPoint){0, 0}, &bearing) : 0;
    cg_release(none);
    return width;
}
