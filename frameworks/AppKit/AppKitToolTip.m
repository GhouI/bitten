/* Tool tips: resting the pointer on a view with a tool tip (its toolTip,
 * or what a SwiftUI host reports for the content under the pointer) shows
 * the text in a small window below the pointer after a moment, as macOS
 * does. Moving to something else, clicking, typing or scrolling hides it. */

#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#import "AppKitAssociated.h"

@interface BNToolTipView : NSView
@property (copy) NSString *text;
@end

static NSDictionary *tip_attributes(void) {
    return @{NSFontAttributeName : [NSFont toolTipsFontOfSize:11], NSForegroundColorAttributeName : NSColor.labelColor};
}

@implementation BNToolTipView
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirty {
    NSRect b = NSInsetRect(self.bounds, 0.5, 0.5);
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:b xRadius:4 yRadius:4];
    [NSColor.windowBackgroundColor setFill];
    [p fill];
    [NSColor.separatorColor setStroke];
    [p stroke];
    [self.text drawAtPoint:NSMakePoint(6, 3) withAttributes:tip_attributes()];
}
@end

static NSWindow *tip_window;
static NSString *tip_text;          /* shown or about to be */
static BOOL tip_is_rects;           /* asked for by a tool tip rect, which also ends it */
static unsigned long tip_generation;

void bn_tooltip_hide(void) {
    tip_generation++;
    tip_text = nil;
    tip_is_rects = NO;
    if (tip_window) {
        [tip_window orderOut:nil];
        tip_window = nil;
    }
}

static void tip_show(NSString *text, NSPoint screenPoint) {
    NSSize s = [text sizeWithAttributes:tip_attributes()];
    NSSize size = NSMakeSize(ceil(s.width) + 12, ceil(s.height) + 6);
    NSRect screen = [NSScreen mainScreen].visibleFrame;
    /* below and a little right of the pointer, kept on the screen */
    NSRect f = NSMakeRect(screenPoint.x + 8, screenPoint.y - 22 - size.height, size.width, size.height);
    if (NSMaxX(f) > NSMaxX(screen)) f.origin.x = NSMaxX(screen) - f.size.width;
    if (f.origin.y < screen.origin.y) f.origin.y = screenPoint.y + 8;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:f styleMask:NSWindowStyleMaskBorderless
                                                backing:NSBackingStoreBuffered defer:NO];
    w.level = NSPopUpMenuWindowLevel;
    w.opaque = NO;
    w.backgroundColor = NSColor.clearColor;
    w.releasedWhenClosed = NO;
    w.ignoresMouseEvents = YES;
    BNToolTipView *v = [[BNToolTipView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    v.text = text;
    w.contentView = v;
    [w orderFront:nil];
    tip_window = w;
}

/* The tool tip at a point in `window`: the innermost view's, asking views
 * that know theirs per point (SwiftUI hosts) first. */
static NSString *tip_at(NSWindow *window, NSView *hit, NSPoint inWindow) {
    for (NSView *v = hit; v; v = v.superview) {
        if ([v respondsToSelector:@selector(_bn_toolTipAtPoint:)]) {
            NSString *t = ((NSString * (*)(id, SEL, NSPoint)) objc_msgSend)(v, @selector(_bn_toolTipAtPoint:),
                                                                           [v convertPoint:inWindow fromView:nil]);
            if (t.length) return t;
        }
        if (v.toolTip.length) return v.toolTip;
    }
    return nil;
}

/* Shows the text after a moment, unless the pointer goes on. */
static void tip_soon(NSString *text, NSPoint screenPoint) {
    tip_text = [text copy];
    unsigned long generation = tip_generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != tip_generation || !tip_text) return;
        tip_show(tip_text, screenPoint);
    });
}

void bn_tooltip_moved(NSWindow *window, NSView *hit, NSPoint inWindow) {
    NSString *t = tip_at(window, hit, inWindow);
    if (getenv("BITTEN_EVENT_DEBUG") && t && !(tip_text && [t isEqualToString:tip_text]))
        fprintf(stderr, "bitten: tool tip '%s' over %s\n", t.UTF8String, object_getClassName(hit));
    if (t && tip_text && [t isEqualToString:tip_text]) return; /* still over the same tip */
    if (!t && tip_is_rects) return;
    bn_tooltip_hide();
    if (t) tip_soon(t, [window convertPointToScreen:inWindow]);
}

/* ---- tool tip rects ---- */

@interface NSObject (BittenToolTipOwner)
- (NSString *)view:(NSView *)view stringForToolTip:(NSInteger)tag point:(NSPoint)point userData:(void *)data;
@end

/* Owns the tracking area behind a tool tip rect. The rect's tag is the area's
 * address, as on macOS, and its owner answers mouseEntered: and mouseExited:
 * by itself, so a program can send it those events. */
@interface BNToolTipRect : NSObject {
  @public
    __weak NSView *view;
    __weak id owner;
    NSString *fixed; /* a string given as the owner is the tip */
    void *data;
    __weak NSTrackingArea *area;
}
@end
@implementation BNToolTipRect
- (void)mouseEntered:(NSEvent *)event {
    NSView *v = view;
    id o = owner;
    NSString *t = fixed;
    if (!t && [o respondsToSelector:@selector(view:stringForToolTip:point:userData:)])
        t = [o view:v stringForToolTip:(NSInteger)(__bridge void *)area
              point:[v convertPoint:event.locationInWindow fromView:nil] userData:data];
    else if (!t) t = [o description];
    if (!t.length || !v.window) return;
    bn_tooltip_hide();
    tip_soon(t, [v.window convertPointToScreen:event.locationInWindow]);
    tip_is_rects = YES;
}
- (void)mouseExited:(NSEvent *)event {
    if (tip_is_rects) bn_tooltip_hide();
}
@end

@implementation NSView (BittenToolTipRects)
- (NSInteger)addToolTipRect:(NSRect)rect owner:(id)owner userData:(void *)data {
    BNToolTipRect *r = [BNToolTipRect new];
    r->view = self;
    r->owner = owner;
    r->fixed = [owner isKindOfClass:[NSString class]] ? [owner copy] : nil;
    r->data = data;
    NSTrackingArea *a = [[NSTrackingArea alloc] initWithRect:rect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways
                                                       owner:r userInfo:nil];
    r->area = a;
    set_assoc(a, @selector(addToolTipRect:owner:userData:), r); /* the area does not keep its owner */
    [self addTrackingArea:a];
    return (NSInteger)(__bridge void *)a;
}
- (void)removeToolTip:(NSInteger)tag { [self removeTrackingRect:tag]; }
- (void)removeAllToolTips {
    for (NSTrackingArea *a in self.trackingAreas)
        if (assoc(a, @selector(addToolTipRect:owner:userData:))) [self removeTrackingArea:a];
}
@end
