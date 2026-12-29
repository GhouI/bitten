/* CIDetector: there is no trained model here to find faces or text with, so
 * a detector of either answers, as on macOS for a picture that has none,
 * that there are no features. Other types have no detector. */
#import <CoreImage/CoreImage.h>

NSString *const CIDetectorTypeFace = @"CIDetectorTypeFace", *const CIDetectorTypeText = @"CIDetectorTypeText",
    *const CIDetectorAccuracy = @"CIDetectorAccuracy", *const CIDetectorAccuracyLow = @"CIDetectorAccuracyLow",
    *const CIDetectorAccuracyHigh = @"CIDetectorAccuracyHigh";

@implementation CIDetector
+ (CIDetector *)detectorOfType:(NSString *)type context:(CIContext *)context options:(NSDictionary<NSString *, id> *)options {
    if (![type isEqual:CIDetectorTypeFace] && ![type isEqual:CIDetectorTypeText]) return nil;
    return [self new];
}
- (NSArray *)featuresInImage:(CIImage *)image { return @[]; }
- (NSArray *)featuresInImage:(CIImage *)image options:(NSDictionary<NSString *, id> *)options { return [self featuresInImage:image]; }
@end
