/* Undoing the filters of a PDF stream: Flate, LZW (both with TIFF and PNG
 * predictors), ASCII hex and base 85, run lengths and fax images. JPEG and
 * JPEG 2000 are left for the image decoders; JBIG2 is not read. */
#include <string.h>

#include "../zlib/zlib_internal.h"
#include "pdf.h"

struct out { uint8_t *bytes; size_t n, room; bool failed; };

static bool make_room(struct out *o, size_t more) {
    if (o->failed || o->room - o->n >= more) return !o->failed;
    size_t room = o->room ? o->room : 4096;
    while (room - o->n < more) room *= 2;
    uint8_t *bytes = room <= (size_t)1 << 31 ? realloc(o->bytes, room) : NULL;      /* no more than 2 GB */
    if (!bytes) return !(o->failed = true);
    o->bytes = bytes;
    o->room = room;
    return true;
}
static void put(struct out *o, int byte) {
    if (make_room(o, 1)) o->bytes[o->n++] = (uint8_t)byte;
}

/* What could be read of a damaged stream is kept, as other readers do. */
static bool inflate_with(const uint8_t *in, size_t n, int window, struct out *o) {
    dz_stream s = {0};
    if (n > UINT32_MAX || dz_inflate_init(&s, window, DZ_VERSION, sizeof s) != Z_OK) return false;
    s.next_in = in;
    s.avail_in = (unsigned)n;
    int status = Z_OK;
    while (status == Z_OK) {
        if (!make_room(o, 16384)) break;
        size_t room = o->room - o->n < UINT32_MAX ? o->room - o->n : UINT32_MAX;
        s.next_out = o->bytes + o->n;
        s.avail_out = (unsigned)room;
        status = dz_inflate(&s, Z_NO_FLUSH);
        o->n += room - s.avail_out;
        if (s.avail_out == room && status == Z_OK) break;
    }
    dz_inflate_end(&s);
    return status == Z_STREAM_END || o->n;
}
static void inflated(const uint8_t *in, size_t n, struct out *o) {
    while (n && pdf_is_space(*in)) in++, n--;                    /* some writers add a line end */
    if (!inflate_with(in, n, 15, o) && n > 2) inflate_with(in + 2, n - 2, -15, o);
}

static void lzw(const uint8_t *in, size_t n, bool early, struct out *o) {
    enum { CLEAR = 256, END = 257, FIRST = 258, MOST = 4096 };
    struct code { uint16_t before, length; uint8_t first, last; } *codes = calloc(MOST, sizeof *codes);
    if (!codes) return;
    for (int i = 0; i < 256; i++) codes[i].length = 1, codes[i].first = codes[i].last = (uint8_t)i;
    uint32_t bits = 0, next = FIRST, before = CLEAR;
    int held = 0, width = 9;
    for (size_t at = 0;;) {
        while (held < width && at < n) bits = bits << 8 | in[at++], held += 8;
        if (held < width) break;
        uint32_t code = bits >> (held - width) & ((1u << width) - 1);
        held -= width;
        if (code == END) break;
        if (code == CLEAR) { next = FIRST, width = 9, before = CLEAR; continue; }
        if (before == CLEAR ? code >= 256 : code > next) break;
        if (before != CLEAR && next < MOST) {
            codes[next] = (struct code){(uint16_t)before, (uint16_t)(codes[before].length + 1), codes[before].first,
                                        code == next ? codes[before].first : codes[code].first};
            next++;
        } else if (code >= next) break;
        size_t length = codes[code].length, k = length;
        if (!make_room(o, length)) break;
        for (uint32_t c = code; k; c = codes[c].before) o->bytes[o->n + --k] = codes[c].last;
        o->n += length;
        before = code;
        if (next + (early ? 1 : 0) >= 1u << width && width < 12) width++;
    }
    free(codes);
}

static void hex_decoded(const uint8_t *in, size_t n, struct out *o) {
    int high = -1;
    for (size_t i = 0; i < n && in[i] != '>'; i++) {
        int c = in[i] | 32, v = in[i] >= '0' && in[i] <= '9' ? in[i] - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
        if (v < 0) continue;
        if (high < 0) high = v;
        else put(o, high << 4 | v), high = -1;
    }
    if (high >= 0) put(o, high << 4);
}
static void base85(const uint8_t *in, size_t n, struct out *o) {
    uint32_t v = 0;
    int have = 0;
    for (size_t i = 0; i < n && in[i] != '~'; i++) {
        if (in[i] == 'z' && !have) { for (int k = 0; k < 4; k++) put(o, 0); continue; }
        if (in[i] < '!' || in[i] > 'u') continue;
        v = v * 85 + (in[i] - '!');
        if (++have < 5) continue;
        for (int k = 24; k >= 0; k -= 8) put(o, v >> k & 255);
        v = 0, have = 0;
    }
    if (have < 2) return;
    for (int k = have; k < 5; k++) v = v * 85 + 84;
    for (int k = 0; k < have - 1; k++) put(o, v >> (24 - 8 * k) & 255);
}
static void run_lengths(const uint8_t *in, size_t n, struct out *o) {
    for (size_t i = 0; i < n && in[i] != 128;) {
        int head = in[i++];
        if (head > 128) {
            if (i < n) for (int k = 257 - head; k; k--) put(o, in[i]);
            i++;
        } else for (int k = head + 1; k && i < n; k--) put(o, in[i++]);
    }
}

static uint8_t paeth(int a, int b, int c) {
    int p = a + b - c, pa = abs(p - a), pb = abs(p - b), pc = abs(p - c);
    return (uint8_t)(pa <= pb && pa <= pc ? a : pb <= pc ? b : c);
}
/* 2 is TIFF's, 10 and up PNG's, where every row names its own. */
static void undo_predictor(struct out *o, const struct pdf_dictionary *parms) {
    int kind = (int)pdf_get_number(parms, "Predictor", 1);
    if (kind < 2 || !o->n) return;
    double colours = pdf_get_number(parms, "Colors", 1), bits = pdf_get_number(parms, "BitsPerComponent", 8),
           columns = pdf_get_number(parms, "Columns", 1);
    if (colours < 1 || colours > 32 || bits < 1 || bits > 16 || columns < 1 || columns > 1 << 26) return;
    size_t pixel = (size_t)(colours * bits + 7) / 8, row = (size_t)((colours * bits * columns + 7) / 8);
    if (kind == 2) {
        for (size_t at = 0; at < o->n; at += row) {
            uint8_t *p = o->bytes + at;
            size_t have = o->n - at < row ? o->n - at : row, step = (size_t)colours;
            if (bits == 8) for (size_t i = step; i < have; i++) p[i] = (uint8_t)(p[i] + p[i - step]);
            else if (bits == 16)
                for (size_t i = step * 2; i + 1 < have; i += 2) {
                    int v = (p[i] << 8 | p[i + 1]) + (p[i - 2 * step] << 8 | p[i - 2 * step + 1]);
                    p[i] = (uint8_t)(v >> 8), p[i + 1] = (uint8_t)v;
                }
            else {
                int left[32] = {0}, width = (int)bits, mask = (1 << width) - 1;
                size_t samples = (size_t)(colours * columns);
                for (size_t i = 0; i < samples && i * (size_t)width / 8 < have; i++) {
                    size_t bit = i * (size_t)width;
                    int shift = 8 - width - (int)(bit & 7);
                    if (shift < 0) break;
                    int v = ((p[bit / 8] >> shift & mask) + left[i % step]) & mask;
                    left[i % step] = v;
                    p[bit / 8] = (uint8_t)((p[bit / 8] & ~(mask << shift)) | v << shift);
                }
            }
        }
        return;
    }
    size_t rows = (o->n + row) / (row + 1), done = 0;
    uint8_t *none = calloc(1, row), *up = none;
    if (!none) return;
    for (size_t y = 0; y < rows; y++) {
        const uint8_t *from = o->bytes + y * (row + 1);
        uint8_t *to = o->bytes + y * row;
        size_t have = o->n - y * (row + 1) - 1;
        if (have > row) have = row;
        int filter = *from++;
        for (size_t i = 0; i < have; i++) {
            int a = i >= pixel ? to[i - pixel] : 0, b = up[i], c = i >= pixel ? up[i - pixel] : 0, v = from[i];
            to[i] = (uint8_t)(filter == 1 ? v + a : filter == 2 ? v + b : filter == 3 ? v + (a + b) / 2 : filter == 4 ? v + paeth(a, b, c) : v);
        }
        done += have;
        up = to;
    }
    o->n = done;
    free(none);
}

static struct pdf_object either(const struct pdf_dictionary *d, const char *key, const char *brief) {
    struct pdf_object o = pdf_get(d, key);
    return o.type == PDF_NULL ? pdf_get(d, brief) : o;
}

/* A stream may name the filter it is encrypted by, instead of the file's
 * usual one. */
static struct pdf_object crypt_name(const struct pdf_stream *s) {
    struct pdf_object filters = either(s->dictionary, "Filter", "F"), parms = either(s->dictionary, "DecodeParms", "DP"), none = {PDF_NULL, {0}};
    size_t count = filters.type == PDF_NAME ? 1 : filters.type == PDF_ARRAY ? filters.array->count : 0;
    for (size_t i = 0; i < count; i++) {
        struct pdf_object f = filters.type == PDF_NAME ? filters : pdf_at(filters.array, i), p = parms.type == PDF_ARRAY ? pdf_at(parms.array, i) : parms;
        if (f.type != PDF_NAME || strcmp(f.name, "Crypt")) continue;
        const char *name = p.type == PDF_DICTIONARY ? pdf_get_name(p.dictionary, "Name") : NULL;
        return (struct pdf_object){PDF_NAME, {.name = name ? name : "Identity"}};
    }
    return none;
}
bool pdf_stream_names_crypt(const struct pdf_stream *s) { return crypt_name(s).type == PDF_NAME; }

uint8_t *pdf_stream_bytes(const struct pdf_stream *s, size_t *length, enum pdf_format *format) {
    struct pdf_object filters = either(s->dictionary, "Filter", "F"), parms = either(s->dictionary, "DecodeParms", "DP");
    size_t count = filters.type == PDF_NAME ? 1 : filters.type == PDF_ARRAY ? filters.array->count : 0;
    struct out now = {0};
    *format = PDF_RAW;
    if (!make_room(&now, s->length + 1)) return NULL;
    if (s->length) memcpy(now.bytes, s->raw, s->length);
    now.n = s->length;
    const char *type = pdf_get_name(s->dictionary, "Type");
    if (s->doc && s->doc->crypt && s->number && !(type && !strcmp(type, "XRef"))) {
        struct pdf_object by = crypt_name(s);
        now.n = pdf_decrypt(s->doc->crypt, s->number, s->generation, by.type == PDF_NAME ? by.name : "StmF", now.bytes, now.n);
    }
    for (size_t i = 0; i < count; i++) {
        struct pdf_object f = filters.type == PDF_NAME ? filters : pdf_at(filters.array, i);
        struct pdf_object p = parms.type == PDF_ARRAY ? pdf_at(parms.array, i) : i == 0 ? parms : (struct pdf_object){PDF_NULL, {0}};
        const struct pdf_dictionary *parm = p.type == PDF_DICTIONARY ? p.dictionary : NULL;
        const char *name = f.type == PDF_NAME ? f.name : "";
        struct out next = {0};
#define IS(full, brief) (!strcmp(name, full) || !strcmp(name, brief))
        if (IS("FlateDecode", "Fl")) inflated(now.bytes, now.n, &next), undo_predictor(&next, parm);
        else if (IS("LZWDecode", "LZW")) lzw(now.bytes, now.n, pdf_get_number(parm, "EarlyChange", 1) != 0, &next), undo_predictor(&next, parm);
        else if (IS("ASCIIHexDecode", "AHx")) hex_decoded(now.bytes, now.n, &next);
        else if (IS("ASCII85Decode", "A85")) base85(now.bytes, now.n, &next);
        else if (IS("RunLengthDecode", "RL")) run_lengths(now.bytes, now.n, &next);
        else if (IS("CCITTFaxDecode", "CCF")) {
            struct pdf_object height = either(s->dictionary, "Height", "H");
            double rows = 0;
            pdf_number(height, &rows);
            next.bytes = pdf_fax_decode(now.bytes, now.n, parm, rows > 0 ? (size_t)rows : 0, &next.n);
            next.failed = !next.bytes;
        } else if (IS("DCTDecode", "DCT") || IS("JPXDecode", "JPX")) {
            *format = IS("DCTDecode", "DCT") ? PDF_JPEG : PDF_JPEG2000;
            break;
        } else if (!strcmp(name, "Crypt")) continue;               /* the identity one; others were undone above */
        else next.failed = true;
#undef IS
        free(now.bytes);
        now = next;
        if (now.failed || (!now.bytes && !make_room(&now, 1))) { free(now.bytes); return NULL; }
    }
    *length = now.n;
    return now.bytes;
}
