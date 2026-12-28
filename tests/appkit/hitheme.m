/* HITheme drawing into a bitmap: the parts wxWidgets asks for leave their marks. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAILED %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); return 1; } } while (0)

#pragma pack(push, 2)
struct button { unsigned version, state; unsigned short kind, value, adornment; unsigned char animation[16]; };
struct frame { unsigned version, kind, state; unsigned char focused; };
struct part { unsigned version, state, kind; };
struct text { unsigned version, state; unsigned short font; unsigned char pad[2]; unsigned horizontal, vertical, options, truncation, lines; unsigned char cut, filler; const void *ctfont; };
struct track { unsigned version; unsigned short kind; CGRect bounds; int min, max, value; unsigned reserved; unsigned short attributes; unsigned char enabled, filler, info[8]; };
#pragma pack(pop)
int HIThemeDrawButton(const CGRect *, const struct button *, CGContextRef, unsigned, CGRect *);
int HIThemeDrawFrame(const CGRect *, const struct frame *, CGContextRef, unsigned);
int HIThemeDrawPaneSplitter(const CGRect *, const struct part *, CGContextRef, unsigned);
int HIThemeDrawBackground(const CGRect *, const struct part *, CGContextRef, unsigned);
int HIThemeDrawFocusRect(const CGRect *, unsigned char, CGContextRef, unsigned);
int HIThemeDrawTrack(const struct track *, const CGRect *, CGContextRef, unsigned);
int HIThemeBrushCreateCGColor(short, CGColorRef *);
int GetThemeMetric(unsigned, int *);
int HIThemeDrawTextBox(const void *, const CGRect *, struct text *, CGContextRef, unsigned);

int HIThemeGetTrackPartBounds(const struct track *, short, CGRect *);
unsigned char HIThemeHitTestTrack(const struct track *, const CGPoint *, short *);
int HIThemeGetGrowBoxBounds(const CGPoint *, const void *, CGRect *);
int HIThemeDrawGrowBox(const CGPoint *, const void *, CGContextRef, unsigned);
int HIThemeDrawTab(const CGRect *, const void *, CGContextRef, unsigned, CGRect *);
int HIThemeDrawMenuItem(const CGRect *, const CGRect *, const void *, CGContextRef, unsigned, CGRect *);
int HIThemeDrawMenuSeparator(const CGRect *, const CGRect *, const void *, CGContextRef, unsigned);
int HIThemeDrawWindowFrame(const CGRect *, const void *, CGContextRef, unsigned, CGRect *);
void *GetMainEventQueue(void);
unsigned long GetNumEventsInQueue(void *);
unsigned GetCurrentEventButtonState(void);
int EnableSecureEventInput(void), DisableSecureEventInput(void);
unsigned char IsSecureEventInputEnabled(void);

enum { W = 100, H = 40 };
static unsigned pixels[W * H];
static CGContextRef cg;
static void clear(void) { memset(pixels, 0, sizeof pixels); }
static int marked(int x0, int y0, int x1, int y1) {
    int n = 0;
    for (int y = y0; y < y1; y++)
        for (int x = x0; x < x1; x++) n += pixels[y * W + x] != 0;
    return n;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        cg = CGBitmapContextCreate(pixels, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
        /* wx's contexts have their origin at the top left. */
        CGContextTranslateCTM(cg, 0, H);
        CGContextScaleCTM(cg, 1, -1);
        CGRect r = CGRectMake(10, 10, 60, 20), label;

        struct button check = {.state = 1, .kind = 1, .value = 0};
        CHECK(!HIThemeDrawButton(&r, &check, cg, 0, &label) && marked(0, 0, W, H) > 50);
        CHECK(label.origin.x > 24 && NSMaxX(label) == 70);
        unsigned off[W * H];
        memcpy(off, pixels, sizeof off);
        clear();
        check.value = 1;
        CHECK(!HIThemeDrawButton(&r, &check, cg, 0, NULL) && memcmp(off, pixels, sizeof off));
        clear();
        struct button header = {.state = 1, .kind = 10};
        CHECK(!HIThemeDrawButton(&r, &header, cg, 0, NULL) && marked(10, 10, 70, 30) > 1000 && !marked(0, 0, W, 9));

        clear();
        struct frame field = {.state = 1};
        CHECK(!HIThemeDrawFrame(&r, &field, cg, 0) && marked(10, 10, 70, 11) && !marked(20, 15, 60, 25));
        CHECK(!HIThemeDrawFocusRect(&r, 1, cg, 0) && marked(20, 7, 60, 10));
        clear();
        struct part metal = {.state = 1, .kind = 6};
        CHECK(!HIThemeDrawBackground(&r, &metal, cg, 0) && marked(10, 10, 70, 30) == 1200);
        clear();
        CGRect tall = CGRectMake(20, 0, 9, 40);
        CHECK(!HIThemeDrawPaneSplitter(&tall, &metal, cg, 0) && marked(20, 0, 29, 40) && !marked(30, 0, W, H));

        /* A progress bar fills from the left: more at 75% than the bare groove. */
        clear();
        struct track bar = {.kind = 7, .bounds = r, .max = 100, .value = 75, .attributes = 1};
        CHECK(!HIThemeDrawTrack(&bar, NULL, cg, 0));
        unsigned filled = pixels[20 * W + 20], empty = pixels[20 * W + 65];
        CHECK(filled != empty && pixels[20 * W + 50] == filled);

        /* Text goes to the side asked for, and stops at the edge when truncated. */
        CGRect whole = CGRectMake(0, 0, W, H);
        struct text label_text = {.state = 1, .horizontal = 0};
        clear();
        CHECK(!HIThemeDrawTextBox((__bridge const void *)@"ab", &whole, &label_text, cg, 0) && marked(0, 0, 40, H) && !marked(60, 0, W, H));
        clear();
        label_text.horizontal = 2;
        CHECK(!HIThemeDrawTextBox((__bridge const void *)@"ab", &whole, &label_text, cg, 0) && !marked(0, 0, 40, H) && marked(60, 0, W, H));
        clear();
        label_text.horizontal = 0;
        CHECK(!HIThemeDrawTextBox((__bridge const void *)@"one two three four five six", &whole, &label_text, cg, 0) && marked(0, 20, W, H));
        clear();
        label_text.truncation = 2;
        CHECK(!HIThemeDrawTextBox((__bridge const void *)@"one two three four five six", &whole, &label_text, cg, 0) && marked(0, 0, W, 20) && !marked(0, 20, W, H));

        CGColorRef color = NULL;
        CHECK(!HIThemeBrushCreateCGColor(-3, &color) && color && CGColorGetAlpha(color) > 0);
        CHECK(HIThemeBrushCreateCGColor(200, &color) && !color);
        int height = 0;
        CHECK(!GetThemeMetric(20, &height) && height == 17 && GetThemeMetric(9999, &height));
    {
    /* a scroll bar 100 long showing a fifth of its content, half way down it */
    struct track bar = {.kind = 0, .bounds = CGRectMake(0, 0, 100, 16), .max = 80, .value = 40, .attributes = 1 | 1 << 2, .info = {20}};
    CGRect thumb, up, down;
    CHECK(!HIThemeGetTrackPartBounds(&bar, 129, &thumb) && thumb.origin.x == 40 && thumb.size.width == 20);
    CHECK(!HIThemeGetTrackPartBounds(&bar, 22, &up) && up.origin.x == 0 && up.size.width == 40);
    CHECK(!HIThemeGetTrackPartBounds(&bar, 23, &down) && down.origin.x == 60 && down.size.width == 40);
    short hit = 0;
    CHECK(HIThemeHitTestTrack(&bar, &(CGPoint){50, 8}, &hit) && hit == 129);
    CHECK(HIThemeHitTestTrack(&bar, &(CGPoint){10, 8}, &hit) && hit == 22);
    CHECK(HIThemeHitTestTrack(&bar, &(CGPoint){90, 8}, &hit) && hit == 23);
    CHECK(!HIThemeHitTestTrack(&bar, &(CGPoint){50, 30}, &hit) && hit == 0);
    bar.attributes |= 2; /* right to left */
    bar.value = 0;
    CHECK(!HIThemeGetTrackPartBounds(&bar, 129, &thumb) && thumb.origin.x == 80);

    struct grow { unsigned version, state; unsigned short kind, direction, size; } grow = {0, 1, 0, 0, 0};
    CGRect box;
    CHECK(!HIThemeGetGrowBoxBounds(&(CGPoint){20, 10}, &grow, &box) && CGRectEqualToRect(box, CGRectMake(20, 10, 15, 15)));
    clear();
    CHECK(!HIThemeDrawGrowBox(&(CGPoint){20, 10}, &grow, cg, 0) && marked(20, 10, 35, 25) && !marked(50, 0, W, H));

#pragma pack(push, 2)
    struct { unsigned version; unsigned short style, direction; unsigned size, adornment, kind, position; } tab = {.version = 1, .style = 3};
    struct { unsigned version; unsigned short type, state; } item = {0, 0, 1};
    struct { unsigned version, state; unsigned short type; unsigned attributes; CGFloat height, width; } window = {.state = 1, .height = 12};
#pragma pack(pop)
    CGRect half = CGRectMake(0, 0, 50, H), label, title;
    clear();
    CHECK(!HIThemeDrawTab(&half, &tab, cg, 0, &label) && marked(10, 10, 40, 30) && !marked(52, 0, W, H) && CGRectContainsRect(half, label));
    clear();
    CHECK(!HIThemeDrawMenuItem(&half, &half, &item, cg, 0, &label) && marked(10, 10, 40, 30));
    item.state = 0;
    clear();
    CHECK(!HIThemeDrawMenuItem(&half, &half, &item, cg, 0, &label) && !marked(0, 0, W, H));
    CHECK(!HIThemeDrawMenuSeparator(&half, &half, &item, cg, 0) && marked(0, 18, 50, 22) && !marked(0, 0, 50, 15));
    clear();
    CGRect content = CGRectMake(0, 20, W, 20);
    CHECK(!HIThemeDrawWindowFrame(&content, &window, cg, 0, &title) && marked(0, 8, W, 20) && !marked(0, 0, W, 7) && title.size.height == 12);
    CHECK(!GetNumEventsInQueue(GetMainEventQueue()) && !GetCurrentEventButtonState());
    CHECK(!EnableSecureEventInput() && IsSecureEventInputEnabled() && !DisableSecureEventInput() && !IsSecureEventInputEnabled());
}
    puts("hitheme: ok");
    }
    return 0;
}
