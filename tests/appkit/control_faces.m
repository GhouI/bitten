/* What controls draw on their faces: the arrows of a pop-up button and a
 * stepper, a dial's dot, the default button's colour, a separator's line. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSStepper (Test)
@property double minValue, maxValue, increment;
@property BOOL valueWraps, autorepeat;
@end
@interface NSSlider (Test)
@property double minValue, maxValue;
@property NSInteger sliderType;
@end
@interface NSBox (Test)
@property NSInteger boxType;
@end

enum { W = 120, H = 40 };
static unsigned char px[H][W][4]; /* rows from the top */
static void drawn_in(NSView *v, void (^draw)(void)) {
    memset(px, 255, sizeof px);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
    if (v.isFlipped) {
        CGContextTranslateCTM(c, 0, H);
        CGContextScaleCTM(c, 1, -1);
    }
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:v.isFlipped]];
    draw();
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(c);
    CGColorSpaceRelease(rgb);
}
static void draw_view(NSView *v) { drawn_in(v, ^{ [v drawRect:v.bounds]; }); }
/* Dark pixels in a part of what was drawn. */
static int dark(int x0, int y0, int x1, int y1) {
    int n = 0;
    for (int y = MAX(0, y0); y < MIN(H, y1); y++)
        for (int x = MAX(0, x0); x < MIN(W, x1); x++) n += px[y][x][0] < 110 && px[y][x][2] < 110;
    return n;
}
static int blue(int x, int y) { return px[y][x][2] - px[y][x][0] > 100; }

static void push_sizes(void) {
    const struct { NSControlSize size; CGFloat push, toolbar, accessory; } sizes[] = {
        {NSControlSizeMini, 14, 15, 17}, {NSControlSizeSmall, 17, 18, 17},
        {NSControlSizeRegular, 20, 22, 19}, {NSControlSizeLarge, 28, 28, 25}
    };
    NSButton *b = [NSButton buttonWithTitle:@"Action" target:nil action:NULL];
    NSButtonCell *cell = b.cell;
    for (int i = 0; i < 4; i++) {
        b.controlSize = sizes[i].size;
        CHECK(cell.controlSize == b.controlSize);
        CHECK(b.font.pointSize == [NSFont systemFontSizeForControlSize:b.controlSize]);
        b.bezelStyle = NSBezelStylePush;
        CHECK(b.intrinsicContentSize.height == sizes[i].push);
        b.bezelStyle = NSBezelStyleToolbar;
        CHECK(b.intrinsicContentSize.height == sizes[i].toolbar);
        CHECK(b.fittingSize.height == sizes[i].toolbar + 1);
        b.frame = NSMakeRect(0, 0, W, H);
        NSRect bezel = [cell focusRingMaskBoundsForFrame:b.bounds inView:b];
        CHECK(bezel.size.height == sizes[i].toolbar);
        for (int viaCell = 0; viaCell < 2; viaCell++) {
            if (viaCell) drawn_in(b, ^{ [cell drawWithFrame:b.bounds inView:b]; });
            else draw_view(b);
            CHECK(px[(int)NSMinY(bezel)][W / 2][0] < 250 && px[(int)NSMaxY(bezel) - 1][W / 2][0] < 250);
            CHECK(px[1][W / 2][0] == 255 && px[H - 2][W / 2][0] == 255);
        }
        b.bezelStyle = NSBezelStyleRoundRect;
        CHECK(b.fittingSize.height == sizes[i].accessory);
    }
    b.font = [NSFont systemFontOfSize:18];
    cell.controlSize = NSControlSizeSmall;
    CHECK(b.controlSize == NSControlSizeSmall && b.font.pointSize == 18);
    b.bezelStyle = NSBezelStyleFlexiblePush;
    CHECK(b.fittingSize.height > sizes[1].push);
    CHECK(NSEqualRects([cell focusRingMaskBoundsForFrame:b.bounds inView:b], b.bounds));
    b.bordered = NO;
    b.bezelStyle = NSBezelStyleToolbar;
    CHECK(NSEqualRects([cell focusRingMaskBoundsForFrame:b.bounds inView:b], b.bounds));
    NSButtonCell *mini = [[NSButtonCell alloc] initTextCell:@"Choose"];
    mini.controlSize = NSControlSizeMini;
    mini.font = [NSFont systemFontOfSize:10];
    mini.bezelStyle = NSBezelStyleToolbar;
    b.cell = mini;
    CHECK(b.controlSize == NSControlSizeMini && b.font.pointSize == 10);
    CHECK(NSContainsRect([mini focusRingMaskBoundsForFrame:b.bounds inView:b], [mini titleRectForBounds:b.bounds]));
}

static void tall_buttons(void) {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(32, 32)];
    [image lockFocus];
    [NSColor.blueColor setFill];
    NSRectFill(NSMakeRect(0, 0, 32, 32));
    [image unlockFocus];
    NSBezelStyle styles[] = {NSBezelStylePush, NSBezelStyleTexturedRounded, NSBezelStyleRoundRect};
    for (int s = 0; s < 3; s++) {
        for (int kind = 0; kind < 3; kind++) {
            NSButton *b = [NSButton buttonWithTitle:kind == 0 ? @"Ägj" : kind == 1 ? @"First\nSecond" : @""
                                             target:nil action:NULL];
            if (kind == 0) b.font = [NSFont systemFontOfSize:26];
            if (kind == 2) {
                b.image = image;
                b.imagePosition = NSImageOnly;
            }
            b.bezelStyle = styles[s];
            b.frame = NSMakeRect(0, 0, W, H);
            NSButtonCell *cell = b.cell;
            NSRect face = [cell focusRingMaskBoundsForFrame:b.bounds inView:b];
            CHECK(face.size.height == b.intrinsicContentSize.height && face.size.height >= 32);
            CHECK([cell drawingRectForBounds:b.bounds].size.height >= (kind == 2 ? 32 : 28));
            int mid = NSMidY(face);
            for (int viaCell = 0; viaCell < 2; viaCell++) {
                if (viaCell) drawn_in(b, ^{ [cell drawWithFrame:b.bounds inView:b]; });
                else draw_view(b);
                CHECK(px[(int)NSMinY(face)][W / 2][0] < 250 && px[(int)NSMaxY(face) - 1][W / 2][0] < 250);
                if (kind == 2) CHECK(blue(W / 2, mid - 15) && blue(W / 2, mid + 14));
                else CHECK(dark(0, 0, W, mid - 10) > 0 && dark(0, mid + 10, W, H) > 0);
            }
        }
    }
    NSButton *stack = [NSButton buttonWithTitle:@"Below" image:image target:nil action:NULL];
    stack.imagePosition = NSImageAbove;
    stack.bezelStyle = NSBezelStyleTexturedRounded;
    stack.frame = NSMakeRect(0, 0, W, 58);
    CHECK(stack.intrinsicContentSize.height > 48);
    CHECK([stack.cell focusRingMaskBoundsForFrame:stack.bounds inView:stack].size.height == stack.intrinsicContentSize.height);
}

@interface Counter : NSObject
@property int count;
@end
@implementation Counter
- (void)count:(id)sender { self.count++; }
@end
@interface Rate : NSObject
@property (copy) NSString *name;
@property (copy) NSArray *names;
@end
@implementation Rate
@end

/* A button cell with a face of its own. */
@interface Slab : NSButtonCell
@end
@implementation Slab
- (void)drawBezelWithFrame:(NSRect)r inView:(NSView *)v {
    [[NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:1] setFill];
    NSRectFill(r);
}
@end

static int painted;
@interface Painter : NSButtonCell
@end
@implementation Painter
- (void)drawImage:(NSImage *)image withFrame:(NSRect)frame inView:(NSView *)view {
    painted++;
    [super drawImage:image withFrame:frame inView:view];
}
@end

static NSEvent *mouse(NSEventType type, CGFloat x, CGFloat y, NSWindow *w) {
    return [NSEvent mouseEventWithType:type location:NSMakePoint(x, y) modifierFlags:0 timestamp:0 windowNumber:w.windowNumber
                               context:nil eventNumber:0 clickCount:1 pressure:1];
}
static void click(NSView *v, CGFloat x, CGFloat y) {
    [v mouseDown:mouse(NSEventTypeLeftMouseDown, x, y, v.window)];
    [v mouseUp:mouse(NSEventTypeLeftMouseUp, x, y, v.window)];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        push_sizes();
        tall_buttons();
        NSRect whole = NSMakeRect(0, 0, W, H);

        NSPopUpButton *menu = [[NSPopUpButton alloc] initWithFrame:whole pullsDown:NO];
        [menu addItemWithTitle:@"One"];
        draw_view(menu);
        CHECK(dark(5, 5, 45, H - 5) > 15);           /* the title, at the left */
        CHECK(dark(48, 5, W - 20, H - 5) == 0);
        CHECK(dark(W - 20, 5, W - 4, H / 2) > 5);    /* an arrow up and one down */
        CHECK(dark(W - 20, H / 2, W - 4, H - 5) > 5);

        /* The title given to a pull-down button is its first item's. */
        NSPopUpButton *pull = [[NSPopUpButton alloc] initWithFrame:whole pullsDown:YES];
        [pull addItemsWithTitles:@[ @"status menu", @"Ratio" ]];
        pull.title = @"Ratio: 0.5";
        CHECK([pull.title isEqualToString:@"Ratio: 0.5"] && [[pull itemTitleAtIndex:0] isEqualToString:@"Ratio: 0.5"]);
        CHECK(pull.numberOfItems == 2);

        NSButton *ok = [NSButton buttonWithTitle:@"OK" target:nil action:NULL];
        ok.frame = whole;
        draw_view(ok);
        CHECK(!blue(10, H / 2));
        ok.keyEquivalent = @"\r";
        draw_view(ok);
        CHECK(blue(10, H / 2) && dark(20, 5, W - 20, H - 5) == 0); /* with a white title */
        ok.enabled = NO;
        draw_view(ok);
        CHECK(!blue(10, H / 2));

        /* A push button placed by its frame keeps to the middle of it. */
        for (int cell = 0; cell < 2; cell++) {
            NSButton *framed = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, W, 32)];
            framed.title = @"";
            framed.keyEquivalent = @"\r";
            if (cell) {
                drawn_in(framed, ^{ [framed.cell drawWithFrame:framed.bounds inView:framed]; });
            } else draw_view(framed);
            int left = W, right = -1, top = H, bottom = -1;
            for (int y = 0; y < H; y++)
                for (int x = 0; x < W; x++)
                    if (blue(x, y)) { left = MIN(left, x); right = MAX(right, x); top = MIN(top, y); bottom = MAX(bottom, y); }
            CHECK(left >= 7 && left <= 9 && right >= W - 10 && right < W - 7);
            CHECK(bottom - top >= 16 && bottom - top < 20 && top >= 5 && bottom < 32 - 7);
        }

        Slab *slab = [[Slab alloc] initTextCell:@""];
        slab.bezelStyle = NSBezelStyleShadowlessSquare;
        NSButton *own = [[NSButton alloc] initWithFrame:whole];
        own.cell = slab;
        CHECK(own.bezelStyle == NSBezelStyleShadowlessSquare);
        own.attributedTitle = [[NSAttributedString alloc] initWithString:@"Go" attributes:@{NSForegroundColorAttributeName : NSColor.whiteColor}];
        draw_view(own);
        CHECK(blue(1, 1) && blue(W - 2, H - 2) && dark(0, 0, W, H) == 0);
        int white = 0;
        for (int x = 0; x < W; x++) white += px[H / 2][x][0] > 200;
        CHECK(white > 2 && white < 30);

        /* An image given to the button is drawn by its cell too, on the side
         * of the title that its position names. */
        NSImage *mark = [NSImage imageWithSize:NSMakeSize(10, 10) flipped:NO drawingHandler:^BOOL(NSRect r) {
            [NSColor.blueColor setFill];
            NSRectFill(r);
            return YES;
        }];
        /* A disabled checkbox keeps its image undimmed, with a cell or before it has one. */
        NSButton *box = [[NSButton alloc] initWithFrame:whole];
        [box setButtonType:NSButtonTypeSwitch];
        box.title = @"";
        box.image = mark;
        box.imagePosition = NSImageLeft;
        box.enabled = NO;
        for (int hasCell = 0; hasCell < 2; hasCell++) {
            NSButtonCell *boxCell = hasCell ? box.cell : nil;
            CHECK(!boxCell.imageDimsWhenDisabled);
            draw_view(box);
            int full = 0;
            for (int y = 0; y < H; y++)
                for (int x = 0; x < W; x++) full += px[y][x][0] < 10 && px[y][x][2] > 240;
            CHECK(full >= 80);
        }
        NSButton *tile = [NSButton buttonWithImage:mark target:nil action:NULL];
        tile.bordered = NO;
        [tile sizeToFit];
        CHECK(NSEqualSizes(tile.frame.size, mark.size));
        NSButtonCell *tileCell = tile.cell;
        tile.enabled = NO;
        for (int viaCell = 0; viaCell < 2; viaCell++) {
            for (int dim = 0; dim < 2; dim++) {
                tileCell.imageDimsWhenDisabled = dim;
                if (viaCell) drawn_in(tile, ^{ [tileCell drawWithFrame:tile.bounds inView:tile]; });
                else draw_view(tile);
                CHECK(px[5][5][2] > 240);
                CHECK(dim ? px[5][5][0] > 60 && px[5][5][0] < 200 : px[5][5][0] < 10);
            }
        }
        [tile setButtonType:NSButtonTypeSwitch];
        CHECK(!tileCell.imageDimsWhenDisabled);
        [tile setButtonType:NSButtonTypeMomentaryChange];
        CHECK(tileCell.imageDimsWhenDisabled);
        tile.enabled = YES;
        tile.alternateImage = [NSImage imageWithSize:mark.size flipped:YES drawingHandler:^BOOL(NSRect r) {
            [NSColor.redColor setFill];
            NSRectFill(r);
            return YES;
        }];
        for (int pressed = 0; pressed < 2; pressed++) {
            tile.highlighted = pressed;
            draw_view(tile);
            CHECK(blue(5, 5) == !pressed);
            drawn_in(tile, ^{ [tileCell drawWithFrame:tile.bounds inView:tile]; });
            CHECK(blue(5, 5) == !pressed);
        }
        NSButton *label = [NSButton buttonWithTitle:@"Text" target:nil action:NULL];
        label.frame = whole;
        label.bordered = NO;
        label.enabled = NO;
        NSButtonCell *labelCell = label.cell;
        for (int dim = 0; dim < 2; dim++) {
            labelCell.imageDimsWhenDisabled = dim;
            draw_view(label);
            CHECK((dark(0, 0, W, H) == 0) == dim);
            drawn_in(label, ^{ [labelCell drawWithFrame:whole inView:label]; });
            CHECK((dark(0, 0, W, H) == 0) == dim);
        }
        for (int cells = 0; cells < 2; cells++) {
            NSButton *b = [[NSButton alloc] initWithFrame:whole];
            if (cells) b.cell = [[Painter alloc] initTextCell:@""];
            b.bordered = NO;
            b.title = @"";
            b.image = mark;
            b.imagePosition = NSImageOnly;
            draw_view(b);
            CHECK(blue(W / 2, H / 2) && !blue(W / 2 - 8, H / 2));
            b.title = @"Go";
            b.imagePosition = NSImageLeft;
            draw_view(b);
            int left = 0, right = 0;
            for (int x = 0; x < W; x++) *(x < W / 2 ? &left : &right) += blue(x, H / 2);
            CHECK(left >= 9 && !right && dark(W / 2, 2, W, H - 2) > 5);
            b.imagePosition = NSImageRight;
            draw_view(b);
            for (int x = left = right = 0; x < W; x++) *(x < W / 2 ? &left : &right) += blue(x, H / 2);
            CHECK(!left && right >= 9 && dark(0, 2, W / 2, H - 2) > 5);
            CHECK(painted == cells * 3);
        }

        /* A check or radio button is as wide as its title is drawn, in the
         * button's font where an attributed title has none. */
        for (int cells = 0; cells < 2; cells++) {
            NSButton *radio = [[NSButton alloc] initWithFrame:whole];
            if (cells) radio.cell = [[Painter alloc] initTextCell:@""];
            [radio setButtonType:NSButtonTypeRadio];
            radio.font = [NSFont systemFontOfSize:20];
            radio.attributedTitle = [[NSAttributedString alloc] initWithString:@"Score" attributes:@{}];
            NSSize fits = [radio.cell cellSize];
            draw_view(radio);
            CHECK(fits.width > 70 && fits.width < 76 && dark(62, 0, W, H) > 30); /* the last letter */
            radio.frame = NSMakeRect(0, 0, fits.width, H);
            draw_view(radio);
            CHECK(dark(62, 0, W, H) > 30);
        }

        NSWindow *w = [[NSWindow alloc] initWithContentRect:whole styleMask:NSWindowStyleMaskBorderless
                                                    backing:NSBackingStoreBuffered defer:NO];
        Counter *counter = [Counter new];
        NSStepper *stepper = [[NSStepper alloc] initWithFrame:NSMakeRect(0, 0, 19, H)];
        [w.contentView addSubview:stepper];
        stepper.minValue = 0;
        stepper.maxValue = 2;
        stepper.target = counter;
        stepper.action = @selector(count:);
        draw_view(stepper);
        CHECK(dark(4, 5, 15, H / 2) > 5 && dark(4, H / 2, 15, H - 5) > 5);
        click(stepper, 9, H - 8);
        CHECK(stepper.doubleValue == 1 && counter.count == 1);
        click(stepper, 9, 8);
        CHECK(stepper.doubleValue == 0 && counter.count == 2);
        click(stepper, 9, 8);
        CHECK(stepper.doubleValue == 2);             /* around the other way */
        stepper.valueWraps = NO;
        stepper.autorepeat = NO;
        click(stepper, 9, H - 8);
        CHECK(stepper.doubleValue == 2 && counter.count == 4);
        stepper.enabled = NO;
        click(stepper, 9, 8);
        CHECK(stepper.doubleValue == 2 && counter.count == 4);

        NSSlider *dial = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, H, H)];
        [w.contentView addSubview:dial];
        dial.sliderType = 1;
        dial.minValue = 0;
        dial.maxValue = 4;
        dial.doubleValue = 1;                        /* a quarter of the way: at the right */
        draw_view(dial);
        CHECK(dark(H / 2 + 5, H / 2 - 5, H - 3, H / 2 + 5) > 5 && dark(3, 3, H / 2, H - 3) == 0);
        dial.doubleValue = 3;
        draw_view(dial);
        CHECK(dark(3, H / 2 - 5, H / 2 - 5, H / 2 + 5) > 5 && dark(H / 2, 3, H - 3, H - 3) == 0);
        click(dial, H / 2, 4);                       /* the bottom is half way */
        CHECK(dial.doubleValue > 1.8 && dial.doubleValue < 2.2);

        NSBox *line = [[NSBox alloc] initWithFrame:whole];
        line.boxType = 2;
        draw_view(line);
        int rows = 0;
        for (int y = 0; y < H; y++) rows += px[y][W / 2][0] < 255;
        CHECK(rows == 1);

        /* A selected value that is nil is the item the null placeholder names. */
        Rate *rate = [Rate new];
        rate.names = @[ @"Auto", @"44.1", @"48" ];
        NSPopUpButton *rates = [[NSPopUpButton alloc] initWithFrame:whole pullsDown:NO];
        [rates bind:@"content" toObject:rate withKeyPath:@"names" options:nil];
        [rates bind:@"selectedValue" toObject:rate withKeyPath:@"name" options:@{@"NSNullPlaceholder" : @"44.1"}];
        CHECK([rates.titleOfSelectedItem isEqualToString:@"44.1"]);
        rate.name = @"48";
        CHECK([rates.titleOfSelectedItem isEqualToString:@"48"]);
        rate.name = nil;
        CHECK([rates.titleOfSelectedItem isEqualToString:@"44.1"]);
    }
    puts("control faces ok");
    return 0;
}
