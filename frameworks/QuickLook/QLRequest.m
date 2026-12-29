/* One thumbnail or preview being made, and turning the answer into a picture. */
#import <ImageIO/ImageIO.h>
#include <dlfcn.h>
#include <math.h>
#import "QLHost.h"

typedef struct CGDataConsumer *CGDataConsumerRef;
extern unsigned long CFStringConvertEncodingToNSStringEncoding(CFStringEncoding);

@implementation BNQLRequest {
    BNQLGenerator *_generator;
    CGContextRef _context;
    NSMutableData *_pdf;
}
- (instancetype)initForPreview:(BOOL)preview ofURL:(NSURL *)url size:(CGSize)size scale:(CGFloat)scale icon:(BOOL)icon {
    if (!(self = [super init])) return nil;
    _preview = preview;
    _url = [url copy];
    _size = size;
    _scale = scale > 0 ? scale : 1;
    _options = preview ? @{} : @{(__bridge id)kQLThumbnailOptionScaleFactorKey: @(_scale), (__bridge id)kQLThumbnailOptionIconModeKey: @(icon)};
    NSString *type = nil;
    [url.URLByResolvingSymlinksInPath getResourceValue:&type forKey:NSURLTypeIdentifierKey error:NULL];
    _type = type;
    return self;
}
- (void)dealloc {
    CGImageRelease(_image);
    CGContextRelease(_context);
}
- (NSBundle *)generatorBundle { return _generator.bundle; }

- (BOOL)run {
    if (!_type || self.cancelled) return NO;
    NSUInteger claimed, own = NSNotFound;
    NSString *as = nil;
    /* A thumbnail QuickLook makes itself is of a picture only. */
    for (NSString *each in _preview ? @[ @"public.image", @"public.html", @"public.text", @"com.adobe.pdf" ] : @[ @"public.image" ]) {
        NSUInteger d = BNQLDistance(_type, each);
        if (d >= own) continue;
        own = d;
        as = each;
    }
    BNQLGenerator *generator = [BNQLGenerator generatorForType:_type distance:&claimed];
    if (generator && claimed <= own) {
        @synchronized(self) { _generator = generator; }
        [generator generate:self];
        _document = nil;
        if (self.cancelled) return NO;
        if (_image || _data) return YES;
    }
    if (!as) return NO;
    [self answerData:[NSData dataWithContentsOfURL:_url] type:_type properties:nil];
    return _data != nil;
}
- (void)cancel {
    BNQLGenerator *running;
    @synchronized(self) {
        if (_cancelled) return;
        _cancelled = YES;
        running = _generator;
    }
    [running cancel:self];
}

- (void)answerData:(NSData *)data type:(NSString *)type properties:(NSDictionary *)properties {
    _data = [data copy];
    _dataType = [type copy];
    _properties = [properties copy];
}
- (void)answerImage:(CGImageRef)image properties:(NSDictionary *)properties {
    CGImageRetain(image);
    CGImageRelease(_image);
    _image = image;
    _properties = [properties copy];
}
- (NSString *)text {
    if (!_data || BNQLDistance(_dataType, @"public.text") == NSNotFound || BNQLDistance(_dataType, @"public.html") != NSNotFound ||
        BNQLDistance(_dataType, @"public.rtf") != NSNotFound) return nil;
    NSNumber *said = _properties[(__bridge id)kQLPreviewPropertyStringEncodingKey];
    if (said) {
        NSString *text = [[NSString alloc] initWithData:_data encoding:CFStringConvertEncodingToNSStringEncoding(said.unsignedIntValue)];
        if (text) return text;
    }
    const uint8_t *bytes = _data.bytes;
    if (_data.length > 1 && ((bytes[0] == 0xff && bytes[1] == 0xfe) || (bytes[0] == 0xfe && bytes[1] == 0xff)))
        return [[NSString alloc] initWithData:_data encoding:NSUTF16StringEncoding];
    return [[NSString alloc] initWithData:_data encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:_data encoding:NSISOLatin1StringEncoding];
}

static CGContextRef create_bitmap(CGFloat width, CGFloat height) {
    if (!(width >= 1 && height >= 1 && width * height < 1e9)) return NULL;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef made = CGBitmapContextCreate(NULL, (size_t)width, (size_t)height, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    return made;
}
/* The first page of a text, on paper of the size letters have. */
static CGImageRef create_page(NSString *text, CGFloat width, CGFloat height) {
    CGFloat fit = MIN(width / 612, height / 792);
    CGContextRef page = create_bitmap(MAX(1, floor(612 * fit)), MAX(1, floor(792 * fit)));
    if (!page) return NULL;
    CGContextSetRGBFillColor(page, 1, 1, 1, 1);
    CGContextFillRect(page, CGRectMake(0, 0, CGBitmapContextGetWidth(page), CGBitmapContextGetHeight(page)));
    CGContextTranslateCTM(page, 0, CGBitmapContextGetHeight(page));
    CGContextScaleCTM(page, fit, -fit);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:page flipped:YES];
    [text.length > 6000 ? [text substringToIndex:6000] : text drawInRect:NSMakeRect(36, 36, 540, 720)
        withAttributes:@{NSFontAttributeName: [NSFont userFixedPitchFontOfSize:11], NSForegroundColorAttributeName: NSColor.blackColor}];
    [NSGraphicsContext restoreGraphicsState];
    CGImageRef image = CGBitmapContextCreateImage(page);
    CGContextRelease(page);
    return image;
}
static CGFloat number(NSDictionary *values, CFStringRef key) { return [values[(__bridge NSString *)key] doubleValue]; }
static CGImageRef create_from_file(NSData *data, CGFloat width, CGFloat height) {
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return NULL;
    NSDictionary *values = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, 0, NULL);
    CGFloat w = number(values, kCGImagePropertyPixelWidth), h = number(values, kCGImagePropertyPixelHeight);
    if (number(values, kCGImagePropertyOrientation) > 4) { /* lies on its side */
        CGFloat swap = w;
        w = h;
        h = swap;
    }
    CGImageRef image = NULL;
    if (w > 0 && h > 0) {
        CGFloat fit = MIN(1, MIN(width / w, height / h));
        NSDictionary *options = @{
            (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
            (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
            (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(MAX(1, (NSInteger)(MAX(w, h) * fit))),
        };
        image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    }
    CFRelease(source);
    return image;
}
- (CGImageRef)copyPicture {
    CGFloat width = _size.width * _scale, height = _size.height * _scale;
    if (!_image) {
        if (BNQLDistance(_dataType, @"public.image") != NSNotFound) return create_from_file(_data, width, height);
        NSString *text = self.text;
        return text ? create_page(text, width, height) : NULL;
    }
    CGFloat w = CGImageGetWidth(_image), h = CGImageGetHeight(_image), fit = MIN(width / w, height / h);
    if (fit >= 1) return CGImageRetain(_image);
    CGContextRef smaller = create_bitmap(MAX(1, floor(w * fit)), MAX(1, floor(h * fit)));
    if (!smaller) return NULL;
    CGContextDrawImage(smaller, CGRectMake(0, 0, CGBitmapContextGetWidth(smaller), CGBitmapContextGetHeight(smaller)), _image);
    CGImageRef image = CGBitmapContextCreateImage(smaller);
    CGContextRelease(smaller);
    return image;
}

- (CGContextRef)createContext:(CGSize)size bitmap:(BOOL)bitmap properties:(NSDictionary *)properties {
    CGFloat scale = bitmap ? 1 : _preview ? 2 : _scale;
    CGContextRef context = create_bitmap(ceil(size.width * scale), ceil(size.height * scale));
    if (!context) return NULL;
    CGContextScaleCTM(context, scale, scale);
    [self setContext:context properties:properties];
    return context;
}
- (void)setContext:(CGContextRef)context properties:(NSDictionary *)properties {
    CGContextRelease(_context);
    _context = CGContextRetain(context);
    _pdf = nil;
    _properties = [properties copy];
}
/* Looked up, as CoreGraphics may not write PDF. */
- (CGContextRef)createPDFContext:(const CGRect *)box info:(CFDictionaryRef)info properties:(NSDictionary *)properties {
    CGContextRef (*create)(CGDataConsumerRef, const CGRect *, CFDictionaryRef) = dlsym(RTLD_DEFAULT, "CGPDFContextCreate");
    CGDataConsumerRef (*into)(void *) = dlsym(RTLD_DEFAULT, "CGDataConsumerCreateWithCFData");
    void (*release)(CGDataConsumerRef) = dlsym(RTLD_DEFAULT, "CGDataConsumerRelease");
    if (!create || !into || !release) return NULL;
    NSMutableData *pdf = [NSMutableData data];
    CGDataConsumerRef consumer = into((__bridge void *)pdf);
    CGContextRef context = create(consumer, box, info);
    release(consumer);
    if (!context) return NULL;
    [self setContext:context properties:properties];
    _pdf = pdf;
    return context;
}
- (void)flushContext:(CGContextRef)context {
    if (!context || context != _context) return;
    if (_pdf) {
        void (*close)(CGContextRef) = dlsym(RTLD_DEFAULT, "CGPDFContextClose");
        if (close) close(context);
        [self answerData:_pdf type:@"com.adobe.pdf" properties:_properties];
        return;
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    [self answerImage:image properties:_properties];
    CGImageRelease(image);
}
@end
