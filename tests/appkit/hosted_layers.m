// A view given a layer before it wants one hosts it: AppKit leaves the layer to
// the program and doesn't ask the view to draw, so a view that changes a layer
// when it is asked to draw comes to rest. The layers' changes still show. Views
// whose layer AppKit made, or was given after, and views that say when their
// layer is redrawn go on drawing.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSWindow (BittenBacking)
- (CGContextRef)_bn_backingContext;
@end

@interface DrawnView : NSView
@property int drawn;
@property (copy) void (^whenDrawn)(void);
@end
@implementation DrawnView
- (void)drawRect:(NSRect)r {
    self.drawn++;
    [[NSColor colorWithDeviceRed:0 green:1 blue:0 alpha:1] setFill];
    NSRectFill(self.bounds);
    if (self.whenDrawn) self.whenDrawn();
}
@end
@interface RedrawnView : DrawnView
@end
@implementation RedrawnView
- (NSViewLayerContentsRedrawPolicy)layerContentsRedrawPolicy { return NSViewLayerContentsRedrawDuringViewResize; }
@end

static NSWindow *window;
static unsigned pixel(NSView *v) { /* in the middle of its left half */
    CGContextRef c = [window _bn_backingContext];
    int x = (int)(v.frame.origin.x + v.frame.size.width / 4), y = (int)NSMidY(v.frame);
    const uint32_t *row = (const uint32_t *)((const char *)CGBitmapContextGetData(c) +
                                             (CGBitmapContextGetHeight(c) - 1 - (size_t)y) * CGBitmapContextGetBytesPerRow(c));
    return row[x] & 0xFFFFFF;
}
static void turn(void) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]]; }
static CALayer *coloured(CGFloat r, CGFloat g, CGFloat b) {
    CALayer *l = [NSClassFromString(@"CALayer") new];
    CGColorRef c = CGColorCreateGenericRGB(r, g, b, 1);
    l.backgroundColor = c;
    CGColorRelease(c);
    return l;
}
static id place(Class class, int column) {
    NSView *v = [[class alloc] initWithFrame:NSMakeRect(column * 50, 10, 40, 40)];
    [window.contentView addSubview:v];
    return v;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CHECK(dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_NOW));
        window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 80) styleMask:NSWindowStyleMaskBorderless
                                               backing:NSBackingStoreBuffered defer:NO];
        DrawnView *hosting = place([DrawnView class], 0), *backed = place([DrawnView class], 1),
                  *given = place([DrawnView class], 2), *plain = place([DrawnView class], 3),
                  *own = place([RedrawnView class], 4), *told = place([DrawnView class], 5);

        CHECK(hosting.layerContentsRedrawPolicy == NSViewLayerContentsRedrawNever);
        CALayer *root = coloured(1, 0, 0), *sub = coloured(0, 0, 1);
        hosting.layer = root;
        hosting.wantsLayer = YES;
        CHECK(hosting.layer == root && hosting.layerContentsRedrawPolicy == NSViewLayerContentsRedrawNever);
        backed.wantsLayer = YES;
        CHECK(backed.layer && backed.layerContentsRedrawPolicy == NSViewLayerContentsRedrawDuringViewResize);
        given.wantsLayer = YES;
        given.layer = coloured(1, 0, 0);
        own.layer = coloured(1, 0, 0);
        own.wantsLayer = YES;
        told.layer = coloured(1, 0, 0);
        told.wantsLayer = YES;
        told.layerContentsRedrawPolicy = NSViewLayerContentsRedrawOnSetNeedsDisplay;
        CHECK(told.layerContentsRedrawPolicy == NSViewLayerContentsRedrawOnSetNeedsDisplay);

        /* drawing that changes a sublayer, as a program that takes it for the window being uncovered */
        __block float shade = 1;
        hosting.whenDrawn = ^{ sub.opacity = shade -= 0.001f; };
        [window makeKeyAndOrderFront:nil];
        turn();
        CHECK(hosting.drawn == 0 && pixel(hosting) == 0xFF0000);
        CHECK(backed.drawn && given.drawn && plain.drawn && own.drawn && told.drawn);
        CHECK(pixel(backed) == 0x00FF00 && pixel(given) == 0x00FF00 && pixel(plain) == 0x00FF00);
        CHECK(pixel(own) == 0x00FF00 && pixel(told) == 0x00FF00);

        /* each change in the hosted tree shows, none asks the view to draw */
        sub.frame = CGRectMake(0, 0, 20, 40);
        [root addSublayer:sub];
        turn();
        CHECK(pixel(hosting) == 0x0000FF);
        sub.position = CGPointMake(30, 20);
        turn();
        CHECK(pixel(hosting) == 0xFF0000);
        sub.position = CGPointMake(10, 20);
        CALayer *deep = coloured(1, 1, 0);
        deep.frame = sub.bounds;
        [sub addSublayer:deep];
        turn();
        CHECK(pixel(hosting) == 0xFFFF00);
        deep.hidden = YES;
        turn();
        CHECK(pixel(hosting) == 0x0000FF);
        [sub removeFromSuperlayer];
        root.backgroundColor = coloured(1, 0, 1).backgroundColor;
        turn();
        CHECK(pixel(hosting) == 0xFF00FF);
        hosting.needsDisplay = YES;
        [hosting setNeedsDisplayInRect:hosting.bounds];
        turn();
        [window display];
        CHECK(hosting.drawn == 0 && pixel(hosting) == 0xFF00FF);
        [hosting setFrame:NSMakeRect(0, 10, 40, 60)];
        turn();
        CHECK(hosting.drawn == 0 && pixel(hosting) == 0xFF00FF && CGRectEqualToRect(root.bounds, hosting.bounds));

        /* another layer is hosted in the first one's place */
        hosting.layer = coloured(0, 0, 1);
        hosting.needsDisplay = YES;
        turn();
        CHECK(hosting.drawn == 0 && pixel(hosting) == 0x0000FF);

        /* a visible view starts to host, and stops */
        int before = plain.drawn;
        plain.layer = coloured(1, 0, 0);
        plain.wantsLayer = YES;
        turn();
        CHECK(plain.drawn == before && pixel(plain) == 0xFF0000);
        plain.wantsLayer = NO;
        turn();
        CHECK(plain.drawn > before && pixel(plain) == 0x00FF00);
        plain.layer = nil;
        plain.wantsLayer = YES; /* a layer of AppKit's now */
        before = plain.drawn;
        plain.needsDisplay = YES;
        turn();
        CHECK(plain.drawn > before && pixel(plain) == 0x00FF00);

        /* what a snapshot of the layers has is what the window shows */
        uint32_t one = 0;
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(&one, 1, 1, 8, 4, rgb, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
        [hosting.layer renderInContext:c];
        CHECK(hosting.drawn == 0 && (one & 0xFFFFFF) == 0x0000FF);
        [backed.layer renderInContext:c];
        CHECK((one & 0xFFFFFF) == 0x00FF00);
        CGContextRelease(c);
        CGColorSpaceRelease(rgb);
        printf("ok\n");
    }
    return 0;
}
