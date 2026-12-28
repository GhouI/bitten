/* A scroll view under a title bar keeps its content below it; the cells of a
 * source list keep inside the shape that marks a chosen row. */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Rows : NSObject
@end
@implementation Rows
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return 2; }
@end

static CGFloat top_inset(NSWindowStyleMask style, CGFloat below, BOOL adjusts) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:style backing:NSBackingStoreBuffered defer:NO];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, NSHeight(w.contentView.bounds) - below)];
    scroll.automaticallyAdjustsContentInsets = adjusts;
    [w.contentView addSubview:scroll];
    CHECK(fabs(NSMaxY(scroll.contentView.frame) - (scroll.frame.size.height - scroll.contentInsets.top)) < 0.01);
    return scroll.contentInsets.top;
}
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        const NSWindowStyleMask full = NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView;
        CHECK(top_inset(full, 0, YES) == 28);
        CHECK(top_inset(full, 10, YES) == 18);
        CHECK(top_inset(full, 50, YES) == 0);
        CHECK(top_inset(full, 0, NO) == 0);
        CHECK(top_inset(NSWindowStyleMaskTitled, 0, YES) == 0);

        NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"a"];
        column.width = 200;
        [table addTableColumn:column];
        Rows *rows = [Rows new];
        table.dataSource = (id)rows;
        [table reloadData];
        CHECK([table frameOfCellAtColumn:0 row:0].origin.x < 8);
        table.style = NSTableViewStyleSourceList;
        NSRect cell = [table frameOfCellAtColumn:0 row:0], row = [table rectOfRow:0];
        CHECK(cell.origin.x >= 8 && NSMaxX(cell) <= NSMaxX(row) - 8);
        printf("scroll insets ok\n");
    }
    return 0;
}
