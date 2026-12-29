/* QuickLook's C functions over BNQLRequest (QLHost.h). */
#import "QLHost.h"

/* These go from generators to QuickLook, which both take them from here. */
#define K(name, value) const CFStringRef name = (__bridge CFStringRef)@value;
K(kQLThumbnailOptionIconModeKey, "IconMode")
K(kQLThumbnailOptionScaleFactorKey, "ScaleFactor")
K(kQLThumbnailPropertyExtensionKey, "Extension")
K(kQLPreviewPropertyDisplayNameKey, "DisplayName")
K(kQLPreviewPropertyWidthKey, "Width")
K(kQLPreviewPropertyHeightKey, "Height")
K(kQLPreviewPropertyMIMETypeKey, "MimeType")
K(kQLPreviewPropertyTextEncodingNameKey, "TextEncodingName")
K(kQLPreviewPropertyStringEncodingKey, "StringEncoding")
K(kQLPreviewPropertyAttachmentsKey, "Attachments")
K(kQLPreviewPropertyAttachmentDataKey, "AttachmentData")
K(kQLPreviewPropertyBaseBundlePathKey, "BaseBundlePath")

#define R(ref) ((__bridge BNQLRequest *)(void *)(ref))
#define D(ref) ((__bridge NSDictionary *)(ref))

CGImageRef QLThumbnailImageCreate(CFAllocatorRef allocator, CFURLRef url, CGSize size, CFDictionaryRef options) {
    if (!url || !(size.width > 0 && size.height > 0)) return NULL;
    @autoreleasepool {
        NSDictionary *asked = D(options);
        BNQLRequest *request = [[BNQLRequest alloc] initForPreview:NO ofURL:(__bridge NSURL *)url size:size
                                                             scale:[asked[(__bridge id)kQLThumbnailOptionScaleFactorKey] doubleValue]
                                                              icon:[asked[(__bridge id)kQLThumbnailOptionIconModeKey] boolValue]];
        return [request run] ? [request copyPicture] : NULL;
    }
}

/* A document object is kept by the callbacks it came with. */
@interface BNQLDocument : NSObject {
@public
    const void *object;
    CFArrayCallBacks calls;
}
@end
@implementation BNQLDocument
- (void)dealloc {
    void (*let_go)(CFAllocatorRef, const void *) = calls.release;
    if (object && let_go) let_go(NULL, object);
}
@end
static void set_document(BNQLRequest *request, const void *object, const CFArrayCallBacks *calls) {
    BNQLDocument *kept = [BNQLDocument new];
    if (calls) kept->calls = *calls;
    const void *(*keep)(CFAllocatorRef, const void *) = kept->calls.retain;
    kept->object = object && keep ? keep(NULL, object) : object;
    request.document = kept;
}
static const void *document(BNQLRequest *request) {
    BNQLDocument *kept = request.document;
    return kept ? kept->object : NULL;
}

/* ---- thumbnail requests ---- */

CFURLRef QLThumbnailRequestCopyURL(QLThumbnailRequestRef request) { return (__bridge_retained CFURLRef)R(request).url; }
CFDictionaryRef QLThumbnailRequestCopyOptions(QLThumbnailRequestRef request) { return (__bridge_retained CFDictionaryRef)R(request).options; }
CFStringRef QLThumbnailRequestCopyContentUTI(QLThumbnailRequestRef request) { return (__bridge_retained CFStringRef)R(request).type; }
CFBundleRef QLThumbnailRequestGetGeneratorBundle(QLThumbnailRequestRef request) { return (__bridge CFBundleRef)R(request).generatorBundle; }
Boolean QLThumbnailRequestIsCancelled(QLThumbnailRequestRef request) { return R(request).cancelled; }
void QLThumbnailRequestSetDocumentObject(QLThumbnailRequestRef request, const void *object, const CFArrayCallBacks *callbacks) {
    set_document(R(request), object, callbacks);
}
const void *QLThumbnailRequestGetDocumentObject(QLThumbnailRequestRef request) { return document(R(request)); }
CGContextRef QLThumbnailRequestCreateContext(QLThumbnailRequestRef request, CGSize size, Boolean isBitmap, CFDictionaryRef properties) {
    return [R(request) createContext:size bitmap:isBitmap properties:D(properties)];
}
void QLThumbnailRequestFlushContext(QLThumbnailRequestRef request, CGContextRef context) { [R(request) flushContext:context]; }
CGSize QLThumbnailRequestGetMaximumSize(QLThumbnailRequestRef request) { return R(request).size; }
void QLThumbnailRequestSetImage(QLThumbnailRequestRef request, CGImageRef image, CFDictionaryRef properties) {
    [R(request) answerImage:image properties:D(properties)];
}
void QLThumbnailRequestSetImageWithData(QLThumbnailRequestRef request, CFDataRef data, CFDictionaryRef properties) {
    [R(request) answerData:(__bridge NSData *)data type:@"public.image" properties:D(properties)];
}
void QLThumbnailRequestSetImageAtURL(QLThumbnailRequestRef request, CFURLRef url, CFDictionaryRef properties) {
    [R(request) answerData:[NSData dataWithContentsOfURL:(__bridge NSURL *)url] type:@"public.image" properties:D(properties)];
}
void QLThumbnailRequestSetThumbnailWithDataRepresentation(QLThumbnailRequestRef request, CFDataRef data, CFStringRef type,
                                                          CFDictionaryRef preview, CFDictionaryRef properties) {
    [R(request) answerData:(__bridge NSData *)data type:(__bridge NSString *)type properties:D(preview)];
}
void QLThumbnailRequestSetThumbnailWithURLRepresentation(QLThumbnailRequestRef request, CFURLRef url, CFStringRef type,
                                                         CFDictionaryRef preview, CFDictionaryRef properties) {
    [R(request) answerData:[NSData dataWithContentsOfURL:(__bridge NSURL *)url] type:(__bridge NSString *)type properties:D(preview)];
}

/* ---- preview requests ---- */

CFURLRef QLPreviewRequestCopyURL(QLPreviewRequestRef request) { return (__bridge_retained CFURLRef)R(request).url; }
CFDictionaryRef QLPreviewRequestCopyOptions(QLPreviewRequestRef request) { return (__bridge_retained CFDictionaryRef)R(request).options; }
CFStringRef QLPreviewRequestCopyContentUTI(QLPreviewRequestRef request) { return (__bridge_retained CFStringRef)R(request).type; }
CFBundleRef QLPreviewRequestGetGeneratorBundle(QLPreviewRequestRef request) { return (__bridge CFBundleRef)R(request).generatorBundle; }
Boolean QLPreviewRequestIsCancelled(QLPreviewRequestRef request) { return R(request).cancelled; }
void QLPreviewRequestSetDocumentObject(QLPreviewRequestRef request, const void *object, const CFArrayCallBacks *callbacks) {
    set_document(R(request), object, callbacks);
}
const void *QLPreviewRequestGetDocumentObject(QLPreviewRequestRef request) { return document(R(request)); }
CGContextRef QLPreviewRequestCreateContext(QLPreviewRequestRef request, CGSize size, Boolean isBitmap, CFDictionaryRef properties) {
    return [R(request) createContext:size bitmap:isBitmap properties:D(properties)];
}
void QLPreviewRequestFlushContext(QLPreviewRequestRef request, CGContextRef context) { [R(request) flushContext:context]; }
CGContextRef QLPreviewRequestCreatePDFContext(QLPreviewRequestRef request, const CGRect *box, CFDictionaryRef info, CFDictionaryRef properties) {
    return [R(request) createPDFContext:box info:info properties:D(properties)];
}
void QLPreviewRequestSetDataRepresentation(QLPreviewRequestRef request, CFDataRef data, CFStringRef type, CFDictionaryRef properties) {
    [R(request) answerData:(__bridge NSData *)data type:(__bridge NSString *)type properties:D(properties)];
}
void QLPreviewRequestSetURLRepresentation(QLPreviewRequestRef request, CFURLRef url, CFStringRef type, CFDictionaryRef properties) {
    [R(request) answerData:[NSData dataWithContentsOfURL:(__bridge NSURL *)url] type:(__bridge NSString *)type properties:D(properties)];
}
