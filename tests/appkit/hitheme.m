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
        puts("hitheme: ok");
    }
    return 0;
}
