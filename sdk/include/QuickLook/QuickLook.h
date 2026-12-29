/* QuickLook: thumbnails of files, and what a QuickLook generator, a
 * .qlgenerator plug-in, is made of and calls. */
#ifndef QUICKLOOK_QUICKLOOK_H
#define QUICKLOOK_QUICKLOOK_H

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>

#ifdef __cplusplus
extern "C" {
#endif
#pragma clang assume_nonnull begin

typedef struct __QLThumbnailRequest *QLThumbnailRequestRef;
typedef struct __QLPreviewRequest *QLPreviewRequestRef;

extern const CFStringRef kQLThumbnailOptionIconModeKey, kQLThumbnailOptionScaleFactorKey;
CGImageRef _Nullable QLThumbnailImageCreate(CFAllocatorRef _Nullable, CFURLRef url, CGSize maxThumbnailSize, CFDictionaryRef _Nullable options);

/* ---- generators ---- */

#define kQLGeneratorTypeID CFUUIDGetConstantUUIDWithBytes(kCFAllocatorDefault, \
    0x5E, 0x2D, 0x96, 0x80, 0x50, 0x22, 0x40, 0xFA, 0xB8, 0x06, 0x43, 0x34, 0x96, 0x22, 0xE5, 0xB9)
#define kQLGeneratorCallbacksInterfaceID CFUUIDGetConstantUUIDWithBytes(kCFAllocatorDefault, \
    0x86, 0x5A, 0xF5, 0xE0, 0x6D, 0x30, 0x43, 0x45, 0x95, 0x1B, 0xD3, 0x71, 0x05, 0x75, 0x4F, 0x2D)

typedef struct {
    void *_Nullable _reserved;
    int32_t (*QueryInterface)(void *self, CFUUIDBytes interface, void *_Nullable *_Nonnull found);
    uint32_t (*AddRef)(void *self);
    uint32_t (*Release)(void *self);
    int32_t (*_Nullable GenerateThumbnailForURL)(void *self, QLThumbnailRequestRef, CFURLRef, CFStringRef contentTypeUTI, CFDictionaryRef options, CGSize maxSize);
    void (*_Nullable CancelThumbnailGeneration)(void *self, QLThumbnailRequestRef);
    int32_t (*_Nullable GeneratePreviewForURL)(void *self, QLPreviewRequestRef, CFURLRef, CFStringRef contentTypeUTI, CFDictionaryRef options);
    void (*_Nullable CancelPreviewGeneration)(void *self, QLPreviewRequestRef);
} QLGeneratorInterfaceStruct;

CFURLRef QLThumbnailRequestCopyURL(QLThumbnailRequestRef) CF_RETURNS_RETAINED;
CFDictionaryRef QLThumbnailRequestCopyOptions(QLThumbnailRequestRef) CF_RETURNS_RETAINED;
CFStringRef QLThumbnailRequestCopyContentUTI(QLThumbnailRequestRef) CF_RETURNS_RETAINED;
CGSize QLThumbnailRequestGetMaximumSize(QLThumbnailRequestRef);
CFBundleRef _Nullable QLThumbnailRequestGetGeneratorBundle(QLThumbnailRequestRef);
Boolean QLThumbnailRequestIsCancelled(QLThumbnailRequestRef);
void QLThumbnailRequestSetDocumentObject(QLThumbnailRequestRef, const void *_Nullable object, const CFArrayCallBacks *_Nullable callbacks);
const void *_Nullable QLThumbnailRequestGetDocumentObject(QLThumbnailRequestRef);
void QLThumbnailRequestSetImage(QLThumbnailRequestRef, CGImageRef, CFDictionaryRef _Nullable properties);
void QLThumbnailRequestSetImageWithData(QLThumbnailRequestRef, CFDataRef, CFDictionaryRef _Nullable properties);
void QLThumbnailRequestSetImageAtURL(QLThumbnailRequestRef, CFURLRef, CFDictionaryRef _Nullable properties);
/* A bitmap context is in pixels; any other in points. */
CGContextRef _Nullable QLThumbnailRequestCreateContext(QLThumbnailRequestRef, CGSize, Boolean isBitmap, CFDictionaryRef _Nullable properties);
void QLThumbnailRequestFlushContext(QLThumbnailRequestRef, CGContextRef);
void QLThumbnailRequestSetThumbnailWithDataRepresentation(QLThumbnailRequestRef, CFDataRef, CFStringRef contentTypeUTI,
                                                          CFDictionaryRef _Nullable previewProperties, CFDictionaryRef _Nullable properties);
void QLThumbnailRequestSetThumbnailWithURLRepresentation(QLThumbnailRequestRef, CFURLRef, CFStringRef contentTypeUTI,
                                                         CFDictionaryRef _Nullable previewProperties, CFDictionaryRef _Nullable properties);
extern const CFStringRef kQLThumbnailPropertyExtensionKey;

CFURLRef QLPreviewRequestCopyURL(QLPreviewRequestRef) CF_RETURNS_RETAINED;
CFDictionaryRef QLPreviewRequestCopyOptions(QLPreviewRequestRef) CF_RETURNS_RETAINED;
CFStringRef QLPreviewRequestCopyContentUTI(QLPreviewRequestRef) CF_RETURNS_RETAINED;
CFBundleRef _Nullable QLPreviewRequestGetGeneratorBundle(QLPreviewRequestRef);
Boolean QLPreviewRequestIsCancelled(QLPreviewRequestRef);
void QLPreviewRequestSetDocumentObject(QLPreviewRequestRef, const void *_Nullable object, const CFArrayCallBacks *_Nullable callbacks);
const void *_Nullable QLPreviewRequestGetDocumentObject(QLPreviewRequestRef);
void QLPreviewRequestSetDataRepresentation(QLPreviewRequestRef, CFDataRef, CFStringRef contentTypeUTI, CFDictionaryRef _Nullable properties);
void QLPreviewRequestSetURLRepresentation(QLPreviewRequestRef, CFURLRef, CFStringRef contentTypeUTI, CFDictionaryRef _Nullable properties);
CGContextRef _Nullable QLPreviewRequestCreateContext(QLPreviewRequestRef, CGSize, Boolean isBitmap, CFDictionaryRef _Nullable properties);
CGContextRef _Nullable QLPreviewRequestCreatePDFContext(QLPreviewRequestRef, const CGRect *_Nullable mediaBox,
                                                        CFDictionaryRef _Nullable auxiliaryInfo, CFDictionaryRef _Nullable properties);
void QLPreviewRequestFlushContext(QLPreviewRequestRef, CGContextRef);
extern const CFStringRef kQLPreviewPropertyDisplayNameKey, kQLPreviewPropertyWidthKey, kQLPreviewPropertyHeightKey,
    kQLPreviewPropertyMIMETypeKey, kQLPreviewPropertyTextEncodingNameKey, kQLPreviewPropertyStringEncodingKey,
    kQLPreviewPropertyAttachmentsKey, kQLPreviewPropertyAttachmentDataKey, kQLPreviewPropertyBaseBundlePathKey;

#pragma clang assume_nonnull end
#ifdef __cplusplus
}
#endif
#endif
