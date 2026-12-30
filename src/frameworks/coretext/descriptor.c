/* CTFontDescriptor, and finding the installed face that matches one. */
#include <string.h>

#include "font.h"

static void desc_destroy(void *o) { cg_release(((struct ct_desc *)o)->attributes); }
static Boolean desc_equal(const void *a, const void *b) {
    return d_CFEqual(((const struct ct_desc *)a)->attributes, ((const struct ct_desc *)b)->attributes);
}
static const struct cf_ops desc_ops = {desc_destroy, desc_equal, NULL, NULL};

struct ct_desc *ct_desc_new(Ref attributes) {
    struct ct_desc *d = cf_alloc(NULL, sizeof *d, CF_CT_DESCRIPTOR, &desc_ops);
    if (!d) return NULL;
    d->attributes = attributes ? CALL(Ref, CFDictionaryCreateCopy, (Ref, Ref))(NULL, attributes) : ct_make_dict(NULL, NULL, 0);
    return d;
}

static struct ct_desc *d_CTFontDescriptorCreateWithAttributes(Ref attributes) { return ct_desc_new(attributes); }
DX_FN(CTFontDescriptorCreateWithAttributes);

static struct ct_desc *d_CTFontDescriptorCreateWithNameAndSize(Ref name, CGFloat size) {
    Ref sz = ct_number(size);
    const void *keys[] = {d_kCTFontNameAttribute, d_kCTFontSizeAttribute}, *vals[] = {name, sz};
    Ref dict = ct_make_dict(keys, vals, name ? 2 : 0);
    struct ct_desc *d = ct_desc_new(dict);
    cg_release(dict);
    cg_release(sz);
    return d;
}
DX_FN(CTFontDescriptorCreateWithNameAndSize);

/* What the descriptor does not say is asked of the font it stands for. */
static struct ct_font *d_CTFontCreateWithFontDescriptor(const struct ct_desc *d, CGFloat size, const CGAffineTransform *m);
Ref d_CTFontDescriptorCopyAttribute(const struct ct_desc *d, Ref key) {
    if (!d || !key) return NULL;
    Ref v = d_CFDictionaryGetValue(d->attributes, key);
    if (v) return cg_retain(v);
    bool names_font = d_CFDictionaryGetValue(d->attributes, d_kCTFontNameAttribute) ||
                      d_CFDictionaryGetValue(d->attributes, d_kCTFontFamilyNameAttribute) ||
                      d_CFDictionaryGetValue(d->attributes, d_kCTFontURLAttribute);
    if (!names_font || d_CFEqual(key, d_kCTFontSizeAttribute)) return NULL;
    struct ct_font *f = d_CTFontCreateWithFontDescriptor(d, 0, NULL);
    v = f ? d_CTFontCopyAttribute(f, key) : NULL;
    if (f) cg_release(f);
    return v;
}
DX_FN(CTFontDescriptorCopyAttribute);

static Ref d_CTFontDescriptorCopyAttributes(const struct ct_desc *d) { return d ? cg_retain(d->attributes) : NULL; }
DX_FN(CTFontDescriptorCopyAttributes);

static struct ct_desc *d_CTFontDescriptorCreateCopyWithAttributes(const struct ct_desc *d, Ref attributes) {
    if (!d) return NULL;
    Ref m = CALL(Ref, CFDictionaryCreateMutableCopy, (Ref, CFIndex, Ref))(NULL, 0, d->attributes);
    CFIndex n = attributes ? CALL(CFIndex, CFDictionaryGetCount, (Ref))(attributes) : 0;
    const void **k = malloc((size_t)(n ? n : 1) * sizeof *k), **v = malloc((size_t)(n ? n : 1) * sizeof *v);
    if (k && v && n) {
        CALL(void, CFDictionaryGetKeysAndValues, (Ref, const void **, const void **))(attributes, k, v);
        for (CFIndex i = 0; i < n; i++) CALL(void, CFDictionarySetValue, (Ref, Ref, Ref))(m, k[i], v[i]);
    }
    free(k);
    free(v);
    struct ct_desc *r = ct_desc_new(m);
    if (r) r->face = d->face;
    cg_release(m);
    return r;
}
DX_FN(CTFontDescriptorCreateCopyWithAttributes);

/* The same with some traits set or cleared; NULL when the family has no
 * such face. */
static struct ct_font *d_CTFontCreateWithFontDescriptor(const struct ct_desc *d, CGFloat size, const CGAffineTransform *m);
static struct ct_desc *d_CTFontCopyFontDescriptor(const struct ct_font *f);
static struct ct_desc *d_CTFontDescriptorCreateCopyWithSymbolicTraits(const struct ct_desc *d, uint32_t value, uint32_t mask) {
    struct ct_font *f = d ? d_CTFontCreateWithFontDescriptor(d, 0, NULL) : NULL;
    struct ct_font *g = f ? CALL(struct ct_font *, CTFontCreateCopyWithSymbolicTraits, (Ref, CGFloat, const CGAffineTransform *, uint32_t, uint32_t))
                                (f, 0, NULL, value, mask) : NULL;
    uint32_t got = g ? CALL(uint32_t, CTFontGetSymbolicTraits, (Ref))(g) : 0;
    struct ct_desc *r = g && !((got ^ value) & mask & (TRAIT_BOLD | TRAIT_ITALIC | TRAIT_MONO)) ? d_CTFontCopyFontDescriptor(g) : NULL;
    if (f) cg_release(f);
    if (g) cg_release(g);
    return r;
}
DX_FN(CTFontDescriptorCreateCopyWithSymbolicTraits);

/* ---- matching against the installed faces ---- */

static double number_value(Ref n, double fallback) {
    double v = fallback;
    if (n) CALL(Boolean, CFNumberGetValue, (Ref, CFIndex, void *))(n, 13, &v);
    return v;
}

static struct ct_font *d_CTFontCreateWithFontDescriptor(const struct ct_desc *d, CGFloat size, const CGAffineTransform *m);

/* A descriptor for an installed face: its names, style, traits and file. */
struct ct_desc *ct_face_desc(struct ttf *face, Ref url) {
    Ref own = NULL;
    if (!url && face->path)
    {
        Ref path = ct_cfstring(face->path);
        url = own = CALL(Ref, CFURLCreateWithFileSystemPath, (Ref, Ref, CFIndex, Boolean))(NULL, path, 0, 0);
        cg_release(path);
    }
    Ref name = ct_cfstring(face->postscript[0] ? face->postscript : face->full), family = ct_cfstring(face->family);
    Ref style = ct_cfstring(face->style[0] ? face->style : "Regular"), full = ct_cfstring(face->full[0] ? face->full : face->family);
    /* the face's traits, as a font made from it reports them */
    struct ct_font *f = ct_font_new(face, 12, NULL, NULL);
    Ref traits = f ? d_CTFontCopyTraits(f) : NULL;
    const void *keys[6] = {d_kCTFontNameAttribute, d_kCTFontFamilyNameAttribute, d_kCTFontStyleNameAttribute,
                           d_kCTFontDisplayNameAttribute};
    const void *vals[6] = {name, family, style, full};
    CFIndex n = 4;
    if (url) { keys[n] = d_kCTFontURLAttribute; vals[n++] = url; }
    if (traits) { keys[n] = d_kCTFontTraitsAttribute; vals[n++] = traits; }
    Ref dict = ct_make_dict(keys, vals, n);
    struct ct_desc *d = ct_desc_new(dict);
    cg_release(dict); cg_release(name); cg_release(family); cg_release(style); cg_release(full);
    if (f) cg_release(f);
    if (traits) cg_release(traits);
    if (own) cg_release(own);
    return d;
}

static bool same(Ref s, const char *v) {
    char a[256] = "";
    ct_cstring(s, a, sizeof a);
    return !strcasecmp(a, v);
}
/* Whether an installed face has every attribute the descriptor gives that
 * fonts can be told apart by: name (PostScript or full), family, style,
 * symbolic traits (bold, italic, monospace) and file. Other attributes
 * (size, matrix, features...) do not choose faces. */
bool ct_face_matches(const struct ttf *face, const struct ct_desc *d) {
    Ref v;
    if ((v = d_CFDictionaryGetValue(d->attributes, d_kCTFontNameAttribute)) &&
        !same(v, face->postscript) && !same(v, face->full))
        return false;
    if ((v = d_CFDictionaryGetValue(d->attributes, d_kCTFontFamilyNameAttribute)) && !same(v, face->family)) return false;
    if ((v = d_CFDictionaryGetValue(d->attributes, d_kCTFontStyleNameAttribute)) &&
        !same(v, face->style[0] ? face->style : "Regular"))
        return false;
    if ((v = d_CFDictionaryGetValue(d->attributes, d_kCTFontTraitsAttribute))) {
        uint32_t sym = (uint32_t)number_value(d_CFDictionaryGetValue(v, d_kCTFontSymbolicTrait), 0);
        if ((sym & TRAIT_MONO) && !face->monospace) return false;
        if ((sym & TRAIT_BOLD) && face->weight < 600) return false;
        if ((sym & TRAIT_ITALIC) && !face->italic) return false;
    }
    if ((v = d_CFDictionaryGetValue(d->attributes, d_kCTFontURLAttribute))) {
        char path[1024];
        if (!CALL(Boolean, CFURLGetFileSystemRepresentation, (Ref, Boolean, uint8_t *, CFIndex))(v, 1, (uint8_t *)path, sizeof path) ||
            !face->path || strcmp(path, face->path))
            return false;
    }
    return true;
}
/* families alphabetically, then lighter before bolder, upright before italic */
static int face_order(const void *pa, const void *pb) {
    const struct ttf *a = *(struct ttf *const *)pa, *b = *(struct ttf *const *)pb;
    int c = strcasecmp(a->family, b->family);
    if (c) return c;
    if (a->weight != b->weight) return a->weight - b->weight;
    if (a->italic != b->italic) return a->italic - b->italic;
    return strcmp(a->postscript, b->postscript);
}
/* Descriptors for the installed faces matching any of `descs` (all faces
 * when there are none), sorted; each face once. */
Ref ct_matching_faces(const struct ct_desc *const *descs, CFIndex n) {
    int count = ct_face_count();
    struct ttf **hits = calloc((size_t)(count ? count : 1), sizeof *hits);
    int nhits = 0;
    for (int i = 0; i < count; i++) {
        struct ttf *face = ct_face_at(i);
        if (!face) continue;
        bool ok = n == 0;
        for (CFIndex k = 0; k < n && !ok; k++) ok = descs[k] && ct_face_matches(face, descs[k]);
        if (ok) hits[nhits++] = face;
    }
    qsort(hits, (size_t)nhits, sizeof *hits, face_order);
    /* one face per PostScript name, as on a Mac (a font installed in two
     * font directories counts once) */
    int kept = 0;
    for (int i = 0; i < nhits; i++) {
        bool dup = false;
        for (int j = 0; j < kept && !dup; j++)
            dup = hits[i]->postscript[0] && !strcmp(hits[j]->postscript, hits[i]->postscript);
        if (!dup) hits[kept++] = hits[i];
    }
    nhits = kept;
    const void **out = calloc((size_t)(nhits ? nhits : 1), sizeof *out);
    for (int i = 0; i < nhits; i++) out[i] = ct_face_desc(hits[i], NULL);
    Ref arr = ct_make_array(out, nhits);
    for (int i = 0; i < nhits; i++) cg_release(out[i]);
    free(out);
    free(hits);
    return arr;
}

/* A stand-in face described as the Apple font it stands for: the Apple
 * names (Menlo-Bold, "Menlo Bold"), the face's style and traits. */
static struct ct_desc *stand_in_desc(struct ttf *face, Ref apple_name) {
    struct ct_font *f = ct_font_new(face, 12, NULL, apple_name);
    if (!f) return NULL;
    Ref ps = d_CTFontCopyPostScriptName(f), fam = d_CTFontCopyFamilyName(f), full = d_CTFontCopyFullName(f);
    Ref style = ct_reported_style(f), traits = d_CTFontCopyTraits(f);
    const void *keys[] = {d_kCTFontNameAttribute, d_kCTFontFamilyNameAttribute, d_kCTFontStyleNameAttribute,
                          d_kCTFontDisplayNameAttribute, d_kCTFontTraitsAttribute};
    const void *vals[] = {ps, fam, style, full, traits};
    Ref dict = ct_make_dict(keys, vals, traits ? 5 : 4);
    struct ct_desc *r = ct_desc_new(dict);
    cg_release(dict); cg_release(ps); cg_release(fam); cg_release(full); cg_release(style);
    if (traits) cg_release(traits);
    cg_release(f);
    return r;
}

/* An Apple font asked for (fonts.c maps it to an open family): by name,
 * its stand-in face; by family, every face of the stand-in family, as a
 * Mac lists Menlo's Regular, Bold, Italic and Bold Italic. All under the
 * Apple font's names. */
Ref ct_apple_stand_in(const struct ct_desc *d) {
    char a[256] = "", b[256] = "";
    ct_cstring(d_CFDictionaryGetValue(d->attributes, d_kCTFontNameAttribute), a, sizeof a);
    ct_cstring(d_CFDictionaryGetValue(d->attributes, d_kCTFontFamilyNameAttribute), b, sizeof b);
    const char *want = a[0] ? a : b;
    if (!want[0] || ct_apple_index(want) < 0) return NULL;
    struct ttf *base = ct_face_for_name(want);
    if (!base) return NULL;
    Ref apple = ct_cfstring(want);
    struct ttf **faces = NULL;
    int n = 0;
    if (a[0]) {
        /* a name: the face it picks (Menlo-Bold: the bold face) */
        struct ct_font *f = d_CTFontCreateWithFontDescriptor(d, 12, NULL);
        if (f) {
            faces = malloc(sizeof *faces);
            faces[n++] = f->face;
            cg_release(f);
        }
    } else {
        int count = ct_face_count();
        faces = calloc((size_t)(count ? count : 1), sizeof *faces);
        for (int i = 0; i < count; i++) {
            struct ttf *face = ct_face_at(i);
            if (!face || strcasecmp(face->family, base->family)) continue;
            bool dup = false;
            for (int j = 0; j < n && !dup; j++) dup = !strcmp(faces[j]->postscript, face->postscript);
            if (!dup) faces[n++] = face;
        }
        qsort(faces, (size_t)n, sizeof *faces, face_order);
    }
    const void **out = calloc((size_t)(n ? n : 1), sizeof *out);
    int k = 0;
    for (int i = 0; i < n; i++)
        if ((out[k] = stand_in_desc(faces[i], apple))) k++;
    Ref arr = k ? ct_make_array(out, k) : NULL;
    for (int i = 0; i < k; i++) cg_release(out[i]);
    free(out);
    free(faces);
    cg_release(apple);
    return arr;
}

/* The installed faces a descriptor matches (a family gives all its faces;
 * an Apple font its stand-in, under the Apple names), or NULL when none. */
Ref d_CTFontDescriptorCreateMatchingFontDescriptors(const struct ct_desc *d, Ref mandatory) {
    if (!d) return NULL;
    const struct ct_desc *one[] = {d};
    Ref arr = ct_matching_faces(one, 1);
    CT_TRACE("matching -> %ld faces\n", (long)d_CFArrayGetCount(arr));
    if (d_CFArrayGetCount(arr) > 0) return arr;
    cg_release(arr);
    if (d_CFDictionaryGetValue(d->attributes, d_kCTFontURLAttribute)) {
        /* a file not registered yet: itself */
        const void *self[] = {d};
        return ct_make_array(self, 1);
    }
    return ct_apple_stand_in(d);
}
DX_FN(CTFontDescriptorCreateMatchingFontDescriptors);

static struct ct_desc *d_CTFontDescriptorCreateMatchingFontDescriptor(const struct ct_desc *d, Ref mandatory) {
    return d ? cg_retain(d) : NULL;
}
DX_FN(CTFontDescriptorCreateMatchingFontDescriptor);
CF_TYPE_ID(CTFontDescriptor, CF_CT_DESCRIPTOR);

static struct ct_font *d_CTFontCreateWithFontDescriptor(const struct ct_desc *d, CGFloat size, const CGAffineTransform *m) {
    char name[256] = "";
    Ref nm = d ? d_CFDictionaryGetValue(d->attributes, d_kCTFontNameAttribute) : NULL;
    if (!nm && d) nm = d_CFDictionaryGetValue(d->attributes, d_kCTFontFamilyNameAttribute);
    ct_cstring(nm, name, sizeof name);
    struct ttf *face = d ? d->face : NULL;
    Ref variation = d ? d_CFDictionaryGetValue(d->attributes, d_kCTFontVariationAttribute) : NULL;
    if (face) return ct_font_new(ct_face_varied(face, variation, false), size > 0 ? size : number_value(d_CFDictionaryGetValue(d->attributes, d_kCTFontSizeAttribute), 12), m, nm);
    Ref url = d ? d_CFDictionaryGetValue(d->attributes, d_kCTFontURLAttribute) : NULL;
    if (url) {
        char path[1024];
        if (CALL(Boolean, CFURLGetFileSystemRepresentation, (Ref, Boolean, uint8_t *, CFIndex))(url, 1, (uint8_t *)path, sizeof path))
            face = ct_register_file(path);
    }
    if (!face) face = ct_face_for_name(name);
    /* Traits in the descriptor pick a weight or slant of the family. */
    Ref traits = d ? d_CFDictionaryGetValue(d->attributes, d_kCTFontTraitsAttribute) : NULL;
    if (traits && face) {
        uint32_t sym = (uint32_t)number_value(d_CFDictionaryGetValue(traits, d_kCTFontSymbolicTrait), 0);
        Ref wt = d_CFDictionaryGetValue(traits, d_kCTFontWeightTrait);
        int weight = face->weight;
        if (wt) {
            double t = number_value(wt, 0);
            weight = t >= 0.56 ? 800 : t >= 0.4 ? 700 : t >= 0.3 ? 600 : t >= 0.2 ? 500 : t > -0.3 ? 400 : t > -0.5 ? 300 : 200;
        } else if (sym & TRAIT_BOLD) weight = 700;
        face = ct_face_variant(face, weight, (sym & TRAIT_ITALIC) != 0 || face->italic);
    }
    if (size <= 0 && d) size = number_value(d_CFDictionaryGetValue(d->attributes, d_kCTFontSizeAttribute), 12);
    return ct_font_new(ct_face_varied(face, variation, false), size, m, nm);
}
DX_FN(CTFontCreateWithFontDescriptor);
static struct ct_desc *d_CTFontDescriptorCreateCopyWithVariation(const struct ct_desc *d, Ref axis, CGFloat value) {
    if (!d || !axis) return NULL;
    Ref was = d_CFDictionaryGetValue(d->attributes, d_kCTFontVariationAttribute), number = ct_number(value);
    Ref values = was ? CALL(Ref, CFDictionaryCreateMutableCopy, (Ref, CFIndex, Ref))(NULL, 0, was) : ct_make_dict(&axis, &number, 1);
    if (was) CALL(void, CFDictionarySetValue, (Ref, Ref, Ref))(values, axis, number);
    Ref attributes = ct_make_dict(&d_kCTFontVariationAttribute, &values, 1);
    struct ct_desc *r = d_CTFontDescriptorCreateCopyWithAttributes(d, attributes);
    cg_release(number); cg_release(values); cg_release(attributes);
    return r;
}
DX_FN(CTFontDescriptorCreateCopyWithVariation);

static struct ct_desc *d_CTFontCopyFontDescriptor(const struct ct_font *f) {
    if (!f) return NULL;
    Ref name = d_CTFontCopyPostScriptName(f), family = d_CTFontCopyFamilyName(f), size = ct_number(f->size);
    Ref style = ct_reported_style(f);
    const void *keys[] = {d_kCTFontNameAttribute, d_kCTFontFamilyNameAttribute, d_kCTFontSizeAttribute,
                          d_kCTFontStyleNameAttribute, d_kCTFontVariationAttribute};
    Ref variation = f->face->base ? ct_variation(f->face, false) : NULL;
    const void *vals[] = {name, family, size, style, variation};
    Ref dict = ct_make_dict(keys, vals, variation ? 5 : 4);
    struct ct_desc *d = ct_desc_new(dict);
    if (d && !f->face->path) d->face = f->face; /* no name finds it */
    if (variation) cg_release(variation);
    cg_release(dict); cg_release(name); cg_release(family); cg_release(size); cg_release(style);
    return d;
}
DX_FN(CTFontCopyFontDescriptor);

/* Fallback fonts for any language: the families fonts.c falls back on. */
static Ref d_CTFontCopyDefaultCascadeListForLanguages(const struct ct_font *f, Ref languages) {
    static const char *const names[] = {"DejaVu Sans", "Noto Sans", "FreeSans", "Droid Sans Fallback"};
    const void *descs[4];
    CFIndex n = 0;
    for (int i = 0; i < 4; i++) {
        struct ttf *face = ct_face_for_name(names[i]);
        if (face && !strcasecmp(face->family, names[i])) descs[n++] = ct_face_desc(face, NULL);
    }
    Ref a = ct_make_array(descs, n);
    for (CFIndex i = 0; i < n; i++) cg_release(descs[i]);
    return a;
}
DX_FN(CTFontCopyDefaultCascadeListForLanguages);

static struct ct_font *d_CTFontCreateWithFontDescriptor(const struct ct_desc *d, CGFloat size, const CGAffineTransform *m);
