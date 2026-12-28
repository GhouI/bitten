/* Core Animation's constants, frame rate ranges and its clock. */
#import <QuartzCore/QuartzCore.h>
#include <time.h>

const CAFrameRateRange CAFrameRateRangeDefault = {0, 0, 0};
CAFrameRateRange CAFrameRateRangeMake(float minimum, float maximum, float preferred) {
    CAFrameRateRange r = {minimum, maximum, preferred};
    return r;
}
bool CAFrameRateRangeIsEqualToRange(CAFrameRateRange a, CAFrameRateRange b) {
    return a.minimum == b.minimum && a.maximum == b.maximum && a.preferred == b.preferred;
}

/* Seconds of uptime (mach_absolute_time, which ticks in nanoseconds here). */
CFTimeInterval CACurrentMediaTime(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

CALayerContentsGravity const kCAGravityCenter = @"center", kCAGravityTop = @"top", kCAGravityBottom = @"bottom",
    kCAGravityLeft = @"left", kCAGravityRight = @"right", kCAGravityTopLeft = @"topLeft",
    kCAGravityTopRight = @"topRight", kCAGravityBottomLeft = @"bottomLeft", kCAGravityBottomRight = @"bottomRight",
    kCAGravityResize = @"resize", kCAGravityResizeAspect = @"resizeAspect",
    kCAGravityResizeAspectFill = @"resizeAspectFill";
CALayerContentsFilter const kCAFilterNearest = @"nearest", kCAFilterLinear = @"linear", kCAFilterTrilinear = @"trilinear";
CALayerCornerCurve const kCACornerCurveCircular = @"circular", kCACornerCurveContinuous = @"continuous";
CAMediaTimingFillMode const kCAFillModeForwards = @"forwards", kCAFillModeBackwards = @"backwards",
    kCAFillModeBoth = @"both", kCAFillModeRemoved = @"removed";
CAMediaTimingFunctionName const kCAMediaTimingFunctionLinear = @"linear", kCAMediaTimingFunctionEaseIn = @"easeIn",
    kCAMediaTimingFunctionEaseOut = @"easeOut", kCAMediaTimingFunctionEaseInEaseOut = @"easeInEaseOut",
    kCAMediaTimingFunctionDefault = @"default";
CAAnimationCalculationMode const kCAAnimationLinear = @"linear", kCAAnimationDiscrete = @"discrete",
    kCAAnimationPaced = @"paced", kCAAnimationCubic = @"cubic", kCAAnimationCubicPaced = @"cubicPaced";
CATransitionType const kCATransitionFade = @"fade", kCATransitionMoveIn = @"moveIn", kCATransitionPush = @"push",
    kCATransitionReveal = @"reveal";
CATransitionSubtype const kCATransitionFromRight = @"fromRight", kCATransitionFromLeft = @"fromLeft",
    kCATransitionFromTop = @"fromTop", kCATransitionFromBottom = @"fromBottom";
NSString *const kCATransition = @"transition", *const kCAOnOrderIn = @"onOrderIn", *const kCAOnOrderOut = @"onOrderOut";
CAShapeLayerFillRule const kCAFillRuleNonZero = @"non-zero", kCAFillRuleEvenOdd = @"even-odd";
CAShapeLayerLineCap const kCALineCapButt = @"butt", kCALineCapRound = @"round", kCALineCapSquare = @"square";
CAShapeLayerLineJoin const kCALineJoinMiter = @"miter", kCALineJoinRound = @"round", kCALineJoinBevel = @"bevel";
CAGradientLayerType const kCAGradientLayerAxial = @"axial", kCAGradientLayerRadial = @"radial",
    kCAGradientLayerConic = @"conic";
CATextLayerAlignmentMode const kCAAlignmentNatural = @"natural", kCAAlignmentLeft = @"left",
    kCAAlignmentRight = @"right", kCAAlignmentCenter = @"center", kCAAlignmentJustified = @"justified";
CATextLayerTruncationMode const kCATruncationNone = @"none", kCATruncationStart = @"start",
    kCATruncationEnd = @"end", kCATruncationMiddle = @"middle";
NSString *const kCAContentsFormatRGBA8Uint = @"RGBA8";
NSString *const kCAContentsFormatRGBA16Float = @"RGBAh";
NSString *const kCAContentsFormatGray8Uint = @"L8";
