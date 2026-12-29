/* A QuickLook generator, built twice: RED and not. Both export the same
 * factory's name, as every real one does. */
#import <AppKit/AppKit.h>
#import <QuickLook/QuickLook.h>
#include <stdlib.h>

#define CFSTR(text) ((__bridge CFStringRef)@text)
#define CFBridgingRelease(object) ((__bridge_transfer id)(object))

#ifdef RED
#define FACTORY @"11111111-2222-3333-4444-555555555501"
#else
#define FACTORY @"11111111-2222-3333-4444-555555555502"
#endif
struct plugin { QLGeneratorInterfaceStruct *calls; CFUUIDRef factory; uint32_t count; };

static void paint(CGContextRef context, CGSize size) {
#ifdef RED
    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
#else
    CGContextSetRGBFillColor(context, 0, 0, 1, 1);
#endif
    CGContextFillRect(context, CGRectMake(0, 0, size.width, size.height));
}
static int32_t thumbnail(void *self, QLThumbnailRequestRef request, CFURLRef url, CFStringRef type, CFDictionaryRef options, CGSize max) {
    @autoreleasepool {
        NSURL *same = CFBridgingRelease(QLThumbnailRequestCopyURL(request));
        NSString *said = CFBridgingRelease(QLThumbnailRequestCopyContentUTI(request));
        CGSize again = QLThumbnailRequestGetMaximumSize(request);
        if (![same isEqual:(__bridge NSURL *)url] || ![said isEqual:(__bridge NSString *)type] || again.width != max.width) return -1;
        NSBundle *mine = (__bridge NSBundle *)QLThumbnailRequestGetGeneratorBundle(request);
        if (![mine.bundlePath.pathExtension isEqualToString:@"qlgenerator"] || QLThumbnailRequestIsCancelled(request)) return -1;
        NSData *kept = [NSData dataWithBytes:"x" length:1];
        QLThumbnailRequestSetDocumentObject(request, (__bridge void *)kept, &kCFTypeArrayCallBacks);
        if (QLThumbnailRequestGetDocumentObject(request) != (__bridge void *)kept) return -1;
        if ([[NSData dataWithContentsOfURL:same] isEqualToData:[@"nothing" dataUsingEncoding:NSUTF8StringEncoding]]) return 0;
#ifdef RED
        /* twice as wide as high, in points */
        CGSize size = {max.width, max.width / 2};
        CGContextRef context = QLThumbnailRequestCreateContext(request, size, false, NULL);
        paint(context, size);
        QLThumbnailRequestFlushContext(request, context);
        CGContextRelease(context);
#else
        /* a text, shown as a page */
        QLThumbnailRequestSetThumbnailWithURLRepresentation(request, url, CFSTR("public.plain-text"), NULL, NULL);
#endif
    }
    return 0;
}
static int32_t preview(void *self, QLPreviewRequestRef request, CFURLRef url, CFStringRef type, CFDictionaryRef options) {
    @autoreleasepool {
        if (QLPreviewRequestIsCancelled(request)) return 0;
#ifdef RED
        NSString *text = [@"red: " stringByAppendingString:[NSString stringWithContentsOfURL:(__bridge NSURL *)url encoding:NSUTF8StringEncoding error:NULL]];
        NSDictionary *properties = @{(__bridge id)kQLPreviewPropertyStringEncodingKey: @0x100 /* UTF-16 */,
                                     (__bridge id)kQLPreviewPropertyDisplayNameKey: @"A red note",
                                     (__bridge id)kQLPreviewPropertyWidthKey: @300, (__bridge id)kQLPreviewPropertyHeightKey: @200};
        QLPreviewRequestSetDataRepresentation(request, (__bridge CFDataRef)[text dataUsingEncoding:NSUTF16StringEncoding],
                                              CFSTR("public.plain-text"), (__bridge CFDictionaryRef)properties);
#else
        CGContextRef context = QLPreviewRequestCreateContext(request, CGSizeMake(50, 40), true, NULL);
        paint(context, CGSizeMake(50, 40));
        QLPreviewRequestFlushContext(request, context);
        CGContextRelease(context);
#endif
    }
    return 0;
}
static uint32_t add_ref(void *self) { return ++((struct plugin *)self)->count; }
static uint32_t release(void *self) {
    struct plugin *p = self;
    uint32_t left = --p->count;
    if (!left) {
        CFPlugInRemoveInstanceForFactory(p->factory);
        CFRelease(p->factory);
        free(p);
    }
    return left;
}
static int32_t query(void *self, CFUUIDBytes bytes, void **found) {
    CFUUIDRef asked = CFUUIDCreateFromUUIDBytes(NULL, bytes);
    Boolean mine = CFEqual(asked, kQLGeneratorCallbacksInterfaceID);
    CFRelease(asked);
    *found = mine ? self : NULL;
    if (mine) add_ref(self);
    return mine ? 0 : (int32_t)0x80000004;
}
static QLGeneratorInterfaceStruct calls = {NULL, query, add_ref, release, thumbnail, NULL, preview, NULL};

__attribute__((visibility("default"))) void *TestGeneratorFactory(CFAllocatorRef allocator, CFUUIDRef type) {
    if (!CFEqual(type, kQLGeneratorTypeID)) return NULL;
    struct plugin *made = calloc(1, sizeof *made);
    made->calls = &calls;
    made->factory = CFUUIDCreateFromString(NULL, (__bridge CFStringRef)FACTORY);
    made->count = 1;
    CFPlugInAddInstanceForFactory(made->factory);
    return made;
}
