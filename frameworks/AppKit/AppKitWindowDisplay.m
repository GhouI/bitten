/* Windows draw their view tree into a bitmap and hand it to the display
 * (src/frameworks/display: a browser page shows each window), all of it or
 * the part that changed. */
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#import "AppKitDrawingPrivate.h"
#import "AppKitInternal.h"
#import "AppKitMenuBar.h"

int bitten_display_present_rect(uint32_t window, const void *pixels, size_t width, size_t height, size_t row_bytes,
                                uint32_t bitmap_info, double x, double y, const char *title, size_t rx, size_t ry,
                                size_t rw, size_t rh);
void bitten_display_close(uint32_t window);
int bitten_display_set_style(uint32_t window, uint32_t flags, int32_t level);
void bitten_display_order_front(uint32_t window);
void bitten_display_make_key(uint32_t window);

/* Hold pending AppKit redraws during a screen-update transaction. */
static pthread_mutex_t screenUpdateLock = PTHREAD_MUTEX_INITIALIZER;
static NSUInteger screenUpdateDepth, screenUpdateGeneration;
static NSHashTable<NSWindow *> *deferredScreenWindows;

static NSArray<NSWindow *> *take_deferred_screen_windows_locked(void) {
    NSArray<NSWindow *> *windows = deferredScreenWindows.allObjects;
    deferredScreenWindows = nil;
    return windows;
}

static void flush_deferred_screen_windows(NSArray<NSWindow *> *windows) {
    if (!windows.count) return;
    if ([NSThread isMainThread]) {
        for (NSWindow *window in windows) [window displayIfNeeded];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSWindow *window in windows) [window displayIfNeeded];
        });
    }
}

void NSDisableScreenUpdates(void) {
    NSUInteger generation = 0;
    BOOL started = NO;
    pthread_mutex_lock(&screenUpdateLock);
    if (screenUpdateDepth++ == 0) {
        generation = ++screenUpdateGeneration;
        started = YES;
    }
    pthread_mutex_unlock(&screenUpdateLock);
    if (!started) return;
    /* As on macOS, an unmatched disable automatically re-enables after 1 s so
     * the display cannot remain frozen indefinitely. */
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        NSArray<NSWindow *> *windows = nil;
        pthread_mutex_lock(&screenUpdateLock);
        if (screenUpdateDepth && generation == screenUpdateGeneration) {
            screenUpdateDepth = 0;
            windows = take_deferred_screen_windows_locked();
        }
        pthread_mutex_unlock(&screenUpdateLock);
        flush_deferred_screen_windows(windows);
    });
}

void NSEnableScreenUpdates(void) {
    NSArray<NSWindow *> *windows = nil;
    pthread_mutex_lock(&screenUpdateLock);
    if (screenUpdateDepth && --screenUpdateDepth == 0) {
        windows = take_deferred_screen_windows_locked();
    }
    pthread_mutex_unlock(&screenUpdateLock);
    flush_deferred_screen_windows(windows);
}

static BOOL defer_screen_window(NSWindow *window) {
    pthread_mutex_lock(&screenUpdateLock);
    if (!screenUpdateDepth) {
        pthread_mutex_unlock(&screenUpdateLock);
        return NO;
    }
    if (!deferredScreenWindows) deferredScreenWindows = [NSHashTable weakObjectsHashTable];
    [deferredScreenWindows addObject:window];
    pthread_mutex_unlock(&screenUpdateLock);
    return YES;
}

@interface NSApplication (BittenEventsPrivate)
+ (void)_bn_listenToDisplay;
@end

/* BITTEN_VIEW_TREE=1 prints each window's view hierarchy as it is drawn. */
static void bn_dump_tree(NSView *v, int depth) {
    fprintf(stderr, "%*s%s %s%s%s layer=%s%s constraints=%lu\n", depth * 2, "", object_getClassName(v),
            NSStringFromRect(v.frame).UTF8String, v.isHidden ? " hidden" : "", v.isFlipped ? " flipped" : "",
            v.layer ? object_getClassName(v.layer) : "-",
            v.translatesAutoresizingMaskIntoConstraints ? "" : " AL", (unsigned long)v.constraints.count);
    if (v.layer) {
        CALayer *l = (CALayer *)v.layer;
        CATransform3D t = l.transform;
        fprintf(stderr, "%*s  layer pos=(%g,%g) bounds=%s anchor=(%g,%g) scale=(%g,%g) tx=(%g,%g) sublayers=%lu opacity=%g%s\n",
                depth * 2, "", l.position.x, l.position.y, NSStringFromRect(l.bounds).UTF8String, l.anchorPoint.x,
                l.anchorPoint.y, t.m11, t.m22, t.m41, t.m42, (unsigned long)l.sublayers.count, l.opacity,
                l.isHidden ? " hidden" : "");
        if (getenv("BITTEN_VIEW_TREE")[0] == '2')
        {
            const CGFloat *bc = l.backgroundColor ? CGColorGetComponents(l.backgroundColor) : NULL;
            size_t bn = l.backgroundColor ? CGColorGetNumberOfComponents(l.backgroundColor) : 0;
            if (bc && bn >= 3) fprintf(stderr, "%*s  bg-rgb %.3f %.3f %.3f\n", depth * 2, "", bc[0], bc[1], bc[2]);
            else if (bc && bn >= 1) fprintf(stderr, "%*s  bg-gray %.3f\n", depth * 2, "", bc[0]);
        }
            fprintf(stderr, "%*s  bg-alpha %g corner %g masks %d border %g shadow %g filters %lu compositing %s\n", depth * 2, "",
                    l.backgroundColor ? CGColorGetAlpha(l.backgroundColor) : 0, l.cornerRadius, l.masksToBounds, l.borderWidth,
                    l.shadowOpacity, (unsigned long)[l.filters count], [[l.compositingFilter description] UTF8String] ?: "-");
        id contents = l.contents;
        if (contents && CFGetTypeID((__bridge CFTypeRef)contents) == CGImageGetTypeID())
            fprintf(stderr, "%*s  contents %zux%zu gravity %s scale %g alpha-info %u%s\n", depth * 2, "",
                    CGImageGetWidth((__bridge CGImageRef)contents), CGImageGetHeight((__bridge CGImageRef)contents),
                    [l.contentsGravity UTF8String] ?: "-", l.contentsScale,
                    (unsigned)CGImageGetAlphaInfo((__bridge CGImageRef)contents), l.isOpaque ? " opaque" : "");
        else if (contents)
            fprintf(stderr, "%*s  contents %s gravity %s scale %g%s\n", depth * 2, "", [contents description].UTF8String,
                    [l.contentsGravity UTF8String] ?: "-", l.contentsScale, l.isOpaque ? " opaque" : "");
        for (CALayer *sub in l.sublayers) {
            id d = [sub valueForKey:@"delegate"];
            fprintf(stderr, "%*s  sublayer %s frame=%s delegate=%s sublayers=%lu\n", depth * 2, "", object_getClassName(sub),
                    NSStringFromRect(sub.frame).UTF8String, d ? object_getClassName(d) : "-", (unsigned long)sub.sublayers.count);
            if ([sub respondsToSelector:NSSelectorFromString(@"fillColor")]) {
                CGColorRef fc = ((CGColorRef(*)(id, SEL))objc_msgSend)(sub, NSSelectorFromString(@"fillColor"));
                const CGFloat *c = fc ? CGColorGetComponents(fc) : NULL;
                size_t n = fc ? CGColorGetNumberOfComponents(fc) : 0;
                if (c && n >= 4) fprintf(stderr, "%*s    fill %.3f %.3f %.3f %.3f opacity %g\n", depth * 2, "", c[0], c[1], c[2], c[3], sub.opacity);
                else if (c && n >= 2) fprintf(stderr, "%*s    fill gray %.3f alpha %.3f opacity %g\n", depth * 2, "", c[0], c[1], sub.opacity);
            }
        }
    }
    if ([v isKindOfClass:[NSTextField class]]) {
        NSTextField *t = (NSTextField *)v;
        fprintf(stderr, "%*s  text '%s' bezeled=%d bordered=%d background=%d editable=%d font=%s %g\n", depth * 2, "",
                t.stringValue.UTF8String ?: "", t.isBezeled, t.isBordered, t.drawsBackground, t.isEditable,
                t.font.fontName.UTF8String ?: "?", t.font.pointSize);
    }
    for (NSView *s in v.subviews) bn_dump_tree(s, depth + 1);
}

/* A view whose layer shows an image (a Metal view's presented frame) and
 * is told to redisplay: compare the image with the one it showed before.
 * Returns NO when the whole window should redraw (the first frame, a size
 * change, no image); otherwise *changed is the area whose pixels differ
 * (empty: none), in the window's content coordinates. */
static const char kShownContentsKey;
static const char kDrawingKey; /* on a window: it is drawing */
@implementation NSView (BittenContentsDiff)
/* A layer of this view, or below it, looks different. While the window draws, this
 * frame shows them. */
- (void)_bn_layersChanged {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self _bn_layersChanged]; });
        return;
    }
    if (self.window && !objc_getAssociatedObject(self.window, &kDrawingKey)) [self _bn_invalidateOwnArea];
}
extern BOOL bn_marking_layer;
/* A layer among this view's was asked to display itself: its own, which it
 * then updates or draws again, or one inside that. */
- (void)_bn_layerNeedsDisplay:(BOOL)own {
    if (bn_marking_layer) return;
    if (!own) [self _bn_layersChanged];
    else if ([NSThread isMainThread]) self.needsDisplay = YES;
    else dispatch_async(dispatch_get_main_queue(), ^{ self.needsDisplay = YES; });
}
- (BOOL)_bn_contentsChange:(NSRect *)changed {
    CALayer *layer = self.layer;
    id contents = layer.contents;
    if (!self.window || !contents || CFGetTypeID((__bridge CFTypeRef)contents) != CGImageGetTypeID()) return NO;
    id previous = objc_getAssociatedObject(self, &kShownContentsKey);
    objc_setAssociatedObject(self, &kShownContentsKey, contents, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!previous || previous == contents) return NO;
    CGImageRef a = (__bridge CGImageRef)previous, b = (__bridge CGImageRef)contents;
    size_t w = CGImageGetWidth(b), h = CGImageGetHeight(b), bpr = CGImageGetBytesPerRow(b);
    if (CGImageGetWidth(a) != w || CGImageGetHeight(a) != h || CGImageGetBytesPerRow(a) != bpr ||
        CGImageGetBitsPerPixel(a) != 32 || CGImageGetBitsPerPixel(b) != 32 || !w || !h)
        return NO;
    size_t la = 0, lb = 0;
    const uint8_t *pa = bitten_cg_provider_bytes(CGImageGetDataProvider(a), &la);
    const uint8_t *pb = bitten_cg_provider_bytes(CGImageGetDataProvider(b), &lb);
    BOOL ok = pa && pb && la >= bpr * h && lb >= bpr * h;
    long x0 = (long)w, x1 = -1, y0 = (long)h, y1 = -1;
    if (ok) {
        for (size_t y = 0; y < h; y++) {
            const uint32_t *ra = (const uint32_t *)(pa + y * bpr), *rb = (const uint32_t *)(pb + y * bpr);
            if (!memcmp(ra, rb, w * 4)) continue;
            if ((long)y < y0) y0 = (long)y;
            y1 = (long)y;
            for (size_t x = 0; x < w; x++)
                if (ra[x] != rb[x]) {
                    if ((long)x < x0) x0 = (long)x;
                    if ((long)x > x1) x1 = (long)x;
                }
        }
    }
    if (!ok) return NO;
    if (y1 < 0) {
        *changed = NSZeroRect;
        return YES;
    }
    /* image rows run down from the top of the layer's bounds (resized to fill them) */
    if (![layer.contentsGravity isEqualToString:@"resize"]) return NO; /* kCAGravityResize (QuartzCore is not linked) */
    NSRect bounds = self.bounds;
    CGFloat sx = bounds.size.width / w, sy = bounds.size.height / h;
    NSRect r = NSMakeRect(bounds.origin.x + x0 * sx, 0, (x1 + 1 - x0) * sx, (y1 + 1 - y0) * sy);
    r.origin.y = self.isFlipped ? bounds.origin.y + y0 * sy : bounds.origin.y + bounds.size.height - (y1 + 1) * sy;
    *changed = [self convertRect:r toView:nil];
    return YES;
}
@end

/* A window's backing bitmap, released with the window (or when replaced). */
@interface BNBacking : NSObject {
@public
    CGContextRef _ctx;
}
@end
@implementation BNBacking
- (void *)pointerValue { return _ctx; }
- (void)dealloc {
    if (_ctx) CGContextRelease(_ctx);
}
@end

@interface NSWindow (BittenTitleBar)
- (CGFloat)_titleBarHeight;
@end
@implementation NSWindow (BittenDisplay)
/* BITTEN_DISPLAY_DEBUG, read once. */
static BOOL bn_display_debug(void) {
    static int on = -1;
    if (on < 0) on = getenv("BITTEN_DISPLAY_DEBUG") != NULL;
    return on;
}
static const char kBackingKey;
static const char kScheduledKey;

- (CGContextRef)_bn_backing:(NSSize)size {
    NSValue *v = objc_getAssociatedObject(self, &kBackingKey);
    CGContextRef c = v ? (CGContextRef)v.pointerValue : NULL;
    size_t w = (size_t)ceil(size.width), h = (size_t)ceil(size.height);
    if (c && CGBitmapContextGetWidth(c) == w && CGBitmapContextGetHeight(c) == h) return c;
    if (!w || !h) {
        objc_setAssociatedObject(self, &kBackingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return NULL;
    }
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    c = CGBitmapContextCreate(NULL, w, h, 8, w * 4, rgb, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(rgb);
    BNBacking *backing = [BNBacking new];
    backing->_ctx = c;
    objc_setAssociatedObject(self, &kBackingKey, backing, OBJC_ASSOCIATION_RETAIN_NONATOMIC);   /* the old one goes */
    return c;
}

/* ---- partial redraws ----
 * A window redraws everything unless all it has been asked since its last
 * frame is to repaint rects (a layer's new contents differing from the old
 * in a small area: a terminal's cursor): then the frame is drawn clipped
 * to their union over the previous one, which the backing still holds. */
static const char kDirtyKey; /* NSValue rect, content coordinates; absent: nothing partial pending */
static const char kFullKey;  /* @YES: the next frame repaints everything */
- (void)_bn_markRect:(NSRect)r {
    if ([objc_getAssociatedObject(self, &kFullKey) boolValue]) return;
    NSValue *v = objc_getAssociatedObject(self, &kDirtyKey);
    NSRect u = v ? NSUnionRect(v.rectValue, r) : r;
    objc_setAssociatedObject(self, &kDirtyKey, [NSValue valueWithRect:u], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)_bn_invalidateRect:(NSRect)r {
    [self _bn_markRect:r];
    [self _bn_queueDisplay];
}

/* Draws the content view hierarchy and shows the result. */
- (void)display {
    if (bn_display_debug()) { fprintf(stderr, "bitten: full display of '%s' asked by", self.title.UTF8String ?: ""); bn_debug_callers(); }
    objc_setAssociatedObject(self, &kFullKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _bn_displayPending];
}
- (void)_bn_displayPending {
    if (defer_screen_window(self)) return;
    /* A display asked for while this window draws (a view changing the
     * window as it draws) comes after this frame, not inside it. */
    if ([objc_getAssociatedObject(self, &kDrawingKey) boolValue]) {
        [self _bn_queueDisplay];
        return;
    }
    objc_setAssociatedObject(self, &kDrawingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _bn_drawPending];
    objc_setAssociatedObject(self, &kDrawingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    /* A turn of the run loop that drew it: the window updates (as AppKit's
     * updateWindows after each turn), events or not. */
    if (self.isVisible) [self _bn_tell:NSWindowDidUpdateNotification delegate:@selector(windowDidUpdate:)];
}
/* Shows the backing bitmap, or a rect of it. */
- (void)_bn_present:(CGContextRef)c rect:(NSRect)dirty full:(BOOL)full {
    /* The page's coordinates run down from the top of the main screen. */
    NSRect screen = [NSScreen mainScreen].frame;
    double top = CGRectGetMaxY(screen) - CGRectGetMaxY(bn_desktop_area(NULL) ? self._bn_clientRect : self.frame);
    size_t bw = CGBitmapContextGetWidth(c), bh = CGBitmapContextGetHeight(c);
    uint32_t info = kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little;
    if (full) {
        bitten_display_present((uint32_t)self.windowNumber, CGBitmapContextGetData(c), bw, bh,
                               CGBitmapContextGetBytesPerRow(c), info, self.frame.origin.x, top, self.title.UTF8String ?: "");
    } else {
        /* only the repainted rect goes to the display (its rows run down from the top) */
        size_t x0 = (size_t)floor(NSMinX(dirty)), x1 = (size_t)ceil(NSMaxX(dirty));
        size_t y0 = (size_t)floor(bh - NSMaxY(dirty)), y1 = (size_t)ceil(bh - NSMinY(dirty));
        bitten_display_present_rect((uint32_t)self.windowNumber, CGBitmapContextGetData(c), bw, bh,
                                    CGBitmapContextGetBytesPerRow(c), info, self.frame.origin.x, top,
                                    self.title.UTF8String ?: "", x0, y0, x1 - x0, y1 - y0);
    }
}
- (void)_bn_drawPending {
    /* Layout first: views it moves mark where they were and are, and this
     * frame repaints those. */
    if (self.isVisible && self.alphaValue > 0 &&
        ([objc_getAssociatedObject(self, &kFullKey) boolValue] || objc_getAssociatedObject(self, &kDirtyKey)))
    {
        [self.contentView layoutSubtreeIfNeeded];
        /* views a program put over the content, in the frame view */
        for (NSView *v in self._bn_frameView.subviews)
            if (v != self.contentView) [v layoutSubtreeIfNeeded];
        [self._bn_frameView viewWillDraw]; /* may mark more to draw */
    }
    BOOL full = [objc_getAssociatedObject(self, &kFullKey) boolValue];
    NSValue *dirtyValue = objc_getAssociatedObject(self, &kDirtyKey);
    objc_setAssociatedObject(self, &kFullKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(self, &kDirtyKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!full && (!dirtyValue || NSIsEmptyRect(dirtyValue.rectValue))) return;   /* (a layout pass that moved nothing) */
    if (getenv("BITTEN_DISPLAY_DEBUG"))
        fprintf(stderr, "bitten: display %s visible %d alpha %g\n", self.title.UTF8String ?: "", self.isVisible,
                self.alphaValue);
    if (!self.isVisible) return;
    /* fully transparent: nothing to show (windows kept ordered in but
     * faded out, as panels shown on demand often are) */
    if (self.alphaValue <= 0) {
        [self _bn_closeDisplay];
        return;
    }
    NSRect content = self._bn_clientRect;
    NSValue *before = objc_getAssociatedObject(self, &kBackingKey);
    CGContextRef c = [self _bn_backing:content.size];
    if (!c) return;
    if (!before || before.pointerValue != c) full = YES; /* a new backing has no previous frame */
    /* Drawing that restores more graphics states than it saved pops this
     * frame's own state and leaves a view's flip behind in the reused
     * context; start such a frame from a fresh one (it repaints everything). */
    if (!CGAffineTransformIsIdentity(CGContextGetCTM(c))) {
        if (getenv("BITTEN_DEBUG")) fprintf(stderr, "bitten: window %ld: unbalanced graphics state; context reset\n", (long)self.windowNumber);
        objc_setAssociatedObject(self, &kBackingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);   /* released */
        c = [self _bn_backing:content.size];
        if (!c) return;
        full = YES;
    }
    CGContextSaveGState(c);
    NSRect dirty = NSZeroRect;
    if (!full) {
        /* Whole pixels: the area cleared below is whole pixels, and a
         * fractional clip would repaint its edge columns only in part (an
         * antialiased clip), leaving see-through lines where panes of
         * fractional widths meet. */
        dirty = NSIntersectionRect(NSIntegralRect(NSInsetRect(dirtyValue.rectValue, -2, -2)),
                                   NSMakeRect(0, 0, content.size.width, content.size.height));
        if (NSIsEmptyRect(dirty)) {
            CGContextRestoreGState(c);
            return;
        }
        if (getenv("BITTEN_DISPLAY_DEBUG"))
            fprintf(stderr, "bitten: partial display %s %s\n", self.title.UTF8String ?: "", NSStringFromRect(dirty).UTF8String);
        CGContextClipToRect(c, dirty);
    }
    NSColor *bg = self.backgroundColor;
    NSAppearance *drawingBefore = [NSAppearance _bn_swapDrawingAppearance:self.effectiveAppearance];
    CGColorRef bgColor = CGColorRetain(bg.CGColor);
    [NSAppearance _bn_swapDrawingAppearance:drawingBefore];
    /* The background replaces what the frame repaints: what is not opaque
     * starts transparent (cleared in the bitmap, rather than blended over
     * the last frame), then the colour goes on if it shows at all. */
    if (CGColorGetAlpha(bgColor) < 1) {
        uint8_t *data = CGBitmapContextGetData(c);
        size_t bw = CGBitmapContextGetWidth(c), bh = CGBitmapContextGetHeight(c), bpr = CGBitmapContextGetBytesPerRow(c);
        NSRect r = full ? NSMakeRect(0, 0, bw, bh) : NSIntegralRect(dirty);
        size_t x0 = (size_t)MAX(0, r.origin.x), x1 = (size_t)MIN((CGFloat)bw, NSMaxX(r));
        size_t y0 = (size_t)MAX(0, r.origin.y), y1 = (size_t)MIN((CGFloat)bh, NSMaxY(r));
        if (data && x1 > x0)
            for (size_t y = y0; y < y1; y++) memset(data + (bh - 1 - y) * bpr + x0 * 4, 0, (x1 - x0) * 4);
    }
    if (CGColorGetAlpha(bgColor) > 0) {
        CGContextSetFillColorWithColor(c, bgColor);
        CGContextFillRect(c, CGRectMake(0, 0, content.size.width, content.size.height));
    }
    CGColorRelease(bgColor);
    if (getenv("BITTEN_VIEW_TREE")) bn_dump_tree(self._bn_frameView, 0);
    double frame0 = now_ms();
    CGContextRef visibleBefore = bn_visible_ctx;
    CGRect visibleRectBefore = bn_visible;
    bn_visible_ctx = c;
    bn_visible = full ? CGRectMake(0, 0, content.size.width, content.size.height) : CGRectMake(dirty.origin.x, dirty.origin.y, dirty.size.width, dirty.size.height);
    [self._bn_frameView _bn_drawIn:c parentFlipped:NO];
    NSView *toolbar = self._bn_toolbarView;
    if (toolbar) [toolbar _bn_drawIn:c parentFlipped:NO];
    bn_visible_ctx = visibleBefore;
    bn_visible = visibleRectBefore;
    CGContextRestoreGState(c);
    if (bn_draw_profile) {
        static int frames;
        static double total;
        total += now_ms() - frame0;
        if (++frames % 20 == 0) {
            fprintf(stderr, "bitten: draw profile, %d frames, %.0f ms each:\n", frames, total / frames);
            NSArray *keys = [bn_draw_profile keysSortedByValueUsingSelector:@selector(compare:)];
            for (NSString *k in keys.reverseObjectEnumerator.allObjects)
                if (bn_draw_profile[k].doubleValue / frames > 1)
                    fprintf(stderr, "bitten:   %8.1f ms  %s\n", bn_draw_profile[k].doubleValue / frames, k.UTF8String);
        }
    }
    [self _bn_sendStyle];
    if (getenv("BITTEN_DISPLAY_DEBUG")) {
        const uint8_t *px = CGBitmapContextGetData(c);
        size_t w = CGBitmapContextGetWidth(c), h = CGBitmapContextGetHeight(c), bpr = CGBitmapContextGetBytesPerRow(c), opaque = 0;
        for (size_t y = 0; y < h; y++)
            for (size_t x = 0; x < w; x++) opaque += px[y * bpr + x * 4 + 3] != 0;
        fprintf(stderr, "bitten: presented %s (window %ld) %zux%zu, %zu pixels not transparent\n", self.title.UTF8String ?: "", (long)self.windowNumber, w, h, opaque);
    }
    [self _bn_present:c rect:dirty full:full];
    [NSApplication _bn_listenToDisplay];
}

/* How the display should show this window: without a title bar and frame
 * when it has none, with the bar over the content when the content runs
 * under it, see-through when it is not opaque, and stacked by its
 * level (floating panels above normal windows). Sent when it changes. */
static const char kStyleKey;
/* Whether a behind-window material (an NSVisualEffectView blending with
 * what is behind the window) shows in it: the display blurs behind such
 * windows (flag 256) where they are see-through. */
- (BOOL)_bn_hasBehindWindowMaterial {
    NSHashTable *views = objc_getAssociatedObject(self, @selector(_bn_hasBehindWindowMaterial));
    for (NSVisualEffectView *v in views)
        if (v.window == self && v.blendingMode == NSVisualEffectBlendingModeBehindWindow && !v.isHiddenOrHasHiddenAncestor)
            return YES;
    return NO;
}
- (void)_bn_noteEffectView:(NSView *)v {
    NSHashTable *views = objc_getAssociatedObject(self, @selector(_bn_hasBehindWindowMaterial));
    if (!views) {
        views = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(self, @selector(_bn_hasBehindWindowMaterial), views, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [views addObject:v];
}
/* The window's look as the display takes it (see bitten_display_set_style). */
- (uint32_t)_bn_styleFlags {
    uint32_t flags = 0;
    if (!(self.styleMask & NSWindowStyleMaskTitled) || (self.styleMask & NSWindowStyleMaskFullScreen)) flags |= 1;
    else if (!self._titleBarHeight) flags |= 4; /* the content reaches under the title bar */
    if (self.titleVisibility == NSWindowTitleHidden) flags |= 8;
    CGFloat bgAlpha = self.backgroundColor ? self.backgroundColor.alphaComponent : 1;
    if (!self.isOpaque || bgAlpha < 1) flags |= 2;
    /* which of the title bar's controls the window has */
    BOOL titled = (self.styleMask & NSWindowStyleMaskTitled) != 0;
    if (titled && (self.styleMask & NSWindowStyleMaskResizable)) flags |= [self _bn_hidesWindowButton:NSWindowZoomButton] ? 64 : 16 | 64;
    if (titled && (self.styleMask & NSWindowStyleMaskMiniaturizable) && ![self _bn_hidesWindowButton:NSWindowMiniaturizeButton]) flags |= 32;
    if (self.isMiniaturized) flags |= 128;
    if ((flags & 2) && [self _bn_hasBehindWindowMaterial]) flags |= 256;
    /* neither key nor main: the title bar's buttons show grey */
    if (titled && !self.isKeyWindow && !self.isMainWindow) flags |= 512;
    /* a dark appearance: the page draws its buttons' inactive grey darker */
    NSAppearanceName look = [self.effectiveAppearance
        bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
    if ([look isEqualToString:NSAppearanceNameDarkAqua]) flags |= 1024;
    return flags;
}
- (void)_bn_sendStyle {
    uint32_t flags = [self _bn_styleFlags];
    int32_t level = (int32_t)self.level;
    uint64_t packed = (uint64_t)flags << 32 | (uint32_t)level;
    NSNumber *sent = objc_getAssociatedObject(self, &kStyleKey);
    if (sent && sent.unsignedLongLongValue == packed) return;
    objc_setAssociatedObject(self, &kStyleKey, @(packed), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    bitten_display_set_style((uint32_t)self.windowNumber, flags, level);
}
/* Raises the window within its level on the display (without focus). */
- (void)_bn_orderFrontOnDisplay { bitten_display_order_front((uint32_t)self.windowNumber); }
- (void)_bn_makeKeyOnDisplay { bitten_display_make_key((uint32_t)self.windowNumber); }

/* Redraws on the next turn of the main queue, once per batch of changes. */
- (void)_bn_scheduleDisplay {
    if (bn_display_debug()) { fprintf(stderr, "bitten: full display of '%s' scheduled by", self.title.UTF8String ?: ""); bn_debug_callers(); }
    objc_setAssociatedObject(self, &kFullKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _bn_queueDisplay];
}
- (void)_bn_queueDisplay {
    if ([objc_getAssociatedObject(self, &kScheduledKey) boolValue]) return;
    objc_setAssociatedObject(self, &kScheduledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_async(dispatch_get_main_queue(), ^{
        objc_setAssociatedObject(self, &kScheduledKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self _bn_displayPending];
    });
}
- (void)displayIfNeeded { [self _bn_displayPending]; }
/* The window's backing bitmap (for tests and screenshots). */
- (CGContextRef)_bn_backingContext {
    NSValue *v = objc_getAssociatedObject(self, &kBackingKey);
    return v ? (CGContextRef)v.pointerValue : NULL;
}
- (void)_bn_closeDisplay {
    bitten_display_close((uint32_t)self.windowNumber);
    /* the display forgets the window: its style is sent again with it */
    objc_setAssociatedObject(self, &kStyleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end
