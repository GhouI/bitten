/* Tables and outlines: cells drawn from the data source, row views made for
 * the rows in view and kept as rows come and go, selection by mouse and
 * keyboard within what the delegate allows, sorting from the header, and an
 * outline's items as rows. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSSortDescriptor : NSObject
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)up;
@property (readonly) BOOL ascending;
@end
@interface NSView (Drawn)
- (NSBitmapImageRep *)bitmapImageRepForCachingDisplayInRect:(NSRect)r;
- (void)cacheDisplayInRect:(NSRect)r toBitmapImageRep:(NSBitmapImageRep *)rep;
@end
@interface NSWindow (Backing)
- (CGContextRef)_bn_backingContext;
@end

@interface List : NSObject
@property (strong) NSMutableArray *names;
@property int made, changes, sorts, doubles, resizes;
@property NSInteger refused;
@end
@implementation List
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return (NSInteger)self.names.count; }
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)r { return self.names[(NSUInteger)r]; }
- (void)tableView:(NSTableView *)t setObjectValue:(id)v forTableColumn:(NSTableColumn *)c row:(NSInteger)r {
    self.names[(NSUInteger)r] = v;
}
- (BOOL)tableView:(NSTableView *)t shouldSelectRow:(NSInteger)r { return r != self.refused; }
- (void)tableViewSelectionDidChange:(NSNotification *)n { self.changes++; }
- (void)tableViewColumnDidResize:(NSNotification *)n { self.resizes++; }
- (void)tableView:(NSTableView *)t sortDescriptorsDidChange:(NSArray *)old { self.sorts++; }
- (void)doubled:(id)sender { self.doubles++; }
@end
@interface ViewList : List
@end
@implementation ViewList
- (NSView *)tableView:(NSTableView *)t viewForTableColumn:(NSTableColumn *)c row:(NSInteger)r {
    if (![self.names[(NSUInteger)r] length]) return nil;
    NSTableCellView *v = (NSTableCellView *)[t makeViewWithIdentifier:@"name" owner:self];
    if (!v) {
        self.made++;
        v = [[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 50, 18)];
        NSTextField *f = [NSTextField labelWithString:@""];
        f.frame = v.bounds;
        [v addSubview:f];
        v.textField = f;
        v.identifier = @"name";
    }
    v.textField.stringValue = self.names[(NSUInteger)r];
    return v;
}
@end

@interface Files : NSObject
@property (strong) NSMutableDictionary<NSString *, NSArray *> *tree;
@property int expanded;
@end
@implementation Files
- (NSArray *)in:(id)item { return self.tree[item ?: @"/"] ?: @[]; }
- (NSInteger)outlineView:(NSOutlineView *)o numberOfChildrenOfItem:(id)i { return (NSInteger)[self in:i].count; }
- (id)outlineView:(NSOutlineView *)o child:(NSInteger)n ofItem:(id)i { return [self in:i][(NSUInteger)n]; }
- (BOOL)outlineView:(NSOutlineView *)o isItemExpandable:(id)i { return self.tree[i] != nil; }
- (id)outlineView:(NSOutlineView *)o objectValueForTableColumn:(NSTableColumn *)c byItem:(id)i { return i; }
- (void)outlineViewItemDidExpand:(NSNotification *)n { self.expanded++; }
@end

static NSWindow *w;
static NSEvent *mouse(NSEventType type, NSView *v, NSPoint p, NSUInteger flags, NSInteger clicks) {
    return [NSEvent mouseEventWithType:type location:[v convertPoint:p toView:nil] modifierFlags:flags timestamp:0
                          windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:clicks pressure:1];
}
static void click(NSView *v, NSPoint p, NSUInteger flags, NSInteger clicks) {
    [NSApp postEvent:mouse(NSEventTypeLeftMouseUp, v, p, flags, clicks) atStart:NO];
    [w sendEvent:mouse(NSEventTypeLeftMouseDown, v, p, flags, clicks)];
}
static void click_row(NSTableView *t, NSInteger row, NSUInteger flags, NSInteger clicks) {
    NSRect r = [t rectOfRow:row];
    click(t, NSMakePoint(30, NSMidY(r)), flags, clicks);
}
static void press(unsigned short code, NSString *chars) {
    [w sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                              windowNumber:w.windowNumber context:nil characters:chars charactersIgnoringModifiers:chars
                                 isARepeat:NO keyCode:code]];
}
static NSTableView *show(Class class, id source, NSScrollView **scroll) {
    NSScrollView *s = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 200, 224)];
    NSTableView *t = [[class alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:@"name"];
    c.title = @"Name";
    [t addTableColumn:c];
    t.rowHeight = 18;
    t.dataSource = source;
    t.delegate = source;
    s.documentView = t;
    for (NSView *v in [w.contentView.subviews copy]) [v removeFromSuperview];
    [w.contentView addSubview:s];
    [t reloadData];
    [w display];
    if (scroll) *scroll = s;
    return t;
}
/* Whether anything but the row's background was drawn in a row. */
static BOOL drawn(NSTableView *t, NSInteger row) {
    [w display];
    CGContextRef c = [w _bn_backingContext];
    size_t width = CGBitmapContextGetWidth(c), height = CGBitmapContextGetHeight(c), bpr = CGBitmapContextGetBytesPerRow(c);
    double k = (double)width / w.frame.size.width;
    NSRect r = [t convertRect:NSInsetRect([t rectOfRow:row], 0, 2) toView:nil];
    const uint8_t *d = CGBitmapContextGetData(c);
    size_t x0 = (size_t)(2 * k), x1 = (size_t)(60 * k), y0 = height - (size_t)(NSMaxY(r) * k), y1 = height - (size_t)(NSMinY(r) * k);
    uint32_t first = *(const uint32_t *)(d + y0 * bpr + x0 * 4);
    for (size_t y = y0; y < y1 && y < height; y++)
        for (size_t x = x0; x < x1; x++)
            if (*(const uint32_t *)(d + y * bpr + x * 4) != first) return YES;
    return NO;
}
static NSMutableArray *numbered(int n) {
    NSMutableArray *a = [NSMutableArray array];
    for (int i = 0; i < n; i++) [a addObject:[NSString stringWithFormat:@"row %d", i]];
    return a;
}

static void test_cells(void) {
    List *l = [List new];
    l.names = numbered(3);
    l.refused = 1;
    NSScrollView *s;
    NSTableView *t = show([NSTableView class], l, &s);
    CHECK(t.numberOfRows == 3 && t.selectedRow == -1);
    CHECK(drawn(t, 0) && drawn(t, 2));
    CHECK(t.tableColumns[0].width > 150);   /* the last column takes the width there is */
    CHECK(s.contentView.frame.size.height == 200 && t.headerView.window == w);

    click_row(t, 2, 0, 1);
    CHECK(t.selectedRow == 2 && t.clickedRow == 2 && l.changes == 1);
    click_row(t, 1, 0, 1);
    CHECK(t.selectedRow == 2 && l.changes == 1);    /* refused */
    press(126, @"\uF700");
    CHECK(t.selectedRow == 0);                      /* past the refused row */
    click_row(t, 2, NSEventModifierFlagCommand, 1);
    CHECK(t.numberOfSelectedRows == 1);             /* one at a time unless told otherwise */
    t.allowsMultipleSelection = YES;
    click_row(t, 0, NSEventModifierFlagCommand, 1);
    CHECK(t.numberOfSelectedRows == 2);
    t.target = l;
    t.doubleAction = @selector(doubled:);
    click_row(t, 0, 0, 2);
    CHECK(l.doubles == 1);

    /* typed text goes to the data source */
    [t editColumn:0 row:1 withEvent:nil select:YES];
    CHECK(t.editedRow == 1 && t.editedColumn == 0);
    NSTextView *e = (NSTextView *)w.firstResponder;
    CHECK([e isKindOfClass:[NSTextView class]] && [e.string isEqualToString:@"row 1"]);
    [e insertText:@"typed" replacementRange:NSMakeRange(NSNotFound, 0)];
    [e doCommandBySelector:@selector(insertNewline:)];
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    CHECK([l.names[1] isEqual:@"typed"] && t.editedRow == -1);

    /* an edit stays with its row, and ends when the row goes */
    [t editColumn:0 row:1 withEvent:nil select:YES];
    [l.names insertObject:@"first" atIndex:0];
    [t insertRowsAtIndexes:[NSIndexSet indexSetWithIndex:0] withAnimation:0];
    CHECK(t.editedRow == 2);
    e = (NSTextView *)w.firstResponder;
    [e insertText:@"moved" replacementRange:NSMakeRange(NSNotFound, 0)];
    [e doCommandBySelector:@selector(insertNewline:)];
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    CHECK([l.names[1] isEqual:@"row 0"] && [l.names[2] isEqual:@"moved"]);
    [t editColumn:0 row:0 withEvent:nil select:YES];
    [l.names removeObjectAtIndex:0];
    [t removeRowsAtIndexes:[NSIndexSet indexSetWithIndex:0] withAnimation:0];
    CHECK(t.editedRow == -1 && w.firstResponder == t && [l.names[0] isEqual:@"row 0"]);

    /* the header sorts, one way and then the other */
    t.tableColumns[0].sortDescriptorPrototype = [NSSortDescriptor sortDescriptorWithKey:@"self" ascending:YES];
    click(t.headerView, NSMakePoint(30, 10), 0, 1);
    CHECK(l.sorts == 1 && [t.sortDescriptors[0] ascending]);
    click(t.headerView, NSMakePoint(30, 10), 0, 1);
    CHECK(l.sorts == 2 && ![t.sortDescriptors[0] ascending]);
}

static void test_views(void) {
    ViewList *l = [ViewList new];
    l.names = numbered(1000);
    l.refused = -1;
    NSScrollView *s;
    NSTableView *t = show([NSTableView class], l, &s);
    CHECK(l.made >= 10 && l.made < 30);
    NSTableCellView *v = (NSTableCellView *)[t viewAtColumn:0 row:3 makeIfNecessary:NO];
    CHECK([v.textField.stringValue isEqualToString:@"row 3"] && [t rowForView:v.textField] == 3 && [t columnForView:v] == 0);
    CHECK(drawn(t, 3));
    CHECK(![t viewAtColumn:0 row:900 makeIfNecessary:NO]);
    [t scrollRowToVisible:900];
    [w display];
    v = (NSTableCellView *)[t viewAtColumn:0 row:900 makeIfNecessary:NO];
    CHECK([v.textField.stringValue isEqualToString:@"row 900"] && l.made < 40);     /* the same views again */
    [t scrollRowToVisible:0];
    [w display];

    click_row(t, 3, 0, 1);
    NSTableRowView *rv = [t rowViewAtRow:3 makeIfNecessary:NO];
    CHECK(t.selectedRow == 3 && rv.isSelected && w.firstResponder == t);

    /* the selection and the views follow their rows */
    [l.names insertObject:@"new" atIndex:0];
    [t insertRowsAtIndexes:[NSIndexSet indexSetWithIndex:0] withAnimation:0];
    CHECK(t.numberOfRows == 1001 && t.selectedRow == 4 && [t rowViewAtRow:4 makeIfNecessary:NO] == rv);
    CHECK([((NSTableCellView *)[t viewAtColumn:0 row:0 makeIfNecessary:YES]).textField.stringValue isEqualToString:@"new"]);
    int changes = l.changes;
    [l.names removeObjectAtIndex:4];
    [t removeRowsAtIndexes:[NSIndexSet indexSetWithIndex:4] withAnimation:0];
    CHECK(t.numberOfRows == 1000 && t.selectedRow == -1 && l.changes == changes + 1);

    l.names[1] = @"changed";
    [t reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:1] columnIndexes:[NSIndexSet indexSetWithIndex:0]];
    CHECK([((NSTableCellView *)[t viewAtColumn:0 row:1 makeIfNecessary:NO]).textField.stringValue isEqualToString:@"changed"]);

    /* a cell with no view can get one */
    l.names[1] = @"";
    [t reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:1] columnIndexes:[NSIndexSet indexSetWithIndex:0]];
    CHECK(![t viewAtColumn:0 row:1 makeIfNecessary:NO]);
    l.names[1] = @"back";
    [t reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:1] columnIndexes:[NSIndexSet indexSetWithIndex:0]];
    CHECK([((NSTableCellView *)[t viewAtColumn:0 row:1 makeIfNecessary:NO]).textField.stringValue isEqualToString:@"back"]);

    /* typing finds a row that has no views yet */
    l.names[700] = @"zebra";
    [w makeFirstResponder:t];
    press(6, @"z");
    CHECK(t.selectedRow == 700);

    /* fewer rows after a reload: no selection beyond them */
    [t selectRowIndexes:[NSIndexSet indexSetWithIndex:999] byExtendingSelection:NO];
    l.names = numbered(2);
    [t reloadData];
    [w display];
    CHECK(t.numberOfRows == 2 && t.selectedRow == -1 && ![t rowViewAtRow:2 makeIfNecessary:YES]);
}

static void test_outline(void) {
    Files *f = [Files new];
    f.tree = [@{@"/" : @[ @"a", @"b" ], @"a" : @[ @"a1", @"a2" ]} mutableCopy];
    NSOutlineView *o = (NSOutlineView *)show([NSOutlineView class], f, NULL);
    CHECK(o.numberOfRows == 2 && drawn(o, 0));
    NSRect triangle = [o frameOfOutlineCellAtRow:0];
    CHECK(!NSIsEmptyRect(triangle) && NSIsEmptyRect([o frameOfOutlineCellAtRow:1]));
    [o selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
    click(o, NSMakePoint(NSMidX(triangle), NSMidY(triangle)), 0, 1);
    CHECK([o isItemExpanded:@"a"] && o.numberOfRows == 4 && f.expanded == 1);
    CHECK(o.selectedRow == 3 && [[o itemAtRow:3] isEqual:@"b"]);    /* still b */
    CHECK([o levelForRow:1] == 1 && [[o parentForItem:@"a2"] isEqual:@"a"] && [o childIndexForItem:@"a2"] == 1);
    CHECK([o frameOfCellAtColumn:0 row:1].origin.x > [o frameOfCellAtColumn:0 row:0].origin.x);
    [w makeFirstResponder:o];
    [o selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
    press(123, @"\uF702");
    CHECK(o.selectedRow == 0);              /* left goes to the parent */
    press(123, @"\uF702");
    CHECK(![o isItemExpanded:@"a"] && o.numberOfRows == 2);     /* and then closes it */
    f.tree[@"/"] = @[ @"a", @"b", @"c" ];
    [o reloadItem:nil reloadChildren:YES];
    CHECK(o.numberOfRows == 3);
}

/* A template image on a chosen row is as white as the text beside it. */
static void test_images(void) {
    NSImage *black = [[NSImage alloc] initWithSize:NSMakeSize(10, 10)];
    [black lockFocus];
    [NSColor.blackColor setFill];
    NSRectFill(NSMakeRect(0, 0, 10, 10));
    [black unlockFocus];
    black.template = YES;
    NSTableRowView *row = [[NSTableRowView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
    NSTableCellView *cell = [[NSTableCellView alloc] initWithFrame:row.bounds];
    NSImageView *image = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    image.image = black;
    [cell addSubview:image];
    [row addSubview:cell];
    for (NSColor *tint in @[ NSColor.controlAccentColor, NSColor.labelColor, NSColor.redColor ]) {
        image.contentTintColor = tint;
        CGFloat green[2];
        for (int chosen = 0; chosen < 2; chosen++) {
            row.emphasized = row.selected = chosen;
            NSBitmapImageRep *drawn = [image bitmapImageRepForCachingDisplayInRect:image.bounds];
            [image cacheDisplayInRect:image.bounds toBitmapImageRep:drawn];
            green[chosen] = [drawn colorAtX:5 y:5].greenComponent;
        }
        CHECK(green[0] < 0.6);
        CHECK(tint == NSColor.redColor ? green[1] < 0.6 : green[1] > 0.95);     /* a colour of its own stays */
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 300) styleMask:NSWindowStyleMaskTitled
                                          backing:NSBackingStoreBuffered defer:NO];
        [w makeKeyAndOrderFront:nil];
        test_cells();
        test_views();
        test_outline();
        test_images();
        printf("tables ok\n");
    }
    return 0;
}
