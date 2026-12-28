/* NSPopover: a borderless child window beside the view it is shown from. */
#import <AppKit/AppKit.h>
#include <unistd.h>

static NSMutableArray<NSPopover *> *shown_popovers;

@implementation NSPopover {
    NSViewController *_contentViewController;
    NSSize _contentSize;
    NSPopoverBehavior _behavior;
    BOOL _animates, _shown, _hidesDetachedWindowOnDeactivate;
    NSAppearance *_appearance;
    NSWindow *_window;
    __weak id<NSPopoverDelegate> _delegate;
    NSRect _positioningRect;
    __weak NSView *_anchorView;
    NSRectEdge _edge;
    BOOL _placing;
}
- (instancetype)init {
    self = [super init];
    _animates = YES;
    return self;
}
- (NSViewController *)contentViewController { return _contentViewController; }
- (void)setContentViewController:(NSViewController *)vc { _contentViewController = vc; }
- (NSSize)contentSize {
    if (_contentSize.width > 0 || _contentSize.height > 0) return _contentSize;
    NSSize p = _contentViewController.preferredContentSize;
    return p.width > 0 ? p : _contentViewController.view.frame.size;
}
- (void)setContentSize:(NSSize)s {
    _contentSize = s;
    if (_window) {
        NSRect f = _window.frame;
        f.size = s;
        [_window setFrame:[self _bn_frameForSize:s] display:YES];
    }
}
/* Where the popover goes for a size: beside its anchor on the chosen edge,
 * centred along it, kept on the screen. */
- (NSRect)_bn_frameForSize:(NSSize)size {
    NSView *view = _anchorView;
    NSWindow *parent = view.window;
    if (!parent) return _window ? (NSRect){_window.frame.origin, size} : (NSRect){NSZeroPoint, size};
    NSRect rect = _positioningRect;
    NSRect anchor = [parent convertRectToScreen:[view convertRect:NSIsEmptyRect(rect) ? view.bounds : rect toView:nil]];
    NSPoint o;
    switch (_edge) {
    case NSRectEdgeMinX: o = NSMakePoint(NSMinX(anchor) - size.width, NSMidY(anchor) - size.height / 2); break;
    case NSRectEdgeMaxX: o = NSMakePoint(NSMaxX(anchor), NSMidY(anchor) - size.height / 2); break;
    case NSRectEdgeMaxY: o = NSMakePoint(NSMidX(anchor) - size.width / 2, NSMaxY(anchor)); break;
    default: o = NSMakePoint(NSMidX(anchor) - size.width / 2, NSMinY(anchor) - size.height); break;
    }
    NSRect screen = [NSScreen mainScreen].visibleFrame;
    o.x = MAX(NSMinX(screen), MIN(o.x, NSMaxX(screen) - size.width));
    o.y = MAX(NSMinY(screen), MIN(o.y, NSMaxY(screen) - size.height));
    return (NSRect){o, size};
}
/* The content changed the popover window's size: back beside the anchor. */
- (void)_bn_windowResized:(NSNotification *)n {
    if (_placing || !_shown) return;
    _placing = YES;
    NSRect f = [self _bn_frameForSize:_window.frame.size];
    if (!NSEqualPoints(f.origin, _window.frame.origin)) [_window setFrameOrigin:f.origin];
    _placing = NO;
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
    NSSize size = self.contentSize;
    NSPoint o = [self _bn_frameForSize:size].origin;
    if (!_window) {
        _window = [[NSPanel alloc] initWithContentRect:NSMakeRect(o.x, o.y, size.width, size.height)
                                             styleMask:NSWindowStyleMaskBorderless
                                               backing:NSBackingStoreBuffered
                                                 defer:NO];
        _window.releasedWhenClosed = NO;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(_bn_windowResized:)
                                                     name:NSWindowDidResizeNotification object:_window];
    } else {
        [_window setFrame:NSMakeRect(o.x, o.y, size.width, size.height) display:NO];
    }
    _window.appearance = self.effectiveAppearance;
    _window.contentViewController = _contentViewController;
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
    if (item.view.window) [self showRelativeToRect:item.view.bounds ofView:item.view preferredEdge:NSRectEdgeMinY];
}
@end

void bn_popovers_mouse_down(NSWindow *window) {
    for (NSPopover *p in [shown_popovers copy]) [p _bn_clickedIn:window];
}
