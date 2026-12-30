/* CFURL: the object, file paths, and path components. The parts of a URL
 * are in url_parts.c, what is known of the file it names in url_resources.c. */
#define _GNU_SOURCE
#include <ctype.h>
#include <string.h>
#include <unistd.h>

#include "cf_internal.h"

static void url_destroy(void *object) {
    struct cf_url *url = object;
    d_CFRelease(url->string);
    d_CFRelease(url->relative_to);
}
static Boolean url_equal(const void *left, const void *right) {
    const struct cf_url *a = left, *b = right;
    return d_CFEqual(a->string, b->string) && d_CFEqual(a->relative_to, b->relative_to);
}
static CFHashCode url_hash(const void *object) {
    const struct cf_url *url = object;
    return d_CFHash(url->string) ^ d_CFHash(url->relative_to);
}
static struct cf_string *url_desc(const void *object) {
    return d_CFStringCreateCopy(NULL, ((const struct cf_url *)object)->string);
}
static const struct cf_ops url_ops = {.destroy = url_destroy, .equal = url_equal, .hash = url_hash,
                                      .describe = url_desc};
CF_TYPE_ID(CFURL, CF_URL);

static const char *url_scheme_end(const char *p) {
    if (!isalpha((unsigned char)*p)) return NULL;
    p++;
    while (*p && (isalnum((unsigned char)*p) || *p == '+' || *p == '-' || *p == '.')) p++;
    return *p == ':' ? p : NULL;
}

struct cf_url *d_CFURLCreateWithString(const void *allocator, const struct cf_string *string,
                                              const struct cf_url *base) {
    string = CF_STR(string);
    const char *s = d_CFStringGetCStringPtr(string, CF_UTF8);
    if (!s) return NULL;
    struct cf_url *url = cf_alloc(allocator, sizeof *url, CF_URL, &url_ops);
    if (!url) return NULL;
    url->string = d_CFStringCreateCopy(allocator, string);
    if (!url->string) { d_CFRelease(url); return NULL; }
    if (!url_scheme_end(s)) url->relative_to = d_CFRetain(base);
    return url;
}
DX_FN(CFURLCreateWithString);

struct cf_url *cf_file_url(const void *allocator, const char *path, Boolean dir,
                           const struct cf_url *base) {
    static const char prefix[] = "file://";
    size_t n = strlen(path);
    if (!n || n > (SIZE_MAX - sizeof prefix - 2) / 3) return NULL;
    char *text = malloc(3 * n + sizeof prefix + 2);
    if (!text) return NULL;
    char *out = text;
    if (*path == '/') {
        memcpy(out, prefix, sizeof prefix - 1);
        out += sizeof prefix - 1;
    }
    for (const unsigned char *p = (const unsigned char *)path; *p; p++) {
        unsigned char c = *p;
        if ((c < 128 && isalnum(c)) || c == '-' || c == '_' || c == '.' || c == '~' || c == '/') {
            *out++ = c;
        } else {
            *out++ = '%';
            *out++ = cf_hex[c >> 4];
            *out++ = cf_hex[c & 15];
        }
    }
    if (dir && out[-1] != '/') *out++ = '/';
    *out = 0;
    struct cf_string *s = d_CFStringCreateWithCString(NULL, text, CF_UTF8);
    struct cf_url *url = d_CFURLCreateWithString(allocator, s, base);
    d_CFRelease(s);
    free(text);
    return url;
}

struct cf_url *d_CFURLCreateWithFileSystemPath(const void *allocator,
                                                      const struct cf_string *path, CFIndex style,
                                                      Boolean dir) {
    path = CF_STR(path);
    const char *text = d_CFStringGetCStringPtr(path, CF_UTF8);
    if (style != 0 || !text || !*text) return NULL;
    if (*text == '/') return cf_file_url(allocator, text, dir, NULL);
    char *cwd = getcwd(NULL, 0);
    struct cf_url *base = cwd ? cf_file_url(NULL, cwd, 1, NULL) : NULL;
    free(cwd);
    if (!base) return NULL;
    struct cf_url *url = cf_file_url(allocator, text, dir, base);
    d_CFRelease(base);
    return url;
}
DX_FN(CFURLCreateWithFileSystemPath);

const struct cf_string *d_CFURLGetString(const struct cf_url *url) { return url ? url->string : NULL; }
DX_FN(CFURLGetString);

const struct cf_url *d_CFURLGetBaseURL(const struct cf_url *url) {
    return url ? url->relative_to : NULL;
}
DX_FN(CFURLGetBaseURL);

char *cf_url_path(const struct cf_url *url, Boolean resolve) {
    if (!url) return NULL;
    const char *text = d_CFStringGetCStringPtr(url->string, CF_UTF8);
    const char *scheme = url_scheme_end(text);
    if (scheme) {
        if (scheme - text != 4 || strncasecmp(text, "file", 4)) return NULL;
        text = scheme + 1;
    }
    if (text[0] == '/' && text[1] == '/') {
        const char *slash = strchr(text + 2, '/');
        if (!slash || (slash != text + 2 &&
                       (slash - text != 11 || strncasecmp(text + 2, "localhost", 9)))) return NULL;
        text = slash;
    }
    size_t n = strcspn(text, "?#");
    char *base = NULL;
    size_t prefix = 0;
    if (resolve && url->relative_to && *text != '/') {
        base = cf_url_path(url->relative_to, 1);
        if (!base) return NULL;
        char *slash = strrchr(base, '/');
        if (slash) prefix = slash - base + 1;
    }
    if (n >= SIZE_MAX - prefix) { free(base); return NULL; }
    char *path = malloc(prefix + n + 1);
    if (!path) { free(base); return NULL; }
    if (prefix) memcpy(path, base, prefix);
    free(base);
    char *out = path + prefix;
    for (size_t i = 0; i < n; i++) {
        unsigned char c = text[i];
        if (c == '%' && n - i >= 3) {
            int hi = cf_hex_value(text[i + 1]), lo = cf_hex_value(text[i + 2]);
            if (hi >= 0 && lo >= 0) {
                c = (hi << 4) | lo;
                if (!c) { free(path); return NULL; }
                i += 2;
            }
        }
        *out++ = c;
    }
    *out = 0;
    return path;
}

static struct cf_string *d_CFURLCopyFileSystemPath(const struct cf_url *url, CFIndex style) {
    if (style != 0) return NULL;
    char *path = cf_url_path(url, 0);
    if (!path) return NULL;
    size_t size = strlen(path);
    if (size > 1 && path[size - 1] == '/') path[size - 1] = 0;
    struct cf_string *s = d_CFStringCreateWithCString(NULL, path, CF_UTF8);
    free(path);
    return s;
}
DX_FN(CFURLCopyFileSystemPath);

Boolean d_CFURLGetFileSystemRepresentation(const struct cf_url *url, Boolean resolve,
                                                  uint8_t *buffer, CFIndex capacity) {
    if (!buffer || capacity <= 0) return 0;
    char *path = cf_url_path(url, resolve);
    if (!path) return 0;
    size_t size = strlen(path);
    if (size > 1 && path[size - 1] == '/') path[--size] = 0;
    Boolean fits = size < (size_t)capacity;
    if (fits) memcpy(buffer, path, size + 1);
    free(path);
    return fits;
}
DX_FN(CFURLGetFileSystemRepresentation);

struct cf_url *d_CFURLCreateFromFileSystemRepresentation(const void *allocator, const uint8_t *buf,
                                                         CFIndex bufLen, Boolean isDirectory) {
    if (!buf || bufLen < 0) return NULL;
    char *p = malloc((size_t)bufLen + 1);
    if (!p) return NULL;
    memcpy(p, buf, (size_t)bufLen);
    p[bufLen] = 0;
    struct cf_string *s = d_CFStringCreateWithCString(allocator, p, CF_UTF8);
    free(p);
    if (!s) return NULL;
    struct cf_url *u = d_CFURLCreateWithFileSystemPath(allocator, s, 0, isDirectory);
    d_CFRelease(s);
    return u;
}
DX_FN(CFURLCreateFromFileSystemRepresentation);

static struct cf_string *d_CFURLCopyLastPathComponent(const struct cf_url *url) {
    char *path = cf_url_path(url, 0);
    if (!path) return NULL;
    size_t len = strlen(path);
    while (len > 1 && path[len - 1] == '/') path[--len] = 0;
    const char *slash = strrchr(path, '/');
    const char *last = (slash && slash[1]) ? slash + 1 : path;
    struct cf_string *s = d_CFStringCreateWithCString(NULL, last, CF_UTF8);
    free(path);
    return s;
}
DX_FN(CFURLCopyLastPathComponent);

static struct cf_url *d_CFURLCreateCopyAppendingPathComponent(const void *allocator, const struct cf_url *url,
                                                              const struct cf_string *component, Boolean isDirectory) {
    char *base = cf_url_path(url, 0);
    if (!base) return NULL;
    component = CF_STR(component);
    char comp[1024] = {0};
    if (component) d_CFStringGetCString(component, comp, sizeof comp, CF_UTF8);
    size_t bl = strlen(base);
    while (bl > 1 && base[bl - 1] == '/') base[--bl] = 0;
    size_t need = bl + 1 + strlen(comp) + 2;
    char *joined = malloc(need);
    if (!joined) { free(base); return NULL; }
    snprintf(joined, need, "%s%s%s", base, (bl == 1 && base[0] == '/') ? "" : "/", comp);
    free(base);
    struct cf_string *s = d_CFStringCreateWithCString(allocator, joined, CF_UTF8);
    free(joined);
    if (!s) return NULL;
    struct cf_url *u = d_CFURLCreateWithFileSystemPath(allocator, s, 0, isDirectory);
    d_CFRelease(s);
    return u;
}
DX_FN(CFURLCreateCopyAppendingPathComponent);

static struct cf_url *d_CFURLCreateCopyDeletingLastPathComponent(const void *allocator, const struct cf_url *url) {
    char *base = cf_url_path(url, 0);
    if (!base) return NULL;
    size_t bl = strlen(base);
    while (bl > 1 && base[bl - 1] == '/') base[--bl] = 0;
    char *slash = strrchr(base, '/');
    if (slash) {
        if (slash == base) slash[1] = 0;
        else *slash = 0;
    }
    struct cf_string *s = d_CFStringCreateWithCString(allocator, base, CF_UTF8);
    free(base);
    if (!s) return NULL;
    struct cf_url *u = d_CFURLCreateWithFileSystemPath(allocator, s, 0, 1);
    d_CFRelease(s);
    return u;
}
DX_FN(CFURLCreateCopyDeletingLastPathComponent);

static struct cf_url *d_CFURLCreateFilePathURL(const void *allocator, const struct cf_url *url, const void **error) {
    (void)allocator;
    if (error) *error = NULL;
    return url ? (struct cf_url *)d_CFRetain(url) : NULL;
}
DX_FN(CFURLCreateFilePathURL);

static struct cf_url *d_CFURLCreateFileReferenceURL(const void *allocator, const struct cf_url *url, const void **error) {
    (void)allocator;
    if (error) *error = NULL;
    return url ? (struct cf_url *)d_CFRetain(url) : NULL;
}
DX_FN(CFURLCreateFileReferenceURL);

/* ---- in a property list, as the Dock keeps its items ---- */

struct cf_url *d_CFURLCreateWithFileSystemPathRelativeToBase(const void *, const struct cf_string *, CFIndex, Boolean, const struct cf_url *);
enum { WHOLE_URL = 15 }; /* smaller numbers are path styles */
#define KEY(text) d___CFStringMakeConstantString(text)

static struct cf_dict *d__CFURLCopyPropertyListRepresentation(const struct cf_url *url) {
    if (!url) return NULL;
    int32_t type = WHOLE_URL;
    struct cf_dict *d = d_CFDictionaryCreateMutable(NULL, 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    struct cf_number *number = d_CFNumberCreate(NULL, 3 /* kCFNumberSInt32Type */, &type);
    d_CFDictionarySetValue(d, KEY("_CFURLString"), url->string);
    d_CFDictionarySetValue(d, KEY("_CFURLStringType"), number);
    d_CFRelease(number);
    struct cf_dict *base = d__CFURLCopyPropertyListRepresentation(url->relative_to);
    if (base) d_CFDictionarySetValue(d, KEY("_CFURLBaseURL"), base);
    d_CFRelease(base);
    return d;
}
DX_EXPORT("__CFURLCopyPropertyListRepresentation", d__CFURLCopyPropertyListRepresentation);
static struct cf_url *d__CFURLCreateFromPropertyListRepresentation(const void *allocator, const struct cf_dict *d) {
    if (!d || d_CFGetTypeID(d) != CF_DICTIONARY) return NULL;
    const struct cf_string *text = d_CFDictionaryGetValue(d, KEY("_CFURLString"));
    const struct cf_number *number = d_CFDictionaryGetValue(d, KEY("_CFURLStringType"));
    int32_t type = 0;
    if (!text || d_CFGetTypeID(text) != CF_STRING || !number || d_CFGetTypeID(number) != CF_NUMBER || !d_CFNumberGetValue(number, 3, &type))
        return NULL;
    struct cf_url *base = d__CFURLCreateFromPropertyListRepresentation(allocator, d_CFDictionaryGetValue(d, KEY("_CFURLBaseURL")));
    CFIndex n = d_CFStringGetLength(text);
    Boolean dir = n && d_CFStringGetCharacterAtIndex(text, n - 1) == (type == 1 ? ':' : type == 2 ? '\\' : '/');
    struct cf_url *url = type == WHOLE_URL ? d_CFURLCreateWithString(allocator, text, base)
                         : d_CFURLCreateWithFileSystemPathRelativeToBase(allocator, text, type, dir, base);
    d_CFRelease(base);
    return url;
}
DX_EXPORT("__CFURLCreateFromPropertyListRepresentation", d__CFURLCreateFromPropertyListRepresentation);
