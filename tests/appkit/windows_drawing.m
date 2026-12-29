/* NSImage subclass drawing recursion guard, NSDisableScreenUpdates /
 * NSEnableScreenUpdates nesting & flush, NSWindow key view loop recalculation,
 * styleMask window rect conversions, and legacy NSWindow drawing selectors. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

/* ---- NSImage drawing subclass recursion guards ---- */

static unsigned shortOverrideCalls;
@interface ShortToLongImage : NSImage
@end
@implementation ShortToLongImage
- (void)drawInRect:(NSRect)rect {
    if (++shortOverrideCalls > 1) return;
    [super drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
}
@end

static unsigned subrectOverrideCalls;
@interface ShortToSubrectImage : NSImage
@end
@implementation ShortToSubrectImage
- (void)drawInRect:(NSRect)rect {
    if (++subrectOverrideCalls > 1) return;
    [super drawInRect:rect fromRect:NSMakeRect(0, 0, 4, 4) operation:NSCompositingOperationSourceOver fraction:1];
}
@end

static unsigned longToRespectCalls;
@interface LongToRespectImage : NSImage
@end
@implementation LongToRespectImage
- (void)drawInRect:(NSRect)dst fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha {
    if (++longToRespectCalls > 1) return;
    [super drawInRect:dst fromRect:src operation:op fraction:alpha respectFlipped:YES hints:nil];
}
@end

static void test_image_recursion_guard(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, 8, 8, 8, 32, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO]];

    NSImage *img1 = [ShortToLongImage imageWithSize:NSMakeSize(8, 8) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [[NSColor redColor] setFill];
        NSRectFill(r);
        return YES;
    }];
    [img1 drawInRect:NSMakeRect(0, 0, 8, 8)];
    const uint8_t *px = CGBitmapContextGetData(ctx);
    CHECK(shortOverrideCalls == 1 && px[32 * 4 + 4 * 4] > 200 && px[32 * 4 + 4 * 4 + 3] > 200);

    NSImage *img2 = [ShortToSubrectImage imageWithSize:NSMakeSize(8, 8) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [[NSColor greenColor] setFill];
        NSRectFill(r);
        return YES;
    }];
    [img2 drawInRect:NSMakeRect(0, 0, 8, 8)];
    CHECK(subrectOverrideCalls == 1 && px[32 * 4 + 4 * 4 + 1] > 200);

    NSImage *img3 = [LongToRespectImage imageWithSize:NSMakeSize(8, 8) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [[NSColor blueColor] setFill];
        NSRectFill(r);
        return YES;
    }];
    [img3 drawInRect:NSMakeRect(0, 0, 8, 8) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    CHECK(longToRespectCalls == 1 && px[32 * 4 + 4 * 4 + 2] > 200);

    CGContextRelease(ctx);
}

/* ---- Screen updates deferral & flushing ---- */

static NSUInteger screenDrawCount;
@interface DrawCounterView : NSView
@end
@implementation DrawCounterView
- (void)drawRect:(NSRect)dirty {
    screenDrawCount++;
    [[NSColor blueColor] setFill];
    NSRectFill(dirty);
}
@end

static void test_screen_updates(void) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(10, 10, 100, 100)
                                              styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    w.contentView = [[DrawCounterView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
    [w orderFront:nil];
    [w display];
    NSUInteger before = screenDrawCount;
    CHECK(before > 0);

    /* Extra unmatched enable before disable does not underflow. */
    NSEnableScreenUpdates();

    NSDisableScreenUpdates();
    NSDisableScreenUpdates();
    [w display];
    CHECK(screenDrawCount == before);

    /* Inner enable keeps depth > 0 so redraw stays deferred. */
    NSEnableScreenUpdates();
    [w displayIfNeeded];
    CHECK(screenDrawCount == before);

    /* Outermost enable drops depth to 0 and flushes deferred redraw immediately on main thread. */
    NSEnableScreenUpdates();
    CHECK(screenDrawCount > before);
    [w close];
}

/* ---- Key view loop recalculation & circular chain ---- */

@interface FocusableField : NSTextField
@end
@implementation FocusableField
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)becomeFirstResponder { return YES; }
@end

static void test_key_view_loop(void) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 220)
                                              styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    FocusableField *topLeft = [[FocusableField alloc] initWithFrame:NSMakeRect(10, 150, 80, 25)];
    FocusableField *topRight = [[FocusableField alloc] initWithFrame:NSMakeRect(150, 150, 80, 25)];
    FocusableField *bottom = [[FocusableField alloc] initWithFrame:NSMakeRect(10, 30, 80, 25)];
    NSTextField *label = [NSTextField labelWithString:@"Static"];
    label.frame = NSMakeRect(10, 90, 80, 20);
    topLeft.editable = topRight.editable = bottom.editable = YES;
    [w.contentView addSubview:bottom];
    [w.contentView addSubview:topRight];
    [w.contentView addSubview:label];
    [w.contentView addSubview:topLeft];

    CHECK([w makeFirstResponder:topLeft]);
    [w recalculateKeyViewLoop];
    /* Valid focus stays untouched; circular nextKeyView chain follows reading order. */
    CHECK(w.firstResponder == topLeft);
    CHECK(topLeft.nextKeyView == topRight);
    CHECK(topRight.nextKeyView == bottom);
    CHECK(bottom.nextKeyView == topLeft);
    CHECK(topLeft.previousKeyView == bottom);
    CHECK(label.nextKeyView == nil);

    /* nextValidKeyView skips hidden views without needing recalculation. */
    topRight.hidden = YES;
    CHECK(topLeft.nextValidKeyView == bottom);
    CHECK(bottom.previousValidKeyView == topLeft);
    topRight.hidden = NO;

    /* Hiding focused view migrates focus to first remaining eligible view on recalculate. */
    topLeft.hidden = YES;
    [w recalculateKeyViewLoop];
    CHECK(w.firstResponder == topRight);
    CHECK(topRight.nextKeyView == bottom && bottom.nextKeyView == topRight);

    /* autorecalculatesKeyViewLoop updates loop when enabled. */
    topLeft.hidden = NO;
    w.autorecalculatesKeyViewLoop = YES;
    CHECK(w.autorecalculatesKeyViewLoop);
    CHECK(topLeft.nextKeyView == topRight && bottom.nextKeyView == topLeft);
    [w close];
}

/* ---- Window rect conversion by style mask & legacy drawing selectors ---- */

static void test_window_rects_and_legacy_drawing(void) {
    NSRect content = NSMakeRect(15, 26, 300, 200);
    NSWindowStyleMask normal = NSWindowStyleMaskTitled | NSWindowStyleMaskResizable;
    NSRect frame = [NSWindow frameRectForContentRect:content styleMask:normal];
    CHECK(NSEqualRects(frame, NSMakeRect(15, 26, 300, 228)));
    CHECK(NSEqualRects(content, [NSWindow contentRectForFrameRect:frame styleMask:normal]));
    CHECK(NSEqualRects(content, [NSWindow frameRectForContentRect:content styleMask:NSWindowStyleMaskBorderless]));
    CHECK(NSEqualRects(content, [NSWindow contentRectForFrameRect:content styleMask:NSWindowStyleMaskBorderless]));
    CHECK(NSEqualRects(content, [NSWindow frameRectForContentRect:content
                                                        styleMask:normal | NSWindowStyleMaskFullSizeContentView]));
    CHECK(NSEqualRects(content, [NSWindow contentRectForFrameRect:content
                                                        styleMask:normal | NSWindowStyleMaskFullSizeContentView]));

    NSWindow *w = [[NSWindow alloc] initWithContentRect:content styleMask:normal
                                                backing:NSBackingStoreBuffered defer:YES];
    CHECK(NSEqualRects([w frameRectForContentRect:content], frame));
    CHECK(NSEqualRects([w contentRectForFrameRect:frame], content));

    /* Legacy drawing selectors and flush nesting. */
    NSView *cv = w.contentView;
    [w useOptimizedDrawing:YES];
    [w useOptimizedDrawing:NO];
    CHECK(w.contentView == cv && !w.isVisible);
    CHECK(w.allowsConcurrentViewDrawing == YES);
    w.allowsConcurrentViewDrawing = NO;
    CHECK(w.allowsConcurrentViewDrawing == NO);
    CHECK(w.isAutodisplay == YES);
    w.autodisplay = NO;
    CHECK(w.isAutodisplay == NO);
    CHECK(w.isOneShot == NO);
    w.oneShot = YES;
    CHECK(w.isOneShot == YES);
    CHECK(w.preservesContentDuringLiveResize == YES);
    w.preservesContentDuringLiveResize = NO;
    CHECK(w.preservesContentDuringLiveResize == NO);
    CHECK(w.displaysWhenScreenProfileChanges == NO);
    w.displaysWhenScreenProfileChanges = YES;
    CHECK(w.displaysWhenScreenProfileChanges == YES);

    CHECK(!w.isFlushWindowDisabled);
    [w disableFlushWindow];
    [w disableFlushWindow];
    CHECK(w.isFlushWindowDisabled);
    [w enableFlushWindow];
    CHECK(w.isFlushWindowDisabled);
    [w enableFlushWindow];
    CHECK(!w.isFlushWindowDisabled);
    [w enableFlushWindow];
    CHECK(!w.isFlushWindowDisabled);
    [w flushWindow];
    [w flushWindowIfNeeded];
    [w disableScreenUpdatesUntilFlush];
    [w close];
}

/* A window with no initial first responder starts with its content view, if
 * that takes the keyboard. */
@interface TypingView : NSView {
@public
    int typed;
}
@end
@implementation TypingView
- (BOOL)acceptsFirstResponder { return YES; }
- (void)keyDown:(NSEvent *)event { typed++; }
@end
static void test_first_focus(void) {
    NSRect r = NSMakeRect(10, 10, 120, 90);
    NSWindow *w = [[NSWindow alloc] initWithContentRect:r styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    TypingView *whole = [[TypingView alloc] initWithFrame:r];
    w.contentView = whole;
    CHECK(w.firstResponder == w);
    [w makeKeyAndOrderFront:nil];
    CHECK(w.firstResponder == whole);
    [w sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:w.windowNumber
                                   context:nil characters:@"a" charactersIgnoringModifiers:@"a" isARepeat:NO keyCode:0]];
    CHECK(whole->typed == 1);
    [w makeFirstResponder:nil]; // the program's own choice stays when it is shown again
    [w orderOut:nil];
    [w makeKeyAndOrderFront:nil];
    CHECK(w.firstResponder == w);
    [w orderOut:nil];
}

/* A list of completions, shown with makeKeyAndOrderFront: like any window. */
@interface RefusingPanel : NSPanel
@end
@implementation RefusingPanel
- (BOOL)canBecomeKeyWindow { return NO; }
@end
static void test_windows_that_refuse_key(void) {
    NSRect r = NSMakeRect(10, 10, 80, 60);
    NSWindow *w = [[NSWindow alloc] initWithContentRect:r styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    [w makeKeyAndOrderFront:nil];
    NSPanel *list = [[RefusingPanel alloc] initWithContentRect:r styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    [list makeKeyAndOrderFront:nil];
    CHECK(list.isVisible && !list.isKeyWindow && w.isKeyWindow);
    [list makeKeyWindow];
    CHECK(!list.isKeyWindow && w.isKeyWindow);
    NSPanel *other = [[NSPanel alloc] initWithContentRect:r styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    [other makeKeyAndOrderFront:nil];
    CHECK(other.isKeyWindow && !w.isKeyWindow);
    [other orderOut:nil]; // passes over the list
    CHECK(w.isKeyWindow);
    for (NSWindow *each in @[ list, w ]) [each orderOut:nil];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_image_recursion_guard();
        test_screen_updates();
        test_key_view_loop();
        test_first_focus();
        test_windows_that_refuse_key();
        test_window_rects_and_legacy_drawing();
        printf("windows_drawing ok\n");
    }
    return 0;
}
