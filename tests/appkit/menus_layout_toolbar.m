/* Variable bindings, toolbar possibleLabels, attributed menu item titles,
 * responder/application menu connection, and table drag operation masks. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface PossibleLabelsToolbarDelegate : NSObject <NSToolbarDelegate>
@property (strong) NSToolbarItem *item;
@end
@implementation PossibleLabelsToolbarDelegate
- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    (void)toolbar;
    return @[ @"queue" ];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)ident
    willBeInsertedIntoToolbar:(BOOL)flag {
    (void)toolbar; (void)ident; (void)flag;
    return self.item;
}
@end

static void test_variable_bindings(void) {
    NSView *left = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 30, 20)];
    NSView *right = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 30, 20)];
    NSDictionary *bindings = NSDictionaryOfVariableBindings(left,   right);
    CHECK(bindings.count == 2 && bindings[@"left"] == left && bindings[@"right"] == right);
    CHECK([_NSDictionaryOfVariableBindings(@" \t\n ", nil) count] == 0);
    CHECK([_NSDictionaryOfVariableBindings(@"", nil) count] == 0);

    /* Nil sentinel early termination stops cleanly without reading past nil. */
    NSDictionary *partial = _NSDictionaryOfVariableBindings(@"first, second", left, nil);
    CHECK(partial.count == 1 && partial[@"first"] == left && partial[@"second"] == nil);

    /* Extra trailing/empty comma pieces are skipped cleanly. */
    NSDictionary *trimmed = _NSDictionaryOfVariableBindings(@"  a ,\n\t , b , ", left, right, nil);
    CHECK(trimmed.count == 2 && trimmed[@"a"] == left && trimmed[@"b"] == right);
}

static void test_toolbar_possible_labels(void) {
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:@"queue"];
    CHECK(item.possibleLabels.count == 0);

    NSMutableSet<NSString *> *input = [NSMutableSet set];
    [input addObject:@"Queue"];
    [input addObject:@"Show the entire queue list"];
    item.possibleLabels = input;
    [input removeAllObjects];
    CHECK(item.possibleLabels.count == 2);

    NSToolbarItem *copy = [item copy];
    CHECK([copy.possibleLabels containsObject:@"Show the entire queue list"]);

    /* Layout reserves width for the longest possible label. */
    item.label = @"Q";
    PossibleLabelsToolbarDelegate *del = [PossibleLabelsToolbarDelegate new];
    del.item = item;
    NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"PossibleLabelsTB"];
    tb.delegate = del;
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 500, 200)
                                              styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:YES];
    w.toolbar = tb;
    NSView *tbView = [w valueForKey:@"_bn_toolbarView"];
    if (tbView) {
        tbView.frame = NSMakeRect(0, 0, 500, 38);
        [tbView layout];
        CHECK(tbView.subviews.count == 1 && tbView.subviews[0].frame.size.width > 100);
    }
    [w close];
}

static void test_attributed_menu_item(void) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"Plain" action:NULL keyEquivalent:@""];
    CHECK(item.attributedTitle == nil);

    NSFont *font = [NSFont boldSystemFontOfSize:20];
    NSMutableAttributedString *styled = [[NSMutableAttributedString alloc] initWithString:@"Styled Menu Item"
                                                                               attributes:@{NSFontAttributeName : font}];
    item.attributedTitle = styled;
    [styled replaceCharactersInRange:NSMakeRange(0, styled.length) withString:@"Mutated"];
    CHECK([item.attributedTitle.string isEqualToString:@"Styled Menu Item"]);
    CHECK([item.title isEqualToString:@"Plain"]);
    CHECK([[item.attributedTitle attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] isEqual:font]);

    /* Copy preserves attributedTitle and plain title independently. */
    NSMenuItem *copied = [item copy];
    CHECK([copied.title isEqualToString:@"Plain"]);
    CHECK([copied.attributedTitle.string isEqualToString:@"Styled Menu Item"]);

    /* Menu sizing accounts for attributed title width & height. */
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Styled"];
    [menu addItem:item];
    NSSize styledSize = menu.size;
    item.attributedTitle = nil;
    CHECK(item.attributedTitle == nil && [item.title isEqualToString:@"Plain"]);
    NSSize plainSize = menu.size;
    CHECK(styledSize.width > plainSize.width);
}

static void test_responder_and_application_menu(void) {
    NSMenu *context = [[NSMenu alloc] initWithTitle:@"Context"];
    NSResponder *responder = [NSResponder new];
    CHECK(responder.menu == nil);
    responder.menu = context;
    CHECK(responder.menu == context);

    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 40, 40)];
    view.menu = context;
    CHECK(view.menu == context && [view menuForEvent:nil] == context);

    NSApplication *app = [NSApplication sharedApplication];
    NSMenu *savedMain = app.mainMenu;
    app.menu = context;
    CHECK(app.mainMenu == context);

    NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@"Main"];
    app.mainMenu = mainMenu;
    CHECK(app.menu == mainMenu && responder.menu == context);

    app.menu = nil;
    CHECK(app.mainMenu == nil);
    app.mainMenu = savedMain;
}

static void test_table_drag_mask(void) {
    NSOutlineView *view = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 50, 50)];
    NSDraggingSession *session = [NSDraggingSession new];
    /* AppKit defaults: local = Every, outside = None. */
    CHECK([view draggingSourceOperationMaskForLocal:YES] == NSDragOperationEvery);
    CHECK([view draggingSourceOperationMaskForLocal:NO] == NSDragOperationNone);
    CHECK([view draggingSession:session sourceOperationMaskForDraggingContext:NSDraggingContextWithinApplication] == NSDragOperationEvery);
    CHECK([view draggingSession:session sourceOperationMaskForDraggingContext:NSDraggingContextOutsideApplication] == NSDragOperationNone);

    [view setDraggingSourceOperationMask:NSDragOperationCopy forLocal:NO];
    [view setDraggingSourceOperationMask:NSDragOperationMove forLocal:YES];
    CHECK([view draggingSourceOperationMaskForLocal:NO] == NSDragOperationCopy);
    CHECK([view draggingSourceOperationMaskForLocal:YES] == NSDragOperationMove);
    CHECK([view draggingSession:session sourceOperationMaskForDraggingContext:NSDraggingContextOutsideApplication] == NSDragOperationCopy);
    CHECK([view draggingSession:session sourceOperationMaskForDraggingContext:NSDraggingContextWithinApplication] == NSDragOperationMove);

    /* Explicit NSDragOperationNone overrides default without affecting remote mask. */
    [view setDraggingSourceOperationMask:NSDragOperationNone forLocal:YES];
    CHECK([view draggingSourceOperationMaskForLocal:YES] == NSDragOperationNone);
    CHECK([view draggingSession:session sourceOperationMaskForDraggingContext:NSDraggingContextWithinApplication] == NSDragOperationNone);
    CHECK([view draggingSourceOperationMaskForLocal:NO] == NSDragOperationCopy);
}

/* An item whose validation asks for a redraw is validated when it is shown,
 * not again by the drawing that follows. */
@interface RedrawingItem : NSToolbarItem
@property int validations;
@property BOOL off;
@end
@implementation RedrawingItem
- (void)validate {
    self.validations++;
    self.view.needsDisplay = YES;
    self.enabled = !self.off;
}
@end
@interface RedrawingToolbar : NSObject <NSToolbarDelegate>
@property (strong) RedrawingItem *item;
@end
@implementation RedrawingToolbar
- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar { return @[ @"redraws" ]; }
- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar { return @[ @"redraws" ]; }
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)ident
    willBeInsertedIntoToolbar:(BOOL)flag {
    self.item = [[RedrawingItem alloc] initWithItemIdentifier:ident];
    self.item.view = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 40, 24)];
    return self.item;
}
@end
static void test_toolbar_validation_settles(void) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView
                                                backing:NSBackingStoreBuffered defer:NO];
    RedrawingToolbar *d = [RedrawingToolbar new];
    NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier:@"settles"];
    tb.delegate = d;
    w.toolbar = tb;
    [w makeKeyAndOrderFront:nil];
    __block int turns = 0;
    for (int i = 0; i < 50; i++) dispatch_async(dispatch_get_main_queue(), ^{ turns++; });
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    CHECK(turns == 50 && d.item.validations >= 1 && d.item.validations < 10);

    /* A change no event brought about reaches the item when the app asks. */
    int before = d.item.validations;
    d.item.off = YES;
    [NSApp setWindowsNeedUpdate:YES];
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    CHECK(d.item.validations > before && d.item.validations < before + 10);
    CHECK(!d.item.isEnabled && !((NSButton *)d.item.view).isEnabled);

    /* Enabling a control redraws it, and only when that changes it. */
    NSButton *b = (NSButton *)d.item.view;
    b.needsDisplay = NO;
    b.enabled = NO;
    CHECK(!b.needsDisplay);
    b.enabled = YES;
    CHECK(b.needsDisplay);
    [w close];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_variable_bindings();
        test_toolbar_possible_labels();
        test_toolbar_validation_settles();
        test_attributed_menu_item();
        test_responder_and_application_menu();
        test_table_drag_mask();
        printf("menus_layout_toolbar ok\n");
    }
    return 0;
}
