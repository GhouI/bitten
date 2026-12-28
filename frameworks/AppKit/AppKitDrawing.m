/* Views draw into the current context: a view's layer, its own drawing and
 * its subviews. */
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#import "AppKitDrawingPrivate.h"

CGContextRef bn_visible_ctx;
CGRect bn_visible;

/* What a view's backing layer adds to the view's drawing: its background,
 * rounded corners (which also clip the content when masksToBounds), its
 * contents image (a CAMetalLayer's presented frame, say), its border and
 * any sublayers the program added itself. The view's own
 * drawing still comes from drawRect:. */
@interface BNBackingLayer : NSObject
@property CGRect bounds;
@property (getter=isHidden) BOOL hidden;
@property float opacity;
@property CGColorRef backgroundColor, borderColor;
@property CGFloat cornerRadius, borderWidth;
@property BOOL masksToBounds;
@property (copy) NSArray *sublayers;
@property (weak) id delegate;
@property (strong) id compositingFilter;
- (CGAffineTransform)_bn_toSuper;
- (void)_bn_render:(CGContextRef)ctx;
- (void)_bn_drawContents:(CGContextRef)ctx inRect:(CGRect)b flipped:(BOOL)flipped;
@end

@interface NSView (BittenOpenGLSurface)
- (BOOL)_bn_surfaceIsCurrent;
- (void)_bn_drawSurfaceIn:(CGContextRef)c flipped:(BOOL)flipped;
@end
@interface NSOpenGLView (BittenOpenGLSurface)
- (void)_bn_lockContext;
@end

static CGPathRef bn_rounded(CGRect r, CGFloat radius) CF_RETURNS_RETAINED {
    radius = fmax(0, fmin(radius, fmin(r.size.width, r.size.height) / 2));
    return radius > 0 ? CGPathCreateWithRoundedRect(r, radius, radius, NULL) : CGPathCreateWithRect(r, NULL);
}
/* Fills the background and saves the state, clipped to the corners when the
 * layer masks; bn_layer_border's caller restores it. */
static void bn_layer_background(BNBackingLayer *layer, CGContextRef c, CGRect b, BOOL skipBg) {
    CGColorRef bg = skipBg ? NULL : layer.backgroundColor;
    if (bg && CGColorGetAlpha(bg) > 0) {
        CGPathRef p = bn_rounded(b, layer.cornerRadius);
        CGContextSaveGState(c);
        CGContextSetFillColorWithColor(c, bg);
        CGContextAddPath(c, p);
        CGContextFillPath(c);
        CGContextRestoreGState(c);
        CGPathRelease(p);
    }
    CGContextSaveGState(c);
    /* Rounded corners clip only where they cut: not when all the frame can
     * still change lies inside the rect less its corners. */
    BOOL cornersShow = YES;
    if (c == bn_visible_ctx && layer.cornerRadius > 0) {
        CGRect inner = CGRectApplyAffineTransform(CGRectInset(b, layer.cornerRadius, layer.cornerRadius), CGContextGetCTM(c));
        CGRect insideCorners = CGRectApplyAffineTransform(CGRectInset(b, 0, layer.cornerRadius), CGContextGetCTM(c));
        CGRect insideSides = CGRectApplyAffineTransform(CGRectInset(b, layer.cornerRadius, 0), CGContextGetCTM(c));
        cornersShow = !(CGRectContainsRect(inner, bn_visible) || CGRectContainsRect(insideCorners, bn_visible) ||
                        CGRectContainsRect(insideSides, bn_visible));
    }
    if (layer.masksToBounds && layer.cornerRadius > 0 && cornersShow) {
        CGPathRef p = bn_rounded(b, layer.cornerRadius);
        CGContextAddPath(c, p);
        CGContextClip(c);
        CGPathRelease(p);
    }
}
/* Whether any of these layers (or theirs) has a compositingFilter. */
static BOOL bn_layers_filter(NSArray *layers, int depth) {
    if (depth > 8) return NO;
    for (id l in layers) {
        if ([l respondsToSelector:@selector(compositingFilter)] && [l compositingFilter]) return YES;
        if (bn_layers_filter([l sublayers], depth + 1)) return YES;
    }
    return NO;
}
static void bn_layer_sublayers(BNBackingLayer *layer, CGContextRef c, BOOL flipped) {
    /* As in AppKit, a flipped view's backing layer has flipped geometry,
     * so text and contents in its sublayers come out upright. */
    if (!layer.sublayers.count) return;
    if (flipped && !((CALayer *)layer).geometryFlipped) ((CALayer *)layer).geometryFlipped = YES;
    if (!flipped && ((CALayer *)layer).geometryFlipped) { /* by the program, for its sublayers */
        CGRect b = layer.bounds;
        CGContextTranslateCTM(c, 0, CGRectGetMinY(b) + CGRectGetMaxY(b));
        CGContextScaleCTM(c, 1, -1);
    }
    /* Sublayers that blend with what is under them (a compositingFilter such
     * as destinationOut cutting a hole in a dimming layer) blend within the
     * view's layers, as Core Animation composites a layer tree on its own,
     * not with the window's other drawing. */
    BOOL grouped = bn_layers_filter(layer.sublayers, 0);
    if (grouped) CGContextBeginTransparencyLayer(c, NULL);
    for (BNBackingLayer *sub in layer.sublayers) {
        /* a subview's backing layer is drawn with the subview */
        if ([sub.delegate isKindOfClass:[NSView class]] && [(NSView *)sub.delegate layer] == (id)sub) continue;
        CGContextSaveGState(c);
        CGContextConcatCTM(c, [sub _bn_toSuper]);
        [sub _bn_render:c];
        CGContextRestoreGState(c);
    }
    if (grouped) CGContextEndTransparencyLayer(c);
}
static void bn_layer_border(BNBackingLayer *layer, CGContextRef c, CGRect b) {
    CGFloat w = layer.borderWidth;
    CGColorRef color = layer.borderColor;
    if (w <= 0 || !color) return;
    CGPathRef p = bn_rounded(CGRectInset(b, w / 2, w / 2), layer.cornerRadius - w / 2);
    CGContextSaveGState(c);
    CGContextSetStrokeColorWithColor(c, color);
    CGContextSetLineWidth(c, w);
    CGContextAddPath(c, p);
    CGContextStrokePath(c);
    CGContextRestoreGState(c);
    CGPathRelease(p);
}

@implementation NSView (BittenDrawing)
/* SwiftUI's hosting views draw their AppKit subviews themselves, between
 * the SwiftUI content below and above them. */
- (BOOL)_bn_drawsOwnSubviews { return NO; }
/* Draws this view and its subviews. On entry the context's coordinates
 * are the superview's bounds space; `parentFlipped` says whether that
 * space runs downward. */
/* BITTEN_DRAW_PROFILE: time spent painting each class (own drawing, not
 * its subviews), summed and printed every 20 window displays. */
NSMutableDictionary<NSString *, NSNumber *> *bn_draw_profile;
static void profile_add(id view, double ms) {
    if (!bn_draw_profile) bn_draw_profile = [NSMutableDictionary dictionary];
    NSString *k = NSStringFromClass([view class]);
    bn_draw_profile[k] = @(bn_draw_profile[k].doubleValue + ms);
}
/* What of the window's bitmap the frame in progress can still change
 * (device space): the repainted area, narrowed by each clipping view on
 * the way down. A clip that would not narrow it is skipped, and a
 * clipping view wholly outside it is not drawn at all. Only for the
 * window's own context (bn_visible_ctx). */
/* A view is its backing layer's delegate: rendering the layer on its own
 * (-[CALayer renderInContext:], a snapshot) draws the view and its
 * subviews into the layer's space. The window's own drawing paints views
 * directly, so this does nothing then. */
- (void)drawLayer:(CALayer *)layer inContext:(CGContextRef)ctx {
    if (!ctx || ctx == bn_visible_ctx) return;
    if ([self wantsUpdateLayer] || [self respondsToSelector:@selector(displayLayer:)]) return;
    NSGraphicsContext *previous = [NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:self.isFlipped]];
    NSAppearance *drawingBefore = [NSAppearance _bn_swapDrawingAppearance:self.effectiveAppearance];
    size_t depth = bitten_cg_gstate_depth(ctx);
    [self drawRect:self.bounds];
    bitten_cg_restore_to_depth(ctx, depth);
    [NSGraphicsContext setCurrentContext:previous];
    [NSAppearance _bn_swapDrawingAppearance:drawingBefore];
}
- (void)_bn_drawIn:(CGContextRef)c parentFlipped:(BOOL)parentFlipped {
    if (self.isHidden) return;
    static int profiling = -1;
    if (profiling < 0) profiling = getenv("BITTEN_DRAW_PROFILE") != NULL;
    double t0 = profiling ? now_ms() : 0, kids = 0;
    NSRect f = self.frame, b = self.bounds;
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, f.origin.x, f.origin.y);
    /* Views draw outside their bounds unless they clip (clipsToBounds is
     * NO by default for programs built with the macOS 14 SDK or later);
     * clip views and layers that mask to bounds always clip. */
    CGRect savedVisible = bn_visible;
    if (self.clipsToBounds || ((BNBackingLayer *)self.layer).masksToBounds || [self isKindOfClass:[NSClipView class]] ||
        self.superview == nil) {
        CGRect own = CGRectMake(0, 0, f.size.width, f.size.height);
        if (c == bn_visible_ctx) {
            CGRect device = CGRectApplyAffineTransform(own, CGContextGetCTM(c));
            if (!CGRectIntersectsRect(device, bn_visible)) {
                CGContextRestoreGState(c);
                return;
            }
            if (!CGRectContainsRect(device, bn_visible)) CGContextClipToRect(c, own);
            bn_visible = CGRectIntersection(bn_visible, device);
        } else {
            CGContextClipToRect(c, own);
        }
    }
    BOOL flipped = self.isFlipped;
    if (flipped != parentFlipped) {
        CGContextTranslateCTM(c, 0, f.size.height);
        CGContextScaleCTM(c, 1, -1);
    }
    CGContextTranslateCTM(c, -b.origin.x, -b.origin.y);
    BNBackingLayer *layer = (BNBackingLayer *)self.layer;
    /* A view that keeps its looks in its layer updates the layer, when it
     * needs display, instead of drawing (AppKit's wantsUpdateLayer, or the
     * layer delegate's displayLayer:, as Qt's views do); before the layer is
     * painted, in the view's appearance. */
    BOOL displaysLayer = layer && [self respondsToSelector:@selector(displayLayer:)];
    BOOL updatesLayer = displaysLayer || (layer && [self wantsUpdateLayer]);
    if (updatesLayer && self.needsDisplay) {
        NSAppearance *before = [NSAppearance _bn_swapDrawingAppearance:self.effectiveAppearance];
        if (displaysLayer) {
            /* Marked first: a layer may pass this on to the sublayer that
             * holds its contents, which is displayed when it is painted. */
            [self.layer setNeedsDisplay];
            [self.layer displayIfNeeded];
        } else {
            [self updateLayer];
        }
        [NSAppearance _bn_swapDrawingAppearance:before];
    }
    /* The view's alpha and its layer's opacity both fade it and its subviews. */
    CGFloat alpha = self.alphaValue * (layer ? layer.opacity : 1);
    if (alpha <= 0 || layer.isHidden) {
        bn_visible = savedVisible;
        CGContextRestoreGState(c);
        return;
    }
    BOOL group = alpha < 1;
    if (group) {
        CGContextSetAlpha(c, alpha);
        CGContextBeginTransparencyLayerWithRect(c, b, NULL);
    }
    if (layer) [(CALayer *)layer layoutIfNeeded];
    /* A layer of the program's own class may draw its contents itself. */
    if (layer && !updatesLayer) [(CALayer *)layer displayIfNeeded];
    if (layer) {
        /* NSVisualEffectView paints its own translucent material instead of
         * any placeholder layer.backgroundColor set behind it. */
        bn_layer_background(layer, c, b, [self isKindOfClass:[NSVisualEffectView class]]);
        /* In the view's upright space: the layer's top is the view's top. */
        CGContextSaveGState(c);
        if (flipped) {
            CGContextTranslateCTM(c, 0, CGRectGetMinY(b) + CGRectGetMaxY(b));
            CGContextScaleCTM(c, 1, -1);
        }
        [layer _bn_drawContents:c inRect:b flipped:NO];
        CGContextRestoreGState(c);
    }
    NSGraphicsContext *previous = [NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:flipped]];
    /* dynamic colours resolve for this view's appearance */
    NSAppearance *drawingBefore = [NSAppearance _bn_swapDrawingAppearance:self.effectiveAppearance];
    size_t depth = bitten_cg_gstate_depth(c);
    /* An empty view is never asked to draw; VLC hides buttons by giving them no width. */
    if (!updatesLayer && !NSIsEmptyRect(b) && ![self _bn_surfaceIsCurrent]) {
        if ([self isKindOfClass:[NSOpenGLView class]]) [(NSOpenGLView *)self _bn_lockContext];
        [self drawRect:b];
    }
    if (bitten_cg_gstate_depth(c) != depth && getenv("BITTEN_DEBUG"))
        fprintf(stderr, "bitten: %s drawRect: left %ld graphics states unbalanced\n", object_getClassName(self),
                (long)bitten_cg_gstate_depth(c) - (long)depth);
    bitten_cg_restore_to_depth(c, depth); /* states the drawing saved and left */
    [NSGraphicsContext setCurrentContext:previous];
    [NSAppearance _bn_swapDrawingAppearance:drawingBefore];
    [self _bn_drawSurfaceIn:c flipped:flipped]; /* its OpenGL context's last frame */
    if (layer) {
        depth = bitten_cg_gstate_depth(c);
        bn_layer_sublayers(layer, c, flipped);
        bitten_cg_restore_to_depth(c, depth);
    }
    if (![self _bn_drawsOwnSubviews]) {
        double k0 = profiling ? now_ms() : 0;
        for (NSView *v in self.subviews) [v _bn_drawIn:c parentFlipped:flipped];
        if (profiling) kids = now_ms() - k0;
    }
    if (layer) {
        CGContextRestoreGState(c); /* the corner clip */
        bn_layer_border(layer, c, b);
    }
    if (group) CGContextEndTransparencyLayer(c);
    CGContextRestoreGState(c);
    bn_visible = savedVisible;
    self.needsDisplay = NO;
    if (profiling) profile_add(self, now_ms() - t0 - kids);
}
@end
