// Open Recent and the Window menu's list, tracking rectangles, path
// transforms, colour components and Lab colours, run image bounds, and the
// string and rectangle calls programs link as functions.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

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
        CHECK(CFBundleGetVersionNumber(CFBundleGetMainBundle()) == 0); // a bare program has none
    }
    puts("ok");
    return 0;
}
