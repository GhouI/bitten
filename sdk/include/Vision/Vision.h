/* Vision: finding things in pictures. There is no detector here: requests
 * are made and configured as usual, and performing them fails with
 * VNErrorNotImplemented. */
#ifndef BITTEN_VISION_H
#define BITTEN_VISION_H
#import <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>

#pragma clang assume_nonnull begin

extern NSString *const VNErrorDomain;
typedef NS_ENUM(NSInteger, VNErrorCode) { VNErrorNotImplemented = 8 };

typedef NSString *VNBarcodeSymbology NS_TYPED_ENUM;
extern VNBarcodeSymbology const VNBarcodeSymbologyAztec, VNBarcodeSymbologyCode39, VNBarcodeSymbologyCode39Checksum,
    VNBarcodeSymbologyCode39FullASCII, VNBarcodeSymbologyCode39FullASCIIChecksum, VNBarcodeSymbologyCode93, VNBarcodeSymbologyCode93i,
    VNBarcodeSymbologyCode128, VNBarcodeSymbologyDataMatrix, VNBarcodeSymbologyEAN8, VNBarcodeSymbologyEAN13, VNBarcodeSymbologyI2of5,
    VNBarcodeSymbologyI2of5Checksum, VNBarcodeSymbologyITF14, VNBarcodeSymbologyPDF417, VNBarcodeSymbologyQR, VNBarcodeSymbologyUPCE;

@class VNRequest;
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
@interface VNDetectFaceLandmarksRequest : VNImageBasedRequest
@end
@interface VNDetectBarcodesRequest : VNImageBasedRequest
@property (class, readonly, copy) NSArray<VNBarcodeSymbology> *supportedSymbologies;
- (nullable NSArray<VNBarcodeSymbology> *)supportedSymbologiesAndReturnError:(NSError **)error;
@property (copy) NSArray<VNBarcodeSymbology> *symbologies;
@end

@interface VNImageRequestHandler : NSObject
- (instancetype)initWithCGImage:(CGImageRef)image options:(NSDictionary *)options;
- (instancetype)initWithCGImage:(CGImageRef)image orientation:(uint32_t)orientation options:(NSDictionary *)options;
- (instancetype)initWithCIImage:(id)image options:(NSDictionary *)options;
- (instancetype)initWithCIImage:(id)image orientation:(uint32_t)orientation options:(NSDictionary *)options;
- (instancetype)initWithCVPixelBuffer:(CFTypeRef)buffer options:(NSDictionary *)options;
- (instancetype)initWithCVPixelBuffer:(CFTypeRef)buffer orientation:(uint32_t)orientation options:(NSDictionary *)options;
- (instancetype)initWithURL:(NSURL *)url options:(NSDictionary *)options;
- (instancetype)initWithURL:(NSURL *)url orientation:(uint32_t)orientation options:(NSDictionary *)options;
- (instancetype)initWithData:(NSData *)data options:(NSDictionary *)options;
- (instancetype)initWithData:(NSData *)data orientation:(uint32_t)orientation options:(NSDictionary *)options;
- (BOOL)performRequests:(NSArray<VNRequest *> *)requests error:(NSError **)error;
@end

#pragma clang assume_nonnull end
#endif
