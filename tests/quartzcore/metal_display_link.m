// CAMetalDisplayLink gives its delegate a drawable each frame, and none while
// it is paused or once it is invalid.
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Drawer : NSObject <CAMetalDisplayLinkDelegate>
@property int frames;
@end
@implementation Drawer
- (void)metalDisplayLink:(CAMetalDisplayLink *)link needsUpdate:(CAMetalDisplayLinkUpdate *)update {
    self.frames++;
    CHECK([[update.drawable texture] width] == 32 && update.targetTimestamp > 0);
    CHECK(update.targetPresentationTimestamp > update.targetTimestamp); // two frames ahead unless told otherwise
}
@end

static void run(double seconds) { [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]]; }

int main(void) {
    @autoreleasepool {
        CAMetalLayer *layer = [CAMetalLayer layer];
        void *metal = dlopen("/System/Library/Frameworks/Metal.framework/Metal", RTLD_LAZY);
        id (*device)(void) __attribute__((ns_returns_retained)) = dlsym(metal, "MTLCreateSystemDefaultDevice");
        layer.device = device ? device() : nil;
        layer.drawableSize = CGSizeMake(32, 16);
        CHECK(layer.device);
        Drawer *drawer = [Drawer new];
        CAMetalDisplayLink *link = [[CAMetalDisplayLink alloc] initWithMetalLayer:layer];
        CHECK(link.preferredFrameLatency == 2 && !link.paused);
        link.delegate = drawer;
        [link addToRunLoop:NSRunLoop.currentRunLoop forMode:NSRunLoopCommonModes];
        for (int i = 0; i < 100 && drawer.frames < 3; i++) run(0.02);
        CHECK(drawer.frames >= 3);
        link.paused = YES;
        run(0.02);
        int before = drawer.frames;
        run(0.1);
        CHECK(link.paused && drawer.frames == before);
        link.paused = NO;
        for (int i = 0; i < 100 && drawer.frames == before; i++) run(0.02);
        CHECK(drawer.frames > before);
        [link invalidate];
        before = drawer.frames;
        run(0.1);
        CHECK(drawer.frames == before);
        puts("display link ok");
    }
    return 0;
}
