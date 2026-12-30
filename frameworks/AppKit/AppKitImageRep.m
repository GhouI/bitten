/* NSImageRep, the registry of its classes, and the pictures that are not
 * bitmaps: PDF pages, EPS files, CoreImage's images and those a program
 * draws. NSBitmapImageRep is in AppKitBitmapImageRep.m. */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#import "AppKitImagePrivate.h"

int bn_blend_mode_for_operation(NSCompositingOperation op);
extern NSString *const NSTIFFPboardType, *const NSPDFPboardType;

/* The names files of a type have, and the type of the old pasteboards. */
static NSArray<NSString *> *file_types(NSArray<NSString *> *types) {
    NSDictionary *names = @{
        @"public.tiff" : @[ @"tiff", @"tif" ], @"public.png" : @[ @"png" ], @"public.jpeg" : @[ @"jpg", @"jpeg", @"jpe" ],
        @"public.jpeg-2000" : @[ @"jp2" ], @"com.compuserve.gif" : @[ @"gif" ], @"com.adobe.pdf" : @[ @"pdf" ],
        @"com.adobe.encapsulated-postscript" : @[ @"eps", @"epsf", @"epsi" ], @"com.apple.icns" : @[ @"icns" ],
    };
    NSMutableArray *all = [NSMutableArray array];
    for (NSString *type in types) [all addObjectsFromArray:names[type] ?: @[ type ]];
    return all;
}
static NSArray<NSString *> *pasteboard_types(NSArray<NSString *> *types) {
    NSMutableArray *all = [types mutableCopy];
    if ([types containsObject:@"public.tiff"]) [all addObject:NSTIFFPboardType];
    if ([types containsObject:@"com.adobe.pdf"]) [all addObject:NSPDFPboardType];
    return all;
}
static NSArray<NSString *> *every(SEL types, NSString *own) {
    NSMutableOrderedSet *all = [NSMutableOrderedSet orderedSet];
    for (Class c in NSImageRep.registeredImageRepClasses)
        [all addObjectsFromArray:((NSArray *(*)(id, SEL))[c methodForSelector:types])(c, types)];
    if (own) [all addObject:own]; /* icon files, which NSImage reads itself */
    return all.array;
}

@implementation NSImageRep {
    NSSize _size;
    NSInteger _wide, _high, _bits, _direction;
    BOOL _alpha, _opaque;
    NSString *_space;
}
- (instancetype)init {
    if ((self = [super init])) _space = NSCalibratedRGBColorSpace;
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _size = [coder decodeSizeForKey:@"NSImageRepSize"];
        _wide = [coder decodeIntegerForKey:@"NSImageRepPixelsWide"];
        _high = [coder decodeIntegerForKey:@"NSImageRepPixelsHigh"];
        _bits = [coder decodeIntegerForKey:@"NSImageRepBitsPerSample"];
        _direction = [coder decodeIntegerForKey:@"NSImageRepLayoutDirection"];
        _alpha = [coder decodeBoolForKey:@"NSImageRepHasAlpha"];
        _opaque = [coder decodeBoolForKey:@"NSImageRepIsOpaque"];
        _space = [coder decodeObjectOfClass:[NSString class] forKey:@"NSImageRepColorSpaceName"] ?: NSCalibratedRGBColorSpace;
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeSize:_size forKey:@"NSImageRepSize"];
    [coder encodeInteger:_wide forKey:@"NSImageRepPixelsWide"];
    [coder encodeInteger:_high forKey:@"NSImageRepPixelsHigh"];
    [coder encodeInteger:_bits forKey:@"NSImageRepBitsPerSample"];
    [coder encodeInteger:_direction forKey:@"NSImageRepLayoutDirection"];
    [coder encodeBool:_alpha forKey:@"NSImageRepHasAlpha"];
    [coder encodeBool:_opaque forKey:@"NSImageRepIsOpaque"];
    [coder encodeObject:_space forKey:@"NSImageRepColorSpaceName"];
}
- (void)_bn_takeAttributesOf:(NSImageRep *)other {
    _size = other->_size;
    _wide = other->_wide;
    _high = other->_high;
    _bits = other->_bits;
    _direction = other->_direction;
    _alpha = other->_alpha;
    _opaque = other->_opaque;
    _space = other->_space;
}
- (id)copyWithZone:(NSZone *)zone {
    NSImageRep *copy = [[[self class] allocWithZone:zone] init];
    [copy _bn_takeAttributesOf:self];
    return copy;
}
- (NSSize)size { return _size; }
- (void)setSize:(NSSize)s { _size = s; }
- (NSInteger)pixelsWide { return _wide; }
- (void)setPixelsWide:(NSInteger)w { _wide = w; }
- (NSInteger)pixelsHigh { return _high; }
- (void)setPixelsHigh:(NSInteger)h { _high = h; }
- (NSInteger)bitsPerSample { return _bits; }
- (void)setBitsPerSample:(NSInteger)bits { _bits = bits; }
- (BOOL)hasAlpha { return _alpha; }
- (void)setAlpha:(BOOL)a { _alpha = a; }
- (BOOL)isOpaque { return _opaque; }
- (void)setOpaque:(BOOL)o { _opaque = o; }
- (NSString *)colorSpaceName { return _space; }
- (void)setColorSpaceName:(NSString *)name { _space = [name copy]; }
- (NSInteger)layoutDirection { return _direction; }
- (void)setLayoutDirection:(NSInteger)direction { _direction = direction; }

/* ---- drawing: a subclass draws itself at (0, 0), its size in points ---- */

- (BOOL)draw { return YES; }
- (BOOL)drawAtPoint:(NSPoint)point {
    if (_size.width <= 0 || _size.height <= 0) return NO;
    if (point.x == 0 && point.y == 0) return [self draw];
    return [self drawInRect:(NSRect){point, _size}];
}
- (BOOL)drawInRect:(NSRect)rect {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!c || _size.width <= 0 || _size.height <= 0) return NO;
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, rect.origin.x, rect.origin.y);
    CGContextScaleCTM(c, rect.size.width / _size.width, rect.size.height / _size.height);
    BOOL drawn = [self draw];
    CGContextRestoreGState(c);
    return drawn;
}
- (BOOL)drawInRect:(NSRect)to fromRect:(NSRect)from operation:(NSCompositingOperation)op fraction:(CGFloat)alpha
    respectFlipped:(BOOL)respect hints:(NSDictionary *)hints {
    NSGraphicsContext *context = [NSGraphicsContext currentContext];
    CGContextRef c = context.CGContext;
    if (!c || _size.width <= 0 || _size.height <= 0) return NO;
    if (NSIsEmptyRect(from)) from = (NSRect){NSZeroPoint, _size};
    const CGFloat across = to.size.width / from.size.width, up = to.size.height / from.size.height;
    CGContextSaveGState(c);
    CGContextClipToRect(c, to);
    CGContextSetAlpha(c, fmax(0, fmin(1, alpha)));
    CGContextSetBlendMode(c, (CGBlendMode)bn_blend_mode_for_operation(op));
    CGContextBeginTransparencyLayerWithRect(c, to, NULL);
    const BOOL turned = respect && context.isFlipped;
    if (turned) {
        CGContextTranslateCTM(c, 0, NSMinY(to) + NSMaxY(to));
        CGContextScaleCTM(c, 1, -1);
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    }
    BOOL drawn = [self drawInRect:NSMakeRect(to.origin.x - from.origin.x * across, to.origin.y - from.origin.y * up,
                                             _size.width * across, _size.height * up)];
    if (turned) [NSGraphicsContext setCurrentContext:context];
    CGContextEndTransparencyLayer(c);
    CGContextRestoreGState(c);
    return drawn;
}
- (CGImageRef)_bn_imageWide:(size_t)w high:(size_t)h of:(NSRect)part {
    if (!w || !h || w > 32768 || h > 32768 || part.size.width <= 0 || part.size.height <= 0) return NULL;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (!c) return NULL;
    CGContextScaleCTM(c, w / part.size.width, h / part.size.height);
    CGContextTranslateCTM(c, -part.origin.x, -part.origin.y);
    NSGraphicsContext *before = [NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    CGImageRef image = [self drawInRect:(NSRect){NSZeroPoint, _size}] ? CGBitmapContextCreateImage(c) : NULL;
    [NSGraphicsContext setCurrentContext:before];
    CGContextRelease(c);
    return image ? (CGImageRef)CFAutorelease(image) : NULL;
}
/* Whole pixels of the context: a rect between them is made to hold them. */
- (CGImageRef)CGImageForProposedRect:(NSRect *)proposed context:(NSGraphicsContext *)context hints:(NSDictionary *)hints {
    if (_size.width <= 0 || _size.height <= 0) return NULL;
    NSRect rect = proposed ? *proposed : (NSRect){NSZeroPoint, _size};
    CGContextRef c = context.CGContext;
    if (rect.size.width <= 0 || rect.size.height <= 0) return NULL;
    const CGRect pixels = CGRectIntegral(c ? CGContextConvertRectToDeviceSpace(c, rect) : rect);
    const CGRect whole = c ? CGContextConvertRectToUserSpace(c, pixels) : pixels;
    if (proposed) *proposed = whole;
    const CGFloat across = _size.width / rect.size.width, up = _size.height / rect.size.height;
    return [self _bn_imageWide:(size_t)pixels.size.width high:(size_t)pixels.size.height
                            of:NSMakeRect((whole.origin.x - rect.origin.x) * across, (whole.origin.y - rect.origin.y) * up,
                                          whole.size.width * across, whole.size.height * up)];
}

/* ---- the registry ---- */

static NSMutableArray<Class> *registry(void) {
    static NSMutableArray *classes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        classes = [@[ [NSBitmapImageRep class], [NSPDFImageRep class], [NSEPSImageRep class] ] mutableCopy];
    });
    return classes;
}
+ (NSArray<Class> *)registeredImageRepClasses {
    @synchronized(registry()) { return [registry() copy]; }
}
+ (void)registerImageRepClass:(Class)c {
    if (!c) return;
    @synchronized(registry()) {
        [registry() removeObject:c];
        [registry() addObject:c];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:NSImageRepRegistryDidChangeNotification object:c];
}
+ (void)unregisterImageRepClass:(Class)c {
    if (!c) return;
    @synchronized(registry()) { [registry() removeObject:c]; }
    [[NSNotificationCenter defaultCenter] postNotificationName:NSImageRepRegistryDidChangeNotification object:c];
}
static Class with_type(SEL types, NSString *type) {
    if (!type) return Nil;
    for (Class c in NSImageRep.registeredImageRepClasses)
        for (NSString *each in ((NSArray *(*)(id, SEL))[c methodForSelector:types])(c, types))
            if ([each caseInsensitiveCompare:type] == NSOrderedSame) return c;
    return Nil;
}
+ (Class)imageRepClassForType:(NSString *)type { return with_type(@selector(imageTypes), type); }
+ (Class)imageRepClassForFileType:(NSString *)type { return with_type(@selector(imageFileTypes), type) ?: with_type(@selector(imageTypes), type); }
+ (Class)imageRepClassForPasteboardType:(NSString *)type {
    return with_type(@selector(imagePasteboardTypes), type) ?: with_type(@selector(imageTypes), type);
}
+ (Class)imageRepClassForData:(NSData *)data {
    if (!data.length) return Nil;
    for (Class c in self.registeredImageRepClasses)
        if ([c canInitWithData:data]) return c;
    return Nil;
}
+ (BOOL)canInitWithData:(NSData *)data { return NO; }
+ (BOOL)canInitWithPasteboard:(NSPasteboard *)board {
    return [board availableTypeFromArray:self == [NSImageRep class] ? every(@selector(imageUnfilteredPasteboardTypes), nil)
                                                                    : [self imageUnfilteredPasteboardTypes]] != nil;
}
/* No filter services turn other files into pictures here, so the lists with
 * and without them are the same. */
+ (NSArray<NSString *> *)imageTypes { return self.imageUnfilteredTypes; }
+ (NSArray<NSString *> *)imageUnfilteredTypes { return @[]; }
+ (NSArray<NSString *> *)imageFileTypes { return [self imageUnfilteredFileTypes]; }
+ (NSArray<NSString *> *)imageUnfilteredFileTypes { return file_types(self.imageUnfilteredTypes); }
+ (NSArray<NSString *> *)imagePasteboardTypes { return [self imageUnfilteredPasteboardTypes]; }
+ (NSArray<NSString *> *)imageUnfilteredPasteboardTypes { return pasteboard_types(self.imageUnfilteredTypes); }

/* ---- pictures from files ---- */

/* By the class that says it reads the data, or the type; a subclass asked
 * itself reads it or not. */
static NSArray<NSImageRep *> *reps_of(Class asked, NSData *data, Class by_type) {
    if (!data) return nil;
    Class c = asked;
    if (c == [NSImageRep class]) c = [NSImageRep imageRepClassForData:data] ?: by_type;
    else if (![c canInitWithData:data]) return nil;
    NSArray *reps = nil;
    if ([c respondsToSelector:@selector(imageRepsWithData:)]) {
        reps = [c imageRepsWithData:data];
    } else if ([c respondsToSelector:@selector(imageRepWithData:)]) {
        NSImageRep *one = [c imageRepWithData:data];
        reps = one ? @[ one ] : nil;
    } else if ([c instancesRespondToSelector:@selector(initWithData:)]) {
        NSImageRep *one = [(NSBitmapImageRep *)[c alloc] initWithData:data];
        reps = one ? @[ one ] : nil;
    }
    return reps.count ? reps : nil;
}
NSArray<NSImageRep *> *bn_image_reps(NSData *data, NSString *filename) {
    NSString *name = filename.pathExtension;
    return reps_of([NSImageRep class], data, name.length ? [NSImageRep imageRepClassForFileType:name] : Nil);
}
+ (NSArray<NSImageRep *> *)imageRepsWithContentsOfFile:(NSString *)filename {
    NSData *data = filename ? [NSData dataWithContentsOfFile:filename] : nil;
    return self == [NSImageRep class] ? bn_image_reps(data, filename) : reps_of(self, data, Nil);
}
+ (__kindof NSImageRep *)imageRepWithContentsOfFile:(NSString *)filename { return [self imageRepsWithContentsOfFile:filename].firstObject; }
+ (NSArray<NSImageRep *> *)imageRepsWithContentsOfURL:(NSURL *)url {
    NSData *data = url ? [NSData dataWithContentsOfURL:url] : nil;
    return self == [NSImageRep class] ? bn_image_reps(data, url.path) : reps_of(self, data, Nil);
}
+ (__kindof NSImageRep *)imageRepWithContentsOfURL:(NSURL *)url { return [self imageRepsWithContentsOfURL:url].firstObject; }
+ (NSArray<NSImageRep *> *)imageRepsWithPasteboard:(NSPasteboard *)board {
    NSString *type = [board availableTypeFromArray:self == [NSImageRep class] ? every(@selector(imageUnfilteredPasteboardTypes), nil)
                                                                              : [self imageUnfilteredPasteboardTypes]];
    return type ? reps_of(self, [board dataForType:type], [NSImageRep imageRepClassForPasteboardType:type]) : nil;
}
+ (__kindof NSImageRep *)imageRepWithPasteboard:(NSPasteboard *)board { return [self imageRepsWithPasteboard:board].firstObject; }
@end

/* What any registered class reads, and icon files. */
@implementation NSImage (BittenImageTypes)
+ (NSArray<NSString *> *)imageTypes { return every(@selector(imageTypes), @"com.apple.icns"); }
+ (NSArray<NSString *> *)imageUnfilteredTypes { return every(@selector(imageUnfilteredTypes), @"com.apple.icns"); }
+ (NSArray<NSString *> *)imageFileTypes { return every(@selector(imageFileTypes), @"icns"); }
+ (NSArray<NSString *> *)imageUnfilteredFileTypes { return every(@selector(imageUnfilteredFileTypes), @"icns"); }
+ (NSArray<NSString *> *)imagePasteboardTypes { return every(@selector(imagePasteboardTypes), @"com.apple.icns"); }
+ (NSArray<NSString *> *)imageUnfilteredPasteboardTypes { return every(@selector(imageUnfilteredPasteboardTypes), @"com.apple.icns"); }
@end

@implementation NSPDFImageRep {
    NSData *_data;
    CGPDFDocumentRef _document;
    NSInteger _page;
}
+ (NSArray<NSString *> *)imageUnfilteredTypes { return @[ @"com.adobe.pdf" ]; }
+ (BOOL)canInitWithData:(NSData *)data { return data.length >= 5 && !memcmp(data.bytes, "%PDF-", 5); }
+ (instancetype)imageRepWithData:(NSData *)data { return [[self alloc] initWithData:data]; }
- (instancetype)initWithData:(NSData *)data {
    CGDataProviderRef provider = data ? CGDataProviderCreateWithCFData((__bridge CFDataRef)[data copy]) : NULL;
    CGPDFDocumentRef document = provider ? CGPDFDocumentCreateWithProvider(provider) : NULL;
    CGDataProviderRelease(provider);
    if (!document || !CGPDFDocumentGetPage(document, 1) || !(self = [super init])) {
        CGPDFDocumentRelease(document);
        return nil;
    }
    _data = [data copy];
    _document = document;
    self.alpha = YES;
    [self _bn_measure];
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder { return [self initWithData:[coder decodeObjectOfClass:[NSData class] forKey:@"NSPDFRepresentation"]]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeObject:_data forKey:@"NSPDFRepresentation"];
}
- (id)copyWithZone:(NSZone *)zone {
    NSPDFImageRep *copy = [[[self class] allocWithZone:zone] initWithData:_data];
    copy.currentPage = _page;
    [copy _bn_takeAttributesOf:self];
    return copy;
}
- (void)dealloc { CGPDFDocumentRelease(_document); }
- (NSData *)PDFRepresentation { return _data; }
- (NSInteger)pageCount { return (NSInteger)CGPDFDocumentGetNumberOfPages(_document); }
- (NSInteger)currentPage { return _page; }
- (void)setCurrentPage:(NSInteger)page {
    if (page < 0 || page >= self.pageCount) return;
    _page = page;
    [self _bn_measure];
}
- (CGPDFPageRef)_bn_page { return CGPDFDocumentGetPage(_document, (size_t)_page + 1); }
- (NSRect)bounds { return CGPDFPageGetBoxRect(self._bn_page, kCGPDFCropBox); }
/* As large as the page is read: one on its side is as wide as it is high. */
- (void)_bn_measure {
    NSSize s = self.bounds.size;
    self.size = CGPDFPageGetRotationAngle(self._bn_page) % 180 ? NSMakeSize(s.height, s.width) : s;
}
- (BOOL)draw {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    const CGRect all = {CGPointZero, self.size};
    if (!c) return NO;
    CGContextSaveGState(c);
    CGContextClipToRect(c, all);
    CGContextConcatCTM(c, CGPDFPageGetDrawingTransform(self._bn_page, kCGPDFCropBox, all, 0, false));
    CGContextDrawPDFPage(c, self._bn_page);
    CGContextRestoreGState(c);
    return YES;
}
@end

/* An EPS file's size and bytes. Nothing here runs PostScript, so it cannot
 * be drawn; a Mac draws none since macOS 14 either. */
@implementation NSEPSImageRep {
    NSData *_data;
    NSRect _box;
}
/* Where the PostScript is, in a file that may begin with a table for DOS. */
static NSRange postscript(NSData *data) {
    const uint8_t *b = data.bytes;
    const NSUInteger n = data.length;
    if (n >= 30 && !memcmp(b, "\xc5\xd0\xd3\xc6", 4)) {
        uint32_t at, length;
        memcpy(&at, b + 4, 4);
        memcpy(&length, b + 8, 4);
        if (at <= n && length <= n - at && length >= 4 && !memcmp(b + at, "%!PS", 4)) return NSMakeRange(at, length);
    }
    return n >= 11 && !memcmp(b, "%!PS-Adobe-", 11) ? NSMakeRange(0, n) : NSMakeRange(0, 0);
}
+ (NSArray<NSString *> *)imageUnfilteredTypes { return @[ @"com.adobe.encapsulated-postscript" ]; }
+ (BOOL)canInitWithData:(NSData *)data { return postscript(data).length > 0; }
+ (instancetype)imageRepWithData:(NSData *)data { return [[self alloc] initWithData:data]; }
- (instancetype)initWithData:(NSData *)data {
    const NSRange part = postscript(data);
    NSString *text = part.length ? [[NSString alloc] initWithData:[data subdataWithRange:part] encoding:NSISOLatin1StringEncoding] : nil;
    __block BOOL found = NO;
    __block NSRect box = NSZeroRect;
    /* The first that has numbers: "(atend)" sends to the one at the end. */
    [text enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        double v[4];
        if (![line hasPrefix:@"%%BoundingBox:"] || sscanf(line.UTF8String + 14, "%lf %lf %lf %lf", &v[0], &v[1], &v[2], &v[3]) != 4) return;
        box = NSMakeRect(v[0], v[1], v[2] - v[0], v[3] - v[1]);
        found = *stop = box.size.width > 0 && box.size.height > 0;
    }];
    if (!found || !(self = [super init])) return nil;
    _data = [data copy];
    _box = box;
    self.size = box.size;
    self.alpha = YES;
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder { return [self initWithData:[coder decodeObjectOfClass:[NSData class] forKey:@"NSEPSRepresentation"]]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeObject:_data forKey:@"NSEPSRepresentation"];
}
- (id)copyWithZone:(NSZone *)zone {
    NSEPSImageRep *copy = [[[self class] allocWithZone:zone] initWithData:_data];
    [copy _bn_takeAttributesOf:self];
    return copy;
}
- (NSData *)EPSRepresentation { return _data; }
- (NSRect)boundingBox { return _box; }
- (void)prepareGState {}
- (BOOL)draw {
    [self prepareGState];
    return NO;
}
@end

/* CoreImage, which AppKit does not link: whoever has an image has it. */
@protocol BNCoreImage
- (CGRect)extent;
+ (id)contextWithOptions:(NSDictionary *)options;
- (CGImageRef)createCGImage:(id)image fromRect:(CGRect)rect CF_RETURNS_RETAINED;
@end
CGImageRef bn_render_ci_image(id image) {
    const CGRect extent = [(id<BNCoreImage>)image extent];
    if (!image || CGRectIsInfinite(extent) || CGRectIsEmpty(extent)) return NULL;
    return [(id<BNCoreImage>)[(Class<BNCoreImage>)NSClassFromString(@"CIContext") contextWithOptions:nil] createCGImage:image fromRect:extent];
}
@implementation NSCIImageRep {
    CIImage *_image;
}
+ (instancetype)imageRepWithCIImage:(CIImage *)image { return [[self alloc] initWithCIImage:image]; }
- (instancetype)initWithCIImage:(CIImage *)image {
    if ((self = [super init])) {
        _image = image;
        const CGRect extent = image ? [(id<BNCoreImage>)image extent] : CGRectZero;
        self.size = extent.size;
        self.alpha = YES;
        if (!CGRectIsInfinite(extent)) {
            self.pixelsWide = (NSInteger)ceil(extent.size.width);
            self.pixelsHigh = (NSInteger)ceil(extent.size.height);
        }
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSCIImageRep *copy = [[[self class] allocWithZone:zone] initWithCIImage:_image];
    [copy _bn_takeAttributesOf:self];
    return copy;
}
- (CIImage *)CIImage { return _image; }
- (BOOL)draw {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    CGImageRef image = c ? bn_render_ci_image(_image) : NULL;
    if (!image) return NO;
    CGContextDrawImage(c, (CGRect){CGPointZero, self.size}, image);
    CGImageRelease(image);
    return YES;
}
@end

@implementation NSCustomImageRep {
    BOOL (^_handler)(NSRect);
    BOOL _flipped;
    SEL _selector;
    __weak id _delegate;
}
- (instancetype)initWithSize:(NSSize)size flipped:(BOOL)flipped drawingHandler:(BOOL (^)(NSRect))handler {
    if ((self = [super init])) {
        self.size = size;
        self.alpha = YES;
        _flipped = flipped;
        _handler = [handler copy];
    }
    return self;
}
- (instancetype)initWithDrawSelector:(SEL)selector delegate:(id)delegate {
    if ((self = [super init])) {
        self.alpha = YES;
        _selector = selector;
        _delegate = delegate;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSCustomImageRep *copy = [super copyWithZone:zone];
    copy->_handler = _handler;
    copy->_flipped = _flipped;
    copy->_selector = _selector;
    copy->_delegate = _delegate;
    return copy;
}
- (BOOL (^)(NSRect))drawingHandler { return _handler; }
- (SEL)drawSelector { return _selector; }
- (id)delegate { return _delegate; }
- (BOOL)draw {
    if (!_handler) {
        id delegate = _delegate;
        if (!_selector || ![delegate respondsToSelector:_selector]) return NO;
        ((void (*)(id, SEL, id))[delegate methodForSelector:_selector])(delegate, _selector, self);
        return YES;
    }
    NSGraphicsContext *context = [NSGraphicsContext currentContext];
    CGContextRef c = context.CGContext;
    if (!c) return NO;
    const NSRect all = {NSZeroPoint, self.size};
    CGContextSaveGState(c);
    if (context.isFlipped != _flipped) {
        CGContextTranslateCTM(c, 0, all.size.height);
        CGContextScaleCTM(c, 1, -1);
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:_flipped]];
    }
    BOOL drawn = _handler(all);
    [NSGraphicsContext setCurrentContext:context];
    CGContextRestoreGState(c);
    return drawn;
}
@end
