/* Barycentric coordinates for a device without VK_KHR_fragment_shader_barycentric:
 * a geometry shader that hands each triangle on with 1, 0, 0 and so on at
 * its corners, which reach the fragment function as an ordinary input. */
#include "vk.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { VOID = 1, FLOAT, INT, UINT, FUNCTION_TYPE, MAIN, V3, V4, THREE, FIRST };   /* ids */
enum { IN = 1, OUT = 3 };                                                          /* storage classes */
enum { POSITION = 0, CLIP = 3, PRIMITIVE = 7, LAYER = 9, VIEWPORT = 10, BARYCENTRIC = 5286 };

struct words { uint32_t *at, n, room; };
static void put(struct words *w, uint32_t op, uint32_t n, const uint32_t *operands) {
    if (w->n + n + 1 > w->room) {
        uint32_t room = (w->n + n + 1) * 2;
        uint32_t *more = realloc(w->at, (size_t)room * 4);
        if (!more) return;
        w->at = more;
        w->room = room;
    }
    w->at[w->n++] = (n + 1) << 16 | op;
    memcpy(w->at + w->n, operands, (size_t)n * 4);
    w->n += n;
}
#define PUT(w, op, ...) put(w, op, sizeof((uint32_t[]){__VA_ARGS__}) / 4, (uint32_t[]){__VA_ARGS__})

struct module {
    struct words marks, types, start, corner[3];
    uint32_t next, ports[80], port_count;
};
/* Something each corner has: from the array of the corners' to the output. */
static void hand_on(struct module *m, uint32_t type, uint32_t decoration, uint32_t number, uint32_t numbers[3]) {
    uint32_t id = m->next, array = id, ins = id + 1, in_type = id + 2, out_type = id + 3, one = id + 4, out = id + 5;
    m->next += 6;
    PUT(&m->types, 28, array, type, THREE);                       /* OpTypeArray */
    PUT(&m->types, 32, in_type, IN, array);                       /* OpTypePointer */
    PUT(&m->types, 32, out_type, OUT, type);
    PUT(&m->types, 32, one, IN, type);
    PUT(&m->types, 59, in_type, ins, IN);                         /* OpVariable */
    PUT(&m->types, 59, out_type, out, OUT);
    PUT(&m->marks, 71, ins, decoration, number);                  /* OpDecorate */
    PUT(&m->marks, 71, out, decoration, number);
    m->ports[m->port_count++] = ins;
    m->ports[m->port_count++] = out;
    for (int i = 0; i < 3; i++) {
        uint32_t p = m->next++, v = m->next++;
        PUT(&m->corner[i], 65, one, p, ins, numbers[i]);          /* OpAccessChain */
        PUT(&m->corner[i], 61, type, v, p);                       /* OpLoad */
        PUT(&m->corner[i], 62, out, v);                           /* OpStore */
    }
}
uint32_t *bn_vk_corners(const struct bn_shader *vertex, bool primitive, uint32_t location, uint32_t *count) {
    struct module m = {.next = FIRST};
    uint32_t numbers[3], zero, one, corners[3], vectors[2][3] = {{0}};
    PUT(&m.types, 19, VOID);
    PUT(&m.types, 22, FLOAT, 32);
    PUT(&m.types, 21, INT, 32, 1);
    PUT(&m.types, 21, UINT, 32, 0);
    PUT(&m.types, 33, FUNCTION_TYPE, VOID);
    PUT(&m.types, 23, V3, FLOAT, 3);
    PUT(&m.types, 23, V4, FLOAT, 4);
    vectors[0][1] = V3, vectors[0][2] = V4;
    PUT(&m.types, 43, UINT, THREE, 3);
    for (uint32_t i = 0; i < 3; i++) PUT(&m.types, 43, UINT, numbers[i] = m.next++, i);
    PUT(&m.types, 43, FLOAT, zero = m.next++, 0);
    PUT(&m.types, 43, FLOAT, one = m.next++, 0x3f800000);
    for (int i = 0; i < 3; i++) PUT(&m.types, 44, V3, corners[i] = m.next++, i == 0 ? one : zero, i == 1 ? one : zero, i == 2 ? one : zero);
    hand_on(&m, V4, 11, POSITION, numbers);
    if (vertex->desc.writes_layer) hand_on(&m, INT, 11, LAYER, numbers);
    if (vertex->desc.writes_viewport) hand_on(&m, INT, 11, VIEWPORT, numbers);
    if (vertex->desc.clip_count) {
        uint32_t n = m.next++, clips = m.next++;
        PUT(&m.types, 43, UINT, n, vertex->desc.clip_count);
        PUT(&m.types, 28, clips, FLOAT, n);
        hand_on(&m, clips, 11, CLIP, numbers);
    }
    for (const char *line = vertex->notes; line && *line; line = strchr(line, '\n'), line += line != NULL) {
        unsigned at, n;
        char kind;
        char what[24];
        if (sscanf(line, "%23s %u %u %c", what, &at, &n, &kind) != 4 || !n || n > 4 || m.port_count > 70) continue;
        static const char *const varyings[] = {"varying", "flat", "linear", "centroid", "sample", "centroid_linear", "sample_linear"};
        bool is = false;
        for (size_t i = 0; i < sizeof varyings / sizeof varyings[0]; i++) is |= !strcmp(what, varyings[i]);
        if (!is) continue;
        uint32_t scalar = kind == 'f' ? FLOAT : UINT, type = scalar;
        if (n > 1) {
            uint32_t *made = &vectors[kind != 'f'][n - 2];
            if (!*made) PUT(&m.types, 23, *made = m.next++, scalar, n);
            type = *made;
        }
        hand_on(&m, type, 30, at, numbers);
    }
    uint32_t to_three = m.next++, coordinates = m.next++;
    PUT(&m.types, 32, to_three, OUT, V3);
    PUT(&m.types, 59, to_three, coordinates, OUT);
    PUT(&m.marks, 71, coordinates, 30, location);
    m.ports[m.port_count++] = coordinates;
    uint32_t number = 0, number_out = 0;
    if (primitive) {
        uint32_t from = m.next++, to = m.next++, in = m.next++;
        number = m.next++, number_out = m.next++;
        PUT(&m.types, 32, from, IN, INT);
        PUT(&m.types, 32, to, OUT, INT);
        PUT(&m.types, 59, from, in, IN);
        PUT(&m.types, 59, to, number_out, OUT);
        PUT(&m.marks, 71, in, 11, PRIMITIVE);
        PUT(&m.marks, 71, number_out, 11, PRIMITIVE);
        PUT(&m.start, 61, INT, number, in);
        m.ports[m.port_count++] = in;
        m.ports[m.port_count++] = number_out;
    }
    uint32_t entry = m.next++;
    struct words w = {0};
    w.at = malloc(4096);
    w.room = w.at ? 1024 : 0;
    if (!w.at) return NULL;
    const uint32_t head[5] = {0x07230203, 0x10600, 0, m.next, 0};
    memcpy(w.at, head, sizeof head);
    w.n = 5;
    PUT(&w, 17, 2);                                               /* OpCapability Geometry, and what is written */
    if (vertex->desc.clip_count) PUT(&w, 17, 32);
    if (vertex->desc.writes_viewport) PUT(&w, 17, 57);
    PUT(&w, 14, 0, 1);                                            /* OpMemoryModel Logical GLSL450 */
    uint32_t name[4 + 80] = {3, MAIN, 0x6e69616d, 0};             /* OpEntryPoint Geometry "main" */
    memcpy(name + 4, m.ports, m.port_count * 4);
    put(&w, 15, 4 + m.port_count, name);
    PUT(&w, 16, MAIN, 22);                                        /* Triangles in, a strip of three out, once */
    PUT(&w, 16, MAIN, 0, 1);
    PUT(&w, 16, MAIN, 29);
    PUT(&w, 16, MAIN, 26, 3);
    struct words *parts[] = {&m.marks, &m.types};
    for (int i = 0; i < 2; i++)
        for (uint32_t *p = parts[i]->at; p && p < parts[i]->at + parts[i]->n; p += *p >> 16) put(&w, *p & 0xffff, (*p >> 16) - 1, p + 1);
    PUT(&w, 54, VOID, MAIN, 0, FUNCTION_TYPE);
    PUT(&w, 248, entry);
    if (m.start.n) put(&w, m.start.at[0] & 0xffff, (m.start.at[0] >> 16) - 1, m.start.at + 1);
    for (int i = 0; i < 3; i++) {
        for (uint32_t *p = m.corner[i].at; p < m.corner[i].at + m.corner[i].n; p += *p >> 16) put(&w, *p & 0xffff, (*p >> 16) - 1, p + 1);
        PUT(&w, 62, coordinates, corners[i]);
        if (primitive) PUT(&w, 62, number_out, number);
        put(&w, 218, 0, NULL);                                    /* OpEmitVertex */
    }
    put(&w, 219, 0, NULL);                                        /* OpEndPrimitive */
    put(&w, 253, 0, NULL);
    put(&w, 56, 0, NULL);
    free(m.marks.at), free(m.types.at), free(m.start.at);
    for (int i = 0; i < 3; i++) free(m.corner[i].at);
    *count = w.n;
    return w.at;
}

/* A fragment function that takes them from there. True when it uses them, and with `primitive` whether it takes a
 * primitive's number too. */
bool bn_vk_takes_corners(uint32_t *words, uint32_t *n, uint32_t location, bool *primitive) {
    bool any = false;
    *primitive = false;
    for (uint32_t i = 5; i < *n && words[i] >> 16; i += words[i] >> 16)
        if ((words[i] & 0xffff) == 71 && words[i + 2] == 11) {
            any |= words[i + 3] == BARYCENTRIC;
            *primitive |= words[i + 3] == PRIMITIVE;
        }
    if (!any) return false;
    uint32_t to = 5;
    for (uint32_t i = 5, size; i < *n && (size = words[i] >> 16); i += size) {
        uint32_t op = words[i] & 0xffff;
        if (op == 17 && words[i + 1] == 5284) continue;                                     /* its capability and extension */
        if (op == 10 && !strcmp((const char *)&words[i + 1], "SPV_KHR_fragment_shader_barycentric")) continue;
        memmove(words + to, words + i, (size_t)size * 4);
        if (op == 71 && words[to + 2] == 11 && words[to + 3] == BARYCENTRIC) words[to + 2] = 30, words[to + 3] = location;
        to += size;
    }
    *n = to;
    return true;
}
