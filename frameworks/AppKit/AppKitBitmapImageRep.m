/* NSImageRep and NSBitmapImageRep: pixels, and reading and writing them. */
#include <math.h>
#include <stdlib.h>
#import "AppKitImagePrivate.h"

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
+ (NSImageRep *)imageRepWithContentsOfFile:(NSString *)path {
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data ? [NSBitmapImageRep imageRepWithData:data] : nil;
}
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
/* One of the images of a file, as large in points as its resolution makes it. */
- (instancetype)_initWithSource:(CGImageSourceRef)source index:(size_t)i {
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, i, NULL);
    if (!image) return nil;
    if ((self = [self initWithCGImage:image])) {
        NSDictionary *properties = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, i, NULL);
        CGFloat across = [properties[(__bridge id)kCGImagePropertyDPIWidth] doubleValue],
                down = [properties[(__bridge id)kCGImagePropertyDPIHeight] doubleValue];
        if (across > 0 && down > 0) self.size = NSMakeSize(self.pixelsWide * 72 / across, self.pixelsHigh * 72 / down);
    }
    CGImageRelease(image);
    return self;
}
- (instancetype)initWithData:(NSData *)data {
    CGImageSourceRef source = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    if (!source) return nil;
    self = [self _initWithSource:source index:0];
    CFRelease(source);
    return self;
}
+ (NSArray<NSImageRep *> *)imageRepsWithData:(NSData *)data {
    CGImageSourceRef source = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
    NSMutableArray *reps = [NSMutableArray array];
    for (size_t i = 0, count = source ? CGImageSourceGetCount(source) : 0; i < count; i++) {
        NSBitmapImageRep *rep = [[self alloc] _initWithSource:source index:i];
        if (rep) [reps addObject:rep];
    }
    if (source) CFRelease(source);
    return reps;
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

/* A TIFF file of several representations, each with the resolution that
 * makes it its size in points. */
+ (NSData *)TIFFRepresentationOfImageRepsInArray:(NSArray<NSImageRep *> *)reps {
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef file = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data, (__bridge CFStringRef)@"public.tiff", reps.count, NULL);
    if (!file) return nil;
    for (NSImageRep *rep in reps) {
        CGImageRef image = [rep CGImageForProposedRect:NULL context:nil hints:nil];
        NSSize size = rep.size;
        BOOL sized = size.width > 0 && size.height > 0;
        NSDictionary *resolution = sized ? @{
            (__bridge id)kCGImagePropertyDPIWidth : @(CGImageGetWidth(image) * 72 / size.width),
            (__bridge id)kCGImagePropertyDPIHeight : @(CGImageGetHeight(image) * 72 / size.height),
        } : nil;
        if (image) CGImageDestinationAddImage(file, image, (__bridge CFDictionaryRef)resolution);
    }
    BOOL written = CGImageDestinationFinalize(file);
    CFRelease(file);
    return written ? data : nil;
}
+ (NSData *)TIFFRepresentationOfImageRepsInArray:(NSArray<NSImageRep *> *)reps usingCompression:(NSUInteger)compression factor:(float)factor {
    return [self TIFFRepresentationOfImageRepsInArray:reps];
}
- (NSData *)TIFFRepresentation { return [NSBitmapImageRep TIFFRepresentationOfImageRepsInArray:@[ self ]]; }
- (NSData *)TIFFRepresentationUsingCompression:(NSUInteger)compression factor:(float)factor { return self.TIFFRepresentation; }
- (NSData *)_bn_jpeg:(NSDictionary *)properties {
    NSMutableData *data = [NSMutableData data];
    CGImageRef image = self.CGImage;
    CGImageDestinationRef file = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data, (__bridge CFStringRef)@"public.jpeg", 1, NULL);
    if (!file) return nil;
    NSMutableDictionary *how = [NSMutableDictionary dictionary];
    id quality = properties[NSImageCompressionFactor], behind = properties[NSImageFallbackBackgroundColor];
    if ([quality isKindOfClass:[NSNumber class]]) how[@"kCGImageDestinationLossyCompressionQuality"] = quality;
    if ([behind isKindOfClass:[NSColor class]]) how[@"kCGImageDestinationBackgroundColor"] = (__bridge id)[behind CGColor];
    if (self.size.width > 0 && self.size.height > 0) {
        how[(__bridge id)kCGImagePropertyDPIWidth] = @(self.pixelsWide * 72 / self.size.width);
        how[(__bridge id)kCGImagePropertyDPIHeight] = @(self.pixelsHigh * 72 / self.size.height);
    }
    if (image) CGImageDestinationAddImage(file, image, (__bridge CFDictionaryRef)how);
    BOOL written = CGImageDestinationFinalize(file);
    CFRelease(file);
    return written ? data : nil;
}
/* TIFF (0), JPEG (3) and PNG (4) can be written. */
- (NSData *)representationUsingType:(NSUInteger)type properties:(NSDictionary *)properties {
    if (type == 0) return self.TIFFRepresentation;
    if (type == 3) return [self _bn_jpeg:properties];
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
    NSData *png = bn_png_encode(rgba, w, h);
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
