/* The Component Manager. The components there are are the audio units
 * (coreaudio/audio_unit.c), which it numbers and describes alike; a unit
 * opened either way is the same unit. */
#include <string.h>

#include "carbon.h"

enum { invalidComponentID = -3000 };
struct description { uint32_t type, subtype, maker, flags, mask; };
#define AUDIO(result, name, params) ((result (*) params)dx_registry_lookup("_AudioComponent" name))

static void *d_FindNextComponent(void *after, const struct description *wanted) { return AUDIO(void *, "FindNext", (void *, const void *))(after, wanted); }
DX_FN(FindNextComponent);
static long d_CountComponents(const struct description *wanted) { return AUDIO(uint32_t, "Count", (const void *))(wanted); }
DX_FN(CountComponents);

/* Its name is a Pascal string; it has no text about itself and no icon. */
static OSErr d_GetComponentInfo(void *component, struct description *out, struct handle *name, struct handle *info, struct handle *icon) {
    void (*resize)(struct handle *, long) = dx_registry_lookup("_SetHandleSize");
    if (!component) return invalidComponentID;
    if (out) AUDIO(int32_t, "GetDescription", (void *, void *))(component, out);
    if (name) {
        struct cf_string *s = NULL;
        char text[256] = "";
        AUDIO(int32_t, "CopyName", (void *, struct cf_string **))(component, &s);
        if (s) d_CFStringGetCString(s, text, sizeof text, CF_MAC_ROMAN), d_CFRelease(s);
        resize(name, (long)strlen(text) + 1);
        name->block[0] = (char)strlen(text);
        memcpy(name->block + 1, text, strlen(text));
    }
    if (info) resize(info, 0);
    if (icon) resize(icon, 0);
    return noErr;
}
DX_FN(GetComponentInfo);
static OSErr d_OpenAComponent(void *component, void **out) {
    if (out) *out = NULL;
    if (!component || !out) return component ? paramErr : invalidComponentID;
    return AUDIO(int32_t, "InstanceNew", (void *, void **))(component, out) ? memFullErr : noErr;
}
DX_FN(OpenAComponent);
static void *d_OpenComponent(void *component) {
    void *made = NULL;
    d_OpenAComponent(component, &made);
    return made;
}
DX_FN(OpenComponent);
static void *d_OpenDefaultComponent(uint32_t type, uint32_t subtype) {
    return d_OpenComponent(d_FindNextComponent(NULL, &(struct description){type, subtype, 0, 0, 0}));
}
DX_FN(OpenDefaultComponent);
static OSErr d_CloseComponent(void *instance) {
    return !instance || AUDIO(int32_t, "InstanceDispose", (void *))(instance) ? invalidComponentID : noErr;
}
DX_FN(CloseComponent);
