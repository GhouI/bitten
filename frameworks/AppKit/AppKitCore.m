/* AppKit: the application, responders, views, windows, events, colours,
 * fonts, screens and menus. Drawing and the window server come in separately
 * (CoreGraphics, the display); this file keeps the object model and the
 * application life cycle. */
#include <malloc/malloc.h>
#import <AppKit/AppKit.h>
#import "AppKitFieldEditor.h"
#import "AppKitNibCoder.h"
#import <objc/runtime.h>
#import <objc/message.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

void bn_debug_callers(void);
void bn_view_visibility(NSView *view, BOOL visible); /* AppKitControllers.m */
void bn_tree_visibility(NSView *root, BOOL visible);
@interface NSWindow (BittenAppearanceChange)
- (void)_bn_appearanceChanged; /* AppKitAppearance.m */
- (NSArray<NSView *> *)_bn_viewsFollowingAppearance;
@end
@interface NSView (BittenContentsDiff)
- (BOOL)_bn_contentsChange:(NSRect *)changed; /* AppKitDrawing.m */
@end
@interface NSWindow (BittenPartialDisplay)
- (void)_bn_invalidateRect:(NSRect)r;
- (void)_bn_scheduleDisplay;
@end
@interface NSView (BittenTrackingState)
- (void)_bn_setTrackingAreasNeedUpdate; /* AppKitEvents.m */
@end

NSApplication *NSApp;

/* ---- NSResponder ---------------------------------------------------------- */

@implementation NSResponder
static char responder_menu_key;
- (NSMenu *)menu { return objc_getAssociatedObject(self, &responder_menu_key); }
- (void)setMenu:(NSMenu *)menu {
    objc_setAssociatedObject(self, &responder_menu_key, menu, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)encodeWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) return;
    NSMenu *m = self.menu;
    if (m) [coder encodeObject:m forKey:@"NSMenu"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init]) && coder.allowsKeyedCoding) {
        id m = [coder containsValueForKey:@"NSMenu"] ? [coder decodeObjectForKey:@"NSMenu"] : nil;
        if ([m isKindOfClass:[NSMenu class]]) self.menu = m;
    }
    return self;
}
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)becomeFirstResponder { return YES; }
- (BOOL)resignFirstResponder { return YES; }
/* Unhandled events travel up the responder chain. */
- (void)mouseDown:(NSEvent *)event { [self.nextResponder mouseDown:event]; }
- (void)mouseUp:(NSEvent *)event { [self.nextResponder mouseUp:event]; }
- (void)mouseDragged:(NSEvent *)event { [self.nextResponder mouseDragged:event]; }
- (void)mouseMoved:(NSEvent *)event { [self.nextResponder mouseMoved:event]; }
- (void)rightMouseDown:(NSEvent *)event { [self.nextResponder rightMouseDown:event]; }
- (void)scrollWheel:(NSEvent *)event { [self.nextResponder scrollWheel:event]; }
- (void)keyDown:(NSEvent *)event { [self.nextResponder keyDown:event]; }
- (void)keyUp:(NSEvent *)event { [self.nextResponder keyUp:event]; }
- (void)flagsChanged:(NSEvent *)event { [self.nextResponder flagsChanged:event]; }
@end

/* ---- NSView ------------------------------------------------------------------ */

@interface NSView (BittenForgetWindow)
- (void)_bn_forgetWindow:(NSWindow *)w;
@end
void bn_layout_view_freed(NSView *v);
/* Counts changes to any view's subviews: a caller that checked an order
 * can tell nothing has moved since (SwiftUI hosts ordering their AppKit
 * views on every layout). */
static unsigned long subviews_generation;
unsigned long bn_subviews_generation(void) { return __atomic_load_n(&subviews_generation, __ATOMIC_RELAXED); }
static void subviews_changed(void) { __atomic_add_fetch(&subviews_generation, 1, __ATOMIC_RELAXED); }
@implementation NSView
@dynamic autoresizesSubviews; /* AppKitCompat.m */
/* A window or superview going away leaves its views without one (they
 * don't own it, and may outlive it). */
- (void)_bn_forgetWindow:(NSWindow *)w {
    if (_window != w) return;
    /* the window is going (its -dealloc): no view may reach it any more,
     * so it is forgotten before the views are told they left it */
    _window = nil;
    [self viewWillMoveToWindow:nil];
    for (NSView *s in [_subviews copy]) [s _bn_forgetWindow:w];
    [self viewDidMoveToWindow];
}
- (void)dealloc {
    bn_layout_view_freed(self);
    for (NSView *s in _subviews)
        if (s->_superview == self) s->_superview = nil;
}
- (instancetype)init { return [self initWithFrame:NSZeroRect]; }
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super init])) {
        _frame = frame;
        _bounds = NSMakeRect(0, 0, frame.size.width, frame.size.height);
        _subviews = [NSMutableArray array];
        _needsDisplay = YES;
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    [coder encodeObject:NSStringFromRect(_frame) forKey:@"NSFrame"];
    if (!NSEqualRects(_bounds, NSMakeRect(0, 0, _frame.size.width, _frame.size.height)))
        [coder encodeObject:NSStringFromRect(_bounds) forKey:@"NSBounds"];
    [coder encodeBool:_hidden forKey:@"NSHidden"];
    [coder encodeInteger:(NSInteger)_autoresizingMask forKey:@"NSAutoresizingMask"];
    if (_subviews.count) [coder encodeObject:[_subviews copy] forKey:@"NSSubviews"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSRect fr = NSZeroRect;
    if (coder.allowsKeyedCoding) {
        id f = [coder decodeObjectForKey:@"NSFrame"], size = f ? nil : [coder decodeObjectForKey:@"NSFrameSize"];
        if ([f isKindOfClass:[NSString class]]) fr = NSRectFromString(f);
        else if ([size isKindOfClass:[NSString class]]) fr.size = NSSizeFromString(size);
    }
    if (!(self = bn_framework_init_frame(self, fr))) return nil;
    if (!coder.allowsKeyedCoding) return self;
    if ([coder containsValueForKey:@"NSMenu"]) {
        id m = [coder decodeObjectForKey:@"NSMenu"];
        if ([m isKindOfClass:[NSMenu class]]) self.menu = m;
    }
    bn_nib_decode_view(self, coder);
    return self;
}
- (NSRect)frame { return _frame; }
/* As in AppKit, setFrame: goes through setFrameOrigin: and setFrameSize:,
 * which subclasses override (calling super). */
- (void)setFrame:(NSRect)frame {
    if (!NSEqualPoints(frame.origin, _frame.origin)) [self setFrameOrigin:frame.origin];
    if (!NSEqualSizes(frame.size, _frame.size)) [self setFrameSize:frame.size];
}
- (void)setFrameOrigin:(NSPoint)origin {
    static const char *debug_class;
    static int inited;
    if (!inited) { debug_class = getenv("BITTEN_FRAME_DEBUG"); inited = 1; }
    if (debug_class && strstr(object_getClassName(self), debug_class)) {
        fprintf(stderr, "bitten: %s origin %s -> %s from", object_getClassName(self),
                NSStringFromPoint(_frame.origin).UTF8String, NSStringFromPoint(origin).UTF8String);
        bn_debug_callers();
    }
    BOOL moved = !NSEqualPoints(origin, _frame.origin);
    if (moved) [self _bn_invalidateOwnArea];   /* where it was */
    _frame.origin = origin;
    _needsDisplay = YES;
    if (moved) [self _bn_invalidateOwnArea];   /* where it is */
    [self _bn_syncLayerGeometry];
}
/* A backing layer has the view's geometry: its bounds are the view's
 * bounds and its frame, in the superview's coordinates, the view's frame. */
- (void)_bn_syncLayerGeometry {
    id l = self.layer;
    if (!l) return;
    [l setValue:[NSValue valueWithRect:_bounds] forKey:@"bounds"];
    NSPoint anchor = [[l valueForKey:@"anchorPoint"] pointValue];
    [l setValue:[NSValue valueWithPoint:NSMakePoint(_frame.origin.x + anchor.x * _frame.size.width,
                                                    _frame.origin.y + anchor.y * _frame.size.height)]
         forKey:@"position"];
}
- (void)setFrameSize:(NSSize)size {
    NSSize old = _frame.size;
    BOOL changed = !NSEqualSizes(old, size);
    if (changed) [self _bn_invalidateOwnArea];
    _frame.size = size;
    _bounds.size = size;
    _needsDisplay = YES;
    if (changed) [self _bn_invalidateOwnArea];
    [self _bn_syncLayerGeometry];
    if (!NSEqualSizes(old, size)) [self _bn_setTrackingAreasNeedUpdate];
    if (!NSEqualSizes(old, size) && self.autoresizesSubviews) [self resizeSubviewsWithOldSize:old];
}

/* Autoresizing: each subview's autoresizing mask says which of its left
 * margin, width and right margin (and bottom margin, height, top margin)
 * absorb a change in its superview's size. The change is shared among the
 * flexible parts in proportion to their current lengths (equally when they
 * are all zero). Views laid out by constraints are left alone. */
- (void)resizeSubviewsWithOldSize:(NSSize)oldSize {
    for (NSView *v in [_subviews copy])
        if (v.translatesAutoresizingMaskIntoConstraints) [v resizeWithOldSuperviewSize:oldSize];
}

static void bn_autoresize_axis(CGFloat delta, BOOL flexLo, BOOL flexLen, BOOL flexHi, CGFloat lo, CGFloat len, CGFloat hi,
                               CGFloat *origin, CGFloat *length) {
    int n = flexLo + flexLen + flexHi;
    if (n == 0 || delta == 0) return;
    CGFloat total = (flexLo ? MAX(lo, 0) : 0) + (flexLen ? MAX(len, 0) : 0) + (flexHi ? MAX(hi, 0) : 0);
    CGFloat dLo = 0, dLen = 0;
    if (total > 0) {
        if (flexLo) dLo = delta * MAX(lo, 0) / total;
        if (flexLen) dLen = delta * MAX(len, 0) / total;
    } else {
        if (flexLo) dLo = delta / n;
        if (flexLen) dLen = delta / n;
    }
    *origin += dLo;
    *length = MAX(0, *length + dLen);
}

- (void)resizeWithOldSuperviewSize:(NSSize)oldSize {
    NSAutoresizingMaskOptions m = _autoresizingMask;
    if (m == NSViewNotSizable || !_superview) return;
    NSSize now = _superview.bounds.size;
    NSRect f = _frame;
    bn_autoresize_axis(now.width - oldSize.width, (m & NSViewMinXMargin) != 0, (m & NSViewWidthSizable) != 0,
                       (m & NSViewMaxXMargin) != 0, f.origin.x, f.size.width, oldSize.width - NSMaxX(f), &f.origin.x,
                       &f.size.width);
    bn_autoresize_axis(now.height - oldSize.height, (m & NSViewMinYMargin) != 0, (m & NSViewHeightSizable) != 0,
                       (m & NSViewMaxYMargin) != 0, f.origin.y, f.size.height, oldSize.height - NSMaxY(f), &f.origin.y,
                       &f.size.height);
    if (!NSEqualRects(f, _frame)) [self setFrame:f];
}
- (NSRect)bounds { return _bounds; }
- (void)setBounds:(NSRect)bounds {
    _bounds = bounds;
    [self _bn_syncLayerGeometry];
}
- (void)setBoundsOrigin:(NSPoint)origin {
    _bounds.origin = origin;
    _needsDisplay = YES;
    [self _bn_syncLayerGeometry];
}
- (void)setBoundsSize:(NSSize)size {
    _bounds.size = size;
    _needsDisplay = YES;
    [self _bn_syncLayerGeometry];
}
/* The subviews array is replaced, never changed in place, once handed out:
 * a mutation works on a fresh copy, so reading needs no copy (it is read
 * for every view on every layout and drawing pass). */
- (NSArray *)subviews { return _subviews; }
- (NSView *)superview { return _superview; }
- (NSWindow *)window { return _window; }
- (BOOL)needsDisplay { return _needsDisplay; }
- (void)setNeedsDisplay:(BOOL)flag {
    _needsDisplay = flag;
    if (!flag) return;
    /* New layer contents redraw only where their pixels changed. */
    NSRect changed;
    if (_window && [self _bn_contentsChange:&changed]) {
        if (!NSIsEmptyRect(changed)) [_window _bn_invalidateRect:changed];
        for (NSView *v = _superview; v; v = v->_superview) v->_needsDisplay = YES;
        return;
    }
    /* A view in a window repaints its own area (with a margin for what a
     * layer draws just outside: shadows, borders), not the whole window. */
    if (_superview && _window) {
        for (NSView *v = _superview; v; v = v->_superview) v->_needsDisplay = YES;
        [self _bn_invalidateOwnArea];
        return;
    }
    if (_superview) _superview.needsDisplay = YES;
    /* (a view out of the tree but still naming a window isn't drawn) */
    else if (_window && (_window.contentView == self || self == [_window _bn_frameView])) [_window _bn_scheduleDisplay];
}
- (void)_bn_invalidateOwnArea {
    if (!_window || !_superview) return;
    [_window _bn_invalidateRect:[self convertRect:NSInsetRect(self.bounds, -12, -12) toView:nil]];
}
- (void)setNeedsDisplayInRect:(NSRect)rect {
    if (_superview && _window && !NSIsEmptyRect(rect)) {
        _needsDisplay = YES;
        for (NSView *v = _superview; v; v = v->_superview) v->_needsDisplay = YES;
        [_window _bn_invalidateRect:[self convertRect:NSInsetRect(rect, -2, -2) toView:nil]];
        return;
    }
    self.needsDisplay = YES;
}
- (BOOL)isHidden { return _hidden; }
/* As in AppKit: a view that becomes hidden or shown (itself or by an
 * ancestor) hears viewDidHide / viewDidUnhide, with its subviews that
 * aren't hidden themselves. */
static void bn_tell_hidden(NSView *v, BOOL hidden) {
    if (hidden) [v viewDidHide];
    else [v viewDidUnhide];
    for (NSView *s in v->_subviews)
        if (!s->_hidden) bn_tell_hidden(s, hidden);
}
- (void)setHidden:(BOOL)hidden {
    if (_hidden == hidden) return;
    BOOL ancestorHidden = NO;
    for (NSView *v = _superview; v; v = v->_superview)
        if (v->_hidden) { ancestorHidden = YES; break; }
    _hidden = hidden;
    if (ancestorHidden) return;
    bn_tell_hidden(self, hidden);
    /* where it is shows something else now */
    if (_superview) [_superview setNeedsDisplayInRect:self.frame];
    if (!hidden) self.needsDisplay = YES;
}
- (BOOL)wantsLayer { return _wantsLayer; }
- (void)setWantsLayer:(BOOL)flag {
    _wantsLayer = flag;
    if (flag && !self.layer) self.layer = [self makeBackingLayer];
}
/* Backing layers come from QuartzCore, looked up at run time so AppKit
 * does not link it. */
- (CALayer *)makeBackingLayer {
    Class cls = objc_getClass("CALayer");
    id l = cls ? [cls new] : nil;
    if (l) {
        [l setValue:@(self.window ? self.window.backingScaleFactor : 1.0) forKey:@"contentsScale"];
    }
    return l;
}
- (CALayer *)layer { return objc_getAssociatedObject(self, @selector(layer)); }
- (void)setLayer:(CALayer *)layer {
    objc_setAssociatedObject(self, @selector(layer), layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (layer) [(id)layer setValue:self forKey:@"delegate"];
    [self _bn_syncLayerGeometry];
}
- (BOOL)wantsUpdateLayer { return NO; }
- (void)updateLayer {}
- (NSViewLayerContentsRedrawPolicy)layerContentsRedrawPolicy {
    return [objc_getAssociatedObject(self, @selector(layerContentsRedrawPolicy)) integerValue];
}
- (void)setLayerContentsRedrawPolicy:(NSViewLayerContentsRedrawPolicy)p {
    objc_setAssociatedObject(self, @selector(layerContentsRedrawPolicy), @(p), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSViewLayerContentsPlacement)layerContentsPlacement {
    return [objc_getAssociatedObject(self, @selector(layerContentsPlacement)) integerValue];
}
- (void)setLayerContentsPlacement:(NSViewLayerContentsPlacement)p {
    objc_setAssociatedObject(self, @selector(layerContentsPlacement), @(p), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (BOOL)canDrawSubviewsIntoLayer { return NO; }
- (void)setCanDrawSubviewsIntoLayer:(BOOL)flag {}
- (BOOL)canDrawConcurrently { return NO; }
- (void)setCanDrawConcurrently:(BOOL)flag {}
- (NSAutoresizingMaskOptions)autoresizingMask { return _autoresizingMask; }
- (void)setAutoresizingMask:(NSAutoresizingMaskOptions)m { _autoresizingMask = m; }
- (BOOL)isFlipped { return NO; }

- (void)_setWindow:(NSWindow *)window {
    if (window == _window) return;
    /* The first responder leaving its window hands first responder status
     * to the window itself, as on macOS: the view is asked to resign, and
     * goes either way (it can't stay first responder of a window it left). */
    if (_window && _window.firstResponder == self && ![_window makeFirstResponder:nil])
        [_window _bn_dropFirstResponder];
    [self viewWillMoveToWindow:window];
    BOOL was = _window.isVisible;
    _window = window;
    static const char *methods_of;
    static int methods_inited;
    if (!methods_inited) { methods_of = getenv("BITTEN_METHODS"); methods_inited = 1; }
    if (window && methods_of && strstr(object_getClassName(self), methods_of)) {
        unsigned n = 0;
        Method *ms = class_copyMethodList(object_getClass(self), &n);
        fprintf(stderr, "bitten: %s methods:", object_getClassName(self));
        for (unsigned i = 0; i < n; i++)
            fprintf(stderr, " %s@%p", sel_getName(method_getName(ms[i])), (void *)method_getImplementation(ms[i]));
        fprintf(stderr, "\n");
        free(ms);
        void (^ivars)(const char *) = ^(const char *when) {
            unsigned ni = 0;
            Ivar *iv = class_copyIvarList(object_getClass(self), &ni);
            fprintf(stderr, "bitten: %s ivars %s:", object_getClassName(self), when);
            for (unsigned i = 0; i < ni; i++)
                fprintf(stderr, " %s@%td=%02x", ivar_getName(iv[i]), ivar_getOffset(iv[i]),
                        ((const unsigned char *)(__bridge void *)self)[ivar_getOffset(iv[i])]);
            fprintf(stderr, "\n");
            free(iv);
        };
        ivars("joining");
        dispatch_async(dispatch_get_main_queue(), ^{ ivars("a turn later"); });
    }
    /* a controller's view appears with a visible window, and goes with it */
    if (window.isVisible != was) bn_view_visibility(self, window.isVisible);
    for (NSView *v in _subviews) [v _setWindow:window];
    if (window) [self _bn_setTrackingAreasNeedUpdate];
    [self viewDidMoveToWindow];
}
/* Makes a view already among the subviews one of this view's, told so. */
- (void)_bn_takeSubview:(NSView *)view {
    [view viewWillMoveToSuperview:self];
    view->_superview = self;
    view.nextResponder = self;
    [view _setWindow:_window];
    [view viewDidMoveToSuperview];
    [self didAddSubview:view];
}
- (void)addSubview:(NSView *)view {
    if (!view) return;
    [view removeFromSuperview];
    subviews_changed();
    _subviews = [_subviews mutableCopy];
    [_subviews addObject:view];
    [self _bn_takeSubview:view];
    self.needsDisplay = YES;
}
- (void)addSubview:(NSView *)view positioned:(NSWindowOrderingMode)place relativeTo:(NSView *)other {
    if (!view) return;
    [view removeFromSuperview];
    NSUInteger i = other ? [_subviews indexOfObjectIdenticalTo:other] : NSNotFound;
    if (i == NSNotFound) i = place == NSWindowBelow ? 0 : _subviews.count;
    else if (place == NSWindowAbove) i++;
    subviews_changed();
    _subviews = [_subviews mutableCopy];
    [_subviews insertObject:view atIndex:i];
    [self _bn_takeSubview:view];
    self.needsDisplay = YES;
}
- (void)replaceSubview:(NSView *)old with:(NSView *)replacement {
    NSUInteger i = [_subviews indexOfObjectIdenticalTo:old];
    if (i == NSNotFound) return;
    [old removeFromSuperview];
    if (!replacement) return;
    [replacement removeFromSuperview];
    subviews_changed();
    _subviews = [_subviews mutableCopy];
    [_subviews insertObject:replacement atIndex:MIN(i, _subviews.count)];
    [self _bn_takeSubview:replacement];
    self.needsDisplay = YES;
}
- (void)setSubviews:(NSArray<NSView *> *)views {
    /* which of the current subviews stay: by identity, in one pass (a
     * search of the new list for each was quadratic, and SwiftUI hosts
     * reorder their AppKit views this way as they lay out) */
    CFMutableSetRef keep = CFSetCreateMutable(NULL, (CFIndex)views.count, NULL);
    for (NSView *v in views) CFSetAddValue(keep, (__bridge void *)v);
    for (NSView *v in [_subviews copy])
        if (!CFSetContainsValue(keep, (__bridge void *)v)) [v removeFromSuperview];
    CFRelease(keep);
    subviews_changed();
    _subviews = [NSMutableArray array];
    for (NSView *v in views) {
        if (v->_superview && v->_superview != self) [v removeFromSuperview];
        [_subviews addObject:v];
        if (v->_superview != self) [self _bn_takeSubview:v];
    }
    self.needsDisplay = YES;
}
- (void)sortSubviewsUsingFunction:(NSComparisonResult (*)(id, id, void *))compare context:(void *)context {
    subviews_changed();
    _subviews = [_subviews mutableCopy];
    [_subviews sortUsingComparator:^NSComparisonResult(id a, id b) { return compare(a, b, context); }];
    self.needsDisplay = YES;
}
- (NSView *)ancestorSharedWithView:(NSView *)other {
    for (NSView *a = self; a; a = a->_superview)
        for (NSView *b = other; b; b = b->_superview)
            if (a == b) return a;
    return nil;
}
- (void)removeFromSuperview {
    NSView *s = _superview;
    if (!s) return;
    [s willRemoveSubview:self];
    [self viewWillMoveToSuperview:nil];
    NSMutableArray *rest = [s->_subviews mutableCopy];
    [rest removeObjectIdenticalTo:self];
    subviews_changed();
    s->_subviews = rest;
    _superview = nil;
    [self _setWindow:nil];
    [self viewDidMoveToSuperview];
    s.needsDisplay = YES;
}
/* Views draw as part of their window (AppKitDrawing.m). */
- (void)display { [_window display]; }
- (void)drawRect:(NSRect)dirtyRect {}
- (void)layout {}
- (void)viewDidMoveToWindow {}
- (void)viewWillMoveToSuperview:(NSView *)superview {}
- (void)viewDidMoveToSuperview {}
- (void)didAddSubview:(NSView *)view {}
- (void)willRemoveSubview:(NSView *)view {}
- (void)viewWillMoveToWindow:(NSWindow *)window {}

/* Converts between this view's coordinates and another's (or the window's
 * when `view` is nil), walking up through frames. A frame is in its
 * superview's coordinates; when a view's flippedness differs from its
 * superview's (the window counts as unflipped), its y runs from the other
 * edge of its frame, as in drawing (AppKitDrawing.m). */
static BOOL super_flipped(NSView *v) { return v->_superview ? v->_superview.isFlipped : NO; }
- (NSPoint)_toSuperview:(NSPoint)p {
    NSPoint q;
    q.x = _frame.origin.x + (p.x - _bounds.origin.x);
    q.y = self.isFlipped == super_flipped(self) ? _frame.origin.y + (p.y - _bounds.origin.y)
                                                : _frame.origin.y + _frame.size.height - (p.y - _bounds.origin.y);
    return q;
}
- (NSPoint)_fromSuperview:(NSPoint)q {
    NSPoint p;
    p.x = q.x - _frame.origin.x + _bounds.origin.x;
    p.y = self.isFlipped == super_flipped(self) ? q.y - _frame.origin.y + _bounds.origin.y
                                                : _frame.origin.y + _frame.size.height - q.y + _bounds.origin.y;
    return p;
}
- (NSPoint)_toWindow:(NSPoint)p {
    for (NSView *v = self; v; v = v->_superview) p = [v _toSuperview:p];
    return p;
}
- (NSPoint)_fromWindow:(NSPoint)p {
    __unsafe_unretained NSView *stack[64];
    size_t n = 0, cap = 64;
    __unsafe_unretained NSView **chain = stack;
    for (NSView *v = self; v; v = v->_superview) {
        if (n == cap) {
            size_t nc = cap * 2;
            __unsafe_unretained NSView **tmp = (__unsafe_unretained NSView **)(
                chain == stack ? malloc(nc * sizeof *tmp) : realloc(chain, nc * sizeof *tmp));
            if (!tmp) break;
            if (chain == stack) memcpy(tmp, stack, n * sizeof *tmp);
            chain = tmp;
            cap = nc;
        }
        chain[n++] = v;
    }
    while (n > 0) p = [chain[--n] _fromSuperview:p];
    if (chain != stack) free(chain);
    return p;
}
- (NSPoint)convertPoint:(NSPoint)point fromView:(NSView *)view {
    NSPoint w = view ? [view _toWindow:point] : point;
    return [self _fromWindow:w];
}
- (NSPoint)convertPoint:(NSPoint)point toView:(NSView *)view {
    NSPoint w = [self _toWindow:point];
    return view ? [view _fromWindow:w] : w;
}
/* point is in the superview's coordinates, as in AppKit. */
- (NSView *)hitTest:(NSPoint)point {
    if (_hidden || !NSPointInRect(point, _frame)) return nil;
    NSPoint local = [self _fromSuperview:point];
    for (NSView *v in [_subviews reverseObjectEnumerator]) {
        NSView *hit = [v hitTest:local];
        if (hit) return hit;
    }
    return self;
}
@end

/* ---- NSControl --------------------------------------------------------------- */

@implementation NSControl {
    NSString *_stringValue;
    id _objectValue;                   /* what the string stands for, once known */
    NSFont *_font;
    BOOL _disabled;
    NSEventMask _actionMask;
    id _formatter;
    NSInteger _baseWritingDirection;
}
@synthesize target = _target, action = _action;
- (NSFormatter *)formatter { return _formatter; }
- (void)setFormatter:(NSFormatter *)f { _formatter = f; }
- (NSInteger)baseWritingDirection { return _baseWritingDirection; }
- (void)setBaseWritingDirection:(NSInteger)d { _baseWritingDirection = d; }
- (NSInteger)sendActionOn:(NSEventMask)mask {
    NSInteger prev = (NSInteger)_actionMask;
    _actionMask = mask;
    return prev;
}
- (NSEventMask)_bn_actionMask { return _actionMask; }
- (BOOL)isEnabled { return !_disabled; }
- (void)setEnabled:(BOOL)enabled {
    if (_disabled == !enabled) return;
    _disabled = !enabled;
    self.needsDisplay = YES;
}
- (NSString *)stringValue { return _stringValue ?: @""; }
- (void)setStringValue:(NSString *)s {
    _stringValue = [s copy];
    _objectValue = nil;
    self.needsDisplay = YES;
}
/* The value itself. A formatter makes the string shown for it, and reads
 * it back from a string. */
- (id)objectValue {
    NSString *s = self.stringValue;
    if (_objectValue) return _objectValue;
    id value = nil;
    if (_formatter && [_formatter respondsToSelector:@selector(getObjectValue:forString:errorDescription:)] &&
        [(NSObject *)_formatter getObjectValue:&value forString:s errorDescription:NULL] && value)
        return value;
    return s;
}
- (void)setObjectValue:(id)v {
    if ([v isKindOfClass:[NSAttributedString class]]) {
        self.attributedStringValue = v;
        return;
    }
    NSString *s = v && _formatter ? [(id)_formatter stringForObjectValue:v] : nil;
    if (!s) s = [v isKindOfClass:[NSString class]] ? v : [v description] ?: @"";
    self.stringValue = s;
    _objectValue = [v isKindOfClass:[NSString class]] ? nil
                 : [v respondsToSelector:@selector(copyWithZone:)] ? [v copy] : v;
}
- (void)_bn_storeObject:(id)object string:(NSString *)string {
    self.stringValue = string;
    _objectValue = [object isKindOfClass:[NSString class]] ? nil : object;
}
- (id)_bn_number {
    id v = self.objectValue;
    return [v respondsToSelector:@selector(doubleValue)] ? v : self.stringValue;
}
- (double)doubleValue { return [[self _bn_number] doubleValue]; }
- (void)setDoubleValue:(double)v { self.objectValue = @(v); }
- (float)floatValue { return [[self _bn_number] floatValue]; }
- (void)setFloatValue:(float)v { self.objectValue = @(v); }
- (NSInteger)integerValue { return [[self _bn_number] integerValue]; }
- (void)setIntegerValue:(NSInteger)v { self.objectValue = @(v); }
- (int)intValue { return [[self _bn_number] intValue]; }
- (void)setIntValue:(int)v { self.objectValue = @(v); }
- (void)takeStringValueFrom:(id)sender { self.stringValue = [sender stringValue]; }
- (void)takeObjectValueFrom:(id)sender { self.objectValue = [sender objectValue]; }
- (void)takeDoubleValueFrom:(id)sender { self.doubleValue = [sender doubleValue]; }
- (void)takeFloatValueFrom:(id)sender { self.doubleValue = [sender floatValue]; }
- (void)takeIntegerValueFrom:(id)sender { self.integerValue = [sender integerValue]; }
- (void)takeIntValueFrom:(id)sender { self.integerValue = [sender intValue]; }
- (NSFont *)font { return _font ?: [NSFont systemFontOfSize:[NSFont systemFontSize]]; }
- (void)setFont:(NSFont *)font { _font = font; }
@end

/* ---- NSWindow ---------------------------------------------------------------- */

static NSMutableArray<NSWindow *> *all_windows;
/* Debugging: the return addresses of the caller's frames, to the end of
 * the line (frames without frame pointers end the walk). */
__attribute__((noinline)) void bn_debug_callers(void) {
    void **fp = __builtin_frame_address(1);
    for (int i = 0; i < 10 && fp; i++) {
        fprintf(stderr, " %p", fp[1]);
        void **next = fp[0];
        if (next <= fp || (char *)next - (char *)fp > (1 << 20)) break;
        fp = next;
    }
    fprintf(stderr, "\n");
}

static NSUInteger next_window_number = 1;

/* The window's frame view, as AppKit's theme frame: the content view's
 * superview, as large as the window. Programs add views to it to draw over
 * the content (window.contentView.superview). */
@interface BNFrameView : NSView
@end
@implementation BNFrameView
@end

@implementation NSWindow {
    NSColor *_backgroundColor;
    BNFrameView *_frameView;
    BOOL _made; /* initWithContentRect:... is over */
}
@dynamic contentViewController; /* AppKitControllers.m */
- (NSView *)_bn_frameView { return _frameView; }
@synthesize delegate = _delegate;
- (void)dealloc {
    if (getenv("BITTEN_WINDOW_DEBUG")) fprintf(stderr, "bitten: window %s '%s' freed\n", object_getClassName(self), _title.UTF8String ?: "");
    /* Its views leave it, told so (viewWillMoveToWindow: nil, ...), as when
     * AppKit lets a window go: they drop what they set up for it (event
     * monitors, observers). */
    [self _bn_dropFirstResponder];
    [_frameView _bn_forgetWindow:self];
}
- (instancetype)initWithContentRect:(NSRect)rect styleMask:(NSWindowStyleMask)style
                            backing:(NSBackingStoreType)backing defer:(BOOL)flag {
    if (getenv("BITTEN_WINDOW_DEBUG")) {
        fprintf(stderr, "bitten: window created with content %s style %#lx from", NSStringFromRect(rect).UTF8String,
                (unsigned long)style);
        bn_debug_callers();
    }
    if ((self = [super init])) {
        _styleMask = style;
        /* Not the instance's own methods: subclasses that override them (Electron's)
         * use what they only set up when this returns. */
        _frame = [[self class] frameRectForContentRect:rect styleMask:style];
        _windowNumber = next_window_number++;
        _title = @"";
        _frameView = [[BNFrameView alloc] initWithFrame:NSMakeRect(0, 0, _frame.size.width, _frame.size.height)];
        _frameView.autoresizesSubviews = NO;   /* the window sizes the content view itself */
        [_frameView _setWindow:self];
        self.contentView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, rect.size.width, rect.size.height)];
        if (!all_windows) all_windows = [NSMutableArray array];
        [all_windows addObject:self];
        _made = YES;
    }
    return self;
}
- (instancetype)init {
    return [self initWithContentRect:NSMakeRect(0, 0, 480, 320) styleMask:NSWindowStyleMaskTitled
                             backing:NSBackingStoreBuffered defer:NO];
}
/* Title bars are drawn by the display, so the content fills the frame
 * except for a 28-point title bar on titled windows without a full-size
 * content view. */
static CGFloat bn_title_bar_height(NSWindowStyleMask style) {
    return ((style & NSWindowStyleMaskTitled) && !(style & NSWindowStyleMaskFullSizeContentView)) ? 28 : 0;
}
/* A window may say its content fills the frame (Electron's do, to hide the
 * title bar): then only the buttons lie over it. */
- (CGFloat)_titleBarHeight {
    CGFloat height = bn_title_bar_height(_styleMask);
    SEL content = @selector(contentRectForFrameRect:);
    if (!height || !_made || class_getMethodImplementation(object_getClass(self), content) == class_getMethodImplementation([NSWindow class], content)) return height;
    CGFloat above = NSMaxY(_frame) - NSMaxY([self contentRectForFrameRect:_frame]);
    return MAX(0, MIN(above, height));
}
+ (NSRect)frameRectForContentRect:(NSRect)r styleMask:(NSWindowStyleMask)style {
    r.size.height += bn_title_bar_height(style);
    return r;
}
+ (NSRect)contentRectForFrameRect:(NSRect)r styleMask:(NSWindowStyleMask)style {
    r.size.height -= bn_title_bar_height(style);
    return r;
}
/* A window's own content also leaves room for its toolbar, which stands
 * between the title bar and the content. What the display shows (below the
 * title bar it draws) is the client area: the toolbar and the content. */
- (NSRect)frameRectForContentRect:(NSRect)r {
    r.size.height += self._bn_toolbarHeight;
    return [[self class] frameRectForContentRect:r styleMask:_styleMask];
}
- (NSRect)contentRectForFrameRect:(NSRect)r {
    r = [[self class] contentRectForFrameRect:r styleMask:_styleMask];
    r.size.height = MAX(0, r.size.height - self._bn_toolbarHeight);
    return r;
}
- (NSRect)_bn_clientRect {
    NSRect r = _frame;
    r.size.height -= self._titleBarHeight;
    return r;
}
- (NSView *)contentView { return _contentView; }
- (void)setContentView:(NSView *)view {
    NSView *old = _contentView;
    _contentView = view;
    if (old.superview == _frameView) [old removeFromSuperview];
    [old _setWindow:nil];
    old.nextResponder = nil;
    if (view) {
        /* below anything else in the frame view: views added there draw over it */
        if (view.superview != _frameView) [_frameView addSubview:view positioned:NSWindowBelow relativeTo:nil];
        view.frame = [self _bn_contentViewFrame];
        view.nextResponder = self;
        [view _setWindow:self];
    }
}
- (NSString *)title { return _title; }
- (void)setTitle:(NSString *)t { _title = [t copy]; }
- (NSWindowStyleMask)styleMask { return _styleMask; }
- (void)setStyleMask:(NSWindowStyleMask)m {
    _styleMask = m;
    _frameView.frame = NSMakeRect(0, 0, _frame.size.width, _frame.size.height);
    _contentView.frame = [self _bn_contentViewFrame];
}
/* Where the content view goes: all the content rect, but below the title
 * bar's strip in a full-size-content window whose toolbar shows items
 * there (the area macOS keeps out of such content's safe area). */
- (NSRect)_bn_contentViewFrame {
    NSRect c = _made ? [self contentRectForFrameRect:_frame] : self._bn_clientRect;
    CGFloat strip = 0;
    if ((_styleMask & NSWindowStyleMaskTitled) && (_styleMask & NSWindowStyleMaskFullSizeContentView)) {
        NSToolbar *t = self.toolbar;
        if (t.isVisible && t.visibleItems.count) strip = 28;
    }
    return NSMakeRect(0, 0, c.size.width, MAX(0, c.size.height - strip));
}
- (NSRect)frame { return _frame; }
- (BOOL)isVisible { return _visible; }
- (BOOL)isKeyWindow { return _key; }
- (NSInteger)windowNumber { return (NSInteger)_windowNumber; }
- (NSColor *)backgroundColor { return _backgroundColor ?: [NSColor windowBackgroundColor]; }
- (void)setBackgroundColor:(NSColor *)c { _backgroundColor = c; }
- (void)_post:(NSNotificationName)name {
    [[NSNotificationCenter defaultCenter] postNotificationName:name object:self];
}
- (void)setFrame:(NSRect)frame display:(BOOL)flag {
    if (getenv("BITTEN_WINDOW_DEBUG")) {
        fprintf(stderr, "bitten: window %s frame %s -> %s from", object_getClassName(self), NSStringFromRect(_frame).UTF8String,
                NSStringFromRect(frame).UTF8String);
        bn_debug_callers();
    }
    BOOL resized = frame.size.width != _frame.size.width || frame.size.height != _frame.size.height;
    BOOL moved = !NSEqualPoints(frame.origin, _frame.origin);
    _frame = frame;
    NSRect c = [self contentRectForFrameRect:frame];
    _frameView.frame = NSMakeRect(0, 0, frame.size.width, frame.size.height);
    _contentView.frame = [self _bn_contentViewFrame];
    if (resized) {
        if ([_delegate respondsToSelector:@selector(windowDidResize:)])
            [_delegate windowDidResize:[NSNotification notificationWithName:NSWindowDidResizeNotification
                                                                     object:self userInfo:nil]];
        [self _post:NSWindowDidResizeNotification];
    }
    if (moved) [self _bn_tell:NSWindowDidMoveNotification delegate:@selector(windowDidMove:)];
    if (flag) [self display];
}
- (void)setContentSize:(NSSize)size {
    NSRect f = [self frameRectForContentRect:NSMakeRect(_frame.origin.x, _frame.origin.y, size.width, size.height)];
    [self setFrame:f display:YES];
}
- (void)center {
    NSRect s = [NSScreen mainScreen].visibleFrame;
    _frame.origin = NSMakePoint(s.origin.x + (s.size.width - _frame.size.width) / 2,
                                s.origin.y + (s.size.height - _frame.size.height) / 2);
}
- (void)orderFront:(id)sender {
    if (getenv("BITTEN_EVENT_DEBUG") && !_visible)
        fprintf(stderr, "bitten: window %s %s ordered front\n", object_getClassName(self), NSStringFromRect(_frame).UTF8String);
    BOOL was = _visible;
    _visible = YES;
    if (!was) bn_tree_visibility(_frameView, YES);
    [self display];
    [self _bn_orderFrontOnDisplay];
    if (was) return;
    static const char kShown;
    if (!objc_getAssociatedObject(self, &kShown)) {
        objc_setAssociatedObject(self, &kShown, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSView *first = self.firstResponder == self ? self.initialFirstResponder : nil;
        if (first) [self makeFirstResponder:first];
    }
    [self _bn_occlusionChanged];
}
- (void)makeKeyAndOrderFront:(id)sender {
    if (getenv("BITTEN_EVENT_DEBUG")) {
        fprintf(stderr, "bitten: window %s made key from", object_getClassName(self));
        bn_debug_callers();
    }
    [self orderFront:sender];
    [self _bn_becomeKey];
}
/* Key-window changes, as AppKit makes them: the window losing key status
 * hears resignKeyWindow, its delegate's windowDidResignKey: and the
 * notification, then the new one the same for becoming key. */
/* Tells the delegate (when it has `sel`) and posts `name`. */
- (void)_bn_tell:(NSNotificationName)name delegate:(SEL)sel {
    NSNotification *n = [NSNotification notificationWithName:name object:self userInfo:nil];
    if (sel && [_delegate respondsToSelector:sel]) ((void (*)(id, SEL, id))objc_msgSend)(_delegate, sel, n);
    [[NSNotificationCenter defaultCenter] postNotification:n];
}
/* The main window: the key window when it can be main; a panel made key
 * leaves the main window main (as in AppKit). */
static const char kMainKey;
- (BOOL)isMainWindow { return [objc_getAssociatedObject(self, &kMainKey) boolValue]; }
- (void)_bn_becomeMain {
    if (self.isMainWindow) return;
    for (NSWindow *w in [all_windows copy])
        if (w != self) [w _bn_resignMain];
    objc_setAssociatedObject(self, &kMainKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _bn_sendStyle]; /* its title-bar buttons light up */
    [self becomeMainWindow];
    [self _bn_tell:NSWindowDidBecomeMainNotification delegate:@selector(windowDidBecomeMain:)];
}
- (void)_bn_resignMain {
    if (!self.isMainWindow) return;
    objc_setAssociatedObject(self, &kMainKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _bn_sendStyle];
    [self resignMainWindow];
    [self _bn_tell:NSWindowDidResignMainNotification delegate:@selector(windowDidResignMain:)];
}
- (void)becomeMainWindow {}
- (void)resignMainWindow {}
- (void)makeMainWindow { if (self.canBecomeMainWindow && _visible) [self _bn_becomeMain]; }
/* Whether the window can be seen changed: its occlusion state did. */
- (void)_bn_occlusionChanged {
    [self _bn_tell:NSWindowDidChangeOcclusionStateNotification delegate:@selector(windowDidChangeOcclusionState:)];
}
- (void)_bn_resignKey {
    if (!_key) return;
    _key = NO;
    [self _bn_sendStyle];
    [self resignKeyWindow];
    NSNotification *n = [NSNotification notificationWithName:NSWindowDidResignKeyNotification object:self userInfo:nil];
    if ([_delegate respondsToSelector:@selector(windowDidResignKey:)]) [_delegate windowDidResignKey:n];
    [[NSNotificationCenter defaultCenter] postNotification:n];
}
- (void)_bn_becomeKey {
    if (_key) return;
    for (NSWindow *w in [all_windows copy])
        if (w != self) [w _bn_resignKey];
    _key = YES;
    [self _bn_sendStyle];
    [self becomeKeyWindow];
    NSNotification *n = [NSNotification notificationWithName:NSWindowDidBecomeKeyNotification object:self userInfo:nil];
    if ([_delegate respondsToSelector:@selector(windowDidBecomeKey:)]) [_delegate windowDidBecomeKey:n];
    [[NSNotificationCenter defaultCenter] postNotification:n];
    if (self.canBecomeMainWindow) [self _bn_becomeMain];
}
/* A key window that goes away passes key status to the frontmost titled
 * window left (the main window, usually). */
- (void)_bn_passKeyOn {
    if (!_key) return;
    [self _bn_resignKey];
    for (NSWindow *w in [all_windows reverseObjectEnumerator])
        if (w != self && w->_visible && (w->_styleMask & NSWindowStyleMaskTitled)) {
            [w _bn_becomeKey];
            break;
        }
}
- (void)orderOut:(id)sender {
    BOOL was = _visible;
    if (_visible) bn_tree_visibility(_frameView, NO);
    _visible = NO;
    [self _bn_closeDisplay];
    [self _bn_resignMain];
    [self _bn_passKeyOn];
    if (was) [self _bn_occlusionChanged];
}
/* Hidden but still known to the display (miniaturized: shown as a chip). */
- (void)_bn_hideKeepingDisplay {
    BOOL was = _visible;
    if (_visible) bn_tree_visibility(_frameView, NO);
    _visible = NO;
    [self _bn_resignMain];
    if (was) [self _bn_occlusionChanged];
    [self _bn_passKeyOn];
}
- (void)close {
    if ([_delegate respondsToSelector:@selector(windowWillClose:)])
        [_delegate windowWillClose:[NSNotification notificationWithName:NSWindowWillCloseNotification
                                                                 object:self userInfo:nil]];
    [self _post:NSWindowWillCloseNotification];
    if (_visible) bn_tree_visibility(_frameView, NO);
    _visible = NO;
    [self _bn_closeDisplay];
    [self _bn_resignMain];
    [self _bn_passKeyOn];
    [all_windows removeObject:self];
    /* What the window held is freed over the next turns; then the memory
     * goes back to the system (the allocator would keep it). */
    static BOOL relief_scheduled;
    if (!relief_scheduled) {
        relief_scheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            relief_scheduled = NO;
            malloc_zone_pressure_relief(NULL, 0);
        });
    }
}
@end

/* ---- NSApplication --------------------------------------------------------------- */

@implementation NSApplication {
    BOOL _running, _stopped, _active, _launched;
    NSMenu *_mainMenu;
    NSApplicationActivationPolicy _policy;
    NSAppearance *_appearance;
}
@dynamic effectiveAppearance; /* AppKitAppearance.m */
@synthesize delegate = _delegate;
- (NSAppearance *)appearance { return _appearance; }
/* Every window follows (those without an appearance of their own). */
- (void)setAppearance:(NSAppearance *)appearance {
    if (getenv("BITTEN_APPEARANCE_DEBUG")) fprintf(stderr, "bitten: app appearance %s\n", appearance.name.UTF8String ?: "(none)");
    /* effectiveAppearance is observable (programs restyle on its change) */
    NSArray<NSWindow *> *windows = [all_windows copy];
    NSMutableArray<NSView *> *views = [NSMutableArray array];
    for (NSWindow *w in windows) [views addObjectsFromArray:[w _bn_viewsFollowingAppearance]];
    [self willChangeValueForKey:@"effectiveAppearance"];
    for (NSWindow *w in windows)
        if (!w.appearance) [w willChangeValueForKey:@"effectiveAppearance"];
    for (NSView *v in views) [v willChangeValueForKey:@"effectiveAppearance"];
    _appearance = appearance;
    for (NSWindow *w in windows) [w _bn_appearanceChanged];
    for (NSView *v in views.reverseObjectEnumerator) [v didChangeValueForKey:@"effectiveAppearance"];
    for (NSWindow *w in windows)
        if (!w.appearance) [w didChangeValueForKey:@"effectiveAppearance"];
    [self didChangeValueForKey:@"effectiveAppearance"];
}
+ (NSApplication *)sharedApplication {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSApp = [[self alloc] init];
        CFRunLoopAddCommonMode(CFRunLoopGetMain(), (__bridge CFRunLoopMode)NSModalPanelRunLoopMode);
        CFRunLoopAddCommonMode(CFRunLoopGetMain(), (__bridge CFRunLoopMode)NSEventTrackingRunLoopMode);
    });
    return NSApp;
}
- (NSArray *)windows { return all_windows ? [all_windows copy] : @[]; }
- (NSWindow *)keyWindow {
    for (NSWindow *w in all_windows)
        if (w.keyWindow) return w;
    return nil;
}
- (NSWindow *)mainWindow {
    for (NSWindow *w in all_windows)
        if (w.isMainWindow) return w;
    return nil;
}
- (NSMenu *)mainMenu { return _mainMenu; }
- (void)setMainMenu:(NSMenu *)m { _mainMenu = m; }
/* NSApplication's NSResponder menu is the application's main menu, not a
 * separate contextual menu. Forward through the public accessors. */
- (NSMenu *)menu { return self.mainMenu; }
- (void)setMenu:(NSMenu *)menu { self.mainMenu = menu; }
- (BOOL)isRunning { return _running; }
- (BOOL)isActive { return _active; }
- (BOOL)setActivationPolicy:(NSApplicationActivationPolicy)p {
    _policy = p;
    return YES;
}
- (void)_post:(NSNotificationName)name {
    [[NSNotificationCenter defaultCenter] postNotificationName:name object:self];
}
- (void)activateIgnoringOtherApps:(BOOL)flag { [self activate]; }
- (void)activate {
    if (_active) return;
    _active = YES;
    /* The window server announces it, on a later turn: an app that is still
     * building itself when it asks must not hear of it yet. */
    dispatch_async(dispatch_get_main_queue(), ^{ [self _bn_announceActivation]; });
}
- (void)_bn_announceActivation {
    [self _post:NSApplicationWillBecomeActiveNotification];
    if ([_delegate respondsToSelector:@selector(applicationDidBecomeActive:)])
        [_delegate applicationDidBecomeActive:[NSNotification notificationWithName:NSApplicationDidBecomeActiveNotification
                                                                            object:self userInfo:nil]];
    [self _post:NSApplicationDidBecomeActiveNotification];
}
/* The files named on the command line, which AppKit opens at launch. "-key
 * value" pairs are defaults, not files. A program that reads its own command
 * line turns this off with NSTreatUnknownArgumentsAsOpen. */
- (NSArray<NSURL *> *)_bn_launchDocuments {
    NSMutableArray *documents = [NSMutableArray array];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *key = @"NSTreatUnknownArgumentsAsOpen";
    if ([defaults objectForKey:key] && ![defaults boolForKey:key]) return documents;
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    for (NSUInteger i = 1; i < arguments.count; i++) {
        if ([arguments[i] hasPrefix:@"-"]) {
            if (i + 1 < arguments.count && ![arguments[i + 1] hasPrefix:@"-"]) i++;
        } else if ([NSFileManager.defaultManager fileExistsAtPath:arguments[i]]) {
            [documents addObject:[NSURL fileURLWithPath:arguments[i]]];
        }
    }
    return documents;
}
- (void)finishLaunching {
    if (_launched) return;
    _launched = YES;
    [self _bn_installCoreEventHandlers];
    NSNotification *n = [NSNotification notificationWithName:NSApplicationWillFinishLaunchingNotification
                                                      object:self userInfo:nil];
    if ([_delegate respondsToSelector:@selector(applicationWillFinishLaunching:)])
        [_delegate applicationWillFinishLaunching:n];
    [self _post:NSApplicationWillFinishLaunchingNotification];
    NSArray<NSURL *> *documents = [self _bn_launchDocuments];
    [self _bn_openURLs:documents];
    n = [NSNotification notificationWithName:NSApplicationDidFinishLaunchingNotification object:self userInfo:nil];
    if ([_delegate respondsToSelector:@selector(applicationDidFinishLaunching:)])
        [_delegate applicationDidFinishLaunching:n];
    [self _post:NSApplicationDidFinishLaunchingNotification];
    NSStatusBar *sb = [NSStatusBar systemStatusBar];
    if ([sb respondsToSelector:@selector(_bn_layout)])
        ((void (*)(id, SEL))objc_msgSend)(sb, @selector(_bn_layout));
    [self activate];
    BOOL shouldUntitled = !documents.count;
    if (shouldUntitled && [_delegate respondsToSelector:@selector(applicationShouldOpenUntitledFile:)])
        shouldUntitled = ((BOOL (*)(id, SEL, id))objc_msgSend)(_delegate, @selector(applicationShouldOpenUntitledFile:), self);
    if (shouldUntitled && [_delegate respondsToSelector:@selector(applicationOpenUntitledFile:)])
        ((BOOL (*)(id, SEL, id))objc_msgSend)(_delegate, @selector(applicationOpenUntitledFile:), self);
}
/* The main thread runs the main run loop from here on, which drains the
 * main dispatch queue: window server events, timers and Swift's MainActor
 * all arrive there as blocks, and run loop observers see each turn. */
- (void)run {
    BOOL outer = _running;
    _running = YES;
    _stopped = NO;
    [self finishLaunching];
    while (!_stopped) [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
    _stopped = NO; /* ends the innermost run only */
    _running = outer;
}
- (void)stop:(id)sender {
    if (self.modalWindow) [self stopModal];
    else _stopped = YES;
}
- (void)terminate:(id)sender {
    if ([_delegate respondsToSelector:@selector(applicationShouldTerminate:)] &&
        [_delegate applicationShouldTerminate:self] != NSTerminateNow)
        return;
    if ([_delegate respondsToSelector:@selector(applicationWillTerminate:)])
        [_delegate applicationWillTerminate:[NSNotification notificationWithName:NSApplicationWillTerminateNotification
                                                                          object:self userInfo:nil]];
    [self _post:NSApplicationWillTerminateNotification];
    exit(0);
}
@end

const double NSAppKitVersionNumber = 2487.0;

extern void _bn_load_main_nib_or_storyboard(NSApplication *app);

int NSApplicationMain(int argc, const char *argv[]) {
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *clsName = info[@"NSPrincipalClass"];
    Class appClass = clsName.length ? NSClassFromString(clsName) : nil;
    if (!appClass || ![appClass respondsToSelector:@selector(sharedApplication)]) appClass = [NSApplication class];
    NSApplication *app = [appClass sharedApplication];
    _bn_load_main_nib_or_storyboard(app);
    [app run];
    return 0;
}

/* ---- NSEvent ------------------------------------------------------------------------ */

@implementation NSEvent {
  @public
    NSEventType _type;
    NSEventModifierFlags _flags;
    NSPoint _location;
    NSString *_chars, *_charsIgnoring;
    NSTimeInterval _timestamp;
    NSInteger _windowNumber, _clickCount;
    unsigned short _keyCode;
    CGFloat _dx, _dy;
    BOOL _repeat;
}
static NSPoint mouse_location;
static NSEventModifierFlags current_flags;

+ (NSEvent *)mouseEventWithType:(NSEventType)type location:(NSPoint)location modifierFlags:(NSEventModifierFlags)flags
                      timestamp:(NSTimeInterval)time windowNumber:(NSInteger)wn context:(id)context
                    eventNumber:(NSInteger)n clickCount:(NSInteger)clicks pressure:(float)pressure {
    NSEvent *e = [NSEvent new];
    e->_type = type;
    e->_location = location;
    e->_flags = flags;
    e->_timestamp = time;
    e->_windowNumber = wn;
    e->_clickCount = clicks;
    return e;
}
+ (NSEvent *)keyEventWithType:(NSEventType)type location:(NSPoint)location modifierFlags:(NSEventModifierFlags)flags
                    timestamp:(NSTimeInterval)time windowNumber:(NSInteger)wn context:(id)context
                   characters:(NSString *)chars charactersIgnoringModifiers:(NSString *)unmod
                    isARepeat:(BOOL)repeat keyCode:(unsigned short)code {
    NSEvent *e = [NSEvent new];
    e->_type = type;
    e->_location = location;
    e->_flags = flags;
    e->_timestamp = time;
    e->_windowNumber = wn;
    e->_chars = [chars copy];
    e->_charsIgnoring = [unmod copy];
    e->_repeat = repeat;
    e->_keyCode = code;
    return e;
}
- (void)_bn_setType:(NSEventType)type location:(NSPoint)location flags:(NSEventModifierFlags)flags
          timestamp:(NSTimeInterval)time windowNumber:(NSInteger)number {
    _type = type;
    _location = location;
    _flags = flags;
    _timestamp = time;
    _windowNumber = number;
}
- (NSEventType)type { return _type; }
- (NSEventModifierFlags)modifierFlags { return _flags; }
- (NSTimeInterval)timestamp { return _timestamp; }
- (NSInteger)windowNumber { return _windowNumber; }
- (NSWindow *)window {
    for (NSWindow *w in [NSApp windows])
        if (w.windowNumber == _windowNumber) return w;
    return nil;
}
- (NSPoint)locationInWindow { return _location; }
- (NSInteger)clickCount { return _clickCount; }
- (NSString *)characters { return _chars; }
- (NSString *)charactersIgnoringModifiers { return _charsIgnoring ?: _chars; }
/* The characters this key makes with other modifiers, on the US layout
 * (ANSI virtual key codes): unshifted and shifted characters per key. */
static const struct { unsigned short code; char plain, shifted; } bn_us_keys[] = {
    {0, 'a', 'A'}, {1, 's', 'S'}, {2, 'd', 'D'}, {3, 'f', 'F'}, {4, 'h', 'H'}, {5, 'g', 'G'},
    {6, 'z', 'Z'}, {7, 'x', 'X'}, {8, 'c', 'C'}, {9, 'v', 'V'}, {11, 'b', 'B'}, {12, 'q', 'Q'},
    {13, 'w', 'W'}, {14, 'e', 'E'}, {15, 'r', 'R'}, {16, 'y', 'Y'}, {17, 't', 'T'}, {18, '1', '!'},
    {19, '2', '@'}, {20, '3', '#'}, {21, '4', '$'}, {22, '6', '^'}, {23, '5', '%'}, {24, '=', '+'},
    {25, '9', '('}, {26, '7', '&'}, {27, '-', '_'}, {28, '8', '*'}, {29, '0', ')'}, {30, ']', '}'},
    {31, 'o', 'O'}, {32, 'u', 'U'}, {33, '[', '{'}, {34, 'i', 'I'}, {35, 'p', 'P'}, {37, 'l', 'L'},
    {38, 'j', 'J'}, {39, '\'', '"'}, {40, 'k', 'K'}, {41, ';', ':'}, {42, '\\', '|'}, {43, ',', '<'},
    {44, '/', '?'}, {45, 'n', 'N'}, {46, 'm', 'M'}, {47, '.', '>'}, {50, '`', '~'}, {49, ' ', ' '},
    {36, '\r', '\r'}, {48, '\t', '\t'}, {51, 0x7f, 0x7f}, {53, 0x1b, 0x1b},
};
- (NSString *)charactersByApplyingModifiers:(NSEventModifierFlags)modifiers {
    for (size_t i = 0; i < sizeof bn_us_keys / sizeof *bn_us_keys; i++) {
        if (bn_us_keys[i].code != _keyCode) continue;
        char c = (modifiers & (NSEventModifierFlagShift | NSEventModifierFlagCapsLock)) ? bn_us_keys[i].shifted
                                                                                        : bn_us_keys[i].plain;
        if ((modifiers & NSEventModifierFlagCapsLock) && !(modifiers & NSEventModifierFlagShift) &&
            !(c >= 'A' && c <= 'Z'))
            c = bn_us_keys[i].plain;
        if ((modifiers & NSEventModifierFlagControl) && ((c | 0x20) >= 'a' && (c | 0x20) <= 'z')) c = (char)(c & 0x1f);
        return [NSString stringWithFormat:@"%c", c];
    }
    /* Keys outside the table (arrows, function keys): what the event carries. */
    return self.charactersIgnoringModifiers ?: @"";
}
- (BOOL)isARepeat { return _repeat; }
- (unsigned short)keyCode { return _keyCode; }
- (CGFloat)scrollingDeltaX { return _dx; }
- (CGFloat)scrollingDeltaY { return _dy; }
- (CGFloat)deltaX { return _dx; }
- (CGFloat)deltaY { return _dy; }
- (BOOL)hasPreciseScrollingDeltas { return YES; }
- (NSInteger)buttonNumber {
    switch (_type) {
    case NSEventTypeRightMouseDown: case NSEventTypeRightMouseUp: case NSEventTypeRightMouseDragged: return 1;
    default: return 0;
    }
}
+ (NSPoint)mouseLocation { return mouse_location; }
+ (NSEventModifierFlags)modifierFlags { return current_flags; }
+ (void)_bn_setMouseLocation:(NSPoint)p flags:(NSEventModifierFlags)f {
    mouse_location = p;
    current_flags = f;
}
- (void)_bn_setScrollDeltaX:(CGFloat)dx y:(CGFloat)dy {
    _dx = dx;
    _dy = dy;
}
@end

/* ---- NSColor -------------------------------------------------------------------------- */

@implementation NSColor {
    CGFloat _r, _g, _b, _a;
}
@dynamic CGColor, patternImage; /* AppKitDrawing.m */
@dynamic colorSpace, numberOfComponents, whiteComponent; /* AppKitColorSpace.m */
+ (NSColor *)colorWithSRGBRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    NSColor *c = [[self alloc] init];
    c->_r = r; c->_g = g; c->_b = b;
    c->_a = MAX(0, MIN(a, 1)); /* VLC asks for 100 */
    return c;
}
+ (NSColor *)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    return [self colorWithSRGBRed:r green:g blue:b alpha:a];
}
+ (NSColor *)colorWithCalibratedRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    return [self colorWithSRGBRed:r green:g blue:b alpha:a];
}
+ (NSColor *)colorWithWhite:(CGFloat)w alpha:(CGFloat)a { return [self colorWithSRGBRed:w green:w blue:w alpha:a]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (CGFloat)redComponent { return _r; }
- (CGFloat)greenComponent { return _g; }
- (CGFloat)blueComponent { return _b; }
- (CGFloat)alphaComponent { return _a; }
- (NSColor *)colorWithAlphaComponent:(CGFloat)a { return [NSColor colorWithSRGBRed:_r green:_g blue:_b alpha:a]; }
/* By value, as AppKit's: programs key caches by a colour's description
 * (an address in it would make every colour object a new key). */
- (NSString *)description {
    return [NSString stringWithFormat:@"sRGB IEC61966-2.1 colorspace %g %g %g %g", _r, _g, _b, _a];
}
- (BOOL)isEqual:(id)other {
    if (other == self) return YES;
    if (![other isKindOfClass:[NSColor class]] || [other class] != [self class]) return NO;
    NSColor *o = other;
    return o->_r == _r && o->_g == _g && o->_b == _b && o->_a == _a;
}
- (NSUInteger)hash {
    return (NSUInteger)(_r * 255) * 16777619u ^ (NSUInteger)(_g * 255) * 65599u ^ (NSUInteger)(_b * 255) * 257u ^
           (NSUInteger)(_a * 255);
}
/* The fixed named colours (the system colours that change with the
 * appearance are in AppKitDynamicColor.m). */
/* One object each, as on macOS: programs keep them without retaining them. */
#define FIXED_COLOR(name, value)       \
    +(NSColor *)name {                 \
        static NSColor *color;         \
        static dispatch_once_t once;   \
        dispatch_once(&once, ^{        \
            color = value;             \
        });                            \
        return color;                  \
    }
FIXED_COLOR(blackColor, [NSColor colorWithWhite:0 alpha:1])
FIXED_COLOR(whiteColor, [NSColor colorWithWhite:1 alpha:1])
FIXED_COLOR(clearColor, [NSColor colorWithWhite:0 alpha:0])
FIXED_COLOR(grayColor, [NSColor colorWithWhite:0.5 alpha:1])
FIXED_COLOR(lightGrayColor, [NSColor colorWithWhite:2.0 / 3.0 alpha:1])
FIXED_COLOR(darkGrayColor, [NSColor colorWithWhite:1.0 / 3.0 alpha:1])
FIXED_COLOR(redColor, [NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1])
FIXED_COLOR(greenColor, [NSColor colorWithSRGBRed:0 green:1 blue:0 alpha:1])
FIXED_COLOR(blueColor, [NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:1])
FIXED_COLOR(cyanColor, [NSColor colorWithSRGBRed:0 green:1 blue:1 alpha:1])
FIXED_COLOR(magentaColor, [NSColor colorWithSRGBRed:1 green:0 blue:1 alpha:1])
FIXED_COLOR(yellowColor, [NSColor colorWithSRGBRed:1 green:1 blue:0 alpha:1])
FIXED_COLOR(orangeColor, [NSColor colorWithSRGBRed:1 green:0.5 blue:0 alpha:1])
FIXED_COLOR(purpleColor, [NSColor colorWithSRGBRed:0.5 green:0 blue:0.5 alpha:1])
FIXED_COLOR(brownColor, [NSColor colorWithSRGBRed:0.6 green:0.4 blue:0.2 alpha:1])
FIXED_COLOR(controlAccentColor, [NSColor colorWithSRGBRed:0 green:0.48 blue:1 alpha:1])
+ (NSColor *)selectedContentBackgroundColor { return [self controlAccentColor]; }
@end

/* ---- NSFont ------------------------------------------------------------------------------ */

/* NSFont: AppKitFonts.m (toll-free bridged to CTFont). */

/* ---- NSScreen ---------------------------------------------------------------------------------- */

@implementation NSScreen
/* One screen; its size comes from BITTEN_SCREEN=WxH (default 1440x900). */
+ (NSScreen *)mainScreen {
    static NSScreen *main;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        main = [[NSScreen alloc] init];
    });
    return main;
}
+ (NSArray *)screens { return @[ [self mainScreen] ]; }
- (NSRect)frame {
    double w = 1440, h = 900;
    const char *env = getenv("BITTEN_SCREEN");
    if (env) {
        char *x;
        double ew = strtod(env, &x);
        if (*x == 'x') {
            double eh = strtod(x + 1, NULL);
            if (ew > 0 && eh > 0) { w = ew; h = eh; }
        }
    }
    return NSMakeRect(0, 0, w, h);
}
- (NSRect)visibleFrame {
    NSRect f = self.frame;
    f.size.height -= 25; /* menu bar */
    return f;
}
- (CGFloat)backingScaleFactor { return 1; }
- (NSString *)localizedName { return @"Bitten Display"; }
- (NSDictionary *)deviceDescription {
    return @{
        @"NSScreenNumber": @1,
        @"NSDeviceSize": [NSValue valueWithSize:self.frame.size],
        @"NSDeviceResolution": [NSValue valueWithSize:NSMakeSize(72, 72)],
        @"NSDeviceBitsPerSample": @8,
        @"NSDeviceColorSpaceName": @"NSCalibratedRGBColorSpace",
        @"NSDeviceIsScreen": @"YES",
    };
}
+ (NSScreen *)deepestScreen { return [self mainScreen]; }
@end

/* ---- NSGraphicsContext ------------------------------------------------------------------------ */


/* ---- NSMenu and NSMenuItem ----------------------------------------------------------------------- */

@interface NSMenuItem (BittenOwner)
- (void)_bn_setMenu:(NSMenu *)menu;
@end
@interface NSMenu (BittenOwner)
- (void)_bn_setSupermenu:(NSMenu *)menu;
@end

@implementation NSMenu {
    NSMutableArray *_items;
    __weak NSMenu *_supermenu;
}
/* Items know their menu, and submenus the menu holding them. */
- (void)_bn_takeSubview:(NSMenuItem *)item {
    [item _bn_setMenu:self];
    [item.submenu _bn_setSupermenu:self];
}
- (void)_bn_release:(NSMenuItem *)item {
    if (item.menu == self) [item _bn_setMenu:nil];
    if (item.submenu.supermenu == self) [item.submenu _bn_setSupermenu:nil];
}
- (void)_bn_setSupermenu:(NSMenu *)menu { _supermenu = menu; }
@synthesize title = _title;
- (instancetype)init { return [self initWithTitle:@""]; }
- (instancetype)initWithTitle:(NSString *)title {
    if ((self = [super init])) {
        _title = [title copy];
        _items = [NSMutableArray array];
    }
    return self;
}
/* The copy has items, and submenus, of its own. */
- (id)copyWithZone:(NSZone *)zone {
    NSMenu *c = [[[self class] allocWithZone:zone] initWithTitle:_title];
    c.autoenablesItems = self.autoenablesItems;
    c.minimumWidth = self.minimumWidth;
    c.font = self.font;
    for (NSMenuItem *item in _items) [c addItem:[item copy]];
    return c;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) return;
    if (_title) [coder encodeObject:_title forKey:@"NSTitle"];
    [coder encodeObject:[_items copy] forKey:@"NSMenuItems"];
    [coder encodeBool:self.autoenablesItems forKey:@"NSAutoenablesItems"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *title = @"";
    if (coder.allowsKeyedCoding && [coder containsValueForKey:@"NSTitle"]) {
        id t = [coder decodeObjectForKey:@"NSTitle"];
        if ([t isKindOfClass:[NSString class]]) title = t;
    }
    if (!(self = [super init])) return nil;
    _title = [title copy];
    _items = [NSMutableArray array];
    if (!coder.allowsKeyedCoding) return self;
    if ([coder decodeBoolForKey:@"NSNoAutoenable"]) self.autoenablesItems = NO;
    if ([coder containsValueForKey:@"NSAutoenablesItems"])
        self.autoenablesItems = [coder decodeBoolForKey:@"NSAutoenablesItems"];
    id items = [coder containsValueForKey:@"NSMenuItems"] ? [coder decodeObjectForKey:@"NSMenuItems"] : nil;
    if ([items isKindOfClass:[NSArray class]]) {
        for (id item in items)
            if ([item isKindOfClass:[NSMenuItem class]]) [self addItem:item];
    }
    /* the menus the application knows by their place */
    id name = [coder decodeObjectForKey:@"NSName"];
    if ([name isKindOfClass:[NSString class]]) [self _setMenuName:name];
    return self;
}
- (NSArray *)itemArray { return [_items copy]; }
- (NSInteger)numberOfItems { return (NSInteger)_items.count; }
- (void)addItem:(NSMenuItem *)item {
    if (!item) return;
    [_items addObject:item];
    [self _bn_takeSubview:item];
}
- (NSMenuItem *)addItemWithTitle:(NSString *)title action:(SEL)action keyEquivalent:(NSString *)key {
    NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:key];
    [self addItem:i];
    return i;
}
- (NSMenuItem *)insertItemWithTitle:(NSString *)title action:(SEL)action keyEquivalent:(NSString *)key atIndex:(NSInteger)index {
    NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:key];
    [self insertItem:i atIndex:index];
    return i;
}
- (void)removeAllItems {
    for (NSMenuItem *i in _items) [self _bn_release:i];
    [_items removeAllObjects];
}
- (void)insertItem:(NSMenuItem *)item atIndex:(NSInteger)index {
    if (!item) return;
    [_items insertObject:item atIndex:(NSUInteger)MAX(0, MIN(index, (NSInteger)_items.count))];
    [self _bn_takeSubview:item];
}
- (void)removeItem:(NSMenuItem *)item {
    if ([_items indexOfObjectIdenticalTo:item] == NSNotFound) return;
    [_items removeObjectIdenticalTo:item];
    [self _bn_release:item];
}
- (void)removeItemAtIndex:(NSInteger)index {
    if (index < 0 || (NSUInteger)index >= _items.count) return;
    NSMenuItem *item = _items[(NSUInteger)index];
    [_items removeObjectAtIndex:(NSUInteger)index];
    [self _bn_release:item];
}
- (NSMenuItem *)itemAtIndex:(NSInteger)index {
    return index >= 0 && (NSUInteger)index < _items.count ? _items[(NSUInteger)index] : nil;
}
- (NSMenuItem *)itemWithTitle:(NSString *)title {
    for (NSMenuItem *i in _items) if ([i.title isEqualToString:title]) return i;
    return nil;
}
- (NSMenuItem *)itemWithTag:(NSInteger)tag {
    for (NSMenuItem *i in _items) if (i.tag == tag) return i;
    return nil;
}
- (NSInteger)indexOfItem:(NSMenuItem *)item {
    NSUInteger i = [_items indexOfObjectIdenticalTo:item];
    return i == NSNotFound ? -1 : (NSInteger)i;
}
- (NSArray<NSMenuItem *> *)items { return [_items copy]; }
- (void)setItemArray:(NSArray<NSMenuItem *> *)items { [self setItems:items]; }
- (void)setItems:(NSArray<NSMenuItem *> *)items {
    for (NSMenuItem *i in _items) [self _bn_release:i];
    _items = [items mutableCopy] ?: [NSMutableArray array];
    for (NSMenuItem *i in _items) [self _bn_takeSubview:i];
}
- (NSMenu *)supermenu { return _supermenu; }
- (void)setSupermenu:(NSMenu *)m { _supermenu = m; }
- (BOOL)autoenablesItems { return YES; }
- (void)setAutoenablesItems:(BOOL)a {}
- (void)update {}
static const NSEventModifierFlags bn_shortcut_mask = NSEventModifierFlagCommand | NSEventModifierFlagShift |
                                                     NSEventModifierFlagOption | NSEventModifierFlagControl;
/* As menus auto-enable their items (AppKit validates them before a key
 * equivalent is matched): an item counts when something handles its
 * action, its target or else the responder chain, and that something's
 * validateMenuItem: (or validateUserInterfaceItem:) agrees. */
static BOOL bn_item_valid(NSMenuItem *item) {
    SEL a = item.action;
    if (!a) return NO;
    id t = item.target;
    if (t && ![t respondsToSelector:a]) return NO;
    if (!t) t = [NSApp targetForAction:a to:nil from:item];
    if (!t) return NO;
    SEL v = @selector(validateMenuItem:);
    if (![t respondsToSelector:v]) v = @selector(validateUserInterfaceItem:);
    if ([t respondsToSelector:v]) return ((BOOL (*)(id, SEL, id))objc_msgSend)(t, v, item);
    return YES;
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (event.type != NSEventTypeKeyDown) return NO;
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    NSEventModifierFlags mods = event.modifierFlags & bn_shortcut_mask;
    for (NSMenuItem *item in [_items copy]) {
        if (item.submenu && [item.submenu performKeyEquivalent:event]) return YES;
        if (!item.keyEquivalent.length || !item.isEnabled) continue;
        if (item.isHidden && !item.allowsKeyEquivalentWhenHidden) continue;
        NSString *want = item.keyEquivalent;
        NSEventModifierFlags wantMods = item.keyEquivalentModifierMask & bn_shortcut_mask;
        /* An uppercase key equivalent implies shift. */
        if (![want.lowercaseString isEqualToString:want]) wantMods |= NSEventModifierFlagShift;
        if ([want.lowercaseString isEqualToString:key] && wantMods == mods) {
            if (!bn_item_valid(item)) continue;
            [self performActionForItemAtIndex:[self indexOfItem:item]];
            return YES;
        }
    }
    return NO;
}
- (void)performActionForItemAtIndex:(NSInteger)index {
    NSMenuItem *item = [self itemAtIndex:index];
    if (getenv("BITTEN_EVENT_DEBUG"))
        fprintf(stderr, "bitten: menu '%s' performs item %ld '%s' (%s) action %p target %s\n", self.title.UTF8String ?: "",
                (long)index, item.title.UTF8String ?: "", object_getClassName(item), (void *)item.action,
                item.target ? object_getClassName(item.target) : "nil");
    if (!item.action) return;
    if (item.target) ((void (*)(id, SEL, id))objc_msgSend)(item.target, item.action, item);
    else [NSApp sendAction:item.action to:nil from:item];
}
@end

@implementation NSMenuItem {
    BOOL _disabled, _hidden, _separator, _alternate;
    __weak NSMenu *_menu;
    NSEventModifierFlags _mask;
    NSInteger _state;
    NSImage *_image;
    NSString *_toolTip;
}
@synthesize title = _title, attributedTitle = _attributedTitle, action = _action, target = _target,
            keyEquivalent = _keyEquivalent, submenu = _submenu, tag = _tag, representedObject = _representedObject;
+ (NSMenuItem *)separatorItem {
    NSMenuItem *i = [[self alloc] initWithTitle:@"" action:NULL keyEquivalent:@""];
    i->_separator = YES;
    return i;
}
- (instancetype)init { return [self initWithTitle:@"" action:NULL keyEquivalent:@""]; }
- (instancetype)initWithTitle:(NSString *)title action:(SEL)action keyEquivalent:(NSString *)key {
    if ((self = [super init])) {
        _title = [title copy] ?: @"";
        _action = action;
        _keyEquivalent = [key copy] ?: @"";
        _mask = NSEventModifierFlagCommand;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSMenuItem *c = [[[self class] allocWithZone:zone] initWithTitle:_title ?: @"" action:_action
                                                       keyEquivalent:_keyEquivalent ?: @""];
    c->_attributedTitle = [_attributedTitle copy];
    c->_target = _target;
    c->_mask = _mask;
    c->_state = _state;
    c->_tag = _tag;
    c->_disabled = _disabled;
    c->_hidden = _hidden;
    c->_separator = _separator;
    c->_alternate = _alternate;
    c->_image = _image;
    c->_toolTip = [_toolTip copy];
    c->_representedObject = _representedObject;
    c->_submenu = [_submenu copy];
    return c;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) return;
    [coder encodeObject:_title ?: @"" forKey:@"NSTitle"];
    [coder encodeObject:_keyEquivalent ?: @"" forKey:@"NSKeyEquiv"];
    [coder encodeInteger:(NSInteger)_mask forKey:@"NSKeyEquivModMask"];
    [coder encodeInteger:_tag forKey:@"NSTag"];
    [coder encodeInteger:_state forKey:@"NSState"];
    [coder encodeBool:_disabled forKey:@"NSIsDisabled"];
    [coder encodeBool:_hidden forKey:@"NSIsHidden"];
    [coder encodeBool:_separator forKey:@"NSIsSeparator"];
    [coder encodeBool:_alternate forKey:@"NSIsAlternate"];
    if (_toolTip) [coder encodeObject:_toolTip forKey:@"NSToolTip"];
    if (_submenu) [coder encodeObject:_submenu forKey:@"NSSubmenu"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *title = @"";
    NSString *ke = @"";
    if (coder.allowsKeyedCoding) {
        id t = [coder containsValueForKey:@"NSTitle"] ? [coder decodeObjectForKey:@"NSTitle"] : nil;
        if ([t isKindOfClass:[NSString class]]) title = t;
        id k = [coder containsValueForKey:@"NSKeyEquiv"] ? [coder decodeObjectForKey:@"NSKeyEquiv"] : nil;
        if ([k isKindOfClass:[NSString class]]) ke = k;
    }
    if (!(self = [super init])) return nil;
    _title = [title copy];
    _keyEquivalent = [ke copy];
    _mask = NSEventModifierFlagCommand;
    if (!coder.allowsKeyedCoding) return self;
    if ([coder containsValueForKey:@"NSKeyEquivModMask"])
        _mask = (NSEventModifierFlags)[coder decodeIntegerForKey:@"NSKeyEquivModMask"];
    if ([coder containsValueForKey:@"NSTag"]) _tag = [coder decodeIntegerForKey:@"NSTag"];
    if ([coder containsValueForKey:@"NSState"]) _state = [coder decodeIntegerForKey:@"NSState"];
    if ([coder containsValueForKey:@"NSIsDisabled"]) _disabled = [coder decodeBoolForKey:@"NSIsDisabled"];
    if ([coder containsValueForKey:@"NSIsHidden"]) _hidden = [coder decodeBoolForKey:@"NSIsHidden"];
    if ([coder containsValueForKey:@"NSIsSeparator"]) _separator = [coder decodeBoolForKey:@"NSIsSeparator"];
    if ([coder containsValueForKey:@"NSIsAlternate"]) _alternate = [coder decodeBoolForKey:@"NSIsAlternate"];
    if ([coder containsValueForKey:@"NSToolTip"]) _toolTip = [[coder decodeObjectForKey:@"NSToolTip"] copy];
    if ([coder containsValueForKey:@"NSSubmenu"]) {
        id sub = [coder decodeObjectForKey:@"NSSubmenu"];
        if ([sub isKindOfClass:[NSMenu class]]) _submenu = sub;
    }
    id image = [coder decodeObjectForKey:@"NSImage"], attributed = [coder decodeObjectForKey:@"NSAttributedTitle"];
    if ([image isKindOfClass:[NSImage class]]) _image = image;
    if ([attributed isKindOfClass:[NSAttributedString class]]) _attributedTitle = attributed;
    _representedObject = [coder decodeObjectForKey:@"NSRepObject"];
    id action = [coder decodeObjectForKey:@"NSAction"];
    /* (a pop-up's items name the pop-up's own private action) */
    if ([action isKindOfClass:[NSString class]] && ![action isEqualToString:@"_popUpItemAction:"]) {
        _action = NSSelectorFromString(action);
        _target = [coder decodeObjectForKey:@"NSTarget"];
    }
    return self;
}
- (NSMenu *)menu { return _menu; }
- (void)_bn_setMenu:(NSMenu *)menu { _menu = menu; }
- (void)setSubmenu:(NSMenu *)submenu {
    if (_submenu.supermenu == _menu) [_submenu _bn_setSupermenu:nil];
    _submenu = submenu;
    if (_menu) [submenu _bn_setSupermenu:_menu];
}
- (NSEventModifierFlags)keyEquivalentModifierMask { return _mask; }
- (void)setKeyEquivalentModifierMask:(NSEventModifierFlags)m { _mask = m; }
- (BOOL)hasSubmenu { return _submenu != nil; }
- (BOOL)isSeparatorItem { return _separator; }
- (NSInteger)state { return _state; }
- (void)setState:(NSInteger)s { _state = s; }
- (BOOL)isHidden { return _hidden; }
- (void)setHidden:(BOOL)h { _hidden = h; }
- (BOOL)isAlternate { return _alternate; }
- (void)setAlternate:(BOOL)a { _alternate = a; }
- (NSImage *)image { return _image; }
- (void)setImage:(NSImage *)i { _image = i; }
- (NSString *)toolTip { return _toolTip; }
- (void)setToolTip:(NSString *)t { _toolTip = [t copy]; }
- (BOOL)isEnabled { return !_disabled; }
- (void)setEnabled:(BOOL)e { _disabled = !e; }
@end

/* ---- accessibility ------------------------------------------------------------------------------- */

void NSAccessibilityPostNotification(id element, NSAccessibilityNotificationName notification) {}
void NSAccessibilityPostNotificationWithUserInfo(id element, NSAccessibilityNotificationName notification,
                                                 NSDictionary *userInfo) {}
