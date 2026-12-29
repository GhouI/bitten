/* The Text Encoding Converter and the locale string call, from Apple's
 * public documentation. A TextEncoding packs a base encoding (bits 0-15),
 * a variant of it (16-25) and a format (26-29); without the variant it is
 * a CFStringEncoding, and CFString does the converting. */
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "../corefoundation/cf.h"

#define CALL(ret, name, args)                                                  \
    ((ret(*) args)({                                                           \
        static void *call_sym_;                                                \
        if (!call_sym_) call_sym_ = dx_registry_lookup("_" #name);            \
        call_sym_;                                                             \
    }))

typedef int32_t OSStatus;
enum {
    noErr = 0, paramErr = -50, memFullErr = -108,
    kTECCorruptConverterErr = -8748, kTECNoConversionPathErr = -8749, kTECPartialCharErr = -8753,
    kTECUnmappableElementErr = -8754, kTextMalformedInputErr = -8739, kTECOutputBufferFullStatus = -8785,
    kLocalesBufferTooSmallErr = -30001,
};
#define BASE(e) ((e) & 0xffff)
#define VARIANT(e) ((e) >> 16 & 0x3ff)
#define FORMAT(e) ((e) >> 26 & 0xf)
#define WITHOUT_VARIANT(e) ((e) & 0xfc00ffffu)

static uint32_t d_CreateTextEncoding(uint32_t base, uint32_t variant, uint32_t format) {
    return (base & 0xffff) | (variant & 0x3ff) << 16 | (format & 0xf) << 26;
}
DX_FN(CreateTextEncoding);
static uint32_t d_GetTextEncodingBase(uint32_t e) { return BASE(e); }
DX_FN(GetTextEncodingBase);
static uint32_t d_GetTextEncodingVariant(uint32_t e) { return VARIANT(e); }
DX_FN(GetTextEncodingVariant);
static uint32_t d_GetTextEncodingFormat(uint32_t e) { return FORMAT(e); }
DX_FN(GetTextEncodingFormat);

/* The normalization form a variant of Unicode stands for, as a
 * CFStringNormalizationForm; -1 for text left as it is. */
static int form_of(uint32_t e) {
    if (BASE(e) < 0x100 || BASE(e) > 0x1ff) return -1;
    switch (VARIANT(e)) {
    case 2: case 8: return 0; /* canonical, or HFS+, decomposition: D */
    case 3: case 9: return 2; /* the composed ones: C */
    default: return -1;
    }
}

/* Whether CFString reads an encoding: U+0000 is zero bytes in all of them. */
static bool known(uint32_t e) {
    const void *s = CALL(const void *, CFStringCreateWithBytes, (const void *, const uint8_t *, CFIndex, uint32_t, Boolean))(
        NULL, (const uint8_t[4]){0}, 4, e, 0);
    if (s) d_CFRelease(s);
    return s != NULL;
}

struct converter {
    uint32_t in, out; /* as CFStringEncodings */
    int form;
};
static OSStatus d_TECCreateConverter(struct converter **out, uint32_t in_enc, uint32_t out_enc) {
    if (!out) return paramErr;
    *out = NULL;
    int form = form_of(out_enc) == form_of(in_enc) ? -1 : form_of(out_enc);
    if (!known(WITHOUT_VARIANT(in_enc)) || !known(WITHOUT_VARIANT(out_enc)) ||
        (form >= 0 && !dx_registry_lookup("_CFStringNormalize")))
        return kTECNoConversionPathErr;
    struct converter *c = malloc(sizeof *c);
    if (!c) return memFullErr;
    *c = (struct converter){WITHOUT_VARIANT(in_enc), WITHOUT_VARIANT(out_enc), form};
    *out = c;
    return noErr;
}
DX_FN(TECCreateConverter);
static OSStatus d_TECDisposeConverter(struct converter *c) {
    if (!c) return kTECCorruptConverterErr;
    free(c);
    return noErr;
}
DX_FN(TECDisposeConverter);

/* Whether bytes CFString would not read are the start of a character that
 * more input may complete, rather than ones no input can. */
static bool cut_off(uint32_t encoding, const uint8_t *b, CFIndex n) {
    if (BASE(encoding) == 0x100) {
        switch (FORMAT(encoding)) {
        case 2: { /* UTF-8 */
            CFIndex whole = b[0] >= 0xc2 && b[0] < 0xe0 ? 2 : b[0] >= 0xe0 && b[0] < 0xf0 ? 3 : b[0] >= 0xf0 && b[0] < 0xf5 ? 4 : 0;
            for (CFIndex i = 1; i < n; i++)
                if ((b[i] & 0xc0) != 0x80) return false;
            return n < whole;
        }
        case 0: case 4: case 5: /* UTF-16: half a unit, or the first of a pair */
            return n == 1 || (b[FORMAT(encoding) == 4 ? 0 : 1] & 0xfc) == 0xd8;
        default: return n < 4; /* UTF-32 */
        }
    }
    return b[0] > 0x80 && b[0] < 0xff;
}

/* Converts all of the input, or, when the output has no room for that,
 * nothing. A character cut off at the end of the input, or bytes there that
 * are no character, are left unread. */
static OSStatus d_TECConvertText(struct converter *c, const uint8_t *in, CFIndex in_len, CFIndex *in_read, uint8_t *out,
                                 CFIndex out_len, CFIndex *out_written) {
    if (!c) return kTECCorruptConverterErr;
    if ((!in && in_len) || !out || !in_read || !out_written || in_len < 0) return paramErr;
    *in_read = *out_written = 0;
    const void *s = NULL;
    CFIndex used = in_len;
    for (; used >= 0 && in_len - used < 4; used--)
        if ((s = CALL(const void *, CFStringCreateWithBytes, (const void *, const uint8_t *, CFIndex, uint32_t, Boolean))(
                 NULL, in, used, c->in, 0)))
            break;
    if (!s) return kTextMalformedInputErr;
    OSStatus rest = used == in_len ? noErr : cut_off(c->in, in + used, in_len - used) ? kTECPartialCharErr : kTextMalformedInputErr;
    if (!used && in_len) {
        d_CFRelease(s);
        return rest;
    }
    if (c->form >= 0) {
        void *m = CALL(void *, CFStringCreateMutableCopy, (const void *, CFIndex, const void *))(NULL, 0, s);
        d_CFRelease(s);
        if (!m) return memFullErr;
        CALL(void, CFStringNormalize, (void *, CFIndex))(m, c->form);
        s = m;
    }
    CFIndex n = CALL(CFIndex, CFStringGetLength, (const void *))(s), need = 0;
    CFIndex (*get)(const void *, CFRange, uint32_t, uint8_t, Boolean, uint8_t *, CFIndex, CFIndex *) =
        CALL(CFIndex, CFStringGetBytes, (const void *, CFRange, uint32_t, uint8_t, Boolean, uint8_t *, CFIndex, CFIndex *));
    OSStatus status = noErr;
    if (get(s, (CFRange){0, n}, c->out, 0, 0, NULL, 0, &need) != n) status = kTECUnmappableElementErr;
    else if (need > out_len) status = kTECOutputBufferFullStatus;
    else {
        get(s, (CFRange){0, n}, c->out, 0, 0, out, out_len, out_written);
        *in_read = used;
        status = rest;
    }
    d_CFRelease(s);
    return status;
}
DX_FN(TECConvertText);
/* Nothing is held back between calls. */
static OSStatus d_TECFlushText(struct converter *c, uint8_t *out, CFIndex out_len, CFIndex *out_written) {
    if (!c) return kTECCorruptConverterErr;
    if (out_written) *out_written = 0;
    return noErr;
}
DX_FN(TECFlushText);

/* The parts of the user's locale the mask names, as in "en_GB". (NULL is
 * the user's; no other LocaleRef is handed out.) */
static OSStatus d_LocaleRefGetPartString(void *locale, uint32_t mask, CFIndex room, char *out) {
    enum { language = 1, region = 1 << 3 };
    char id[64] = "";
    if (locale || !out) return paramErr;
    const void *cur = CALL(const void *, CFLocaleCopyCurrent, (void))();
    const void *name = cur ? CALL(const void *, CFLocaleGetIdentifier, (const void *))(cur) : NULL;
    if (name) d_CFStringGetCString(name, id, sizeof id, 0x08000100);
    if (cur) d_CFRelease(cur);
    size_t lang = strcspn(id, "_-");
    char *place = strrchr(id, '_');
    char part[64] = "";
    if (mask & language) snprintf(part, sizeof part, "%.*s", (int)lang, id);
    if ((mask & region) && place && strlen(place) == 3) strcat(part, (mask & language) ? place : place + 1);
    if ((CFIndex)strlen(part) >= room) return kLocalesBufferTooSmallErr;
    strcpy(out, part);
    return noErr;
}
DX_FN(LocaleRefGetPartString);

/* The Script Manager's numbers for a locale's language and region, as far as
 * they are known here. */
static OSStatus d_LocaleStringToLangAndRegionCodes(const char *name, int16_t *language, int16_t *region) {
    static const struct { char name[8]; int16_t code; } languages[] = {
        {"en", 0}, {"fr", 1}, {"de", 2}, {"it", 3}, {"nl", 4}, {"sv", 5}, {"es", 6}, {"da", 7}, {"pt", 8}, {"no", 9}, {"nb", 9}, {"he", 10}, {"ja", 11},
        {"ar", 12}, {"fi", 13}, {"el", 14}, {"is", 15}, {"mt", 16}, {"tr", 17}, {"hr", 18}, {"zh_TW", 19}, {"zh", 33}, {"ur", 20}, {"hi", 21}, {"th", 22}, {"ko", 23},
        {"lt", 24}, {"pl", 25}, {"hu", 26}, {"et", 27}, {"lv", 28}, {"fa", 31}, {"ru", 32}, {"ga", 35}, {"sq", 36}, {"ro", 37}, {"cs", 38}, {"sk", 39}, {"sl", 40},
        {"sr", 42}, {"mk", 43}, {"bg", 44}, {"uk", 45}};
    static const struct { char name[8]; int16_t code; } regions[] = {
        {"en_US", 0}, {"fr_FR", 1}, {"en_GB", 2}, {"de_DE", 3}, {"it_IT", 4}, {"nl_NL", 5}, {"sv_SE", 7}, {"es_ES", 8}, {"da_DK", 9}, {"pt_PT", 10}, {"fr_CA", 11},
        {"nb_NO", 12}, {"no_NO", 12}, {"he_IL", 13}, {"ja_JP", 14}, {"en_AU", 15}, {"fi_FI", 17}, {"fr_CH", 18}, {"de_CH", 19}, {"el_GR", 20}, {"is_IS", 21}, {"tr_TR", 24},
        {"lt_LT", 41}, {"pl_PL", 42}, {"hu_HU", 43}, {"et_EE", 44}, {"lv_LV", 45}, {"ru_RU", 49}, {"ko_KR", 51}, {"zh_CN", 52}, {"zh_TW", 53}, {"th_TH", 54}, {"pt_BR", 71}};
    char id[8] = "", tongue[8] = "";
    if (!name) return paramErr;
    snprintf(id, sizeof id, "%.*s", (int)strcspn(name, ".@"), name);
    if (id[0] && id[1] && id[2] == '-') id[2] = '_';
    snprintf(tongue, sizeof tongue, "%.*s", (int)strcspn(id, "_"), id);
    int l = -1, r = -1;
    for (size_t i = 0; i < sizeof languages / sizeof *languages; i++) if (l < 0 && (!strcmp(languages[i].name, id) || !strcmp(languages[i].name, tongue))) l = languages[i].code;
    for (size_t i = 0; i < sizeof regions / sizeof *regions; i++) if (!strcmp(regions[i].name, id)) r = regions[i].code;
    if (l < 0) return paramErr;
    if (language) *language = (int16_t)l;
    if (region) *region = (int16_t)r;                  /* -1 for one that is not known, as for a language alone */
    return noErr;
}
DX_FN(LocaleStringToLangAndRegionCodes);
