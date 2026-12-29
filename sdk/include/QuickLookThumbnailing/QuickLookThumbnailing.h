/* QuickLookThumbnailing: small pictures of files. Images are read and scaled,
 * and QuickLook generators make those of the types they claim; any other file
 * has only its icon, as on a Mac without a generator for it. */
#ifndef QUICKLOOKTHUMBNAILING_QUICKLOOKTHUMBNAILING_H
#define QUICKLOOKTHUMBNAILING_QUICKLOOKTHUMBNAILING_H

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NS_OPTIONS(NSUInteger, QLThumbnailGenerationRequestRepresentationTypes) {
    QLThumbnailGenerationRequestRepresentationTypeIcon = 1 << 0,
    QLThumbnailGenerationRequestRepresentationTypeLowQualityThumbnail = 1 << 1,
    QLThumbnailGenerationRequestRepresentationTypeThumbnail = 1 << 2,
    QLThumbnailGenerationRequestRepresentationTypeAll = NSUIntegerMax,
};
typedef NS_ENUM(NSInteger, QLThumbnailRepresentationType) {
    QLThumbnailRepresentationTypeIcon,
    QLThumbnailRepresentationTypeLowQualityThumbnail,
    QLThumbnailRepresentationTypeThumbnail,
};
typedef NS_ENUM(NSInteger, QLThumbnailError) {
    QLThumbnailErrorGenerationFailed,
    QLThumbnailErrorSavingToURLFailed,
    QLThumbnailErrorNoCachedThumbnail,
    QLThumbnailErrorNoCloudThumbnail,
    QLThumbnailErrorRequestInvalid,
    QLThumbnailErrorRequestCancelled,
};
extern NSErrorDomain const QLThumbnailErrorDomain;

@interface QLThumbnailRepresentation : NSObject
@property (readonly) QLThumbnailRepresentationType type;
@property (readonly) CGImageRef CGImage;
@property (readonly) NSImage *NSImage;
@property (readonly) CGRect contentRect;
@end

@interface QLThumbnailGenerationRequest : NSObject <NSCopying>
- (instancetype)initWithFileAtURL:(NSURL *)url size:(CGSize)size scale:(CGFloat)scale
              representationTypes:(QLThumbnailGenerationRequestRepresentationTypes)representationTypes;
@property (nullable, copy) id contentType;
@property CGFloat minimumDimension;
@property BOOL iconMode;
@property (readonly) CGSize size;
@property (readonly) CGFloat scale;
@property (readonly) QLThumbnailGenerationRequestRepresentationTypes representationTypes;
@end

/* Handlers run on a background queue. */
@interface QLThumbnailGenerator : NSObject
@property (class, readonly) QLThumbnailGenerator *sharedGenerator;
- (void)generateBestRepresentationForRequest:(QLThumbnailGenerationRequest *)request
                           completionHandler:(void (^)(QLThumbnailRepresentation *_Nullable thumbnail, NSError *_Nullable error))handler;
- (void)generateRepresentationsForRequest:(QLThumbnailGenerationRequest *)request
                            updateHandler:(nullable void (^)(QLThumbnailRepresentation *_Nullable thumbnail, QLThumbnailRepresentationType type,
                                                             NSError *_Nullable error))handler;
- (void)cancelRequest:(QLThumbnailGenerationRequest *)request;
/* Saves as public.png; other types fail. */
- (void)saveBestRepresentationForRequest:(QLThumbnailGenerationRequest *)request toFileAtURL:(NSURL *)url
                         withContentType:(NSString *)type completionHandler:(void (^)(NSError *_Nullable error))handler;
@end

#pragma clang assume_nonnull end
#endif
