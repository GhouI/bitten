/* Vision without detectors (see the header). A program is told what can be
 * found, nothing, before it asks; one that asks anyway gets an error in the
 * request's completion handler and from the handler, as from Apple's. */
#import <Vision/Vision.h>

NSString *const VNErrorDomain = @"com.apple.Vis";
#define SYMBOLOGY(name) VNBarcodeSymbology const VNBarcodeSymbology##name = @"VNBarcodeSymbology" #name;
SYMBOLOGY(Aztec) SYMBOLOGY(Code39) SYMBOLOGY(Code39Checksum) SYMBOLOGY(Code39FullASCII) SYMBOLOGY(Code39FullASCIIChecksum)
SYMBOLOGY(Code93) SYMBOLOGY(Code93i) SYMBOLOGY(Code128) SYMBOLOGY(DataMatrix) SYMBOLOGY(EAN8) SYMBOLOGY(EAN13) SYMBOLOGY(I2of5)
SYMBOLOGY(I2of5Checksum) SYMBOLOGY(ITF14) SYMBOLOGY(PDF417) SYMBOLOGY(QR) SYMBOLOGY(UPCE)

@implementation VNRequest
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
- (id)copyWithZone:(NSZone *)zone {
    VNRequest *r = [[[self class] alloc] initWithCompletionHandler:_completionHandler];
    r.revision = _revision;
    r.preferBackgroundProcessing = _preferBackgroundProcessing;
    r.usesCPUOnly = _usesCPUOnly;
    return r;
}
- (void)cancel {}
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
@implementation VNDetectFaceLandmarksRequest
@end
@implementation VNDetectBarcodesRequest
+ (NSArray *)supportedSymbologies { return @[]; }
- (NSArray *)supportedSymbologiesAndReturnError:(NSError **)error { return @[]; }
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

@implementation VNImageRequestHandler
#define FROM(what, type) \
    - (instancetype)initWith##what:(type)image options:(NSDictionary *)options { return [self init]; } \
    - (instancetype)initWith##what:(type)image orientation:(uint32_t)orientation options:(NSDictionary *)options { return [self init]; }
FROM(CGImage, CGImageRef)
FROM(CIImage, id)
FROM(CVPixelBuffer, CFTypeRef)
FROM(URL, NSURL *)
FROM(Data, NSData *)
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests error:(NSError **)error {
    if (!requests.count) return YES;
    NSError *failure = [NSError errorWithDomain:VNErrorDomain code:VNErrorNotImplemented
                                       userInfo:@{NSLocalizedDescriptionKey: @"No detector is available."}];
    for (VNRequest *request in requests) if (request.completionHandler) request.completionHandler(request, failure);
    if (error) *error = failure;
    return NO;
}
@end
