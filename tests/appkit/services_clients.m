/* The C calls that lead into AppKit: accessibility clients asking about this
 * program's own windows, hot keys typed in them, print records kept as data,
 * and Icon Services. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CFSTR(s) ((__bridge CFStringRef)@s)

#define CHECK(c) do { if (!(c)) { printf("FAIL services_clients.m:%d: %s\n", __LINE__, #c); exit(1); } } while (0)
typedef int AXError;
CFTypeRef AXUIElementCreateApplication(int), AXUIElementCreateSystemWide(void), AXValueCreate(uint32_t, const void *);
AXError AXUIElementCopyAttributeValue(CFTypeRef, CFStringRef, CFTypeRef *), AXUIElementCopyAttributeNames(CFTypeRef, CFArrayRef *), AXUIElementCopyActionNames(CFTypeRef, CFArrayRef *);
AXError AXUIElementCopyParameterizedAttributeNames(CFTypeRef, CFArrayRef *), AXUIElementCopyParameterizedAttributeValue(CFTypeRef, CFStringRef, CFTypeRef, CFTypeRef *);
AXError AXUIElementSetAttributeValue(CFTypeRef, CFStringRef, CFTypeRef), AXUIElementIsAttributeSettable(CFTypeRef, CFStringRef, Boolean *), AXUIElementPerformAction(CFTypeRef, CFStringRef);
AXError AXUIElementCopyElementAtPosition(CFTypeRef, float, float, CFTypeRef *), AXUIElementGetPid(CFTypeRef, int *), AXUIElementGetAttributeValueCount(CFTypeRef, CFStringRef, CFIndex *);
Boolean AXValueGetValue(CFTypeRef, uint32_t, void *);
unsigned long AXUIElementGetTypeID(void);
AXError AXObserverCreateWithInfoCallback(int, void *, CFTypeRef *), AXObserverAddNotification(CFTypeRef, CFTypeRef, CFStringRef, void *), AXObserverRemoveNotification(CFTypeRef, CFTypeRef, CFStringRef);
CFRunLoopSourceRef AXObserverGetRunLoopSource(CFTypeRef);

@interface Dial : NSView
@property int turns;
@end
@implementation Dial
- (NSArray *)accessibilityParameterizedAttributeNames { return @[ @"AXTwice" ]; }
- (id)accessibilityAttributeValue:(NSString *)a forParameter:(id)p { return [a isEqual:@"AXTwice"] ? @([p intValue] * 2) : nil; }
- (BOOL)accessibilityPerformIncrement { self.turns++; return YES; }
@end
@interface Target : NSObject
@property int presses;
@end
@implementation Target
- (void)press:(id)sender { self.presses++; }
@end

static id value(CFTypeRef e, NSString *name) {
    CFTypeRef v = NULL;
    AXError error = AXUIElementCopyAttributeValue(e, (__bridge CFStringRef)name, &v);
    return error ? nil : (__bridge_transfer id)v;
}
static int notices, moves, with_info;
static void noticed(CFTypeRef observer, CFTypeRef element, CFStringRef name, CFDictionaryRef info, void *context) {
    if (CFEqual(name, CFSTR("AXWindowMoved"))) { moves++; return; }
    notices++;
    if (info) with_info += [((__bridge NSDictionary *)info)[@"n"] intValue];
    *(int *)context += 1;
}
static void turn(double seconds) { CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false); }

static void accessibility(NSWindow *window, NSButton *button, NSTextField *field, Dial *dial, Target *target) {
    CFTypeRef app = AXUIElementCreateApplication(getpid()), all = AXUIElementCreateSystemWide(), other = AXUIElementCreateApplication(1), out = NULL;
    int pid = 0;
    CHECK(app && all && CFGetTypeID(app) == AXUIElementGetTypeID() && AXUIElementGetPid(app, &pid) == 0 && pid == getpid());
    CHECK(AXUIElementCopyAttributeValue(other, CFSTR("AXRole"), &out) == -25204 && !out);
    CHECK([value(app, @"AXRole") isEqual:@"AXApplication"] && AXUIElementCopyAttributeValue(app, CFSTR("AXNoSuch"), &out) == -25205);
    NSArray *windows = value(app, @"AXWindows");
    CHECK(windows.count == 1);
    CFTypeRef w = (__bridge CFTypeRef)windows[0];
    CHECK([value(w, @"AXTitle") isEqual:@"Clients"] && [value(w, @"AXRole") isEqual:@"AXWindow"]);
    CGPoint at = {40, 60}, got = {0, 0};
    CGSize size = {0, 0};
    id move = (__bridge_transfer id)AXValueCreate(1, &at);
    CHECK(AXUIElementSetAttributeValue(w, CFSTR("AXPosition"), (__bridge CFTypeRef)move) == 0);
    CHECK(AXValueGetValue((__bridge CFTypeRef)value(w, @"AXPosition"), 1, &got) && got.x == 40 && got.y == 60);
    CHECK(NSMaxY(window.frame) == NSMaxY(NSScreen.screens.firstObject.frame) - 60);
    CHECK(AXValueGetValue((__bridge CFTypeRef)value(w, @"AXSize"), 2, &size) && size.width == window.frame.size.width && !AXValueGetValue((__bridge CFTypeRef)move, 2, &size));
    CFIndex n = 0;
    CHECK(AXUIElementGetAttributeValueCount(w, CFSTR("AXChildren"), &n) == 0 && n == 3);

    CFTypeRef b = NULL, f = NULL, d = NULL;
    for (id child in value(w, @"AXChildren")) {
        NSString *role = value((__bridge CFTypeRef)child, @"AXRole");
        CFTypeRef c = CFRetain((__bridge CFTypeRef)child);
        if ([role isEqual:@"AXButton"]) b = c;
        else if ([role isEqual:@"AXTextField"]) f = c;
        else d = c;
    }
    CHECK(b && f && d && [value(b, @"AXTitle") isEqual:@"Press"] && CFEqual((__bridge CFTypeRef)value(b, @"AXWindow"), w));
    CFArrayRef names = NULL;
    CHECK(AXUIElementCopyActionNames(b, &names) == 0 && [(__bridge NSArray *)names isEqual:@[ @"AXPress" ]]);
    CHECK(AXUIElementPerformAction(b, CFSTR("AXPress")) == 0 && target.presses == 1 && AXUIElementPerformAction(b, CFSTR("AXIncrement")) == -25206);
    Boolean can = 0;
    CHECK(AXUIElementIsAttributeSettable(f, CFSTR("AXValue"), &can) == 0 && can && AXUIElementIsAttributeSettable(f, CFSTR("AXRole"), &can) == 0 && !can);
    CHECK(AXUIElementSetAttributeValue(f, CFSTR("AXValue"), CFSTR("typed")) == 0 && [field.stringValue isEqual:@"typed"] && [value(f, @"AXValue") isEqual:@"typed"]);
    CHECK(AXUIElementSetAttributeValue(f, CFSTR("AXFocused"), kCFBooleanTrue) == 0 && CFEqual((__bridge CFTypeRef)value(app, @"AXFocusedUIElement"), f));
    CHECK(AXUIElementCopyParameterizedAttributeNames(d, &names) == 0 && [(__bridge NSArray *)names isEqual:@[ @"AXTwice" ]]);
    CHECK(AXUIElementCopyParameterizedAttributeValue(d, CFSTR("AXTwice"), (__bridge CFTypeRef)@21, &out) == 0 && [(__bridge id)out intValue] == 42);
    CHECK(AXUIElementCopyParameterizedAttributeValue(b, CFSTR("AXTwice"), (__bridge CFTypeRef)@21, &out) == -25213);
    CHECK(AXUIElementPerformAction(d, CFSTR("AXIncrement")) == 0 && dial.turns == 1);
    CHECK(AXUIElementCopyAttributeNames(b, &names) == 0 && [(__bridge NSArray *)names containsObject:@"AXTitle"]);
    NSRect r = [window convertRectToScreen:[button convertRect:button.bounds toView:nil]];
    CHECK(AXUIElementCopyElementAtPosition(all, (float)NSMidX(r), (float)(NSMaxY(NSScreen.screens.firstObject.frame) - NSMidY(r)), &out) == 0 && CFEqual(out, b));

    CFTypeRef observer = NULL;
    int told = 0;
    CHECK(AXObserverCreateWithInfoCallback(1, (void *)noticed, &observer) == -25204 && AXObserverCreateWithInfoCallback(getpid(), (void *)noticed, &observer) == 0);
    CHECK(AXObserverAddNotification(observer, b, CFSTR("AXValueChanged"), &told) == 0 && AXObserverAddNotification(observer, b, CFSTR("AXValueChanged"), &told) == -25209);
    CHECK(AXObserverAddNotification(observer, app, CFSTR("AXWindowMoved"), &told) == 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), kCFRunLoopDefaultMode);
    NSAccessibilityPostNotification(field, @"AXValueChanged");
    NSAccessibilityPostNotificationWithUserInfo(button, @"AXValueChanged", @{@"n" : @5});
    CHECK(notices == 0);
    turn(0.1);
    CHECK(notices == 1 && with_info == 5 && told == 1);
    int before = moves;
    [window setFrameOrigin:NSMakePoint(70, 80)];
    turn(0.1);
    CHECK(moves > before && notices == 1);
    CHECK(AXObserverRemoveNotification(observer, b, CFSTR("AXValueChanged")) == 0 && AXObserverRemoveNotification(observer, b, CFSTR("AXValueChanged")) == -25210);
}

/* ---- hot keys ---- */

typedef struct { uint32_t class, kind; } EventTypeSpec;
typedef struct { uint32_t signature, number; } EventHotKeyID;
int InstallEventHandler(void *, void *, unsigned long, const EventTypeSpec *, void *, void **), RegisterEventHotKey(uint32_t, uint32_t, EventHotKeyID, void *, uint32_t, void **), UnregisterEventHotKey(void *);
int GetEventParameter(void *, uint32_t, uint32_t, uint32_t *, unsigned long, unsigned long *, void *);
void *GetApplicationEventTarget(void);
uint32_t GetEventKind(void *);
CGEventRef CGEventCreateKeyboardEvent(CGEventSourceRef, CGKeyCode, bool);
static int hot[2];
static int hot_key(void *next, void *event, void *context) {
    EventHotKeyID which = {0, 0};
    CHECK(GetEventParameter(event, '----', 'hkid', NULL, sizeof which, NULL, &which) == 0 && which.signature == 'Test' && which.number == 9);
    hot[GetEventKind(event) - 5]++;
    return 0;
}
static void type_key(uint16_t code, uint64_t flags) {
    for (int down = 1; down >= 0; down--) {
        CGEventRef e = CGEventCreateKeyboardEvent(NULL, code, down);
        CGEventSetFlags(e, flags);
        CGEventPost(0, e);
        CFRelease(e);
    }
    for (NSEvent *e; (e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.05] inMode:NSDefaultRunLoopMode dequeue:YES]);) [NSApp sendEvent:e];
}
static void hot_keys(void) {
    EventTypeSpec both[] = {{'keyb', 5}, {'keyb', 6}};
    EventHotKeyID id = {'Test', 9};
    void *key = NULL, *again = NULL;
    CHECK(InstallEventHandler(GetApplicationEventTarget(), (void *)hot_key, 2, both, NULL, NULL) == 0);
    CHECK(RegisterEventHotKey(40, 0x100 | 0x200, id, GetApplicationEventTarget(), 0, &key) == 0 && RegisterEventHotKey(40, 0x300, id, GetApplicationEventTarget(), 0, &again) == -9878);
    type_key(40, 0x100000);
    CHECK(!hot[0]);
    type_key(40, 0x100000 | 0x20000);
    CHECK(hot[0] == 1 && hot[1] == 1 && UnregisterEventHotKey(key) == 0);
    type_key(40, 0x100000 | 0x20000);
    CHECK(hot[0] == 1);
}

/* ---- print records and icons ---- */

typedef struct { double top, left, bottom, right; } PMRect;
int PMCreatePrintSettings(void **), PMSetCopies(void *, uint32_t, Boolean), PMGetCopies(void *, uint32_t *), PMSetPageRange(void *, uint32_t, uint32_t), PMGetPageRange(void *, uint32_t *, uint32_t *), PMCopyPrintSettings(void *, void *);
int PMPrintSettingsSetValue(void *, CFStringRef, CFTypeRef, Boolean), PMPrintSettingsGetValue(void *, CFStringRef, CFTypeRef *), PMPrintSettingsCreateDataRepresentation(void *, CFDataRef *, uint32_t), PMPrintSettingsCreateWithDataRepresentation(CFDataRef, void **);
int PMCreatePageFormat(void **), PMSetOrientation(void *, uint16_t, Boolean), PMGetOrientation(void *, uint16_t *), PMGetUnadjustedPageRect(void *, PMRect *), PMGetAdjustedPageRect(void *, PMRect *);
int PMPageFormatCreateDataRepresentation(void *, CFDataRef *, uint32_t), PMPageFormatCreateWithDataRepresentation(CFDataRef, void **);
static void printing(void) {
    void *a, *b, *c, *format, *read;
    uint32_t copies = 0, first = 0, last = 0;
    uint16_t orientation = 0;
    CFDataRef data;
    CFTypeRef v = NULL;
    CHECK(PMCreatePrintSettings(&a) == 0 && PMCreatePrintSettings(&b) == 0 && PMSetPageRange(a, 2, 5) == 0);
    CHECK(PMPrintSettingsSetValue(a, CFSTR("com.apple.print.PrintSettings.PMCopies"), (__bridge CFTypeRef)@3, false) == 0 && PMGetCopies(a, &copies) == 0 && copies == 3);
    CHECK(PMPrintSettingsSetValue(a, CFSTR("OutputOrder"), CFSTR("Reverse"), false) == 0 && PMCopyPrintSettings(a, b) == 0 && PMSetCopies(a, 1, false) == 0);
    CHECK(PMPrintSettingsCreateDataRepresentation(b, &data, 0) == 0 && PMPrintSettingsCreateWithDataRepresentation(data, &c) == 0);
    CHECK(PMGetCopies(c, &copies) == 0 && copies == 3 && PMGetPageRange(c, &first, &last) == 0 && first == 2 && last == 5);
    CHECK(PMPrintSettingsGetValue(c, CFSTR("OutputOrder"), &v) == 0 && CFEqual(v, CFSTR("Reverse")) && PMPrintSettingsGetValue(c, CFSTR("Nothing"), &v) != 0 && !v);
    CHECK(PMPageFormatCreateWithDataRepresentation(data, &read) != 0 && !read);
    PMRect whole, turned, again;
    CHECK(PMCreatePageFormat(&format) == 0 && PMSetOrientation(format, 2, false) == 0 && PMPageFormatCreateDataRepresentation(format, &data, 0) == 0);
    CHECK(PMPageFormatCreateWithDataRepresentation(data, &read) == 0 && PMGetOrientation(read, &orientation) == 0 && orientation == 2);
    CHECK(PMGetUnadjustedPageRect(read, &whole) == 0 && PMGetAdjustedPageRect(read, &turned) == 0 && PMGetAdjustedPageRect(format, &again) == 0);
    CHECK(whole.bottom > whole.right && turned.right == whole.bottom && turned.bottom == whole.right && turned.right == again.right);
}
short GetIconRef(short, uint32_t, uint32_t, void **), ReleaseIconRef(void *);
int PlotIconRefInContext(CGContextRef, const CGRect *, short, short, const void *, uint32_t, void *);
static int inked(const uint8_t *p, int x0, int x1) {
    int n = 0;
    for (int y = 0; y < 32; y++) for (int x = x0; x < x1; x++) n += p[(y * 64 + x) * 4 + 3] != 0;
    return n;
}
static void icons(void) {
    static uint8_t pixels[64 * 32 * 4];
    void *folder = NULL, *none = NULL;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(pixels, 64, 32, 8, 256, space, 1 /* premultiplied last */);
    CGRect into = {{0, 0}, {64, 32}};
    CHECK(GetIconRef(-32768, 'macs', 'fldr', &folder) == 0 && folder && GetIconRef(-32768, 'none', 'fldr', &none) == -2580 && !none);
    CHECK(PlotIconRefInContext(c, &into, 8 /* to the left */, 0, NULL, 0, folder) == 0);
    CHECK(inked(pixels, 0, 32) > 200 && inked(pixels, 32, 64) == 0);
    CHECK(PlotIconRefInContext(c, &into, 0, 0, NULL, 0, NULL) == -50 && ReleaseIconRef(folder) == 0);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(20, 20, 300, 200) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
        window.title = @"Clients";
        Target *target = [Target new];
        NSButton *button = [NSButton buttonWithTitle:@"Press" target:target action:@selector(press:)];
        button.frame = NSMakeRect(10, 10, 100, 30);
        NSTextField *field = [NSTextField textFieldWithString:@""];
        field.frame = NSMakeRect(10, 60, 100, 24);
        Dial *dial = [[Dial alloc] initWithFrame:NSMakeRect(150, 10, 50, 50)];
        dial.accessibilityElement = YES;
        for (NSView *v in @[ button, field, dial ]) [window.contentView addSubview:v];
        [window makeKeyAndOrderFront:nil];
        accessibility(window, button, field, dial, target);
        hot_keys();
        printing();
        icons();
        puts("services clients ok");
    }
    return 0;
}
