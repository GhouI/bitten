/* NSMatrix: a grid of cells that are one control. Radio groups in older nibs
 * are matrices of radio button cells. */
#import <AppKit/AppKit.h>
#import "AppKitNibCoder.h"

@interface NSButtonCell (BittenMatrix)
- (NSButtonType)_bn_buttonType;
@end

@implementation NSMatrix {
    NSMutableArray<NSCell *> *_cells; /* row by row */
    NSInteger _rows, _columns, _row, _column, _pressedRow, _pressedColumn;
    NSSize _cellSize, _spacing;
    Class _cellClass;
    NSCell *_prototype;
}
@synthesize mode = _mode, allowsEmptySelection = _allowsEmptySelection, autosizesCells = _autosizesCells,
            drawsBackground = _drawsBackground, drawsCellBackground = _drawsCellBackground, selectionByRect = _selectionByRect,
            backgroundColor = _backgroundColor, cellBackgroundColor = _cellBackgroundColor, doubleAction = _doubleAction,
            prototype = _prototype, cellClass = _cellClass;

- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _cells = [NSMutableArray array];
        _cellClass = [NSActionCell class];
        _cellSize = NSMakeSize(100, 17);
        _spacing = NSMakeSize(1, 1);
        _row = _column = _pressedRow = _pressedColumn = -1;
        _selectionByRect = YES;
        _backgroundColor = _cellBackgroundColor = NSColor.controlColor;
    }
    return self;
}
- (instancetype)initWithFrame:(NSRect)frame mode:(NSMatrixMode)mode prototype:(NSCell *)cell
                 numberOfRows:(NSInteger)rows numberOfColumns:(NSInteger)columns {
    if ((self = [self initWithFrame:frame])) {
        _mode = mode;
        _prototype = [cell copy];
        [self renewRows:rows columns:columns];
        if (mode == NSRadioModeMatrix) [self selectCellAtRow:0 column:0];
    }
    return self;
}
- (instancetype)initWithFrame:(NSRect)frame mode:(NSMatrixMode)mode cellClass:(Class)cls
                 numberOfRows:(NSInteger)rows numberOfColumns:(NSInteger)columns {
    if ((self = [self initWithFrame:frame])) {
        _mode = mode;
        _cellClass = cls ?: [NSActionCell class];
        [self renewRows:rows columns:columns];
        if (mode == NSRadioModeMatrix) [self selectCellAtRow:0 column:0];
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    uint32_t f = (uint32_t)[c decodeIntForKey:@"NSMatrixFlags"];
    _mode = f & 0x80000000u ? NSHighlightModeMatrix : f & 0x40000000u ? NSRadioModeMatrix
          : f & 0x20000000u ? NSListModeMatrix : NSTrackModeMatrix;
    _allowsEmptySelection = (f & 0x10000000u) != 0;
    _selectionByRect = (f & 0x04000000u) != 0;
    _autosizesCells = (f & 0x00800000u) != 0;
    id o = [c decodeObjectForKey:@"NSProtoCell"];
    if ([o isKindOfClass:[NSCell class]]) _prototype = o;
    o = [c decodeObjectForKey:@"NSCellClass"];
    if ([o isKindOfClass:[NSString class]]) _cellClass = NSClassFromString(o) ?: _cellClass;
    o = [c decodeObjectForKey:@"NSCellSize"];
    if ([o isKindOfClass:[NSString class]]) _cellSize = NSSizeFromString(o);
    o = [c decodeObjectForKey:@"NSIntercellSpacing"];
    if ([o isKindOfClass:[NSString class]]) _spacing = NSSizeFromString(o);
    o = [c decodeObjectForKey:@"NSBackgroundColor"];
    if ([o isKindOfClass:[NSColor class]]) _backgroundColor = o;
    o = [c decodeObjectForKey:@"NSCells"];
    NSInteger rows = [c decodeIntegerForKey:@"NSNumRows"], columns = [c decodeIntegerForKey:@"NSNumCols"];
    if ([o isKindOfClass:[NSArray class]] && rows >= 0 && columns >= 0 && (NSInteger)[o count] >= rows * columns) {
        for (NSCell *cell in o) {
            if (![cell isKindOfClass:[NSCell class]] || (NSInteger)_cells.count == rows * columns) break;
            cell.controlView = self;
            [_cells addObject:cell];
        }
        if ((NSInteger)_cells.count == rows * columns) {
            _rows = rows;
            _columns = columns;
        }
    }
    if ([c containsValueForKey:@"NSSelectedRow"])
        [self selectCellAtRow:[c decodeIntegerForKey:@"NSSelectedRow"] column:[c decodeIntegerForKey:@"NSSelectedCol"]];
    return self;
}

/* ---- the grid ---- */
- (NSInteger)numberOfRows { return _rows; }
- (NSInteger)numberOfColumns { return _columns; }
- (void)getNumberOfRows:(NSInteger *)rows columns:(NSInteger *)columns {
    if (rows) *rows = _rows;
    if (columns) *columns = _columns;
}
- (NSArray *)cells { return [_cells copy]; }
- (NSSize)cellSize { return _cellSize; }
- (void)setCellSize:(NSSize)size { _cellSize = size; self.needsDisplay = YES; }
- (NSSize)intercellSpacing { return _spacing; }
- (void)setIntercellSpacing:(NSSize)size { _spacing = size; self.needsDisplay = YES; }
- (BOOL)_bn_has:(NSInteger)row column:(NSInteger)column { return row >= 0 && column >= 0 && row < _rows && column < _columns; }
- (NSCell *)cellAtRow:(NSInteger)row column:(NSInteger)column {
    return [self _bn_has:row column:column] ? _cells[(NSUInteger)(row * _columns + column)] : nil;
}
- (NSCell *)cellWithTag:(NSInteger)tag {
    for (NSCell *cell in _cells)
        if (cell.tag == tag) return cell;
    return nil;
}
- (NSCell *)makeCellAtRow:(NSInteger)row column:(NSInteger)column {
    NSCell *cell = _prototype ? [_prototype copy] : [[_cellClass alloc] init];
    cell.controlView = self;
    return cell;
}
- (void)insertRow:(NSInteger)row { [self insertRow:row withCells:nil]; }
- (void)insertRow:(NSInteger)row withCells:(NSArray<NSCell *> *)cells {
    if (row < 0) return;
    if (!_columns) _columns = MAX(1, (NSInteger)cells.count);
    while (_rows < row) [self insertRow:_rows withCells:nil];
    for (NSInteger i = 0; i < _columns; i++) {
        NSCell *cell = i < (NSInteger)cells.count ? cells[(NSUInteger)i] : [self makeCellAtRow:row column:i];
        cell.controlView = self;
        [_cells insertObject:cell atIndex:(NSUInteger)(row * _columns + i)];
    }
    _rows++;
    if (_row >= row) _row++;
    self.needsDisplay = YES;
}
- (void)insertColumn:(NSInteger)column { [self insertColumn:column withCells:nil]; }
- (void)insertColumn:(NSInteger)column withCells:(NSArray<NSCell *> *)cells {
    if (column < 0) return;
    if (!_rows) _rows = MAX(1, (NSInteger)cells.count);
    while (_columns < column) [self insertColumn:_columns withCells:nil];
    for (NSInteger i = _rows - 1; i >= 0; i--) {
        NSCell *cell = i < (NSInteger)cells.count ? cells[(NSUInteger)i] : [self makeCellAtRow:i column:column];
        cell.controlView = self;
        [_cells insertObject:cell atIndex:(NSUInteger)(i * _columns + column)];
    }
    _columns++;
    if (_column >= column) _column++;
    self.needsDisplay = YES;
}
- (void)addRow { [self insertRow:_rows withCells:nil]; }
- (void)addRowWithCells:(NSArray<NSCell *> *)cells { [self insertRow:_rows withCells:cells]; }
- (void)addColumn { [self insertColumn:_columns withCells:nil]; }
- (void)removeRow:(NSInteger)row {
    if (row < 0 || row >= _rows) return;
    [_cells removeObjectsInRange:NSMakeRange((NSUInteger)(row * _columns), (NSUInteger)_columns)];
    if (!--_rows) _columns = 0;
    if (_row == row) _row = _column = -1;
    else if (_row > row) _row--;
    self.needsDisplay = YES;
}
- (void)removeColumn:(NSInteger)column {
    if (column < 0 || column >= _columns) return;
    for (NSInteger i = _rows - 1; i >= 0; i--) [_cells removeObjectAtIndex:(NSUInteger)(i * _columns + column)];
    if (!--_columns) _rows = 0;
    if (_column == column) _row = _column = -1;
    else if (_column > column) _column--;
    self.needsDisplay = YES;
}
- (void)renewRows:(NSInteger)rows columns:(NSInteger)columns {
    if (rows <= 0 || columns <= 0) rows = columns = 0;
    while (_columns > columns) [self removeColumn:_columns - 1];
    while (_rows > rows) [self removeRow:_rows - 1];
    if (!rows) return;
    while (_rows < rows) {
        if (!_columns) _columns = columns;
        [self addRow];
    }
    while (_columns < columns) [self addColumn];
}
- (void)putCell:(NSCell *)cell atRow:(NSInteger)row column:(NSInteger)column {
    if (!cell || ![self _bn_has:row column:column]) return;
    cell.controlView = self;
    _cells[(NSUInteger)(row * _columns + column)] = cell;
    self.needsDisplay = YES;
}
- (BOOL)getRow:(NSInteger *)row column:(NSInteger *)column ofCell:(NSCell *)cell {
    NSUInteger i = cell ? [_cells indexOfObjectIdenticalTo:cell] : NSNotFound;
    if (i == NSNotFound) return NO;
    if (row) *row = (NSInteger)i / _columns;
    if (column) *column = (NSInteger)i % _columns;
    return YES;
}
- (NSRect)cellFrameAtRow:(NSInteger)row column:(NSInteger)column {
    return NSMakeRect((CGFloat)column * (_cellSize.width + _spacing.width), (CGFloat)row * (_cellSize.height + _spacing.height),
                      _cellSize.width, _cellSize.height);
}
- (BOOL)getRow:(NSInteger *)row column:(NSInteger *)column forPoint:(NSPoint)p {
    for (NSInteger r = 0; r < _rows; r++)
        for (NSInteger c = 0; c < _columns; c++)
            if (NSPointInRect(p, [self cellFrameAtRow:r column:c])) {
                if (row) *row = r;
                if (column) *column = c;
                return YES;
            }
    return NO;
}
- (NSSize)intrinsicContentSize {
    if (!_rows) return NSZeroSize;
    return NSMakeSize((CGFloat)_columns * (_cellSize.width + _spacing.width) - _spacing.width,
                      (CGFloat)_rows * (_cellSize.height + _spacing.height) - _spacing.height);
}
- (NSSize)fittingSize { return self.intrinsicContentSize; }
- (void)sizeToCells { [self setFrameSize:self.intrinsicContentSize]; }
- (void)sizeToFit {
    NSSize s = NSZeroSize;
    for (NSCell *cell in _cells) {
        NSSize one = cell.cellSize;
        s = NSMakeSize(MAX(s.width, one.width), MAX(s.height, one.height));
    }
    if (_cells.count) _cellSize = s;
    [self sizeToCells];
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (!_autosizesCells || !_rows) return;
    _cellSize = NSMakeSize(MAX(0, (size.width + _spacing.width) / (CGFloat)_columns - _spacing.width),
                           MAX(0, (size.height + _spacing.height) / (CGFloat)_rows - _spacing.height));
}

/* ---- selection ---- */
- (NSInteger)selectedRow { return _row; }
- (NSInteger)selectedColumn { return _column; }
- (NSCell *)selectedCell { return [self cellAtRow:_row column:_column]; }
- (NSArray *)selectedCells {
    NSMutableArray *all = [NSMutableArray array];
    NSCell *selected = self.selectedCell;
    for (NSCell *cell in _cells)
        if (cell == selected || (_mode == NSListModeMatrix && cell.isHighlighted)) [all addObject:cell];
    return all;
}
- (NSInteger)selectedTag {
    NSCell *cell = self.selectedCell;
    return cell ? cell.tag : -1;
}
- (void)selectCellAtRow:(NSInteger)row column:(NSInteger)column {
    BOOL found = [self _bn_has:row column:column];
    if (!found && _mode == NSRadioModeMatrix && !_allowsEmptySelection && self.selectedCell) return;
    _row = found ? row : -1;
    _column = found ? column : -1;
    /* a nib may have a cell that is on without being the selected one */
    if (_mode == NSRadioModeMatrix) {
        NSCell *selected = self.selectedCell;
        for (NSCell *cell in _cells) cell.state = cell == selected ? NSControlStateValueOn : NSControlStateValueOff;
    }
    self.needsDisplay = YES;
}
- (BOOL)selectCellWithTag:(NSInteger)tag {
    NSInteger row, column;
    if (![self getRow:&row column:&column ofCell:[self cellWithTag:tag]]) return NO;
    [self selectCellAtRow:row column:column];
    return YES;
}
- (void)deselectSelectedCell { [self selectCellAtRow:-1 column:-1]; }
- (void)deselectAllCells {
    if (_mode == NSListModeMatrix)
        for (NSCell *cell in _cells) cell.highlighted = NO;
    [self deselectSelectedCell];
}
- (void)selectAll:(id)sender {
    if (_mode != NSListModeMatrix) return;
    for (NSCell *cell in _cells) cell.highlighted = YES;
    self.needsDisplay = YES;
}
- (void)setState:(NSInteger)state atRow:(NSInteger)row column:(NSInteger)column {
    if (_mode == NSRadioModeMatrix && state == NSControlStateValueOn) [self selectCellAtRow:row column:column];
    else if (_mode == NSRadioModeMatrix && row == _row && column == _column) [self deselectSelectedCell];
    else [self cellAtRow:row column:column].state = state;
    self.needsDisplay = YES;
}
- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    for (NSCell *cell in _cells) cell.enabled = enabled;
}
- (id)objectValue { return self.selectedCell.objectValue; }
- (NSString *)stringValue { return self.selectedCell.stringValue ?: @""; }
- (NSInteger)integerValue { return self.selectedCell.integerValue; }
- (void)setToolTip:(NSString *)toolTip forCell:(NSCell *)cell {}

/* ---- drawing ---- */
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return self.isEnabled; }
- (void)drawCellAtRow:(NSInteger)row column:(NSInteger)column {
    NSRect frame = [self cellFrameAtRow:row column:column];
    if (_drawsCellBackground) {
        [_cellBackgroundColor setFill];
        NSRectFill(frame);
    }
    [[self cellAtRow:row column:column] drawWithFrame:frame inView:self];
}
- (void)drawRect:(NSRect)dirty {
    if (_drawsBackground) {
        [_backgroundColor setFill];
        NSRectFill(self.bounds);
    }
    for (NSInteger r = 0; r < _rows; r++)
        for (NSInteger c = 0; c < _columns; c++)
            if (NSIntersectsRect([self cellFrameAtRow:r column:c], dirty)) [self drawCellAtRow:r column:c];
}

/* ---- the mouse ---- */
- (BOOL)sendAction {
    NSCell *cell = self.selectedCell;
    SEL action = cell.action ?: self.action;
    return [self sendAction:action to:cell.action ? cell.target : self.target];
}
- (void)_bn_press:(NSEvent *)event {
    NSInteger row = -1, column = -1;
    [self getRow:&row column:&column forPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    NSCell *cell = [self cellAtRow:row column:column];
    if (!cell.isEnabled) row = column = -1;
    if (row == _pressedRow && column == _pressedColumn) return;
    [self cellAtRow:_pressedRow column:_pressedColumn].highlighted = NO;
    [self cellAtRow:row column:column].highlighted = YES;
    _pressedRow = row;
    _pressedColumn = column;
    self.needsDisplay = YES;
}
- (void)mouseDown:(NSEvent *)event {
    if (self.isEnabled) [self _bn_press:event];
}
- (void)mouseDragged:(NSEvent *)event {
    if (self.isEnabled) [self _bn_press:event];
}
- (void)mouseUp:(NSEvent *)event {
    if (!self.isEnabled) return;
    [self _bn_press:event];
    NSCell *cell = [self cellAtRow:_pressedRow column:_pressedColumn];
    if (!cell) return;
    BOOL again = _pressedRow == _row && _pressedColumn == _column;
    if (_mode != NSListModeMatrix) cell.highlighted = NO;
    else
        for (NSCell *other in _cells) other.highlighted = other == cell;
    if (_mode == NSRadioModeMatrix && again && _allowsEmptySelection) [self deselectSelectedCell];
    else [self selectCellAtRow:_pressedRow column:_pressedColumn];
    if (_mode != NSRadioModeMatrix && [cell isKindOfClass:[NSButtonCell class]]) {
        NSButtonType type = ((NSButtonCell *)cell)._bn_buttonType;
        if (type == NSButtonTypeSwitch || type == NSButtonTypePushOnPushOff || type == NSButtonTypeToggle || type == NSButtonTypeOnOff)
            cell.state = cell.state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn;
    }
    _pressedRow = _pressedColumn = -1;
    self.needsDisplay = YES;
    if (event.clickCount == 2 && _doubleAction) [self sendAction:_doubleAction to:self.target];
    else [self sendAction];
}
@end
