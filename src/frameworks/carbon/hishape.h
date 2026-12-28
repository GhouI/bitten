/* Shapes (hishape.c), which QuickDraw's regions are too (regions.c). */
#ifndef BITTEN_HISHAPE_H
#define BITTEN_HISHAPE_H
#include "../corefoundation/cf.h"

typedef struct { double x, y; } HIPoint;
typedef struct { double x, y, width, height; } HIRect;
typedef int32_t OSStatus;
enum { noErr = 0, paramErr = -50, memFullErr = -108 };

struct shape;
/* Calls back with 1 to begin, 2 for each rectangle, 3 at the end. */
typedef OSStatus (*shape_callback)(int message, const struct shape *s, const HIRect *r, void *context);

struct shape *d_HIShapeCreateEmpty(void);
Boolean d_HIShapeIsEmpty(const struct shape *s);
Boolean d_HIShapeIsRectangular(const struct shape *s);
Boolean d_HIShapeContainsPoint(const struct shape *s, const HIPoint *p);
Boolean d_HIShapeIntersectsRect(const struct shape *s, const HIRect *r);
HIRect *d_HIShapeGetBounds(const struct shape *s, HIRect *out);
OSStatus d_HIShapeEnumerate(const struct shape *s, uint32_t options, shape_callback call, void *context);
OSStatus d_HIShapeSetEmpty(struct shape *s);
OSStatus d_HIShapeSetWithShape(struct shape *s, const struct shape *from);
OSStatus d_HIShapeUnion(const struct shape *a, const struct shape *b, struct shape *out);
OSStatus d_HIShapeIntersect(const struct shape *a, const struct shape *b, struct shape *out);
OSStatus d_HIShapeDifference(const struct shape *a, const struct shape *b, struct shape *out);
OSStatus d_HIShapeXor(const struct shape *a, const struct shape *b, struct shape *out);
OSStatus d_HIShapeUnionWithRect(struct shape *s, const HIRect *r);
OSStatus d_HIShapeOffset(struct shape *s, double dx, double dy);
OSStatus d_HIShapeInset(struct shape *s, double dx, double dy);
struct shape *d_HIShapeCreateCopy(const struct shape *from);

#endif
