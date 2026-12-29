/* ICC profiles for the colour spaces color.c knows: a version 4 matrix
 * profile (colorants, white point and tone curve), and reading one back as
 * the closest of those spaces. */
#include <math.h>
#include <stdio.h>
#include <string.h>

#include "cg.h"

struct cf_data *d_CFDataCreate(const void *, const uint8_t *, CFIndex);
const uint8_t *d_CFDataGetBytePtr(const struct cf_data *);
CFIndex d_CFDataGetLength(const struct cf_data *);
extern const void *d_kCGColorSpaceSRGB, *d_kCGColorSpaceDisplayP3;
struct cg_colorspace *d_CGColorSpaceCreateWithName(const void *name);

/* Colorants adapted to D50, as rows X Y Z of red, green, blue. */
static const double srgb[3][3] = {{0.43607, 0.22249, 0.01392}, {0.38515, 0.71687, 0.09708}, {0.14307, 0.06061, 0.71410}};
static const double p3[3][3] = {{0.51512, 0.24120, -0.00105}, {0.29198, 0.69225, 0.04189}, {0.15710, 0.06657, 0.78407}};
static const double adobe[3][3] = {{0.60974, 0.31111, 0.01947}, {0.20528, 0.62567, 0.06087}, {0.14919, 0.06322, 0.74457}};
static const double rec2020[3][3] = {{0.67346, 0.27904, -0.00193}, {0.16568, 0.67535, 0.02998}, {0.12506, 0.04561, 0.79685}};

struct writer { uint8_t bytes[1024]; size_t n; };
static void put32(struct writer *w, uint32_t v) {
    for (int s = 24; s >= 0; s -= 8) w->bytes[w->n++] = (uint8_t)(v >> s);
}
static void put_tag(struct writer *w, const char *tag) { memcpy(w->bytes + w->n, tag, 4); w->n += 4; }
static void put_fixed(struct writer *w, double v) { put32(w, (uint32_t)(int32_t)lround(v * 65536)); }

static size_t put_xyz(struct writer *w, const double *v) {
    size_t at = w->n;
    put_tag(w, "XYZ ");
    put32(w, 0);
    for (int i = 0; i < 3; i++) put_fixed(w, v[i]);
    return at;
}
static size_t put_text(struct writer *w, const char *text) {
    size_t at = w->n, n = strlen(text);
    put_tag(w, "mluc");
    put32(w, 0);
    put32(w, 1);
    put32(w, 12);
    put_tag(w, "enUS");
    put32(w, (uint32_t)n * 2);
    put32(w, 28);
    for (size_t i = 0; i < n; i++) {
        w->bytes[w->n++] = 0;
        w->bytes[w->n++] = (uint8_t)text[i];
    }
    while (w->n & 3) w->bytes[w->n++] = 0;
    return at;
}
/* The sRGB curve, or a plain power (1 for the linear spaces). */
static size_t put_curve(struct writer *w, double gamma) {
    size_t at = w->n;
    put_tag(w, "para");
    put32(w, 0);
    put32(w, gamma > 0 ? 0 : 3u << 16);
    if (gamma > 0) put_fixed(w, gamma);
    else {
        static const double k[] = {2.4, 1 / 1.055, 0.055 / 1.055, 1 / 12.92, 0.04045};
        for (int i = 0; i < 5; i++) put_fixed(w, k[i]);
    }
    return at;
}

static bool space_name(const struct cg_colorspace *s, char *out, size_t size) {
    out[0] = 0;
    Boolean (*get)(const void *, char *, CFIndex, uint32_t) = dx_registry_lookup("_CFStringGetCString");
    return s->name && get && get(s->name, out, (CFIndex)size, 0x08000100);
}

static struct cf_data *d_CGColorSpaceCopyICCData(const struct cg_colorspace *s) {
    if (!s) return NULL;
    char name[96];
    space_name(s, name, sizeof name);
    bool gray = s->model == CG_GRAY, linear = strstr(name, "Linear") != NULL;
    const double(*m)[3] = strstr(name, "P3") ? p3 : strstr(name, "Adobe") ? adobe : strstr(name, "2020") ? rec2020 : srgb;
    double gamma = linear ? 1 : strstr(name, "Adobe") || strstr(name, "Gamma2_2") ? 2.2 : 0;
    static const double d50[] = {0.96420, 1, 0.82491};

    struct writer w = {.n = 0};
    put32(&w, 0); /* the size, below */
    put32(&w, 0);
    put32(&w, 0x04300000);
    put_tag(&w, "mntr");
    put_tag(&w, gray ? "GRAY" : "RGB ");
    put_tag(&w, "XYZ ");
    put32(&w, 2026u << 16 | 1); /* 1 January, noon */
    put32(&w, 1u << 16 | 12);
    put32(&w, 0);
    put_tag(&w, "acsp");
    put_tag(&w, "APPL");
    w.n = 68;
    for (int i = 0; i < 3; i++) put_fixed(&w, d50[i]);
    w.n = 128;

    struct { const char *tag; size_t at, end; } tags[9];
    int count = gray ? 4 : 9;
    w.n = 132 + (size_t)count * 12;
    int t = 0;
#define TAG_AT(name, write) (tags[t].tag = name, tags[t].at = (write), tags[t].end = w.n, t++)
    TAG_AT("desc", put_text(&w, name[0] ? strncmp(name, "kCGColorSpace", 13) ? name : name + 13 : gray ? "Generic Gray" : "Generic RGB"));
    TAG_AT("cprt", put_text(&w, "Public domain"));
    TAG_AT("wtpt", put_xyz(&w, d50));
    if (gray) TAG_AT("kTRC", put_curve(&w, gamma));
    else {
        TAG_AT("rXYZ", put_xyz(&w, m[0]));
        TAG_AT("gXYZ", put_xyz(&w, m[1]));
        TAG_AT("bXYZ", put_xyz(&w, m[2]));
        TAG_AT("rTRC", put_curve(&w, gamma));
        TAG_AT("gTRC", put_curve(&w, gamma));
        TAG_AT("bTRC", put_curve(&w, gamma));
    }
    size_t size = w.n;
    w.n = 128;
    put32(&w, (uint32_t)count);
    for (int i = 0; i < count; i++) {
        put_tag(&w, tags[i].tag);
        put32(&w, (uint32_t)tags[i].at);
        put32(&w, (uint32_t)(tags[i].end - tags[i].at));
    }
    w.n = 0;
    put32(&w, (uint32_t)size);
    return d_CFDataCreate(NULL, w.bytes, (CFIndex)size);
}
DX_FN(CGColorSpaceCopyICCData);
DX_EXPORT("_CGColorSpaceCopyICCProfile", d_CGColorSpaceCopyICCData);

static uint32_t get32(const uint8_t *p) { return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3]; }

static struct cg_colorspace *d_CGColorSpaceCreateWithICCData(const struct cf_data *data) {
    const uint8_t *p = data ? d_CFDataGetBytePtr(data) : NULL;
    size_t n = data ? (size_t)d_CFDataGetLength(data) : 0;
    if (n < 132 || memcmp(p + 36, "acsp", 4)) return NULL;
    if (!memcmp(p + 16, "GRAY", 4)) return cg_retain(cg_space_gray());
    if (memcmp(p + 16, "RGB ", 4)) return NULL;
    uint32_t count = get32(p + 128);
    for (uint32_t i = 0; i < count && 132 + 12 * ((size_t)i + 1) <= n; i++) {
        const uint8_t *tag = p + 132 + 12 * (size_t)i;
        size_t at = get32(tag + 4);
        if (memcmp(tag, "rXYZ", 4) || at > n || n - at < 20) continue;
        double x = (int32_t)get32(p + at + 8) / 65536.0;
        if (fabs(x - p3[0][0]) < 0.01) return d_CGColorSpaceCreateWithName(d_kCGColorSpaceDisplayP3);
        if (fabs(x - srgb[0][0]) < 0.01) return d_CGColorSpaceCreateWithName(d_kCGColorSpaceSRGB);
    }
    return cg_retain(cg_space_rgb());
}
DX_FN(CGColorSpaceCreateWithICCData);
DX_EXPORT("_CGColorSpaceCreateWithICCProfile", d_CGColorSpaceCreateWithICCData);

/* The profile's space if it has as many components as the caller counts, or
 * the alternate one. */
static struct cg_colorspace *d_CGColorSpaceCreateICCBased(size_t components, const CGFloat *range, const struct cg_provider *profile,
                                                          struct cg_colorspace *alternate) {
    struct cf_data *data = profile ? d_CFDataCreate(NULL, profile->bytes, (CFIndex)profile->length) : NULL;
    struct cg_colorspace *s = data ? d_CGColorSpaceCreateWithICCData(data) : NULL;
    cg_release(data);
    if (s && (size_t)s->components == components) return s;
    cg_release(s);
    return alternate && (size_t)alternate->components == components ? cg_retain(alternate) : NULL;
}
DX_FN(CGColorSpaceCreateICCBased);

/* What recreates the space: its name, or its profile. */
static const void *d_CGColorSpaceCopyPropertyList(const struct cg_colorspace *s) {
    if (!s) return NULL;
    return s->name ? cg_retain(s->name) : (const void *)d_CGColorSpaceCopyICCData(s);
}
DX_FN(CGColorSpaceCopyPropertyList);
static struct cg_colorspace *d_CGColorSpaceCreateWithPropertyList(const void *plist) {
    if (!plist) return NULL;
    unsigned long (*type)(const void *) = dx_registry_lookup("_CFGetTypeID");
    unsigned long (*data_type)(void) = dx_registry_lookup("_CFDataGetTypeID");
    return type && data_type && type(plist) == data_type() ? d_CGColorSpaceCreateWithICCData(plist) : d_CGColorSpaceCreateWithName(plist);
}
DX_FN(CGColorSpaceCreateWithPropertyList);
