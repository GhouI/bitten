/* CGContext: clipping. */

#include "context.h"

/* The new clip is m times the current one; both are zero outside their
 * boxes, so only m's box is visited and the result's box is the overlap. */
static void intersect_clip(CGContextRef c, struct cg_mask *m) {
    struct gstate *g = c->gs;
    if (g->clip) {
        const struct cg_mask *o = g->clip;
        size_t x0 = m->x0 > o->x0 ? m->x0 : o->x0, x1 = m->x1 < o->x1 ? m->x1 : o->x1;
        size_t y0 = m->y0 > o->y0 ? m->y0 : o->y0, y1 = m->y1 < o->y1 ? m->y1 : o->y1;
        for (size_t row = m->y0; row < m->y1; row++) {
            uint8_t *d = m->data + row * m->width;
            if (row < y0 || row >= y1 || x0 >= x1) {
                memset(d + m->x0, 0, m->x1 - m->x0);
                continue;
            }
            const uint8_t *e = o->data + row * o->width;
            memset(d + m->x0, 0, x0 - m->x0);
            memset(d + x1, 0, m->x1 - x1);
            for (size_t x = x0; x < x1; x++) {
                x += cg_full_run8(e + x, x1 - x); /* times one */
                if (x < x1) d[x] = (uint8_t)((d[x] * e[x] + 127) / 255);
            }
        }
        if (x0 >= x1 || y0 >= y1) x0 = x1 = y0 = y1 = 0;
        m->x0 = x0, m->x1 = x1, m->y0 = y0, m->y1 = y1;
        cg_mask_release(g->clip);
    }
    g->clip = m;
}

/* The new clip's mask is cleared only where the path can cover inside the
 * current clip: clearing the whole canvas for each clip (views clip to
 * their bounds as they draw) was a large share of drawing. */
static void clip_to_path(CGContextRef c, const struct cg_path *p, bool eo) {
    if (c->pdf) { pdf_out_clip(c, p, eo); return; }
    struct cg_mask *m = cg_mask_new_unset(c->target->width, c->target->height);
    if (!m) return;
    struct cg_polys polys = {0};
    cg_flatten(p, 0.2, &polys);
    const struct cg_mask *o = c->gs->clip;
    if (o) {
        if (o->x0 < o->x1 && o->y0 < o->y1)
            cg_mask_polys_region(m, &polys, eo, c->gs->antialias && c->gs->allows_antialias, o->x0, o->y0, o->x1, o->y1);
    } else {
        cg_mask_polys_region(m, &polys, eo, c->gs->antialias && c->gs->allows_antialias, 0, 0, m->width, m->height);
    }
    cg_polys_free(&polys);
    intersect_clip(c, m);
}

void d_CGContextClip(CGContextRef c) {
    if (!c) return;
    clip_to_path(c, c->path, false);
    cg_path_clear(c->path);
}
DX_FN(CGContextClip);
void d_CGContextEOClip(CGContextRef c) {
    if (!c) return;
    clip_to_path(c, c->path, true);
    cg_path_clear(c->path);
}
DX_FN(CGContextEOClip);
static void d_CGContextClipToRect(CGContextRef c, CGRect r) {
    if (!c) return;
    struct cg_path *p = cg_path_new();
    if (!p) return;
    cg_path_rect(p, r, &c->gs->ctm);
    clip_to_path(c, p, false);
    cg_release(p);
}
DX_FN(CGContextClipToRect);
static void d_CGContextClipToRects(CGContextRef c, const CGRect *r, size_t n) {
    if (!c || !r) return;
    struct cg_path *p = cg_path_new();
    if (!p) return;
    for (size_t i = 0; i < n; i++) cg_path_rect(p, r[i], &c->gs->ctm);
    clip_to_path(c, p, false);
    cg_release(p);
}
DX_FN(CGContextClipToRects);

/* The image's alpha (or luminance when opaque / mask coverage) over rect becomes the clip. */
void d_CGContextClipToMask(CGContextRef c, CGRect r, const struct cg_image *img) {
    if (!c || !img) return;
    if (c->pdf) { pdf_out_clip_mask(c, r, img); return; }
    size_t w = c->target->width, h = c->target->height;
    struct cg_mask *m = cg_mask_new(w, h, 0);
    if (!m) return;
    if (r.size.width == 0 || r.size.height == 0 || !isfinite(r.size.width) || !isfinite(r.size.height)) {
        intersect_clip(c, m);
        return;
    }
    CGRect dev = cg_rect_apply(r, c->gs->ctm);
    size_t rx0 = 0, rx1 = w, ry0 = 0, ry1 = h;
    if (isfinite(dev.origin.x) && isfinite(dev.size.width)) {
        long lx0 = (long)floor(dev.origin.x), lx1 = (long)ceil(dev.origin.x + dev.size.width);
        if (lx0 > (long)rx0) rx0 = lx0 > (long)w ? w : (size_t)lx0;
        if (lx1 < (long)rx1) rx1 = lx1 < 0 ? 0 : (size_t)lx1;
    }
    if (isfinite(dev.origin.y) && isfinite(dev.size.height)) {
        long ly0 = (long)h - (long)ceil(dev.origin.y + dev.size.height);
        long ly1 = (long)h - (long)floor(dev.origin.y);
        if (ly0 > (long)ry0) ry0 = ly0 > (long)h ? h : (size_t)ly0;
        if (ly1 < (long)ry1) ry1 = ly1 < 0 ? 0 : (size_t)ly1;
    }
    if (c->gs->clip) {
        if (c->gs->clip->x0 > rx0) rx0 = c->gs->clip->x0;
        if (c->gs->clip->x1 < rx1) rx1 = c->gs->clip->x1;
        if (c->gs->clip->y0 > ry0) ry0 = c->gs->clip->y0;
        if (c->gs->clip->y1 < ry1) ry1 = c->gs->clip->y1;
    }
    uint32_t ai = img->bitmap_info & 0x1fu;
    bool use_alpha = img->is_mask || ai == 1 || ai == 2 || ai == 3 || ai == 4 || ai == 7;
    CGAffineTransform inv = cg_invert(c->gs->ctm);
    for (size_t row = ry0; row < ry1; row++)
        for (size_t x = rx0; x < rx1; x++) {
            CGPoint u = cg_apply(inv, (CGPoint){x + 0.5, h - (row + 0.5)});
            CGFloat fx = (u.x - r.origin.x) / r.size.width, fy = (u.y - r.origin.y) / r.size.height;
            if (fx < 0 || fx >= 1 || fy < 0 || fy >= 1) continue;
            CGFloat s[4];
            cg_image_sample(img, fx * img->width, (1 - fy) * img->height, true, false, s);
            CGFloat v = use_alpha ? s[3] : 0.2126 * s[0] + 0.7152 * s[1] + 0.0722 * s[2];
            uint8_t b = (uint8_t)(fmin(fmax(v, 0), 1) * 255 + 0.5);
            m->data[row * w + x] = b;
            if (!b) continue;
            if (m->x0 >= m->x1) m->x0 = x, m->x1 = x + 1, m->y0 = row, m->y1 = row + 1;
            if (x < m->x0) m->x0 = x;
            if (x + 1 > m->x1) m->x1 = x + 1;
            if (row < m->y0) m->y0 = row;
            if (row + 1 > m->y1) m->y1 = row + 1;
        }
    intersect_clip(c, m);
}
DX_FN(CGContextClipToMask);

static CGRect d_CGContextGetClipBoundingBox(CGContextRef c) {
    if (!c) return (CGRect){{INFINITY, INFINITY}, {0, 0}};
    if (c->pdf) return cg_rect_apply(c->gs->pdf.clip, cg_invert(c->gs->ctm));
    size_t w = c->target->width, h = c->target->height;
    CGRect dev = {{0, 0}, {(CGFloat)w, (CGFloat)h}};
    if (c->gs->clip) {
        long x0 = (long)w, x1 = -1, r0 = (long)h, r1 = -1;
        for (size_t row = c->gs->clip->y0; row < c->gs->clip->y1; row++)
            for (size_t x = c->gs->clip->x0; x < c->gs->clip->x1; x++)
                if (c->gs->clip->data[row * w + x]) {
                    if ((long)x < x0) x0 = (long)x;
                    if ((long)x > x1) x1 = (long)x;
                    if ((long)row < r0) r0 = (long)row;
                    if ((long)row > r1) r1 = (long)row;
                }
        if (x1 < 0) return (CGRect){{INFINITY, INFINITY}, {0, 0}};
        dev = (CGRect){{(CGFloat)x0, (CGFloat)h - (r1 + 1)}, {(CGFloat)(x1 - x0 + 1), (CGFloat)(r1 - r0 + 1)}};
    }
    return cg_rect_apply(dev, cg_invert(c->gs->ctm));
}
DX_FN(CGContextGetClipBoundingBox);
