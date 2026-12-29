/* QuickDraw rectangles, and regions: combining, asking, outlines, and walking rectangles. */
#include "darwin.h"

typedef struct { short top, left, bottom, right; } Rect;
typedef struct { short v, h; } Point;
typedef struct opaque *RgnHandle;
RgnHandle NewRgn(void);
void DisposeRgn(RgnHandle), RectRgn(RgnHandle, const Rect *), SetRectRgn(RgnHandle, short, short, short, short);
void CopyRgn(RgnHandle, RgnHandle), OffsetRgn(RgnHandle, short, short), OpenRgn(void), CloseRgn(RgnHandle);
void MoveTo(short, short), LineTo(short, short);
void UnionRgn(RgnHandle, RgnHandle, RgnHandle), SectRgn(RgnHandle, RgnHandle, RgnHandle), DiffRgn(RgnHandle, RgnHandle, RgnHandle);
unsigned char EmptyRgn(RgnHandle), EqualRgn(RgnHandle, RgnHandle), PtInRgn(Point, RgnHandle), RectInRgn(const Rect *, RgnHandle);
Rect *GetRegionBounds(RgnHandle, Rect *);
void SetRect(Rect *, short, short, short, short), OffsetRect(Rect *, short, short), InsetRect(Rect *, short, short);
void UnionRect(const Rect *, const Rect *, Rect *);
unsigned char SectRect(const Rect *, const Rect *, Rect *), EmptyRect(const Rect *), EqualRect(const Rect *, const Rect *);
unsigned char PtInRect(Point, const Rect *);
int QDRegionToRects(RgnHandle, int, int (*)(unsigned short, RgnHandle, const Rect *, void *), void *);

struct walk { int begins, rects, ends, area; Rect first; };
static int step(unsigned short message, RgnHandle r, const Rect *rect, void *context) {
    struct walk *w = context;
    if (message == 1) w->begins++;
    if (message == 3) w->ends++;
    if (message == 2) {
        if (!w->rects++) w->first = *rect;
        w->area += (rect->right - rect->left) * (rect->bottom - rect->top);
    }
    return 0;
}
static struct walk walk(RgnHandle r, int direction) {
    struct walk w = {0};
    CHECK(QDRegionToRects(r, direction, step, &w) == 0 && w.begins == 1 && w.ends == 1);
    return w;
}

static int is(const Rect *r, int left, int top, int right, int bottom) {
    return r->left == left && r->top == top && r->right == right && r->bottom == bottom;
}
static void rectangles(void) {
    Rect a, b, c;
    SetRect(&a, 1, 2, 30, 40);
    CHECK(is(&a, 1, 2, 30, 40) && !EmptyRect(&a));
    SetRect(&b, 20, 10, 50, 20);
    CHECK(SectRect(&a, &b, &c) && is(&c, 20, 10, 30, 20));
    UnionRect(&a, &b, &c);
    CHECK(is(&c, 1, 2, 50, 40));
    CHECK(PtInRect((Point){.v = 2, .h = 1}, &a) && !PtInRect((Point){.v = 40, .h = 1}, &a));
    OffsetRect(&b, 20, -5);
    CHECK(is(&b, 40, 5, 70, 15) && !SectRect(&a, &b, &c) && is(&c, 0, 0, 0, 0) && EmptyRect(&c));
    UnionRect(&c, &a, &c);
    CHECK(EqualRect(&c, &a) && !EqualRect(&c, &b));
    InsetRect(&c, 4, 3);
    CHECK(is(&c, 5, 5, 26, 37));
    InsetRect(&c, 40, 0);
    CHECK(is(&c, 0, 0, 0, 0));
}

int main(void) {
    rectangles();
    RgnHandle a = NewRgn(), b = NewRgn(), c = NewRgn();
    Rect r;
    CHECK(a && b && c && EmptyRgn(a));
    SetRectRgn(a, 0, 0, 10, 20);
    RectRgn(b, &(Rect){5, 5, 15, 30});
    GetRegionBounds(b, &r);
    CHECK(r.top == 5 && r.left == 5 && r.bottom == 15 && r.right == 30);
    UnionRgn(a, b, c);
    GetRegionBounds(c, &r);
    CHECK(r.top == 0 && r.left == 0 && r.bottom == 20 && r.right == 30);
    CHECK(walk(c, 1 | 4).area == 200 + 250 - 50);
    CHECK(walk(c, 1 | 4).first.top == 0 && walk(c, 2 | 4).first.bottom == 20);
    SectRgn(a, b, c);
    CHECK(walk(c, 5).area == 50);
    DiffRgn(a, b, a); /* into one of the two */
    CHECK(walk(a, 5).area == 150);
    CHECK(!PtInRgn((Point){.v = 6, .h = 6}, a) && PtInRgn((Point){.v = 6, .h = 4}, a) && PtInRgn((Point){.v = 6, .h = 6}, c));
    CHECK(RectInRgn(&(Rect){0, 9, 6, 40}, a) && !RectInRgn(&(Rect){5, 6, 9, 9}, a) && !RectInRgn(&(Rect){0, 0, 0, 9}, a));
    CopyRgn(c, b);
    CHECK(EqualRgn(b, c));
    OffsetRgn(b, 3, -2);
    CHECK(!EqualRgn(b, c) && GetRegionBounds(b, &r) == &r && r.left == 8 && r.top == 3);

    OpenRgn(); /* a rectangle, and a right-angled triangle beside it */
    MoveTo(10, 10); LineTo(20, 10); LineTo(20, 30); LineTo(10, 30); LineTo(10, 10);
    CloseRgn(c);
    GetRegionBounds(c, &r);
    CHECK(r.left == 10 && r.top == 10 && r.right == 20 && r.bottom == 30 && walk(c, 5).rects == 1);
    OpenRgn();
    MoveTo(0, 0); LineTo(0, 100); LineTo(100, 100); LineTo(0, 0);
    CloseRgn(c);
    CHECK(walk(c, 5).area > 4900 && walk(c, 5).area < 5100);
    CHECK(PtInRgn((Point){.v = 90, .h = 10}, c) && !PtInRgn((Point){.v = 10, .h = 90}, c));
    OpenRgn(); /* a square with a square hole */
    MoveTo(0, 0); LineTo(30, 0); LineTo(30, 30); LineTo(0, 30); LineTo(0, 0);
    MoveTo(10, 10); LineTo(20, 10); LineTo(20, 20); LineTo(10, 20); LineTo(10, 10);
    CloseRgn(c);
    CHECK(walk(c, 5).area == 800 && walk(c, 5).rects == 4 && !PtInRgn((Point){15, 15}, c));
    LineTo(500, 500); /* no region is open */
    OpenRgn();
    CloseRgn(c);
    CHECK(EmptyRgn(c));
    DisposeRgn(a);
    DisposeRgn(b);
    DisposeRgn(c);
    puts("ok");
    return 0;
}
