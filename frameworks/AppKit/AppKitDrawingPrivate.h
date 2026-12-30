/* What drawing's parts share: AppKitGraphicsContext.m, AppKitBezierPath.m,
 * AppKitColor.m, AppKitDrawing.m (views) and AppKitWindowDisplay.m (a
 * window's bitmap, and showing it). */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <time.h>

static inline CGContextRef current_cg(void) { return [NSGraphicsContext currentContext].CGContext; }
/* AppKit's compositing operations as CoreGraphics blend modes. */
int bn_blend_mode_for_operation(NSCompositingOperation op);

/* What of the window's bitmap the frame being drawn can still change (see
 * -_bn_drawIn:parentFlipped:). */
extern CGContextRef bn_visible_ctx;
extern CGRect bn_visible;

/* AppKitFocusRing.m */
@interface NSView (BittenFocusRing)
- (void)_bn_drawFocusRing:(CGContextRef)c flipped:(BOOL)flipped;
@end

/* The drawing state and the bitmaps of the display (exported by bitten's runtime). */
size_t bitten_cg_gstate_depth(CGContextRef c);
void bitten_cg_restore_to_depth(CGContextRef c, size_t depth);
const uint8_t *bitten_cg_provider_bytes(CGDataProviderRef p, size_t *length);
int bitten_display_present(uint32_t window, const void *pixels, size_t width, size_t height, size_t row_bytes,
                           uint32_t bitmap_info, double x, double y, const char *title);

@interface NSAppearance (BittenDrawing)
+ (NSAppearance *)_bn_swapDrawingAppearance:(NSAppearance *)appearance; /* AppKitAppearance.m */
@end

/* AppKitDrawing.m: draws a view and what is below it. */
@interface NSView (BittenDrawingPrivate)
- (void)_bn_drawIn:(CGContextRef)c parentFlipped:(BOOL)parentFlipped;
- (BOOL)_bn_drawsItself; /* AppKitView.m */
@end

/* BITTEN_DRAW_PROFILE: how long each class of view takes to draw, in ms. */
extern NSMutableDictionary<NSString *, NSNumber *> *bn_draw_profile;
static inline double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1e3 + ts.tv_nsec / 1e6;
}
