/* NSDatePicker: a date as text, changed with the arrow keys. */
#import <AppKit/AppKit.h>
#include <math.h>

@interface NSDatePicker : NSControl
@end

@implementation NSDatePicker {
    NSDate *_date, *_min, *_max;
    NSUInteger _elements, _style, _mode;
    NSColor *_text, *_background;
    NSCalendar *_calendar;
    NSLocale *_locale;
    NSTimeZone *_zone;
    BOOL _bezeled, _bordered, _drawsBackground;
    __weak id _delegate;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _date = [NSDate date];
        _elements = 0xe0 | 0xc;      /* year, month and day; hour and minute */
        _bezeled = _drawsBackground = YES;
    }
    return self;
}
- (NSDate *)dateValue { return _date; }
- (void)setDateValue:(NSDate *)d {
    if (_min && [d compare:_min] == NSOrderedAscending) d = _min;
    if (_max && [d compare:_max] == NSOrderedDescending) d = _max;
    _date = [d copy] ?: _date;
    self.needsDisplay = YES;
}
- (NSDate *)minDate { return _min; }
- (void)setMinDate:(NSDate *)d { _min = [d copy]; }
- (NSDate *)maxDate { return _max; }
- (void)setMaxDate:(NSDate *)d { _max = [d copy]; }
- (NSUInteger)datePickerElements { return _elements; }
- (void)setDatePickerElements:(NSUInteger)e { _elements = e; self.needsDisplay = YES; }
- (NSUInteger)datePickerStyle { return _style; }
- (void)setDatePickerStyle:(NSUInteger)s { _style = s; self.needsDisplay = YES; }
- (NSUInteger)datePickerMode { return _mode; }
- (void)setDatePickerMode:(NSUInteger)m { _mode = m; }
- (NSColor *)textColor { return _text ?: [NSColor textColor]; }
- (void)setTextColor:(NSColor *)c { _text = c; self.needsDisplay = YES; }
- (NSColor *)backgroundColor { return _background ?: [NSColor textBackgroundColor]; }
- (void)setBackgroundColor:(NSColor *)c { _background = c; self.needsDisplay = YES; }
- (BOOL)drawsBackground { return _drawsBackground; }
- (void)setDrawsBackground:(BOOL)b { _drawsBackground = b; self.needsDisplay = YES; }
- (BOOL)isBezeled { return _bezeled; }
- (void)setBezeled:(BOOL)b { _bezeled = b; self.needsDisplay = YES; }
- (BOOL)isBordered { return _bordered; }
- (void)setBordered:(BOOL)b { _bordered = b; self.needsDisplay = YES; }
- (NSCalendar *)calendar { return _calendar; }
- (void)setCalendar:(NSCalendar *)c { _calendar = c; }
- (NSLocale *)locale { return _locale; }
- (void)setLocale:(NSLocale *)l { _locale = l; self.needsDisplay = YES; }
- (NSTimeZone *)timeZone { return _zone; }
- (void)setTimeZone:(NSTimeZone *)z { _zone = z; self.needsDisplay = YES; }
- (id)delegate { return _delegate; }
- (void)setDelegate:(id)d { _delegate = d; }
- (NSString *)_bn_text {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    if (_locale) f.locale = _locale;
    if (_zone) f.timeZone = _zone;
    f.dateStyle = _elements & 0xc0 ? NSDateFormatterShortStyle : NSDateFormatterNoStyle;
    f.timeStyle = !(_elements & 0xe) ? NSDateFormatterNoStyle : (_elements & 0x2) ? NSDateFormatterMediumStyle : NSDateFormatterShortStyle;
    return [f stringFromDate:_date];
}
- (NSSize)intrinsicContentSize {
    if (_style == 1) return NSMakeSize(139, 148);      /* the month's calendar */
    NSFont *font = self.font ?: [NSFont systemFontOfSize:13];
    NSSize s = [self._bn_text sizeWithAttributes:@{NSFontAttributeName: font}];
    return NSMakeSize(ceil(s.width) + 26, 24);
}
- (NSSize)fittingSize { return self.intrinsicContentSize; }
- (void)sizeToFit { [self setFrameSize:self.intrinsicContentSize]; }
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    if (_drawsBackground) {
        [self.backgroundColor setFill];
        NSRectFill(b);
    }
    if (_bezeled || _bordered) {
        [[NSColor separatorColor] setFill];
        NSFrameRect(b);
    }
    NSFont *font = self.font ?: [NSFont systemFontOfSize:13];
    NSDictionary *attributes = @{NSFontAttributeName: font, NSForegroundColorAttributeName: self.textColor};
    NSSize s = [self._bn_text sizeWithAttributes:attributes];
    [self._bn_text drawAtPoint:NSMakePoint(5, floor((b.size.height - s.height) / 2)) withAttributes:attributes];
}
/* The arrow keys move the date by a day and by a week. */
- (BOOL)acceptsFirstResponder { return self.isEnabled; }
- (void)keyDown:(NSEvent *)event {
    unichar c = event.characters.length ? [event.characters characterAtIndex:0] : 0;
    NSInteger days = c == NSRightArrowFunctionKey ? 1 : c == NSLeftArrowFunctionKey ? -1 : c == NSUpArrowFunctionKey ? -7
                     : c == NSDownArrowFunctionKey ? 7 : 0;
    if (!days) {
        [super keyDown:event];
        return;
    }
    self.dateValue = [_date dateByAddingTimeInterval:days * 86400.0];
    [self sendAction:self.action to:self.target];
}
- (void)setPresentsCalendarOverlay:(BOOL)flag {}
- (BOOL)presentsCalendarOverlay { return NO; }
@end
