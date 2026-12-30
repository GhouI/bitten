/* GIF files: LZW-packed palette pictures, one after another on one canvas.
 * Each frame is the whole canvas as it looks once that frame is drawn, as
 * ImageIO gives them, so frames are made in order. */
#include <stdlib.h>
#include <string.h>

#include "cg.h"

static unsigned number(const uint8_t *b) { return b[0] | (unsigned)b[1] << 8; }

/* Past a run of sub-blocks (a length, that many bytes, ... and a 0). */
static size_t past_blocks(const uint8_t *b, size_t n, size_t at) {
    while (at < n && b[at]) at += b[at] + 1u;
    return at < n ? at + 1 : n;
}

struct cg_gif *cg_gif_open(const uint8_t *b, size_t n) {
    if (n < 13 || (memcmp(b, "GIF87a", 6) && memcmp(b, "GIF89a", 6))) return NULL;
    struct cg_gif *g = calloc(1, sizeof *g);
    if (!g) return NULL;
    g->width = number(b + 6);
    g->height = number(b + 8);
    g->loops = 1;
    g->global_map = b[10] & 0x80;
    size_t at = 13, room = 0;
    const size_t map = at;
    const unsigned map_size = 2u << (b[10] & 7);
    if (g->global_map) at += 3 * map_size;
    struct cg_gif_frame next = {.transparent = -1};
    while (at + 2 <= n) {
        if (b[at] == 0x21) {
            const uint8_t *e = b + at + 2;
            const size_t left = n - at - 2;
            if (b[at + 1] == 0xf9 && left >= 5 && e[0] >= 4) { /* how to show the next picture */
                next.disposal = e[1] >> 2 & 7;
                next.delay = number(e + 2);
                next.transparent = e[1] & 1 ? e[4] : -1;
            } else if (b[at + 1] == 0xff && left >= 16 && e[0] == 11 && !memcmp(e + 1, "NETSCAPE2.0", 11) && e[12] == 3 && e[13] == 1) {
                g->loops = (int)number(e + 14);
            }
            at = past_blocks(b, n, at + 2);
        } else if (b[at] == 0x2c && at + 10 <= n) {
            const uint8_t *d = b + at;
            next.left = number(d + 1);
            next.top = number(d + 3);
            next.width = number(d + 5);
            next.height = number(d + 7);
            next.interlaced = d[9] & 0x40;
            next.map = g->global_map ? map : 0;
            next.map_size = g->global_map ? map_size : 0;
            at += 10;
            if (d[9] & 0x80) {
                next.map = at;
                next.map_size = 2u << (d[9] & 7);
                at += 3 * next.map_size;
            }
            if (at >= n) break;
            next.data = at;
            at = past_blocks(b, n, at + 1);
            if (g->count == room) {
                struct cg_gif_frame *more = realloc(g->frames, (room = room ? room * 2 : 8) * sizeof *more);
                if (!more) break;
                g->frames = more;
            }
            g->frames[g->count++] = next;
            next = (struct cg_gif_frame){.transparent = -1};
        } else {
            break; /* the trailer, or not a GIF any longer */
        }
    }
    if (g->count && (!g->width || !g->height)) {
        g->width = g->frames[0].left + g->frames[0].width;
        g->height = g->frames[0].top + g->frames[0].height;
    }
    if (g->count && g->width && g->height && g->width * g->height <= (size_t)1 << 28) g->canvas = calloc(g->width * g->height, 4);
    if (!g->canvas) { cg_gif_close(g); return NULL; }
    return g;
}
/* Back to before the first frame. */
void cg_gif_rewind(struct cg_gif *g) {
    g->next = 0;
    memset(g->canvas, 0, g->width * g->height * 4);
    free(g->before);
    g->before = NULL;
}
void cg_gif_close(struct cg_gif *g) {
    if (!g) return;
    free(g->frames);
    free(g->canvas);
    free(g->before);
    free(g);
}

/* The palette entries of a frame, and how many the file has. */
static size_t unpack(const uint8_t *b, size_t n, const struct cg_gif_frame *f, uint8_t *out, size_t size) {
    size_t at = f->data, done = 0;
    const int start = b[at++];
    if (start < 1 || start > 11) return 0;
    const int clear = 1 << start, end = clear + 1;
    static _Thread_local struct { uint16_t before; uint8_t last, first; uint16_t length; } t[4096];
    for (int i = 0; i < clear; i++) t[i].last = t[i].first = (uint8_t)i, t[i].length = 1, t[i].before = 0;
    int width = start + 1, top = end + 1, old = -1, bits = 0;
    uint32_t held = 0;
    size_t block = 0;
    while (done < size) {
        while (bits < width) {
            if (!block) {
                if (at >= n || !b[at]) return done;
                block = b[at++];
            }
            if (at >= n) return done;
            held |= (uint32_t)b[at++] << bits;
            bits += 8;
            block--;
        }
        const int code = (int)(held & ((1u << width) - 1));
        held >>= width;
        bits -= width;
        if (code == clear) { width = start + 1; top = end + 1; old = -1; continue; }
        if (code == end || code > top || (code == top && old < 0)) return done;
        if (old >= 0 && top < 4096) {
            t[top].before = (uint16_t)old;
            t[top].first = t[old].first;
            t[top].last = code == top ? t[old].first : t[code].first;
            t[top].length = (uint16_t)(t[old].length + 1);
            top++;
            if (top == 1 << width && width < 12) width++;
        } else if (code >= top) {
            return done;
        }
        const size_t length = t[code].length;
        for (size_t k = length, c = (size_t)code; k-- > 0; c = t[c].before)
            if (done + k < size) out[done + k] = t[c].last;
        done += length;
        old = code;
    }
    return size;
}

/* The next frame: the canvas's pixels, or NULL. */
const uint8_t *cg_gif_next(struct cg_gif *g, const uint8_t *b, size_t n) {
    if (g->next >= g->count) return NULL;
    const size_t row = g->width * 4;
    /* What the frame before leaves behind it. */
    if (g->next) {
        const struct cg_gif_frame *f = &g->frames[g->next - 1];
        if (f->disposal == 2)
            for (size_t y = f->top; y < f->top + f->height && y < g->height; y++)
                for (size_t x = f->left; x < f->left + f->width && x < g->width; x++) memset(g->canvas + y * row + x * 4, 0, 4);
        else if (f->disposal == 3 && g->before)
            memcpy(g->canvas, g->before, g->height * row);
    }
    const struct cg_gif_frame *f = &g->frames[g->next++];
    free(g->before);
    g->before = NULL;
    if (f->disposal == 3 && (g->before = malloc(g->height * row))) memcpy(g->before, g->canvas, g->height * row);
    const size_t size = f->width * f->height;
    uint8_t *entries = size && size <= (size_t)1 << 28 ? malloc(size) : NULL;
    if (!entries) return g->canvas;
    const size_t got = unpack(b, n, f, entries, size); /* of a file cut short, the part there is */
    static const int from[] = {0, 4, 2, 1}, step[] = {8, 8, 4, 2};
    size_t line = 0;
    for (int pass = f->interlaced ? 0 : 3; pass < 4; pass++)
        for (size_t y = f->interlaced ? (size_t)from[pass] : 0; y < f->height; y += f->interlaced ? (size_t)step[pass] : 1, line++) {
            if (f->top + y >= g->height) continue;
            for (size_t x = 0; x < f->width && f->left + x < g->width; x++) {
                const unsigned e = entries[line * f->width + x];
                const size_t colour = f->map + 3 * e;
                if ((int)e == f->transparent || e >= f->map_size || colour + 3 > n || line * f->width + x >= got) continue;
                uint8_t *p = g->canvas + (f->top + y) * row + (f->left + x) * 4;
                memcpy(p, b + colour, 3);
                p[3] = 255;
            }
        }
    free(entries);
    return g->canvas;
}
