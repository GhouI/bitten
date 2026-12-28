// What SDL and Blender send AppKit beyond the usual: menu items by position,
// touch and cursor settings, this program's window numbers, images on the
// pasteboard, and an IOKit notification port on a run loop.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSView (Test)
- (BOOL)acceptsTouchEvents;
- (void)setAcceptsTouchEvents:(BOOL)accepts;
- (BOOL)mouse:(NSPoint)point inRect:(NSRect)rect;
@end
@interface NSEvent (Test)
+ (BOOL)isMouseCoalescingEnabled;
+ (void)setMouseCoalescingEnabled:(BOOL)enabled;
@end
@interface NSWindow (Test)
+ (NSArray<NSNumber *> *)windowNumbersWithOptions:(NSUInteger)options;
- (NSRect)mouseConfinementRect;
- (void)setMouseConfinementRect:(NSRect)rect;
@end
@interface NSMenu (Test)
+ (BOOL)menuBarVisible;
+ (void)setMenuBarVisible:(BOOL)visible;
@end
@interface NSImage (Test)
+ (BOOL)canInitWithPasteboard:(NSPasteboard *)board;
- (instancetype)initWithPasteboard:(NSPasteboard *)board;
@end
@interface NSColor (Test)
- (NSString *)colorSpaceName;
@end
@interface NSBezierPath (Test)
- (NSBezierPath *)bezierPathByReversingPath;
@end
@interface NSBitmapImageRep (Test)
- (instancetype)initWithFocusedViewRect:(NSRect)rect;
@end
@interface NSArray (Test)
- (NSArray *)sortedArrayUsingFunction:(NSInteger (*)(id, id, void *))compare context:(void *)context;
@end
static NSInteger by_length(id a, id b, void *sign) {
    NSUInteger x = [a length], y = [b length];
    return (x > y ? 1 : x < y ? -1 : 0) * *(int *)sign;
}
CFArrayRef CFBundleCopyBundleLocalizations(CFBundleRef);
void *IONotificationPortCreate(uint32_t);
CFRunLoopSourceRef IONotificationPortGetRunLoopSource(void *);
void IONotificationPortDestroy(void *);

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSMenu *menu = [[NSMenu alloc] initWithTitle:@"m"];
        [menu addItemWithTitle:@"last" action:NULL keyEquivalent:@""];
        NSMenuItem *first = [menu insertItemWithTitle:@"first" action:@selector(copy:) keyEquivalent:@"c" atIndex:0];
        CHECK(menu.numberOfItems == 2 && [menu itemAtIndex:0] == first && first.action == @selector(copy:));

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(10, 10, 100, 100) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        CHECK(![[NSWindow windowNumbersWithOptions:0] containsObject:@(w.windowNumber)]);
        [w orderFront:nil];
        CHECK([[NSWindow windowNumbersWithOptions:0] containsObject:@(w.windowNumber)]);
        CHECK(NSIsEmptyRect(w.mouseConfinementRect));
        w.mouseConfinementRect = NSMakeRect(1, 2, 3, 4);
        CHECK(NSEqualRects(w.mouseConfinementRect, NSMakeRect(1, 2, 3, 4)));

        NSView *v = w.contentView;
        CHECK(!v.acceptsTouchEvents);
        v.acceptsTouchEvents = YES;
        CHECK(v.acceptsTouchEvents);
        CHECK([v mouse:NSMakePoint(5, 5) inRect:NSMakeRect(0, 0, 10, 10)] && ![v mouse:NSMakePoint(15, 5) inRect:NSMakeRect(0, 0, 10, 10)]);
        CHECK([NSEvent isMouseCoalescingEnabled]);
        [NSEvent setMouseCoalescingEnabled:NO];
        CHECK(![NSEvent isMouseCoalescingEnabled]);
        [NSMenu setMenuBarVisible:NO];
        CHECK(![NSMenu menuBarVisible]);

        NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
        [board clearContents];
        [board setString:@"text" forType:NSPasteboardTypeString];
        CHECK(![NSImage canInitWithPasteboard:board] && ![[NSImage alloc] initWithPasteboard:board]);
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:3 pixelsHigh:2 bitsPerSample:8
                                                                   samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                                    colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        [board clearContents];
        [board setData:[rep representationUsingType:4 properties:@{}] forType:NSPasteboardTypePNG];
        CHECK([NSImage canInitWithPasteboard:board] && [[NSImage alloc] initWithPasteboard:board].size.width == 3);

        CHECK([[NSColor labelColor].colorSpaceName isEqual:@"NSNamedColorSpace"]);
        CHECK([[NSColor redColor].colorSpaceName isEqual:@"NSCalibratedRGBColorSpace"]);

        int down = -1;
        NSArray *words = [@[@"bb", @"a", @"ccc"] sortedArrayUsingFunction:by_length context:&down];
        CHECK([words isEqual:(@[@"ccc", @"bb", @"a"])]);

        // a square with a hole cut by the reversed inner square, not filled by the winding rule
        NSBezierPath *outer = [NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, 20, 20)], *inner = [NSBezierPath bezierPathWithRect:NSMakeRect(5, 5, 10, 10)];
        [outer appendBezierPath:inner];
        CHECK([outer containsPoint:NSMakePoint(10, 10)]);
        outer = [NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, 20, 20)];
        [outer appendBezierPath:[inner bezierPathByReversingPath]];
        CHECK(![outer containsPoint:NSMakePoint(10, 10)] && [outer containsPoint:NSMakePoint(2, 2)]);

        // what was drawn, read back in the coordinates it was drawn in
        NSImage *canvas = [[NSImage alloc] initWithSize:NSMakeSize(20, 10)];
        [canvas lockFocus];
        [[NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1] setFill];
        NSRectFill(NSMakeRect(0, 0, 10, 5));
        NSBitmapImageRep *red = [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 0, 10, 5)];
        NSBitmapImageRep *none = [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0, 5, 10, 5)];
        [canvas unlockFocus];
        CHECK(red.size.width == 10 && red.size.height == 5);
        CHECK([red colorAtX:1 y:1].redComponent > .9 && [red colorAtX:1 y:1].alphaComponent > .9 && [none colorAtX:1 y:1].alphaComponent < .1);

        CFArrayRef localizations = CFBundleCopyBundleLocalizations(CFBundleGetMainBundle());
        if (localizations) CFRelease(localizations);
        void *port = IONotificationPortCreate(0);
        CFRunLoopSourceRef source = IONotificationPortGetRunLoopSource(port);
        CHECK(source);
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, .02, false);
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
        IONotificationPortDestroy(port);
        puts("appkit fullscreen apps ok");
    }
    return 0;
}
