/* Laying out and drawing text through a layout manager, cells that share
 * their control's state, and boxes that place their content: how SWT
 * programs draw text and size their controls. */
#import <AppKit/AppKit.h>
#import <AppKit/AppKitCells.h>
#include <math.h>
#include <stdio.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); return 1; } } while (0)

@interface NSBox (Classic)
@property NSInteger boxType, borderType;
@property (copy) NSString *title;
@property NSSize contentViewMargins;
@property (strong) NSView *contentView;
- (void)setFrameFromContentFrame:(NSRect)frame;
@end

@interface FixedCell : NSObject
@end
@implementation FixedCell
- (NSSize)cellSize { return NSMakeSize(30, 40); }
- (NSPoint)cellBaselineOffset { return NSMakePoint(0, -10); }
@end

static NSRange none = {NSNotFound, 0};

static int inked(CGContextRef c, NSRect r) {
    const uint8_t *px = CGBitmapContextGetData(c);
    size_t row = CGBitmapContextGetBytesPerRow(c);
    int n = 0;
    for (int y = (int)r.origin.y; y < NSMaxY(r); y++)
        for (int x = (int)r.origin.x; x < NSMaxX(r); x++) n += px[y * row + x * 4 + 3] > 60;
    return n;
}

int main(void) {
    @autoreleasepool {
        NSFont *font = [NSFont userFixedPitchFontOfSize:10];
        NSDictionary *attributes = @{NSFontAttributeName : font, NSForegroundColorAttributeName : NSColor.blackColor};
        NSTextStorage *text = [[NSTextStorage alloc] initWithString:@"one two\nthree" attributes:attributes];
        NSLayoutManager *m = [NSLayoutManager new];
        NSTextContainer *box = [[NSTextContainer alloc] initWithContainerSize:NSMakeSize(5000000, 5000000)];
        box.lineFragmentPadding = 0;
        [text addLayoutManager:m];
        [m addTextContainer:box];

        /* two lines, each character as wide as the font makes it */
        CGFloat w = [@"x" sizeWithAttributes:attributes].width, h = [m defaultLineHeightForFont:font];
        w = [@"xxxxxxxxxx" sizeWithAttributes:attributes].width / 10;
        NSRange line;
        NSRect first = [m lineFragmentUsedRectForGlyphAtIndex:3 effectiveRange:&line];
        CHECK(NSEqualRanges(line, NSMakeRange(0, 8)) && first.origin.y == 0 && fabs(first.size.width - 7 * w) < 1);
        NSRect second = [m lineFragmentUsedRectForGlyphAtIndex:9 effectiveRange:&line];
        CHECK(NSEqualRanges(line, NSMakeRange(8, 5)) && second.origin.y == h && fabs(second.size.width - 5 * w) < 1);
        NSRect used = [m usedRectForTextContainer:box];
        CHECK(used.size.height == 2 * h && fabs(used.size.width - 7 * w) < 1);
        CHECK(m.numberOfGlyphs == 13 && NSEqualRanges([m glyphRangeForTextContainer:box], NSMakeRange(0, 13)));

        /* points and characters */
        CGFloat through;
        CHECK([m glyphIndexForPoint:NSMakePoint(2.75 * w, h + 1) inTextContainer:box fractionOfDistanceThroughGlyph:&through] == 10);
        CHECK(fabs(through - 0.75) < 0.1);
        NSPoint at = [m locationForGlyphAtIndex:10];
        CHECK(fabs(at.x - 2 * w) < 0.5 && at.y == [m defaultBaselineOffsetForFont:font]);
        CHECK([[m typesetter] baselineOffsetInLayoutManager:m glyphIndex:10] == h - at.y);
        NSUInteger count;
        NSRect *rects = [m rectArrayForCharacterRange:NSMakeRange(4, 6) withinSelectedCharacterRange:none inTextContainer:box rectCount:&count];
        CHECK(count == 2 && fabs(rects[0].origin.x - 4 * w) < 0.5 && fabs(rects[0].size.width - 3 * w) < 1);
        CHECK(rects[1].origin.y == h && fabs(rects[1].size.width - 2 * w) < 0.5);
        unsigned glyphs[13];
        CHECK([m getGlyphs:glyphs range:NSMakeRange(0, 13)] == 13 && glyphs[0] && glyphs[7] == 0xFFFFFF && glyphs[2] == glyphs[11]);

        /* wrapped at words; an edit lays the text out again */
        box.containerSize = NSMakeSize(5.5 * w, 1000);
        [m lineFragmentRectForGlyphAtIndex:0 effectiveRange:&line];
        CHECK(NSEqualRanges(line, NSMakeRange(0, 4)) && [m usedRectForTextContainer:box].size.height == 3 * h);
        [text replaceCharactersInRange:NSMakeRange(0, 8) withString:@""];
        CHECK([m usedRectForTextContainer:box].size.height == h);

        /* tab stops, and an attachment's own size and baseline */
        box.containerSize = NSMakeSize(5000000, 5000000);
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        style.tabStops = @[ [[NSTextTab alloc] initWithType:NSLeftTabStopType location:50], [[NSTextTab alloc] initWithType:NSLeftTabStopType location:120] ];
        [text setAttributedString:[[NSAttributedString alloc] initWithString:@"a\tb\tc" attributes:attributes]];
        [text addAttribute:NSParagraphStyleAttributeName value:style range:NSMakeRange(0, 5)];
        CHECK([m locationForGlyphAtIndex:2].x == 50 && [m locationForGlyphAtIndex:4].x == 120);
        NSTextAttachment *a = [NSTextAttachment new];
        a.attachmentCell = [FixedCell new];
        [text setAttributedString:[NSAttributedString attributedStringWithAttachment:a]];
        used = [m usedRectForTextContainer:box];
        CHECK(used.size.width == 30 && used.size.height == 40 && [m locationForGlyphAtIndex:0].y == 30);

        /* drawing, with an attribute that is there for drawing only */
        [text setAttributedString:[[NSAttributedString alloc] initWithString:@"MMMM" attributes:attributes]];
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(NULL, 100, 40, 8, 400, rgb, kCGImageAlphaPremultipliedLast);
        CGContextTranslateCTM(c, 0, 40);
        CGContextScaleCTM(c, 1, -1);
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:YES]];
        [m drawGlyphsForGlyphRange:NSMakeRange(2, 2) atPoint:NSMakePoint(10, 20)];
        CHECK(inked(c, NSMakeRect(10 + 2 * w, 20, 2 * w, h)) > 20 && !inked(c, NSMakeRect(0, 0, 100, 20)) && !inked(c, NSMakeRect(0, 20, 10 + 2 * w - 1, h)));
        [m addTemporaryAttribute:NSBackgroundColorAttributeName value:NSColor.redColor forCharacterRange:NSMakeRange(0, 1)];
        [m drawBackgroundForGlyphRange:NSMakeRange(0, 4) atPoint:NSMakePoint(10, 0)];
        const uint8_t *px = CGBitmapContextGetData(c);
        CHECK(px[3 * 400 + 12 * 4] > 200 && !px[3 * 400 + (int)(10 + 2 * w) * 4 + 3]);
        CHECK(![text attribute:NSBackgroundColorAttributeName atIndex:0 effectiveRange:NULL]);
        [NSGraphicsContext setCurrentContext:nil];
        CGContextRelease(c);
        CGColorSpaceRelease(rgb);

        NSAttributedString *words = [[NSAttributedString alloc] initWithString:@"one  two"];
        CHECK([words nextWordFromIndex:1 forward:YES] == 5 && [words nextWordFromIndex:5 forward:NO] == 0);

        /* a control and its cell say the same */
        NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        field.bordered = NO;
        CHECK(!field.isBezeled);
        [field.cell setStringValue:@"a label"];
        CHECK([field.stringValue isEqualToString:@"a label"] && [field.cell cellSize].width == ceil(field.intrinsicContentSize.width));
        field.stringValue = @"something longer";
        CHECK([[field.cell title] isEqualToString:@"something longer"]);
        NSSize whole = [field.cell cellSize], narrow = [field.cell cellSizeForBounds:NSMakeRect(0, 0, whole.width * 0.7, 1e7)];
        CHECK(narrow.height > whole.height * 1.5);
        [field.cell setWraps:NO];
        CHECK([field.cell cellSizeForBounds:NSMakeRect(0, 0, whole.width * 0.7, 1e7)].height == whole.height);
        NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)];
        button.attributedTitle = words;
        CHECK([[button.cell title] isEqualToString:@"one  two"] && [button.cell cellSize].width >= words.size.width);
        NSPopUpButton *choice = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 20) pullsDown:NO];
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"" action:NULL keyEquivalent:@""];
        item.attributedTitle = words;
        [choice.menu addItem:item];
        [choice selectItemAtIndex:0];
        CHECK([choice.titleOfSelectedItem isEqualToString:@"one  two"] && [choice.cell cellSize].width >= words.size.width);

        /* a box keeps its content inside its frame, margins and title */
        NSBox *group = [[NSBox alloc] initWithFrame:NSZeroRect];
        NSView *content = [[NSView alloc] initWithFrame:NSZeroRect];
        group.boxType = 4 /* custom */;
        group.borderType = 0 /* none */;
        group.contentViewMargins = NSZeroSize;
        group.contentView = content;
        group.frame = NSMakeRect(0, 0, 80, 60);
        CHECK(NSEqualRects(content.frame, NSMakeRect(0, 0, 80, 60)));
        group.boxType = 0 /* primary */;
        group.title = @"Group";
        CHECK(NSMaxY(content.frame) < 50 && content.frame.origin.y == 1);
        [group setFrameFromContentFrame:NSMakeRect(20, 20, 40, 30)];
        CHECK(NSEqualSizes(content.frame.size, NSMakeSize(40, 30)));

        /* an image given a representation alone is that one's size */
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:16 pixelsHigh:12 bitsPerSample:8
            samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:64 bitsPerPixel:32];
        NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(-1, -1)];
        [image addRepresentation:rep];
        CHECK(image.size.width == 16 && image.size.height == 12);
    }
    puts("layout manager ok");
    return 0;
}
