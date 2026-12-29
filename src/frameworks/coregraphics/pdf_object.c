/* PDF objects: the arena they live in, reading them from text, and looking
 * things up in them with references followed. */
#include <string.h>

#include "pdf.h"

/* ---- memory ---- */

struct pdf_block { struct pdf_block *next; size_t used, size; _Alignas(16) uint8_t bytes[]; };

void *pdf_alloc(struct pdf_arena *a, size_t size) {
    size = (size + 15) & ~(size_t)15;
    struct pdf_block *b = a->blocks;
    if (!b || b->size - b->used < size) {
        size_t room = size > 16384 ? size : 16384;
        b = calloc(1, sizeof *b + room);
        if (!b) dx_fatal("out of memory reading a PDF");
        b->size = room;
        /* a large block goes behind the one in use, which still has room */
        if (a->blocks && size > 16384) b->next = a->blocks->next, a->blocks->next = b;
        else b->next = a->blocks, a->blocks = b;
    }
    void *p = b->bytes + b->used;
    b->used += size;
    return p;
}
void pdf_arena_free(struct pdf_arena *a) {
    while (a->blocks) {
        struct pdf_block *b = a->blocks;
        a->blocks = b->next;
        free(b);
    }
}

static size_t grown(size_t capacity) { return capacity ? capacity * 2 : 8; }
void pdf_append(struct pdf_arena *arena, struct pdf_array *a, struct pdf_object o) {
    if (a->count == a->capacity) {
        struct pdf_object *more = pdf_alloc(arena, grown(a->capacity) * sizeof *more);
        if (a->count) memcpy(more, a->items, a->count * sizeof *more);
        a->items = more;
        a->capacity = grown(a->capacity);
    }
    a->items[a->count++] = o;
}
void pdf_set(struct pdf_arena *arena, struct pdf_dictionary *d, const char *key, struct pdf_object o) {
    for (size_t i = 0; i < d->count; i++)
        if (!strcmp(d->entries[i].key, key)) { d->entries[i].value = o; return; }
    if (d->count == d->capacity) {
        struct pdf_entry *more = pdf_alloc(arena, grown(d->capacity) * sizeof *more);
        if (d->count) memcpy(more, d->entries, d->count * sizeof *more);
        d->entries = more;
        d->capacity = grown(d->capacity);
    }
    d->entries[d->count++] = (struct pdf_entry){key, o};
}

/* ---- reading ---- */

bool pdf_is_space(int c) { return c == 0 || c == 9 || c == 10 || c == 12 || c == 13 || c == 32; }
bool pdf_is_delimiter(int c) { return c && strchr("()<>[]{}/%", c); }

void pdf_skip_space(struct pdf_lexer *l) {
    while (l->at < l->end) {
        if (pdf_is_space(*l->at)) l->at++;
        else if (*l->at == '%')
            while (l->at < l->end && *l->at != '\n' && *l->at != '\r') l->at++;
        else return;
    }
}

static int hex(int c) {
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}

static struct pdf_object read_name(struct pdf_lexer *l) {
    const uint8_t *from = ++l->at;
    while (l->at < l->end && !pdf_is_space(*l->at) && !pdf_is_delimiter(*l->at)) l->at++;
    char *name = pdf_alloc(l->arena, (size_t)(l->at - from) + 1), *to = name;
    for (const uint8_t *p = from; p < l->at; p++) {
        if (*p == '#' && l->at - p > 2 && hex(p[1]) >= 0 && hex(p[2]) >= 0) *to++ = (char)(hex(p[1]) << 4 | hex(p[2])), p += 2;
        else *to++ = (char)*p;
    }
    return (struct pdf_object){PDF_NAME, {.name = name}};
}

static struct pdf_object string_of(struct pdf_lexer *l, uint8_t *bytes, size_t n) {
    struct pdf_string *s = pdf_alloc(l->arena, sizeof *s);
    s->bytes = bytes;
    s->length = n;
    return (struct pdf_object){PDF_STRING, {.string = s}};
}
static struct pdf_object read_hex_string(struct pdf_lexer *l) {
    const uint8_t *from = ++l->at;
    while (l->at < l->end && *l->at != '>') l->at++;
    uint8_t *bytes = pdf_alloc(l->arena, (size_t)(l->at - from) / 2 + 2);
    size_t digits = 0;
    for (const uint8_t *p = from; p < l->at; p++) {
        int v = hex(*p);
        if (v < 0) continue;
        bytes[digits / 2] |= (uint8_t)(digits & 1 ? v : v << 4);
        digits++;
    }
    if (l->at < l->end) l->at++;
    return string_of(l, bytes, (digits + 1) / 2);
}
static struct pdf_object read_string(struct pdf_lexer *l) {
    /* Its end first, for the room it needs. */
    const uint8_t *p = ++l->at;
    for (int depth = 1; p < l->end; p++) {
        if (*p == '\\') p++;
        else if (*p == '(') depth++;
        else if (*p == ')' && !--depth) break;
    }
    const uint8_t *end = p < l->end ? p : l->end;
    uint8_t *bytes = pdf_alloc(l->arena, (size_t)(end - l->at) + 1), *to = bytes;
    for (p = l->at; p < end; p++) {
        if (*p == '\r') {                                      /* any end of line is one \n */
            if (p + 1 < end && p[1] == '\n') p++;
            *to++ = '\n';
            continue;
        }
        if (*p != '\\') { *to++ = *p; continue; }
        if (++p >= end) break;
        switch (*p) {
        case 'n': *to++ = '\n'; break;
        case 'r': *to++ = '\r'; break;
        case 't': *to++ = '\t'; break;
        case 'b': *to++ = '\b'; break;
        case 'f': *to++ = '\f'; break;
        case '\r': if (p + 1 < end && p[1] == '\n') p++; break;
        case '\n': break;
        default:
            if (*p >= '0' && *p <= '7') {
                int v = 0, k = 0;
                for (; k < 3 && p < end && *p >= '0' && *p <= '7'; k++) v = v * 8 + *p++ - '0';
                p--;
                *to++ = (uint8_t)v;
            } else *to++ = *p;
        }
    }
    l->at = end < l->end ? end + 1 : end;
    return string_of(l, bytes, (size_t)(to - bytes));
}

/* A number, or false with nothing taken. Odd ones that other readers take
 * (`--5`, `1.2-3`) are read up to where they stop making sense. */
static bool read_number(struct pdf_lexer *l, struct pdf_object *out) {
    const uint8_t *p = l->at;
    bool negative = false, real = false, digits = false;
    while (p < l->end && (*p == '+' || *p == '-')) negative = *p++ == '-';
    double value = 0, place = 1;
    long whole = 0;
    bool large = false;
    for (; p < l->end; p++) {
        if (*p >= '0' && *p <= '9') {
            digits = true;
            if (real) value += (*p - '0') * (place /= 10);
            else {
                value = value * 10 + (*p - '0');
                if (__builtin_mul_overflow(whole, 10, &whole) || __builtin_add_overflow(whole, *p - '0', &whole)) large = true;
            }
        } else if (*p == '.' && !real) real = true;
        else break;
    }
    if (!digits && !real) return false;
    while (p < l->end && !pdf_is_space(*p) && !pdf_is_delimiter(*p) && (*p == '-' || *p == '.' || (*p >= '0' && *p <= '9'))) p++;
    l->at = p;
    if (real || large) *out = (struct pdf_object){PDF_REAL, {.real = negative ? -value : value}};
    else *out = (struct pdf_object){PDF_INTEGER, {.integer = negative ? -whole : whole}};
    return true;
}

/* After a number: ` G R`, which makes it a reference. */
static bool read_reference(struct pdf_lexer *l, struct pdf_object *number) {
    if (!l->references || number->type != PDF_INTEGER || number->integer < 0 || number->integer > INT32_MAX) return false;
    struct pdf_lexer ahead = *l;
    pdf_skip_space(&ahead);
    struct pdf_object generation;
    if (ahead.at >= ahead.end || *ahead.at < '0' || *ahead.at > '9' || !read_number(&ahead, &generation) ||
        generation.type != PDF_INTEGER || generation.integer > 65535) return false;
    pdf_skip_space(&ahead);
    if (ahead.at >= ahead.end || *ahead.at != 'R' ||
        (ahead.at + 1 < ahead.end && !pdf_is_space(ahead.at[1]) && !pdf_is_delimiter(ahead.at[1]))) return false;
    l->at = ahead.at + 1;
    *number = (struct pdf_object){PDF_REFERENCE, {.reference = {(int)number->integer, (int)generation.integer}}};
    return true;
}

static struct pdf_object read_array(struct pdf_lexer *l) {
    l->at++;
    struct pdf_array *a = pdf_alloc(l->arena, sizeof *a);
    a->doc = l->doc;
    for (;;) {
        pdf_skip_space(l);
        if (l->at >= l->end) break;
        if (*l->at == ']') { l->at++; break; }
        const uint8_t *before = l->at;
        struct pdf_object o = pdf_next(l);
        if (o.type == PDF_END) break;
        if (o.type == PDF_OPERATOR) {                          /* not closed: the word is the file's */
            if (!strcmp(o.name, "endobj") || !strcmp(o.name, "endstream")) { l->at = before; break; }
            continue;
        }
        pdf_append(l->arena, a, o);
    }
    return (struct pdf_object){PDF_ARRAY, {.array = a}};
}
static struct pdf_object read_dictionary(struct pdf_lexer *l) {
    l->at += 2;
    struct pdf_dictionary *d = pdf_alloc(l->arena, sizeof *d);
    d->doc = l->doc;
    for (;;) {
        pdf_skip_space(l);
        if (l->at >= l->end) break;
        if (*l->at == '>') { l->at += l->end - l->at > 1 && l->at[1] == '>' ? 2 : 1; break; }
        const uint8_t *before = l->at;
        struct pdf_object key = pdf_next(l);
        if (key.type == PDF_END) break;
        if (key.type == PDF_OPERATOR && (!strcmp(key.name, "endobj") || !strcmp(key.name, "stream"))) { l->at = before; break; }
        if (key.type != PDF_NAME) continue;
        pdf_skip_space(l);
        if (l->at < l->end && *l->at == '>') continue;         /* a key without a value */
        struct pdf_object value = pdf_next(l);
        if (value.type != PDF_OPERATOR && value.type != PDF_END && value.type != PDF_NULL) pdf_set(l->arena, d, key.name, value);
    }
    return (struct pdf_object){PDF_DICTIONARY, {.dictionary = d}};
}

struct pdf_object pdf_next(struct pdf_lexer *l) {
    struct pdf_object o = {PDF_NULL, {0}};
    pdf_skip_space(l);
    if (l->at >= l->end) return (struct pdf_object){PDF_END, {0}};
    int c = *l->at;
    if (c == '/') return read_name(l);
    if (c == '(') return read_string(l);
    if (c == '[' || (c == '<' && l->end - l->at > 1 && l->at[1] == '<')) {
        if (l->depth > 200) { l->at = l->end; return (struct pdf_object){PDF_END, {0}}; }
        l->depth++;
        o = c == '[' ? read_array(l) : read_dictionary(l);
        l->depth--;
        return o;
    }
    if (c == '<') return read_hex_string(l);
    if (((c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.') && read_number(l, &o)) {
        read_reference(l, &o);
        return o;
    }
    const uint8_t *from = l->at++;
    if (!pdf_is_delimiter(c))
        while (l->at < l->end && !pdf_is_space(*l->at) && !pdf_is_delimiter(*l->at)) l->at++;
    size_t n = (size_t)(l->at - from);
    if (n == 4 && !memcmp(from, "true", 4)) return (struct pdf_object){PDF_BOOLEAN, {.boolean = true}};
    if (n == 5 && !memcmp(from, "false", 5)) return (struct pdf_object){PDF_BOOLEAN, {.boolean = false}};
    if (n == 4 && !memcmp(from, "null", 4)) return o;
    char *word = pdf_alloc(l->arena, n + 1);
    memcpy(word, from, n);
    return (struct pdf_object){PDF_OPERATOR, {.name = word}};
}

/* ---- looking things up ---- */

struct pdf_object pdf_get(const struct pdf_dictionary *d, const char *key) {
    for (size_t i = 0; d && i < d->count; i++)
        if (!strcmp(d->entries[i].key, key)) return pdf_resolve(d->doc, d->entries[i].value);
    return (struct pdf_object){PDF_NULL, {0}};
}
struct pdf_object pdf_at(const struct pdf_array *a, size_t i) {
    return a && i < a->count ? pdf_resolve(a->doc, a->items[i]) : (struct pdf_object){PDF_NULL, {0}};
}
struct pdf_dictionary *pdf_get_dictionary(const struct pdf_dictionary *d, const char *key) {
    struct pdf_object o = pdf_get(d, key);
    return o.type == PDF_DICTIONARY ? o.dictionary : o.type == PDF_STREAM ? o.stream->dictionary : NULL;
}
struct pdf_array *pdf_get_array(const struct pdf_dictionary *d, const char *key) {
    struct pdf_object o = pdf_get(d, key);
    return o.type == PDF_ARRAY ? o.array : NULL;
}
const char *pdf_get_name(const struct pdf_dictionary *d, const char *key) {
    struct pdf_object o = pdf_get(d, key);
    return o.type == PDF_NAME ? o.name : NULL;
}
bool pdf_number(struct pdf_object o, double *out) {
    if (o.type == PDF_INTEGER) *out = (double)o.integer;
    else if (o.type == PDF_REAL) *out = o.real;
    else return false;
    return true;
}
double pdf_get_number(const struct pdf_dictionary *d, const char *key, double otherwise) {
    pdf_number(pdf_get(d, key), &otherwise);
    return otherwise;
}
size_t pdf_numbers(const struct pdf_array *a, double *out, size_t n) {
    size_t i = 0;
    while (a && i < n && i < a->count && pdf_number(pdf_at(a, i), &out[i])) i++;
    return i;
}
/* Any two opposite corners, in the file; the rectangle between them, here. */
bool pdf_get_rect(const struct pdf_dictionary *d, const char *key, CGRect *out) {
    double v[4];
    if (pdf_numbers(pdf_get_array(d, key), v, 4) != 4) return false;
    *out = (CGRect){{fmin(v[0], v[2]), fmin(v[1], v[3])}, {fabs(v[2] - v[0]), fabs(v[3] - v[1])}};
    return true;
}
CGAffineTransform pdf_get_matrix(const struct pdf_dictionary *d, const char *key) {
    double v[6];
    if (pdf_numbers(pdf_get_array(d, key), v, 6) != 6) return CG_IDENTITY;
    return (CGAffineTransform){v[0], v[1], v[2], v[3], v[4], v[5]};
}
