/* CGPDFDocument, CGPDFPage and the objects of a PDF file. */
#include <stdlib.h>
#include <string.h>

#include "pdf_draw.h"

/* ---- documents ---- */

static void page_destroy(void *o) { pdf_document_release(((struct pdf_page *)o)->doc); }
static const struct cf_ops page_ops = {page_destroy, NULL, NULL, NULL};

static void document_destroy(void *o) {
    struct pdf_handle *h = o;
    if (h->doc) atomic_store(&h->doc->handle, NULL);
    for (size_t i = 0; h->pages && i < h->doc->page_count; i++) cg_release(h->pages[i]);
    free(h->pages);
    pdf_document_release(h->doc);
}
static const struct cf_ops document_ops = {document_destroy, NULL, NULL, NULL};
CF_TYPE_ID(CGPDFDocument, CF_CG_PDF_DOCUMENT);
CF_TYPE_ID(CGPDFPage, CF_CG_PDF_PAGE);

static struct pdf_handle *d_CGPDFDocumentCreateWithProvider(struct cg_provider *provider) {
    struct pdf_document *doc = pdf_document_open(provider);
    struct pdf_handle *h = doc ? cf_alloc(NULL, sizeof *h, CF_CG_PDF_DOCUMENT, &document_ops) : NULL;
    if (!h) { pdf_document_release(doc); return NULL; }
    h->doc = doc;
    atomic_store(&doc->handle, h);
    return h;
}
DX_FN(CGPDFDocumentCreateWithProvider);
static struct pdf_handle *d_CGPDFDocumentCreateWithURL(const void *url) {
    struct cg_provider *(*open)(const void *) = dx_registry_lookup("_CGDataProviderCreateWithURL");
    struct cg_provider *provider = open(url);
    struct pdf_handle *h = d_CGPDFDocumentCreateWithProvider(provider);
    cg_release(provider);
    return h;
}
DX_FN(CGPDFDocumentCreateWithURL);
static struct pdf_handle *d_CGPDFDocumentRetain(struct pdf_handle *h) { return cg_retain(h); }
DX_FN(CGPDFDocumentRetain);
static void d_CGPDFDocumentRelease(struct pdf_handle *h) { cg_release(h); }
DX_FN(CGPDFDocumentRelease);

static void d_CGPDFDocumentGetVersion(const struct pdf_handle *h, int *major, int *minor) {
    if (major) *major = h ? h->doc->major : 0;
    if (minor) *minor = h ? h->doc->minor : 0;
}
DX_FN(CGPDFDocumentGetVersion);
static bool unlocked(const struct pdf_handle *h) { return h && (!h->doc->crypt || pdf_crypt_unlocked(h->doc->crypt)); }
static bool d_CGPDFDocumentIsUnlocked(const struct pdf_handle *h) { return unlocked(h); }
DX_FN(CGPDFDocumentIsUnlocked);
static bool d_CGPDFDocumentIsEncrypted(const struct pdf_handle *h) { return h && h->doc->crypt; }
DX_FN(CGPDFDocumentIsEncrypted);
static bool d_CGPDFDocumentUnlockWithPassword(struct pdf_handle *h, const char *password) {
    if (!h || !password) return false;
    pthread_mutex_lock(&h->doc->lock);
    bool was = unlocked(h), now = was || pdf_crypt_unlock(h->doc->crypt, password);
    if (now && !was) pdf_unlocked(h->doc);
    pthread_mutex_unlock(&h->doc->lock);
    return now;
}
DX_FN(CGPDFDocumentUnlockWithPassword);
static bool allows(const struct pdf_handle *h, int bit) {
    return unlocked(h) && (!h->doc->crypt || pdf_crypt_permissions(h->doc->crypt) >> (bit - 1) & 1);
}
static bool d_CGPDFDocumentAllowsPrinting(const struct pdf_handle *h) { return allows(h, 3); }
DX_FN(CGPDFDocumentAllowsPrinting);
static bool d_CGPDFDocumentAllowsCopying(const struct pdf_handle *h) { return allows(h, 5); }
DX_FN(CGPDFDocumentAllowsCopying);
static struct pdf_dictionary *d_CGPDFDocumentGetCatalog(const struct pdf_handle *h) { return h ? h->doc->catalog : NULL; }
DX_FN(CGPDFDocumentGetCatalog);
static struct pdf_dictionary *d_CGPDFDocumentGetInfo(const struct pdf_handle *h) { return h ? pdf_get_dictionary(h->doc->trailer, "Info") : NULL; }
DX_FN(CGPDFDocumentGetInfo);
static struct pdf_array *d_CGPDFDocumentGetID(const struct pdf_handle *h) { return h ? pdf_get_array(h->doc->trailer, "ID") : NULL; }
DX_FN(CGPDFDocumentGetID);

static size_t d_CGPDFDocumentGetNumberOfPages(const struct pdf_handle *h) { return h ? h->doc->page_count : 0; }
DX_FN(CGPDFDocumentGetNumberOfPages);
/* The document's own reference; pages count from 1. */
static struct pdf_page *d_CGPDFDocumentGetPage(struct pdf_handle *h, size_t number) {
    if (!h || !number || number > h->doc->page_count) return NULL;
    pthread_mutex_lock(&h->doc->lock);
    if (!h->pages) h->pages = calloc(h->doc->page_count, sizeof *h->pages);
    struct pdf_page *p = h->pages ? h->pages[number - 1] : NULL;
    if (h->pages && !p && (p = cf_alloc(NULL, sizeof *p, CF_CG_PDF_PAGE, &page_ops)) != NULL) {
        p->doc = h->doc;
        atomic_fetch_add(&h->doc->refs, 1);
        p->dictionary = h->doc->pages[number - 1];
        p->number = number;
        h->pages[number - 1] = p;
    }
    pthread_mutex_unlock(&h->doc->lock);
    return p;
}
DX_FN(CGPDFDocumentGetPage);

/* ---- pages ---- */

static struct pdf_page *d_CGPDFPageRetain(struct pdf_page *p) { return cg_retain(p); }
DX_FN(CGPDFPageRetain);
static void d_CGPDFPageRelease(struct pdf_page *p) { cg_release(p); }
DX_FN(CGPDFPageRelease);
static struct pdf_handle *d_CGPDFPageGetDocument(const struct pdf_page *p) { return p ? atomic_load(&p->doc->handle) : NULL; }
DX_FN(CGPDFPageGetDocument);
static size_t d_CGPDFPageGetPageNumber(const struct pdf_page *p) { return p ? p->number : 0; }
DX_FN(CGPDFPageGetPageNumber);
static struct pdf_dictionary *d_CGPDFPageGetDictionary(const struct pdf_page *p) { return p ? p->dictionary : NULL; }
DX_FN(CGPDFPageGetDictionary);
static CGRect d_CGPDFPageGetBoxRect(const struct pdf_page *p, int box) { return p ? pdf_page_box(p, box) : (CGRect){{0, 0}, {0, 0}}; }
DX_FN(CGPDFPageGetBoxRect);
static int d_CGPDFPageGetRotationAngle(const struct pdf_page *p) { return p ? pdf_page_rotation(p) : 0; }
DX_FN(CGPDFPageGetRotationAngle);
static CGAffineTransform d_CGPDFPageGetDrawingTransform(const struct pdf_page *p, int box, CGRect rect, int rotate, bool keep_aspect) {
    return p ? pdf_page_transform(p, box, rect, rotate, keep_aspect) : CG_IDENTITY;
}
DX_FN(CGPDFPageGetDrawingTransform);
static void d_CGContextDrawPDFPage(CGContextRef c, const struct pdf_page *p) {
    if (!c || !p) return;
    pthread_mutex_lock(&p->doc->lock);
    if (c->pdf) pdf_out_page(c, p);
    else pdf_draw_page(c, p);
    pthread_mutex_unlock(&p->doc->lock);
}
DX_FN(CGContextDrawPDFPage);

/* ---- objects ---- */

static bool give(struct pdf_object o, int type, void *out) {
    if ((int)o.type != type) return false;
    if (!out) return true;
    if (type == PDF_BOOLEAN) *(uint8_t *)out = o.boolean;
    else if (type == PDF_INTEGER) *(long *)out = o.integer;
    else if (type == PDF_REAL) *(CGFloat *)out = o.real;
    else if (type != PDF_NULL) *(const void **)out = o.name;     /* the pointers share their place */
    return true;
}
static bool give_number(struct pdf_object o, CGFloat *out) {
    double v;
    if (!pdf_number(o, &v)) return false;
    if (out) *out = v;
    return true;
}
/* One that stays where it is: a CGPDFObjectRef. */
static const struct pdf_object *lasting(struct pdf_document *doc, struct pdf_object o) {
    if (!doc) return NULL;
    pthread_mutex_lock(&doc->lock);
    struct pdf_object *copy = pdf_alloc(&doc->arena, sizeof *copy);
    pthread_mutex_unlock(&doc->lock);
    if (copy) *copy = o;
    return copy;
}
static struct pdf_object entry(const struct pdf_dictionary *d, const char *key) {
    struct pdf_object none = {PDF_NULL, {0}};
    if (!d || !key) return none;
    if (d->doc) pthread_mutex_lock(&d->doc->lock);
    struct pdf_object o = pdf_get(d, key);
    if (d->doc) pthread_mutex_unlock(&d->doc->lock);
    return o;
}
static struct pdf_object element(const struct pdf_array *a, size_t i) {
    struct pdf_object none = {PDF_NULL, {0}};
    if (!a || i >= a->count) return none;
    if (a->doc) pthread_mutex_lock(&a->doc->lock);
    struct pdf_object o = pdf_at(a, i);
    if (a->doc) pthread_mutex_unlock(&a->doc->lock);
    return o;
}

static int d_CGPDFObjectGetType(const struct pdf_object *o) { return o ? (int)o->type : 0; }
DX_FN(CGPDFObjectGetType);
static bool d_CGPDFObjectGetValue(const struct pdf_object *o, int type, void *out) {
    if (!o) return false;
    return type == PDF_REAL ? give_number(*o, out) : give(*o, type, out);
}
DX_FN(CGPDFObjectGetValue);

static size_t d_CGPDFDictionaryGetCount(const struct pdf_dictionary *d) { return d ? d->count : 0; }
DX_FN(CGPDFDictionaryGetCount);
static size_t d_CGPDFArrayGetCount(const struct pdf_array *a) { return a ? a->count : 0; }
DX_FN(CGPDFArrayGetCount);
static bool d_CGPDFDictionaryGetObject(const struct pdf_dictionary *d, const char *key, const struct pdf_object **out) {
    struct pdf_object o = entry(d, key);
    const struct pdf_object *held = o.type == PDF_NULL ? NULL : lasting(d->doc, o);
    if (held && out) *out = held;
    return held != NULL;
}
DX_FN(CGPDFDictionaryGetObject);
static bool d_CGPDFArrayGetObject(const struct pdf_array *a, size_t i, const struct pdf_object **out) {
    const struct pdf_object *held = a && i < a->count ? lasting(a->doc, element(a, i)) : NULL;
    if (held && out) *out = held;
    return held != NULL;
}
DX_FN(CGPDFArrayGetObject);
static bool d_CGPDFArrayGetNull(const struct pdf_array *a, size_t i) { return a && i < a->count && element(a, i).type == PDF_NULL; }
DX_FN(CGPDFArrayGetNull);
static bool d_CGPDFDictionaryGetNumber(const struct pdf_dictionary *d, const char *key, CGFloat *out) { return give_number(entry(d, key), out); }
DX_FN(CGPDFDictionaryGetNumber);
static bool d_CGPDFArrayGetNumber(const struct pdf_array *a, size_t i, CGFloat *out) { return give_number(element(a, i), out); }
DX_FN(CGPDFArrayGetNumber);
#define GETTERS(name, type) \
    static bool d_CGPDFDictionaryGet##name(const struct pdf_dictionary *d, const char *key, void *out) { return give(entry(d, key), type, out); } \
    DX_FN(CGPDFDictionaryGet##name); \
    static bool d_CGPDFArrayGet##name(const struct pdf_array *a, size_t i, void *out) { return give(element(a, i), type, out); } \
    DX_FN(CGPDFArrayGet##name)
GETTERS(Boolean, PDF_BOOLEAN);
GETTERS(Integer, PDF_INTEGER);
GETTERS(Name, PDF_NAME);
GETTERS(String, PDF_STRING);
GETTERS(Array, PDF_ARRAY);
GETTERS(Dictionary, PDF_DICTIONARY);
GETTERS(Stream, PDF_STREAM);

static void d_CGPDFDictionaryApplyFunction(const struct pdf_dictionary *d, void (*f)(const char *, const struct pdf_object *, void *), void *info) {
    for (size_t i = 0; d && f && i < d->count; i++) {
        const struct pdf_object *o;
        if (d_CGPDFDictionaryGetObject(d, d->entries[i].key, &o)) f(d->entries[i].key, o, info);
    }
}
DX_FN(CGPDFDictionaryApplyFunction);

static size_t d_CGPDFStringGetLength(const struct pdf_string *s) { return s ? s->length : 0; }
DX_FN(CGPDFStringGetLength);
static const uint8_t *d_CGPDFStringGetBytePtr(const struct pdf_string *s) { return s ? s->bytes : NULL; }
DX_FN(CGPDFStringGetBytePtr);
/* A text string: UTF-16 or UTF-8 when it starts by saying so, else the
 * format's own PDFDocEncoding. */
static const void *d_CGPDFStringCopyTextString(const struct pdf_string *s) {
    if (!s) return NULL;
    const void *(*make)(const void *, const uint8_t *, CFIndex, uint32_t, Boolean) = dx_registry_lookup("_CFStringCreateWithBytes");
    const uint8_t *p = s->bytes;
    size_t n = s->length;
    if (n >= 2 && p[0] == 0xfe && p[1] == 0xff) return make(NULL, p + 2, (CFIndex)((n - 2) & ~(size_t)1), 0x10000100 /* UTF-16BE */, 0);
    if (n >= 3 && p[0] == 0xef && p[1] == 0xbb && p[2] == 0xbf) return make(NULL, p + 3, (CFIndex)(n - 3), 0x08000100 /* UTF-8 */, 0);
    static const uint16_t low[8] = {0x2d8, 0x2c7, 0x2c6, 0x2d9, 0x2dd, 0x2db, 0x2da, 0x2dc},                       /* from 0x18 */
        high[33] = {0x2022, 0x2020, 0x2021, 0x2026, 0x2014, 0x2013, 0x192, 0x2044, 0x2039, 0x203a, 0x2212, 0x2030, 0x201e, 0x201c, 0x201d,
                    0x2018, 0x2019, 0x201a, 0x2122, 0xfb01, 0xfb02, 0x141, 0x152, 0x160, 0x178, 0x17d, 0x131, 0x142, 0x153, 0x161, 0x17e,
                    0xfffd, 0x20ac};                                                                                  /* from 0x80 */
    uint16_t *text = malloc((n + 1) * sizeof *text);
    if (!text) return NULL;
    for (size_t i = 0; i < n; i++) text[i] = p[i] >= 0x18 && p[i] < 0x20 ? low[p[i] - 0x18] : p[i] >= 0x80 && p[i] <= 0xa0 ? high[p[i] - 0x80] : p[i];
    const void *made = make(NULL, (const uint8_t *)text, (CFIndex)(n * 2), 0x14000100 /* UTF-16LE */, 0);
    free(text);
    return made;
}
DX_FN(CGPDFStringCopyTextString);

static struct pdf_dictionary *d_CGPDFStreamGetDictionary(const struct pdf_stream *s) { return s ? s->dictionary : NULL; }
DX_FN(CGPDFStreamGetDictionary);
static struct cf_data *d_CGPDFStreamCopyData(const struct pdf_stream *s, int *format) {
    size_t n;
    enum pdf_format kind;
    uint8_t *bytes = s ? pdf_stream_bytes(s, &n, &kind) : NULL;
    if (!bytes) return NULL;
    if (format) *format = kind;
    struct cf_data *data = d_CFDataCreate(NULL, bytes, (CFIndex)n);
    free(bytes);
    return data;
}
DX_FN(CGPDFStreamCopyData);
