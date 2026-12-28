/* Toolbars and their items, titlebar accessories, and the band above a
 * window's content that shows them. A toolbar builds its items from the
 * delegate the way AppKit does. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#import "AppKitInternal.h"

/* ---- NSToolbarItem ---- */

@implementation NSToolbarItem {
    NSToolbarItemIdentifier _identifier;
    NSString *_label, *_paletteLabel, *_toolTip, *_title;
    NSSet<NSString *> *_possibleLabels;
    NSImage *_image;
    NSView *_view;
    __weak id _target;
    SEL _action;
    BOOL _enabled, _bordered, _navigational, _visible, _autovalidates;
    NSInteger _tag, _visibilityPriority;
    NSSize _minSize, _maxSize;
    NSMenuItem *_menuFormRepresentation;
    __weak NSToolbar *_toolbar;
    NSColor *_backgroundTintColor;
    NSToolbarItemStyle _style;
}
- (instancetype)initWithItemIdentifier:(NSToolbarItemIdentifier)identifier {
    self = [super init];
    _identifier = [identifier copy];
    _label = _paletteLabel = @"";
    _enabled = _visible = _autovalidates = YES;
    return self;
}
- (NSToolbarItemIdentifier)itemIdentifier { return _identifier; }
- (NSToolbar *)toolbar { return _toolbar; }
- (void)_bn_setToolbar:(NSToolbar *)t { _toolbar = t; }
- (NSSet<NSString *> *)possibleLabels { return _possibleLabels ?: [NSSet set]; }
- (void)setPossibleLabels:(NSSet<NSString *> *)labels { _possibleLabels = [labels copy]; }
- (NSString *)label { return _label; }
- (void)setLabel:(NSString *)l { _label = [l copy] ?: @""; }
- (NSString *)paletteLabel { return _paletteLabel.length ? _paletteLabel : _label; }
- (void)setPaletteLabel:(NSString *)l { _paletteLabel = [l copy] ?: @""; }
- (NSString *)title { return _title ?: @""; }
- (void)setTitle:(NSString *)t { _title = [t copy]; }
- (NSString *)toolTip { return _toolTip; }
- (void)setToolTip:(NSString *)t { _toolTip = [t copy]; }
- (NSImage *)image { return _image ?: ([_view respondsToSelector:@selector(image)] ? [(id)_view image] : nil); }
- (void)_bn_syncImageToView {
    if (!_view || !_image) return;
    if ([_view isKindOfClass:[NSButton class]]) {
        NSButton *b = (NSButton *)_view;
        b.image = _image;
        if (!b.title.length || [b.title isEqualToString:@"Button"]) {
            b.title = @"";
            b.imagePosition = NSImageOnly;
        }
    } else if ([_view respondsToSelector:@selector(setImage:)]) {
        [(id)_view setImage:_image];
    }
}
- (void)setImage:(NSImage *)i {
    _image = i;
    [self _bn_syncImageToView];
}
- (NSView *)view { return _view; }
- (void)setView:(NSView *)v {
    _view = v;
    [self _bn_syncImageToView];
    if ([v isKindOfClass:[NSControl class]]) {
        NSControl *c = (NSControl *)v;
        if (_target && !c.target) c.target = _target;
        if (_action && !c.action) c.action = _action;
        c.enabled = _enabled;
    }
}
- (id)target { return _target ?: ([_view isKindOfClass:[NSControl class]] ? ((NSControl *)_view).target : nil); }
- (void)setTarget:(id)t {
    _target = t;
    if ([_view isKindOfClass:[NSControl class]]) ((NSControl *)_view).target = t;
}
- (SEL)action { return _action ?: ([_view isKindOfClass:[NSControl class]] ? ((NSControl *)_view).action : NULL); }
- (void)setAction:(SEL)a {
    _action = a;
    if ([_view isKindOfClass:[NSControl class]]) ((NSControl *)_view).action = a;
}
- (BOOL)isEnabled { return _enabled; }
- (void)setEnabled:(BOOL)e {
    _enabled = e;
    if ([_view isKindOfClass:[NSControl class]]) ((NSControl *)_view).enabled = e;
}
- (BOOL)isBordered { return _bordered; }
- (void)setBordered:(BOOL)b { _bordered = b; }
- (BOOL)isNavigational { return _navigational; }
- (void)setNavigational:(BOOL)b { _navigational = b; }
- (BOOL)isVisible { return _visible; }
- (void)setVisible:(BOOL)v { _visible = v; }
- (BOOL)isHidden { return !_visible; }
- (void)setHidden:(BOOL)h { _visible = !h; }
- (BOOL)autovalidates { return _autovalidates; }
- (void)setAutovalidates:(BOOL)b { _autovalidates = b; }
- (NSInteger)tag { return _tag; }
- (void)setTag:(NSInteger)t { _tag = t; }
- (NSToolbarItemVisibilityPriority)visibilityPriority { return _visibilityPriority; }
- (void)setVisibilityPriority:(NSToolbarItemVisibilityPriority)p { _visibilityPriority = p; }
- (NSSize)minSize { return _minSize; }
- (void)setMinSize:(NSSize)s { _minSize = s; }
- (NSSize)maxSize { return _maxSize; }
- (void)setMaxSize:(NSSize)s { _maxSize = s; }
- (NSMenuItem *)menuFormRepresentation { return _menuFormRepresentation; }
- (void)setMenuFormRepresentation:(NSMenuItem *)m { _menuFormRepresentation = m; }
- (NSColor *)backgroundTintColor { return _backgroundTintColor; }
- (void)setBackgroundTintColor:(NSColor *)c { _backgroundTintColor = c; }
- (NSToolbarItemStyle)style { return _style; }
- (void)setStyle:(NSToolbarItemStyle)s { _style = s; }
- (void)validate {
    id t = _target;
    if (t && [t respondsToSelector:@selector(validateToolbarItem:)]) self.enabled = [t validateToolbarItem:self];
}
/* Sends the action as a toolbar click does. */
- (void)_bn_perform {
    if (_enabled && _action) [NSApp sendAction:_action to:_target from:self];
}
- (id)copyWithZone:(NSZone *)zone {
    NSToolbarItem *c = [[[self class] alloc] initWithItemIdentifier:_identifier];
    c.label = _label;
    c.possibleLabels = _possibleLabels ?: [NSSet set];
    c.paletteLabel = _paletteLabel;
    c.toolTip = _toolTip;
    c.image = _image;
    c.target = _target;
    c.action = _action;
    c.tag = _tag;
    return c;
}
@end

@implementation NSToolbarItemGroup {
    NSArray<NSToolbarItem *> *_subitems;
    NSToolbarItemGroupSelectionMode _selectionMode;
    NSToolbarItemGroupControlRepresentation _controlRepresentation;
    NSMutableSet<NSNumber *> *_selected;
}
+ (instancetype)groupWithItemIdentifier:(NSToolbarItemIdentifier)identifier titles:(NSArray<NSString *> *)titles
                          selectionMode:(NSToolbarItemGroupSelectionMode)mode labels:(NSArray<NSString *> *)labels
                                 target:(id)target action:(SEL)action {
    NSToolbarItemGroup *g = [[self alloc] initWithItemIdentifier:identifier];
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; i++) {
        NSToolbarItem *it = [[NSToolbarItem alloc] initWithItemIdentifier:[NSString stringWithFormat:@"%@.%lu", identifier, (unsigned long)i]];
        it.title = titles[i];
        it.label = i < labels.count ? labels[i] : titles[i];
        [items addObject:it];
    }
    g.subitems = items;
    g.selectionMode = mode;
    g.target = target;
    g.action = action;
    return g;
}
+ (instancetype)groupWithItemIdentifier:(NSToolbarItemIdentifier)identifier images:(NSArray<NSImage *> *)images
                          selectionMode:(NSToolbarItemGroupSelectionMode)mode labels:(NSArray<NSString *> *)labels
                                 target:(id)target action:(SEL)action {
    NSToolbarItemGroup *g = [[self alloc] initWithItemIdentifier:identifier];
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < images.count; i++) {
        NSToolbarItem *it = [[NSToolbarItem alloc] initWithItemIdentifier:[NSString stringWithFormat:@"%@.%lu", identifier, (unsigned long)i]];
        it.image = images[i];
        if (i < labels.count) it.label = labels[i];
        [items addObject:it];
    }
    g.subitems = items;
    g.selectionMode = mode;
    g.target = target;
    g.action = action;
    return g;
}
- (NSArray<NSToolbarItem *> *)subitems { return _subitems ?: @[]; }
- (void)setSubitems:(NSArray<NSToolbarItem *> *)s { _subitems = [s copy]; }
- (NSToolbarItemGroupSelectionMode)selectionMode { return _selectionMode; }
- (void)setSelectionMode:(NSToolbarItemGroupSelectionMode)m { _selectionMode = m; }
- (NSToolbarItemGroupControlRepresentation)controlRepresentation { return _controlRepresentation; }
- (void)setControlRepresentation:(NSToolbarItemGroupControlRepresentation)r { _controlRepresentation = r; }
- (NSInteger)selectedIndex {
    NSInteger best = -1;
    for (NSNumber *n in _selected)
        if (best < 0 || n.integerValue < best) best = n.integerValue;
    return best;
}
- (void)setSelectedIndex:(NSInteger)i {
    _selected = [NSMutableSet set];
    if (i >= 0) [_selected addObject:@(i)];
}
- (void)setSelected:(BOOL)sel atIndex:(NSInteger)i {
    if (!_selected) _selected = [NSMutableSet set];
    if (_selectionMode != NSToolbarItemGroupSelectionModeSelectAny) [_selected removeAllObjects];
    if (sel) [_selected addObject:@(i)];
    else [_selected removeObject:@(i)];
}
- (BOOL)isSelectedAtIndex:(NSInteger)i { return [_selected containsObject:@(i)]; }
@end

@implementation NSMenuToolbarItem {
    NSMenu *_menu;
    BOOL _showsIndicator;
}
- (instancetype)initWithItemIdentifier:(NSToolbarItemIdentifier)identifier {
    self = [super initWithItemIdentifier:identifier];
    _showsIndicator = YES;
    _menu = [[NSMenu alloc] initWithTitle:@""];
    return self;
}
- (NSMenu *)menu { return _menu; }
- (void)setMenu:(NSMenu *)m { _menu = m; }
- (BOOL)showsIndicator { return _showsIndicator; }
- (void)setShowsIndicator:(BOOL)b { _showsIndicator = b; }
@end

/* ---- NSToolbar ---- */

@implementation NSToolbar {
    NSToolbarIdentifier _identifier;
    __weak id<NSToolbarDelegate> _delegate;
    NSMutableArray<NSToolbarItem *> *_items;
    BOOL _visible, _allowsCustomization, _autosaves, _showsBaselineSeparator, _built, _allowsExtensionItems;
    NSToolbarDisplayMode _displayMode;
    NSToolbarSizeMode _sizeMode;
    __weak NSWindow *_window;
    NSToolbarItemIdentifier _selected;
    NSSet<NSToolbarItemIdentifier> *_centered;
}
- (instancetype)initWithIdentifier:(NSToolbarIdentifier)identifier {
    self = [super init];
    _identifier = [identifier copy];
    _items = [NSMutableArray array];
    _visible = YES;
    _showsBaselineSeparator = YES;
    return self;
}
- (instancetype)init { return [self initWithIdentifier:@""]; }
- (NSToolbarIdentifier)identifier { return _identifier; }
- (id<NSToolbarDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSToolbarDelegate>)d {
    _delegate = d;
    _built = NO;
    [self _bn_build];
}
static BOOL standard_identifier(NSString *i) {
    return [i isEqualToString:NSToolbarFlexibleSpaceItemIdentifier] || [i isEqualToString:NSToolbarSpaceItemIdentifier] ||
           [i hasPrefix:@"NSToolbar"];
}
- (NSToolbarItem *)_bn_make:(NSToolbarItemIdentifier)ident inserting:(BOOL)inserting {
    id<NSToolbarDelegate> d = _delegate;
    NSToolbarItem *item = nil;
    if (!standard_identifier(ident) &&
        [d respondsToSelector:@selector(toolbar:itemForItemIdentifier:willBeInsertedIntoToolbar:)])
        item = [d toolbar:self itemForItemIdentifier:ident willBeInsertedIntoToolbar:inserting];
    if (!item) item = [[NSToolbarItem alloc] initWithItemIdentifier:ident];
    [item _bn_setToolbar:self];
    return item;
}
/* The default items, made once the delegate is set. */
- (void)_bn_build {
    if (_built) return;
    id<NSToolbarDelegate> d = _delegate;
    if (![d respondsToSelector:@selector(toolbarDefaultItemIdentifiers:)]) return;
    _built = YES;
    [_items removeAllObjects];
    for (NSToolbarItemIdentifier ident in [d toolbarDefaultItemIdentifiers:self]) {
        NSToolbarItem *item = [self _bn_make:ident inserting:YES];
        if (getenv("BITTEN_TOOLBAR_DEBUG"))
            fprintf(stderr, "bitten: toolbar '%s' item '%s' label '%s' view %s\n", _identifier.UTF8String ?: "",
                    ident.UTF8String ?: "", item.label.UTF8String ?: "",
                    item.view ? object_getClassName(item.view) : "-");
        [_items addObject:item];
        [[NSNotificationCenter defaultCenter] postNotificationName:NSToolbarWillAddItemNotification
                                                            object:self
                                                          userInfo:@{@"item" : item}];
    }
}
- (NSArray<NSToolbarItem *> *)items {
    [self _bn_build];
    return [_items copy];
}
- (NSArray<NSToolbarItem *> *)visibleItems {
    NSMutableArray *v = [NSMutableArray array];
    for (NSToolbarItem *i in self.items)
        if (i.isVisible) [v addObject:i];
    return v;
}
- (void)insertItemWithItemIdentifier:(NSToolbarItemIdentifier)ident atIndex:(NSInteger)index {
    [self _bn_build];
    NSToolbarItem *item = [self _bn_make:ident inserting:YES];
    [_items insertObject:item atIndex:MIN((NSUInteger)MAX(index, 0), _items.count)];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSToolbarWillAddItemNotification object:self
                                                      userInfo:@{@"item" : item}];
}
- (void)removeItemAtIndex:(NSInteger)index {
    [self _bn_build];
    if (index < 0 || index >= (NSInteger)_items.count) return;
    NSToolbarItem *item = _items[index];
    [_items removeObjectAtIndex:index];
    [[NSNotificationCenter defaultCenter] postNotificationName:NSToolbarDidRemoveItemNotification object:self
                                                      userInfo:@{@"item" : item}];
}
- (void)removeItemWithItemIdentifier:(NSToolbarItemIdentifier)ident {
    for (NSInteger i = (NSInteger)_items.count - 1; i >= 0; i--)
        if ([_items[i].itemIdentifier isEqualToString:ident]) [self removeItemAtIndex:i];
}
- (BOOL)isVisible { return _visible; }
- (void)_bn_setWindow:(NSWindow *)w { _window = w; }
- (void)setVisible:(BOOL)v {
    CGFloat before = _window._bn_toolbarHeight;
    _visible = v;
    [_window _bn_toolbarChangedFrom:before];
}
- (NSToolbarSizeMode)sizeMode { return _sizeMode; }
- (void)setSizeMode:(NSToolbarSizeMode)m { _sizeMode = m; }
- (NSToolbarDisplayMode)displayMode { return _displayMode; }
- (void)setDisplayMode:(NSToolbarDisplayMode)m {
    CGFloat before = _window._bn_toolbarHeight;
    _displayMode = m;
    [_window _bn_toolbarChangedFrom:before];
}
- (BOOL)allowsUserCustomization { return _allowsCustomization; }
- (void)setAllowsUserCustomization:(BOOL)b { _allowsCustomization = b; }
- (BOOL)allowsExtensionItems { return _allowsExtensionItems; }
- (void)setAllowsExtensionItems:(BOOL)b { _allowsExtensionItems = b; }
- (BOOL)autosavesConfiguration { return _autosaves; }
- (void)setAutosavesConfiguration:(BOOL)b { _autosaves = b; }
- (BOOL)showsBaselineSeparator { return _showsBaselineSeparator; }
- (void)setShowsBaselineSeparator:(BOOL)b { _showsBaselineSeparator = b; }
- (NSToolbarItemIdentifier)selectedItemIdentifier { return _selected; }
- (void)setSelectedItemIdentifier:(NSToolbarItemIdentifier)i {
    _selected = [i copy];
    if (_window.isVisible) [_window _bn_scheduleDisplay];
}
- (void)_bn_userSelected:(NSToolbarItemIdentifier)i {
    id<NSToolbarDelegate> d = _delegate;
    if ([d respondsToSelector:@selector(toolbarSelectableItemIdentifiers:)] &&
        [[d toolbarSelectableItemIdentifiers:self] containsObject:i])
        self.selectedItemIdentifier = i;
}
- (NSSet<NSToolbarItemIdentifier> *)centeredItemIdentifiers { return _centered ?: [NSSet set]; }
- (void)setCenteredItemIdentifiers:(NSSet<NSToolbarItemIdentifier> *)s { _centered = [s copy]; }
- (NSToolbarItemIdentifier)centeredItemIdentifier { return _centered.anyObject; }
- (void)setCenteredItemIdentifier:(NSToolbarItemIdentifier)i { _centered = i ? [NSSet setWithObject:i] : nil; }
- (void)validateVisibleItems {
    for (NSToolbarItem *i in self.visibleItems)
        if (i.autovalidates) [i validate];
}
- (void)runCustomizationPalette:(id)sender {}
- (BOOL)customizationPaletteIsRunning { return NO; }
@end

/* ---- titlebar accessories ---- */

@implementation NSTitlebarAccessoryViewController {
    NSLayoutAttribute _layoutAttribute;
    CGFloat _fullScreenMinHeight;
    BOOL _hidden, _automaticallyAdjustsSize;
}
- (instancetype)initWithNibName:(NSString *)nib bundle:(NSBundle *)bundle {
    self = [super initWithNibName:nib bundle:bundle];
    _layoutAttribute = NSLayoutAttributeBottom;
    _automaticallyAdjustsSize = YES;
    return self;
}
- (NSLayoutAttribute)layoutAttribute { return _layoutAttribute; }
- (void)setLayoutAttribute:(NSLayoutAttribute)a { _layoutAttribute = a; }
- (CGFloat)fullScreenMinHeight { return _fullScreenMinHeight; }
- (void)setFullScreenMinHeight:(CGFloat)h { _fullScreenMinHeight = h; }
- (BOOL)isHidden { return _hidden; }
- (void)setHidden:(BOOL)h { _hidden = h; }
- (BOOL)automaticallyAdjustsSize { return _automaticallyAdjustsSize; }
- (void)setAutomaticallyAdjustsSize:(BOOL)b { _automaticallyAdjustsSize = b; }
@end

/* ---- the toolbar band: a toolbar's items drawn above a window's content ---- */

/* Lays a window's toolbar items out in a row: those before the sidebar
 * tracking separator after the title bar's buttons, those after it from the
 * window's split view divider; flexible spaces share what is left. Items
 * without a view get buttons (a group, one per subitem). */
@interface BNToolbarView : NSView
@property (weak) NSWindow *owner;
@end
static NSString *const kSidebarTracking = @"NSToolbarSidebarTrackingSeparatorItemIdentifier";
static BOOL is_space(NSToolbarItem *i) {
    NSString *s = i.itemIdentifier;
    return [s isEqualToString:NSToolbarFlexibleSpaceItemIdentifier] || [s isEqualToString:NSToolbarSpaceItemIdentifier] ||
           [s isEqualToString:kSidebarTracking] || [s hasPrefix:@"NSToolbar"];
}
@implementation BNToolbarView {
    NSArray<NSToolbarItem *> *_shown;
    NSMutableArray<NSView *> *_views;   /* per item: its view, or NSNull for spaces */
    BOOL _fresh;                        /* new items, not validated yet */
    NSUInteger _fits;                   /* how many items there is room for; the rest are in _more's menu */
    NSButton *_more;
}
/* In the title bar's strip, or under the title bar on its own. */
- (BOOL)_bn_inTitleBar { return (self.owner.styleMask & NSWindowStyleMaskFullSizeContentView) != 0; }
- (NSString *)_bn_labelOf:(NSToolbarItem *)item { return self.owner._bn_toolbarShowsLabels && !is_space(item) ? item.label : @""; }
- (NSDictionary *)_bn_labelAttributes:(BOOL)enabled {
    return @{NSFontAttributeName : [NSFont systemFontOfSize:11],
             NSForegroundColorAttributeName : enabled ? [NSColor labelColor] : [NSColor tertiaryLabelColor]};
}
- (BOOL)isFlipped { return YES; }
/* Items validate when they are first shown and after events, never in
 * layout: validating may ask for a redraw, which lays the bar out again. */
- (void)_bn_validateItems {
    for (NSUInteger i = 0; i < _shown.count; i++) {
        NSToolbarItem *item = _shown[i];
        if (_views[i] == (id)[NSNull null]) continue;
        if (item.autovalidates || item.target) [item validate];
        [self _bn_syncEnabled:i];
    }
}
- (void)_bn_syncEnabled:(NSUInteger)i {
    NSToolbarItem *item = _shown[i];
    NSView *view = _views[i];
    if ([view isKindOfClass:[NSButton class]] && ((NSButton *)view).isEnabled != item.isEnabled) {
        ((NSButton *)view).enabled = item.isEnabled;
        view.needsDisplay = YES;
    }
    if ([item isKindOfClass:[NSToolbarItemGroup class]] && !item.view) {
        NSArray<NSToolbarItem *> *subs = ((NSToolbarItemGroup *)item).subitems;
        for (NSButton *b in view.subviews) {
            NSUInteger k = (NSUInteger)(b.tag & 0xFF);
            if (k >= subs.count || b.isEnabled == subs[k].isEnabled) continue;
            b.enabled = subs[k].isEnabled;
            b.needsDisplay = YES;
        }
    }
}
- (NSButton *)_bn_buttonFor:(NSToolbarItem *)item tag:(NSInteger)tag {
    NSButton *b = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 28, 24)];
    b.bordered = NO;
    if (item.image) {
        b.image = item.image;
        b.title = @"";
    } else {
        b.title = item.title.length ? item.title : item.label;
    }
    b.target = self;
    b.action = @selector(_bn_clicked:);
    b.tag = tag;
    b.toolTip = item.toolTip ?: item.label;
    [b sizeToFit];
    NSRect f = b.frame;
    f.size = NSMakeSize(MAX(f.size.width, 28), 24);
    b.frame = f;
    return b;
}
- (void)_bn_rebuild {
    NSArray<NSToolbarItem *> *items = self.owner.toolbar.visibleItems ?: @[];
    if ([items isEqualToArray:_shown ?: @[]] && _views) return;
    for (NSView *v in [self.subviews copy]) [v removeFromSuperview];
    _shown = items;
    _fresh = YES;
    _views = [NSMutableArray array];
    for (NSToolbarItem *item in items) {
        if (is_space(item)) {
            [_views addObject:(id)[NSNull null]];
            continue;
        }
        NSView *v = item.view;
        if (!v && [item isKindOfClass:[NSToolbarItemGroup class]]) {
            NSArray<NSToolbarItem *> *subs = ((NSToolbarItemGroup *)item).subitems;
            NSView *box = [[NSView alloc] initWithFrame:NSZeroRect];
            CGFloat x = 0;
            for (NSUInteger i = 0; i < subs.count; i++) {
                NSButton *b = [self _bn_buttonFor:subs[i] tag:(NSInteger)([_views count] << 8 | i)];
                b.frame = NSMakeRect(x, 0, b.frame.size.width, 24);
                [box addSubview:b];
                x += b.frame.size.width;
            }
            box.frame = NSMakeRect(0, 0, x, 24);
            v = box;
        } else if (!v) {
            v = [self _bn_buttonFor:item tag:(NSInteger)([_views count] << 8 | 0xFF)];
        }
        [self addSubview:v];
        [_views addObject:v];
    }
}
- (void)_bn_clicked:(NSButton *)sender {
    NSUInteger index = (NSUInteger)sender.tag >> 8, sub = (NSUInteger)sender.tag & 0xFF;
    if (index >= _shown.count) return;
    NSToolbarItem *item = _shown[index];
    [self.owner.toolbar _bn_userSelected:item.itemIdentifier];
    if ([item isKindOfClass:[NSToolbarItemGroup class]] && sub != 0xFF) {
        NSToolbarItemGroup *g = (NSToolbarItemGroup *)item;
        NSToolbarItem *s = sub < g.subitems.count ? g.subitems[sub] : nil;
        g.selectedIndex = (NSInteger)sub;
        /* A subitem with its own action sends that; else the group's does. */
        if (s.action) [NSApp sendAction:s.action to:s.target from:s];
        else if (g.action) [NSApp sendAction:g.action to:g.target from:g];
        return;
    }
    [item _bn_perform];
}
/* Where the window's (first) split view divides its first pane from the
 * rest, in this view's coordinates; 0 without one. */
static NSSplitView *find_split(NSView *v, int depth) {
    if ([v isKindOfClass:[NSSplitView class]]) return (NSSplitView *)v;
    if (depth > 6) return nil;
    for (NSView *s in v.subviews) {
        NSSplitView *f = find_split(s, depth + 1);
        if (f) return f;
    }
    return nil;
}
- (CGFloat)_bn_dividerX {
    NSSplitView *split = find_split(self.owner.contentView, 0);
    NSView *first = split.arrangedSubviews.firstObject ?: split.subviews.firstObject;
    if (!first || first.isHidden) return 0;
    return NSMaxX([first convertRect:first.bounds toView:nil]);
}
- (void)layout {
    [self _bn_rebuild];
    CGFloat h = self.bounds.size.height, gap = 8;
    /* Widths first, then flexible spaces share the rest. */
    NSUInteger n = _shown.count, flex = 0;
    BOOL inTitle = self._bn_inTitleBar, labels = self.owner._bn_toolbarShowsLabels;
    CGFloat x = inTitle ? 78 : gap, fixed = 0;
    if (labels) h -= 16;
    CGFloat *widths = calloc(n ? n : 1, sizeof(CGFloat));
    for (NSUInteger i = 0; i < n; i++) {
        NSToolbarItem *item = _shown[i];
        id v = _views[i];
        if ([item.itemIdentifier isEqualToString:NSToolbarFlexibleSpaceItemIdentifier]) flex++;
        else if ([item.itemIdentifier isEqualToString:NSToolbarSpaceItemIdentifier]) widths[i] = gap;
        else if (v != [NSNull null]) {
            NSView *view = v;
            NSSize s = view.fittingSize;
            if (s.width <= 0) s = view.frame.size;
            if (item.possibleLabels.count) {
                NSDictionary *attrs = @{NSFontAttributeName : [NSFont systemFontOfSize:[NSFont systemFontSize]]};
                for (NSString *label in item.possibleLabels)
                    if ([label isKindOfClass:[NSString class]])
                        s.width = MAX(s.width, ceil([label sizeWithAttributes:attrs].width) + 12);
            }
            if (item.minSize.width > s.width) s.width = item.minSize.width;
            if (item.maxSize.width > 0 && s.width > item.maxSize.width) s.width = item.maxSize.width;
            if (labels) s.width = MAX(s.width, ceil([item.label sizeWithAttributes:[self _bn_labelAttributes:YES]].width) + 4);
            widths[i] = s.width;
            fixed += s.width + gap;
        }
    }
    CGFloat divider = [self _bn_dividerX];
    /* Room left for flexible spaces (measured from where the row starts). */
    CGFloat start = x;
    for (NSUInteger i = 0; i < n; i++)
        if ([_shown[i].itemIdentifier isEqualToString:kSidebarTracking] && divider > start) start = divider + gap;
    CGFloat room = self.bounds.size.width - gap - start, used = 0;
    for (NSUInteger i = 0; i < n; i++)
        if (_views[i] == (id)[NSNull null]) used += widths[i];
    CGFloat share = flex ? MAX(0, (room - fixed - used) / flex) : 0;
    if (!flex && self.owner.toolbarStyle == NSWindowToolbarStylePreference) x += MAX(0, floor((room - fixed - used) / 2));
    /* What there is no room for goes to a menu at the end. */
    _fits = n;
    if (n && fixed + used > room + gap) {
        CGFloat at = 0;
        for (_fits = 0; _fits < n; _fits++) {
            CGFloat w = widths[_fits] + (_views[_fits] == (id)[NSNull null] ? 0 : gap);
            if (at + w > room - 24) break;
            at += w;
        }
    }
    for (NSUInteger i = 0; i < n; i++) {
        NSToolbarItem *item = _shown[i];
        NSString *ident = item.itemIdentifier;
        if ([ident isEqualToString:kSidebarTracking]) {
            if (divider > 0) x = MAX(x, divider + gap);
            continue;
        }
        if ([ident isEqualToString:NSToolbarFlexibleSpaceItemIdentifier]) {
            x += share;
            continue;
        }
        id v = _views[i];
        if (v != [NSNull null]) ((NSView *)v).hidden = i >= _fits;
        if (v == [NSNull null]) {
            x += widths[i];
            continue;
        }
        NSView *view = v;
        NSSize s = view.fittingSize;
        if (s.height <= 0) s.height = view.frame.size.height;
        s.height = MIN(MAX(s.height, 16), h - 4);
        CGFloat w = labels && s.width > 0 ? MIN(MAX(s.width, item.minSize.width), widths[i]) : widths[i];
        view.frame = NSMakeRect(x + floor((widths[i] - w) / 2), floor((h - s.height) / 2) + (labels ? 2 : 0), w, s.height);
        x += widths[i] + gap;
    }
    free(widths);
    [self _bn_placeMore];
    if (_fresh) {
        _fresh = NO;
        [self _bn_validateItems];
    }
    for (NSUInteger i = 0; i < n; i++)
        if (_views[i] != (id)[NSNull null]) [self _bn_syncEnabled:i];
    [super layout];
}
- (void)_bn_placeMore {
    if (_fits >= _shown.count) {
        [_more removeFromSuperview];
        return;
    }
    if (!_more) {
        _more = [NSButton buttonWithTitle:@"\u00BB" target:self action:@selector(_bn_showMore:)];
        _more.bordered = NO;
    }
    if (_more.superview != self) [self addSubview:_more];
    _more.frame = NSMakeRect(self.bounds.size.width - 24, floor((self.bounds.size.height - 22) / 2), 20, 22);
}
- (void)_bn_showMore:(NSButton *)sender {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    for (NSUInteger i = _fits; i < _shown.count; i++) {
        NSToolbarItem *item = _shown[i];
        if (is_space(item)) continue;
        NSMenuItem *m = [item.menuFormRepresentation copy];
        if (!m) {
            m = [[NSMenuItem alloc] initWithTitle:item.label.length ? item.label : item.title ?: @"" action:@selector(_bn_choseMore:) keyEquivalent:@""];
            m.target = self;
            m.representedObject = item;
        }
        [menu addItem:m];
    }
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, sender.bounds.size.height) inView:sender];
}
- (void)_bn_choseMore:(NSMenuItem *)sender {
    NSToolbarItem *item = sender.representedObject;
    [self.owner.toolbar _bn_userSelected:item.itemIdentifier];
    [item _bn_perform];
}
- (BOOL)validateMenuItem:(NSMenuItem *)m { return ![m.representedObject isKindOfClass:[NSToolbarItem class]] || [m.representedObject isEnabled]; }
- (void)_bn_drawItems {
    NSString *selected = self.owner.toolbar.selectedItemIdentifier;
    for (NSUInteger i = 0; i < MIN(_fits, _shown.count); i++) {
        NSToolbarItem *item = _shown[i];
        NSView *v = _views[i];
        if (v == (id)[NSNull null]) continue;
        NSString *label = [self _bn_labelOf:item];
        NSDictionary *attrs = [self _bn_labelAttributes:item.isEnabled || item.view];
        NSSize ts = label.length ? [label sizeWithAttributes:attrs] : NSZeroSize;
        CGFloat w = MAX(ts.width + 8, v.frame.size.width + 4);
        if (selected && [item.itemIdentifier isEqualToString:selected]) {
            [[[NSColor labelColor] colorWithAlphaComponent:0.08] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(NSMidX(v.frame) - w / 2, 1, w, self.bounds.size.height - 2) xRadius:5 yRadius:5] fill];
        }
        if (label.length) [label drawAtPoint:NSMakePoint(NSMidX(v.frame) - ts.width / 2, self.bounds.size.height - 18) withAttributes:attrs];
    }
}
- (void)drawRect:(NSRect)dirty {
    if (!self._bn_inTitleBar) {
        [self.window.backgroundColor setFill];
        NSRectFill(self.bounds);
        [[NSColor separatorColor] setFill];
        if (self.owner.titlebarSeparatorStyle != NSTitlebarSeparatorStyleNone)
            NSRectFillUsingOperation(NSMakeRect(0, self.bounds.size.height - 1, self.bounds.size.width, 1), NSCompositingOperationSourceOver);
        [self _bn_drawItems];
        return;
    }
    /* The title bar's background over the content (scrolled content goes
     * under it, as under macOS's unified title bar): from the sidebar's
     * divider on, the sidebar keeping its own look. */
    CGFloat from = MAX(0, [self _bn_dividerX]);
    [self.window.backgroundColor setFill];
    NSRectFill(NSMakeRect(from, 0, self.bounds.size.width - from, self.bounds.size.height));
}
@end

@implementation NSWindow (BittenToolbarStrip)
static const char kToolbarViewKey;
- (BOOL)_bn_toolbarShowsLabels {
    if (self.styleMask & NSWindowStyleMaskFullSizeContentView) return NO;
    NSToolbarDisplayMode mode = self.toolbar.displayMode;
    if (mode == NSToolbarDisplayModeIconOnly) return NO;
    /* the unified styles show labels only when asked to */
    return mode != NSToolbarDisplayModeDefault || self.toolbarStyle == NSWindowToolbarStyleExpanded ||
           self.toolbarStyle == NSWindowToolbarStylePreference;
}
/* The room a toolbar takes between the title bar and the content; none in
 * a full-size-content window, whose title bar holds it. */
- (CGFloat)_bn_toolbarHeight {
    NSWindowStyleMask m = self.styleMask;
    if (!(m & NSWindowStyleMaskTitled) || (m & NSWindowStyleMaskFullSizeContentView) || !self.toolbar.isVisible) return 0;
    return self._bn_toolbarShowsLabels ? 54 : 38;
}
/* The view with the toolbar's items: under the title bar, or in a
 * full-size-content window in the title bar's strip over the content (as
 * macOS's unified title bar shows them beside the window's buttons). */
- (NSView *)_bn_toolbarView {
    NSWindowStyleMask m = self.styleMask;
    NSToolbar *t = self.toolbar;
    BOOL full = (m & NSWindowStyleMaskFullSizeContentView) != 0;
    if (!(m & NSWindowStyleMaskTitled) || !t.isVisible || (full && !t.visibleItems.count)) return nil;
    BNToolbarView *v = objc_getAssociatedObject(self, &kToolbarViewKey);
    if (!v) {
        v = [[BNToolbarView alloc] initWithFrame:NSZeroRect];
        v.owner = self;
        objc_setAssociatedObject(self, &kToolbarViewKey, v, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [v _setWindow:self];
    }
    NSRect client = self._bn_clientRect;
    CGFloat h = full ? 28 : self._bn_toolbarHeight;
    NSRect f = NSMakeRect(0, client.size.height - h, client.size.width, h);
    if (!NSEqualRects(v.frame, f)) v.frame = f;
    [v layout];
    return v;
}
@end
