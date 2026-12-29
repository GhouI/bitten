/* NSShowAnimationEffect: the puff of smoke an item goes in when it is dragged
 * off a bar and let go. Its look is our own. */
#import <AppKit/AppKit.h>
#include <math.h>

@interface BNPuffView : NSView
@property CGFloat progress;
@end
@implementation BNPuffView
/* Round clouds that drift outwards, shrink and fade. */
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    CGFloat side = MIN(b.size.width, b.size.height), t = _progress;
    for (int i = 0; i < 7; i++) {
        CGFloat angle = i * 2 * M_PI / 6, away = i == 6 ? 0 : side * (0.12 + 0.2 * t), r = side * (0.17 - 0.09 * t);
        NSRect cloud = NSMakeRect(NSMidX(b) + away * cos(angle) - r, NSMidY(b) + away * sin(angle) - r, 2 * r, 2 * r);
        [[NSColor colorWithSRGBRed:0.82 green:0.82 blue:0.84 alpha:0.85 * (1 - t)] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:cloud] fill];
    }
}
@end

void NSShowAnimationEffect(NSAnimationEffect effect, NSPoint center, NSSize size, id delegate, SEL didEnd, void *context) {
    if (size.width <= 0 || size.height <= 0) size = NSMakeSize(64, 64);
    NSRect frame = NSMakeRect(center.x - size.width / 2, center.y - size.height / 2, size.width, size.height);
    NSWindow *w = [[NSWindow alloc] initWithContentRect:frame styleMask:0 backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    w.opaque = NO;
    w.backgroundColor = [NSColor clearColor];
    w.hasShadow = NO;
    w.ignoresMouseEvents = YES;
    w.level = NSPopUpMenuWindowLevel;
    BNPuffView *puff = [[BNPuffView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    w.contentView = puff;
    [w orderFront:nil];
    NSDate *start = [NSDate date];
    NSTimer *timer = [NSTimer timerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *tick) {
        CGFloat t = -start.timeIntervalSinceNow / 0.35;
        if (t < 1) {
            puff.progress = MAX(0, t);
            puff.needsDisplay = YES;
            return;
        }
        [tick invalidate];
        [w orderOut:nil];
        if (delegate && didEnd && [delegate respondsToSelector:didEnd])
            ((void (*)(id, SEL, void *))[delegate methodForSelector:didEnd])(delegate, didEnd, context);
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}
