/* NSCollectionView: the items its data source makes, at the places its
 * layout says. Only what is on screen has a view; an item that scrolls away
 * is used again for one that comes. */
#import <AppKit/AppKit.h>
#include <math.h>
#import "AppKitCollectionPrivate.h"
#import "AppKitScrollPrivate.h"

@interface NSCollectionViewItem ()
- (void)_bn_belongTo:(NSCollectionView *)view;
@end

@implementation NSCollectionViewItem {
    __weak NSCollectionView *_owner;
    __weak NSImageView *_imageView;
    __weak NSTextField *_textField;
}
@synthesize selected = _selected, highlightState = _highlightState;
- (NSCollectionView *)collectionView { return _owner; }
- (void)_bn_belongTo:(NSCollectionView *)view { _owner = view; }
- (NSImageView *)imageView { return _imageView; }
- (void)setImageView:(NSImageView *)v { _imageView = v; }
- (NSTextField *)textField { return _textField; }
- (void)setTextField:(NSTextField *)t { _textField = t; }
- (void)prepareForReuse {
    self.selected = NO;
    self.highlightState = NSCollectionViewItemHighlightNone;
}
- (void)applyLayoutAttributes:(NSCollectionViewLayoutAttributes *)attributes {}
- (id)copyWithZone:(NSZone *)zone { return [[[self class] allocWithZone:zone] initWithNibName:self.nibName bundle:self.nibBundle]; }
@end

/* What one batch of changes does to the numbering. */
@interface BNCollectionChanges : NSObject {
  @public
    NSMutableIndexSet *goneSections, *newSections, *againSections;
    NSMutableSet<NSIndexPath *> *gone, *fresh, *again;
    NSMutableDictionary<NSIndexPath *, NSIndexPath *> *moved;
}
@end
@implementation BNCollectionChanges
- (instancetype)init {
    if (!(self = [super init])) return nil;
    goneSections = [NSMutableIndexSet indexSet];
    newSections = [NSMutableIndexSet indexSet];
    againSections = [NSMutableIndexSet indexSet];
    gone = [NSMutableSet set];
    fresh = [NSMutableSet set];
    again = [NSMutableSet set];
    moved = [NSMutableDictionary dictionary];
    return self;
}
static NSUInteger renumber(NSUInteger i, NSIndexSet *without, NSIndexSet *with) {
    NSUInteger at = i;
    for (NSUInteger k = without.firstIndex; k != NSNotFound && k < i; k = [without indexGreaterThanIndex:k]) at--;
    for (NSUInteger k = with.firstIndex; k != NSNotFound && k <= at; k = [with indexGreaterThanIndex:k]) at++;
    return at;
}
static NSIndexSet *items_in(id<NSFastEnumeration> paths, NSUInteger section) {
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (NSIndexPath *p in paths)
        if ((NSUInteger)p.section == section) [set addIndex:(NSUInteger)p.item];
    return set;
}
- (NSUInteger)section:(NSUInteger)s { return [goneSections containsIndex:s] ? NSNotFound : renumber(s, goneSections, newSections); }
/* nil for one that is gone or is to be made again. */
- (NSIndexPath *)path:(NSIndexPath *)p {
    if (moved[p]) return moved[p];
    NSUInteger s = [self section:(NSUInteger)p.section];
    if (s == NSNotFound || [gone containsObject:p]) return nil;
    NSMutableIndexSet *without = [items_in(gone, (NSUInteger)p.section) mutableCopy], *with = [items_in(fresh, s) mutableCopy];
    [without addIndexes:items_in(moved.allKeys, (NSUInteger)p.section)];
    [with addIndexes:items_in(moved.allValues, s)];
    return [NSIndexPath indexPathForItem:(NSInteger)renumber((NSUInteger)p.item, without, with) inSection:(NSInteger)s];
}
- (NSInteger)count:(NSInteger)n of:(NSUInteger)old now:(NSUInteger)s {
    NSUInteger out = 0, in = 0;
    for (NSIndexPath *p in moved) {
        out += (NSUInteger)p.section == old;
        in += (NSUInteger)moved[p].section == s;
    }
    return n - (NSInteger)(items_in(gone, old).count + out) + (NSInteger)(items_in(fresh, s).count + in);
}
@end

@implementation NSCollectionView {
    __weak id<NSCollectionViewDataSource> _dataSource;
    __weak id<NSCollectionViewDelegate> _delegate;
    NSCollectionViewLayout *_layout;
    NSArray<NSColor *> *_backgroundColors;
    NSView *_backgroundView;
    NSArray<NSNumber *> *_counts;                                  /* of each section; nil before asking */
    NSMutableDictionary<NSString *, id> *_registered;              /* a class or nib */
    NSMutableDictionary<NSString *, NSMutableArray *> *_spare;
    NSMutableDictionary<NSIndexPath *, NSCollectionViewItem *> *_items;
    NSMutableDictionary<NSArray *, NSView *> *_extras;             /* by kind and path */
    NSMapTable *_identifiers;                                      /* what each item or view was made as */
    NSMutableSet<NSIndexPath *> *_selection;
    NSSize _laidOutFor;                                            /* what showed of it then */
    BOOL _selectable, _allowsEmpty, _allowsMultiple, _prepared, _busy;
    BNCollectionChanges *_changes;
    NSIndexPath *_pressed, *_anchor;
    __weak NSClipView *_clip;
    NSSize _seen;
}
- (void)_bn_start {
    _registered = [NSMutableDictionary dictionary];
    _spare = [NSMutableDictionary dictionary];
    _items = [NSMutableDictionary dictionary];
    _extras = [NSMutableDictionary dictionary];
    _identifiers = [NSMapTable weakToStrongObjectsMapTable];
    _selection = [NSMutableSet set];
    _allowsEmpty = YES;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) [self _bn_start];
    return self;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)isFirstResponder { return self.window.firstResponder == self; }
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_layout _bn_setView:nil];
}

- (id<NSCollectionViewDataSource>)dataSource { return _dataSource; }
- (void)setDataSource:(id<NSCollectionViewDataSource>)d {
    _dataSource = d;
    [self reloadData];
}
- (id<NSCollectionViewDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSCollectionViewDelegate>)d {
    _delegate = d;
    [self _bn_layoutInvalidated];
}
- (NSCollectionViewLayout *)collectionViewLayout { return _layout; }
- (void)setCollectionViewLayout:(NSCollectionViewLayout *)l {
    [_layout _bn_setView:nil];
    _layout = l;
    [l _bn_setView:self];
    [self _bn_layoutInvalidated];
}
- (NSArray<NSColor *> *)backgroundColors { return _backgroundColors ?: @[ NSColor.controlBackgroundColor ]; }
- (void)setBackgroundColors:(NSArray<NSColor *> *)c {
    _backgroundColors = [c copy];
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    if (_backgroundView) return;
    [self.backgroundColors.firstObject setFill];
    NSRectFillUsingOperation(dirty, NSCompositingOperationSourceOver);
}
- (NSView *)backgroundView { return _backgroundView; }
- (void)setBackgroundView:(NSView *)v {
    [_backgroundView removeFromSuperview];
    _backgroundView = v;
    if (v) [self addSubview:v positioned:NSWindowBelow relativeTo:nil];
    v.frame = self.visibleRect;
}

/* ---- making items and views ---- */

- (void)registerClass:(Class)c forItemWithIdentifier:(NSString *)identifier { _registered[identifier] = c; }
- (void)registerNib:(NSNib *)nib forItemWithIdentifier:(NSString *)identifier { _registered[identifier] = nib; }
static NSString *of_kind(NSString *kind, NSString *identifier) { return [NSString stringWithFormat:@"%@\n%@", kind, identifier]; }
- (void)registerClass:(Class)c forSupplementaryViewOfKind:(NSString *)kind withIdentifier:(NSString *)identifier {
    _registered[of_kind(kind, identifier)] = c;
}
- (void)registerNib:(NSNib *)nib forSupplementaryViewOfKind:(NSString *)kind withIdentifier:(NSString *)identifier {
    _registered[of_kind(kind, identifier)] = nib;
}
- (id)_bn_make:(Class)wanted named:(NSString *)identifier registeredAs:(NSString *)key {
    id made = _spare[key].lastObject;
    if (made) {
        [_spare[key] removeLastObject];
        if ([made respondsToSelector:@selector(prepareForReuse)]) [made prepareForReuse];
        return made;
    }
    id how = _registered[key];
    /* Not registered: a nib, or a class, by the identifier's name. */
    if (!how && [NSBundle.mainBundle pathForResource:identifier ofType:@"nib"]) how = [[NSNib alloc] initWithNibNamed:identifier bundle:nil];
    if (!how) how = NSClassFromString(identifier);
    if ([how isKindOfClass:[NSNib class]]) {
        NSArray *top = nil;
        [how instantiateWithOwner:self topLevelObjects:&top];
        for (id o in top)
            if ([o isKindOfClass:wanted]) made = o;
    } else if ([how isSubclassOfClass:wanted]) made = [how new];
    if (!made) [NSException raise:NSInternalInconsistencyException format:@"could not make a %@ for the identifier %@", wanted, identifier];
    [_identifiers setObject:key forKey:made];
    return made;
}
- (NSCollectionViewItem *)makeItemWithIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)path {
    NSCollectionViewItem *item = [self _bn_make:[NSCollectionViewItem class] named:identifier registeredAs:identifier];
    [item _bn_belongTo:self];
    return item;
}
- (NSView *)makeSupplementaryViewOfKind:(NSString *)kind withIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)path {
    return [self _bn_make:[NSView class] named:identifier registeredAs:of_kind(kind, identifier)];
}
- (void)_bn_retire:(id)made {
    NSString *key = [_identifiers objectForKey:made];
    if (!key) return;
    if (!_spare[key]) _spare[key] = [NSMutableArray array];
    [_spare[key] addObject:made];
}
- (void)_bn_drop:(NSIndexPath *)path {
    NSCollectionViewItem *item = _items[path];
    if (!item) return;
    [_items removeObjectForKey:path];
    [item.view removeFromSuperview];
    if ([_delegate respondsToSelector:@selector(collectionView:didEndDisplayingItem:forRepresentedObjectAtIndexPath:)])
        [_delegate collectionView:self didEndDisplayingItem:item forRepresentedObjectAtIndexPath:path];
    [self _bn_retire:item];
}
- (void)_bn_dropExtra:(NSArray *)key {
    [_extras[key] removeFromSuperview];
    [self _bn_retire:_extras[key]];
    [_extras removeObjectForKey:key];
}

/* ---- what there is ---- */

- (NSArray<NSNumber *> *)_bn_ask {
    NSMutableArray *counts = [NSMutableArray array];
    NSInteger n = !_dataSource ? 0 : [_dataSource respondsToSelector:@selector(numberOfSectionsInCollectionView:)]
                                         ? [_dataSource numberOfSectionsInCollectionView:self] : 1;
    for (NSInteger s = 0; s < n; s++) [counts addObject:@([_dataSource collectionView:self numberOfItemsInSection:s])];
    return counts;
}
- (NSArray<NSNumber *> *)_bn_counts {
    if (!_counts) _counts = [self _bn_ask];
    return _counts;
}
- (NSInteger)numberOfSections { return (NSInteger)self._bn_counts.count; }
- (NSInteger)numberOfItemsInSection:(NSInteger)s { return s >= 0 && s < self.numberOfSections ? _counts[(NSUInteger)s].integerValue : 0; }
- (void)reloadData {
    for (NSIndexPath *path in _items.allKeys) [self _bn_drop:path];
    for (NSArray *key in _extras.allKeys) [self _bn_dropExtra:key];
    [_selection removeAllObjects];
    _counts = nil;
    [self _bn_layoutInvalidated];
}

/* ---- on screen ---- */

- (void)_bn_layoutInvalidated {
    _prepared = NO;
    self.needsLayout = YES;
}
- (void)viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if (_clip) {
        [center removeObserver:self name:NSViewBoundsDidChangeNotification object:_clip];
        [center removeObserver:self name:NSViewFrameDidChangeNotification object:_clip];
    }
    NSClipView *clip = [self.superview isKindOfClass:[NSClipView class]] ? (NSClipView *)self.superview : nil;
    _clip = clip;
    if (!clip) return;
    clip.postsBoundsChangedNotifications = clip.postsFrameChangedNotifications = YES;
    [center addObserver:self selector:@selector(_bn_scrolled:) name:NSViewBoundsDidChangeNotification object:clip];
    [center addObserver:self selector:@selector(_bn_scrolled:) name:NSViewFrameDidChangeNotification object:clip];
    [self _bn_layoutInvalidated];
}
- (NSRect)_bn_shownRect { return _clip ? [self convertRect:_clip.bounds fromView:_clip] : self.bounds; }
- (void)_bn_scrolled:(NSNotification *)n {
    if (_busy) return;
    if ([_layout shouldInvalidateLayoutForBoundsChange:self._bn_shownRect]) [self _bn_layoutInvalidated];
    [self _bn_tile];
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (_busy || _clip) return;
    if ([_layout shouldInvalidateLayoutForBoundsChange:self.bounds]) [self _bn_layoutInvalidated];
}
- (void)_bn_prepare {
    if (_prepared || !_layout || _busy) return;
    _busy = _prepared = YES;
    (void)self._bn_counts;
    NSSize shown = _clip.bounds.size;
    [self _bn_layOut];
    /* The scrollers may have come or gone with the new size. */
    if (_clip && !NSEqualSizes(shown, _clip.bounds.size)) [self _bn_layOut];
    _busy = NO;
}
- (NSSize)_bn_neededSize {
    NSSize s = _prepared ? _layout.collectionViewContentSize : self.frame.size;
    return NSMakeSize(s.width <= _laidOutFor.width ? 0 : s.width, s.height <= _laidOutFor.height ? 0 : s.height);
}
- (void)_bn_layOut {
    /* The layout fills what is shown; then the view is as large as that takes. */
    _laidOutFor = NSZeroSize;
    [_clip _bn_measureDocument:YES];
    if (_clip) [super setFrameSize:_clip.bounds.size];
    [_layout prepareLayout];
    [_clip _bn_measureDocument:NO];
    if (_clip) {
        NSSize content = _layout.collectionViewContentSize, shown = _clip.bounds.size;
        _laidOutFor = shown;
        [super setFrameSize:NSMakeSize(MAX(content.width, shown.width), MAX(content.height, shown.height))];
        NSRect now = [_clip constrainBoundsRect:_clip.bounds];
        if (!NSEqualPoints(now.origin, _clip.bounds.origin)) [_clip scrollToPoint:now.origin];
        [self.enclosingScrollView reflectScrolledClipView:_clip];
    }
}
static void apply(NSCollectionViewLayoutAttributes *a, NSView *view, id element) {
    view.frame = a.frame;
    view.alphaValue = a.alpha;
    view.hidden = a.isHidden;
    if ([element respondsToSelector:@selector(applyLayoutAttributes:)]) [element applyLayoutAttributes:a];
}
- (void)_bn_tile {
    [self _bn_prepare];
    if (!_layout || _busy || !_dataSource) return;
    _busy = YES;
    NSMutableSet *paths = [NSMutableSet set], *keys = [NSMutableSet set];
    NSArray *shown = [[_layout layoutAttributesForElementsInRect:self._bn_shownRect]
        sortedArrayUsingComparator:^NSComparisonResult(NSCollectionViewLayoutAttributes *a, NSCollectionViewLayoutAttributes *b) {
            return a.zIndex < b.zIndex ? NSOrderedAscending : a.zIndex > b.zIndex ? NSOrderedDescending : [a.indexPath compare:b.indexPath];
        }];
    for (NSCollectionViewLayoutAttributes *a in shown) {
        if (a.representedElementCategory == NSCollectionElementCategoryItem) [paths addObject:a.indexPath];
        else if (a.representedElementKind) [keys addObject:@[ a.representedElementKind, a.indexPath ]];
    }
    for (NSIndexPath *path in _items.allKeys)
        if (![paths containsObject:path]) [self _bn_drop:path];
    for (NSArray *key in _extras.allKeys)
        if (![keys containsObject:key]) [self _bn_dropExtra:key];
    for (NSCollectionViewLayoutAttributes *a in shown) {
        NSIndexPath *path = a.indexPath;
        if (a.representedElementCategory == NSCollectionElementCategoryItem) {
            NSCollectionViewItem *item = _items[path];
            if (!item) {
                item = [_dataSource collectionView:self itemForRepresentedObjectAtIndexPath:path];
                if (!item) continue;
                [item _bn_belongTo:self];
                _items[path] = item;
                item.selected = [_selection containsObject:path];
                apply(a, item.view, item);
                if ([_delegate respondsToSelector:@selector(collectionView:willDisplayItem:forRepresentedObjectAtIndexPath:)])
                    [_delegate collectionView:self willDisplayItem:item forRepresentedObjectAtIndexPath:path];
                [self addSubview:item.view];
            } else apply(a, item.view, item);
        } else if (a.representedElementKind && [_dataSource respondsToSelector:@selector(collectionView:viewForSupplementaryElementOfKind:atIndexPath:)]) {
            NSArray *key = @[ a.representedElementKind, path ];
            NSView *v = _extras[key];
            if (!v) v = [_dataSource collectionView:self viewForSupplementaryElementOfKind:a.representedElementKind atIndexPath:path];
            if (!v) continue;
            _extras[key] = v;
            apply(a, v, v);
            if (v.superview != self) [self addSubview:v];
        }
    }
    _backgroundView.frame = self._bn_shownRect;
    _busy = NO;
}
- (void)layout {
    [super layout];
    [self _bn_tile];
}

/* ---- finding things ---- */

- (NSCollectionViewItem *)itemAtIndexPath:(NSIndexPath *)path { return path ? _items[path] : nil; }
- (NSCollectionViewItem *)itemAtIndex:(NSUInteger)i { return _items[[NSIndexPath indexPathForItem:(NSInteger)i inSection:0]]; }
- (NSArray<NSCollectionViewItem *> *)visibleItems { return _items.allValues; }
- (NSSet<NSIndexPath *> *)indexPathsForVisibleItems { return [NSSet setWithArray:_items.allKeys]; }
- (NSIndexPath *)indexPathForItem:(NSCollectionViewItem *)item {
    for (NSIndexPath *path in _items)
        if (_items[path] == item) return path;
    return nil;
}
- (NSIndexPath *)indexPathForItemAtPoint:(NSPoint)p {
    [self _bn_prepare];
    for (NSCollectionViewLayoutAttributes *a in [_layout layoutAttributesForElementsInRect:NSMakeRect(p.x, p.y, 1, 1)])
        if (a.representedElementCategory == NSCollectionElementCategoryItem && NSPointInRect(p, a.frame)) return a.indexPath;
    return nil;
}
- (NSCollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path {
    [self _bn_prepare];
    return [_layout layoutAttributesForItemAtIndexPath:path];
}
- (NSCollectionViewLayoutAttributes *)layoutAttributesForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path {
    [self _bn_prepare];
    return [_layout layoutAttributesForSupplementaryViewOfKind:kind atIndexPath:path];
}
- (NSView *)supplementaryViewForElementKind:(NSString *)kind atIndexPath:(NSIndexPath *)path { return _extras[@[ kind, path ]]; }
- (NSRect)frameForItemAtIndex:(NSUInteger)i {
    return [self layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:(NSInteger)i inSection:0]].frame;
}
- (void)scrollToItemsAtIndexPaths:(NSSet<NSIndexPath *> *)paths scrollPosition:(NSCollectionViewScrollPosition)where {
    if (!_clip || where == NSCollectionViewScrollPositionNone) return;
    NSRect r = NSZeroRect, b = self._bn_shownRect;
    for (NSIndexPath *path in paths) {
        NSRect one = [self layoutAttributesForItemAtIndexPath:path].frame;
        r = NSIsEmptyRect(r) ? one : NSUnionRect(r, one);
    }
    if (NSIsEmptyRect(r)) return;
    NSPoint to = b.origin;
    if (where & NSCollectionViewScrollPositionTop) to.y = NSMinY(r);
    else if (where & NSCollectionViewScrollPositionCenteredVertically) to.y = NSMidY(r) - b.size.height / 2;
    else if (where & NSCollectionViewScrollPositionBottom) to.y = NSMaxY(r) - b.size.height;
    else if (where & NSCollectionViewScrollPositionNearestHorizontalEdge)
        to.y = NSMinY(r) < NSMinY(b) ? NSMinY(r) : NSMaxY(r) > NSMaxY(b) ? NSMaxY(r) - b.size.height : to.y;
    if (where & (NSCollectionViewScrollPositionLeft | NSCollectionViewScrollPositionLeadingEdge)) to.x = NSMinX(r);
    else if (where & NSCollectionViewScrollPositionCenteredHorizontally) to.x = NSMidX(r) - b.size.width / 2;
    else if (where & (NSCollectionViewScrollPositionRight | NSCollectionViewScrollPositionTrailingEdge)) to.x = NSMaxX(r) - b.size.width;
    else if (where & NSCollectionViewScrollPositionNearestVerticalEdge)
        to.x = NSMinX(r) < NSMinX(b) ? NSMinX(r) : NSMaxX(r) > NSMaxX(b) ? NSMaxX(r) - b.size.width : to.x;
    [_clip scrollToPoint:[_clip constrainBoundsRect:(NSRect){to, b.size}].origin];
    [self.enclosingScrollView reflectScrolledClipView:_clip];
    [self _bn_tile];
}

/* ---- the selection ---- */

- (BOOL)isSelectable { return _selectable; }
- (void)setSelectable:(BOOL)b {
    _selectable = b;
    if (!b) self.selectionIndexPaths = [NSSet set];
}
- (BOOL)allowsEmptySelection { return _allowsEmpty; }
- (void)setAllowsEmptySelection:(BOOL)b { _allowsEmpty = b; }
- (BOOL)allowsMultipleSelection { return _allowsMultiple; }
- (void)setAllowsMultipleSelection:(BOOL)b { _allowsMultiple = b; }
- (NSSet<NSIndexPath *> *)selectionIndexPaths { return [_selection copy]; }
- (void)setSelectionIndexPaths:(NSSet<NSIndexPath *> *)paths {
    [self willChangeValueForKey:@"selectionIndexes"];
    NSMutableSet *now = [NSMutableSet set];
    for (NSIndexPath *p in paths)
        if (p.item < [self numberOfItemsInSection:p.section]) [now addObject:p];
    _selection = now;
    for (NSIndexPath *path in _items) {
        BOOL on = [_selection containsObject:path];
        if (_items[path].isSelected != on) _items[path].selected = on;
    }
    [self didChangeValueForKey:@"selectionIndexes"];
}
/* Those of the first section. */
- (NSIndexSet *)selectionIndexes {
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (NSIndexPath *p in _selection)
        if (!p.section) [set addIndex:(NSUInteger)p.item];
    return set;
}
- (void)setSelectionIndexes:(NSIndexSet *)indexes {
    NSMutableSet *paths = [NSMutableSet set];
    [indexes enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) { [paths addObject:[NSIndexPath indexPathForItem:(NSInteger)i inSection:0]]; }];
    self.selectionIndexPaths = paths;
}
- (void)selectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)paths scrollPosition:(NSCollectionViewScrollPosition)where {
    NSMutableSet *now = _allowsMultiple ? [_selection mutableCopy] : [NSMutableSet set];
    [now unionSet:paths];
    self.selectionIndexPaths = now;
    [self scrollToItemsAtIndexPaths:paths scrollPosition:where];
}
- (void)deselectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)paths {
    NSMutableSet *left = [_selection mutableCopy];
    [left minusSet:paths];
    self.selectionIndexPaths = left;
}
/* The user's change, which the delegate may limit and hears of. */
- (void)_bn_userSelects:(NSSet<NSIndexPath *> *)wanted {
    NSMutableSet *in = [wanted mutableCopy], *out = [_selection mutableCopy];
    [in minusSet:_selection];
    BOOL asked = in.count > 0;
    [out minusSet:wanted];
    if (in.count && [_delegate respondsToSelector:@selector(collectionView:shouldSelectItemsAtIndexPaths:)])
        in = [[_delegate collectionView:self shouldSelectItemsAtIndexPaths:in] mutableCopy];
    if (asked && !in.count) return;
    if (out.count && [_delegate respondsToSelector:@selector(collectionView:shouldDeselectItemsAtIndexPaths:)])
        out = [[_delegate collectionView:self shouldDeselectItemsAtIndexPaths:out] mutableCopy];
    NSMutableSet *now = [_selection mutableCopy];
    [now minusSet:out ?: [NSSet set]];
    [now unionSet:in ?: [NSSet set]];
    if (!now.count && !_allowsEmpty) return;
    self.selectionIndexPaths = now;
    if (out.count && [_delegate respondsToSelector:@selector(collectionView:didDeselectItemsAtIndexPaths:)])
        [_delegate collectionView:self didDeselectItemsAtIndexPaths:out];
    if (in.count && [_delegate respondsToSelector:@selector(collectionView:didSelectItemsAtIndexPaths:)])
        [_delegate collectionView:self didSelectItemsAtIndexPaths:in];
}
- (NSArray<NSIndexPath *> *)_bn_allPaths {
    NSMutableArray *all = [NSMutableArray array];
    for (NSInteger s = 0; s < self.numberOfSections; s++)
        for (NSInteger i = 0; i < [self numberOfItemsInSection:s]; i++) [all addObject:[NSIndexPath indexPathForItem:i inSection:s]];
    return all;
}
- (void)selectAll:(id)sender {
    if (_selectable && _allowsMultiple) [self _bn_userSelects:[NSSet setWithArray:self._bn_allPaths]];
}
- (void)deselectAll:(id)sender {
    if (_selectable) [self _bn_userSelects:[NSSet set]];
}
- (void)mouseDown:(NSEvent *)event {
    [self.window makeFirstResponder:self];
    if (!_selectable) return;
    _pressed = [self indexPathForItemAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (_pressed) _items[_pressed].highlightState = NSCollectionViewItemHighlightForSelection;
}
- (void)mouseUp:(NSEvent *)event {
    if (!_selectable) return;
    NSIndexPath *was = _pressed, *path = [self indexPathForItemAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    _pressed = nil;
    if (was) _items[was].highlightState = NSCollectionViewItemHighlightNone;
    if (was ? ![was isEqual:path] : path != nil) return;
    BOOL toggles = _allowsMultiple && (event.modifierFlags & NSEventModifierFlagCommand),
         extends = _allowsMultiple && (event.modifierFlags & NSEventModifierFlagShift);
    if (!path) {
        if (!toggles && !extends) [self _bn_userSelects:[NSSet set]];
        return;
    }
    NSMutableSet *wanted = toggles || extends ? [_selection mutableCopy] : [NSMutableSet set];
    if (extends && _anchor) {
        NSArray<NSIndexPath *> *all = self._bn_allPaths;
        NSUInteger a = [all indexOfObject:_anchor], b = [all indexOfObject:path];
        if (a != NSNotFound) [wanted addObjectsFromArray:[all subarrayWithRange:NSMakeRange(MIN(a, b), MAX(a, b) - MIN(a, b) + 1)]];
    } else if (toggles && [wanted containsObject:path]) [wanted removeObject:path];
    else [wanted addObject:path];
    [self _bn_userSelects:wanted];
    if ((!extends || !_anchor) && [_selection containsObject:path]) _anchor = path;
}
/* To the nearest item that lies the way of the arrow. */
- (void)_bn_go:(int)dx down:(int)dy {
    if (!_selectable) return;
    NSArray<NSIndexPath *> *all = self._bn_allPaths;
    NSIndexPath *from = _anchor && [_selection containsObject:_anchor] ? _anchor : _selection.anyObject, *to = nil;
    if (!from) to = all.firstObject;
    else {
        NSUInteger i = [all indexOfObject:from];
        if (dx && i != NSNotFound) {
            if (dx > 0 ? i + 1 < all.count : i > 0) to = all[dx > 0 ? i + 1 : i - 1];
        } else {
            NSRect at = [self layoutAttributesForItemAtIndexPath:from].frame;
            CGFloat least = INFINITY;
            for (NSIndexPath *p in all) {
                NSRect r = [self layoutAttributesForItemAtIndexPath:p].frame;
                CGFloat along = dy * (NSMidY(r) - NSMidY(at)), aside = fabs(NSMidX(r) - NSMidX(at));
                if (along <= 0.5 || along * 1000 + aside >= least) continue;
                least = along * 1000 + aside;
                to = p;
            }
        }
    }
    if (!to) return;
    [self _bn_userSelects:[NSSet setWithObject:to]];
    if ([_selection containsObject:to]) _anchor = to;
    [self scrollToItemsAtIndexPaths:[NSSet setWithObject:to]
                     scrollPosition:NSCollectionViewScrollPositionNearestHorizontalEdge | NSCollectionViewScrollPositionNearestVerticalEdge];
}
- (void)keyDown:(NSEvent *)event { [self interpretKeyEvents:@[ event ]]; }
- (void)moveLeft:(id)sender { [self _bn_go:-1 down:0]; }
- (void)moveRight:(id)sender { [self _bn_go:1 down:0]; }
- (void)moveUp:(id)sender { [self _bn_go:0 down:-1]; }
- (void)moveDown:(id)sender { [self _bn_go:0 down:1]; }

/* ---- changes ---- */

- (void)performBatchUpdates:(void (^NS_NOESCAPE)(void))updates completionHandler:(void (^)(BOOL))completion {
    BOOL outer = !_changes;
    if (outer) {
        (void)self._bn_counts;
        _changes = [BNCollectionChanges new];
    }
    if (updates) updates();
    if (outer) [self _bn_finishChanges];
    if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(YES); });
}
- (void)_bn_finishChanges {
    BNCollectionChanges *c = _changes;
    _changes = nil;
    NSArray<NSNumber *> *old = _counts, *now = [self _bn_ask];
    NSInteger sections = (NSInteger)old.count - (NSInteger)c->goneSections.count + (NSInteger)c->newSections.count;
    if (sections != (NSInteger)now.count)
        [NSException raise:NSInternalInconsistencyException
                    format:@"The data source has %lu sections after an update that makes it %ld", (unsigned long)now.count, (long)sections];
    for (NSUInteger s = 0; s < old.count; s++) {
        NSUInteger to = [c section:s];
        if (to == NSNotFound || [c->againSections containsIndex:s]) continue;
        NSInteger want = [c count:old[s].integerValue of:s now:to];
        if (want != now[to].integerValue)
            [NSException raise:NSInternalInconsistencyException
                        format:@"The data source has %@ items in section %lu after an update that makes it %ld", now[to], (unsigned long)to, (long)want];
    }
    for (NSIndexPath *p in _items.allKeys)
        if ([c->again containsObject:p] || [c->againSections containsIndex:(NSUInteger)p.section] || ![c path:p]) [self _bn_drop:p];
    for (NSArray *key in _extras.allKeys) [self _bn_dropExtra:key];
    NSMutableDictionary *items = [NSMutableDictionary dictionary];
    for (NSIndexPath *p in _items) items[[c path:p]] = _items[p];
    NSMutableSet *selected = [NSMutableSet set];
    for (NSIndexPath *p in _selection) {
        NSIndexPath *to = [c path:p];
        if (to && to.item < now[(NSUInteger)to.section].integerValue) [selected addObject:to];
    }
    _items = items;
    _counts = now;
    self.selectionIndexPaths = selected;
    _anchor = nil;
    [self _bn_layoutInvalidated];
    [_layout invalidateLayout];
    [self _bn_tile];
}
#define CHANGE(what) [self performBatchUpdates:^{ BNCollectionChanges *c = self->_changes; what; } completionHandler:nil]
- (void)insertSections:(NSIndexSet *)s { CHANGE([c->newSections addIndexes:s]); }
- (void)deleteSections:(NSIndexSet *)s { CHANGE([c->goneSections addIndexes:s]); }
- (void)reloadSections:(NSIndexSet *)s { CHANGE([c->againSections addIndexes:s]); }
- (void)insertItemsAtIndexPaths:(NSSet<NSIndexPath *> *)paths { CHANGE([c->fresh unionSet:paths]); }
- (void)deleteItemsAtIndexPaths:(NSSet<NSIndexPath *> *)paths { CHANGE([c->gone unionSet:paths]); }
- (void)reloadItemsAtIndexPaths:(NSSet<NSIndexPath *> *)paths { CHANGE([c->again unionSet:paths]); }
- (void)moveItemAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to { CHANGE(c->moved[from] = to); }
@end
