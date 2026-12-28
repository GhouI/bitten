/* The parts of a table: columns, the header and its cells, and the views
 * that show rows and cells. */
#include <math.h>
#import "AppKitTablePrivate.h"

/* ---- columns ---- */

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
        if ([s respondsToSelector:@selector(_bn_setOnSelection:)]) [(NSTextField *)s _bn_setOnSelection:style == 1];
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

@implementation NSTableRowView
@synthesize selectionHighlightStyle = _selectionHighlightStyle, draggingDestinationFeedbackStyle = _draggingDestinationFeedbackStyle,
            emphasized = _emphasized, groupRowStyle = _groupRowStyle, selected = _selected, previousRowSelected = _previousRowSelected,
            nextRowSelected = _nextRowSelected, floating = _floating, targetForDropOperation = _targetForDropOperation,
            indentationForDropOperation = _indentationForDropOperation, backgroundColor = _backgroundColor;
- (BOOL)isFlipped { return YES; }
- (void)_bn_restyle {
    NSInteger style = self.interiorBackgroundStyle;
    for (NSView *v in self.subviews) {
        if ([v isKindOfClass:[NSTableCellView class]]) ((NSTableCellView *)v).backgroundStyle = style;
        else if ([v respondsToSelector:@selector(_bn_setOnSelection:)]) [(NSTextField *)v _bn_setOnSelection:style == 1];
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

@implementation BNDropLine
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)dirty {
    [[NSColor selectedContentBackgroundColor] setFill];
    NSRectFill(self.bounds);
}
@end

@implementation BNCellEditor
@end
