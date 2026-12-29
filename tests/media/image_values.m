// CoreImage's vectors, pictures from bitmaps, and what filters say of
// themselves; that there is no detector.
#import <CoreImage/CoreImage.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        CIVector *v = [CIVector vectorWithX:1 Y:2.5 Z:3];
        CHECK(v.count == 3 && v.Y == 2.5 && v.W == 0 && [v.stringRepresentation isEqual:@"[1 2.5 3]"]);
        CHECK([[CIVector vectorWithString:@"[1 2.5 3]"] isEqual:v] && ![[CIVector vectorWithX:1] isEqual:v]);
        CHECK(CGRectEqualToRect([CIVector vectorWithCGRect:CGRectMake(1, 2, 3, 4)].CGRectValue, CGRectMake(1, 2, 3, 4)));
        CHECK([CIVector vectorWithCGAffineTransform:CGAffineTransformMakeTranslation(5, 6)].CGAffineTransformValue.ty == 6);

        // two rows of two, with a gap at the end of each: alpha, red, green, blue
        const uint8_t pixels[] = {255, 255, 0, 0, 255, 0, 255, 0, 9, 9, 9, 9, 255, 0, 0, 255, 255, 255, 255, 255, 9, 9, 9, 9};
        NSData *data = [NSData dataWithBytes:pixels length:sizeof pixels];
        CIImage *image = [CIImage imageWithBitmapData:data bytesPerRow:12 size:CGSizeMake(2, 2) format:kCIFormatARGB8 colorSpace:NULL];
        CHECK(CGRectEqualToRect(image.extent, CGRectMake(0, 0, 2, 2)));
        CGImageRef drawn = [[CIContext context] createCGImage:image fromRect:image.extent];
        uint8_t out[16] = {0};
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(out, 2, 2, 8, 8, rgb, kCGImageAlphaPremultipliedLast);
        CGContextDrawImage(ctx, CGRectMake(0, 0, 2, 2), drawn);
        const uint8_t want[] = {255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255};
        for (int i = 0; i < 16; i++) CHECK(out[i] == want[i]);
        CHECK(CGRectIsEmpty([CIImage imageWithBitmapData:data bytesPerRow:12 size:CGSizeMake(2, 3) format:kCIFormatARGB8 colorSpace:NULL].extent)); // too short

        NSArray *generators = [CIFilter filterNamesInCategory:kCICategoryGenerator];
        CHECK([generators containsObject:@"CIConstantColorGenerator"] && ![generators containsObject:@"CISepiaTone"]);
        CHECK([[CIFilter filterNamesInCategories:nil] containsObject:@"CISepiaTone"]);
        NSDictionary *attributes = [CIFilter filterWithName:@"CIColorControls"].attributes;
        NSDictionary *contrast = attributes[kCIInputContrastKey];
        CHECK([contrast[kCIAttributeClass] isEqual:@"NSNumber"] && [contrast[kCIAttributeDefault] isEqual:@1] && [contrast[kCIAttributeSliderMax] doubleValue] > 1);
        CHECK([attributes[kCIInputImageKey][kCIAttributeClass] isEqual:@"CIImage"]);
        CHECK(![CIDetector detectorOfType:CIDetectorTypeFace context:nil options:@{CIDetectorAccuracy: CIDetectorAccuracyHigh}]);
        puts("image values ok");
    }
    return 0;
}
