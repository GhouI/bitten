/* Attributed text in a cell or a field: its font and colour where the text has
 * none of its own. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        NSFont *large = [NSFont systemFontOfSize:30];
        NSTextFieldCell *cell = [[NSTextFieldCell alloc] initTextCell:@"Plain"];
        cell.font = large;
        NSSize plain = cell.cellSize;
        cell.attributedStringValue = [[NSAttributedString alloc] initWithString:@"Plain"];
        CHECK(NSEqualSizes(cell.cellSize, plain));
        cell.attributedStringValue = [[NSAttributedString alloc] initWithString:@"Plain"
                                                                     attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:10]}];
        CHECK(cell.cellSize.height < plain.height && cell.cellSize.width < plain.width);

        NSTextField *label = [NSTextField labelWithString:@"Plain"];
        label.font = large;
        plain = label.fittingSize;
        label.attributedStringValue = [[NSAttributedString alloc] initWithString:@"Plain"];
        CHECK(NSEqualSizes(label.fittingSize, plain));
        label.font = [NSFont systemFontOfSize:10]; /* set after the text */
        CHECK(label.fittingSize.height < plain.height);
        printf("cell text ok\n");
    }
    return 0;
}
