/* NSWindow: its frame, content view and first responder, showing and closing
 * it, titlebar and tabbing options, levels, size limits, frame autosave (in
 * user defaults, as AppKit keeps it), sheets, child windows, and conversions
 * to the screen. There is one screen and no window server stacking, so some of
 * this is state that reads back as set; sizes and frames are honoured.
 * AppKitWindowDisplay.m draws windows. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <float.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <malloc/malloc.h>
#import "AppKitInternal.h"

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
BOOL_PROP(isRestorable, setRestorable, "restorable", YES)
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
- (void)makeKeyWindow { [self makeKeyAndOrderFront:nil]; }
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
- (void)toggleFullScreen:(id)sender { [self zoom:sender]; }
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
        button = [[NSButton alloc] initWithFrame:NSMakeRect(x, 6, 14, 16)];
        button.bordered = NO;
        button.title = @"";
        set(self, k, button);
    }
    return button;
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
- (void)beginSheet:(NSWindow *)sheet completionHandler:(void (^)(NSModalResponse))handler {
    NSMutableArray *sheets = get(self, @"sheets") ?: [NSMutableArray array];
    [sheets addObject:sheet];
    set(self, @"sheets", sheets);
    set(sheet, @"sheetParent", [BNWeakBox boxWith:self]);
    if (handler) set(sheet, @"sheetHandler", [handler copy]);
    NSRect f = self.frame, s = sheet.frame;
    [sheet setFrameOrigin:NSMakePoint(f.origin.x + (f.size.width - s.size.width) / 2, NSMaxY(f) - s.size.height - 28)];
    [sheet makeKeyAndOrderFront:nil];
}
- (void)beginCriticalSheet:(NSWindow *)sheet completionHandler:(void (^)(NSModalResponse))handler {
    [self beginSheet:sheet completionHandler:handler];
}
- (void)endSheet:(NSWindow *)sheet returnCode:(NSModalResponse)code {
    [(NSMutableArray *)get(self, @"sheets") removeObjectIdenticalTo:sheet];
    void (^handler)(NSModalResponse) = get(sheet, @"sheetHandler");
    set(sheet, @"sheetHandler", nil);
    set(sheet, @"sheetParent", nil);
    [sheet orderOut:nil];
    [self makeKeyAndOrderFront:nil];
    if (handler) handler(code);
}
- (void)endSheet:(NSWindow *)sheet { [self endSheet:sheet returnCode:NSModalResponseStop]; }
- (NSWindow *)attachedSheet { return [get(self, @"sheets") lastObject]; }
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
@end

/* ---- NSWindow ---------------------------------------------------------------- */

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
    for (NSWindow *w in [bn_all_windows copy])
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
    for (NSWindow *w in [bn_all_windows reverseObjectEnumerator])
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
