/* The font manager: which font files are registered, and registering more.
 * A file is found by matching from then on, and its faces are not found any
 * more once it is unregistered. Everything counts for this process only:
 * wider scopes are kept as what the program asked for. */
#include <pthread.h>
#include <strings.h>
#include <sys/stat.h>
#include <unistd.h>

#include "dx_objc.h"
#include "font.h"

enum {
    ERR_NOT_FOUND = 101, ERR_PERMISSIONS, ERR_FORMAT, ERR_DATA, ERR_REGISTERED,
    ERR_NOT_REGISTERED = 201, ERR_IN_USE, ERR_SYSTEM,
    ERR_FAILED = 301, ERR_ENTITLEMENT, ERR_INFO,
};
enum { SCOPE_NONE, SCOPE_PROCESS, SCOPE_USER, SCOPE_SESSION };

static const void *d_kCTFontManagerErrorDomain, *d_kCTFontManagerErrorFontURLsKey;
DX_EXPORT("_kCTFontManagerErrorDomain", &d_kCTFontManagerErrorDomain);
DX_EXPORT("_kCTFontManagerErrorFontURLsKey", &d_kCTFontManagerErrorFontURLsKey);
__attribute__((constructor(120))) static void constants(void) {
    d_kCTFontManagerErrorDomain = ct_konst("com.apple.CoreText.CTFontManagerErrorDomain");
    d_kCTFontManagerErrorFontURLsKey = ct_konst("CTFontManagerErrorFontURLs");
}

static struct registered { char *path; uint32_t scope; struct registered *next; } *all;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static struct registered **find(const char *path) {
    struct registered **at = &all;
    while (*at && strcmp((*at)->path, path)) at = &(*at)->next;
    return at;
}
static bool path_of(Ref url, char *path, size_t size) {
    return url && CALL(Boolean, CFURLGetFileSystemRepresentation, (Ref, Boolean, uint8_t *, CFIndex))(url, 1, (uint8_t *)path, (CFIndex)size);
}
static uint32_t scope_of(const char *path) {
    pthread_mutex_lock(&lock);
    struct registered *r = *find(path);
    uint32_t scope = r ? r->scope : ct_has_file(path) ? SCOPE_USER : SCOPE_NONE;   /* one the machine has */
    pthread_mutex_unlock(&lock);
    return scope;
}

static int add(const char *path, uint32_t scope) {
    if (access(path, F_OK)) return ERR_NOT_FOUND;
    if (access(path, R_OK)) return ERR_PERMISSIONS;
    pthread_mutex_lock(&lock);
    struct registered **at = find(path);
    int why = *at ? ERR_REGISTERED : 0;
    if (!why && !ct_register_file(path)) why = ERR_FORMAT;
    if (!why && !(*at = calloc(1, sizeof **at))) why = ERR_FAILED;
    if (!why) {
        (*at)->path = strdup(path);
        (*at)->scope = scope;
    }
    pthread_mutex_unlock(&lock);
    return why;
}
static int drop(const char *path) {
    pthread_mutex_lock(&lock);
    struct registered **at = find(path), *r = *at;
    int why = r ? 0 : ct_has_file(path) ? ERR_SYSTEM : ERR_NOT_REGISTERED;
    if (r) {
        *at = r->next;
        ct_unregister_file(path);
        free(r->path);
        free(r);
    }
    pthread_mutex_unlock(&lock);
    return why;
}

/* Only a program with Foundation can listen. */
static void changed(void) {
    dx_class center = dx_objc_lookup_class("NSNotificationCenter");
    void *(*send)(void *, dx_sel, ...) = dx_registry_lookup("_objc_msgSend");
    if (center && send)
        ((void (*)(void *, dx_sel, Ref, void *))send)(((void *(*)(void *, dx_sel))send)(center, dx_sel_register("defaultCenter")),
            dx_sel_register("postNotificationName:object:"), d_kCTFontManagerRegisteredFontsChangedNotification, NULL);
}

static Ref error_for(int code, Ref url) {
    const void *one[] = {url};
    Ref urls = ct_make_array(one, url ? 1 : 0);
    const void *keys[] = {d_kCTFontManagerErrorFontURLsKey}, *values[] = {urls};
    Ref info = ct_make_dict(keys, values, 1);
    Ref e = CALL(Ref, CFErrorCreate, (Ref, Ref, CFIndex, Ref))(NULL, d_kCTFontManagerErrorDomain, code, info);
    cg_release(info);
    cg_release(urls);
    return e;
}

/* One file in or out; what went wrong, or 0. */
static int one_file(Ref url, uint32_t scope, bool in) {
    char path[1024];
    if (!path_of(url, path, sizeof path)) return ERR_NOT_FOUND;
    return in ? add(path, scope) : drop(path);
}
static bool one(Ref url, uint32_t scope, bool in, Ref *error) {
    int why = one_file(url, scope, in);
    if (error) *error = why ? error_for(why, url) : NULL;
    if (!why) changed();
    return !why;
}
static bool d_CTFontManagerRegisterFontsForURL(Ref url, uint32_t scope, Ref *error) { return one(url, scope, true, error); }
DX_FN(CTFontManagerRegisterFontsForURL);
static bool d_CTFontManagerUnregisterFontsForURL(Ref url, uint32_t scope, Ref *error) { return one(url, scope, false, error); }
DX_FN(CTFontManagerUnregisterFontsForURL);

/* Many files, and an error for each that failed. */
static Ref many(Ref urls, uint32_t scope, bool in) {
    CFIndex n = urls ? d_CFArrayGetCount(urls) : 0, failed = 0;
    const void **errors = calloc((size_t)n + 1, sizeof *errors);
    for (CFIndex i = 0; errors && i < n; i++) {
        Ref url = d_CFArrayGetValueAtIndex(urls, i);
        int why = one_file(url, scope, in);
        if (why) errors[failed++] = error_for(why, url);
    }
    Ref list = ct_make_array(errors, failed);
    for (CFIndex i = 0; i < failed; i++) cg_release(errors[i]);
    free(errors);
    if (failed < n) changed();
    return list;
}
static bool in_order(Ref urls, uint32_t scope, bool in, Ref *errors) {
    Ref list = many(urls, scope, in);
    bool ok = !d_CFArrayGetCount(list);
    if (errors) *errors = ok ? NULL : cg_retain(list);
    cg_release(list);
    return ok;
}
static bool d_CTFontManagerRegisterFontsForURLs(Ref urls, uint32_t scope, Ref *errors) { return in_order(urls, scope, true, errors); }
DX_FN(CTFontManagerRegisterFontsForURLs);
static bool d_CTFontManagerUnregisterFontsForURLs(Ref urls, uint32_t scope, Ref *errors) { return in_order(urls, scope, false, errors); }
DX_FN(CTFontManagerUnregisterFontsForURLs);

struct handler { void *isa; int flags, reserved; bool (*invoke)(struct handler *, Ref errors, bool done); };
static void tell(Ref list, struct handler *handler) {
    if (handler) handler->invoke(handler, list, true);
    cg_release(list);
}
static void d_CTFontManagerRegisterFontURLs(Ref urls, uint32_t scope, bool enabled, struct handler *handler) { tell(many(urls, scope, true), handler); }
DX_FN(CTFontManagerRegisterFontURLs);
static void d_CTFontManagerUnregisterFontURLs(Ref urls, uint32_t scope, struct handler *handler) { tell(many(urls, scope, false), handler); }
DX_FN(CTFontManagerUnregisterFontURLs);

/* Descriptors stand for the files they name. */
static Ref urls_of(Ref descriptors) {
    CFIndex n = descriptors ? d_CFArrayGetCount(descriptors) : 0, k = 0;
    const void **urls = calloc((size_t)n + 1, sizeof *urls);
    for (CFIndex i = 0; urls && i < n; i++) {
        Ref url = d_CTFontDescriptorCopyAttribute(d_CFArrayGetValueAtIndex(descriptors, i), d_kCTFontURLAttribute);
        bool seen = !url;
        for (CFIndex j = 0; j < k && !seen; j++) seen = d_CFEqual(urls[j], url);
        if (!seen) urls[k++] = url;
        else if (url) cg_release(url);
    }
    Ref list = ct_make_array(urls, k);
    for (CFIndex i = 0; i < k; i++) cg_release(urls[i]);
    free(urls);
    return list;
}
static void descriptors_in_or_out(Ref descriptors, uint32_t scope, bool in, struct handler *handler) {
    Ref urls = urls_of(descriptors);
    tell(many(urls, scope, in), handler);
    cg_release(urls);
}
static void d_CTFontManagerRegisterFontDescriptors(Ref descriptors, uint32_t scope, bool enabled, struct handler *handler) {
    descriptors_in_or_out(descriptors, scope, true, handler);
}
DX_FN(CTFontManagerRegisterFontDescriptors);
static void d_CTFontManagerUnregisterFontDescriptors(Ref descriptors, uint32_t scope, struct handler *handler) {
    descriptors_in_or_out(descriptors, scope, false, handler);
}
DX_FN(CTFontManagerUnregisterFontDescriptors);

static Ref d_CTFontManagerCopyRegisteredFontDescriptors(uint32_t scope, bool enabled) {
    const void *found[256];
    CFIndex n = 0;
    pthread_mutex_lock(&lock);
    for (struct registered *r = all; r && n < 256; r = r->next) {
        if (r->scope != scope) continue;
        struct ttf *face = ct_register_file(r->path);
        Ref url = CALL(Ref, CFURLCreateFromFileSystemRepresentation, (Ref, const uint8_t *, CFIndex, Boolean))
            (NULL, (const uint8_t *)r->path, (CFIndex)strlen(r->path), 0);
        if (face) found[n++] = ct_face_desc(face, url);
        cg_release(url);
    }
    pthread_mutex_unlock(&lock);
    Ref list = ct_make_array(found, n);
    while (n) cg_release(found[--n]);
    return list;
}
DX_FN(CTFontManagerCopyRegisteredFontDescriptors);

static uint32_t d_CTFontManagerGetScopeForURL(Ref url) {
    char path[1024];
    return path_of(url, path, sizeof path) ? scope_of(path) : SCOPE_NONE;
}
DX_FN(CTFontManagerGetScopeForURL);
static bool d_CTFontManagerIsSupportedFont(Ref url) {
    char path[1024];
    struct ttf *face = path_of(url, path, sizeof path) ? ttf_open(path, 0) : NULL;
    if (face) ttf_close(face);
    return face != NULL;
}
DX_FN(CTFontManagerIsSupportedFont);

static CFIndex d_CTFontManagerCompareFontFamilyNames(const void *a, const void *b, void *context) {
    return CALL(CFIndex, CFStringCompare, (Ref, Ref, unsigned long))(a, b, 1 | 32 | 512 /* case, localized, forced order */);
}
DX_FN(CTFontManagerCompareFontFamilyNames);
