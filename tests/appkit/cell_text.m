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

        /* A shared cell's colour is kept from one row and put back for the next. */
        NSColor *usual = cell.textColor;
        CHECK(usual && [usual isEqual:NSColor.controlTextColor]);
        cell.textColor = NSColor.orangeColor;
        cell.textColor = usual;
        CHECK([cell.textColor isEqual:usual]);

        NSTextField *label = [NSTextField labelWithString:@"Plain"];
        label.font = large;
        plain = label.fittingSize;
        label.attributedStringValue = [[NSAttributedString alloc] initWithString:@"Plain"];
        CHECK(NSEqualSizes(label.fittingSize, plain));
        label.font = [NSFont systemFontOfSize:10]; /* set after the text */
        CHECK(label.fittingSize.height < plain.height);

        /* What is set on a field shows when its cell is drawn by itself. */
        unsigned char pixels[20 * 20 * 4] = {0};
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(pixels, 20, 20, 8, 80, rgb, kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(rgb);
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
        NSTextField *field = [NSTextField textFieldWithString:@""];
        field.drawsBackground = YES;
        field.backgroundColor = [NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1];
        [(NSCell *)field.cell drawWithFrame:NSMakeRect(0, 0, 20, 20) inView:field];
        CHECK(pixels[(10 * 20 + 10) * 4] > 250 && pixels[(10 * 20 + 10) * 4 + 1] < 5 && pixels[(10 * 20 + 10) * 4 + 3] == 255);
        CHECK(pixels[10 * 20 * 4] < 220); /* its border is over its background */
        CGContextRelease(c);
        printf("cell text ok\n");
    }
    return 0;
}
