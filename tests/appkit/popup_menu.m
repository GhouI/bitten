/* A click on a pop-up button opens its menu, and only a choice from it
 * selects an item and sends an action. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Target : NSObject
@property (copy) NSString *sound;
@property int sent, own, opened;
@property NSInteger index, stored;
@property id sender;
@end
@implementation Target
- (void)sent:(id)sender {
    _sent++;
    _sender = sender;
    if ([sender isKindOfClass:[NSPopUpButton class]]) _index = [sender indexOfSelectedItem];
}
- (void)own:(id)sender { _own++; _sender = sender; }
- (void)opened:(NSNotification *)n { _opened++; }
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return 2; }
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)row { return row == 1 ? @(_stored) : @0; }
- (void)tableView:(NSTableView *)t setObjectValue:(id)v forTableColumn:(NSTableColumn *)c row:(NSInteger)row {
    if (row == 1) _stored = [v integerValue];
    _sent++;
}
@end

static NSWindow *w;
static void click(NSView *v, NSPoint p) {
    p = [v convertPoint:p toView:nil];
    for (int up = 0; up < 2; up++)
        [w sendEvent:[NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown location:p modifierFlags:0
                                       timestamp:0 windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
}
/* The menu on screen, or nil. */
static NSWindow *menu(void) {
    for (NSWindow *m in NSApp.windows) if (m.level == NSPopUpMenuWindowLevel && m.visible) return m;
    return nil;
}
static void key(unichar c) {
    NSString *s = [NSString stringWithCharacters:&c length:1];
    NSWindow *m = menu();
    [m sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:m.windowNumber
                                   context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:0]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        w = [[NSWindow alloc] initWithContentRect:NSMakeRect(200, 200, 300, 300) styleMask:NSWindowStyleMaskTitled
                                          backing:NSBackingStoreBuffered defer:NO];
        [w makeKeyAndOrderFront:nil];
        Target *t = [Target new];
        NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(20, 250, 120, 24) pullsDown:NO];
        [w.contentView addSubview:p];
        p.target = t;
        p.action = @selector(sent:);
        [[NSNotificationCenter defaultCenter] addObserver:t selector:@selector(opened:) name:NSPopUpButtonWillPopUpNotification object:p];

        [p addItemsWithTitles:@[ @"One", @"Two", @"Three" ]];
        click(p, NSMakePoint(60, 12));
        CHECK(menu() && t.opened == 1 && t.sent == 0 && p.indexOfSelectedItem == 0);
        key(0x1b);
        CHECK(!menu() && t.sent == 0 && p.indexOfSelectedItem == 0);
        click(p, NSMakePoint(60, 12));
        key(NSDownArrowFunctionKey); /* from the selected one */
        key('\r');
        CHECK(!menu() && t.sent == 1 && t.sender == p && t.index == 1 && [p.title isEqualToString:@"Two"]);
        CHECK([p itemAtIndex:1].state == NSControlStateValueOn && [p itemAtIndex:0].state == NSControlStateValueOff);

        /* an item's own action goes out instead of the button's */
        [p itemAtIndex:2].target = t;
        [p itemAtIndex:2].action = @selector(own:);
        [p performClick:nil];
        key(NSDownArrowFunctionKey);
        key('\r');
        CHECK(t.own == 1 && t.sent == 1 && t.sender == [p itemAtIndex:2] && p.indexOfSelectedItem == 2);

        /* off: nothing */
        p.enabled = NO;
        click(p, NSMakePoint(60, 12));
        [p performClick:nil];
        CHECK(!menu());

        /* bound to a value that is not in the list: blank, and a choice is written */
        NSPopUpButton *b = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(20, 200, 120, 24) pullsDown:NO];
        [w.contentView addSubview:b];
        [b addItemsWithTitles:@[ @"Basso", @"Tone" ]];
        t.sound = @"Gone";
        [b bind:@"selectedValue" toObject:t withKeyPath:@"sound" options:nil];
        CHECK(b.indexOfSelectedItem == -1);
        click(b, NSMakePoint(60, 12));
        CHECK(menu() && [t.sound isEqualToString:@"Gone"]);
        key(NSDownArrowFunctionKey);
        key(NSDownArrowFunctionKey);
        key('\r');
        CHECK([t.sound isEqualToString:@"Tone"] && b.indexOfSelectedItem == 1);

        /* a pull-down button's first item is its label: not in the menu, and it stays */
        NSPopUpButton *d = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(20, 150, 120, 24) pullsDown:YES];
        [w.contentView addSubview:d];
        [d addItemsWithTitles:@[ @"Label", @"First", @"Second" ]];
        d.target = t;
        d.action = @selector(sent:);
        click(d, NSMakePoint(60, 12));
        CHECK(NSMaxY(menu().frame) <= NSMinY([w convertRectToScreen:[d convertRect:d.bounds toView:nil]]) + 1);
        key(NSDownArrowFunctionKey);
        key('\r');
        CHECK(t.sent == 2 && t.index == 1 && [d.title isEqualToString:@"Label"] && [d.titleOfSelectedItem isEqualToString:@"First"]);

        /* in a table of cells, the row gets the choice when it is made */
        NSTableView *table = [[NSTableView alloc] initWithFrame:NSMakeRect(0, 0, 150, 100)];
        NSTableColumn *c = [[NSTableColumn alloc] initWithIdentifier:@"c"];
        NSPopUpButtonCell *cell = [[NSPopUpButtonCell alloc] initTextCell:@"" pullsDown:NO];
        [cell addItemsWithTitles:@[ @"x", @"y" ]];
        c.dataCell = cell;
        [table addTableColumn:c];
        table.dataSource = (id)t;
        [w.contentView addSubview:table];
        [table reloadData];
        NSRect row = [table frameOfCellAtColumn:0 row:1];
        click(table, NSMakePoint(NSMidX(row), NSMidY(row)));
        CHECK(menu() && t.sent == 2);
        key(NSDownArrowFunctionKey);
        key('\r');
        CHECK(t.sent == 3 && t.stored == 1);
    }
    return 0;
}
