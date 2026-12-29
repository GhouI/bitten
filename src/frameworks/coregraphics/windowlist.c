/* CoreGraphics: the list of windows, and pictures of them. Only this
 * program's own are known here, as the display was given them; other
 * programs' windows belong to the host, which does not show them. */
#include <string.h>
#include <unistd.h>

#include "../display/display.h"
#include "cg.h"

enum { ON_SCREEN = 1, ABOVE = 2, BELOW = 4, INCLUDING = 8 };                 /* CGWindowListOption */
enum { MINIATURIZED = 128 };                                                 /* bitten_display_set_style's flag */

#define KEYS(X)                                                                                                   \
    X(kCGWindowNumber) X(kCGWindowStoreType) X(kCGWindowLayer) X(kCGWindowBounds) X(kCGWindowSharingState)        \
    X(kCGWindowAlpha) X(kCGWindowOwnerPID) X(kCGWindowMemoryUsage) X(kCGWindowOwnerName) X(kCGWindowName)         \
    X(kCGWindowIsOnscreen) X(kCGWindowBackingLocationVideoMemory)
#define DECLARE(name) static const void *d_##name; DX_EXPORT("_" #name, &d_##name);
KEYS(DECLARE)
__attribute__((constructor)) static void window_keys(void) {
#define MAKE(name) d_##name = d___CFStringMakeConstantString(#name);
    KEYS(MAKE)
}

/* ---- which windows, front to back ---- */

struct found { const struct window *w[256]; size_t n; };
static bool shown(const struct window *w) { return !w->closed && w->rgba && !(w->flags & MINIATURIZED); }
static int front_first(const void *a, const void *b) {
    const struct window *x = *(const struct window *const *)a, *y = *(const struct window *const *)b;
    if (x->level != y->level) return x->level > y->level ? -1 : 1;
    return x->front != y->front ? (x->front > y->front ? -1 : 1) : x->id > y->id ? -1 : x->id < y->id;
}
/* With display_lock held, as long as the windows are looked at. */
static struct found every_window(bool on_screen) {
    struct found f = {.n = 0};
    for (const struct window *w = display_windows; w; w = w->next)
        if (!w->closed && w->rgba && (!on_screen || shown(w)) && f.n < 256) f.w[f.n++] = w;
    qsort(f.w, f.n, sizeof *f.w, front_first);
    return f;
}
static struct found chosen(uint32_t option, uint32_t window) {
    struct found all = every_window(option & (ON_SCREEN | ABOVE | BELOW)), f = {.n = 0};
    if (!(option & (ABOVE | BELOW | INCLUDING))) return all;
    size_t at = 0;
    while (at < all.n && all.w[at]->id != window) at++;
    for (size_t i = 0; i < all.n && at < all.n; i++)
        if ((option & ABOVE && i < at) || (option & BELOW && i > at) || (option & INCLUDING && i == at)) f.w[f.n++] = all.w[i];
    return f;
}
static struct found listed(const struct cf_array *ids) {
    struct found all = every_window(false), f = {.n = 0};
    CFIndex n = ids ? d_CFArrayGetCount(ids) : 0;
    for (size_t i = 0; i < all.n; i++)
        for (CFIndex k = 0; k < n; k++)
            if ((uint32_t)(uintptr_t)d_CFArrayGetValueAtIndex(ids, k) == all.w[i]->id) { f.w[f.n++] = all.w[i]; break; }
    return f;
}

/* ---- their descriptions ---- */

static const void *number(int64_t v) { return d_CFNumberCreate(NULL, 4 /* kCFNumberSInt64Type */, &v); }
static const void *describe(const struct window *w) {
    struct cf_dict *(*rect_dict)(CGRect) = dx_registry_lookup("_CGRectCreateDictionaryRepresentation");
    const char *(*program)(void) = dx_registry_lookup("_getprogname");
    const char *owner = program ? program() : NULL;
    double alpha = 1;
    const void *keys[12], *values[12];
    CFIndex n = 0;
#define PUT(key, value) (keys[n] = d_##key, values[n++] = (value))
    PUT(kCGWindowNumber, number(w->id));
    PUT(kCGWindowStoreType, number(1));
    PUT(kCGWindowLayer, number(w->level));
    PUT(kCGWindowBounds, rect_dict((CGRect){{w->x, w->y}, {w->width, w->height}}));
    PUT(kCGWindowSharingState, number(1));                                   /* others may read it */
    PUT(kCGWindowAlpha, d_CFNumberCreate(NULL, 13 /* kCFNumberDoubleType */, &alpha));
    PUT(kCGWindowOwnerPID, number(getpid()));
    PUT(kCGWindowMemoryUsage, number((int64_t)w->width * w->height * 4));
    PUT(kCGWindowOwnerName, d_CFStringCreateWithCString(NULL, owner ? owner : "", CF_UTF8));
    PUT(kCGWindowName, d_CFStringCreateWithCString(NULL, w->title, CF_UTF8));
    if (shown(w)) PUT(kCGWindowIsOnscreen, cg_retain(*(const void **)dx_registry_lookup("_kCFBooleanTrue")));
    const void *d = d_CFDictionaryCreate(NULL, keys, values, n, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    for (CFIndex i = 0; i < n; i++) cg_release(values[i]);
    return d;
}
static const void *descriptions(const struct found *f) {
    const void *each[256];
    for (size_t i = 0; i < f->n; i++) each[i] = describe(f->w[i]);
    const void *all = d_CFArrayCreate(NULL, each, (CFIndex)f->n, &d_kCFTypeArrayCallBacks);
    for (size_t i = 0; i < f->n; i++) cg_release(each[i]);
    return all;
}
static const void *d_CGWindowListCopyWindowInfo(uint32_t option, uint32_t window) {
    pthread_mutex_lock(&display_lock);
    struct found f = chosen(option, window);
    const void *all = descriptions(&f);
    pthread_mutex_unlock(&display_lock);
    return all;
}
DX_FN(CGWindowListCopyWindowInfo);
static const void *d_CGWindowListCreateDescriptionFromArray(const struct cf_array *ids) {
    pthread_mutex_lock(&display_lock);
    struct found f = listed(ids);
    const void *all = descriptions(&f);
    pthread_mutex_unlock(&display_lock);
    return all;
}
DX_FN(CGWindowListCreateDescriptionFromArray);
/* The array holds the numbers themselves, not objects. */
static const void *d_CGWindowListCreate(uint32_t option, uint32_t window) {
    const void *ids[256];
    pthread_mutex_lock(&display_lock);
    struct found f = chosen(option, window);
    for (size_t i = 0; i < f.n; i++) ids[i] = (const void *)(uintptr_t)f.w[i]->id;
    pthread_mutex_unlock(&display_lock);
    return d_CFArrayCreate(NULL, ids, (CFIndex)f.n, NULL);
}
DX_FN(CGWindowListCreate);

/* ---- their pictures ---- */

/* The windows laid over each other, back to front. Without bounds
 * (CGRectNull), as much as they cover. */
static struct cg_image *picture(CGRect bounds, const struct found *f) {
    if (isinf(bounds.origin.x)) {
        if (!f->n) return NULL;
        double x0 = INFINITY, y0 = INFINITY, x1 = -INFINITY, y1 = -INFINITY;
        for (size_t i = 0; i < f->n; i++) {
            const struct window *w = f->w[i];
            x0 = fmin(x0, w->x), y0 = fmin(y0, w->y), x1 = fmax(x1, w->x + (double)w->width), y1 = fmax(y1, w->y + (double)w->height);
        }
        bounds = (CGRect){{x0, y0}, {x1 - x0, y1 - y0}};
    }
    long left = (long)floor(bounds.origin.x), top = (long)floor(bounds.origin.y);
    double wide = ceil(bounds.origin.x + bounds.size.width) - (double)left, high = ceil(bounds.origin.y + bounds.size.height) - (double)top;
    if (!(wide >= 1 && high >= 1 && wide * high <= 1 << 28)) return NULL;
    long width = (long)wide, height = (long)high;
    uint8_t *rgba = calloc((size_t)(width * height), 4);
    if (!rgba) return NULL;
    for (size_t i = f->n; i--;) {
        const struct window *w = f->w[i];
        for (long y = 0; y < (long)w->height; y++) {
            long row = w->y + y - top;
            if (row < 0 || row >= height) continue;
            for (long x = 0; x < (long)w->width; x++) {
                long column = w->x + x - left;
                if (column < 0 || column >= width) continue;
                const uint8_t *from = w->rgba + (y * (long)w->width + x) * 4;
                uint8_t *to = rgba + (row * width + column) * 4;
                unsigned a = from[3];
                for (int k = 0; k < 4; k++) to[k] = (uint8_t)(((k < 3 ? from[k] * a : a * 255) + to[k] * (255 - a) + 127) / 255);
            }
        }
    }
    struct cg_image *image = cg_image_from_rgba(rgba, (size_t)width, (size_t)height);
    free(rgba);
    return image;
}
static struct cg_image *d_CGWindowListCreateImage(CGRect bounds, uint32_t option, uint32_t window, uint32_t options) {
    pthread_mutex_lock(&display_lock);
    struct found f = chosen(option, window);
    struct cg_image *image = picture(bounds, &f);
    pthread_mutex_unlock(&display_lock);
    return image;
}
DX_FN(CGWindowListCreateImage);
static struct cg_image *d_CGWindowListCreateImageFromArray(CGRect bounds, const struct cf_array *ids, uint32_t options) {
    pthread_mutex_lock(&display_lock);
    struct found f = listed(ids);
    struct cg_image *image = picture(bounds, &f);
    pthread_mutex_unlock(&display_lock);
    return image;
}
DX_FN(CGWindowListCreateImageFromArray);
