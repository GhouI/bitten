/* Shared by font.c, descriptor.c, collection.c and constants.c. */
#ifndef BITTEN_FONT_H
#define BITTEN_FONT_H
#include "ct.h"

#define CT_TRACE(...) do { if (ct_debug < 0) ct_debug = getenv("BITTEN_CT_DEBUG") != NULL; \
                           if (ct_debug) fprintf(stderr, "coretext: " __VA_ARGS__); } while (0)

enum { TRAIT_ITALIC = 1 << 0, TRAIT_BOLD = 1 << 1, TRAIT_MONO = 1 << 10 };

struct ct_desc {
    struct cf_object base;
    Ref attributes;                 /* CFDictionary */
    struct ttf *face;               /* of a font made from data, which no name finds */
};

struct ct_collection {
    struct cf_object base;
    Ref descriptors;                /* CFArray */
};

/* font.c */
extern int ct_debug;
int ct_apple_index(const char *name);
Ref ct_reported_style(const struct ct_font *f);
Ref d_CTFontCopyPostScriptName(const struct ct_font *f);
Ref d_CTFontCopyFamilyName(const struct ct_font *f);
Ref d_CTFontCopyFullName(const struct ct_font *f);
Ref ct_number(double v);
Ref ct_make_dict(const void **keys, const void **values, CFIndex n);
Ref ct_make_array(const void **values, CFIndex n);
Ref ct_tag_number(uint32_t tag);
/* The face with the axes in a dictionary, by CoreText's identifiers or
 * CoreGraphics's names, at its values, and that dictionary for a face. */
struct ttf *ct_face_varied(struct ttf *face, Ref values, bool names);
Ref ct_variation(const struct ttf *face, bool names);
Ref ct_variation_axes(const struct ttf *face, bool names);
Ref d_CTFontCopyTraits(const struct ct_font *f);
Ref d_CTFontCopyAttribute(const struct ct_font *f, Ref key);

/* constants.c */
Ref ct_konst(const char *s);
bool ct_cstring(Ref s, char *out, size_t size);

/* descriptor.c */
struct ct_desc *ct_desc_new(Ref attributes);
Ref d_CTFontDescriptorCopyAttribute(const struct ct_desc *d, Ref key);
struct ct_desc *ct_face_desc(struct ttf *face, Ref url);
bool ct_face_matches(const struct ttf *face, const struct ct_desc *d);
Ref ct_matching_faces(const struct ct_desc *const *descs, CFIndex n);
Ref ct_apple_stand_in(const struct ct_desc *d);
Ref d_CTFontDescriptorCreateMatchingFontDescriptors(const struct ct_desc *d, Ref mandatory);

/* the keys in constants.c */
extern const void *d_kCTFontVariationAxesAttribute, *d_kCTFontVariationAttribute, *d_kCTFontVariationAxisIdentifierKey,
    *d_kCTFontVariationAxisMinimumValueKey, *d_kCTFontVariationAxisMaximumValueKey, *d_kCTFontVariationAxisDefaultValueKey,
    *d_kCTFontVariationAxisNameKey, *d_kCTFontVariationAxisHiddenKey, *d_kCGFontVariationAxisName, *d_kCGFontVariationAxisMinValue,
    *d_kCGFontVariationAxisMaxValue, *d_kCGFontVariationAxisDefaultValue;
extern const void *d_kCTFontManagerRegisteredFontsChangedNotification, *d_kCTFontDisplayNameAttribute,
    *d_kCTFontFamilyNameAttribute,
    *d_kCTFontFamilyNameKey,
    *d_kCTFontFormatAttribute,
    *d_kCTFontFullNameKey,
    *d_kCTFontNameAttribute,
    *d_kCTFontPostScriptNameKey,
    *d_kCTFontSizeAttribute,
    *d_kCTFontSlantTrait,
    *d_kCTFontStyleNameAttribute,
    *d_kCTFontStyleNameKey,
    *d_kCTFontSubFamilyNameKey,
    *d_kCTFontSymbolicTrait,
    *d_kCTFontTraitsAttribute,
    *d_kCTFontURLAttribute,
    *d_kCTFontUniqueNameKey,
    *d_kCTFontWeightTrait,
    *d_kCTFontWidthTrait;

#endif
