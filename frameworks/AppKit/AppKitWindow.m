/* NSWindow: its frame, content view and first responder, and showing,
 * ordering and closing it. Its settings, sheets and child windows are in
 * AppKitWindowState.m, drawing it in AppKitWindowDisplay.m. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <malloc/malloc.h>
#import "AppKitInternal.h"
#import "AppKitMenuBar.h"

void bitten_display_move(uint32_t window, double x, double y);

NSMutableArray<NSWindow *> *bn_all_windows;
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
@interface NSApplication (BittenOcclusion)
- (void)_bn_occlusionChanged;
@end
@implementation BNFrameView
@end

@implementation NSWindow {
    NSColor *_backgroundColor;
    BNFrameView *_frameView;
    BOOL _made; /* initWithContentRect:... is over */
    NSUInteger _front; /* higher than those of windows ordered front before it */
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
        if (!bn_all_windows) bn_all_windows = [NSMutableArray array];
        [bn_all_windows addObject:self];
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
    if (style & NSWindowStyleMaskFullScreen) return 0;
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
    if ((_styleMask ^ m) & NSWindowStyleMaskFullScreen) bn_menu_bar_changed();
    _styleMask = m;
    _frameView.frame = NSMakeRect(0, 0, _frame.size.width, _frame.size.height);
    [self _bn_layoutTitleBar];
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
/* A titled window's top edge stays on the screen, below the menu bar. */
- (NSRect)_bn_constrained:(NSRect)frame {
    BOOL titled = _styleMask & NSWindowStyleMaskTitled && !(_styleMask & NSWindowStyleMaskFullScreen) && !self.sheetParent;
    return titled ? [self constrainFrameRect:frame toScreen:self.screen] : frame;
}
- (void)setFrame:(NSRect)frame display:(BOOL)flag {
    if (_visible && !NSEqualSizes(frame.size, _frame.size)) frame = [self _bn_constrained:frame];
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
    [self _bn_layoutTitleBar];
    _contentView.frame = [self _bn_contentViewFrame];
    if (resized) {
        [_contentView layoutSubtreeIfNeeded]; /* who hears of it looks at frames */
        if ([_delegate respondsToSelector:@selector(windowDidResize:)])
            [_delegate windowDidResize:[NSNotification notificationWithName:NSWindowDidResizeNotification
                                                                     object:self userInfo:nil]];
        [self _post:NSWindowDidResizeNotification];
    }
    if (moved) bitten_display_move((uint32_t)self.windowNumber, frame.origin.x, NSMaxY([NSScreen mainScreen].frame) -
                                   NSMaxY(bn_desktop_area(NULL) ? self._bn_clientRect : frame));
    if (moved) [self _bn_tell:NSWindowDidMoveNotification delegate:@selector(windowDidMove:)];
    if (flag) [self display];
}
/* The constraints of a window's content that go before the window's own size
 * set it, now and as they change; its top left corner stays. */
- (BOOL)_bn_followsContent {
    return _made && !(_styleMask & NSWindowStyleMaskFullScreen) && _frame.size.width > 0 && _frame.size.height > 0;
}
- (void)_bn_contentWantsClientSize:(NSSize)size {
    NSSize now = _frameView.frame.size;
    NSRect f = _frame;
    f.size.width += size.width - now.width;
    f.size.height += size.height - now.height;
    f.origin.y -= size.height - now.height;
    [self setFrame:f display:NO];
    _frameView.needsDisplay = YES;
}
- (void)setContentSize:(NSSize)size {
    NSRect f = [self frameRectForContentRect:NSMakeRect(_frame.origin.x, _frame.origin.y, size.width, size.height)];
    [self setFrame:f display:YES];
}
- (void)center {
    NSRect s = [NSScreen mainScreen].visibleFrame;
    [self setFrameOrigin:NSMakePoint(s.origin.x + (s.size.width - _frame.size.width) / 2,
                                     s.origin.y + (s.size.height - _frame.size.height) / 2)];
}
- (void)orderFront:(id)sender {
    if (getenv("BITTEN_EVENT_DEBUG") && !_visible)
        fprintf(stderr, "bitten: window %s %s ordered front\n", object_getClassName(self), NSStringFromRect(_frame).UTF8String);
    BOOL was = _visible;
    if (!was) {
        NSRect on = [self _bn_constrained:_frame];
        if (!NSEqualRects(on, _frame)) [self setFrame:on display:NO];
    }
    _visible = YES;
    if (!was) bn_tree_visibility(_frameView, YES);
    static NSUInteger fronts;
    _front = ++fronts;
    [self _bn_orderFrontOnDisplay]; /* first: the display makes the window with its first frame */
    [self display];
    for (NSWindow *child in self.childWindows)         /* they stay in front of it */
        if (child.isVisible) [child orderFront:nil];
    if (was) return;
    static const char kShown;
    if (!objc_getAssociatedObject(self, &kShown)) {
        objc_setAssociatedObject(self, &kShown, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSView *first = self.firstResponder == self ? self.initialFirstResponder : nil;
        /* With none set, a content view that takes the keyboard. */
        if (self.firstResponder == self && !first && self.contentView.acceptsFirstResponder) first = self.contentView;
        if (first) [self makeFirstResponder:first];
    }
    [self _bn_occlusionChanged];
}
- (void)makeKeyAndOrderFront:(id)sender {
    if (getenv("BITTEN_EVENT_DEBUG")) {
        fprintf(stderr, "bitten: window %s made key from", object_getClassName(self));
        bn_debug_callers();
    }
    NSWindow *sheet = self.attachedSheet;
    if (sheet) { /* it stays in front and has the keyboard */
        [self orderFront:sender];
        if (self.canBecomeMainWindow) [self _bn_becomeMain];
        [sheet makeKeyAndOrderFront:sender];
        return;
    }
    if (self.canBecomeKeyWindow) [self _bn_makeKeyOnDisplay];
    [self orderFront:sender];
    if (self.canBecomeKeyWindow) [self _bn_becomeKey]; /* a list of completions, say, leaves the keyboard where it is */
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
    for (NSWindow *w in [bn_all_windows copy])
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
    if (_styleMask & NSWindowStyleMaskFullScreen) bn_menu_bar_changed();
    [self _bn_tell:NSWindowDidChangeOcclusionStateNotification delegate:@selector(windowDidChangeOcclusionState:)];
    [NSApp _bn_occlusionChanged];
}
- (void)_bn_resignKey {
    if (!_key) return;
    _key = NO;
    [self _bn_ringChanged];
    [self _bn_sendStyle];
    [self resignKeyWindow];
    NSNotification *n = [NSNotification notificationWithName:NSWindowDidResignKeyNotification object:self userInfo:nil];
    if ([_delegate respondsToSelector:@selector(windowDidResignKey:)]) [_delegate windowDidResignKey:n];
    [[NSNotificationCenter defaultCenter] postNotification:n];
}
- (void)_bn_becomeKey {
    if (_key) return;
    NSWindow *sheet = self.attachedSheet;
    if (sheet.canBecomeKeyWindow && sheet->_visible) {
        [sheet _bn_becomeKey];
        return;
    }
    for (NSWindow *w in [bn_all_windows copy])
        if (w != self) [w _bn_resignKey];
    _key = YES;
    [self _bn_ringChanged];
    [self _bn_makeKeyOnDisplay];
    [self _bn_sendStyle];
    [self becomeKeyWindow];
    NSNotification *n = [NSNotification notificationWithName:NSWindowDidBecomeKeyNotification object:self userInfo:nil];
    if ([_delegate respondsToSelector:@selector(windowDidBecomeKey:)]) [_delegate windowDidBecomeKey:n];
    [[NSNotificationCenter defaultCenter] postNotification:n];
    if (self.canBecomeMainWindow) [self _bn_becomeMain];
}
/* A key window that goes away passes key status to the frontmost window
 * left that takes it (the main window, usually). */
- (void)_bn_passKeyOn {
    if (!_key) return;
    [self _bn_resignKey];
    NSWindow *next = nil;
    for (NSWindow *w in bn_all_windows)
        if (w != self && w->_visible && (w->_styleMask & NSWindowStyleMaskTitled) && w.canBecomeKeyWindow &&
            (!next || w->_front > next->_front)) next = w;
    [next _bn_becomeKey];
}
- (void)orderOut:(id)sender {
    BOOL was = _visible;
    if (_visible) bn_tree_visibility(_frameView, NO);
    _visible = NO;
    [self _bn_closeDisplay];
    [self _bn_resignMain];
    [self _bn_passKeyOn];
    if (was) [self _bn_occlusionChanged];
    [self _bn_sheetGone];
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
    [self _bn_sheetGone];
    [bn_all_windows removeObject:self];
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
