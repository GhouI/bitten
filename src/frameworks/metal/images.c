/* A texture's memory: how levels and slices are laid out, views of it,
 * copies in and out, and making the smaller levels. */
#include <string.h>

#include "dx.h"
#include "render.h"

static inline uint32_t mip(uint32_t size, uint32_t level) { return size >> level ? size >> level : 1; }
static bool is_cube(uint32_t type) { return type == BN_TEX_CUBE || type == BN_TEX_CUBE_ARRAY; }

static void set_format(struct bn_tex *t, const struct bn_format *f) {
    t->load = f->load;
    t->store = f->store;
    t->texel_bytes = f->bytes;
    t->integer = (f->flags & BN_INTEGER) != 0;
}

/* Lay a texture out from its type, size, levels and layers. The bytes it
 * needs, or 0 when there is no such texture. `row` is the bytes in a row of
 * the first level when the memory already exists. Every sample of a pixel
 * is the same, so there is memory for one. */
uint64_t bitten_metal_tex_layout(struct bn_tex *t, uint32_t format, uint32_t row) {
    const struct bn_format *f = bitten_metal_format(format);
    if (!f || !t->width || !t->height || !t->depth || !t->layers || !t->levels || t->levels > BN_LEVELS) return 0;
    if (is_cube(t->type)) t->layers *= 6;
    set_format(t, f);
    uint64_t at = 0;
    for (uint32_t i = 0; i < t->levels; i++) {
        t->level_offset[i] = at;
        t->row_bytes[i] = row && !i ? row : mip(t->width, i) * f->bytes;
        t->image_bytes[i] = (uint64_t)t->row_bytes[i] * mip(t->height, i);
        at += t->image_bytes[i] * mip(t->depth, i);
        at = (at + 15) & ~(uint64_t)15;
    }
    t->layer_bytes = at;
    for (int i = 0; i < 4; i++) t->swizzle[i] = (uint8_t)(i + 2);
    return at * t->layers;
}
DX_EXPORT("_bitten_metal_tex_layout", bitten_metal_tex_layout);

/* A view of some levels and slices as another format or type. */
bool bitten_metal_tex_view(struct bn_tex *t, uint32_t format, uint32_t type, uint32_t level, uint32_t levels, uint32_t slice, uint32_t slices,
                           const uint8_t swizzle[4]) {
    const struct bn_format *f = bitten_metal_format(format);
    if (!f || f->bytes != t->texel_bytes || !levels || !slices || level + levels > t->levels || slice + slices > t->layers) return false;
    if (is_cube(type) && slices % 6) return false;
    set_format(t, f);
    t->type = type;
    t->data += slice * t->layer_bytes;
    t->layers = slices;
    for (uint32_t i = 0; i < levels; i++) {
        t->level_offset[i] = t->level_offset[level + i];
        t->row_bytes[i] = t->row_bytes[level + i];
        t->image_bytes[i] = t->image_bytes[level + i];
    }
    t->width = mip(t->width, level), t->height = mip(t->height, level), t->depth = mip(t->depth, level);
    t->levels = levels;
    if (swizzle) {
        uint8_t was[4];
        memcpy(was, t->swizzle, 4);
        for (int i = 0; i < 4; i++) t->swizzle[i] = swizzle[i] < 2 ? swizzle[i] : was[swizzle[i] - 2];
        t->swizzled = 0;
        for (int i = 0; i < 4; i++) t->swizzled |= t->swizzle[i] != i + 2;
    }
    return true;
}
DX_EXPORT("_bitten_metal_tex_view", bitten_metal_tex_view);

struct bn_target bitten_metal_tex_target(const struct bn_tex *t, uint32_t format, uint32_t level, uint32_t slice, uint32_t plane) {
    if (level >= t->levels || slice >= t->layers || plane >= mip(t->depth, level)) return (struct bn_target){0};
    return (struct bn_target){
        .data = t->data + slice * t->layer_bytes + t->level_offset[level] + plane * t->image_bytes[level],
        .format = bitten_metal_format(format),
        .row_bytes = t->row_bytes[level],
        .layer_bytes = t->type == BN_TEX_3D ? t->image_bytes[level] : t->layer_bytes,
        .stencil_offset = t->texel_bytes == 8 ? 4 : 0,
    };
}
DX_EXPORT("_bitten_metal_tex_target", bitten_metal_tex_target);

/* ---- copies ---- */

struct part { uint32_t at, bytes; };
/* The bytes of a texel that MTLBlitOption picks out: 1 depth, 2 stencil. */
static struct part part_of(const struct bn_tex *t, uint32_t options) {
    if (t->texel_bytes != 8 || !(options & 3)) return (struct part){0, t->texel_bytes};
    return options & 2 ? (struct part){4, 1} : (struct part){0, 4};
}
static bool clip(const struct bn_tex *t, uint32_t level, uint32_t slice, const uint32_t at[3], uint32_t size[3]) {
    if (!t->data || level >= t->levels || slice >= t->layers) return false;
    const uint32_t all[3] = {mip(t->width, level), mip(t->height, level), mip(t->depth, level)};
    for (int i = 0; i < 3; i++) {
        if (at[i] >= all[i]) return false;
        if (size[i] > all[i] - at[i]) size[i] = all[i] - at[i];
    }
    return size[0] && size[1] && size[2];
}
static inline uint8_t *texel(const struct bn_tex *t, uint32_t level, uint32_t slice, uint32_t x, uint32_t y, uint32_t z) {
    return t->data + slice * t->layer_bytes + t->level_offset[level] + z * t->image_bytes[level] + (size_t)y * t->row_bytes[level] + (size_t)x * t->texel_bytes;
}

/* Between a region of one level and slice, and memory with `row` bytes to a row and `image` to a plane. */
void bitten_metal_tex_bytes(const struct bn_tex *t, uint32_t level, uint32_t slice, const uint32_t at[3], const uint32_t size[3], void *bytes,
                            uint64_t row, uint64_t image, uint32_t options, int out) {
    uint32_t n[3] = {size[0], size[1], size[2]};
    if (!bytes || !clip(t, level, slice, at, n)) return;
    struct part p = part_of(t, options);
    for (uint32_t z = 0; z < n[2]; z++)
        for (uint32_t y = 0; y < n[1]; y++) {
            uint8_t *there = texel(t, level, slice, at[0], at[1] + y, at[2] + z), *here = (uint8_t *)bytes + z * image + y * row;
            if (p.bytes == t->texel_bytes) {
                memcpy(out ? here : there, out ? there : here, (size_t)n[0] * p.bytes);
                continue;
            }
            for (uint32_t x = 0; x < n[0]; x++) {
                uint8_t *a = there + (size_t)x * t->texel_bytes + p.at, *b = here + (size_t)x * p.bytes;
                memcpy(out ? b : a, out ? a : b, p.bytes);
            }
        }
}
DX_EXPORT("_bitten_metal_tex_bytes", bitten_metal_tex_bytes);

void bitten_metal_tex_copy(const struct bn_tex *from, uint32_t from_level, uint32_t from_slice, const uint32_t from_at[3], const uint32_t size[3],
                           const struct bn_tex *to, uint32_t level, uint32_t slice, const uint32_t at[3]) {
    uint32_t n[3] = {size[0], size[1], size[2]};
    if (from->texel_bytes != to->texel_bytes || !clip(from, from_level, from_slice, from_at, n) || !clip(to, level, slice, at, n)) return;
    for (uint32_t z = 0; z < n[2]; z++)
        for (uint32_t y = 0; y < n[1]; y++)
            memmove(texel(to, level, slice, at[0], at[1] + y, at[2] + z),
                    texel(from, from_level, from_slice, from_at[0], from_at[1] + y, from_at[2] + z), (size_t)n[0] * to->texel_bytes);
}
DX_EXPORT("_bitten_metal_tex_copy", bitten_metal_tex_copy);

/* ---- smaller levels ---- */

struct shrink { const struct bn_tex *t; uint32_t level, slice; };
static void shrink_rows(void *context, uint32_t part) {
    const struct shrink *s = context;
    const struct bn_tex *t = s->t;
    uint32_t l = s->level, w = mip(t->width, l), h = mip(t->height, l), d = mip(t->depth, l);
    uint32_t pw = mip(t->width, l - 1) - 1, ph = mip(t->height, l - 1) - 1, pd = mip(t->depth, l - 1) - 1;
    for (uint32_t i = part * 16; i < part * 16 + 16 && i < h * d; i++) {
        uint32_t y = i % h, z = i / h;
        for (uint32_t x = 0; x < w; x++) {
            bn_f4 sum = {0, 0, 0, 0};
            for (uint32_t k = 0; k < 8; k++) {
                uint32_t sx = 2 * x + (k & 1), sy = 2 * y + (k >> 1 & 1), sz = 2 * z + (k >> 2);
                sum += t->load(texel(t, l - 1, s->slice, sx < pw ? sx : pw, sy < ph ? sy : ph, sz < pd ? sz : pd));
            }
            t->store(texel(t, l, s->slice, x, y, z), sum * (bn_f4){0.125f, 0.125f, 0.125f, 0.125f});
        }
    }
}
void bitten_metal_tex_mipmaps(const struct bn_tex *t) {
    if (!t->data || t->integer) return;
    for (uint32_t slice = 0; slice < t->layers; slice++)
        for (uint32_t l = 1; l < t->levels; l++) {
            struct shrink s = {t, l, slice};
            bn_parallel((mip(t->height, l) * mip(t->depth, l) + 15) / 16, shrink_rows, &s);
        }
}
DX_EXPORT("_bitten_metal_tex_mipmaps", bitten_metal_tex_mipmaps);
