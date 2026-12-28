/* Bindings both ways between a model and controls, and tables on array and
 * tree controllers. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSUserDefaultsController (Shared)
+ (NSUserDefaultsController *)sharedUserDefaultsController;
- (id)values;
@end
@interface Track : NSObject
@property (copy) NSString *name;
@property int gain;
@property BOOL on, locked;
@property (strong) NSMutableArray<Track *> *children;
@end
@implementation Track
+ (Track *)named:(NSString *)n {
    Track *t = [self new];
    t.name = n;
    t.children = [NSMutableArray array];
    return t;
}
@end
@interface Album : NSObject
@property (strong) NSArray *tracks;
@end
@implementation Album
@end
@interface Upper : NSObject
@end
@implementation Upper
+ (BOOL)allowsReverseTransformation { return YES; }
- (id)transformedValue:(id)v { return [v uppercaseString]; }
- (id)reverseTransformedValue:(id)v { return [v lowercaseString]; }
@end

static void test_controls(void) {
    Track *t = [Track named:@"one"];
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    [w makeKeyAndOrderFront:nil];
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    [w.contentView addSubview:f];
    [f bind:@"value" toObject:t withKeyPath:@"name" options:@{@"NSValueTransformerName" : @"Upper"}];
    CHECK([f.stringValue isEqualToString:@"ONE"]);
    t.name = @"two";
    CHECK([f.stringValue isEqualToString:@"TWO"]);
    [w makeFirstResponder:f];
    [(NSTextView *)f.currentEditor insertText:@"THREE" replacementRange:NSMakeRange(NSNotFound, 0)];
    CHECK([t.name isEqualToString:@"two"]);
    [w makeFirstResponder:nil];
    CHECK([t.name isEqualToString:@"three"]);

    NSButton *b = [NSButton checkboxWithTitle:@"On" target:nil action:NULL];
    [b bind:@"value" toObject:t withKeyPath:@"on" options:nil];
    [b performClick:nil];
    CHECK(t.on);
    t.on = NO;
    CHECK(b.state == NSControlStateValueOff);
    [b bind:@"enabled" toObject:t withKeyPath:@"on" options:nil];
    [b bind:@"enabled2" toObject:t withKeyPath:@"locked" options:@{@"NSValueTransformerName" : @"NSNegateBoolean"}];
    CHECK(!b.isEnabled);
    t.on = YES;
    CHECK(b.isEnabled);
    t.locked = YES;
    CHECK(!b.isEnabled);
    [b unbind:@"enabled2"];
    CHECK(![b infoForBinding:@"enabled2"] && [[b infoForBinding:@"value"][@"NSObservedKeyPath"] isEqual:@"on"]);

    Album *a = [Album new];
    a.tracks = @[ @"x", @"y" ];
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 22) pullsDown:NO];
    [p bind:@"content" toObject:a withKeyPath:@"tracks" options:nil];
    [p bind:@"selectedIndex" toObject:t withKeyPath:@"gain" options:nil];
    CHECK(p.numberOfItems == 2 && p.indexOfSelectedItem == 0);
    t.gain = 1;
    CHECK([p.titleOfSelectedItem isEqualToString:@"y"]);
    a.tracks = @[ @"x", @"y", @"z" ];
    CHECK(p.numberOfItems == 3 && p.indexOfSelectedItem == 1);

    /* the defaults, changed on either side */
    NSButton *d = [NSButton checkboxWithTitle:@"D" target:nil action:NULL];
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    [u removeObjectForKey:@"BNBound"];
    [d bind:@"value" toObject:[NSUserDefaultsController sharedUserDefaultsController] withKeyPath:@"values.BNBound" options:nil];
    [d performClick:nil];
    CHECK([u boolForKey:@"BNBound"]);
    [u setBool:NO forKey:@"BNBound"];
    CHECK(d.state == NSControlStateValueOff);
    [u removeObjectForKey:@"BNBound"];
}

static NSTableView *table(Class c) {
    NSTableView *t = [[c alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    [t addTableColumn:[[NSTableColumn alloc] initWithIdentifier:@"name"]];
    return t;
}

static void test_array(void) {
    Album *a = [Album new];
    a.tracks = @[ [Track named:@"b"], [Track named:@"a"] ];
    NSArrayController *c = [[NSArrayController alloc] initWithContent:nil];
    [c bind:@"contentArray" toObject:a withKeyPath:@"tracks" options:nil];
    CHECK([c.arrangedObjects count] == 2 && c.selectionIndex == 0);
    NSTableView *t = table([NSTableView class]);
    [t.tableColumns[0] bind:@"value" toObject:c withKeyPath:@"arrangedObjects.name" options:nil];
    [t bind:@"content" toObject:c withKeyPath:@"arrangedObjects" options:nil];
    [t bind:@"selectionIndexes" toObject:c withKeyPath:@"selectionIndexes" options:nil];
    NSTextField *f = [NSTextField labelWithString:@""];
    [f bind:@"value" toObject:c withKeyPath:@"selection.name" options:nil];
    CHECK(t.numberOfRows == 2 && t.selectedRow == 0 && [f.stringValue isEqualToString:@"b"]);
    CHECK([[t preparedCellAtColumn:0 row:1].stringValue isEqualToString:@"a"]);
    [t selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
    CHECK(c.selectionIndex == 1 && [f.stringValue isEqualToString:@"a"]);
    ((Track *)a.tracks[1]).name = @"renamed";
    CHECK([f.stringValue isEqualToString:@"renamed"]);
    [c addObject:[Track named:@"c"]];
    CHECK(a.tracks.count == 3 && t.numberOfRows == 3 && t.selectedRow == 2 && [f.stringValue isEqualToString:@"c"]);
    [c remove:nil];
    CHECK(a.tracks.count == 2 && t.numberOfRows == 2 && c.selectionIndex == 1);
    a.tracks = @[];
    CHECK(t.numberOfRows == 0 && t.selectedRow == -1 && f.stringValue.length == 0);
}

static void test_tree(void) {
    Album *a = [Album new];
    Track *top = [Track named:@"top"], *in = [Track named:@"in"];
    [top.children addObject:in];
    a.tracks = @[ top, [Track named:@"other"] ];
    NSTreeController *c = [[NSTreeController alloc] initWithContent:nil];
    c.childrenKeyPath = @"children";
    [c bind:@"contentArray" toObject:a withKeyPath:@"tracks" options:nil];
    NSOutlineView *o = (NSOutlineView *)table([NSOutlineView class]);
    [o bind:@"content" toObject:c withKeyPath:@"arrangedObjects" options:nil];
    [o bind:@"selectionIndexPaths" toObject:c withKeyPath:@"selectionIndexPaths" options:nil];
    CHECK(o.numberOfRows == 2 && o.selectedRow == 0 && [c.selectedObjects isEqual:@[ top ]]);
    [o expandItem:[o itemAtRow:0]];
    CHECK(o.numberOfRows == 3 && [[o itemAtRow:1] representedObject] == in);
    [o selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
    CHECK([c.selectedObjects isEqual:@[ in ]]);
    Track *new = [Track named:@"new"];
    NSUInteger at[] = {0, 1};
    [c insertObject:new atArrangedObjectIndexPath:[NSIndexPath indexPathWithIndexes:at length:2]];
    CHECK(top.children.count == 2 && top.children[1] == new && o.numberOfRows == 4 && [c.selectedObjects isEqual:@[ new ]]);
    CHECK(o.selectedRow == 2);
    [c remove:nil];
    CHECK(top.children.count == 1 && o.numberOfRows == 3);
    [c moveNode:[o itemAtRow:1] toIndexPath:[NSIndexPath indexPathWithIndex:0]];
    CHECK(top.children.count == 0 && a.tracks.count == 3 && a.tracks[0] == in);
}

/* Cells made from views: with the content bound to the table, each view's
 * object is the row's, whatever its column is bound to. */
@interface Views : NSObject
@end
@implementation Views
- (NSView *)tableView:(NSTableView *)t viewForTableColumn:(NSTableColumn *)c row:(NSInteger)r {
    NSTableCellView *v = [[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, 50, 18)];
    NSTextField *f = [NSTextField labelWithString:@""];
    [v addSubview:f];
    v.textField = f;
    [v.textField bind:@"value" toObject:v withKeyPath:@"objectValue.gain" options:nil];
    return v;
}
@end
static void test_view_cells(void) {
    Track *one = [Track named:@"one"];
    one.gain = 7;
    NSArrayController *c = [[NSArrayController alloc] initWithContent:@[ one ]];
    NSTableView *t = table([NSTableView class]);
    static Views *d;
    d = [Views new];
    t.delegate = (id)d;
    [t.tableColumns[0] bind:@"value" toObject:c withKeyPath:@"arrangedObjects.gain" options:nil];
    [t bind:@"content" toObject:c withKeyPath:@"arrangedObjects" options:nil];
    NSTableCellView *v = (NSTableCellView *)[t viewAtColumn:0 row:0 makeIfNecessary:YES];
    CHECK(v.objectValue == one && [v.textField.stringValue isEqualToString:@"7"]);
    one.gain = 8;
    CHECK([v.textField.stringValue isEqualToString:@"8"]);

    NSPathControl *p = [[NSPathControl alloc] initWithFrame:NSMakeRect(0, 0, 200, 20)];
    p.URL = [NSURL fileURLWithPath:@"/usr/lib"];
    CHECK(p.pathItems.count == 2 && [p.pathItems[1].title isEqualToString:@"lib"] && [p.pathItems[0].URL.path isEqualToString:@"/usr"]);
}

/* A nib may bind a control's cell instead of the control. */
static void test_cells(void) {
    Track *one = [Track named:@"one"];
    one.gain = 1;
    NSButton *b = [NSButton checkboxWithTitle:@"on" target:nil action:NULL];
    [b.cell bind:@"value" toObject:one withKeyPath:@"gain" options:nil];
    CHECK(b.state == NSControlStateValueOn && [b.cell infoForBinding:@"value"]);
    [b performClick:nil];
    CHECK(one.gain == 0);
    NSCell *alone = [[NSTextFieldCell alloc] initTextCell:@""];
    [alone bind:@"value" toObject:one withKeyPath:@"name" options:nil];
    one.name = @"two";
    CHECK([alone.stringValue isEqualToString:@"two"]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_cells();
        test_controls();
        test_array();
        test_tree();
        test_view_cells();
        printf("bindings ok\n");
    }
    return 0;
}
