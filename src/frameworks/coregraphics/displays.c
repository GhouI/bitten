/* CoreGraphics: which displays a point or rectangle is on, and a display
 * mode's pixel format. There is one display, whose bounds misc.c gives. */
#include "cg.h"

static int32_t matching(CGRect r, uint32_t max, uint32_t *displays, uint32_t *count) {
    CGRect (*bounds)(uint32_t) = dx_registry_lookup("_CGDisplayBounds");
    CGRect d = bounds(1);
    bool on = r.origin.x < d.origin.x + d.size.width && r.origin.x + r.size.width >= d.origin.x &&
              r.origin.y < d.origin.y + d.size.height && r.origin.y + r.size.height >= d.origin.y;
    if (on && displays && max) displays[0] = 1;
    if (count) *count = on;
    return 0;
}
static int32_t d_CGGetDisplaysWithPoint(CGPoint p, uint32_t max, uint32_t *displays, uint32_t *count) {
    return matching((CGRect){p, {0, 0}}, max, displays, count);
}
DX_FN(CGGetDisplaysWithPoint);
static int32_t d_CGGetDisplaysWithRect(CGRect r, uint32_t max, uint32_t *displays, uint32_t *count) {
    return matching(r, max, displays, count);
}
DX_FN(CGGetDisplaysWithRect);

/* 32 bits a pixel, as IOKit's IO32BitDirectPixels spells it. */
static struct cf_string *d_CGDisplayModeCopyPixelEncoding(const void *mode) {
    return mode ? d_CFStringCreateWithCString(NULL, "--------RRRRRRRRGGGGGGGGBBBBBBBB", CF_UTF8) : NULL;
}
DX_FN(CGDisplayModeCopyPixelEncoding);
