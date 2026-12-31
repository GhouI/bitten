// Input as CoreGraphics sees it: events posted to our own windows arrive, taps
// see, change and keep them, event sources know what is held down, and NSEvent
// and CGEvent turn into each other. Also the list of our windows and pictures
// of them.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

enum {
    kCGEventLeftMouseDown = 1, kCGEventLeftMouseUp, kCGEventRightMouseDown, kCGEventRightMouseUp, kCGEventKeyDown = 10,
};
@interface NSEvent (Test)
+ (NSEvent *)eventWithCGEvent:(CGEventRef)event;
- (CGEventRef)CGEvent;
@end
typedef struct Port *Port;
typedef CGEventRef (*Tap)(void *proxy, CGEventType type, CGEventRef event, void *info);
Port CGEventTapCreate(uint32_t, uint32_t, uint32_t, uint64_t, Tap, void *), CGEventTapCreateForPid(pid_t, uint32_t, uint32_t, uint64_t, Tap, void *);
void CGEventTapEnable(Port, bool), CFMachPortInvalidate(Port);
bool CGEventTapIsEnabled(Port);
CFRunLoopSourceRef CFMachPortCreateRunLoopSource(CFAllocatorRef, Port, CFIndex);
struct information { uint32_t id, where, options; uint64_t mask; pid_t tapping, tapped; bool enabled; float least, average, most; };
int32_t CGGetEventTapList(uint32_t, struct information *, uint32_t *);
CGEventRef CGEventCreateMouseEvent(CGEventSourceRef, CGEventType, CGPoint, CGMouseButton), CGEventCreateKeyboardEvent(CGEventSourceRef, CGKeyCode, bool);
CGEventRef CGEventCreateFromData(CFAllocatorRef, CFDataRef);
CFDataRef CGEventCreateData(CFAllocatorRef, CGEventRef);
void CGEventKeyboardSetUnicodeString(CGEventRef, unsigned long, const UniChar *);
uint32_t CGEventSourceCounterForEventType(CGEventSourceStateID, CGEventType);
CFArrayRef CGWindowListCreate(uint32_t, uint32_t), CGWindowListCopyWindowInfo(uint32_t, uint32_t), CGWindowListCreateDescriptionFromArray(CFArrayRef);
CGImageRef CGWindowListCreateImage(CGRect, uint32_t, uint32_t, uint32_t), CGWindowListCreateImageFromArray(CGRect, CFArrayRef, uint32_t);
int32_t CGSMainConnectionID(void), _CGSDefaultConnection(void), CGSDefaultConnectionForThread(void), CGSSetWindowAlpha(int32_t, uint32_t, float);
void *CGDirectDisplayCopyCurrentMetalDevice(uint32_t);

@interface Seen : NSView
@property NSMutableArray<NSEvent *> *events;
@property NSColor *colour;
@end
@implementation Seen
- (BOOL)acceptsFirstResponder { return YES; }
- (void)drawRect:(NSRect)r { [self.colour set]; NSRectFill(self.bounds); }
- (void)mouseDown:(NSEvent *)e { [self.events addObject:e]; }
- (void)mouseUp:(NSEvent *)e { [self.events addObject:e]; }
- (void)rightMouseDown:(NSEvent *)e { [self.events addObject:e]; }
- (void)keyDown:(NSEvent *)e { [self.events addObject:e]; }
- (void)scrollWheel:(NSEvent *)e { [self.events addObject:e]; }
@end

static void settle(void) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]]; }
static Seen *window_at(NSRect r, NSColor *colour) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:r styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    Seen *v = [[Seen alloc] initWithFrame:NSMakeRect(0, 0, r.size.width, r.size.height)];
    v.events = [NSMutableArray array];
    v.colour = colour;
    w.title = @"Seen";
    w.contentView = v;
    [w makeFirstResponder:v];
    [w makeKeyAndOrderFront:nil];
    [w display];
    return v;
}
static void post(CGEventRef e) { CGEventPost(0, e); CFRelease(e); }

static struct { int calls; CGEventType last; int mode; } tapped;
static CGEventRef tap(void *proxy, CGEventType type, CGEventRef e, void *info) {
    tapped.calls++, tapped.last = type;
    CHECK(info == &tapped);
    if (tapped.mode == 1) return NULL;
    if (tapped.mode == 2) CGEventSetLocation(e, CGPointMake(CGEventGetLocation(e).x + 5, CGEventGetLocation(e).y));
    if (tapped.mode == 3) return CGEventCreateKeyboardEvent(NULL, 11, true);          /* b */
    return e;
}
static void pixel(CGImageRef image, size_t x, size_t y, int r, int g, int b) {
    CFDataRef d = CGDataProviderCopyData(CGImageGetDataProvider(image));
    const uint8_t *p = CFDataGetBytePtr(d) + (y * CGImageGetWidth(image) + x) * 4;
    if (abs(p[0] - r) > 3 || abs(p[1] - g) > 3 || abs(p[2] - b) > 3) { printf("FAIL pixel %zu,%zu: %d %d %d\n", x, y, p[0], p[1], p[2]); exit(1); }
    CFRelease(d);
}

int main(void) {
    @autoreleasepool {
        setenv("BITTEN_DISPLAY_PORT", "0", 0);
        NSApplication *app = [NSApplication sharedApplication];
        [app finishLaunching];
        CGFloat high = NSScreen.mainScreen.frame.size.height;
        /* 100x80 at 200, 300 from the top left, and one half over it */
        Seen *red = window_at(NSMakeRect(200, high - 380, 100, 80), [NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1]);
        settle();
        uint32_t first = (uint32_t)red.window.windowNumber;

        post(CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, CGPointMake(210, 320), 0));
        settle();
        CHECK(red.events.count == 1 && NSEqualPoints(red.events[0].locationInWindow, NSMakePoint(10, 60)));
        CHECK(CGEventSourceButtonState(0, 0) && !CGEventSourceButtonState(0, 1));
        CGEventRef now = CGEventCreate(NULL);
        CHECK(CGPointEqualToPoint(CGEventGetLocation(now), CGPointMake(210, 320)));
        CFRelease(now);
        post(CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, CGPointMake(210, 320), 0));
        post(CGEventCreateMouseEvent(NULL, kCGEventRightMouseDown, CGPointMake(220, 330), 1));
        post(CGEventCreateMouseEvent(NULL, kCGEventRightMouseUp, CGPointMake(220, 330), 1));
        post(CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, CGPointMake(20, 20), 0));       /* nobody's */
        settle();
        CHECK(red.events.count == 3 && red.events[2].type == NSEventTypeRightMouseDown && !CGEventSourceButtonState(0, 0));
        CHECK(CGEventSourceCounterForEventType(0, kCGEventLeftMouseDown) == 1 && CGEventSourceSecondsSinceLastEventType(0, kCGEventRightMouseDown) < 5);

        /* keys: by their code, and with a text of their own */
        [red.events removeAllObjects];
        post(CGEventCreateKeyboardEvent(NULL, 0, true));
        settle();
        CHECK(red.events.count == 1 && red.events[0].keyCode == 0 && CGEventSourceKeyState(0, 0));
        post(CGEventCreateKeyboardEvent(NULL, 0, false));
        CGEventRef typed = CGEventCreateKeyboardEvent(NULL, 0, true);
        UniChar omega = 0x3a9;
        CGEventKeyboardSetUnicodeString(typed, 1, &omega);
        post(typed);
        settle();
        CHECK(red.events.count == 2 && [red.events[1].characters isEqualToString:@"Ω"]);

        /* a tap: nothing before it is in a run loop, then listening, moving, keeping, replacing */
        [red.events removeAllObjects];
        Port port = CGEventTapCreate(1, 0, 0, ~0ull, tap, &tapped);
        CHECK(port && CGEventTapIsEnabled(port));
        post(CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, CGPointMake(210, 320), 0));
        settle();
        CHECK(tapped.calls == 0 && red.events.count == 1);
        CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, port, 0);
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopCommonModes);
        post(CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, CGPointMake(210, 320), 0));
        settle();
        CHECK(tapped.calls == 1 && tapped.last == kCGEventLeftMouseUp && red.events.count == 2);
        tapped.mode = 2;
        post(CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, CGPointMake(210, 320), 0));
        settle();
        CHECK(red.events.count == 3 && red.events[2].locationInWindow.x == 15);
        tapped.mode = 1;
        post(CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, CGPointMake(210, 320), 0));
        settle();
        CHECK(tapped.calls == 3 && red.events.count == 3 && CGEventSourceButtonState(0, 0));       /* never let go */
        tapped.mode = 3;
        post(CGEventCreateKeyboardEvent(NULL, 0, true));
        settle();
        CHECK(red.events.count == 4 && red.events[3].keyCode == 11);
        struct information list[4];
        uint32_t taps = 0;
        CHECK(!CGGetEventTapList(4, list, &taps) && taps == 1 && list[0].enabled && list[0].tapping == getpid() && list[0].where == 1);
        CGEventTapEnable(port, false);
        CHECK(!CGEventTapIsEnabled(port));
        post(CGEventCreateKeyboardEvent(NULL, 0, true));
        settle();
        CHECK(red.events.count == 5 && red.events[4].keyCode == 0 && tapped.calls == 4);
        CFMachPortInvalidate(port);
        CHECK(!CGGetEventTapList(4, list, &taps) && taps == 0);
        /* one that only asked for other events, and another program's */
        Port keys = CGEventTapCreateForPid(getpid(), 0, 0, 1ull << kCGEventKeyDown, tap, &tapped), other = CGEventTapCreateForPid(1, 0, 0, ~0ull, tap, &tapped);
        CFRelease(CFMachPortCreateRunLoopSource(NULL, keys, 0));
        CFRelease(CFMachPortCreateRunLoopSource(NULL, other, 0));
        tapped.mode = 0;
        post(CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, CGPointMake(210, 320), 0));
        post(CGEventCreateKeyboardEvent(NULL, 0, true));
        settle();
        CHECK(tapped.calls == 5 && tapped.last == kCGEventKeyDown);
        CFRelease(keys);
        CFRelease(other);

        /* as bytes, and as an NSEvent */
        CGEventRef e = CGEventCreateMouseEvent(NULL, kCGEventRightMouseDown, CGPointMake(12, 34), 1);
        CGEventSetFlags(e, NSEventModifierFlagShift);
        CGEventSetIntegerValueField(e, 1, 2);
        CFDataRef bytes = CGEventCreateData(NULL, e);
        CGEventRef same = CGEventCreateFromData(NULL, bytes);
        CHECK(same && CGEventGetType(same) == kCGEventRightMouseDown && CGPointEqualToPoint(CGEventGetLocation(same), CGPointMake(12, 34)));
        CHECK(CGEventGetFlags(same) == NSEventModifierFlagShift && CGEventGetIntegerValueField(same, 1) == 2 && CGEventGetDoubleValueField(same, 1) == 2);
        CHECK(!CGEventCreateFromData(NULL, (__bridge CFDataRef)[NSData dataWithBytes:"no" length:2]));
        NSEvent *ns = [NSEvent eventWithCGEvent:same];
        CHECK(ns.type == NSEventTypeRightMouseDown && ns.clickCount == 2 && ns.modifierFlags == NSEventModifierFlagShift && ns.locationInWindow.y == high - 34);
        CHECK([ns CGEvent] && CGPointEqualToPoint(CGEventGetLocation([ns CGEvent]), CGPointMake(12, 34)));
        CGEventRef key = CGEventCreateKeyboardEvent(NULL, 11, true);
        CGEventSetFlags(key, NSEventModifierFlagShift);
        CHECK([[NSEvent eventWithCGEvent:key].characters isEqualToString:@"B"]);

        /* the windows, front to back */
        Seen *blue = window_at(NSMakeRect(250, high - 380, 100, 80), [NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:1]);
        settle();
        uint32_t second = (uint32_t)blue.window.windowNumber;
        CFArrayRef ids = CGWindowListCreate(1, 0);
        CHECK(CFArrayGetCount(ids) == 2 && (uint32_t)(uintptr_t)CFArrayGetValueAtIndex(ids, 0) == second && (uint32_t)(uintptr_t)CFArrayGetValueAtIndex(ids, 1) == first);
        NSArray *about = (__bridge_transfer id)CGWindowListCopyWindowInfo(2, first);                  /* above the first */
        CHECK(about.count == 1 && [about[0][@"kCGWindowNumber"] unsignedIntValue] == second);
        about = (__bridge_transfer id)(CGWindowListCreateDescriptionFromArray(ids));
        CHECK(about.count == 2 && [about[1][@"kCGWindowName"] isEqual:@"Seen"] && [about[1][@"kCGWindowOwnerPID"] intValue] == getpid());
        CHECK([about[1][@"kCGWindowBounds"] isEqual:(@{@"X": @200, @"Y": @300, @"Width": @100, @"Height": @80})] && [about[1][@"kCGWindowIsOnscreen"] boolValue]);
        CGImageRef one = CGWindowListCreateImage(CGRectNull, 8, first, 1), both = CGWindowListCreateImageFromArray(CGRectNull, ids, 0);
        CHECK(CGImageGetWidth(one) == 100 && CGImageGetHeight(one) == 80);
        pixel(one, 75, 40, 255, 0, 0);
        CHECK(CGImageGetWidth(both) == 150);
        pixel(both, 25, 40, 255, 0, 0);
        pixel(both, 75, 40, 0, 0, 255);
        CHECK(CGWindowListCreateImage(CGRectNull, 8, 999999, 0) == NULL);

        CHECK(CGSMainConnectionID() == _CGSDefaultConnection() && CGSMainConnectionID() == CGSDefaultConnectionForThread());
        CHECK(CGSSetWindowAlpha(CGSMainConnectionID(), first, 0.5f) == 0 && red.window.alphaValue == 0.5);
        CHECK(CGSSetWindowAlpha(CGSMainConnectionID(), 999999, 0.5f) != 0);
        id device = (__bridge_transfer id)(CGDirectDisplayCopyCurrentMetalDevice(1));
        CHECK([device respondsToSelector:@selector(name)]);
        puts("cgevents ok");
    }
    return 0;
}
