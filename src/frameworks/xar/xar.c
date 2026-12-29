/* libxar: archives with a compressed XML table of contents in front and the
 * files' data, the heap, behind it. Installers and Sparkle's updates are
 * such archives. The table is kept as the tree of its elements; a file's
 * properties are the elements below its own, "data/size" a path to one. */
#define _GNU_SOURCE
#include <ctype.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <limits.h>
#include <pwd.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <time.h>
#include <unistd.h>

#include "../zlib/zlib_internal.h"

enum { READ, WRITE };
enum { MAGIC = 0x78617221, HEADER = 28 };

struct attribute { char *name, *value; struct attribute *next; };
struct node {
    char *name, *text; /* no text is NULL, as xar_prop_get gives it out */
    struct attribute *attributes;
    struct node *parent, *first, *last, *next;
};
struct option { char *name, *value; struct option *next; };
struct xar {
    int mode, fd;
    char *path;
    struct node *root, *toc;
    struct option *options;
    /* reading */
    const uint8_t *map, *heap;
    size_t size, heap_size;
    /* writing: the heap so far, which goes behind the table at the end */
    FILE *spool;
    uint64_t spooled;
    unsigned files;
    bool failed;
};
struct iterator { struct node *at; };

/* ---- the tree ---- */

static struct node *node_new(struct node *parent, const char *name) {
    struct node *n = calloc(1, sizeof *n);
    if (!n || !(n->name = strdup(name))) { free(n); return NULL; }
    if ((n->parent = parent)) {
        if (parent->last) parent->last->next = n;
        else parent->first = n;
        parent->last = n;
    }
    return n;
}
static void node_free(struct node *n) {
    while (n) {
        struct node *next = n->next;
        node_free(n->first);
        for (struct attribute *a = n->attributes, *after; a; a = after) {
            after = a->next;
            free(a->name);
            free(a->value);
            free(a);
        }
        free(n->name);
        free(n->text);
        free(n);
        n = next;
    }
}
static bool is(const struct node *n, const char *name) { return !strcmp(n->name, name); }
static struct node *named(struct node *n, const char *name) {
    while (n && !is(n, name)) n = n->next;
    return n;
}
static const char *attribute(const struct node *n, const char *name) {
    for (const struct attribute *a = n->attributes; a; a = a->next) if (!strcmp(a->name, name)) return a->value;
    return NULL;
}
static bool attribute_set(struct node *n, const char *name, const char *value) {
    struct attribute *a = calloc(1, sizeof *a), **end = &n->attributes;
    if (!a) return false;
    a->name = strdup(name);
    a->value = strdup(value);
    while (*end) end = &(*end)->next;
    *end = a;
    return a->name && a->value;
}
/* The element at a path below n, made if missing when 'make'. */
static struct node *at_path(struct node *n, const char *path, bool make) {
    while (n && *path) {
        size_t len = strcspn(path, "/");
        char *part = strndup(path, len);
        if (!part) return NULL;
        struct node *child = named(n->first, part);
        if (!child && make) child = node_new(n, part);
        free(part);
        n = child;
        path += len + (path[len] == '/');
    }
    return n;
}
static const char *text_at(struct node *n, const char *path) {
    struct node *found = n ? at_path(n, path, false) : NULL;
    return found ? found->text : NULL;
}
static struct node *text_set(struct node *n, const char *path, const char *value) {
    struct node *found = at_path(n, path, true);
    char *copy = value ? strdup(value) : NULL;
    if (!found || (value && !copy)) { free(copy); return NULL; }
    free(found->text);
    found->text = copy;
    return found;
}
static bool number_at(struct node *n, const char *path, uint64_t *out) {
    const char *text = text_at(n, path);
    if (!text || !isdigit((unsigned char)*text)) return false;
    char *end;
    errno = 0;
    *out = strtoull(text, &end, 10);
    return !errno && !*end;
}
static bool number_set(struct node *n, const char *path, uint64_t value) {
    char text[24];
    snprintf(text, sizeof text, "%llu", (unsigned long long)value);
    return text_set(n, path, text);
}

/* ---- XML ---- */

struct reader { const char *p, *end; };

static bool put_utf8(char **to, unsigned long c) {
    char *t = *to;
    if (c == 0 || c > 0x10ffff) return false;
    if (c < 0x80) *t++ = (char)c;
    else if (c < 0x800) { *t++ = (char)(0xc0 | c >> 6); *t++ = (char)(0x80 | (c & 63)); }
    else if (c < 0x10000) { *t++ = (char)(0xe0 | c >> 12); *t++ = (char)(0x80 | (c >> 6 & 63)); *t++ = (char)(0x80 | (c & 63)); }
    else { *t++ = (char)(0xf0 | c >> 18); *t++ = (char)(0x80 | (c >> 12 & 63)); *t++ = (char)(0x80 | (c >> 6 & 63)); *t++ = (char)(0x80 | (c & 63)); }
    *to = t;
    return true;
}
/* The characters of [p, end) with the entities replaced, or NULL. The
 * result is never longer than what it comes from. */
static char *unescape(const char *p, const char *end) {
    static const struct { const char *name; char c; } entities[] = {{"&lt;", '<'}, {"&gt;", '>'}, {"&amp;", '&'}, {"&quot;", '"'}, {"&apos;", '\''}};
    char *text = malloc((size_t)(end - p) + 1), *t = text;
    if (!text) return NULL;
    while (p < end) {
        if (*p != '&') { *t++ = *p++; continue; }
        const char *stop = memchr(p, ';', (size_t)(end - p));
        if (!stop) goto bad;
        size_t len = (size_t)(stop + 1 - p);
        if (p[1] == '#') {
            char digits[12] = {0}, *rest;
            bool hex = p[2] == 'x';
            const char *from = p + (hex ? 3 : 2);
            if (stop <= from || stop - from >= (ptrdiff_t)sizeof digits) goto bad;
            memcpy(digits, from, (size_t)(stop - from));
            unsigned long c = strtoul(digits, &rest, hex ? 16 : 10);
            if (*rest || !isxdigit((unsigned char)*digits) || !put_utf8(&t, c)) goto bad;
        } else {
            size_t i = 0, count = sizeof entities / sizeof *entities;
            while (i < count && (strlen(entities[i].name) != len || memcmp(entities[i].name, p, len))) i++;
            if (i == count) goto bad;
            *t++ = entities[i].c;
        }
        p = stop + 1;
    }
    *t = 0;
    return text;
bad:
    free(text);
    return NULL;
}
static void skip_space(struct reader *r) { while (r->p < r->end && isspace((unsigned char)*r->p)) r->p++; }
static bool starts(const struct reader *r, const char *with) {
    size_t n = strlen(with);
    return (size_t)(r->end - r->p) >= n && !memcmp(r->p, with, n);
}
static bool skip_past(struct reader *r, const char *what) {
    const char *found = memmem(r->p, (size_t)(r->end - r->p), what, strlen(what));
    if (!found) return false;
    r->p = found + strlen(what);
    return true;
}
static char *read_name(struct reader *r) {
    const char *from = r->p;
    while (r->p < r->end && !isspace((unsigned char)*r->p) && !strchr("/>=<", *r->p)) r->p++;
    return r->p == from ? NULL : strndup(from, (size_t)(r->p - from));
}
static bool append(char **text, char *more) {
    if (!more) return false;
    size_t had = *text ? strlen(*text) : 0, n = strlen(more);
    char *grown = realloc(*text, had + n + 1);
    if (grown) memcpy((*text = grown) + had, more, n + 1);
    free(more);
    return grown;
}
static int base64_digit(char c) {
    static const char digits[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const char *at = c ? strchr(digits, c) : NULL;
    return at ? (int)(at - digits) : -1;
}
static void decode_base64(char *text) {
    char *to = text;
    unsigned held = 0, bits = 0;
    for (const char *p = text; *p; p++) {
        int digit = base64_digit(*p);
        if (digit < 0) continue;
        held = held << 6 | (unsigned)digit;
        if ((bits += 6) >= 8) *to++ = (char)(held >> (bits -= 8));
    }
    *to = 0;
}
/* The element at r->p, with all in it. */
static struct node *read_element(struct reader *r, struct node *parent, int depth) {
    if (depth > 512 || !starts(r, "<")) return NULL;
    r->p++;
    char *name = read_name(r);
    struct node *n = name ? node_new(parent, name) : NULL;
    free(name);
    if (!n) return NULL;
    for (;;) {
        skip_space(r);
        if (starts(r, "/>")) { r->p += 2; return n; }
        if (starts(r, ">")) { r->p++; break; }
        name = read_name(r);
        skip_space(r);
        bool fine = name && starts(r, "=");
        if (fine) {
            r->p++;
            skip_space(r);
            fine = starts(r, "\"") || starts(r, "'");
        }
        const char *from = r->p + 1, *stop = fine ? memchr(from, *r->p, (size_t)(r->end - from)) : NULL;
        char *value = stop ? unescape(from, stop) : NULL;
        fine = value && attribute_set(n, name, value);
        free(name);
        free(value);
        if (!fine) goto bad;
        r->p = stop + 1;
    }
    for (;;) {
        const char *from = r->p, *stop = memchr(from, '<', (size_t)(r->end - from));
        if (!stop) goto bad;
        if (stop > from && !append(&n->text, unescape(from, stop))) goto bad;
        r->p = stop;
        if (starts(r, "</")) {
            r->p += 2;
            name = read_name(r);
            bool same = name && !strcmp(name, n->name);
            free(name);
            skip_space(r);
            if (!same || !starts(r, ">")) goto bad;
            r->p++;
            break;
        }
        if (starts(r, "<!--")) {
            if (!skip_past(r, "-->")) goto bad;
        } else if (starts(r, "<![CDATA[")) {
            from = r->p + 9;
            if (!skip_past(r, "]]>") || !append(&n->text, strndup(from, (size_t)(r->p - 3 - from)))) goto bad;
        } else if (!read_element(r, n, depth + 1)) goto bad;
    }
    if (n->first) { /* the space between the elements */
        free(n->text);
        n->text = NULL;
    }
    const char *encoded = attribute(n, "enctype");
    if (n->text && encoded && !strcmp(encoded, "base64")) decode_base64(n->text);
    return n;
bad:
    if (!parent) node_free(n);
    return NULL;
}
static struct node *read_document(const char *text, size_t size) {
    struct reader r = {text, text + size};
    for (;;) {
        skip_space(&r);
        if (starts(&r, "<?")) { if (!skip_past(&r, "?>")) return NULL; }
        else if (starts(&r, "<!--")) { if (!skip_past(&r, "-->")) return NULL; }
        else if (starts(&r, "<!")) { if (!skip_past(&r, ">")) return NULL; }
        else return read_element(&r, NULL, 0);
    }
}

static void write_escaped(FILE *f, const char *text) {
    for (; *text; text++) switch (*text) {
        case '<': fputs("&lt;", f); break;
        case '>': fputs("&gt;", f); break;
        case '&': fputs("&amp;", f); break;
        case '"': fputs("&quot;", f); break;
        default:
            /* A bare return is read back as a newline. */
            if (*text == '\r') fputs("&#13;", f);
            else fputc(*text, f);
        }
}
/* XML has no way to write most control characters or bytes that are not
 * UTF-8; a name with those goes in base64. */
static bool writable(const char *text) {
    const uint8_t *p = (const uint8_t *)text;
    while (*p) {
        if (*p < 0x80) { if (*p < 0x20 && !strchr("\t\n\r", *p)) return false; p++; continue; }
        int more = *p >= 0xf0 && *p < 0xf5 ? 3 : *p >= 0xe0 && *p < 0xf0 ? 2 : *p >= 0xc2 && *p < 0xe0 ? 1 : 0;
        if (!more) return false;
        if ((*p == 0xe0 && p[1] < 0xa0) || (*p == 0xed && p[1] > 0x9f) || (*p == 0xf0 && p[1] < 0x90) || (*p == 0xf4 && p[1] > 0x8f)) return false;
        for (p++; more; more--, p++) if ((*p & 0xc0) != 0x80) return false;
    }
    return true;
}
static void write_base64(FILE *f, const char *text) {
    static const char digits[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const uint8_t *p = (const uint8_t *)text;
    for (size_t n = strlen(text); n; ) {
        size_t k = n < 3 ? n : 3;
        unsigned v = (unsigned)p[0] << 16 | (k > 1 ? (unsigned)p[1] << 8 : 0) | (k > 2 ? p[2] : 0);
        for (size_t i = 0; i < 4; i++) fputc(i <= k ? digits[v >> (18 - 6 * i) & 63] : '=', f);
        p += k;
        n -= k;
    }
}
static void write_node(FILE *f, const struct node *n, int depth) {
    bool plain = !n->text || writable(n->text);
    fprintf(f, "%*s<%s", depth, "", n->name);
    if (!plain) fputs(" enctype=\"base64\"", f);
    for (const struct attribute *a = n->attributes; a; a = a->next) {
        if (!strcmp(a->name, "enctype")) continue;
        fprintf(f, " %s=\"", a->name);
        write_escaped(f, a->value);
        fputc('"', f);
    }
    if (n->first) {
        fputs(">\n", f);
        for (const struct node *c = n->first; c; c = c->next) write_node(f, c, depth + 1);
        fprintf(f, "%*s</%s>\n", depth, "", n->name);
    } else if (n->text) {
        fputc('>', f);
        if (plain) write_escaped(f, n->text);
        else write_base64(f, n->text);
        fprintf(f, "</%s>\n", n->name);
    } else fputs("/>\n", f);
}

/* ---- checksums and compression ---- */

/* In the order of the header's numbers for them. */
static const struct { const char *style, *function; unsigned size; } digests[] = {
    {"none", NULL, 0}, {"sha1", "_CC_SHA1", 20}, {"md5", "_CC_MD5", 16}, {"sha256", "_CC_SHA256", 32}, {"sha512", "_CC_SHA512", 64},
};
enum { DIGESTS = sizeof digests / sizeof *digests };

static int digest_named(const char *style) {
    for (int i = 0; style && i < DIGESTS; i++) if (!strcasecmp(digests[i].style, style)) return i;
    return -1;
}
static void digest(int which, const uint8_t *p, size_t n, uint8_t *out) {
    char name[24];
    uint64_t context[32];
    snprintf(name, sizeof name, "%s_Init", digests[which].function);
    ((int (*)(void *))dx_registry_lookup(name))(context);
    snprintf(name, sizeof name, "%s_Update", digests[which].function);
    int (*update)(void *, const void *, uint32_t) = dx_registry_lookup(name);
    for (size_t part; n; p += part, n -= part) {
        part = n < 1u << 30 ? n : 1u << 30;
        update(context, p, (uint32_t)part);
    }
    snprintf(name, sizeof name, "%s_Final", digests[which].function);
    ((int (*)(uint8_t *, void *))dx_registry_lookup(name))(out, context);
}
static void hex(const uint8_t *p, size_t n, char *to) { for (size_t i = 0; i < n; i++) sprintf(to + 2 * i, "%02x", p[i]); }
/* Whether the bytes have the checksum an element gives; no element or no
 * checksum in it leaves nothing to compare. */
static bool matches(struct node *sum, const uint8_t *p, size_t n) {
    if (!sum || !sum->text) return true;
    int which = digest_named(attribute(sum, "style"));
    if (which < 0) return false;
    if (which == 0) return true;
    uint8_t value[64];
    char text[129];
    digest(which, p, n, value);
    hex(value, digests[which].size, text);
    return !strcasecmp(text, sum->text);
}

static void *host(const char *library, const char *name) {
    void *handle = dlopen(library, RTLD_LAZY | RTLD_LOCAL);
    return handle ? dlsym(handle, name) : NULL;
}
static bool deflated(bool inflate, int level, const uint8_t *in, size_t n, uint8_t *out, size_t *room) {
    dz_stream z = {0};
    size_t left = *room;
    int status = inflate ? dz_inflate_init(&z, 47, DZ_VERSION, sizeof z) /* zlib's header or gzip's */
                         : dz_deflate_init(&z, level, Z_DEFLATED, 15, 8, 0, DZ_VERSION, sizeof z);
    if (status != Z_OK) return false;
    z.next_in = in;
    z.next_out = out;
    do {
        unsigned some = n > UINT_MAX ? UINT_MAX : (unsigned)n, space = left > UINT_MAX ? UINT_MAX : (unsigned)left;
        z.avail_in = some;
        z.avail_out = space;
        status = inflate ? dz_inflate(&z, Z_NO_FLUSH) : dz_deflate(&z, some == n ? Z_FINISH : Z_NO_FLUSH);
        if (some == z.avail_in && space == z.avail_out && status == Z_OK) status = Z_BUF_ERROR;
        n -= some - z.avail_in;
        left -= space - z.avail_out;
    } while (status == Z_OK);
    if (inflate) dz_inflate_end(&z);
    else dz_deflate_end(&z);
    *room -= left;
    return status == Z_STREAM_END;
}
static bool bzipped(bool expand, int level, const uint8_t *in, size_t n, uint8_t *out, size_t *room) {
    unsigned size = *room > UINT_MAX ? UINT_MAX : (unsigned)*room;
    if (n > UINT_MAX) return false;
    int status = -1;
    if (expand) {
        int (*run)(void *, unsigned *, const void *, unsigned, int, int) = host("libbz2.so.1.0", "BZ2_bzBuffToBuffDecompress");
        if (run) status = run(out, &size, in, (unsigned)n, 0, 0);
    } else {
        int (*run)(void *, unsigned *, const void *, unsigned, int, int, int) = host("libbz2.so.1.0", "BZ2_bzBuffToBuffCompress");
        if (run) status = run(out, &size, in, (unsigned)n, level, 0, 0);
    }
    *room = size;
    return status == 0;
}
/* Reads .lzma and .xz data, writes .lzma. */
static bool xzed(bool expand, int level, const uint8_t *in, size_t n, uint8_t *out, size_t *room) {
    struct { /* lzma_stream */
        const uint8_t *next_in;
        size_t avail_in;
        uint64_t total_in;
        uint8_t *next_out;
        size_t avail_out;
        uint64_t total_out;
        void *reserved[11];
    } s = {.next_in = in, .avail_in = n, .next_out = out, .avail_out = *room};
    _Static_assert(sizeof s == 136, "lzma_stream");
    uint64_t options[64]; /* lzma_options_lzma, with space to spare */
    int (*code)(void *, int) = host("liblzma.so.5", "lzma_code");
    void (*end)(void *) = host("liblzma.so.5", "lzma_end");
    bool begun = false;
    if (expand) {
        int (*begin)(void *, uint64_t, uint32_t) = host("liblzma.so.5", "lzma_auto_decoder");
        begun = begin && !begin(&s, UINT64_MAX, 0);
    } else {
        uint8_t (*preset)(void *, uint32_t) = host("liblzma.so.5", "lzma_lzma_preset");
        int (*begin)(void *, const void *) = host("liblzma.so.5", "lzma_alone_encoder");
        begun = preset && begin && !preset(options, (uint32_t)level) && !begin(&s, options);
    }
    if (!begun || !code || !end) return false;
    int status;
    do status = code(&s, 3 /* LZMA_FINISH */); while (status == 0);
    *room = s.total_out;
    end(&s);
    return status == 1; /* LZMA_STREAM_END */
}
static const struct {
    const char *option, *style;
    bool (*run)(bool back, int level, const uint8_t *in, size_t n, uint8_t *out, size_t *room);
} encodings[] = {
    {"none", "application/octet-stream", NULL}, {"gzip", "application/x-gzip", deflated},
    {"bzip2", "application/x-bzip2", bzipped}, {"lzma", "application/x-lzma", xzed},
    {"xz", "application/x-xz", xzed}, /* read only */
};
enum { ENCODINGS = sizeof encodings / sizeof *encodings, WRITABLE = ENCODINGS - 1 };

/* ---- options ---- */

static const char *option(struct xar *x, const char *name) {
    for (struct option *o = x->options; o; o = o->next) if (!strcmp(o->name, name)) return o->value;
    return NULL;
}
static const char *d_xar_opt_get(struct xar *x, const char *name) { return option(x, name); }
DX_FN(xar_opt_get);
static int32_t d_xar_opt_set(struct xar *x, const char *name, const char *value) {
    if (!strcmp(name, "file-cksum") || !strcmp(name, "toc-cksum")) {
        if (digest_named(value) < 0) return -1;
    } else if (!strcmp(name, "compression")) {
        int i = 0;
        while (i < WRITABLE && strcmp(encodings[i].option, value)) i++;
        if (i == WRITABLE) return -1;
    } else if (!strcmp(name, "compression-arg")) {
        if (!isdigit((unsigned char)value[0]) || value[1]) return -1;
    }
    struct option *o = calloc(1, sizeof *o);
    if (!o) return -1;
    o->name = strdup(name);
    o->value = strdup(value);
    o->next = x->options; /* the latest is found first; the lists of properties keep them all */
    x->options = o;
    return 0;
}
DX_FN(xar_opt_set);
/* Whether files get this property when added. */
static bool wanted(struct xar *x, const char *property) {
    bool listed = false;
    for (struct option *o = x->options; o; o = o->next) {
        if (!strcmp(o->name, "prop-exclude") && !strcmp(o->value, property)) return false;
        if (strcmp(o->name, "prop-include")) continue;
        if (!strcmp(o->value, property)) return true;
        listed = true;
    }
    return !listed;
}

/* ---- opening and closing ---- */

static uint64_t big(const uint8_t *p, int bytes) {
    uint64_t v = 0;
    while (bytes--) v = v << 8 | *p++;
    return v;
}
static void put_big(uint8_t *p, int bytes, uint64_t v) { while (bytes--) { p[bytes] = (uint8_t)v; v >>= 8; } }

static void release(struct xar *x) {
    if (x->map) munmap((void *)x->map, x->size);
    if (x->spool) fclose(x->spool);
    if (x->fd >= 0) close(x->fd);
    node_free(x->root);
    for (struct option *o = x->options, *next; o; o = next) {
        next = o->next;
        free(o->name);
        free(o->value);
        free(o);
    }
    free(x->path);
    free(x);
}
static bool heap_range(struct xar *x, struct node *n, const uint8_t **p, size_t *size, const char *length) {
    uint64_t offset, bytes;
    if (!number_at(n, "offset", &offset) || !number_at(n, length, &bytes) || offset > x->heap_size || bytes > x->heap_size - offset) return false;
    *p = x->heap + offset;
    *size = bytes;
    return true;
}
static bool read_table(struct xar *x) {
    struct stat st;
    if (fstat(x->fd, &st) || st.st_size < HEADER) return false;
    void *map = mmap(NULL, x->size = (size_t)st.st_size, PROT_READ, MAP_PRIVATE, x->fd, 0);
    if (map == MAP_FAILED) return false;
    x->map = map;
    uint64_t header = big(x->map + 4, 2), packed = big(x->map + 8, 8), size = big(x->map + 16, 8);
    if (big(x->map, 4) != MAGIC || header < HEADER || header > x->size || packed > x->size - header || size > INT_MAX) return false;
    const uint8_t *table = x->map + header, *stored;
    x->heap = table + packed;
    x->heap_size = x->size - header - packed;
    char *text = malloc(size + 1);
    size_t got = size;
    if (text && deflated(true, 0, table, packed, (uint8_t *)text, &got) && got == size) x->root = read_document(text, size);
    free(text);
    x->toc = x->root ? named(x->root->first, "toc") : NULL;
    if (!x->toc) return false;
    /* The checksum of the packed table is in the heap. */
    struct node *sum = named(x->toc->first, "checksum");
    int which = sum ? digest_named(attribute(sum, "style")) : 0;
    if (which <= 0) return which == 0;
    uint8_t value[64];
    size_t length;
    digest(which, table, packed, value);
    return heap_range(x, sum, &stored, &length, "size") && length == digests[which].size && !memcmp(stored, value, length);
}
static struct xar *d_xar_open(const char *path, int32_t mode) {
    char buf[PATH_MAX];
    struct xar *x = calloc(1, sizeof *x);
    if (!x) return NULL;
    x->mode = mode;
    x->fd = DX_RET(mode == READ ? open(dx_path(path, buf, sizeof buf), O_RDONLY | O_CLOEXEC)
                                : open(dx_path(path, buf, sizeof buf), O_RDWR | O_CREAT | O_TRUNC | O_CLOEXEC, 0644));
    bool fine = x->fd >= 0 && (x->path = strdup(path));
    if (fine && mode == READ) fine = read_table(x);
    else if (fine) {
        d_xar_opt_set(x, "toc-cksum", "sha1");
        d_xar_opt_set(x, "file-cksum", "sha1");
        d_xar_opt_set(x, "compression", "gzip");
        fine = (x->spool = tmpfile()) && (x->root = node_new(NULL, "xar")) && (x->toc = node_new(NULL, "toc"));
    }
    if (fine) return x;
    if (mode != READ) node_free(x->toc);
    release(x);
    return NULL;
}
DX_FN(xar_open);

static bool write_all(int fd, const void *data, size_t n) {
    const char *p = data;
    while (n) {
        ssize_t wrote = write(fd, p, n);
        if (wrote < 0 && errno == EINTR) continue;
        if (wrote <= 0) return false;
        p += wrote;
        n -= (size_t)wrote;
    }
    return true;
}
/* The heap begins with the table's checksum: moves what was put at 0 on. */
static void shift(struct node *n, uint64_t by) {
    for (; n; n = n->next) {
        uint64_t offset;
        if (is(n, "data") || is(n, "ea")) {
            if (number_at(n, "offset", &offset)) number_set(n, "offset", offset + by);
        } else shift(n->first, by);
    }
}
static bool write_archive(struct xar *x) {
    int which = digest_named(option(x, "toc-cksum"));
    unsigned length = digests[which].size;
    shift(x->toc->first, length);
    /* First in the table: when it was made, and the checksum. */
    struct node *files = x->toc->first;
    x->toc->first = x->toc->last = NULL;
    time_t now = time(NULL);
    struct tm tm;
    char when[32];
    strftime(when, sizeof when, "%Y-%m-%dT%H:%M:%S", gmtime_r(&now, &tm));
    text_set(x->toc, "creation-time", when);
    if (which) {
        struct node *sum = node_new(x->toc, "checksum");
        if (!sum || !attribute_set(sum, "style", digests[which].style) || !number_set(sum, "offset", 0) || !number_set(sum, "size", length)) return false;
    }
    if (x->toc->last) x->toc->last->next = files;
    else x->toc->first = files;
    /* Subdocuments stand before the table. */
    x->toc->parent = x->root;
    if (x->root->last) x->root->last->next = x->toc;
    else x->root->first = x->toc;
    x->root->last = x->toc;

    char *text = NULL;
    size_t size = 0;
    FILE *f = open_memstream(&text, &size);
    if (!f) return false;
    fputs("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n", f);
    write_node(f, x->root, 0);
    bool fine = !fclose(f);
    size_t room = dz_bound(size, ZLIB);
    uint8_t *packed = fine ? malloc(room) : NULL, header[HEADER], value[64];
    fine = packed && deflated(false, 6, (const uint8_t *)text, size, packed, &room);
    if (fine) {
        put_big(header, 4, MAGIC);
        put_big(header + 4, 2, HEADER);
        put_big(header + 6, 2, 1);
        put_big(header + 8, 8, room);
        put_big(header + 16, 8, size);
        put_big(header + 24, 4, (uint64_t)which);
        if (which) digest(which, packed, room, value);
        fine = write_all(x->fd, header, HEADER) && write_all(x->fd, packed, room) && write_all(x->fd, value, length) && !fflush(x->spool);
    }
    free(text);
    free(packed);
    rewind(x->spool);
    char *part = malloc(1 << 16);
    for (size_t n; fine && part && (n = fread(part, 1, 1 << 16, x->spool)) > 0;) fine = write_all(x->fd, part, n);
    fine = fine && part && !ferror(x->spool);
    free(part);
    return fine;
}
static int d_xar_close(struct xar *x) {
    if (!x) return -1;
    bool fine = x->mode == READ || (write_archive(x) && !x->failed);
    release(x);
    return fine ? 0 : -1;
}
DX_FN(xar_close);

/* ---- files, their properties and subdocuments ---- */

static struct iterator *d_xar_iter_new(void) { return calloc(1, sizeof(struct iterator)); }
DX_FN(xar_iter_new);
static void d_xar_iter_free(struct iterator *i) { free(i); }
DX_FN(xar_iter_free);
static struct node *d_xar_file_first(struct xar *x, struct iterator *i) { return x && i ? i->at = named(x->toc->first, "file") : NULL; }
DX_FN(xar_file_first);
/* A folder comes before what is in it. */
static struct node *d_xar_file_next(struct iterator *i) {
    struct node *n = i ? i->at : NULL, *next = n ? named(n->first, "file") : NULL;
    for (; n && !next && is(n, "file"); n = n->parent) next = named(n->next, "file");
    if (i) i->at = next;
    return next;
}
DX_FN(xar_file_next);

static int32_t d_xar_prop_get(struct node *f, const char *key, const char **value) {
    struct node *n = f ? at_path(f, key, false) : NULL;
    if (n && value) *value = n->text;
    return n ? 0 : -1;
}
DX_FN(xar_prop_get);
static int32_t d_xar_prop_set(struct node *f, const char *key, const char *value) { return f && text_set(f, key, value) ? 0 : -1; }
DX_FN(xar_prop_set);

static struct node *d_xar_subdoc_first(struct xar *x) { return x ? named(x->root->first, "subdoc") : NULL; }
DX_FN(xar_subdoc_first);
static struct node *d_xar_subdoc_next(struct node *s) { return s ? named(s->next, "subdoc") : NULL; }
DX_FN(xar_subdoc_next);
static const char *d_xar_subdoc_name(struct node *s) { return s ? attribute(s, "subdoc_name") : NULL; }
DX_FN(xar_subdoc_name);
static struct node *d_xar_subdoc_new(struct xar *x, const char *name) {
    struct node *s = x ? node_new(x->root, "subdoc") : NULL;
    return s && attribute_set(s, "subdoc_name", name) ? s : NULL;
}
DX_FN(xar_subdoc_new);
DX_EXPORT("_xar_subdoc_prop_get", d_xar_prop_get);
DX_EXPORT("_xar_subdoc_prop_set", d_xar_prop_set);

/* Where the file goes; with 'safe', NULL when that is not below the folder
 * the archive is unpacked in. */
static char *path_of(struct node *f, bool safe) {
    char *path = NULL;
    for (; f && is(f, "file"); f = f->parent) {
        const char *name = text_at(f, "name");
        char *longer = NULL;
        if (!name || asprintf(&longer, "%s%s%s", name, path ? "/" : "", path ? path : "") < 0) longer = NULL;
        free(path);
        if (!(path = longer)) return NULL;
    }
    if (!safe || !path) return path;
    bool fine = *path && *path != '/';
    for (const char *p = path; fine && *p;) {
        size_t n = strcspn(p, "/");
        if (n == 2 && !memcmp(p, "..", 2)) fine = false;
        p += n + (p[n] == '/');
    }
    if (fine) return path;
    free(path);
    return NULL;
}
static char *d_xar_get_path(struct node *f) { return path_of(f, false); }
DX_FN(xar_get_path);
static char *d_xar_get_safe_path(struct node *f) { return path_of(f, true); }
DX_FN(xar_get_safe_path);

/* ---- adding ---- */

/* Puts the bytes in the heap, packed as the options say, and describes them
 * in n as a file's data is. */
static bool store(struct xar *x, struct node *n, const uint8_t *p, size_t size) {
    const char *compression = option(x, "compression"), *argument = option(x, "compression-arg");
    int how = 0, sum = digest_named(option(x, "file-cksum")), level = argument ? *argument - '0' : -1;
    while (strcmp(encodings[how].option, compression)) how++;
    if (level < 0) level = how == 2 ? 9 : 6;
    if (how == 2 && level == 0) level = 1;
    uint8_t *packed = NULL, value[64];
    const uint8_t *stored = p;
    size_t length = size;
    char text[129];
    if (how) {
        length = size + size / 50 + 1024; /* enough for all three */
        if (!(packed = malloc(length)) || !encodings[how].run(false, level, p, size, packed, &length)) { free(packed); return false; }
        stored = packed;
    }
    struct node *encoding;
    bool fine = number_set(n, "length", length) && number_set(n, "offset", x->spooled) && number_set(n, "size", size) &&
                (encoding = text_set(n, "encoding", NULL)) && attribute_set(encoding, "style", encodings[how].style);
    for (int packed_one = 0; fine && sum > 0 && packed_one < 2; packed_one++) {
        digest(sum, packed_one ? stored : p, packed_one ? length : size, value);
        hex(value, digests[sum].size, text);
        struct node *to = text_set(n, packed_one ? "archived-checksum" : "extracted-checksum", text);
        fine = to && attribute_set(to, "style", digests[sum].style);
    }
    fine = fine && fwrite(stored, 1, length, x->spool) == length;
    x->spooled += length;
    free(packed);
    return fine;
}
static struct node *add_file(struct xar *x, struct node *parent, const char *name, const char *type) {
    char id[12];
    struct node *f = node_new(parent ? parent : x->toc, "file");
    snprintf(id, sizeof id, "%u", ++x->files);
    return f && attribute_set(f, "id", id) && text_set(f, "name", name) && text_set(f, "type", type) ? f : NULL;
}
static struct node *d_xar_add_frombuffer(struct xar *x, struct node *parent, const char *name, const char *buffer, size_t length) {
    if (!x || x->mode == READ || !name || (length && !buffer)) return NULL;
    struct node *f = add_file(x, parent, name, "file");
    if (f && length && wanted(x, "data") && !store(x, at_path(f, "data", true), (const uint8_t *)buffer, length)) f = NULL;
    if (!f) x->failed = true;
    return f;
}
DX_FN(xar_add_frombuffer);

static void set_time(struct xar *x, struct node *f, const char *name, time_t when) {
    struct tm tm;
    char text[32];
    if (!wanted(x, name) || !gmtime_r(&when, &tm)) return;
    strftime(text, sizeof text, "%Y-%m-%dT%H:%M:%SZ", &tm);
    text_set(f, name, text);
}
static bool add_attributes(struct xar *x, struct node *f, const char *path) {
    char names[4096];
    ssize_t n = llistxattr(path, names, sizeof names);
    unsigned id = 0;
    for (char *name = names; n > 0 && name < names + n; name += strlen(name) + 1) {
        if (strncmp(name, "user.", 5)) continue; /* the ones a Mac program sees (libsystem/fs.c) */
        ssize_t size = lgetxattr(path, name, NULL, 0);
        uint8_t *value = size >= 0 ? malloc((size_t)size + 1) : NULL;
        if (!value || (size = lgetxattr(path, name, value, (size_t)size)) < 0) { free(value); continue; }
        char text[12];
        snprintf(text, sizeof text, "%u", id++);
        struct node *ea = node_new(f, "ea");
        bool fine = ea && attribute_set(ea, "id", text) && text_set(ea, "name", name + 5) && store(x, ea, value, (size_t)size);
        free(value);
        if (!fine) return false;
    }
    return true;
}
static struct node *d_xar_add_frompath(struct xar *x, struct node *parent, const char *name, const char *path) {
    char buf[PATH_MAX], text[PATH_MAX];
    if (!x || x->mode == READ || !name || !path) return NULL;
    const char *host_path = dx_path(path, buf, sizeof buf);
    struct stat st;
    if (DX_RET(lstat(host_path, &st))) return NULL;
    const char *type = S_ISREG(st.st_mode) ? "file" : S_ISDIR(st.st_mode) ? "directory" : S_ISLNK(st.st_mode) ? "symlink"
                     : S_ISFIFO(st.st_mode) ? "fifo" : S_ISCHR(st.st_mode) ? "character special" : S_ISBLK(st.st_mode) ? "block special" : "socket";
    struct node *f = add_file(x, parent, name, type);
    if (!f) goto bad;
    if (S_ISLNK(st.st_mode)) {
        ssize_t n = readlink(host_path, text, sizeof text - 1);
        if (n < 0) goto bad;
        text[n] = 0;
        struct node *link = text_set(f, "link", text);
        if (!link || !attribute_set(link, "type", stat(host_path, &(struct stat){0}) ? "broken" : S_ISDIR(st.st_mode) ? "directory" : "file")) goto bad;
    }
    snprintf(text, sizeof text, "%04o", st.st_mode & 07777);
    if (wanted(x, "mode")) text_set(f, "mode", text);
    if (wanted(x, "uid")) number_set(f, "uid", st.st_uid);
    if (wanted(x, "gid")) number_set(f, "gid", st.st_gid);
    struct passwd user, *u = NULL;
    struct group group, *g = NULL;
    char room[4096];
    if (wanted(x, "user") && !getpwuid_r(st.st_uid, &user, room, sizeof room, &u) && u) text_set(f, "user", u->pw_name);
    if (wanted(x, "group") && !getgrgid_r(st.st_gid, &group, room, sizeof room, &g) && g) text_set(f, "group", g->gr_name);
    set_time(x, f, "atime", st.st_atime);
    set_time(x, f, "mtime", st.st_mtime);
    set_time(x, f, "ctime", st.st_ctime);
    if (wanted(x, "inode")) number_set(f, "inode", st.st_ino);
    if (wanted(x, "deviceno")) number_set(f, "deviceno", st.st_dev);
    if (wanted(x, "ea") && !add_attributes(x, f, host_path)) goto bad;
    if (S_ISREG(st.st_mode) && st.st_size && wanted(x, "data")) {
        int fd = DX_RET(open(host_path, O_RDONLY | O_CLOEXEC));
        void *map = fd < 0 ? MAP_FAILED : mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
        if (fd >= 0) close(fd);
        if (map == MAP_FAILED) goto bad;
        bool fine = store(x, at_path(f, "data", true), map, (size_t)st.st_size);
        munmap(map, (size_t)st.st_size);
        if (!fine) goto bad;
    }
    return f;
bad:
    x->failed = true;
    return NULL;
}
DX_FN(xar_add_frompath);

/* ---- extracting ---- */

/* What a data or ea element describes, unpacked and checked. */
static uint8_t *load(struct xar *x, struct node *n, size_t *size) {
    const uint8_t *stored;
    size_t length;
    uint64_t expected;
    if (!heap_range(x, n, &stored, &length, "length") || !number_at(n, "size", &expected) || expected > SSIZE_MAX - 1) return NULL;
    struct node *encoding = named(n->first, "encoding");
    const char *style = encoding ? attribute(encoding, "style") : NULL;
    int how = 0;
    while (style && how < ENCODINGS && strcmp(encodings[how].style, style)) how++;
    if (how == ENCODINGS || !matches(named(n->first, "archived-checksum"), stored, length)) return NULL;
    uint8_t *out = malloc(expected + 1);
    size_t got = expected;
    if (!out) return NULL;
    bool fine = how ? encodings[how].run(true, 0, stored, length, out, &got) : length == expected;
    if (fine && !how) memcpy(out, stored, length);
    if (!fine || got != expected || !matches(named(n->first, "extracted-checksum"), out, got)) { free(out); return NULL; }
    out[got] = 0;
    *size = got;
    return out;
}
static int32_t d_xar_extract_tobuffersz(struct xar *x, struct node *f, char **buffer, size_t *size) {
    struct node *data = x && x->mode == READ && f ? named(f->first, "data") : NULL;
    if (!data || !buffer || !size) return -1;
    *buffer = (char *)load(x, data, size);
    return *buffer ? 0 : -1;
}
DX_FN(xar_extract_tobuffersz);
static int32_t d_xar_extract_tobuffer(struct xar *x, struct node *f, char **buffer) {
    size_t size;
    return d_xar_extract_tobuffersz(x, f, buffer, &size);
}
DX_FN(xar_extract_tobuffer);

static struct node *with_id(struct node *n, const char *id) {
    for (n = named(n, "file"); n; n = named(n->next, "file")) {
        const char *own = attribute(n, "id");
        struct node *found = own && !strcmp(own, id) ? n : with_id(n->first, id);
        if (found) return found;
    }
    return NULL;
}
static bool time_at(struct node *f, const char *name, struct timespec *out) {
    const char *text = text_at(f, name);
    struct tm tm = {0};
    if (!text || !strptime(text, "%Y-%m-%dT%H:%M:%S", &tm)) return false;
    *out = (struct timespec){timegm(&tm), 0};
    return true;
}
/* Owner, permissions, extended attributes and times, as far as they are in
 * the archive. Only root can give a file away. */
static bool dress(struct xar *x, struct node *f, const char *path, bool link) {
    bool fine = true;
    if (!geteuid()) {
        uint64_t uid, gid;
        const char *name = text_at(f, "user"), *group_name = text_at(f, "group");
        struct passwd user, *u = NULL;
        struct group group, *g = NULL;
        char room[4096], more[4096];
        if (name) getpwnam_r(name, &user, room, sizeof room, &u);
        if (group_name) getgrnam_r(group_name, &group, more, sizeof more, &g);
        uid_t owner = u ? u->pw_uid : number_at(f, "uid", &uid) ? (uid_t)uid : (uid_t)-1;
        gid_t owners = g ? g->gr_gid : number_at(f, "gid", &gid) ? (gid_t)gid : (gid_t)-1;
        if (lchown(path, owner, owners)) fine = false;
    }
    const char *mode = text_at(f, "mode");
    if (mode && !link) {
        mode_t bits = (mode_t)strtoul(mode, NULL, 8) & 07777;
        const char *keep = option(x, "savesuid");
        if (!keep || strcmp(keep, "true")) bits &= 01777;
        if (chmod(path, bits)) fine = false;
    }
    for (struct node *ea = named(f->first, "ea"); ea; ea = named(ea->next, "ea")) {
        const char *name = text_at(ea, "name");
        char host_name[XATTR_NAME_MAX + 1];
        size_t size;
        uint8_t *value = name && snprintf(host_name, sizeof host_name, "user.%s", name) < (int)sizeof host_name ? load(x, ea, &size) : NULL;
        if (!value) fine = false;
        else if (lsetxattr(path, host_name, value, size, 0) && errno != ENOTSUP && errno != EPERM) fine = false;
        free(value);
    }
    struct timespec times[2] = {{0, UTIME_OMIT}, {0, UTIME_OMIT}};
    time_at(f, "atime", &times[0]);
    if (time_at(f, "mtime", &times[1]) || times[0].tv_nsec != UTIME_OMIT) utimensat(AT_FDCWD, path, times, AT_SYMLINK_NOFOLLOW);
    return fine;
}
static int32_t extract_to(struct xar *x, struct node *f, const char *path) {
    char buf[PATH_MAX];
    const char *to = dx_path(path, buf, sizeof buf), *type = text_at(f, "type");
    if (!type) return -1;
    if (!strcmp(type, "directory")) {
        struct stat st;
        if (mkdir(to, 0777) && (errno != EEXIST || stat(to, &st) || !S_ISDIR(st.st_mode))) return DX_RET(-1);
        return dress(x, f, to, false) ? 0 : -1;
    }
    if (unlink(to) && errno != ENOENT) return DX_RET(-1);
    if (!strcmp(type, "symlink")) {
        const char *target = text_at(f, "link");
        if (!target || DX_RET(symlink(target, to))) return -1;
        return dress(x, f, to, true) ? 0 : -1;
    }
    if (!strcmp(type, "hardlink")) {
        const char *id = attribute(named(f->first, "type"), "link");
        struct node *original = id ? with_id(x->toc->first, id) : NULL;
        if (original && original != f) {
            char other[PATH_MAX], *from = path_of(original, true);
            int done = from ? DX_RET(link(dx_path(from, other, sizeof other), to)) : -1;
            free(from);
            return done;
        }
        /* The first of them has the data. */
    } else if (!strcmp(type, "fifo")) {
        if (DX_RET(mkfifo(to, 0666))) return -1;
        return dress(x, f, to, false) ? 0 : -1;
    } else if (strcmp(type, "file")) {
        return -1; /* devices and sockets */
    }
    struct node *data = named(f->first, "data");
    size_t size = 0;
    uint8_t *bytes = data ? load(x, data, &size) : NULL;
    if (data && !bytes) return -1;
    int fd = DX_RET(open(to, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0666));
    bool fine = fd >= 0 && write_all(fd, bytes, size);
    if (fd >= 0 && close(fd)) fine = false;
    free(bytes);
    return fine && dress(x, f, to, false) ? 0 : -1;
}
static int32_t d_xar_extract_tofile(struct xar *x, struct node *f, const char *path) {
    return x && x->mode == READ && f && path ? extract_to(x, f, path) : -1;
}
DX_FN(xar_extract_tofile);
/* At its own path below the current folder. */
static int32_t d_xar_extract(struct xar *x, struct node *f) {
    char *path = x && x->mode == READ ? path_of(f, true) : NULL;
    if (!path) return -1;
    for (char *slash = strchr(path, '/'); slash; slash = strchr(slash + 1, '/')) {
        *slash = 0;
        mkdir(path, 0777);
        *slash = '/';
    }
    int32_t done = extract_to(x, f, path);
    free(path);
    return done;
}
DX_FN(xar_extract);
/* 0 when the file's data is what the archive says it is. */
static int32_t d_xar_verify(struct xar *x, struct node *f) {
    if (!x || x->mode != READ || !f) return -1;
    struct node *data = named(f->first, "data");
    size_t size;
    uint8_t *bytes = data ? load(x, data, &size) : NULL;
    free(bytes);
    return data && !bytes ? -1 : 0;
}
DX_FN(xar_verify);
