/* CoreGraphics: patterns. Contexts paint with them in context_draw.c. */
#include "cg.h"

/* ---- patterns -------------------------------------------------------------- */

static void pattern_destroy(void *o) {
    struct cg_pattern *p = o;
    if (p->release) p->release(p->info);
    cg_release(p->cell);
}
static const struct cf_ops pattern_ops = {pattern_destroy, NULL, NULL, NULL};

struct pattern_callbacks { unsigned version; void (*draw)(void *, void *); void (*release)(void *); };

static struct cg_pattern *d_CGPatternCreate(void *info, CGRect bounds, CGAffineTransform matrix, CGFloat xstep, CGFloat ystep,
                                            int tiling, bool coloured, const struct pattern_callbacks *callbacks) {
    if (!callbacks || !callbacks->draw || bounds.size.width <= 0 || bounds.size.height <= 0) return NULL;
    struct cg_pattern *p = cf_alloc(NULL, sizeof *p, CF_CG_PATTERN, &pattern_ops);
    if (!p) return NULL;
    p->info = info;
    p->bounds = bounds;
    p->matrix = matrix;
    p->xstep = xstep != 0 ? fabs(xstep) : bounds.size.width;
    p->ystep = ystep != 0 ? fabs(ystep) : bounds.size.height;
    p->coloured = coloured;
    p->draw = callbacks->draw;
    p->release = callbacks->release;
    return p;
}
DX_FN(CGPatternCreate);
static struct cg_pattern *d_CGPatternRetain(struct cg_pattern *p) { return cg_retain(p); }
DX_FN(CGPatternRetain);
static void d_CGPatternRelease(struct cg_pattern *p) { cg_release(p); }
DX_FN(CGPatternRelease);
CF_TYPE_ID(CGPattern, CF_CG_PATTERN);
