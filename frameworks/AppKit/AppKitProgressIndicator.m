/* NSProgressIndicator. */
#import <AppKit/AppKit.h>
#include <math.h>

@implementation NSProgressIndicator {
    double _value, _min, _max;
    BOOL _indeterminate, _animating, _displayedWhenStopped;
    NSProgressIndicatorStyle _style;
    NSControlSize _controlSize;
    NSProgress *_observed;
}
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    _max = 100;
    _indeterminate = YES;
    _displayedWhenStopped = YES;
    return self;
}
- (double)doubleValue { return _value; }
- (void)setDoubleValue:(double)v {
    _value = v;
    self.needsDisplay = YES;
}
- (void)incrementBy:(double)d { self.doubleValue = _value + d; }
- (double)minValue { return _min; }
- (void)setMinValue:(double)v { _min = v; }
- (double)maxValue { return _max; }
- (void)setMaxValue:(double)v { _max = v; }
- (BOOL)isIndeterminate { return _indeterminate; }
- (void)setIndeterminate:(BOOL)b { _indeterminate = b; }
- (NSProgressIndicatorStyle)style { return _style; }
- (void)setStyle:(NSProgressIndicatorStyle)s { _style = s; }
- (NSControlSize)controlSize { return _controlSize; }
- (void)setControlSize:(NSControlSize)s { _controlSize = s; }
- (BOOL)isDisplayedWhenStopped { return _displayedWhenStopped; }
- (void)setDisplayedWhenStopped:(BOOL)b { _displayedWhenStopped = b; }
- (BOOL)usesThreadedAnimation { return NO; }
- (void)setUsesThreadedAnimation:(BOOL)b {}
- (BOOL)isBezeled { return YES; }
- (void)setBezeled:(BOOL)b {}
- (void)startAnimation:(id)sender {
    _animating = YES;
    self.needsDisplay = YES;
}
- (void)stopAnimation:(id)sender {
    _animating = NO;
    self.needsDisplay = YES;
}
- (NSProgress *)observedProgress { return _observed; }
- (void)setObservedProgress:(NSProgress *)p {
    _observed = p;
    if (p) {
        _indeterminate = p.isIndeterminate;
        _min = 0;
        _max = 1;
        _value = p.fractionCompleted;
    }
}
- (void)sizeToFit {
    NSRect f = self.frame;
    if (_style == NSProgressIndicatorStyleSpinning) f.size = _controlSize == NSControlSizeSmall ? NSMakeSize(16, 16) : NSMakeSize(32, 32);
    else f.size.height = 20;
    self.frame = f;
}
- (void)drawRect:(NSRect)dirty {
    if (!_animating && !_displayedWhenStopped) return;
    NSRect b = self.bounds;
    if (_style == NSProgressIndicatorStyleSpinning) {
        CGFloat r = MIN(b.size.width, b.size.height) / 2 - 1;
        NSPoint c = NSMakePoint(NSMidX(b), NSMidY(b));
        for (int i = 0; i < 8; i++) {
            double a = i * M_PI / 4;
            NSBezierPath *p = [NSBezierPath bezierPath];
            [p moveToPoint:NSMakePoint(c.x + cos(a) * r * 0.45, c.y + sin(a) * r * 0.45)];
            [p lineToPoint:NSMakePoint(c.x + cos(a) * r, c.y + sin(a) * r)];
            p.lineWidth = MAX(1.5, r / 6);
            [[NSColor.secondaryLabelColor colorWithAlphaComponent:0.25 + 0.09 * i] setStroke];
            [p stroke];
        }
        return;
    }
    NSRect track = NSMakeRect(0, NSMidY(b) - 3, b.size.width, 6);
    [NSColor.quaternaryLabelColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:track xRadius:3 yRadius:3] fill];
    double f = _indeterminate ? 0.3 : (_max > _min ? (_value - _min) / (_max - _min) : 0);
    f = f < 0 ? 0 : f > 1 ? 1 : f;
    track.size.width *= f;
    [NSColor.controlAccentColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:track xRadius:3 yRadius:3] fill];
}
- (void)startAnimation { [self startAnimation:nil]; }
- (void)stopAnimation { [self stopAnimation:nil]; }
@end
