/* What an NSView is told about itself (its alpha, tool tip, identifier, filters
 * and so on), kept as associated values, and hooks for subclasses. */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#import "AppKitAssociated.h"

static const char k_alpha, k_tooltip, k_identifier, k_shadow, k_postsFrame, k_postsBounds,
    k_clips, k_compositing, k_contentFilters, k_backgroundFilters, k_dragTypes, k_tag,
    k_additionalInsets;

@implementation NSView (BittenViewSettings)
- (CGFloat)alphaValue {
    NSNumber *n = assoc(self, &k_alpha);
    return n ? n.doubleValue : 1;
}
- (void)setAlphaValue:(CGFloat)a {
    const char *debug_class = getenv("BITTEN_FRAME_DEBUG");
    if (debug_class && strstr(object_getClassName(self), debug_class))
        fprintf(stderr, "bitten: %s alpha %g\n", object_getClassName(self), a);
    set_assoc(self, &k_alpha, @(a));
    self.needsDisplay = YES;
}
- (NSString *)toolTip { return assoc(self, &k_tooltip); }
- (void)setToolTip:(NSString *)t { set_assoc(self, &k_tooltip, [t copy]); }
- (NSUserInterfaceItemIdentifier)identifier { return assoc(self, &k_identifier); }
- (void)setIdentifier:(NSUserInterfaceItemIdentifier)i { set_assoc(self, &k_identifier, [i copy]); }
/* The layer's, when there is one that has a shadow. */
- (NSShadow *)shadow {
    CALayer *layer = self.layer;
    CGColorRef color = layer.shadowOpacity > 0 ? layer.shadowColor : NULL;
    if (!color) return layer ? nil : assoc(self, &k_shadow);
    NSShadow *s = [NSShadow new];
    s.shadowColor = [NSColor colorWithCGColor:color];
    s.shadowColor = [s.shadowColor colorWithAlphaComponent:s.shadowColor.alphaComponent * layer.shadowOpacity];
    s.shadowOffset = layer.shadowOffset;
    s.shadowBlurRadius = layer.shadowRadius;
    return s;
}
- (void)setShadow:(NSShadow *)s {
    set_assoc(self, &k_shadow, [s copy]);
    [self _bn_giveLayerShadow];
    if (s) return;
    self.layer.shadowOpacity = 0;
    self.needsDisplay = YES;
}
/* A shadow set before the view had its layer reaches the layer with it. */
- (void)_bn_giveLayerShadow {
    CALayer *layer = self.layer;
    NSShadow *s = assoc(self, &k_shadow);
    if (!layer || !s) return;
    self.needsDisplay = YES;
    layer.shadowOpacity = 1;
    layer.shadowColor = s.shadowColor.CGColor;
    layer.shadowOffset = s.shadowOffset;
    layer.shadowRadius = s.shadowBlurRadius;
}
- (NSEdgeInsets)additionalSafeAreaInsets {
    NSValue *v = assoc(self, &k_additionalInsets);
    return v ? v.edgeInsetsValue : NSEdgeInsetsZero;
}
- (void)setAdditionalSafeAreaInsets:(NSEdgeInsets)e { set_assoc(self, &k_additionalInsets, [NSValue valueWithEdgeInsets:e]); }
- (NSEdgeInsets)safeAreaInsets { return self.additionalSafeAreaInsets; }
- (NSRect)safeAreaRect {
    NSEdgeInsets e = self.safeAreaInsets;
    NSRect b = self.bounds;
    return NSMakeRect(b.origin.x + e.left, b.origin.y + e.bottom, b.size.width - e.left - e.right,
                      b.size.height - e.top - e.bottom);
}
- (BOOL)postsFrameChangedNotifications {
    NSNumber *n = assoc(self, &k_postsFrame);
    return n ? n.boolValue : YES;
}
- (void)setPostsFrameChangedNotifications:(BOOL)b { set_assoc(self, &k_postsFrame, @(b)); }
- (BOOL)postsBoundsChangedNotifications {
    NSNumber *n = assoc(self, &k_postsBounds);
    return n ? n.boolValue : YES;
}
- (void)setPostsBoundsChangedNotifications:(BOOL)b { set_assoc(self, &k_postsBounds, @(b)); }
- (BOOL)clipsToBounds { return [assoc(self, &k_clips) boolValue]; }
- (void)setClipsToBounds:(BOOL)b { set_assoc(self, &k_clips, @(b)); }
- (id)compositingFilter { return assoc(self, &k_compositing); }
- (void)setCompositingFilter:(id)f { set_assoc(self, &k_compositing, f); }
- (NSArray *)contentFilters { return assoc(self, &k_contentFilters) ?: @[]; }
- (void)setContentFilters:(NSArray *)f { set_assoc(self, &k_contentFilters, [f copy]); }
- (NSArray *)backgroundFilters { return assoc(self, &k_backgroundFilters) ?: @[]; }
- (void)setBackgroundFilters:(NSArray *)f { set_assoc(self, &k_backgroundFilters, [f copy]); }
- (void)registerForDraggedTypes:(NSArray<NSPasteboardType> *)types { set_assoc(self, &k_dragTypes, [types copy]); }
- (void)unregisterDraggedTypes { set_assoc(self, &k_dragTypes, nil); }
- (NSArray<NSPasteboardType> *)registeredDraggedTypes { return assoc(self, &k_dragTypes) ?: @[]; }
- (NSScrollView *)enclosingScrollView {
    for (NSView *v = self.superview; v; v = v.superview)
        if ([v isKindOfClass:[NSScrollView class]]) return (NSScrollView *)v;
    return nil;
}
- (BOOL)isDescendantOf:(NSView *)view {
    for (NSView *v = self; v; v = v.superview)
        if (v == view) return YES;
    return NO;
}
- (BOOL)isHiddenOrHasHiddenAncestor {
    for (NSView *v = self; v; v = v.superview)
        if (v.isHidden) return YES;
    return NO;
}
- (NSInteger)tag { return [assoc(self, &k_tag) integerValue]; }
- (NSView *)viewWithTag:(NSInteger)tag {
    if (self.tag == tag) return self;
    for (NSView *v in self.subviews) {
        NSView *f = [v viewWithTag:tag];
        if (f) return f;
    }
    return nil;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return NO; }
- (BOOL)wantsDefaultClipping { return YES; }
- (BOOL)inLiveResize { return self.window.inLiveResize; }
- (void)viewDidChangeBackingProperties {}
- (BOOL)wantsRestingTouches { return NO; }
- (void)setWantsRestingTouches:(BOOL)b {}
- (BOOL)lockFocusIfCanDraw { return NO; }
- (void)scrollRect:(NSRect)r by:(NSSize)delta { [self setNeedsDisplayInRect:NSUnionRect(r, NSOffsetRect(r, delta.width, delta.height))]; }
- (void)scrollClipView:(NSClipView *)clip toPoint:(NSPoint)p { [clip scrollToPoint:p]; }
- (BOOL)shouldDelayWindowOrderingForEvent:(NSEvent *)event { return NO; }
/* The PostScript graphics states views once had. */
- (void)allocateGState {}
- (void)releaseGState {}
- (NSInteger)gState { return 0; }
- (void)setUpGState {}
- (void)renewGState {}
ASSOC_NUMBER(NSUInteger, allowedTouchTypes, setAllowedTouchTypes, 0, unsignedIntegerValue)
- (void)removeFromSuperviewWithoutNeedingDisplay { [self removeFromSuperview]; }
- (void)displayRectIgnoringOpacity:(NSRect)rect inContext:(NSGraphicsContext *)context {
    if (!context) return;
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:context];
    [self drawRect:rect];
    [NSGraphicsContext restoreGraphicsState];
}
- (void)dragImage:(NSImage *)image at:(NSPoint)at offset:(NSSize)offset event:(NSEvent *)event
       pasteboard:(NSPasteboard *)pasteboard source:(id)source slideBack:(BOOL)slideBack {
    NSMutableArray *items = [NSMutableArray array];
    for (NSPasteboardItem *from in pasteboard.pasteboardItems) {
        NSPasteboardItem *copy = [NSPasteboardItem new];
        for (NSPasteboardType type in from.types) {
            NSData *data = [from dataForType:type];
            if (data) [copy setData:data forType:type];
        }
        NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:(id)copy];
        NSSize size = image ? image.size : NSMakeSize(1, 1);
        [item setDraggingFrame:NSMakeRect(at.x, at.y, size.width, size.height) contents:items.count ? nil : image];
        [items addObject:item];
    }
    if (items.count) [self beginDraggingSessionWithItems:items event:event source:source];
}
- (BOOL)acceptsTouchEvents { return [assoc(self, @selector(acceptsTouchEvents)) boolValue]; }
- (void)setAcceptsTouchEvents:(BOOL)accepts { set_assoc(self, @selector(acceptsTouchEvents), @(accepts)); }
- (BOOL)mouse:(NSPoint)point inRect:(NSRect)rect { return NSMouseInRect(point, rect, self.isFlipped); }
- (BOOL)autoresizesSubviews {
    NSNumber *n = objc_getAssociatedObject(self, @selector(autoresizesSubviews));
    return n ? n.boolValue : YES;
}
- (void)setAutoresizesSubviews:(BOOL)b {
    objc_setAssociatedObject(self, @selector(autoresizesSubviews), @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (void)viewDidHide {}
- (void)viewDidUnhide {}
- (void)viewWillStartLiveResize {}
- (void)viewDidEndLiveResize {}
- (NSMenu *)menuForEvent:(NSEvent *)event { return self.menu; }
- (NSMenuItem *)enclosingMenuItem { return nil; }
- (BOOL)autoscroll:(NSEvent *)event { return NO; }
- (void)quickLookWithEvent:(NSEvent *)event {}
- (void)prepareForReuse {}
- (NSUserInterfaceLayoutDirection)userInterfaceLayoutDirection {
    NSNumber *n = objc_getAssociatedObject(self, @selector(userInterfaceLayoutDirection));
    return n ? (NSUserInterfaceLayoutDirection)n.integerValue : NSUserInterfaceLayoutDirectionLeftToRight;
}
- (void)setUserInterfaceLayoutDirection:(NSUserInterfaceLayoutDirection)d {
    objc_setAssociatedObject(self, @selector(userInterfaceLayoutDirection), @(d), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (BOOL)isOpaque { return NO; }
- (NSView *)opaqueAncestor {
    for (NSView *v = self; v; v = v.superview)
        if (v.isOpaque || !v.superview) return v;
    return self;
}
- (void)viewWillDraw {
    for (NSView *v in self.subviews)
        if (!v.isHidden) [v viewWillDraw];
}

- (void)reflectScrolledClipView:(NSClipView *)clip {}
- (NSRect)rectForSmartMagnificationAtPoint:(NSPoint)p inRect:(NSRect)visible { return NSZeroRect; }
- (BOOL)needsPanelToBecomeKey { return NO; }
- (id)pressureConfiguration { return objc_getAssociatedObject(self, @selector(pressureConfiguration)); }
- (void)setPressureConfiguration:(id)c { objc_setAssociatedObject(self, @selector(pressureConfiguration), c, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)enterFullScreenMode:(NSScreen *)screen withOptions:(NSDictionary *)options { return NO; }
- (void)exitFullScreenModeWithOptions:(NSDictionary *)options {}
- (BOOL)isInFullScreenMode { return NO; }
- (BOOL)dragFile:(NSString *)path fromRect:(NSRect)r slideBack:(BOOL)slide event:(NSEvent *)event { return NO; }
- (BOOL)dragPromisedFilesOfTypes:(NSArray *)types fromRect:(NSRect)r source:(id)source slideBack:(BOOL)slide event:(NSEvent *)event {
    return NO;
}
@end
