/* The scrollers of NSScrollView: where they are in both styles, when they
 * come and go, and that they, the wheel and the keyboard move one content.
 * With SCROLL_BARS_PICTURES set to a folder, it leaves pictures there. */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(x) do { if (!(x)) { printf("FAILED line %d: %s\n", __LINE__, #x); failures++; } } while (0)
#define NEAR(a, b) (fabs((a) - (b)) < 0.51)
#define RECT(v, x, y, w, h) do { NSRect r_ = (v).frame; if (!NSEqualRects(r_, NSMakeRect(x, y, w, h))) { \
    printf("FAILED line %d: %s is %s\n", __LINE__, #v, NSStringFromRect(r_).UTF8String); failures++; } } while (0)

@interface NSView (Bitmaps)
- (NSBitmapImageRep *)bitmapImageRepForCachingDisplayInRect:(NSRect)r;
- (void)cacheDisplayInRect:(NSRect)r toBitmapImageRep:(NSBitmapImageRep *)rep;
@end
@interface NSEvent (Wheel)
- (void)_bn_setScrollDeltaX:(CGFloat)dx y:(CGFloat)dy;
@end

/* Stripes, to see where the content is. */
@interface Stripes : NSView
@property BOOL upsideDown;
@end
@implementation Stripes
- (BOOL)isFlipped { return !self.upsideDown; }
- (BOOL)acceptsFirstResponder { return YES; }
- (void)drawRect:(NSRect)dirty {
    for (int i = 0; i * 20 < self.bounds.size.height; i++) {
        [(i % 2 ? NSColor.whiteColor : [NSColor colorWithSRGBRed:0.8 green:0.88 blue:1 alpha:1]) setFill];
        NSRectFill(NSMakeRect(0, i * 20, self.bounds.size.width, 20));
        [[NSString stringWithFormat:@"%d", i] drawAtPoint:NSMakePoint(6, i * 20 + 2) withAttributes:@{}];
    }
}
@end
@interface OwnBar : NSScroller
@property int drawn;
@end
@implementation OwnBar
- (void)drawRect:(NSRect)r { self.drawn++; }
@end
@interface ReadyBar : NSScroller
@end
@implementation ReadyBar
+ (BOOL)isCompatibleWithOverlayScrollers { return self == [ReadyBar class]; }
@end
@interface Rows : NSObject
@property NSInteger count;
@end
@implementation Rows
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return self.count; }
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)r {
    return [NSString stringWithFormat:@"%@ %ld", c.identifier, (long)r];
}
@end
/* One group, with 100 in it. */
@interface Group : NSObject
@end
@implementation Group
- (NSInteger)outlineView:(NSOutlineView *)o numberOfChildrenOfItem:(id)i { return !i ? 1 : [i isEqual:@"all"] ? 100 : 0; }
- (id)outlineView:(NSOutlineView *)o child:(NSInteger)n ofItem:(id)i { return i ? @(n) : @"all"; }
- (BOOL)outlineView:(NSOutlineView *)o isItemExpandable:(id)i { return [i isEqual:@"all"]; }
- (id)outlineView:(NSOutlineView *)o objectValueForTableColumn:(NSTableColumn *)c byItem:(id)i { return i; }
@end
@interface Items : NSObject <NSCollectionViewDataSource>
@property NSInteger count;
@end
@implementation Items
- (NSInteger)collectionView:(NSCollectionView *)v numberOfItemsInSection:(NSInteger)s { return self.count; }
- (NSCollectionViewItem *)collectionView:(NSCollectionView *)v itemForRepresentedObjectAtIndexPath:(NSIndexPath *)p {
    return [v makeItemWithIdentifier:@"item" forIndexPath:p];
}
@end
@interface Plain : NSCollectionViewItem
@end
@implementation Plain
- (void)loadView {
    self.view = [[Stripes alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
}
@end

static NSWindow *w;
static NSScrollView *put(NSView *doc, BOOL across, BOOL hides, NSScrollerStyle style) {
    for (NSView *v in [w.contentView.subviews copy]) [v removeFromSuperview];
    NSScrollView *s = [[NSScrollView alloc] initWithFrame:NSMakeRect(20, 20, 200, 150)];
    s.hasVerticalScroller = YES;
    s.hasHorizontalScroller = across;
    s.autohidesScrollers = hides;
    s.scrollerStyle = style;
    s.documentView = doc;
    [w.contentView addSubview:s];
    [w display];
    return s;
}
static Stripes *stripes(CGFloat width, CGFloat height) { return [[Stripes alloc] initWithFrame:NSMakeRect(0, 0, width, height)]; }
static void turn(NSTimeInterval t) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:t];
    while (end.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:end];
    [w display];
}
static BOOL there(NSScroller *s) { return s.superview && !s.isHidden; }
/* Whether the pointer would find it: an overlay scroller is there only while it shows. */
static BOOL found(NSScroller *s) { return s.superview && [s hitTest:NSMakePoint(NSMidX(s.frame), NSMidY(s.frame))] == s; }

static NSEvent *mouse(NSEventType type, NSView *v, CGFloat x, CGFloat y, NSEventModifierFlags flags) {
    return [NSEvent mouseEventWithType:type location:[v convertPoint:NSMakePoint(x, y) toView:nil] modifierFlags:flags timestamp:0
                          windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
}
static void wheel(NSView *v, CGFloat dx, CGFloat dy) {
    NSEvent *e = mouse(NSEventTypeScrollWheel, v, 50, 50, 0);
    [e _bn_setScrollDeltaX:dx y:dy];
    [w sendEvent:e];
}
static void drag(NSScroller *s, CGFloat x, CGFloat y, CGFloat dx, CGFloat dy) {
    [NSApp postEvent:mouse(NSEventTypeLeftMouseDragged, s, x + dx, y + dy, 0) atStart:NO];
    [NSApp postEvent:mouse(NSEventTypeLeftMouseUp, s, x + dx, y + dy, 0) atStart:NO];
    [w sendEvent:mouse(NSEventTypeLeftMouseDown, s, x, y, 0)];
}
static void click(NSScroller *s, CGFloat x, CGFloat y, NSEventModifierFlags flags) {
    [NSApp postEvent:mouse(NSEventTypeLeftMouseDragged, s, x + 1, y, 0) atStart:NO]; /* moving a little is no second click */
    [NSApp postEvent:mouse(NSEventTypeLeftMouseUp, s, x, y, 0) atStart:NO];
    [w sendEvent:mouse(NSEventTypeLeftMouseDown, s, x, y, flags)];
}
static void key(unichar c, unsigned short code) {
    NSString *s = [NSString stringWithCharacters:&c length:1];
    [w sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:w.windowNumber
                                   context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:code]];
}
static CGFloat at(NSScrollView *s) { return s.contentView.bounds.origin.y; }
/* The scroller says where the content is. */
static BOOL in_step(NSScrollView *s) {
    NSRect vis = s.contentView.bounds, doc = s.contentView.documentRect;
    CGFloat room = doc.size.height - vis.size.height, v = room > 0 ? (vis.origin.y - doc.origin.y) / room : 0;
    if (room > 0 && !s.contentView.isFlipped) v = 1 - v;
    return fabs(s.verticalScroller.doubleValue - v) < 0.001 && fabs(s.verticalScroller.knobProportion - vis.size.height / doc.size.height) < 0.001;
}
static NSBitmapImageRep *drawing(NSView *v) {
    NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
    [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
    return rep;
}
static void picture(NSString *name) {
    const char *dir = getenv("SCROLL_BARS_PICTURES");
    if (!dir) return;
    [w display];
    NSData *png = [drawing(w.contentView) representationUsingType:4 /* PNG */ properties:@{}];
    [png writeToFile:[NSString stringWithFormat:@"%s/%@.png", dir, name] atomically:NO];
}
static BOOL dark(NSBitmapImageRep *rep, CGFloat x, CGFloat y) {
    NSColor *c = [rep colorAtX:(NSInteger)x y:(NSInteger)y];
    return c.alphaComponent > 0.5 && c.redComponent < 0.75;
}

static void geometry(void) {
    CGFloat t = [NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy];
    CGFloat o = [NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleOverlay];
    NSScrollView *none = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 150)];
    CHECK(!none.verticalScroller && !none.horizontalScroller && none.subviews.count == 1);
    CHECK(none.scrollerStyle == NSScroller.preferredScrollerStyle);

    NSScrollView *s = put(stripes(400, 600), YES, NO, NSScrollerStyleLegacy);
    RECT(s.contentView, 0, t, 200 - t, 150 - t);
    RECT(s.verticalScroller, 200 - t, t, t, 150 - t);
    RECT(s.horizontalScroller, 0, 0, 200 - t, t);
    CHECK(in_step(s) && s.verticalScroller.isEnabled && s.subviews.firstObject == s.contentView);
    picture(@"legacy");
    s.borderType = NSLineBorder;
    RECT(s.contentView, 1, 1 + t, 198 - t, 148 - t);
    RECT(s.verticalScroller, 199 - t, 1 + t, t, 148 - t);
    s.borderType = NSNoBorder;
    s.scrollerInsets = NSEdgeInsetsMake(10, 0, 5, 3);
    RECT(s.verticalScroller, 197 - t, t + 5, t, 150 - t - 15);
    RECT(s.contentView, 0, t, 200 - t, 150 - t);
    s.scrollerInsets = NSEdgeInsetsZero;
    s.automaticallyAdjustsContentInsets = NO;
    s.contentInsets = NSEdgeInsetsMake(20, 0, 0, 0);
    RECT(s.verticalScroller, 200 - t, t, t, 130 - t);
    s.contentInsets = NSEdgeInsetsZero;
    s.userInterfaceLayoutDirection = NSUserInterfaceLayoutDirectionRightToLeft;
    [s tile];
    RECT(s.contentView, t, t, 200 - t, 150 - t);
    RECT(s.verticalScroller, 0, t, t, 150 - t);
    s.userInterfaceLayoutDirection = NSUserInterfaceLayoutDirectionLeftToRight;

    s.scrollerStyle = NSScrollerStyleOverlay;
    CHECK(s.verticalScroller.scrollerStyle == NSScrollerStyleOverlay && s.horizontalScroller.scrollerStyle == NSScrollerStyleOverlay);
    RECT(s.contentView, 0, 0, 200, 150);
    RECT(s.verticalScroller, 200 - o, o, o, 150 - o);
    RECT(s.horizontalScroller, 0, 0, 200 - o, o);
    CHECK([s.subviews indexOfObject:s.verticalScroller] > [s.subviews indexOfObject:s.contentView]);
    s.documentView.frame = NSMakeRect(0, 0, 200, 600);       /* nothing to scroll across: the whole height */
    RECT(s.verticalScroller, 200 - o, 0, o, 150);
    s.frame = NSMakeRect(20, 20, 240, 250);
    RECT(s.verticalScroller, 240 - o, 0, o, 250);
    CHECK(in_step(s));

    s.hasVerticalScroller = NO;
    CHECK(!s.verticalScroller.superview);
    s.hasVerticalScroller = YES;
    CHECK(s.verticalScroller.superview == s);
    s.verticalScroller.controlSize = NSControlSizeSmall;
    s.scrollerStyle = NSScrollerStyleLegacy;
    CHECK(s.verticalScroller.frame.size.width == [NSScroller scrollerWidthForControlSize:NSControlSizeSmall scrollerStyle:NSScrollerStyleLegacy]);
}

static void hiding(void) {
    CGFloat t = [NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy];
    NSScrollView *s = put(stripes(100, 100), YES, YES, NSScrollerStyleLegacy);
    CHECK(!there(s.verticalScroller) && !there(s.horizontalScroller));
    RECT(s.contentView, 0, 0, 200, 150);
    s.documentView.frame = NSMakeRect(0, 0, 100, 400);       /* it grows: the scroller comes by itself */
    CHECK(there(s.verticalScroller) && !there(s.horizontalScroller));
    RECT(s.contentView, 0, 0, 200 - t, 150);
    s.documentView.frame = NSMakeRect(0, 0, 195, 400);       /* wide enough only without the other */
    CHECK(there(s.verticalScroller) && there(s.horizontalScroller));
    s.documentView.frame = NSMakeRect(0, 0, 195, 145);
    CHECK(!there(s.verticalScroller) && !there(s.horizontalScroller));
    s.documentView.frame = NSMakeRect(0, 0, 195, 400);
    [s.contentView scrollToPoint:NSMakePoint(0, 1000)];
    s.documentView.frame = NSMakeRect(0, 0, 195, 200);       /* it shrinks: no view past its end */
    CHECK(NSMaxY(s.contentView.bounds) <= 200 && in_step(s));
    s.autohidesScrollers = NO;
    s.documentView.frame = NSMakeRect(0, 0, 50, 50);
    CHECK(there(s.verticalScroller) && !s.verticalScroller.isEnabled && s.verticalScroller.knobProportion == 1);
    s.verticalScroller.hidden = YES;                         /* the program's wish stands */
    [s tile];
    CHECK(s.verticalScroller.isHidden);
}

static void overlay_shows(void) {
    NSScrollView *s = put(stripes(200, 600), NO, NO, NSScrollerStyleOverlay);
    CHECK(found(s.verticalScroller));                        /* at first, to say there is more */
    picture(@"overlay");
    NSBitmapImageRep *rep = drawing(s);
    CHECK(dark(rep, 193, 20) && !dark(rep, 193, 140));
    turn(1.4);
    CHECK(!found(s.verticalScroller));
    CHECK(!dark(drawing(s), 193, 20));
    picture(@"overlay-gone");
    CHECK([w.contentView hitTest:NSMakePoint(213, 100)] == s.documentView);
    [s.contentView scrollToPoint:NSMakePoint(0, 50)];
    CHECK(!found(s.verticalScroller) && in_step(s));         /* the program scrolls: nothing to show */
    [s flashScrollers];
    CHECK(found(s.verticalScroller));
    turn(1.4);
    wheel(s, 0, -48);
    CHECK(at(s) == 98 && found(s.verticalScroller) && in_step(s));
    [w sendEvent:mouse(NSEventTypeMouseMoved, s.verticalScroller, 8, 60, 0)];
    turn(1.4);
    CHECK(found(s.verticalScroller));                        /* the pointer is on it */
    picture(@"overlay-pointer");
    [w sendEvent:mouse(NSEventTypeMouseMoved, s, 50, 60, 0)];
    turn(1.4);
    CHECK(!found(s.verticalScroller));
    s.documentView.frame = NSMakeRect(0, 0, 200, 100);
    [s flashScrollers];
    CHECK(!found(s.verticalScroller));                       /* all of it is in view */

    s.documentView.frame = NSMakeRect(0, 0, 200, 600);
    s.scrollerKnobStyle = NSScrollerKnobStyleLight;
    CHECK(s.verticalScroller.knobStyle == NSScrollerKnobStyleLight);
    [s flashScrollers];
    CHECK(!dark(drawing(s), 193, 20));
}

static int began, moved, ended;
static void moving(NSScrollerStyle style, BOOL upsideDown) {
    Stripes *doc = stripes(200, 1000);
    doc.upsideDown = upsideDown;
    NSScrollView *s = put(doc, NO, NO, style);
    CGFloat top = upsideDown ? 850 : 0, down = upsideDown ? -1 : 1;
    [s.contentView scrollToPoint:NSMakePoint(0, top)];
    [s flashScrollers];
    NSScroller *bar = s.verticalScroller;
    CHECK(bar.doubleValue == 0 && in_step(s));
    CGFloat length = bar.frame.size.height, knob = [bar rectForPart:NSScrollerKnob].size.height;
    began = moved = ended = 0;
    drag(bar, 8, 5, 0, (length - knob) / 2);
    CHECK(NEAR(at(s), 425) && in_step(s) && NEAR([bar rectForPart:NSScrollerKnob].origin.y, (length - knob) / 2));
    CHECK(began == 1 && moved == 1 && ended == 1);
    picture([NSString stringWithFormat:@"dragged-%@%@", style ? @"overlay" : @"legacy", upsideDown ? @"-up" : @""]);
    drag(bar, 8, NSMidY([bar rectForPart:NSScrollerKnob]), 0, 1000);
    CHECK(at(s) == top + 850 * down && bar.doubleValue == 1);
    click(bar, 8, 5, 0);                                     /* a page back, less what stays in sight */
    CHECK(NEAR(at(s), top + 710 * down) && in_step(s) && ended == 3);
    s.verticalPageScroll = 50;
    click(bar, 8, length - 3, 0);
    click(bar, 8, 5, 0);
    CHECK(NEAR(at(s), top + 710 * down));
    click(bar, 8, length / 2, NSEventModifierFlagOption);    /* the spot itself */
    CHECK(NEAR(at(s), 425) && in_step(s));
    wheel(s, 0, 25);
    CHECK(NEAR(at(s), 425 - 25 * down) && in_step(s));
    [w makeFirstResponder:doc];
    key(NSEndFunctionKey, 119);
    CHECK(at(s) == top + 850 * down && in_step(s));
    key(NSPageUpFunctionKey, 116);
    CHECK(NEAR(at(s), top + 750 * down) && in_step(s));
    key(NSHomeFunctionKey, 115);
    CHECK(at(s) == top && in_step(s));
    key(NSPageDownFunctionKey, 121);
    CHECK(NEAR(at(s), top + 100 * down) && in_step(s));
}

static void across(void) {
    NSScrollView *s = put(stripes(800, 100), YES, YES, NSScrollerStyleLegacy);
    CHECK(there(s.horizontalScroller) && !there(s.verticalScroller));
    drag(s.horizontalScroller, 5, 8, 1000, 0);
    CHECK(s.contentView.bounds.origin.x == 600 && s.horizontalScroller.doubleValue == 1);
    wheel(s, 100, 0);
    CHECK(s.contentView.bounds.origin.x == 500 && fabs(s.horizontalScroller.doubleValue - 500 / 600.0) < 0.001);
}

/* A document held to the clip view by constraints scrolls too. */
static void pinned(void) {
    for (int up = 0; up < 2; up++) {
        Stripes *doc = stripes(10, 10);
        doc.upsideDown = up;
        doc.translatesAutoresizingMaskIntoConstraints = NO;
        NSScrollView *s = put(doc, NO, NO, NSScrollerStyleOverlay);
        NSClipView *clip = s.contentView;
        [NSLayoutConstraint activateConstraints:@[
            [doc.topAnchor constraintEqualToAnchor:clip.topAnchor], [doc.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
            [doc.trailingAnchor constraintEqualToAnchor:clip.trailingAnchor], [doc.heightAnchor constraintEqualToConstant:600]
        ]];
        [w.contentView layoutSubtreeIfNeeded];
        RECT(doc, 0, up ? -450 : 0, 200, 600);
        CGFloat top = at(s), way = up ? -1 : 1;
        CHECK(top == 0);
        wheel(s, 0, -48);
        doc.needsLayout = s.needsLayout = YES;
        [w.contentView setNeedsUpdateConstraints:YES];
        [w.contentView layoutSubtreeIfNeeded];
        CHECK(at(s) == 48 * way && in_step(s));
        RECT(doc, 0, up ? -450 : 0, 200, 600);
        drag(s.verticalScroller, 8, NSMidY([s.verticalScroller rectForPart:NSScrollerKnob]), 0, 1000);
        [w.contentView layoutSubtreeIfNeeded];
        CHECK(at(s) == 450 * way && in_step(s));
    }
}

static void own_scrollers(void) {
    NSScrollView *s = put(stripes(200, 600), NO, NO, NSScrollerStyleOverlay);
    NSScroller *first = s.verticalScroller;
    OwnBar *own = [[OwnBar alloc] initWithFrame:NSMakeRect(0, 0, 15, 100)];
    s.verticalScroller = own;
    CHECK(!first.superview && own.superview == s && s.verticalScroller == own);
    CHECK(s.scrollerStyle == NSScrollerStyleLegacy && own.scrollerStyle == NSScrollerStyleLegacy);
    RECT(s.contentView, 0, 0, 185, 150);
    [w display];
    CHECK(own.drawn > 0);
    int bars = 0;
    for (NSView *v in s.subviews) bars += [v isKindOfClass:[NSScroller class]];
    CHECK(bars == 1);
    s.verticalScroller = [[ReadyBar alloc] initWithFrame:NSMakeRect(0, 0, 15, 100)];
    CHECK(s.scrollerStyle == NSScrollerStyleOverlay);
    RECT(s.contentView, 0, 0, 200, 150);
}

static void views(NSScrollerStyle style) {
    CGFloat t = style == NSScrollerStyleLegacy ? 15 : 0;
    NSString *kind = style ? @"overlay" : @"legacy";
    /* A table, with its header above the scroller's reach. */
    NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 200, 150)];
    NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:@"row"];
    c.title = @"Name";
    [table addTableColumn:c];
    Rows *rows = [Rows new];
    rows.count = 100;
    table.dataSource = (id)rows;
    NSScrollView *s = put(table, YES, YES, style);
    [table reloadData];
    [w display];
    CHECK(there(s.verticalScroller));
    if (style == NSScrollerStyleLegacy) CHECK(!there(s.horizontalScroller));
    CHECK(s.contentView.frame.size.width == 200 - t && NEAR(NSMaxX([table rectOfColumn:0]), 200 - t));
    CHECK(NSHeight(s.verticalScroller.frame) == NSHeight(s.contentView.frame) && NSHeight(s.contentView.frame) < 150);
    wheel(s, 0, -200);
    CHECK(at(s) == 200 && in_step(s));
    [table scrollRowToVisible:99];
    CHECK(in_step(s) && s.verticalScroller.doubleValue > 0.99);
    [s flashScrollers];
    picture([@"table-" stringByAppendingString:kind]);
    rows.count = 2;
    [table reloadData];
    [w display];
    CHECK(at(s) == 0 && s.verticalScroller.knobProportion == 1);
    if (style == NSScrollerStyleLegacy) CHECK(!there(s.verticalScroller) && s.contentView.frame.size.width == 200);

    /* An outline is longer when a group opens. */
    NSOutlineView *outline = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 150)];
    c = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    [outline addTableColumn:c];
    outline.outlineTableColumn = c;
    outline.headerView = nil;
    Group *group = [Group new];
    outline.dataSource = (id)group;
    s = put(outline, NO, YES, style);
    [outline reloadData];
    [w display];
    CHECK(s.verticalScroller.knobProportion == 1 && s.contentView.frame.size.width == 200);
    [outline expandItem:@"all"];
    [w display];
    CHECK(there(s.verticalScroller) && s.verticalScroller.knobProportion < 0.2 && s.contentView.frame.size.width == 200 - t);
    wheel(s, 0, -200);
    CHECK(at(s) == 200 && in_step(s));
    [outline collapseItem:@"all"];
    [w display];
    CHECK(at(s) == 0 && s.contentView.frame.size.width == 200);

    /* Text, which wraps at the width it gets. */
    NSTextView *text = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 150)];
    text.autoresizingMask = NSViewWidthSizable;
    s = put(text, NO, YES, style);
    NSMutableString *many = [NSMutableString string];
    for (int i = 0; i < 80; i++) [many appendString:@"some words that go on "];
    text.string = many;
    [w display];
    CHECK(there(s.verticalScroller));
    RECT(s.contentView, 0, 0, 200 - t, 150);
    CHECK(text.frame.size.width == 200 - t);
    [w makeFirstResponder:text];
    key(NSPageDownFunctionKey, 121);
    CHECK(at(s) == 140 && in_step(s));
    key(NSEndFunctionKey, 119);
    CHECK(s.verticalScroller.doubleValue > 0.98 && in_step(s));
    [s flashScrollers];
    picture([@"text-" stringByAppendingString:kind]);
    text.string = @"short";
    [w display];
    CHECK(style == NSScrollerStyleOverlay || !there(s.verticalScroller));

    /* A collection: its rows are laid out in the width that is left. */
    NSCollectionView *collection = [[NSCollectionView alloc] initWithFrame:NSMakeRect(0, 0, 200, 150)];
    NSCollectionViewFlowLayout *flow = [NSCollectionViewFlowLayout new];
    flow.itemSize = NSMakeSize(48, 48);
    flow.minimumInteritemSpacing = flow.minimumLineSpacing = 2;
    collection.collectionViewLayout = flow;
    [collection registerClass:[Plain class] forItemWithIdentifier:@"item"];
    Items *items = [Items new];
    items.count = 60;
    collection.dataSource = items;
    s = put(collection, YES, YES, style);
    [collection reloadData];
    [w display];
    CHECK(there(s.verticalScroller) && collection.frame.size.width == 200 - t);
    if (style == NSScrollerStyleLegacy) CHECK(!there(s.horizontalScroller));
    CHECK(collection.frame.size.height == (style == NSScrollerStyleLegacy ? 998 : 748)); /* 3 or 4 in a row */
    wheel(s, 0, -300);
    CHECK(at(s) == 300 && in_step(s));
    [w display];
    CHECK(at(s) == 300);
    [s flashScrollers];
    picture([@"collection-" stringByAppendingString:kind]);
}

static void setting(void) {
    __block int told = 0;
    NSScrollView *s = put(stripes(200, 600), NO, NO, NSScroller.preferredScrollerStyle);
    id watch = [NSNotificationCenter.defaultCenter addObserverForName:NSPreferredScrollerStyleDidChangeNotification object:nil queue:nil
                                                           usingBlock:^(NSNotification *n) {
        told++;
        CHECK(s.scrollerStyle == NSScroller.preferredScrollerStyle);
    }];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    CHECK(NSScroller.preferredScrollerStyle == NSScrollerStyleOverlay);
    [d setObject:@"Always" forKey:@"AppleShowScrollBars"];
    CHECK(NSScroller.preferredScrollerStyle == NSScrollerStyleLegacy && told == 1);
    RECT(s.contentView, 0, 0, 185, 150);
    CHECK([[NSScrollView alloc] initWithFrame:NSZeroRect].scrollerStyle == NSScrollerStyleLegacy);
    [d setObject:@"x" forKey:@"SomethingElse"];
    CHECK(told == 1);
    [d setObject:@"WhenScrolling" forKey:@"AppleShowScrollBars"];
    CHECK(NSScroller.preferredScrollerStyle == NSScrollerStyleOverlay && told == 2);
    [d removeObjectForKey:@"AppleShowScrollBars"];
    [d removeObjectForKey:@"SomethingElse"];
    CHECK(told == 2);
    [NSNotificationCenter.defaultCenter removeObserver:watch];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 300) styleMask:NSWindowStyleMaskTitled
                                          backing:NSBackingStoreBuffered defer:NO];
        [w makeKeyAndOrderFront:nil];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:NSScrollViewWillStartLiveScrollNotification object:nil queue:nil usingBlock:^(NSNotification *n) { began++; }];
        [center addObserverForName:NSScrollViewDidLiveScrollNotification object:nil queue:nil usingBlock:^(NSNotification *n) { moved++; }];
        [center addObserverForName:NSScrollViewDidEndLiveScrollNotification object:nil queue:nil usingBlock:^(NSNotification *n) { ended++; }];
        geometry();
        hiding();
        overlay_shows();
        for (int up = 0; up < 2; up++) {
            moving(NSScrollerStyleLegacy, up);
            moving(NSScrollerStyleOverlay, up);
        }
        across();
        pinned();
        own_scrollers();
        views(NSScrollerStyleLegacy);
        views(NSScrollerStyleOverlay);
        setting();
    }
    if (failures) return 1;
    puts("scroll bars: ok");
    return 0;
}
