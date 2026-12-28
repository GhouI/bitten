// NSMatrix: its grid, radio and check box cells, clicks, bindings.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Model : NSObject
@property NSInteger choice;
@property int actions;
@end
@implementation Model
- (void)picked:(NSMatrix *)sender { self.actions++; }
@end

static NSWindow *window;
static void click(NSMatrix *m, NSInteger row, NSInteger column) {
    NSRect r = [m cellFrameAtRow:row column:column];
    NSPoint p = [m convertPoint:NSMakePoint(NSMidX(r), NSMidY(r)) toView:nil];
    for (int up = 0; up < 2; up++)
        [window sendEvent:[NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown location:p
                                        modifierFlags:0 timestamp:1 windowNumber:window.windowNumber context:nil
                                          eventNumber:0 clickCount:1 pressure:1]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200) styleMask:NSWindowStyleMaskTitled
                                               backing:NSBackingStoreBuffered defer:NO];
        NSButtonCell *radio = [NSButtonCell new];
        [radio setButtonType:NSButtonTypeRadio];
        radio.title = @"Choice";
        NSMatrix *m = [[NSMatrix alloc] initWithFrame:NSMakeRect(20, 20, 200, 58) mode:NSRadioModeMatrix prototype:radio
                                         numberOfRows:3 numberOfColumns:1];
        m.cellSize = NSMakeSize(200, 18);
        m.intercellSpacing = NSMakeSize(4, 2);
        [window.contentView addSubview:m];
        CHECK(m.numberOfRows == 3 && m.cells.count == 3 && m.cells[0] != m.cells[1] && [m.cells[2].title isEqual:@"Choice"]);
        CHECK(NSEqualRects([m cellFrameAtRow:2 column:0], NSMakeRect(0, 40, 200, 18)) && NSEqualSizes(m.fittingSize, NSMakeSize(200, 58)));
        CHECK(m.selectedRow == 0 && m.cells[0].state == NSControlStateValueOn);
        for (NSInteger i = 0; i < 3; i++) m.cells[(NSUInteger)i].tag = 10 + i;

        m.cells[1].state = NSControlStateValueOn;
        [m selectCellAtRow:2 column:0];
        CHECK(m.cells[2].state && !m.cells[1].state && !m.cells[0].state);
        [m selectCellAtRow:0 column:0];

        /* one is on at a time, and the model hears which before the action goes out */
        Model *model = [Model new];
        model.choice = 12;
        m.target = model;
        m.action = @selector(picked:);
        [m bind:@"selectedTag" toObject:model withKeyPath:@"choice" options:nil];
        CHECK(m.selectedRow == 2 && m.selectedTag == 12 && m.cells[0].state == NSControlStateValueOff);
        click(m, 1, 0);
        CHECK(model.choice == 11 && model.actions == 1 && m.selectedCell == m.cells[1] && m.cells[2].state == NSControlStateValueOff);
        click(m, 1, 0);
        CHECK(m.selectedRow == 1 && m.cells[1].state == NSControlStateValueOn);
        [m deselectAllCells];
        CHECK(m.selectedRow == 1);
        m.enabled = NO;
        click(m, 0, 0);
        CHECK(m.selectedRow == 1 && !m.cells[0].isEnabled);

        /* check boxes are each their own */
        NSButtonCell *box = [NSButtonCell new];
        [box setButtonType:NSButtonTypeSwitch];
        NSMatrix *boxes = [[NSMatrix alloc] initWithFrame:NSMakeRect(20, 100, 200, 40) mode:NSHighlightModeMatrix prototype:box
                                             numberOfRows:2 numberOfColumns:2];
        boxes.cellSize = NSMakeSize(90, 18);
        [window.contentView addSubview:boxes];
        click(boxes, 0, 1);
        click(boxes, 1, 0);
        CHECK([boxes cellAtRow:0 column:1].state && [boxes cellAtRow:1 column:0].state && ![boxes cellAtRow:0 column:0].state);
        click(boxes, 1, 0);
        CHECK(![boxes cellAtRow:1 column:0].state && [boxes cellAtRow:0 column:1].state);

        /* rows and columns come and go around the cells that stay */
        NSCell *kept = [boxes cellAtRow:0 column:1];
        [boxes insertRow:0];
        [boxes insertColumn:1];
        NSInteger row, column;
        CHECK([boxes getRow:&row column:&column ofCell:kept] && row == 1 && column == 2 && boxes.cells.count == 9);
        [boxes removeColumn:0];
        [boxes removeRow:0];
        CHECK([boxes cellAtRow:0 column:1] == kept && boxes.cells.count == 4);
        [boxes renewRows:3 columns:3];
        CHECK([boxes cellAtRow:0 column:1] == kept && boxes.cells.count == 9 && ![boxes cellAtRow:3 column:0]);
        [boxes renewRows:0 columns:0];
        CHECK(!boxes.cells.count && !boxes.numberOfColumns && ![boxes getRow:NULL column:NULL forPoint:NSZeroPoint]);
        puts("matrix ok");
    }
    return 0;
}
