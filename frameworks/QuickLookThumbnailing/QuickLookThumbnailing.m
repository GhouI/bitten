/* Thumbnails of files (see the header). */
#import <ImageIO/ImageIO.h>
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>

NSErrorDomain const QLThumbnailErrorDomain = @"QLThumbnailErrorDomain";

@interface QLThumbnailGenerationRequest ()
@property (readonly) NSURL *bn_url;
@property BOOL bn_cancelled;
@end
@implementation QLThumbnailGenerationRequest
- (instancetype)initWithFileAtURL:(NSURL *)url size:(CGSize)size scale:(CGFloat)scale
              representationTypes:(QLThumbnailGenerationRequestRepresentationTypes)types {
    if ((self = [super init])) {
        _bn_url = [url copy];
        _size = size;
        _scale = scale;
        _representationTypes = types;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    QLThumbnailGenerationRequest *copy = [[[self class] allocWithZone:zone] initWithFileAtURL:_bn_url size:_size scale:_scale representationTypes:_representationTypes];
    copy.contentType = _contentType;
    copy.minimumDimension = _minimumDimension;
    copy.iconMode = _iconMode;
    return copy;
}
@end

@implementation QLThumbnailRepresentation {
    CGFloat _scale;
}
- (instancetype)initWithBNImage:(CGImageRef)image type:(QLThumbnailRepresentationType)type scale:(CGFloat)scale {
    if ((self = [super init])) {
        _CGImage = CGImageRetain(image);
        _type = type;
        _scale = scale > 0 ? scale : 1;
    }
    return self;
}
- (void)dealloc { CGImageRelease(_CGImage); }
- (CGRect)contentRect { return CGRectMake(0, 0, CGImageGetWidth(_CGImage) / _scale, CGImageGetHeight(_CGImage) / _scale); }
- (NSImage *)NSImage { return [[NSImage alloc] initWithCGImage:_CGImage size:self.contentRect.size]; }
@end

static NSError *failure(QLThumbnailError code, NSURL *url) {
    return [NSError errorWithDomain:QLThumbnailErrorDomain code:code userInfo:url ? @{NSURLErrorKey: url} : nil];
}
static CGFloat number(NSDictionary *values, CFStringRef key) { return [values[(__bridge NSString *)key] doubleValue]; }

/* The picture in an image file, no larger than asked for and never enlarged. */
static CGImageRef copy_picture(QLThumbnailGenerationRequest *request) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)request.bn_url, NULL);
    if (!source) return NULL;
    NSDictionary *values = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, 0, NULL);
    CGFloat width = number(values, kCGImagePropertyPixelWidth), height = number(values, kCGImagePropertyPixelHeight);
    if (number(values, kCGImagePropertyOrientation) > 4) { /* lies on its side */
        CGFloat swap = width;
        width = height;
        height = swap;
    }
    CGImageRef image = NULL;
    if (width > 0 && height > 0) {
        CGFloat fit = MIN(1, MIN(request.size.width * request.scale / width, request.size.height * request.scale / height));
        NSDictionary *options = @{
            (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
            (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
            (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(MAX(1, (NSInteger)(MAX(width, height) * fit))),
        };
        image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    }
    CFRelease(source);
    return image;
}
static CGImageRef copy_icon(QLThumbnailGenerationRequest *request) {
    __block CGImageRef image = NULL;
    void (^draw)(void) = ^{
        CGFloat side = MIN(request.size.width, request.size.height) * request.scale;
        NSRect rect = NSMakeRect(0, 0, side, side);
        NSImage *icon = [NSWorkspace.sharedWorkspace iconForFile:request.bn_url.path];
        icon.size = rect.size;
        image = CGImageRetain([icon CGImageForProposedRect:&rect context:nil hints:nil]);
    };
    if ([NSThread isMainThread]) draw();
    else dispatch_sync(dispatch_get_main_queue(), draw);
    return image;
}

@implementation QLThumbnailGenerator {
    dispatch_queue_t _queue;
}
+ (QLThumbnailGenerator *)sharedGenerator {
    static QLThumbnailGenerator *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}
- (instancetype)init {
    if ((self = [super init])) _queue = dispatch_queue_create("com.apple.quicklook.thumbnails", DISPATCH_QUEUE_CONCURRENT);
    return self;
}

- (QLThumbnailRepresentation *)bn_representationOfType:(QLThumbnailRepresentationType)type request:(QLThumbnailGenerationRequest *)request
                                                 error:(NSError **)error {
    *error = nil;
    if (request.bn_cancelled) *error = failure(QLThumbnailErrorRequestCancelled, request.bn_url);
    else if (!request.bn_url.isFileURL || !(request.size.width > 0 && request.size.height > 0 && request.scale > 0) ||
             ![NSFileManager.defaultManager fileExistsAtPath:request.bn_url.path])
        *error = failure(QLThumbnailErrorRequestInvalid, request.bn_url);
    if (*error) return nil;
    CGImageRef image = type == QLThumbnailRepresentationTypeIcon ? copy_icon(request) : copy_picture(request);
    if (!image) {
        *error = failure(QLThumbnailErrorGenerationFailed, request.bn_url);
        return nil;
    }
    QLThumbnailRepresentation *made = [[QLThumbnailRepresentation alloc] initWithBNImage:image type:type scale:request.scale];
    CGImageRelease(image);
    return made;
}
- (QLThumbnailRepresentation *)bn_bestForRequest:(QLThumbnailGenerationRequest *)request error:(NSError **)error {
    *error = failure(QLThumbnailErrorRequestInvalid, request.bn_url);
    QLThumbnailRepresentation *best = nil;
    for (NSInteger type = QLThumbnailRepresentationTypeThumbnail; type >= 0 && !best; type--)
        if (request.representationTypes & (NSUInteger)1 << type) best = [self bn_representationOfType:type request:request error:error];
    return best;
}
- (void)generateBestRepresentationForRequest:(QLThumbnailGenerationRequest *)request
                           completionHandler:(void (^)(QLThumbnailRepresentation *, NSError *))handler {
    dispatch_async(_queue, ^{
        NSError *error = nil;
        QLThumbnailRepresentation *best = [self bn_bestForRequest:request error:&error];
        handler(best, error);
    });
}
/* Worst first, as each better one replaces the one before. */
- (void)generateRepresentationsForRequest:(QLThumbnailGenerationRequest *)request
                            updateHandler:(void (^)(QLThumbnailRepresentation *, QLThumbnailRepresentationType, NSError *))handler {
    dispatch_async(_queue, ^{
        for (NSInteger type = 0; type <= QLThumbnailRepresentationTypeThumbnail; type++) {
            if (!(request.representationTypes & (NSUInteger)1 << type)) continue;
            NSError *error = nil;
            QLThumbnailRepresentation *made = [self bn_representationOfType:type request:request error:&error];
            if (handler) handler(made, type, error);
        }
    });
}
- (void)cancelRequest:(QLThumbnailGenerationRequest *)request { request.bn_cancelled = YES; }
- (void)saveBestRepresentationForRequest:(QLThumbnailGenerationRequest *)request toFileAtURL:(NSURL *)url withContentType:(NSString *)type
                       completionHandler:(void (^)(NSError *))handler {
    [self generateBestRepresentationForRequest:request completionHandler:^(QLThumbnailRepresentation *made, NSError *error) {
        if (made) {
            NSBitmapImageRep *pixels = [[NSBitmapImageRep alloc] initWithCGImage:made.CGImage];
            NSData *file = [type isEqualToString:@"public.png"] ? [pixels representationUsingType:4 /* PNG */ properties:@{}] : nil;
            if (![file writeToURL:url atomically:YES]) error = failure(QLThumbnailErrorSavingToURLFailed, url);
        }
        handler(error);
    }];
}
@end
