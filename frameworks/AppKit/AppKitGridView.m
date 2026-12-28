/* NSGridView with its rows, columns and cells. */
#import <AppKit/AppKit.h>
#import "AppKitControlsPrivate.h"

@interface NSGridCell : NSObject
@property (strong) NSView *contentView;
@property NSInteger xPlacement;
@property NSInteger yPlacement;
@property NSInteger rowAlignment;
@property (strong) NSArray *customPlacementConstraints;
@end
@implementation NSGridCell
+ (NSView *)emptyContentView {
    static NSView *empty;
    if (!empty) empty = [[NSView alloc] initWithFrame:NSZeroRect];
    return empty;
}
@end

@interface NSGridRow : NSObject
@property (weak) NSGridView *gridView;
@property (strong) NSMutableArray<NSGridCell *> *cells;
@property NSInteger yPlacement;
@property NSInteger rowAlignment;
@property CGFloat height;
@property CGFloat topPadding;
@property CGFloat bottomPadding;
@property (nonatomic, getter=isHidden) BOOL hidden;
- (NSGridCell *)cellAtIndex:(NSInteger)index;
- (void)mergeCellsInRange:(NSRange)range;
@end
@implementation NSGridRow
- (instancetype)init {
    if ((self = [super init])) _cells = [NSMutableArray array];
    return self;
}
- (void)setHidden:(BOOL)hidden {
    _hidden = hidden;
    NSView *empty = [NSGridCell emptyContentView];
    for (NSGridCell *cell in _cells) {
        if (cell.contentView && cell.contentView != empty) cell.contentView.hidden = hidden;
    }
}
- (NSInteger)numberOfCells { return (NSInteger)_cells.count; }
- (NSGridCell *)cellAtIndex:(NSInteger)index {
    return (index >= 0 && index < (NSInteger)_cells.count) ? _cells[(NSUInteger)index] : nil;
}
- (void)mergeCellsInRange:(NSRange)range {}
@end

@interface NSGridColumn : NSObject
@property (weak) NSGridView *gridView;
@property NSInteger xPlacement;
@property CGFloat width;
@property CGFloat leadingPadding;
@property CGFloat trailingPadding;
@property (nonatomic, getter=isHidden) BOOL hidden;
@end
@implementation NSGridColumn
@end

@interface BNGridState : NSObject {
  @public
    NSMutableArray<NSGridRow *> *rows;
    NSMutableArray<NSGridColumn *> *columns;
    CGFloat rowSpacing, columnSpacing;
    NSInteger xPlacement, yPlacement, rowAlignment;
}
@end
@implementation BNGridState
- (instancetype)init {
    if ((self = [super init])) {
        rows = [NSMutableArray array];
        columns = [NSMutableArray array];
        rowSpacing = 6; columnSpacing = 6;
    }
    return self;
}
@end
static const char kGridKey;

@implementation NSGridView (BittenGridView)
- (BNGridState *)_bn_gr { return assoc_box(self, &kGridKey, [BNGridState class]); }
+ (instancetype)gridViewWithNumberOfColumns:(NSInteger)cols rows:(NSInteger)rows {
    NSGridView *g = [[self alloc] initWithFrame:NSZeroRect];
    for (NSInteger r = 0; r < rows; r++) {
        NSMutableArray *views = [NSMutableArray array];
        for (NSInteger c = 0; c < cols; c++) [views addObject:[NSGridCell emptyContentView]];
        [g addRowWithViews:views];
    }
    return g;
}
+ (instancetype)gridViewWithViews:(NSArray<NSArray<NSView *> *> *)rows {
    NSGridView *g = [[self alloc] initWithFrame:NSZeroRect];
    for (NSArray<NSView *> *r in rows) [g addRowWithViews:r];
    return g;
}
- (NSInteger)numberOfRows { return (NSInteger)self._bn_gr->rows.count; }
- (NSInteger)numberOfColumns { return (NSInteger)self._bn_gr->columns.count; }
- (CGFloat)rowSpacing { return self._bn_gr->rowSpacing; }
- (void)setRowSpacing:(CGFloat)s { self._bn_gr->rowSpacing = s; }
- (CGFloat)columnSpacing { return self._bn_gr->columnSpacing; }
- (void)setColumnSpacing:(CGFloat)s { self._bn_gr->columnSpacing = s; }
- (NSInteger)xPlacement { return self._bn_gr->xPlacement; }
- (void)setXPlacement:(NSInteger)p { self._bn_gr->xPlacement = p; }
- (NSInteger)yPlacement { return self._bn_gr->yPlacement; }
- (void)setYPlacement:(NSInteger)p { self._bn_gr->yPlacement = p; }
- (NSInteger)rowAlignment { return self._bn_gr->rowAlignment; }
- (void)setRowAlignment:(NSInteger)a { self._bn_gr->rowAlignment = a; }
- (NSGridRow *)addRowWithViews:(NSArray<NSView *> *)views {
    return [self insertRowAtIndex:self.numberOfRows withViews:views];
}
- (NSGridRow *)insertRowAtIndex:(NSInteger)index withViews:(NSArray<NSView *> *)views {
    BNGridState *s = self._bn_gr;
    NSGridRow *row = [NSGridRow new];
    row.gridView = self;
    while ((NSInteger)s->columns.count < (NSInteger)views.count) {
        NSGridColumn *col = [NSGridColumn new];
        col.gridView = self;
        [s->columns addObject:col];
    }
    for (NSView *v in views) {
        NSGridCell *cell = [NSGridCell new];
        if (v && v != [NSGridCell emptyContentView]) {
            cell.contentView = v;
            if (v.superview != self) [self addSubview:v];
        }
        [row.cells addObject:cell];
    }
    if (index < 0) index = 0;
    if (index > (NSInteger)s->rows.count) index = (NSInteger)s->rows.count;
    [s->rows insertObject:row atIndex:(NSUInteger)index];
    return row;
}
- (void)removeRowAtIndex:(NSInteger)index {
    BNGridState *s = self._bn_gr;
    if (index < 0 || index >= (NSInteger)s->rows.count) return;
    for (NSGridCell *c in s->rows[(NSUInteger)index].cells) [c.contentView removeFromSuperview];
    [s->rows removeObjectAtIndex:(NSUInteger)index];
}
- (NSGridRow *)rowAtIndex:(NSInteger)index {
    BNGridState *s = self._bn_gr;
    return (index >= 0 && index < (NSInteger)s->rows.count) ? s->rows[(NSUInteger)index] : nil;
}
- (NSGridColumn *)columnAtIndex:(NSInteger)index {
    BNGridState *s = self._bn_gr;
    return (index >= 0 && index < (NSInteger)s->columns.count) ? s->columns[(NSUInteger)index] : nil;
}
- (NSGridCell *)cellAtColumnIndex:(NSInteger)col rowIndex:(NSInteger)row {
    return [[self rowAtIndex:row] cellAtIndex:col];
}
- (void)mergeCellsInHorizontalRange:(NSRange)hr verticalRange:(NSRange)vr {}
@end
