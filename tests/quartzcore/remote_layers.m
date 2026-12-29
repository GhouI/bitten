// A CALayerHost shows the layers of a CAContext in another process: surfaces,
// images, colours and drawing, each change of them, and nothing once the
// context has gone.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
extern char **environ;

void *IOSurfaceCreate(CFDictionaryRef);
void *IOSurfaceGetBaseAddress(void *);
size_t IOSurfaceGetBytesPerRow(void *);
int IOSurfaceLock(void *, unsigned, unsigned *), IOSurfaceUnlock(void *, unsigned, unsigned *);
Boolean IOSurfaceIsInUse(void *);

@interface CAContext : NSObject
+ (instancetype)contextWithCGSConnection:(unsigned)connection options:(NSDictionary *)options;
@property (strong) CALayer *layer;
@property (readonly) unsigned contextId;
- (void)invalidate;
@end
@interface CALayerHost : CALayer
@property unsigned contextId;
@end
@interface NSWindow (BittenBacking)
- (CGContextRef)_bn_backingContext;
@end

enum { RED = 0xFF0000, GREEN = 0x00FF00, BLUE = 0x0000FF, YELLOW = 0xFFFF00, CYAN = 0x00FFFF };
static void turn(double seconds) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]]; }

/* `top` above, `bottom` below */
static void *frame(size_t w, size_t h, uint32_t top, uint32_t bottom) {
    void *s = IOSurfaceCreate((__bridge CFDictionaryRef)@{@"IOSurfaceWidth" : @(w), @"IOSurfaceHeight" : @(h),
                                                           @"IOSurfaceBytesPerElement" : @4, @"IOSurfacePixelFormat" : @((unsigned)'BGRA')});
    IOSurfaceLock(s, 0, NULL);
    for (size_t y = 0; y < h; y++)
        for (size_t x = 0; x < w; x++)
            ((uint32_t *)((char *)IOSurfaceGetBaseAddress(s) + y * IOSurfaceGetBytesPerRow(s)))[x] = 0xFF000000 | (y < h / 2 ? top : bottom);
    IOSurfaceUnlock(s, 0, NULL);
    return s;
}

/* ---- the process with the context --------------------------------------------- */

@interface Painter : NSObject <CALayerDelegate>
@property BOOL red;
@end
@implementation Painter
- (void)drawLayer:(CALayer *)layer inContext:(CGContextRef)ctx { /* the lower half, where Y is small or, flipped, large */
    CGContextSetRGBFillColor(ctx, self.red, !self.red, !self.red, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, 10, 5));
}
@end

static CALayer *add(CALayer *to, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    CALayer *l = [CALayer layer];
    l.anchorPoint = CGPointZero;
    l.frame = CGRectMake(x, y, w, h);
    [to addSublayer:l];
    return l;
}
static char told(void) {
    char c = 0;
    CHECK(read(0, &c, 1) == 1);
    return c;
}
static void tell(char c) { CHECK(write(1, &c, 1) == 1); }
static int child(void) {
    CAContext *context = [CAContext contextWithCGSConnection:0 options:@{}];
    unsigned ident = context.contextId;
    CHECK(ident && write(1, &ident, sizeof ident) == sizeof ident);
    /* as a browser's graphics process has them: a root without a size that runs down */
    CALayer *root = [CALayer layer];
    root.geometryFlipped = YES;
    CALayer *content = add(root, 0, 0, 40, 30), *image = add(root, 40, 0, 10, 10), *color = add(root, 40, 10, 10, 10),
            *drawn = add(root, 40, 20, 10, 10), *part = add(root, 0, 30, 10, 10);
    void *a = frame(40, 30, RED, GREEN), *b = frame(40, 30, BLUE, GREEN), *c = frame(40, 30, YELLOW, GREEN);
    content.contents = (__bridge id)a;
    static uint32_t pixels[100];
    for (int i = 0; i < 100; i++) pixels[i] = 0xFF000000 | (i < 50 ? YELLOW : BLUE);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(pixels, 10, 10, 8, 40, rgb, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGImageRef made = CGBitmapContextCreateImage(bitmap);
    image.contents = (__bridge id)made;
    CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
    color.backgroundColor = red;
    Painter *painter = [Painter new];
    drawn.delegate = painter;
    [drawn setNeedsDisplay];
    part.contents = (__bridge id)a;
    part.contentsRect = CGRectMake(0, 0.5, 1, 0.5); /* the lower half: it runs down here */
    context.layer = root;
    [CATransaction flush];
    tell('1');

    CHECK(told() == '2');
    content.contents = (__bridge id)b;
    CHECK(IOSurfaceIsInUse(a)); /* part shows it */
    part.contents = nil;
    [CATransaction flush];
    for (int i = 0; i < 300 && IOSurfaceIsInUse(a); i++) turn(0.01);
    CHECK(!IOSurfaceIsInUse(a)); /* the host has moved on */
    tell('2');

    /* changes from another thread, in a transaction of its own */
    CHECK(told() == '3');
    dispatch_sync(dispatch_get_global_queue(0, 0), ^{
        [CATransaction begin];
        content.contents = (__bridge id)c;
        content.position = CGPointMake(0, 10);
        [CATransaction commit];
    });
    tell('3');

    /* many at once: the last one counts */
    CHECK(told() == '4');
    for (int i = 0; i < 200; i++) {
        content.contents = (__bridge id)(i & 1 ? a : b);
        [CATransaction flush];
    }
    content.contentsRect = CGRectMake(0, 0, 1, 0.5); /* red all over */
    [CATransaction flush];
    tell('4');

    CHECK(told() == '5');
    [context invalidate];
    turn(0.05);
    tell('5');
    told();
    return 0;
}

/* ---- the host ---------------------------------------------------------------------- */

static NSWindow *window;
static unsigned at(int x, int y) { /* from the view's top left corner, at 10, 60 of the window */
    CGContextRef c = [window _bn_backingContext];
    const uint32_t *row = (const uint32_t *)((const char *)CGBitmapContextGetData(c) +
                                             (CGBitmapContextGetHeight(c) - 1 - (size_t)(59 - y)) * CGBitmapContextGetBytesPerRow(c));
    return row[10 + x] & 0xFFFFFF;
}
#define SOON(c) do { for (int i_ = 0; i_ < 300 && !(c); i_++) turn(0.01); if (!(c)) printf("have %06x\n", at(20, 5)); CHECK(c); } while (0)

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1) return child();
        int to[2], from[2];
        CHECK(!pipe(to) && !pipe(from));
        posix_spawn_file_actions_t files;
        posix_spawn_file_actions_init(&files);
        posix_spawn_file_actions_adddup2(&files, to[0], 0);
        posix_spawn_file_actions_adddup2(&files, from[1], 1);
        posix_spawn_file_actions_addclose(&files, to[1]);
        posix_spawn_file_actions_addclose(&files, from[0]);
        char *args[] = {argv[0], "child", NULL};
        pid_t pid;
        CHECK(!posix_spawn(&pid, argv[0], &files, NULL, args, environ));
        close(to[0]);
        close(from[1]);
#define ASK(c) CHECK(write(to[1], c, 1) == 1)
#define ANSWER(c) do { char a_ = 0; CHECK(read(from[0], &a_, 1) == 1 && a_ == (c)); } while (0)
        unsigned ident = 0;
        CHECK(read(from[0], &ident, sizeof ident) == sizeof ident && ident);
        ANSWER('1');

        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 80) styleMask:NSWindowStyleMaskBorderless
                                               backing:NSBackingStoreBuffered defer:NO];
        NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(10, 20, 60, 40)];
        CALayer *root = [CALayer layer], *flipped = [CALayer layer];
        flipped.anchorPoint = CGPointZero;
        flipped.geometryFlipped = YES;
        flipped.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
        [root addSublayer:flipped];
        v.layer = root;
        v.wantsLayer = YES;
        [window.contentView addSubview:v];
        CALayerHost *nobody = [CALayerHost new], *host = [CALayerHost new];
        nobody.contextId = ident ^ 0x5a5a5a5a; /* no such context: empty */
        [flipped addSublayer:nobody];
        host.contextId = ident;
        [flipped addSublayer:host];

        /* the first time it is drawn, not some time later */
        uint32_t pixels[60 * 40] = {0};
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(pixels, 60, 40, 8, 240, rgb, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
        [root renderInContext:c];
        CHECK((pixels[5 * 60 + 20] & 0xFFFFFF) == RED && (pixels[25 * 60 + 20] & 0xFFFFFF) == GREEN);

        [window makeKeyAndOrderFront:nil];
        SOON(at(20, 5) == RED);
        CHECK(at(20, 25) == GREEN);
        CHECK(at(45, 2) == YELLOW && at(45, 7) == BLUE); /* the image, upright */
        CHECK(at(45, 15) == RED);
        CHECK(at(45, 22) == CYAN && at(45, 27) != CYAN); /* drawn at the small Ys, which are on top */
        CHECK(at(5, 35) == GREEN);

        ASK("2");
        SOON(at(20, 5) == BLUE && at(5, 35) != GREEN);
        ANSWER('2');
        ASK("3");
        ANSWER('3');
        SOON(at(20, 15) == YELLOW);
        CHECK(at(20, 5) != YELLOW && at(20, 5) != BLUE && at(20, 35) == GREEN);
        ASK("4");
        ANSWER('4');
        SOON(at(20, 15) == RED && at(20, 35) == RED);

        /* the same context, a second time */
        CALayerHost *again = [CALayerHost new];
        again.contextId = ident;
        again.position = CGPointMake(50, 0);
        [flipped addSublayer:again];
        SOON(at(55, 15) == RED);

        ASK("5");
        ANSWER('5');
        SOON(at(20, 15) != RED && at(45, 15) != RED && at(55, 15) != RED);
        ASK("6");
        int status = -1;
        CHECK(waitpid(pid, &status, 0) == pid && status == 0);

        /* a context of this process */
        CAContext *own = [CAContext contextWithCGSConnection:0 options:@{}];
        CALayer *mine = [CALayer layer];
        mine.geometryFlipped = YES;
        CALayer *square = add(mine, 0, 0, 10, 10);
        void *s = frame(10, 10, RED, GREEN);
        square.contents = (__bridge id)s;
        own.layer = mine;
        host.contextId = own.contextId;
        SOON(at(5, 2) == RED && at(5, 7) == GREEN);
        square.position = CGPointMake(20, 0);
        SOON(at(25, 2) == RED && at(5, 2) != RED);

        /* drawn again when asked, for all of it or a part */
        CALayer *drawn = add(mine, 40, 0, 10, 10);
        Painter *painter = [Painter new];
        drawn.delegate = painter;
        [drawn setNeedsDisplay];
        SOON(at(45, 2) == CYAN);
        turn(0.1);
        painter.red = YES;
        [drawn setNeedsDisplayInRect:CGRectMake(0, 0, 10, 5)];
        SOON(at(45, 2) == RED);
        turn(0.1);
        painter.red = NO;
        [drawn setNeedsDisplay];
        SOON(at(45, 2) == CYAN);
    }
    puts("quartzcore remote_layers ok");
    return 0;
}
