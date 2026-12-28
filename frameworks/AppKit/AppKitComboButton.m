/* A button with a menu beside it: the main part sends the action, the
 * arrow (or, for the unified style, a long press) opens the menu. */
#import <AppKit/AppKit.h>
#include <math.h>

@implementation NSComboButton
@synthesize title = _title, image = _image, style = _style, imageScaling = _imageScaling;
static const CGFloat kArrow = 18;
+ (instancetype)comboButtonWithTitle:(NSString *)title menu:(NSMenu *)menu target:(id)target action:(SEL)action {
    NSComboButton *b = [[self alloc] initWithFrame:NSZeroRect];
    b.title = title;
    b.menu = menu;
    b.target = target;
    b.action = action;
    [b setFrameSize:b.intrinsicContentSize];
    return b;
}
+ (instancetype)comboButtonWithImage:(NSImage *)image menu:(NSMenu *)menu target:(id)target action:(SEL)action {
    NSComboButton *b = [self comboButtonWithTitle:@"" menu:menu target:target action:action];
    b.image = image;
    [b setFrameSize:b.intrinsicContentSize];
    return b;
}
+ (instancetype)comboButtonWithTitle:(NSString *)title image:(NSImage *)image menu:(NSMenu *)menu target:(id)target action:(SEL)action {
    NSComboButton *b = [self comboButtonWithImage:image menu:menu target:target action:action];
    b.title = title;
    [b setFrameSize:b.intrinsicContentSize];
    return b;
}
- (void)_bn_changed {
    [self invalidateIntrinsicContentSize];
    self.needsDisplay = YES;
}
- (void)setTitle:(NSString *)t {
    _title = [t copy];
    [self _bn_changed];
}
- (void)setImage:(NSImage *)i {
    _image = i;
    [self _bn_changed];
}
- (BOOL)isFlipped { return YES; }
- (BOOL)_bn_showsArrow { return _style == NSComboButtonStyleSplit; }
- (NSDictionary *)_bn_attributes {
    return @{NSFontAttributeName : self.font ?: [NSFont systemFontOfSize:[NSFont systemFontSize]],
             NSForegroundColorAttributeName : self.isEnabled ? [NSColor controlTextColor] : [NSColor disabledControlTextColor]};
}
- (NSSize)intrinsicContentSize {
    CGFloat w = _title.length ? ceil([_title sizeWithAttributes:self._bn_attributes].width) : 0;
    if (_image) w += _image.size.width + (w ? 4 : 0);
    return NSMakeSize(w + 16 + (self._bn_showsArrow ? kArrow : 0), 24);
}
- (NSSize)fittingSize { return self.intrinsicContentSize; }
- (void)mouseDown:(NSEvent *)event {
    if (!self.isEnabled) return;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (self._bn_showsArrow && p.x >= self.bounds.size.width - kArrow)
        [self.menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, self.bounds.size.height) inView:self];
}
- (void)mouseUp:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    CGFloat w = self.bounds.size.width - (self._bn_showsArrow ? kArrow : 0);
    if (self.isEnabled && NSPointInRect(p, NSMakeRect(0, 0, w, self.bounds.size.height))) [self sendAction:self.action to:self.target];
}
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    [[NSColor controlColor] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:5 yRadius:5] fill];
    CGFloat w = b.size.width - (self._bn_showsArrow ? kArrow : 0), alpha = self.isEnabled ? 1 : 0.35;
    NSDictionary *attrs = self._bn_attributes;
    NSSize ts = _title.length ? [_title sizeWithAttributes:attrs] : NSZeroSize, is = _image ? _image.size : NSZeroSize;
    CGFloat x = (w - ts.width - is.width - (ts.width && is.width ? 4 : 0)) / 2;
    if (_image) {
        [_image drawInRect:NSMakeRect(x, (b.size.height - is.height) / 2, is.width, is.height) fromRect:NSZeroRect
                 operation:NSCompositingOperationSourceOver fraction:alpha respectFlipped:YES hints:nil];
        x += is.width + 4;
    }
    if (ts.width) [_title drawAtPoint:NSMakePoint(x, (b.size.height - ts.height) / 2) withAttributes:attrs];
    if (!self._bn_showsArrow) return;
    [[NSColor separatorColor] setFill];
    NSRectFillUsingOperation(NSMakeRect(w, 4, 1, b.size.height - 8), NSCompositingOperationSourceOver);
    NSBezierPath *arrow = [NSBezierPath bezierPath];
    CGFloat cx = w + kArrow / 2, cy = b.size.height / 2;
    [arrow moveToPoint:NSMakePoint(cx - 3, cy - 1.5)];
    [arrow lineToPoint:NSMakePoint(cx, cy + 1.5)];
    [arrow lineToPoint:NSMakePoint(cx + 3, cy - 1.5)];
    arrow.lineWidth = 1.5;
    [[[NSColor controlTextColor] colorWithAlphaComponent:alpha] setStroke];
    [arrow stroke];
}
@end
