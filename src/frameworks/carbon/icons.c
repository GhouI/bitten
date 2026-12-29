/* Icon Services: the system's icons by type code, as NSWorkspace draws them.
 * No program registers icons of its own here. */
#include <stdlib.h>

#include "carbon.h"
#include "dx_objc.h"

enum { noSuchIconErr = -2580 };
struct rect { double x, y, w, h; };
struct icon { int refs; void *image; };               /* a CGImage */

static void *send(const void *target, const char *selector, const void *a, const void *b, const void *c) {
    void *(*call)(const void *, dx_sel, const void *, const void *, const void *) = dx_registry_lookup("_objc_msgSend");
    return target ? call(target, dx_sel_register(selector), a, b, c) : NULL;
}
static OSErr d_GetIconRef(int16_t volume, uint32_t creator, uint32_t type, struct icon **out) {
    static const struct { uint32_t code; const char *type; } known[] = {
        {CODE('d', 'o', 'c', 'u'), "public.data"}, {CODE('f', 'l', 'd', 'r'), "public.folder"}, {CODE('o', 'f', 'l', 'd'), "public.folder"},
        {CODE('A', 'P', 'P', 'L'), "com.apple.application"}, {CODE('h', 'd', 's', 'k'), "public.volume"}};
    if (!out) return paramErr;
    *out = NULL;
    const char *name = NULL;
    for (size_t i = 0; creator == CODE('m', 'a', 'c', 's') && i < sizeof known / sizeof *known; i++) if (known[i].code == type) name = known[i].type;
    if (!name) return noSuchIconErr;
    void *image = send(send(dx_objc_lookup_class("NSWorkspace"), "sharedWorkspace", NULL, NULL, NULL), "iconForFileType:", d___CFStringMakeConstantString(name), NULL, NULL);
    struct rect large = {0, 0, 128, 128};
    void *picture = send(image, "CGImageForProposedRect:context:hints:", &large, NULL, NULL);
    struct icon *made = picture ? malloc(sizeof *made) : NULL;
    if (!made) return noSuchIconErr;                   /* or there is no AppKit to draw it */
    *made = (struct icon){1, (void *)d_CFRetain(picture)};
    *out = made;
    return noErr;
}
DX_FN(GetIconRef);
static OSErr d_AcquireIconRef(struct icon *icon) {
    if (icon) __atomic_add_fetch(&icon->refs, 1, __ATOMIC_RELAXED);
    return icon ? noErr : paramErr;
}
DX_FN(AcquireIconRef);
static OSErr d_ReleaseIconRef(struct icon *icon) {
    if (!icon) return paramErr;
    if (__atomic_sub_fetch(&icon->refs, 1, __ATOMIC_ACQ_REL)) return noErr;
    d_CFRelease(icon->image);
    free(icon);
    return noErr;
}
DX_FN(ReleaseIconRef);

/* Icons are square: one that is aligned keeps so, in the middle or at the
 * sides asked for; one that is not fills the rectangle. */
static OSStatus d_PlotIconRefInContext(void *context, const struct rect *into, uint16_t align, uint16_t transform, const uint16_t *label, uint32_t flags, const struct icon *icon) {
    void (*draw)(void *, struct rect, void *) = dx_registry_lookup("_CGContextDrawImage");
    void (*alpha)(void *, double) = dx_registry_lookup("_CGContextSetAlpha");
    void (*save)(void *) = dx_registry_lookup("_CGContextSaveGState"), (*restore)(void *) = dx_registry_lookup("_CGContextRestoreGState");
    if (!context || !into || !icon) return paramErr;
    if (flags & 2) return noErr;                       /* kPlotIconRefNoImage */
    struct rect r = *into;
    uint32_t up = align & 3, across = align >> 2 & 3;  /* each: none, middle, top or left, bottom or right */
    double side = r.w < r.h ? r.w : r.h;
    if (align) {
        r = (struct rect){across == 2 ? into->x : across == 3 ? into->x + into->w - side : into->x + (into->w - side) / 2,
                          up == 3 ? into->y : up == 2 ? into->y + into->h - side : into->y + (into->h - side) / 2, side, side};
    }
    save(context);
    if ((transform & 0xff) == 1 /* kTransformDisabled */) alpha(context, 0.5);
    draw(context, r, icon->image);
    restore(context);
    return noErr;
}
DX_FN(PlotIconRefInContext);
