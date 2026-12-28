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


@interface NSLevelIndicator : NSControl
@end
@implementation NSLevelIndicator
+ (Class)cellClass { return [NSLevelIndicatorCell class]; }
- (NSLevelIndicatorCell *)_bn_level {
    if (![self.cell isKindOfClass:[NSLevelIndicatorCell class]]) self.cell = [[NSLevelIndicatorCell alloc] initWithLevelIndicatorStyle:2];
    return (NSLevelIndicatorCell *)self.cell;
}
- (NSUInteger)levelIndicatorStyle { return self._bn_level.levelIndicatorStyle; }
- (double)minValue { return self._bn_level.minValue; }
- (double)maxValue { return self._bn_level.maxValue; }
- (double)warningValue { return self._bn_level.warningValue; }
- (double)criticalValue { return self._bn_level.criticalValue; }
- (NSInteger)numberOfTickMarks { return self._bn_level.numberOfTickMarks; }
- (NSInteger)numberOfMajorTickMarks { return self._bn_level.numberOfMajorTickMarks; }
#define LEVEL(type, setter, name) \
    - (void)setter:(type)value { \
        self._bn_level.name = value; \
        self.needsDisplay = YES; \
    }
LEVEL(NSUInteger, setLevelIndicatorStyle, levelIndicatorStyle)
LEVEL(double, setMinValue, minValue)
LEVEL(double, setMaxValue, maxValue)
LEVEL(double, setWarningValue, warningValue)
LEVEL(double, setCriticalValue, criticalValue)
LEVEL(NSInteger, setNumberOfTickMarks, numberOfTickMarks)
LEVEL(NSInteger, setNumberOfMajorTickMarks, numberOfMajorTickMarks)
- (double)doubleValue { return self._bn_level.doubleValue; }
- (void)setDoubleValue:(double)value {
    self._bn_level.doubleValue = value;
    self.needsDisplay = YES;
}
- (NSInteger)integerValue { return (NSInteger)self.doubleValue; }
- (void)setIntegerValue:(NSInteger)value { self.doubleValue = (double)value; }
- (NSSize)intrinsicContentSize { return NSMakeSize(NSViewNoIntrinsicMetric, 18); }
- (void)drawRect:(NSRect)dirty { [self._bn_level drawWithFrame:self.bounds inView:self]; }
@end
