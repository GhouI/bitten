/* Touch Bar model (NSTouchBar, item hierarchy, responder provision, delegate
 * hooks, template items, coding) and Touch Bar template icon constants. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface TouchBarTestResponder : NSResponder <NSTouchBarDelegate>
@property NSUInteger makeTouchBarCalls;
@property NSUInteger creationCount;
@end
@implementation TouchBarTestResponder
- (NSTouchBar *)makeTouchBar {
    self.makeTouchBarCalls++;
    NSTouchBar *bar = [NSTouchBar new];
    bar.defaultItemIdentifiers = @[ @"open", @"tmpl", NSTouchBarItemIdentifierFlexibleSpace ];
    bar.customizationIdentifier = @"org.bitten.touchbar.test";
    NSCustomTouchBarItem *tmpl = [[NSCustomTouchBarItem alloc] initWithIdentifier:@"tmpl"];
    tmpl.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 20, 20)];
    tmpl.customizationLabel = @"Template";
    bar.templateItems = [NSSet setWithObject:tmpl];
    bar.delegate = self;
    return bar;
}
- (NSTouchBarItem *)touchBar:(NSTouchBar *)bar makeItemForIdentifier:(NSTouchBarItemIdentifier)ident {
    (void)bar;
    self.creationCount++;
    if (![ident isEqualToString:@"open"]) return nil;
    NSCustomTouchBarItem *item = [[NSCustomTouchBarItem alloc] initWithIdentifier:ident];
    item.view = [[NSView alloc] initWithFrame:NSZeroRect];
    item.customizationLabel = @"Open";
    return item;
}
@end

@interface MinimalTouchBarDelegate : NSObject <NSTouchBarDelegate>
@end
@implementation MinimalTouchBarDelegate
@end

static void test_touch_bar_model(void) {
    CHECK([NSResponder new].touchBar == nil);

    TouchBarTestResponder *r = [TouchBarTestResponder new];
    NSTouchBar *bar = r.touchBar;
    CHECK(bar != nil && bar == r.touchBar && r.makeTouchBarCalls == 1);
    CHECK(bar.itemIdentifiers.count == 3);
    CHECK([bar.customizationIdentifier isEqualToString:@"org.bitten.touchbar.test"]);

    /* Template item resolves without invoking delegate. */
    NSCustomTouchBarItem *tmpl = (NSCustomTouchBarItem *)[bar itemForIdentifier:@"tmpl"];
    CHECK(tmpl != nil && tmpl.view != nil && [tmpl.customizationLabel isEqualToString:@"Template"]);
    CHECK(r.creationCount == 0);

    /* Delegate item resolves once and caches. */
    NSCustomTouchBarItem *item = (NSCustomTouchBarItem *)[bar itemForIdentifier:@"open"];
    CHECK(item != nil && item.view != nil && [item.identifier isEqualToString:@"open"]);
    CHECK([bar itemForIdentifier:@"open"] == item && r.creationCount == 1);

    /* Built-in space/proxy identifiers resolve without invoking delegate. */
    for (NSTouchBarItemIdentifier sid in @[
             NSTouchBarItemIdentifierFixedSpaceSmall,
             NSTouchBarItemIdentifierFixedSpaceLarge,
             NSTouchBarItemIdentifierFlexibleSpace,
             NSTouchBarItemIdentifierOtherItemsProxy,
         ]) {
        NSTouchBarItem *sp = [bar itemForIdentifier:sid];
        CHECK(sp != nil && [sp.identifier isEqualToString:sid]);
    }
    CHECK(r.creationCount == 1);
    CHECK([bar itemForIdentifier:@"unsupported"] == nil);

    /* Setting touchBar = nil invalidates and triggers makeTouchBar again. */
    r.touchBar = nil;
    NSTouchBar *bar2 = r.touchBar;
    CHECK(bar2 != nil && bar2 != bar && r.makeTouchBarCalls == 2);

    /* Delegate without optional touchBar:makeItemForIdentifier: does not crash. */
    MinimalTouchBarDelegate *minDel = [MinimalTouchBarDelegate new];
    NSTouchBar *plainBar = [NSTouchBar new];
    plainBar.delegate = minDel;
    CHECK([plainBar itemForIdentifier:@"missing"] == nil);

    /* NSCustomTouchBarItem falls back to viewController.view. */
    NSViewController *vc = [NSViewController new];
    vc.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 30, 20)];
    NSCustomTouchBarItem *vcItem = [[NSCustomTouchBarItem alloc] initWithIdentifier:@"vc"];
    vcItem.viewController = vc;
    CHECK(vcItem.view == vc.view);

    /* NSGroupTouchBarItem class hierarchy and factory. */
    NSCustomTouchBarItem *g1 = [[NSCustomTouchBarItem alloc] initWithIdentifier:@"g1"];
    NSCustomTouchBarItem *g2 = [[NSCustomTouchBarItem alloc] initWithIdentifier:@"g2"];
    NSGroupTouchBarItem *group = [NSGroupTouchBarItem groupItemWithIdentifier:@"grp" items:@[ g1, g2 ]];
    CHECK([group isKindOfClass:[NSTouchBarItem class]]);
    CHECK(group.groupTouchBar.defaultItemIdentifiers.count == 2);
    CHECK([group.groupTouchBar itemForIdentifier:@"g1"] == g1);
    CHECK([group.groupTouchBar itemForIdentifier:@"g2"] == g2);
    NSGroupTouchBarItem *alertGroup = [NSGroupTouchBarItem alertStyleGroupItemWithIdentifier:@"alert"];
    CHECK(alertGroup.prefersEqualWidths);

    /* NSPopoverTouchBarItem class hierarchy, defaults, and collapsed representation. */
    NSPopoverTouchBarItem *pop = [[NSPopoverTouchBarItem alloc] initWithIdentifier:@"pop"];
    CHECK([pop isKindOfClass:[NSTouchBarItem class]]);
    CHECK(pop.showsCloseButton && pop.popoverTouchBar != nil);
    pop.collapsedRepresentationLabel = @"Options";
    CHECK(pop.collapsedRepresentation != nil);
    CHECK([pop makeStandardActivatePopoverGestureRecognizer] != nil);

    /* NSCoding round-trip on NSTouchBar and items. */
    NSError *err = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:group requiringSecureCoding:NO error:&err];
    CHECK(data != nil && err == nil);
    NSGroupTouchBarItem *decoded = [NSKeyedUnarchiver unarchiveTopLevelObjectWithData:data error:&err];
    CHECK([decoded isKindOfClass:[NSGroupTouchBarItem class]] && [decoded.identifier isEqualToString:@"grp"]);
    CHECK(decoded.groupTouchBar.defaultItemIdentifiers.count == 2);
}

static void test_touch_bar_template_icons(void) {
    NSArray<NSImageName> *names = @[
        NSImageNameTouchBarAddTemplate,
        NSImageNameTouchBarDeleteTemplate,
        NSImageNameTouchBarEnterFullScreenTemplate,
        NSImageNameTouchBarExitFullScreenTemplate,
        NSImageNameTouchBarGoBackTemplate,
        NSImageNameTouchBarGoForwardTemplate,
        NSImageNameTouchBarIconViewTemplate,
        NSImageNameTouchBarListViewTemplate,
        NSImageNameTouchBarPauseTemplate,
        NSImageNameTouchBarPlayTemplate,
        NSImageNameTouchBarQuickLookTemplate,
        NSImageNameTouchBarRecordStartTemplate,
        NSImageNameTouchBarRecordStopTemplate,
        NSImageNameTouchBarRefreshTemplate,
        NSImageNameTouchBarSearchTemplate,
        NSImageNameTouchBarShareTemplate,
        NSImageNameTouchBarSidebarTemplate,
    ];
    for (NSImageName name in names) {
        NSImage *image = [NSImage imageNamed:name];
        CHECK(image != nil && image.isTemplate && image.size.width > 0 && image.size.height > 0);
        CHECK(image == [NSImage imageNamed:name]);
    }

    /* Verify an icon renders non-transparent pixels. */
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, 16, 16, 8, 64, rgb,
                                             kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO]];
    [[NSImage imageNamed:NSImageNameTouchBarPlayTemplate] drawInRect:NSMakeRect(0, 0, 16, 16)];
    const uint8_t *px = CGBitmapContextGetData(ctx);
    int nonZero = 0;
    for (int i = 0; i < 16 * 16; i++) nonZero += (px[i * 4 + 3] > 0);
    CHECK(nonZero > 10);
    CGContextRelease(ctx);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_touch_bar_model();
        test_touch_bar_template_icons();
        printf("touchbar ok\n");
    }
    return 0;
}
