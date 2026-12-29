/* A PDF file: its cross-reference table, in either form, objects read when
 * first asked for, and the page tree. A file whose table is missing or wrong
 * is searched for its objects instead, as other readers do. */
#include <string.h>

#include "pdf.h"

enum { FREE, AT_OFFSET, IN_STREAM };
enum { MOST_OBJECTS = 8388607 };

static struct pdf_lexer lexer_at(struct pdf_document *doc, size_t at) {
    return (struct pdf_lexer){doc->data + (at < doc->size ? at : doc->size), doc->data + doc->size, &doc->arena, doc, true, 0};
}
static bool word(struct pdf_lexer *l, const char *w) {
    pdf_skip_space(l);
    size_t n = strlen(w);
    if ((size_t)(l->end - l->at) < n || memcmp(l->at, w, n)) return false;
    l->at += n;
    return true;
}
static bool whole(struct pdf_lexer *l, long *out) {
    struct pdf_lexer ahead = *l;
    ahead.references = false;
    struct pdf_object o = pdf_next(&ahead);
    if (o.type != PDF_INTEGER) return false;
    *out = o.integer;
    l->at = ahead.at;
    return true;
}

/* ---- the cross-reference table ---- */

static struct pdf_xref *entry(struct pdf_document *doc, size_t number) {
    if (number > MOST_OBJECTS) return NULL;
    if (number >= doc->xref_count) {
        size_t count = number + 1 > doc->xref_count * 2 ? number + 1 : doc->xref_count * 2;
        struct pdf_xref *more = realloc(doc->xref, count * sizeof *more);
        if (!more) return NULL;
        memset(more + doc->xref_count, 0, (count - doc->xref_count) * sizeof *more);
        doc->xref = more;
        doc->xref_count = count;
    }
    return &doc->xref[number];
}
/* The newest table is read first, so what is known already stays. */
static void define(struct pdf_document *doc, size_t number, uint8_t kind, size_t at, int generation, bool replace) {
    struct pdf_xref *x = entry(doc, number);
    if (!x || (x->loaded && !replace)) return;
    *x = (struct pdf_xref){.kind = kind, .at = at, .generation = generation, .loaded = true};
}

static bool read_table(struct pdf_document *doc, struct pdf_lexer *l) {
    long first, count;
    while (whole(l, &first)) {
        if (!whole(l, &count) || first < 0 || count < 0 || first + count > MOST_OBJECTS) return false;
        struct pdf_lexer peek = *l;
        long free_at, free_generation;
        /* The first entry is object 0's, whatever the table says it starts from. */
        if (first == 1 && whole(&peek, &free_at) && whole(&peek, &free_generation) && free_at == 0 && free_generation == 65535) first = 0;
        for (long i = 0; i < count; i++) {
            long at, generation;
            if (!whole(l, &at) || !whole(l, &generation)) return false;
            pdf_skip_space(l);
            if (l->at >= l->end) return false;
            int kind = *l->at++;
            if (kind != 'n' && kind != 'f') return false;
            define(doc, (size_t)(first + i), kind == 'n' && at > 0 ? AT_OFFSET : FREE, (size_t)at, (int)generation, false);
        }
    }
    return word(l, "trailer");
}

static uint64_t field(const uint8_t *p, long width) {
    uint64_t v = 0;
    while (width-- > 0) v = v << 8 | *p++;
    return v;
}
static bool read_stream_table(struct pdf_document *doc, const struct pdf_stream *s) {
    double w[3], index[2];
    if (pdf_numbers(pdf_get_array(s->dictionary, "W"), w, 3) != 3) return false;
    for (int i = 0; i < 3; i++) if (w[i] < 0 || w[i] > 8) return false;
    size_t length, row = (size_t)(w[0] + w[1] + w[2]);
    enum pdf_format format;
    uint8_t *bytes = pdf_stream_bytes(s, &length, &format);
    if (!bytes || !row) { free(bytes); return false; }
    struct pdf_array *sections = pdf_get_array(s->dictionary, "Index");
    const uint8_t *p = bytes;
    for (size_t k = 0; k == 0 || (sections && k + 1 < sections->count); k += 2) {
        index[0] = 0, index[1] = pdf_get_number(s->dictionary, "Size", 0);
        if (sections && (!pdf_number(pdf_at(sections, k), &index[0]) || !pdf_number(pdf_at(sections, k + 1), &index[1]))) break;
        for (double i = 0; i < index[1] && (size_t)(bytes + length - p) >= row; i++, p += row) {
            uint64_t kind = w[0] > 0 ? field(p, (long)w[0]) : 1;
            uint64_t second = field(p + (long)w[0], (long)w[1]), third = field(p + (long)(w[0] + w[1]), (long)w[2]);
            if (index[0] + i >= 0) define(doc, (size_t)(index[0] + i), kind == 1 ? AT_OFFSET : kind == 2 ? IN_STREAM : FREE, second, (int)third, false);
        }
    }
    free(bytes);
    return true;
}

/* ---- objects ---- */

static void decrypt_strings(struct pdf_document *doc, struct pdf_object o, int number, int generation) {
    if (o.type == PDF_STRING) o.string->length = pdf_decrypt(doc->crypt, number, generation, "StrF", o.string->bytes, o.string->length);
    else if (o.type == PDF_ARRAY) for (size_t i = 0; i < o.array->count; i++) decrypt_strings(doc, o.array->items[i], number, generation);
    else if (o.type == PDF_STREAM) decrypt_strings(doc, (struct pdf_object){PDF_DICTIONARY, {.dictionary = o.stream->dictionary}}, number, generation);
    else if (o.type == PDF_DICTIONARY) for (size_t i = 0; i < o.dictionary->count; i++) decrypt_strings(doc, o.dictionary->entries[i].value, number, generation);
}

static const uint8_t *find(const uint8_t *from, const uint8_t *end, const char *what) {
    return from < end ? memmem(from, (size_t)(end - from), what, strlen(what)) : NULL;
}

/* The object at an offset, which has to be the one numbered so (any, for a
 * negative number, which then tells what it was). */
static bool read_object(struct pdf_document *doc, size_t at, long *number, struct pdf_object *out) {
    struct pdf_lexer l = lexer_at(doc, at);
    long found, generation;
    if (!whole(&l, &found) || !whole(&l, &generation) || !word(&l, "obj") || (*number >= 0 && found != *number)) return false;
    *number = found;
    *out = pdf_next(&l);
    if (out->type == PDF_OPERATOR || out->type == PDF_END) *out = (struct pdf_object){PDF_NULL, {0}};
    if (out->type == PDF_DICTIONARY && word(&l, "stream")) {
        if (l.at < l.end && *l.at == '\r') l.at++;
        if (l.at < l.end && *l.at == '\n') l.at++;
        double length = pdf_get_number(out->dictionary, "Length", -1);
        const uint8_t *end = length >= 0 && length <= (double)(l.end - l.at) ? l.at + (size_t)length : NULL;
        struct pdf_lexer after = l;
        if (end) after.at = end;
        if (!end || !word(&after, "endstream")) {                 /* the length is wrong: up to the next one */
            end = find(l.at, l.end, "endstream");
            if (!end) end = l.end;
            if (end > l.at && end[-1] == '\n') end--;
            if (end > l.at && end[-1] == '\r') end--;
        }
        struct pdf_stream *s = pdf_alloc(&doc->arena, sizeof *s);
        *s = (struct pdf_stream){doc, out->dictionary, l.at, (size_t)(end - l.at), (int)found, (int)generation};
        *out = (struct pdf_object){PDF_STREAM, {.stream = s}};
    }
    if (doc->crypt) decrypt_strings(doc, *out, (int)found, (int)generation);
    return true;
}

/* All the objects of an object stream at once. */
static void read_object_stream(struct pdf_document *doc, size_t number, bool add) {
    struct pdf_object holder = pdf_resolve(doc, (struct pdf_object){PDF_REFERENCE, {.reference = {(int)number, 0}}});
    if (holder.type != PDF_STREAM) return;
    size_t length;
    enum pdf_format format;
    uint8_t *bytes = pdf_stream_bytes(holder.stream, &length, &format);
    double count = pdf_get_number(holder.stream->dictionary, "N", 0), first = pdf_get_number(holder.stream->dictionary, "First", 0);
    if (!bytes || first < 0 || first > (double)length) { free(bytes); return; }
    struct pdf_lexer head = {bytes, bytes + length, &doc->arena, doc, true, 0};
    for (double i = 0; i < count; i++) {
        long object, at;
        if (!whole(&head, &object) || !whole(&head, &at) || at < 0 || object < 0 || (double)at > (double)length - first) break;
        if (add) define(doc, (size_t)object, IN_STREAM, number, (int)i, true);
        struct pdf_xref *x = (size_t)object < doc->xref_count ? &doc->xref[object] : NULL;
        if (!x || x->kind != IN_STREAM || x->at != number || x->object.type) continue;
        struct pdf_lexer body = {bytes + (size_t)first + at, bytes + length, &doc->arena, doc, true, 0};
        struct pdf_object o = pdf_next(&body);
        if (o.type == PDF_OPERATOR || o.type == PDF_END) o = (struct pdf_object){PDF_NULL, {0}};
        doc->xref[object].object = o;
    }
    free(bytes);
}

struct pdf_object pdf_resolve(struct pdf_document *doc, struct pdf_object o) {
    static const struct pdf_object none = {PDF_NULL, {0}};
    for (int hops = 0; o.type == PDF_REFERENCE; hops++) {
        size_t number = (size_t)o.reference.number;
        if (!doc || hops > 32) return none;
        pthread_mutex_lock(&doc->lock);
        o = none;
        if (number < doc->xref_count && !doc->xref[number].loading) {
            struct pdf_xref x = doc->xref[number];
            if (!x.object.type && x.kind != FREE) {
                doc->xref[number].loading = true;
                long wanted = (long)number;
                struct pdf_object read = none;
                if (x.kind == AT_OFFSET) read_object(doc, x.at, &wanted, &read);
                else read_object_stream(doc, x.at, false), read = doc->xref[number].object.type ? doc->xref[number].object : none;
                doc->xref[number].object = read;
                doc->xref[number].loading = false;
            }
            if (doc->xref[number].object.type) o = doc->xref[number].object;
        }
        pthread_mutex_unlock(&doc->lock);
    }
    return o;
}

/* ---- opening ---- */

static bool read_xref(struct pdf_document *doc, size_t at) {
    size_t seen[256];
    int count = 0;
    bool any = false;
    while (count < 256) {
        for (int i = 0; i < count; i++) if (seen[i] == at) return any;
        seen[count++] = at;
        struct pdf_lexer l = lexer_at(doc, at);
        struct pdf_dictionary *trailer;
        if (word(&l, "xref")) {
            if (!read_table(doc, &l)) return any;
            struct pdf_object o = pdf_next(&l);
            if (o.type != PDF_DICTIONARY) return any;
            trailer = o.dictionary;
            double hybrid = pdf_get_number(trailer, "XRefStm", -1);
            long number = -1;
            struct pdf_object s;
            if (hybrid >= 0 && read_object(doc, (size_t)hybrid, &number, &s) && s.type == PDF_STREAM) read_stream_table(doc, s.stream);
        } else {
            long number = -1;
            struct pdf_object s;
            if (!read_object(doc, at, &number, &s) || s.type != PDF_STREAM || !read_stream_table(doc, s.stream)) return any;
            trailer = s.stream->dictionary;
        }
        if (!doc->trailer) doc->trailer = trailer;
        any = true;
        double before = pdf_get_number(trailer, "Prev", -1);
        if (before < 0) return true;
        at = (size_t)before;
    }
    return any;
}

/* Every `N G obj` in the file; a later one replaces an earlier. */
static void search(struct pdf_document *doc) {
    free(doc->xref);
    doc->xref = NULL;
    doc->xref_count = 0;
    doc->trailer = NULL;
    const uint8_t *end = doc->data + doc->size;
    for (const uint8_t *p = doc->data; (p = find(p, end, "obj")); p += 3) {
        const uint8_t *q = p;
        if (q > doc->data + 2 && !memcmp(q - 3, "end", 3)) continue;
        int fields = 0;
        for (; fields < 2; fields++) {                          /* back over the generation and the number */
            while (q > doc->data && pdf_is_space(q[-1])) q--;
            const uint8_t *digits = q;
            while (q > doc->data && q[-1] >= '0' && q[-1] <= '9') q--;
            if (q == digits) break;
        }
        if (fields < 2) continue;
        struct pdf_lexer l = lexer_at(doc, (size_t)(q - doc->data));
        long number;
        if (whole(&l, &number) && number > 0) define(doc, (size_t)number, AT_OFFSET, (size_t)(q - doc->data), 0, true);
    }
    for (const uint8_t *p = doc->data; (p = find(p, end, "trailer")); p += 7) {
        struct pdf_lexer l = lexer_at(doc, (size_t)(p + 7 - doc->data));
        struct pdf_object o = pdf_next(&l);
        if (o.type == PDF_DICTIONARY && pdf_get_dictionary(o.dictionary, "Root")) doc->trailer = o.dictionary;
    }
    for (size_t i = 0; i < doc->xref_count; i++) {
        struct pdf_object o = pdf_resolve(doc, (struct pdf_object){PDF_REFERENCE, {.reference = {(int)i, 0}}});
        const char *type = o.type == PDF_STREAM ? pdf_get_name(o.stream->dictionary, "Type") : NULL;
        if (type && !strcmp(type, "ObjStm")) read_object_stream(doc, i, true);
        else if (type && !strcmp(type, "XRef") && !doc->trailer) doc->trailer = o.stream->dictionary;
    }
    if (doc->trailer) return;
    struct pdf_dictionary *made = pdf_alloc(&doc->arena, sizeof *made);
    made->doc = doc;
    for (size_t i = 0; i < doc->xref_count; i++) {
        struct pdf_object ref = {PDF_REFERENCE, {.reference = {(int)i, 0}}}, o = pdf_resolve(doc, ref);
        const char *type = o.type == PDF_DICTIONARY ? pdf_get_name(o.dictionary, "Type") : NULL;
        if (type && !strcmp(type, "Catalog")) pdf_set(&doc->arena, made, "Root", ref), doc->trailer = made;
    }
}

static void add_pages(struct pdf_document *doc, struct pdf_dictionary *node, size_t *capacity, int depth) {
    if (!node || depth > 64) return;
    struct pdf_array *kids = pdf_get_array(node, "Kids");
    const char *type = pdf_get_name(node, "Type");
    if (!kids || (type && !strcmp(type, "Page"))) {
        if (doc->page_count == *capacity) {
            struct pdf_dictionary **more = realloc(doc->pages, (*capacity = *capacity ? *capacity * 2 : 16) * sizeof *more);
            if (!more) return;
            doc->pages = more;
        }
        doc->pages[doc->page_count++] = node;
        return;
    }
    for (size_t i = 0; i < kids->count && doc->page_count < 1000000; i++) {
        struct pdf_object kid = pdf_at(kids, i);
        if (kid.type == PDF_DICTIONARY && kid.dictionary != node) add_pages(doc, kid.dictionary, capacity, depth + 1);
    }
}
void pdf_load_pages(struct pdf_document *doc) {
    size_t capacity = 0;
    if (!doc->page_count) add_pages(doc, pdf_get_dictionary(doc->catalog, "Pages"), &capacity, 0);
}

static bool find_catalog(struct pdf_document *doc) {
    doc->catalog = pdf_get_dictionary(doc->trailer, "Root");
    const char *version = pdf_get_name(doc->catalog, "Version");
    if (version && version[0] >= '1' && version[0] <= '9' && version[1] == '.') doc->major = version[0] - '0', doc->minor = atoi(version + 2);
    if (doc->crypt && !pdf_crypt_unlocked(doc->crypt)) return true;             /* the catalog may be encrypted */
    return doc->catalog && pdf_get_dictionary(doc->catalog, "Pages");
}
/* Encryption is known before anything it may cover is read: the Encrypt
 * dictionary's own strings are not encrypted. */
static bool set_up(struct pdf_document *doc) {
    if (!doc->trailer) return false;
    struct pdf_dictionary *encrypt = pdf_get_dictionary(doc->trailer, "Encrypt");
    if (encrypt && !doc->crypt) {
        doc->crypt = pdf_crypt_open(doc, encrypt);
        if (!doc->crypt) return false;
        pdf_crypt_unlock(doc->crypt, "");
    }
    return find_catalog(doc);
}

/* What was read while it was locked still has its strings encrypted. */
void pdf_unlocked(struct pdf_document *doc) {
    for (size_t i = 0; i < doc->xref_count; i++) doc->xref[i].object = (struct pdf_object){PDF_NULL, {0}};
    if (find_catalog(doc)) pdf_load_pages(doc);
    if (!doc->page_count) { search(doc); if (set_up(doc)) pdf_load_pages(doc); }
}

struct pdf_document *pdf_document_open(struct cg_provider *provider) {
    if (!provider || !provider->bytes) return NULL;
    /* What comes before the header does not count in the offsets. */
    size_t head = provider->length < 1024 ? provider->length : 1024;
    const uint8_t *start = memmem(provider->bytes, head, "%PDF-", 5);
    if (!start) return NULL;
    struct pdf_document *doc = calloc(1, sizeof *doc);
    if (!doc) return NULL;
    atomic_init(&doc->refs, 1);
    doc->provider = cg_retain(provider);
    doc->data = start;
    doc->size = provider->length - (size_t)(start - provider->bytes);
    pthread_mutexattr_t recursive;
    pthread_mutexattr_init(&recursive);
    pthread_mutexattr_settype(&recursive, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&doc->lock, &recursive);
    pthread_mutexattr_destroy(&recursive);
    if (doc->size >= 8) {
        struct pdf_lexer l = lexer_at(doc, 5);
        long major = 1, minor = 0;
        if (doc->data[5] >= '0' && doc->data[5] <= '9') major = doc->data[5] - '0';
        if (doc->data[6] == '.' && doc->data[7] >= '0' && doc->data[7] <= '9') l.at += 2, whole(&l, &minor);
        doc->major = (int)major, doc->minor = (int)minor;
    }

    const uint8_t *tail = doc->data + (doc->size > 2048 ? doc->size - 2048 : 0), *last = NULL;
    for (const uint8_t *p = tail; (p = find(p, doc->data + doc->size, "startxref")); p += 9) last = p;
    bool good = false;
    if (last) {
        struct pdf_lexer l = lexer_at(doc, (size_t)(last + 9 - doc->data));
        long at;
        good = whole(&l, &at) && at >= 0 && read_xref(doc, (size_t)at) && set_up(doc);
    }
    if (!good) {
        search(doc);
        good = set_up(doc);
    }
    if (!good) { pdf_document_release(doc); return NULL; }
    if (!doc->crypt || pdf_crypt_unlocked(doc->crypt)) {
        pdf_load_pages(doc);
        /* A table that is only a little wrong shows here. */
        if (!doc->page_count && last) { search(doc); if (set_up(doc)) pdf_load_pages(doc); }
    }
    return doc;
}
void pdf_document_release(struct pdf_document *doc) {
    if (!doc || atomic_fetch_sub(&doc->refs, 1) != 1) return;
    pdf_fonts_free(doc);
    pdf_crypt_free(doc->crypt);
    pdf_arena_free(&doc->arena);
    free(doc->xref);
    free(doc->pages);
    cg_release(doc->provider);
    pthread_mutex_destroy(&doc->lock);
    free(doc);
}

/* ---- pages ---- */

struct pdf_object pdf_inherited(const struct pdf_dictionary *page, const char *key) {
    struct pdf_object o = {PDF_NULL, {0}};
    for (int up = 0; page && up < 64 && o.type == PDF_NULL; up++, page = pdf_get_dictionary(page, "Parent")) o = pdf_get(page, key);
    return o;
}

static bool box(const struct pdf_page *page, const char *key, CGRect *out) {
    struct pdf_object o = pdf_inherited(page->dictionary, key);
    double v[4];
    if (o.type != PDF_ARRAY || pdf_numbers(o.array, v, 4) != 4) return false;
    *out = (CGRect){{fmin(v[0], v[2]), fmin(v[1], v[3])}, {fabs(v[2] - v[0]), fabs(v[3] - v[1])}};
    return out->size.width > 0 && out->size.height > 0;
}
static CGRect within(CGRect r, CGRect limit) {
    CGFloat x0 = fmax(r.origin.x, limit.origin.x), x1 = fmin(r.origin.x + r.size.width, limit.origin.x + limit.size.width);
    CGFloat y0 = fmax(r.origin.y, limit.origin.y), y1 = fmin(r.origin.y + r.size.height, limit.origin.y + limit.size.height);
    return x1 > x0 && y1 > y0 ? (CGRect){{x0, y0}, {x1 - x0, y1 - y0}} : limit;
}
CGRect pdf_page_box(const struct pdf_page *page, int which) {
    static const char *const names[] = {"MediaBox", "CropBox", "BleedBox", "TrimBox", "ArtBox"};
    CGRect media, crop, r;
    if (!box(page, "MediaBox", &media)) media = (CGRect){{0, 0}, {612, 792}};
    if (which <= 0 || which > 4) return media;
    crop = box(page, "CropBox", &crop) ? within(crop, media) : media;
    if (which == 1) return crop;
    return box(page, names[which], &r) ? within(r, media) : crop;
}
int pdf_page_rotation(const struct pdf_page *page) {
    double angle = 0;
    pdf_number(pdf_inherited(page->dictionary, "Rotate"), &angle);
    int quarters = (int)lround(fmod(angle, 360) / 90);
    return ((quarters % 4) + 4) % 4 * 90;
}

/* The box turned clockwise, centred on the rectangle and made smaller if it
 * has to be, never larger. */
CGAffineTransform pdf_page_transform(const struct pdf_page *page, int which, CGRect rect, int rotate, bool keep_aspect) {
    CGRect b = pdf_page_box(page, which);
    int turn = (((pdf_page_rotation(page) + rotate) % 360) + 360) % 360;
    CGFloat w = turn % 180 ? b.size.height : b.size.width, h = turn % 180 ? b.size.width : b.size.height;
    CGFloat sx = fmin(1, fabs(rect.size.width) / w), sy = fmin(1, fabs(rect.size.height) / h);
    if (keep_aspect) sx = sy = fmin(sx, sy);
    CGAffineTransform t = {1, 0, 0, 1, -(b.origin.x + b.size.width / 2), -(b.origin.y + b.size.height / 2)};
    static const CGAffineTransform turns[4] = {{1, 0, 0, 1, 0, 0}, {0, -1, 1, 0, 0, 0}, {-1, 0, 0, -1, 0, 0}, {0, 1, -1, 0, 0, 0}};
    t = cg_concat(t, turns[turn / 90 % 4]);
    t = cg_concat(t, (CGAffineTransform){sx, 0, 0, sy, 0, 0});
    return cg_concat(t, (CGAffineTransform){1, 0, 0, 1, rect.origin.x + rect.size.width / 2, rect.origin.y + rect.size.height / 2});
}
