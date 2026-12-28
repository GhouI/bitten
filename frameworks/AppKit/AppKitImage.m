/* NSImage: images from data and files (decoded by ImageIO into CGImages),
 * from bundles by name, drawn by handlers or with lockFocus, and SF Symbols,
 * which have no glyphs here: a symbol image is a small rounded square in
 * the current text colour, at the symbol's size, so layouts keep their
 * shape. */
#include <stdio.h>
#import <AppKit/AppKit.h>
#include <ctype.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

typedef struct CGImageSource *CGImageSourceRef;
CGImageSourceRef CGImageSourceCreateWithData(CFDataRef data, CFDictionaryRef options);
CGImageRef CGImageSourceCreateImageAtIndex(CGImageSourceRef src, size_t index, CFDictionaryRef options);

int bn_blend_mode_for_operation(NSCompositingOperation op);
NSImage *bn_asset_catalog_image(NSBundle *bundle, NSString *name);
BOOL bn_asset_catalog_has(NSBundle *bundle, NSString *name);
void bn_draw_symbol(CGContextRef c, const char *name, double x, double y, double w, double h, double r,
                    double g, double b, double a, int flipped);

@implementation NSImageRep {
    NSSize _size;
    NSInteger _wide, _high;
    BOOL _alpha;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSSize)size { return _size; }
- (void)setSize:(NSSize)s { _size = s; }
- (NSInteger)pixelsWide { return _wide; }
- (void)setPixelsWide:(NSInteger)w { _wide = w; }
- (NSInteger)pixelsHigh { return _high; }
- (void)setPixelsHigh:(NSInteger)h { _high = h; }
- (BOOL)hasAlpha { return _alpha; }
- (void)setAlpha:(BOOL)a { _alpha = a; }
- (BOOL)draw { return [self drawInRect:NSMakeRect(0, 0, _size.width, _size.height)]; }
- (BOOL)drawInRect:(NSRect)rect {
    CGImageRef img = [self CGImageForProposedRect:NULL context:nil hints:nil];
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!img || !c) return NO;
    CGContextDrawImage(c, rect, img);
    return YES;
}
- (CGImageRef)CGImageForProposedRect:(NSRect *)r context:(NSGraphicsContext *)c hints:(NSDictionary *)h { return NULL; }
@end

/* A bitmap: either a CGImage it was made from, or pixels of its own (8-bit
 * samples, chunky, rows from the top, alpha last and premultiplied, as
 * AppKit lays them out) that a graphics context can draw into. */
@implementation NSBitmapImageRep {
    CGImageRef _image;
    unsigned char *_data;
    BOOL _ownsData;
    NSInteger _bytesPerRow, _bitsPerPixel, _samplesPerPixel, _bitsPerSample;
    NSUInteger _format; /* kAlphaFirst... */
}
enum { kAlphaFirst = 1 << 0, kAlphaStraight = 1 << 1, kLittle32 = 1 << 9 }; /* NSBitmapFormat */
- (instancetype)initWithCGImage:(CGImageRef)cgImage {
    if ((self = [super init])) {
        _image = CGImageRetain(cgImage);
        self.pixelsWide = (NSInteger)CGImageGetWidth(cgImage);
        self.pixelsHigh = (NSInteger)CGImageGetHeight(cgImage);
        self.size = NSMakeSize(self.pixelsWide, self.pixelsHigh);
        self.alpha = YES;
        _bitsPerSample = 8;
        _samplesPerPixel = 4;
        _bitsPerPixel = 32;
    }
    return self;
}
- (instancetype)initWithBitmapDataPlanes:(unsigned char **)planes pixelsWide:(NSInteger)width
                              pixelsHigh:(NSInteger)height bitsPerSample:(NSInteger)bps
                         samplesPerPixel:(NSInteger)spp hasAlpha:(BOOL)alpha isPlanar:(BOOL)planar
                          colorSpaceName:(NSString *)space bytesPerRow:(NSInteger)rowBytes
                            bitsPerPixel:(NSInteger)pixelBits {
    return [self initWithBitmapDataPlanes:planes pixelsWide:width pixelsHigh:height bitsPerSample:bps samplesPerPixel:spp
                                 hasAlpha:alpha isPlanar:planar colorSpaceName:space bitmapFormat:0 bytesPerRow:rowBytes
                             bitsPerPixel:pixelBits];
}
- (instancetype)initWithBitmapDataPlanes:(unsigned char **)planes pixelsWide:(NSInteger)width
                              pixelsHigh:(NSInteger)height bitsPerSample:(NSInteger)bps
                         samplesPerPixel:(NSInteger)spp hasAlpha:(BOOL)alpha isPlanar:(BOOL)planar
                          colorSpaceName:(NSString *)space bitmapFormat:(NSUInteger)format
                             bytesPerRow:(NSInteger)rowBytes bitsPerPixel:(NSInteger)pixelBits {
    if (format & ~(NSUInteger)(kAlphaFirst | kAlphaStraight | kLittle32)) return nil;
    if (width <= 0 || height <= 0 || bps != 8 || planar || spp < 1 || spp > 4) return nil;
    if (!pixelBits) pixelBits = bps * spp;
    if (pixelBits != 8 * spp && !(pixelBits == 32 && spp == 3)) return nil;
    if (!rowBytes) rowBytes = (width * pixelBits + 7) / 8;
    if ((self = [super init])) {
        self.pixelsWide = width;
        self.pixelsHigh = height;
        self.size = NSMakeSize(width, height);
        self.alpha = alpha;
        _bitsPerSample = bps;
        _samplesPerPixel = spp;
        _bitsPerPixel = pixelBits;
        _bytesPerRow = rowBytes;
        _format = format;
        if (planes && planes[0]) {
            _data = planes[0];
        } else {
            _data = calloc((size_t)height, (size_t)rowBytes);
            if (!_data) return nil;
            _ownsData = YES;
        }
    }
    return self;
}
/* What has been drawn in rect, in the coordinates of the view (or image)
 * being drawn. */
- (instancetype)initWithFocusedViewRect:(NSRect)rect {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    CGImageRef all = c ? CGBitmapContextCreateImage(c) : NULL;
    if (!all) return nil;
    CGRect r = CGRectIntegral(CGContextConvertRectToDeviceSpace(c, rect));
    r.origin.y = (CGFloat)CGImageGetHeight(all) - CGRectGetMaxY(r); /* rows count from the top */
    CGImageRef part = CGImageCreateWithImageInRect(all, r);
    CGImageRelease(all);
    if (!part) return nil;
    if ((self = [self initWithCGImage:part])) self.size = rect.size;
    CGImageRelease(part);
    return self;
}
- (instancetype)initWithData:(NSData *)data {
    CGImageSourceRef src = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    CGImageRef img = src ? CGImageSourceCreateImageAtIndex(src, 0, NULL) : NULL;
    if (src) CFRelease(src);
    if (!img) return nil;
    self = [self initWithCGImage:img];
    CGImageRelease(img);
    return self;
}
+ (instancetype)imageRepWithData:(NSData *)data { return [[self alloc] initWithData:data]; }
- (void)dealloc {
    CGImageRelease(_image);
    if (_ownsData) free(_data);
}
- (NSInteger)bitsPerSample { return _bitsPerSample; }
- (NSInteger)samplesPerPixel { return _samplesPerPixel; }
- (NSInteger)bitsPerPixel { return _bitsPerPixel; }
- (NSUInteger)bitmapFormat { return _format; }
- (BOOL)isPlanar { return NO; }
- (NSInteger)numberOfPlanes { return 1; }
- (NSString *)colorSpaceName { return NSDeviceRGBColorSpace; }
/* Pixels made from the image, for a rep made from one. */
- (void)_bn_makeData {
    if (_data || !_image) return;
    size_t w = (size_t)self.pixelsWide, h = (size_t)self.pixelsHigh;
    _bytesPerRow = (NSInteger)(w * 4);
    _data = calloc(h, w * 4);
    if (!_data) return;
    _ownsData = YES;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(_data, w, h, 8, w * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (c) {
        CGContextDrawImage(c, CGRectMake(0, 0, w, h), _image);
        CGContextRelease(c);
    }
}
- (unsigned char *)bitmapData {
    [self _bn_makeData];
    return _data;
}
- (void)getBitmapDataPlanes:(unsigned char **)planes {
    if (planes) planes[0] = self.bitmapData;
}
- (NSInteger)bytesPerRow {
    [self _bn_makeData];
    return _bytesPerRow;
}
- (NSInteger)bytesPerPlane { return self.bytesPerRow * self.pixelsHigh; }
/* How CoreGraphics reads the pixels. */
- (CGBitmapInfo)_bn_bitmapInfo {
    BOOL first = (_format & kAlphaFirst) != 0, straight = (_format & kAlphaStraight) != 0;
    CGBitmapInfo order = _format & kLittle32 ? kCGBitmapByteOrder32Little : 0;
    if (self.hasAlpha)
        return order | (CGBitmapInfo)(straight ? (first ? kCGImageAlphaFirst : kCGImageAlphaLast)
                                               : (first ? kCGImageAlphaPremultipliedFirst : kCGImageAlphaPremultipliedLast));
    if (_bitsPerPixel != 8 * (_samplesPerPixel < 3 ? 2 : 4)) return kCGImageAlphaNone;
    return order | (CGBitmapInfo)(first ? kCGImageAlphaNoneSkipFirst : kCGImageAlphaNoneSkipLast);
}
- (CGImageRef)CGImage {
    if (!_data) return _image;
    /* Pixels may have been drawn since: an image of them as they are now. */
    CGImageRelease(_image);
    size_t h = (size_t)self.pixelsHigh;
    CFDataRef bytes = CFDataCreate(NULL, _data, (CFIndex)(h * (size_t)_bytesPerRow));
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(bytes);
    CFRelease(bytes);
    CGColorSpaceRef space = _samplesPerPixel < 3 ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB();
    _image = CGImageCreate((size_t)self.pixelsWide, h, 8, (size_t)_bitsPerPixel, (size_t)_bytesPerRow, space,
                           self._bn_bitmapInfo, provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return _image;
}
- (CGImageRef)CGImageForProposedRect:(NSRect *)r context:(NSGraphicsContext *)c hints:(NSDictionary *)h { return self.CGImage; }
/* The colour of a pixel, (0, 0) at the top left. */
- (NSColor *)colorAtX:(NSInteger)x y:(NSInteger)y {
    unsigned char *d = self.bitmapData;
    if (!d || x < 0 || y < 0 || x >= self.pixelsWide || y >= self.pixelsHigh) return nil;
    const unsigned char *p = d + y * _bytesPerRow + x * (_bitsPerPixel / 8);
    /* Where each sample is: the alpha before or after the colours, and the
     * bytes of a little-endian pixel backwards. */
    int colours = _samplesPerPixel < 3 ? 1 : 3, bytes = (int)_bitsPerPixel / 8;
    int lead = (_format & kAlphaFirst) && bytes > colours ? 1 : 0;
    CGFloat v[4];
    for (int i = 0; i <= colours && i < bytes; i++) {
        int at = i == colours ? (lead ? 0 : colours) : lead + i;
        v[i] = p[_format & kLittle32 ? bytes - 1 - at : at] / 255.0;
    }
    CGFloat a = self.hasAlpha ? v[colours] : 1;
    CGFloat k = self.hasAlpha && !(_format & kAlphaStraight) && a > 0 ? 1 / a : 1;
    if (colours == 1) return [NSColor colorWithWhite:fmin(1, v[0] * k) alpha:a];
    return [NSColor colorWithSRGBRed:fmin(1, v[0] * k) green:fmin(1, v[1] * k) blue:fmin(1, v[2] * k) alpha:a];
}

static void png_put32(NSMutableData *d, uint32_t v) {
    uint8_t b[4] = {(uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v};
    [d appendBytes:b length:4];
}
static uint32_t png_crc(const uint8_t *p, size_t n, uint32_t c) {
    static uint32_t table[256];
    if (!table[1]) {
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t v = i;
            for (int k = 0; k < 8; k++) v = v & 1 ? 0xedb88320u ^ (v >> 1) : v >> 1;
            table[i] = v;
        }
    }
    for (size_t i = 0; i < n; i++) c = table[(c ^ p[i]) & 0xff] ^ (c >> 8);
    return c;
}
static void png_chunk(NSMutableData *out, const char *type, NSData *body) {
    png_put32(out, (uint32_t)body.length);
    NSUInteger start = out.length;
    [out appendBytes:type length:4];
    [out appendData:body];
    uint32_t crc = png_crc((const uint8_t *)out.bytes + start, out.length - start, 0xffffffffu) ^ 0xffffffffu;
    png_put32(out, crc);
}
/* A PNG of 8-bit RGBA rows (straight alpha), its pixels stored uncompressed
 * in deflate's stored blocks. */
static NSData *png_encode(const uint8_t *rgba, size_t w, size_t h) {
    NSMutableData *raw = [NSMutableData dataWithCapacity:h * (w * 4 + 1)];
    for (size_t y = 0; y < h; y++) {
        uint8_t filter = 0;
        [raw appendBytes:&filter length:1];
        [raw appendBytes:rgba + y * w * 4 length:w * 4];
    }
    NSMutableData *z = [NSMutableData data];
    uint8_t head[2] = {0x78, 0x01};
    [z appendBytes:head length:2];
    const uint8_t *r = raw.bytes;
    size_t n = raw.length, at = 0;
    uint32_t s1 = 1, s2 = 0;
    for (size_t i = 0; i < n; i++) {
        s1 = (s1 + r[i]) % 65521;
        s2 = (s2 + s1) % 65521;
    }
    do {
        size_t len = n - at > 65535 ? 65535 : n - at;
        uint8_t b[5] = {at + len == n, (uint8_t)len, (uint8_t)(len >> 8), (uint8_t)~len, (uint8_t)(~len >> 8)};
        [z appendBytes:b length:5];
        [z appendBytes:r + at length:len];
        at += len;
    } while (at < n);
    png_put32(z, s2 << 16 | s1);
    NSMutableData *out = [NSMutableData data];
    static const uint8_t sig[8] = {0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'};
    [out appendBytes:sig length:8];
    NSMutableData *ihdr = [NSMutableData data];
    png_put32(ihdr, (uint32_t)w);
    png_put32(ihdr, (uint32_t)h);
    uint8_t rest[5] = {8, 6, 0, 0, 0};
    [ihdr appendBytes:rest length:5];
    png_chunk(out, "IHDR", ihdr);
    png_chunk(out, "IDAT", z);
    png_chunk(out, "IEND", [NSData data]);
    return out;
}
/* Only PNG can be written (NSBitmapImageFileTypePNG). */
- (NSData *)representationUsingType:(NSUInteger)type properties:(NSDictionary *)properties {
    if (type != 4) return nil;
    size_t w = (size_t)self.pixelsWide, h = (size_t)self.pixelsHigh;
    if (!w || !h) return nil;
    uint8_t *rgba = malloc(w * h * 4);
    if (!rgba) return nil;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(rgba, w, h, 8, w * 4, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    CGImageRef img = self.CGImage;
    if (!c || !img) {
        if (c) CGContextRelease(c);
        free(rgba);
        return nil;
    }
    CGContextClearRect(c, CGRectMake(0, 0, w, h));
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), img);
    CGContextRelease(c);
    for (size_t i = 0; i < w * h; i++) {
        uint8_t *p = rgba + i * 4;
        if (p[3] && p[3] < 255)
            for (int k = 0; k < 3; k++) p[k] = (uint8_t)fmin(255, p[k] * 255.0 / p[3] + 0.5);
    }
    NSData *png = png_encode(rgba, w, h);
    free(rgba);
    return png;
}
@end

@implementation NSGraphicsContext (BittenBitmap)
/* Drawing into a bitmap rep's own pixels. */
+ (NSGraphicsContext *)graphicsContextWithBitmapImageRep:(NSBitmapImageRep *)rep {
    unsigned char *data = rep.bitmapData;
    if (!data || rep.bitsPerSample != 8 || rep.samplesPerPixel < 3) return nil;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(data, (size_t)rep.pixelsWide, (size_t)rep.pixelsHigh, 8,
                                           (size_t)rep.bytesPerRow, rgb, rep._bn_bitmapInfo);
    CGColorSpaceRelease(rgb);
    if (!c) return nil;
    NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
    CGContextRelease(c);
    return g;
}
@end

@implementation NSImageSymbolConfiguration {
  @public
    CGFloat _pointSize;
    NSImageSymbolScale _scale;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
+ (instancetype)configurationWithPointSize:(CGFloat)pointSize weight:(NSFontWeight)weight {
    NSImageSymbolConfiguration *c = [self new];
    c->_pointSize = pointSize;
    return c;
}
+ (instancetype)configurationWithPointSize:(CGFloat)pointSize weight:(NSFontWeight)weight scale:(NSImageSymbolScale)scale {
    NSImageSymbolConfiguration *c = [self configurationWithPointSize:pointSize weight:weight];
    c->_scale = scale;
    return c;
}
+ (instancetype)configurationWithScale:(NSImageSymbolScale)scale {
    NSImageSymbolConfiguration *c = [self new];
    c->_scale = scale;
    return c;
}
+ (instancetype)configurationWithTextStyle:(NSString *)style { return [self new]; }
+ (instancetype)configurationWithHierarchicalColor:(NSColor *)color { return [self new]; }
+ (instancetype)configurationWithPaletteColors:(NSArray<NSColor *> *)colors { return [self new]; }
+ (instancetype)configurationPreferringMonochrome { return [self new]; }
+ (instancetype)configurationPreferringHierarchical { return [self new]; }
+ (instancetype)configurationWithTextStyle:(NSString *)style scale:(NSImageSymbolScale)scale {
    NSImageSymbolConfiguration *c = [self new];
    c->_scale = scale;
    return c;
}
+ (instancetype)configurationPreferringMulticolor { return [self new]; }
- (instancetype)configurationByApplyingConfiguration:(NSImageSymbolConfiguration *)other {
    NSImageSymbolConfiguration *c = [NSImageSymbolConfiguration new];
    c->_pointSize = other->_pointSize ?: _pointSize;
    c->_scale = other->_scale ?: _scale;
    return c;
}
@end

static NSMutableDictionary<NSString *, NSImage *> *named_images;

@implementation NSImage {
    NSSize _size;
    BOOL _template;
    NSString *_description, *_name, *_symbol;
    NSMutableArray<NSImageRep *> *_reps;
    BOOL (^_handler)(NSRect);
    BOOL _handlerFlipped;
    NSImageSymbolConfiguration *_symbolConfiguration;
    CGContextRef _focus;
    NSGraphicsContext *_savedContext;
    NSRect _alignmentRect;
    BOOL _hasAlignmentRect;
    NSEdgeInsets _capInsets;
    NSInteger _resizingMode;
    NSColor *_backgroundColor;
}
- (NSRect)alignmentRect { return _hasAlignmentRect ? _alignmentRect : NSMakeRect(0, 0, _size.width, _size.height); }
- (void)setAlignmentRect:(NSRect)r {
    _alignmentRect = r;
    _hasAlignmentRect = YES;
}
- (NSEdgeInsets)capInsets { return _capInsets; }
- (void)setCapInsets:(NSEdgeInsets)i { _capInsets = i; }
- (NSInteger)resizingMode { return _resizingMode; }
- (void)setResizingMode:(NSInteger)m { _resizingMode = m; }
- (BOOL)matchesOnlyOnBestFittingAxis { return NO; }
- (void)setMatchesOnlyOnBestFittingAxis:(BOOL)b {}
- (NSUInteger)cacheMode { return 0; }
- (void)setCacheMode:(NSUInteger)m {}
- (NSColor *)backgroundColor { return _backgroundColor ?: [NSColor clearColor]; }
- (void)setBackgroundColor:(NSColor *)c { _backgroundColor = [c copy]; }
- (BOOL)usesEPSOnResolutionMismatch { return NO; }
- (void)setUsesEPSOnResolutionMismatch:(BOOL)b {}
- (BOOL)prefersColorMatch { return YES; }
- (void)setPrefersColorMatch:(BOOL)b {}
- (BOOL)matchesOnMultipleResolution { return YES; }
- (void)setMatchesOnMultipleResolution:(BOOL)b {}
- (BOOL)isFlipped { return NO; }
- (void)setFlipped:(BOOL)f {}
- (void)recache {}
- (NSImageRep *)bestRepresentationForRect:(NSRect)rect context:(NSGraphicsContext *)c hints:(NSDictionary *)h {
    return _reps.firstObject;
}
- (NSImage *)imageWithLocale:(id)locale { return self; }
- (instancetype)init { return [self initWithSize:NSZeroSize]; }
- (instancetype)initWithSize:(NSSize)size {
    if ((self = [super init])) {
        _size = size;
        _reps = [NSMutableArray array];
    }
    return self;
}
- (void)dealloc {
    if (_focus) CGContextRelease(_focus);
}
- (id)copyWithZone:(NSZone *)zone {
    NSImage *c = [[NSImage alloc] initWithSize:_size];
    c->_template = _template;
    c->_description = _description;
    c->_symbol = _symbol;
    c->_reps = [_reps mutableCopy];
    c->_handler = _handler;
    c->_handlerFlipped = _handlerFlipped;
    c->_symbolConfiguration = _symbolConfiguration;
    return c;
}
- (instancetype)initWithCGImage:(CGImageRef)cgImage size:(NSSize)size {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cgImage];
    if (size.width == 0 && size.height == 0) size = rep.size;
    if ((self = [self initWithSize:size])) [self addRepresentation:rep];
    return self;
}
/* Icon files (.icns): a big-endian "icns" header and (type, length,
 * data) entries. The PNG entries become one representation each, sized in
 * points (types ic11..ic14 and ic10 are @2x), the largest first. Older
 * raw-bitmap entries are skipped. */
static NSImage *bn_icns_image(NSImage *img, NSData *data) {
    const uint8_t *b = data.bytes;
    NSUInteger n = data.length;
    if (n < 8 || memcmp(b, "icns", 4) != 0) return nil;
    struct { char type[5]; CGFloat points; } kinds[] = {
        {"icp4", 16}, {"icp5", 32}, {"icp6", 64}, {"ic07", 128}, {"ic08", 256}, {"ic09", 512},
        {"ic11", 16}, {"ic12", 32}, {"ic13", 128}, {"ic14", 256}, {"ic10", 512},
    };
    NSMutableArray<NSBitmapImageRep *> *reps = [NSMutableArray array];
    CGFloat largest = 0;
    for (NSUInteger i = 8; i + 8 <= n;) {
        uint32_t len = (uint32_t)b[i + 4] << 24 | (uint32_t)b[i + 5] << 16 | (uint32_t)b[i + 6] << 8 | b[i + 7];
        if (len < 8 || i + len > n) break;
        for (size_t k = 0; k < sizeof kinds / sizeof kinds[0]; k++) {
            if (memcmp(b + i, kinds[k].type, 4) != 0 || len < 16 || memcmp(b + i + 8, "\x89PNG", 4) != 0) continue;
            NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:[data subdataWithRange:NSMakeRange(i + 8, len - 8)]];
            if (!rep) break;
            rep.size = NSMakeSize(kinds[k].points, kinds[k].points);
            [reps addObject:rep];
            largest = MAX(largest, kinds[k].points);
            break;
        }
        i += len;
    }
    if (!reps.count) return nil;
    [reps sortUsingComparator:^NSComparisonResult(NSBitmapImageRep *x, NSBitmapImageRep *y) {
        return x.pixelsWide > y.pixelsWide ? NSOrderedAscending : x.pixelsWide < y.pixelsWide ? NSOrderedDescending : NSOrderedSame;
    }];
    if (!(img = [img initWithSize:NSMakeSize(largest, largest)])) return nil;
    for (NSBitmapImageRep *rep in reps) [img addRepresentation:rep];
    return img;
}

extern int uncompress(unsigned char *dest, unsigned long *destLen, const unsigned char *source, unsigned long sourceLen);

static BOOL bn_pdf_parse_box(const char *buf, size_t len, double *x0, double *y0, double *x1, double *y1) {
    const char *p = buf, *end = buf + len;
    while (p < end) {
        const char *m = memmem(p, (size_t)(end - p), "/MediaBox", 9);
        if (!m) break;
        const char *q = m + 9;
        while (q < end && (*q == ' ' || *q == '\t' || *q == '\r' || *q == '\n')) q++;
        if (q < end && *q == '[') {
            q++;
            double v[4];
            int n = 0;
            while (n < 4 && q < end) {
                while (q < end && (*q == ' ' || *q == '\t' || *q == '\r' || *q == '\n')) q++;
                char *nxt = NULL;
                v[n] = strtod(q, &nxt);
                if (nxt == q) break;
                q = nxt;
                n++;
            }
            if (n == 4 && v[2] > v[0] && v[3] > v[1]) {
                *x0 = v[0]; *y0 = v[1]; *x1 = v[2]; *y1 = v[3];
                return YES;
            }
        }
        p = m + 9;
    }
    /* Fallback: look for indirect MediaBox array "[ 0 0 W H ]" right after "/MediaBox N 0 R" */
    if (memmem(buf, len, "/MediaBox", 9)) {
        const char *q = buf;
        while (q < end) {
            const char *br = memchr(q, '[', (size_t)(end - q));
            if (!br) break;
            const char *r = br + 1;
            double v[4];
            int n = 0;
            while (n < 4 && r < end) {
                while (r < end && (*r == ' ' || *r == '\t' || *r == '\r' || *r == '\n')) r++;
                char *nxt = NULL;
                v[n] = strtod(r, &nxt);
                if (nxt == r) break;
                r = nxt;
                n++;
            }
            while (r < end && (*r == ' ' || *r == '\t' || *r == '\r' || *r == '\n')) r++;
            if (n == 4 && r < end && *r == ']' && v[0] == 0 && v[1] == 0 && v[2] > 0 && v[3] > 0 && v[2] <= 4096 && v[3] <= 4096) {
                *x0 = v[0]; *y0 = v[1]; *x1 = v[2]; *y1 = v[3];
                return YES;
            }
            q = br + 1;
        }
    }
    return NO;
}

static void bn_pdf_collect_extgstate(const char *buf, size_t len, NSMutableDictionary<NSString *, NSNumber *> *gsAlpha) {
    const char *p = buf, *end = buf + len;
    const char *eg = memmem(p, len, "/ExtGState", 10);
    if (!eg) return;
    p = eg + 10;
    while (p < end) {
        if (p + 2 <= end && p[0] == '>' && p[1] == '>') break;
        if (*p == '/') {
            const char *ns = p + 1;
            const char *ne = ns;
            while (ne < end && !isspace((unsigned char)*ne) && *ne != '<' && *ne != '>' && *ne != '/' && *ne != '[') ne++;
            const char *q = ne;
            while (q < end && isspace((unsigned char)*q)) q++;
            if (q + 2 <= end && q[0] == '<' && q[1] == '<') {
                const char *close = memmem(q + 2, (size_t)(end - (q + 2)), ">>", 2);
                if (close) {
                    const char *ca = memmem(q + 2, (size_t)(close - (q + 2)), "/ca", 3);
                    if (!ca) ca = memmem(q + 2, (size_t)(close - (q + 2)), "/CA", 3);
                    if (ca) {
                        double a = strtod(ca + 3, NULL);
                        if (a >= 0.0 && a <= 1.0 && ne > ns) {
                            NSString *k = [[NSString alloc] initWithBytes:ns length:(NSUInteger)(ne - ns) encoding:NSUTF8StringEncoding];
                            if (k) gsAlpha[k] = @(a);
                        }
                    }
                    p = close + 2;
                    continue;
                }
            }
        }
        p++;
    }
}

static void bn_pdf_exec_stream(CGContextRef ctx, const char *s, size_t len, NSDictionary<NSString *, NSNumber *> *gsAlpha) {
    double stk[32];
    int sp = 0;
    char lastName[64] = {0};
    double curX = 0, curY = 0;
    const char *p = s, *end = s + len;
    while (p < end) {
        while (p < end && (isspace((unsigned char)*p) || *p == '[' || *p == ']')) p++;
        if (p >= end) break;
        if (*p == '%') {
            while (p < end && *p != '\n' && *p != '\r') p++;
            continue;
        }
        if (*p == '<' || *p == '>' || *p == '(' || *p == ')') { p++; continue; }
        if (*p == '/') {
            p++;
            size_t n = 0;
            while (p < end && !isspace((unsigned char)*p) && *p != '/' && *p != '[' && *p != ']' && *p != '<' && *p != '>') {
                if (n + 1 < sizeof lastName) lastName[n++] = *p;
                p++;
            }
            lastName[n] = '\0';
            continue;
        }
        if ((*p >= '0' && *p <= '9') || *p == '-' || *p == '+' || *p == '.') {
            char *nxt = NULL;
            double v = strtod(p, &nxt);
            if (nxt > p) {
                if (sp < 32) stk[sp++] = v;
                p = nxt;
                continue;
            }
        }
        const char *os = p;
        while (p < end && !isspace((unsigned char)*p) && *p != '/' && *p != '[' && *p != ']' && *p != '<' && *p != '>' && *p != '%') p++;
        size_t olen = (size_t)(p - os);
        if (olen == 0) { p++; continue; }
        if (olen == 1 && os[0] == 'q') {
            CGContextSaveGState(ctx);
        } else if (olen == 1 && os[0] == 'Q') {
            CGContextRestoreGState(ctx);
        } else if (olen == 2 && memcmp(os, "cm", 2) == 0 && sp >= 6) {
            CGContextConcatCTM(ctx, CGAffineTransformMake(stk[sp-6], stk[sp-5], stk[sp-4], stk[sp-3], stk[sp-2], stk[sp-1]));
        } else if (olen == 1 && os[0] == 'm' && sp >= 2) {
            curX = stk[sp-2]; curY = stk[sp-1];
            CGContextMoveToPoint(ctx, curX, curY);
        } else if (olen == 1 && os[0] == 'l' && sp >= 2) {
            curX = stk[sp-2]; curY = stk[sp-1];
            CGContextAddLineToPoint(ctx, curX, curY);
        } else if (olen == 1 && os[0] == 'c' && sp >= 6) {
            curX = stk[sp-2]; curY = stk[sp-1];
            CGContextAddCurveToPoint(ctx, stk[sp-6], stk[sp-5], stk[sp-4], stk[sp-3], curX, curY);
        } else if (olen == 1 && os[0] == 'v' && sp >= 4) {
            double nx = stk[sp-2], ny = stk[sp-1];
            CGContextAddCurveToPoint(ctx, curX, curY, stk[sp-4], stk[sp-3], nx, ny);
            curX = nx; curY = ny;
        } else if (olen == 1 && os[0] == 'y' && sp >= 4) {
            curX = stk[sp-2]; curY = stk[sp-1];
            CGContextAddCurveToPoint(ctx, stk[sp-4], stk[sp-3], curX, curY, curX, curY);
        } else if (olen == 1 && os[0] == 'h') {
            CGContextClosePath(ctx);
        } else if (olen == 2 && memcmp(os, "re", 2) == 0 && sp >= 4) {
            CGContextAddRect(ctx, CGRectMake(stk[sp-4], stk[sp-3], stk[sp-2], stk[sp-1]));
        } else if ((olen == 1 && (os[0] == 'f' || os[0] == 'F'))) {
            CGContextFillPath(ctx);
        } else if (olen == 2 && memcmp(os, "f*", 2) == 0) {
            CGContextEOFillPath(ctx);
        } else if (olen == 1 && os[0] == 'S') {
            CGContextStrokePath(ctx);
        } else if (olen == 1 && os[0] == 's') {
            CGContextClosePath(ctx); CGContextStrokePath(ctx);
        } else if (olen == 1 && os[0] == 'B') {
            CGContextDrawPath(ctx, kCGPathFillStroke);
        } else if (olen == 2 && memcmp(os, "B*", 2) == 0) {
            CGContextDrawPath(ctx, kCGPathEOFillStroke);
        } else if (olen == 1 && os[0] == 'b') {
            CGContextClosePath(ctx); CGContextDrawPath(ctx, kCGPathFillStroke);
        } else if (olen == 2 && memcmp(os, "b*", 2) == 0) {
            CGContextClosePath(ctx); CGContextDrawPath(ctx, kCGPathEOFillStroke);
        } else if (olen == 1 && os[0] == 'n') {
            CGContextBeginPath(ctx);
        } else if (olen == 1 && os[0] == 'W') {
            CGContextClip(ctx);
        } else if (olen == 2 && memcmp(os, "W*", 2) == 0) {
            CGContextEOClip(ctx);
        } else if (olen == 1 && os[0] == 'g' && sp >= 1) {
            double g = stk[sp-1];
            CGContextSetRGBFillColor(ctx, g, g, g, 1.0);
        } else if (olen == 1 && os[0] == 'G' && sp >= 1) {
            double g = stk[sp-1];
            CGContextSetRGBStrokeColor(ctx, g, g, g, 1.0);
        } else if (olen == 2 && memcmp(os, "rg", 2) == 0 && sp >= 3) {
            CGContextSetRGBFillColor(ctx, stk[sp-3], stk[sp-2], stk[sp-1], 1.0);
        } else if (olen == 2 && memcmp(os, "RG", 2) == 0 && sp >= 3) {
            CGContextSetRGBStrokeColor(ctx, stk[sp-3], stk[sp-2], stk[sp-1], 1.0);
        } else if ((olen == 2 && memcmp(os, "sc", 2) == 0) || (olen == 3 && memcmp(os, "scn", 3) == 0)) {
            if (sp >= 3) CGContextSetRGBFillColor(ctx, stk[sp-3], stk[sp-2], stk[sp-1], 1.0);
            else if (sp >= 1) CGContextSetRGBFillColor(ctx, stk[sp-1], stk[sp-1], stk[sp-1], 1.0);
        } else if ((olen == 2 && memcmp(os, "SC", 2) == 0) || (olen == 3 && memcmp(os, "SCN", 3) == 0)) {
            if (sp >= 3) CGContextSetRGBStrokeColor(ctx, stk[sp-3], stk[sp-2], stk[sp-1], 1.0);
            else if (sp >= 1) CGContextSetRGBStrokeColor(ctx, stk[sp-1], stk[sp-1], stk[sp-1], 1.0);
        } else if (olen == 1 && os[0] == 'w' && sp >= 1) {
            CGContextSetLineWidth(ctx, stk[sp-1]);
        } else if (olen == 2 && memcmp(os, "gs", 2) == 0 && lastName[0]) {
            NSNumber *a = gsAlpha[[NSString stringWithUTF8String:lastName]];
            if (a) CGContextSetAlpha(ctx, a.doubleValue);
        }
        sp = 0;
    }
}

static NSImage *bn_pdf_image(NSImage *img, NSData *data) {
    const char *bytes = data.bytes;
    size_t len = data.length;
    double x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    BOOL haveBox = bn_pdf_parse_box(bytes, len, &x0, &y0, &x1, &y1);
    NSMutableDictionary<NSString *, NSNumber *> *gsAlpha = [NSMutableDictionary dictionary];
    bn_pdf_collect_extgstate(bytes, len, gsAlpha);

    NSMutableArray<NSData *> *drawStreams = [NSMutableArray array];
    const char *p = bytes, *end = bytes + len;
    while (p < end) {
        const char *st = memmem(p, (size_t)(end - p), "stream", 6);
        if (!st) break;
        const char *s0 = st + 6;
        if (s0 < end && *s0 == '\r') s0++;
        if (s0 < end && *s0 == '\n') s0++;
        else { p = st + 6; continue; }
        const char *es = memmem(s0, (size_t)(end - s0), "endstream", 9);
        if (!es) break;
        size_t slen = (size_t)(es - s0);
        while (slen > 0 && (s0[slen - 1] == '\n' || s0[slen - 1] == '\r')) slen--;

        const char *dec = s0;
        size_t dlen = slen;
        unsigned char *allocBuf = NULL;
        if (slen >= 2 && (unsigned char)s0[0] == 0x78) {
            unsigned long cap = slen * 8 + 4096;
            if (cap > 524288) cap = 524288;
            for (int tries = 0; tries < 3; tries++) {
                allocBuf = malloc(cap);
                if (!allocBuf) break;
                unsigned long outLen = cap;
                if (uncompress(allocBuf, &outLen, (const unsigned char *)s0, (unsigned long)slen) == 0) {
                    dec = (const char *)allocBuf;
                    dlen = (size_t)outLen;
                    break;
                }
                free(allocBuf);
                allocBuf = NULL;
                if (cap >= 524288) break;
                cap *= 4;
                if (cap > 524288) cap = 524288;
            }
        }
        if (!haveBox) haveBox = bn_pdf_parse_box(dec, dlen, &x0, &y0, &x1, &y1);
        bn_pdf_collect_extgstate(dec, dlen, gsAlpha);
        if (dlen > 4 && !memmem(dec, dlen < 256 ? dlen : 256, "/Type", 5) &&
            (memmem(dec, dlen, " m\n", 3) || memmem(dec, dlen, " m ", 3) ||
             memmem(dec, dlen, " re", 3) || memmem(dec, dlen, " c\n", 3))) {
            [drawStreams addObject:[NSData dataWithBytes:dec length:dlen]];
        }
        free(allocBuf);
        p = es + 9;
    }

    double mw = haveBox ? (x1 - x0) : 22.0;
    double mh = haveBox ? (y1 - y0) : 22.0;
    if (mw < 1) mw = 22.0;
    if (mh < 1) mh = 22.0;
    if (mw > 1024) mw = 1024;
    if (mh > 1024) mh = 1024;

    double scale = (mw <= 64 && mh <= 64) ? 2.0 : 1.0;
    size_t pw = (size_t)ceil(mw * scale);
    size_t ph = (size_t)ceil(mh * scale);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, pw, ph, 8, pw * 4, rgb,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(rgb);
    if (!ctx) return [img initWithSize:NSMakeSize(mw, mh)];
    CGContextScaleCTM(ctx, scale, scale);
    CGContextTranslateCTM(ctx, -x0, -y0);
    CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
    CGContextSetRGBStrokeColor(ctx, 0, 0, 0, 1);
    for (NSData *st in drawStreams)
        bn_pdf_exec_stream(ctx, st.bytes, st.length, gsAlpha);
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!(img = [img initWithSize:NSMakeSize(mw, mh)])) {
        if (cg) CGImageRelease(cg);
        return nil;
    }
    if (cg) {
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cg];
        CGImageRelease(cg);
        if (rep) {
            rep.size = NSMakeSize(mw, mh);
            [img addRepresentation:rep];
        }
    }
    return img;
}

- (instancetype)initWithData:(NSData *)data {
    if (data.length >= 8 && memcmp(data.bytes, "icns", 4) == 0) return bn_icns_image(self, data);
    if (data.length >= 5 && memcmp(data.bytes, "%PDF-", 5) == 0) return bn_pdf_image(self, data);
    NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:data];
    if (!rep) return nil;
    if ((self = [self initWithSize:rep.size])) [self addRepresentation:rep];
    return self;
}
- (instancetype)initWithContentsOfFile:(NSString *)file { return [self initWithData:[NSData dataWithContentsOfFile:file]]; }
- (instancetype)initWithContentsOfURL:(NSURL *)url { return [self initWithData:(url.isFileURL ? [NSData dataWithContentsOfFile:url.path] : nil)]; }
- (instancetype)initByReferencingFile:(NSString *)file { return [self initWithContentsOfFile:file]; }
- (instancetype)initByReferencingURL:(NSURL *)url { return [self initWithContentsOfURL:url]; }

/* Whether a bundle's Assets.car names an asset: O(1) lookup in the parsed
 * catalog's FACETKEYS table. */
static BOOL asset_catalog_has(NSBundle *bundle, NSString *name) {
    return bn_asset_catalog_has(bundle, name);
}
NSImageName const NSImageNameTouchBarAddDetailTemplate = @"NSTouchBarAddDetailTemplate";
NSImageName const NSImageNameTouchBarAddTemplate = @"NSTouchBarAddTemplate";
NSImageName const NSImageNameTouchBarAlarmTemplate = @"NSTouchBarAlarmTemplate";
NSImageName const NSImageNameTouchBarAudioInputMuteTemplate = @"NSTouchBarAudioInputMuteTemplate";
NSImageName const NSImageNameTouchBarAudioInputTemplate = @"NSTouchBarAudioInputTemplate";
NSImageName const NSImageNameTouchBarAudioOutputMuteTemplate = @"NSTouchBarAudioOutputMuteTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeHighTemplate = @"NSTouchBarAudioOutputVolumeHighTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeLowTemplate = @"NSTouchBarAudioOutputVolumeLowTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeMediumTemplate = @"NSTouchBarAudioOutputVolumeMediumTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeOffTemplate = @"NSTouchBarAudioOutputVolumeOffTemplate";
NSImageName const NSImageNameTouchBarBookmarksTemplate = @"NSTouchBarBookmarksTemplate";
NSImageName const NSImageNameTouchBarColorPickerFill = @"NSTouchBarColorPickerFill";
NSImageName const NSImageNameTouchBarCommunicationAudioTemplate = @"NSTouchBarCommunicationAudioTemplate";
NSImageName const NSImageNameTouchBarComposeTemplate = @"NSTouchBarComposeTemplate";
NSImageName const NSImageNameTouchBarDeleteTemplate = @"NSTouchBarDeleteTemplate";
NSImageName const NSImageNameTouchBarDownloadTemplate = @"NSTouchBarDownloadTemplate";
NSImageName const NSImageNameTouchBarEnterFullScreenTemplate = @"NSTouchBarEnterFullScreenTemplate";
NSImageName const NSImageNameTouchBarExitFullScreenTemplate = @"NSTouchBarExitFullScreenTemplate";
NSImageName const NSImageNameTouchBarFastForwardTemplate = @"NSTouchBarFastForwardTemplate";
NSImageName const NSImageNameTouchBarFolderCopyToTemplate = @"NSTouchBarFolderCopyToTemplate";
NSImageName const NSImageNameTouchBarFolderMoveToTemplate = @"NSTouchBarFolderMoveToTemplate";
NSImageName const NSImageNameTouchBarFolderTemplate = @"NSTouchBarFolderTemplate";
NSImageName const NSImageNameTouchBarGetInfoTemplate = @"NSTouchBarGetInfoTemplate";
NSImageName const NSImageNameTouchBarGoBackTemplate = @"NSTouchBarGoBackTemplate";
NSImageName const NSImageNameTouchBarGoDownTemplate = @"NSTouchBarGoDownTemplate";
NSImageName const NSImageNameTouchBarGoForwardTemplate = @"NSTouchBarGoForwardTemplate";
NSImageName const NSImageNameTouchBarGoUpTemplate = @"NSTouchBarGoUpTemplate";
NSImageName const NSImageNameTouchBarHistoryTemplate = @"NSTouchBarHistoryTemplate";
NSImageName const NSImageNameTouchBarListViewTemplate = @"NSTouchBarListViewTemplate";
NSImageName const NSImageNameTouchBarNewFolderTemplate = @"NSTouchBarNewFolderTemplate";
NSImageName const NSImageNameTouchBarOpenInBrowserTemplate = @"NSTouchBarOpenInBrowserTemplate";
NSImageName const NSImageNameTouchBarPauseTemplate = @"NSTouchBarPauseTemplate";
NSImageName const NSImageNameTouchBarPlayheadTemplate = @"NSTouchBarPlayheadTemplate";
NSImageName const NSImageNameTouchBarPlayPauseTemplate = @"NSTouchBarPlayPauseTemplate";
NSImageName const NSImageNameTouchBarPlayTemplate = @"NSTouchBarPlayTemplate";
NSImageName const NSImageNameTouchBarQuickLookTemplate = @"NSTouchBarQuickLookTemplate";
NSImageName const NSImageNameTouchBarRecordStartTemplate = @"NSTouchBarRecordStartTemplate";
NSImageName const NSImageNameTouchBarRecordStopTemplate = @"NSTouchBarRecordStopTemplate";
NSImageName const NSImageNameTouchBarRefreshTemplate = @"NSTouchBarRefreshTemplate";
NSImageName const NSImageNameTouchBarRewindTemplate = @"NSTouchBarRewindTemplate";
NSImageName const NSImageNameTouchBarRotateLeftTemplate = @"NSTouchBarRotateLeftTemplate";
NSImageName const NSImageNameTouchBarRotateRightTemplate = @"NSTouchBarRotateRightTemplate";
NSImageName const NSImageNameTouchBarSearchTemplate = @"NSTouchBarSearchTemplate";
NSImageName const NSImageNameTouchBarShareTemplate = @"NSTouchBarShareTemplate";
NSImageName const NSImageNameTouchBarSidebarTemplate = @"NSTouchBarSidebarTemplate";
NSImageName const NSImageNameTouchBarSkipAheadTemplate = @"NSTouchBarSkipAheadTemplate";
NSImageName const NSImageNameTouchBarSkipBackTemplate = @"NSTouchBarSkipBackTemplate";
NSImageName const NSImageNameTouchBarSkipToEndTemplate = @"NSTouchBarSkipToEndTemplate";
NSImageName const NSImageNameTouchBarSkipToStartTemplate = @"NSTouchBarSkipToStartTemplate";
NSImageName const NSImageNameTouchBarSlideshowTemplate = @"NSTouchBarSlideshowTemplate";
NSImageName const NSImageNameTouchBarTagIconTemplate = @"NSTouchBarTagIconTemplate";
NSImageName const NSImageNameTouchBarTextBoldTemplate = @"NSTouchBarTextBoldTemplate";
NSImageName const NSImageNameTouchBarTextBoxTemplate = @"NSTouchBarTextBoxTemplate";
NSImageName const NSImageNameTouchBarTextCenterAlignTemplate = @"NSTouchBarTextCenterAlignTemplate";
NSImageName const NSImageNameTouchBarTextItalicTemplate = @"NSTouchBarTextItalicTemplate";
NSImageName const NSImageNameTouchBarTextJustifiedAlignTemplate = @"NSTouchBarTextJustifiedAlignTemplate";
NSImageName const NSImageNameTouchBarTextLeftAlignTemplate = @"NSTouchBarTextLeftAlignTemplate";
NSImageName const NSImageNameTouchBarTextListTemplate = @"NSTouchBarTextListTemplate";
NSImageName const NSImageNameTouchBarTextRightAlignTemplate = @"NSTouchBarTextRightAlignTemplate";
NSImageName const NSImageNameTouchBarTextStrikethroughTemplate = @"NSTouchBarTextStrikethroughTemplate";
NSImageName const NSImageNameTouchBarTextUnderlineTemplate = @"NSTouchBarTextUnderlineTemplate";
NSImageName const NSImageNameTouchBarUserAddTemplate = @"NSTouchBarUserAddTemplate";
NSImageName const NSImageNameTouchBarUserGroupTemplate = @"NSTouchBarUserGroupTemplate";
NSImageName const NSImageNameTouchBarUserTemplate = @"NSTouchBarUserTemplate";
NSImageName const NSImageNameTouchBarVolumeDownTemplate = @"NSTouchBarVolumeDownTemplate";
NSImageName const NSImageNameTouchBarVolumeUpTemplate = @"NSTouchBarVolumeUpTemplate";

/* The marks and arrows of menus, by the names AppKit keeps them under, and
 * the background of a chosen item. */
static NSImage *menu_image(NSString *name) {
    static NSDictionary<NSString *, NSArray *> *shapes; /* points of a 9 point square, to fill or, if open, to stroke */
    if (!shapes)
        shapes = @{
            @"NSMenuSubmenu" : @[ @2, @1, @2, @8, @8, @4.5 ],
            @"NSMenuSubmenuLeft" : @[ @7, @1, @7, @8, @1, @4.5 ],
            @"NSMenuScrollDown" : @[ @1, @7, @8, @7, @4.5, @1.5 ],
            @"NSMenuScrollUp" : @[ @1, @2, @8, @2, @4.5, @7.5 ],
            @"NSMenuMixedState" : @[ @1, @4, @8, @4, @8, @5.5, @1, @5.5 ],
            @"NSMenuCheckmark" : @[ @1, @4, @3.5, @1, @8, @8, @3.5, @3 ],
            @"NSMenuItemSelection" : @[ @0, @0, @9, @0, @9, @9, @0, @9 ],
        };
    NSArray<NSNumber *> *points = shapes[name];
    if (!points) return nil;
    BOOL selection = [name isEqualToString:@"NSMenuItemSelection"];
    NSImage *image = [NSImage imageWithSize:NSMakeSize(9, 9) flipped:NO drawingHandler:^BOOL(NSRect r) {
        NSBezierPath *path = [NSBezierPath bezierPath];
        for (NSUInteger i = 0; i < points.count; i += 2) {
            NSPoint p = NSMakePoint(r.origin.x + points[i].doubleValue * r.size.width / 9, r.origin.y + points[i + 1].doubleValue * r.size.height / 9);
            if (i) [path lineToPoint:p];
            else [path moveToPoint:p];
        }
        [path closePath];
        [selection ? NSColor.selectedContentBackgroundColor : NSColor.blackColor setFill];
        [path fill];
        return YES;
    }];
    image.template = !selection;
    return image;
}

/* Names looked up and not found: asked again, they cost nothing (until
 * an image takes the name). */
static NSMutableSet<NSString *> *missing_images;
+ (NSImage *)imageNamed:(NSImageName)name {
    if (!name) return nil;
    NSImage *cached = named_images[name];
    if (cached) return cached;
    if ([missing_images containsObject:name]) return nil;
    NSBundle *b = [NSBundle mainBundle];
    NSString *path = nil;
    for (NSString *ext in @[ @"png", @"tiff", @"jpg", @"icns", @"pdf" ]) {
        path = [b pathForResource:name ofType:ext];
        if (path) break;
    }
    if (!path && name.pathExtension.length) path = [b pathForResource:name ofType:nil];
    NSImage *img = path ? [[NSImage alloc] initWithContentsOfFile:path] : nil;
    if (!img) img = bn_asset_catalog_image(b, name);
    if (!img && asset_catalog_has(b, name)) {
        /* Named in the catalog but not decodable here (a vector rendition):
         * an empty image of the usual icon size stands in (callers may rely
         * on the image existing, as it does on macOS). */
        img = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
    }
    if (!img) img = menu_image(name);
    if (!img) {
        static NSDictionary<NSString *, NSString *> *nsTemplateToSymbol;
        if (!nsTemplateToSymbol) {
            nsTemplateToSymbol = @{
                @"NSShareTemplate" : @"square.and.arrow.up",
                @"NSQuickLookTemplate" : @"eye",
                @"NSActionTemplate" : @"gearshape",
                @"NSAddTemplate" : @"plus",
                @"NSRemoveTemplate" : @"minus",
                @"NSRefreshTemplate" : @"arrow.clockwise",
                @"NSRefreshFreestandingTemplate" : @"arrow.clockwise",
                @"NSStopProgressTemplate" : @"xmark",
                @"NSStopProgressFreestandingTemplate" : @"xmark.circle",
                @"NSInfo" : @"info.circle",
                @"NSFolder" : @"folder",
                @"NSTrashEmpty" : @"trash",
                @"NSTrashFull" : @"trash.fill",
                @"NSPreferencesGeneral" : @"gearshape",
                @"NSAdvanced" : @"slider.horizontal.3",
                @"NSUserAccounts" : @"person.2",
                @"NSGoBackTemplate" : @"chevron.left",
                @"NSGoForwardTemplate" : @"chevron.right",
                @"NSGoLeftTemplate" : @"chevron.left",
                @"NSGoRightTemplate" : @"chevron.right",
                @"NSRevealFreestandingTemplate" : @"magnifyingglass",
                @"NSFollowLinkFreestandingTemplate" : @"arrow.right.circle",
                @"NSInvalidDataFreestandingTemplate" : @"exclamationmark.circle",
                @"NSLockLockedTemplate" : @"lock.fill",
                @"NSSecurity" : @"lock.fill",
                @"NSLockUnlockedTemplate" : @"lock.open",
                @"NSTouchBarAddDetailTemplate" : @"plus.circle",
                @"NSTouchBarAddTemplate" : @"plus",
                @"NSTouchBarAlarmTemplate" : @"clock",
                @"NSTouchBarAudioInputMuteTemplate" : @"speaker.slash",
                @"NSTouchBarAudioInputTemplate" : @"speaker",
                @"NSTouchBarAudioOutputMuteTemplate" : @"speaker.slash",
                @"NSTouchBarAudioOutputVolumeHighTemplate" : @"speaker.wave.3",
                @"NSTouchBarAudioOutputVolumeLowTemplate" : @"speaker.wave.1",
                @"NSTouchBarAudioOutputVolumeMediumTemplate" : @"speaker.wave.2",
                @"NSTouchBarAudioOutputVolumeOffTemplate" : @"speaker.slash",
                @"NSTouchBarBookmarksTemplate" : @"star",
                @"NSTouchBarColorPickerFill" : @"square.fill",
                @"NSTouchBarCommunicationAudioTemplate" : @"speaker",
                @"NSTouchBarComposeTemplate" : @"square.and.pencil",
                @"NSTouchBarDeleteTemplate" : @"trash",
                @"NSTouchBarDownloadTemplate" : @"arrow.down.circle",
                @"NSTouchBarEnterFullScreenTemplate" : @"arrow.up.left.and.arrow.down.right",
                @"NSTouchBarExitFullScreenTemplate" : @"arrow.down.right.and.arrow.up.left",
                @"NSTouchBarFastForwardTemplate" : @"forward.fill",
                @"NSTouchBarFolderCopyToTemplate" : @"folder",
                @"NSTouchBarFolderMoveToTemplate" : @"folder",
                @"NSTouchBarFolderTemplate" : @"folder",
                @"NSTouchBarGetInfoTemplate" : @"info.circle",
                @"NSTouchBarGoBackTemplate" : @"chevron.left",
                @"NSTouchBarGoDownTemplate" : @"chevron.down",
                @"NSTouchBarGoForwardTemplate" : @"chevron.right",
                @"NSTouchBarGoUpTemplate" : @"chevron.up",
                @"NSTouchBarHistoryTemplate" : @"clock",
                @"NSTouchBarIconViewTemplate" : @"square.grid.2x2",
                @"NSTouchBarListViewTemplate" : @"list.bullet",
                @"NSTouchBarNewFolderTemplate" : @"folder",
                @"NSTouchBarOpenInBrowserTemplate" : @"arrow.up.right",
                @"NSTouchBarPauseTemplate" : @"pause.fill",
                @"NSTouchBarPlayheadTemplate" : @"play.fill",
                @"NSTouchBarPlayPauseTemplate" : @"play.fill",
                @"NSTouchBarPlayTemplate" : @"play.fill",
                @"NSTouchBarQuickLookTemplate" : @"eye",
                @"NSTouchBarRecordStartTemplate" : @"circle.fill",
                @"NSTouchBarRecordStopTemplate" : @"stop.fill",
                @"NSTouchBarRefreshTemplate" : @"arrow.clockwise",
                @"NSTouchBarRewindTemplate" : @"backward.fill",
                @"NSTouchBarRotateLeftTemplate" : @"arrow.counterclockwise",
                @"NSTouchBarRotateRightTemplate" : @"arrow.clockwise",
                @"NSTouchBarSearchTemplate" : @"magnifyingglass",
                @"NSTouchBarShareTemplate" : @"square.and.arrow.up",
                @"NSTouchBarSidebarTemplate" : @"sidebar.left",
                @"NSTouchBarSkipAheadTemplate" : @"forward.end.fill",
                @"NSTouchBarSkipBackTemplate" : @"backward.end.fill",
                @"NSTouchBarSkipToEndTemplate" : @"forward.end.fill",
                @"NSTouchBarSkipToStartTemplate" : @"backward.end.fill",
                @"NSTouchBarSlideshowTemplate" : @"play.rectangle",
                @"NSTouchBarTagIconTemplate" : @"tag",
                @"NSTouchBarTextBoldTemplate" : @"bold",
                @"NSTouchBarTextBoxTemplate" : @"textformat",
                @"NSTouchBarTextCenterAlignTemplate" : @"text.aligncenter",
                @"NSTouchBarTextItalicTemplate" : @"italic",
                @"NSTouchBarTextJustifiedAlignTemplate" : @"text.justify",
                @"NSTouchBarTextLeftAlignTemplate" : @"text.alignleft",
                @"NSTouchBarTextListTemplate" : @"list.bullet",
                @"NSTouchBarTextRightAlignTemplate" : @"text.alignright",
                @"NSTouchBarTextStrikethroughTemplate" : @"strikethrough",
                @"NSTouchBarTextUnderlineTemplate" : @"underline",
                @"NSTouchBarUserAddTemplate" : @"person.badge.plus",
                @"NSTouchBarUserGroupTemplate" : @"person.2",
                @"NSTouchBarUserTemplate" : @"person",
                @"NSTouchBarVolumeDownTemplate" : @"speaker.wave.1",
                @"NSTouchBarVolumeUpTemplate" : @"speaker.wave.3",
            };
        }
        NSString *sym = nsTemplateToSymbol[name];
        if (sym) img = [NSImage imageWithSystemSymbolName:sym accessibilityDescription:name];
    }
    if (!img) {
        if (!missing_images) missing_images = [NSMutableSet set];
        [missing_images addObject:[name copy]];
        return nil;
    }
    img->_name = [name copy];
    if (!named_images) named_images = [NSMutableDictionary dictionary];
    named_images[name] = img;
    return img;
}
+ (instancetype)imageWithSystemSymbolName:(NSString *)name accessibilityDescription:(NSString *)description {
    if (!name) return nil;
    NSImage *img = [[self alloc] initWithSize:NSMakeSize(16, 16)];
    img->_symbol = [name copy];
    img->_description = [description copy];
    img->_template = YES;
    return img;
}
+ (instancetype)imageWithSystemSymbolName:(NSString *)name variableValue:(double)value
                 accessibilityDescription:(NSString *)description {
    return [self imageWithSystemSymbolName:name accessibilityDescription:description];
}
+ (instancetype)imageWithSymbolName:(NSString *)name variableValue:(double)value {
    return [self imageWithSystemSymbolName:name accessibilityDescription:nil];
}
+ (instancetype)imageWithSize:(NSSize)size flipped:(BOOL)flipped drawingHandler:(BOOL (^)(NSRect))handler {
    NSImage *img = [[self alloc] initWithSize:size];
    img->_handler = [handler copy];
    img->_handlerFlipped = flipped;
    return img;
}
- (NSSize)size { return _size; }
- (void)setSize:(NSSize)s { _size = s; }
- (BOOL)isTemplate { return _template; }
- (void)setTemplate:(BOOL)t { _template = t; }
- (NSString *)accessibilityDescription { return _description; }
- (void)setAccessibilityDescription:(NSString *)d { _description = [d copy]; }
- (NSArray<NSImageRep *> *)representations { return [_reps copy]; }
- (BOOL)isValid { return _reps.count || _handler || _symbol || (_size.width > 0 && _size.height > 0); }
- (NSImageName)name { return _name; }
- (BOOL)setName:(NSImageName)n {
    if (n) [missing_images removeObject:n];
    if (_name) [named_images removeObjectForKey:_name];
    _name = [n copy];
    if (n) {
        if (!named_images) named_images = [NSMutableDictionary dictionary];
        named_images[n] = self;
    }
    return YES;
}
- (void)addRepresentation:(NSImageRep *)rep {
    if (!rep) return;
    [_reps addObject:rep];
    /* an image made without a size has its first representation's */
    if (_size.width <= 0 || _size.height <= 0) _size = rep.size;
}
- (void)addRepresentations:(NSArray<NSImageRep *> *)reps {
    for (NSImageRep *rep in reps) [self addRepresentation:rep];
}
- (void)removeRepresentation:(NSImageRep *)rep { [_reps removeObjectIdenticalTo:rep]; }
- (NSImageSymbolConfiguration *)symbolConfiguration { return _symbolConfiguration ?: [NSImageSymbolConfiguration new]; }
- (NSImage *)imageWithSymbolConfiguration:(NSImageSymbolConfiguration *)configuration {
    NSImage *c = [self copy];
    c->_symbolConfiguration = configuration;
    if (configuration && configuration->_pointSize > 0)
        c->_size = NSMakeSize(configuration->_pointSize, configuration->_pointSize);
    return c;
}

/* A bitmap of the image, rendering a drawing handler or symbol if needed. */
- (CGImageRef)CGImageForProposedRect:(NSRect *)proposed context:(NSGraphicsContext *)context hints:(NSDictionary *)hints {
    for (NSImageRep *r in _reps) {
        CGImageRef img = [r CGImageForProposedRect:proposed context:context hints:hints];
        if (img) return img;
    }
    size_t w = (size_t)(_size.width > 0 ? _size.width : 1), h = (size_t)(_size.height > 0 ? _size.height : 1);
    if (getenv("BITTEN_IMAGE_DEBUG"))
        fprintf(stderr, "bitten: image %p (%s) rendered %zux%zu, %lu reps\n", (__bridge void *)self,
                self.name.UTF8String ?: "-", w, h, (unsigned long)_reps.count);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if (!c) return NULL;
    NSGraphicsContext *saved = [NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    [self _bn_drawImageContentsInRect:NSMakeRect(0, 0, w, h)];
    [NSGraphicsContext setCurrentContext:saved];
    CGImageRef img = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    if (!img) return NULL;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:img];
    CGImageRelease(img);
    [_reps addObject:rep];
    if (getenv("BITTEN_IMAGE_DEBUG"))
        fprintf(stderr, "bitten: image %p's CGImage %p\n", (__bridge void *)self, (void *)rep.CGImage);
    return rep.CGImage;
}
- (NSData *)TIFFRepresentation { return nil; }

- (void)drawInRect:(NSRect)rect {
    [self _bn_drawImageContentsInRect:rect];
}
/* Base rendering shared by all NSImage drawing entry points so subclasses can
 * override any public draw selector and call another on super without
 * triggering infinite recursion. */
- (void)_bn_drawImageContentsInRect:(NSRect)rect {
    NSGraphicsContext *gc = [NSGraphicsContext currentContext];
    CGContextRef c = gc.CGContext;
    if (!c) return;
    if (_reps.count) {
        CGImageRef img = [_reps[0] CGImageForProposedRect:NULL context:nil hints:nil];
        if (img) {
            if (gc.isFlipped) {
                CGContextSaveGState(c);
                CGContextTranslateCTM(c, 0, NSMinY(rect) + NSMaxY(rect));
                CGContextScaleCTM(c, 1, -1);
                CGContextDrawImage(c, rect, img);
                CGContextRestoreGState(c);
            } else {
                CGContextDrawImage(c, rect, img);
            }
        }
        return;
    }
    if (_handler) {
        /* The handler draws into the image's own buffer, as on macOS: in a
         * transparency layer clipped to the image, so its compositing (a
         * tint filled source-atop over what it drew) sees only its own
         * drawing, not what is behind the image. */
        CGContextSaveGState(c);
        CGContextClipToRect(c, rect);
        CGContextBeginTransparencyLayerWithRect(c, rect, NULL);
        CGContextTranslateCTM(c, rect.origin.x, rect.origin.y);
        if (_size.width > 0 && _size.height > 0)
            CGContextScaleCTM(c, rect.size.width / _size.width, rect.size.height / _size.height);
        /* The handler draws in the image's own orientation (as on macOS,
         * where it draws into the image's buffer) and its context says so. */
        NSGraphicsContext *outer = [NSGraphicsContext currentContext];
        if (outer.isFlipped != _handlerFlipped) {
            CGContextTranslateCTM(c, 0, _size.height);
            CGContextScaleCTM(c, 1, -1);
        }
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:_handlerFlipped]];
        CGContextSaveGState(c);
        _handler(NSMakeRect(0, 0, _size.width, _size.height));
        CGContextRestoreGState(c);
        [NSGraphicsContext setCurrentContext:outer];
        CGContextEndTransparencyLayer(c);
        CGContextRestoreGState(c);
        return;
    }
    if (_symbol) {
        /* Templates draw black (views tint them); see AppKitSymbols.m. */
        BOOL flipped = [NSGraphicsContext currentContext].isFlipped;
        bn_draw_symbol(c, _symbol.UTF8String, rect.origin.x, rect.origin.y, rect.size.width, rect.size.height, 0, 0, 0,
                       0.85, flipped);
    }
}
/* A template image drawn as AppKit's views draw one: its shape (alpha)
 * filled with `color` (the view's tint, or the label colour of the current
 * appearance). Other images draw as they are. */
- (void)_bn_drawTemplateInRect:(NSRect)rect color:(NSColor *)color {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!c || !_template) {
        [self drawInRect:rect];
        return;
    }
    CGContextSaveGState(c);
    /* a layer the size of the image, not of the whole context */
    CGContextClipToRect(c, rect);
    CGContextBeginTransparencyLayerWithRect(c, rect, NULL);
    [self drawInRect:rect];
    /* The colour where the image has coverage, at the colour's own opacity
     * (source-in: a translucent tint, like a disabled control's, lightens
     * the image instead of leaving its own colour showing). */
    CGContextSetBlendMode(c, kCGBlendModeSourceIn);
    CGContextSetFillColorWithColor(c, (color ?: NSColor.labelColor).CGColor);
    CGContextFillRect(c, rect);
    CGContextEndTransparencyLayer(c);
    CGContextRestoreGState(c);
}
- (void)drawInRect:(NSRect)dst fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha {
    [self _bn_drawInRect:dst fromRect:src operation:op fraction:alpha];
}
- (void)_bn_drawInRect:(NSRect)dst fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha {
    NSGraphicsContext *gc = [NSGraphicsContext currentContext];
    CGContextRef c = gc.CGContext;
    if (c) {
        CGContextSaveGState(c);
        CGContextSetAlpha(c, alpha);
        CGContextSetBlendMode(c, (CGBlendMode)bn_blend_mode_for_operation(op));
    }
    if (c && !NSIsEmptyRect(src) && _size.width > 0 && _size.height > 0 &&
        !(src.origin.x == 0 && src.origin.y == 0 && src.size.width == _size.width && src.size.height == _size.height)) {
        CGImageRef full = [self CGImageForProposedRect:NULL context:gc hints:nil];
        if (full) {
            CGFloat pw = (CGFloat)CGImageGetWidth(full), ph = (CGFloat)CGImageGetHeight(full);
            CGFloat sx = pw / _size.width, sy = ph / _size.height;
            CGRect crop = CGRectMake(src.origin.x * sx, ph - (src.origin.y + src.size.height) * sy,
                                     src.size.width * sx, src.size.height * sy);
            CGImageRef sub = CGImageCreateWithImageInRect(full, crop);
            if (sub) {
                if (gc.isFlipped) {
                    CGContextTranslateCTM(c, 0, NSMinY(dst) + NSMaxY(dst));
                    CGContextScaleCTM(c, 1, -1);
                }
                CGContextDrawImage(c, dst, sub);
                CGImageRelease(sub);
                CGContextRestoreGState(c);
                return;
            }
        }
    }
    [self _bn_drawImageContentsInRect:dst];
    if (c) CGContextRestoreGState(c);
}
- (void)drawAtPoint:(NSPoint)p fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha {
    NSSize sz = NSIsEmptyRect(src) ? _size : src.size;
    [self drawInRect:NSMakeRect(p.x, p.y, sz.width, sz.height) fromRect:src operation:op fraction:alpha];
}

/* lockFocus: drawing goes into a bitmap that becomes the image. */
- (void)lockFocus {
    size_t w = (size_t)MAX(1, _size.width), h = (size_t)MAX(1, _size.height);
    if (_focus) CGContextRelease(_focus);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    _focus = CGBitmapContextCreate(NULL, w, h, 8, 0, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    _savedContext = [NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:_focus flipped:NO]];
    if (_reps.count) [self _bn_drawImageContentsInRect:NSMakeRect(0, 0, w, h)];
}
- (void)unlockFocus {
    [NSGraphicsContext setCurrentContext:_savedContext];
    _savedContext = nil;
    if (!_focus) return;
    CGImageRef img = CGBitmapContextCreateImage(_focus);
    CGContextRelease(_focus);
    _focus = NULL;
    [_reps removeAllObjects];
    if (img) {
        [_reps addObject:[[NSBitmapImageRep alloc] initWithCGImage:img]];
        CGImageRelease(img);
    }
}
@end
