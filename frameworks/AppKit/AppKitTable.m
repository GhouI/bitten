/* NSTableView.
 *
 * A table asks its data source how many rows there are and shows those in
 * the visible part of its clip view: a row view per row with a view per
 * column when the delegate (or the nib) provides views, or cells drawn in
 * -drawRow:clipRect: otherwise. */
#import <objc/message.h>
#include <math.h>
#include <stdlib.h>
#import "AppKitTablePrivate.h"

NSString *const NSTableViewColumnDidResizeNotification = @"NSTableViewColumnDidResizeNotification";


NSString *const NSTableViewRowViewKey = @"NSTableViewRowViewKey";
NSString *const NSOutlineViewDisclosureButtonKey = @"NSOutlineViewDisclosureButtonKey";
NSString *const NSOutlineViewShowHideButtonKey = @"NSOutlineViewShowHideButtonKey";
NSNotificationName const NSTableViewSelectionIsChangingNotification = @"NSTableViewSelectionIsChangingNotification";
NSNotificationName const NSTableViewColumnDidMoveNotification = @"NSTableViewColumnDidMoveNotification";

/* ---- the table ---- */

@implementation NSTableView
/* AppKitTableEvents.m */
@dynamic selectedRow, selectedColumn, selectedRowIndexes, selectedColumnIndexes, numberOfSelectedRows,
    numberOfSelectedColumns, clickedRow, clickedColumn, editedRow, editedColumn;
@synthesize cornerView = _cornerView, allowsColumnReordering = _allowsColumnReordering, allowsColumnResizing = _allowsColumnResizing,
            allowsMultipleSelection = _allowsMultipleSelection, allowsEmptySelection = _allowsEmptySelection,
            allowsColumnSelection = _allowsColumnSelection, allowsTypeSelect = _allowsTypeSelect,
            usesAlternatingRowBackgroundColors = _usesAlternatingRowBackgroundColors, floatsGroupRows = _floatsGroupRows,
            usesAutomaticRowHeights = _usesAutomaticRowHeights, usesStaticContents = _usesStaticContents,
            autosaveTableColumns = _autosaveTableColumns, verticalMotionCanBeginDrag = _verticalMotionCanBeginDrag,
            rowActionsVisible = _rowActionsVisible, columnAutoresizingStyle = _columnAutoresizingStyle,
            selectionHighlightStyle = _selectionHighlightStyle, style = _style, rowSizeStyle = _rowSizeStyle,
            draggingDestinationFeedbackStyle = _draggingDestinationFeedbackStyle, gridStyleMask = _gridStyleMask,
            doubleAction = _doubleAction, autosaveName = _autosaveName, highlightedTableColumn = _highlightedTableColumn;

- (void)_bn_setUp {
    if (_columns) return;
    _columns = [NSMutableArray array];
    _selection = [NSMutableIndexSet indexSet];
    _columnSelection = [NSMutableIndexSet indexSet];
    _measured = [NSMutableDictionary dictionary];
    _rows = [NSMutableDictionary dictionary];
    _spare = [NSMutableDictionary dictionary];
    _nibs = [NSMutableDictionary dictionary];
    _lastSelected = _anchor = _clickedRow = _clickedColumn = _editedRow = _editedColumn = _dropRow = -1;
    _rowHeight = 20;
    _spacing = NSMakeSize(3, 2);
    _allowsEmptySelection = _allowsColumnReordering = _allowsColumnResizing = _allowsTypeSelect = _verticalMotionCanBeginDrag = YES;
    _columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
}
- (instancetype)initWithFrame:(NSRect)f {
    if (!(self = [super initWithFrame:f])) return nil;
    [self _bn_setUp];
    self.headerView = [[NSTableHeaderView alloc] initWithFrame:NSMakeRect(0, 0, f.size.width, 24)];
    return self;
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    free(_tops);
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return self.isEnabled; }

- (id)dataSource { return _dataSource; }
- (void)setDataSource:(id)d {
    _dataSource = d;
    [self _bn_forgetRows];
}
- (id)delegate { return _delegate; }
- (void)setDelegate:(id)d {
    _delegate = d;
    [self _bn_forgetRows];
}
- (NSTableHeaderView *)headerView { return _headerView; }
- (void)setHeaderView:(NSTableHeaderView *)v {
    if (v == _headerView) return;
    [_headerView removeFromSuperview];
    _headerView = v;
    if ([v respondsToSelector:@selector(setTableView:)]) v.tableView = self;
    [self.enclosingScrollView tile];
}
- (CGFloat)rowHeight { return _rowHeight; }
- (void)setRowHeight:(CGFloat)h {
    _rowHeight = h;
    [self _bn_heightsChanged];
}
- (NSSize)intercellSpacing { return _spacing; }
- (void)setIntercellSpacing:(NSSize)s {
    _spacing = s;
    [self _bn_heightsChanged];
}
- (NSColor *)backgroundColor { return _backgroundColor ?: [NSColor controlBackgroundColor]; }
- (void)setBackgroundColor:(NSColor *)c {
    _backgroundColor = c;
    self.needsDisplay = YES;
}
- (NSColor *)gridColor { return _gridColor ?: [NSColor gridColor]; }
- (void)setGridColor:(NSColor *)c {
    _gridColor = c;
    self.needsDisplay = YES;
}
- (BOOL)_bn_isSourceList {
    return _selectionHighlightStyle == NSTableViewSelectionHighlightStyleSourceList || _style == NSTableViewStyleSourceList;
}
/* How far in from the sides a source list marks a row. */
- (CGFloat)_bn_sideInset { return self._bn_isSourceList ? 8 : 0; }
- (NSInteger)effectiveStyle { return _style ? _style : NSTableViewStyleFullWidth; }
- (NSInteger)effectiveRowSizeStyle { return _rowSizeStyle; }
- (NSArray *)sortDescriptors { return _sortDescriptors ?: @[]; }
- (void)setSortDescriptors:(NSArray *)s {
    NSArray *old = self.sortDescriptors;
    _sortDescriptors = [s copy];
    if ([old isEqualToArray:self.sortDescriptors]) return;
    _headerView.needsDisplay = YES;
    id ds = _dataSource;
    SEL q = pick(self, @selector(tableView:sortDescriptorsDidChange:), @selector(outlineView:sortDescriptorsDidChange:));
    if ([ds respondsToSelector:q]) ((void (*)(id, SEL, id, id))objc_msgSend)(ds, q, self, old);
}
- (NSImage *)indicatorImageInTableColumn:(NSTableColumn *)c { return [_indicators objectForKey:c]; }
- (void)setIndicatorImage:(NSImage *)i inTableColumn:(NSTableColumn *)c {
    if (!c) return;
    if (!_indicators) _indicators = [NSMapTable strongToStrongObjectsMapTable];
    if (i) [_indicators setObject:i forKey:c];
    else [_indicators removeObjectForKey:c];
    _headerView.needsDisplay = YES;
}

/* ---- asking the data source and delegate ---- */

/* What the questions about a row name it by: its number, or an outline's item. */
- (void *)_bn_key:(NSInteger)row { return (void *)row; }
- (void)_bn_setBoundContent:(id)content {
    _bound = content;
    [self _bn_reload];
}
- (id)_bn_boundObject:(NSInteger)row {
    return [_bound isKindOfClass:[NSArray class]] && row >= 0 && row < (NSInteger)[_bound count] ? _bound[(NSUInteger)row] : nil;
}
- (NSArray<NSIndexPath *> *)_bn_selectedPaths { return @[]; }
- (void)_bn_selectPaths:(NSArray<NSIndexPath *> *)paths {}
- (NSInteger)_bn_countRows {
    id ds = _dataSource;
    if (_bound) return [_bound isKindOfClass:[NSArray class]] ? (NSInteger)[_bound count] : 0;
    return [ds respondsToSelector:@selector(numberOfRowsInTableView:)]
               ? ((NSInteger (*)(id, SEL, id))objc_msgSend)(ds, @selector(numberOfRowsInTableView:), self) : 0;
}
- (BOOL)_bn_ask:(SEL)q row:(NSInteger)row otherwise:(BOOL)otherwise {
    id d = _delegate;
    return [d respondsToSelector:q] ? ((BOOL (*)(id, SEL, id, void *))objc_msgSend)(d, q, self, [self _bn_key:row]) : otherwise;
}
- (BOOL)_bn_ask:(SEL)q column:(NSTableColumn *)c row:(NSInteger)row otherwise:(BOOL)otherwise {
    id d = _delegate;
    return [d respondsToSelector:q] ? ((BOOL (*)(id, SEL, id, id, void *))objc_msgSend)(d, q, self, c, [self _bn_key:row]) : otherwise;
}
- (BOOL)_bn_isGroup:(NSInteger)row {
    return [self _bn_ask:pick(self, @selector(tableView:isGroupRow:), @selector(outlineView:isGroupItem:)) row:row otherwise:NO];
}
- (id)_bn_valueOf:(NSTableColumn *)c row:(NSInteger)row {
    id ds = _dataSource;
    SEL q = pick(self, @selector(tableView:objectValueForTableColumn:row:), @selector(outlineView:objectValueForTableColumn:byItem:));
    id object = _bound ? [self _bn_boundObject:row] : nil;
    if (object && [c _bn_boundPath]) return [c _bn_boundValueOf:object];
    if (object && (_nibs.count || ![ds respondsToSelector:q])) return object;
    return [ds respondsToSelector:q] ? ((id (*)(id, SEL, id, id, void *))objc_msgSend)(ds, q, self, c, [self _bn_key:row]) : nil;
}
- (void)_bn_setValue:(id)v column:(NSTableColumn *)c row:(NSInteger)row {
    id ds = _dataSource;
    SEL q = pick(self, @selector(tableView:setObjectValue:forTableColumn:row:),
                 @selector(outlineView:setObjectValue:forTableColumn:byItem:));
    if (_bound && [c _bn_boundPath]) [[self _bn_boundObject:row] setValue:v forKeyPath:[c _bn_boundPath]];
    else if ([ds respondsToSelector:q]) ((void (*)(id, SEL, id, id, id, void *))objc_msgSend)(ds, q, self, v, c, [self _bn_key:row]);
}
- (SEL)_bn_viewQuestion {
    return pick(self, @selector(tableView:viewForTableColumn:row:), @selector(outlineView:viewForTableColumn:item:));
}
/* Views when the delegate makes them, or the nib has them to copy. */
- (BOOL)_bn_isViewBased { return _nibs.count || [_delegate respondsToSelector:[self _bn_viewQuestion]]; }
- (void)_bn_post:(NSString *)name method:(SEL)method info:(NSDictionary *)info {
    NSNotification *n = [NSNotification notificationWithName:name object:self userInfo:info];
    id d = _delegate;
    if ([d respondsToSelector:method]) ((void (*)(id, SEL, id))objc_msgSend)(d, method, n);
    [[NSNotificationCenter defaultCenter] postNotification:n];
}
- (void)_bn_tellColumn:(SEL)table outline:(SEL)outline column:(NSInteger)column {
    id d = _delegate;
    SEL q = pick(self, table, outline);
    if (column >= 0 && column < (NSInteger)_columns.count && [d respondsToSelector:q])
        ((void (*)(id, SEL, id, id))objc_msgSend)(d, q, self, _columns[(NSUInteger)column]);
}

/* ---- columns ---- */

- (NSArray<NSTableColumn *> *)tableColumns { return [_columns copy]; }
- (NSInteger)numberOfColumns { return (NSInteger)_columns.count; }
- (void)addTableColumn:(NSTableColumn *)c {
    if (!c || [_columns indexOfObjectIdenticalTo:c] != NSNotFound) return;
    [_columns addObject:c];
    c.tableView = self;
    [self _bn_columnsChanged];
}
- (void)removeTableColumn:(NSTableColumn *)c {
    if ([_columns indexOfObjectIdenticalTo:c] == NSNotFound) return;
    [_columns removeObjectIdenticalTo:c];
    c.tableView = nil;
    [self _bn_columnsChanged];
}
- (void)moveColumn:(NSInteger)from toColumn:(NSInteger)to {
    NSInteger n = (NSInteger)_columns.count;
    if (from == to || from < 0 || to < 0 || from >= n || to >= n) return;
    NSTableColumn *c = _columns[(NSUInteger)from];
    [_columns removeObjectAtIndex:(NSUInteger)from];
    [_columns insertObject:c atIndex:(NSUInteger)to];
    [self _bn_columnsChanged];
    BOOL outline = [self isKindOfClass:[NSOutlineView class]];
    [self _bn_post:outline ? NSOutlineViewColumnDidMoveNotification : NSTableViewColumnDidMoveNotification
            method:pick(self, @selector(tableViewColumnDidMove:), @selector(outlineViewColumnDidMove:))
              info:@{@"NSOldColumn" : @(from), @"NSNewColumn" : @(to)}];
}
- (BOOL)_bn_mayMoveColumn:(NSInteger)from to:(NSInteger)to {
    id d = _delegate;
    SEL q = pick(self, @selector(tableView:shouldReorderColumn:toColumn:), @selector(outlineView:shouldReorderColumn:toColumn:));
    return ![d respondsToSelector:q] || ((BOOL (*)(id, SEL, id, NSInteger, NSInteger))objc_msgSend)(d, q, self, from, to);
}
- (void)_bn_columnsChanged {
    [self _bn_dropRowViews];
    self.needsLayout = YES;
    self.needsDisplay = YES;
    _headerView.needsDisplay = YES;
}
- (void)_bn_postColumnResize:(NSTableColumn *)c from:(CGFloat)old {
    if (!_tiling) [self _bn_placeRows];
    _headerView.needsDisplay = YES;
    BOOL outline = [self isKindOfClass:[NSOutlineView class]];
    [self _bn_post:outline ? NSOutlineViewColumnDidResizeNotification : NSTableViewColumnDidResizeNotification
            method:pick(self, @selector(tableViewColumnDidResize:), @selector(outlineViewColumnDidResize:))
              info:@{@"NSTableColumn" : c, @"NSOldWidth" : @(old)}];
}
- (NSInteger)columnWithIdentifier:(NSString *)identifier {
    for (NSUInteger i = 0; i < _columns.count; i++)
        if ([_columns[i].identifier isEqualToString:identifier]) return (NSInteger)i;
    return -1;
}
- (NSTableColumn *)tableColumnWithIdentifier:(NSString *)identifier {
    NSInteger i = [self columnWithIdentifier:identifier];
    return i >= 0 ? _columns[(NSUInteger)i] : nil;
}
- (CGFloat)_bn_columnsWidth {
    CGFloat w = 0;
    for (NSTableColumn *c in _columns)
        if (!c.isHidden) w += c.width + _spacing.width;
    return w;
}
/* Shares a change of the visible width among the columns that resize. */
- (void)_bn_fitColumnsTo:(CGFloat)width style:(NSInteger)style {
    NSMutableArray<NSTableColumn *> *which = [NSMutableArray array];
    for (NSTableColumn *c in _columns)
        if (!c.isHidden && (c.resizingMask & NSTableColumnAutoresizingMask)) [which addObject:c];
    if (!which.count || style == NSTableViewNoColumnAutoresizing) return;
    CGFloat extra = width - [self _bn_columnsWidth];
    if (style == NSTableViewUniformColumnAutoresizingStyle) {
        while (which.count && fabs(extra) >= 1) {
            CGFloat before = extra;
            NSUInteger left = which.count;
            for (NSTableColumn *c in [which copy]) {
                CGFloat old = c.width;
                c.width = old + extra / left--;
                extra -= c.width - old;
            }
            if (extra == before) break;
        }
        return;
    }
    if (style == NSTableViewLastColumnOnlyAutoresizingStyle) which = [NSMutableArray arrayWithObject:which.lastObject];
    else if (style == NSTableViewFirstColumnOnlyAutoresizingStyle) which = [NSMutableArray arrayWithObject:which.firstObject];
    else if (style == NSTableViewReverseSequentialColumnAutoresizingStyle)
        which = [which.reverseObjectEnumerator.allObjects mutableCopy];
    for (NSTableColumn *c in which) {
        CGFloat old = c.width;
        c.width = old + extra;
        extra -= c.width - old;
        if (extra == 0) return;
    }
}
- (void)sizeLastColumnToFit {
    if (self._bn_clip) [self _bn_fitColumnsTo:self._bn_clip.bounds.size.width style:NSTableViewLastColumnOnlyAutoresizingStyle];
}
- (void)sizeToFit {
    if (self._bn_clip) [self _bn_fitColumnsTo:self._bn_clip.bounds.size.width style:NSTableViewUniformColumnAutoresizingStyle];
    [self tile];
}

/* ---- geometry ---- */

- (NSClipView *)_bn_clip {
    return [self.superview isKindOfClass:[NSClipView class]] ? (NSClipView *)self.superview : nil;
}
- (CGFloat)_bn_heightOf:(NSInteger)row {
    if (_usesAutomaticRowHeights && _measured[@(row)]) return _measured[@(row)].doubleValue;
    id d = _delegate;
    SEL q = pick(self, @selector(tableView:heightOfRow:), @selector(outlineView:heightOfRowByItem:));
    if ([d respondsToSelector:q]) {
        CGFloat h = ((CGFloat (*)(id, SEL, id, void *))objc_msgSend)(d, q, self, [self _bn_key:row]);
        if (h > 0) return h;
    }
    return _rowHeight > 0 ? _rowHeight : 17;
}
- (BOOL)_bn_heightsDiffer {
    return _usesAutomaticRowHeights ||
           [_delegate respondsToSelector:pick(self, @selector(tableView:heightOfRow:), @selector(outlineView:heightOfRowByItem:))];
}
- (void)_bn_count {
    if (_counted) return;
    _counted = YES;
    _count = MAX(0, [self _bn_countRows]);
    free(_tops);
    _tops = NULL;
}
/* The top of a row; that of the row after the last is the height of all. */
- (CGFloat)_bn_topOf:(NSInteger)row {
    [self _bn_count];
    if (![self _bn_heightsDiffer]) return row * ((_rowHeight > 0 ? _rowHeight : 17) + _spacing.height);
    if (!_tops) {
        NSInteger n = _count;
        CGFloat *tops = malloc(sizeof(CGFloat) * (size_t)(n + 1)), y = 0;
        for (NSInteger i = 0; i < n; i++) {
            tops[i] = y;
            y += [self _bn_heightOf:i] + _spacing.height;
        }
        tops[n] = y;
        if (_tops || n != _count) {     /* the delegate changed the rows while it was asked */
            free(tops);
            return y;
        }
        _tops = tops;
    }
    return _tops[MAX(0, MIN(row, _count))];
}
- (void)_bn_heightsChanged {
    free(_tops);
    _tops = NULL;
    self.needsLayout = YES;
    self.needsDisplay = YES;
}
- (NSInteger)numberOfRows {
    [self _bn_count];
    return _count;
}
- (NSRect)rectOfRow:(NSInteger)row {
    if (row < 0 || row >= self.numberOfRows) return NSZeroRect;
    CGFloat y = [self _bn_topOf:row];
    return NSMakeRect(0, y, self.bounds.size.width, [self _bn_topOf:row + 1] - y);
}
- (NSRect)rectOfColumn:(NSInteger)column {
    if (column < 0 || column >= (NSInteger)_columns.count || _columns[(NSUInteger)column].isHidden) return NSZeroRect;
    CGFloat x = 0;
    for (NSInteger i = 0; i < column; i++)
        if (!_columns[(NSUInteger)i].isHidden) x += _columns[(NSUInteger)i].width + _spacing.width;
    return NSMakeRect(x, 0, _columns[(NSUInteger)column].width + _spacing.width, self.bounds.size.height);
}
- (NSRect)frameOfCellAtColumn:(NSInteger)column row:(NSInteger)row {
    NSRect r = [self rectOfRow:row], c = [self rectOfColumn:column];
    if (NSIsEmptyRect(r)) return NSZeroRect;
    if (column >= 0 && NSIsEmptyRect(c)) return NSZeroRect;
    if (column < 0) c = r;      /* a group row's one cell */
    CGFloat side = self._bn_sideInset; /* cells keep inside the shape a chosen row has */
    if (side && c.origin.x < side) c.size.width -= side - c.origin.x, c.origin.x = side;
    if (side) c.size.width = MIN(c.size.width, NSMaxX(r) - side - c.origin.x);
    return NSMakeRect(c.origin.x + _spacing.width / 2, r.origin.y + _spacing.height / 2, MAX(0, c.size.width - _spacing.width),
                      MAX(0, r.size.height - _spacing.height));
}
- (NSInteger)rowAtPoint:(NSPoint)p {
    NSInteger n = self.numberOfRows;
    if (p.y < 0 || p.y >= [self _bn_topOf:n]) return -1;
    NSInteger lo = 0, hi = n - 1;
    while (lo < hi) {
        NSInteger mid = (lo + hi + 1) / 2;
        if ([self _bn_topOf:mid] <= p.y) lo = mid;
        else hi = mid - 1;
    }
    return n ? lo : -1;
}
- (NSRange)rowsInRect:(NSRect)r {
    NSInteger n = self.numberOfRows;
    CGFloat all = [self _bn_topOf:n];
    if (!n || r.size.height <= 0 || NSMaxY(r) <= 0 || NSMinY(r) >= all) return NSMakeRange(0, 0);
    NSInteger first = [self rowAtPoint:NSMakePoint(0, MAX(0, NSMinY(r)))], last = first;
    while (last + 1 < n && [self _bn_topOf:last + 1] < NSMaxY(r)) last++;
    return NSMakeRange((NSUInteger)first, (NSUInteger)(last - first + 1));
}
- (NSInteger)columnAtPoint:(NSPoint)p {
    for (NSInteger i = 0; i < (NSInteger)_columns.count; i++) {
        NSRect r = [self rectOfColumn:i];
        if (r.size.width > 0 && p.x >= NSMinX(r) && p.x < NSMaxX(r)) return i;
    }
    return -1;
}
- (NSIndexSet *)columnIndexesInRect:(NSRect)rect {
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (NSInteger i = 0; i < (NSInteger)_columns.count; i++) {
        NSRect r = [self rectOfColumn:i];
        if (r.size.width > 0 && NSMaxX(r) > NSMinX(rect) && NSMinX(r) < NSMaxX(rect)) [set addIndex:(NSUInteger)i];
    }
    return set;
}
- (NSSize)intrinsicContentSize {
    return self._bn_clip ? [super intrinsicContentSize] : NSMakeSize(NSViewNoIntrinsicMetric, [self _bn_topOf:self.numberOfRows]);
}

/* As large as its rows and columns, and at least as large as what shows it. */
- (void)tile {
    if (_tiling) return;
    _tiling = YES;
    NSClipView *clip = self._bn_clip;
    NSSize shown = clip ? clip.bounds.size : self.frame.size;
    if (clip && shown.width > 0 && _fittedTo != shown.width) {
        CGFloat was = _fittedTo;
        _fittedTo = shown.width;
        CGFloat w = [self _bn_columnsWidth];
        if (w < shown.width || (was > 0 && w <= was + 1)) [self _bn_fitColumnsTo:shown.width style:_columnAutoresizingStyle];
    }
    NSSize size = NSMakeSize(MAX(shown.width, [self _bn_columnsWidth]), MAX(shown.height, [self _bn_topOf:self.numberOfRows]));
    if (!NSEqualSizes(size, self.frame.size)) [self setFrameSize:size];
    if (_headerView) {
        NSRect h = NSMakeRect(0, 0, size.width, _headerView.frame.size.height);
        if (!NSEqualRects(h, _headerView.frame)) _headerView.frame = h;
    }
    if (clip) {
        NSPoint o = clip.bounds.origin, fit = [clip constrainBoundsRect:clip.bounds].origin;
        if (!NSEqualPoints(o, fit)) [clip scrollToPoint:fit];
        if ([clip.superview isKindOfClass:[NSScrollView class]]) [(NSScrollView *)clip.superview reflectScrolledClipView:clip];
    }
    _tiling = NO;
}
/* Columns that were fitted to the view fit another width too. */
- (NSSize)_bn_neededSize {
    if (!_counted) return self.frame.size;
    CGFloat w = [self _bn_columnsWidth];
    return NSMakeSize(_fittedTo > 0 && w <= _fittedTo + 1 ? 0 : w, [self _bn_topOf:_count]);
}
- (void)layout {
    [super layout];
    [self tile];
    [self _bn_fillRows];
}
/* The clip view scrolled, or changed size. */
- (void)_bn_clipChanged:(BOOL)resized {
    if (resized || !_counted) self.needsLayout = YES;
    else if (!_tiling) [self _bn_fillRows];
}

/* ---- row views ---- */

- (void)registerNib:(NSNib *)nib forIdentifier:(NSString *)identifier {
    if (!identifier) return;
    _nibs[identifier] = nib;
    [_spare removeObjectForKey:identifier];
}
- (NSDictionary *)registeredNibsByIdentifier { return [_nibs copy]; }
- (NSView *)makeViewWithIdentifier:(NSString *)identifier owner:(id)owner {
    if (!identifier) return nil;
    NSMutableArray<NSView *> *spare = _spare[identifier];
    NSView *v = spare.lastObject;
    if (v) {
        [spare removeLastObject];
        [v prepareForReuse];
        return v;
    }
    NSNib *nib = _nibs[identifier];
    NSArray *top = nil;
    if (![nib isKindOfClass:[NSNib class]] || ![nib instantiateWithOwner:owner topLevelObjects:&top]) return nil;
    for (id o in top)
        if ([o isKindOfClass:[NSView class]] && (!v || [((NSView *)o).identifier isEqualToString:identifier])) v = o;
    v.identifier = identifier;
    return v;
}
- (void)_bn_spare:(NSView *)v {
    NSString *identifier = v.identifier;
    if (!identifier.length) return;
    NSMutableArray *spare = _spare[identifier];
    if (!spare) _spare[identifier] = spare = [NSMutableArray array];
    if (spare.count < 64 && [spare indexOfObjectIdenticalTo:v] == NSNotFound) [spare addObject:v];
}
- (void)_bn_retire:(NSTableRowView *)rv row:(NSInteger)row {
    for (id c in rv->_cells)
        if (c != [NSNull null]) {
            [c removeFromSuperview];
            [self _bn_spare:c];
        }
    if (rv->_groupCell) {
        [rv->_groupCell removeFromSuperview];
        [self _bn_spare:rv->_groupCell];
    }
    [rv->_disclosure removeFromSuperview];
    rv->_cells = nil;
    rv->_groupCell = rv->_disclosure = nil;
    [rv removeFromSuperview];
    id d = _delegate;
    SEL q = pick(self, @selector(tableView:didRemoveRowView:forRow:), @selector(outlineView:didRemoveRowView:forRow:));
    if ([d respondsToSelector:q]) ((void (*)(id, SEL, id, id, NSInteger))objc_msgSend)(d, q, self, rv, row);
    [self _bn_spare:rv];
}
- (void)_bn_dropRowViews {
    NSDictionary<NSNumber *, NSTableRowView *> *rows = [_rows copy];
    [_rows removeAllObjects];
    for (NSNumber *row in rows) [self _bn_retire:rows[row] row:-1];
}
- (NSView *)_bn_makeCell:(NSTableColumn *)c row:(NSInteger)row {
    id d = _delegate, ds = _dataSource;
    SEL q = [self _bn_viewQuestion];
    NSView *v = [d respondsToSelector:q] ? ((NSView * (*)(id, SEL, id, id, void *))objc_msgSend)(d, q, self, c, [self _bn_key:row])
                                         : [self makeViewWithIdentifier:c.identifier owner:d];
    if (!v) return nil;
    v.translatesAutoresizingMaskIntoConstraints = YES;
    SEL value = pick(self, @selector(tableView:objectValueForTableColumn:row:), @selector(outlineView:objectValueForTableColumn:byItem:));
    if ([v respondsToSelector:@selector(setObjectValue:)] && (_bound || [ds respondsToSelector:value])) {
        /* a table bound to its content gives every cell the row's object */
        BOOL whole = _bound && [self infoForBinding:@"content"];
        [(id)v setObjectValue:whole ? [self _bn_boundObject:row] : [self _bn_valueOf:c row:row]];
    }
    return v;
}
- (void)_bn_styleRow:(NSTableRowView *)rv row:(NSInteger)row {
    rv.selectionHighlightStyle = self._bn_isSourceList ? NSTableViewSelectionHighlightStyleSourceList : _selectionHighlightStyle;
    NSArray<NSColor *> *stripes = _usesAlternatingRowBackgroundColors ? [NSColor alternatingContentBackgroundColors] : nil;
    if (stripes.count) rv.backgroundColor = stripes[(NSUInteger)row % stripes.count];
    rv.previousRowSelected = row > 0 && [_selection containsIndex:(NSUInteger)row - 1];
    rv.nextRowSelected = [_selection containsIndex:(NSUInteger)row + 1];
    rv.emphasized = self._bn_isEmphasized;
    rv.selected = [_selection containsIndex:(NSUInteger)row];
}
- (NSTableRowView *)_bn_makeRow:(NSInteger)row {
    id d = _delegate;
    SEL q = pick(self, @selector(tableView:rowViewForRow:), @selector(outlineView:rowViewForItem:));
    NSTableRowView *rv = [d respondsToSelector:q] ? ((id (*)(id, SEL, id, void *))objc_msgSend)(d, q, self, [self _bn_key:row]) : nil;
    if (!rv) rv = (NSTableRowView *)[self makeViewWithIdentifier:NSTableViewRowViewKey owner:d];
    if (![rv isKindOfClass:[NSTableRowView class]]) rv = [[NSTableRowView alloc] initWithFrame:NSZeroRect];
    if (!rv.identifier.length) rv.identifier = NSTableViewRowViewKey;
    rv.translatesAutoresizingMaskIntoConstraints = YES;
    rv.groupRowStyle = [self _bn_isGroup:row];
    _rows[@(row)] = rv;
    rv->_cells = [NSMutableArray array];
    if (rv.isGroupRowStyle && (rv->_groupCell = [self _bn_makeCell:nil row:row])) [rv addSubview:rv->_groupCell];
    /* A source list gives its headers their colour, whatever the nib says: VLC's say white. */
    if (rv->_groupCell && self._bn_isSourceList && [rv->_groupCell isKindOfClass:[NSTableCellView class]])
        ((NSTableCellView *)rv->_groupCell).textField.textColor = NSColor.secondaryLabelColor;
    for (NSTableColumn *c in _columns) {
        NSView *v = c.isHidden || rv.isGroupRowStyle ? nil : [self _bn_makeCell:c row:row];
        [rv->_cells addObject:v ?: (id)[NSNull null]];
        if (v) [rv addSubview:v];
    }
    if (!_columns.count && !rv->_groupCell) {       /* (rows of a table no one gave columns) */
        NSView *v = [self _bn_makeCell:nil row:row];
        if (v) [rv addSubview:rv->_groupCell = v];
    }
    [self _bn_decorateRow:rv row:row];
    [self _bn_styleRow:rv row:row];
    [self _bn_placeRow:rv row:row];
    [self addSubview:rv];
    if (_dropLine.superview == self) [self addSubview:_dropLine];
    SEL added = pick(self, @selector(tableView:didAddRowView:forRow:), @selector(outlineView:didAddRowView:forRow:));
    if ([d respondsToSelector:added]) ((void (*)(id, SEL, id, id, NSInteger))objc_msgSend)(d, added, self, rv, row);
    return rv;
}
- (void)_bn_decorateRow:(NSTableRowView *)rv row:(NSInteger)row {}
- (void)_bn_placeRow:(NSTableRowView *)rv row:(NSInteger)row {
    NSRect r = [self rectOfRow:row];
    BOOL resized = !NSEqualSizes(rv.frame.size, r.size);
    rv.frame = r;
    void (^place)(NSView *, NSInteger) = ^(NSView *v, NSInteger column) {
        NSRect f = [self frameOfCellAtColumn:column row:row];
        f.origin.y -= r.origin.y;
        if (!NSEqualRects(v.frame, f)) v.frame = f;
    };
    if (rv->_groupCell) place(rv->_groupCell, -1);
    for (NSUInteger i = 0; i < rv->_cells.count; i++)
        if (rv->_cells[i] != [NSNull null]) place(rv->_cells[i], (NSInteger)i);
    if (resized) bn_layout_tree(rv);
}
- (void)_bn_placeRows {
    [self tile];
    for (NSNumber *row in _rows.allKeys) [self _bn_placeRow:_rows[row] row:row.integerValue];
    self.needsDisplay = YES;
}
/* Has row views for the rows that show, and only them. */
- (void)_bn_fillRows {
    if (_filling || _updates) return;
    if (!self._bn_isViewBased) {
        if (_rows.count) [self _bn_dropRowViews];
        return;
    }
    _filling = YES;
    for (int pass = 0; pass < 3; pass++) {
        NSRange shown = [self rowsInRect:self._bn_clip ? self._bn_clip.documentVisibleRect : self.bounds];
        for (NSNumber *row in _rows.allKeys)
            if (!NSLocationInRange(row.unsignedIntegerValue, shown)) {
                NSTableRowView *rv = _rows[row];
                NSResponder *first = self.window.firstResponder;
                if (row.integerValue < _count && [first isKindOfClass:[NSView class]] && [(NSView *)first isDescendantOf:rv]) continue;
                [_rows removeObjectForKey:row];
                [self _bn_retire:rv row:row.integerValue];
            }
        BOOL remeasured = NO;
        for (NSUInteger row = shown.location; row < NSMaxRange(shown) && (NSInteger)row < _count; row++) {
            NSTableRowView *rv = _rows[@(row)];
            if (rv) [self _bn_placeRow:rv row:(NSInteger)row];
            else rv = [self _bn_makeRow:(NSInteger)row];
            if (!_usesAutomaticRowHeights) continue;
            CGFloat h = 0;
            for (NSView *v in rv.subviews) h = MAX(h, v == rv->_disclosure ? 0 : v.fittingSize.height);
            h = MAX(ceil(h), _rowHeight);
            if (h == [self _bn_heightOf:(NSInteger)row]) continue;
            _measured[@(row)] = @(h);
            remeasured = YES;
        }
        if (!remeasured) break;
        [self _bn_heightsChanged];
        [self tile];
        for (NSNumber *row in _rows.allKeys) [self _bn_placeRow:_rows[row] row:row.integerValue];
    }
    _filling = NO;
}
- (NSTableRowView *)rowViewAtRow:(NSInteger)row makeIfNecessary:(BOOL)make {
    if (row < 0 || row >= self.numberOfRows) return nil;
    if (!_rows[@(row)] && !_filling && self._bn_isViewBased) {
        [self tile];
        [self _bn_fillRows];
        if (!_rows[@(row)] && make) [self _bn_makeRow:row];
    }
    return _rows[@(row)];
}
- (NSView *)viewAtColumn:(NSInteger)column row:(NSInteger)row makeIfNecessary:(BOOL)make {
    return [[self rowViewAtRow:row makeIfNecessary:make] viewAtColumn:column];
}
- (NSInteger)rowForView:(NSView *)view {
    for (NSNumber *row in _rows)
        if ([view isDescendantOf:_rows[row]]) return row.integerValue;
    return -1;
}
- (NSInteger)columnForView:(NSView *)view {
    for (NSNumber *row in _rows) {
        NSTableRowView *rv = _rows[row];
        if (![view isDescendantOf:rv]) continue;
        for (NSUInteger i = 0; i < rv->_cells.count; i++)
            if (rv->_cells[i] != [NSNull null] && [view isDescendantOf:rv->_cells[i]]) return (NSInteger)i;
    }
    return -1;
}
- (void)enumerateAvailableRowViewsUsingBlock:(void (^)(NSTableRowView *, NSInteger))handler {
    for (NSNumber *row in [_rows.allKeys sortedArrayUsingSelector:@selector(compare:)])
        if (_rows[row]) handler(_rows[row], row.integerValue);
}

/* ---- loading ---- */

/* The rows are counted and made again when next needed. */
- (void)_bn_forgetRows {
    _counted = NO;
    free(_tops);
    _tops = NULL;
    [_measured removeAllObjects];
    self.needsLayout = YES;
    self.needsDisplay = YES;
}
- (void)_bn_reload {
    [self _bn_endCellEditing:NO];
    [self _bn_dropRowViews];
    [self _bn_forgetRows];
    _loading = YES;
    [self _bn_pruneSelection];
    _loading = NO;
    [self tile];
    if (!self.window) [self _bn_fillRows];
}
- (void)_bn_pruneSelection {
    NSUInteger n = (NSUInteger)self.numberOfRows;
    if (!_selection.count || _selection.lastIndex < n) return;
    NSMutableIndexSet *kept = [NSMutableIndexSet indexSet];
    [_selection enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i < n) [kept addIndex:i];
    }];
    [self _bn_select:kept];
}
- (void)reloadData { [self _bn_reload]; }
- (void)noteNumberOfRowsChanged {
    _counted = NO;
    [self _bn_pruneSelection];
    [self tile];
    self.needsLayout = YES;
    self.needsDisplay = YES;
}
- (void)reloadDataForRowIndexes:(NSIndexSet *)rows columnIndexes:(NSIndexSet *)columns {
    [rows enumerateIndexesUsingBlock:^(NSUInteger row, BOOL *stop) {
        NSTableRowView *rv = self->_rows[@(row)];
        if (!rv) return;
        void (^swap)(NSView *, NSView *) = ^(NSView *old, NSView *new) {
            if (old == new) return;
            [old removeFromSuperview];
            if (old) [self _bn_spare:old];
            if (new) [rv addSubview:new];
        };
        if (rv->_groupCell) {
            NSView *old = rv->_groupCell;
            rv->_groupCell = [self _bn_makeCell:rv.isGroupRowStyle ? nil : self->_columns.firstObject row:(NSInteger)row];
            swap(old, rv->_groupCell);
        }
        [columns enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stopColumns) {
            if (i >= rv->_cells.count) return;
            NSView *old = rv->_cells[i] == (id)[NSNull null] ? nil : rv->_cells[i], *new = [self _bn_makeCell:self->_columns[i] row:(NSInteger)row];
            rv->_cells[i] = new ?: (id)[NSNull null];
            swap(old, new);
        }];
        [self _bn_styleRow:rv row:(NSInteger)row];
        [self _bn_placeRow:rv row:(NSInteger)row];
        bn_layout_tree(rv);
    }];
    self.needsDisplay = YES;
}
- (void)noteHeightOfRowsWithIndexesChanged:(NSIndexSet *)rows {
    [rows enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) { [self->_measured removeObjectForKey:@(i)]; }];
    [self _bn_heightsChanged];
    [self _bn_placeRows];
}

/* ---- rows coming and going ---- */

- (void)beginUpdates { _updates++; }
- (void)endUpdates {
    if (_updates && --_updates) return;
    [self _bn_finishUpdate];
}
- (void)_bn_finishUpdate {
    self.needsLayout = YES;
    self.needsDisplay = YES;
    if (_updates) return;
    [self _bn_placeRows];
    if (_editor) _editor.frame = [self frameOfCellAtColumn:_editedColumn row:_editedRow];
    if (!self.window) [self _bn_fillRows];
}
/* Gives rows new numbers; one mapped to -1 is gone. */
- (void)_bn_renumber:(NSInteger (^)(NSInteger))to count:(NSInteger)count {
    NSDictionary<NSNumber *, NSTableRowView *> *rows = [_rows copy];
    [_rows removeAllObjects];
    for (NSNumber *row in rows) {
        NSInteger now = to(row.integerValue);
        if (now < 0 || _rows[@(now)]) [self _bn_retire:rows[row] row:-1];
        else _rows[@(now)] = rows[row];
    }
    NSMutableDictionary *measured = [NSMutableDictionary dictionary];
    for (NSNumber *row in _measured)
        if (to(row.integerValue) >= 0) measured[@(to(row.integerValue))] = _measured[row];
    _measured = measured;
    free(_tops);
    _tops = NULL;
    _count = count;
    _counted = YES;
    NSMutableIndexSet *selection = [NSMutableIndexSet indexSet];
    __block BOOL lost = NO;
    [_selection enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        NSInteger now = to((NSInteger)i);
        if (now >= 0) [selection addIndex:(NSUInteger)now];
        else lost = YES;
    }];
    NSInteger last = _lastSelected >= 0 ? to(_lastSelected) : -1;
    _anchor = _anchor >= 0 ? to(_anchor) : -1;
    if (lost) {
        [self _bn_select:selection];
    } else {
        _selection = selection;
        _lastSelected = last;
    }
    for (NSNumber *row in _rows) [self _bn_styleRow:_rows[row] row:row.integerValue];
    if (!_editor) return;
    NSInteger edited = to(_editedRow);
    if (edited >= 0) {
        _editedRow = edited;
    } else {
        [self _bn_endCellEditing:NO];
        [self.window makeFirstResponder:self];
    }
}
- (void)insertRowsAtIndexes:(NSIndexSet *)indexes withAnimation:(NSUInteger)animation {
    if (!indexes.count) return;
    NSInteger old = _counted ? _count : self.numberOfRows - (NSInteger)indexes.count;
    [self _bn_renumber:^NSInteger(NSInteger row) {
        __block NSInteger now = row;
        [indexes enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
            if ((NSInteger)i <= now) now++;
            else *stop = YES;
        }];
        return now;
    } count:MAX(0, old) + (NSInteger)indexes.count];
    [self _bn_finishUpdate];
}
- (void)removeRowsAtIndexes:(NSIndexSet *)indexes withAnimation:(NSUInteger)animation {
    if (!indexes.count) return;
    NSInteger old = _counted ? _count : self.numberOfRows + (NSInteger)indexes.count;
    [self _bn_renumber:^NSInteger(NSInteger row) {
        if ([indexes containsIndex:(NSUInteger)row]) return -1;
        __block NSInteger before = 0;
        [indexes enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
            if ((NSInteger)i < row) before++;
            else *stop = YES;
        }];
        return row - before;
    } count:MAX(0, old - (NSInteger)indexes.count)];
    [self _bn_finishUpdate];
}
- (void)moveRowAtIndex:(NSInteger)from toIndex:(NSInteger)to {
    if (from == to) return;
    [self _bn_renumber:^NSInteger(NSInteger row) {
        if (row == from) return to;
        if (from < to) return row > from && row <= to ? row - 1 : row;
        return row >= to && row < from ? row + 1 : row;
    } count:self.numberOfRows];
    [self _bn_finishUpdate];
}
- (NSIndexSet *)hiddenRowIndexes { return [NSIndexSet indexSet]; }
- (void)hideRowsAtIndexes:(NSIndexSet *)i withAnimation:(NSUInteger)a {}
- (void)unhideRowsAtIndexes:(NSIndexSet *)i withAnimation:(NSUInteger)a {}
@end
