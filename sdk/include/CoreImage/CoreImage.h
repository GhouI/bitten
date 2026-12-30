/* CoreImage over CoreGraphics, on the CPU: images are CGImages (or a
 * solid colour), filters run when a context renders them. Filters:
 * CIColorMonochrome, CIColorInvert, CISepiaTone, CIColorControls,
 * CISourceOverCompositing, CIConstantColorGenerator; others are nil. */
#ifndef BITTEN_COREIMAGE_H
#define BITTEN_COREIMAGE_H
#import <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>

#pragma clang assume_nonnull begin

typedef NSString *CIImageOption NS_TYPED_ENUM;
typedef NSString *CIContextOption NS_TYPED_ENUM;
extern CIImageOption const kCIImageColorSpace;
extern CIContextOption const kCIContextCacheIntermediates, kCIContextWorkingColorSpace, kCIContextUseSoftwareRenderer;
extern NSString *const kCIInputImageKey, *const kCIInputBackgroundImageKey, *const kCIInputColorKey,
    *const kCIInputIntensityKey, *const kCIInputSaturationKey, *const kCIInputBrightnessKey,
    *const kCIInputContrastKey, *const kCIOutputImageKey;

extern CIContextOption const kCIContextOutputColorSpace;
extern NSString *const kCIAttributeClass, *const kCIAttributeDefault, *const kCIAttributeSliderMin, *const kCIAttributeSliderMax,
    *const kCIAttributeType, *const kCICategoryGenerator;
typedef int CIFormat;
extern CIFormat kCIFormatARGB8, kCIFormatRGBA8, kCIFormatBGRA8;

/* Some numbers: a point, a rectangle, a row of a colour matrix. */
@interface CIVector : NSObject <NSCopying>
+ (instancetype)vectorWithValues:(const CGFloat *)values count:(size_t)count;
+ (instancetype)vectorWithX:(CGFloat)x;
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y;
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z;
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z W:(CGFloat)w;
+ (instancetype)vectorWithCGPoint:(CGPoint)p;
+ (instancetype)vectorWithCGRect:(CGRect)r;
+ (instancetype)vectorWithCGAffineTransform:(CGAffineTransform)t;
+ (instancetype)vectorWithString:(NSString *)representation;
- (instancetype)initWithValues:(const CGFloat *)values count:(size_t)count;
- (instancetype)initWithX:(CGFloat)x;
- (instancetype)initWithX:(CGFloat)x Y:(CGFloat)y;
- (instancetype)initWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z;
- (instancetype)initWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z W:(CGFloat)w;
- (instancetype)initWithCGPoint:(CGPoint)p;
- (instancetype)initWithCGRect:(CGRect)r;
- (instancetype)initWithCGAffineTransform:(CGAffineTransform)t;
- (instancetype)initWithString:(NSString *)representation;
- (CGFloat)valueAtIndex:(size_t)index;
@property (readonly) size_t count;
@property (readonly) CGFloat X, Y, Z, W;
@property (readonly) CGPoint CGPointValue;
@property (readonly) CGRect CGRectValue;
@property (readonly) CGAffineTransform CGAffineTransformValue;
@property (readonly) NSString *stringRepresentation;
@end

extern NSString *const CIDetectorTypeFace, *const CIDetectorTypeText;
extern NSString *const CIDetectorAccuracy, *const CIDetectorAccuracyLow, *const CIDetectorAccuracyHigh;
@class CIContext, CIImage;
/* Finds things in pictures; there is no detector here, so none is made. */
@interface CIDetector : NSObject
+ (nullable CIDetector *)detectorOfType:(NSString *)type context:(nullable CIContext *)context options:(nullable NSDictionary<NSString *, id> *)options;
- (NSArray *)featuresInImage:(CIImage *)image;
- (NSArray *)featuresInImage:(CIImage *)image options:(nullable NSDictionary<NSString *, id> *)options;
@end

@interface CIColor : NSObject <NSCopying>
+ (instancetype)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a;
+ (instancetype)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b;
+ (instancetype)colorWithCGColor:(CGColorRef)c;
- (instancetype)initWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a;
- (instancetype)initWithCGColor:(CGColorRef)c;
/* AppKit's: from an NSColor */
- (nullable instancetype)initWithColor:(id)color;
@property (readonly) CGFloat red, green, blue, alpha;
@property (readonly) size_t numberOfComponents;
@property (readonly) NSString *stringRepresentation;
@property (class, readonly) CIColor *blackColor, *whiteColor, *clearColor, *grayColor, *redColor, *greenColor, *blueColor;
@end

@interface CIImage : NSObject <NSCopying>
+ (instancetype)imageWithCGImage:(CGImageRef)image;
+ (instancetype)imageWithCGImage:(CGImageRef)image options:(nullable NSDictionary<CIImageOption, id> *)options;
+ (instancetype)imageWithColor:(CIColor *)color;
+ (instancetype)emptyImage;
- (instancetype)initWithCGImage:(CGImageRef)image;
- (instancetype)initWithCGImage:(CGImageRef)image options:(nullable NSDictionary<CIImageOption, id> *)options;
- (instancetype)initWithColor:(CIColor *)color;
/* from premultiplied pixels, the first row the top one */
+ (instancetype)imageWithBitmapData:(NSData *)data bytesPerRow:(size_t)bytesPerRow size:(CGSize)size format:(CIFormat)format
                         colorSpace:(nullable CGColorSpaceRef)colorSpace;
- (instancetype)initWithBitmapData:(NSData *)data bytesPerRow:(size_t)bytesPerRow size:(CGSize)size format:(CIFormat)format
                        colorSpace:(nullable CGColorSpaceRef)colorSpace;
/* from a Metal texture (id<MTLTexture>), 8-bit RGBA or BGRA */
+ (instancetype)imageWithMTLTexture:(id)texture options:(nullable NSDictionary *)options;
- (instancetype)initWithMTLTexture:(id)texture options:(nullable NSDictionary *)options;
@property (readonly) CGRect extent;
@property (nullable, readonly) CGImageRef CGImage;
- (CIImage *)imageByCroppingToRect:(CGRect)rect;
- (CIImage *)imageByApplyingTransform:(CGAffineTransform)matrix;
- (CIImage *)imageByApplyingFilter:(NSString *)filterName withInputParameters:(nullable NSDictionary<NSString *, id> *)params;
- (CIImage *)imageByApplyingFilter:(NSString *)filterName;
- (CIImage *)imageByCompositingOverImage:(CIImage *)dest;
@end

@interface CIFilter : NSObject <NSCopying>
+ (nullable CIFilter *)filterWithName:(NSString *)name;
+ (nullable CIFilter *)filterWithName:(NSString *)name withInputParameters:(nullable NSDictionary<NSString *, id> *)params;
+ (NSArray<NSString *> *)filterNamesInCategory:(nullable NSString *)category;
/* those in every one of the categories */
+ (NSArray<NSString *> *)filterNamesInCategories:(nullable NSArray<NSString *> *)categories;
@property (readonly) NSString *name;
@property (readonly, nullable) CIImage *outputImage;
@property (readonly) NSArray<NSString *> *inputKeys, *outputKeys;
@property (readonly) NSDictionary<NSString *, id> *attributes;
- (void)setDefaults;
- (void)setValue:(nullable id)value forKey:(NSString *)key;
- (nullable id)valueForKey:(NSString *)key;
/* CIFilterBuiltins: the QR code generator (inputMessage, inputCorrectionLevel) */
+ (CIFilter *)QRCodeGenerator;
@property (nullable, copy) NSData *message;
@property (copy) NSString *correctionLevel;
@end

@interface CIContext : NSObject
+ (instancetype)context;
+ (instancetype)contextWithOptions:(nullable NSDictionary<CIContextOption, id> *)options;
+ (instancetype)contextWithCGContext:(CGContextRef)ctx options:(nullable NSDictionary<CIContextOption, id> *)options;
+ (instancetype)contextWithMTLDevice:(id)device;
+ (instancetype)contextWithMTLDevice:(id)device options:(nullable NSDictionary<CIContextOption, id> *)options;
- (instancetype)initWithOptions:(nullable NSDictionary<CIContextOption, id> *)options;
- (nullable CGImageRef)createCGImage:(CIImage *)image fromRect:(CGRect)rect CF_RETURNS_RETAINED;
- (nullable NSData *)JPEGRepresentationOfImage:(CIImage *)image colorSpace:(CGColorSpaceRef)colorSpace options:(NSDictionary *)options;
- (nullable NSData *)PNGRepresentationOfImage:(CIImage *)image format:(CIFormat)format colorSpace:(CGColorSpaceRef)colorSpace
                                      options:(NSDictionary *)options;
- (nullable NSData *)TIFFRepresentationOfImage:(CIImage *)image format:(CIFormat)format colorSpace:(CGColorSpaceRef)colorSpace
                                       options:(NSDictionary *)options;
- (BOOL)writeJPEGRepresentationOfImage:(CIImage *)image toURL:(NSURL *)url colorSpace:(CGColorSpaceRef)colorSpace
                               options:(NSDictionary *)options error:(NSError **)errorPtr;
- (BOOL)writePNGRepresentationOfImage:(CIImage *)image toURL:(NSURL *)url format:(CIFormat)format colorSpace:(CGColorSpaceRef)colorSpace
                              options:(NSDictionary *)options error:(NSError **)errorPtr;
- (BOOL)writeTIFFRepresentationOfImage:(CIImage *)image toURL:(NSURL *)url format:(CIFormat)format colorSpace:(CGColorSpaceRef)colorSpace
                               options:(NSDictionary *)options error:(NSError **)errorPtr;
- (void)drawImage:(CIImage *)image inRect:(CGRect)inRect fromRect:(CGRect)fromRect;
@end

#pragma clang assume_nonnull end
#endif
