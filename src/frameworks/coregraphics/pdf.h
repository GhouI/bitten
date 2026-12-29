/* PDF inside CoreGraphics: the objects of a file (pdf_object.c), the file
 * itself (pdf_file.c), its filters and encryption (pdf_filter.c, pdf_fax.c,
 * pdf_crypt.c), and what draws a page (pdf_draw.c and the files beside it).
 *
 * Objects live in an arena: a document's until the document goes, those of a
 * content stream until its scanner does. Nothing is freed one by one. */
#ifndef BITTEN_PDF_H
#define BITTEN_PDF_H
#include <pthread.h>

#include "cg.h"

/* ---- objects ---- */

enum pdf_type { /* CGPDFObjectType, then what only the reader sees */
    PDF_NULL = 1, PDF_BOOLEAN, PDF_INTEGER, PDF_REAL, PDF_NAME, PDF_STRING, PDF_ARRAY, PDF_DICTIONARY, PDF_STREAM,
    PDF_REFERENCE, PDF_OPERATOR, PDF_END,
};

struct pdf_string { uint8_t *bytes; size_t length; };
struct pdf_document;
struct pdf_object {
    enum pdf_type type;
    union {
        bool boolean;
        long integer;
        double real;
        const char *name;                 /* names and operators */
        struct pdf_string *string;
        struct pdf_array *array;
        struct pdf_dictionary *dictionary;
        struct pdf_stream *stream;
        struct { int number, generation; } reference;
    };
};
struct pdf_array {
    struct pdf_document *doc;
    struct pdf_object *items;
    size_t count, capacity;
};
struct pdf_dictionary {
    struct pdf_document *doc;
    struct pdf_entry { const char *key; struct pdf_object value; } *entries;
    size_t count, capacity;
};
struct pdf_stream {
    struct pdf_document *doc;
    struct pdf_dictionary *dictionary;
    const uint8_t *raw;                   /* as in the file, still encrypted */
    size_t length;
    int number, generation;               /* 0 for one within a content stream */
};

struct pdf_arena { struct pdf_block *blocks; };
void *pdf_alloc(struct pdf_arena *a, size_t size);     /* zeroed */
void pdf_arena_free(struct pdf_arena *a);

struct pdf_lexer {
    const uint8_t *at, *end;
    struct pdf_arena *arena;
    struct pdf_document *doc;
    bool references;                      /* `1 0 R` is a reference: in files, not in content */
    int depth;
};
bool pdf_is_space(int c);
bool pdf_is_delimiter(int c);
void pdf_skip_space(struct pdf_lexer *l);
/* The next object, or PDF_OPERATOR for a bare word, or PDF_END. */
struct pdf_object pdf_next(struct pdf_lexer *l);
void pdf_append(struct pdf_arena *arena, struct pdf_array *a, struct pdf_object o);
void pdf_set(struct pdf_arena *arena, struct pdf_dictionary *d, const char *key, struct pdf_object o);

/* An entry with any reference followed; type PDF_NULL when there is none. */
struct pdf_object pdf_resolve(struct pdf_document *doc, struct pdf_object o);
struct pdf_object pdf_get(const struct pdf_dictionary *d, const char *key);
struct pdf_object pdf_at(const struct pdf_array *a, size_t i);
struct pdf_dictionary *pdf_get_dictionary(const struct pdf_dictionary *d, const char *key);   /* a stream's too */
struct pdf_array *pdf_get_array(const struct pdf_dictionary *d, const char *key);
const char *pdf_get_name(const struct pdf_dictionary *d, const char *key);                    /* or NULL */
double pdf_get_number(const struct pdf_dictionary *d, const char *key, double otherwise);
bool pdf_number(struct pdf_object o, double *out);
/* Up to n numbers of an array; how many there were. */
size_t pdf_numbers(const struct pdf_array *a, double *out, size_t n);
bool pdf_get_rect(const struct pdf_dictionary *d, const char *key, CGRect *out);
CGAffineTransform pdf_get_matrix(const struct pdf_dictionary *d, const char *key);

/* ---- files ---- */

struct pdf_xref { uint8_t kind; bool loading, loaded; int generation; size_t at; struct pdf_object object; };
/* A CGPDFDocument keeps the pages it gave out, and a page has to outlive it
 * when retained: both hold on to the file behind them, not to each other. */
struct pdf_handle {
    struct cf_object base;
    struct pdf_document *doc;
    struct pdf_page **pages;
};
struct pdf_page {
    struct cf_object base;
    struct pdf_document *doc;
    struct pdf_dictionary *dictionary;
    size_t number;                        /* from 1 */
};
struct pdf_document {
    _Atomic int refs;
    _Atomic(struct pdf_handle *) handle;  /* while there is one */
    struct cg_provider *provider;
    const uint8_t *data;
    size_t size;
    struct pdf_arena arena;
    struct pdf_xref *xref;
    size_t xref_count;
    struct pdf_dictionary *trailer, *catalog;
    struct pdf_dictionary **pages;
    size_t page_count;
    int major, minor;
    struct pdf_crypt *crypt;              /* NULL when not encrypted */
    pthread_mutex_t lock;                 /* recursive; guards the arena and the xref */
    struct pdf_font *fonts;               /* made so far (pdf_font.c) */
};
struct pdf_document *pdf_document_open(struct cg_provider *provider);
void pdf_document_release(struct pdf_document *doc);
void pdf_load_pages(struct pdf_document *doc);
void pdf_unlocked(struct pdf_document *doc);           /* reads again what the password opens */
/* An attribute of a page, or inherited from the nodes above it. */
struct pdf_object pdf_inherited(const struct pdf_dictionary *page, const char *key);
/* A page's box (kCGPDFMediaBox...), as the format's defaults have it. */
CGRect pdf_page_box(const struct pdf_page *page, int box);
int pdf_page_rotation(const struct pdf_page *page);
CGAffineTransform pdf_page_transform(const struct pdf_page *page, int box, CGRect rect, int rotate, bool keep_aspect);

/* ---- filters ---- */

enum pdf_format { PDF_RAW = 0, PDF_JPEG = 1, PDF_JPEG2000 = 2 };   /* CGPDFDataFormat */
/* The stream's bytes, malloc'd, with filters undone up to an image format
 * (told by *format), which stays as it is. NULL if a filter is unknown. */
uint8_t *pdf_stream_bytes(const struct pdf_stream *s, size_t *length, enum pdf_format *format);
bool pdf_stream_names_crypt(const struct pdf_stream *s);
uint8_t *pdf_fax_decode(const uint8_t *in, size_t n, const struct pdf_dictionary *parms, size_t height, size_t *length);

/* ---- encryption ---- */

struct pdf_crypt *pdf_crypt_open(struct pdf_document *doc, const struct pdf_dictionary *encrypt);
bool pdf_crypt_unlock(struct pdf_crypt *c, const char *password);
bool pdf_crypt_unlocked(const struct pdf_crypt *c);
int32_t pdf_crypt_permissions(const struct pdf_crypt *c);
void pdf_crypt_free(struct pdf_crypt *c);
/* by is StmF or StrF for the usual way of streams or strings, or a crypt
 * filter's name. Decrypts in place (AES moves the text to the front); the new length. */
size_t pdf_decrypt(const struct pdf_crypt *c, int number, int generation, const char *by, uint8_t *bytes, size_t n);

/* ---- functions and colour spaces ---- */

struct pdf_function;
struct pdf_function *pdf_function_open(struct pdf_object o);       /* one, or an array of one-output ones */
void pdf_function_free(struct pdf_function *f);
int pdf_function_outputs(const struct pdf_function *f);
void pdf_function_eval(const struct pdf_function *f, const double *in, double *out);
enum { PDF_COMPONENTS = 32 };                                      /* the most a function or space has */

struct pdf_space;
struct pdf_space *pdf_space_open(struct pdf_object o, const struct pdf_dictionary *resources);
struct pdf_space *pdf_space_device(int components);
void pdf_space_free(struct pdf_space *s);
int pdf_space_components(const struct pdf_space *s);
bool pdf_space_is_pattern(const struct pdf_space *s);
struct pdf_space *pdf_space_under(const struct pdf_space *s);      /* a pattern space's; borrowed */
bool pdf_space_is_indexed(const struct pdf_space *s);
void pdf_space_initial(const struct pdf_space *s, double *out);
void pdf_space_range(const struct pdf_space *s, int component, int bits, double out[2]);  /* an image's usual Decode */
void pdf_space_rgb(const struct pdf_space *s, const double *in, double rgb[3]);

/* ---- images ---- */

/* An image XObject, or an inline one (whose names were written out). */
struct cg_image *pdf_image_open(const struct pdf_stream *s, const struct pdf_dictionary *resources);

/* ---- fonts ---- */

struct pdf_font;
struct pdf_glyph { uint32_t code; int bytes; double width; };      /* the width in thousandths of an em */
struct pdf_font *pdf_font_open(struct pdf_dictionary *d);          /* kept by the document */
void pdf_fonts_free(struct pdf_document *doc);
/* The code at p of n bytes; how the text moves on. */
struct pdf_glyph pdf_font_next(const struct pdf_font *f, const uint8_t *p, size_t n);
/* The outline on an em of one unit, appended to path. */
void pdf_font_outline(const struct pdf_font *f, uint32_t code, const CGAffineTransform *t, struct cg_path *path);
/* A Type 3 font's glyph is a content stream. */
const struct pdf_stream *pdf_font_procedure(const struct pdf_font *f, uint32_t code, CGAffineTransform *matrix,
                                            struct pdf_dictionary **resources);
bool pdf_font_vertical(const struct pdf_font *f);

#endif
