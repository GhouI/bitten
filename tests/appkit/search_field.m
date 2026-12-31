/* A search field draws a magnifier, and a cross that empties it while it has
 * text. */
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSView (Drawn)
- (NSBitmapImageRep *)bitmapImageRepForCachingDisplayInRect:(NSRect)r;
- (void)cacheDisplayInRect:(NSRect)r toBitmapImageRep:(NSBitmapImageRep *)rep;
@end

@interface NSSearchField (Test)
@property BOOL centersPlaceholder;
@end

@interface NSSearchFieldCell (Test)
- (instancetype)initWithCoder:(NSCoder *)coder;
@end

#define CHECK(x) do { if (!(x)) { printf("FAIL %d: %s\n", __LINE__, #x); failed = 1; } } while (0)
static int failed;

@interface Target : NSObject
@property int sent;
@end
@implementation Target
- (void)search:(id)sender { self.sent++; }
@end

static NSBitmapImageRep *drawn(NSView *v) {
    NSBitmapImageRep *r = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:r];
    return r;
}
/* Whether anything darker than its background is in the part of a field from x0 to x1. */
static BOOL inked(NSBitmapImageRep *r, NSInteger x0, NSInteger x1) {
    for (NSInteger y = 4; y < 18; y++)
        for (NSInteger x = x0; x < x1; x++)
            if ([[r colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace].redComponent < 0.7) return YES;
    return NO;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        Target *target = [Target new];
        NSSearchField *field = [[NSSearchField alloc] initWithFrame:NSMakeRect(20, 200, 200, 22)];
        field.target = target;
        field.action = @selector(search:);
        [w.contentView addSubview:field];
        CHECK(field.intrinsicContentSize.width == NSViewNoIntrinsicMetric);
        NSBitmapImageRep *r = drawn(field);
        CHECK(inked(r, 4, 20));
        CHECK(!inked(r, 180, 196));
        field.stringValue = @"word";
        r = drawn(field);
        CHECK(inked(r, 4, 20) && inked(r, 22, 50) && inked(r, 180, 196));
        NSEvent *click = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(208, 211) modifierFlags:0
                                           timestamp:0 windowNumber:w.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
        [field mouseDown:click];
        CHECK(!field.stringValue.length && target.sent == 1);
        field.placeholderAttributedString = [[NSAttributedString alloc] initWithString:@"Filter"
            attributes:@{NSFontAttributeName : field.font, NSForegroundColorAttributeName : NSColor.blackColor}];
        CHECK(field.centersPlaceholder);
        for (int center = 0; center < 2; center++) {
            field.centersPlaceholder = center;
            r = drawn(field);
            CHECK(inked(r, 4, 20) && inked(r, 22, 50));
            CHECK(!inked(r, 65, 95));
        }
        for (int explicit = 0; explicit < 2; explicit++) {
            NSKeyedArchiver *out = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
            [out encodeInt:0x14700041 forKey:@"NSCellFlags"];
            if (explicit) [out encodeBool:NO forKey:@"NSDrawsBackground"];
            [out finishEncoding];
            NSKeyedUnarchiver *in = [[NSKeyedUnarchiver alloc] initForReadingFromData:out.encodedData error:NULL];
            NSSearchFieldCell *cell = [[NSSearchFieldCell alloc] initWithCoder:in];
            CHECK(cell.isBezeled && cell.drawsBackground == !explicit);
        }
        if (!failed) printf("search field ok\n");
    }
    return failed;
}
