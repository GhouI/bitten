/* A variable font, made here byte by byte: its axes as CoreGraphics and
 * CoreText tell them, and its glyphs' outlines and widths at places on them:
 * points told of and points that follow, a glyph of parts, and a bent axis. */
#include "darwin.h"

typedef const void *Ref;
typedef double CGFloat;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGPoint origin; CGPoint size; } CGRect;
void CFRelease(Ref);
long CFArrayGetCount(Ref), CFDictionaryGetCount(Ref);
Ref CFArrayGetValueAtIndex(Ref, long), CFDictionaryGetValue(Ref, Ref);
Ref CFNumberCreate(Ref, long, const void *);
unsigned char CFNumberGetValue(Ref, long, void *), CFEqual(Ref, Ref);
Ref __CFStringMakeConstantString(const char *);
extern const char kCFTypeDictionaryKeyCallBacks[], kCFTypeDictionaryValueCallBacks[];
Ref CFDictionaryCreate(Ref, const Ref *, const Ref *, long, const void *, const void *);
Ref CGDataProviderCreateWithData(void *, const void *, size_t, void *), CGFontCreateWithDataProvider(Ref), CGFontCreateWithFontName(Ref);
Ref CGFontCopyVariationAxes(Ref), CGFontCopyVariations(Ref), CGFontCreateCopyWithVariations(Ref, Ref);
_Bool CGFontGetGlyphAdvances(Ref, const uint16_t *, size_t, int *), CGFontGetGlyphBBoxes(Ref, const uint16_t *, size_t, CGRect *);
Ref CTFontCreateWithGraphicsFont(Ref, CGFloat, const void *, Ref), CTFontCopyVariation(Ref), CTFontCopyVariationAxes(Ref);
Ref CTFontCopyFontDescriptor(Ref), CTFontDescriptorCreateCopyWithVariation(Ref, Ref, CGFloat), CTFontCreateWithFontDescriptor(Ref, CGFloat, const void *);
Ref CTFontCreateCopyWithAttributes(Ref, CGFloat, const void *, Ref), CTFontCreatePathForGlyph(Ref, uint16_t, const void *), CTFontCopyGraphicsFont(Ref, Ref *);
double CTFontGetAdvancesForGlyphs(Ref, int, const uint16_t *, void *, long);
_Bool CGPathContainsPoint(Ref, const void *, CGPoint, _Bool);
extern const Ref kCGFontVariationAxisName, kCGFontVariationAxisMinValue, kCGFontVariationAxisMaxValue, kCGFontVariationAxisDefaultValue;
extern const Ref kCTFontVariationAxisIdentifierKey, kCTFontVariationAxisNameKey, kCTFontVariationAxisDefaultValueKey, kCTFontVariationAxisHiddenKey;

/* ---- the font ---- */
static uint8_t font[4096];
static unsigned used;
static void put(unsigned v, int bytes) { while (bytes--) font[used++] = (uint8_t)(v >> 8 * bytes); }
static void words(int n, const int *v) { for (int i = 0; i < n; i++) put((unsigned)v[i], 2); }
#define WORDS(...) words(sizeof (int[]){__VA_ARGS__} / sizeof(int), (int[]){__VA_ARGS__})
static void text(const char *s) { while (*s) font[used++] = (uint8_t)*s++; }
static unsigned tables;
static void begin(const char *tag) {
    while (used & 3) font[used++] = 0;
    unsigned at = used;
    used = 12 + 16 * tables;
    text(tag);
    put(0, 4);
    put(at, 4);
    used = at;
}
static void end(void) {
    unsigned at = used, record = 12 + 16 * tables++, start = (unsigned)font[record + 10] << 8 | font[record + 11];
    used = record + 12;
    put(at - start, 4);
    used = at;
}
enum { WGHT = 'w' << 24 | 'g' << 16 | 'h' << 8 | 't', TEST = 'T' << 24 | 'E' << 16 | 'S' << 8 | 'T', TABLES = 11 };
static void make(void) {
    put(0x00010000, 4);
    WORDS(TABLES, 0, 0, 0);
    used = 12 + 16 * TABLES;
    begin("avar"); /* halfway to the boldest is a quarter of the way */
    WORDS(1, 0, 0, 2, 4, -0x4000, -0x4000, 0, 0, 0x2000, 0x1000, 0x4000, 0x4000, 3, -0x4000, -0x4000, 0, 0, 0x4000, 0x4000);
    end();
    begin("cmap");
    WORDS(0, 1, 3, 1, 0, 12, 4, 32, 0, 4, 4, 1, 0, 'b', 0xffff, 0, 'a', 0xffff, 1 - 'a', 1, 0, 0);
    end();
    begin("fvar");
    WORDS(1, 0, 16, 2, 2, 20, 0, 12);
    put(WGHT, 4), put(100 << 16, 4), put(400 << 16, 4), put(900 << 16, 4), WORDS(0, 256);
    put(TEST, 4), put(0, 4), put(0, 4), put(1 << 16, 4), WORDS(1, 257);
    end();
    begin("glyf");
    unsigned glyf = used, starts[4] = {0, 0, 0, 0};
    WORDS(1, 100, 0, 500, 800, 4, 0);                      /* a house: its roof's top is the third point */
    for (int i = 0; i < 5; i++) put(1, 1);
    WORDS(100, 0, 200, 200, 0, 0, 700, 100, -100, -700);
    put(0, 1);
    starts[2] = used - glyf;
    WORDS(-1, 700, 0, 1100, 800, 3, 1, 600, 0);            /* the same further on */
    starts[3] = used - glyf;
    end();
    begin("gvar");
    WORDS(1, 0, 2, 0);
    unsigned header = used;
    put(0, 4), WORDS(3, 0), put(0, 4);
    WORDS(0, 0, 14, 27);                                    /* halves of offsets */
    unsigned data = used;
    WORDS(1, 12, 16, 0xa000, 0x4000, 0);                   /* 4 points: 0, 3, 4 and where it ends */
    put(4, 1), put(3, 1), put(0, 1), put(3, 1), put(1, 1), put(2, 1);
    put(0x43, 1), WORDS(0, 200, 200, 200), put(0x83, 1);
    if (used - data != 28) printf("one is %u\n", used - data);
    WORDS(1, 12, 13, 0xa000, 0x4000, 0);                   /* every point: the part, and the four */
    put(0, 1), put(0x44, 1), WORDS(200, 0, 200, 0, 0), put(0x84, 1), put(0, 1);
    unsigned past = used;
    used = header, put(data - (header - 8), 4), used = header + 8, put(data - (header - 8), 4), used = past;
    end();
    begin("head");
    put(0x00010000, 4), put(0, 4), put(0, 4), put(0x5f0f3cf5, 4);
    WORDS(0, 1000, 0, 0, 0, 0, 0, 0, 0, 0, 100, 0, 1100, 800, 0, 8, 2, 1, 0);
    end();
    begin("hhea");
    WORDS(1, 0, 900, -200, 0, 1200, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 3);
    end();
    begin("hmtx");
    WORDS(600, 0, 600, 100, 1200, 700);
    end();
    begin("loca");
    for (int i = 0; i < 4; i++) put(starts[i], 4);
    end();
    begin("maxp");
    put(0x00010000, 4);
    WORDS(3, 5, 1, 5, 1, 1, 0, 0, 0, 0, 0, 0, 1, 1);
    end();
    begin("name");
    WORDS(0, 5, 66, 1, 0, 0, 1, 7, 0, 1, 0, 0, 2, 7, 7, 1, 0, 0, 4, 7, 0, 1, 0, 0, 6, 7, 0, 1, 0, 0, 256, 6, 14);
    text("TestVarRegularWeight");
    end();
}

static double value(Ref dictionary, Ref key) {
    double v = -1;
    Ref n = CFDictionaryGetValue(dictionary, key);
    if (n) CFNumberGetValue(n, 13, &v);
    return v;
}
static Ref tag(int t) { return CFNumberCreate(0, 3, &t); }
static Ref at(Ref font, double weight) {
    Ref key = __CFStringMakeConstantString("Weight"), n = CFNumberCreate(0, 13, &weight);
    return CGFontCreateCopyWithVariations(font, CFDictionaryCreate(0, &key, &n, 1, kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks));
}
/* Where a glyph's right side is, and its width. */
static int shaped(Ref font, uint16_t glyph, int right, int width) {
    CGRect box;
    int advance;
    if (!CGFontGetGlyphBBoxes(font, &glyph, 1, &box) || !CGFontGetGlyphAdvances(font, &glyph, 1, &advance)) return 0;
    int got = (int)(box.origin.x + box.size.x + 0.5);
    if (got != right || advance != width) printf("glyph %d: right %d width %d\n", glyph, got, advance);
    return got == right && advance == width;
}

int main(void) {
    make();
    Ref plain = CGFontCreateWithDataProvider(CGDataProviderCreateWithData(0, font, used, 0));
    CHECK(plain);
    Ref axes = CGFontCopyVariationAxes(plain);
    CHECK(axes && CFArrayGetCount(axes) == 2);
    Ref weight = CFArrayGetValueAtIndex(axes, 0);
    CHECK(CFEqual(CFDictionaryGetValue(weight, kCGFontVariationAxisName), __CFStringMakeConstantString("Weight")));
    CHECK(value(weight, kCGFontVariationAxisMinValue) == 100 && value(weight, kCGFontVariationAxisDefaultValue) == 400 &&
          value(weight, kCGFontVariationAxisMaxValue) == 900);
    Ref now = CGFontCopyVariations(plain);
    CHECK(now && CFDictionaryGetCount(now) == 2 && value(now, __CFStringMakeConstantString("Weight")) == 400);
    CHECK(shaped(plain, 1, 500, 600) && shaped(plain, 2, 1100, 1200));

    Ref bold = at(plain, 900);
    CHECK(shaped(bold, 1, 700, 800) && shaped(bold, 2, 1500, 1400));
    CHECK(value(CGFontCopyVariations(bold), __CFStringMakeConstantString("Weight")) == 900);
    CHECK(shaped(at(plain, 650), 1, 550, 650));             /* a quarter, by the bent axis */
    CHECK(shaped(at(plain, 5000), 1, 700, 800) && shaped(at(plain, 100), 1, 500, 600));
    CHECK(shaped(at(bold, 400), 1, 500, 600) && shaped(plain, 1, 500, 600));

    Ref ct = CTFontCreateWithGraphicsFont(plain, 1000, 0, 0), ct_axes = CTFontCopyVariationAxes(ct);
    CHECK(CFArrayGetCount(ct_axes) == 2 && value(CFArrayGetValueAtIndex(ct_axes, 0), kCTFontVariationAxisIdentifierKey) == WGHT);
    CHECK(value(CFArrayGetValueAtIndex(ct_axes, 1), kCTFontVariationAxisHiddenKey) == 1 && value(CFArrayGetValueAtIndex(ct_axes, 0), kCTFontVariationAxisDefaultValueKey) == 400);
    Ref wanted = CTFontDescriptorCreateCopyWithVariation(CTFontCopyFontDescriptor(ct), tag(WGHT), 900);
    Ref copies[] = {CTFontCreateWithFontDescriptor(wanted, 1000, 0), CTFontCreateCopyWithAttributes(ct, 1000, 0, wanted),
                    CTFontCreateWithGraphicsFont(plain, 1000, 0, wanted), CTFontCreateWithGraphicsFont(bold, 1000, 0, 0)};
    for (int i = 0; i < 4; i++) {
        uint16_t glyph = 1;
        CHECK(value(CTFontCopyVariation(copies[i]), tag(WGHT)) == 900 && CTFontGetAdvancesForGlyphs(copies[i], 1, &glyph, 0, 1) == 800);
        CHECK(shaped(CTFontCopyGraphicsFont(copies[i], 0), 1, 700, 800));
        /* nothing says where the roof's top goes: halfway between its neighbours, it moves half as far */
        Ref path = CTFontCreatePathForGlyph(copies[i], 1, 0);
        CHECK(CGPathContainsPoint(path, 0, (CGPoint){400, 790}, 0) && !CGPathContainsPoint(path, 0, (CGPoint){300, 790}, 0));
    }

    Ref fixed = CGFontCreateWithFontName(__CFStringMakeConstantString("Courier"));
    CHECK(fixed && !CGFontCopyVariationAxes(fixed) && !CGFontCopyVariations(fixed));
    puts("font variations ok");
    return 0;
}
