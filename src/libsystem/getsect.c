/* Looking up sections of loaded images: getsectiondata, getsegmentdata,
 * getsectdata, getsectbyname, getsegbyname. */
#include <string.h>

#include "dx.h"
#include "macho.h"

static const struct segment_command_64 *segment(const struct mach_header_64 *mh, const char *name) {
    const char *p = (const char *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++) {
        const struct load_command *lc = (const void *)p;
        const struct segment_command_64 *sc = (const void *)p;
        if (lc->cmd == LC_SEGMENT_64 && !strncmp(sc->segname, name, 16)) return sc;
        p += lc->cmdsize;
    }
    return NULL;
}
static const struct section_64 *section(const struct mach_header_64 *mh, const char *seg, const char *sect) {
    const struct segment_command_64 *sc = segment(mh, seg);
    const struct section_64 *s = sc ? (const void *)(sc + 1) : NULL;
    for (uint32_t i = 0; sc && i < sc->nsects; i++)
        if (!strncmp(s[i].sectname, sect, 16)) return &s[i];
    return NULL;
}
static uintptr_t slide(const struct mach_header_64 *mh) {
    const struct segment_command_64 *text = segment(mh, "__TEXT");
    return text ? (uintptr_t)mh - text->vmaddr : 0;
}

static void *d_getsectiondata(const struct mach_header_64 *mh, const char *seg, const char *sect, unsigned long *size) {
    const struct section_64 *s = section(mh, seg, sect);
    if (size) *size = s ? s->size : 0;
    return s ? (void *)(s->addr + slide(mh)) : NULL;
}
DX_FN(getsectiondata);
static void *d_getsegmentdata(const struct mach_header_64 *mh, const char *seg, unsigned long *size) {
    const struct segment_command_64 *sc = segment(mh, seg);
    if (size) *size = sc ? sc->vmsize : 0;
    return sc ? (void *)(sc->vmaddr + slide(mh)) : NULL;
}
DX_FN(getsegmentdata);
/* The older calls look in the main program and give linked addresses, which
 * callers slide themselves. */
static const struct section_64 *d_getsectbyname(const char *seg, const char *sect) {
    return section(dx_image_header(0), seg, sect);
}
DX_FN(getsectbyname);
static const struct segment_command_64 *d_getsegbyname(const char *seg) { return segment(dx_image_header(0), seg); }
DX_FN(getsegbyname);
static char *d_getsectdata(const char *seg, const char *sect, unsigned long *size) {
    const struct section_64 *s = d_getsectbyname(seg, sect);
    if (size) *size = s ? s->size : 0;
    return s ? (char *)s->addr : NULL;
}
DX_FN(getsectdata);
