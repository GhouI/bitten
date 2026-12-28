/* NSTableView, NSOutlineView and their parts.
 *
 * A table asks its data source how many rows there are and shows those in
 * the visible part of its clip view: a row view per row with a view per
 * column when the delegate (or the nib) provides views, or cells drawn in
 * -drawRow:clipRect: otherwise. An outline is a table whose rows are the
 * expanded part of a tree; what it asks goes to the outlineView: forms of
 * the same questions, with the item where a table passes the row. */
#import <AppKit/AppKit.h>
#import <AppKit/AppKitDragging.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdlib.h>
#import "AppKitFieldEditor.h"

extern void bn_layout_tree(NSView *root);

@interface NSView (BittenTables)
- (nullable instancetype)initWithCoder:(NSCoder *)c;
- (void)prepareForReuse;
@end
@interface NSCell (BittenTables)
@property NSInteger backgroundStyle;
@end
@interface NSColor (BittenTables)
+ (NSArray<NSColor *> *)alternatingContentBackgroundColors;
@end
@interface NSObject (BittenSorting)
- (id)reversedSortDescriptor;
@end

NSString *const NSTableViewRowViewKey = @"NSTableViewRowViewKey";
NSString *const NSOutlineViewDisclosureButtonKey = @"NSOutlineViewDisclosureButtonKey";
NSString *const NSOutlineViewShowHideButtonKey = @"NSOutlineViewShowHideButtonKey";
NSNotificationName const NSTableViewSelectionIsChangingNotification = @"NSTableViewSelectionIsChangingNotification";
NSNotificationName const NSTableViewColumnDidMoveNotification = @"NSTableViewColumnDidMoveNotification";

/* ---- columns ---- */

@interface NSTableView ()
- (void)_bn_columnsChanged;
- (void)_bn_postColumnResize:(NSTableColumn *)column from:(CGFloat)old;
- (void)_bn_clipChanged:(BOOL)resized;
- (BOOL)_bn_isEmphasized;
@end

@implementation NSTableColumn {
    NSString *_identifier, *_title;
    CGFloat _width, _minWidth, _maxWidth;
    BOOL _hidden;
    id _headerCell, _dataCell;
}
@synthesize headerToolTip = _headerToolTip, tableView = _tableView, resizingMask = _resizingMask, editable = _editable,
            sortDescriptorPrototype = _sortDescriptorPrototype;
- (instancetype)init { return [self initWithIdentifier:@""]; }
- (instancetype)initWithIdentifier:(NSString *)identifier {
    if ((self = [super init])) {
        _identifier = [identifier copy] ?: @"";
        _title = @"";
        _width = 100;
        _minWidth = 10;
        _maxWidth = 10000;
        _editable = YES;
        _resizingMask = NSTableColumnAutoresizingMask | NSTableColumnUserResizingMask;
    }
    return self;
}
- (NSString *)identifier { return _identifier; }
- (void)setIdentifier:(NSString *)i { _identifier = [i copy] ?: @""; }
- (NSString *)title { return _title; }
- (void)setTitle:(NSString *)t {
    _title = [t copy] ?: @"";
    if (_headerCell) ((NSCell *)_headerCell).stringValue = _title;
    _tableView.headerView.needsDisplay = YES;
}
- (CGFloat)width { return _width; }
- (void)setWidth:(CGFloat)w {
    w = MAX(_minWidth, MIN(w, _maxWidth));
    if (w == _width) return;
    CGFloat old = _width;
    _width = w;
    [_tableView _bn_postColumnResize:self from:old];
}
- (CGFloat)minWidth { return _minWidth; }
- (void)setMinWidth:(CGFloat)w {
    _minWidth = w;
    if (_width < w) self.width = w;
}
- (CGFloat)maxWidth { return _maxWidth; }
- (void)setMaxWidth:(CGFloat)w {
    _maxWidth = w;
    if (_width > w) self.width = w;
}
- (BOOL)isHidden { return _hidden; }
- (void)setHidden:(BOOL)h {
    if (h == _hidden) return;
    _hidden = h;
    [_tableView _bn_columnsChanged];
}
- (id)headerCell {
    if (!_headerCell) _headerCell = [[NSTableHeaderCell alloc] initTextCell:_title];
    return _headerCell;
}
- (void)setHeaderCell:(id)c {
    _headerCell = c;
    _tableView.headerView.needsDisplay = YES;
}
- (id)dataCell {
    if (!_dataCell) {
        NSTextFieldCell *cell = [[NSTextFieldCell alloc] initTextCell:@""];
        cell.editable = YES;
        cell.lineBreakMode = NSLineBreakByTruncatingTail;
        _dataCell = cell;
    }
    return _dataCell;
}
- (void)setDataCell:(id)c {
    _dataCell = c;
    _tableView.needsDisplay = YES;
}
- (id)dataCellForRow:(NSInteger)row { return self.dataCell; }
- (void)sizeToFit {
    CGFloat w = ceil([self.headerCell cellSize].width) + 4;
    _minWidth = MIN(_minWidth, w);
    _maxWidth = MAX(_maxWidth, w);
    self.width = w;
}
@end

/* ---- headers ---- */

@implementation NSTableHeaderCell
- (instancetype)initTextCell:(NSString *)s {
    if ((self = [super initTextCell:s])) {
        self.font = [NSFont systemFontOfSize:11];
        self.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    return self;
}
- (NSColor *)textColor { return [super textColor] ?: [NSColor headerTextColor]; }
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view { [self drawInteriorWithFrame:frame inView:view]; }
- (NSRect)titleRectForBounds:(NSRect)r {
    CGFloat h = MIN(r.size.height, ceil(self.attributedStringValue.size.height));
    return NSMakeRect(r.origin.x + 4, floor(NSMidY(r) - h / 2), MAX(0, r.size.width - 8), h);
}
- (NSRect)sortIndicatorRectForBounds:(NSRect)r { return NSMakeRect(NSMaxX(r) - 14, floor(NSMidY(r)) - 3, 9, 6); }
- (void)drawSortIndicatorWithFrame:(NSRect)frame inView:(NSView *)view ascending:(BOOL)up priority:(NSInteger)priority {
    if (priority) return;
    NSRect r = [self sortIndicatorRectForBounds:frame];
    CGFloat base = up == view.isFlipped ? NSMaxY(r) : NSMinY(r), tip = up == view.isFlipped ? NSMinY(r) : NSMaxY(r);
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(NSMinX(r), base)];
    [p lineToPoint:NSMakePoint(NSMidX(r), tip)];
    [p lineToPoint:NSMakePoint(NSMaxX(r), base)];
    p.lineWidth = 1.5;
    [[NSColor secondaryLabelColor] setStroke];
    [p stroke];
}
@end

@interface NSTableView (BittenBindings)
- (void)_bn_pushSelection;
- (void)_bn_pushSorting;
@end
@interface NSTableColumn (BittenBindings)
- (NSString *)_bn_boundPath;
- (id)_bn_boundValueOf:(id)object;
- (id)_bn_boundContent;
@end

@interface NSTableView (BittenHeaderClicks)
- (void)_bn_headerClicked:(NSInteger)column;
- (void)_bn_tellColumn:(SEL)table outline:(SEL)outline column:(NSInteger)column;
- (BOOL)_bn_mayMoveColumn:(NSInteger)from to:(NSInteger)to;
@end

@implementation NSTableHeaderView {
    NSInteger _pressed;
}
@synthesize tableView = _tableView, draggedColumn = _draggedColumn, resizedColumn = _resizedColumn, draggedDistance = _draggedDistance;
- (instancetype)initWithFrame:(NSRect)f {
    if ((self = [super initWithFrame:f])) _pressed = _draggedColumn = _resizedColumn = -1;
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if ((self = [super initWithCoder:c])) _pressed = _draggedColumn = _resizedColumn = -1;
    return self;
}
- (BOOL)isFlipped { return YES; }
- (NSRect)headerRectOfColumn:(NSInteger)column {
    NSRect r = [_tableView rectOfColumn:column];
    return NSIsEmptyRect(r) ? NSZeroRect : NSMakeRect(r.origin.x, 0, r.size.width, self.bounds.size.height);
}
- (NSInteger)columnAtPoint:(NSPoint)p { return NSPointInRect(p, self.bounds) ? [_tableView columnAtPoint:NSMakePoint(p.x, 0)] : -1; }
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    [[NSColor controlBackgroundColor] setFill];
    NSRectFill(b);
    NSArray<NSTableColumn *> *columns = _tableView.tableColumns;
    id first = _tableView.sortDescriptors.firstObject;
    for (NSUInteger i = 0; i < columns.count; i++) {
        NSRect r = [self headerRectOfColumn:(NSInteger)i];
        if (NSIsEmptyRect(r)) continue;
        if ((NSInteger)i == _pressed || columns[i] == _tableView.highlightedTableColumn) {
            [[NSColor colorWithWhite:0.5 alpha:0.15] setFill];
            NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
        }
        NSCell *cell = columns[i].headerCell;
        id sort = columns[i].sortDescriptorPrototype;
        NSImage *image = [_tableView indicatorImageInTableColumn:columns[i]];
        BOOL sorted = !image && sort && [[sort valueForKey:@"key"] isEqual:[first valueForKey:@"key"]];
        NSRect text = r;
        if (image || sorted) text.size.width = MAX(0, text.size.width - 14);
        [cell drawWithFrame:text inView:self];
        if (image)
            [image drawInRect:NSMakeRect(NSMaxX(r) - 16, NSMidY(r) - 5, 10, 10)];
        else if (sorted && [cell isKindOfClass:[NSTableHeaderCell class]])
            [(NSTableHeaderCell *)cell drawSortIndicatorWithFrame:r inView:self ascending:[[first valueForKey:@"ascending"] boolValue]
                                                         priority:0];
        [[NSColor separatorColor] setFill];
        NSRectFillUsingOperation(NSMakeRect(NSMaxX(r) - 1, 4, 1, b.size.height - 8), NSCompositingOperationSourceOver);
    }
    [[NSColor separatorColor] setFill];
    NSRectFillUsingOperation(NSMakeRect(0, b.size.height - 1, b.size.width, 1), NSCompositingOperationSourceOver);
}
/* The column whose right edge is under a point, when it can be resized. */
- (NSInteger)_bn_edgeAt:(NSPoint)p {
    if (!_tableView.allowsColumnResizing) return -1;
    NSArray<NSTableColumn *> *columns = _tableView.tableColumns;
    for (NSInteger i = (NSInteger)columns.count - 1; i >= 0; i--) {
        NSRect r = [self headerRectOfColumn:i];
        if (!NSIsEmptyRect(r) && fabs(NSMaxX(r) - p.x) <= 3)
            return columns[(NSUInteger)i].resizingMask & NSTableColumnUserResizingMask ? i : -1;
    }
    return -1;
}
- (void)mouseDown:(NSEvent *)event {
    NSTableView *table = _tableView;
    NSPoint start = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger edge = [self _bn_edgeAt:start], column = edge >= 0 ? -1 : [self columnAtPoint:start];
    if (!table.isEnabled || (edge < 0 && column < 0)) return;
    CGFloat width = edge >= 0 ? table.tableColumns[(NSUInteger)edge].width : 0;
    BOOL moved = NO;
    _resizedColumn = edge;
    _pressed = column;
    self.needsDisplay = YES;
    if (column >= 0)
        [table _bn_tellColumn:@selector(tableView:mouseDownInHeaderOfTableColumn:)
                      outline:@selector(outlineView:mouseDownInHeaderOfTableColumn:) column:column];
    for (;;) {
        NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged untilDate:[NSDate distantFuture]
                                           inMode:NSEventTrackingRunLoopMode dequeue:YES];
        NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
        if (!e || e.type == NSEventTypeLeftMouseUp) {
            if (column >= 0 && !moved && [self columnAtPoint:p] == column) [table _bn_headerClicked:column];
            break;
        }
        if (edge >= 0) {
            table.tableColumns[(NSUInteger)edge].width = width + p.x - start.x;
        } else if (table.allowsColumnReordering && (moved || fabs(p.x - start.x) > 5)) {
            moved = YES;
            _draggedColumn = column;
            _draggedDistance = p.x - start.x;
            NSInteger over = [table columnAtPoint:NSMakePoint(p.x, 0)];
            if (over >= 0 && over != column && [table _bn_mayMoveColumn:column to:over]) {
                [table moveColumn:column toColumn:over];
                _pressed = _draggedColumn = column = over;
                start = p;
            }
        }
    }
    if (moved)
        [table _bn_tellColumn:@selector(tableView:didDragTableColumn:) outline:@selector(outlineView:didDragTableColumn:)
                       column:column];
    _pressed = _draggedColumn = _resizedColumn = -1;
    _draggedDistance = 0;
    self.needsDisplay = YES;
}
- (NSMenu *)menuForEvent:(NSEvent *)event { return self.menu; }
@end

/* ---- cell and row views ---- */

static void set_background_style(NSView *v, NSInteger style) {
    for (NSView *s in v.subviews) {
        if ([s isKindOfClass:[NSTextField class]]) [(NSTextField *)s _bn_setOnSelection:style == 1];
        else if ([s isKindOfClass:[NSTableCellView class]]) ((NSTableCellView *)s).backgroundStyle = style;
        else set_background_style(s, style);
    }
}

@implementation NSTableCellView
@synthesize textField = _textField, imageView = _imageView, objectValue = _objectValue, backgroundStyle = _backgroundStyle,
            rowSizeStyle = _rowSizeStyle;
- (void)setBackgroundStyle:(NSInteger)s {
    _backgroundStyle = s;
    set_background_style(self, s);
}
- (NSArray *)draggingImageComponents { return @[]; }
@end

@implementation NSTableRowView {
    @public
    NSMutableArray *_cells;     /* per column of the table: its view, or NSNull */
    NSView *_groupCell, *_disclosure;
    BOOL _onceAdded;
}
@synthesize selectionHighlightStyle = _selectionHighlightStyle, draggingDestinationFeedbackStyle = _draggingDestinationFeedbackStyle,
            emphasized = _emphasized, groupRowStyle = _groupRowStyle, selected = _selected, previousRowSelected = _previousRowSelected,
            nextRowSelected = _nextRowSelected, floating = _floating, targetForDropOperation = _targetForDropOperation,
            indentationForDropOperation = _indentationForDropOperation, backgroundColor = _backgroundColor;
- (BOOL)isFlipped { return YES; }
- (void)_bn_restyle {
    NSInteger style = self.interiorBackgroundStyle;
    for (NSView *v in self.subviews) {
        if ([v isKindOfClass:[NSTableCellView class]]) ((NSTableCellView *)v).backgroundStyle = style;
        else if ([v isKindOfClass:[NSTextField class]]) [(NSTextField *)v _bn_setOnSelection:style == 1];
    }
    self.needsDisplay = YES;
}
- (void)setSelected:(BOOL)b {
    _selected = b;
    [self _bn_restyle];
}
- (void)setEmphasized:(BOOL)b {
    _emphasized = b;
    [self _bn_restyle];
}
- (void)setSelectionHighlightStyle:(NSInteger)s {
    _selectionHighlightStyle = s;
    [self _bn_restyle];
}
- (void)setTargetForDropOperation:(BOOL)b {
    _targetForDropOperation = b;
    self.needsDisplay = YES;
}
- (void)setBackgroundColor:(NSColor *)c {
    _backgroundColor = [c copy];
    self.needsDisplay = YES;
}
- (NSColor *)backgroundColor { return _backgroundColor ?: [NSColor clearColor]; }
- (NSInteger)interiorBackgroundStyle {
    return _selected && _emphasized && _selectionHighlightStyle != NSTableViewSelectionHighlightStyleNone;
}
- (NSInteger)numberOfColumns { return (NSInteger)_cells.count; }
- (NSView *)viewAtColumn:(NSInteger)column {
    if (_groupCell) return column == 0 ? _groupCell : nil;
    if (column < 0 || column >= (NSInteger)_cells.count) return nil;
    id v = _cells[(NSUInteger)column];
    return v == [NSNull null] ? nil : v;
}
- (void)drawRect:(NSRect)dirty {
    [self drawBackgroundInRect:dirty];
    if (_selected && _selectionHighlightStyle != NSTableViewSelectionHighlightStyleNone) [self drawSelectionInRect:dirty];
    [self drawSeparatorInRect:dirty];
    if (_targetForDropOperation) [self drawDraggingDestinationFeedbackInRect:dirty];
}
- (void)drawBackgroundInRect:(NSRect)dirty {
    if (!_backgroundColor || _backgroundColor.alphaComponent <= 0) return;
    [_backgroundColor setFill];
    NSRectFillUsingOperation(self.bounds, NSCompositingOperationSourceOver);
}
- (void)drawSelectionInRect:(NSRect)dirty {
    [(_emphasized ? [NSColor selectedContentBackgroundColor] : [NSColor unemphasizedSelectedContentBackgroundColor]) setFill];
    if (_selectionHighlightStyle == NSTableViewSelectionHighlightStyleSourceList)
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 8, 0) xRadius:5 yRadius:5] fill];
    else
        NSRectFillUsingOperation(self.bounds, NSCompositingOperationSourceOver);
}
- (void)drawSeparatorInRect:(NSRect)dirty {
    if (![self.superview isKindOfClass:[NSTableView class]]) return;
    NSTableView *table = (NSTableView *)self.superview;
    NSUInteger mask = table.gridStyleMask;
    NSRect b = self.bounds;
    [table.gridColor setFill];
    if (mask & (NSTableViewSolidHorizontalGridLineMask | NSTableViewDashedHorizontalGridLineMask))
        NSRectFillUsingOperation(NSMakeRect(0, b.size.height - 1, b.size.width, 1), NSCompositingOperationSourceOver);
    if (mask & NSTableViewSolidVerticalGridLineMask)
        for (NSInteger i = 0; i < table.numberOfColumns; i++) {
            NSRect r = [table rectOfColumn:i];
            if (!NSIsEmptyRect(r))
                NSRectFillUsingOperation(NSMakeRect(NSMaxX(r) - 1, 0, 1, b.size.height), NSCompositingOperationSourceOver);
        }
}
- (void)drawDraggingDestinationFeedbackInRect:(NSRect)dirty {
    [[NSColor selectedContentBackgroundColor] setStroke];
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 2, 1) xRadius:4 yRadius:4];
    p.lineWidth = 2;
    [p stroke];
}
@end

/* The triangle that opens and closes an item. */
@interface BNDisclosureButton : NSButton
@end
@implementation BNDisclosureButton
- (BOOL)acceptsFirstResponder { return NO; }
- (void)drawRect:(NSRect)dirty {
    NSPoint c = NSMakePoint(NSMidX(self.bounds), NSMidY(self.bounds));
    NSBezierPath *p = [NSBezierPath bezierPath];
    if (self.state == NSControlStateValueOn) {
        [p moveToPoint:NSMakePoint(c.x - 4, c.y - 2)];
        [p lineToPoint:NSMakePoint(c.x, c.y + 2)];
        [p lineToPoint:NSMakePoint(c.x + 4, c.y - 2)];
    } else {
        [p moveToPoint:NSMakePoint(c.x - 2, c.y - 4)];
        [p lineToPoint:NSMakePoint(c.x + 2, c.y)];
        [p lineToPoint:NSMakePoint(c.x - 2, c.y + 4)];
    }
    p.lineWidth = 1.5;
    [[NSColor secondaryLabelColor] setStroke];
    [p stroke];
}
@end

/* Where a drop would go: a line between rows. */
@interface BNDropLine : NSView
@end
@implementation BNDropLine
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)dirty {
    [[NSColor selectedContentBackgroundColor] setFill];
    NSRectFill(self.bounds);
}
@end

/* Edits a cell of a cell-based table. */
@interface BNCellEditor : NSTextField
@end
@implementation BNCellEditor
@end

/* ---- the table ---- */

static SEL pick(NSTableView *t, SEL table, SEL outline) { return [t isKindOfClass:[NSOutlineView class]] ? outline : table; }

@implementation NSTableView {
    @public
    __weak id _dataSource, _delegate;
    NSMutableArray<NSTableColumn *> *_columns;
    NSMutableIndexSet *_selection, *_columnSelection;
    NSInteger _lastSelected, _anchor, _count, _clickedRow, _clickedColumn;
    BOOL _loading, _counted, _tiling, _filling, _awaitingFill;
    CGFloat *_tops;                     /* where each row starts, when they differ in height; _count + 1 of them */
    NSMutableDictionary<NSNumber *, NSNumber *> *_measured;     /* automatic row heights */
    NSMutableDictionary<NSNumber *, NSTableRowView *> *_rows;
    NSMutableDictionary<NSString *, NSMutableArray<NSView *> *> *_spare;
    NSMutableDictionary<NSString *, NSNib *> *_nibs;
    NSMapTable *_indicators;
    NSTableHeaderView *_headerView;
    CGFloat _rowHeight, _fittedTo;
    NSSize _spacing;
    NSColor *_backgroundColor, *_gridColor;
    NSArray *_sortDescriptors;
    BNCellEditor *_editor;
    NSInteger _editedRow, _editedColumn, _updates;
    NSInteger _dropRow;
    NSUInteger _dropOperation;
    BNDropLine *_dropLine;
    NSIndexSet *_dragged;
    NSArray *_draggedItems;
    NSString *_typed;
    id _bound;                          /* the content it is bound to: an array, or an outline's root node */
    NSTimeInterval _typedAt;
}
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

/* ---- selection ---- */

- (NSInteger)selectedRow { return _selection.count ? _lastSelected : -1; }
- (NSIndexSet *)selectedRowIndexes { return [_selection copy]; }
- (NSInteger)numberOfSelectedRows { return (NSInteger)_selection.count; }
- (BOOL)isRowSelected:(NSInteger)row { return row >= 0 && [_selection containsIndex:(NSUInteger)row]; }
/* YES when it changed anything. */
- (BOOL)_bn_select:(NSIndexSet *)set {
    if ([set isEqual:_selection]) return NO;
    NSIndexSet *old = [_selection copy];
    _selection = [set mutableCopy];
    if (![_selection containsIndex:(NSUInteger)_lastSelected] || _lastSelected < 0 || [old containsIndex:(NSUInteger)_lastSelected]) {
        __block NSInteger added = -1;
        [_selection enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
            if (![old containsIndex:i]) added = (NSInteger)i;
        }];
        if (added >= 0) _lastSelected = added;
        else if (_lastSelected < 0 || ![_selection containsIndex:(NSUInteger)_lastSelected])
            _lastSelected = _selection.count ? (NSInteger)_selection.lastIndex : -1;
    }
    for (NSNumber *row in _rows) [self _bn_styleRow:_rows[row] row:row.integerValue];
    self.needsDisplay = YES;
    BOOL outline = [self isKindOfClass:[NSOutlineView class]];
    [self _bn_post:outline ? NSOutlineViewSelectionDidChangeNotification : NSTableViewSelectionDidChangeNotification
            method:pick(self, @selector(tableViewSelectionDidChange:), @selector(outlineViewSelectionDidChange:)) info:nil];
    if (!_loading) [self _bn_pushSelection];
    return YES;
}
- (void)selectRowIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend {
    NSMutableIndexSet *set = extend ? [_selection mutableCopy] : [NSMutableIndexSet indexSet];
    NSInteger n = self.numberOfRows;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if ((NSInteger)i < n) [set addIndex:i];
    }];
    if (_columnSelection.count) [self _bn_selectColumns:[NSIndexSet indexSet]];
    if (set.count) _anchor = (NSInteger)set.lastIndex;
    [self _bn_select:set];
}
- (void)deselectRow:(NSInteger)row {
    if (![self isRowSelected:row]) return;
    NSMutableIndexSet *set = [_selection mutableCopy];
    [set removeIndex:(NSUInteger)row];
    [self _bn_select:set];
}
- (void)deselectAll:(id)sender {
    if (sender && !_allowsEmptySelection) return;
    if (_columnSelection.count) [self _bn_selectColumns:[NSIndexSet indexSet]];
    [self _bn_select:[NSIndexSet indexSet]];
}
- (void)selectAll:(id)sender {
    NSInteger n = self.numberOfRows;
    if (!_allowsMultipleSelection || !n) return;
    [self _bn_selectByUser:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, (NSUInteger)n)]];
}
/* What the delegate lets the user select of what they asked for. */
- (BOOL)_bn_selectByUser:(NSIndexSet *)wanted {
    if ([wanted isEqual:_selection]) return NO;
    id d = _delegate;
    SEL change = pick(self, @selector(selectionShouldChangeInTableView:), @selector(selectionShouldChangeInOutlineView:));
    if ([d respondsToSelector:change] && !((BOOL (*)(id, SEL, id))objc_msgSend)(d, change, self)) return NO;
    SEL proposed = pick(self, @selector(tableView:selectionIndexesForProposedSelection:),
                        @selector(outlineView:selectionIndexesForProposedSelection:));
    NSIndexSet *set = wanted;
    if ([d respondsToSelector:proposed]) {
        set = ((id (*)(id, SEL, id, id))objc_msgSend)(d, proposed, self, wanted) ?: [NSIndexSet indexSet];
    } else {
        SEL q = pick(self, @selector(tableView:shouldSelectRow:), @selector(outlineView:shouldSelectItem:));
        if ([d respondsToSelector:q]) {
            NSMutableIndexSet *allowed = [NSMutableIndexSet indexSet];
            [wanted enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
                if ([self->_selection containsIndex:i] || [self _bn_ask:q row:(NSInteger)i otherwise:YES]) [allowed addIndex:i];
            }];
            if (wanted.count && !allowed.count) return NO;
            set = allowed;
        }
    }
    if (!set.count && !_allowsEmptySelection) return NO;
    if (_columnSelection.count) [self _bn_selectColumns:[NSIndexSet indexSet]];
    return [self _bn_select:set];
}

- (NSInteger)selectedColumn { return _columnSelection.count ? (NSInteger)_columnSelection.lastIndex : -1; }
- (NSIndexSet *)selectedColumnIndexes { return [_columnSelection copy]; }
- (NSInteger)numberOfSelectedColumns { return (NSInteger)_columnSelection.count; }
- (BOOL)isColumnSelected:(NSInteger)c { return c >= 0 && [_columnSelection containsIndex:(NSUInteger)c]; }
- (void)_bn_selectColumns:(NSIndexSet *)set {
    if ([set isEqual:_columnSelection]) return;
    _columnSelection = [set mutableCopy];
    self.needsDisplay = YES;
}
- (void)selectColumnIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend {
    NSMutableIndexSet *set = extend ? [_columnSelection mutableCopy] : [NSMutableIndexSet indexSet];
    [set addIndexes:indexes];
    if (set.count) [self _bn_select:[NSIndexSet indexSet]];
    [self _bn_selectColumns:set];
}
- (void)deselectColumn:(NSInteger)c {
    NSMutableIndexSet *set = [_columnSelection mutableCopy];
    if (c >= 0) [set removeIndex:(NSUInteger)c];
    [self _bn_selectColumns:set];
}

/* The selection is in the accent colour while typing goes to the table. */
- (BOOL)_bn_isEmphasized {
    NSResponder *first = self.window.firstResponder;
    return self.window.isKeyWindow && (first == self || ([first isKindOfClass:[NSView class]] && [(NSView *)first isDescendantOf:self]));
}
- (void)_bn_focusChanged {
    for (NSNumber *row in _rows) _rows[row].emphasized = self._bn_isEmphasized;
    if (_selection.count) self.needsDisplay = YES;
}
- (void)_bn_focusChangesSoon {
    dispatch_async(dispatch_get_main_queue(), ^{ [self _bn_focusChanged]; });
}
- (BOOL)becomeFirstResponder {
    [self _bn_focusChangesSoon];
    return [super becomeFirstResponder];
}
- (BOOL)resignFirstResponder {
    [self _bn_focusChangesSoon];
    return [super resignFirstResponder];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc removeObserver:self name:NSWindowDidBecomeKeyNotification object:nil];
    [nc removeObserver:self name:NSWindowDidResignKeyNotification object:nil];
    if (!self.window) return;
    [nc addObserver:self selector:@selector(_bn_keyWindowChanged:) name:NSWindowDidBecomeKeyNotification object:self.window];
    [nc addObserver:self selector:@selector(_bn_keyWindowChanged:) name:NSWindowDidResignKeyNotification object:self.window];
    self.needsLayout = YES;
}
- (void)_bn_keyWindowChanged:(NSNotification *)n { [self _bn_focusChanged]; }

/* ---- the mouse ---- */

- (NSInteger)clickedRow { return _clickedRow; }
- (NSInteger)clickedColumn { return _clickedColumn; }
/* Labels and pictures in a row leave the mouse to the table, and an
 * editable field takes it once its row is selected. */
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    if (!hit || hit == self || [hit isKindOfClass:[NSTableRowView class]]) return hit ? self : nil;
    if ([hit isKindOfClass:[NSTextView class]] || hit == _editor) return hit;
    Class plain = [hit isKindOfClass:[NSTextField class]] ? [NSTextField class] : [hit isKindOfClass:[NSImageView class]] ? [NSImageView class] : Nil;
    if (!plain || [hit methodForSelector:@selector(mouseDown:)] != [plain instanceMethodForSelector:@selector(mouseDown:)]) return hit;
    if ([hit isKindOfClass:[NSTextField class]] && ((NSTextField *)hit).isEditable &&
        ([(NSTextField *)hit currentEditor] || [self isRowSelected:[self rowForView:hit]]))
        return hit;
    return self;
}
- (BOOL)_bn_clickCellAt:(NSPoint)p row:(NSInteger)row column:(NSInteger)column {
    if (self._bn_isViewBased || row < 0 || column < 0) return NO;
    NSTableColumn *c = _columns[(NSUInteger)column];
    NSCell *cell = [self preparedCellAtColumn:column row:row];
    BOOL popup = [cell isKindOfClass:[NSPopUpButtonCell class]];
    if (![cell isKindOfClass:[NSButtonCell class]] || !cell.isEnabled) return NO;
    if (![self _bn_ask:pick(self, @selector(tableView:shouldTrackCell:forTableColumn:row:),
                            @selector(outlineView:shouldTrackCell:forTableColumn:item:)) cell:cell column:c row:row])
        return NO;
    NSRect frame = [self frameOfCellAtColumn:column row:row];
    if (popup) {
        if ([cell respondsToSelector:@selector(performClickWithFrame:inView:)])
            ((void (*)(id, SEL, NSRect, id))objc_msgSend)(cell, @selector(performClickWithFrame:inView:), frame, self);
        [self _bn_setValue:@([(NSPopUpButtonCell *)cell indexOfSelectedItem]) column:c row:row];
        self.needsDisplay = YES;
        return YES;
    }
    NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp untilDate:[NSDate distantFuture] inMode:NSEventTrackingRunLoopMode
                                      dequeue:YES];
    if (!NSPointInRect([self convertPoint:e.locationInWindow fromView:nil], frame)) return YES;
    NSInteger state = cell.state == NSControlStateValueOff ? NSControlStateValueOn : NSControlStateValueOff;
    cell.state = state;
    if (c.isEditable) [self _bn_setValue:@(state) column:c row:row];
    if (cell.action) [NSApp sendAction:cell.action to:cell.target from:self];
    self.needsDisplay = YES;
    return YES;
}
- (BOOL)_bn_ask:(SEL)q cell:(NSCell *)cell column:(NSTableColumn *)c row:(NSInteger)row {
    id d = _delegate;
    return ![d respondsToSelector:q] ||
           ((BOOL (*)(id, SEL, id, id, id, void *))objc_msgSend)(d, q, self, cell, c, [self _bn_key:row]);
}
- (BOOL)_bn_clickOutlineCellAt:(NSPoint)p row:(NSInteger)row { return NO; }
- (void)mouseDown:(NSEvent *)event {
    if (!self.isEnabled) return;
    NSPoint start = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger row = [self rowAtPoint:start], column = [self columnAtPoint:start];
    _clickedRow = row;
    _clickedColumn = column;
    if (_editor && row != _editedRow) [self.window makeFirstResponder:self];
    if ([self _bn_clickOutlineCellAt:start row:row] || [self _bn_clickCellAt:start row:row column:column]) return;

    BOOL command = (event.modifierFlags & NSEventModifierFlagCommand) != 0, shift = (event.modifierFlags & NSEventModifierFlagShift) != 0;
    NSIndexSet *later = nil;    /* selected on release, so that several rows can be dragged */
    if (row < 0) {
        if (!command && !shift && _allowsEmptySelection) [self _bn_selectByUser:[NSIndexSet indexSet]];
    } else {
        NSIndexSet *wanted = [NSIndexSet indexSetWithIndex:(NSUInteger)row];
        if (shift && _allowsMultipleSelection && _anchor >= 0) {
            wanted = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange((NSUInteger)MIN(row, _anchor), (NSUInteger)labs(row - _anchor) + 1)];
        } else if (command && [self isRowSelected:row]) {
            NSMutableIndexSet *rest = [_selection mutableCopy];
            [rest removeIndex:(NSUInteger)row];
            wanted = rest;
        } else if (command && _allowsMultipleSelection) {
            NSMutableIndexSet *more = [_selection mutableCopy];
            [more addIndex:(NSUInteger)row];
            wanted = more;
            _anchor = row;
        } else {
            _anchor = row;
        }
        if (!command && !shift && [self isRowSelected:row]) later = wanted;
        else [self _bn_selectByUser:wanted];
    }

    BOOL dragging = NO;
    NSEvent *up = nil;
    for (;;) {
        NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged untilDate:[NSDate distantFuture]
                                           inMode:NSEventTrackingRunLoopMode dequeue:YES];
        if (!e || e.type == NSEventTypeLeftMouseUp) {
            up = e;
            break;
        }
        NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
        if (!dragging && hypot(p.x - start.x, p.y - start.y) < 4) continue;
        if (!dragging && row >= 0 && (_verticalMotionCanBeginDrag || fabs(p.x - start.x) > fabs(p.y - start.y)) &&
            [self _bn_dragRow:row at:start event:e])
            return;
        dragging = YES;
        NSInteger over = [self rowAtPoint:p];
        if (over < 0 || row < 0) continue;
        [self scrollRowToVisible:over];
        if (_allowsMultipleSelection)
            [self _bn_selectByUser:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange((NSUInteger)MIN(row, over),
                                                                                     (NSUInteger)labs(row - over) + 1)]];
        else
            [self _bn_selectByUser:[NSIndexSet indexSetWithIndex:(NSUInteger)over]];
        later = nil;
    }
    if (!up) return;
    if (later) [self _bn_selectByUser:later];
    if (dragging) return;
    if (event.clickCount == 2) {
        if (_doubleAction) {
            [self sendAction:_doubleAction to:self.target];
            return;
        }
        if (row >= 0 && column >= 0 && !self._bn_isViewBased && [self _bn_mayEditColumn:column row:row]) {
            [self editColumn:column row:row withEvent:event select:YES];
            return;
        }
    }
    [self sendAction:self.action to:self.target];
}
- (void)mouseDragged:(NSEvent *)event {}
- (void)mouseUp:(NSEvent *)event {}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    _clickedRow = [self rowAtPoint:p];
    _clickedColumn = [self columnAtPoint:p];
    return [super menuForEvent:event];
}

- (void)_bn_headerClicked:(NSInteger)column {
    NSTableColumn *c = _columns[(NSUInteger)column];
    _clickedRow = -1;
    _clickedColumn = column;
    if (_allowsColumnSelection) {
        id d = _delegate;
        SEL q = pick(self, @selector(tableView:shouldSelectTableColumn:), @selector(outlineView:shouldSelectTableColumn:));
        if (![d respondsToSelector:q] || ((BOOL (*)(id, SEL, id, id))objc_msgSend)(d, q, self, c))
            [self selectColumnIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)column] byExtendingSelection:NO];
    }
    id sort = c.sortDescriptorPrototype;
    if (sort) {
        NSArray *old = self.sortDescriptors;
        id key = [sort valueForKey:@"key"], first = old.firstObject;
        if (first && [[first valueForKey:@"key"] isEqual:key]) sort = [first reversedSortDescriptor];
        NSMutableArray *now = [NSMutableArray arrayWithObject:sort];
        for (id s in old)
            if (![[s valueForKey:@"key"] isEqual:key]) [now addObject:s];
        self.sortDescriptors = now;
        [self _bn_pushSorting];
    }
    [self _bn_tellColumn:@selector(tableView:didClickTableColumn:) outline:@selector(outlineView:didClickTableColumn:) column:column];
}

/* ---- the keyboard ---- */

- (void)scrollRowToVisible:(NSInteger)row {
    if (row < 0 || row >= self.numberOfRows) return;
    [self tile];
    NSRect r = [self rectOfRow:row];
    r.origin.x = self.visibleRect.origin.x;
    r.size.width = 1;
    [self scrollRectToVisible:r];
}
- (void)scrollColumnToVisible:(NSInteger)column {
    NSRect r = [self rectOfColumn:column];
    if (NSIsEmptyRect(r)) return;
    r.origin.y = self.visibleRect.origin.y;
    r.size.height = 1;
    [self scrollRectToVisible:r];
}
/* The next row from one, that way, the delegate lets be selected. */
- (void)_bn_moveSelection:(NSInteger)by extend:(BOOL)extend {
    NSInteger n = self.numberOfRows, step = by < 0 ? -1 : 1;
    if (!n) return;
    NSInteger from = self.selectedRow;
    if (extend && _anchor >= 0 && _selection.count)
        from = _anchor == (NSInteger)_selection.firstIndex ? (NSInteger)_selection.lastIndex : (NSInteger)_selection.firstIndex;
    NSInteger row = from < 0 ? (by < 0 ? n - 1 : 0) : MAX(0, MIN(n - 1, from + by));
    SEL q = pick(self, @selector(tableView:shouldSelectRow:), @selector(outlineView:shouldSelectItem:));
    while (row >= 0 && row < n && row != from && ![self _bn_ask:q row:row otherwise:YES]) row += step;
    if (row < 0 || row >= n || row == from) return;
    if (extend && _allowsMultipleSelection && _anchor >= 0) {
        [self _bn_selectByUser:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange((NSUInteger)MIN(row, _anchor),
                                                                                 (NSUInteger)labs(row - _anchor) + 1)]];
    } else {
        _anchor = row;
        [self _bn_selectByUser:[NSIndexSet indexSetWithIndex:(NSUInteger)row]];
    }
    [self scrollRowToVisible:row];
}
- (NSInteger)_bn_pageRows { return MAX(1, (NSInteger)[self rowsInRect:self.visibleRect].length - 1); }
- (NSString *)_bn_textOfRow:(NSInteger)row {
    id d = _delegate;
    SEL q = pick(self, @selector(tableView:typeSelectStringForTableColumn:row:), @selector(outlineView:typeSelectStringForTableColumn:item:));
    for (NSUInteger i = 0; i < _columns.count; i++) {
        if (_columns[i].isHidden) continue;
        NSString *s = nil;
        if ([d respondsToSelector:q]) {
            s = ((id (*)(id, SEL, id, id, void *))objc_msgSend)(d, q, self, _columns[i], [self _bn_key:row]);
        } else if (self._bn_isViewBased) {
            NSView *shown = [_rows[@(row)] viewAtColumn:(NSInteger)i], *v = shown ?: [self _bn_makeCell:_columns[i] row:row], *made = shown ? nil : v;
            if ([v isKindOfClass:[NSTableCellView class]]) v = ((NSTableCellView *)v).textField;
            if ([v isKindOfClass:[NSTextField class]]) s = ((NSTextField *)v).stringValue;
            if (made) [self _bn_spare:made];
        } else {
            id o = [self _bn_valueOf:_columns[i] row:row];
            s = [o isKindOfClass:[NSAttributedString class]] ? [o string] : [o isKindOfClass:[NSString class]] ? o : nil;
        }
        if (s.length) return s;
    }
    return nil;
}
- (BOOL)_bn_typeSelect:(NSEvent *)event {
    NSString *s = event.characters;
    if (!_allowsTypeSelect || !s.length || (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl))) return NO;
    unichar c = [s characterAtIndex:0];
    if (c < 0x20 || c == 0x7F || (c >= 0xF700 && c <= 0xF8FF)) return NO;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (!_typed || now - _typedAt > 1) {
        if (c == ' ') return NO;
        _typed = @"";
    }
    _typed = [_typed stringByAppendingString:s];
    _typedAt = now;
    NSInteger n = self.numberOfRows, from = MAX(0, self.selectedRow) + (_typed.length == 1 && _selection.count ? 1 : 0);
    for (NSInteger i = 0; i < n; i++) {
        NSInteger row = (from + i) % n;
        NSString *text = [self _bn_textOfRow:row];
        if (![text.lowercaseString hasPrefix:_typed.lowercaseString]) continue;
        _anchor = row;
        [self _bn_selectByUser:[NSIndexSet indexSetWithIndex:(NSUInteger)row]];
        [self scrollRowToVisible:row];
        break;
    }
    return YES;
}
- (void)keyDown:(NSEvent *)event {
    BOOL shift = (event.modifierFlags & NSEventModifierFlagShift) != 0;
    if (!(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption)))
        switch (event.keyCode) {
        case 126: [self _bn_moveSelection:-1 extend:shift]; return;
        case 125: [self _bn_moveSelection:1 extend:shift]; return;
        case 116: [self _bn_moveSelection:-self._bn_pageRows extend:shift]; return;
        case 121: [self _bn_moveSelection:self._bn_pageRows extend:shift]; return;
        case 115: [self scrollRowToVisible:0]; return;
        case 119: [self scrollRowToVisible:self.numberOfRows - 1]; return;
        }
    if ([self _bn_typeSelect:event]) return;
    [super keyDown:event];
}

/* ---- editing ---- */

- (NSInteger)editedRow { return _editedRow; }
- (NSInteger)editedColumn { return _editedColumn; }
- (BOOL)_bn_mayEditColumn:(NSInteger)column row:(NSInteger)row {
    NSTableColumn *c = _columns[(NSUInteger)column];
    NSCell *cell = [self preparedCellAtColumn:column row:row];
    if (!c.isEditable || ![cell isKindOfClass:[NSTextFieldCell class]] || !cell.isEditable) return NO;
    if (!(_bound && [c _bn_boundPath]) && ![_dataSource respondsToSelector:pick(self, @selector(tableView:setObjectValue:forTableColumn:row:),
                                              @selector(outlineView:setObjectValue:forTableColumn:byItem:))])
        return NO;
    return [self _bn_ask:pick(self, @selector(tableView:shouldEditTableColumn:row:), @selector(outlineView:shouldEditTableColumn:item:))
                  column:c row:row otherwise:YES];
}
- (void)editColumn:(NSInteger)column row:(NSInteger)row withEvent:(NSEvent *)event select:(BOOL)select {
    if (column < 0 || column >= (NSInteger)_columns.count || row < 0 || row >= self.numberOfRows) return;
    [self scrollRowToVisible:row];
    if (self._bn_isViewBased) {
        NSView *v = [self viewAtColumn:column row:row makeIfNecessary:YES];
        NSTextField *field = [v isKindOfClass:[NSTableCellView class]] ? ((NSTableCellView *)v).textField : (NSTextField *)v;
        if ([field isKindOfClass:[NSTextField class]] && field.isEditable) [self.window makeFirstResponder:field];
        return;
    }
    [self _bn_endCellEditing:YES];
    NSCell *cell = [self preparedCellAtColumn:column row:row];
    BNCellEditor *e = [[BNCellEditor alloc] initWithFrame:[self frameOfCellAtColumn:column row:row]];
    e.bezeled = NO;
    e.drawsBackground = YES;
    e.backgroundColor = [NSColor textBackgroundColor];
    e.editable = YES;
    e.font = cell.font ?: self.font;
    e.alignment = cell.alignment;
    e.formatter = [cell respondsToSelector:@selector(formatter)] ? [(id)cell formatter] : nil;
    e.objectValue = cell.objectValue;
    e.delegate = (id)self;
    _editor = e;
    _editedRow = row;
    _editedColumn = column;
    [self addSubview:e];
    [self.window makeFirstResponder:e];
}
- (void)_bn_endCellEditing:(BOOL)keep {
    BNCellEditor *e = _editor;
    if (!e) return;
    NSInteger row = _editedRow, column = _editedColumn;
    _editor = nil;
    _editedRow = _editedColumn = -1;
    e.delegate = nil;
    if (keep) [e validateEditing];
    else [e abortEditing];
    id value = e.objectValue;
    [e abortEditing];
    [e removeFromSuperview];
    if (keep && row < self.numberOfRows && column < (NSInteger)_columns.count)
        [self _bn_setValue:value column:_columns[(NSUInteger)column] row:row];
    self.needsDisplay = YES;
}
- (void)controlTextDidEndEditing:(NSNotification *)n {
    if (n.object != _editor) return;
    BOOL keep = [n.userInfo[@"NSTextMovement"] integerValue] != NSTextMovementCancel;
    NSWindow *w = self.window;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (n.object != self->_editor) return;
        [self _bn_endCellEditing:keep];
        if (w.firstResponder == w || !w.firstResponder) [w makeFirstResponder:self];
    });
}
- (BOOL)control:(NSControl *)c textView:(NSTextView *)editor doCommandBySelector:(SEL)command {
    if (c != _editor || command != @selector(cancelOperation:)) return NO;
    NSWindow *w = self.window;
    [self _bn_endCellEditing:NO];
    [w makeFirstResponder:self];
    return YES;
}

/* ---- drawing ---- */

- (BOOL)isOpaque { return self.backgroundColor.alphaComponent >= 1; }
- (void)drawRect:(NSRect)dirty {
    [self drawBackgroundInClipRect:dirty];
    if (self._bn_isViewBased) return;
    [self highlightSelectionInClipRect:dirty];
    NSRange rows = [self rowsInRect:dirty];
    for (NSUInteger row = rows.location; row < NSMaxRange(rows); row++) [self drawRow:(NSInteger)row clipRect:dirty];
    if (_gridStyleMask) [self drawGridInClipRect:dirty];
    if (_dropRow >= 0 && _dropOperation == NSTableViewDropOn && _dropRow < _count) {
        [[NSColor selectedContentBackgroundColor] setStroke];
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect([self rectOfRow:_dropRow], 2, 1) xRadius:4 yRadius:4];
        p.lineWidth = 2;
        [p stroke];
    }
}
- (void)drawBackgroundInClipRect:(NSRect)clip {
    if (!self._bn_isSourceList) {
        [self.backgroundColor setFill];
        NSRectFillUsingOperation(clip, NSCompositingOperationSourceOver);
    }
    NSArray<NSColor *> *stripes = _usesAlternatingRowBackgroundColors ? [NSColor alternatingContentBackgroundColors] : nil;
    if (!stripes.count) return;
    NSInteger n = self.numberOfRows;
    CGFloat step = (_rowHeight > 0 ? _rowHeight : 17) + _spacing.height, end = [self _bn_topOf:n];
    NSRange rows = [self rowsInRect:clip];
    for (NSUInteger row = rows.location; row < NSMaxRange(rows); row++) {
        [stripes[row % stripes.count] setFill];
        NSRectFill([self rectOfRow:(NSInteger)row]);
    }
    /* and on below the last row */
    for (NSInteger row = n + (NSInteger)MAX(0, floor((NSMinY(clip) - end) / step)); end + (row - n) * step < NSMaxY(clip); row++) {
        [stripes[(NSUInteger)row % stripes.count] setFill];
        NSRectFill(NSMakeRect(0, end + (row - n) * step, self.bounds.size.width, step));
    }
}
- (void)highlightSelectionInClipRect:(NSRect)clip {
    if (_selectionHighlightStyle == NSTableViewSelectionHighlightStyleNone) return;
    [(self._bn_isEmphasized ? [NSColor selectedContentBackgroundColor] : [NSColor unemphasizedSelectedContentBackgroundColor]) setFill];
    NSRange rows = [self rowsInRect:clip];
    for (NSUInteger row = rows.location; row < NSMaxRange(rows); row++) {
        if (![_selection containsIndex:row]) continue;
        NSRect r = [self rectOfRow:(NSInteger)row];
        if (self._bn_isSourceList) [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, 8, 0) xRadius:5 yRadius:5] fill];
        else NSRectFill(r);
    }
    [_columnSelection enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) { NSRectFill([self rectOfColumn:(NSInteger)i]); }];
}
- (void)drawGridInClipRect:(NSRect)clip {
    [self.gridColor setFill];
    if (_gridStyleMask & (NSTableViewSolidHorizontalGridLineMask | NSTableViewDashedHorizontalGridLineMask)) {
        NSRange rows = [self rowsInRect:clip];
        for (NSUInteger row = rows.location; row < NSMaxRange(rows); row++) {
            NSRect r = [self rectOfRow:(NSInteger)row];
            NSRectFill(NSMakeRect(r.origin.x, NSMaxY(r) - 1, r.size.width, 1));
        }
    }
    if (_gridStyleMask & NSTableViewSolidVerticalGridLineMask)
        for (NSInteger i = 0; i < (NSInteger)_columns.count; i++) {
            NSRect r = [self rectOfColumn:i];
            if (!NSIsEmptyRect(r)) NSRectFill(NSMakeRect(NSMaxX(r) - 1, clip.origin.y, 1, clip.size.height));
        }
}
- (NSCell *)preparedCellAtColumn:(NSInteger)column row:(NSInteger)row {
    if (row < 0 || row >= self.numberOfRows || column >= (NSInteger)_columns.count) return nil;
    NSTableColumn *c = column < 0 ? nil : _columns[(NSUInteger)column];
    id d = _delegate;
    SEL q = pick(self, @selector(tableView:dataCellForTableColumn:row:), @selector(outlineView:dataCellForTableColumn:item:));
    NSCell *cell = [d respondsToSelector:q] ? ((id (*)(id, SEL, id, id, void *))objc_msgSend)(d, q, self, c, [self _bn_key:row]) : nil;
    if (!cell) cell = c ? [c dataCellForRow:row] : nil;
    if (!cell) return nil;
    cell.controlView = nil;     /* (setting values must not ask for a redraw) */
    id value = [self _bn_valueOf:c row:row];
    if ([cell isKindOfClass:[NSPopUpButtonCell class]]) {
        if ([value respondsToSelector:@selector(integerValue)]) [(NSPopUpButtonCell *)cell selectItemAtIndex:[value integerValue]];
    } else if ([cell isKindOfClass:[NSButtonCell class]]) {
        cell.state = [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : NSControlStateValueOff;
    } else {
        cell.objectValue = value;
    }
    BOOL selected = [_selection containsIndex:(NSUInteger)row] && _selectionHighlightStyle != NSTableViewSelectionHighlightStyleNone;
    cell.highlighted = selected;
    cell.backgroundStyle = selected && self._bn_isEmphasized;
    SEL will = pick(self, @selector(tableView:willDisplayCell:forTableColumn:row:), @selector(outlineView:willDisplayCell:forTableColumn:item:));
    if ([d respondsToSelector:will])
        ((void (*)(id, SEL, id, id, id, void *))objc_msgSend)(d, will, self, cell, c, [self _bn_key:row]);
    return cell;
}
- (void)drawRow:(NSInteger)row clipRect:(NSRect)clip {
    if ([self _bn_isGroup:row]) {
        NSCell *cell = [self preparedCellAtColumn:-1 row:row] ?: [self preparedCellAtColumn:0 row:row];
        [cell drawWithFrame:[self frameOfCellAtColumn:-1 row:row] inView:self];
        return;
    }
    [[self columnIndexesInRect:clip] enumerateIndexesUsingBlock:^(NSUInteger column, BOOL *stop) {
        if (self->_editor && row == self->_editedRow && (NSInteger)column == self->_editedColumn) return;
        NSCell *cell = [self preparedCellAtColumn:(NSInteger)column row:row];
        [cell drawWithFrame:[self frameOfCellAtColumn:(NSInteger)column row:row] inView:self];
    }];
}

/* ---- dragging rows out ---- */

- (BOOL)canDragRowsWithIndexes:(NSIndexSet *)rows atPoint:(NSPoint)p { return YES; }
- (id)_bn_writerForRow:(NSInteger)row {
    id ds = _dataSource;
    SEL q = pick(self, @selector(tableView:pasteboardWriterForRow:), @selector(outlineView:pasteboardWriterForItem:));
    return [ds respondsToSelector:q] ? ((id (*)(id, SEL, id, void *))objc_msgSend)(ds, q, self, [self _bn_key:row]) : nil;
}
/* The older way: the data source puts all the rows on a pasteboard. */
- (BOOL)_bn_write:(NSIndexSet *)rows to:(NSPasteboard *)pb {
    id ds = _dataSource;
    SEL q = @selector(tableView:writeRowsWithIndexes:toPasteboard:);
    return [ds respondsToSelector:q] && ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(ds, q, self, rows, pb);
}
- (NSArray *)_bn_itemsAt:(NSIndexSet *)rows { return nil; }
- (BOOL)_bn_dragRow:(NSInteger)row at:(NSPoint)start event:(NSEvent *)event {
    NSIndexSet *rows = [self isRowSelected:row] ? [_selection copy] : [NSIndexSet indexSetWithIndex:(NSUInteger)row];
    if (![self canDragRowsWithIndexes:rows atPoint:start]) return NO;
    NSMutableArray<NSDraggingItem *> *items = [NSMutableArray array];
    [rows enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        id writer = [self _bn_writerForRow:(NSInteger)i];
        if (!writer) return;
        NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:writer];
        item.draggingFrame = [self rectOfRow:(NSInteger)i];
        [items addObject:item];
    }];
    if (!items.count) {
        NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
        if ([self _bn_write:rows to:pb])
            for (NSPasteboardItem *i in pb.pasteboardItems) {
                NSPasteboardItem *copy = [NSPasteboardItem new];
                for (NSPasteboardType t in i.types) {
                    NSData *data = [i dataForType:t];
                    if (data) [copy setData:data forType:t];
                }
                [items addObject:[[NSDraggingItem alloc] initWithPasteboardWriter:copy]];
            }
        [pb releaseGlobally];
    }
    if (!items.count) return NO;
    _dragged = rows;
    _draggedItems = [self _bn_itemsAt:rows];
    [self beginDraggingSessionWithItems:items event:event source:self];
    return YES;
}
- (void)draggingSession:(NSDraggingSession *)session willBeginAtPoint:(NSPoint)p {
    id ds = _dataSource;
    SEL q = pick(self, @selector(tableView:draggingSession:willBeginAtPoint:forRowIndexes:),
                 @selector(outlineView:draggingSession:willBeginAtPoint:forItems:));
    if ([ds respondsToSelector:q])
        ((void (*)(id, SEL, id, id, NSPoint, id))objc_msgSend)(ds, q, self, session, p, _draggedItems ?: (id)_dragged);
}
- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)p operation:(NSDragOperation)op {
    id ds = _dataSource;
    SEL q = pick(self, @selector(tableView:draggingSession:endedAtPoint:operation:),
                 @selector(outlineView:draggingSession:endedAtPoint:operation:));
    if ([ds respondsToSelector:q])
        ((void (*)(id, SEL, id, id, NSPoint, NSUInteger))objc_msgSend)(ds, q, self, session, p, (NSUInteger)op);
    _dragged = nil;
    _draggedItems = nil;
}

/* ---- dropping on rows ---- */

- (void)setDropRow:(NSInteger)row dropOperation:(NSUInteger)op {
    _dropRow = row;
    _dropOperation = op;
}
- (NSInteger)_bn_dropRow { return _dropRow; }
- (NSUInteger)_bn_dropOperation { return _dropOperation; }
/* On the row in its middle, and between rows near its edges. */
- (void)_bn_proposeDropAt:(NSPoint)p {
    NSInteger row = [self rowAtPoint:p];
    if (row < 0) {
        [self setDropRow:p.y < 0 ? 0 : self.numberOfRows dropOperation:NSTableViewDropAbove];
        return;
    }
    NSRect r = [self rectOfRow:row];
    CGFloat at = (p.y - r.origin.y) / MAX(r.size.height, 1);
    if (at < 0.25) [self setDropRow:row dropOperation:NSTableViewDropAbove];
    else if (at > 0.75) [self setDropRow:row + 1 dropOperation:NSTableViewDropAbove];
    else [self setDropRow:row dropOperation:NSTableViewDropOn];
}
- (NSDragOperation)_bn_validateDrop:(id<NSDraggingInfo>)info {
    id ds = _dataSource;
    SEL q = @selector(tableView:validateDrop:proposedRow:proposedDropOperation:);
    return [ds respondsToSelector:q] ? ((NSUInteger (*)(id, SEL, id, id, NSInteger, NSUInteger))objc_msgSend)(ds, q, self, info, _dropRow,
                                                                                                           _dropOperation)
                                     : NSDragOperationNone;
}
- (BOOL)_bn_acceptDrop:(id<NSDraggingInfo>)info {
    id ds = _dataSource;
    SEL q = @selector(tableView:acceptDrop:row:dropOperation:);
    return [ds respondsToSelector:q] &&
           ((BOOL (*)(id, SEL, id, id, NSInteger, NSUInteger))objc_msgSend)(ds, q, self, info, _dropRow, _dropOperation);
}
- (CGFloat)_bn_dropIndent { return 0; }
- (void)_bn_showDrop:(BOOL)show {
    for (NSNumber *row in _rows)
        _rows[row].targetForDropOperation = show && _dropOperation == NSTableViewDropOn && row.integerValue == _dropRow;
    if (show && _dropOperation == NSTableViewDropAbove && _dropRow >= 0) {
        if (!_dropLine) _dropLine = [[BNDropLine alloc] initWithFrame:NSZeroRect];
        CGFloat x = [self _bn_dropIndent], y = [self _bn_topOf:MIN(_dropRow, self.numberOfRows)];
        _dropLine.frame = NSMakeRect(x, MAX(0, y - 1), MAX(0, self.bounds.size.width - x), 2);
        if (_dropLine.superview != self) [self addSubview:_dropLine];
    } else {
        [_dropLine removeFromSuperview];
    }
    self.needsDisplay = YES;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info { return [self draggingUpdated:info]; }
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info {
    [self _bn_proposeDropAt:[self convertPoint:info.draggingLocation fromView:nil]];
    NSDragOperation op = [self _bn_validateDrop:info];
    [self _bn_showDrop:op != NSDragOperationNone];
    return op;
}
- (void)draggingExited:(id<NSDraggingInfo>)info {
    [self _bn_showDrop:NO];
    _dropRow = -1;
}
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info { return YES; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    BOOL ok = [self _bn_acceptDrop:info];
    [self draggingExited:info];
    return ok;
}
@end

/* ---- the outline ---- */

@interface BNOutlineRow : NSObject {
  @public
    id item, parent;
    NSInteger level, index;
}
@end
@implementation BNOutlineRow
@end

@implementation NSOutlineView {
    NSMutableArray<BNOutlineRow *> *_list;
    BOOL _listed;
    NSMutableSet *_expanded;
    id _dropItem;
    NSInteger _dropChild;
}
@synthesize outlineTableColumn = _outlineTableColumn, indentationPerLevel = _indentationPerLevel,
            indentationMarkerFollowsCell = _indentationMarkerFollowsCell, autoresizesOutlineColumn = _autoresizesOutlineColumn,
            autosaveExpandedItems = _autosaveExpandedItems, stronglyReferencesItems = _stronglyReferencesItems;
- (void)_bn_setUp {
    if (_expanded) return;
    [super _bn_setUp];
    _list = [NSMutableArray array];
    _expanded = [NSMutableSet set];
    _indentationPerLevel = 16;
    _indentationMarkerFollowsCell = _autoresizesOutlineColumn = YES;
    _dropChild = NSOutlineViewDropOnItemIndex;
}
- (id)outlineTableColumn { return _outlineTableColumn ?: _columns.firstObject; }

/* ---- the tree ---- */

- (id)_bn_boundObject:(NSInteger)row { return [_bound isKindOfClass:[NSTreeNode class]] ? [[self itemAtRow:row] representedObject] : nil; }
- (NSArray<NSIndexPath *> *)_bn_selectedPaths {
    NSMutableArray *paths = [NSMutableArray array];
    for (id item in [self _bn_itemsAt:self.selectedRowIndexes])
        if ([item isKindOfClass:[NSTreeNode class]]) [paths addObject:[item indexPath]];
    return paths;
}
- (void)_bn_selectPaths:(NSArray<NSIndexPath *> *)paths {
    if (![_bound isKindOfClass:[NSTreeNode class]]) return;
    NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
    for (NSIndexPath *p in paths) {
        NSTreeNode *n = [_bound descendantNodeAtIndexPath:p];
        for (NSTreeNode *up = n.parentNode; up && up != _bound; up = up.parentNode)
            if (![self isItemExpanded:up]) [self expandItem:up];
        NSInteger row = [self rowForItem:n];
        if (row >= 0) [rows addIndex:(NSUInteger)row];
    }
    [self selectRowIndexes:rows byExtendingSelection:NO];
}
- (void)_bn_setBoundContent:(id)content {
    BOOL same = content && content == _bound;
    _bound = content;
    if (same) [self _bn_relist];    /* what stays keeps its views, and stays open */
    else [self _bn_reload];
}
- (NSInteger)numberOfChildrenOfItem:(id)item {
    id ds = _dataSource;
    if ([_bound isKindOfClass:[NSTreeNode class]]) return (NSInteger)[(item ?: _bound) childNodes].count;
    SEL q = @selector(outlineView:numberOfChildrenOfItem:);
    return [ds respondsToSelector:q] ? ((NSInteger (*)(id, SEL, id, id))objc_msgSend)(ds, q, self, item) : 0;
}
- (id)child:(NSInteger)index ofItem:(id)item {
    id ds = _dataSource;
    if ([_bound isKindOfClass:[NSTreeNode class]]) return [(item ?: _bound) childNodes][(NSUInteger)index];
    SEL q = @selector(outlineView:child:ofItem:);
    return [ds respondsToSelector:q] ? ((id (*)(id, SEL, id, NSInteger, id))objc_msgSend)(ds, q, self, index, item) : nil;
}
- (NSArray *)_bn_childrenOf:(id)item {
    NSMutableArray *children = [NSMutableArray array];
    NSInteger n = [self numberOfChildrenOfItem:item];
    for (NSInteger i = 0; i < n; i++) {
        id c = [self child:i ofItem:item];
        if (c) [children addObject:c];
    }
    return children;
}
- (BOOL)isExpandable:(id)item {
    id ds = _dataSource;
    if ([_bound isKindOfClass:[NSTreeNode class]]) return ![(item ?: _bound) isLeaf];
    SEL q = @selector(outlineView:isItemExpandable:);
    return [ds respondsToSelector:q] ? ((BOOL (*)(id, SEL, id, id))objc_msgSend)(ds, q, self, item) : [self numberOfChildrenOfItem:item] > 0;
}
- (void)_bn_list:(id)parent level:(NSInteger)level into:(NSMutableArray *)list {
    if (level > 200) return;
    NSInteger count = [self numberOfChildrenOfItem:parent];
    for (NSInteger index = 0; index < count; index++) {
        id item = [self child:index ofItem:parent];
        BNOutlineRow *r = [BNOutlineRow new];
        r->item = item;
        r->parent = parent;
        r->level = level;
        r->index = index;
        [list addObject:r];
        if (item && [_expanded containsObject:item]) [self _bn_list:item level:level + 1 into:list];
    }
}
- (void)_bn_listRows {
    if (_listed) return;
    _listed = YES;
    NSMutableArray *list = [NSMutableArray array];
    [self _bn_list:nil level:0 into:list];
    _list = list;
}
- (NSInteger)_bn_countRows {
    [self _bn_listRows];
    return (NSInteger)_list.count;
}
- (void)_bn_forgetRows {
    _listed = NO;
    [super _bn_forgetRows];
}
- (void)noteNumberOfRowsChanged {
    _listed = NO;
    [super noteNumberOfRowsChanged];
}
- (void *)_bn_key:(NSInteger)row { return (__bridge void *)[self itemAtRow:row]; }
- (BNOutlineRow *)_bn_rowAt:(NSInteger)row {
    [self _bn_listRows];
    return row >= 0 && row < (NSInteger)_list.count ? _list[(NSUInteger)row] : nil;
}
- (id)itemAtRow:(NSInteger)row {
    BNOutlineRow *r = [self _bn_rowAt:row];
    /* a data source in the middle of a change may have had no item to give */
    if (r && !r->item) r->item = [self child:r->index ofItem:r->parent];
    return r ? r->item : nil;
}
- (NSInteger)rowForItem:(id)item {
    if (!item) return -1;
    [self _bn_listRows];
    NSUInteger n = _list.count;
    for (NSUInteger i = 0; i < n; i++)
        if (_list[i]->item == item) return (NSInteger)i;
    for (NSUInteger i = 0; i < n; i++)
        if ([[self itemAtRow:(NSInteger)i] isEqual:item]) return (NSInteger)i;
    return -1;
}
- (NSInteger)levelForRow:(NSInteger)row {
    BNOutlineRow *r = [self _bn_rowAt:row];
    return r ? r->level : -1;
}
- (NSInteger)levelForItem:(id)item { return [self levelForRow:[self rowForItem:item]]; }
- (id)parentForItem:(id)item {
    BNOutlineRow *r = [self _bn_rowAt:[self rowForItem:item]];
    return r ? r->parent : nil;
}
- (NSInteger)childIndexForItem:(id)item {
    BNOutlineRow *r = [self _bn_rowAt:[self rowForItem:item]];
    return r ? r->index : -1;
}
- (BOOL)isItemExpanded:(id)item { return item && [_expanded containsObject:item]; }

/* Lists the rows again, keeping the views and selection of the items that
 * stay. Item changes come here and not through -reloadData: subclasses
 * expand items from their own -reloadData. */
- (void)_bn_relist {
    NSArray<BNOutlineRow *> *old = _listed ? _list : @[];
    _listed = NO;
    [self _bn_listRows];
    CFMutableDictionaryRef now = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    for (NSUInteger i = _list.count; i--;)
        if (_list[i]->item) CFDictionarySetValue(now, (__bridge void *)_list[i]->item, (void *)(i + 1));
    [self _bn_renumber:^NSInteger(NSInteger row) {
        if (row >= (NSInteger)old.count) return -1;
        return (NSInteger)(intptr_t)CFDictionaryGetValue(now, (__bridge void *)old[(NSUInteger)row]->item) - 1;
    } count:(NSInteger)_list.count];
    CFRelease(now);
    for (NSNumber *row in _rows) {
        NSTableRowView *rv = _rows[row];
        if ([rv->_disclosure isKindOfClass:[NSButton class]])
            ((NSButton *)rv->_disclosure).state = [self isItemExpanded:[self itemAtRow:row.integerValue]];
    }
    [self _bn_finishUpdate];
}
- (BOOL)_bn_delegateAllows:(SEL)q item:(id)item {
    id d = _delegate;
    return ![d respondsToSelector:q] || ((BOOL (*)(id, SEL, id, id))objc_msgSend)(d, q, self, item);
}
- (void)_bn_post:(NSString *)name method:(SEL)method item:(id)item {
    [self _bn_post:name method:method info:@{@"NSObject" : item}];
}
/* Adds what opened to "opened", innermost first. */
- (void)_bn_expand:(id)item children:(BOOL)children opened:(NSMutableArray *)opened {
    BOOL changed = NO;
    if (item && ![_expanded containsObject:item] && [self isExpandable:item] &&
        [self _bn_delegateAllows:@selector(outlineView:shouldExpandItem:) item:item]) {
        [self _bn_post:NSOutlineViewItemWillExpandNotification method:@selector(outlineViewItemWillExpand:) item:item];
        [_expanded addObject:item];
        changed = YES;
    }
    if (children)
        for (id c in [self _bn_childrenOf:item]) [self _bn_expand:c children:YES opened:opened];
    if (changed) [opened addObject:item];
}
- (void)expandItem:(id)item expandChildren:(BOOL)children {
    [self _bn_listRows];
    NSMutableArray *opened = [NSMutableArray array];
    [self _bn_expand:item children:children || !item opened:opened];
    if (!opened.count) return;
    [self _bn_relist];  /* observers find the new rows */
    for (id i in opened)
        [self _bn_post:NSOutlineViewItemDidExpandNotification method:@selector(outlineViewItemDidExpand:) item:i];
}
- (void)expandItem:(id)item { [self expandItem:item expandChildren:NO]; }
- (void)_bn_collapse:(id)item children:(BOOL)children closed:(NSMutableArray *)closed {
    if (children)
        for (id c in [self _bn_childrenOf:item]) [self _bn_collapse:c children:YES closed:closed];
    if (item && [_expanded containsObject:item] && [self _bn_delegateAllows:@selector(outlineView:shouldCollapseItem:) item:item]) {
        [self _bn_post:NSOutlineViewItemWillCollapseNotification method:@selector(outlineViewItemWillCollapse:) item:item];
        [_expanded removeObject:item];
        [closed addObject:item];
    }
}
- (void)collapseItem:(id)item collapseChildren:(BOOL)children {
    [self _bn_listRows];
    NSMutableArray *closed = [NSMutableArray array];
    [self _bn_collapse:item children:children || !item closed:closed];
    if (!closed.count) return;
    [self _bn_relist];
    for (id i in closed)
        [self _bn_post:NSOutlineViewItemDidCollapseNotification method:@selector(outlineViewItemDidCollapse:) item:i];
}
- (void)collapseItem:(id)item { [self collapseItem:item collapseChildren:NO]; }
- (void)reloadItem:(id)item reloadChildren:(BOOL)children {
    if (!item) {
        [self _bn_reload];
        return;
    }
    if (children) [self _bn_relist];
    NSInteger row = [self rowForItem:item];
    if (row < 0) return;
    NSInteger end = row + 1, level = [self levelForRow:row];
    while (children && end < self.numberOfRows && [self levelForRow:end] > level) end++;
    for (NSInteger i = row; i < end; i++) {
        NSTableRowView *rv = _rows[@(i)];
        if (!rv) continue;
        [_rows removeObjectForKey:@(i)];
        [self _bn_retire:rv row:i];
    }
    [self _bn_heightsChanged];
    if (!self.window) [self _bn_fillRows];
}
- (void)reloadItem:(id)item { [self reloadItem:item reloadChildren:NO]; }
- (void)insertItemsAtIndexes:(NSIndexSet *)i inParent:(id)parent withAnimation:(NSUInteger)a { [self _bn_relist]; }
- (void)removeItemsAtIndexes:(NSIndexSet *)i inParent:(id)parent withAnimation:(NSUInteger)a { [self _bn_relist]; }
- (void)moveItemAtIndex:(NSInteger)from inParent:(id)a toIndex:(NSInteger)to inParent:(id)b { [self _bn_relist]; }

/* ---- the triangles ---- */

- (BOOL)_bn_showsOutlineCell:(NSInteger)row {
    id item = [self itemAtRow:row];
    return item && [self isExpandable:item] && [self _bn_delegateAllows:@selector(outlineView:shouldShowOutlineCellForItem:) item:item];
}
- (CGFloat)_bn_indentOf:(NSInteger)row { return MAX(0, [self levelForRow:row]) * _indentationPerLevel; }
- (NSRect)frameOfOutlineCellAtRow:(NSInteger)row {
    if (![self _bn_showsOutlineCell:row]) return NSZeroRect;
    NSRect r = [self rectOfRow:row], c = [self rectOfColumn:[self _bn_outlineColumn]];
    CGFloat x = c.origin.x + [self _bn_indentOf:row];
    if (self._bn_isSourceList && [self _bn_isGroup:row]) x = NSMaxX(r) - 24;
    return NSMakeRect(x + 2, r.origin.y + floor((r.size.height - 14) / 2), 14, 14);
}
- (NSInteger)_bn_outlineColumn {
    NSUInteger i = self.outlineTableColumn ? [_columns indexOfObjectIdenticalTo:self.outlineTableColumn] : NSNotFound;
    return i == NSNotFound ? 0 : (NSInteger)i;
}
- (NSRect)frameOfCellAtColumn:(NSInteger)column row:(NSInteger)row {
    NSRect f = [super frameOfCellAtColumn:column row:row];
    if (NSIsEmptyRect(f) || (column >= 0 && column != [self _bn_outlineColumn])) return f;
    CGFloat in = [self _bn_indentOf:row] + (column < 0 && self._bn_isSourceList ? 0 : 16);
    f.origin.x += in;
    f.size.width = MAX(0, f.size.width - in);
    return f;
}
- (void)_bn_decorateRow:(NSTableRowView *)rv row:(NSInteger)row {
    if (![self _bn_showsOutlineCell:row]) return;
    NSButton *b = (NSButton *)[self makeViewWithIdentifier:NSOutlineViewDisclosureButtonKey owner:self];
    if (![b isKindOfClass:[NSButton class]]) b = [[BNDisclosureButton alloc] initWithFrame:NSZeroRect];
    b.target = self;
    b.action = @selector(_bn_toggleFrom:);
    b.state = [self isItemExpanded:[self itemAtRow:row]];
    rv->_disclosure = b;
    [rv addSubview:b];
}
- (void)_bn_placeRow:(NSTableRowView *)rv row:(NSInteger)row {
    [super _bn_placeRow:rv row:row];
    NSRect f = [self frameOfOutlineCellAtRow:row];
    f.origin.y -= rv.frame.origin.y;
    if (rv->_disclosure) rv->_disclosure.frame = f;
}
- (void)_bn_toggle:(NSInteger)row children:(BOOL)children {
    id item = [self itemAtRow:row];
    if (!item) return;
    if ([self isItemExpanded:item]) [self collapseItem:item collapseChildren:children];
    else [self expandItem:item expandChildren:children];
}
- (void)_bn_toggleFrom:(NSButton *)b {
    NSInteger row = [self rowForView:b];
    [self _bn_toggle:row children:([NSApp currentEvent].modifierFlags & NSEventModifierFlagOption) != 0];
    b.state = [self isItemExpanded:[self itemAtRow:[self rowForView:b]]];
    b.needsDisplay = YES;
}
- (BOOL)_bn_clickOutlineCellAt:(NSPoint)p row:(NSInteger)row {
    if (self._bn_isViewBased || row < 0 || !NSPointInRect(p, [self frameOfOutlineCellAtRow:row])) return NO;
    [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp untilDate:[NSDate distantFuture] inMode:NSEventTrackingRunLoopMode dequeue:YES];
    [self _bn_toggle:row children:NO];
    return YES;
}
- (void)drawRow:(NSInteger)row clipRect:(NSRect)clip {
    [super drawRow:row clipRect:clip];
    NSRect f = [self frameOfOutlineCellAtRow:row];
    if (NSIsEmptyRect(f)) return;
    CGFloat x = NSMidX(f), y = NSMidY(f);
    BOOL open = [self isItemExpanded:[self itemAtRow:row]];
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:open ? NSMakePoint(x - 4, y - 2) : NSMakePoint(x - 2, y - 4)];
    [p lineToPoint:open ? NSMakePoint(x, y + 2) : NSMakePoint(x + 2, y)];
    [p lineToPoint:open ? NSMakePoint(x + 4, y - 2) : NSMakePoint(x - 2, y + 4)];
    p.lineWidth = 1.5;
    [([self isRowSelected:row] && self._bn_isEmphasized ? [NSColor alternateSelectedControlTextColor] : [NSColor secondaryLabelColor]) setStroke];
    [p stroke];
}
- (void)keyDown:(NSEvent *)event {
    NSInteger row = self.selectedRow;
    BOOL option = (event.modifierFlags & NSEventModifierFlagOption) != 0;
    if (row >= 0 && (event.keyCode == 123 || event.keyCode == 124) &&
        !(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl))) {
        id item = [self itemAtRow:row], parent = [self parentForItem:item];
        if (event.keyCode == 124) {
            [self expandItem:item expandChildren:option];
        } else if ([self isItemExpanded:item]) {
            [self collapseItem:item collapseChildren:option];
        } else if (parent) {
            [self _bn_selectByUser:[NSIndexSet indexSetWithIndex:(NSUInteger)[self rowForItem:parent]]];
            [self scrollRowToVisible:self.selectedRow];
        }
        return;
    }
    [super keyDown:event];
}

/* ---- drag and drop ---- */

- (BOOL)_bn_write:(NSIndexSet *)rows to:(NSPasteboard *)pb {
    id ds = _dataSource;
    SEL q = @selector(outlineView:writeItems:toPasteboard:);
    return [ds respondsToSelector:q] && ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(ds, q, self, [self _bn_itemsAt:rows], pb);
}
- (NSArray *)_bn_itemsAt:(NSIndexSet *)rows {
    NSMutableArray *items = [NSMutableArray array];
    [rows enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        id item = [self itemAtRow:(NSInteger)i];
        if (item) [items addObject:item];
    }];
    return items;
}
- (void)setDropItem:(id)item dropChildIndex:(NSInteger)index {
    _dropItem = item;
    _dropChild = index;
    NSInteger row = item ? [self rowForItem:item] : -1;
    if (index == NSOutlineViewDropOnItemIndex) {
        [self setDropRow:row dropOperation:NSTableViewDropOn];
        return;
    }
    /* above that child, past what the ones before it have open */
    NSInteger level = row < 0 ? 0 : [self levelForRow:row] + 1, at = row + 1, seen = 0;
    for (; at < self.numberOfRows && [self levelForRow:at] >= level; at++)
        if ([self levelForRow:at] == level && seen++ == index) break;
    [self setDropRow:at dropOperation:NSTableViewDropAbove];
}
- (void)_bn_proposeDropAt:(NSPoint)p {
    [super _bn_proposeDropAt:p];
    NSInteger row = _dropRow;
    if (_dropOperation == NSTableViewDropOn) {
        _dropItem = [self itemAtRow:row];
        _dropChild = NSOutlineViewDropOnItemIndex;
        return;
    }
    BNOutlineRow *below = [self _bn_rowAt:row];
    _dropItem = below ? below->parent : nil;
    _dropChild = below ? below->index : [self numberOfChildrenOfItem:nil];
}
- (NSDragOperation)_bn_validateDrop:(id<NSDraggingInfo>)info {
    id ds = _dataSource;
    SEL q = @selector(outlineView:validateDrop:proposedItem:proposedChildIndex:);
    return [ds respondsToSelector:q] ? ((NSUInteger (*)(id, SEL, id, id, id, NSInteger))objc_msgSend)(ds, q, self, info, _dropItem, _dropChild)
                                     : NSDragOperationNone;
}
- (BOOL)_bn_acceptDrop:(id<NSDraggingInfo>)info {
    id ds = _dataSource;
    SEL q = @selector(outlineView:acceptDrop:item:childIndex:);
    BOOL ok = [ds respondsToSelector:q] && ((BOOL (*)(id, SEL, id, id, id, NSInteger))objc_msgSend)(ds, q, self, info, _dropItem, _dropChild);
    _dropItem = nil;
    return ok;
}
- (CGFloat)_bn_dropIndent { return _dropItem ? ([self levelForItem:_dropItem] + 1) * _indentationPerLevel : 0; }
@end
