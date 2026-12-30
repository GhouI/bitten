/* CFStringTransform, over the host's ICU, whose transform names and rules
 * macOS takes too. Without ICU only marks can be stripped. */
#include <limits.h>
#include <string.h>

#include "../hostlib/hostlib.h"
#include "cf_internal.h"

#define ICU(name) dx_host_library_symbol("/usr/lib/libicucore.A.dylib", "_" name)
enum { UTRANS_FORWARD = 0, UTRANS_REVERSE = 1, U_BUFFER_OVERFLOW = 15, DIACRITICS = 128, FORM_C = 2 };

/* The transform's result, or NULL where there is no such transform, or none
 * in that direction. */
static uint16_t *transformed(const uint16_t *text, int32_t length, const uint16_t *id, int32_t id_length, Boolean reverse, int32_t *out) {
    void *(*open)(const uint16_t *, int32_t, int, const uint16_t *, int32_t, void *, int *) = ICU("utrans_openU");
    void (*run)(const void *, uint16_t *, int32_t *, int32_t, int32_t, int32_t *, int *) = ICU("utrans_transUChars");
    void (*close)(void *) = ICU("utrans_close");
    if (!open || !run || !close) return NULL;
    int error = 0;
    void *t = open(id, id_length, reverse ? UTRANS_REVERSE : UTRANS_FORWARD, NULL, 0, NULL, &error);
    uint16_t *result = NULL;
    /* (an error is positive; a warning is negative) */
    for (int32_t capacity = length < INT_MAX / 64 ? length * 4 + 64 : length; t && error <= 0; capacity *= 2) {
        int32_t n = length, limit = length;
        int failed = 0;
        uint16_t *buffer = malloc((size_t)capacity * sizeof *buffer);
        if (!buffer) break;
        memcpy(buffer, text, (size_t)length * sizeof *text);
        run(t, buffer, &n, capacity, 0, &limit, &failed);
        if (failed <= 0) {
            result = buffer;
            *out = n;
            break;
        }
        free(buffer);
        if (failed != U_BUFFER_OVERFLOW || capacity > INT_MAX / 4) break;
    }
    if (t) close(t);
    return result;
}

static Boolean d_CFStringTransform(struct cf_string *s, CFRange *range, const struct cf_string *transform, Boolean reverse) {
    CFIndex length = s ? d_CFStringGetLength(s) : 0, id_length = transform ? d_CFStringGetLength(transform) : 0;
    CFRange r = range ? *range : (CFRange){0, length};
    if (!s || !id_length || id_length > INT_MAX || !cf_range_valid(r, length) || r.length > INT_MAX) return 0;
    char name[64];
    Boolean marks = d_CFStringGetCString(transform, name, sizeof name, CF_UTF8) &&
                    (!strcmp(name, "Strip Combining Marks") || !strcmp(name, "Strip Diacritics"));
    if (marks && reverse) return 0;
    if (marks) transform = d___CFStringMakeConstantString("NFD; [:Nonspacing Mark:] Remove; NFC");
    if (marks) id_length = d_CFStringGetLength(transform);

    uint16_t *id = malloc((size_t)id_length * sizeof *id), *text = malloc((size_t)r.length * sizeof *text + 1), *out = NULL;
    int32_t count = 0;
    struct cf_string *made = NULL;
    if (id && text) {
        d_CFStringGetCharacters(transform, (CFRange){0, id_length}, id);
        d_CFStringGetCharacters(s, r, text);
        out = transformed(text, (int32_t)r.length, id, (int32_t)id_length, reverse, &count);
        if (out) made = d_CFStringCreateWithCharacters(NULL, out, count);
        else if (marks && !ICU("utrans_openU") && (made = d_CFStringCreateMutable(NULL, 0))) {
            d_CFStringAppendCharacters(made, text, r.length);
            d_CFStringFold(made, DIACRITICS, NULL);
        }
    }
    free(id);
    free(text);
    free(out);
    if (!made) return 0;
    if (range) *range = (CFRange){r.location, d_CFStringGetLength(made)};
    d_CFStringReplace(s, r, made);
    d_CFRelease(made);
    return 1;
}
DX_FN(CFStringTransform);
