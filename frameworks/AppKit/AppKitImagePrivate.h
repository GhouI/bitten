/* What NSImage's parts share: AppKitImage.m, AppKitBitmapImageRep.m and
 * AppKitImageFiles.m. */
#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>

/* AppKitImageFiles.m. Each takes a new image and gives it the file's
 * contents, or returns nil for another kind of file. */
NSImage *bn_icns_image(NSImage *img, NSData *data);
NSImage *bn_pdf_image(NSImage *img, NSData *data);
NSData *bn_png_encode(const uint8_t *rgba, size_t w, size_t h);
