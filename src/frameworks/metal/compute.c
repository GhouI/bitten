/* Dispatches: a kernel run for each thread of a grid, group by group. */
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "render.h"

struct dispatch {
    const struct bn_dispatch *d;
    struct bn_args args;
    uint32_t groups[3], together;   /* groups handed out at a time */
    size_t scratch;                 /* bytes of threadgroup memory */
};
struct group {
    const struct dispatch *d;
    const struct bn_args *args;
    uint32_t at[3], size[3];
};

static void run_thread(void *context, uint32_t i) {
    const struct group *g = context;
    const struct bn_dispatch *d = g->d->d;
    struct bn_kernel_in in = {.index_in_group = i};
    in.in_group[0] = i % g->size[0];
    in.in_group[1] = i / g->size[0] % g->size[1];
    in.in_group[2] = i / g->size[0] / g->size[1];
    for (int k = 0; k < 3; k++) {
        in.group[k] = g->at[k];
        in.groups[k] = g->d->groups[k];
        in.group_size[k] = d->group[k];
        in.grid_size[k] = d->grid[k];
        in.in_grid[k] = g->at[k] * d->group[k] + in.in_group[k];
    }
    d->shader->call(g->args, &in, NULL);
}

static void run_groups(void *context, uint32_t part) {
    const struct dispatch *s = context;
    const struct bn_dispatch *d = s->d;
    uint64_t all = (uint64_t)s->groups[0] * s->groups[1] * s->groups[2], n = (uint64_t)part * s->together, end = n + s->together;
    if (end > all) end = all;
    struct bn_args args = s->args;
    uint8_t *scratch = s->scratch ? aligned_alloc(16, s->scratch) : NULL, *next = scratch;
    for (int i = 0; scratch && i < BN_BUFFERS; i++) {
        if (!d->threadgroup_bytes[i]) continue;
        args.threadgroup[i] = next;
        next += (d->threadgroup_bytes[i] + 15) & ~15u;
    }
    for (; n < end; n++) {
        struct group g = {s, &args, {(uint32_t)(n % s->groups[0]), (uint32_t)(n / s->groups[0] % s->groups[1]),
                                     (uint32_t)(n / s->groups[0] / s->groups[1])}, {0}};
        uint32_t threads = 1;
        for (int k = 0; k < 3; k++) {     /* the last group along an axis can be smaller */
            uint32_t left = d->grid[k] - g.at[k] * d->group[k];
            g.size[k] = left < d->group[k] ? left : d->group[k];
            threads *= g.size[k];
        }
        if (threads > 1 && (d->shader->uses & BN_USES_BARRIER)) bn_lanes_run(threads, run_thread, &g);
        else for (uint32_t i = 0; i < threads; i++) run_thread(&g, i);
    }
    free(scratch);
}

void bitten_metal_dispatch(const struct bn_dispatch *d) {
    struct dispatch s = {.d = d, .args = *d->args};
    uint64_t groups = 1, threads = 1;
    for (int k = 0; k < 3; k++) {
        if (!d->grid[k] || !d->group[k]) return;
        s.groups[k] = (d->grid[k] + d->group[k] - 1) / d->group[k];
        groups *= s.groups[k];
        threads *= d->group[k];
    }
    for (int i = 0; i < BN_BUFFERS; i++) {
        if (!s.args.buffers[i]) s.args.buffers[i] = bn_nowhere;
        s.args.threadgroup[i] = bn_nowhere;
        s.scratch += (d->threadgroup_bytes[i] + 15) & ~15u;
    }
    s.args.shader = d->shader;
    s.together = threads >= 256 ? 1 : (uint32_t)(256 / threads);
    if (groups * threads < 64) s.together = (uint32_t)groups;
    bn_parallel((uint32_t)((groups + s.together - 1) / s.together), run_groups, &s);
}
DX_EXPORT("_bitten_metal_dispatch", bitten_metal_dispatch);
