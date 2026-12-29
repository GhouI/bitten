/* bitten SDK: Vision: requests for what is in an image. */
#ifndef BITTEN_VISION_H
#define BITTEN_VISION_H
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreVideo/CoreVideo.h>

#pragma clang assume_nonnull begin

@class VNRequest;
extern NSErrorDomain const VNErrorDomain;
typedef NS_ENUM(NSInteger, VNErrorCode) {
    VNErrorOK = 0, VNErrorRequestCancelled, VNErrorInvalidFormat, VNErrorOperationFailed, VNErrorOutOfBoundsError, VNErrorInvalidOption,
    VNErrorIOError, VNErrorMissingOption, VNErrorNotImplemented, VNErrorInternalError,
};
typedef NSString *VNBarcodeSymbology NS_TYPED_ENUM;
extern VNBarcodeSymbology const VNBarcodeSymbologyAztec, VNBarcodeSymbologyCode39, VNBarcodeSymbologyCode39Checksum,
    VNBarcodeSymbologyCode39FullASCII, VNBarcodeSymbologyCode39FullASCIIChecksum, VNBarcodeSymbologyCode93, VNBarcodeSymbologyCode93i,
    VNBarcodeSymbologyCode128, VNBarcodeSymbologyDataMatrix, VNBarcodeSymbologyEAN8, VNBarcodeSymbologyEAN13, VNBarcodeSymbologyI2of5,
    VNBarcodeSymbologyI2of5Checksum, VNBarcodeSymbologyITF14, VNBarcodeSymbologyPDF417, VNBarcodeSymbologyQR, VNBarcodeSymbologyUPCE;
typedef void (^VNRequestCompletionHandler)(VNRequest *request, NSError *_Nullable error);

@interface VNRequest : NSObject <NSCopying>
- (instancetype)initWithCompletionHandler:(nullable VNRequestCompletionHandler)completionHandler;
@property BOOL preferBackgroundProcessing, usesCPUOnly;
@property (nullable, readonly, copy) NSArray *results;
@property (nullable, readonly, copy) VNRequestCompletionHandler completionHandler;
@property NSUInteger revision;
@property (class, readonly, copy) NSIndexSet *supportedRevisions;
@property (class, readonly) NSUInteger defaultRevision, currentRevision;
- (void)cancel;
@end
@interface VNImageBasedRequest : VNRequest
@property CGRect regionOfInterest;
@end
@interface VNDetectBarcodesRequest : VNImageBasedRequest
@property (class, readonly, copy) NSArray<VNBarcodeSymbology> *supportedSymbologies;
- (nullable NSArray<VNBarcodeSymbology> *)supportedSymbologiesAndReturnError:(NSError **)error;
@property (copy) NSArray<VNBarcodeSymbology> *symbologies;
@end
@interface VNDetectFaceRectanglesRequest : VNImageBasedRequest
@end
@interface VNDetectFaceLandmarksRequest : VNImageBasedRequest
@property (nullable, copy) NSArray *inputFaceObservations;
@end

@interface VNImageRequestHandler : NSObject
- (instancetype)initWithCGImage:(CGImageRef)image options:(NSDictionary<NSString *, id> *)options;
- (instancetype)initWithCGImage:(CGImageRef)image orientation:(uint32_t)orientation options:(NSDictionary<NSString *, id> *)options;
- (instancetype)initWithCVPixelBuffer:(CVPixelBufferRef)pixelBuffer options:(NSDictionary<NSString *, id> *)options;
- (instancetype)initWithCVPixelBuffer:(CVPixelBufferRef)pixelBuffer orientation:(uint32_t)orientation options:(NSDictionary<NSString *, id> *)options;
- (instancetype)initWithCIImage:(id)image options:(NSDictionary<NSString *, id> *)options;
- (instancetype)initWithCIImage:(id)image orientation:(uint32_t)orientation options:(NSDictionary<NSString *, id> *)options;
- (instancetype)initWithURL:(NSURL *)imageURL options:(NSDictionary<NSString *, id> *)options;
- (instancetype)initWithURL:(NSURL *)imageURL orientation:(uint32_t)orientation options:(NSDictionary<NSString *, id> *)options;
- (instancetype)initWithData:(NSData *)imageData options:(NSDictionary<NSString *, id> *)options;
- (instancetype)initWithData:(NSData *)imageData orientation:(uint32_t)orientation options:(NSDictionary<NSString *, id> *)options;
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests error:(NSError **)error;
@end

#pragma clang assume_nonnull end
#endif
