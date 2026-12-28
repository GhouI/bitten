/* GLU, which macOS keeps in OpenGL.framework: cameras, projection between
 * object and window coordinates, mipmaps, quadrics and polygon tessellation. */
#include <math.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "opengl.h"

/* The gl functions as this file calls them: through the exported ones. */
void bitten_glMultMatrixd(const double *);
void bitten_glTranslated(double, double, double);
void bitten_glOrtho(double, double, double, double, double, double);
void bitten_glTexParameteri(unsigned, unsigned, int);
void bitten_glTexImage1D(unsigned, int, int, int, int, unsigned, unsigned, const void *);
void bitten_glTexImage2D(unsigned, int, int, int, int, int, unsigned, unsigned, const void *);
void bitten_glBegin(unsigned);
void bitten_glEnd(void);
void bitten_glNormal3d(double, double, double);
void bitten_glTexCoord2d(double, double);
void bitten_glVertex3d(double, double, double);
unsigned bitten_glGetError(void);

/* ---- matrices, by columns ---- */
static void multiply(double *out, const double *a, const double *b) {
    double r[16];
    for (int c = 0; c < 4; c++)
        for (int i = 0; i < 4; i++)
            r[c * 4 + i] = a[i] * b[c * 4] + a[4 + i] * b[c * 4 + 1] + a[8 + i] * b[c * 4 + 2] + a[12 + i] * b[c * 4 + 3];
    memcpy(out, r, sizeof r);
}
static void transform(double out[4], const double *m, const double in[4]) {
    for (int i = 0; i < 4; i++) out[i] = m[i] * in[0] + m[4 + i] * in[1] + m[8 + i] * in[2] + m[12 + i] * in[3];
}
/* Gauss-Jordan, with the largest pivot in each column. */
static bool invert(double *out, const double *m) {
    double a[4][8];
    for (int r = 0; r < 4; r++)
        for (int c = 0; c < 8; c++) a[r][c] = c < 4 ? m[c * 4 + r] : r == c - 4;
    for (int c = 0; c < 4; c++) {
        int best = c;
        for (int r = c + 1; r < 4; r++) if (fabs(a[r][c]) > fabs(a[best][c])) best = r;
        if (a[best][c] == 0) return false;
        for (int k = 0; k < 8; k++) {
            double t = a[c][k];
            a[c][k] = a[best][k];
            a[best][k] = t;
        }
        double pivot = a[c][c];
        for (int k = 0; k < 8; k++) a[c][k] /= pivot;
        for (int r = 0; r < 4; r++) {
            double f = a[r][c];
            if (r != c) for (int k = 0; k < 8; k++) a[r][k] -= f * a[c][k];
        }
    }
    for (int r = 0; r < 4; r++)
        for (int c = 0; c < 4; c++) out[c * 4 + r] = a[r][c + 4];
    return true;
}
static void cross(double out[3], const double a[3], const double b[3]) {
    double r[3] = {a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]};
    memcpy(out, r, sizeof r);
}
static void normalize(double v[3]) {
    double n = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
    if (n > 0) for (int i = 0; i < 3; i++) v[i] /= n;
}

static void d_gluPerspective(double angle, double aspect, double near, double far) {
    double half = angle * M_PI / 360, f = cos(half) / sin(half);
    if (near == far || sin(half) == 0 || aspect == 0) return;
    double m[16] = {[0] = f / aspect, [5] = f, [10] = (far + near) / (near - far), [11] = -1, [14] = 2 * far * near / (near - far)};
    bitten_glMultMatrixd(m);
}
DX_FN(gluPerspective);
static void d_gluLookAt(double ex, double ey, double ez, double cx, double cy, double cz, double ux, double uy, double uz) {
    double f[3] = {cx - ex, cy - ey, cz - ez}, up[3] = {ux, uy, uz}, s[3], u[3];
    normalize(f);
    cross(s, f, up);
    normalize(s);
    cross(u, s, f);
    double m[16] = {s[0], u[0], -f[0], 0, s[1], u[1], -f[1], 0, s[2], u[2], -f[2], 0, 0, 0, 0, 1};
    bitten_glMultMatrixd(m);
    bitten_glTranslated(-ex, -ey, -ez);
}
DX_FN(gluLookAt);
static void d_gluOrtho2D(double left, double right, double bottom, double top) { bitten_glOrtho(left, right, bottom, top, -1, 1); }
DX_FN(gluOrtho2D);
static void d_gluPickMatrix(double x, double y, double w, double h, const int *view) {
    if (w <= 0 || h <= 0) return;
    double sx = view[2] / w, sy = view[3] / h;
    double m[16] = {[0] = sx, [5] = sy, [10] = 1, [12] = (view[2] + 2 * (view[0] - x)) / w, [13] = (view[3] + 2 * (view[1] - y)) / h, [15] = 1};
    bitten_glMultMatrixd(m);
}
DX_FN(gluPickMatrix);
static int d_gluProject(double x, double y, double z, const double *model, const double *projection, const int *view, double *wx, double *wy, double *wz) {
    double in[4] = {x, y, z, 1}, eye[4], clip[4];
    transform(eye, model, in);
    transform(clip, projection, eye);
    if (clip[3] == 0) return 0;
    *wx = view[0] + view[2] * (clip[0] / clip[3] + 1) / 2;
    *wy = view[1] + view[3] * (clip[1] / clip[3] + 1) / 2;
    *wz = (clip[2] / clip[3] + 1) / 2;
    return 1;
}
DX_FN(gluProject);
static bool unproject(double out[4], double wx, double wy, double wz, double w, const double *model, const double *projection, const int *view, double near, double far) {
    double m[16];
    multiply(m, projection, model);
    if (!invert(m, m)) return false;
    double in[4] = {2 * (wx - view[0]) / view[2] - 1, 2 * (wy - view[1]) / view[3] - 1, 2 * (wz - near) / (far - near) - 1, w};
    transform(out, m, in);
    return out[3] != 0;
}
static int d_gluUnProject(double wx, double wy, double wz, const double *model, const double *projection, const int *view, double *x, double *y, double *z) {
    double o[4];
    if (!unproject(o, wx, wy, wz, 1, model, projection, view, 0, 1)) return 0;
    *x = o[0] / o[3];
    *y = o[1] / o[3];
    *z = o[2] / o[3];
    return 1;
}
DX_FN(gluUnProject);
static int d_gluUnProject4(double wx, double wy, double wz, double w, const double *model, const double *projection, const int *view, double near, double far, double *x, double *y, double *z, double *ow) {
    double o[4];
    if (!unproject(o, wx, wy, wz, w, model, projection, view, near, far)) return 0;
    *x = o[0], *y = o[1], *z = o[2], *ow = o[3];
    return 1;
}
DX_FN(gluUnProject4);

/* ---- text ---- */
static const char *d_gluErrorString(unsigned error) {
    static const char *const gl[] = {"invalid enumerant", "invalid value", "invalid operation", "stack overflow", "stack underflow",
                                     "out of memory", "invalid framebuffer operation"};
    if (!error) return "no error";
    if (error >= 0x500 && error < 0x507) return gl[error - 0x500];
    if (error == 0x8031) return "table too large";
    if (error >= 100900 && error <= 100904) {
        static const char *const glu[] = {"invalid enumerant", "invalid value", "out of memory", "incompatible gl version", "invalid operation"};
        return glu[error - 100900];
    }
    if (error >= 100151 && error <= 100158) {
        static const char *const tess[] = {"gluTessBeginPolygon() must precede a gluTessEndPolygon()", "gluTessBeginContour() must precede a gluTessEndContour()",
                                           "gluTessEndPolygon() must follow a gluTessBeginPolygon()", "gluTessEndContour() must follow a gluTessBeginContour()",
                                           "a coordinate is too large", "need combine callback", "out of memory", "tesselation error"};
        return tess[error - 100151];
    }
    return NULL;
}
DX_FN(gluErrorString);
static const char *d_gluGetString(unsigned name) { return name == 100800 ? "1.3" : name == 100801 ? "" : NULL; }
DX_FN(gluGetString);

/* ---- mipmaps: OpenGL makes them itself ---- */
enum { GENERATE_MIPMAP = 0x8191 };
static int d_gluBuild2DMipmaps(unsigned target, int internal, int width, int height, unsigned format, unsigned type, const void *data) {
    bitten_glTexParameteri(target, GENERATE_MIPMAP, 1);
    bitten_glTexImage2D(target, 0, internal, width, height, 0, format, type, data);
    bitten_glTexParameteri(target, GENERATE_MIPMAP, 0);
    return 0;
}
DX_FN(gluBuild2DMipmaps);
static int d_gluBuild1DMipmaps(unsigned target, int internal, int width, unsigned format, unsigned type, const void *data) {
    bitten_glTexParameteri(target, GENERATE_MIPMAP, 1);
    bitten_glTexImage1D(target, 0, internal, width, 0, format, type, data);
    bitten_glTexParameteri(target, GENERATE_MIPMAP, 0);
    return 0;
}
DX_FN(gluBuild1DMipmaps);

/* ---- quadrics ---- */
enum { POINT = 100010, LINE = 100011, FILL = 100012, SILHOUETTE = 100013, NO_NORMALS = 100002, INSIDE = 100021 };
struct quadric {
    unsigned style, normals, orientation;
    bool texture;
    void (*error)(unsigned);
};
static struct quadric *d_gluNewQuadric(void) {
    struct quadric *q = calloc(1, sizeof *q);
    if (q) q->style = FILL;
    return q;
}
DX_FN(gluNewQuadric);
static void d_gluDeleteQuadric(struct quadric *q) { free(q); }
DX_FN(gluDeleteQuadric);
static void d_gluQuadricDrawStyle(struct quadric *q, unsigned style) { q->style = style; }
DX_FN(gluQuadricDrawStyle);
static void d_gluQuadricNormals(struct quadric *q, unsigned normals) { q->normals = normals; }
DX_FN(gluQuadricNormals);
static void d_gluQuadricOrientation(struct quadric *q, unsigned orientation) { q->orientation = orientation; }
DX_FN(gluQuadricOrientation);
static void d_gluQuadricTexture(struct quadric *q, unsigned char on) { q->texture = on; }
DX_FN(gluQuadricTexture);
static void d_gluQuadricCallback(struct quadric *q, unsigned which, void (*f)(unsigned)) { if (which == 100103) q->error = f; }
DX_FN(gluQuadricCallback);

/* A surface as a grid: point() gives position, normal and texture for
 * (column, row). */
struct shape { int kind; double a, b, c, start, sweep; int slices, stacks; };
static void surface_point(const struct quadric *q, const struct shape *s, int column, int row) {
    double turn = (double)column / s->slices, up = (double)row / s->stacks, angle = 2 * M_PI * turn;
    double x, y, z, n[3], tx = turn, ty = up;
    if (s->kind == 0) { /* sphere of radius a */
        double tilt = M_PI * up, ring = sin(tilt);
        n[0] = -sin(angle) * ring, n[1] = cos(angle) * ring, n[2] = -cos(tilt);
        x = n[0] * s->a, y = n[1] * s->a, z = n[2] * s->a;
    } else if (s->kind == 1) { /* cylinder: base a, top b, height c */
        double r = s->a + (s->b - s->a) * up;
        n[0] = sin(angle) * s->c, n[1] = cos(angle) * s->c, n[2] = s->a - s->b;
        normalize(n);
        x = sin(angle) * r, y = cos(angle) * r, z = s->c * up;
    } else { /* disk: inner a, outer b */
        double r = s->b + (s->a - s->b) * up;
        angle = (s->start + s->sweep * turn) * M_PI / 180;
        n[0] = n[1] = 0, n[2] = 1;
        x = sin(angle) * r, y = cos(angle) * r, z = 0;
        tx = s->b ? x / s->b / 2 + .5 : 0, ty = s->b ? y / s->b / 2 + .5 : 0;
    }
    double side = q->orientation == INSIDE ? -1 : 1;
    if (q->normals != NO_NORMALS) bitten_glNormal3d(n[0] * side, n[1] * side, n[2] * side);
    if (q->texture) bitten_glTexCoord2d(tx, ty);
    bitten_glVertex3d(x, y, z);
}
static void draw_shape(struct quadric *q, const struct shape *s) {
    if (s->slices < 2 || s->stacks < 1 || s->a < 0 || s->b < 0) {
        if (q->error) q->error(100901);
        return;
    }
    if (q->style == POINT) {
        bitten_glBegin(0);
        for (int r = 0; r <= s->stacks; r++)
            for (int c = 0; c < s->slices; c++) surface_point(q, s, c, r);
        bitten_glEnd();
    } else if (q->style == FILL) {
        /* counterclockwise seen from outside */
        bool inside = q->orientation == INSIDE, reversed = inside != (s->kind == 0);
        for (int r = 0; r < s->stacks; r++) {
            bitten_glBegin(8);
            for (int c = 0; c <= s->slices; c++) {
                surface_point(q, s, c, reversed ? r + 1 : r);
                surface_point(q, s, c, reversed ? r : r + 1);
            }
            bitten_glEnd();
        }
    } else {
        for (int r = 0; r <= s->stacks; r++) {
            if (q->style == SILHOUETTE && r && r < s->stacks) continue;
            bitten_glBegin(3);
            for (int c = 0; c <= s->slices; c++) surface_point(q, s, c, r);
            bitten_glEnd();
        }
        if (q->style == SILHOUETTE && s->kind == 2) return;
        for (int c = 0; c < s->slices; c++) {
            bitten_glBegin(3);
            for (int r = 0; r <= s->stacks; r++) surface_point(q, s, c, r);
            bitten_glEnd();
        }
    }
}
static void d_gluSphere(struct quadric *q, double radius, int slices, int stacks) {
    draw_shape(q, &(struct shape){0, radius, 0, 0, 0, 360, slices, stacks});
}
DX_FN(gluSphere);
static void d_gluCylinder(struct quadric *q, double base, double top, double height, int slices, int stacks) {
    draw_shape(q, &(struct shape){1, base, top, height, 0, 360, slices, stacks});
}
DX_FN(gluCylinder);
static void d_gluPartialDisk(struct quadric *q, double inner, double outer, int slices, int loops, double start, double sweep) {
    draw_shape(q, &(struct shape){2, inner, outer, 0, start, sweep, slices, loops});
}
DX_FN(gluPartialDisk);
static void d_gluDisk(struct quadric *q, double inner, double outer, int slices, int loops) { d_gluPartialDisk(q, inner, outer, slices, loops, 0, 360); }
DX_FN(gluDisk);

/* ---- tessellation ----
 * The polygon is cut into horizontal bands at every corner and every
 * crossing of two edges. Inside a band edges do not meet, so the winding rule
 * decides which gaps between neighbouring edges are filled, and each filled
 * gap is a trapezoid. That handles holes, overlaps and self-intersection
 * alike; corners it adds come from the combine callback. */
enum {
    TESS_BEGIN = 100100, TESS_VERTEX, TESS_END, TESS_ERROR, TESS_EDGE_FLAG, TESS_COMBINE,
    TESS_BEGIN_DATA, TESS_VERTEX_DATA, TESS_END_DATA, TESS_ERROR_DATA, TESS_EDGE_FLAG_DATA, TESS_COMBINE_DATA,
    WINDING_RULE = 100140, BOUNDARY_ONLY = 100141, TOLERANCE = 100142,
    WINDING_ODD = 100130, WINDING_NONZERO, WINDING_POSITIVE, WINDING_NEGATIVE, WINDING_ABS_GEQ_TWO,
    NEED_COMBINE = 100156,
};
struct corner { double at[3], x, y; void *data; };
struct edge { int a, b, winding; }; /* a is below b; +1 when the contour went up */
struct tess {
    void (*callbacks[12])(void);
    double normal[3], rule, boundary_only, tolerance;
    void *polygon;
    struct corner *corners;
    int n, room, contour_start;
    struct edge *edges;
    int edge_count, edge_room;
    int *contours, contour_count, contour_room;
};
static struct tess *d_gluNewTess(void) {
    struct tess *t = calloc(1, sizeof *t);
    if (t) t->rule = WINDING_ODD;
    return t;
}
DX_FN(gluNewTess);
static void d_gluDeleteTess(struct tess *t) {
    if (!t) return;
    free(t->corners);
    free(t->edges);
    free(t->contours);
    free(t);
}
DX_FN(gluDeleteTess);
static void d_gluTessCallback(struct tess *t, unsigned which, void (*f)(void)) {
    if (which >= TESS_BEGIN && which <= TESS_COMBINE_DATA) t->callbacks[which - TESS_BEGIN] = f;
}
DX_FN(gluTessCallback);
static void d_gluTessNormal(struct tess *t, double x, double y, double z) { t->normal[0] = x, t->normal[1] = y, t->normal[2] = z; }
DX_FN(gluTessNormal);
static void d_gluTessProperty(struct tess *t, unsigned which, double value) {
    if (which == WINDING_RULE) t->rule = value;
    else if (which == BOUNDARY_ONLY) t->boundary_only = value;
    else if (which == TOLERANCE) t->tolerance = value;
}
DX_FN(gluTessProperty);
static void d_gluGetTessProperty(struct tess *t, unsigned which, double *value) {
    *value = which == WINDING_RULE ? t->rule : which == BOUNDARY_ONLY ? t->boundary_only : t->tolerance;
}
DX_FN(gluGetTessProperty);
/* Calls the callback that takes the polygon's data, else the plain one. */
#define TELL(t, which, types, args, data_types, ...)                                                         \
    do {                                                                                                     \
        void (*with_)(void) = (t)->callbacks[which + 6 - TESS_BEGIN], (*plain_)(void) = (t)->callbacks[which - TESS_BEGIN]; \
        if (with_) ((void (*) data_types)with_)(__VA_ARGS__, (t)->polygon);                                  \
        else if (plain_) ((void (*) types)plain_) args;                                                      \
    } while (0)
static void tell_begin(struct tess *t, unsigned mode) { TELL(t, TESS_BEGIN, (unsigned), (mode), (unsigned, void *), mode); }
static void tell_vertex(struct tess *t, int i) { void *v = t->corners[i].data; TELL(t, TESS_VERTEX, (void *), (v), (void *, void *), v); }
static void tell_edge(struct tess *t, unsigned char on) { TELL(t, TESS_EDGE_FLAG, (unsigned char), (on), (unsigned char, void *), on); }
static void tell_error(struct tess *t, unsigned e) { TELL(t, TESS_ERROR, (unsigned), (e), (unsigned, void *), e); }
static void tell_end(struct tess *t) {
    void (*with)(void) = t->callbacks[TESS_END_DATA - TESS_BEGIN], (*plain)(void) = t->callbacks[TESS_END - TESS_BEGIN];
    if (with) ((void (*)(void *))with)(t->polygon);
    else if (plain) plain();
}

static void *grown(void *array, int count, int *room, size_t size) {
    if (count < *room) return array;
    *room = *room ? *room * 2 : 32;
    return realloc(array, (size_t)*room * size);
}
static int add_corner(struct tess *t, const double at[3], void *data) {
    t->corners = grown(t->corners, t->n, &t->room, sizeof *t->corners);
    t->corners[t->n] = (struct corner){{at[0], at[1], at[2]}, 0, 0, data};
    return t->n++;
}
static void d_gluTessBeginPolygon(struct tess *t, void *data) {
    t->polygon = data;
    t->n = t->edge_count = t->contour_count = t->contour_start = 0;
}
DX_FN(gluTessBeginPolygon);
static void d_gluTessBeginContour(struct tess *t) { t->contour_start = t->n; }
DX_FN(gluTessBeginContour);
static void d_gluTessVertex(struct tess *t, const double *at, void *data) { add_corner(t, at, data); }
DX_FN(gluTessVertex);
static void d_gluTessEndContour(struct tess *t) {
    t->contours = grown(t->contours, t->contour_count, &t->contour_room, sizeof *t->contours);
    t->contours[t->contour_count++] = t->n;
}
DX_FN(gluTessEndContour);

/* Lays the corners flat, on the plane the caller named or the best fit. */
static void flatten(struct tess *t) {
    double n[3] = {t->normal[0], t->normal[1], t->normal[2]};
    if (!n[0] && !n[1] && !n[2]) {
        double largest = 0;
        for (int k = 0, first = 0; k < t->contour_count; first = t->contours[k++]) {
            double sum[3] = {0};
            for (int i = first; i < t->contours[k]; i++) {
                const double *a = t->corners[i].at, *b = t->corners[i + 1 < t->contours[k] ? i + 1 : first].at;
                sum[0] += (a[1] - b[1]) * (a[2] + b[2]);
                sum[1] += (a[2] - b[2]) * (a[0] + b[0]);
                sum[2] += (a[0] - b[0]) * (a[1] + b[1]);
            }
            double size = sum[0] * sum[0] + sum[1] * sum[1] + sum[2] * sum[2];
            if (size > largest) {
                largest = size;
                memcpy(n, sum, sizeof n);
            }
        }
        if (!largest) n[2] = 1;
    }
    normalize(n);
    int axis = fabs(n[0]) > fabs(n[1]) ? (fabs(n[0]) > fabs(n[2]) ? 0 : 2) : fabs(n[1]) > fabs(n[2]) ? 1 : 2;
    double u[3] = {0}, v[3];
    u[(axis + 1) % 3] = 1;
    cross(v, n, u);
    normalize(v);
    cross(u, v, n);
    for (int i = 0; i < t->n; i++) {
        struct corner *c = &t->corners[i];
        c->x = c->at[0] * u[0] + c->at[1] * u[1] + c->at[2] * u[2];
        c->y = c->at[0] * v[0] + c->at[1] * v[1] + c->at[2] * v[2];
    }
}
static void add_edge(struct tess *t, int a, int b, int winding) {
    if (t->corners[a].y == t->corners[b].y) return; /* level: bounds no band */
    t->edges = grown(t->edges, t->edge_count, &t->edge_room, sizeof *t->edges);
    bool up = t->corners[a].y < t->corners[b].y;
    t->edges[t->edge_count++] = up ? (struct edge){a, b, winding} : (struct edge){b, a, -winding};
}
static double x_at(const struct tess *t, const struct edge *e, double y) {
    const struct corner *a = &t->corners[e->a], *b = &t->corners[e->b];
    return y <= a->y ? a->x : y >= b->y ? b->x : a->x + (b->x - a->x) * (y - a->y) / (b->y - a->y);
}
/* The corner where edge e passes y, made when there is none. */
static int corner_on(struct tess *t, const struct edge *e, double y) {
    if (t->corners[e->a].y == y) return e->a;
    if (t->corners[e->b].y == y) return e->b;
    double x = x_at(t, e, y);
    for (int i = t->n - 1; i >= 0; i--)
        if (t->corners[i].y == y && fabs(t->corners[i].x - x) <= 1e-12 * (1 + fabs(x))) return i;
    struct corner a = t->corners[e->a], b = t->corners[e->b];
    double f = (y - a.y) / (b.y - a.y), at[3];
    for (int i = 0; i < 3; i++) at[i] = a.at[i] + (b.at[i] - a.at[i]) * f;
    void *near[4] = {a.data, b.data, NULL, NULL}, *data = NULL;
    float weights[4] = {(float)(1 - f), (float)f, 0, 0};
    void (*with)(void) = t->callbacks[TESS_COMBINE_DATA - TESS_BEGIN], (*plain)(void) = t->callbacks[TESS_COMBINE - TESS_BEGIN];
    if (with) ((void (*)(double *, void **, float *, void **, void *))with)(at, near, weights, &data, t->polygon);
    else if (plain) ((void (*)(double *, void **, float *, void **))plain)(at, near, weights, &data);
    else return f < .5 ? e->a : e->b; /* the nearest there is */
    int i = add_corner(t, at, data);
    t->corners[i].x = x;
    t->corners[i].y = y;
    return i;
}
static bool filled(const struct tess *t, int winding) {
    switch ((int)t->rule) {
    case WINDING_NONZERO: return winding != 0;
    case WINDING_POSITIVE: return winding > 0;
    case WINDING_NEGATIVE: return winding < 0;
    case WINDING_ABS_GEQ_TWO: return winding >= 2 || winding <= -2;
    default: return winding & 1;
    }
}
static int by_value(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}
static double cross_at(const struct tess *t, int a, int b, int c) {
    const struct corner *p = t->corners;
    return (p[b].x - p[a].x) * (p[c].y - p[a].y) - (p[c].x - p[a].x) * (p[b].y - p[a].y);
}

/* ---- a simple polygon, or one with holes, by clipping ears ----
 * This keeps the caller's own corners, so it is tried first. */
static bool inside(const struct tess *t, int a, int b, int c, int p) {
    const struct corner *k = t->corners;
    if ((k[p].x == k[a].x && k[p].y == k[a].y) || (k[p].x == k[b].x && k[p].y == k[b].y) || (k[p].x == k[c].x && k[p].y == k[c].y)) return false;
    return cross_at(t, a, b, p) >= 0 && cross_at(t, b, c, p) >= 0 && cross_at(t, c, a, p) >= 0;
}
static bool segments_cross(const struct tess *t, int a, int b, int c, int d) {
    double p = cross_at(t, a, b, c), q = cross_at(t, a, b, d), r = cross_at(t, c, d, a), s = cross_at(t, c, d, b);
    return ((p > 0 && q < 0) || (p < 0 && q > 0)) && ((r > 0 && s < 0) || (r < 0 && s > 0));
}
static double contour_area(const struct tess *t, int first, int end) {
    double sum = 0;
    for (int i = first; i < end; i++) {
        const struct corner *a = &t->corners[i], *b = &t->corners[i + 1 < end ? i + 1 : first];
        sum += a->x * b->y - b->x * a->y;
    }
    return sum / 2;
}
/* Whether each contour runs along one line, and so has nothing to fill. */
static bool level_contours(const struct tess *t) {
    for (int k = 0, first = 0; k < t->contour_count; first = t->contours[k++]) {
        int other = first;
        while (other < t->contours[k] && t->corners[other].x == t->corners[first].x && t->corners[other].y == t->corners[first].y) other++;
        for (int i = other + 1; i < t->contours[k]; i++)
            if (cross_at(t, first, other, i)) return false;
    }
    return true;
}
static void emit(struct tess *t, const int *triangles, int count) {
    if (!count) return;
    tell_begin(t, 4);
    tell_edge(t, 1);
    for (int i = 0; i < count * 3; i++) tell_vertex(t, triangles[i]);
    tell_end(t);
}
static bool clip_ears(struct tess *t) {
    /* One outline that turns left, and holes that turn right (either way
     * round under the odd rule); no two edges crossing. */
    if ((t->rule != WINDING_ODD && t->contour_count > 1) || t->n > 4096) return false;
    int outer = -1, first = 0, total = 0;
    double widest = 0;
    for (int k = 0; k < t->contour_count; first = t->contours[k++]) {
        double area = fabs(contour_area(t, first, t->contours[k]));
        if (area > widest) widest = area, outer = k;
    }
    if (outer < 0) return level_contours(t); /* else a figure whose halves cancel out */
#define NEXT(i, first, end) ((i) + 1 < (end) ? (i) + 1 : (first))
    for (int k = 0, f = 0; k < t->contour_count; f = t->contours[k++])
        for (int i = f; i < t->contours[k]; i++)
            for (int m = k, g = f; m < t->contour_count; g = t->contours[m++])
                for (int j = m == k ? i + 1 : g; j < t->contours[m]; j++)
                    if (segments_cross(t, i, NEXT(i, f, t->contours[k]), j, NEXT(j, g, t->contours[m]))) return false;
    if (t->rule == WINDING_POSITIVE && contour_area(t, 0, t->contours[0]) < 0) return true;
    if (t->rule == WINDING_NEGATIVE && contour_area(t, 0, t->contours[0]) > 0) return true;
    if (t->rule == WINDING_ABS_GEQ_TWO) return true;

    int capacity = t->n + 2 * t->contour_count, *ring = malloc((size_t)capacity * 2 * sizeof *ring), *result = malloc((size_t)capacity * 3 * sizeof *result);
    int outer_first = outer ? t->contours[outer - 1] : 0, outer_end = t->contours[outer];
    bool left = contour_area(t, outer_first, outer_end) > 0, ok = true;
    for (int i = outer_first; i < outer_end; i++) ring[total++] = left ? i : outer_end - 1 - (i - outer_first);
    bool *joined = calloc((size_t)t->contour_count, 1);
    for (int remaining = t->contour_count - 1; remaining > 0 && ok; remaining--) {
        /* the hole reaching furthest right, joined to a corner it can see */
        int hole = -1, at = -1;
        for (int k = 0, f = 0; k < t->contour_count; f = t->contours[k++]) {
            if (k == outer || joined[k]) continue;
            for (int i = f; i < t->contours[k]; i++)
                if (at < 0 || t->corners[i].x > t->corners[at].x) at = i, hole = k;
        }
        if (hole < 0) break; /* only empty contours are left */
        int hole_first = hole ? t->contours[hole - 1] : 0, hole_end = t->contours[hole], size = hole_end - hole_first, bridge = -1;
        double nearest = INFINITY;
        joined[hole] = true;
        if (size < 3) continue;
        for (int r = 0; r < total; r++) {
            const struct corner *p = &t->corners[ring[r]], *h = &t->corners[at];
            double d = (p->x - h->x) * (p->x - h->x) + (p->y - h->y) * (p->y - h->y);
            if (d >= nearest) continue;
            /* the bridge must leave the ring towards its inside */
            int before = ring[(r + total - 1) % total], after = ring[(r + 1) % total];
            bool convex = cross_at(t, before, ring[r], after) >= 0;
            bool one = cross_at(t, before, ring[r], at) > 0, two = cross_at(t, ring[r], after, at) > 0;
            if (convex ? !(one && two) : !(one || two)) continue;
            bool clear = true;
            for (int s = 0; s < total && clear; s++) clear = !segments_cross(t, at, ring[r], ring[s], ring[(s + 1) % total]);
            for (int k = 0, f = 0; k < t->contour_count && clear; f = t->contours[k++])
                for (int i = f; i < t->contours[k] && k != outer && clear; i++)
                    clear = !segments_cross(t, at, ring[r], i, NEXT(i, f, t->contours[k]));
            if (clear) nearest = d, bridge = r;
        }
        if (bridge < 0) ok = false;
        else {
            int insert = size + 2;
            bool right = contour_area(t, hole_first, hole_end) < 0;
            memmove(ring + bridge + 1 + insert, ring + bridge + 1, (size_t)(total - bridge - 1) * sizeof *ring);
            for (int i = 0; i <= size; i++)
                ring[bridge + 1 + i] = hole_first + ((at - hole_first) + (right ? i : size - i)) % size;
            ring[bridge + 1 + size + 1] = ring[bridge];
            total += insert;
        }
    }
    free(joined);
    int count = 0;
    while (ok && total > 2) {
        int ear = -1;
        for (int i = 0; i < total && ear < 0; i++) {
            int a = ring[(i + total - 1) % total], b = ring[i], c = ring[(i + 1) % total];
            double turn = cross_at(t, a, b, c);
            if (turn < 0) continue;
            bool empty = true;
            for (int p = 0; p < total && empty && turn > 0; p++) empty = !inside(t, a, b, c, ring[p]);
            if (!empty) continue;
            ear = i;
            if (turn > 0) result[count * 3] = a, result[count * 3 + 1] = b, result[count * 3 + 2] = c, count++;
        }
        if (ear < 0) ok = false;
        else {
            memmove(ring + ear, ring + ear + 1, (size_t)(total - ear - 1) * sizeof *ring);
            total--;
        }
    }
    if (ok) emit(t, result, count);
    free(ring);
    free(result);
    return ok;
#undef NEXT
}

static void cut_bands(struct tess *t) {
    int room = 0, levels = 0;
    double *level = NULL;
    for (int i = 0; i < t->n; i++) {
        level = grown(level, levels, &room, sizeof *level);
        level[levels++] = t->corners[i].y;
    }
    for (int i = 0; i < t->edge_count; i++)
        for (int j = i + 1; j < t->edge_count; j++) {
            struct edge *e = &t->edges[i], *f = &t->edges[j];
            double low = fmax(t->corners[e->a].y, t->corners[f->a].y), high = fmin(t->corners[e->b].y, t->corners[f->b].y);
            if (low >= high) continue;
            double before = x_at(t, e, low) - x_at(t, f, low), after = x_at(t, e, high) - x_at(t, f, high);
            if (!((before < 0 && after > 0) || (before > 0 && after < 0))) continue;
            double y = low + (high - low) * before / (before - after);
            if (y <= low || y >= high) continue;
            level = grown(level, levels, &room, sizeof *level);
            level[levels++] = y;
        }
    qsort(level, (size_t)levels, sizeof *level, by_value);
    struct crossing { double x; int edge; } *row = malloc((size_t)(t->edge_count + 1) * sizeof *row);
    int *triangles = NULL, count = 0, triangle_room = 0;
    for (int i = 0; i + 1 < levels; i++) {
        double low = level[i], high = level[i + 1], middle = low + (high - low) / 2;
        if (low >= high) continue;
        int n = 0;
        for (int e = 0; e < t->edge_count; e++)
            if (t->corners[t->edges[e].a].y <= low && t->corners[t->edges[e].b].y >= high) row[n++] = (struct crossing){x_at(t, &t->edges[e], middle), e};
        qsort(row, (size_t)n, sizeof *row, by_value);
        for (int k = 0, winding = 0; k + 1 < n; k++) {
            winding -= t->edges[row[k].edge].winding; /* counterclockwise counts up */
            if (!filled(t, winding) || row[k].x == row[k + 1].x) continue;
            struct edge l = t->edges[row[k].edge], r = t->edges[row[k + 1].edge];
            int q[4] = {corner_on(t, &l, low), corner_on(t, &r, low), corner_on(t, &r, high), corner_on(t, &l, high)};
            for (int half = 0; half < 2; half++) {
                int a = q[0], b = q[1 + half], c = q[2 + half];
                if (a == b || b == c || a == c) continue;
                while (count * 3 + 3 >= triangle_room) triangles = grown(triangles, triangle_room, &triangle_room, sizeof *triangles);
                triangles[count * 3] = a, triangles[count * 3 + 1] = b, triangles[count * 3 + 2] = c;
                count++;
            }
        }
    }
    emit(t, triangles, count);
    free(triangles);
    free(row);
    free(level);
}
static void d_gluTessEndPolygon(struct tess *t) {
    flatten(t);
    if (t->boundary_only) {
        for (int k = 0, first = 0; k < t->contour_count; first = t->contours[k++]) {
            tell_begin(t, 2);
            for (int i = first; i < t->contours[k]; i++) tell_vertex(t, i);
            tell_end(t);
        }
        return;
    }
    if (clip_ears(t)) return;
    if (!t->callbacks[TESS_COMBINE - TESS_BEGIN] && !t->callbacks[TESS_COMBINE_DATA - TESS_BEGIN]) tell_error(t, NEED_COMBINE);
    for (int k = 0, first = 0; k < t->contour_count; first = t->contours[k++])
        for (int i = first; i < t->contours[k]; i++) add_edge(t, i, i + 1 < t->contours[k] ? i + 1 : first, 1);
    cut_bands(t);
}
DX_FN(gluTessEndPolygon);
/* The older names. */
static void d_gluBeginPolygon(struct tess *t) {
    d_gluTessBeginPolygon(t, NULL);
    d_gluTessBeginContour(t);
}
DX_FN(gluBeginPolygon);
static void d_gluEndPolygon(struct tess *t) {
    d_gluTessEndContour(t);
    d_gluTessEndPolygon(t);
}
DX_FN(gluEndPolygon);
static void d_gluNextContour(struct tess *t, unsigned type) {
    (void)type;
    d_gluTessEndContour(t);
    d_gluTessBeginContour(t);
}
DX_FN(gluNextContour);

static unsigned char d_gluCheckExtension(const unsigned char *name, const unsigned char *all) {
    const char *want = (const char *)name, *list = (const char *)all;
    size_t n = want ? strlen(want) : 0;
    for (const char *p = list; n && p && (p = strstr(p, want)); p += n)
        if ((p == list || p[-1] == ' ') && (!p[n] || p[n] == ' ')) return 1;
    return 0;
}
DX_FN(gluCheckExtension);
