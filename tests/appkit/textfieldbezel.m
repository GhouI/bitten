#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 28)];
        NSTextFieldCell *cell = (NSTextFieldCell *)field.cell;
        CHECK(cell.bezelStyle == NSTextFieldSquareBezel);
        cell.bezeled = YES;
        cell.bezelStyle = NSTextFieldRoundedBezel;
        CHECK(cell.bezelStyle == NSTextFieldRoundedBezel);
        CHECK(field.bezelStyle == NSTextFieldRoundedBezel);
        NSTextFieldCell *copy = [cell copy];
        CHECK(copy != cell && copy.bezeled && copy.bezelStyle == cell.bezelStyle);
        cell.bezelStyle = NSTextFieldSquareBezel;
        CHECK(field.bezelStyle == NSTextFieldSquareBezel);
        CHECK(copy.bezelStyle == NSTextFieldRoundedBezel);
    }
    return 0;
}
