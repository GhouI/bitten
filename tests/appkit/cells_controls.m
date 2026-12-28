/* Cells, pop-up button cells, text field bezel styles, cell layout direction,
 * and legacy accessibility attribute overrides. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface CustomPopUpButtonCell : NSPopUpButtonCell
@end
@implementation CustomPopUpButtonCell
@end

static void test_popup_button_cell(void) {
    CustomPopUpButtonCell *cell = [[CustomPopUpButtonCell alloc] initTextCell:@"Menu" pullsDown:YES];
    CHECK(cell.pullsDown);
    CHECK([cell isKindOfClass:[NSButtonCell class]]);
    CHECK(cell.indexOfSelectedItem == -1);

    [cell addItemsWithTitles:@[ @"Audio", @"Video" ]];
    [cell selectItemWithTitle:@"Video"];
    CHECK(cell.indexOfSelectedItem == 1);
    CHECK([cell.titleOfSelectedItem isEqualToString:@"Video"]);
    CHECK([cell.lastItem.title isEqualToString:@"Video"]);

    NSPopUpButton *button = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 22)];
    CHECK([button.cell isKindOfClass:[NSPopUpButtonCell class]]);
    button.cell = cell;
    CHECK(button.pullsDown == YES && button.menu == cell.menu);
    [button selectItemAtIndex:0];
    CHECK([cell.titleOfSelectedItem isEqualToString:@"Audio"]);
    [cell removeAllItems];
    CHECK(button.numberOfItems == 0 && button.indexOfSelectedItem == -1);

    /* Standard pop-up button: insertion/removal preserves selected item and syncs checkmarks/title. */
    NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 140, 24) pullsDown:NO];
    [popup addItemsWithTitles:@[ @"One", @"Two", @"Three" ]];
    CHECK(popup.indexOfSelectedItem == 0);
    CHECK([popup.title isEqualToString:@"One"]);
    CHECK([popup itemAtIndex:0].state == NSControlStateValueOn);

    [popup selectItemAtIndex:1];
    CHECK([popup.titleOfSelectedItem isEqualToString:@"Two"]);
    CHECK([popup itemAtIndex:0].state == NSControlStateValueOff);
    CHECK([popup itemAtIndex:1].state == NSControlStateValueOn);

    /* Inserting before selection shifts selectedIndex so "Two" remains selected. */
    [popup insertItemWithTitle:@"Zero" atIndex:0];
    CHECK(popup.indexOfSelectedItem == 2 && [popup.titleOfSelectedItem isEqualToString:@"Two"]);

    /* Removing before selection shifts selectedIndex back while keeping "Two" selected. */
    [popup removeItemAtIndex:0];
    CHECK(popup.indexOfSelectedItem == 1 && [popup.titleOfSelectedItem isEqualToString:@"Two"]);

    /* Removing the selected item moves selection to the neighbor. */
    [popup removeItemAtIndex:1];
    CHECK(popup.indexOfSelectedItem == 1 && [popup.titleOfSelectedItem isEqualToString:@"Three"]);

    /* Assigning a pre-populated menu selects an already-on item or index 0. */
    NSMenu *m = [[NSMenu alloc] initWithTitle:@"Choices"];
    NSMenuItem *mi0 = [m addItemWithTitle:@"Alpha" action:NULL keyEquivalent:@""];
    NSMenuItem *mi1 = [m addItemWithTitle:@"Beta" action:NULL keyEquivalent:@""];
    mi0.tag = 10;
    mi1.tag = 20;
    mi1.state = NSControlStateValueOn;
    NSPopUpButton *fromMenu = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 24)];
    fromMenu.menu = m;
    CHECK(fromMenu.indexOfSelectedItem == 1 && fromMenu.selectedTag == 20);
    CHECK([fromMenu selectItemWithTag:10] && fromMenu.indexOfSelectedItem == 0);

    /* Copy and NSCoding round-trip on NSPopUpButtonCell. */
    NSPopUpButtonCell *origCell = (NSPopUpButtonCell *)fromMenu.cell;
    origCell.preferredEdge = NSRectEdgeMinY;
    NSPopUpButtonCell *copied = [origCell copy];
    CHECK(copied != origCell && copied.numberOfItems == 2 && copied.indexOfSelectedItem == 0);
    CHECK([copied.titleOfSelectedItem isEqualToString:@"Alpha"]);
    [copied selectItemAtIndex:1];
    CHECK(origCell.indexOfSelectedItem == 0 && copied.indexOfSelectedItem == 1);

    NSError *err = nil;
    NSData *archived = [NSKeyedArchiver archivedDataWithRootObject:copied requiringSecureCoding:NO error:&err];
    CHECK(archived != nil && err == nil);
    NSPopUpButtonCell *restored = [NSKeyedUnarchiver unarchiveTopLevelObjectWithData:archived error:&err];
    CHECK([restored isKindOfClass:[NSPopUpButtonCell class]] && err == nil);
    CHECK(restored.numberOfItems == 2 && restored.indexOfSelectedItem == 1);
    CHECK([restored.titleOfSelectedItem isEqualToString:@"Beta"] && restored.preferredEdge == NSRectEdgeMinY);
}

static void test_text_field_bezel(void) {
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 28)];
    NSTextFieldCell *cell = (NSTextFieldCell *)field.cell;
    CHECK(cell.bezelStyle == NSTextFieldSquareBezel);
    CHECK(field.isBezeled && cell.isBezeled && !cell.isBordered);

    cell.bezelStyle = NSTextFieldRoundedBezel;
    CHECK(cell.bezelStyle == NSTextFieldRoundedBezel && field.bezelStyle == NSTextFieldRoundedBezel);

    NSTextFieldCell *copy = [cell copy];
    CHECK(copy != cell && copy.isBezeled && copy.bezelStyle == NSTextFieldRoundedBezel);

    /* Bidirectional sync: changing field updates cell as well. */
    field.bezelStyle = NSTextFieldSquareBezel;
    CHECK(cell.bezelStyle == NSTextFieldSquareBezel && copy.bezelStyle == NSTextFieldRoundedBezel);

    /* Mutual exclusivity between bezeled and bordered syncs both ways. */
    cell.bordered = YES;
    CHECK(cell.isBordered && !cell.isBezeled && field.isBordered && !field.isBezeled);
    field.bezeled = YES;
    CHECK(field.isBezeled && !field.isBordered && cell.isBezeled && !cell.isBordered);

    /* Rounded bezel renders ink into a bitmap context for both cell and field. */
    cell.bezelStyle = NSTextFieldRoundedBezel;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, 100, 28, 8, 400, rgb,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(rgb);
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    CGContextFillRect(ctx, CGRectMake(0, 0, 100, 28));
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO]];
    [cell drawWithFrame:NSMakeRect(0, 0, 100, 28) inView:field];
    const uint8_t *px = CGBitmapContextGetData(ctx);
    int stroked = 0;
    for (int i = 0; i < 100 * 28; i++) stroked += (px[i * 4] < 0xf0);
    CHECK(stroked > 20);
    CGContextRelease(ctx);

    /* NSCoding round-trip preserves bezelStyle. */
    NSError *err = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:cell requiringSecureCoding:NO error:&err];
    CHECK(data != nil && err == nil);
    NSTextFieldCell *decoded = [NSKeyedUnarchiver unarchiveTopLevelObjectWithData:data error:&err];
    CHECK([decoded isKindOfClass:[NSTextFieldCell class]] && decoded.bezelStyle == NSTextFieldRoundedBezel);
}

static void test_cell_layout_direction(void) {
    NSCell *cell = [[NSCell alloc] initTextCell:@"sample"];
    CHECK(cell.userInterfaceLayoutDirection == NSUserInterfaceLayoutDirectionLeftToRight);
    CHECK(cell.userInterfaceLayoutDirection == NSApp.userInterfaceLayoutDirection);

    cell.userInterfaceLayoutDirection = NSUserInterfaceLayoutDirectionRightToLeft;
    NSCell *copy = [cell copy];
    CHECK(copy.userInterfaceLayoutDirection == NSUserInterfaceLayoutDirectionRightToLeft);

    cell.userInterfaceLayoutDirection = NSUserInterfaceLayoutDirectionLeftToRight;
    CHECK(cell.userInterfaceLayoutDirection == NSUserInterfaceLayoutDirectionLeftToRight);
    CHECK(copy.userInterfaceLayoutDirection == NSUserInterfaceLayoutDirectionRightToLeft);

    /* NSCoding round-trip preserves explicit layout direction. */
    NSError *err = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:copy requiringSecureCoding:NO error:&err];
    CHECK(data != nil && err == nil);
    NSCell *decoded = [NSKeyedUnarchiver unarchiveTopLevelObjectWithData:data error:&err];
    CHECK([decoded isKindOfClass:[NSCell class]]);
    CHECK(decoded.userInterfaceLayoutDirection == NSUserInterfaceLayoutDirectionRightToLeft);
}

static void test_accessibility_overrides(void) {
    NSButtonCell *first = [[NSButtonCell alloc] initTextCell:@"Play"];
    NSButtonCell *second = [[NSButtonCell alloc] initTextCell:@"Pause"];
    first.accessibilityTitle = @"Standard title";
    CHECK([[first accessibilityAttributeValue:@"AXTitle"] isEqual:@"Standard title"]);

    /* Override takes precedence without mutating modern property storage. */
    CHECK([first accessibilitySetOverrideValue:@"Alternate title" forAttribute:@"AXTitle"]);
    CHECK([first accessibilitySetOverrideValue:@42 forAttribute:@"AXCustom"]);
    CHECK([[first accessibilityAttributeValue:@"AXTitle"] isEqual:@"Alternate title"]);
    CHECK([[first accessibilityAttributeValue:@"AXCustom"] isEqual:@42]);
    CHECK([second accessibilityAttributeValue:@"AXTitle"] == nil);
    CHECK([first.accessibilityTitle isEqual:@"Standard title"]);
    CHECK([[first accessibilityAttributeNames] containsObject:@"AXCustom"]);

    /* Setting nil removes override and restores standard property fallback. */
    CHECK([first accessibilitySetOverrideValue:nil forAttribute:@"AXTitle"]);
    CHECK([[first accessibilityAttributeValue:@"AXTitle"] isEqual:@"Standard title"]);
    CHECK([first accessibilitySetOverrideValue:nil forAttribute:@"AXCustom"]);
    CHECK([first accessibilityAttributeValue:@"AXCustom"] == nil);

    /* Validation: empty attribute and NSSegmentedCell are rejected. */
    CHECK(![first accessibilitySetOverrideValue:@"bad" forAttribute:@""]);
    CHECK(![[[NSSegmentedCell alloc] init] accessibilitySetOverrideValue:@1 forAttribute:@"AXValue"]);

    /* Also works on NSView/NSObject instances. */
    NSView *v = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 20, 20)];
    v.accessibilityLabel = @"Default desc";
    CHECK([[v accessibilityAttributeValue:@"AXDescription"] isEqual:@"Default desc"]);
    CHECK([v accessibilitySetOverrideValue:@"Custom desc" forAttribute:@"AXDescription"]);
    CHECK([[v accessibilityAttributeValue:@"AXDescription"] isEqual:@"Custom desc"]);
    CHECK([v accessibilitySetOverrideValue:nil forAttribute:@"AXDescription"]);
    CHECK([[v accessibilityAttributeValue:@"AXDescription"] isEqual:@"Default desc"]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_popup_button_cell();
        test_text_field_bezel();
        test_cell_layout_direction();
        test_accessibility_overrides();
        printf("cells_controls ok\n");
    }
    return 0;
}
