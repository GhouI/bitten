/* NSBitmapImageRep: pixels, and reading and writing them. */
#include <math.h>
#include <stdlib.h>
#include <string.h>
#import "AppKitImagePrivate.h"

/* How a pixel lies in memory. */
struct layout {
    unsigned char *planes[5];
    NSInteger row, pixel, bits, samples; /* bytes a row; bits a pixel and a sample */
    int colours;
    BOOL planar, alpha, first, straight, floats, swapped, inverted;
};
enum { kAlphaFirst = 1 << 0, kAlphaStraight = 1 << 1, kFloats = 1 << 2, kLittle16 = 1 << 8, kLittle32 = 1 << 9, kBig16 = 1 << 10,
       kBig32 = 1 << 11 }; /* NSBitmapFormat */

/* A sample's bytes, and how far into the first its bits begin. */
static unsigned char *place(const struct layout *l, NSInteger x, NSInteger y, NSInteger i, int *bit) {
    /* a fourth byte that is nothing comes last, or first with the alpha's place first */
    if (!l->planar && l->first && !l->alpha && l->pixel > l->bits * l->colours) i += 1;
    const NSInteger at = l->planar ? x * l->pixel : x * l->pixel + i * l->bits;
    *bit = (int)(at % 8);
    unsigned char *p = l->planes[l->planar ? i : 0] + y * l->row;
    if (l->bits == 8 && l->swapped && !l->planar) return p + x * l->pixel / 8 + (l->pixel / 8 - 1 - i);
    return p + at / 8;
}
static NSUInteger get_sample(const struct layout *l, NSInteger x, NSInteger y, NSInteger i) {
    int bit;
    const unsigned char *p = place(l, x, y, i, &bit);
    if (l->bits == 8) return *p;
    if (l->bits == 16) {
        uint16_t v;
        memcpy(&v, p, 2);
        return l->swapped ? __builtin_bswap16(v) : v;
    }
    if (l->bits == 32) {
        uint32_t v;
        memcpy(&v, p, 4);
        return l->swapped ? __builtin_bswap32(v) : v;
    }
    return (NSUInteger)(*p >> (8 - l->bits - bit)) & ((1u << l->bits) - 1);
}
static void set_sample(const struct layout *l, NSInteger x, NSInteger y, NSInteger i, NSUInteger to) {
    int bit;
    unsigned char *p = place(l, x, y, i, &bit);
    if (l->bits == 8) {
        *p = (unsigned char)to;
    } else if (l->bits == 16) {
        const uint16_t v = l->swapped ? __builtin_bswap16((uint16_t)to) : (uint16_t)to;
        memcpy(p, &v, 2);
    } else if (l->bits == 32) {
        const uint32_t v = l->swapped ? __builtin_bswap32((uint32_t)to) : (uint32_t)to;
        memcpy(p, &v, 4);
    } else {
        const unsigned most = (1u << l->bits) - 1, by = (unsigned)(8 - l->bits - bit);
        *p = (unsigned char)((*p & ~(most << by)) | (to & most) << by);
    }
}
/* The colours, straight, and then the alpha: 0 to 1. */
static void get_colour(const struct layout *l, NSInteger x, NSInteger y, CGFloat out[5]) {
    for (int i = 0; i < l->colours + l->alpha; i++) {
        const int k = !l->alpha ? i : l->first ? (i ? i - 1 : l->colours) : i;
        const NSUInteger v = get_sample(l, x, y, i);
        if (l->floats) {
            const uint32_t bits = (uint32_t)v;
            float f;
            memcpy(&f, &bits, 4);
            out[k] = f;
        } else {
            out[k] = (CGFloat)v / (CGFloat)((1ull << l->bits) - 1);
        }
    }
    if (!l->alpha) out[l->colours] = 1;
    const CGFloat a = out[l->colours];
    for (int k = 0; k < l->colours; k++) {
        if (!l->straight && a > 0 && a < 1) out[k] = l->floats ? out[k] / a : fmin(1, out[k] / a);
        if (l->inverted) out[k] = 1 - out[k];
    }
}
static void set_colour(const struct layout *l, NSInteger x, NSInteger y, const CGFloat in[5]) {
    const CGFloat a = l->alpha ? in[l->colours] : 1;
    for (int i = 0; i < l->colours + l->alpha; i++) {
        const int k = !l->alpha ? i : l->first ? (i ? i - 1 : l->colours) : i;
        CGFloat v = in[k];
        if (k < l->colours && l->inverted) v = 1 - v;
        if (k < l->colours && !l->straight) v *= a;
        if (l->floats) {
            const float f = (float)v;
            uint32_t bits;
            memcpy(&bits, &f, 4);
            set_sample(l, x, y, i, bits);
        } else {
            set_sample(l, x, y, i, (NSUInteger)(fmax(0, fmin(1, v)) * (CGFloat)((1ull << l->bits) - 1) + 0.5));
        }
    }
}
static void to_rgb(int colours, const CGFloat *v, CGFloat rgb[3]) {
    for (int k = 0; k < 3; k++) rgb[k] = colours == 4 ? (1 - v[k]) * (1 - v[3]) : v[colours == 1 ? 0 : k];
}

/* A bitmap: either a CGImage it was made from, or pixels of its own that a
 * graphics context can draw into when they are 8-bit samples of one plane.
 * One read from an animated file has its frames, and shows one at a time. */
@implementation NSBitmapImageRep {
    CGImageRef _image;
    unsigned char *_data, *_planes[5];
    BOOL _ownsData, _planar, _loading;
    NSInteger _bytesPerRow, _bitsPerPixel, _samplesPerPixel;
    NSUInteger _format; /* kAlphaFirst... */
    CGImageSourceRef _frames; /* or NULL */
    NSInteger _frame;
    NSColorSpace *_space;     /* that the pixels were converted to, or said to be of */
    NSMutableDictionary *_properties;
}
- (void)_bn_takeImage:(CGImageRef)image {
    CGImageRetain(image);
    CGImageRelease(_image);
    _image = image;
    self.pixelsWide = (NSInteger)CGImageGetWidth(image);
    self.pixelsHigh = (NSInteger)CGImageGetHeight(image);
    self.size = NSMakeSize(self.pixelsWide, self.pixelsHigh);
    self.alpha = YES;
    self.bitsPerSample = 8;
    self.colorSpaceName = NSDeviceRGBColorSpace;
    _samplesPerPixel = 4;
    _bitsPerPixel = 32;
}
- (instancetype)initWithCGImage:(CGImageRef)cgImage {
    if ((self = [super init])) [self _bn_takeImage:cgImage];
    return self;
}
- (instancetype)initWithCIImage:(CIImage *)image {
    CGImageRef made = bn_render_ci_image(image);
    if (!made) return nil;
    self = [self initWithCGImage:made];
    CGImageRelease(made);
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
    const NSUInteger order = format & (kLittle16 | kLittle32 | kBig16 | kBig32);
    if (format & ~(NSUInteger)(kAlphaFirst | kAlphaStraight | kFloats) & ~order) return nil;
    if (width <= 0 || height <= 0 || width > 1 << 24 || height > 1 << 24) return nil;
    if (format & kFloats ? bps != 32 : bps != 1 && bps != 2 && bps != 4 && bps != 8 && bps != 16) return nil;
    if (order && order != (bps == 16 ? kLittle16 : kLittle32) && order != (bps == 16 ? kBig16 : kBig32)) return nil;
    if (spp < 1 + (alpha && spp != 1) || spp > ([space isEqualToString:NSDeviceCMYKColorSpace] ? 4 + (alpha != NO) : 4)) return nil;
    const NSInteger least = planar ? bps : bps * spp;
    if (!pixelBits) pixelBits = least;
    if (pixelBits != least && !(pixelBits == 32 && spp == 3 && bps == 8 && !planar)) return nil;
    if (!rowBytes) rowBytes = (width * pixelBits + 7) / 8;
    if (rowBytes < (width * pixelBits + 7) / 8) return nil;
    if ((self = [super init])) {
        self.pixelsWide = width;
        self.pixelsHigh = height;
        self.size = NSMakeSize(width, height);
        self.alpha = alpha;
        self.bitsPerSample = bps;
        self.colorSpaceName = space ?: NSDeviceRGBColorSpace;
        _samplesPerPixel = spp;
        _bitsPerPixel = pixelBits;
        _bytesPerRow = rowBytes;
        _format = format;
        _planar = planar && spp > 1;
        const NSInteger count = _planar ? spp : 1;
        if (planes && planes[0]) {
            for (NSInteger i = 0; i < count; i++)
                if (!(_planes[i] = planes[i])) return nil;
            _data = planes[0];
        } else {
            _data = calloc((size_t)(height * count), (size_t)rowBytes);
            if (!_data) return nil;
            _ownsData = YES;
            for (NSInteger i = 0; i < count; i++) _planes[i] = _data + i * height * rowBytes;
        }
    }
    return self;
}
- (struct layout)_bn_layout {
    struct layout l = {.row = self.bytesPerRow, .pixel = _bitsPerPixel, .bits = self.bitsPerSample, .samples = _samplesPerPixel,
                       .planar = _planar, .alpha = self.hasAlpha && _samplesPerPixel > 1, .first = (_format & kAlphaFirst) != 0,
                       .straight = (_format & kAlphaStraight) != 0, .floats = (_format & kFloats) != 0};
    for (int i = 0; i < 5; i++) l.planes[i] = _planes[i];
    NSString *space = self.colorSpaceName;
    l.colours = _samplesPerPixel < 3 ? 1 : [space isEqualToString:NSDeviceCMYKColorSpace] && _samplesPerPixel - l.alpha == 4 ? 4 : 3;
    /* 8-bit samples of a little-endian pixel are backwards; larger ones are each the machine's (little) unless said. */
    l.swapped = l.bits == 8 ? (_format & kLittle32) != 0 : (_format & (kBig16 | kBig32)) != 0;
    l.inverted = l.colours == 1 && ([space isEqualToString:NSCalibratedBlackColorSpace] || [space isEqualToString:NSDeviceBlackColorSpace]);
    return l;
}
/* Pixels CoreGraphics reads, and draws into, as they are. */
- (BOOL)_bn_isPlain:(const struct layout *)l { return l->bits == 8 && !_planar && l->colours != 4 && !l->inverted; }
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
+ (NSArray<NSString *> *)imageUnfilteredTypes { return (__bridge_transfer NSArray *)CGImageSourceCopyTypeIdentifiers(); }
+ (BOOL)canInitWithData:(NSData *)data {
    CGImageSourceRef source = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    NSString *type = source ? (__bridge NSString *)CGImageSourceGetType(source) : nil;
    BOOL can = type && [[NSBitmapImageRep imageUnfilteredTypes] containsObject:type];
    if (source) CFRelease(source);
    return can;
}
static BOOL is_animated(CGImageSourceRef source) { return CFEqual(CGImageSourceGetType(source) ?: CFSTR(""), CFSTR("com.compuserve.gif")); }
/* One of the images of a file, as large in points as its resolution makes it. */
- (instancetype)_initWithSource:(CGImageSourceRef)source index:(size_t)i {
    if (!(self = [super init]) || ![self _bn_takeSource:source index:i]) return nil;
    return self;
}
- (BOOL)_bn_takeSource:(CGImageSourceRef)source index:(size_t)i {
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, i, NULL);
    if (!image) return NO;
    [self _bn_takeImage:image];
    CGImageRelease(image);
    NSDictionary *said = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, i, NULL);
    const CGFloat across = [said[(__bridge id)kCGImagePropertyDPIWidth] doubleValue], down = [said[(__bridge id)kCGImagePropertyDPIHeight] doubleValue];
    if (across > 0 && down > 0) self.size = NSMakeSize(self.pixelsWide * 72 / across, self.pixelsHigh * 72 / down);
    NSNumber *compression = said[(__bridge id)kCGImagePropertyTIFFDictionary][(__bridge id)kCGImagePropertyTIFFCompression];
    if (compression) [self setProperty:NSImageCompressionMethod withValue:compression];
    if (is_animated(source)) _frames = (CGImageSourceRef)CFRetain(source);
    return YES;
}
- (instancetype)initWithData:(NSData *)data {
    CGImageSourceRef source = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    if (!source) return nil;
    self = [self _initWithSource:source index:0];
    CFRelease(source);
    return self;
}
/* Each image of a file; the frames of an animated one are one picture's. */
+ (NSArray<NSImageRep *> *)imageRepsWithData:(NSData *)data {
    CGImageSourceRef source = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    NSMutableArray *reps = [NSMutableArray array];
    for (size_t i = 0, count = source ? CGImageSourceGetCount(source) : 0; i < count && !(i && is_animated(source)); i++) {
        NSBitmapImageRep *rep = [[self alloc] _initWithSource:source index:i];
        if (rep) [reps addObject:rep];
    }
    if (source) CFRelease(source);
    return reps;
}

/* ---- loading as the data comes: nothing is unpacked until it is all there ---- */

- (instancetype)initForIncrementalLoad {
    if ((self = [super init])) _loading = YES;
    return self;
}
static BOOL ends_early(NSData *data, NSString *type) {
    const uint8_t *b = data.bytes;
    const NSUInteger n = data.length;
    if ([type isEqualToString:@"public.png"]) return n < 20 || memcmp(b + n - 8, "IEND", 4) != 0;
    if ([type isEqualToString:@"public.jpeg"]) return !memmem(b + (n > 64 ? n - 64 : 0), n > 64 ? 64 : n, "\xff\xd9", 2);
    if ([type isEqualToString:@"com.compuserve.gif"]) return !memchr(b + (n > 4 ? n - 4 : 0), 0x3b, n > 4 ? 4 : n);
    return NO;
}
- (NSInteger)incrementalLoadFromData:(NSData *)data complete:(BOOL)complete {
    CGImageSourceRef source = _loading && data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    NSString *type = source ? (__bridge NSString *)CGImageSourceGetType(source) : nil;
    NSInteger status = NSImageRepLoadStatusUnknownType;
    if (type && !complete) {
        status = NSImageRepLoadStatusWillNeedAllData;
    } else if (type) {
        const BOOL early = ends_early(data, type), read = [self _bn_takeSource:source index:0];
        status = early ? NSImageRepLoadStatusUnexpectedEOF : read ? NSImageRepLoadStatusCompleted : NSImageRepLoadStatusInvalidData;
        _loading = NO;
    }
    if (source) CFRelease(source);
    return status;
}
+ (instancetype)imageRepWithData:(NSData *)data { return [[self alloc] initWithData:data]; }
- (void)dealloc {
    CGImageRelease(_image);
    if (_frames) CFRelease(_frames);
    if (_ownsData) free(_data);
}
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    return [self initWithData:[coder decodeObjectOfClass:[NSData class] forKey:@"NSTIFFRepresentation"]];
}
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:self.TIFFRepresentation forKey:@"NSTIFFRepresentation"]; }
- (id)copyWithZone:(NSZone *)zone {
    NSBitmapImageRep *copy = [[self class] allocWithZone:zone];
    if (_data) {
        copy = [copy initWithBitmapDataPlanes:NULL pixelsWide:self.pixelsWide pixelsHigh:self.pixelsHigh bitsPerSample:self.bitsPerSample
                              samplesPerPixel:_samplesPerPixel hasAlpha:self.hasAlpha isPlanar:_planar colorSpaceName:self.colorSpaceName
                                 bitmapFormat:_format bytesPerRow:_bytesPerRow bitsPerPixel:_bitsPerPixel];
        for (int i = 0; copy && i < 5 && _planes[i]; i++) memcpy(copy->_planes[i], _planes[i], (size_t)(self.pixelsHigh * _bytesPerRow));
    } else {
        copy = [copy initWithCGImage:_image];
    }
    if (!copy) return nil;
    [copy _bn_takeAttributesOf:self];
    if (_frames) copy->_frames = (CGImageSourceRef)CFRetain(_frames);
    copy->_frame = _frame;
    copy->_space = _space;
    copy->_loading = _loading;
    copy->_properties = [_properties mutableCopy];
    return copy;
}
- (NSInteger)samplesPerPixel { return _samplesPerPixel; }
- (NSInteger)bitsPerPixel { return _bitsPerPixel; }
- (NSUInteger)bitmapFormat { return _format; }
- (BOOL)isPlanar { return _planar; }
- (NSInteger)numberOfPlanes { return _planar ? _samplesPerPixel : 1; }
- (void)_bn_drawImageIntoData {
    size_t w = (size_t)self.pixelsWide, h = (size_t)self.pixelsHigh;
    memset(_data, 0, h * (size_t)_bytesPerRow);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(_data, w, h, 8, (size_t)_bytesPerRow, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (c) {
        CGContextDrawImage(c, CGRectMake(0, 0, w, h), _image);
        CGContextRelease(c);
    }
}
/* Pixels made from the image, for a rep made from one. */
- (void)_bn_makeData {
    if (_data || !_image) return;
    size_t w = (size_t)self.pixelsWide, h = (size_t)self.pixelsHigh;
    _bytesPerRow = (NSInteger)(w * 4);
    _planes[0] = _data = calloc(h, w * 4);
    if (!_data) return;
    _ownsData = YES;
    [self _bn_drawImageIntoData];
}
- (unsigned char *)bitmapData {
    [self _bn_makeData];
    return _data;
}
- (void)getBitmapDataPlanes:(unsigned char **)planes {
    [self _bn_makeData];
    for (int i = 0; planes && i < 5; i++) planes[i] = _planes[i];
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
    const struct layout l = self._bn_layout;
    const BOOL plain = [self _bn_isPlain:&l];
    const size_t w = (size_t)self.pixelsWide, h = (size_t)self.pixelsHigh, row = plain ? (size_t)_bytesPerRow : w * 4;
    unsigned char *made = plain ? NULL : malloc(h * row);
    if (!plain && !made) return NULL;
    for (size_t y = 0; made && y < h; y++)
        for (size_t x = 0; x < w; x++) {
            CGFloat v[5], rgb[3];
            get_colour(&l, (NSInteger)x, (NSInteger)y, v);
            to_rgb(l.colours, v, rgb);
            const CGFloat a = fmax(0, fmin(1, v[l.colours]));
            unsigned char *p = made + y * row + x * 4;
            for (int k = 0; k < 3; k++) p[k] = (unsigned char)(fmax(0, fmin(1, rgb[k])) * a * 255 + 0.5);
            p[3] = (unsigned char)(a * 255 + 0.5);
        }
    CFDataRef bytes = made ? CFDataCreateWithBytesNoCopy(NULL, made, (CFIndex)(h * row), kCFAllocatorMalloc)
                           : CFDataCreate(NULL, _data, (CFIndex)(h * row));
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(bytes);
    CFRelease(bytes);
    CGColorSpaceRef space = _space ? CGColorSpaceRetain(_space.CGColorSpace)
                            : plain && l.colours == 1 ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB();
    CGImageRelease(_image);
    _image = CGImageCreate(w, h, 8, plain ? (size_t)_bitsPerPixel : 32, row, space,
                           plain ? self._bn_bitmapInfo : (CGBitmapInfo)(int)kCGImageAlphaPremultipliedLast, provider, NULL, false,
                           kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return _image;
}
/* To be drawn, and drawing knows only sRGB's colours. */
- (CGImageRef)CGImageForProposedRect:(NSRect *)r context:(NSGraphicsContext *)c hints:(NSDictionary *)h {
    if (!_space.isP3) return self.CGImage;
    __attribute__((objc_precise_lifetime)) NSBitmapImageRep *seen =
        [self bitmapImageRepByConvertingToColorSpace:[NSColorSpace sRGBColorSpace] renderingIntent:NSColorRenderingIntentDefault];
    return seen.CGImage ? (CGImageRef)CFAutorelease(CGImageRetain(seen.CGImage)) : NULL;
}
- (BOOL)draw { return [self drawInRect:(NSRect){NSZeroPoint, self.size}]; }
- (BOOL)drawInRect:(NSRect)rect {
    CGImageRef image = [self CGImageForProposedRect:NULL context:nil hints:nil];
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!image || !c) return NO;
    CGContextDrawImage(c, rect, image);
    return YES;
}

/* ---- pixels, (0, 0) at the top left ---- */

- (BOOL)_bn_has:(NSInteger)x :(NSInteger)y { return self.bitmapData && x >= 0 && y >= 0 && x < self.pixelsWide && y < self.pixelsHigh; }
- (NSColor *)colorAtX:(NSInteger)x y:(NSInteger)y {
    if (![self _bn_has:x :y]) return nil;
    const struct layout l = self._bn_layout;
    CGFloat v[5], rgb[3];
    get_colour(&l, x, y, v);
    if (_space) return [NSColor colorWithColorSpace:_space components:v count:l.colours + 1];
    if (l.colours == 1) return [NSColor colorWithWhite:v[0] alpha:v[1]];
    to_rgb(l.colours, v, rgb);
    return [NSColor colorWithSRGBRed:rgb[0] green:rgb[1] blue:rgb[2] alpha:v[l.colours]];
}
- (void)setColor:(NSColor *)color atX:(NSInteger)x y:(NSInteger)y {
    if (!color || ![self _bn_has:x :y]) return;
    const struct layout l = self._bn_layout;
    NSColor *seen = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    const CGFloat rgb[3] = {seen.redComponent, seen.greenComponent, seen.blueComponent};
    CGFloat v[5];
    if (l.colours == 4) {
        const CGFloat black = 1 - fmax(rgb[0], fmax(rgb[1], rgb[2]));
        for (int k = 0; k < 3; k++) v[k] = black < 1 ? 1 - rgb[k] / (1 - black) : 0;
        v[3] = black;
    } else {
        bn_space_from_srgb(l.colours == 1 ? [NSColorSpace genericGamma22GrayColorSpace] : _space ?: [NSColorSpace sRGBColorSpace], rgb, v);
    }
    v[l.colours] = color.alphaComponent;
    set_colour(&l, x, y, v);
}
- (void)getPixel:(NSUInteger[])p atX:(NSInteger)x y:(NSInteger)y {
    if (![self _bn_has:x :y]) return;
    const struct layout l = self._bn_layout;
    for (NSInteger i = 0; i < l.samples; i++) p[i] = get_sample(&l, x, y, i);
}
- (void)setPixel:(NSUInteger[])p atX:(NSInteger)x y:(NSInteger)y {
    if (![self _bn_has:x :y]) return;
    const struct layout l = self._bn_layout;
    for (NSInteger i = 0; i < l.samples; i++) set_sample(&l, x, y, i, p[i]);
}
/* Black becomes one colour, white another and the grey between them a third. */
- (void)colorizeByMappingGray:(CGFloat)middle toColor:(NSColor *)middleColor blackMapping:(NSColor *)shadow whiteMapping:(NSColor *)light {
    if (!self.bitmapData || self.bitsPerSample != 8) return;
    NSColor *given[3] = {shadow ?: NSColor.blackColor, middleColor ?: NSColor.grayColor, light ?: NSColor.whiteColor};
    CGFloat to[3][3];
    for (int i = 0; i < 3; i++) {
        NSColor *c = [given[i] colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
        to[i][0] = c.redComponent, to[i][1] = c.greenComponent, to[i][2] = c.blueComponent;
    }
    const struct layout l = self._bn_layout;
    for (NSInteger y = 0; y < self.pixelsHigh; y++)
        for (NSInteger x = 0; x < self.pixelsWide; x++) {
            CGFloat v[5], rgb[3];
            get_colour(&l, x, y, v);
            to_rgb(l.colours, v, rgb);
            const CGFloat grey = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2];
            const int side = grey > middle;
            const CGFloat part = side ? (middle < 1 ? (grey - middle) / (1 - middle) : 1) : middle > 0 ? grey / middle : 1;
            for (int k = 0; k < 3; k++) rgb[k] = to[side][k] + (to[side + 1][k] - to[side][k]) * part;
            if (l.colours == 1) v[0] = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2];
            else if (l.colours == 3) memcpy(v, rgb, sizeof rgb);
            else for (int k = 0; k < 4; k++) v[k] = k < 3 ? 1 - rgb[k] : 0;
            set_colour(&l, x, y, v);
        }
}

/* ---- colour spaces ---- */

- (NSColorSpace *)colorSpace {
    if (_space) return _space;
    NSString *name = self.colorSpaceName;
    if (!_data) {
        CGColorSpaceRef own = CGImageGetColorSpace(_image);
        if (own && CFEqual(CGColorSpaceGetName(own) ?: CFSTR(""), kCGColorSpaceDisplayP3)) return [NSColorSpace displayP3ColorSpace];
    }
    if (_samplesPerPixel < 3 && _samplesPerPixel) {
        return [name hasPrefix:@"NSDevice"] ? [NSColorSpace deviceGrayColorSpace] : [NSColorSpace genericGamma22GrayColorSpace];
    }
    if ([name isEqualToString:NSDeviceCMYKColorSpace]) return [NSColorSpace genericCMYKColorSpace];
    return [name isEqualToString:NSCalibratedRGBColorSpace] ? [NSColorSpace genericRGBColorSpace] : [NSColorSpace deviceRGBColorSpace];
}
- (NSBitmapImageRep *)bitmapImageRepByRetaggingWithColorSpace:(NSColorSpace *)space {
    if (!space || ([space isEqual:self.colorSpace])) return space ? self : nil;
    if (space.colorSpaceModel != self.colorSpace.colorSpaceModel || !bn_space_converts(space) || !self.bitmapData) return nil;
    NSBitmapImageRep *made = [self copy];
    made->_space = space;
    return made;
}
- (NSBitmapImageRep *)bitmapImageRepByConvertingToColorSpace:(NSColorSpace *)space renderingIntent:(NSColorRenderingIntent)intent {
    NSColorSpace *own = self.colorSpace;
    if (!space || [space isEqual:own]) return space ? self : nil;
    if (!bn_space_converts(space) || !self.bitmapData) return nil;
    const BOOL grey = space.colorSpaceModel == NSColorSpaceModelGray;
    NSBitmapImageRep *made = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:self.pixelsWide pixelsHigh:self.pixelsHigh
                                  bitsPerSample:8 samplesPerPixel:(grey ? 1 : 3) + 1 hasAlpha:YES isPlanar:NO
                                 colorSpaceName:grey ? NSCalibratedWhiteColorSpace : NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    if (!made) return nil;
    const struct layout from = self._bn_layout, to = made._bn_layout;
    for (NSInteger y = 0; y < self.pixelsHigh; y++)
        for (NSInteger x = 0; x < self.pixelsWide; x++) {
            CGFloat v[5], rgb[3], out[5];
            get_colour(&from, x, y, v);
            if (from.colours == 4) to_rgb(4, v, rgb);
            else bn_space_to_srgb(own, v, rgb);
            bn_space_from_srgb(space, rgb, out);
            out[to.colours] = v[from.colours];
            set_colour(&to, x, y, out);
        }
    made.size = self.size;
    made->_space = space;
    made->_properties = [_properties mutableCopy];
    return made;
}

/* ---- properties ---- */

- (id)valueForProperty:(NSString *)property {
    if (!property) return nil;
    if (_frames) {
        NSDictionary *all = (__bridge_transfer NSDictionary *)CGImageSourceCopyProperties(_frames, NULL),
                     *one = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(_frames, (size_t)_frame, NULL);
        NSString *gif = (__bridge NSString *)kCGImagePropertyGIFDictionary;
        if ([property isEqualToString:NSImageFrameCount]) return @(CGImageSourceGetCount(_frames));
        if ([property isEqualToString:NSImageCurrentFrame]) return @(_frame);
        if ([property isEqualToString:NSImageCurrentFrameDuration]) return one[gif][(__bridge id)kCGImagePropertyGIFDelayTime];
        if ([property isEqualToString:NSImageLoopCount]) return all[gif][(__bridge id)kCGImagePropertyGIFLoopCount];
    }
    return _properties[property];
}
- (void)setProperty:(NSString *)property withValue:(id)value {
    if (!property) return;
    if (_frames && [property isEqualToString:NSImageCurrentFrame]) {
        const NSInteger frame = [value integerValue];
        CGImageRef image = frame >= 0 ? CGImageSourceCreateImageAtIndex(_frames, (size_t)frame, NULL) : NULL;
        if (!image) return;
        CGImageRelease(_image);
        _image = image;
        _frame = frame;
        if (_data) [self _bn_drawImageIntoData]; /* a program may hold them */
        return;
    }
    if (!_properties) _properties = [NSMutableDictionary dictionary];
    _properties[property] = value;
}

/* ---- TIFF files, as they are or packed ---- */

static const NSTIFFCompression writable[] = {NSTIFFCompressionNone, NSTIFFCompressionLZW, NSTIFFCompressionPackBits};
+ (void)getTIFFCompressionTypes:(const NSTIFFCompression **)list count:(NSInteger *)count {
    if (list) *list = writable;
    if (count) *count = sizeof writable / sizeof *writable;
}
+ (NSString *)localizedNameForTIFFCompressionType:(NSTIFFCompression)compression {
    switch (compression) {
    case NSTIFFCompressionNone: return @"None";
    case NSTIFFCompressionCCITTFAX3: return @"CCITT Group 3";
    case NSTIFFCompressionCCITTFAX4: return @"CCITT Group 4";
    case NSTIFFCompressionLZW: return @"LZW";
    case NSTIFFCompressionJPEG: case NSTIFFCompressionOldJPEG: return @"JPEG";
    case NSTIFFCompressionNEXT: return @"NeXT";
    case NSTIFFCompressionPackBits: return @"PackBits";
    }
    return nil;
}
static BOOL can_write(NSUInteger compression) {
    for (size_t i = 0; i < sizeof writable / sizeof *writable; i++)
        if (writable[i] == compression) return YES;
    return NO;
}
- (BOOL)canBeCompressedUsing:(NSTIFFCompression)compression { return can_write(compression); }
- (void)getCompression:(NSTIFFCompression *)compression factor:(float *)factor {
    NSNumber *method = _properties[NSImageCompressionMethod];
    if (compression) *compression = method ? method.unsignedIntegerValue : NSTIFFCompressionNone;
    if (factor) *factor = [_properties[NSImageCompressionFactor] floatValue];
}
- (void)setCompression:(NSTIFFCompression)compression factor:(float)factor {
    [self setProperty:NSImageCompressionMethod withValue:@(compression)];
    [self setProperty:NSImageCompressionFactor withValue:@(factor)];
}
static NSUInteger stored_compression(NSImageRep *rep) {
    NSTIFFCompression stored = NSTIFFCompressionNone;
    if ([rep isKindOfClass:[NSBitmapImageRep class]]) [(NSBitmapImageRep *)rep getCompression:&stored factor:NULL];
    return stored;
}
/* A file of several representations, each with the resolution that makes it
 * its size in points. compression: 0 for each one's own. */
static NSData *tiff(NSArray<NSImageRep *> *reps, NSUInteger compression) {
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef file = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data, (__bridge CFStringRef)@"public.tiff", reps.count, NULL);
    if (!file) return nil;
    for (NSImageRep *rep in reps) {
        CGImageRef image = [rep isKindOfClass:[NSBitmapImageRep class]] ? ((NSBitmapImageRep *)rep).CGImage
                                                                         : [rep CGImageForProposedRect:NULL context:nil hints:nil];
        const NSUInteger packed = compression ?: stored_compression(rep);
        NSSize size = rep.size;
        NSMutableDictionary *how = [NSMutableDictionary dictionary];
        if (size.width > 0 && size.height > 0) {
            how[(__bridge id)kCGImagePropertyDPIWidth] = @(CGImageGetWidth(image) * 72 / size.width);
            how[(__bridge id)kCGImagePropertyDPIHeight] = @(CGImageGetHeight(image) * 72 / size.height);
        }
        if (can_write(packed)) how[(__bridge id)kCGImagePropertyTIFFDictionary] = @{(__bridge id)kCGImagePropertyTIFFCompression : @(packed)};
        if (image) CGImageDestinationAddImage(file, image, (__bridge CFDictionaryRef)how);
    }
    BOOL written = CGImageDestinationFinalize(file);
    CFRelease(file);
    return written ? data : nil;
}
+ (NSData *)TIFFRepresentationOfImageRepsInArray:(NSArray<NSImageRep *> *)reps { return tiff(reps, 0); }
+ (NSData *)TIFFRepresentationOfImageRepsInArray:(NSArray<NSImageRep *> *)reps usingCompression:(NSTIFFCompression)compression factor:(float)factor {
    return tiff(reps, compression ?: NSTIFFCompressionNone);
}
- (NSData *)TIFFRepresentation { return tiff(@[ self ], 0); }
- (NSData *)TIFFRepresentationUsingCompression:(NSTIFFCompression)compression factor:(float)factor {
    return tiff(@[ self ], compression ?: NSTIFFCompressionNone);
}
/* A PNG (4) or JPEG (3) file. */
- (NSData *)_bn_file:(NSString *)type properties:(NSDictionary *)properties {
    NSMutableData *data = [NSMutableData data];
    CGImageRef image = self.CGImage;
    CGImageDestinationRef file = image ? CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data, (__bridge CFStringRef)type, 1, NULL) : NULL;
    if (!file) return nil;
    NSMutableDictionary *how = [NSMutableDictionary dictionary];
    id quality = properties[NSImageCompressionFactor] ?: _properties[NSImageCompressionFactor],
       behind = properties[NSImageFallbackBackgroundColor] ?: _properties[NSImageFallbackBackgroundColor];
    if ([quality isKindOfClass:[NSNumber class]]) how[@"kCGImageDestinationLossyCompressionQuality"] = quality;
    if ([behind isKindOfClass:[NSColor class]]) how[@"kCGImageDestinationBackgroundColor"] = (__bridge id)[behind CGColor];
    if (self.size.width > 0 && self.size.height > 0) {
        how[(__bridge id)kCGImagePropertyDPIWidth] = @(self.pixelsWide * 72 / self.size.width);
        how[(__bridge id)kCGImagePropertyDPIHeight] = @(self.pixelsHigh * 72 / self.size.height);
    }
    CGImageDestinationAddImage(file, image, (__bridge CFDictionaryRef)how);
    BOOL written = CGImageDestinationFinalize(file);
    CFRelease(file);
    return written ? data : nil;
}
/* TIFF (0), JPEG (3) and PNG (4) can be written. */
- (NSData *)representationUsingType:(NSUInteger)type properties:(NSDictionary *)properties {
    if (type == 0) return tiff(@[ self ], [properties[NSImageCompressionMethod] unsignedIntegerValue]);
    return type == 3 ? [self _bn_file:@"public.jpeg" properties:properties] : type == 4 ? [self _bn_file:@"public.png" properties:properties] : nil;
}
/* Only a TIFF file holds more than the first. */
+ (NSData *)representationOfImageRepsInArray:(NSArray<NSImageRep *> *)reps usingType:(NSUInteger)type properties:(NSDictionary *)properties {
    if (type == 0) return tiff(reps, [properties[NSImageCompressionMethod] unsignedIntegerValue]);
    for (NSImageRep *rep in reps)
        if ([rep isKindOfClass:[NSBitmapImageRep class]]) return [(NSBitmapImageRep *)rep representationUsingType:type properties:properties];
    return nil;
}
@end

@implementation NSGraphicsContext (BittenBitmap)
/* Drawing into a bitmap rep's own pixels. */
+ (NSGraphicsContext *)graphicsContextWithBitmapImageRep:(NSBitmapImageRep *)rep {
    unsigned char *data = rep.bitmapData;
    if (!data || rep.bitsPerSample != 8 || rep.samplesPerPixel < 3 || rep.isPlanar || [rep.colorSpaceName isEqualToString:NSDeviceCMYKColorSpace]) return nil;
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
