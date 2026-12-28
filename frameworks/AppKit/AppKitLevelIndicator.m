/* NSLevelIndicatorCell: a level as a bar, a row of blocks or stars. */
#import <AppKit/AppKit.h>
#include <math.h>

/* Styles: 0 relevancy, 1 continuous, 2 discrete, 3 rating. */
@interface NSLevelIndicatorCell : NSActionCell
@property NSUInteger levelIndicatorStyle;
@property double minValue, maxValue, warningValue, criticalValue;
@property NSInteger numberOfTickMarks, numberOfMajorTickMarks;
@end

@implementation NSLevelIndicatorCell
- (instancetype)init {
    if ((self = [super init])) _maxValue = 100;
    return self;
}
- (instancetype)initWithLevelIndicatorStyle:(NSUInteger)style {
    if ((self = [self init])) {
        _levelIndicatorStyle = style;
        if (style) _maxValue = 5;
    }
    return self;
}
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view { [self drawInteriorWithFrame:frame inView:view]; }
- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view {
    double span = _maxValue - _minValue, value = self.doubleValue;
    double part = span > 0 ? MAX(0, MIN(1, (value - _minValue) / span)) : 0;
    NSRect r = NSInsetRect(frame, 1, MAX(0, (NSHeight(frame) - 12) / 2));
    if (_levelIndicatorStyle == 3) {
        NSString *stars = [@"" stringByPaddingToLength:(NSUInteger)MAX(0, round(part * span)) withString:@"\u2605" startingAtIndex:0];
        [stars drawInRect:r withAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:11], NSForegroundColorAttributeName : NSColor.labelColor}];
        return;
    }
    BOOL falling = _warningValue > _criticalValue; /* low values are the bad ones */
    BOOL critical = _criticalValue != 0 && (falling ? value <= _criticalValue : value >= _criticalValue);
    BOOL warning = _warningValue != 0 && (falling ? value <= _warningValue : value >= _warningValue);
    [[NSColor.labelColor colorWithAlphaComponent:0.1] setFill];
    NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
    [critical ? NSColor.systemRedColor : warning ? NSColor.systemYellowColor : _levelIndicatorStyle ? NSColor.systemGreenColor : NSColor.secondaryLabelColor setFill];
    NSInteger blocks = _levelIndicatorStyle == 2 ? (NSInteger)MAX(1, round(span)) : 1;
    CGFloat width = NSWidth(r) / blocks;
    for (NSInteger i = 0; i < blocks; i++) {
        CGFloat filled = blocks == 1 ? width * part : i < round(part * blocks) ? width - 1 : 0;
        NSRectFillUsingOperation(NSMakeRect(NSMinX(r) + i * width, NSMinY(r), filled, NSHeight(r)), NSCompositingOperationSourceOver);
    }
}
@end
