/* TIFF files, of one image or several: strips and tiles, chunky or planar,
 * samples of 1 to 16 bits; grey, RGB, palette and CMYK; uncompressed, LZW,
 * deflate, PackBits and JPEG. An image decodes to premultiplied RGBA, rows
 * top to bottom. Written as they are, or packed with LZW or PackBits. */
#include <stdlib.h>
#include <string.h>

#include "cg.h"
#include "../zlib/zlib_internal.h"

struct tiff {
    const uint8_t *d;
    size_t n;
    bool big;
};
static uint32_t get(const struct tiff *t, size_t at, int bytes) {
    uint32_t v = 0;
    if (at > t->n || t->n - at < (size_t)bytes) return 0;
    for (int i = 0; i < bytes; i++) v |= (uint32_t)t->d[at + (size_t)i] << 8 * (t->big ? bytes - 1 - i : i);
    return v;
}

/* Where the directory of image i is, or 0. */
static size_t directory(const struct tiff *t, size_t i) {
    size_t at = get(t, 4, 4);
    for (size_t k = 0; at && at + 2 <= t->n; k++) {
        if (k == i) return at;
        if (k == 4096) break; /* directories in a ring */
        at = get(t, at + 2 + 12 * (size_t)get(t, at, 2), 4);
    }
    return 0;
}
static bool open_tiff(struct tiff *t, const uint8_t *data, size_t n) {
    *t = (struct tiff){data, n, n > 1 && data[0] == 'M'};
    return n >= 8 && (!memcmp(data, "II*\0", 4) || !memcmp(data, "MM\0*", 4));
}
size_t cg_tiff_count(const uint8_t *data, size_t n) {
    struct tiff t;
    size_t count = 0;
    if (open_tiff(&t, data, n))
        while (count < 4096 && directory(&t, count)) count++;
    return count;
}

/* A field of a directory: `count` values at `at`. */
struct field {
    size_t at;
    uint32_t count;
    int type;
};
static struct field field(const struct tiff *t, size_t dir, uint32_t tag) {
    static const int sizes[] = {0, 1, 1, 2, 4, 8, 1, 1};
    uint32_t entries = get(t, dir, 2);
    for (uint32_t i = 0; i < entries; i++) {
        size_t e = dir + 2 + 12 * (size_t)i;
        if (get(t, e, 2) != tag) continue;
        struct field f = {e + 8, get(t, e + 4, 4), (int)get(t, e + 2, 2)};
        if (f.type < 1 || f.type > 7) break;
        uint64_t size = (uint64_t)f.count * (uint64_t)sizes[f.type];
        if (size > 4) f.at = get(t, e + 8, 4);
        if (!f.count || f.at > t->n || size > t->n - f.at) break;
        return f;
    }
    return (struct field){0};
}
static uint32_t value(const struct tiff *t, const struct field *f, uint32_t i, uint32_t otherwise) {
    if (i >= f->count) return otherwise;
    return f->type == 3 ? get(t, f->at + 2 * (size_t)i, 2) : f->type == 4 ? get(t, f->at + 4 * (size_t)i, 4)
         : f->type == 1 || f->type == 7 ? get(t, f->at + i, 1) : otherwise;
}
static uint32_t number(const struct tiff *t, size_t dir, uint32_t tag, uint32_t otherwise) {
    struct field f = field(t, dir, tag);
    return value(t, &f, 0, otherwise);
}

/* Pixels an inch, or 0 when the file does not say. */
double cg_tiff_dpi(const uint8_t *data, size_t n, size_t i, bool vertical) {
    struct tiff t;
    size_t dir = open_tiff(&t, data, n) ? directory(&t, i) : 0;
    if (!dir) return 0;
    struct field f = field(&t, dir, vertical ? 283 : 282);
    uint32_t unit = number(&t, dir, 296, 2);
    if (f.type != 5 || unit < 2 || !get(&t, f.at + 4, 4)) return 0;
    return get(&t, f.at, 4) / (double)get(&t, f.at + 4, 4) * (unit == 3 ? 2.54 : 1);
}

/* ---- compression: each fills `out`, whose rest stays 0 ---- */

static void lzw(const uint8_t *in, size_t n, uint8_t *out, size_t room) {
    enum { CLEAR = 256, END = 257, FIRST = 258, MOST = 4096 };
    struct { uint16_t before; uint16_t length; uint8_t first, last; } *codes = calloc(MOST, sizeof *codes);
    if (!codes) return;
    for (int i = 0; i < 256; i++) codes[i].length = 1, codes[i].first = codes[i].last = (uint8_t)i;
    uint32_t bits = 0, next = FIRST, before = CLEAR;
    int held = 0, width = 9;
    size_t at = 0, done = 0;
    while (done < room) {
        while (held < width && at < n) bits = bits << 8 | in[at++], held += 8;
        if (held < width) break;
        uint32_t code = bits >> (held - width) & ((1u << width) - 1);
        held -= width;
        if (code == END) break;
        if (code == CLEAR) { next = FIRST, width = 9, before = CLEAR; continue; }
        if (before == CLEAR ? code >= 256 : code > next || code == CLEAR) break;
        if (before != CLEAR && next < MOST) {
            codes[next].before = (uint16_t)before;
            codes[next].length = (uint16_t)(codes[before].length + 1);
            codes[next].first = codes[before].first;
            codes[next].last = code == next ? codes[before].first : codes[code].first;
            next++;
        } else if (code >= next) break;
        size_t length = codes[code].length, k = length;
        for (uint32_t c = code; k; c = codes[c].before)
            if (done + --k < room) out[done + k] = codes[c].last;
        done += length;
        before = code;
        if (next + 1 >= 1u << width && width < 12) width++;
    }
    free(codes);
}
static void packbits(const uint8_t *in, size_t n, uint8_t *out, size_t room) {
    size_t done = 0;
    for (size_t at = 0; at < n && done < room;) {
        int8_t head = (int8_t)in[at++];
        if (head == -128) continue;
        size_t count = head < 0 ? (size_t)(1 - head) : (size_t)head + 1;
        if (head >= 0 && count > n - at) count = n - at;
        if (head < 0 && at >= n) return;
        size_t fits = count < room - done ? count : room - done;
        if (head < 0) memset(out + done, in[at], fits);
        else memcpy(out + done, in + at, fits);
        done += fits;
        at += head < 0 ? 1 : count;
    }
}
static void inflated(const uint8_t *in, size_t n, uint8_t *out, size_t room) {
    dz_stream s = {0};
    if (n > UINT32_MAX || room > UINT32_MAX || dz_inflate_init(&s, 15, DZ_VERSION, sizeof s) != Z_OK) return;
    s.next_in = in;
    s.avail_in = (unsigned)n;
    s.next_out = out;
    s.avail_out = (unsigned)room;
    dz_inflate(&s, Z_FINISH);
    dz_inflate_end(&s);
}
/* The tables a JPEG stream has before its first scan: a run of segments. */
struct run {
    const uint8_t *at;
    size_t n;
};
static struct run tables_of(const uint8_t *in, size_t n) {
    struct run r = {0};
    for (size_t at = 2; at + 4 <= n && in[at] == 0xff && in[at + 1] != 0xda && in[at + 1] != 0xd9;) {
        const size_t length = 2 + (size_t)(in[at + 2] << 8 | in[at + 3]);
        if (length > n - at) break;
        if (in[at + 1] == 0xdb || in[at + 1] == 0xc4) {
            if (!r.at) r.at = in + at;
            r.n = (size_t)(in + at + length - r.at);
        }
        at += length;
    }
    return r;
}
/* A JPEG stream, whose tables may be in others. */
static void jpeg(const uint8_t *in, size_t n, const struct run tables[2], bool rgb, uint8_t *out, size_t width, size_t height,
                 int samples) {
    static const uint8_t start[] = {0xff, 0xd8}, plain[] = {0xff, 0xee, 0, 14, 'A', 'd', 'o', 'b', 'e', 0, 100, 0, 0, 0, 0, 0};
    uint8_t *file = malloc(n + tables[0].n + tables[1].n + sizeof start + sizeof plain), *to = file;
    if (!file || n < 4) { free(file); return; }
    memcpy(to, start, sizeof start), to += sizeof start;
    if (rgb) memcpy(to, plain, sizeof plain), to += sizeof plain;
    for (int k = 0; k < 2; k++)
        if (tables[k].n) memcpy(to, tables[k].at, tables[k].n), to += tables[k].n;
    memcpy(to, in + 2, n - 2), to += n - 2;
    size_t w = 0, h = 0;
    uint8_t *rgba = cg_jpeg_decode(file, (size_t)(to - file), &w, &h);
    free(file);
    for (size_t y = 0; rgba && y < h && y < height; y++)
        for (size_t x = 0; x < w && x < width; x++)
            for (int k = 0; k < samples; k++) out[(y * width + x) * (size_t)samples + (size_t)k] = rgba[(y * w + x) * 4 + (size_t)k];
    free(rgba);
}

/* ---- decoding ---- */

struct layout {
    uint32_t width, height, across, down; /* of the image; of a strip or tile */
    uint32_t compression, colours, predictor;
    int bits, samples, together;          /* samples a pixel, and side by side */
    bool big;
};

/* Undoes the predictor: each sample is kept as its difference from the one a pixel before. */
static void undo_predictor(const struct layout *l, uint8_t *p, size_t row, size_t rows) {
    const size_t step = (size_t)l->together, count = (size_t)l->across * step;
    for (size_t y = 0; y < rows; y++, p += row)
        for (size_t i = step; i < count; i++) {
            if (l->bits == 8) p[i] = (uint8_t)(p[i] + p[i - step]);
            else if (l->bits == 16) {
                uint8_t *a = p + 2 * (i - step), *b = p + 2 * i;
                const int low = l->big;
                unsigned sum = (unsigned)(a[low] | a[!low] << 8) + (unsigned)(b[low] | b[!low] << 8);
                b[low] = (uint8_t)sum, b[!low] = (uint8_t)(sum >> 8);
            }
        }
}
/* Sample i of a row, as it is up to 8 bits and its high byte beyond. */
static unsigned sample(const struct layout *l, const uint8_t *row, size_t i) {
    if (l->bits == 8) return row[i];
    if (l->bits == 16) return row[2 * i + !l->big];
    const size_t bit = i * (size_t)l->bits;
    return row[bit / 8] >> (8 - l->bits - (int)(bit % 8)) & ((1u << l->bits) - 1);
}
static uint8_t times(unsigned a, unsigned b) { return (uint8_t)((a * b + 127) / 255); }

uint8_t *cg_tiff_decode(const uint8_t *data, size_t n, size_t i, size_t *w, size_t *h) {
    struct tiff t;
    const size_t dir = open_tiff(&t, data, n) ? directory(&t, i) : 0;
    if (!dir) return NULL;
    struct layout l = {.width = number(&t, dir, 256, 0), .height = number(&t, dir, 257, 0), .compression = number(&t, dir, 259, 1),
                       .colours = number(&t, dir, 262, 1), .predictor = number(&t, dir, 317, 1), .bits = (int)number(&t, dir, 258, 1),
                       .samples = (int)number(&t, dir, 277, 1), .big = t.big};
    const bool planar = number(&t, dir, 284, 1) == 2, tiled = field(&t, dir, 322).count != 0;
    l.across = tiled ? number(&t, dir, 322, 0) : l.width;
    l.down = tiled ? number(&t, dir, 323, 0) : number(&t, dir, 278, l.height);
    if (!tiled && l.down > l.height) l.down = l.height;
    l.together = planar ? 1 : l.samples;
    const int colours = l.colours == 2 || l.colours == 6 ? 3 : l.colours == 5 ? 4 : 1;
    if (!l.width || !l.height || l.width > 32768 || l.height > 32768 || (size_t)l.width * l.height > (size_t)1 << 28 || !l.across || !l.down || l.across > 65536 || l.down > 65536 ||
        l.samples < colours || l.samples > 16 || l.colours > 6 || l.colours == 4 || (l.colours == 6 && l.compression != 7) ||
        (l.bits != 1 && l.bits != 2 && l.bits != 4 && l.bits != 8 && l.bits != 16) || number(&t, dir, 339, 1) > 2)
        return NULL;
    struct field at = field(&t, dir, tiled ? 324 : 273), lengths = field(&t, dir, tiled ? 325 : 279), map = field(&t, dir, 320),
                 shared = field(&t, dir, 347);
    /* The file's tables, and those of the last part to have had some: a part may count on them. */
    struct run tables[2] = {tables_of(data + shared.at, shared.count)};
    /* A sample beyond the colours is alpha: 1 has the colours multiplied by it already. */
    const uint32_t extra = l.samples > colours ? number(&t, dir, 338, 0) : 0;
    const size_t row = ((size_t)l.across * (size_t)l.together * (size_t)l.bits + 7) / 8, wide = (l.width + l.across - 1) / l.across,
                 high = (l.height + l.down - 1) / l.down, block = row * l.down;
    const int planes = planar ? l.samples : 1;
    if (!at.count || block > (size_t)1 << 30 || (l.compression == 7 && (l.bits != 8 || planar || l.samples > 3))) return NULL;
    const int kept = extra ? colours + 1 : colours;
    /* `seen` has the samples of every pixel, a byte each. */
    uint8_t *parts = malloc(block), *rgba = calloc((size_t)l.width * l.height, 4), *seen = calloc((size_t)l.width * l.height, (size_t)kept);
    if (!parts || !rgba || !seen) goto fail;
    for (size_t part = 0; part < wide * high * (size_t)planes; part++) {
        const size_t plane = part / (wide * high), in_plane = part % (wide * high), left = in_plane % wide * l.across, top = in_plane / wide * l.down;
        const size_t from = value(&t, &at, (uint32_t)part, 0);
        size_t size = value(&t, &lengths, (uint32_t)part, (uint32_t)(from < n ? n - from : 0));
        if (!from || from >= n) continue;
        if (size > n - from) size = n - from;
        const uint8_t *in = data + from;
        const size_t rows = l.height - top < l.down ? l.height - top : l.down;
        memset(parts, 0, block);
        switch (l.compression) {
        case 1: memcpy(parts, in, size < block ? size : block); break;
        case 5: lzw(in, size, parts, block); break;
        case 7: {
            const struct run own = tables_of(in, size);
            if (own.n) tables[1] = own;
            jpeg(in, size, tables, l.colours == 2, parts, l.across, l.down, l.samples);
            break;
        }
        case 8: case 32946: inflated(in, size, parts, block); break;
        case 32773: packbits(in, size, parts, block); break;
        default: goto fail;
        }
        if (l.predictor == 2) undo_predictor(&l, parts, row, rows);
        for (size_t y = 0; y < rows; y++)
            for (size_t x = 0; x < l.across && left + x < l.width; x++) {
                uint8_t *to = seen + ((top + y) * l.width + left + x) * (size_t)kept;
                if (planar && (int)plane < kept) to[plane] = (uint8_t)sample(&l, parts + y * row, x);
                for (int k = 0; !planar && k < kept; k++) to[k] = (uint8_t)sample(&l, parts + y * row, x * (size_t)l.samples + (size_t)k);
            }
    }
    const unsigned most = l.bits >= 8 ? 255 : (1u << l.bits) - 1;
    for (size_t p = 0; p < (size_t)l.width * l.height; p++) {
        const uint8_t *s = seen + p * (size_t)kept;
        uint8_t *to = rgba + p * 4;
        const unsigned a = extra ? s[colours] * 255u / most : 255;
        unsigned c[3];
        for (int k = 0; k < 3; k++) {
            if (l.colours == 3) c[k] = value(&t, &map, (uint32_t)k * (1u << (l.bits < 8 ? l.bits : 8)) + s[0], 0) >> 8;
            else if (l.colours == 5) c[k] = times(255u - s[k], 255u - s[3]);
            else c[k] = s[colours == 3 ? k : 0] * 255u / most;
            if (l.colours == 0) c[k] = 255 - c[k];
            to[k] = extra == 2 ? times(c[k], a) : (uint8_t)(c[k] < a ? c[k] : a);
        }
        to[3] = (uint8_t)a;
    }
    free(parts);
    free(seen);
    *w = l.width;
    *h = l.height;
    return rgba;
fail:
    free(parts);
    free(seen);
    free(rgba);
    return NULL;
}

/* The number of the scheme an image is packed with, or 0. */
int cg_tiff_compression(const uint8_t *data, size_t n, size_t i) {
    struct tiff t;
    const size_t dir = open_tiff(&t, data, n) ? directory(&t, i) : 0;
    return dir ? (int)number(&t, dir, 259, 1) : 0;
}

/* ---- encoding ---- */

/* Codes of 9 to 12 bits, the highest bit first. */
struct packer { uint8_t *out; size_t at; uint32_t held; int bits; };
static void put_code(struct packer *p, unsigned code, int width) {
    p->held = p->held << width | code;
    for (p->bits += width; p->bits >= 8; p->bits -= 8) p->out[p->at++] = (uint8_t)(p->held >> (p->bits - 8));
}
static size_t pack_lzw(const uint8_t *in, size_t n, uint8_t *out) {
    enum { CLEAR = 256, END = 257, FIRST = 258, FULL = 4094, SLOTS = 1 << 13 };
    struct { uint32_t key; uint16_t code; } *table = calloc(SLOTS, sizeof *table); /* key: a code and the byte after it, + 1 */
    if (!table) return 0;
    struct packer p = {.out = out};
    int width = 9;
    unsigned next = FIRST, code = in[0];
    put_code(&p, CLEAR, width);
    for (size_t i = 1; i <= n; i++) {
        uint32_t key = 0, slot = 0;
        if (i < n) {
            key = (code << 8 | in[i]) + 1;
            for (slot = key * 2654435761u >> 19; table[slot].key && table[slot].key != key;) slot = (slot + 1) % SLOTS;
            if (table[slot].key) { code = table[slot].code; continue; }
        }
        put_code(&p, code, width);
        if (i < n) {
            table[slot].key = key;
            table[slot].code = (uint16_t)next;
            code = in[i];
        }
        if (++next == FULL) {
            put_code(&p, CLEAR, width);
            memset(table, 0, SLOTS * sizeof *table);
            next = FIRST;
            width = 9;
        } else if (next == 1u << width) {
            width++;
        }
    }
    put_code(&p, END, width);
    if (p.bits) put_code(&p, 0, 8 - p.bits);
    free(table);
    return p.at;
}
/* Runs of one byte, and of different ones, no longer than a row. */
static size_t pack_runs(const uint8_t *in, size_t n, size_t row, uint8_t *out) {
    size_t done = 0;
    for (size_t top = 0; top < n; top += row)
        for (size_t at = top; at < top + row;) {
            size_t same = 1, most = top + row - at < 128 ? top + row - at : 128, other = 0;
            while (same < most && in[at + same] == in[at]) same++;
            if (same > 1) {
                out[done++] = (uint8_t)(257 - same);
                out[done++] = in[at];
                at += same;
                continue;
            }
            while (other < most && (at + other + 1 >= top + row || in[at + other] != in[at + other + 1])) other++;
            out[done++] = (uint8_t)(other - 1);
            memcpy(out + done, in + at, other);
            done += other;
            at += other;
        }
    return done;
}

/* Images one after another, each its directory, its values and its pixels:
 * premultiplied RGBA. dpi: 0 where an image has no resolution. compression:
 * 5 (LZW), 32773 (PackBits), or as they are. */
uint8_t *cg_tiff_encode(struct cg_image *const *images, const double (*dpi)[2], const int *compression, size_t count, size_t *length) {
    enum { FIELDS = 14, HEAD = 2 + 12 * FIELDS + 4, VALUES = 8 + 16 };
    struct { uint8_t *bytes; size_t size; } *packed = calloc(count ? count : 1, sizeof *packed);
    uint8_t *out = NULL;
    size_t total = 8;
    for (size_t i = 0; packed && i < count; i++) {
        const size_t w = images[i]->width, h = images[i]->height;
        if (!images[i]->rgba || !w || !h || w > 0x7fffffff / 4 / h) goto done;
        packed[i].size = w * h * 4;
        if (compression[i] == 5 || compression[i] == 32773) {
            if (!(packed[i].bytes = malloc(w * h * 8 + 64))) goto done;
            packed[i].size = compression[i] == 5 ? pack_lzw(images[i]->rgba, w * h * 4, packed[i].bytes)
                                                 : pack_runs(images[i]->rgba, w * h * 4, w * 4, packed[i].bytes);
            if (!packed[i].size) goto done;
        }
        packed[i].size += packed[i].size & 1; /* the next directory starts on an even byte */
        total += HEAD + VALUES + packed[i].size;
    }
    if (!packed || !count || total > 0x7fffffff || !(out = calloc(1, total))) goto done;
#define PUT16(at, v) do { const uint16_t v16 = (uint16_t)(v); memcpy(out + (at), &v16, 2); } while (0)
#define PUT32(at, v) do { const uint32_t v32 = (uint32_t)(v); memcpy(out + (at), &v32, 4); } while (0)
    memcpy(out, "II*\0", 4);
    size_t at = 8, link = 4;
    for (size_t i = 0; i < count; i++) {
        const size_t w = images[i]->width, h = images[i]->height, values = at + HEAD, pixels = values + VALUES;
        const uint32_t x = (uint32_t)((dpi[i][0] > 0 ? dpi[i][0] : 72) * 1000 + 0.5), y = (uint32_t)((dpi[i][1] > 0 ? dpi[i][1] : 72) * 1000 + 0.5);
        const struct { uint32_t tag, type, count, value; } fields[FIELDS] = {
            {256, 4, 1, (uint32_t)w}, {257, 4, 1, (uint32_t)h}, {258, 3, 4, (uint32_t)values}, {259, 3, 1, packed[i].bytes ? (uint32_t)compression[i] : 1}, {262, 3, 1, 2},
            {273, 4, 1, (uint32_t)pixels}, {274, 3, 1, 1}, {277, 3, 1, 4}, {278, 4, 1, (uint32_t)h}, {279, 4, 1, (uint32_t)packed[i].size},
            {282, 5, 1, (uint32_t)values + 8}, {283, 5, 1, (uint32_t)values + 16}, {296, 3, 1, 2}, {338, 3, 1, 1},
        };
        PUT32(link, at);
        PUT16(at, FIELDS);
        for (size_t k = 0; k < FIELDS; k++) {
            const size_t e = at + 2 + 12 * k;
            PUT16(e, fields[k].tag);
            PUT16(e + 2, fields[k].type);
            PUT32(e + 4, fields[k].count);
            PUT32(e + 8, fields[k].value);
        }
        link = at + 2 + 12 * FIELDS;
        for (size_t k = 0; k < 4; k++) PUT16(values + 2 * k, 8);
        PUT32(values + 8, x);
        PUT32(values + 12, 1000);
        PUT32(values + 16, y);
        PUT32(values + 20, 1000);
        memcpy(out + pixels, packed[i].bytes ? packed[i].bytes : images[i]->rgba, packed[i].size);
        at = pixels + packed[i].size;
    }
#undef PUT16
#undef PUT32
    *length = total;
done:
    for (size_t i = 0; packed && i < count; i++) free(packed[i].bytes);
    free(packed);
    return out;
}
