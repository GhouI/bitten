/* Events from the display (mouse, keyboard, scrolling, window requests),
 * turned into NSEvents and delivered the way AppKit delivers them: the
 * application sends each to its window; a mouse-down goes to the view under
 * it, which then gets the drags and the mouse-up; keys go to the first
 * responder; close and resize requests act like the title bar's controls. */
#import <AppKit/AppKit.h>
#import "AppKitInternal.h"
#import "AppKitMenuBar.h"
#import "AppKitFieldEditor.h"
#import <objc/message.h>

/* The main run loop's queue (dispatch/queue.c): window events are run loop
 * input, not blocks of the main queue. */
dispatch_queue_t _bn_dispatch_runloop_queue(void);
static NSEvent *bn_run_local_monitors(NSEvent *event);
#include <dispatch/dispatch.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <objc/runtime.h>
#include <sys/time.h>

struct bitten_display_event {
    uint32_t type;
    uint32_t window;
    double x, y;
    double dx, dy;
    uint32_t button;
    uint32_t modifiers;
    uint32_t key_code;
    char characters[32];
    double width, height;
};
int bitten_display_next_event(struct bitten_display_event *out);
int bitten_display_event_fd(void);

@interface NSEvent (BittenPrivate)
+ (void)_bn_setMouseLocation:(NSPoint)p flags:(NSEventModifierFlags)f;
- (void)_bn_setScrollDeltaX:(CGFloat)dx y:(CGFloat)dy;
@end
@interface NSApplication (BittenCurrentEvent)
- (void)_bn_setCurrentEvent:(NSEvent *)event;
@end

static NSTimeInterval now_seconds(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return tv.tv_sec + tv.tv_usec / 1e6;
}

/* ---- first responders and mouse tracking, per window ---- */

static const char kFirstResponderKey, kTrackingKey;

/* ---- tracking areas ----
 * As the mouse moves over a window, each tracking area it enters or leaves
 * tells its owner (mouseEntered: / mouseExited:), and areas that ask for
 * movement get mouseMoved:. A view is asked to update its areas
 * (updateTrackingAreas) when it joins a window or changes size, as AppKit
 * does when a view's visible rect changes. */
static const char kTrackingAreaKey, kInsideKey, kTrackingDirtyKey;

@implementation NSEvent (BittenTracking)
- (NSTrackingArea *)trackingArea { return objc_getAssociatedObject(self, &kTrackingAreaKey); }
/* A tracking rectangle's pointer from addTrackingRect:owner:userData:, or
 * a tracking area's userInfo. */
- (void *)userData {
    NSValue *data = objc_getAssociatedObject(self.trackingArea, "BNTrackingData");
    return data ? data.pointerValue : (__bridge void *)self.trackingArea.userInfo;
}
- (NSInteger)trackingNumber { return (NSInteger)(__bridge void *)self.trackingArea; }
@end

static NSEvent *tracking_event(NSEventType type, NSEvent *from, NSTrackingArea *area) {
    NSEvent *e = [NSEvent mouseEventWithType:type location:from.locationInWindow modifierFlags:from.modifierFlags
                                   timestamp:from.timestamp windowNumber:from.windowNumber context:nil eventNumber:0
                                  clickCount:0 pressure:0];
    objc_setAssociatedObject(e, &kTrackingAreaKey, area, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return e;
}

@implementation NSView (BittenTrackingState)
- (void)_bn_setTrackingAreasNeedUpdate {
    objc_setAssociatedObject(self, &kTrackingDirtyKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

/* The areas of v and its visible subviews that contain p (window coordinates). */
static void collect_areas(NSView *v, NSPoint p, NSMutableArray *inside) {
    if (v.isHidden) return;
    if ([objc_getAssociatedObject(v, &kTrackingDirtyKey) boolValue]) {
        objc_setAssociatedObject(v, &kTrackingDirtyKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [v updateTrackingAreas];
    }
    NSArray *areas = v.trackingAreas;
    if (areas.count) {
        NSPoint local = [v convertPoint:p fromView:nil];
        for (NSTrackingArea *a in areas) {
            NSRect r = (a.options & NSTrackingInVisibleRect) ? v.visibleRect : a.rect;
            if (NSPointInRect(local, r)) [inside addObject:a];
        }
    }
    for (NSView *s in v.subviews) collect_areas(s, p, inside);
}

@interface NSWindow (BittenHitView)
- (NSView *)_bn_hitView:(NSPoint)p;
@end

@implementation NSWindow (BittenTracking)
- (void)_bn_trackMouse:(NSEvent *)event {
    NSMutableArray<NSTrackingArea *> *now = [NSMutableArray array];
    if (self._bn_frameView) collect_areas(self._bn_frameView, event.locationInWindow, now);
    NSMutableArray<NSTrackingArea *> *before = objc_getAssociatedObject(self, &kInsideKey) ?: [NSMutableArray array];
    objc_setAssociatedObject(self, &kInsideKey, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (NSTrackingArea *a in before)
        if ([now indexOfObjectIdenticalTo:a] == NSNotFound && (a.options & NSTrackingMouseEnteredAndExited)) {
            if (getenv("BITTEN_EVENT_DEBUG"))
                fprintf(stderr, "bitten: mouse exited a tracking area of %s\n", object_getClassName(a.owner));
            [a.owner mouseExited:tracking_event(NSEventTypeMouseExited, event, a)];
        }
    for (NSTrackingArea *a in now) {
        BOOL entered = [before indexOfObjectIdenticalTo:a] == NSNotFound;
        if (entered && getenv("BITTEN_EVENT_DEBUG"))
            fprintf(stderr, "bitten: mouse entered a tracking area of %s (options %#lx)\n", object_getClassName(a.owner),
                    (unsigned long)a.options);
        if (entered && (a.options & NSTrackingMouseEnteredAndExited))
            [a.owner mouseEntered:tracking_event(NSEventTypeMouseEntered, event, a)];
        if (entered && (a.options & NSTrackingCursorUpdate)) {
            /* An owner outside the responder chain is passed over for the
             * view under the mouse. Qt 5's helper object, which never sees
             * the call on macOS, answers it by calling itself forever. */
            id receiver = [a.owner isKindOfClass:[NSResponder class]] ? a.owner : [self _bn_hitView:event.locationInWindow];
            [receiver cursorUpdate:tracking_event(NSEventTypeCursorUpdate, event, a)];
        }
        if ((a.options & NSTrackingMouseMoved) && event.type == NSEventTypeMouseMoved)
            [a.owner mouseMoved:event];
    }
}
@end

@implementation NSView (BittenKeyEquivalents)
/* A key equivalent is offered to each visible subview until one takes it. */
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    for (NSView *v in self.subviews)
        if (!v.isHidden && [v performKeyEquivalent:event]) return YES;
    return NO;
}
@end

extern void bn_popovers_give_back_key(NSWindow *window); /* AppKitPopover.m */
@implementation NSWindow (BittenEvents)
- (BOOL)performKeyEquivalent:(NSEvent *)event { return [self.contentView performKeyEquivalent:event]; }
- (NSResponder *)firstResponder {
    NSResponder *r = objc_getAssociatedObject(self, &kFirstResponderKey);
    return r ?: self;
}
/* Ends editing in a field editor, for `object` (the control it edits) or
 * any: the window takes first responder, without asking the editor (as
 * AppKit forces it). */
- (void)endEditingFor:(id)object {
    NSResponder *current = objc_getAssociatedObject(self, &kFirstResponderKey);
    if (![current isKindOfClass:[NSText class]] || ![(NSTextView *)current isFieldEditor]) return;
    if (object && [(NSTextView *)current delegate] != object) return;
    [(NSTextView *)current _bn_forceEndEditing];
    [self _bn_dropFirstResponder];
}
- (BOOL)makeFirstResponder:(NSResponder *)responder {
    NSResponder *current = objc_getAssociatedObject(self, &kFirstResponderKey);
    if (getenv("BITTEN_EVENT_DEBUG") && current != responder) {
        fprintf(stderr, "bitten: first responder %s -> %s (accepts %d) from", current ? object_getClassName(current) : "window",
                responder ? object_getClassName(responder) : "window", responder ? responder.acceptsFirstResponder : 1);
        bn_debug_callers();
    }
    if (current == responder) return YES;
    if (current && ![current resignFirstResponder]) return NO;
    objc_setAssociatedObject(self, &kFirstResponderKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (responder && responder != self && ![responder becomeFirstResponder]) return NO;
    if (responder) bn_popovers_give_back_key(self);
    /* a text field hands first responder on to its editor */
    if (objc_getAssociatedObject(self, &kFirstResponderKey)) return YES;
    objc_setAssociatedObject(self, &kFirstResponderKey, responder == self ? nil : responder,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _bn_ringChanged];
    return YES;
}
/* No first responder but the window, without asking the current one. */
- (void)_bn_dropFirstResponder {
    objc_setAssociatedObject(self, &kFirstResponderKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self _bn_ringChanged];
}
- (void)performClose:(id)sender {
    if (self.attachedSheet) return;
    id<NSWindowDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(windowShouldClose:)] && ![d windowShouldClose:self]) return;
    [self close];
}

/* Drag and drop (AppKitDragging.m) takes the mouse during a drag. */
extern BOOL bn_dragging_route(NSWindow *w, NSEvent *e);
/* Gesture recognizers (AppKitGestures.m) may keep an event from its view. */
extern BOOL bn_gestures_take(NSWindow *w, NSView *target, NSEvent *e);

/* The view a click at `p` goes to: views over the content in the frame
 * view first, then the content view's. */
- (NSView *)_bn_hitView:(NSPoint)p {
    NSView *hit = [self._bn_frameView hitTest:p];
    if (!hit || hit == self._bn_frameView) hit = [self.contentView hitTest:p];
    return hit;
}
void bn_tooltip_hide(void);
void bn_tooltip_moved(NSWindow *window, NSView *hit, NSPoint inWindow);
- (void)sendEvent:(NSEvent *)event {
    if (bn_dragging_route(self, event)) return;
    NSWindow *sheet = self.attachedSheet;
    if (sheet) { /* the end of a press begun before it came, and movement, still arrive */
        switch (event.type) {
        case NSEventTypeLeftMouseDown:
        case NSEventTypeRightMouseDown:
        case NSEventTypeOtherMouseDown:
            [sheet makeKeyAndOrderFront:nil];
            return;
        case NSEventTypeScrollWheel: return;
        case NSEventTypeKeyDown:
            [sheet sendEvent:event];
            return;
        default: break;
        }
    }
    /* A click, key or scroll puts a tool tip away; movement may show one. */
    if (event.type == NSEventTypeMouseMoved)
        bn_tooltip_moved(self, [self _bn_hitView:event.locationInWindow], event.locationInWindow);
    else if (event.type != NSEventTypeFlagsChanged && event.type != NSEventTypeKeyUp)
        bn_tooltip_hide();
    switch (event.type) {
    case NSEventTypeLeftMouseDown:
    case NSEventTypeRightMouseDown: {
        /* The toolbar's items in the title bar strip come first. */
        NSView *toolbar = self._bn_toolbarView, *hit = nil;
        if (toolbar && event.locationInWindow.y >= NSMinY(toolbar.frame)) {
            hit = [toolbar hitTest:event.locationInWindow];
            if (hit == toolbar) hit = nil;
        }
        if (!hit) hit = [self _bn_hitView:event.locationInWindow];
        NSView *target = hit ?: self.contentView;
        if (getenv("BITTEN_EVENT_DEBUG")) {
            fprintf(stderr, "bitten: mouse down at %s hits", NSStringFromPoint(event.locationInWindow).UTF8String);
            for (NSView *v = target; v; v = v.superview) fprintf(stderr, " < %s", object_getClassName(v));
            fprintf(stderr, "\n");
            unsigned n = 0;
            Method *ms = class_copyMethodList(object_getClass(target), &n);
            fprintf(stderr, "bitten:   target's own methods:");
            for (unsigned i = 0; i < n; i++) fprintf(stderr, " %s@%p", sel_getName(method_getName(ms[i])), (void *)method_getImplementation(ms[i]));
            free(ms);
            fprintf(stderr, "; %lu gesture recognizers\n", (unsigned long)target.gestureRecognizers.count);
        }
        objc_setAssociatedObject(self, &kTrackingKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!self.isKeyWindow && self.canBecomeKeyWindow) [self makeKeyAndOrderFront:nil];
        for (NSView *v = target; v; v = v.superview)
            if (v.acceptsFirstResponder) {
                [self makeFirstResponder:v];
                break;
            }
        if (bn_gestures_take(self, target, event)) break;
        if (event.type == NSEventTypeLeftMouseDown) [target mouseDown:event];
        else [target rightMouseDown:event];
        break;
    }
    /* The middle button moves no focus, and no gesture recognizer here takes it. */
    case NSEventTypeOtherMouseDown: {
        NSView *target = [self _bn_hitView:event.locationInWindow] ?: self.contentView;
        objc_setAssociatedObject(self, &kTrackingKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [target otherMouseDown:event];
        break;
    }
    case NSEventTypeOtherMouseDragged:
        [self _bn_trackMouse:event];
        [objc_getAssociatedObject(self, &kTrackingKey) ?: self.contentView otherMouseDragged:event];
        break;
    case NSEventTypeOtherMouseUp: {
        NSView *target = objc_getAssociatedObject(self, &kTrackingKey) ?: self.contentView;
        objc_setAssociatedObject(self, &kTrackingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [target otherMouseUp:event];
        break;
    }
    case NSEventTypeLeftMouseDragged:
    case NSEventTypeRightMouseDragged: {
        [self _bn_trackMouse:event];
        NSView *target = objc_getAssociatedObject(self, &kTrackingKey) ?: self.contentView;
        if (bn_gestures_take(self, target, event)) break;
        if (event.type == NSEventTypeRightMouseDragged) [target rightMouseDragged:event];
        else [target mouseDragged:event];
        break;
    }
    case NSEventTypeLeftMouseUp:
    case NSEventTypeRightMouseUp: {
        NSView *target = objc_getAssociatedObject(self, &kTrackingKey) ?: self.contentView;
        /* Taken when the view is to see its press first; this comes back. */
        if (bn_gestures_take(self, target, event)) break;
        objc_setAssociatedObject(self, &kTrackingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (event.type == NSEventTypeLeftMouseUp) [target mouseUp:event];
        else [target rightMouseUp:event];
        break;
    }
    case NSEventTypeMouseMoved:
        /* Views see movement through their tracking areas; the first
         * responder also gets it when the window accepts mouse-moved events. */
        [self _bn_trackMouse:event];
        if (self.acceptsMouseMovedEvents) [self.firstResponder mouseMoved:event];
        break;
    case NSEventTypeScrollWheel: {
        NSView *hit = [self _bn_hitView:event.locationInWindow];
        [hit ?: self.contentView scrollWheel:event];
        break;
    }
    case NSEventTypeKeyDown:
        if (getenv("BITTEN_EVENT_DEBUG"))
            fprintf(stderr, "bitten: key down '%s' (code %u) to %s\n", event.characters.UTF8String ?: "",
                    (unsigned)event.keyCode, self.firstResponder ? object_getClassName(self.firstResponder) : "nothing");
        [self.firstResponder keyDown:event];
        break;
    case NSEventTypeKeyUp: [self.firstResponder keyUp:event]; break;
    case NSEventTypeFlagsChanged: [self.firstResponder flagsChanged:event]; break;
    default: break;
    }
}
@end

/* A key nothing along the responder chain took ends at the window, which
 * offers it as a key equivalent (Escape to a Cancel button, Return to the
 * default button, SwiftUI's .cancelAction / .defaultAction), as AppKit's
 * keyboard interface does; Escape and Return a text view turns into
 * cancelOperation: / insertNewline: that nothing takes go the same way. A
 * shortcut is then the menu's: a view may have taken it at first, only to
 * pass it on later. */
@implementation NSWindow (BittenKeyFallback)
- (void)keyDown:(NSEvent *)event {
    if ([self performKeyEquivalent:event]) return;
    if (event.modifierFlags & NSEventModifierFlagCommand && [NSApp.mainMenu performKeyEquivalent:event]) return;
    [self.nextResponder keyDown:event];
}
- (void)doCommandBySelector:(SEL)sel {
    if ([self respondsToSelector:sel]) {
        ((void (*)(id, SEL, id))objc_msgSend)(self, sel, nil);
        return;
    }
    NSEvent *e = NSApp.currentEvent;
    if (e.type == NSEventTypeKeyDown && (sel == @selector(cancelOperation:) || sel == @selector(insertNewline:)) &&
        [self performKeyEquivalent:e])
        return;
    [self.nextResponder doCommandBySelector:sel];
}
@end

@implementation NSResponder (BittenEvents)
- (void)rightMouseUp:(NSEvent *)event { [self.nextResponder rightMouseUp:event]; }
- (void)rightMouseDragged:(NSEvent *)event { [self.nextResponder rightMouseDragged:event]; }
@end

/* ---- the application: events in from the display ---- */

void bn_popovers_mouse_down(NSWindow *window); /* AppKitPopover.m */
@implementation NSApplication (BittenEvents)
/* What handles `action` in a window: the first object along the responder
 * chain from its first responder, its delegate, or its document. */
static id window_target(NSWindow *window, SEL action) {
    for (NSResponder *r = window.firstResponder ?: window; r; r = r.nextResponder)
        if ([r respondsToSelector:action]) return r;
    if ([window respondsToSelector:action]) return window;
    if ([window.delegate respondsToSelector:action]) return window.delegate;
    id document = window.windowController.document;
    return [document respondsToSelector:action] ? document : nil;
}
/* In the key window, then the main window, then the application and its
 * delegate. */
- (id)targetForAction:(SEL)action to:(id)target from:(id)sender {
    if (target) return [target respondsToSelector:action] ? target : nil;
    if (!action) return nil;
    NSWindow *key = self.keyWindow, *main = self.mainWindow;
    id found = key ? window_target(key, action) : nil;
    if (!found && main && main != key) found = window_target(main, action);
    if (found) return found;
    if ([self respondsToSelector:action]) return self;
    if ([self.delegate respondsToSelector:action]) return self.delegate;
    return nil;
}
- (id)targetForAction:(SEL)action { return [self targetForAction:action to:nil from:nil]; }
- (BOOL)sendAction:(SEL)action to:(id)target from:(id)sender {
    id t = [self targetForAction:action to:target from:sender];
    if (getenv("BITTEN_EVENT_DEBUG"))
        fprintf(stderr, "bitten: action %s from %s to %s\n", sel_getName(action), sender ? object_getClassName(sender) : "nil",
                t ? object_getClassName(t) : "nobody");
    if (!t) return NO;
    ((void (*)(id, SEL, id))objc_msgSend)(t, action, sender);
    return YES;
}
- (void)sendEvent:(NSEvent *)event {
    BOOL debug = getenv("BITTEN_EVENT_DEBUG") && (event.type == NSEventTypeKeyDown || event.type == NSEventTypeFlagsChanged);
    NSEvent *original = event;
    [self _bn_setCurrentEvent:event];
    event = bn_run_local_monitors(event);
    if (!event) {
        if (debug) fprintf(stderr, "bitten: key code %u flags %#lx taken by a local monitor\n", (unsigned)original.keyCode,
                           (unsigned long)original.modifierFlags);
        return;
    }
    if (event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeRightMouseDown) bn_popovers_mouse_down(event.window);
    /* Command-key shortcuts go to the key window's views first (a
     * shortcut recorder, a button's key equivalent), then the main menu. */
    NSWindow *keyed = event.window ?: self.keyWindow;
    while (keyed.attachedSheet) keyed = keyed.attachedSheet;
    if (event.type == NSEventTypeKeyDown && (event.modifierFlags & NSEventModifierFlagCommand) &&
        [keyed performKeyEquivalent:event]) {
        if (debug) fprintf(stderr, "bitten: key '%s' flags %#lx taken by a view\n", event.charactersIgnoringModifiers.UTF8String ?: "",
                           (unsigned long)event.modifierFlags);
        return;
    }
    if (event.type == NSEventTypeKeyDown && (event.modifierFlags & NSEventModifierFlagCommand) &&
        [self.mainMenu performKeyEquivalent:event]) {
        if (debug) fprintf(stderr, "bitten: key '%s' flags %#lx taken by the main menu\n", event.charactersIgnoringModifiers.UTF8String ?: "",
                           (unsigned long)event.modifierFlags);
        return;
    }
    if (debug && event.type == NSEventTypeKeyDown && (event.modifierFlags & NSEventModifierFlagCommand))
        fprintf(stderr, "bitten: key '%s' flags %#lx: no menu item, to the window\n",
                event.charactersIgnoringModifiers.UTF8String ?: "", (unsigned long)event.modifierFlags);
    NSWindow *w = event.window;
    if (w) [w sendEvent:event];
    else if (event.type == NSEventTypeKeyDown) [self.keyWindow sendEvent:event];
}

/* The event queue: events a tracking loop has taken from the display but
 * not asked for yet, and events the program posted, from any thread; and how
 * many tracking loops are waiting for events. The main thread alone takes
 * events and counts loops. Both are used with the queue locked, so that what
 * is posted as the last loop ends is seen by one side or the other. */
static NSMutableArray<NSEvent *> *pending_events(void) {
    static NSMutableArray *pending;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ pending = [NSMutableArray array]; });
    return pending;
}
static int bn_tracking;

static NSInteger click_count(NSPoint p, NSTimeInterval t) {
    static NSTimeInterval last_time;
    static NSPoint last_point;
    static NSInteger count;
    if (t - last_time < 0.4 && fabs(p.x - last_point.x) < 4 && fabs(p.y - last_point.y) < 4) count++;
    else count = 1;
    last_time = t;
    last_point = p;
    return count;
}

/* Delivers what the display has queued. */
/* The characters a Mac reports for keys that type no text of their own:
 * control characters and the function-key range (NSUpArrowFunctionKey...). */
static NSString *bn_key_characters(unsigned short code) {
    static const struct { unsigned short code; unichar c; } keys[] = {
        {36, '\r'}, {76, 0x03}, {48, '\t'}, {51, 0x7F}, {53, 0x1B}, {117, 0xF728},
        {123, 0xF702}, {124, 0xF703}, {125, 0xF701}, {126, 0xF700},
        {115, 0xF729}, {119, 0xF72B}, {116, 0xF72C}, {121, 0xF72D},
        {122, 0xF704}, {120, 0xF705}, {99, 0xF706}, {118, 0xF707}, {96, 0xF708}, {97, 0xF709},
        {98, 0xF70A}, {100, 0xF70B}, {101, 0xF70C}, {109, 0xF70D}, {103, 0xF70E}, {111, 0xF70F},
    };
    for (size_t i = 0; i < sizeof keys / sizeof keys[0]; i++)
        if (keys[i].code == code) return [NSString stringWithFormat:@"%C", keys[i].c];
    return @"";
}

/* A modal session delivers its events itself, even one that a timer or
 * source started from inside a tracking loop. Returns the depth to restore. */
+ (int)_bn_setTracking:(int)depth {
    @synchronized(pending_events()) {
        int was = bn_tracking;
        bn_tracking = depth;
        return was;
    }
}
+ (void)_bn_pumpDisplayEvents {
    BOOL handled = NO;
    /* Events a tracking loop left (or the program posted) go first. */
    while (!bn_tracking) {
        NSEvent *next;
        @synchronized(pending_events()) {
            next = pending_events().firstObject;
            if (next) [pending_events() removeObjectAtIndex:0];
        }
        if (!next) break;
        handled = YES;
        [NSApp sendEvent:next];
    }
    struct bitten_display_event e;
    while (bitten_display_next_event(&e) == 1) {
        if (e.type == 14) {
            if (e.button) [NSApp activate];
            else [NSApp deactivate];
            continue;
        }
        if (e.type == 15) {
            bn_close_bar_menu();
            bn_menu_viewport(e.width, e.height);
            bn_menu_bar_changed();
            continue;
        }
        if (e.type == 16) {
            bn_menu_bar_enter(e.button);
            continue;
        }
        NSWindow *window = nil;
        for (NSWindow *w in [NSApp windows])
            if ((uint32_t)w.windowNumber == e.window) window = w;
        /* Keys the page still sends to a window that has closed (the one it
         * last had focused) go to the key window, as all keys do. */
        if (!window && (e.type == 6 || e.type == 7) && NSApp.keyWindow.isVisible) window = NSApp.keyWindow;
        if (!window) continue;
        if (e.type == 17) {
            bn_cancel_bar_window(window);
            continue;
        }
        handled = YES;
        NSRect content = window._bn_clientRect;
        /* The display's coordinates run down from the content's top-left. */
        NSPoint loc = NSMakePoint(e.x, content.size.height - e.y);
        NSEventModifierFlags flags = e.modifiers;
        NSTimeInterval t = now_seconds();
        [NSEvent _bn_setMouseLocation:NSMakePoint(window.frame.origin.x + loc.x, window.frame.origin.y + loc.y)
                                flags:flags];
        if (getenv("BITTEN_EVENT_DEBUG") && e.type >= 1 && e.type <= 4 && e.type != 3)
            fprintf(stderr, "bitten: display event %u for %s at (%g, %g): in window %s, on screen %s\n", e.type,
                    object_getClassName(window), e.x, e.y, NSStringFromPoint(loc).UTF8String,
                    NSStringFromPoint([NSEvent mouseLocation]).UTF8String);
        NSEvent *event = nil;
        switch (e.type) {
        case 1: case 2: case 3: case 4: {
            /* the display's buttons: left, middle, right */
            static const NSEventType types[3][3] = {
                {NSEventTypeLeftMouseDown, NSEventTypeLeftMouseUp, NSEventTypeLeftMouseDragged},
                {NSEventTypeOtherMouseDown, NSEventTypeOtherMouseUp, NSEventTypeOtherMouseDragged},
                {NSEventTypeRightMouseDown, NSEventTypeRightMouseUp, NSEventTypeRightMouseDragged}};
            static const NSUInteger bits[3] = {1, 4, 2};
            unsigned button = e.button < 3 ? e.button : 0;
            NSEventType type = e.type == 3 ? NSEventTypeMouseMoved : types[button][e.type == 1 ? 0 : e.type == 2 ? 1 : 2];
            NSInteger clicks = e.type == 1 ? click_count(loc, t) : 1;
            extern NSUInteger bn_pressed_buttons;
            if (e.type == 1) bn_pressed_buttons |= bits[button];
            if (e.type == 2) bn_pressed_buttons &= ~bits[button];
            event = [NSEvent mouseEventWithType:type location:loc modifierFlags:flags timestamp:t
                                   windowNumber:window.windowNumber context:nil eventNumber:0
                                     clickCount:clicks pressure:1];
            break;
        }
        case 5:
            event = [NSEvent mouseEventWithType:NSEventTypeScrollWheel location:loc modifierFlags:flags timestamp:t
                                   windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:0
                                       pressure:0];
            [event _bn_setScrollDeltaX:e.dx y:e.dy];
            break;
        case 6: case 7: {
            /* Keys go to the key window (a panel the program made key),
             * whichever window the display had focused. */
            NSWindow *keyed = NSApp.keyWindow.isVisible ? NSApp.keyWindow : window;
            /* Modifier keys alone change the modifier flags; they type nothing. */
            unsigned short code = (unsigned short)e.key_code;
            if (code >= 54 && code <= 63) {
                event = [NSEvent keyEventWithType:NSEventTypeFlagsChanged location:loc modifierFlags:flags timestamp:t
                                     windowNumber:keyed.windowNumber context:nil characters:@""
                      charactersIgnoringModifiers:@"" isARepeat:NO keyCode:code];
                break;
            }
            NSString *ignoring = [NSString stringWithUTF8String:e.characters] ?: @"";
            if (!ignoring.length) ignoring = bn_key_characters((unsigned short)e.key_code);
            NSString *chars = ignoring;
            /* Control turns a letter (and @[\]^_) into its control character */
            if ((flags & NSEventModifierFlagControl) && ignoring.length == 1) {
                unichar c = [ignoring characterAtIndex:0];
                if (c >= 'a' && c <= 'z') c -= 'a' - 'A';
                if (c >= '@' && c <= '_') chars = [NSString stringWithFormat:@"%C", (unichar)(c - '@')];
            }
            event = [NSEvent keyEventWithType:e.type == 6 ? NSEventTypeKeyDown : NSEventTypeKeyUp location:loc
                                modifierFlags:flags timestamp:t windowNumber:keyed.windowNumber context:nil
                                   characters:chars charactersIgnoringModifiers:ignoring isARepeat:NO
                                      keyCode:(unsigned short)e.key_code];
            break;
        }
        case 8:
            [window performClose:nil];
            continue;
        case 9: {
            [window _bn_liveResizeStep];
            /* Resized by the page's grip: the top left corner stays put. */
            NSRect frame = window.frame;
            NSRect c = [window contentRectForFrameRect:frame];
            /* Within the window's content size limits, as AppKit's own
             * resizing keeps it. */
            NSSize lo = window.contentMinSize, hi = window.contentMaxSize;
            double w = e.width, h = e.height - window._bn_toolbarHeight;
            if (hi.width > 0 && w > hi.width) w = hi.width;
            if (hi.height > 0 && h > hi.height) h = hi.height;
            if (w < lo.width) w = lo.width;
            if (h < lo.height) h = lo.height;
            c.origin.y += c.size.height - h;
            c.size = NSMakeSize(w, h);
            [window setFrame:[window frameRectForContentRect:c] display:YES];
            continue;
        }
        case 11: [window performMiniaturize:nil]; continue;
        case 12: [window performZoom:nil]; continue;
        case 13: [window deminiaturize:nil]; continue;
        case 10: {
            /* Moved on the display: (x, y) is the content's top left, down from the screen's top. */
            NSRect moved = content;
            moved.origin = NSMakePoint(e.x, NSMaxY([NSScreen mainScreen].frame) - e.y - content.size.height);
            [window setFrameOrigin:moved.origin];
            continue;
        }
        default:
            continue;
        }
        if (!event) continue;
        if (bn_menu_bar_event(event, window)) continue;
        /* Inside a tracking loop (nextEventMatchingMask:...) events wait in
         * the queue for it rather than being sent. */
        if (bn_tracking) @synchronized(pending_events()) { [pending_events() addObject:event]; }
        else [NSApp sendEvent:event];
    }
    /* Windows update after events, not each time a loop looks for some: an
     * update may ask for a redraw, which would bring the next look. */
    if (handled && !bn_tracking) [NSApp updateWindows];
}

/* Starts listening once the display is up (after the first window shows). */
+ (void)_bn_listenToDisplay {
    static dispatch_source_t source;
    if (source) return;
    int fd = bitten_display_event_fd();
    if (fd < 0) return;
    source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, _bn_dispatch_runloop_queue());
    dispatch_source_set_event_handler(source, ^{ [NSApplication _bn_pumpDisplayEvents]; });
    dispatch_resume(source);
}
@end

/* ---- event monitors ----
 * Local monitors see this application's events before they are sent and
 * may replace or swallow them; global monitors would see other
 * applications' events, which never reach us. */
@interface BNEventMonitor : NSObject
@property NSEventMask mask;
@property (copy) NSEvent * (^local)(NSEvent *);
@property (copy) void (^global)(NSEvent *);
@end
@implementation BNEventMonitor
@end
static NSMutableArray<BNEventMonitor *> *event_monitors(void) {
    static NSMutableArray *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [NSMutableArray array]; });
    return m;
}
static NSEvent *bn_run_local_monitors(NSEvent *event) {
    NSArray *monitors;
    @synchronized(event_monitors()) { monitors = [event_monitors() copy]; }
    for (BNEventMonitor *m in monitors) {
        if (!m.local || !(m.mask & NSEventMaskFromType(event.type))) continue;
        event = m.local(event);
        if (!event) return nil;
    }
    return event;
}

@implementation NSEvent (BittenMonitors)
+ (id)addLocalMonitorForEventsMatchingMask:(NSEventMask)mask handler:(NSEvent * (^)(NSEvent *))block {
    BNEventMonitor *m = [BNEventMonitor new];
    m.mask = mask;
    m.local = block;
    @synchronized(event_monitors()) { [event_monitors() addObject:m]; }
    if (getenv("BITTEN_MONITOR_DEBUG")) {
        fprintf(stderr, "bitten: local monitor %p added from", (__bridge void *)m);
        bn_debug_callers();
    }
    return m;
}
+ (id)addGlobalMonitorForEventsMatchingMask:(NSEventMask)mask handler:(void (^)(NSEvent *))block {
    BNEventMonitor *m = [BNEventMonitor new];
    m.mask = mask;
    m.global = block;
    @synchronized(event_monitors()) { [event_monitors() addObject:m]; }
    if (getenv("BITTEN_MONITOR_DEBUG")) {
        fprintf(stderr, "bitten: global monitor %p added from", (__bridge void *)m);
        bn_debug_callers();
    }
    return m;
}
+ (void)removeMonitor:(id)monitor {
    if (getenv("BITTEN_MONITOR_DEBUG")) fprintf(stderr, "bitten: monitor %p removed\n", (__bridge void *)monitor);
    @synchronized(event_monitors()) { [event_monitors() removeObjectIdenticalTo:monitor]; }
}
@end

/* A live resize: the page's grip sends sizes while it is dragged and
 * nothing when it is let go, so the resize ends once sizes stop coming. As
 * in AppKit, views hear viewWillStartLiveResize / viewDidEndLiveResize and
 * the window posts its notifications; inLiveResize says it is under way. */
static void bn_tell_live_resize(NSView *v, BOOL start) {
    if (start) [v viewWillStartLiveResize];
    for (NSView *s in [v.subviews copy]) bn_tell_live_resize(s, start);
    if (!start) [v viewDidEndLiveResize];
}
@implementation NSWindow (BittenLiveResize)
- (void)_bn_liveResizeStep {
    static const char kStep;
    NSInteger step = [objc_getAssociatedObject(self, &kStep) integerValue] + 1;
    objc_setAssociatedObject(self, &kStep, @(step), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!self.inLiveResize) {
        objc_setAssociatedObject(self, @selector(inLiveResize), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if ([self.delegate respondsToSelector:@selector(windowWillStartLiveResize:)])
            [(id)self.delegate performSelector:@selector(windowWillStartLiveResize:)
                                    withObject:[NSNotification notificationWithName:NSWindowWillStartLiveResizeNotification
                                                                             object:self userInfo:nil]];
        [self _post:NSWindowWillStartLiveResizeNotification];
        bn_tell_live_resize(self._bn_frameView, YES);
    }
    __weak NSWindow *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        NSWindow *w = weakSelf;
        if (!w || [objc_getAssociatedObject(w, &kStep) integerValue] != step || !w.inLiveResize) return;
        objc_setAssociatedObject(w, @selector(inLiveResize), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        bn_tell_live_resize(w._bn_frameView, NO);
        if ([w.delegate respondsToSelector:@selector(windowDidEndLiveResize:)])
            [(id)w.delegate performSelector:@selector(windowDidEndLiveResize:)
                                 withObject:[NSNotification notificationWithName:NSWindowDidEndLiveResizeNotification
                                                                          object:w userInfo:nil]];
        [w _post:NSWindowDidEndLiveResizeNotification];
        [w display];   /* a last full frame, drawn as views draw outside a live resize */
    });
}
@end

/* ---- tracking loops ----
 * nextEventMatchingMask:untilDate:inMode:dequeue: takes the first queued
 * event the mask allows, waiting for the display's (and running the run
 * loop meanwhile, so windows still redraw) until the date; events it
 * doesn't want stay queued, in order, for later. */
@implementation NSApplication (BittenEventLoop)
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask untilDate:(NSDate *)expiration inMode:(NSRunLoopMode)mode
                           dequeue:(BOOL)dequeue {
    NSMutableArray<NSEvent *> *pending = pending_events();
    NSDate *until = expiration ?: [NSDate distantPast];
    NSEvent *found = nil;
    BOOL polled = NO;
    @synchronized(pending) { bn_tracking++; }
    for (;;) {
        [NSApplication _bn_pumpDisplayEvents];
        @synchronized(pending) {
            for (NSUInteger i = 0; i < pending.count; i++)
                if (mask & NSEventMaskFromType(pending[i].type)) {
                    found = pending[i];
                    if (dequeue) [pending removeObjectAtIndex:i];
                    break;
                }
        }
        NSTimeInterval left = until.timeIntervalSinceNow;
        if (found || polled) break;
        polled = left <= 0; /* timers and sources get a turn even without waiting */
        [[NSRunLoop currentRunLoop] runMode:mode ?: NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:MIN(MAX(left, 0), 0.01)]];
    }
    BOOL left_over;
    @synchronized(pending) { left_over = !--bn_tracking && pending.count; }
    if (found && dequeue) [self _bn_setCurrentEvent:found];
    if (left_over)
        dispatch_async(_bn_dispatch_runloop_queue(), ^{ [NSApplication _bn_pumpDisplayEvents]; });
    return found;
}
- (void)postEvent:(NSEvent *)event atStart:(BOOL)atStart {
    if (!event) return;
    BOOL tracking;
    @synchronized(pending_events()) {
        [pending_events() insertObject:event atIndex:atStart ? 0 : pending_events().count];
        tracking = bn_tracking > 0;
    }
    if (!tracking) dispatch_async(_bn_dispatch_runloop_queue(), ^{ [NSApplication _bn_pumpDisplayEvents]; });
}
@end

@implementation NSWindow (BittenNextEvent)
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask {
    return [NSApp nextEventMatchingMask:mask untilDate:[NSDate distantFuture] inMode:NSEventTrackingRunLoopMode dequeue:YES];
}
- (NSEvent *)nextEventMatchingMask:(NSEventMask)mask untilDate:(NSDate *)expiration inMode:(NSRunLoopMode)mode
                           dequeue:(BOOL)dequeue {
    return [NSApp nextEventMatchingMask:mask untilDate:expiration inMode:mode dequeue:dequeue];
}
@end

@implementation NSEvent (BittenTrackEvents)
/* Hands the handler each matching event until it sets *stop, or the
 * timeout passes (the handler then sees nil). */
+ (void)trackEventsMatchingMask:(NSEventMask)mask timeout:(NSTimeInterval)timeout mode:(NSRunLoopMode)mode
                        handler:(void (^)(NSEvent *, BOOL *))handler {
    NSDate *until = timeout >= 1e9 ? [NSDate distantFuture] : [NSDate dateWithTimeIntervalSinceNow:timeout];
    BOOL stop = NO;
    while (!stop) {
        NSEvent *e = [NSApp nextEventMatchingMask:mask untilDate:until inMode:mode dequeue:YES];
        if (handler) handler(e, &stop);
        if (!e) break;
    }
}
@end
