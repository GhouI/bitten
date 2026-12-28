/* CTFontCollection and CTFontManager. */
#include <string.h>

#include "font.h"

static void collection_destroy(void *o) { cg_release(((struct ct_collection *)o)->descriptors); }
static const struct cf_ops collection_ops = {collection_destroy, NULL, NULL, NULL};

static struct ct_collection *d_CTFontCollectionCreateWithFontDescriptors(Ref descriptors, Ref options) {
    struct ct_collection *c = cf_alloc(NULL, sizeof *c, CF_CT_COLLECTION, &collection_ops);
    if (!c) return NULL;
    c->descriptors = descriptors ? cg_retain(descriptors) : ct_make_array(NULL, 0);
    return c;
}
DX_FN(CTFontCollectionCreateWithFontDescriptors);

/* Every installed face, and the stand-ins for the fonts every Mac has:
 * programs look those up in the list, and some do not start without them. */
static Ref everything(void) {
    static const char *const macs[] = {"Andale Mono", "Courier", "Courier New", "Geneva", "Helvetica", "Helvetica Neue",
                                       "Lucida Grande", "Menlo", "Monaco", "Times", "Times New Roman"};
    Ref faces = ct_matching_faces(NULL, 0);
    Ref all = CALL(Ref, CFArrayCreateMutableCopy, (Ref, CFIndex, Ref))(NULL, 0, faces);
    cg_release(faces);
    for (size_t i = 0; i < sizeof macs / sizeof *macs; i++) {
        bool installed = false;
        for (int k = 0; k < ct_face_count() && !installed; k++) {
            struct ttf *face = ct_face_at(k);
            installed = face && !strcasecmp(face->family, macs[i]);
        }
        if (installed) continue;
        Ref name = ct_cfstring(macs[i]);
        const void *keys[] = {d_kCTFontFamilyNameAttribute}, *vals[] = {name};
        Ref dict = ct_make_dict(keys, vals, 1);
        struct ct_desc *family = ct_desc_new(dict);
        Ref stand_ins = ct_apple_stand_in(family);
        for (CFIndex k = 0; stand_ins && k < d_CFArrayGetCount(stand_ins); k++)
            CALL(void, CFArrayAppendValue, (Ref, const void *))(all, d_CFArrayGetValueAtIndex(stand_ins, k));
        if (stand_ins) cg_release(stand_ins);
        cg_release(family);
        cg_release(dict);
        cg_release(name);
    }
    return all;
}

/* The installed faces matching any of the collection's descriptors (all
 * of them for an empty collection), plus the stand-ins for Apple fonts the
 * descriptors name; NULL when nothing matches. */
static Ref d_CTFontCollectionCreateMatchingFontDescriptors(const struct ct_collection *c) {
    if (!c) return NULL;
    CFIndex n = d_CFArrayGetCount(c->descriptors);
    const struct ct_desc **descs = calloc((size_t)(n ? n : 1), sizeof *descs);
    for (CFIndex i = 0; i < n; i++) descs[i] = d_CFArrayGetValueAtIndex(c->descriptors, i);
    Ref arr = n ? ct_matching_faces(descs, n) : everything();
    for (CFIndex i = 0; i < n; i++) {
        bool hit = false;
        for (int k = 0; k < ct_face_count() && !hit; k++) {
            struct ttf *face = ct_face_at(k);
            hit = face && ct_face_matches(face, descs[i]);
        }
        Ref extra = hit ? NULL : ct_apple_stand_in(descs[i]);
        if (extra) {
            Ref merged = CALL(Ref, CFArrayCreateMutableCopy, (Ref, CFIndex, Ref))(NULL, 0, arr);
            for (CFIndex k = 0; k < d_CFArrayGetCount(extra); k++)
                CALL(void, CFArrayAppendValue, (Ref, const void *))(merged, d_CFArrayGetValueAtIndex(extra, k));
            cg_release(arr);
            cg_release(extra);
            arr = merged;
        }
    }
    free(descs);
    if (!d_CFArrayGetCount(arr)) {
        cg_release(arr);
        return NULL;
    }
    return arr;
}
DX_FN(CTFontCollectionCreateMatchingFontDescriptors);

static struct ct_collection *d_CTFontCollectionCreateFromAvailableFonts(Ref options) {
    return d_CTFontCollectionCreateWithFontDescriptors(NULL, options);
}
DX_FN(CTFontCollectionCreateFromAvailableFonts);

/* Every family, or PostScript name, sorted, each once. */
static int name_order(const void *a, const void *b) { return strcasecmp(*(char *const *)a, *(char *const *)b); }
static Ref available_names(bool families) {
    Ref all = everything();
    CFIndex count = d_CFArrayGetCount(all), n = 0, kept = 0;
    char **names = calloc((size_t)(count ? count : 1), sizeof *names);
    const void **out = calloc((size_t)(count ? count : 1), sizeof *out);
    for (CFIndex i = 0; i < count; i++) {
        const struct ct_desc *d = d_CFArrayGetValueAtIndex(all, i);
        char name[256] = "";
        ct_cstring(d_CFDictionaryGetValue(d->attributes, families ? d_kCTFontFamilyNameAttribute : d_kCTFontNameAttribute), name, sizeof name);
        if (name[0] && (names[n] = strdup(name))) n++;
    }
    qsort(names, (size_t)n, sizeof *names, name_order);
    for (CFIndex i = 0; i < n; i++)
        if (!i || strcmp(names[i], names[i - 1])) out[kept++] = ct_cfstring(names[i]);
    Ref arr = ct_make_array(out, kept);
    for (CFIndex i = 0; i < kept; i++) cg_release(out[i]);
    for (CFIndex i = 0; i < n; i++) free(names[i]);
    free(names);
    free(out);
    cg_release(all);
    return arr;
}
static Ref d_CTFontManagerCopyAvailableFontFamilyNames(void) { return available_names(true); }
DX_FN(CTFontManagerCopyAvailableFontFamilyNames);
static Ref d_CTFontManagerCopyAvailablePostScriptNames(void) { return available_names(false); }
DX_FN(CTFontManagerCopyAvailablePostScriptNames);
CF_TYPE_ID(CTFontCollection, CF_CT_COLLECTION);

/* The faces in a font file (the target app ships one in its bundle). */
static Ref d_CTFontManagerCreateFontDescriptorsFromURL(Ref url) {
    char path[1024];
    if (!url || !CALL(Boolean, CFURLGetFileSystemRepresentation, (Ref, Boolean, uint8_t *, CFIndex))(url, 1, (uint8_t *)path, sizeof path))
        return NULL;
    struct ttf *face = ct_register_file(path);
    CT_TRACE("descriptors from %s -> %s", path, face ? face->family : "(none)");
    if (!face) return NULL;
    struct ct_desc *d = ct_face_desc(face, url);
    const void *one[] = {d};
    Ref a = ct_make_array(one, 1);
    cg_release(d);
    return a;
}
DX_FN(CTFontManagerCreateFontDescriptorsFromURL);

static bool d_CTFontManagerRegisterFontsForURL(Ref url, uint32_t scope, Ref *error) {
    Ref a = d_CTFontManagerCreateFontDescriptorsFromURL(url);
    if (a) cg_release(a);
    return a != NULL;
}
DX_FN(CTFontManagerRegisterFontsForURL);

/* A font that lives in memory only (a web font). Its face stays: fonts made
 * from the descriptor point at it. */
static struct ct_desc *d_CTFontManagerCreateFontDescriptorFromData(Ref data) {
    if (!data) return NULL;
    struct ttf *face = ttf_open_data(CALL(const uint8_t *, CFDataGetBytePtr, (Ref))(data),
                                     (size_t)CALL(CFIndex, CFDataGetLength, (Ref))(data), 0);
    if (!face) return NULL;
    struct ct_desc *d = ct_face_desc(face, NULL);
    if (d) d->face = face;
    return d;
}
DX_FN(CTFontManagerCreateFontDescriptorFromData);
static Ref d_CTFontManagerCreateFontDescriptorsFromData(Ref data) {
    struct ct_desc *d = d_CTFontManagerCreateFontDescriptorFromData(data);
    const void *one[] = {d};
    Ref a = ct_make_array(one, d ? 1 : 0);
    if (d) cg_release(d);
    return a;
}
DX_FN(CTFontManagerCreateFontDescriptorsFromData);
