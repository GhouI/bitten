/* Drawing PDF content: the interpreter (pdf_draw.c) and its shadings. */
#ifndef BITTEN_PDF_DRAW_H
#define BITTEN_PDF_DRAW_H
#include "context.h"
#include "pdf.h"

/* A shading as a paint, with to_device taking its space to the device's.
 * visible is the part of the device that can show. */
struct pdf_shade;
struct pdf_shade *pdf_shade_open(struct pdf_object o, const struct pdf_dictionary *resources, CGAffineTransform to_device, CGRect visible,
                                 bool pattern);
struct cg_paint pdf_shade_paint(const struct pdf_shade *s, double alpha);
void pdf_shade_free(struct pdf_shade *s);

void pdf_draw_page(CGContextRef c, const struct pdf_page *page);
/* The bytes of a page's content streams, one after another; malloc'd. */
uint8_t *pdf_page_content(const struct pdf_dictionary *page, size_t *length);
bool pdf_is_off(const struct pdf_dictionary *d);        /* optional content, as the file opens */

#endif
