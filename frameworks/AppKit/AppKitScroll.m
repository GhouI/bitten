/* NSScrollView and NSClipView. The clip view's bounds origin is the scroll
 * position; the scroll view tiles the clip view and the scrollers
 * (AppKitScroller.m) inside its insets, and scrolls with the wheel, the
 * scrollers and the keyboard. */

#import <AppKit/AppKit.h>
#import "AppKitAssociated.h"
#import "AppKitScrollPrivate.h"
#include <math.h>

@interface NSResponder (BittenCoding)
- (void)encodeWithCoder:(NSCoder *)coder;
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
@end

@interface NSTableView (BittenClip)
- (void)_bn_clipChanged:(BOOL)resized;
@end

@implementation NSClipView {
    BOOL _drawsBackground;
    NSColor *_backgroundColor;
    NSEdgeInsets _contentInsets;
    BOOL _autoInsets, _measuring;
}
- (void)_bn_measureDocument:(BOOL)measuring { _measuring = measuring; }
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
/* A document of another size may no longer reach where the view is, and the
 * scrollers follow it. */
- (void)_bn_subviewFrameChanged:(NSView *)view {
    if (_measuring || view != self.documentView) return;
    NSRect b = [self constrainBoundsRect:self.bounds];
    if (!NSEqualPoints(b.origin, self.bounds.origin)) [self scrollToPoint:b.origin];
    else if ([self.superview isKindOfClass:[NSScrollView class]]) [(NSScrollView *)self.superview reflectScrolledClipView:self];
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
    NSView *_corner;                    /* a table's, between its header and the scroller */
    BOOL _hasV, _hasH, _autohides;
    BOOL _showsV, _showsH;              /* there is a scroller there now */
    BOOL _crosses;                      /* overlay scrollers that would meet in the corner */
    BOOL _tiling, _presented, _held;
    NSBorderType _borderType;
    NSScrollerStyle _asked, _style;     /* the style wanted, and the one the scrollers can do */
    NSScrollerKnobStyle _knobStyle;
    NSEdgeInsets _scrollerInsets;
    NSScrollElasticity _vElastic, _hElastic;
    BOOL _predominant, _allowsMagnification, _scrollsDynamically;
    BOOL _adjusted;                     /* the top inset is the title bar's */
    CGFloat _magnification, _vLine, _hLine, _vPage, _hPage;
}
static NSHashTable<NSScrollView *> *scroll_views;
NSArray<NSScrollView *> *bn_scroll_views(void) {
    @synchronized([NSScrollView class]) { return scroll_views.allObjects ?: @[]; }
}
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    _clip = [[NSClipView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    [self addSubview:_clip];
    _asked = _style = NSScroller.preferredScrollerStyle;
    @synchronized([NSScrollView class]) {
        if (!scroll_views) scroll_views = [NSHashTable weakObjectsHashTable];
        [scroll_views addObject:self];
    }
    _magnification = 1;
    _vLine = _hLine = _vPage = _hPage = 10;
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
    if ([vs isKindOfClass:[NSScroller class]]) [self _bn_adopt:vs vertical:YES];
    else if (_hasV) self.hasVerticalScroller = YES;
    id hs = [coder containsValueForKey:@"NSHScroller"] ? [coder decodeObjectForKey:@"NSHScroller"] : nil;
    if ([hs isKindOfClass:[NSScroller class]]) [self _bn_adopt:hs vertical:NO];
    else if (_hasH) self.hasHorizontalScroller = YES;
    _vScroller.hidden = _hScroller.hidden = NO; /* as they were when archived; now it is for this view to say */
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
        [self addSubview:clip positioned:NSWindowBelow relativeTo:nil];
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
- (void)setScrollerInsets:(NSEdgeInsets)e {
    _scrollerInsets = e;
    [self tile];
}
- (BOOL)drawsBackground { return _clip.drawsBackground; }
- (void)setDrawsBackground:(BOOL)b { _clip.drawsBackground = b; }
- (NSColor *)backgroundColor { return _clip.backgroundColor; }
- (void)setBackgroundColor:(NSColor *)c { _clip.backgroundColor = c; }
- (NSBorderType)borderType { return _borderType; }
- (void)setBorderType:(NSBorderType)t {
    _borderType = t;
    [self tile];
}
/* A scroller is made when it is first wanted, or is the program's own. */
- (void)_bn_adopt:(NSScroller *)s vertical:(BOOL)vertical {
    NSScroller *old = vertical ? _vScroller : _hScroller;
    if (old != s) [old removeFromSuperview];
    if (vertical) _vScroller = s;
    else _hScroller = s;
    s.target = self;
    s.action = @selector(_bn_scrolled:);
    s.autoresizingMask = NSViewNotSizable;
    [_vScroller _bn_fadeWith:_hScroller];
    [_hScroller _bn_fadeWith:_vScroller];
    [self _bn_takeStyle:_asked];
}
static NSScroller *new_scroller(BOOL vertical) {
    return [[NSScroller alloc] initWithFrame:vertical ? NSMakeRect(0, 0, 15, 100) : NSMakeRect(0, 0, 100, 15)];
}
- (BOOL)hasVerticalScroller { return _hasV; }
- (void)setHasVerticalScroller:(BOOL)b {
    _hasV = b;
    if (b && !_vScroller) [self _bn_adopt:new_scroller(YES) vertical:YES];
    else [self _bn_takeStyle:_asked];
}
- (BOOL)hasHorizontalScroller { return _hasH; }
- (void)setHasHorizontalScroller:(BOOL)b {
    _hasH = b;
    if (b && !_hScroller) [self _bn_adopt:new_scroller(NO) vertical:NO];
    else [self _bn_takeStyle:_asked];
}
- (NSScroller *)verticalScroller { return _vScroller; }
- (void)setVerticalScroller:(NSScroller *)s { [self _bn_adopt:s vertical:YES]; }
- (NSScroller *)horizontalScroller { return _hScroller; }
- (void)setHorizontalScroller:(NSScroller *)s { [self _bn_adopt:s vertical:NO]; }
- (BOOL)autohidesScrollers { return _autohides; }
- (void)setAutohidesScrollers:(BOOL)b {
    _autohides = b;
    [self tile];
}
- (NSScrollerStyle)scrollerStyle { return _style; }
- (void)setScrollerStyle:(NSScrollerStyle)s { [self _bn_takeStyle:s]; }
/* A scroller that is not made for overlaying keeps its room. */
static BOOL overlays(BOOL has, NSScroller *s) { return !has || !s || [[s class] isCompatibleWithOverlayScrollers]; }
- (void)_bn_takeStyle:(NSScrollerStyle)s {
    _asked = s;
    _style = s == NSScrollerStyleOverlay && overlays(_hasV, _vScroller) && overlays(_hasH, _hScroller) ? s : NSScrollerStyleLegacy;
    _vScroller.scrollerStyle = _hScroller.scrollerStyle = _style;
    _vScroller.knobStyle = _hScroller.knobStyle = _knobStyle;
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
- (CGFloat)pageScroll { return _vPage; }
- (void)setPageScroll:(CGFloat)p { _vPage = _hPage = p; }
- (CGFloat)verticalPageScroll { return _vPage; }
- (void)setVerticalPageScroll:(CGFloat)p { _vPage = p; }
- (CGFloat)horizontalPageScroll { return _hPage; }
- (void)setHorizontalPageScroll:(CGFloat)p { _hPage = p; }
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
- (CGFloat)lineScroll { return _vLine; }
- (void)setLineScroll:(CGFloat)l { _vLine = _hLine = l; }
- (CGFloat)verticalLineScroll { return _vLine; }
- (void)setVerticalLineScroll:(CGFloat)l { _vLine = l; }
- (CGFloat)horizontalLineScroll { return _hLine; }
- (void)setHorizontalLineScroll:(CGFloat)l { _hLine = l; }
- (BOOL)isFlipped { return NO; }
- (void)flashScrollers {
    if (_showsV) [_vScroller _bn_reveal];
    if (_showsH) [_hScroller _bn_reveal];
}
/* A scroll view shows its overlay scrollers for a moment when it is first seen,
 * to say that there is more. */
- (void)viewWillDraw {
    [super viewWillDraw];
    if (_presented || !self.window.isVisible) return;
    _presented = YES;
    [self flashScrollers];
}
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
    _presented = NO;
    [self tile];
}
- (void)layout {
    [super layout];
    CGFloat top = _clip.contentInsets.top;
    [self _bn_adjustInsets];
    if (_clip.contentInsets.top != top) [self tile];
}
static CGFloat width_of(NSScroller *s) {
    return [[s class] scrollerWidthForControlSize:s.controlSize scrollerStyle:s.scrollerStyle];
}
- (NSRect)_bn_room {
    CGFloat border = _borderType == NSNoBorder ? 0 : 1;
    NSEdgeInsets e = _clip.contentInsets;
    NSSize b = self.bounds.size;
    return NSMakeRect(border + e.left, border + e.bottom, MAX(0, b.width - 2 * border - e.left - e.right),
                      MAX(0, b.height - 2 * border - e.top - e.bottom));
}
- (NSView *)_bn_header {
    NSView *doc = _clip.documentView, *header = [doc isKindOfClass:[NSTableView class]] ? ((NSTableView *)doc).headerView : nil;
    return header.frame.size.height > 0 ? header : nil;
}
/* Which scrollers there are. A legacy one that hides itself is there when the
 * document is larger than the room, some of which the other may take. */
- (void)_bn_wantsVertical:(BOOL *)v horizontal:(BOOL *)h {
    *v = _hasV && _vScroller;
    *h = _hasH && _hScroller;
    if (!_autohides || _style == NSScrollerStyleOverlay) return;
    NSSize need = [_clip.documentView _bn_neededSize], room = self._bn_room.size;
    room.height -= self._bn_header.frame.size.height;
    CGFloat w = *v ? width_of(_vScroller) : 0, t = *h ? width_of(_hScroller) : 0;
    BOOL tall = need.height > room.height + 0.01, wide = need.width > room.width + 0.01;
    if (tall && *v) wide = need.width > room.width - w + 0.01;
    if (wide && *h) tall = need.height > room.height - t + 0.01;
    if (tall && *v) wide = need.width > room.width - w + 0.01;
    *v = *v && tall;
    *h = *h && wide;
}
- (BOOL)_bn_scrollersCross {
    NSSize doc = _clip.documentRect.size, vis = _clip.bounds.size;
    return _style == NSScrollerStyleOverlay && _showsV && _showsH && doc.height > vis.height && doc.width > vis.width;
}
- (void)_bn_place:(NSView *)view shown:(BOOL)shown frame:(NSRect)frame {
    if (!shown) {
        if (view.superview == self) [view removeFromSuperview];
        return;
    }
    if (view.superview != self) [self addSubview:view];
    view.frame = frame;
}
- (void)_bn_tileParts {
    BOOL legacy = _style == NSScrollerStyleLegacy;
    BOOL left = self.userInterfaceLayoutDirection == NSUserInterfaceLayoutDirectionRightToLeft;
    CGFloat w = _showsV ? width_of(_vScroller) : 0, t = _showsH ? width_of(_hScroller) : 0;
    NSRect room = self._bn_room, r = room;
    if (legacy) {
        r.size.width = MAX(0, r.size.width - w);
        r.size.height = MAX(0, r.size.height - t);
        if (left) r.origin.x += w;
        r.origin.y += t;
    }
    NSView *header = self._bn_header;
    CGFloat headerHeight = MIN(header.frame.size.height, r.size.height);
    if (header && headerHeight > 0) {
        if (!_headerClip) {
            _headerClip = [[NSClipView alloc] initWithFrame:NSZeroRect];
            _headerClip.drawsBackground = NO;
        }
        if (_headerClip.documentView != header) _headerClip.documentView = header;
        if (_headerClip.superview != self) [self addSubview:_headerClip positioned:NSWindowAbove relativeTo:_clip];
        r.size.height -= headerHeight;
        _headerClip.frame = NSMakeRect(r.origin.x, NSMaxY(r), r.size.width, headerHeight);
    } else {
        [_headerClip removeFromSuperview];
        _headerClip = nil;
    }
    _clip.frame = r;
    /* Beside the content or over its edge, with a corner between the two. */
    CGFloat x = left ? NSMinX(room) : NSMaxX(room) - w;
    NSEdgeInsets e = _scrollerInsets;
    CGFloat corner = _crosses = self._bn_scrollersCross;
    NSRect v = NSMakeRect(x + (left ? e.left : -e.right), r.origin.y + corner * t + e.bottom, w,
                          MAX(0, r.size.height - corner * t - e.top - e.bottom));
    NSRect h = NSMakeRect(r.origin.x + (left ? corner * w : 0) + e.left, room.origin.y + e.bottom,
                          MAX(0, r.size.width - corner * w - e.left - e.right), t);
    _vScroller.userInterfaceLayoutDirection = self.userInterfaceLayoutDirection;
    [self _bn_place:_vScroller shown:_showsV frame:v];
    [self _bn_place:_hScroller shown:_showsH frame:h];
    NSView *doc = _clip.documentView, *between = header ? ((NSTableView *)doc).cornerView : nil;
    if (_corner != between) [self _bn_place:_corner shown:NO frame:NSZeroRect];
    _corner = between;
    [self _bn_place:between shown:legacy && _showsV frame:NSMakeRect(x, NSMaxY(r), w, headerHeight)];
}
/* A document may take another size in the room it gets (text wraps again), so
 * this looks once more. A scroller that came does not go in the same round:
 * a document that fits only without it would have it come and go for ever. */
- (void)tile {
    if (_tiling) return;
    _tiling = YES;
    [self _bn_adjustInsets];
    [self _bn_wantsVertical:&_showsV horizontal:&_showsH];
    [self _bn_tileParts];
    for (int i = 0; i < 2; i++) {
        BOOL v, h;
        [self _bn_wantsVertical:&v horizontal:&h];
        if ((!v || _showsV) && (!h || _showsH)) break;
        _showsV |= v;
        _showsH |= h;
        [self _bn_tileParts];
    }
    [self reflectScrolledClipView:_clip];
    _tiling = NO;
    if (_borderType != NSNoBorder || (_showsV && _showsH)) self.needsDisplay = YES;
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
    BOOL v, h;
    [self _bn_wantsVertical:&v horizontal:&h];
    if (!_tiling && (v != _showsV || h != _showsH || _crosses != self._bn_scrollersCross)) {
        [self tile];
        return;
    }
    [_headerClip scrollToPoint:NSMakePoint(clip.bounds.origin.x, 0)];
    NSRect doc = clip.documentRect, vis = clip.bounds;
    CGFloat dh = doc.size.height - vis.size.height, dw = doc.size.width - vis.size.width;
    _vScroller.knobProportion = doc.size.height > 0 ? MIN(1, vis.size.height / doc.size.height) : 1;
    _hScroller.knobProportion = doc.size.width > 0 ? MIN(1, vis.size.width / doc.size.width) : 1;
    _vScroller.enabled = dh > 0;
    _hScroller.enabled = dw > 0;
    double at = dh > 0 ? (vis.origin.y - doc.origin.y) / dh : 0;
    _vScroller.doubleValue = dh > 0 && !clip.isFlipped ? 1 - at : at;
    _hScroller.doubleValue = dw > 0 ? (vis.origin.x - doc.origin.x) / dw : 0;
}

/* ---- the user scrolls ---- */

- (void)_bn_tell:(NSNotificationName)name { [NSNotificationCenter.defaultCenter postNotificationName:name object:self]; }
- (void)_bn_scrollByUser:(NSPoint)to {
    if (!_held) [self _bn_tell:NSScrollViewWillStartLiveScrollNotification];
    [_clip scrollToPoint:to];
    [self flashScrollers];
    [self _bn_tell:NSScrollViewDidLiveScrollNotification];
    if (!_held) [self _bn_tell:NSScrollViewDidEndLiveScrollNotification];
}
- (void)_bn_scrollTo:(NSScroller *)s {
    NSRect vis = _clip.bounds, doc = _clip.documentRect;
    NSPoint to = vis.origin;
    if (s == _vScroller) {
        double v = _clip.isFlipped ? s.doubleValue : 1 - s.doubleValue;
        to.y = doc.origin.y + v * (doc.size.height - vis.size.height);
    } else {
        to.x = doc.origin.x + s.doubleValue * (doc.size.width - vis.size.width);
    }
    [self _bn_scrollByUser:to];
}
- (void)_bn_knobHeld:(BOOL)held {
    if (held) [self _bn_tell:NSScrollViewWillStartLiveScrollNotification];
    _held = held;
    if (held) return;
    if (!_scrollsDynamically) {
        _held = YES;
        [self _bn_scrollTo:_vScroller.hitPart == NSScrollerKnob ? _vScroller : _hScroller];
        _held = NO;
    }
    [self _bn_tell:NSScrollViewDidEndLiveScrollNotification];
}
/* What a page moves by: all that shows, but for what is kept in sight. */
- (void)_bn_scrollVertically:(BOOL)vertical by:(int)pages lines:(int)lines {
    NSRect vis = _clip.bounds;
    CGFloat shown = vertical ? vis.size.height : vis.size.width, line = vertical ? _vLine : _hLine;
    CGFloat by = pages * MAX(MIN(line, shown), shown - (vertical ? _vPage : _hPage)) + lines * line;
    if (vertical) vis.origin.y += _clip.isFlipped ? by : -by;
    else vis.origin.x += by;
    [self _bn_scrollByUser:vis.origin];
}
/* A scroller's action. */
- (void)_bn_scrolled:(NSScroller *)s {
    BOOL vertical = s == _vScroller;
    switch (s.hitPart) {
    case NSScrollerDecrementPage: [self _bn_scrollVertically:vertical by:-1 lines:0]; break;
    case NSScrollerIncrementPage: [self _bn_scrollVertically:vertical by:1 lines:0]; break;
    case NSScrollerDecrementLine: [self _bn_scrollVertically:vertical by:0 lines:-1]; break;
    case NSScrollerIncrementLine: [self _bn_scrollVertically:vertical by:0 lines:1]; break;
    default:
        if (!_held || _scrollsDynamically) [self _bn_scrollTo:s];
    }
}
- (void)scrollWheel:(NSEvent *)event {
    CGFloat dx = event.scrollingDeltaX, dy = event.scrollingDeltaY;
    if (!event.hasPreciseScrollingDeltas) {
        dx *= _hLine;
        dy *= _vLine;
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
    [self _bn_scrollByUser:o];
}
/* The keyboard's commands, from a document that leaves them to this view. One
 * that shows whole leaves them to what is around it. */
- (BOOL)_bn_scrollsVertically { return _clip.documentRect.size.height > _clip.bounds.size.height; }
- (void)_bn_command:(SEL)command page:(int)pages line:(int)lines {
    if (self._bn_scrollsVertically) [self _bn_scrollVertically:YES by:pages lines:lines];
    else [self.nextResponder doCommandBySelector:command];
}
- (void)_bn_command:(SEL)command end:(BOOL)end {
    if (!self._bn_scrollsVertically) {
        [self.nextResponder doCommandBySelector:command];
        return;
    }
    NSRect doc = _clip.documentRect;
    [self _bn_scrollByUser:NSMakePoint(_clip.bounds.origin.x, end == _clip.isFlipped ? NSMaxY(doc) : NSMinY(doc))];
}
- (void)scrollPageUp:(id)sender { [self _bn_command:_cmd page:-1 line:0]; }
- (void)scrollPageDown:(id)sender { [self _bn_command:_cmd page:1 line:0]; }
- (void)pageUp:(id)sender { [self _bn_command:_cmd page:-1 line:0]; }
- (void)pageDown:(id)sender { [self _bn_command:_cmd page:1 line:0]; }
- (void)scrollLineUp:(id)sender { [self _bn_command:_cmd page:0 line:-1]; }
- (void)scrollLineDown:(id)sender { [self _bn_command:_cmd page:0 line:1]; }
- (void)scrollToBeginningOfDocument:(id)sender { [self _bn_command:_cmd end:NO]; }
- (void)scrollToEndOfDocument:(id)sender { [self _bn_command:_cmd end:YES]; }
- (void)keyDown:(NSEvent *)event {
    const NSEventModifierFlags others = NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption;
    NSString *s = event.charactersIgnoringModifiers;
    unichar c = s.length == 1 && !(event.modifierFlags & others) && self._bn_scrollsVertically ? [s characterAtIndex:0] : 0;
    switch (c) {
    case NSPageUpFunctionKey: [self scrollPageUp:nil]; break;
    case NSPageDownFunctionKey: [self scrollPageDown:nil]; break;
    case NSHomeFunctionKey: [self scrollToBeginningOfDocument:nil]; break;
    case NSEndFunctionKey: [self scrollToEndOfDocument:nil]; break;
    default: [super keyDown:event];
    }
}
- (void)drawRect:(NSRect)dirty {
    if (_showsV && _showsH && _style == NSScrollerStyleLegacy) {
        NSRect v = _vScroller.frame, h = _hScroller.frame;
        [_vScroller drawKnobSlotInRect:NSMakeRect(v.origin.x, h.origin.y, v.size.width, h.size.height) highlight:NO];
    }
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
