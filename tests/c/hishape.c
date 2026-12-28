/* HIShape regions: combining, offsetting, insetting, and walking rectangles. */
#include "darwin.h"

typedef struct { double x, y, w, h; } Rect;
typedef struct { double x, y; } Point;
typedef const void *Shape;
Shape HIShapeCreateWithRect(const Rect *);
Shape HIShapeCreateMutable(void), HIShapeCreateMutableWithRect(const Rect *), HIShapeCreateCopy(Shape);
Shape HIShapeCreateMutableCopy(Shape);
Shape HIShapeCreateUnion(Shape, Shape);
Shape HIShapeCreateIntersection(Shape, Shape);
Shape HIShapeCreateXor(Shape, Shape);
unsigned char HIShapeIsEmpty(Shape), HIShapeIsRectangular(Shape), HIShapeContainsPoint(Shape, const Point *), HIShapeIntersectsRect(Shape, const Rect *);
Rect *HIShapeGetBounds(Shape, Rect *);
int HIShapeUnionWithRect(Shape, const Rect *), HIShapeDifference(Shape, Shape, Shape), HIShapeOffset(Shape, double, double);
int HIShapeInset(Shape, double, double);
int HIShapeEnumerate(Shape, unsigned, int (*)(int, Shape, const Rect *, void *), void *);
void CFRelease(const void *);
unsigned char CFEqual(const void *, const void *);
unsigned long CFHash(const void *);

struct walk { int begins, rects, ends; double area; Rect first; };
static int step(int message, Shape s, const Rect *r, void *context) {
    struct walk *w = context;
    if (message == 1) w->begins++;
    if (message == 3) w->ends++;
    if (message == 2) {
        if (!w->rects++) w->first = *r;
        w->area += r->w * r->h;
    }
    return 0;
}
static struct walk walk(Shape s, unsigned options) {
    struct walk w = {0};
    HIShapeEnumerate(s, options, step, &w);
    return w;
}
static int same(Rect a, Rect b) { return a.x == b.x && a.y == b.y && a.w == b.w && a.h == b.h; }

int main(void) {
    Rect big = {0, 0, 100, 100}, corner = {50, 50, 100, 100}, hole = {25, 25, 50, 50}, r;
    Shape a = HIShapeCreateWithRect(&big), b = HIShapeCreateWithRect(&corner), h = HIShapeCreateWithRect(&hole);
    CHECK(HIShapeIsRectangular(a) && !HIShapeIsEmpty(a));

    Shape both = HIShapeCreateUnion(a, b);
    CHECK(walk(both, 0).area == 17500 && !HIShapeIsRectangular(both));
    CHECK(same(*HIShapeGetBounds(both, &r), (Rect){0, 0, 150, 150}));
    CHECK(HIShapeContainsPoint(both, &(Point){149, 149}) && !HIShapeContainsPoint(both, &(Point){149, 10}));
    Shape shared = HIShapeCreateIntersection(a, b);
    CHECK(HIShapeIsRectangular(shared) && same(*HIShapeGetBounds(shared, &r), (Rect){50, 50, 50, 50}));
    Shape differing = HIShapeCreateXor(a, b);
    CHECK(walk(differing, 0).area == 15000);

    Shape ring = HIShapeCreateMutableCopy(a);
    CHECK(!HIShapeDifference(ring, h, ring));
    struct walk w = walk(ring, 0);
    CHECK(w.begins == 1 && w.ends == 1 && w.rects == 4 && w.area == 7500 && same(w.first, (Rect){0, 0, 100, 25}));
    CHECK(same(walk(ring, 1).first, (Rect){0, 75, 100, 25}));
    CHECK(!HIShapeIntersectsRect(ring, &(Rect){30, 30, 40, 40}) && HIShapeIntersectsRect(ring, &(Rect){10, 10, 20, 20}));
    Rect square = {0, 0, 100, 100}, spot = {5, 5, 0, 0}, wide;
    Shape one = HIShapeCreateMutableWithRect(&square), two = HIShapeCreateCopy(one);
    CHECK(CFEqual(one, two) && CFHash(one) == CFHash(two) && !HIShapeIntersectsRect(one, &spot));
    CHECK(!HIShapeInset(one, 5, -5) && HIShapeGetBounds(one, &wide) && !CFEqual(one, two));
    CHECK(same(wide, (Rect){5, -5, 90, 110}));
    CHECK(!HIShapeInset(ring, 5, 5) && walk(ring, 0).area == 90 * 90 - 60 * 60);
    CHECK(!HIShapeInset(ring, -5, -5) && walk(ring, 0).area == 7500);
    CHECK(!HIShapeOffset(ring, 10, -10) && same(*HIShapeGetBounds(ring, &r), (Rect){10, -10, 100, 100}));

    /* Rectangles that meet become one. */
    Shape grown = HIShapeCreateMutable();
    CHECK(HIShapeIsEmpty(grown));
    CHECK(!HIShapeUnionWithRect(grown, &(Rect){0, 0, 10, 10}) && !HIShapeUnionWithRect(grown, &(Rect){10, 0, 10, 10}));
    CHECK(!HIShapeUnionWithRect(grown, &(Rect){0, 10, 20, 10}) && HIShapeIsRectangular(grown));
    CFRelease(grown);
    CFRelease(ring);
    puts("hishape: ok");
    return 0;
}
