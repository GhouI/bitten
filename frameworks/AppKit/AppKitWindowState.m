/* NSWindow's settings and the calls programs seldom make: titlebar and tabbing
 * options, levels, collection behaviour, size limits, frame autosave (in user
 * defaults, as AppKit keeps it), sheets, child windows, and conversions to the
 * screen. There is one screen and no window server stacking, so much of this
 * is state that reads back as set; sizes and frames are honoured. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <float.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#import "AppKitInternal.h"
#import "AppKitAssociated.h"

@interface NSWindow (BittenBacking)
- (CGContextRef)_bn_backingContext;
- (NSRect)_bn_clientRect;
- (void)_bn_present:(CGContextRef)c rect:(NSRect)dirty full:(BOOL)full;
@end

@interface NSScreen (BittenDevice)
@property (readonly) NSDictionary *deviceDescription;
@end
@interface NSView (BittenOldDragging)
- (void)dragImage:(NSImage *)image at:(NSPoint)at offset:(NSSize)offset event:(NSEvent *)event
       pasteboard:(NSPasteboard *)pasteboard source:(id)source slideBack:(BOOL)slide;
@end

static BOOL allows_tabbing = YES;
static const char props_key;

@interface BNWeakBox : NSObject {
@public
    __weak id value;
}
@end
@implementation BNWeakBox
+ (instancetype)boxWith:(id)obj {
    if (!obj) return nil;
    BNWeakBox *b = [BNWeakBox new];
    b->value = obj;
    return b;
}
@end

/* Per-window values, keyed by property name. */
static NSMutableDictionary *props(NSWindow *w) {
    NSMutableDictionary *d = objc_getAssociatedObject(w, &props_key);
    if (!d) {
        d = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(w, &props_key, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return d;
}
static id get(NSWindow *w, NSString *k) { return props(w)[k]; }
static void set(NSWindow *w, NSString *k, id v) {
    if (v) props(w)[k] = v;
    else [props(w) removeObjectForKey:k];
}
static BOOL getb(NSWindow *w, NSString *k, BOOL dflt) {
    NSNumber *n = get(w, k);
    return n ? n.boolValue : dflt;
}
static NSInteger geti(NSWindow *w, NSString *k, NSInteger dflt) {
    NSNumber *n = get(w, k);
    return n ? n.integerValue : dflt;
}
static NSSize gets(NSWindow *w, NSString *k, NSSize dflt) {
    NSValue *v = get(w, k);
    return v ? v.sizeValue : dflt;
}

#define BOOL_PROP(getter, setter, key, dflt)                                   \
    -(BOOL)getter { return getb(self, @key, dflt); }                           \
    -(void)setter:(BOOL)v { set(self, @key, @(v)); }
#define INT_PROP(type, getter, setter, key, dflt)                              \
    -(type)getter { return (type)geti(self, @key, (NSInteger)(dflt)); }        \
    -(void)setter:(type)v { set(self, @key, @((NSInteger)v)); }
#define OBJ_PROP(type, getter, setter, key)                                    \
    -(type)getter { return get(self, @key); }                                  \
    -(void)setter:(type)v { set(self, @key, v); }
#define SIZE_PROP(getter, setter, key, dflt)                                   \
    -(NSSize)getter { return gets(self, @key, dflt); }                         \
    -(void)setter:(NSSize)v { set(self, @key, [NSValue valueWithSize:v]); }

static NSString *autosave_key(NSString *name) { return [@"NSWindow Frame " stringByAppendingString:name]; }

static const char default_button_key;
/* A button answers to its own key, not its cell's. */
static void set_key(NSButtonCell *cell, NSString *key) {
    cell.keyEquivalent = key;
    if ([cell.controlView isKindOfClass:[NSButton class]]) ((NSButton *)cell.controlView).keyEquivalent = key;
}

/* What the Dock shows of a minimized window; there is no Dock. */
static const char kMiniImageKey, kMiniTitleKey;

/* The display draws the title bar and its buttons, and takes the clicks on
 * them: these views say where they are, and hold what a program adds. */
@interface BNTitleBarButton : NSButton
@end
@interface BNTitleBarContainer : NSView
@end
@interface BNTitleBar : BNTitleBarContainer
@end
@implementation BNTitleBarContainer
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    return [hit isKindOfClass:[BNTitleBarContainer class]] || [hit isKindOfClass:[BNTitleBarButton class]] ? nil : hit;
}
@end
@implementation BNTitleBar
@end
@implementation BNTitleBarButton
- (void)drawRect:(NSRect)rect {}
- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    [self.window _bn_sendStyle];
}
@end
@implementation BNTitleBarContainer (Hiding)
- (void)viewDidHide { [super viewDidHide]; [self.window _bn_sendStyle]; }
- (void)viewDidUnhide { [super viewDidUnhide]; [self.window _bn_sendStyle]; }
@end

@implementation NSWindow (BittenWindowState)
/* Legacy drawing selectors retained for ABI compatibility with macOS apps. */
- (void)useOptimizedDrawing:(BOOL)flag { (void)flag; }
BOOL_PROP(allowsConcurrentViewDrawing, setAllowsConcurrentViewDrawing, "allowsConcurrentViewDrawing", YES)
BOOL_PROP(isAutodisplay, setAutodisplay, "autodisplay", YES)
BOOL_PROP(isOneShot, setOneShot, "oneShot", NO)
BOOL_PROP(preservesContentDuringLiveResize, setPreservesContentDuringLiveResize, "preservesContentDuringLiveResize", YES)
BOOL_PROP(displaysWhenScreenProfileChanges, setDisplaysWhenScreenProfileChanges, "displaysWhenScreenProfileChanges", NO)
- (void)disableFlushWindow {
    NSInteger depth = geti(self, @"flushDisabledDepth", 0);
    set(self, @"flushDisabledDepth", @(depth + 1));
}
- (void)enableFlushWindow {
    NSInteger depth = geti(self, @"flushDisabledDepth", 0);
    if (depth > 0) set(self, @"flushDisabledDepth", @(depth - 1));
}
- (BOOL)isFlushWindowDisabled { return geti(self, @"flushDisabledDepth", 0) > 0; }
- (void)flushWindow {
    if (!self.isFlushWindowDisabled) [self displayIfNeeded];
}
- (void)flushWindowIfNeeded {
    if (!self.isFlushWindowDisabled && self.viewsNeedDisplay) [self displayIfNeeded];
}
- (void)disableScreenUpdatesUntilFlush {}

+ (BOOL)allowsAutomaticWindowTabbing { return allows_tabbing; }
+ (void)setAllowsAutomaticWindowTabbing:(BOOL)allows { allows_tabbing = allows; }
+ (NSWindowUserTabbingPreference)userTabbingPreference { return NSWindowUserTabbingPreferenceManual; }

INT_PROP(NSWindowTabbingMode, tabbingMode, setTabbingMode, "tabbingMode", NSWindowTabbingModeAutomatic)
- (NSWindowTabbingIdentifier)tabbingIdentifier { return get(self, @"tabbingIdentifier") ?: @""; }
- (void)setTabbingIdentifier:(NSWindowTabbingIdentifier)v { set(self, @"tabbingIdentifier", [v copy]); }
INT_PROP(NSWindowTitleVisibility, titleVisibility, setTitleVisibility, "titleVisibility", NSWindowTitleVisible)
BOOL_PROP(titlebarAppearsTransparent, setTitlebarAppearsTransparent, "titlebarAppearsTransparent", NO)
INT_PROP(NSTitlebarSeparatorStyle, titlebarSeparatorStyle, setTitlebarSeparatorStyle, "titlebarSeparatorStyle",
         NSTitlebarSeparatorStyleAutomatic)
- (NSWindowToolbarStyle)toolbarStyle { return (NSWindowToolbarStyle)[get(self, @"toolbarStyle") integerValue]; }
- (void)setToolbarStyle:(NSWindowToolbarStyle)s {
    CGFloat before = self._bn_toolbarHeight;
    set(self, @"toolbarStyle", @(s));
    if (self.toolbar) [self _bn_toolbarChangedFrom:before];
}
- (NSToolbar *)toolbar { return get(self, @"toolbar"); }
- (void)setToolbar:(NSToolbar *)t {
    CGFloat before = self._bn_toolbarHeight;
    set(self, @"toolbar", t);
    [t _bn_setWindow:self];
    [self _bn_toolbarChangedFrom:before];
}
/* The content keeps its size, and the window's top its place. */
- (void)_bn_toolbarChangedFrom:(CGFloat)before {
    CGFloat more = self._bn_toolbarHeight - before;
    NSRect f = self.frame;
    f.origin.y -= more;
    f.size.height += more;
    if (more) [self setFrame:f display:self.isVisible];
    /* in a full-size-content window it moves below the title strip instead */
    else self.contentView.frame = [self _bn_contentViewFrame];
    if (self.isVisible) [self _bn_scheduleDisplay];
}
- (NSString *)subtitle { return get(self, @"subtitle") ?: @""; }
- (void)setSubtitle:(NSString *)v { set(self, @"subtitle", [v copy]); }
INT_PROP(NSWindowCollectionBehavior, collectionBehavior, setCollectionBehavior, "collectionBehavior",
         NSWindowCollectionBehaviorDefault)
INT_PROP(NSWindowLevel, level, setLevel, "level", NSNormalWindowLevel)
BOOL_PROP(isOpaque, setOpaque, "opaque", YES)
BOOL_PROP(hasShadow, setHasShadow, "hasShadow", YES)
- (CGFloat)alphaValue {
    NSNumber *n = get(self, @"alphaValue");
    return n ? n.doubleValue : 1.0;
}
- (void)setAlphaValue:(CGFloat)v {
    CGFloat old = self.alphaValue;
    set(self, @"alphaValue", @(v));
    if (getenv("BITTEN_EVENT_DEBUG") && old != v) {
        fprintf(stderr, "bitten: window %s alpha %g -> %g visible %d from", object_getClassName(self), old, v, self.isVisible);
        bn_debug_callers();
    }
    /* a window that became (in)visible this way is shown or taken away */
    if ((old <= 0) != (v <= 0) && self.isVisible) [self _bn_scheduleDisplay];
}
BOOL_PROP(isMovable, setMovable, "movable", YES)
- (NSColorSpace *)colorSpace { return get(self, @"colorSpace") ?: [NSColorSpace sRGBColorSpace]; }
- (void)setColorSpace:(NSColorSpace *)cs { set(self, @"colorSpace", cs); }
- (void)setIsVisible:(BOOL)flag {
    if (flag) [self orderFront:nil];
    else [self orderOut:nil];
}
BOOL_PROP(isMovableByWindowBackground, setMovableByWindowBackground, "movableByWindowBackground", NO)
BOOL_PROP(isReleasedWhenClosed, setReleasedWhenClosed, "releasedWhenClosed", YES)
BOOL_PROP(hidesOnDeactivate, setHidesOnDeactivate, "hidesOnDeactivate", NO)
BOOL_PROP(canHide, setCanHide, "canHide", YES)
- (BOOL)autorecalculatesKeyViewLoop { return getb(self, @"autorecalculatesKeyViewLoop", NO); }
- (void)setAutorecalculatesKeyViewLoop:(BOOL)v {
    set(self, @"autorecalculatesKeyViewLoop", @(v));
    if (v) [self recalculateKeyViewLoop];
}
BOOL_PROP(allowsToolTipsWhenApplicationIsInactive, setAllowsToolTipsWhenApplicationIsInactive,
          "allowsToolTipsWhenApplicationIsInactive", NO)
BOOL_PROP(ignoresMouseEvents, setIgnoresMouseEvents, "ignoresMouseEvents", NO)
BOOL_PROP(acceptsMouseMovedEvents, setAcceptsMouseMovedEvents, "acceptsMouseMovedEvents", NO)
BOOL_PROP(isExcludedFromWindowsMenu, setExcludedFromWindowsMenu, "excludedFromWindowsMenu", NO)
BOOL_PROP(isRestorable, setRestorable, "restorable", (self.styleMask & NSWindowStyleMaskTitled) != 0)
BOOL_PROP(isDocumentEdited, setDocumentEdited, "documentEdited", NO)
BOOL_PROP(preventsApplicationTerminationWhenModal, setPreventsApplicationTerminationWhenModal,
          "preventsApplicationTerminationWhenModal", YES)
BOOL_PROP(viewsNeedDisplay, setViewsNeedDisplay, "viewsNeedDisplay", NO)
- (NSURL *)representedURL { return get(self, @"representedURL"); }
- (void)setRepresentedURL:(NSURL *)v { set(self, @"representedURL", [v copy]); }
- (NSUserInterfaceItemIdentifier)identifier { return get(self, @"identifier"); }
- (void)setIdentifier:(NSUserInterfaceItemIdentifier)v { set(self, @"identifier", [v copy]); }
INT_PROP(NSWindowAnimationBehavior, animationBehavior, setAnimationBehavior, "animationBehavior",
         NSWindowAnimationBehaviorDefault)
INT_PROP(NSWindowSharingType, sharingType, setSharingType, "sharingType", NSWindowSharingReadOnly)
SIZE_PROP(minSize, setMinSize, "minSize", NSMakeSize(0, 0))
SIZE_PROP(maxSize, setMaxSize, "maxSize", NSMakeSize(FLT_MAX, FLT_MAX))
SIZE_PROP(contentMinSize, setContentMinSize, "contentMinSize", NSMakeSize(0, 0))
SIZE_PROP(contentMaxSize, setContentMaxSize, "contentMaxSize", NSMakeSize(FLT_MAX, FLT_MAX))
SIZE_PROP(aspectRatio, setAspectRatio, "aspectRatio", NSMakeSize(0, 0))
SIZE_PROP(contentAspectRatio, setContentAspectRatio, "contentAspectRatio", NSMakeSize(0, 0))
SIZE_PROP(resizeIncrements, setResizeIncrements, "resizeIncrements", NSMakeSize(1, 1))
- (NSRect)contentLayoutRect {
    return [self _bn_contentViewFrame];
}
- (NSView *)initialFirstResponder { BNWeakBox *b = get(self, @"initialFirstResponder"); return b ? b->value : nil; }
- (void)setInitialFirstResponder:(NSView *)v { set(self, @"initialFirstResponder", [BNWeakBox boxWith:v]); }
- (NSWindowController *)windowController { BNWeakBox *b = get(self, @"windowController"); return b ? b->value : nil; }
- (void)setWindowController:(NSWindowController *)c {
    set(self, @"windowController", [BNWeakBox boxWith:c]);
}
/* A window's controller comes next in the responder chain. */
- (NSResponder *)nextResponder { return self.windowController ?: [super nextResponder]; }
- (void)setNextResponder:(NSResponder *)next {
    if (!next || next != self.windowController) [super setNextResponder:next];
}

/* ---- frame autosave ---- */
- (NSWindowFrameAutosaveName)frameAutosaveName { return get(self, @"frameAutosaveName") ?: @""; }
- (BOOL)setFrameAutosaveName:(NSWindowFrameAutosaveName)name {
    set(self, @"frameAutosaveName", [name copy]);
    if (name.length) [self setFrameUsingName:name];
    return YES;
}
- (BOOL)setFrameUsingName:(NSWindowFrameAutosaveName)name force:(BOOL)force {
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:autosave_key(name)];
    if (!saved) return NO;
    double x, y, w, h;
    if (sscanf(saved.UTF8String, "%lf %lf %lf %lf", &x, &y, &w, &h) != 4) return NO;
    [self setFrame:NSMakeRect(x, y, w, h) display:YES];
    return YES;
}
- (BOOL)setFrameUsingName:(NSWindowFrameAutosaveName)name { return [self setFrameUsingName:name force:NO]; }
- (void)saveFrameUsingName:(NSWindowFrameAutosaveName)name {
    NSRect f = self.frame;
    NSString *s = [NSString stringWithFormat:@"%g %g %g %g 0 0 1440 875 ", f.origin.x, f.origin.y, f.size.width,
                                             f.size.height];
    [[NSUserDefaults standardUserDefaults] setObject:s forKey:autosave_key(name)];
}

/* ---- ordering ---- */
- (BOOL)canBecomeKeyWindow { return (self.styleMask & NSWindowStyleMaskTitled) != 0 || self.styleMask == 0; }
/* A sheet takes key but leaves main with its parent (which stays active). */
- (BOOL)canBecomeMainWindow { return self.canBecomeKeyWindow && !self.isSheet; }
- (void)makeKeyWindow { if (self.canBecomeKeyWindow) [self makeKeyAndOrderFront:nil]; }
- (void)becomeKeyWindow {}
- (void)resignKeyWindow {}
- (void)orderFrontRegardless { [self orderFront:nil]; }
- (void)orderBack:(id)sender { [self orderFront:sender]; }
- (void)orderWindow:(NSWindowOrderingMode)place relativeTo:(NSInteger)otherWin {
    if (place == NSWindowOut) [self orderOut:nil];
    else [self orderFront:nil];
}
- (NSInteger)orderedIndex { return [[NSApp windows] indexOfObjectIdenticalTo:self]; }
- (BOOL)isMiniaturized { return getb(self, @"miniaturized", NO); }
- (BOOL)isZoomed { return getb(self, @"zoomed", NO); }
/* Miniaturized, a window is hidden and the display shows it as a chip
 * (style flag 128) that brings it back. */
- (void)miniaturize:(id)sender {
    if (self.isMiniaturized) return;
    [self _post:NSWindowWillMiniaturizeNotification];
    set(self, @"miniaturized", @YES);
    [self _bn_hideKeepingDisplay];
    [self _bn_sendStyle];
    if ([self.delegate respondsToSelector:@selector(windowDidMiniaturize:)])
        [(id)self.delegate performSelector:@selector(windowDidMiniaturize:) withObject:[NSNotification notificationWithName:NSWindowDidMiniaturizeNotification
                                                                               object:self userInfo:nil]];
    [self _post:NSWindowDidMiniaturizeNotification];
}
- (void)deminiaturize:(id)sender {
    if (!self.isMiniaturized) return;
    set(self, @"miniaturized", @NO);
    [self makeKeyAndOrderFront:sender];
    [self _bn_sendStyle];
    if ([self.delegate respondsToSelector:@selector(windowDidDeminiaturize:)])
        [(id)self.delegate performSelector:@selector(windowDidDeminiaturize:) withObject:[NSNotification notificationWithName:NSWindowDidDeminiaturizeNotification
                                                                                 object:self userInfo:nil]];
    [self _post:NSWindowDidDeminiaturizeNotification];
}
- (void)performMiniaturize:(id)sender { [self miniaturize:sender]; }
- (void)zoom:(id)sender {
    if (self.isZoomed) {
        NSValue *was = get(self, @"unzoomedFrame");
        if (was) [self setFrame:was.rectValue display:YES];
        set(self, @"zoomed", @NO);
    } else {
        set(self, @"unzoomedFrame", [NSValue valueWithRect:self.frame]);
        [self setFrame:[NSScreen mainScreen].visibleFrame display:YES];
        set(self, @"zoomed", @YES);
    }
}
- (void)performZoom:(id)sender { [self zoom:sender]; }
- (void)toggleFullScreen:(id)sender {
    BOOL exit = (self.styleMask & NSWindowStyleMaskFullScreen) != 0;
    [self _bn_tell:exit ? NSWindowWillExitFullScreenNotification : NSWindowWillEnterFullScreenNotification
          delegate:exit ? @selector(windowWillExitFullScreen:) : @selector(windowWillEnterFullScreen:)];
    if (exit) {
        self.styleMask &= ~NSWindowStyleMaskFullScreen;
        NSValue *saved = get(self, @"beforeFullScreen");
        if (saved) [self setFrame:saved.rectValue display:YES];
    } else {
        set(self, @"beforeFullScreen", [NSValue valueWithRect:self.frame]);
        self.styleMask |= NSWindowStyleMaskFullScreen;
        [self setFrame:self.screen.frame display:YES];
    }
    [self _bn_tell:exit ? NSWindowDidExitFullScreenNotification : NSWindowDidEnterFullScreenNotification
          delegate:exit ? @selector(windowDidExitFullScreen:) : @selector(windowDidEnterFullScreen:)];
}
- (void)toggleToolbarShown:(id)sender { self.toolbar.visible = !self.toolbar.isVisible; }
- (NSButton *)standardWindowButton:(NSWindowButton)b {
    if (!(self.styleMask & NSWindowStyleMaskTitled)) return nil;
    NSString *k = [NSString stringWithFormat:@"button%lu", (unsigned long)b];
    NSButton *button = get(self, k);
    if (!button) {
        /* Where the display page draws the window's buttons: 12-point dots
         * 20 points apart from 10 points in, centred in the 28-point title
         * bar (frames in title bar coordinates, origin bottom left). */
        CGFloat x = b <= NSWindowZoomButton ? 9 + 20 * (CGFloat)b : 0;
        button = [[BNTitleBarButton alloc] initWithFrame:NSMakeRect(x, 6, 14, 16)];
        button.bordered = NO;
        button.title = @"";
        button.target = self;
        button.action = b == NSWindowCloseButton         ? @selector(performClose:)
                        : b == NSWindowMiniaturizeButton ? @selector(performMiniaturize:)
                        : b == NSWindowZoomButton        ? @selector(performZoom:)
                                                         : NULL;
        set(self, k, button);
        [[self _bn_titleBar] addSubview:button];
    }
    return button;
}
/* The view the title bar's buttons are in, made when a program first asks for
 * one. It stands in a view as wide as the window, at the top of the frame
 * view, which programs move or hide for a title bar of their own. */
- (NSView *)_bn_titleBar {
    NSView *bar = get(self, @"titleBar");
    if (!bar) {
        NSView *container = [[BNTitleBarContainer alloc] initWithFrame:NSZeroRect];
        bar = [[BNTitleBar alloc] initWithFrame:NSZeroRect];
        bar.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [container addSubview:bar];
        set(self, @"titleBar", bar);
        [self._bn_frameView addSubview:container];
        [self _bn_layoutTitleBar];
    }
    return bar;
}
- (void)_bn_layoutTitleBar {
    NSView *container = [get(self, @"titleBar") superview];
    NSSize size = self._bn_frameView.frame.size;
    container.frame = NSMakeRect(0, size.height - 28, size.width, 28);
}
/* Whether a program has hidden one of the buttons, or all with what they are in. */
- (BOOL)_bn_hidesWindowButton:(NSWindowButton)b {
    return [get(self, [NSString stringWithFormat:@"button%lu", (unsigned long)b]) isHiddenOrHasHiddenAncestor];
}
/* A title-bar button made on its own (for a custom title bar). */
+ (NSButton *)standardWindowButton:(NSWindowButton)b forStyleMask:(NSWindowStyleMask)styleMask {
    if (b > NSWindowZoomButton && b != NSWindowDocumentIconButton && b != NSWindowDocumentVersionsButton) return nil;
    NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 14, 16)];
    button.bordered = NO;
    button.title = @"";
    if (b == NSWindowMiniaturizeButton && !(styleMask & NSWindowStyleMaskMiniaturizable)) button.enabled = NO;
    if (b == NSWindowCloseButton && !(styleMask & NSWindowStyleMaskClosable)) button.enabled = NO;
    if (b == NSWindowZoomButton && !(styleMask & NSWindowStyleMaskResizable)) button.enabled = NO;
    return button;
}

/* ---- frames ---- */
- (void)setFrameOrigin:(NSPoint)point {
    NSRect f = self.frame;
    f.origin = point;
    [self setFrame:f display:NO];
}
- (void)setFrameTopLeftPoint:(NSPoint)point {
    NSRect f = self.frame;
    f.origin = NSMakePoint(point.x, point.y - f.size.height);
    [self setFrame:f display:NO];
}
- (NSPoint)cascadeTopLeftFromPoint:(NSPoint)topLeftPoint {
    NSRect f = self.frame;
    if (topLeftPoint.x == 0 && topLeftPoint.y == 0) return NSMakePoint(f.origin.x, NSMaxY(f));
    [self setFrameTopLeftPoint:topLeftPoint];
    return NSMakePoint(topLeftPoint.x + 20, topLeftPoint.y - 20);
}
- (void)setFrame:(NSRect)frameRect display:(BOOL)displayFlag animate:(BOOL)animateFlag {
    [self setFrame:frameRect display:displayFlag];
}
- (NSRect)constrainFrameRect:(NSRect)frameRect toScreen:(NSScreen *)screen {
    NSRect s = (screen ?: [NSScreen mainScreen]).visibleFrame;
    if (self.styleMask & NSWindowStyleMaskResizable && frameRect.size.height > s.size.height) {
        frameRect.origin.y = NSMaxY(frameRect) - s.size.height;
        frameRect.size.height = s.size.height;
    }
    if (NSMaxY(frameRect) > NSMaxY(s)) frameRect.origin.y = NSMaxY(s) - frameRect.size.height;
    return frameRect;
}
- (NSScreen *)screen { return [NSScreen mainScreen]; }
- (CGFloat)backingScaleFactor { return [NSScreen mainScreen].backingScaleFactor ?: 1; }
- (NSRect)convertRectToScreen:(NSRect)rect {
    return NSOffsetRect(rect, self.frame.origin.x, self.frame.origin.y);
}
- (NSRect)convertRectFromScreen:(NSRect)rect {
    return NSOffsetRect(rect, -self.frame.origin.x, -self.frame.origin.y);
}
- (NSPoint)convertPointToScreen:(NSPoint)p {
    return NSMakePoint(p.x + self.frame.origin.x, p.y + self.frame.origin.y);
}
- (NSPoint)convertPointFromScreen:(NSPoint)p {
    return NSMakePoint(p.x - self.frame.origin.x, p.y - self.frame.origin.y);
}
- (NSRect)convertRectToBacking:(NSRect)rect {
    CGFloat s = self.backingScaleFactor;
    return NSMakeRect(rect.origin.x * s, rect.origin.y * s, rect.size.width * s, rect.size.height * s);
}
- (NSRect)convertRectFromBacking:(NSRect)rect {
    CGFloat s = self.backingScaleFactor;
    return NSMakeRect(rect.origin.x / s, rect.origin.y / s, rect.size.width / s, rect.size.height / s);
}
/* Where the mouse is now, in the window's coordinates. */
- (NSPoint)mouseLocationOutsideOfEventStream { return [self convertPointFromScreen:[NSEvent mouseLocation]]; }

/* ---- sheets: shown as a window over this one ---- */
/* The first `shown` of the list are up, the topmost first; the others wait
 * for them to end. A window with a sheet up takes no clicks, scrolling or
 * keys: see sendEvent:. */
static NSUInteger sheets_shown(NSWindow *w) { return [get(w, @"sheetsShown") unsignedIntegerValue]; }
- (void)_bn_presentSheet:(NSWindow *)sheet {
    set(self, @"sheetsShown", @(sheets_shown(self) + 1));
    NSRect f = self.frame, s = sheet.frame;
    [sheet setFrameOrigin:NSMakePoint(f.origin.x + (f.size.width - s.size.width) / 2, NSMaxY(f) - s.size.height - 28)];
    [sheet makeKeyAndOrderFront:nil];
}
- (void)_bn_beginSheet:(NSWindow *)sheet critical:(BOOL)critical handler:(void (^)(NSModalResponse))handler {
    NSMutableArray *sheets = get(self, @"sheets") ?: [NSMutableArray array];
    BOOL now = critical || !sheets.count;
    if (now) [sheets insertObject:sheet atIndex:0];
    else [sheets addObject:sheet];
    set(self, @"sheets", sheets);
    set(sheet, @"sheetParent", [BNWeakBox boxWith:self]);
    if (handler) set(sheet, @"sheetHandler", [handler copy]);
    if (now) [self _bn_presentSheet:sheet];
}
- (void)beginSheet:(NSWindow *)sheet completionHandler:(void (^)(NSModalResponse))handler {
    [self _bn_beginSheet:sheet critical:NO handler:handler];
}
- (void)beginCriticalSheet:(NSWindow *)sheet completionHandler:(void (^)(NSModalResponse))handler {
    [self _bn_beginSheet:sheet critical:YES handler:handler];
}
- (void)_bn_detachSheet:(NSWindow *)sheet {
    NSMutableArray *sheets = get(self, @"sheets");
    NSUInteger at = sheets ? [sheets indexOfObjectIdenticalTo:sheet] : NSNotFound, shown = sheets_shown(self);
    if (at != NSNotFound) {
        [sheets removeObjectAtIndex:at];
        if (at < shown) set(self, @"sheetsShown", @(shown - 1));
    }
    set(sheet, @"sheetParent", nil);
}
- (void)_bn_presentNextSheet {
    NSMutableArray *sheets = get(self, @"sheets");
    if (!sheets_shown(self) && sheets.count) [self _bn_presentSheet:sheets[0]];
}
/* A sheet put away without ending it. */
- (void)_bn_sheetGone {
    NSWindow *parent = self.sheetParent;
    if (!parent || NSApp.isHidden) return;
    [parent _bn_detachSheet:self];
    [parent _bn_presentNextSheet];
}
- (void)endSheet:(NSWindow *)sheet returnCode:(NSModalResponse)code {
    [self _bn_detachSheet:sheet];
    void (^handler)(NSModalResponse) = get(sheet, @"sheetHandler");
    set(sheet, @"sheetHandler", nil);
    [sheet orderOut:nil];
    [self makeKeyAndOrderFront:nil]; /* or the sheet still on it */
    if (handler) handler(code);
    [self _bn_presentNextSheet];
}
- (void)endSheet:(NSWindow *)sheet { [self endSheet:sheet returnCode:NSModalResponseStop]; }
- (NSWindow *)attachedSheet { return sheets_shown(self) ? [get(self, @"sheets") firstObject] : nil; }
- (NSArray<NSWindow *> *)sheets { return [get(self, @"sheets") copy] ?: @[]; }
- (NSWindow *)sheetParent { BNWeakBox *b = get(self, @"sheetParent"); return b ? b->value : nil; }
- (BOOL)isSheet { return self.sheetParent != nil; }

/* ---- child windows ---- */
- (NSWindow *)parentWindow { BNWeakBox *b = get(self, @"parentWindow"); return b ? b->value : nil; }
- (void)setParentWindow:(NSWindow *)w { set(self, @"parentWindow", [BNWeakBox boxWith:w]); }
- (NSArray<NSWindow *> *)childWindows { return [get(self, @"childWindows") copy] ?: @[]; }
- (void)addChildWindow:(NSWindow *)child ordered:(NSWindowOrderingMode)place {
    NSMutableArray *children = get(self, @"childWindows") ?: [NSMutableArray array];
    if ([children indexOfObjectIdenticalTo:child] == NSNotFound) [children addObject:child];
    set(self, @"childWindows", children);
    child.parentWindow = self;
    [child orderFront:nil];
}
- (void)removeChildWindow:(NSWindow *)child {
    [(NSMutableArray *)get(self, @"childWindows") removeObjectIdenticalTo:child];
    child.parentWindow = nil;
}

/* ---- titlebar accessories and tabs ---- */
- (NSArray *)titlebarAccessoryViewControllers { return [get(self, @"accessories") copy] ?: @[]; }
- (void)setTitlebarAccessoryViewControllers:(NSArray *)a { set(self, @"accessories", [a mutableCopy]); }
- (void)addTitlebarAccessoryViewController:(NSTitlebarAccessoryViewController *)vc {
    NSMutableArray *a = get(self, @"accessories") ?: [NSMutableArray array];
    [a addObject:vc];
    set(self, @"accessories", a);
}
- (void)removeTitlebarAccessoryViewControllerAtIndex:(NSInteger)index {
    NSMutableArray *a = get(self, @"accessories");
    if (index >= 0 && (NSUInteger)index < a.count) [a removeObjectAtIndex:(NSUInteger)index];
}
- (NSArray<NSWindow *> *)tabbedWindows { return nil; }
- (void)addTabbedWindow:(NSWindow *)window ordered:(NSWindowOrderingMode)ordered { [window orderFront:nil]; }
- (void)selectNextTab:(id)sender {}
- (void)selectPreviousTab:(id)sender {}
- (void)mergeAllWindows:(id)sender {}
- (void)invalidateShadow {}
- (void)update {}
- (NSPoint)convertBaseToScreen:(NSPoint)p { return [self convertRectToScreen:NSMakeRect(p.x, p.y, 0, 0)].origin; }
- (NSPoint)convertScreenToBase:(NSPoint)p { return [self convertRectFromScreen:NSMakeRect(p.x, p.y, 0, 0)].origin; }
+ (CGFloat)minFrameWidthWithTitle:(NSString *)title styleMask:(NSWindowStyleMask)style {
    CGFloat buttons = style & NSWindowStyleMaskClosable ? 78 : 16;
    NSDictionary *attributes = @{NSFontAttributeName: [NSFont titleBarFontOfSize:0]};
    return ceil([title ?: @"" sizeWithAttributes:attributes].width) + 2 * buttons;
}
- (BOOL)areCursorRectsEnabled { return YES; }
- (BOOL)showsResizeIndicator { return NO; }
- (void)setShowsResizeIndicator:(BOOL)b {}
- (BOOL)showsToolbarButton { return self.toolbar != nil; }
- (void)setShowsToolbarButton:(BOOL)b {}
- (NSButtonCell *)defaultButtonCell { return objc_getAssociatedObject(self, &default_button_key); }
- (void)setDefaultButtonCell:(NSButtonCell *)cell {
    NSButtonCell *old = self.defaultButtonCell;
    if (old != cell && [old.keyEquivalent isEqualToString:@"\r"]) set_key(old, @"");
    objc_setAssociatedObject(self, &default_button_key, cell, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    set_key(cell, @"\r");
}
- (NSImage *)miniwindowImage { return objc_getAssociatedObject(self, &kMiniImageKey); }
- (void)setMiniwindowImage:(NSImage *)image { objc_setAssociatedObject(self, &kMiniImageKey, image, OBJC_ASSOCIATION_RETAIN); }
- (NSString *)miniwindowTitle { return objc_getAssociatedObject(self, &kMiniTitleKey) ?: self.title; }
- (void)setMiniwindowTitle:(NSString *)title { objc_setAssociatedObject(self, &kMiniTitleKey, title, OBJC_ASSOCIATION_COPY); }
- (CGFloat)userSpaceScaleFactor { return 1; }
static const char k_borders, k_file;
- (instancetype)initWithContentRect:(NSRect)rect styleMask:(NSWindowStyleMask)style backing:(NSBackingStoreType)backing
                              defer:(BOOL)defer screen:(NSScreen *)screen {
    NSPoint o = screen ? screen.frame.origin : NSZeroPoint;
    return [self initWithContentRect:NSOffsetRect(rect, o.x, o.y) styleMask:style backing:backing defer:defer];
}
- (CGFloat)contentBorderThicknessForEdge:(NSRectEdge)edge { return [assoc(self, &k_borders)[@(edge)] doubleValue]; }
- (void)setContentBorderThickness:(CGFloat)thickness forEdge:(NSRectEdge)edge {
    NSMutableDictionary *d = assoc(self, &k_borders);
    if (!d) set_assoc(self, &k_borders, d = [NSMutableDictionary dictionary]);
    d[@(edge)] = @(thickness);
}
- (BOOL)autorecalculatesContentBorderThicknessForEdge:(NSRectEdge)edge { return NO; }
- (void)setAutorecalculatesContentBorderThickness:(BOOL)flag forEdge:(NSRectEdge)edge {}
- (NSString *)representedFilename { return assoc(self, &k_file) ?: @""; }
- (void)setRepresentedFilename:(NSString *)path { set_assoc(self, &k_file, [path copy]); }
- (void)setTitleWithRepresentedFilename:(NSString *)path {
    self.representedFilename = path;
    self.title = path.lastPathComponent ?: @"";
}
- (BOOL)setWindowFrameAutosaveName:(NSString *)name { return [self setFrameAutosaveName:name]; }
/* This program's windows, front to back: it sees no others. */
+ (NSArray<NSNumber *> *)windowNumbersWithOptions:(NSUInteger)options {
    NSMutableArray *numbers = [NSMutableArray array];
    for (NSWindow *w in NSApp.orderedWindows)
        if (w.isVisible) [numbers addObject:@(w.windowNumber)];
    return numbers;
}
/* Every window is drawn with eight bits a component. */
- (void)setDynamicDepthLimit:(BOOL)limited {}
- (NSInteger)depthLimit { return 0; }
- (void)setDepthLimit:(NSInteger)limit {}
- (BOOL)hasDynamicDepthLimit { return NO; }
static const char confinement_key;
- (NSRect)mouseConfinementRect { return [objc_getAssociatedObject(self, &confinement_key) rectValue]; }
- (void)setMouseConfinementRect:(NSRect)rect {
    objc_setAssociatedObject(self, &confinement_key, [NSValue valueWithRect:rect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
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
- (void)resetCursorRects {}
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
- (NSTimeInterval)animationResizeTime:(NSRect)frame {
    CGFloat change = fmax(fabs(frame.size.width - self.frame.size.width), fabs(frame.size.height - self.frame.size.height));
    return 0.2 * change / 150;
}
- (NSUInteger)resizeFlags { return NSApp.currentEvent.modifierFlags; }
- (NSDockTile *)dockTile { return NSApp.dockTile; }
- (BOOL)worksWhenModal { return NO; }
- (NSRect)backingAlignedRect:(NSRect)r options:(NSUInteger)options { return bn_pixel_aligned(r, self.backingScaleFactor); }
- (NSPoint)convertPointToBacking:(NSPoint)p { return NSMakePoint(p.x * self.backingScaleFactor, p.y * self.backingScaleFactor); }
- (NSPoint)convertPointFromBacking:(NSPoint)p { return NSMakePoint(p.x / self.backingScaleFactor, p.y / self.backingScaleFactor); }
- (NSData *)dataWithEPSInsideRect:(NSRect)r { return nil; }
- (NSData *)dataWithPDFInsideRect:(NSRect)r { return nil; }
- (NSBackingStoreType)backingType { return NSBackingStoreBuffered; }
- (void)setBackingType:(NSBackingStoreType)type {}
- (NSScreen *)deepestScreen { return self.screen; }
- (NSDictionary *)deviceDescription { return (self.screen ?: NSScreen.mainScreen).deviceDescription; }
- (NSGraphicsContext *)graphicsContext {
    CGContextRef c = self._bn_backingContext;
    return c ? [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO] : nil;
}
- (NSEvent *)currentEvent { return NSApp.currentEvent; }
- (void)postEvent:(NSEvent *)event atStart:(BOOL)first { [NSApp postEvent:event atStart:first]; }
- (void)discardEventsMatchingMask:(NSEventMask)mask beforeEvent:(NSEvent *)last { [NSApp discardEventsMatchingMask:mask beforeEvent:last]; }
- (void)disableKeyEquivalentForDefaultButtonCell {}
- (void)enableKeyEquivalentForDefaultButtonCell {}
- (void)dragImage:(NSImage *)image at:(NSPoint)at offset:(NSSize)offset event:(NSEvent *)event pasteboard:(NSPasteboard *)pasteboard
           source:(id)source slideBack:(BOOL)slide {
    NSView *content = self.contentView;
    [content dragImage:image at:[content convertPoint:at fromView:nil] offset:offset event:event pasteboard:pasteboard source:source
             slideBack:slide];
}
- (NSDraggingSession *)beginDraggingSessionWithItems:(NSArray<NSDraggingItem *> *)items event:(NSEvent *)event
                                              source:(id<NSDraggingSource>)source {
    return [self.contentView beginDraggingSessionWithItems:items event:event source:source];
}
- (void)cacheImageInRect:(NSRect)r {}
- (void)restoreCachedImage {}
- (void)discardCachedImage {}
- (void)discardCursorRects {}
- (NSInteger)gState { return 0; }
- (void *)windowRef { return NULL; }
- (BOOL)canBeVisibleOnAllSpaces { return (self.collectionBehavior & NSWindowCollectionBehaviorCanJoinAllSpaces) != 0; }
- (void)setCanBeVisibleOnAllSpaces:(BOOL)flag {
    NSWindowCollectionBehavior all = NSWindowCollectionBehaviorCanJoinAllSpaces;
    self.collectionBehavior = flag ? self.collectionBehavior | all : self.collectionBehavior & ~all;
}
- (void)layoutIfNeeded { [self.contentView layoutSubtreeIfNeeded]; }
- (NSInteger)anchorAttributeForOrientation:(NSInteger)orientation { return 0; }
- (void)setAnchorAttribute:(NSInteger)attribute forOrientation:(NSInteger)orientation {}
- (void)runToolbarCustomizationPalette:(id)sender { [self.toolbar runCustomizationPalette:sender]; }
@end
