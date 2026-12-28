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
