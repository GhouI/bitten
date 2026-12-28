/* Path controls: a file's place as a row of folder names. */
#import <AppKit/AppKit.h>
#include <math.h>
#import "AppKitNibCoder.h"

@implementation NSPathControlItem {
  @public
    NSURL *_URL;
}
@synthesize title = _title, attributedTitle = _attributedTitle, image = _image;
- (NSURL *)URL { return _URL; }
@end

/* What a nib's path control keeps its file and look in. */
@implementation NSPathCell
@synthesize URL = _URL, pathStyle = _pathStyle;
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    NSURL *u = [c decodeObjectForKey:@"NSContents"];
    if ([u isKindOfClass:[NSURL class]]) _URL = u;
    _pathStyle = [c decodeIntegerForKey:@"NSPathStyle"];
    return self;
}
@end

@implementation NSPathControl {
    NSURL *_URL;
    NSArray<NSPathControlItem *> *_items;
    NSPathControlItem *_clicked;
}
@synthesize pathStyle = _pathStyle, delegate = _delegate, doubleAction = _doubleAction, allowedTypes = _allowedTypes,
            placeholderString = _placeholderString, editable = _editable, backgroundColor = _backgroundColor;
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    NSPathCell *cell = [c decodeObjectForKey:@"NSCell"];
    if ([cell isKindOfClass:[NSPathCell class]]) {
        _pathStyle = cell.pathStyle;
        self.URL = cell.URL;
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (NSURL *)URL { return _URL; }
- (id)objectValue { return _URL; }
- (void)setObjectValue:(id)v {
    self.URL = [v isKindOfClass:[NSURL class]] ? v : [v isKindOfClass:[NSString class]] ? [NSURL fileURLWithPath:v] : nil;
}
- (void)setURL:(NSURL *)url {
    _URL = [url copy];
    NSMutableArray *items = [NSMutableArray array];
    NSString *path = url.isFileURL ? url.path : nil, *at = @"";
    for (NSString *part in path.pathComponents) {
        at = at.length ? [at stringByAppendingPathComponent:part] : part;
        if ([part isEqualToString:@"/"]) continue;
        NSPathControlItem *i = [NSPathControlItem new];
        i->_URL = [NSURL fileURLWithPath:at];
        i.title = part;
        [items addObject:i];
    }
    if (!path && url) {
        NSPathControlItem *i = [NSPathControlItem new];
        i->_URL = url;
        i.title = url.absoluteString;
        [items addObject:i];
    }
    _items = items;
    [self invalidateIntrinsicContentSize];
    self.needsDisplay = YES;
}
- (NSArray *)pathItems { return _items ?: @[]; }
- (void)setPathItems:(NSArray<NSPathControlItem *> *)items {
    _items = [items copy];
    self.needsDisplay = YES;
}
- (NSPathControlItem *)clickedPathItem { return _clicked; }
- (NSDictionary *)_bn_attributes {
    return @{NSFontAttributeName : self.font ?: [NSFont systemFontOfSize:[NSFont smallSystemFontSize]],
             NSForegroundColorAttributeName : self.isEnabled ? [NSColor controlTextColor] : [NSColor disabledControlTextColor]};
}
static const CGFloat kBetween = 14;
static NSString *name_of(NSPathControlItem *i) { return i.title ?: i.attributedTitle.string ?: @""; }
/* Where each item goes. With too little room the first ones give way. */
- (NSArray<NSValue *> *)_bn_rects {
    NSMutableArray *out = [NSMutableArray array];
    NSDictionary *attrs = self._bn_attributes;
    CGFloat total = 0, h = self.bounds.size.height;
    NSMutableArray<NSNumber *> *widths = [NSMutableArray array];
    for (NSPathControlItem *i in _items) {
        CGFloat w = ceil([name_of(i) sizeWithAttributes:attrs].width);
        [widths addObject:@(w)];
        total += w + kBetween;
    }
    CGFloat over = total - kBetween + 6 - self.bounds.size.width, x = 3;
    NSUInteger last = _items.count - 1;
    for (NSUInteger k = 0; k < _items.count; k++) {
        CGFloat w = widths[k].doubleValue;
        if (over > 0 && k < last) {
            over -= w + kBetween;
            [out addObject:[NSValue valueWithRect:NSZeroRect]];
            continue;
        }
        [out addObject:[NSValue valueWithRect:NSMakeRect(x, 0, MIN(w, MAX(0, self.bounds.size.width - x - 3)), h)]];
        x += w + kBetween;
    }
    return out;
}
- (NSSize)intrinsicContentSize { return NSMakeSize(NSViewNoIntrinsicMetric, 20); }
- (void)mouseDown:(NSEvent *)event {
    if (!self.isEnabled) return;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    NSArray<NSValue *> *rects = self._bn_rects;
    _clicked = nil;
    for (NSUInteger i = 0; i < rects.count; i++)
        if (NSPointInRect(p, rects[i].rectValue)) _clicked = _items[i];
    SEL action = event.clickCount == 2 && _doubleAction ? _doubleAction : self.action;
    if (_clicked && action) [self sendAction:action to:self.target];
}
- (void)drawRect:(NSRect)dirty {
    if (_backgroundColor) {
        [_backgroundColor setFill];
        NSRectFill(self.bounds);
    }
    NSDictionary *attrs = self._bn_attributes;
    CGFloat h = self.bounds.size.height;
    if (!_items.count) {
        [_placeholderString drawAtPoint:NSMakePoint(3, 2) withAttributes:attrs];
        return;
    }
    NSArray<NSValue *> *rects = self._bn_rects;
    for (NSUInteger i = 0; i < rects.count; i++) {
        NSRect r = rects[i].rectValue;
        if (r.size.width <= 0) continue;
        NSString *s = name_of(_items[i]);
        CGFloat th = [s sizeWithAttributes:attrs].height;
        [s drawInRect:NSMakeRect(r.origin.x, floor((h - th) / 2), r.size.width + 1, th) withAttributes:attrs];
        if (i + 1 == rects.count) continue;
        NSBezierPath *arrow = [NSBezierPath bezierPath];
        CGFloat x = NSMaxX(r) + kBetween / 2 - 1, y = h / 2;
        [arrow moveToPoint:NSMakePoint(x, y - 3)];
        [arrow lineToPoint:NSMakePoint(x + 3, y)];
        [arrow lineToPoint:NSMakePoint(x, y + 3)];
        [[NSColor tertiaryLabelColor] setStroke];
        [arrow stroke];
    }
}
@end
