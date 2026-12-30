/* What NSImage's parts share: AppKitImage.m, AppKitImageRep.m,
 * AppKitBitmapImageRep.m and AppKitImageFiles.m. */
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>

/* AppKitImageFiles.m. Each takes a new image and gives it the file's
 * contents, or returns nil for another kind of file. */
NSImage *bn_icns_image(NSImage *img, NSData *data);
NSImage *bn_pdf_image(NSImage *img, NSData *data);

/* AppKitImageRep.m */
@interface NSImageRep (BittenAttributes)
- (void)_bn_takeAttributesOf:(NSImageRep *)other;
- (CGImageRef)_bn_imageWide:(size_t)w high:(size_t)h of:(NSRect)part;
@end
NSArray<NSImageRep *> *bn_image_reps(NSData *data, NSString *filename); /* nil for none */
CGImageRef bn_render_ci_image(id image) CF_RETURNS_RETAINED;
/* AppKitColorSpace.m: a colour of a space as sRGB, and back. */
BOOL bn_space_converts(NSColorSpace *space);
void bn_space_to_srgb(NSColorSpace *space, const CGFloat *in, CGFloat out[3]);
void bn_space_from_srgb(NSColorSpace *space, const CGFloat in[3], CGFloat *out);
