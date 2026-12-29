/* The shadings of a PDF page: by a function of the place, along an axis,
 * between circles, and over meshes of triangles and patches. Each becomes a
 * paint that gives the colour of a device point. */
#include <string.h>

#include "pdf_draw.h"

struct pdf_shade {
    int kind;
    CGAffineTransform to_device, to_shading;
    struct pdf_space *space;
    struct pdf_function *function;
    bool has_background, has_box, before, after;
    double background[4];
    CGRect box;
    double domain[4], at[6];
    CGAffineTransform from_domain;        /* kind 1 */
    float (*steps)[3];                    /* kinds 2 and 3: the colours along the way */
    /* meshes, drawn beforehand into pixels of the device */
    int x0, y0, width, height;
    float (*mesh)[4];
};
enum { STEPS = 1024, MOST_MESH = 1 << 25 };

static void colour_of(const struct pdf_shade *s, const double *in, double rgb[3]) {
    double c[PDF_COMPONENTS] = {0};
    if (s->function) pdf_function_eval(s->function, in, c);
    pdf_space_rgb(s->space, s->function ? c : in, rgb);
}

/* ---- meshes ---- */

struct vertex { CGPoint at; double c[PDF_COMPONENTS]; };
static void triangle(struct pdf_shade *s, const struct vertex v[3], int parts) {
    CGPoint a = v[0].at, b = v[1].at, c = v[2].at;
    double area = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y);
    if (!isfinite(area) || area == 0) return;
    double top = fmax(a.y, fmax(b.y, c.y)), low = fmin(a.y, fmin(b.y, c.y)), left = fmin(a.x, fmin(b.x, c.x)), right = fmax(a.x, fmax(b.x, c.x));
    int x0 = (int)fmax(floor(left - s->x0), 0), x1 = (int)fmin(ceil(right - s->x0), s->width);
    int y0 = (int)fmax(floor(low - s->y0), 0), y1 = (int)fmin(ceil(top - s->y0), s->height);
    for (int y = y0; y < y1; y++)
        for (int x = x0; x < x1; x++) {
            double px = x + s->x0 + 0.5, py = y + s->y0 + 0.5;
            double wb = ((px - a.x) * (c.y - a.y) - (c.x - a.x) * (py - a.y)) / area;
            double wc = ((b.x - a.x) * (py - a.y) - (px - a.x) * (b.y - a.y)) / area, wa = 1 - wb - wc;
            /* a little over the edge, so that no line shows between two */
            double slack = -0.5 / fmax(sqrt(fabs(area)), 1);
            if (wa < slack || wb < slack || wc < slack) continue;
            double in[PDF_COMPONENTS], rgb[3];
            for (int k = 0; k < parts; k++) in[k] = wa * v[0].c[k] + wb * v[1].c[k] + wc * v[2].c[k];
            colour_of(s, in, rgb);
            float *to = s->mesh[(size_t)y * (size_t)s->width + (size_t)x];
            for (int k = 0; k < 3; k++) to[k] = (float)rgb[k];
            to[3] = 1;
        }
}
static CGPoint bezier(const CGPoint p[4], double t) {
    double u = 1 - t, b[4] = {u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t};
    CGPoint r = {0, 0};
    for (int i = 0; i < 4; i++) r.x += b[i] * p[i].x, r.y += b[i] * p[i].y;
    return r;
}
/* A patch, as a grid of flat pieces. */
static void patch(struct pdf_shade *s, CGPoint p[4][4], double colours[4][PDF_COMPONENTS], int parts) {
    CGFloat x0 = INFINITY, x1 = -INFINITY, y0 = INFINITY, y1 = -INFINITY;
    for (int i = 0; i < 16; i++) {
        CGPoint q = p[i / 4][i % 4];
        x0 = fmin(x0, q.x), x1 = fmax(x1, q.x), y0 = fmin(y0, q.y), y1 = fmax(y1, q.y);
    }
    double size = fmax(x1 - x0, y1 - y0);
    int n = !(size > 8) ? 2 : size > 400 ? 40 : 4 + (int)(size / 11);
    struct vertex *grid = malloc((size_t)(n + 1) * (size_t)(n + 1) * sizeof *grid);
    if (!grid) return;
    for (int i = 0; i <= n; i++) {
        double u = (double)i / n;
        CGPoint row[4];
        for (int k = 0; k < 4; k++) row[k] = bezier(p[k], u);
        for (int j = 0; j <= n; j++) {
            double v = (double)j / n;
            struct vertex *g = &grid[i * (n + 1) + j];
            g->at = bezier(row, v);
            for (int k = 0; k < parts; k++)                      /* corners: 0 at (0,0), 1 at u=1, 2 at both, 3 at v=1 */
                g->c[k] = (1 - v) * ((1 - u) * colours[0][k] + u * colours[1][k]) + v * ((1 - u) * colours[3][k] + u * colours[2][k]);
        }
    }
    for (int i = 0; i < n; i++)
        for (int j = 0; j < n; j++) {
            struct vertex *a = &grid[i * (n + 1) + j], *b = a + 1, *c = a + n + 1, *d = c + 1;
            triangle(s, (struct vertex[3]){*a, *b, *c}, parts);
            triangle(s, (struct vertex[3]){*b, *d, *c}, parts);
        }
    free(grid);
}

struct bits { const uint8_t *at; size_t n, bit; };
static double take(struct bits *b, int width) {
    double v = 0;
    for (int i = 0; i < width; i++, b->bit++) v = v * 2 + (b->bit / 8 < b->n ? b->at[b->bit / 8] >> (7 - (b->bit & 7)) & 1 : 0);
    return v;
}
struct mesh_reader {
    struct bits bits;
    int coordinate, component, flag, parts;
    double decode[4 + PDF_COMPONENTS * 2];
    CGAffineTransform to_device;
};
static bool more(const struct mesh_reader *r) { return r->bits.bit + (size_t)r->flag + 2 * (size_t)r->coordinate <= r->bits.n * 8; }
static CGPoint read_point(struct mesh_reader *r) {
    double most = pow(2, r->coordinate) - 1, x = take(&r->bits, r->coordinate) / most, y = take(&r->bits, r->coordinate) / most;
    return cg_apply(r->to_device, (CGPoint){r->decode[0] + x * (r->decode[1] - r->decode[0]), r->decode[2] + y * (r->decode[3] - r->decode[2])});
}
static void read_colour(struct mesh_reader *r, double *c) {
    double most = pow(2, r->component) - 1;
    for (int k = 0; k < r->parts; k++) {
        const double *d = r->decode + 4 + 2 * k;
        c[k] = d[0] + take(&r->bits, r->component) / most * (d[1] - d[0]);
    }
}
static void align(struct mesh_reader *r) { r->bits.bit = (r->bits.bit + 7) & ~(size_t)7; }

static void read_triangles(struct pdf_shade *s, struct mesh_reader *r) {
    struct vertex v[3];
    int have = 0;
    while (more(r)) {
        int flag = (int)take(&r->bits, r->flag) & 3;
        struct vertex next = {.at = read_point(r)};
        read_colour(r, next.c);
        align(r);
        if (have < 3) v[have++] = next;
        else if (flag == 0) v[0] = next, have = 1;
        else {
            if (flag == 1) v[0] = v[1];
            v[1] = v[2], v[2] = next;
        }
        if (have == 3) triangle(s, v, r->parts);
    }
}
static void read_lattice(struct pdf_shade *s, struct mesh_reader *r, int across) {
    if (across < 2 || across > 65536) return;
    struct vertex *up = calloc((size_t)across, sizeof *up), *now = calloc((size_t)across, sizeof *now);
    r->flag = 0;
    for (int y = 0; up && now && more(r); y++) {
        for (int x = 0; x < across; x++) now[x].at = read_point(r), read_colour(r, now[x].c), align(r);
        for (int x = 0; y && x + 1 < across; x++) {
            triangle(s, (struct vertex[3]){up[x], up[x + 1], now[x]}, r->parts);
            triangle(s, (struct vertex[3]){up[x + 1], now[x + 1], now[x]}, r->parts);
        }
        struct vertex *swap = up;
        up = now, now = swap;
    }
    free(up);
    free(now);
}
static void read_patches(struct pdf_shade *s, struct mesh_reader *r, bool tensor) {
    /* The points in the file's order: around the edge, then the middle. */
    static const uint8_t order[16][2] = {{0, 0}, {0, 1}, {0, 2}, {0, 3}, {1, 3}, {2, 3}, {3, 3}, {3, 2}, {3, 1}, {3, 0}, {2, 0}, {1, 0},
                                         {1, 1}, {1, 2}, {2, 2}, {2, 1}};
    CGPoint edge[16] = {{0, 0}};
    double colours[4][PDF_COMPONENTS] = {{0}};
    for (bool first = true; more(r); first = false) {
        int flag = (int)take(&r->bits, r->flag) & 3, from = 0;
        if (flag && !first) {                                    /* one side is the last patch's */
            CGPoint was[4];
            double kept[2][PDF_COMPONENTS];
            for (int i = 0; i < 4; i++) was[i] = edge[(flag * 3 + i) % 12];
            memcpy(kept[0], colours[flag], sizeof kept[0]);
            memcpy(kept[1], colours[(flag + 1) & 3], sizeof kept[1]);
            memcpy(edge, was, sizeof was);
            memcpy(colours, kept, sizeof kept);
            from = 4;
        }
        for (int i = from; i < (tensor ? 16 : 12); i++) edge[i] = read_point(r);
        for (int i = from / 2; i < 4; i++) read_colour(r, colours[i]);
        align(r);
        CGPoint p[4][4];
        for (int i = 0; i < 16; i++) p[order[i][0]][order[i][1]] = edge[i];
        if (!tensor) {
            for (int k = 0; k < 4; k++) {                        /* the middle ones follow from the edge */
                int i = k & 1 ? 2 : 1, j = k & 2 ? 2 : 1, ei = i == 1 ? 0 : 3, ej = j == 1 ? 0 : 3, oi = 3 - ei, oj = 3 - ej;
#define MIDDLE(a) (-4 * p[ei][ej].a + 6 * (p[ei][j].a + p[i][ej].a) - 2 * (p[ei][oj].a + p[oi][ej].a) + \
                   3 * (p[oi][j].a + p[i][oj].a) - p[oi][oj].a) / 9
                p[i][j] = (CGPoint){MIDDLE(x), MIDDLE(y)};
#undef MIDDLE
            }
        }
        /* The file's corners go around: c1 at (0,0), c2 at (0,3), c3 at (3,3), c4 at (3,0). */
        patch(s, p, colours, r->parts);
    }
}
static bool open_mesh(struct pdf_shade *s, const struct pdf_stream *stream, CGRect visible) {
    const struct pdf_dictionary *d = stream->dictionary;
    size_t n;
    enum pdf_format format;
    s->x0 = (int)floor(fmax(visible.origin.x, -32768)), s->y0 = (int)floor(fmax(visible.origin.y, -32768));
    double w = ceil(visible.origin.x + visible.size.width) - s->x0, h = ceil(visible.origin.y + visible.size.height) - s->y0;
    if (!(w > 0) || !(h > 0) || w * h > MOST_MESH) return false;
    s->width = (int)w, s->height = (int)h;
    struct mesh_reader r = {.coordinate = (int)pdf_get_number(d, "BitsPerCoordinate", 0), .component = (int)pdf_get_number(d, "BitsPerComponent", 0),
                            .flag = (int)pdf_get_number(d, "BitsPerFlag", 0), .parts = s->function ? 1 : pdf_space_components(s->space),
                            .to_device = s->to_device};
    size_t limits = 4 + (size_t)r.parts * 2;
    if (r.coordinate < 1 || r.coordinate > 32 || r.component < 1 || r.component > 16 || r.flag < 0 || r.flag > 8 ||
        pdf_numbers(pdf_get_array(d, "Decode"), r.decode, limits) != limits) return false;
    uint8_t *bytes = pdf_stream_bytes(stream, &n, &format);
    s->mesh = bytes ? calloc((size_t)s->width * (size_t)s->height, sizeof *s->mesh) : NULL;
    if (s->mesh) {
        r.bits = (struct bits){bytes, n, 0};
        if (s->kind == 4) read_triangles(s, &r);
        else if (s->kind == 5) read_lattice(s, &r, (int)pdf_get_number(d, "VerticesPerRow", 0));
        else read_patches(s, &r, s->kind == 7);
    }
    free(bytes);
    return s->mesh;
}

/* ---- the paint ---- */

static bool along(const struct pdf_shade *s, CGPoint p, double *out) {
    const double *a = s->at;
    double t;
    if (s->kind == 2) {
        double dx = a[2] - a[0], dy = a[3] - a[1], length = dx * dx + dy * dy;
        if (length == 0) return false;
        t = ((p.x - a[0]) * dx + (p.y - a[1]) * dy) / length;
    } else {
        /* the larger t whose circle goes through p, has a radius, and is painted */
        double dx = a[3] - a[0], dy = a[4] - a[1], dr = a[5] - a[2], px = p.x - a[0], py = p.y - a[1];
        double q = dx * dx + dy * dy - dr * dr, b = px * dx + py * dy + a[2] * dr, c = px * px + py * py - a[2] * a[2], roots[2];
        if (fabs(q) < 1e-12) {
            if (fabs(b) < 1e-12) return false;
            roots[0] = roots[1] = c / (2 * b);
        } else {
            double under = b * b - q * c;
            if (under < 0) return false;
            under = sqrt(under);
            roots[0] = fmax((b + under) / q, (b - under) / q), roots[1] = fmin((b + under) / q, (b - under) / q);
        }
        for (int i = 0; i < 2; i++) {
            t = roots[i];
            if (a[2] + t * dr >= 0 && (t >= 0 || s->before) && (t <= 1 || s->after)) return *out = fmin(fmax(t, 0), 1), true;
        }
        return false;
    }
    if ((t < 0 && !s->before) || (t > 1 && !s->after)) return false;
    *out = fmin(fmax(t, 0), 1);
    return true;
}
static void shade(const struct cg_paint *paint, CGFloat x, CGFloat y, CGFloat out[4]) {
    const struct pdf_shade *s = paint->info;
    CGPoint p = cg_apply(s->to_shading, (CGPoint){x, y});
    double t, rgb[3];
    bool there = false;
    if (s->has_box && (p.x < s->box.origin.x || p.y < s->box.origin.y || p.x > s->box.origin.x + s->box.size.width ||
                       p.y > s->box.origin.y + s->box.size.height)) {
        out[0] = out[1] = out[2] = out[3] = 0;
        return;
    }
    if (s->kind == 1) {
        CGPoint d = cg_apply(s->from_domain, p);
        there = d.x >= s->domain[0] && d.x <= s->domain[1] && d.y >= s->domain[2] && d.y <= s->domain[3];
        if (there) colour_of(s, (double[2]){d.x, d.y}, rgb);
    } else if (s->mesh) {
        int px = (int)floor(x) - s->x0, py = (int)floor(y) - s->y0;
        const float *m = px >= 0 && py >= 0 && px < s->width && py < s->height ? s->mesh[(size_t)py * (size_t)s->width + (size_t)px] : NULL;
        there = m && m[3] > 0;
        for (int k = 0; there && k < 3; k++) rgb[k] = (double)m[k];
    } else if (s->steps && along(s, p, &t)) {
        there = true;
        for (int k = 0; k < 3; k++) rgb[k] = (double)s->steps[(int)(t * (STEPS - 1) + 0.5)][k];
    }
    if (!there && s->has_background) memcpy(rgb, s->background, sizeof rgb), there = true;
    for (int k = 0; k < 3; k++) out[k] = there ? rgb[k] : 0;
    out[3] = there ? paint->rgba[3] : 0;
}

struct pdf_shade *pdf_shade_open(struct pdf_object o, const struct pdf_dictionary *resources, CGAffineTransform to_device, CGRect visible,
                                 bool pattern) {
    const struct pdf_dictionary *d = o.type == PDF_STREAM ? o.stream->dictionary : o.type == PDF_DICTIONARY ? o.dictionary : NULL;
    struct pdf_shade *s = d ? calloc(1, sizeof *s) : NULL;
    if (!s) return NULL;
    s->kind = (int)pdf_get_number(d, "ShadingType", 0);
    s->to_device = to_device;
    s->to_shading = cg_invert(to_device);
    s->space = pdf_space_open(pdf_get(d, "ColorSpace"), resources);
    struct pdf_object function = pdf_get(d, "Function");
    if (function.type != PDF_NULL) s->function = pdf_function_open(function);
    s->has_box = pdf_get_rect(d, "BBox", &s->box);
    bool good = s->space && !pdf_space_is_pattern(s->space) && (function.type == PDF_NULL || s->function) &&
                (!s->function || pdf_function_outputs(s->function) >= pdf_space_components(s->space));
    double c[PDF_COMPONENTS];
    if (good && pattern && pdf_numbers(pdf_get_array(d, "Background"), c, PDF_COMPONENTS) >= (size_t)pdf_space_components(s->space))
        pdf_space_rgb(s->space, c, s->background), s->has_background = true;
    s->domain[1] = s->domain[3] = 1;
    pdf_numbers(pdf_get_array(d, "Domain"), s->domain, s->kind == 1 ? 4 : 2);
    if (good && s->kind == 1) s->from_domain = cg_invert(pdf_get_matrix(d, "Matrix")), good = s->function;
    else if (good && (s->kind == 2 || s->kind == 3)) {
        size_t n = s->kind == 2 ? 4 : 6;
        struct pdf_array *extend = pdf_get_array(d, "Extend");
        struct pdf_object before = pdf_at(extend, 0), after = pdf_at(extend, 1);
        s->before = before.type == PDF_BOOLEAN && before.boolean;
        s->after = after.type == PDF_BOOLEAN && after.boolean;
        good = s->function && pdf_numbers(pdf_get_array(d, "Coords"), s->at, n) == n && (s->steps = calloc(STEPS, sizeof *s->steps));
        for (int i = 0; good && i < STEPS; i++) {
            double t = s->domain[0] + (s->domain[1] - s->domain[0]) * i / (STEPS - 1), rgb[3];
            colour_of(s, &t, rgb);
            for (int k = 0; k < 3; k++) s->steps[i][k] = (float)rgb[k];
        }
    } else if (good && s->kind >= 4 && s->kind <= 7 && o.type == PDF_STREAM) good = open_mesh(s, o.stream, visible);
    else good = false;
    if (good) return s;
    pdf_shade_free(s);
    return NULL;
}
struct cg_paint pdf_shade_paint(const struct pdf_shade *s, double alpha) { return (struct cg_paint){{0, 0, 0, alpha}, shade, s, false}; }
void pdf_shade_free(struct pdf_shade *s) {
    if (!s) return;
    pdf_space_free(s->space);
    pdf_function_free(s->function);
    free(s->steps);
    free(s->mesh);
    free(s);
}
