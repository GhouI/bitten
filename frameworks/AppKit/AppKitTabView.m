/* Tab views: a strip of tabs over a box that shows the selected item's
 * view, or only that view when the tabs are not wanted. */
#import <AppKit/AppKit.h>
#include <math.h>
#import "AppKitNibCoder.h"

@interface NSTabView (BittenTabViewParts)
- (void)_bn_itemChanged:(NSTabViewItem *)item;
- (void)_bn_pushSelection;
@end

@implementation NSTabViewItem {
  @public
    NSView *_view;
    __weak NSTabView *_tabView;
}
@synthesize identifier = _identifier, label = _label, toolTip = _toolTip, image = _image, viewController = _viewController,
            initialFirstResponder = _initialFirstResponder, color = _color;
- (instancetype)init { return [self initWithIdentifier:nil]; }
- (instancetype)initWithIdentifier:(id)identifier {
    if ((self = [super init])) {
        _identifier = identifier;
        _label = @"";
        _color = [NSColor controlColor];
    }
    return self;
}
+ (instancetype)tabViewItemWithViewController:(NSViewController *)vc {
    NSTabViewItem *item = [[self alloc] initWithIdentifier:vc.title ?: @""];
    item.viewController = vc;
    item.label = vc.title ?: @"";
    return item;
}
- (void)setLabel:(NSString *)l {
    _label = [l copy] ?: @"";
    [_tabView _bn_itemChanged:self];
}
- (NSView *)view { return _view ?: _viewController.view; }
- (void)setView:(NSView *)v {
    if (v == _view) return;
    _view = v;
    [_tabView _bn_itemChanged:self];
}
- (NSTabView *)tabView { return _tabView; }
- (NSTabState)tabState { return _tabView.selectedTabViewItem == self ? NSSelectedTab : NSBackgroundTab; }
@end

@implementation NSTabView {
    NSMutableArray<NSTabViewItem *> *_items;
    NSTabViewItem *_selected;
    NSView *_shown;             /* the selected item's view, while it is in this one */
    NSSegmentedControl *_strip;
    NSFont *_font;
}
@synthesize delegate = _delegate, tabViewType = _tabViewType, controlSize = _controlSize,
            allowsTruncatedLabels = _allowsTruncatedLabels, drawsBackground = _drawsBackground;
static void prepare(NSTabView *self) {
    if (self->_items) return;
    self->_items = [NSMutableArray array];
    self->_drawsBackground = YES;
    self->_strip = [[NSSegmentedControl alloc] initWithFrame:NSZeroRect];
    self->_strip.target = self;
    self->_strip.action = @selector(_bn_tabClicked:);
}
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) prepare(self);
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    prepare(self);
    NSFont *font = [c decodeObjectForKey:@"NSFont"];
    if ([font isKindOfClass:[NSFont class]]) _font = font;
    int flags = [c decodeIntForKey:@"NSTvFlags"];
    _tabViewType = (NSTabViewType)(flags & 7);
    _controlSize = (NSControlSize)((unsigned)flags >> 27 & 3);
    _allowsTruncatedLabels = [c decodeBoolForKey:@"NSAllowTruncatedLabels"];
    _drawsBackground = [c decodeBoolForKey:@"NSDrawsBackground"];
    /* the selected item's view is a subview in the nib too */
    for (NSView *v in [self.subviews copy]) [v removeFromSuperview];
    NSArray *items = [c decodeObjectForKey:@"NSTabViewItems"];
    if ([items isKindOfClass:[NSArray class]])
        for (id item in items)
            if ([item isKindOfClass:[NSTabViewItem class]]) [self addTabViewItem:item];
    id selected = [c decodeObjectForKey:@"NSSelectedTabViewItem"];
    if ([selected isKindOfClass:[NSTabViewItem class]]) [self selectTabViewItem:selected];
    return self;
}
- (BOOL)isFlipped { return YES; }

/* ---- layout ---- */

- (BOOL)_bn_hasTabs { return _tabViewType <= NSRightTabsBezelBorder; }
- (CGFloat)_bn_stripHeight { return _controlSize == NSControlSizeMini ? 15 : _controlSize == NSControlSizeSmall ? 18 : 22; }
- (NSEdgeInsets)alignmentRectInsets {
    return _tabViewType <= NSNoTabsBezelBorder ? NSEdgeInsetsMake(6, 7, 10, 7) : NSEdgeInsetsMake(0, 0, 0, 0);
}
/* The box the views are in: tabs stand half over its edge. */
- (NSRect)_bn_box {
    NSRect b = self.bounds;
    CGFloat half = self._bn_hasTabs ? floor(self._bn_stripHeight / 2) : 0;
    BOOL below = _tabViewType == NSBottomTabsBezelBorder;
    return NSMakeRect(7, 6 + (below ? 0 : half), MAX(0, b.size.width - 14), MAX(0, b.size.height - 16 - half));
}
- (NSRect)contentRect {
    NSRect b = self.bounds;
    if (_tabViewType == NSNoTabsNoBorder) return b;
    if (_tabViewType == NSNoTabsLineBorder) return NSInsetRect(b, 1, 1);
    CGFloat top = 9, bottom = 13, tabs = self._bn_hasTabs ? self._bn_stripHeight + 11 : 9;
    if (_tabViewType == NSBottomTabsBezelBorder) bottom = tabs + 4;
    else top = tabs;
    return NSMakeRect(10, top, MAX(0, b.size.width - 20), MAX(0, b.size.height - top - bottom));
}
- (NSSize)minimumSize {
    NSSize s = _strip.intrinsicContentSize;
    return NSMakeSize(self._bn_hasTabs ? s.width + 20 : 20, self._bn_hasTabs ? self._bn_stripHeight + 24 : 20);
}
- (void)_bn_place {
    if (self._bn_hasTabs && _items.count) {
        CGFloat h = self._bn_stripHeight, w = MIN(_strip.intrinsicContentSize.width, MAX(0, self.bounds.size.width - 20));
        CGFloat y = _tabViewType == NSBottomTabsBezelBorder ? self.bounds.size.height - 10 - h : 6;
        if (_strip.superview != self) [self addSubview:_strip];
        _strip.frame = NSMakeRect(floor((self.bounds.size.width - w) / 2), y, w, h);
    } else {
        [_strip removeFromSuperview];
    }
    if (_shown) _shown.frame = self.contentRect;
}
- (void)_bn_relabel {
    _strip.font = self.font;
    _strip.segmentCount = (NSInteger)_items.count;
    for (NSUInteger i = 0; i < _items.count; i++) {
        [_strip setLabel:_items[i].label forSegment:(NSInteger)i];
        [_strip setToolTip:_items[i].toolTip forSegment:(NSInteger)i];
    }
    [self _bn_markSelected];
    [self _bn_place];
    self.needsDisplay = YES;
}
- (void)_bn_markSelected {
    NSUInteger i = _selected ? [_items indexOfObjectIdenticalTo:_selected] : NSNotFound;
    if (i != NSNotFound) _strip.selectedSegment = (NSInteger)i;
}
- (void)_bn_showSelectedView {
    NSView *v = _selected.view;
    if (v == _shown && (!v || v.superview == self)) return;
    if (_shown.superview == self) [_shown removeFromSuperview];
    _shown = v;
    if (v) {
        v.translatesAutoresizingMaskIntoConstraints = YES;
        v.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        v.frame = self.contentRect;
        [self addSubview:v];
    }
    self.needsDisplay = YES;
}
- (void)_bn_itemChanged:(NSTabViewItem *)item {
    if (item == _selected) [self _bn_showSelectedView];
    [self _bn_relabel];
}
- (void)layout {
    [super layout];
    [self _bn_place];
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self _bn_place];
}
- (void)drawRect:(NSRect)dirty {
    if (!_drawsBackground || _tabViewType == NSNoTabsNoBorder) return;
    if (_tabViewType == NSNoTabsLineBorder) {
        [[NSColor separatorColor] setStroke];
        [NSBezierPath strokeRect:NSInsetRect(self.bounds, 0.5, 0.5)];
        return;
    }
    NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self._bn_box, 0.5, 0.5) xRadius:5 yRadius:5];
    [[[NSColor labelColor] colorWithAlphaComponent:0.035] setFill];
    [box fill];
    [[[NSColor labelColor] colorWithAlphaComponent:0.12] setStroke];
    [box stroke];
}

/* ---- items ---- */

- (NSArray *)tabViewItems { return [_items copy]; }
- (void)setTabViewItems:(NSArray<NSTabViewItem *> *)items {
    for (NSTabViewItem *old in [_items copy]) [self removeTabViewItem:old];
    for (NSTabViewItem *item in items) [self addTabViewItem:item];
}
- (NSInteger)numberOfTabViewItems { return (NSInteger)_items.count; }
- (NSTabViewItem *)selectedTabViewItem { return _selected; }
- (void)_bn_countChanged {
    [self _bn_relabel];
    id d = _delegate;
    if ([d respondsToSelector:@selector(tabViewDidChangeNumberOfTabViewItems:)]) [d tabViewDidChangeNumberOfTabViewItems:self];
}
- (void)insertTabViewItem:(NSTabViewItem *)item atIndex:(NSInteger)index {
    if (!item || [_items indexOfObjectIdenticalTo:item] != NSNotFound) return;
    [_items insertObject:item atIndex:MIN((NSUInteger)MAX(index, 0), _items.count)];
    item->_tabView = self;
    if (!_selected) [self selectTabViewItem:item];
    [self _bn_countChanged];
}
- (void)addTabViewItem:(NSTabViewItem *)item { [self insertTabViewItem:item atIndex:(NSInteger)_items.count]; }
- (void)removeTabViewItem:(NSTabViewItem *)item {
    NSUInteger i = item ? [_items indexOfObjectIdenticalTo:item] : NSNotFound;
    if (i == NSNotFound) return;
    [_items removeObjectAtIndex:i];
    item->_tabView = nil;
    if (item == _selected) {
        _selected = nil;
        if (_items.count) [self _bn_select:_items[MIN(i, _items.count - 1)] asking:NO];
        else [self _bn_showSelectedView];
    }
    [self _bn_countChanged];
}
- (NSTabViewItem *)tabViewItemAtIndex:(NSInteger)i { return i >= 0 && i < (NSInteger)_items.count ? _items[(NSUInteger)i] : nil; }
- (NSInteger)indexOfTabViewItem:(NSTabViewItem *)item {
    return item ? (NSInteger)[_items indexOfObjectIdenticalTo:item] : NSNotFound;
}
- (NSInteger)indexOfTabViewItemWithIdentifier:(id)identifier {
    for (NSUInteger i = 0; i < _items.count; i++)
        if ([_items[i].identifier isEqual:identifier]) return (NSInteger)i;
    return NSNotFound;
}
- (NSTabViewItem *)tabViewItemAtPoint:(NSPoint)p {
    if (_strip.superview != self || !NSPointInRect(p, _strip.frame)) return nil;
    CGFloat x = _strip.frame.origin.x;
    for (NSUInteger i = 0; i < _items.count; i++) {
        x += [_items[i].label sizeWithAttributes:@{NSFontAttributeName : self.font}].width + 16;
        if (p.x < x) return _items[i];
    }
    return _items.lastObject;
}

/* ---- selection ---- */

- (void)selectTabViewItem:(NSTabViewItem *)item { [self _bn_select:item asking:YES]; }
- (void)_bn_select:(NSTabViewItem *)item asking:(BOOL)ask {
    if (!item || item == _selected || [_items indexOfObjectIdenticalTo:item] == NSNotFound) return;
    id d = _delegate;
    if (ask && [d respondsToSelector:@selector(tabView:shouldSelectTabViewItem:)] && ![d tabView:self shouldSelectTabViewItem:item]) {
        [self _bn_markSelected];
        return;
    }
    if ([d respondsToSelector:@selector(tabView:willSelectTabViewItem:)]) [d tabView:self willSelectTabViewItem:item];
    _selected = item;
    [self _bn_showSelectedView];
    [self _bn_markSelected];
    NSView *first = item.initialFirstResponder;
    if (first && self.window) [self.window makeFirstResponder:first];
    if ([d respondsToSelector:@selector(tabView:didSelectTabViewItem:)]) [d tabView:self didSelectTabViewItem:item];
}
- (void)selectTabViewItemAtIndex:(NSInteger)i { [self selectTabViewItem:[self tabViewItemAtIndex:i]]; }
- (void)selectTabViewItemWithIdentifier:(id)identifier {
    [self selectTabViewItemAtIndex:[self indexOfTabViewItemWithIdentifier:identifier]];
}
- (void)_bn_tabClicked:(NSSegmentedControl *)sender {
    [self selectTabViewItemAtIndex:sender.selectedSegment];
    [self _bn_pushSelection];
}
- (void)takeSelectedTabViewItemFromSender:(id)sender {
    [self selectTabViewItemAtIndex:[sender respondsToSelector:@selector(indexOfSelectedItem)] ? [sender indexOfSelectedItem]
                                                                                             : [sender selectedTag]];
}
- (void)selectFirstTabViewItem:(id)s { [self selectTabViewItemAtIndex:0]; }
- (void)selectLastTabViewItem:(id)s { [self selectTabViewItemAtIndex:(NSInteger)_items.count - 1]; }
- (void)selectNextTabViewItem:(id)s { [self selectTabViewItemAtIndex:[self indexOfTabViewItem:_selected] + 1]; }
- (void)selectPreviousTabViewItem:(id)s { [self selectTabViewItemAtIndex:[self indexOfTabViewItem:_selected] - 1]; }

/* ---- looks ---- */

- (void)setTabViewType:(NSTabViewType)t {
    _tabViewType = t;
    [self _bn_relabel];
}
- (NSTabPosition)tabPosition {
    static const NSTabPosition at[] = {NSTabPositionTop, NSTabPositionLeft, NSTabPositionBottom, NSTabPositionRight};
    return self._bn_hasTabs ? at[_tabViewType] : NSTabPositionNone;
}
- (void)setTabPosition:(NSTabPosition)p {
    static const NSTabViewType with[] = {NSNoTabsBezelBorder, NSTopTabsBezelBorder, NSLeftTabsBezelBorder,
                                         NSBottomTabsBezelBorder, NSRightTabsBezelBorder};
    self.tabViewType = p <= NSTabPositionRight ? with[p] : NSTopTabsBezelBorder;
}
- (NSTabViewBorderType)tabViewBorderType {
    return _tabViewType == NSNoTabsNoBorder ? NSTabViewBorderTypeNone
           : _tabViewType == NSNoTabsLineBorder ? NSTabViewBorderTypeLine : NSTabViewBorderTypeBezel;
}
- (void)setTabViewBorderType:(NSTabViewBorderType)t {
    if (self._bn_hasTabs) return;
    self.tabViewType = t == NSTabViewBorderTypeNone ? NSNoTabsNoBorder
                       : t == NSTabViewBorderTypeLine ? NSNoTabsLineBorder : NSNoTabsBezelBorder;
}
- (void)setDrawsBackground:(BOOL)b {
    _drawsBackground = b;
    self.needsDisplay = YES;
}
- (NSFont *)font { return _font ?: [NSFont systemFontOfSize:[NSFont systemFontSizeForControlSize:_controlSize]]; }
- (void)setFont:(NSFont *)f {
    _font = f;
    [self _bn_relabel];
}
- (void)setControlSize:(NSControlSize)s {
    _controlSize = s;
    [self _bn_relabel];
}
@end
