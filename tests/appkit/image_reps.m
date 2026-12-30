/* Pictures and their classes: bitmaps of every layout, their colours,
 * properties and packed files; PDF, EPS, CoreImage and a program's own; and
 * the registry that finds the class for a file. */
#import <AppKit/AppKit.h>
#import <CoreImage/CoreImage.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
#define NEAR(a, b) (fabs((a) - (b)) < 0.006)

static NSBitmapImageRep *made(int bps, int spp, BOOL alpha, BOOL planar, NSString *space, NSUInteger format) {
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:5 pixelsHigh:3 bitsPerSample:bps samplesPerPixel:spp
                                                     hasAlpha:alpha isPlanar:planar colorSpaceName:space bitmapFormat:format
                                                  bytesPerRow:0 bitsPerPixel:0];
}
static BOOL is(NSColor *c, double r, double g, double b, double a, double within) {
    c = [c colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return fabs(c.redComponent - r) <= within && fabs(c.greenComponent - g) <= within && fabs(c.blueComponent - b) <= within &&
           fabs(c.alphaComponent - a) <= within;
}
static NSColor *rgb(double r, double g, double b, double a) { return [NSColor colorWithSRGBRed:r green:g blue:b alpha:a]; }
/* The pixel of a picture at (x, y) from the top left, drawn w by h over nothing. */
static NSColor *drawn(BOOL flipped, int w, int h, int x, int y, void (^draw)(void)) {
    NSBitmapImageRep *to = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:w pixelsHigh:h bitsPerSample:8 samplesPerPixel:4
                                                                     hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext *c = [NSGraphicsContext graphicsContextWithBitmapImageRep:to];
    if (flipped) {
        CGContextTranslateCTM(c.CGContext, 0, h);
        CGContextScaleCTM(c.CGContext, 1, -1);
        c = [NSGraphicsContext graphicsContextWithCGContext:c.CGContext flipped:YES];
    }
    NSGraphicsContext.currentContext = c;
    draw();
    NSGraphicsContext.currentContext = nil;
    return [to colorAtX:x y:y];
}

static void check_layouts(void) {
    enum { FIRST = 1, STRAIGHT = 2, FLOATS = 4, LITTLE16 = 1 << 8, LITTLE32 = 1 << 9, BIG16 = 1 << 10, BIG32 = 1 << 11 };
    const struct { int bps, spp; BOOL alpha, planar; NSUInteger format; double within; } each[] = {
        {8, 4, 1, 0, 0, .006}, {8, 4, 1, 0, FIRST, .006}, {8, 4, 1, 0, STRAIGHT, .003}, {8, 4, 1, 0, FIRST | LITTLE32, .006}, {8, 4, 1, 1, 0, .006},
        {8, 3, 0, 0, 0, .003}, {8, 3, 0, 1, 0, .003}, {16, 4, 1, 0, 0, .0001}, {16, 4, 1, 0, BIG16 | FIRST, .0001}, {16, 3, 0, 1, LITTLE16, .0001},
        {32, 4, 1, 0, FLOATS, 1e-6}, {32, 4, 1, 1, FLOATS | BIG32 | STRAIGHT, 1e-6}, {4, 4, 1, 0, STRAIGHT, .034}, {4, 3, 0, 0, 0, .034}, {2, 3, 0, 1, 0, .17},
    };
    for (size_t i = 0; i < sizeof each / sizeof *each; i++) {
        NSBitmapImageRep *r = made(each[i].bps, each[i].spp, each[i].alpha, each[i].planar, NSDeviceRGBColorSpace, each[i].format);
        CHECK(r && r.isPlanar == each[i].planar && r.numberOfPlanes == (each[i].planar ? each[i].spp : 1) && r.bitmapFormat == each[i].format);
        const double a = each[i].alpha ? 0.6 : 1, w = each[i].within;
        [r setColor:rgb(1, 0.5, 0.25, a) atX:3 y:1];
        [r setColor:rgb(0, 1, 0, 1) atX:4 y:1];
        CHECK(is([r colorAtX:3 y:1], 1, 0.5, 0.25, a, w) && is([r colorAtX:4 y:1], 0, 1, 0, 1, w));
        CHECK(is([r colorAtX:2 y:1], 0, 0, 0, each[i].alpha ? 0 : 1, 0) && is([r colorAtX:3 y:2], 0, 0, 0, each[i].alpha ? 0 : 1, 0));
        CHECK(is(drawn(NO, 5, 3, 3, 1, ^{ [r draw]; }), 1, 0.5, 0.25, a, w + .01));
        NSBitmapImageRep *copy = [r copy];
        [copy setColor:rgb(0, 0, 1, 1) atX:3 y:1];
        CHECK(is([copy colorAtX:3 y:1], 0, 0, 1, 1, w) && is([r colorAtX:3 y:1], 1, 0.5, 0.25, a, w));
        NSUInteger p[5] = {0}, q[5] = {1, 1, 1, 1};
        [r setPixel:q atX:0 y:0];
        [r getPixel:p atX:0 y:0];
        for (int k = 0; k < each[i].spp; k++) CHECK(p[k] == 1);
    }
    NSBitmapImageRep *r = made(8, 4, YES, NO, NSDeviceRGBColorSpace, FIRST);
    [r setColor:rgb(1, 0, 0, 1) atX:0 y:0];
    NSUInteger p[5];
    [r getPixel:p atX:0 y:0];
    CHECK(p[0] == 255 && p[1] == 255 && p[2] == 0 && r.bitmapData[0] == 255 && r.bitmapData[2] == 0);

    r = made(1, 1, NO, NO, NSCalibratedWhiteColorSpace, 0); /* a byte a row, from its high bit */
    CHECK(r.bytesPerRow == 1 && r.bitsPerPixel == 1);
    [r setColor:NSColor.whiteColor atX:1 y:2];
    CHECK(r.bitmapData[2] == 0x40 && is([r colorAtX:1 y:2], 1, 1, 1, 1, 0) && is([r colorAtX:0 y:2], 0, 0, 0, 1, 0));
    r = made(1, 1, NO, NO, NSCalibratedBlackColorSpace, 0);
    CHECK(is([r colorAtX:0 y:0], 1, 1, 1, 1, 0));
    r = made(8, 4, NO, NO, NSDeviceCMYKColorSpace, 0);
    CHECK(is([r colorAtX:0 y:0], 1, 1, 1, 1, 0) && is(drawn(NO, 5, 3, 0, 0, ^{ [r draw]; }), 1, 1, 1, 1, 0));
    NSUInteger ink[] = {255, 0, 0, 0};
    [r setPixel:ink atX:0 y:0];
    CHECK(is([r colorAtX:0 y:0], 0, 1, 1, 1, 0));
    [r setColor:rgb(0.5, 0, 0, 1) atX:1 y:0];
    CHECK(is([r colorAtX:1 y:0], 0.5, 0, 0, 1, .006));

    CHECK(!made(3, 3, NO, NO, NSDeviceRGBColorSpace, 0) && !made(8, 5, YES, NO, NSDeviceRGBColorSpace, 0) && !made(8, 3, NO, NO, NSDeviceRGBColorSpace, FLOATS));
    [r setColor:rgb(1, 1, 1, 1) atX:5 y:0]; /* off the edge */
    [r setColor:rgb(1, 1, 1, 1) atX:0 y:-1];
    CHECK(![r colorAtX:5 y:0]);
}

static void check_colours(void) {
    NSBitmapImageRep *r = made(8, 4, YES, NO, NSCalibratedRGBColorSpace, 0);
    [r setColor:rgb(1, 0, 0, 1) atX:0 y:0];
    [r setColor:rgb(1, 1, 1, 0.5) atX:1 y:0];
    CHECK([r.colorSpace isEqual:NSColorSpace.genericRGBColorSpace] && [r bitmapImageRepByRetaggingWithColorSpace:r.colorSpace] == r);
    CHECK([r bitmapImageRepByConvertingToColorSpace:r.colorSpace renderingIntent:NSColorRenderingIntentDefault] == r);
    NSColorSpace *p3 = NSColorSpace.displayP3ColorSpace;
    NSBitmapImageRep *wide = [r bitmapImageRepByConvertingToColorSpace:p3 renderingIntent:NSColorRenderingIntentPerceptual];
    CHECK(wide && wide != r && [wide.colorSpace isEqual:p3] && NSEqualSizes(wide.size, r.size));
    NSUInteger p[5];
    [wide getPixel:p atX:0 y:0]; /* sRGB's red is (0.9175, 0.2003, 0.1386) of P3's */
    CHECK(p[0] == 234 && p[1] == 51 && p[2] == 35 && p[3] == 255);
    CHECK(is([wide colorAtX:0 y:0], 1, 0, 0, 1, .01) && is([wide colorAtX:1 y:0], 1, 1, 1, 0.5, .01));
    CHECK(is(drawn(NO, 5, 3, 0, 0, ^{ [wide draw]; }), 1, 0, 0, 1, .01)); /* it looks the same */
    CHECK(CGColorSpaceGetModel(CGImageGetColorSpace(wide.CGImage)) == kCGColorSpaceModelRGB);
    NSBitmapImageRep *said = [r bitmapImageRepByRetaggingWithColorSpace:p3]; /* the same numbers, of redder colours */
    [said getPixel:p atX:0 y:0];
    CHECK(p[0] == 255 && p[1] == 0 && [said.colorSpace isEqual:p3] && [r.colorSpace isEqual:NSColorSpace.genericRGBColorSpace]);
    NSBitmapImageRep *grey = [r bitmapImageRepByConvertingToColorSpace:NSColorSpace.genericGamma22GrayColorSpace renderingIntent:NSColorRenderingIntentDefault];
    CHECK(grey.samplesPerPixel == 2 && is([grey colorAtX:0 y:0], 0.2126, 0.2126, 0.2126, 1, .003));
    CHECK(![r bitmapImageRepByRetaggingWithColorSpace:NSColorSpace.genericGamma22GrayColorSpace]);

    r = made(8, 3, NO, NO, NSDeviceRGBColorSpace, 0);
    [r setColor:NSColor.whiteColor atX:1 y:0];
    [r setColor:rgb(0.5, 0.5, 0.5, 1) atX:2 y:0];
    [r colorizeByMappingGray:0.5 toColor:rgb(0, 1, 0, 1) blackMapping:rgb(1, 0, 0, 1) whiteMapping:rgb(0, 0, 1, 1)];
    CHECK(is([r colorAtX:0 y:0], 1, 0, 0, 1, 0) && is([r colorAtX:1 y:0], 0, 0, 1, 1, 0) && is([r colorAtX:2 y:0], 0, 1, 0, 1, .006));
}

static void check_files(void) {
    NSBitmapImageRep *r = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:300 pixelsHigh:200 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                                    isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    unsigned seed = 1;
    for (int y = 0; y < 200; y++)
        for (int x = 0; x < 300; x++) { /* flat, then runs, then noise that fills the table of codes many times */
            unsigned char *p = r.bitmapData + y * r.bytesPerRow + 4 * x;
            seed = seed * 1103515245 + 12345;
            for (int k = 0; k < 3; k++) p[k] = y < 60 ? 9 : y < 100 ? x / 7 * 40 + k : seed >> (8 + 5 * k);
            p[3] = 255;
        }
    const NSTIFFCompression *types;
    NSInteger count;
    [NSBitmapImageRep getTIFFCompressionTypes:&types count:&count];
    CHECK(count == 3 && [[NSBitmapImageRep localizedNameForTIFFCompressionType:NSTIFFCompressionLZW] isEqual:@"LZW"] &&
          ![NSBitmapImageRep localizedNameForTIFFCompressionType:(NSTIFFCompression)77]);
    for (NSInteger i = 0; i < count; i++) {
        NSData *file = [r TIFFRepresentationUsingCompression:types[i] factor:0];
        NSBitmapImageRep *back = [[NSBitmapImageRep alloc] initWithData:file];
        NSTIFFCompression was = 0;
        [back getCompression:&was factor:NULL];
        CHECK([r canBeCompressedUsing:types[i]] && was == types[i] && [[back valueForProperty:NSImageCompressionMethod] unsignedIntegerValue] == types[i]);
        CHECK(!memcmp(back.bitmapData, r.bitmapData, 300 * 200 * 4));
        CHECK([back.TIFFRepresentation isEqual:file]); /* packed as it was */
        if (types[i] != NSTIFFCompressionNone && getenv("KEEP")) [file writeToFile:[NSString stringWithFormat:@"%s/packed-%lu.tiff", getenv("KEEP"), (unsigned long)types[i]] atomically:NO];
    }
    CHECK(![r canBeCompressedUsing:NSTIFFCompressionCCITTFAX4] && [r TIFFRepresentationUsingCompression:NSTIFFCompressionNEXT factor:0].length > 240000);
    [r setCompression:NSTIFFCompressionLZW factor:0];
    NSBitmapImageRep *flat = [[NSBitmapImageRep alloc] initWithCGImage:(CGImageRef)CFAutorelease(CGImageCreateWithImageInRect(r.CGImage, CGRectMake(0, 0, 300, 60)))];
    CHECK([flat TIFFRepresentationUsingCompression:NSTIFFCompressionLZW factor:0].length < 3000 && flat.TIFFRepresentation.length > 72000);

    NSData *png = [r representationUsingType:4 properties:@{}];
    CHECK(!memcmp([[NSBitmapImageRep alloc] initWithData:png].bitmapData, r.bitmapData, 300 * 200 * 4));
    CHECK([[NSBitmapImageRep representationOfImageRepsInArray:@[ r, flat ] usingType:4 properties:@{}] isEqual:png]);
    CHECK([NSBitmapImageRep imageRepsWithData:[NSBitmapImageRep representationOfImageRepsInArray:@[ r, flat ] usingType:0 properties:@{}]].count == 2);
    [r setProperty:NSImageGamma withValue:@0.5];
    CHECK([[r valueForProperty:NSImageGamma] isEqual:@0.5]);
    [r setProperty:NSImageGamma withValue:nil];
    CHECK(![r valueForProperty:NSImageGamma] && ![r valueForProperty:NSImageFrameCount]);

    NSBitmapImageRep *archived = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSBitmapImageRep class]
                                                                   fromData:[NSKeyedArchiver archivedDataWithRootObject:r requiringSecureCoding:YES error:NULL] error:NULL];
    CHECK(archived.pixelsWide == 300 && !memcmp(archived.bitmapData, r.bitmapData, 300 * 200 * 4));

    /* as it comes */
    NSBitmapImageRep *slow = [[NSBitmapImageRep alloc] initForIncrementalLoad];
    CHECK(slow.pixelsWide == 0 && slow.size.width == 0);
    CHECK([slow incrementalLoadFromData:[png subdataWithRange:NSMakeRange(0, 3)] complete:NO] == NSImageRepLoadStatusUnknownType);
    CHECK([slow incrementalLoadFromData:[png subdataWithRange:NSMakeRange(0, 900)] complete:NO] == NSImageRepLoadStatusWillNeedAllData);
    CHECK([slow incrementalLoadFromData:png complete:YES] == NSImageRepLoadStatusCompleted && slow.pixelsWide == 300 && slow.pixelsHigh == 200);
    slow = [[NSBitmapImageRep alloc] initForIncrementalLoad];
    CHECK([slow incrementalLoadFromData:[png subdataWithRange:NSMakeRange(0, png.length / 2)] complete:YES] == NSImageRepLoadStatusUnexpectedEOF);
}

/* Two pages: 20 by 10 of a larger one, red below and blue above; and one on its side. */
static NSData *pdf(void) {
    NSMutableData *d = [NSMutableData data];
    NSMutableArray *places = [NSMutableArray array];
    void (^add)(NSString *) = ^(NSString *s) { [d appendData:[s dataUsingEncoding:NSASCIIStringEncoding]]; };
    void (^object)(NSString *) = ^(NSString *s) {
        [places addObject:@(d.length)];
        add([NSString stringWithFormat:@"%lu 0 obj\n%@\nendobj\n", (unsigned long)places.count, s]);
    };
    NSString *ink = @"1 0 0 rg 100 100 20 5 re f 0 0 1 rg 100 105 20 5 re f";
    add(@"%PDF-1.4\n");
    object(@"<</Type/Catalog/Pages 2 0 R>>");
    object(@"<</Type/Pages/Kids[3 0 R 4 0 R]/Count 2>>");
    object(@"<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]/CropBox[100 100 120 110]/Contents 5 0 R>>");
    object(@"<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]/CropBox[100 100 120 110]/Rotate 90/Contents 5 0 R>>");
    object([NSString stringWithFormat:@"<</Length %lu>>stream\n%@\nendstream", (unsigned long)ink.length, ink]);
    const NSUInteger table = d.length;
    add(@"xref\n0 6\n0000000000 65535 f \n");
    for (NSNumber *n in places) add([NSString stringWithFormat:@"%010lu 00000 n \n", n.unsignedLongValue]);
    add([NSString stringWithFormat:@"trailer<</Size 6/Root 1 0 R>>\nstartxref\n%lu\n%%%%EOF\n", (unsigned long)table]);
    return d;
}
static void check_pdf(void) {
    NSData *data = pdf();
    NSPDFImageRep *r = [NSPDFImageRep imageRepWithData:data];
    CHECK(r && r.pageCount == 2 && r.currentPage == 0 && NSEqualRects(r.bounds, NSMakeRect(100, 100, 20, 10)) && NSEqualSizes(r.size, NSMakeSize(20, 10)));
    CHECK([r.PDFRepresentation isEqual:data] && r.pixelsWide == NSImageRepMatchesDevice && ![NSPDFImageRep imageRepWithData:[@"%PDF-1.4 no more" dataUsingEncoding:1]]);
    CHECK(is(drawn(NO, 20, 10, 10, 2, ^{ [r draw]; }), 0, 0, 1, 1, 0) && is(drawn(NO, 20, 10, 10, 7, ^{ [r draw]; }), 1, 0, 0, 1, 0));

    NSImage *image = [[NSImage alloc] initWithData:data];
    CHECK([image.representations[0] isKindOfClass:[NSPDFImageRep class]] && NSEqualSizes(image.size, r.size));
    /* Drawn anew at any size: its edges stay sharp. */
    for (int flipped = 0; flipped < 2; flipped++) {
        CHECK(is(drawn(flipped, 200, 100, 100, 49, ^{ [image drawInRect:NSMakeRect(0, 0, 200, 100)]; }), 0, 0, 1, 1, 0));
        CHECK(is(drawn(flipped, 200, 100, 100, 50, ^{ [image drawInRect:NSMakeRect(0, 0, 200, 100)]; }), 1, 0, 0, 1, 0));
        CHECK(is(drawn(flipped, 20, 10, 5, 2, ^{ [image drawInRect:NSMakeRect(0, 0, 20, 10) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                                                          fraction:0.5 respectFlipped:YES hints:nil]; }), 0, 0, 1, 0.5, .006));
        CHECK(is(drawn(flipped, 20, 10, 5, 2, ^{ [image drawInRect:NSMakeRect(0, 0, 20, 10) fromRect:NSMakeRect(0, 0, 20, 5) operation:NSCompositingOperationSourceOver
                                                          fraction:1 respectFlipped:YES hints:nil]; }), 1, 0, 0, 1, 0)); /* its lower half */
    }
    CGImageRef whole = [image CGImageForProposedRect:NULL context:nil hints:nil];
    CHECK(CGImageGetWidth(whole) == 20 && CGImageGetHeight(whole) == 10);
    CGImageRef layer = (__bridge CGImageRef)[image layerContentsForContentsScale:3];
    CHECK(CGImageGetWidth(layer) == 60 && CGImageGetHeight(layer) == 30 && image.representations.count == 1);

    NSPDFImageRep *side = [r copy];
    side.currentPage = 1;
    CHECK(NSEqualSizes(side.size, NSMakeSize(10, 20)) && r.currentPage == 0 && NSEqualSizes(r.size, NSMakeSize(20, 10)));
    CHECK(is(drawn(NO, 10, 20, 2, 10, ^{ [side draw]; }), 1, 0, 0, 1, 0) && is(drawn(NO, 10, 20, 7, 10, ^{ [side draw]; }), 0, 0, 1, 1, 0));
    side.currentPage = 2;
    CHECK(side.currentPage == 1);
}
static void check_eps(void) {
    NSData *data = [@"%!PS-Adobe-3.0 EPSF-3.0\n%%BoundingBox: (atend)\n%%EndComments\n%%Trailer\n%%BoundingBox: 10 20 40 60\n%%EOF\n" dataUsingEncoding:1];
    NSEPSImageRep *r = [NSEPSImageRep imageRepWithData:data];
    CHECK(NSEqualRects(r.boundingBox, NSMakeRect(10, 20, 30, 40)) && NSEqualSizes(r.size, NSMakeSize(30, 40)) && [r.EPSRepresentation isEqual:data]);
    drawn(NO, 30, 40, 0, 0, ^{ CHECK(![r draw]); }); /* it says that it isn't */
    CHECK(![NSEPSImageRep imageRepWithData:[@"%!PS-Adobe-3.0\nshowpage\n" dataUsingEncoding:1]]);
    NSMutableData *dos = [NSMutableData dataWithBytes:"\xc5\xd0\xd3\xc6\x1e\0\0\0" length:8];
    uint32_t length = (uint32_t)data.length;
    [dos appendBytes:&length length:4];
    dos.length = 30;
    [dos appendData:data];
    CHECK(NSEqualSizes([NSEPSImageRep imageRepWithData:dos].size, NSMakeSize(30, 40)) && [NSImageRep imageRepClassForData:dos] == [NSEPSImageRep class]);
}
static void check_core_image(void) {
    CHECK(dlopen("/System/Library/Frameworks/CoreImage.framework/CoreImage", RTLD_NOW)); /* AppKit does not bring it */
    CIImage *red = [[NSClassFromString(@"CIImage") imageWithColor:[NSClassFromString(@"CIColor") colorWithRed:1 green:0 blue:0]] imageByCroppingToRect:CGRectMake(5, 6, 7, 8)];
    NSCIImageRep *r = [NSCIImageRep imageRepWithCIImage:red];
    CHECK(NSEqualSizes(r.size, NSMakeSize(7, 8)) && r.pixelsWide == 7 && r.CIImage == red);
    CHECK(is(drawn(NO, 7, 8, 6, 7, ^{ [r draw]; }), 1, 0, 0, 1, 0));
    NSBitmapImageRep *pixels = [[NSBitmapImageRep alloc] initWithCIImage:red];
    CIContext *context = [NSClassFromString(@"CIContext") contextWithOptions:nil];
    CGColorSpaceRef srgb = NSColorSpace.sRGBColorSpace.CGColorSpace;
    CHECK(is([[NSBitmapImageRep imageRepWithData:[context JPEGRepresentationOfImage:red colorSpace:srgb options:@{}]] colorAtX:3 y:3], 1, 0, 0, 1, .02));
    CHECK(is([[NSBitmapImageRep imageRepWithData:[context PNGRepresentationOfImage:red format:266 colorSpace:srgb options:@{}]] colorAtX:3 y:3], 1, 0, 0, 1, 0));
    NSError *error = nil;
    CHECK(![context writeJPEGRepresentationOfImage:red toURL:[NSURL fileURLWithPath:@"/no/such/place.jpg"] colorSpace:srgb options:@{} error:&error] && error);
    CHECK(pixels.pixelsWide == 7 && pixels.pixelsHigh == 8 && is([pixels colorAtX:0 y:0], 1, 0, 0, 1, 0));
}

@interface Painter : NSObject
@end
@implementation Painter
- (void)paint:(NSCustomImageRep *)rep {
    CHECK(rep.size.width == 10);
    [rgb(0, 1, 0, 1) setFill];
    NSRectFill(NSMakeRect(0, 0, 10, 2)); /* the lowest rows */
}
@end
static void check_custom(void) {
    Painter *painter = [Painter new];
    NSCustomImageRep *r = [[NSCustomImageRep alloc] initWithDrawSelector:@selector(paint:) delegate:painter];
    CHECK(![r drawInRect:NSMakeRect(0, 0, 10, 10)] && r.drawSelector == @selector(paint:) && r.delegate == painter);
    r.size = NSMakeSize(10, 10);
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(10, 10)];
    [image addRepresentation:r];
    for (int flipped = 0; flipped < 2; flipped++) {
        CHECK(is(drawn(flipped, 20, 20, 0, 17, ^{ [image drawInRect:NSMakeRect(0, 0, 20, 20)]; }), 0, 1, 0, 1, 0));
        CHECK(is(drawn(flipped, 20, 20, 0, 15, ^{ [image drawInRect:NSMakeRect(0, 0, 20, 20)]; }), 0, 0, 0, 0, 0));
    }
    for (int down = 0; down < 2; down++) {
        NSCustomImageRep *block = [[NSCustomImageRep alloc] initWithSize:NSMakeSize(10, 10) flipped:down drawingHandler:^BOOL(NSRect to) {
            CHECK(NSEqualRects(to, NSMakeRect(0, 0, 10, 10)) && NSGraphicsContext.currentContext.isFlipped == down);
            [rgb(1, 0, 0, 1) setFill];
            NSRectFill(NSMakeRect(0, 0, 10, 2));
            return YES;
        }];
        CHECK(block.drawingHandler && is(drawn(NO, 10, 10, 0, down ? 1 : 8, ^{ CHECK([block draw]); }), 1, 0, 0, 1, 0));
        CHECK(is(drawn(NO, 10, 10, 0, 5, ^{ [block draw]; }), 0, 0, 0, 0, 0));
    }
}

/* A kind of file of the program's own. */
@interface Dots : NSImageRep
@end
@implementation Dots
+ (BOOL)canInitWithData:(NSData *)data { return data.length >= 4 && !memcmp(data.bytes, "DOTS", 4); }
+ (NSArray<NSString *> *)imageUnfilteredTypes { return @[ @"org.example.dots" ]; }
+ (NSArray<NSString *> *)imageUnfilteredFileTypes { return @[ @"dots" ]; }
+ (instancetype)imageRepWithData:(NSData *)data {
    Dots *d = [self new];
    d.size = NSMakeSize(6, 6);
    return d;
}
- (BOOL)draw {
    [rgb(0, 0, 1, 1) setFill];
    NSRectFill(NSMakeRect(0, 0, 6, 6));
    return YES;
}
@end
static void check_registry(void) {
    CHECK([NSImageRep.registeredImageRepClasses containsObject:[NSBitmapImageRep class]] && [NSImageRep imageRepClassForType:@"public.png"] == [NSBitmapImageRep class]);
    CHECK([NSImageRep imageRepClassForType:@"com.adobe.pdf"] == [NSPDFImageRep class] && [NSImageRep imageRepClassForFileType:@"TIF"] == [NSBitmapImageRep class]);
    CHECK([NSImage.imageTypes containsObject:@"com.compuserve.gif"] && [NSImage.imageTypes containsObject:@"com.apple.icns"] && ![NSImage.imageTypes containsObject:@"org.example.dots"]);
    CHECK([[NSImage imageFileTypes] containsObject:@"jpg"] && ![NSImageRep imageRepClassForData:[@"plain" dataUsingEncoding:1]]);
    CHECK(![NSPDFImageRep canInitWithData:[@"DOTS" dataUsingEncoding:1]] && ![NSBitmapImageRep imageRepsWithContentsOfFile:@"/nowhere"]);

    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"a.dots"];
    [[@"DOTS" dataUsingEncoding:1] writeToFile:path atomically:NO];
    CHECK(![[NSImage alloc] initWithContentsOfFile:path] && ![NSImageRep imageRepWithContentsOfFile:path]);
    __block Class told = Nil;
    [NSNotificationCenter.defaultCenter addObserverForName:NSImageRepRegistryDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n) { told = n.object; }];
    [NSImageRep registerImageRepClass:[Dots class]];
    CHECK(told == [Dots class] && [NSImage.imageTypes containsObject:@"org.example.dots"] && [NSImageRep imageRepClassForFileType:@"dots"] == [Dots class]);
    CHECK([[NSImageRep imageRepWithContentsOfFile:path] isKindOfClass:[Dots class]] && [[NSImageRep imageRepWithContentsOfURL:[NSURL fileURLWithPath:path]] isKindOfClass:[Dots class]]);
    NSImage *image = [[NSImage alloc] initWithContentsOfFile:path];
    CHECK(NSEqualSizes(image.size, NSMakeSize(6, 6)) && is(drawn(YES, 12, 12, 11, 11, ^{ [image drawInRect:NSMakeRect(0, 0, 12, 12)]; }), 0, 0, 1, 1, 0));
    CHECK([[NSBitmapImageRep alloc] initWithData:image.TIFFRepresentation].pixelsWide == 6);
    NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
    [board declareTypes:@[ @"com.adobe.pdf" ] owner:nil];
    [board setData:pdf() forType:@"com.adobe.pdf"];
    CHECK([NSImageRep canInitWithPasteboard:board] && ![NSBitmapImageRep canInitWithPasteboard:board] && [NSImage canInitWithPasteboard:board]);
    CHECK([[NSImageRep imageRepWithPasteboard:board] isKindOfClass:[NSPDFImageRep class]] && [[NSImage alloc] initWithPasteboard:board].size.width == 20);
    [NSImageRep unregisterImageRepClass:[Dots class]];
    CHECK(![[NSImage alloc] initWithContentsOfFile:path]);
}

static void check_gradients(void) {
    NSColor *red = rgb(1, 0, 0, 1), *blue = rgb(0, 0, 1, 1);
    NSGradient *g = [[NSGradient alloc] initWithStartingColor:red endingColor:blue];
    CHECK([g.colorSpace isEqual:NSColorSpace.genericRGBColorSpace]);
    void (^across)(void) = ^{ [g drawInRect:NSMakeRect(0, 0, 40, 20) angle:45]; }; /* from the lowest left corner to the highest right */
    CHECK(is(drawn(NO, 40, 20, 0, 19, across), 1, 0, 0, 1, .04) && is(drawn(NO, 40, 20, 39, 0, across), 0, 0, 1, 1, .04));
    CHECK(is(drawn(NO, 40, 20, 19, 9, across), .5, 0, .5, 1, .04));
    void (^round)(void) = ^{ [g drawInBezierPath:[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(0, 0, 40, 40)] relativeCenterPosition:NSMakePoint(0, 0)]; };
    CHECK(is(drawn(NO, 40, 40, 20, 20, round), 1, 0, 0, 1, .05) && is(drawn(NO, 40, 40, 1, 1, round), 0, 0, 0, 0, 0));
    void (^ring)(void) = ^{ [g drawFromCenter:NSMakePoint(20, 20) radius:5 toCenter:NSMakePoint(20, 20) radius:15 options:0]; };
    CHECK(is(drawn(NO, 40, 40, 20, 20, ring), 0, 0, 0, 0, 0) && is(drawn(NO, 40, 40, 30, 20, ring), .5, 0, .5, 1, .08) && is(drawn(NO, 40, 40, 38, 20, ring), 0, 0, 0, 0, 0));
    void (^filled)(void) = ^{ [g drawFromCenter:NSMakePoint(20, 20) radius:5 toCenter:NSMakePoint(20, 20) radius:15
                                        options:NSGradientDrawsBeforeStartingLocation | NSGradientDrawsAfterEndingLocation]; };
    CHECK(is(drawn(NO, 40, 40, 20, 20, filled), 1, 0, 0, 1, 0) && is(drawn(NO, 40, 40, 39, 20, filled), 0, 0, 1, 1, 0));
    NSColorSpace *grey = NSColorSpace.genericGrayColorSpace;
    g = [[NSGradient alloc] initWithColors:@[ red, NSColor.blackColor, NSColor.whiteColor ] atLocations:NULL colorSpace:grey];
    NSColor *c;
    CGFloat at;
    [g getColor:&c location:&at atIndex:1];
    CHECK(g.colorSpace == grey && at == 0.5 && is([g interpolatedColorAtLocation:0], .2126, .2126, .2126, 1, .003));
    CHECK([[NSColorSpace availableColorSpacesWithModel:NSColorSpaceModelGray] containsObject:grey] &&
          ![[NSColorSpace availableColorSpacesWithModel:NSColorSpaceModelRGB] containsObject:grey] && ![NSColorSpace availableColorSpacesWithModel:NSColorSpaceModelCMYK].count);
    void (^list)(void) = ^{
        [rgb(1, 1, 1, 1) setFill];
        NSRectFill(NSMakeRect(0, 0, 4, 4));
        NSRectFillListWithColorsUsingOperation((NSRect[]){{{0, 0}, {2, 4}}, {{2, 0}, {2, 4}}}, (NSColor *[]){rgb(1, 0, 0, .5), blue}, 2, NSCompositingOperationSourceOver);
    };
    CHECK(is(drawn(NO, 4, 4, 0, 0, list), 1, .5, .5, 1, .01) && is(drawn(NO, 4, 4, 3, 0, list), 0, 0, 1, 1, 0));
}

int main(void) {
    @autoreleasepool {
        check_layouts();
        check_colours();
        check_files();
        check_pdf();
        check_eps();
        check_core_image();
        check_custom();
        check_registry();
        check_gradients();
        printf("image reps ok\n");
    }
    return 0;
}
