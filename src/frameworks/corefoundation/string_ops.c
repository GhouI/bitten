/* CFString searching, editing, case, normalization and splitting, on top
 * of the storage in string.c. Text is worked on as UTF-16 (what CFRange
 * counts) or as code points that remember the UTF-16 range they came from. */
#define _GNU_SOURCE
#include <locale.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <wctype.h>

#include "cf.h"
#include "normalize_tables.h"

enum { CASE_INSENSITIVE = 1, BACKWARDS = 4, ANCHORED = 8, NONLITERAL = 16, DIACRITIC_INSENSITIVE = 128,
       WIDTH_INSENSITIVE = 256 };
enum { FORM_D, FORM_KD, FORM_C, FORM_KC };

static void *need(void *p) {
    if (!p) dx_fatal("CFString: out of memory");
    return p;
}

/* ---- code points and their origins -------------------------------------------------- */

struct text {
    uint32_t *points;
    CFIndex *from; /* the UTF-16 index each point came from; from[count] is the end */
    CFIndex *to;   /* and the one after it; reordered marks keep their own */
    size_t count, capacity;
};
static void text_add(struct text *t, uint32_t point, CFIndex from, CFIndex to) {
    if (t->count + 1 >= t->capacity) {
        t->capacity = t->capacity ? t->capacity * 2 : 64;
        t->points = need(realloc(t->points, t->capacity * sizeof *t->points));
        t->from = need(realloc(t->from, t->capacity * sizeof *t->from));
        t->to = need(realloc(t->to, t->capacity * sizeof *t->to));
    }
    t->points[t->count] = point;
    t->to[t->count] = to;
    t->from[t->count++] = from;
    t->from[t->count] = to;
}
static void text_free(struct text *t) {
    free(t->points);
    free(t->from);
    free(t->to);
}

static const uint32_t *decompose(uint32_t c, int compat, size_t *n) {
    for (int k = compat; k >= 0; k--) {
        const struct decomposition *table = k ? compatibility : canonical;
        size_t lo = 0, hi = k ? sizeof compatibility / sizeof *table : sizeof canonical / sizeof *table;
        while (lo < hi) {
            size_t mid = (lo + hi) / 2;
            if (table[mid].from < c) lo = mid + 1;
            else hi = mid;
        }
        if (lo < (k ? sizeof compatibility : sizeof canonical) / sizeof *table && table[lo].from == c) {
            *n = table[lo].length;
            return decomposed + table[lo].at;
        }
    }
    return NULL;
}
/* Whether a character stands for a sequence of others (Hangul aside). */
static Boolean bitten_is_decomposable(uint32_t c) {
    size_t n;
    return decompose(c, 1, &n) != NULL;
}
DX_EXPORT("_bitten_is_decomposable", bitten_is_decomposable);
static int combining_class(uint32_t c) {
    if (c < 0x300) return 0;
    size_t lo = 0, hi = sizeof combining / sizeof *combining;
    while (lo < hi) {
        size_t mid = (lo + hi) / 2;
        if (combining[mid].point < c) lo = mid + 1;
        else hi = mid;
    }
    return lo < sizeof combining / sizeof *combining && combining[lo].point == c ? combining[lo].value : 0;
}
static uint32_t compose(uint32_t a, uint32_t b) {
    if (a >= 0x1100 && a < 0x1113 && b >= 0x1161 && b < 0x1176) return 0xac00 + ((a - 0x1100) * 21 + (b - 0x1161)) * 28;
    if (a >= 0xac00 && a < 0xd7a4 && (a - 0xac00) % 28 == 0 && b > 0x11a7 && b < 0x11c3) return a + (b - 0x11a7);
    size_t lo = 0, hi = sizeof compositions / sizeof *compositions;
    while (lo < hi) {
        size_t mid = (lo + hi) / 2;
        if (compositions[mid].first < a || (compositions[mid].first == a && compositions[mid].second < b)) lo = mid + 1;
        else hi = mid;
    }
    return lo < sizeof compositions / sizeof *compositions && compositions[lo].first == a &&
                   compositions[lo].second == b ? compositions[lo].composed : 0;
}

/* Every point of `s`, taken apart when `apart` (with compatibility
 * mappings when `compat`) and marks put in canonical order. */
static struct text text_of(const struct cf_string *s, CFRange range, int apart, int compat) {
    struct text t = {0};
    uint16_t *units = need(malloc((size_t)range.length * 2 + 2));
    d_CFStringGetCharacters(s, range, units);
    for (CFIndex i = 0; i < range.length; i++) {
        CFIndex at = range.location + i;
        uint32_t c = units[i];
        if (c >= 0xd800 && c < 0xdc00 && i + 1 < range.length && units[i + 1] >= 0xdc00 && units[i + 1] < 0xe000)
            c = 0x10000 + ((c - 0xd800) << 10) + (units[++i] - 0xdc00);
        CFIndex past = range.location + i + 1;
        size_t n = 0;
        const uint32_t *parts = apart && c >= 0xa0 ? decompose(c, compat, &n) : NULL;
        if (parts) {
            for (size_t k = 0; k < n; k++) text_add(&t, parts[k], at, past);
        } else if (apart && c >= 0xac00 && c < 0xd7a4) {
            uint32_t syllable = c - 0xac00;
            text_add(&t, 0x1100 + syllable / 588, at, past);
            text_add(&t, 0x1161 + syllable % 588 / 28, at, past);
            if (syllable % 28) text_add(&t, 0x11a7 + syllable % 28, at, past);
        } else {
            text_add(&t, c, at, past);
        }
    }
    free(units);
    if (!t.capacity) { text_add(&t, 0, range.location, range.location); t.count = 0; }
    t.from[t.count] = range.location + range.length;
    for (size_t i = 1; apart && i < t.count; i++) {
        int cc = combining_class(t.points[i]);
        if (!cc) continue;
        uint32_t c = t.points[i];
        CFIndex from = t.from[i], to = t.to[i];
        size_t j = i;
        for (; j && combining_class(t.points[j - 1]) > cc; j--) {
            t.points[j] = t.points[j - 1];
            t.from[j] = t.from[j - 1];
            t.to[j] = t.to[j - 1];
        }
        t.points[j] = c;
        t.from[j] = from;
        t.to[j] = to;
    }
    return t;
}
static struct cf_string *text_string(const uint32_t *points, size_t count) {
    return d_CFStringCreateWithBytes(NULL, (const uint8_t *)points, (CFIndex)(count * 4), CF_UTF32LE, 0);
}

/* ---- case ------------------------------------------------------------------------------ */

static pthread_once_t unicode_once = PTHREAD_ONCE_INIT;
static locale_t unicode;
static void unicode_init(void) { unicode = newlocale(LC_CTYPE_MASK, "C.UTF-8", NULL); }
static uint32_t lower(uint32_t c) {
    if (c < 128) return c >= 'A' && c <= 'Z' ? c + 32 : c;
    pthread_once(&unicode_once, unicode_init);
    return unicode ? towlower_l(c, unicode) : c;
}
static uint32_t upper(uint32_t c) {
    if (c < 128) return c >= 'a' && c <= 'z' ? c - 32 : c;
    pthread_once(&unicode_once, unicode_init);
    return unicode ? towupper_l(c, unicode) : c;
}
static int is_letter(uint32_t c) {
    pthread_once(&unicode_once, unicode_init);
    return unicode ? iswalnum_l(c, unicode) : c < 128 && ((c | 32) >= 'a' && (c | 32) <= 'z');
}
static int is_space(uint32_t c) {
    return (c >= 9 && c <= 13) || c == ' ' || c == 0x85 || c == 0xa0 || c == 0x1680 || (c >= 0x2000 && c <= 0x200a) ||
           c == 0x2028 || c == 0x2029 || c == 0x202f || c == 0x205f || c == 0x3000;
}

enum { TO_LOWER, TO_UPPER, TO_TITLE };
static void change_case(struct cf_string *s, int how) {
    s = CF_STR(s);
    if (!s) return;
    struct text t = text_of(s, (CFRange){0, d_CFStringGetLength(s)}, 0, 0), out = {0};
    int in_word = 0;
    for (size_t i = 0; i < t.count; i++) {
        uint32_t c = t.points[i];
        int up = how == TO_UPPER || (how == TO_TITLE && !in_word);
        if (c == 0xdf && up) { /* sharp s has no single capital */
            text_add(&out, 'S', 0, 0);
            text_add(&out, how == TO_UPPER ? 'S' : 's', 0, 0);
        } else {
            text_add(&out, up ? upper(c) : lower(c), 0, 0);
        }
        in_word = is_letter(c) || (in_word && (c == '\'' || c == 0x2019 || combining_class(c)));
    }
    struct cf_string *made = text_string(out.points, out.count);
    d_CFStringSetString(s, made);
    d_CFRelease(made);
    text_free(&t);
    text_free(&out);
}
static void d_CFStringLowercase(struct cf_string *s, const void *locale) { (void)locale; change_case(s, TO_LOWER); }
DX_FN(CFStringLowercase);
static void d_CFStringUppercase(struct cf_string *s, const void *locale) { (void)locale; change_case(s, TO_UPPER); }
DX_FN(CFStringUppercase);
static void d_CFStringCapitalize(struct cf_string *s, const void *locale) { (void)locale; change_case(s, TO_TITLE); }
DX_FN(CFStringCapitalize);

/* ---- normalization ------------------------------------------------------------------------ */

static void d_CFStringNormalize(struct cf_string *s, CFIndex form) {
    s = CF_STR(s);
    if (!s || form < FORM_D || form > FORM_KC) return;
    struct text t = text_of(s, (CFRange){0, d_CFStringGetLength(s)}, 1, form == FORM_KD || form == FORM_KC);
    if (form >= FORM_C && t.count) {
        size_t out = 0, starter = SIZE_MAX;
        int last = 0; /* the class of the mark just kept, 0 after a starter */
        for (size_t i = 0; i < t.count; i++) {
            uint32_t c = t.points[i], joined;
            int cc = combining_class(c);
            int adjacent = starter != SIZE_MAX && starter + 1 == out;
            if (starter != SIZE_MAX && (adjacent || (last && last < cc)) && (joined = compose(t.points[starter], c))) {
                t.points[starter] = joined;
                continue;
            }
            if (!cc) starter = out;
            last = cc;
            t.points[out++] = c;
        }
        t.count = out;
    }
    struct cf_string *made = text_string(t.points, t.count);
    d_CFStringSetString(s, made);
    d_CFRelease(made);
    text_free(&t);
}
DX_FN(CFStringNormalize);

/* A point's full case folding: one to three points. */
static size_t fold_case(uint32_t c, uint32_t out[3]) {
    size_t lo = 0, hi = sizeof case_folds / sizeof *case_folds;
    while (c >= 0x80 && lo < hi) {
        size_t mid = (lo + hi) / 2;
        if (case_folds[mid].from < c) lo = mid + 1;
        else hi = mid;
    }
    if (c < 0x80 || lo == sizeof case_folds / sizeof *case_folds || case_folds[lo].from != c) {
        out[0] = lower(c);
        return 1;
    }
    size_t n = 0;
    while (n < 3 && case_folds[lo].to[n]) { out[n] = case_folds[lo].to[n]; n++; }
    return n;
}

/* Folding: 1 case, 128 diacritics, 256 width. */
static struct text folded_text(const struct cf_string *s, CFRange range, unsigned long options) {
    struct text t = text_of(s, range, (options & (NONLITERAL | DIACRITIC_INSENSITIVE)) != 0, 0), out = {0};
    text_add(&out, 0, range.location, range.location);
    out.count = 0;
    for (size_t i = 0; i < t.count; i++) {
        uint32_t c = t.points[i], folded[3];
        if ((options & DIACRITIC_INSENSITIVE) && combining_class(c)) continue;
        if (options & WIDTH_INSENSITIVE) c = c >= 0xff01 && c <= 0xff5e ? c - 0xfee0 : c == 0x3000 ? ' ' : c;
        folded[0] = c;
        size_t n = options & CASE_INSENSITIVE ? fold_case(c, folded) : 1;
        for (size_t k = 0; k < n; k++) text_add(&out, folded[k], t.from[i], t.to[i]);
    }
    out.from[out.count] = range.location + range.length;
    text_free(&t);
    return out;
}
void d_CFStringFold(struct cf_string *s, unsigned long options, const void *locale) {
    (void)locale;
    s = CF_STR(s);
    if (!s) return;
    struct text t = folded_text(s, (CFRange){0, d_CFStringGetLength(s)}, options);
    struct cf_string *made = text_string(t.points, t.count);
    d_CFStringNormalize(made, FORM_C);
    d_CFStringSetString(s, made);
    d_CFRelease(made);
    text_free(&t);
}
DX_FN(CFStringFold);

/* ---- searching ------------------------------------------------------------------------------- */

/* Does the needle match at i, on whole characters of the original? Marks
 * put in canonical order may come from either side of their neighbours, so
 * the range covers every matched point and must take in no other. */
static int matches_at(const struct text *t, const struct text *pin, size_t i, unsigned long options, CFRange *found) {
    if (memcmp(t->points + i, pin->points, pin->count * sizeof *pin->points)) return 0;
    size_t end = i + pin->count;
    CFIndex from = t->from[i], to = t->to[i];
    for (size_t k = i + 1; k < end; k++) {
        if (t->from[k] < from) from = t->from[k];
        if (t->to[k] > to) to = t->to[k];
    }
    for (size_t k = i; k--;) {
        if (t->from[k] < to && t->to[k] > from) return 0;
        if (!combining_class(t->points[k])) break;
    }
    for (size_t k = end; k < t->count; k++) {
        if (t->from[k] < to && t->to[k] > from) return 0;
        if (!combining_class(t->points[k])) break;
    }
    /* Diacritics folded away after the match go with it. */
    if (options & DIACRITIC_INSENSITIVE) to = t->from[end];
    *found = (CFRange){from, to - from};
    return 1;
}
static Boolean find_in(const struct text *t, const struct text *pin, unsigned long options, CFRange *found) {
    if (!pin->count || pin->count > t->count) return 0;
    size_t last = t->count - pin->count, tries = options & ANCHORED ? 1 : last + 1;
    CFRange at;
    for (size_t step = 0; step < tries; step++) {
        if (!matches_at(t, pin, options & BACKWARDS ? last - step : step, options, &at)) continue;
        if (found) *found = at;
        return 1;
    }
    return 0;
}
static Boolean d_CFStringFindWithOptionsAndLocale(const struct cf_string *s, const struct cf_string *pin, CFRange range,
                                                  unsigned long options, const void *locale, CFRange *found) {
    (void)locale;
    s = CF_STR(s);
    pin = CF_STR(pin);
    if (!s || !pin || !cf_range_valid(range, d_CFStringGetLength(s))) return 0;
    struct text t = folded_text(s, range, options);
    struct text p = folded_text(pin, (CFRange){0, d_CFStringGetLength(pin)}, options);
    Boolean r = find_in(&t, &p, options, found);
    text_free(&t);
    text_free(&p);
    return r;
}
DX_FN(CFStringFindWithOptionsAndLocale);
Boolean d_CFStringFindWithOptions(const struct cf_string *s, const struct cf_string *pin, CFRange range,
                                  unsigned long options, CFRange *found) {
    return d_CFStringFindWithOptionsAndLocale(s, pin, range, options, NULL, found);
}
DX_FN(CFStringFindWithOptions);
static CFRange d_CFStringFind(const struct cf_string *s, const struct cf_string *pin, unsigned long options) {
    CFRange found = {-1, 0};
    d_CFStringFindWithOptions(s, pin, (CFRange){0, d_CFStringGetLength(s)}, options, &found);
    return found;
}
DX_FN(CFStringFind);

static CFIndex d_CFStringFindAndReplace(struct cf_string *s, const struct cf_string *pin, const struct cf_string *with,
                                        CFRange range, unsigned long options) {
    CFIndex count = 0, added = with ? d_CFStringGetLength(with) : 0;
    CFRange found;
    while (d_CFStringFindWithOptions(s, pin, range, options, &found)) {
        d_CFStringReplace(s, found, with);
        count++;
        if (options & BACKWARDS) {
            range.length = found.location - range.location;
        } else {
            range.length = range.location + range.length - (found.location + found.length);
            range.location = found.location + added;
        }
        if (options & ANCHORED) break;
    }
    return count;
}
DX_FN(CFStringFindAndReplace);

CFIndex d_CFStringCompareWithOptionsAndLocale(const struct cf_string *a, const struct cf_string *b, CFRange range,
                                              unsigned long options, const void *locale) {
    (void)locale;
    a = CF_STR(a);
    b = CF_STR(b);
    if (!a || !b || !cf_range_valid(range, d_CFStringGetLength(a))) return a ? 1 : b ? -1 : 0;
    struct cf_string *parts[2];
    const struct cf_string *whole[2] = {a, b};
    CFRange ranges[2] = {range, {0, d_CFStringGetLength(b)}};
    for (int i = 0; i < 2; i++) {
        struct text t = folded_text(whole[i], ranges[i], options);
        parts[i] = text_string(t.points, t.count);
        text_free(&t);
    }
    CFIndex r = d_CFStringCompare(parts[0], parts[1], options & 64 /* numerically */);
    d_CFRelease(parts[0]);
    d_CFRelease(parts[1]);
    if (!r && (options & 512 /* forced ordering */)) {
        struct cf_string *part = d_CFStringCreateMutableCopy(NULL, 0, a);
        d_CFStringReplace(part, (CFRange){range.location + range.length, d_CFStringGetLength(a) - range.location - range.length},
                          d___CFStringMakeConstantString(""));
        d_CFStringReplace(part, (CFRange){0, range.location}, d___CFStringMakeConstantString(""));
        r = d_CFStringCompare(part, b, 0);
        d_CFRelease(part);
    }
    return r;
}
DX_FN(CFStringCompareWithOptionsAndLocale);
static CFIndex d_CFStringCompareWithOptions(const struct cf_string *a, const struct cf_string *b, CFRange range,
                                            unsigned long options) {
    return d_CFStringCompareWithOptionsAndLocale(a, b, range, options, NULL);
}
DX_FN(CFStringCompareWithOptions);

/* The composed character (surrogate pair, base plus its marks) at an index. */
CFRange d_CFStringGetRangeOfComposedCharactersAtIndex(const struct cf_string *s, CFIndex index) {
    s = CF_STR(s);
    CFIndex n = d_CFStringGetLength(s);
    if (index < 0 || index >= n) return (CFRange){-1, 0};
    struct text t = text_of(s, (CFRange){0, n}, 0, 0);
    size_t i = t.count;
    while (i && t.from[i] > index) i--;
    if (i == t.count && i) i--;
    size_t start = i, end = i + 1;
    while (start && combining_class(t.points[start])) start--;
    while (end < t.count && (combining_class(t.points[end]) || (t.points[end] >= 0xfe00 && t.points[end] <= 0xfe0f))) end++;
    CFRange r = {t.from[start], t.from[end] - t.from[start]};
    text_free(&t);
    return r;
}
DX_FN(CFStringGetRangeOfComposedCharactersAtIndex);

static int ends_line(uint16_t c, int paragraph) {
    return c == '\n' || c == '\r' || c == 0x2029 || (!paragraph && (c == 0x85 || c == 0x2028));
}
static void bounds(const struct cf_string *s, CFRange range, CFIndex *begin, CFIndex *end, CFIndex *contents, int paragraph) {
    s = CF_STR(s);
    CFIndex n = d_CFStringGetLength(s), i = range.location;
#define AT(k) d_CFStringGetCharacterAtIndex(s, k)
    if (i > 0 && i < n && AT(i) == '\n' && AT(i - 1) == '\r') i--;
    while (i > 0 && !ends_line(AT(i - 1), paragraph)) i--;
    if (begin) *begin = i;
    i = range.location + range.length;
    if (range.length) i--;
    if (range.length && i > 0 && i < n && AT(i) == '\n' && AT(i - 1) == '\r') i--;
    while (i < n && !ends_line(AT(i), paragraph)) i++;
    if (contents) *contents = i;
    if (i < n) i += AT(i) == '\r' && i + 1 < n && AT(i + 1) == '\n' ? 2 : 1;
#undef AT
    if (end) *end = i;
}
static void d_CFStringGetLineBounds(const struct cf_string *s, CFRange r, CFIndex *begin, CFIndex *end, CFIndex *contents) {
    bounds(s, r, begin, end, contents, 0);
}
DX_FN(CFStringGetLineBounds);
static void d_CFStringGetParagraphBounds(const struct cf_string *s, CFRange r, CFIndex *begin, CFIndex *end, CFIndex *contents) {
    bounds(s, r, begin, end, contents, 1);
}
DX_FN(CFStringGetParagraphBounds);

/* ---- making and editing ----------------------------------------------------------------------- */

static struct cf_string *d_CFStringCreateWithSubstring(const void *allocator, const struct cf_string *s, CFRange range) {
    s = CF_STR(s);
    if (!s || !cf_range_valid(range, d_CFStringGetLength(s))) return NULL;
    uint16_t *units = need(malloc((size_t)range.length * 2 + 2));
    d_CFStringGetCharacters(s, range, units);
    struct cf_string *r = d_CFStringCreateWithCharacters(allocator, units, range.length);
    free(units);
    return r;
}
DX_FN(CFStringCreateWithSubstring);

static struct cf_string *d_CFStringCreateWithCStringNoCopy(const void *allocator, const char *bytes, CFStringEncoding encoding,
                                                           const void *deallocator) {
    struct cf_string *s = d_CFStringCreateWithCString(allocator, bytes, encoding);
    if (s) d_CFAllocatorDeallocate(deallocator, (void *)bytes);
    return s;
}
DX_FN(CFStringCreateWithCStringNoCopy);

/* The caller's buffer supplies the first contents; later edits stay in the
 * string, which CFStringGetCharactersPtr's NULL tells callers to expect. */
static struct cf_string *d_CFStringCreateMutableWithExternalCharactersNoCopy(const void *allocator, uint16_t *units,
                                                    CFIndex count, CFIndex capacity, const void *deallocator) {
    (void)capacity; (void)deallocator;
    struct cf_string *s = d_CFStringCreateMutable(allocator, 0);
    struct cf_string *text = units && count > 0 ? d_CFStringCreateWithCharacters(NULL, units, count) : NULL;
    if (s && text) d_CFStringAppend(s, text);
    d_CFRelease(text);
    return s;
}
DX_FN(CFStringCreateMutableWithExternalCharactersNoCopy);
static void d_CFStringSetExternalCharactersNoCopy(struct cf_string *s, uint16_t *units, CFIndex count, CFIndex capacity) {
    (void)capacity;
    struct cf_string *text = d_CFStringCreateWithCharacters(NULL, units, count);
    if (text) d_CFStringSetString(s, text);
    d_CFRelease(text);
}
DX_FN(CFStringSetExternalCharactersNoCopy);

void d_CFStringAppendCharacters(struct cf_string *s, const uint16_t *units, CFIndex count) {
    if (!units || count <= 0) return;
    struct cf_string *text = d_CFStringCreateWithCharacters(NULL, units, count);
    d_CFStringAppend(s, text);
    d_CFRelease(text);
}
DX_FN(CFStringAppendCharacters);
static void d_CFStringInsert(struct cf_string *s, CFIndex index, const struct cf_string *text) {
    d_CFStringReplace(s, (CFRange){index, 0}, text);
}
DX_FN(CFStringInsert);

static void d_CFStringTrimWhitespace(struct cf_string *s) {
    CFIndex n = d_CFStringGetLength(s), begin = 0, end = n;
    while (begin < end && is_space(d_CFStringGetCharacterAtIndex(s, begin))) begin++;
    while (end > begin && is_space(d_CFStringGetCharacterAtIndex(s, end - 1))) end--;
    d_CFStringReplace(s, (CFRange){end, n - end}, d___CFStringMakeConstantString(""));
    d_CFStringReplace(s, (CFRange){0, begin}, d___CFStringMakeConstantString(""));
}
DX_FN(CFStringTrimWhitespace);
static void d_CFStringTrim(struct cf_string *s, const struct cf_string *pin) {
    CFRange found;
    for (int side = 0; side < 2; side++)
        while (d_CFStringFindWithOptions(s, pin, (CFRange){0, d_CFStringGetLength(s)}, ANCHORED | (side ? BACKWARDS : 0), &found))
            d_CFStringReplace(s, found, d___CFStringMakeConstantString(""));
}
DX_FN(CFStringTrim);
/* Cuts to `length`, or fills up to it with `pad` starting at its `index`. */
static void d_CFStringPad(struct cf_string *s, const struct cf_string *pad, CFIndex length, CFIndex index) {
    CFIndex n = d_CFStringGetLength(s), m = pad ? d_CFStringGetLength(pad) : 0;
    if (n > length) {
        d_CFStringReplace(s, (CFRange){length, n - length}, d___CFStringMakeConstantString(""));
        return;
    }
    if (!m || n == length) return;
    CFIndex added = length - n;
    uint16_t *units = need(malloc((size_t)added * sizeof *units));
    for (CFIndex i = 0; i < added; i++) units[i] = d_CFStringGetCharacterAtIndex(pad, (index + i) % m);
    for (CFIndex i = 0; i < added; i++) { /* half a character at either end */
        if (units[i] < 0xd800 || units[i] > 0xdfff) continue;
        if (units[i] < 0xdc00 && i + 1 < added && units[i + 1] >= 0xdc00 && units[i + 1] <= 0xdfff) i++;
        else units[i] = 0xfffd;
    }
    d_CFStringAppendCharacters(s, units, added);
    free(units);
}
DX_FN(CFStringPad);

static struct cf_array *d_CFStringCreateArrayBySeparatingStrings(const void *allocator, const struct cf_string *s,
                                                                 const struct cf_string *separator) {
    s = CF_STR(s);
    if (!s) return NULL;
    size_t count = 0, capacity = 0;
    const void **parts = NULL;
    CFRange rest = {0, d_CFStringGetLength(s)}, found;
    for (int more = 1; more;) {
        more = d_CFStringFindWithOptions(s, separator, rest, 0, &found);
        CFRange piece = {rest.location, more ? found.location - rest.location : rest.length};
        if (count == capacity) parts = need(realloc(parts, (capacity = capacity ? capacity * 2 : 16) * sizeof *parts));
        parts[count++] = d_CFStringCreateWithSubstring(allocator, s, piece);
        rest.length -= more ? found.location + found.length - rest.location : rest.length;
        if (more) rest.location = found.location + found.length;
    }
    struct cf_array *a = d_CFArrayCreate(allocator, parts, (CFIndex)count, &d_kCFTypeArrayCallBacks);
    for (size_t i = 0; i < count; i++) d_CFRelease(parts[i]);
    free(parts);
    return a;
}
DX_FN(CFStringCreateArrayBySeparatingStrings);
static struct cf_string *d_CFStringCreateByCombiningStrings(const void *allocator, const struct cf_array *parts,
                                                            const struct cf_string *separator) {
    if (!parts) return NULL;
    struct cf_string *joined = d_CFStringCreateMutable(NULL, 0);
    for (CFIndex i = 0; i < d_CFArrayGetCount(parts); i++) {
        if (i && separator) d_CFStringAppend(joined, separator);
        d_CFStringAppend(joined, d_CFArrayGetValueAtIndex(parts, i));
    }
    struct cf_string *r = d_CFStringCreateCopy(allocator, joined);
    d_CFRelease(joined);
    return r;
}
DX_FN(CFStringCreateByCombiningStrings);

/* ---- numbers and Pascal strings ------------------------------------------------------------------ */

static double d_CFStringGetDoubleValue(const struct cf_string *s) {
    char buf[512];
    if (!d_CFStringGetCString(s, buf, sizeof buf, CF_UTF8)) return 0;
    static locale_t c_locale;
    if (!c_locale) c_locale = newlocale(LC_ALL_MASK, "C", NULL);
    return strtod_l(buf, NULL, c_locale);
}
DX_FN(CFStringGetDoubleValue);
static int32_t d_CFStringGetIntValue(const struct cf_string *s) {
    char buf[512];
    if (!d_CFStringGetCString(s, buf, sizeof buf, CF_UTF8)) return 0;
    long n = strtol(buf, NULL, 10);
    return n > INT32_MAX ? INT32_MAX : n < INT32_MIN ? INT32_MIN : (int32_t)n;
}
DX_FN(CFStringGetIntValue);

static struct cf_string *d_CFStringCreateWithPascalString(const void *allocator, const uint8_t *p, CFStringEncoding encoding) {
    return p ? d_CFStringCreateWithBytes(allocator, p + 1, p[0], encoding, 0) : NULL;
}
DX_FN(CFStringCreateWithPascalString);
static Boolean d_CFStringGetPascalString(const struct cf_string *s, uint8_t *out, CFIndex size, CFStringEncoding encoding) {
    char buf[260];
    if (!out || size < 1 || !d_CFStringGetCString(s, buf, sizeof buf, encoding)) return 0;
    size_t n = strlen(buf);
    if (n > 255 || (CFIndex)n + 1 > size) return 0;
    out[0] = (uint8_t)n;
    memcpy(out + 1, buf, n);
    return 1;
}
DX_FN(CFStringGetPascalString);
static const uint8_t *d_CFStringGetPascalStringPtr(const struct cf_string *s, CFStringEncoding encoding) {
    (void)s; (void)encoding; /* storage has no length byte: callers fall back to CFStringGetPascalString */
    return NULL;
}
DX_FN(CFStringGetPascalStringPtr);

static CFStringEncoding d_CFStringGetFastestEncoding(const struct cf_string *s) { (void)s; return CF_UTF8; }
DX_FN(CFStringGetFastestEncoding);
static CFStringEncoding d_CFStringGetSmallestEncoding(const struct cf_string *s) {
    if (d_CFStringGetCStringPtr(s, CF_ASCII)) return CF_ASCII;
    /* one byte a character if one of these can, else two */
    static const CFStringEncoding single[] = {CF_MAC_ROMAN, CF_LATIN1, 0x500};
    CFIndex n = d_CFStringGetLength(s), used;
    for (size_t i = 0; i < sizeof single / sizeof *single; i++)
        if (d_CFStringGetBytes(s, (CFRange){0, n}, single[i], 0, 0, NULL, 0, &used) == n) return single[i];
    return CF_UTF16;
}
DX_FN(CFStringGetSmallestEncoding);
