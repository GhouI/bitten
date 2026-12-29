/* CGPDFContext: the file, its pages and what it says about itself. */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "pdf_write.h"
#include "../zlib/zlib_internal.h"

/* ---- text ---- */

void pdf_put(struct pdf_text *t, const void *bytes, size_t n) {
    if (t->n + n + 1 > t->capacity) {
        size_t capacity = (t->n + n + 1) * 2;
        char *more = realloc(t->bytes, capacity);
        if (!more) return;
        t->bytes = more, t->capacity = capacity;
    }
    if (n) memcpy(t->bytes + t->n, bytes, n);
    t->bytes[t->n += n] = 0;
}
void pdf_print(struct pdf_text *t, const char *format, ...) {
    char line[1024];
    va_list args;
    va_start(args, format);
    int n = vsnprintf(line, sizeof line, format, args);
    va_end(args);
    if (n > 0) pdf_put(t, line, (size_t)n < sizeof line ? (size_t)n : sizeof line - 1);
}
/* With no more than six places, by hand: printf's point is the locale's. */
void pdf_reals(struct pdf_text *t, int n, const CGFloat *v) {
    for (int i = 0; i < n; i++) {
        CGFloat x = isfinite(v[i]) ? fmin(fmax(v[i], -1e9), 1e9) : 0;
        long long whole = llround(fabs(x) * 1e6);
        int part = (int)(whole % 1000000), places = 6;
        pdf_print(t, "%s%lld", x < 0 && whole ? "-" : "", whole / 1000000);
        while (places && part % 10 == 0) part /= 10, places--;
        if (places) pdf_print(t, ".%0*d", places, part);
        pdf_put(t, " ", 1);
    }
}
void pdf_matrix(struct pdf_text *t, CGAffineTransform m) { pdf_reals(t, 6, &m.a); }
void pdf_box(struct pdf_text *t, CGRect r) {
    CGFloat v[4] = {r.origin.x, r.origin.y, r.origin.x + r.size.width, r.origin.y + r.size.height};
    pdf_put(t, "[", 1);
    pdf_reals(t, 4, v);
    pdf_put(t, "]", 1);
}

/* ---- objects ---- */

static void write_out(struct pdf_output *o, const void *bytes, size_t n) {
    if (n && !o->closed) cg_consumer_put(o->to, bytes, n), o->at += n;
}
static void write_text(struct pdf_output *o, struct pdf_text *t) {
    write_out(o, t->bytes, t->n);
    free(t->bytes);
    *t = (struct pdf_text){0};
}
int pdf_out_object(struct pdf_output *o) {
    if (o->objects + 1 >= o->capacity) {
        int capacity = o->capacity ? o->capacity * 2 : 64;
        size_t *more = realloc(o->offsets, (size_t)capacity * sizeof *more);
        if (!more) return o->objects;
        o->offsets = more, o->capacity = capacity;
    }
    o->offsets[++o->objects] = 0;
    return o->objects;
}
static void begin_object(struct pdf_output *o, int object, struct pdf_text *t) {
    o->offsets[object] = o->at;
    pdf_print(t, "%d 0 obj\n", object);
}
void pdf_out_write(struct pdf_output *o, int object, const struct pdf_text *body) {
    struct pdf_text t = {0};
    begin_object(o, object, &t);
    pdf_put(&t, body->bytes, body->n);
    pdf_print(&t, "\nendobj\n");
    write_text(o, &t);
}
void pdf_out_raw_stream(struct pdf_output *o, int object, const char *dictionary, const void *bytes, size_t n) {
    struct pdf_text t = {0};
    begin_object(o, object, &t);
    pdf_print(&t, "<<");
    pdf_put(&t, dictionary, strlen(dictionary));
    pdf_print(&t, " /Length %zu>>\nstream\n", n);
    pdf_put(&t, bytes, n);
    pdf_print(&t, "\nendstream\nendobj\n");
    write_text(o, &t);
}
void pdf_out_stream(struct pdf_output *o, int object, const char *dictionary, const void *bytes, size_t n) {
    unsigned long room = n + n / 1000 + 128;
    uint8_t *packed = n < 0x7fffffff ? malloc(room) : NULL;
    dz_stream s = {0};
    bool good = packed && dz_deflate_init(&s, 6, Z_DEFLATED, 15, 8, 0, DZ_VERSION, sizeof s) == Z_OK;
    if (good) {
        s.next_in = (void *)(n ? bytes : "");
        s.avail_in = (unsigned)n;
        s.next_out = packed;
        s.avail_out = (unsigned)room;
        good = dz_deflate(&s, Z_FINISH) == Z_STREAM_END;
        room = s.total_out;
        dz_deflate_end(&s);
    }
    struct pdf_text d = {0};
    pdf_put(&d, dictionary, strlen(dictionary));
    if (good) pdf_print(&d, " /Filter /FlateDecode");
    pdf_out_raw_stream(o, object, d.bytes, good ? packed : bytes, good ? room : n);
    free(d.bytes);
    free(packed);
}
void pdf_out_resource(struct pdf_output *o, enum pdf_resource kind, int object) {
    pdf_print(&o->resources[kind], "/O%d %d 0 R\n", object, object);
}

struct pdf_sink *pdf_out_push(struct pdf_output *o, CGRect box) {
    struct pdf_sink *s = calloc(1, sizeof *s);
    if (!s) return NULL;
    s->id = ++o->sinks;
    s->box = box;
    s->outer = o->sink;
    return o->sink = s;
}
struct pdf_text pdf_out_pop(struct pdf_output *o) {
    struct pdf_sink *s = o->sink;
    struct pdf_text t = s->text;
    o->sink = s->outer;
    free(s);
    return t;
}

/* ---- the document ---- */

enum { CATALOG = 1, PAGES, RESOURCES, INFO };

#define KEY(name) \
    static const void *d_##name; \
    DX_EXPORT("_" #name, &d_##name)
KEY(kCGPDFContextMediaBox);
KEY(kCGPDFContextCropBox);
KEY(kCGPDFContextBleedBox);
KEY(kCGPDFContextTrimBox);
KEY(kCGPDFContextArtBox);
KEY(kCGPDFContextTitle);
KEY(kCGPDFContextAuthor);
KEY(kCGPDFContextSubject);
KEY(kCGPDFContextKeywords);
KEY(kCGPDFContextCreator);
KEY(kCGPDFContextOwnerPassword);
KEY(kCGPDFContextUserPassword);
__attribute__((constructor)) static void keys(void) {
#define NAME(n) d_##n = d___CFStringMakeConstantString(#n)
    NAME(kCGPDFContextMediaBox), NAME(kCGPDFContextCropBox), NAME(kCGPDFContextBleedBox), NAME(kCGPDFContextTrimBox), NAME(kCGPDFContextArtBox);
    NAME(kCGPDFContextTitle), NAME(kCGPDFContextAuthor), NAME(kCGPDFContextSubject), NAME(kCGPDFContextKeywords), NAME(kCGPDFContextCreator);
    NAME(kCGPDFContextOwnerPassword), NAME(kCGPDFContextUserPassword);
#undef NAME
}

static const void *value(const void *dictionary, const void *key) {
    const void *(*get)(const void *, const void *) = dx_registry_lookup("_CFDictionaryGetValue");
    return dictionary ? get(dictionary, key) : NULL;
}
/* The boxes a dictionary gives, each a CGRect in a CFData. */
static void read_boxes(const void *dictionary, CGRect boxes[5]) {
    const void *names[5] = {d_kCGPDFContextMediaBox, d_kCGPDFContextCropBox, d_kCGPDFContextBleedBox, d_kCGPDFContextTrimBox, d_kCGPDFContextArtBox};
    for (int i = 0; i < 5; i++) {
        const void *data = value(dictionary, names[i]);
        if (data && d_CFGetTypeID(data) == CF_DATA && d_CFDataGetLength(data) >= (CFIndex)sizeof *boxes)
            memcpy(&boxes[i], d_CFDataGetBytePtr(data), sizeof *boxes);
    }
}
/* A text string, in hexadecimal. */
static void put_string(struct pdf_text *t, const void *string) {
    CFIndex (*length)(const void *) = dx_registry_lookup("_CFStringGetLength");
    uint16_t (*at)(const void *, CFIndex) = dx_registry_lookup("_CFStringGetCharacterAtIndex");
    pdf_print(t, "<FEFF");
    for (CFIndex i = 0, n = length(string); i < n; i++) pdf_print(t, "%04X", at(string, i));
    pdf_print(t, ">");
}
static void read_info(struct pdf_output *o, const void *dictionary) {
    const struct { const void *key; const char *name; } entries[] = {
        {d_kCGPDFContextTitle, "Title"}, {d_kCGPDFContextAuthor, "Author"}, {d_kCGPDFContextSubject, "Subject"},
        {d_kCGPDFContextKeywords, "Keywords"}, {d_kCGPDFContextCreator, "Creator"}};
    void *(*join)(const void *, const void *, const void *) = dx_registry_lookup("_CFStringCreateByCombiningStrings");
    for (size_t i = 0; i < 5; i++) {
        const void *v = value(dictionary, entries[i].key), *made = NULL;
        if (v && d_CFGetTypeID(v) == CF_ARRAY && join) v = made = join(NULL, v, d___CFStringMakeConstantString(", "));
        if (v && d_CFGetTypeID(v) == CF_STRING) {
            pdf_print(&o->info, "/%s ", entries[i].name);
            put_string(&o->info, v);
        }
        cg_release(made);
    }
    time_t now = time(NULL);
    struct tm utc;
    char date[32];
    gmtime_r(&now, &utc);
    strftime(date, sizeof date, "%Y%m%d%H%M%S", &utc);
    pdf_print(&o->info, "/Producer (bitten) /CreationDate (D:%sZ)", date);
}

/* Files here are not encrypted, so none is made where a password was asked for. */
static CGContextRef d_CGPDFContextCreate(struct cg_consumer *to, const CGRect *media, const void *info) {
    if (!to || value(info, d_kCGPDFContextOwnerPassword) || value(info, d_kCGPDFContextUserPassword)) return NULL;
    CGContextRef c = cg_context_new();
    struct pdf_output *o = c ? calloc(1, sizeof *o) : NULL;
    if (!o) { cg_release(c); return NULL; }
    o->to = cg_retain(to);
    while (pdf_out_object(o) < INFO) {}
    if (o->objects < INFO) { free(o); cg_release(c); return NULL; }
    CGRect boxes[5] = {{{0, 0}, {612, 792}}};
    if (media && media->size.width != 0 && media->size.height != 0) boxes[0] = *media;
    read_boxes(info, boxes);
    o->media = boxes[0];
    read_info(o, info);
    c->gs->pdf.clip = o->media;
    c->pdf = o;
    write_out(o, "%PDF-1.7\n%\xe2\xe3\xcf\xd3\n", 15);
    return c;
}
DX_FN(CGPDFContextCreate);
static CGContextRef d_CGPDFContextCreateWithURL(const void *url, const CGRect *media, const void *info) {
    struct cg_consumer *(*open)(const void *) = dx_registry_lookup("_CGDataConsumerCreateWithURL");
    struct cg_consumer *to = url ? open(url) : NULL;
    CGContextRef c = d_CGPDFContextCreate(to, media, info);
    cg_release(to);
    return c;
}
DX_FN(CGPDFContextCreateWithURL);

/* ---- pages ---- */

static void d_CGPDFContextEndPage(CGContextRef c) {
    if (!c || !c->pdf || !c->pdf->sink) return;
    struct pdf_output *o = c->pdf;
    while (c->layers) pdf_out_end_layer(c);
    size_t depth = 0;
    for (struct gstate *g = c->gs; g->next; g = g->next) depth++;
    for (; depth > o->depth; depth--) d_CGContextRestoreGState(c);
    cg_path_clear(c->path);
    struct pdf_text text = pdf_out_pop(o), page = {0};
    int content = pdf_out_object(o), number = pdf_out_object(o);
    pdf_out_stream(o, content, "", text.bytes, text.n);
    static const char *const names[] = {"MediaBox", "CropBox", "BleedBox", "TrimBox", "ArtBox"};
    pdf_print(&page, "<</Type /Page /Parent %d 0 R /Resources %d 0 R /Contents %d 0 R", PAGES, RESOURCES, content);
    for (int i = 0; i < 5; i++)
        if (o->boxes[i].size.width != 0 && o->boxes[i].size.height != 0) pdf_print(&page, " /%s ", names[i]), pdf_box(&page, o->boxes[i]);
    pdf_print(&page, ">>");
    pdf_out_write(o, number, &page);
    pdf_print(&o->kids, "%d 0 R ", number);
    o->page_count++;
    free(page.bytes);
    free(text.bytes);
}
DX_FN(CGPDFContextEndPage);
static void d_CGPDFContextBeginPage(CGContextRef c, const void *info) {
    if (!c || !c->pdf || c->pdf->closed) return;
    struct pdf_output *o = c->pdf;
    d_CGPDFContextEndPage(c);
    memset(o->boxes, 0, sizeof o->boxes);
    o->boxes[0] = o->media;
    read_boxes(info, o->boxes);
    o->depth = 0;
    for (struct gstate *g = c->gs; g->next; g = g->next) o->depth++;
    if (!pdf_out_push(o, o->boxes[0])) return;
    d_CGContextSaveGState(c);
    c->gs->pdf.clip = o->boxes[0];
}
DX_FN(CGPDFContextBeginPage);
/* The same for any context; one without pages takes no notice. */
static void d_CGContextBeginPage(CGContextRef c, const CGRect *media) {
    if (!c || !c->pdf) return;
    CGRect usual = c->pdf->media;
    if (media && media->size.width != 0 && media->size.height != 0) c->pdf->media = *media;
    d_CGPDFContextBeginPage(c, NULL);
    c->pdf->media = usual;
}
DX_FN(CGContextBeginPage);
static void d_CGContextEndPage(CGContextRef c) { d_CGPDFContextEndPage(c); }
DX_FN(CGContextEndPage);

void pdf_out_close(CGContextRef c) {
    struct pdf_output *o = c->pdf;
    if (o->closed) return;
    d_CGPDFContextEndPage(c);
    pdf_out_write_fonts(o);
    static const char *const kinds[PDF_RESOURCES] = {"XObject", "ExtGState", "Shading", "Pattern", "Font"};
    struct pdf_text t = {0};
    pdf_print(&t, "<<");
    for (int i = 0; i < PDF_RESOURCES; i++) {
        pdf_print(&t, "/%s <<", kinds[i]);
        pdf_put(&t, o->resources[i].bytes, o->resources[i].n);
        pdf_print(&t, ">>");
    }
    pdf_print(&t, ">>");
    pdf_out_write(o, RESOURCES, &t);
    t.n = 0;
    pdf_print(&t, "<</Type /Pages /Count %d /Kids [", o->page_count);
    pdf_put(&t, o->kids.bytes, o->kids.n);
    pdf_print(&t, "]>>");
    pdf_out_write(o, PAGES, &t);
    t.n = 0;
    pdf_print(&t, "<</Type /Catalog /Pages %d 0 R", PAGES);
    if (o->groups.n) {
        pdf_print(&t, " /OCProperties <</OCGs [");
        pdf_put(&t, o->groups.bytes, o->groups.n);
        pdf_print(&t, "] /D <</OFF [");
        pdf_put(&t, o->groups_off.bytes, o->groups_off.n);
        pdf_print(&t, "]>>>>");
    }
    pdf_print(&t, ">>");
    pdf_out_write(o, CATALOG, &t);
    t.n = 0;
    pdf_print(&t, "<<");
    pdf_put(&t, o->info.bytes, o->info.n);
    pdf_print(&t, ">>");
    pdf_out_write(o, INFO, &t);
    t.n = 0;
    size_t start = o->at;
    pdf_print(&t, "xref\n0 %d\n0000000000 65535 f \n", o->objects + 1);
    for (int i = 1; i <= o->objects; i++) pdf_print(&t, o->offsets[i] ? "%010zu 00000 n \n" : "%010zu 65535 f \n", o->offsets[i]);
    pdf_print(&t, "trailer\n<</Size %d /Root %d 0 R /Info %d 0 R>>\nstartxref\n%zu\n%%%%EOF\n", o->objects + 1, CATALOG, INFO, start);
    write_text(o, &t);
    o->closed = true;
}
static void d_CGPDFContextClose(CGContextRef c) { if (c && c->pdf) pdf_out_close(c); }
DX_FN(CGPDFContextClose);

void pdf_out_free(struct pdf_output *o) {
    while (o->sink) free(pdf_out_pop(o).bytes);
    pdf_out_free_made(o);
    pdf_out_free_copied(o);
    for (int i = 0; i < PDF_RESOURCES; i++) free(o->resources[i].bytes);
    free(o->kids.bytes), free(o->info.bytes), free(o->groups.bytes), free(o->groups_off.bytes);
    free(o->offsets);
    cg_release(o->to);
    free(o);
}
