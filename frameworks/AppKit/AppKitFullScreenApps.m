/* AppKit methods that programs with an event loop and drawing of their own
 * (SDL's, Blender's) send and that affect nothing else here: there is no
 * trackpad, no pointer to confine and no menu bar of the system's. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static const char touch_key, confinement_key;

@implementation NSView (BittenFullScreenApps)
- (BOOL)acceptsTouchEvents { return [objc_getAssociatedObject(self, &touch_key) boolValue]; }
- (void)setAcceptsTouchEvents:(BOOL)accepts { objc_setAssociatedObject(self, &touch_key, @(accepts), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)mouse:(NSPoint)point inRect:(NSRect)rect { return NSMouseInRect(point, rect, self.isFlipped); }
@end

@implementation NSEvent (BittenFullScreenApps)
static BOOL coalescing = YES;
+ (BOOL)isMouseCoalescingEnabled { return coalescing; }
+ (void)setMouseCoalescingEnabled:(BOOL)enabled { coalescing = enabled; }
@end

@implementation NSWindow (BittenFullScreenApps)
/* This program's windows, front to back: it sees no others. */
+ (NSArray<NSNumber *> *)windowNumbersWithOptions:(NSUInteger)options {
    NSMutableArray *numbers = [NSMutableArray array];
    for (NSWindow *w in NSApp.orderedWindows)
        if (w.isVisible) [numbers addObject:@(w.windowNumber)];
    return numbers;
}
/* Every window is drawn with eight bits a component. */
- (void)setDynamicDepthLimit:(BOOL)limited {}
- (NSInteger)depthLimit { return 0; }
- (void)setDepthLimit:(NSInteger)limit {}
- (BOOL)hasDynamicDepthLimit { return NO; }
- (NSRect)mouseConfinementRect { return [objc_getAssociatedObject(self, &confinement_key) rectValue]; }
- (void)setMouseConfinementRect:(NSRect)rect {
    objc_setAssociatedObject(self, &confinement_key, [NSValue valueWithRect:rect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSMenu (BittenFullScreenApps)
static BOOL bar_visible = YES;
+ (BOOL)menuBarVisible { return bar_visible; }
+ (void)setMenuBarVisible:(BOOL)visible { bar_visible = visible; }
@end

@implementation NSWorkspace (BittenFullScreenApps)
- (BOOL)openFile:(NSString *)path withApplication:(NSString *)application { return [self openFile:path]; }
@end

@implementation NSImage (BittenPasteboard)
static NSString *image_type(NSPasteboard *board) {
    return [board availableTypeFromArray:@[NSPasteboardTypePNG, @"public.jpeg", NSPasteboardTypeTIFF]];
}
+ (BOOL)canInitWithPasteboard:(NSPasteboard *)board { return image_type(board) != nil; }
- (instancetype)initWithPasteboard:(NSPasteboard *)board {
    NSString *type = image_type(board);
    return [self initWithData:type ? [board dataForType:type] : nil];
}
@end

@implementation NSStatusItem (BittenFullScreenApps)
- (void)drawStatusBarBackgroundInRect:(NSRect)rect withHighlight:(BOOL)highlighted {
    if (!highlighted) return;
    [NSColor.selectedContentBackgroundColor setFill];
    NSRectFill(rect);
}
@end

@implementation NSBezierPath (BittenFullScreenApps)
/* Each subpath from its end to its start. */
- (NSBezierPath *)bezierPathByReversingPath {
    typedef struct { int curve; CGPoint from, c1, c2, to; } segment;
    NSBezierPath *reversed = [self copy];
    [reversed removeAllPoints];
    __block CGPoint at = CGPointZero, start = CGPointZero;
    __block BOOL closed = NO, begun = NO;
    NSMutableData *segments = [NSMutableData data];
    void (^finish)(void) = ^{
        const segment *s = segments.bytes;
        size_t n = segments.length / sizeof *s;
        if (begun) [reversed moveToPoint:at];
        while (n--) {
            if (s[n].curve) [reversed curveToPoint:s[n].from controlPoint1:s[n].c2 controlPoint2:s[n].c1];
            else [reversed lineToPoint:s[n].from];
        }
        if (closed) [reversed closePath];
        segments.length = 0;
        begun = closed = NO;
    };
    void (^add)(segment) = ^(segment s) {
        if (closed) finish();
        begun = YES;
        [segments appendBytes:&s length:sizeof s];
        at = s.to;
    };
    CGPathApplyWithBlock(self.CGPath, ^(const CGPathElement *e) {
        const CGPoint *p = e->points;
        switch (e->type) {
        case kCGPathElementMoveToPoint:
            finish();
            begun = YES;
            at = start = p[0];
            break;
        case kCGPathElementAddLineToPoint: add((segment){0, at, CGPointZero, CGPointZero, p[0]}); break;
        case kCGPathElementAddQuadCurveToPoint: {
            CGPoint a = {at.x + (p[0].x - at.x) * 2 / 3, at.y + (p[0].y - at.y) * 2 / 3};
            CGPoint b = {p[1].x + (p[0].x - p[1].x) * 2 / 3, p[1].y + (p[0].y - p[1].y) * 2 / 3};
            add((segment){1, at, a, b, p[1]});
            break;
        }
        case kCGPathElementAddCurveToPoint: add((segment){1, at, p[0], p[1], p[2]}); break;
        case kCGPathElementCloseSubpath:
            if (!CGPointEqualToPoint(at, start)) add((segment){0, at, CGPointZero, CGPointZero, start});
            closed = YES;
            break;
        }
    });
    finish();
    return reversed;
}
@end

void NSDrawWindowBackground(NSRect rect) {
    [NSColor.windowBackgroundColor setFill];
    NSRectFill(rect);
}
