/* NSSegmentedControl and its cell. */
#import "AppKitControlsPrivate.h"
#import <objc/runtime.h>

@interface BNSegment : NSObject
@property (copy) NSString *label, *toolTip;
@property (strong) NSImage *image;
@property CGFloat width;
@property BOOL selected, enabled;
@property NSInteger tag;
@property (strong) NSMenu *menu;
@property BOOL showsMenuIndicator;
@property NSTextAlignment alignment;
@property NSImageScaling imageScaling;
@end
@implementation BNSegment
@end

@implementation NSSegmentedControl {
    NSMutableArray<BNSegment *> *_segments;
    NSSegmentSwitchTracking _tracking;
    NSSegmentStyle _segmentStyle;
    NSColor *_selectedTint;
    NSSegmentDistribution _distribution;
    BOOL _springLoaded;
}
+ (instancetype)segmentedControlWithLabels:(NSArray<NSString *> *)labels trackingMode:(NSSegmentSwitchTracking)mode
                                    target:(id)target action:(SEL)action {
    NSSegmentedControl *s = [[self alloc] initWithFrame:NSZeroRect];
    s.segmentCount = labels.count;
    for (NSUInteger i = 0; i < labels.count; i++) [s setLabel:labels[i] forSegment:i];
    s.trackingMode = mode;
    s.target = target;
    s.action = action;
    [s sizeToFit];
    return s;
}
+ (instancetype)segmentedControlWithImages:(NSArray<NSImage *> *)images trackingMode:(NSSegmentSwitchTracking)mode
                                    target:(id)target action:(SEL)action {
    NSSegmentedControl *s = [[self alloc] initWithFrame:NSZeroRect];
    s.segmentCount = images.count;
    for (NSUInteger i = 0; i < images.count; i++) [s setImage:images[i] forSegment:i];
    s.trackingMode = mode;
    s.target = target;
    s.action = action;
    [s sizeToFit];
    return s;
}
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    _segments = [NSMutableArray array];
    return self;
}
- (BNSegment *)_seg:(NSInteger)i { return i >= 0 && i < (NSInteger)_segments.count ? _segments[i] : nil; }
- (NSInteger)segmentCount { return _segments.count; }
- (void)setSegmentCount:(NSInteger)n {
    while ((NSInteger)_segments.count < n) {
        BNSegment *s = [BNSegment new];
        s.enabled = YES;
        s.label = @"";
        [_segments addObject:s];
    }
    while ((NSInteger)_segments.count > n) [_segments removeLastObject];
    self.needsDisplay = YES;
}
- (NSSegmentSwitchTracking)trackingMode { return _tracking; }
- (void)setTrackingMode:(NSSegmentSwitchTracking)m { _tracking = m; }
- (NSSegmentStyle)segmentStyle { return _segmentStyle; }
- (void)setSegmentStyle:(NSSegmentStyle)s { _segmentStyle = s; }
- (NSColor *)selectedSegmentBezelColor { return _selectedTint; }
- (void)setSelectedSegmentBezelColor:(NSColor *)c { _selectedTint = c; }
- (void)setLabel:(NSString *)l forSegment:(NSInteger)i { [self _seg:i].label = l; }
- (NSString *)labelForSegment:(NSInteger)i { return [self _seg:i].label; }
- (void)setImage:(NSImage *)img forSegment:(NSInteger)i { [self _seg:i].image = img; }
- (NSImage *)imageForSegment:(NSInteger)i { return [self _seg:i].image; }
- (void)setImageScaling:(NSImageScaling)s forSegment:(NSInteger)i { [self _seg:i].imageScaling = s; }
- (void)setWidth:(CGFloat)w forSegment:(NSInteger)i { [self _seg:i].width = w; }
- (CGFloat)widthForSegment:(NSInteger)i { return [self _seg:i].width; }
- (void)setToolTip:(NSString *)t forSegment:(NSInteger)i { [self _seg:i].toolTip = t; }
- (NSString *)toolTipForSegment:(NSInteger)i { return [self _seg:i].toolTip; }
- (void)setTag:(NSInteger)t forSegment:(NSInteger)i { [self _seg:i].tag = t; }
- (NSInteger)tagForSegment:(NSInteger)i { return [self _seg:i].tag; }
- (NSInteger)selectedTag { return self.selectedSegment >= 0 ? [self tagForSegment:self.selectedSegment] : -1; }
- (void)setMenu:(NSMenu *)m forSegment:(NSInteger)i { [self _seg:i].menu = m; }
- (NSMenu *)menuForSegment:(NSInteger)i { return [self _seg:i].menu; }
- (void)setEnabled:(BOOL)e forSegment:(NSInteger)i { [self _seg:i].enabled = e; }
- (BOOL)isEnabledForSegment:(NSInteger)i { return [self _seg:i].enabled; }
- (void)setSelected:(BOOL)sel forSegment:(NSInteger)i {
    if (sel && _tracking != NSSegmentSwitchTrackingSelectAny)
        for (BNSegment *s in _segments) s.selected = NO;
    [self _seg:i].selected = sel;
    self.needsDisplay = YES;
}
- (BOOL)isSelectedForSegment:(NSInteger)i { return [self _seg:i].selected; }
- (NSInteger)selectedSegment {
    for (NSUInteger i = 0; i < _segments.count; i++)
        if (_segments[i].selected) return i;
    return -1;
}
- (void)setSelectedSegment:(NSInteger)i {
    for (BNSegment *s in _segments) s.selected = NO;
    [self _seg:i].selected = YES;
    self.needsDisplay = YES;
}
- (BOOL)selectSegmentWithTag:(NSInteger)tag {
    for (NSUInteger i = 0; i < _segments.count; i++)
        if (_segments[i].tag == tag) {
            self.selectedSegment = i;
            return YES;
        }
    return NO;
}
- (NSInteger)indexOfSelectedItem { return self.selectedSegment; }
- (BOOL)isFlipped { return YES; }
- (CGFloat)_bn_width:(BNSegment *)s {
    if (s.width > 0) return s.width;
    CGFloat w = s.image ? s.image.size.width : 0;
    if (s.label.length) w += [s.label sizeWithAttributes:@{NSFontAttributeName : self.font}].width + (w ? 4 : 0);
    return w + 16;
}
/* Each segment's laid-out width: its own (or its content's) when the
 * distribution is fit; otherwise the control's width is shared out, equally,
 * in proportion to content, or by giving the extra to segments without a
 * set width. */
- (NSArray<NSNumber *> *)_bn_widths {
    NSUInteger n = _segments.count;
    NSMutableArray<NSNumber *> *out = [NSMutableArray arrayWithCapacity:n];
    CGFloat total = 0, available = self.bounds.size.width - 2;
    NSUInteger flexible = 0;
    for (BNSegment *s in _segments) {
        CGFloat w = [self _bn_width:s];
        total += w;
        if (s.width <= 0) flexible++;
        [out addObject:@(w)];
    }
    if (!n || _distribution == NSSegmentDistributionFit || available <= total) return out;
    for (NSUInteger i = 0; i < n; i++) {
        CGFloat w = out[i].doubleValue;
        switch (_distribution) {
        case NSSegmentDistributionFillEqually: w = available / n; break;
        case NSSegmentDistributionFillProportionally: w = total > 0 ? w * available / total : available / n; break;
        default: if (_segments[i].width <= 0 && flexible) w += (available - total) / flexible; break;
        }
        out[i] = @(w);
    }
    return out;
}
- (NSSize)intrinsicContentSize {
    CGFloat w = 0;
    for (BNSegment *s in _segments) w += [self _bn_width:s];
    return NSMakeSize(w + 2, 22);
}
- (NSSegmentDistribution)segmentDistribution { return _distribution; }
- (void)setSegmentDistribution:(NSSegmentDistribution)d {
    _distribution = d;
    self.needsDisplay = YES;
}
- (BOOL)isSpringLoaded { return _springLoaded; }
- (void)setSpringLoaded:(BOOL)b { _springLoaded = b; }
- (void)setShowsMenuIndicator:(BOOL)b forSegment:(NSInteger)i { [self _seg:i].showsMenuIndicator = b; }
- (BOOL)showsMenuIndicatorForSegment:(NSInteger)i { return [self _seg:i].showsMenuIndicator; }
- (void)setAlignment:(NSTextAlignment)a forSegment:(NSInteger)i { [self _seg:i].alignment = a; }
- (NSTextAlignment)alignmentForSegment:(NSInteger)i { return [self _seg:i].alignment; }
- (NSImageScaling)imageScalingForSegment:(NSInteger)i { return [self _seg:i].imageScaling; }
- (double)doubleValueForSelectedSegment { return 0; }
- (NSSize)fittingSize { return self.intrinsicContentSize; }
- (void)mouseDown:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    CGFloat x = 1;
    NSArray<NSNumber *> *widths = [self _bn_widths];
    for (NSUInteger i = 0; i < _segments.count; i++) {
        CGFloat w = widths[i].doubleValue;
        if (p.x >= x && p.x < x + w && _segments[i].enabled) {
            if (_tracking == NSSegmentSwitchTrackingSelectAny) [self setSelected:!_segments[i].selected forSegment:i];
            else self.selectedSegment = i;
            [self sendAction:self.action to:self.target];
            if (_tracking == NSSegmentSwitchTrackingMomentary) [self setSelected:NO forSegment:i];
            return;
        }
        x += w;
    }
}
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    [NSColor.controlColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:5 yRadius:5] fill];
    CGFloat x = 1;
    NSArray<NSNumber *> *widths = [self _bn_widths];
    NSUInteger index = 0;
    for (BNSegment *s in _segments) {
        CGFloat w = widths[index++].doubleValue;
        NSRect r = NSMakeRect(x, 1, w, b.size.height - 2);
        if (s.selected) {
            [(_selectedTint ?: NSColor.selectedControlColor) setFill];
            [[NSBezierPath bezierPathWithRoundedRect:r xRadius:4 yRadius:4] fill];
        }
        NSDictionary *attrs = @{NSFontAttributeName : self.font,
                                NSForegroundColorAttributeName : s.enabled ? NSColor.controlTextColor
                                                                           : NSColor.disabledControlTextColor};
        NSSize ts = s.label.length ? [s.label sizeWithAttributes:attrs] : NSZeroSize;
        NSSize is = s.image ? s.image.size : NSZeroSize;
        CGFloat cx = NSMidX(r) - (ts.width + is.width + (ts.width && is.width ? 4 : 0)) / 2;
        if (s.image) {
            [s.image _bn_drawTemplateInRect:NSMakeRect(cx, NSMidY(r) - is.height / 2, is.width, is.height)
                                      color:attrs[NSForegroundColorAttributeName]];
            cx += is.width + 4;
        }
        if (ts.width) [s.label drawAtPoint:NSMakePoint(cx, NSMidY(r) - ts.height / 2) withAttributes:attrs];
        x += w;
    }
}
@end

@implementation NSSegmentedCell (BittenSegmentedCell)
static const char kSegBackingKey;
- (NSSegmentedControl *)_bn_segControl {
    if ([self.controlView isKindOfClass:[NSSegmentedControl class]])
        return (NSSegmentedControl *)self.controlView;
    NSSegmentedControl *s = objc_getAssociatedObject(self, &kSegBackingKey);
    if (!s) {
        s = [[NSSegmentedControl alloc] initWithFrame:NSZeroRect];
        objc_setAssociatedObject(self, &kSegBackingKey, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return s;
}
- (NSInteger)segmentCount { return [self _bn_segControl].segmentCount; }
- (void)setSegmentCount:(NSInteger)n { [self _bn_segControl].segmentCount = n; }
- (NSSegmentSwitchTracking)trackingMode { return [self _bn_segControl].trackingMode; }
- (void)setTrackingMode:(NSSegmentSwitchTracking)m { [self _bn_segControl].trackingMode = m; }
- (NSSegmentStyle)segmentStyle { return [self _bn_segControl].segmentStyle; }
- (void)setSegmentStyle:(NSSegmentStyle)s { [self _bn_segControl].segmentStyle = s; }
- (void)setLabel:(NSString *)l forSegment:(NSInteger)i { [[self _bn_segControl] setLabel:l forSegment:i]; }
- (NSString *)labelForSegment:(NSInteger)i { return [[self _bn_segControl] labelForSegment:i]; }
- (void)setImage:(NSImage *)img forSegment:(NSInteger)i { [[self _bn_segControl] setImage:img forSegment:i]; }
- (NSImage *)imageForSegment:(NSInteger)i { return [[self _bn_segControl] imageForSegment:i]; }
- (void)setImageScaling:(NSImageScaling)s forSegment:(NSInteger)i { [[self _bn_segControl] setImageScaling:s forSegment:i]; }
- (NSImageScaling)imageScalingForSegment:(NSInteger)i { return [[self _bn_segControl] imageScalingForSegment:i]; }
- (void)setWidth:(CGFloat)w forSegment:(NSInteger)i { [[self _bn_segControl] setWidth:w forSegment:i]; }
- (CGFloat)widthForSegment:(NSInteger)i { return [[self _bn_segControl] widthForSegment:i]; }
- (void)setToolTip:(NSString *)t forSegment:(NSInteger)i { [[self _bn_segControl] setToolTip:t forSegment:i]; }
- (NSString *)toolTipForSegment:(NSInteger)i { return [[self _bn_segControl] toolTipForSegment:i]; }
- (void)setTag:(NSInteger)t forSegment:(NSInteger)i { [[self _bn_segControl] setTag:t forSegment:i]; }
- (NSInteger)tagForSegment:(NSInteger)i { return [[self _bn_segControl] tagForSegment:i]; }
- (void)setMenu:(NSMenu *)m forSegment:(NSInteger)i { [[self _bn_segControl] setMenu:m forSegment:i]; }
- (NSMenu *)menuForSegment:(NSInteger)i { return [[self _bn_segControl] menuForSegment:i]; }
- (void)setEnabled:(BOOL)e forSegment:(NSInteger)i { [[self _bn_segControl] setEnabled:e forSegment:i]; }
- (BOOL)isEnabledForSegment:(NSInteger)i { return [[self _bn_segControl] isEnabledForSegment:i]; }
- (void)setSelected:(BOOL)sel forSegment:(NSInteger)i { [[self _bn_segControl] setSelected:sel forSegment:i]; }
- (BOOL)isSelectedForSegment:(NSInteger)i { return [[self _bn_segControl] isSelectedForSegment:i]; }
- (NSInteger)selectedSegment { return [self _bn_segControl].selectedSegment; }
- (void)setSelectedSegment:(NSInteger)i { [self _bn_segControl].selectedSegment = i; }
- (BOOL)selectSegmentWithTag:(NSInteger)tag { return [[self _bn_segControl] selectSegmentWithTag:tag]; }
@end
