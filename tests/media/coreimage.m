/* Core Image's vectors, what filters say of themselves, pixels in and out of
 * memory, and detectors that find nothing. */
#import <CoreImage/CoreImage.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Ticks : NSObject <CAMetalDisplayLinkDelegate>
@property int count;
@property id drawable;
@property BOOL ahead;
@end
@implementation Ticks
- (void)metalDisplayLink:(CAMetalDisplayLink *)link needsUpdate:(CAMetalDisplayLinkUpdate *)u {
    self.count++;
    self.drawable = u.drawable;
    self.ahead = u.targetPresentationTimestamp >= u.targetTimestamp;
}
@end

int main(void) {
    @autoreleasepool {
        CIVector *v = [CIVector vectorWithString:@"[1 2.5 -3]"];
        CHECK(v.count == 3 && v.Y == 2.5 && v.Z == -3 && v.W == 0 && [v valueAtIndex:9] == 0 && [v.stringRepresentation isEqual:@"[1 2.5 -3]"]);
        CHECK([v isEqual:[CIVector vectorWithX:1 Y:2.5 Z:-3]] && ![v isEqual:[CIVector vectorWithX:1]]);
        CHECK(CGRectEqualToRect([CIVector vectorWithCGRect:CGRectMake(1, 2, 3, 4)].CGRectValue, CGRectMake(1, 2, 3, 4)));
        CHECK([CIVector vectorWithCGAffineTransform:CGAffineTransformMakeTranslation(5, 6)].CGAffineTransformValue.ty == 6);
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:[CIVector vectorWithX:1.0 / 3] requiringSecureCoding:YES error:NULL];
        CHECK([[NSKeyedUnarchiver unarchivedObjectOfClass:[CIVector class] fromData:data error:NULL] X] == 1.0 / 3);
        CHECK([[CIColor colorWithString:@"0.25 0.5 1 0.5"] isEqual:[CIColor colorWithRed:0.25 green:0.5 blue:1 alpha:0.5]]);

        NSArray *makers = [CIFilter filterNamesInCategory:kCICategoryGenerator];
        CHECK([makers containsObject:@"CIConstantColorGenerator"] && ![makers containsObject:@"CISepiaTone"]);
        CHECK([[CIFilter filterNamesInCategories:nil] containsObject:@"CISepiaTone"]);
        CHECK(![CIFilter filterNamesInCategories:(@[ kCICategoryGenerator, kCICategoryColorEffect ])].count);
        NSDictionary *contrast = [CIFilter filterWithName:@"CIColorControls"].attributes[@"inputContrast"];
        CHECK([contrast[kCIAttributeClass] isEqual:@"NSNumber"] && [contrast[kCIAttributeDefault] isEqual:@1] && [contrast[kCIAttributeSliderMax] isEqual:@4]);
        CIFilter *changed = [CIFilter filterWithName:@"CISepiaTone"];
        [changed setValue:@0.2 forKey:kCIInputIntensityKey];
        CHECK([changed.attributes[kCIInputIntensityKey][kCIAttributeDefault] isEqual:@1]);

        const uint8_t argb[] = {255, 10, 20, 30, 255, 40, 50, 60, 255, 70, 80, 90, 255, 100, 110, 120};
        CIImage *i = [CIImage imageWithBitmapData:[NSData dataWithBytes:argb length:16] bytesPerRow:8 size:CGSizeMake(2, 2) format:kCIFormatARGB8 colorSpace:NULL];
        CHECK(i && CGRectEqualToRect(i.extent, CGRectMake(0, 0, 2, 2)));
        uint8_t bgra[2 * 12];
        memset(bgra, 1, sizeof bgra);
        [[CIContext contextWithOptions:nil] render:i toBitmap:bgra rowBytes:12 bounds:i.extent format:kCIFormatBGRA8 colorSpace:NULL];
        const uint8_t top[] = {30, 20, 10, 255, 60, 50, 40, 255, 1}, below[] = {90, 80, 70, 255};
        CHECK(!memcmp(bgra, top, sizeof top) && !memcmp(bgra + 12, below, sizeof below));
        CHECK(![CIImage imageWithBitmapData:[NSData dataWithBytes:argb length:15] bytesPerRow:8 size:CGSizeMake(2, 2) format:kCIFormatARGB8 colorSpace:NULL]);
        CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGImageRef out = [[CIContext contextWithOptions:@{kCIContextOutputColorSpace : (__bridge id)srgb}] createCGImage:i fromRect:i.extent];
        CHECK(out && CFEqual(CGImageGetColorSpace(out), srgb));

        CIDetector *faces = [CIDetector detectorOfType:CIDetectorTypeFace context:nil options:@{CIDetectorAccuracy : CIDetectorAccuracyHigh}];
        CHECK(faces && [faces featuresInImage:i].count == 0 && ![CIDetector detectorOfType:@"other" context:nil options:nil]);

        CAMetalLayer *layer = [CAMetalLayer layer];
        layer.device = [layer preferredDevice];
        layer.drawableSize = CGSizeMake(8, 8);
        id drawable = [layer nextDrawable];
        CAMetalDisplayLink *link = [[CAMetalDisplayLink alloc] initWithMetalLayer:layer];
        Ticks *t = [Ticks new];
        link.delegate = t;
        [link addToRunLoop:NSRunLoop.currentRunLoop forMode:NSDefaultRunLoopMode];
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
        CHECK(drawable ? t.count > 1 && t.drawable && t.ahead : t.count == 0);
        [link invalidate];
        int n = t.count;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        CHECK(t.count == n);
    }
    puts("coreimage ok");
    return 0;
}
