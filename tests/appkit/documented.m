// The hooks and questions of the core classes that programs expect to be
// there: a view's comings and goings, drawing outside drawRect:, combo box
// cells, and windows whose subclass is not ready while they are made.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface NSView (Documented)
- (void)lockFocus;
- (void)unlockFocus;
+ (NSView *)focusView;
- (void)displayIfNeeded;
- (NSRect)centerScanRect:(NSRect)r;
- (void)translateOriginToPoint:(NSPoint)p;
- (NSView *)opaqueAncestor;
@end
@interface NSWindow (Backing)
- (CGContextRef)_bn_backingContext;
@end
@interface NSMenu (Documented)
- (NSInteger)indexOfItemWithTag:(NSInteger)tag;
- (NSInteger)indexOfItemWithRepresentedObject:(id)object;
@end
@interface NSComboBox : NSTextField
@end
@interface NSAccessibilityRemoteUIElement : NSObject
+ (void)setRemoteUIApp:(BOOL)remote;
+ (BOOL)isRemoteUIApp;
@end
extern CFArrayRef LSCopyApplicationURLsForBundleIdentifier(CFStringRef identifier, CFErrorRef *error);

static NSMutableString *story;
@interface Teller : NSView
@end
@implementation Teller
- (void)viewWillMoveToSuperview:(NSView *)v { [story appendString:v ? @"will-join " : @"will-leave "]; }
- (void)viewDidMoveToSuperview { [story appendString:self.superview ? @"joined " : @"left "]; }
- (void)viewWillDraw {
    [super viewWillDraw];
    [story appendString:@"will-draw "];
}
- (void)drawRect:(NSRect)r { [story appendString:@"draw "]; }
@end
@interface Parent : NSView
@end
@implementation Parent
- (void)didAddSubview:(NSView *)v { [story appendString:@"added "]; }
- (void)willRemoveSubview:(NSView *)v { [story appendString:@"removing "]; }
@end

/* Electron's window reads what it only has once init is over. */
@interface Late : NSWindow {
    int *_ready;
}
@end
@implementation Late
- (instancetype)init {
    if ((self = [super initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                   backing:NSBackingStoreBuffered defer:NO])) {
        static int ready = 1;
        _ready = &ready;
    }
    return self;
}
- (NSRect)contentRectForFrameRect:(NSRect)r { return *_ready ? [super contentRectForFrameRect:r] : r; }
- (NSRect)frameRectForContentRect:(NSRect)r { return *_ready ? [super frameRectForContentRect:r] : r; }
@end

static void hooks(void) {
    story = [NSMutableString string];
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    Parent *parent = [[Parent alloc] initWithFrame:NSMakeRect(20, 10, 100, 50)];
    Teller *t = [[Teller alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
    [w.contentView addSubview:parent];
    [parent addSubview:t];
    CHECK([story isEqualToString:@"will-join joined added "]);
    [w makeKeyAndOrderFront:nil];
    [story setString:@""];
    t.needsDisplay = YES;
    [t displayIfNeeded];
    CHECK([story isEqualToString:@"will-draw draw "]);

    /* drawing outside drawRect:, in the view's own coordinates */
    [parent lockFocus];
    CHECK([NSView focusView] == parent);
    [[NSColor redColor] setFill];
    NSRectFill(NSMakeRect(60, 0, 10, 10));
    NSRectFill(NSMakeRect(95, 0, 50, 10)); /* and no further than the view */
    [parent unlockFocus];
    CHECK(![NSView focusView]);
    CGContextRef c = w._bn_backingContext;
    const unsigned char *data = CGBitmapContextGetData(c);
    size_t row = CGBitmapContextGetBytesPerRow(c), h = CGBitmapContextGetHeight(c);
#define RED(x, y) (data[(h - 1 - (y)) * row + (x) * 4 + 2] > 200 && data[(h - 1 - (y)) * row + (x) * 4] < 100)
    CHECK(RED(85, 15) && !RED(75, 15) && !RED(85, 25) && RED(117, 15) && !RED(125, 15));

    [story setString:@""];
    [t removeFromSuperview];
    CHECK([story isEqualToString:@"removing will-leave left "]);
    CHECK(NSEqualRects([parent centerScanRect:NSMakeRect(1.4, 2.6, 3.3, 3)], NSMakeRect(1, 3, 4, 3)));
    [parent translateOriginToPoint:NSMakePoint(5, 0)];
    CHECK([parent convertPoint:NSZeroPoint toView:nil].x == 25);
    [w close];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        hooks();
        Late *late = [Late new];
        CHECK(late.contentView.frame.size.width == 200 && late.contentView.frame.size.height == 100);
        [late setFrame:NSMakeRect(0, 0, 300, 128) display:NO];
        CHECK(late.contentView.frame.size.width == 300 && late.contentView.frame.size.height == 100);

        /* Qt draws with the cell alone and presses its button by this name. */
        NSComboBox *combo = [[NSComboBox alloc] initWithFrame:NSMakeRect(0, 0, 100, 26)];
        NSCell *cell = combo.cell;
        CHECK([[cell valueForKey:@"_buttonCell"] isKindOfClass:[NSButtonCell class]]);
        CHECK([cell drawingRectForBounds:NSMakeRect(0, 0, 100, 26)].size.width < 85);

        NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
        [menu addItemWithTitle:@"a" action:NULL keyEquivalent:@""];
        NSMenuItem *b = [menu addItemWithTitle:@"b" action:NULL keyEquivalent:@""];
        b.tag = 7;
        b.representedObject = @"thing";
        CHECK([menu indexOfItemWithTag:7] == 1 && [menu indexOfItemWithTag:8] == -1);
        CHECK([menu indexOfItemWithRepresentedObject:@"thing"] == 1);
        NSMenu *inner = [[NSMenu alloc] initWithTitle:@"inner"];
        [inner addItemWithTitle:@"c" action:NULL keyEquivalent:@""];
        b.submenu = inner;
        NSMenu *copy = [menu copy];
        [inner removeAllItems];
        [menu removeItemAtIndex:0];
        CHECK(copy.numberOfItems == 2 && [copy itemAtIndex:1] != b && [copy itemAtIndex:1].menu == copy);
        CHECK([copy itemAtIndex:1].submenu.numberOfItems == 1 && [copy itemAtIndex:1].submenu.supermenu == copy);
        CHECK(b.menu == menu && inner.supermenu == menu);

        CHECK(![NSAccessibilityRemoteUIElement isRemoteUIApp]);
        [NSAccessibilityRemoteUIElement setRemoteUIApp:YES];
        CHECK([NSAccessibilityRemoteUIElement isRemoteUIApp]);

        /* Qt's wizards ask for the Keyboard Setup Assistant's picture. */
        CFErrorRef error = NULL;
        CHECK(!LSCopyApplicationURLsForBundleIdentifier((__bridge CFStringRef)@"com.apple.KeyboardSetupAssistant", &error));
        CHECK(error && CFErrorGetCode(error) == -10814);
        CFRelease(error);
        puts("documented ok");
    }
    return 0;
}
