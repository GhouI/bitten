/* CFString: every match of a string, characters of a set, hashes, and XML's
 * entities. */
#define _GNU_SOURCE
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "cf.h"

enum { BACKWARDS = 4, ANCHORED = 8 };

/* ---- searching ---- */

/* The array holds pointers to ranges, which count who has them. */
struct counted_range { _Atomic long refs; CFRange range; };
static struct counted_range *counted(const void *range) {
    return (struct counted_range *)((char *)range - offsetof(struct counted_range, range));
}
static const void *range_retain(const void *allocator, const void *range) {
    (void)allocator;
    counted(range)->refs++;
    return range;
}
static void range_release(const void *allocator, const void *range) {
    (void)allocator;
    if (--counted(range)->refs == 0) free(counted(range));
}
static Boolean range_equal(const void *left, const void *right) {
    const CFRange *a = left, *b = right;
    return a->location == b->location && a->length == b->length;
}
static struct cf_string *range_describe(const void *range) {
    const CFRange *r = range;
    char text[64];
    snprintf(text, sizeof text, "{%ld, %ld}", r->location, r->length);
    return d_CFStringCreateWithCString(NULL, text, CF_ASCII);
}
static const struct cf_callbacks range_callbacks = {0, range_retain, range_release, range_describe, range_equal};

/* Matches do not overlap; a backward search gives the last one first. */
static struct cf_array *d_CFStringCreateArrayWithFindResults(const void *allocator, const struct cf_string *s, const struct cf_string *pin,
                                                             CFRange range, unsigned long options) {
    struct cf_array *all = NULL;
    CFRange at;
    while (range.length > 0 && d_CFStringFindWithOptions(s, pin, range, options, &at)) {
        struct counted_range *r = malloc(sizeof *r);
        if (!all) all = d_CFArrayCreateMutable(allocator, 0, &range_callbacks);
        if (!r || !all) { free(r); break; }
        atomic_init(&r->refs, 0);
        r->range = at;
        d_CFArrayAppendValue(all, &r->range);
        CFIndex end = range.location + range.length, past = at.location + (at.length ? at.length : 1);
        range = options & BACKWARDS ? (CFRange){range.location, at.location - range.location} : (CFRange){past, end - past};
    }
    return all;
}
DX_FN(CFStringCreateArrayWithFindResults);

static Boolean d_CFStringFindCharacterFromSet(const struct cf_string *s, const void *set, CFRange range, unsigned long options, CFRange *found) {
    s = CF_STR(s);
    if (!s || !set || !cf_range_valid(range, d_CFStringGetLength(s))) return 0;
    CFIndex end = range.location + range.length, i = options & BACKWARDS ? end : range.location;
    while (options & BACKWARDS ? i > range.location : i < end) {
        CFIndex from = options & BACKWARDS ? i - 1 : i, n = 1;
        uint32_t c = d_CFStringGetCharacterAtIndex(s, from);
        if (options & BACKWARDS && from > range.location && c >= 0xdc00 && c < 0xe000) {
            uint16_t high = d_CFStringGetCharacterAtIndex(s, from - 1);
            if (high >= 0xd800 && high < 0xdc00) { c = high; from--; }
        }
        if (c >= 0xd800 && c < 0xdc00 && from + 1 < end) {
            uint16_t low = d_CFStringGetCharacterAtIndex(s, from + 1);
            if (low >= 0xdc00 && low < 0xe000) { c = 0x10000 + ((c - 0xd800) << 10) + (low - 0xdc00); n = 2; }
        }
        if (d_CFCharacterSetIsLongCharacterMember(set, c)) {
            if (found) *found = (CFRange){from, n};
            return 1;
        }
        if (options & ANCHORED) return 0;
        i = options & BACKWARDS ? from : from + n;
    }
    return 0;
}
DX_FN(CFStringFindCharacterFromSet);

/* ---- hashes: the same number CFHash gives the same text ---- */

static CFHashCode d_CFHashBytes(const uint8_t *bytes, CFIndex length) { return length > 0 ? cf_hash_bytes(bytes, (size_t)length) : cf_hash_bytes("", 0); }
DX_FN(CFHashBytes);
static CFHashCode d_CFStringHashNSString(const struct cf_string *s) { return d_CFHash(s); }
DX_FN(CFStringHashNSString);
/* Bytes above ASCII are Mac Roman, as the system's 8-bit text is. */
static CFHashCode d_CFStringHashCString(const uint8_t *bytes, CFIndex length) {
    struct cf_string *s = d_CFStringCreateWithBytes(NULL, bytes, length, CF_MAC_ROMAN, 0);
    CFHashCode hash = s ? d_CFHash(s) : 0;
    if (s) d_CFRelease(s);
    return hash;
}
DX_FN(CFStringHashCString);

/* ---- XML's entities ---- */

static const struct { const char *name; uint16_t character; } standard[] = {
    {"amp", '&'}, {"lt", '<'}, {"gt", '>'}, {"quot", '"'}, {"apos", '\''},
};
enum { STANDARD = sizeof standard / sizeof *standard };

static void append_c(struct cf_string *out, const char *text) {
    struct cf_string *s = d_CFStringCreateWithCString(NULL, text, CF_UTF8);
    d_CFStringAppend(out, s);
    d_CFRelease(s);
}
/* The dictionary's entities, by the text each stands for, come after XML's own. */
static struct cf_string *d_CFXMLCreateStringByEscapingEntities(const void *allocator, const struct cf_string *s, const struct cf_dict *more) {
    s = CF_STR(s);
    if (!s) return NULL;
    CFIndex n = d_CFStringGetLength(s), extra = more ? d_CFDictionaryGetCount(more) : 0;
    const void **names = calloc((size_t)extra * 2 + 1, sizeof *names), **texts = names + extra;
    struct cf_string *out = d_CFStringCreateMutable(allocator, 0);
    if (!names || !out) { free(names); return out; }
    if (extra) d_CFDictionaryGetKeysAndValues(more, names, texts);
    for (CFIndex i = 0; i < n;) {
        uint16_t c = d_CFStringGetCharacterAtIndex(s, i);
        int k = 0;
        while (k < STANDARD && standard[k].character != c) k++;
        if (k < STANDARD) {
            append_c(out, "&");
            append_c(out, standard[k].name);
            append_c(out, ";");
            i++;
            continue;
        }
        CFIndex e = 0, length = 0;
        CFRange at;
        for (; e < extra; e++) {
            length = d_CFStringGetLength(texts[e]);
            if (length && length <= n - i && d_CFStringFindWithOptions(s, texts[e], (CFRange){i, length}, ANCHORED, &at) && at.length == length) break;
        }
        if (e < extra) {
            append_c(out, "&");
            d_CFStringAppend(out, names[e]);
            append_c(out, ";");
            i += length;
        } else {
            d_CFStringAppendCharacters(out, &c, 1);
            i++;
        }
    }
    free(names);
    return out;
}
DX_FN(CFXMLCreateStringByEscapingEntities);

/* An entity nobody named stays as it was written. */
static struct cf_string *d_CFXMLCreateStringByUnescapingEntities(const void *allocator, const struct cf_string *s, const struct cf_dict *more) {
    s = CF_STR(s);
    struct cf_string *out = s ? d_CFStringCreateMutable(allocator, 0) : NULL;
    if (!out) return NULL;
    CFIndex n = d_CFStringGetLength(s);
    for (CFIndex i = 0; i < n;) {
        uint16_t c = d_CFStringGetCharacterAtIndex(s, i);
        CFRange semicolon;
        if (c != '&' || !d_CFStringFindWithOptions(s, d___CFStringMakeConstantString(";"), (CFRange){i, n - i}, 0, &semicolon)) {
            d_CFStringAppendCharacters(out, &c, 1);
            i++;
            continue;
        }
        CFIndex length = semicolon.location - i - 1;
        uint16_t *units = calloc((size_t)length + 1, sizeof *units);
        if (!units) break;
        d_CFStringGetCharacters(s, (CFRange){i + 1, length}, units);
        struct cf_string *name = d_CFStringCreateWithCharacters(NULL, units, length);
        free(units);
        char text[16] = "", *end = text;
        d_CFStringGetCString(name, text, sizeof text, CF_UTF8);
        const void *value = more ? d_CFDictionaryGetValue(more, name) : NULL;
        d_CFRelease(name);
        int k = 0;
        while (k < STANDARD && strcmp(standard[k].name, text)) k++;
        bool hex = text[1] == 'x' || text[1] == 'X';
        unsigned long point = *text == '#' && strspn(text + 1 + hex, hex ? "0123456789abcdefABCDEF" : "0123456789") ? strtoul(text + 1 + hex, &end, hex ? 16 : 10) : 0;
        if (k < STANDARD) {
            d_CFStringAppendCharacters(out, &standard[k].character, 1);
        } else if (value) {
            d_CFStringAppend(out, value);
        } else if (point && !*end && point <= 0x10ffff && (point < 0xd800 || point > 0xdfff)) {
            uint16_t pair[2] = {(uint16_t)point};
            if (point > 0xffff) { pair[0] = (uint16_t)(0xd7c0 + (point >> 10)); pair[1] = (uint16_t)(0xdc00 + (point & 0x3ff)); }
            d_CFStringAppendCharacters(out, pair, point > 0xffff ? 2 : 1);
        } else {
            d_CFStringAppendCharacters(out, &c, 1);
            i++;
            continue;
        }
        i = semicolon.location + 1;
    }
    return out;
}
DX_FN(CFXMLCreateStringByUnescapingEntities);
