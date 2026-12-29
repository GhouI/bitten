/* Fax images in PDF files (CCITTFaxDecode): Group 4, and Group 3 in one and
 * two dimensions, as ITU-T T.4 and T.6 code them. */
#include <string.h>

#include "pdf.h"

/* Run length codes: how many bits, their value, the run. */
struct code { uint8_t bits; uint16_t value, run; };
static const struct code white[] = {
    {8, 0x35, 0}, {6, 0x07, 1}, {4, 0x07, 2}, {4, 0x08, 3}, {4, 0x0b, 4}, {4, 0x0c, 5}, {4, 0x0e, 6}, {4, 0x0f, 7},
    {5, 0x13, 8}, {5, 0x14, 9}, {5, 0x07, 10}, {5, 0x08, 11}, {6, 0x08, 12}, {6, 0x03, 13}, {6, 0x34, 14}, {6, 0x35, 15},
    {6, 0x2a, 16}, {6, 0x2b, 17}, {7, 0x27, 18}, {7, 0x0c, 19}, {7, 0x08, 20}, {7, 0x17, 21}, {7, 0x03, 22}, {7, 0x04, 23},
    {7, 0x28, 24}, {7, 0x2b, 25}, {7, 0x13, 26}, {7, 0x24, 27}, {7, 0x18, 28}, {8, 0x02, 29}, {8, 0x03, 30}, {8, 0x1a, 31},
    {8, 0x1b, 32}, {8, 0x12, 33}, {8, 0x13, 34}, {8, 0x14, 35}, {8, 0x15, 36}, {8, 0x16, 37}, {8, 0x17, 38}, {8, 0x28, 39},
    {8, 0x29, 40}, {8, 0x2a, 41}, {8, 0x2b, 42}, {8, 0x2c, 43}, {8, 0x2d, 44}, {8, 0x04, 45}, {8, 0x05, 46}, {8, 0x0a, 47},
    {8, 0x0b, 48}, {8, 0x52, 49}, {8, 0x53, 50}, {8, 0x54, 51}, {8, 0x55, 52}, {8, 0x24, 53}, {8, 0x25, 54}, {8, 0x58, 55},
    {8, 0x59, 56}, {8, 0x5a, 57}, {8, 0x5b, 58}, {8, 0x4a, 59}, {8, 0x4b, 60}, {8, 0x32, 61}, {8, 0x33, 62}, {8, 0x34, 63},
    {5, 0x1b, 64}, {5, 0x12, 128}, {6, 0x17, 192}, {7, 0x37, 256}, {8, 0x36, 320}, {8, 0x37, 384}, {8, 0x64, 448},
    {8, 0x65, 512}, {8, 0x68, 576}, {8, 0x67, 640}, {9, 0xcc, 704}, {9, 0xcd, 768}, {9, 0xd2, 832}, {9, 0xd3, 896},
    {9, 0xd4, 960}, {9, 0xd5, 1024}, {9, 0xd6, 1088}, {9, 0xd7, 1152}, {9, 0xd8, 1216}, {9, 0xd9, 1280}, {9, 0xda, 1344},
    {9, 0xdb, 1408}, {9, 0x98, 1472}, {9, 0x99, 1536}, {9, 0x9a, 1600}, {6, 0x18, 1664}, {9, 0x9b, 1728},
};
static const struct code black[] = {
    {10, 0x37, 0}, {3, 0x02, 1}, {2, 0x03, 2}, {2, 0x02, 3}, {3, 0x03, 4}, {4, 0x03, 5}, {4, 0x02, 6}, {5, 0x03, 7},
    {6, 0x05, 8}, {6, 0x04, 9}, {7, 0x04, 10}, {7, 0x05, 11}, {7, 0x07, 12}, {8, 0x04, 13}, {8, 0x07, 14}, {9, 0x18, 15},
    {10, 0x17, 16}, {10, 0x18, 17}, {10, 0x08, 18}, {11, 0x67, 19}, {11, 0x68, 20}, {11, 0x6c, 21}, {11, 0x37, 22},
    {11, 0x28, 23}, {11, 0x17, 24}, {11, 0x18, 25}, {12, 0xca, 26}, {12, 0xcb, 27}, {12, 0xcc, 28}, {12, 0xcd, 29},
    {12, 0x68, 30}, {12, 0x69, 31}, {12, 0x6a, 32}, {12, 0x6b, 33}, {12, 0xd2, 34}, {12, 0xd3, 35}, {12, 0xd4, 36},
    {12, 0xd5, 37}, {12, 0xd6, 38}, {12, 0xd7, 39}, {12, 0x6c, 40}, {12, 0x6d, 41}, {12, 0xda, 42}, {12, 0xdb, 43},
    {12, 0x54, 44}, {12, 0x55, 45}, {12, 0x56, 46}, {12, 0x57, 47}, {12, 0x64, 48}, {12, 0x65, 49}, {12, 0x52, 50},
    {12, 0x53, 51}, {12, 0x24, 52}, {12, 0x37, 53}, {12, 0x38, 54}, {12, 0x27, 55}, {12, 0x28, 56}, {12, 0x58, 57},
    {12, 0x59, 58}, {12, 0x2b, 59}, {12, 0x2c, 60}, {12, 0x5a, 61}, {12, 0x66, 62}, {12, 0x67, 63}, {10, 0x0f, 64},
    {12, 0xc8, 128}, {12, 0xc9, 192}, {12, 0x5b, 256}, {12, 0x33, 320}, {12, 0x34, 384}, {12, 0x35, 448}, {13, 0x6c, 512},
    {13, 0x6d, 576}, {13, 0x4a, 640}, {13, 0x4b, 704}, {13, 0x4c, 768}, {13, 0x4d, 832}, {13, 0x72, 896}, {13, 0x73, 960},
    {13, 0x74, 1024}, {13, 0x75, 1088}, {13, 0x76, 1152}, {13, 0x77, 1216}, {13, 0x52, 1280}, {13, 0x53, 1344},
    {13, 0x54, 1408}, {13, 0x55, 1472}, {13, 0x5a, 1536}, {13, 0x5b, 1600}, {13, 0x64, 1664}, {13, 0x65, 1728},
};
static const struct code both[] = {
    {11, 0x08, 1792}, {11, 0x0c, 1856}, {11, 0x0d, 1920}, {12, 0x12, 1984}, {12, 0x13, 2048}, {12, 0x14, 2112},
    {12, 0x15, 2176}, {12, 0x16, 2240}, {12, 0x17, 2304}, {12, 0x1c, 2368}, {12, 0x1d, 2432}, {12, 0x1e, 2496}, {12, 0x1f, 2560},
};

struct fax { const uint8_t *in; size_t bits, at; };

static unsigned peek(const struct fax *f, int n) {
    unsigned v = 0;
    for (int i = 0; i < n; i++) {
        size_t b = f->at + (size_t)i;
        v = v << 1 | (b < f->bits ? f->in[b / 8] >> (7 - (b & 7)) & 1u : 0u);
    }
    return v;
}
static int one_code(struct fax *f, const struct code *t, size_t n) {
    unsigned next = peek(f, 13);
    for (size_t i = 0; i < n; i++)
        if (next >> (13 - t[i].bits) == t[i].value) { f->at += t[i].bits; return t[i].run; }
    return -1;
}
/* A whole run, its long parts first, or -1. */
static int run(struct fax *f, bool dark) {
    int total = 0;
    for (;;) {
        int r = dark ? one_code(f, black, sizeof black / sizeof *black) : one_code(f, white, sizeof white / sizeof *white);
        if (r < 0) r = one_code(f, both, sizeof both / sizeof *both);
        if (r < 0) return -1;
        total += r;
        if (r < 64) return total;
    }
}
static bool skip_eol(struct fax *f) {
    struct fax ahead = *f;
    while (ahead.at < ahead.bits && !peek(&ahead, 1)) ahead.at++;
    if (ahead.at - f->at < 11 || ahead.at >= ahead.bits) return false;
    f->at = ahead.at + 1;
    return true;
}

/* A line is where its colour changes, from white; ended by the width. */
static bool line_1d(struct fax *f, int *now, int width) {
    int x = 0, n = 0;
    for (bool dark = false; x < width && n <= width; dark = !dark) {
        int r = run(f, dark);
        if (r < 0) { now[n] = now[n + 1] = now[n + 2] = width; return false; }
        x = x + r > width ? width : x + r;
        now[n++] = x;
    }
    now[n] = now[n + 1] = now[n + 2] = width;
    return true;
}
static bool line_2d(struct fax *f, const int *up, int *now, int width) {
    int x = -1, n = 0;
    bool dark = false, good = true;
    while (x < width && n <= width) {
        /* b1: the first change above, right of x, to the colour not in hand */
        int b = dark ? 1 : 0;
        while (up[b] <= x && up[b] < width) b += 2;
        int b1 = up[b], b2 = b1 < width ? up[b + 1] : width, from = x < 0 ? 0 : x;
        unsigned next = peek(f, 7);
        int by = 99;
        if (next >> 6 == 1) f->at += 1, by = 0;
        else if (next >> 4 == 3) f->at += 3, by = 1;
        else if (next >> 4 == 2) f->at += 3, by = -1;
        else if (next >> 1 == 3) f->at += 6, by = 2;
        else if (next >> 1 == 2) f->at += 6, by = -2;
        else if (next == 3) f->at += 7, by = 3;
        else if (next == 2) f->at += 7, by = -3;
        else if (next >> 3 == 1) { f->at += 4; x = b2; continue; }                /* pass */
        else if (next >> 4 == 1) {                                                /* horizontal: two runs */
            f->at += 3;
            int first = run(f, dark), second = first < 0 ? -1 : run(f, !dark);
            if (second < 0) { good = false; break; }
            now[n++] = from + first < width ? from + first : width;
            x = from + first + second < width ? from + first + second : width;
            now[n++] = x;
            continue;
        } else { good = false; break; }
        x = b1 + by < from ? from : b1 + by > width ? width : b1 + by;
        now[n++] = x;
        dark = !dark;
    }
    now[n] = now[n + 1] = now[n + 2] = width;
    return good;
}

uint8_t *pdf_fax_decode(const uint8_t *in, size_t n, const struct pdf_dictionary *parms, size_t height, size_t *length) {
    double k = pdf_get_number(parms, "K", 0), columns = pdf_get_number(parms, "Columns", 1728), rows = pdf_get_number(parms, "Rows", 0);
    struct pdf_object align = pdf_get(parms, "EncodedByteAlign"), ones = pdf_get(parms, "BlackIs1");
    if (columns < 1 || columns > 65536) return NULL;
    if (rows > 0 && rows < 1 << 20) height = (size_t)rows;
    int width = (int)columns;
    size_t row = ((size_t)width + 7) / 8, room = height ? height : 1024, y = 0;
    int *up = calloc((size_t)width + 8, sizeof *up), *now = calloc((size_t)width + 8, sizeof *now);
    uint8_t *out = calloc(room, row);
    struct fax f = {in, n * 8, 0};
    for (int i = 0; up && i < 4; i++) up[i] = width;
    while (up && now && out && f.at < f.bits && (!height || y < height)) {
        if (align.type == PDF_BOOLEAN && align.boolean) f.at = (f.at + 7) & ~(size_t)7;
        bool good;
        if (k < 0) {
            if (peek(&f, 12) == 1) break;                       /* end of block */
            good = line_2d(&f, up, now, width);
        } else {
            bool marked = skip_eol(&f), flat = k == 0 || peek(&f, 1);
            if (k > 0) f.at++;
            if (marked && peek(&f, 12) == 1) break;             /* one mark after another ends the image */
            good = flat ? line_1d(&f, now, width) : line_2d(&f, up, now, width);
        }
        if (y == room) {
            uint8_t *more = realloc(out, room * 2 * row);
            if (!more) break;
            memset(more + room * row, 0, room * row);
            out = more, room *= 2;
        }
        uint8_t *to = out + y * row;
        for (int i = 0, x = 0; x < width; i++) {
            if (i & 1) for (; x < now[i]; x++) to[x / 8] |= (uint8_t)(0x80 >> (x & 7));
            x = now[i];
        }
        y++;
        int *swap = up;
        up = now, now = swap;
        if (!good) {                                            /* go on at the next line's mark, if lines have one */
            if (k < 0) break;
            while (f.at < f.bits && peek(&f, 12) != 1) f.at++;
        }
    }
    free(up);
    free(now);
    if (!out) return NULL;
    *length = (height ? height : y) * row;
    if (!(ones.type == PDF_BOOLEAN && ones.boolean)) for (size_t i = 0; i < *length; i++) out[i] = (uint8_t)~out[i];
    return out;
}
