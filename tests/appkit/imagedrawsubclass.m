/* The NSImage subclass in VLC's Growl framework calls super's long selector. */
#import <AppKit/AppKit.h>

static unsigned invocations;
@interface CompositingImage : NSImage
@end
@implementation CompositingImage
- (void)drawInRect:(NSRect)rect {
    if (++invocations > 1) return; /* Report recursion without overflowing the test's stack. */
    [super drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
}
@end

int main(void) {
    @autoreleasepool {
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, 8, 8, 8, 32, rgb, kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(rgb);
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO]];
        NSImage *image = [CompositingImage imageWithSize:NSMakeSize(8, 8) flipped:NO drawingHandler:^BOOL(NSRect r) {
            [[NSColor redColor] setFill];
            NSRectFill(r);
            return YES;
        }];
        [image drawInRect:NSMakeRect(0, 0, 8, 8)];
        const uint8_t *pixels = CGBitmapContextGetData(ctx);
        BOOL rendered = pixels[32 * 4 + 4 * 4] > 200 && pixels[32 * 4 + 4 * 4 + 3] > 200;
        CGContextRelease(ctx);
        return invocations == 1 && rendered ? 0 : 1;
    }
}
