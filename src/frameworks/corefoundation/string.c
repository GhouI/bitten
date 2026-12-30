#define _GNU_SOURCE
#include <errno.h>
#include <iconv.h>
#include <locale.h>
#include <pthread.h>
#include <string.h>
#include <wctype.h>

#include "cf.h"

struct cf_string {
    struct cf_object base;
    char *bytes;
    size_t size;
    CFIndex length;
    CFIndex max_length;
    Boolean mutable;
    size_t capacity;   /* bytes allocated for a mutable string's appends (0: just size + 1) */
    void *owned_buf;   /* caller buffer adopted by *NoCopy constructors */
    const void *owned_by; /* the allocator that frees it, retained */
};

static uint32_t utf8_next(const char **cursor, const char *end) {
    const unsigned char *p = (const unsigned char *)*cursor;
    uint32_t first = *p++, value, minimum;
    int extra;
    if (first < 0x80) {
        *cursor += 1;
        return first;
    }
    if (first < 0xc2 || first > 0xf4) return UINT32_MAX;
    if (first < 0xe0) {
        value = first & 0x1f; minimum = 0x80; extra = 1;
    } else if (first < 0xf0) {
        value = first & 0x0f; minimum = 0x800; extra = 2;
    } else {
        value = first & 7; minimum = 0x10000; extra = 3;
    }
    if ((const unsigned char *)end - p < extra) return UINT32_MAX;
    while (extra--) {
        if ((*p & 0xc0) != 0x80) return UINT32_MAX;
        value = (value << 6) | (*p++ & 0x3f);
    }
    if (value < minimum || value > 0x10ffff || (value >= 0xd800 && value <= 0xdfff))
        return UINT32_MAX;
    *cursor = (const char *)p;
    return value;
}

static void string_destroy(void *object) {
    struct cf_string *s = object;
    free(s->bytes);
    if (s->owned_buf) d_CFAllocatorDeallocate(s->owned_by, s->owned_buf);
    if (s->owned_by) d_CFRelease(s->owned_by);
}
static Boolean string_equal(const void *left, const void *right) {
    const struct cf_string *a = left, *b = right;
    return a->size == b->size && !memcmp(a->bytes, b->bytes, a->size);
}
static CFHashCode string_hash(const void *object) {
    const struct cf_string *s = object;
    return cf_hash_bytes(s->bytes, s->size);
}
static struct cf_string *string_describe(const void *object) {
    return d_CFStringCreateCopy(NULL, object);
}
static const struct cf_ops string_ops = {
    .destroy = string_destroy, .equal = string_equal, .hash = string_hash, .describe = string_describe,
};
CF_TYPE_ID(CFString, CF_STRING);

static struct cf_string *string_new(const void *allocator, const char *bytes, size_t size) {
    if (size > LONG_MAX) return NULL;
    const char *p = bytes, *end = bytes + size;
    CFIndex length = 0;
    while (p < end) {
        uint32_t cp = utf8_next(&p, end);
        if (cp == UINT32_MAX) return NULL;
        length += cp >= 0x10000 ? 2 : 1;
    }
    struct cf_string *s = cf_alloc(allocator, sizeof *s, CF_STRING, &string_ops);
    if (!s) return NULL;
    s->bytes = malloc(size + 1);
    if (!s->bytes) { d_CFRelease(s); return NULL; }
    memcpy(s->bytes, bytes, size);
    s->bytes[size] = 0;
    s->size = size;
    s->length = length;
    return s;
}

/* The encodings the host's iconv converts: CFString's number, iconv's name,
 * the display name, the Windows code page, and the most bytes a UTF-16
 * unit takes. Two that it does not know are converted here (own_*). */
enum { CF_NEXTSTEP = 0xb01, CF_NONLOSSY_ASCII = 0xbff };
static const struct { CFStringEncoding encoding; const char *iconv, *name; uint16_t codepage; uint8_t width; } encodings[] = {
    {CF_UTF8, "UTF-8", "Unicode (UTF-8)", 65001, 3},
    {CF_UTF16, "UTF-16LE", "Unicode (UTF-16)", 1200, 2},
    {CF_UTF16LE, "UTF-16LE", "Unicode (UTF-16LE)", 1200, 2},
    {CF_UTF16BE, "UTF-16BE", "Unicode (UTF-16BE)", 1201, 2},
    {CF_UTF32, "UTF-32LE", "Unicode (UTF-32)", 12000, 4},
    {CF_UTF32LE, "UTF-32LE", "Unicode (UTF-32LE)", 12000, 4},
    {CF_UTF32BE, "UTF-32BE", "Unicode (UTF-32BE)", 12001, 4},
    {CF_MAC_ROMAN, "MACINTOSH", "Western (Mac OS Roman)", 10000, 1},
    {CF_ASCII, "ASCII", "Western (ASCII)", 20127, 1},
    {CF_LATIN1, "ISO-8859-1", "Western (ISO Latin 1)", 28591, 1},
    {0x202, "ISO-8859-2", "Central European (ISO Latin 2)", 28592, 1},
    {0x203, "ISO-8859-3", "Western (ISO Latin 3)", 28593, 1},
    {0x204, "ISO-8859-4", "Central European (ISO Latin 4)", 28594, 1},
    {0x205, "ISO-8859-5", "Cyrillic (ISO 8859-5)", 28595, 1},
    {0x206, "ISO-8859-6", "Arabic (ISO 8859-6)", 28596, 1},
    {0x207, "ISO-8859-7", "Greek (ISO 8859-7)", 28597, 1},
    {0x208, "ISO-8859-8", "Hebrew (ISO 8859-8)", 28598, 1},
    {0x209, "ISO-8859-9", "Turkish (ISO Latin 5)", 28599, 1},
    {0x20a, "ISO-8859-10", "Nordic (ISO Latin 6)", 0, 1},
    {0x20b, "ISO-8859-11", "Thai (ISO 8859-11)", 874, 1},
    {0x20d, "ISO-8859-13", "Baltic (ISO Latin 7)", 28603, 1},
    {0x20e, "ISO-8859-14", "Celtic (ISO Latin 8)", 0, 1},
    {0x20f, "ISO-8859-15", "Western (ISO Latin 9)", 28605, 1},
    {0x210, "ISO-8859-16", "Romanian (ISO Latin 10)", 0, 1},
    {0x400, "CP437", "Latin-US (DOS)", 437, 1},
    {0x410, "CP850", "Western (DOS Latin 1)", 850, 1},
    {0x411, "CP852", "Central European (DOS Latin 2)", 852, 1},
    {0x413, "CP855", "Cyrillic (DOS)", 855, 1},
    {0x414, "CP857", "Turkish (DOS)", 857, 1},
    {0x419, "CP866", "Russian (DOS)", 866, 1},
    {0x41d, "CP874", "Thai (Windows, DOS)", 874, 1},
    {0x420, "CP932", "Japanese (Windows, DOS)", 932, 2},
    {0x421, "CP936", "Simplified Chinese (Windows, DOS)", 936, 2},
    {0x422, "CP949", "Korean (Windows, DOS)", 949, 2},
    {0x423, "CP950", "Traditional Chinese (Windows, DOS)", 950, 2},
    {0x500, "CP1252", "Western (Windows Latin 1)", 1252, 1},
    {0x501, "CP1250", "Central European (Windows Latin 2)", 1250, 1},
    {0x502, "CP1251", "Cyrillic (Windows)", 1251, 1},
    {0x503, "CP1253", "Greek (Windows)", 1253, 1},
    {0x504, "CP1254", "Turkish (Windows Latin 5)", 1254, 1},
    {0x505, "CP1255", "Hebrew (Windows)", 1255, 1},
    {0x506, "CP1256", "Arabic (Windows)", 1256, 1},
    {0x507, "CP1257", "Baltic (Windows)", 1257, 1},
    {0x508, "CP1258", "Vietnamese (Windows)", 1258, 1},
    {0x631, "GBK", "Chinese (GBK)", 936, 2},
    {0x632, "GB18030", "Chinese (GB 18030)", 54936, 4},
    {0x820, "ISO-2022-JP", "Japanese (ISO 2022-JP)", 50220, 8},
    {0x920, "EUC-JP", "Japanese (EUC)", 51932, 3},
    {0x930, "GB2312", "Simplified Chinese (GB 2312)", 51936, 2},
    {0x940, "EUC-KR", "Korean (EUC)", 51949, 2},
    {0xa01, "SHIFT_JIS", "Japanese (Shift JIS)", 932, 2},
    {0xa02, "KOI8-R", "Cyrillic (KOI8-R)", 20866, 1},
    {0xa03, "BIG5", "Traditional Chinese (Big 5)", 950, 2},
    {0xa08, "KOI8-U", "Ukrainian (KOI8-U)", 21866, 1},
    {0x7, "MAC-CYRILLIC", "Cyrillic (Mac OS)", 10007, 1},
    {0x1d, "MAC-CENTRALEUROPE", "Central European (Mac OS)", 10029, 1},
    {CF_NEXTSTEP, "", "Western (NextStep)", 0, 1},
    {CF_NONLOSSY_ASCII, "", "Non-lossy ASCII", 0, 6},
};
/* Every encoding above, for CFStringGetListOfAvailableEncodings. */
static const CFStringEncoding *d_CFStringGetListOfAvailableEncodings(void) {
    enum { COUNT = sizeof encodings / sizeof *encodings };
    static CFStringEncoding list[COUNT + 1];
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    for (size_t i = 0; i < COUNT; i++) list[i] = encodings[i].encoding;
    list[COUNT] = 0xffffffff; /* kCFStringEncodingInvalidId */
    pthread_mutex_unlock(&lock);
    return list;
}
DX_FN(CFStringGetListOfAvailableEncodings);

/* NeXTSTEP's Latin set from 0x80 up; its last two bytes stand for nothing. */
static const uint16_t nextstep[126] = {
    0xa0, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc7, 0xc8, 0xc9, 0xca, 0xcb, 0xcc, 0xcd, 0xce, 0xcf,
    0xd0, 0xd1, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd9, 0xda, 0xdb, 0xdc, 0xdd, 0xde, 0xb5, 0xd7, 0xf7,
    0xa9, 0xa1, 0xa2, 0xa3, 0x2044, 0xa5, 0x192, 0xa7, 0xa4, 0x2019, 0x201c, 0xab, 0x2039, 0x203a, 0xfb01, 0xfb02,
    0xae, 0x2013, 0x2020, 0x2021, 0xb7, 0xa6, 0xb6, 0x2022, 0x201a, 0x201e, 0x201d, 0xbb, 0x2026, 0x2030, 0xac, 0xbf,
    0xb9, 0x2cb, 0xb4, 0x2c6, 0x2dc, 0xaf, 0x2d8, 0x2d9, 0xa8, 0xb2, 0x2da, 0xb8, 0xb3, 0x2dd, 0x2db, 0x2c7,
    0x2014, 0xb1, 0xbc, 0xbd, 0xbe, 0xe0, 0xe1, 0xe2, 0xe3, 0xe4, 0xe5, 0xe7, 0xe8, 0xe9, 0xea, 0xeb,
    0xec, 0xc6, 0xed, 0xaa, 0xee, 0xef, 0xf0, 0xf1, 0x141, 0xd8, 0x152, 0xba, 0xf2, 0xf3, 0xf4, 0xf5,
    0xf6, 0xe6, 0xf9, 0xfa, 0xfb, 0x131, 0xfc, 0xfd, 0x142, 0xf8, 0x153, 0xdf, 0xfe, 0xff,
};
static Boolean own_codec(CFStringEncoding encoding) { return encoding == CF_NEXTSTEP || encoding == CF_NONLOSSY_ASCII; }
/* One code point's bytes, at most 12 of them; 0 when it has none. Non-lossy
 * ASCII writes a backslash twice, Latin-1 in octal ("\\351") and other
 * UTF-16 units in hexadecimal ("\\u4e2d"). */
static size_t own_encode(CFStringEncoding encoding, uint32_t c, char out[16]) {
    if (encoding == CF_NEXTSTEP) {
        out[0] = (char)c;
        if (c < 0x80) return 1;
        for (size_t i = 0; i < sizeof nextstep / sizeof *nextstep; i++)
            if (nextstep[i] == c) { out[0] = (char)(0x80 + i); return 1; }
        return 0;
    }
    if (c == '\\') return (size_t)snprintf(out, 16, "\\\\");
    if (c < 0x80) { out[0] = (char)c; return 1; }
    if (c < 0x100) return (size_t)snprintf(out, 16, "\\%03o", c);
    if (c < 0x10000) return (size_t)snprintf(out, 16, "\\u%04x", c);
    c -= 0x10000;
    return (size_t)snprintf(out, 16, "\\u%04x\\u%04x", 0xd800 + (c >> 10), 0xdc00 + (c & 0x3ff));
}
static int digits_at(const uint8_t *p, const uint8_t *end, int count, int base) {
    int value = 0;
    if (end - p < count) return -1;
    for (int i = 0; i < count; i++) {
        int d = p[i] >= '0' && p[i] <= '9' ? p[i] - '0' : (p[i] | 32) >= 'a' && (p[i] | 32) <= 'f' ? (p[i] | 32) - 'a' + 10 : 99;
        if (d >= base) return -1;
        value = value * base + d;
    }
    return value;
}
static struct cf_string *own_decode(const void *allocator, CFStringEncoding encoding, const uint8_t *p, CFIndex n) {
    const uint8_t *end = p + n;
    uint16_t *units = malloc((size_t)n * sizeof *units + 1);
    CFIndex count = 0;
    if (!units) return NULL;
    while (p < end) {
        int c = *p++, v;
        if (encoding == CF_NEXTSTEP) {
            if (c >= 0x80 + (int)(sizeof nextstep / sizeof *nextstep)) { free(units); return NULL; }
            c = c < 0x80 ? c : nextstep[c - 0x80];
        } else if (c >= 0x80) {
            free(units);
            return NULL;
        } else if (c == '\\' && p < end) {
            if (*p == '\\') p++;
            else if (*p == 'u' && (v = digits_at(p + 1, end, 4, 16)) >= 0) { c = v; p += 5; }
            else if ((v = digits_at(p, end, 3, 8)) >= 0 && v < 256) { c = v; p += 3; }
        }
        units[count++] = (uint16_t)c;
    }
    struct cf_string *s = d_CFStringCreateWithCharacters(allocator, units, count);
    free(units);
    return s;
}
static int encoding_index(CFStringEncoding encoding) {
    for (size_t i = 0; i < sizeof encodings / sizeof *encodings; i++)
        if (encodings[i].encoding == encoding) return (int)i;
    return -1;
}
static const char *encoding_name(CFStringEncoding encoding) {
    int i = encoding_index(encoding);
    return i < 0 ? NULL : encodings[i].iconv;
}
static Boolean d_CFStringIsEncodingAvailable(CFStringEncoding encoding) { return encoding_index(encoding) >= 0; }
DX_FN(CFStringIsEncodingAvailable);
static const struct cf_string *d_CFStringGetNameOfEncoding(CFStringEncoding encoding) {
    int i = encoding_index(encoding);
    return i < 0 ? NULL : d___CFStringMakeConstantString(encodings[i].name);
}
DX_FN(CFStringGetNameOfEncoding);
static uint32_t d_CFStringConvertEncodingToWindowsCodepage(CFStringEncoding encoding) {
    int i = encoding_index(encoding);
    return i < 0 ? 0xffffffff : encodings[i].codepage;
}
DX_FN(CFStringConvertEncodingToWindowsCodepage);
static CFStringEncoding d_CFStringConvertWindowsCodepageToEncoding(uint32_t codepage) {
    for (size_t i = 0; codepage && i < sizeof encodings / sizeof *encodings; i++)
        if (encodings[i].codepage == codepage) return encodings[i].encoding;
    return 0xffffffff; /* kCFStringEncodingInvalidId */
}
DX_FN(CFStringConvertWindowsCodepageToEncoding);

/* The system text encoding is UTF-8, matching Foundation and POSIX paths. */
static CFStringEncoding d_CFStringGetSystemEncoding(void) { return CF_UTF8; }
DX_FN(CFStringGetSystemEncoding);

struct cf_string *d_CFStringCreateWithBytes(const void *allocator, const uint8_t *bytes,
                                                   CFIndex length, CFStringEncoding encoding,
                                                   Boolean external) {
    const char *from = encoding_name(encoding);
    if (!from || length < 0 || (length && !bytes)) return NULL;
    if (!length) return string_new(allocator, "", 0);
    if (own_codec(encoding)) return own_decode(allocator, encoding, bytes, length);
    if (encoding == CF_UTF8) {
        if (external && length >= 3 && !memcmp(bytes, "\xef\xbb\xbf", 3)) {
            bytes += 3;
            length -= 3;
        }
        return string_new(allocator, (const char *)bytes, length);
    }
    if (encoding == CF_UTF16 && external) {
        if (length >= 2 && bytes[0] == 0xff && bytes[1] == 0xfe) {
            bytes += 2;
            length -= 2;
        } else {
            from = "UTF-16BE";
            if (length >= 2 && bytes[0] == 0xfe && bytes[1] == 0xff) {
                bytes += 2;
                length -= 2;
            }
        }
    }
    if (encoding == CF_UTF32 && external && length >= 4) {
        if (!memcmp(bytes, "\xff\xfe\0", 4)) {
            bytes += 4;
            length -= 4;
        } else if (!memcmp(bytes, "\0\0\xfe\xff", 4)) {
            from = "UTF-32BE";
            bytes += 4;
            length -= 4;
        }
    }
    if ((size_t)length > SIZE_MAX / 4) return NULL;
    size_t capacity = (size_t)length * 4;
    char *converted = malloc(capacity ? capacity : 1);
    if (!converted) return NULL;
    iconv_t cd = iconv_open("UTF-8", from);
    struct cf_string *s = NULL;
    if (cd != (iconv_t)-1) {
        char *in = (char *)bytes, *out = converted;
        size_t left = length, remaining = capacity;
        if (iconv(cd, &in, &left, &out, &remaining) != (size_t)-1)
            s = string_new(allocator, converted, capacity - remaining);
        iconv_close(cd);
    }
    free(converted);
    return s;
}
DX_FN(CFStringCreateWithBytes);

static void adopt(struct cf_string *s, const void *buffer, const void *deallocator) {
    if (!s || !buffer) return;
    s->owned_buf = (void *)buffer;
    s->owned_by = deallocator ? d_CFRetain(deallocator) : NULL;
}
static struct cf_string *d_CFStringCreateWithBytesNoCopy(const void *allocator, const uint8_t *bytes,
                                                         CFIndex length, CFStringEncoding encoding,
                                                         Boolean external, const void *deallocator) {
    struct cf_string *s = d_CFStringCreateWithBytes(allocator, bytes, length, encoding, external);
    adopt(s, bytes, deallocator);
    return s;
}
DX_FN(CFStringCreateWithBytesNoCopy);

struct cf_string *d_CFStringCreateWithCharacters(const void *allocator,
                                                        const uint16_t *characters, CFIndex length) {
    if (length < 0 || length > LONG_MAX / (CFIndex)sizeof *characters) return NULL;
    /* UniChar is native-endian UTF-16 (little-endian on x86-64); preserve a leading U+FEFF. */
    return d_CFStringCreateWithBytes(allocator, (const uint8_t *)characters,
                                     length * (CFIndex)sizeof *characters, CF_UTF16LE, 0);
}
DX_FN(CFStringCreateWithCharacters);

static struct cf_string *d_CFStringCreateWithCharactersNoCopy(const void *allocator,
                                                              const uint16_t *characters, CFIndex length,
                                                              const void *deallocator) {
    struct cf_string *s = d_CFStringCreateWithCharacters(allocator, characters, length);
    adopt(s, characters, deallocator);
    return s;
}
DX_FN(CFStringCreateWithCharactersNoCopy);

struct cf_string *d_CFStringCreateWithCString(const void *allocator, const char *bytes,
                                              CFStringEncoding encoding) {
    return bytes ? d_CFStringCreateWithBytes(allocator, (const uint8_t *)bytes,
                                             strlen(bytes), encoding, 0) : NULL;
}
DX_FN(CFStringCreateWithCString);

struct cf_string *d_CFStringCreateCopy(const void *allocator, const struct cf_string *s) {
    s = CF_STR(s);
    if (!s || allocator == d_kCFAllocatorNull) return NULL;
    if (!s->mutable && cf_allocator(s->base.allocator) == cf_allocator(allocator)) {
        d_CFRetain(s);
        return (struct cf_string *)s;
    }
    return string_new(allocator, s->bytes, s->size);
}
DX_FN(CFStringCreateCopy);

CFIndex d_CFStringGetLength(const struct cf_string *s) {
    s = CF_STR(s);
    return s ? s->length : 0;
}
DX_FN(CFStringGetLength);

const char *d_CFStringGetCStringPtr(const struct cf_string *s, CFStringEncoding encoding) {
    s = CF_STR(s);
    if (!s || memchr(s->bytes, 0, s->size)) return NULL;
    if (encoding == CF_UTF8) return s->bytes;
    if ((encoding == CF_ASCII || encoding == CF_MAC_ROMAN || encoding == CF_LATIN1) &&
        s->size == (size_t)s->length) return s->bytes;
    return NULL;
}
DX_FN(CFStringGetCStringPtr);

CFIndex d_CFStringGetMaximumSizeForEncoding(CFIndex length, CFStringEncoding encoding) {
    int i = encoding_index(encoding);
    if (i < 0 || length < 0) return -1;
    CFIndex width = encodings[i].width;
    return length <= LONG_MAX / width ? length * width : -1;
}
DX_FN(CFStringGetMaximumSizeForEncoding);

static Boolean encode(const struct cf_string *s, CFStringEncoding encoding, Boolean external,
                      uint8_t loss, char *out, size_t *size) {
    const char *to = encoding_name(encoding);
    if (!s || !to) return 0;
    size_t remaining = *size;
    if (encoding == CF_UTF16 && external) {
        if (remaining < 2) return 0;
        *out++ = (char)0xff;
        *out++ = (char)0xfe;
        remaining -= 2;
    }
    if (encoding == CF_UTF32 && external) {
        if (remaining < 4) return 0;
        memcpy(out, "\xff\xfe\0", 4);
        out += 4;
        remaining -= 4;
    }
    if (encoding == CF_UTF8) {
        if (remaining < s->size) return 0;
        memcpy(out, s->bytes, s->size);
        *size = s->size;
        return 1;
    }
    if (own_codec(encoding)) {
        for (const char *p = s->bytes, *end = p + s->size; p < end;) {
            char one[16];
            size_t n = own_encode(encoding, utf8_next(&p, end), one);
            if (!n && loss) { one[0] = (char)loss; n = 1; }
            if (!n || n > remaining) return 0;
            memcpy(out, one, n);
            out += n;
            remaining -= n;
        }
        *size -= remaining;
        return 1;
    }
    iconv_t cd = iconv_open(to, "UTF-8");
    if (cd == (iconv_t)-1) return 0;
    char *in = s->bytes;
    size_t left = s->size;
    Boolean ok = 1;
    while (left && iconv(cd, &in, &left, &out, &remaining) == (size_t)-1) {
        if (errno != EILSEQ || !loss || !remaining) { ok = 0; break; }
        const char *next = in;
        utf8_next(&next, in + left);
        left -= next - in;
        in = (char *)next;
        *out++ = loss;
        remaining--;
    }
    if (ok && iconv(cd, NULL, NULL, &out, &remaining) == (size_t)-1) ok = 0; /* back to the initial shift state */
    iconv_close(cd);
    *size -= remaining;
    return ok;
}

/* A CFRange counts UTF-16 code units, while the backing buffer is UTF-8.
 * Walk each scalar, stopping when output cannot fit another unit (UTF-16)
 * or scalar (UTF-8/iconv). A NULL buffer or zero max_bytes performs a
 * size-only preflight without writing output. */
CFIndex d_CFStringGetBytes(const struct cf_string *s, CFRange range,
                                  CFStringEncoding encoding, uint8_t loss, Boolean external,
                                  uint8_t *buffer, CFIndex max_bytes, CFIndex *used_bytes) {
    if (used_bytes) *used_bytes = 0;
    s = CF_STR(s);
    const char *to = encoding_name(encoding);
    if (!s || !to || !cf_range_valid(range, s->length) || (buffer && max_bytes < 0)) return 0;
    if (!range.length) return 0;
    if (!buffer || max_bytes == 0) {
        buffer = NULL;
        max_bytes = LONG_MAX;
    }

    Boolean utf16 = encoding == CF_UTF16 || encoding == CF_UTF16LE || encoding == CF_UTF16BE;
    Boolean big_endian = encoding == CF_UTF16BE;
    CFIndex used = 0, converted = 0;
    if (encoding == CF_UTF16 && external) {
        if (max_bytes < 2) return 0;
        if (buffer) { buffer[0] = 0xff; buffer[1] = 0xfe; }
        used = 2;
    }
    if (encoding == CF_UTF32 && external) {
        if (max_bytes < 4) return 0;
        if (buffer) memcpy(buffer, "\xff\xfe\0", 4);
        used = 4;
    }

    iconv_t cd = (iconv_t)-1;
    Boolean own = own_codec(encoding);
    if (!utf16 && encoding != CF_UTF8 && !own) {
        cd = iconv_open(to, "UTF-8");
        if (cd == (iconv_t)-1) return 0;
    }
    const char *p = s->bytes, *end = p + s->size;
    CFIndex pos = 0, limit = range.location + range.length;
    while (p < end && pos < limit) {
        const char *start = p;
        uint32_t cp = utf8_next(&p, end);
        if (cp == UINT32_MAX) break;
        unsigned units = cp < 0x10000 ? 1 : 2;
        CFIndex next = pos + units;
        if (next <= range.location) { pos = next; continue; }
        unsigned first = pos < range.location ? (unsigned)(range.location - pos) : 0;
        unsigned last = next > limit ? (unsigned)(limit - pos) : units;
        pos = next;

        if (utf16) {
            uint16_t chars[2] = {(uint16_t)cp, 0};
            if (units == 2) {
                cp -= 0x10000;
                chars[0] = (uint16_t)(0xd800 + (cp >> 10));
                chars[1] = (uint16_t)(0xdc00 + (cp & 0x3ff));
            }
            while (first < last && max_bytes - used >= 2) {
                uint16_t ch = chars[first++];
                if (buffer) {
                    buffer[used] = (uint8_t)(big_endian ? ch >> 8 : ch & 0xff);
                    buffer[used + 1] = (uint8_t)(big_endian ? ch & 0xff : ch >> 8);
                }
                used += 2;
                converted++;
            }
            if (first < last) break;
            continue;
        }
        if (encoding == CF_UTF8) {
            CFIndex bytes = p - start;
            if (first || last != units || bytes > max_bytes - used) break;
            if (buffer) memcpy(buffer + used, start, (size_t)bytes);
            used += bytes;
            converted += units;
            continue;
        }
        char encoded[16];
        size_t left = (size_t)(p - start), available = sizeof encoded;
        char *in = (char *)start, *out = encoded;
        Boolean whole = !first && last == units;
        if (whole && own) out += own_encode(encoding, cp, encoded);
        if (whole && (own ? out > encoded : iconv(cd, &in, &left, &out, &available) != (size_t)-1)) {
            CFIndex bytes = out - encoded;
            if (bytes > max_bytes - used) break;
            if (buffer) memcpy(buffer + used, encoded, (size_t)bytes);
            used += bytes;
            converted += units;
        } else {
            if (!loss) break;
            while (first < last && used < max_bytes) {
                if (buffer) buffer[used] = loss;
                used++;
                converted++;
                first++;
            }
            if (first < last) break;
        }
    }
    if (cd != (iconv_t)-1) {
        /* back to the initial shift state */
        char reset[16], *out = reset;
        size_t available = sizeof reset;
        if (iconv(cd, NULL, NULL, &out, &available) != (size_t)-1 && out - reset <= max_bytes - used) {
            if (buffer) memcpy(buffer + used, reset, (size_t)(out - reset));
            used += out - reset;
        }
        iconv_close(cd);
    }
    if (used_bytes) *used_bytes = used;
    return converted;
}
DX_FN(CFStringGetBytes);

Boolean d_CFStringGetCString(const struct cf_string *s, char *buffer, CFIndex capacity,
                                    CFStringEncoding encoding) {
    s = CF_STR(s);
    size_t terminator = encoding == CF_UTF16 || encoding == CF_UTF16BE || encoding == CF_UTF16LE ? 2 :
        encoding == CF_UTF32 || encoding == CF_UTF32BE || encoding == CF_UTF32LE ? 4 : 1;
    if (!buffer || capacity < (CFIndex)terminator) return 0;
    size_t size = capacity - terminator;
    if (!encode(s, encoding, 0, 0, buffer, &size)) { buffer[0] = 0; return 0; }
    memset(buffer + size, 0, terminator);
    return 1;
}
DX_FN(CFStringGetCString);

static CFIndex d_CFStringGetMaximumSizeOfFileSystemRepresentation(const struct cf_string *s) {
    s = CF_STR(s);
    if (!s) return 0;
    return (CFIndex)(s->size + 1 > (size_t)s->length * 4 + 1 ? s->size + 1 : (size_t)s->length * 4 + 1);
}
DX_FN(CFStringGetMaximumSizeOfFileSystemRepresentation);

static Boolean d_CFStringGetFileSystemRepresentation(const struct cf_string *s, char *buffer, CFIndex maxBufLen) {
    return d_CFStringGetCString(s, buffer, maxBufLen, CF_UTF8);
}
DX_FN(CFStringGetFileSystemRepresentation);

static struct cf_string *d_CFStringCreateWithFileSystemRepresentation(const void *allocator, const char *buffer) {
    return buffer ? d_CFStringCreateWithCString(allocator, buffer, CF_UTF8) : NULL;
}
DX_FN(CFStringCreateWithFileSystemRepresentation);

struct cf_data *d_CFStringCreateExternalRepresentation(const void *allocator,
                                    const struct cf_string *s, CFStringEncoding encoding, uint8_t loss) {
    s = CF_STR(s);
    if (!s) return NULL;
    CFIndex max = d_CFStringGetMaximumSizeForEncoding(s->length, encoding);
    if (max < 0 || max > LONG_MAX - 4) return NULL;
    size_t size = encoding == CF_UTF8 ? s->size : (size_t)max + 4;
    char *bytes = malloc(size ? size : 1);
    if (!bytes) return NULL;
    struct cf_data *d = NULL;
    if (encode(s, encoding, 1, loss, bytes, &size))
        d = d_CFDataCreate(allocator, (const uint8_t *)bytes, size);
    free(bytes);
    return d;
}
DX_FN(CFStringCreateExternalRepresentation);

static struct cf_string *d_CFStringCreateFromExternalRepresentation(const void *allocator,
                                          const struct cf_data *d, CFStringEncoding encoding) {
    return d && d_CFGetTypeID(d) == CF_DATA ?
        d_CFStringCreateWithBytes(allocator, d_CFDataGetBytePtr(d), d_CFDataGetLength(d), encoding, 1) : NULL;
}
DX_FN(CFStringCreateFromExternalRepresentation);

void d_CFStringGetCharacters(const struct cf_string *s, CFRange range, uint16_t *buffer) {
    s = CF_STR(s);
    if (!s || !buffer || !cf_range_valid(range, s->length) || !range.length) return;
    const char *p = s->bytes, *end = p + s->size;
    CFIndex index = 0, limit = range.location + range.length;
    while (index < limit) {
        uint32_t cp = utf8_next(&p, end);
        if (cp >= 0x10000) {
            cp -= 0x10000;
            if (index >= range.location) *buffer++ = 0xd800 + (cp >> 10);
            if (++index == limit) break;
            cp = 0xdc00 + (cp & 0x3ff);
        }
        if (index >= range.location) *buffer++ = cp;
        index++;
    }
}
DX_FN(CFStringGetCharacters);

static const uint16_t *d_CFStringGetCharactersPtr(const struct cf_string *s) {
    /* Backing storage is UTF-8; NULL directs callers to CFStringGetCharacters. */
    (void)s;
    return NULL;
}
DX_FN(CFStringGetCharactersPtr);

uint16_t d_CFStringGetCharacterAtIndex(const struct cf_string *s, CFIndex index) {
    s = CF_STR(s);
    uint16_t unit = 0;
    d_CFStringGetCharacters(s, (CFRange){index, 1}, &unit);
    return unit;
}
DX_FN(CFStringGetCharacterAtIndex);

static pthread_once_t case_once = PTHREAD_ONCE_INIT;
static locale_t unicode_locale;
static void init_case_locale(void) { unicode_locale = newlocale(LC_CTYPE_MASK, "C.UTF-8", NULL); }

static uint32_t fold_case(uint32_t cp) {
    if (unicode_locale) return towlower_l(cp, unicode_locale);
    return cp >= 'A' && cp <= 'Z' ? cp + 'a' - 'A' : cp;
}

static Boolean ascii_only(const struct cf_string *s) {
    for (size_t i = 0; i < (size_t)s->size; i++)
        if (s->bytes[i] & 0x80) return 0;
    return 1;
}
CFIndex d_CFStringCompare(const struct cf_string *a, const struct cf_string *b, unsigned long options) {
    a = CF_STR(a);
    b = CF_STR(b);
    if (a == b) return 0;
    if (!a || !b) return a ? 1 : -1;
    Boolean insensitive = options & 1;
    if (insensitive && !(ascii_only(a) && ascii_only(b)))
        return d_CFStringCompareWithOptionsAndLocale(a, b, (CFRange){0, d_CFStringGetLength(a)}, options, NULL);
    if (insensitive) pthread_once(&case_once, init_case_locale);
    const char *p = a->bytes, *q = b->bytes;
    const char *pe = p + a->size, *qe = q + b->size;
    while (p < pe && q < qe) {
        if ((options & 64) && *p >= '0' && *p <= '9' && *q >= '0' && *q <= '9') {
            const char *pa = p, *qa = q;
            while (pa < pe && *pa == '0') pa++;
            while (qa < qe && *qa == '0') qa++;
            p = pa;
            q = qa;
            while (p < pe && *p >= '0' && *p <= '9') p++;
            while (q < qe && *q >= '0' && *q <= '9') q++;
            if (p - pa != q - qa) return p - pa < q - qa ? -1 : 1;
            int order = memcmp(pa, qa, p - pa);
            if (order) return order < 0 ? -1 : 1;
            continue;
        }
        uint32_t x = utf8_next(&p, pe), y = utf8_next(&q, qe);
        if (insensitive) { x = fold_case(x); y = fold_case(y); }
        if (x == y) continue;
        /* Order supplementary characters by their leading UTF-16 code unit. */
        if ((x >= 0x10000) != (y >= 0x10000)) {
            uint32_t xu = x >= 0x10000 ? 0xd800 + ((x - 0x10000) >> 10) : x;
            uint32_t yu = y >= 0x10000 ? 0xd800 + ((y - 0x10000) >> 10) : y;
            return xu < yu ? -1 : 1;
        }
        return x < y ? -1 : 1;
    }
    return (p < pe) - (q < qe);
}
DX_FN(CFStringCompare);

static Boolean d_CFStringHasPrefix(const struct cf_string *s, const struct cf_string *prefix) {
    s = CF_STR(s);
    prefix = CF_STR(prefix);
    return s && prefix && prefix->size <= s->size && !memcmp(s->bytes, prefix->bytes, prefix->size);
}
DX_FN(CFStringHasPrefix);

static Boolean d_CFStringHasSuffix(const struct cf_string *s, const struct cf_string *suffix) {
    s = CF_STR(s);
    suffix = CF_STR(suffix);
    return s && suffix && suffix->size <= s->size &&
           !memcmp(s->bytes + s->size - suffix->size, suffix->bytes, suffix->size);
}
DX_FN(CFStringHasSuffix);

struct cf_string *d_CFStringCreateMutable(const void *allocator, CFIndex max) {
    if (max < 0) return NULL;
    struct cf_string *s = string_new(allocator, "", 0);
    if (s) { s->mutable = 1; s->max_length = max; }
    return s;
}
DX_FN(CFStringCreateMutable);

struct cf_string *d_CFStringCreateMutableCopy(const void *allocator, CFIndex max,
                                                      const struct cf_string *original) {
    original = CF_STR(original);
    if (!original || max < 0 || (max && max < original->length)) return NULL;
    struct cf_string *s = string_new(allocator, original->bytes, original->size);
    if (s) { s->mutable = 1; s->max_length = max; }
    return s;
}
DX_FN(CFStringCreateMutableCopy);

static size_t byte_offset(const struct cf_string *s, CFIndex index) {
    /* The end, and any index in ASCII text (a byte per character), need no
     * walk: appending and indexing stay linear overall. */
    if (index == s->length) return s->size;
    if (s->size == (size_t)s->length) return index >= 0 && index <= s->length ? (size_t)index : SIZE_MAX;
    const char *p = s->bytes, *end = p + s->size;
    while (index > 0) {
        index -= utf8_next(&p, end) >= 0x10000 ? 2 : 1;
        if (index < 0) return SIZE_MAX;
    }
    return p - s->bytes;
}

void d_CFStringReplace(struct cf_string *s, CFRange range, const struct cf_string *replacement) {
    s = CF_STR(s);
    replacement = CF_STR(replacement);
    if (!s || !s->mutable || !replacement || !cf_range_valid(range, s->length)) return;
    if (replacement->length > LONG_MAX - (s->length - range.length)) return;
    CFIndex length = s->length - range.length + replacement->length;
    if (s->max_length && length > s->max_length) return;
    size_t start = byte_offset(s, range.location), end = byte_offset(s, range.location + range.length);
    if (start == SIZE_MAX || end == SIZE_MAX ||
        replacement->size > (size_t)LONG_MAX - (s->size - (end - start))) return;
    size_t size = s->size - (end - start) + replacement->size;
    if (start == s->size && end == s->size && replacement != s) {
        /* An append: grow the buffer geometrically and add at the end. */
        size_t cap = s->capacity ? s->capacity : s->size + 1;
        if (size + 1 > cap) {
            size_t want = cap * 2 > size + 1 ? cap * 2 : size + 1;
            char *grown = realloc(s->bytes, want);
            if (!grown) return;
            s->bytes = grown;
            cap = want;
        }
        memcpy(s->bytes + start, replacement->bytes, replacement->size);
        s->bytes[size] = 0;
        s->capacity = cap;
        s->size = size;
        s->length = length;
        return;
    }
    char *bytes = malloc(size + 1);
    if (!bytes) return;
    memcpy(bytes, s->bytes, start);
    memcpy(bytes + start, replacement->bytes, replacement->size);
    memcpy(bytes + start + replacement->size, s->bytes + end, s->size - end + 1);
    free(s->bytes);
    s->bytes = bytes;
    s->size = size;
    s->length = length;
    s->capacity = 0;
}
DX_FN(CFStringReplace);

void d_CFStringAppend(struct cf_string *s, const struct cf_string *suffix) {
    s = CF_STR(s);
    suffix = CF_STR(suffix);
    if (s) d_CFStringReplace(s, (CFRange){s->length, 0}, suffix);
}
DX_FN(CFStringAppend);

static void d_CFStringAppendCString(struct cf_string *s, const char *suffix, CFStringEncoding encoding) {
    s = CF_STR(s);
    struct cf_string *addition = d_CFStringCreateWithCString(NULL, suffix, encoding);
    d_CFStringAppend(s, addition);
    d_CFRelease(addition);
}
DX_FN(CFStringAppendCString);

static void d_CFStringDelete(struct cf_string *s, CFRange range) {
    s = CF_STR(s);
    d_CFStringReplace(s, range, d___CFStringMakeConstantString(""));
}
DX_FN(CFStringDelete);

void d_CFStringSetString(struct cf_string *s, const struct cf_string *replacement) {
    s = CF_STR(s);
    replacement = CF_STR(replacement);
    if (s) d_CFStringReplace(s, (CFRange){0, s->length}, replacement);
}
DX_FN(CFStringSetString);

static struct cf_string **const_tab;
static size_t const_cap, const_count;
static pthread_mutex_t constant_lock = PTHREAD_MUTEX_INITIALIZER;

static size_t cstr_hash(const char *s, size_t len) {
    size_t h = 14695981039346656037ULL;
    for (size_t i = 0; i < len; i++) { h ^= (unsigned char)s[i]; h *= 1099511628211ULL; }
    return h;
}

struct cf_string *d___CFStringMakeConstantString(const char *bytes) {
    if (!bytes) return NULL;
    size_t len = strlen(bytes);
    size_t h = cstr_hash(bytes, len);
    pthread_mutex_lock(&constant_lock);
    if (const_count * 2 >= const_cap) {
        size_t ncap = const_cap ? const_cap * 2 : 256;
        struct cf_string **nt = calloc(ncap, sizeof *nt);
        if (nt) {
            for (size_t i = 0; i < const_cap; i++) {
                if (!const_tab[i]) continue;
                size_t j = cstr_hash(const_tab[i]->bytes, const_tab[i]->size) & (ncap - 1);
                while (nt[j]) j = (j + 1) & (ncap - 1);
                nt[j] = const_tab[i];
            }
            free(const_tab);
            const_tab = nt;
            const_cap = ncap;
        }
    }
    struct cf_string *res = NULL;
    if (const_cap) {
        size_t i = h & (const_cap - 1);
        while (const_tab[i]) {
            if (const_tab[i]->size == len && memcmp(const_tab[i]->bytes, bytes, len) == 0) {
                res = const_tab[i];
                break;
            }
            i = (i + 1) & (const_cap - 1);
        }
        if (!res) {
            res = string_new(NULL, bytes, len);
            if (res) {
                atomic_store_explicit(&res->base.refs, LONG_MAX, memory_order_relaxed);
                const_tab[i] = res;
                const_count++;
            }
        }
    }
    pthread_mutex_unlock(&constant_lock);
    return res;
}
DX_FN(__CFStringMakeConstantString);

/* A constant string emitted by the compiler (@"..." or CFSTR("...")):
 * { isa, flags, bytes, length }. Build its CF counterpart once; it lives
 * forever, like the constant. */
struct cf_string *cf_string_from_constant(const void *constant) {
    const struct {
        void *isa;
        uint64_t flags;
        const char *bytes;
        long length;
    } *k = constant;
    struct cf_string *s;
    if ((k->flags & 0xff) == 0xd0) /* UTF-16 contents */
        s = d_CFStringCreateWithBytes(NULL, (const uint8_t *)k->bytes, k->length * 2, CF_UTF16LE, 0);
    else {
        s = string_new(NULL, k->bytes, (size_t)k->length);
        if (!s) s = d_CFStringCreateWithBytes(NULL, (const uint8_t *)k->bytes, k->length, CF_LATIN1, 0);
    }
    if (!s) s = string_new(NULL, "", 0);
    atomic_store(&s->base.refs, LONG_MAX);
    return s;
}
