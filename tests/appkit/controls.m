// AppKit controls and the window furniture around them: buttons,
// segmented controls, text fields, scroll views, toolbars built from their
// delegate, alerts, popovers, the status bar, colours and attributed text.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSSliderCell (TestDecl)
@property (readonly) CGFloat knobThickness;
@property NSInteger numberOfTickMarks, tickMarkPosition, sliderType;
@property BOOL vertical;
- (NSRect)barRectFlipped:(BOOL)flipped;
- (NSRect)knobRectFlipped:(BOOL)flipped;
- (void)drawBarInside:(NSRect)rect flipped:(BOOL)flipped;
- (void)drawKnob:(NSRect)knobRect;
@end

@interface NSSlider (TestDecl)
@property BOOL vertical;
@property NSInteger tickMarkPosition, numberOfTickMarks;
- (NSRect)rectOfTickMarkAtIndex:(NSInteger)i;
@end

static void linear_slider(NSWindow *window) {
    NSSlider *s = [[NSSlider alloc] initWithFrame:NSZeroRect];
    [window.contentView addSubview:s];
    NSSliderCell *cell = s.cell;
    const struct { NSControlSize size; CGFloat height; } sizes[] = {
        {NSControlSizeMini, 13}, {NSControlSizeSmall, 15}, {NSControlSizeRegular, 19}, {NSControlSizeLarge, 25}
    };
    for (int i = 0; i < 4; i++) {
        s.controlSize = sizes[i].size;
        for (int vertical = 0; vertical <= 1; vertical++) {
            s.vertical = vertical;
            s.numberOfTickMarks = 0;
            NSSize fit = [s frameForAlignmentRect:(NSRect){NSZeroPoint, s.intrinsicContentSize}].size;
            CHECK((vertical ? fit.width : fit.height) == sizes[i].height);
            NSSize fitting = s.fittingSize;
            CHECK((vertical ? fitting.width : fitting.height) == sizes[i].height);
            [s sizeToFit];
            CHECK((vertical ? s.frame.size.width : s.frame.size.height) == sizes[i].height);
            CHECK(cell.knobThickness == sizes[i].height - 1);
            s.frame = vertical ? NSMakeRect(30, 2, fit.width, 54) : NSMakeRect(10, 11, 54, fit.height);
            CHECK(NSIsEmptyRect([s rectOfTickMarkAtIndex:0]));
            for (int step = 0; step <= 4; step++) {
                s.doubleValue = step * 25;
                NSRect knob = [cell knobRectFlipped:s.isFlipped];
                CHECK(NSContainsRect(s.bounds, knob) && NSWidth(knob) == cell.knobThickness);
                if (!step) CHECK(vertical ? NSMaxY(knob) == NSMaxY(s.bounds) : NSMinX(knob) == NSMinX(s.bounds));
                if (step == 4) CHECK(vertical ? NSMinY(knob) == NSMinY(s.bounds) : NSMaxX(knob) == NSMaxX(s.bounds));
                NSPoint where = [s convertPoint:NSMakePoint(NSMidX(knob), NSMidY(knob)) toView:nil];
                s.doubleValue = 1;
                [s mouseUp:[NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:where modifierFlags:0
                      timestamp:0 windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
                CHECK(fabs(s.doubleValue - step * 25) < 0.001);
            }
            s.numberOfTickMarks = 3;
            s.doubleValue = 50;
            s.tickMarkPosition = 0;
            NSRect tick = [s rectOfTickMarkAtIndex:1], knob = [cell knobRectFlipped:YES];
            CHECK(vertical ? NSMidY(tick) == NSMidY(knob) : NSMidX(tick) == NSMidX(knob));
            s.tickMarkPosition = 1;
            NSRect other = [s rectOfTickMarkAtIndex:1];
            CHECK(vertical ? NSMidX(other) < NSMidX(tick) : NSMidY(other) < NSMidY(tick));
        }
    }
    [s layoutSubtreeIfNeeded];
    s.numberOfTickMarks = 0;
    CHECK(s.needsLayout);
    [s layoutSubtreeIfNeeded];
    cell.numberOfTickMarks = 5;
    CHECK(s.needsLayout);
    [s layoutSubtreeIfNeeded];
    cell.vertical = NO;
    CHECK(s.needsLayout && s.intrinsicContentSize.width == NSViewNoIntrinsicMetric);
    [s layoutSubtreeIfNeeded];
    cell.sliderType = 1;
    CHECK(s.needsLayout && s.alignmentRectInsets.top == 0);
    [s removeFromSuperview];
}

@interface CustomSliderCell : NSSliderCell {
  @public
    int barDraws, knobDraws;
}
@end
@implementation CustomSliderCell
- (NSRect)barRectFlipped:(BOOL)flipped {
    NSRect bar = [super barRectFlipped:flipped];
    NSRect knob = [super knobRectFlipped:flipped]; /* must not recurse infinitely */
    return NSMakeRect(bar.origin.x, knob.origin.y, bar.size.width, knob.size.height);
}
- (void)drawBarInside:(NSRect)rect flipped:(BOOL)flipped {
    (void)rect; (void)flipped;
    barDraws++;
}
- (void)drawKnob:(NSRect)knobRect {
    (void)knobRect;
    knobDraws++;
}
@end

@interface Target : NSObject <NSToolbarDelegate>
@property int clicks;
@end
@implementation Target
- (void)click:(id)sender { self.clicks++; }
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)t {
    return @[ @"one", NSToolbarFlexibleSpaceItemIdentifier, @"two" ];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)t itemForItemIdentifier:(NSString *)ident willBeInsertedIntoToolbar:(BOOL)f {
    NSToolbarItem *i = [[NSToolbarItem alloc] initWithItemIdentifier:ident];
    i.label = [ident uppercaseString];
    i.target = self;
    i.action = @selector(click:);
    return i;
}
@end

@interface DummyDS : NSObject
@end
@implementation DummyDS
- (NSInteger)numberOfRowsInTableView:(id)tv { (void)tv; return 5; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Target *t = [Target new];

        NSButton *b = [NSButton buttonWithTitle:@"Go" target:t action:@selector(click:)];
        CHECK([b.title isEqualToString:@"Go"] && b.frame.size.width > 20);
        [b performClick:nil];
        CHECK(t.clicks == 1);
        NSButton *check = [NSButton checkboxWithTitle:@"On" target:t action:@selector(click:)];
        [check performClick:nil];
        CHECK(check.state == NSControlStateValueOn && t.clicks == 2);
        [check performClick:nil];
        CHECK(check.state == NSControlStateValueOff);

        NSSegmentedControl *seg = [NSSegmentedControl segmentedControlWithLabels:@[ @"A", @"B", @"C" ]
                                                                    trackingMode:NSSegmentSwitchTrackingSelectOne
                                                                          target:t action:@selector(click:)];
        CHECK(seg.segmentCount == 3 && seg.selectedSegment == -1);
        seg.selectedSegment = 2;
        CHECK([seg isSelectedForSegment:2] && ![seg isSelectedForSegment:0]);

        NSTextField *label = [NSTextField labelWithString:@"Hello"];
        CHECK(!label.isEditable && label.intrinsicContentSize.width > 10);
        NSTextField *wrap = [NSTextField wrappingLabelWithString:@"one two three four five six seven"];
        wrap.preferredMaxLayoutWidth = 60;
        CHECK(wrap.intrinsicContentSize.height > label.intrinsicContentSize.height);

        NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        NSView *doc = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 400)];
        sv.documentView = doc;
        [sv.contentView scrollToPoint:NSMakePoint(0, 1000)];
        CHECK(sv.contentView.bounds.origin.y == 300);
        CHECK(NSEqualRects(sv.documentVisibleRect, NSMakeRect(0, 300, 100, 100)));

        NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"main"];
        tb.delegate = t;
        CHECK(tb.items.count == 3 && [tb.items[0].label isEqualToString:@"ONE"]);
        [tb removeItemAtIndex:1];
        CHECK(tb.items.count == 2 && [tb.items[1].itemIdentifier isEqualToString:@"two"]);

        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Delete?";
        alert.informativeText = @"This cannot be undone.";
        [alert addButtonWithTitle:@"Delete"];
        [alert addButtonWithTitle:@"Cancel"];
        [alert layout];
        CHECK(alert.buttons.count == 2 && alert.buttons[0].tag == NSAlertFirstButtonReturn);
        CHECK(alert.window.contentView.subviews.count >= 4);

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                                  styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        NSViewController *vc = [NSViewController new];
        vc.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 120, 80)];
        NSPopover *pop = [NSPopover new];
        pop.contentViewController = vc;
        [pop showRelativeToRect:NSZeroRect ofView:w.contentView preferredEdge:NSRectEdgeMaxY];
        CHECK(pop.isShown && w.childWindows.count == 1);
        /* Resized while shown, it stays centred on its anchor's edge. */
        NSWindow *pw = w.childWindows.firstObject;
        CGFloat mid = NSMidX(pw.frame);
        pop.contentSize = NSMakeSize(200, 80);
        CHECK(fabs(NSMidX(pw.frame) - mid) < 1 && pw.frame.size.width == 200);
        [pw setContentSize:NSMakeSize(260, 80)];
        CHECK(fabs(NSMidX(pw.frame) - mid) < 1);
        [pop close];
        CHECK(!pop.isShown && w.childWindows.count == 0);
        /* A transient one goes when something else is clicked. */
        NSEvent *(^click)(NSWindow *) = ^(NSWindow *in) {
            return [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(5, 5) modifierFlags:0 timestamp:0
                                  windowNumber:in.windowNumber context:nil eventNumber:1 clickCount:1 pressure:1];
        };
        [pop showRelativeToRect:NSZeroRect ofView:w.contentView preferredEdge:NSRectEdgeMaxY];
        [NSApp sendEvent:click(w)];
        CHECK(pop.isShown);
        pop.behavior = NSPopoverBehaviorTransient;
        [NSApp sendEvent:click(w.childWindows.firstObject)];
        CHECK(pop.isShown);
        [NSApp sendEvent:click(w)];
        CHECK(!pop.isShown);

        /* The edge is the view's own (a flipped view's greatest y is its
         * bottom), the opposite one where there is no room for it. */
        NSButton *flipped = [NSButton buttonWithTitle:@"Here" target:nil action:NULL];
        [w.contentView addSubview:flipped];
        [w setFrameOrigin:NSMakePoint(100, 300)];
        NSRect (^at)(NSRectEdge) = ^(NSRectEdge edge) {
            [pop showRelativeToRect:NSZeroRect ofView:flipped preferredEdge:edge];
            NSRect f = w.childWindows.firstObject.frame;
            [pop close];
            return f;
        };
        NSRect button = [w convertRectToScreen:[flipped convertRect:flipped.bounds toView:nil]];
        CHECK(fabs(NSMaxY(at(NSRectEdgeMaxY)) - NSMinY(button)) < 1);
        CHECK(fabs(NSMinY(at(NSRectEdgeMinY)) - NSMaxY(button)) < 1);
        [w setFrameOrigin:NSMakePoint(100, 0)];
        button = [w convertRectToScreen:[flipped convertRect:flipped.bounds toView:nil]];
        CHECK(fabs(NSMinY(at(NSRectEdgeMaxY)) - NSMaxY(button)) < 1);
        /* As large as its content's constraints ask, now and when they change. */
        NSViewController *asks = [NSViewController new];
        asks.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 50, 60)];
        NSView *inner = [NSView new];
        inner.translatesAutoresizingMaskIntoConstraints = NO;
        [asks.view addSubview:inner];
        NSLayoutConstraint *width = [inner.widthAnchor constraintEqualToConstant:140];
        width.active = [inner.leadingAnchor constraintEqualToAnchor:asks.view.leadingAnchor].active =
            [inner.trailingAnchor constraintEqualToAnchor:asks.view.trailingAnchor].active = YES;
        NSPopover *sized = [NSPopover new];
        sized.contentViewController = asks;
        [w makeKeyAndOrderFront:nil];
        [sized showRelativeToRect:NSZeroRect ofView:flipped preferredEdge:NSRectEdgeMaxY];
        CHECK(NSEqualSizes(asks.view.frame.size, NSMakeSize(140, 60)));
        width.constant = 90;
        [w.childWindows.firstObject display];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        CHECK(NSEqualSizes(asks.view.frame.size, NSMakeSize(90, 60)));
        /* The insertion point put back in the window behind takes the keys there. */
        CHECK(!w.isKeyWindow);
        NSTextField *typed = [[NSTextField alloc] initWithFrame:NSMakeRect(10, 10, 80, 22)];
        [w.contentView addSubview:typed];
        [w makeFirstResponder:typed];
        CHECK(w.isKeyWindow && sized.isShown);
        [sized close];

        NSStatusItem *si = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
        CHECK(si.button != nil && [NSStatusBar systemStatusBar].thickness > 0);

        for (NSColor *c in @[ [NSColor systemRedColor], [NSColor labelColor], [NSColor colorWithSRGBRed:0.25 green:0.5 blue:0.125 alpha:0.75] ]) {
            NSData *data = [NSKeyedArchiver archivedDataWithRootObject:c requiringSecureCoding:YES error:NULL];
            NSColor *back = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSColor class] fromData:data error:NULL];
            CHECK(back.type == c.type && fabs(back.redComponent - c.redComponent) < 1e-6 && fabs(back.alphaComponent - c.alphaComponent) < 1e-6);
        }

        NSColor *p3 = [NSColor colorWithDisplayP3Red:1 green:0 blue:0 alpha:1];
        CHECK(p3.colorSpace == [NSColorSpace displayP3ColorSpace] && p3.redComponent > 1.0);
        NSColor *dyn = [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *a) {
            return [a.name containsString:@"Dark"] ? NSColor.whiteColor : NSColor.blackColor;
        }];
        __block CGFloat light = -1, dark = -1;
        [[NSAppearance appearanceNamed:NSAppearanceNameAqua] performAsCurrentDrawingAppearance:^{ light = dyn.redComponent; }];
        [[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua] performAsCurrentDrawingAppearance:^{ dark = dyn.redComponent; }];
        CHECK(light == 0 && dark == 1);

        NSSize s = [@"text" sizeWithAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:13]}];
        CHECK(s.width > 10 && s.height > 10);
        /* A colour well keeps its colour and style, and activates on a click. */
        NSColorWell *well = [NSColorWell colorWellWithStyle:NSColorWellStyleMinimal];
        CHECK(well.colorWellStyle == NSColorWellStyleMinimal && !well.isActive);
        well.color = [NSColor redColor];
        well.supportsAlpha = YES;
        CHECK(well.supportsAlpha && well.color.redComponent > 0.99 && well.color.greenComponent < 0.01);
        [well activate:YES];
        CHECK(well.isActive);
        [well deactivate];
        CHECK(!well.isActive);

        /* Matches macOS NSButtonCell: setImage: when imagePosition is NSNoImage
         * switches to NSImageOnly even if title was set; buttonWithTitle:image:
         * uses NSImageLeading. */
        NSImage *sym = [NSImage imageWithSystemSymbolName:@"gearshape" accessibilityDescription:nil];
        NSButton *iconBtn = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 18, 18)];
        iconBtn.title = @"Settings";
        iconBtn.image = sym;
        CHECK(iconBtn.imagePosition == NSImageOnly);
        NSButton *titledBtn = [NSButton buttonWithTitle:@"Settings" image:sym target:nil action:NULL];
        CHECK(titledBtn.imagePosition == NSImageLeading);

        /* NSSlider updates doubleValue and fires action on mouse events. */
        NSWindow *sw = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 220, 60)
                                                   styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        NSSlider *slider = [[NSSlider alloc] initWithFrame:NSMakeRect(10, 10, 200, 21)];
        ((void (*)(id, SEL, double))objc_msgSend)(slider, @selector(setMinValue:), 0.0);
        ((void (*)(id, SEL, double))objc_msgSend)(slider, @selector(setMaxValue:), 100.0);
        slider.doubleValue = 75;
        slider.target = t;
        slider.action = @selector(click:);
        [sw.contentView addSubview:slider];
        int prevClicks = t.clicks;
        NSEvent *upEv = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:NSMakePoint(60, 20)
                                      modifierFlags:0 timestamp:0 windowNumber:sw.windowNumber
                                            context:nil eventNumber:0 clickCount:1 pressure:1];
        [slider mouseUp:upEv];
        CHECK(slider.doubleValue > 10 && slider.doubleValue < 40 && t.clicks == prevClicks + 1);
        CHECK(slider.isFlipped);
        linear_slider(sw);

        /* Custom NSSliderCell receives drawBarInside:flipped: & drawKnob: without recursion. */
        NSSlider *customSlider = ((id (*)(id, SEL, double, double, double, id, SEL))objc_msgSend)(
            [NSSlider class], @selector(sliderWithValue:minValue:maxValue:target:action:), 50.0, 0.0, 100.0, nil, NULL);
        CustomSliderCell *sc = [CustomSliderCell new];
        customSlider.cell = sc;
        ((void (*)(id, SEL, double))objc_msgSend)(customSlider, @selector(setMinValue:), 0.0);
        ((void (*)(id, SEL, double))objc_msgSend)(customSlider, @selector(setMaxValue:), 100.0);
        customSlider.doubleValue = 75;
        CHECK(fabs(sc.doubleValue - 75) < 0.01);
        [customSlider drawRect:customSlider.bounds];
        CHECK(sc->barDraws == 1 && sc->knobDraws == 1);

        /* NSView layout direction, NSColor alternating rows, NSMenu extras. */
        NSUserInterfaceLayoutDirection dir = ((NSUserInterfaceLayoutDirection (*)(id, SEL))objc_msgSend)(sv, @selector(userInterfaceLayoutDirection));
        CHECK(dir == NSUserInterfaceLayoutDirectionLeftToRight);
        NSArray<NSColor *> *altColors = ((NSArray *(*)(id, SEL))objc_msgSend)([NSColor class], @selector(alternatingContentBackgroundColors));
        CHECK(altColors.count == 2);
        NSMenu *pm = [[NSMenu alloc] initWithTitle:@"P"];
        NSMenuItem *pi = [[NSMenuItem alloc] initWithTitle:@"Sub" action:NULL keyEquivalent:@""];
        NSMenu *sm = [[NSMenu alloc] initWithTitle:@"S"];
        [pm addItem:pi];
        ((void (*)(id, SEL, id, id))objc_msgSend)(pm, @selector(setSubmenu:forItem:), sm, pi);
        CHECK(pi.submenu == sm);

        /* NSDictionary KVC & NSUserDefaultsController. */
        NSDictionary *kd = @{ @"alpha" : @123 };
        CHECK([[kd valueForKey:@"alpha"] isEqual:@123]);
        CHECK([kd valueForKey:@"missing"] == nil);
        id udc = ((id (*)(id, SEL))objc_msgSend)([NSUserDefaultsController class], @selector(sharedUserDefaultsController));
        CHECK(udc != nil);

        /* NSButtonCell defaults & properties. */
        NSButtonCell *bc = [[NSButtonCell alloc] init];
        CHECK(bc.isBordered == YES);
        CHECK(bc.alignment == NSTextAlignmentCenter);
        ((void (*)(id, SEL, NSUInteger))objc_msgSend)(bc, @selector(setButtonType:), 1);
        ((void (*)(id, SEL, NSUInteger))objc_msgSend)(bc, @selector(setHighlightsBy:), 3);
        CHECK(((NSUInteger (*)(id, SEL))objc_msgSend)(bc, @selector(highlightsBy)) == 3);
        ((void (*)(id, SEL, BOOL))objc_msgSend)(bc, @selector(setTransparent:), YES);
        CHECK(((BOOL (*)(id, SEL))objc_msgSend)(bc, @selector(isTransparent)) == YES);

        /* NSTableView geometry & selection. */
        NSTableView *tv = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 300, 120)];
        DummyDS *ds = [DummyDS new];
        ((void (*)(id, SEL, id))objc_msgSend)(tv, @selector(setDataSource:), ds);
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(tv, @selector(setRowHeight:), 20.0);
        ((void (*)(id, SEL, NSSize))objc_msgSend)(tv, @selector(setIntercellSpacing:), NSMakeSize(2, 2));
        NSRange vis = ((NSRange (*)(id, SEL, NSRect))objc_msgSend)(tv, @selector(rowsInRect:), NSMakeRect(0, 22, 300, 44));
        CHECK(vis.location == 1 && vis.length == 2);
        CHECK(((NSInteger (*)(id, SEL, NSPoint))objc_msgSend)(tv, @selector(rowAtPoint:), NSMakePoint(10, 50)) == 2);
        id sel = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(NSClassFromString(@"NSIndexSet"), @selector(indexSetWithIndex:), 2);
        ((void (*)(id, SEL, id, BOOL))objc_msgSend)(tv, @selector(selectRowIndexes:byExtendingSelection:), sel, NO);
        CHECK(((BOOL (*)(id, SEL, NSInteger))objc_msgSend)(tv, @selector(isRowSelected:), 2));
        CHECK(((NSInteger (*)(id, SEL))objc_msgSend)(tv, @selector(numberOfSelectedRows)) == 1);

        NSScrollView *scr = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(scr, @selector(setScrollerKnobStyle:), 2);
        CHECK(((NSInteger (*)(id, SEL))objc_msgSend)(scr, @selector(scrollerKnobStyle)) == 2);

        puts("appkit controls ok");
    }
    return 0;
}
