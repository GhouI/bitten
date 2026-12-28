// NSTokenField: its objects, their strings, the tokens it draws and wraps,
// and typing that becomes tokens.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSView (Snapshot)
- (NSBitmapImageRep *)bitmapImageRepForCachingDisplayInRect:(NSRect)r;
- (void)cacheDisplayInRect:(NSRect)r toBitmapImageRep:(NSBitmapImageRep *)rep;
@end

@interface Delegate : NSObject <NSTokenFieldDelegate>
@property (copy) NSString *refused;
@end
@implementation Delegate
- (NSString *)tokenField:(NSTokenField *)f displayStringForRepresentedObject:(id)o {
    return [o isKindOfClass:[NSNumber class]] ? [NSString stringWithFormat:@"Number %@", o] : nil;
}
- (NSString *)tokenField:(NSTokenField *)f editingStringForRepresentedObject:(id)o { return [o description]; }
- (id)tokenField:(NSTokenField *)f representedObjectForEditingString:(NSString *)s { return s.intValue ? @(s.intValue) : s; }
- (NSTokenStyle)tokenField:(NSTokenField *)f styleForRepresentedObject:(id)o {
    return [o isKindOfClass:[NSNumber class]] ? NSTokenStyleRounded : NSTokenStyleNone;
}
- (NSArray *)tokenField:(NSTokenField *)f shouldAddObjects:(NSArray *)objects atIndex:(NSUInteger)i {
    return [objects containsObject:self.refused] ? @[] : objects;
}
@end

/* Whether a token's background is somewhere on a row of the field. */
static BOOL backed(NSBitmapImageRep *r, NSInteger y) {
    for (NSInteger x = 4; x < r.pixelsWide - 4; x++) {
        NSColor *c = [[r colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        if (c.blueComponent > 0.9 && c.redComponent < 0.85 && c.redComponent > 0.6) return YES;
    }
    return NO;
}
static NSBitmapImageRep *drawn(NSView *v) {
    NSBitmapImageRep *r = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:r];
    return r;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Delegate *d = [Delegate new];
        NSTokenField *f = [[NSTokenField alloc] initWithFrame:NSMakeRect(10, 10, 150, 100)];
        CHECK([f.objectValue isEqual:@[]] && f.stringValue.length == 0);
        CHECK([f.tokenizingCharacterSet characterIsMember:','] && f.tokenStyle == NSTokenStyleDefault);

        // A string is taken apart, objects are written by the delegate.
        f.stringValue = @"one, two ,,three";
        CHECK([f.objectValue isEqual:(@[ @"one", @"two", @"three" ])]);
        CHECK([f.stringValue isEqualToString:@"one,two,three"]);
        f.delegate = d;
        f.tokenizingCharacterSet = [NSCharacterSet characterSetWithCharactersInString:@"%"];
        f.stringValue = @"12%a, b%7";
        CHECK([f.objectValue isEqual:(@[ @12, @"a, b", @7 ])]);
        f.objectValue = @[ @1, @2, @3, @4 ];
        CHECK([f.stringValue isEqualToString:@"1,2,3,4"]);
        CHECK(f.attributedStringValue.length == 4);

        // Tokens go on to further lines; the field has no width of its own.
        CGFloat four = f.intrinsicContentSize.height;
        CHECK(f.intrinsicContentSize.width == NSViewNoIntrinsicMetric);
        f.objectValue = @[ @1 ];
        CGFloat one = f.intrinsicContentSize.height;
        CHECK(four > one + 10);
        NSBitmapImageRep *r = drawn(f);
        CHECK(backed(r, (NSInteger)one / 2) && !backed(r, (NSInteger)four - 6));
        f.objectValue = @[ @1, @2, @3, @4 ];
        CHECK(backed(drawn(f), (NSInteger)four - 8));
        f.objectValue = @[ @"plain" ];
        CHECK(!backed(drawn(f), (NSInteger)one / 2));

        // What is typed becomes a token at a tokenizing character, or when editing ends.
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        [w.contentView addSubview:f];
        [w makeKeyAndOrderFront:nil];
        f.objectValue = @[ @1, @2 ];
        [w makeFirstResponder:f];
        NSTextView *e = (NSTextView *)f.currentEditor;
        CHECK(e.string.length == 2);
        e.selectedRange = NSMakeRange(1, 0);
        [e insertText:@"55"];
        CHECK(e.string.length == 4 && [f.objectValue isEqual:(@[ @1, @55, @2 ])]);
        [e insertText:@"%"];
        CHECK(e.string.length == 3 && e.selectedRange.location == 2);
        d.refused = @"no";
        [e insertText:@"no%"];
        CHECK(e.string.length == 3);
        [e deleteBackward:nil];
        CHECK([f.objectValue isEqual:(@[ @1, @2 ])]);
        [e insertText:@"end"];
        [w makeFirstResponder:nil];
        CHECK(!f.currentEditor && [f.objectValue isEqual:(@[ @1, @"end", @2 ])]);
        puts("token field ok");
    }
    return 0;
}
