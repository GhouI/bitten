/* Between the stages of a draw: geometry.c makes primitives in the
 * target's pixels, raster.c shades and writes them. */
#ifndef BITTEN_METAL_RASTER_H
#define BITTEN_METAL_RASTER_H
#include "render.h"

struct bn_vertex {
    float position[4], size, clip[BN_CLIPS];
    uint32_t layer, viewport, pad[3];
    uint32_t words[];                 /* the varyings; the next vertex follows */
};

/* A primitive ready to draw. Positions are in 256ths of a pixel. */
struct bn_primitive {
    const struct bn_vertex *v[3], *flat;   /* `flat` has the values that are not interpolated */
    int32_t x[3], y[3];
    float z[3], iw[3];                     /* depth, and 1 over w */
    int32_t x0, y0, x1, y1;                /* the pixels it can touch, clipped; x1 and y1 are past the end */
    float size;
    uint32_t id;
    uint8_t corners, front;                /* 3 for a triangle, 2 for a line, 1 for a point */
    uint16_t layer;
};

struct bn_raster {
    const struct bn_draw *draw;
    const struct bn_args *args;            /* the fragment shader's, with nothing null */
    uint32_t words;                        /* the vertex's varyings, in words */
    bool quads, early;
};
void bn_raster_prepare(struct bn_raster *r, const struct bn_draw *d, const struct bn_args *args);
/* Draw the part of each primitive in rows y0 up to y1. The rows start and end on even numbers. */
void bn_raster_rows(const struct bn_raster *r, const struct bn_primitive *p, uint32_t n, int32_t y0, int32_t y1);
#endif
