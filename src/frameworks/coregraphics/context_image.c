/* CGContext: drawing images. */
#include <string.h>

#include "context.h"

struct image_paint {
    const struct cg_image *img;
    CGAffineTransform inv;          /* device -> user */
    CGRect rect;
    bool smooth, tile;
    CGFloat fill[4];                /* for masks */
};

static void shade_image(const struct cg_paint *paint, CGFloat x, CGFloat y, CGFloat out[4]) {
    const struct image_paint *ip = paint->info;
    CGPoint u = cg_apply(ip->inv, (CGPoint){x, y});
    CGFloat fx = (u.x - ip->rect.origin.x) / ip->rect.size.width;
    CGFloat fy = (u.y - ip->rect.origin.y) / ip->rect.size.height;
    if (!ip->tile && (fx < 0 || fx > 1 || fy < 0 || fy > 1)) { out[0] = out[1] = out[2] = out[3] = 0; return; }
    cg_image_sample(ip->img, fx * ip->img->width, (1 - fy) * ip->img->height, ip->smooth, ip->tile, out);
    if (ip->img->is_mask) {
        CGFloat a = out[3] * ip->fill[3];
        for (int k = 0; k < 3; k++) out[k] = ip->fill[k] * a;
        out[3] = a;
    }
}

/* An image drawn axis-aligned onto whole device pixels (1:1 or scaled, e.g.
 * 2x Retina): composite directly without building a path, 4x supersampling,
 * or taking the global fill cache lock. */
static bool draw_image_aligned(CGContextRef c, CGRect r, const struct cg_image *img) {
    CGAffineTransform m = c->gs->ctm;
    if (img->is_mask || !img->rgba || m.b != 0 || m.c != 0 || m.a == 0 || m.d == 0) return false;
    CGFloat dx0 = r.origin.x * m.a + m.tx, dx1 = (r.origin.x + r.size.width) * m.a + m.tx;
    CGFloat dy0 = r.origin.y * m.d + m.ty, dy1 = (r.origin.y + r.size.height) * m.d + m.ty;
    if (dx0 > dx1) { CGFloat t = dx0; dx0 = dx1; dx1 = t; }
    if (dy0 > dy1) { CGFloat t = dy0; dy0 = dy1; dy1 = t; }
    if (fabs(dx0 - round(dx0)) > 1e-6 || fabs(dx1 - round(dx1)) > 1e-6 ||
        fabs(dy0 - round(dy0)) > 1e-6 || fabs(dy1 - round(dy1)) > 1e-6)
        return false;
    struct cg_target t = cg_context_target(c);
    struct cg_surface probe = {0};
    if (!cg_composite_row8(&t, &probe, 0, 0, 0)) return false;
    long W = (long)t.surface->width, H = (long)t.surface->height;
    long left = (long)llround(dx0), right = (long)llround(dx1);
    long bottom = (long)llround(dy0), top_y = (long)llround(dy1);
    long dst_w = right - left, dst_h = top_y - bottom;
    if (dst_w <= 0 || dst_h <= 0) return true;
    long top = H - top_y;
    long x0 = left < 0 ? 0 : left, x1 = right > W ? W : right;
    long r0 = top < 0 ? 0 : top, r1 = top + dst_h > H ? H : top + dst_h;
    if (t.surface->bounded) {
        if ((long)t.surface->bx0 > x0) x0 = (long)t.surface->bx0;
        if ((long)t.surface->bx1 < x1) x1 = (long)t.surface->bx1;
        if ((long)t.surface->by0 > r0) r0 = (long)t.surface->by0;
        if ((long)t.surface->by1 < r1) r1 = (long)t.surface->by1;
    }
    if (t.clip) {
        if ((long)t.clip->x0 > x0) x0 = (long)t.clip->x0;
        if ((long)t.clip->x1 < x1) x1 = (long)t.clip->x1;
        if ((long)t.clip->y0 > r0) r0 = (long)t.clip->y0;
        if ((long)t.clip->y1 < r1) r1 = (long)t.clip->y1;
    }
    if (x0 >= x1 || r0 >= r1) return true;
    long iw = (long)img->width, ih = (long)img->height;
    if (iw <= 0 || ih <= 0) return true;
    bool flip_x = (m.a < 0) ^ (r.size.width < 0);
    bool flip_y = (m.d < 0) ^ (r.size.height < 0);
    /* Exact 1:1 unflipped-X fast path: zero-copy row composite. */
    if (!flip_x && dst_w == iw && dst_h == ih) {
        for (long row = r0; row < r1; row++) {
            long i = row - top;
            long ir = flip_y ? ih - 1 - i : i;
            struct cg_surface view = {0};
            view.data = img->rgba + (size_t)ir * (size_t)iw * 4 - left * 4;
            cg_composite_row8(&t, &view, (size_t)row, (size_t)x0, (size_t)x1);
        }
        return true;
    }
    /* Scaled axis-aligned fast path (nearest or integer bilinear). */
    bool smooth = c->gs->interpolation != 1 && img->interpolate;
    size_t span = (size_t)(x1 - x0);
    uint8_t row_stack[4096 * 4];
    uint8_t *row_buf = span <= 4096 ? row_stack : malloc(span * 4);
    if (!row_buf) return false;
    double sx_step = (double)iw / (double)dst_w;
    double sy_step = (double)ih / (double)dst_h;
    for (long row = r0; row < r1; row++) {
        double fy = ((double)(row - top) + 0.5) * sy_step;
        if (flip_y) fy = (double)ih - fy;
        if (!smooth) {
            long iy = (long)floor(fy);
            if (iy < 0) iy = 0; else if (iy >= ih) iy = ih - 1;
            const uint8_t *srow = img->rgba + (size_t)iy * (size_t)iw * 4;
            for (long x = x0; x < x1; x++) {
                double fx = ((double)(x - left) + 0.5) * sx_step;
                if (flip_x) fx = (double)iw - fx;
                long ix = (long)floor(fx);
                if (ix < 0) ix = 0; else if (ix >= iw) ix = iw - 1;
                memcpy(row_buf + (size_t)(x - x0) * 4, srow + (size_t)ix * 4, 4);
            }
        } else {
            double uy = fy - 0.5;
            long y0i = (long)floor(uy), y1i = y0i + 1;
            unsigned wy = (unsigned)((uy - (double)y0i) * 256.0 + 0.5);
            if (wy > 256) wy = 256;
            unsigned wy0 = 256 - wy;
            if (y0i < 0) y0i = 0; else if (y0i >= ih) y0i = ih - 1;
            if (y1i < 0) y1i = 0; else if (y1i >= ih) y1i = ih - 1;
            const uint8_t *sr0 = img->rgba + (size_t)y0i * (size_t)iw * 4;
            const uint8_t *sr1 = img->rgba + (size_t)y1i * (size_t)iw * 4;
            for (long x = x0; x < x1; x++) {
                double fx = ((double)(x - left) + 0.5) * sx_step;
                if (flip_x) fx = (double)iw - fx;
                double ux = fx - 0.5;
                long x0i = (long)floor(ux), x1i = x0i + 1;
                unsigned wx = (unsigned)((ux - (double)x0i) * 256.0 + 0.5);
                if (wx > 256) wx = 256;
                unsigned wx0 = 256 - wx;
                if (x0i < 0) x0i = 0; else if (x0i >= iw) x0i = iw - 1;
                if (x1i < 0) x1i = 0; else if (x1i >= iw) x1i = iw - 1;
                const uint8_t *p00 = sr0 + (size_t)x0i * 4, *p10 = sr0 + (size_t)x1i * 4;
                const uint8_t *p01 = sr1 + (size_t)x0i * 4, *p11 = sr1 + (size_t)x1i * 4;
                uint8_t *d = row_buf + (size_t)(x - x0) * 4;
                unsigned w00 = wx0 * wy0, w10 = wx * wy0, w01 = wx0 * wy, w11 = wx * wy;
                for (int k = 0; k < 4; k++)
                    d[k] = (uint8_t)((p00[k] * w00 + p10[k] * w10 + p01[k] * w01 + p11[k] * w11 + 32768u) >> 16);
            }
        }
        struct cg_surface view = {0};
        view.data = row_buf - x0 * 4;
        cg_composite_row8(&t, &view, (size_t)row, (size_t)x0, (size_t)x1);
    }
    if (row_buf != row_stack) free(row_buf);
    return true;
}

static void draw_image(CGContextRef c, CGRect r, const struct cg_image *img, bool tile) {
    if (!c || !img || r.size.width == 0 || r.size.height == 0) return;
    if (c->pdf) { pdf_out_image(c, r, img, tile); return; }
    CGRect box = cg_rect_apply(r, c->gs->ctm);
    if (cg_style_begin(c, tile ? NULL : &box)) {
        draw_image(c, r, img, tile);
        d_CGContextEndTransparencyLayer(c);
        return;
    }
    if (!tile && draw_image_aligned(c, r, img)) return;
    struct image_paint ip = {img, cg_invert(c->gs->ctm), r, c->gs->interpolation != 1 && img->interpolate, tile, {0}};
    memcpy(ip.fill, c->gs->fill, sizeof ip.fill);
    struct cg_paint paint = {{0, 0, 0, 0}, shade_image, &ip, true};
    struct cg_path *p = cg_path_new();
    if (!p) return;
    if (tile) cg_path_rect(p, (CGRect){{0, 0}, {(CGFloat)c->target->width, (CGFloat)c->target->height}}, NULL);
    else cg_path_rect(p, r, &c->gs->ctm);
    cg_context_fill(c, p, false, &paint);
    cg_release(p);
}

void d_CGContextDrawImage(CGContextRef c, CGRect r, const struct cg_image *img) { draw_image(c, r, img, false); }
DX_FN(CGContextDrawImage);
static void d_CGContextDrawTiledImage(CGContextRef c, CGRect r, const struct cg_image *img) { draw_image(c, r, img, true); }
DX_FN(CGContextDrawTiledImage);
