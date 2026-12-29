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
extern CIContextOption const kCIContextCacheIntermediates, kCIContextWorkingColorSpace, kCIContextOutputColorSpace,
    kCIContextUseSoftwareRenderer;
/* what a filter's attributes say of it and of each input */
extern NSString *const kCIAttributeFilterName, *const kCIAttributeFilterCategories, *const kCIAttributeClass, *const kCIAttributeType,
    *const kCIAttributeDefault, *const kCIAttributeSliderMin, *const kCIAttributeSliderMax, *const kCIAttributeTypeScalar;
extern NSString *const kCICategoryGenerator, *const kCICategoryColorEffect, *const kCICategoryColorAdjustment,
    *const kCICategoryCompositeOperation, *const kCICategoryBuiltIn;
/* the byte orders of pixels in memory */
typedef int CIFormat;
extern CIFormat kCIFormatARGB8, kCIFormatBGRA8, kCIFormatRGBA8;
extern NSString *const kCIInputImageKey, *const kCIInputBackgroundImageKey, *const kCIInputColorKey,
    *const kCIInputIntensityKey, *const kCIInputSaturationKey, *const kCIInputBrightnessKey,
    *const kCIInputContrastKey, *const kCIOutputImageKey;

@interface CIColor : NSObject <NSCopying>
+ (instancetype)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a;
+ (instancetype)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b;
+ (instancetype)colorWithCGColor:(CGColorRef)c;
+ (instancetype)colorWithString:(NSString *)representation;
- (instancetype)initWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a;
- (instancetype)initWithCGColor:(CGColorRef)c;
/* AppKit's: from an NSColor */
- (nullable instancetype)initWithColor:(id)color;
@property (readonly) CGFloat red, green, blue, alpha;
@property (readonly) size_t numberOfComponents;
@property (readonly) NSString *stringRepresentation;
@property (class, readonly) CIColor *blackColor, *whiteColor, *clearColor, *grayColor, *redColor, *greenColor, *blueColor;
@end

@interface CIVector : NSObject <NSCopying, NSSecureCoding>
+ (instancetype)vectorWithValues:(const CGFloat *)values count:(size_t)count;
+ (instancetype)vectorWithX:(CGFloat)x;
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y;
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z;
+ (instancetype)vectorWithX:(CGFloat)x Y:(CGFloat)y Z:(CGFloat)z W:(CGFloat)w;
+ (instancetype)vectorWithCGPoint:(CGPoint)p;
+ (instancetype)vectorWithCGRect:(CGRect)r;
+ (instancetype)vectorWithCGAffineTransform:(CGAffineTransform)t;
+ (instancetype)vectorWithString:(NSString *)representation;
- (instancetype)initWithValues:(nullable const CGFloat *)values count:(size_t)count;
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

@interface CIImage : NSObject <NSCopying>
+ (instancetype)imageWithCGImage:(CGImageRef)image;
+ (instancetype)imageWithCGImage:(CGImageRef)image options:(nullable NSDictionary<CIImageOption, id> *)options;
+ (instancetype)imageWithColor:(CIColor *)color;
+ (instancetype)emptyImage;
- (instancetype)initWithCGImage:(CGImageRef)image;
- (instancetype)initWithCGImage:(CGImageRef)image options:(nullable NSDictionary<CIImageOption, id> *)options;
- (instancetype)initWithColor:(CIColor *)color;
/* premultiplied pixels in memory, rows top to bottom */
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
/* a CGLContextObj and CGLPixelFormatObj; rendering stays on the CPU */
+ (instancetype)contextWithCGLContext:(nullable void *)context pixelFormat:(nullable void *)format
                           colorSpace:(nullable CGColorSpaceRef)space options:(nullable NSDictionary<CIContextOption, id> *)options;
+ (instancetype)contextWithMTLDevice:(id)device;
+ (instancetype)contextWithMTLDevice:(id)device options:(nullable NSDictionary<CIContextOption, id> *)options;
- (instancetype)initWithOptions:(nullable NSDictionary<CIContextOption, id> *)options;
- (nullable CGImageRef)createCGImage:(CIImage *)image fromRect:(CGRect)rect CF_RETURNS_RETAINED;
- (void)drawImage:(CIImage *)image inRect:(CGRect)inRect fromRect:(CGRect)fromRect;
- (void)render:(CIImage *)image toBitmap:(void *)data rowBytes:(ptrdiff_t)rowBytes bounds:(CGRect)bounds format:(CIFormat)format
    colorSpace:(nullable CGColorSpaceRef)colorSpace;
@end

extern NSString *const CIDetectorTypeFace, *const CIDetectorTypeText, *const CIDetectorAccuracy, *const CIDetectorAccuracyLow,
    *const CIDetectorAccuracyHigh;
@interface CIDetector : NSObject
+ (nullable CIDetector *)detectorOfType:(NSString *)type context:(nullable CIContext *)context
                                options:(nullable NSDictionary<NSString *, id> *)options;
- (NSArray *)featuresInImage:(CIImage *)image;
- (NSArray *)featuresInImage:(CIImage *)image options:(nullable NSDictionary<NSString *, id> *)options;
@end

#pragma clang assume_nonnull end
#endif
