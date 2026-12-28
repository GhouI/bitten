// Open Recent and the Window menu's list, tracking rectangles, path
// transforms, colour components and Lab colours, run image bounds, and the
// string and rectangle calls programs link as functions.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
#define NEAR(a, b) (fabs((double)(a) - (double)(b)) < 0.01)

extern CGColorSpaceRef CGColorSpaceCreateLab(const CGFloat *white, const CGFloat *black, const CGFloat *range);
extern CGRect CTRunGetImageBounds(const void *run, CGContextRef context, CFRange range);
extern const void *CTLineCreateWithAttributedString(CFAttributedStringRef);
extern CFArrayRef CTLineGetGlyphRuns(const void *);
extern CGRect CTLineGetImageBounds(const void *, CGContextRef);
extern BOOL equal_rects(NSRect a, NSRect b) __asm__("_NSEqualRects");
extern BOOL equal_points(NSPoint a, NSPoint b) __asm__("_NSEqualPoints");
extern unsigned CFBundleGetVersionNumber(CFBundleRef);

@interface NSWindow (Tracking)
- (void)_bn_trackMouse:(NSEvent *)event;
@end
@interface NSEvent (Crossing)
- (void *)userData;
- (NSInteger)trackingNumber;
@end
static void *entered_with;
static NSInteger entered_number;
@interface Owner : NSObject
@end
@implementation Owner
- (void)mouseEntered:(NSEvent *)e { entered_with = e.userData; entered_number = e.trackingNumber; }
- (void)mouseExited:(NSEvent *)e {}
@end
static unsigned version_of(NSString *version) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"v%d-%@.bundle", getpid(), version]];
    [[NSFileManager defaultManager] createDirectoryAtPath:[dir stringByAppendingPathComponent:@"Contents"] withIntermediateDirectories:YES
                                               attributes:nil error:NULL];
    NSData *plist = [NSPropertyListSerialization dataWithPropertyList:@{@"CFBundleVersion" : version} format:NSPropertyListXMLFormat_v1_0
                                                              options:0 error:NULL];
    CHECK([plist writeToFile:[dir stringByAppendingPathComponent:@"Contents/Info.plist"] atomically:YES]);
    CFBundleRef b = CFBundleCreate(NULL, (__bridge CFURLRef)[NSURL fileURLWithPath:dir]);
    unsigned n = CFBundleGetVersionNumber(b);
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    return n;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSDocumentController *docs = [NSDocumentController sharedDocumentController];
        NSMenu *recent = [[NSMenu alloc] initWithTitle:@"Open Recent"];
        [recent addItemWithTitle:@"Clear Menu" action:@selector(clearRecentDocuments:) keyEquivalent:@""];
        [recent _setMenuName:@"NSRecentDocumentsMenu"];
        [docs noteNewRecentDocumentURL:[NSURL fileURLWithPath:@"/tmp/a.txt"]];
        [docs noteNewRecentDocumentURL:[NSURL fileURLWithPath:@"/tmp/b.txt"]];
        CHECK(recent.numberOfItems == 3 && [[recent.itemArray[0] title] isEqual:@"b.txt"] && [[recent.itemArray[2] title] isEqual:@"Clear Menu"]);
        [docs clearRecentDocuments:nil];
        CHECK(recent.numberOfItems == 1);

        NSMenu *windows = [[NSMenu alloc] initWithTitle:@"Window"];
        [windows addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
        NSApp.windowsMenu = windows;
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:YES];
        [NSApp addWindowsItem:w title:@"One" filename:NO];
        [NSApp changeWindowsItem:w title:@"Two" filename:NO];
        CHECK(windows.numberOfItems == 3 && [windows.itemArray.lastObject.title isEqual:@"Two"]);
        [NSApp removeWindowsItem:w];
        CHECK(windows.numberOfItems == 2);

        NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        NSInteger tag = [v addTrackingRect:v.bounds owner:v userData:NULL assumeInside:NO];
        CHECK(tag && v.trackingAreas.count == 1);
        [v removeTrackingRect:tag];
        CHECK(v.trackingAreas.count == 0);

        int context;
        Owner *owner = [Owner new];
        [w.contentView addSubview:v];
        tag = [v addTrackingRect:v.bounds owner:owner userData:&context assumeInside:NO];
        [w _bn_trackMouse:[NSEvent mouseEventWithType:NSEventTypeMouseMoved location:NSMakePoint(5, 5) modifierFlags:0 timestamp:0
                                         windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:0 pressure:0]];
        CHECK(entered_with == &context && entered_number == tag);

        NSBezierPath *p = [NSBezierPath bezierPathWithRect:NSMakeRect(0, 0, 10, 10)];
        NSAffineTransform *t = [NSAffineTransform transform];
        [t translateXBy:5 yBy:7];
        [p transformUsingAffineTransform:t];
        CHECK(NSEqualRects(p.bounds, NSMakeRect(5, 7, 10, 10)));

        NSColor *c = [NSColor colorWithSRGBRed:0 green:0.5 blue:1 alpha:1];
        CHECK(NEAR(c.hueComponent, 7 / 12.0) && c.saturationComponent == 1 && c.brightnessComponent == 1);

        CGFloat white[3] = {0.95047, 1, 1.08883}, black[3] = {0}, range[4] = {-127, 127, -127, 127};
        CGColorSpaceRef lab = CGColorSpaceCreateLab(white, black, range);
        CHECK(lab && CGColorSpaceGetModel(lab) == kCGColorSpaceModelLab);
        NSColorSpace *space = [[NSColorSpace alloc] initWithCGColorSpace:lab];
        CGFloat red[4] = {53.24, 80.09, 67.20, 1}, back[4];
        c = [NSColor colorWithColorSpace:space components:red count:4];
        CHECK(NEAR(c.redComponent, 1) && NEAR(c.greenComponent, 0) && NEAR(c.blueComponent, 0));
        [[[NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:0.5] colorUsingColorSpace:space] getComponents:back];
        CHECK(fabs(back[0] - 53.24) < 0.1 && fabs(back[1] - 80.09) < 0.1 && fabs(back[2] - 67.2) < 0.1 && back[3] == 0.5);
        white[1] = 0.5;
        CHECK(!CGColorSpaceCreateLab(white, black, range));

        NSAttributedString *s = [[NSAttributedString alloc] initWithString:@"Hq" attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:20]}];
        const void *line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)s);
        const void *run = CFArrayGetValueAtIndex(CTLineGetGlyphRuns(line), 0);
        NSRect all = CTRunGetImageBounds(run, NULL, CFRangeMake(0, 0)), first = CTRunGetImageBounds(run, NULL, CFRangeMake(0, 1));
        CHECK(NSEqualRects(all, CTLineGetImageBounds(line, NULL)));
        CHECK(first.size.width > 0 && first.size.width < all.size.width && first.origin.y >= 0 && all.origin.y < 0);

        CHECK(equal_rects(NSMakeRect(1, 2, 3, 4), NSMakeRect(1, 2, 3, 4)) && !equal_points(NSMakePoint(1, 2), NSMakePoint(2, 1)));
        CHECK([@"apple" localizedCompare:@"Banana"] == NSOrderedAscending && [@"a" localizedCaseInsensitiveCompare:@"A"] == NSOrderedSame);
        CHECK([@"MacVim Help" localizedCaseInsensitiveContainsString:@"vim h"]);
        CHECK([[NSHomeDirectory() stringByAppendingString:@"/x"].stringByAbbreviatingWithTildeInPath isEqual:@"~/x"]);
        CHECK(version_of(@"2") == 0x020080ff && version_of(@"2.0") == version_of(@"2") && version_of(@"12.3.4b5") == 0x12346005);
        CHECK(version_of(@"184") == 0 && version_of(@"x") == 0);
        CHECK(CFBundleGetVersionNumber(CFBundleGetMainBundle()) == 0); // a bare program has none
    }
    puts("ok");
    return 0;
}
