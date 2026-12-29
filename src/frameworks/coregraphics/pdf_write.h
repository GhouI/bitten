/* Writing PDF: a CGContext whose drawing becomes a file. pdf_write.c has the
 * file and its pages, pdf_paint.c what is drawn, pdf_embed.c the fonts and
 * pdf_copy.c the pages of other files.
 *
 * Paths, clips and everything else are written in the page's own space, to
 * which the context has already taken them, so the file's transform stays the
 * identity but around strokes, images and glyphs. One dictionary of resources
 * serves every page, and object N is called ON in it. */
#ifndef BITTEN_PDF_WRITE_H
#define BITTEN_PDF_WRITE_H
#include "context.h"
#include "pdf.h"

struct pdf_text { char *bytes; size_t n, capacity; };
void pdf_put(struct pdf_text *t, const void *bytes, size_t n);
void pdf_print(struct pdf_text *t, const char *format, ...) __attribute__((format(printf, 2, 3)));  /* no fractions: a locale has its own */
void pdf_reals(struct pdf_text *t, int n, const CGFloat *v);          /* a space after each */
void pdf_matrix(struct pdf_text *t, CGAffineTransform m);
void pdf_box(struct pdf_text *t, CGRect r);                           /* as an array: two corners */

/* Where operators go: a page, or a form or pattern within it. */
struct pdf_sink {
    struct pdf_text text;
    int id;
    CGRect box;
    struct pdf_sink *outer;
};
enum pdf_resource { PDF_XOBJECT, PDF_STATE, PDF_SHADING, PDF_PATTERN, PDF_FONT, PDF_RESOURCES };
struct pdf_output {
    struct cg_consumer *to;
    size_t at, *offsets;
    int objects, capacity;
    bool closed;
    struct pdf_text resources[PDF_RESOURCES], kids, info, groups, groups_off;
    int page_count;
    CGRect media, boxes[5];                /* of all pages; of this one, those that are not empty */
    struct pdf_sink *sink;                 /* NULL between pages */
    int sinks;
    size_t depth;                          /* states saved when the page began */
    struct pdf_made *made;                 /* what is written once and used again (pdf_paint.c) */
    struct pdf_used_font *fonts;
    struct pdf_copied *copied;
};

int pdf_out_object(struct pdf_output *o);                             /* a number to write later */
void pdf_out_write(struct pdf_output *o, int object, const struct pdf_text *body);
/* Packed, with dictionary holding the entries but for Length and Filter. */
void pdf_out_stream(struct pdf_output *o, int object, const char *dictionary, const void *bytes, size_t n);
void pdf_out_raw_stream(struct pdf_output *o, int object, const char *dictionary, const void *bytes, size_t n);
void pdf_out_resource(struct pdf_output *o, enum pdf_resource kind, int object);
struct pdf_sink *pdf_out_push(struct pdf_output *o, CGRect box);
struct pdf_text pdf_out_pop(struct pdf_output *o);

void pdf_out_free_made(struct pdf_output *o);
void pdf_out_write_fonts(struct pdf_output *o);
void pdf_out_free_copied(struct pdf_output *o);
int pdf_out_page_form(struct pdf_output *o, const struct pdf_page *page);
/* The space of what is drawn, and its clip's bounds. */
void pdf_out_state(CGContextRef c, CGFloat fill_alpha, CGFloat stroke_alpha);

bool cg_consumer_put(struct cg_consumer *c, const uint8_t *bytes, size_t n);

#endif
