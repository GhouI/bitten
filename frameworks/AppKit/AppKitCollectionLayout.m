/* Where a collection view's elements are: the layout classes. The flow
 * layout fills lines across the view and spreads each full line's items over
 * its width. */
#import <AppKit/AppKit.h>
#include <math.h>
#import "AppKitCollectionPrivate.h"

NSCollectionViewSupplementaryElementKind const NSCollectionElementKindSectionHeader = @"UICollectionElementKindSectionHeader",
    NSCollectionElementKindSectionFooter = @"UICollectionElementKindSectionFooter";

@implementation NSIndexPath (NSCollectionViewAdditions)
+ (NSIndexPath *)indexPathForItem:(NSInteger)item inSection:(NSInteger)section {
    NSUInteger both[] = {(NSUInteger)section, (NSUInteger)item};
    return [NSIndexPath indexPathWithIndexes:both length:2];
}
- (NSInteger)section { return (NSInteger)[self indexAtPosition:0]; }
- (NSInteger)item { return (NSInteger)[self indexAtPosition:1]; }
@end

@implementation NSCollectionViewLayoutAttributes {
    NSCollectionElementCategory _category;
    NSString *_kind;
}
@synthesize frame = _frame, alpha = _alpha, zIndex = _zIndex, hidden = _hidden, indexPath = _indexPath;
- (instancetype)init {
    if ((self = [super init])) _alpha = 1;
    return self;
}
+ (instancetype)layoutAttributesForItemWithIndexPath:(NSIndexPath *)path {
    NSCollectionViewLayoutAttributes *a = [self new];
    a.indexPath = path;
    return a;
}
+ (instancetype)layoutAttributesForSupplementaryViewOfKind:(NSString *)kind withIndexPath:(NSIndexPath *)path {
    NSCollectionViewLayoutAttributes *a = [self layoutAttributesForItemWithIndexPath:path];
    a->_category = NSCollectionElementCategorySupplementaryView;
    a->_kind = [kind copy];
    return a;
}
- (NSCollectionElementCategory)representedElementCategory { return _category; }
- (NSString *)representedElementKind { return _kind; }
- (NSSize)size { return _frame.size; }
- (void)setSize:(NSSize)s { _frame.size = s; }
- (id)copyWithZone:(NSZone *)zone {
    NSCollectionViewLayoutAttributes *a = [[[self class] allocWithZone:zone] init];
    a->_category = _category;
    a->_kind = _kind;
    a.indexPath = _indexPath;
    a.frame = _frame;
    a.alpha = _alpha;
    a.zIndex = _zIndex;
    a.hidden = _hidden;
    return a;
}
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[NSCollectionViewLayoutAttributes class]]) return NO;
    NSCollectionViewLayoutAttributes *a = o;
    return a->_category == _category && (a->_kind == _kind || [a->_kind isEqual:_kind]) && [a.indexPath isEqual:_indexPath] &&
           NSEqualRects(a.frame, _frame) && a.alpha == _alpha && a.zIndex == _zIndex && a.isHidden == _hidden;
}
- (NSUInteger)hash { return _indexPath.hash; }
@end

@implementation NSCollectionViewLayout {
    __weak NSCollectionView *_view;
}
+ (Class)layoutAttributesClass { return [NSCollectionViewLayoutAttributes class]; }
- (instancetype)initWithCoder:(NSCoder *)c { return [self init]; }
- (NSCollectionView *)collectionView { return _view; }
- (void)_bn_setView:(NSCollectionView *)v { _view = v; }
- (void)invalidateLayout { [_view _bn_layoutInvalidated]; }
- (void)prepareLayout {}
- (NSSize)collectionViewContentSize { return NSZeroSize; }
- (NSArray *)layoutAttributesForElementsInRect:(NSRect)rect { return @[]; }
- (NSCollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path { return nil; }
- (NSCollectionViewLayoutAttributes *)layoutAttributesForSupplementaryViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path { return nil; }
- (BOOL)shouldInvalidateLayoutForBoundsChange:(NSRect)bounds { return NO; }
@end

@implementation NSCollectionViewFlowLayout {
    NSMutableArray<NSArray<NSCollectionViewLayoutAttributes *> *> *_items;
    NSMutableDictionary<NSIndexPath *, NSCollectionViewLayoutAttributes *> *_headers, *_footers;
    NSSize _content;
    CGFloat _across;
}
@synthesize minimumLineSpacing = _line, minimumInteritemSpacing = _between, itemSize = _itemSize, estimatedItemSize = _estimated,
            scrollDirection = _direction, headerReferenceSize = _header, footerReferenceSize = _footer, sectionInset = _inset;
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _line = _between = 10;
    _itemSize = NSMakeSize(50, 50);
    return self;
}
#define CHANGES(type, name, ivar) \
    -(void)name:(type)v { \
        ivar = v; \
        [self invalidateLayout]; \
    }
CHANGES(CGFloat, setMinimumLineSpacing, _line)
CHANGES(CGFloat, setMinimumInteritemSpacing, _between)
CHANGES(NSSize, setItemSize, _itemSize)
CHANGES(NSSize, setEstimatedItemSize, _estimated)
CHANGES(NSCollectionViewScrollDirection, setScrollDirection, _direction)
CHANGES(NSSize, setHeaderReferenceSize, _header)
CHANGES(NSSize, setFooterReferenceSize, _footer)
CHANGES(NSEdgeInsets, setSectionInset, _inset)

/* Laid out as if lines run across and follow one another down; scrolling
 * sideways, the two are swapped at the end. */
- (NSRect)_bn_rect:(NSRect)r { return _direction == NSCollectionViewScrollDirectionVertical ? r : NSMakeRect(r.origin.y, r.origin.x, r.size.height, r.size.width); }
- (NSSize)_bn_size:(NSSize)s { return _direction == NSCollectionViewScrollDirectionVertical ? s : NSMakeSize(s.height, s.width); }
- (void)_bn_place:(NSMutableArray<NSCollectionViewLayoutAttributes *> *)line at:(CGFloat)y from:(CGFloat)left width:(CGFloat)width
             least:(CGFloat)least last:(BOOL)last spacing:(CGFloat *)spacing height:(CGFloat *)height {
    CGFloat used = 0, tall = 0, x = left;
    for (NSCollectionViewLayoutAttributes *a in line) {
        NSSize s = [self _bn_size:a.size];
        used += s.width;
        tall = MAX(tall, s.height);
    }
    CGFloat gap = least;
    if (!last) {
        if (line.count > 1) gap = *spacing = MAX(least, (width - used) / (line.count - 1));
        else x += MAX(0, (width - used) / 2);
    } else if (*spacing >= 0 && used + *spacing * (line.count - 1) <= width + 0.01) gap = *spacing;
    for (NSCollectionViewLayoutAttributes *a in line) {
        NSSize s = [self _bn_size:a.size];
        a.frame = [self _bn_rect:NSMakeRect(x, y + (tall - s.height) / 2, s.width, s.height)];
        x += s.width + gap;
    }
    *height = tall;
}
- (NSCollectionViewLayoutAttributes *)_bn_edge:(NSString *)kind section:(NSInteger)s size:(NSSize)size at:(CGFloat)y {
    if ([self _bn_size:size].height <= 0) return nil;
    NSCollectionViewLayoutAttributes *a =
        [[[self class] layoutAttributesClass] layoutAttributesForSupplementaryViewOfKind:kind withIndexPath:[NSIndexPath indexPathForItem:0 inSection:s]];
    a.frame = [self _bn_rect:NSMakeRect(0, y, _across, [self _bn_size:size].height)];
    return a;
}
- (void)prepareLayout {
    [super prepareLayout];
    NSCollectionView *v = self.collectionView;
    id<NSCollectionViewDelegateFlowLayout> d = (id)v.delegate;
    BOOL sizes = [d respondsToSelector:@selector(collectionView:layout:sizeForItemAtIndexPath:)],
         insets = [d respondsToSelector:@selector(collectionView:layout:insetForSectionAtIndex:)],
         lines = [d respondsToSelector:@selector(collectionView:layout:minimumLineSpacingForSectionAtIndex:)],
         gaps = [d respondsToSelector:@selector(collectionView:layout:minimumInteritemSpacingForSectionAtIndex:)],
         headers = [d respondsToSelector:@selector(collectionView:layout:referenceSizeForHeaderInSection:)],
         footers = [d respondsToSelector:@selector(collectionView:layout:referenceSizeForFooterInSection:)];
    _items = [NSMutableArray array];
    _headers = [NSMutableDictionary dictionary];
    _footers = [NSMutableDictionary dictionary];
    _across = [self _bn_size:v.bounds.size].width;
    CGFloat y = 0;
    for (NSInteger s = 0, n = v.numberOfSections; s < n; s++) {
        NSEdgeInsets in = insets ? [d collectionView:v layout:self insetForSectionAtIndex:s] : _inset;
        if (_direction == NSCollectionViewScrollDirectionHorizontal) in = NSEdgeInsetsMake(in.left, in.top, in.right, in.bottom);
        CGFloat apart = lines ? [d collectionView:v layout:self minimumLineSpacingForSectionAtIndex:s] : _line,
                least = gaps ? [d collectionView:v layout:self minimumInteritemSpacingForSectionAtIndex:s] : _between;
        NSCollectionViewLayoutAttributes *edge =
            [self _bn_edge:NSCollectionElementKindSectionHeader section:s
                      size:headers ? [d collectionView:v layout:self referenceSizeForHeaderInSection:s] : _header at:y];
        if (edge) {
            _headers[edge.indexPath] = edge;
            y += [self _bn_size:edge.size].height;
        }
        y += in.top;
        NSMutableArray *all = [NSMutableArray array], *line = [NSMutableArray array];
        CGFloat width = MAX(0, _across - in.left - in.right), used = 0, spacing = -1, tall = 0;
        for (NSInteger i = 0, count = [v numberOfItemsInSection:s]; i < count; i++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:i inSection:s];
            NSCollectionViewLayoutAttributes *a = [[[self class] layoutAttributesClass] layoutAttributesForItemWithIndexPath:path];
            a.size = sizes ? [d collectionView:v layout:self sizeForItemAtIndexPath:path] : _itemSize;
            CGFloat w = [self _bn_size:a.size].width;
            if (line.count && used + least + w > width + 0.01) {
                [self _bn_place:line at:y from:in.left width:width least:least last:NO spacing:&spacing height:&tall];
                y += tall + apart;
                line = [NSMutableArray array];
                used = 0;
            }
            used += (line.count ? least : 0) + w;
            [line addObject:a];
            [all addObject:a];
        }
        if (line.count) {
            [self _bn_place:line at:y from:in.left width:width least:least last:YES spacing:&spacing height:&tall];
            y += tall;
        }
        y += in.bottom;
        [_items addObject:all];
        edge = [self _bn_edge:NSCollectionElementKindSectionFooter section:s
                         size:footers ? [d collectionView:v layout:self referenceSizeForFooterInSection:s] : _footer at:y];
        if (edge) {
            _footers[edge.indexPath] = edge;
            y += [self _bn_size:edge.size].height;
        }
    }
    _content = [self _bn_size:NSMakeSize(_across, y)];
}
- (NSSize)collectionViewContentSize { return _content; }
- (NSArray *)layoutAttributesForElementsInRect:(NSRect)rect {
    NSMutableArray *found = [NSMutableArray array];
    for (NSArray *section in _items)
        for (NSCollectionViewLayoutAttributes *a in section)
            if (NSIntersectsRect(a.frame, rect)) [found addObject:a];
    for (NSDictionary *edges in @[ _headers ?: @{}, _footers ?: @{} ])
        for (NSIndexPath *path in edges)
            if (NSIntersectsRect([edges[path] frame], rect)) [found addObject:edges[path]];
    return found;
}
- (NSCollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path {
    if (path.length < 2 || path.section >= (NSInteger)_items.count || path.item >= (NSInteger)_items[(NSUInteger)path.section].count) return nil;
    return _items[(NSUInteger)path.section][(NSUInteger)path.item];
}
- (NSCollectionViewLayoutAttributes *)layoutAttributesForSupplementaryViewOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)path {
    return [kind isEqualToString:NSCollectionElementKindSectionHeader] ? _headers[path]
           : [kind isEqualToString:NSCollectionElementKindSectionFooter] ? _footers[path] : nil;
}
- (BOOL)shouldInvalidateLayoutForBoundsChange:(NSRect)bounds { return fabs([self _bn_size:bounds.size].width - _across) > 0.01; }
@end
