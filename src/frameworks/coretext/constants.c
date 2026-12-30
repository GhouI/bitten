/* CoreText's string constants. */

#include "font.h"

Ref ct_cfstring(const char *s) {
    return CALL(Ref, CFStringCreateWithCString, (Ref, const char *, uint32_t))(NULL, s ? s : "", UTF8);
}

Ref ct_konst(const char *s) { return CALL(Ref, __CFStringMakeConstantString, (const char *))(s); }

bool ct_cstring(Ref s, char *out, size_t size) {
    out[0] = 0;
    return s && CALL(Boolean, CFStringGetCString, (Ref, char *, CFIndex, uint32_t))(s, out, (CFIndex)size, UTF8);
}

#define KEY(name) const void *d_##name; DX_EXPORT("_" #name, &d_##name)
KEY(kCTFontAttributeName);
KEY(kCTVerticalFormsAttributeName);
KEY(kCTTypesetterOptionForcedEmbeddingLevel);
KEY(kCTForegroundColorAttributeName);
KEY(kCTForegroundColorFromContextAttributeName);
KEY(kCTKernAttributeName);
KEY(kCTLanguageAttributeName);
KEY(kCTParagraphStyleAttributeName);
KEY(kCTUnderlineStyleAttributeName);
KEY(kCTUnderlineColorAttributeName);
KEY(kCTStrokeWidthAttributeName);
KEY(kCTStrokeColorAttributeName);
KEY(kCTLigatureAttributeName);
KEY(kCTBaselineOffsetAttributeName);
KEY(kCTFontNameAttribute);
KEY(kCTFontFormatAttribute);
KEY(kCTFontVariationAxesAttribute);
KEY(kCTFontManagerRegisteredFontsChangedNotification);
KEY(kCTFontDisplayNameAttribute);
KEY(kCTFontFamilyNameAttribute);
KEY(kCTFontStyleNameAttribute);
KEY(kCTFontTraitsAttribute);
KEY(kCTFontSizeAttribute);
KEY(kCTFontMatrixAttribute);
KEY(kCTFontURLAttribute);
KEY(kCTFontCascadeListAttribute);
KEY(kCTFontCharacterSetAttribute);
KEY(kCTFontLanguagesAttribute);
KEY(kCTFontFeatureSettingsAttribute);
KEY(kCTFontFeaturesAttribute);
KEY(kCTFontVariationAttribute);
KEY(kCTFontOpticalSizeAttribute);
KEY(kCTFontFixedAdvanceAttribute);
KEY(kCTFontEnabledAttribute);
KEY(kCTFontCollectionRemoveDuplicatesOption);
KEY(kCTFontSymbolicTrait);
KEY(kCTFontWeightTrait);
KEY(kCTFontWidthTrait);
KEY(kCTFontSlantTrait);
KEY(kCTFontCopyrightNameKey);
KEY(kCTFontFamilyNameKey);
KEY(kCTFontSubFamilyNameKey);
KEY(kCTFontStyleNameKey);
KEY(kCTFontUniqueNameKey);
KEY(kCTFontFullNameKey);
KEY(kCTFontVersionNameKey);
KEY(kCTFontPostScriptNameKey);
KEY(kCTFontOpenTypeFeatureTag);
KEY(kCTFontOpenTypeFeatureValue);
KEY(kCTFontFeatureTypeIdentifierKey);
KEY(kCTFontFeatureSelectorIdentifierKey);
KEY(kCTFontVariationAxisIdentifierKey);
KEY(kCTFontVariationAxisMinimumValueKey);
KEY(kCTFontVariationAxisMaximumValueKey);
KEY(kCTFontVariationAxisDefaultValueKey);
KEY(kCTFontVariationAxisNameKey);
KEY(kCTFontVariationAxisHiddenKey);
KEY(kCGFontVariationAxisName);
KEY(kCGFontVariationAxisMinValue);
KEY(kCGFontVariationAxisMaxValue);
KEY(kCGFontVariationAxisDefaultValue);
Ref ct_ns_color_attribute;

/* The string values of Apple's frameworks; NSFontAttributeName is the same
 * string as kCTFontAttributeName ("NSFont"). */
__attribute__((constructor)) static void ct_keys(void) {
#define SET(n, v) d_##n = ct_konst(v)
    SET(kCTFontAttributeName, "NSFont");
    SET(kCTLanguageAttributeName, "NSLanguage");
    SET(kCTForegroundColorAttributeName, "CTForegroundColor");
    SET(kCTForegroundColorFromContextAttributeName, "CTForegroundColorFromContext");
    SET(kCTKernAttributeName, "NSKern");
    SET(kCTParagraphStyleAttributeName, "NSParagraphStyle");
    SET(kCTUnderlineStyleAttributeName, "NSUnderline");
    SET(kCTUnderlineColorAttributeName, "NSUnderlineColor");
    SET(kCTStrokeWidthAttributeName, "NSStrokeWidth");
    SET(kCTStrokeColorAttributeName, "NSStrokeColor");
    SET(kCTLigatureAttributeName, "NSLigature");
    SET(kCTBaselineOffsetAttributeName, "CTBaselineOffset");
    SET(kCTFontNameAttribute, "NSFontNameAttribute");
    SET(kCTFontFormatAttribute, "NSCTFontFormatAttribute");
    SET(kCTFontVariationAxesAttribute, "NSCTFontVariationAxesAttribute");
    SET(kCTFontManagerRegisteredFontsChangedNotification, "CTFontManagerFontChangedNotification");
    SET(kCTFontDisplayNameAttribute, "NSFontVisibleNameAttribute");
    SET(kCTFontFamilyNameAttribute, "NSFontFamilyAttribute");
    SET(kCTFontStyleNameAttribute, "NSFontFaceAttribute");
    SET(kCTFontTraitsAttribute, "NSCTFontTraitsAttribute");
    SET(kCTFontSizeAttribute, "NSFontSizeAttribute");
    SET(kCTFontMatrixAttribute, "NSFontMatrixAttribute");
    SET(kCTFontURLAttribute, "NSCTFontFileURLAttribute");
    SET(kCTFontCascadeListAttribute, "NSCTFontCascadeListAttribute");
    SET(kCTFontCharacterSetAttribute, "NSCTFontCharacterSetAttribute");
    SET(kCTFontLanguagesAttribute, "NSCTFontLanguagesAttribute");
    SET(kCTFontFeatureSettingsAttribute, "NSCTFontFeatureSettingsAttribute");
    SET(kCTFontFeaturesAttribute, "NSCTFontFeaturesAttribute");
    SET(kCTFontVariationAttribute, "NSCTFontVariationAttribute");
    SET(kCTFontOpticalSizeAttribute, "NSCTFontOpticalSizeAttribute");
    SET(kCTFontFixedAdvanceAttribute, "NSFontFixedAdvanceAttribute");
    SET(kCTFontEnabledAttribute, "NSCTFontEnabledAttribute");
    SET(kCTFontCollectionRemoveDuplicatesOption, "CTFontCollectionRemoveDuplicates");
    SET(kCTFontSymbolicTrait, "NSCTFontSymbolicTrait");
    SET(kCTFontWeightTrait, "NSCTFontWeightTrait");
    SET(kCTFontWidthTrait, "NSCTFontProportionTrait");
    SET(kCTFontSlantTrait, "NSCTFontSlantTrait");
    SET(kCTFontCopyrightNameKey, "CTFontCopyrightName");
    SET(kCTFontFamilyNameKey, "CTFontFamilyName");
    SET(kCTFontSubFamilyNameKey, "CTFontSubFamilyName");
    SET(kCTFontStyleNameKey, "CTFontSubFamilyName");
    SET(kCTFontUniqueNameKey, "CTFontUniqueName");
    SET(kCTFontFullNameKey, "CTFontFullName");
    SET(kCTFontVersionNameKey, "CTFontVersionName");
    SET(kCTFontPostScriptNameKey, "CTFontPostScriptName");
    SET(kCTFontOpenTypeFeatureTag, "CTFeatureOpenTypeTag");
    SET(kCTFontOpenTypeFeatureValue, "CTFeatureOpenTypeValue");
    SET(kCTFontFeatureTypeIdentifierKey, "CTFeatureTypeIdentifier");
    SET(kCTFontFeatureSelectorIdentifierKey, "CTFeatureSelectorIdentifier");
    SET(kCTFontVariationAxisIdentifierKey, "NSCTVariationAxisIdentifier");
    SET(kCTFontVariationAxisMinimumValueKey, "NSCTVariationAxisMinimumValue");
    SET(kCTFontVariationAxisMaximumValueKey, "NSCTVariationAxisMaximumValue");
    SET(kCTFontVariationAxisDefaultValueKey, "NSCTVariationAxisDefaultValue");
    SET(kCTFontVariationAxisNameKey, "NSCTVariationAxisName");
    SET(kCTFontVariationAxisHiddenKey, "NSCTVariationAxisHidden");
    SET(kCGFontVariationAxisName, "kCGFontVariationAxisName");
    SET(kCGFontVariationAxisMinValue, "kCGFontVariationAxisMinValue");
    SET(kCGFontVariationAxisMaxValue, "kCGFontVariationAxisMaxValue");
    SET(kCGFontVariationAxisDefaultValue, "kCGFontVariationAxisDefaultValue");
#undef SET
    ct_ns_color_attribute = ct_konst("NSColor");
}
