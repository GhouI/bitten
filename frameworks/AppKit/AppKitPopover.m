/* NSPopover: a child window beside the view it is shown from, with an arrow
 * to it. */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <unistd.h>

extern NSSize bn_layout_size_near(NSView *content, NSSize size); /* AppKitLayoutPass.m */

static NSMutableArray<NSPopover *> *shown_popovers;
static const CGFloat kArrow = 13, kArrowHalf = 13, kRadius = 9;

@interface NSPopover (BittenFrame)
- (void)_bn_checkContentSize;
@end

/* The popover's shape, with its content inside. */
@interface BNPopoverFrame : NSView {
  @public
    NSRectEdge _side;   /* of the frame, in its own coordinates, that has the arrow */
    CGFloat _tip;       /* where along that side */
    NSView *_holder;    /* cuts the content to the shape's corners */
    __weak NSPopover *_popover;
}
@end
@implementation BNPopoverFrame
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    _holder = [[NSView alloc] initWithFrame:frame];
    _holder.wantsLayer = YES;
    _holder.layer.cornerRadius = kRadius;
    _holder.layer.masksToBounds = YES;
    [self addSubview:_holder];
    return self;
}
- (NSRect)_bn_body {
    NSRect r = self.bounds;
    if (_side == NSRectEdgeMinX || _side == NSRectEdgeMaxX) r.size.width -= kArrow;
    else r.size.height -= kArrow;
    if (_side == NSRectEdgeMinX) r.origin.x += kArrow;
    if (_side == NSRectEdgeMinY) r.origin.y += kArrow;
    return r;
}
- (void)_bn_place {
    NSRect body = self._bn_body;
    body.size.width = MAX(0, body.size.width);
    body.size.height = MAX(0, body.size.height);
    _holder.frame = body;
    self.needsDisplay = YES;
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self _bn_place];
}
- (void)resizeSubviewsWithOldSize:(NSSize)old {}
- (void)viewWillDraw {
    [super viewWillDraw];
    [_popover _bn_checkContentSize];
}
- (void)drawRect:(NSRect)dirty {
    NSRect b = NSInsetRect(self._bn_body, 0.5, 0.5);
    BOOL across = _side == NSRectEdgeMinY || _side == NSRectEdgeMaxY;
    CGFloat end = across ? NSMaxX(b) : NSMaxY(b), start = across ? NSMinX(b) : NSMinY(b);
    CGFloat tip = MAX(start + kRadius + kArrowHalf, MIN(_tip, end - kRadius - kArrowHalf));
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:b xRadius:kRadius yRadius:kRadius];
    NSBezierPath *arrow = [NSBezierPath bezierPath], *edge = [NSBezierPath bezierPath];
    BOOL low = _side == NSRectEdgeMinX || _side == NSRectEdgeMinY;
    CGFloat base = across ? (low ? NSMinY(b) : NSMaxY(b)) : (low ? NSMinX(b) : NSMaxX(b)), out = low ? -kArrow + 1 : kArrow - 1;
    NSPoint (^at)(CGFloat, CGFloat) = ^(CGFloat along, CGFloat away) {
        return across ? NSMakePoint(along, away) : NSMakePoint(away, along);
    };
    for (NSBezierPath *p in @[ arrow, edge ]) {
        CGFloat in = p == arrow ? (low ? 1 : -1) : 0;      /* the fill covers the body's own edge */
        [p moveToPoint:at(tip - kArrowHalf, base + in)];
        if (in) [p lineToPoint:at(tip - kArrowHalf, base)];
        [p curveToPoint:at(tip, base + out) controlPoint1:at(tip - kArrowHalf * 0.5, base) controlPoint2:at(tip - 4, base + out)];
        [p curveToPoint:at(tip + kArrowHalf, base) controlPoint1:at(tip + 4, base + out) controlPoint2:at(tip + kArrowHalf * 0.5, base)];
        if (in) [p lineToPoint:at(tip + kArrowHalf, base + in)];
    }
    NSColor *line = NSColor.separatorColor;
    [NSColor.windowBackgroundColor setFill];
    [shape fill];
    [line setStroke];
    [shape stroke];
    [NSColor.windowBackgroundColor setFill];
    [arrow fill];
    [edge stroke];
}
@end

@interface BNPopoverWindow : NSPanel
@end
@implementation BNPopoverWindow
@end

/* A program that puts the insertion point back in the window a popover
 * points into types there again. */
void bn_popovers_give_back_key(NSWindow *window) {
    NSWindow *key = NSApp.keyWindow;
    if ([key isKindOfClass:[BNPopoverWindow class]] && key.parentWindow == window) [window makeKeyWindow];
}

@implementation NSPopover {
    NSViewController *_contentViewController;
    NSSize _contentSize;
    NSPopoverBehavior _behavior;
    BOOL _animates, _shown, _hidesDetachedWindowOnDeactivate;
    NSAppearance *_appearance;
    NSWindow *_window;
    BNPopoverFrame *_frame;
    __weak id<NSPopoverDelegate> _delegate;
    NSRect _positioningRect;
    __weak NSView *_anchorView;
    NSRectEdge _edge;
    BOOL _placing, _checking;
}
- (instancetype)init {
    self = [super init];
    _animates = YES;
    return self;
}
- (NSViewController *)contentViewController { return _contentViewController; }
- (void)setContentViewController:(NSViewController *)vc {
    if (vc == _contentViewController) return;
    [_contentViewController.viewIfLoaded removeFromSuperview];
    _contentViewController = vc;
    if (_shown) [self _bn_showContent];
}
/* The size given, or the content's own; the content's constraints go first. */
- (NSSize)contentSize {
    if (!_contentViewController) return _contentSize;
    NSView *view = _contentViewController.view;
    NSSize size = _contentSize, preferred = _contentViewController.preferredContentSize;
    if (size.width <= 0 && size.height <= 0) size = preferred.width > 0 ? preferred : view.frame.size;
    return bn_layout_size_near(view, size);
}
- (void)setContentSize:(NSSize)s {
    _contentSize = s;
    if (_shown) [self _bn_placeForSize:self.contentSize];
}
- (void)_bn_checkContentSize {
    if (_checking || !_shown) return;
    _checking = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_checking = NO;
        if (!self->_shown) return;
        NSSize now = self->_frame->_holder.frame.size, want = self.contentSize;
        if (fabs(now.width - want.width) > 0.5 || fabs(now.height - want.height) > 0.5) [self _bn_placeForSize:want];
    });
}
/* Puts the window for a content of this size beside its anchor: on the edge
 * asked for (the view's own: a flipped view's greatest y is its bottom), or
 * where that has no room on the opposite one, or on a side; centred along it
 * as far as the screen allows, the arrow at the anchor's middle. */
- (void)_bn_placeForSize:(NSSize)size {
    NSView *view = _anchorView;
    NSWindow *parent = view.window;
    NSRect anchor = {_window.frame.origin, NSZeroSize}, screen = (parent.screen ?: [NSScreen mainScreen]).visibleFrame;
    if (parent)
        anchor = [parent convertRectToScreen:[view convertRect:NSIsEmptyRect(_positioningRect) ? view.bounds : _positioningRect
                                                        toView:nil]];
    NSRectEdge first = _edge;
    if (view.isFlipped && (first == NSRectEdgeMinY || first == NSRectEdgeMaxY))
        first = first == NSRectEdgeMinY ? NSRectEdgeMaxY : NSRectEdgeMinY;
    const NSRectEdge order[] = {first, (NSRectEdge)((first + 2) % 4), (NSRectEdge)((first + 1) % 4), (NSRectEdge)((first + 3) % 4)};
    NSRectEdge edge = first;
    for (int i = 0; i < 4; i++) {
        CGFloat room = 0, need = (order[i] == NSRectEdgeMinX || order[i] == NSRectEdgeMaxX ? size.width : size.height) + kArrow;
        switch (order[i]) {
        case NSRectEdgeMinX: room = NSMinX(anchor) - NSMinX(screen); break;
        case NSRectEdgeMaxX: room = NSMaxX(screen) - NSMaxX(anchor); break;
        case NSRectEdgeMinY: room = NSMinY(anchor) - NSMinY(screen); break;
        case NSRectEdgeMaxY: room = NSMaxY(screen) - NSMaxY(anchor); break;
        }
        if (room >= need) {
            edge = order[i];
            break;
        }
    }
    NSRect f = {NSZeroPoint, size};
    if (edge == NSRectEdgeMinX || edge == NSRectEdgeMaxX) {
        f.size.width += kArrow;
        f.origin = NSMakePoint(edge == NSRectEdgeMinX ? NSMinX(anchor) - f.size.width : NSMaxX(anchor), NSMidY(anchor) - f.size.height / 2);
    } else {
        f.size.height += kArrow;
        f.origin = NSMakePoint(NSMidX(anchor) - f.size.width / 2, edge == NSRectEdgeMinY ? NSMinY(anchor) - f.size.height : NSMaxY(anchor));
    }
    f.origin.x = round(MAX(NSMinX(screen), MIN(f.origin.x, NSMaxX(screen) - f.size.width)));
    f.origin.y = round(MAX(NSMinY(screen), MIN(f.origin.y, NSMaxY(screen) - f.size.height)));
    BOOL was = _placing;
    _placing = YES;
    if (!_window) [self _bn_makeWindow:f];
    _frame->_side = (NSRectEdge)((edge + 2) % 4);          /* the arrow is on the side facing the anchor */
    _frame->_tip = edge == NSRectEdgeMinX || edge == NSRectEdgeMaxX ? NSMidY(anchor) - NSMinY(f) : NSMidX(anchor) - NSMinX(f);
    [_window setFrame:f display:NO];
    [_frame _bn_place];
    _placing = was;
}
- (void)_bn_makeWindow:(NSRect)f {
    _window = [[BNPopoverWindow alloc] initWithContentRect:f styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered
                                                     defer:NO];
    _window.releasedWhenClosed = NO;
    _window.opaque = NO;
    _window.backgroundColor = NSColor.clearColor;
    _frame = [[BNPopoverFrame alloc] initWithFrame:(NSRect){NSZeroPoint, f.size}];
    _frame->_popover = self;
    _window.contentView = _frame;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_bn_windowResized:)
                                                 name:NSWindowDidResizeNotification object:_window];
}
- (void)_bn_showContent {
    NSView *view = _contentViewController.view;
    [self _bn_placeForSize:self.contentSize];
    if (view.superview != _frame->_holder) {
        view.translatesAutoresizingMaskIntoConstraints = YES;
        view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        view.frame = _frame->_holder.bounds;
        [_frame->_holder addSubview:view];
    }
}
/* The program changed the window's size: back beside the anchor. */
- (void)_bn_windowResized:(NSNotification *)n {
    if (_placing || !_shown) return;
    _contentSize = _frame->_holder.frame.size;
    [self _bn_placeForSize:_contentSize];
}
- (NSPopoverBehavior)behavior { return _behavior; }
- (void)setBehavior:(NSPopoverBehavior)b { _behavior = b; }
- (BOOL)animates { return _animates; }
- (void)setAnimates:(BOOL)b { _animates = b; }
- (NSAppearance *)appearance { return _appearance; }
- (void)setAppearance:(NSAppearance *)a { _appearance = a; }
- (NSAppearance *)effectiveAppearance { return _appearance ?: [NSApp effectiveAppearance]; }
- (id<NSPopoverDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSPopoverDelegate>)d { _delegate = d; }
- (BOOL)isShown { return _shown; }
- (BOOL)isDetached { return NO; }
- (NSRect)positioningRect { return _positioningRect; }
- (void)setPositioningRect:(NSRect)r { _positioningRect = r; }
- (BOOL)hidesDetachedWindowOnDeactivate { return _hidesDetachedWindowOnDeactivate; }
- (void)setHidesDetachedWindowOnDeactivate:(BOOL)b { _hidesDetachedWindowOnDeactivate = b; }
- (void)showRelativeToRect:(NSRect)rect ofView:(NSView *)view preferredEdge:(NSRectEdge)edge {
    NSWindow *parent = view.window;
    if (!parent || !_contentViewController) return;
    id<NSPopoverDelegate> d = _delegate;
    [[NSNotificationCenter defaultCenter] postNotificationName:NSPopoverWillShowNotification object:self];
    _positioningRect = rect;
    _anchorView = view;
    _edge = edge;
    [self _bn_showContent];
    _window.appearance = self.effectiveAppearance;
    [parent addChildWindow:_window ordered:NSWindowAbove];
    [_window makeKeyAndOrderFront:nil];
    _shown = YES;
    if (!shown_popovers) shown_popovers = [NSMutableArray array];
    if (![shown_popovers containsObject:self]) [shown_popovers addObject:self];
    if ([d respondsToSelector:@selector(popoverDidShow:)])
        [d popoverDidShow:[NSNotification notificationWithName:NSPopoverDidShowNotification object:self]];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSPopoverDidShowNotification object:self];
}
- (void)close {
    if (!_shown) return;
    NSPopover *keep = self;  /* only the list may hold it */
    [shown_popovers removeObject:keep];
    id<NSPopoverDelegate> d = _delegate;
    [[NSNotificationCenter defaultCenter] postNotificationName:NSPopoverWillCloseNotification object:self];
    [_window.parentWindow removeChildWindow:_window];
    [_window orderOut:nil];
    _shown = NO;
    if ([d respondsToSelector:@selector(popoverDidClose:)])
        [d popoverDidClose:[NSNotification notificationWithName:NSPopoverDidCloseNotification object:self]];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSPopoverDidCloseNotification object:self];
}
/* A click outside puts a transient popover away; a semitransient one goes
 * when the click is in the window it points into. */
- (void)_bn_clickedIn:(NSWindow *)window {
    for (NSWindow *w = window; w; w = w.parentWindow) if (w == _window) return;
    if (_behavior == NSPopoverBehaviorTransient || (_behavior == NSPopoverBehaviorSemitransient && window == _anchorView.window))
        [self performClose:nil];
}
- (void)performClose:(id)sender {
    id<NSPopoverDelegate> d = _delegate;
    if ([d respondsToSelector:@selector(popoverShouldClose:)] && ![d popoverShouldClose:self]) return;
    [self close];
}
- (void)showRelativeToToolbarItem:(NSToolbarItem *)item {
    NSView *view = item.view;
    if (view.window)
        [self showRelativeToRect:view.bounds ofView:view preferredEdge:view.isFlipped ? NSRectEdgeMaxY : NSRectEdgeMinY];
}
@end

void bn_popovers_mouse_down(NSWindow *window) {
    for (NSPopover *p in [shown_popovers copy]) [p _bn_clickedIn:window];
}
