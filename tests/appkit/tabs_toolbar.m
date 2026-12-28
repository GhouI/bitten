/* Tab views choose their items' views by click and by code, asking their
 * delegate; toolbars of ordinary titled windows stand between the title bar
 * and the content, with labels, and what does not fit goes to a menu. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSWindow (Bar)
- (NSView *)_bn_toolbarView;
@end
@interface Watcher : NSObject <NSTabViewDelegate, NSToolbarDelegate>
@property int selected, clicks, items;
@property (strong) NSTabViewItem *refused;
@end
@implementation Watcher
- (BOOL)tabView:(NSTabView *)t shouldSelectTabViewItem:(NSTabViewItem *)i { return i != self.refused; }
- (void)tabView:(NSTabView *)t didSelectTabViewItem:(NSTabViewItem *)i { self.selected++; }
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)t {
    NSMutableArray *a = [NSMutableArray array];
    for (int i = 0; i < self.items; i++) [a addObject:[NSString stringWithFormat:@"item%d", i]];
    return a;
}
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)t { return [self toolbarDefaultItemIdentifiers:t]; }
- (NSToolbarItem *)toolbar:(NSToolbar *)t itemForItemIdentifier:(NSString *)ident willBeInsertedIntoToolbar:(BOOL)f {
    NSToolbarItem *i = [[NSToolbarItem alloc] initWithItemIdentifier:ident];
    i.label = @"A long label";
    i.image = [NSImage imageWithSize:NSMakeSize(16, 16) flipped:NO drawingHandler:^BOOL(NSRect r) { return YES; }];
    i.target = self;
    i.action = @selector(clicked:);
    return i;
}
- (void)clicked:(id)sender { self.clicks++; }
@end

static NSWindow *w;
static void click(NSPoint p) {
    for (int up = 1; up >= 0; up--) {
        NSEvent *e = [NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown location:p modifierFlags:0
                                       timestamp:0 windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
        if (up) [NSApp postEvent:e atStart:NO];     /* for controls that follow the mouse themselves */
        else [w sendEvent:e];
        if (!up) [w sendEvent:[NSApp nextEventMatchingMask:NSEventMaskAny untilDate:nil inMode:NSDefaultRunLoopMode dequeue:YES]];
    }
}

static void test_tabs(void) {
    Watcher *d = [Watcher new];
    NSTabView *t = [[NSTabView alloc] initWithFrame:NSMakeRect(20, 20, 360, 260)];
    t.delegate = d;
    [w.contentView addSubview:t];
    for (NSString *name in @[ @"One", @"Two", @"Three" ]) {
        NSTabViewItem *i = [[NSTabViewItem alloc] initWithIdentifier:name];
        i.label = name;
        i.view = [[NSView alloc] initWithFrame:NSZeroRect];
        [t addTabViewItem:i];
    }
    CHECK(t.numberOfTabViewItems == 3 && [t indexOfTabViewItem:t.selectedTabViewItem] == 0 && d.selected == 1);
    NSRect c = t.contentRect;
    CHECK(NSEqualRects(c, NSMakeRect(10, 33, 340, 214)));
    CHECK(NSEqualRects([t tabViewItemAtIndex:0].view.frame, c) && [t tabViewItemAtIndex:0].view.superview == t);
    [w display];
    /* the tabs are in a row in the middle: find each by asking */
    for (int k = 1; k < 3; k++) {
        NSPoint at = NSZeroPoint;
        for (CGFloat x = 0; x < 360 && !at.x; x++)
            if ([t tabViewItemAtPoint:NSMakePoint(x, 16)] == [t tabViewItemAtIndex:k]) at = NSMakePoint(x + 5, 16);
        CHECK(at.x > 0);
        d.refused = k == 2 ? [t tabViewItemAtIndex:2] : nil;
        click([t convertPoint:at toView:nil]);
        CHECK([t indexOfTabViewItem:t.selectedTabViewItem] == 1);
    }
    CHECK(![t tabViewItemAtIndex:0].view.superview && [t tabViewItemAtIndex:1].tabState == NSSelectedTab);
    /* a view given to the item that is showing shows */
    NSView *other = [[NSView alloc] initWithFrame:NSZeroRect];
    t.selectedTabViewItem.view = other;
    CHECK(other.superview == t && NSEqualRects(other.frame, c));
    [t removeTabViewItem:t.selectedTabViewItem];
    CHECK(t.numberOfTabViewItems == 2 && !other.superview && [t indexOfTabViewItem:t.selectedTabViewItem] == 1);
    t.tabViewType = NSNoTabsNoBorder;
    CHECK(NSEqualRects(t.selectedTabViewItem.view.frame, t.bounds));
    [t removeFromSuperview];
}

static NSView *item_view(NSUInteger i) { return w._bn_toolbarView.subviews[i]; }

static void test_toolbar(void) {
    Watcher *d = [Watcher new];
    d.items = 2;
    NSRect before = w.frame, content = w.contentView.frame;
    NSToolbar *t = [[NSToolbar alloc] initWithIdentifier:@"t"];
    t.delegate = d;
    t.displayMode = NSToolbarDisplayModeIconAndLabel;
    w.toolbar = t;
    /* the window grows downwards, and its content stays the same size */
    CGFloat more = w.frame.size.height - before.size.height;
    CHECK(more > 30 && NSMaxY(w.frame) == NSMaxY(before) && NSEqualRects(w.contentView.frame, content));
    CHECK(NSEqualSizes([w contentRectForFrameRect:w.frame].size, content.size));
    CHECK(NSEqualRects([w frameRectForContentRect:[w contentRectForFrameRect:w.frame]], w.frame));
    [w display];
    NSView *bar = w._bn_toolbarView;
    CHECK(NSMinY(bar.frame) == NSMaxY(content) && bar.frame.size.height == more);
    click([item_view(1) convertPoint:NSMakePoint(5, 5) toView:nil]);
    CHECK(d.clicks == 1);
    t.sizeMode = NSToolbarSizeModeSmall;
    CHECK(t.sizeMode == NSToolbarSizeModeSmall);
    t.displayMode = NSToolbarDisplayModeIconOnly;
    CHECK(w.frame.size.height < before.size.height + more && NSEqualRects(w.contentView.frame, content));
    [w toggleToolbarShown:nil];
    CHECK(NSEqualRects(w.frame, before) && !w._bn_toolbarView);

    /* more items than fit: the last ones are not shown in the bar */
    d = [Watcher new];
    d.items = 12;
    t = [[NSToolbar alloc] initWithIdentifier:@"many"];
    t.delegate = d;
    t.displayMode = NSToolbarDisplayModeIconAndLabel;
    w.toolbar = t;
    [w display];
    CHECK(!item_view(0).isHidden && item_view(11).isHidden);
    for (NSView *v in w._bn_toolbarView.subviews) CHECK(v.isHidden || NSMaxX(v.frame) <= w.frame.size.width);
    w.toolbar = nil;
    CHECK(NSEqualRects(w.frame, before));
}

static void test_combo(void) {
    Watcher *d = [Watcher new];
    NSMenu *m = [[NSMenu alloc] initWithTitle:@""];
    NSComboButton *b = [NSComboButton comboButtonWithTitle:@"Add" menu:m target:d action:@selector(clicked:)];
    b.frame = NSMakeRect(10, 10, b.fittingSize.width, 24);
    [w.contentView addSubview:b];
    click([b convertPoint:NSMakePoint(5, 5) toView:nil]);
    CHECK(d.clicks == 1 && b.menu == m && b.fittingSize.width > 40);
    [b removeFromSuperview];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300) styleMask:NSWindowStyleMaskTitled
                                          backing:NSBackingStoreBuffered defer:NO];
        [w makeKeyAndOrderFront:nil];
        test_tabs();
        test_toolbar();
        test_combo();
        printf("tabs and toolbar ok\n");
    }
    return 0;
}
