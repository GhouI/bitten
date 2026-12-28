/* Smaller AppKit API that programs call in passing: view geometry hooks,
 * window and event queries, sheets presented by view controllers, string
 * drawing variants. Where an answer depends on things that do not exist
 * here (Spaces, live resizing, force touch, the window server's other
 * windows), these give the answer of a window that is on the active
 * Space, not being resized, under a plain mouse. */
#import <AppKit/AppKit.h>

NSImage *bn_asset_catalog_image(NSBundle *bundle, NSString *name);
#include <objc/message.h>
#include <objc/runtime.h>
#include <math.h>

/* ---- views ---- */

@interface BNCompatWeakView : NSObject {
  @public
    __weak NSView *view;
}
@end
@implementation BNCompatWeakView
+ (instancetype)boxWith:(NSView *)v {
    if (!v) return nil;
    BNCompatWeakView *b = [self new];
    b->view = v;
    return b;
}
@end

static const char kNextKeyViewKey;
static const char kPrevKeyViewKey;

@implementation NSView (BittenCompat)
- (NSEdgeInsets)alignmentRectInsets { return NSEdgeInsetsMake(0, 0, 0, 0); }
- (NSRect)alignmentRectForFrame:(NSRect)frame {
    NSEdgeInsets i = self.alignmentRectInsets;
    return NSMakeRect(frame.origin.x + i.left, frame.origin.y + i.bottom, frame.size.width - i.left - i.right,
                      frame.size.height - i.top - i.bottom);
}
- (NSRect)frameForAlignmentRect:(NSRect)rect {
    NSEdgeInsets i = self.alignmentRectInsets;
    return NSMakeRect(rect.origin.x - i.left, rect.origin.y - i.bottom, rect.size.width + i.left + i.right,
                      rect.size.height + i.top + i.bottom);
}
- (BOOL)autoresizesSubviews {
    NSNumber *n = objc_getAssociatedObject(self, @selector(autoresizesSubviews));
    return n ? n.boolValue : YES;
}
- (void)setAutoresizesSubviews:(BOOL)b {
    objc_setAssociatedObject(self, @selector(autoresizesSubviews), @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (BOOL)canBecomeKeyView {
    if (self.isHiddenOrHasHiddenAncestor || !self.acceptsFirstResponder) return NO;
    if ([self isKindOfClass:[NSControl class]] && !((NSControl *)self).isEnabled) return NO;
    return YES;
}
- (NSView *)nextKeyView {
    BNCompatWeakView *b = objc_getAssociatedObject(self, &kNextKeyViewKey);
    return b ? b->view : nil;
}
- (NSView *)previousKeyView {
    BNCompatWeakView *b = objc_getAssociatedObject(self, &kPrevKeyViewKey);
    return b ? b->view : nil;
}
- (void)_bn_setPreviousKeyView:(NSView *)v {
    objc_setAssociatedObject(self, &kPrevKeyViewKey, [BNCompatWeakView boxWith:v], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)setNextKeyView:(NSView *)next {
    NSView *oldNext = self.nextKeyView;
    if (oldNext == next) return;
    if (oldNext && oldNext.previousKeyView == self) [oldNext _bn_setPreviousKeyView:nil];
    objc_setAssociatedObject(self, &kNextKeyViewKey, [BNCompatWeakView boxWith:next], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (next) [next _bn_setPreviousKeyView:self];
}
- (NSView *)nextValidKeyView {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSView *v = self.nextKeyView;
    while (v && ![seen containsObject:v]) {
        [seen addObject:v];
        if (v.canBecomeKeyView) return v;
        if (v == self) break;
        v = v.nextKeyView;
    }
    return nil;
}
- (NSView *)previousValidKeyView {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSView *v = self.previousKeyView;
    while (v && ![seen containsObject:v]) {
        [seen addObject:v];
        if (v.canBecomeKeyView) return v;
        if (v == self) break;
        v = v.previousKeyView;
    }
    return nil;
}
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (void)viewDidMoveToSuperview {}
- (void)viewDidHide {}
- (void)viewDidUnhide {}
- (void)viewWillStartLiveResize {}
- (void)viewDidEndLiveResize {}
- (NSMenu *)menuForEvent:(NSEvent *)event { return self.menu; }
- (NSMenuItem *)enclosingMenuItem { return nil; }
- (BOOL)autoscroll:(NSEvent *)event { return NO; }
- (NSPoint)convertPointToLayer:(NSPoint)p { return p; }
- (NSPoint)convertPointFromLayer:(NSPoint)p { return p; }
- (void)quickLookWithEvent:(NSEvent *)event {}
- (void)prepareForReuse {}
- (NSUserInterfaceLayoutDirection)userInterfaceLayoutDirection {
    NSNumber *n = objc_getAssociatedObject(self, @selector(userInterfaceLayoutDirection));
    return n ? (NSUserInterfaceLayoutDirection)n.integerValue : NSUserInterfaceLayoutDirectionLeftToRight;
}
- (void)setUserInterfaceLayoutDirection:(NSUserInterfaceLayoutDirection)d {
    objc_setAssociatedObject(self, @selector(userInterfaceLayoutDirection), @(d), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSControl (BittenCompat)
/* The size the control wants within `size` (its fitting size). */
- (NSSize)sizeThatFits:(NSSize)size {
    NSSize s = self.fittingSize;
    return NSMakeSize(MIN(s.width, size.width), MIN(s.height, size.height));
}
@end

@implementation NSResponder (BittenCompat)
- (void)mouseEntered:(NSEvent *)event { [self.nextResponder mouseEntered:event]; }
- (void)mouseExited:(NSEvent *)event { [self.nextResponder mouseExited:event]; }
- (void)otherMouseDown:(NSEvent *)event { [self.nextResponder otherMouseDown:event]; }
- (void)otherMouseUp:(NSEvent *)event { [self.nextResponder otherMouseUp:event]; }
- (void)otherMouseDragged:(NSEvent *)event { [self.nextResponder otherMouseDragged:event]; }
- (void)cursorUpdate:(NSEvent *)event { [self.nextResponder cursorUpdate:event]; }
- (void)quickLookWithEvent:(NSEvent *)event { [self.nextResponder quickLookWithEvent:event]; }
- (NSUndoManager *)undoManager { return self.nextResponder.undoManager; }
@end

/* ---- windows ---- */

@implementation NSWindow (BittenCompat)
- (BOOL)inLiveResize { return [objc_getAssociatedObject(self, @selector(inLiveResize)) boolValue]; }
- (BOOL)isOnActiveSpace { return YES; }
- (NSSize)contentResizeIncrements {
    NSValue *v = objc_getAssociatedObject(self, @selector(contentResizeIncrements));
    return v ? v.sizeValue : NSMakeSize(1, 1);
}
- (void)setContentResizeIncrements:(NSSize)s {
    objc_setAssociatedObject(self, @selector(contentResizeIncrements), [NSValue valueWithSize:s],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)performWindowDragWithEvent:(NSEvent *)event {}
- (void)disableCursorRects {}
- (void)enableCursorRects {}
- (void)invalidateCursorRectsForView:(NSView *)view {}
/* The key-view loop: eligible key views in reading order (top to bottom,
 * then left to right) through the window. */
static void bn_clear_key_view_links(NSView *v) {
    if (!v) return;
    objc_setAssociatedObject(v, &kNextKeyViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(v, &kPrevKeyViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (NSView *sub in v.subviews) bn_clear_key_view_links(sub);
}
static void bn_collect_key_views(NSView *v, NSMutableArray<NSView *> *out) {
    if (v.isHidden) return;
    BOOL takes = NO;
    if ([v isKindOfClass:[NSTextField class]]) {
        takes = ((NSTextField *)v).isEditable && ((NSTextField *)v).isEnabled && v.canBecomeKeyView;
    } else if ([v isKindOfClass:[NSTextView class]]) {
        takes = ((NSTextView *)v).isEditable && !((NSTextView *)v).isFieldEditor && v.canBecomeKeyView;
    } else if ([v isKindOfClass:[NSButton class]]) {
        takes = NO;
    } else if ([v isKindOfClass:[NSControl class]]) {
        static Class table;
        if (!table) table = NSClassFromString(@"NSTableView");
        takes = table && [v isKindOfClass:table] && ((NSControl *)v).isEnabled && v.canBecomeKeyView;
    } else {
        takes = v.canBecomeKeyView;
    }
    if (takes && v.window) [out addObject:v];
    for (NSView *sub in v.subviews) bn_collect_key_views(sub, out);
}
- (NSArray<NSView *> *)_bn_keyViewLoop {
    NSMutableArray<NSView *> *views = [NSMutableArray array];
    if (self.contentView) bn_collect_key_views(self.contentView, views);
    [views sortUsingComparator:^NSComparisonResult(NSView *a, NSView *b) {
        NSRect ra = [a convertRect:a.bounds toView:nil], rb = [b convertRect:b.bounds toView:nil];
        CGFloat ta = NSMaxY(ra), tb = NSMaxY(rb); /* window coordinates: higher is nearer the top */
        if (fabs(ta - tb) > 1) return ta > tb ? NSOrderedAscending : NSOrderedDescending;
        if (NSMinX(ra) != NSMinX(rb)) return NSMinX(ra) < NSMinX(rb) ? NSOrderedAscending : NSOrderedDescending;
        return NSOrderedSame;
    }];
    return views;
}
/* The view that has focus: a text field being edited, not its field editor. */
- (NSView *)_bn_focusedKeyView {
    id fr = self.firstResponder;
    if ([fr isKindOfClass:[NSTextView class]] && ((NSTextView *)fr).isFieldEditor &&
        [((NSTextView *)fr).delegate isKindOfClass:[NSView class]])
        return (NSView *)((NSTextView *)fr).delegate;
    return [fr isKindOfClass:[NSView class]] ? fr : nil;
}
- (void)recalculateKeyViewLoop {
    /* Flush pending layout, rebuild the circular nextKeyView/previousKeyView
     * chain from live geometry, and migrate focus only if the currently
     * focused view was removed or hidden. */
    [self.contentView layoutSubtreeIfNeeded];
    bn_clear_key_view_links(self.contentView);
    NSArray<NSView *> *loop = [self _bn_keyViewLoop];
    for (NSUInteger i = 0; i < loop.count; i++) {
        loop[i].nextKeyView = loop[(i + 1) % loop.count];
    }
    NSView *focused = [self _bn_focusedKeyView];
    if (!focused) return;
    BOOL available = focused.window == self && !focused.isHiddenOrHasHiddenAncestor;
    if (!available) [self makeFirstResponder:loop.firstObject];
}
- (void)_bn_selectKeyView:(NSInteger)step {
    if (self.autorecalculatesKeyViewLoop) [self recalculateKeyViewLoop];
    NSView *focused = [self _bn_focusedKeyView];
    if (focused) {
        NSView *next = step > 0 ? focused.nextValidKeyView : focused.previousValidKeyView;
        if (next && next.window == self) {
            [self makeFirstResponder:next];
            return;
        }
    }
    NSArray<NSView *> *loop = [self _bn_keyViewLoop];
    if (!loop.count) return;
    NSUInteger at = [loop indexOfObjectIdenticalTo:focused];
    NSUInteger next = at == NSNotFound ? (step > 0 ? 0 : loop.count - 1)
                                       : (at + loop.count + (NSUInteger)(step > 0 ? 1 : loop.count - 1)) % loop.count;
    [self makeFirstResponder:loop[next]];
}
/* A view that becomes first responder may ask which way the focus came. */
static const char kSelectionDirectionKey;
static void bn_moving(NSWindow *w, NSInteger direction, void (^move)(void)) {
    objc_setAssociatedObject(w, &kSelectionDirectionKey, @(direction), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    move();
    objc_setAssociatedObject(w, &kSelectionDirectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSUInteger)keyViewSelectionDirection {
    return [objc_getAssociatedObject(self, &kSelectionDirectionKey) unsignedIntegerValue]; /* direct, next, previous */
}
- (void)selectNextKeyView:(id)sender { bn_moving(self, 1, ^{ [self _bn_selectKeyView:1]; }); }
- (void)selectPreviousKeyView:(id)sender { bn_moving(self, 2, ^{ [self _bn_selectKeyView:-1]; }); }
- (void)resetCursorRects {}
- (void)selectKeyViewFollowingView:(NSView *)view { bn_moving(self, 1, ^{ [self _bn_selectAfter:view]; }); }
- (void)selectKeyViewPrecedingView:(NSView *)view { bn_moving(self, 2, ^{ [self _bn_selectBefore:view]; }); }
- (void)_bn_selectAfter:(NSView *)view {
    if (self.autorecalculatesKeyViewLoop) [self recalculateKeyViewLoop];
    NSView *next = view.nextValidKeyView;
    if (next && next.window == self) {
        [self makeFirstResponder:next];
        return;
    }
    NSArray<NSView *> *loop = [self _bn_keyViewLoop];
    NSUInteger at = [loop indexOfObjectIdenticalTo:view];
    if (loop.count) [self makeFirstResponder:loop[at == NSNotFound ? 0 : (at + 1) % loop.count]];
}
- (void)_bn_selectBefore:(NSView *)view {
    if (self.autorecalculatesKeyViewLoop) [self recalculateKeyViewLoop];
    NSView *prev = view.previousValidKeyView;
    if (prev && prev.window == self) {
        [self makeFirstResponder:prev];
        return;
    }
    NSArray<NSView *> *loop = [self _bn_keyViewLoop];
    NSUInteger at = [loop indexOfObjectIdenticalTo:view];
    if (loop.count) [self makeFirstResponder:loop[at == NSNotFound ? loop.count - 1 : (at + loop.count - 1) % loop.count]];
}
/* Each window keeps its own undo manager unless its delegate supplies one. */
- (NSUndoManager *)undoManager {
    id<NSWindowDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(windowWillReturnUndoManager:)]) {
        NSUndoManager *u = ((NSUndoManager * (*)(id, SEL, NSWindow *))objc_msgSend)(
            d, @selector(windowWillReturnUndoManager:), self);
        if (u) return u;
    }
    NSUndoManager *u = objc_getAssociatedObject(self, @selector(undoManager));
    if (!u) {
        u = [NSUndoManager new];
        objc_setAssociatedObject(self, @selector(undoManager), u, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return u;
}
/* "x y w h sx sy sw sh": the frame and the screen it was on. */
- (NSString *)stringWithSavedFrame {
    NSRect f = self.frame, s = self.screen ? self.screen.frame : [NSScreen mainScreen].frame;
    return [NSString stringWithFormat:@"%.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f ", f.origin.x, f.origin.y, f.size.width,
                                      f.size.height, s.origin.x, s.origin.y, s.size.width, s.size.height];
}
- (void)setFrameFromString:(NSString *)string {
    NSArray *parts = [[string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
        componentsSeparatedByString:@" "];
    if (parts.count < 4) return;
    NSRect f = NSMakeRect([parts[0] doubleValue], [parts[1] doubleValue], [parts[2] doubleValue], [parts[3] doubleValue]);
    if (f.size.width > 0 && f.size.height > 0) [self setFrame:f display:YES];
}
/* The topmost of our windows under a screen point. */
+ (NSInteger)windowNumberAtPoint:(NSPoint)point belowWindowWithWindowNumber:(NSInteger)below {
    BOOL past = below == 0;
    for (NSWindow *w in [NSApp orderedWindows]) {
        if (!past) {
            past = w.windowNumber == below;
            continue;
        }
        if (w.isVisible && NSPointInRect(point, w.frame)) return w.windowNumber;
    }
    return 0;
}
@end

/* ---- events ---- */

@implementation NSEvent (BittenCompat)
/* Buttons held down now (bit 0 left, bit 1 right), from the events the
 * display has delivered (AppKitEvents.m). */
NSUInteger bn_pressed_buttons;
+ (NSUInteger)pressedMouseButtons { return bn_pressed_buttons; }
+ (NSTimeInterval)doubleClickInterval { return 0.4; }
+ (NSTimeInterval)keyRepeatDelay { return 0.5; }
+ (NSTimeInterval)keyRepeatInterval { return 0.05; }
+ (NSEvent *)eventWithCGEvent:(CGEventRef)event { return nil; }
+ (void)startPeriodicEventsAfterDelay:(NSTimeInterval)delay withPeriod:(NSTimeInterval)period {}
+ (void)stopPeriodicEvents {}
- (CGEventRef)CGEvent { return NULL; }
- (NSInteger)eventNumber { return 0; }
- (float)pressure {
    switch (self.type) {
    case NSEventTypeLeftMouseDown: case NSEventTypeLeftMouseDragged:
    case NSEventTypeRightMouseDown: case NSEventTypeRightMouseDragged: return 1;
    default: return 0;
    }
}
/* Scroll gestures: a wheel here has no phases or momentum. */
- (NSUInteger)phase { return 0; }
- (NSUInteger)momentumPhase { return 0; }
- (BOOL)isDirectionInvertedFromDevice { return NO; }
/* Tracking loops need events delivered while the caller waits; here the
 * loop ends at once, as if the mouse had been released. */
- (void)trackSwipeEventWithOptions:(NSUInteger)options dampenAmountThresholdMin:(CGFloat)minDampenThreshold
                               max:(CGFloat)maxDampenThreshold
                      usingHandler:(void (^)(CGFloat, NSUInteger, BOOL, BOOL *))handler {}
@end

/* ---- view controllers presented as sheets ---- */

static const char kPresentingKey, kSheetWindowKey;

@implementation NSViewController (BittenCompat)
- (NSViewController *)presentingViewController { return objc_getAssociatedObject(self, &kPresentingKey); }
- (void)presentViewControllerAsSheet:(NSViewController *)vc {
    NSWindow *parent = self.view.window;
    NSView *v = vc.view;
    NSSize s = v.fittingSize;
    if (s.width < 1 || s.height < 1) s = v.frame.size;
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, MAX(s.width, 100), MAX(s.height, 60))
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    sheet.contentViewController = vc;
    objc_setAssociatedObject(vc, &kPresentingKey, self, OBJC_ASSOCIATION_ASSIGN);
    objc_setAssociatedObject(vc, &kSheetWindowKey, sheet, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (parent) [parent beginSheet:sheet completionHandler:nil];
    else [sheet makeKeyAndOrderFront:nil];
}
- (void)presentViewControllerAsModalWindow:(NSViewController *)vc { [self presentViewControllerAsSheet:vc]; }
- (void)dismissViewController:(NSViewController *)vc {
    NSWindow *sheet = objc_getAssociatedObject(vc, &kSheetWindowKey);
    if (sheet) {
        if (sheet.sheetParent) [sheet.sheetParent endSheet:sheet];
        [sheet orderOut:nil];
    }
    objc_setAssociatedObject(vc, &kSheetWindowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(vc, &kPresentingKey, nil, OBJC_ASSOCIATION_ASSIGN);
}
- (void)dismissController:(id)sender {
    NSViewController *p = self.presentingViewController;
    if (p) [p dismissViewController:self];
}
@end

/* ---- the application ---- */

@implementation NSApplication (BittenCompat)
/* The Services menu's question; no services here. */
- (id)validRequestorForSendType:(NSPasteboardType)sendType returnType:(NSPasteboardType)returnType { return nil; }
@end

/* ---- drawing variants ---- */

@interface NSImage (BittenDrawInternal)
- (void)_bn_drawInRect:(NSRect)dst fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha;
@end

@implementation NSImage (BittenCompat)
- (void)drawInRect:(NSRect)dst fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha
    respectFlipped:(BOOL)respect hints:(NSDictionary *)hints {
    NSGraphicsContext *g = [NSGraphicsContext currentContext];
    CGContextRef c = g.CGContext;
    if (respect && g.isFlipped && c) {
        /* Upright in a flipped view: flip the image about its own rect. */
        CGContextSaveGState(c);
        CGContextTranslateCTM(c, 0, NSMinY(dst) + NSMaxY(dst));
        CGContextScaleCTM(c, 1, -1);
        /* y now runs up: say so, or what draws by the context's flippedness
         * (symbols, drawing handlers) turns upside down */
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
        [self _bn_drawInRect:dst fromRect:src operation:op fraction:alpha];
        [NSGraphicsContext setCurrentContext:g];
        CGContextRestoreGState(c);
        return;
    }
    [self _bn_drawInRect:dst fromRect:src operation:op fraction:alpha];
}
- (id)layerContentsForContentsScale:(CGFloat)scale {
    NSRect r = NSMakeRect(0, 0, self.size.width, self.size.height);
    return (__bridge id)[self CGImageForProposedRect:&r context:nil hints:nil];
}
- (CGFloat)recommendedLayerContentsScale:(CGFloat)preferred { return preferred > 0 ? preferred : 1; }
@end

@implementation NSBundle (BittenAppKitCompat)
- (NSImage *)imageForResource:(NSImageName)name {
    NSString *path = [self pathForImageResource:name];
    if (path) return [[NSImage alloc] initWithContentsOfFile:path];
    /* then this bundle's asset catalog (framework and package bundles have
     * their own); only the main bundle's lookups go through imageNamed: */
    NSImage *image = bn_asset_catalog_image(self, name);
    return image ?: (self == [NSBundle mainBundle] ? [NSImage imageNamed:name] : nil);
}
- (NSString *)pathForImageResource:(NSImageName)name {
    if (name.pathExtension.length) return [self pathForResource:name ofType:nil];
    for (NSString *ext in @[ @"png", @"pdf", @"jpg", @"jpeg", @"tiff", @"icns", @"svg" ]) {
        NSString *p = [self pathForResource:name ofType:ext];
        if (p) return p;
    }
    return nil;
}
@end

@implementation NSColor (BittenCompat)
- (void)drawSwatchInRect:(NSRect)rect {
    [self setFill];
    NSRectFill(rect);
}
@end

@implementation NSGradient (BittenCompat)
- (instancetype)initWithColors:(NSArray<NSColor *> *)colors atLocations:(const CGFloat *)locations
                    colorSpace:(NSColorSpace *)space {
    NSMutableArray *l = [NSMutableArray array];
    for (NSUInteger i = 0; i < colors.count; i++) [l addObject:@(locations ? locations[i] : 0)];
    return [self initWithColors:colors locations:l];
}
@end

@implementation NSAttributedString (BittenCompat)
- (NSRect)boundingRectWithSize:(NSSize)size options:(NSStringDrawingOptions)options {
    return [self boundingRectWithSize:size options:options context:nil];
}
- (void)drawWithRect:(NSRect)rect options:(NSStringDrawingOptions)options { [self drawInRect:rect]; }
- (void)drawWithRect:(NSRect)rect options:(NSStringDrawingOptions)options context:(id)context {
    [self drawInRect:rect];
}
@end

@implementation NSString (BittenAppKitCompat)
- (NSRect)boundingRectWithSize:(NSSize)size options:(NSStringDrawingOptions)options attributes:(NSDictionary *)attrs {
    return [[[NSAttributedString alloc] initWithString:self attributes:attrs] boundingRectWithSize:size
                                                                                            options:options
                                                                                            context:nil];
}
- (void)drawWithRect:(NSRect)rect options:(NSStringDrawingOptions)options attributes:(NSDictionary *)attrs {
    [self drawInRect:rect withAttributes:attrs];
}
@end

/* ---- display links (QuartzCore's CADisplayLink, looked up at run time) ---- */

/* A view's or window's link follows it: it doesn't fire while it is off
 * screen (CADisplayLink asks -_bn_displayLinkShowing each tick). */
static id display_link(id target, SEL sel, id source) {
    Class c = objc_getClass("CADisplayLink");
    if (!c) return nil;
    return ((id (*)(Class, SEL, id, SEL, id))objc_msgSend)(
        c, sel_registerName("_bn_displayLinkWithTarget:selector:source:"), target, sel, source);
}
@implementation NSView (BittenDisplayLink)
- (id)displayLinkWithTarget:(id)target selector:(SEL)selector { return display_link(target, selector, self); }
- (BOOL)_bn_displayLinkShowing {
    NSWindow *w = self.window;
    return w && w.isVisible && !w.isMiniaturized && !self.isHiddenOrHasHiddenAncestor;
}
@end
@implementation NSWindow (BittenDisplayLink)
- (id)displayLinkWithTarget:(id)target selector:(SEL)selector { return display_link(target, selector, self); }
- (BOOL)_bn_displayLinkShowing { return self.isVisible && !self.isMiniaturized; }
@end
@implementation NSScreen (BittenDisplayLink)
- (id)displayLinkWithTarget:(id)target selector:(SEL)selector { return display_link(target, selector, nil); }
- (NSInteger)maximumFramesPerSecond { return 60; }
- (NSTimeInterval)minimumRefreshInterval { return 1.0 / 60; }
- (NSTimeInterval)maximumRefreshInterval { return 1.0 / 60; }
- (NSTimeInterval)displayUpdateGranularity { return 0; }
- (CGFloat)maximumPotentialExtendedDynamicRangeColorComponentValue { return 1; }
- (CGFloat)maximumExtendedDynamicRangeColorComponentValue { return 1; }
@end

/* ---- standard AppKit string constants & utility functions ---- */

NSString *const NSApplicationLaunchUserNotificationKey = @"NSApplicationLaunchUserNotificationKey";
NSString *const NSCalibratedRGBColorSpace = @"NSCalibratedRGBColorSpace";
NSString *const NSDeviceWhiteColorSpace = @"NSDeviceWhiteColorSpace";
NSString *const NSDeviceCMYKColorSpace = @"NSDeviceCMYKColorSpace";
NSString *const NSNamedColorSpace = @"NSNamedColorSpace";
NSString *const NSPatternColorSpace = @"NSPatternColorSpace";
NSString *const NSCustomColorSpace = @"NSCustomColorSpace";
NSString *const NSControlTextDidChangeNotification = @"NSControlTextDidChangeNotification";
NSString *const NSDocumentTypeDocumentAttribute = @"DocumentType";
NSString *const NSRTFTextDocumentType = @"NSRTF";
NSString *const NSImageNameCaution = @"NSCaution";
NSString *const NSImageNameFolder = @"NSFolder";
NSString *const NSImageNameMultipleDocuments = @"NSMultipleDocuments";
NSString *const NSImageNameQuickLookTemplate = @"NSQuickLookTemplate";
NSString *const NSImageNameShareTemplate = @"NSShareTemplate";
NSString *const NSImageNameStatusAvailable = @"NSStatusAvailable";
NSString *const NSImageNameStatusPartiallyAvailable = @"NSStatusPartiallyAvailable";
NSString *const NSImageNameStatusUnavailable = @"NSStatusUnavailable";
NSString *const NSOutlineViewSelectionDidChangeNotification = @"NSOutlineViewSelectionDidChangeNotification";
NSString *const NSOutlineViewItemWillExpandNotification = @"NSOutlineViewItemWillExpandNotification";
NSString *const NSOutlineViewItemDidExpandNotification = @"NSOutlineViewItemDidExpandNotification";
NSString *const NSOutlineViewItemWillCollapseNotification = @"NSOutlineViewItemWillCollapseNotification";
NSString *const NSOutlineViewItemDidCollapseNotification = @"NSOutlineViewItemDidCollapseNotification";
NSString *const NSOutlineViewSelectionIsChangingNotification = @"NSOutlineViewSelectionIsChangingNotification";
NSString *const NSOutlineViewColumnDidMoveNotification = @"NSOutlineViewColumnDidMoveNotification";
NSString *const NSOutlineViewColumnDidResizeNotification = @"NSOutlineViewColumnDidResizeNotification";
NSString *const NSTableViewColumnDidResizeNotification = @"NSTableViewColumnDidResizeNotification";
NSString *const NSViewAnimationTargetKey = @"NSViewAnimationTargetKey";
NSString *const NSViewAnimationEffectKey = @"NSViewAnimationEffectKey";
NSString *const NSViewAnimationFadeInEffect = @"NSViewAnimationFadeInEffect";
NSString *const NSViewAnimationFadeOutEffect = @"NSViewAnimationFadeOutEffect";
NSString *const NSStringEncodingDetectionAllowLossyKey = @"NSStringEncodingDetectionAllowLossyKey";
NSString *const NSStringEncodingDetectionLikelyLanguageKey = @"NSStringEncodingDetectionLikelyLanguageKey";

BOOL _bn_NSIsEmptyRect(NSRect aRect) __asm__("_NSIsEmptyRect");
BOOL _bn_NSIsEmptyRect(NSRect aRect) {
    return !(aRect.size.width > 0 && aRect.size.height > 0);
}

void NSRectFillListWithColors(const NSRect *rects, NSColor *const *colors, NSInteger count) {
    for (NSInteger i = 0; i < count; i++) {
        if (colors && colors[i]) [colors[i] setFill];
        NSRectFill(rects[i]);
    }
}

NSString *NSFileTypeForHFSTypeCode(uint32_t hfsFileTypeCode) {
    char s[5] = {
        (char)((hfsFileTypeCode >> 24) & 0xff),
        (char)((hfsFileTypeCode >> 16) & 0xff),
        (char)((hfsFileTypeCode >> 8) & 0xff),
        (char)(hfsFileTypeCode & 0xff),
        0,
    };
    return [NSString stringWithFormat:@"'%s'", s];
}
