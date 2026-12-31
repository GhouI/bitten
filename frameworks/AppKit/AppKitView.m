/* NSView: the view tree, frames and bounds, resizing, and what a view needs
 * redrawn. Conversions between coordinate systems are in AppKitViewGeometry.m,
 * settings in AppKitViewSettings.m, drawing in AppKitDrawing.m. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#import "AppKitFieldEditor.h"
#import "AppKitNibCoder.h"
#import "AppKitInternal.h"
#import "AppKitScrollPrivate.h"

NSString *const NSViewGlobalFrameDidChangeNotification = @"NSViewGlobalFrameDidChangeNotification";

@interface NSResponder (BittenCoding)
- (void)encodeWithCoder:(NSCoder *)coder;
@end

void bn_layout_view_freed(NSView *v);
void bn_layout_view_removed(NSView *view, NSView *from);
/* Counts changes to any view's subviews: a caller that checked an order
 * can tell nothing has moved since (SwiftUI hosts ordering their AppKit
 * views on every layout). */
static unsigned long subviews_generation;
unsigned long bn_subviews_generation(void) { return __atomic_load_n(&subviews_generation, __ATOMIC_RELAXED); }
static void subviews_changed(void) { __atomic_add_fetch(&subviews_generation, 1, __ATOMIC_RELAXED); }
extern void *bn_retain_autorelease(void *object) __asm__("_objc_retainAutorelease");

@implementation NSView
@dynamic autoresizesSubviews; /* AppKitViewSettings.m */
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
    bn_nib_decode_view(self, coder, NO);
    return self;
}
- (NSRect)frame { return _frame; }
/* As in AppKit, setFrame: goes through setFrameOrigin: and setFrameSize:,
 * which subclasses override (calling super). */
- (void)setFrame:(NSRect)frame {
    NSRect old = _frame;
    BOOL within = _settingFrame;
    _settingFrame = YES;
    if (!NSEqualPoints(frame.origin, _frame.origin)) [self setFrameOrigin:frame.origin];
    if (!NSEqualSizes(frame.size, _frame.size)) [self setFrameSize:frame.size];
    _settingFrame = within;
    if (!NSEqualRects(old, _frame)) [self _bn_frameChanged];
}
/* Once for a frame set as a whole. */
- (void)_bn_frameChanged {
    if (_settingFrame) return;
    [_superview _bn_subviewFrameChanged:self];
    if (self.postsFrameChangedNotifications)
        [[NSNotificationCenter defaultCenter] postNotificationName:NSViewFrameDidChangeNotification object:self];
}
- (void)_bn_subviewFrameChanged:(NSView *)view {} /* a clip view's document (AppKitScroll.m) */
- (NSSize)_bn_neededSize { return _frame.size; }
- (void)_bn_boundsChangedFrom:(NSRect)old {
    if (!NSEqualRects(old, _bounds) && self.postsBoundsChangedNotifications)
        [[NSNotificationCenter defaultCenter] postNotificationName:NSViewBoundsDidChangeNotification object:self];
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
    if (moved) [self _bn_frameChanged];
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
    if (changed) [self _bn_frameChanged];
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
    NSRect old = _bounds;
    _bounds = bounds;
    [self _bn_syncLayerGeometry];
    [self _bn_boundsChangedFrom:old];
}
- (void)setBoundsOrigin:(NSPoint)origin {
    NSRect old = _bounds;
    _bounds.origin = origin;
    _needsDisplay = YES;
    [self _bn_syncLayerGeometry];
    [self _bn_boundsChangedFrom:old];
}
- (void)setBoundsSize:(NSSize)size {
    NSRect old = _bounds;
    _bounds.size = size;
    _needsDisplay = YES;
    [self _bn_syncLayerGeometry];
    [self _bn_boundsChangedFrom:old];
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
- (NSRect)_bn_ownArea { return [self convertRect:NSInsetRect(self.bounds, -12, -12) toView:nil]; }
- (void)_bn_invalidateOwnArea {
    if (_window && _superview) [_window _bn_invalidateRect:[self _bn_ownArea]];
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
    BOOL changed = _wantsLayer != flag;
    _wantsLayer = flag;
    if (flag && !self.layer) {
        _hostsLayer = NO;
        self.layer = [self makeBackingLayer];
    }
    if (changed && _hostsLayer) [self _bn_invalidateOwnArea]; /* the layer shows and drawRect: does not, or again */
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
/* As in AppKit, a view given a layer before it wants one hosts it: the layer
 * is the program's. Given in the other order it is one more backing layer. */
- (void)setLayer:(CALayer *)layer {
    if (!_wantsLayer) _hostsLayer = layer != nil;
    objc_setAssociatedObject(self, @selector(layer), layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (layer) [(id)layer setValue:self forKey:@"delegate"];
    if (layer && !_hostsLayer) [self _bn_giveLayerShadow];
    [self _bn_syncLayerGeometry];
}
- (BOOL)wantsUpdateLayer { return NO; }
- (void)updateLayer {}
/* Unless the program says: never without a layer and for a hosted one, during
 * resizes for a backing layer. */
- (NSViewLayerContentsRedrawPolicy)layerContentsRedrawPolicy {
    NSNumber *set = objc_getAssociatedObject(self, @selector(layerContentsRedrawPolicy));
    if (set) return set.integerValue;
    return _wantsLayer && !_hostsLayer ? NSViewLayerContentsRedrawDuringViewResize : NSViewLayerContentsRedrawNever;
}
/* Whether drawRect: has a part in what the view shows. A hosted layer's
 * contents are left alone, so what changes in its tree asks the view nothing. */
- (BOOL)_bn_drawsItself {
    return !(_wantsLayer && _hostsLayer && self.layer) || self.layerContentsRedrawPolicy != NSViewLayerContentsRedrawNever;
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

/* A view's controller comes next in the responder chain, then what is above the view. */
- (NSResponder *)_bn_responderAbove { return [super nextResponder]; }
- (NSResponder *)nextResponder { return bn_view_controller(self) ?: [super nextResponder]; }
- (void)setNextResponder:(NSResponder *)next {
    if (!next || next != bn_view_controller(self)) [super setNextResponder:next];
}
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
/* A view put elsewhere among its siblings keeps its constraints. */
static __unsafe_unretained NSView *restacked;
- (void)_bn_takeOut:(NSView *)view {
    NSView *before = restacked;
    restacked = view->_superview == self ? view : nil;
    [view removeFromSuperview];
    restacked = before;
}
- (void)addSubview:(NSView *)view {
    if (!view) return;
    [self _bn_takeOut:view];
    subviews_changed();
    _subviews = [_subviews mutableCopy];
    [_subviews addObject:view];
    [self _bn_takeSubview:view];
    self.needsDisplay = YES;
}
- (void)addSubview:(NSView *)view positioned:(NSWindowOrderingMode)place relativeTo:(NSView *)other {
    if (!view) return;
    [self _bn_takeOut:view];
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
    /* A program that does not own the view may still use it until the pool goes. */
    bn_retain_autorelease((__bridge void *)self);
    [s willRemoveSubview:self];
    [self viewWillMoveToSuperview:nil];
    NSMutableArray *rest = [s->_subviews mutableCopy];
    [rest removeObjectIdenticalTo:self];
    subviews_changed();
    s->_subviews = rest;
    _superview = nil;
    self.nextResponder = nil;
    if (self != restacked) bn_layout_view_removed(self, s);
    [self _setWindow:nil];
    [self viewDidMoveToSuperview];
    s.needsDisplay = YES;
}
/* Views draw as part of their window (AppKitWindowDisplay.m): now, and what
 * is behind and in front of this one, but not the rest of the window. */
- (void)display {
    if (!_superview || !_window) {
        [_window display];
        return;
    }
    for (NSView *v = self; v; v = v->_superview) v->_needsDisplay = YES;
    [_window _bn_markRect:[self _bn_ownArea]];
    [_window displayIfNeeded];
}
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
