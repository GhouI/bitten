/* NSScrollView, NSClipView and NSScroller. The clip view's bounds origin
 * is the scroll position; the scroll view tiles the clip view inside its
 * insets and scrolls it with the wheel. Scrollers are overlay style and
 * report the knob position and proportion. */

#import <AppKit/AppKit.h>
#import "AppKitAssociated.h"
#include <math.h>

@interface NSResponder (BittenCoding)
- (void)encodeWithCoder:(NSCoder *)coder;
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
@end

@interface NSTableView (BittenClip)
- (void)_bn_clipChanged:(BOOL)resized;
@end

@implementation NSScroller {
    double _value;
    CGFloat _knobProportion;
    NSScrollerStyle _style;
    NSScrollerKnobStyle _knobStyle;
    NSScrollerPart _hitPart;
}
+ (CGFloat)scrollerWidthForControlSize:(NSControlSize)size scrollerStyle:(NSScrollerStyle)style {
    BOOL small = size == NSControlSizeSmall || size == NSControlSizeMini;
    return style == NSScrollerStyleOverlay ? (small ? 14 : 16) : (small ? 11 : 15);
}
+ (NSScrollerStyle)preferredScrollerStyle { return NSScrollerStyleOverlay; }
+ (BOOL)isCompatibleWithOverlayScrollers { return YES; }
- (double)doubleValue { return _value; }
- (void)setDoubleValue:(double)v {
    _value = v > 1 ? 1 : v > 0 ? v : 0;
    self.needsDisplay = YES;
}
- (float)floatValue { return (float)_value; }
- (void)setFloatValue:(float)v { self.doubleValue = v; }
- (CGFloat)knobProportion { return _knobProportion; }
- (void)setKnobProportion:(CGFloat)p {
    _knobProportion = p > 1 ? 1 : p > 0 ? p : 0;
    self.needsDisplay = YES;
}
- (NSScrollerStyle)scrollerStyle { return _style; }
- (void)setScrollerStyle:(NSScrollerStyle)s {
    _style = s;
    self.needsDisplay = YES;
}
- (NSScrollerKnobStyle)knobStyle { return _knobStyle; }
- (void)setKnobStyle:(NSScrollerKnobStyle)s {
    _knobStyle = s;
    self.needsDisplay = YES;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    [coder encodeDouble:_value forKey:@"NSValue"];
    [coder encodeDouble:_knobProportion forKey:@"NSPercent"];
    [coder encodeInteger:(NSInteger)_style forKey:@"NSScrollerStyle"];
    [coder encodeInteger:(NSInteger)_knobStyle forKey:@"NSScrollerKnobStyle"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    if ([coder containsValueForKey:@"NSValue"]) self.doubleValue = [coder decodeDoubleForKey:@"NSValue"];
    if ([coder containsValueForKey:@"NSPercent"]) _knobProportion = [coder decodeDoubleForKey:@"NSPercent"];
    if ([coder containsValueForKey:@"NSScrollerStyle"])
        _style = (NSScrollerStyle)[coder decodeIntegerForKey:@"NSScrollerStyle"];
    if ([coder containsValueForKey:@"NSScrollerKnobStyle"])
        _knobStyle = (NSScrollerKnobStyle)[coder decodeIntegerForKey:@"NSScrollerKnobStyle"];
    return self;
}
+ (CGFloat)scrollerWidth { return [self scrollerWidthForControlSize:NSControlSizeRegular]; }
+ (CGFloat)scrollerWidthForControlSize:(NSControlSize)size {
    return [self scrollerWidthForControlSize:size scrollerStyle:NSScrollerStyleLegacy];
}
/* The value grows downwards and to the right. */
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)_bn_vertical { return self.bounds.size.height >= self.bounds.size.width; }
- (NSScrollerPart)hitPart { return _hitPart; }
/* Scrollers have had no arrows since OS X 10.7: it is the knob that needs room. */
- (NSUsableScrollerParts)usableParts {
    NSSize s = self.bounds.size;
    return MAX(s.width, s.height) >= 2 * MIN(s.width, s.height) + 4 ? NSAllScrollerParts : NSNoScrollerParts;
}
- (void)checkSpaceForParts { self.needsDisplay = YES; }
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self checkSpaceForParts];
}
- (NSRect)rectForPart:(NSScrollerPart)part {
    NSRect b = self.bounds;
    BOOL vertical = self._bn_vertical;
    CGFloat length = vertical ? b.size.height : b.size.width, knob = MIN(length, MAX(20, length * _knobProportion));
    CGFloat at = (length - knob) * _value, from, to;
    if (part == NSScrollerKnobSlot) return b;
    if (self.usableParts == NSNoScrollerParts) return NSZeroRect;
    switch (part) {
    case NSScrollerKnob: from = at, to = at + knob; break;
    case NSScrollerDecrementPage: from = 0, to = at; break;
    case NSScrollerIncrementPage: from = at + knob, to = length; break;
    default: return NSZeroRect;
    }
    if (to <= from) return NSZeroRect;
    return vertical ? NSMakeRect(0, from, b.size.width, to - from) : NSMakeRect(from, 0, to - from, b.size.height);
}
- (NSScrollerPart)testPart:(NSPoint)point {
    NSPoint p = [self convertPoint:point fromView:nil];
    static const NSScrollerPart parts[] = {NSScrollerKnob, NSScrollerDecrementPage, NSScrollerIncrementPage, NSScrollerKnobSlot};
    for (size_t i = 0; i < sizeof parts / sizeof *parts; i++)
        if (NSMouseInRect(p, [self rectForPart:parts[i]], YES)) return parts[i];
    return NSScrollerNoPart;
}

- (void)drawKnobSlotInRect:(NSRect)rect highlight:(BOOL)highlight {
    [[[NSColor labelColor] colorWithAlphaComponent:0.06] setFill];
    NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
}
- (void)drawKnob {
    NSRect r = [self rectForPart:NSScrollerKnob];
    if (NSIsEmptyRect(r)) return;
    CGFloat across = self._bn_vertical ? r.size.width : r.size.height, side = MAX(2, floor(across / 4));
    r = self._bn_vertical ? NSInsetRect(r, side, 2) : NSInsetRect(r, 2, side);
    CGFloat radius = MIN(r.size.width, r.size.height) / 2;
    NSColor *color = _knobStyle == NSScrollerKnobStyleLight ? NSColor.whiteColor
                     : _knobStyle == NSScrollerKnobStyleDark ? NSColor.blackColor : NSColor.labelColor;
    [[color colorWithAlphaComponent:_hitPart == NSScrollerKnob ? 0.6 : 0.4] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}
- (void)drawRect:(NSRect)dirty {
    if (_style == NSScrollerStyleLegacy) [self drawKnobSlotInRect:[self rectForPart:NSScrollerKnobSlot] highlight:NO];
    if (self.enabled && _knobProportion < 1) [self drawKnob];
}

- (void)_bn_hit:(NSScrollerPart)part {
    _hitPart = part;
    [self sendAction:self.action to:self.target];
}
- (void)trackKnob:(NSEvent *)event {
    BOOL vertical = self._bn_vertical;
    NSRect knob = [self rectForPart:NSScrollerKnob], slot = self.bounds;
    CGFloat room = vertical ? slot.size.height - knob.size.height : slot.size.width - knob.size.width;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    CGFloat held = vertical ? p.y - knob.origin.y : p.x - knob.origin.x;
    _hitPart = NSScrollerKnob;
    self.needsDisplay = YES;
    while (event && event.type != NSEventTypeLeftMouseUp) {
        event = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged untilDate:NSDate.distantFuture
                                      inMode:NSEventTrackingRunLoopMode dequeue:YES];
        p = [self convertPoint:event.locationInWindow fromView:nil];
        double value = room > 0 ? ((vertical ? p.y : p.x) - held) / room : 0, old = _value;
        self.doubleValue = value;
        if (_value != old) [self _bn_hit:NSScrollerKnob];
    }
}
/* A page for the press, and more while the button is held outside the knob. */
- (void)mouseDown:(NSEvent *)event {
    if (!self.enabled) return;
    NSPoint at = event.locationInWindow;
    NSScrollerPart part = [self testPart:at];
    if (part == NSScrollerKnob) [self trackKnob:event];
    NSTimeInterval wait = 0.5;
    while (part == NSScrollerDecrementPage || part == NSScrollerIncrementPage) {
        if ([self testPart:at] == part) [self _bn_hit:part];
        event = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged
                                   untilDate:[NSDate dateWithTimeIntervalSinceNow:wait] inMode:NSEventTrackingRunLoopMode dequeue:YES];
        if (event.type == NSEventTypeLeftMouseUp) break;
        if (event) at = event.locationInWindow;
        wait = 0.1;
    }
    _hitPart = NSScrollerNoPart;
    self.needsDisplay = YES;
}
@end

@implementation NSClipView {
    BOOL _drawsBackground;
    NSColor *_backgroundColor;
    NSEdgeInsets _contentInsets;
    BOOL _autoInsets;
}
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    _drawsBackground = YES;
    _backgroundColor = NSColor.controlBackgroundColor;
    _autoInsets = YES;
    return self;
}
ASSOC_NUMBER(BOOL, copiesOnScroll, setCopiesOnScroll, YES, boolValue)
ASSOC_PROPERTY(NSCursor *, documentCursor, setDocumentCursor, OBJC_ASSOCIATION_RETAIN_NONATOMIC)
- (NSView *)documentView { return self.subviews.firstObject; }
- (void)setDocumentView:(NSView *)v {
    for (NSView *s in [self.subviews copy]) [s removeFromSuperview];
    if (v) [self addSubview:v];
    [self scrollToPoint:NSZeroPoint];
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    [coder encodeBool:_drawsBackground forKey:@"NSDrawsBackground"];
    [coder encodeBool:_autoInsets forKey:@"NSAutomaticallyAdjustsContentInsets"];
    NSView *doc = self.documentView;
    if (doc) [coder encodeObject:doc forKey:@"NSDocView"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    if ([coder containsValueForKey:@"NSDrawsBackground"]) _drawsBackground = [coder decodeBoolForKey:@"NSDrawsBackground"];
    if ([coder containsValueForKey:@"NSAutomaticallyAdjustsContentInsets"])
        _autoInsets = [coder decodeBoolForKey:@"NSAutomaticallyAdjustsContentInsets"];
    id doc = [coder containsValueForKey:@"NSDocView"] ? [coder decodeObjectForKey:@"NSDocView"] : nil;
    if (!doc && [coder containsValueForKey:@"NSDocumentView"]) doc = [coder decodeObjectForKey:@"NSDocumentView"];
    if ([doc isKindOfClass:[NSView class]] && doc != self && doc != self.documentView) self.documentView = doc;
    if ([coder containsValueForKey:@"NSBounds"]) {
        id b = [coder decodeObjectForKey:@"NSBounds"];
        if ([b isKindOfClass:[NSString class]]) self.bounds = NSRectFromString(b);
    }
    if ([coder containsValueForKey:@"NScvFlags"]) _drawsBackground = ([coder decodeIntForKey:@"NScvFlags"] & 0x4) != 0;
    id background = [coder decodeObjectForKey:@"NSBGColor"];
    if ([background isKindOfClass:[NSColor class]]) _backgroundColor = background;
    return self;
}
- (BOOL)isFlipped { return self.documentView ? self.documentView.isFlipped : NO; }
- (BOOL)drawsBackground { return _drawsBackground; }
- (void)setDrawsBackground:(BOOL)b { _drawsBackground = b; }
- (NSColor *)backgroundColor { return _backgroundColor; }
- (void)setBackgroundColor:(NSColor *)c { _backgroundColor = c; }
- (NSEdgeInsets)contentInsets { return _contentInsets; }
- (void)setContentInsets:(NSEdgeInsets)e { _contentInsets = e; }
- (BOOL)automaticallyAdjustsContentInsets { return _autoInsets; }
- (void)setAutomaticallyAdjustsContentInsets:(BOOL)b { _autoInsets = b; }
- (NSRect)documentRect {
    NSView *d = self.documentView;
    if (!d) return self.bounds;
    NSRect r = d.frame;
    NSSize s = self.bounds.size;
    r.size.width = MAX(r.size.width, s.width);
    r.size.height = MAX(r.size.height, s.height);
    return r;
}
- (NSRect)documentVisibleRect {
    NSView *d = self.documentView;
    return d ? [d convertRect:self.bounds fromView:self] : NSZeroRect;
}
/* A table shows the rows in view, and is told when those change. */
- (void)_bn_tellDocument:(BOOL)resized {
    NSView *d = self.documentView;
    if ([d isKindOfClass:[NSTableView class]]) [(NSTableView *)d _bn_clipChanged:resized];
}
/* Keeps the visible area inside the document. */
- (NSRect)constrainBoundsRect:(NSRect)proposed {
    NSRect doc = self.documentRect;
    proposed.origin.x = MAX(NSMinX(doc), MIN(proposed.origin.x, NSMaxX(doc) - proposed.size.width));
    proposed.origin.y = MAX(NSMinY(doc), MIN(proposed.origin.y, NSMaxY(doc) - proposed.size.height));
    return proposed;
}
- (void)scrollToPoint:(NSPoint)p {
    NSRect b = self.bounds;
    b.origin = p;
    b = [self constrainBoundsRect:b];
    if (NSEqualPoints(b.origin, self.bounds.origin)) return;
    self.bounds = b;
    self.needsDisplay = YES;
    if ([self.superview isKindOfClass:[NSScrollView class]]) [(NSScrollView *)self.superview reflectScrolledClipView:self];
    [self _bn_tellDocument:NO];
}
- (void)drawRect:(NSRect)dirty {
    if (!_drawsBackground || !_backgroundColor) return;
    [_backgroundColor setFill];
    NSRectFill(dirty);
}
- (void)setFrame:(NSRect)frame {
    NSSize old = self.frame.size;
    [super setFrame:frame];
    NSRect b = [self constrainBoundsRect:self.bounds];
    if (!NSEqualRects(b, self.bounds)) self.bounds = b;
    if (!NSEqualSizes(old, frame.size)) [self _bn_tellDocument:YES];
}
@end

@implementation NSScrollView {
    NSClipView *_clip;
    NSScroller *_vScroller, *_hScroller;
    NSClipView *_headerClip;            /* a table's header, over the clip view */
    BOOL _hasV, _hasH, _autohides;
    NSBorderType _borderType;
    NSScrollerStyle _style;
    NSScrollerKnobStyle _knobStyle;
    NSEdgeInsets _scrollerInsets;
    NSScrollElasticity _vElastic, _hElastic;
    BOOL _predominant, _allowsMagnification, _scrollsDynamically;
    BOOL _adjusted;                     /* the top inset is the title bar's */
    CGFloat _magnification, _lineScroll, _pageScroll;
}
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    _clip = [[NSClipView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    [self addSubview:_clip];
    _vScroller = [[NSScroller alloc] initWithFrame:NSZeroRect];
    _hScroller = [[NSScroller alloc] initWithFrame:NSZeroRect];
    _style = NSScrollerStyleOverlay;
    _magnification = 1;
    _lineScroll = 10;
    _pageScroll = 10;
    _predominant = YES;
    _scrollsDynamically = YES;
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    if (_clip) [coder encodeObject:_clip forKey:@"NSContentView"];
    if (_vScroller) [coder encodeObject:_vScroller forKey:@"NSVScroller"];
    if (_hScroller) [coder encodeObject:_hScroller forKey:@"NSHScroller"];
    [coder encodeBool:_hasV forKey:@"NSHasVerticalScroller"];
    [coder encodeBool:_hasH forKey:@"NSHasHorizontalScroller"];
    [coder encodeBool:_autohides forKey:@"NSAutohidesScrollers"];
    [coder encodeInteger:(NSInteger)_borderType forKey:@"NSBorderType"];
    [coder encodeInteger:(NSInteger)_style forKey:@"NSScrollerStyle"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    if ([coder containsValueForKey:@"NSHasVerticalScroller"]) _hasV = [coder decodeBoolForKey:@"NSHasVerticalScroller"];
    if ([coder containsValueForKey:@"NSHasHorizontalScroller"]) _hasH = [coder decodeBoolForKey:@"NSHasHorizontalScroller"];
    if ([coder containsValueForKey:@"NSAutohidesScrollers"]) _autohides = [coder decodeBoolForKey:@"NSAutohidesScrollers"];
    if ([coder containsValueForKey:@"NSsFlags"]) {
        int flags = [coder decodeIntForKey:@"NSsFlags"];
        _borderType = (NSBorderType)(flags & 0x3);
        _hasV = (flags & 0x10) != 0;
        _hasH = (flags & 0x20) != 0;
        _autohides = (flags & 0x200) != 0;
    }
    if ([coder containsValueForKey:@"NSBorderType"])
        _borderType = (NSBorderType)[coder decodeIntegerForKey:@"NSBorderType"];
    if ([coder containsValueForKey:@"NSScrollerStyle"])
        self.scrollerStyle = (NSScrollerStyle)[coder decodeIntegerForKey:@"NSScrollerStyle"];
    id vs = [coder containsValueForKey:@"NSVScroller"] ? [coder decodeObjectForKey:@"NSVScroller"] : nil;
    if ([vs isKindOfClass:[NSScroller class]]) _vScroller = vs;
    id hs = [coder containsValueForKey:@"NSHScroller"] ? [coder decodeObjectForKey:@"NSHScroller"] : nil;
    if ([hs isKindOfClass:[NSScroller class]]) _hScroller = hs;
    id cv = [coder containsValueForKey:@"NSContentView"] ? [coder decodeObjectForKey:@"NSContentView"] : nil;
    if ([cv isKindOfClass:[NSClipView class]]) {
        self.contentView = cv;
    } else {
        for (NSView *sub in [self.subviews copy]) {
            if ([sub isKindOfClass:[NSClipView class]] && sub != _clip) {
                self.contentView = (NSClipView *)sub;
                break;
            }
        }
    }
    id doc = [coder containsValueForKey:@"NSDocumentView"] ? [coder decodeObjectForKey:@"NSDocumentView"] : nil;
    if (!doc && [coder containsValueForKey:@"NSDocView"]) doc = [coder decodeObjectForKey:@"NSDocView"];
    if ([doc isKindOfClass:[NSView class]] && doc != self) self.documentView = doc;
    /* (the header's clip view and the corner view are the table's to place) */
    for (NSView *sub in [self.subviews copy])
        if (sub != _clip && sub != _vScroller && sub != _hScroller &&
            ([sub isKindOfClass:[NSClipView class]] || [sub isKindOfClass:[NSScroller class]]))
            [sub removeFromSuperview];
    [self tile];
    return self;
}
- (NSClipView *)contentView { return _clip; }
- (void)setContentView:(NSClipView *)clip {
    NSView *doc = _clip.documentView;
    [_clip removeFromSuperview];
    _clip = clip;
    if (clip) {
        clip.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [self addSubview:clip];
        if (!clip.documentView && doc) clip.documentView = doc;
    }
    [self tile];
}
- (NSView *)documentView { return _clip.documentView; }
- (void)setDocumentView:(NSView *)v {
    _clip.documentView = v;
    [self tile];
}
- (NSSize)contentSize { return _clip.frame.size; }
- (NSRect)documentVisibleRect { return _clip.documentVisibleRect; }
- (NSEdgeInsets)contentInsets { return _clip.contentInsets; }
- (void)setContentInsets:(NSEdgeInsets)e {
    _clip.contentInsets = e;
    [self tile];
}
- (BOOL)automaticallyAdjustsContentInsets { return _clip.automaticallyAdjustsContentInsets; }
- (void)setAutomaticallyAdjustsContentInsets:(BOOL)b { _clip.automaticallyAdjustsContentInsets = b; }
- (NSEdgeInsets)scrollerInsets { return _scrollerInsets; }
- (void)setScrollerInsets:(NSEdgeInsets)e { _scrollerInsets = e; }
- (BOOL)drawsBackground { return _clip.drawsBackground; }
- (void)setDrawsBackground:(BOOL)b { _clip.drawsBackground = b; }
- (NSColor *)backgroundColor { return _clip.backgroundColor; }
- (void)setBackgroundColor:(NSColor *)c { _clip.backgroundColor = c; }
- (NSBorderType)borderType { return _borderType; }
- (void)setBorderType:(NSBorderType)t {
    _borderType = t;
    [self tile];
}
- (BOOL)hasVerticalScroller { return _hasV; }
- (void)setHasVerticalScroller:(BOOL)b { _hasV = b; }
- (BOOL)hasHorizontalScroller { return _hasH; }
- (void)setHasHorizontalScroller:(BOOL)b { _hasH = b; }
- (NSScroller *)verticalScroller { return _hasV ? _vScroller : nil; }
- (void)setVerticalScroller:(NSScroller *)s { _vScroller = s; }
- (NSScroller *)horizontalScroller { return _hasH ? _hScroller : nil; }
- (void)setHorizontalScroller:(NSScroller *)s { _hScroller = s; }
- (BOOL)autohidesScrollers { return _autohides; }
- (void)setAutohidesScrollers:(BOOL)b { _autohides = b; }
- (NSScrollerStyle)scrollerStyle { return _style; }
- (void)setScrollerStyle:(NSScrollerStyle)s {
    _style = s;
    _vScroller.scrollerStyle = s;
    _hScroller.scrollerStyle = s;
    [self tile];
}
- (NSScrollerKnobStyle)scrollerKnobStyle { return _knobStyle; }
- (void)setScrollerKnobStyle:(NSScrollerKnobStyle)s {
    _knobStyle = s;
    _vScroller.knobStyle = s;
    _hScroller.knobStyle = s;
}
- (BOOL)scrollsDynamically { return _scrollsDynamically; }
- (void)setScrollsDynamically:(BOOL)b { _scrollsDynamically = b; }
- (CGFloat)pageScroll { return _pageScroll; }
- (void)setPageScroll:(CGFloat)p { _pageScroll = p; }
- (CGFloat)verticalPageScroll { return _pageScroll; }
- (void)setVerticalPageScroll:(CGFloat)p { _pageScroll = p; }
- (CGFloat)horizontalPageScroll { return _pageScroll; }
- (void)setHorizontalPageScroll:(CGFloat)p { _pageScroll = p; }
- (NSScrollElasticity)verticalScrollElasticity { return _vElastic; }
- (void)setVerticalScrollElasticity:(NSScrollElasticity)e { _vElastic = e; }
- (NSScrollElasticity)horizontalScrollElasticity { return _hElastic; }
- (void)setHorizontalScrollElasticity:(NSScrollElasticity)e { _hElastic = e; }
- (BOOL)usesPredominantAxisScrolling { return _predominant; }
- (void)setUsesPredominantAxisScrolling:(BOOL)b { _predominant = b; }
- (BOOL)allowsMagnification { return _allowsMagnification; }
- (void)setAllowsMagnification:(BOOL)b { _allowsMagnification = b; }
- (CGFloat)magnification { return _magnification; }
- (void)setMagnification:(CGFloat)m { _magnification = m; }
- (CGFloat)lineScroll { return _lineScroll; }
- (void)setLineScroll:(CGFloat)l { _lineScroll = l; }
- (CGFloat)verticalLineScroll { return _lineScroll; }
- (void)setVerticalLineScroll:(CGFloat)l { _lineScroll = l; }
- (CGFloat)horizontalLineScroll { return _lineScroll; }
- (void)setHorizontalLineScroll:(CGFloat)l { _lineScroll = l; }
- (BOOL)isFlipped { return NO; }
- (void)flashScrollers {}
/* In a window whose content goes on under the title bar, a scroll view that
 * reaches up there keeps its content below the bar. */
- (CGFloat)_bn_underTitleBar {
    NSWindow *w = self.window;
    const NSWindowStyleMask both = NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView;
    if ((w.styleMask & both) != both || !self.superview) return 0;
    NSRect here = [self convertRect:self.bounds toView:nil];
    return MIN(here.size.height, MAX(0, NSMaxY(here) - (w.frame.size.height - 28)));
}
- (void)_bn_adjustInsets {
    if (!_clip.automaticallyAdjustsContentInsets) return;
    NSEdgeInsets e = _clip.contentInsets;
    CGFloat top = self._bn_underTitleBar;
    if (e.top == top || (!top && !_adjusted)) return;
    _adjusted = top > 0;
    e.top = top;
    _clip.contentInsets = e;
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self tile];
}
- (void)layout {
    [super layout];
    CGFloat top = _clip.contentInsets.top;
    [self _bn_adjustInsets];
    if (_clip.contentInsets.top != top) [self tile];
}
- (void)tile {
    [self _bn_adjustInsets];
    NSRect b = self.bounds;
    CGFloat border = _borderType == NSNoBorder ? 0 : 1;
    NSEdgeInsets e = _clip.contentInsets;
    /* overlay scrollers take no room */
    CGFloat sw = _style == NSScrollerStyleOverlay ? 0 : [NSScroller scrollerWidthForControlSize:NSControlSizeRegular scrollerStyle:_style];
    NSRect r = NSMakeRect(border + e.left, border + e.bottom + (_hasH ? sw : 0),
                          b.size.width - 2 * border - e.left - e.right - (_hasV ? sw : 0),
                          b.size.height - 2 * border - e.top - e.bottom - (_hasH ? sw : 0));
    r.size.width = MAX(0, r.size.width);
    r.size.height = MAX(0, r.size.height);
    NSView *doc = _clip.documentView, *header = [doc isKindOfClass:[NSTableView class]] ? ((NSTableView *)doc).headerView : nil;
    CGFloat headerHeight = MIN(header.frame.size.height, r.size.height);
    if (header && headerHeight > 0) {
        if (!_headerClip) {
            _headerClip = [[NSClipView alloc] initWithFrame:NSZeroRect];
            _headerClip.drawsBackground = NO;
        }
        if (_headerClip.documentView != header) _headerClip.documentView = header;
        if (_headerClip.superview != self) [self addSubview:_headerClip];
        r.size.height -= headerHeight;
        _headerClip.frame = NSMakeRect(r.origin.x, NSMaxY(r), r.size.width, headerHeight);
    } else {
        [_headerClip removeFromSuperview];
        _headerClip = nil;
    }
    _clip.frame = r;
    [self reflectScrolledClipView:_clip];
}
- (void)setFrame:(NSRect)frame {
    [super setFrame:frame];
    [self tile];
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self tile];
}
- (void)reflectScrolledClipView:(NSClipView *)clip {
    if (clip != _clip) return;
    [_headerClip scrollToPoint:NSMakePoint(clip.bounds.origin.x, 0)];
    NSRect doc = clip.documentRect, vis = clip.bounds;
    CGFloat dh = doc.size.height - vis.size.height, dw = doc.size.width - vis.size.width;
    _vScroller.knobProportion = doc.size.height > 0 ? MIN(1, vis.size.height / doc.size.height) : 1;
    _hScroller.knobProportion = doc.size.width > 0 ? MIN(1, vis.size.width / doc.size.width) : 1;
    double v = dh > 0 ? (vis.origin.y - doc.origin.y) / dh : 0;
    _vScroller.doubleValue = clip.isFlipped ? v : 1 - v;
    _hScroller.doubleValue = dw > 0 ? (vis.origin.x - doc.origin.x) / dw : 0;
}
- (void)scrollWheel:(NSEvent *)event {
    CGFloat dx = event.scrollingDeltaX, dy = event.scrollingDeltaY;
    if (!event.hasPreciseScrollingDeltas) {
        dx *= _lineScroll;
        dy *= _lineScroll;
    }
    if (_predominant) {
        if (fabs(dx) > fabs(dy)) dy = 0;
        else dx = 0;
    }
    if (!_hasH && !_hasV && self.documentView.frame.size.height <= _clip.bounds.size.height &&
        self.documentView.frame.size.width <= _clip.bounds.size.width) {
        [super scrollWheel:event];
        return;
    }
    NSPoint o = _clip.bounds.origin;
    /* Positive deltaY scrolls content down, revealing what is above. */
    o.x -= dx;
    o.y += _clip.isFlipped ? -dy : dy;
    [[NSNotificationCenter defaultCenter] postNotificationName:NSScrollViewWillStartLiveScrollNotification object:self];
    [_clip scrollToPoint:o];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSScrollViewDidLiveScrollNotification object:self];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSScrollViewDidEndLiveScrollNotification object:self];
}
- (void)drawRect:(NSRect)dirty {
    if (_borderType == NSNoBorder) return;
    [NSColor.separatorColor setFill];
    NSFrameRect(self.bounds);
}
static NSSize scroll_extra(Class h, Class v, NSUInteger border, NSControlSize size, NSScrollerStyle style) {
    CGFloat edge = border == 0 ? 0 : 2;
    return NSMakeSize(edge + (v ? [v scrollerWidthForControlSize:size scrollerStyle:style] : 0),
                      edge + (h ? [h scrollerWidthForControlSize:size scrollerStyle:style] : 0));
}
+ (NSSize)frameSizeForContentSize:(NSSize)s horizontalScrollerClass:(Class)h verticalScrollerClass:(Class)v
                       borderType:(NSBorderType)border controlSize:(NSControlSize)size scrollerStyle:(NSScrollerStyle)style {
    NSSize e = scroll_extra(h, v, border, size, style);
    return NSMakeSize(s.width + e.width, s.height + e.height);
}
+ (NSSize)contentSizeForFrameSize:(NSSize)s horizontalScrollerClass:(Class)h verticalScrollerClass:(Class)v
                       borderType:(NSBorderType)border controlSize:(NSControlSize)size scrollerStyle:(NSScrollerStyle)style {
    NSSize e = scroll_extra(h, v, border, size, style);
    return NSMakeSize(MAX(0, s.width - e.width), MAX(0, s.height - e.height));
}
+ (NSSize)frameSizeForContentSize:(NSSize)s hasHorizontalScroller:(BOOL)h hasVerticalScroller:(BOOL)v
                       borderType:(NSBorderType)border {
    return [self frameSizeForContentSize:s horizontalScrollerClass:h ? [NSScroller class] : Nil
                   verticalScrollerClass:v ? [NSScroller class] : Nil borderType:border
                             controlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy];
}
+ (NSSize)contentSizeForFrameSize:(NSSize)s hasHorizontalScroller:(BOOL)h hasVerticalScroller:(BOOL)v
                       borderType:(NSBorderType)border {
    return [self contentSizeForFrameSize:s horizontalScrollerClass:h ? [NSScroller class] : Nil
                   verticalScrollerClass:v ? [NSScroller class] : Nil borderType:border
                             controlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy];
}
@end

@implementation NSView (BittenScrolling)
static NSClipView *enclosing_clip(NSView *v) {
    for (NSView *s = v.superview; s; s = s.superview)
        if ([s isKindOfClass:[NSClipView class]]) return (NSClipView *)s;
    return nil;
}
- (void)scrollPoint:(NSPoint)p {
    NSClipView *clip = enclosing_clip(self);
    if (clip) [clip scrollToPoint:[self convertPoint:p toView:clip]];
}
- (BOOL)scrollRectToVisible:(NSRect)rect {
    NSClipView *clip = enclosing_clip(self);
    if (!clip) return NO;
    NSRect r = [self convertRect:rect toView:clip], b = clip.bounds;
    NSPoint o = b.origin;
    if (NSMinX(r) < NSMinX(b)) o.x = NSMinX(r);
    else if (NSMaxX(r) > NSMaxX(b)) o.x = NSMaxX(r) - b.size.width;
    if (NSMinY(r) < NSMinY(b)) o.y = NSMinY(r);
    else if (NSMaxY(r) > NSMaxY(b)) o.y = NSMaxY(r) - b.size.height;
    if (NSEqualPoints(o, b.origin)) return NO;
    [clip scrollToPoint:o];
    return YES;
}
@end
