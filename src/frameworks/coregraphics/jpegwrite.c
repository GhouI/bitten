/* Baseline JPEG files (ITU T.81), with the example tables of its Annex K,
 * scaled by quality in the usual way. */
#include "cg.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

static const uint8_t zigzag[64] = {0,  1,  8,  16, 9,  2,  3,  10, 17, 24, 32, 25, 18, 11, 4,  5,  12, 19, 26, 33, 40, 48,
                                   41, 34, 27, 20, 13, 6,  7,  14, 21, 28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23,
                                   30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63};
static const uint8_t base_quant[2][64] = {
    {16, 11, 10, 16, 24, 40,  51,  61,  12, 12, 14, 19, 26,  58,  60,  55,  14, 13, 16, 24, 40,  57,
     69, 56, 14, 17, 22, 29,  51,  87,  80, 62, 18, 22, 37,  56,  68,  109, 103, 77, 24, 35, 55,  64,
     81, 104, 113, 92, 49, 64, 78, 87, 103, 121, 120, 101, 72, 92, 95, 98, 112, 100, 103, 99},
    {17, 18, 24, 47, 99, 99, 99, 99, 18, 21, 26, 66, 99, 99, 99, 99, 24, 26, 56, 99, 99, 99,
     99, 99, 47, 66, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99,
     99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99}};

/* How many codes there are of each length, then what they stand for: DC and
 * AC, for brightness and for colour. */
static const uint8_t dc_counts[2][16] = {{0, 1, 5, 1, 1, 1, 1, 1, 1}, {0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1}};
static const uint8_t dc_values[12] = {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11};
static const uint8_t ac_counts[2][16] = {{0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 0x7d},
                                         {0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 0x77}};
static const uint8_t ac_values[2][162] = {
    {0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07, 0x22, 0x71,
     0x14, 0x32, 0x81, 0x91, 0xa1, 0x08, 0x23, 0x42, 0xb1, 0xc1, 0x15, 0x52, 0xd1, 0xf0, 0x24, 0x33, 0x62, 0x72,
     0x82, 0x09, 0x0a, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x34, 0x35, 0x36, 0x37,
     0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59,
     0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x83,
     0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3,
     0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3,
     0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe1, 0xe2,
     0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0xfa},
    {0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21, 0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71, 0x13, 0x22,
     0x32, 0x81, 0x08, 0x14, 0x42, 0x91, 0xa1, 0xb1, 0xc1, 0x09, 0x23, 0x33, 0x52, 0xf0, 0x15, 0x62, 0x72, 0xd1,
     0x0a, 0x16, 0x24, 0x34, 0xe1, 0x25, 0xf1, 0x17, 0x18, 0x19, 0x1a, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x35, 0x36,
     0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58,
     0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a,
     0x82, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a,
     0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba,
     0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda,
     0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0xfa}};

struct codes {
    uint16_t code[256];
    uint8_t length[256];
};
struct out {
    uint8_t *bytes;
    size_t length, room;
    uint32_t bits;
    int held;
    bool failed;
};

static void byte(struct out *o, int b) {
    if (o->length == o->room) {
        size_t room = o->room ? o->room * 2 : 4096;
        uint8_t *more = o->failed ? NULL : realloc(o->bytes, room);
        if (!more) {
            o->failed = true;
            return;
        }
        o->bytes = more;
        o->room = room;
    }
    o->bytes[o->length++] = (uint8_t)b;
}
static void word(struct out *o, int w) {
    byte(o, w >> 8);
    byte(o, w & 0xff);
}
static void bits(struct out *o, uint32_t v, int n) {
    o->bits = o->bits << n | (v & ((1u << n) - 1));
    for (o->held += n; o->held >= 8; o->held -= 8) {
        int b = o->bits >> (o->held - 8) & 0xff;
        byte(o, b);
        if (b == 0xff) byte(o, 0);
    }
}
static void table(struct out *o, int id, const uint8_t counts[16], const uint8_t *values, struct codes *codes) {
    int n = 0, code = 0;
    byte(o, id);
    for (int i = 0; i < 16; i++) byte(o, counts[i]);
    for (int i = 0; i < 16; i++, code <<= 1)
        for (int k = 0; k < counts[i]; k++, n++, code++) {
            byte(o, values[n]);
            codes->code[values[n]] = (uint16_t)code;
            codes->length[values[n]] = (uint8_t)(i + 1);
        }
}

/* A number is its size's code, then that many bits of it (one less, when
 * it is negative). */
static void number(struct out *o, const struct codes *codes, int zeros, int v) {
    int size = v ? 32 - __builtin_clz((unsigned)abs(v)) : 0, symbol = zeros << 4 | size;
    bits(o, codes->code[symbol], codes->length[symbol]);
    if (size) bits(o, (uint32_t)(v < 0 ? v - 1 : v), size);
}
static void block(struct out *o, const float in[64], const uint8_t quant[64], int *previous, const struct codes *dc,
                  const struct codes *ac) {
    static float cosine[8][8];
    if (cosine[0][0] == 0)
        for (int u = 7; u >= 0; u--)
            for (int x = 7; x >= 0; x--) cosine[u][x] = (float)(cos((2 * x + 1) * u * M_PI / 16) * (u ? 0.5 : M_SQRT1_2 / 2));
    float rows[64];
    int c[64];
    for (int y = 0; y < 8; y++)
        for (int u = 0; u < 8; u++) {
            float s = 0;
            for (int x = 0; x < 8; x++) s += in[y * 8 + x] * cosine[u][x];
            rows[y * 8 + u] = s;
        }
    for (int v = 0; v < 8; v++)
        for (int u = 0; u < 8; u++) {
            float s = 0;
            for (int y = 0; y < 8; y++) s += rows[y * 8 + u] * cosine[v][y];
            c[v * 8 + u] = (int)lrintf(s / quant[v * 8 + u]);
        }
    number(o, dc, 0, c[0] - *previous);
    *previous = c[0];
    int last = 63, zeros = 0;
    while (last > 0 && !c[zigzag[last]]) last--;
    for (int i = 1; i <= last; i++) {
        int v = c[zigzag[i]];
        if (!v) {
            zeros++;
            continue;
        }
        for (; zeros > 15; zeros -= 16) bits(o, ac->code[0xf0], ac->length[0xf0]);
        number(o, ac, zeros, v);
        zeros = 0;
    }
    if (last < 63) bits(o, ac->code[0], ac->length[0]);
}

/* rgba is premultiplied; what shows through it is the background. quality
 * is 0 to 1. Colour is kept at half size below 0.9. */
uint8_t *cg_jpeg_encode(const uint8_t *rgba, size_t w, size_t h, double quality, const double background[3], const double dpi[2],
                        size_t *length) {
    if (!rgba || !w || !h || w > 65535 || h > 65535) return NULL;
    struct out o = {0};
    int q = (int)lround(fmin(fmax(quality, 0), 1) * 100), scale = q < 1 ? 5000 : q < 50 ? 5000 / q : 200 - 2 * q;
    int step = quality < 0.9 ? 2 : 1;
    uint8_t quant[2][64];
    struct codes dc[2] = {0}, ac[2] = {0};
    word(&o, 0xffd8);
    word(&o, 0xffe0); /* JFIF 1.1 */
    word(&o, 16);
    for (int i = 0; i < 5; i++) byte(&o, "JFIF"[i]);
    word(&o, 0x0101);
    bool sized = dpi && dpi[0] >= 1 && dpi[1] >= 1 && dpi[0] < 65535 && dpi[1] < 65535;
    byte(&o, sized);
    word(&o, sized ? (int)lround(dpi[0]) : 1);
    word(&o, sized ? (int)lround(dpi[1]) : 1);
    word(&o, 0);
    word(&o, 0xffdb);
    word(&o, 2 + 2 * 65);
    for (int t = 0; t < 2; t++) {
        for (int i = 0; i < 64; i++) {
            int v = (base_quant[t][i] * scale + 50) / 100;
            quant[t][i] = (uint8_t)(v < 1 ? 1 : v > 255 ? 255 : v);
        }
        byte(&o, t);
        for (int i = 0; i < 64; i++) byte(&o, quant[t][zigzag[i]]);
    }
    word(&o, 0xffc0);
    word(&o, 17);
    byte(&o, 8);
    word(&o, (int)h);
    word(&o, (int)w);
    byte(&o, 3);
    for (int i = 0; i < 3; i++) {
        byte(&o, i + 1);
        byte(&o, i ? 0x11 : step << 4 | step);
        byte(&o, i > 0);
    }
    word(&o, 0xffc4);
    word(&o, 2 + 2 * (17 + 12) + 2 * (17 + 162));
    for (int t = 0; t < 2; t++) {
        table(&o, t, dc_counts[t], dc_values, &dc[t]);
        table(&o, 0x10 | t, ac_counts[t], ac_values[t], &ac[t]);
    }
    word(&o, 0xffda);
    word(&o, 12);
    byte(&o, 3);
    for (int i = 0; i < 3; i++) {
        byte(&o, i + 1);
        byte(&o, i ? 0x11 : 0);
    }
    byte(&o, 0);
    byte(&o, 63);
    byte(&o, 0);

    int side = 8 * step, previous[3] = {0};
    for (size_t top = 0; top < h && !o.failed; top += (size_t)side)
        for (size_t left = 0; left < w; left += (size_t)side) {
            float part[3][16][16], one[64];
            for (int y = 0; y < side; y++)
                for (int x = 0; x < side; x++) {
                    size_t sx = left + (size_t)x < w ? left + (size_t)x : w - 1, sy = top + (size_t)y < h ? top + (size_t)y : h - 1;
                    const uint8_t *p = rgba + (sy * w + sx) * 4;
                    float under = (float)(255 - p[3]), r = p[0] + under * (float)background[0],
                          g = p[1] + under * (float)background[1], b = p[2] + under * (float)background[2];
                    part[0][y][x] = 0.299f * r + 0.587f * g + 0.114f * b - 128;
                    part[1][y][x] = -0.168736f * r - 0.331264f * g + 0.5f * b;
                    part[2][y][x] = 0.5f * r - 0.418688f * g - 0.081312f * b;
                }
            for (int i = 0; i < step * step; i++) {
                for (int k = 0; k < 64; k++) one[k] = part[0][i / step * 8 + k / 8][i % step * 8 + k % 8];
                block(&o, one, quant[0], &previous[0], &dc[0], &ac[0]);
            }
            for (int c = 1; c < 3; c++) {
                for (int k = 0; k < 64; k++) {
                    float s = 0;
                    for (int j = 0; j < step * step; j++) s += part[c][k / 8 * step + j / step][k % 8 * step + j % step];
                    one[k] = s / (float)(step * step);
                }
                block(&o, one, quant[1], &previous[c], &dc[1], &ac[1]);
            }
        }
    if (o.held) bits(&o, 0x7f, 8 - o.held);
    word(&o, 0xffd9);
    if (o.failed) {
        free(o.bytes);
        return NULL;
    }
    *length = o.length;
    return o.bytes;
}
