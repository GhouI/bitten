/* Tool tips: resting the pointer on a view with a tool tip (its toolTip,
 * or what a SwiftUI host reports for the content under the pointer) shows
 * the text in a small window below the pointer after a moment, as macOS
 * does. Moving to something else, clicking, typing or scrolling hides it. */

#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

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
static unsigned long tip_generation;

void bn_tooltip_hide(void) {
    tip_generation++;
    tip_text = nil;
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

void bn_tooltip_moved(NSWindow *window, NSView *hit, NSPoint inWindow) {
    NSString *t = tip_at(window, hit, inWindow);
    if (getenv("BITTEN_EVENT_DEBUG") && t && !(tip_text && [t isEqualToString:tip_text]))
        fprintf(stderr, "bitten: tool tip '%s' over %s\n", t.UTF8String, object_getClassName(hit));
    if (t && tip_text && [t isEqualToString:tip_text]) return; /* still over the same tip */
    bn_tooltip_hide();
    if (!t) return;
    tip_text = [t copy];
    unsigned long generation = tip_generation;
    NSPoint screenPoint = [window convertPointToScreen:inWindow];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != tip_generation || !tip_text) return;
        tip_show(tip_text, screenPoint);
    });
}
