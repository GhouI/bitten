/* JPEG decoding: baseline, extended sequential and progressive Huffman DCT
 * (SOF0 to SOF2), 8-bit samples, grey, YCbCr, RGB, CMYK or YCCK with any
 * chroma subsampling, restart intervals. Arithmetic and lossless files are
 * not decoded. The coefficients of all scans are gathered first and made into
 * samples at the end. */
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "cg.h"

struct huff {
    uint8_t bits[17];          /* codes per length */
    uint8_t vals[256];
    int mincode[17], maxcode[18], valptr[17];
};

struct comp {
    int id, h, v, tq, td, ta;
    int bw, bh;                /* blocks across and down (padded to the MCU) */
    uint8_t *pixels;           /* bw*8 x bh*8 samples */
    int16_t (*coef)[64];       /* bw x bh blocks, not yet multiplied by the table */
    int dc;
};

struct jpeg {
    const uint8_t *d;
    size_t n, pos;
    uint16_t q[4][64];
    struct huff dc[4], ac[4];
    struct comp c[4];
    int nc, w, h, hmax, vmax, restart;
    int transform;             /* Adobe's: 0 as stored, 1 YCbCr, 2 YCCK; -1 when not told */
    bool progressive, ok;
    int from, to, high, low, run;   /* a progressive scan's coefficients and bits; blocks left without any */
    /* bit reader */
    uint32_t bitbuf;
    int bitcnt;
    bool marker;
};

static const uint8_t zigzag[64] = {
    0,  1,  8,  16, 9,  2,  3,  10, 17, 24, 32, 25, 18, 11, 4,  5,  12, 19, 26, 33, 40, 48,
    41, 34, 27, 20, 13, 6,  7,  14, 21, 28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23,
    30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63};

static int u16(struct jpeg *j) {
    if (j->pos + 2 > j->n) { j->ok = false; return 0; }
    int v = j->d[j->pos] << 8 | j->d[j->pos + 1];
    j->pos += 2;
    return v;
}

static void build_huff(struct huff *h) {
    int code = 0, k = 0;
    for (int l = 1; l <= 16; l++) {
        h->valptr[l] = k;
        h->mincode[l] = code;
        code += h->bits[l];
        k += h->bits[l];
        h->maxcode[l] = h->bits[l] ? code - 1 : -1;
        code <<= 1;
    }
    h->maxcode[17] = 0x7fffffff;
}

/* ---- the entropy-coded segment ---- */

static int bit(struct jpeg *j) {
    if (!j->bitcnt) {
        uint8_t b = 0;
        if (!j->marker && j->pos < j->n) {
            b = j->d[j->pos++];
            if (b == 0xff) {
                uint8_t next = j->pos < j->n ? j->d[j->pos] : 0;
                if (next == 0) j->pos++;
                else { j->marker = true; j->pos--; b = 0; }
            }
        }
        j->bitbuf = b;
        j->bitcnt = 8;
    }
    j->bitcnt--;
    return (j->bitbuf >> j->bitcnt) & 1;
}

static int bits(struct jpeg *j, int n) {
    int v = 0;
    while (n--) v = v << 1 | bit(j);
    return v;
}

static int decode(struct jpeg *j, const struct huff *h) {
    int code = 0;
    for (int l = 1; l <= 16; l++) {
        code = code << 1 | bit(j);
        if (h->maxcode[l] >= 0 && code <= h->maxcode[l]) return h->vals[h->valptr[l] + code - h->mincode[l]];
    }
    j->ok = false;
    return 0;
}

static int extend(int v, int t) {
    if (t <= 0 || t > 15) return v;
    return v < (1 << (t - 1)) ? v - (1 << t) + 1 : v;
}

static double idct_c[8][8];
static pthread_once_t idct_once = PTHREAD_ONCE_INIT;
static void idct_init(void) {
    for (int x = 0; x < 8; x++)
        for (int u = 0; u < 8; u++) idct_c[x][u] = (u ? 1.0 : M_SQRT1_2) * cos((2 * x + 1) * u * M_PI / 16);
}

/* The inverse DCT of one block into 8x8 samples (separable, in doubles). */
static void idct(const int *in, uint8_t *out, int stride) {
    pthread_once(&idct_once, idct_init);
    double tmp[64];
    for (int y = 0; y < 8; y++)
        for (int u = 0; u < 8; u++) {
            double s = 0;
            for (int v = 0; v < 8; v++) s += idct_c[y][v] * in[v * 8 + u];
            tmp[y * 8 + u] = s / 2;
        }
    for (int y = 0; y < 8; y++)
        for (int x = 0; x < 8; x++) {
            double s = 0;
            for (int u = 0; u < 8; u++) s += idct_c[x][u] * tmp[y * 8 + u];
            int v = (int)lround(s / 2 + 128);
            out[y * stride + x] = (uint8_t)(v < 0 ? 0 : v > 255 ? 255 : v);
        }
}

static void sequential(struct jpeg *j, struct comp *c, int16_t *coef) {
    int t = decode(j, &j->dc[c->td]);
    if (t > 15) { j->ok = false; return; }
    c->dc += t ? extend(bits(j, t), t) : 0;
    coef[0] = (int16_t)c->dc;
    for (int k = 1; k < 64 && j->ok; k++) {
        int rs = decode(j, &j->ac[c->ta]), r = rs >> 4, s = rs & 15;
        if (!s && r != 15) break;                     /* end of block */
        k += r;
        if (!s || k > 63) continue;
        coef[zigzag[k]] = (int16_t)extend(bits(j, s), s);
    }
}

/* Coefficients whose first bits an earlier scan gave get one more. */
static void refine(struct jpeg *j, struct comp *c, int16_t *coef) {
    int16_t one = (int16_t)(1 << j->low);
    int k = j->from;
    while (!j->run && k <= j->to && j->ok) {
        int rs = decode(j, &j->ac[c->ta]), r = rs >> 4, s = rs & 15, fresh = 0;
        if (s) fresh = bit(j) ? one : -one;
        else if (r < 15) { j->run = (1 << r) + (r ? bits(j, r) : 0); break; }
        for (; k <= j->to; k++) {                     /* pass r empty places, refining the others */
            int16_t *at = &coef[zigzag[k]];
            if (*at) { if (bit(j) && !(*at & one)) *at = (int16_t)(*at + (*at > 0 ? one : -one)); }
            else if (r-- == 0) break;
        }
        if (fresh && k <= j->to) coef[zigzag[k]] = (int16_t)fresh;
        k++;
    }
    if (!j->run) return;
    for (; k <= j->to; k++) {
        int16_t *at = &coef[zigzag[k]];
        if (*at && bit(j) && !(*at & one)) *at = (int16_t)(*at + (*at > 0 ? one : -one));
    }
    j->run--;
}
static void progressive(struct jpeg *j, struct comp *c, int16_t *coef) {
    if (!j->from) {
        if (j->high) { if (bit(j)) coef[0] = (int16_t)(coef[0] | 1 << j->low); return; }
        int t = decode(j, &j->dc[c->td]);
        if (t > 15) { j->ok = false; return; }
        c->dc += t ? extend(bits(j, t), t) : 0;
        coef[0] = (int16_t)(c->dc * (1 << j->low));
        return;
    }
    if (j->high) { refine(j, c, coef); return; }
    if (j->run) { j->run--; return; }
    for (int k = j->from; k <= j->to && j->ok; k++) {
        int rs = decode(j, &j->ac[c->ta]), r = rs >> 4, s = rs & 15;
        if (!s && r < 15) { j->run = (1 << r) - 1 + (r ? bits(j, r) : 0); break; }
        k += r;
        if (s && k <= 63) coef[zigzag[k]] = (int16_t)(extend(bits(j, s), s) * (1 << j->low));
    }
}

static void block(struct jpeg *j, struct comp *c, int bx, int by) {
    int16_t *coef = c->coef[(size_t)by * (size_t)c->bw + (size_t)bx];
    if (j->progressive) progressive(j, c, coef);
    else sequential(j, c, coef);
}
static bool make_samples(struct jpeg *j) {
    for (int i = 0; i < j->nc; i++) {
        struct comp *c = &j->c[i];
        c->pixels = malloc((size_t)c->bw * 8 * (size_t)c->bh * 8);
        if (!c->pixels) return false;
        for (int by = 0; by < c->bh; by++)
            for (int bx = 0; bx < c->bw; bx++) {
                const int16_t *coef = c->coef[(size_t)by * (size_t)c->bw + (size_t)bx];
                int full[64];
                for (int k = 0; k < 64; k++) full[zigzag[k]] = coef[zigzag[k]] * j->q[c->tq][k];
                idct(full, c->pixels + (size_t)by * 8 * (size_t)(c->bw * 8) + (size_t)bx * 8, c->bw * 8);
            }
    }
    return true;
}

static void reset(struct jpeg *j) {
    j->bitcnt = 0;
    j->marker = false;
    j->run = 0;
    for (int i = 0; i < j->nc; i++) j->c[i].dc = 0;
    /* skip to just past the RSTn marker */
    while (j->pos + 1 < j->n && !(j->d[j->pos] == 0xff && j->d[j->pos + 1] >= 0xd0 && j->d[j->pos + 1] <= 0xd7)) j->pos++;
    if (j->pos + 1 < j->n) j->pos += 2;
}

static bool scan(struct jpeg *j) {
    size_t start = j->pos;
    int len = u16(j);
    if (len < 6 || start + (size_t)len > j->n) return false;
    size_t hdr_end = start + (size_t)len;
    int ns = j->d[j->pos++];
    if (ns < 1 || ns > 4 || ns > j->nc || j->pos + (size_t)ns * 2 + 3 > hdr_end) return false;
    struct comp *order[4];
    for (int i = 0; i < ns; i++) {
        int id = j->d[j->pos++], tables = j->d[j->pos++];
        order[i] = NULL;
        for (int k = 0; k < j->nc; k++)
            if (j->c[k].id == id) order[i] = &j->c[k];
        if (!order[i]) return false;
        int td = tables >> 4, ta = tables & 15;
        if (td >= 4 || ta >= 4) return false;
        order[i]->td = td;
        order[i]->ta = ta;
    }
    j->from = j->d[j->pos], j->to = j->d[j->pos + 1], j->high = j->d[j->pos + 2] >> 4, j->low = j->d[j->pos + 2] & 15;
    if (j->progressive && (j->to > 63 || j->from > j->to || j->low > 13 || (j->from && ns > 1) || (!j->from && j->to))) return false;
    j->pos = hdr_end;
    j->run = 0;
    for (int i = 0; i < j->nc; i++) j->c[i].dc = 0;
    int mcux = (j->w + 8 * j->hmax - 1) / (8 * j->hmax), mcuy = (j->h + 8 * j->vmax - 1) / (8 * j->vmax);
    j->bitcnt = 0;
    j->marker = false;
    int count = 0;
    if (ns == 1) {
        /* A single component scan covers just its own blocks. */
        struct comp *c = order[0];
        int bw = (j->w * c->h / j->hmax + 7) / 8, bh = (j->h * c->v / j->vmax + 7) / 8;
        for (int by = 0; by < bh && j->ok; by++)
            for (int bx = 0; bx < bw && j->ok; bx++) {
                if (j->restart && count && count % j->restart == 0) reset(j);
                block(j, c, bx, by);
                count++;
            }
    } else {
        for (int my = 0; my < mcuy && j->ok; my++)
            for (int mx = 0; mx < mcux && j->ok; mx++) {
                if (j->restart && count && count % j->restart == 0) reset(j);
                for (int i = 0; i < ns; i++) {
                    struct comp *c = order[i];
                    for (int v = 0; v < c->v; v++)
                        for (int h = 0; h < c->h; h++) block(j, c, mx * c->h + h, my * c->v + v);
                }
                count++;
            }
    }
    /* Move to the next marker. */
    while (j->pos + 1 < j->n && !(j->d[j->pos] == 0xff && j->d[j->pos + 1] != 0 &&
                                   !(j->d[j->pos + 1] >= 0xd0 && j->d[j->pos + 1] <= 0xd7)))
        j->pos++;
    return j->ok;
}

static uint8_t clamp8(double v) { return (uint8_t)(v < 0 ? 0 : v > 255 ? 255 : lround(v)); }

/* The samples of each pixel, YCbCr brought to RGB and YCCK to CMYK, else as
 * the file has them; *adobe tells of Adobe's marker, whose CMYK is inverted. */
static uint8_t *read_samples(const uint8_t *data, size_t n, size_t *out_w, size_t *out_h, int *parts, bool *adobe) {
    if (!data || n < 4 || data[0] != 0xff || data[1] != 0xd8) return NULL;
    struct jpeg *j = calloc(1, sizeof *j);
    if (!j) return NULL;
    j->d = data;
    j->n = n;
    j->pos = 2;
    j->ok = true;
    j->transform = -1;
    *adobe = false;
    bool frame = false, scanned = false;
    while (j->ok && j->pos + 4 <= n) {
        if (data[j->pos] != 0xff) { j->pos++; continue; }
        int m = data[j->pos + 1];
        j->pos += 2;
        if (m == 0xd8 || m == 0x01 || (m >= 0xd0 && m <= 0xd7) || m == 0xff) { if (m == 0xff) j->pos--; continue; }
        if (m == 0xd9) break;                          /* EOI */
        size_t start = j->pos;
        int len = u16(j);
        if (len < 2 || start + (size_t)len > n) break;
        if (m >= 0xc0 && m <= 0xc2 && !frame) {        /* SOF0 to SOF2 */
            j->progressive = m == 0xc2;
            if (len < 8 || data[j->pos] != 8) { j->ok = false; break; }
            j->h = data[j->pos + 1] << 8 | data[j->pos + 2];
            j->w = data[j->pos + 3] << 8 | data[j->pos + 4];
            j->nc = data[j->pos + 5];
            if ((j->nc != 1 && j->nc != 3 && j->nc != 4) || len < 8 + j->nc * 3) { j->ok = false; break; }
            j->hmax = j->vmax = 0;
            for (int i = 0; i < j->nc; i++) {
                const uint8_t *p = data + j->pos + 6 + i * 3;
                j->c[i].id = p[0];
                j->c[i].h = p[1] >> 4 ? p[1] >> 4 : 1;
                j->c[i].v = p[1] & 15 ? p[1] & 15 : 1;
                j->c[i].tq = p[2] & 3;
                if (j->c[i].h > j->hmax) j->hmax = j->c[i].h;
                if (j->c[i].v > j->vmax) j->vmax = j->c[i].v;
            }
            if (!j->w || !j->h || (uint64_t)j->w * (uint64_t)j->h > 1u << 28) { j->ok = false; break; }
            int mcux = (j->w + 8 * j->hmax - 1) / (8 * j->hmax), mcuy = (j->h + 8 * j->vmax - 1) / (8 * j->vmax);
            for (int i = 0; i < j->nc; i++) {
                struct comp *c = &j->c[i];
                c->bw = mcux * c->h;
                c->bh = mcuy * c->v;
                c->coef = calloc((size_t)c->bw * (size_t)c->bh, sizeof *c->coef);
                if (!c->coef) { j->ok = false; break; }
            }
            frame = true;
        } else if (m >= 0xc0 && m <= 0xcf && m != 0xc4 && m != 0xc8 && m != 0xcc) {
            j->ok = false;                             /* lossless, arithmetic, or a second frame */
            break;
        } else if (m == 0xc4) {                        /* DHT */
            size_t end = start + (size_t)len;
            while (j->pos < end) {
                if (j->pos + 17 > end) { j->ok = false; break; }
                int tc = data[j->pos] >> 4, th = data[j->pos] & 3;
                j->pos++;
                struct huff *h = tc ? &j->ac[th] : &j->dc[th];
                int total = 0;
                h->bits[0] = 0;
                for (int l = 1; l <= 16; l++) { h->bits[l] = data[j->pos++]; total += h->bits[l]; }
                if (total > 256 || j->pos + (size_t)total > end) { j->ok = false; break; }
                memcpy(h->vals, data + j->pos, (size_t)total);
                j->pos += (size_t)total;
                build_huff(h);
            }
        } else if (m == 0xdb) {                        /* DQT */
            size_t end = start + (size_t)len;
            while (j->pos < end) {
                int pq = data[j->pos] >> 4, tq = data[j->pos] & 3;
                j->pos++;
                size_t need = pq ? 128 : 64;
                if (j->pos + need > end) { j->ok = false; break; }
                for (int k = 0; k < 64; k++) {
                    j->q[tq][k] = pq ? (uint16_t)(data[j->pos] << 8 | data[j->pos + 1]) : data[j->pos];
                    j->pos += pq ? 2 : 1;
                }
            }
        } else if (m == 0xdd) {                        /* DRI */
            if (len < 4) { j->ok = false; break; }
            j->restart = data[j->pos] << 8 | data[j->pos + 1];
        } else if (m == 0xee && len >= 14 && !memcmp(data + j->pos, "Adobe", 5)) {
            j->transform = data[j->pos + 11];
            *adobe = true;
        } else if (m == 0xda) {                        /* SOS */
            if (!frame) { j->ok = false; break; }
            j->pos = start;
            scanned = scan(j) || scanned;
            continue;
        }
        j->pos = start + (size_t)len;
    }
    uint8_t *out = NULL;
    if (frame && scanned && make_samples(j)) out = malloc((size_t)j->w * (size_t)j->h * (size_t)j->nc);
    bool named_rgb = j->c[0].id == 'R' && j->c[1].id == 'G' && j->c[2].id == 'B';
    bool ycc = j->nc == 3 ? j->transform != 0 && !(j->transform < 0 && named_rgb) : j->nc == 4 && j->transform == 2;
    for (int y = 0; out && y < j->h; y++)
        for (int x = 0; x < j->w; x++) {
            uint8_t *p = out + ((size_t)y * (size_t)j->w + (size_t)x) * (size_t)j->nc;
            for (int i = 0; i < j->nc; i++) {
                const struct comp *c = &j->c[i];
                p[i] = c->pixels[(size_t)(y * c->v / j->vmax) * (size_t)(c->bw * 8) + (size_t)(x * c->h / j->hmax)];
            }
            if (!ycc) continue;
            double Y = p[0], cb = p[1] - 128, cr = p[2] - 128;
            p[0] = clamp8(Y + 1.402 * cr);
            p[1] = clamp8(Y - 0.344136 * cb - 0.714136 * cr);
            p[2] = clamp8(Y + 1.772 * cb);
            if (j->nc == 4) for (int k = 0; k < 3; k++) p[k] = 255 - p[k];
        }
    *out_w = (size_t)j->w;
    *out_h = (size_t)j->h;
    *parts = j->nc;
    for (int i = 0; i < 4; i++) free(j->c[i].pixels), free(j->c[i].coef);
    free(j);
    return out;
}
uint8_t *cg_jpeg_samples(const uint8_t *data, size_t n, size_t *w, size_t *h, int *parts) {
    bool adobe;
    return read_samples(data, n, w, h, parts, &adobe);
}
uint8_t *cg_jpeg_decode(const uint8_t *data, size_t n, size_t *w, size_t *h) {
    int parts;
    bool adobe;
    uint8_t *samples = read_samples(data, n, w, h, &parts, &adobe), *rgba = samples ? malloc(*w * *h * 4) : NULL;
    for (size_t i = 0; rgba && i < *w * *h; i++) {
        const uint8_t *s = samples + i * (size_t)parts;
        uint8_t *p = rgba + i * 4;
        for (int k = 0; k < 3; k++) {
            if (parts == 4) p[k] = (uint8_t)((adobe ? s[k] * s[3] : (255 - s[k]) * (255 - s[3])) / 255);
            else p[k] = s[parts == 1 ? 0 : k];
        }
        p[3] = 255;
    }
    free(samples);
    return rgba;
}
