/* CFURL components, percent escapes, and URLs from bytes. A URL's string
 * is kept as given (url.c); it is split here by RFC 3986. A relative URL
 * takes its scheme and authority from its base. */
#define _GNU_SOURCE
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "cf.h"

struct cf_url;
struct cf_url *d_CFURLCreateWithString(const void *, const struct cf_string *, const struct cf_url *);
struct cf_url *d_CFURLCreateWithFileSystemPath(const void *, const struct cf_string *, CFIndex, Boolean);
const struct cf_string *d_CFURLGetString(const struct cf_url *);
const struct cf_url *d_CFURLGetBaseURL(const struct cf_url *);
Boolean d_CFURLGetFileSystemRepresentation(const struct cf_url *, Boolean, uint8_t *, CFIndex);

struct span { const char *at; size_t n; }; /* at is NULL when the part is absent */
struct parts { struct span scheme, authority, user, password, host, port, path, query, fragment; };

static struct parts split(const char *s) {
    struct parts p = {0};
    size_t n = strcspn(s, ":/?#");
    if (n && s[n] == ':' && isalpha((unsigned char)*s)) {
        p.scheme = (struct span){s, n};
        s += n + 1;
    }
    if (s[0] == '/' && s[1] == '/') {
        s += 2;
        p.authority = (struct span){s, strcspn(s, "/?#")};
        const char *a = s, *end = s + p.authority.n, *at = memrchr(a, '@', p.authority.n);
        if (at) {
            const char *colon = memchr(a, ':', (size_t)(at - a));
            p.user = (struct span){a, (size_t)((colon ? colon : at) - a)};
            if (colon) p.password = (struct span){colon + 1, (size_t)(at - colon - 1)};
            a = at + 1;
        }
        const char *bracket = *a == '[' ? memchr(a, ']', (size_t)(end - a)) : NULL;
        const char *colon = memchr(bracket ? bracket : a, ':', (size_t)(end - (bracket ? bracket : a)));
        p.host = bracket ? (struct span){a + 1, (size_t)(bracket - a - 1)} : (struct span){a, (size_t)((colon ? colon : end) - a)};
        if (colon && colon + 1 < end) p.port = (struct span){colon + 1, (size_t)(end - colon - 1)};
        s = end;
    }
    p.path = (struct span){s, strcspn(s, "?#")};
    s += p.path.n;
    if (*s == '?') {
        p.query = (struct span){s + 1, strcspn(s + 1, "#")};
        s = p.query.at + p.query.n;
    }
    if (*s == '#') p.fragment = (struct span){s + 1, strlen(s + 1)};
    return p;
}
static const char *text_of(const struct cf_url *url) {
    return url ? d_CFStringGetCStringPtr(d_CFURLGetString(url), CF_UTF8) : NULL;
}
static struct parts parts_of(const struct cf_url *url) {
    const char *s = text_of(url);
    return s ? split(s) : (struct parts){0};
}
/* Where a relative URL's scheme and authority come from: the nearest URL up
 * the chain of bases that has them, the authority from no further than the
 * scheme. */
static struct parts origin_of(const struct cf_url *url) {
    struct parts found = parts_of(url);
    while (!found.scheme.at && url && (url = d_CFURLGetBaseURL(url))) {
        struct parts p = parts_of(url);
        found.scheme = p.scheme;
        if (found.authority.at) continue;
        found.authority = p.authority;
        found.user = p.user;
        found.password = p.password;
        found.host = p.host;
        found.port = p.port;
    }
    return found;
}
static Boolean decomposable(const struct parts *p) {
    return !p->scheme.at || p->authority.at || (p->path.n && *p->path.at == '/');
}

static int hex(char c) {
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}
static struct cf_string *make(struct span s) {
    return s.at ? d_CFStringCreateWithBytes(NULL, (const uint8_t *)s.at, (CFIndex)s.n, CF_UTF8, 0) : NULL;
}
/* With percent escapes replaced, except those of characters in `keep`. */
static struct cf_string *make_unescaped(struct span s, const char *keep, CFStringEncoding encoding) {
    if (!s.at) return NULL;
    char *out = malloc(s.n + 1);
    size_t n = 0;
    if (!out) return NULL;
    for (size_t i = 0; i < s.n; i++) {
        int hi = -1, lo = -1;
        if (s.at[i] == '%' && i + 2 < s.n) { hi = hex(s.at[i + 1]); lo = hex(s.at[i + 2]); }
        char c = (char)(hi << 4 | lo);
        if (hi >= 0 && lo >= 0 && !(c && strchr(keep, c))) {
            out[n++] = c;
            i += 2;
        } else {
            out[n++] = s.at[i];
        }
    }
    struct cf_string *r = d_CFStringCreateWithBytes(NULL, (const uint8_t *)out, (CFIndex)n, encoding, 0);
    free(out);
    return r;
}

/* ---- components ------------------------------------------------------------------------ */

static Boolean d_CFURLCanBeDecomposed(const struct cf_url *url) {
    struct parts p = parts_of(url);
    return url && decomposable(&p);
}
DX_FN(CFURLCanBeDecomposed);
static struct cf_string *d_CFURLCopyScheme(const struct cf_url *url) { return make(origin_of(url).scheme); }
DX_FN(CFURLCopyScheme);
static struct cf_string *d_CFURLCopyNetLocation(const struct cf_url *url) {
    struct span a = origin_of(url).authority;
    return a.n ? make(a) : NULL;
}
DX_FN(CFURLCopyNetLocation);
static struct cf_string *d_CFURLCopyHostName(const struct cf_url *url) {
    struct span h = origin_of(url).host;
    return h.n ? make_unescaped(h, "", CF_UTF8) : NULL;
}
DX_FN(CFURLCopyHostName);
static int32_t d_CFURLGetPortNumber(const struct cf_url *url) {
    struct span p = origin_of(url).port;
    long n = -1;
    for (size_t i = 0; i < p.n; i++) {
        if (!isdigit((unsigned char)p.at[i]) || n > 65535) return -1;
        n = (n < 0 ? 0 : n * 10) + (p.at[i] - '0');
    }
    return (int32_t)n;
}
DX_FN(CFURLGetPortNumber);
static struct cf_string *d_CFURLCopyUserName(const struct cf_url *url) { return make_unescaped(origin_of(url).user, "", CF_UTF8); }
DX_FN(CFURLCopyUserName);
static struct cf_string *d_CFURLCopyPassword(const struct cf_url *url) { return make_unescaped(origin_of(url).password, "", CF_UTF8); }
DX_FN(CFURLCopyPassword);
static struct cf_string *d_CFURLCopyPath(const struct cf_url *url) {
    struct parts p = parts_of(url);
    return url && decomposable(&p) ? make(p.path) : NULL;
}
DX_FN(CFURLCopyPath);
static struct cf_string *d_CFURLCopyStrictPath(const struct cf_url *url, Boolean *absolute) {
    struct parts p = parts_of(url);
    Boolean slash = p.path.n && *p.path.at == '/';
    if (absolute) *absolute = slash;
    if (!url || !decomposable(&p)) return NULL;
    return make((struct span){p.path.at + slash, p.path.n - slash});
}
DX_FN(CFURLCopyStrictPath);
static Boolean d_CFURLHasDirectoryPath(const struct cf_url *url) {
    struct span p = parts_of(url).path;
    if (!p.n) return 0;
    const char *last = memrchr(p.at, '/', p.n);
    last = last ? last + 1 : p.at;
    size_t n = (size_t)(p.at + p.n - last);
    return !n || (n == 1 && last[0] == '.') || (n == 2 && last[0] == '.' && last[1] == '.');
}
DX_FN(CFURLHasDirectoryPath);
/* Everything after the path; the whole of a URL that has no path. */
static struct cf_string *d_CFURLCopyResourceSpecifier(const struct cf_url *url) {
    struct parts p = parts_of(url);
    const char *s = text_of(url);
    if (!s) return NULL;
    const char *from = decomposable(&p) ? p.path.at + p.path.n : p.scheme.at + p.scheme.n + 1;
    return *from ? make((struct span){from, strlen(from)}) : NULL;
}
DX_FN(CFURLCopyResourceSpecifier);
static struct cf_string *copy_escaped(struct span s, const struct cf_string *keep) {
    /* NULL: leave every escape; "": replace them all */
    if (!keep) return make(s);
    const char *k = d_CFStringGetCStringPtr(keep, CF_UTF8);
    return make_unescaped(s, k ? k : "", CF_UTF8);
}
static struct cf_string *d_CFURLCopyQueryString(const struct cf_url *url, const struct cf_string *keep) {
    return copy_escaped(parts_of(url).query, keep);
}
DX_FN(CFURLCopyQueryString);
static struct cf_string *d_CFURLCopyFragment(const struct cf_url *url, const struct cf_string *keep) {
    return copy_escaped(parts_of(url).fragment, keep);
}
DX_FN(CFURLCopyFragment);
/* RFC 3986 has no parameter part: ";..." belongs to the path. */
static struct cf_string *d_CFURLCopyParameterString(const struct cf_url *url, const struct cf_string *keep) {
    (void)url; (void)keep;
    return NULL;
}
DX_FN(CFURLCopyParameterString);

static struct span last_component(struct span p) {
    while (p.n > 1 && p.at[p.n - 1] == '/') p.n--;
    const char *slash = p.n ? memrchr(p.at, '/', p.n) : NULL;
    return slash ? (struct span){slash + 1, (size_t)(p.at + p.n - slash - 1)} : p;
}
static struct span extension(struct span p) {
    struct span last = last_component(p);
    const char *dot = last.n ? memrchr(last.at, '.', last.n) : NULL;
    if (!dot || dot == last.at || dot + 1 == last.at + last.n) return (struct span){0};
    return (struct span){dot + 1, (size_t)(last.at + last.n - dot - 1)};
}
static struct cf_string *d_CFURLCopyPathExtension(const struct cf_url *url) {
    return make_unescaped(extension(parts_of(url).path), "", CF_UTF8);
}
DX_FN(CFURLCopyPathExtension);
static struct cf_url *with_pieces(const void *allocator, const struct cf_url *url, struct span a, const char *middle, const char *rest) {
    char *joined = NULL;
    if (asprintf(&joined, "%.*s%s%s", (int)a.n, a.at, middle, rest) < 0) return NULL;
    struct cf_string *s = d_CFStringCreateWithCString(NULL, joined, CF_UTF8);
    struct cf_url *r = d_CFURLCreateWithString(allocator, s, d_CFURLGetBaseURL(url));
    d_CFRelease(s);
    free(joined);
    return r;
}
static struct cf_url *d_CFURLCreateCopyDeletingPathExtension(const void *allocator, const struct cf_url *url) {
    const char *s = text_of(url);
    if (!s) return NULL;
    struct span e = extension(split(s).path);
    if (!e.at) return (struct cf_url *)d_CFRetain(url);
    return with_pieces(allocator, url, (struct span){s, (size_t)(e.at - 1 - s)}, "", e.at + e.n);
}
DX_FN(CFURLCreateCopyDeletingPathExtension);

/* ---- percent escapes ----------------------------------------------------------------------- */

static struct cf_string *d_CFURLCreateStringByReplacingPercentEscapesUsingEncoding(const void *allocator,
        const struct cf_string *s, const struct cf_string *keep, CFStringEncoding encoding) {
    s = CF_STR(s);
    if (!s) return NULL;
    if (!keep) return d_CFStringCreateCopy(allocator, s);
    const char *direct = d_CFStringGetCStringPtr(s, CF_UTF8), *k = d_CFStringGetCStringPtr(keep, CF_UTF8);
    return direct ? make_unescaped((struct span){direct, strlen(direct)}, k ? k : "", encoding) : NULL;
}
DX_FN(CFURLCreateStringByReplacingPercentEscapesUsingEncoding);
static struct cf_string *d_CFURLCreateStringByReplacingPercentEscapes(const void *allocator, const struct cf_string *s,
                                                                      const struct cf_string *keep) {
    return d_CFURLCreateStringByReplacingPercentEscapesUsingEncoding(allocator, s, keep, CF_UTF8);
}
DX_FN(CFURLCreateStringByReplacingPercentEscapes);

static Boolean contains(const struct cf_string *set, unsigned char c) {
    const char *k = set ? d_CFStringGetCStringPtr(set, CF_UTF8) : NULL;
    return k && c && c < 128 && strchr(k, c);
}
static struct cf_string *d_CFURLCreateStringByAddingPercentEscapes(const void *allocator, const struct cf_string *s,
        const struct cf_string *leave, const struct cf_string *also, CFStringEncoding encoding) {
    s = CF_STR(s);
    CFIndex max = s ? d_CFStringGetMaximumSizeForEncoding(d_CFStringGetLength(s), encoding) : -1;
    char *in = max >= 0 ? malloc((size_t)max + 4) : NULL, *out = in ? malloc((size_t)max * 3 + 4) : NULL, *w = out;
    struct cf_string *r = NULL;
    CFIndex n = 0;
    if (out) d_CFStringGetBytes(s, (CFRange){0, d_CFStringGetLength(s)}, encoding, 0, 0, (uint8_t *)in, max + 1, &n);
    for (CFIndex i = 0; out && i < n; i++) {
        unsigned char c = (unsigned char)in[i];
        /* Characters a URL may hold unescaped, '%' and '#' not among them. */
        Boolean legal = c < 128 && (isalnum(c) || strchr("-._~:/?@!$&'()*+,;=", c)) && c;
        if ((legal || contains(leave, c)) && !contains(also, c)) *w++ = (char)c;
        else w += sprintf(w, "%%%02X", c);
    }
    if (out) r = d_CFStringCreateWithBytes(allocator, (const uint8_t *)out, w - out, CF_ASCII, 0);
    free(in);
    free(out);
    return r;
}
DX_FN(CFURLCreateStringByAddingPercentEscapes);

static struct cf_url *d_CFURLCreateCopyAppendingPathExtension(const void *allocator, const struct cf_url *url,
                                                              const struct cf_string *ext) {
    const char *s = text_of(url);
    if (!s || !ext) return NULL;
    struct span path = split(s).path;
    size_t n = path.n;
    while (n > 1 && path.at[n - 1] == '/') n--;
    struct cf_string *escaped = d_CFURLCreateStringByAddingPercentEscapes(NULL, ext, NULL, d___CFStringMakeConstantString("/?;"), CF_UTF8);
    const char *e = d_CFStringGetCStringPtr(escaped, CF_UTF8);
    char *middle = NULL;
    struct cf_url *r = NULL;
    if (e && asprintf(&middle, ".%s", e) >= 0)
        r = with_pieces(allocator, url, (struct span){s, (size_t)(path.at + n - s)}, middle, path.at + n);
    free(middle);
    d_CFRelease(escaped);
    return r;
}
DX_FN(CFURLCreateCopyAppendingPathExtension);

/* ---- resolving against the base ---------------------------------------------------------------- */

/* RFC 3986, 5.2.4, in place. A path with no root keeps the ".." it cannot resolve. */
static void remove_dots(char *path) {
    Boolean rooted = *path == '/';
    char *start = path + rooted, *out = start; /* at the start, or after a slash */
    for (const char *in = start;;) {
        size_t n = strcspn(in, "/");
        Boolean last = !in[n], up = n == 2 && !memcmp(in, "..", 2);
        Boolean stuck = !rooted && (out == start || (out - start >= 3 && !memcmp(out - 3, "../", 3) && (out - 3 == start || out[-4] == '/')));
        if (up && !stuck) {
            if (out > start) out--;
            while (out > start && out[-1] != '/') out--;
        } else if (n != 1 || *in != '.') {
            memmove(out, in, n + !last);
            out += n + !last;
        }
        if (last) break;
        in += n + 1;
    }
    *out = 0;
}
struct cf_url *d_CFURLCopyAbsoluteURL(const struct cf_url *url) {
    const struct cf_url *parent = url ? d_CFURLGetBaseURL(url) : NULL;
    if (!parent) return url ? (struct cf_url *)d_CFRetain(url) : NULL;
    struct cf_url *base = d_CFURLCopyAbsoluteURL(parent), *r = NULL;
    struct parts u = parts_of(url), b = parts_of(base);
    char *path = NULL, *text = NULL;
    const char *whole = text_of(url);
    if (u.scheme.at || !whole) {
        text = strdup(whole ? whole : "");
    } else {
        int made;
        struct span authority = u.authority.at ? u.authority : b.authority;
        if (u.authority.at || (u.path.n && *u.path.at == '/')) {
            made = asprintf(&path, "%.*s", (int)u.path.n, u.path.at);
        } else if (!u.path.n) {
            made = asprintf(&path, "%.*s", (int)b.path.n, b.path.at);
        } else {
            const char *slash = b.path.n ? memrchr(b.path.at, '/', b.path.n) : NULL;
            made = asprintf(&path, "%.*s%.*s", slash ? (int)(slash + 1 - b.path.at) : authority.at != NULL,
                            slash ? b.path.at : "/", (int)u.path.n, u.path.at);
        }
        if (made < 0) path = NULL;
        if (path && u.path.n) remove_dots(path);
        struct span query = u.path.n || u.query.at || u.authority.at ? u.query : b.query;
        if (path && asprintf(&text, "%.*s%s%s%.*s%s%s%.*s%s%.*s", (int)b.scheme.n, b.scheme.at ? b.scheme.at : "",
                             b.scheme.at ? ":" : "", authority.at ? "//" : "", (int)authority.n, authority.at ? authority.at : "", path,
                             query.at ? "?" : "", (int)query.n, query.at ? query.at : "", u.fragment.at ? "#" : "",
                             (int)u.fragment.n, u.fragment.at ? u.fragment.at : "") < 0) text = NULL;
    }
    struct cf_string *s = text ? d_CFStringCreateWithCString(NULL, text, CF_UTF8) : NULL;
    if (s) {
        r = d_CFURLCreateWithString(NULL, s, NULL);
        d_CFRelease(s);
    }
    free(path);
    free(text);
    d_CFRelease(base);
    return r;
}
DX_FN(CFURLCopyAbsoluteURL);

/* ---- bytes ------------------------------------------------------------------------------------ */

static struct cf_url *d_CFURLCreateWithBytes(const void *allocator, const uint8_t *bytes, CFIndex n, CFStringEncoding encoding,
                                             const struct cf_url *base) {
    struct cf_string *s = d_CFStringCreateWithBytes(NULL, bytes, n, encoding, 0);
    struct cf_url *r = s ? d_CFURLCreateWithString(allocator, s, base) : NULL;
    d_CFRelease(s);
    return r;
}
DX_FN(CFURLCreateWithBytes);
static struct cf_url *d_CFURLCreateAbsoluteURLWithBytes(const void *allocator, const uint8_t *bytes, CFIndex n,
                                                        CFStringEncoding encoding, const struct cf_url *base, Boolean compat) {
    (void)compat;
    struct cf_url *relative = d_CFURLCreateWithBytes(allocator, bytes, n, encoding, base);
    struct cf_url *r = d_CFURLCopyAbsoluteURL(relative);
    if (relative) d_CFRelease(relative);
    return r;
}
DX_FN(CFURLCreateAbsoluteURLWithBytes);
static struct cf_data *d_CFURLCreateData(const void *allocator, const struct cf_url *url, CFStringEncoding encoding, Boolean escape) {
    (void)escape; /* the string has no whitespace to escape */
    return url ? d_CFStringCreateExternalRepresentation(allocator, d_CFURLGetString(url), encoding, 0) : NULL;
}
DX_FN(CFURLCreateData);
static CFIndex d_CFURLGetBytes(const struct cf_url *url, uint8_t *buffer, CFIndex size) {
    const char *s = text_of(url);
    CFIndex n = s ? (CFIndex)strlen(s) : -1;
    if (!buffer || n < 0) return n;
    if (n > size) return -1;
    memcpy(buffer, s, (size_t)n);
    return n;
}
DX_FN(CFURLGetBytes);
static struct cf_url *d_CFURLCreateFromFileSystemRepresentationRelativeToBase(const void *allocator, const uint8_t *path,
                                                    CFIndex n, Boolean dir, const struct cf_url *base) {
    if (!path || n <= 0) return NULL;
    struct cf_string *s = d_CFStringCreateWithBytes(NULL, path, n, CF_UTF8, 0);
    if (!s) return NULL;
    struct cf_url *r = NULL;
    if (*path == '/' || !base) {
        r = d_CFURLCreateWithFileSystemPath(allocator, s, 0, dir);
    } else {
        struct cf_string *e = d_CFURLCreateStringByAddingPercentEscapes(NULL, s, NULL, d___CFStringMakeConstantString("?:;"), CF_UTF8);
        const char *text = d_CFStringGetCStringPtr(e, CF_UTF8);
        char *joined = NULL;
        if (text && asprintf(&joined, "%s%s", text, dir && path[n - 1] != '/' ? "/" : "") >= 0) {
            struct cf_string *j = d_CFStringCreateWithCString(NULL, joined, CF_UTF8);
            r = d_CFURLCreateWithString(allocator, j, base);
            d_CFRelease(j);
        }
        free(joined);
        d_CFRelease(e);
    }
    d_CFRelease(s);
    return r;
}
DX_FN(CFURLCreateFromFileSystemRepresentationRelativeToBase);
struct cf_url *d_CFURLCreateWithFileSystemPathRelativeToBase(const void *allocator, const struct cf_string *path,
                                                    CFIndex style, Boolean dir, const struct cf_url *base) {
    const char *s = d_CFStringGetCStringPtr(path, CF_UTF8);
    if (style || !s) return NULL;
    return d_CFURLCreateFromFileSystemRepresentationRelativeToBase(allocator, (const uint8_t *)s, (CFIndex)strlen(s), dir, base);
}
DX_FN(CFURLCreateWithFileSystemPathRelativeToBase);

/* ---- resources (files only) ----------------------------------------------------------------------- */

enum { URL_UNKNOWN_SCHEME = -11, URL_NOT_FOUND = -12, URL_ACCESS = -13, URL_UNKNOWN = -10 };
/* The host's name for a file URL's path. */
static const char *host_path(const struct cf_url *url, char path[4096], char mapped[4096]) {
    return d_CFURLGetFileSystemRepresentation(url, 1, (uint8_t *)path, 4096) ? dx_path(path, mapped, 4096) : NULL;
}
static int32_t resource_error(void) { return errno == ENOENT ? URL_NOT_FOUND : errno == EACCES ? URL_ACCESS : URL_UNKNOWN; }

static Boolean d_CFURLCreateDataAndPropertiesFromResource(const void *allocator, const struct cf_url *url, struct cf_data **data,
        const void **properties, const void *desired, int32_t *error) {
    (void)desired;
    char path[4096], mapped[4096];
    const char *host;
    if (data) *data = NULL;
    if (properties) *properties = NULL;
    int32_t code = 0;
    if (!(host = host_path(url, path, mapped))) {
        code = URL_UNKNOWN_SCHEME;
    } else if (data) {
        int fd = open(host, O_RDONLY | O_CLOEXEC);
        struct stat st;
        if (fd < 0 || fstat(fd, &st)) code = resource_error();
        else {
            uint8_t *bytes = malloc((size_t)st.st_size + 1);
            ssize_t n = 0, got;
            while (bytes && n < st.st_size && (got = read(fd, bytes + n, (size_t)(st.st_size - n))) > 0) n += got;
            if (!bytes || S_ISDIR(st.st_mode) || n < st.st_size) code = URL_UNKNOWN;
            else *data = d_CFDataCreate(allocator, bytes, n);
            free(bytes);
        }
        if (fd >= 0) close(fd);
    }
    if (!code && properties) *properties = d_CFDictionaryCreate(allocator, NULL, NULL, 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    if (error) *error = code;
    return !code;
}
DX_FN(CFURLCreateDataAndPropertiesFromResource);
static Boolean d_CFURLWriteDataAndPropertiesToResource(const struct cf_url *url, const struct cf_data *data, const void *properties,
                                                       int32_t *error) {
    (void)properties;
    char path[4096], mapped[4096];
    const char *host;
    int32_t code = 0;
    if (!(host = host_path(url, path, mapped))) code = URL_UNKNOWN_SCHEME;
    else if (data) {
        FILE *f = fopen(host, "wbe");
        size_t n = (size_t)d_CFDataGetLength(data);
        if (!f) code = resource_error();
        else {
            Boolean wrote = fwrite(d_CFDataGetBytePtr(data), 1, n, f) == n;
            if (fclose(f) || !wrote) code = URL_UNKNOWN;
        }
    }
    if (error) *error = code;
    return !code;
}
DX_FN(CFURLWriteDataAndPropertiesToResource);
static Boolean d_CFURLDestroyResource(const struct cf_url *url, int32_t *error) {
    char path[4096], mapped[4096];
    const char *host;
    int32_t code = 0;
    if (!(host = host_path(url, path, mapped))) code = URL_UNKNOWN_SCHEME;
    else if (remove(host)) code = resource_error();
    if (error) *error = code;
    return !code;
}
DX_FN(CFURLDestroyResource);

/* ---- where a part is in the bytes ---- */

enum { SCHEME, USER, PASSWORD, HOST, PORT, PATH, QUERY, FRAGMENT, PIECES };
struct piece { CFIndex from, to; bool here; };
static struct piece piece_of(const char *s, struct span p) {
    return p.at ? (struct piece){p.at - s, p.at - s + (CFIndex)p.n, 1} : (struct piece){0};
}
/* The part alone, and with what separates it from its neighbours: "http" and
 * "http://". One that is absent has the place it would go. */
static CFRange d_CFURLGetByteRangeForComponent(const struct cf_url *url, CFIndex component, CFRange *with_separators) {
    /* From kCFURLComponentScheme, 1: the first and last piece of each. */
    static const uint8_t pieces[][2] = {{SCHEME, SCHEME}, {USER, PORT}, {PATH, PATH}, {QUERY, FRAGMENT}, {USER, USER}, {PASSWORD, PASSWORD},
                                        {USER, PASSWORD}, {HOST, HOST}, {PORT, PORT}, {PIECES, PIECES}, {QUERY, QUERY}, {FRAGMENT, FRAGMENT}};
    enum { PARAMETERS = 10, RESOURCE_SPECIFIER = 4, LAST = 12 };
    CFRange none = {-1, 0};
    const char *s = text_of(url);
    if (with_separators) *with_separators = none;
    if (!s || component < 1 || component > LAST) return none;
    struct parts p = split(s);
    CFIndex n = (CFIndex)strlen(s);
    struct piece all[PIECES] = {[SCHEME] = piece_of(s, p.scheme)};
    bool whole = !decomposable(&p); /* "mailto:me": all after the scheme is one piece */
    if (whole) {
        all[QUERY] = (struct piece){all[SCHEME].to + 1, n, component == RESOURCE_SPECIFIER || component == 1};
    } else {
        if (p.host.at && p.host.at > s && p.host.at[-1] == '[') { p.host.at--; p.host.n += 2; }
        if (!p.host.n) p.host.at = NULL;
        const struct span rest[] = {p.user, p.password, p.host, p.port, p.path, p.query, p.fragment};
        for (int i = USER; i < PIECES; i++) all[i] = piece_of(s, rest[i - USER]);
    }
    int lo = component == PARAMETERS ? QUERY : pieces[component - 1][0], hi = component == PARAMETERS ? QUERY - 1 : pieces[component - 1][1];
    int first = lo, last = hi, before = lo - 1, after = hi + 1;
    while (first <= hi && !all[first].here) first++;
    while (last >= lo && !all[last].here) last--;
    while (before >= 0 && !all[before].here) before--;
    while (after < PIECES && !all[after].here) after++;
    if (first > last) {
        /* Within "user:password@host:port" it follows what is there, or comes first. */
        bool leads = lo >= USER && lo <= PORT && before < USER;
        CFIndex at = leads && after < PIECES ? all[after].from : before >= 0 ? all[before].to : 0;
        if (with_separators) *with_separators = (CFRange){whole && lo ? n : at, 0};
        return none;
    }
    CFIndex from = all[first].from, to = all[last].to;
    if (with_separators) {
        CFIndex start = before >= 0 ? all[before].to : from, end = after < PIECES ? all[after].from : to;
        *with_separators = (CFRange){start, end - start};
    }
    return (CFRange){from, to - from};
}
DX_FN(CFURLGetByteRangeForComponent);
