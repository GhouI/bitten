/* Vision without its models: requests are made and copied as on macOS, and
 * performing one fails, to the caller and to the request's handler, as it
 * does on a Mac that cannot run them ("Could not create inference context",
 * com.apple.vis 9). None may seem to have looked and seen nothing. */
#import <Vision/Vision.h>

NSErrorDomain const VNErrorDomain = @"com.apple.vis";
#define SYMBOLOGY(name) VNBarcodeSymbology const VNBarcodeSymbology##name = @"VNBarcodeSymbology" #name;
SYMBOLOGY(Aztec)
SYMBOLOGY(Code39)
SYMBOLOGY(Code39Checksum)
SYMBOLOGY(Code39FullASCII)
SYMBOLOGY(Code39FullASCIIChecksum)
SYMBOLOGY(Code93)
SYMBOLOGY(Code93i)
SYMBOLOGY(Code128)
SYMBOLOGY(DataMatrix)
SYMBOLOGY(EAN8)
SYMBOLOGY(EAN13)
SYMBOLOGY(I2of5)
SYMBOLOGY(I2of5Checksum)
SYMBOLOGY(ITF14)
SYMBOLOGY(PDF417)
SYMBOLOGY(QR)
SYMBOLOGY(UPCE)

@implementation VNRequest {
@public
    BOOL _cancelled;
}
+ (NSUInteger)defaultRevision { return 1; }
+ (NSUInteger)currentRevision { return 1; }
+ (NSIndexSet *)supportedRevisions { return [NSIndexSet indexSetWithIndex:1]; }
- (instancetype)init { return [self initWithCompletionHandler:nil]; }
- (instancetype)initWithCompletionHandler:(VNRequestCompletionHandler)handler {
    if ((self = [super init])) {
        _completionHandler = [handler copy];
        _revision = [[self class] defaultRevision];
    }
    return self;
}
- (NSArray *)results { return nil; }
- (void)cancel { _cancelled = YES; }
- (id)copyWithZone:(NSZone *)zone {
    VNRequest *r = [[[self class] alloc] initWithCompletionHandler:_completionHandler];
    r.preferBackgroundProcessing = _preferBackgroundProcessing;
    r.usesCPUOnly = _usesCPUOnly;
    r.revision = _revision;
    return r;
}
@end
@implementation VNImageBasedRequest
- (instancetype)initWithCompletionHandler:(VNRequestCompletionHandler)handler {
    if ((self = [super initWithCompletionHandler:handler])) _regionOfInterest = CGRectMake(0, 0, 1, 1);
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    VNImageBasedRequest *r = [super copyWithZone:zone];
    r.regionOfInterest = _regionOfInterest;
    return r;
}
@end
@implementation VNDetectBarcodesRequest
+ (NSArray<VNBarcodeSymbology> *)supportedSymbologies { return @[]; }
- (NSArray<VNBarcodeSymbology> *)supportedSymbologiesAndReturnError:(NSError **)error { return @[]; }
- (instancetype)initWithCompletionHandler:(VNRequestCompletionHandler)handler {
    if ((self = [super initWithCompletionHandler:handler])) _symbologies = @[];
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    VNDetectBarcodesRequest *r = [super copyWithZone:zone];
    r.symbologies = _symbologies;
    return r;
}
@end
@implementation VNDetectFaceRectanglesRequest
@end
@implementation VNDetectFaceLandmarksRequest
- (id)copyWithZone:(NSZone *)zone {
    VNDetectFaceLandmarksRequest *r = [super copyWithZone:zone];
    r.inputFaceObservations = _inputFaceObservations;
    return r;
}
@end

/* What the image is does not matter: nothing looks at it. */
@implementation VNImageRequestHandler
- (instancetype)initWithCGImage:(CGImageRef)image options:(NSDictionary *)options { return [super init]; }
- (instancetype)initWithCGImage:(CGImageRef)image orientation:(uint32_t)o options:(NSDictionary *)options { return [super init]; }
- (instancetype)initWithCVPixelBuffer:(CVPixelBufferRef)b options:(NSDictionary *)options { return [super init]; }
- (instancetype)initWithCVPixelBuffer:(CVPixelBufferRef)b orientation:(uint32_t)o options:(NSDictionary *)options { return [super init]; }
- (instancetype)initWithCIImage:(id)image options:(NSDictionary *)options { return [super init]; }
- (instancetype)initWithCIImage:(id)image orientation:(uint32_t)o options:(NSDictionary *)options { return [super init]; }
- (instancetype)initWithURL:(NSURL *)url options:(NSDictionary *)options { return [super init]; }
- (instancetype)initWithURL:(NSURL *)url orientation:(uint32_t)o options:(NSDictionary *)options { return [super init]; }
- (instancetype)initWithData:(NSData *)data options:(NSDictionary *)options { return [super init]; }
- (instancetype)initWithData:(NSData *)data orientation:(uint32_t)o options:(NSDictionary *)options { return [super init]; }
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests error:(NSError **)error {
    NSError *first = nil;
    for (VNRequest *r in requests) {
        NSError *e = r->_cancelled
                         ? [NSError errorWithDomain:VNErrorDomain code:VNErrorRequestCancelled userInfo:nil]
                         : [NSError errorWithDomain:VNErrorDomain code:VNErrorInternalError
                                           userInfo:@{NSLocalizedDescriptionKey : @"Could not create inference context"}];
        if (r.completionHandler) r.completionHandler(r, e);
        first = first ?: e;
    }
    if (first && error) *error = first;
    return !first;
}
@end
