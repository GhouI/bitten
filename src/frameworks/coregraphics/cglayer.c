/* CGLayer: a picture drawn once and laid down many times. It is a bitmap as
 * fine as the context it was made for. */
#include "context.h"

struct cg_layer {
    struct cf_object base;
    CGSize size;                               /* in the first context's user space */
    CGContextRef context;
};
static void layer_destroy(void *o) { cg_release(((struct cg_layer *)o)->context); }
static const struct cf_ops layer_ops = {layer_destroy, NULL, NULL, NULL};

static struct cg_layer *d_CGLayerCreateWithContext(CGContextRef c, CGSize size, const void *auxiliary) {
    if (!c || !(size.width > 0 && size.height > 0)) return NULL;
    CGAffineTransform m = c->gs->ctm;
    CGFloat sx = hypot(m.a, m.b), sy = hypot(m.c, m.d);
    if (c->pdf) sx = fmax(sx, 1) * 2, sy = fmax(sy, 1) * 2;                  /* a file is looked at closely */
    CGFloat w = ceil(size.width * sx), h = ceil(size.height * sy);
    if (!(w >= 1 && h >= 1 && w * h <= 1 << 28)) return NULL;
    struct cg_layer *l = cf_alloc(NULL, sizeof *l, CF_CG_LAYER, &layer_ops);
    if (!l) return NULL;
    l->size = size;
    l->context = cg_bitmap_context(NULL, (size_t)w, (size_t)h, 8, (size_t)w * 4, cg_space_rgb(), 1 /* premultiplied last */, NULL, NULL);
    if (!l->context) { cg_release(l); return NULL; }
    l->context->gs->ctm = (CGAffineTransform){w / size.width, 0, 0, h / size.height, 0, 0};
    return l;
}
DX_FN(CGLayerCreateWithContext);
static CGContextRef d_CGLayerGetContext(const struct cg_layer *l) { return l ? l->context : NULL; }
DX_FN(CGLayerGetContext);
static CGSize d_CGLayerGetSize(const struct cg_layer *l) { return l ? l->size : (CGSize){0, 0}; }
DX_FN(CGLayerGetSize);
static struct cg_layer *d_CGLayerRetain(struct cg_layer *l) { return cg_retain(l); }
DX_FN(CGLayerRetain);
static void d_CGLayerRelease(struct cg_layer *l) { cg_release(l); }
DX_FN(CGLayerRelease);
CF_TYPE_ID(CGLayer, CF_CG_LAYER);

static void d_CGContextDrawLayerInRect(CGContextRef c, CGRect r, const struct cg_layer *l) {
    if (!c || !l) return;
    struct cg_image *image = cg_image_from_surface(&l->context->bitmap, l->context->space, l->context->bitmap_info);
    if (image) d_CGContextDrawImage(c, r, image);
    cg_release(image);
}
DX_FN(CGContextDrawLayerInRect);
static void d_CGContextDrawLayerAtPoint(CGContextRef c, CGPoint at, const struct cg_layer *l) {
    if (l) d_CGContextDrawLayerInRect(c, (CGRect){at, l->size}, l);
}
DX_FN(CGContextDrawLayerAtPoint);
